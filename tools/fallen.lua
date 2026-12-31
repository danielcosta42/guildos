-- The fallen of a Hardcore realm (issue #786, the site's specs/208), run against the real Modules/Fallen.lua and the
-- Hardcore functions of Core/Compat.lua.
--
-- What this holds: nothing happens off a Hardcore realm; a record is checked as the site's door checks it and two copies
-- meet by the site's rule (fallen-wire.ts, the same examples); my own death marks me and being alive undoes it, never
-- an officer's mark; the game's announcement marks only a guildmate, and only an officer's client tells the guild; a
-- member writes only their own characters and never undoes an officer; a new character under the name undoes the mark;
-- the fallen leave the raid invites and the core's seats; the export says only what the site's door takes.
--
--   luajit -e 'ADDON="."' tools/fallen.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then io.stderr:write("FAIL: " .. what .. "\n"); os.exit(1) end
end

local NOW = 1801000000
local officer, me, hardcore, dead = false, "Mira", true, false
local published, roster, timers, frames = {}, {}, {}, {}
function GetServerTime() return NOW end
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i)
  local r = roster[i]
  if r then return r.name, "Raider", 3, r.level, nil, nil, nil, nil, true, nil, "MAGE", nil, nil, nil, nil, nil, r.guid end
end
function CreateFrame()
  local f = { events = {} }
  function f:SetScript(_, fn) self.fn = fn end
  frames[#frames + 1] = f
  return f
end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), db = {}, Client = {} }
function GuildOS:IsOfficer() return officer end
function GuildOS:IsOfficerByName(n) return n == "Boss" end
function GuildOS:GetPlayerKey(n) return n end
function GuildOS:SenderKey(n) return n end
function GuildOS:SenderName(n) return n end
function GuildOS:LocalMemberKey(k) return k end
function GuildOS:KeyOfRosterName(n) return n end
function GuildOS:IsOnGuildDB() return true end
function GuildOS:DateText() return "05/02" end
function GuildOS:SafeCall(fn, ...) return pcall(fn, ...) end
function GuildOS:RosterKey(n) for _, r in ipairs(roster) do if r.name == n then return n end end end
function GuildOS:GetLinkedChars(k) if k == "Mira" or k == "Miralt" then return { "Mira", "Miralt" } end return { k } end
GuildOS.SyncService = {
  On = function(self, _, fn) self.fn = fn end,
  Publish = function(_, dom, act, data) published[#published + 1] = { dom = dom, act = act, list = data.list } end,
}
GuildOS.Compat = {
  IsHardcore = function() return hardcore end, PlayerDead = function() return dead end, PlayerName = function() return me end,
  PlayerLevel = function() return 42 end, PlayerGUID = function() return "Player-1-A" end,
  IsSecret = function(...) for i = 1, select("#", ...) do if (select(i, ...)) == "SECRET" then return true end end return false end,
  GuildRosterGUID = function(i) return roster[i].guid end,
  RegisterEvent = function(f, e) f.events[e] = true end,
  After = function(s, fn) timers[#timers + 1] = { s = s, fn = fn } end,
}
dofile(ADDON .. "/Modules/Fallen.lua")
local F = GuildOS.Fallen
local function reset(o, who)
  GuildOS.db, published, officer, me, dead, F._active = {}, {}, o or false, who or "Mira", false, nil
  roster = { { name = "Mira", level = 42, guid = "Player-1-A" }, { name = "Tarn", level = 30, guid = "Player-1-T" } }
end
local function fall(t) t.key, t.by, t.how = t.key or "Tarn", t.by or "Tarn", t.how or "self"; return t end

-- ── The record, as the site's door takes it ─────────────────────────────
reset()
local good = fall({ at = NOW, changedAt = NOW, level = 30 })
check(F.Clean(good, NOW).key == "Tarn", "a whole record is taken")
for field, bad in pairs({ key = "", at = 0, changedAt = NOW - 1, by = "a|b", how = "ghost", level = 101, undone = 1 }) do
  local r = {}
  for k, v in pairs(good) do r[k] = v end
  r[field] = bad
  local ok, why = F.Clean(r, NOW)
  check(ok == nil and why == field, "a bad " .. field .. " is refused")
end
check(F.Clean(fall({ at = NOW + 601, changedAt = NOW + 601 }), NOW) == nil, "a clock ahead of ours is refused")

-- ── Two copies ──────────────────────────────────────────────────────────
local d10, u20 = { at = 10, changedAt = 10, how = "heard" }, { at = 10, changedAt = 20, how = "self", undone = true }
check(F.Beats(u20, d10) and not F.Beats(d10, u20), "the newer change wins")
check(F.Beats({ at = 10, changedAt = 10, how = "self", undone = true }, d10), "on a tie, the undone one")
check(not F.Beats({ at = 15, changedAt = 30, how = "heard" }, u20), "a late word of the old death does not kill again")
check(F.Beats({ at = 25, changedAt = 30, how = "heard" }, u20), "a death after the undoing does")
check(F.Beats({ at = 15, changedAt = 30, how = "officer" }, u20), "and an officer's mark does")

-- ── The announcement's name ─────────────────────────────────────────────
check(F.NameIn("|Hplayer:Tarn Oakfist|h[Tarn Oakfist]|h has been slain by Hogger! They were a level 11 Warrior.") == "Tarn Oakfist", "the link's name")
check(F.NameIn("Tarn") == "Tarn" and F.NameIn("Tarn Oakfist") == "Tarn Oakfist", "a bare name")
check(F.NameIn("Somebody died! At level 11.") == nil and F.NameIn(nil) == nil, "a sentence is not a name")

-- ── My own death ────────────────────────────────────────────────────────
hardcore = false; reset(); dead = true
check(not F:CheckSelf(true) and GuildOS.db.fallen == nil and F:ForExport() == nil, "off Hardcore nothing is kept or sent")
F:_Start(); check(#frames == 0, "nor listened to")
hardcore = true; reset(); dead = true
check(F:CheckSelf(true) and F:IsFallen("Mira") and F:Of("Mira").level == 42, "my death marks me")
check(#published == 1 and published[1].dom == "fallen" and published[1].list[1].how == "self" and published[1].list[1].guid == nil, "and is told, without the GUID")
check(not F:CheckSelf(true) and #published == 1, "once")
check(F:Chip("Mira") == "Fallen on 05/02", "the chip")
NOW, dead = NOW + 100, false
check(F:CheckSelf() and not F:IsFallen("Mira") and published[2].list[1].undone == true, "seen alive, my own client undoes it")
dead = nil; check(not F:CheckSelf(), "a client that does not say says nothing")

-- ── An officer's word ───────────────────────────────────────────────────
reset(); check(not F:Mark("Tarn") and not F:Undo("Tarn"), "a member marks nobody")
reset(true); check(F:Mark("Tarn") and F:Of("Tarn").how == "officer" and F:Of("Tarn").guid == "Player-1-T", "an officer does")
NOW = NOW + 10
check(F:Undo("Tarn") and not F:IsFallen("Tarn") and not F:Undo("Tarn"), "and undoes it, once")
reset(); F:OnSync({ act = "set", data = { list = { fall({ key = "Mira", at = NOW, changedAt = NOW, how = "officer", by = "Boss" }) } } }, "Boss")
check(F:IsFallen("Mira"), "an officer's mark stands over a living client: only an officer undoes it")
reset(); F:OnSync({ act = "set", data = { list = { fall({ key = "Mira", at = NOW, changedAt = NOW, how = "heard", by = "Boss" }) } } }, "Boss")
check(not F:IsFallen("Mira") and #published == 1, "what an officer only heard, my living client undoes at once")
reset(); dead = true
GuildOS.db.fallen = { Mira = { key = "Mira", at = NOW - 9, changedAt = NOW - 5, by = "Boss", how = "officer", undone = true } }
check(not F:CheckSelf() and F:CheckSelf(true), "a ghost at login leaves an officer's undoing, a new death does not")

-- ── Over the guild ──────────────────────────────────────────────────────
reset()
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW }) } } }, "Kess")
check(not F:IsFallen("Tarn"), "a member speaks for nobody else")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW, how = "officer" }) } } }, "Tarn")
check(F:IsFallen("Tarn") and F:Of("Tarn").how == "self", "only for themselves, and never as an officer")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 1, how = "officer", by = "Boss" }) } } }, "Boss")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 2, undone = true }) } } }, "Tarn")
check(F:IsFallen("Tarn"), "a member does not undo an officer's mark")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 3 }) } } }, "Tarn")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 4, undone = true }) } } }, "Tarn")
check(F:Of("Tarn").how == "officer", "nor by dying again first")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 5, undone = true }) } } }, "Boss")
check(F:IsFallen("Tarn"), "nor when another officer's client passes the member's undoing on")
F:OnSync({ act = "set", data = { list = { fall({ key = "Tarn", at = NOW, changedAt = NOW + 6, undone = true, how = "officer" }) } } }, "Boss")
check(not F:IsFallen("Tarn"), "an officer's own undoing does")

