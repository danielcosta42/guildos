-- GuildOS Lite boots (issue #480): the Lite TOC, every file it lists, run under tools/alloc-budget.lua's stubbed
-- WoW: Forever client (a guild of 180, 35 online, the player an officer), then the login and three idle minutes.
-- This holds:
--   * every file loads and every handler of the login and the idle minutes runs without an error (the absent modules
--     of the full addon are absent, not broken);
--   * Lite loads none of the full addon's UI: no GuildOS.Style, Kit, Salao or window, and no frame is dressed with a
--     texture or font under Media\ but the one logo (LITE_ART), nor with a custom backdrop or a flat painted
--     texture (WHITE8x8): only the game's own textures;
--   * a Lite officer whose companion inbox names a family (LITE_BOOT_FAMILY=1, run from here) joins the family's
--     channel at login, and its chat round-trips;
--   * the family's chat round-trips: the player's /g goes out on the family's channel, and a line from another guild
--     of the family comes back as /g (and the same is printed for the full addon);
--   * the guild's database resolves into GuildOSLiteDB, which GuildOSDB points at;
--   * with both enabled (LITE_BOOT_BOTH=1, run from here), Lite yields: the full addon's GuildOS, inbox and login
--     are untouched, one line asks the player to disable one of the two, and at logout the full addon's database is
--     copied into GuildOSLiteDB, the in-game extras' keys left out;
--   * the heap after a full collection and the login's longest dispatch stay under budget (HEAP_BUDGET_KB,
--     FRAME_MS), and are printed beside the full addon's (the same run with LITE_BOOT_FULL=1).
--
--   luajit -e 'ADDON="."' tools/lite-boot.lua
--   LITE_BOOT_FULL=1 ...    the same login of the full addon, for the comparison (no Lite checks)
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local FULL = os.getenv("LITE_BOOT_FULL") == "1"
local BOTH = os.getenv("LITE_BOOT_BOTH") == "1"
local FAMILY = os.getenv("LITE_BOOT_FAMILY") == "1"
-- A family of two guilds (site spec 127), ours the main, as the companion's GOSGILD1 carries it.
local FAMILY_BLOCK = { v = 1, main = "Big Guild", key = string.rep("a1B2", 8), version = 1,
  guilds = { { name = "Big Guild", main = true, self = true }, { name = "Branch Guild" } } }
