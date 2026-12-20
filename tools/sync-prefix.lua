-- The sync prefix the game refused or never registered (#664), run against the real Core/Core.lua,
-- Core/Compat.lua, Core/Utils.lua and Modules/CommSystem.lua.
--
-- An officer's footer said "not synced yet" after every Sync while a guildmate's broadcasts were fine elsewhere:
-- nothing was ever stored on that client. A prefix the game refuses (MaxPrefixes: every addon together registered
-- the most a client takes) receives nothing and said nothing. Now the refusal is recorded and said once, and a Sync
-- where nothing arrived registers again a prefix the client does not hold, instead of the generic hint.
--
--   luajit -e 'ADDON="."' tools/sync-prefix.lua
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

local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
local function printedHas(text)
  for _, m in ipairs(printed) do if m:find(text, 1, true) then return true end end
  return false
end
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function hooksecurefunc() end
function GetTime() return 0 end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName() return "Brakk", "Shamann" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = fn end, NewTicker = function() end }
Enum = { SendAddonMessageResult = {}, RegisterAddonMessagePrefixResult =
  { Success = 0, DuplicatePrefix = 1, InvalidPrefix = 2, MaxPrefixes = 3 } }
StaticPopupDialogs = {}
function IsInGuild() return true end
function GetNumGuildMembers() return 1 end
function GetGuildRosterInfo(i) if i == 1 then return "Brakk Shamann", "GM", 0 end end
function GetGuildInfo() return "Contrapuntal", "Guild Master", 0 end

-- The game's prefix table: `answer` is what the next registration returns.
local registered, answer = {}, 0
C_ChatInfo = {
  RegisterAddonMessagePrefix = function(p)
    if answer == 0 or answer == 1 then registered[p] = true end
    return answer
  end,
  IsAddonMessagePrefixRegistered = function(p) return registered[p] == true end,
  SendAddonMessage = function() return 0 end,
}

local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
local CS, Compat = GuildOS.CommSystem, GuildOS.Compat
GuildOS.PREFIX = GuildOS.PREFIX or "GUILDOS"   -- Core/Config.lua's
GuildOS.db = { members = {}, settings = {} }
local errors = {}
GuildOS.RecordError = function(_, m) errors[#errors + 1] = m end

-- ── 1. The game's answers ────────────────────────────────────────────────
check(Compat.PrefixRefusal(0) == nil and Compat.PrefixRefusal(1) == nil, "Success and DuplicatePrefix are taken")
check(Compat.PrefixRefusal(true) == nil and Compat.PrefixRefusal(nil) == nil, "an old client's true, or no answer, too")
check(Compat.PrefixRefusal(3) == "max" and Compat.PrefixRefusal(2) == "invalid" and Compat.PrefixRefusal(false) == "refused",
  "MaxPrefixes, InvalidPrefix and an old client's false are refusals")

-- ── 2. Registered at load: nothing said ─────────────────────────────────
check(GuildOS:RegisterSyncPrefix() == nil and #errors == 0 and Compat.PrefixRegistered(GuildOS.PREFIX) == true,
  "a prefix the game takes is registered, and nothing is said")

-- ── 3. Refused: recorded and said once ──────────────────────────────────
registered, answer = {}, 3
check(GuildOS:RegisterSyncPrefix() == "max", "MaxPrefixes comes back as the reason")
check(#errors == 1 and errors[1]:find("refused (max)", 1, true), "the refusal is recorded for /guildos errors")
check(printedHas("your addons together registered the most it allows"), "and said in chat, with what to do")
GuildOS:RegisterSyncPrefix()
check(#errors == 1, "said once a session, not at every try")
check(Compat.PrefixRegistered(GuildOS.PREFIX) == false, "the client does not hold the prefix")

-- ── 4. A Sync where nothing arrived, the prefix missing: registered again ──
answer = 0
printed = {}
CS:ReportSync({})
check(Compat.PrefixRegistered(GuildOS.PREFIX) == true, "a Sync that heard nobody registers the missing prefix again")
check(printedHas("GuildOS was not listening for guild data on this character"), "and says so: press Sync again")
check(not printedHas("No member data arrived"), "rather than the generic hint")

-- ── 5. The prefix held, nothing arrived: the generic hint and the Data audit ──
printed = {}
CS:ReportSync({})
check(printedHas("No member data arrived") and printedHas("Data audit"),
  "with the prefix held, the hint points at /guildos errors and the Data audit's counters")

-- ── 6. A client that cannot say: the generic hint ──────────────────────
C_ChatInfo.IsAddonMessagePrefixRegistered = nil
check(Compat.PrefixRegistered(GuildOS.PREFIX) == nil, "a client without the query cannot say")
printed = {}
CS:ReportSync({})
check(printedHas("No member data arrived"), "and gets the generic hint")

print(("sync-prefix: %d checks passed"):format(checks))
