-- The welcome popup closes once somebody else welcomed the member (v2.11.1, WoW: Forever: Daniel's popup stayed up
-- after Arvere Albus's welcome was already in /g), run against the real Core/Core.lua, Core/Compat.lua, Core/Utils.lua,
-- Modules/ModAlerts.lua (the accent fold), Modules/CommSystem.lua and Modules/RecruitmentSystem.lua:
--   * any guild member's /g line naming who joined closes it (whole name or first name, case and accents aside);
--   * WELCOME_SENT from any guildmate closes it, the claim from an officer who sorts first still does;
--   * the popup waits 2 to 8 s, and a claim or a /g line heard in that time means it never shows;
--   * nothing is ever sent on its own where the welcome waits for a click.
--
--   luajit -e 'ADDON="."' tools/welcome-dedupe.lua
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

local NOW = 1792000000
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function CreateFrame()
  local f = {}
  function f:RegisterEvent() end
  function f:SetScript() end
  function f:Hide() end
  return f
end
function hooksecurefunc() end
function GetBuildInfo() return "1.60.1", "70205", "", 16001 end
WOW_PROJECT_BURNING_CRUSADE_CLASSIC, WOW_PROJECT_ID = 5, 99
function UnitFullName() return "Daniel", "Costa" end
function UnitName() return "Daniel" end
C_PlayerInfo = { ShouldDisplaySurname = function() return true end }
function GetRealmName() return "Realm" end
function GetServerTime() return NOW end
function GetTime() return NOW end
function GetLocale() return "enUS" end
function InCombatLockdown() return false end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end,
            NewTicker = function() return { Cancel = function() end } end }
