-- The roster upload's one question, and the lines that say when to /reload (#758, guildos-web#1761). The whole addon
-- under tools/alloc-budget.lua's stubbed WoW: Forever client, a small guild:
--   * asked only of an officer, with the companion on this computer (blocks in its inbox), the upload off, never
--     answered, and the site with no roster of the guild yet (the ack counts no member);
--   * "No thanks" is remembered and says how to turn it on later; so is turning the switch by hand, either way;
--   * Enter does not answer it: it opens by itself, and the player may be pressing Enter to chat;
--   * turned on, the export starts at once and the chat says to wait, then, once, when it is ready; a /reload before
--     that writes nothing, and one after it writes the export;
--   * "Publish now" is off, with the reason, until there is something to write;
--   * a warm-up is looked for by one timer at a time, whatever asks for it.
--
--   luajit -e 'ADDON="."' tools/companion-ask.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."
ALLOC_GUILD_N, ALLOC_ONLINE = 40, 10

function ALLOC_HARNESS(H)
  local check = H.check
  local G, C, Ask, I = GuildOS, GuildOS.Companion, GuildOS.CompanionAsk, GuildOS.CompanionImport
  local L = G.L
  local READY = L["The roster is ready. Type /reload and the companion sends it to guildos.me."]
  local PREP = L["Preparing the roster for guildos.me. Stay in the game, out of combat: a line here says when to type /reload."]
  local lines = {}
  G.Print = function(_, m) lines[#lines + 1] = tostring(m) end
  local function said(t)
    local n = 0
    for _, m in ipairs(lines) do if m == t then n = n + 1 end end
    return n
  end
  local function seconds(n) for _ = 1, n do H.simSecond(H.SC.idle) end end
  local function fresh()
    C:SetEnabled(false)
    G:SetSetting("companionAsked", nil)
    C._ForgetPieces()
    GuildOSDB.__companion, GuildOSDB.__companionSelf, GuildOSDB.__companionPieces, GuildOSDB.__companionByGuild = nil, nil, nil, nil
    lines = {}
  end

  -- Who is asked
  fresh()
  GuildOSInbox, GuildOSInboxFirst, GuildOSInboxAck = {}, nil, nil
  check(not Ask:Due(), "no companion on this computer: not asked")
  GuildOSInbox = { "GOSRECR1:abc" }
  check(I:InboxHasBlocks() and Ask:Due(), "an officer with the companion here, the upload off: asked")
  GuildOSInboxAck = { at = time(), members = 0 }
  check(Ask:Due(), "a guild link with no roster on the site yet: asked")
  GuildOSInboxAck = { at = time(), members = 40 }
  check(not Ask:Due(), "the site has the guild's roster: not asked")
  GuildOSInboxAck = nil
  local officer = G.IsOfficer
  G.IsOfficer = function() return false end
  check(not Ask:Due(), "a member is never asked")
  G.IsOfficer = officer
  G:SetSetting("companion", true)
  check(not Ask:Due(), "on already: not asked")
  G:SetSetting("companion", false)

  -- The dialog, through the popup queue
  local shown
  local show = G.ShowDialog
  G.ShowDialog = function(self, which, ...) shown = which; return show(self, which, ...) end
  Ask:Offer()
  seconds(8)
  check(shown == "GUILDOS_COMPANION_ASK", "the question is shown: " .. tostring(shown))
  local def = G.Dialogs["GUILDOS_COMPANION_ASK"]
  check(def.noEnter == true, "Enter does not answer it")
  local src = io.open(ADDON .. "/UI/Helpers.lua"):read("*a")
  check(src:find("not self.def.noEnter", 1, true) ~= nil, "and the dialog reads that")

  -- No thanks
  def.OnCancel()
  check(not C:IsEnabled() and not Ask:Due(), "No thanks: off, and not asked again")
  check(said(L["The roster upload stays off. Turn it on any time with /gos web on."]) == 1, "it says how to turn it on later")

  -- Turned on: wait, then ready
  fresh()
  def.OnAccept()
  check(C:IsEnabled() and not Ask:Due(), "Turn on: on, and not asked again")
  check(not C:IsReady(), "nothing is ready yet")
  H.FIRE("PLAYER_LOGOUT")
  check(GuildOSDB.__companion == nil, "a /reload before it is ready writes nothing")
  local n = 0
  while not C:IsReady() and n < 120 do seconds(1); n = n + 1 end
  print("companion-ask: ready after " .. n .. " s in a guild of 40")
  check(C:IsReady() and n < 30, "the export started at once: ready after " .. n .. " s")
  check(lines[1] == L["Web companion enabled."] and lines[2] == PREP, "on, then the wait: " .. tostring(lines[2]))
  seconds(5)
  check(said(READY) == 1 and lines[#lines] == READY, "then the /reload")
  seconds(200)
  check(said(READY) == 1 and said(PREP) == 1, "each said once")
  H.FIRE("PLAYER_LOGOUT")
  check(type(GuildOSDB.__companion) == "string" and not GuildOSDB.__companionSelf, "the /reload then writes the export")
  -- The next session: the last one's export is still there to send
  C._ForgetPieces()
  check(C:IsReady(), "after a /reload the last export still goes out")

  -- By hand, off then on: no question; one timer
  C:SetEnabled(false)
  check(G:GetSetting("companionAsked") == true and not Ask:Due(), "turned off by hand is an answer too")
  local after, pending = G.Compat.After, 0
  G.Compat.After = function(d, fn) if d == C.WARM_SOON then pending = pending + 1 end; return after(d, fn) end
  for _ = 1, 3 do C:SetEnabled(false); C:SetEnabled(true); seconds(3) end
  seconds(70)
  pending = 0
  seconds(240)
  G.Compat.After = after
  check(pending >= 2 and pending <= 5, "one look a minute, not one per switch: " .. pending)

  -- The Web panel's button
  do
    local panel = GuildOS:CreateWebPanel(CreateFrame("Frame", nil, UIParent))
    fresh()
    C:SetEnabled(true)
    panel:Refresh(true)
    check(panel.state.enabled.publish == false
      and panel.state.publishWhy == L["The roster is still being prepared. Stay out of combat for a minute or two."],
      "Publish now waits, and says why: " .. tostring(panel.state.publishWhy))
    seconds(60)
    panel:Refresh(false)
    check(panel.state.enabled.publish == true and panel.state.publishWhy == "", "then it is on")

    -- Where no export can come, the reason is that, not a wait
    local info, refused = GetGuildInfo, C.Refused
    GetGuildInfo = function() return nil end
    panel:Refresh(true)
    check(panel.state.publishWhy == L["You are not in a guild."], "no guild: " .. tostring(panel.state.publishWhy))
    GetGuildInfo = info
    C.Refused = function() return "region" end
    C._ForgetPieces()
    panel:Refresh(true)
    check(panel.state.enabled.publish == false and panel.state.publishWhy == "region", "a refused region: its own reason")
    lines = {}
    C:SayState()
    check(#lines == 1 and lines[1] == "region", "and the chat says it, with no wait")
    C.Refused = refused
  end

  local errs = H.errors()
  check(#errs == 0, "no handler error: " .. tostring(errs[1]))
  print("companion-ask: ok")
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
