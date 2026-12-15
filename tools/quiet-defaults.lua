-- The quieter defaults, run against the real Core/Core.lua:
--   * the item tooltip's guild line moves from "always" to "shift" once; an explicit "shift"/"off" stays, and an
--     "always" chosen again after the move stays;
--   * the guild button is off for a fresh install only; an existing install keeps what it had.
--
--   luajit -e 'ADDON="."' tools/quiet-defaults.lua
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then io.stderr:write("FAIL: " .. what .. "\n"); os.exit(1) end
end

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "2.5.6", "1", "", 20506 end
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")

local function db(settings) return { settings = settings } end

-- ── Tooltip migration ───────────────────────────────────────────────────
local root = { _dbVersion = 2 }
local a = db({ itemTooltip = "always" })
GuildOS.QuietDefaults(a, root, false)
check(a.settings.itemTooltip == "shift", "an old 'always' moves to shift")
check(a.settings.itemTooltipV2 == true, "the move is flagged")
a.settings.itemTooltip = "always"            -- chosen again after the move
GuildOS.QuietDefaults(a, root, false)
check(a.settings.itemTooltip == "always", "the move runs once: an 'always' chosen afterwards stays")

local b = db({})
GuildOS.QuietDefaults(b, root, false)
check(b.settings.itemTooltip == "shift", "nothing saved moves to shift")
local c = db({ itemTooltip = "off" })
GuildOS.QuietDefaults(c, root, false)
check(c.settings.itemTooltip == "off", "an explicit 'off' is kept")
local d = db({ itemTooltip = "shift" })
GuildOS.QuietDefaults(d, root, false)
check(d.settings.itemTooltip == "shift", "an explicit 'shift' is kept")

-- ── Guild button ────────────────────────────────────────────────────────
check(GuildOS.IsFreshInstall({}), "empty saved variables are a fresh install")
check(GuildOS.IsFreshInstall({ probe = { at = 1 }, _hiddenChannels = {} }), "bookkeeping alone is still fresh")
check(not GuildOS.IsFreshInstall({ ["Guild-Realm"] = { settings = {} } }), "a guild db makes it an existing install")
check(not GuildOS.IsFreshInstall({ _dbVersion = 2 }), "a migrated install is existing")
check(not GuildOS.IsFreshInstall({ version = 1, members = {} }), "the old flat structure is existing")
check(not GuildOS.IsFreshInstall({ _quietButton = true }), "decided once, never fresh again")

-- The whole resolve, as the game runs it.
function IsInGuild() return true end
function GetGuildInfo() return "Guild" end
function wipe(t) for k in pairs(t) do t[k] = nil end end
GuildOS.GuildRealm = function() return "Realm" end
GuildOS.Perf = { Start = function() end, Boot = function() end }
GuildOS.DeepCopy = function(_, t)
  local function copy(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = copy(x) end return o end
  return copy(t)
end

local function resolve()
  GuildOS.db, GuildOS.guildKey = nil, nil
  check(GuildOS:_ResolveGuildDB(), "resolve works")
  return GuildOS.db
end

GuildOSDB = {}
local fresh = resolve()
check(fresh.settings.hijackGuildButton == false, "fresh install: the guild button is off")
check(GuildOS:IsGuildButtonHijacked() == false, "fresh install: IsGuildButtonHijacked is false")
check(fresh.settings.itemTooltip == "shift", "fresh install: tooltip on shift")
GuildOS.db.settings.hijackGuildButton = true  -- turned on in Settings or onboarding
check(resolve().settings.hijackGuildButton == true, "the choice survives the next login")

-- A second guild on the same fresh-born account follows the account.
IsInGuild = function() return true end
GetGuildInfo = function() return "Other" end
check(resolve().settings.hijackGuildButton == false, "a later guild db on a fresh account is off too")

-- An existing install, settings written by the old default.
GetGuildInfo = function() return "Guild" end
GuildOSDB = { _dbVersion = 2, ["Guild-Realm"] = { version = 1, members = {}, settings = {
  hijackGuildButton = true, itemTooltip = "always" } } }
local old = resolve()
check(old.settings.hijackGuildButton == true, "existing install keeps the guild button on")
check(old.settings.itemTooltip == "shift", "existing install: 'always' moves to shift")
GuildOSDB = { _dbVersion = 2, ["Guild-Realm"] = { version = 1, members = {}, settings = { hijackGuildButton = false, itemTooltip = "off" } } }
old = resolve()
check(old.settings.hijackGuildButton == false and old.settings.itemTooltip == "off", "explicit choices are kept")
-- An existing install that has nothing saved for the button reads as on, as before.
GuildOSDB = { _dbVersion = 2, ["Guild-Realm"] = { version = 1, members = {}, settings = {} } }
resolve()
check(GuildOS:IsGuildButtonHijacked() == true, "existing install with nothing saved keeps the button on")
-- A new guild on an existing account stays on.
GetGuildInfo = function() return "Third" end
check(resolve().settings.hijackGuildButton == true, "a new guild db on an existing account keeps the default on")
-- Legacy flat structure.
GuildOSDB = { version = 1, members = {}, settings = { itemTooltip = "always" } }
GetGuildInfo = function() return "Guild" end
local flat = resolve()
check(flat.settings.itemTooltip == "shift" and GuildOS:IsGuildButtonHijacked() == true, "flat legacy install: existing, button on")

print(("quiet-defaults: %d checks passed"):format(checks))
