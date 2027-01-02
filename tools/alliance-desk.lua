-- The open alliance managed from the game (Modules/AllianceDesk.lua, issue #617, guildos-web specs/156 §6):
--   * a request is checked as the site checks it, kept until the site answers, and goes on every guild master's
--     export (GOSCOMP1.allianceOps, at most 10, oldest first); never on anybody else's;
--   * the desk (GOSGILD1.allianceDesk) is read to its shape: invites, sent invites and answers;
--   * an answer takes the request off the queue (a refusal kept with its reason); a week unanswered drops it;
--   * the screen's state: none, invited, member, leader, family.
--   luajit -e 'ADDON="."' tools/alliance-desk.lua
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local NOW = 1794000000
function GetServerTime() return NOW end
local gm, officer = true, true
local inbox = {}
local site, cfg = nil, nil
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Compat = { After = function() end, InCombat = function() return false end },
  db = {},
}
function GuildOS:IsGuildMaster() return gm end
function GuildOS:IsOfficer() return officer end
function GuildOS:StillOnGuildDB() return true end
function GuildOS:Utf8Len(s) return #s end
function GuildOS:SafeCall(fn, ...) return true, fn(...) end
local printed = {}
function GuildOS:Print(m) printed[#printed + 1] = m end
function GuildOS.Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v or nil end
function GuildOS.SameGuildName(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end
GuildOS.Alliance = {
  NormalizeTag = function(t) return (tostring(t or ""):upper():gsub("[^A-Z0-9]", "")) end,
  MyGuildName = function() return "Guilda A" end,
}
GuildOS.AllianceLink = {
  Config = function() return cfg end,
  Active = function() return cfg ~= nil end,
  Source = function() return cfg and (cfg.site and "site" or cfg.from or "pasted") end,
  Share = function() return {} end,
  CoversFamily = function() return false end,
}
GuildOS.CompanionImport = { GuildBlock = function() return inbox end }
dofile(ADDON .. "/Modules/AllianceDesk.lua")
local D = GuildOS.AllianceDesk

-- ── Build: as the site's readOp ─────────────────────────────────────────
check(D.Build("create", { name = "Pacto", tag = "pdn!" }).tag == "PDN", "create: the tag cleaned")
check(select(2, D.Build("create", { name = "P", tag = "PDN" })) == "bad-name", "a one-letter name is refused")
check(select(2, D.Build("create", { name = "Pacto", tag = "" })) == "bad-tag", "an empty tag is refused")
check(select(2, D.Build("create", { name = "Pac|to", tag = "PDN" })) == "bad-name", "a bar in the name is refused")
check(D.Build("invite", {}).guild == nil and D.Build("invite", { guild = "Corvos" }).guild == "Corvos", "invite: open or named")
check(select(2, D.Build("accept", {})) == "invite-gone" and select(2, D.Build("accept", { code = "A", invite = "i" })) == "invite-gone",
  "accept takes a code or an invite, exactly one")
check(D.Build("accept", { code = " AB12 " }).code == "AB12", "a code is trimmed")
check(select(2, D.Build("remove", {})) == "not-member", "remove names a guild")
check(select(2, D.Build("items", { items = { chat = true } })) == "op", "items must name every item")
check(select(2, D.Build("nope", {})) == "op", "an unknown op is refused")

-- ── The queue and the export ───────────────────────────────────────────
local id = D:Ask("create", { name = "Pacto do Norte", tag = "PDN" })
check(type(id) == "string" and id:match("^[A-Za-z0-9-]+$") and #id <= 32, "a request id the site takes")
local out = D:ForExport()
check(#out == 1 and out[1].id == id and out[1].op == "create" and out[1].at == NOW and out[1].name == "Pacto do Norte",
  "the export carries it as the contract says")
check(D:ForExport()[1].id == id, "and carries it again until it is answered")
local items = {}
for _, i in ipairs(D.ITEMS) do items[i] = false end
D:Ask("items", { items = items })
items.chat = true
D:Ask("items", { items = items })
local n = 0
for _, r in ipairs(D:Store().list) do if r.op == "items" then n = n + 1 end end
check(n == 1 and D:Waiting("items").items.chat == true, "a second items change replaces the one waiting")
for i = 1, 12 do D:Ask("invite", { guild = "G" .. i }) end
check(#D:ForExport() == D.MAX_OPS and D:ForExport()[1].id == id, "at most 10 a upload, oldest first")
gm = false
check(D:ForExport() == nil and select(2, D:Ask("leave")) == "not-yours", "an officer the site has not cleared neither asks nor exports")
-- An officer with the permission (the site's desk says the code's owner decides): asks and exports like the guild master.
inbox = { allianceDesk = { decides = true } }
check(D:CanDecide() == true and D:ForExport() ~= nil, "an officer with the permission decides")
officer = false
check(D:CanDecide() == false, "a member is never cleared, whatever the desk says")
officer = true
inbox = { allianceDesk = { decides = "yes" } }
check(D:CanDecide() == false, "only a real true clears")
inbox = {}
gm = true

-- ── The desk ───────────────────────────────────────────────────────────
local desk = D.Read({
  invites = { { id = "i1", alliance = "Norte", tag = "PDN", from = "Laminas", expiresAt = NOW + 3600 },
              { id = "bad", alliance = "x|y", tag = "PDN", from = "L", expiresAt = NOW } },
  sent = { { id = "s1", guild = "Corvos", expiresAt = NOW + 60 }, { id = "s2", open = true, expiresAt = NOW + 60 },
           { id = "s3", expiresAt = NOW + 60 } },
  replies = { { id = id, op = "create", ok = true, at = NOW }, { id = "x", op = "zap", ok = true, at = NOW } },
})
check(#desk.invites == 1 and desk.invites[1].from == "Laminas", "an invite out of shape is passed over alone")
check(#desk.sent == 2 and desk.sent[2].open == true, "a sent invite neither named nor open is passed over")
check(#desk.replies == 1, "an answer for an unknown op is passed over")
check(D.Read("junk") == nil, "a desk that is not a table is nothing")

-- An answer takes the request off; a refusal stays with its reason until dismissed.
D:Store().list = {}
local a1 = D:Ask("create", { name = "Pacto do Norte", tag = "PDN" })
local a2 = D:Ask("invite", { guild = "Corvos" })
inbox.allianceDesk = { replies = { { id = a1, op = "create", ok = true, at = NOW },
                                   { id = a2, op = "invite", ok = false, reason = "unknown-guild", at = NOW } } }
check(D:Reconcile() == true and #D:Pending() == 0, "both answered: nothing waits")
local ref = D:Refusals()
check(#ref == 1 and ref[1].why == "guildos.me knows no guild by that name in this world." and ref[1].label == "Invite Corvos",
  "the refusal, with what it was and why")
D:Dismiss(ref[1].id)
check(#D:Refusals() == 0, "dismissed, it is gone")
check(D.WhyText("weird") == "Refused (weird).", "an unknown reason still reads, named")
-- An open code given back.
local a3 = D:Ask("invite", {})
inbox.allianceDesk = { replies = { { id = a3, op = "invite", ok = true, at = NOW, code = "ZX98", expiresAt = NOW + 86400 } } }
D:Reconcile()
check(select(1, D:OpenCode()) == "ZX98", "the open code the site gave back")
-- A week unanswered: dropped, said as stale.
inbox.allianceDesk = nil
local a4 = D:Ask("leave")
D:Store().list[#D:Store().list].at = NOW - D.STALE - 1
D:Reconcile()
local stale = false
for _, r in ipairs(D:Refusals()) do if r.id == a4 and r.why:find("7 days", 1, true) then stale = true end end
check(stale and #D:Pending() == 0, "a week unanswered is dropped and said")

-- Sent invites: one a revoke waits for leaves the list.
inbox.allianceDesk = { sent = { { id = "s1", guild = "Corvos", expiresAt = NOW + 60 }, { id = "s2", open = true, expiresAt = NOW - 1 } } }
check(#D:Sent() == 1, "an expired sent invite is not listed")
D:Ask("revoke", { invite = "s1" })
check(#D:Sent() == 0, "and one being cancelled neither")
D:Store().list = {}

-- ── The screen's state ─────────────────────────────────────────────────
inbox.allianceDesk = nil
check(D:State().mode == "none", "no site alliance, no invite: none")
inbox.allianceDesk = { invites = { { id = "i1", alliance = "Norte", tag = "PDN", from = "Laminas", expiresAt = NOW + 3600 } } }
check(D:State().mode == "invited", "an invite: invited")
D:Decline("i1")
check(D:State().mode == "none" and #D:Invites() == 0, "declined here: none (the site lets it expire)")
cfg = { site = true, tag = "PDN" }
GuildOS.db.allianceLinkSite = { name = "Norte", leader = "Guilda A", guilds = { { name = "Guilda A" } } }
check(D:State().mode == "leader", "the site's alliance led by this guild: leader")
GuildOS.db.allianceLinkSite.leader = "Laminas"
check(D:State().mode == "member", "led by another: member")
cfg = { site = false, tag = "PDN" }
local s = D:State()
check(s.mode == "none" and s.pasted == true, "a hand-pasted code: no site alliance, pasted")
check(s.code == "PDN", "and the alliance it names")
cfg = { site = false, tag = "PDN", from = "note" }
s = D:State()
check(s.code == "PDN" and not s.pasted, "the guild master's note: in force, and not pasted (#794)")
cfg = nil
check(D:CompanionState() == "on", "a guild block read: the companion is on")
GuildOS.CompanionImport = { GuildBlock = function() return nil end }
check(D:CompanionState() == "none", "no block: no companion")
GuildOS.Companion = { IsEnabled = function() return false end }
check(D:CompanionState() == "off", "switched off in the game: off")

-- ── The family's move, said once to an officer ─────────────────────────
GuildOS.Family = { Active = function() return true end }
check(D:FamilyMovedDue() == true, "a family officer is told the family moved")
D:_TellFamilyMoved()
D:_TellFamilyMoved()
check(#printed == 1, "once in the chat")
D:FamilyMovedSeen()
check(D:FamilyMovedDue() == false, "and the card is gone once seen")

print(("alliance-desk: %d checks passed"):format(checks))
