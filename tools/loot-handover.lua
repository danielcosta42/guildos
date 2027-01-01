-- Handing over by trade what was rolled after the boss (issue #768), the real Core/Core.lua, Core/Compat.lua,
-- Core/Utils.lua, Core/Data.lua, Core/Style.lua, UI/Helpers.lua, UI/Kit.lua, Modules/CoreManager.lua, Modules/Points.lua, Modules/LootRule.lua,
-- Modules/LootMaster.lua and Modules/LootHandover.lua under a stubbed client with bags and a trade window, once as
-- Anniversary and once as WoW: Forever (surnames, secret names):
--   * the list is kept over a reload, per character, a day at most; login says it in the chat and opens no window;
--   * a trade with a winner, whoever opened it, gets their items, six at most, the right suffix, the copy with the
--     least trade time left and never the loot master's own bound one first; nobody else's trade gets anything;
--   * an item leaves the list only when the game says the trade went through; a cancelled one stays;
--   * the window's button: Trade near, a whisper far, Put in trade while one is open; the winner near, Give trades;
--   * two people one name could be, or a name kept secret: nothing goes in by itself;
--   * a trade cancelled at any point leaves no held cursor, no trade believed open and nothing that needs a reload, also
--     when another loot addon fills the same trade; one reopened at once gets the items when the game lets go of them;
--   * the time running out is said once; a trade to the wrong person is said; undo and move keep the list right.
--
--   luajit -e 'ADDON="."' tools/loot-handover.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks, CLIENT = 0, "?"
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL (" .. CLIENT .. "): " .. tostring(what) .. "\n")
    os.exit(1)
  end
end

-- Fields of the game's own templates, never methods.
local NOTMETHOD = { ScrollBar = 1, ScrollUpButton = 1, ScrollDownButton = 1, ThumbTexture = 1, Text = 1, Left = 1, Right = 1, Middle = 1,
  Icon = 1, NineSlice = 1, Background = 1, Border = 1, TitleText = 1, CloseButton = 1, EditBox = 1 }
local function widget(kind, parent)
  local w = { kind = kind, parent = parent, scripts = {}, shown = true, enabled = true, w = 0, h = 0 }
  return setmetatable(w, { __index = function(_, k)
    if NOTMETHOD[k] then return nil end
    if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
    if k == "GetScript" then return function(self, n) return self.scripts[n] end end
    if k == "HookScript" then return function(self, n, fn)
      local was = self.scripts[n]
      self.scripts[n] = was and function(...) was(...); fn(...) end or fn
    end end
    if k == "SetText" then return function(self, t) self.text = t end end
    if k == "GetText" then return function(self) return self.text or "" end end
    if k == "SetSize" then return function(self, a, b) self.w, self.h = a, b end end
    if k == "SetWidth" then return function(self, a) self.w = a end end
    if k == "SetHeight" then return function(self, a) self.h = a end end
    if k == "GetWidth" then return function(self) return self.w end end
    if k == "GetHeight" then return function(self) return self.h end end
    if k == "GetStringWidth" then return function(self) return #(self.text or "") * 6 end end
    if k == "GetStringHeight" then return function() return 12 end end
    if k == "GetFrameLevel" then return function() return 1 end end
    if k == "GetAlpha" or k == "GetEffectiveScale" or k == "GetScale" then return function() return 1 end end
    if k == "SetFont" then return function() return true end end
    if k == "Hide" then return function(self)
      local was = self.shown
      self.shown = false
      if was and self.scripts.OnHide then self.scripts.OnHide(self) end
    end end
    if k == "Show" then return function(self)
      local was = self.shown
      self.shown = true
      if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
    end end
    if k == "SetShown" then return function(self, v) if v then self:Show() else self:Hide() end end end
    if k == "IsShown" then return function(self) return self.shown end end
    if k == "IsMouseOver" or k == "HasFocus" then return function() return false end end
    if k == "Enable" then return function(self) self.enabled = true end end
    if k == "Disable" then return function(self) self.enabled = false end end
    if k == "IsEnabled" then return function(self) return self.enabled end end
    if k == "CreateFontString" or k == "CreateTexture" then return function(self) return widget(k, self) end end
    if k == "GetChildren" or k == "GetRegions" then return function() return end end
    if type(k) == "string" and k:find("^%u") then return function() end end
    return nil
  end })
end

local NOW, CLOCK = 1791000000, 100
local SECRET = {}   -- what the client gives for a name it keeps to itself

local function link(id, name, suffix)
  return "|cffa335ee|Hitem:" .. id .. "::::::" .. (suffix or "") .. ":77:60:::::|h[" .. name .. "]|h|r"
end
local RING, AXE = link(18813, "Ring of Binding"), link(17068, "Deathbringer")
local BEAR, EAGLE = link(9999, "Cloak of the Bear", 1179), link(9999, "Cloak of the Eagle", 852)

for _, client in ipairs({ "anniversary", "forever" }) do
  CLIENT = client
  local forever = client == "forever"
  local A, B = forever and "Ana Lima" or "Ana", forever and "Bo Reis" or "Bo"

  -- ── The client ──────────────────────────────────────────────────────
  local printed, whispers, timers, tickers, frames = {}, {}, {}, {}, {}
  local bags, trade, cursor, near, combat, asked, partner
  local raid
  local function reset()
    bags, trade, cursor, near, combat, asked, partner = {}, {}, nil, {}, false, nil, nil
    raid = { forever and { "Lead", "Melo" } or { "Lead" }, forever and { "Ana", "Lima" } or { "Ana" },
      forever and { "Bo", "Reis" } or { "Bo" } }
  end
  reset()
  DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
  function wipe(t) for k in pairs(t) do t[k] = nil end return t end
  format, strlower, time, date = string.format, string.lower, os.time, os.date
  UIParent = widget("Frame")
  function CreateFrame(kind, _, parent) local w = widget(kind, parent); frames[#frames + 1] = w; return w end
  GameTooltip, UISpecialFrames = widget("GameTooltip"), {}
  STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
  RAID_CLASS_COLORS = { MAGE = { r = 0.4, g = 0.8, b = 1 } }
  function hooksecurefunc() end
  WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, forever and 99 or 5
  function GetBuildInfo() if forever then return "1.60.1", "71619", "", 16001 end return "2.5.6", "60000", "", 20506 end
  C_PlayerInfo = forever and { ShouldDisplaySurname = function() return true end } or nil
  function issecretvalue(v) return v == SECRET end
  function GetInstanceInfo() return "Karazhan", "raid", 9, "", 10, 0, false, 532 end
  function GetRealmName() return "Realm" end
  function GetLocale() return "enUS" end
  function GetServerTime() return NOW end
  function GetTime() return CLOCK end
  function IsInGuild() return true end
  function GetGuildInfo() return "Guild", "Officer", 1 end
  function GetNumGuildMembers() return 0 end
  function IsInRaid() return true end
  function IsInGroup() return true end
  function InCombatLockdown() return combat end
  function GetNumGroupMembers() return #raid end
  function GetLootMethod() return "master", nil, 1 end
  function UnitIsGroupLeader(u) return u == "raid1" or u == "player" end
  function UnitIsGroupAssistant() return false end
  function UnitIsUnit(a, b) return a == b or (a == "raid1" and b == "player") end
  function UnitClass() return "Mage", "MAGE" end
  function UnitName(u)
    if u == "player" then return raid[1][1], raid[1][2] end
    if u == "NPC" then if partner == SECRET then return SECRET end if partner then return partner[1], partner[2] end return nil end
    local m = raid[tonumber(tostring(u):match("^raid(%d+)$"))]
    if m then return m[1], m[2] end
  end
  UnitFullName = UnitName
  function UnitExists(u) return UnitName(u) ~= nil end
  function SendChatMessage(msg, kind, _, to) if kind == "WHISPER" then whispers[#whispers + 1] = { msg, to } end end
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end,
    NewTicker = function(s, fn) local t = { s = s, fn = fn, Cancel = function(self) self.off = true end } tickers[#tickers + 1] = t return t end,
    NewTimer = function() return { Cancel = function() end } end }
  local function runTimers() local list = timers; timers = {}; for _, fn in ipairs(list) do fn() end end
  Enum = { SendAddonMessageResult = {}, TooltipDataLineType = { TradeTimeRemaining = 36 } }
  StaticPopupDialogs, SlashCmdList = {}, {}
  INT_SPELL_DURATION_HOURS, INT_SPELL_DURATION_MIN = "%d |4hour:hours;", "%d min"
  ERR_TRADE_COMPLETE = "Trade complete."
  local registry = {}
  LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
    GetLibrary = function(_, n) return registry[n] end },
    { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
  -- Bags: bags[slot] = { link, bound = , time = "tooltip text" }; one bag of sixteen.
  local function idOf(l) return tonumber(l:match("item:(%d+)")) end
  C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local s = bag == 0 and bags[slot]
      return s and { itemID = idOf(s.link), hyperlink = s.link, isBound = s.bound or false, isLocked = s.locked, stackCount = 1 } or nil
    end,
    GetContainerItemLink = function(bag, slot) return bag == 0 and bags[slot] and bags[slot].link or nil end,
    PickupContainerItem = function(_, slot) cursor = slot end,
    UseContainerItem = function() check(false, "an item is never used from the bags: out of a trade that would equip it") end,
  }
  C_TooltipInfo = { GetBagItem = function(_, slot)
    local s = bags[slot]
    return { lines = s and s.time and { { type = 0, leftText = "x" }, { type = 36, leftText = s.time } } or { { type = 0, leftText = "x" } } }
  end }
  function CursorHasItem() return cursor ~= nil end
  function ClearCursor() cursor = nil end
  -- `slow`: as the real client, an item put in is locked at once and seen in the trade only when the server answers.
  local refuses, slow
  local coming = {}
  local function arrive() for i, it in pairs(coming) do trade[i] = it end coming = {} end
  function ClickTradeButton(i)
    if refuses then return end
    check(not coming[i], "never on top of what another addon is putting in slot " .. tostring(i))
    check(cursor and not bags[cursor].locked, "only an item the game lets go of is picked up")
    if slow then coming[i], bags[cursor].locked, cursor = bags[cursor], true, nil return end
    trade[i], cursor = bags[cursor], nil
    trade[i].locked = true
  end
  function GetTradePlayerItemLink(i) return trade[i] and trade[i].link or nil end
  function InitiateTrade(u) asked = u end
  function CheckInteractDistance(u, d)
    check(not combat, "the distance is never asked in combat")
    return d == 2 and near[u] or false
  end

  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  GuildOSDB = {}
  for _, f in ipairs({ "Core/Core", "Core/Compat", "Core/Data", "Core/Style", "Core/Utils" }) do dofile(ADDON .. "/" .. f .. ".lua") end
  check((GuildOS.Client.has.surnames and true or false) == forever, "the client reads as " .. client)
  GuildOS.Style:Resolve()
  for _, f in ipairs({ "UI/Spacing", "UI/Helpers", "UI/Layout", "UI/Kit", "Modules/CoreManager", "Modules/Points",
      "Modules/LootRule", "Modules/LootMaster", "Modules/LootHandover" }) do dofile(ADDON .. "/" .. f .. ".lua") end
  GuildOS.SafeCall = function(_, fn, ...) return fn(...) end
  function GuildOS:Print(s) printed[#printed + 1] = tostring(s) end
  GuildOS.IsOfficer = function() return true end
  function GuildOS:ApplyFont() end
  local LM = GuildOS.LootMaster
  local function said(what)
    for _, s in ipairs(printed) do if s:find(what, 1, true) then return true end end
    return false
  end
  local function login(db)
    GuildOS.db = db
    printed, tickers, frames = {}, {}, {}
    LM.trade, LM.handoverFrame, LM.handoverWatch, LM.pendingTrades = nil, nil, nil, {}
    LM:StartHandover()
  end
  local function fire(event, ...) LM.handoverEvents.scripts.OnEvent(LM.handoverEvents, event, ...) end
  local function freshDB()
    return { settings = { lootSystem = "rolls", modules = {} }, members = {}, altLinks = {}, cores = {}, lootHistory = {}, points = {},
      lootMaster = { awardHistory = {} } }
  end
  local function start()
    reset(); refuses = nil; whispers = {}; timers = {}
    login(freshDB())
  end
  local function openWith(name) partner = name; trade = {}; fire("TRADE_SHOW") end
  local function finish(ok)
    fire("TRADE_ACCEPT_UPDATE", 1, 0)
    fire("TRADE_CLOSED")
    for slot, s in pairs(bags) do
      for _, inIt in pairs(trade) do if ok and inIt == s then bags[slot] = nil end end
      s.locked = nil
    end
    trade = {}
    if ok then fire("UI_INFO_MESSAGE", 1, "Trade complete.") end
  end
  local function rowOf(i) return LM.handoverFrame.rows[i] end
  local function click(b) check(b.enabled and b.shown, "the button can be clicked"); b.scripts.OnClick(b) end
  local annaN, boN = { raid[2][1], raid[2][2] }, { raid[3][1], raid[3][2] }

  -- ── 1. A trade with the winner gets their items; done when the game says so ──
  start()
  bags = { { link = AXE }, { link = RING, bound = true }, { link = RING, bound = true, time = "for the next 1 hour 52 min" },
    { link = RING, bound = true, time = "for the next 40 min" } }
  GuildOS.db.lootMaster.awardHistory = { { itemId = 18813, player = A, link = RING, timestamp = NOW } }
  LM:QueueForTrade(A, RING, 18813)
  check(#LM.pendingTrades == 1 and LM.handoverFrame.shown, "an award to trade is listed, and its window comes up")
  local rows = LM:HandoverRows()
  check(rows[1].state == "ready" and rows[1].spot.slot == 4 and rows[1].secs == 2400,
    "of three copies, the one whose trade time ends first; never the bound one of the loot master's own")
  check(rowOf(1).who.text:find(A, 1, true) and rowOf(1).who.text:find("40 min left", 1, true), "its line says who and how long")
  openWith(boN)
  check(next(trade) == nil, "somebody else's trade gets nothing")
  finish(false)
  openWith(annaN)
  check(trade[1] == bags[4] and not trade[2], "the winner's trade gets the item")
  check(LM:HandoverRows()[1].state == "in" and rowOf(1).done.shown and not rowOf(1).go.shown, "the line says it is in the trade")
  finish(false)
  check(#LM.pendingTrades == 1 and LM:HandoverRows()[1].state == "ready" and rowOf(1).go.shown, "a cancelled trade leaves it on the list")
  fire("UI_INFO_MESSAGE", 1, "Something else")
  check(#LM.pendingTrades == 1, "another message of the game's changes nothing")
  openWith(annaN)
  finish(true)
  check(#LM.pendingTrades == 0 and not LM.handoverFrame.shown, "gone through: off the list, and the empty window closes")
  check(GuildOS.db.lootMaster.awardHistory[1].received == true, "and the award reads as received")
  check(LM.handoverWatch == nil, "nothing waits: nothing is watched")

  -- ── 2. The suffix tells two items of one id apart ───────────────────
  start()
  bags = { { link = EAGLE }, { link = BEAR } }
  LM:QueueForTrade(A, BEAR, 9999)
  openWith(annaN)
  check(trade[1] == bags[2] and not trade[2], "of the Bear is what was won, not of the Eagle")
  finish(false)
  bags = { { link = EAGLE } }
  openWith(annaN)
  check(next(trade) == nil and LM:HandoverRows()[1].state == "missing", "with only the other suffix, nothing goes in")
  LM:RefreshHandover()
  check(rowOf(1).who.text:find("not in your bags", 1, true) and not rowOf(1).go.enabled, "and the line says why")

  -- ── 3. Several: two winners, more than six, a slot already used ─────
  start()
  for i = 1, 8 do bags[i] = { link = AXE } end
  bags[9] = { link = RING }
  for _ = 1, 4 do LM:QueueForTrade(A, AXE, 17068) end
  LM:QueueForTrade(B, RING, 18813)
  for _ = 1, 4 do LM:QueueForTrade(A, AXE, 17068) end
  rows = LM:HandoverRows()
  check(rows[8].t.player == A and rows[9].t.player == B, "one winner's items stand together")
  openWith(annaN)
  local n = 0
  for i = 1, 7 do if trade[i] then n = n + 1 end end
  check(n == 6 and not trade[7], "six go in, never the slot that is not traded")
  check(said("2 more for " .. A), "and the two left are said")
  finish(true)
  check(#LM.pendingTrades == 3, "six handed over, three still wait")
  openWith(annaN)
  finish(true)
  check(#LM.pendingTrades == 1 and LM.pendingTrades[1].player == B, "the next trade takes the rest")

  -- ── 4. The button: near, far, in a trade; Give with the winner near ──
  start()
  bags = { { link = AXE }, { link = RING } }
  near = { raid2 = true }
  LM:QueueForTrade(A, AXE, 17068)
  LM:QueueForTrade(B, RING, 18813)
  check(rowOf(1).go.label.text == "Trade" and rowOf(2).go.label.text == "Call them", "near: Trade; far: call them")
  click(rowOf(1).go)
  check(asked == "raid2", "Trade opens one with that member of the raid")
  click(rowOf(2).go)
  check(#whispers == 1 and whispers[1][1]:find("Ring of Binding", 1, true) and whispers[1][2] == (forever and "Bo-Reis" or "Bo"),
    "the call is a whisper naming the item")
  check(rowOf(2).go.label.text == "Called" and not rowOf(2).go.enabled, "not twice in a row")
  CLOCK = CLOCK + 30
  LM:RefreshHandover()
  check(rowOf(2).go.enabled, "again after a while")
  asked, combat = nil, true
  LM:RefreshHandover()
  check(rowOf(2).go.label.text == "Trade", "in combat the distance is unknown: Trade")
  LM:TradeAfterGive(A)
  check(asked == nil, "and Give opens no trade by itself")
  combat = false
  LM:TradeAfterGive(B)
  check(asked == nil, "nor with a winner far away")
  LM:TradeAfterGive(A)
  check(asked == "raid2", "Give with the winner near opens the trade")
  -- An item won while the trade is open, put in by its button.
  openWith(annaN)
  bags[3] = { link = BEAR }
  LM:QueueForTrade(A, BEAR, 9999)
  local row
  for i = 1, 3 do if rowOf(i).t.link == BEAR then row = rowOf(i) end end
  check(LM.handoverFrame.hint.text:find("1 of their items not in it yet", 1, true), "one still out: it is said, not \"press Trade\"")
  check(row.go.label.text == "Put in trade", "won meanwhile: its button puts it in")
  click(row.go)
  check(trade[2] == bags[3], "beside the first")
  check(LM.handoverFrame.hint.text:find("all their items are in", 1, true), "all in: the window says to press Trade")
  for i = 1, 3 do if rowOf(i).t.player == B then check(not rowOf(i).go.enabled, "the other winner's item cannot go in it") end end
  finish(true)

  -- ── 5. What the game did not take, the player's cursor, the wrong hands ──
  start()
  bags = { { link = AXE } }
  LM:QueueForTrade(A, AXE, 17068)
  refuses = true
  openWith(annaN)
  runTimers()
  check(said("Put " .. AXE .. " in the trade window") and cursor == nil, "an item that did not go in is said, the cursor let go")
  finish(false)
  refuses, cursor = nil, 9
  openWith(annaN)
  check(cursor == 9 and next(trade) == nil, "something on the player's cursor is never dropped")
  finish(false)
  cursor = nil
  openWith(boN)
  trade[1] = bags[1]
  fire("TRADE_PLAYER_ITEM_CHANGED", 1)
  check(said("Careful: " .. AXE), "an item on its way to somebody else is said")
  finish(true)
  check(#LM.pendingTrades == 1, "and it is not marked as handed to its winner")

  -- ── 6. Who the trade is with ────────────────────────────────────────
  start()
  bags = { { link = AXE } }
  LM:QueueForTrade(A, AXE, 17068)
  openWith(SECRET)
  check(next(trade) == nil and rowOf(1).go.label.text == "Put in trade" and rowOf(1).go.enabled,
    "a name the client keeps secret: nothing by itself, the button does it")
  click(rowOf(1).go)
  check(trade[1] == bags[1], "on the click")
  finish(true)
  check(#LM.pendingTrades == 0, "and it counts as handed over")
  if forever then
    start()
    bags = { { link = AXE } }
    LM:QueueForTrade(A, AXE, 17068)
    openWith({ "Ana" })
    check(trade[1] == bags[1], "a first name alone is the one raider who has it")
    finish(false)
    raid[4] = { "Ana", "Costa" }
    openWith({ "Ana" })
    check(next(trade) == nil, "with two of them, nobody")
    finish(false)
    openWith({ "Ana", "Costa" })
    check(next(trade) == nil, "and the other Ana gets nothing")
    finish(false)
    openWith({ "Ana", "Lima" })
    check(trade[1] == bags[1], "the whole name does")
  end

  -- ── 7. The time running out ─────────────────────────────────────────
  start()
  bags = { { link = AXE, bound = true, time = "for the next 12 min" } }
  LM:QueueForTrade(A, AXE, 17068)
  printed = {}
  LM.handoverWatch.fn()
  check(said("can be traded for 12 more min"), "fifteen minutes from the end it is said")
  printed = {}
  LM.handoverWatch.fn()
  check(#printed == 0, "once")
  bags[1].time = nil
  LM:RefreshHandover()
  check(rowOf(1).who.text:find("trade time over", 1, true), "past it, the line says so")
  check(not rowOf(1).go.enabled, "and no trade is offered for it")

  -- ── 8. Kept over a reload, and off the list by hand ─────────────────
  local db = GuildOS.db
  db.lootMaster.handover["Old-Realm"] = { { player = "X", link = AXE, itemId = 1, timestamp = NOW - 90000 } }
  db.lootMaster.handover["Alt-Realm"] = { { player = "X", link = AXE, itemId = 1, timestamp = NOW } }
  LM.handoverFrame:Hide()
  login(db)
  check(#LM.pendingTrades == 1 and LM.pendingTrades[1].player == A, "after a reload the list is there")
  check(db.lootMaster.handover["Old-Realm"] == nil and #db.lootMaster.handover["Alt-Realm"] == 1, "a day old is gone, another character's stays theirs")
  timers[#timers]()
  check(said("still to hand over") and LM.handoverFrame == nil, "login says it in the chat and opens no window")
  check(LM:ShowHandover() and LM.handoverFrame.shown, "/gos lm or the link shows it")
  local question
  GuildOS.ShowDialog = function(_, which, _, _, data) question = { GuildOS.Dialogs[which], data } end
  click(rowOf(1).off)
  check(#LM.pendingTrades == 1 and question, "taking one off asks first")
  question[1].OnAccept(nil, question[2])
  check(#LM.pendingTrades == 0 and LM:ShowHandover() == false, "then it is off, and there is nothing to show")
  check(#db.lootMaster.handover[GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName())] == 0, "in the saved list too")

  -- The most urgent first: least time, winners whole, what cannot be traded last; an open trade's winner above all.
  start()
  bags = { { link = AXE, bound = true, time = "for the next 1 hour 30 min" }, { link = RING, bound = true, time = "for the next 20 min" },
    { link = BEAR, bound = true, time = "for the next 1 hour 40 min" } }
  LM:QueueForTrade(A, EAGLE, 9999)
  LM:QueueForTrade(A, AXE, 17068)
  LM:QueueForTrade(B, BEAR, 9999)
  LM:QueueForTrade(B, RING, 18813)
  local function order() local o = {} for _, x in ipairs(LM:HandoverRows()) do o[#o + 1] = x.t.link end return o end
  local o = order()
  check(o[1] == RING and o[2] == BEAR and o[3] == AXE and o[4] == EAGLE, "the winner whose time ends first, then the other, the missing last")
  openWith(annaN)
  o = order()
  check(o[1] == AXE and o[2] == EAGLE and o[3] == RING, "with a trade open, its winner on top")
  finish(false)
  openWith({ "Zed" })
  check(LM.handoverFrame.hint.text:find("Trade open with Zed", 1, true), "a trade with somebody else is named, so the off buttons are explained")
  finish(false)

  -- ── 9. Undone or moved while it sits in the trade ───────────────────
  start()
  bags = { { link = AXE } }
  local award = { itemId = 17068, player = A, link = AXE, timestamp = NOW }
  GuildOS.db.lootMaster.awardHistory = { award }
  LM:QueueForTrade(A, AXE, 17068)
  openWith(annaN)
  LM:MoveAward(award, B)
  check(LM.pendingTrades[1].player == B and said("is still in the open trade with " .. A), "moved: it goes to the other, and has to come out")
  LM:UndoLastAward()
  check(#LM.pendingTrades == 0, "undone: nobody waits for it")

  -- ── 10. Cancelled at any point, alone or beside another loot addon ──
  -- The other addon (Gargul and the like) uses the item from the bags: the first free slot, locked at once.
  local function otherAddon(slot)
    local i = 1
    while trade[i] or coming[i] do i = i + 1 end
    coming[i], bags[slot].locked = bags[slot], true
  end
  -- The trade ends with no "Trade complete."; `held`: the game keeps the items locked a while longer.
  local function cancel(held)
    TradeFrame.shown = false
    fire("TRADE_CLOSED")
    trade, coming = {}, {}
    if not held then for _, x in pairs(bags) do x.locked = nil end end
  end
  local function clean(when)
    check(cursor == nil, when .. ": nothing is left on the cursor")
    LM:RefreshHandover()
    for i = 1, #LM.pendingTrades do
      check(rowOf(i).go.enabled and rowOf(i).go.label.text ~= "Put in trade", when .. ": the next trade can be opened, line " .. i)
    end
    local was = #printed
    runTimers()
    check(cursor == nil and next(coming) == nil and next(trade) == nil, when .. ": nothing late touches the bags")
    check(#printed == was, when .. ": and nothing late is said")
  end
  local function begin(who) TradeFrame.shown = true; openWith(who) end
  TradeFrame = widget("Frame")
  local function two()
    start()
    slow, coming, near = true, {}, { raid2 = true }
    bags = { { link = AXE }, { link = RING } }
    LM:QueueForTrade(A, AXE, 17068)
    LM:QueueForTrade(A, RING, 18813)
  end
  for _, with in ipairs({ "alone", "other first", "other after" }) do
    for _, point in ipairs({ "at once", "on the way", "all in", "accepted", "in combat", "events lost" }) do
      local when = with .. ", " .. point
      two()
      if with == "other first" then TradeFrame.shown = true; trade = {}; otherAddon(1) end
      if with == "other first" then partner = annaN; fire("TRADE_SHOW") else begin(annaN) end
      if with == "other after" then
        for i = 1, 2 do if not bags[i].locked then otherAddon(i) end end
      end
      local n = 0
      for _ in pairs(coming) do n = n + 1 end
      check(n == 2, when .. ": each item goes in once")
      if point ~= "at once" then
        if point == "on the way" then fire("TRADE_PLAYER_ITEM_CHANGED", 1) else arrive(); fire("TRADE_PLAYER_ITEM_CHANGED", 1) end
      end
      if point == "accepted" then fire("TRADE_ACCEPT_UPDATE", 1, 0); fire("TRADE_ACCEPT_UPDATE", 1, 1) end
      if point == "in combat" then combat = true end
      if point == "events lost" then
        TradeFrame.shown, trade, coming = false, {}, {}
        for _, x in pairs(bags) do x.locked = nil end
        CLOCK = CLOCK + 5
      else
        cancel()
      end
      combat = false
      check(#LM.pendingTrades == 2, when .. ": both still wait")
      clean(when)
      asked = nil
      click(rowOf(1).go)
      check(asked == "raid2", when .. ": and it opens")
      begin(annaN); arrive(); finish(true)
      check(#LM.pendingTrades == 0, when .. ": the next trade hands both over, with no reload")
    end
  end

  -- Reopened while the game still holds the items of the cancelled one.
  two()
  begin(annaN); cancel(true)
  LM:RefreshHandover()
  check(rowOf(1).who.text:find("held by the game for a moment", 1, true) and not rowOf(1).go.enabled, "held: said so, not \"not in your bags\"")
  timers = {}
  begin(annaN)
  check(next(coming) == nil, "nothing to put in yet")
  for _, x in pairs(bags) do x.locked = nil end
  runTimers(); arrive()
  check(trade[1] and trade[2], "let go of: they go in by themselves")
  finish(true)
  check(#LM.pendingTrades == 0, "and are handed over")

  -- Two equal items for two winners: the other addon puts one in, ours does not add the second.
  start()
  slow, coming = true, {}
  bags = { { link = AXE }, { link = AXE } }
  LM:QueueForTrade(A, AXE, 17068)
  LM:QueueForTrade(B, AXE, 17068)
  TradeFrame.shown = true; trade = {}; otherAddon(1); partner = annaN; fire("TRADE_SHOW")
  check(not bags[2].locked, "the other winner's copy stays in the bags")
  runTimers()
  check(not bags[2].locked, "also a moment after")
  arrive(); otherAddon(2); arrive()
  printed = {}
  fire("TRADE_PLAYER_ITEM_CHANGED", 2)
  check(said("Careful: " .. AXE .. " was won by " .. B), "a second copy put in by the other addon is said")
  cancel()
  clean("two copies")

  -- The module switched off with a trade open, and on again.
  two()
  begin(annaN)
  GuildOS.db.settings.modules.lootMaster = false
  cancel()
  GuildOS.db.settings.modules.lootMaster = nil
  TradeFrame = nil
  clean("switched off meanwhile")
  slow = nil
end

print(string.format("loot-handover: %d checks passed", checks))
