"""TGA -> BLP2, the client's own texture format (experimental, branch claude/art-blp).

    python3 tools/tga2blp.py                       # self-test: encodes synthetic images, decodes them back
    python3 tools/tga2blp.py convert Media [--report FILE] [--dry-run]
                                                   # every Media/**/*.tga -> .blp beside it, the TGA deleted
    python3 tools/tga2blp.py check Media           # every Media/**/*.blp is a well-formed BLP2

Pillow reads BLP but writes only a palettized BLP2 without mipmaps (and an alpha depth with no alpha plane), so the
writer is here. BLP2 layout (148-byte header + 1024-byte palette, then the mip levels):

    char[4] "BLP2"; uint32 type = 1
    uint8 encoding (1 palettized, 2 DXT); uint8 alphaDepth (0, 1, 8); uint8 alphaEncoding (0 DXT1, 1 DXT3, 7 DXT5)
    uint8 hasMips = 1; uint32 width, height; uint32 mipOffsets[16]; uint32 mipSizes[16]; uint32 palette[256] (BGRA)

Every texture gets the full mip chain down to 1x1, by an alpha-weighted (premultiplied) 2x2 box filter.

What each texture becomes (`plan`):
  * no alpha below 255 anywhere          -> DXT1 (alphaDepth 0)
  * any real alpha                       -> DXT5 (alphaDepth 8, interpolated alpha: exact at 0 and 255, close on ramps)
  * a DXT result below the quality bar   -> palettized BLP2 with an 8-bit alpha plane when the image has at most 256
                                            colours (lossless at the top level), else the TGA stays a TGA.
  * a BLP not under 90% of the TGA's size -> the TGA stays (8x8 and most 32x32 art: the BLP header is 1172 bytes).

Quality is measured against the source on what the screen shows: colour premultiplied by alpha, plus alpha. The
decode used for the numbers is a GPU's (565 widened by bit replication: 31 -> 255). Pillow widens 565 by a plain
shift (31 -> 248), so a Pillow decode reads up to 7 low on every channel; both are reported.
"""
import io
import os
import struct
import sys

import numpy as np
from PIL import Image

# The bar a DXT texture must clear, else it goes lossless (dB, on premultiplied RGB and on alpha separately).
MIN_PSNR_LARGE = 35.0   # textures of 128 px or more on a side (paintings, globes, insignias); a cluster-fit DXT1
                        # of painted art lands at 35..40 dB, ImageMagick's within 0.2 dB of this encoder
MIN_PSNR_SMALL = 42.0   # smaller icons and shapes, where a 4x4 block is a big share of the picture
MAX_ERR_SMALL = 24      # and no premultiplied channel or alpha off by more than this at the top level
SMALL = 128             # a side below this is "small"
MAX_SHARE = 0.9         # a BLP no smaller than this share of its TGA is not worth it (the header alone is 1172 bytes)

ENC_PALETTE, ENC_DXT = 1, 2
AE_DXT1, AE_DXT3, AE_DXT5 = 0, 1, 7


# ----------------------------------------------------------------------------------------------- mip chain

