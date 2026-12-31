# WoW: Forever, read from the client before the beta opened

Build `wow_classic_beta` **1.60.1.69893**, installed 2026-09-17. Epic danielcosta42/guildos#4 asked the day-one
questions in game (`/guildos probe`). Most of them can be answered from the build itself, without logging in:

- **The API documentation.** `Blizzard_APIDocumentationGenerated`, as the client ships it, lists every documented
  function, event and enum, with its `Secret*` fields.
- **Blizzard's own UI code and TOCs.** They show which files load for which game type, and which old globals
  survive as compat shims.
- **The executables.** A legacy C global is registered by name; one that is in Anniversary's `WowClassic.exe` and
  in neither Forever's `WowB.exe` nor its Lua is gone.

The files come from wago.tools' CASC endpoint, pinned to the build. `tools/forever-scan/` does all of it again for
a new build (see the end of this page).

## Checked against the installed client

Once the beta finished downloading (`WOW-69893patch1.60.1_ForeverBeta`), `tools/forever-scan/casc_local.py` read
the same files out of the local CASC storage (`E:\World of Warcraft\Data`), without wago.

- **Blizzard's Lua and TOCs: 2,749 files byte-identical, none different.**
- **wago fills gaps from other builds.** For 175 of the files it served under this build number, the build has no
  such file. Everything below was redone on the local files alone, and nothing changed:
  - every API and event the addon uses keeps its classification;
  - the `camelot` directives (182, in 52 TOCs) are there;
  - the compat shims and their load filters are there;
  - every Lua definition relied on is there.
- **The API documentation is identical:** 6,554 functions, 1,794 events, 4,229 entries with Secret fields.
- **Unencrypted game tables are byte-identical** to wago's: ChrClasses, ChrRaces, ChrSpecialization, TraitTree,
  Difficulty.
- **Some tables have encrypted sections** under keys the client does not ship; it receives them from the server
  when content opens. wago has zeros there too, so its CSVs show only the readable records. Every readable region
  matches byte for byte.

| Table | Records | Encrypted | Hidden |
|---|---|---|---|
| Map | 81 | 8 (keys `0DA4670DB36FB2A9`, `D2C028CB7AC14D0B`, `DA0E7785727A0A65`) | IDs up to 3164; the highest readable is 3109 |
| MapDifficulty | 146 | 4 | IDs up to 6448; the highest readable is 6345 |
| DungeonEncounter | 398 | 57 | bosses not yet visible |
| Item | 9,065 | 56 | items not yet visible |

## What Forever is, to an addon

- **Its game type is `camelot`**, the "Project Camelot" name. Blizzard's TOCs filter on it
  (`[AllowLoadGameType camelot]`, `## AllowLoadGameType: standard, camelot`).
- **It runs the retail interface.** It loads the cooldown viewer, the damage meter, Edit Mode and retail character
  creation. `[Family]` resolves to the Mainline folders, with Forever-only overrides under `[Game]`. Those override
  files have no names in the community listfile yet, so they cannot be read.
- **It is neither `classic` nor `mainline`.** TOCs name it separately from both
  (`[AllowLoadGameType mainline, camelot]`, `classic, camelot`). So:
  - **Classic shims do not load.** Among the functions that exist only in `Blizzard_Deprecated/Classic/*`,
    `UnitBuff` and `GetTalentInfo` are the ones GuildOS calls; only `Core/Compat.lua` calls them, and it has the
    namespaced paths.
  - **The talent shims do not load either.** `Blizzard_DeprecatedSpecialization` declares
    `## AllowLoadGameType: classic, standard`.
  - **The rest of the compat addons carry no filter and should load:** chat, guild script, combat log,
    Battle.net, raid warning. That keeps `SendChatMessage`, `ChatFrame_AddMessageEventFilter`, `GuildSetMOTD`,
    `GetGuildRosterMOTD` and `CombatLogGetCurrentEventInfo`.
- **The server keeps the guild's chat (measured in game, 2026-10-07, #126).** The guild is a club: `C_Club.GetGuildClubId()` answers, and `C_Club.GetStreams` lists Guild (`streamType` 1), Officer (2, to who may read it) and any channel the guild made (4, `Other`); 3 is `Discord` and 0 `General`, neither shown. After a login the Guild stream held 102 messages from before it; `RequestMoreMessagesBefore` brought more. A message is `{ messageId = { epoch, position }, author = { name, classID }, content }`, the epoch in microseconds, with no `timestamp` field. The lists, ranges and messages are `SecretInChatMessagingLockdown`: nothing of the club is read during one, and the feed keeps what it shows. The Guild > Chat tab and the Now card read it through `Compat.GuildChatHistory` and `Compat.GuildChatStreams`; only /g is also kept on disk.
- **UI experience presets.** `C_GameRules` has `SelectClassicExperiencePreset` and `SelectModernExperiencePreset`:
  the player can choose a classic or a modern UI.
