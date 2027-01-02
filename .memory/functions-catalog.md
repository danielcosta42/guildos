# GuildOS — Complete Function Catalog

## Config.lua — GuildOS.Config (NEW — Phase 1)

| Symbol | Description |
|---|---|
| `GuildOS.Config.ADDON_NAME` | "GuildOS" |
| `GuildOS.Config.VERSION` | mirrors GuildOS.VERSION ("1.0.0") |
| `GuildOS.Config.COMM_VERSION` | mirrors GuildOS.COMM_VERSION (1) |
| `GuildOS.Config.PREFIX` | mirrors GuildOS.PREFIX ("GuildOS") |
| `GuildOS.Config.CHUNK_SIZE` | 230 — max bytes per addon message chunk |
| `GuildOS.Config.BROADCAST_THROTTLE` | 5 — min seconds between broadcasts |
| `GuildOS.Config.SYNC_TICKER_INTERVAL` | 300 — periodic sync interval (s) |
| `GuildOS.Config.INIT_REQUEST_DELAY` | 8 — seconds before requesting guild data |
| `GuildOS.Config.CHUNK_DELAY` | 0.1 — seconds between consecutive chunks |
| `GuildOS.Config.CHUNK_TIMEOUT` | 30 — seconds before discarding incomplete chunk set |
| `GuildOS.Config.MSG_TYPES` | Full inventory: 11 canonical + 5 legacy types |
| `GuildOS.Config.DOMAINS` | 10 sync domain name constants |
| `GuildOS.Config.EVENTS` | 11 internal EventBus event names |
| `GuildOS.Config.LIMITS` | Table: LOOT_HISTORY_MAX(500), STALE_PROFESSION_THRESHOLD(86400), etc. |
| `GuildOS.Config.DB_SCHEMA_VERSION` | 2 — matches GuildOSDB._dbVersion |

---

## Locale.lua — Localization

| Symbol | Description |
|---|---|
| `GuildOS.L` | Translation table. `L["English key"]` → localized string for the active client locale, or the English key itself if untranslated (metatable `__index` returns the key). Loaded right after Config.lua. |
| `GuildOS.Locale` | Active client locale string from `GetLocale()` (e.g. "enUS", "ptBR", "deDE"). |

Locale data files: `Locales/enUS.lua` (master/stub — English is implicit via metatable), `Locales/ptBR.lua`, `Locales/esES.lua` (esES+esMX), `Locales/deDE.lua`, `Locales/frFR.lua`. Each non-English file early-returns unless `GetLocale()` matches, then assigns `L["English key"] = "translation"`. Keys are the canonical English strings used directly in source.

---

## v0.4.0 — Commercial polish

