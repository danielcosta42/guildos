----------------------------------------------------------------------
-- Guild OS - Probe (/guildos probe; ADR-0015)
-- Records which client this is and which of the APIs and events GuildOS
-- uses exist, into GuildOSDB.probe, and prints a one-screen summary. Built
-- for the WoW: Forever beta: a tester sends back one SavedVariables file
-- instead of typing /dump for an hour. Every read is guarded: a missing or
-- raising API is recorded and the probe carries on (Rule 4).
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local Probe = {}
GuildOS.Probe = Probe
local L = GuildOS.L

local PREFIX = "GuildOSProbe"  -- its own prefix, so no other GuildOS client parses the test message
local LIST_MAX = 10            -- missing names printed before the list is cut

-- The WoW globals GuildOS and its bundled libraries read (the 0.53.0
-- inventory). GuildFrame, CommunitiesFrame and WorldMapFrame load on demand
-- and read as missing until they have been opened once.
Probe.APIS = {
    -- Global functions
    "Ambiguate", "CanEditGuildInfo", "CanEditMOTD", "CanEditPublicNote", "CanGuildDemote", "CanGuildInvite",
    "CanGuildPromote", "CanGuildRemove", "CanInspect", "CanViewOfficerNote",
    "ChatFrame_AddMessageEventFilter", "ChatFrame_OpenChat", "ChatFrame_SendTell", "CloseDropDownMenus",
    "CombatLogGetCurrentEventInfo", "CreateColor", "CreateFrame", "FauxScrollFrame_GetOffset",
    "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_Update", "GetBuildInfo", "GetChannelName",
    "GetContainerItemInfo", "GetContainerItemLink", "GetContainerNumSlots",
    "GetCraftDisplaySkillLine", "GetCraftInfo", "GetCraftItemLink", "GetCraftSpellLink", "GetCursorPosition",
    "GetGuildInfo", "GetGuildInfoText", "GetGuildRosterInfo", "GetGuildRosterLastOnline", "GetGuildRosterMOTD",
    "GetInstanceInfo", "GetInventoryItemLink", "GetItemCount", "GetItemInfo", "GetItemQualityColor",
    "GetLocale", "GetLootMethod", "GetLootSlotInfo", "GetLootSlotLink", "GetMasterLootCandidate", "GetNumCrafts",
    "GetNumGroupMembers", "GetNumGuildMembers", "GetNumLootItems", "GetNumSkillLines", "GetNumTalentTabs",
    "GetNumTalents", "GetNumTradeSkills", "GetRaidRosterInfo", "GetRealmName", "GetServerTime",
    "GetSkillLineInfo", "GetSpellInfo", "GetSpellTexture", "GetTalentInfo", "GetTime", "GetTradeSkillInfo",
    "GetTradeSkillItemLink", "GetTradeSkillLine", "GetTradeSkillRecipeLink", "GetUnitName", "GiveMasterLoot",
    "GuildControlGetNumRanks", "GuildControlGetRankName", "GuildInvite", "GuildRoster", "GuildRosterSetPublicNote",
    "GuildSetMOTD", "HideUIPanel", "InCombatLockdown", "InspectUnit", "InviteByName", "InviteUnit",
    "IsAltKeyDown", "IsInGroup", "IsInGuild", "IsInInstance", "IsInRaid", "IsMasterLooter",
    "IsQuestFlaggedCompleted", "IsShiftKeyDown", "JoinChannelByName", "LeaveChannelByName", "NotifyInspect",
    "PlaySound", "RaidNotice_AddMessage", "RandomRoll", "ReloadUI", "SendChatMessage", "SendWho",
    "SetGuildInfoText", "SetGuildTabardTextures", "SetRaidSubgroup", "SetWhoToUI",
    "ShowUIPanel", "TargetUnit", "ToggleDropDownMenu", "ToggleGuildFrame", "ToggleWorldMap",
    "UIDropDownMenu_AddButton", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_Initialize", "UIFrameFadeIn",
    "UnitBuff", "UnitClass", "UnitExists", "UnitFactionGroup", "UnitFullName", "UnitGUID", "UnitHealthMax", "UnitIsConnected",
    "UnitIsGroupAssistant", "UnitIsGroupLeader", "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName", "UnitPlayerControlled",
    "UnitPowerMax", "UnitRace", "UnitSex", "UnitStat", "UseContainerItem", "debugstack", "geterrorhandler",
    "hooksecurefunc", "securecallfunction", "tContains",
    -- hooksecurefunc targets not listed above
    "SetItemRef", "ContainerFrameItemButton_OnModifiedClick", "HandleModifiedItemClick", "WorldMapFrame.OnMapChanged",
    -- The player menus' addon entries (Compat.ModifyPlayerMenus): missing on a client of the old menus
    "Menu.ModifyMenu",
    -- C_ namespaces
    "C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.SendAddonMessage", "C_Container.GetContainerItemInfo",
    "C_Container.GetContainerItemLink", "C_Container.GetContainerNumSlots", "C_Container.UseContainerItem",
    "C_FriendList.GetNumWhoResults", "C_FriendList.GetWhoInfo", "C_FriendList.SendWho", "C_FriendList.SetWhoToUi",
    "C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator",
    "C_GuildInfo.CanViewOfficerNote", "C_GuildInfo.GuildRoster", "C_GuildInfo.SetNote", "C_Map.GetBestMapForUnit", "C_Map.GetMapInfo",
    "C_Map.GetPlayerMapPosition", "C_PartyInfo.GetLootMethod", "C_PartyInfo.InviteUnit", "C_PlayerInfo.ShouldDisplaySurname",
    "C_QuestLog.GetTitleForQuestID", "C_QuestLog.IsQuestFlaggedCompleted", "C_Timer.After", "C_Timer.NewTicker",
    "C_Timer.NewTimer",
    -- Read only by the bundled libraries
    "C_ChatInfo.SendChatMessage", "C_ChatInfo.SendAddonMessageLogged", "BNSendGameData",
    "Enum.SendAddonMessageResult", "UnitIsGhost", "RegisterAddonMessagePrefix",
    -- Frames, tables and constants
    "UIParent", "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "Minimap",
    "WorldMapFrame", "GuildFrame", "CommunitiesFrame", "DEFAULT_CHAT_FRAME", "RaidWarningFrame",
    "TradeFrameRecipientNameText", "UISpecialFrames", "SlashCmdList", "ChatTypeInfo",
    "GameFontNormalSmall", "STANDARD_TEXT_FONT", "RAID_CLASS_COLORS", "CLASS_ICON_TCOORDS",
    "LOCALIZED_CLASS_NAMES_MALE", "SOUNDKIT", "RANDOM_ROLL_RESULT", "RESISTANCE2_NAME", "RESISTANCE3_NAME",
    "RESISTANCE4_NAME", "RESISTANCE5_NAME", "RESISTANCE6_NAME",
    -- What the Forever port reads or will read (docs/forever/README.md): the Secret Values checks,
    -- the retail talents and professions that replace talent tabs and the trade-skill window, and
    -- the chat filter's retail home.
    "issecretvalue", "canaccessvalue", "C_Secrets.ShouldUnitIdentityBeSecret", "C_ClassTalents.GetActiveConfigID",
    "C_Traits.GetConfigInfo", "C_TradeSkillUI.GetAllProfessionTradeSkillLines", "C_TradeSkillUI.GetBaseProfessionInfo",
    -- WoW: Forever professions (issue #31).
    "GetProfessions", "GetProfessionInfo", "IsPlayerSpell", "C_TradeSkillUI.GetAllRecipeIDs",
    "C_InstanceEncounter.IsEncounterInProgress", "IsEncounterInProgress",
    "C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.IsDataSourceChanging", "C_Club.GetGuildClubId", "C_Club.GetMemberInfo",
    -- The guild's chat as the server keeps it (issue #126).
    "C_Club.GetStreams", "C_Club.GetMessageRanges", "C_Club.GetMessagesBefore", "C_Club.FocusStream",
    "C_Club.UnfocusStream", "C_Club.RequestMoreMessagesBefore", "C_Club.SendMessage", "GetClassInfo",
    "ChatFrameUtil.AddMessageEventFilter",
    -- The retail tooltip (issue #19): where the OnTooltipSet* scripts below are absent, the hook
    -- and the reading happen through these instead. A client with the processor and no TooltipUtil
    -- can hook and not read, so both are asked for.
    "TooltipDataProcessor.AddTooltipPostCall", "TooltipUtil.GetDisplayedItem",
    "TooltipUtil.GetDisplayedSpell", "TooltipUtil.GetDisplayedUnit",
    -- Retail (ADR-0026): the spec the client names, the item level as worn and the game's own
    -- average, a weapon told from a shield by id, and the realm keys are spelt with (issue #177).
    "C_SpecializationInfo.GetSpecialization", "C_SpecializationInfo.GetSpecializationInfo",
    "C_SpecializationInfo.GetInspectSpecialization", "GetSpecializationInfoForSpecID",
    "C_Item.GetDetailedItemLevelInfo", "GetAverageItemLevel", "C_Item.GetItemInfoInstant", "GetNormalizedRealmName",
    -- Retail (issue #184): an inspected guildmate's average item level, and the character sheet's ratings.
    "C_PaperDollInfo.GetInspectItemLevel", "GetCritChance", "GetRangedCritChance", "GetSpellCritChance", "GetHaste",
    "GetMasteryEffect", "GetCombatRatingBonus", "GetVersatilityBonus",
    -- The lockout week (guildos-web#199): the region whose reset counts it, and the client's own count of
    -- the seconds to that reset, which the self-test compares with the table.
    "GetCurrentRegion", "C_DateAndTime.GetSecondsUntilWeeklyReset",
    -- Retail (issue #187): the raid's consumables read from its auras, whether the client keeps them
    -- secret, my weapon's oil.
    "C_UnitAuras.GetBuffDataByIndex", "C_Secrets.ShouldAurasBeSecret", "GetWeaponEnchantInfo",
    -- Retail (issue #187): my keystone and rating, a dungeon named, the Great Vault and the week.
    "C_MythicPlus.RequestMapInfo", "C_MythicPlus.GetOwnedKeystoneChallengeMapID", "C_MythicPlus.GetOwnedKeystoneLevel",
    "C_ChallengeMode.GetOverallDungeonScore", "C_ChallengeMode.GetMapUIInfo", "C_ChallengeMode.GetDungeonScoreRarityColor",
    "C_WeeklyRewards.GetActivities", "Enum.WeeklyRewardChestThresholdType", "C_DateAndTime.GetWeeklyResetStartTime",
    -- Retail (issue #185): the wishlist's items from the Encounter Journal.
    "EJ_SelectInstance", "EJ_SelectEncounter", "EJ_GetNumLoot", "EJ_GetLootFilter", "EJ_SetLootFilter",
    "EJ_GetEncounterInfo", "EJ_GetInstanceInfo", "C_EncounterJournal.GetLootInfoByIndex",
    "C_EncounterJournal.GetSlotFilter", "C_EncounterJournal.ResetSlotFilter", "C_EncounterJournal.SetSlotFilter",
    -- Retail (issue #185): the loot council by trade, a personal item's trade window on its tooltip.
    "C_TooltipInfo.GetBagItem", "GetTradePlayerItemLink", "Enum.TooltipDataLineType", "ERR_TRADE_COMPLETE",
    "INT_SPELL_DURATION_HOURS", "INT_SPELL_DURATION_MIN",
    -- Self-Found characters of the Hardcore realms (issue #788).
    "C_GameRules.IsSelfFoundAllowed", "C_PlayerInfo.IsSelfFoundActive", "C_PlayerInfo.IsUnitSelfFound",
    -- Starting the raid (issue #400): the party turned into a raid, and two raid members trading groups.
    "C_PartyInfo.ConvertToRaid", "ConvertToRaid", "SwapRaidSubgroup",
    -- The officer action queue and its binding (#449): the guild invite, the binding's key, the crest's tabard.
    "C_GuildInfo.Invite", "GetBindingKey", "GetBindingText", "SetBindingClick", "SaveBindings", "GetCurrentBindingSet",
    "C_GuildInfo.GetGuildTabardInfo", "GetGuildLogoInfo", "GetGuildTabardFiles", "GetGuildTabardFileNames",
    "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures",
    -- The guild map (#449, specs/salao/mapa.md): map points in world yards and back, a map on its parent, the
    -- player's facing and the minimap's scale, the world map's zoom.
    "C_Map.GetWorldPosFromMapPos", "C_Map.GetMapPosFromWorldPos", "C_Map.GetMapRectOnMap", "CreateVector2D",
    "GetPlayerFacing", "IsIndoors", "Minimap.GetZoom", "WorldMapFrame.ScrollContainer", "WorldMapFrame.GetCanvasZoomPercent",
    -- Whether OpenMap is loaded (#449: its guild dots beside Guild OS's).
    "C_AddOns.IsAddOnLoaded", "IsAddOnLoaded",
    -- The guild's event log (who invited, removed, promoted or demoted while this officer was away).
    "QueryGuildEventLog", "GetNumGuildEvents", "GetGuildEventInfo",
    -- Forever and retail (issue #201): the transmog a slot shows, for guildos.me to draw.
    "C_Transmog.GetSlotVisualInfo", "Enum.TransmogType", "Enum.TransmogModification",
}

-- Templates the addon inherits, with the frame type each one needs.
Probe.TEMPLATES = {
    { "BackdropTemplate", "Frame" }, { "UIPanelScrollFrameTemplate", "ScrollFrame" },
    { "FauxScrollFrameTemplate", "ScrollFrame" }, { "InputBoxTemplate", "EditBox" },
    { "UICheckButtonTemplate", "CheckButton" }, { "UIPanelButtonTemplate", "Button" },
    { "UIDropDownMenuTemplate", "Frame" }, { "OptionsSliderTemplate", "Slider" },
    { "GameTooltipTemplate", "GameTooltip" },
    -- The bulk actions' Next button (issue #420).
    { "SecureActionButtonTemplate", "Button" },
}

-- Tooltip scripts the addon hooks.
Probe.SCRIPTS = { "OnTooltipSetItem", "OnTooltipSetSpell", "OnTooltipSetUnit", "OnTooltipCleared" }

-- Every event the addon's own files register. tools/probe.lua fails when the
-- source registers one that is not listed here.
Probe.EVENTS = {
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "ADDON_LOADED",
    "CALENDAR_CLOSE_EVENT", "CALENDAR_NEW_EVENT", "CALENDAR_UPDATE_ERROR", "CALENDAR_UPDATE_EVENT_LIST",   -- the game's calendar (#263)
    "CALENDAR_OPEN_EVENT",   -- an event's details and invites, for the companion export (CalendarSnapshot)
    "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_MAPS_UPDATE",
    "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_SHOW_ERROR",   -- the shopping list (#766)
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_ITEM_LIST_UPDATE",
    "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_FAILED", "COMMODITY_PURCHASE_SUCCEEDED",
    "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_KEY_ITEM_INFO_RECEIVED", "ITEM_SEARCH_RESULTS_UPDATED",
    "BAG_UPDATE_DELAYED", "MAIL_CLOSED", "MAIL_SHOW", "MERCHANT_UPDATE",
    "MERCHANT_CLOSED", "MERCHANT_SHOW",   -- the guild bank cleanup sells at a vendor (#380)
    "CHANNEL_PASSWORD_REQUEST",   -- the game's password box for a hidden channel of ours, closed (#564)
    "CHANNEL_UI_UPDATE", "CHARACTER_POINTS_CHANGED", "CHAT_MSG_ADDON", "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL_NOTICE",
    "CHAT_MSG_COMBAT_HONOR_GAIN",   -- the PvP board's honorable kills (#694)
    "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_SKILL", "CHAT_MSG_SYSTEM", "CHAT_MSG_WHISPER", "CLUB_MESSAGE_ADDED",
    "CLUB_MESSAGE_HISTORY_RECEIVED", "CLUB_STREAM_ADDED", "CLUB_STREAM_REMOVED", "CLUB_STREAMS_LOADED",
    "COMBAT_LOG_EVENT_UNFILTERED", "CRAFT_SHOW", "EJ_LOOT_DATA_RECIEVED", "ENCOUNTER_END", "ENCOUNTER_LOOT_RECEIVED", "ENCOUNTER_START", "GET_ITEM_INFO_RECEIVED",
    "GLOBAL_MOUSE_DOWN",   -- a click outside the minimap menu closes it (#449)
    "GROUP_ROSTER_UPDATE", "GUILD_EVENT_LOG_UPDATE", "GUILD_ROSTER_UPDATE", "INSPECT_READY", "LOOT_CLOSED", "LOOT_OPENED", "LOOT_SLOT_CLEARED",
    "MACRO_ACTION_BLOCKED", "MACRO_ACTION_FORBIDDEN", "PARTY_LOOT_METHOD_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_GUILD_UPDATE", "PLAYER_LEVEL_UP",
    "PLAYER_DEAD",   -- the PvP board's deaths (#694)
    "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_TALENT_UPDATE",
    "PLAYER_TARGET_CHANGED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "RAID_ROSTER_UPDATE", "READY_CHECK", "READY_CHECK_FINISHED",
    "SKILL_LINES_CHANGED",
    "TRADE_ACCEPT_UPDATE", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_SHOW", "TRADE_SKILL_SHOW",
    "TRANSMOG_DISPLAYED_OUTFIT_CHANGED", "TRANSMOGRIFY_SUCCESS", "UI_INFO_MESSAGE",
    "UI_ERROR_MESSAGE",   -- the game's "too fast": holds the officers' reminders (#422) and backs the WhisperQueue off (#393)
    "VIEWED_TRANSMOG_OUTFIT_SLOT_SAVE_SUCCESS",
    "WEEKLY_REWARDS_UPDATE", "WHO_LIST_UPDATE",
    "ZONE_CHANGED_NEW_AREA",
}

-- Look up "Name", "C_Namespace.Function" or "Frame.Method" in _G.
local function resolve(name)
    local value = _G
    for part in name:gmatch("[^%.]+") do
        if type(value) ~= "table" then return nil end
        value = value[part]
    end
    return value
end

local function present(name)
    local ok, value = pcall(resolve, name)
    return ok and value ~= nil
end

-- Call `fn` and keep every return. A missing function or an error is
-- recorded in the result, never raised.
local function capture(fn, ...)
    if type(fn) ~= "function" then return { missing = true } end
    local res = { pcall(fn, ...) }
    if not res[1] then return { error = tostring(res[2]) } end
    local out = {}
    for i = 2, table.maxn(res) do out[i - 1] = res[i] end
    return out
end

-- The first return of a capture, or what went wrong, as something printable.
local function first(res)
    if res.missing then return "missing" end
    if res.error then return "error: " .. res.error end
    return res[1]
end

-- A namespace function, or nil when the namespace itself is missing.
local function member(namespace, name)
    if type(namespace) ~= "table" then return nil end
    local ok, value = pcall(function() return namespace[name] end)
    return ok and value or nil
end

function Probe:Run()
    if InCombatLockdown and InCombatLockdown() then
        GuildOS:Print(L["The probe does not run in combat. Try again after the fight."])
        return nil
    end

    local clockOk, now = pcall(GetServerTime)
    local r = {
        at = (clockOk and now) or (time and time()) or 0,
        addonVersion = GuildOS.VERSION,
        build = capture(GetBuildInfo),
        projectId = WOW_PROJECT_ID,
        client = GuildOS.Client,
        gameMode = capture(member(C_GameRules, "GetActiveGameMode")),
        secrets = {
            issecretvalue = issecretvalue ~= nil,
            C_Secrets = C_Secrets ~= nil,
            C_RestrictedActions = C_RestrictedActions ~= nil,
            -- Present is not enforced: 2.5.6 already ships the API. This is the build's own answer.
            restricted = first(capture(member(C_Secrets, "HasSecretRestrictions"))),
        },
        chat = {
            lockdown = capture(member(C_ChatInfo, "InChatMessagingLockdown")),
            instance = capture(IsInInstance),
        },
    }

    if IsInGuild and IsInGuild() then
        r.roster = {
            -- The name only: the same row carries the member's public and officer notes.
            firstName = first(capture(GetGuildRosterInfo, 1)),
            realm = first(capture(GetNormalizedRealmName)),
            -- Member keys ask this one first (ADR-0018): both answers show which one a realm-less client gives.
            realmName = first(capture(GetRealmName)),
        }
        pcall(GuildOS.Compat.RegisterAddonPrefix, PREFIX)
        r.guildMessage = capture(member(C_ChatInfo, "SendAddonMessage"), PREFIX, "probe", "GUILD")
    else
        r.roster, r.guildMessage = "not in guild", "not in guild"
    end

    -- WoW: Forever professions (issue #31): which catalog build the client carries, and how many
    -- learned recipes it found that the catalog does not have (a sign to regenerate it).
    if GuildOS.Professions and GuildOS.ProfCatalog then
        local own = GuildOS.db and GuildOS.db.professions and GuildOS.db.professions[GuildOS.Professions.OwnKey()]
        local lines, extra = 0, 0
        for _, e in pairs((own and own.profs) or {}) do
            lines = lines + 1
            extra = extra + #(e.extra or {})
        end
        r.professions = { catalog = GuildOS.ProfCatalog.build, lines = lines, extra = extra }
    end

    -- The transmog as the game answers it, head, chest and main hand, raw (issue #201): whether a slot
    -- with no transmog comes back 0 or as its own item, and what a hidden head says.
    local E = Enum
    if member(C_Transmog, "GetSlotVisualInfo") and E and E.TransmogType and E.TransmogModification then
        r.transmog = {}
        for _, slot in ipairs({ 1, 5, 16 }) do
            -- `first`, so an error is kept as one and never reads as "answered nothing".
            r.transmog[slot] = first(capture(C_Transmog.GetSlotVisualInfo, { slotID = slot,
                type = E.TransmogType.Appearance, modification = E.TransmogModification.Main }))
        end
    end

    r.apis, r.missingApis = {}, {}
    local function record(name, ok)
        r.apis[name] = ok
        if not ok then r.missingApis[#r.missingApis + 1] = name end
    end
    for _, name in ipairs(self.APIS) do record(name, present(name)) end

    -- Templates: ask the client when it can say, instead of building frames.
    local templateInfo = member(C_XMLUtil, "GetTemplateInfo")
    for _, t in ipairs(self.TEMPLATES) do
        if templateInfo then
            local ok, info = pcall(templateInfo, t[1])
            record(t[1], ok and info ~= nil)
        else
            -- A named frame: some templates build their children's names from it.
            local ok, frame = pcall(CreateFrame, t[2], "GuildOSProbe" .. t[1], nil, t[1])
            if ok and type(frame) == "table" and frame.Hide then pcall(frame.Hide, frame) end
            record(t[1], ok and frame ~= nil)
        end
    end
    for _, script in ipairs(self.SCRIPTS) do
        local ok, has = pcall(function() return GameTooltip:HasScript(script) end)
        record("GameTooltip:" .. script, (ok and has) and true or false)
    end

    -- One throwaway frame; each event it takes is released at once.
    r.events, r.missingEvents = {}, {}
    local frameOk, frame = pcall(CreateFrame, "Frame")
    frameOk = frameOk and type(frame) == "table"
    -- Registering a restricted event is ADDON_ACTION_FORBIDDEN, which no pcall holds back: the combat log on a client
    -- that hides it (WoW: Forever's Secret Values) is recorded as restricted, never registered (#449).
    local restricted = {}
    if not (GuildOS.Compat.CanReadCombatLog and GuildOS.Compat.CanReadCombatLog()) then
        restricted.COMBAT_LOG_EVENT_UNFILTERED = true
    end
    for _, event in ipairs(self.EVENTS) do
        local ok = (not restricted[event]) and frameOk and pcall(frame.RegisterEvent, frame, event) or false
        if ok then pcall(frame.UnregisterEvent, frame, event) end
        r.events[event] = ok
        if not ok then r.missingEvents[#r.missingEvents + 1] = event end
    end

    -- The crest's tabard (#449): which API draws it here, or why none does.
    local tOk, used, apis = pcall(GuildOS.Compat.TabardReport)
    r.tabard = tOk and { used = used, apis = apis } or { used = "error: " .. tostring(used) }
    -- The guild's event log: whether this client can ask for it and read it (Compat.HasGuildEventLog).
    local gOk, has = pcall(GuildOS.Compat.HasGuildEventLog)
    if gOk then r.guildEventLog = has and true or false else r.guildEventLog = "error: " .. tostring(has) end

    -- The dungeons and encounters the game sent (Modules/DungeonLog.lua, WoW: Forever): the registry's unverified
    -- entries confirmed from a paste (Data/ForeverDungeons.lua).
    if GuildOS.DungeonLog and GuildOS.DungeonLog.SeenReport then
        local dOk, seen = pcall(GuildOS.DungeonLog.SeenReport, GuildOS.DungeonLog)
        if dOk then
            r.dungeons = seen
            r.dungeonReport = Probe.DungeonReportText(seen, r.addonVersion, first(r.build) and table.concat({
                tostring(first(r.build)), tostring(r.build[2]) }, ".") or "?")
        else
            r.dungeons = "error: " .. tostring(seen)
        end
    end

    if not GuildOSDB then GuildOSDB = {} end
    GuildOSDB.probe = r
    self:PrintSummary(r)
    if r.dungeonReport then self:ShowDungeonReport(r.dungeonReport) end
    return r
end

local REPORT_MAX = 1800   -- bytes of the dungeon report: one Discord message with room to spare

-- The dungeon report as one line to paste in Discord: the version and the build, then every instance and
-- encounter seen that the registry does not hold as confirmed ("new" or "unverified"), by id, with what the
-- game called it, and how many confirmed ones were seen. Pure.
function Probe.DungeonReportText(seen, version, build)
    local parts, known = {}, 0
    for _, i in ipairs(seen and seen.instances or {}) do
        if i.status == "known" then
            known = known + 1
        else
            parts[#parts + 1] = string.format("I%d %s [%s%s] %s", i.id, i.name or "?", tostring(i.kind or "?"),
                i.difficulty and (" d" .. i.difficulty) or "", i.status)
        end
    end
    for _, e in ipairs(seen and seen.encounters or {}) do
        if e.status == "known" then
            known = known + 1
        else
            parts[#parts + 1] = string.format("E%d %s [i%s%s k%d] %s", e.id, e.name or "?", tostring(e.instance or "?"),
                e.difficulty and (" d" .. e.difficulty) or "", e.kills or 0, e.status)
        end
    end
    local head = string.format("GuildOS %s dungeons, build %s, %d confirmed: ", tostring(version), tostring(build), known)
    local text = head .. (#parts > 0 and table.concat(parts, "; ") or "nothing new")
    if #text > REPORT_MAX then text = text:sub(1, REPORT_MAX - 4) .. " ..." end
    return text
end

GuildOS.Dialogs["GUILDOS_PROBE_DUNGEONS"] = {
    text = L["The dungeons and bosses this client saw. Copy it (Ctrl+C) and paste it in GuildOS's Discord."],
    button1 = L["Close"], hasEditBox = true, maxLetters = 0,
    timeout = 0, whileDead = true, hideOnEscape = true,
}

-- The report in a box to copy from, and its first words in chat.
function Probe:ShowDungeonReport(text)
    GuildOS:Print(L["Dungeon report:"] .. " " .. text:sub(1, 200))
    if not GuildOS.ShowDialog then return end
    local dialog = GuildOS:ShowDialog("GUILDOS_PROBE_DUNGEONS")
    local box = dialog and GuildOS.Compat.PopupEditBox and GuildOS.Compat.PopupEditBox(dialog)
    if box then
        box:SetText(text)
        box:HighlightText()
        box:SetFocus()
    end
end

-- true/false as yes/no; "missing" and errors as they are.
local function answer(v)
    if v == true then return L["yes"] end
    if v == false then return L["no"] end
    return tostring(v)
end

local function names(list)
    local shown = {}
    for i = 1, math.min(#list, LIST_MAX) do shown[i] = list[i] end
    return table.concat(shown, ", ") .. (#list > LIST_MAX and ", ..." or "")
end

-- The game this client was taken for, by name (issue #177): the probe on retail said only
-- "TBC Anniversary: no".
local GAME_NAMES = { ANNIVERSARY = "TBC Anniversary", FOREVER = "WoW: Forever", RETAIL = "Retail" }
local function gameName(c)
    c = c or {}
    local game = c.game or (c.isAnniversary and "ANNIVERSARY") or (c.isRetail and "RETAIL") or "FOREVER"
    return GAME_NAMES[game] or tostring(game)
end

function Probe:PrintSummary(r)
    local b = r.build
    GuildOS:Print(string.format(L["Probe: build %s (%s), interface %s, project %s."],
        tostring(first(b)), tostring(b[2]), tostring(b[4]), tostring(r.projectId)))
    GuildOS:Print(string.format(L["Client: %s. Secret Values restricted: %s. Chat lockdown here: %s (%s)."],
        gameName(r.client), answer(r.secrets.restricted),
        answer(first(r.chat.lockdown)), tostring(r.chat.instance[2] or first(r.chat.instance))))
    GuildOS:Print(string.format(L["Missing: %d of %d APIs, %d of %d events."],
        #r.missingApis, #self.APIS + #self.TEMPLATES + #self.SCRIPTS, #r.missingEvents, #self.EVENTS))
    if #r.missingApis > 0 then GuildOS:Print(names(r.missingApis)) end
    if #r.missingEvents > 0 then GuildOS:Print(names(r.missingEvents)) end
    -- API names, not prose: the line is read back from a screenshot.
    if r.tabard then GuildOS:Print("tabard: " .. tostring(r.tabard.used)) end
    if r.guildEventLog ~= nil then GuildOS:Print("guild event log: " .. answer(r.guildEventLog)) end
    GuildOS:Print(L["Saved in GuildOSDB.probe. Type /reload to write it to disk."])
end

----------------------------------------------------------------------
-- Blocked actions (issue #75)
-- When the game blocks a protected call, chat gets "Interface action failed because of an
-- AddOn", once a session: no Lua error and no function named. These events carry the addon
-- (a macro's carry only the function) and the function, so /guildos errors can say who it
-- was. Each pair is recorded once a session: a noisy addon blocks thousands of times and the
-- ring holds 50. A chat probe that is running keeps every one.
----------------------------------------------------------------------
local BLOCKS_SHOWN = 5  -- blocks the chat probe's verdict prints; GuildOSDB.probeChat keeps all
local seenBlocks = {}

local blockedFrame = CreateFrame("Frame")
GuildOS.Compat.RegisterEvent(blockedFrame, "ADDON_ACTION_BLOCKED")
GuildOS.Compat.RegisterEvent(blockedFrame, "ADDON_ACTION_FORBIDDEN")
GuildOS.Compat.RegisterEvent(blockedFrame, "MACRO_ACTION_BLOCKED")
GuildOS.Compat.RegisterEvent(blockedFrame, "MACRO_ACTION_FORBIDDEN")
blockedFrame:SetScript("OnEvent", function(_, event, addon, func)
    if event:find("^MACRO_") then addon, func = "macro", addon end
    if GuildOS.Compat.IsSecret(addon, func) then addon, func = "?", "?" end
    addon, func = tostring(addon), tostring(func)
    local key = event .. "\0" .. addon .. "\0" .. func
    if not seenBlocks[key] then
        seenBlocks[key] = true
        GuildOS:RecordError(string.format("%s: %s tried %s", event, addon, func))
    end
    local run = Probe._chat
    if run then
        run.blocked[#run.blocked + 1] = { event = event, addon = addon, func = func, after = GetTime() - run.started }
    end
    local inv = Probe._invite
    if inv then
        inv.blocked[#inv.blocked + 1] = { event = event, addon = addon, func = func, after = GetTime() - inv.started }
    end
end)

----------------------------------------------------------------------
-- /guildos probe chat (issue #75)
-- Whether this client lets an addon post to guild chat from a key press and from a timer,
-- measured instead of assumed. Two lines go to guild chat: one straight from the command (the
-- Enter that sent it is the key press) and one from a one-second timer, the way the welcome
-- used to go. A line counts as sent when the game echoes it back in CHAT_MSG_GUILD. The verdict
-- comes CHAT_WAIT seconds later, set against Compat.NeedsClick(), and goes to
-- GuildOSDB.probeChat.
----------------------------------------------------------------------
local CHAT_WAIT = 6  -- seconds: the timer's line goes at 1, and echoes come back well inside this

-- The retail client's own answer to "is something restricting addons right now": one of
-- Combat, Encounter, ChallengeMode, PvPMatch, Map or Chat. The names that are active, sorted,
-- or "missing" on a client without the API.
local function activeRestrictions()
    local types = Enum and Enum.AddOnRestrictionType
    local isActive = member(C_RestrictedActions, "IsAddOnRestrictionActive")
    if type(types) ~= "table" or not isActive then return "missing" end
    local out = {}
    for name, value in pairs(types) do
        local ok, on = pcall(isActive, value)
        if ok and on == true then out[#out + 1] = tostring(name) end
    end
    table.sort(out)
    return out
end

function Probe:RunChat()
    if InCombatLockdown and InCombatLockdown() then
        GuildOS:Print(L["The probe does not run in combat. Try again after the fight."])
        return nil
    end
    if not (IsInGuild and IsInGuild()) then
        GuildOS:Print(L["The chat probe posts in guild chat. Join a guild first."])
        return nil
    end
    if self._chat then
        GuildOS:Print(L["The chat probe is already running."])
        return nil
    end

    -- English on purpose: it is matched against its own echo, and the guild reads it as a test.
    local tag = "[GuildOS probe " .. math.random(1000, 9999) .. "]"
    local clockOk, now = pcall(GetServerTime)
    local b = capture(GetBuildInfo)
    local run = {
        at = (clockOk and now) or 0,
        started = GetTime(),
        -- Version and build: every Forever beta build is version 1.60.1.
        build = b[2] and (tostring(first(b)) .. "." .. tostring(b[2])) or tostring(first(b)),
        lockdown = first(capture(member(C_ChatInfo, "InChatMessagingLockdown"))),
        restrictions = activeRestrictions(),
        assumesClick = GuildOS.Compat.NeedsClick(),
        steps = {
            { how = "command", text = tag .. " 1/2 sent from a command" },
            { how = "timer", text = tag .. " 2/2 sent from a timer" },
        },
        blocked = {},
    }
    self._chat = run

    self._chatFrame = self._chatFrame or CreateFrame("Frame")
    self._chatFrame:SetScript("OnEvent", function(_, _, msg)
        if GuildOS.Compat.IsSecret(msg) then
            run.unreadable = true
            return
        end
        for _, step in ipairs(run.steps) do
            if msg == step.text then step.echoed = true end
        end
    end)
    GuildOS.Compat.RegisterEvent(self._chatFrame, "CHAT_MSG_GUILD")

    -- The same global the welcome calls, so this tests what the welcome does.
    local function send(step)
        step.echoed = false
        step.sentAfter = GetTime() - run.started
        step.restrictions = activeRestrictions()   -- what was restricting addons as this line went
        local ok, err = pcall(SendChatMessage, step.text, "GUILD")
        if not ok then step.error = tostring(err) end
    end
    GuildOS:Print(L["Chat probe: one test line goes to guild chat now and one in a second. The verdict follows in a few seconds."])
    send(run.steps[1])
    GuildOS.Compat.After(1, function()
        if Probe._chat == run then send(run.steps[2]) end  -- never after the verdict
    end)
    GuildOS.Compat.After(CHAT_WAIT, function() Probe:FinishChat() end)
    return run
end

function Probe:FinishChat()
    local run = self._chat
    if not run then return end
    self._chat = nil
    pcall(self._chatFrame.UnregisterEvent, self._chatFrame, "CHAT_MSG_GUILD")

    local fromCommand, fromTimer = run.steps[1], run.steps[2]
    if not fromCommand.echoed or fromTimer.sentAfter == nil then
        run.needsClick = "unknown"   -- not even the key press got through, or the timer's never went
    elseif run.unreadable and not fromTimer.echoed then
        run.needsClick = "unknown"   -- the timer's echo may have come back unreadable
    else
        run.needsClick = not fromTimer.echoed
    end
    run.started = nil
    if not GuildOSDB then GuildOSDB = {} end
    GuildOSDB.probeChat = run

    GuildOS:Print(string.format(L["Chat probe, build %s, chat lockdown %s:"], run.build, answer(run.lockdown)))
    local r = run.restrictions
    GuildOS:Print("  " .. string.format(L["Addon restrictions: %s."],
        r == "missing" and L["not on this client"] or (#r == 0 and L["none active"] or table.concat(r, ", "))))
    local labels = { command = L["the line sent from the command"], timer = L["the line sent from a timer"] }
    for _, step in ipairs(run.steps) do
        local outcome = step.sentAfter == nil and L["not sent"]
            or step.echoed and L["came back in guild chat"] or L["did not come back"]
        if step.error then outcome = outcome .. " (" .. step.error .. ")" end
        GuildOS:Print(string.format("  %s (%.1fs): %s", labels[step.how], step.sentAfter or 0, outcome))
    end
    if #run.blocked == 0 then
        GuildOS:Print("  " .. L["The game reported no blocked action."])
    end
    for i = 1, math.min(#run.blocked, BLOCKS_SHOWN) do
        local blk = run.blocked[i]
        GuildOS:Print(string.format("  " .. L["Blocked by the game (%.1fs): %s tried %s."], blk.after, blk.addon, blk.func))
    end
    if #run.blocked > BLOCKS_SHOWN then
        GuildOS:Print("  " .. string.format(L["... and %d more."], #run.blocked - BLOCKS_SHOWN))
    end
    if run.needsClick == "unknown" then
        GuildOS:Print(run.unreadable and L["Could not tell: this client keeps guild chat unreadable here."]
            or not fromCommand.echoed and L["Could not tell: not even the line from the command came back."]
            or L["Could not tell: the verdict came before the line from the timer went out."])
    else
        GuildOS:Print(string.format(L["Chat needs a click: %s. GuildOS assumes: %s."],
            answer(run.needsClick), answer(run.assumesClick)))
    end
    GuildOS:Print(L["Saved in GuildOSDB.probeChat. Type /reload to write it to disk."])
end

----------------------------------------------------------------------
-- /gos probe channel (specs/071-o-recrutamento in guildos-web)
-- Whether an addon message may go through a created channel, measured: what anything that must reach past the
-- zone and the layer that YELL stops at would need. On the player's command, and by itself once a game build on
-- WoW: Forever (Probe:AutoChannel: silent, the timer's message alone). The probe joins a temporary
-- channel of its own, sends one message from the command (the Enter behind it is the key press) and one
-- from a timer, listens for its own text coming back, leaves, and keeps the result in
-- GuildOSDB.probeChannel = { timer, click, timerSkipped, clickSkipped, heard = { timer, click }, joined, left, at, build }:
-- timer and click are true (the game took the message), false (it was tried and the game did not) or nil
-- (never tried, and <how>Skipped says why: the channel had no number yet), and heard says it came back through
-- the channel. The channel always ends, whatever went wrong, and nothing is said in any chat but the player's
-- own window. GuildOSDB.probeChannelOpen holds the running channel's name, so that one a /reload cut short goes.
----------------------------------------------------------------------
local CHANNEL_WAIT = 15        -- seconds until the verdict: long enough to press the command a second time
Probe.CHANNEL_WAIT = CHANNEL_WAIT   -- the Audit panel reads the result one second after it
local CHANNEL_TIMER_AT = 2
local STALE_WAIT = 15          -- seconds after login before a channel a /reload left behind can be left
local STALE_AGAIN = 10         -- seconds until a leave is looked at, and tried again if the channel is still there
local STALE_TRIES = 5          -- leaves at most, per login or run
local TIMER_AGAIN = 2          -- seconds between the automatic run's timer tries while the channel has no number
-- The automatic run (Probe:AutoChannel): its first look this long after the modules start (past STALE_WAIT and the
-- game's own channels, GuildOS.CHANNEL_WAIT), again every AUTO_RETRY seconds while it cannot run, AUTO_TRIES looks
-- at most a session; never with AUTO_CHANNELS channels or more joined (the game allows ten: one stays free).
Probe.AUTO_WAIT, Probe.AUTO_RETRY, Probe.AUTO_TRIES, Probe.AUTO_CHANNELS = 40, 60, 10, 9

-- The join and leave lines of the probe's channel are the player's own business, and none needs reading.
-- The client hands the channel as "5. GOSProbe1234" and its base name ninth, so either one names it.
local function hidesName(name, channel, base)
    if not name then return false end
    if type(base) == "string" and base == name then return true end
    return type(channel) == "string" and channel:find(name, 1, true) ~= nil
end
local function hideChannelNotice(_, _, _, _, _, channel, _, _, _, _, base)
    if GuildOS.Compat.IsSecret(channel, base) then return false end
    return hidesName(Probe._channelName, channel, base) or hidesName(Probe._staleName, channel, base)
end

-- The filter is on while a run or a leftover's leave can still bring a notice; off again once both are over.
function Probe:_HideNotices()
    if not self._noticeFilter then
        self._noticeFilter = GuildOS.Compat.AddChatFilter("CHAT_MSG_CHANNEL_NOTICE", hideChannelNotice)
    end
end

function Probe:_ShowNotices()
    if not self._noticeFilter or self._channel or self._invite or self._staleName then return end
    GuildOS.Compat.RemoveChatFilter("CHAT_MSG_CHANNEL_NOTICE", hideChannelNotice)
    self._noticeFilter = nil
end

-- A run that a /reload cut short leaves its channel joined: the name was kept in GuildOSDB, and it goes now.
-- The name of the probe that is running is no leftover: the wait below can come due in the middle of a run.
-- The game may drop a leave that comes from a timer, and says nothing, so the name is cleared only once the
-- channel is seen gone, on a later try. STALE_TRIES leaves at most: what is still there then keeps its name
-- for the next login or the next key press. `stale` and `try` are for the tries after the first.
function Probe:LeaveStaleChannel(stale, try)
    stale = stale or (GuildOSDB and GuildOSDB.probeChannelOpen)
    try = try or 1
    if type(stale) ~= "string" or (self._channel and self._channel.name == stale) then return end
    local Compat = GuildOS.Compat
    if try > 1 and Compat.ChannelId(stale) <= 0 then
        if GuildOSDB and GuildOSDB.probeChannelOpen == stale then GuildOSDB.probeChannelOpen = nil end
        self:_StaleDone(stale)
        return
    end
    if try > STALE_TRIES then self:_StaleDone(stale) return end
    -- Its "Left Channel" notice is the player's own business too: hidden before the leave, at login as in a run.
    self._staleName = stale
    if not self._channel and not self._invite then self._channelName = stale end
    self:_HideNotices()
    Compat.LeaveChannel(stale)
    Compat.After(STALE_AGAIN, function() GuildOS:SafeCall(Probe.LeaveStaleChannel, Probe, stale, try + 1) end)
end

-- A leftover's leave is over (seen gone, or out of tries): its notices are no longer hidden, and the filter comes
-- off a moment later, once the game's own notice of the leave has come.
function Probe:_StaleDone(stale)
    if self._staleName == stale then self._staleName = nil end
    GuildOS.Compat.After(STALE_AGAIN, function() GuildOS:SafeCall(Probe._ShowNotices, Probe) end)
end

-- Started with the modules. At PLAYER_LOGIN the game has not joined the character's channels yet, and
-- leaving one then would do nothing: the wait is for the game.
function Probe:Initialize()
    GuildOS.Compat.After(STALE_WAIT, function() GuildOS:SafeCall(Probe.LeaveStaleChannel, Probe) end)
    if not self._auto then
        self._auto = { tries = 0 }
        self:_AutoLater(Probe.AUTO_WAIT)
    end
end

----------------------------------------------------------------------
-- The channel probe by itself (#535 in game: an officer who never typed the command never sent a hello). Once a
-- game build, on the clients where a timer's channel message must be measured (WoW: Forever, Compat.ChannelAddonOK):
-- while Compat.ChannelAddonState() is "pending". Nothing in the chat: the timer's message alone (no key press
-- behind it, and it is the one ChannelAddonOK reads), the verdict as soon as it comes back, and a measure written
-- to GuildOSDB.probeChannel as the command's (`auto = true`). What kept it from running (Probe._auto.why) is
-- looked at again AUTO_RETRY seconds later, AUTO_TRIES looks at most; the next login starts again.
----------------------------------------------------------------------
function Probe:AutoChannelWanted()
    local c = GuildOS.Client
    if not c or c.isAnniversary or c.isRetail then return false end
    return GuildOS.Compat.ChannelAddonState() == "pending"
end

-- Why the automatic run cannot go now, or nil: "busy" (a probe is running), "combat" (a fight or an encounter),
-- "lockdown" (the game holds chat), "wait" (the game's own channels are not in yet, GuildOS:ChannelGateState),
-- "channels" (too many joined).
function Probe:_AutoBlocked()
    local Compat = GuildOS.Compat
    if self._channel or self._invite then return "busy" end
    if Compat.InCombat() or Compat.IsEncounterInProgress() then return "combat" end
    if Compat.InChatLockdown and Compat.InChatLockdown() then return "lockdown" end
    local gate = GuildOS:ChannelGateState()
    if not (gate.armed and gate.open) or GuildOS:ChannelJoinsHeld() then return "wait" end
    -- The game's channels still being sorted out (#537): the probe's join would take a number among them.
    if GuildOS.ChannelReorderPending and GuildOS:ChannelReorderPending() then return "wait" end
    if #Compat.JoinedChannels() >= Probe.AUTO_CHANNELS then return "channels" end
    return nil
end

function Probe:_AutoLater(delay)
    local a = self._auto
    if not a or a.scheduled then return end
    a.scheduled = true
    GuildOS.Compat.After(delay, function()
        a.scheduled = nil
        GuildOS:SafeCall(Probe.AutoChannel, Probe)
    end)
end

-- One look: runs the probe when it is wanted and nothing stands in the way, else says why and looks again later.
-- The run when one started.
function Probe:AutoChannel()
    local a = self._auto or { tries = 0 }
    self._auto = a
    if not self:AutoChannelWanted() then a.why = nil return nil end
    if a.tries >= Probe.AUTO_TRIES then return nil end
    a.tries = a.tries + 1
    local why = self:_AutoBlocked()
    local run = not why and self:RunChannel(true) or nil
    if not run then self:_AutoSkipped(why or "combat") end
    return run
end

-- The automatic run did not measure: why, and another look later while looks are left.
function Probe:_AutoSkipped(why)
    local a = self._auto
    if not a then return end
    a.why = why
    if a.tries < Probe.AUTO_TRIES then self:_AutoLater(Probe.AUTO_RETRY) end
    self:_ChannelApplied()
end

-- Where the automatic run stands while the state is "pending": (why it has not measured yet, and true when no look
-- is left this session), or nil before its first look.
function Probe:AutoChannelWhy()
    local a = self._auto
    if not a or not a.why then return nil end
    return a.why, a.tries >= Probe.AUTO_TRIES
end

-- A new measure (or a new reason) takes effect now, with no /reload: Compat.ChannelAddonOK reads GuildOSDB each
-- time, the family's hello goes at once instead of on the watchdog's next tick, and the Family tab repaints.
function Probe:_ChannelApplied()
    local Fam = rawget(GuildOS, "Family")
    if Fam and GuildOS.Compat.ChannelAddonOK() and not Fam._hiSaid and Fam.Active and Fam:Active() then
        GuildOS:SafeCall(Fam.SayHi, Fam)
    end
    local FH = rawget(GuildOS, "FamilyHealth")
    if FH and FH._Changed then GuildOS:SafeCall(FH._Changed, FH) end
end

-- One attempt to send `how` ("click" or "timer"). A channel with no number yet is not a refusal by the
-- game: it is an attempt that did not happen, recorded as its own state (`<how>Skipped`) and never as false.
function Probe:ChannelAttempt(run, how)
    local Compat = GuildOS.Compat
    pcall(function()
        local id = Compat.ChannelId(run.name)
        if id <= 0 then
            -- A join held for the game's channels or a fight (#494) is not a channel the game refused a number.
            if not run[how] then run[how .. "Skipped"] = GuildOS:ChannelJoinHeld(run.name) and "held" or "no channel number" end
            return
        end
        run.joined = true
        run[how .. "Skipped"] = nil
        run.sentTry[how] = true
        Compat.SendAddonMessageNow(PREFIX, run.texts[how], "CHANNEL", id, function() run[how] = true end)
    end)
end

-- `auto`: the automatic run (Probe:AutoChannel): nothing printed, no click, the verdict once the timer's comes back.
function Probe:RunChannel(auto)
    if InCombatLockdown and InCombatLockdown() then
        if not auto then GuildOS:Print(L["The probe does not run in combat. Try again after the fight."]) end
        return nil
    end
    local running = self._channel
    if running and auto then return nil end
    if running and running.auto then
        -- The player's command in the middle of the automatic run: the run becomes the player's, with its click
        -- from this key press and its verdict printed.
        running.auto = nil
        GuildOS:Print(L["Channel probe: a temporary channel is joined and one message goes through it from the command and one from a timer. The verdict follows in a few seconds."])
        self:ChannelAttempt(running, "click")
        return running
    end
    if running then
        -- A second press, from a new key press: the click that was skipped for want of a number gets its
        -- attempt now, and this is the one that counts.
        if running.click or not running.clickSkipped then
            GuildOS:Print(L["The channel probe is already running."])
            return nil
        end
        self:ChannelAttempt(running, "click")
        return running
    end

    local Compat = GuildOS.Compat
    local name = "GOSProbe" .. math.random(1000, 9999)
    local run = {
        name = name, heard = { timer = false, click = false }, joined = false, sentTry = {},
        texts = { click = name .. " click", timer = name .. " timer" }, auto = auto and true or nil,
        clickSkipped = auto and "auto" or nil,
    }
    self._channel, self._channelName = run, name
    -- The verdict first of all: whatever raises below, the channel still ends.
    Compat.After(CHANNEL_WAIT, function() Probe:FinishChannel(run) end)

    pcall(function()
        self:_HideNotices()
        self._channelFrame = self._channelFrame or CreateFrame("Frame")
        self._channelFrame:SetScript("OnEvent", function(_, _, prefix, text, dist)
            if Compat.IsSecret(prefix, text, dist) then return end
            for how, own in pairs(run.texts) do
                if prefix == PREFIX and text == own and dist == "CHANNEL" then
                    run.heard[how] = true
                    -- The automatic run has what it came for: the channel goes now rather than in CHANNEL_WAIT.
                    if run.auto and how == "timer" then
                        Compat.After(0.5, function() GuildOS:SafeCall(Probe.FinishChannel, Probe, run) end)
                    end
                end
            end
        end)
        Compat.RegisterEvent(self._channelFrame, "CHAT_MSG_ADDON")
        pcall(Compat.RegisterAddonPrefix, PREFIX)
        -- The name kept here is all that is left of a run a /reload cut short: it goes before this one replaces it.
        self:LeaveStaleChannel()
        if type(GuildOSDB) == "table" then GuildOSDB.probeChannelOpen = name end
        -- After the game's own channels (#494): a probe in the first seconds of a login waits for them.
        -- Temporary, as ours are: a channel the client saved would come back on the next login before the game's.
        GuildOS:JoinChannelLate(name, nil, { owner = "probe" })
    end)

    if auto then
        -- From a timer: no click to try. The timer's message is tried again while the channel has no number yet.
        local function timerTry()
            if Probe._channel ~= run or run.timer then return end
            self:ChannelAttempt(run, "timer")
            if not run.sentTry.timer then Compat.After(TIMER_AGAIN, timerTry) end
        end
        Compat.After(CHANNEL_TIMER_AT, timerTry)
        return run
    end
    GuildOS:Print(L["Channel probe: a temporary channel is joined and one message goes through it from the command and one from a timer. The verdict follows in a few seconds."])
    self:ChannelAttempt(run, "click")
    if run.clickSkipped == "held" then
        GuildOS:Print(L["The channel waits for the game's own channels or for the end of a fight: press the command or the button again in a few seconds."])
    elseif run.clickSkipped then
        GuildOS:Print(L["The channel has no number yet: press the command or the button again within a few seconds. The second press is the one that counts."])
    end
    Compat.After(CHANNEL_TIMER_AT, function()
        if Probe._channel == run then self:ChannelAttempt(run, "timer") end   -- never after the verdict
    end)
    return run
end

function Probe:FinishChannel(run)
    if self._channel ~= run then return end
    self._channel = nil
    local Compat = GuildOS.Compat
    pcall(function() self._channelFrame:UnregisterEvent("CHAT_MSG_ADDON") end)
    if Compat.ChannelId(run.name) > 0 then run.joined = true end
    -- A join still held for the game's channels or a fight (#494) is called off: it never comes after the verdict,
    -- and the verdict says it was held rather than refused.
    local held = not run.joined and GuildOS:ChannelJoinHeld(run.name)
    GuildOS:CancelChannelJoin(run.name)
    local left = Compat.LeaveChannel(run.name)
    -- This leave comes from a timer too: its name goes only once the channel has, and this is its second try.
    self:LeaveStaleChannel(run.name, 2)
    local clockOk, now = pcall(GetServerTime)
    -- timer and click are true (the game took it), false (it was tried and the game did not) or nil
    -- (never tried: <how>Skipped says why).
    local function outcomeOf(how)
        if run[how] then return true end
        if run.sentTry[how] then return false end
        return nil
    end
    local result = { timer = outcomeOf("timer"), click = outcomeOf("click"),
                     timerSkipped = run.timerSkipped, clickSkipped = run.clickSkipped,
                     heard = run.heard, joined = run.joined, held = held or nil, left = left,
                     at = (clockOk and now) or 0,
                     -- The build it was measured on: Compat.ChannelAddonOK trusts a success on this build only (#466).
                     build = GuildOS.Client and GuildOS.Client.build, auto = run.auto }
    if not GuildOSDB then GuildOSDB = {} end
    if run.auto then
        -- Silent. Nothing measured (the channel had no number, or its join was held or refused) is no verdict: the
        -- measure kept stays, and another look comes later.
        if result.timer == nil then
            self:_AutoSkipped(held and "wait" or (not result.joined and "nojoin" or "nonumber"))
            return
        end
        GuildOSDB.probeChannel = result
        if self._auto then self._auto.why = nil end
        self:_ChannelApplied()
        return
    end
    GuildOSDB.probeChannel = result
    self:_ChannelApplied()

    if result.held then
        GuildOS:Print(L["The channel's join was held for the game's own channels or a fight: nothing was measured. Try again in a few seconds."])
    elseif not result.joined then
        GuildOS:Print(L["The channel could not be joined."])
    end
    local labels = { click = L["the message sent from the command"], timer = L["the message sent from a timer"] }
    for _, how in ipairs({ "click", "timer" }) do
        local outcome
        if result[how] == nil and result[how .. "Skipped"] == "held" then
            outcome = L["not tried: the join was held"]
        elseif result[how] == nil then
            outcome = L["not tried: the channel had no number yet"]
        else
            outcome = not result[how] and L["not sent"] or result.heard[how] and L["came back"] or L["did not come back"]
        end
        GuildOS:Print(string.format("  %s: %s", labels[how], outcome))
    end
    GuildOS:Print(L["Saved in GuildOSDB.probeChannel. Type /reload to write it to disk."])
end

----------------------------------------------------------------------
-- /gos probe invite (#449; specs/salao/convites.md)
-- Whether this client lets an addon do, from a key press and from a timer, what the officer action queue
-- (Modules/ActionQueue.lua) does: a guild invite, a group invite, a /who, a whisper and a chat line in a
-- channel. Measured without inviting or whispering anybody:
--   * the invites and the whisper go to a name no character can have (letters and digits: "Gosprobe4821"):
--     the game answers "not found" with that name in it, which shows the call ran; nobody is asked;
--   * the /who asks for that name: WHO_LIST_UPDATE (or its "0 players" line) is the answer;
--   * the channel line goes into a temporary channel only this character is in, and its echo is the answer;
--     from the key press a second line follows the first (results.channelTwice), to tell whether one key press
--     carries one channel line or several (Recruitment:PostsPerClick, #449).
-- The command's own Enter is the key press; the second attempt comes from a timer INVITE_TIMER_AT seconds
-- later, past the /who's own cooldown. Each attempt reads true (answered), false (the game reported it blocked:
-- ADDON_ACTION_BLOCKED/FORBIDDEN naming the call) or "silent" (no answer: dropped, the usual fate of a #hwevent
-- call without one), or is skipped (and why). WoW: Forever's guild invite is not tried: the game forbids it to
-- addons (#256), and the forbidden call would show its error. It is recorded as refused from a click.
-- GuildOSDB.probeInvite = { at, build, version, game, results = { [kind] = { click, timer } }, raw, tabard };
-- results holds true where the game answered, false where it did not, nil where not tried:
-- Compat.NeedsHardware reads it for this build.
----------------------------------------------------------------------
local INVITE_TIMER_AT = 6   -- seconds: the timer's attempts, after the /who's cooldown
local INVITE_WAIT = 12      -- seconds until the verdict
Probe.INVITE_WAIT = INVITE_WAIT

-- Which call a blocked event names, as a kind (whisper and channel share SendChatMessage).
local function blockedKinds(func)
    func = tostring(func or "")
    if func:find("InviteUnit", 1, true) or func:find("InviteByName", 1, true) then return { "groupInvite" } end
    if func:find("Invite", 1, true) then return { "guildInvite" } end
    if func:find("SendWho", 1, true) then return { "who" } end
    if func:find("SendChatMessage", 1, true) then return { "whisper", "channel", "channelTwice" } end
    return {}
end

-- What the probe measures: the queue's kinds, and a second channel line from the same key press (#449): the
-- recruitment ad posted to the first channels of a round and not the last on WoW: Forever, so whether one key press
-- carries two channel lines is measured on its own (from a click only: from a timer the first already says it).
local function probeKinds()
    local out = {}
    for _, k in ipairs(GuildOS.Compat.HARDWARE_KINDS) do out[#out + 1] = k end
    out[#out + 1] = "channelTwice"
    return out
end

local function fakeName()
    return "Gosprobe" .. math.random(1000, 9999)
end

function Probe:InviteAttempt(run, how)
    local Compat = GuildOS.Compat
    local at = GetTime() - run.started
    local function try(kind, fn)
        local step = run.raw[kind][how]
        if step.skipped then return end
        step.tried, step.after = true, at
        local ok, err = pcall(fn, step)
        if not ok then step.error = tostring(err) end
    end
    if run.raw.guildInvite[how].skipped == nil then
        try("guildInvite", function(step)
            local invite = (C_GuildInfo and C_GuildInfo.Invite) or GuildInvite
            invite(step.name)
        end)
    end
    try("groupInvite", function(step) Compat.InviteUnit(step.name) end)
    try("who", function(step)
        Compat.SetWhoToUI(true)
        Compat.SendWho(Compat.WhoExact(step.name))
    end)
    try("whisper", function(step)
        local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
        send("GuildOS probe", "WHISPER", nil, step.name)
    end)
    local ch = run.raw.channel[how]
    if not ch.skipped then
        local id = Compat.ChannelId(run.channelName)
        if id <= 0 then
            ch.skipped = GuildOS:ChannelJoinHeld(run.channelName) and "held" or "no channel number"   -- #494
        else
            try("channel", function(step)
                local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
                send(step.name, "CHANNEL", nil, id)
            end)
            -- The second line, right after the first, inside the same key press.
            if how == "click" then
                try("channelTwice", function(step)
                    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
                    send(step.name, "CHANNEL", nil, id)
                end)
            end
        end
    end
end

function Probe:RunInvite()
    if InCombatLockdown and InCombatLockdown() then
        GuildOS:Print(L["The probe does not run in combat. Try again after the fight."])
        return nil
    end
    local running = self._invite
    if running then
        -- A second press: the channel line the first could not send for want of a number goes now.
        local ch = running.raw.channel.click
        if ch.skipped == "no channel number" or ch.skipped == "held" then
            ch.skipped = nil
            self:InviteAttempt(running, "click")
            return running
        end
        GuildOS:Print(L["The invite probe is already running."])
        return nil
    end
    local Compat = GuildOS.Compat
    local game = GuildOS.Client.game
    local run = { started = GetTime(), blocked = {}, raw = {}, channelName = "GOSInv" .. math.random(1000, 9999), sysLines = 0 }
    for _, kind in ipairs(probeKinds()) do
        run.raw[kind] = { click = { name = fakeName() }, timer = { name = fakeName() } }
    end
    run.raw.channel.click.name = run.channelName .. " click"
    run.raw.channel.timer.name = run.channelName .. " timer"
    run.raw.channelTwice.click.name = run.channelName .. " second"
    run.raw.channelTwice.timer.skipped = "from a key press only"
    if game == "FOREVER" then
        run.raw.guildInvite.click.skipped = "forbidden to addons (#256)"
        run.raw.guildInvite.timer.skipped = "forbidden to addons (#256)"
    elseif not (IsInGuild and IsInGuild()) or not (CanGuildInvite and CanGuildInvite()) then
        run.raw.guildInvite.click.skipped = "no guild invite right"
        run.raw.guildInvite.timer.skipped = "no guild invite right"
    end
    self._invite = run
    Compat.After(INVITE_WAIT, function() Probe:FinishInvite(run) end)

    -- Every answer: a system or error line with one of the names, a /who's list, the channel's echo.
    self._inviteFrame = self._inviteFrame or CreateFrame("Frame")
    self._inviteFrame:SetScript("OnEvent", function(_, event, a1, a2)
        if Probe._invite ~= run then return end
        local after = GetTime() - run.started
        local how = after < INVITE_TIMER_AT and "click" or "timer"
        if event == "WHO_LIST_UPDATE" then
            local step = run.raw.who[how]
            if step.tried then step.answered = true end
            return
        end
        local text = event == "UI_ERROR_MESSAGE" and (type(a2) == "string" and a2 or a1) or a1
        if Compat.IsSecret(text) or type(text) ~= "string" then
            run.unreadable = true
            return
        end
        for _, kind in ipairs(probeKinds()) do
            for _, h in ipairs({ "click", "timer" }) do
                local step = run.raw[kind][h]
                if step.tried and text:find(step.name, 1, true) then step.answered = true end
            end
        end
        if event == "CHAT_MSG_SYSTEM" then run.sysLines = run.sysLines + 1 end
    end)
    local f = self._inviteFrame
    Compat.RegisterEvent(f, "CHAT_MSG_SYSTEM")
    Compat.RegisterEvent(f, "UI_ERROR_MESSAGE")
    Compat.RegisterEvent(f, "WHO_LIST_UPDATE")
    Compat.RegisterEvent(f, "CHAT_MSG_CHANNEL")
    pcall(function()
        self:_HideNotices()
        self._channelName = run.channelName
        self:LeaveStaleChannel()
        if type(GuildOSDB) == "table" then GuildOSDB.probeChannelOpen = run.channelName end
        GuildOS:JoinChannelLate(run.channelName, nil, { owner = "probe" })   -- #494; temporary, never saved
    end)

    GuildOS:Print(L["Invite probe: a guild invite, a group invite, a /who and a whisper go to a name nobody can have, and a line to a channel only you are in, now and from a timer. Nobody is invited. The verdict follows in a few seconds."])
    self:InviteAttempt(run, "click")
    if run.raw.channel.click.skipped == "held" then
        GuildOS:Print(L["The channel waits for the game's own channels or for the end of a fight: press the command or the button again in a few seconds."])
    elseif run.raw.channel.click.skipped == "no channel number" then
        GuildOS:Print(L["The channel has no number yet: press the command or the button again within a few seconds. The second press is the one that counts."])
    end
    Compat.After(INVITE_TIMER_AT, function()
        if Probe._invite == run then Probe:InviteAttempt(run, "timer") end
    end)
    return run
end

-- One attempt's verdict: true, false, "silent", or nil (not tried).
local function verdictOf(step, blocked, kind, how)
    if not step.tried then return nil end
    for _, b in ipairs(blocked) do
        local bHow = b.after < INVITE_TIMER_AT and "click" or "timer"
        if bHow == how then
            for _, k in ipairs(blockedKinds(b.func)) do
                if k == kind then return false end
            end
        end
    end
    if step.answered then return true end
    return "silent"
end

function Probe:FinishInvite(run)
    if self._invite ~= run then return end
    self._invite = nil
    local Compat = GuildOS.Compat
    pcall(function()
        for _, e in ipairs({ "CHAT_MSG_SYSTEM", "UI_ERROR_MESSAGE", "WHO_LIST_UPDATE", "CHAT_MSG_CHANNEL" }) do
            self._inviteFrame:UnregisterEvent(e)
        end
    end)
    pcall(Compat.SetWhoToUI, false)
    pcall(function()
        GuildOS:CancelChannelJoin(run.channelName)   -- #494
        Compat.LeaveChannel(run.channelName)
        self:LeaveStaleChannel(run.channelName, 2)
    end)
    local clockOk, now = pcall(GetServerTime)
    local out = { at = (clockOk and now) or 0, build = GuildOS.Client.build, version = GuildOS.Client.version,
                  game = GuildOS.Client.game, results = {}, raw = {}, unreadable = run.unreadable,
                  blocked = run.blocked, tabard = Compat.TabardApis() }
    for _, kind in ipairs(probeKinds()) do
        local res, raw = {}, {}
        for _, how in ipairs({ "click", "timer" }) do
            local step = run.raw[kind][how]
            local v = verdictOf(step, run.blocked, kind, how)
            raw[how] = v == nil and (step.skipped or "not tried") or v
            if v == true then res[how] = true elseif v ~= nil then res[how] = false end
            if step.error then raw[how .. "Error"] = step.error end
        end
        if kind == "guildInvite" and GuildOS.Client.game == "FOREVER" then res.click, res.timer = false, false end
        out.results[kind], out.raw[kind] = res, raw
    end
    local info = Compat.GuildTabardInfo()
    out.tabard.source = info and info.source or "none"
    local rOk, used = pcall(Compat.TabardReport)
    out.tabard.used = rOk and used or nil
    if not GuildOSDB then GuildOSDB = {} end
    GuildOSDB.probeInvite = out

    GuildOS:Print(string.format(L["Invite probe, build %s:"], tostring(out.build)))
    local labels = { guildInvite = L["guild invite"], groupInvite = L["group invite"], who = "/who",
                     whisper = L["whisper"], channel = L["channel line"] }
    local function word(v)
        if v == true then return L["works"] end
        if v == false then return L["blocked"] end
        if v == "silent" then return L["no answer"] end
        return tostring(v)
    end
    for _, kind in ipairs(Compat.HARDWARE_KINDS) do
        local raw = out.raw[kind]
        GuildOS:Print(string.format("  " .. L["%s: from a key press %s, from a timer %s. Needs a key press: %s."],
            labels[kind], word(raw.click), word(raw.timer), answer(Compat.NeedsHardware(kind))))
    end
    -- The second channel line from the same key press: whether the recruitment ad's round posts every channel on
    -- one click or one channel per key press (Recruitment:PostsPerClick).
    GuildOS:Print("  " .. string.format(L["A second channel line from the same key press: %s. The recruitment ad posts %s."],
        word(out.raw.channelTwice.click),
        (GuildOS.Recruitment and GuildOS.Recruitment:PostsPerClick() == 1) and L["one channel per key press"]
            or L["every channel on one click"]))
    local tb = out.tabard
    GuildOS:Print("  " .. string.format(L["Tabard: %s (GetGuildTabardInfo %s, GetGuildLogoInfo %s, SetLargeGuildTabardTextures %s, masks %s)."],
        tostring(tb.source), answer(tb.GetGuildTabardInfo), answer(tb.GetGuildLogoInfo),
        answer(tb.SetLargeGuildTabardTextures), answer(tb.SetMask)))
    if run.unreadable then GuildOS:Print("  " .. L["Some answers were unreadable here (chat lockdown)."]) end
    GuildOS:Print(L["Saved in GuildOSDB.probeInvite. Type /reload to write it to disk."])
    return out
end