local function fireTimers(maxD)
  local due = {}
  for i = #timers, 1, -1 do
    if timers[i].d <= maxD then due[#due + 1] = table.remove(timers, i) end
  end
  for i = #due, 1, -1 do due[i].fn() end
end
Enum = { SendAddonMessageResult = {} }
StaticPopupDialogs = {}
function IsInGuild() return true end
-- Daniel Costa (this client) and Arvere Albus are officers (rank 1); Zoe Membro is a member; the joined player too.
local ROSTER = { { "Arvere Albus", 1 }, { "Daniel Costa", 1 }, { "Zoe Membro", 6 }, { "Apollin Martelada", 7 } }
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local r = ROSTER[i]
  if r then return r[1], "Rank" .. r[2], r[2], 70, "Mage", "", "", "", true, 0, "MAGE" end
end
function GetGuildInfo() return "Guild", "Officer", 1 end

local registry = {}
LibStub = setmetatable({ NewLibrary = function(_, n) registry[n] = registry[n] or {}; return registry[n] end,
  GetLibrary = function(_, n) return registry[n] end },
  { __call = function(_, n) registry[n] = registry[n] or {}; return registry[n] end })
LibStub("GuildOS-LibDeflate").DecodeForWoWAddonChannel = function(_, s) return s end
LibStub("GuildOS-LibDeflate").DecompressDeflate = function(_, s) return s end

GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }), VERSION = "test" }
dofile(ADDON .. "/Core/Core.lua")
dofile(ADDON .. "/Core/Compat.lua")
dofile(ADDON .. "/Core/Utils.lua")
dofile(ADDON .. "/Modules/ModAlerts.lua")
dofile(ADDON .. "/Modules/CommSystem.lua")
dofile(ADDON .. "/Modules/RecruitmentSystem.lua")
local CS, R = GuildOS.CommSystem, GuildOS.Recruitment
CS.pendingMessages = {}
local printed = {}
GuildOS.Print = function(_, m) printed[#printed + 1] = m end
function GuildOS:IsOfficer() return true end
function GuildOS:ShowWhenClear(_, fn) fn() end
GuildOS.Compat.NeedsClick = function() return true end   -- WoW: Forever
local addon = {}
CS.SendMessage = function(_, t, data) addon[#addon + 1] = { t = t, data = data } end
local chat = {}
function SendChatMessage(msg, chan) chat[#chat + 1] = { msg = msg, chan = chan } end
local shown = 0
local realShow = R.ShowWelcomePopup
R.ShowWelcomePopup = function(self)
  if #(self._pendingWelcomes or {}) > 0 then shown = shown + 1 end
end

local function fresh()
  GuildOS.db = { settings = { officerMaxRank = 1 },
                 recruitment = { welcomeEnabled = true, welcomeMessage = "{name}, bem-vindo(a)!", welcomeMessages = { "{name}, bem-vindo(a)!" } } }
  R._welcomedRecently, R._welcomeIntents, R._pendingWelcomes, R._joinWatch, R._drawnWelcome = {}, {}, {}, nil, nil
  timers, addon, chat, printed, shown = {}, {}, {}, {}, 0
end
local function pending() return #(R._pendingWelcomes or {}) end

-- ── Pure: the mention ────────────────────────────────────────────────────
local M = R.MentionsName
check(M("Apollin Martelada, parabéns: você acaba de ser adotado(a) pela Filhos da Horda", "Apollin Martelada"),
  "the line Arvere sent names the whole name")
check(M("bem-vindo APOLLIN!", "Apollin Martelada"), "the first name alone, upper case, counts")
check(M("Bem-vinda, Júlia!", "Julia Souza") and M("bem-vinda julia", "Júlia Souza"), "accents aside, both ways")
check(M("oi Ágata Ríos tudo bem", "Agata Rios"), "an accented surname with a space")
check(M("[Apollin Martelada] chegou", "Apollin-Martelada"), "a name spelled with the hyphen a sender has")
check(not M("Apollinário voltou", "Apollin Martelada"), "a longer word that starts with the name is not it")
check(not M("boa noite guilda", "Apollin Martelada"), "a line that does not name them")
check(not M(nil, "Apollin Martelada") and not M("x", nil), "nothing for nothing")
check(not M("hi Apollin", "Apollin Martelada"), "the first name alone, without a welcome word, is not a welcome")
check(not M("Apollin, vem pra raid?", "Apollin Martelada"), "nor a line that only calls them by the first name")
check(M("welcome Apollin!", "Apollin Martelada") and M("wb apollin", "Apollin Martelada"), "a welcome word and the first name")
check(M("Willkommen Apollin", "Apollin Martelada") and M("bienvenue apollin", "Apollin Martelada"), "in the other languages too")
check(M("欢迎 Apollin", "Apollin Martelada"), "a CJK welcome word")
check(M("hi Ana", "Ana") , "a one-word name is its whole name")

-- ── Pure: the wait ───────────────────────────────────────────────────────
check(R.ClickDelay(0, function() return 0 end) == 2, "the first in the election waits 2 s at least")
check(R.ClickDelay(0, function() return 0.99 end) < 4, "and not much more")
check(R.ClickDelay(9, function() return 0.99 end) == 8, "nobody waits more than 8 s")
for p = 0, 6 do
  local d = R.ClickDelay(p)
  check(d >= 2 and d <= 8, "every wait is 2 to 8 s (place " .. p .. ")")
end

-- ── 1. Another officer's /g line closes an open popup ────────────────────
fresh()
check(R:OnJoinWelcome("Apollin Martelada") == true, "the join starts this client's wait")
check(#timers >= 1, "a wait, no popup yet")
local d = R._lastWelcomeDelay
check(d >= 2 and d <= 8, "the popup's wait is 2 to 8 s (" .. tostring(d) .. ")")
check(pending() == 0 and shown == 0, "nothing shown before the wait")
fireTimers(8)
check(pending() == 1 and shown == 1, "after it, the popup")
check(#chat == 0, "and nothing went to /g on its own (the click sends it)")
-- The game hands the sender with the surname's space as a hyphen.
check(R:OnGuildLine("Apollin Martelada, parabéns: você acaba de ser adotado(a) pela Filhos da Horda...", "Arvere-Albus"),
  "Arvere's welcome in /g is seen")
check(pending() == 0, "and the popup's list is empty, so it closes")
check(R:RecentlyWelcomed("Apollin Martelada"), "the member counts as welcomed here")
check(printed[1] and printed[1]:find("Arvere Albus", 1, true), "this officer reads who welcomed them")
check(R:SendPendingWelcome() == false and #chat == 0, "a late click sends nothing")

-- The real popup hides with nobody left.
fresh()
R.ShowWelcomePopup = realShow
local hiddenCalls = 0
R.welcomePopup = { Hide = function() hiddenCalls = hiddenCalls + 1 end }
R._pendingWelcomes = { "Apollin Martelada" }
R:WatchJoin("Apollin Martelada")
R:OnGuildLine("bem vindo apollin", "Zoe-Membro")
check(hiddenCalls == 1 and pending() == 0, "a member's line naming the first name hides the real popup")
R.ShowWelcomePopup = function(self) if #(self._pendingWelcomes or {}) > 0 then shown = shown + 1 end end
R.welcomePopup = nil

-- ── 2. Lines that do not close it ────────────────────────────────────────
fresh()
R._pendingWelcomes = { "Apollin Martelada" }
R:WatchJoin("Apollin Martelada")
check(not R:OnGuildLine("oi gente, sou o Apollin", "Apollin-Martelada"), "the member's own line is not a welcome")
check(not R:OnGuildLine("alguém pra dungeon?", "Arvere-Albus"), "a line that does not name them")
check(pending() == 1, "the popup stays")
NOW = NOW + R.WELCOME_WATCH + 1
check(not R:OnGuildLine("Apollin Martelada boa noite", "Arvere-Albus"), "minutes past the join, a mention is not a welcome")
check(pending() == 1, "the popup still stays (Dismiss is the officer's)")
NOW = NOW - R.WELCOME_WATCH - 1

-- ── 3. A /g line during the wait: the popup never shows ──────────────────
fresh()
R:OnJoinWelcome("Ágata Ríos")
R:OnGuildLine("Bem-vinda, Agata Rios!", "Arvere-Albus")
fireTimers(8)
check(pending() == 0 and shown == 0, "welcomed in /g before the wait ended: no popup at all")
check(#chat == 0, "and nothing sent")

-- ── 4. Another officer's claim during the wait: this popup still comes (every officer has it) ──
fresh()
R:OnJoinWelcome("Apollin Martelada")
CS:OnMessageReceived("S:WC:Apollin Martelada", "GUILD", "Arvere-Albus")
local told = false
for _, m in ipairs(printed) do if m:find("Apollin Martelada", 1, true) and m:find("Arvere", 1, true) then told = true end end
check(told, "the claim is said in chat: who has the welcome")
fireTimers(8)
check(pending() == 1 and shown == 1, "a claim before the wait ended: the popup still comes, on Forever every officer has it")
check(#chat == 0, "and nothing sent on its own")
CS:OnMessageReceived("S:WS:Apollin Martelada", "GUILD", "Arvere-Albus")
check(pending() == 0, "the welcome sent closes it")

-- ── 4b. The claim goes out when the popup shows, never before ───────────
fresh()
R._claimSent = nil
R:OnJoinWelcome("Nilo Claro")
local function claimsFor(n)
  local c = 0
  for _, m in ipairs(addon) do if m.t == CS.MSG_TYPES.WELCOME_CLAIM and m.data == n then c = c + 1 end end
  return c
end
check(claimsFor("Nilo Claro") == 0, "no claim while the popup waits")
R._claimSent = nil
R:_ClaimShown({ "Nilo Claro" })
check(claimsFor("Nilo Claro") == 1, "one claim when it is on screen")

-- ── 4c. Why a welcome did not come, kept and said ───────────────────────
fresh()
R._skips = nil
R:_Skip("Ana Lima", "claimed", "Bruno")
R:_Skip("Ceci", "rank", "2 > 1")
check(R._skips[1].name == "Ceci" and R._skips[2].name == "Ana Lima", "newest first")
check(R.SkipText(R._skips[2]):find("Ana Lima", 1, true) and R.SkipText(R._skips[2]):find("Bruno", 1, true),
  "a claim names who has it")
check(R.SkipText(R._skips[1]):find("2 > 1", 1, true), "a rank names the ranks")
for i = 1, 15 do R:_Skip("N" .. i, "off") end
check(#R._skips == R.SKIP_KEEP, "only the last ten are kept")
check(R:LastSkipLine():find("N15", 1, true), "the status line reads the newest")
fresh()
R._skips = nil
GuildOS:SetPopupOn("join", false)
R:OnJoinWelcome("Popo Fora")
GuildOS:SetPopupOn("join", true)
check(R._skips and R._skips[1].reason == "popupsOff", "join popups off: said, not silent")
fresh()
R._skips = nil
R:MarkWelcomed("Rei Volta")
R:OnJoinWelcome("Rei Volta")
check(R._skips and R._skips[1].reason == "recent", "a rejoin within ten minutes: said")
fresh()
R._skips = nil
R:OnJoinWelcome("Ola Ja")
R:OnGuildLine("Ola Ja, seja bem-vinda", "Arvere-Albus")
fireTimers(8)
check(R._skips and R._skips[1].reason == "welcomed" and R._skips[1].detail, "welcomed in /g before the popup: said, with who")
printed = {}
date = date or os.date
GuildOS.Recruitment:HandleCommand({ "welcome", "why" })
check(#printed >= 2 and printed[2]:find("Ola Ja", 1, true), "/gos welcome why lists them")

-- ── 5. WELCOME_SENT closes an open popup, whoever sorts first ────────────
fresh()
R._pendingWelcomes = { "Apollin Martelada", "Ves Pin" }
-- "Zoe Membro" sorts after "Daniel Costa" and is no officer: her claim would count for nothing, her sent welcome does.
CS:OnMessageReceived("S:WC:Apollin Martelada", "GUILD", "Zoe-Membro")
check(pending() == 2, "a claim from a member takes nothing away")
CS:OnMessageReceived("S:WS:apollin martelada;Ves Pin", "WHISPER", "Zoe-Membro")
check(pending() == 2, "a whispered WELCOME_SENT takes nothing away")
CS:OnMessageReceived("S:WS:apollin martelada;Ves Pin", "GUILD", "Estranho-Qualquer")
check(pending() == 2, "nor one from somebody off the roster")
CS:OnMessageReceived("S:WS:apollin martelada;Ves Pin", "GUILD", "Zoe-Membro")
check(pending() == 0, "one from a guildmate takes everyone it names off (case aside)")
check(R:RecentlyWelcomed("Ves Pin"), "and marks them welcomed")

-- ── 6. The click announces it ────────────────────────────────────────────
fresh()
R._pendingWelcomes = { "Apollin Martelada" }
check(R:SendPendingWelcome() == true, "the click sends the welcome")
check(#chat == 1 and chat[1].chan == "GUILD" and chat[1].msg:find("Apollin Martelada", 1, true), "one line in /g")
local ws
for _, m in ipairs(addon) do if m.t == CS.MSG_TYPES.WELCOME_SENT then ws = m end end
check(ws and ws.data == "Apollin Martelada", "and WELCOME_SENT over the guild for the others' popups")

print(("welcome-dedupe: %d checks passed"):format(checks))