local HEAP_BUDGET_KB = 14 * 1024     -- the plan's ceiling, after a full collection, the UI closed
local FRAME_MS = 200                 -- tools/boot-perf.lua's: no single dispatch of the login over it
local LITE_ART = { ["Interface\\AddOns\\GuildOSLite\\Media\\lite-logo"] = true,
  ["Interface\\AddOns\\GuildOSLite\\Media\\lite-minimap"] = true }

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local art = {}                        -- every path a frame was dressed with
local function spied(path)
  if type(path) == "string" then art[#art + 1] = path end
end
ALLOC_SPY = function(M)
  for _, name in ipairs({ "SetTexture", "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture",
                          "SetDisabledTexture", "SetCheckedTexture", "SetStatusBarTexture", "SetMask" }) do
    M[name] = function(_, path) spied(path) end
  end
  M.SetFont = function(_, path) spied(path) end
  M.SetBackdrop = function(_, b)
    if type(b) ~= "table" then return end
    spied(b.bgFile); spied(b.edgeFile)
    -- the game's own dialog box (Compat.StockWindow's last resort) is stock; any other backdrop is ours
    local stock = tostring(b.bgFile):find("^Interface\\DialogFrame\\") and tostring(b.edgeFile):find("^Interface\\DialogFrame\\")
    if not stock then art[#art + 1] = "backdrop" end
  end
end

-- The templates the client makes: what each gives a frame (the pieces Compat reads). LITE_MISSING names one this
-- client lacks: CreateFrame then makes a bare frame, as the game does.
LITE_MISSING = {}
ALLOC_TEMPLATE = function(f, template, child)
  if LITE_MISSING[template] then return end
  if template == "BasicFrameTemplateWithInset" then
    f.CloseButton, f.Inset, f.TitleBg, f.TitleText = child(f), child(f), child(f), child(f)
  elseif template == "UIPanelDialogTemplate" then
    f.Title, f.CloseButton = child(f), child(f)
  elseif template == "UICheckButtonTemplate" or template == "InterfaceOptionsCheckButtonTemplate" then
    f.Text = child(f)
  end
end

if not FULL and not BOTH then ALLOC_TOC, ALLOC_ADDON = "GuildOSLite.toc", "GuildOSLite" end

-- A Lite officer whose companion left a GOSGILD1 naming the family (LITE_BOOT_FAMILY=1, run from here): the game's
-- channels as the client keeps them (joined only once asked), and the saved guild database with publishing on.
local joinedChannels = {}
local familyJoinHeld   -- whether the channel gate held joins when the family's channel was joined
if FAMILY then
  ALLOC_BEFORE_LOGIN = function()
    local function join(name)
      if type(name) == "string" then
        joinedChannels[name:lower()] = true
        -- The family's channel joins through the channel gate (#494, GuildOS:JoinChannelLate): never while it holds.
        if name:find("^GOSF") then familyJoinHeld = GuildOS.ChannelJoinsHeld and GuildOS:ChannelJoinsHeld() end
      end
      return 5, name
    end
    JoinTemporaryChannel, JoinChannelByName = join, join
    GetChannelName = function(name)
      if type(name) == "number" then return name, "Channel" .. name end
      if type(name) == "string" and joinedChannels[name:lower()] then return 5, name end
      return 0, nil
    end
    GuildOSLiteDB = { _dbVersion = 2, ["Big Guild-Forever"] = { version = 1, settings = { companion = true } } }
    local LibDeflate = LibStub("GuildOS-LibDeflate")
    local json = GuildOS.Companion.EncodeJson({ fmt = "GOSGILD1", v = 1, guild = "Big Guild", at = GetServerTime() - 60,
      family = FAMILY_BLOCK })
    GuildOSInbox = { "GOSGILD1:" .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(json)) }
    GuildOSInboxAck = { at = GetServerTime() - 60, members = 10 }
  end
end