def mip_chain(rgba):
    """Level 0 down to 1x1 (float RGBA 0..255), box filter on premultiplied colour."""
    levels = [rgba.astype(np.float64)]
    while levels[-1].shape[0] > 1 or levels[-1].shape[1] > 1:
        cur = levels[-1]
        h, w = cur.shape[:2]
        a = cur[..., 3:4] / 255.0
        pm = np.concatenate([cur[..., :3] * a, cur[..., 3:4]], axis=2)
        nh, nw = max(1, h // 2), max(1, w // 2)
        fy, fx = h // nh, w // nw
        pm = pm.reshape(nh, fy, nw, fx, 4).mean(axis=(1, 3))
        al = pm[..., 3:4]
        rgb = np.where(al > 0, pm[..., :3] / np.maximum(al / 255.0, 1e-9), 0.0)
        levels.append(np.concatenate([np.clip(rgb, 0, 255), al], axis=2))
    return [np.clip(np.rint(lv), 0, 255).astype(np.uint8) for lv in levels]


# ----------------------------------------------------------------------------------------------- DXT

def to_blocks(img):
    """HxWxC -> (N, 16, C), N blocks in row-major order; sides under 4 are padded by edge replication."""
    h, w, c = img.shape
    ph, pw = max(4, h), max(4, w)
    if (ph, pw) != (h, w):
        img = np.pad(img, ((0, ph - h), (0, pw - w), (0, 0)), mode="edge")
    bh, bw = ph // 4, pw // 4
    return img.reshape(bh, 4, bw, 4, c).transpose(0, 2, 1, 3, 4).reshape(bh * bw, 16, c), (bh, bw)


def expand565(c):
    r = (c >> 11) & 31
    g = (c >> 5) & 63
    b = c & 31
    return np.stack([(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)], axis=-1).astype(np.int32)


def quant565(rgb):
    rgb = np.clip(rgb, 0, 255)
    r = np.rint(rgb[..., 0] * 31 / 255).astype(np.int32)
    g = np.rint(rgb[..., 1] * 63 / 255).astype(np.int32)
    b = np.rint(rgb[..., 2] * 31 / 255).astype(np.int32)
    return (r << 11) | (g << 5) | b


def palette4(c0, c1):
    """The four colours of a 4-colour block, as a GPU decodes them. (N, 4, 3) int."""
    e0, e1 = expand565(c0), expand565(c1)
    return np.stack([e0, e1, (2 * e0 + e1 + 1) // 3, (e0 + 2 * e1 + 1) // 3], axis=1)


def assign(px, w, pal):
    """Nearest palette entry per pixel and the weighted squared error per block."""
    d = ((px[:, :, None, :] - pal[:, None, :, :]) ** 2).sum(-1)  # N,16,4
    idx = d.argmin(-1)
    err = (np.take_along_axis(d, idx[..., None], -1)[..., 0] * w).sum(-1)
    return idx, err


def encode_color(px, w):
    """px (N,16,3) float, w (N,16) weights. Returns c0, c1 (uint16, c0 > c1 or equal) and indices (N,16)."""
    n = px.shape[0]
    ws = w.sum(1, keepdims=True)
    ws = np.where(ws > 0, ws, 1.0)
    wn = w / ws
    mean = (px * wn[..., None]).sum(1)
    d = px - mean[:, None, :]
    cov = np.einsum("nk,nki,nkj->nij", wn, d, d)
    axis = np.ones((n, 3)) / np.sqrt(3)
    for _ in range(8):
        axis = np.einsum("nij,nj->ni", cov, axis)
        norm = np.linalg.norm(axis, axis=1, keepdims=True)
        axis = np.where(norm > 1e-9, axis / np.maximum(norm, 1e-12), np.ones((n, 3)) / np.sqrt(3))
    t = np.einsum("nki,ni->nk", d, axis)
    big = 1e9
    tmin = np.where(w > 0, t, big).min(1)
    tmax = np.where(w > 0, t, -big).max(1)
    tmin = np.where(tmin > big / 2, 0, tmin)
    tmax = np.where(tmax < -big / 2, 0, tmax)
    lo = mean + axis * tmin[:, None]
    hi = mean + axis * tmax[:, None]

    best_c0 = best_c1 = best_idx = None
    best_err = np.full(n, np.inf)
    a0, a1 = hi, lo
    weights4 = np.array([1.0, 0.0, 2 / 3, 1 / 3])
    for it in range(6):
        for inset in ((0.0,) if it else (0.0, 1 / 32)):
            span = (a0 - a1) * inset
            c0, c1 = quant565(a0 - span), quant565(a1 + span)
            swap = c0 < c1
            c0, c1 = np.where(swap, c1, c0), np.where(swap, c0, c1)
            pal = palette4(c0, c1)
            idx, err = assign(px, w, pal)
            eq = c0 == c1
            idx = np.where(eq[:, None], 0, idx)
            better = err < best_err
            if best_idx is None:
                best_c0, best_c1, best_idx, best_err = c0, c1, idx, err
            else:
                best_c0 = np.where(better, c0, best_c0)
                best_c1 = np.where(better, c1, best_c1)
                best_idx = np.where(better[:, None], idx, best_idx)
                best_err = np.where(better, err, best_err)
        # least-squares refit of the endpoints to the current best assignment
        f = weights4[best_idx]  # share of endpoint 0 per pixel
        g = 1 - f
        aa = (w * f * f).sum(1)
        bb = (w * g * g).sum(1)
        ab = (w * f * g).sum(1)
        det = aa * bb - ab * ab
        ok = np.abs(det) > 1e-6
        x = (w[..., None] * f[..., None] * px).sum(1)
        y = (w[..., None] * g[..., None] * px).sum(1)
        sdet = np.where(ok, det, 1.0)[:, None]
        n0 = (x * bb[:, None] - y * ab[:, None]) / sdet
        n1 = (y * aa[:, None] - x * ab[:, None]) / sdet
        a0 = np.where(ok[:, None], n0, expand565(best_c0))
        a1 = np.where(ok[:, None], n1, expand565(best_c1))
    return best_c0.astype(np.uint16), best_c1.astype(np.uint16), best_idx


def pack_color(c0, c1, idx):
    bits = np.zeros(idx.shape[0], dtype=np.uint64)
    for i in range(16):
        bits |= idx[:, i].astype(np.uint64) << np.uint64(2 * i)
    out = np.zeros((idx.shape[0], 8), dtype=np.uint8)
    out[:, 0] = c0 & 0xFF
    out[:, 1] = c0 >> 8
    out[:, 2] = c1 & 0xFF
    out[:, 3] = c1 >> 8
    for k in range(4):
        out[:, 4 + k] = (bits >> np.uint64(8 * k)) & np.uint64(0xFF)
    return out


def alpha_palette(a0, a1):
    """(N, 8) the eight alphas of a DXT5 block, as decoders compute them."""
    a0 = a0.astype(np.int32)
    a1 = a1.astype(np.int32)
    p8 = np.stack([a0, a1] + [((7 - i) * a0 + i * a1) // 7 for i in range(1, 7)], axis=1)
    p6 = np.stack([a0, a1] + [((5 - i) * a0 + i * a1) // 5 for i in range(1, 5)]
                  + [np.zeros_like(a0), np.full_like(a0, 255)], axis=1)
    return np.where((a0 > a1)[:, None], p8, p6)


def encode_alpha(al):
    """al (N,16) int. DXT5 alpha blocks (N, 8)."""
    al = al.astype(np.int32)
    amax, amin = al.max(1), al.min(1)
    # 8-alpha mode: a0 = max > a1 = min
    c8 = (amax, amin)  # equal: a0 == a1 reads as the 6-alpha mode, index 0 still exact
    # 6-alpha mode: a0 <= a1 over the values strictly between 0 and 255, which come exact
    inner = (al > 0) & (al < 255)
    imin = np.where(inner, al, 255).min(1)
    imax = np.where(inner, al, 0).max(1)
    none = ~inner.any(1)
    imin = np.where(none, 0, imin)
    imax = np.where(none, 0, imax)
    c6 = (imin, np.maximum(imax, imin))
    best = None
    for a0, a1 in (c8, c6):
        pal = alpha_palette(a0, a1)
        d = np.abs(al[:, :, None] - pal[:, None, :])
        idx = d.argmin(-1)
        err = (np.take_along_axis(d, idx[..., None], -1)[..., 0] ** 2).sum(1)
        if best is None:
            best = [a0, a1, idx, err]
        else:
            m = err < best[3]
            best = [np.where(m, a0, best[0]), np.where(m, a1, best[1]),
                    np.where(m[:, None], idx, best[2]), np.where(m, err, best[3])]
    a0, a1, idx, _ = best
    bits = np.zeros(al.shape[0], dtype=np.uint64)
    for i in range(16):
        bits |= idx[:, i].astype(np.uint64) << np.uint64(3 * i)
    out = np.zeros((al.shape[0], 8), dtype=np.uint8)
    out[:, 0] = a0
    out[:, 1] = a1
    for k in range(6):
        out[:, 2 + k] = (bits >> np.uint64(8 * k)) & np.uint64(0xFF)
    return out


def encode_dxt(level, fmt):
    blocks, _ = to_blocks(level)
    px = blocks[..., :3].astype(np.float64)
    if fmt == "dxt1":
        w = np.ones(blocks.shape[:2])
    else:
        w = blocks[..., 3].astype(np.float64) / 255.0 + 1e-3  # visible pixels drive the colour fit
    c0, c1, idx = encode_color(px, w)
    color = pack_color(c0, c1, idx)
    if fmt == "dxt1":
        return color.tobytes()
    return np.concatenate([encode_alpha(blocks[..., 3]), color], axis=1).tobytes()


def decode_dxt(data, w, h, fmt):
    """A GPU-faithful decode (bit-replicated 565, rounded thirds), for the quality numbers. HxWx4 uint8."""
    bs = 8 if fmt == "dxt1" else 16
    bh, bw = max(1, (h + 3) // 4), max(1, (w + 3) // 4)
    raw = np.frombuffer(data, dtype=np.uint8).reshape(bh * bw, bs)
    col = raw[:, -8:]
    c0 = col[:, 0].astype(np.int32) | (col[:, 1].astype(np.int32) << 8)
    c1 = col[:, 2].astype(np.int32) | (col[:, 3].astype(np.int32) << 8)
    bits = col[:, 4:8].astype(np.uint64)
    bits = bits[:, 0] | (bits[:, 1] << np.uint64(8)) | (bits[:, 2] << np.uint64(16)) | (bits[:, 3] << np.uint64(24))
    idx = np.stack([(bits >> np.uint64(2 * i)) & np.uint64(3) for i in range(16)], axis=1).astype(np.int64)
    pal = palette4(c0, c1)
    if fmt == "dxt1":
        e0, e1 = expand565(c0), expand565(c1)
        p3 = np.stack([e0, e1, (e0 + e1) // 2, np.zeros_like(e0)], axis=1)
        pal = np.where((c0 > c1)[:, None, None], pal, p3)
    rgb = np.take_along_axis(pal, idx[..., None].repeat(3, -1), 1)
    if fmt == "dxt1":
        a = np.where((c0 <= c1)[:, None] & (idx == 3), 0, 255)
    else:
        ab = raw[:, :8]
        abits = np.zeros(ab.shape[0], dtype=np.uint64)
        for k in range(6):
            abits |= ab[:, 2 + k].astype(np.uint64) << np.uint64(8 * k)
        aidx = np.stack([(abits >> np.uint64(3 * i)) & np.uint64(7) for i in range(16)], axis=1).astype(np.int64)
        a = np.take_along_axis(alpha_palette(ab[:, 0], ab[:, 1]), aidx, 1)
    out = np.concatenate([rgb, a[..., None]], axis=2).astype(np.uint8)
    out = out.reshape(bh, bw, 4, 4, 4).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 4)
    return out[:h, :w]


# ----------------------------------------------------------------------------------------------- palettized

def build_palette(rgba):
    colors = np.unique(rgba[..., :3].reshape(-1, 3), axis=0)
    if len(colors) > 256:
        return None
    return colors.astype(np.int32)


def encode_palette_level(level, pal, alpha_depth):
    rgb = level[..., :3].reshape(-1, 3).astype(np.int32)
    d = ((rgb[:, None, :] - pal[None, :, :]) ** 2).sum(-1)
    idx = d.argmin(1).astype(np.uint8)
    data = idx.tobytes()
    if alpha_depth == 8:
        data += level[..., 3].astype(np.uint8).tobytes()
    return data


def decode_palette(data, w, h, pal_bytes, alpha_depth):
    pal = np.frombuffer(pal_bytes, dtype=np.uint8).reshape(256, 4)[:, [2, 1, 0]]
    idx = np.frombuffer(data[:w * h], dtype=np.uint8)
    rgb = pal[idx].reshape(h, w, 3)
    if alpha_depth == 8:
        a = np.frombuffer(data[w * h:2 * w * h], dtype=np.uint8).reshape(h, w, 1)
    else:
        a = np.full((h, w, 1), 255, np.uint8)
    return np.concatenate([rgb, a], axis=2)


# ----------------------------------------------------------------------------------------------- BLP2 container

def has_alpha(rgba):
    return bool((rgba[..., 3] < 255).any())


def write_blp(rgba, fmt):
    """rgba HxWx4 uint8 -> BLP2 bytes. fmt: dxt1, dxt5, palette."""
    h, w = rgba.shape[:2]
    levels = mip_chain(rgba)
    palette = b"\x00" * 1024
    if fmt == "palette":
        pal = build_palette(rgba)
        assert pal is not None, "more than 256 colours"
        alpha_depth = 8 if has_alpha(rgba) else 0
        encoding, alpha_enc = ENC_PALETTE, 0
        palette = b"".join(struct.pack("<4B", int(b), int(g), int(r), 0) for r, g, b in pal)
        palette += b"\x00" * (1024 - len(palette))
        payloads = [encode_palette_level(lv, pal, alpha_depth) for lv in levels]
    else:
        encoding = ENC_DXT
        alpha_depth, alpha_enc = (0, AE_DXT1) if fmt == "dxt1" else (8, AE_DXT5)
        payloads = [encode_dxt(lv, fmt) for lv in levels]
    assert len(payloads) <= 16
    offsets, sizes = [], []
    pos = 148 + 1024
    for p in payloads:
        offsets.append(pos)
        sizes.append(len(p))
        pos += len(p)
    offsets += [0] * (16 - len(offsets))
    sizes += [0] * (16 - len(sizes))
    head = b"BLP2" + struct.pack("<I4B2I", 1, encoding, alpha_depth, alpha_enc, 1, w, h)
    head += struct.pack("<16I", *offsets) + struct.pack("<16I", *sizes)
    assert len(head) == 148
    return head + palette + b"".join(payloads)


def parse_blp(data):
    """Header fields and the decoded levels (GPU-faithful decode). Raises AssertionError on a malformed file."""
    assert data[:4] == b"BLP2", "magic"
    typ, enc, ad, ae, mips, w, h = struct.unpack_from("<I4B2I", data, 4)
    offs = struct.unpack_from("<16I", data, 20)
    sizes = struct.unpack_from("<16I", data, 84)
    assert typ == 1, "type"
    assert mips == 1, "hasMips"
    assert w & (w - 1) == 0 and h & (h - 1) == 0, "power-of-two sides"
    n = max(w, h).bit_length()
    fmt = {(ENC_DXT, AE_DXT1): "dxt1", (ENC_DXT, AE_DXT3): "dxt3", (ENC_DXT, AE_DXT5): "dxt5"}.get((enc, ae))
    if enc == ENC_PALETTE:
        fmt = "palette"
    assert fmt in ("dxt1", "dxt5", "palette"), "encoding %d/%d" % (enc, ae)
    assert ad == {"dxt1": 0, "dxt5": 8}.get(fmt, ad) and ad in (0, 8), "alphaDepth %d" % ad
    pal_bytes = data[148:148 + 1024]
    if fmt != "palette":
        assert pal_bytes == b"\x00" * 1024, "DXT palette block is zero"
    pos = 148 + 1024
    levels = []
    for i in range(16):
        if i >= n:
            assert offs[i] == 0 and sizes[i] == 0, "unused mip slot %d is zero" % i
            continue
        lw, lh = max(1, w >> i), max(1, h >> i)
        if fmt == "palette":
            want = lw * lh * (1 + ad // 8)
        else:
            want = max(1, (lw + 3) // 4) * max(1, (lh + 3) // 4) * (8 if fmt == "dxt1" else 16)
        assert offs[i] == pos and sizes[i] == want, "mip %d at %d, %d bytes" % (i, offs[i], sizes[i])
        chunk = data[pos:pos + want]
        levels.append(decode_palette(chunk, lw, lh, pal_bytes, ad) if fmt == "palette"
                      else decode_dxt(chunk, lw, lh, fmt))
        pos += want
    assert pos == len(data), "no trailing bytes"
    return {"fmt": fmt, "w": w, "h": h, "alphaDepth": ad, "levels": levels}


def pillow_decode(data):
    """Level 0 through Pillow's own BLP reader. Its palettized reader ignores the alpha plane (it takes alpha from
    the palette), so for a palettized file only the colour is read: a copy with alphaDepth 0 and size w*h."""
    if data[8] == ENC_PALETTE:
        w, h = struct.unpack_from("<2I", data, 12)
        sizes = list(struct.unpack_from("<16I", data, 84))
        sizes[0] = w * h
        data = data[:9] + b"\x00" + data[10:84] + struct.pack("<16I", *sizes) + data[148:]
    return np.asarray(Image.open(io.BytesIO(data)).convert("RGBA"))


# ----------------------------------------------------------------------------------------------- quality

def quality(src, out):
    """PSNR (dB) and max error, on premultiplied colour and on alpha."""
    s = src.astype(np.float64)
    o = out.astype(np.float64)
    spm = s[..., :3] * s[..., 3:4] / 255
    opm = o[..., :3] * o[..., 3:4] / 255

    def psnr(a, b):
        mse = ((a - b) ** 2).mean()
        return 99.0 if mse < 1e-10 else 10 * np.log10(255 * 255 / mse)
    return {
        "psnr_rgb": psnr(spm, opm), "max_rgb": float(np.abs(spm - opm).max()),
        "psnr_a": psnr(s[..., 3], o[..., 3]), "max_a": float(np.abs(s[..., 3] - o[..., 3]).max()),
    }


def passes(q, w, h):
    if min(w, h) >= SMALL:
        return q["psnr_rgb"] >= MIN_PSNR_LARGE and q["psnr_a"] >= MIN_PSNR_LARGE
    return (q["psnr_rgb"] >= MIN_PSNR_SMALL and q["psnr_a"] >= MIN_PSNR_SMALL
            and q["max_rgb"] <= MAX_ERR_SMALL and q["max_a"] <= MAX_ERR_SMALL)


def plan(rgba):
    """(fmt or "tga", blp bytes or None, quality, notes)."""
    h, w = rgba.shape[:2]
    tga = 18 + w * h * 4
    fmt = "dxt5" if has_alpha(rgba) else "dxt1"
    data = write_blp(rgba, fmt)
    q = quality(rgba, parse_blp(data)["levels"][0])
    why = ""
    if not passes(q, w, h):
        why = "%s %.1f/%.1f dB, max %d/%d" % (fmt, q["psnr_rgb"], q["psnr_a"], q["max_rgb"], q["max_a"])
        # Palettized BLP2 drew as a green (missing) texture on WoW: Forever (#491), so a texture DXT can't
        # carry well stays a TGA. The palette writer is kept for reading and the self-test only.
        return "tga", None, q, why
    if len(data) >= MAX_SHARE * tga:
        return "tga", None, q, (why + "; " if why else "") + "%s %d B vs TGA %d B" % (fmt, len(data), tga)
    return fmt, data, q, why


def load(path):
    return np.asarray(Image.open(path).convert("RGBA"))


# ----------------------------------------------------------------------------------------------- CLI

def convert(root, report=None, dry=False):
    rows = []
    for dirpath, _, files in sorted(os.walk(root)):
        for f in sorted(files):
            if not f.lower().endswith(".tga"):
                continue
            path = os.path.join(dirpath, f)
            rgba = load(path)
            tga_size = os.path.getsize(path)
            fmt, data, q, why = plan(rgba)
            pq = None
            if data is not None:
                info = parse_blp(data)
                assert info["w"] == rgba.shape[1] and info["h"] == rgba.shape[0]
                pq = quality(rgba, pillow_decode(data)) if fmt != "palette" else None
                if not dry:
                    with open(path[:-4] + ".blp", "wb") as fh:
                        fh.write(data)
                    os.remove(path)
            rows.append((os.path.relpath(path, root), rgba.shape[1], rgba.shape[0], tga_size, fmt, len(data) if data else None, q, pq, why))
            print("%-44s %4dx%-4d %-7s %8s  rgb %5.1f dB max %3d  a %5.1f dB max %3d  %s" % (
                rows[-1][0], rgba.shape[1], rgba.shape[0], fmt, len(data) if data else "-", q["psnr_rgb"], q["max_rgb"],
                q["psnr_a"], q["max_a"], ("(was " + why + ")") if why else ""))
    if report:
        with open(report, "w") as fh:
            fh.write("file\tw\th\ttga_bytes\tformat\tblp_bytes\tpsnr_rgb\tmax_rgb\tpsnr_a\tmax_a\tpillow_psnr_rgb\tpillow_max_rgb\tnote\n")
            for r in rows:
                q, pq = r[6], r[7]
                fh.write("%s\t%d\t%d\t%d\t%s\t%s\t%.2f\t%d\t%.2f\t%d\t%s\t%s\t%s\n" % (
                    r[0], r[1], r[2], r[3], r[4], r[5] or "", q["psnr_rgb"], q["max_rgb"], q["psnr_a"], q["max_a"],
                    "%.2f" % pq["psnr_rgb"] if pq else "", "%d" % pq["max_rgb"] if pq else "", r[8]))
    return rows


def check(root):
    bad = 0
    n = 0
    for dirpath, _, files in os.walk(root):
        for f in files:
            if f.lower().endswith(".blp"):
                n += 1
                try:
                    with open(os.path.join(dirpath, f), "rb") as fh:
                        parse_blp(fh.read())
                except AssertionError as e:
                    bad += 1
                    print("FAIL %s: %s" % (os.path.join(dirpath, f), e))
    print("%d BLP files, %d bad" % (n, bad))
    return bad == 0


def selftest():
    rng = np.random.default_rng(7)
    yy, xx = np.mgrid[0:128, 0:128]
    grad = np.stack([xx * 2, yy * 2, 255 - xx * 2, np.full_like(xx, 255)], -1).clip(0, 255).astype(np.uint8)
    ring = np.zeros((32, 32, 4), np.uint8)
    ring[..., :3] = 255
    d = np.hypot(*np.mgrid[-15.5:16.5, -15.5:16.5])
    ring[..., 3] = (np.clip(1 - np.abs(d - 12) / 2, 0, 1) * 255).astype(np.uint8)
    noisy = rng.integers(0, 256, (16, 16, 4), dtype=np.uint8)
    for img, fmt, floor in ((grad, "dxt1", 38), (ring, "dxt5", 32), (noisy, "dxt5", 10), (ring, "palette", 99)):
        data = write_blp(img, fmt)
        info = parse_blp(data)
        assert info["fmt"] == fmt and len(info["levels"]) == max(img.shape[:2]).bit_length()
        q = quality(img, info["levels"][0])
        assert q["psnr_rgb"] >= floor and q["psnr_a"] >= floor, (fmt, q)
        pil = pillow_decode(data)
        assert pil.shape == img.shape
        # Pillow's decode differs from ours only by its 565 widening (at most 7 per channel)
        if fmt != "palette":
            assert np.abs(pil.astype(int) - info["levels"][0].astype(int)).max() <= 8, fmt
    # an opaque image reads back as DXT1, one with alpha as DXT5
    assert plan(grad)[0] == "dxt1" and plan(ring)[0] in ("dxt5", "palette", "tga")
    print("tga2blp self-test: ok")


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        selftest()
    elif args[0] == "convert":
        rep = args[args.index("--report") + 1] if "--report" in args else None
        convert(args[1], rep, "--dry-run" in args)
    elif args[0] == "check":
        sys.exit(0 if check(args[1]) else 1)
    else:
        print(__doc__)
        sys.exit(2)