-- ── The game's announcement ─────────────────────────────────────────────
local LINE = "|Hplayer:%s|h[%s]|h has been slain by Hogger in Elwynn! They were a level 30 Mage."
reset()
check(F:OnAnnounced(LINE:format("Tarn", "Tarn")) and F:Of("Tarn").how == "heard" and #published == 0, "heard by a member, it stays here")
check(not F:OnAnnounced(LINE:format("Stranger", "Stranger")) and not F:OnAnnounced("SECRET"), "a stranger, or a secret, is nobody")
check(F:ForExport(true) == nil and #F:ForExport() == 1, "my own pack does not carry somebody else's death")
reset(true); F:OnAnnounced(LINE:format("Tarn", "Tarn")); check(#published == 1, "heard by an officer, the guild learns it")

-- ── A new character under the name ──────────────────────────────────────
NOW = NOW + 10
check(F:CheckReborn() == 0, "the same character stays fallen")
check(not F.IsReborn({ at = 1, guid = "a", level = 30 }, 29, "a", NOW), "one GUID is one character, whatever the level says")
roster[2].guid = "Player-1-N"; check(F:CheckReborn() == 1 and GuildOS.db.fallen.Tarn.how == "reborn", "another GUID is another character")
F:TakeSite({ fall({ at = NOW + 1, changedAt = NOW + 1, how = "armory", by = "guildos.me", level = 30 }) })
check(F:IsFallen("Tarn") and F:CheckReborn() == 0, "the site's death is taken")
roster[2].level = 3; check(F:CheckReborn() == 0, "a level behind just after the death may be an old roster")
NOW = NOW + 3700; check(F:CheckReborn() == 1, "and a lower level is another character too")

-- ── The events and the clean-up ─────────────────────────────────────────
reset(); F:Initialize()
local f = frames[1]
check(f and f.events.HARDCORE_DEATHS and f.events.PLAYER_DEAD and #frames == 1, "the game's events are listened to, once")
dead = true; f.fn(f, "PLAYER_DEAD"); check(F:IsFallen("Mira"), "PLAYER_DEAD marks me")
GuildOS.db.fallen.Old = { key = "Old", at = 1, changedAt = NOW - 91 * 86400, by = "x", how = "self" }
GuildOS.db.fallen.Back = { key = "Back", at = 1, changedAt = NOW - 181 * 86400, by = "x", how = "self", undone = true }
GuildOS.db.fallen.Tarn = { key = "Tarn", at = 1, changedAt = NOW - 400 * 86400, by = "x", how = "self" }
check(F:Prune() == 2 and F:IsFallen("Tarn"), "the undone and the long gone are dropped, a ghost on the roster stays")

-- ── The raid's invites and the core's seats ─────────────────────────────
local function body(path, head)
  local h = assert(io.open(ADDON .. "/" .. path, "rb")); local s = h:read("*a"):gsub("\r", ""); h:close()
  local a = assert(s:find(head, 1, true), head); local b = assert(s:find("\nend\n", a, true))
  return s:sub(a, b + 4)
end
local env = setmetatable({ RaidTools = { _asked = {} }, offlineKeys = function() return {} end, banned = function() return false end, INVITE_WAIT = 60,
  CoreManager = {}, CLASS_BUFFS_MAP = {}, IMPORTANT_BUFFS_LIST = {}, GetTime = function() return 0 end }, { __index = _G })
for _, src in ipairs({ body("Modules/RaidTools.lua", "function RaidTools:InvitePlan"), body("Modules/CoreManager.lua", "function CoreManager:GetComposition") }) do
  setfenv(assert(loadstring(src)), env)()
end
local pending, skipped = env.RaidTools:InvitePlan({ { key = "Tarn", name = "Tarn", status = "signed" }, { key = "Kess", name = "Kess", status = "signed" } })
check(#pending == 1 and pending[1].key == "Kess" and skipped.fallen[1].key == "Tarn", "the fallen are not invited, and are named")
function env.CoreManager:GetMembers() return { Tarn = { class = "MAGE", role = "rdps" }, Kess = { class = "MAGE", role = "rdps" }, Mira = { status = "bench" } } end
local comp = env.CoreManager:GetComposition("x")
check(comp.total == 1 and comp.roleCounts.rdps == 1 and comp.bench == 0, "nor counted in the core")

do   -- the core's own "Invite all"
  local cenv = setmetatable({ CI = { _asked = {}, _answer = {}, People = function() return { { key = "Tarn" }, { key = "Kess" } } end },
    Compat = function() return GuildOS.Compat end, guildByKey = function() return {} end, groupIndex = function() return {} end,
    inGroupOf = function() end, INVITE_WAIT = 60, ANSWER_HOLD = 300, GetNumGroupMembers = function() return 0 end }, { __index = _G })
  setfenv(assert(loadstring(body("Modules/CoreInvite.lua", "function CI:Survey"))), cenv)()
  local s = cenv.CI:Survey("x", 0)
  check(#s.invite == 1 and s.invite[1].key == "Kess" and s.fallen[1].key == "Tarn", "the core's Invite all passes the fallen over")
end

-- ── Compat ──────────────────────────────────────────────────────────────
do
  local h = assert(io.open(ADDON .. "/Core/Compat.lua", "rb")); local s = h:read("*a"):gsub("\r", ""); h:close()
  local a, b = s:find("function Compat.IsHardcore()", 1, true), s:find("-- My character's level and GUID", 1, true)
  local g = setmetatable({ Compat = GuildOS.Compat }, { __index = _G })
  setfenv(assert(loadstring(s:sub(a, b - 1))), g)()
  local C = GuildOS.Compat
  check(C.IsHardcore() == false, "a client without the rule is not Hardcore")
  g.C_GameRules = { IsHardcoreActive = function() return true end }; check(C.IsHardcore() == true, "a Hardcore realm is")
  g.C_GameRules = { IsHardcoreActive = function() error("x") end }; check(C.IsHardcore() == false, "an error is a no")
  check(C.PlayerDead() == nil, "no call, no answer")
  g.UnitIsDeadOrGhost = function() return true end; check(C.PlayerDead() == true, "dead")
  g.UnitIsFeignDeath = function() return true end; check(C.PlayerDead() == false, "feigning is not dying")
end
print("fallen: " .. checks .. " checks passed")