| Function | Description |
|---|---|
| `GuildOS.Logger.Debug/Info/Warn(msg)` | Structured logger; Debug gated by `GuildOS.Logger.debug` (toggle via `/guildos debug`) |
| `GuildOS:SafeCall(fn, ...)` | pcall wrapper; captures errors to `GuildOS.State.errors` ring (view via `/guildos errors`) |
| `GuildOS:WholeRoster()` | The guild roster's names, or nil while it is not the whole guild (not loaded, or a row the client did not answer): what acts on "not on the roster" asks here (issue #203) |
| `GuildOS:DropDeparted()` | On every roster update: drops the member row, first-seen, professions, recipes and wishlist of whoever left the guild (issue #203); history and officer records stay |
| `GuildOS:ShowOnboarding()` / `:MaybeShowOnboarding()` | First-run welcome wizard (once; `settings.onboarded`) |
| Slash: `/guildos minimap | debug | errors` | Toggle minimap button / debug / dump errors |

Branding: user-facing text says "Guild OS" and the commands are `/guildos` and `/gos`; the old name, its global alias, saved variable, comm prefix and slash commands are gone (#120).

---

## v0.54 — Forever skin (#13)

| Symbol | Description |
|---|---|
| `GuildOS.Colors.<token>` | Handoff tokens: `bg`, `panel`, `popup`, `well`, `line`, `lineHi`, `text`, `textSoft`, `label`, `labelDim`, `disabled`, `gold`, `onGold`, `ok`, `danger`, `info`, `epic`. Legacy keys (`silver`, `accent`, `border`…) are copies of the token that plays their role (ADR-0013) |
| `GuildOS.Fonts` | Files `sans`, `sansMedium`, `sansStrong`, `mono`, `monoStrong`; roles `wordmark`, `windowTitle`, `sectionTitle`, `body`, `memberName`, `itemName`, `button`, `caption`, `tableNum`, `colHeader`, `metricValue`, `countdown`, `badge` as `{ file, size }`; `normal` aliases `sans`, `number` aliases `mono` |
| `GuildOS:ChipLabel(text, maxBytes)` | A removable chip's label: the text cut to `maxBytes` (14) on a character boundary (`SanitizeUserText`), `..` only when something was cut, then `  x` (issue #59) |
| `UI:SetChipText(btn, text, width)` | Sets a chip's label from `ChipLabel`, shortening it until it fits `width` in the font drawing it, and keeps the chip at `width` (issue #59) |
| `GuildOS:ApplyFont(fontString, size, role)` | Sets a font: a role wins, else IBM Plex Sans (clamped to 11px; a mono role to 10px); never outlined; falls back to `STANDARD_TEXT_FONT` only when `SetFont` returns false. With `GuildOSDB.font == "game"` (account-wide, Settings > General, issue #57) every text uses `STANDARD_TEXT_FONT` at the same size |
| `GuildOS.UI:SetButtonVariant(btn, variant)` | Switches a `CreateButton` button to `"primary"` (flat gold fill, `goldHover`/`goldActive`), `"secondary"` (default), `"ghost"` (mono 11, underlined label) or `"danger"`; returns the button |
| `GuildOS.UI:CreateMetricChip(parent, value, caption, size)` | Metric chip: 1px gold rule across the top, mono 24 value, `label` caption; `chip:SetValue(text)` |
| `GuildOS.UI:_ButtonState(btn, state)` | Internal: paints `"rest"`, `"hover"`, `"pressed"` or `"disabled"` for the button's variant, in the same frame |

Removed: `GuildOS.ACCENT_PRESETS`, `GuildOS:ApplyTheme()`.

---

## v0.55 — One window (#14)

| Symbol | Description |
|---|---|
| `UI:IsFeatureAbsent(def)` | Whether this client has no such feature at all: `tbc` outside Anniversary, `retail = false` on retail, `forever = false` on WoW: Forever (the consumable check, issue #187). `AllFeatures`, `IsFeatureAllowed` and `OpenWindow` ask it (ADR-0026, issue #177) |
| `UI:OpenWindow(id, sub, filter)` | The one opener: refuses an unknown id or a background module, then says not on this client / disabled / could not start / officer-only; shows the window, unfolds it when the saved fold says so, opens tab `id` (remembered), then `panel.SelectSub(sub, filter)`; true when the tab opened (ADR-0016) |
| `UI:ToggleMain()` | Shows or hides the window on the remembered tab |
| `UI:GetMainWindow()` | The window (`GuildOS.RosterFrame`, frame `GuildOSWindow`), created on first use; nil before the saved data loads |
| `UI:ApplyScale()` / `UI:OnFeatureToggled()` | Pushes `uiScale` onto the window / re-checks its tabs after a Settings toggle |
| `UI:ClampWindowRect(left, top, w, h, sw, sh)` | Pure: a saved rectangle pulled onto a screen of sw × sh, between 320×28 and the screen's size |
| `UI:SaveWindowGeometry(frame)` / `UI:RestoreWindowGeometry(frame)` | `settings.window.left/top/w/h`; restore clamps, or 1000×620 centred (capped to the scaled screen) when nothing is saved |
| `window:SetActiveTab(key, byUser)` | Opens a tab, building its panel the first time (one that raised stays refused); `byUser` remembers it |
| `window:UpdateTabVisibility()` | Re-checks every tab with `UI:IsFeatureAllowed`; falls back to Now when the open tab is gone |
| `window:LayoutTabs(width)` | Places the tabs that fit (`UI:FitTabs`) and folds the rest into "»n", or shows the selector in the watch band |
| `window:LayoutFooter(width)` | Footer actions by priority through `UI:ResolveColumns`; the invite field only for who can invite |
| `window:Layout(width)` | Applies the band, measured on the content area (the width less its padding): title bar height, padding, rule or selector, the switch to Now and back, the bar |
| `window:ToggleCollapsed()` / `window:Settle()` | Folds to or restores from the 28px bar / after the grip, folds into or out of the bar band |
| `window:RefreshTitle()` | Guarded: guild and online count (a dash while the roster loads), sync time, and the bar's three numbers only in the bar band |
| `UI.LADDER` / `UI.LADDER_HYSTERESIS` / `UI:ResolveBand(width, current)` | The handoff §6 bands (full, wide, medium, compact, narrow, watch, bar) and the band for a width, which moves only 16px past a line |
| `UI:FitTabs(widths, available, gap, moreW, active)` | Pure: the tab indices that fit beside "»n" and how many fold; the active tab always stays |
| `UI:CreateTab(parent, text, width, sub)` / `UI:StyleSubTabBar(bar)` | `sub = true` draws the 1px sub-tab rule / puts a sub-tab bar on `panel`; a tab grows to its label like a button (issue #28) |
| `UI.Agora:NextRaid()` / `Agora.Clock(dt)` / `Agora.Short(dt)` | The next future RAID (or kindless) calendar event; "4:12:38" or "2d 4h"; "4h12" |
| `UI.Agora:NeedsMe()` | `{ text, urgent, id, sub, filter }` items, urgent first, only for screens the player can open; an unanswered raid carries its time as the calendar's filter |
| `UI.Agora:Activity(limit)` | The last 48 hours, newest first, at most 12: roster log (with the member when exactly one saved member has that name), loot (with the member), milestones, raids tracked (at their end); `{ ts, text, id, sub, key }` |
| `UI.Agora:OnlineCount()` / `RosterLoading()` / `LastSync()` / `BarText()` | Members online; in a guild with the roster not in yet; newest member sync; "online · time to raid · pending", with dashes for the counts while the roster loads |
| `GuildOS:CreateNowPanel(panel, win)` | Builds Now: the live column, and the home cards beside it from 780px. Fetches on show, every tenth tick of its 1s clock and on roster updates; a resize only repaints |
| `panel.SelectSub(key, filter)` / `subPanel.ApplyFilter(value)` | Deep links: every panel with sub-tabs exposes `SelectSub`; the Guild tab hands `filter` to a sub-panel's `ApplyFilter`, and the calendar's selects the day of a timestamp |

Removed: `UI.Hub`, `UI:CreateWindow`, `UI:ToggleWindow`, `UI:IsWindowOpen`, `UI:GetWindow`, `UI:CloseAllWindows`, `UI:RaiseWindow`, `GuildOS:ToggleExpanded`, `GuildOS.CreateRosterFrame`; the registry's `hub`, `w`, `h`, `minW`, `minH`, `resizable` and `icon`.

---

## v0.56 — Member keys without a realm (#8)

| Symbol | Description |
|---|---|
| `GuildOS:GetClientRealm()` | The client's realm for keys: `GetRealmName()`, else `GetNormalizedRealmName()`, else nil ("" counts as nothing); on retail the normalized one first, spaces and hyphens removed (ADR-0026) |
| `GuildOS:KeyOfRosterName(full)` | The key of a guild roster line's name: "Bob-Gallywix" with its own realm, "Bob" on this client's; through `GetPlayerKey`, so normalized on retail. The core picker and the retail officer check use it (ADR-0026) |
| `GuildOS:GuildRealm()` | The realm a guild is from: on retail its home realm (`GetGuildInfo`'s fourth answer, else this character's), normalized; elsewhere `GetRealmName()`. The guild's database key and the companion payload's `guildKey`/`realm` (ADR-0026, issue #182) |
| `GuildOS:RealmBound()` | Whether a realm is part of who somebody is: true on Anniversary and retail (connected realms), false on Forever; true with no `GuildOS.Client`. The one test the key rules and the start-up rekeys read (ADR-0026) |
| `GuildOS:GetPlayerKey(name, realm)` | The one member-key rule: an empty realm counts as absent and the client's fills it; with a realm "Name-Realm", without one the name alone (ADR-0018). On WoW: Forever the passed realm is ignored and the client's always used, since a guild's clients answer different realm names (issue #95) Retail keeps the caller's realm, normalized (ADR-0026). |
| `GuildOS:RekeyMembersToThisRealm()` | Forever only, at `DataCollector:Initialize`: moves `db.members` records keyed with another client's realm to this client's key; the newer `lastUpdate` wins (a tie keeps the one already there) and the older one's fields fill the winner's gaps (issue #95) |
| `PugInspector:Classify(name, srcs)` | Builds its table key with `GetPlayerKey` when the name or the sources give a realm, else the bare name (issue #95). On retail the ban, the guild membership (`srcs.guildKeys`, whole keys) and the ex-member check (`_LastRosterAction`, whole keys) go by that key, so a namesake on another connected realm is somebody else; `_GroupMembers` keeps a party member's realm and skips a secret raid name (issue #184) |
| `BanList:_NormalizeKey(name)` / `_Find(name, store)` / `_Who(name)` | A ban's key: the name alone, lower case, on Forever and Anniversary; on retail the whole key (`KeyOfRosterName`, lower case; a name without a realm is this realm's). `_Find` (behind `Get` and `IsBanned`) takes a standing ban under the whole key, else a standing one filed under the name alone before issue #184 (holds on every realm, also once the whole key's is lifted), else the whole key's entry. `_Who` is how a ban names somebody and how a name from the game (whisper, join, tooltip) is looked up: with its realm on retail (issue #184) |
| `BanList:Add(name, reason, durationSec, note, group)` / `AddGroup(keys, reason, days, note)` / `StillInGuild(members, meKey)` | (#426) A ban with the officer's `note` (never sent: `BanList.OnTheWire`, kept only on its writer's client) and the `group` mark "(group of X)" (synced; old clients keep it unread); a whole alt group with one term and one note; the banned still on the roster (the "Remove all" queue) |
| `BanList:List()` / `RemoveKey(key)` / `Remove(name)` / `_RemovalKey(name)` | `List` returns copies of the standing bans, each with the `key` it is filed under; the ban list's x lifts that row with `RemoveKey`. `Remove` (`/gos unban`) lifts `_RemovalKey`: on retail a name with a realm is that key, a bare one the standing ban by name alone first, else this realm's. Both return false and write nothing when no ban stands at the key, and `/gos unban` then says "No ban to lift for %s." (issue #184). `_Find` skips a whole key's ban that ran out, as one lifted |
| `RecruitScanner:Addr(cand)` | Who a /who candidate is to the scanner: on retail the whole name /who gave (`cand.full`), elsewhere the name alone. The selection, the row's label and the whisper's target use it; cooldowns and replies are keyed by `KeyOfRosterName` on retail; `WhisperSelected` checks the ban again at the click (issue #184) |
| `RosterLog:_NormShort(name)` | Who a log event is about: the short name; on retail the whole key, so officers on different realms file one event under one id (issue #184) |
| `MemberHistory:Stints(key)` / `Ranks(key)` / `JoinedAt(key)` / `TenureDays(key, now)` / `LastLeft(key)` / `IsFormer(key)` | The member history's API (issue #425, ADR-0039): passages `{joinAt, joinEst, leftAt, leftEst, how, by}` and rank changes `{at, from, to, by, est}`, oldest first (read only; `{}` for nobody); the current passage's start and whether it is only when GuildOS saw it; calendar days over every passage and how many |
| `MemberHistory:Describe(name, key)` / `StintLine(st)` / `Warn` / `Say` | "Ana was a member: 03/02/2025 to 10/06/2025 (127 days), removed by Bob." (several passages: the count and the days in all); `Warn`/`Say` print it to an officer only. Used by `BanList:HoldInvite`, the whisper alert, RosterLog's join line, PugInspector, MemberDetail |
| `MemberHistory.DaysBetween(a, b, dateFn)` / `DayNumber(y, m, d)` | Pure: calendar days on the client's dates (zone, summer time, year turn) |
| `MemberHistory.ApplyJoin/ApplyLeave/ApplyRank/EnsureOpen/Cap/Diff/LevelWanted/ValidRecord` | Pure merge rules and the roster diff on a given store; `Scan()` (via `Schedule()`, at most every 60 s) runs them on an officer's client; `OnSync`/`Backfill` carry records over `audit`/`hist` |
| `Exporter:LogData()` / `FormerData()` | Datasets `log` and `former` (officers only, `officer = true` in `DATASETS`; `Build` answers nil, "officer" elsewhere), English headers |
| `GuildOS:LocalMemberKey(key)` | A member key another client built, as this client keys it: on Forever rebuilt from its name with this client's realm (`ally:` keys left alone); elsewhere unchanged (issue #97) |
| `GuildOS:LocalizeMemberTable(t, merge)` | `t` rekeyed with `LocalMemberKey`; `merge(held, incoming)` settles two records for one member and only sees two tables; a record beats a non-record, and with no merge the first record stays (issue #97) |
| `GuildOS:LocalizeStoredMemberTables()` | Forever only, at `DataCollector:Initialize`, once per database (`db.storedKeysLocalized` holds the realm it ran for), each table its own `SafeCall` step: rekeys stored attendance (not the old flat format), sessions' players and snapshots, officer notes, trials, raiders, alt links (a self-link dropped), DKP standings (summed, starting points once) and core rosters and sign-ups (issue #97) |

Every hand-built member key now goes through the rule: CommSystem's own-message check, `/gos trial` and `/gos note`,
RaidTracker snapshots, the consumable check, the export's `guildKey`, LootMaster's context, awards, rolls and DKP
charge, the wishlist and received broadcasts. `tools/member-keys.lua` scans the TOC's files, so a new `.. "-" ..`
join, `"%s-%s"` format or literal realm fallback fails the test.

---

## v0.57 — Compat core loop (#10)

| Symbol | Description |
|---|---|
| `Compat.GetItemInfo(item)` | `C_Item.GetItemInfo`, else `GetItemInfo`; every return passed through; nothing when neither exists |
| `Compat.GetSpellInfo(spell)` / `Compat.GetSpellTexture(spell)` | `C_Spell` (its table mapped to the global's order: name, rank, icon, castTime, minRange, maxRange, spellID), else the globals |
| `Compat.UnitBuff(unit, index)` | `C_UnitAuras.GetBuffDataByIndex` mapped to `UnitBuff`'s order (spellId tenth), else `UnitBuff` |
| `Compat.GetContainerNumSlots` / `GetContainerItemLink` / `GetContainerItemInfo` / `UseContainerItem` | `C_Container`, else the old globals; 0 slots with neither; item info is always the namespaced table |
| `Compat.GetNumTalentTabs(isInspect)` / `GetNumTalents` / `GetTalentInfo` | The talent globals; the counts return `nil, "no-api"` when the client has none |
| `Compat.InviteUnit(name)` | Group invite: `C_PartyInfo.InviteUnit`, else `InviteUnit`, else `InviteByName`; nothing on a client with none (issue #43) |
| `Compat.GetItemQualityColor(quality)` / `Compat.GetItemCount(item, includeBank)` | `C_Item`'s, else the old global's; white / 0 with neither (issue #43) |
| `Compat.PopupEditBox(dialog)` | A dialog's edit box (`editBox` on GuildOS's own, #315); on a game popup: `GetEditBox()` / `EditBox` on WoW: Forever, `editBox` on Anniversary (issue #49) |
| `Compat.TraitTreeNodes()` | WoW: Forever's talent tree: `{ {x = posX, points = ranksPurchased}, ... }` for the active config; `nil, "no-api"` with no trait API, `nil, "no-config"` before talents load (issue #41) |
| `Compat.SpecOf(unit)` | Retail: a unit's spec as `specID, name, role` (`"TANK"`, `"HEALER"`, `"DAMAGER"`), localized by the client; `"player"` read directly, any other unit from its inspect. Nil before there is one or when the client keeps it secret (ADR-0026) |
| `Compat.ItemLevel(link, base)` | An item's level as worn: `C_Item.GetDetailedItemLevelInfo` on retail, `base` (GetItemInfo's) everywhere else (ADR-0026) |
| `Compat.IsWeapon(item)` | Whether an item id is a weapon (`GetItemInfoInstant`'s class 2), no cache needed; nil when the client cannot say. A retail off hand needs an enchant only as one (issue #177) |
| `Compat.Region()` | The client's region as guildos.me writes it, from `GetCurrentRegion()`: `"us"`, `"kr"`, `"eu"` or `"tw"`; nil (and the number) for any other answer (issue #182) |
| `Compat.SecondsUntilWeeklyReset()` | The client's own count of the seconds to its region's weekly reset (`C_DateAndTime.GetSecondsUntilWeeklyReset`); nil without the call or when secret. Only RaidTracker's self-test reads it (guildos-web#199) |
| `Compat.SpecName(id)` | A retail spec's name in the reader's language from its id (`GetSpecializationInfoForSpecID`); nil when the client cannot say or keeps it secret (issue #177) |
| `Compat.AverageItemLevel()` | Retail: my equipped average as the game shows it, floored; nil elsewhere, where the addon averages its own slots (ADR-0026) |
| `Compat.InspectItemLevel(unit)` | Retail: an inspected unit's equipped average (`C_PaperDollInfo.GetInspectItemLevel`), floored, after INSPECT_READY; nil elsewhere, before the inspect has the gear, or when secret (issue #184) |
| `Compat.Transmog(slotId)` | Forever and retail: the applied transmog of one of my slots (`C_Transmog.GetSlotVisualInfo`), as its source id, or `true` when the transmog hides the slot; nil with no transmog, on Anniversary, for a slot a transmog cannot change, on an error or a secret (issue #201) |
| `Compat.PrimaryStat()` | Retail: my spec's primary stat as UnitStat numbers it (1, 2 or 4), from `GetSpecializationInfo`'s sixth return; nil elsewhere or before a spec (issue #184) |
| `Compat.SecondaryStats()` | Retail: `{ crit, haste, mastery, versatility }` in percent, two decimals: crit as the character sheet takes it (best of melee, ranged and the weakest spell school), versatility's damage rating plus its bonus; a rating the client cannot give or keeps secret is left out; nil elsewhere (issue #184) |
| `Compat.GetNumSkillLines()` / `GetSkillLineInfo(i)` | The skill-line globals; the count returns `nil, "no-api"` when the client has none |
| `Compat.SendAddonMessage(prefix, text, channel, target, prio, queueName)` | Through ChatThrottleLib (BULK by default), acting on the result: a lockdown holds it and every later send until combat ends, the zone changes or a 2-second poll finds it lifted (200 at most, oldest dropped); a channel throttle retries after 1, 2, 4 and 8 s; any other failure, or a message the client would refuse (prefix over 16 bytes, text over 255, no channel, unknown priority), is recorded once per reason and dropped (ADR-0019) |
| `Compat.SendAddonMessageNow(prefix, text, channel, target, onSent)` | Sent at once past ChatThrottleLib's queue with the same results, and an AddonMessageThrottle (which ChatThrottleLib would have re-queued) retried after 1, 2, 4 and 8 s: loot messages, whose roll timers start at send. `onSent`, optional, runs once the message has really gone out (never while held or retried, never for one dropped): the loot council's `/roll` (issue #185) |
| `Compat.FlushHeldMessages()` | Sends what a lockdown held, in order and one at a time under pcall (one that raises is recorded, the rest still go); while it lasts, each is held again |
| `Compat.ChannelHidesRaidIcons(name, number)` | Does the server show this channel without raid icons (ChatChannels DisableRaidIcons → the chat event's `suppressRaidIcons`)? On WoW: Forever General 1, Trade 2, LocalDefense 22, Services 42, TradeLocal 46, by zone channel id from `C_ChatInfo.GetChannelInfoFromIdentifier` (name, else the number as a string, as Blizzard's own UI looks it up); on Anniversary no channel (issue #64) |
| `Compat.SetWhoToUI(toApi)` / `Compat.WhoExact(name)` | `/who` on both clients: `C_FriendList.SetWhoToUi` (lower-case i, its real name everywhere) first; `WhoExact` builds each client's own exact filter: `WHO_TAG_EXACT .. C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator(name)` on Forever, `WHO_TAG_EXACT .. name` on Anniversary, else `n-"Name"`. Giving the flag back leaves it on while Blizzard's Who list is open (issue #71) |
| `Compat.NeedsClick()` | True on WoW: Forever, where the game drops a chat line, a guild invite or a `/who` an addon starts from a timer or an event; such actions wait for a click there (issue #61) |
| `Compat.PlayerName()` | My own name as the roster and addon-message senders write it: on a client with surnames (`GuildOS.Client.has.surnames`, WoW: Forever) `UnitFullName("player")`'s first name and surname joined with a space, else `UnitName("player")`; a missing, empty or secret surname falls back too. Every own-name read goes through it (issue #26) |
| `Compat.IsPlayer(unit)` | Whether a group unit is me by `UnitIsUnit(unit, "player")`, never by name; a secret comparison is false (issue #26) |
| `DataCollector:CollectProfessions()` | nil without a skill-line API, so `professions` is left out of the record, the broadcast and the export |
| `SpecChecker:CollectOwnSpec()` | `nil, "no-api"` without any talent API (neither tabs nor trait trees): the saved spec is removed and no re-collect is waited for. On Forever it reads the trait tree instead (issue #41) |
| `DataCollector:CollectMyData()` / `GetBroadcastData()` / `StoreReceivedData(key, data)` | A field left out because its API is missing is named in `absent`; the broadcast carries it, and a receiver drops the `spec` or `professions` it held for that member |
| `tools/compat-guard.lua` | CI lint step: exits 1 naming each file:line that reaches a version-sensitive API outside `Core/Compat.lua` (a call, an existence check, a concatenation, `_G.Name`, a quoted string index on a plain name on the same line, a namespace, ChatThrottleLib or `_G` alias, a single-name `Compat` alias, `getfenv`, a sender on anything but Compat), or a TOC file missing on disk (Probe and ChehulNet exempt); it reads names, not expressions |

Removed: `Compat.NewTimer`.

---

## Commands.lua — what a command and a button share (#142)

| Function | Description |
|---|---|
| `GuildOS:CollectMyDataNow()` | `/gos scan` and Settings → About "Collect my data" |
| `GuildOS:MergeRaidSessions()` | `/gos mergeraids` and Raids → Audit → Sync "Merge duplicate sessions" |
| `GuildOS:ShowErrors()` | `/gos errors` and "View Errors" (About, Officer): start-up problems, then the recent ones |
| `GuildOS:LootMasterStatus()` | `/gos lm` and the Loot tab's status line: one line, nil without LootMaster |
| `GuildOS:ShowWebString()` | `/gos web` and the Web tab's "Show the paste text": the popup, or how to turn the companion on |
| `GuildOS:EraseGuildData()` | `/gos reset` and About → "Erase guild data" (behind a confirmation): this guild's GuildOSDB entry, then a reload |
| `Mentions:PrintLog()` | `/gos mentions` and Settings → Mentions "Recent mentions": the last 15 mentions to chat |
| `GuildOS:PopupOn(kind)` / `GuildOS:SetPopupOn(kind, on)` | (Core/Utils.lua, #539, ADR-0053) this character's join/leave/alt popup switch; off drops that kind's queued popups |
| `GuildOS:RecruitQuietInInstances()` / `SetRecruitQuietInInstances(on)` / `RecruitPopupQuietNow()` | (Core/Utils.lua) this character's switch, on by default, kept with the popup switches (`recruitQuiet`): the recruitment send popup (officer timer, member auto recruit) is not queued, nor drawn, while `Compat.InstanceState()` says inside; a member's skipped tick is not counted toward the cap |
| `GuildOS:PopupsCommand(args)` | `/gos popups` and Settings → Profile → Popups: list or set the switches |

## Core.lua — GuildOS global

| Function | Description |
|---|---|
| `GuildOS:Initialize()` | Bootstrap: registers addon message prefix, prints version |
| `GuildOS:ResolveGuildDB()` | Resolves/creates per-guild SavedVariables DB; migrates flat structure |
| `GuildOS:OnLogin()` | Handles PLAYER_LOGIN, retries guild DB resolution up to 5 times |
| `GuildOS:IsOnGuildDB()` | True while the character is in the guild whose db is loaded (the db is resolved at login only); recruitment writes, sends and popups check it, so nothing reaches the guildless db or another guild's (#150) |
| `GuildOS:InitModules()` | Reads the companion's inbox first (`CompanionImport:ReadInbox`, #146), then starts every module from the `MODULE_START` list (then `OFFICER_START` once the guild rank is known, asked every 5s up to a minute, after which it gives up as the `OfficerModules` start-up problem, counted in the login line and listed in `/guildos errors`; issue #79), each isolated; respects enable flags |
| `GuildOS:StartModule(entry)` | Starts one start-list entry (`{ name, feature, ui, method, after }`); skipped (not failed) when not loaded or switched off |
| `GuildOS:RunStartup(name, entry, fn, ...)` | xpcall one start-up step; on failure records `State.startup.failed[name]` (stack in `State.startup.stacks[name]`), marks `entry.feature` / `entry.ui` as failed, and hands the error to `geterrorhandler()` in debug mode |
| `GuildOS:ListStartupProblems()` | Sorted lines for every start-up failure and missing capability; `/guildos errors` prints them before the capped error ring |
| `GuildOS:FeatureStartFailed(id)` | Module name whose failed start-up took feature `id` down, or nil; the window refuses to open |
| `GuildOS:RecordMissing(what)` | Records, once per session, an event or tooltip script this client lacks (`State.missing`) |
| `GuildOS:ReportStartup()` | One localized chat line when start-up had failures or misses; silent otherwise |
| `GuildOS:RecordError(msg)` | Pushes a message into the `/guildos errors` ring (shared by SafeCall and start-up) |
| `GuildOS:OnEnterWorld(isInitialLogin, isReloadingUi)` | Collects/broadcasts data on initial login or reload only |
| `GuildOS:OnGuildRosterUpdate()` | GUILD_ROSTER_UPDATE / PLAYER_GUILD_UPDATE: through `Coalesce("roster", ROSTER_GAP)` (5 s), the passes over the whole roster (RecordFirstSeen, DropDeparted, TrialTracker:ScanRoster) and the roster frame; counted and timed in `GuildOS.Perf` (issue #324) |
| `GuildOS:Coalesce(name, gap, fn)` | Runs `fn` now, or when `name` ran under `gap` s ago holds it and runs the last `fn` handed once at the window's end; nothing then if nothing came. True when it ran now. Session state in `State.coalesce` (ADR-0031) |
| `GuildOS.Perf:Start()` / `:Stop(label, t0, bytes)` / `:Count(label)` | Calls, ms (from `debugprofilestop`, absent off the game: then only counts), worst ms and bytes per label in `State.perf` since login or the last reset (issue #324) |
| `GuildOS.Perf:Lines()` / `:Print()` / `:Reset()` | What `/gos perf` and Audit > Sync show: the game's profiler (`Compat.AddOnCPU`) or a line saying the client has none, then every label by time spent; `/gos perf reset` and the Audit button zero it |
| `GuildOS:HookGuildFrame()` | `hooksecurefunc` on ToggleGuildFrame (never replaced: replacing taints the social frame). After Blizzard's toggle: its frame came up and Guild OS is closed → hide it (HideUIPanel) and open Guild OS; came up while Guild OS is open → hide it and close Guild OS (the key's second press, issue #66); went down → close Guild OS too. `_suppressGuildHijack` (OpenBlizzardGuildUI) skips it |
| `GuildOS:ToggleRoster()` | Opens or closes the Guild OS window (`UI:ToggleMain`); guildless, opens the recruitment finder instead |
| `GuildOS:IsFrontDoorShown()` / `GuildOS:HideFrontDoor()` | Whether the window is on screen / closes it; the guild-frame hook mirrors Blizzard's open and close onto them |
| `GuildOS:RefreshRosterUI()` | Refreshes the roster when the window is shown and the roster tab has been built |
| `GuildOS:Print(msg)` | Gold `[GuildOS]`-prefixed message to DEFAULT_CHAT_FRAME |
| `GuildOS:IsOfficer()` | true if local rank index ≤ officerMaxRank setting |
| `GuildOS:IsOfficerByName(fullName)` | Checks officer status by scanning guild roster |
| `GuildOS:SetOfficerMaxRank(n)` / `PublishOfficerMaxRank(justChanged)` / `OnOfficerMaxRankSync(env)` | The guild's officer threshold (issue #81): an officer's change is stamped (`settings.officerMaxRankAt`) and published on the `guildcfg` SyncService officer domain; officers re-send it on the 5-minute sync and when asked; a local change is stamped past the one held and goes out even when it demotes the sender; every client keeps the newest stamp (a real time, held to 5 min ahead of its clock; a tie goes to the lower threshold), a whole rank 0..9, sent by an officer over GUILD. `SetOfficerMaxRank` returns false and does nothing for a non-officer. A threshold set before #81 that is not the default is shared by the Settings button |
| `GuildOS:DetectOfficerMaxRank()` / `GameOfficerMaxRank()` / `IsOfficerMaxRankManual()` / `RunOfficerDetection()` / `UseGameOfficerRanks()` / `OnOfficerAutoSync(env, sender)` / `OnOfficerResetSync(env)` / `ScheduleOfficerDetection()` | Officers from the game (#464): the highest rank from 0, without a gap, whose flags read officer chat (nil when the client cannot tell). Only the Guild Master's client publishes the reading, on guildcfg `offauto` with `top` (never `max`, never on `officers`, so 2.7 drops it); receivers take it from rank 0 only, newest wins; other clients use their own reading until the GM's arrives and never send it. Everything on `officers` is hand-set and beats the reading (hand-set vs hand-set newest wins, as 2.7). `offreset` (an officer's "Use the game's officer chat permission") voids hand-set thresholds stamped before it. `officerMaxRank` always holds the threshold in force; `officerMaxRankAuto` marks it as the game's. One timer per window after GUILD_ROSTER_UPDATE / GUILD_RANKS_UPDATE (60 s settle, then 30 s), out of combat; a GM whose client cannot read the flags is told once |
| `GuildOS:LinkAlt(altKey, mainKey)` | Links alt to main (officer only): plans the view with `_PlanLink` (the alt's own alts follow it; nil when main is an alt) and writes it through `AltSync:Commit` (#424) |
| `GuildOS:UnlinkAlt(altKey)` | Unlinks the alt (officer only): a tombstone through `AltSync:Commit` (#424) |
| `GuildOS:UnlinkGroup(mainKey)` | Unlinks every alt of `mainKey` in one commit (officer only); returns how many (#426) |
| `GuildOS:GetLinkedChars(playerKey)` | Returns all keys in the same alt/main account group |
| `GuildOS:DeepCopy(orig)` | Recursively deep-copies a table |
| `GuildOS:GetClassColor(class)` | Returns r,g,b for a WoW class token |
| `GuildOS:GetClassColorHex(class)` | Returns 6-char hex string for a class color |
| `GuildOS:ColorText(text, r, g, b)` | Wraps text in WoW `\|cff...` color escape |
| `GuildOS:FormatItemLevel(ilvl)` | Quality-color-coded item level string |
| `GuildOS:GetPlayerKey(name, realm)` | "Name-Realm", byte for byte as in 0.53.0; the name alone when neither the caller nor `GuildOS:GetClientRealm()` has a realm (nil or ""); nil for no name (ADR-0018) Retail keeps the caller's realm, normalized (ADR-0026). |
| `GuildOS:RosterKey(name)` | The roster frame's key for somebody on the roster (roster name, its realm or the player's), the shown name and the roster's whole name; nil when nobody has that name (issue #49) |
| `GuildOS:SplitNameAndText(rest)` | `<name> <text>` from a slash command: a Forever two-word name when it is exactly somebody's roster name, else the first word; nil when the whole text is exactly a roster name, with or without realm (issue #49) |
| `GuildOS:TimeAgo(timestamp)` | Returns "Xm ago / Xh ago / Xd ago" string |
| `GuildOS:HookChatInvite()` | Alt+Click player names → guild invite via SetItemRef hook |
| `GuildOS:GetStaleProfessions()` | Returns primary professions with recipe scan age > 24h |
| `GuildOS:CheckProfessionFreshness()` | Shows reminder banner if professions have stale recipe data |
| `GuildOS:ShowProfessionReminder(staleProfessions)` | Creates and fades-in profession sync reminder banner |
| `GuildOS:CheckAndDismissProfessionReminder()` | Fades-out reminder when all profs are fresh |
| `GuildOS:DismissProfessionReminder()` | Immediately hides and clears the profession reminder banner |
| `GuildOS:ShowExportPopup(titleStr, text)` | Creates copyable text export popup |
| `GuildOS.Dialogs[name]` / `GuildOS:ShowDialog(name, textArg1, textArg2, data)` | Every confirmation and note box. Definitions keep StaticPopup's field names; the frame is GuildOS's own (`UI/Helpers.lua`) and returns with `data`, `data2`, `editBox`. **Never `StaticPopup_Show` / `StaticPopupDialogs`:** the game's popup frames are shared, an addon's dialog taints them, and WoW: Forever's gamepad UI is blocked from then on (#315; `tools/dialog.lua` fails on either name) |
| `Compat.ShowMenu(name, anchor, draw, x, y)` | The addon's own small menus (roster right-click, finder chips, raiders' ranks, family Send). `draw(add)` adds `{ text, title }`, `{ text, func }` or `{ text, func, checked = bool\|fn, radio, keepOpen }`. With `MenuUtil` (retail, WoW: Forever) a context menu of the game's Menu system; without it `UI:ShowContextMenu` (UI/Helpers.lua, frames of its own). Never the shared UIDropDownMenu lists, whose globals an addon's Initialize/ToggleDropDownMenu taints (#538; `tools/menu-taint.lua`, and `tools/taint-guard.lua` on every file) |
| `UI:ShowContextMenu(anchor, draw, x, y)` / `UI:FadeIn(frame, d)` | The addon's own context menu (Compat.ShowMenu's fallback) and fade-in (`UI:EnableFadeIn`), in place of UIDropDownMenu and the game's UIFrameFadeIn, which taint the game's shared menu and fade lists (#538). `tools/taint-guard.lua` fails on any file that calls the game's menu, fade or popup code, writes a Blizzard global through `_G` or sets a script on a Blizzard frame |
| `GuildOS:GetSetting(key)` | Config accessor — reads `GuildOS.db.settings[key]` (Rule 8) |
| `GuildOS:SetSetting(key, value)` | Config mutator — writes `GuildOS.db.settings[key]` (Rule 8) |
| `GuildOS:ShowsItemTooltipInfo(tooltip)` | Gate for the guild lines on item tooltips (crafters, wishlist, soft res): setting `itemTooltip` = `"always"` / `"shift"` / `"off"`; a clicked chat link (`ItemRefTooltip`) passes in shift mode |
| `GuildOS.Logger.Debug(msg)` | Structured log at DEBUG level (prints only when `GuildOS.Logger.debug == true`) |
| `GuildOS.Logger.Info(msg)` | Structured log at INFO level |
| `GuildOS.Logger.Warn(msg)` | Structured log at WARN level (always prints) |
| `GuildOS.Compat.RegisterAddonPrefix(prefix)` | `C_ChatInfo.RegisterAddonMessagePrefix`, else the legacy `RegisterAddonMessagePrefix` (Rule 4, #10) |
| `GuildOS.Compat.GuildRoster()` | Guards `C_GuildInfo.GuildRoster()` / `GuildRoster()` fallback (Rule 4) |
| `GuildOS.Compat.IsQuestComplete(questId)` | Guards `C_QuestLog.IsQuestFlaggedCompleted` / `IsQuestFlaggedCompleted` fallback (Rule 4) |
| `GuildOS.Compat.After(delay, fn)` | Guards `C_Timer.After` (Rule 4) |
| `GuildOS.Compat.NewTicker(interval, fn, iterations)` | Guards `C_Timer.NewTicker` (Rule 4) |
| `GuildOS.Compat.AddOnCPU(addon)` | The game's addon CPU meter (`C_AddOnProfiler`, retail 11.0.2 on): `{ recent, session, peak, all }` ms a frame, each possibly nil, or nil without the API or when it answers nothing; `C_AddOnProfiler` is a Compat-only namespace in `tools/compat-guard.lua` (issue #324) |
| `GuildOS.Compat.RegisterEvent(frame, event, expected)` | `RegisterEvent` that tolerates an event the client does not know; records the miss (`GuildOS:RecordMissing`) and returns false. `expected` marks an event only some clients ever had: recorded, but not a start-up problem (ADR-0012, ADR-0020) |
| `GuildOS.Compat.HookTooltip(tooltip, script, fn)` | `HookScript` where the tooltip has `script`, else one `TooltipDataProcessor.AddTooltipPostCall` per script and function, answering only for the tooltips that asked and never for a forbidden one; `fn(tooltip, data)` on both. Nil tooltip skipped silently, a client with neither path recorded (ADR-0012, ADR-0020) |
| `GuildOS.Compat.TooltipItem(tooltip)` / `TooltipSpell` / `TooltipUnit` | What the tooltip is showing: the frame's own `GetItem`/`GetSpell`/`GetUnit` first, then `TooltipUtil.GetDisplayed*`. Name and link, name and spell id, name and unit; the retail client adds a third return (ADR-0020) |
| `GuildOS.Compat.FindGuildRosterIndex(name, realm)` | Roster index for `Name` or `Name-Realm` (an exact `Name-Realm` wins; a short name only when unique), or nil and why: `"absent"` or `"ambiguous"` |
| `GuildOS.Compat.GetGuildPublicNote(name, realm)` | The member's public note, or nil and the same reason |
| `GuildOS.Compat.SetGuildPublicNote(name, text, realm)` | Writes a sanitized, 31-byte public note through `C_GuildInfo.SetNote(guid, note, true)`, falling back to `GuildRosterSetPublicNote(index, note)`; returns true, or false and why: `"no-permission"`, `"absent"`, `"ambiguous"`, `"no-guid"`, `"no-api"` (#5) |
| `GuildOS.NoteCommand:_Refused(sender, why)` | Tells the officer whose client tried a `!note` write why it did not happen (absent, ambiguous, no GUID, no API, permission lost before the write). The chat hook tells the member who typed a `!note` their character cannot apply, on their own client only |
| `GuildOS.NoteCommand:Set(name, realm, text)` | The roster's right-click "Add note" (#162): writes the public note at once (no jitter), logs it like a `!note`, says every refusal; an empty text clears it, `nil` clears nothing, an unchanged note is not rewritten. Returns true when the note reads as asked. `NoteCommand.NOTE_MAX` (31 bytes) sizes its box |
| `GuildOS.NoteCommand:Current(name, realm)` | The public note as it reads now, `""` when the roster cannot pin the name down — what the "Add note" box opens with |
| `GuildOS.Client` | Which client this is, read once at load: `version`, `build`, `date`, `interface`, `projectId` (diagnostics only), `isAnniversary` (TBC Classic project id and interface 20500–29999 together), `maxLevel` (the game's level cap: 70, or 60 on WoW: Forever; every "top level" check reads it, issue #53), `raidSizes` / `defaultRaidSize` (10/25/40 and 25, or 10/20/40 and 20 on Forever; the calendar's sizes and every size default, issues #89, #92) and `has.secrets` / `chatLockdown` / `tradeSkillUI` / `tooltipData` / `guildSetNote` (ADR-0014) |
| `GuildOS.Probe:Run()` | `/guildos probe`: records the build, project id, `GuildOS.Client`, game mode, the Secret Values APIs and whether they are enforced (`C_Secrets.HasSecretRestrictions`), chat lockdown and instance type, the first roster name, `GetNormalizedRealmName()` and `GetRealmName()`, one GUILD addon message on the `GuildOSProbe` prefix, and present or missing for every inventory API, template, tooltip script and event, into `GuildOSDB.probe` (overwritten each run). Refuses in combat; never raises (ADR-0015) |
| `GuildOS.Probe.APIS` / `TEMPLATES` / `SCRIPTS` / `EVENTS` | The inventory the probe checks; `tools/probe.lua` fails when the source registers an event missing from `EVENTS` |
| `GuildOS.Probe:PrintSummary(result)` | One-screen chat summary of a probe result |
| `GuildOS.Probe:RunChat()` / `FinishChat()` | `/guildos probe chat` (issue #75): two GUILD lines, one from the command (a key press) and one from a 1s timer; each is `echoed` when `CHAT_MSG_GUILD` brings it back (a secret echo sets `unreadable`). Six seconds later `needsClick` is measured (`true`, `false`, or `"unknown"` when the command's line did not come back, the timer's never went out, or its echo may have been unreadable) and printed next to `Compat.NeedsClick()`, with every block seen, into `GuildOSDB.probeChat`, with the full build (`version.build`) and the active `Enum.AddOnRestrictionType` names (or `"missing"`) at the start and as each line went. A timer's line never goes after the verdict; the verdict prints at most five blocks. Refuses in combat, outside a guild and while running |
| Probe's blocked-action frame | `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` (any addon) and `MACRO_ACTION_BLOCKED` / `FORBIDDEN` (addon `macro`): `RecordError("<event>: <addon> tried <function>")` for `/guildos errors`, once per event, addon and function a session, and every one into the running chat probe; secret names read as `?` (issue #75) |

---

## DataCollector.lua

| Function | Description |
|---|---|
| `DataCollector:Initialize()` | Registers PLAYER_EQUIPMENT_CHANGED, SKILL_LINES_CHANGED events |
| `DataCollector:CollectMyData()` | Collects name/realm/class/level/race/gear/professions/stats/spec |
| `DataCollector:CollectGear()` | Reads GetInventoryItemLink for all GuildOS.SlotIDs |
| `DataCollector:ParseItemLink(link)` | Parses enchantId and gem IDs from TBC item link |
| `DataCollector:GetEnchantName(enchantId)` | Tooltip-scans fake link to get green-text enchant name |
| `DataCollector:CalculateAvgIlvl(gear)` | Averages ilvl across all equipped gear slots |
| `DataCollector:CollectProfessions()` | Iterates GetSkillLineInfo, filters via PROF_LOOKUP |
| `DataCollector:IsProfession(name)` | Returns PROF_LOOKUP[name] ~= nil |
| `DataCollector:IsPrimaryProfession(name)` | Returns whether PROF_LOOKUP marks this as a primary profession |
| `DataCollector:GetCanonicalProfName(localizedName)` | Returns canonical English name from PROF_LOOKUP. That is what is stored and synced; every screen shows it as `L[name]` (issue #114), and `tools/locales.lua` counts each RegisterProf name, so a profession without a translation fails CI |
| `DataCollector:IsKnownProfession(name)` | Returns true if name is in PROF_LOOKUP |
| `DataCollector:IsGatheringProfession(name)` | Returns PROF_LOOKUP[name].isGathering |
| `DataCollector:CollectStats()` | Collects health/mana/STR/AGI/STA/INT/SPI via UnitStat; on retail health, the spec's primary stat (`primary` names it), stamina and `Compat.SecondaryStats`'s four ratings, never a fifth UnitStat (issue #184). The resistance scan in `CollectMyData` and its broadcast run only where `GuildOS.Resistances` exists (absent on retail) |
| `DataCollector:StoreReceivedData(playerKey, data)` | Merges received data with timestamp check; handles recipes separately |
| `DataCollector:GetBroadcastData()` | Returns clean copy (gear/prof/attunements/spec/recipes/addonVersion) for broadcast; on retail `mplus` and `vault` too (issue #187) |

---

## AttunementTracker.lua

| Function | Description |
|---|---|
| `AttunementTracker:Initialize()` | Registers QUEST_TURNED_IN event |
| `AttunementTracker:ScanAttunements()` | Scans ATTUNEMENTS quests via IsQuestFlaggedCompleted |
| `AttunementTracker:IsQuestComplete(questId)` | Checks C_QuestLog.IsQuestFlaggedCompleted with fallback |
| `AttunementTracker:GetEffectiveAttunements(playerKey)` | Returns attunements in canonical order (no alt propagation) |
| `AttunementTracker:GetAttunementSummary(playerKey)` | Returns compact color-coded "X/Y" summary string |

---

## CommSystem.lua

| Function | Description |
|---|---|
| `CommSystem:Initialize()` | Registers CHAT_MSG_ADDON, starts 5-min sync ticker |
| `CommSystem:SendMessage(msgType, data, target, priority, kind)` | Compress, encode, chunk, send; the compression timed in `GuildOS.Perf` as `guild sync out <kind or msgType>` (SyncService passes `SV <domain>`) |
| `CommSystem:SendRaw(msg, target, priority)` | Sends one sync message through `Compat.SendAddonMessage`: guild at BULK or the given priority, whisper at NORMAL (ADR-0019), its target noted first (`GuildOS:NoteWhisper`, issue #326) |
| `CommSystem:OnMessageReceived(msg, _, sender)` | Reassembles chunks, decompresses, routes by MSG_TYPE |
| `CommSystem:BroadcastMyData()` | Throttled (5s) broadcast of local player data |
| `CommSystem:HandleBroadcast(sender, data)` | Deserializes and stores received player data |
| `CommSystem:RequestAllData(now)` | Sends REQUEST "ALL" to guild, "NOW" from a /gos sync (`FullSync`) |
| `CommSystem:HandleRequest(_sender, data)` | One answer per window: at once when the last was `ANSWER_GAP` (120 s) ago, `NOW_GAP` (15 s) for a NOW; else held and answered once at the window's end, a NOW bringing it forward (`State.comm.answeredAt` / `answerDue`, ADR-0031, issue #324) |
| `CommSystem:_Answer()` | The answer itself (staggered 0-3 s): own data, and an officer's alt links, trials, raid data, guild settings, raider roster and backfills; members also their recruitment relay, LFG, engagement and map position |
| `CommSystem:HandleResponse(sender, data)` | Delegates to HandleBroadcast |
| `CommSystem:HandlePing(sender)` | Responds with PONG + version |
| `CommSystem:HandleVersionCheck(_sender, data)` | Prints notice on version mismatch |
| `CommSystem:BroadcastAltLinks()` | Officers: `AltSync:LegacyView` as "AL" with a mark old clients ignore, only while `LegacyHeard()` (a client ≤ `LEGACY_ALT_MAX` heard within `LEGACY_WINDOW`) (#424) |
| `CommSystem:_BackfillMarks(force)` | `MemberMarks:Backfill` on a sync answer at most once per `MARKS_BACKFILL_GAP` (#429) |
| `CommSystem:FullSync()` | Full staggered sync of all data types |

---

## RecruitmentSystem.lua

| Function | Description |
|---|---|
| `Recruitment:Initialize()` | Officer stage: first drops a member popup ticker started while the rank was unknown (issue #79), then sets up DB defaults, hooks events, resumes if enabled |
| `Recruitment:CanUseRecruitment()` | Checks rank index ≤ minRankIndex or CanGuildInvite() |
| `Recruitment:StartAutoRecruit()` | Creates ticker, shows first popup after 2s; refuses with the Recruitment module off (issue #84) |
| `Recruitment:_OfficerTick()` | One officer popup; with the module switched off it shows nothing and keeps the ticker, so the next tick after the module is back shows one (issue #84) |
| `Recruitment:StopAutoRecruit()` | Cancels ticker, hides popup |
| `Recruitment:MemberMayPost()` / `IsParticipating()` / `CyclePostMaxRank()` | A member is asked to post the guild's ad only on the db of the guild they are in (`GuildOS:IsOnGuildDB()`: never the account's `_noguild-<realm>` db, which `ResolveGuildDB` clears of any guild's ad, nor another guild's after a change mid-session), within the rank the officers chose (`recruitment.postMaxRank`, moved by `CyclePostMaxRank` through member ranks only, sent in RI as `maxRank` with `false` for every rank, so a pre-#150 relay that leaves it out keeps the limit of the same ad), and after saying they help: participation is opt-in (`recruitParticipate == true`). `ShowSendPopup`, `ApplyIncoming` and the `BroadcastStatus` mirror check the db the same way (#150) |
| `Recruitment:Toggle()` | Toggles enabled state |
| `Recruitment:CreatePopupFrame()` | Creates click-to-send popup with glow, icon, dismiss button |
| `Recruitment:ShowSendPopup()` | Shows popup; auto-hides after 30s |
| `Recruitment:OnGuildLine(msg, author)` / `WatchJoin(name)` / `WelcomeHandled(name, by)` / `OnWelcomeSent(data, sender)` / `MentionsName(text, name)` / `ClickDelay(place)` | Welcome dedupe (ADR-0050): a /g line naming a member who joined within `WELCOME_WATCH` s (whole or first name, accents folded), or `WELCOME_SENT` ("WS") from any guildmate, marks them welcomed and closes this client's popup; the click popup waits 2–8 s (`ClickDelay`). Never sends anything |
| `Recruitment.RosterAway(status)` / `SelfAway()` / `_WelcomeFallback(name, place)` | ADR-0059: an AFK/DND officer is out of the election's count and waits `AWAY_DELAY`; a claim with no welcome in /g for `WELCOME_FALLBACK` s brings the next officer's popup |
| `Recruitment:DoSendRecruitmentMessage()` | Sends to configured channels via SendChatMessage |
| `Recruitment:HookChatInvite()` | No-op (dropdown hooks removed to avoid taint) |
| `Recruitment:HandleCommand(args)` | Routes `/gos recruit` subcommands; with no `db.recruitment` (a member whose officers never started recruitment) it says so instead of raising (issue #59) |
| `Recruitment:SetAutoInviteKeyword(cfg, word)` / `SetAutoInviteMinLevel(cfg, n)` / `SetAutoInviteClass(cfg, class, on)` / `SetAutoInviteFallback(cfg, mode)` | The auto-invite settings' one door, for `/gos autoinvite` and Recruitment > Recruiting: a keyword is one lowercase word (≤ 20), a level 0..`Client.maxLevel`, a class only one in `CLASSES` (`IsClass`; `_DropUnknownClasses` clears typos the old command stored, at `Initialize`), the fallback `skip`/`invite`. Return what they stored, or nil/false (issue #59) |
| `Recruitment:_StripRaidIcons(msg)` | The recruitment post's copy for a channel where `Compat.ChannelHidesRaidIcons` drops `{rt1}`..`{rt8}` and `ICON_TAG_LIST` words (a code between words leaves a space); a channel left empty is skipped, and if that leaves nothing posted it says so (issue #64) |
| `Recruitment:QueueWelcome(name)` / `SendPendingWelcome()` / `DismissPendingWelcome()` | WoW: Forever (`Compat.NeedsClick`): the welcome waits in `ShowWelcomePopup` and the officer's click sends one line for everyone waiting (issue #61) |
| `Recruitment:QueueInvite(name, full)` / `InviteNext()` / `SkipNext()` | WoW: Forever: a keyword whisper's invite waits in `ShowInvitePopup`, keeping the whisper's own name (`full`, what an Alt-click's link invites with). Invite acts on the one shown only: banned since queued → dropped with a note, on cooldown → dropped, else `_InviteNow(name, full)`. Skip marks the cooldown. No `/who` filter there (issue #61) |
| `RecruitScanner:WhisperSelected(names)` / `WhisperNext()` / `PendingWhispers()` | On Forever the batch's first whisper goes out in the confirm click and the rest wait in `_whisperQueue`, one per click on "Whisper next"; a name goes on cooldown when it is actually whispered; `Scan()` drops an unfinished batch. Anniversary keeps the 1.5s timed whispers (issue #61) |
| `Recruitment:AddChannel(list, name)` / `RemoveChannel(list, name)` | Recruitment channels, listed once whatever the case; used by `/gos recruit channel` and the Channels row (issue #59) |
| `Recruitment:PresetChannels()` / `ChannelName(name)` / `HasChannel(list, name)` | Trade, LookingForGroup and GuildRecruitment (Anniversary only) as this client names them, from the game's ChatChannels table per language (`Recruitment.CHANNELS`; Forever esES LFG is BuscarGrupo). `ChannelName` turns a preset named in any language into this client's name, at post time, so an English default or an officer's channels from another language still post; Add/Remove/Has compare through it, and a channel saved in two languages is posted to once (issue #112). LookingForGroup goes by its name, zone channels by their shortcut (they differ only on Forever ruRU); on Forever GuildRecruitment is not a preset. A `retail` sub-table holds what only retail names: the Italian client's Commercio and CercaGruppo (issue #184) |
| `Recruitment:RegisterWelcomeEvent()` | Initialises roster snapshot, creates CHAT_MSG_SYSTEM frame — delegates to DetectGuildJoin/HandleGuildJoin (Rule 10) |
| `Recruitment:DetectGuildJoin(msg)` | Pure pattern match: returns new member name from system message, or nil |
| `Recruitment:HandleGuildJoin(newMember)` | All welcome business logic: dedup, delay, WELCOME_CLAIM comm, SendChatMessage (Rule 10) |

---

## WishlistSystem.lua

| Function | Description |
|---|---|
| `Wishlist:Initialize()` | DB setup, data migration, rebuilds index, hooks tooltips |
| `Wishlist:RebuildItemIndex()` | Builds itemId→{wishers} index from guildWishlists |
| `Wishlist:GetItemInterest(itemId)` | Returns itemIndex[itemId] entries |
| `Wishlist:GetItemName(itemId)` | Returns `ItemFacts`'s name (GetItemInfo, else the journal's on retail) or "Item #N" |
| `Wishlist:GetItemQuality(itemId)` | Returns GetItemInfo quality or 1 |
| `Wishlist:GetMyList()` | Lazily creates and returns per-character wishlist table |
| `Wishlist:AddToWishlist(itemId, itemLink, isOffspec)` | Adds/updates item, broadcasts |
| `Wishlist:IsItemDelivered(itemId)` | Checks lootHistory for ML award of item to self; on retail any row of mine (personal loot, or an award recorded by trade, issue #185) |
| `Wishlist:RemoveFromWishlist(itemId)` | Removes item if not delivered, reorders, broadcasts |
| `Wishlist:ReorderWishlist(itemId, direction)` | Swaps item with neighbor, broadcasts |
| `Wishlist:BroadcastMyWishlist()` | Stores locally + sends "WL" comm message |
| `Wishlist:HandleWishlistBroadcast(sender, data)` | Stores incoming wishlist into guildWishlists |
| `Wishlist:HookTooltips()` | Hooks GameTooltip/ItemRefTooltip OnTooltipSetItem |
| `Wishlist:BroadcastLootPrios()` | Serializes and sends "LP" lootPrios |
| `Wishlist:HandleLootPriosBroadcast(sender, data)` | Stores incoming prios, rebuilds index |

---

## RaidTracker.lua

| Function | Description |
|---|---|
| `RaidTracker:Is25Man(instanceID)` | Returns true if instanceID is in RAID_25MAN table |
| `GuildOS:DateText(timestamp, rest)` | Day and month in the order the client's language writes them, then `rest` (" %H:%M", "/%Y"): every date on screen (#170) |
| `LootMaster:WholeRollerName(roller, name, surname)` | Forever: the whole name when a /roll line and a unit are one person, whichever side has the surname; nil if not (#48). Alone it hands out an item only when exactly one candidate matches |
| `RaidTracker:ReopenSession()` / `ResumeAtLogin(tries)` / `StartSnapshots()` | The night in progress lives in `raidTracker.openSession`: a /reload or a logout picks it back up within `OPEN_HOLD` on the same character, or ends it at its last snapshot (#170). `CheckZone` waits for this (`resuming`) |
| `RaidTracker:GetWeekNum(timestamp)` / `WeekStart(weekNum)` / `ResetOrigin()` | The lockout week a timestamp falls in, counted from this client's region's weekly reset; the moment a week starts; that region's origin. `RESET_ORIGIN` is the client's `Cfg_Regions.Raidorigin` (us Tuesday 15:00 UTC, eu Wednesday 04:00, kr and tw Wednesday 23:00), the region `Compat.Region()`'s, the Americas when the client does not say. Lockouts, attendance and the raids panel's week groups all ask it; the site's `resetWeek` is the same table (guildos-web#199) |
| `RaidTracker:_RegisterTests()` | `/gos selftest`'s `raidtracker.weekly_reset`: the table's next reset against `Compat.SecondsUntilWeeklyReset()`, within a minute; passes where the client has no such call (guildos-web#199) |
| `RaidTracker:LockoutKey(session)` | A session's lockout: `groupTag|instanceID_week`, plus `_d<difficulty>` on retail (Normal and Heroic in one week are two lockouts), the site's `lockoutKey`. The rebuild and both lockout counts use it (issue #182) |
| `RaidTracker:Initialize()` | DB setup, migration, registers zone/roster/encounter events |
| `RaidTracker:CheckZone()` | Manages session start/resume/end based on GetInstanceInfo |
| `RaidTracker:StartSession(instanceID)` | Creates currentRaid table, starts 5-min snapshot ticker |
| `RaidTracker:IsGuildRaid(session)` | Returns true if ≥50% players are on the guild roster (never db.members, audit R2) |
| `RaidTracker:RollUp(session)` / `MergeRolls(rolls)` / `CompactSession(session)` | A night's presence rolled up (`{ n, firstAt, lastAt, first, last, people = { [key] = { n, first, last, chits, offline, consumes } } }`), from its snapshots or the `roll` kept in their place; several as one; an ended session's snapshots replaced by their roll-up (audit R5). Attendance, the raids panel and CompanionExport read RollUp |
| `RaidTracker:NightScore(playerKey, roll, penalties)` | The one per-night score (audit R17): 100 less late, left early and dry; returns score, wasLate, leftEarly, noConsumes, hits, checks |
| `RaidTracker:PruneHistory(now)` | Compacts ended sessions, drops pug nights after 90 days and tombstones/merge notes after 180; the officers' broadcast sends 28 days of sessions, and HandleIncoming takes none older than 180 days (audit R5) |
| `RaidTracker:EndSession(away)` | Finalizes session, discards if <10min, saves. `away` (retail: `ElsewhereInGrace()`, asked before the grace timer is cleared, when the grace runs out or another raid begins) skips the `session_end` snapshot of a group that is not the session's (issue #183) |
| `RaidTracker:ElsewhereInGrace()` | Retail only: while the session waits out its grace, whether this client stands in another instance or the session's raid on another difficulty (Raid Finder after the guild's Heroic, a dungeon). The open world (the run-back) is not elsewhere. `TakeSnapshot`, `OnEncounterStart` and `OnEncounterEnd` return at once when it is, `EndSession` takes no last snapshot, and `LootTracker` records no loot (issue #183) |
| `RaidTracker:TakeSnapshot(reason)` | Captures raid roster with consume check into snapshots |
| `RaidTracker:CheckPlayerConsumes(unit, key)` | A snapshot's `hasConsumes`: `ConsumableChecker:RaidVerdict` (true, false, or on retail nil when unread), true without the checker (Forever). The score counts a snapshot not known to be without (`~= false`) as a hit, as CompanionExport's `chits` does (issue #187) |
| `RaidTracker:OnEncounterStart(encounterID, encounterName)` | Records encounter, guards duplicates |
| `RaidTracker:OnEncounterEnd(encounterID, encounterName, success)` | Updates encounter end/success |
| `RaidTracker:RecentKill()` | The session's last encounter when it is a kill that ended at most `BOSS_LOOT_WINDOW` (600 s) ago; nil otherwise. `LootMaster:ItemFacts` names its boss with it |
| `RaidTracker:OnLootOpened()` | LOOT_OPENED (not retail): the ids of what the boss's loot window holds (Uncommon+, awarded or not) kept on that kill as `enc.loot`, sorted union, max 40; another corpse (trash) or a bag's item adds nothing (ADR-0067) |
| `RaidTracker:GetCurrentGroup()` | Returns currentGroupTag string |
| `RaidTracker:Is25Man(instanceID, size, difficulty)` / `IsTracked(instanceID)` / `ProgLabel(text)` | Whether a night counts for progression: by id on Anniversary (`RAID_25MAN`), by the session's `size` (20 and up) on WoW: Forever, by its `difficulty` (14, 15, 16; none does not count) on retail (issue #182); whether a raid is tracked (RAID_INSTANCES on Anniversary, every raid on Forever); a "25-man" label as the game says it ("20+" on Forever, "N/H/M" with no size word on retail) (ADR-0024, issue #90, #177) |
| `RaidTracker:DifficultyLabel(session)` | Retail: a session's difficulty as "N", "H" or "M" (`RETAIL_TRACKED`); nil elsewhere. The raids panel shows it on each group, and a raid's difficulties are separate groups and never merge into one session; the raid sync carries `difficulty` (issue #177) |
| `RaidTracker:SetGroupTag(name)` | Sets group tag in memory and DB, and re-reads the loot rules (`LootMaster:LoadCfg`) (issue #99) |
| `RaidTracker:DetectCore(group, reason)` | After each snapshot inside the raid, until settled: the core whose roster covers `group` (`CoreManager:CoreForGroup`) becomes the active core and the session's, named in chat when it first appears or changes; `encounter_start` settles it; never in the grace period or on `session_end` (ADR-0023, issue #99) |
| `RaidTracker:PickCore(name)` | An officer's pick (CorePanel's Set Active): sets the active core. Inside a raid it also moves the session, settles detection and is kept in `db.raidTracker.corePick` for that character and instance while the raid goes on (refreshed by each snapshot, lapsing 30 min after the last; cleared by `EndSession`), so a /reload keeps it; on a run-back it waits in `gracePick` for the raid to resume; outside any raid it drops a kept pick (ADR-0023, issue #99) |
| `RaidTracker:SayPicked()` | Names in chat a core pick applied with no click right then: a pick kept across a /reload, or one made on the run-back (issue #99) |
| `CoreManager:CoreForGroup(players, instanceSize)` | Of the cores with at least 2 and at least half of a group on their roster (alts as their main): one whose raid size holds the raid first (the instance's size when it is one of the game's formats, else the group's), the smaller format of two that do, then the most of the group on it; untied; returns name, count, size; nil otherwise (ADR-0023, issues #99, #132) |
| `CoreManager:AddMember(key, info, core)` | Adds or updates a member on one core; a raider may be on several cores at once (issue #132); `info.src` is where the record came from ("discord"), and an edit keeps the one it had (#135) |
| `CoreManager.Slug(name)` | A core's name as the site's `slugOf` reduces it ("Núcleo Alfa!" → "nucleo-alfa"): how a game core is matched to a Discord core's tag (ADR-0025, issue #135) |
| `CoreManager:ImportFromSite(data, at)` | Imports a decoded GOSCORE1 into this guild: the core per tag (found, or made), its raidSize, Discord members in, Discord members who left out, an officer's own untouched; releases a core the Discord no longer sends; returns every core `{ name, added, removed, adopted, list, ... }` and the unlinked count, nil and whose it is for another guild's, or nothing and true when the guild already applied newer lists (`db.discordAt`) (ADR-0025, #138) |
| `CoreManager:ApplyDiscordChanges(core, add, remove, size, tag)` | A 0.73.0 officer's change to one core, or a release, from `core.roster`/`discord`: lands on the core holding `tag` here (picked as the import picks it), whatever the sender calls it, or gives the named core back (`false`); adds the site's members not on it, removes only `src = "discord"` keys, sets the size; returns added, removed (ADR-0025) |
| `CoreManager:SyncDiscordCore(core, list, size, tag, waiting)` | One Discord core's whole list into this game's core, for the import and for another officer's list (the caller asks whether it is newer): takes the tag, and its Discord people, from any other core; takes its size and `waiting`, adds who is missing, takes over an officer's entry for somebody the Discord has, removes the Discord's people it no longer has; returns added, removed, adopted (ADR-0025, #138) |
| `CoreManager:DiscordCatalog()` / `LinkDiscord(core, tag)` | The Discord cores the last import saw, by name; linking a game core of another name to one moves the tag and the Discord's people, as they are, from the core that held it, stamps `linkAt` (realm clock) and sends its list at once; needs no inbox; false for a core already another Discord core's, or when no core holds the tag and the inbox cannot make it (ADR-0025, #138) |
| `CoreManager:IsFromDiscord(core)` | Whether the Discord owns the core now (`discordTag`): the core panel then hides Rename, the raid format and the "x" on the Discord's members (ADR-0025) |
| `CoreManager:ImportInbox()` | From `Initialize`, once the guild's db is known: imports the inbox's GOSCORE1 unless older than the lists the guild applied, prints one line when something changed or, once, why the inbox was ignored (another guild's, companion off), and keeps every core's list in `GuildOS.State.discordCores` to send (ADR-0025, #138) |
| `CoreManager:SendDiscordChanges()` | From OFFICER_START, once the rank says officer: sends each Discord core's whole list (`core.roster`, action `discordList`, which clients before #138 ignore) or its release (action `discord`, `tag = false`), with how new the lists are (`at`, the site's time when it sends one) and, for a core linked by hand, when (`linkAt`), once (ADR-0025, #138) |
| `CoreManager:ImportPackage(data, ackAt)` | The one path a GOSCORE1 takes into the guild, from the inbox (`ImportInbox`) or pasted (`ImportPasted`): whose it is (nil, whose, "guild"/"realm"), the site's clock over a PC's (nil, nil, "older" for an undated package once a dated one came), `ImportFromSite`, the chat line, `db.coreLink.importedAt`, and the lists kept for `SendDiscordChanges`; returns the cores, unlinked, stale (ADR-0036, #347) |
| `CoreManager:ImportPasted(raw)` | A GOSCORE1 an officer pasted into the roster box: officer only, read by `CompanionImport.ReadCores`, imported by `ImportPackage`, sent to the officers online at once; returns the count of cores, nil and the line to show, or nil and why (not an officer, damaged, another guild, another realm or game, older) (ADR-0036, #347) |
| `CompanionImport.ReadCores(raw)` / `IsCoresCode(raw)` | A GOSCORE1 string (inbox or pasted, spaces and breaks dropped, marker found anywhere) decoded when its body is in the companion's alphabet and under 256 KB and carries `fmt` GOSCORE1 with a `cores` list, else nil; `IsCoresCode` says a pasted text is cores, not a roster. `Load` hands such a text to `CoreManager:ImportPasted` and returns its third value, the line to show (ADR-0036, #347) |
| `Companion.CoreReceipt()` | `coreReceipt` in the upload (within v16, behind the Raids module, its own `optional`): `{ at, linkedAt, cores = [ { tag, name, size, members, fromDiscord, guests, importedAt } ] }`, 50 cores, 40 guests, names of 48 bytes cut on a character, every figure an integer 0..2^32-1 (ADR-0036, #347) |
| `CoreManager:IsLinked()` / `LinkSeenAt()` / `IsLinkQuiet()` / `HasDiscordCores()` / `MigrateLink()` | Whether the guild's cores are the site's (`db.coreLink.since`: set by an import or another officer's list with cores, cleared by an empty package, the last release heard, or `CreateInGameAgain`); how fresh the newest package is (`seenAt`: the inbox's ack, a paste's now, another officer's `seenAt`); quiet after 30 days without one; a guild from before the link is linked at `Initialize` by its tags (ADR-0036, #339) |
| `CoreManager:Create(name)` / `GetCore(name)` | `Create` is the panel's: refused in a linked guild with the sentence saying to create on Discord (`/core criar`). `GetCore` makes no core for an unknown name in a linked guild, so the raid's tag, a sign-up or another officer's `update` roster make none; the import and the `discord`/`discordList` actions make theirs through the local `newCore` (ADR-0036, #339) |
| `CoreManager:TellQuietLink()` / `CreateInGameAgain()` | From OFFICER_START: a linked guild with no package for 30 days is told once per package seen. `CreateInGameAgain` (officer, linked): every Discord core released as an empty package would, `releasedAt` = the guild's mark so packages up to it are older (`isStale`), the releases sent with `off = true` so other officers take the same mark; a later site package links again (ADR-0036, #339) |
| `CoreManager:LootRuleFromSite(core)` | In a linked guild, a Discord core whose rule the site sends (the roster in hand, `db.companionRoster.lootRule`): `SetLootRule`/`SetLootSystem` refuse it and the Config tab shows the sentence instead of the choices (ADR-0036, #339) |
| `CompanionImport.ReadSiteLoot(data)` / `.ReadPlaces(v)` / `.UnderWay(e, now)` / `:SiteRaids()` / `:KeepSiteLoot(now)` | The raid's soft reserves, priorities and wishlists of a GOSROST1 v6 (#385), bounded and cleaned, in the addon's own shapes: `{ softres = {items, hidden}, prios, priosHidden, wishlists }` or nil (a person whose name does not read is passed over alone; site prios are named as the game's, Name-Realm on retail). `ReadPlaces`: v6 `instanceKeys`, at most 8 strings of 64 bytes. `ConsumeInbox` keeps every raid's entry `{ startsAt, instanceKey, instanceKeys, difficulty, softres, prios, priosHidden, wishlists }` in memory (`SiteRaids`, rebuilt at each login) and saves only those `UnderWay` (2h before to 8h after the start) in `db.siteLoot = { raids }`, as `KeepSiteLoot` does again at PLAYER_LOGOUT (R24); `db.companionRoster` carries no `loot`. Never written into `db.softRes`/`db.lootPrios`/`db.wishlists`/`db.guildWishlists` |
| `SiteLoot:Active(now)` / `:ActiveRaid(now)` / `:Reserves()` / `:Prios()` / `:PriosHidden()` / `:Wishlists()` / `:WishlistOf(key)` / `:ListInForce(key, now)` / `:ListsFromSite(key, now)` / `:PriosFromSite(now)` | What the site holds for the raid's night (#385), from memory and the saved copy: the readers inside LootRule's window (`LootRule.InWindow`) for the raid the session was stamped with, or the nearest over every place (`instanceKeys`, R19). "Site is the source" (`ListInForce`: the soonest raid in its night or to come that holds the key, R23) ignores the window and wants the companion's own `GuildOSInboxAck.at` (via `Import:Ack()`, a plain number) within three days, read live (R18), and a raid whose every place `RaidTracker:MakesKey` (R20). Never writes the game's tables. Readers: `SoftRes:ActiveItems/Hidden/OwnOnly`, `LootMaster:PrioListFor/PriosHidden`, `Wishlist:GetItemInterest` (merged) |
| `Wishlist:SiteListInForce()` / `:ListIsFromSite()` / `:PriosAreFromSite()` / `:RefuseSiteEdit()` | The one check each wishlist writer asks (#385): when the site holds my list the mutators refuse with one local line, `BroadcastMyWishlist` sends nothing and `RefreshWishlistFrame` shows the site's list in force read-only with "Edit on the site" (https://guildos.me/wishlist). Priorities stay the game's (R22): `BroadcastLootPrios` / `HandleLootPriosBroadcast` and the prio modal work as ever, and `GuildOS:ApplyPrioSource()` only adds the line that nights of site cores use the site's, with https://guildos.me |
| `RaidTracker:MakesKey(key)` | Whether some map id of this client's table (`RAID_KEYS`, or `FOREVER_RAID_KEYS` on Forever) gives the site's `key`, the table `RaidKeyOf` reads: a raid with no map id yet (Forever's Barrow Deeps, Hyjal) is never stamped (#385, R20) |
| `LootMaster:PriosHidden()` / `:SayPrio(msg, channel, auto)` | Tonight's priorities are the site's and its holder core keeps them from its members (`priosHidden`, R21): then the drop-time prio lines, a tie's reason, a roll's prio place and the award's reason are printed for the loot master alone (`SayPrio`), and the raid hears the winner and who may roll. The game's priorities and open site ones are said as before (#385) |
| `CoreManager:TakesGuests(core)` / `AddToRoster(key, info, core)` | An officer's "add" in the core roster: on a Discord core of a linked guild a guest of the night (`AddGuest`, sent as a change), anywhere else a member (`AddMember` + `BroadcastRoster`, as before); returns "guest"/"member" or false and why (ADR-0036, #340) |
| `CoreManager:GetGuests(core)` / `AddGuest(key, info, core, stay)` / `AddGuestByName(text, role, core)` / `RemoveGuest(key, core)` / `SetGuestStay(key, core, stay)` | `core.guests[key] = { name, class, role, note, stay, at, by }`, apart from the members: never on a core that does not exist, never somebody already a member, at most 40; by name for a pug outside the guild ("Name" or "Name-Realm", no escapes). Each change goes to the officers as `core.roster`/`guests` `{ coreName, tag, put, gone }` (ADR-0036, #340) |
| `CoreManager:PromoteGuest(key, core)` / `ConfirmPromoteGuest(key, core, done)` / `GuestPromoteAsked(key, core)` | "Make member" on a guest (IsRaidLeader): an officers' core makes them a member (record kept, guest gone, `guests` gone + `BroadcastRoster`); a Discord core of a linked guild marks the guest `promoteAt`/`promoteBy` (sent as a guest change and in the receipt's `guestInfo`) and the site's officers promote them; the next Discord import makes the member. Returns "member"/"requested" or false and why; the confirm asks first (ADR-0054) |
| `CoreManager:RaidRoster(core)` / `EndNight(core)` | The night's raid: members and guests by key; `CoreForGroup` counts both. `EndNight` (from `RaidTracker:EndSession`, only for a session kept, not one discarded as too short) sends away every guest not marked to stay and tells the officers who left (ADR-0036, #340) |
| `CoreManager:MigrateGuests(core?)` / `OnGuestsSync(d)` | Whoever is on a Discord core of a linked guild with no `src = "discord"` becomes a guest marked to stay (at `Initialize`, after every own import and every heard `discordList`); a guest the Discord's list then has becomes a member (`SyncDiscordCore`). `OnGuestsSync`: an officer's change lands on the core holding its tag, else of its name, makes no core, puts and takes off only whom it names, every field checked (key ≤ 64 bytes, name ≤ 48, note ≤ 120, known class, playable role, boolean stay, finite time), never past 40 (ADR-0036, #340) |
| `CoreManager:BackfillDiscord()` | From `CommSystem:HandleRequest` (a member's login and the 10-min re-request), officers only, at most once every `BACKFILL_GAP` (120 s): sends each Discord core's whole list again as `discordList`, at the mark it was imported with (`db.discordAt`, nil sent as nil), so a member who logged in after the officer sees the site's cores and a client with a newer import drops it; releases are not resent; cores made in the game stay local (#293, #318) |
| `CompanionImport:ReadInbox()` / `CalendarFromInbox()` | The inbox in two halves (#146): the roster as soon as the guild's db is known (`InitModules`), the site's raids on the calendar once the rank is (officer start-up). The Web panel's raid is the soonest one somebody answered; an unanswered raid still goes on the calendar |
| `Calendar:IsWebEvent(e)` / `WebSignups(e)` / `UpsertWebRaid(roster, answeredAt)` | A raid planned on the site (`web:<raidId>`) carries the site's answers (`signups`: yes, pending, tentative, wait, no) and when the site gave them (`signupsAt`, the companion's ack, clamped to now); the list only moves forward, on the way out and in `OnSync`, and goes out again only when the answers changed (the ack moves every hour). Assumes a companion from 1.2.0, whose ack is the site's last answer; on 1.1.0 it was the last accepted upload. `GetComposition` counts it (plus allied seats, through `WebAnswers(e, goingOnly)`: one answer per person by `Calendar.SignupKey(name)`, the calendar's key lower case, the site's entry kept when somebody is on both lists); the calendar, the Dashboard and the Agora offer no in-game RSVP for it (#146) |
| `CompanionImport:CoresFromInbox()` | The inbox's GOSCORE1, decoded (nil when absent or damaged), whether the companion is on, and when the inbox was written (`GuildOSInboxAck.at`) (ADR-0025, #138) |
| `RaidTracker:GetPlayerGroup(playerKey, field)` | Returns group with most raids for player (`field` "raids25": most raids that count, #134) |
| `RaidTracker:GetAttendance(playerKey, groupTag)` | Returns attendance record for player/group |
| `RaidTracker:GetTotalSessions(groupTag)` | Counts unique guild-raid lockouts |
| `RaidTracker:GetTotal25ManSessions(groupTag)` | Counts unique 25-man lockouts |
| `RaidTracker:GetAttendancePercent(playerKey, groupTag)` | Returns overall att% using totalScore |
| `RaidTracker:GetAttendance25ManPercent(playerKey, groupTag)` | Returns 25-man att% using totalScore25; with no group, the one with the most raids that count (#134) |
| `RaidTracker:GetRecentSessions(limit, only25, guildOnly)` | Returns sorted session list |
| `RaidTracker:MergeDuplicateSessions()` | Merges duplicate/nearby sessions within 30-min window |
| `RaidTracker:RebuildAttendanceFromSessions()` | Rebuilds entire attendance table from scratch |
| `RaidTracker:GetPenalties(groupTag)` | The late / left-early / no-consumables weights a raid of that group is scored with: `CoreManager:GetPenalties` (the core's own, else the guild's in `db.attendancePenalties` — raids outside a core and cores that set none — else 10). Every score and every screen reads it; `RaidTracker.PENALTIES` is only the defaults (issue #55) |
| `CoreManager:RaidSizes()` / `NextRaidSize(size)` / `RaidTargets(size)` / `GetRaidSize(core)` / `SetRaidSize(core, size)` | The raid formats a core plans for, per game: 10 and 25 on Anniversary (default 25), 10, 20 and 40 on WoW: Forever (default 20); a saved size the game lacks reads as the default; `RaidTargets` is the T/H/M/R composition, which sums to the size (issue #89). The default comes from `GuildOS.Client.defaultRaidSize`, which the calendar uses too, with `GuildOS.Client.raidSizes` (10/25/40 or 10/20/40). On Forever, `CLASS_DEFAULT_ROLE` puts every class on damage first and `GetComposition` lists no raid buffs, as the site's Forever catalogue (issue #92) |
| `CoreManager.CLASS_ROLES` / `RolesFor(class)` / `RoleFor(class, role)` | The roles each class can play, the same in both games (the site's lists); `RolesFor` in tank/healer/melee/ranged order; `RoleFor` keeps a role the class can play, else the class's own (`CLASS_DEFAULT_ROLE`). The sign-up window offers `RolesFor` (no buttons for a one-role class), `BroadcastSignup(core, note, role)` sends the pick, and the officer storing a sign-up takes the class the guild roster gives (`GetMemberRecord`, the server's), else a known payload class, else warrior, and runs the role through `RoleFor`. `/gos signup <core> [tank|healer|melee|ranged] [note]` takes a role word too (`ROLE_WORDS`); the window keeps a typed note across a role click (issue #94) |
| `CoreManager:DefaultRole(class, key)` / `SpecRole(spec)` / `MELEE_SPECS` / `RoleFor(class, role, key)` / `GetRoleForClass(class, key)` | The role a member starts in: on retail their scanned spec's (`SpecRole`: TANK/HEALER, DAMAGER as `mdps` when `MELEE_SPECS` has the id — ChrSpecialization 12.1.5.70448 Flags bit 0x4 — else `rdps`) when the class can play it, else `CLASS_DEFAULT_ROLE`. `RoleFor` falls back to it with the member's key; the sign-up window, `BroadcastSignup`, the officer storing a sign-up, the Discord import and the core screen's member picker pass the key (issue #184). On retail `GetComposition`'s `buffStatus` is `RaidTools:ResolveCoverage(RaidTools.BUFFS, …)` (issue #184) |
| `RaidTracker:UpdateAttendanceForLockout(lockout)` | Computes and stores attendance for a single lockout |
| `RaidTracker:DeleteSession(sessionID)` | Deletes session, tombstones, broadcasts (officer only) |
| `RaidTracker:BroadcastDeleteSession(sessionID)` | Sends RAID_DELETE comm message |
| `RaidTracker:HandleDeleteIncoming(data)` | Applies incoming session deletion and tombstone |
| `RaidTracker:CountTable(t)` | Counts entries in a table |
| `RaidTracker:BroadcastRaidData()` | Sends compact attendance + session metadata (officer only) |
| `RaidTracker:HandleIncoming(data)` | Merges incoming raid data; handles migration, tombstones, dedup; never takes back a session merged away here (#197) |
| `RaidTracker:ExportForTMB(groupTag)` | Exports attendance as TMB-compatible JSON string |
| `RaidTracker:MigrateAttendanceIfNeeded()` | Detects old flat attendance format and triggers rebuild |
| `RaidTracker:GetSnapshotScore(sessionData, playerKey)` | Returns score, wasLate, leftEarly, noConsumes, consumeHits, consumeChecks for a player in a session (Rule 10) |

---

## LootTracker.lua

| Function | Description |
|---|---|
| `LootTracker:Initialize()` | Ensures lootHistory DB table exists; on retail registers `ENCOUNTER_LOOT_RECEIVED` (issue #183) |
| `LootTracker:RecordMLAward(entry)` | Prepends entry to lootHistory, caps at 500 |
| `LootTracker:RecordTradeAward(award)` / `DropOf(playerKey, itemId)` | Retail (issue #185): an award by trade, `{ itemLink, itemId, holder, winner, timestamp, raid, instanceID }`. The holder's own row of that drop (`DropOf`: same item, within two hours, not awarded) becomes the winner's, with `awarded = true` and `from` = the holder, so one item is one row; with none (this client missed the drop) a new row, put where its time falls. Either way stamped with `timestamp`, the drop's time the offer carried, so every client writes the same row. Returns the row |
| `LootTracker:OnEncounterLoot(encounterID, itemID, itemLink, quantity, playerName, className)` | Retail only (issue #183): one guildmate's personal loot, every guildmate's and not only mine, recorded in an ML award's shape (`player` and `playerKey` both the whole `Name-Realm` by their own realm, `itemId`, `encounterID`, no `fromML`) when a tracked raid session is the instance and the difficulty this client stands in, in its grace too (as its snapshots are) and the Loot Tracker is on. Skipped whole when any field is secret, the player is not on the guild roster by that key (`Compat.FindGuildRosterIndex`, then `KeyOfRosterName`: a connected-realm guildmate counts, a namesake from elsewhere does not), under Rare (the cached quality, else the link's `\|cnIQn:`, else 4), or a re-fire of the same boss, item and player within 5 minutes |
| `LootTracker:GetHistory(limit)` | Returns first N entries from lootHistory |
| `LootTracker:GetPlayerLoot(playerKey, limit)` | Filters lootHistory by player key |
| `LootTracker:GetLootCount(playerKey)` | Counts items received by player |
| `LootTracker:GetRaidLoot(raidName, limit)` | Filters lootHistory by raid name |
| `LootTracker:DeleteEntry(index)` | Removes entry at index |
| `LootTracker:ClearHistory()` | Wipes entire lootHistory |

---

## LootMaster.lua

| Function | Description |
|---|---|
| `LootMaster:RollOpen()` | A real roll is open (an item in hand, or a raider's popup on screen; not a test's leftovers): Settings' loot tests refuse then (audit R20) |
| `LootMaster:SafeSendChat(msg, channel)` | Sends to raid if in raid + not testMode, else prints locally |
| `LootMaster:SafeSendChatAuto(msg, channel)` | A line sent from an event or a timer: on WoW: Forever (`Compat.NeedsClick`) it prints for the loot master only, else `SafeSendChat`. Used by `RegisterRoll`'s per-roll lines and the timer path of `EndRolling(byClick)`; `ScheduleCountdownWarnings` does nothing on Forever (issue #63) |
| `LootMaster:SafeSendAddon(prefix, payload, channel)` | Sends addon message if in raid + not testMode |
| `LootMaster:Initialize()` | DB setup, builds roll pattern, registers events |
| `LootMaster:LoadCfg()` | Caches the active core's roll timer, auto-announce, wishlist-only mode, disenchanter and threshold; run at start-up and whenever the active core changes (issue #99) |
| `LootMaster:GetPlayerContext(playerName)` | Returns {att25, recvThisLockout} for a player; att25 is the active core's attendance (the raid's loot rules are its); with no core active, or one none of whose nights count (a 10 on Forever, a first raid), the core where the player raids most (issue #134) |
| `LootMaster:IsMasterLooter()` | 4-tier check: IsMasterLooter → GetLootMethod → C_PartyInfo → leader rank |
| `LootMaster:HookBagClicks()` | Alt+click on a bag item → roll: hooks `ContainerFrameItemButton_OnModifiedClick` (Anniversary) or `HandleModifiedItemClick` with the item location (Forever), never both (issue #44) |
| `LootMaster:RollFromBagClick(bagId, slotId)` | The click's checks (module on, Alt, master looter), then `RollFromBag` |
| `LootMaster:StartListeningForRolls()` | Sets listeningForRolls = true |
| `LootMaster:StopListeningForRolls()` | Sets listeningForRolls = false |
| `LootMaster:OnSystemMessage(message)` | Routes CHAT_MSG_SYSTEM to ProcessSystemRoll if listening |
| `LootMaster:ProcessSystemRoll(message)` | Parses /roll, validates range (1-100=MS, 1-99=OS) |
| `LootMaster:OnLootOpened()` | Collects Rare+ items if ML+in raid, shows loot frame |
| `LootMaster:OnLootClosed()` | Resets isMLSession/lootWindowOpen flags |
| `LootMaster:PlayerHasItemOnWishlist(itemId)` | Checks db.myWishlist for itemId |
| `LootMaster:ResolveWishlistCouncil(itemId)` | Returns in-raid wishlist interest sorted by order |
| `LootMaster:ResolvePrioList(itemId)` | Returns in-raid officer prio entries in order |
| `LootMaster:AnnounceItem(itemLink, lootSlot)` | Main routing: prio → council → open roll |
| `LootMaster:DoNormalAnnounce(...)` | Open MS/OS roll announce to RAID_WARNING + addon message |
| `LootMaster:AutoCouncilAward(winner, itemLink, lootSlot, allCandidates)` | Direct award for single wishlist winner |
| `LootMaster:StartRestrictedRoll(tied, ...)` | Restricted roll for tied wishlist entries |
| `LootMaster:ShowCouncilResultFrame(...)` | Council confirm popup for ML |
| `LootMaster:OnAddonMessage(...)` | Handles GuildOSLM messages (ANNOUNCE, AWARD) |
| `LootMaster:RegisterRoll(name, rollType, roll)` | Validates and stores /roll result |
| `LootMaster:EndRolling(byClick)` | Stops roll capture and announces the winner to raid. `byClick` is the End Rolling button; the roll timer ends it without, and on WoW: Forever that winner line only prints for the loot master (issue #63) |
| `LootMaster:AwardLoot(playerName)` | Awards via GiveMasterLoot or trade queue; records history |
| `LootMaster:QueueForTrade(playerName, itemLink, itemId)` | Queues item for trade window delivery |
| `LootMaster:FindItemInBags(itemId)` | Searches bags for itemId, returns bag/slot |
| `LootMaster:OnTradeShow()` | Auto-adds pending queued items when trade opens |
| `LootMaster:OnTradeAcceptUpdate(...)` | Marks trade complete when both sides accept |
| `LootMaster:GetPendingTrades()` | Returns pendingTrades list |
| `LootMaster:CancelRolling()` | Cancels active roll session, announces cancellation |
| `LootMaster:SendMyRoll(rollType)` | Performs RandomRoll(1-100) MS or RandomRoll(1-99) OS |
| `LootMaster:ShowRollPopup(itemLink, duration, itemId)` | Raider roll popup with MS/OS/Pass + countdown |
| `LootMaster:SetActiveLoot(link, slot, itemId)` | Sets active loot for direct award without roll |
| `LootMaster:ShowLootFrame(items)` | ML loot frame: item list + wishlist priority panel |
| `LootMaster:ShowRollFrame()` | ML roll tracker showing live rolls, prio/wishlist, attendance |
| `LootMaster:RefreshRollFrame()` | Rebuilds roll tracker content from current data |
| `LootMaster:UpdateRollTimer()` | Updates timer text on roll frame each second |
| `LootMaster:CountRolls()` | Counts active non-PASS rolls in self.rolls |
| `LootMaster:GetDisenchanter()` | Returns stored disenchanter name |
| `LootMaster:SetDisenchanter(name)` | Sets the disenchanter name |
| `LootMaster:SendToDisenchanter(itemLink, lootSlot, itemId)` | Awards to disenchanter, announces to raid |

---

## RecipeTracker.lua

| Function | Description |
|---|---|
| `RecipeTracker:Initialize()` | Registers TRADE_SKILL_SHOW/CLOSE, CRAFT_SHOW/CLOSE; enriches stored recipes; hooks tooltips |
| `RecipeTracker:EnrichStoredRecipes()` | Two-phase: name→spellId lookup, then enriches and purges ID-less entries |
| `RecipeTracker:MergeSpellIds(existing, incoming)` | Merges spellIds from existing into incoming by name matching |
| `RecipeTracker:DebounceScan(scanType)` | 5s cooldown debounce before ScanTradeSkill or ScanCraft |
| `RecipeTracker:ScanTradeSkill()` | Scans GetTradeSkillLine/GetNumTradeSkills, extracts spellId/itemId |
| `RecipeTracker:ScanCraft()` | Scans GetCraftDisplaySkillLine/GetNumCrafts (Enchanting) |
| `RecipeTracker:StoreMyRecipes(profName, recipes)` | Stores in db.recipes, cleans old locale keys, broadcasts |
| `RecipeTracker:BroadcastRecipes(profName, recipes)` | Sends "RC" CommSystem message |
| `RecipeTracker:HandleIncoming(sender, data)` | Deserializes, normalizes prof name, merges spellIds, stores |
| `RecipeTracker:GetAllProfessions()` | Returns sorted canonical profession list from db.recipes |
| `RecipeTracker:BuildRecipeIndex()` | Groups by spellId/itemId, resolves display names |
| `RecipeTracker:Search(query, profFilter)` | Searches index, marks online crafters, sorts (online first) |
| `RecipeTracker:GetOnlineSet()` | Returns set of online guild member short names |
| `RecipeTracker:BuildItemCrafterIndex()` | Builds itemId→crafters and spellId→crafters lookups |
| `RecipeTracker:HookTooltips()` | Hooks tooltips to add crafter list to item tooltips |

---

## OfficerNotes.lua

| Function | Description |
|---|---|
| `OfficerNotes:Initialize()` | Ensures officerNotes DB table exists |
| `OfficerNotes:AddNote(playerKey, text)` | Adds note entry, caps at 50, broadcasts |
| `OfficerNotes:DeleteNote(playerKey, index)` | Removes note at index (officer only) |
| `OfficerNotes:GetNotes(playerKey)` | Returns notes array or {} |
| `OfficerNotes:SetTag(playerKey, tag, value)` | Sets tag on player note record (officer only) |
| `OfficerNotes:GetTag(playerKey, tag)` | Returns specific tag value or nil |
| `OfficerNotes:GetAllTags(playerKey)` | Returns full tags table or {} |
| `OfficerNotes:BroadcastNote(playerKey, noteEntry)` | Serializes and sends "ON" over OFFICER only (`SendToOfficers`); nothing without the channel (#430) |
| `OfficerNotes:HandleIncoming(data)` | Deserializes, deduplicates by author+timestamp, inserts note; CommSystem passes it only an officer's, over OFFICER or (transition) GUILD (#430) |
| `OfficerNotes:BroadcastAllNotes()` | Serializes notes and tags and sends "OA" over OFFICER only; nothing without the channel (#430) |
| `OfficerNotes:HandleAllIncoming(data)` | Merges incoming bulk notes, deduplicates, sorts; CommSystem passes it only an officer's over OFFICER (#430) |
| `OfficerNotes:MergeSheet(existing, incoming)` | Folds one member's sheet into another: every held note kept, an arriving one added unless the same author+timestamp is held, newest first, non-notes dropped; incoming non-empty tags win (issue #97); the member's sheet at the higher revision stays (#427) |
| `OfficerNotes.CleanSheetText(text)` | Pure: the sheet as kept: no "|" or control character but the line break, at most 3 blank lines in a row, trimmed, `SHEET_MAX` letters (#427) |
| `OfficerNotes.SheetWins(rev, entry, cur, held)` | Pure: whether a sheet replaces the held one: higher revision; a tie by text then author (#427) |
| `OfficerNotes.SheetHead(text, lines, letters)` | Pure: the first lines/letters of a sheet, and whether there is more (#427) |
| `OfficerNotes:GetSheet(key)` | The member's sheet `{ text, author, ts, rev }`, nil when none or emptied; officers only (#427) |
| `OfficerNotes:SetSheet(key, text)` | Writes the sheet as this officer's at max(server time, last + 1) and publishes it on `osheet` (#427) |
| `OfficerNotes:ApplySheets(list, sender)` / `:OnSheetSync(env, sender)` | Applies sheets off the network (keys localized, checked); officers only (#427) |
| `CommSystem:SendToOfficers(msgType, data, priority, kind)` | Sends over the OFFICER addon channel only; false and nothing sent without it (#427) |
| `CommSystem:OfficerChannel()` | `Compat.OfficerAddonChannel()`, telling a rank that may not speak in officer chat once a session (shared by SyncService's officer domains and the notes) (#427, #430) |
| `CommSystem:OfficerTypeChannelOk(msgType, channel)` | Whether an `OFFICER_TYPES` message ("ON", "OA") counts over `channel`: OFFICER; GUILD only for "ON" (`OFFICER_TYPES_LEGACY_GUILD`, transition, ADR-0045) (#430) |
| `Compat.OfficerAddonChannel()` | "OFFICER" on retail and TBC Anniversary; nil, "no-channel" on WoW: Forever (not checked in game); nil, "no-permission" when the rank may not speak in officer chat (`CommSystem:OfficerChannel` tells the officer once) (#427) |
| `Compat.CanSpeakOfficerChat()` | Whether this character's rank may speak in officer chat (rank flag 4, from `C_GuildInfo.GuildControlGetRankFlags` or the older `GuildControlGetRankFlags`); nil when the client answers neither (#427) |
| `Compat.RankCanListenOfficerChat(rankIndex)` | Whether a 0-based guild rank may listen to officer chat (rank flag 3; the order is 1 guild listen, 2 guild speak, 3 officer listen, 4 officer speak, 5 promote, 6 demote...), from `C_GuildInfo.GuildControlGetRankFlags` only: the older global takes no rank (it reads the one GuildControlSetRank selected), so nil there, and nil when the client does not answer (#464) |
| `ChatTweaks.KeyOf(name)` | #429: the chat cache's key for a roster name or a chat author, the whole name with its realm (the player's when none), so a namesake from another realm gets no guildmate's nickname or tag |
| `OfficerNotes:BackfillSheets(force)` | Every sheet at its stored revision, 2 per envelope 3 s apart; once per 10 min unless forced (#427) |

---

## TrialTracker.lua

| Function | Description |
|---|---|
| `TrialTracker:Initialize()` | Ensures trials DB table; migrates old records |
| `TrialTracker.ValidDays(v)` | A trial length in whole days (1–90, a number or digits typed), else nil: never clamped (#249) |
| `TrialTracker:GetDays()` / `IsAutoOn()` | The guild's length (`settings.trialDays`, 30 until an officer chooses) and its switch for new members (`settings.trialAuto`, off by default) |
| `TrialTracker:SetDays(v)` / `SetAuto(on)` | Officer only: stamped (`trialDaysAt` / `trialAutoAt`) and published; SetDays answers `false, "officer"\|"range"`; turning the switch on resets the roster baseline |
| `TrialTracker:PublishConfig()` / `OnConfigSync(env)` | `guildcfg`/`trialdays` `{ days }` and `trialauto` `{ on }`, re-sent on the officers' regular sync and request answers; newest stamp wins, a tie keeps the shorter length and the switch off; no `max`, so a client before #249 ignores both. A change taken redraws an open Trials panel (`RefreshUI`) |
| `TrialTracker:RefreshUI()` | Calls `uiRefresh`, which the Trials panel sets when built (redraws only while shown); after OnConfigSync and HandleIncoming |
| `TrialTracker:IsUnresolved(trial)` | Status `trial`, or `expired` (written only by clients before #249): nobody decided yet |
| `TrialTracker:HasLeft(trial)` | `leftAt` set: an undecided trial whose member was missing from an officer's last whole roster (a field, not a status, so old clients carry it); cleared when they are back |
| `TrialTracker:EndOf(trial)` / `IsReady(trial, now)` | The end is `startDate` + the guild's length, worked out on every read (the stored `endDate` is written for old clients, never read); ready to review = unresolved, not left, and past it |
| `TrialTracker:GetState(playerKey)` / `CountReady()` | `"trial"`, `"review"`, `"left"`, `"approved"`, `"denied"` (or the stored word), nil for nobody; how many are ready to review (nobody who left) |
| `TrialTracker:AddTrial(playerKey, sponsor)` | Creates trial entry (endDate = start + the guild's length, for old clients; over an older record it keeps that record's notes), takes initial snapshot, broadcasts |
| `TrialTracker:UpdateStatus(playerKey, newStatus)` | Updates status, records resolvedDate/By |
| `TrialTracker:AddTrialNote(playerKey, text)` | Appends note to trial, broadcasts |
| `TrialTracker:GetTrial(playerKey)` | Returns trial data or nil |
| `TrialTracker:GetAllTrials()` | Every trial, ready to review first, then running, then decided and left the guild (each entry's `group` 1/2/3), each by startDate desc |
| `TrialTracker:GetActiveTrials()` | The unresolved trials of members still here (running and ready to review), by startDate desc |
| `TrialTracker:IsTrial(playerKey)` | True while the player's trial is unresolved (running, ready to review, or left meanwhile) |
| `TrialTracker:GetDaysRemaining(playerKey)` | Whole days to the derived end, rounded down, 0 once ready to review; nil for a decided trial and for one whose member left |
| `TrialTracker:GetDaysSinceStart(playerKey)` | Returns floor of (now - startDate) / 86400 |
| `TrialTracker:CheckReady()` | At an officer's login (OFFICER_START `after`): one chat line when trials are ready to review; writes no status |
| `TrialTracker:MayAutoTrial(playerKey, onOfficerRank)` | Whether a newcomer becomes a trial here: switch on, an officer's client with `trialTracker` on and the guild's db, not me, not an officer rank, and no trial record in any state (a rejoiner after a decision is the officers', by hand) |
| `TrialTracker:OnJoin(name)` | From RosterLog's join line: with the switch on, on an officer's client with the tracker on, only asks for a fresh roster (`Compat.GuildRoster`). The line's name never becomes a key (Forever may spell it otherwise than the roster) |
| `TrialTracker:Arm()` | Core's MODULE_START, every login and /reload: opens the settle window (`SETTLE_SECONDS`, 60) in which ScanRoster neither compares nor touches the baseline, then runs it once by itself through `Compat.After` |
| `TrialTracker:ScanRoster()` / `ResetBaseline()` | The only path that starts an automatic trial (sponsor `AUTO_SPONSOR`, "Guild OS"). On every GUILD_ROSTER_UPDATE, an officer's client only (an alt on the same account never reads or writes it): the whole roster against `db.trialBaseline` (keys, kept between sessions, only ever grows); newcomers are added and become trials (one TR for all) once there is a baseline that shares somebody and this character's last look was an officer's (`db.trialScannedAsOfficer`, by character; a look as no officer clears it, and the next look as one only records); undecided trials missing from the roster get `leftAt`, cleared when back; nothing moves in the settle window, until the roster is whole and the rank known. ResetBaseline drops it so the next look only records; on a non-officer client it only sets `db.trialBaselinePending`, which the next officer's look honours as record-only and clears |
| `TrialTracker:OnLeave(name)` | From RosterLog's leave and kick lines, officer only: the one way a key leaves the baseline, so coming back is joining again |
| `TrialTracker:RemoveTrial(playerKey)` | Nils trial entry, broadcasts |
| `TrialTracker:TakeSnapshot(playerKey)` | Records avgIlvl, attunements, professions, level snapshot |
| `TrialTracker:GetProgress(playerKey)` | Returns delta table (ilvlDelta, attunement deltas, etc.) |
| `TrialTracker:UpdateSnapshots()` | Auto-snapshots unresolved trials if last snapshot >1 day (officer only) |
| `TrialTracker:BroadcastTrials()` | Serializes and sends "TR" comm message (officer only) |
| `TrialTracker:HandleIncoming(data)` | Merges incoming trials: missing=accept, same=merge notes, newer=replace |
| `TrialTracker:Merge(existing, incoming)` | The trial to keep. Both undecided: the earlier start, both copies' notes, the longer snapshots (a later officer's catch-up restarts nothing, #249). An automatic undecided copy (sponsor "Guild OS") against an approved or denied one: the decision, whatever the dates, notes merged. Otherwise, a decided copy involved: latest activity (start, last note, resolution) wins, a tie merges notes and keeps more snapshots; used on receipt and by the stored-key migration (issue #97) |
| `TrialTracker:MergeNotes(existing, incoming)` | Merges notes by author:timestamp, re-sorts |

---

## GuildManager.lua — GuildOS.GuildManager (Leadership Suite)

| Function | Description |
|---|---|
| `GuildManager:Initialize()` | Ensures `db.managementLog` ring buffer exists |
| `GuildManager:CanPromote()` / `:CanDemote()` / `:CanKick()` | `Compat.CanGuildPromote/Demote/Remove` (nil-guarded there; #420) |
| `GuildManager:CanSetMOTD()` / `:CanSetGuildInfo()` | Nil-guarded wrappers over CanEditMOTD/CanEditGuildInfo |
| `GuildManager:GetRosterIndex(name)` | Guild roster index for a short/full name (realm-stripped match, the first hit); on retail `Compat.FindGuildRosterIndex` (the whole name wins, a short one only when unique; issue #184) |
| `GuildManager:GetRankIndex(name)` | Current 0-based rank index for a player name |
| `GuildManager:GetRanks()` | Ordered `{index, name}` rank list (GuildControl 1-based → 0-based) |
| `GuildManager:GetRankName(rankIndex)` | Display name for a 0-based rank index |
| `GuildManager:Promote(name)` / `:Demote(name)` / `:Kick(name)` / `:QueueRankAction(action, name, key, target)` | **Protected** in the game: a one-member Bulk actions queue (ADR-0038), never the restricted API; the Officers' Room rows act in one click instead (ADR-0068) |
| `GuildManager:OpenNativeGuild()` | Opens Blizzard's native guild panel through `GuildOS:OpenBlizzardGuildUI` (Blizzard's toggle with the hijack suppressed); false when that is missing (handoff target) |
| `GuildManager:_protectedNotice(actionLabel, name)` | Prints "protegido pela Blizzard" notice + opens native panel; returns false |
| `GuildManager:SetMOTD(text)` / `:SetGuildInfo(text)` | Sets MOTD / Guild Info, permission-gated, logged (not protected) |
| `GuildManager:GetMOTD()` / `:GetGuildInfo()` | Reads client-cached MOTD / Guild Info text |
| `GuildManager:GetDaysOffline(rosterIndex)` | Days since last online via GetGuildRosterLastOnline (nil if online) |
| `GuildManager:GetInactiveMembers(days)` | Roster members offline ≥ days (nil: `InactiveDays()`), sorted most-inactive first |
| `GuildManager:InactiveDays()` / `SetInactiveDays(n)` | The Inactivity screen's saved threshold (db.settings.inactiveDays, default 30, 1–3650); the digest and the Hall read it too (ADR-0059) |
| `GuildManager:GetSuggestions()` | `{trialsReady, promoteCandidates}` from trial + attendance data |
| `GuildManager:LogAction(action, target, detail)` | Appends to capped action log (LOG_MAX 200) |
| `GuildManager:GetLog()` / `:ClearLog()` | Returns log newest-first / wipes it |
| `GuildManager:RefreshUI()` | Refreshes roster + active management sub-panel after an action |
| `GuildManager:ConfirmSetRank(name)` / `:ConfirmKick(name)` | Call-site entry points → `_protectedNotice` handoff |
| `GuildManager:RowSecure(action)` / `:RowLine(action, fullName)` | (ADR-0068) Whether the Officers' Room's member rows run `action` from their own secure button (Compat.SecureGuildMacro, no block this session); the line a row's button carries as it is drawn ("" when it may not) |
| `GuildManager.RowCheck(action, m, wantRank, ctx, allowed, pending)` / `.RowDone(action, from, present, rank)` / `.RowStatusText(e, rankName)` | Pure (ADR-0068): a click's line after Bulk actions' checks, or why not; whether the roster shows it done; what the row says ("sent", "not confirmed, check it", "Promoted to <rank>") |
| `GuildManager:ArmRow(action, fullName, rank, down)` / `:AfterRowClick(down)` / `:OnRowBlocked(event, arg1, arg2)` | (ADR-0068) A row button's PreClick and PostClick; a block during the click queues the member in Bulk actions and the rows from then on |
| `GuildManager:ConfirmRows()` / `:RowStatus(fullName)` / `:RowActed(fullName)` / `:RowBusy(fullName)` | (ADR-0068) GUILD_ROSTER_UPDATE: a row's change done and logged (`BulkActions:LogConfirmed`), or unconfirmed after 10 s; what the row shows; whether it leaves the candidates / hides its button |

---

## BulkActions.lua — GuildOS.BulkActions (Leadership > Bulk actions, #420; ADR-0038)

| Function | Description |
|---|---|
| `BulkActions.Rules(raw)` | Pure: the screen's fields → `{ days, seenDays, rank, ranks = { [index] = true }, who = "main"/"alt", levelMin, levelMax, attMin, attMax, recentDays, recentRaids, noAddon, target }`, nil when unset or out of range; `target` (#732) is the rank a promotion or a demotion goes on to |
| `BulkActions.Unknown(m, rules)` / `.DetailText(m)` | Pure: a member fails the rules only for what nobody knows about them; the line a member's row says |
| `BulkActions.HasRule(rules)` | Pure: whether any rule is set (none picks nobody) |
| `BulkActions.Eligible(m, action, ctx)` | Pure: never oneself, a rank at/above one's own, a promotion to one's own rank, a demotion below the last |
| `BulkActions.Meets(m, rules)` / `.Match(members, rules, action, ctx)` | Pure: the rules; the picked members, longest offline first |
| `BulkActions:Collect(withAttendance, rules)` / `:Context()` / `:HasAttendance()` | The live roster as Match reads it; this character's rank; whether raid attendance is known |
| `BulkActions:Allowed(action)` / `:Preview(raw, action)` | The rank's right (Compat.CanGuild*); who the rules pick now, and why not |
| `BulkActions:Start(raw, action, confirmed, shown)` / `:StartAndSay(...)` / `:Stop()` / `:Skip()` | The queue (session state); a removal only confirmed; confirmed with its `shown` list (the Bulk panel's dialog) the queue is `explicit` (ADR-0066) |
| `BulkActions:Current()` / `:Counts()` / `:NextLabel()` / `:Queue()` | The next member, read again from the roster (who left or changed rank is skipped) |
| `BulkActions:Arm(down)` / `:AfterClick(down)` | The secure Next button's PreClick (this press's lines: one member, or on Forever for an `explicit` queue only as many as fit in 255 characters, `_Batch`; ADR-0066) and PostClick |
| `BulkActions:HotkeySetting()` / `:SetHotkey(key)` / `:HotkeyWanted()` | The key for Next (`bulkHotkey`, F8 by default, `HOTKEYS` or `HOTKEY_OFF`); the key to bind now (an `explicit` queue waiting, not typed, out of combat; ADR-0066), bound by UI/BulkPanel.lua as an override |
| `BulkActions:Typed()` / `:CommandNext()` / `:Command(rest)` | Whether the line goes to the copy box to type (a blocked click, or Compat.SecureGuildMacro false); `/gos bulk` next, skip, stop |
| `BulkActions:Confirm()` / `:OnBlocked(event, arg1)` | GUILD_ROSTER_UPDATE: a change the roster shows is done and logged once; a block right after a click turns typed mode on |
| `BulkActions:LogConfirmed(action, item, rank)` | A confirmed change to the Roster Log unless the game's own guild line already logged it; Confirm and the one-click row buttons (ADR-0068) |

| `BulkActions.Toward(rank, action, target)` / `.GroupMatch(members, group, mainKey, action, target, ctx)` | Pure (#424): a step left toward the target rank; a group's alts (never the main) short of it that Eligible allows |
| `BulkActions:StartGroup(key, action, target)` / `:StartGroupAndSay(...)` / `:CommandGroup(rest)` | A queue taking a member's alts to the main's rank (or `target`), one step per click, re-queued until there; `/gos altgroup` |
| `BulkActions:StartList(action, list)` / `:StartListAndSay(...)` / `:ListFor(keys)` / `:Busy()` | (#426) A queue of exactly `list` (Collect's lines), each checked by Eligible; never replaces a queue still running ("busy"). The alts of a removed member, the banned still in the guild |
| `BulkActions:OpenBox()` / `:BoxStep()` / `:HideBox()` / `:StopBox()` / `:BoxOpen()` | (ADR-0046) The copy box where the line is typed (Forever, a blocked click): one member's line at a time, marked sent as shown, on to the next when Confirm sees the change; `boxUI(step)` is UI/BulkCopyBox.lua's draw |
| `BulkActions.UndoLines(action, items)` | Pure (ADR-0066): the lines that undo a press (/gdemote for a promotion, /gpromote for a demotion), nil for a removal; printed after each press |
| `BulkActions:Focus()` / `:Progress()` | The member acted on now (the box's while it waits, else Current's); its step and the total |
| `BulkActions.MarkKind(item, focus)` / `:Marks()` / `.ByShort(marks)` / `.RowMark(marks, byShort, indexName, guildIndex, text)` | Pure (ADR-0046): the label beside a queued member in the game's guild panel ("next", "pending", "sent", "done") and which row it belongs to |
| `BulkActions:GuildMarksOn()` / `:SetGuildMarks(on)` | The Bulk panel's opt-in (`bulkGuildMarks`) for UI/BulkGuildMarks.lua |

## UI/RankButtons.lua — GuildOS.RankButtons (one-click row buttons; ADR-0068)

| Function | Description |
|---|---|
| `RankButtons:Attach(face, action, onConfirm)` | Makes a row's button a one-click promote/demote/remove: the ONE secure Next (`BulkNext.Lend`) is lent over it as the pointer comes on, never while a queue holds it; a removal's first click lends it as Confirm at the face's right for 6 s; without the secure path the face queues in Bulk actions |
| `RankButtons:Set(face, m)` / `:Confirming(face)` / `:Holder()` | On each fill: a reused row gives the button back; in combat or while a queue waits, the face is disabled with the reason; whether a removal waits for its Confirm; which face holds the button |
| `BulkNext.Lend(f, owner)` / `.Owner()` | UI/BulkPanel.lua: lends the one secure Next to a row with its own click (`arm(down)`, `after(down)`), out of combat and only when no queue holds it; `Release(f)` gives it back with the queue's look |

## AltDeparture.lua — GuildOS.AltDeparture (somebody with alts removed or gone, #426; ADR-0041)

| Function | Purpose |
|---|---|
| `AltDeparture:OnKick(evt)` / `:OnRemoved(key)` / `:Flush()` / `:TakeGroups(members)` | A removal by this client's character (RosterLog's line, or a Bulk actions removal the roster confirmed): after 2 s, or once a removal queue is through, each alt group still in the guild is asked about once a session (`ShowAltRemovedDialog`) |
| `AltDeparture:RemoveOthers(groups)` / `:BanGroups(groups, reason, days, note)` | The dialog's answers: a removal queue of Bulk actions (one per click), or `BanList:AddGroup` per group |
| `AltDeparture:OnLeave(evt)` / `:SetNewMain(departed, key)` / `:Unlink(departed)` | A main leaving with alts still in the guild: each officer asked once (`ShowMainLeftDialog`); `SetMain` or `GuildOS:UnlinkGroup`, refused ("settled") when another officer already answered |
| `AltDeparture.Others(group, members, skip)` / `.ColoredNames(members)` | Pure: the group's members on the roster; names in class colour |

## UI/OfficerSheet.lua — GuildOS.RosterCard (the roster's hover card and the sheet editor, #427; ADR-0042)

| Function | Description |
|---|---|
| `RosterCard.NewIndex(links)` / `.IndexRow(idx, key, name, class, online)` | The card's index, built once per roster refresh: alts both ways, each roster line |
| `RosterCard.NameText(idx, key)` / `.AltLines(idx, key)` | Pure on the index: a name in class colour with "(online)"; a main's alts or an alt's main and siblings |
| `RosterCard:AddLines(tip, data, idx)` | The card's added lines: alts, M+, the birthday hook (`GuildOS.Birthdays:TooltipLine`); to officers joined/tenure, game officer note, sheet head, 2 notes |
| `RosterCard:Toggle(row, fill)` | Shift+click: keeps the card open (`GuildOSRosterCard`, Esc closes), or lets it go |
| `GuildOS:ShowOfficerSheetEditor(key, name)` | The sheet's editor (officers) |

---

| `BulkActions.Eligible` and `m.safe` (#429) | A member on the safe list (`MemberMarks:IsSafe`, read in `memberAt` from both notes) is never eligible for a removal or demotion: out of the preview, skipped at their click |

## NoteDates.lua — GuildOS.NoteDates (join dates in the guild notes, #429; ADR-0044)

| Function | Purpose |
|---|---|
| `NoteDates.Parse(text, order, maxYear)` | Pure: the first date in a note (`yyyy-mm-dd`, `dd.mm.yyyy`, `dd/mm/yy`, a "word:" before it) → `{year,month,day}`, start (label included), end, the date's own start; `order` "dmy"/"mdy" unless a number above 12 decides |
| `NoteDates.Format(day, fmt, label)` / `.Compose(current, piece, order, maxYear)` / `.Silent(how)` | Pure: the date in one of `FORMATS`; the note with it: "same", "write", "append" (silent), "replace", "full" (only confirmed), never over 31 bytes |
| `NoteDates:Plan(which)` / `:ItemFor(...)` / `:WriteOne(name)` / `:ConfirmWrite(item)` | What a run would write; one member (`/gos joindate <name>`), a loss of text asked first with the old and new note |
| `NoteDates:Mode(which)` | "write" (Anniversary), "click" (a write was blocked), "copy" (forbidden, or Forever/retail: the copy box), nil (the rank may not edit it) |
| `NoteDates:Start(items, confirmed)` / `:Next()` / `:Stop()` / `:Current()` / `:Counts()` | A run: one write every `GAP` s (doubled on ERR_GENERIC_THROTTLE, halved back after `CALM_WRITES`), or one per click of Next in click/copy mode |
| `NoteDates:ImportPlan(order)` / `:ApplyImport(items)` | The import's review (new, earlier, same, later, kept; only new and earlier ticked) and taking the ticked ones (`MemberHistory:ImportJoin`) |
| `NoteDates:Command(rest)` | `/gos joindate [<name> | all | import]` |

## MemberMarks.lua — GuildOS.MemberMarks (safe list and nicknames, #429; ADR-0044)

| Function | Purpose |
|---|---|
| `MemberMarks.NoteHasTag(note, onote, tag)` / `.Wins(e, held)` / `.Valid(it, now, sender)` | Pure: the tag in either note, capitals aside; later `at` wins; an entry off the network checked |
| `MemberMarks:IsSafe(key, note, onote)` / `:IsMarkedSafe(key)` / `:SafeKeys()` / `:SafeTag()` / `:SetSafeTag(tag)` / `:SetSafe(key, on)` | The safe list: by hand or the tag (`[safe]` by default); officers write |
| `MemberMarks:Nick(key)` / `:SetNick(key, text)` | The officers' nickname (24 bytes), on the roster tooltip and in Chat Tweaks' prefix |
| `MemberMarks:Apply(items, sender)` / `:OnSync` / `:Backfill()` | Officer domain `marks`: `{ s, k, v, t, b }`, applied on officers' clients only; every entry at login and `/gos sync`, 40 per envelope, 2 s apart |
| `MemberMarks:TooltipLines(tt, key, note, onote)` / `:CommandSafe(rest)` / `:CommandNick(rest)` | The tooltip's lines (officers); `/gos safe [<name>]`, `/gos nick <name> [nickname]` |
| `MemberHistory:BackDays()` / `:SetBackDays(n)` / `.ApplyNoteJoin(h, key, t)` / `:ImportJoin(key, t)` / `:JoinedFromNote(key)` | The "back after N days offline" threshold (0: off); a join day from a note, kept as seen (`joinSrc = "note"`) so the game's exact line replaces it |

## AltSync.lua — GuildOS.AltSync (alt links synced per alt, #424; ADR-0040)

| Function | Purpose |
|---|---|
| `AltSync:Initialize()` | Registers domain `alt`, migrates the old `altLinks` once (unconfirmed entries, revision 0, no author; `fresh` when there was nothing), rekeys on Forever, prunes tombstones (a year), rebuilds the view |
| `AltSync:LegacyView()` | The table for clients before #424: the view without unconfirmed links an old officer's newest table lacks (`legacyGone`); nil when no entry is known |
| `AltSync.Base(entries)` / `.Flatten(links)` | Pure: the standing links of the entries; flat (a chain to its last main, a loop to its lowest key) |
| `AltSync:BaseView()` / `:HeardView()` / `:Entries()` | The officers' links; only those an officer said (not this client's own migration); the entries |
| `AltSync:Rebuild()` | `db.altLinks` = BaseView + a member's waiting claims (`AltAutoDetect:Overlay`), flat |
| `AltSync.Wins(rev, entry, cur, held)` | Pure: higher revision wins; at a tie nothing seen comes back, own migration yields, else by main/author |
| `AltSync:Commit(links, confirm)` / `:Write(changes)` | Officers: write every alt whose entry differs from `links` (rev = max(server time, last + 1)), and the alts in `confirm` whose link is unconfirmed; publish in batches, send "AL" for old clients (if one was heard) |
| `AltSync:Apply(list, sender)` / `:OnSync(env, sender)` | Officer entries off the network (`{ k, m, x, a, t, r }`), keys localized; r = 0 (unconfirmed) only on a `fresh` client, for an alt it knows nothing of |
| `AltSync:OnLegacyList(links, sender)` | "AL" from a client before #424: merge only (adds alts never heard of; never removes or changes; empty is nothing); marks unconfirmed links it lacks `legacyGone` |
| `AltSync:Backfill(force)` | Officers: every entry at its stored revision (unconfirmed at 0, not `legacyGone`), `BATCH` per envelope, `BATCH_GAP` s apart, one at a time; at most once per `BACKFILL_GAP` unless `force` (/gos sync) |
| `AltSync.OverLimit(links, n)` / `:CommandLimit(rest)` | The groups with more than n alts; `/gos altlimit N` |

AltAutoDetect (#424): `Overruled(p, entries)` (a newer officer tombstone or link elsewhere ends a claim), `UnlinkAnswered(p, entries)` (a member's own waiting unlink ends on a tombstone or a newer officer link), `Overlay(links)` (claims and waiting unlinks), `OnOfficerLinks()` (a claim goes only applied or overruled).

UI: `UI/BulkPanel.lua` — `GuildOS:BuildBulkSub(panel)`, the secure `GuildOSBulkNext` button (docked out of combat only).

**Saved presets** (`Modules/ModPresets.lua`, ADR-0070)

| Function | What it does |
|---|---|
| `ModPresets:SavePreset(name, action, raw)` | Keeps the Bulk actions screen's rules under a name (officers); the same name replaces it. Its place, or false and why |
| `ModPresets:StartSaved(preset, shown)` | The confirmed Bulk actions queue of exactly `shown`; refused without it or over a running queue |
| `ModPresets:SetWhen(preset, when, hours)` / `:SetAsk(preset, on)` / `.IsDue(preset, now, login)` / `:RunDue(login)` | When a preset looks by itself, and whether it tells or asks. Never starts a queue |
| `ModPresets:SkipMember(preset, key, days)` / `:ClearSkips(preset)` / `:MovePreset(index)` | Leave a member out of one preset for some days; bring them back; one place up |
| `ModPresets:Export(preset)` / `:Import(text)` | A saved preset as a `GOSPRE1:` line, ranks by name; a rank this guild lacks is refused |
| `ModPresets.Resolve(preset)` | Its rules with the ranks as the guild numbers them now, and what is lost when one is gone (`BulkRules` is then nil) |
| `GuildOS:DialogShown(which, ...)` | UI/Helpers.lua: whether one of these dialogs is on screen |
| `GuildOS:AskBulk(raw, action, live, preset, byItself)` / `:EditPreset(preset)` | UI/BulkPanel.lua: the question every bulk action asks before its queue; a saved preset's rules opened in the screen |
Compat (#420): `CanGuildPromote/Demote/Remove`, `MyGuildRankIndex`, `GuildRankCommand(action, name)` (a Forever surname with its space), `SecureGuildMacro(action)` (false only for "invite" on Forever),
`SecureGuildBatch()`, `MACRO_TEXT_MAX`, `SecureClicks(button)`, `SecureClickActs(down)`, `SetSecureMacro(button, text)`, `SetOverrideClick(owner, key, button)`, `ClearOverrides(owner)`.

---

## AddonReminder.lua — GuildOS.AddonReminder (Leadership > Without GuildOS, #422)

| Function | Description |
|---|---|
| `AddonReminder.Filter(list, f, now, days)` | Pure: by name, rank, online, "reminded within days"; longest without GuildOS (earliest first-seen) first |
| `AddonReminder.Check(m, t, days)` | Pure: may `m` be reminded now; else "addon", "offline", "recent", "throttle", "wait" (+ seconds left) |
| `AddonReminder.Fill(template, vars)` / `.CleanTemplate(t)` / `.ValidDays(v)` | Pure: `{name}`/`{guild}` filled, one line, 255 bytes; a 200-byte template; 1..90 days |
| `AddonReminder:Collect(now)` / `:List(f, now)` / `:Member(key, now)` | The roster's members this client never heard GuildOS from (no `lastUpdate`), oneself aside |
| `AddonReminder:Remind(key)` | The officer's click: re-reads the member, checks, whispers ONE filled reminder on the click |
| `AddonReminder:OnThrottle()` / `:Settle(sent)` | The game's ERR_GENERIC_THROTTLE: hold 60 s, undo a reminder sent within 3 s; else publish its date and file it on the record when asked |
| `AddonReminder:OnSync(env)` | Domain "reminder" (officer): another officer's date, newest kept |
| `Get/SetDays`, `Get/SetTemplate`, `Get/SetLogDiscipline` | The officer's own settings (`reminderDays`, `reminderTemplate`, `reminderLog`) |

UI: `UI/RemindPanel.lua` — `GuildOS:BuildRemindSub(panel)`. Store: `GuildOS.db.reminders[key] = at` (90 days).

---

## v0.3.0 additions — Audit / Raid Tools / QoL

| Function | Description |
|---|---|
| `AttunementTracker:GetGuildColumns(withKeys)` | Raid attunements that require a quest chain (readiness targets); `withKeys` adds Forever's key rows (the grid's columns, ADR-0052) |
| `AttunementTracker.CountsAsAttunement(att)` / `TierLabel(att)` | False for a Forever key row (`isKey`); the tier badge, "Key" localized (ADR-0052) |
| `AttunementTracker:GetGuildMatrix()` | (cols, rows) guild attunement matrix, sorted attuned-first |
| `GearAudit:GetGuildEnchantAudit()` | Rows of members with equipped-but-unenchanted slots |
| `GearAudit:GetEnchantableSlots()` | Slot IDs that should be enchanted, this game's (`Client.enchantSlots`) |
| `GearAudit:NeedsEnchant(slotId, item)` | Whether an equipped item in that slot should carry an enchant: the game's slot, and an off hand only as a weapon. `MissingEnchants` and the member sheet's "Not enchanted" ask it (issue #177) |
| `LootTracker:GetGuildLootEquity()` | Items received vs attendance per member (dry/over-fed) |
| `RaidTracker:GetMissedStreak(key, group, cap)` | Consecutive recent 25-man guild raids missed |
| `RaidTracker:RecentNights(days, now)` / `:RecentAttendance(keys, nights)` / `:NightsOf(sessions, from, to)` / `.NightsAttendance(keys, nights, core, away)` | The guild's raid nights of the last days (one per core and evening) and the share of its core's nights a player was at, absences left out; Bulk actions' "over the last N days" |
| `CommSystem:GetSyncHealth()` | (rows, withAddon, outdated) addon adoption / version / last sync |
| `RaidTools:GetSource()` | (list, label) raid → party → online guild fallback |
| `RaidTools:TrackedCooldowns()` / `:CooldownOfSpell(spellID)` / `:IsRaidCaster(srcFlags)` | The raid HUD's cooldowns are `COOLDOWNS`' entries with `spellIDs` (one list, audit B19); the entry a spell is a use of; whether a combat-log caster is mine, my party's or my raid's (the HUD logs nobody else) |
| `RaidTools:GetClassCounts(list)` / `:ResolveCoverage(defs, counts)` | Class tally + buff/CD coverage resolution; definitions with `tbc = true` are skipped outside TBC Anniversary (ADR-0014) |
| `GuildOS:ExportRoster()` / `:ExportLoot()` | Tab-separated exports for Sheets (English headers) |
| `GuildOS:RecordFirstSeen()` / `:GetFirstSeen(key)` | "Known to GuildOS since" tracking (no join-date API) |
| `GuildOS:CreateMinimapButton()` / `:ToggleMinimapButton()` | Draggable minimap button (angle/hide in settings.minimap) |
| `GuildOS:CreateAuditPanel(parent)` | Audit tab: attunement grid / enchant audit / sync sub-tabs |
| `GuildOS:CreateRaidToolsPanel(parent)` | Raid Tools tab: composition / cooldown coverage sub-tabs |
| `GuildOS:RefreshLootEquity(content, countText)` | Loot equity sub-view of the Loot tab |

---

## ConsumableChecker.lua

| Function | Description |
|---|---|
| `ConsumableChecker:LastCheckAt()` | When the last check was made (this session's, or the saved `lastAt`); nil when unknown. Readiness ignores a check older than 12 h or of unknown age (audit B15) |
| `ConsumableChecker:Initialize()` | Ensures consumableChecks DB table exists; on retail registers READY_CHECK and READY_CHECK_FINISHED (issue #187) |
| `ConsumableChecker:CheckRaid(quiet)` | Checks all connected raid members: TBC's five categories on Anniversary; on retail flask, food, rune (by the catalog's spell ids) and my own weapon, each raider's row with `buffs`, `missing` and `unknown` (never read: out of range, secret, in combat; the weapon only for me). `quiet` says nothing outside a raid |
| `ConsumableChecker:OnReadyCheck()` | Retail: a quiet `CheckRaid` when the ready check starts and when it ends (whoever eats in answer is read with the food on), for the screens and for the pull's snapshot |
| `ConsumableChecker:Tally(results)` | The popup's tally: `problems` (raiders missing something), `total`, `ready`, `unread` (retail: unread raiders are neither) |
| `ConsumableChecker:ReadUnit(unit)` | Retail: per category the buff's spell id (true for my weapon), false when every buff was read and none is it, nil when unknown (`Compat.UnitBuffIDs` partial or nil) |
| `ConsumableChecker:RaidVerdict(unit, key)` | The snapshot's verdict: TBC's flask-or-battle-elixir and food on Anniversary (boolean); on retail flask and food, true/false when read, else the reading `Remember`ed out of combat in the last 600 s (the ready check before the pull), else nil |
| `ConsumableChecker:Remember(key, on)` / `Recent(key)` | Retail: a raider's verdict kept in `GuildOS.State.consumables.reads` with `GetTime()`, and read back within 600 s; a nil verdict never wipes a kept one |
| `ConsumableChecker:GetUnknownCount(results)` | Raiders with something unread (retail); `/gos cons` and the popup say it apart, never as missing |
| `ConsumableChecker:UnitHasBuff(unit, spellID, nameHint)` | Scans UnitBuff(1..40), matches by spellId or name |
| `ConsumableChecker:GetLastResults()` | Returns lastCheck.results or db.consumableChecks.lastResults |
| `ConsumableChecker:GetMissingCount(results)` | Counts players with non-empty missing array |
| `ConsumableChecker:ReportToChat(channel)` | Sends missing consumables report to raid channel; nothing in an encounter's chat lockdown, which would drop it (issue #187) |

---

## SpecChecker.lua

| Function | Description |
|---|---|
| `SpecChecker:OnInspectTimeout(entry)` / `:InspectedMemberRecord(entry)` | An inspect unanswered after 3 s moves the scan on (audit R12); an inspect writes only a guildmate's record (`IsGuildmate`, audit R2) |
| `local CountTabPoints(tabIndex, isInspect)` | Sums GetTalentInfo currentRank for all talents in a tab |
| `local CollectTabTalents(tabIndex, isInspect)` | Returns array of {name,icon,tier,column,currentRank,maxRank} |
| `SpecChecker:CollectOwnSpec()` | Scans own talent tabs, builds spec record with full talent data |
| `SpecChecker:BuildSpecRecord(points, names)` | Finds max-point tab, returns spec record |
| `SpecChecker:CollectOwnTraitSpec()` | WoW: Forever: points per classic tree from the trait tree; `nil, "no-points"` / `"no-config"` / `"no-trees"` while there is nothing to read; the collector does not hold the snapshot open for them, the periodic collect picks the spec up |
| `SpecChecker:RetailSpec(unit)` | Retail: `{ tree = name, specID, role, scannedAt }` from `Compat.SpecOf`, or `nil, "no-spec"`; `CollectOwnSpec` and the inspect path use it there, and `GetSpecLabel` shows the name alone (ADR-0026) |
| `SpecChecker.ColumnPoints(nodes)` | Pure: splits `{x, points}` nodes into the three classic trees (gap > 1200 starts a tree; the three biggest groups are the trees, a stray node counts for the nearest) and returns their points left to right, or nil |
| `SpecChecker:GetSpecLabel(memberKey)` | Returns "41/5/15  (Protection)" string or nil; on retail the spec's name alone, by `SpecName` |
| `SpecChecker:SpecName(spec)` | A spec record's name as the reader says it: by `specID` through `Compat.SpecName` on retail (a synced spec arrives in the sender's language), the stored `tree` elsewhere. The roster's spec column and the raiders panel read it (issue #177) |
| `SpecChecker:ScanGroup()` | Builds inspect queue from group members |
| `SpecChecker:ProcessNextInspect()` | Pops queue, calls NotifyInspect or skips if unreachable |
| `SpecChecker:OnInspectReady()` | Reads inspected unit's talents (isInspect=true), stores spec; on retail also the inspected average item level (`Compat.InspectItemLevel`, `KeepInspectedItemLevel`) |
| `SpecChecker:KeepInspectedItemLevel(rec, ilvl)` | Retail: sets `rec.avgIlvl` unless the member's own broadcast (`lastUpdate`) is at least as new; `lastUpdate` is left alone (issue #184) |
| `SpecChecker:OnSpecChanged(unit)` | Retail, on `PLAYER_SPECIALIZATION_CHANGED` for `"player"`: after a second, `CommSystem:BroadcastMyData(true)` (it collects first); a burst sends once (issue #184) |
| `SpecChecker:Initialize()` | Registers INSPECT_READY (and PLAYER_SPECIALIZATION_CHANGED on retail), schedules own spec collection after 3s |

---

## UI/Helpers.lua — GuildOS.UI (aliased as UI in UI files)

| Function | Description |
|---|---|
| `UI:CreatePanel(parent, name, level)` | Window surface: `bg` fill with a 1px `line` border |
| `UI:CreateDarkPanel(parent, name, level)` | Darker sub-panel variant |
| `UI:CreateAccentLine(parent, thickness)` | Horizontal accent-colored texture strip |
| `UI:CreateSeparator(parent)` | Dim separator line texture |
| `UI:CreateTitle(parent, text, size)` | Window title: IBM Plex Sans SemiBold 16 in `text` (paper), no outline or shadow |
| `UI:CreateText(parent, text, size, r, g, b)` | Body or table text, IBM Plex Sans through `ApplyFont` (11px floor); paper unless a colour is given |
| `UI:CreateHeaderText(parent, text, size)` | Column header: IBM Plex Mono Medium 10 (`colHeader`) in `label` |
| `UI:CreateButton(parent, text, width, height)` | Button, secondary by default (1px `lineHi` border, paper label in Plex Sans Medium 12); 26px unless a height is given; see `SetButtonVariant`. A label that spills past it (inside 2px margins) grows it to the label + 16px, at creation and on every later `btn.label:SetText`; a label that fits leaves the width alone, and it never shrinks (issue #28) |
| `UI:CreateCheckbox(parent, labelText, size)` | 14px `well` box, 1px border, solid 8px gold mark; `checkbox.onChanged(cb, checked)` |
| `UI:CreateDropdown(parent, width, height)` | #346, ADR-0037: the one dropdown. A `CreateButton` showing the value chosen, with a drawn arrow; a click opens one shared list (`GuildOSDropdownList`, FULLSCREEN_DIALOG, `StylePopup`) anchored under it, ten rows tall then scrolled; a row click chooses, a click outside (a transparent sheet under the list), Escape (UISpecialFrames) or the button hiding closes it. No typing. `dd:SetOptions({ { value, text, color?, disabled? } })`, `dd:SetValue(v)` (silent), `dd:GetValue()`, `dd:Select(v)` (sets and calls `dd.onSelect(dd, v)`), `dd:SetPlaceholder(text)`, `dd:Open()` / `dd:Close()`. Use it wherever a control picks one of more than two values, never a button that cycles |
| `UI:DropdownOpenFor()` / `UI:CloseDropdown()` | #346: the dropdown whose list is open (nil when none); close it from code |
| `UI:AttachSaveButton(editBox, onSave, opts)` | An inline Save button sharing Enter's commit. `opts.state` (#346): it reads "Saved" and is disabled until the text is typed in, then "Save" until the commit |
| `UI:CreateCloseButton(parent)` | × in `label`; paper on a `popup` square with a `lineHi` border when hovered |
| `UI:SkinScrollBar(scrollFrame, scrollName)` | Hides the default buttons; 8px `well` track, `lineHi` thumb (`label` on hover) |
| `UI:CreateScrollFrame(parent, name)` | UIPanelScrollFrameTemplate + child + skinned scrollbar |
| `UI:CreateIcon(parent, size, iconPath)` | Bordered icon frame with inner texture |
| `UI:SetIconQuality(iconFrame, quality)` | Sets icon border color to quality color |
| `UI:CreateProgressBar(parent, width, height, ramp)` | Progress bar with frame:SetProgress(value) method. `textSoft` while in progress, ok when complete; `ramp = true` for scores that can be bad (ok ≥80%, warn ≥60%, danger below) |
| `UI:CreateStatusLine(parent, size)` | #597: an action's result where it was clicked. `line:Ok(text, quiet)` prints it and shows it green for `UI.STATUS_OK_SECONDS` (4); `line:Fail(text, quiet)` prints it and shows it red until the next result; `line:Clear()`, `line:Active()`, `line.onChange(line)`. `quiet`: shown, not printed. On a card, `card:Status()` (UI/Forms.lua) adds it as a row only while it shows |
| `UI:CountOf(shown, total, surface)` | #597: "x of y" as the roster counts a filtered list (`L["%s of %d"]`, `shown` in the strong ink of `surface`'s wood or paper). Every filtered list's count |

---

## UI/RosterFrame.lua

| Function | Description |
|---|---|
| `frame:RefreshRoster()` | BuildMemberList → UpdateSortIndicators → UpdateRows → UpdateStats |
| `frame:BuildMemberList()` | Queries GetGuildRosterInfo, merges db.members, sort/filter |
| `frame:UpdateSortIndicators()` | Sets sort arrow text on active sort column header |
| `frame:UpdateRows()` | FauxScrollFrame offset + populates VISIBLE_ROWS rows |
| `frame:UpdateStats()` | Updates member/online/addon-user counts |
| `CreateRosterRow(parent, rowIndex)` | Creates a single roster row with all column text fields |
| `UpdateRosterRow(row, data, i)` | Populates row: class color, ilvl, attunements, attendance |
| `ShowRowTooltip(row)` | Shows rich hover tooltip with spec, gear, attunements, wishlist |
| `GuildOS:ShowMemberContextMenu(_anchor, memberData)` | Opens right-click context menu for a member row |
| `GuildOS:ToggleColumnsPanel(anchor)` / `HideColumnsPanel()` | The Columns panel (#178): a box per column `offered` to this reader, the shown ones in order with ▲▼, Restore defaults; every change re-lays out every roster panel (`UI:Relayout`) |

`COLUMNS` is every column there is (#178). A column with `value(data, ctx)` fills `data.cols[key]` in `BuildMemberList`, only when shown or sorted by, and sorts generically, an empty cell last; one with `text(v, data)` draws in a plain cell (`row.textCells`); `prepare(ctx)` builds a per-refresh index; `offered()` hides it from readers who may not see it. Priority follows the reader's order (`ChosenColumns`), so the rightmost goes first; only Member is required.

## RosterColumns.lua — GuildOS.RosterColumns (issue #178)

| Function | Description |
|---|---|
| `RosterColumns:Visible(offered)` | The shown column keys in order (`GuildOSDB.rosterColumns`, the account's; nil = `DEFAULT`), skipping any `offered(key)` refuses. Anything stored but a list of strings reads as the default; repeats and `name` are dropped |
| `RosterColumns:SetShown(key, on)` | On appends at the end, off removes; `name` is refused |
| `RosterColumns:Move(key, delta, offered)` | One place left or right, past columns not offered; stops at the ends |
| `RosterColumns:Reset()` | Back to the default (stores nil) |

Also: `Compat.CanViewOfficerNote()`, `GearAudit:MissingEnchants(gear)` (slot names; shared with the audit), `RaidTracker:GetAttendance25ManPercent(key, group, totals)` (optional per-core memo), `UI:Relayout(container)` (now if visible, else on next show).

---

## UI/FeaturePanels.lua

| Function | Description |
|---|---|
| `GuildOS:CreateRaidsPanel(parent, _mainFrame)` | Creates Raids tab with session scroll + attendance scroll |
| `GuildOS:RefreshRaidsPanel(...)` | Rebuilds grouped session list and attendance table |
| `GuildOS:CreateLootPanel(parent, _mainFrame)` | Creates Loot History tab with column headers + scroll |
| `GuildOS:RefreshLootPanel(content, countText)` | Rebuilds loot history rows |
| `GuildOS:CreateTrialsPanel(parent, _mainFrame)` | Creates Trial Members tab, with the guild's trial length box and the new-members switch on top (#249) |
| `GuildOS:RefreshTrialsPanel(parent)` | Rebuilds trials list with expandable detail rows: ready to review first (gold wash, "READY TO REVIEW"), approve/deny on every unresolved trial |
| `GuildOS:CreateSettingsPanel(parent, _mainFrame)` | Creates Settings tab with scroll content area |
| `GuildOS:RefreshSettingsPanel(content)` | Populates settings: module toggles, LM options, test functions |
| `GuildOS:ShowWishlistFrame()` | Creates or shows personal wishlist standalone frame |
| `GuildOS:RefreshWishlistFrame()` | Rebuilds wishlist FauxScroll rows |
| `GuildOS:CreateRecruitmentPanel(parent, mainFrame)` | Creates Recruitment tab panel |
| `GuildOS:CreateWishlistGuildPanel(parent, mainFrame)` | Creates Guild Wishlist tab panel |

---

## UI/MemberDetail.lua

| Function | Description |
|---|---|
| `GuildOS:ShowMemberDetail(memberData)` | Creates (once) or reuses DetailFrame, calls PopulateDetail |
| `local CreateDetailFrame()` | Creates detail window: title bar, scroll content area |
| `local PopulateDetail(frame, data)` | Populates spec/talents/stats/gear/profs/attunements/notes/alts |
| `local CreateSectionHeader(parent, text, yOff, width)` | Gold section header with accent underline |
| `local CreateGearRow(parent, slotId, item, yOff, width)` | Gear slot row with icon, quality name, gems, enchant |
| `local CreateProfessionRow(parent, prof, yOff, width)` | Profession row with name, level, progress bar |
| `local CreateAttunementRow(parent, att, yOff, width)` | Attunement row with tier badge, status, progress bar |
| `local CreateTalentViewerFrame()` | Compact talent tree viewer with tab buttons and icon grid |
| `GuildOS:ShowTalentViewer(spec, playerName, classToken)` | Opens talent tree viewer for a spec record |

---

## UI/ManagementPanel.lua

| Function | Description |
|---|---|
| `GuildOS:CreateManagementPanel(parent, _mainFrame)` | Builds the "Liderança" tab: sub-tab bar + 5 sub-panels (ranks/inactive/suggest/motd/log) |
| `parent.RefreshActive()` | Re-runs the refresh of the currently visible sub-panel (called by GuildManager:RefreshUI) |
| `local BuildRanksSub(panel)` | Roster list with ▲/▼ promote/demote per row → returns refresh fn |
| `local BuildInactiveSub(panel)` | Inactivity report with day threshold + Remover (kick) per row |
| `local BuildSuggestSub(panel)` | Trials-ready (Aprovar/Negar) + promotion candidates (Promover) |
| `local BuildMotdSub(panel)` | MOTD + Guild Info editors, permission-gated |
| `local BuildLogSub(panel)` | Action log list + Limpar button |

---

## UI/RecipesPanel.lua

| Function | Description |
|---|---|
| `GuildOS:CreateRecipesPanel(parent, _mainFrame)` | Searchable guild recipe browser with FauxScroll, prof filters, whisper |
| `local RefreshResults()` | Queries RecipeTracker:Search, updates state.results |
| `local CreateFilterButton(profName, anchorTo)` | Profession filter button with icon |
| `local RebuildFilterButtons()` | Hides old and recreates filter buttons |
| `local CreateRow(index)` | Single recipe row: status dot, name, prof icon, crafters, whisper |
| `panel:UpdateRows()` | Updates VISIBLE_ROWS from FauxScroll offset + state.results |

---

## UI/RaidHUD.lua

| Function | Description |
|---|---|
| `GuildOS:CreateRaidHUD()` | Floating raid CD tracker frame |
| `GuildOS:UpdateRaidHUDVisibility()` | Shows/hides HUD based on module flag + TBC Anniversary (`GuildOS.Client.isAnniversary`) + IsInRaid + IsLeaderOrAssist |
| `GuildOS:ShowConsumablePopup()` | Creates or shows consumable check popup |
| `local FormatTime(s)` | Formats seconds as "Xm Ys" or "Xs" |
| `local IsLeaderOrAssist()` | Returns true if raid leader or officer rank ≥ 1 |
| `local ScanRaidRoster()` | Wipes and rebuilds _raidMembers from GetRaidRosterInfo |
| `local UpdateRow(row)` | Updates a HUD CD row's player text with remaining cooldowns |
| `local BuildHUDRows(f)` | Rebuilds all CD rows from current raid roster |
| `local BuildConsPopup(f)` | Builds consumable grid rows in popup frame |

---

## v0.57 — Professions on WoW: Forever (#31)

Forever only: `Data/ProfCatalogForever.lua`, `Modules/Professions.lua` and `Modules/ProfSync.lua` return at
once on Anniversary. See ADR-0022 and `docs/superpowers/specs/2026-09-27-professions-foundation-design.md`.

| Symbol | Description |
|---|---|
| `Compat.GetProfessions()` | Spell-book indices of the player's professions (two primaries, First Aid, Fishing, Cooking…), nils included |
| `Compat.GetProfessionInfo(i)` | `name, icon, rank, maxRank, numSpells, spellOffset, skillLine, …` for a `GetProfessions` index |
| `Compat.IsPlayerSpell(id)` | Boolean; on Forever it answers for a recipe with the window closed |
| `Compat.TradeSkillLearned()` | `line, { learned recipeIDs }` of the open window — only the player's own, settled view |
| `Compat.RecipeLine(recipeID)` | The parent skill line of a recipe (`GetTradeSkillLineForRecipe`'s third return) |
| `Compat.GuildMemberProfessions()` | `{ { name, lines = { skillLine… } } }` from the Communities roster, addon or not; secret fields skip the member |
| `Compat.GuildChatStreams()` | The guild club's channels this player can read, `{ { id, name, kind } }` with kind `guild`, `officer` or `other` (General and Discord left out); nil without a guild club, `nil, "locked"` in a chat lockdown (#126) |
| `Compat.GuildChatHistory(max, streamId)` | The last `max` lines of a channel (nil = /g), oldest first, as `{ t, n, c, m }`; deleted and secret messages left out; nil without a guild club, `nil, "locked"` in a lockdown |
| `Compat.WatchGuildChat(on, streamId)` | `FocusStream` / `UnfocusStream`; works in a lockdown, /g by its remembered id |
| `Compat.RequestOlderGuildChat(count, streamId)` | Older lines before the newest range's oldest, or the recent ones (`nil` id) when nothing is held; nothing in a lockdown |
| `Compat.SendGuildStream(streamId, text)` | `C_Club.SendMessage` to a channel the guild made; false when it is no longer listed |
| `Compat.IsGuildClub(clubId)` | True when a club event is the guild's club; false for a secret id |
| `Compat.InChatLockdown()` | Forever's chat lockdown; false on a client without one |
| `GuildChat:Streams()` / `:Entries(stream)` / `:Watch(on, stream)` / `:Send(text, stream)` | The Chat tab's model (#124, #126): channels, lines (server first, the /g log as fallback, nil in a lockdown), focus counted across feeds, sending to /g, /o or a made channel |
| `Compat.DiscordSpeaker(info)` / `Compat.DiscordText(info, text)` | A line said on the guild's linked Discord (Blizzard's guild Discord bridge; its author has no character name): named as the game names it (last character played, or the Discord name), its text as the game shows it. `GuildChatStreams` lists the Discord channel as kind "discord" right after /g; the Hall card reads it too |
| `GuildOS:CreateGuildChatFeed(parent)` | The chat feed (`UI/CommunityPanel.lua`) with a tab per guild channel, built by Guild > Chat and the Now card; returns its refresh |
| `GuildOS.ProfCatalog` | Generated by `tools/prof_catalog.py <build>`: `build`, `F` (field indices), `professions[line] = { child, primary, en }`, `specs[spellID] = line`, `stations[focusID] = name`, `byLine[line] = { recipeIDs }`, `recipes[recipeID] = { line, yellow, grey, out, outCount, enchant, reqSkill, spec, focus, src, recipeItem, category, reagents }` |
| `Professions.OwnKey()` | The player's member key |
| `Professions.IdList(t, cap)` | Sorted, de-duplicated copy of a list of positive integer IDs, or nil (not IDs, or past `cap`) |
| `Professions.Hash(recipes, extra)` | Adler-32 of the sorted IDs; what a summary announces and a list must match |
| `Professions:Scan()` | Reads the player's lines (`GetProfessionInfo`), specialization and recipes (`IsPlayerSpell` over `byLine`); true when the record changed, then schedules a summary |
| `Professions:ReadWindow()` | The own window's learned recipes the catalog lacks become the line's `extra` |
| `Professions:ReadNative()` | At most once a minute: members without an addon record get the roster's profession lines, no rank |
| `Professions:Get(key)` / `:KnowsRecipe(key, id)` / `:CraftersOf(id)` / `:Members(line)` | Queries on `db.professions`; `CraftersOf` uses a cached inverted index rebuilt on change |
| `Professions:OwnSummary()` / `:OwnLine(line)` | What `ProfSync` sends |
| `Professions:ApplySummary(key, p)` | A guildmate's summary (validated, capped); returns the lines whose list it still needs, nil when malformed |
| `Professions:ApplyList(key, line, h, recipes, extra)` | Stores a list only if it hashes to `h` and `h` is the latest summary's, and it is not held yet |
| `Professions.KeyFor(name)` | Member key for a roster name or a sender, by the roster's rule: the name's suffix, else the client's realm |
| `Professions:AddLearned(recipeID)` | `NEW_RECIPE_LEARNED`: a recipe the catalog lacks goes to its line's extra, then a scan |
| `Professions:LegacyList(key)` | `{ name = en, rank, maxRank, isPrimary }` for a member (no rank if native), or nil; the roster and `GetMemberRecord` fall back to it |
| `Professions:Project(key)` | Legacy adapter: `db.recipes[key][en]` (`{ name, itemId, spellId }`) only — it never creates a `db.members` row; a pending list shows the previous one |
| `Professions:OwnLegacyList()` | The player's own list for `DataCollector:CollectProfessions`; scans first if needed, never nil |
| `ProfSync:PublishSummary()` / `:ScheduleSummary(delay)` | `sum` on GUILD; after 10s of quiet following a change (a later change pushes it back), every 600s, and on `ask` |
| `ProfSync:SenderKey(sender)` | Member key of a sender in the guild roster, from the sender only; nil otherwise |
| `ProfSync:OnEnvelope(env, sender)` | `sum` → apply + `req` (re-asked after 120s); `ask` → own summary; `req` → aggregated 3s; `list` → `ApplyList` |
| `ProfSync:FlushLine(line)` | One `list`: whisper for one requester, GUILD for several |
| `tools/prof_catalog.py` | No args: self-test on `tools/prof-catalog-fixture/`; `<build> [--cache dir]`: writes the catalog from wago.tools DB2 |
| `tools/professions.lua` | Harness: Compat, collection, native, sync, integration points, the real catalog, Anniversary |

---

## v0.58 — Profession directory on WoW: Forever (#33)

Forever only (`Modules/ProfDirectory.lua`, `UI/ProfessionsPanel.lua` return at once on Anniversary). Reads only.

| Symbol | Description |
|---|---|
| `ProfDirectory.Lines()` | Catalog profession lines: primaries, then secondaries, each by localized name |
| `ProfDirectory.DisplayName(line)` | `L[en]` for a line (pt-BR names in `Locales/ptBR.lua`) |
| `ProfDirectory.RecipeName(id)` | Localized recipe name via `Compat.GetSpellInfo`, cached once resolved; `"#id"` until then |
| `ProfDirectory.Coverage(line)` | `{ total, covered, crafters }` |
| `ProfDirectory.RecipeRows(line, mode, query)` | Catalog recipes (every line when nil, each once) filtered by `mode` (`all`/`guild`/`gaps`) and a plain, case-insensitive query; sorted by yellow rank, then name |
| `ProfDirectory.MemberRows(line)` | `{ key, name, class, online, rank, max, spec, count, native }`, ranked first, native last |
| `ProfDirectory.Roster()` | `key -> { name, class, online }` from the guild roster, read once per call |
| `ProfDirectory.ItemRecipes(itemID)` | Catalog recipes creating an item (map built once per catalog) |
| `ProfDirectory.CraftersForItem(itemID)` / `CraftersForSpell(spellID)` | RecipeTracker's `{ { playerName, playerKey, class, profName } }` or nil; `RecipeTracker:GetCraftersFor*` route here on Forever |
| `ProfDirectory.Reagents(id)` | `{ { itemID, count } }` |
| `GuildOS:CreateProfessionsPanel(parent, win)` | The Professions tab on Forever: profession rail with coverage, Recipes / Crafters views, search, All / In the guild / Nobody crafts filters, recipe card with reagents, source, requirements and whisper buttons |
| `tools/professions-panel.lua` | Builds the panel under a permissive frame stub and drives it like a user |

## v0.58 — Professions in the companion export (#35)

| Symbol | Description |
|---|---|
| `CompanionExport` payload v7 | Each member row carries `crafting` on WoW: Forever (`craftingFor(key)`): `[{ line, rank, max, spec?, recipes }]` for an addon record, `[{ line, native = true }]` for a guild-roster-only one; absent without a profession model or a record |

## v0.59 — The look, read in the barber's chair (#37)

Forever only (`Modules/Look.lua` returns at once on Anniversary).

| Symbol | Description |
|---|---|
| `Look.Read()` | The barber's chair's current choices as `{ {optionID, choiceID}, ... }`, one per option, by option, at most 32; nil outside the chair |
| `Look:Keep(look)` | Keeps a look on the player's own `db.members[key].look` (and `db.myData`), prints one line and forces a broadcast, once per change |
| `Look:Initialize()` | Keeps `Look.Read()` a frame after `BARBER_SHOP_OPEN`; hooks `C_BarberShop.ApplyCustomizationChoices` to read what is being bought and keeps it on `BARBER_SHOP_APPEARANCE_APPLIED` (the game stands the player up before that event) |
| `DataCollector:GetBroadcastData()` | Carries `look`; receivers keep it through the generic merge |
| `CompanionExport` payload v8 | Each member row carries `look` when the record has a list |
| `tools/look.lua` | Drives the module through a stubbed chair: read, keep, quiet repeat, a preview is not kept, a purchase kept after the chair is gone, no erase, cap, Anniversary |

## RecruitEngagement.lua

| Function | Purpose |
|---|---|
| `RecruitEngagement:GetAggregate(now)` | Rows and totals for the engagement screen: the reports received over GUILD, with the viewer's own built locally by `_OwnPacket` (CommSystem drops one's own messages, so the echo never carried it; issue #51). Shown, never stored |
| `RecruitEngagement:BroadcastStats()` | Sends `_OwnPacket` over GUILD (`RECRUIT_STATS`), answering a REQUEST |
| `RecruitEngagement:NoteInvite(by, target, t, tol)` | Keeps one invite the guild's record shows (the game's Guild Log through `GuildEventLog:Merge`, or this client's own "You have invited X" line, `_OnSystem`) in `db.recruitSeenInvites`, 90 days, the same invite seen twice once |
| `RecruitEngagement:_Recruits(events, now, keyOf)` | Pure: per inviter, the audit log's `join` lines that name an `author` (this week, last week, 90 days, by day), each member's join once; and whether any inviter is known |
| `RecruitEngagement:_SeenInvites(list, now, keyOf)` / `_AddSeenInvite(list, inv, now)` | Pure: invites per inviter by week; add with dedupe (inviter, member, within the tolerance), 90 days, cap 1000 |
| `RecruitEngagement:_Aggregate(store, now, ev)` | Pure: rows for every member who reported or whom the guild log credits; invites and joins the greater of self-report and log (never the sum), `recruited` the 90-day total; sorted by `recruited`; totals with `top` recruiters. `GetAggregate` adds `totals.noLog` (no inviter known and `Compat.HasGuildEventLog` false) |
| `GuildEventLog.Events(list, now, norm)` | Also returns every invite of the log (`{ by, target, t, tol }`) as its second value, which `Merge` hands to `NoteInvite` |

## Style.lua — GuildOS.Style (issue #122)

| Function | Description |
|---|---|
| `Style:Has(id)` / `Available()` / `Current()` / `Name(id)` / `Description(id)` | Two styles: `guildos` (default, today's flat look) and `forever` (the WoW: Forever client's `-c60` atlases), offered only when `C_Texture.GetAtlasInfo` answers for its key atlases |
| `Style:Choose(id)` / `Apply(id)` | Save the account's choice in `GuildOSDB.style`; `Apply` also offers the reload (`GUILDOS_STYLE_RELOAD`). Unknown or unavailable ids are refused and said |
| `Style:Resolve()` | At `Initialize`: the saved style if the client draws it, else `guildos`, said once. `forever` re-points `GuildOS.Colors` in place (`GuildOS:RepointColors`, Data.lua) and sets `Style.gameFont`, which `ApplyFont` honours |
| `Style:Paint(frame, role)` | Roles `window`, `titlebar`, `panel`, `well`, `popup`, `input`. `guildos` paints today's backdrops; `forever` builds nine-slices (`frame.__nine`) and three-slices (`frame.__three`) of the client's art for `window`, `popup` and `input`; `panel` and `well` paint flat with the palette's bronze line, and `titlebar` paints nothing (returns `"none"`): the metal frame's top edge is the bar (#148). A missing atlas paints flat and is recorded once |
| `Style:SkinButton/UnskinButton/ButtonState/SkinTab/TabState/SkinCheckbox/SkinClose/SkinScrollBar` | The controls, called by the Helpers (whose API did not change); no-ops in `guildos`. On `forever` only a `primary` button takes the red button art (`SetButtonVariant` skins and unskins it); every other button is the flat one (#148) |
| `Style:PreviewRows()` / `ShowPreview()` | `/gos style preview` (UI/StylePreview.lua): every Forever piece labelled with its atlas, the missing ones marked |

Atlases are named by ELEMENT (`UI-Frame-Metal-CornerTopLeft`); Forever resolves an element to its `-c60` member, whose own name `GetAtlasInfo` does not answer. `tools/style.lua` checks every name against `tools/data/forever-atlas-elements.txt` (build 1.60.1.70245; " *" marks the ones Anniversary lacks, which `Style.KEY_ATLASES` must be). `tools/window-shell-forever.lua` runs the one-window harness under the Forever style.

## CallToArms.lua — GuildOS.CallToArms (issue #108)

| Function | Description |
|---|---|
| `CTA:Templates()` / `Template(id)` | The five ready-made kinds (worldboss, pvp, defend, event, rally) then the officer's own (`db.cta.templates`, cap 12) |
| `CTA:SaveTemplate(name, text, kind)` / `DeleteTemplate(id)` | An officer's own template; name and text sanitized (no escape codes), kind falls back to rally |
| `CTA:Send(templateId, text)` | Officers only, one call per 60s (`db.cta.lastSent`, survives /reload): publishes `cta`/`call` with kind, title, text ({zone} filled with the caller's zone), zone and map position; posts a guild chat line first unless `ctaChat` is off (pcall; needs the click or slash behind it on Forever) and the call carries `chat = true` when it went; the caller gets the popup too (#110) unless their popups are off or `Quiet()` holds, and it counts for the 10s popup gap |
| `CTA:OnSync(env, sender)` | `call`: dedupe by id, drop calls older than 10 min or stamped over 5 min ahead and a second call from one sender inside 30s, sanitize every field, map position kept only inside 0-100, unknown kind = rally, then `Alert`. `going`: counts the sender once, and a repeat repaints nothing |
| `CTA:Alert(e)` | Muted kind: nothing. Popups off, quiet in an instance/combat (`ctaQuiet`), or another popup inside 10s: a chat line, skipped when the caller's own guild line went (`chat`). Else the popup |
| `CTA:ShowPopup(e)` / `Answer(id)` | One popup at a time (newest wins, hides after 30s, sound unless `ctaSound` is off); "On my way" publishes `cta`/`going` once, and is hidden on the caller's own call |

`cta` is in `SyncService.OFFICER_DOMAINS` (only an officer over GUILD may call); `going` is in `MEMBER_ACTIONS.cta` — member actions are keyed by domain and taken only over GUILD, or a member's `guildcfg` dressed as an RSVP made them an officer. The Guild hub's "Call to Arms" sub-tab (`BuildCallToArmsSub`) sends, lists recent calls with their own "On my way", and holds each player's settings; its rows flow and wrap (`flow`), and it repaints only while visible; `/gos cta [type] [message]` sends or opens it.

## Retail content, elsewhere (issue #184)

| Symbol | Description |
|---|---|
| `Alliance:SpeakerInfo(name)` | A speaker in the alliance room: an ally's from the site's directory, one of ours from the synced record (the spec through `SpecChecker:SpecName`) or the roster (the allied whisper sync that carried specs is gone, audit #448) |
| `Exporter:RosterData()` / `ReadinessData()` / `GuildOS:ExportRoster()` | The Attunements / Attune column only with `GuildOS.AttunementTracker`, MissingConsumes only with `GuildOS.ConsumableChecker`; `ExportRoster` is the Audit > Sync tab's text |
| `GuildOS:MemberStatCells(stats)` | UI/MemberDetail.lua: the member sheet's cells as `{ label, text, color }`, the client's list (retail: HP, the primary stat the member sent, STA, the four ratings in percent); a value that is not a number shows 0, stats that are not a table draw nothing (issue #184) |
| Ban checks outside BanList | The keyword whisper (`author`), the invite popup's click (`e.full`) and the /who scanner (`cand.full`, /who's `fullName`) hand `IsBanned` the whole name (issue #184) |
| The leftovers' gates | A trial's attunement progress (member sheet, trials list), the officer's linked-characters note, the readiness raid target and its ATTUNE column ask `GuildOS.AttunementTracker`; the "no consumables" penalty (raid settings, a core's penalties, the attendance tooltip, the session detail's NO CONS column) and readiness's CONSUMES column ask `GuildOS.ConsumableChecker`; `/gos attune dumpquests` and `/gos resscan` say "Not available on this client." without their module |

## Retail on guildos.me (issue #182)

| Symbol | Description |
|---|---|
| `CompanionExport` payload v10 | Retail's: `game = "RETAIL"`, `region` (`Compat.Region`), `guildKey` and `realm` from `GuildOS:GuildRealm()` (never the exporter's), each session's `difficulty` (14, 15, 16). Forever and Anniversary send v9's bytes under `v = 10`. The enchant summary asks `GearAudit:NeedsEnchant` |
| `Companion:Refused()` | Why this client publishes nothing, or nil: on retail, a region the site has no world for. `BuildPayload`/`Build` return it as their error; the Web panel shows it |
| `CompanionImport:Parse(raw)` | GOSROST v3: the roster's `difficulty`. On retail each member's and signup's `name` is its `Name-Realm` key, the same on every officer's client (the calendar's list of answers matches across connected realms); it is cut by `PlainName` only to invite |
| `CompanionImport:RaidFor(instanceKey, when, difficulty)` | The planned raid covering the night; when the night and the planned raid both have a difficulty they must agree (retail) |
| `CompanionImport:Rescued(roster)` / `InviteAll()` / `OrganizeGroups()` | `Rescued` maps a signup's name to the name the guildmate is kept by (`Name-Realm` on retail; a name two connected realms have is not rescued). On retail the invite and the groups know who is in the raid by name and realm; a raid member the client keeps secret is passed over |
| `RaidTracker.RAID_KEYS` | Midnight's four raids by map id: 2912 `midnight-voidspire`, 2939 `midnight-dreamrift`, 2913 `midnight-queldanas`, 3004 `midnight-abyss` |
| `GuildOS.JsonDecode(s)` | The addon's one JSON decoder, in Core/Utils.lua so every client has it: SoftRes (absent on retail) reads Gargul's JSON with it, the companion import the site's |
| `tools/retail-site.lua` | Payload v10, GOSROST v3 back into the game, the invite, the groups, the difficulty match and GOSCORE's home realm, under a retail client on a connected realm, with the modules loaded in TOC order (SoftRes absent) |

## Retail: consumables, Mythic+ and the Great Vault (issue #187)

| Symbol | Description |
|---|---|
| `Compat.UnitBuffIDs(unit)` | A unit's buff spell ids and whether the list is all of them (`C_UnitAuras.GetBuffDataByIndex`): a secret aura or id is passed over and the list is partial, as it is when a forty-first buff is there; nil (nothing read) in combat, while `C_Secrets.ShouldAurasBeSecret()`, for a secret unit token, without the API, or when the unit shows no buff at all |
| `Compat.MainHandTempEnchant()` | Retail: whether my main hand has a temporary enchant (`GetWeaponEnchantInfo`); nil elsewhere, in combat or secret |
| `Compat.RequestMythicPlus()` | Retail: `C_MythicPlus.RequestMapInfo()`; CHALLENGE_MODE_MAPS_UPDATE answers |
| `Compat.MythicPlus()` | Retail: `{ rating, key = { map, level } }` (`C_ChallengeMode.GetOverallDungeonScore`, `C_MythicPlus.GetOwnedKeystone*`), the key left out when none is held; nil elsewhere, or when anything is secret |
| `Compat.ChallengeMapName(map)` / `Compat.RatingColor(score)` | A Mythic+ dungeon's name in the reader's language (`GetMapUIInfo`); a rating's colour as r, g, b (`GetDungeonScoreRarityColor`) |
| `Compat.WeeklyActivities()` | Retail: the Great Vault's raid, dungeon and world slots as `{ row, progress, threshold, level }` (`C_WeeklyRewards.GetActivities`, rows by `Enum.WeeklyRewardChestThresholdType`, 12.1.5's 3/1/6 without it); nil before the activities arrive or when any field is secret |
| `Compat.WeekStart()` | When this week began by the server's clock (`C_DateAndTime.GetWeeklyResetStartTime`), or nil. The Great Vault's "this week", the game's own; the lockout week is `RaidTracker:GetWeekNum`/`WeekStart`'s table (guildos-web#199) |
| `GuildOS.ConsumableCatalog` | Data/ConsumablesRetail.lua, generated by `tools/consumable_catalog.py` from 12.1.5.70448: `flask`, `rune`, `food` buff spell ids, retail only |
| `MythicPlus:Initialize()` / `OnEvent(event)` | Registers CHALLENGE_MODE_MAPS_UPDATE (sets `GuildOS.State.mythicPlus.ready`), CHALLENGE_MODE_COMPLETED and WEEKLY_REWARDS_UPDATE (sets `vaultReady`); each schedules one member broadcast 2 s later |
| `MythicPlus:Collect()` | My `mplus` (only once the season's data has arrived) and my vault summed and stamped (only once the vault's has); `CollectMyData` keeps the old value for whichever is nil |
| `MythicPlus:SumVault(slots, at)` | `{ at, raid/dungeon/world = { n, best } }`: slots open and the best level (a raid by difficulty rank, LFR lowest) |
| `MythicPlus:Rating(mplus)` / `KeyLevel(mplus)` / `KeystoneText(mplus)` | A stored record read defensively: the rating, the key's level, "<dungeon> +N" in the reader's language |
| `MythicPlus:VaultCells(vault, weekStart)` | The sheet's three cells `{ label, text }` ("2/3 · H", "+12", "Tier 8"); nil, "old" for a vault from before this week's reset |
| Roster column `mplus` | UI/RosterFrame.lua: the rating in the game's colour and the key's level, offered only with `GuildOS.MythicPlus`; not in `RosterColumns.DEFAULT` |
| Member sheet | UI/MemberDetail.lua: MYTHIC+ (rating, keystone) and GREAT VAULT, only with the module and the member's own data |
| `Readiness:GetReport(targetShort)` | `missCons` is the count known missing, nil when nothing was read (never "all missing"); a raider is matched by key, and only off retail by name too (issue #187) |
| `tools/retail-consumables.lua` / `tools/retail-mplus.lua` / `tools/consumable_catalog.py` | The harnesses and the generator (its self-test runs on `tools/consumable-catalog-fixture/`) |

## Retail loot distribution (issue #185)

| Symbol | Description |
|---|---|
| `GuildOS:LootSystemsHere()` / `LootSystemLabel(sys)` | The loot systems this client offers (TMB, Classic only, is `retail = false`), and a system's button name: on retail "rolls" is "Free roll" |
| `GuildOS:PublishLootSystem()` / `OnLootSystemSync(env)` | Retail only: an officer's loot system goes out on `guildcfg`/`lootsys`, stamped (`settings.lootSystemAt`) when it changes and again with the officer threshold on the regular sync; every client keeps the newest stamp, and two in one second settle on the same system everywhere; a system retail does not offer, or a secret, is turned away. Forever keeps it each client's own |
| `GuildOS:DisplayKey(key)` | Core/Utils.lua: a guildmate's key as it reads on screen: the name alone on this character's realm, the whole `Name-Realm` otherwise (the loot council's names, issue #185) |
| `GuildOS:IsGuildmate(playerKey)` | Core/Utils.lua: whether a whole key is on the guild roster (`Compat.FindGuildRosterIndex`, then `KeyOfRosterName`): a connected-realm guildmate is, a namesake from elsewhere is not. LootTracker and TradeCouncil use it |
| `Points:MakeEntry(...)` | On retail the entry's `name` is the whole key, as the loot history names a guildmate |
| `Points:KeyOf(name)` | The key a name typed in the points window means: `KeyOfRosterName` on retail (a realm typed is kept, none is this realm's), `GetPlayerKey(name, GetRealmName())` elsewhere, as before |
| `Points:OnBossKill(name)` | Awards nothing while the pool is not set up (the module switched off, so never initialized) |
| `Compat.JournalLoot(journalInstanceID)` | Retail: a raid's loot from the Encounter Journal, `{ { itemID, name, link, encounterID, boss } }`, every class's (`EJ_SetLootFilter(0, 0)`, slot filter reset), plus whether every row had its name, and the raid's name. Nothing while the journal is open ("busy"); the class and slot filters and the instance (and boss) the journal last showed are put back. Nil without the journal |
| `Wishlist.JOURNAL_RAIDS` / `LoadJournal(force)` / `OnJournalData()` | Midnight's raids by journal instance (1307, 1314, 1308, 1320), read into `Wishlist.catalog`; read again 2 s after `EJ_LOOT_DATA_RECIEVED` until every list is whole |
| `Wishlist:CatalogEntry(itemId)` / `ItemFacts(itemId)` | The journal's `{ name, link, raid, boss }`; an item's name, link and quality, the client's when cached, else the journal's (quality from the link's `\|cnIQn:`, else 4). The wishlist and prio searches use it |
| `Wishlist:ListFor(key, name)` | A guildmate's synced list: by the whole key on retail, by the name elsewhere. The roster tooltip uses it |
| Retail wishlist keys | `BroadcastMyWishlist` sends my whole key as the name; `HandleWishlistBroadcast(sender, data, channel)` files a list under its sender's whole key (`KeyOfRosterName(sender)`), never the name it carries, and only from a guildmate over GUILD (CommSystem passes the channel) |
| `Compat.TradeSeconds(text)` | The seconds a trade-time line names, read with the client's own duration strings (`INT_SPELL_DURATION_*`, `D_*`; every `\|4` plural form, longest first, lower case); nil when nothing can be read |
| `Compat.TradeTimeLeft(bag, slot)` | `"timed"` with the seconds and the line (the tooltip's `TradeTimeRemaining` line, `C_TooltipInfo.GetBagItem`), `"free"` when not bound, `"bound"` when no longer tradeable; nil without the retail tooltip data, for an empty slot, or a secret |
| `Compat.TradePartner()` / `TradeItemLinks()` / `IsTradeComplete(type, msg)` | The trade window's other player (`UnitName("NPC")`), what I put in its six slots (`GetTradePlayerItemLink`), and whether a `UI_INFO_MESSAGE` is "Trade complete." (`LE_GAME_ERR_TRADE_COMPLETE`, else `ERR_TRADE_COMPLETE`) |
| `Compat.EquipLoc(item)` / `Compat.SendChatMessage(text, chatType)` / `Compat.RandomRoll(low, high)` | An item's equip location with no cache (`GetItemInfoInstant`); a chat line through `C_ChatInfo.SendChatMessage`, else the global, never in a chat lockdown (false then); the server's `/roll` |
| `TradeCouncil` (Modules/TradeCouncil.lua) | Retail only. Prefix `GuildOSTC` over RAID: `O\|id\|free\|secs\|drop\|link`, `A\|id\|choice\|link`, `W\|id\|winner`, `X\|id`, `D\|id\|winner\|by`; only a guildmate's message (`IsGuildmate`), never a secret, a link only when it is one item link (no control character; colour `\|cffRRGGBB` or `\|cnIQn:`; inside the brackets no `\|` but the crafted-quality atlas at a chat icon's size, and no bracket). An incoming offer is a free roll only when this client's loot system is; its drop time is believed only within two hours and a minute back to now, else the offer's. State in `GuildOS.State.tradeCouncil` (the offers, each with its `awards[by] = winner`; the trade; a sequence for the rolls) |
| `TradeCouncil:Offer(link)` | Offer a tradeable item from my bags (`FindInBags`: this link, else the same item still tradeable) to the raid: needs a raid and an active loot system; refused when the item is gone, bound or already offered; `free` when the guild's system is the free roll; expires with its trade window (two hours when unreadable). Opens the council |
| `TradeCouncil:Answer(id, choice)` / `Award(id, winner)` / `Withdraw(id)` | Need, Greed or Pass with `EquippedFor` (the lower of a pair, nothing for an empty slot); a first Need or Greed sends the answer, then the server's `/roll 1-100` once the answer has really gone out (`SendAddonMessageNow`'s `onSent`); none in a chat lockdown, nor once an award names me (it says so; every other client ignores the change too). An award by an officer, or the holder of a free offer, to a guildmate who answered Need or Greed, kept as `awards[me]`, announced in raid chat (printed in a lockdown); a withdrawal by the holder or an officer |
| `TradeCouncil:Ranked(o)` / `OnSystemMessage(text)` / `Wishers(o)` / `WishOrder(itemId, key)` / `Context(key)` | Answers ranked Need, Greed, Pass, then DKP points or wishlist place by the guild's system, then the server's roll, an answer whose roll was not seen last. A 1-100 roll line (`RANDOM_ROLL_RESULT`, `MatchFormat`) is the roll of its player's earliest answer still waiting for one, within 10 s after it; earlier, other ranges, late rolls and second answers bind nothing. Who wished for the item; attendance of the raid's core |
| `TradeCouncil:MyTradeableItems()` / `MyOfferFor(link)` / `MayIAward(o)` / `MayIWithdraw(o)` / `IsMine(o)` / `Get(id)` / `OpenOffers()` | My Rare-and-up items with a trade window open, soonest first; the open offer of mine for a link; the permissions; one offer; the open ones, oldest first, a run-out one closed on the way |
| `TradeCouncil:OnTradeShow()` / `SnapshotTrade()` / `OnInfoMessage(type, msg)` / `OnTradeDone(partner, links)` | The trade: its partner (told what to put in when they won), what I hand over (kept from `TRADE_PLAYER_ITEM_CHANGED`/`TRADE_ACCEPT_UPDATE`), and "Trade complete." however long the other player took: an offered item to its award's winner is `Complete`d and `D` sent with the award as the holder saw it (winner, who gave it); to anyone else nothing is recorded, it says so and the offer is withdrawn |
| `TradeCouncil:Complete(o)` / `Charge(o)` | Into the loot history (`RecordTradeAward` at the offer's drop time, the tracked session's raid); the officer named as giver charges the item's cost under DKP with one, only for the award that client gave (`awards[me] == winner`); once. A holder's `D` is believed for an award this client saw given (`awards[by] == winner`), or, under a free roll, the holder's own to a guildmate who answered Need or Greed; the winner still in the guild; also on an offer this client closed a minute early |
| `GuildOS:ShowTradeCouncil(offerId)` / `RefreshTradeCouncil()` | UI/TradeCouncil.lua: the loot council window (the raid's offers, my tradeable items with Offer, the offer picked with Need/Greed/Pass, the ranked answers with Award, Withdraw); `/gos offer`, Settings' quick access "Loot Council" and every incoming offer open it |
| `tools/retail-points.lua` / `retail-wishlist.lua` / `retail-loot-council.lua` / `trade-council-ui.lua` | The harnesses of issue #185 |

## v1.1 — Journal (#205, guildos.me #238)

| Function | Purpose |
|---|---|
| `Journal` (Modules/Journal.lua) | WoW: Forever only. What happened to this character, by its own client: `GuildOS.db.journal.entries` (whole guild, 30 days, 1,000), `seq`. Domain `journal` (GUILD only, sent at ChatThrottleLib's NORMAL priority, ahead of member data, #327): `add` `{entry}`, `snap` `{entries}`; taken only from its subject (the sender's key, built as CoreManager files a sign-up) and only in range |
| `Journal:Complete(id, bosses)` | The way through finished after the end: my clear becomes a full one, in the entry and in the firsts (#235) |
| `Readiness:WithSeats(rows)` / `Readiness.Filtered(rows, core, status)` / `Composition(rows, core)` / `Compositions(rows, core)` | The readiness panel on Forever (#220): each row's seats, the filters, and what a core has at the cap, titulars only, against its size's targets |
| `Journal:Add(type, data)` / `OnLevelUp(level)` | Write down, keep and publish an entry about me (`<myKey>:<seq>`, `GetServerTime()`); `PLAYER_LEVEL_UP` writes `member.level` `{level}` at 10–50 and `member.level60` `{}` at the cap: no name, the roster names people |
| `Journal:OnSync(env, sender)` / `Snap()` / `Prune(now)` | Entries from the guild, kept with only their type's fields and the subject's key localized (`LocalMemberKey`: each Forever client answers its own realm, #95); my last week again at login (30 s) and every 10 minutes while online (#327); oldest out past 30 days and 1,000 |
| `Journal:GetSince(ts)` / `ForExport()` | Entries after `ts`; the export's `journal` (payload v12) |
| `Journal:IsOptedOut()` / `SetOptedOut(on)` | Not named on Discord: `db.profile.feedOptOut`, mirrored on my member row, always a boolean in the broadcast, `feedOptOut` (true only) in the export; Settings' checkbox |
| `tools/journal.lua` | The harness of issue #205 |
| `tools/journal-delivery.lua` | The harness of issue #327: the real ChatThrottleLib on a turned clock; a clear leaves ahead of a member-data queue, and reaches an officer who logs in after it |

## v1.1 — Readiness on WoW: Forever (#206, guildos.me #241)

| Function | Purpose |
|---|---|
| `Readiness.ForeverStatus(r, minIlvl, cap)` | Pure: below the cap `notready`/`level`; no gear data `ready` by level only; under the guild's minimum `warn`/`ilvl`; an enchant missing `warn`/`enchants`; else `ready`. The cases are guildos.me's too (`tools/readiness-forever.lua`) |
| `Readiness:GetReport()` | On Forever every row is ruled by `ForeverStatus` and carries `level`, `reason`, `levelOnly`; the attunement path stays for Anniversary |
| `Readiness.FOREVER_RAIDS` | Barrow Deeps 10, Hyjal Summit 20, Onyxia's Lair 40, `opensAt` 9 Dec 2026 00:00 UTC |
| `Readiness:GetMinIlvl()` / `MinIlvlKnown()` / `SetMinIlvl(n)` / `PublishMinIlvl()` / `OnMinIlvlSync(env)` | The guild's minimum item level for a 60: `settings.readyMinIlvl` + `readyMinIlvlAt`, set by an officer (nil clears), `guildcfg`/`readymin` stamped, newest wins and a tie keeps the lower; republished on the officers' regular sync; exported as `guildConfig.readyMinIlvl` (v12) only by a client that has heard it. Settings > officer: "Readiness" |
| `Readiness.Slices(atCap)` | What the guild can form with who is at the cap (the same as guildos.me's): `{ dungeons, raids = { { size, count } }, short, shortSize }`. Pure. |
| `Readiness:Countdown(rows, now)` | WoW: Forever, until a week after the raids open (#207): `{ opensAt, open, days, cap, cores = up to 3 { name, size, ready } largest first (titulars at the cap, nobody who left), guild = { ready, enough, short }, me }`. `UI/Dashboard.lua` draws it in the readiness card's place; the readiness panel shows the level and sorts by it within a status |

## v1.2 — The guild's block (#215, guildos.me #259)

| Function | Purpose |
|---|---|
| `CompanionImport:GuildBlock()` | The inbox's GOSGILD1, decoded, for this guild, under a week old and with the companion on; nil otherwise. Shown, never run |
| `CompanionImport:FeedLines()` | The block's feed, with `\|` and line breaks taken out again |
| `Founding:FromSite()` | The site's founding by the same order as `OnSync`; the GM's client then publishes it, nobody else's does. Runs with `PublishSelf`, after `founding` starts |
| `Digest:MarkFeedSeen(now)` | What the login digest showed from the site, kept 14 days in `db.digest.feedSeen`. `Build` adds "From guildos.me", five lines at most, and passes `told` so `Milestones` and `Founding` leave out their own line for the same event |

## v1.2 — Achievements and activation (#216, #217, guildos.me #245, #244)

| Function | Purpose |
|---|---|
| `Achievements` (Modules/Achievements.lua) | WoW: Forever only. Reads the block's `achievements`: `Data()`, `Renown()`, `Earned()`, `Next()`, `Of(key)`, `Unseen()`/`MarkSeen()` (`db.digest.achievementsSeen`: `at` is the fact's date, not comparable with the last login), `GetDigestLines(told)`, `NextLine()`. Titles come ready; no catalogue, no rule |
| `Activation` (Modules/Activation.lua) | WoW: Forever only. `Read(now)`: `publish` and `members` the client knows, `bot`, `account` and `run` from the block. `ShouldShow(now)` for the GM and officers, `Hide(now)` for 30 days, `GetDigestLine(now)` every 3 days, `Celebrate()` once. `db.activation` holds only `hiddenUntil`, `remindedAt`, `celebrated` |
| `CompanionImport.Inert(text)` | Text off the network with `\|` and line breaks out |
| `GuildOS:CreateAchievementsPanel(parent)` | The tab; `UI/Dashboard.lua` has the setup card |

## v1.1 — Founding (#208, guildos.me #240)

| Function | Purpose |
|---|---|
| `Founding` (Modules/Founding.lua) | WoW: Forever only. `db.founding` `{ foundedAt, source, declaredBy, recordedAt, windowDays, manual, revision }`; `db.foundingJoins[key] = { joinedAt, src }`; `db.foundingSuggested`; `db.foundingPrompt` |
| `Founding.ValidDay(t, now)` / `WindowEnd(foundedAt)` | 00:00 UTC, from the launch (`FIRST_DAY`, 4 Nov 2026) to today; the window ends at the last second of the 14th day after |
| `Founding:Record(day, source)` / `Suggest(day)` / `Publish()` / `OnSync(env, sender)` | The GM records (revision + 1), an officer suggests; officer domain `founding` (`set` with `rev`, `suggest`); highest revision wins, `declaredBy` localized |
| `Founding:MyJoinedAt()` / `PublishSelf()` / `OnSelf(env, sender)` / `JoinedAtOf(key)` | My own join date (`firstSeen` until a probe finds the game's, #214), published at login on `foundingSelf` (GUILD only), filed under its sender |
| `Founding:Founders()` / `IsFounder(key)` / `ForExport()` | Worked out the same everywhere: the GM, today's roster with a join date (claim, else this client's `firstSeen`) inside the window, and manual additions; the export's `founding` (v12) |
| `Founding:ShouldPrompt(now)` / `Later(now)` / `SuggestedDay(now)` | The letter to the GM while nothing is recorded: three times at most, a day apart; offers an officer's suggestion, else the earliest `firstSeen`, else today |
| `GuildOS:ShowFoundingLetter(prompted)` / `MaybeShowFoundingLetter()` | UI/Founding.lua: the letter (day with ‹ ›, record or suggest, later); at login after the onboarding; Settings > officer: "Record founding" / "Suggest founding date to your GM" |
| `tools/founding.lua` | The harness of issue #208 |
| `Founding.BADGE` / `Founding:Forget()` / `Founding.AddMonths(t, n)` / `Founding:GetDigestLines(since, now)` | The founder's scroll by the name in the roster and the member card (with "joined"); the founders are cached 5 s (`Forget` on any change); months in UTC with no time zone; the digest's founders since the last login (3 at most, never me), the window's days left or its closing, and the guild's 1/3/6/12-month anniversaries (#209) |

## v1.1 — Dungeon log (#210, guildos.me #242)

| Function | Purpose |
|---|---|
| `GuildOS.ForeverDungeons` (Data/ForeverDungeons.lua) | `forever-dungeons.v1`: by instance id, `{ id, name, final, bosses }` from DB2 1.60.1.70685; `final` provisional (last `OrderIndex`) until the launch build (#214); Half-Pint Tavern missing, Manor Mistmantle with no boss |
| `DungeonLog:OnZone(now)` / `OnEncounterEnd(encounterID, success)` | WoW: Forever only. A run (`db.dungeonRun`: instance, runId, kills, cleared, leftAt) opens in a catalogued `party` instance, survives 15 min away, ends in another; the final boss's death writes one `dungeon.clear` `{ dungeonId, dungeonName, bosses, fullClear, runId }` into the Journal. Secret or unknown encounters count nothing |
| `tools/dungeon-log.lua` | The harness of issue #210 |

## v1.1 — The Journal tab (#211, guildos.me #242)

| Function | Purpose |
|---|---|
| `Journal:Mine()` / `GuildFirsts()` / `ThisWeek(now)` / `IsFirstClear(entry)` | My entries newest first; each dungeon's first clear with everyone within 120 s; the week's milestones, members who reached one, clears — collective only, no ranking; whether a clear is the first this client knows of |
| `GuildOS:CreateJournalPanel(parent)` | UI/JournalPanel.lua, the "Journal" tab (Forever: `condition` = the module exists): this week, guild firsts, your journal |
| `Milestones:Check` on Forever | Also records `level` at every ten levels below the cap (the highest crossed); `GetDigestLines` groups them per level, three names or a count; the ding fallback is the client's cap |
| DungeonLog's toast | "First clear of X for <guild>!" when `Journal:IsFirstClear` — hopeful and local; guildos.me decides the real first |

## v1.1 — Titular and reserve (#212, guildos.me #243)

| Function | Purpose |
|---|---|
| core member `status` | `"bench"` for a reserve, nil for a titular (every older record); from the site's `GOSCORE1` (`status`, guildos-web #249) on the Discord's records, kept by `AddMember`, carried in the officers' `discordList` |
| `CoreManager:GetComposition` | Titulars only; `bench` counts the reserves |
| `CoreManager:OpenSlots(coreName)` | Per role, the target for the size less the titulars playing it; `total` = size less titulars. The core panel shows them, reserves dimmed below the titulars |
| `Achievements:Insignia()` | The renown level's insignia as guildos.me says it: the texture in `Media/renown-<series>-<n>.tga`, in the series of the character's faction, the highest the addon carries past that, and the title, ready in the guild's language |
| `Compat.IsEncounterInProgress()` | Whether a boss fight is going on: `C_InstanceEncounter` first, then the deprecated global, and no with neither |
| `Compat.GuildTabard()` | The guild's tabard as the game draws it (#213): `GetGuildLogoInfo`'s colours as bytes and emblem style, `GetGuildTabardFiles`' six files; nil without one or with anything secret. Exported as `tabard` (v12) off TBC Anniversary; guildos.me turns it into its `GT1` code |

## The character's own pack (guildos.me #323, ADR-0028)

| Function | Purpose |
|---|---|
| `Companion:BuildSelf()` | My own line as a `GOSCOMP1:` string, or nil and why: same wire format and decoder as the export, `members` with one line (the export's own, built by the same local `memberLine`), `self = true`, `count = 1` and an empty `loot` the decoder requires. No sessions, journal, tabard, founding, guildConfig or rosterComplete, and its line has no `main` (v14). Asks `Refused` and `IsOnGuildDB`, never the switch. Nil on a character not read yet. Needs no guild roster. The key comes from `Compat.PlayerName()` |
| `CompanionExport` payload v14 | Each member row carries `main` (local `mainOf(key)`): `db.altLinks[key]`, the main's key in the same form as the row's `key`, when it is a non-empty string other than the row's own key; absent otherwise, and always absent in `BuildSelf`'s line (issue #251, guildos.me #392) |
| The logout writer | One `GOSCOMP1:` string per file, in `GuildOSDB.__companion`: with the switch on the export, as ever, with it off the pack. Only the export stamps `__companionAt`; `__companionSelf` says the field holds a pack, so a failed export takes a leftover pack away instead of keeping it |


## Recruitment (guildos.me #071, #245, ADR-0029)

| Function | Purpose |
|---|---|
| `Gossip:Initialize()` / `:Beacon()` / `:Round()` | Starts the whisper gossip (not on Anniversary): the whisper test after login, the beacon every `BEACON_SECONDS`, a round of digests every `ROUND_SECONDS` plus jitter. `:Beacon()` ends on the created channel when `Gossip.CHANNEL` is on, on `mesh:Realm` (YELL) when it is off |
| `Gossip:Topic(name, spec)` / `:On(op, fn)` / `:Receive(payload, sender, dist)` | A topic says what it holds (`digest`, `want`, `pull`, `push(payload, sender, dist)`); `:On` routes a payload's first field; RecruitBeacon's one mesh handler hands everything to `:Receive` |
| `Gossip:Note(sender, guild, officer)` / `:Peers()` / `:PeerFor(guild)` | Peers heard in the last `PEER_FRESH` seconds; an officer of the guild asked about, else a member |
| `Gossip:CanWhisper()` / `:WhisperName(name)` / `:Whisper(name, payload)` | A whisper of ours has come back this session; the name in the spelling that did; the send, with the error line of a name tried hidden (`GuildOS:NoteWhisper`, issue #326) |
| `Gossip:Quiet()` | Inside an instance or in a chat lockdown, where the gossip runs: never on Anniversary. `RB:Broadcast` pauses on it |
| `Gossip:IsOfficerSender(sender)` | Whether a sender is an officer, for what only an officer may say over GUILD. On WoW: Forever one scan of the roster, whole name against whole name, lower case with hyphens as spaces and this client's own realm off the end; elsewhere `IsOfficerByName`. `RB:IngestCR3` and `JR:OnCRA` ask it |
| `Gossip:Stats()` | `{ rounds, adsIn, adsOut, dropped, peers, whisper, officerRefused }`; `whisper` is the spelling the test kept, `false` for none; `officerRefused` the senders the officer check refuses right now |
| `Gossip:Audit()` | What the Audit panel shows: `{ gossip, requests, channel, at }`, each part read alone in a `pcall`, a copy in `GuildOSDB.recruitAudit`; `channel` is `GuildOSDB.probeChannel` or `false` |
| `Gossip.CHANNEL` / `Gossip.CHANNEL_NAME` | The beacon's route by a created channel (`false`, `"GuildOSNet"`): only a new version turns it on |
| `JR:Send(ad, note)` / `:Outbox()` / `:Latest(ad)` / `:Status(id)` / `:Deliver(e)` / `:Tick()` / `:WriteWire()` | The guildless side: ask a guild (three open at most, one per guild), the queue in `GuildOSDB.recruitOutbox`, where a request stands (`stored`, `officer`, `member`, `invited`, `declined`, `expired`), one delivery round, the `GOSOUTB1` on logout |
| `JR:OnCRQ()` / `:OnCRA()` / `:Decide(id, status)` / `:CanDecide()` / `:CanInvite(id)` / `:Invite(id)` | The guild's side: a row per request in `db.joinRequests` (found by id, then by the game's id kept as `gameId`), a decision only an officer makes (`:CanDecide`, and `:Decide` prints why it refused) and only an officer's word over GUILD counts, Invite from a click only and open to whoever the game lets invite, the row closed by the game's `ERR_GUILD_INVITE_S` line |
| `JR:List()` / `:OpenCount()` / `:Refresh()` / `:ForExport()` / `:Listen(fn)` | The rows, open ones first; the site's block read into them, a new row `unheard` until an officer's client reads it (also run from `OFFICER_START`, when the rank is known); the export's optional `joinRequests`; a screen asks to hear changes |
| `JR:Stats()` / `JR:Audit()` | Drops by name and by guild, invites sent and invite lines confirmed; and with them the open rows and this character's asked / delivered |
| `Compat.JoinChannel(name)` / `Compat.ChannelId(name)` / `Compat.LeaveChannel(name)` | A created channel by name and its number (0 when not joined or secret), each call guarded |
| `Probe:RunChannel()` / `:FinishChannel(run)` | `/gos probe channel` (button in Audit > Sync): joins `GOSProbe<n>`, sends from the command and from a timer on `GuildOSProbe`, counts its own echo on `CHAT_MSG_ADDON`, leaves after `Probe.CHANNEL_WAIT` (15) seconds whatever happened (the verdict is scheduled before anything can raise), `GuildOSDB.probeChannel = { timer, click, timerSkipped, clickSkipped, heard = { timer, click }, joined, left, at }`: true, false, or nil with `<how>Skipped` saying why it was never tried. A second press while it runs retries a skipped click. Refuses in combat; hides the channel's own join and leave notices |
| `Probe:Initialize()` / `:LeaveStaleChannel(stale, try)` | In `MODULE_START`: `STALE_WAIT` seconds after login leaves the channel a `/reload` left behind, whose name is in `GuildOSDB.probeChannelOpen`, and clears the name only once the channel is seen gone, `STALE_TRIES` leaves at most. `:RunChannel` and `:FinishChannel` go through it too; a running probe's own channel is no leftover |
| `Probe:AutoChannel()` / `:AutoChannelWanted()` / `:AutoChannelWhy()` | The channel probe by itself, once a game build where `Compat.ChannelAddonState()` is "pending" (WoW: Forever): `AUTO_WAIT` s after start, again every `AUTO_RETRY` s, `AUTO_TRIES` looks; waits for the channel gate, skips combat, encounters, chat lockdown, a running probe, `AUTO_CHANNELS`+ channels. `RunChannel(true)`: silent, timer only, verdict on the echo; writes only a measure (`auto = true`). `:AutoChannelWhy()` = (why, no look left) while pending. `:_ChannelApplied()` re-says the family hello and repaints the Family tab |
| `Compat.ChannelAddonState()` | "on"; "off", "refused"/"silent"; or "pending" (no measure of this build on WoW: Forever) |
| `AllianceLink.ChannelCheckText()` | The localized "Hidden channel check: on / pending (why) / off (why)" line: `/gos family status`, the Family tab's channel card; `ChannelOffNote()` is it while not on |
| `AllianceLink.DrawGuildLine(guild, author, text, class, lang, target, flags, lineID, guid)` | An allied or family /g line into the chat (#540): replayed as CHAT_MSG_GUILD in each frame that shows /g (plain where refused); with a chat addon of `Link.CHAT_UIS` (`Link.ChatUI()`: Chattynator, Ellesmere Chat) plain by AddMessage where it reads; only the picked window when `Link.PickedChatFrame()`. `Link.ChatOutputText()` says where, for `/gos ally status` and `gframe`. Chattynator: through `Chattynator.API.AddMessageToWindowAndTab` to the tabs that show guild chat (`Link.ChattyTargets(windows, picked)`, read from `CHATTYNATOR_CONFIG`; the picked number is Chattynator's window), plain on the default frame when unreadable; `Link.ChattyWarning()` names a guild tab whose filter refuses addon lines (tick GuildOS there) |
| `AllianceChat:SetChatFrame(n)` / `:NextChatFrame()` / `:ChatFrameLabel()` | `alliancePrefs.chatFrame`: 0 automatic or a chat window 1..NUM_CHAT_WINDOWS (anything else is automatic); the Settings › Chat button cycles it; `/gos ally gframe auto|N` |
| `RB:IngestCR3(payload, sender, dist)` | A CR3 off the network, true when kept or renewed. The guild's own ad only over GUILD from an officer (`Gossip:IsOfficerSender`) |
| `RB:SeedOwnAd()` | The guild's own ad out of `GOSGILD1` into its slot, whatever sat there |
| `RB:Cache3()` / `:Prune3()` / `:Heard3()` / `:AdToPayload(ad)` | `db.recruitAds`, keyed by the name; the cap takes the soonest to expire, then the oldest version, and never the guild's own ad; the ads heard minus my guild's, as copies; an ad as a CR3 |
| `RB:Broadcast()` | An officer, every `BROADCAST_INTERVAL`: the site's ad as CR3 and CR2 over GUILD and CR2 by YELL, or the `/gos beacon` one. Pauses on `Gossip:Quiet()` |
| `GF:Normalize(raw)` / `:FromCR2(r)` / `.Text(v, max)` | Every source into one ad shape, the site's `GosrecrAd` plus `heard` and `verified`; text inert, one line, cut by character |
| `GF:AddSource(name, fn)` / `:Directory()` / `.HeardAds()` / `.HeardCR3()` / `:All()` | The sources: the CR2 cache, the site's list (verified, normalized once per decoded list) and the CR3 cache; every live ad, one per guild |
| `GF:Context()` / `:Saved()` / `:SetFilter(key, value)` / `:Current()` / `:Matches(ad, f, offset)` / `:Rank(items, by)` / `:Ads(filters, offset)` | Where the player is, the filters kept in `GuildOSDB.guildFinder`, one ad against them, the site's order, and every ad this player can act on |
| `GF:UtcOffset()` / `:LocalTimes(ad, offset)` / `:Touches(ad, offset)` / `:Schedule(ad, offset)` | Raid nights from UTC onto the player's clock, the day and period pairs they touch, and the line a card reads |
| `GF:ClientLocale()` / `:Available()` / `:Worlds(f)` / `:WorldParts(w)` / `:UpdatedAgo()` / `:Initialize()` | The client's language on the site's nine, whether the finder is for this client (never Anniversary), the worlds on offer, how old the list is, and the minimap's light at the first guild of the session |
| `GF:Reaches(ad, place)` | Whether an ad is worth passing on from `place` (`GF:Context()`): the player's own faction and region, any ruleset, and on retail a realm that can invite; no faction is a guild with no roster and goes; what cannot be judged does not |
| `Import:RecruitDirectory()` / `:OwnRecruitAd()` / `:SiteJoinRequests()` | The inbox's `GOSRECR1` (public, read with the companion on or off, three days at most, this client's game); the guild's own ad out of `GOSGILD1`, nil past its `x`; the block's `joinRequests`, cleaned, with their `source` |
| `Companion:Pack(prefix, payload)` | Any other string the site reads with the export's wire: today the `GOSOUTB1` of a character with no guild |
| `Compat.AddChatFilter(event, fn)` / `Compat.ConnectedRealms()` | A chat message filter where the client keeps it (`ChatFrameUtil` on retail), false with none; this realm and the ones connected to it, the realms that can invite this character |
| `GuildOS:WhisperTarget(name)` | The name as `/w` takes it: the hyphen where the game spells a surname with a space. Both screens' Whisper button |
| `GuildOS:WhisperName(name, key)` | Core/Utils.lua: who to whisper before `WhisperTarget`. On WoW: Forever the whole "First Surname": the member record's name, the given name or the key's; a first name alone (a record filed before 2.9.6) is the roster's one member of that first name when `key` names a guildmate, else nil (no surname is guessed; the Whisper button is off). Elsewhere the name, else the key. The recipe card, the Craft Finder and the order cards |
| `GuildOS:NoteWhisper(name)` | Core/Utils.lua, issue #326: every addon whisper of GuildOS calls it right before it sends (`Alliance:Send`, `CraftNet`'s answer, `CommSystem:SendRaw` with a target, `Gossip:Whisper` and the whisper test). The client's `ERR_CHAT_PLAYER_NOT_FOUND_S` line for that name is hidden for 30 s, each line hidden renewing it (a long message answers once per part); names compare with no case, hyphens as spaces, and also without what follows the last hyphen. True when a filter is there. `tools/whisper-not-found.lua` fails on an addon whisper that does not call it |
| `GuildOS:HideWhisperErrors()` / `GuildOS:OnWhisperNotFound(fn)` | The one `CHAT_MSG_SYSTEM` filter for those lines, put in once (true when the client has a chat filter; the gossip whispers only then); `fn(name)` for each line hidden, as the game spelled the name, maybe once per chat frame: the gossip drops that peer. A secret line is left alone, a filter that breaks lets the line through and is recorded once. State in `GuildOS.State.whispers` |
| `GuildOS.Finite(v)` | A number off the network, or nil: never NaN or inf, which `tonumber` takes as text. Every number on a recruitment network path goes through it |
| `GuildOS:ShowGuildFinder()` / `:GuildFinderHeard()` / `:ShowJoinForm(ad)` | `UI/GuildFinder.lua`: the screen of a character with no guild, the minimap's light, and the request form with where the request stands |
| `GuildOS:ShowJoinRequests()` / `:JoinRequestsHeard(r)` / `:JoinRequestsOpenText(n)` / `:SetMinimapAlert(on)` | `UI/JoinRequests.lua`: the officer's list, the notice, its count, and the ring on the minimap button |
## The game's own calendar — Compat + GameCalendar.lua (guildos-web specs/075, issue #263)
| `Compat.CalendarAvailable()` | True only on WoW: Forever with `C_Calendar.AddEvent` (Anniversary and retail not measured) |
| `Compat.RealmOffset()` / `Compat.RealmClock(epochUtc)` / `Compat.EpochOfRealm(t)` | The realm's clock against UTC, to the quarter hour; an instant as `{ year, month, day, hour, minute }` on it, and back. Plain day arithmetic, the PC's zone never enters |
| `Compat.CalendarGuildEvents(fromEpoch, toEpoch)` | Guild events (`GUILD_EVENT`, `GUILD_ANNOUNCEMENT`) between two instants as `{ offset, day, index, title, calendarType, startsAt }`; offsets from the month the calendar's window shows |
| `Compat.CalendarCreateGuildEvent(spec)` / `Compat.CalendarOpenEvent(where)` / `Compat.CalendarApplyEdit(spec)` | A guild event with sign-up from `{ title, description, startsAt }`, open one for editing, save onto the open one and close it; `ok, err`, never raising. Create and edit only from a click |
| `GameCalendar.Marker(raidId)` / `.RaidIdIn(description)` / `.RaidIdOf(webEvent)` | `guildos:<raidId>`, the mark a game event carries; read back out of a description; the site id of a `web:` event |
| `GameCalendar.SpecFor(webEvent)` | The game event a site raid becomes: title cut to `TITLE_MAX` (31) letters, never through a multi-byte one; description ending in the whole mark within `DESC_MAX` (255) |
| `GameCalendar.Match(webEvent, nativeEvents)` / `.StateOf(webEvent, nativeEvents, inbox)` | The raid's game event (by `webEvent.game` when put there, else by title and hour); `gone` (missing from an inbox under `INBOX_CAP` 10, inside `WINDOW_DAYS` 28 and `GRACE` 3 h), `absent`, `stale`, `present` |
| `GameCalendar:CanAct()` / `:Put(eventId, done)` / `:Refresh(eventId, done)` / `:IsOpenFor(eventId)` | The clicks, officer and WoW: Forever only: put a `web:` raid in the game's calendar; bring it in line in two clicks (the first opens it and returns `"opened"`, the second saves). Never removes: the game refuses an addon that, so a raid gone from the site says to delete it by hand. `done(ok, message)` once, when the game answers (`CALENDAR_NEW_EVENT` / list update / `CALENDAR_UPDATE_ERROR`, in the game's own words) or after 6 s of silence; the identity is kept only once the game shows it. |
| `Calendar:SetGameEvent(id, game)` | What a `web:` raid was put in the game's calendar as (`{ title, at }`, `false` once taken out), stamped `gameAt` and published with the event (`wireOf`). `OnSync` keeps the newer `gameAt` (held to now) and an update without one keeps what was there |
| `Import:InboxInfo()` | `{ ids = { [raidId] = true }, count = n }` of the inbox's site raids, nil when none was read this session |
| `GameCalendar.ViewOf(state, hasNative, canAct, isOpen)` / `:ViewFor(webEvent, nativeEvents, inbox)` / `:Act(eventId, action)` | What the addon's calendar shows for a site raid (`{ text, action, label }`: put / refresh, with Confirm on the second click / take, only for whoever may act) and the button's click: runs the action, prints what came of it and redraws. `UI/CalendarPanel.lua` reads the game's events and the inbox once per day drawn and only draws |
| `Compat.CalendarRequest()` / `Compat.OnCalendarUpdate(fn)` | Asks the game for its calendar at most once a minute (apart from reading, so a read inside the answer's handler never asks again); calls `fn` on each `CALENDAR_UPDATE_EVENT_LIST`. `Compat.CalendarGuildEvents` returns nil, unknown, until the first answer |
| `Compat.CalendarOpenedEvent()` | The event the game has open for editing as `{ title, startsAt }`, or nil. `Compat.CalendarApplyEdit` leaves the description alone when the spec has none |
| `GameCalendar:IsWaiting(eventId)` | An action on this raid is waiting for the game's answer: nothing else starts on it, and the panel shows "waiting" with no button. `Match` tries the stored identity exactly, then within an hour (summer time), then the site's; Put refuses next to a same-named event no other raid holds; `StateOf` says gone only against an inbox at least as new as the raid's `signupsAt`, inside its own window; `Import:InboxInfo()` carries `at` and is nil with the companion off or the inbox a day old |
| `Calendar` `cleanClock` / `e.clock` | A site raid's time on the clock it was created on (`GOSROST1.clock`, guildos-web #411), kept on the `web:` event, sent with it (`wireOf`) and cleaned in `OnSync`; a new clock is a change. `GameCalendar.SpecFor` hands it to the game as its numbers (`Compat.CalendarCreateGuildEvent`/`ApplyEdit` take `spec.clock` over the realm's clock), and its instant for matching is `Compat.EpochOfRealm(clock)` |
| `Mentions:_OfficerWords()` / `Mentions:_OfficerCall(msg, words)` | #266: the words that call the officers (English plus the client's `L["officer, officers"]`), and the first one a guild line says as a whole word. The hook asks only in guild chat, only for an officer with `officerCall` on |
| `AltRoster:HasAlts(key, links)` / `AltRoster:ShortTag(key, links)` | #269: whether a key is somebody's main; Guild Roster Manager's tag, `[Main]` on an alt and `L["[M]"]` on a main with alts, nil otherwise. ChatTweaks writes it instead of "(alt of X)" when `altShort` is on |
| `Recruitment.ChatTextProblem(msg)` | #270: why the game would refuse a chat line (a lone `|`, a line break, over 255 characters, empty), localized, or nil. Checked when the welcome or the recruiting message is saved and before the welcome is sent; a send that raises is reported, never lost |
| `GuildMap:IsMinimapDots()` / `GuildMap:SetMinimapDots(on)` | #271: the guildmates-in-your-zone dots under the minimap, on unless turned off (`db.guildMapPrefs.minimapDots`); setting redraws at once through `uiRefresh` |
| `UI.LabelColumn(widths, left, gap, floor)` / `UI.ReserveFor(button, gap)` | #265: pure; where a labelled form's controls start (past the widest label, never before `floor`), and the room a box keeps for its own Save button. The recruiting screen measures its labels in the client's language with them |
| `Calendar:CreateSeries(title, when, size, note, kind, share, rep)` / `:TopUpSeries()` / `:UpdateSeries(id, ...)` / `:EndSeries(id)` / `Calendar._Occurrences(rule, first, from, to, cap)` / `Calendar.RepeatOf(rep, first)` | #267: events that repeat (`Calendar.REPEATS`: weekly, biweekly, daily, everyother, monthnth, monthday). A series is plain events, one per date, id `<series>:<YYYYMMDD>`, each carrying `series = { id, rep, first, hour, min, untilT? }`; the next 28 days are held, an officer's client fills the rest in 20 s after login. Update changes a date and every later one (each keeps its day, takes the new hour); End deletes from a date on and marks the earlier ones with `untilT`. The rule off the guild channel is cleaned |
| `Calendar:EndedSeries()` / `Calendar:IsSeriesEnded(sid)` | #267: series ended (`db.calendar.ended`, kept 365 days). EndSeries marks it and publishes a `delete` of the series id with `series = true`; OnSync keeps the mark, drops a new date of an ended series, and keeps a date's rule when a client before this edits it without one. TopUpSeries skips ended series and series whose dates read another hour on this client's clock; it runs from OFFICER_START |
| `Recruitment.WelcomeList(r)` / `SetWelcome(i, text)` / `RemoveWelcome(i)` / `PickWelcome(list, last, rnd)` / `WelcomeMessage()` | #419: up to `WELCOME_MAX` welcomes in `recruitment.welcomeMessages`, the first mirrored in `welcomeMessage` (which wins for that place, for clients before #419); each welcome draws one, never `welcomeLast` while there is another; the draw (`_drawnWelcome`) stays until `SendWelcomeText` sends it |
| `Recruitment:SendWelcomeText(msg, who)` | #270: the one way a welcome reaches guild chat, clicked (Forever) or on its own (Anniversary): `ChatTextProblem` first, `pcall` around the send, the reason said; true when it went |
| `GuildOS:LocalDate(fmt, timestamp)` | #307: `date()` with the weekday and the month (`%a %A %b %B`) from the translations (`L["Mon"]`, `L["Monday"]`, `L["Nov"]`, `L["November"]`; `"May"` one key for both); every other conversion is `date()`'s. A whole date's layout is passed as an L key (`L["%A, %d %b %Y"]`, `L["%b %Y"]`, `L["%a %d %b, %H:%M"]`), which a language may reorder or write with `%B`. `tools/date-names.lua` fails on a `date()` whose format names a day or a month. In Core/Core.lua, which every harness loads |
| `Calendar.CleanKinds(list)` / `Calendar:MemberKinds()` / `:KindOpenToMembers(kind)` / `:MayCreateKind(kind)` / `:CreatableKinds()` | #308: the kinds the ranks below the officers create (`settings.eventKinds`, a list in `KINDS` order; nil = every kind). `MayCreateKind` is true for an officer, else for a rank that creates events (#283) and a kind open to members; `CreatableKinds` is the editor's pills and gates its New Event button |
| `Calendar.AllyShareHintFor(kind, officer, link)` / `Calendar:ShowsAllyShareHint(kind)` | #541: whether the event editor shows "To share this raid with your allies, open it on guildos.me." with Copy (the copy box, `ShowExportPopup`): a `RAID`, an officer, `AllianceLink:Active()` and `Shares("raids", "send")`. Nothing in the game shares a raid with the alliance (B29, ADR-0056). Test: tools/calendar-ally-hint.lua |
| `Calendar:SetMemberKinds(list)` / `:PublishMemberKinds()` / `:OnMemberKindsSync(env)` | #308: an officer's choice, stamped `settings.eventKindsAt` and sent on `guildcfg`/`eventkinds` as `{ kinds }` (no `max`, which a client before this would read as the officer threshold); re-sent with the ranks (CommSystem's sync and request answer); newest wins, a tie settles on the fewer kinds, then on the list that, joined in `KINDS` order, sorts first as text (`DUNGEON` before `RAID`); held to 5 min ahead. Create and CreateSeries refuse a kind not open to this rank and Update a switch to one; an event kept at its kind stays its creator's to edit, reschedule and end. OnSync drops a non-officer's create/update of a closed kind unless the event is held here already with that kind (cancel and delete stay theirs) |
| `Calendar:DungeonChoices()` | #308: the Dungeon event's pick list: `ForeverDungeons.byInstance` with a boss to clear, by name, then `ForeverDungeons.classic` (guildos.me's `bookableDungeons`, #491). Empty off WoW: Forever, where the title is typed. The editor shows "Pick a dungeon" beside the title for a dungeon; a pick is the title, "Other (type a name)" clears a picked one and focuses the title |

## Groups: the guild's group finder — LFGBoard.lua, Groups.lua, Data/GroupActivities.lua, UI/GroupsPanel.lua (#341, ADR-0035)

| Function | What it does |
|---|---|
| `GuildOS.GroupActivities` / `:Sections(cat)` | The catalogue for the client it loaded on: `sections` (`cat` = `dungeon`, `raid`, `other`; `title`; `items`) and `byId`. An item is `{ id, name, map?, min?, max?, size, art?, cat }`; the id is what crosses the wire, the name is English and matched by nothing |
| `LFGBoard:SetAvailable(role, note, ttl, toGuild, roles, acts)` / `:Mine()` / `:MyKey()` | My listing. `roles` (a subset of `THD`) decides `role`, the one field a client before #341 reads; `acts` is up to six activity ids. Both go out in `LG` beside the old fields |
| `LFGBoard:_SanitizeRoles(v)` / `:_SanitizeAct(id)` / `:_SanitizeActs(list)` / `:_LegacyRole(roles)` | Pure. Letters of `ROLE_LETTERS` in that order; an id of lowercase letters, digits and hyphens up to 32 bytes (an unknown one is kept: a newer version's); up to six, each once; the single role or `ANY` |
| `LFGBoard:ActivityName(id)` / `:Describe(entry)` / `:RoleName(role)` / `:DurationName(seconds)` | What is shown: the game's own instance name by map id (`Compat.InstanceName`), the catalogue's otherwise, "Another activity" for an unknown id; "Deadmines, Gnomeregan: note" |
| `LFGBoard:Pref(key)` / `:SetPref(key, value)` | The panel's saved choices (`postToGuild`, `allianceScope`, `roles`, `lastMode`), typed; the panel never writes `db.lfgPrefs` itself |
| `LFGBoard:_SayInGuild(role, note, acts, line)` | The one line in guild chat, five minutes apart; `line` is the whole line when Groups speaks, so a leader's group and their own listing share the cooldown |
| `LFGBoard:Show()` | Opens the Groups tab on Active (`/gos avail`, Guild › Call to Arms). The popup is gone |
| `Groups:Create(act, need, note, ttl, toGuild)` / `:Disband()` / `:Mine()` / `:Rebroadcast()` | My group, one a leader, in `db.lfgGroups[myKey]`: `{ act, note, need = { T, H, D }, n, max, ts, ttl }`. Create returns nil and a reason for no activity, no open spot or a party I do not lead (`Compat.CanInvite`), empties the queue when the activity changes (`_CloseQueue`), delists me from the board and takes my own requests back; Disband tells the queue it closed |
| `Groups:_Publish()` | Sends my group as it is now, or `{ clear }`, on `GF`; at most one every 6 s, a change inside the window going out once at its end, so a receiver's 5 s cooldown never drops the last word |
| `Groups:HandleGroup(sender, data, channel)` | GUILD only; keyed by the sender; a `clear` of a listing held is never rate-limited; `_BuildGroup` sanitises (activity required, ttl clamped, age only backwards, size 2-40, spots whole and within the room); stores `from` for the whisper back |
| `Groups:RequestSpot(leaderKey, role)` / `:CancelRequest(leaderKey)` / `:Asked(leaderKey)` | The asker: a whisper `GJ { role }` to the leader (`_SendAsk`: one every 3 s a leader, the last word going out when the window ends) for a role with a spot open; `{ cancel }` takes it back. Session only (`State.groups.asked`) |
| `Groups:HandleJoin(sender, data, channel)` | WHISPER only. A leader's `{ decline }` (or `closed`) to what I asked; an asker's `{ cancel }`; or a request, kept only when I lead a group, the sender is on the guild roster by their whole name, the role has a spot and the queue (20) has room, declined otherwise |
| `Groups:Requests()` / `:Invite(key)` / `:Decline(key)` | The leader's queue, oldest first; Invite calls `Compat.InviteUnit` and marks the row, Decline whispers the refusal |
| `Groups:OnGroupRoster(members, count)` | GROUP_ROSTER_UPDATE: a queued player now in my group closes the spot of their role; a seat taken by hand caps the spots at the seats left; no spot left, or a full group, takes the listing down. On the asker's side, being in the group of a leader I asked delists me and takes my other requests back |
| `Groups:ActiveList(store, now, onlineSet)` / `:Counts(now, onlineSet)` / `:NeedText(need)` / `:SizeOf(act)` | The cards, the tiles' counts (`{ [act] = { groups, seekers } }`), "1 Tank, 2 DPS", and a group's size from the catalogue |
| `Compat.InstanceName(mapID)` / `Compat.TextureExists(path)` / `Compat.GroupRoster()` / `Compat.InGroup(members, key)` | An instance's localized name or nil; whether the client has a texture file (art is drawn only then: a missing path is a green square); who is in my party or raid, as keys, and how many; membership, by first name on WoW: Forever when the whole name does not match (#48) |
| `GuildOS:CreateGroupsPanel(parent)` | The tab: sub-tabs Active, Dungeons, Raids, Quests and more (`parent.SelectSub`), one scroll area repainted from pools (no frame is created twice), and one composer popup with two modes. `tools/groups-panel.lua` builds and clicks it |

## The Loot window — UI/LootWindow.lua, UI/PointsPanel.lua (#346, ADR-0037)

| Function | What it does |
|---|---|
| `GuildOS:CreateLootWindow(container)` | The `loot` tab, every member's: sub-tabs Rule · Accounts · Lists · History (`container.SelectSub(sub, coreName)`, `ActiveSub()`, `panels`), each built the first time it is shown |
| `GuildOS:RefreshLootRuleTab(content, scope)` | The Rule tab drawn for a core (`""` the guild; nil keeps the last, else `DefaultLootScope`): the selector, the model as a list (officers), the loot master's settings (`LootMaster:SetLootSetting`), `BuildLootRuleEditor`, and "how players will read it" (`LootRule:Describe`) for everyone |
| `GuildOS:BuildLootRuleEditor(content, yOff, coreName, redraw)` | The answers' editor (#334), moved here from Settings > Loot; what an answer asks for, the price, a counter's reset, who decides (with a council) and an exception's kind, category and destination are dropdowns |
| `GuildOS:ShowLootRuleEditor(coreName)` | Opens the Rule tab on that core (it was a window of its own) |
| `GuildOS:DrawLootPointer(content, y, scope, x)` | "Loot: <rule> — Open Loot": what Settings > Loot and the core's Config tab keep; `content.lootPointer` is the button |
| `GuildOS:DefaultLootScope()` | The raid's active core when it is one, else `""` |
| `GuildOS:BuildLootAccounts(panel)` / `GuildOS:ShowPointsFrame(coreName)` | The Accounts tab: core and account dropdowns, the award row (`Points:AwardRow`), Award Raid / Apply Decay / Sync, the standings (columns by `ResolveColumns`) and the movements (dropped below 640 px), and "Account settings" (`Points:SetConfigKey`, `SetMode`, the named reasons). Every read on the core picked (`Points:InCore`). `ShowPointsFrame` opens it (`/gos points`, `/gos dkp`) |
| `GuildOS:RefreshLootPanel(content, countText, header)` / `:RefreshLootEquity(...)` | The History tab's tables, rows pooled, columns dropped by priority |
| `GuildOS.MarkToggle(btn, on)` | One of a pair of view buttons, lit in gold |
| `UI:OpenWindow(id, sub, filter)` | A feature with `tab = false, opens = { tab, sub }` (`dkp`, `wishlist`) opens that sub-tab |
| `LootRule:Describe(rule, seconds)` | `{ who, how, order = {…}, decide, exceptions }`: the rule in sentences |
| `LootRule:SavedAt(coreName)` | When an officer last saved the core's (or guild's) own rule; 0 for a loot system's |
| `LootRule:Compared(c, rule)` / `LootRule:DecidingEntry(a, b, rule)` | The figures each criterion compared (the award record's); the order entry that put `a` before `b` |
| `LootMaster:SetLootSetting(key, value, scope)` / `:LootSettings(scope)` | One loot setting of a core (`""` the guild's), checked (duration 5-120, attendance 0-100, threshold 2-5, switches, trimmed names) and written where `CoreManager:SetLootConfigKey` writes; the cache reloads. Returns the value or nil and why |
| `Points:AwardRow(spec)` | `{ name, reason, times, amount, note, charge }`: a named reason `times` over (to its weekly cap) or typed points; nil and `"name"`, `"amount"` or `"reason"` |
| `Points:SetConfigKey(key, value, coreName)` | One of the points' settings of a pool, whole and not negative (percentages to 100), switches, the decay's rounding; broadcast |
| `LootMaster:ShowLootFrame(items)` / `:ShowRollFrame()` / `:RefreshRollFrame()` / `:LootTable()` / `:BuildLootTable()` | #346: ONE window, `GuildOSLootTable` (it was the 680×440 loot frame and the 520×350 roll tracker; `lootFrame` and `rollFrame` both point at it), built once, resizable (min 600×360). Left: the boss's items (`lootItems`) with `ItemState`, the night's awards (`NightAwards`) and Undo. Right: the item picked, the "answer for someone" strip (name, the rule's answers in a dropdown, the bid, Enter answer, the loot master's own first two answers), the candidates in the rule's order (`TableCandidates`; columns by `ResolveColumns`: # · player · answer · why they are here · +1 · att · roll), the decision (`DecisionText`) and Award to X (the label is `awardBtn.label`) · End now / Open roll · Disenchant · Cancel. A row click picks another winner. Who disenchants and the wishlist council are the Rule tab's |
| `LootMaster:TableCandidates(item)` / `:InterestFor(itemId)` | The rows of the table: the roll's answers sorted by the rule (a pass last) with the first, or before a roll who has the item on a list, the first of them in the group and how many share that place |
| `LootMaster:DecisionText(sorted, rule, ended)` | "Chehul wins: both reserved the item (Rias too), and their roll 41 beats Rias's 17." — what the first two share that reads as a reason, then the clause of `LootRule:DecidingEntry`; "leads" while the answers are open |
| `LootMaster:WhyHere(c, rule)` | A candidate's "why they are here": a filter that read their answer as another (`FilterReason`), then each figure of the order beside the answer and the roll |
| `LootMaster:NightAwards(core)` / `:ItemState(item)` | Tonight's awards (12 h, undone ones left out); an item's state: `awarded` (to whom), `rolling` / `ended` (how many asked), `exception` (bank, disenchant or its name) or `queued` |
| `LootMaster:ShowRollPopup(itemLink, duration, itemId, ask)` | #346: the raider's popup, 380 wide: "Loot", the clock (m:ss) and ×; the item and `ItemLine`; what the player wears there (`EquippedFor`) and the item levels it gains; "where you stand in this rule" as badges (`Standing`) and the points line; the rule's buttons (`BuildAnswerControls(f, ask, link, width, foot)`, first answer primary, Pass ghost) or MS / OS / Pass by /roll for a loot master from before; the line that names the rule; a 3px timer bar |
| `LootMaster:Standing(itemId, rule)` | `{ reserved, hard, prio, wishlist, counters = { { name, value } }, points, entry, refund }`: the player on that item in the rule |
| `LootMaster:EquippedFor(itemLink)` / `:ItemLine(itemLink)` | What the player wears in the item's slot and the item-level difference (nil when the slot is not worn or unknown); "Head · Cloth · item level 76" |
| `GuildOS:CreateCoresPanel(panel)` | #346: Raids › Cores. Left: the cores (`row.coreName`, `row.sub` "10 · 9 of 10 · from Discord"), how cores are born (linked: the sentence and "Received from the site …"; else name + Create). Right: the header (name, origin badge, "active in the raid" or Set Active, Rename/Delete for a game core), sub-tabs Roster · Requests (n) · Rule · Config (`CreateTab`). Roster: role meters, members table (`ResolveColumns`: member · role (a dropdown, `CoreManager:SetMemberRole`) · place · origin · presence · actions), the Discord's waiting people, guests of the night, invite from the guild (a dropdown) or by name. Rule: `DrawLootPointer` and the rule in sentences. Config: the format (dropdown for 3+ sizes), the Discord link (dropdown), penalties (Save with state), raid leader ranks |
| `CoreManager:SetMemberRole(key, role, core)` / `:SetMemberBench(key, bench, core)` / `:MemberPresence(key, core)` | #346: what the roster's controls did to the record themselves: a member's role (one of the four) and titular/reserve (not for a Discord core's own people), told with the roster; presence in percent (RaidTracker) |
| `GuildOS:ShowCoreSignupFrame()` | #346: one card a core: name, size and where the player stands (starter, reserve, "request sent 3h ago", missing roles, full) always in sight; when it raids and who leads it (`core.schedule`, `core.leader` when the site sends them, else "no … set"); "Loot: <rule>" and the player's presence; the role coverage; a note and Ask for a place (primary) or Cancel request (danger, no hover needed); See the rule (Loot window). `f.states[core]` is each card's state |
| `CoreManager:SignupState(core, playerKey)` | #346: `{ member, bench, pending (ts), missing = { tank, healer, mdps, rdps }, full, schedule, leader, presence }` for the card |

## The guild bank — Compat, GuildBankPlan.lua, GuildBank.lua, UI/GuildBankPanel.lua (#380)

| Function | What |
|---|---|
| `Compat.HasGuildBank()` | whether the client and server have a guild bank (`C_GuildBank.IsGuildBankEnabled`) |
| `Compat.GuildBankTabCount/TabInfo/Slot/ItemLog/MoneyLog/Money` | reading the bank |
| `Compat.GuildBankPickup/Split/SetGuildBankCurrentTab/CursorHasItem/ClearCursor` | moving items |
| `Compat.RegisterGuildBankEvents(frame)`, `Compat.IsGuildBankerInteraction(kind)` | open/close and slot events |
| `Compat.ItemInstant(item)`, `Compat.ItemDetails(item)` | id/icon/class without cache; name/quality/level/stack |
| `GuildBankPlan.GroupOf/SortKey/Target/PlanMove/Apply/CountMoves` | pure ordering and the next move |
| `GuildBank:Index()/CountOf(id)/Newest()/Fill()/Preview(tab)` | what the picture holds |
| `GuildBank:ReadOpenTabs/ReadLogs/MergeStream(k, list)/Contributions(days)` | scanning and the ledger |
| `GuildBank:PublishSnapshot/ApplySnapshot/Ask/OnAsk/PublishHistory` | sharing (domain `gbank`) |
| `GuildBank:SetNeed/NeedOf/NeedRows/ShoppingList` | needs (domain `gbankneed`) |
| `GuildBank:Request/SetRequestState/RequestRows` | requests (domain `gbankreq`) |
| `GuildBank:CanOrganize(tab)/OrganizableTabs/StartSort/PauseSort/StopSort` | organizing at the bank |
| `GuildBank:ParseItemInput(text)/IsMe(name)/ClassOf(name)` | helpers |
| `GuildOS:CreateGuildBankPanel(container)` | the Bank tab |

## Starting the raid — Compat + CompanionImport.lua (#400, guildos-web #603, specs/115)

| Symbol | Description |
|---|---|
| `Compat.SetRaidSubgroup(index, group)` / `Compat.SwapRaidSubgroup(i1, i2)` / `Compat.CanSwapRaidSubgroup()` | A raid member into a group, two members trading groups: the globals (still globals on all three clients), pcall'd; false where missing or raising. `compat-guard` flags a direct call. Without the swap, a full group takes nobody and no arrange is offered |
| `Compat.IsGroupLeader()` / `Compat.IsLeaderOrAssist()` | Whether I lead my group (false outside one), and whether I may invite and arrange: alone, the leader, or an assistant. A secret `UnitIsGroupLeader`/`UnitIsGroupAssistant` answer counts as no and never raises. `Compat.CanInvite()` is `IsLeaderOrAssist` |
| `CompanionImport:ButtonRaid(now)` / `:IsMine(roster)` | The raid of the button: the nearest while now is from an hour before its start to three hours after it (start from three hours ago to an hour ahead, spec 115), a tie going to the one under way. The kept roster is weighed first and the inbox's copy of the same raid skipped: a paste is the newest word on its raid, moved start included. A roster pasted by hand (`pasted`) counts whatever its guild (ruling R9); the inbox's only when `OfThisGuild`. `IsMine`: whether this character is in its `owners` (GOSROST1 v7); a secret name is never compared |
| `CompanionImport:Freshest(roster)` | The kept roster when it is the same raid as `roster` (pasted since the inbox was read), else `roster`: the owner's prompt acts on and shows it |
| `CompanionImport:Load(raw)` | A pasted roster, kept with `pasted = true`. Another guild's is taken with a chat line saying whose (R9: a federation core's leader in another guild); it reaches the buttons, the Raid plan and the loot rule, never the calendar, the prompt or the raid tracker's nights, which read the inbox's (`_webRaids`, `db.companionRaids`) |
| `CompanionImport:ActiveRoster(now)` | What the Web tab and `/gos roster` act on: `ButtonRaid` when there is one, else the kept roster (`Current`), as before. The paste window passes `Current()` |
| `CompanionImport:CanInvite/CanTrim/CanOrganize(roster)` | Each on `roster`, the active one by default. Invite and organise need leader or assistant (`Compat.IsLeaderOrAssist`), trim the leader (`Compat.IsGroupLeader`); organise refuses in combat |
| `CompanionImport:InviteAll(roster)` | Invites who the plan still needs, as many as the group has room for: four alone, a party's free seats, all in a raid. Never me, nobody here, no guildmate the roster shows offline, nobody asked less than a minute ago (`Import._asked[key] = GetTime()`, session only: they wait, holding a party seat, and are asked again after the minute). Returns `(invited, here, err, offline)`; a full party, or one whose seats the waiting hold, with people left is an error |
| `CompanionImport:OrganizeGroups(roster)` | Into the site's groups: a move where a group has a seat, a swap where it is full (the partner whose own group is the mover's first, then one with no planned group, then one planned elsewhere). Nobody outside the plan moves but as a swap's half; two raid lines that match one planned person (first names read without the surname, Forever) are neither moved. Returns `(placed, err)` |
| `CompanionImport.OfflineLine(offline)` | "Offline, not invited: …", names made inert, or nil |
| `RaidStart:Next(roster)` | The next step from the live group: `{ kind = invite4/convert/inviteRest/arrange/done/blocked, count, reason, offline, waiting, label }`. A roster that fits a party never converts; arrange counts who the click can place; in a raid the waiting never hold the button (arrange or done meanwhile), alone or in a party they block it while they hold every seat |
| `RaidStart:Run(roster)` / `:Label(step)` / `:Say(result)` | The click (convert only converts; the rest come on the next click); the button's text; the result's line and the offline line |
| `RaidStart:Click(roster, titled)` | One click of the button wherever it is (the prompt, the Now and Web tabs, `/gos raid start`): `Run`, its lines in chat (`titled`: after the raid's name, "Onyxia · …"), and every button on screen repainted (`GuildOS:RefreshRaidSteppers`). Returns `Run`'s result |
| `RaidStart:AskGuildRoster()` | `Compat.GuildRoster()` at most every 30 s (`ROSTER_ASK_GAP`), in a guild only: called while a button shows, so a guildmate who just logged in is not passed over as offline |
| `CoreInvite:Next(core)` / `:Run(core)` / `:Click(core)` | A core's "Invite all" (Raids › Cores, ADR-0060): `{ kind = invite/convert/arrange/wait/done/blocked, count, reason, survey }` from the live group; the click invites every seat the group has room for (one a click after the game dropped a batch), converts, or arranges; `Click` prints and repaints |
| `CoreInvite:People(core)` / `:Survey(core)` / `:Arrange()` / `:WantedGroups()` | The night in invite order (starters by role, guests, reserves); each with `state` here/offline/declined/elsewhere/notfound/waiting/invite; the raid into Raid Tools' groups (`RaidTools:RememberGroups`) else the site's (`RaidTools:SitePlannedGroups`), never removing anyone |
| `CompanionImport.OfThisGuild(roster)` | Whether a roster is this character's guild's: one with `guild` (GOSROST1 v7, the site's `bareGuildName(Guild.name)`) only when `GuildOS.SameGuildName` says it is `GetGuildInfo("player")`'s; one without, from an older site, always. Never accepted on a doubt. `ConsumeInbox` drops the others (not kept, not on the calendar, no button, no prompt), `ButtonRaid` skips the inbox's (not a hand paste). `GuildBlock` compares the GOSGILD1's `guild` the same way |
| `GuildOS.FoldCase(s)` / `GuildOS.BareGuildName(name)` / `GuildOS.SameGuildName(a, b)` (Core/Utils.lua) | The site's guild-name comparison (`tracks.ts` `sameGuildName`, JS `toLowerCase`): lower case past ASCII for Latin-1 (À-Þ, not ×) and Cyrillic (Ѐ-Я) in UTF-8; trimmed and a pair of `< >` around the whole name off, as `bareGuildName` (it does not collapse inner spaces, so neither does this). An accent is another letter |
| `CompanionImport:SayForeign(guild)` / `:ForeignLine()` | An inbox whose rosters were all dropped for their guild says so, once a session, in chat: "The website's raids are for the guild %s, not %s.", names inert; a character with no guild gets "…, and this character is in none." on the Web tab only, no chat. The line stays for the Web tab's reason line (while nothing is in hand) until an inbox with this guild's raid is read |
| `CompanionImport:OutsideThePlan(roster)` | Fit to plan reads the group as the stepper does (`planned`, `planMatcher`, `unitKey`): a Forever unit with its surname apart, or a first name one planned person has, is that person; a first name two share stays; me never, by unit (`Compat.IsPlayer`) |
| `RaidStart:OnLogin(now)` | Core's InitModules, 4 s after the inbox read: the owner's prompt for the owned raid (`Owned`: inbox, this guild, `IsMine`) from 30 min before its start to 60 min after, the nearest, unless shown; a timer at start − 15 min for each owned raid further away (`Arm`, once a session; `Due` when it fires; while the prompt is up for another raid whose step is not done, `Due` asks again 2 min later, and never past an hour after the raid's start) |
| `RaidStart:PromptDismissed(roster, later)` | The prompt put off (Later or ×, not Raid ready): if it was the login's, the deferred digest (`Digest.deferred`) shows now, or at its own time. `later` (the Later button, audit B18): asks again in 10 min, until an hour after the start; × puts it off for good |
| `SoftRes:SheetInForce(now)` | The imported sheet counts until its raid night is over (`LootRule.InWindow` of `meta.raidStartsAt`, else `importedAt`), or while its night is to come; `ActiveItems` returns nothing after (audit B14) |
| `CoreManager:FindCore(name)` | The core named (active when nil), or nil: never made. The read-only getters (`GetRaidSize`, `GetLootConfig`, `GetPenalties`, `GetMembers`, `GetSignups`) use it; `GetCore` still makes one on demand for writers (audit R19) |
| `RaidStart:PromptedSet(now)` / `RaidStart.PromptKey(roster)` | `GuildOS.db.raidPrompted = { [raidId .. ":" .. startsAt] = shownAt }`, over a week old dropped on every read: one prompt per raid and start, across logins and the owner's characters; a moved start asks again |
| `RaidStart:Prompt(roster, now)` / `:PromptedAtLogin()` | Remembers, then `GuildOS:ShowRaidPrompt`; whether this login showed one, so `Digest:ShowOnLogin` gives way (its news wait, untouched) |
| `GuildOS:ShowRaidPrompt(roster)` / `GuildOS:RaidPromptShowing()` (UI/WebPanel.lua) | The prompt: the raid's name, "Starts in N min" / "Started N min ago", how many are coming, the stepper (primary) and Later. "Raid ready" closes it; Later and × put it off (`PromptDismissed`); blocked is greyed with the reason (two lines at most), never hidden. Closes a digest still open. `RaidPromptShowing`: the roster it is up for, or nil |
| `UI:CreateRaidStepper(parent, opts)` / `GuildOS:RefreshRaidSteppers()` (UI/WebPanel.lua) | The one Iniciar raide button: `opts.roster` (function), `done` (ready's click; without it ready is off), `note` (function(roster): a line in place of the step's), `paint`. Repainted on GROUP_ROSTER_UPDATE, PLAYER_REGEN_*, GUILD_ROSTER_UPDATE (1 s coalesce), after a click and every 5 s while shown, never from OnUpdate. On the prompt, Raids › Tonight's Planned raid card (#604: moved from the Web tab; in place of Invite and Groups, on `ActiveRoster`; its note, with nothing in hand: "Import a roster first.", the foreign line being the empty state's; the screen's GROUP_ROSTER_UPDATE refresh coalesced to 0.5 s, laid out once) and the Now tab (`Agora:StartRaid`: `ButtonRaid` while `CanInvite`) |
| `GuildOS:CreateTonightPanel(parent)` / `UI.Tonight` (UI/TonightPanel.lua) | Raids › Tonight (#604, specs/tonight), the raids hub's `tonight` sub-tab and the room's first entry. Data (frame-free, tools/tonight.lua): `Tonight:Raid(t)` the next raid `{ source = "site"|"calendar", title, when, rsvp, rsvpText, rsvpWarn, roster, event }` (the site's `ActiveRoster` unless started > 6 h ago; the calendar's `Agora:NextRaid` when earlier and not the roster's mirror), `Tonight.SiteRsvp(roster)`, `Tonight.RsvpText(status, site)`, `Tonight:MyTasks()` ({ boss, text } a boss), `Tonight:LootLine()` (`RaidPlan:LootRuleLine`, else `LootRule:Active`), `Tonight:EmptyText()`, `Tonight.Summarise(roster)`. Screen: the Tonight card (answer, tasks, loot, Sign up to a core, Raid plan, Open calendar), the Planned raid card while a site roster is in hand, else an empty state |
| `/gos raid start` | One step, as a click, on `ButtonRaid` (the raid near now, a hand paste included; never a kept raid days away, then it says no raid starts now), the line after the raid's name; in the help under Raid and loot |
| `RaidPlan:Current()` / `LootRule`'s `rosterRule` (`Night`, `NightStatus`) | The plan and the loot rule of `ActiveRoster` (the raid the buttons act on), not of the kept roster: the plan window's rule line is its raid's |
| `tools/raid-prompt.lua` / `tools/raid-start-ui.lua` | The prompt's timing and once-only set, the guild binding, the digest, the roster ask, the plan; the button and the prompt on screen (dashboard-layout's stub frames) |


## Birthdays (#428)

| Function | Notes |
|---|---|
| `Birthdays:For(key)` / `:TooltipLine(key)` / `:Mine()` | The birthday of a character's alt group (newest entry of the group, a tombstone reads as none): `{ day, month }` or nil; the roster card's line (#427), "Birthday: 14/03" or nil; mine |
| `Birthdays:SetMine(d, m)` / `:SetMineText(text)` / `:ClearMine()` | The member's own, published on `birthday` (GUILD only); unticking tombstones every character of the group |
| `Birthdays:SetFor(key, d, m)` / `:ClearFor(key)` / `:Command(rest)` | An officer's correction; `/gos birthday [name] <DD/MM \| off>` (alias `aniversario`) |
| `Birthdays.Parse` / `.Valid` / `.OnDay` / `.Newer` / `.JoinAnchor` | Pure: the typed date in the language's order; 29/02 on 28/02 in a year with none; newest `at`, tie to the tombstone; the join anniversary from the current passage, else `firstSeen`, never a date from the first look |
| `Birthdays:Today(now)` / `:GetDigestLines(now)` / `:ToldToday` / `:MarkTold` / `:TellInChat` | Today's dates on the realm's calendar; the digest's lines once a day at login, in chat when the digest is off |
| `Birthdays:VirtualEvents(fromT, toT)` / `:Shows(kind)` / `:SetShows(kind, on)` | The calendar's drawn yearly dates (`Calendar._Occurrences`), never in `db.events`; the two filters |
| `Birthdays:CheckAnnounce(now)` | An officer's /g line (setting `birthdayAnnounce`, off): claim, wait, say unless said or a lower name claimed; `said` kept by every client in `db.birthdaySaid` |
| `Birthdays:Backfill()` / `:PublishSelf()` / `:Departed(present)` | Officers re-send all, a member their own at login; whoever leaves takes theirs along |
| `GameCalendar:PutNextBirthday()` / `Compat.CalendarCreateGuildAnnouncement(spec)` | WoW: Forever: the next birthday of the month into the game's calendar, one click each |

## The Family tab — FamilyHealth.lua, UI/FamilyPanel.lua (ADR-0048)

| Function | Notes |
|---|---|
| `FamilyHealth.Percent` / `.Outdated` / `.Version` / `.Nonce` / `.NewNonce` | Pure: percent of the cap; a version older than ours (nil: can't tell); an answer's version and a ping's nonce held to their shapes |
| `FamilyHealth.PongFields` / `.ReadPong` | Pure: the "pong" fields (nonce, addon version, auto-invite, members, family key version) and their reading |
| `FamilyHealth.CanEditFamily(fam, guild, rank)` | Pure: the permission gate, a guild master (rank 0) of a family guild; officers read-only |
| `FamilyHealth.BuildRows(fam, d)` / `.Alerts(rows, o)` | Pure: one row a guild (members of cap and source, GM, officers heard, last officer heard, versions, auto-invite); the alerts (full, quiet, noinvite) |
| `FamilyHealth.LogAdd` / `.LogSet` / `.LogExpire` / `.SameName` | Pure: the forwarded recruits' log, capped at LOG_MAX and LOG_TTL; a took names the entry; open past LOST_AFTER reads lost |
| `FamilyHealth:Rows()` / `:CurrentAlerts(rows)` / `:Channel()` / `:Source()` / `:Shown()` / `:Routing()` / `:Target()` / `:CanEdit()` / `:Log()` / `:CanHear()` | What the tab reads; `Source` is /gos family status's first facts (site/relay, key version, ended at vN) |
| `FamilyHealth:Pref(k)` / `:SetPref(k, v)` / `:AutoInvite()` / `:SetAutoInvite(on)` | The alert thresholds (`fullPct` 95, `quietDays` 3, clamped; db.familyHealth.prefs); this guild's auto-invite switch |
| `FamilyHealth:TestPath()` / `:Ping()` / `:_OnPing` / `:_OnPong` | The test path from a click (timer addon message, else the "~" line), one a PING_GAP; officers answer by themselves from a timer |
| `FamilyHealth:Snapshot()` / `:Initialize()` | Officers heard into db.familyHealth.seen; chains Family's "took", wraps Family:Forward and Recruitment:FamilyInvite for the log, adds "ping" to Family.LINE_KINDS |
| `Family.LINE_KINDS` / `Family:JoinError()` | The kinds a channel line may carry (`fwd`, plus FamilyHealth's `ping`); the channel's refusal in force, read-only |
| `GuildOS:CreateFamilyPanel(parent)` | The Salão's Family (feature `family`, `/gos family` alone): Guilds, Alerts, Family channel (Rejoin, Test path), Forwarded recruits, This character, Family-wide routing |

## The Plus One and the raider's own /roll — LootRule.lua, Points.lua, LootMaster.lua (ADR-0057, ADR-0058)

| Function | Notes |
|---|---|
| `LootRule:PlusOne(rule)` | The rule's +1: the counter an `add` effect feeds and an `account` criterion reads lowest first, `{ acct, effect, entry }`, or nil. The ready-made `plusone` system (model `plus1`): weekly reset, `contested = true` on the add, `plus = true` on the criterion |
| `LootRule:Contested(winner, rows)` / `:AddsFor(effect, contested)` / `:PlusOf(c, rule)` | Another candidate gave the winner's answer; whether the add counts for that win; a candidate's +1 for the winner line and window (nil when its answer is not ordered by it) |
| `LootRule:SetPlusOption(field, value, coreName)` / `:SetCounterReset(acct, reset, coreName, every)` | The editor's options (`uncontested`, `offspec`, `shared`) and resets (`night`, `lockout`, `never`, `days` with `every` 1-60, `decay`) |
| `LootRule:IsSaved(coreName)` / `:SettingCounts(key, coreName)` / `:OrdersBy(k, rule)` | Whether a saved rule plays (its order is written out: the loot settings are not read); whether `attTiebreaker`/`recvPenalty` decides anything there; whether the order has a criterion (#778) |
| `LootRule:SetTiebreaker(k, on, coreName)` / `:SetMinAttendance(min, coreName)` | Change a saved rule's order or filter; called by `LootMaster:SetLootSetting`, which keeps the loot setting too |
| `LootRule:OrderText(rule)` / `:EncodeOrder(rule, max)` / `:DecodeOrder(text)` | The whole order in short names; the same on the wire (RULE), read aloud by the raiders' popups and never played |
| `LootMaster:WhyWon(sorted, rule)` | What decided a roll when the answer, the roll and the bid did not (WHY), nil when hidden from the raid |
| `Points.ResetOf(a)` / `Points:CounterCore(a)` / `:RuleCounter(a, key)` | How a counter's entries name its reset (`"d<N>"` for days); the elenco a shared +1 is kept in (nil: the pool in scope); the figure in that scope (decay applied) |
| `Points:AdjustCounter(a, key, delta, reason)` / `:CounterLog(a, limit)` | An officer's +1 adjustment (never below 0, ±100), told as a `cdelta` with its reason; the counter's history (`pool.clog`, never in a snapshot) |
| `LootMaster:PlusLine(winner, sorted, rule)` | `[+1] X wins (+1: 0) over Y (+1: 2)` under the winner line |
| `LootMaster:MlDraws()` / `:RollRange(r, place, mlDraws)` / `:WaitingRolls()` | The `mlDrawsRolls` loot setting (old way, `DRAW|sid` before ASK); the /roll range a click rolls (1-100, 1-99, nil); answers still waiting for their /roll line (3 s grace after the time, ranked last of their answer, "no roll seen") |
| `Spikes:Command(arg)` / `:Top()` / `:Lines()` / `.Timed(label, fn)` | `/gos debug spikes [off|reset]`: on for the session when typed, the five slowest GuildOS calls (frames' OnEvent/OnUpdate, Compat timers and tickers) when typed again, with the boot rows and the last logout's export ms |
| `Spikes:Mark(label, ms, kb)` / `:Marks()` / `:OnAddonLoaded()` / `:Start(atLoad)` / `:AllocTop()` / `:LongFrames()` | The load's steps with the Lua heap at each (always kept); `/gos debug spikes` once typed stays armed across loads (`GuildOSDB.__spikesArm`, until `off`) and starts at ADDON_LOADED, with a frame watcher (frames over `LONG_MS` for `WATCH_SECONDS`) and the calls that allocated most |
| `GuildOS.Timer` (Core/Core.lua) | `C_Timer` as GuildOS files take it (`local C_Timer = GuildOS.Timer or C_Timer`): After/NewTimer/NewTicker callbacks timed by /gos debug spikes while it records, the game's function otherwise |
| `GuildOS:PrintSVSize(done)` (Core/Commands.lua) | `/gos debug svsize`: about how many bytes each SavedVariables key takes (this guild's db key by key), a key a frame, the biggest `SVSIZE_SHOWN` |
| `RaidTracker:TotalsChanged()` | Drops the frame's kept lockout counts (GetTotalSessions / GetTotal25ManSessions / GetMissedStreak's recent nights); called wherever the sessions change |
| `Perf:BootRows(n)` | The n slowest boot rows as `{ label, ms }` |
| `Companion:MarkChanged()` | The export's data changed in a way the warm-up's signature misses: the next look (WARM_EVERY) starts a warm-up; the logout only ever writes the last finished one |

## Equal items in one roll — LootMaster.lua, LootHandover.lua (issue #772)

| Function | What it does |
|---|---|
| `LootMaster:CopiesFor(link, slot, inBags)` / `:CountCopies(...)` / `:CopiesInBags(link)` | How many equal copies one roll gives (1 under a council's rule); how many wait on the corpse, the table's list or the bags |
| `LootMaster:CopiesLeft()` / `:TimesText(text, n)` | Copies of the roll at hand not given yet; "2x [item]" |
| `LootMaster:StillAsking(rule)` / `:Beaten(name, rule)` | Answers still in the running, in the rule's order; whom a winner beat (the other winners left out) and those winners |
| `LootMaster:CopyGiven(award, row)` / `:CopyBack(award)` | A copy went out (true while the roll goes on); an undo puts it back |
