-- softres.it imports (#652), run through the real SoftResSystem under a stubbed client:
--
--   * softres.it's Gargul export (base64 -> zlib -> JSON) with each reserve as { id = ... }, the way the
--     site writes it, and with bare ids, the way older strings did; plusOnes as a number or a string;
--   * softres.it's CSV with the API's header (Item,ItemId,From,Name,Class,Spec,Note,Plus,Date), with the export
--     dialog's names (Item Name,Item ID,...,Extra Reserves) in any order and quoted values, and the old
--     headerless ItemId,Name,Class,Note,Plus;
--   * a CSV with no item id column or no reserve is refused with a message, never loaded empty.
--
--   luajit -e 'ADDON="."' tools/softres-import.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

strlower = string.lower
function GetServerTime() return 1795000000 end
function CreateFrame() return { RegisterEvent = function() end, SetScript = function() end } end

local registry = {}
LibStub = setmetatable({
  NewLibrary = function(_, name) registry[name] = registry[name] or {}; return registry[name] end,
  GetLibrary = function(_, name) return registry[name] end,
}, { __call = function(_, name) return registry[name] end })

local printed = {}
GuildOS = {
  Client = { isRetail = false },
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Colors = {},
  db = {},
}
function GuildOS:Print(msg) printed[#printed + 1] = msg end
dofile(ADDON .. "/Libs/LibDeflate.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/SoftResSystem.lua")
local SR = GuildOS.SoftRes
local LibDeflate = LibStub("GuildOS-LibDeflate")

-- Base64 (RFC 4648) for the fixtures; the module only decodes.
local B = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local d = { math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64 }
    out[#out + 1] = B:sub(d[1] + 1, d[1] + 1) .. B:sub(d[2] + 1, d[2] + 1)
      .. (b and B:sub(d[3] + 1, d[3] + 1) or "=") .. (c and B:sub(d[4] + 1, d[4] + 1) or "=")
  end
  return table.concat(out)
end
local function gargul(json) return b64(LibDeflate:CompressZlib(json)) end

local function reset() GuildOS.db = {}; printed = {} end
local function items() return GuildOS.db.softRes and GuildOS.db.softRes.items or {} end
local function holders(id)
  local out = {}
  for _, e in ipairs(items()[id] or {}) do out[#out + 1] = e.name end
  table.sort(out)
  return table.concat(out, ",")
end

-- Gargul: reserves as objects, as softres.it writes them today
reset()
local json = '{"metadata":{"id":"ab12cd","raidStartsAt":1795000500,"note":"Bring flasks \\u2713"},'
  .. '"softreserves":[{"name":"Bias","class":"warrior","spec":"Protection","note":"","plusOnes":"2",'
  .. '"items":[{"id":273100,"name":"Blade","quality":4},{"id":273101}]},'
  .. '{"name":"Zed","class":"mage","note":"x","plusOnes":0,"items":[{"id":273100}]}],'
  .. '"hardreserves":[{"id":273999,"for":"Pug","note":""}],"bonusrolls":[]}'
check(SR:Import("  " .. gargul(json) .. "\n") == true, "gargul import succeeds")
check(holders(273100) == "Bias,Zed", "gargul objects: both reserves on 273100, got " .. holders(273100))
check(holders(273101) == "Bias", "gargul objects: Bias on 273101")
check(items()[273100][1].plusOnes == 2 or items()[273100][2].plusOnes == 2, "plusOnes as a string read")
check(items()[273999][1].hard == true, "hard reserve kept")
check(GuildOS.db.softRes.meta.source == "gargul" and GuildOS.db.softRes.meta.listId == "ab12cd", "meta kept")
check(GuildOS.db.softRes.meta.raidStartsAt == 1795000500, "raidStartsAt kept")

-- Gargul: bare ids still read
reset()
check(SR:Import(gargul('{"metadata":{"id":"x"},"softreserves":[{"name":"Ana","items":[5, "6"]}]}')), "bare ids import")
check(holders(5) == "Ana" and holders(6) == "Ana", "bare ids: both items")

-- CSV: the API's header
reset()
local api = 'Item,ItemId,From,Name,Class,Spec,Note,Plus,Date\r\n'
  .. '"Blade of Ages",273100,Bandalar,Bias,Warrior,Protection,,1,2026-12-17 18:00:00\r\n'
  .. '"Ring, of Commas",273102,Trash,Zed,Mage,Frost,"said ""hi""",0,2026-12-17 18:01:00\r\n'
check(SR:Import(api) == true, "api csv import succeeds")
check(holders(273100) == "Bias", "api csv: Bias on 273100")
check(holders(273102) == "Zed", "api csv: quoted comma in the item name does not shift the columns")
check(items()[273102][1].note == 'said "hi"', "api csv: doubled quotes read as one")
check(items()[273100][1].plusOnes == 1 and items()[273100][1].class == "Warrior", "api csv: plus and class")
check(GuildOS.db.softRes.meta.source == "csv", "csv source")

-- CSV: the export dialog's names, columns reordered and some left out
reset()
local dialog = 'Raider Name,Item ID,Item Name,Raider Class,Extra Reserves\n'
  .. 'Bias,273100,Blade,Warrior,3\nZed,273100,Blade,Mage,0\n'
check(SR:Import(dialog) == true, "dialog csv import succeeds")
check(holders(273100) == "Bias,Zed", "dialog csv: both on 273100")
for _, e in ipairs(items()[273100]) do
  if e.name == "Bias" then check(e.plusOnes == 3, "dialog csv: Extra Reserves read as plus") end
end

-- CSV: the old header and the old headerless order
reset()
check(SR:Import('ItemId,Name,Class,Note,Plus\n273100,Bias,Warrior,,1\n'), "old header csv")
check(holders(273100) == "Bias", "old header csv: Bias")
reset()
check(SR:Import('273100,Bias,Warrior,,1\n273101,Zed\n'), "headerless csv")
check(holders(273100) == "Bias" and holders(273101) == "Zed", "headerless csv: both")

-- CSV with no usable column or no reserve: refused, nothing saved
reset()
check(SR:Import('Item Name,From,Raider Name\nBlade,Boss,Bias\n') == false, "csv without item id refused")
check(GuildOS.db.softRes == nil, "refused csv saves nothing")
check(printed[1] and printed[1]:find("Item ID", 1, true), "refused csv says which columns to export")
reset()
check(SR:Import('Item,ItemId,From,Name\n') == false, "header-only csv refused")

print(string.format("softres-import: %d checks passed", checks))
