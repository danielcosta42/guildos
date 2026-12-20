-- The recruit scanner's memory (issue #686) and its saved filters and templates (#474), run against the real
-- Core/Core.lua, Core/Compat.lua, Core/Utils.lua, Modules/RecruitEngagement.lua, Modules/RecruitmentSystem.lua,
-- Modules/RecruitContacts.lua and Modules/RecruitScanner.lua, as each game.
--
-- A whisper the scanner sends is kept for good, per guild, and shared with the other officers; a player contacted
-- within the cooldown is offered under Contacted, never in a batch; the do-not-whisper list keeps players out of
-- the scanner. Templates with {NAME} {GUILD}, named filters, several classes, and the invite mode.
--
--   luajit -e 'ADDON="."' tools/recruit-contacts.lua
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

local env
local function load(game, opts)
  opts = opts or {}
  env = { now = 1790000000, sent = {}, published = {}, timers = {}, printed = {}, typed = {}, queued = {},
          officer = true, me = opts.me or "Chehul" }
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) env.printed[#env.printed + 1] = m end }
  local handlers = {}
  function CreateFrame()
    local f, ev = {}, {}
    function f:RegisterEvent(e) ev[e] = true end
    function f:UnregisterEvent(e) ev[e] = nil end
    function f:SetScript(_, fn) self._fn = fn; handlers[#handlers + 1] = { frame = self, events = ev } end
    return f
  end
  env.fire = function(event, ...)
    for _, h in ipairs(handlers) do
      if h.events[event] and h.frame._fn then h.frame._fn(h.frame, event, ...) end
    end
  end
  function hooksecurefunc() end
  if game == "forever" then
    function GetBuildInfo() return "1.60.1", "70170", "", 16001 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
    function UnitFullName() return env.me, "Costa" end
    C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
  elseif game == "retail" then
    function GetBuildInfo() return "12.0.0", "60000", "", 120000 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID, WOW_PROJECT_MAINLINE = 5, 1, 1
    function UnitFullName() return env.me, "Realm" end
    C_PlayerInfo = nil
  else
    function GetBuildInfo() return "2.5.6", "60000", "", 20506 end
    WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 5
    UnitFullName, C_PlayerInfo = nil, nil
  end
  function GetRealmName() return "Realm" end
  function GetNormalizedRealmName() return "Realm" end
  function UnitName() return env.me end
  function GetServerTime() return env.now end
  function GetTime() return env.now - 1789990000 end
  time = function() return env.now end
  function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  function IsInGuild() return true end
  function GetGuildInfo() return "Filhos da Horda", "GM", 0 end
  function GetNumGuildMembers() return 1 end
  function GetGuildRosterInfo(i) if i == 1 then return env.me end end
  function CanGuildInvite() return true end
  LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", DRUID = "Druid", SHAMAN = "Shaman", PRIEST = "Priest" }
  Enum = { SendAddonMessageResult = {} }
  StaticPopupDialogs = {}
  C_Timer = { After = function(d, fn) env.timers[#env.timers + 1] = { d = d, fn = fn } end, NewTicker = function() end }
  function SendChatMessage(msg, chan, _, target) env.sent[#env.sent + 1] = { msg = msg, chan = chan, target = target } end
  function GuildInvite(name)
    if not GuildOS.Client.isAnniversary then error("ADDON_ACTION_FORBIDDEN") end
  end
  local registry = {}
  LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
    GetLibrary = function(_, n) return registry[n] end },
    { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
  GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
  dofile(ADDON .. "/Core/Core.lua")
  dofile(ADDON .. "/Core/Compat.lua")
  dofile(ADDON .. "/Core/Utils.lua")
  dofile(ADDON .. "/Modules/RecruitEngagement.lua")
  dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
  dofile(ADDON .. "/Modules/RecruitContacts.lua")
  dofile(ADDON .. "/Modules/RecruitScanner.lua")
  GuildOS.db = opts.db or { recruitment = { channels = {} },
                            recruitScanner = { template = "Hi [player], join us", batchMax = 10, cooldownSec = 1800 } }
  GuildOS.CommSystem = { MSG_TYPES = {}, SendMessage = function() end }
  GuildOS.IsOfficer = function() return env.officer end
  GuildOS.SyncService = {
    Publish = function(_, dom, act, data) env.published[#env.published + 1] = { dom = dom, act = act, data = data } end,
    On = function() end,
  }
  GuildOS.ActionQueue = {
    Add = function(_, item) env.queued[#env.queued + 1] = item end,
    Remove = function() end,
    OfferTyped = function(_, name, note) env.typed[#env.typed + 1] = { name = name, note = note }; return true end,
  }
  GuildOS.RecruitContacts:Initialize()
  local R = GuildOS.RecruitScanner
  R:Initialize()
  return GuildOS, R, GuildOS.RecruitContacts
end

local function runTimers()
  local t = env.timers
  env.timers = {}
  for _, x in ipairs(t) do x.fn() end
end

local function cands(list)
  local out = {}
  for i, n in ipairs(list) do out[i] = { name = n, full = n, level = 60, class = (i % 2 == 0) and "DRUID" or "MAGE" } end
  return out
end

-- ── Templates (#474) ────────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  local cfg = GuildOS.db.recruitScanner
  check(#cfg.templates == 1 and cfg.templates[1].name == "Default" and cfg.templates[1].text == "Hi [player], join us",
    "the template before #474 becomes the first, Default")
  check(R:_ExpandTemplate("Hi {NAME}, {guild} wants a {Class} ({LEVEL}) {nope}",
    { name = "Bob", class = "MAGE", level = 60 }) == "Hi Bob, Filhos da Horda wants a Mage (60) {nope}",
    "{NAME} {GUILD} {CLASS} {LEVEL} in any case; an unknown token stays")
  check(R:_ExpandTemplate("[player] [class] [level]", { name = "Bob", class = "MAGE", level = 60 }) == "Bob MAGE 60",
    "the older tokens still work")
  check(R:_ExpandTemplate("%1 {NAME}", { name = "A%2" }) == "%1 A%2", "a % in a name or the text is no pattern")
  local id = R:AddTemplate("  Druids |cffff0000please|r ", "Hey {NAME}, we need druids")
  check(id and R:CurrentTemplate().id == id and R:CurrentTemplate().name:find("Druids", 1, true) == 1, "a new template, named and cleaned, in use")
  check(not R:CurrentTemplate().name:find("|", 1, true), "no escape sequence in a name")
  check(R:AddTemplate("   ") == nil, "a template needs a name")
  R:SetTemplateText(string.rep("x", 300))
  check(#R:CurrentTemplate().text == 255 and cfg.template == R:CurrentTemplate().text, "cut to 255; the older field follows")
  check(R:DeleteTemplate(id) and #cfg.templates == 1 and cfg.templateId == cfg.templates[1].id, "deleted: the first is in use")
  check(not R:DeleteTemplate(cfg.templates[1].id), "the last template stays")
  -- A broken saved variable is cleaned.
  cfg.templates = { "x", { id = 4, name = 5, text = "ok" }, { id = 4, name = "dup", text = "dup" } }
  cfg.templateId = 99
  R:_MigrateTemplates(cfg)
  check(#cfg.templates == 1 and cfg.templates[1].text == "ok" and cfg.templateId == 4, "broken templates dropped, one in use")
end

-- ── Saved filters (#474) ────────────────────────────────────────────────
do
  local _, R = load("anniversary")
  local cfg = GuildOS.db.recruitScanner
  cfg.minLevel, cfg.maxLevel, cfg.classes, cfg.mode = 50, 60, { DRUID = true, SHAMAN = true }, "both"
  local tid = R:AddTemplate("Healers", "Hi {NAME}")
  check(R:SaveFilter("Druid and Shaman") and cfg.filterName == "Druid and Shaman", "a filter saved and picked")
  cfg.minLevel, cfg.maxLevel, cfg.classes, cfg.mode = 1, 10, {}, "whisper"
  R:UseTemplate(cfg.templates[1].id)
  cfg.filters["Druid and Shaman"].classes.DRUID = true
  check(R:ApplyFilter("Druid and Shaman"), "picked again")
  check(cfg.minLevel == 50 and cfg.maxLevel == 60 and cfg.classes.DRUID and cfg.classes.SHAMAN and cfg.mode == "both"
    and cfg.templateId == tid, "its levels, classes, mode and template come back")
  cfg.classes.MAGE = true
  check(cfg.filters["Druid and Shaman"].classes.MAGE == nil, "the filter keeps its own copy of the classes")
  check(R:SaveFilter("Druid and Shaman") and cfg.filters["Druid and Shaman"].classes.MAGE, "the same name overwrites")
  check(not R:SaveFilter(""), "a filter needs a name")
  check(#R:FilterNames() == 1, "one filter")
  R:DeleteTemplate(tid)
  check(cfg.filters["Druid and Shaman"].templateId == cfg.templates[1].id, "a filter's deleted template falls back to the first")
  check(R:DeleteFilter("Druid and Shaman") and cfg.filterName == nil and #R:FilterNames() == 0, "deleted")
  check(not R:ApplyFilter("nope") and cfg.filterName == nil, "an unknown filter is none")
  -- Several classes: the /who asks for none; the results are filtered here.
  cfg.classes = { DRUID = true, SHAMAN = true }
  check(R:_CandidateOK({ name = "A", level = 55, class = "DRUID" }, cfg) and
    not R:_CandidateOK({ name = "B", level = 55, class = "MAGE" }, cfg), "several classes filter the results")
  local sw = R:_NewSweep()
  check(sw.queue[1].class == nil, "several classes: the /who asks for any")
  cfg.classes = { DRUID = true }
  sw = R:_NewSweep()
  check(sw.queue[1].class == "DRUID", "one class: the /who asks for it")
end

-- ── Remembered for good, the cooldown, the split (#686) ─────────────────
do
  local _, R, RC = load("anniversary")
  local cfg = GuildOS.db.recruitScanner
  check(cfg.cooldownDays == 30, "30 days by default")
  R._results = cands({ "Ana", "Bob", "Cid" })
  R:WhisperSelected({ "Ana", "Bob" })
  runTimers()
  check(#env.sent == 2 and env.sent[1].msg == "Hi Ana, join us", "two whispers from the template")
  check(#env.published == 1 and env.published[1].dom == "rcontact" and #env.published[1].data.items == 2,
    "both contacts shared with the officers in one envelope")
  check(GuildOS.db.recruitContacts.sent.ana.by == "Chehul" and GuildOS.db.recruitContacts.sent.ana.at == env.now,
    "kept in the saved variables: when and who")
  -- A /reload: the session's memory is gone, the saved one is not.
  local db = GuildOS.db
  env.now = env.now + 3600
  _, R, RC = load("anniversary", { db = db })
  R._results = cands({ "Ana", "Bob", "Cid" })
  local fresh, contacted = R:Split()
  check(#fresh == 1 and fresh[1].name == "Cid" and #contacted == 2, "after a reload: Cid new, Ana and Bob contacted")
  R:WhisperSelected({ "Ana", "Bob", "Cid" })
  runTimers()
  check(#env.sent == 1 and env.sent[1].target == "Cid", "only Cid is whispered again")
  -- Past the cooldown, new again.
  env.now = env.now + 31 * 86400
  fresh = R:Split()
  check(#fresh == 3, "31 days later all three are new")
  db.recruitScanner.cooldownDays = 0
  fresh, contacted = R:Split()
  check(#fresh == 0 and #contacted == 3, "never again: contacted for good")
  db.recruitScanner.cooldownDays = 90
  check(RC:Recent("Ana", 90) and not RC:Recent("Ana", 7), "Recent counts in days")
  check(RC.Ago(env.now - 3 * 86400, env.now) == "3d ago" and RC.Ago(env.now - 30, env.now) == "just now", "how long ago")
  -- Not an officer: nothing kept, nothing sent.
  env.officer = false
  check(RC:Record({ "Zed" }) == 0 and not RC:SetBlocked("Zed", true), "a member records nothing")
  env.officer = true
end

-- ── Do not whisper (#686) ───────────────────────────────────────────────
do
  local _, R, RC = load("anniversary")
  R._results = cands({ "Ana", "Bob" })
  check(RC:SetBlocked("Ana", true) and RC:IsBlocked("ana") and RC:BlockedCount() == 1, "Ana on the list")
  check(not RC:SetBlocked("Ana", true), "twice changes nothing")
  local fresh, contacted = R:Split()
  check(#fresh == 1 and fresh[1].name == "Bob" and #contacted == 0, "Ana is in neither list")
  R:WhisperSelected({ "Ana", "Bob" })
  runTimers()
  check(#env.sent == 1 and env.sent[1].target == "Bob", "Ana never in a batch")
  check(not GuildOS.BanList or not GuildOS.BanList:IsBanned("Ana"), "no ban")
  local items = env.published[1].data.items
  check(items[1].s == "block" and items[1].v == true and items[1].k == "ana" and items[1].n == "Ana", "shared: key, name, on")
  check(RC:Blocked()[1].name == "Ana", "the list shows the name")
  env.now = env.now + 5
  check(RC:SetBlocked("Ana", false) and not RC:IsBlocked("Ana") and RC:BlockedCount() == 0, "taken off")
  check(GuildOS.db.recruitContacts.block.ana.v == false, "a tombstone stays")
  fresh = R:Split()
  check(#fresh == 1 and fresh[1].name == "Ana", "off the list Ana is new again; Bob, whispered, is not")
end

-- ── Sync among officers (#686) ──────────────────────────────────────────
do
  local _, _, RC = load("anniversary")
  local s = GuildOS.db.recruitContacts
  local t = env.now
  check(RC:Apply({ { s = "sent", k = "zed", t = t - 10, b = "Bea", n = "Zed" } }, "Bea") == 1, "another officer's contact kept")
  check(RC:Last("Zed") == t - 10 and select(2, RC:Last("Zed")) == "Bea", "with when and who")
  check(RC:Apply({ { s = "sent", k = "zed", t = t - 20, b = "Old" } }, "Old") == 0, "an older copy loses")
  check(RC:Apply({ { s = "sent", k = "zed", t = t - 5, b = "Dan" } }, "Dan") == 1 and select(2, RC:Last("Zed")) == "Dan",
    "a later one wins")
  check(RC:Apply({ { s = "block", k = "zed", t = t - 4, v = true, b = "Dan", n = "Zed" } }, "Dan") == 1 and RC:IsBlocked("Zed"),
    "a block from another officer")
  check(RC:Apply({ { s = "block", k = "zed", t = t - 3, v = false } }, "Dan") == 1 and not RC:IsBlocked("Zed"),
    "and its removal")
  check(RC:Apply({ { s = "block", k = "zed", t = t - 4, v = true } }, "Dan") == 0, "an old block does not come back")
  -- Refused field by field.
  local bad = {
    { s = "nope", k = "a", t = t }, { s = "sent", k = "", t = t }, { s = "sent", k = "A", t = t },
    { s = "sent", k = "a|cff", t = t }, { s = "sent", k = string.rep("a", 81), t = t },
    { s = "sent", k = "a", t = t + 3600 }, { s = "sent", k = "a", t = 0 }, { s = "sent", k = "a", t = 0 / 0 },
    { s = "block", k = "a", t = t, v = "yes" }, "x",
  }
  check(RC:Apply(bad, "Dan") == 0, "bad entries refused")
  check(RC:Apply({ { s = "sent", k = "old", t = t - 500 * 86400 } }, "Dan") == 0, "a contact older than KEEP is not taken")
  local before = s.sent.zed
  env.officer = false
  check(RC:Apply({ { s = "sent", k = "zed", t = t, b = "Dan" } }, "Dan") == 0 and s.sent.zed == before,
    "a member's client keeps nothing")
  env.officer = true
  RC:OnSync({ act = "set", data = { items = { { s = "sent", k = "yan", t = t, b = "Dan", n = "Yan" } } } }, "Dan")
  check(RC:Last("Yan") == t, "OnSync applies a set")
  -- Pruned: the tombstone goes after 90 days, its time stays.
  env.now = t + 91 * 86400
  RC:Prune()
  check(s.block.zed == nil and s.rev.block.zed == t - 3, "the tombstone pruned, its time in rev")
  check(RC:Apply({ { s = "block", k = "zed", t = t - 4, v = true } }, "Dan") == 0, "and still refuses an old copy")
  env.now = t + 401 * 86400
  RC:Prune()
  check(s.sent.zed == nil and s.sent.yan == nil, "contacts older than 400 days forgotten")
end

-- ── Backfill (#686) ─────────────────────────────────────────────────────
do
  local _, _, RC = load("anniversary")
  local s = GuildOS.db.recruitContacts
  for i = 1, 170 do s.sent["p" .. i] = { at = env.now - i * 60, by = "Chehul", n = "P" .. i } end
  s.sent.ancient = { at = env.now - 100 * 86400, by = "Chehul", n = "Ancient" }
  s.block.troll = { v = true, at = env.now - 5, by = "Chehul", n = "Troll" }
  RC:Backfill(true)
  check(#env.published == 1 and #env.published[1].data.items == RC.BATCH, "the first batch at once")
  check(env.published[1].data.items[1].s == "block", "blocks first")
  while #env.timers > 0 do runTimers() end
  local n, ancient = 0, false
  for _, p in ipairs(env.published) do
    for _, it in ipairs(p.data.items) do n = n + 1; if it.k == "ancient" then ancient = true end end
  end
  check(n == 171 and #env.published == 3 and not ancient, "every block and the recent contacts, in batches; none past 90 days")
  local sends = #env.published
  RC:Backfill()
  check(#env.published == sends, "no second backfill within the gap")
  RC:Backfill(true)
  check(#env.published == sends + 1, "a /gos sync forces one")
end

-- ── Replies after a reload (#686) ───────────────────────────────────────
do
  local _, R = load("anniversary")
  local db = GuildOS.db
  R._results = cands({ "Ana" })
  R:WhisperSelected({ "Ana" })
  runTimers()
  _, R = load("anniversary", { db = db })
  env.fire("CHAT_MSG_WHISPER", "sure, invite me", "Ana-Realm")
  check(#db.recruitScanner.inbox == 1 and db.recruitScanner.inbox[1].name == "Ana", "a reply after a reload still lands")
  GuildOS.RecruitContacts:Apply({ { s = "sent", k = "bob", t = env.now, b = "Other" } }, "Other")
  env.fire("CHAT_MSG_WHISPER", "hi", "Bob")
  check(#db.recruitScanner.inbox == 1, "another officer's contact whispering me is no reply of mine")
  env.now = env.now + 15 * 86400
  env.fire("CHAT_MSG_WHISPER", "late", "Ana")
  check(#db.recruitScanner.inbox == 1, "past two weeks it is no reply")
end

-- ── The invite mode (#474) ──────────────────────────────────────────────
do
  local _, R = load("forever")
  local cfg = GuildOS.db.recruitScanner
  cfg.mode = "invite"
  R._results = cands({ "Ana", "Bob" })
  R:WhisperSelected({ "Ana", "Bob" })
  check(#env.sent == 0, "invite only: no whisper")
  check(#env.typed == 2 and env.typed[1].name == "Ana" and env.typed[1].note == "Found by the recruit scanner.",
    "Forever: the /ginvite lines to copy, with a note")
  check(GuildOS.RecruitContacts:Last("Ana") ~= nil, "an invite counts as a contact")
  local fresh = R:Split()
  check(#fresh == 0, "both now under Contacted")

  _, R = load("forever")
  cfg = GuildOS.db.recruitScanner
  cfg.mode = "both"
  R._results = cands({ "Cid", "Dan" })
  R:WhisperSelected({ "Cid", "Dan" })
  check(#env.typed == 2, "whisper + invite: both invites offered")
  check(#env.sent == 1 and env.sent[1].target == "Cid", "Forever: the first whisper in this click")
  check(GuildOS.RecruitContacts:Last("Cid") and not GuildOS.RecruitContacts:Last("Dan"), "only the whisper sent is kept")
  R:WhisperNext()
  check(#env.sent == 2 and GuildOS.RecruitContacts:Last("Dan"), "the next click sends and keeps Dan")

  _, R = load("anniversary")
  cfg = GuildOS.db.recruitScanner
  cfg.mode = "invite"
  R._results = cands({ "Eve" })
  R:WhisperSelected({ "Eve" })
  check(#env.queued == 1 and env.queued[1].kind == "guildInvite", "Anniversary: the invite through the action queue")
end

-- ── Retail keys (#184) ──────────────────────────────────────────────────
do
  local _, R, RC = load("retail")
  R._results = { { name = "Ana", full = "Ana-Other", level = 80, class = "MAGE" },
                 { name = "Ana", full = "Ana-Realm", level = 80, class = "MAGE" } }
  R:WhisperSelected({ "Ana-Other" })
  runTimers()
  local fresh, contacted = R:Split()
  check(#fresh == 1 and fresh[1].full == "Ana-Realm" and #contacted == 1, "two namesakes on retail are two players")
  check(RC.Key("Ana-Other") == "ana-other", "the key keeps the realm, lower case")
end

print(string.format("recruit-contacts: %d checks passed", checks))