- **No detection API.** There is no `C_GameRules.IsCamelot`, and `WOW_PROJECT_ID` has no Forever constant in the
  UI code that could be read. `GuildOS.Client` keeps reading the interface number.
- **Interface: 16001**, by the `GetBuildInfo` rule for 1.60.1 (`%d%02d%02d`). No Blizzard TOC carries an
  `## Interface` line, and the client only tells an addon already running. What it is published on (#20):
  - the client's own crash reports, `_classic_beta_/Errors/*.txt`, carry `<Exception.Branch> 1.60.1` and
    `<Exception.WowProject> Camelot`, so the branch the rule reads is 1.60.1 and not 1.60.0;
  - Wago's registry lists exactly one Forever patch, `1.60.1`;
  - every addon already published for Forever declares 16001 (WowForeverTwitchEmotes,
    WordHunter-Learning-Forever, BetterBags, WoW-Translator).

  `GuildOS.toc` carried `20506, 16001` then (now also 16002, #784). The beta did load GuildOS, but that proves only that one of the two
  numbers the beta zip stamped matched. **If 16001 were wrong the upload would still go through** — see below —
  and the cost would be in game: out of date on Forever until someone ticks Load out of date AddOns.
  `/guildos probe` on the beta reads `select(4, GetBuildInfo())` and settles it outright.

## Secret Values: the retail system, in full

- **The scale.** 4,025 documented entries carry `Secret*` fields on Forever, against 3 on Anniversary.
- **Chat lines and senders.** `CHAT_MSG_GUILD`, `OFFICER`, `WHISPER`, `SYSTEM`, `CHANNEL` and `SKILL` are
  `SecretInChatMessagingLockdown`: the line and the sender arrive secret. The channel name is `NeverSecret`.
- **Addon messages.**
  - `CHAT_MSG_ADDON` carries no secret flag.
  - `C_ChatInfo.SendAddonMessage` is `SecretArguments = NotAllowed`: a secret argument raises.
  - `Enum.SendAddonMessageResult` is retail's list; 11 is `AddOnMessageLockdown`, which the compat core already
    falls back to.
- **Units.** `UnitName`, `UnitClass`, `UnitGUID`, `UnitRace`, `UnitSex`, `UnitIsGroupLeader` and
  `UnitIsGroupAssistant` return secrets when the unit's identity is restricted. Blizzard's own unit frames ask
  `C_Secrets.ShouldUnitIdentityBeSecret` for any unit, so party and raid members are not exempt.
- **Stats.** `UnitStat`, `UnitHealthMax` and `UnitPowerMax` are secret while stats are restricted.
- **Combat log.** `COMBAT_LOG_EVENT_UNFILTERED` has `HasRestrictions`. GuildOS registers it only on Anniversary
  (RaidHUD).
- **Chat filters** are safe: `ChatFrameFilters.lua` calls an addon's filter only when `canaccessvalue` says the
  values can be read.

Addon code may pass a secret along — `FontString:SetText` takes one — but matching, comparing, concatenating,
indexing or doing arithmetic with it raises.

### What this pass changed in GuildOS

- **`Compat.IsSecret(...)`:** true when any argument is secret; always false on a client without the system.
- **`Compat.UnitIdentity(unit)`:** name, realm and class file, or nothing when the unit's identity is secret. The token itself can be secret too: a restricted unit's tooltip hands one over, and `UnitClass` refuses it outright in addon code ("Secret values are only allowed during untainted execution"), so the token is checked first (#116).
- **Chat handlers:** each one that reads a payload returns first when it is secret.
  - `Mentions`, `NoteCommand`, `RosterLog`, `RecruitScanner`, `BanList`;
  - `Recruitment`'s welcome and auto-invite;
  - `LootMaster`'s roll capture (a roll made while chat is locked down is missed, not misread);
  - `AllianceChat` on its channel, and `GuildChat` on /g (#124), which also leaves out a secret GUID's class.
- **Group-unit loops skip a member they cannot read:** `RaidTracker`, `Points`, `LootMaster` (seven places plus
  the trade window), `PugInspector`, `SoftRes`, `RaidTools`, `CompanionImport`, `SpecChecker` and
  `ConsumableChecker` (Anniversary only today).
- **Own stats:** `DataCollector:CollectStats` leaves a restricted stat out instead of serialising it.
- **The addon-message path** records a secret argument as `"secret"` and never sends it.
- **`ChehulNet` (`DetectLayer`)** skips a secret GUID. The file is shared verbatim with the other Chehul addons:
  copy the change there.
- **Two small ones:** `RecipeTracker:ScanCraft` checks `GetCraftInfo` too, and `ChatTweaks` checks
  `ChatFrame_AddMessageEventFilter` before registering.
- **Names with a surname, in commands (issue #49).** `/guildos note <name> <text>` read the name as the first word, so a Forever name ("Lethaniel Blightwood") lost its surname into the note. `GuildOS:SplitNameAndText` takes the first two words when they are somebody on the roster, and `GuildOS:RosterKey` keys the note the way the roster frame does. **The popup's edit box** is `EditBox` / `GetEditBox()` on Forever and `editBox` is nil: `Compat.PopupEditBox` reads either.
- **The test.** `tools/secret-values.lua` (luajit, 53 checks) loads the real Core, Compat, Utils and twelve modules
  under a stubbed client, with a secret that raises on every use. Each handler also gets a readable line, so one that
  returns unconditionally fails too.
  - **Mutation check:** 23 of 24 hand mutants are killed.
  - **The survivor is the trade window's guard.** Lua 5.1 never calls `__eq` between a table and a string, so the
    stub cannot make that comparison raise the way the client does.

## Gone on Forever

In Anniversary's executable, and in neither Forever's executable nor its Lua:

| Function | What it means for GuildOS |
|---|---|
| `GetNumTradeSkills`, `GetTradeSkillInfo`, `GetTradeSkillLine`, `GetTradeSkillItemLink`, `GetTradeSkillRecipeLink` | Classic professions are gone; Forever has retail's `C_TradeSkillUI`. `RecipeTracker` already reads them guarded, so it finds no recipes rather than raising. Reading recipes through `C_TradeSkillUI` is the next piece of work, best designed with the beta open. |
| `GetCraftInfo`, `GetNumCrafts`, `GetCraftItemLink`, `GetCraftDisplaySkillLine`, `CRAFT_SHOW` | No Craft frame at all. `CRAFT_SHOW` is registered as expected-missing (ADR-0020), so it is recorded without being called a start-up problem. |
| `OnTooltipSetItem`, `OnTooltipSetSpell`, `OnTooltipSetUnit` (as tooltip scripts), `tooltip:GetItem`, `tooltip:GetSpell`, `tooltip:GetUnit` | The retail tooltip, read out of the build's own `Blizzard_SharedXMLGame/Tooltip` (`casc_local.py`, see below). Hooking is `TooltipDataProcessor.AddTooltipPostCall(dataType, fn)` — one registration per data type, serving every tooltip at once and calling `fn(tooltip, data)`. Reading is `TooltipUtil.GetDisplayedItem` (name, link, id), `GetDisplayedSpell` (name, id), `GetDisplayedUnit` (name, unit, guid). `OnTooltipCleared` is still a script. Compat takes this path where the frame has no script (ADR-0020). |
| `InviteUnit`, `InviteByName`, `GetItemQualityColor`, `GetItemCount` | Moved to `C_PartyInfo.InviteUnit` / `C_Item.*` and the globals dropped: Forever's own `/invite` calls `C_PartyInfo.InviteUnit`, and none of its UI calls the old names. Direct calls raised on the click (invite from the site's roster, LFG, alliance and roster menus; the wishlist item search). They go through `Compat` now, and `compat-guard` flags a direct call (issue #43). |
| `GetNumTalentTabs`, `GetNumTalents` | No talent tabs. Forever uses `C_ClassTalents` and `C_Traits`, and `ChrSpecialization` has one row per class, named after the class. Each class is **one** trait tree (currency 3820, 51 points) with the three classic trees side by side in it, left to right in the classic tab order: columns 600 apart inside a tree, more than 2200 between trees (`TraitNode.PosX`, build 1.60.1.70009; the Hunter tree also carries a stale Lightning Reflexes at 102800). `SpecChecker` reads the points per band through `Compat.TraitTreeNodes` (issue #41). Group members are not inspected this way yet. |
| `GetLootMethod`, `ContainerFrameItemButton_OnModifiedClick` | Forever **has** master loot (its group loot frame calls `GetMasterLootCandidate` / `GiveMasterLoot`), but only `C_PartyInfo.GetLootMethod`, which answers `method, masterLootPartyID, masterLooterRaidID`: `LootMaster` read the second as the raid index and never recognised the master looter. Its bags are the retail container: no `ContainerFrameItemButton_OnModifiedClick`, and a modified click calls `HandleModifiedItemClick(link, itemLocation)` with the bag and slot in the location. Both fixed in issue #44. |

Nothing the probe inventory lists as documented on Anniversary is missing from Forever's documentation.

## The game data (wago.tools DB2 exports for this build)

Readable records only; eight maps and 57 encounters are still encrypted (see above).

- **No new raid among the readable maps.** Raids open on 2026-12-09, and the encrypted maps and encounters may be
  them. Six new instances, all five-player dungeons:
  - **City of Dalaran:** 9 bosses;
  - **Ruins of Lordaeron:** 7;
  - **Excavation Site: Wetlands:** 4;
  - **The Hall of Thanes:** 4;
  - **Half-Pint Tavern:** 2;
  - **Manor Mistmantle:** no bosses listed yet.
- **Sunken Temple** gains a 10-player and a 20-player version (difficulties 184, 201 and 215), with new encounter
  ids for its bosses.
- **Other new maps:** Dalaran City, Zephras Isle, Hyjal Crater (arena), Battle for Gilneas and Darkspear Islands
  (battlegrounds), and a winter Warsong Gulch.
- **6,715 item ids** that Classic Era does not have. The same ten classes.
- **Build 1.60.1.70707 (2026-10-30, product `wowf`):** the five dungeons beyond the four below, and both new raids, still have
  no `Map` or `DungeonEncounter` row. Half-Pint Tavern left the readable maps. What the client does name:
  - **Onyxia's Lair** is map 249, 40 players, encounter 1084. Blizzard's raid overview says level 60, the Drakefire Amulet
    in the bags, and 9 December.
  - **Blizzard's counts:** The Barrow Deeps has 8 bosses and Hyjal Summit 13, neither with an attunement.
  - **Kill statistics** (`Achievement`, category 14821) name who ends a place: Rath'mael (Ruins of Lordaeron), Shade of the
    Archmage and Lyn the Ignored (City of Dalaran), Durgen Dirgehammer (Hall of Thanes), Blazeroar (Alcaz Prison), Nanaya,
    Cinder, Bolt and Snowtalon (Shaper's Terrace), The Wild King (Hyjal Summit), Sonya Darkhallow (Barrow Deeps). Their
    criteria trees are still empty, so no encounter id comes with them.
  - **Raid and dungeon names in every language** come from those strings and from `AreaTable`, before the maps themselves.
  - **The table's `OrderIndex` is not a route:** it ended City of Dalaran on Mana Wraith, and Ruins of Lordaeron on Bjork
    (issue #235). The way through and its end are in `Data/ForeverDungeons.lua`.
- **The beta:** 2026-09-17 to 2026-10-21, level cap 30, no raids. Launch 2026-11-04; raids 2026-12-09.
- **Chat lines, guild invites and /who need a click.** `SendChatMessage` is `HasRestrictions` in every beta build's API
  documentation, 69893 included, and on Anniversary 2.5.6 too, so the flag says nothing about when it started to bite.
  In game on 2026-10-02 (build 70170) a GUILD line sent from a `C_Timer` callback went nowhere; on 70205 the same line
  printed "Interface action failed because of an AddOn". That line is printed once a session, on the first block of
  any kind, so its absence on 70170 proves nothing. Also on 70170, an auto-invite answering a whisper printed but
  invited nobody, while the same invite from an Alt-click worked.
  `Compat.NeedsClick()` says so. On Forever the welcome waits in a popup, a keyword whisper's invite waits in
  another, and the scanner's whispers go one per click (issue #61). The welcome's claim still goes out when the
  officers decide, so the other officers stand down and the winner's popup stays up until it is sent or dismissed.
  The invite uses the whisper's name exactly as the game gave it, which is what an Alt-click's link invites with. The
  loot master (issue #63) sends from clicks already: announce, award, cancel, disenchant. Since #638 a roll's chat is only
  the item and a 5-3-2-1 countdown on every client, and every other roll line (answers, prio, rolls, winner) prints
  for the loot master alone. The countdown goes out on Forever too (#640, the maintainer sees the raid warnings
  there); only a chat probe on the same build that saw its timer line dropped turns it off.
  - **Measured, not assumed:** `/guildos probe chat` (issue #75) posts one line from the command and one from a timer,
    checks each by its echo in `CHAT_MSG_GUILD`, and saves the result with every block the game raised and the
    client's active addon restrictions (`C_RestrictedActions.IsAddOnRestrictionActive`: Combat, Encounter,
    ChallengeMode, PvPMatch, Map or Chat) in `GuildOSDB.probeChat`.
  - **Every block is named:** `ADDON_ACTION_BLOCKED`/`FORBIDDEN` (addon and function) and `MACRO_ACTION_BLOCKED`/
    `FORBIDDEN` (function) go to `/guildos errors`, once per event, addon and function a session.
- **The level cap is 60.** `GuildOS.Client.maxLevel` (70 on Anniversary) says it, and every check that means "the top
  level" reads it: the dashboard's raid-ready count, the roster's level colour, the Raiders panel, the top level
  bracket, the ding milestone and the recruit scan (issue #53). Before that, all of them assumed 70.

## Still for the game to answer

- **Chat lockdown.** When it starts on Forever. Public reports from retail 12.0 put
  `C_ChatInfo.InChatMessagingLockdown()` on during an instance encounter, an active Mythic+ or a live PvP match, not in
  ordinary combat; nothing has been read on Forever yet. If that holds, a `/roll` is readable once the boss is dead and
  roll capture works there; a roll line arriving secret while a roll is open tells the master looter so, once. The test
  is in issue #48: four moments in a dungeon, and `/console addonChatRestrictionsForced 1` forces it to try that message.
- **Who rolled.** Whether the `/roll` line carries the surname, and what `UnitName("raidN")` gives.
  `LootMaster:WholeRollerName` takes the surname joined, apart or missing, on either side (issue #48).
- **Group members' identity.** Whether it is restricted outside instances.
- **`GetRaidRosterInfo`.** Whether its names come back secret too. It is not in the documentation's secret list,
  and RaidTools, PugInspector, LootMaster's master looter, CompanionImport and RaidHUD read names from it.
- **The TOC suffix.** Whether Forever reads a `_Camelot.toc`. `GuildOS.toc` loads either way — it already did
  on the beta, from the plain file.
- **Recipes and specs.** The shapes of `C_TradeSkillUI` and `C_ClassTalents` / `C_Traits` for a real character,
  before recipes and specs are read from them.

`/guildos probe` records most of these in one run.

## Publishing for it

The CurseForge flavor exists (`gameVersionTypeId=88568`, beside Retail, Classic, TBC, Wrath, Cata, MoP and
Titan Reforged), and `BigWigsMods/packager` knows it as `forever`, alias `camelot`, TOC suffix `_Camelot`,
interface range `16???`. GuildOS publishes one file for both clients: `publish.yml` passes no `-g`, so the
game versions come from `## Interface: 20506, 16001` — a flavor named there would publish to that one and
drop the other without saying so. Verified by running the pinned packager against this tree: `Game version:
2.5.6, 1.60.1`, one zip, both ids in one upload.

**The publish never fails over a version.** An interface the store does not list falls back to the nearest one
of that flavor, and failing that is dropped with a `WARNING ... ignoring` — the job still goes green. So a
Forever version that stopped resolving would publish the file under Anniversary alone, quietly. **Read the
publish log** for `Game version:` and for `ignoring`; that is the only thing that says it landed. This is also
why the 16000 the beta used to stamp as a hedge costs nothing to drop: it would resolve to 1.60.1 anyway.

## Running the scan on a new build

```
python tools/forever-scan/scan.py <forever-build> <anniversary-build> <work-dir> [<WowB.exe> <WowClassic.exe>]
python tools/forever-scan/scan.py 1.60.1.69893 2.5.6.69795 %TEMP%/forever-scan "E:/World of Warcraft/_classic_beta_/WowB.exe" "E:/World of Warcraft/_anniversary_/WowClassic.exe"
```

It needs Python 3, `luajit` on the PATH and network access to wago.tools, and writes `<work-dir>/report.txt`. Given
the Forever executable, it reads the installed client's own storage (`casc_local.py`) and drops every file wago
served that the build does not have. The report covers:

- documented functions removed, new, flagged or present;
- undocumented globals that are gone, defined in Forever's Lua, or unknown.

The first run downloads about 3,500 files; later runs reuse them.