-- Both enabled: the full addon loads (OptionalDeps), then Lite's files run with the full GuildOS in place.
local said, fullTable, fullInbox = {}, nil, nil
if BOTH then
  ALLOC_AFTER_LOAD = function(loadToc, tocFiles)
    fullTable, fullInbox = GuildOS, GuildOSInbox
    local print0 = GuildOS.Print
    GuildOS.Print = function(self, msg, ...) said[#said + 1] = tostring(msg); return print0(self, msg, ...) end
    GuildOSInbox = fullInbox   -- what the companion left the full addon
    loadToc(tocFiles("GuildOSLite.toc"), "GuildOSLite")
  end
end
ALLOC_MEASURE_LOGIN = true
ALLOC_TIME = {}
local baseKB, loadStart, loadMs
ALLOC_BEFORE_LOAD = function()
  collectgarbage("collect"); collectgarbage("collect")
  baseKB = collectgarbage("count")
  loadStart = os.clock()
end
if not BOTH then ALLOC_AFTER_LOAD = function() loadMs = (os.clock() - loadStart) * 1000 end end

-- The family's chat (site spec 127, Modules/Family.lua): the player's /g goes out on the family's hidden channel, and
-- a line from another guild of the family comes back as /g in the chat frames. Answers (sent, shown, why not).
local function familyRoundTrip(h, joinedAtLogin)
  local F, Link, Compat = GuildOS.Family, GuildOS.AllianceLink, GuildOS.Compat
  if not (F and Link) then return false, false, "Family or AllianceLink absent" end
  if not joinedAtLogin then
    local fam = F.Read(FAMILY_BLOCK, "Big Guild")
    if not fam then return false, false, "the block does not read" end
    GuildOS.db.familySite = fam
    if not F:EnsureJoined() then return false, false, "the channel is not joined" end
  end
  if not F:ChannelIndex() then return false, false, "the channel is not joined" end
  local name, index = F:ChannelName(), F:ChannelIndex()
  local sent, send0 = {}, Compat.SendChannelMessage
  Compat.SendChannelMessage = function(text, i) sent[#sent + 1] = { text, i }; return true end
  Link:OnPlayerChat("GUILD", "hello family")   -- what Compat.HookChatSend calls on the player's /g
  Compat.SendChannelMessage = send0
  local out = false
  for _, m in ipairs(sent) do
    local kind, code, text = Link.Decode(m[1])
    if m[2] == index and kind == "G" and code == Link.Code("Big Guild") and text == "hello family" then out = true end
  end
  local shown, replay0, shows0 = {}, Compat.ReplayChatEvent, Compat.ChatFrameShows
  Compat.ChatFrameShows = function(f) return f == ChatFrame1 end
  Compat.ReplayChatEvent = function(_, event, text) shown[#shown + 1] = { event, text }; return true end
  local line = Link.Split("G", Link.Code("Branch Guild"), "hello from the branch", "Branch Guild")[1]
  h.FIRE("CHAT_MSG_CHANNEL", line, "Bob-Forever", "Common", "5. " .. name, "", "", 0, index, name, 0, 777,
    "Player-1-00009999")
  for _ = 1, Link.CLASS_HOLD + 1 do h.simSecond(h.SC.idle) end   -- a first line waits for its speaker's class (#770)
  Compat.ReplayChatEvent, Compat.ChatFrameShows = replay0, shows0
  local back = false
  for _, e in ipairs(shown) do
    if e[1] == "CHAT_MSG_GUILD" and tostring(e[2]):find("hello from the branch", 1, true)
      -- the guild by its name, or by its short code (Lite's chat tag, Lite/GuildWindow.lua, shows "BG" by default)
      and (tostring(e[2]):find("Branch Guild", 1, true) or tostring(e[2]):find("[BG]", 1, true)) then back = true end
  end
  return out, back, string.format("%d sent, %d shown", #sent, #shown)
end

local settledErrs = {}
ALLOC_SETTLED = function(errs) for i, e in ipairs(errs) do settledErrs[i] = e end end

ALLOC_HARNESS = function(h)
  local login = 0
  for _, row in pairs(ALLOC_TIME) do if row.max > login then login = row.max end end
  for _ = 1, 180 do h.simSecond(h.SC.idle) end
  local heap = h.fullKB() - baseKB
  local errs = {}
  for _, e in ipairs(settledErrs) do errs[#errs + 1] = "login: " .. e end
  for _, e in ipairs(h.errors()) do errs[#errs + 1] = e end
  -- What GuildOS:RunStartup and GuildOS:RecordError caught: a module that failed to start says so only there.
  local st = GuildOS.State
  for name, why in pairs(st and st.startup and st.startup.failed or {}) do errs[#errs + 1] = "startup " .. tostring(name) .. ": " .. tostring(why) end
  for _, e in ipairs(st and st.errors or {}) do
    errs[#errs + 1] = "recorded: " .. (type(e) == "table" and tostring(e.msg or e.message or e.text or e[1]) or tostring(e))
  end
  local slow = 0
  for _, row in pairs(ALLOC_TIME) do if row.max > slow then slow = row.max end end
  local idle = h.scenario(h.SC.idle, 1)
  if BOTH then
    check(#errs == 0, #errs .. " handler errors with both enabled: " .. tostring(errs[1]))
    check(GuildOS == fullTable and not GuildOS.IS_LITE and GuildOS.ADDON_NAME == "GuildOS", "the full addon keeps _G.GuildOS")
    check(GuildOS.__yield == true and GuildOSInbox == fullInbox, "Lite yields and the full addon's inbox is put back")
    check(GuildOS.db ~= nil and GuildOSDB[GuildOS.guildKey] == GuildOS.db, "the full addon's database is its own")
    local told = 0
    for _, m in ipairs(said) do if m:find("GuildOS Lite is resting", 1, true) then told = told + 1 end end
    check(told == 1, "one line says both are enabled (" .. told .. ")")
    GuildOS.db.guildBank = { tabs = { 1, 2 } }    -- an extra's key, to be left out
    GuildOSDB.__companionByGuild = { x = 1 }      -- the full addon's export, never Lite's
    local loop = { name = "loop" }
    loop.self = loop                              -- a cycle: left out, not followed forever
    GuildOS.db.loopTest = loop
    h.FIRE("PLAYER_LOGOUT")
    local lite = GuildOSLiteDB
    check(type(lite) == "table" and lite.__migrated and lite.__migrated.guilds >= 1, "the database is copied at logout")
    local g = lite[GuildOS.guildKey]
    check(g and g ~= GuildOS.db and g.guildBank == nil and type(g.members) == "table" and next(g.members) ~= nil
      and type(g.raidTracker) == "table", "the guild's database copied, the extras' keys left out")
    check(lite.__companionByGuild == nil and g.loopTest and g.loopTest.name == "loop" and g.loopTest.self == nil,
      "the full addon's export is not copied, and a cycle is cut")
    lite.marker = 1
    h.FIRE("PLAYER_LOGOUT")
    check(GuildOSLiteDB == lite and lite.marker == 1, "a copy under a day old is kept: no second copy at the next logout")
    lite.__migrated.at = lite.__migrated.at - 2 * 86400
    h.FIRE("PLAYER_LOGOUT")
    check(GuildOSLiteDB ~= lite and GuildOSLiteDB.marker == nil, "a day later the copy is made again, a new table")
    lite = GuildOSLiteDB
    lite.__liteRan = true
    lite.marker = 2
    lite.__migrated.at = 0
    h.FIRE("PLAYER_LOGOUT")
    check(GuildOSLiteDB == lite and lite.marker == 2, "once Lite has run alone, its database is never overwritten")
    print(string.format("both: Lite yields, %d checks passed", checks))
    os.exit(0)
  end
  local line = string.format("%s: files load %.0f ms, heap %.0f KB after a full collection, longest login dispatch %.0f ms, "
    .. "longest of the first three minutes %.0f ms, idle garbage %.0f KB a minute, %d handler errors",
    FULL and "full" or "lite", loadMs or -1, heap, login * 1000, slow * 1000, idle, #errs)
  if FAMILY then
    local F = GuildOS.Family
    check(#errs == 0, "no handler errors at a family login: " .. tostring(errs[1]))
    check(F:Get() ~= nil and GuildOS.db.familySite ~= nil, "the family is read from the companion's GOSGILD1 at login")
    local name = F:ChannelName()
    check(name and joinedChannels[name:lower()] and F:ChannelIndex(), "the family's channel is joined at login: " .. tostring(name))
    check(GuildOS.JoinChannelLate ~= nil and familyJoinHeld == false,
      "the family's channel was joined through the open channel gate (#494), after the game's channels")
    local out, back, why = familyRoundTrip(h, true)
    check(out, "family chat: the player's /g goes out on the family's channel (" .. why .. ")")
    check(back, "family chat: another family guild's line is shown as /g (" .. why .. ")")
    print(string.format("family: Lite joins %s at login, sends and shows its lines, %d checks passed", name, checks))
    os.exit(0)
  end
  if FULL then
    local out, back, why = familyRoundTrip(h)
    print(line .. string.format("; family chat: out %s, back %s (%s)", tostring(out), tostring(back), why))
    os.exit(0)
  end

  for i = 1, math.min(#errs, 15) do io.stderr:write("  " .. errs[i] .. "\n") end
  check(#errs == 0, #errs .. " handler errors under the stub")
  check(GuildOS.IS_LITE == true and GuildOS.ADDON_NAME == "GuildOSLite", "Lite's identity")
  check(GuildOS.db ~= nil and rawget(_G, "GuildOSLiteDB") ~= nil and GuildOSDB == GuildOSLiteDB
    and GuildOSLiteDB[GuildOS.guildKey] == GuildOS.db, "the guild's database lives in GuildOSLiteDB")
  for _, k in ipairs({ "Style", "Kit", "Salao", "RosterFrame", "Tour" }) do
    check(rawget(GuildOS, k) == nil, "no skin or window in Lite: GuildOS." .. k .. " is absent")
  end
  for _, p in ipairs(art) do
    check(p ~= "backdrop", "no custom backdrop in Lite")
    check(not p:find("[\\/]Media[\\/]") or LITE_ART[p], "no GuildOS art in Lite: " .. p)
  end
  check(heap < HEAP_BUDGET_KB, string.format("heap %.0f KB, budget %d", heap, HEAP_BUDGET_KB))

  -- The family's chat works in Lite (decision D1): out on the family channel, back as /g.
  local famOut, famBack, famWhy = familyRoundTrip(h)
  check(famOut, "family chat: the player's /g goes out on the family's channel (" .. famWhy .. ")")
  check(famBack, "family chat: another family guild's line is shown as /g (" .. famWhy .. ")")

  -- Every /gos verb runs: none raises, whatever screen of the full addon it would open.
  local verbs, seen = {}, {}
  local src = io.open(ADDON .. "/Core/Commands.lua"):read("*a")
  local function add(v) if not seen[v] then seen[v] = true; verbs[#verbs + 1] = v end end
  for v in src:gmatch('msg == "([^"]+)"') do add(v) end
  for v in src:gmatch('msg:match%("%^([%a ]+)%%s') do add(v .. " Member2") end
  local SKIP = { reset = true, ["debug mem rate"] = true }
  local ran = 0
  for _, v in ipairs(verbs) do
    if not SKIP[v] then
      SlashCmdList.GUILDOS(v)
      ran = ran + 1
      for _ = 1, 3 do h.stepFrame() end
    end
  end
  SlashCmdList.GUILDOS("")   -- a bare /gos: Lite's page of the game's Options
  for _ = 1, 120 do h.stepFrame() end
  local cmdErrs = {}
  for _, e in ipairs(GuildOS.State.errors or {}) do cmdErrs[#cmdErrs + 1] = e.msg end
  for _, e in ipairs(h.errors()) do cmdErrs[#cmdErrs + 1] = e end
  for i = 1, math.min(#cmdErrs, 15) do io.stderr:write("  " .. cmdErrs[i] .. "\n") end
  check(ran > 80 and #cmdErrs == 0, string.format("%d /gos verbs run, %d errors", ran, #cmdErrs))

  -- The popups gameplay needs, each shown: made of the game's pieces only (checked below with the rest).
  local link = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
  local LM, I = GuildOS.LootMaster, GuildOS.CompanionImport
  local shown = {}
  local function show(what, fn)
    local ok, e = pcall(fn)
    check(ok, what .. " shows: " .. tostring(e))
    shown[#shown + 1] = what
  end
  show("the loot table", function() LM:ShowLootFrame({ { slot = 1, link = link, name = "Thunderfury", quality = 5 } }) end)
  show("the loot table, refreshed", function() LM:RefreshRollFrame() end)
  show("the roll popup", function() LM:ShowRollPopup(link, 30, 19019, nil) end)
  show("the roll popup with the rule's answers", function()
    LM:ShowRollPopup(link, 30, 19019, { responses = { { key = "MS", label = "Need" }, { key = "OS", label = "Greed", note = true } },
      bids = true, min = 10 })
  end)
  show("the council's proposal", function()
    LM:ShowCouncilResultFrame({ name = "Member2", class = "MAGE", order = 1 }, link, 1,
      { { name = "Member2", class = "MAGE", order = 1 }, { name = "Member3", class = "WARRIOR", order = 2 } })
  end)
  show("the council's vote", function()
    local LC = GuildOS.LootCouncil
    local view0, status0 = LC.View, LC.StatusText
    LC.View = function() return { link = link, open = true, anon = false, isML = true, canVote = true, mine = 1,
      candidates = { { place = 1, name = "Member2", answer = "MS", bid = 0, roll = 88, att = 90, recv = 1, points = 0, votes = 2 },
                     { place = 2, name = "Member3", answer = "OS", bid = 0, roll = 12, att = 40, recv = 0, points = 0, votes = 0 } } } end
    LC.StatusText = function() return "open" end
    GuildOS:ShowLootCouncil()
    for _ = 1, 70 do h.stepFrame() end   -- its ticker repaints it
    LC.View = function() return nil end
    for _ = 1, 70 do h.stepFrame() end   -- the vote is over: it closes
    LC.View, LC.StatusText = view0, status0
  end)
  show("the copy popup", function() GuildOS:ShowExportPopup("Export", "GOSCOMP1:abc") end)
  show("the paste popup", function() GuildOS:ShowImportPopup() end)
  show("the raid owner's prompt", function()
    GuildOS:ShowRaidPrompt({ title = "Molten Core", startsAt = GetServerTime() + 600, members = { { name = "Member2" } } })
  end)
  show("the raid plan", function() GuildOS.RaidPlan:Show() end)
  show("a boss's task", function() GuildOS.RaidPlan:ShowTask("Ragnaros") end)
  show("a confirmation", function()
    GuildOS.Dialogs.LITE_BOOT_TEST = { text = "%s?", button1 = "Yes", button2 = "No", hasEditBox = true }
    check(GuildOS:ShowDialog("LITE_BOOT_TEST", "Sure") ~= nil, "ShowDialog answers its frame")
  end)
  show("the backup's restore box", function() GuildOS.Backup:ShowRestore() end)
  show("the alt prompt", function()
    check(GuildOS:ShowAltPrompt({ list = { "Member7-Forever", "Member8-Forever" }, choices = { "Member6-Forever", "Member7-Forever" },
      main = "Member6-Forever" }, true) ~= nil, "the alt prompt answers its window")
  end)
  show("alts still in the guild", function()
    check(GuildOS:ShowAltRemovedDialog({ { name = "Member9", keys = { "Member9-Forever", "Member10-Forever" },
      others = { { key = "Member10-Forever", name = "Member10" } } } }) ~= nil, "the alts' window opens")
  end)
  show("a main who left", function()
    check(GuildOS:ShowMainLeftDialog({ name = "Member11", key = "Member11-Forever",
      others = { { key = "Member12-Forever", name = "Member12" } } }) ~= nil, "the main-left window opens")
  end)
  show("who left the guild", function()
    local DP = GuildOS.Departure
    local shown0 = DP.Shown
    local h = { key = "Member13-Forever", name = "Member13", how = "leave", at = GetServerTime() }
    DP.Shown = function() return { h } end
    check(GuildOS:ShowDeparturePopup() ~= nil, "the departure window opens")
    DP.Shown = shown0
  end)
  show("welcome back", function()
    check(GuildOS:ShowWelcomeBackNotice({ title = "Welcome back", lines = { "Member14 is back.", "Last left 3 days ago." } }) ~= nil,
      "the welcome-back notice opens")
  end)
  show("a join request's notice", function()
    GuildOS:JoinRequestsHeard({ character = "Newcomer", class = "MAGE", level = 60, note = "hi" })
    for _ = 1, 120 do h.stepFrame() end
    check(GuildOS:_JoinRequestToastNow({ character = "Newcomer" }) ~= nil, "the join request notice shows")
  end)
  show("the warn window, and a warning filed", function()
    local w = GuildOS:ShowWarnDialog("Member2-Forever", "Member2", { reason = "conduct" })
    check(w ~= nil, "the warn window opens")
    local before = #GuildOS.Discipline:Record("Member2-Forever")
    w.silent:SetChecked(true)
    w.warnBtn:GetScript("OnClick")(w.warnBtn)
    check(#GuildOS.Discipline:Record("Member2-Forever") == before + 1, "Warn files the warning through Discipline")
  end)
  show("/gos lite", function() SlashCmdList.GUILDOS("lite") end)
  -- On the game's guild window (Lite/GuildWindow.lua): the strip docked under it, /gos lite hide|show, and the allied
  -- guilds' chat tag.
  show("the strip under the game's guild window", function()
    local GW, L = GuildOS.LiteGuildWindow, GuildOS.L
    check(GW ~= nil, "Lite has the guild window's strip")
    local win = CreateFrame("Frame", "CommunitiesFrame", UIParent)
    CommunitiesFrame = win   -- the stub's CreateFrame names no global
    GW:SetMode("min")   -- the options walk above clicked every box, this one included
    win:Show()
    GW:Update()
    local strip = GW:Strip()
    check(strip ~= nil and strip:IsShown(), "the strip shows under the open guild window")
    check(GW.RaidLine(nil) == L["No raid planned"], "no raid: the strip says so")
    local line = GW.RaidLine({ title = "Hyjal Summit", when = 0, going = 18, size = 25 })
    check(line:find("18/25", 1, true) and line:find(L["you: not signed up"], 1, true), "the raid line: " .. line)
    check(GW.RaidLink({ web = true, id = "web:abc123" }) == "https://guildos.me/r/abc123?utm_source=addon",
      "a site raid's button hands over its own page")
    check(GW.RaidLink({ web = false, id = 42 }) == nil, "a game raid has no site link")
    check(GW:SiteLink() == nil, "no known page: no guild link (the menu drops the line)")
    local att = GW.AttendanceLine(92, 10)
    check(att:find("92%", 1, true) and att:find("10", 1, true), "attendance says what it covers: " .. att)
    check(GW.AttendanceLine(nil) == "", "no night recorded: no attendance")
    -- #668: a long site raid's title is cut so "Sign up on the site" never lands on the attendance.
    local room = GW.RaidWidth(760, 50, 900, 130, 150, 104)
    check(room > 0 and room + 50 + 130 + 150 + 104 + 10 + 6 + 8 + 12 + 8 + 12 <= 760,
      "a long title leaves room for the label, the button, the attendance and the menu: " .. room)
    check(GW.RaidWidth(760, 50, 120, 130, 150, 104) == 120, "a short title keeps its own width (the button beside it)")
    check(GW.RaidWidth(760, 50, 900, nil, 150, 104) > room, "no button: the title gets the button's room")
    check(GW.RaidWidth(200, 50, 900, 130, 150, 104) == 0, "never a negative width")
    GW.Fit(strip)
    SlashCmdList.GUILDOS("lite hide")
    check(GW:Mode() == "hidden" and not strip:IsShown(), "/gos lite hide takes the strip off")
    SlashCmdList.GUILDOS("lite show")
    check(GW:Mode() == "min" and strip:IsShown(), "/gos lite show brings it back")
    win:Hide()
    for _ = 1, 30 do h.stepFrame() end
    check(not strip:IsShown(), "the strip goes with the window")
    check(GuildOS.LiteChatTag:TagFor("Filhos da Horda") == "FdH", "an allied guild's tag is its short code")
    GW:SetTagStyle("off")
    check(GuildOS.LiteChatTag:TagFor("Filhos da Horda") == nil, "no tag when the player chose none")
    GW:SetTagStyle("dot")
    check(GuildOS.LiteChatTag:IsDot(), "a dot when the player chose it")
    GW:SetTagStyle("short")
  end)
    show("a window on a client without the inset template", function()
    LITE_MISSING.BasicFrameTemplateWithInset = true
    local w1 = GuildOS.Compat.StockWindow("GuildOSLiteBootW1", "t", 200, 100)
    check(w1.title ~= nil and w1.closeBtn ~= nil and w1.contentTop ~= nil, "the dialog template, when the inset one is missing")
    LITE_MISSING.UIPanelDialogTemplate = true
    local w2 = GuildOS.Compat.StockWindow("GuildOSLiteBootW2", "t", 200, 100)
    check(w2.title ~= nil and w2.closeBtn ~= nil, "the game's dialog box, when both are missing")
    LITE_MISSING = {}
  end)
    show("the Options page", function() GuildOSLiteOptions:Show() end)
  for _ = 1, 120 do h.stepFrame() end
  check(#h.errors() == 0, "no handler errors with the popups up: " .. tostring(h.errors()[1]))
  local ring = GuildOS.State.errors or {}
  check(#ring == 0, "no error caught while the popups and the Options page were built: " .. tostring(ring[1] and ring[1].msg))
  check(GuildOS.minimapButton ~= nil, "the minimap button is made")
  local uiHeap = h.fullKB() - baseKB
  local paths = {}
  for _, p in ipairs(art) do paths[p] = true end
  local names = {}
  for p in pairs(paths) do names[#names + 1] = p end
  table.sort(names)
  check(#names > 0, "the art spy saw the frames dressed")
  if os.getenv("LITE_BOOT_ART") == "1" then print("lite: art " .. table.concat(names, ", ")) end
  for _, p in ipairs(art) do
    check(p ~= "backdrop", "no custom backdrop in Lite's popups")
    check(not p:find("[\\/]Media[\\/]") or LITE_ART[p], "no GuildOS art in Lite's popups: " .. p)
    check(not p:find("WHITE8x8", 1, true), "no painted texture in Lite's popups: " .. p)
  end
  check(uiHeap < HEAP_BUDGET_KB, string.format("heap with the popups %.0f KB, budget %d", uiHeap, HEAP_BUDGET_KB))

  check(slow * 1000 < FRAME_MS, string.format("longest dispatch %.0f ms, budget %d", slow * 1000, FRAME_MS))
  print(line .. string.format("; %.0f KB with the popups and the Options page built", uiHeap))
  print("lite: shown " .. table.concat(shown, ", "))

  -- The full addon's login on the same client, for the comparison.
  local interp, i = arg and arg[-1], -1
  while arg and arg[i - 1] do i = i - 1; interp = arg[i] end
  if interp then
    local p = io.popen("LITE_BOOT_FULL=1 " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' " .. ADDON .. "/tools/lite-boot.lua 2>/dev/null")
    local out = p and p:read("*a") or ""
    if p then p:close() end
    if out ~= "" then io.write(out) end
  end
  if interp then
    local p = io.popen("LITE_BOOT_BOTH=1 " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' " .. ADDON .. "/tools/lite-boot.lua 2>&1; echo EXIT $?")
    local out = p and p:read("*a") or ""
    if p then p:close() end
    io.write(out)
    check(out:find("EXIT 0", 1, true) ~= nil, "the run with both enabled passes")
  end
  if interp then
    local p = io.popen("LITE_BOOT_FAMILY=1 " .. interp .. " -e 'ADDON=\"" .. ADDON .. "\"' " .. ADDON .. "/tools/lite-boot.lua 2>&1; echo EXIT $?")
    local out = p and p:read("*a") or ""
    if p then p:close() end
    io.write(out)
    check(out:find("EXIT 0", 1, true) ~= nil, "the family login run passes")
  end
  print(string.format("lite-boot: %d checks passed", checks))
  os.exit(0)
end

dofile(ADDON .. "/tools/alloc-budget.lua")
