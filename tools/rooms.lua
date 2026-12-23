-- The rooms (specs/salao, #445): UI/Rooms.lua's lookups over the real feature list (UI/Features.lua),
-- under a stub client. Every tab feature lands in a room; a tab another addon registers falls in the
-- Salão; a deep link finds the room that holds the feature and its sub-tab; the Officers' Room is never
-- a member's; a room with nothing to open is not drawn.
--
--   luajit -e 'ADDON="."' tools/rooms.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local checks, fails = 0, {}
local function check(cond, what)
  checks = checks + 1
  if not cond then fails[#fails + 1] = what end
end

local officer, disabled, absent = true, {}, {}
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  UI = {},
  Client = { isAnniversary = false, isRetail = false },
}
function GuildOS:Print() end
function GuildOS:IsOfficer() return officer end
function GuildOS:IsFeatureEnabled(id) return not disabled[id] end
function GuildOS:FeatureStartFailed() return false end
function GuildOS:LootSystemShowsDKP() return true end
function GuildOS:LootSystemShowsWishlist() return true end
GuildOS.GuildBank = { Available = function() return true end }
GuildOS.WinterVeil = { Event = function() if absent.veil then return nil end return {} end }
GuildOS.Alliance = { Get = function() return {} end }

dofile(ADDON .. "/UI/FeatureRegistry.lua")
dofile(ADDON .. "/UI/Rooms.lua")
dofile(ADDON .. "/UI/Features.lua")
local UI = GuildOS.UI

local function ids(list)
  local out = {}
  for _, x in ipairs(list) do out[#out + 1] = x.id end
  return table.concat(out, ",")
end

-- ── 1. Every tab feature has a room ─────────────────────────────────────
local lost = {}
for _, id in ipairs(UI.featureOrder) do
  local def = UI.features[id]
  if def.tab and not UI:RoomOf(id) then lost[#lost + 1] = id end
end
check(#lost == 0, "every tab feature lands in a room: " .. table.concat(lost, ","))
check(ids(UI:VisibleRooms()) == "salao,groups,raids,members,loot,workshop,chronicle,officers",
  "an officer on WoW: Forever sees the eight rooms, in order, Groups second (#599): " .. ids(UI:VisibleRooms()))
for _, r in ipairs(UI:VisibleRooms()) do check(not r.gear, "the gear's room is never on the bar") end

-- ── 2. Deep links ──────────────────────────────────────────────────────
local room, entry = UI:RoomOf("guild", "calendar")
check(room and room.id == "raids" and entry.sub == "calendar", "the calendar lives in Raids")
room, entry = UI:RoomOf("guild", "bulletin")
check(room.id == "salao" and entry.id == "bulletin", "the notices in the Salão")
room, entry = UI:RoomOf("guild", "achievements")
check(room.id == "chronicle" and entry.id == "achievements", "the achievements in the Chronicle")
room, entry = UI:RoomOf("guild")
check(room.id == "chronicle" and entry.sub == "achievements", "Guild by name opens where it did: Achievements on Forever")
GuildOS.Client.isAnniversary = true
room, entry = UI:RoomOf("guild")
check(room.id == "raids" and entry.sub == "calendar", "and the calendar where there are no achievements")
check(not UI:EntryAllowed(UI:RoomEntries("chronicle", true)[1]), "Anniversary has no Achievements entry")
check(ids(UI:RoomEntries("chronicle")) == "activity,pvp", "so its Chronicle holds the activity and the PvP board (#694)")
GuildOS.Client.isAnniversary = false
room = UI:RoomOf("management", "inactive")
check(room.id == "officers", "Leadership's sub-tabs are the Officers' Room's")
room = UI:RoomOf("settings")
check(room.id == "settings" and room.gear, "Settings is behind the gear")
check(UI:RoomOf("nope") == nil and UI:RoomOf(nil) == nil, "nothing for a feature no room holds")

-- ── 3. The Officers' Room is never a member's ──────────────────────────
officer = false
check(not UI:RoomAllowed("officers"), "a member has no Officers' Room")
check(not ids(UI:VisibleRooms()):find("officers", 1, true), "nor on the bar")
check(UI:RoomOf("management") == nil, "and a deep link to Leadership finds no room")
room, entry = UI:RoomOf("recruitment")
check(room.id == "salao" and entry.members, "a member's Recruitment is the Salão's read-only entry")
officer = true
room, entry = UI:RoomOf("recruitment")
check(room.id == "officers" and not entry.members, "an officer's is the Officers' Room's")
check(not UI:EntryAllowed({ feature = "recruitment", members = true }), "and the members' entry is not an officer's")

-- ── 4. A room with nothing to open is not drawn ────────────────────────
disabled.roster = true
check(not UI:RoomAllowed("members") and not ids(UI:VisibleRooms()):find("members", 1, true),
  "Members switched off: no Members room")
disabled.roster = nil
absent.veil = true
check(not ids(UI:RoomEntries("salao")):find("veil", 1, true), "no Winter Veil event: no Secret Santa entry")
absent.veil = nil
check(ids(UI:RoomEntries("salao")):find("veil", 1, true), "an event on: Secret Santa is a Salão entry")
local saved = UI:RoomDefault("raids", "raidtools")
check(saved.id == "raidtools", "a room opens on the entry it was left on")
check(UI:RoomDefault("raids", "gone").id == "tonight", "else on its first, Tonight (#604)")
-- Tonight (specs/tonight, #604): Raids' first entry, and Core Sign-up is its button, no longer an entry.
local raidEntries = UI:RoomEntries("raids", true)
check(raidEntries[1].id == "tonight" and raidEntries[1].feature == "raids" and raidEntries[1].sub == "tonight",
  "Raids' first entry is Tonight, the raids hub's tonight sub-tab")
check(not ids(raidEntries):find("signup", 1, true), "no Core Sign-up entry in Raids: " .. ids(raidEntries))
room, entry = UI:RoomOf("raids", "tonight")
check(room and room.id == "raids" and entry.id == "tonight", "a deep link to raids/tonight lands on Tonight")
room, entry = UI:RoomOf("raids")
check(room and entry.id == "sessions", "/gos open raids still lands on Sessions")
local hasSub = false
for _, s in ipairs(UI:GetFeature("raids").subs) do if s == "tonight" then hasSub = true end end
check(hasSub, "the raids feature lists the tonight sub-tab")

-- ── 5. Another addon's tab ─────────────────────────────────────────────
UI:RegisterFeature({ id = "extra", label = "Extra", build = function() end })
room, entry = UI:RoomOf("extra")
check(room and room.id == "salao" and entry.feature == "extra", "a tab no room names is a Salão entry")
check(ids(UI:RoomEntries("salao")):find("x:extra", 1, true), "listed after the Salão's own")

-- ── 6. An entry the window built no panel for ──────────────────────────
function UI:HasPanel(id) return id ~= "groups" end
check(ids(UI:RoomEntries("groups")) == "", "an entry with no panel is not offered: " .. ids(UI:RoomEntries("groups")))
check(UI:RoomDefault("groups", "dungeon") == nil and not UI:RoomAllowed("groups"), "nor opened, even when it was saved")
function UI:HasPanel(id) return id == "groups" end
check(not UI:RoomAllowed("members"), "a room whose entries have no panel is not drawn")
UI.HasPanel = nil

-- ── 7. The rooms reorganized (#599) ────────────────────────────────────
-- E: Groups is a room of its own, its filters the entries; Raids no longer lists it.
check(not ids(UI:RoomEntries("raids", true)):find("groups", 1, true), "Raids no longer lists Groups")
check(ids(UI:RoomEntries("groups")) == "active,dungeon,raid,other", "the Groups room: All, Dungeons, Raids, Quests and more")
officer = false
check(ids(UI:VisibleRooms()):find("groups", 1, true) and UI:RoomAllowed("groups"), "a member has the Groups room")
officer = true
room, entry = UI:RoomOf("groups")
check(room.id == "groups" and entry.id == "active", "/gos open groups and the Salão's Groups now land on All")
room, entry = UI:RoomOf("groups", "active")
check(room.id == "groups" and entry.id == "active", "/gos avail too")
room, entry = UI:RoomOf("groups", "raid")
check(room.id == "groups" and entry.id == "raid", "a category deep link marks its entry")

-- A: every function of the minimap menu has a room entry, so the window's search finds it and a hidden minimap
-- button loses nothing. The menu's own items are read from UI/Minimap.lua's source: each GuildOS:Method it calls,
-- or each window it opens.
do
  local fh = io.open(ADDON .. "/UI/Minimap.lua", "rb")
  local src = fh:read("*a")
  fh:close()
  local body = src:match("function GuildOS:MinimapMenuItems%(%)(.-)\nend\n")
  check(body ~= nil, "the minimap menu's source is read")
  GuildOS.JoinRequests = {}
  local called = {}
  function GuildOS:ToggleGuildMap() called.map = true end
  function GuildOS:TogglePugInspector() called.pug = true end
  function GuildOS:ShowJoinRequests() called.requests = true end
  local actions = {}
  for _, r in ipairs(UI.ROOMS) do
    for _, e in ipairs(UI:RoomEntries(r.id)) do if e.run then actions[#actions + 1] = r.id .. "." .. e.id; e.run() end end
  end
  for method in (body or ""):gmatch("GuildOS:(%u%a+)%(%)") do
    if method:find("^Toggle") or method:find("^Show") then
      check(called[({ ToggleGuildMap = "map", TogglePugInspector = "pug", ShowJoinRequests = "requests" })[method] or "?"],
        "the minimap menu's " .. method .. " is a room entry")
    end
  end
  for feature in (body or ""):gmatch("OpenWindow%(\"(%a+)\"") do
    check(UI:RoomOf(feature) ~= nil, "the minimap menu's window " .. feature .. " is in a room")
  end
  check(table.concat(actions, ",") == "members.map,members.pug,officers.requests",
    "the actions (Core Sign-up is Tonight's button, #604): the Guild Map, the pug inspector, the join requests: " .. table.concat(actions, ","))
  check(ids(UI:RoomEntries("members")) == "roster,map,pug", "Members: the list, the Guild Map, Do I know this pug?")
  check(UI:RoomEntries("members")[1].label == "List", "the roster's entry is the List")
  check(UI:RoomEntries("officers")[1].id == "requests" and UI:RoomEntries("officers")[1].group == "Recruitment",
    "Join requests first in the Officers' Room's Recruitment")
  -- An action is never where a room opens, nor a room of its own.
  check(UI:RoomDefault("officers").id == "recruiting", "the Officers' Room opens on Recruiting, not the join requests")
  check(UI:RoomDefault("officers", "requests").id == "recruiting", "even when the join requests were last clicked")
  check(UI:RoomOf("recruitment").id == "officers" and select(2, UI:RoomOf("recruitment")).id == "recruiting",
    "a deep link to Recruitment never lands on the action")
  officer = false
  check(not ids(UI:RoomEntries("officers")):find("requests", 1, true) and not UI:RoomAllowed("officers"),
    "the join requests are an officer's")
  officer = true
  GuildOS.JoinRequests = nil
  check(not ids(UI:RoomEntries("officers")):find("requests", 1, true), "no join requests module: no entry")
  disabled.roster = true
  check(not UI:RoomAllowed("members"), "the roster off: the Guild Map and the pug inspector alone are no room")
  disabled.roster = nil
end

-- C: the long rooms read in groups.
local function heads(id)
  local out, last = {}, nil
  for _, e in ipairs(UI:RoomEntries(id, true)) do
    if e.group ~= last then out[#out + 1] = tostring(e.group); last = e.group end
  end
  return table.concat(out, ",")
end
local function inGroup(id, g)
  local out = {}
  for _, e in ipairs(UI:RoomEntries(id, true)) do if e.group == g then out[#out + 1] = e.id end end
  return table.concat(out, ",")
end
check(UI:RoomById("workshop").side and heads("workshop") == "Crafts,Guildmates,Bank", "the Workshop has a side bar: Crafts, Guildmates, Bank")
check(inGroup("workshop", "Guildmates") == "wanted", "Guildmates: what members want (#678)")
check(inGroup("workshop", "Crafts") == "crafts,realm", "Crafts: the crafts and the realm's search")
check(inGroup("workshop", "Bank") == "bank,tabs,ledger,needs,requests,cleanup", "Bank: the bank's six")
check(heads("officers") == "Recruitment,Members,Maintenance,Moderation,Guild",
  "the Officers' Room: Recruitment, Members, Maintenance, Moderation, Guild: " .. heads("officers"))
check(inGroup("officers", "Members") == "suggest,ranks,inactive,remind,absences,marks", "Members: the care of the members")
check(inGroup("officers", "Maintenance") == "bulk,presets,audit,former", "Maintenance: the rare clean-up")
check(UI:SideFolded("officers", "Maintenance") and UI:SideFolded("officers", "Guild") and not UI:SideFolded("officers", "Members")
  and not UI:SideFolded("workshop", "Bank"), "Maintenance and Guild start folded, the rest open")

-- ── 8. An entry switched off stays, dimmed (ui-ux-pro-max empty-nav-state, #599) ─────────────────
do
  local function nav(id)
    local list, off = UI:RoomNav(id)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = e.id .. (off[e] and "~" or "") end
    return table.concat(out, ",")
  end
  check(nav("workshop") == "crafts,realm,wanted,bank,tabs,ledger,needs,requests", "all on: the Workshop as it is, none dimmed: " .. nav("workshop"))
  disabled.bank = true
  check(nav("workshop") == "crafts,realm,wanted,bank~,tabs~,ledger~,needs~,requests~",
    "the bank switched off: its entries stay, dimmed: " .. nav("workshop"))
  check(not UI:EntryAllowed(UI:RoomEntries("workshop", true)[4]) and UI:EntryOff(UI:RoomEntries("workshop", true)[4]),
    "a dimmed entry does not open")
  check(ids(UI:RoomEntries("workshop")) == "crafts,realm,wanted", "and is never where the room opens")
  check(not nav("workshop"):find("cleanup", 1, true), "an absent module (Cleanup's cond) stays hidden")
  disabled.bank = nil
  officer = false
  check(not nav("raids"):find("cores", 1, true), "an officer's entry stays hidden from a member, never dimmed")
  officer = true
  disabled.journal = true
  check(nav("chronicle"):find("journal~", 1, true), "an entry whose `needs` is switched off is dimmed too: " .. nav("chronicle"))
  disabled.journal = nil
  disabled.groups = true
  check(nav("groups") == "" and not UI:RoomAllowed("groups"), "a room whose every screen is off is not drawn")
  disabled.groups = nil
end

if #fails > 0 then
  for _, f in ipairs(fails) do print("FAIL: " .. f) end
  os.exit(1)
end
print(("rooms: %d checks passed"):format(checks))
