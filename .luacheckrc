-- Luacheck configuration for Guild OS WoW Addon

std = "lua51"
max_line_length = false

-- Globals that the addon WRITES to
globals = {
    -- Addon tables
    "GuildOS",
    "GuildOSDB",
    -- GuildOS Lite (issue #480): its SavedVariable, which Initialize points GuildOSDB at; what Lite/Gate.lua keeps of
    -- the full addon's inbox while Lite yields; the database copy (Lite/Done.lua), read by tools/lite-boot.lua.
    "GuildOSLiteDB",
    "GuildOSLite_Gate",
    "GuildOSLite_Migrate",
    "GuildOSLite_Status",   -- /gos lite from the full addon while Lite rests (Lite/Done.lua)
    -- Written by the companion into Inbox.lua and read once at login.
    -- specs/009-a-volta-para-o-jogo/spec.md in guildos-web.
    "GuildOSInbox",
    "GuildOSInboxAck",  -- the companion writes it beside the inbox; CompanionImport reads it

    -- Slash commands
    "SlashCmdList",
    "SLASH_GUILDOS1",
    "SLASH_GUILDOS2",

    -- No Blizzard function is ever written here (#538): ToggleGuildFrame is hooked with hooksecurefunc and read below.

    -- Implicit globals defined across files (functions shared between modules)
    "CreateRosterRow",
    "UpdateRosterRow",
    "ShowRowTooltip",
    "CreateDetailFrame",
    "PopulateDetail",
    "CreateSectionHeader",
    "CreateGearRow",
    "CreateProfessionRow",
    "CreateScoreSection",
    "CreateAttunementRow",

    -- Tables written to
    "UISpecialFrames",

    -- Key binding labels (Bindings.xml)
    "BINDING_HEADER_GUILDOS",
    "BINDING_NAME_GUILDOS_TOGGLE",
    "BINDING_NAME_GUILDOS_SEARCH",
}

-- Globals that the addon READS (WoW environment)
read_globals = {
    -- WoW API: the guild's event log, called only from Core/Compat.lua and read by Core/Probe.lua
    "QueryGuildEventLog", "GetNumGuildEvents", "GetGuildEventInfo",
    -- WoW API: the guild bank (issue #380), called only from Core/Compat.lua
    "C_GuildBank", "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemInfo", "GetGuildBankItemLink",
    "QueryGuildBankTab", "QueryGuildBankLog", "GetGuildBankMoney", "GetNumGuildBankTransactions",
    "GetGuildBankTransaction", "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction",
    "PickupGuildBankItem", "SplitGuildBankItem", "GetCurrentGuildBankTab", "SetCurrentGuildBankTab",
    "MAX_GUILDBANK_TABS", "CursorHasItem", "ClearCursor", "GuildBankFrame", "ChatEdit_InsertLink", "GetCursorInfo",
    -- The auction house and vendors (#766, Core/CompatAuction.lua)
    "C_AuctionHouse", "C_MerchantFrame", "AuctionHouseFrame", "AuctionFrame", "IsUsingLegacyAuctionClient",
    "CanSendAuctionQuery", "QueryAuctionItems", "SortAuctionClearSort", "SortAuctionSetSort", "GetNumAuctionItems",
    "GetAuctionItemInfo", "GetAuctionItemLink", "PlaceAuctionBid", "ERR_AUCTION_BID_PLACED",
    "GetMerchantNumItems", "GetMerchantItemInfo", "GetMerchantItemID", "GetMerchantItemLink", "GetMerchantItemMaxStack",
    "BuyMerchantItem",
    "AutoStoreGuildBankItem", "DepositGuildBankMoney", "GetMoney", "MerchantFrame", "Auctionator", "TSM_API",
    -- WoW API: Frames & UI
    "CreateFrame",
    "CreateColor",
    "PixelUtil",
    "UIParent",
    "GameTooltip",
    "GameFontNormal",
    "GameFontNormalSmall",
    "GameFontHighlight",
    "GameFontHighlightSmall",
    "GameFontNormalLarge",
    "ChatFontNormal",
    "BackdropTemplateMixin",
    "STANDARD_TEXT_FONT",
    "QuestTitleFont",
    "DEFAULT_CHAT_FRAME",
    -- Not UIFrameFadeIn / UIFrameFadeOut: they taint the game's shared fade list (#538); UI:FadeIn instead.

    -- WoW API: C_ namespaces
    "C_Timer",
    "C_Texture",        -- atlas lookups for the interface styles (#122)
    "C_ChatInfo",
    "C_GuildInfo",
    "C_AddOnProfiler",  -- the game's addon CPU meter, read by Compat.AddOnCPU (#324)
    "C_Map",
    "C_AddOns",           -- whether another addon is loaded (Compat.IsAddOnLoaded, #449 OpenMap)
    "C_SuperTrack",       -- the map pin the player follows (Compat.SetUserWaypoint, campfires)
    "UiMapPoint",         -- a map point for C_Map.SetUserWaypoint (Compat.SetUserWaypoint)
    "C_QuestLog",
    "Chat_ShouldColorChatByClass", "GetChatTimestampFormat",
    "C_Item",        -- Compat wrappers, preferred over the old globals (issue #10)
    "C_Spell",
    "C_UnitAuras",
    "C_PlayerInfo",
    -- Retail's Mythic+, the Great Vault and the week it counts (issue #187).
    "C_MythicPlus",
    "C_ChallengeMode",
    "C_WeeklyRewards",
    "C_DateAndTime",                         -- also the seconds to the reset, a self-test's (guildos-web#199)
    "C_Calendar",                            -- the game's own calendar, in Compat only (guildos-web specs/075, #263)
    "GetWeaponEnchantInfo",                  -- my weapon's temporary enchant (the consumable check, #187)

    -- WoW API: Unit functions
    "UnitName",
    "UnitFullName",
    "UnitIsUnit",
    "UnitClass", "UnitPosition",
    "UnitLevel",
    "UnitRace",
    "UnitSex",
    "UnitFactionGroup",
    "UnitGUID",
    "UnitIsDeadOrGhost", "UnitIsFeignDeath",
    "UnitHealthMax",
    "UnitPowerMax",
    "UnitStat",
    "UnitExists",
    "UnitIsPlayer",
    "UnitPlayerControlled",
    "UnitIsConnected",
    "UnitBuff",

    -- WoW API: Guild functions
    "IsInGuild",
    "CanGuildInvite",
    "GuildInvite",
    "GetGuildInfo",
    "GetGuildRosterInfo",
    "GetNumGuildMembers",
    "GetGuildRosterMOTD",
    "GuildRoster",         -- nil in TBC Classic; guarded in Compat.lua
    "SetGuildTabardTextures",

    -- WoW API: Inventory & Items
    "GetInventoryItemLink",
    "GetInventoryItemTexture",
    "GetInventoryItemQuality",
    "GetItemInfo",
    "GetItemInfoInstant", "GetItemIcon",
    "GetItemCount",
    "GetSpellInfo",
    "GetSpellTexture",
    "GetItemQualityColor",
    "GetAverageItemLevel",

    -- WoW API: Skills & Professions
    "GetNumSkillLines",
    "GetSkillLineInfo",

    -- WoW API: Quest & Reputation
    "GetQuestLogTitle",
    "GetNumQuestLogEntries",
    "GetQuestTagInfo",
    "GetQuestLogIndexByID",
    "IsQuestFlaggedCompleted",
    "GetFactionInfoByID",

    -- WoW API: Chat & Communication
    "SendChatMessage",
    "SendAddonMessage",
    "RegisterAddonMessagePrefix",
    "GetChannelName",
    "GetChannelList",
    "JoinChannelByName",
    "LeaveChannelByName",
    "EnumerateServerChannels",
    "ChannelUnban",
    "ChatFrame_AddMessageEventFilter",
    "ChatFrame_RemoveMessageEventFilter",
    -- The allied guilds' /g drawn as a line of /g (issue #344).
    "ChatFrame_ContainsMessageGroup",
    "IsIgnored", "GetNumIgnores", "GetIgnoreName",
    "CHAT_GUILD_GET",
    "CHAT_TIMESTAMP_FORMAT",
    "BetterDate",
    "NUM_CHAT_WINDOWS",
    -- The alliance's hidden channel and the /g it carries (issue #348).
    "JoinTemporaryChannel",
    "SwapChatChannelByLocalID",
    "ChatFrame_RemoveChannel",
    "GetChatWindowChannels",
    "ChatFrame1EditBox",
    "ChatEdit_ParseText",
    "ChatFrame_MessageEventHandler",
    "ChatFrameUtil",
    "ChatFrame_SendTell",

    -- WoW API: Social & Group
    "InviteUnit",
    "InviteByName",
    "UninviteUnit",
    "TargetUnit",
    "InspectUnit",
    "NotifyInspect",
    "CanInspect",
    "InspectFrame", "UnitGroupRolesAssigned",   -- UI/ScoreTip.lua (#756)
    "GetNumTalentTabs",
    "GetTalentTabInfo",
    "GetNumTalents",
    "GetTalentInfo",
    "SendWho",

    -- /who lookups
    "SetWhoToUI",
    "C_FriendList",
    "C_NameUtil",      -- WoW: Forever: the surname separator in a /who filter (issue #71)
    "WHO_TAG_EXACT",
    "WhoFrame",         -- Blizzard's Who lists: Anniversary's and Forever's
    "LFGWhoListFrame",

    -- WoW API: Guild management
    "IsGuildLeader",
    "GetCVar",          -- ActionButtonUseKeyDown, for the bulk actions' secure button (#420)
    "C_CVar",
    "CanGuildRemove",
    "CanGuildPromote",
    "CanGuildDemote",
    "CanEditMOTD",
    "CanEditGuildInfo",
    "CHAT_FRAMES",              -- the chat windows by name, the temporary ones too (#431)
    "FCF_OpenTemporaryWindow",  -- a whisper popped out: its chat box is hooked too (#431)
    "FCF_IsChatWindowIndexActive",  -- whether a chat window is open: Ellesmere Chat shows only those (#540)
    "FCF_OpenNewWindow",  -- a chat window named for the family or alliance chat (#618)
    "GetChatWindowInfo",  -- a chat window's name, on the chat route button (#618)
    "GuildPromote",
    "GuildDemote",
    "GuildUninvite",
    "GuildSetMOTD",
    "SetGuildInfoText",
    "GetGuildInfoText",
    "GetGuildRosterLastOnline",
    "GuildControlGetNumRanks",
    "GuildControlGetRankName",
    "GuildControlGetRankFlags",

    -- WoW API: Dropdown menus. None: UIDropDownMenu_* / ToggleDropDownMenu / CloseDropDownMenus taint the game's
    -- shared menu lists (#538); Compat.ShowMenu (MenuUtil or UI:ShowContextMenu) instead. tools/taint-guard.lua.

    -- WoW Global strings
    "WHISPER_MESSAGE",
    "PARTY_INVITE",
    "INSPECT",
    "GUILD_PROMOTE",
    "GUILD_DEMOTE",
    "GUILD_UNINVITE",
    "WHO",
    "CANCEL", "OKAY", "CLOSE",
    "YES",
    "NO",

    -- WoW API: Miscellaneous
    "GetLocale",
    "GetBuildInfo",                          -- client detection (Compat.lua, ADR-0014)
    "WOW_PROJECT_ID",
    "WOW_PROJECT_BURNING_CRUSADE_CLASSIC",   -- absent on clients without TBC Classic
    "WOW_PROJECT_MAINLINE",                  -- retail's project id (ADR-0026)
    "issecretvalue",
    "C_TradeSkillUI",
    "C_Club",
    -- WoW: Forever: the look, read in the barber's chair (issue #37).
    "C_BarberShop",
    -- WoW: Forever: the talent tree, read node by node (issue #41).
    "C_ClassTalents",
    "C_Traits",
    "Constants",
    "C_SpecializationInfo",                  -- retail's spec (ADR-0026)
    "GetSpecializationInfoForSpecID",
    "C_PaperDollInfo",                       -- retail: an inspected average item level (issue #184)
    "C_Transmog",                            -- the appearance a slot shows (issue #201)
    -- Retail: the character sheet's ratings (Compat.SecondaryStats, issue #184).
    "GetCritChance", "GetRangedCritChance", "GetSpellCritChance", "GetHaste", "GetMasteryEffect",
    "GetCombatRatingBonus", "GetVersatilityBonus", "CR_VERSATILITY_DAMAGE_DONE",
    "GetProfessions",
    "GetProfessionInfo",
    "IsPlayerSpell",
    "TooltipDataProcessor",
    "TooltipUtil",                           -- the retail tooltip; absent on Anniversary (Compat.lua, issue #19)
    "C_GameRules",                           -- /guildos probe (Core/Probe.lua, ADR-0015)
    "C_Secrets",
    "C_RestrictedActions",
    "GetNormalizedRealmName",
    "GetCurrentRegion",                      -- the companion payload's region on retail (issue #182)
    "GetAutoCompleteRealms",                 -- retail: the realms a guild can invite from (guild finder, specs/071)
    "FACTION_HORDE",                         -- the client's own words for the two factions
    "FACTION_ALLIANCE",
    "GetGuildLogoInfo",                      -- the guild tabard's colours and emblem (issue #213)
    -- The officer action queue's binding and the crest's tabard (#449).
    "GetBindingKey", "GetBindingText", "SetBindingClick", "SaveBindings", "GetCurrentBindingSet",
    "SetOverrideBindingClick", "ClearOverrideBindings",
    "SetLargeGuildTabardTextures", "SetSmallGuildTabardTextures", "GetGuildTabardFileNames",
    "GetGuildTabardFiles",                   -- and its six files, where the border's style is (issue #213)
    "C_XMLUtil",
    "GetRealmName",
    "GetPlayerInfoByGUID",
    "GetClassInfo",
    "Minimap",
    "GetCursorPosition",
    "GetTime",
    "debugprofilestop", -- the client's milliseconds, for GuildOS.Perf (#324)
    "GetServerTime",
    "GetCurrentKeyBoardFocus",
    "IsLoggedIn",
    "ReloadUI",
    "InCombatLockdown", "CheckInteractDistance",
    "UnitAffectingCombat",
    "PlaySound",
    "hooksecurefunc",
    "securecallfunction",
    "debugstack",          -- start-up isolation keeps the stack (Core.lua RunStartup)
    "geterrorhandler",     -- and hands it to the client's handler in debug mode
    "StaticPopup_Visible", "StaticPopup_Hide",   -- only Compat.HideChannelPasswordBox, for a hidden channel of ours (#564)

    -- WoW API: Instance & Raid
    "GetInstanceInfo",
    "IsInInstance",
    "GetZoneText",       -- Call to Arms: where the caller is (#108)
    "GetSubZoneText",
    "GetFramerate",
    "GetNumGroupMembers",
    "GetRealZoneText",     -- an instance's name by map id (issue #341)
    "GetFileIDFromPath",   -- whether the client has a texture file (issue #341)
    "IsInGroup",
    "IsInRaid",
    "ConvertToRaid",       -- a party for a raid-sized group (issue #378; Compat only)
    "DoReadyCheck",        -- the leader panel's ready check (issue #378; Compat only)
    "C_InstanceEncounter",
    "IsEncounterInProgress",                 -- the deprecated spelling, as a fallback in Compat
    "UnitIsGroupLeader",
    "UnitIsGroupAssistant",
    "GetRaidRosterInfo",
    "SetRaidSubgroup",     -- a raid member into a group (Compat only, issue #400)
    "SwapRaidSubgroup",    -- two raid members trade groups (Compat only, issue #400)
    "InitiateRolePoll",    -- Raid Tools' role check (Compat only, #449)
    "SetRaidTarget",       -- Raid Tools' marks (Compat only, #449)
    "CombatLogGetCurrentEventInfo",

    -- WoW API: Loot
    "IsMasterLooter",
    "GetLootMethod",
    "GetNumLootItems",
    "GetLootSlotInfo",
    "GetLootSlotLink",
    "GetLootSourceInfo",    -- a loot slot's source GUID (Compat only, the boss's drops)
    "GiveMasterLoot",
    "GetMasterLootCandidate",
    "GetLootRollItemLink",  -- native group loot roll API
    "RandomRoll",           -- /roll command API
    "RANDOM_ROLL_RESULT",   -- localized roll result string (for pattern building)

    -- WoW API: Containers & Trade
    "C_Container",
    "GetContainerNumSlots",
    "GetContainerItemInfo",
    "GetContainerItemLink",                        -- legacy bag item link API
    "UseContainerItem",
    "ContainerFrameItemButton_OnModifiedClick",    -- bag button modifier-click handler
    "GetUnitName",
    "TradeFrameRecipientNameText",

    -- WoW API: the Encounter Journal (retail wishlist, issue #185; Core/Compat.lua only)
    "EJ_SelectInstance",
    "EJ_SelectEncounter",
    "EJ_GetNumLoot",
    "EJ_GetLootFilter",
    "EJ_SetLootFilter",
    "EJ_GetEncounterInfo",
    "EJ_GetInstanceInfo",
    "C_EncounterJournal",
    "EncounterJournal",

    -- WoW API: trading a personal item (retail loot council, issue #185; Core/Compat.lua only)
    "C_TooltipInfo",
    "GetTradePlayerItemLink",
    -- Craft orders (issue #389; Core/Compat.lua only, but the Anniversary scan reads the reagents)
    "GetTradeTargetItemLink", "ClickTradeButton", "SetTradeMoney", "NUM_TOTAL_EQUIPPED_BAG_SLOTS",
    "NUM_BAG_SLOTS", "PickupContainerItem", "SplitContainerItem", "ATTACHMENTS_MAX_SEND", "GetSendMailItem",
    "ClickSendMailItemButton", "SendMailFrame", "MailFrameTab_OnClick", "MailFrameTab2", "SendMailNameEditBox",
    "SendMailSubjectEditBox", "SendMailRadioButton_OnClick", "SendMail", "GetInboxHeaderInfo", "TakeInboxItem", "AutoLootMailItem", "GetTradeSkillNumMade", "SendMailMoney", "MoneyInputFrame_SetCopper", "MailFrame",
    "TradeFrame", "InitiateTrade", "LootFrame", "IsControlKeyDown", "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink",
    "LE_GAME_ERR_TRADE_COMPLETE",
    "ERR_TRADE_COMPLETE",

    -- WoW API: Party
    "C_PartyInfo",

    -- WoW API: Tradeskills & Crafting
    "GetTradeSkillLine",
    "GetNumTradeSkills",
    "GetTradeSkillInfo",
    "GetTradeSkillItemLink",
    "GetTradeSkillRecipeLink",
    "GetCraftDisplaySkillLine",
    "GetNumCrafts",
    "GetCraftInfo",
    "GetCraftItemLink",
    "GetCraftSpellLink",

    -- WoW API: Scroll frames
    "FauxScrollFrame_Update",
    "FauxScrollFrame_GetOffset",
    "FauxScrollFrame_OnVerticalScroll",
    "FauxScrollFrame_SetOffset",

    -- WoW API: Frame management
    "GuildFrame",
    "CommunitiesFrame",   -- modern (LoD) guild/communities UI; we attach a "Guild OS" button
    "FriendsFrame",
    "WorldMapFrame",      -- the live guild map (#449): our own pins on its canvas, through Compat
    "CreateVector2D",     -- C_Map's world conversions take a vector (Compat.MapToWorld)
    "GetPlayerFacing",    -- a rotating minimap's dots (Compat.PlayerFacing)
    "IsIndoors",          -- the minimap's indoor scale (Compat.MinimapView)
    "ToggleWorldMap",     -- open the world map (loads Blizzard_WorldMap on demand)
    "ShowUIPanel",
    "HideUIPanel",
    "ToggleGuildFrame",   -- hooked with hooksecurefunc and called; never written (#538)
    "InterfaceOptionsFrame_OpenToCategory",
    "ChatFrame_OpenChat",

    -- WoW Global constants & tables
    "SOUNDKIT",
    "CLASS_ICON_TCOORDS",
    "LOCALIZED_CLASS_NAMES_MALE",
    "FACTION_BAR_COLORS",
    "RAID_CLASS_COLORS",
    "ERR_CHAT_PLAYER_NOT_FOUND_S",
    "ERR_GUILD_INVITE_S",

    -- Guild notes
    "GuildRosterSetPublicNote",
    "CanEditPublicNote",
    "CanViewOfficerNote",
    "GuildRosterSetOfficerNote",   -- issue #429
    "CanEditOfficerNote",

    -- The chat frame's raid-icon words ({skull}, {star}…, localized), issue #64
    "ICON_TAG_LIST",
    -- Guild system messages
    "ERR_GUILD_JOIN_S",
    "ERR_GUILD_LEAVE_S",
    "ERR_GUILD_REMOVE_SS",
    "ERR_GUILD_PROMOTE_SSS",
    "ERR_GUILD_DEMOTE_SSS",

    -- WoW Lua aliases (not in std lua51)
    "Ambiguate",
    "strsplit",
    "strtrim",
    "strlower",
    "strjoin",
    "tinsert",
    "tremove",
    "wipe",
    "date",
    "time",
    "format",
    "floor",
    "ceil",
    "min",
    "max",
    "abs",
    "random",
    "tContains",
    "CopyTable",

    -- WoW API: Key modifiers
    "IsAltKeyDown",
    "IsShiftKeyDown",
    "GameTooltip_ShowCompareItem",   -- shift-hover compares an item (#543)
    "HandleModifiedItemClick",
    "SetItemRef",

    -- Tooltip frames
    "GameTooltipTemplate",
    "ItemRefTooltip",
    -- The game's link handlers: Guild OS's own chat links (Compat.AddonLinks)
    "LinkUtil",
    "LinkTypes",
    "ShoppingTooltip1",
    "ShoppingTooltip2",

    -- Libraries
    "LibStub",
    "ChatThrottleLib",
    "Enum",          -- Enum.SendAddonMessageResult (Compat.lua, issue #10)

    -- UI / alerts
    "RaidNotice_AddMessage",
    "RaidWarningFrame",
    "ChatTypeInfo",
}

-- Third-party libraries — skip
exclude_files = {
    "Libs/**",
    ".claude/**",   -- agent worktrees, local only
    "Data/ProfCatalogForever.lua",  -- generated data (tools/prof_catalog.py)
    -- Host-side harnesses. They run under lua5.1 outside the game and their whole
    -- job is to define the WoW API themselves, so every stub reads to luacheck as
    -- writing a read-only global. Linting them against the addon's own config was
    -- 42 warnings, a non-zero exit, and a red lint job that has blocked every
    -- release since 7 August.
    "tools/**",
}

-- Ignore unused self and shadowing of self (common in WoW callbacks/event handlers)
ignore = {
    "212/self",  -- unused argument self
    "431/self",  -- shadowing upvalue self
    "432/self",  -- shadowing upvalue argument self
}
