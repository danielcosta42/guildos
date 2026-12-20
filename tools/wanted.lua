-- Wanted (issue #678, specs/wanted), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua and
-- Modules/Wanted.lua.
--
-- A want belongs to its sender; only the author updates it; one open want per item, ten per member; a mail
-- sent from the screen is "on the way" until the author credits its sender; what arrives in the author's bags
-- lowers the want and is credited to the mail's sender, the trade's partner, the guild bank or the author; the
-- login and the author's own bank only rebase; a login's question is answered by each author for their own;
-- the filters and the tooltip.
--
--   luajit -e 'ADDON="."' tools/wanted.lua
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

DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UIParent = {}
RAID_CLASS_COLORS = {}
local function widget()
  local w = { scripts = {} }
  return setmetatable(w, { __index = function(_, k)
    if k == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    return function() end
  end })
end
function CreateFrame() return widget() end
local hooks = {}
function hooksecurefunc(name, fn) hooks[name] = fn end
function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
function GetRealmName() return "Realm" end
PLAYER = "Ana"
local TRADER = "Bea"
function UnitName(u) if u == "NPC" then return TRADER end return PLAYER end
function UnitClass() return "Warrior", "WARRIOR" end
local NOW, CLOCK = 1790000000, 1000
function GetServerTime() return NOW end
function GetTime() return CLOCK end
time = function() return NOW end
date = os.date
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
C_Timer = { After = function() end, NewTicker = function() end }
function GetNumGuildMembers() return 0 end
function IsInGuild() return true end
function GetLocale() return "enUS" end
local ITEMS = { [100] = "Wool Cloth", [200] = "Iron Ore", [300] = "Linen Cloth" }
function GetItemInfo(id)
  local n = tonumber(tostring(id):match("(%d+)"))
  if not n then for k, v in pairs(ITEMS) do if v == id then n = k end end end
  local name = n and ITEMS[n]
  return name, name and ("|cffffffff|Hitem:" .. n .. "::::|h[" .. name .. "]|h|r")
end

-- What I carry, by item: bags and bank.
local BAGS, BANK = {}, {}
function GetItemCount(id, withBank)
  return (BAGS[id] or 0) + (withBank and (BANK[id] or 0) or 0)
end
function GetTradeTargetItemLink(i) if i == 1 then return "item:100" end end
function GetInboxHeaderInfo(i) return nil, nil, i == 1 and "Cid" or "Dan" end
function TakeInboxItem() end
function AutoLootMailItem() end
function SendMail() end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")

local timers = {}
GuildOS.Compat.After = function(d, fn) timers[#timers + 1] = { at = CLOCK + (d or 0), fn = fn } end
local function runTimers()
  while #timers > 0 do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = table.remove(timers, 1)
    if t.at > CLOCK then CLOCK = t.at end
    t.fn()
  end
end
local wire = {}
GuildOS.SyncService = {
  handlers = {},
  On = function(self, d, fn) self.handlers[d] = fn end,
  Publish = function(_, d, act, data) wire[#wire + 1] = { d = d, act = act, data = data } end,
}
local printed = {}
GuildOS.Print = function(_, msg) printed[#printed + 1] = msg end

dofile(ADDON .. "/Modules/Wanted.lua")
local W = GuildOS.Wanted
local K = W.KeyOf
local ANA, BEA, CID, DAN = K("Ana"), K("Bea"), K("Cid"), K("Dan")
check(ANA and ANA ~= BEA, "member keys")
check(W:MyKey() == ANA, "my key is the player's")

local function fresh()
  GuildOS.db = { settings = {}, members = {} }
  wire, printed, timers = {}, {}, {}
  BAGS, BANK = {}, {}
  W.answeredAt, W.answerPending = nil, nil
  W.state.base, W.state.armed, W.state.bankOpen, W.state.gbankOpen = {}, false, false, false
  W.state.trade, W.state.mail, W.state.mailOpen, W.state.mailPending, W.state.lastSend = nil, nil, nil, nil, nil
  W:Initialize()
  timers = {}
end
local function last(act)
  for i = #wire, 1, -1 do if wire[i].act == act then return wire[i] end end
end
local function from(sender, act, data)
  GuildOS.SyncService.handlers.wanted({ act = act, data = data }, sender)
end
local function arm()
  W.state.armed = true
  for item in pairs(W:MyOpenItems()) do W:Rebase(item) end
end

-- ── Posting ─────────────────────────────────────────────────────────────
fresh()
local w = W:Post(100, 20, "for| bags")
check(w and w.st == "open" and w.who == ANA and w.n == 20 and w.got == 0, "a want is posted, open, mine")
check(w.note == "for bags", "a note loses its pipes")
check(last("new") and last("new").data.id == w.id and last("new").data.item == 100, "and it is sent")
local again, _, added = W:Post(100, 30)
check(again == w and added and w.n == 50, "the same item again adds to it")
check(last("upd") and last("upd").data.n == 50, "and the new count is sent")
for i = 2, W.OPEN_PER do check(W:Post(1000 + i, 1), "up to ten open") end
local none, why = W:Post(5000, 1)
check(none == nil and why, "an eleventh is refused, and says why")
check(W:Post(0, 1) == nil and W:Post("x", 1) == nil, "no item, no want")
fresh()
check(W:Post(100, 99999).n == W.MAX_N and W:Post(200, -3).n == 1, "a count is clamped, not dropped")
check(W.ParseItem("|cffffffff|Hitem:200::::|h[Iron Ore]|h|r") == 200 and W.ParseItem("300") == 300
  and W.ParseItem("Wool Cloth") == 100 and W.ParseItem("nothing at all") == nil, "an item from a link, an id or a name")

-- ── What arrives from others ────────────────────────────────────────────
fresh()
from("Bea", "new", { id = "B1", who = "Ana", item = 100, n = 5, got = 4, st = "done", ts = NOW })
local b1 = W:Get("B1")
check(b1 and b1.who == BEA and b1.got == 0 and b1.st == "open", "the author is the sender, and it starts open, empty")
from("Bea", "new", { id = "B2", item = 100, n = 3 })
check(W:Get("B2") == nil, "a second open want for the same item: refused")
from("Bea", "new", { id = "B3", item = 200, n = 1, ts = NOW + 99999 })
check(W:Get("B3").ts <= NOW + W.FUTURE, "a time from the future is clamped")
from("Cid", "upd", { id = "B1", got = 5, st = "done", at = NOW + 1 })
check(b1.got == 0 and b1.st == "open", "only the author updates a want")
from("Bea", "upd", { id = "B1", got = 2, by = { Cid = 2 }, at = NOW + 1 })
check(b1.got == 2 and b1.by[CID] == 2, "the author does")
from("Bea", "upd", { id = "B1", got = 0, at = NOW })
check(b1.got == 2, "an older update is ignored")
from("Bea", "upd", { id = "B1", got = 5, at = NOW + 2 })
check(b1.st == "done", "all of it: filled")

-- The guild hears of a want I can help with, once.
fresh()
BAGS[300] = 12
from("Dan", "new", { id = "D1", item = 300, n = 10 })
check(#printed == 1 and printed[1]:find("you carry 12"), "a want for something I carry is said")
from("Dan", "new", { id = "D2", item = 200, n = 10 })
check(#printed == 1, "one for something I do not carry is not")

-- ── On the way ──────────────────────────────────────────────────────────
fresh()
from("Bea", "new", { id = "S", item = 100, n = 20 })
local s = W:Get("S")
check(W:Apply("sent", { id = "S", n = 5, at = NOW }, BEA) == nil, "the author does not send to themselves")
from("Cid", "sent", { id = "S", n = 5, at = NOW })
from("Dan", "sent", { id = "S", n = 4, at = NOW })
check(W.OnTheWay(s) == 9, "two guildmates' mails are on the way")
from("Cid", "sent", { id = "S", n = 2, at = NOW + 1 })
check(s.way[CID].n == 7, "a second mail from the same one adds up")
from("Bea", "upd", { id = "S", got = 7, by = { Cid = 7 }, at = NOW + 60 })
check(s.way[CID] == nil and s.way[DAN] and W.OnTheWay(s) == 4, "the author credits Cid: his mails arrived, Dan's are still on the way")
NOW = NOW + W.WAY_DAYS * 86400 + 10
check(W.OnTheWay(s) == 0, "on the way is forgotten after three days")
NOW = NOW - W.WAY_DAYS * 86400 - 10
from("Bea", "upd", { id = "S", st = "cancelled", at = NOW + 120 })
check(next(s.way) == nil, "a closed want has nothing on the way")
check(W:Apply("sent", { id = "S", n = 1, at = NOW }, CID) == nil, "and takes no more")

-- ── The author's client counts what arrives ─────────────────────────────
fresh()
BAGS[100] = 3
local mine = W:Post(100, 20)
W:CheckBags()
BAGS[100] = 10
W:CheckBags()
check(mine.got == 0, "nothing counts before the login settles")
arm()
check(W.state.armed, "armed after the login's wait")
wire = {}
BAGS[100] = 15
W:CheckBags()
check(mine.got == 5 and mine.by[W.SELF] == 5, "five more in my bags: credited to me (a loot, a purchase)")
check(last("upd") and last("upd").data.got == 5, "and the update is sent")
-- The bank: moving between bags and bank is not an arrival; the bank opening only rebases.
BAGS[100], BANK[100] = 5, 10
W:CheckBags()
check(mine.got == 5, "deposited in the bank: the count is bags and bank together")
W:OnEvent("BANKFRAME_OPENED")
BANK[100] = 40
W:CheckBags()
check(mine.got == 5, "the bank's contents arriving while it is open do not count")
W:OnEvent("BANKFRAME_CLOSED")
-- A mail opened from Cid.
hooks.TakeInboxItem(1)
BAGS[100] = BAGS[100] + 4
W:CheckBags()
check(mine.got == 9 and mine.by[CID] == 4, "a mail from Cid: credited to Cid")
check(printed[#printed]:find("Cid sent you"), "and I am told")
-- A trade with Bea, who put the item in.
CLOCK = CLOCK + 60
W:OnEvent("TRADE_SHOW")
W:OnEvent("TRADE_TARGET_ITEM_CHANGED")
W:OnEvent("UI_INFO_MESSAGE", nil, ERR_TRADE_COMPLETE or "Trade complete.")
W.state.trade.open = false; W.state.trade.at = CLOCK
BAGS[100] = BAGS[100] + 6
W:CheckBags()
check(mine.got == 15 and mine.by[BEA] == 6, "a trade with Bea: credited to Bea")
-- The guild bank.
CLOCK = CLOCK + 60
W:OnEvent("GUILDBANKFRAME_OPENED")
BAGS[100] = BAGS[100] + 2
W:CheckBags()
check(mine.by[W.BANK] == 2, "taken out of the guild bank: credited to the bank")
W:OnEvent("GUILDBANKFRAME_CLOSED")
printed = {}
BAGS[100] = BAGS[100] + 50
W:CheckBags()
check(mine.got == 20 and mine.st == "done", "the rest arrives: the want is filled, never past its count")
check(printed[#printed]:find("is filled"), "and I am told")
check(mine.by[W.SELF] == 8, "only what it still wanted is credited")
BAGS[100] = BAGS[100] + 5
W:CheckBags()
check(mine.got == 20, "a filled want counts no more")
check(W.CreditText(mine):find("Wool") == nil and W.CreditText(mine):find("themselves 8", 1, true), "the credits in a line")

-- ── Sending from the screen ─────────────────────────────────────────────
fresh()
from("Bea", "new", { id = "M", item = 100, n = 20 })
local m = W:Get("M")
local how, err = W:Send("M")
check(how == nil and err, "I carry none: nothing to send, and it says why")
BAGS[100] = 8
check(W:ToSend(m) == 8, "I send what I carry, at most what is wanted")
from("Cid", "sent", { id = "M", n = 15, at = NOW })
check(W:ToSend(m) == 5, "less what is already on the way")
local filled
GuildOS.Compat.MailFreeSlots = function() return { 1, 2 } end
GuildOS.Compat.FillSendMail = function(to) filled = to end
GuildOS.Compat.ShowSendMail = function() end
W.PutItem = function(_, item, n) return n end
W.state.mailOpen = true
how = W:Send("M")
check(how == "mail" and filled == "Bea", "the mailbox open: the mail is written to Bea")
wire = {}
hooks.SendMail("Bea", "Wanted: Wool Cloth")
W:OnMailSent()
check(last("sent") and last("sent").data.n == 5 and m.way[ANA].n == 5, "the mail went: on the way, for everyone")
wire = {}
hooks.SendMail("Bob", "hello")
W:OnMailSent()
check(last("sent") == nil, "another mail is not announced")
check(W:Send("nope") == nil, "an unknown want is not sent to")

-- ── A login's question ──────────────────────────────────────────────────
fresh()
W:Post(100, 5)
from("Bea", "new", { id = "X", item = 200, n = 3 })
from("Cid", "ask", {})
runTimers()
local have = last("have")
check(have and #have.data.l == 1 and have.data.l[1].who == nil, "I answer for my own wants only")
wire = {}
from("Dan", "ask", {})
runTimers()
check(last("have") == nil, "and not again within two minutes")
fresh()
from("Bea", "have", { l = { { id = "H1", item = 100, n = 4, got = 1, ts = NOW }, { id = "H2", who = "Cid", item = 200, n = 1, ts = NOW } } })
check(W:Get("H1") and W:Get("H1").who == BEA and W:Get("H1").got == 1, "an answer brings the author's wants")
check(W:Get("H2").who == BEA, "every want in it is the sender's, whatever it says")
from("Cid", "have", { l = { { id = "H1", item = 100, n = 4, got = 4, st = "done", ts = NOW, at = NOW + 50 } } })
check(W:Get("H1").got == 1, "a guildmate does not speak for Bea's want")
from("Bea", "have", { l = { { id = "H1", item = 100, n = 4, got = 3, ts = NOW, at = NOW + 50 } } })
check(W:Get("H1").got == 3, "Bea does, when newer")

-- ── Lists, filters, tooltip ─────────────────────────────────────────────
fresh()
BAGS[300] = 2
W:Post(200, 5)
from("Bea", "new", { id = "L1", item = 100, n = 4 })
from("Cid", "new", { id = "L2", item = 300, n = 9 })
check(#W:Rows("all") == 3, "all the open wants")
check(#W:Rows("mine") == 1 and W:Rows("mine")[1].item == 200, "Mine")
check(#W:Rows("have") == 1 and W:Rows("have")[1].id == "L2", "I have it: Cid's linen, which I carry")
check(W:Rows("all")[1].id == "L2", "the ones I can help with first")
check(#W:Rows("all", "bea") == 1 and #W:Rows("all", "linen") == 1 and #W:Rows("all", "zzz") == 0, "filtered by player or item")
local open, can = W:Counts()
check(open == 3 and can == 1, "the numbers")
from("Dan", "new", { id = "L3", item = 100, n = 10 })
local ws = W:WantersOf(100)
check(#ws == 2 and ws[1].who == DAN and ws[1].left == 10, "who wants an item, the most first")
local lines = {}
local tt = { AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. "=" .. b end, Show = function() end }
GuildOS.Compat.TooltipItem = function() return "Wool Cloth", "item:100" end
GuildOS.ShowsItemTooltipInfo = function() return true end
local ink = { r = 1, g = 1, b = 1 }
GuildOS.Colors = GuildOS.Colors or { gold = ink, text = ink }
W.AddTooltipLines(tt)
check(lines[1] == "Wanted=Dan 10 · Bea 4", "the tooltip names them: " .. tostring(lines[1]))
check(W:Cancel("L1") == false, "I do not cancel Bea's want")
local my = W:Rows("mine")[1]
check(W:Cancel(my.id) and my.st == "cancelled", "I cancel mine")
check(#W:Rows("all") == 4, "a closed want of mine stays in my list a while")
NOW = NOW + W.KEEP_DAYS * 86400 + 60
W:Prune()
check(W:Get(my.id) == nil, "and goes after a week")
NOW = NOW + W.OPEN_DAYS * 86400
check(W.StateOf(W:Get("L3")) == "expired", "an open want nobody filled expires")

print("wanted: " .. checks .. " checks passed")
