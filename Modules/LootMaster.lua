----------------------------------------------------------------------
-- Guild OS - Loot Master (Gargul-style)
-- Master Looter announces items, players roll MS/OS, ML awards loot.
-- Integrates with wishlists to show interest on items.
--
-- Since issue #334 the answers are the loot rule's (`LootRule:Responses`), and a raider with GuildOS
-- answers by a button whose answer travels as an addon message: the loot master's client draws the
-- roll, so nobody sends a number of their own and WoW: Forever, which shows no /roll line inside the
-- raid (issue #48), needs none. The messages, all under LootMaster.PREFIX:
--   ASK|sid|<LootRule:Encode>            loot master -> raid, right before ANNOUNCE: the buttons
--   ANNOUNCE|link|seconds|itemId|0or1    loot master -> raid, as always: a client from before reads
--                                        only this one and shows its MS / OS popup, whose /roll lines
--                                        the loot master still reads from chat where chat shows them
--   ANS|sid|KEY|bid|note                 raider -> loot master: over RAID, or whispered when the bid
--                                        is sealed, so that no other client ever holds it
--   ROLL|sid|name|KEY|roll               loot master -> raid: the roll it drew for an answer (the
--                                        raid's chat gets them all in one line when the roll ends)
--   BID|sid|name|KEY|bid                 loot master -> raid: an open bid it took
--   ACK|sid|name|KEY                     loot master -> raid: an answer with nothing else to show
--   NO|sid|name|why|number               loot master -> raid: an answer it refused
--   DRAW|sid                             loot master -> raid, before ASK, only when its addon draws the
--                                        rolls (the old way, `mlDrawsRolls`): the raiders' buttons then
--                                        send no /roll (ADR-0058). Without it a roll answer's click is the
--                                        raider's own /roll, which every raider sees.
--   WON|sid|itemId|KEY|name|fp           loot master who is no officer -> raid, after an award that
--                                        moved a counter: the officers' clients make the same entries,
--                                        by the rule whose fingerprint is `fp` (LootRule:Fingerprint,
--                                        audit L9); without `fp` (a version from before) by their own
-- Who answered is always the sender the game names, never a name inside the message. Who each message
-- is read from:
--   ASK, ANNOUNCE, ROLL, BID, ACK, NO   the raid's master looter (IsFromMasterLooter), by a raider's client
--   ANS                                 a raid member (the tied, in a roll for a tie), by the master looter's
--   WON                                 the raid's master looter, when no officer, by an officer's client
--   AWARD, UNDO                         as before: an officer of the guild, for what is recorded or forgotten
--
-- Since issue #336 every award keeps a record of why the winner got the item (AwardWhy, LootRule:Why),
-- and a rule whose items a council decides opens a vote when the answers close: its messages (COPEN,
-- CMEM, CCAND, CVOTE, CTALLY, CWHO, CNO, CCLOSE) and its rules are in Modules/LootCouncil.lua.
----------------------------------------------------------------------
-- Not on retail, which is personal loot only (ADR-0026): absent there, as TBC content is elsewhere.
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
local C_Timer = GuildOS.Timer or C_Timer   -- timed by /gos debug spikes (Core/Core.lua)
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
if GuildOS.Client.isRetail then return end

local LootMaster = {}
GuildOS.LootMaster = LootMaster
-- The loot council's addon-message prefix, renamed in #120: a raid on mixed versions
-- must update to hear the master looter.
LootMaster.PREFIX = "GuildOSLM"
local L = GuildOS.L

-- Roll types
LootMaster.ROLL_MS     = "MS"    -- Main Spec
LootMaster.ROLL_OS     = "OS"    -- Off Spec
LootMaster.ROLL_PASS   = "PASS"

-- State
LootMaster.activeLoot        = nil    -- currently announced item
LootMaster.rolls             = {}     -- [playerKey] = { name, class, rollType, roll }
LootMaster.rollTimer         = nil
LootMaster.isMLSession       = false
LootMaster.lootWindowOpen    = false  -- tracks whether loot window is open
LootMaster.listeningForRolls = false  -- true while capturing /roll results from CHAT_MSG_SYSTEM
LootMaster.restrictedRollers = nil    -- set of lowercased names allowed to roll in a tied session; nil = everyone
LootMaster.awardHistory      = {}     -- recent awards for undo
LootMaster.pendingTrades     = {}     -- items to hand over by trade: { player, link, itemId, timestamp, core } (Modules/LootHandover.lua)
LootMaster.testMode          = false  -- when true, bypasses raid/ML checks for local testing
LootMaster.rollFormat        = nil    -- the localized RANDOM_ROLL_RESULT, set in Initialize()
LootMaster.disenchanter      = ""     -- runtime cache; persisted to GuildOS.db.lootMaster.disenchanter
LootMaster.pendingAsk        = nil    -- a raider's side: the ASK heard, waiting for its ANNOUNCE
LootMaster.heard             = nil    -- a raider's side: { sender, sid, spec, link } of the roll being answered

local WHY_SEP = " \194\183 "     -- between two reasons of a row
local WHY_MAX = 200           -- bytes of the reason a roll's end says (WHY, issue #778)
local ASK_WINDOW = 5          -- seconds an ASK waits for the ANNOUNCE it came with
local NOTE_MAX = 60           -- bytes of a note an answer carries
local ROLL_TOP, ROLL_TOP_SECOND = 100, 99   -- /roll 1-100 is the first answer, /roll 1-99 the second
local ROLLS_LINE_MAX = 200    -- bytes of the line that tells the raid the rolls drawn for it
local ROLL_GRACE = 3          -- seconds after the time runs out for /roll lines still on their way (ADR-0058)
local ANSWER_BUDGET = 30      -- answers one raider's client may send for one item; the rest are not read
local ANSWER_REPEAT = 5       -- seconds within which the same answer sent again is dropped unanswered
local AWARD_AT_WINDOW = 10    -- seconds an AWARDAT waits for its AWARD, or an AWARD for its AWARDAT
local AWARD_AT_DRIFT = 86400  -- seconds away from this client's clock an awardedAt may be
local PAY_MAX = 100000        -- the most one WONPAY charges
local PAY_RESEND = 10         -- seconds between two sends of a WONPAY or UNPAY no officer confirmed yet
local PAY_TRIES = 6           -- sends of one before the master looter is told nobody confirmed it

-- Config defaults
LootMaster.ROLL_DURATION = 30     -- seconds to wait for rolls
LootMaster.WISHLIST_ONLY_MODE = false  -- only show roll popup to players with item on their wishlist

----------------------------------------------------------------------
-- Safe wrappers: send to raid if in raid, else print locally
----------------------------------------------------------------------
function LootMaster:SafeSendChat(msg, channel)
    if IsInRaid() and not self.testMode then
        SendChatMessage(msg, channel)
    else
        GuildOS:Print("|cff888888[" .. (channel or "CHAT") .. "]|r " .. msg)
    end
end

-- A line sent from an event or a timer, with no click behind it. WoW: Forever drops those
-- (Compat.NeedsClick, #61), so there it prints for the loot master only (issue #63).
function LootMaster:SafeSendChatAuto(msg, channel)
    if GuildOS.Compat.NeedsClick() then
        GuildOS:Print("|cff888888[" .. (channel or "CHAT") .. "]|r " .. msg)
        return
    end
    self:SafeSendChat(msg, channel)
end

-- A line about a roll for the loot master alone (issue #638): the raid's chat hears only the item and the
-- countdown, and each raider's popup shows the answers and the winner.
function LootMaster:MLNote(msg)
    GuildOS:Print("|cff888888[" .. L["only you"] .. "]|r " .. msg)
end

-- `names` joined to fit `room` bytes of a chat line (the limit is 255), the rest as "+N".
function LootMaster:FitNames(names, room)
    local shown = #names
    while shown > 1 do
        local line = table.concat(names, ", ", 1, shown)
        if shown < #names then line = line .. ", " .. format(L["+%d"], #names - shown) end
        if #line <= room then return line end
        shown = shown - 1
    end
    local line = names[1] or ""
    if #names > 1 then line = line .. ", " .. format(L["+%d"], #names - 1) end
    return line
end

-- A line for one player: whispered from a click, printed for the loot master where Forever blocks
-- automated chat (or off a raid).
function LootMaster:SafeWhisper(msg, to)
    if IsInRaid() and not self.testMode and not GuildOS.Compat.NeedsClick() then
        SendChatMessage(msg, "WHISPER", nil, to)
    else
        GuildOS:Print("|cff888888[>" .. tostring(to) .. "]|r " .. msg)
    end
end

function LootMaster:SafeSendAddon(prefix, payload, channel)
    if IsInRaid() and not self.testMode then
        GuildOS.Compat.SendAddonMessageNow(prefix, payload, channel)
    end
end

----------------------------------------------------------------------
-- Per-core config helpers.
-- All reads go through GetCfg() so they automatically reflect the
-- active core's overrides; all writes go through SaveCfgKey() so they
-- are persisted in the right place.
----------------------------------------------------------------------
function LootMaster:GetCfg()
    if GuildOS.CoreManager then
        return GuildOS.CoreManager:GetLootConfig()
    end
    return GuildOS.db.lootMaster or {}
end

-- Caches the active core's values (read via GetCfg so cores are respected from the start); run
-- again whenever the active core changes (issue #99).
function LootMaster:LoadCfg()
    local cfg = self:GetCfg()
    self.ROLL_DURATION      = cfg.rollDuration or 30
    self.WISHLIST_ONLY_MODE = cfg.wishlistOnlyMode or false
    self.disenchanter       = cfg.disenchanter or ""
    self.LOOT_THRESHOLD     = cfg.lootThreshold or 3
    self.ML_DRAWS           = cfg.mlDrawsRolls == true
end

-- Whether this loot master's addon draws the number of a roll answer (the old way), or the raider's own
-- /roll gives it (ADR-0058, the default): the game's line every raider sees.
function LootMaster:MlDraws()
    return self.ML_DRAWS == true
end

function LootMaster:SaveCfgKey(key, value)
    if GuildOS.CoreManager then
        GuildOS.CoreManager:SetLootConfigKey(key, value)
    elseif GuildOS.db.lootMaster then
        GuildOS.db.lootMaster[key] = value
    end
end

-- One loot setting of a core ("" the guild's own), from the Loot window's Rule tab (issue #346): the
-- one place it is edited. The same keys as always, checked as the screens of before checked them: a
-- roll lasts 5 to 120 seconds, attendance is a percentage, the bids' least and time are whole, the
-- threshold is a quality from uncommon to legendary, the switches are yes or no and the names are
-- trimmed. The active core's figures the loot master caches are read again. Returns the value kept,
-- or nil and why ("range" for a figure out of bounds, "key" for a setting that is none).
local SETTING_SWITCHES = { autoAnnounce = true, wishlistOnlyMode = true, attTiebreaker = true, recvPenalty = true,
    mlDrawsRolls = true }
local SETTING_NAMES = { disenchanter = true, bank = true }
function LootMaster:SetLootSetting(key, value, scope)
    if SETTING_SWITCHES[key] then
        value = value and true or false
    elseif SETTING_NAMES[key] then
        value = strtrim(tostring(value or ""))
    elseif key == "rollDuration" then
        value = tonumber(value)
        if not value or value < 5 or value > 120 then return nil, "range" end
        value = math.floor(value)
    elseif key == "minAttendancePct" then
        value = math.max(0, math.min(100, math.floor(tonumber(value) or 0)))
    elseif key == "dkpMinBid" then
        value = math.max(0, math.floor(tonumber(value) or 0))
    elseif key == "dkpBidTime" then
        value = math.max(5, math.floor(tonumber(value) or 30))
    elseif key == "lootThreshold" then
        value = tonumber(value)
        if not value or value < 2 or value > 5 then return nil, "range" end
    else
        return nil, "key"
    end
    -- A saved rule reads none of these settings (issue #778): the change is made in the rule, and kept in the
    -- settings too, for when the loot system's rule comes back.
    local LR = GuildOS.LootRule
    if (LR.TIEBREAK_SETTINGS[key] or key == "minAttendancePct") and LR:IsSaved(scope) then
        local ok
        if key == "minAttendancePct" then ok = LR:SetMinAttendance(value, scope)
        else ok = LR:SetTiebreaker(LR.TIEBREAK_SETTINGS[key], value, scope) end
        if not ok then return nil, "rule" end
    end
    if GuildOS.CoreManager then
        GuildOS.CoreManager:SetLootConfigKey(key, value, scope or "")
    elseif GuildOS.db.lootMaster then
        GuildOS.db.lootMaster[key] = value
    end
    self:LoadCfg()
    return value
end

-- The loot settings of a core ("" the guild's), as the Rule tab shows them.
function LootMaster:LootSettings(scope)
    if GuildOS.CoreManager then return GuildOS.CoreManager:GetLootConfig(scope or "") end
    return GuildOS.db.lootMaster or {}
end

-- How long a roll stays open: what the loot master picked on the table for tonight (issue #722), else the loot
-- rule's own time when it names one (issue #334), else the roll duration of the loot settings. An item keeps the
-- time it was announced with.
function LootMaster:RollTime()
    local loot = self.activeLoot
    return (loot and loot.rollTime) or self:TimeFor(self:Rule())
end

function LootMaster:TimeFor(rule)
    return self:PickedRollTime() or self:DefaultRollTime(rule)
end

function LootMaster:DefaultRollTime(rule)
    return (rule and rule.time) or self.ROLL_DURATION or 30
end

-- The seconds the loot master picked on the table (issue #722), or nil: this client's own, for the core it was
-- picked in, for the night (PICK_SPAN). Kept in the saved settings, so a /reload in the middle of a raid keeps it.
local PICK_SPAN = 12 * 3600
function LootMaster:PickedRollTime()
    local db = GuildOS.db and GuildOS.db.lootMaster
    local pick = type(db) == "table" and db.rollPick
    if type(pick) ~= "table" or not tonumber(pick.secs) then return nil end
    if pick.core ~= self:ActiveCore() or GetServerTime() - (tonumber(pick.at) or 0) > PICK_SPAN then return nil end
    return tonumber(pick.secs)
end

-- Pick it; the rule's own time takes the pick back. Never touches the rule or the loot settings.
function LootMaster:PickRollTime(secs)
    local db = GuildOS.db and GuildOS.db.lootMaster
    local LR = GuildOS.LootRule
    secs = tonumber(secs)
    if type(db) ~= "table" or not secs or secs < LR.TIME_MIN or secs > LR.TIME_MAX then return false end
    if secs == self:DefaultRollTime(LR:Active()) then
        db.rollPick = nil
    else
        db.rollPick = { secs = secs, at = GetServerTime(), core = self:ActiveCore() }
    end
    return true
end

-- The rule and the loot system of the item being rolled for. An item keeps the ones it was announced
-- under (issue #338): another core becoming the raid's, or an officer saving another rule, changes the
-- next item and never the roll in progress. With no roll open, the ones in force.
function LootMaster:Rule()
    local loot = self.activeLoot
    return (loot and loot.rule) or GuildOS.LootRule:Active()
end

function LootMaster:System()
    local loot = self.activeLoot
    return (loot and loot.system) or (GuildOS.GetLootSystem and GuildOS:GetLootSystem()) or "rolls"
end

-- The core whose points, counters, queues and award log an item belongs to: the raid's when the item
-- was announced, kept on it like its rule (issue #338). The raid's core changing while a roll is open
-- used to send the charge, the +1 and the award log to the new core, with the rule and the balances
-- the order was read from still the old one's.
-- A raid tag no core has here (a linked guild makes none, #339) is a raid outside a core: "", the
-- guild's accounts, as Points:ActiveCore reads it, and the officer is told so the same way.
function LootMaster:ActiveCore()
    local CM = GuildOS.CoreManager
    local name = CM and CM:GetActiveName() or ""
    if name ~= "" and not CM:GetCore(name) then
        local P = GuildOS.Points
        if P and P.TellMissingCore then P:TellMissingCore(name) end
        return ""
    end
    return name
end

-- The pool the active core's points are in now (Points:PoolOf, #352): the elenco's for a group that uses
-- it. nil without the points module.
function LootMaster:LootPool()
    local P = GuildOS.Points
    if not (P and P.PoolOf) then return nil end
    return P:PoolOf(self:ActiveCore())
end

-- Runs `fn(...)` on the accounts of the item being given (Points:InCore). With no item, or one that
-- names no core, on the active core's.
function LootMaster:InLootCore(fn, ...)
    local P, loot = GuildOS.Points, self.activeLoot
    if not (P and P.InCore and loot and loot.core ~= nil) then return fn(...) end
    -- The pool kept when the item was announced (#352): a group's pool setting changed mid-roll moves
    -- nothing of this item.
    if loot.pool ~= nil and P.InPool then return P:InPool(loot.pool, fn, ...) end
    return P:InCore(loot.core, fn, ...)
end

----------------------------------------------------------------------
-- Whether the Loot Master module is currently enabled.
-- Read live from settings so the Settings toggle takes effect at runtime
-- (no /reload): the event handlers and hooks consult this on every fire.
----------------------------------------------------------------------
function LootMaster:IsModuleEnabled()
    -- The guild's loot system can switch the whole module off ("external"):
    -- guilds distributing loot with Gargul/RCLootCouncil want zero GuildOS
    -- loot behaviour (no popups, rolls, council, or history).
    if GuildOS.LootSystemActive and not GuildOS:LootSystemActive() then
        return false
    end
    local m = GuildOS.db and GuildOS.db.settings and GuildOS.db.settings.modules
    return not m or m.lootMaster ~= false
end

----------------------------------------------------------------------
-- Initialize
----------------------------------------------------------------------
-- The loot table shown (below, by LootTable); declared here for the reopen above it.
local showTable

function LootMaster:Initialize()
    if not GuildOS.db.lootMaster then
        GuildOS.db.lootMaster = {
            rollDuration = 30,
            autoAnnounce = true,
            wishlistOnlyMode = false,
            awardHistory = {},
        }
    end

    -- Ensure loot-distribution settings exist in the global fallback (added in v2)
    local lmdb = GuildOS.db.lootMaster
    if lmdb.minAttendancePct == nil then lmdb.minAttendancePct = 0    end
    if lmdb.attTiebreaker    == nil then lmdb.attTiebreaker    = true end
    if lmdb.recvPenalty      == nil then lmdb.recvPenalty      = true end
    if lmdb.awardHistory     == nil then lmdb.awardHistory     = {}   end
    if lmdb.disenchanter     == nil then lmdb.disenchanter     = ""   end
    if lmdb.lootThreshold    == nil then lmdb.lootThreshold    = 3    end

    self:LoadCfg()
    self:RegisterChatLink()
    self:StartHandover()   -- the items to hand over by trade (Modules/LootHandover.lua)

    -- /roll lines are read through the localized RANDOM_ROLL_RESULT ("%s rolls %d (%d-%d)." in
    -- English), by GuildOS:MatchFormat: a language that numbers its arguments ("%1$s ... %2$d")
    -- read nothing before, without a word (#160).
    self.rollFormat = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)."

    local frame = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(frame, "LOOT_OPENED")
    GuildOS.Compat.RegisterEvent(frame, "LOOT_CLOSED")
    GuildOS.Compat.RegisterEvent(frame, "LOOT_SLOT_CLEARED")   -- an item given really left the corpse (audit L2)
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_ADDON")
    GuildOS.Compat.RegisterEvent(frame, "CHAT_MSG_SYSTEM")  -- capture /roll results
    -- GROUP_LEFT: disenchanter is now persisted to DB, no need to clear
    -- START_LOOT_ROLL intentionally NOT registered: it only fires under native
    -- Group Loot (need/greed/pass), where there is no GuildOS master looter
    -- collecting rolls. Popping the MS/OS roll frame there just duplicates
    -- Blizzard's window with meaningless /roll buttons. The raid MS/OS popup is
    -- driven by the ANNOUNCE addon message instead (see OnAddonMessage).
    frame:SetScript("OnEvent", function(_, event, ...)
        -- Another addon's message (most of what CHAT_MSG_ADDON brings) ends here, before anything else (#519).
        if event == "CHAT_MSG_ADDON" and (...) ~= LootMaster.PREFIX then return end
        -- Runtime kill-switch: when the module is toggled off in Settings,
        -- ignore all loot events immediately (no /reload needed).
        if not LootMaster:IsModuleEnabled() then return end
        if event == "LOOT_OPENED" then
            LootMaster:OnLootOpened()
        elseif event == "LOOT_CLOSED" then
            LootMaster:OnLootClosed()
        elseif event == "LOOT_SLOT_CLEARED" then
            LootMaster:OnLootSlotCleared(...)
        elseif event == "CHAT_MSG_ADDON" then
            LootMaster:OnAddonMessage(...)
        elseif event == "CHAT_MSG_SYSTEM" then
            LootMaster:OnSystemMessage(...)
        end
    end)

    GuildOS.Compat.RegisterAddonPrefix(LootMaster.PREFIX)
    self.eventFrame = frame

    self:HookBagClicks()
end

----------------------------------------------------------------------
-- Alt+Click on any bag item starts a GuildOS roll for that item (ML only).
-- Uses the trade-delivery path since there is no ML loot window for bag items.
----------------------------------------------------------------------
function LootMaster:RollFromBagClick(bagId, slotId)
    if not LootMaster:IsModuleEnabled() then return end
    if not IsAltKeyDown() then return end
    if not LootMaster:IsMasterLooter() then return end
    LootMaster:WarnAltClickOwner()
    LootMaster:RollFromBag(bagId, slotId)
end

-- Another loot addon that also rolls an item on Alt+click (issue #635): both would start a roll. Said once.
LootMaster.ALT_CLICK_ADDONS = { "Gargul", "RCLootCouncil", "LootReserve" }
function LootMaster:WarnAltClickOwner()
    local db = GuildOS.db and GuildOS.db.lootMaster
    if type(db) ~= "table" or db.altClickWarned then return end
    for _, name in ipairs(self.ALT_CLICK_ADDONS) do
        if GuildOS.Compat.IsAddOnLoaded(name) then
            db.altClickWarned = true
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. string.format(
                L["%s also starts a roll on Alt+click: turn one of them off so an item is not rolled twice."], name))
            return name
        end
    end
end

-- Anniversary's bags call ContainerFrameItemButton_OnModifiedClick(button). WoW: Forever's
-- are the retail container, with no such global: they call HandleModifiedItemClick(link,
-- itemLocation), the bag and slot inside the location (issue #44). One hook, never both,
-- so a click never starts two rolls. A chat link has no location and starts nothing.
function LootMaster:HookBagClicks()
    if ContainerFrameItemButton_OnModifiedClick then
        hooksecurefunc("ContainerFrameItemButton_OnModifiedClick", function(btn)
            LootMaster:RollFromBagClick(btn:GetParent():GetID(), btn:GetID())
        end)
    elseif HandleModifiedItemClick then
        hooksecurefunc("HandleModifiedItemClick", function(_, itemLocation)
            if not (itemLocation and itemLocation.IsBagAndSlot and itemLocation:IsBagAndSlot()) then return end
            local bagId, slotId = itemLocation:GetBagAndSlot()
            -- The player's own bags: backpack 0, four bags, the reagent bag. The bank's are
            -- bag-and-slot too, and the trade path cannot hand over what is in the bank.
            if bagId and bagId >= 0 and bagId <= 5 then LootMaster:RollFromBagClick(bagId, slotId) end
        end)
    end
end

----------------------------------------------------------------------
-- Apply a Settings module toggle at runtime (no /reload).
-- Enabling for the first time (module was off at login, so Initialize
-- never ran) does a lazy Initialize; the caller has already written
-- db.settings.modules.lootMaster, which IsModuleEnabled() reads live.
-- Disabling hides any open loot frames; the OnEvent gate stops new ones.
----------------------------------------------------------------------
function LootMaster:SetEnabled(enabled)
    if enabled then
        if not self.eventFrame then
            self:Initialize()
        end
    else
        if self.lootFrame    then self.lootFrame:Hide()    end
        if self.rollFrame    then self.rollFrame:Hide()    end
        if self.rollPopup    then self.rollPopup:Hide()    end
        if self.councilFrame then self.councilFrame:Hide() end
        if self.handoverFrame then self.handoverFrame:Hide() end
    end
end

----------------------------------------------------------------------
-- Returns { att25, recvThisLockout } for a player — used for roll
-- gating, sort tiebreakers, and UI column display.
----------------------------------------------------------------------
function LootMaster:GetPlayerContext(playerName)
    local ctx = { att25 = 0, recvThisLockout = 0 }
    if not playerName then return ctx end

    -- 25-man attendance %, the raid's own core's (issue #134): its loot rules are that core's, and a
    -- raider on several cores (#132) is judged by the one raiding, not by where they raid most. With
    -- no core active, or one none of whose nights count (a 10 on Forever, a core on its first raid,
    -- where everyone would read 0% and roll OS), the roster's figure: the core where the raider has the
    -- most nights that count.
    local RT = GuildOS.RaidTracker
    if RT then
        local pKey = GuildOS:GetPlayerKey(playerName, GetRealmName())
        local core = (self.activeLoot and self.activeLoot.core) or (RT.GetCurrentGroup and RT:GetCurrentGroup())
        if core == "" or (core and RT:GetTotal25ManSessions(core) == 0) then core = nil end
        ctx.att25 = RT:GetAttendance25ManPercent(pKey, core) or 0
    end

    -- Items received this lockout: count ML-awarded loot history entries
    -- from the current raid session start (or last 8 hours as fallback).
    if GuildOS.db and GuildOS.db.lootHistory then
        local sessionStart = 0
        if GuildOS.RaidTracker and GuildOS.RaidTracker.currentRaid then
            sessionStart = GuildOS.RaidTracker.currentRaid.startTime or 0
        end
        if sessionStart == 0 then
            sessionStart = GetServerTime() - (8 * 3600)
        end
        local pKey   = GuildOS:GetPlayerKey(playerName)
        for _, entry in ipairs(GuildOS.db.lootHistory) do
            if entry.fromML
                and entry.playerKey == pKey
                and (entry.timestamp or 0) >= sessionStart
            then
                ctx.recvThisLockout = ctx.recvThisLockout + 1
            end
        end
    end

    return ctx
end

-- Whether a real roll is open on this client (audit R20): the master looter's item in hand, or a
-- raider's roll popup on screen. Settings' loot tests write the same state, so they refuse while one
-- is; a test's own leftovers (testMode) are not a roll.
function LootMaster:RollOpen()
    if self.testMode then return false end
    return self.activeLoot ~= nil or (self.rollPopup ~= nil and self.rollPopup:IsShown() and true or false)
end

----------------------------------------------------------------------
-- Check if the local player is the designated Master Looter.
--
-- Rules (mirrors Gargul's approach):
--   1. Must be in a group (party or raid) — never true when solo.
--   2. Loot method must be "master" AND this player must be the ML.
--
-- The native IsMasterLooter() already encodes both conditions:
--   it returns true only when in a group, loot is set to master, and
--   this player is the chosen looter.  All fallbacks must obey the
--   same contract; none return true for a solo player or a leader
--   whose group uses any other loot method.
----------------------------------------------------------------------
function LootMaster:IsMasterLooter()
    -- Test mode: bypass all checks for solo testing
    if self.testMode then return true end

    -- Must be in a group — never activate in open world
    if not IsInGroup() then return false end

    -- 1. Native WoW API (most reliable; works on TBC Anniversary)
    if IsMasterLooter and IsMasterLooter() then
        return true
    end

    -- 2. GetLootMethod fallback (Classic/TBC):
    --    partyID == 0  → local player is the master looter in a party
    --    masterLooterRaidID == local raid index → player is ML in a raid
    if GetLootMethod then
        local method, masterLootPartyID, masterLooterRaidID = GetLootMethod()
        if method == "master" then
            -- Party case: partyID 0 means this player
            if masterLootPartyID == 0 then return true end
            -- Raid case: compare against local player's raid index
            if masterLooterRaidID and IsInRaid() then
                if GuildOS.Compat.IsPlayer("raid" .. masterLooterRaidID) then return true end
            end
        end
    end

    -- 3. C_PartyInfo, the only one WoW: Forever has. It answers method, party index,
    --    raid index — the second is the party's, and reading it as the raid's never
    --    recognised the master looter there (issue #44).
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local method, partyID, raidID = C_PartyInfo.GetLootMethod()
        local master = Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter or 2
        if method == master then
            if partyID == 0 then return true end
            if raidID and IsInRaid() and GuildOS.Compat.IsPlayer("raid" .. raidID) then return true end
        end
    end

    return false
end

----------------------------------------------------------------------
-- Who may open a roll, as a raider's client reads it. Everything a master looter's client tells the
-- raid (ASK, ANNOUNCE, ROLL, BID, ACK, NO and the council's COPEN, CMEM, CCAND, CTALLY, CWHO, CNO,
-- CCLOSE) is read from the raid's master looter and from nobody else: a raider who replayed an ASK
-- used to have every answer, sealed bids among them, sent to them in place of the master looter.
--
-- The game says who the master looter is by their place in the raid. Where it names none (group loot,
-- or a client with no master loot to ask about) the raid's leader and its assistants stand in: they
-- are who the raid already trusts with its marks and invites, and nobody else is read.
----------------------------------------------------------------------
-- The master looter's place in the raid, or nil when the game names none.
function LootMaster:MasterLooterIndex()
    local raidID
    if GetLootMethod then
        local method, _, id = GetLootMethod()
        if method == "master" then raidID = id end
    end
    if not raidID and C_PartyInfo and C_PartyInfo.GetLootMethod then
        local method, _, id = C_PartyInfo.GetLootMethod()
        local master = Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter or 2
        if method == master then raidID = id end
    end
    if not (raidID and IsInRaid()) then return nil end
    return raidID
end

function LootMaster:MasterLooterName()
    local raidID = self:MasterLooterIndex()
    if not raidID then return nil end
    return (GuildOS.Compat.UnitWholeName("raid" .. raidID))
end

-- The place in the raid of `sender`, as the game names an addon message's or a /roll line's, or nil
-- for somebody outside it. The whole name decides. On a client with surnames one side may hold the
-- first name alone (issue #48): it then decides only when a single raider has that first name, so two
-- raiders who share one are never taken for each other.
function LootMaster:SenderRaidIndex(sender)
    if GuildOS.Compat.IsSecret(sender) or type(sender) ~= "string" or sender == "" then return nil end
    local name = GuildOS:ShortName(sender) or sender   -- Forever's "Ana-Costa" is the raider "Ana Costa" (#482)
    local loose, matches = nil, 0
    for i = 1, GetNumGroupMembers() or 0 do
        local uName, uSecond = GuildOS.Compat.UnitWholeName("raid" .. i)
        if uName then
            local surnamed = GuildOS.Client.has.surnames and uSecond and uSecond ~= ""
            local whole = surnamed and (uName .. " " .. uSecond) or uName
            if whole == name or whole == sender then return i end
            -- Named by the first name alone, whichever way the game hands the surname (apart, or
            -- inside the name): counted, never taken at once, or the first "Ana" of the raid would
            -- answer for every other one.
            if GuildOS.Client.has.surnames and self:WholeRollerName(name, uName, uSecond) then
                loose, matches = i, matches + 1
            end
        end
    end
    return matches == 1 and loose or nil
end

-- Whether `sender` is who this raid's rolls and votes are read from: its master looter, and nobody
-- else. Where the game names none nobody is: this module only ever announces under master loot
-- (IsMasterLooter), so a roll or a vote opened without one comes from no honest client, and reading it
-- from the leader or an assistant would hand them every sealed bid and the council's votes.
function LootMaster:IsFromMasterLooter(sender)
    local index = self:SenderRaidIndex(sender)
    local ml = self:MasterLooterIndex()
    return index ~= nil and ml ~= nil and index == ml
end

----------------------------------------------------------------------
-- /roll capture: start/stop listening for CHAT_MSG_SYSTEM roll results
----------------------------------------------------------------------
function LootMaster:StartListeningForRolls()
    self.listeningForRolls = true
    self.saidHidden = nil
end

function LootMaster:StopListeningForRolls()
    self.listeningForRolls = false
end

-- Called on every CHAT_MSG_SYSTEM event
function LootMaster:OnSystemMessage(message)
    -- In lockdown a roll's line cannot be read, so it is not counted: the roll is missed, not misread.
    -- Whoever runs the roll is told, once, or it looks as if nobody rolled (issue #48).
    if GuildOS.Compat.IsSecret(message) then
        if self.listeningForRolls and self.activeLoot and not self.saidHidden then
            self.saidHidden = true
            GuildOS:Print(L["|cffFFAA00[Loot] The game is hiding chat right now, so rolls are not being read.|r"])
        end
        return
    end
    -- Read while the roll listens, and also while an answer of the open item waits for its /roll line
    -- (ADR-0058): an item opened with no announce (the settings' Test Roll Tracker) never listened, and the
    -- loot master's own click rolled into a chat nobody read, leaving "no roll seen".
    local loot = self.activeLoot
    if not loot or loot.ended or loot.delivered then return end
    if not (self.listeningForRolls or self:WaitingRolls()) then return end
    self:ProcessSystemRoll(message)
end

----------------------------------------------------------------------
-- WoW: Forever: the whole name when a /roll line and a raid unit are the same person, else nil.
-- Neither has been seen in a raid: the line may or may not carry the surname, and UnitName may
-- give it joined, in its second slot or not at all (issue #48). With the surname on one side
-- only, the first name decides: a stranger nearby who shares it could roll, and two raiders who
-- share it read as the first one, but a raider's roll going unread is worse.
----------------------------------------------------------------------
function LootMaster:WholeRollerName(roller, name, surname)
    local whole = (surname and surname ~= "") and (name .. " " .. surname) or name
    if whole == roller then return whole end
    if whole:find(" ", 1, true) and roller:find(" ", 1, true) then return nil end
    if whole:match("^%S+") ~= roller:match("^%S+") then return nil end
    return #whole > #roller and whole or roller
end

----------------------------------------------------------------------
-- Parse a CHAT_MSG_SYSTEM /roll line and register it as MS or OS.
--   MS = RandomRoll(1, 100)  |  OS = RandomRoll(1, 99)
-- All other roll ranges are ignored.
----------------------------------------------------------------------
function LootMaster:ProcessSystemRoll(message)
    local args = GuildOS:MatchFormat(message, self.rollFormat)
    if not args or not args[1] then return end
    local roller, roll, low, high = args[1], args[2], args[3], args[4]

    roll = tonumber(roll)
    low  = tonumber(low)
    high = tonumber(high)
    if not roll or not low or not high then return end

    -- Only the two agreed-upon ranges count; ignore all other /roll usage. They are the rule's first
    -- and second answers (MS and OS unless the guild named others, issue #334), and only when that
    -- answer asks for a roll: a bid, or an answer with no roll, has no /roll line.
    local list = GuildOS.LootRule:Responses(self:Rule())
    local response
    if low == 1 and high == ROLL_TOP then
        response = list[1]
    elseif low == 1 and high == ROLL_TOP_SECOND then
        response = list[2]
    end
    if not response or (response.ask or "roll") ~= "roll" then return end

    local cleanName = self:RaidRollerName(roller)
    if not cleanName then return end

    -- Restricted-roll session: only allowed players may roll; ignore everyone else silently
    if self.restrictedRollers and not self.restrictedRollers[strlower(cleanName)] then
        return
    end

    -- An open bid stands (TakeAnswerNow): a /roll for another answer does not take it back either.
    local held = self.rolls[GuildOS:GetPlayerKey(cleanName)]
    if held and held.bid and held.rollType ~= "PASS" and response.key ~= held.rollType
        and GuildOS.LootRule:HasBids(self:Rule()) and not GuildOS.LootRule:BidRules(self:Rule()) then
        return
    end

    -- One roll a player and an item: the first one read or drawn stands. A /roll after it changes the
    -- answer, never the number.
    local kept = self:KeepRoll(cleanName, roll, false)
    -- The note the raider's answer carried stays with the row (the roll line and the answer meet here in
    -- whatever order they come, ADR-0058).
    local note = held and held.rollType == response.key and held.note or nil
    self:RegisterRoll(cleanName, response.key, kept.roll, { drawn = kept.drawn or nil, note = note })
    -- The number read from chat reaches the raiders' popups too (issue #633), a /roll by hand among them.
    self:QueueStanding()
end

----------------------------------------------------------------------
-- The one roll `name` has for the item being rolled for. The first number read from a /roll line or
-- drawn here for a button is kept apart from the row, which every new answer rewrites: a pass, a bid or
-- an answer that asks for no roll in between never buys another draw. `roll` is the number to keep
-- when the player has none yet (nil: only look), `drawn` whether this client drew it.
-- Returns { roll, drawn }, or nil.
----------------------------------------------------------------------
function LootMaster:KeepRoll(name, roll, drawn)
    local loot = self.activeLoot
    if not loot then return nil end
    loot.kept = loot.kept or {}
    local key = GuildOS:GetPlayerKey(name)
    if not loot.kept[key] and roll then loot.kept[key] = { roll = roll, drawn = drawn and true or false } end
    return loot.kept[key]
end

----------------------------------------------------------------------
-- The name a roller or the sender of an answer has in this raid, or nil for somebody outside it: only
-- a raid member's roll or answer counts. `roller` is the name of a /roll line or of an addon
-- message's sender, with or without its realm. Who it is follows SenderRaidIndex's rule (audit R4,
-- issue #48): the whole name, or a first name only when exactly one raider has it, never the first
-- raider who shares it. WoW: Forever's "First-Surname" sender is read as "First Surname" first.
----------------------------------------------------------------------
function LootMaster:RaidRollerName(roller)
    if GuildOS.Compat.IsSecret(roller) or type(roller) ~= "string" or roller == "" then return nil end
    -- Strip realm suffix that may appear in some client versions
    local cleanName = roller:match("^([^%-]+)") or roller
    if self.testMode then return cleanName end
    local whole = GuildOS:SenderName(roller)
    local i = self:SenderRaidIndex(whole)
    local uName, uSecond
    if i then uName, uSecond = GuildOS.Compat.UnitWholeName("raid" .. i) end
    if uName then
        if not GuildOS.Client.has.surnames then return cleanName end
        local surnamed = uSecond and uSecond ~= ""
        return self:WholeRollerName(whole, uName, uSecond) or (surnamed and (uName .. " " .. uSecond) or uName)
    end
    -- Also accept own roll (solo / testMode outside raid)
    local me = GuildOS.Compat.PlayerName()
    if cleanName == me then return cleanName end
    if whole == me then return whole end
    return nil
end

----------------------------------------------------------------------
-- Loot window events
----------------------------------------------------------------------
function LootMaster:OnLootOpened()
    -- ML distribution only works in a group (party or raid).
    -- Never activate in open world (solo).
    if not IsInGroup() and not self.testMode then return end
    if not self:IsMasterLooter() then return end

    self.isMLSession = true
    self.lootWindowOpen = true
    -- A Self-Found master looter cannot trade anything on (issue #788): said once a session, before they bag it.
    local barred = not self.saidSelfFound and GuildOS.SelfFound and GuildOS.SelfFound:Me()
        and self:TradeBar("")
    if barred then
        self.saidSelfFound = true
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. barred)
    end

    -- Respect the "Auto-announce loot when ML opens loot window" toggle.
    -- When off, do not auto-open the master-loot screen; the ML uses normal
    -- looting. Re-enabling the toggle brings the screen back. Read live via
    -- GetCfg() so the active core's setting (and CorePanel edits) apply.
    if self:GetCfg().autoAnnounce == false then return end

    -- Collect Rare+ and BoE items (BoE regardless of quality)
    local numItems = GetNumLootItems()
    local items = {}
    for i = 1, numItems do
        local _, itemName, _, _, quality = GetLootSlotInfo(i)  -- BCC Anniversary: icon, name, count, currencyID, quality, locked, ...
        local link = GetLootSlotLink(i)
        if link then
            local q = quality or 1
            local meetsThreshold = q >= (self.LOOT_THRESHOLD or 3)
            local isBoE = false
            local itemId = tonumber(link:match("item:(%d+)"))
            if itemId then
                local bindType = select(14, GuildOS.Compat.GetItemInfo(itemId))
                isBoE = bindType == 2
            end
            if meetsThreshold or isBoE then
                table.insert(items, {
                    slot    = i,
                    link    = link,
                    name    = itemName,
                    quality = q,
                })
            end
        end
    end

    if #items > 0 then
        self:AnnounceLootList(items)
        GuildOS.LootMaster:ShowLootFrame(items)
    end
end

-- The corpse's items in the raid's chat as the loot master opens it (issue #658): "Loot: [a] [b]", once a
-- corpse (its source GUID, else the set of links), split where a line would pass 255 bytes, never inside a
-- link. It goes the way the countdown does (#640): on WoW: Forever too, unless a `/guildos probe chat` on
-- this build measured its timer line dropped. Nothing else of the corpse is said in chat (issue #638).
LootMaster.LOOT_LIST_MAX = 255
function LootMaster:LootListLines(links)
    local fmt = L["Loot: %s"]
    local room = self.LOOT_LIST_MAX - (#fmt - 2)
    local lines, cur = {}, nil
    for _, link in ipairs(links) do
        if cur and #cur + 1 + #link <= room then
            cur = cur .. " " .. link
        else
            if cur then lines[#lines + 1] = format(fmt, cur) end
            cur = link
        end
    end
    if cur then lines[#lines + 1] = format(fmt, cur) end
    return lines
end

function LootMaster:AnnounceLootList(items)
    if GuildOS.Compat.NeedsClick() and self:TimerChatBlocked() then return end
    local links, key = {}, nil
    for _, it in ipairs(items) do
        links[#links + 1] = it.link
        key = key or GuildOS.Compat.LootSourceGUID(it.slot)
    end
    if #links == 0 then return end
    if not key then
        local sorted = {}
        for i, l in ipairs(links) do sorted[i] = l end
        table.sort(sorted)
        key = table.concat(sorted, "")
    end
    self.lootListSaid = self.lootListSaid or {}
    if self.lootListSaid[key] then return end
    self.lootListSaid[key] = true
    for _, line in ipairs(self:LootListLines(links)) do self:SafeSendChat(line, "RAID") end
end

function LootMaster:OnLootClosed()
    self.isMLSession = false
    self.lootWindowOpen = false

    -- If there is a pending loot session (roll in progress or ended but not yet
    -- awarded), warn the ML and keep activeLoot intact so Award/DE still work
    -- via the trade path (lootWindowOpen=false → QueueForTrade).
    -- L2: the slot can no longer clear: the item's delivery is unknown. Nothing was recorded.
    local p = self.pendingGive
    if p then
        self.pendingGive = nil
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. string.format(L["The loot window closed before %s was confirmed delivered to %s. Nothing was recorded: award it again if they did not get it."],
            p.link or "?", p.player or "?"))
        local f = self.rollFrame
        if f then
            f.goNext = nil
            f:Say("")
            self:RefreshRollFrame()
        end
        return
    end
    if self.activeLoot and not self.activeLoot.delivered then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Loot window closed before delivery - use the roll frame to deliver the item via trade."]
            .. " " .. self:ReopenHint())
    end
end

----------------------------------------------------------------------
-- Reopening the loot table (Discord 1575506871723364392): closed by mistake while an item was still to give,
-- /gos lm or a click on the chat line's link brings it back as it was, the item picked kept.
----------------------------------------------------------------------
-- Whether the boss's items still hold one not given: a roll on, or ended and not delivered, or an item queued.
function LootMaster:HasUndelivered()
    if not self:IsModuleEnabled() then return false end
    if self.activeLoot and not self.activeLoot.delivered then return true end
    for _, item in ipairs(self.lootItems or {}) do
        local state = self:ItemState(item)
        if state == "queued" or state == "rolling" or state == "ended" then return true end
    end
    return false
end

-- Shows the table again when there is something left to give. True when it did.
function LootMaster:Reopen()
    if not self:HasUndelivered() then return false end
    showTable(self)
    return true
end

-- The chat line's link: a click reopens the table, or says there is nothing left to give.
function LootMaster:RegisterChatLink()
    GuildOS:OnChatLink("lm", function()
        if not LootMaster:Reopen() then GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Nothing left to give: the loot table stays closed."]) end
    end)
end

-- What to click or type to reopen it: the link where the client has Guild OS's chat links, else the command.
function LootMaster:ReopenHint()
    return GuildOS:ChatLink("lm", L["Reopen the loot table"]) or L["/gos lm reopens the loot table."]
end

----------------------------------------------------------------------
-- Check if current player has itemId on their native wishlist.
-- Reads from the per-char wishlists table (GuildOS.db.wishlists[charKey]),
-- NOT from the legacy flat myWishlist key which is nil'd out on migration.
----------------------------------------------------------------------
function LootMaster:PlayerHasItemOnWishlist(itemId)
    if not GuildOS.Wishlist then return false end
    local list = GuildOS.Wishlist:GetMyList()
    for _, entry in ipairs(list) do
        if entry.itemId == itemId then return true end
    end
    return false
end

----------------------------------------------------------------------
-- Resolve wishlist council for an item: returns sorted list of interested
-- raiders currently in raid, or nil if no wishlist data.
-- Each entry: { name, class, type ("wishlist"), order }
----------------------------------------------------------------------
function LootMaster:ResolveWishlistCouncil(itemId)
    if not GuildOS.Wishlist or not itemId or itemId == 0 then return nil end

    local interest = GuildOS.Wishlist:GetItemInterest(itemId)
    if not interest or #interest == 0 then return nil end

    -- Build set of players currently in raid (on WoW: Forever by the whole name, GroupNameMap)
    local inRaid, wholes = GuildOS:GroupNameMap("raid", GetNumGroupMembers())
    -- In testMode, treat the current player as in raid so council logic is testable
    if self.testMode then
        local myName = GuildOS.Compat.PlayerName()
        if myName then
            inRaid[strlower(myName)] = select(2, UnitClass("player")) or "UNKNOWN"
        end
    end

    -- Filter to only raiders present
    local candidates = {}
    for _, entry in ipairs(interest) do
        if inRaid[strlower(entry.name)] then
            table.insert(candidates, {
                name        = wholes[strlower(entry.name)] or entry.name,   -- the raider's whole name
                class       = inRaid[strlower(entry.name)],
                wishlistType = "wishlist",
                order       = entry.order or 999,
            })
        end
    end

    return (#candidates > 0) and candidates or nil
end

----------------------------------------------------------------------
-- The officers' prio list of an item in force: the site's while its raid's night lasts (a whole-table
-- swap, never copied into db.lootPrios), else the game's. The second value says it came from the site,
-- where tied people share a place; the game's places are positions.
----------------------------------------------------------------------
function LootMaster:PrioListFor(itemId)
    if not itemId then return nil end
    local site = GuildOS.SiteLoot and GuildOS.SiteLoot:Prios()
    if site then return site[itemId], true end
    return GuildOS.db and GuildOS.db.lootPrios and GuildOS.db.lootPrios[itemId], false
end

-- Whether the site hides tonight's soft reserve sheet from the raiders: then no line in the raid's chat
-- may say who reserved, or that anybody did.
function LootMaster:SheetHidden()
    local S = GuildOS.SoftRes
    return S ~= nil and S.Hidden ~= nil and S:Hidden() or false
end

-- Whether tonight's priorities are the site's and kept from the raid (R21): the holder core has not opened them
-- to its members, so no line of the raid's chat names a place of them; the loot master reads them in a local
-- line instead. The game's own priorities, and the site's open ones, are said as they always were.
function LootMaster:PriosHidden()
    local S = GuildOS.SiteLoot
    return S ~= nil and S:Prios() ~= nil and S:PriosHidden()
end

-- A line about a prio place: to the raid as ever, or, while tonight's priorities are hidden, to the loot
-- master alone.
function LootMaster:SayPrio(msg, channel, auto)
    if self:PriosHidden() then
        GuildOS:Print("|cff888888[" .. L["only you"] .. "]|r " .. msg)
    elseif auto then
        self:SafeSendChatAuto(msg, channel)
    else
        self:SafeSendChat(msg, channel)
    end
end

-- Every item's prio list in force, for the screens that list them all: the site's while its raid's
-- night lasts, else the game's. The second value says it is the site's (places, not positions).
function LootMaster:AllPrios()
    local site = GuildOS.SiteLoot and GuildOS.SiteLoot:Prios()
    if site then return site, true end
    return (GuildOS.db and GuildOS.db.lootPrios) or {}, false
end

----------------------------------------------------------------------
-- Resolve officer prio list for an item: returns ordered list of entries
-- currently in raid, in prio order. Returns nil if no prio data.
----------------------------------------------------------------------
function LootMaster:ResolvePrioList(itemId)
    local prioList = self:PrioListFor(itemId)
    if not prioList or #prioList == 0 then return nil end

    -- Build set of players currently in raid (on WoW: Forever by the whole name, GroupNameMap)
    local inRaid, wholes = GuildOS:GroupNameMap("raid", GetNumGroupMembers())
    if self.testMode then
        local myName = GuildOS.Compat.PlayerName()
        if myName then inRaid[strlower(myName)] = true end
    end

    -- Return only prio entries for raiders present, in order
    local result = {}
    for _, entry in ipairs(prioList) do
        local whole = wholes[strlower(entry.name or "")]
        if inRaid[strlower(entry.name or "")] then
            -- Under the raider's whole name (a list kept by first name on WoW: Forever), the list left as it is.
            if whole and whole ~= entry.name then
                local copy = {}
                for k, v in pairs(entry) do copy[k] = v end
                copy.name = whole
                entry = copy
            end
            table.insert(result, entry)
        end
    end
    return #result > 0 and result or nil
end

----------------------------------------------------------------------
-- The roll's timers. Each one is its roll's alone: it is cancelled when the roll ends, is cancelled,
-- is awarded or gives way to another item, and its closure checks the roll it was started for, so one
-- that fires late never ends, or counts down, the item that came after.
----------------------------------------------------------------------
function LootMaster:StartRollTimer(duration)
    if self.rollTimer then self.rollTimer:Cancel() end
    local sid = self.activeLoot and self.activeLoot.sid
    self.rollTimer = C_Timer.NewTimer(duration, function()
        local loot = LootMaster.activeLoot
        if not (loot and loot.sid == sid and not loot.ended) then return end
        -- An answer still waiting for its /roll line (ADR-0058): a few seconds more for lines in flight.
        if LootMaster:WaitingRolls() and not loot.grace then
            loot.grace = true
            LootMaster.rollTimer = C_Timer.NewTimer(ROLL_GRACE, function()
                local now = LootMaster.activeLoot
                if now and now.sid == sid and not now.ended then LootMaster:EndRolling() end
            end)
            return
        end
        LootMaster:EndRolling()
    end)
end

-- More time for the roll that is open (issue #722): its end, its timer, the countdown in the raid's chat and every
-- raider's popup (TIME). A client from before ignores the message: its popup closes at the old time and a /roll
-- still counts until the new one. Returns the seconds left now, or nil with no roll open.
LootMaster.MORE_TIME = 10
function LootMaster:ExtendRoll(secs)
    local loot = self.activeLoot
    if not (loot and loot.sid and loot.endTime and not loot.ended and not loot.delivered and self.rollTimer) then return nil end
    local LR = GuildOS.LootRule
    local before = math.max(0, loot.endTime - GetServerTime())
    local left = math.min(LR.TIME_MAX, before + (tonumber(secs) or self.MORE_TIME))
    loot.rollTime = math.min(LR.TIME_MAX, (loot.rollTime or before) + (left - before))
    loot.endTime = GetServerTime() + left
    loot.grace = nil
    self:StartRollTimer(left)
    self:ScheduleCountdownWarnings(left)
    self:SafeSendAddon(LootMaster.PREFIX, string.format("TIME|%s|%d", loot.sid, left), "RAID")
    if self.heard and self.heard.mine and self.heard.sid == loot.sid then self:PopupMoreTime(left) end
    return left
end

-- The loot master gave the roll more time: only the roll this client is answering, from its own loot master.
function LootMaster:OnTimeMessage(rest, sender)
    local sid, left = tostring(rest or ""):match("^(%x+)|(%d+)$")
    left = tonumber(left)
    local heard = self.heard
    if not (heard and not heard.mine and sid and heard.sid == sid and heard.sender == sender) then return end
    if not left or left < 1 or left > GuildOS.LootRule.TIME_MAX then return end
    self:PopupMoreTime(left)
end

-- The answers that wait for their /roll line (ADR-0058): their names, in no order; nil with none.
function LootMaster:WaitingRolls()
    local out
    for _, r in pairs(self.rolls or {}) do
        if r.waiting and r.rollType ~= "PASS" then
            out = out or {}
            out[#out + 1] = r.name
        end
    end
    return out
end

function LootMaster:StopRollTimer()
    if self.rollTimer then
        self.rollTimer:Cancel()
        self.rollTimer = nil
    end
end

-- The roll in progress gives way, with no line to the raid: no timer of it, no /roll line and no
-- council's vote outlives it.
function LootMaster:DropRoll()
    self:StopListeningForRolls()
    self:StopRollTimer()
    local loot = self.activeLoot
    if loot and loot.council and loot.council.open and GuildOS.LootCouncil then
        GuildOS.LootCouncil:Close("cancel")
    end
end

-- The item whose roll is open now (answers still being taken, or its council voting), or nil: the
-- loot window opens no other roll over it.
function LootMaster:OpenRoll()
    local loot = self.activeLoot
    if not loot or loot.delivered then return nil end
    if loot.council and loot.council.open then return loot.link or "?" end
    if loot.sid and not loot.ended and (self.rollTimer or self.listeningForRolls) then return loot.link or "?" end
    return nil
end

----------------------------------------------------------------------
-- Announce an item for rolling.
-- Priority logic (always active, regardless of WISHLIST_ONLY_MODE):
--   ≥ 2 players tied at top wishlist position in raid → restricted roll (only they roll)
--   1 clear winner + WISHLIST_ONLY_MODE          → AutoCouncilAward (direct award prompt)
--   otherwise                                 → open MS/OS roll for all
----------------------------------------------------------------------
-- `inBags`: rolled by a click on it in the bags, where its equal copies are counted (issue #772).
function LootMaster:AnnounceItem(itemLink, lootSlot, inBags)
    if not IsInRaid() and not self.testMode then
        GuildOS:Print(L["You must be in a raid to announce loot."])
        return
    end
    if self:RefuseWhileGiving() then return end

    -- The item before is over, whatever state it was left in: its timer (which used to run out on the
    -- next item and, with nobody asking for that one yet, send it to the disenchanter), its /roll
    -- lines, and its council's vote, whose windows the raiders' clients close on hearing so.
    self:DropRoll()

    -- Clear previous session
    self.rolls             = {}
    self.restrictedRollers = nil
    -- The rule and the loot system in force now are this item's until it is given (issue #338).
    self.activeLoot = nil
    local rule = GuildOS.LootRule:Active()
    local system = (GuildOS.GetLootSystem and GuildOS:GetLootSystem()) or "rolls"
    self.activeLoot = {
        link      = itemLink,
        slot      = lootSlot,
        startTime = GetServerTime(),
        endTime   = GetServerTime() + self:TimeFor(rule),
        rollTime  = self:TimeFor(rule),
        sid       = self:NewSessionId(),
        rule      = rule,
        system    = system,
        core      = self:ActiveCore(),          -- whose accounts and award log this item is given in
        pool      = self:LootPool(),            -- and whose pool those accounts are, kept (#352)
        ruleAt    = GuildOS.LootRule:Stamp(),   -- for the award's record (issue #336)
    }

    local itemId = tonumber(itemLink:match("item:(%d+)"))
    self.activeLoot.itemId = itemId
    self.activeLoot.inBags = inBags or nil   -- goes by trade, so never to a Self-Found winner (issue #788)
    self.activeLoot.copies = self:CopiesFor(itemLink, lootSlot, inBags)
    self:WarnNotOfficer(rule, system)

    -- The guild's chosen loot system (Settings) decides the default flow:
    -- "wishlist" forces wishlist auto-council; "dkp"/"rolls" open a roll
    -- (DKP just changes how the roll frame ranks and what award charges).
    -- An item that follows another rule (issue #335): a fixed destination has no roll at all, and an
    -- exception that swaps blocks is the rule this item is announced and decided by.
    local item = self:ItemFacts(itemLink, lootSlot)
    local played, exception = GuildOS.LootRule:ForItem(rule, item)
    self.activeLoot.item, self.activeLoot.baseRule = item, rule
    -- An item the client has not read yet (GetItemInfo answers nothing until the server does) has no
    -- quality, class or binding to tell its category by. A rule with an exception for a category then
    -- cannot say whether this item is one: it is played by the general rule, and both the loot master
    -- and the raid are told so. Never guessed: an item is not sent to the bank on a maybe.
    if not exception and item.quality == nil and GuildOS.LootRule:NeedsItemInfo(rule) then
        self.activeLoot.unread = true
        GuildOS:Print("|cffFFAA00" .. itemLink .. L["  -  item details not loaded yet: the general rule applies"] .. "|r")
    end
    if exception and exception.to then
        self:SendToDestination(exception, itemLink, lootSlot, itemId)
        return
    end
    -- A rule that keeps a queue (Suicide Kings, issue #337): whoever of the raid it never saw joins it
    -- before anybody answers, so every place is known when the answers come.
    self:JoinQueues(played)
    if exception then
        self.activeLoot.rule, self.activeLoot.exception = played, exception
        self.activeLoot.rollTime = self:TimeFor(played)
        self.activeLoot.endTime = GetServerTime() + self.activeLoot.rollTime
        self:DoNormalAnnounce(itemLink, lootSlot, itemId, nil, nil)
        return
    end

    -- The raid night's own rule (the site's, guildos-web#516) says the whole order: it opens its roll
    -- for everyone, with none of the shortcuts the loot systems of before take by the wishlist.
    if GuildOS.LootRule.Night and GuildOS.LootRule:Night() == rule then
        self.activeLoot.night = true
        self:DoNormalAnnounce(itemLink, lootSlot, itemId, nil, nil)
        return
    end
    -- So does a rule with a council, a queue, a bonus account or a summed score (issues #336, #337):
    -- every candidate is read, so nobody is left out of the roll by a place on the wishlist.
    if GuildOS.LootRule:PlaysWhole(rule) then
        self:DoNormalAnnounce(itemLink, lootSlot, itemId, nil, nil)
        return
    end

    local lootSystem = system
    local wishlistOnly = self.WISHLIST_ONLY_MODE or lootSystem == "wishlist"

    -- Check officer prios first — they override wishlist council
    if itemId and itemId > 0 then
        local prioList = self:ResolvePrioList(itemId)
        if prioList then
            local topPrio = prioList[1]
            -- The site's priorities can tie (same rank); the game's list is in positions and never does.
            -- A tie at the top is for those people to roll, not a direct award to whoever sorts first.
            local _, fromSite = self:PrioListFor(itemId)
            local tied = {}
            if fromSite then
                for _, e in ipairs(prioList) do
                    if e.order == topPrio.order then tied[#tied + 1] = e end
                end
            end
            if wishlistOnly and #tied >= 2 then
                self:StartRestrictedRoll(tied, prioList, itemLink, lootSlot, itemId, "prio")
            elseif wishlistOnly then
                -- Direct award prompt for top prio player
                local council = self:ResolveWishlistCouncil(itemId) or {}
                self:AnnounceSoftReserves(itemId)
                self:AutoCouncilAward(
                    { name = topPrio.name, class = topPrio.class or "UNKNOWN", order = 1, isPrio = true },
                    itemLink, lootSlot, council)
            else
                -- Open roll but announce prio info (DoNormalAnnounce calls AnnounceSoftReserves). A tie
                -- at the top names every one of the tied.
                local who = topPrio
                if #tied >= 2 then
                    local names = {}
                    for _, e in ipairs(tied) do names[#names + 1] = e.name end
                    who = { names = names, tied = true }
                end
                self:DoNormalAnnounce(itemLink, lootSlot, itemId, nil, who)
            end
            return
        end
    end

    -- No officer prio — check wishlist interest for tied top entries currently in raid
    if itemId and itemId > 0 then
        local council = self:ResolveWishlistCouncil(itemId)
        if council then
            local top  = council[1]
            local tied = {}
            for _, c in ipairs(council) do
                if c.order == top.order then
                    table.insert(tied, c)
                end
            end

            if #tied >= 2 then
                -- Tie at top of wishlist: only those players roll
                self:StartRestrictedRoll(tied, council, itemLink, lootSlot, itemId)
                return
            elseif #tied == 1 and wishlistOnly then
                -- Single top entry + wishlist-only mode: prompt ML for direct award
                self:AnnounceSoftReserves(itemId)
                self:AutoCouncilAward(top, itemLink, lootSlot, council)
                return
            end
            -- Single top entry but WISHLIST_ONLY_MODE off: open roll, mention winner
            self:DoNormalAnnounce(itemLink, lootSlot, itemId, top, nil)
            return
        end
    end

    -- No wishlist data for this item: open roll for all
    self:DoNormalAnnounce(itemLink, lootSlot, itemId, nil, nil)
end

----------------------------------------------------------------------
-- Normal announce — open MS/OS roll for everyone in the raid.
-- topEntry (optional): wishlist entry of the single top player.
-- prioEntry (optional): officer prio entry of the top prio player.
-- One of these is used to post an info line about who has priority.
----------------------------------------------------------------------
function LootMaster:DoNormalAnnounce(itemLink, _lootSlot, itemId, topEntry, prioEntry)
    local duration = self:RollTime()
    -- Main announce (DKP mode rolls register interest; the ML awards by standings)
    self:SafeSendChat(self:AnnounceLine(itemLink), "RAID_WARNING")
    -- An item that follows an exception says which one (issue #335), to the loot master (#638).
    local exception = self.activeLoot and self.activeLoot.exception
    if exception then
        self:MLNote(itemLink .. string.format(L["  -  exception: %s"], GuildOS.LootRule:ExceptionLabel(exception)))
    end
    if self.activeLoot and self.activeLoot.unread then
        self:MLNote(itemLink .. L["  -  item details not loaded yet: the general rule applies"])
    end

    -- Post priority info note
    if prioEntry then
        local fmt = prioEntry.tied and L["[Priority] %s are tied at official prio #1 - roll open to everyone"]
            or L["[Priority] %s has official prio #1 - roll open to everyone"]
        local who = prioEntry.names and self:FitNames(prioEntry.names, 250 - #format(fmt, "")) or prioEntry.name
        local infoMsg = format(fmt, who)
        self:MLNote(infoMsg)
    elseif topEntry then
        local infoMsg = format(L["[Priority] %s (#%d on wishlist) - roll open to everyone"],
            topEntry.name, topEntry.order)
        self:MLNote(infoMsg)
    end

    self:AnnounceSoftReserves(itemId)

    -- Send addon message so GuildOS users get the roll popup: the rule's buttons first (issue #334),
    -- which a client from before ignores, then the announce every client reads.
    self:SendAsk(duration)
    local payload = format("ANNOUNCE|%s|%d|%d|0", itemLink, duration, itemId or 0)
    self:SafeSendAddon(LootMaster.PREFIX, payload, "RAID")
    -- The loot master may want the item too: the same popup as every raider (issue #633).
    self:ShowMyPopup(itemLink, duration, itemId)

    -- Start capturing /roll results from CHAT_MSG_SYSTEM
    self:StartListeningForRolls()

    -- Start countdown timer
    self:StartRollTimer(duration)
    self:ScheduleCountdownWarnings()

    -- Update UI — always open/refresh the ML roll frame
    self:ShowRollFrame()

    GuildOS:Print(L["Loot announced: "] .. itemLink .. " (" .. duration .. "s)")
    -- What the item costs in GP, for the loot master (#672): the chat stays the item alone (#638).
    if GuildOS.Points and GuildOS.Points.GetDB and GuildOS.Points:GetDB() and self:System() == "epgp" then
        local gp = GuildOS.Points:PriceOf(itemLink, "epgp")
        if gp and gp > 0 then self:MLNote(format(L["%s costs %d GP (main spec)."], itemLink, gp)) end
    end
end

----------------------------------------------------------------------
-- The raid warning that opens a roll (issue #638): the item alone. How it is decided, and every answer, are in
-- each raider's GuildOS popup; whoever has none rolls with /roll as ever.
----------------------------------------------------------------------
function LootMaster:AnnounceLine(itemLink)
    return format(L["Roll: %s"], self:TimesText(itemLink))
end

----------------------------------------------------------------------
-- Equal items in one roll (issue #772): a boss that drops the same piece twice is rolled once, and the first
-- N of the rule's order win one each. The roll (`activeLoot`) keeps `copies`, how many it is for, and `given`,
-- { { award, row }, ... }, what of it went out; the answers stay until the last copy has gone.
----------------------------------------------------------------------
LootMaster.COPIES_MAX = 5

-- How many copies of `link` wait to be given: on the open corpse, in the bags (`inBags`), or on the loot
-- table's list when its corpse is closed. 1 at least.
function LootMaster:CountCopies(link, slot, inBags)
    local n = 0
    if inBags then
        n = self:CopiesInBags(link)
    else
        if self.lootWindowOpen and slot and GetLootSlotLink then
            for i = 1, (GetNumLootItems and GetNumLootItems() or 0) do
                if GetLootSlotLink(i) == link then n = n + 1 end
            end
        end
        if n == 0 then
            for _, item in ipairs(self.lootItems or {}) do
                if item.link == link and self:ItemState(item) ~= "awarded" then n = n + 1 end
            end
        end
    end
    return math.max(1, math.min(self.COPIES_MAX, n))
end

-- How many of them one roll gives. A council votes for one winner, so its rule gives one at a time.
function LootMaster:CopiesFor(link, slot, inBags)
    local LR = GuildOS.LootRule
    local rule = LR:Active()
    if LR:Council(LR:ForItem(rule, self:ItemFacts(link, slot)) or rule) then return 1 end
    return self:CountCopies(link, slot, inBags)
end

-- The copies of the roll at hand not given yet.
function LootMaster:CopiesLeft()
    local loot = self.activeLoot
    return loot and math.max(1, (loot.copies or 1) - #(loot.given or {})) or 1
end

-- "2x [item]" while the roll is for more than one.
function LootMaster:TimesText(text, n)
    n = n or self:CopiesLeft()
    return n > 1 and string.format("%dx %s", n, text) or text
end

-- The answers still in the running, in the rule's order: no pass, nobody who got a copy already.
function LootMaster:StillAsking(rule)
    local out = {}
    for _, r in pairs(self.rolls or {}) do
        if r.rollType ~= "PASS" and not r.given then out[#out + 1] = r end
    end
    GuildOS.LootRule:Sort(out, rule or self:Rule())
    return out
end

-- Whom `playerName` beat (issue #772): every answer but those of the others who win a copy too, given or to
-- be given. What a price or a contested win reads: two winners never beat each other.
function LootMaster:Beaten(playerName, rule)
    local winning, seats = {}, self:CopiesLeft() - 1
    for _, r in ipairs(self:StillAsking(rule)) do
        if seats > 0 and r.name ~= playerName then winning[r], seats = true, seats - 1 end
    end
    local out = {}
    for _, r in pairs(self.rolls or {}) do
        if not winning[r] and (not r.given or r.name == playerName) then out[#out + 1] = r end
    end
    return out, winning
end

-- A copy went out. True while the roll goes on: copies are left and so are people who asked. With nobody left
-- the roll is over, and what remains waits on the table as any item.
function LootMaster:CopyGiven(award, row)
    local loot = self.activeLoot
    loot.given = loot.given or {}
    loot.given[#loot.given + 1] = { award = award, row = row }
    if row then row.given = true end
    return #loot.given < (loot.copies or 1) and #self:StillAsking() > 0
end

-- An award of the roll at hand was undone: its copy and its winner are back in it.
function LootMaster:CopyBack(award)
    for i, g in ipairs(self.activeLoot and self.activeLoot.given or {}) do
        if g.award == award then
            if g.row then g.row.given = nil end
            table.remove(self.activeLoot.given, i)
            return
        end
    end
end

-- Text a row carries: none of the message's own separators, no colour codes, cut on a whole character.
local function standText(s, max)
    max = max or 48
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[|~%^]", "")
    if #s > max then s = s:sub(1, max):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") end
    return s
end
LootMaster._StandText = standText

-- The raider's side: the order of the rule the roll announced next is played by, and whose it is (issue #778). It
-- is only read aloud in the popup. A client from before does not know it and describes its own rule.
function LootMaster:OnRuleMessage(rest, sender)
    if self:IsMasterLooter() or not self:IsFromMasterLooter(sender) then return end
    local sid, core, text = rest:match("^(%x+)|([^|]*)|(.+)$")
    if not sid or #sid > 8 or #core > 48 then return end
    local rule = GuildOS.LootRule:DecodeOrder(text)
    self.pendingRule = rule and { sid = sid, core = core, rule = rule } or nil
end

-- The end of a roll the roll itself did not decide: what did, in the loot master's words, as a row's reason is.
function LootMaster:OnWhyMessage(rest, sender, mine)
    local heard = self.heard
    if not heard then return end
    if heard.mine then
        if not mine then return end
    elseif sender ~= heard.sender or not self:IsFromMasterLooter(sender) then
        return
    end
    local sid, text = rest:match("^(%x+)|(.+)$")
    if sid and sid == heard.sid then heard.decided = standText(text, WHY_MAX) end
end

-- The raider's side: how many copies the roll announced next is for (COPIES), and who won them (WINNERS). A
-- client from before reads neither: its popup asks as ever and names the first winner.
function LootMaster:OnCopiesMessage(rest, sender)
    if self:IsMasterLooter() or not self:IsFromMasterLooter(sender) then return end
    local sid, n = rest:match("^(%x+)|(%d)$")
    n = tonumber(n)
    if sid and #sid <= 8 and n >= 2 and n <= self.COPIES_MAX then self.pendingCopies = { sid = sid, n = n } end
end

function LootMaster:OnWinnersMessage(rest, sender, mine)
    local heard = self.heard
    if not heard then return end
    if heard.mine then
        if not mine then return end
    elseif sender ~= heard.sender or not self:IsFromMasterLooter(sender) then
        return
    end
    local sid, names = rest:match("^(%x+)|(.+)$")
    if not sid or sid ~= heard.sid then return end
    heard.winners = {}
    for name in names:gmatch("[^|]+") do
        if #heard.winners < self.COPIES_MAX and #name <= 48 then heard.winners[#heard.winners + 1] = name end
    end
end

-- Whoever of the raid a queue of `rule` does not hold joins it, where the account says newcomers go.
function LootMaster:JoinQueues(rule)
    local P = GuildOS.Points
    if not (P and P.GetDB and P:GetDB()) then return end
    local queues = GuildOS.LootRule:Queues(rule)
    if #queues == 0 then return end
    local keys = P:RaidKeys()
    for _, q in ipairs(queues) do P:QueueJoin(q.key, keys, q.newcomer) end
end

-- A short name for the roll being opened: an answer names it, so one that comes late for the item
-- before is not read as one for this.
function LootMaster:NewSessionId()
    self.sessionSeq = ((self.sessionSeq or 0) + 1) % 16
    return string.format("%X", (GetServerTime() % 0x10000) * 16 + self.sessionSeq)
end

-- The loot master's own popup (issue #633): the raiders' one, on the rule this client sent them, its
-- answers entered here (SendAnswer) and its list read from what this client sends (SendEcho).
function LootMaster:ShowMyPopup(itemLink, duration, itemId)
    local loot = self.activeLoot
    -- Not in Settings' loot test, whose own popup it would close (its OnHide ends the test).
    if not (loot and loot.sid) or self.testMode or not (GuildOS.UI and GuildOS.UI.CreateButton) then return end
    local LR = GuildOS.LootRule
    local spec = LR:Decode(LR:Encode(self:Rule(), duration))
    if not spec then return end
    self.heard = { sender = "", sid = loot.sid, spec = spec, link = itemLink, mlDraws = loot.mlDraws, mine = true, copies = loot.copies,
        told = { core = loot.core or "", rule = self:Rule() } }
    self:ShowRollPopup(itemLink, duration, itemId, spec)
end

-- The rule's buttons, to the raiders' popups (issue #334).
function LootMaster:SendAsk(duration)
    local loot = self.activeLoot
    if not loot then return end
    loot.sid = loot.sid or self:NewSessionId()
    loot.mlDraws = self:MlDraws()
    if loot.mlDraws then self:SafeSendAddon(LootMaster.PREFIX, "DRAW|" .. loot.sid, "RAID") end
    if (loot.copies or 1) > 1 then
        self:SafeSendAddon(LootMaster.PREFIX, string.format("COPIES|%s|%d", loot.sid, loot.copies), "RAID")
    end
    self:SafeSendAddon(LootMaster.PREFIX, "ASK|" .. loot.sid .. "|" .. GuildOS.LootRule:Encode(self:Rule(), duration), "RAID")
    -- How it is decided and whose rule it is (issue #778): a raider's own copy of the rule may be another one.
    local head = string.format("RULE|%s|%s|", loot.sid, standText(loot.core, 40))
    local order = GuildOS.LootRule:EncodeOrder(self:Rule(), 250 - #head)
    if order then self:SafeSendAddon(LootMaster.PREFIX, head .. order, "RAID") end
end

----------------------------------------------------------------------
-- Auto-Council: single clear wishlist winner - award directly
----------------------------------------------------------------------
function LootMaster:AutoCouncilAward(winner, itemLink, lootSlot, allCandidates)
    local orderStr
    if winner.isPrio then
        orderStr = L["Official Prio #1"]
    else
        orderStr = string.format(L["wishlist #%d"], winner.order)
    end

    -- Announce in raid. Hidden priorities (R21): the raid hears who, never the prio place that decided it, and
    -- the loot master reads the whole line.
    local line = string.format(L["[Wishlist] %s goes to %s (%s) - awaiting ML confirmation"], itemLink, winner.name, orderStr)
    self:MLNote(line)

    -- Show council result popup for ML to confirm
    self:ShowCouncilResultFrame(winner, itemLink, lootSlot, allCandidates)
end

----------------------------------------------------------------------
-- Restricted roll: only the tied top-priority players may roll.
-- Rolls from anyone else are silently ignored by ProcessSystemRoll.
----------------------------------------------------------------------
----------------------------------------------------------------------
-- Post a "[SR] Soft reserved by: ..." line to raid if any in-raid
-- players have this item on their soft reserve list.
-- Safe to call even when SoftRes is nil or has no imported data.
----------------------------------------------------------------------
function LootMaster:AnnounceSoftReserves(itemId)
    if not GuildOS.SoftRes or not itemId or itemId == 0 then return end
    local srList = GuildOS.SoftRes:GetInRaidReserves(itemId)
    if #srList == 0 then return end
    -- A sheet the site hides from the raiders is not read out to them: only the master looter is told.
    if self:SheetHidden() then
        GuildOS:Print(L["The soft reserve sheet is hidden: nothing was said in chat."])
        return
    end
    local names = {}
    for _, e in ipairs(srList) do names[#names+1] = e.name end
    self:MLNote(format(L["[SR] Soft reserved by: %s"], table.concat(names, ", ")))
end

function LootMaster:StartRestrictedRoll(tied, _allCandidates, itemLink, _lootSlot, itemId, kind)
    -- Build restricted set (lowercase names for fast lookup)
    self.restrictedRollers = {}
    local names = {}
    for _, c in ipairs(tied) do
        self.restrictedRollers[strlower(c.name)] = true
        table.insert(names, c.name)
    end
    local nameStr = table.concat(names, ", ")

    -- Announce in RAID_WARNING — only listed players should roll
    local duration = self:RollTime()
    -- Up to forty people can tie: the names are cut to what a chat line holds.
    -- The item and who may roll it (issue #638), never the prio or wishlist place that made them tie: the loot
    -- master's own line below says which.
    local onlyFmt = L["Roll: %s - only %s"]
    local what = self:TimesText(itemLink)
    local shown = self:FitNames(names, 250 - #string.format(onlyFmt, what, ""))
    self:SafeSendChat(string.format(onlyFmt, what, shown), "RAID_WARNING")
    self:AnnounceSoftReserves(itemId or (self.activeLoot and self.activeLoot.itemId))

    -- Addon comm: show popup to GuildOS users who have the item on their wishlist
    itemId = itemId or (self.activeLoot and self.activeLoot.itemId) or 0
    self:SendAsk(duration)
    local payload = string.format("ANNOUNCE|%s|%d|%d|1", itemLink, duration, itemId)
    self:SafeSendAddon(LootMaster.PREFIX, payload, "RAID")

    -- Start capturing /roll (restricted list enforced in ProcessSystemRoll)
    self:StartListeningForRolls()

    -- Timer
    self:StartRollTimer(duration)
    self:ScheduleCountdownWarnings()

    -- Show roll tracker for ML
    self:ShowRollFrame()

    GuildOS:Print(string.format(kind == "prio" and L["|cffFFD700Prio tie|r [prio #%d]: %s - only they may roll (%ds)"] or L["|cffFFD700Wishlist tie|r [wishlist #%d]: %s - only they may roll (%ds)"], tied[1].order, nameStr, duration))
end

----------------------------------------------------------------------
-- Kept for compatibility: delegates to StartRestrictedRoll
----------------------------------------------------------------------
function LootMaster:AutoCouncilRoll(tied, itemLink, lootSlot, allCandidates)
    local itemId = self.activeLoot and self.activeLoot.itemId or 0
    self:StartRestrictedRoll(tied, allCandidates, itemLink, lootSlot, itemId)
end

----------------------------------------------------------------------
-- Council result frame: ML confirms or overrides auto-award
----------------------------------------------------------------------
function LootMaster:ShowCouncilResultFrame(winner, itemLink, lootSlot, allCandidates)
    local C = GuildOS.Colors
    local UI = GuildOS.UI

    if self.councilFrame then self.councilFrame:Hide() end

    local numRows = allCandidates and #allCandidates or 0
    local f = CreateFrame("Frame", "GuildOSCouncilFrame", UIParent, "BackdropTemplate")
    f:SetSize(460, 110 + numRows * 22)
    f:SetPoint("CENTER")
    f:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = GuildOS.UI:Edge(f),
    })
    f:SetBackdropColor(0.058, 0.058, 0.075, 0.98)
    f:SetBackdropBorderColor(C.border.r, C.border.g, C.border.b, C.border.a)
    UI:StylePopup(f)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    -- Title, in the text colour: gold is the selection's (#371).
    local title = UI:CreateTitle(f, L["Wishlist Council"], 13)
    title:SetPoint("TOP", 0, -8)

    -- Item
    local itemText = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(itemText, 12)
    itemText:SetPoint("TOP", 0, -26)
    itemText:SetText(itemLink or L["Unknown Item"])

    -- Winner line
    local CLASS_COLORS = RAID_CLASS_COLORS
    local cc = CLASS_COLORS[winner.class] or { r = 0.8, g = 0.8, b = 0.8 }
    local winText = f:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(winText, 11)
    winText:SetPoint("TOP", 0, -44)
    -- The winner in their class colour, the reason as plain text: no marker, no gold (#371).
    local winLabel = winner.isPrio
        and L["Official Prio #1"]
        or  string.format(L["wishlist #%d"], winner.order)
    winText:SetText(string.format("|cff%02x%02x%02x%s|r - %s",
        cc.r * 255, cc.g * 255, cc.b * 255,
        winner.name, winLabel))

    -- Separator
    local sep = f:CreateTexture(nil, "ARTWORK")
    sep:SetTexture("Interface\\Buttons\\WHITE8x8")
    GuildOS.UI:Hairline(sep, "Height")
    sep:SetPoint("TOPLEFT", 10, -60)
    sep:SetPoint("TOPRIGHT", -10, -60)
    sep:SetVertexColor(C.border.r, C.border.g, C.border.b, 0.4)

    -- Full priority list
    local yOff = -66
    if allCandidates then
        for _, c in ipairs(allCandidates) do
            local ccc = CLASS_COLORS[c.class] or { r = 0.8, g = 0.8, b = 0.8 }
            local ctx = LootMaster:GetPlayerContext(c.name)
            local attColor = ctx.att25 >= 60 and "00FF00" or ctx.att25 >= 40 and "FFFF00" or "FF4444"
            local row = f:CreateFontString(nil, "OVERLAY")
            GuildOS:ApplyFont(row, 10)
            row:SetPoint("TOPLEFT", 14, yOff)
            -- In the order they stand: the winner is the line above, so the first row has no marker (#371).
            row:SetText(string.format(
                L["%s|cff%02x%02x%02x%s|r  |cff4CB8FFwishlist #%d|r  |cff%s%d%%|r"],
                "", ccc.r * 255, ccc.g * 255, ccc.b * 255,
                c.name, c.order,
                attColor, ctx.att25))
            yOff = yOff - 18
        end
    end

    -- Buttons
    -- The window's one primary action, in the shared primary look (#371: it was tinted green).
    local awardBtn = UI:SetButtonVariant(UI:CreateButton(f, L["Award to "] .. winner.name, 150, 26), "primary")
    awardBtn:SetPoint("BOTTOMLEFT", 10, 10)
    awardBtn:SetScript("OnClick", function()
        LootMaster:AwardLoot(winner.name)
        f:Hide()
        LootMaster:TradeAfterGive(winner.name)
    end)

    -- Send to disenchanter
    local deCouncilBtn = UI:CreateButton(f, L["Send to DE"], 110, 26)
    deCouncilBtn:SetPoint("LEFT", awardBtn, "RIGHT", 8, 0)
    deCouncilBtn:SetScript("OnClick", function()
        local loot = LootMaster.activeLoot
        if loot then
            LootMaster:SendToDisenchanter(loot.link, loot.slot, loot.itemId)
        else
            local iId = tonumber((itemLink or ""):match("item:(%d+)")) or 0
            LootMaster:SendToDisenchanter(itemLink, lootSlot, iId)
        end
        f:Hide()
    end)
    deCouncilBtn:SetScript("OnEnter", function(self)
        local deName = LootMaster:GetDisenchanter()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if deName and deName ~= "" then
            GameTooltip:SetText(L["Send to Disenchant"] .. "\n|cff00ff00" .. deName .. "|r", 1, 1, 1)
        else
            GameTooltip:SetText(L["Send to Disenchant"] .. "\n|cffFF4444" .. L["No disenchanter set"] .. "|r", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    deCouncilBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local rollBtn = UI:CreateButton(f, L["Open Roll Instead"], 130, 26)
    rollBtn:SetPoint("BOTTOMRIGHT", -10, 10)
    -- The three share the bottom edge; their labels (the winner's whole name among them)
    -- set how wide the popup has to be (issue #28).
    f:SetWidth(math.max(460, 10 + awardBtn:GetWidth() + 8 + deCouncilBtn:GetWidth() + 8
        + rollBtn:GetWidth() + 10))
    rollBtn:SetScript("OnClick", function()
        f:Hide()
        -- Fall back to normal announce
        LootMaster:DoNormalAnnounce(itemLink, lootSlot, LootMaster.activeLoot.itemId)
        LootMaster:ShowRollFrame()
    end)

    -- Close
    local closeBtn = UI:CreateCloseButton(f)
    closeBtn:SetPoint("TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    f:SetScript("OnHide", function()
        LootMaster.testMode = false
    end)

    f:Show()
    self.councilFrame = f
end

-- Whether an addon message is this client's own (GuildOS:IsMySender): on WoW: Forever the sender is "Ana-Costa" and
-- the player "Ana Costa": a cut at the hyphen never matched, so with an officer named "Ana" an officer's own award was
-- recorded a second time, and the real officer's UNDO and award were refused (#482).
local function fromMe(sender)
    return GuildOS:IsMySender(sender)
end
LootMaster._FromMe = fromMe

----------------------------------------------------------------------
-- Handle incoming addon messages
----------------------------------------------------------------------
function LootMaster:OnAddonMessage(prefix, msg, channel, sender)
    if prefix ~= LootMaster.PREFIX then return end
    -- An addon message is somebody else's text: nothing of it is read before it is known to be text.
    if GuildOS.Compat.IsSecret(msg, channel, sender) or type(msg) ~= "string" then return end
    -- A sealed bid is whispered to the loot master (issue #334); nothing else comes by whisper.
    -- So is a vote of an anonymous council (issue #336).
    if channel == "WHISPER" then
        if msg:sub(1, 4) == "ANS|" then self:OnAnswerMessage(msg:sub(5), sender) end
        if msg:sub(1, 6) == "CVOTE|" and GuildOS.LootCouncil then GuildOS.LootCouncil:OnVoteMessage(msg:sub(7), sender) end
        return
    end
    if channel ~= "RAID" and channel ~= "RAID_LEADER" then return end

    local cmd, rest = msg:match("^(%w+)|(.+)$")
    if not cmd then return end

    if cmd == "ASK" then
        -- The buttons of the roll a loot master is about to announce (issue #334). Kept only until
        -- the ANNOUNCE that follows it, and only when every part of it is read.
        -- Read from the raid's master looter alone: anybody else's would send this client's answers,
        -- a sealed bid among them, to whoever asked.
        if not self:IsMasterLooter() and self:IsFromMasterLooter(sender) then
            local sid, encoded = rest:match("^(%x+)|(.+)$")
            local spec = sid and #sid <= 8 and GuildOS.LootRule:Decode(encoded)
            self.pendingAsk = spec and { sender = sender, sid = sid, spec = spec, at = GetTime() } or nil
        end

    elseif cmd == "DRAW" then
        -- The roll that follows is drawn by the master looter's addon (ADR-0058): no /roll from a click.
        if not self:IsMasterLooter() and self:IsFromMasterLooter(sender) and rest:find("^%x+$") and #rest <= 8 then
            self.pendingDraw = rest
        end

    elseif cmd == "COPIES" then
        self:OnCopiesMessage(rest, sender)

    elseif cmd == "WINNERS" then
        self:OnWinnersMessage(rest, sender)

    elseif cmd == "RULE" then
        self:OnRuleMessage(rest, sender)

    elseif cmd == "WHY" then
        self:OnWhyMessage(rest, sender)

    elseif cmd == "ANS" then
        self:OnAnswerMessage(rest, sender)

    elseif cmd == "ROLL" or cmd == "BID" or cmd == "ACK" or cmd == "NO" then
        self:OnAnswerEcho(cmd, rest, sender)

    elseif cmd == "STAND" then
        self:OnStanding(rest, sender)

    elseif cmd == "TIME" then
        self:OnTimeMessage(rest, sender)

    elseif cmd == "CVOTE" then
        -- A council member's vote (issue #336), to the master looter.
        if GuildOS.LootCouncil then GuildOS.LootCouncil:OnVoteMessage(rest, sender) end

    elseif cmd == "COPEN" or cmd == "CMEM" or cmd == "CCAND" or cmd == "CTALLY" or cmd == "CWHO" or cmd == "CNO"
        or cmd == "CCLOSE" then
        -- A council's vote as the master looter's client tells it (issue #336).
        if GuildOS.LootCouncil then GuildOS.LootCouncil:OnMessage(cmd, rest, sender) end

    elseif cmd == "ANNOUNCE" then
        -- The master looter announced an item - show roll popup if we're not ML. From anybody else it
        -- is not an announce: no popup, and the roll being answered stays the master looter's.
        if not self:IsMasterLooter() and self:IsFromMasterLooter(sender) then
            -- The buttons that came with it, from the same loot master a moment ago. With none (a
            -- loot master on a version from before) the popup is the MS / OS one, by /roll.
            local ask, copies, told = self.pendingAsk, self.pendingCopies, self.pendingRule
            self.pendingAsk, self.pendingCopies, self.pendingRule = nil, nil, nil
            if ask and (ask.sender ~= sender or GetTime() - ask.at > ASK_WINDOW) then ask = nil end
            self.heard = nil

            local link, duration, itemId, wishlistOnly = rest:match("^(.+)|(%d+)|(%d+)|([01])$")
            if not link then
                -- Backwards compat: old format without wishlistOnly flag
                link, duration, itemId = rest:match("^(.+)|(%d+)|(%d+)$")
                wishlistOnly = "0"
            end
            duration = tonumber(duration) or 30
            itemId = tonumber(itemId) or 0

            -- Wishlist-only filter: only show popup if player has item on their wishlist
            if wishlistOnly == "1" and itemId > 0 then
                if not self:PlayerHasItemOnWishlist(itemId) then
                    return
                end
            end

            if ask then
                self.heard = { sender = sender, sid = ask.sid, spec = ask.spec, link = link,
                    mlDraws = self.pendingDraw == ask.sid, copies = copies and copies.sid == ask.sid and copies.n or nil,
                    told = told and told.sid == ask.sid and told or nil }
            end
            self.pendingDraw = nil
            self:ShowRollPopup(link, duration, itemId, ask and ask.spec)
        end

    elseif cmd == "WON" then
        self:OnWonMessage(rest, sender)

    elseif cmd == "WONPAY" then
        self:OnWonPayMessage(rest, sender)

    elseif cmd == "AWARDAT" then
        -- The second the master looter recorded the AWARD that follows (launch blocker 2): this client's
        -- row of it carries the same, so the site sees one row, not one per officer. Its own command: an
        -- AWARD with one more field would put it into the item link on a client from before.
        self:OnAwardAt(rest, sender)

    elseif cmd == "UNPAY" then
        self:OnUnpayMessage(rest, sender)

    elseif cmd == "PAYACK" then
        -- An officer applied (or already had) a WONPAY or UNPAY of this client's: no need to send it again.
        if self.pendingPays and GuildOS:IsOfficerByName(sender) and not fromMe(sender) then self.pendingPays[rest] = nil end

    elseif cmd == "UNDO" then
        -- An officer took an award back (issue #294): forget it here too. Or the raid's master looter who is no
        -- officer (launch blocker 5), whose award the officers recorded from it.
        local who, id, at = rest:match("^([^|]+)|(%d+)|(%d+)$")
        if who and not fromMe(sender) and (GuildOS:IsOfficerByName(sender) or self:IsFromMasterLooter(sender)) then
            LootMaster.ForgetAward(who, tonumber(id), tonumber(at))
        end

    elseif cmd == "MOVE" then
        -- An officer changed who got an item (issue #681): this client's loot history names the new holder too.
        local who, id, at, to = rest:match("^([^|]+)|(%d+)|(%d+)|([^|]+)$")
        if who and #to <= 64 and not fromMe(sender) and GuildOS:IsOfficerByName(sender) then
            LootMaster.MoveAwardRow(who, tonumber(id), tonumber(at), to)
        end

    elseif cmd == "AWARD" then
        -- ML awarded item.
        -- Extended format: playerName|itemId|quality|raidName|itemLink
        -- (raidName has no pipes; itemLink is the remainder so it can contain pipes)
        local awardedTo, awardQuality, awardRaid, link =
            rest:match("^([^|]+)|%d+|(%d+)|([^|]*)|(.+)$")
        if not awardedTo then
            -- Backward compat: old format playerName|itemLink
            awardedTo, link = rest:match("^([^|]+)|(.+)$")
        end
        if awardedTo and link then
            GuildOS:Print(string.format(L["|cffFFD700Loot:|r %s awarded to |cff00ff00%s|r"], link, awardedTo))

            -- Record to loot history only if the sender is an officer, or the raid's master looter (who may
            -- be none: launch blocker 5), and not ourselves (the awarder already recorded locally in AwardLoot).
            if not fromMe(sender)
                and (GuildOS:IsOfficerByName(sender) or self:IsFromMasterLooter(sender))
                and GuildOS.LootTracker
            then
                local itemName = GuildOS.Compat.GetItemInfo(link)
                local quality  = tonumber(awardQuality) or 4
                local entry = {
                    itemLink   = link,
                    itemName   = itemName or "",
                    quality    = quality,
                    player     = awardedTo,
                    playerKey  = GuildOS:GetPlayerKey(awardedTo),
                    count      = 1,
                    -- The master looter's second when its AWARDAT came first; else this client's, as before.
                    timestamp  = self:TakeAwardAt(sender, awardedTo, link) or GetServerTime(),
                    raid       = awardRaid or "",
                    instanceID = 0,
                    fromML     = true,
                }
                GuildOS.LootTracker:RecordMLAward(entry)
                self.heardAward = { sender = sender, player = awardedTo, itemId = tonumber(link:match("item:(%d+)")),
                    entry = entry, at = GetServerTime() }
            end
        end
    end
end

----------------------------------------------------------------------
-- Register a player's /roll result (called from ProcessSystemRoll) or
-- an answer by the addon (TakeAnswer, issue #334).
-- name: bare player name (no realm);  rollType: the key of one of the
-- rule's answers ("MS" or "OS" unless the guild named others) or "PASS";
-- roll: the actual number the player rolled, nil for an answer that asks
-- for none;  extra: { bid, note, drawn (this client drew the roll),
-- quiet (no line to the raid) }.
-- Returns the row kept, or nil when a filter keeps the player out.
----------------------------------------------------------------------
function LootMaster:RegisterRoll(name, rollType, roll, extra)
    if not self.activeLoot then return end
    return self:InLootCore(self.RegisterRollNow, self, name, rollType, roll, extra)
end

function LootMaster:RegisterRollNow(name, rollType, roll, extra)
    extra = extra or {}

    local key = GuildOS:GetPlayerKey(name)
    local rule = self:Rule()
    local ctx = self:GetPlayerContext(name)

    -- Wishlist lookup
    local wishInfo = nil
    if GuildOS.Wishlist and self.activeLoot.itemId then
        local interest = GuildOS.Wishlist:GetItemInterest(self.activeLoot.itemId)
        if interest then
            for _, entry in ipairs(interest) do
                if strlower(entry.name) == strlower(name) then
                    wishInfo = { order = entry.order }
                    break
                end
            end
        end
    end

    -- Officer prio lookup
    local prioOrder = nil
    local prioList, fromSite = self:PrioListFor(self.activeLoot.itemId)
    if prioList then
        for idx, entry in ipairs(prioList) do
            if strlower(entry.name or "") == strlower(name) then
                prioOrder = fromSite and entry.order or idx
                break
            end
        end
    end

    -- Soft reserve lookup
    local srInfo = nil
    if GuildOS.SoftRes and self.activeLoot.itemId then
        for _, entry in ipairs(GuildOS.SoftRes:GetReserves(self.activeLoot.itemId)) do
            if strlower(entry.name or "") == strlower(name) then
                srInfo = { hard = entry.hard or false }
                break
            end
        end
    end

    -- The points as they stand now: the balance, and the two sides of EPGP with the pool's base GP,
    -- which a rule orders and filters by under the accounts "dkp", "ep" and "gp".
    local P = GuildOS.Points
    local pointsReady = P and P.GetDB and P:GetDB()
    local pKey = GuildOS:GetPlayerKey(name, GetRealmName())
    local ep, gp, gpBase, pr = 0, 0, 0, 0
    ctx.dkp = pointsReady and P:Get(pKey) or 0
    if pointsReady then
        gpBase = P.BaseGP and P:BaseGP() or (tonumber(pointsReady.config and pointsReady.config.baseGP) or 0)
        ep, gp, pr = P:EP(pKey), P:GP(pKey) - gpBase, P:PR(pKey)
    end

    -- The counters the rule compares by (the +1, issue #334), as they stand now, a bonus account among
    -- them; and the place in each queue it keeps (issue #337), which whoever it never saw joins first.
    local accts
    if pointsReady then
        for _, a in ipairs(GuildOS.LootRule:Counters(rule)) do
            accts = accts or {}
            -- A bonus kept per item (issue #433) is read on the item being rolled for.
            -- A counter the rule shares with the elenco is read in the elenco's pool (ADR-0057).
            accts[a.key] = P:RuleCounter(a, GuildOS.LootRule:CounterKey(a, key, self.activeLoot and self.activeLoot.itemId))
        end
        for _, q in ipairs(GuildOS.LootRule:Queues(rule)) do
            accts = accts or {}
            if rollType ~= "PASS" and not P:QueuePos(q.key, key) then P:QueueJoin(q.key, { key }, q.newcomer) end
            accts[q.key] = P:QueuePos(q.key, key)
        end
    end

    -- Who may ask (the loot rule's filters, issue #333): below the attendance the guild asks for, a
    -- main spec answer is read as off spec; without the points to enter, a reserve on the item or room
    -- under the night's limit, no roll at all.
    local cand = {
        att25 = ctx.att25, recvCount = ctx.recvThisLockout, dkp = ctx.dkp, ep = ep, gp = gp, gpBase = gpBase,
        softRes = srInfo, accts = accts,
    }
    -- The raid's chat hears each thing about a player and an item once: an answer repeated, by a
    -- click or by a client sending it three hundred times, says nothing new, and a master looter's
    -- client that answered every one in chat could be disconnected for flooding in the middle of the loot.
    local told = self.activeLoot.told or {}
    self.activeLoot.told = told
    local function sayOnce(what, line)
        local id = key .. "|" .. what
        if told[id] then return end
        told[id] = true
        self:MLNote(line)
    end
    -- What a hidden sheet's "reserved" filter says depends only on this roller's own reserve, so it goes
    -- to them alone, never to the raid: the raid's chat would name everybody without one (R12, R16).
    local function whisperOnce(what, line)
        local id = key .. "|w|" .. what
        if told[id] then return end
        told[id] = true
        self:SafeWhisper(line, name)
    end
    local hiddenReserve = self:SheetHidden()

    if self.activeLoot.inBags and rollType ~= "PASS" and self:TradeBar(name) then
        sayOnce("selffound", string.format(L["[Loot] %s: not in this roll (Self-Found, and this item goes by trade)"], name))
        return
    end

    local asked = rollType   -- what was clicked, before a filter reads it as another answer
    local answer, filter = GuildOS.LootRule:AnswerFor(cand, rollType, rule)
    if extra.hand then answer, filter = rollType, nil end   -- the loot master's own choice (AwardByHand)
    if filter and not answer then
        local say1 = (filter.k == "reserved" and hiddenReserve) and whisperOnce or sayOnce
        say1("out|" .. filter.k .. "|" .. tostring(filter.acct or ""), self:BlockedLine(name, filter, cand, rule))
        return
    end
    if filter then
        local what = "read|" .. filter.k .. "|" .. tostring(filter.from) .. "|" .. tostring(filter.to)
        if filter.k == "attendance" and filter.from == "MS" and filter.to == "OS" then
            sayOnce(what, string.format(
                L["[Loot] %s: MS converted to OS (attendance %d%% below minimum %d%%)"],
                name, ctx.att25, filter.min))
        else
            local say2 = (filter.k == "reserved" and hiddenReserve) and whisperOnce or sayOnce
            say2(what, string.format(L["[Loot] %s: %s read as %s (%s)"], name,
                self:AnswerLabel(filter.from), self:AnswerLabel(filter.to), self:FilterReason(filter, cand, rule)))
        end
        rollType = answer
    end

    -- Class from raid unit or stored member data
    local class = "UNKNOWN"
    local numMembers = GetNumGroupMembers() or 0
    if numMembers > 0 then
        for i = 1, numMembers do
            local unit = "raid" .. i
            local uName, uSecond, classFile = GuildOS.Compat.UnitWholeName(unit)
            if uName and (uName == name
                or (GuildOS.Client.has.surnames and self:WholeRollerName(name, uName, uSecond))) then
                class = classFile or "UNKNOWN"
                break
            end
        end
    end
    if class == "UNKNOWN" then
        local memberData = GuildOS.db.members and GuildOS.db.members[pKey]
        if memberData and memberData.class then
            class = memberData.class
        elseif name == GuildOS.Compat.PlayerName() then
            class = select(2, UnitClass("player")) or "UNKNOWN"
        end
    end

    self.rolls[key] = {
        name       = name,
        class      = class,
        rollType   = rollType,
        live       = true,   -- read from the accounts here: read again when the roll ends (RereadAccounts)
        asked      = asked ~= rollType and asked or nil,   -- for the award's record (LootRule:Why)
        roll       = roll,
        rolled     = roll ~= nil and rollType ~= "PASS" or (extra.drawn and true) or nil,
        drawn      = extra.drawn or nil,
        waiting    = (extra.waiting and roll == nil) or nil,   -- a roll answer whose /roll is not seen yet (ADR-0058)
        bid        = extra.bid,
        hand       = extra.hand or nil,    -- given by hand (issue #738): the loot master chose, not the order
        price      = extra.price,          -- and typed what it costs, where the rule reads a bid nobody made
        note       = (extra.note and extra.note ~= "") and extra.note or nil,
        accts      = accts,
        wishlist   = wishInfo,
        prioOrder  = prioOrder,
        softRes    = srInfo,
        att25      = ctx.att25,
        recvCount  = ctx.recvThisLockout,
        dkp        = ctx.dkp,
        pr         = pr,
        ep         = ep,
        gp         = gp,
        gpBase     = gpBase,
    }

    -- Announce prio or wishlist position to raid. A hidden prio place (R21) is the loot master's alone, and the
    -- raid hears the roller's wishlist place as it would for anybody without a prio.
    local hiddenPrio = prioOrder and self:PriosHidden()
    if prioOrder and not extra.quiet and hiddenPrio then
        local id = key .. "|prio|" .. rollType
        if not told[id] then
            told[id] = true
            self:SayPrio(string.format(L["[Loot] %s: %s (Official Prio #%d)"], name, rollType, prioOrder), "RAID", true)
        end
    end
    if prioOrder and not extra.quiet and not hiddenPrio then
        sayOnce("prio|" .. rollType, string.format(L["[Loot] %s: %s (Official Prio #%d)"],
            name, rollType, prioOrder))
    elseif wishInfo and not extra.quiet then
        sayOnce("wish|" .. rollType, string.format(L["[Loot] %s: %s (Wishlist #%d)"],
            name, rollType, wishInfo.order))
    end

    -- Refresh ML roll frame
    if self.rollFrame and self.rollFrame:IsShown() then
        self:RefreshRollFrame()
    end
    return self.rolls[key]
end

-- Why a filter of the rule failed a candidate, in words. Each one by its own literal key.
function LootMaster:FilterReason(f, c, rule)
    if f.k == "attendance" then
        return string.format(L["attendance %d%% below minimum %d%%"], c.att25 or 0, f.min)
    elseif f.k == "reserved" then
        return L["the item was not reserved"]
    elseif f.k == "received" then
        return string.format(L["%d items received tonight, the limit is %d"], c.recvCount or 0, f.max)
    end
    local acct = f.k == "points" and "dkp" or f.acct
    local has = GuildOS.LootRule:Held(c, acct, rule)
    if acct == "dkp" then return string.format(L["%d points, %d needed"], has, f.min) end
    local counter = GuildOS.LootRule:Counter(acct, rule)
    return string.format(L["%s: %d, %d needed"], (counter and counter.name) or acct:upper(), has, f.min)
end

-- The line the raid reads when a filter keeps somebody out of the roll. The points' own, a roll that
-- costs more to enter than the roller holds (issue #309), is the line of before.
function LootMaster:BlockedLine(name, f, c, rule)
    if f.k == "points" or (f.k == "account" and f.acct == "dkp") then
        return string.format(L["[Loot] %s: not in this roll (%d points, %d needed to enter)"], name, c.dkp or 0, f.min)
    end
    return string.format(L["[Loot] %s: not in this roll (%s)"], name, self:FilterReason(f, c, rule))
end

----------------------------------------------------------------------
-- Answers by the addon (issue #334)
----------------------------------------------------------------------
-- Why an answer was not taken, in words. `n` is the figure the reason carries, when it has one.
-- Each one by its own literal key, so every language file finds it.
function LootMaster:WhyNot(why, n)
    if why == "closed" then return L["No roll is open."] end
    if why == "unknown" then return L["That answer is not one of this roll's."] end
    if why == "note" then return L["That answer needs a note."] end
    if why == "bid" then return string.format(L["A bid must be a whole number of at least %d."], n or 0) end
    if why == "balance" then return L["That bid is more than the points you hold."] end
    if why == "low" then return string.format(L["That bid is too low: at least %d now."], n or 0) end
    if why == "held" then return L["Your bid stands: an open bid can be raised, never withdrawn or changed."] end
    if why == "raid" then return L["Only a raid member can answer."] end
    if why == "ml" then return L["You are not the Master Looter."] end
    if why == "trade" then return L["This item goes by trade, and a Self-Found character cannot trade."] end
    if why == "lockdown" then return L["Chat is locked during the encounter: roll after it ends."] end
    return L["Not in this roll."]
end

-- A note as it is kept: no colour code, no control character, and short.
local function cleanNote(note)
    return (tostring(note or ""):gsub("[|%c]", ""):sub(1, NOTE_MAX))
end

-- The loot master's side: one answer of `name`, a raid member, to the open roll. `key` is one of the
-- rule's answers or "PASS". The roll an answer asks for is drawn here and nowhere else; a bid is held
-- to the rule (the least bid, the step over the best one when bids are open) and to the points the
-- bidder holds. Returns the row kept, or nil, why and the figure the reason carries.
function LootMaster:TakeAnswer(name, key, bid, note)
    local loot = self.activeLoot
    if not loot or loot.ended or loot.delivered then return nil, "closed" end
    -- The seconds after the time ran out are for /roll lines still on their way, not for new answers.
    if loot.grace then return nil, "closed" end
    return self:InLootCore(self.TakeAnswerNow, self, name, key, bid, note)
end

function LootMaster:TakeAnswerNow(name, key, bid, note)
    local LR = GuildOS.LootRule
    local rule = self:Rule()
    local rkey = GuildOS:GetPlayerKey(name)
    note = cleanNote(note)

    -- An open bid stands, as in any open auction: whoever holds one may raise it on the same answer,
    -- and nothing else. A bidder used to push the price up and then pass, leaving the next one to pay
    -- a price nobody was bidding against any more. Sealed bids, which nobody sees, change freely.
    local held = self.rolls[rkey]
    if held and held.bid and held.rollType ~= "PASS" and key ~= held.rollType
        and GuildOS.LootRule:HasBids(self:Rule()) and not GuildOS.LootRule:BidRules(self:Rule()) then
        return nil, "held"
    end

    if key == "PASS" then
        -- Out of the roll, bid and all; the roll already read or drawn stays the player's (KeepRoll)
        -- in case the answer changes again.
        local kept = self:KeepRoll(name)
        local passed = self:RegisterRoll(name, "PASS", kept and kept.roll or 0,
            { drawn = kept and kept.drawn or nil, quiet = true })
        if not passed then return nil, "out" end
        return passed
    end
    local response, place = LR:Response(key, rule)
    if not response then return nil, "unknown" end
    -- The answer's own flag, or the council's, which reads every note (issue #336).
    if LR:NeedsNote(response, rule) and note == "" then return nil, "note" end
    local ask = response.ask or "roll"
    local row

    if ask == "bid" then
        local sealed, min, step = LR:BidRules(rule)
        bid = tonumber(bid)
        if not bid or bid ~= math.floor(bid) or bid < min or bid > LR.MAX_BID then return nil, "bid", min end
        local P = GuildOS.Points
        local balance = (P and P.GetDB and P:GetDB() and P:Get(GuildOS:GetPlayerKey(name, GetRealmName()))) or 0
        if bid > balance then return nil, "balance" end
        if not sealed then
            -- Open: over the best bid of the same answer by a step, and never back down from one's own.
            local least = min
            for k, r in pairs(self.rolls) do
                if r.bid and r.rollType == key and r.rollType ~= "PASS" then
                    least = math.max(least, k == rkey and (r.bid + 1) or (r.bid + step))
                end
            end
            if bid < least then return nil, "low", least end
        end
        row = self:RegisterRoll(name, key, nil, { bid = bid, note = note })
    elseif ask == "roll" then
        -- One roll a player and an item: answering again keeps the number, whatever was answered
        -- in between and whoever entered it.
        -- The number is the raider's own /roll (ADR-0058): its line and this answer meet in KeepRoll in
        -- whatever order they come. Until it is seen the answer waits for it. The addon draws it only the
        -- old way (`mlDrawsRolls`), or for an answer past the second, which no /roll range names.
        local kept = self:KeepRoll(name)
        if not kept and (self.activeLoot.mlDraws or place > 2) then
            kept = self:KeepRoll(name, math.random(1, place == 2 and ROLL_TOP_SECOND or ROLL_TOP), true)
        end
        if kept then
            row = self:RegisterRoll(name, key, kept.roll, { drawn = kept.drawn or nil, note = note })
        else
            row = self:RegisterRoll(name, key, nil, { note = note, waiting = true })
        end
    else
        row = self:RegisterRoll(name, key, nil, { note = note })
    end
    if not row then return nil, self.activeLoot.inBags and self:TradeBar(name) and "trade" or "out" end
    return row
end

-- The loot master's side: an ANS message. The answer is its sender's, who has to be in the raid (and,
-- in a roll for a tie, one of the tied); what the message says about anybody else is never read.
function LootMaster:OnAnswerMessage(rest, sender)
    local loot = self.activeLoot
    if not (loot and loot.sid and not loot.ended) then return end
    if not self:IsMasterLooter() then return end
    if #rest > 120 then return end
    local sid, key, bid, note = rest:match("^(%x+)|([A-Z0-9]+)|(%d+)|?(.*)$")
    if not sid or sid ~= loot.sid or #key > 8 or #bid > 7 then return end
    local name = self:RaidRollerName(sender)
    if not name then return end
    if self.restrictedRollers and not self.restrictedRollers[strlower(name)] then return end

    -- One raider's client cannot make this one talk without end. The answer it just sent, sent again
    -- within a few seconds, is dropped with no reply (the first one was answered; a raider who clicks
    -- again later, with more points by then, is read again); and past a budget no answer of that
    -- raider's for this item is read at all. Nothing is said either way: a reply is what a flood wants.
    loot.heardFrom = loot.heardFrom or {}
    local from = loot.heardFrom[name] or { n = 0 }
    loot.heardFrom[name] = from
    local said, now = key .. "|" .. bid .. "|" .. note, GetTime()
    if from.last == said and now - (from.at or 0) < ANSWER_REPEAT then return end
    from.n = from.n + 1
    if from.n > ANSWER_BUDGET then return end
    from.last, from.at = said, now

    local row, why, n = self:TakeAnswer(name, key, tonumber(bid), note)
    self:EchoAnswer(name, row, why, n)
end

-- What the loot master did with an answer, to the raid: the roll it drew, an open bid, or that the
-- answer is in. A sealed bid is only acknowledged. A refusal says why, without the bidder's figures.
-- `byClick`: the loot master typed the answer in, so the bid's line reaches the raid on WoW: Forever
-- too (issue #63). The echoes take the throttled queue: a whole raid answers within a few seconds.
function LootMaster:SendEcho(payload)
    if IsInRaid() and not self.testMode then
        GuildOS.Compat.SendAddonMessage(LootMaster.PREFIX, payload, "RAID", nil, "NORMAL")
    end
    -- The loot master's own popup hears it at once (issue #633).
    local heard, loot = self.heard, self.activeLoot
    if heard and heard.mine and loot and heard.sid == loot.sid then
        local cmd, rest = payload:match("^(%w+)|(.+)$")
        if cmd == "STAND" then self:OnStanding(rest, nil, true)
        elseif cmd == "WINNERS" then self:OnWinnersMessage(rest, nil, true)
        elseif cmd == "WHY" then self:OnWhyMessage(rest, nil, true)
        elseif cmd then self:OnAnswerEcho(cmd, rest, nil, true) end
    end
end

function LootMaster:EchoAnswer(name, row, why, n, _byClick)
    local loot = self.activeLoot
    if not (loot and loot.sid) then return end
    local LR = GuildOS.LootRule
    local payload
    if not row then
        payload = string.format("NO|%s|%s|%s|%d", loot.sid, name, why or "out", n or 0)
    elseif row.rollType == "PASS" then
        payload = string.format("ACK|%s|%s|PASS", loot.sid, name)
    elseif row.bid then
        local sealed = LR:BidRules(self:Rule())
        if sealed then
            payload = string.format("ACK|%s|%s|%s", loot.sid, name, row.rollType)
        else
            payload = string.format("BID|%s|%s|%s|%d", loot.sid, name, row.rollType, row.bid)
            self:MLNote(string.format(L["[Loot] %s: %s, bid %d"], name, self:AnswerLabel(row.rollType), row.bid))
        end
    elseif row.drawn then
        -- The raid's chat hears the rolls drawn here in one line, when the roll ends (EndRolling).
        payload = string.format("ROLL|%s|%s|%s|%d", loot.sid, name, row.rollType, row.roll)
    else
        payload = string.format("ACK|%s|%s|%s", loot.sid, name, row.rollType)
    end
    self:SendEcho(payload)
    self:QueueStanding()
end

----------------------------------------------------------------------
-- The standing of a roll for the raiders' popups (issue #633): everyone's answer, the number the rule
-- reads (the roll with its bonus, or an open bid) and a few words of why, in the rule's order, so that a
-- raider sees the whole roll as the loot master's table does, not only their own answer. One message,
-- in parts of at most STAND_PART bytes:
--   STAND|sid|version|part|parts|state|winner|name~KEY~value~why^name~KEY~value~why...
-- state: o the roll is open, e it ended and `winner` won, c a council votes, x it was cancelled.
-- What the raid's chat may not hear is never in it: a sealed bid (only the winner's, once it ended), and
-- while tonight's priorities or reserves are hidden (R12, R21) the rule's order itself, which would tell
-- them: the rows then come by answer and roll, with no reason, and the winner is named on its own.
----------------------------------------------------------------------
local STAND_PART = 250        -- bytes of one whole STAND, its head and rows (the game's limit is 255 a message)
local STAND_PARTS = 8         -- parts one standing may take; the rows past them are not sent
-- Bytes of the reasons a row carries: the first that lets the whole raid's rows into STAND_PARTS messages.
local STAND_WHY = { 96, 28, 16, 0 }
local STAND_DELAY = 0.5       -- seconds an answer waits for the next before the standing goes out


-- A row's reasons in at most `max` bytes: a reason goes whole or not at all (a cut "att. 95%" would read 9). The last
-- ones go first, and the attendance, which the rule reads last and nothing else shows, after every other.
function LootMaster:WhyFor(c, rule, max)
    local parts, attendance = self:WhyParts(c, rule)
    for i, part in ipairs(parts) do parts[i] = standText(part, 200) end
    while #parts > 0 do
        local text = table.concat(parts, WHY_SEP)
        if #text <= max then return text end
        local drop = #parts
        if drop == attendance and drop > 1 then drop = drop - 1 end
        table.remove(parts, drop)
        if attendance and drop < attendance then attendance = attendance - 1 end
    end
    return ""
end

function LootMaster:StandingPayloads(state, winner)
    local loot = self.activeLoot
    if not (loot and loot.sid) then return {} end
    local LR = GuildOS.LootRule
    local rule = self:Rule()
    local sealed = LR:HasBids(rule) and LR:BidRules(rule)
    local hidden = self:PriosHidden() or self:SheetHidden()
    local ended = state == "e" or state == "c"
    local asked, passed = {}, {}
    for _, r in pairs(self.rolls) do
        if r.rollType == "PASS" then passed[#passed + 1] = r else asked[#asked + 1] = r end
    end
    if hidden or (sealed and not ended) then
        -- By the answer's place, then the number the raid may see, then the name: nothing the rule hides.
        local function place(r) local _, i = LR:Response(r.rollType, rule); return i or 99 end
        table.sort(asked, function(a, b)
            if place(a) ~= place(b) then return place(a) < place(b) end
            local ra, rb = (not sealed and (a.roll or a.bid)) or 0, (not sealed and (b.roll or b.bid)) or 0
            if ra ~= rb then return ra > rb end
            return tostring(a.name) < tostring(b.name)
        end)
    else
        LR:Sort(asked, rule)
    end
    table.sort(passed, function(a, b) return tostring(a.name) < tostring(b.name) end)
    local entries, whyMax
    local function add(r)
        local value = ""
        if r.waiting then
            value = "?"
        elseif r.bid then
            if not sealed or (ended and (r.name == winner or (loot.winners and loot.winners[r.name]))) then value = tostring(r.bid) end
        elseif r.roll and r.rollType ~= "PASS" then
            value = tostring(r.roll + LR:BonusOf(r, rule))
        end
        local why = ""
        if not hidden and not (sealed and not ended) and r.rollType ~= "PASS" then why = self:WhyFor(r, rule, whyMax) end
        entries[#entries + 1] = table.concat({ standText(r.name, 48), standText(r.rollType, 8), value, why }, "~")
    end
    self.standVersion = (self.standVersion or 0) + 1
    winner = standText(winner, 48)
    local room = STAND_PART - #string.format("STAND|%s|%d|%d|%d|%s|%s|", loot.sid, self.standVersion, STAND_PARTS,
        STAND_PARTS, state, winner)
    local parts
    for _, max in ipairs(STAND_WHY) do
        entries, whyMax, parts = {}, max, {}
        for _, r in ipairs(asked) do add(r) end
        for _, r in ipairs(passed) do add(r) end
        local cur, size = {}, 0
        for _, e in ipairs(entries) do
            if size > 0 and size + #e + 1 > room then
                parts[#parts + 1] = table.concat(cur, "^")
                cur, size = {}, 0
            end
            cur[#cur + 1], size = e, size + #e + 1
        end
        if #cur > 0 then parts[#parts + 1] = table.concat(cur, "^") end
        if #parts <= STAND_PARTS then break end
    end
    for i = #parts, STAND_PARTS + 1, -1 do parts[i] = nil end   -- a raid too big even with no reasons: its last rows
    if #parts == 0 then parts[1] = "" end
    local out = {}
    for i, body in ipairs(parts) do
        out[i] = string.format("STAND|%s|%d|%d|%d|%s|%s|%s", loot.sid, self.standVersion, i, #parts, state, winner, body)
    end
    return out
end

function LootMaster:SendStanding(state, winner)
    self.standQueued = nil
    for _, payload in ipairs(self:StandingPayloads(state or "o", winner)) do self:SendEcho(payload) end
end

-- After an answer: the standing goes out once the answers of the same moment are in.
function LootMaster:QueueStanding()
    local loot = self.activeLoot
    if self.standQueued or not (loot and loot.sid) or loot.ended then return end
    self.standQueued = loot.sid
    C_Timer.After(STAND_DELAY, function()
        local now = self.activeLoot
        if self.standQueued ~= (now and now.sid) or now.ended then self.standQueued = nil; return end
        self:SendStanding("o")
    end)
end

-- What the button of the answer `key` says, in the rule in force.
function LootMaster:AnswerLabel(key)
    local r = GuildOS.LootRule:Response(key, self:Rule())
    return r and GuildOS.LootRule:ResponseLabel(r) or key
end

-- The loot master's side: an answer typed in for a raider who has no GuildOS, or the loot master's
-- own. `typed` is the raider's name as typed, in any case. Returns the row, or nil, why and a figure.
function LootMaster:EnterAnswer(typed, key, bid, note)
    if not self:IsMasterLooter() then return nil, "ml" end
    typed = strtrim(tostring(typed or ""))
    local name
    if typed ~= "" and strlower(typed) == strlower(GuildOS.Compat.PlayerName() or "") then
        name = self:RaidRollerName(GuildOS.Compat.PlayerName())
    elseif typed ~= "" then
        -- The whole name (WoW: Forever's "First Surname"), else a first name only one raider has.
        local numMembers = GetNumGroupMembers() or 0
        local low, loose, looseCount = strlower(typed), nil, 0
        for i = 1, numMembers do
            local uName = GuildOS.Compat.UnitWholeName("raid" .. i)
            if uName and strlower(uName) == low then
                name = self:RaidRollerName(uName)
                break
            end
            if uName and GuildOS.Client.has.surnames and not low:find(" ", 1, true)
                and strlower(uName:match("^%S+") or "") == low then
                loose, looseCount = uName, looseCount + 1
            end
        end
        -- Never a first name another guildmate of the roster has too (FirstNameTaken): the whole name is kept.
        if not name and looseCount == 1 and not GuildOS:FirstNameTaken(low, loose:lower()) then
            name = self:RaidRollerName(loose)
        end
        if not name and self.testMode then name = typed end
    end
    if not name then return nil, "raid" end
    -- What the raider's own client sent last is no longer what stands: the same answer from it counts again.
    local heardFrom = self.activeLoot and self.activeLoot.heardFrom and self.activeLoot.heardFrom[name]
    if heardFrom then heardFrom.last = nil end
    -- The loot master's own roll answer is its own /roll, in this click, as a raider's is (ADR-0058).
    if self.activeLoot and name == self:RaidRollerName(GuildOS.Compat.PlayerName()) then
        local r, place = GuildOS.LootRule:Response(key, self:Rule())
        local range = self:RollRange(r, place, self.activeLoot.mlDraws)
        if range and not self:KeepRoll(name) then
            if GuildOS.Compat.InChatLockdown and GuildOS.Compat.InChatLockdown() then
                return nil, "lockdown"
            end
            GuildOS.Compat.RandomRoll(1, range)
        end
    end
    local row, why, n = self:TakeAnswer(name, key, bid, note)
    self:EchoAnswer(name, row, why, n, true)
    if row and self.rollFrame and self.rollFrame:IsShown() then self:RefreshRollFrame() end
    return row, why, n
end

-- The /roll range a click on the answer `r` (the `place`-th of the rule) rolls, or nil when it rolls none
-- (ADR-0058): a roll answer, first or second, while the loot master's addon does not draw the rolls.
function LootMaster:RollRange(r, place, mlDraws)
    if mlDraws == nil then mlDraws = self.heard and self.heard.mlDraws end
    if mlDraws or not r or (r.ask or "roll") ~= "roll" then return nil end
    if place == 1 then return ROLL_TOP end
    if place == 2 then return ROLL_TOP_SECOND end
    return nil
end

-- A raider's side: the button clicked in the roll popup. The answer goes to the loot master who
-- announced the item: over the raid, or by whisper when it is a sealed bid.
function LootMaster:SendAnswer(key, bid, note)
    local heard = self.heard
    if not heard then return false end
    -- The loot master wants the item too (issue #633): its popup's answer is entered here, as its
    -- table's "Your roll" was, its /roll rolled by EnterAnswer.
    if heard.mine then
        local row = self:EnterAnswer(GuildOS.Compat.PlayerName(), key, bid, note)
        return row ~= nil
    end
    bid = math.max(0, math.floor(tonumber(bid) or 0))
    local msg = string.format("ANS|%s|%s|%d", heard.sid, key, bid)
    note = cleanNote(note)
    if note ~= "" then msg = msg .. "|" .. note end
    if heard.spec.sealed and bid > 0 then
        if IsInRaid() and not self.testMode then
            local to = heard.sender
            local function send()
                GuildOS:NoteWhisper(to)
                GuildOS.Compat.SendAddonMessageNow(LootMaster.PREFIX, msg, "WHISPER", to)
            end
            -- First in the WhisperQueue, never dropped (issue #393).
            local queue = GuildOS.WhisperQueue
            if queue then queue:PushAddon(LootMaster.PREFIX, msg, to, "high", send) else send() end
        end
    else
        self:SafeSendAddon(LootMaster.PREFIX, msg, "RAID")
    end
    return true
end

-- Whether `name`, as a loot master's client wrote it, is this player. On a client with surnames the
-- loot master may hold the first name alone (issue #48): the first name then says so.
local function isSelf(name)
    local me = GuildOS.Compat.PlayerName() or ""
    if name == me then return true end
    return GuildOS.Client.has.surnames and name:match("^%S+") == me:match("^%S+") or false
end

-- A raider's side: what the loot master did with an answer. Read only from the loot master whose
-- roll this client is answering; it shows, and changes nothing a roll is decided by.
function LootMaster:OnAnswerEcho(cmd, rest, sender, mine)
    local heard = self.heard
    if not heard then return end
    -- The loot master's own popup (issue #633) reads its echoes here, never off the wire.
    if heard.mine then
        if not mine then return end
    elseif sender ~= heard.sender or not self:IsFromMasterLooter(sender) then
        return
    end
    local sid, name, key, number = rest:match("^(%x+)|([^|]+)|(%w+)|?(%d*)$")
    if sid ~= heard.sid or #name > 64 or #key > 8 or #number > 7 then return end
    number = tonumber(number) or 0
    local popup = self.rollPopup
    local function reply(text)
        if isSelf(name) then
            GuildOS:Print(text)
            if popup and popup.replyText then popup.replyText:SetText(text) end
            if popup and popup.statusText then popup.statusText:SetText(text) end
        end
    end
    local label = key
    for _, r in ipairs(heard.spec.responses) do
        if r.key == key then label = r.label end
    end
    -- Everyone's answer, for the popup's list until the loot master's standing comes (issue #633).
    if cmd ~= "NO" then
        heard.echo = heard.echo or {}
        heard.echo[name] = { key = key, value = (cmd ~= "ACK" and number > 0) and tostring(number) or "" }
    elseif heard.echo then
        heard.echo[name] = nil
    end
    -- An answer refused: the buttons come back, with why.
    if cmd == "NO" and isSelf(name) and popup and popup.answered and popup:IsShown() then self:PopupAsking(popup) end
    self:RefreshPopupList()
    if cmd == "ROLL" then
        reply(string.format(L["You rolled |cff00ff00%d|r (%s) for %s"], number, label, heard.link or L["item"]))
    elseif cmd == "BID" then
        if not heard.high or number > heard.high then
            heard.high = number
            if popup and popup.highText then
                popup.highText:SetText(string.format(L["Highest bid: %d (%s)"], number, name))
            end
        end
        reply(string.format(L["Your bid of %d (%s) is in."], number, label))
    elseif cmd == "ACK" then
        reply(key == "PASS" and L["You passed."] or string.format(L["Your answer (%s) is in."], label))
    elseif cmd == "NO" then
        reply("|cffFF4444" .. self:WhyNot(key, number) .. "|r")
    end
end

-- A raider's side: the loot master's standing of the roll being answered (issue #633), in parts that come
-- in order or not; the last whole one shows. Read only from the loot master whose roll this is.
function LootMaster:OnStanding(rest, sender, mine)
    local heard = self.heard
    if not heard then return end
    if heard.mine then
        if not mine then return end
    elseif sender ~= heard.sender or not self:IsFromMasterLooter(sender) then
        return
    end
    local sid, ver, part, parts, state, winner, body = rest:match("^(%x+)|(%d+)|(%d+)|(%d+)|([ocex])|([^|]*)|(.*)$")
    if sid ~= heard.sid or #ver > 6 then return end
    ver, part, parts = tonumber(ver), tonumber(part), tonumber(parts)
    if parts < 1 or parts > STAND_PARTS or part < 1 or part > parts or #body > STAND_PART then return end
    if heard.standVer and ver <= heard.standVer then return end
    local open = heard.standIn
    if not open or open.ver ~= ver then
        if open and open.ver > ver then return end
        open = { ver = ver, parts = parts, got = {}, n = 0, state = state, winner = winner }
        heard.standIn = open
    end
    if open.got[part] then return end
    open.got[part], open.n = body, open.n + 1
    if open.n < open.parts then return end
    local rows = {}
    for i = 1, open.parts do
        for entry in tostring(open.got[i]):gmatch("[^%^]+") do
            local name, key, value, why = entry:match("^([^~]+)~([^~]*)~([^~]*)~?(.*)$")
            if name and #rows < 80 then rows[#rows + 1] = { name = name, key = key, value = value, why = why } end
        end
    end
    heard.standIn, heard.standVer = nil, ver
    heard.standing, heard.state, heard.winner = rows, open.state, open.winner ~= "" and open.winner or nil
    self:RefreshPopupList()
    local popup = self.rollPopup
    if popup and popup:IsShown() and open.state ~= "o" then self:PopupEnded(popup, open.state) end
end

----------------------------------------------------------------------
-- The counters and the places in a queue each row holds, read again as they stand now. A row keeps
-- what its player held when they answered; an award undone, or another officer's entry, in the
-- seconds the roll stays open moves a queue or a counter, and the roll ended by places nobody held any
-- more. Only rows this client read from the accounts (`live`).
----------------------------------------------------------------------
function LootMaster:RereadAccounts(rule)
    local P, LR = GuildOS.Points, GuildOS.LootRule
    if not (P and P.GetDB and P:GetDB()) then return end
    local counters, queues = LR:Counters(rule), LR:Queues(rule)
    if #counters == 0 and #queues == 0 then return end
    for key, r in pairs(self.rolls) do
        if r.live then
            r.accts = r.accts or {}
            local itemId = self.activeLoot and self.activeLoot.itemId
            for _, a in ipairs(counters) do r.accts[a.key] = P:RuleCounter(a, LR:CounterKey(a, key, itemId)) end
            for _, q in ipairs(queues) do r.accts[q.key] = P:QueuePos(q.key, key) end
        end
    end
end

----------------------------------------------------------------------
-- End rolling and display results
----------------------------------------------------------------------
-- `_byClick`: the End Rolling button, or the roll timer. Either way the winner line is the loot master's alone
-- (issue #638); the Give click says who received the item.
function LootMaster:EndRolling(_byClick)
    if not self.activeLoot then return end
    -- The rolls and the winner are the loot master's to read (issue #638); the raiders' popups show them.
    local say = function(lm, msg) lm:MLNote(msg) end

    self:StopListeningForRolls()
    self.restrictedRollers = nil

    self:StopRollTimer()

    -- Sort rolls: MS first (by wishlist order then roll), then OS (by roll)
    local sorted = {}
    for _, r in pairs(self.rolls) do
        if r.rollType ~= "PASS" then
            table.insert(sorted, r)
        end
    end

    -- In DKP the winner is who the ML window puts on top: highest DKP among MS, then the roll
    -- (issue #294). The announcement used to ignore DKP and name somebody else.
    -- The loot rule's order (issue #333): the same one the Master Loot window shows.
    local rule = self:Rule()
    self:InLootCore(self.RereadAccounts, self, rule)
    GuildOS.LootRule:Sort(sorted, rule)

    self.activeLoot.sortedResults = sorted
    self.activeLoot.ended = true

    -- The rolls this client drew for the raiders' buttons (issue #334), in one line for the raid's
    -- chat: whoever has no GuildOS sees every number the winner was picked from, as with /roll.
    local drawn = {}
    for _, r in ipairs(sorted) do
        if r.drawn and r.roll then
            drawn[#drawn + 1] = string.format("%s %s %d", r.name, r.rollType, r.roll)
        end
    end
    -- The answers whose /roll never came (ADR-0058): last of their answer, and the loot master is told who.
    local unseen = self:WaitingRolls()
    if unseen then
        table.sort(unseen)
        GuildOS:Print("|cffFF9900[Loot]|r " .. string.format(L["No roll seen from: %s. They rank last of their answer."],
            table.concat(unseen, ", ")))
    end
    if #drawn > 0 then
        local line = table.concat(drawn, ", ")
        if #line > ROLLS_LINE_MAX then line = line:sub(1, ROLLS_LINE_MAX):gsub(",[^,]*$", "") .. ", ..." end
        say(self, string.format(L["[Rolls] %s"], line), "RAID")
    end

    -- A rule whose items a council decides (issue #336): with more than one candidate the council
    -- votes, and the raid is told so in place of a winner. One candidate needs no vote.
    local Council = GuildOS.LootCouncil
    local council = Council and GuildOS.LootRule:Council(rule) and #sorted > 1 and self:IsMasterLooter()
    if council then
        if not self.activeLoot.council then
            local session = Council:Open(self.activeLoot, sorted, rule)
            say(self, string.format(L["[Council] %s: %d candidates, the council votes (%ds)"], self.activeLoot.link,
                #session.candidates, session.seconds), "RAID_WARNING")
        end
    elseif #sorted > 0 then
        -- Equal items (issue #772): the first of the order win one each, against the first who gets none.
        local copies = self:CopiesLeft()
        local runner, losers = sorted[copies + 1], {}
        for i = copies + 1, #sorted do losers[#losers + 1] = sorted[i] end
        for place = 1, math.min(copies, #sorted) do
            local winner = sorted[place]
            local wishStr = ""
            -- Hidden priorities (R21): the winner is named, the prio place that put them there is the loot master's.
            local hiddenPrio = self:PriosHidden()
            if winner.prioOrder and hiddenPrio then
                GuildOS:Print("|cff888888[" .. L["only you"] .. "]|r " .. winner.name
                    .. string.format(L[" [Official Prio #%d]"], winner.prioOrder))
            elseif winner.prioOrder then
                wishStr = string.format(L[" [Official Prio #%d]"], winner.prioOrder)
            elseif winner.softRes then
                -- Not said in the raid's chat when the site hides the sheet (R12).
                if not self:SheetHidden() then
                    wishStr = winner.softRes.hard and L[" [Hard Reserve]"] or L[" [Soft Reserve]"]
                end
            elseif winner.wishlist then
                wishStr = string.format(L[" [Wishlist #%d]"], winner.wishlist.order)
            end
            -- What put the winner ahead of the next candidate, when it was not the roll itself.
            local decided = GuildOS.LootRule:DecidedBy(winner, runner, rule)
            if place == 1 then self.activeLoot.decidedBy = decided end
            local reserveWhy = decided == "softres" or decided == "hardres"
            if decided and decided ~= "roll" and wishStr == "" and not (reserveWhy and self:SheetHidden())
               and not (decided == "prio" and hiddenPrio) then
                wishStr = string.format(L[" [by %s]"], GuildOS.LootRule:Label(decided))
            end
            -- The answer by its button's name, and what it asked for: the roll, the bid, or neither (#334).
            local label = self:AnswerLabel(winner.rollType)
            if winner.bid then
                say(self, string.format(L["[WINNER] %s - %s (bid %d)%s - %s"],
                    winner.name, label, winner.bid, wishStr, self.activeLoot.link), "RAID_WARNING")
            elseif winner.roll and GuildOS.LootRule:BonusOf(winner, rule) > 0 then
                -- The roll and what the bonus account added to it, each by itself (issue #337).
                say(self, string.format(L["[WINNER] %s - %s (%d + %d)%s - %s"], winner.name, label, winner.roll,
                    GuildOS.LootRule:BonusOf(winner, rule), wishStr, self.activeLoot.link), "RAID_WARNING")
            elseif winner.roll then
                say(self, string.format(L["[WINNER] %s - %s (%d)%s - %s"],
                    winner.name, label, winner.roll, wishStr, self.activeLoot.link), "RAID_WARNING")
            else
                say(self, string.format(L["[WINNER] %s - %s%s - %s"],
                    winner.name, label, wishStr, self.activeLoot.link), "RAID_WARNING")
            end
            -- The Plus One (ADR-0057): each one's +1 beside the winner and the runner-up of the same answer.
            local plusLine = self:PlusLine(winner, losers, rule)
            if plusLine then say(self, plusLine, "RAID") end
        end
        if copies > 1 and #sorted > 1 then
            local names = {}
            self.activeLoot.winners = {}
            for place = 1, math.min(copies, #sorted) do
                names[place] = standText(sorted[place].name, 48)
                self.activeLoot.winners[sorted[place].name] = true
            end
            self:SendEcho("WINNERS|" .. self.activeLoot.sid .. "|" .. table.concat(names, "|"))
        end
    else
        say(self, L["[Roll] No roll received for "] .. self.activeLoot.link, "RAID_WARNING")
        -- Nobody asked (issue #335): a rule with an exception for that sends the item where it says.
        -- With none, the loot master's Send to Disenchant button, as always.
        local loot = self.activeLoot
        local unclaimed = loot.item and GuildOS.LootRule:ExceptionFor(loot.baseRule or rule, loot.item, true)
        if unclaimed and unclaimed.to and self:IsMasterLooter() then
            self:SendToDestination(unclaimed, loot.link, loot.slot, loot.itemId, "norolls")
        end
    end

    local why = not council and self:WhyWon(sorted, rule)
    if why and self.activeLoot.sid then self:SendEcho("WHY|" .. self.activeLoot.sid .. "|" .. standText(why, WHY_MAX)) end

    -- The raiders' popups show how it ended (issue #633): who won, or that a council votes.
    self:SendStanding(council and "c" or "e", (not council and sorted[1]) and sorted[1].name or "")

    -- Refresh UI
    if self.rollFrame and self.rollFrame:IsShown() then
        self:RefreshRollFrame()
    end
end

-- The Plus One's line for the raid (ADR-0057): "[+1] X wins (+1: 0) over Y (+1: 2)", the runner-up being the
-- next candidate with the winner's answer. nil when the rule keeps no +1, the winner's answer is one it does
-- not order, or nobody contested it.
function LootMaster:PlusLine(winner, sorted, rule)
    local LR = GuildOS.LootRule
    local mine = LR:PlusOf(winner, rule)
    if not mine then return nil end
    for _, r in ipairs(sorted or {}) do
        if r ~= winner and r.rollType == winner.rollType then
            return string.format(L["[+1] %s wins (+1: %d) over %s (+1: %d)"], winner.name, mine, r.name,
                LR:PlusOf(r, rule) or 0)
        end
    end
    return nil
end

----------------------------------------------------------------------
-- Award loot to a player (Gargul-style two-path distribution)
----------------------------------------------------------------------
-- `free`: the item goes to a fixed destination (the bank, the disenchanter of an exception, issue
-- #335) and costs nobody anything.
function LootMaster:AwardLoot(playerName, silent, free)
    if not self.activeLoot then return end
    if not self:IsMasterLooter() then
        GuildOS:Print(L["You are not the Master Looter."])
        return
    end
    -- Everything the award reads and writes is the core's the item was announced under.
    return self:InLootCore(self.AwardLootNow, self, playerName, silent, free)
end

-- The slot of this corpse that holds `link`: the one it was announced in if it still does, else any other
-- (a second corpse opened since renumbers them). None: the item is not on the open corpse (audit L1).
function LootMaster:SlotOf(link, slot)
    if not (GetLootSlotLink and link) then return slot end
    if slot and GetLootSlotLink(slot) == link then return slot end
    for i = 1, (GetNumLootItems and GetNumLootItems() or 0) do
        if GetLootSlotLink(i) == link then return i end
    end
    return nil
end

-- The game gives a master-looted item a moment after GiveMasterLoot, or not at all (full bags, out of
-- range). The award is written only once the slot clears (audit L2), however late, until the loot window
-- closes (OnLootClosed: then nothing was written). After 5 s with the item still there the master looter
-- is told, and the wait goes on (launch blocker 4: a late delivery used to be dropped unrecorded).
function LootMaster:AwaitGive(slot, link, playerName, silent, free)
    local token = {}
    -- The item and answers given (L2): the award is recorded against them, even if activeLoot moved meanwhile.
    local loot, rolls = self.activeLoot, self.rolls
    -- Recorded from the game's event, with no click behind it: its raid lines go the way of SafeSendChatAuto.
    self.pendingGive = { slot = slot, link = link, player = playerName, token = token, finish = function()
        self.pendingGive = nil
        local cur, curRolls = self.activeLoot, self.rolls
        if cur == loot then return self:InLootCore(self.RecordAward, self, playerName, silent, free, true, nil, true) end
        -- L2: the roll was cancelled or replaced meanwhile: record the captured item all the same, then put
        -- back whatever is open now (its timers untouched).
        self.activeLoot, self.rolls = loot, rolls
        self:InLootCore(self.RecordAward, self, playerName, silent, free, true, cur ~= nil, true)
        self.activeLoot, self.rolls = cur, curRolls
    end }
    GuildOS.Compat.After(5, function()
        local p = self.pendingGive
        if p and p.token == token then
            p.late = true
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. string.format(L["%s has not left the corpse yet: %s may have full bags or be out of range. It is recorded if it arrives before the loot window closes."],
                link, playerName))
        end
    end)
end

function LootMaster:OnLootSlotCleared(slot)
    local p = self.pendingGive
    if not (p and p.slot == slot) then return end
    p.finish()
    -- The loot table says it arrived and goes on to the next item (issue #722).
    if self.rollFrame and self.rollFrame:IsShown() then self:RefreshRollFrame() end
end

function LootMaster:AwardLootNow(playerName, silent, free)
    if self.pendingGive then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Wait: the last item is still on its way to its winner."])
        return
    end
    local slot = self.activeLoot.slot
    local awarded = false

    -- Path 1: ML loot window open + ML API available -> GiveMasterLoot
    if self.lootWindowOpen and slot and GiveMasterLoot and GetMasterLootCandidate then
        -- Only ever the item that was rolled: another corpse open since would give whatever its slot holds.
        local link = self.activeLoot.link
        slot = self:SlotOf(link, slot)
        if not slot then
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. string.format(L["%s is not on the open corpse: open the one that holds it, or close the loot window to give it by trade."], link))
            return
        end
        self.activeLoot.slot = slot
        local numCandidates = 40
        local found, matches, listed = nil, 0, 0
        for i = 1, numCandidates do
            local candidateName = GetMasterLootCandidate(slot, i)
            if candidateName then
                listed = listed + 1
                -- Without the realm; on WoW: Forever the hyphen is the surname's ("Ana-Lima" is "Ana Lima").
                local cName = GuildOS:ShortName(candidateName) or candidateName
                if cName == playerName then
                    found, matches = i, 1
                    break
                elseif GuildOS.Client.has.surnames and self:WholeRollerName(cName, playerName) then
                    found, matches = i, matches + 1
                end
            end
        end
        -- The game lists who may take this item and the winner is not among them (offline, outside the
        -- instance): nothing is given, recorded or charged (audit L2). An empty list (a client whose API
        -- answers nothing) keeps the trade path below.
        if listed > 0 and matches == 0 then
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. string.format(L["%s cannot take %s from this corpse (offline, outside the instance or not eligible). Nothing was recorded."],
                playerName, link))
            return
        end
        -- An item handed out does not come back: a first name alone gives it only when it can be nobody
        -- else's. Two who share one go to the trade below (issue #48).
        if matches == 1 then
            GiveMasterLoot(slot, found)
            if GetLootSlotLink and GetLootSlotLink(slot) == link then
                return self:AwaitGive(slot, link, playerName, silent, free)
            end
            awarded = true
        end
    end
    local barred = not awarded and self:TradeBar(playerName)
    if barred then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. barred .. " " .. L["Nothing was recorded."])
        return
    end
    return self:RecordAward(playerName, silent, free, awarded)
end

-- Why an item outside the open corpse cannot go to `name` (issue #788), or nil: a trade needs both sides, and a
-- Self-Found character has none, loot of the raid included.
function LootMaster:TradeBar(name)
    local SF = GuildOS.SelfFound
    if not SF or name == GuildOS.Compat.PlayerName() then return nil end
    if SF:Me() then
        return L["You are Self-Found: give each item from the open corpse. What is in your bags cannot be traded to anyone."]
    elseif SF:Is(name) then
        return string.format(L["%s is Self-Found and cannot trade: only the open corpse can give them an item."], name)
    end
end

-- What an award writes: the trade when it was not given, the history, the points, the counters.
-- `other`: another roll is open now (L2, AwaitGive): its timers are not this award's to stop.
-- `byEvent`: recorded from LOOT_SLOT_CLEARED (AwaitGive), with no click behind it: its lines to the raid go
-- by SafeSendChatAuto, which WoW: Forever would otherwise drop (launch blocker 6).
function LootMaster:RecordAward(playerName, silent, free, awarded, other, byEvent)
    local say = byEvent and self.SafeSendChatAuto or self.SafeSendChat
    local itemLink = self.activeLoot.link
    -- The winner's answer, when the item was rolled for: what it costs and whether it counts for the
    -- +1 come from it (issue #334). An item given straight from the loot window has none.
    local LR = GuildOS.LootRule
    local rule = self:Rule()
    local row = self.rolls[GuildOS:GetPlayerKey(playerName)]
    local response = row and LR:Response(row.rollType, rule)
    -- Whom the winner beat: with equal items in the roll, not the others who win one (issue #772).
    local beaten, winning = self:Beaten(playerName, rule)
    -- A second copy to the same person is another award: the officers charge an award's name once.
    for _, g in ipairs(self.activeLoot.given or {}) do
        if g.award.player == playerName then self.activeLoot.sid = self:NewSessionId() break end
    end
    -- Default to 0 so the "%d" in the AWARD payload (and history record) never sees nil
    -- for malformed/non-item links. The receiver skips this field with "%d+", so 0 is safe.
    local itemId = self.activeLoot.itemId or 0

    -- Path 2: No ML API or loot window closed -> queue for trade
    if not awarded then
        local isMe = (playerName == GuildOS.Compat.PlayerName())
        if not isMe then
            self:QueueForTrade(playerName, itemLink, itemId)
        end
    end

    -- Gather extra context for history and broadcast
    local _, _, itemQuality = GuildOS.Compat.GetItemInfo(itemLink)
    itemQuality = itemQuality or 4
    local zoneName, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    local raidName = ""
    local RT = GuildOS.RaidTracker
    if RT and RT.RAID_INSTANCES then
        -- A raid no list knows (every one on WoW: Forever) by the name the game gives (#90).
        raidName = RT.RAID_INSTANCES[instanceID]
            or (instanceType == "raid" and RT:IsTracked(instanceID) and zoneName) or ""
    end
    -- Broadcast award (extended format: playerName|itemId|quality|raidName|itemLink)
    -- Peers with GuildOS will record this to their loot history after verifying
    -- the sender is an officer.
    -- The award's second goes first, in its own command (OnAwardAt): every officer's row of it has the same.
    local awardedAt = GetServerTime()
    self:SafeSendAddon(LootMaster.PREFIX, string.format("AWARDAT|%s|%d|%d", playerName, itemId, awardedAt), "RAID")
    local payload = string.format("AWARD|%s|%d|%d|%s|%s", playerName, itemId, itemQuality, raidName, itemLink)
    self:SafeSendAddon(LootMaster.PREFIX, payload, "RAID")

    -- Announce (skipped when silent=true, e.g. SendToDisenchanter already announced)
    if not silent then
        say(self, string.format(L["[Loot] %s delivered to %s"], itemLink, playerName), "RAID")
    end

    -- Save to LootMaster's own award log (for undo / ML reference)
    local lootCore = self.activeLoot.core
    local awardHistory = GuildOS.CoreManager and GuildOS.CoreManager:GetAwardHistory(lootCore)
                         or (GuildOS.db.lootMaster and GuildOS.db.lootMaster.awardHistory) or {}
    local award = {
        core = lootCore,   -- an undo gives back into the accounts the award took from
        pool = self.activeLoot.pool,   -- the pool they were (#352), whatever the group's setting is later
        link = itemLink,
        itemId = itemId,
        player = playerName,
        timestamp = awardedAt,
        received = awarded,
        -- What a later change of holder (issue #681) gives the new one by: the answer and the rule.
        answer = row and row.rollType or nil,
        ruleFp = rule and LR:Fingerprint(rule) or nil,
    }
    table.insert(awardHistory, 1, award)
    self.lastAwardCore = lootCore
    while #awardHistory > 200 do
        table.remove(awardHistory)
    end

    -- Record to the central loot history (ML-awarded items only, officer action), with why the winner
    -- got it (issue #336).
    local historyRow
    if GuildOS.LootTracker then
        local itemName = GuildOS.Compat.GetItemInfo(itemLink)
        historyRow = {
            why        = self:AwardWhy(playerName, rule, free),
            itemLink   = itemLink,
            itemName   = itemName or "",
            quality    = itemQuality,
            player     = playerName,
            playerKey  = GuildOS:GetPlayerKey(playerName),
            count      = 1,
            timestamp  = awardedAt,
            raid       = raidName,
            instanceID = instanceID,
            fromML     = true,
        }
        GuildOS.LootTracker:RecordMLAward(historyRow)
    end

    -- DKP: charge the winner when the guild runs the points system and a
    -- per-item cost is configured (cost 0 = informational standings only).
    -- A rule that names what the winner pays (their bid, issue #334) charges whatever the loot system.
    -- A master looter who is no officer charges nothing itself: the officers in the raid charge the item's
    -- price, told by WONPAY (launch blocker 5).
    local pointsReady = GuildOS.Points and GuildOS.Points.GetDB and GuildOS.Points:GetDB()
    local entryEffect = LR:EntryEffect(rule)
    local officer = GuildOS:IsOfficer()
    if pointsReady and not free and (GuildOS:LootSystemUsesPoints(self:System()) or LR:ChargeEffect(rule) or entryEffect) then
        local pKey = GuildOS:GetPlayerKey(playerName)
        -- The price to enter the roll (issue #309): everyone who asked pays it, and whoever lost gets
        -- part of it back. Only for the item that was rolled, and what each paid is kept for an undo.
        local rolled = officer and self.activeLoot and self.activeLoot.link == itemLink and self.activeLoot.sortedResults
        if rolled then
            -- Once a person, however many copies the roll gives (issue #772): whoever is about to win another
            -- pays as its winner, and whoever paid with an earlier copy does not again.
            local asked, settled = {}, {}
            for r in pairs(winning) do settled[GuildOS:GetPlayerKey(r.name)] = true end
            for _, g in ipairs(self.activeLoot.given or {}) do
                for _, p in ipairs(g.award.paid or {}) do settled[p.key] = true end
            end
            for _, r in ipairs(rolled) do
                local key = GuildOS:GetPlayerKey(r.name)
                if not settled[key] then asked[#asked + 1] = key end
            end
            -- The rule's own price and refund when it names them ("entry"), else the points' settings.
            local paid = GuildOS.Points:ChargeEntry(asked, pKey, GuildOS.Compat.GetItemInfo(itemLink) or itemLink,
                entryEffect and entryEffect.value, entryEffect and (entryEffect.refund or 0) * 100)
            if #paid > 0 then award.paid = paid end
        end
        -- The item's price: the guild's own for it, its GP in EPGP, else the one cost per item (#319).
        -- Then what the rule says of it (issue #334): the winner's bid, or one step over the bid they
        -- beat, and the share of it their answer pays (off spec for half, a free answer for nothing).
        -- The points history keeps both the bid and what was charged.
        -- A price that is a share of what the winner holds ("fraction", "all") reads the balance now.
        local cost = LR:PriceFor(row, beaten, GuildOS.Points:PriceOf(itemLink, self:System()), rule, GuildOS.Points:Get(pKey))
        if row and row.price then cost = row.price end   -- typed by the loot master (AwardByHand)
        if historyRow then historyRow.charged = cost end   -- read beside the item in Loot › History (issue #738)
        if cost > 0 then
            local reason = GuildOS.Compat.GetItemInfo(itemLink) or itemLink
            if row and row.bid then
                reason = string.format(L["%s (bid %d, paid %d)"], reason, row.bid, cost)
            end
            if officer then
                GuildOS.Points:Charge(pKey, cost, reason)
                -- What an undo gives back (issue #294).
                award.charged, award.chargedKey = cost, pKey
            elseif self.activeLoot.sid then
                cost = math.min(cost, PAY_MAX)
                local sid = self.activeLoot.sid
                -- What an undo asks the officers to give back, under the same op (UNPAY).
                award.pay = { sid = sid, cost = cost, at = awardedAt, player = playerName, itemId = itemId }
                self:SendPay("WONPAY", string.format("%s|%d|%s|%d|%d", sid, itemId, playerName, cost, awardedAt),
                    string.format(L["No officer in the raid confirmed charging %s %d points for %s: ask an officer to charge them."],
                        playerName, cost, itemLink))
            end
            if self:System() == "epgp" then
                say(self, string.format(L["[EPGP] %s +%d GP for %s"], playerName, cost, itemLink), "RAID")
            else
                say(self, string.format(L["[DKP] %s charged %d points for %s"],
                    playerName, cost, itemLink), "RAID")
            end
            -- Zero-sum (issue #337): what was charged goes back to whoever is in the raid, in equal
            -- shares, the winner's own among them. What each got is kept for an undo.
            if officer and LR:Splits(rule) then
                local shares = GuildOS.Points:Split(GuildOS.Points:RaidKeys(), cost,
                    string.format(L["Share of %s"], GuildOS.Compat.GetItemInfo(itemLink) or itemLink))
                if #shares > 0 then
                    award.split = shares
                    say(self, string.format(L["[DKP] %d points each to %d raiders for %s"],
                        shares[1].amount, #shares, itemLink), "RAID")
                end
            end
        end
    end

    -- What the award changes on the rule's counters and queues (CounterEffects). Whoever the loot master
    -- is. An item given with no answer (straight from the loot window) moves none.
    if pointsReady and response then
        local pKey = GuildOS:GetPlayerKey(playerName)
        local opBase = self:AwardOp(self.activeLoot.sid, itemId, pKey)
        -- Won against another candidate with the same answer (the Plus One's contested win, ADR-0057).
        local contested = LR:Contested(row, beaten)
        award.contested = contested
        self:CounterEffects(rule, response, pKey, opBase, award, itemId, contested,
            GuildOS.Compat.GetItemInfo(itemLink) or itemLink)
        -- A master looter who is no officer cannot tell the guild's accounts anything: the entries above
        -- stay on this client. The raid's officers hear who won with which answer and make the same
        -- entries themselves, under the same names, once (OnWonMessage).
        -- With the fingerprint of the rule the item was given by (audit L9): the officers apply that rule, not
        -- their own in force.
        if award.plus and opBase and not GuildOS:IsOfficer() then
            -- A rule whose +1 counts only a contested win says which this was ("|C" or "|U", ADR-0057). Only such a
            -- rule's WON carries it: a client from before reads no such rule, and drops nothing else.
            local plus = LR:PlusOne(rule)
            local tail = (plus and plus.effect.contested) and (contested and "|C" or "|U") or ""
            self:SafeSendAddon(LootMaster.PREFIX, string.format("WON|%s|%d|%s|%s|%s%s", self.activeLoot.sid, itemId,
                row.rollType, playerName, LR:Fingerprint(rule), tail), "RAID")
        end
    end

    if awarded then
        GuildOS:Print(itemLink .. L[" given to |cff00ff00"] .. playerName .. "|r")
    else
        GuildOS:Print(itemLink .. L[" awarded to |cff00ff00"] .. playerName .. L["|r - trade to deliver."])
    end

    -- Another copy of it to give, and somebody who asked for it (issue #772): the roll stays, with its answers.
    if self:CopyGiven(award, not free and row or nil) then return end
    self.activeLoot.delivered = true
    self.activeLoot = nil
    self.rolls = {}
    if other then return end
    -- Given before its time ran out: its timer and its /roll lines are over with it.
    self:StopListeningForRolls()
    self:StopRollTimer()
end

----------------------------------------------------------------------
-- What an award changes on the rule's counters, in the rule's order:
--   * "add" (the +1, issue #334): an answer that counts adds to the winner's counter;
--   * "reset": the winner's counter goes back to nothing (a wait that ends with the item);
--   * "charge" on a counter: a fixed figure or a share of it comes off, by the answer's cost;
--   * "bottom": the winner drops to the end of a queue (Suicide Kings, issue #337).
-- `opBase` names each entry after the award (AwardOp), so the master looter's client and every officer
-- who hears of the award make it once between them. `award` is the master looter's record of the award:
-- each move is kept on it for an undo, and only with it does a queue move, since a queue's order is the
-- master looter's client's to say. `itemId` is the item awarded: a bonus kept per item (issue #433)
-- moves on that item only.
----------------------------------------------------------------------
function LootMaster:AwardOp(sid, itemId, pKey)
    if not sid then return nil end
    return string.format("W%s-%d-%s", sid, itemId or 0, pKey)
end

-- `contested`: whether another candidate gave the winner's answer (the Plus One's "add" with `contested`
-- adds only then, ADR-0057). `reason` names the item on the counter's history line.
function LootMaster:CounterEffects(rule, response, pKey, opBase, award, itemId, contested, reason)
    local LR, P = GuildOS.LootRule, GuildOS.Points
    local made, moves = 0, 0
    -- Where the winner's figure on `acct` is kept: on the item itself for a bonus kept per item.
    local function keyOf(acct) return LR:CounterKey(acct, pKey, itemId, rule) end
    -- What the winner holds on `acct`, in the counter's own scope (a shared +1 is the elenco's).
    local function has(acct) return P:RuleCounter(LR:Counter(acct, rule), keyOf(acct)) end
    -- One entry moves a counter by a hundred at most (Points): a larger move takes several.
    local function move(acct, delta)
        local counter = LR:Counter(acct, rule)
        local reset = P.ResetOf(counter)
        local core = P:CounterCore(counter)
        local key = keyOf(acct)
        while delta ~= 0 do
            local step = math.max(-100, math.min(100, delta))
            moves = moves + 1
            local e = P:InCore(core, P.AddCounter, P, acct, key, step, reset, nil, opBase and (opBase .. "." .. moves) or nil, reason)
            if not e then return end
            made = made + 1
            if award then
                award.plus = award.plus or {}
                award.plus[#award.plus + 1] = { acct = e.acct, key = key, value = step, reset = e.rs, per = e.per, core = core }
            end
            delta = delta - step
        end
    end
    for _, effect in ipairs(rule.effects or {}) do
        local counter = LR:Counter(effect.acct, rule)
        local bonus = counter and counter.type == "bonus"
        if effect.k == "add" and response.plus and LR:AddsFor(effect, contested) then
            -- An account with a cap (a bonus, issue #337) never grows past it.
            local value = effect.value
            if counter and counter.cap then
                value = math.min(value, math.max(0, counter.cap - has(effect.acct)))
            end
            move(effect.acct, value)
        elseif effect.k == "reset" and counter then
            move(effect.acct, -has(effect.acct))
        elseif effect.k == "charge" and counter and (response.plus or not bonus) then
            -- A bonus account is charged only when the winning answer used it (karma: lose half).
            move(effect.acct, -LR:CounterCharge(effect, has(effect.acct), response))
        elseif effect.k == "bottom" and response.plus and award then
            -- When the answer is one that counts: an off spec roll moves nobody.
            local queue = LR:Queue(effect.acct, rule)
            local moved = queue and P:QueueBottom(effect.acct, pKey, P:RaidKeys(), queue.frozen)
            if moved then
                award.queue = award.queue or {}
                award.queue[#award.queue + 1] = moved
            end
        end
    end
    return made
end

-- The rule with fingerprint `fp` among those this client holds (audit L9): the one in force, the raid night's,
-- the guild's, and each core's. nil when none has it.
function LootMaster:RuleByFingerprint(fp)
    local LR, CM = GuildOS.LootRule, GuildOS.CoreManager
    -- L9: the counters' fingerprint, or the whole rule's a master looter on a version before sends.
    local function match(rule)
        return rule and (LR:Fingerprint(rule) == fp or LR:FingerprintWhole(rule) == fp) and rule or nil
    end
    local found = match(LR:Active()) or match(LR:Night()) or match(LR:For(""))
        or (CM and CM.GetActiveName and match(LR:For(CM:GetActiveName() or "")))
    if found then return found end
    for name in pairs(GuildOS.db and GuildOS.db.cores or {}) do
        found = type(name) == "string" and name ~= "" and match(LR:For(name))
        if found then return found end
    end
    return nil
end

-- An officer's side: the raid's master looter, who is no officer, gave an item to `player` for the
-- answer `key`. This client makes the counter entries that award makes, by its own rule in force and its
-- own figures, and tells the guild, as it would for an award of its own; the entries carry the award's
-- name, so several officers in the raid add up to one. Read from the raid's master looter alone, and
-- only for a raider and an answer this client knows. Queues are not moved from here.
----------------------------------------------------------------------
-- The award's own second (launch blocker 2). The master looter sends "AWARDAT|player|itemId|awardedAt" just
-- before its AWARD; an officer's client records that AWARD at that second. Should the AWARD come first, the
-- row just recorded from it is set to that second. A client from before never sends one: the receiver's own
-- clock, as before.
----------------------------------------------------------------------

function LootMaster:OnAwardAt(rest, sender)
    if fromMe(sender) then return end
    local player, itemId, at = rest:match("^([^|]+)|(%d+)|(%d+)$")
    at = tonumber(at)
    if not player or #player > 64 or not at or math.abs(at - GetServerTime()) > AWARD_AT_DRIFT then return end
    itemId = tonumber(itemId)
    local heard = self.heardAward
    if heard and heard.sender == sender and heard.player == player and heard.itemId == itemId
        and GetServerTime() - heard.at <= AWARD_AT_WINDOW then
        heard.entry.timestamp = at
        self.heardAward = nil
        return
    end
    self.awardAt = { sender = sender, player = player, itemId = itemId, ts = at, at = GetServerTime() }
end

-- The awardedAt the master looter `sender` sent for this AWARD of `link` to `player`, once; nil without one.
function LootMaster:TakeAwardAt(sender, player, link)
    local a = self.awardAt
    if not a then return nil end
    self.awardAt = nil
    if a.sender == sender and a.player == player and a.itemId == tonumber(link:match("item:(%d+)"))
        and GetServerTime() - a.at <= AWARD_AT_WINDOW then
        return a.ts
    end
    return nil
end

----------------------------------------------------------------------
-- A master looter who is no officer (launch blocker 5) cannot charge anybody: its client tells the raid
-- "WONPAY|sid|itemId|player|cost|awardedAt" and each officer there charges it, under one op named after the
-- award (AwardOp and its second), so between them the winner pays once. Only for the roll this client
-- heard that master looter announce, and once, as WON. Its own command: one more field on WON would make a
-- client from before drop the WON whole, and its counters with it.
----------------------------------------------------------------------

function LootMaster:PayOp(sid, itemId, pKey, at)
    local base = self:AwardOp(sid, itemId, pKey)
    return base and string.format("%X-%s-pay", at, base) or nil
end

-- The master looter's side: `cmd` (WONPAY or UNPAY) with `rest`, sent now and again every PAY_RESEND seconds
-- until an officer confirms it (PAYACK, the same `cmd|rest`); after PAY_TRIES sends `unheard` is printed.
-- A message lost on the way, or sent while no officer listened, is never a charge silently missed.
function LootMaster:SendPay(cmd, rest, unheard)
    local key = cmd .. "|" .. rest
    self.pendingPays = self.pendingPays or {}
    local p = { tries = 1 }
    self.pendingPays[key] = p
    self:SafeSendAddon(LootMaster.PREFIX, key, "RAID")
    local function again()
        if not (self.pendingPays and self.pendingPays[key] == p) then return end
        if p.tries >= PAY_TRIES then
            self.pendingPays[key] = nil
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. unheard)
            return
        end
        p.tries = p.tries + 1
        self:SafeSendAddon(LootMaster.PREFIX, key, "RAID")
        GuildOS.Compat.After(PAY_RESEND, again)
    end
    GuildOS.Compat.After(PAY_RESEND, again)
end

-- A WONPAY or UNPAY read: from the raid's master looter who is no officer, to an officer who is not it. Returns
-- the winner's key, the cost, the award's op and the item's name, or nil. Keyed by the award (AwardOp and
-- its second), not by the announce this client heard: an award given after the next item was announced, or
-- given with no announce at all, is charged all the same, and once.
function LootMaster:ReadPay(rest, sender)
    if self:IsMasterLooter() or not GuildOS:IsOfficer() or not self:IsFromMasterLooter(sender) then return nil end
    if GuildOS:IsOfficerByName(sender) then return nil end   -- an officer charges by itself, by the officers' sync
    local P = GuildOS.Points
    if not (P and P.GetDB and P:GetDB()) or #rest > 140 then return nil end
    local sid, itemId, player, cost, at = rest:match("^(%x+)|(%d+)|([^|]+)|(%d+)|(%d+)$")
    if not sid or #sid > 8 or #itemId > 9 then return nil end
    cost, at = tonumber(cost), tonumber(at)
    if not cost or cost < 1 or cost > PAY_MAX or math.abs(at - GetServerTime()) > AWARD_AT_DRIFT then return nil end
    local name = self:RaidRollerName(player)
    if not name then return nil end
    local pKey = GuildOS:GetPlayerKey(name)
    local heard = self.heard
    local link = heard and heard.sid == sid and heard.link
    local item = (link and GuildOS.Compat.GetItemInfo(link)) or link or GuildOS.Compat.GetItemInfo(tonumber(itemId))
        or ("item:" .. itemId)
    return pKey, cost, self:PayOp(sid, tonumber(itemId), pKey, at), item
end

function LootMaster:OnWonPayMessage(rest, sender)
    local pKey, cost, op, item = self:ReadPay(rest, sender)
    if not pKey then return end
    local e = GuildOS.Points:Charge(pKey, cost, item, op)
    self:SafeSendAddon(LootMaster.PREFIX, "PAYACK|WONPAY|" .. rest, "RAID")
    return e
end

-- An undo of a WONPAY (launch blocker 5): what that op charged here goes back, once among the officers (its
-- own op), and only if this client charged it.
function LootMaster:OnUnpayMessage(rest, sender)
    local pKey, cost, op, item = self:ReadPay(rest, sender)
    if not pKey then return end
    local P = GuildOS.Points
    local pool = P:Pool()
    -- Confirmed only by an officer that held the charge and so gave it back (now or before): one that never
    -- charged it stays silent, and the master looter keeps asking until one that did answers.
    if not pool.appliedOps[op] then return nil end
    local e
    if not pool.appliedOps[op .. "-undo"] then
        for _, l in ipairs(pool.log or {}) do
            if l.op == op and tonumber(l.delta) then cost = math.abs(l.delta) break end
        end
        e = P:Refund(pKey, cost, L["Undo: "] .. item, op .. "-undo")
        if not e then return nil end
    end
    self:SafeSendAddon(LootMaster.PREFIX, "PAYACK|UNPAY|" .. rest, "RAID")
    return e
end

-- Said to a master looter who is no officer when an item it announces costs points (launch blocker 5): its
-- client charges nothing, the officers in the raid do (WONPAY). Once a session.
function LootMaster:WarnNotOfficer(rule, system)
    if self.warnedNotOfficer or GuildOS:IsOfficer() then return end
    local LR = GuildOS.LootRule
    if not (GuildOS:LootSystemUsesPoints(system) or LR:ChargeEffect(rule) or LR:EntryEffect(rule)) then return end
    self.warnedNotOfficer = true
    GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["You are not an officer: the points an item costs are charged by the officers in the raid who run GuildOS. With none of them here, nobody is charged."])
end

function LootMaster:OnWonMessage(rest, sender)
    if self:IsMasterLooter() or not GuildOS:IsOfficer() or not self:IsFromMasterLooter(sender) then return end
    -- An officer's own award reaches the guild by the officers' sync: nothing to do for it here.
    if GuildOS:IsOfficerByName(sender) then return end
    local P = GuildOS.Points
    if not (P and P.GetDB and P:GetDB()) or #rest > 130 then return end
    -- The rule's fingerprint comes last (audit L9); a WON from a master looter on a version from before has
    -- none and is read as before, by this client's rule in force.
    local sid, itemId, key, player, fp, how = rest:match("^(%x+)|(%d+)|([A-Z0-9]+)|([^|]+)|(%x%x%x%x%x%x%x%x)|([CU])$")
    if not sid then sid, itemId, key, player, fp = rest:match("^(%x+)|(%d+)|([A-Z0-9]+)|([^|]+)|(%x%x%x%x%x%x%x%x)$") end
    if not sid then sid, itemId, key, player = rest:match("^(%x+)|(%d+)|([A-Z0-9]+)|([^|]+)$") end
    if not sid or #sid > 8 or #itemId > 9 or #key > 8 then return end
    -- Only for the roll this client heard that master looter announce, and once: a WON for a roll
    -- that never was, or the same one again under another id, would write the guild's counters at will.
    local heard = self.heard
    if not (heard and heard.sid == sid and heard.sender == sender) or heard.won then return end
    heard.won = true
    local name = self:RaidRollerName(player)
    if not name then return end
    local rule = GuildOS.LootRule:Active()
    if fp then
        rule = self:RuleByFingerprint(fp)
        if not rule then
            -- The master looter gave it by a rule this client does not hold (an old copy of the guild's, a
            -- core's this client never heard): counters moved by a guess would be wrong, so none are, and
            -- the officer is told.
            GuildOS:Print(string.format(L["%s awarded an item by a loot rule this client does not have: %s's counters were not changed here."],
                GuildOS:ShortName(sender) or sender, name))
            return
        end
    end
    local response = GuildOS.LootRule:Response(key, rule)
    if not response then return end
    local pKey = GuildOS:GetPlayerKey(name)
    -- A contested win as the master looter saw it; with no word of it (a WON of before), a win is taken as
    -- contested, as every win counted before the Plus One.
    local link = heard.link
    self:CounterEffects(rule, response, pKey, self:AwardOp(sid, tonumber(itemId), pKey), nil, tonumber(itemId), how ~= "U",
        (link and GuildOS.Compat.GetItemInfo(link)) or link)
end

----------------------------------------------------------------------
-- The record of the award being made (issue #336): the rule, the candidates in its order with what
-- each criterion compared, and what decided. Built before the award changes any account, so the
-- figures are the ones the order was read from.
----------------------------------------------------------------------
function LootMaster:AwardWhy(playerName, rule, free)
    local LR = GuildOS.LootRule
    local loot = self.activeLoot or {}
    local sorted = loot.sortedResults
    if not sorted then
        -- Given before the roll ended, or with no roll at all: whoever has answered so far.
        sorted = {}
        for _, r in pairs(self.rolls) do
            if r.rollType ~= "PASS" then sorted[#sorted + 1] = r end
        end
        LR:Sort(sorted, rule)
    end
    -- Given by hand (issue #738): the answer the loot master chose, before whoever rolled; the sorted answers
    -- themselves stay as the roll left them, since they say who pays to enter.
    local hand = self.rolls[GuildOS:GetPlayerKey(playerName)]
    if hand and hand.hand and not free then
        local list = { hand }
        for _, r in ipairs(sorted) do if r.name ~= playerName then list[#list + 1] = r end end
        sorted = list
    else
        hand = nil
    end
    -- With equal items (issue #772) the winner is set against whom they beat, not the others who win one.
    local against = sorted
    if (loot.copies or 1) > 1 and not (free or hand) then
        local _, winning = self:Beaten(playerName, rule)
        local still = self:StillAsking(rule)
        local place = 99
        for i, r in ipairs(still) do if r.name == playerName then place = i end end
        if place <= self:CopiesLeft() then
            against = { still[place] }
            for i, r in ipairs(still) do if i ~= place and not winning[r] then against[#against + 1] = r end end
        else
            against = {}   -- the loot master's own pick
        end
    end
    local decidedBy = (free or hand) and "ml" or LR:WhyDecided(playerName, against, rule)
    -- A council's vote: awarding ends it, and the record keeps the votes whoever decided in the end.
    local votes
    local Council, session = GuildOS.LootCouncil, loot.council
    if Council and session and not free then
        if session.open then Council:Close("ml") end
        decidedBy, votes = Council:DecidedBy(session, playerName), Council:Record(session)
    end
    return LR:Why({
        rule = rule, ruleAt = loot.ruleAt or LR:Stamp(), winner = playerName,
        sorted = free and {} or sorted, decidedBy = decidedBy,
        exception = loot.exception and LR:ExceptionLabel(loot.exception) or nil, votes = votes,
    })
end

----------------------------------------------------------------------
-- Undo (issue #294): the last award, taken back. The item is no longer anybody's in the loot
-- history (here and, by the UNDO message, on the other officers' clients), the points it cost go
-- back, the +1 it counted comes off (issue #334), and a trade not yet made is dropped. Officer only;
-- one award at a time, newest first.
----------------------------------------------------------------------
local UNDO_MATCH_WINDOW = 600   -- seconds: a peer recorded the award on its own clock

-- Forget a recorded award: the newest entry for this player and item within the window.
local function forgetAward(player, itemId, at)
    local history = GuildOS.db.lootHistory or {}
    for i, e in ipairs(history) do
        local id = tonumber(e.itemLink and e.itemLink:match("item:(%d+)")) or tonumber(e.itemId)
        if e.fromML and e.player == player and id == itemId
            and math.abs((tonumber(e.timestamp) or 0) - at) <= UNDO_MATCH_WINDOW then
            table.remove(history, i)
            return true
        end
    end
    return false
end
LootMaster.ForgetAward = forgetAward

-- The newest award not undone yet, and its place in the log.
-- Looked for in the active core's log and in the log of the core this client last awarded in: an item
-- given in the core it was announced under, after another became the raid's, is still the last award.
function LootMaster:LastAward()
    local CM = GuildOS.CoreManager
    local best
    local function look(history)
        for _, a in ipairs(history or {}) do
            if not a.undone then
                if not best or (a.timestamp or 0) > (best.timestamp or 0) then best = a end
                return
            end
        end
    end
    if CM and self.lastAwardCore ~= nil then look(CM:GetAwardHistory(self.lastAwardCore)) end
    look(CM and CM:GetAwardHistory() or (GuildOS.db.lootMaster and GuildOS.db.lootMaster.awardHistory))
    return best
end

-- Returns the award taken back, or nil and why.
function LootMaster:UndoLastAward()
    local award = self:LastAward()
    -- A master looter who is no officer undoes its own award that the officers charged (WONPAY): they give
    -- the points back (UNPAY). Nothing else of the accounts is its to touch.
    local byOfficers = not GuildOS:IsOfficer()
    if byOfficers and not (award and award.pay) then return nil, L["Only an officer can undo an award."] end
    if not award then return nil, L["No award to undo."] end
    -- Its core is gone from this client (closed): what the award took has nowhere to go back to, and
    -- never into the guild's own accounts.
    local CM = GuildOS.CoreManager
    if CM and CM.HasPool and not CM:HasPool(award.pool or award.core) then
        return nil, L["The core that item was given in is no longer here: there is nothing to give back into."]
    end
    award.undone = true
    self:CopyBack(award)
    forgetAward(award.player, award.itemId, award.timestamp)
    -- Into the accounts of the core the award was made in (issue #338), whatever core is the raid's now.
    local function giveBack()
        -- Given back as it was taken: never held to a cap, and off the GP in EPGP (issues #309, #319).
        local undoLabel = L["Undo: "] .. (GuildOS.Compat.GetItemInfo(award.link) or award.link)
        if award.charged and award.charged > 0 and award.chargedKey and GuildOS.Points then
            GuildOS.Points:Refund(award.chargedKey, award.charged, undoLabel)
        end
        -- And what each roller paid to enter the roll.
        for _, paid in ipairs(GuildOS.Points and award.paid or {}) do
            GuildOS.Points:Refund(paid.key, paid.amount, undoLabel)
        end
        -- And the +1 it counted (issue #334), off the night it was added in.
        for _, plus in ipairs(GuildOS.Points and award.plus or {}) do
            GuildOS.Points:InCore(plus.core, GuildOS.Points.AddCounter, GuildOS.Points, plus.acct, plus.key, -plus.value,
                plus.reset, plus.per, nil, L["Undo: "] .. (GuildOS.Compat.GetItemInfo(award.link) or award.link or ""))
        end
        -- And what it shared among the raid (zero-sum) and the place it took in a queue (issue #337).
        if GuildOS.Points and award.split then GuildOS.Points:UndoSplit(award.split, undoLabel) end
        for i = #(GuildOS.Points and award.queue or {}), 1, -1 do
            GuildOS.Points:QueueUndo(award.queue[i])
        end
        -- A client from before EPGP's two sides reads what an undo gives back as EP earned, where it
        -- comes off the GP: the snapshot sets it right there, as it does after a decay, and only while
        -- one is around (Points:OldSidesHeard).
        if GuildOS.Points and GuildOS.Points:GetMode() == "epgp" and (award.charged or award.paid or award.split)
            and GuildOS.Points:OldSidesHeard() then
            GuildOS.Points:BroadcastSnapshot(nil, "sides")
        end
    end
    local P = GuildOS.Points
    if byOfficers then
        local pay = award.pay
        self:SendPay("UNPAY", string.format("%s|%d|%s|%d|%d", pay.sid, pay.itemId, pay.player, pay.cost, pay.at),
            string.format(L["No officer in the raid confirmed giving back %d points to %s for %s: ask an officer to give them back."],
                pay.cost, pay.player, award.link))
    elseif P and award.pool ~= nil and P.InPool then
        P:InPool(award.pool, giveBack)   -- the pool the award took from (#352)
    elseif P and P.InCore then
        P:InCore(award.core, giveBack)
    else
        giveBack()
    end
    for i = #(self.pendingTrades or {}), 1, -1 do
        local t = self.pendingTrades[i]
        if t.player == award.player and t.itemId == award.itemId then
            self:WarnStillInTrade(t.player, t.link)
            table.remove(self.pendingTrades, i)
            self:HandoverChanged()
            break
        end
    end
    self:SafeSendAddon(LootMaster.PREFIX, string.format("UNDO|%s|%d|%d", award.player, award.itemId, award.timestamp), "RAID")
    self:SafeSendChat(string.format(L["[Loot] Award of %s to %s undone"], award.link, award.player), "RAID")
    return award
end

----------------------------------------------------------------------
-- Change who got an item (issue #681): A was given it and traded it on to B (a wrong click, B needed it
-- more). An officer says so here, and the award becomes B's: what A was charged goes back to A and B is
-- charged the same; the rule's counters and queue moves come off A and go to B, by the answer the item
-- was won with; the loot history row, here and on the other officers' clients (MOVE), names B and keeps
-- who held it before (`movedFrom`), so the site moves its row too. What each roller paid to enter the
-- roll and the zero-sum shares stay as they were: those were the roll's, not the winner's.
----------------------------------------------------------------------

-- The loot history row of an award: the newest for `player` and the item within the window.
local function awardRow(player, itemId, at)
    for _, e in ipairs(GuildOS.db.lootHistory or {}) do
        local id = tonumber(e.itemLink and e.itemLink:match("item:(%d+)")) or tonumber(e.itemId)
        if e.fromML and e.player == player and id == itemId
            and math.abs((tonumber(e.timestamp) or 0) - at) <= UNDO_MATCH_WINDOW then
            return e
        end
    end
    return nil
end

-- The row (or award) now names `to`; `fromKey` joins the keys of whoever held it before, oldest first.
local function renameHolder(row, to, toKey, fromKey)
    local before = {}
    for _, k in ipairs(type(row.movedFrom) == "table" and row.movedFrom or {}) do
        if k ~= toKey then before[#before + 1] = k end
    end
    if fromKey and fromKey ~= toKey then before[#before + 1] = fromKey end
    row.movedFrom = #before > 0 and before or nil
    row.player = to
    if row.playerKey ~= nil or row.fromML then row.playerKey = toKey end
end

-- Rename the loot history row of an award from `from` to `to` (both short names). True when one was found.
function LootMaster.MoveAwardRow(from, itemId, at, to)
    local row = awardRow(from, itemId, at)
    if not row then return false end
    renameHolder(row, to, GuildOS:GetPlayerKey(to), row.playerKey or GuildOS:GetPlayerKey(from))
    if GuildOS.Companion and GuildOS.Companion.MarkChanged then GuildOS.Companion:MarkChanged() end
    return true
end

-- The answer to "can this award be moved?": nil when it can, else why not.
function LootMaster:WhyNotMove(award, to)
    if not GuildOS:IsOfficer() then return L["Only an officer can change who got an item."] end
    if type(award) ~= "table" or award.undone then return L["That award is no longer there."] end
    if not to or to == "" or to == award.player then return L["Pick who has the item now."] end
    -- Charged by the officers for a master looter who is no officer: the charge is theirs, not this client's.
    if award.pay then return L["The officers in the raid charged this item: undo it and give it again."] end
    local CM = GuildOS.CoreManager
    if CM and CM.HasPool and not CM:HasPool(award.pool or award.core) then
        return L["The core that item was given in is no longer here: there is nothing to give back into."]
    end
    return nil
end

-- Returns the award, now `to`'s, or nil and why.
function LootMaster:MoveAward(award, to)
    to = to and (GuildOS:ShortName(to) or to)
    local why = self:WhyNotMove(award, to)
    if why then return nil, why end
    local from = award.player
    local fromKey, toKey = GuildOS:GetPlayerKey(from), GuildOS:GetPlayerKey(to)
    local item = GuildOS.Compat.GetItemInfo(award.link) or award.link or ""
    local outLabel = string.format(L["Moved to %s: %s"], to, item)
    local inLabel = string.format(L["From %s: %s"], from, item)
    local P = GuildOS.Points
    local function move()
        -- The price: back to A, onto B, the same figure (in EPGP, off A's GP and onto B's).
        if award.charged and award.charged > 0 and award.chargedKey then
            P:Refund(award.chargedKey, award.charged, outLabel)
            P:Charge(toKey, award.charged, inLabel)
            award.chargedKey = toKey
        end
        -- The counters and the queue: A's moves taken back, as an undo does.
        local old = award.plus
        for _, plus in ipairs(old or {}) do
            P:InCore(plus.core, P.AddCounter, P, plus.acct, plus.key, -plus.value, plus.reset, plus.per, nil, outLabel)
        end
        for i = #(award.queue or {}), 1, -1 do P:QueueUndo(award.queue[i]) end
        award.plus, award.queue = nil, nil
        -- Then B's, by the rule and the answer the item was won with. An award from before this kept neither:
        -- the same figures A's counters moved go onto B's.
        local LR = GuildOS.LootRule
        local rule = award.ruleFp and self:RuleByFingerprint(award.ruleFp)
        local response = rule and award.answer and LR:Response(award.answer, rule)
        if response then
            self:CounterEffects(rule, response, toKey, nil, award, award.itemId, award.contested, inLabel)
        else
            for _, plus in ipairs(old or {}) do
                local key = (plus.key == fromKey and toKey)
                    or (type(plus.key) == "string" and plus.key:sub(1, #fromKey + 1) == fromKey .. "#"
                        and (toKey .. plus.key:sub(#fromKey + 1)))
                local e = key and P:InCore(plus.core, P.AddCounter, P, plus.acct, key, plus.value, plus.reset, plus.per, nil, inLabel)
                if e then
                    award.plus = award.plus or {}
                    award.plus[#award.plus + 1] = { acct = e.acct, key = key, value = plus.value, reset = e.rs, per = e.per, core = plus.core }
                end
            end
        end
        -- As an undo: a client from before EPGP's two sides is set right by a snapshot.
        if P:GetMode() == "epgp" and award.charged and P:OldSidesHeard() then
            P:BroadcastSnapshot(nil, "sides")
        end
    end
    if P and P.GetDB and P:GetDB() then
        if award.pool ~= nil and P.InPool then
            P:InPool(award.pool, move)
        elseif P.InCore then
            P:InCore(award.core, move)
        else
            move()
        end
    end
    self.MoveAwardRow(from, award.itemId, award.timestamp, to)
    renameHolder(award, to, toKey, fromKey)
    -- A trade not made yet goes to B instead.
    for _, t in ipairs(self.pendingTrades or {}) do
        if t.player == from and t.itemId == award.itemId then
            self:WarnStillInTrade(from, t.link)
            t.player = to
            self:HandoverChanged()
            break
        end
    end
    self:SafeSendAddon(LootMaster.PREFIX, string.format("MOVE|%s|%d|%d|%s", from, award.itemId or 0, award.timestamp or 0, to), "RAID")
    self:SafeSendChat(string.format(L["[Loot] %s moved from %s to %s"], award.link, from, to), "RAID")
    return award
end

----------------------------------------------------------------------
-- Schedule RAID_WARNING countdown messages at key thresholds
-- so the raid knows when time is about to run out.
-- Only the ML sends these (called from DoNormalAnnounce/StartRestrictedRoll).
----------------------------------------------------------------------
-- Whether `/guildos probe chat` measured, on this build, that a chat line sent from a timer is dropped.
function LootMaster:TimerChatBlocked()
    local run = type(GuildOSDB) == "table" and GuildOSDB.probeChat
    if type(run) ~= "table" or run.needsClick ~= true then return false end
    return run.build == nil or tostring(run.build) == tostring(GuildOS.Client.build)
end

-- `left`: the seconds left, when the roll got more time (issue #722); the warnings of before then stay silent.
function LootMaster:ScheduleCountdownWarnings(left)
    -- WoW: Forever too (#640): the maintainer sees the raid warnings go out in raids there, so the countdown goes
    -- the same way on every client. Only a `/guildos probe chat` measured on this very build that dropped its timer
    -- line keeps it off; the raiders' popup has its own bar either way.
    if GuildOS.Compat.NeedsClick() and self:TimerChatBlocked() then return end
    local dur = left or self:RollTime()
    local sid = self.activeLoot and self.activeLoot.sid   -- the warnings are this roll's alone
    local clock = self.activeLoot and (self.activeLoot.clock or 0) + 1   -- and this countdown's
    if self.activeLoot then self.activeLoot.clock = clock end
    local warnings = { 5, 3, 2, 1 }   -- the numbers alone (issue #638)
    for _, t in ipairs(warnings) do
        if dur > t then
            local secs = t  -- capture for closure
            C_Timer.After(dur - secs, function()
                local loot = LootMaster.activeLoot
                if loot and loot.sid == sid and loot.clock == clock and not loot.ended then
                    LootMaster:SafeSendChat(tostring(secs), "RAID_WARNING")
                end
            end)
        end
    end
end

----------------------------------------------------------------------
-- Cancel current rolling session
----------------------------------------------------------------------
function LootMaster:CancelRolling()
    self:StopListeningForRolls()
    self.restrictedRollers = nil
    self:StopRollTimer()
    if self.activeLoot then
        -- A council's vote on it (issue #336) is over too.
        if self.activeLoot.council and GuildOS.LootCouncil then GuildOS.LootCouncil:Close("cancel") end
        self:SafeSendChat(L["[Loot] Roll cancelled: "] .. self.activeLoot.link, "RAID")
        if self.activeLoot.sid and not self.activeLoot.ended then self:SendStanding("x") end
        self.activeLoot.delivered = true
    end
    self.activeLoot = nil
    self.rolls = {}

    if self.rollFrame and self.rollFrame:IsShown() then
        self:RefreshRollFrame()
    end
end

----------------------------------------------------------------------
-- Raider: perform /roll (MS = 1-100, OS = 1-99).
-- The ML captures the result via CHAT_MSG_SYSTEM — no addon comm needed.
----------------------------------------------------------------------
function LootMaster:SendMyRoll(rollType)
    if rollType == "MS" then
        RandomRoll(1, 100)
    elseif rollType == "OS" then
        RandomRoll(1, 99)
    end
    -- PASS: nothing to send — simply not rolling is sufficient
end

----------------------------------------------------------------------
-- UI: Roll popup for raiders — shown on ANNOUNCE (GuildOS ML session only).
-- Displays the item link, the local player's own prio/wishlist
-- position, and the full priority list so everyone can see who
-- has priority without having to ask.
-- `ask` (issue #334): what the loot master's ASK said of the rule, when
-- one came with the announce. The buttons are then the rule's, and a
-- click answers by the addon (SendAnswer). Without it (a loot master on
-- a version from before, or the settings' test) the buttons are MS, OS
-- and Pass, by /roll, as always.
----------------------------------------------------------------------
-- An edit box of the loot windows: the shared field (#371). Its text was gold on a gold edge; the edge
-- now turns gold only while it has the keyboard.
local function lootEditBox(parent, width, numeric, maxLetters)
    return GuildOS.UI:CreateInput(parent, width, 22, { numeric = numeric and true or nil, max = maxLetters })
end

-- The rule's buttons at the foot of the roll popup, a box for the bid when an answer asks for one and
-- one for the note when an answer needs it. Returns how much taller than the MS / OS / Pass row they
-- are, for the popup to grow by.
-- `holder` (default f) is where they are made: the popup keeps one holder per shape of answers (#449), while
-- f is the popup an answer closes and that carries highText, replyText and answerBoxes.
function LootMaster:BuildAnswerControls(f, ask, itemLink, width, foot, holder)
    local C, UI = GuildOS.Colors, GuildOS.UI
    holder = holder or f
    local MARGIN, GAP, ROW, FOOT = 15, 6, 30, foot or 12
    local bidBox, noteBox, replyText

    local function label(text, x, y)
        local t = holder:CreateFontString(nil, "OVERLAY")
        GuildOS:ApplyFont(t, 10)
        t:SetPoint("BOTTOMLEFT", x, y + 5)
        t:SetTextColor(C.silver.r, C.silver.g, C.silver.b)
        t:SetText(text)
        return t
    end

    local function answer(r, place)
        local bid = 0
        if r.ask == "bid" then
            bid = bidBox and tonumber(bidBox:GetText())
            if not bid then
                replyText:SetText(L["Type your bid first."])
                return
            end
        end
        local note = noteBox and strtrim(noteBox:GetText() or "") or ""
        if r.note and note == "" then
            GuildOS:Print(L["That answer needs a note."])
            return
        end
        -- A roll answer rolls the game's /roll in this very click (ADR-0058), so the whole raid sees the
        -- number: 1-100 for the first answer, 1-99 for the second. Not in a chat lockdown, where the line
        -- would be hidden from everyone: the raider rolls once the encounter ends.
        -- One /roll an item: an answer changed keeps the number the loot master already read (KeepRoll).
        local heard = LootMaster.heard
        local range = not (heard and heard.mine) and LootMaster:RollRange(r, place)
        if range and f.rolledFor ~= f.rollId then
            if GuildOS.Compat.InChatLockdown and GuildOS.Compat.InChatLockdown() then
                GuildOS:Print(L["Chat is locked during the encounter: roll after it ends."])
                return
            end
            GuildOS.Compat.RandomRoll(1, range)
            f.rolledFor = f.rollId
        end
        LootMaster:SendAnswer(r.key, bid, note)
        if r.ask == "bid" then
            -- A bid may be refused, or raised: Change answer brings the box back.
            replyText:SetText(string.format(L["Bid of %d sent."], bid))
            LootMaster:PopupAnswered(f, string.format(L["Bid of %d sent."], bid))
            return
        end
        -- The popup stays, with everyone's answers (issue #633).
        LootMaster:PopupAnswered(f, string.format(L["You answered %s."], r.label))
        GuildOS:Print(string.format(L["Answered |cff00ff00%s|r on %s"], r.label, f.itemLink or itemLink or L["item"]))
    end

    -- One button an answer, then Pass.
    local buttons = {}
    for i, r in ipairs(ask.responses) do
        local b = UI:CreateButton(holder, r.label, 90, 26)
        if i == 1 then UI:SetButtonVariant(b, "primary") end   -- the rule's first answer, as the design leads with it
        b:SetScript("OnClick", function() answer(r, i) end)
        buttons[#buttons + 1] = b
    end
    local passBtn = UI:CreateButton(holder, L["Pass"], 90, 26)
    UI:SetButtonVariant(passBtn, "ghost")
    passBtn:SetScript("OnClick", function()
        LootMaster:SendAnswer("PASS", 0, "")
        LootMaster:PopupAnswered(f, L["You passed."])
    end)
    buttons[#buttons + 1] = passBtn

    -- Three sit where MS, OS and Pass always did; more wrap into rows, left to right, top to bottom.
    local rows = 1
    if #buttons == 3 then
        buttons[1]:SetPoint("BOTTOMLEFT", MARGIN, FOOT)
        buttons[2]:SetPoint("BOTTOM", 0, FOOT)
        buttons[3]:SetPoint("BOTTOMRIGHT", -MARGIN, FOOT)
    else
        local rowOf, xOf, x = {}, {}, MARGIN
        for i, b in ipairs(buttons) do
            local w = b:GetWidth() or 90
            if x > MARGIN and x + w > width - MARGIN then rows, x = rows + 1, MARGIN end
            rowOf[i], xOf[i] = rows, x
            x = x + w + GAP
        end
        for i, b in ipairs(buttons) do
            b:SetPoint("BOTTOMLEFT", xOf[i], FOOT + (rows - rowOf[i]) * ROW)
        end
    end

    local y = FOOT + rows * ROW
    if ask.bids then
        label(string.format(L["Your bid (from %d):"], ask.min), MARGIN, y)
        bidBox = lootEditBox(holder, 70, true, 7)
        bidBox:SetPoint("BOTTOMLEFT", 150, y)
        -- Open bids show the best one so far; sealed ones are nobody's to see.
        if not ask.sealed then
            f.highText = label(L["Highest bid: none yet"], 230, y)
        else
            label(L["Sealed: only the loot master's addon reads it."], 230, y)
        end
        y = y + ROW
    end
    for _, r in ipairs(ask.responses) do
        if r.note and not noteBox then
            label(L["Note:"], MARGIN, y)
            noteBox = lootEditBox(holder, 240, false, NOTE_MAX)
            noteBox:SetPoint("BOTTOMLEFT", 70, y)
            y = y + ROW
        end
    end
    if ask.bids then
        replyText = label("", MARGIN, y - 5)
        f.replyText = replyText
        y = y + 16
    end
    local boxes = {}
    if bidBox then boxes[#boxes + 1] = bidBox end
    if noteBox then boxes[#boxes + 1] = noteBox end
    f.answerBoxes = boxes
    return math.max(0, y - (FOOT + ROW))
end

-- The raider's popup (issue #346): the item, what the player wears there when the game says, where
-- they stand in the rule (their reserve, their places on the lists, the rule's counters and, where it
-- spends points, the balance and what entering costs), then the rule's buttons and one line naming
-- the rule. The buttons are BuildAnswerControls', as before; this lays the rest out above them.
local POPUP_W   = 380
local POPUP_PAD = 14
local POPUP_FOOT = 30   -- the rule's line and the timer under the buttons
local POPUP_ITEM_ICON = 40   -- the item's icon at the top of the popup

-- The popup's item target: a button that shows the item's tooltip on hover and hands a modified click to
-- the game (Shift links it in chat, Ctrl tries it on). With a size it is the icon, framed in the quality's
-- colour; without one it is an invisible hit area laid over a name.
function LootMaster:PopupItemButton(parent, size)
    local lite = GuildOS.IS_LITE
    local b = CreateFrame("Button", nil, parent, (size and not lite) and "BackdropTemplate" or nil)
    if size then
        b:SetSize(size, size)
        if lite then
            -- Lite wears only the game's own art: the action button's glow, tinted in the quality's colour.
            local glow = b:CreateTexture(nil, "OVERLAY")
            glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            if glow.SetBlendMode then glow:SetBlendMode("ADD") end
            glow:SetPoint("CENTER", b, "CENTER", 0, 0)
            glow:SetSize(size * 1.8, size * 1.8)
            b.qualityGlow = glow
        elseif b.SetBackdrop then
            b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
            b:SetBackdropColor(0, 0, 0, 0.6)
        end
        local tex = b:CreateTexture(nil, "ARTWORK")
        local inset = lite and 0 or 2
        tex:SetPoint("TOPLEFT", inset, -inset)
        tex:SetPoint("BOTTOMRIGHT", -inset, inset)
        if tex.SetTexCoord then tex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
        b.icon = tex
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(tex)
        if hl.SetColorTexture then hl:SetColorTexture(1, 1, 1, 0.15) end
    end
    b:SetScript("OnEnter", function(self)
        if not (self.link and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) then GameTooltip:Hide(); return end
        GameTooltip:Show()
        if IsShiftKeyDown and IsShiftKeyDown() and GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem) end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", function(self)
        if self.link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, self.link) end
    end)
    return b
end

-- The item's colour: the link's own colour code (what the game paints the link in), else the game's colour
-- for its quality.
function LootMaster:PopupItemColor(itemLink)
    if not itemLink then return 1, 1, 1 end
    local hex = tostring(itemLink):match("|c%x%x(%x%x%x%x%x%x)")
    if hex then
        return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
    end
    local _, _, quality = GuildOS.Compat.GetItemInfo(itemLink)
    if quality then
        local ok, r, g, b = pcall(GuildOS.Compat.GetItemQualityColor, quality)
        if ok and tonumber(r) and tonumber(g) and tonumber(b) then return r, g, b end
    end
    return 1, 1, 1
end

-- The item's name for the popup's title line: the link without its brackets, in its quality's colour.
function LootMaster:PopupItemName(itemLink)
    if not itemLink then return nil end
    local name = tostring(itemLink):match("|h%[(.-)%]|h") or tostring(itemLink):match("%[(.-)%]")
    if not name or name == "" then return itemLink end
    local r, g, b = self:PopupItemColor(itemLink)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
end

function LootMaster:FillPopupItemButton(b, itemLink, itemId)
    b.link = itemLink
    local id = itemId or (itemLink and tonumber(tostring(itemLink):match("item:(%d+)")))
    local tex = (id and GuildOS.Compat.ItemIcon(id)) or (itemLink and GuildOS.Compat.ItemIcon(itemLink))
    if b.icon then b.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark") end
    if b.qualityGlow then
        if b.qualityGlow.SetVertexColor then b.qualityGlow:SetVertexColor(self:PopupItemColor(itemLink)) end
    elseif b.SetBackdropBorderColor then
        b:SetBackdropBorderColor(self:PopupItemColor(itemLink))
    end
end

-- The popup's frame, made once (#449): its surface and header painted once, then every roll fills it again.
-- What a show draws on it lives in f.parts (by name) and f.badges, the answers in one set per rule's shape.
function LootMaster:BuildRollPopup()
    local C, UI = GuildOS.Colors, GuildOS.UI
    local Kit = rawget(GuildOS, "Kit")
    local f
    if Kit then
        -- The kit's floating window (the mockup's .fw "lootRoll"): "Loot" in Cinzel gold, the clock beside it.
        f = CreateFrame("Frame", "GuildOSRollPopup", UIParent, "BackdropTemplate")
        Kit:Dress(f, L["Loot"])
        f.clock, f.clockInk, f.top = f.subText, C.textSoft, Kit.HEADER_H + 10
    else
        -- Its own surface, as every window of the addon (#413): StylePopup only borders a backdrop its
        -- caller made, and with none the popup floated over the world.
        f = UI:CreatePanel(UIParent, "GuildOSRollPopup")
        UI:StylePopup(f)
        local head = UI:CreateHeaderText(f, L["Loot"], 10)
        head:SetPoint("TOPLEFT", POPUP_PAD, -10)
        local clock = UI:CreateText(f, "", 11, C.text.r, C.text.g, C.text.b)   -- danger in the last 5s; gold is not a status (#371)
        clock:SetPoint("TOPRIGHT", -34, -9)
        f.clock, f.clockInk, f.top = clock, C.text, 30
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
    end
    f:SetWidth(POPUP_W)
    -- Where the raider last left it (issue #633: it stays open now, so it must stay out of the way).
    local db = GuildOS.db and GuildOS.db.lootMaster
    local pos = type(db) == "table" and type(db.popupPos) == "table" and db.popupPos
    if pos and type(pos[1]) == "string" and tonumber(pos[3]) and tonumber(pos[4]) then
        f:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]), tonumber(pos[4]))
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop",  function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        local saved = GuildOS.db and GuildOS.db.lootMaster
        if type(saved) == "table" and point then
            saved.popupPos = { point, relPoint, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) }
        end
    end)
    -- Escape closes it, as the game's own windows; the answer is already with the loot master.
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "GuildOSRollPopup") end
    f:SetScript("OnHide", function(self)
        if self.ticker then self.ticker:Cancel(); self.ticker = nil end
        if self.closeTimer then self.closeTimer:Cancel(); self.closeTimer = nil end
        LootMaster.testMode = false
    end)
    f.parts, f.badges, f.answerSets = {}, {}, {}
    return f
end

-- The shape of a rule's answers: one set of buttons and boxes is made for each and kept.
local function answerShape(ask)
    if not ask then return "roll" end
    local parts = { ask.bids and "b" or "-", ask.sealed and "s" or "-", tostring(ask.min or "") }
    for _, r in ipairs(ask.responses or {}) do
        parts[#parts + 1] = tostring(r.key) .. "=" .. tostring(r.label) .. (r.ask or "") .. (r.note and "n" or "")
    end
    return table.concat(parts, ";")
end

function LootMaster:ShowRollPopup(itemLink, duration, itemId, ask)
    local C, UI = GuildOS.Colors, GuildOS.UI
    if self.rollPopup then self.rollPopup:Hide() end
    local rule = self:Rule()
    local f = self.rollPopup or self:BuildRollPopup()
    self.rollPopup = f
    f.itemLink = itemLink
    -- A new roll: asking again, nothing of the last one's list or its closing (issue #633).
    f.rollId, f.answered, f.ended = (f.rollId or 0) + 1, false, false
    if f.closeTimer then f.closeTimer:Cancel(); f.closeTimer = nil end
    if f.answeredSet then f.answeredSet:Hide() end

    -- What the last roll drew goes; each part this one uses is shown again, unanchored, by part().
    for _, p in pairs(f.parts) do p:Hide() end
    for _, b in ipairs(f.badges) do b:Hide() end
    local function part(key, make)
        local p = f.parts[key]
        if not p then p = make(); f.parts[key] = p end
        p:ClearAllPoints()
        p:Show()
        return p
    end
    local function text(key, value, size, col)
        local fs = part(key, function() return UI:CreateText(f, "", size) end)
        if col then fs:SetTextColor(col.r, col.g, col.b) end
        fs:SetText(value or "")
        return fs
    end
    local function head(key, value, size)
        local fs = part(key, function() return UI:CreateHeaderText(f, "", size) end)
        fs:SetText(value or "")
        return fs
    end
    local y = f.top

    -- The item, and what it is.
    -- The item, big enough to know at a glance: its icon framed in its quality's colour, the name at 15
    -- in that colour, what it is under it. A hover shows the game's tooltip (with the comparison), a
    -- Shift-click links it in chat and a Ctrl-click tries it on, as the game's own loot window.
    local ICON = POPUP_ITEM_ICON
    local icon = part("itemIcon", function() return LootMaster:PopupItemButton(f, ICON) end)
    icon:SetPoint("TOPLEFT", POPUP_PAD, -y)
    LootMaster:FillPopupItemButton(icon, itemLink, itemId)
    f.itemIcon = icon
    local nameX = POPUP_PAD + ICON + 10
    local itemText = text("item", self:TimesText(self:PopupItemName(itemLink) or L["Unknown Item"],
        ask and self.heard and self.heard.copies or 1), 15)
    itemText:SetPoint("TOPLEFT", nameX, -(y + 2))
    itemText:SetWidth(POPUP_W - nameX - POPUP_PAD)
    itemText:SetJustifyH("LEFT")
    f.itemText = itemText
    -- A long name wraps (it is what tells the item apart, so it is never cut): the line under it follows it.
    local nameH = itemText.GetStringHeight and itemText:GetStringHeight() or 15
    local blockH = nameH
    local what = self:ItemLine(itemLink)
    if what ~= "" then
        local whatText = text("what", what, 11, C.labelDim)
        whatText:SetPoint("TOPLEFT", itemText, "BOTTOMLEFT", 0, -3)
        whatText:SetWidth(POPUP_W - nameX - POPUP_PAD)
        whatText:SetJustifyH("LEFT")
        blockH = blockH + 3 + (whatText.GetStringHeight and whatText:GetStringHeight() or 11)
    end
    -- The whole block beside the icon is one target with it, at least as tall as the icon.
    local nameHit = part("itemNameHit", function() return LootMaster:PopupItemButton(f, nil) end)
    nameHit:SetPoint("TOPLEFT", f, "TOPLEFT", nameX, -y)
    nameHit:SetSize(POPUP_W - nameX - POPUP_PAD, math.max(ICON, blockH + 2))
    nameHit.link = itemLink
    y = y + math.max(ICON, blockH + 2) + 8
    -- How this item is decided, in one sentence from the rule (issue #633).
    local how = ask and self:HowDecided(rule, ask, self.heard and self.heard.told)
    if how and self.heard and (self.heard.copies or 1) > 1 then
        how = string.format(L["%d of them: the top %d win one each."], self.heard.copies, self.heard.copies) .. " " .. how
    end
    if how and how ~= "" then
        local howText = text("how", how, 11, C.text)
        howText:SetPoint("TOPLEFT", POPUP_PAD, -(y + 2))
        howText:SetWidth(POPUP_W - POPUP_PAD * 2)
        howText:SetJustifyH("LEFT")
        f.howText = howText
        y = y + 6 + math.max(14, math.ceil(howText.GetStringHeight and howText:GetStringHeight() or 14 * math.ceil(#how / 58)))
    else
        f.howText = nil
    end
    y = y + 6

    -- What the player wears there: in the seat the GuildOS Score would put it, when it has one to say.
    local GS = GuildOS.GearScore
    local mine = GS and GS:MyGain(itemLink) or nil
    local worn, diff = self:EquippedFor(itemLink, mine and mine.seat and GS.SEAT_SLOT[mine.seat])
    f.diffText = nil
    if worn then
        local wearHead = head("wearHead", L["You wear"], 9)
        wearHead:SetPoint("TOPLEFT", POPUP_PAD, -y)
        y = y + 14
        local wornText = text("worn", worn, 11, C.text)
        wornText:SetPoint("TOPLEFT", POPUP_PAD, -y)
        wornText:SetWidth(POPUP_W - POPUP_PAD * 2 - 110)
        wornText:SetJustifyH("LEFT")
        local wornHit = part("wornHit", function() return LootMaster:PopupItemButton(f, nil) end)
        -- At least 24 tall, centred on the line.
        local wornH = wornText.GetStringHeight and wornText:GetStringHeight() or 11
        wornHit:SetPoint("LEFT", wornText, "LEFT", 0, 0)
        wornHit:SetSize(POPUP_W - POPUP_PAD * 2 - 110, math.max(24, wornH + 4))
        wornHit.link = worn
        if diff then
            local col = (mine and mine.why == "class" and C.labelDim) or (diff > 0 and C.ok) or (diff < 0 and C.danger) or C.labelDim
            local diffText = text("diff", diff == 0 and L["same item level"]
                or string.format(L["%+d item level"], diff), 10, col)
            diffText:SetPoint("TOPRIGHT", -POPUP_PAD, -y)
            f.diffText = diffText
        end
        y = y + 20
    end

    -- What it would do to the player's GuildOS Score (#756): whether it helps, before they answer.
    f.scoreText = nil
    if mine then
        local gain, ink, note = GuildOS.ScoreTip.GainLine(mine, true)
        if gain then
            local scoreHead = head("scoreHead", L["GuildOS Score"], 9)
            scoreHead:SetPoint("TOPLEFT", POPUP_PAD, -y)
            y = y + 14
            local fs = text("score", gain, 13, ink)
            fs:SetPoint("TOPLEFT", POPUP_PAD, -y)
            fs:SetWidth(POPUP_W - POPUP_PAD * 2)
            fs:SetJustifyH("LEFT")
            f.scoreText = fs
            y = y + math.max(18, (fs.GetStringHeight and fs:GetStringHeight() or 13) + 5)
            if note then
                local noteText = text("scoreNote", note, 10, C.labelDim)
                noteText:SetPoint("TOPLEFT", POPUP_PAD, -y)
                noteText:SetWidth(POPUP_W - POPUP_PAD * 2)
                noteText:SetJustifyH("LEFT")
                y = y + math.max(14, (noteText.GetStringHeight and noteText:GetStringHeight() or 10) + 4)
            end
            y = y + 4
        end
    end

    -- Where the player stands in the rule.
    local standHead = head("standHead", L["Where you stand in this rule"], 9)
    standHead:SetPoint("TOPLEFT", POPUP_PAD, -y)
    y = y + 16
    local st = self:Standing(itemId, rule)
    local chips = {}
    if st.reserved then chips[#chips + 1] = st.hard and L["Hard reserved the item"] or L["Reserved the item"] end
    if st.prio then chips[#chips + 1] = string.format(L["Officer prio #%d"], st.prio) end
    if st.wishlist then chips[#chips + 1] = string.format(L["Wishlist #%d"], st.wishlist) end
    for _, c in ipairs(st.counters) do
        -- "tonight" only where the counter starts over each night; a weekly +1 is "yours" (ADR-0057).
        chips[#chips + 1] = string.format(c.reset == "night" and L["%s tonight: %d"] or L["Your %s: %d"], c.name, c.value or 0)
    end
    if #chips == 0 then chips[1] = L["Not on your lists"] end
    local widths = {}
    for i, chip in ipairs(chips) do
        local b = f.badges[i]
        if b then b:SetText(chip) else b = UI:CreateBadge(f, chip); f.badges[i] = b end
        b:ClearAllPoints()
        b:Show()
        widths[i] = b:GetWidth() or 60
    end
    f.standing = chips
    local flow = UI:FlowRows(widths, POPUP_W - POPUP_PAD * 2, 6)
    for r, row in ipairs(flow) do
        local x = POPUP_PAD
        for _, idx in ipairs(row) do
            f.badges[idx]:SetPoint("TOPLEFT", x, -(y + (r - 1) * 20))
            x = x + widths[idx] + 6
        end
    end
    y = y + #flow * 20 + 4
    f.pointsText = nil
    if st.epgp then
        local pts = text("points", self:EPGPLines(st.epgp), 10, C.silver)
        pts:SetPoint("TOPLEFT", POPUP_PAD, -y)
        pts:SetWidth(POPUP_W - POPUP_PAD * 2)
        pts:SetJustifyH("LEFT")
        f.pointsText = pts
        -- Many answers, or a long language, wrap the price line: the block grows, never over the buttons (UX #675).
        local ptsH = pts.GetStringHeight and pts:GetStringHeight() or 0
        f.pointsH = math.max(28, ptsH + 4)
        y = y + f.pointsH
    elseif st.points then
        local line = (st.entry or 0) > 0
            and string.format(L["Points: %d. Entering this roll costs %d; whoever loses gets %d back."], st.points, st.entry, st.refund or 0)
            or string.format(L["Points: %d."], st.points)
        local pts = text("points", line, 10, C.silver)
        pts:SetPoint("TOPLEFT", POPUP_PAD, -y)
        pts:SetWidth(POPUP_W - POPUP_PAD * 2)
        pts:SetJustifyH("LEFT")
        f.pointsText = pts
        y = y + 28
    end
    y = y + 6
    local sep = part("sep", function() return UI:CreateSeparator(f) end)
    sep:SetPoint("TOPLEFT", POPUP_PAD, -y)
    sep:SetPoint("TOPRIGHT", -POPUP_PAD, -y)
    f.bodyTop = y + 8

    -- The rule's buttons, then the line naming it: one set for each shape of answers, made once.
    local ROW_H = 30
    for _, set in pairs(f.answerSets) do set:Hide() end
    local shape = answerShape(ask)
    local set = f.answerSets[shape]
    if not set then
        set = CreateFrame("Frame", nil, f)
        set:SetAllPoints(f)
        f.highText, f.replyText, f.answerBoxes = nil, nil, nil
        if ask then
            -- The rule's own buttons, answered by the addon (issue #334).
            set.extra = self:BuildAnswerControls(f, ask, itemLink, POPUP_W, POPUP_FOOT, set)
        else
            local msBtn = UI:CreateButton(set, "MS", 100, 26)
            msBtn:SetPoint("BOTTOMLEFT", POPUP_PAD, POPUP_FOOT)
            UI:SetButtonVariant(msBtn, "primary")
            msBtn:SetScript("OnClick", function()
                RandomRoll(1, 100)
                f:Hide()
                GuildOS:Print(L["Rolled |cff00ff00MS|r on "] .. (f.itemLink or L["item"]) .. " — /roll 1-100")
            end)
            local osBtn = UI:CreateButton(set, "OS", 100, 26)
            osBtn:SetPoint("BOTTOM", 0, POPUP_FOOT)
            osBtn:SetScript("OnClick", function()
                RandomRoll(1, 99)
                f:Hide()
                GuildOS:Print(L["Rolled |cffFFFF00OS|r on "] .. (f.itemLink or L["item"]) .. " — /roll 1-99")
            end)
            local passBtn = UI:CreateButton(set, L["Pass"], 100, 26)
            passBtn:SetPoint("BOTTOMRIGHT", -POPUP_PAD, POPUP_FOOT)
            UI:SetButtonVariant(passBtn, "ghost")
            passBtn:SetScript("OnClick", function() f:Hide() end)
            set.extra = 0
        end
        set.highText, set.replyText, set.boxes = f.highText, f.replyText, f.answerBoxes or {}
        f.answerSets[shape] = set
    else
        -- Kept from an earlier roll: what was typed and said there goes.
        for _, box in ipairs(set.boxes) do box:SetText("") end
        if set.highText then set.highText:SetText(L["Highest bid: none yet"]) end
        if set.replyText then set.replyText:SetText("") end
    end
    f.highText, f.replyText = set.highText, set.replyText
    set:Show()
    local extra = set.extra
    local CM = GuildOS.CoreManager
    local core = CM and CM:GetActiveName() or ""
    local mlDraws = self.heard and self.heard.mlDraws
    local told = self.heard and self.heard.told
    if told then core = told.core end
    local note = ask and string.format(mlDraws and L["Rule of %s: %s. The roll is drawn by the master looter's addon and shows here."]
        or L["Rule of %s: %s. Your click rolls /roll in chat, for the whole raid to see."],
        core ~= "" and core or L["the guild"], GuildOS.LootRule:ModelName(told and told.rule or rule))
        or L["Rolls by /roll: 1-100 for the first answer, 1-99 for the second."]
    local noteText = text("rule", note, 9, C.labelDim)
    noteText:SetPoint("BOTTOMLEFT", POPUP_PAD, 10)
    noteText:SetWidth(POPUP_W - POPUP_PAD * 2)
    noteText:SetJustifyH("LEFT")
    f.ruleText = noteText
    f.answerSet = set
    -- The foot has room for one line of the rule: a longer sentence makes the window taller, never goes under the buttons.
    local ruleH = noteText.GetStringHeight and noteText:GetStringHeight() or 11
    local longer = math.max(0, math.ceil(ruleH) - 12)
    set:ClearAllPoints()
    set:SetPoint("TOPLEFT")
    set:SetPoint("BOTTOMRIGHT", 0, longer)
    f.footMore = longer
    f.askHeight = y + 12 + ROW_H + extra + POPUP_FOOT + longer
    f:SetHeight(f.askHeight)

    -- The time left: the clock in the header, a thin bar at the foot, red and a sound in the last 5s.
    local timerBar = part("timer", function()
        local bar = CreateFrame("StatusBar", nil, f)
        bar:SetSize(POPUP_W - 2, 3)
        -- GuildOS Lite (issue #480): the game's own bar.
        bar:SetStatusBarTexture(GuildOS.IS_LITE and "Interface\\TargetingFrame\\UI-StatusBar" or "Interface\\Buttons\\WHITE8x8")
        return bar
    end)
    timerBar:SetPoint("BOTTOM", 0, 1)
    f.timerBar = timerBar
    self:StartPopupClock(f, duration)

    f:Show()
end

-- The popup's clock, from `duration` seconds down; started again when the loot master gives the roll more time.
function LootMaster:StartPopupClock(f, duration)
    local C = GuildOS.Colors
    local clock, timerBar = f.clock, f.timerBar
    if f.ticker then f.ticker:Cancel(); f.ticker = nil end
    clock:SetTextColor(f.clockInk.r, f.clockInk.g, f.clockInk.b)
    timerBar:SetStatusBarColor(C.textSoft.r, C.textSoft.g, C.textSoft.b, 0.9)   -- progress, as the shared bars (#371)
    timerBar:SetMinMaxValues(0, duration)
    timerBar:SetValue(duration)
    -- Time left from the clock, not from counting ticks: at low FPS a 0.1 s ticker fires less often, and a
    -- count of ticks ran slow and kept the popup open past the roll's end (#619).
    local startedAt, warned = GetTime(), false
    local function tick()
        local remaining = math.max(0, duration - (GetTime() - startedAt))
        clock:SetText(string.format("%d:%02d", math.floor(remaining / 60), math.floor(remaining % 60)))
    end
    tick()
    f.ticker = GuildOS.Compat.NewTicker(0.1, function()
        local remaining = duration - (GetTime() - startedAt)
        if remaining <= 0 then
            -- Answered: it stays for the result. Not answered: the roll went by, as before.
            if f.answered then LootMaster:PopupTimeUp(f) else f:Hide() end
            return
        end
        timerBar:SetValue(remaining)
        tick()
        if remaining <= 5 then
            timerBar:SetStatusBarColor(C.danger.r, C.danger.g, C.danger.b, 0.9)
            clock:SetTextColor(C.danger.r, C.danger.g, C.danger.b)
            if not warned then
                warned = true
                PlaySound(SOUNDKIT and SOUNDKIT.IG_ABILITY_ICON_DROP or 1304)
            end
        end
    end)
end

-- More time for the roll on screen (issue #722). A popup the raider closed, or one that went by, stays closed.
function LootMaster:PopupMoreTime(left)
    local f = self.rollPopup
    if not (f and f:IsShown()) or f.ended then return end
    if f.closeTimer then f.closeTimer:Cancel(); f.closeTimer = nil end
    if f.answered and f.statusText then f.statusText:SetText("") end
    self:StartPopupClock(f, left)
end

----------------------------------------------------------------------
-- The popup after an answer (issue #633): it stays, and shows everyone's answers as the loot master's
-- addon tells them (STAND), or, from a loot master on a version from before, as their echoes came (by
-- answer, then number). The raider's own row stands out and the line under the item says their place.
-- When the roll ends the winner shows for RESULT_HOLD seconds, then it closes by itself.
----------------------------------------------------------------------
local LIST_ROWS = 8         -- rows the list shows at once; the wheel scrolls the rest
local LIST_ROW_H = 18
local RESULT_HOLD = 8       -- seconds the result stays before the popup closes
local RESULT_WAIT = 15      -- seconds an answered popup waits for the result after its time ran out

-- How the rule decides, in one sentence with every step of its order (LootRule:OrderText): the loot master's rule as
-- it told it (`told`, issue #778), else this client's own. The answers by the labels of the loot master's buttons
-- (`ask`), which this client's copy of the rule may lack.
function LootMaster:HowDecided(rule, ask, told)
    rule = told and told.rule or rule or self:Rule()
    if ask and ask.responses then rule = setmetatable({ responses = ask.responses }, { __index = rule }) end
    local order = GuildOS.LootRule:OrderText(rule)
    if order == "" then return "" end
    return string.format(L["Decided in this order: %s."], order)
end

local function newTimer(seconds, fn)
    if C_Timer and C_Timer.NewTimer then return C_Timer.NewTimer(seconds, fn) end
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) end
    return { Cancel = function() end }
end

function LootMaster:BuildAnsweredSet(f)
    local C, UI = GuildOS.Colors, GuildOS.UI
    local set = CreateFrame("Frame", nil, f)
    set:SetAllPoints(f)
    set:Hide()
    set.status = UI:CreateText(set, "", 11, C.text.r, C.text.g, C.text.b)
    set.status:SetWidth(POPUP_W - POPUP_PAD * 2)
    set.status:SetJustifyH("LEFT")
    set.place = UI:CreateText(set, "", 11, C.ok.r, C.ok.g, C.ok.b)
    set.place:SetWidth(POPUP_W - POPUP_PAD * 2)
    set.place:SetJustifyH("LEFT")
    set.head = UI:CreateText(set, "", 11, C.labelDim.r, C.labelDim.g, C.labelDim.b)
    set.more = UI:CreateText(set, "", 11, C.labelDim.r, C.labelDim.g, C.labelDim.b)
    set.rows = {}
    for i = 1, LIST_ROWS do
        local row = CreateFrame("Frame", nil, set, "BackdropTemplate")
        row:SetSize(POPUP_W - POPUP_PAD * 2, LIST_ROW_H)
        if row.SetBackdrop then row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" }) end
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("LEFT", 4, 0)
        row.rank = UI:CreateText(row, "", 11, C.labelDim.r, C.labelDim.g, C.labelDim.b)
        row.rank:SetPoint("LEFT", 22, 0)
        row.name = UI:CreateText(row, "", 11)
        row.name:SetPoint("LEFT", 40, 0)
        row.name:SetWidth(130)
        row.name:SetJustifyH("LEFT")
        row.why = UI:CreateText(row, "", 11, C.labelDim.r, C.labelDim.g, C.labelDim.b)
        row.why:SetPoint("LEFT", 174, 0)
        if row.why.SetWordWrap then row.why:SetWordWrap(false) end
        row.why:SetJustifyH("LEFT")
        row.value = UI:CreateText(row, "", 11)
        row.value:SetPoint("RIGHT", -6, 0)
        row.value:SetJustifyH("RIGHT")
        row.why:SetPoint("RIGHT", row.value, "LEFT", -6, 0)   -- the reasons take what the number leaves
        set.rows[i] = row
    end
    -- A link, not a button (UX review): the answer can change while the roll is open.
    local change = UI:CreateButton(set, L["Change answer"], 130, 24)
    UI:SetButtonVariant(change, "ghost")
    change:SetScript("OnClick", function() LootMaster:PopupAsking(f) end)
    set.change = change
    set.scroll = 0
    set:EnableMouseWheel(true)
    set:SetScript("OnMouseWheel", function(_, delta)
        set.scroll = math.max(0, (set.scroll or 0) - (delta or 0))
        LootMaster:RefreshPopupList()
    end)
    f.answeredSet = set
    return set
end

-- After an answer: the buttons go, the list comes.
function LootMaster:PopupAnswered(f, text)
    f.answered = true
    local set = f.answeredSet or self:BuildAnsweredSet(f)
    if f.answerSet then f.answerSet:Hide() end
    set.scroll = 0
    set:Show()
    set.status:SetText(text or "")
    f.statusText = set.status
    self:RefreshPopupList()
end

-- Change answer, or an answer refused: the rule's buttons again.
function LootMaster:PopupAsking(f)
    if f.ended then return end
    f.answered = false
    f.statusText = nil
    if f.answeredSet then f.answeredSet:Hide() end
    if f.answerSet then f.answerSet:Show() end
    if f.askHeight then f:SetHeight(f.askHeight) end
end

-- The rows to show: the loot master's standing, or the echoes heard so far.
function LootMaster:PopupRows()
    local heard = self.heard
    if not heard then return {} end
    if heard.standing then return heard.standing end
    local rows = {}
    local place = {}
    for i, r in ipairs(heard.spec and heard.spec.responses or {}) do place[r.key] = i end
    for name, e in pairs(heard.echo or {}) do
        rows[#rows + 1] = { name = name, key = e.key, value = e.value, why = "" }
    end
    table.sort(rows, function(a, b)
        local pa, pb = place[a.key] or (a.key == "PASS" and 100 or 99), place[b.key] or (b.key == "PASS" and 100 or 99)
        if pa ~= pb then return pa < pb end
        local va, vb = tonumber(a.value) or 0, tonumber(b.value) or 0
        if va ~= vb then return va > vb end
        return a.name < b.name
    end)
    return rows
end

-- A row's answer and reasons in `width`: what does not fit goes a whole reason at a time, never cut inside one. The
-- attendance (the only reason with a "%") goes last, as in WhyFor.
local function fitReasons(fs, answer, why, width)
    local parts = {}
    for part in (why .. WHY_SEP):gmatch("(.-)" .. WHY_SEP) do
        if part ~= "" then parts[#parts + 1] = part end
    end
    if answer ~= "" then table.insert(parts, 1, answer) end
    while true do
        fs:SetText(table.concat(parts, WHY_SEP))
        if #parts < 2 or not fs.GetStringWidth or fs:GetStringWidth() <= width then return end
        local drop = #parts
        if drop > 2 and parts[drop]:find("%%") then drop = drop - 1 end
        table.remove(parts, drop)
    end
end
LootMaster._FitReasons = fitReasons

function LootMaster:RefreshPopupList()
    local f = self.rollPopup
    local set = f and f.answeredSet
    if not (set and set:IsShown()) then return end
    local C = GuildOS.Colors
    local heard = self.heard or {}
    local labels = {}
    for _, r in ipairs(heard.spec and heard.spec.responses or {}) do labels[r.key] = r.label end
    labels.PASS = L["Pass"]
    local rows = self:PopupRows()
    -- Who won: one, or one a copy of equal items (issue #772).
    local won, iWon = {}, heard.winner and isSelf(heard.winner)
    if heard.winner then won[heard.winner] = true end
    for _, name in ipairs(heard.winner and heard.winners or {}) do
        won[name] = true
        iWon = iWon or isSelf(name)
    end
    local asked, mine = 0, nil
    for i, r in ipairs(rows) do
        if r.key ~= "PASS" then asked = asked + 1 end
        if isSelf(r.name) then mine = i end
    end

    local y = f.bodyTop or 120
    set.status:ClearAllPoints()
    set.status:SetPoint("TOPLEFT", POPUP_PAD, -y)
    y = y + 16
    local placeLine = ""
    if f.ended and heard.winner then
        local w
        for _, r in ipairs(rows) do
            if r.name == heard.winner and not (iWon and w) or (iWon and isSelf(r.name)) then w = r end
        end
        local what = w and (labels[w.key] or w.key) or ""
        if w and w.value ~= "" then what = what .. " " .. w.value end
        if w and w.why ~= "" and not heard.decided then what = what .. ", " .. w.why end
        placeLine = iWon and string.format(L["You win: %s."], what)
            or heard.winners and #heard.winners > 1 and string.format(L["%s win one each"], table.concat(heard.winners, ", ")) .. "."
            or string.format(L["%s wins: %s."], heard.winner, what)
        -- A lower roll that won says why (issue #778).
        if heard.decided then placeLine = placeLine .. " " .. string.format(L["Why: %s."], heard.decided) end
    elseif f.ended and heard.state == "c" then
        placeLine = L["The council votes on it."]
    elseif mine and rows[mine].key ~= "PASS" then
        placeLine = string.format(L["You are #%d of %d."], mine, asked)
    end
    set.place:SetText(placeLine)
    set.place:ClearAllPoints()
    set.place:SetPoint("TOPLEFT", POPUP_PAD, -y)
    -- Several winners with long names, or a reason, take more than one line.
    if placeLine ~= "" then y = y + math.max(16, math.ceil(set.place.GetStringHeight and set.place:GetStringHeight() or 0) + 4) end
    set.head:SetText(string.format(L["Answers (%d)"], #rows))
    set.head:ClearAllPoints()
    set.head:SetPoint("TOPLEFT", POPUP_PAD, -(y + 4))
    y = y + 22

    local maxScroll = math.max(0, #rows - LIST_ROWS)
    set.scroll = math.min(set.scroll or 0, maxScroll)
    local shown = math.min(LIST_ROWS, #rows)
    local map = {}
    if IsInGroup and IsInGroup() then
        map = GuildOS:GroupNameMap(IsInRaid() and "raid" or "party", GetNumGroupMembers())
    end
    local me = GuildOS.Compat.PlayerName()
    if me then map[strlower(me)] = select(2, UnitClass("player")) end
    for i = 1, LIST_ROWS do
        local row = set.rows[i]
        local r = rows[i + set.scroll]
        if r and i <= shown then
            local idx = i + set.scroll
            local classFile = map[strlower(r.name)]
            local cc = classFile and GuildOS.ClassColors and GuildOS.ClassColors[classFile]
            local tc = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
            if type(tc) == "table" and tc[4] then
                row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CharacterCreate-Classes")
                row.icon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
                row.icon:Show()
            else
                row.icon:Hide()
            end
            local pass = r.key == "PASS"
            row.rank:SetText(pass and "" or tostring(idx))
            local you = isSelf(r.name)
            row.name:SetText(you and L["You"] or r.name)
            local ink = (pass and C.labelDim) or cc or C.text
            row.name:SetTextColor(ink.r, ink.g, ink.b)
            local why = pass and L["passed"] or (f.ended and won[r.name] and L["winner"]) or r.why or ""
            local answer = pass and "" or (labels[r.key] or r.key)
            row.value:SetText(r.value == "?" and L["no roll seen"] or (pass and "" or (r.value or "")))
            fitReasons(row.why, answer, why, POPUP_W - 2 * POPUP_PAD - 174 - 12
                - math.ceil(row.value.GetStringWidth and row.value:GetStringWidth() or 0))
            local bg = (f.ended and won[r.name] and C.ok) or (you and C.gold) or nil
            if row.SetBackdropColor then
                if bg then row:SetBackdropColor(bg.r, bg.g, bg.b, 0.18) else row:SetBackdropColor(0, 0, 0, 0) end
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", POPUP_PAD, -y)
            row:Show()
            y = y + LIST_ROW_H
        else
            row:Hide()
        end
    end
    if #rows == 0 then
        set.more:SetText(L["No answers yet."])
        set.more:ClearAllPoints()
        set.more:SetPoint("TOPLEFT", POPUP_PAD, -y)
        y = y + 16
    elseif maxScroll - set.scroll > 0 then
        set.more:SetText(string.format(L["Scroll for %d more."], maxScroll - set.scroll))
        set.more:ClearAllPoints()
        set.more:SetPoint("TOPLEFT", POPUP_PAD, -(y + 2))
        y = y + 16
    else
        set.more:SetText("")
    end
    set.change:ClearAllPoints()
    set.change:SetPoint("TOPLEFT", POPUP_PAD - 4, -(y + 4))
    set.change:SetShown(not f.ended)
    if not f.ended then y = y + 28 end
    f:SetHeight(y + 8 + POPUP_FOOT + (f.footMore or 0))
end

-- The time ran out on an answered popup: it waits for the result a while, then closes.
function LootMaster:PopupTimeUp(f)
    if f.ticker then f.ticker:Cancel(); f.ticker = nil end
    if f.ended then return end
    if f.clock then f.clock:SetText(L["time"]) end
    if f.statusText then f.statusText:SetText(L["Waiting for the loot master..."]) end
    local id = f.rollId
    if f.closeTimer then f.closeTimer:Cancel() end
    f.closeTimer = newTimer(RESULT_WAIT, function() if f.rollId == id then f:Hide() end end)
    self:RefreshPopupList()
end

-- The loot master's standing says the roll is over: who won (or that a council votes, or that it was
-- cancelled), then the popup closes by itself.
function LootMaster:PopupEnded(f, state)
    if f.ticker then f.ticker:Cancel(); f.ticker = nil end
    f.ended = true
    if f.clock then f.clock:SetText(L["done"]) end
    if state == "x" then
        if f.answeredSet then f.answeredSet:Hide() end
        f:Hide()
        GuildOS:Print(string.format(L["The loot master cancelled the roll on %s."], f.itemLink or L["item"]))
        return
    end
    -- Not answered yet: the result shows all the same, in place of the buttons.
    if not f.answered then self:PopupAnswered(f, "") else self:RefreshPopupList() end
    if f.statusText then f.statusText:SetText(string.format(L["Closes in %d s."], RESULT_HOLD)) end
    local id = f.rollId
    if f.closeTimer then f.closeTimer:Cancel() end
    f.closeTimer = newTimer(RESULT_HOLD, function() if f.rollId == id then f:Hide() end end)
end

----------------------------------------------------------------------
-- Set active loot for direct award (without starting a roll session)
----------------------------------------------------------------------
-- L2: the item given is still on its way: no other becomes the active one. True when refused.
function LootMaster:RefuseWhileGiving()
    if not self.pendingGive then return false end
    GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Wait: the last item is still on its way to its winner."])
    return true
end

function LootMaster:SetActiveLoot(link, slot, itemId)
    if self:RefuseWhileGiving() then return false end
    self.activeLoot = {
        core      = self:ActiveCore(),
        pool      = self:LootPool(),
        link      = link,
        slot      = slot,
        itemId    = itemId,
        startTime = GetServerTime(),
        endTime   = GetServerTime(),
    }
    self.rolls = {}
    return true
end

----------------------------------------------------------------------
-- The master looter's loot table (issue #346): the boss's items on the left, each with where it
-- stands, and on the right the candidates of the one picked in the rule's order, why each is where
-- the rule puts them, the decision in a sentence, and Award / End now / Disenchant / Cancel; under
-- the items, what was given out tonight and Undo. One window, built once, for the loot window that
-- opens on a boss (ShowLootFrame), a roll announced from it or from a bag (ShowRollFrame) and the
-- settings' test. It was two windows of fixed columns (the loot frame and the roll tracker).
----------------------------------------------------------------------
local TABLE_W, TABLE_H       = 800, 480
local TABLE_MIN_W, TABLE_MIN_H = 600, 360
local TABLE_LIST_W           = 214   -- the items' column
local TABLE_ROW_H            = 28
local TABLE_ITEM_H           = 40
local TABLE_ITEM_ICON        = 28    -- an item's icon in the list
local TABLE_HEAD_Y           = 56    -- where the candidates start: under the item, its clock and the bar
local TABLE_STRIP_H          = 32    -- "Answer for someone", over them when it is open
local TABLE_BTN_H            = 30
local TABLE_BTN_W            = 170
local TABLE_PAD              = 10
local TABLE_FOOT             = 40    -- the buttons' row
local ROLL_TIMES             = { 10, 15, 20, 30, 45, 60 }   -- the seconds a click picks (issue #722)
local SETTLE                 = 0.6   -- seconds the main button lets clicks go after it changed by itself
local UNDO_TOAST             = 10    -- seconds Undo stays beside the line that says an item was given
local NIGHT_ROW_H            = 24    -- a line of "Delivered tonight": a button an officer clicks (issue #681)

-- The candidates' columns, by priority: the player, the answer and the roll stay; the rest drop.
local TABLE_COLS = {
    { key = "rank",   min = 22,  weight = 0, priority = 2 },
    { key = "name",   min = 112,  weight = 2, priority = 9, required = true },
    { key = "answer", min = 56,  weight = 1, priority = 8, required = true },
    { key = "why",    min = 110, weight = 4, priority = 6 },
    { key = "score",  min = 86,  weight = 0, priority = 5 },   -- what the item does to their GuildOS Score (#756)
    { key = "roll",   min = 56,  weight = 1, priority = 7, required = true },
}

-- Who is in the group now, by lower-case name: their class.
local function raidMap()
    -- On WoW: Forever by the whole name (GroupNameMap).
    local map, wholes = GuildOS:GroupNameMap(IsInRaid() and "raid" or "party", GetNumGroupMembers())
    local me = GuildOS.Compat.PlayerName()
    if me then map[strlower(me)] = select(2, UnitClass("player")) or "UNKNOWN" end
    return map, wholes
end

-- Before a roll: who has the item on a list, in the lists' order (officer prio, then wishlist), who
-- of them is in the group, and the first of them when no one else in the group shares their place.
-- Returns the rows, the first (or nil) and how many share the first place.
function LootMaster:InterestFor(itemId)
    local rows, top, tied = {}, nil, 0
    local interest = itemId and GuildOS.Wishlist and GuildOS.Wishlist:GetItemInterest(itemId)
    if not interest then return rows, nil, 0 end
    local here, wholes = raidMap()
    for _, e in ipairs(interest) do
        if e.type ~= "received" then
            local row = {
                -- The raider's whole name when a list kept the first name (WoW: Forever, GroupNameMap).
                name = wholes[strlower(e.name or "")] or e.name, class = here[strlower(e.name or "")] or e.class,
                inRaid = here[strlower(e.name or "")] ~= nil,
                prioOrder = e.type == "prio" and e.order or nil,
                wishlist = e.type ~= "prio" and { order = e.order } or nil, listType = e.type, order = e.order,
            }
            rows[#rows + 1] = row
            if row.inRaid and not top then top = row end
        end
    end
    if top then
        for _, r in ipairs(rows) do
            if r.inRaid and r.listType == top.listType and r.order == top.order then tied = tied + 1 end
        end
    end
    return rows, top, tied
end

-- The candidates the table shows for `item`: the answers of its roll in the rule's order (a pass
-- last), or before its roll who has it on a list. Returns the rows, "rolls" or "lists", and the
-- one the rule puts first (nil when nobody asked, or when the lists tie).
function LootMaster:TableCandidates(item)
    local loot = self.activeLoot
    if loot and item and loot.link == item.link and not loot.delivered then
        local sorted = {}
        -- Whoever got a copy already is out of it for the rest (issue #772).
        for _, r in pairs(self.rolls) do if not r.given then sorted[#sorted + 1] = r end end
        GuildOS.LootRule:Sort(sorted, self:Rule())
        local first = sorted[1]
        if first and first.rollType == "PASS" then first = nil end
        return sorted, "rolls", first
    end
    local itemId = item and tonumber(tostring(item.link):match("item:(%d+)"))
    local rows, top, tied = self:InterestFor(itemId)
    return rows, "lists", tied == 1 and top or nil, tied
end

-- A row of the table: a button markRow paints. GuildOS Lite (issue #480) has no skin: the game's own row highlight
-- marks the row under the cursor, and the chosen one stays lit.
local function tableRow(parent)
    local row = CreateFrame("Button", nil, parent)
    if GuildOS.IS_LITE then row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD") end
    return row
end

local function tableText(parent, size, col, role)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GuildOS:ApplyFont(fs, size or 11, role)
    col = col or GuildOS.Colors.text
    fs:SetTextColor(col.r, col.g, col.b)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

-- An item's or a class's colour as the table reads it (issue #722): hue kept, lightened until it reads at 5:1 on
-- the window's dark body or, `chosen`, on the gold wash of the row that is picked. The game's epic purple and
-- shaman blue sit near 3:1 there.
local BODY, WASH = { r = 0x1d / 255, g = 0x13 / 255, b = 0x0a / 255 }, 0.16
local inkOf = {}
local function luminance(r, g, b)
    local function light(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * light(r) + 0.7152 * light(g) + 0.0722 * light(b)
end
local function onDark(c, chosen)
    local key = string.format("%.3f,%.3f,%.3f%s", c.r, c.g, c.b, chosen and "*" or "")
    if not inkOf[key] then
        local g2, a = GuildOS.Colors.gold2, chosen and WASH or 0
        local ground = luminance(BODY.r + (g2.r - BODY.r) * a, BODY.g + (g2.g - BODY.g) * a, BODY.b + (g2.b - BODY.b) * a)
        local r, g, b = c.r, c.g, c.b
        for _ = 1, 60 do
            if (luminance(r, g, b) + 0.05) / (ground + 0.05) >= 5 then break end
            r, g, b = r + (1 - r) * 0.06, g + (1 - g) * 0.06, b + (1 - b) * 0.06
        end
        inkOf[key] = { r = r, g = g, b = b }
    end
    return inkOf[key]
end
LootMaster.OnDark = onDark   -- the raid's list of points reads its class colours the same way (UI/RaidPoints.lua)

-- `text` in one of the palette's colours.
local function inked(c, text)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5),
        math.floor(c.b * 255 + 0.5), text)
end

-- The one mark of what is chosen, on an item or a candidate: a soft gold wash and a gold edge at its left. Under
-- the cursor, the wash alone. Lite: the game's own row highlight (tableRow).
local function markRow(row, on)
    row.chosenMark = on and true or false
    if GuildOS.IS_LITE then
        if on then row:LockHighlight() else row:UnlockHighlight() end
        return
    end
    local C = GuildOS.Colors
    if not row.wash then
        row.wash = row:CreateTexture(nil, "BACKGROUND")
        row.wash:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.wash:SetAllPoints()
        row.edge = row:CreateTexture(nil, "BORDER")
        row.edge:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.edge:SetPoint("TOPLEFT")
        row.edge:SetPoint("BOTTOMLEFT")
        row.edge:SetWidth(3)
        row.edge:SetVertexColor(C.gold2.r, C.gold2.g, C.gold2.b, 1)
    end
    row.wash:SetVertexColor(C.gold2.r, C.gold2.g, C.gold2.b, on and WASH or 0.07)
    row.wash:SetShown(on or row.hovered or false)
    row.edge:SetShown(on or false)
end
local function hoverRow(row, over)
    row.hovered = over
    if not GuildOS.IS_LITE then markRow(row, row.chosenMark) end
end

-- A card over the right side of the table hides what it covers: the panel's own fill lets it show through.
local function coverBehind(card)
    if GuildOS.IS_LITE then return end   -- the game's own window there, with its ground
    local C = GuildOS.Colors
    local ground = C.well or C.bg or { r = 0.07, g = 0.05, b = 0.03 }
    local t = card:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetAllPoints()
    t:SetVertexColor(ground.r, ground.g, ground.b, 1)
end

-- "Award to..." (issue #738), over the right side as "Change who got it" is: who gets the item and how (one of the
-- rule's answers, or to disenchant), with what they pay, before the button that gives it.
function LootMaster:BuildHandPanel(f, right)
    local C, UI = GuildOS.Colors, GuildOS.UI
    local h = UI:CreatePanel(right, nil, (right:GetFrameLevel() or 1) + 20)
    h:SetAllPoints(right)
    h:EnableMouse(true)
    coverBehind(h)
    h:Hide()
    local body = CreateFrame("Frame", nil, h)
    body:SetPoint("TOPLEFT", 10, -10)
    body:SetPoint("BOTTOMRIGHT", -10, 10)
    local title = UI:CreateHeaderText(body, L["Award to..."], 12)
    title:SetPoint("TOPLEFT", 0, 0)
    h.name = tableText(body, 13)
    h.name:SetPoint("TOPLEFT", 0, -22)
    h.name:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    local function label(text, x, y)
        local t = tableText(body, 11, C.label)
        t:SetPoint("TOPLEFT", x, y)
        t:SetText(text)
        return t
    end
    label(L["Who gets it"], 0, -48)
    h.to = UI:CreateDropdown(body, 200, 24)
    h.to:SetPoint("TOPLEFT", 0, -64)
    h.to:SetPlaceholder(L["Pick a raid member"])
    h.priceLabel = label(L["Points"], 212, -48)
    h.price = lootEditBox(body, 70, true, 6)
    h.price:SetPoint("TOPLEFT", 212, -65)
    label(L["How they get it"], 0, -98)
    h.bar = CreateFrame("Frame", nil, body)
    h.bar:SetPoint("TOPLEFT", 0, -114)
    h.bar:SetHeight(24)
    h.kinds = {}
    h.what = tableText(body, 12, C.text)
    if h.what.SetWordWrap then h.what:SetWordWrap(true) end
    h.err = tableText(body, 11, C.danger)
    h.err:SetPoint("BOTTOMLEFT", 0, 34)
    h.err:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    h.go = UI:CreateButton(body, L["Give"], 170, 26)
    UI:SetButtonVariant(h.go, "primary")
    h.go:SetPoint("BOTTOMLEFT", 0, 0)
    local cancel = UI:CreateButton(body, L["Cancel"], 90, 26)
    cancel:SetPoint("LEFT", h.go, "RIGHT", 6, 0)
    cancel:SetScript("OnClick", function() h:Hide() end)
    f.hand = h

    -- What the click does, in a sentence; the button says who and how much.
    local function refresh()
        local who, key = h.to:GetValue(), h.key
        local cost, typed
        if key ~= "DE" then cost, typed = LootMaster:HandPrice(h.item, who or "", key) end
        if typed then cost = tonumber(h.price:GetText()) end
        h.price:SetShown(typed and true or false)
        h.priceLabel:SetShown(typed and true or false)
        for _, b in ipairs(h.kinds) do UI:SetSelected(b, b.key == key) end
        local epgp = select(2, LootMaster:HandRule(h.item)) == "epgp"
        local text
        if key == "DE" then text = who and string.format(L["%s disenchants it. Nobody pays."], who)
            or L["Pick who disenchants it."]
        elseif not who then text = L["Pick a raid member"]
        elseif cost == nil then text = typed and L["Type how many points."] or L["Counts as this answer in the loot rule."]
        elseif cost > 0 then text = string.format(epgp and L["%s pays %d GP."] or L["%s pays %d points."], who, cost)
        else text = string.format(L["Free: %s pays nothing."], who) end
        if who and not (LootMaster.lootWindowOpen and h.item.slot) then
            text = text .. " " .. L["You hand it over by trade."]
        end
        h.what:SetText(text)
        local price = cost and cost > 0 and string.format(epgp and " (+%d GP)" or " (%d)", cost) or ""
        h.go.label:SetText(who and string.format(L["Give to %s"], who) .. price or L["Give"])
        h.go:SetWidth(math.max(170, math.ceil(h.go.label:GetStringWidth() or 0) + 28))
        if who and not (typed and key ~= "DE" and not cost) then h.go:Enable() else h.go:Disable() end
    end
    -- To disenchant proposes the core's disenchanter; back from it, whoever was picked before.
    local function setKind(key)
        if key == "DE" and h.key ~= "DE" then
            h.before = h.to:GetValue()
            local de = (GuildOS:ShortName(LootMaster:GetDisenchanter()) or ""):lower()
            local found
            for _, name in ipairs(h.people) do if name:lower() == de then found = name end end
            h.to:SetValue(found)
        elseif key ~= "DE" and h.key == "DE" then
            h.to:SetValue(h.before)
        end
        h.key = key
        h.err:SetText("")
        refresh()
    end
    h.to.onSelect = function() h.err:SetText(""); refresh() end
    h.price:HookScript("OnTextChanged", function() if h:IsShown() then refresh() end end)
    h.go:SetScript("OnClick", function()
        local item, who = h.item, h.to:GetValue()
        if not (item and who) then return end
        f:StopUndo()
        local had = #LootMaster:AwardsOf(item.link)
        local ok, why = LootMaster:AwardByHand(item, who, h.key, h.price:GetText())
        if not ok then
            h.err:SetText(why or "")
            return
        end
        h:Hide()
        -- The table's own main button stands where this one stood: a double click must not reach it.
        f.settledAt = GetTime() + SETTLE
        -- As Give: RefreshRollFrame says it went once the award is written, and goes on to the next item.
        f.goNext, f.picked = { link = item.link, had = had }, nil
        f:Say(LootMaster.pendingGive and string.format(L["Giving to %s..."], who) or "")
        LootMaster:RefreshRollFrame()
        LootMaster:TradeAfterGive(who)
    end)
    f.act.hand = function(item)
        if f.move then f.move:Hide() end
        h.item = item
        local ink = {}
        ink.r, ink.g, ink.b = LootMaster:PopupItemColor(item.link)
        h.name:SetText(inked(onDark(ink), item.name or tostring(item.link):match("%[(.-)%]") or item.link))
        local LR = GuildOS.LootRule
        local rule = LootMaster:HandRule(item)
        local list = {}
        for _, r in ipairs(LR:Responses(rule)) do list[#list + 1] = { key = r.key, text = LR:ResponseLabel(r) } end
        if not LR:Response("DE", rule) then list[#list + 1] = { key = "DE", text = L["Disenchant"] } end
        for i, k in ipairs(list) do
            local b = h.kinds[i]
            if not b then
                b = UI:CreateButton(h.bar, "", 60, 24)
                UI:SetButtonVariant(b, "chip")
                b:SetScript("OnClick", function(self) setKind(self.key) end)
                h.kinds[i] = b
            end
            b.key = k.key
            b.label:SetText(k.text)
            b:SetWidth(math.ceil(b.label:GetStringWidth() or 60) + 24)
            b:Show()
        end
        for i = #list + 1, #h.kinds do h.kinds[i].key = nil; h.kinds[i]:Hide() end
        local shown = {}
        for i = 1, #list do shown[i] = h.kinds[i] end
        h.bar:SetWidth(math.max(120, (f:GetWidth() or TABLE_W) - TABLE_LIST_W - TABLE_PAD * 2 - 34))
        local barH
        if UI.FlowBar then
            barH = UI:FlowBar(h.bar, shown, { gap = 6, rowGap = 4, rowH = 24 })
        else   -- Lite has no flowing bar: the same rows, placed here
            local x, y = 0, 0
            for _, b in ipairs(shown) do
                local bw = b:GetWidth() or 60
                if x > 0 and x + bw > (h.bar:GetWidth() or 0) then x, y = 0, y + 28 end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", h.bar, "TOPLEFT", x, -y)
                x = x + bw + 6
            end
            barH = y + 24
        end
        h.what:ClearAllPoints()
        h.what:SetPoint("TOPLEFT", 0, -(114 + (tonumber(barH) or 24) + 12))
        h.what:SetPoint("RIGHT", body, "RIGHT", 0, 0)
        local opts, chosen = {}, nil
        h.people = {}
        for _, m in ipairs(LootMaster:RaidPeople()) do
            local cc = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
            opts[#opts + 1] = { value = m.name, text = m.name, color = cc and { r = cc.r, g = cc.g, b = cc.b } or nil }
            h.people[#h.people + 1] = m.name
            if m.name == f.chosen then chosen = m.name end
        end
        h.to:SetOptions(opts)
        h.to:SetValue(chosen)
        h.price:SetText("")
        h.before = nil
        h.key = list[1].key
        h.err:SetText(#opts == 0 and L["Nobody else is in the raid."] or "")
        h:Show()
        refresh()
    end
end

function LootMaster:BuildLootTable()
    local C, UI = GuildOS.Colors, GuildOS.UI
    -- Its own surface, as every window of the addon (#413): StylePopup only borders a backdrop its
    -- caller made, and with none the table opened see-through, the world behind it.
    local f = UI:CreatePanel(UIParent, "GuildOSLootTable")
    f:SetSize(TABLE_W, TABLE_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    UI:StylePopup(f)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetResizable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()

    -- Title: what is being given, by which rule, and the three steps. With the kit, the floating window's header (the
    -- mockup's .fw "lootMaster"): the title in Cinzel gold, the rule beside it, the steps by the round red close.
    local Kit = rawget(GuildOS, "Kit")
    if Kit then
        Kit:Dress(f, L["Loot table"])
        f.title, f.ruleText = f.titleText, f.subText
    else
        f.title = UI:CreateTitle(f, L["Loot table"], 14)
        f.title:SetPoint("TOPLEFT", 12, -10)
        f.ruleText = UI:CreateText(f, "", 10, C.labelDim.r, C.labelDim.g, C.labelDim.b)
        f.ruleText:SetPoint("LEFT", f.title, "RIGHT", 12, 0)
        local close = UI:CreateCloseButton(f)
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
        local titleSep = UI:CreateSeparator(f)
        titleSep:SetPoint("TOPLEFT", 8, -32)
        titleSep:SetPoint("TOPRIGHT", -8, -32)
    end
    -- Where the item is, as three steps (issue #635), in the header since #722: pick, rolling, give. The one now in
    -- the soft gold, the done ones ticked for whoever does not read colour.
    f.steps = {}
    for i = 3, 1, -1 do
        local st = tableText(Kit and f.header or f, 11, C.labelDim)
        if i < 3 then st:SetPoint("RIGHT", f.steps[i + 1], "LEFT", -14, 0)
        elseif Kit then st:SetPoint("RIGHT", f.closeBtn, "LEFT", -12, 0)
        else st:SetPoint("TOPRIGHT", -34, -12) end
        f.steps[i] = st
    end
    f.ruleText:SetPoint("RIGHT", f.steps[1], "LEFT", -14, 0)
    if f.ruleText.SetWordWrap then f.ruleText:SetWordWrap(false) end

    -- The resize grip.
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing() end)
    local gripMark = grip:CreateTexture(nil, "OVERLAY")
    if GuildOS.IS_LITE then
        -- GuildOS Lite (issue #480): the game's own size grabber.
        gripMark:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        gripMark:SetAllPoints(grip)
    else
        gripMark:SetTexture("Interface\\Buttons\\WHITE8x8")
        gripMark:SetWidth(8)
        GuildOS.UI:Hairline(gripMark)
        gripMark:SetPoint("BOTTOMRIGHT", -2, 3)
        gripMark:SetVertexColor(C.lineHi.r, C.lineHi.g, C.lineHi.b, 1)
    end

    -- ── Left: the boss's items, then what was given tonight ──────────
    local left = CreateFrame("Frame", nil, f)
    left:SetPoint("TOPLEFT", TABLE_PAD, -40)
    left:SetPoint("BOTTOMLEFT", TABLE_PAD, TABLE_PAD)
    left:SetWidth(TABLE_LIST_W)
    f.left = left
    -- The headers are quiet: gold is what is chosen, never a label (issue #722).
    local function quiet(fs) fs:SetTextColor(C.label.r, C.label.g, C.label.b) return fs end
    local itemsHdr = quiet(UI:CreateHeaderText(left, L["Boss items"], 10))
    itemsHdr:SetPoint("TOPLEFT", 0, 0)
    f.itemsHdr = itemsHdr
    f.itemRows = {}
    local nightHdr = quiet(UI:CreateHeaderText(left, L["Delivered tonight"], 10))
    f.nightHdr = nightHdr
    -- The header opens and folds the list; the choice is kept.
    local nightToggle = CreateFrame("Button", nil, left)
    nightToggle:SetSize(TABLE_LIST_W, 24)
    nightToggle:SetScript("OnClick", function()
        local db = GuildOS.db and GuildOS.db.lootMaster
        if type(db) == "table" then db.nightOpen = not db.nightOpen end
        LootMaster:RefreshRollFrame()
    end)
    f.nightToggle = nightToggle
    f.nightLines = {}
    local undoBtn = UI:CreateButton(left, L["Undo last award"], TABLE_LIST_W, 22)
    undoBtn:SetPoint("BOTTOMLEFT", 0, 0)
    f.act = {}
    f.act.undo = function()
        f:StopUndo()
        local award, why = LootMaster:UndoLastAward()
        f.goNext = nil
        if award then
            f:Say(string.format(L["Undone: %s"], award.link))
            -- Back to the item: it is to give again.
            for _, item in ipairs(LootMaster.lootItems or {}) do
                if item.link == award.link then f.selected, f.picked = item, nil break end
            end
        else
            f:Say(why, C.danger)
        end
        LootMaster:RefreshRollFrame()
    end
    undoBtn:SetScript("OnClick", f.act.undo)
    f.undoBtn = undoBtn
    local vDiv = f:CreateTexture(nil, "ARTWORK")
    if GuildOS.IS_LITE then vDiv:SetWidth(1) else vDiv:SetTexture("Interface\\Buttons\\WHITE8x8") end   -- Lite: no art
    GuildOS.UI:Hairline(vDiv, "Width")
    vDiv:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
    vDiv:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 6, 0)
    vDiv:SetVertexColor(C.line.r, C.line.g, C.line.b, 1)

    -- ── Right: the item picked ───────────────────────────────────────
    local right = CreateFrame("Frame", nil, f)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 14, 0)
    right:SetPoint("BOTTOMRIGHT", -TABLE_PAD, TABLE_PAD)
    f.right = right
    -- The item in its icon and its quality's colour, what it is under it (the game's tooltip on hover); at its right
    -- the clock and how many answered; under both, the bar that runs out. The bar and the clock keep their place
    -- with no roll open: nothing moves when one starts (issue #722).
    f.itemBtn = self:PopupItemButton(right, 40)
    f.itemBtn:SetPoint("TOPLEFT", 0, 0)
    f.clock = tableText(right, 24, C.gold2, "countdown")
    f.clock:SetPoint("TOPRIGHT", 0, 2)
    f.clock:SetJustifyH("RIGHT")
    f.clockNote = tableText(right, 11, C.textSoft)
    f.clockNote:SetPoint("TOPRIGHT", 0, -27)
    f.clockNote:SetJustifyH("RIGHT")
    f.itemText = tableText(right, 14)
    f.itemText:SetPoint("TOPLEFT", 50, -3)
    f.itemWhat = tableText(right, 11, C.textSoft)
    f.itemWhat:SetPoint("TOPLEFT", 50, -24)
    f.bar = CreateFrame("StatusBar", nil, right)
    f.bar:SetPoint("TOPLEFT", 0, -46)
    f.bar:SetPoint("TOPRIGHT", 0, -46)
    f.bar:SetHeight(4)
    f.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    f.bar:Hide()

    -- Answer for someone with no GuildOS (issue #334): the name, the answer, the bid when it asks for
    -- one. The loot master's own answer is the raiders' popup's (issue #633).
    local strip = CreateFrame("Frame", nil, right)
    strip:SetPoint("TOPLEFT", 0, -TABLE_HEAD_Y)
    strip:SetPoint("TOPRIGHT", 0, -TABLE_HEAD_Y)
    strip:SetHeight(24)
    local forLabel = tableText(strip, 11, C.textSoft)
    forLabel:SetPoint("LEFT", 0, 0)
    forLabel:SetText(L["Answer for someone:"])
    local forBox = lootEditBox(strip, 110, false, 48)
    forBox:SetPoint("LEFT", forLabel, "RIGHT", 6, 0)
    local forAnswer = UI:CreateDropdown(strip, 90, 22)
    forAnswer:SetPoint("LEFT", forBox, "RIGHT", 6, 0)
    local forBid = lootEditBox(strip, 56, true, 7)
    forBid:SetPoint("LEFT", forAnswer, "RIGHT", 6, 0)
    local forEnter = UI:CreateButton(strip, L["Enter answer"], 100, 22)
    forEnter:SetPoint("LEFT", forBid, "RIGHT", 6, 0)
    local function entered(row, why, n)
        if not row then GuildOS:Print("|cffFF4444" .. LootMaster:WhyNot(why, n) .. "|r") end
        return row
    end
    forEnter:SetScript("OnClick", function()
        if entered(LootMaster:EnterAnswer(forBox:GetText(), forAnswer:GetValue(), tonumber(forBid:GetText()))) then
            forBox:SetText("")
        end
    end)
    f.strip, f.forBox, f.forAnswer, f.forBid, f.forEnter = strip, forBox, forAnswer, forBid, forEnter

    -- The candidates.
    -- The shared header row: no fill, a 1px rule under it, ending where the rows end (#371).
    local gutter = tonumber(UI.SCROLL_GUTTER) or 12
    local head = UI:CreateTableHeader(right)
    head:SetPoint("TOPLEFT", 0, -TABLE_HEAD_Y)
    head:SetPoint("TOPRIGHT", -gutter, -TABLE_HEAD_Y)
    f.head = head
    f.heads = {}
    local TITLES = { rank = "#", name = L["Player"], answer = L["Answer"], why = L["Why they are here"],
        plus = "+1", att = L["Att%"], roll = L["Roll"], score = L["GuildOS Score"] }
    for _, col in ipairs(TABLE_COLS) do f.heads[col.key] = quiet(UI:CreateHeaderText(head, TITLES[col.key], 10)) end
    f.heads.roll:SetJustifyH("RIGHT")
    f.heads.score:SetJustifyH("RIGHT")
    local scroll, child = UI:CreateScrollFrame(right, "GuildOSLootTableScroll")
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", 0, TABLE_FOOT + 68)
    UI:BindScrollChildWidth(scroll, child)   -- the rows stop short of the scroll bar (#371)
    f.scroll, f.scrollContent = scroll, child
    f.rows = {}

    -- With nobody to list: what to do, where the candidates come.
    f.empty = UI:CreateText(right, "", 13, C.textSoft.r, C.textSoft.g, C.textSoft.b)
    f.empty:SetPoint("LEFT", scroll, "LEFT", 20, 0)
    f.empty:SetPoint("RIGHT", scroll, "RIGHT", -20, 0)
    f.empty:SetJustifyH("CENTER")
    f.empty:Hide()

    -- The decision, in a sentence, before the button that carries it out.
    f.decision = UI:CreateText(right, "", 12, C.text.r, C.text.g, C.text.b)
    f.decision:SetPoint("BOTTOMLEFT", 0, TABLE_FOOT + 30)
    f.decision:SetPoint("BOTTOMRIGHT", 0, TABLE_FOOT + 30)
    f.decision:SetJustifyH("LEFT")
    if f.decision.SetWordWrap then f.decision:SetWordWrap(true) end
    -- What just happened, and why something was refused. Its ink is its meaning: `ink` a colour of the palette.
    f.status = tableText(right, 11, C.textSoft)
    function f:Say(text, ink)
        ink = ink or C.textSoft
        self.status:SetText(text or "")
        self.status:SetTextColor(ink.r, ink.g, ink.b)
    end

    -- How long the next rolls stay open (issue #722), a click each; while one is open, more time for it. One line
    -- over the buttons, its place kept.
    local times = CreateFrame("Frame", nil, right)
    times:SetPoint("BOTTOMLEFT", 0, TABLE_FOOT)
    times:SetPoint("BOTTOMRIGHT", 0, TABLE_FOOT)
    times:SetHeight(24)
    local timesLabel = tableText(times, 11, C.label)
    timesLabel:SetPoint("LEFT", 0, 0)
    timesLabel:SetText(L["Roll time (seconds)"])
    f.times, f.timeBtns = times, {}
    for i = 1, #ROLL_TIMES + 1 do
        local b = UI:CreateButton(times, "00", 36, 24)
        UI:SetButtonVariant(b, "chip")
        b:SetPoint("LEFT", i == 1 and timesLabel or f.timeBtns[i - 1], "RIGHT", i == 1 and 8 or 4, 0)
        b:SetScript("OnClick", function(self)
            LootMaster:PickRollTime(self.secs)
            LootMaster:RefreshRollFrame()
        end)
        b:HookScript("OnEnter", function(self)
            local own = self.secs == LootMaster:DefaultRollTime(LootMaster:Rule())
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(own and L["The loot rule's own time."] or L["For every roll of tonight, until you pick another."], 1, 1, 1)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        f.timeBtns[i] = b
    end
    local moreTime = UI:CreateButton(right, string.format(L["+%d seconds"], LootMaster.MORE_TIME), 100, 24)
    moreTime:SetPoint("BOTTOMLEFT", 0, TABLE_FOOT)
    moreTime:SetScript("OnClick", function()
        LootMaster:ExtendRoll()
        LootMaster:UpdateRollTimer()
    end)
    f.moreTime = moreTime

    -- The window is never narrower than the strip (the bid's box included, and the translation's
    -- longer label and button): below that, its controls ran into each other.
    local stripW = forLabel:GetStringWidth() + 6 + forBox:GetWidth() + 6 + forAnswer:GetWidth()
        + 6 + forBid:GetWidth() + 6 + forEnter:GetWidth()
    -- Nor than the roll time's line, with the rule's own time beside the others.
    local timesW = timesLabel:GetStringWidth() + 8 + #f.timeBtns * 40
    local minW = math.max(TABLE_MIN_W, math.ceil(math.max(stripW, timesW)) + TABLE_PAD * 2 + TABLE_LIST_W + 14)
    if f.SetResizeBounds then f:SetResizeBounds(minW, TABLE_MIN_H) elseif f.SetMinResize then f:SetMinResize(minW, TABLE_MIN_H) end
    if f:GetWidth() < minW then f:SetWidth(minW) end

    -- One button a step (issue #635): Start roll, End roll now or Give to <name>, in one place; More
    -- holds the rest (Roll anyway, Disenchant, Cancel roll, Undo last award, Answer for someone).
    local awardBtn = UI:CreateButton(right, L["Give"], TABLE_BTN_W, TABLE_BTN_H)
    UI:SetButtonVariant(awardBtn, "primary")
    awardBtn:SetPoint("BOTTOMLEFT", 0, 0)
    local endBtn = UI:CreateButton(right, L["End roll now"], TABLE_BTN_W, TABLE_BTN_H)
    UI:SetButtonVariant(endBtn, "primary")
    endBtn:SetPoint("BOTTOMLEFT", 0, 0)
    endBtn:SetScript("OnClick", function()
        if GetTime() < (f.settledAt or 0) then return end
        LootMaster:EndRolling(true)    -- a click: the winner line goes out on Forever too (#63)
        LootMaster:RefreshRollFrame()
    end)
    local openBtn = UI:CreateButton(right, L["Start roll"], TABLE_BTN_W, TABLE_BTN_H)
    UI:SetButtonVariant(openBtn, "primary")
    openBtn:SetPoint("BOTTOMLEFT", 0, 0)
    local moreBtn = UI:CreateButton(right, L["More"], 90, TABLE_BTN_H)
    moreBtn:SetPoint("LEFT", openBtn, "RIGHT", 8, 0)
    -- Kept for what they do, out of sight: More calls them.
    local deBtn = UI:CreateButton(right, L["Disenchant"], 100, 26)
    deBtn:Hide()
    local cancelBtn = UI:CreateButton(right, L["Cancel roll"], 100, 26)
    UI:SetButtonVariant(cancelBtn, "danger")
    cancelBtn:Hide()
    undoBtn:Hide()
    -- After a give: Undo, for UNDO_TOAST seconds, at the end of the line that says it was given.
    local undoNow = UI:CreateButton(right, L["Undo"], 70, 24)
    UI:SetButtonVariant(undoNow, "ghost")
    undoNow:SetScript("OnClick", function() f.act.undo() end)
    undoNow:Hide()
    function f:StopUndo()
        undoNow:Hide()
        if self.undoTimer then self.undoTimer:Cancel(); self.undoTimer = nil end
    end
    -- An item went to `who`: said, with Undo within reach for a moment (issue #635); More keeps it after.
    function f:SayGiven(link, who)
        self:StopUndo()
        self:Say(string.format("\226\156\147 %s \226\134\146 %s", tostring(link):match("%[(.-)%]") or tostring(link), who or "?"), C.ok)
        if not LootMaster:LastAward() then return end
        undoNow:Show()
        self.undoTimer = newTimer(UNDO_TOAST, function()
            f.undoTimer = nil
            undoNow:Hide()
            f:Say("")
            LootMaster:RefreshRollFrame()
        end)
    end
    -- Straight to somebody, with no roll (issue #738): beside More where the row has room, always inside it.
    local handBtn = UI:CreateButton(right, L["Award to..."], 90, TABLE_BTN_H)
    handBtn:SetScript("OnClick", function() if f.selected then f.act.hand(f.selected) end end)
    f.handBtn = handBtn
    -- The roll ended and somebody may take the item: the same item rolled again, from nothing (issue #737).
    local againBtn = UI:CreateButton(right, L["Roll again"], 90, TABLE_BTN_H)
    againBtn:SetWidth(math.max(90, math.ceil(againBtn.label:GetStringWidth() or 0) + 24))
    againBtn:SetScript("OnClick", function()
        if GetTime() >= (f.settledAt or 0) then f.act.again() end
    end)
    againBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["The answers so far are dropped and the raid is asked again."], 1, 1, 1)
        GameTooltip:Show()
    end)
    againBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.againBtn = againBtn
    f.awardBtn, f.endBtn, f.openBtn, f.deBtn, f.cancelBtn = awardBtn, endBtn, openBtn, deBtn, cancelBtn
    f.moreBtn, f.undoNow = moreBtn, undoNow
    moreBtn:SetScript("OnClick", function(self)
        UI:ShowContextMenu(self, function(add)
            local item, isML = f.selected, LootMaster:IsMasterLooter()
            if #LootMaster.pendingTrades > 0 then
                add({ text = string.format(L["Items to hand over (%d)"], #LootMaster.pendingTrades),
                    func = function() LootMaster:ShowHandover() end })
            end
            local loot = LootMaster.activeLoot
            local ours = loot and item and loot.link == item.link and not loot.delivered
            if item and isML and not ours and awardBtn:IsShown() then
                add({ text = L["Roll anyway"], func = function() f.act.open() end })
            end
            if ours and isML and loot.ended and not LootMaster:OpenRoll() then
                add({ text = L["Roll again"], func = function() f.act.again() end })
            end
            if item and isML and not LootMaster:OpenRoll() then
                add({ text = L["Award to..."], func = function() f.act.hand(item) end })
            end
            if item and isML then add({ text = L["Disenchant"], func = function() f.act.de() end }) end
            if ours then add({ text = L["Cancel roll"], func = function() f.act.cancel() end }) end
            if LootMaster:LastAward() then add({ text = L["Undo last award"], func = function() f.act.undo() end }) end
            add({ text = L["Answer for someone"], checked = function() return f.forOpen and true or false end,
                func = function() f.forOpen = not f.forOpen; LootMaster:RefreshRollFrame() end })
        end)
    end)

    -- Change who got it (issue #681): over the right side, for an item given tonight. Opened from its line in
    -- "Delivered tonight"; an officer picks who has it now and moves it.
    local mv = UI:CreatePanel(right, nil, (right:GetFrameLevel() or 1) + 20)
    mv:SetAllPoints(right)
    mv:EnableMouse(true)
    coverBehind(mv)
    mv:Hide()
    -- Its contents sit 10 px inside the card's edge (UX review of #691).
    local body = CreateFrame("Frame", nil, mv)
    body:SetPoint("TOPLEFT", 10, -10)
    body:SetPoint("BOTTOMRIGHT", -10, 10)
    local mvTitle = UI:CreateHeaderText(body, L["Change who got it"], 12)
    mvTitle:SetPoint("TOPLEFT", 0, 0)
    mv.item = tableText(body, 13)
    mv.item:SetPoint("TOPLEFT", 0, -22)
    mv.item:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    mv.now = tableText(body, 11, C.silver)
    mv.now:SetPoint("TOPLEFT", 0, -42)
    local toLabel = tableText(body, 11, C.label)
    toLabel:SetPoint("TOPLEFT", 0, -68)
    toLabel:SetText(L["Who has it now"])
    mv.to = UI:CreateDropdown(body, 200, 24)
    mv.to:SetPoint("TOPLEFT", 0, -84)
    mv.to:SetPlaceholder(L["Pick a raid member"])
    mv.what = tableText(body, 11, C.labelDim)
    mv.what:SetPoint("TOPLEFT", 0, -118)
    mv.what:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    if mv.what.SetWordWrap then mv.what:SetWordWrap(true) end
    mv.err = tableText(body, 11, C.danger)
    mv.err:SetPoint("BOTTOMLEFT", 0, 34)
    mv.err:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    local mvGo = UI:CreateButton(body, L["Move"], 170, 26)
    UI:SetButtonVariant(mvGo, "primary")
    mvGo:SetPoint("BOTTOMLEFT", 0, 0)
    local mvCancel = UI:CreateButton(body, L["Cancel"], 90, 26)
    mvCancel:SetPoint("BOTTOMLEFT", 176, 0)
    mvCancel:SetScript("OnClick", function() mv:Hide(); LootMaster:RefreshRollFrame() end)
    mv.go = mvGo
    f.move = mv
    -- What moving `award` to `to` does, in one line.
    local function whatMoves(award, to)
        if not to then return "" end
        local cost = award.charged and award.charged > 0 and award.charged or nil
        if cost then
            return string.format(L["%s gets back the %d points it cost. %s is charged %d. Counters and queue move with it."],
                award.player, cost, to, cost)
        end
        return string.format(L["Loot history will show %s. Counters and queue move with it."], to)
    end
    local function refreshMove()
        local award, to = mv.award, mv.to:GetValue()
        mvGo.label:SetText(to and string.format(L["Move to %s"], to) or L["Move"])
        mv.what:SetText(award and whatMoves(award, to) or "")
        local why = award and LootMaster:WhyNotMove(award, to or "\1")
        mv.err:SetText(to and why or "")
        if award and to and not why then mvGo:Enable() else mvGo:Disable() end
    end
    mv.to.onSelect = function() refreshMove() end
    mvGo:SetScript("OnClick", function()
        local award, to = mv.award, mv.to:GetValue()
        local moved, why = LootMaster:MoveAward(award, to)
        if moved then mv.award = nil end
        if not moved then mv.err:SetText(why or "") return end
        mv:Hide()
        f:Say(string.format(L["|cff4CFF4CMoved to %s.|r"], to))
        LootMaster:RefreshRollFrame()
    end)
    f.act.move = function(award)
        mv.award = award
        mv.item:SetText(award.link or "?")
        mv.now:SetText(string.format(L["Given to %s"], award.player or "?"))
        local opts = {}
        for _, m in ipairs(LootMaster:RaidPeople()) do
            if m.name ~= award.player then
                local cc = m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
                opts[#opts + 1] = { value = m.name, text = m.name, color = cc and { r = cc.r, g = cc.g, b = cc.b } or nil }
            end
        end
        mv.to:SetOptions(opts)
        mv.to:SetValue(nil)
        refreshMove()
        -- What refuses this award whoever is picked (not an officer, charged by the officers), said at once.
        local why = LootMaster:WhyNotMove(award, "\1")
        mv.err:SetText(why or (#opts == 0 and L["Nobody else is in the raid."]) or "")
        mv:Show()
        LootMaster:RefreshRollFrame()   -- the line stays marked while its change is open
    end

    self:BuildHandPanel(f, right)

    -- Another item than the one rolling: the open roll is ended, awarded or cancelled first, never
    -- dropped by a click on a second item (audit L4).
    local function takeItem(item)
        local loot = LootMaster.activeLoot
        if loot and loot.link == item.link then return true end
        local open = LootMaster:OpenRoll()
        if open then
            f:Say(L["Roll in progress: "] .. open, C.danger)
            return false
        end
        return LootMaster:SetActiveLoot(item.link, item.slot, tonumber(item.link:match("item:(%d+)")))
    end
    -- Start roll, End roll now and Give share one place: when what the button does changes under the cursor (the
    -- time ran out, the next item came), a click already on its way is let go. Give cannot be taken back.
    local function settling() return GetTime() < (f.settledAt or 0) end
    awardBtn:SetScript("OnClick", function()
        if settling() then return end
        local item, who = f.selected, f.chosen
        if not (item and who) then return end
        if not takeItem(item) then return end
        -- The award is written once the game confirms the item left the corpse: RefreshRollFrame says it then, and
        -- goes on to the next item.
        f:StopUndo()
        f.goNext = { link = item.link, had = #LootMaster:AwardsOf(item.link) }
        f:Say("")
        LootMaster:AwardLoot(who)
        if LootMaster.pendingGive then f:Say(string.format(L["Giving to %s..."], who)) end   -- refused: the chat line says why
        f.picked = nil
        LootMaster:RefreshRollFrame()
        LootMaster:TradeAfterGive(who)
    end)
    f.act.open = function()
        local item = f.selected
        if not item then return end
        -- One roll at a time: the one that is open is ended, awarded or cancelled first.
        local open = LootMaster:OpenRoll()
        if open then
            f:Say(L["Roll in progress: "] .. open, C.danger)
            return
        end
        f:StopUndo()
        f:Say("")
        LootMaster:AnnounceItem(item.link, item.slot)
        LootMaster:ShowRollFrame()
    end
    -- The item of a roll that ended, rolled again (issue #737). The answers it has go for good, so they are asked
    -- about first; with none there is nothing to lose.
    GuildOS.Dialogs = GuildOS.Dialogs or {}
    GuildOS.Dialogs["GUILDOS_ROLL_AGAIN"] = {
        text = L["Roll %s again? The answers so far (%d) are dropped."],
        button1 = L["Roll again"],
        button2 = L["Keep the answers"],
        danger = true,
        OnAccept = function(_, sid)
            -- Given, cancelled or rolled again meanwhile: the question was of a roll that is no more.
            local loot = LootMaster.activeLoot
            if not (loot and loot.sid == sid and loot.ended and not loot.delivered) or LootMaster:OpenRoll() then return end
            f:StopUndo()
            f:Say("")
            LootMaster:AnnounceItem(loot.link, loot.slot)
            LootMaster:ShowRollFrame()
        end,
    }
    f.act.again = function()
        local loot, asked = LootMaster.activeLoot, 0
        for _, r in pairs(LootMaster.rolls or {}) do if r.rollType ~= "PASS" then asked = asked + 1 end end
        if not loot or asked == 0 then f.act.open() return end
        GuildOS:ShowDialog("GUILDOS_ROLL_AGAIN", tostring(loot.link):match("%[(.-)%]") or loot.link, asked, loot.sid)
    end
    openBtn:SetScript("OnClick", function() if not settling() then f.act.open() end end)
    f.act.de = function()
        local item = f.selected
        if not item then return end
        if not takeItem(item) then return end
        local loot = LootMaster.activeLoot
        f:StopUndo()
        f:Say("")
        f.goNext = { link = item.link, had = #LootMaster:AwardsOf(item.link) }
        LootMaster:SendToDisenchanter(loot.link, loot.slot, loot.itemId)
        LootMaster:RefreshRollFrame()
    end
    deBtn:SetScript("OnClick", f.act.de)
    -- Who disenchants is set in the Loot window's Rule tab, its one place (issue #346).
    deBtn:SetScript("OnEnter", function(self)
        local de = LootMaster:GetDisenchanter()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Send to Disenchant"], 1, 1, 1)
        if de ~= "" then
            GameTooltip:AddLine(de, 0.3, 1, 0.3)
        else
            GameTooltip:AddLine(L["No disenchanter set: Loot, Rule tab."], 1, 0.3, 0.3)
        end
        GameTooltip:Show()
    end)
    deBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.act.cancel = function()
        LootMaster:CancelRolling()
        LootMaster:RefreshRollFrame()
    end
    cancelBtn:SetScript("OnClick", f.act.cancel)

    f:SetScript("OnHide", function()
        if f.ticker then f.ticker:Cancel(); f.ticker = nil end
        local wasTest = LootMaster.testMode
        LootMaster.testMode = false
        -- Closed with an item still to give (by mistake, often): one line saying how to get it back. Not when the
        -- whole interface hid (a cinematic), nor for the settings' test table.
        if not wasTest and UIParent:IsShown() and LootMaster:HasUndelivered() then
            GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["The loot table closed with items still to give."] .. " "
                .. LootMaster:ReopenHint())
        end
    end)
    UI:MakeResponsive(f, function() LootMaster:RefreshRollFrame() end)
    return f
end

-- The table, built the first time; the loot window, the roll tracker and the settings' test all show it.
function LootMaster:LootTable()
    if not self.lootTable then
        self.lootTable = self:BuildLootTable()
        self.lootFrame, self.rollFrame = self.lootTable, self.lootTable
    end
    return self.lootTable
end

showTable = function(self)
    local f = self:LootTable()
    f:Show()
    if not f.ticker then
        f.ticker = GuildOS.Compat.NewTicker(1, function() LootMaster:UpdateRollTimer() end)
    end
    self:RefreshRollFrame()
    return f
end

-- The boss's items, as the loot window lists them: { { slot, link, name, quality }, ... }.
function LootMaster:ShowLootFrame(items)
    self.lootItems = items or {}
    self.lootShownAt = GetServerTime()
    local f = self:LootTable()
    f.selected, f.picked, f.goNext = self.lootItems[1], nil, nil
    f:StopUndo()
    f:Say("")
    showTable(self)
end

-- A roll announced (from the table, a bag click or the settings' test): its item joins the list.
function LootMaster:ShowRollFrame()
    local f = self:LootTable()
    local loot = self.activeLoot
    if loot then
        self.lootItems = self.lootItems or {}
        local found
        for _, item in ipairs(self.lootItems) do
            if item.link == loot.link then found = item end
        end
        -- Equal items from the bags (issue #772): a line each, after those given already.
        if self:CopiesLeft() > 1 then
            local lines = #self:AwardsOf(loot.link) + self:CopiesLeft()
            for _, item in ipairs(self.lootItems) do if item.link == loot.link then lines = lines - 1 end end
            local _, _, q = GuildOS.Compat.GetItemInfo(loot.link)
            for _ = 1, lines do
                table.insert(self.lootItems, { slot = loot.slot, link = loot.link, quality = q or 4 })
            end
            for _, item in ipairs(self.lootItems) do
                if item.link == loot.link and self:ItemState(item) ~= "awarded" then found = item break end
            end
        end
        if not found then
            local _, _, q = GuildOS.Compat.GetItemInfo(loot.link)
            found = { slot = loot.slot, link = loot.link, quality = q or 4 }
            table.insert(self.lootItems, found)
        end
        f.selected, f.picked = found, nil
        self.lootShownAt = self.lootShownAt or GetServerTime()
    end
    showTable(self)
end

----------------------------------------------------------------------
-- Draw the table again: the items and their state, the candidates of the item picked, the decision
-- and what the buttons do now. Every figure is the loot rule's (TableCandidates, WhyHere,
-- DecisionText); this only lays them out.
----------------------------------------------------------------------
function LootMaster:RefreshRollFrame()
    local f = self.lootTable
    if not f or not f:IsShown() then return end
    local C, UI, LR = GuildOS.Colors, GuildOS.UI, GuildOS.LootRule
    local rule = self:Rule()
    local W, H = f:GetWidth() or TABLE_W, f:GetHeight() or TABLE_H

    -- Which rule, of which core.
    local core = self.activeLoot and self.activeLoot.core or self:ActiveCore()
    f.ruleText:SetText(string.format("%s \194\183 %s", (core ~= "" and core) or L["The guild"], LR:ModelName(rule)))

    -- ── The items ───────────────────────────────────────────────────
    local items = self.lootItems or {}
    if not f.selected then f.selected = items[1] end
    -- Given: say to whom, and go on to the next item with no owner (issue #722). One the master looter clicked
    -- meanwhile stays; a second copy of the item is the next one.
    local given = f.goNext and self:AwardsOf(f.goNext.link)
    if given and #given > f.goNext.had then
        local link = f.goNext.link
        f.goNext = nil
        f:SayGiven(link, given[#given].player)
        local still = self.activeLoot
        still = still and still.link == link and not still.delivered   -- its other copy, picked below (issue #772)
        if still then f.picked = nil end
        if not still and f.selected and f.selected.link == link then
            local at = 1
            for i, it in ipairs(items) do if it == f.selected then at = i end end
            for i = 1, #items do
                local it = items[(at - 1 + i) % #items + 1]   -- its own second copy last
                if self:ItemState(it) ~= "awarded" then f.selected, f.picked = it, nil break end
            end
        end
    end
    -- A copy given while its roll still gives another (issue #772): the one to give is the one picked.
    local open = self.activeLoot
    if open and f.selected and open.link == f.selected.link and self:ItemState(f.selected) == "awarded" then
        for _, it in ipairs(items) do
            if it.link == open.link and self:ItemState(it) ~= "awarded" then f.selected = it break end
        end
    end
    f.itemsHdr:SetText(string.format(L["BOSS ITEMS (%d)"], #items))
    local y = 22
    -- A long list keeps every item in sight: its rows close up, down to two lines of text.
    local itemH = math.max(30, math.min(TABLE_ITEM_H, math.floor((H - 40 - TABLE_PAD - y - 34) / math.max(1, #items))))
    for i, item in ipairs(items) do
        local row = f.itemRows[i]
        if not row then
            row = tableRow(f.left)
            row.icon = self:PopupItemButton(row, TABLE_ITEM_ICON)
            row.icon:EnableMouse(false)   -- the row is what is clicked
            row.icon:SetPoint("LEFT", 8, 0)
            row.name = tableText(row, 12)
            row.state = tableText(row, 11, C.labelDim)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetScript("OnClick", function(self, button)
                f.selected, f.picked, f.clicked = self.item, nil, true
                if not f.undoTimer then f:Say("") end
                LootMaster:RefreshRollFrame()
                if button == "RightButton" and f.handBtn:IsEnabled() then f.act.hand(self.item) end
            end)
            row:SetScript("OnEnter", function(self)
                hoverRow(self, true)
                GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
                GameTooltip:SetHyperlink(self.item.link)
                if LootMaster:IsMasterLooter() then GameTooltip:AddLine(L["Right-click: Award to..."], 0.8, 0.8, 0.8) end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function(self) hoverRow(self, false); GameTooltip:Hide() end)
            f.itemRows[i] = row
        end
        row.item = item
        row:SetSize(TABLE_LIST_W, itemH - 2)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        local icon = math.min(TABLE_ITEM_ICON, itemH - 6)
        row.icon:SetSize(icon, icon)
        self:FillPopupItemButton(row.icon, item.link)
        for part, dy in pairs({ name = 7.5, state = -7.5 }) do
            row[part]:ClearAllPoints()
            row[part]:SetPoint("LEFT", row, "LEFT", TABLE_ITEM_ICON + 16, dy)
            row[part]:SetPoint("RIGHT", row, "RIGHT", -6, dy)
        end
        row.name:SetText(item.name or tostring(item.link):match("%[(.-)%]") or item.link)
        local state, text = self:ItemState(item)
        row.stateKey = state
        local gone = state == "awarded"
        row.state:SetText((gone and "\226\156\147 " or "") .. text)
        local qc = GuildOS.QualityColors[item.quality] or GuildOS.QualityColors[4]
        local on = f.selected == item
        local quiet = on and C.label or C.labelDim   -- on the gold wash the dim one falls under 4.5:1
        local nameInk = gone and quiet or onDark(qc, on)
        row.name:SetTextColor(nameInk.r, nameInk.g, nameInk.b)
        row.icon:SetAlpha(gone and 0.45 or 1)
        local ink = (gone and C.ok) or ((state == "rolling" or state == "ended") and C.gold2) or quiet
        row.state:SetTextColor(ink.r, ink.g, ink.b)
        markRow(row, on)
        row:Show()
        y = y + itemH
    end
    for i = #items + 1, #f.itemRows do f.itemRows[i]:Hide() end

    -- What was given tonight, newest first, as many as the column has room for.
    -- Folded by default, on one line that opens it (UX review of #635): the three steps stay the focus.
    y = y + 10
    local night = self:NightAwards(core)
    local cfgDb = GuildOS.db and GuildOS.db.lootMaster
    local nightOpen = type(cfgDb) == "table" and cfgDb.nightOpen == true
    f.nightHdr:ClearAllPoints()
    f.nightHdr:SetPoint("TOPLEFT", 0, -y)
    f.nightHdr:SetText(string.format(L["Delivered tonight (%d)"], #night) .. (nightOpen and " \226\150\190" or " \226\150\184"))
    f.nightToggle:ClearAllPoints()
    f.nightToggle:SetPoint("TOPLEFT", 0, -(y - 4))
    y = y + 18
    -- Each line a button (issue #681): an officer clicks it to change who got that item.
    local room = nightOpen and math.max(0, math.floor((H - 40 - TABLE_PAD - y - 30) / NIGHT_ROW_H)) or 0
    local canMove = GuildOS:IsOfficer()
    for i = 1, math.max(#f.nightLines, math.min(room, #night)) do
        local line = f.nightLines[i] or self:NightLine(f)
        f.nightLines[i] = line
        local a = i <= room and night[i]
        line.award = a or nil
        if a then
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", 0, -(y + (i - 1) * NIGHT_ROW_H))
            line.text:SetText(string.format("%s \226\134\146 %s", GuildOS.Compat.GetItemInfo(a.link) or a.link or "?", a.player or "?"))
            line.text:SetTextColor(C.silver.r, C.silver.g, C.silver.b)
            if canMove then line:Enable() else line:Disable() end
            -- The line whose change is open stays marked (UX review of #691).
            line.open = f.move and f.move:IsShown() and f.move.award == a or nil
            line.wash:SetShown(line.open and true or false)
            line:Show()
        else
            line:Hide()
        end
    end
    if #night == 0 and nightOpen then
        local line = f.nightLines[1] or self:NightLine(f)
        f.nightLines[1] = line
        line.award, line.open = nil, nil
        line.wash:Hide()
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 0, -y)
        line.text:SetText(L["Nothing given yet."])
        line.text:SetTextColor(C.labelDim.r, C.labelDim.g, C.labelDim.b)
        line:Disable()
        line:Show()
    end
    -- An award gone from the list (undone, moved past the night) closes its change.
    if f.move and f.move:IsShown() and (not f.move.award or f.move.award.undone) then f.move:Hide() end
    -- "Award to..." is of one item: another picked, or a roll opened, closes it.
    if f.hand:IsShown() and (f.hand.item ~= f.selected or self:OpenRoll()) then f.hand:Hide() end

    -- ── The item picked ─────────────────────────────────────────────
    local item = f.selected
    f.itemBtn:SetShown(item ~= nil)
    if item then
        self:FillPopupItemButton(f.itemBtn, item.link)
        local r, g, b = self:PopupItemColor(item.link)
        f.itemText:SetText(inked(onDark({ r = r, g = g, b = b }), item.name or tostring(item.link):match("%[(.-)%]") or item.link))
    else
        f.itemText:SetText(L["|cff888888Select an item from the left.|r"])
    end
    local answers = LR:Responses(rule)
    local opts = {}
    for i, r in ipairs(answers) do opts[i] = { value = r.key, text = LR:ResponseLabel(r) } end
    f.forAnswer:SetOptions(opts)
    local keep = false
    for _, o in ipairs(opts) do keep = keep or o.value == f.forAnswer:GetValue() end
    if not keep then f.forAnswer:SetValue(opts[1] and opts[1].value) end
    if LR:HasBids(rule) then f.forBid:Show() else f.forBid:Hide() end
    -- Answer for someone with no GuildOS: behind More (issue #635), the table one step at a time.
    f.strip:SetShown(f.forOpen and true or false)
    local headY = -(TABLE_HEAD_Y + (f.forOpen and TABLE_STRIP_H or 0))
    f.head:ClearAllPoints()
    f.head:SetPoint("TOPLEFT", 0, headY)
    f.head:SetPoint("TOPRIGHT", -(tonumber(UI.SCROLL_GUTTER) or 12), headY)

    local rows, mode, first, tied = self:TableCandidates(item)
    local loot = self.activeLoot
    local ours = loot and item and loot.link == item.link and not loot.delivered
    local ended = ours and loot.ended
    -- How many equal ones this roll gives, or the next one would (issue #772).
    local copies = ours and self:CopiesLeft() or item and self:ItemState(item) ~= "awarded" and self:CopiesFor(item.link, item.slot) or 1
    if copies > 1 then f.itemText:SetText(self:TimesText(f.itemText:GetText(), copies)) end
    -- Whom the Award button gives it to: the one the master looter clicked, while they are still a
    -- candidate; else the rule's first once the answers are in, and before a roll the first on the lists.
    local picked
    for _, r in ipairs(rows) do
        -- Never someone outside the group: the item would go to a trade it can never reach (audit L11).
        if f.picked and r.name == f.picked and r.rollType ~= "PASS" and (mode ~= "lists" or r.inRaid) then
            picked = r.name
        end
    end
    f.picked = picked
    f.chosen = picked or (mode == "lists" and first and first.name) or (ended and first and first.name) or nil

    -- The columns that fit, by priority; no "+1" where the rule keeps no counter.
    local counters = LR:Counters(rule)
    local spec = {}
    for _, col in ipairs(TABLE_COLS) do
        if not (col.key == "plus" and #counters == 0) and not (col.key == "score" and not GuildOS.GearScore) then spec[#spec + 1] = col end
    end
    -- As wide as the scroll child BindScrollChildWidth keeps, from the window's own width.
    local tableW = math.max(1, W - TABLE_LIST_W - TABLE_PAD * 2 - 14 - (tonumber(UI.SCROLL_GUTTER) or 12))
    local layout = UI:ResolveColumns(spec, tableW, 6)
    for _, col in ipairs(TABLE_COLS) do
        local at, fs = layout.byKey[col.key], f.heads[col.key]
        fs:ClearAllPoints()
        if at and at.shown then
            if col.key == "roll" or col.key == "score" then fs:SetPoint("RIGHT", f.head, "LEFT", at.x + at.w - 8, 0)
            else fs:SetPoint("LEFT", f.head, "LEFT", at.x + 10, 0) end
            fs:Show()
        else
            fs:Hide()
        end
    end
    f.layout = layout

    local sealed = LR:BidRules(rule)
    for i, r in ipairs(rows) do
        local row = f.rows[i]
        if not row then
            row = tableRow(f.scrollContent)
            row:SetHeight(TABLE_ROW_H)
            row.cells = {}
            for _, col in ipairs(TABLE_COLS) do
                local key = col.key
                row.cells[key] = tableText(row, (key == "name" and 13) or (key == "roll" and 14) or 12, nil, key == "roll" and "button" or nil)
            end
            row.cells.roll:SetJustifyH("RIGHT")
            row.cells.score:SetJustifyH("RIGHT")
            row.classIcon = row:CreateTexture(nil, "ARTWORK")
            row.classIcon:SetSize(16, 16)
            if not GuildOS.IS_LITE then
                local line = UI:CreateSeparator(row)
                line:SetVertexColor(C.line.r, C.line.g, C.line.b, 0.6)
                line:SetPoint("BOTTOMLEFT", 0, 0)
                line:SetPoint("BOTTOMRIGHT", 0, 0)
            end
            row:SetScript("OnClick", function(self)
                if self.candidate and self.candidate.rollType ~= "PASS" then
                    f.picked, f.clicked = self.candidate.name, true
                    LootMaster:RefreshRollFrame()
                end
            end)
            row:SetScript("OnEnter", function(self)
                hoverRow(self, true)
                if not self.tip or #self.tip == 0 then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(self.tip[1], 1, 1, 1)
                for n = 2, #self.tip do GameTooltip:AddLine(self.tip[n], 0.8, 0.8, 0.8) end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function(self) hoverRow(self, false); GameTooltip:Hide() end)
            f.rows[i] = row
        end
        row.candidate = r
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * TABLE_ROW_H)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * TABLE_ROW_H)
        local pass = r.rollType == "PASS"
        local chosen = f.chosen ~= nil and r.name == f.chosen
        markRow(row, chosen)
        local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.class] or nil
        local values = {}
        -- Equal items (issue #772): every winner of the closed roll is ticked, the one Give is for stays the gold row.
        local wins = mode == "rolls" and ended and copies > 1 and i <= copies and not pass
        values.rank = pass and "-" or wins and "\226\156\147" or tostring(i)
        values.name = r.name or "?"
        if mode == "rolls" then
            local resp = LR:Response(r.rollType, rule)
            values.answer = pass and L["Passed"] or (resp and LR:ResponseLabel(resp)) or tostring(r.rollType or "")
            values.why = pass and "" or self:WhyHere(r, rule)
            if r.rollType == "PASS" then
                values.roll = "-"
            elseif r.bid then
                values.roll = (sealed and not ended) and L["sealed"] or string.format(L["bid %d"], r.bid)
            else
                values.roll = self:RollText(r, rule)
            end
        else
            values.answer = r.listType == "prio" and L["PRIO"] or L["WISH"]
            values.why = (r.listType == "prio" and string.format(L["priority #%d"], r.order or 0)
                or string.format(L["wishlist #%d"], r.order or 0)) .. (r.inRaid and "" or (" \194\183 " .. L["absent"]))
            values.roll = "-"
        end
        -- What the item would do to their GuildOS Score, from the gear their own client sent (#756).
        local gain = GuildOS.GearScore and item and not pass and GuildOS.GearScore:GainFor(r.name, r.class, item.link) or nil
        local gainText, gainInk
        if gain then gainText, gainInk = GuildOS.ScoreTip.GainShort(gain) end
        values.score = gainText or "-"
        local counter = counters[1]
        values.plus = counter and tostring(r.accts and r.accts[counter.key] or 0) or ""
        local ctx = mode == "lists" and self:GetPlayerContext(r.name) or nil
        local att = (ctx and ctx.att25) or r.att25 or 0
        values.att = att .. "%"
        for _, col in ipairs(TABLE_COLS) do
            local fs, at = row.cells[col.key], layout.byKey[col.key]
            fs:SetText(values[col.key] or "")
            if at and at.shown then
                -- The name after its class's icon; the roll ends its column, digits under digits.
                local x, w = at.x + 10, at.w - 12
                if col.key == "name" then x, w = x + 22, w - 22 elseif col.key == "roll" or col.key == "score" then x, w = at.x, at.w - 8 end
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", row, "LEFT", x, 0)
                fs:SetWidth(math.max(1, w))
                fs:Show()
            else
                fs:Hide()
            end
        end
        local faint = pass or (mode == "lists" and not r.inRaid)
        local tc = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[r.class or ""]
        if type(tc) == "table" and tc[4] then
            row.classIcon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CharacterCreate-Classes")
            row.classIcon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
            row.classIcon:SetPoint("LEFT", row, "LEFT", layout.byKey.name.x + 10, 0)
            row.classIcon:SetAlpha(faint and 0.45 or 1)
            row.classIcon:Show()
        else
            row.classIcon:Hide()
        end
        -- Colour is the class's alone here (issue #722): the order of the list already says who is ahead.
        local inks = { rank = wins and C.ok or chosen and C.label or C.labelDim, name = cc and onDark(cc, chosen) or C.text, answer = C.text, why = C.textSoft, roll = C.text,
            score = gainInk or C.labelDim }
        for key, ink in pairs(inks) do
            if faint then ink = C.labelDim end
            row.cells[key]:SetTextColor(ink.r, ink.g, ink.b)
        end
        row.tip = mode == "rolls" and self:RowTip(r, rule) or nil
        if gain then
            local text, _, note = GuildOS.ScoreTip.GainLine(gain)
            row.tip = row.tip or {}
            if text then row.tip[#row.tip + 1] = L["GuildOS Score"] .. ": " .. text end
            if text and note then row.tip[#row.tip + 1] = note end
        end
        row:Show()
    end
    for i = #rows + 1, #f.rows do f.rows[i]:Hide() end
    f.scrollContent:SetHeight(math.max(1, #rows * TABLE_ROW_H))

    -- ── The decision, and the buttons that carry it out ─────────────
    local decision
    if mode == "rolls" then
        decision = self:DecisionText(rows, rule, ended, copies)
        if f.picked and first and f.picked ~= first.name then
            decision = decision .. " " .. string.format(L["You picked %s instead."], f.chosen)
        end
    elseif first then
        decision = string.format(L["%s is first on the lists: award it now, or open a roll."], first.name)
    elseif (tied or 0) > 1 then
        decision = string.format(L["%d share the first place on the lists: open a roll."], tied)
    else
        decision = L["Nobody has it on a list: open a roll."]
    end
    local at, wentTo, _
    if item and mode == "lists" then at, _, wentTo = self:ItemState(item) end
    local gone = at == "awarded"
    if gone then decision = string.format(L["Already given to %s."], wentTo) end
    f.head:SetShown(#rows > 0)
    f.empty:SetShown(#rows == 0)
    f.empty:SetText(item and decision or "")
    f.decision:SetText(#rows > 0 and item and decision or "")
    local isML = self:IsMasterLooter()
    local awardTo = f.chosen
    local rolling = ours and not ended
    -- By trade when the boss's loot window is not open on its slot: the button says so (UX review of #635).
    local byTrade = item and not (self.lootWindowOpen and item.slot)
    f.awardBtn.label:SetText(awardTo and string.format(byTrade and L["Give to %s \194\183 trade"] or L["Give to %s"], awardTo)
        or L["Give"])
    -- One button a step (issue #635): rolling, End roll now; ended, Give to the winner; before a roll,
    -- Give to the one the lists name alone, else Start roll.
    local step
    if rolling then step = 2
    -- Ended with nobody to give it to: the next thing is to roll it again (issue #737).
    elseif ended and not awardTo and not self:OpenRoll() then step = 1
    elseif ended or (mode == "lists" and awardTo) then step = 3
    else step = 1 end
    f.endBtn:SetShown(step == 2)
    f.awardBtn:SetShown(step == 3)
    f.openBtn:SetShown(step == 1)
    f.openBtn.label:SetText((ended and L["Roll again"] or L["Start roll"]) .. (copies > 1 and string.format(" (%dx)", copies) or ""))
    -- What the button does, for whom and with what: changed by anything but a pick in the lists, its clicks wait.
    if step ~= f.nowStep or item ~= f.nowItem or awardTo ~= f.nowFor then
        if not f.clicked then f.settledAt = GetTime() + SETTLE end
        f.nowStep, f.nowItem, f.nowFor = step, item, awardTo
    end
    f.clicked = nil
    UI:SetButtonVariant(f.openBtn, gone and "secondary" or "primary")   -- given: a new roll is not the next thing to do
    local primary = (step == 1 and f.openBtn) or (step == 2 and f.endBtn) or f.awardBtn
    f.moreBtn:ClearAllPoints()
    f.moreBtn:SetPoint("LEFT", primary, "RIGHT", 8, 0)
    -- "Award to..." where primary, More and it fit side by side; while a roll is open, More says what to do first.
    f.handBtn:ClearAllPoints()
    local rowW = W - TABLE_LIST_W - TABLE_PAD * 2 - 14 - (primary:GetWidth() or TABLE_BTN_W) - 8 - (f.moreBtn:GetWidth() or 90)
    local last, sideW = f.moreBtn, 0   -- the row's last button, and what stands after More
    -- "Roll again" (issue #737) before it: after a roll it is the likelier of the two.
    local againFits = step == 3 and ended and isML and not self:OpenRoll() and f.againBtn:GetWidth() + 8 <= rowW
    f.againBtn:SetShown(againFits and true or false)
    if againFits then
        f.againBtn:ClearAllPoints()
        f.againBtn:SetPoint("LEFT", last, "RIGHT", 8, 0)
        last, sideW = f.againBtn, f.againBtn:GetWidth() + 8
    end
    f.handBtn:SetPoint("LEFT", last, "RIGHT", 8, 0)
    local handW = f.handBtn:GetWidth() + 8
    local handFits = step ~= 2 and sideW + handW <= rowW
    if handFits then last, sideW = f.handBtn, sideW + handW end   -- the status line goes after it
    if item and isML and not self:OpenRoll() then f.handBtn:Enable() else f.handBtn:Disable() end
    f.handBtn:SetShown(handFits)
    -- The roll time to pick from, and the time asked for by the rule when it is none of them.
    local canTime = item ~= nil and isML and step == 1
    f.times:SetShown(canTime)
    f.moreTime:SetShown(rolling and true or false)
    local secs, own, set = {}, self:DefaultRollTime(LR:Active()), self:TimeFor(LR:Active())
    local listed = false
    for _, t in ipairs(ROLL_TIMES) do secs[#secs + 1] = t; listed = listed or t == own end
    if not listed then secs[#secs + 1] = own end
    table.sort(secs)
    for i, b in ipairs(f.timeBtns) do
        b.secs = secs[i]
        b:SetShown(secs[i] ~= nil)
        b.label:SetText(tostring(secs[i] or ""))
        UI:SetSelected(b, secs[i] == set)
    end
    if item and awardTo and isML and (mode == "lists" or ended) then f.awardBtn:Enable() else f.awardBtn:Disable() end
    if rolling then f.endBtn:Enable() else f.endBtn:Disable() end
    if item and step == 1 and isML then f.openBtn:Enable() else f.openBtn:Disable() end
    if item and isML then f.deBtn:Enable() else f.deBtn:Disable() end
    if ours then f.cancelBtn:Enable() else f.cancelBtn:Disable() end
    if self:LastAward() then f.undoBtn:Enable() else f.undoBtn:Disable() end
    -- Not the master looter: say why nothing can be clicked (the disabled-button rule).
    if item and not isML and (f.status:GetText() or "") == "" then f:Say(L["Only the master looter gives loot."]) end
    -- What just happened: beside the buttons where there is room for a sentence, else in the decision's place.
    local rightW = W - TABLE_LIST_W - TABLE_PAD * 2 - 14
    local space = rightW - (primary:GetWidth() or TABLE_BTN_W) - (f.moreBtn:GetWidth() or 90) - 24 - sideW
    local beside = space >= 220
    local told = (f.status:GetText() or "") ~= ""
    local undoW = f.undoNow:IsShown() and f.undoNow:GetWidth() + 8 or 0
    f.status:ClearAllPoints()
    f.undoNow:ClearAllPoints()
    if beside then
        f.status:SetPoint("LEFT", last, "RIGHT", 12, 0)
        f.status:SetWidth(space - undoW)
        f.undoNow:SetPoint("BOTTOMRIGHT", 0, 3)
    else
        f.status:SetPoint("BOTTOMLEFT", 0, TABLE_FOOT + 36)
        f.status:SetWidth(rightW - undoW)
        f.undoNow:SetPoint("BOTTOMRIGHT", 0, TABLE_FOOT + 30)
    end
    f.decision:SetShown(beside or not told)
    -- Over the roll time's line or +10 seconds; right over the buttons when neither is there.
    local foot = TABLE_FOOT + ((canTime or rolling) and 30 or 6)
    f.decision:ClearAllPoints()
    f.decision:SetPoint("BOTTOMLEFT", 0, foot)
    f.decision:SetPoint("BOTTOMRIGHT", 0, foot)
    local names = { L["Pick item"], L["Rolling"], L["Give"] }
    local started = ours or (mode == "lists" and awardTo)
    for i, st in ipairs(f.steps) do
        -- Given straight from the lists: nothing was rolled, so Rolling has no tick.
        local done = gone or (i < step and (i == 1 and (started or ended) or i == 2 and ended))
        local now = i == step and item ~= nil and not gone
        st:SetText((done and "\226\156\147 " or "") .. string.format("%d %s", i, names[i]))
        local ink = (now and C.gold2) or (done and C.textSoft) or C.labelDim
        st:SetTextColor(ink.r, ink.g, ink.b)
    end
    self:UpdateRollTimer()
end

----------------------------------------------------------------------
-- What a row of the roll frame says of a candidate, in words (issue #337). Text only: every figure
-- is the loot rule's.
----------------------------------------------------------------------
-- The roll, and beside it what a bonus account added and what the two come to.
function LootMaster:RollText(r, rule)
    if r.waiting then return L["no roll seen"] end
    if not r.roll then return "-" end
    local bonus = GuildOS.LootRule:BonusOf(r, rule)
    if bonus > 0 then return r.roll .. " " .. inked(GuildOS.Colors.gold2, "+" .. bonus) .. " = " .. (r.roll + bonus) end
    return tostring(r.roll)
end

-- The accounts the rule keeps, as the candidate stands on each: a counter as "+1", a bonus account by
-- its name, a queue as the place in it; and the rule's summed score, when it orders by one.
function LootMaster:AccountsText(r, rule)
    local LR = GuildOS.LootRule
    local text = ""
    for _, a in ipairs(LR:OwnAccounts(rule)) do
        local has = r.accts and r.accts[a.key]
        if a.type == "queue" then
            text = text .. (has and string.format("|cffFF9900#%d|r ", has) or "|cff888888#-|r ")
        elseif a.type == "bonus" then
            text = text .. string.format("|cffFF9900%s %d|r ", a.name or a.key, has or 0)
        else
            text = text .. string.format("|cffFF9900+%d|r ", has or 0)
        end
    end
    local score = LR:ScoreOf(r, rule)
    if score then text = text .. string.format(L["|cff4CB8FFscore %s|r "], string.format("%.1f", score)) end
    return text
end

-- The lines of a row's tooltip: the note the answer came with, then each part of its score.
function LootMaster:RowTip(r, rule)
    local LR = GuildOS.LootRule
    local lines = {}
    if r.note then lines[#lines + 1] = r.note end
    local score, parts = LR:ScoreOf(r, rule)
    if score then
        lines[#lines + 1] = string.format(L["Score: %s"], string.format("%.1f", score))
        for _, part in ipairs(parts) do
            lines[#lines + 1] = string.format("%s: %s x %s = %s", LR:PartLabel(part, rule),
                string.format("%.4g", part.value), string.format("%.4g", part.w), string.format("%.1f", part.points))
        end
    end
    -- The accounts and the attendance, which had columns of their own before the table took one step at a
    -- time (issue #635).
    for _, a in ipairs(LR:OwnAccounts(rule)) do
        local has = r.accts and r.accts[a.key]
        if a.type == "queue" then
            lines[#lines + 1] = string.format("%s #%s", a.name or a.key, has and tostring(has) or "-")
        else
            lines[#lines + 1] = string.format("%s: %d", a.name or (a.type == "bonus" and a.key) or "+1", has or 0)
        end
    end
    if r.att25 then lines[#lines + 1] = string.format(L["Attendance: %d%%"], r.att25) end
    return lines
end

----------------------------------------------------------------------
-- The loot table in words (issue #346). Text only: the order and every figure are the loot rule's.
----------------------------------------------------------------------
local function answerLabel(key, rule)
    local r = GuildOS.LootRule:Response(key, rule)
    return r and GuildOS.LootRule:ResponseLabel(r) or tostring(key or "")
end

-- The clause that says what put `a` ahead of `b` by `entry` of the rule's order.
local function decidingClause(entry, a, b, rule)
    local LR = GuildOS.LootRule
    if not entry then return string.format(L["everything ties with %s, and the name settles it"], b.name) end
    local k = entry.k
    if k == "response" then
        return string.format(L["answered %s, before %s's %s"], answerLabel(a.rollType, rule), b.name, answerLabel(b.rollType, rule))
    elseif k == "softres" then
        return string.format(L["reserved the item, and %s did not"], b.name)
    elseif k == "hardres" then
        return string.format(L["hard reserved the item, and %s did not"], b.name)
    elseif k == "prio" or k == "wishlist" then
        local va = k == "prio" and a.prioOrder or (a.wishlist and a.wishlist.order)
        local vb = k == "prio" and b.prioOrder or (b.wishlist and b.wishlist.order)
        local what = k == "prio" and L["officer priority"] or L["wishlist place"]
        if vb then return string.format(L["%s #%d, before %s's #%d"], what, va or 0, b.name, vb) end
        return string.format(L["%s #%d, and %s has none"], what, va or 0, b.name)
    elseif k == "received" then
        return string.format(L["received %d items, fewer than %s's %d"], a.recvCount or 0, b.name, b.recvCount or 0)
    elseif k == "attendance" then
        return string.format(L["attendance %d%%, over %s's %d%%"], a.att25 or 0, b.name, b.att25 or 0)
    elseif k == "points" then
        return string.format(L["%d points, over %s's %d"], a.dkp or 0, b.name, b.dkp or 0)
    elseif k == "bid" then
        return string.format(L["bid %d, over %s's %d"], a.bid or 0, b.name, b.bid or 0)
    elseif k == "roll" then
        local ra = (a.roll or 0) + LR:BonusOf(a, rule)
        local rb = (b.roll or 0) + LR:BonusOf(b, rule)
        return string.format(L["their roll %d beats %s's %d"], ra, b.name, rb)
    elseif k == "account" then
        local acct = LR:Counter(entry.acct, rule) or LR:Queue(entry.acct, rule)
        local name = (acct and acct.name) or tostring(entry.acct):upper()
        return string.format(L["%s %d, before %s's %d"], name, LR:Held(a, entry.acct, rule), b.name, LR:Held(b, entry.acct, rule))
    end
    local va, vb = LR:Compared(a, rule)[k], LR:Compared(b, rule)[k]
    return string.format(L["%s %s, over %s's %s"], LR:Label(k), tostring(va or 0), b.name, tostring(vb or 0))
end

-- What put the winner ahead when neither the answer, the roll nor the bid did, which the list already shows (issue
-- #778): the reason alone, or nil. With equal items, the last who got one against the first who got none. What the
-- raid's chat may not hear is not in it: a hidden priority or reserve, and anything beside a sealed bid.
function LootMaster:WhyWon(sorted, rule)
    local LR = GuildOS.LootRule
    local asked = {}
    for _, c in ipairs(sorted or {}) do
        if c.rollType ~= "PASS" then asked[#asked + 1] = c end
    end
    local copies = self:CopiesLeft()
    local a, b = asked[copies], asked[copies + 1]
    if not (a and b) or (a.waiting and true or false) ~= (b.waiting and true or false) then return nil end
    if LR:HasBids(rule) and LR:BidRules(rule) then return nil end
    local entry = LR:DecidingEntry(a, b, rule)
    local k = entry and entry.k
    if k == "response" or k == "roll" or k == "bid" then return nil end
    if (k == "prio" and self:PriosHidden()) or ((k == "softres" or k == "hardres") and self:SheetHidden()) then return nil end
    local clause = decidingClause(entry, a, b, rule)
    return copies > 1 and (a.name .. ": " .. clause) or clause
end

-- Who comes first among `sorted` (the candidates in the rule's order) and why, in one sentence: what
-- the first two share that a raider reads as a reason (both reserved the item), then what parted
-- them. `ended`: the answers are closed, and the first one wins; before that they lead.
-- `copies`: how many equal items the roll gives (issue #772): that many win, against the first who gets none.
function LootMaster:DecisionText(sorted, rule, ended, copies)
    rule = rule or self:Rule()
    local asked = {}
    for _, c in ipairs(sorted or {}) do
        if c.rollType ~= "PASS" then asked[#asked + 1] = c end
    end
    local first, second = asked[1], asked[2]
    if not first then return ended and L["Nobody asked for it."] or L["Nobody has asked for it yet."] end
    copies = copies or 1
    if copies > 1 and second then
        local names = {}
        for i = 1, math.min(copies, #asked) do names[i] = asked[i].name end
        local text = string.format(ended and L["%s win one each"] or L["%s lead"], table.concat(names, ", "))
        local last, out = asked[copies], asked[copies + 1]
        if out then
            text = string.format("%s. %s: %s.", text, last.name,
                decidingClause(GuildOS.LootRule:DecidingEntry(last, out, rule), last, out, rule))
        else
            text = text .. "."
        end
        return ended and (text .. " " .. L["Click Give to hand it over."]) or text
    end
    local lead = string.format(ended and L["%s wins"] or L["%s leads"], first.name)
    if not second then
        local only = string.format(L["%s: the only one who asked."], lead)
        if ended and copies > 1 then only = only .. " " .. L["What is left goes back to the list."] end
        return ended and (only .. " " .. L["Click Give to hand it over."]) or only
    end
    local entry = GuildOS.LootRule:DecidingEntry(first, second, rule)
    local clauses = {}
    for _, e in ipairs(rule.order or {}) do
        if e == entry then break end
        if (e.k == "softres" or e.k == "hardres") and first.softRes then
            clauses[#clauses + 1] = string.format(L["both reserved the item (%s too)"], second.name)
        end
    end
    clauses[#clauses + 1] = decidingClause(entry, first, second, rule)
    local text = lead .. ": " .. table.concat(clauses, L[", and "]) .. "."
    if GuildOS.LootRule:Council(rule) then text = text .. " " .. L["The council's vote decides."] end
    -- The rule names the winner; the game hands the item over only from the Award click (#554).
    if ended then text = text .. " " .. L["Click Give to hand it over."] end
    return text
end

-- Why a candidate is where the rule puts them, in a few words: a filter that read their answer as
-- another, then each figure the rule's order compares beside the answer and the roll, which have
-- columns of their own.
function LootMaster:WhyHere(c, rule)
    return table.concat(self:WhyParts(c, rule), WHY_SEP)
end

-- The same reasons one by one, and the place of the attendance among them (nil with none).
function LootMaster:WhyParts(c, rule)
    rule = rule or self:Rule()
    local LR = GuildOS.LootRule
    local parts, attendance = {}, nil
    if c.asked and c.asked ~= c.rollType then
        local _, f = LR:AnswerFor(c, c.asked, rule)
        parts[#parts + 1] = f and self:FilterReason(f, c, rule)
            or string.format(L["%s read as %s"], answerLabel(c.asked, rule), answerLabel(c.rollType, rule))
    end
    for _, entry in ipairs(rule.order or {}) do
        local k = entry.k
        if k == "softres" or k == "hardres" then
            if c.softRes then parts[#parts + 1] = (c.softRes.hard and L["hard reserved"]) or L["reserved"] end
        elseif k == "prio" and c.prioOrder then
            parts[#parts + 1] = string.format(L["priority #%d"], c.prioOrder)
        elseif k == "wishlist" and c.wishlist then
            parts[#parts + 1] = string.format(L["wishlist #%d"], c.wishlist.order or 0)
        elseif k == "received" and (c.recvCount or 0) > 0 then
            parts[#parts + 1] = string.format(L["won %d"], c.recvCount)
        elseif k == "attendance" then
            parts[#parts + 1] = string.format(L["att. %d%%"], c.att25 or 0)
            attendance = #parts
        elseif k == "points" then
            parts[#parts + 1] = string.format(L["%d points"], c.dkp or 0)
        elseif k == "pr" then
            local P = GuildOS.Points
            parts[#parts + 1] = "PR " .. (P and P.PRText and P.PRText(c.pr) or string.format("%.2f", math.max(0, c.pr or 0)))
        elseif k == "ratio" then
            -- The site's EPGP model orders by EP over GP (#661): that ratio is the PR the loot master reads.
            local name = (entry.num == "ep" and entry.den == "gp") and "PR"
                or string.format("%s/%s", tostring(entry.num or "?"):upper(), tostring(entry.den or "?"):upper())
            parts[#parts + 1] = string.format("%s %.2f", name, math.max(0, LR:RatioOf(c, { order = { entry }, accounts = rule.accounts }) or 0))
        elseif k == "account" then
            local acct = LR:Counter(entry.acct, rule) or LR:Queue(entry.acct, rule)
            local held = LR:Held(c, entry.acct, rule)
            if acct and acct.type == "queue" then
                parts[#parts + 1] = (c.accts and c.accts[entry.acct]) and string.format("%s #%d", acct.name or acct.key, held) or nil
            else
                parts[#parts + 1] = string.format("%s: %d", (acct and acct.name) or tostring(entry.acct):upper(), held)
            end
        elseif k == "score" then
            local score = LR:ScoreOf(c, rule)
            if score then parts[#parts + 1] = string.format(L["score %s"], string.format("%.1f", score)) end
        end
    end
    return parts, attendance
end

-- What was given out tonight from this client's award log (the core's, "" the guild's), newest first,
-- an award taken back left out: the night is the last NIGHT_SPAN seconds.
local NIGHT_SPAN = 12 * 3600
-- One line of "Delivered tonight" (issue #681): the item and who got it, a button an officer clicks to
-- change who got it. Its tooltip says so; a hover wash marks it.
function LootMaster:NightLine(f)
    local C = GuildOS.Colors
    local line = CreateFrame("Button", nil, f.left)
    line:SetSize(TABLE_LIST_W, NIGHT_ROW_H)
    line.text = tableText(line, 11, C.silver)
    line.text:SetPoint("LEFT", 4, 0)
    line.text:SetPoint("RIGHT", -4, 0)
    local wash = line:CreateTexture(nil, "BACKGROUND")
    wash:SetTexture("Interface\\Buttons\\WHITE8x8")
    wash:SetAllPoints()
    wash:SetVertexColor(C.well.r, C.well.g, C.well.b, 1)
    wash:Hide()
    line.wash = wash
    line:SetScript("OnEnter", function(self)
        if not (self.award and self:IsEnabled()) then return end
        wash:Show()
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Click to change who got it."], 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    line:SetScript("OnLeave", function(self)
        wash:SetShown(self.open and true or false)
        if GameTooltip then GameTooltip:Hide() end
    end)
    line:SetScript("OnClick", function(self)
        if self.award and f.act and f.act.move then f.act.move(self.award) end
    end)
    return line
end

-- Who is in the raid now (issue #681: whom an item given tonight can move to): { { name, class }, ... },
-- by name. The name as the game's master loot list gives it: without the realm.
function LootMaster:RaidPeople()
    local out = {}
    if not IsInRaid() then return out end
    for i = 1, GetNumGroupMembers() do
        local unit = "raid" .. i
        local nm = UnitExists(unit) and GuildOS.Compat.UnitWholeName(unit)
        if nm and not GuildOS.Compat.IsSecret(nm) then
            local _, class = UnitClass(unit)
            out[#out + 1] = { name = nm, class = class }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function LootMaster:NightAwards(core)
    local CM = GuildOS.CoreManager
    local log = (CM and CM.GetAwardHistory and CM:GetAwardHistory(core or self:ActiveCore()))
        or (GuildOS.db.lootMaster and GuildOS.db.lootMaster.awardHistory) or {}
    local since, out = GetServerTime() - NIGHT_SPAN, {}
    for _, a in ipairs(log) do
        if (a.timestamp or 0) >= since and not a.undone then out[#out + 1] = a end
    end
    return out
end

-- Tonight's awards of `link` since the boss's loot was shown, the first given first.
function LootMaster:AwardsOf(link)
    local out = {}
    for _, a in ipairs(self:NightAwards()) do
        if a.link == link and (a.timestamp or 0) >= (self.lootShownAt or 0) then table.insert(out, 1, a) end
    end
    return out
end

-- Where an item of the boss's loot stands, for the loot table's list (issue #346): "awarded" (and to
-- whom), "rolling" (with how many asked), "exception" (what the rule's exception does with it) or
-- "queued". `item` is { link, slot, quality } as the loot window lists it.
function LootMaster:ItemState(item)
    -- Still on the open corpse: not given, even when a second copy of it was (audit L12). An award is
    -- written only once its slot cleared (AwaitGive).
    local function onCorpse(it)
        return self.lootWindowOpen and it.slot and GetLootSlotLink and GetLootSlotLink(it.slot) == it.link
    end
    local function given()
        if onCorpse(item) then return nil end
        -- Two copies of one item: the first award is the first copy's, the second is still to give.
        local copy = 1
        for _, it in ipairs(self.lootItems or {}) do
            if it == item then break end
            if it.link == item.link and not onCorpse(it) then copy = copy + 1 end
        end
        return self:AwardsOf(item.link)[copy]
    end
    local loot = self.activeLoot
    local rolling = loot and loot.link == item.link and not loot.delivered
    -- A roll for equal items (issue #772): a copy it gave already is given, the others are its.
    local award = (not rolling or (loot.copies or 1) > 1) and given()
    if award then return "awarded", string.format(L["to %s"], award.player or "?"), award.player or "?" end
    if rolling then
        if loot.ended then return "ended", string.format(L["%d asked, closed"], self:CountRolls()) end
        return "rolling", string.format(L["%d asked, rolling"], self:CountRolls())
    end
    local LR = GuildOS.LootRule
    local facts = self:ItemFacts(item.link, item.slot)
    local x = facts and LR:ExceptionFor(LR:Active(), facts)
    if x then
        local to = (x.to == "bank" and L["bank"]) or (x.to == "de" and L["disenchant"]) or LR:ExceptionLabel(x)
        return "exception", string.format(L["exception: %s"], to)
    end
    return "queued", L["queued"]
end

-- Where the player stands on an item in the rule in force (issue #346), for the raider's popup: their
-- reserve, their places on the lists, the rule's counters and, where the rule spends points, the
-- balance and what entering costs. { reserved, hard, prio, wishlist, counters = { { name, value } },
-- points, entry, refund }.
function LootMaster:Standing(itemId, rule)
    rule = rule or self:Rule()
    local me = GuildOS.Compat.PlayerName() or ""
    local key = GuildOS:GetPlayerKey(me, GetRealmName())
    local out = { counters = {} }
    if itemId and GuildOS.SoftRes then
        for _, e in ipairs(GuildOS.SoftRes:GetReserves(itemId)) do
            if strlower(e.name or "") == strlower(me) then out.reserved, out.hard = true, e.hard or false end
        end
    end
    local prios, fromSite = self:PrioListFor(itemId)
    for i, e in ipairs(prios or {}) do
        if strlower(e.name or "") == strlower(me) then out.prio = fromSite and e.order or i end
    end
    local interest = itemId and GuildOS.Wishlist and GuildOS.Wishlist:GetItemInterest(itemId)
    for _, e in ipairs(interest or {}) do
        if strlower(e.name or "") == strlower(me) and e.type ~= "received" then out.wishlist = e.order end
    end
    local P = GuildOS.Points
    if P and P.GetDB and GuildOS.db and GuildOS.db.points then
        for _, a in ipairs(GuildOS.LootRule:Counters(rule)) do
            out.counters[#out.counters + 1] = { name = a.name or a.key, reset = a.reset,
                value = P:RuleCounter(a, GuildOS.LootRule:CounterKey(a, key, itemId)) }
        end
        if GuildOS.LootRule:UsesPoints(rule) then
            out.points = P:Get(key)
            -- EPGP (#672): the raider's EP, GP and priority, and what this item adds to their GP for each answer.
            if GuildOS.LootRule:SystemOf(rule) == "epgp" then
                out.epgp = { ep = P:EP(key), gp = P:GP(key), pr = P:PR(key),
                    prices = itemId and self:GPPrices("item:" .. itemId, rule) or {} }
            end
            local entry = GuildOS.LootRule:EntryEffect(rule)
            local cfg = P:Pool().config or {}
            out.entry = entry and entry.value or tonumber(cfg.entryCost) or 0
            local refund = entry and (entry.refund or 0) * 100 or tonumber(cfg.refundPct) or 0
            out.refund = math.floor(out.entry * refund / 100 + 0.5)
        end
    end
    return out
end

-- What an item adds to the winner's GP under `rule`, for each of its answers (#672): { { label, gp }, ... }, in the
-- rule's order. Empty when the price is the winner's bid or a share of what they hold (it is not known before).
function LootMaster:GPPrices(itemLink, rule)
    local LR, P = GuildOS.LootRule, GuildOS.Points
    local effect = LR:ChargeEffect(rule)
    local how = effect and effect.price or "table"
    if how ~= "table" and how ~= "fixed" then return {} end
    local price = how == "fixed" and (effect.value or 0) or P:PriceOf(itemLink, "epgp")
    local out = {}
    for _, r in ipairs(LR:Responses(rule)) do
        out[#out + 1] = { label = LR:ResponseLabel(r), gp = math.max(0, math.floor(price * (r.cost or 1) + 0.5)) }
    end
    return out
end

-- The EPGP lines of the popup (#672): "EP 300 · GP 140 · PR 2.14" and "This item: MS +75 GP · OS free".
function LootMaster:EPGPLines(e)
    local P = GuildOS.Points
    local first = string.format(L["EP %d · GP %d · PR %s"], e.ep or 0, e.gp or 0, P.PRText(e.pr))
    local parts = {}
    for _, x in ipairs(e.prices or {}) do
        parts[#parts + 1] = x.gp > 0 and string.format(L["%s +%d GP"], x.label, x.gp) or string.format(L["%s free"], x.label)
    end
    if #parts == 0 then return first end
    return first .. "\n" .. string.format(L["This item: %s"], table.concat(parts, " · "))
end

-- What an item is, in one line for the popup: its slot, its type and its item level, as far as the
-- game has read it. Empty for an item it has not.
function LootMaster:ItemLine(itemLink)
    if not itemLink then return "" end
    local _, _, _, ilvl, _, _, subType, _, equipLoc = GuildOS.Compat.GetItemInfo(itemLink)
    local parts = {}
    local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
    if type(slot) == "string" and slot ~= "" then parts[#parts + 1] = slot end
    if type(subType) == "string" and subType ~= "" then parts[#parts + 1] = subType end
    if tonumber(ilvl) and ilvl > 0 then parts[#parts + 1] = string.format(L["item level %d"], ilvl) end
    return table.concat(parts, " \194\183 ")
end

-- What the player wears where an item goes, when the game says (issue #346): the link and the item
-- level it would gain (negative: lose). nil for an item that is not worn, or a slot this client cannot read.
local EQUIP_SLOTS = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5,
    INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9,
    INVTYPE_HAND = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 13, INVTYPE_CLOAK = 15,
    INVTYPE_WEAPON = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_SHIELD = 17,
    INVTYPE_WEAPONOFFHAND = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18,
    INVTYPE_THROWN = 18, INVTYPE_RELIC = 18,
}
-- `seat`: the slot to compare with, for what goes in two places (a ring, a trinket, a one-hander).
function LootMaster:EquippedFor(itemLink, seat)
    if not (itemLink and GetInventoryItemLink) then return nil end
    local _, _, _, ilvl, _, _, _, _, equipLoc = GuildOS.Compat.GetItemInfo(itemLink)
    local slot = seat or (equipLoc and EQUIP_SLOTS[equipLoc])
    if not slot then return nil end
    local worn = GetInventoryItemLink("player", slot)
    if not worn then return nil end
    local _, _, _, wornIlvl = GuildOS.Compat.GetItemInfo(worn)
    local diff = (tonumber(ilvl) and tonumber(wornIlvl)) and (ilvl - wornIlvl) or nil
    return worn, diff
end

----------------------------------------------------------------------
-- Update timer display
----------------------------------------------------------------------
function LootMaster:UpdateRollTimer()
    local f = self.rollFrame
    if not f then return end
    local C = GuildOS.Colors
    local loot, item = self.activeLoot, f.selected
    local open = loot and loot.endTime and not loot.ended and not loot.delivered
    local left = open and math.max(0, loot.endTime - GetServerTime()) or nil
    -- On the item's line in the list too: the clock beside the item is the one picked, which may be another.
    for _, row in ipairs(f.itemRows) do
        if left and row:IsShown() and row.stateKey == "rolling" then
            local _, text = self:ItemState(row.item)
            row.state:SetText(string.format("%s \194\183 %s", text, string.format(L["%ds"], left)))
        end
    end
    local ours = loot and item and loot.link == item.link and not loot.delivered
    local what, whatInk = item and self:ItemLine(item.link) or "", C.textSoft
    local clock, note = "", ""
    if ours and loot.ended then
        note = string.format(L["%d asked, closed"], self:CountRolls())
        -- With a council's vote on the item (issue #336), where the vote stands.
        local Council = GuildOS.LootCouncil
        local view = Council and loot.council and Council:View()
        if view then what, whatInk, note = Council:StatusText(view), C.gold2, "" end
    elseif ours and left then
        clock = string.format("%d:%02d", math.floor(left / 60), left % 60)
        note = string.format(L["%d of %d answered"], self:CountRolls(), math.max(1, GetNumGroupMembers() or 0))
    end
    f.itemWhat:SetText(what)
    f.itemWhat:SetTextColor(whatInk.r, whatInk.g, whatInk.b)
    f.clock:SetText(clock)
    f.clockNote:SetText(note)
    -- The item's lines end where the clock and the count begin.
    local wide = (f:GetWidth() or TABLE_W) - TABLE_LIST_W - TABLE_PAD * 2 - 14 - 50
    f.itemText:SetWidth(math.max(80, wide - (clock ~= "" and 92 or 0)))
    f.itemWhat:SetWidth(math.max(80, wide - (note ~= "" and math.ceil(f.clockNote:GetStringWidth() or 0) + 12 or 0)))
    f.bar:SetShown(clock ~= "")
    if clock == "" then return end
    local ink = left <= 5 and C.danger or C.gold2
    f.clock:SetTextColor(ink.r, ink.g, ink.b)
    f.bar:SetMinMaxValues(0, math.max(1, self:RollTime()))
    f.bar:SetValue(left)
    f.bar:SetStatusBarColor(ink.r, ink.g, ink.b, 1)
    if left >= GuildOS.LootRule.TIME_MAX or not self.rollTimer then f.moreTime:Disable() else f.moreTime:Enable() end
end

function LootMaster:CountRolls()
    local n = 0
    for _ in pairs(self.rolls) do n = n + 1 end
    return n
end

----------------------------------------------------------------------
-- Disenchanter: designated player who receives unwanted items to DE
----------------------------------------------------------------------
function LootMaster:GetDisenchanter()
    return self:GetCfg().disenchanter or self.disenchanter or ""
end

-- The bank's or the disenchanter's character just chosen is Self-Found: items reach them only from the corpse.
function LootMaster:WarnSelfFound(name)
    local barred = name ~= "" and GuildOS.SelfFound and GuildOS.SelfFound:Is(name) and self:TradeBar(name)
    if barred then GuildOS:Print("|cffFF9900[LootMaster]|r " .. barred) end
end

function LootMaster:SetDisenchanter(name)
    self.disenchanter = name or ""
    self:SaveCfgKey("disenchanter", self.disenchanter)
    self:WarnSelfFound(self.disenchanter)
end

-- Rarity threshold (item quality id) the ML window reacts to.
LootMaster.THRESHOLD_NAMES = {
    [2] = L["Uncommon (green)"],
    [3] = L["Rare (blue)"],
    [4] = L["Epic (purple)"],
    [5] = L["Legendary (orange)"],
}

function LootMaster:GetLootThreshold()
    return self:GetCfg().lootThreshold or self.LOOT_THRESHOLD or 3
end

function LootMaster:SetLootThreshold(q)
    q = tonumber(q) or 3
    if q < 2 then q = 2 elseif q > 5 then q = 5 end
    self.LOOT_THRESHOLD = q
    self:SaveCfgKey("lootThreshold", q)
end

-- The bank character (issue #335): who receives an item an exception sends "to the bank". Kept with
-- the loot settings, beside the disenchanter.
function LootMaster:GetBank()
    return self:GetCfg().bank or ""
end

function LootMaster:SetBank(name)
    self:SaveCfgKey("bank", strtrim(tostring(name or "")))
    self:WarnSelfFound(self:GetBank())
end

-- What the client knows of an item when it is announced, for the rule's exceptions: its id, quality,
-- class and how it binds, the loot threshold of the loot settings, the raid it is in and, while the
-- item is in the open loot window of a boss killed a short while ago, that boss.
function LootMaster:ItemFacts(itemLink, lootSlot)
    local id = tonumber(tostring(itemLink):match("item:(%d+)"))
    local _, _, quality, _, _, _, _, _, _, _, _, classID, subclassID, bindType = GuildOS.Compat.GetItemInfo(itemLink)
    local facts = {
        id = id, quality = quality, classID = classID, subclassID = subclassID, bindType = bindType,
        threshold = self:GetLootThreshold(),
    }
    local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    if instanceType == "raid" then facts.raid = instanceID end
    -- The kill whose loot window this is (RaidTracker:RecentKill, the same window its drops are read in).
    local RT = GuildOS.RaidTracker
    local kill = self.lootWindowOpen and lootSlot and RT and RT.RecentKill and RT:RecentKill()
    if kill then facts.boss = kill.id end
    return facts
end

-- An exception's fixed destination (issue #335): the item goes to the bank character or to the
-- disenchanter with no roll, the raid is told which exception said so, and nobody is charged.
-- `reason` "norolls": nobody asked for it. With no character set for the destination the loot master
-- is told, and nothing is given.
function LootMaster:SendToDestination(exception, itemLink, lootSlot, itemId, reason)
    local toBank = exception.to == "bank"
    local name = toBank and self:GetBank() or self:GetDisenchanter()
    if not name or name == "" then
        GuildOS:Print("|cffFF4444" .. (toBank and L["No bank character set."] or L["No disenchanter set."]) .. "|r "
            .. L["Configure it in the Loot Master options."])
        if not reason then self.activeLoot = nil end
        return false
    end
    self:StopRollTimer()
    if not self.activeLoot and not self:SetActiveLoot(itemLink or "", lootSlot, itemId or 0) then return false end
    local label = GuildOS.LootRule:ExceptionLabel(exception)
    local msg
    if toBank then
        msg = string.format(L["[Loot] %s goes to the guild bank (%s) - exception: %s"], itemLink or L["item"], name, label)
    elseif reason == "norolls" then
        msg = string.format(L["[Loot] %s - nobody rolled. Sending to Disenchant: %s"], itemLink or L["item"], name)
    else
        msg = string.format(L["[Loot] %s goes to Disenchant (%s) - exception: %s"], itemLink or L["item"], name, label)
    end
    self:SafeSendChat(msg, "RAID")
    self.activeLoot.exception = exception   -- the award's record names it (issue #336)
    self:AwardLoot(name, true, true)   -- silent: the line above said it; free: nobody pays for it
    return true
end

-- Award the active item (or the provided item) to the disenchanter.
-- Called when ML clicks "Send to DE" from any loot UI.
-- `who`: another character than the core's disenchanter, for this item alone (issue #738).
function LootMaster:SendToDisenchanter(itemLink, lootSlot, itemId, reason, who)
    local deName = who or self:GetDisenchanter()
    if not deName or deName == "" then
        GuildOS:Print("|cffFF4444" .. L["No disenchanter set."] .. "|r " .. L["Configure it in the Loot Master options."])
        return
    end

    -- Ensure activeLoot is populated so AwardLoot can use it
    if not self.activeLoot and not self:SetActiveLoot(itemLink or "", lootSlot, itemId or 0) then return end

    local msg
    if reason == "norolls" then
        msg = string.format(L["[Loot] %s - nobody rolled. Sending to Disenchant: %s"],
            itemLink or L["item"], deName)
    else
        msg = string.format(L["[Loot] %s delivered to Disenchant (%s)"],
            itemLink or L["item"], deName)
    end
    self:SafeSendChat(msg, "RAID")

    -- silent: the line above said it; free: an item nobody keeps costs nobody anything. The button
    -- pressed after a roll with a price to enter used to charge every asker "Lost the roll", and the
    -- disenchanter the item's price.
    self:AwardLoot(deName, true, true)
end

----------------------------------------------------------------------
-- An item given by hand (issue #738, "Award to..."): the loot master picks who gets it and with which of the
-- rule's answers, or who disenchants it, with no roll or over one that ended. It goes the way of every award
-- (AwardLoot): the corpse's slot or a trade, the history, the points and counters of that answer, the undo.
----------------------------------------------------------------------
-- The rule and the loot system `item` would be given by: its roll's own while that waits, else the ones in force
-- and the item's exception to them, as AnnounceItem reads it. The last answer: whether its roll is the one at hand.
function LootMaster:HandRule(item)
    local loot = self.activeLoot
    if loot and loot.link == item.link and not loot.delivered then return self:Rule(), self:System(), true end
    local rule = GuildOS.LootRule:Active()
    local system = (GuildOS.GetLootSystem and GuildOS:GetLootSystem()) or "rolls"
    return GuildOS.LootRule:ForItem(rule, self:ItemFacts(item.link, item.slot)) or rule, system, false
end

-- What `name` would pay for `item` with the answer `key`: the points, and whether the loot master has to type them
-- (the rule charges a bid, and nobody bid). nil where the rule and the loot system charge nothing at all.
function LootMaster:HandPrice(item, name, key)
    local LR, P = GuildOS.LootRule, GuildOS.Points
    local rule, system, ours = self:HandRule(item)
    if not (P and P.GetDB and P:GetDB()) then return nil end
    local effect = LR:ChargeEffect(rule)
    if not (GuildOS:LootSystemUsesPoints(system) or effect or LR:EntryEffect(rule)) then return nil end
    if effect and (effect.price == "bid" or effect.price == "second") then return 0, true end
    local function read()
        return (LR:PriceFor({ name = name, rollType = key }, {}, P:PriceOf(item.link, system), rule,
            P:Get(GuildOS:GetPlayerKey(name))))
    end
    if ours then return self:InLootCore(read), false end
    return P:InCore(self:ActiveCore(), read), false
end

-- Gives `item` to `name` for the answer `key` of the rule, or to disenchant ("DE"). `price`: the points typed where
-- HandPrice asks for them. Returns true once it is given or on its way, or nil and why.
function LootMaster:AwardByHand(item, name, key, price)
    if not self:IsMasterLooter() then return nil, L["Only the master looter gives loot."] end
    if not (item and item.link and name and name ~= "") then return nil, L["Pick a raid member"] end
    if self:RefuseWhileGiving() then return nil, L["Wait: the last item is still on its way to its winner."] end
    local open = self:OpenRoll()
    if open then return nil, L["Roll in progress: "] .. open end
    local rule, system, ours = self:HandRule(item)
    local toDE = key == "DE" and not GuildOS.LootRule:Response("DE", rule)
    if not toDE and not GuildOS.LootRule:Response(key, rule) then return nil, L["Pick how they get it."] end
    local _, typed = self:HandPrice(item, name, key)
    price = typed and not toDE and tonumber(price) or nil
    if typed and not toDE and (not price or price < 0) then return nil, L["Type how many points."] end
    price = price and math.floor(price)

    local wasLoot, wasRolls = self.activeLoot, self.rolls
    if not ours then
        local itemId = tonumber(item.link:match("item:(%d+)"))
        if not self:SetActiveLoot(item.link, item.slot, itemId) then return nil end
        local loot = self.activeLoot
        loot.rule, loot.system, loot.ruleAt = rule, system, GuildOS.LootRule:Stamp()
        loot.sid = self:NewSessionId()   -- names the award, so the officers charge it once (WONPAY)
        loot.ended = true                -- nobody is asked
        self:WarnNotOfficer(rule, system)
    else
        self.rolls = {}
        for k, r in pairs(wasRolls) do self.rolls[k] = r end
    end
    if toDE then
        self:SendToDisenchanter(item.link, self.activeLoot.slot, self.activeLoot.itemId, nil, name)
    else
        self:RegisterRoll(name, key, nil, { hand = true, quiet = true, price = price })
        self:AwardLoot(name)
    end
    -- Refused by the game's own list or the corpse (said in the chat): everything as it was before the click.
    if self.activeLoot and not self.pendingGive then
        self.activeLoot, self.rolls = wasLoot, wasRolls
        return nil, L["Nothing was given: the chat line says why."]
    end
    return true
end

----------------------------------------------------------------------
-- Roll from Bag — start a full GuildOS roll for an item already in
-- the ML's bags (e.g. items picked up to distribute later).
-- Awards always go through the trade path (QueueForTrade) because
-- there is no ML loot window for bag items.
----------------------------------------------------------------------
function LootMaster:RollFromBag(bag, slot)
    if not IsInRaid() and not self.testMode then
        GuildOS:Print("|cffFF4444[LootMaster]|r " .. L["Only available in a raid."])
        return
    end
    if not self:IsMasterLooter() then
        GuildOS:Print("|cffFF4444[LootMaster]|r " .. L["Only the Master Looter can use this function."])
        return
    end

    -- Block if a roll session is already in progress
    if self.activeLoot and not self.activeLoot.delivered then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Roll in progress: "] .. (self.activeLoot.link or "?"))
        return
    end

    local barred = GuildOS.SelfFound and GuildOS.SelfFound:Me() and self:TradeBar("")
    if barred then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. barred)
        return
    end

    -- Get item link from bag slot
    local itemLink = GuildOS.Compat.GetContainerItemLink(bag, slot)

    if not itemLink then return end

    -- Respect the configured rarity threshold; skip if info not cached yet
    local _, _, quality = GuildOS.Compat.GetItemInfo(itemLink)
    if quality and quality < (self.LOOT_THRESHOLD or 3) then
        GuildOS:Print("|cffFF9900[LootMaster]|r " .. L["Item below the configured rarity threshold."])
        return
    end

    -- Force trade-delivery path (no loot window is open for bag items)
    self.lootWindowOpen = false

    GuildOS:Print("|cff00ff00[LootMaster]|r " .. L["Starting bag roll: "] .. itemLink)
    self:AnnounceItem(itemLink, nil, true)
end
