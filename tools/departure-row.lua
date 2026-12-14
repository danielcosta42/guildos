-- The "Left the guild" popup's flag row (UI/DeparturePopup.lua): the pills, the days box and its label stay on one
-- line when they fit and the days field wraps under the pills when they do not (German). Tests the fit decision.
--
--   luajit -e 'ADDON="."' tools/departure-row.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then io.stderr:write("FAIL: " .. what .. "\n"); os.exit(1) end
end

GuildOS = { UI = { SP = setmetatable({}, { __index = function() return 0 end }) } }
local chunk = assert(loadfile(ADDON .. "/UI/Forms.lua"))
chunk("GuildOS", GuildOS)
local Forms = GuildOS.Forms
check(Forms and Forms.RowFits, "Forms:RowFits exists")

local inner = 420 - 2 * 15  -- WIDTH less the kit's padding (approximate; the margins below are wide)
-- English: ~ 3 pills + days box + "days" is well inside the line.
check(Forms:RowFits({ 70, 115, 90, 46, 28 }, inner, 6), "English row fits on one line")
-- German: ~455px of row against ~390 of room wraps.
check(not Forms:RowFits({ 120, 140, 110, 46, 36 }, inner, 6), "German row does not fit")
-- The gaps count; a lone item always fits; the exact edge fits.
check(not Forms:RowFits({ 100, 100 }, 205, 6), "the gap counts")
check(Forms:RowFits({ 100, 100 }, 206, 6), "exact fit is a fit")
check(Forms:RowFits({ 900 }, 100, 6), "one item is a line by itself")
print(checks .. " checks ok")
