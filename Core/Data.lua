----------------------------------------------------------------------
-- Guild OS - Static Game Data
-- Color palettes, class colors, item quality colors, gear slot tables.
-- Loaded immediately after Core.lua so all modules can reference these.
----------------------------------------------------------------------

-- UI color constants
-- ── The Salão's palette (specs/salao/fase3.md) ───────────────────────
-- The approved mockup's: dark wood and bronze around parchment cards, the
-- game's yellow and a softer gold for what is chosen, a crimson primary
-- button. Violet only ever means epic item quality. Class and item-quality
-- colours never live here; they come from the game.
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local function rgb(r, g, b, a) return { r = r, g = g, b = b, a = a or 1 } end
local function hex(h, a)
    return rgb(tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a)
end

-- A legacy key gets its own copy, so code that tweaks a colour in place can
-- never recolour the token behind it.
local function alias(t, a) return rgb(t.r, t.g, t.b, a or t.a) end

local T = {
    bg       = hex("24170d"),  -- the window, behind the wood
    panel    = hex("2a1a0d"),  -- the room's entry strip, a dark tile, a column header
    popup    = hex("1a1009"),  -- popup, dropdown, tooltip, footer, a round tool
    well     = hex("120b06"),  -- a field, a table body, an inset on the wood
    line     = hex("3a2a17"),  -- a row's line and a separator on the wood
    lineHi   = hex("6b5326"),  -- the metal: a control's, a dark card's and the frame's border
    text     = hex("f6e9cf"),  -- the ink on the wood
    textSoft = hex("cdb98e"),  -- supporting text on the wood
    label    = hex("bba57a"),  -- a caption, the footer
    labelDim = hex("9e8f77"),  -- a secondary caption
    disabled = hex("5b5348"),  -- disabled text, an offline dot
    gold     = hex("ffd100"),  -- the game's yellow: the guild's name, the open room, a table's header
    goldHover  = hex("ffe04d"),
    goldActive = hex("d9b200"),
    onGold   = hex("3b2512"),  -- text on gold
    ok       = hex("7dd88f"),  -- present, online, confirmed
    danger   = hex("ef7b72"),  -- absence, penalty, kick, ban, error
    warn     = hex("e89a5a"),  -- a score between ok and danger
    info     = hex("5b93cf"),  -- the tank role, a link to the site, sync
    epic     = hex("a86fe0"),  -- epic item quality, nothing else
    -- The Salão's own (fase 3).
    gold2     = hex("ffd77a"),  -- the soft gold: a chosen pill, a dark card's title, an avatar's ring
    metal2    = hex("c9a24a"),  -- the bright metal: the frame's inner line, the crest's ring
    door      = hex("e6d2a5"),  -- a room's door, an entry pill at rest
    wood      = hex("3b2614"),  -- the open door, the wood's first board
    crimson   = hex("b0261b"),  -- the primary button (its light falls to #6a0f08)
    crimsonLine = hex("d6a84b"),
    crimsonInk  = hex("ffe08a"),
    count     = hex("c0392b"),  -- a red count on a door or an entry
    darkButton  = hex("3a2c17"),  -- the dark button (its light falls to #20180d)
    darkInk     = hex("f2d68a"),
    darkCard  = rgb(10 / 255, 5 / 255, 2 / 255, 0.55),  -- a dark card on the wood
    crest     = hex("6b1c12"),  -- the crest's disc in the title bar
    entryLine = hex("4a3519"),  -- the line under the room's strip of entries
    crestInk  = hex("ffd24a"),  -- the crest's letter
    close     = hex("c3271d"),  -- the close button
    closeLine = hex("d6a84b"),  -- the close button's ring
    -- The parchment cards: the paper, its ink and its softer ink, its lines, its title and its shadowed edge.
    paper      = hex("f3e4c2"),
    paperInk   = hex("3a2a17"),
    paperSoft  = hex("6f5a3c"),
    paperLine  = hex("dcc79c"),
    paperRule  = hex("c9b48a"),
    paperTitle = hex("6b1d0e"),
    paperEdge  = hex("b49867"),
    paperLight = hex("fffaf0"),  -- a field and a pinned note on the paper
    paperLink  = hex("8a5a20"),
    quiet      = hex("fff6de"),  -- the quiet button, cream on the paper (its light falls to #e8d3a6)
    quietInk   = hex("5a3b17"),
    -- The paper's own shades, named so dark mode reaches them (they were literals in the screens).
    paperBox   = rgb(0.937, 0.878, 0.741),  -- the paper's darker box: a metric chip, a pinned notice, a first's card
    paperShade = rgb(0.878, 0.8, 0.624),    -- a row's rule in the kit, a step's pill at rest
    paperOff   = rgb(0.835, 0.776, 0.651),  -- a disabled button's fill on the paper
    paperOffInk = rgb(0.45, 0.40, 0.33),    -- a disabled button's label on the paper (about 60% contrast)
    paperMark  = hex("6f5a3c"),  -- a glyph's or a badge's fill under white, in the paper's brown
    paperMarkTitle = hex("6b1d0e"),  -- a glyph's fill under white, in the paper's title red
}

local ACCENT_DIM  = 0.54  -- dimmed gold for secondary marks
local ACCENT_WASH = 0.14  -- alpha of the faint gold wash

GuildOS.Colors = {
    bg = T.bg, panel = T.panel, popup = T.popup, well = T.well,
    line = T.line, lineHi = T.lineHi,
    text = T.text, textSoft = T.textSoft, label = T.label, labelDim = T.labelDim,
    disabled = T.disabled,
    gold = T.gold, goldHover = T.goldHover, goldActive = T.goldActive, onGold = T.onGold,
    ok = T.ok, danger = T.danger, warn = T.warn, info = T.info, epic = T.epic,
    gold2 = T.gold2, metal2 = T.metal2, door = T.door, wood = T.wood, crimson = T.crimson,
    crimsonLine = T.crimsonLine, crimsonInk = T.crimsonInk, count = T.count, darkCard = T.darkCard,
    darkButton = T.darkButton, darkInk = T.darkInk, crest = T.crest, entryLine = T.entryLine,
    crestInk = T.crestInk, close = T.close, closeLine = T.closeLine,
    paper = T.paper, paperInk = T.paperInk, paperSoft = T.paperSoft, paperLine = T.paperLine,
    paperRule = T.paperRule, paperTitle = T.paperTitle, paperEdge = T.paperEdge, paperLight = T.paperLight,
    paperLink = T.paperLink, quiet = T.quiet, quietInk = T.quietInk,
    paperBox = T.paperBox, paperShade = T.paperShade, paperOff = T.paperOff, paperOffInk = T.paperOffInk,
    paperMark = T.paperMark, paperMarkTitle = T.paperMarkTitle,

    -- Legacy keys. Screens older than the Forever skin still read these; each
    -- one points at the token that plays its role now. New code uses the tokens.
    silver     = alias(T.textSoft),
    textDim    = alias(T.label),
    white      = rgb(1, 1, 1),        -- pure white: vertex resets on icons and textures
    border     = alias(T.line),
    separator  = alias(T.line),
    accent     = alias(T.gold),
    accentDim  = rgb(T.gold.r * ACCENT_DIM, T.gold.g * ACCENT_DIM, T.gold.b * ACCENT_DIM),
    accentSoft = alias(T.gold, ACCENT_WASH),
    headerBg   = alias(T.panel),
    bg0        = alias(T.well),
    bg1        = alias(T.well),
    bg2        = alias(T.panel),
    panelDark  = alias(T.well),
    row1       = alias(T.well),
    row2       = alias(T.bg),         -- faint zebra until tables get 1px separators (#15)
    rowHover   = alias(T.panel),
    red        = alias(T.danger),
    green      = alias(T.ok),
    blue       = alias(T.info),
    online     = alias(T.ok),
    offline    = alias(T.disabled),
}

-- The legacy keys and the token each copies, so a style can re-point the palette in place
-- (issue #122): every module that captured `local C = GuildOS.Colors`, or one of its colours, sees it.
local ALIASES = {
    silver = { "textSoft" }, textDim = { "label" }, border = { "line" }, separator = { "line" },
    accent = { "gold" }, accentDim = { "gold", dim = ACCENT_DIM }, accentSoft = { "gold", a = ACCENT_WASH },
    headerBg = { "panel" }, bg0 = { "well" }, bg1 = { "well" }, bg2 = { "panel" }, panelDark = { "well" },
    row1 = { "well" }, row2 = { "bg" }, rowHover = { "panel" },
    red = { "danger" }, green = { "ok" }, blue = { "info" }, online = { "ok" }, offline = { "disabled" },
}

-- Re-point the named tokens in place, then every legacy key from its token.
function GuildOS:RepointColors(tokens)
    local C = GuildOS.Colors
    for key, v in pairs(tokens) do
        local t = C[key]
        if t then t.r, t.g, t.b, t.a = v.r, v.g, v.b, v.a or 1 end
    end
    for key, how in pairs(ALIASES) do
        local src, t, k = C[how[1]], C[key], how.dim or 1
        t.r, t.g, t.b, t.a = src.r * k, src.g * k, src.b * k, how.a or src.a
    end
end

-- ── Dark mode (Settings > Interface, GuildOSDB.darkMode) ──────────────
-- "Nothing changes but the white": the wood, the gold, the layout and the art stay; the parchment's tokens take a
-- darker paper with a light ink. Style:Resolve switches them at ADDON_LOADED, before any frame is drawn, by
-- writing into the very tables above, so every module that captured `C` or one of its colours sees it. A
-- screen's own paper shade (one this file does not name) is made with GuildOS:PaperShade or GuildOS:PaperInk
-- and follows the same switch.
GuildOS.PAPER_KEYS = {
    "paper", "paperInk", "paperSoft", "paperLine", "paperRule", "paperTitle", "paperEdge", "paperLight",
    "paperLink", "quiet", "quietInk", "paperBox", "paperShade", "paperOff", "paperOffInk", "paperMark", "paperMarkTitle",
}
local LIGHT_PAPER = {}
for _, k in ipairs(GuildOS.PAPER_KEYS) do LIGHT_PAPER[k] = rgb(T[k].r, T[k].g, T[k].b, T[k].a) end
local DARK_PAPER = {
    paper      = hex("3a2f22"),
    paperLight = hex("463828"),  -- a field and a pinned note: a step lighter than the paper
    paperInk   = hex("ecdcb8"),
    paperSoft  = hex("c2ad85"),
    paperLine  = hex("604c37"),
    paperRule  = hex("6b5840"),
    paperTitle = hex("f0b46a"),  -- the dark red title becomes a warm gold
    paperEdge  = hex("241a10"),
    paperLink  = hex("e6b866"),
    quiet      = hex("4a3a28"),
    quietInk   = hex("f2e2bc"),
    paperBox   = hex("30261a"),  -- the darker box stays darker than the paper
    paperShade = hex("54432f"),
    paperOff   = hex("2e251a"),
    paperOffInk = hex("8f7f64"),
    paperMark  = hex("7a6040"),
    paperMarkTitle = hex("a03c1e"),
}
GuildOS.PaperPalettes = { light = LIGHT_PAPER, dark = DARK_PAPER }

-- The wood in dark mode: ebony. The boards' texture takes EBONY as its tint (Style:Texture) and the wood's flat
-- tokens a near-black brown; the ink on the wood (text, textSoft, the gold) does not move, and reads better on it.
GuildOS.WOOD_KEYS = { "bg", "panel", "popup", "well", "line" }
local LIGHT_WOOD = {}
for _, k in ipairs(GuildOS.WOOD_KEYS) do LIGHT_WOOD[k] = rgb(T[k].r, T[k].g, T[k].b, T[k].a) end
local DARK_WOOD = {
    bg    = hex("120c08"),
    panel = hex("17100b"),
    popup = hex("0e0906"),
    well  = hex("090604"),
    line  = hex("2b2017"),
}
GuildOS.WoodPalettes = { light = LIGHT_WOOD, dark = DARK_WOOD }
GuildOS.EBONY = rgb(0.36, 0.31, 0.29)   -- the boards' tint: dark, a little cold, the grain still showing

local function lin(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
local function lum(c) return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) end
local function contrast(a, b)
    local la, lb = lum(a), lum(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
end
local READS = 4.6   -- UI/Helpers.lua's PAPER_CONTRAST: the least a text on the paper reads at

-- Whether the paper is the dark one now.
function GuildOS:IsDarkPaper() return GuildOS.darkPaper == true end

-- r, g, b made to read at 4.6:1 on both the paper and its light field, hue kept: darkened on the light paper,
-- lightened (towards white) on the dark one. Unchanged when it already reads.
function GuildOS.PaperReadable(r, g, b)
    local C = GuildOS.Colors
    local c = { r = r or 0, g = g or 0, b = b or 0 }
    local dark = GuildOS.darkPaper == true
    for _ = 1, 60 do
        if contrast(c, C.paper) >= READS and contrast(c, C.paperLight) >= READS then break end
        if dark then
            c.r, c.g, c.b = c.r + (1 - c.r) * 0.06, c.g + (1 - c.g) * 0.06, c.b + (1 - c.b) * 0.06
        else
            c.r, c.g, c.b = c.r * 0.94, c.g * 0.94, c.b * 0.94
        end
    end
    return c.r, c.g, c.b
end

-- A screen's own paper shades: { c = the table it draws with, light = rgb, dark = rgb or nil, wood = token or nil }.
GuildOS.PaperShades = {}
local function clamp01(x) return x < 0 and 0 or (x > 1 and 1 or x) end
local function follow(s)
    local v
    if GuildOS.darkPaper and s.wood then
        local r, g, b = GuildOS.PaperReadable(s.wood.r, s.wood.g, s.wood.b)
        v = rgb(r, g, b)
    else
        v = GuildOS.darkPaper and s.dark or s.light
        if GuildOS.skin and GuildOS.skin ~= "salao" then
            if s.wood then
                -- An ink on another skin's light paper: kept, made to read on it.
                local r, g, b = GuildOS.PaperReadable(v.r, v.g, v.b)
                v = rgb(r, g, b)
            else
                -- A shade drawn for the parchment: the same step away from that skin's paper.
                local base, cur = (GuildOS.darkPaper and DARK_PAPER or LIGHT_PAPER).paper, GuildOS.Colors.paper
                v = rgb(clamp01(cur.r + v.r - base.r), clamp01(cur.g + v.g - base.g), clamp01(cur.b + v.b - base.b))
            end
        end
    end
    s.c.r, s.c.g, s.c.b = v.r, v.g, v.b
end

-- A fill or a line of the paper's that has no token (a chosen day's warm paper, a poll's bar): `light` on the
-- parchment, `dark` (hex) on the dark one. Returns the colour table to draw with; keep it, it follows the mode.
function GuildOS:PaperShade(light, dark)
    local s = { c = hex(light), light = hex(light), dark = hex(dark) }
    GuildOS.PaperShades[#GuildOS.PaperShades + 1] = s
    follow(s)
    return s.c
end

-- An ink of the paper's (a state's deep green, a maybe's amber): `light` (hex) on the parchment; on the dark one
-- the wood's own colour for it (`wood`, a token such as C.ok), lightened where it would not read.
function GuildOS:PaperInk(light, wood)
    local s = { c = hex(light), light = hex(light), wood = wood }
    GuildOS.PaperShades[#GuildOS.PaperShades + 1] = s
    follow(s)
    return s.c
end

-- Who repaints a table of its own when the paper changes (UI/Helpers.lua's inks): fn(dark).
GuildOS.PaperListeners = {}
function GuildOS:OnPaperChange(fn) GuildOS.PaperListeners[#GuildOS.PaperListeners + 1] = fn end

-- Switch the paper: every paper token, every screen's paper shade and every listener's table, in place. Nothing
-- else in the palette moves. Called by Style:Resolve before anything is drawn; frames already drawn keep their
-- colours until a reload.
function GuildOS:SetDarkPaper(on)
    return GuildOS:SetSkin(GuildOS.skin or "salao", on)
end

-- ── Skins (Settings > Interface, GuildOSDB.skin) ─────────────────────
-- A skin is a set of palette tokens, its own art (Core/Style.lua) and its own title and number faces. The Salão is
-- the palette above. The Engenhoca ("Gizmo") is the goblins' vault, flat: graphite plates with polished copper trim,
-- an emerald primary button, light (enamel) or dark (graphite) cards. Every skin names every token: the base ones
-- here, the wood's and the paper's in each mode (tools/skins.lua checks it, and that the inks read).
local SALAO_BASE = {}
for k, v in pairs(T) do
    if not LIGHT_PAPER[k] and not LIGHT_WOOD[k] then SALAO_BASE[k] = rgb(v.r, v.g, v.b, v.a) end
end
GuildOS.SKIN_BASE_KEYS = {}
for k in pairs(SALAO_BASE) do GuildOS.SKIN_BASE_KEYS[#GuildOS.SKIN_BASE_KEYS + 1] = k end
table.sort(GuildOS.SKIN_BASE_KEYS)

local GIZMO_BASE = {
    lineHi   = hex("a8622f"),  -- the copper: a control's, a dark card's and the frame's border
    text     = hex("ecebe6"),
    textSoft = hex("b0b4b1"),
    label    = hex("a3a8a5"),
    labelDim = hex("8f9592"),
    disabled = hex("575d60"),
    gold     = hex("f0b46e"),  -- the polished copper's light: the guild's name, the open room, a table's header
    goldHover  = hex("f6c58a"),
    goldActive = hex("d99a52"),
    onGold   = hex("1c0f05"),
    ok       = hex("4fd18c"),
    danger   = hex("ef7b72"),
    warn     = hex("e89a5a"),
    info     = hex("5b93cf"),
    epic     = hex("a86fe0"),
    gold2     = hex("f4c48a"),  -- a chosen pill, a dark card's title
    metal2    = hex("e8a26c"),  -- the bright copper: the frame's inner line, the crest's ring
    door      = hex("cfd2cf"),
    wood      = hex("262b2e"),  -- the open door
    crimson   = hex("17804a"),  -- the primary button: emerald (its light falls to 62%)
    crimsonLine = hex("57d18f"),
    crimsonInk  = hex("f2fff6"),
    count     = hex("d8452f"),
    darkButton  = hex("2f3538"),
    darkInk     = hex("f4c48a"),
    darkCard  = rgb(10 / 255, 12 / 255, 13 / 255, 0.72),
    crest     = hex("262b2e"),
    entryLine = hex("33393d"),
    crestInk  = hex("4fd18c"),
    close     = hex("8e2b1f"),
    closeLine = hex("e8a26c"),
}
local GIZMO_WOOD = {
    light = { bg = hex("16191b"), panel = hex("1e2225"), popup = hex("131618"), well = hex("0e1011"), line = hex("2f3538") },
    dark  = { bg = hex("0e1011"), panel = hex("141719"), popup = hex("0b0d0e"), well = hex("070809"), line = hex("262b2e") },
}
local GIZMO_PAPER = {
    light = {
        paper = hex("ecebe6"), paperLight = hex("f8f7f3"), paperInk = hex("1c1f21"), paperSoft = hex("53595b"),
        paperLine = hex("d3d1c9"), paperRule = hex("b3b1a9"), paperTitle = hex("8c4317"), paperEdge = hex("8b8f8c"),
        paperLink = hex("8a4a1c"), quiet = hex("f8f7f3"), quietInk = hex("1c1f21"), paperBox = hex("e1dfd7"),
        paperShade = hex("d6d4cc"), paperOff = hex("d6d4cd"), paperOffInk = hex("62676a"), paperMark = hex("53595b"),
        paperMarkTitle = hex("8c4317"),
    },
    dark = {
        paper = hex("22272a"), paperLight = hex("2b3135"), paperInk = hex("e6e7e3"), paperSoft = hex("a9afae"),
        paperLine = hex("3d4448"), paperRule = hex("50585c"), paperTitle = hex("f0aa6c"), paperEdge = hex("5a6266"),
        paperLink = hex("f0b46e"), quiet = hex("343b3f"), quietInk = hex("eceeea"), paperBox = hex("1c2023"),
        paperShade = hex("3a4246"), paperOff = hex("1f2326"), paperOffInk = hex("858b8a"), paperMark = hex("4c5357"),
        paperMarkTitle = hex("93471a"),
    },
}
GuildOS.SkinPalettes = {
    salao     = { base = SALAO_BASE, wood = { light = LIGHT_WOOD, dark = DARK_WOOD }, paper = { light = LIGHT_PAPER, dark = DARK_PAPER },
                  woodTint = { dark = GuildOS.EBONY } },
    engenhoca = { base = GIZMO_BASE, wood = GIZMO_WOOD, paper = GIZMO_PAPER, woodTint = { dark = rgb(0.62, 0.64, 0.66) } },
}

-- Switch the skin and its paper: every token, every screen's paper shade and every listener's table, in place, and
-- the faces (GuildOS:SetSkinFonts). Called by Style:Resolve before anything is drawn; frames already drawn keep their
-- colours until a reload. An unknown skin is the Salão.
function GuildOS:SetSkin(id, dark)
    local P = GuildOS.SkinPalettes[id] or GuildOS.SkinPalettes.salao
    GuildOS.skin = GuildOS.SkinPalettes[id] and id or "salao"
    GuildOS.darkPaper = dark and true or false
    local mode = GuildOS.darkPaper and "dark" or "light"
    local C = GuildOS.Colors
    for k, v in pairs(P.base) do
        local t = C[k]
        if t then t.r, t.g, t.b, t.a = v.r, v.g, v.b, v.a or 1 end
    end
    local from = P.paper[mode]
    for _, k in ipairs(GuildOS.PAPER_KEYS) do
        local t, v = C[k], from[k]
        t.r, t.g, t.b, t.a = v.r, v.g, v.b, v.a or 1
    end
    -- The wood's tokens, then every legacy key copied from them (border, headerBg, row2…), as RepointColors does.
    GuildOS:RepointColors(P.wood[mode])
    -- The boards' and the title bar's tint (Style:Texture), or none.
    GuildOS.WoodTint = P.woodTint and P.woodTint[mode] or nil
    if GuildOS.SetSkinFonts then GuildOS:SetSkinFonts(GuildOS.skin) end
    for _, s in ipairs(GuildOS.PaperShades) do follow(s) end
    for _, fn in ipairs(GuildOS.PaperListeners) do fn(GuildOS.darkPaper) end
    return GuildOS.darkPaper
end

-- Fonts (specs/salao/fase3.md). The mockup's three, under the SIL Open Font License, in Media/Fonts with
-- their licences: Cinzel Bold for titles (the guild's name, a card's title, a table's header, a number in a
-- tile), Alegreya Sans for the interface (regular, medium, bold) and Alegreya for reading (a note, a message).
-- Cinzel and Alegreya ship as variable fonts and WoW reads only a variable font's default instance, so the
-- files here are static instances cut with fontTools (Cinzel at 700, Alegreya at 400).
-- The Salão's phase 1 drew everything in the game's font (#445); phase 3 reverses that on purpose: the
-- game's font with the game's art read as generic Forever, and IBM Plex as a dashboard.
local MEDIA = GuildOS.MEDIA or "Interface\\AddOns\\GuildOS\\Media\\"   -- Core/Config.lua (a harness may load this without it)
local FONT_DIR   = MEDIA .. "Fonts\\"
local TITLE      = FONT_DIR .. "Cinzel-Bold.ttf"
local UI_REGULAR = FONT_DIR .. "AlegreyaSans-Regular.ttf"
local UI_MEDIUM  = FONT_DIR .. "AlegreyaSans-Medium.ttf"
local UI_BOLD    = FONT_DIR .. "AlegreyaSans-Bold.ttf"
local READING    = FONT_DIR .. "Alegreya-Regular.ttf"
-- The Engenhoca's faces (SIL Open Font License, Media/Fonts): Chakra Petch SemiBold for titles, IBM Plex Mono Medium
-- for the numbers of a tile and a countdown, read off like a gauge.
local GIZMO_TITLE = FONT_DIR .. "ChakraPetch-SemiBold.ttf"
local GIZMO_NUM   = FONT_DIR .. "IBMPlexMono-Medium.ttf"
GuildOS.FONT_DIR = FONT_DIR

GuildOS.Fonts = {
    title = TITLE, ui = UI_REGULAR, uiMedium = UI_MEDIUM, uiBold = UI_BOLD, read = READING,
    -- The names older readers know, on the faces that play their part now.
    sans = UI_REGULAR, sansMedium = UI_MEDIUM, sansStrong = UI_BOLD, mono = UI_REGULAR, monoStrong = UI_BOLD,

    -- Roles. A title is never upper case and never letter-spaced: Cinzel's small capitals are the look.
    wordmark     = { file = TITLE,      size = 16 },
    windowTitle  = { file = TITLE,      size = 15 },
    sectionTitle = { file = TITLE,      size = 15 },   -- UI.SP.TITLE (#449)
    colHeader    = { file = TITLE,      size = 11 },   -- UI.SP.META
    metricValue  = { file = TITLE,      size = 18 },
    countdown    = { file = TITLE,      size = 36 },
    body         = { file = UI_REGULAR, size = 13 },
    memberName   = { file = UI_MEDIUM,  size = 13 },
    itemName     = { file = UI_BOLD,    size = 14 },
    button       = { file = UI_BOLD,    size = 12 },
    caption      = { file = UI_REGULAR, size = 11 },
    tableNum     = { file = UI_REGULAR, size = 12 },
    badge        = { file = UI_BOLD,    size = 11 },
    reading      = { file = READING,    size = 13 },

    normal = UI_REGULAR,
    number = UI_REGULAR,
}

local UI_MIN    = 11  -- Alegreya Sans reads poorly below this at UI scale 1.0
local TITLE_MIN = 10  -- Cinzel's small capitals read down to here
-- Alegreya Sans is smaller on its body than the fonts the screens were laid out with: a size a screen asks
-- for draws this much larger, so a 12 reads as a 12 did.
local UI_BUMP   = 1

-- Korean and Chinese clients (issue #103): none of the three has Hangul or Han, so every character, guild,
-- item and zone name the client gave in those languages would draw as boxes. There the client's own fonts
-- are the only ones used. Cinzel has no Cyrillic either: on a Russian client a title takes the game's.
-- GuildOS Lite (issue #480) has no skin: the game's fonts only, everywhere.
GuildOS.GameFontOnly = GuildOS.IS_LITE == true or ({ koKR = true, zhCN = true, zhTW = true })[GuildOS.Locale or ""] == true
-- Chakra Petch has no Cyrillic either.
local LATIN_ONLY = { [TITLE] = true, [GIZMO_TITLE] = true }
-- The title faces: never under TITLE_MIN, the game's title face where the client lacks the language.
local TITLE_FACES = { [TITLE] = true, [GIZMO_TITLE] = true }

-- Each skin's title face, and the face of the numbers that are read off (a tile, a countdown).
local SKIN_FACES = {
    salao     = { title = TITLE,       num = TITLE },
    engenhoca = { title = GIZMO_TITLE, num = GIZMO_NUM },
}
local TITLE_ROLES = { "wordmark", "windowTitle", "sectionTitle", "colHeader" }
local NUM_ROLES = { "metricValue", "countdown" }

-- Point the roles at the skin's faces, in place (GuildOS:SetSkin, at load).
function GuildOS:SetSkinFonts(id)
    local faces = SKIN_FACES[id] or SKIN_FACES.salao
    local F = GuildOS.Fonts
    F.title = faces.title
    for _, role in ipairs(TITLE_ROLES) do F[role].file = faces.title end
    for _, role in ipairs(NUM_ROLES) do F[role].file = faces.num end
end
GuildOS.SkinFaces = SKIN_FACES

-- The game's title face where the client has one: the font its quest titles use (Morpheus on Latin clients,
-- its Cyrillic cut on ruRU, the client's own on koKR, zhCN and zhTW), else its standard text font.
local function gameTitleFont()
    local f = QuestTitleFont and QuestTitleFont.GetFont and select(1, QuestTitleFont:GetFont())
    return f or STANDARD_TEXT_FONT
end

-- The player's own choice of the game's font (Settings > Interface, "Use the game's font"): saved at the account's
-- root as GuildOSDB.gameFont, read once at load by Style:Resolve, so a change waits for /reload. The key is new on
-- purpose: GuildOSDB.font = "game" from before the Salão (#445) stays ignored, nobody is switched back unasked.
function GuildOS:UsesGameFont()
    return GuildOS.GameFontOnly or (GuildOS.Style ~= nil and GuildOS.Style.gameFont == true)
end

-- The file `file` draws with on this client: itself, or the game's font where it lacks the language or the
-- player chose the game's.
function GuildOS:FontFace(file)
    if GuildOS:UsesGameFont() or (LATIN_ONLY[file] and GuildOS.Locale == "ruRU") then
        return TITLE_FACES[file] and gameTitleFont() or STANDARD_TEXT_FONT
    end
    return file
end

-- Set a FontString's font. A role from GuildOS.Fonts picks the file (and the size unless one is given);
-- text with no role is Alegreya Sans. The interface's faces draw UI_BUMP larger and never under 11px, a
-- title never under 10px. Never outlined. Returns the file and size used.
function GuildOS:ApplyFont(fontString, size, role)
    local spec = role and GuildOS.Fonts[role]
    local file = type(spec) == "table" and spec.file or UI_REGULAR
    local px = tonumber(size) or (type(spec) == "table" and spec.size) or UI_MIN
    if TITLE_FACES[file] then
        px = math.max(TITLE_MIN, px)
    else
        px = math.max(UI_MIN, px + (tonumber(size) and UI_BUMP or 0))
    end
    local face = GuildOS:FontFace(file)
    fontString.__gosFont = { file = file, face = face, px = px, asked = tonumber(size) or px }
    -- Only an explicit false means the file did not load; clients that return nothing on success must not be
    -- pushed onto the fallback.
    if fontString:SetFont(face, px, "") == false and face ~= STANDARD_TEXT_FONT then
        fontString:SetFont(STANDARD_TEXT_FONT, px, "")
        return STANDARD_TEXT_FONT, px
    end
    return face, px
end

-- Whether `text` draws in a Latin font: every character Latin (to U+024F) or general punctuation
-- (U+2000-U+206F). A player's text (a guild's name, an event's title) can be Cyrillic or Hangul on any client.
function GuildOS.IsLatinText(text)
    local s, i, n = tostring(text or ""), 1, #tostring(text or "")
    while i <= n do
        local b = s:byte(i)
        if b < 0x80 then
            i = i + 1
        elseif b >= 0xC0 and b < 0xE0 then
            local cp = (b - 0xC0) * 64 + ((s:byte(i + 1) or 0x80) - 0x80)
            if cp > 0x24F then return false end
            i = i + 2
        elseif b >= 0xE0 and b < 0xF0 then
            local cp = (b - 0xE0) * 4096 + ((s:byte(i + 1) or 0x80) - 0x80) * 64 + ((s:byte(i + 2) or 0x80) - 0x80)
            if cp < 0x2000 or cp > 0x206F then return false end
            i = i + 3
        elseif b >= 0xF0 then
            return false
        else
            i = i + 1   -- a stray continuation byte
        end
    end
    return true
end

-- Set a title's text: in its title face when the text is Latin, else in the interface's bold face (which has
-- Cyrillic and Greek) or the game's font, so a guild or an event named in another script never draws as boxes.
function GuildOS:SetTitleText(fontString, text)
    local f = fontString.__gosFont
    if f and TITLE_FACES[f.file] then
        local want = GuildOS.IsLatinText(text) and GuildOS:FontFace(f.file) or GuildOS:FontFace(UI_BOLD)
        if want ~= f.face then
            fontString:SetFont(want, f.px, "")
            f.face = want
        end
    end
    fontString:SetText(text)
end

-- Class colors (TBC)
GuildOS.ClassColors = {
    ["WARRIOR"]     = { r = 0.78, g = 0.61, b = 0.43 },
    ["PALADIN"]     = { r = 0.96, g = 0.55, b = 0.73 },
    ["HUNTER"]      = { r = 0.67, g = 0.83, b = 0.45 },
    ["ROGUE"]       = { r = 1.00, g = 0.96, b = 0.41 },
    ["PRIEST"]      = { r = 1.00, g = 1.00, b = 1.00 },
    ["SHAMAN"]      = { r = 0.00, g = 0.44, b = 0.87 },
    ["MAGE"]        = { r = 0.25, g = 0.78, b = 0.92 },
    ["WARLOCK"]     = { r = 0.53, g = 0.53, b = 0.93 },
    ["DRUID"]       = { r = 1.00, g = 0.49, b = 0.04 },
    -- Retail's four (ADR-0026); never met on a classic client.
    ["DEATHKNIGHT"] = { r = 0.77, g = 0.12, b = 0.23 },
    ["DEMONHUNTER"] = { r = 0.64, g = 0.19, b = 0.79 },
    ["MONK"]        = { r = 0.00, g = 1.00, b = 0.60 },
    ["EVOKER"]      = { r = 0.20, g = 0.58, b = 0.50 },
}

-- Item quality colors
GuildOS.QualityColors = {
    [0] = { r = 0.62, g = 0.62, b = 0.62 }, -- Poor
    [1] = { r = 1.00, g = 1.00, b = 1.00 }, -- Common
    [2] = { r = 0.12, g = 1.00, b = 0.00 }, -- Uncommon
    [3] = { r = 0.00, g = 0.44, b = 0.87 }, -- Rare
    [4] = { r = 0.64, g = 0.21, b = 0.93 }, -- Epic
    [5] = { r = 1.00, g = 0.50, b = 0.00 }, -- Legendary
}

-- Inventory slot IDs for TBC
GuildOS.SlotIDs = {
    { id = 1,  name = "HeadSlot" },
    { id = 2,  name = "NeckSlot" },
    { id = 3,  name = "ShoulderSlot" },
    { id = 15, name = "BackSlot" },
    { id = 5,  name = "ChestSlot" },
    { id = 9,  name = "WristSlot" },
    { id = 10, name = "HandsSlot" },
    { id = 6,  name = "WaistSlot" },
    { id = 7,  name = "LegsSlot" },
    { id = 8,  name = "FeetSlot" },
    { id = 11, name = "Finger0Slot" },
    { id = 12, name = "Finger1Slot" },
    { id = 13, name = "Trinket0Slot" },
    { id = 14, name = "Trinket1Slot" },
    { id = 16, name = "MainHandSlot" },
    { id = 17, name = "SecondaryHandSlot" },
    { id = 18, name = "RangedSlot" },
}

-- Slot display names
GuildOS.SlotNames = {
    [1]  = "Head",
    [2]  = "Neck",
    [3]  = "Shoulder",
    [5]  = "Chest",
    [6]  = "Waist",
    [7]  = "Legs",
    [8]  = "Feet",
    [9]  = "Wrist",
    [10] = "Hands",
    [11] = "Ring 1",
    [12] = "Ring 2",
    [13] = "Trinket 1",
    [14] = "Trinket 2",
    [15] = "Back",
    [16] = "Main Hand",
    [17] = "Off Hand",
    [18] = "Ranged",
}
