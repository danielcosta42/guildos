# Guild OS Changelog

All notable changes to this project will be documented in this file.

## [2.18.1] - 2026-12-30

### Other
- A core's roster is no longer replaced by a much shorter list from an officer still on an older version.
- Cores made in game no longer lose their raiders when another officer with an incomplete copy of the core logs in or edits it.
- Allied and family chat: a line with a quest link or a word the language filter covered no longer shows several times.
- Officers' Room, Inactivity: the red number no longer counts members on the safe list.
- Attendance: with two raid teams, "missed last raid" looks only at the player's own team's raids.


## [2.18.0] - 2026-12-28

### Added
- Officers now see a reminder when the guild is not on the guildos.me recruiting list, with the address of a page that is already filled in.

### Fixed
- Guild bank: Organize now works for officers and any rank that may deposit and has withdrawals left in the tab today; before, only the guild master could use it.

### Changed
- Smoother after login and between pulls: the website export is prepared in much smaller steps.

### Other
- Family and allied chat: names keep their class colour when a guildmate's client passes the line on, and across logins.
- New /gos points info lists every points pool with its mode and settings, for support.
- The Accounts summary line now says which pool is open (the guild's or a core's) and when EPGP comes only from the loot rule.
- Loot table: a calmer look with item and class icons, a big clock, a roll time you pick with one click (10 to 60 seconds), +10 seconds while a roll is open, and the next item picked for you after Give.
- Officers' Room, Suggestions: "Keep rank" on a promotion candidate takes them off the list and off the red count until their rank changes. Officers share it, and Undo brings them back.
- Allied and family chat: names keep their class colour more often, with the guild tag shown or hidden.
- Soft reserves without softres.it: the raid leader or loot master opens a reserve window in game, raiders pick their items from the raid's loot list (/gos sr) or whisper !sr [item], and the reserves count for rolls and SR+.
- Answering a site raid's event in the game's calendar now signs you up on guildos.me (character linked on the site), and the event shows the raid's link.
- Guild chat: role tags [GM], [O] and [RL] before names (Settings › Chat).
- Raid › Raiders: filter by level range and group members by role.
- Allied and family chat: with the short tag, a guild shows the short name it chose on guildos.me (Config › Alliance) instead of its initials.
- Master loot: an officer can change who got an item after it was given (Delivered tonight > click the line); points, +1 and queue move with it.


## [2.17.0] - 2026-12-21

### Added
- New Chronicle › PvP board: monthly world PvP ranking of honorable kills, officer bounties and nemeses.
- WoW: Forever: your transmog now reaches guildos.me, so your character is drawn with the look you chose.
- Links to guildos.me copied from the addon now tell the site they came from the addon.
- Raids opens on Tonight: the next raid, your answer, your tasks per boss, the loot rule and core sign-up in one screen (#604)
- Groups has its own room; Guild Map, Do I know this pug? and Join requests are in the window's rooms (and its search); Export is on the members list and Raids › Sessions (#599)
- The Workshop and the Officers' Room list their entries in groups, and a screen switched off in Settings shows dimmed with where to turn it on (#599)
- The side bars' groups fold under their headings, and the Officers' Room starts with Maintenance and Guild folded (#599)
- GuildOS popups now wait until you leave a dungeon, raid or battleground, and every popup switch is on the new Settings › Notifications page.
- For you counts join requests, chat alerts, bank requests and craft orders (#602) (#608)
- Dialogs that remove, delete or reset now have a red confirm button that names the action ("Remove 12"), and Enter no longer confirms them; Enter confirms the other dialogs. Data audit's "Merge duplicate sessions" and "Zero the counters" ask first.
- Dialogs whose action cannot be undone now say so, and their red confirm button sits apart from Cancel.
- An action's result now shows on the card you clicked (green when it worked, red when it did not), empty Sessions, Points and Craft orders say what to do, and Bulk actions' preview says how many of the guild it picks.
- After a bulk promotion or demotion, Bulk actions offers Undo for a few seconds, which queues the same members back.

### Fixed
- Accounts no longer saves "*" (or any non-name) as a player; type one name, or use Award Raid for the whole raid. A "*" row saved by 2.16.14 disappears by itself.
- Members > From the alliance hides offline allies when Show Offline is unchecked.
- In the Officers' Room, Promote, Demote and Remove on a member's row now act in one click instead of sending you to Bulk actions (#573)
- Officers' Room: Promote, Demote and Remove on a member's row act in one click, using the same Next button as Bulk actions and presets.
- A guild loot rule saved on guildos.me is now the guild's rule in game too, shown read-only in the Loot window's Rule tab.
- When the guild's loot rule comes from guildos.me, the Rule tab shows the address of its page (Loot > Rule) to copy.
- Loot: The roll popup's countdown now follows real time at low FPS, so it no longer stays open after the roll has ended.
- Sync: A malformed multi-part message from another player is now dropped and counted in /guildos errors instead of being pieced together.
- WoW: Forever: Whisper on a crafter (the recipe card, the Craft Finder, an order) now reaches them by their whole name instead of failing with "No player named ...".
- Workshop › Enchanting now lists each enchant's materials on the recipe card.
- No more Lua error when hovering Cooldown Manager spells.
- Guild OS no longer uses the game's shared drop-down menus or fade animation on any client, two ways an addon can get blamed for "Interface action failed because of an AddOn".
- The roster's and the other small menus show a tick on the chosen line and a line under their heading.
- Officers' Engagement screen now shows how many people each member recruited (this week and over 90 days), read from the game's guild log, for every member, including invites made with /ginvite and members who don't run Guild OS (#572)

### Other
- Allied and family chat: players on your Ignore list are hidden there too, whatever way the game spells their name.
- A whisper from an allied guild member shows the guild the way you chose for allied /g (full name, short code or hidden).
- Ask the officers: send your officers a private question, concern or idea from Settings > Profile (or /gos ticket); the answer comes by Discord DM.
- Copy a member's name from the roster's right-click menu; rank actions now sit in their own section at the bottom.
- Promote or demote straight from the roster's right-click menu: a small card opens and one click makes the change.
- WoW: Forever — Barrow Deeps and Hyjal Summit nights now match the planned raid; professions catalog updated to the live game.
- Recruit Scanner remembers who you (or any officer) already whispered, splits results into New and Contacted, and lets you choose when a player may be contacted again.
- Recruit Scanner: a do-not-whisper list for players who decline, shared with your officers.
- Recruit Scanner: saved filters, several message templates with {NAME} and {GUILD}, several classes at once, and a Whisper + invite mode.
- The officers' tour now points to Hall › Alliance for the Alliance.
- Officers' Room > Inactivity shows each member's public and officer note, says who is on the safe list (and until when) instead of offering Remove, and a Keep button puts a member on the safe list for 7, 14 or 30 days or for good.
- New Workshop › Wanted: ask your guildmates for any item (crafted, farmed or bought); they send it by mail or trade from the list, and your want goes down by itself as items arrive.
- Beta notes: say the beta is on CurseForge and Wago's beta channel (#677)
- Roll popup (EPGP): shows your EP, GP and priority, and what the item adds to your GP for each answer (MS +75 GP · OS free).
- Loot › Accounts: while a loot rule from guildos.me is in force, its EP per boss and base GP are used (shown read-only), boss EP is given even with Auto-award off, and the site shows the pool as EPGP.
- EPGP: with no price set, items cost GP by slot from a chest price of 100 (ring 50, two-hander 200); the loot master sees the price when a roll opens.
- Form a group shows the right group size for Barrow Deeps (10) and Hyjal Summit (20) on WoW: Forever.
- Accounts says EPGP (EP / GP / PR) when the loot rule is EPGP, and the loot table shows each candidate's PR.
- GuildOS Lite: a long raid name on the guild window strip no longer covers your attendance; hover it to see the full name.
- Family chat lines show only the guild tag, without "Family" in front.
- Sync now tells you when the game refused GuildOS's sync channel, and re-registers it when a Sync hears nobody.
- Loot › Rule: with a loot rule from guildos.me, officers can set the disenchanter, bank character, loot threshold and announce options again.
- Master loot: opening a corpse lists its items in raid chat, once per corpse.
- Loot popup: the item now shows its icon in its quality colour, a bigger name and the game's tooltip on hover.
- SoftRes import reads softres.it's current CSV and Gargul exports; the import windows show their title and hint again.
- The Loot window keeps its Accounts tab when points are switched off on your character and the guild's rule uses them, with a button to turn them back on.
- The DKP switch in Settings › Modules is now "Points (DKP / EPGP)" and no longer disappears once turned off.
- A character with no talent points read no longer shows as the class's first spec (an Enhancement shaman as Elemental), and WoW: Forever reads the talent tree more reliably.
- GuildOS Lite gets the new logo, the runic G in silver, on its minimap button and in the AddOns list.
- New official GuildOS logo on the minimap button and in the AddOns list.
- GuildOS Lite is packaged and uploaded to CurseForge again (the packager needs an absolute release directory).
- GuildOS Lite, a lighter separate addon, now ships with the main addon's features from 2.16.
- GuildOS Lite shows a small strip under the game's guild window (next raid, sign up, attendance, menu); /gos lite hide removes it.
- GuildOS Lite tags allied guilds in chat with their short code, a dot or nothing.
- Cores made in game reach the members (#643)
- The roll countdown in raid warnings now also shows on WoW Forever.
- Raid chat during a roll is now just the item and a 5-3-2-1 countdown; everything else is in the GuildOS popup.
- Master loot table is simpler: three steps, one main button, extra actions under More.
- The loot popup now stays open and shows everyone's answers and rolls live, how the item is decided, and who won; the master looter gets it too.
- Officers with the permission on guildos.me can now manage the alliance from the game.
- one place in the Salão, managed from the game, and two chats that arrive (#626)
- a key binding opens GuildOS with the search focused (#598)
- The companion export now says who is online in the guild, so the GuildOS bot's /online can list them on Discord.
- Settings › Guild chat: choose how allied and family /g lines name their guild: full name, a short code or nothing, with a preview.
- A core's Config tab in a guild linked to guildos.me now says where its name and description are edited, with the site's address to copy.
- Forming a group: start it at a time on your clock (e.g. 21:30), not only in 15, 30 or 60 minutes; the group shows the clock time it starts.
- The guild bank tax lets the Guild Master choose how items are priced (auction, else vendor; auction only; vendor only), and the ledger says which price each withdrawal was taxed at.
- The loot rule now says plainly that the master looter still clicks Award to hand an item over: in the rule as players read it, under "Who decides", on the roll frame and on the raid's winner line.
- Hovering an item in the loot lists (history, wishlists, priorities, the loot council, the guild bank) and in the Hall's guild chat now shows its tooltip; hold Shift to compare.
- Hall › Family shows how the shared /g is doing: who of your guild is on the family channel and who is missing, the last /g heard from each guild, why lines were not shown or delivered, and whether your own /g reached the others. A long /g that loses its second line switches to one line automatically.
- WoW: Forever's welcome popup now comes to every officer online, and the first welcome sent closes the others; /gos welcome why says why a welcome did not come.
- Members can now see a guildmate's alts and main on the member card, not only officers.
- Members can declare an absence (Settings › Profile › Absence): while it runs they are never removed or demoted for inactivity and the missed raids do not count against them. Officers see it on the roster and in Officers' Room › Absences.
- Core roles and raid groups follow the talent spec on the classic clients (#577)


## [2.16.14] - 2026-12-15

### Fixed
- The Hall's Notice board shows each notice as a pinned note, like the Notices tab: who posted it and when, and no more text cut at the bottom.


## [2.16.13] - 2026-12-15

### Fixed
- Officers' Room › Presets: Apply now runs the preset right on the Presets screen (Next, progress, Stop) instead of taking you to Bulk actions.


## [2.16.12] - 2026-12-14

### Other
- The Audit › Readiness list no longer draws two columns on top of each other.


## [2.16.11] - 2026-12-14

### Other
- On WoW Forever, Upper Blackrock Spire now shows as its own 10-player entry (UBRS).


## [2.16.10] - 2026-12-14

### Other
- The roster's GuildOS version column no longer shows ? for your own character.


## [2.16.9] - 2026-12-14

### Other
- The GuildOS line on item tooltips now shows while you hold Shift (change it in Settings if you prefer it always on).
- New installs keep the default guild button; you can turn on the GuildOS guild panel in Settings or onboarding.


## [2.16.8] - 2026-12-14

### Other
- The "Left the guild" window no longer cuts off the days field in longer languages such as German.


## [2.16.7] - 2026-12-14

### Other
- Raid signups no longer show someone twice when they appear on both the website list and an allied list.
- New option keeps the recruitment popup quiet inside dungeons, raids and battlegrounds (on by default).
- Addon-only events no longer list a player twice when officers' clients sync with different realm names; existing duplicates are cleaned up.


## [2.16.6] - 2026-12-10

### Other
- Forever boss kills now record which items dropped, so the GuildOS site can show drop rates on each boss page.


## [2.16.5] - 2026-12-10

### Fixed
- WoW: Forever: an OK on a trial, a preset or another popup no longer promotes several members with one press of Next or F8; only a queue you confirm in Bulk actions, with its list of names, acts on several at once.
- After each press of Next the chat lists who was promoted or demoted and the /gdemote or /gpromote lines that undo it.


## [2.16.4] - 2026-12-10

### Fixed
- The game no longer asks for a channel password when Guild OS's hidden family or alliance channel has an outdated key; Guild OS asks the guild for the current key instead.


## [2.16.3] - 2026-12-10

### Fixed
- Fixed a freeze of about 2.5 seconds every 15–30 minutes in big guilds with the web companion on, when another addon (WeakAuras, Details!...) also ships LibDeflate.


## [2.16.2] - 2026-12-09

### Changed
- The web companion's background export no longer freezes the game for seconds about half a minute after login in big guilds.
- /gos debug spikes, once typed, also records the next /reload's load: each step with its memory, long frames, timers and the calls that allocated most.
- New /gos debug svsize: how big each part of Guild OS's saved data is.


## [2.16.1] - 2026-12-09

### Changed
- /reload and logout no longer freeze in big guilds: the companion export is prepared in the background and the logout only saves it
- /gos debug spikes also says how the last logout saved the companion export (reused, kept)


## [2.16.0] - 2026-12-09

### Added
- Cores: an "Invite all" button on a core's roster invites its online members and the night's guests, converts to a raid and puts everyone into the groups set in Raid Tools (or the site's plan)


## [2.15.2] - 2026-12-09

### Changed
- /reload and logout no longer freeze for most of a second in big guilds (the companion export at logout is up to 6x faster)
- The Raids tab opens without a multi-second freeze in guilds with many raid nights
- New /gos debug spikes: records GuildOS's 5 slowest calls this session, to tell us exactly what stutters


## [2.15.1] - 2026-12-09

### Fixed
- With Chattynator, allied guild chat now goes to the tabs that show guild chat, in the chat window you pick (Settings > Chat or /gos ally gframe)
- Messages posted in your guild's linked Discord now show in the Guild OS chat (a Discord tab next to Guild, and the Hall's chat card)
- Your own companion upload now includes your dungeon clears, so they count on the site even when the guild export is off.
- Fixed a long freeze (up to about a second) when GuildOS moved its hidden channels after the game's channels: it now moves one channel at a time.
- WoW: Forever: the welcome popup now reaches another officer when the first officer is AFK or leaves the popup open without sending.
- The Inactivity screen keeps the number of days you set after a /reload; the digest and the Hall use it too.


## [2.15.0] - 2026-12-08

### Added
- New loot system Plus One (+1): lowest +1 wins main spec, only contested wins add +1, weekly reset (or every N days / -1 per week), officers can adjust with a log
- Loot rolls now use your own /roll when you click MS or OS, so the whole raid sees every number (the old addon-drawn roll is a loot setting)


## [2.14.0] - 2026-12-07

### Added
- Officers whose alliance shares raids now see, when creating or editing a raid, a hint to open it on guildos.me to share it with their allies.


## [2.13.2] - 2026-12-07

### Fixed
- GuildOS's right-click and filter menus use the game's own menu system where the client has it, so they no longer taint the shared drop-down lists other addons and the game use.
- Chat Tweaks and the main window's title read the whole guild roster far less often in big guilds (fewer frames over 1 ms).
- Allied and family guild chat lines show again with Chattynator and Ellesmere Chat.
- New setting to choose the chat window for allied guild chat (Settings > Chat, /gos ally gframe).

### Changed
- /reload and logging out no longer freeze for ~2 seconds in big guilds: the companion export is compressed over several frames.


## [2.13.1] - 2026-12-07

### Changed
- Logging in no longer freezes for a moment in big guilds: big addon messages are prepared over several frames.


## [2.13.0] - 2026-12-07

### Added
- Officers can promote a core's guest to member; on a Discord-linked core the request goes to the site and applies after the next sync


## [2.12.0] - 2026-12-07

### Added
- You can turn off the join, leave and alt popups per character in Settings > Profile > Popups or with /gos popups (#539)


## [2.11.5] - 2026-12-07

### Fixed
- WoW: Forever: the raid countdown now ends at the real opening, 9 December at 23:00 UTC (the same moment in every region).
- WoW: Forever: Onyxia's attunement is labelled Tier 1.
- WoW: Forever: the attunement tracker also shows who holds the Brooch of the Wardens (Barrow Deeps), the Seal of Ascension (UBRS), the Skeleton Key (Scholomance), the Crescent Key (Dire Maul) and the Shadowforge Key (BRD).


## [2.11.4] - 2026-12-07

### Fixed
- GuildOS's hidden channels no longer take /2 or /3 from Trade, LocalDefense or General after entering a city or a loading screen; they are moved after the game's channels automatically.
- The channel probe no longer leaves a saved channel behind that could come back first at the next login.


## [2.11.3] - 2026-12-07

### Fixed
- The welcome popup now closes when another officer's welcome appears in guild chat, typed or sent by the addon, on any client version.
- On WoW: Forever the welcome popup waits a few seconds and does not appear if someone already welcomed the new member.


## [2.11.2] - 2026-12-07

### Fixed
- Family and alliance channels on WoW: Forever: Guild OS checks by itself, once per game version, whether background messages can go, so officers no longer need to type a debug command to send their hello and invite requests.
- /gos family status and the Family tab show the hidden channel check as on, pending or off, with the reason.


## [2.11.1] - 2026-12-06

### Fixed
- Family chat channel: members now pass the family's channel on to each other, so a character joins it without an officer with the companion online.
- Family chat channel: a brief site hiccup no longer makes everyone leave the channel, and characters that were stuck outside it rejoin.
- Family chat channel: with no family known, Guild OS asks the guild again every 10 minutes and when an officer comes online.


## [2.11.0] - 2026-12-06

### Added
- New Family tab: each family guild's members, officers, versions and alerts, at a glance.
- Family tab: see the family channel status and rejoin it, and test which officers answer.
- Family tab: log of forwarded recruits (sent, taken, invited, lost).


## [2.10.2] - 2026-12-06

### Fixed
- Guild family: a player sent to another family guild now reaches its officers on WoW: Forever even when the sender's channel probe passed, when their auto-invite is off, or when the sender is a main officer below the default rank
- Guild family: officers can whisper the player where they are sent (a checkbox at Send, in the right-click menu, or /gos family send -w), with their own text in Settings › Chat


## [2.10.1] - 2026-12-06

### Fixed
- Calendar: players who were offline when others signed up now receive those signups when the event catches up at login.


## [2.10.0] - 2026-12-06

### Added
- WoW: Forever bulk actions: Next (or F8) now promotes, demotes or removes several members per press
- Bulk actions: choose the key for Next (F6 to F12, or off) in the Bulk actions panel
- Bulk actions: if the game blocks a press, a copy box shows each member's line to copy and moves on by itself


## [2.9.21] - 2026-12-06

### Fixed
- WoW: Forever: family officers can send a player to another guild of the family again (right-click, join requests' Send, /gos family send); the send now always goes from a timer, with a hidden-channel fallback where the channel takes no addon messages
- Family send: failure messages say the real reason, and a successful send no longer claims no officer is online when the addon cannot know


## [2.9.20] - 2026-12-05

### Other
- Fixed: the loot table's "Your roll" now shows a button for every answer of a custom loot rule, by its label, and a player under the minimum EP shows "PR —" instead of a huge negative number.


## [2.9.19] - 2026-12-05

### Other
- Guild family: an officer can now send any player to another guild of the family, full main or not, from the right-click menu on their name (where the game client allows it), the Send button on a join request, or /gos family send <name> [guild]; that guild's officers get the invite to accept, and the officer is told whether any of them is online.


## [2.9.18] - 2026-12-02

### Other
- Fixed: a calendar event now reaches guild members who were offline when it was created, the next time they log in.


## [2.9.17] - 2026-12-02

### Other
- Winter Veil: guild members without the companion app now see the Secret Santa tab with its dates and status, shared by an officer's Guild OS, and can join from the game; wrapping and opening point to guildos.me.


## [2.9.16] - 2026-12-02

### Other
- Guild OS does less work in the background, especially in raids with its window closed: fewer roster reads on group and guild roster updates, no per-frame work for the minimap dots while they are off, and lighter Winter Veil snow.
- Big guilds no longer stutter on roster updates: the guild roster is read once per update instead of up to nine times, and the work after it is spread over several frames.
- Fixed: a points snapshot from an officer who missed some awards (after changing a setting, an item price or pressing Send to guild) no longer erases other officers' awards and charges.
- Fixed: a raid's loot rule set on guildos.me no longer applies while the raid group is in another raid or still in a city.
- Fixed: officers no longer record a second copy of each item the master looter gives, so the website shows each item once.
- Fixed: an item that reaches its winner more than 5 seconds after being given is now recorded instead of being lost.
- Fixed: when the master looter is not an officer, the officers in the raid now charge the item's points, and the master looter is told who charges them.
- Fixed: on WoW: Forever, the "delivered" and "charged" lines of an award are no longer lost silently.
- Fixed: a points snapshot from an officer who missed an award days ago, before a busy raid night, no longer erases that award.
- Fixed: on WoW: Forever, loot is given, recorded and charged under the winner's full name, so two raiders who share a first name are never mixed up.
- Fixed: when the master looter is not an officer, a lost message no longer skips the item's charge, and undoing the award gives the points back.
- Fixed: changing a points setting, an item price or a named reason no longer sends anyone's standings, so it can never erase points another officer awarded.
- Fixed: on WoW: Forever, a loot list that names a raider by first name only no longer matches them when another guildmate shares that first name, and records the full name when it does match.
- Fixed: an officer or member who missed points entries, even after several raid nights, now catches up from the other officers at login or on the next Send to guild.
- Fixed: an officer whose item prices or named reasons were out of date no longer reverts another officer's newer changes.
- Changed: receiving points updates from other officers no longer makes the game stutter while the points window is open.
- Fixed: two officers who each missed some of the other's points entries from the same few minutes no longer erase them when one presses Send to guild.
- Fixed: the on-time, stayed and raid-attended points given at a raid's end can no longer be erased by another officer's points snapshot.
- Fixed: a raid-end points award can no longer be paid twice to a player when its message arrives again much later.
- WoW: Forever: raid attendance is recorded with each raider's full name (first name and surname), so guild raids are no longer judged "less than 50% guild" and skipped.
- WoW: Forever: raid nights are named as the game names the instance, in your client's language.
- A short visit to a raid by a few guildmates no longer counts as a progression night, so it no longer lowers everyone's attendance. A night needs at least 10 people, or half the raid size, at its busiest.
- Turning the Raid tracker off no longer causes Lua errors when another officer's raid data arrives.
- Officers send raid attendance data to each other only when it has changed, instead of every five minutes.
- WoW: Forever: the raid tools and the group inspector show raiders by their full name instead of the first name alone.


## [2.9.15] - 2026-12-01

### Other
- Cores that showed their tag (like "momdwacht4") now show their Discord name, and a core renamed on guildos.me is renamed in game too, keeping its attendance, nights and points.
- Cores now use their own tank, healer and DPS targets set on guildos.me, instead of the size's default.
- Fixed: GuildOS no longer takes your /1 and /2: its chat channels now join after General and Trade. If it took them before, they come back on your next login.
- Changed: GuildOS's artwork now ships as compressed BLP textures, so the download is about half the size (11 MB to about 6 MB) and the art takes less video memory.
- Fixed: custom attendance penalties set by officers now sync to the other officers and are no longer reset on the website by an officer with default settings.


## [2.9.14] - 2026-12-01

### Other
- EPGP officers can now take back EP or GP given by mistake: in the Accounts tab, pick Take back EP or Take back GP under "Charge as" and click Charge, or type /gos points correct. EP never goes below 0, and GP never below the base GP.


## [2.9.13] - 2026-12-01

### Other
- Winter Veil looks cleaner: the still snow painted over the window's wood is gone; only the falling flakes remain.


## [2.9.12] - 2026-12-01

### Other
- The raid event GuildOS puts in the game's calendar now says to sign up in Discord or on guildos.me, since answers in the game calendar don't count yet.


## [2.9.11] - 2026-12-01

### Other
- Fewer stutters: profession, broadcast and audit sync now wait out combat and run in small pieces; the roster no longer redraws on every update.
- New /gos debug mem who shows which parts of GuildOS create the most memory churn.


## [2.9.10] - 2026-12-01

### Other
- Faster tabs and less memory: the window builds each screen the first time you open it.


## [2.9.9] - 2026-12-01

### Other
- Fewer stutters: guild bank, map and audit sync no longer do heavy work in the frame a message arrives.


## [2.9.8] - 2026-11-30

### Other
- Removed: GuildOS's cross-guild network (ChehulNet) for now; features that relied on it are gone until it returns in a reworked form: the recruitment beacon, guild ads heard in the game, the realm-wide crafter search, sending join requests by whisper, and announcing your own campfires.
- Changed: with no guild, the guild finder shows the site's list of guilds as a link to copy (https://guildos.me/guilds) until the companion brings the list into the game; join requests made in the game reach the guild through the companion.


## [2.9.7] - 2026-11-30

### Other
- Fixed: a big guild's login no longer freezes for a moment while GuildOS reads the website's raids: they are read a little at a time right after you log in.
- Fixed: the member history now stays within its limit of 1500 members at all times, instead of growing past it until the next roster check.
- Added: if your account still has an older copy of your guild's GuildOS data (for example from before a realm name change), GuildOS tells you once in chat and points you to Settings › Data and support to merge it.
- Added: /gos debug perf now shows where the time went while GuildOS loaded, under "Since load", even after resetting the counters.


## [2.9.6] - 2026-11-30

### Other
- Fixed: on WoW: Forever, professions, recipes, raid core sign-ups, journal entries, founding dates, LFG listings, groups, birthdays, event RSVPs, poll votes, craft orders and Winter Veil sign-ups from characters with a surname are now filed under the right member instead of being lost or mixed up with a guildmate of the same first name.
- Fixed: on WoW: Forever, an officer with a surname can undo a loot award and their awards are recorded in the loot history.
- Fixed: on WoW: Forever, the guild bank keeps each member's requests apart from a guildmate of the same first name, and crafter lookups no longer answer your own search or merge two crafters who share a first name.
- Known issue: on WoW: Forever, entries saved before this update under a first name alone (an old poll vote or event sign-up, for example) may stay behind as orphans; new ones go to the right member.


## [2.9.5] - 2026-11-30

### Other
- Fixed: the game no longer freezes for a moment about 45 seconds after an officer logs in. The member history scan is spread over frames, and sync replies and backfills go out paced instead of all at once.
- Fixed: trials sync only what changed, so officers online together stop resending the same trials to each other, and a decision still reaches an officer who missed it.
- Fixed: /gos commands now print their error instead of failing silently, and /gos debug mem warns before collecting garbage.
- Fixed: on WoW: Forever, guild messages from characters named First-Surname are matched to the right member.


## [2.9.4] - 2026-11-29

### Other
- Fixed: on WoW: Forever, "You are doing that too fast" after a loading screen (like the Deeprun Tram into Ironforge). GuildOS now waits a few seconds after each loading screen before sending its guild sync, and loot messages still go first.


## [2.9.3] - 2026-11-29

### Other
- Fixed: whispering the invite keyword twice in a row no longer sends two /who back to back ("You are doing that too fast"). GuildOS now waits 6 seconds after any /who, yours, another addon's or its own.


## [2.9.2] - 2026-11-29

### Other
- Fixed: stutter in big guilds. Checking whether a guild sync message comes from an officer no longer reads the whole roster for every message.
- Fixed: fewer roster reads while idle. With nothing on the group board, the roster is refreshed every 5 minutes instead of every minute.


## [2.9.1] - 2026-11-29

### Other
- Fixed: a member who leaves for another guild no longer brings that guild into your alliance or family chat. Their client stops using the old keys as soon as the guild changes, and leaves the old channels.
- Fixed: guilds that joined the alliance after the site's list was last read are still heard.
- New: /gos family status shows the family channel, key and link state, to diagnose a family chat that does not connect.


## [2.9.0] - 2026-11-29

### Added
- The recruit scanner finds many more players without a guild: after the first Scan, the button becomes "Next slice (k/N)" and each click asks the server for a narrower slice of levels, classes, races and zones, merging everyone found into one list (thanks Justice).
- The scanner never triggers "You are doing that too fast": it waits at least 6 seconds between searches, counts the wait down on the button, and waits longer if the server still complains (thanks Justice).
- Closing the recruit scanner pauses its sweep: open it again and "Next slice" carries on, while New scan or a changed level or class starts over; every level band is searched once before the scanner goes deeper, and it tells you how many slices it did not get to (thanks Justice).
- The scanner shows how many players it found and how many slices were too crowded to list in full, and stops after 60 searches, 10 minutes or 200 candidates (thanks Justice).
- The recruit scanner and the automatic /who check of a whispering recruit no longer run at the same time: the check waits for the scanner's search to finish, so neither misreads the other's results (thanks Justice).


## [2.8.1] - 2026-11-29

### Fixed
- WoW: Forever: chat no longer fills with "That operation is not permitted in this channel." and "The number of messages that can be sent to this channel is limited" from GuildOS's hidden alliance and family channels: the alliance map and the family's background messages stay off those channels unless /gos debug probe channel measured them working (thanks Veni).
- When the server refuses or throttles one of GuildOS's hidden channels, its background messages pause for a minute, then longer each time it happens again (up to 15 minutes), and those server notices are hidden from chat; your own typed lines are never affected (thanks Veni).
- WoW: Forever: /gos family status, /gos ally status and the alliance screen say that background messages on the hidden channels are off, and that /gos debug probe channel turns them on when its timer message comes back on your current game build (thanks Veni).


## [2.8.0] - 2026-11-29

### Added
- Officers are now the ranks the game lets read officer chat, until an officer chooses the ranks by hand in Settings › Guild rules, which shows what the game says and can go back to it.
- The Web tab tells non-officers why their rank isn't an officer's and who can change it (thanks Brakk).
- The addon is now spelled GuildOS everywhere in the game: chat, windows, Settings, tooltips, onboarding and help.
- The recruitment "Post to channel" popup shows a short channel list ("Trade, General, LFG +3 more") on at most two lines, with every channel on hover, so it never covers the ad (thanks Ley).


## [2.7.0] - 2026-11-29

### Added
- WoW: Forever: an older copy of your guild's data left under an empty realm name is labelled "Older copy of this guild" and can be merged safely: only what the data in use lacks is added (members, history, trials, raid nights), nothing in use is changed or removed, and only a merged copy can be deleted; Erase now names exactly what it erases (thanks 71CK70CK).
- Only one officer sends the welcome to a new member; members never do, and the other officers' popup goes away (thanks Daniel).
- Each officer can keep their own welcome messages; the guild's list stays the default and only the Guild Master or the recruitment ranks edit it (thanks Ley).
- What's new opens on its own only for a new major or minor version, and "Show What's new after updates" in Settings › Interface turns it off (thanks Xinta).
- Join dates take the earliest evidence, and the founding Guild Master's is the founding day (thanks chioku_k).
- "Edit public note" in the roster menu, for ranks that may edit notes (thanks chioku_k).
- Raiders: choose which ranks count as raiders; cores show guests and reserves beside the count (thanks Yazrakh).
- Raids from guildos.me show on everyone's calendar, read-only, and the Web tab says why non-officers don't add them to the guild calendar (thanks Brakk).
- WoW: Forever: Guild OS's own /who lookups no longer open the Who or LFG window (thanks Justice).
- The bulk remove "Next" button shows reliably (thanks Wasabi).
- The Post to channel popup wraps a long channel list instead of covering the ad (thanks Ley).
- The compact bar can be moved on its own, apart from the window (thanks Max).
- Dates can be shown as dd/mm/yyyy (thanks S4ro), and the UI scale goes up to 150% with the window kept on screen (thanks Einstorm).


## [2.6.0] - 2026-11-28

### Added
- Guild families: a guild that overflows the game's member cap into branch guilds (set up on guildos.me) works as one community. Guild chat is shared between the family's guilds, and when the main guild is full, newcomers are routed to the branch that takes them, invited by a branch officer with a click.
- The Members tile shows your guild's family, and a member's card lists their characters in the other family guilds.
- A new privacy switch, "Tell the family which characters are mine", is off by default.
- /gos family shows the family channel's status; /gos family gchat on|off shows or hides the family's shared chat.


## [2.5.0] - 2026-11-28

### Added
- With characters in more than one guild on the same account, the companion now publishes each guild's own data instead of only the last character's (Companion 2.9.0).
- Allied guildmates' names in your guild chat are in their class colours again (default chat and Chattynator).
- The tabs of a core (Roster, Requests, Rule, Config) no longer show over each other.
- The cores list no longer draws a core's details over its name.


## [2.4.0] - 2026-11-28

### Added
- Guild OS now comes in two looks: the Hall (wood and parchment, as before) and the Gizmo, the goblins' vault, flat, in graphite and polished copper with an emerald button. Choose in Settings > Interface > Look, or on the "Which look?" card; it applies after you reload the interface.
- Dark mode works in both looks: ebony and dark parchment in the Hall, dark graphite in the Gizmo.
- /gos style lists the looks; /gos style gizmo (or engenhoca, or salao) switches and offers the reload.


## [2.3.0] - 2026-11-28

### Added
- The alliance follows the switches its leader sets on guildos.me: the shared /g, the alliance room, the directory, crafters and open raids flow only where they are turned on.
- The Alliance screens say what your guild sends to and receives from the alliance.
- Allied guildmates in your zone show on the world map when the alliance shares the map, in their guild's colour with its initials.
- Sharing your position with allied guilds is its own switch, off by default (Settings › Privacy › "Share my position with allied guilds"); sharing with your own guild is unchanged.
- The Hall shows the guild's open groups under By the fire: how many are open and who is looking, the ones that fit you first, and a Find a group button.
- The compact bar has a Groups button, and the minimap menu lists Groups near its top.
- You get a small notice when a guildmate opens a group that needs your role or is for a quest in your log, once per group and never in combat or an instance; turn it off in Settings.
- Allied guilds' lines in your guild chat are in the guild chat's colour again, not white.
- The "Since your last login" window shows its text again at login, and long lists of names wrap instead of being cut.


## [2.2.2] - 2026-11-28

### Fixed
- Fixed a stutter every time you entered or left combat after opening the Web tab with publishing on: the website export was rebuilt at every combat edge (up to two seconds in a big guild); it now only is when the tab opens or the switch changes.


## [2.2.1] - 2026-11-28

### Fixed
- Fixed lag spikes for guilds whose officers publish to guildos.me: the alliance directory the Companion brings is read a few milliseconds at a time after login and never in combat, and the roster is no longer re-read on every addon message (opening the Hall went from about 470 ms to 20 ms).


## [2.2.0] - 2026-11-27

### Added
- The first cards of the welcome and What's new now ask light or dark, with the dark mode switch right there.
- Guildmates no longer show on the minimap unless you turn it on (Settings › Interface); they stay on the world map.


## [2.1.0] - 2026-11-27

### Added
- Dark mode in Settings › Interface: ebony wood and darker parchment cards with light ink, the same gold (applies after a reload).
- The button that opens the game's own guild window is back, in the title bar.
- You can now turn off seeing guildmates on your map (Settings › Privacy), as you could already stop sharing your own position.


## [2.0.0] - 2026-11-27

### Added
- Guild OS 2.0, the Hall: Guild OS redrawn from top to bottom in a look of its own, closer to WoW: Forever, with the Hall, rooms and a parchment-and-wood style on every screen, a game-wide search and a compact bar.
- A welcome to 2.0: What's new, a guided tour for members, raid leaders, officers and the Guild Master on the real screens, and a Help hub under "?" and in Settings; `/gos tour` and `/gos whatsnew` bring them back at any time.
- What's new opens by itself at the first login with every new version, with that version's notes.
- The Officers' Room, redesigned: recruitment that posts to every channel in one click, roster maintenance (Data audit, time in rank, alt-aware inactivity, note search, Former members), moderation with a plain-language rule helper, bans, an audit log backfilled from the game's guild event log, and detection of renamed members.
- Members, redesigned: full-width figures, filters on the side, class crests, Guild OS and founder marks with a legend; the member window with clear equipment, history and alts.
- Raids: Raid Tools for raid leaders (invite the site's list, announce in /raid, fight assignments, a minimal combat HUD you can hide), and Groups with activity cards and the people who fit.
- The guild's group finder has a "My quests" category: look for or form a group for quests in your quest log, and see who else is on the same quest.
- The guild map shows guildmates live, works alongside OpenMap, and shows the guild's campfires on WoW: Forever.
- The guild bank, redrawn: the bar, the Cleanup drawer, the ledger and the vendor window that sells only what came out of the bank, laid out so every language fits (thanks to the German players who reported the overlaps).
- Settings: two-column cards, a Credits page with the Chehul family, and the game's font back as an option.
- Lighter: no frame leaks, far less garbage per minute, compact saved data, and `/gos debug mem` to see it.
- The Hall's Notice board shows the three newest bulletin notices again, as 1.39.0 promised (thanks Ley, Max Hammerschlag (Tarok)).
- Closed the loot table by mistake? `/gos lm` reopens it while an item is still to give, and the chat line that says the loot window closed carries a link that reopens it (thanks Baz).
- "Use the game's font" is back in Settings › Interface: every Guild OS text in the game's own font after a reload (thanks Gedeon).
- DKP: "Back to whoever loses (%)" sits right under "Cost to enter a roll", says it only works with an entry cost, and is greyed out while that cost is 0 (thanks Devuthios).
- The Hall's "By the fire" card says how many guildmates are online now, and its title explains the card on hover (thanks Ley).
- The search finds settings and screens by what they do: "flood" or "spam" finds the anti-flood card of Alert rules, "welcome", "invite", "whisper", "font", "backup" and more find their place (thanks Talex).
- Add alt lists up to six guild characters that start with what you type, in their class colours: Up and Down to choose, Tab, Enter or a click to take one (thanks Blendomino).
- An alt whose main (or another alt) runs Guild OS counts as having it on the account: it leaves Officers' Room › Without GuildOS and its reminder (a setting there turns this off), the member window says "GuildOS on <character>", and the companion export marks it for the site (thanks Max Hammerschlag (Tarok)).
- Officers' Room › Former members, and filters for the audit log, to see who left and why (thanks Savagegirli).
- A popup when a member leaves or is removed, with the note, the ban and their alts in one place, and a "welcome back" note when a former member returns (thanks DamnDude).
- Several welcome messages, one drawn at random for each newcomer (thanks Ley).
- A legend and filters for the Members screen (thanks Ley).
- WoW: Forever: every dungeon is known by its instance and its bosses, the five new ones added since launch and the classic ones, so their clears reach the guild's journal; `/gos debug probe` shows a report of the dungeons and bosses the game sent, to paste in Discord, so the ones still unconfirmed get confirmed (thanks Einstorm).
- WoW: Forever: Onyxia's attunement, from the Horde and Alliance quest chains or the Drakefire Amulet in bags or bank, in Readiness, the Members screen, the member window, Raid Tools and the companion export (thanks Ricki).
- Guild bank tax: the Guild Master can set a share of each item withdrawn that the member owes the guild until they deposit gold; the ledger shows each withdrawal's tax and who owes what, and the member is told gently what they owe. Off by default (thanks Ley).
- Points for bank donations: an officer can have deposits to the guild bank earn points under one of the guild's named reasons and its weekly cap, granted once by a single officer's client, each grant naming its ledger line (thanks Snuchyboochy).
- WoW: Forever: the guild's events in the game's calendar, and who answered each, go to guildos.me with the companion export (thanks Excsuze, Volo, Paisley).
- The alt link prompt no longer asks again and again about the same characters (thanks Volo, Nachoman).
- Guild OS no longer makes the server answer "You are doing that too fast", and stops its own chat spam (thanks S4ro).
- WoW: Forever: the game lets no addon invite to the guild, so Guild OS hands the officer the /ginvite line to copy and send, the only way the game allows (thanks firehead94).
- The first login with this version keeps the previous version's saved data for 7 days before converting it to the compact format, and says so once; `/gos backup` shows it, copies it for an older version, or deletes it now.
- Settings › Data and support never offers to delete this guild's data, including a copy of it saved under another realm name on WoW: Forever, and the login digest never counts those as old databases.
- Older changelog entries are now in English.


## [1.43.5] - 2026-11-25

### Other
- The Winter Veil tab was redesigned (animated chimney, gift boxes, one-click opening, collection shelf), and the addon now gets the event from the companion alone, without the old pair relay.


## [1.43.4] - 2026-11-25

### Other
- Winter Veil quests done in the game now count toward the guild's Chimney, and the Winter Veil tab shows whether yours was registered.


## [1.43.3] - 2026-11-25

### Other
- Shortened the Winter Veil teaser tooltip to a single line.


## [1.43.2] - 2026-11-25

### Other
- Added falling snow to the Guild OS window for Winter Veil (a teaser corner before December 1st, then the whole window), with a setting to turn it off.


## [1.43.1] - 2026-11-25

### Other
- Fixed the Winter Veil tab sending players to the wrong page of guildos.me and a Lua error when a globe was wrapped with an empty note.


## [1.43.0] - 2026-11-25

### Added
- Winter Veil Secret Santa: wrap a collectible snow globe (a scene and a short note) for whoever you drew, open the one you received, and browse your Collection in a new tab shown while guildos.me runs the guild's event.


## [1.42.0] - 2026-11-24

### Added
- WoW: Forever: 10-player raids (Barrow Deeps) now count toward progression attendance, like the 20s and the 40.

### Fixed
- Members who log in after an officer now see the guild's cores from Discord/guildos.me.
- No more channel password box at login when someone locks the shared ChehulNet channel: the addon closes it and moves to a new channel (outside gamepad mode, where you cancel it once).


## [1.41.0] - 2026-11-24

### Added
- The SR+ loot rule can count its bonus per item: each raid you reserve an item without winning it adds to that item, and winning it or a raid without reserving it empties it (#433)

### Fixed
- SR+ per item ignores the sheet of an earlier raid on the same night (#433)
- SR+ per item survives a sync and reads only that night's sheet (#433)


## [1.40.0] - 2026-11-23

### Added
- The alliance code is now short (GOS=TAG:key) and lists no guilds: the allied guilds find each other by themselves.
- The alliance code now lives in the guild master's public note where the game allows it, and every member hands it on at login, so nobody has to be online or paste anything.

### Fixed
- Every line of allied chat now crosses: a stale roster no longer drops lines, your own guildmates' lines in the alliance room now show, and a long line is no longer cut off.
- The alliance code is now also written in the guild info, so every member gets it at login with no officer, or anybody, online.


## [1.39.0] - 2026-11-23

### Added
- Social, PvP, meetup and other events planned on guildos.me now show on the GuildOS calendar as events of their type, with the place and how many are going, nobody to invite, and leave it when cancelled on the site.
- Officers can write each member's join date into their public or officer note, one member or the whole guild, never losing what the note said without asking (#429)
- Officers can read join dates already written in notes into the member history, after reviewing them (#429)
- A safe list (marked by hand or with [safe] in a note) keeps members out of bulk removals and demotions (#429)
- Officers are told once when a member comes back after a long time offline (#429)
- Officers can give members a nickname, shown on the roster tooltip and in chat (#429)
- Members can share their birthday (day and month only) with /gos birthday or in Settings > Profile; it shows on all their alts and can be removed at any time (#428)
- The calendar shows members' birthdays and guild join anniversaries, with a filter for each, and the login digest mentions them on the day (#428)
- Officers can announce birthdays in guild chat (off by default, once a day per member) and, on WoW: Forever, put the month's birthdays in the game's calendar (#428)
- New Birthday column in the roster (#428)
- Officers can keep a long sheet on each member (up to 1000 characters, several lines), synced between officers only; the newest edit wins (#427)
- The roster's hover card shows a member's alts and main in class colours with who is online, the Mythic+ rating, and for officers the join date and days in the guild, the sheet, the last two notes and the game's officer note; Shift-click keeps it open, Esc closes it (#427)
- New Joined column in the roster for officers (#427)
- Removing a member with alts asks whether to remove their alts too (one per click in Bulk actions) or ban the whole group, with a term and a note for officers (#426)
- When a main leaves the guild while their alts stay, officers are asked once whether to set one of the alts as the new main, unlink them or keep the group (#426)
- The Ban list shows the banned players still in the guild, with a button that queues them all for removal in Bulk actions (#426)
- Leadership > Without GuildOS also lists who has not linked Discord on guildos.me (as the site tells officers), with a filter and its own reminder text (#422)
- Officers see when a former member was in the guild, for how long and how they left, when inviting, at the join and in a whisper (#425)
- Login tells officers who joined, left or changed rank since their last login (#425)
- The audit log gains rejoins, level ups, note changes and returns from inactivity, with a search box, and exports as "log" and "former" (#425)
- Officers get Leadership > Without GuildOS: who has no GuildOS yet, and a polite reminder whispered to one member per click, at most once every few days each (#422)
- Leadership > Bulk actions promotes, demotes or removes the members your rules pick (offline days, rank, level, raid attendance, without GuildOS), one member per click of Next or of a /click GuildOSBulkNext macro, skipping who left or changed rank, and logging each change (#420)
- Guild bulletin notices now show on the Now tab, and each active notice is shown once at login (in the login digest, or a chat line).
- Officers choose how long a bulletin notice lasts when posting it: some days, or until they remove it.
- Officers can write several welcome messages; each newcomer gets one drawn at random, never the same one twice in a row.

### Fixed
- Officers' dated notes and tags now travel only over the officer addon channel, so members' clients never receive them; without that channel (or rank permission) they stay on your client.
- The Roster Log keeps joins and kicks even after many level-ups or note changes, and the login backfill again re-sends the latest real events.
- Banning someone again without a note no longer erases the note you wrote on their ban (#426)
- An alt unlinked by an officer on an older version no longer comes back on that officer's guildmates, and new versions stop sending the old link table when nobody needs it (#424)
- Officers re-send alt links and the safe list at most every 10 minutes when answering a sync, instead of on every request (#424)
- A member unlinking their own alt now stays unlinked on their screen until an officer applies it (#424)
- An officer whose rank cannot speak in officer chat is told once that their officer sheets stay on their client, instead of the sync failing silently (#427)
- Long sync whispers on WoW: Forever no longer get lost when they take more than 30 seconds to arrive or the whisper queue is full.
- Birthday announcements in guild chat are no longer repeated or silenced by non-officers, and a birthday and a join anniversary on the same day are both announced.
- The "Birthdays to the game's calendar" button skips birthdays whose time has passed and never gets stuck on one the game refused.
- Officers' nicknames and safe list now travel only to other officers, never to members' clients (#429)
- Chat nicknames no longer show on a player from another realm who shares a guildmate's name (#429)
- Gossip peers that were heard at the same moment are now taken in a stable order.
- WoW: Forever: GuildOS no longer whispers fast enough to trigger "You are doing that too fast"; its whispers wait in one paced queue and slow down when the game complains.
- Linked alts no longer get unlinked when an officer with an old or empty list syncs; each link now syncs on its own, and an unlink stays unlinked (#424)
- Officers can promote or demote a member's alts to the main's rank from the member's sheet or /gos altgroup, one click per alt (#424)
- /gos altlimit N lists the alt groups with more than N alts (#424)
- Join requests: hover a request to read the whole note, or click it to unfold the note in the list.
- Activity lists the bulletin notices again, the migration marks the board as seen, and a notice without an id is no longer repeated (#418)
- The guild bank ledger cleanup of "?" lines runs once, so a deposit whose member name never loaded is never removed later.
- The names in a recipe's block are never laid out with a zero or negative width (#415)
- Alt-clicking a bag item no longer opens the Crafts tab while the auction house, mail, trade, a vendor or the guild bank is open, so Auctionator's Alt-click to sell works again.
- New setting (Interface): turn off Alt-click opening an item's recipe in Crafts.
- The order box of an opened recipe no longer has the crafters' "Ask them" buttons drawn over it in a narrow window: it moves under the materials and crafters.
- The master looter's Loot table and the raiders' roll popup have a solid background again instead of showing the world through them.
- In the Loot table, "Your roll" and its MS/OS buttons moved to the item's line, so they no longer overlap "Enter answer", and the window can no longer be resized narrower than its controls.
- The guild bank ledger no longer lists each gold deposit twice, once under the member's name and once under "?"; ledgers that already have these pairs are cleaned when you log in.
- The guild calendar tells you when a day is too far ahead for raids planned on the website to have reached the game yet (they arrive four weeks before), instead of showing it as empty.


## [1.38.0] - 2026-11-23

### Added
- Chat alerts now catch up on what was said in guild chat while the officer was offline (WoW: Forever and retail).

### Fixed
- Chat alerts: the panel keeps its 50-alert limit again.
- Chat alerts: the catch-up after login no longer loses lines on a reload or a long lockdown, and never mixes old lines with live ones.


## [1.37.0] - 2026-11-23

### Added
- Raid owners get a prompt shortly before their raid with a Start raid button that invites in party-sized steps, converts to a raid, invites the rest and arranges the groups from the site's plan, one click per step.
- The Start raid button is also on the Now and Web tabs and behind /gos raid start; it skips offline guildmates, waits a minute before asking anyone again, swaps people into full groups and works for raid assistants.
- The website's raids are used only for the guild you are logged into; a character of another guild is told whose raids they are, and a pasted raid of another guild loads with a note.


## [1.36.0] - 2026-11-23

### Added
- Alliance shared bans: officers can share a ban with their alliance, and see the alliance's bans as an alert when a banned player joins, whispers, is moused over or is about to be invited — never as an automatic ban.
- The guild's rules in the game: officers write them, every member reads them with /gos rules or on Guild > Rules, the welcome can point to them and a warning can name one.
- Chat alerts: stricter filters on newcomers in their first days (any link alerts, half the flood limits), with a "newcomer (day X of N)" badge for the officers.
- Anti-flood for officers: too many lines, repeats, capitals or links in guild chat become one flagged alert per person.
- Chat alerts for officers: the guild's list of words flags a line of guild chat once, with its context and a Warn button.
- Warn a member with one click: the whisper leaves on the click, the warning is filed, and the guild's next step is only suggested.
- Disciplinary record: every warning a member received, on their sheet, synced between officers only.

### Fixed
- Alliance bans: a share is no longer lost when an officer on an older version lifts the ban.
- Guild rules and newcomers: small fixes to warning templates and the newcomer period.
- Chat alerts: a slow pattern is refused instead of freezing the game, and Cyrillic, Chinese and Korean lines are read correctly.


## [1.35.0] - 2026-11-22

### Added
- Talents and each item's random suffix are sent to the companion (#399)

### Fixed
- Luacheck knows Constants, and someone else's inspect no longer writes anything to the queued member (#399)


## [1.34.3] - 2026-11-22

### Fixed
- The Guild Finder names the RP-PvP ruleset (danielcosta42/guildos-web#568)


## [1.34.2] - 2026-11-22

### Fixed
- Crafts on WoW: Forever no longer lists Season of Discovery's leftover recipes nobody in the guild knows (a second "Enchant Bracer - Agility" with the wrong skill and materials), nor counts them as gaps (#396)
- Crafts: an item two recipes make (a bar smelted or transmuted) shows the materials of the recipe clicked, or of the crafter's own; WoW: Forever's recipe catalog follows build 1.60.1.71037 (skill levels and reagent counts) (#396)


## [1.34.1] - 2026-11-22

### Fixed
- WoW: Forever: the realm the client stopped reporting in the November 21 patch no longer opens an empty Guild OS: each character goes back to the realm it had, and the settings, members and data from before reappear (#394)


## [1.34.0] - 2026-11-19

### Added
- Item tooltips list at most three crafters (online first) and count the rest; Alt-click an item to order it (#389)
- One Crafts tab for the guild's professions and craft orders: the recipes beside the order queue, a recipe opened in place with its materials, crafters and the order; deliver by trade or mail in one click (#389)
- Wishlist: a delivered item shows the game's ready mark instead of an empty box (#391)
- When the site holds your wishlist or the guild's priorities, edit them on the site; the game shows them read-only.
- During a raid from the site, loot uses the site's reserves, priorities and wishlists; your own lists stay as they were.
- The roster from the site can carry the raid's soft reserves, priorities and wishlists.


## [1.34.0] - 2026-11-19

### Added
- When the site holds your wishlist or the guild's priorities, edit them on the site; the game shows them read-only.
- During a raid from the site, loot uses the site's reserves, priorities and wishlists; your own lists stay as they were.
- The roster from the site can carry the raid's soft reserves, priorities and wishlists.


## [1.33.0] - 2026-11-18

### Added
- The guild bank cleanup now happens entirely in a drawer beside the game's bank, opened by the bar's Cleanup button: mark, take out and put the gold back without opening Guild OS (#384)


## [1.32.1] - 2026-11-18

### Fixed
- The guild bank ledger no longer repeats lines: each read is aligned by position, a cached log read again is ignored, and a ledger saved before starts over once, without the cleanup selling what the guild uses (#383)


## [1.32.0] - 2026-11-18

### Added
- Groups: your group is now a leader's panel with its seats, how full it is and the time left, and buttons for +30 min, post in chat now, ready check, change and take down (#378)
- Groups: the leader sees who is looking and fits the group, and invites them in the role they fit with one click (#378)
- Groups: a group can start now or in 15, 30 or 60 minutes, shown on its card and in the guild line (#378)
- Groups: Active opens on how many groups are forming, how many are looking and how many fit you, with filters by dungeon, raid, other and your level; groups for you come first (#378)
- Groups: five minutes before your group or your listing ends, a notice offers 30 minutes more (#378)
- Groups: with "Invite whoever asks" on, each request for a spot is an invite at once, and guildmates without the addon whisper the leader "inv" to get one; raid-sized groups turn the party into a raid by themselves (#378)
- Groups: a guildmate's new group for your level shows as a small notice that offers a spot in your role and goes away by itself (#378)
- Groups: a group posted in guild chat repeats its line every 10 minutes with how full it is, until it fills or comes down (#378)


## [1.31.0] - 2026-11-18

### Added
- Guild bank cleanup for officers: what to sell or keep and why, with its value; marked items come out at the bank, sell at a vendor and the gold goes back in (#380)
- Settings switch the guild bank's tooltip line and its bar under the game's bank (#380)
- A Bank tab shows the guild bank from anywhere, organizes tabs at the bank, keeps the full ledger, and tracks stock targets and item requests (#380)


## [1.30.0] - 2026-11-18

### Added
- The Now tab loses its boxes, with the big count and six equal cards; the footer keeps only links and the version, with Search and Sync in the title bar, Invite in Members and Core Sign-up in Raids; and the Members table gets 24px rows and a gold border on the selected one (#377)
- The addon says in chat when a guildmate uses a newer version of Guild OS, always the newest it has seen (#377)

### Fixed
- WoW: Forever: saving the message of the day opens the game's guild panel, the only one that can change it (#377)


## [1.29.0] - 2026-11-18

### Added
- o onboarding pergunta primeiro o estilo, GuildOS ou WoW: Forever, e o reload que a escolha pede só acontece ao concluir (#375)
- Conquistas vira a primeira subaba da Guilda e onde ela abre, e cada conquista mostra um tooltip com o que pede, quando e por quem saiu, ou quanto falta (#373)
- Diário e Conquistas ganham destaques, cartões e coleção, Grupos vira cartões de atividade e Recrutamento um painel com prévia do anúncio (#373)
- Guilda, Recrutamento, Raides, Loot, Grupos, Aliança, Liderança, Web e Profissões passam a usar os mesmos títulos, campos, tabelas e seleção, sem ouro de enfeite e com uma margem só (#371)
- a barra de rolagem some quando nada rola e o conteúdo não passa mais por baixo dela; título de seção, campo, cabeçalho de tabela e seleção ganham um componente único (#371)
- o Configurações se reorganiza em seis subabas, montadas uma vez, com uma faixa única para recarregar (#367)
- Trials vira subaba de Recrutamento, Diário e Conquistas viram subabas de Guilda, e o Conselho de Loot ganha botão na janela de Loot (#367)
- nas telas de raide, wishlist, configurações e membros o ouro sai do texto e fica só na seleção, e os números das tabelas vão para a Plex Mono (#363)
- o estilo GuildOS ganha a identidade Swiss 2.0, com IBM Plex Sans, contraste AA e o ouro só onde marca (#361)

### Fixed
- concluir o onboarding recarrega antes de fechar a janela, porque no WoW: Forever o clique que escondia o assistente primeiro não podia mais recarregar (#375)
- concluir o onboarding em combate não tenta mais recarregar, o que o jogo bloqueia; o reload do estilo é oferecido assim que o combate acaba (#375)
- a lista aberta dos menus de seleção ganha fundo e borda, e as opções não flutuam mais sobre o que está atrás (#371)
- as caixas de várias linhas (opções da enquete, MOTD e informações da guilda) mantêm a altura, e Loot > Listas mostra "My Wishlist" uma vez só (#371)
- Liderança > Ranks e Inatividade desenham só as linhas que cabem, e a lista de 943 membros aparece (#371)
- Liderança > Ranks volta a listar os membros, e as listas de Liderança não somem mais quando a aba é montada escondida (#371)
- a borda das caixas de seleção não perde mais os lados direito e de baixo em escalas menores (#369)
- as bordas e linhas de 1px não somem mais quando a interface está em escala menor, e voltam ao pixel certo quando a escala muda (#369)


## [1.28.0] - 2026-11-17

### Added
- The calendar can now repeat an event every year, for birthdays and anniversaries; the next date is always on the calendar.


## [1.27.0] - 2026-11-16

### Added
- Raids > Cores lists each roster's groups under it, and a group's header names its roster and whether its points go to the roster's pool.
- Raid groups split from a larger roster on guildos.me (e.g. Karazhan groups of a 25) now get their own raid nights in game, and a group set to use the roster's pool earns and spends points there.


## [1.26.1] - 2026-11-16

### Fixed
- The Web tab no longer says a current companion is out of date, and says when site raids only reach the calendar from an officer's client; the event editor says events made in game do not post to Discord.
- Members now see the New Event button as soon as the officers' event ranks reach them, and a client from 1.12 or older can no longer turn the event ranks into officer ranks.
- The prompt to link your own characters as alts no longer comes back at every login for characters that are already linked, and Link now really links them, also when no officer is online.


## [1.26.0] - 2026-11-16

### Added
- The core sign-up window shows one card per core with its schedule, leader, loot rule and your request state, and Cancel request is always visible.
- Raid Cores: the list shows each core's size, fill and origin (Discord or this game only); a core opens on Roster, Requests, Rule and Config, with role meters, the role picked from a list, the night's guests, and fields that say when they are saved.
- The loot popup now shows what you wear in that slot, where you stand in the loot rule (reserve, wishlist place, +1, points and entry cost) and which rule is being played.
- The master looter now works from one loot table: the boss's items and their state, the candidates in the rule's order with why each is there, the decision spelled out, and the Award button names the winner.
- Loot is now one window for every member, with Rule, Accounts, Lists and History tabs; officers edit the loot rule and points there, and every loot setting lives in that one place.
- A dropdown list now picks among several values where a button used to cycle through them, and Save buttons say when what is in the box was saved.
- Raid Cores: in a guild linked to guildos.me, a player added to a Discord core in the game is a guest of the night: kept apart from the core's members and its composition, gone when the raid session ends unless marked to stay, and shared with the other officers.
- Raid Cores: in a guild linked to guildos.me, cores are created on Discord (/core criar) and no longer in the game; a core renamed on Discord is renamed in the game on the next import, nights and points included; after 30 days with no cores from the site, officers can choose to create cores in the game again.
- Raid Cores: officers can paste the cores code from guildos.me into the website roster box (/gos roster) to receive the guild's Discord cores without the web companion; the upload now tells guildos.me which cores the game has.

### Fixed
- Undoing an award after its core was renamed now gives the points back to that core instead of the guild's own pool.
- A core can no longer be created or renamed with a | or a control character in its name, a name longer than 48 bytes, or the names constructor, prototype or __proto__.
- The Loot window's rule editor and award row now wrap at narrow window widths instead of running past the edge.


## [1.25.0] - 2026-11-15

### Added
- Alliances are now set up the GreenWall way: an officer of each guild pastes the same alliance code once in Alliance > Setup, and Guild OS hands it to every member of the guild. No ambassadors, and nobody in particular has to be online.
- Allied guild chat now travels on a hidden, password-protected channel: each player's own line of /g is carried as they send it and shows in the other guilds' guild chat exactly like a line of guild chat, tagged with the guild it came from.
- Allied guilds now keep syncing rosters, calendars and crafters without depending on ambassadors.


## [1.24.0] - 2026-11-15

### Added
- Alliances: every guild's /g now shows in the other guilds' guild chat, in the guild chat colour, tagged with the guild it came from and with a clickable name. Turn it off on the Alliance chat panel (Allied /g) or with `/gos ally gchat off`.
- Alliances: guilds now keep syncing rosters, calendars and signups when the members carrying the sync are not ambassadors.


## [1.23.0] - 2026-11-15

### Added
- Loot rules: every loot system is now built from the same blocks (who may ask, how to ask, the order between candidates, who decides, what an award costs, per-item exceptions), for the guild or for each raid core (Raid Cores > Config), which can also just follow the guild's.
- The Master Loot window now lists rollers in exactly the order the winner is picked, and the winner line says what decided (officer priority, fewer items received, attendance) when it was not the roll.
- Loot rolls can now be answered by a button in the roll popup, with the roll drawn by the loot master's addon, so WoW: Forever raids no longer depend on /roll lines in chat. The loot master can type in the answer of a raider without the addon.
- Officers can edit the roll popup's answers in Settings > Loot: rename the buttons, add or remove answers, choose whether each asks for a roll or a bid, what share of the item's price it pays, and how long raiders have to answer.
- New loot systems: MS > OS +1 with a counter that resets each raid night, DKP bidding (open, or sealed at second price), Suicide Kings, Karma, SR+, zero-sum DKP, a weighted score, and a loot council that votes in a GuildOS window, by guild rank or by name, optionally anonymous.
- DKP gets a points cap, named reasons to earn with weekly caps, decay rounding and a cost to enter a roll with a partial refund for whoever loses. Awards for being on time, staying to the end and attending the raid are paid once an officer switches them on in Settings > Loot.
- EPGP is now a loot system of its own, with GP per item by slot and item level, EP/GP priority, minimum EP and decay on both sides.
- Loot rules can have per-item exceptions: send recipes, mounts, bind-on-equip items or unclaimed items straight to a bank character or the disenchanter, or give specific items, bosses or raids their own order.
- A raid's loot rule set on guildos.me applies in game for that raid night.
- Every award now records why the winner got the item (the candidates in order, what decided, the council's votes), and the record goes to the site with the loot history.
- A raider's first roll for an item now stands: rolling again no longer changes the number.
- The disenchant button no longer charges points to anyone.
- Fixed a freeze when the addon read data from the website containing a very small number.


## [1.22.0] - 2026-11-14

### Added
- New Groups tab: your guild's own group finder. Browse the game's dungeons, raids and other activities as tiles, list yourself as looking for one or several of them with the roles you play, or form a group with its open spots by role.
- Guildmates ask a group for a spot with one click; the leader invites or declines from the queue, the spot closes when the player joins, and the listing comes down by itself when the group is complete. `/gos avail` opens the tab.


## [1.21.5] - 2026-11-12

### Fixed
- Weekday and month names in dates (calendar, Dashboard, Now, alliance and guild chat) now follow your game's language instead of always showing in English.
- Officers can choose which event types (Raid, Dungeon, PvP, Farm, Social, Other) members below officer rank may create, next to "Who creates events"; officers can always create every type. Older versions of the addon don't know the setting and still accept every type.
- On WoW: Forever, a Dungeon event offers a list of the game's dungeons to pick from, or "Other" to type a name.


## [1.21.4] - 2026-11-12

### Fixed
- Dungeon clears and level milestones now reach the guild's Journal and guildos.me even when the moment they happened was missed (#327)


## [1.21.3] - 2026-11-12

### Fixed
- Guild OS no longer fills the chat with "No player named ... is currently playing" when an allied guild's member it was syncing with has just logged off (#326)


## [1.21.2] - 2026-11-12

### Fixed
- Fixed "action blocked" errors in Blizzard's gamepad mode on WoW: Forever: Guild OS confirmation dialogs no longer use the game's shared popup frames


## [1.21.1] - 2026-11-12

### Fixed
- Each client now answers the guild's data requests at most once every two minutes (a /gos sync within 15 seconds) instead of every officer re-sending everything on every request, the heaviest traffic Guild OS made in a big guild.
- A burst of guild roster updates now costs one pass every five seconds instead of four passes per update.
- New /gos perf (also Audit > Sync) shows where Guild OS spends its time since login, with the game's own addon CPU meter where the client has one; /gos perf reset zeroes it.


## [1.21.0] - 2026-11-12

### Added
- lib ChehulNet v1.4.0, o GuildOS repassa os acampamentos do Warmth (#316)


## [1.20.1] - 2026-11-10

### Fixed
- The recruiter inbox no longer keeps saying applicants are waiting: opening it marks replies as read, a Clear button empties it and replies older than 14 days go away.
- /gos sync now tells you, a few seconds later, how many guildmates sent their data and how many have Guild OS, and Audit > Sync counts the messages received, stored and dropped.
- The export to guildos.me now carries the guild's officer ranks, so the site treats the same ranks as officers.


## [1.20.0] - 2026-11-10

### Added
- lib ChehulNet v1.3.0, menos chance de bloqueio do diretório (#305)


## [1.19.0] - 2026-11-09

### Added
- The raid plan from guildos.me (boss notes, your tasks and the loot rules) now shows in game, and a raid leader can say a boss's note in raid chat with one click.


## [1.18.0] - 2026-11-09

### Added
- The companion export now carries points, wishlists, loot priorities, soft reserves and TMB lists to guildos.me.
- An emptied wishlist now reaches guildos.me as cleared.


## [1.17.0] - 2026-11-09

### Added
- "Fit to plan" (Web panel and /gos roster trim) removes from the raid whoever is not in the roster planned on guildos.me, after asking and naming them; the leader and the bench stay.


## [1.16.0] - 2026-11-09

### Added
- A core that comes from guildos.me can no longer be deleted or renamed in game; the core panel says where those are changed. A core created in game says it exists only on this client.


## [1.15.0] - 2026-11-09

### Added
- lib ChehulNet v1.2.0, repasse com deduplicação e alcance medido (#299)


## [1.14.1] - 2026-11-09

### Fixed
- In DKP, the winner announced is now the one with the most DKP, as the Master Loot window shows.
- The last loot award can be undone, from the Master Loot window or with /gos lm undo: the item leaves the loot history and the points it cost are given back.
- A new core's points start from the guild's settings, and switching the Loot Tracker off now stops recording loot.


## [1.14.0] - 2026-11-09

### Added
- On WoW: Forever, an Onyxia's Lair night is now linked to the raid planned on guildos.me, and no Forever night is ever mistaken for TBC's Hyjal Summit.


## [1.13.2] - 2026-11-09

### Fixed
- The founding letter and the journal are now on by default on WoW: Forever, so the guild's founding and its dungeons reach guildos.me and its founding achievements can be earned. Whoever switched them off keeps them off.


## [1.13.1] - 2026-11-09

### Fixed
- The network reaches other guilds again: the server began refusing the hidden channel the addons used to find each other, and they now find each other through the players they already hear. Nothing shows in chat.


## [1.13.0] - 2026-11-08

### Added
- Dungeon events in the calendar now offer a 5-player size.
- Officers can let more ranks create calendar events ("Who creates events", next to the officer ranks); a creator who is not an officer changes only their own events. Members need this version to see events created by non-officers.


## [1.12.0] - 2026-11-08

### Added
- Calendar events can repeat: every week, every 2 weeks, every day, every other day, every month on the same weekday (like the 3rd Friday) or on the same day (#267)
- Officers get an alert when someone calls the officers in guild chat; it can be turned off in Settings > Mentions (#266)
- New option for the alt tag in guild chat: the short [Main] on an alt and [M] on a main, as Guild Roster Manager did (#269)
- The guildmates-in-your-zone dots under the minimap can now be turned off in Settings (#271)
- The welcome message stopped silently when its text had a | character; saving now says why the game would refuse it, and a failed send is reported (#270)
- The recruiting screen no longer hides buttons or overlaps labels in languages with longer words, like French (#265)
- Changelogs are now in English (#272)


## [1.11.0] - 2026-11-08

### Added
- a lib ChehulNet vem de um repo só, com lock no CI; ChehulNet v12 estima a rede (#280)


## [1.10.3] - 2026-11-08

### Fixed
- o whisper do diretório não imprime mais 'No player named' no chat de todos (#278)


## [1.10.2] - 2026-11-08

### Fixed
- a malha passa da guilda no Forever: o diretório do canal ChehulNet leva o realm por whisper (#276)


## [1.10.1] - 2026-11-08

### Fixed
- a aba Engajamento não estoura mais a pilha numa guilda grande (#274)


## [1.10.0] - 2026-11-07

### Added
- o evento do jogo leva a raide no horário com que foi criada (#263)
- o estado da raide no calendário do jogo, no calendário do addon (#263)
- pôr, atualizar e tirar a raide do calendário do jogo (#263)
- a marca e o estado da raide no calendário do jogo (#263)
- o calendário do jogo no Compat (#263)

### Fixed
- o addon não oferece tirar a raide do calendário do jogo, que recusa (#263)
- da revisão final do calendário do jogo (#263)


## [1.9.5] - 2026-11-05

### Fixed
- em combate o atalho da guilda abre só a janela da Blizzard, nunca as duas (#261)


## [1.9.4] - 2026-11-05

### Fixed
- fora do Anniversary o addon não escreve mais a nota pública: o Forever bloqueia C_GuildInfo.SetNote (#259)


## [1.9.3] - 2026-11-05

### Fixed
- fora do Anniversary o addon não oferece mais convite para a guilda: o Forever recusa a chamada, a macro e a linha no chat (#256)
- no Forever o convite vai para a caixa do chat como /ginvite, e o Enter do jogador envia: a macro de botão seguro também é bloqueada (#256)
- convidar para a guilda pelo /ginvite de um botão seguro, que o Forever ainda deixa (#256)


## [1.9.2] - 2026-11-05

### Fixed
- a aba de Recrutamento de quem virou oficial depois de logar abre como a de membro e pede /reload (#255)


## [1.9.1] - 2026-11-04

### Fixed
- o addon aparece com o escudo na lista de addons (#253)


## [1.9.0] - 2026-11-04

### Added
- a exportação leva o main de cada alt (#251)


## [1.8.0] - 2026-11-03

### Added
- o trial da guilda, com a duração escolhida pelos oficiais e trial automático para quem entra (#249)


## [1.7.1] - 2026-11-03

### Fixed
- ChehulNet v10, sem whisper para cada peer novo fora do grupo e nível do HELLO validado (#247)


## [1.7.0] - 2026-11-02

### Added
- /gos probe channel com botão na Auditoria, a rota por canal desligada e os contadores do recrutamento (#245)
- o lado da guilda — aviso, lista de pedidos, convite pelo clique e joinRequests no export v13 (#245)
- o pedido de quem está sem guilda — formulário, envio repetido, resposta e fila para o companion (#245)
- o gossip por whisper que leva o anúncio além da zona e do layer de quem grita (#245)
- a tela de quem está sem guilda para achar uma, com filtros, cartão e horário no relógio dele (#245)

### Fixed
- a tentativa atrasada do canal antigo não apaga o nome da sonda em andamento, agora com teste (#245)
- o nome do canal da sonda só sai quando o canal foi visto saindo, com tentativas limitadas (#245)
- no Forever o officer é reconhecido pelo nome inteiro, nas duas grafias do roster (#245)
- no retail o gossip não repassa guilda de reino que não pode convidar (#245)
- um anúncio da lista com o nome da guilda não ganha a exceção da própria guilda (#245)
- NaN e inf vindos da rede não passam por nenhuma checagem nem chegam a uma tabela salva (#245)
- o officer é reconhecido com hífen no remetente, e a Auditoria mostra quem foi recusado (#245)
- cada cliente oferece só o que serve à sua facção e região (#245)
- a Auditoria atualiza depois do veredito da sonda de canal (#245)
- cartão sem slug não promete o que o companion não vai levar (#245)
- o Whisper do cartão usa o hífen, o mesmo da lista do officer (#245)
- quem convida sem ser officer não vê Recusar e sabe por que a linha fica aberta (#245)
- o pedido do jogo que vem no bloco continua sendo do jogo (#245)
- as treze classes do retail cabem no anúncio (#245)
- o anúncio do officer pausa em instância e em lockdown (#245)
- o teste de whisper tenta algumas vezes e um eco atrasado ainda vale (#245)
- o pedido do site avisa o officer quando o rank é conhecido, uma vez por linha nova (#245)
- o canal que um /reload deixou aberto sai no início, com atraso, e antes da sonda seguinte (#245)
- o corte do cache solta a versão mais velha e nunca o anúncio da própria guilda (#245)
- a lista do companion entra no gossip e chega a quem não tem companion (#245)
- a guilda guarda o próprio anúncio, com o officer por GUILD, e o membro vira alvo do pedido (#245)
- a tentativa pulada da sonda é um estado próprio, o filtro lê o canal numerado, o canal aberto sai no /reload e o gameId pede o nome inteiro (#245)
- pedido decidido renasce pelo id do jogo e a confirmação do convite pede o nome inteiro (#245)
- formulário e aviso do pedido — cartão sem slug, linha para toda recusa, fila do companion, janela do convite, textos do mockup e plurais nas nove línguas (#245)
- pedido sem slug, decisão só de officer, id do site, pedido decidido que renasce, convite só fechado pela linha do jogo, nome do reino no retail, contato do ct, caixa do nome, db errado e linha corrompida (#245)
- um par não toma o lugar do anúncio da própria guilda no cache (#245)
- os tickers do beacon rodam isolados, e um erro do cliente não derruba a rodada (#245)
- o anúncio novo cruza o cache cheio, e uma lista de nomes não toma as rodadas de quem ouvi (#245)
- a tela da guilda fiel ao mock, com listas de verdade, uma guilda por mundo e classes validadas (#245)

### Other
- wip: o anúncio completo com selo, ainda sem revisão (#245)


## [Unreleased]

### Added
- o recrutamento: o anúncio sela e cruza zonas por sussurro (gossip), a tela de quem está sem guilda acha uma e pede para entrar, e o officer vê os pedidos, convida pelo clique e decide (#245)
- o pedido sai do jogo pela fila do companion quando nenhum sussurro chega, e os pedidos da guilda vão no export v13 (#245)
- `/gos probe channel`, com botão na Auditoria: entra num canal temporário, tenta mandar por timer e por clique, ouve o próprio eco e sai (#245)
- a Auditoria mostra rodadas, anúncios por origem, pares, descartes, a grafia do teste de sussurro, os pedidos e o resultado do canal (#245)

### Fixed
- um pedido decidido com a pessoa offline não renasce aberto quando ela volta pelo jogo (#245)
- a confirmação do convite pede o nome inteiro: "Ana" não fecha o pedido de "Ana Lima" (#245)

## [1.6.0] - 2026-11-02

### Added
- o mural de LFG é visto por quem não está com ele aberto: aviso ligado e anúncio no chat da guilda (#243)

### Fixed
- da revisão: o aviso não depende do chat, a linha só sai do botão do mural e a pausa sobrevive ao /reload (#243)


## [1.5.0] - 2026-11-01

### Added
- o pacote do próprio personagem para o companion

### Fixed
- o painel Web não promete que nada sai do jogo


## [1.4.0] - 2026-11-01

### Added
- duas séries de insígnias, pela facção do personagem (guildos-web#309)
- a insígnia de Renome no jogo (guildos-web#309)

### Fixed
- a facção secreta não é lida (guildos-web#309)


## [1.3.1] - 2026-10-31

### Fixed
- o que protege quem instala no dia 4 — a noite sobrevive ao /reload, a rolagem lê o nome inteiro, o coreano é lido (#169, #118, #106, #48, #170, #171)


## [1.3.0] - 2026-10-31

### Added
- o painel de prontidão com núcleo, função, filtros e composição (#220)


## [1.2.2] - 2026-10-31

### Fixed
- uma corrida de cinco é uma masmorra na semana do Diário (#297)


## [1.2.1] - 2026-10-31

### Fixed
- da revisão do addon — o subtítulo sem 0–0 e o que o cabeçalho promete (#235)
- da revisão do addon — o último chefe depois do fim ainda completa a corrida (#235)
- o fim de cada masmorra é o chefe que o jogo conta (#235)


## [1.2.0] - 2026-10-31

### Added
- as conquistas e a preparação da guilda no jogo (#216, #217)
- o GOSGILD1 no jogo — a fundação do site e as linhas do guildos.me no resumo (#215)

### Fixed
- da revisão do addon — o que já foi dito não repete, a guilda ativada fica ativada, o resumo cresce e o cartão diz o que fazer (#215, #216, #217)
- o site manda quem foi adicionado à mão, nunca o motivo (#215)


## [1.1.0] - 2026-10-30

### Added
- Diário e Fundação desligados até o teste de 4/11, e nada novo derruba o upload (#232)
- fatias no Dashboard — quantos grupos e raides dá para formar com quem está no 60 (#230)
- o tabardo da guilda lido do jogo vai no export (#213)
- titular e reserva no núcleo, a composição só com titulares e as vagas abertas (#212)
- a aba Diário, os marcos de 10 em 10 no resumo e o aviso de primeira masmorra (#211)
- as masmorras novas do Forever no diário — DungeonLog e o catálogo (#210)
- o selo de fundador no roster e no membro, e a fundação no resumo do login (#209)
- a carta de fundação — o GM registra o dia em que a guilda nasceu e os fundadores saem dele (#208)
- a contagem até as raides no Dashboard e o nível no painel de prontidão (#207)
- o diário — cada personagem escreve o que aconteceu com ele, a guilda guarda e o export leva (payload v12) (#205)

### Fixed
- da revisão das chaves — ligar sem /reload não quebra o roster, e desligada a fundação não publica (#232)
- da revisão do núcleo — o link leva a reserva, o oficial marca titular e reserva no núcleo do jogo, e a lista e as vagas contam direito (#212)
- da revisão do Diário — as primeiras da guilda guardadas à parte e sem quem pediu para não ser nomeado, o resumo lido do diário com as masmorras, e a aba ausente fora do Forever (#211)
- da revisão do registro de masmorras — a run acaba ao sair depois do clear, no logout e em outra instância, e é de um personagem só (#210)
- da revisão do selo — quem sai perde o selo e não recupera sozinho, e o aniversário diz completou (#209)
- da revisão da fundação — só o GM decide e o mais novo vence, repete no sync, nada fora do banco da guilda (#208)
- da revisão da contagem — dias inteiros como o site, o card sem vazar texto e o só-nível na coluna do item level (#207)
- da revisão da prontidão — o carimbo do mínimo vai no export e zero também apaga (#206)
- no Forever a prontidão começa no nível 60, e o oficial define o item level mínimo da guilda (#206)
- da revisão do diário — a chave de quem escreveu no formato deste cliente, só os campos do tipo, e o opt-out na linha de cada personagem (#205)

### Other
- merge: a main (1.0.3) na pilha do roteiro


## [1.0.3] - 2026-10-30

### Fixed
- as opções de Loot Rules não ficam mais uma em cima da outra (#228)


## [1.0.2] - 2026-10-29

### Fixed
- a opção de mostrar offline não é o roster (#203)
- um inspect não é a ficha de um guildmate (#203)
- só o roster inteiro diz quem saiu (#203)
- quem sai da guilda some de tudo sozinho, sem botão de prune (#203)


## [1.0.1] - 2026-10-28

### Fixed
- a sessão fundida não volta do broadcast de outro oficial, e o "merged 1 duplicate raid session(s)" para de repetir a cada 5 minutos (#197)


## [1.0.0] - 2026-10-25

### Added
- GuildOS 1.0 — o início oficial, com o lançamento do WoW: Forever (#195)


## [0.85.0] - 2026-10-23

### Added
- o addon em italiano — o itIT com todas as strings que o código pede, nos termos do cliente italiano da Blizzard (#186)
- no retail as boas-vindas e o Sobre falam da wishlist, e o passo do oficial das configurações de loot (#185)
- Mítica+ e o Grande Cofre no retail — a pedra-chave, a pontuação e o cofre da semana de cada um, na ficha e numa coluna do roster (#187)
- os consumíveis do Midnight no retail — frasco, comida, runa e o óleo da arma, lidos fora de combate; o que o jogo esconde nunca é falta (#187)
- o conselho de loot por troca no retail — oferecer, responder, entregar e registrar quando a troca acontece (#185)
- a wishlist volta no retail, com os itens das raides de Midnight lidos do Diário de Encontros (#185)
- os pontos voltam no retail, e o sistema de loot do oficial chega a cada membro (#185)

### Fixed
- o grau da scorribanda em italiano é Grado, não Livello, que é o da chave (#186)
- da revisão — o relógio de quem oferece um pouco adiantado ainda vale para a hora do drop, e o teste da espera do roll a partir do envio (#185)
- da terceira revisão — a resposta de quem recebeu a entrega fica, a rolagem sai depois da resposta, a hora do drop dentro da janela e o link mais estrito (#185)
- no retail a wishlist só entra de um membro da guilda pela GUILD (#185)
- da revisão — um D só vale para uma entrega que o cliente viu, a rolagem é a do servidor, a linha leva a hora do drop e o link tem de ser um só (#185)
- da revisão — o ready check que termina em combate não apaga as leituras, e sem leitura não se anuncia All OK (#187)
- da revisão — o fim do ready check lê de novo, um 41º buff deixa a lista parcial, o cofre só depois do WEEKLY_REWARDS_UPDATE e os testes que faltavam (#187)
- da revisão — a troca demorada ainda registra, a rolagem livre só vale onde a guilda rola, o D leva quem entregou e a cobrança sai uma vez, links inteiros, e a wishlist do retail na ficha e na aba (#185)
- no retail um nome digitado na janela de pontos guarda o próprio reino (#185)
- a semana do lockout vira no reset da região, não na terça 00:00 UTC, nos três jogos (guildos-web#199)

### Changed
- o contexto do conselho fica só com a presença, que é o que a janela mostra (#185)


## [0.84.0] - 2026-10-22

### Added
- no retail a presença conta como o site — Normal e Heroico na mesma semana são dois lockouts (#182)
- no retail o loot pessoal tem histórico — ENCOUNTER_LOOT_RECEIVED na sessão de raide, a aba Loot, a equidade, os exports e o loot no envio (#183)
- a spec da aliança vai com o specID e aparece na língua de quem lê (#184)
- os canais de recrutamento de um cliente italiano no retail (#184)
- no retail o addon fala com o guildos.me — payload v10, roster v3 e os núcleos pelo reino da guilda (#182)
- a ficha do membro no retail — atributo primário, vigor, crítico, aceleração, maestria e versatilidade (#184)
- o item level no inspect e a troca de spec na hora, no retail (#184)
- o núcleo no retail — os buffs da raide pela lista do Raid Tools e o papel pela spec (#184)

### Fixed
- da revisão — /gos unban não tira um ban antigo já vencido no lugar do que vale, e o painel do /who marca pelo nome inteiro (#184)
- da segunda revisão — o /who sussurra quem listou, /gos unban diz quando não havia o que tirar e um banimento vencido não esconde o antigo (#184)
- da segunda revisão — a carência que acaba no LFR ou em outra raide não tira o último snapshot, e o loot conta onde os snapshots contam (#183)
- da revisão — o banimento tira a linha que mostra, os chamadores passam o nome inteiro, o export do roster sem sintonia e a ficha sem número quebrado (#184)
- da revisão — o loot pessoal só da guilda, nunca na carência nem em outra dificuldade, com o nome inteiro, e o LFR na carência fica fora da sessão (#183)
- da revisão — o leitor de JSON sai do SoftRes para todo cliente, o nome do site é o mesmo em todo oficial, e o grupo pula quem é segredo (#182)
- o ChehulNet não lê o reino como sobrenome no retail (#184)
- homônimos de reino conectado no retail — banimento, inspetor de grupo, rank, log do roster e raide da guilda (#184)
- os restos de conteúdo do TBC somem onde o módulo não existe (#184)
- da revisão — a troca de dificuldade leva junto o núcleo que o oficial escolheu (#177)
- da revisão — Heroico depois do Normal é sessão nova, /gos trial com texto depois do nome, e os textos do retail que ainda falavam de loot (#177)
- o que a revisão do retail deixou para depois (#177)


## [0.83.0] - 2026-10-18

### Added
- a lista de membros com as colunas que cada um liga, desliga e reordena (#178)

### Fixed
- da revisão — a spec desenha o que foi lido mesmo se o sync a tirar antes do próximo refresh, e o painel aberto acompanha o que é oferecido (#178)
- da revisão — a tabela segue o que o leitor pode ver sem redimensionar, spec pela árvore e célula vazia por último em toda coluna (#178)


## [0.82.0] - 2026-10-18

### Added
- o GuildOS sai também para o retail (#168)


## [0.81.0] - 2026-10-18

### Added
- catálogo de profissões do Midnight para o retail (#167)


## [0.80.0] - 2026-10-18

### Added
- no retail o core vai até 30 jogadores, sem 40 (#166)
- no retail o item level efetivo, quatro gemas e os slots de encantamento do Midnight (#166)
- no retail a raide conta por dificuldade, sem LFR (#166)
- no retail a spec vem do C_SpecializationInfo (#166)
- no retail as 13 classes em toda lista, e os buffs e cooldowns do Midnight (#166)

### Fixed
- da revisão — no retail as 13 classes cabem no trilho do roster, em três colunas (#166)


## [0.79.0] - 2026-10-18

### Added
- no retail o loot e o caminho para o site ficam de fora (#165)
- no retail a chave do membro é Nome-Reino com o reino de cada um (#165)
- o GuildOS reconhece o retail como terceiro cliente (#165)

### Fixed
- da revisão — no retail o oficial, o banco da guilda, o core, os votos e as presenças distinguem homônimos de reinos conectados (#165)


## [0.78.0] - 2026-10-18

### Added
- o menu do roster separa a nota de oficial da nota pública, que todo mundo vê (#162)

### Fixed
- da revisão — a caixa da nota pública limita por bytes como o corte, salvar sem mudar não reescreve, e uma caixa ilegível não apaga a nota (#162)


## [0.77.6] - 2026-10-15

### Fixed
- mensagens do sistema com argumentos numerados — o log do roster não quebra no cliente alemão, e rolagens e entradas na guilda são lidas em qualquer idioma (#161)


## [0.77.5] - 2026-10-14

### Fixed
- o recrutamento mostra o texto de todas as caixas ao abrir a aba (#159)


## [0.77.4] - 2026-10-13

### Fixed
- oficial que trocou de guilda na sessão não envia o recrutamento da antiga, e um instante sem nome de guilda não para os popups (#150)
- recrutamento só grava e pede no banco da guilda em que o personagem está, relay antigo não apaga o limite de rank, e o seletor só passa por ranks de membro sem desligar a campanha (#150)
- recrutamento só pede para divulgar dentro de uma guilda, membro ajuda só depois de aceitar, e o oficial escolhe até que rank divulga (#150)


## [0.77.3] - 2026-10-12

### Fixed
- um pouco mais de espaço acima do título e abaixo do rodapé no Forever (#148)
- o rodapé sobe só a espessura visível do metal e o título desce o mesmo tanto, sem a faixa vazia embaixo nem o nome colado no topo (#148)
- as linhas da régua e do rodapé param nas laterais de metal, o número do Membros só desce no Forever, e a prévia de estilo deixa de listar os papéis sem arte (#148)
- visual do Forever: título sem faixa, cards e botões com a linha de bronze, rodapé acima da borda, número do Membros desgrudado do topo e texto do pulso dentro do card (#148)


## [0.77.2] - 2026-10-12

### Fixed
- as mesmas respostas ditas de novo não reenviam a raide do site, só a hora anda (#146)
- a lista do site só anda para frente, quem aguarda aprovação tem linha própria, e Dashboard e Agora não pedem resposta no jogo para raide do site (#146)
- raide do site sem inscrição chega ao calendário, o Inbox espera o rank, e o calendário mostra as inscrições do site (#146)


## [0.77.1] - 2026-10-12

### Fixed
- o import dos cores aceita o nome da guilda que só difere em maiúsculas (#144)


## [0.77.0] - 2026-10-11

### Added
- todo comando /gos tem acesso pela interface, e um harness falha se algum novo não tiver (#142)

### Fixed
- pergunta própria para sondar o chat, guarda recusa mais formas de despachar, título das profissões alinhado (#142)
- sondar o chat e limpar as palavras pedem confirmação, o guarda dos comandos lê chamadas, e os textos encurtam em janela estreita (#142)


## [0.76.0] - 2026-10-11

### Added
- botão Análises na barra do Roster, para o painel não depender do /gos analytics (#137)
- filtro "Só nível máximo" no Guild Analytics, ao lado de Só online (#137)


## [0.75.0] - 2026-10-11

### Added
- o import usa a hora do site no pacote dos cores quando ela vem, um relógio só para todos os oficiais (#138, guildos-web #126)
- o sync dos cores do Discord fica mais claro: assume a entrada que já existe, manda a lista inteira, diz por que ignorou, mostra quem espera e liga core de outro nome (#138)

### Fixed
- com a primeira hora do site, a marca do relógio do PC cai e um inbox sem a hora do site é de antes (#138)
- uma lista velha não liga de novo um core que o Discord fechou (#138)
- só uma ligação move o tag de um core, com a hora dela, e a lista de outro oficial cai no core que tem o tag (#138)
- a lista de outro oficial vai pelo tag e por uma ação que versões antigas ignoram, a guilda guarda quão nova é a lista, e ligar à mão move as pessoas sem precisar do inbox (#138)
- o sync dos cores entre oficiais usa list, ignora lista mais velha, um tag é de um core só, e apagar o core ativo limpa a raide (#138)


## [0.74.0] - 2026-10-11

### Added
- o roll é julgado pela presença do core da raid, não do core onde o raider tem mais raids (#134)

### Fixed
- as noites sem core contam como um core próprio na ficha, na equidade e no export (#134)
- ficha do membro, equidade de loot e export leem a presença do mesmo core que o roster (#134)
- a presença de antes é a do core com mais noites que contam, não a de um 10 que lê 0% (#134)
- um core sem noite que conta (um 10 no Forever, a primeira raide) não zera a presença de todos no roll (#134)


## [0.73.0] - 2026-10-11

### Added
- o painel não oferece o que o Discord desfaria: renomear, formato e tirar quem veio de lá (#135)
- o addon importa os cores do Discord pelo inbox do companion (#135)

### Fixed
- o core já ligado ao Discord continua sendo o dele, um segundo com o mesmo tag é devolvido, e a devolução não recria core apagado (#135)
- a mudança do Discord vai aos outros oficiais só como diferença, quando o rank já é conhecido (#135)


## [0.72.0] - 2026-10-11

### Added
- um raider pode estar em vários cores, e a raid vai para o core do formato dela (#132)


## [0.71.2] - 2026-10-08

### Fixed
- ChehulNet v8 — no Forever o cliente se reconhece pelo nome completo e os avisos aceitam os personagens do operador (#130)


## [0.71.1] - 2026-10-08

### Fixed
- as boas-vindas não ficam mais com vários oficiais: o claim de quem vem antes no nome tira o popup dos outros (#128)


## [0.71.0] - 2026-10-07

### Added
- o chat da tela Now também ganha uma aba por canal da guilda (#126)
- na tela Now, o card grande vira o chat da guilda no lugar da atividade repetida (#126)
- a aba Chat ganha uma aba por canal da guilda, e o feed vira um construtor compartilhado (#126)
- o chat da guilda conhece todos os canais da guilda no servidor: Guild, Officer e os criados (#126)
- aba Chat lê o histórico do /g guardado pelo servidor no Forever (#126)

### Fixed
- no lockdown, clicar numa aba do chat não troca o canal; o feed se atualiza sozinho quando o lockdown passa (#126)
- chat da guilda não lê o servidor no lockdown, conta o foco entre os dois feeds e não puxa quem rolou para cima (#126)


## [0.70.0] - 2026-10-07

### Added
- os textos dos estilos de interface nos dez idiomas (#122)
- /gos style preview mostra as peças do estilo Forever lado a lado (#122)
- o seletor de estilo em Settings e o /gos style (#122)
- janela, botões, abas, checkboxes, fechar e barras de rolagem no estilo Forever, pela mesma API dos Helpers (#122)
- o estilo pinta cada papel, com a arte do Forever em nine-slice e three-slice e o flat de sempre como reserva (#122)
- o estilo Forever re-aponta a paleta no lugar e usa a fonte do jogo (#122)
- a camada de estilos de interface, com o estilo WoW: Forever disponível onde o cliente tem a arte (#122)

### Fixed
- no estilo Forever, botões de alternar tingem a arte em vez de pintar o fundo por cima, e o hover não muda mais o estado (#122)
- abas do estilo Forever com a arte de aba de cima do jogo, em três peças, sem esticar os cantos (#122)
- o estilo Forever pede a arte pelo nome do elemento, que o cliente resolve para a -c60 (#122)
- nome de variável que sombreava outra no ajuste das bordas (#122)
- no estilo Forever, checkbox sem escurecer, cartões como painel, bordas que repetem e o seletor só onde há escolha (#122)


## [0.69.0] - 2026-10-07

### Added
- chat da guilda dentro da janela, na aba Chat do Guild (#124)

### Fixed
- chat da guilda lê o lockdown pelo Compat, agrupa o redimensionamento e avisa sem supor o motivo (#124)
- chat da guilda segura o texto no lockdown, não grava sem guilda e se reajusta ao redimensionar (#124)


## [0.68.4] - 2026-10-07

### Changed
- /brutus e /br saem (use /gos), e o Loot Master só conversa com quem estiver nesta versão (#120)


## [0.68.3] - 2026-10-07

### Fixed
- tooltip de unidade com identidade secreta nao quebra mais no Forever (#116)


## [0.68.2] - 2026-10-06

### Fixed
- profissoes e presets de moderacao no idioma de quem le (#114)


## [0.68.1] - 2026-10-06

### Fixed
- o recrutamento posta nos canais com o nome do idioma do cliente (#112)


## [0.68.0] - 2026-10-06

### Added
- quem chama as armas tambem ve o popup (#110)


## [0.67.0] - 2026-10-06

### Added
- chamado as armas, um popup para a guilda inteira (#108)


## [0.66.0] - 2026-10-06

### Added
- os 10 idiomas do jogo no addon (#104)


## [0.65.2] - 2026-10-06

### Fixed
- em coreano e chines o addon usa a fonte do jogo, que tem esses alfabetos (#103)


## [0.65.1] - 2026-10-06

### Fixed
- o tamanho volta numa copia repassada, 0 nao e tamanho, a marca de pug viaja e o loot nomeia a raid do Forever (#90)
- no Forever, toda raid e rastreada e a de 20 ou 40 conta como progressao (#90)


## [0.65.0] - 2026-10-06

### Added
- a inscricao no core escolhe o papel entre os que a classe pode ter (#94)


## [0.64.0] - 2026-10-05

### Added
- a raid vai para o core cujo roster está no grupo, sem depender de um core ativo (#99)


## [0.63.5] - 2026-10-05

### Fixed
- no Forever, as chaves que chegam dentro dos pacotes passam a ser deste cliente (#97)


## [0.63.4] - 2026-10-05

### Fixed
- no Forever, os dados de um colega voltam a aparecer na linha dele do roster (#95)


## [0.63.3] - 2026-10-05

### Fixed
- no Forever, calendario de 10/20/40, sem buffs do TBC e papeis com dano primeiro (#92)


## [0.63.2] - 2026-10-05

### Fixed
- no Forever, o core oferece 10, 20 e 40 jogadores (#89)


## [0.63.1] - 2026-10-05

### Fixed
- no Forever, o sync volta: o Guild OS usa o proprio LibSerialize (#87)


## [0.63.0] - 2026-10-04

### Added
- quem e oficial passa a ser escolha da guilda, e RX, AL, RR e o SyncService exigem o GUILD (#81)


## [0.62.4] - 2026-10-04

### Fixed
- com o recrutamento desligado, o card do Dashboard e o fluxo do oficial respeitam o modulo (#84)


## [0.62.3] - 2026-10-04

### Fixed
- recrutamento desligado nao mostra popups, e oficial com rank atrasado nao fica sem o fluxo (#79)


## [0.62.2] - 2026-10-03

### Fixed
- mensagens de oficial so valem vindas de um oficial, pelo GUILD (#78)


## [0.62.1] - 2026-10-03

### Fixed
- membro nao-oficial nao quebra mais ao receber o aviso de boas-vindas enviada (#77)


## [0.62.0] - 2026-10-03

### Added
- /guildos probe chat mede no jogo se o chat precisa de clique, e todo bloqueio vai para /guildos errors (#75)

### Fixed
- cores fora da paleta viram tokens, e o roxo so quer dizer epico (#69)


## [0.61.6] - 2026-10-03

### Fixed
- cores fora da paleta viram tokens, e o roxo so quer dizer epico (#69)


## [0.61.5] - 2026-10-03

### Fixed
- /who usa o SetWhoToUi certo e o filtro exato de cada cliente (#71)


## [0.61.4] - 2026-10-03

### Fixed
- no Forever, o Loot Master não manda linha de raide sem clique (#63)


## [0.61.3] - 2026-10-03

### Fixed
- a tecla J fecha o Guild OS (#66)


## [0.61.2] - 2026-10-03

### Fixed
- recrutamento sem {rt8} cru onde o servidor esconde ícones de raide (#64)


## [0.61.1] - 2026-10-03

### Fixed
- no Forever, boas-vindas, auto-invite e whispers saem pelo clique (#61)


## [0.61.0] - 2026-10-03

### Added
- configurações que só existiam por comando ganham tela (#59)


## [0.60.0] - 2026-10-02

### Added
- opção de usar a fonte padrão do jogo (#57)


## [0.59.7] - 2026-10-02

### Fixed
- penalidades de presença editáveis e desligáveis sem Core (#55)


## [0.59.6] - 2026-10-02

### Fixed
- o teto de nível do Forever é 60, não 70 (#53)


## [0.59.5] - 2026-10-02

### Fixed
- a tela de engajamento mostra os números de quem está olhando (#51)


## [0.59.4] - 2026-10-02

### Fixed
- o aviso da nota fora do roster cobre também o nome ambíguo (#49)
- o nome do comando de nota bate exatamente com o roster, e uma nota fora do roster avisa (#49)
- notas de oficial funcionam no Forever — nome com sobrenome e popup com caixa (#49)


## [0.59.3] - 2026-10-01

### Fixed
- LootMaster reconhece o Master Looter e o Alt+clique na bolsa no Forever (#44)


## [0.59.2] - 2026-10-01

### Fixed
- convites e busca de itens passam pelo Compat, que tem o caminho do Forever (#43)


## [0.59.1] - 2026-10-01

### Fixed
- Forever lê a spec da árvore de talentos (#41)


## [0.59.0] - 2026-10-01

### Added
- opção para as linhas da guilda no tooltip de itens — sempre, só com Shift ou nunca (#39)


## [0.58.0] - 2026-09-29

### Added
- grava o visual do personagem no barbeiro e publica no site (payload v8) (#37)
- export leva as receitas de cada membro no Forever (payload v7) (#35)
- painel de Profissões no Forever — quem faz o quê e o que ninguém cobre (#33)
- dados do diretório de profissões e tooltip rápido no Forever (#33)

### Fixed
- visual comprado no barbeiro é lido na compra, não depois dela (#37)
- export usa o módulo real e não manda lista vazia enquanto ela viaja (#35)
- registro próprio nunca some; ficha não pula ao repintar; busca estreita (#33)
- revisão do painel de Profissões (#33)


## [0.57.0] - 2026-09-28

### Added
- telas e broadcast usam as profissões novas no Forever (#31)
- sync de profissões por hash no Forever (#31)
- profissões do próprio personagem e dos membros no Forever (#31)
- Compat lê profissões e receitas do Forever (#31)
- catálogo estático das profissões do Forever (#31)

### Fixed
- achados baixos da segunda revisão das profissões (#31)
- revisão da fundação de profissões (#31)
- receita de duas profissões e linhas repetidas no catálogo; docs da fundação (#31)


## [0.56.2] - 2026-09-27

### Fixed
- botões e abas cabem o próprio texto


## [0.56.1] - 2026-09-27

### Fixed
- no Forever o próprio nome volta a ter sobrenome


## [0.56.0] - 2026-09-21

### Added
- o payload diz o jogo, e o import do Forever não corta o sobrenome

### Fixed
- no Forever o nome perde só o reino do próprio cliente


## [0.55.0] - 2026-09-18

### Added
- one build for both clients, published under Forever too


## [0.54.0] - 2026-09-17

### Added
- the retail tooltip, and an event this client never had
- /guildos probe records what the Forever port reads next
- groundwork for the WoW: Forever beta (#5 to #11), and the Forever skin and one window in progress (#13, #14)

### Fixed
- the harnesses run in CI, and the roster import one loads Compat
- review of the Secret Values pass
- chat handlers and group loops survive Secret Values on WoW: Forever


## [0.53.0] - 2026-08-28

### Added
- o equipamento atravessa (payload v5)

### Fixed
- luacheck não conhecia UnitSex


## [0.52.1] - 2026-08-26

### Fixed
- the guild roster is standing right here, so ask it


## [0.52.0] - 2026-08-15

### Added
- the whole guild roster is published, not only who has synced


## [0.51.0] - 2026-08-15

### Added
- the links list opens with the site the addon feeds


## [0.50.1] - 2026-08-15

### Fixed
- the Wago link in the panel goes somewhere


## [0.50.0] - 2026-08-15

### Added
- the payload carries what attendance is actually made of

### Fixed
- a night that came from another officer arrives with its people


## [0.49.0] - 2026-08-14

### Added
- the panel says when the companion has stopped getting through


## [0.48.1] - 2026-08-14


## [0.48.0] - 2026-08-14

### Added
- the game learns who signed up, and tells the site which night it was


## [0.47.0] - 2026-08-12

### Added
- a raid planned on the site lands on the guild calendar
- the planned raid arrives from the site by itself
- Web panel puts the companion's commands behind buttons

### Fixed
- every upcoming raid travels, and a cancelled one never does

### Changed
- one definition for whether the companion actions can run


## [0.46.2] - 2026-08-12

### Fixed
- minimap button stays where you drop it, now wearing the guild crest


## [0.46.1] - 2026-08-11

### Other
- The nights finally leave the game


## [0.46.0] - 2026-08-10

### Added
- two-column command-centre hub with live guild blocks
- container-driven layout primitives with selftest coverage
- add UI scale slider and hub pulse toggle to settings panel
- minimal hub card as the addon front door
- register every feature and open windows from slash commands
- generic floating window container with saved geometry
- feature registry and public feature-toggle API

### Fixed
- stop linting the test harnesses that exist to fake the WoW API
- compare frame widths with a tolerance, the client stores them as floats
- resizing a background window brings it to the front
- give each floating window its own frame-level band so two windows stop interleaving
- dashboard cards relayout on resize, debounced around the readiness scan
- per-feature window minimums matched to the responsive layouts
- recruitment panel scrolls instead of spilling past the window
- title-bar buttons lost every click to the drag bar
- gate SetActiveTab with the same predicate as UpdateTabVisibility
- build all expanded-mode tab frames unconditionally, route roster refresh through RefreshRosterUI
- close whichever front door is open, not just the hub
- front-door predicate for the guild-button hook, calendar deep link, dead hub fallback
- enforce officerOnly on the window-open and sub-tab-select paths
- replace the bare feature-id fallback with an explicit /gos open verb

### Changed
- scroll children follow their frame instead of a baked-in width
- leadership sub-tabs wrap instead of running off the window
- recipes list follows its container height and width
- roster table and KPI band lay out from their container
- build expanded-mode tabs from the feature registry, lazily
- move the roster's data methods into CreateRosterPanel
- extract the roster panel into CreateRosterPanel

### Other
- Companion import: the roster comes back from the website
- commit de tudo


## [0.45.0] - 2026-07-30

### Added
- hide a chat message from the alliance feed, and drop kick


## [0.44.2] - 2026-07-30

### Fixed
- keep the alliance channel joined instead of trying twice and giving up


## [0.44.1] - 2026-07-30

### Fixed
- show the full invite token in the panel, not the bare code


## [0.44.0] - 2026-07-30

### Added
- join an alliance from the panel instead of a slash command
- join an alliance from one pasted token


## [0.43.0] - 2026-07-30

### Added
- add an alliance join code and keep channel ownership with an ambassador


## [0.42.0] - 2026-07-29

### Added
- let ambassadors moderate the alliance channel


## [0.41.1] - 2026-07-29

### Fixed
- stop alliance invites vanishing silently, and rebuild the bulletin


## [0.41.0] - 2026-07-29

### Added
- choose per event whether the alliance sees it

### Fixed
- keep guild events private unless an officer shares them


## [0.40.1] - 2026-07-29

### Fixed
- build the merged roster record before opening the member sheet


## [0.40.0] - 2026-07-29

### Added
- group the alliance chat into speaker cards with a clickable ally sheet


## [0.39.2] - 2026-07-29

### Fixed
- colour the alliance chat by class and stop it leaking a frame per message


## [0.39.1] - 2026-07-29

### Fixed
- give the alliance scroll panels a width so their content renders


## [0.39.0] - 2026-07-29

### Added
- turn the alliance chat into a feed inside the alliance window


## [0.38.0] - 2026-07-29

### Added
- surface ambassadors, schedule conflicts and alliance diagnostics
- harden the alliance with ambassador management and conflict detection


## [0.37.0] - 2026-07-29

### Added
- share an alliance bulletin between allied guilds
- flag allied players in the pug inspector, digest and whispers
- pool looking-for-group entries across the alliance
- let allied members request a raid slot for officer approval
- sync a compressed crafter directory across the alliance
- add the alliance tab with the allied guild overview and controls
- auto-join and tag the alliance chat channel
- add /gos ally commands for founding and running an alliance
- sync alliance domains between bridges and fan them into the guild
- federate guilds over the ChehulAlly invite and pact protocol
- add the alliance pact with its trust model and bridge election


## [0.36.1] - 2026-07-28

### Fixed
- release the guild frame's panel slot so ESC still opens the game menu


## [0.36.0] - 2026-07-27

### Added
- bulk moderation presets in the Leadership panel
- "do I know this pug?" group inspector
- live guild map UI (world map pins, list, minimap dots)
- cold-sync backfill for ban, audit and bulletin domains (F1)
- guild map position tracking and sync (data layer)

### Fixed
- tie the guild map overlay to the world map's open/close state
- guild map and pug inspector windows open on the first toggle
- moderation preset Apply opens the guild panel once, not per member


## [0.35.0] - 2026-07-27

### Added
- promote the character you are on to main from its own inspector


## [0.34.0] - 2026-07-27

### Added
- set which character is the main of an alt group

### Fixed
- only clear the claimed main when it is in the sender's own group


## [0.33.1] - 2026-07-26

### Fixed
- stop tainting the Blizzard raid frame (guild-button hook)


## [0.33.0] - 2026-07-26

### Added
- recruitment engagement sub-tab in the Leadership panel
- recruitment engagement tracking and sync (data layer)
- harden recruitment sync (envelope trust, disable propagation, content caps, consent popup)
- member recruitment help is opt-out, not a join prompt
- /gos help lists the available commands
- BRutus:SanitizeUserText for member-authored free text (tested)
- /gos avail command and LFG notify toggle
- prefill LFG role from the player's configured raid roles
- LFG board window with invite and whisper actions
- LFG board core (sender bound availability sync, tested)
- roster search accepts level queries (60-70, >=60, lists)
- LevelQuery parser for roster level filters (tested)
- /gos notecmd toggle for the !note command
- !note self public-note command (officers apply; tested)
- /gos mentions commands (log + watch-word management)
- Mentions — alert on name/watch-word in guild chat (tested)

### Fixed
- draw the engagement sparkline with texture bars, not glyphs
- clamp forged future recruitment timestamps and show the full sent text
- Mentions matching, !note safety, and LevelQuery empty-result traps
- sanitize, clamp, throttle and rebroadcast board entries
- slash args no longer truncated at digits (strtrim got gsub's count)
- whitelist incoming LFG role against the known role list
- anchor /gos note branch so it stops shadowing /gos notecmd


## [0.32.0] - 2026-07-23

### Added
- members can manage their own alts from the inspector (self-claim)

### Fixed
- bind SELF_ALT claims to the sender (members can only claim their own links)
- all guild members receive alt links (trust by sender, not receiver)


## [0.31.0] - 2026-07-20

### Added
- redesign Recruit Scanner layout (full-width list, columns, footer actions)
- login prompt + /gos myalts to auto-link own detected alts
- self-alt linking — officer direct, member self-claim officers replay
- AltAutoDetect account-wide registry + own-alt detection (tested)
- Recruit Scanner window (/gos scout) — scan, whisper, inbox
- RecruitScanner /who scan, throttled mass-whisper, reply inbox
- RecruitScanner core (template expansion + candidate filter, tested)
- Guild Analytics window (/gos analytics) with distribution bars
- GuildAnalytics composition distributions (class/level/rank/zone, tested)
- CHAT settings block for chat annotations
- ChatTweaks — guild/officer chat class-icon/level/alt-tag prefix (off by default)
- unique-players KPI + alt-of indicator in the inspector
- AltRoster aggregation API (GetMain/GetAltTag/GetTrueRoster, tested)

### Fixed
- align scanner column headers with data columns (HDR 16->12)
- recruitment sub-tab OnShow on root + per-container scanner refresh
- route /who through C_FriendList (2.5 SendWho nil); add Recruit Scanner to Recruitment tab
- normalize altLinks key form in GetTrueRoster + ChatTweaks cache

### Changed
- embed Recruit Scanner inline in the Recruitment tab via sub-tabs


## [0.30.0] - 2026-07-20

### Added
- RosterLog audit counts in the login digest
- RosterLog absorbs the action log; History becomes Audit Log
- sync RosterLog events live over officer-domain audit
- RosterLog detects guild events from system messages
- RosterLog model + system-message parsers + dedup (tested)
- auto-invite toggle in recruitment settings
- /who-qualified auto-invite filters (level/class), fail-safe
- keyword auto-invite flow (ban-gate, cooldown) + commands
- auto-invite config + pure keyword/cooldown/filter logic (tested)
- redesign Ban List sub-tab (labels, temp-ban toggle, columns, context)
- Ban List sub-tab in the Leadership panel
- /gos ban, tempban, unban, banlist commands
- ban alerts on rejoin, whisper, and unit tooltip
- sync ban add/remove via officer-domain revision (domain ban)
- BanList data model with IsBanned/expiry/prune (tested)

### Fixed
- guard /gos autoinvite for non-officers; live-refresh Audit Log; drop dead line
- correct BanList sync comment, gate detection on officer, test List()
- wire BanList:Initialize into InitModules


## [0.29.0] - 2026-07-19

### Added
- self-service raid roles + Raiders KPI band


## [0.28.0] - 2026-07-19

### Added
- Raiders sub-tab, an officer-curated level-70 raid pool


## [0.27.0] - 2026-07-18

### Added
- Home dashboard as the default landing tab


## [0.26.0] - 2026-07-18

### Added
- recruitment ads sync guild-wide with opt-out member sharing


## [0.25.0] - 2026-07-18

### Added
- add "External / Off" loot system to disable all loot handling


## [0.24.0] - 2026-07-16

### Added
- calendar — edit & delete events, descriptions, and categories


## [0.23.1] - 2026-07-16

### Fixed
- pace + bound the realm YELL flush so it can't trip the chat rate limit


## [0.23.0] - 2026-07-12

### Added
- guild resistance-gear overview for raid fights


## [0.22.0] - 2026-07-12

### Added
- let players use both Guild OS and Blizzard's guild UI


## [0.21.4] - 2026-07-07

### Fixed
- bump Interface to 20506 for TBC Anniversary 2.5.6


## [0.21.3] - 2026-07-06

### Fixed
- network alert is now a quiet persistent top banner, not a loud popup (ChehulNet v7) — no sound, subtle, visible until dismissed


## [0.21.2] - 2026-07-06

### Fixed
- operator sees own network alert too (ChehulNet v6) — no self-skip, popup confirms on the sender's own client; still deduped + allowlist-gated


## [0.21.1] - 2026-07-06

### Fixed
- gate alert popups to an authorized-sender allowlist (ChehulNet v5) — only the operator's char can fire a network-alert popup; closes the griefing vector


## [0.21.0] - 2026-07-06

### Added
- network alert popups (ChehulNet v4) — receive ChehulAlert and show a dismissible popup in Guild OS's gold identity; Dismiss persists the id to GuildOSDB so it never shows again


## [0.20.0] - 2026-07-06

### Added
- month-grid raid calendar + signups (synced, Plan A)

### Fixed
- complete luacheck WoW globals (UnitIsPlayer/UnitPlayerControlled/C_Map) for the ChehulNet v3 layer detector; drop manual toc/changelog bump (CI auto-versions)

### Changed
- embed the month grid as the Guild hub's first sub-tab

### Other
- Release 0.19.1: ChehulNet shared presence v3 - HELLO carries layer (mapID:zoneUID) via built-in detector, GuildOS users now visible by layer across the Chehul mesh; answers ChehulPing RTT probe. Ship-identical shared file


## [0.19.0] - 2026-07-06

### Added
- gossip-relay ads + personalization + recruitment-tab composer
- RecruitBeacon — guild recruitment matching over the mesh

### Fixed
- boot the addon for guildless players (mesh + recruitment)

## [0.18.0] - 2026-07-06

### Added
- Craft Finder UI for the realm-wide crafting network

### Other
- Shared mesh -> LibChehulMesh v3 (AceComm-3.0 + ChatThrottleLib; realm bus now YELL). Identical file across the Chehul family.


## [0.17.0] - 2026-07-05

### Added
- CraftNet — realm-wide "who can craft this?" over the mesh


## [0.16.0] - 2026-07-05

### Added
- light up ChehulNet presence — advertise version, consume peers


## [0.15.1] - 2026-07-05

### Fixed
- make Auto-announce toggle and Loot Master kill-switch actually work


## [0.15.0] - 2026-07-05

### Added
- adopt shared LibChehulMesh transport (realm-wide ChehulNet presence)


## [0.14.0] - 2026-07-05

### Added
- join the ChehulNet cross-addon presence mesh


## [0.13.1] - 2026-07-05

### Fixed
- suppress MS/OS popup during native group loot


## [0.13.0] - 2026-07-02

### Added
- drop General and LocalDefense channel toggles


## [0.12.0] - 2026-07-02

### Added
- add GuildRecruitment channel toggle


## [0.11.3] - 2026-07-02

### Fixed
- reliable first-open + periodic member-data sync


## [0.11.2] - 2026-07-02

### Fixed
- remove channel list from recruit popup label


## [0.11.1] - 2026-07-02

### Fixed
- deterministic welcome tiebreak to prevent duplicate messages


## [0.11.0] - 2026-07-02

### Added
- multi-select channel toggles in officer panel


## [0.10.1] - 2026-07-02

### Changed
- remove class needs selector


## [0.10.0] - 2026-07-02

### Added
- all members can spam recruitment messages


## [0.9.0] - 2026-07-02

### Added
- expose class needs to all members


## [0.8.0] - 2026-07-01

### Added
- SoftRes import from softres.it + version mismatch fix

### Fixed
- prefix unused sender arg with underscore in CoreManager


## [0.7.0] - 2026-06-22

### Added
- global Search button in the main window header
- Guild hub + DKP main tabs (move features into the interface)
- accent color presets (C4)
- global search / command palette (C5)
- milestones & guild anniversaries (B3)
- guild polls / voting (B1)
- officer bulletin board (B2)
- backup/restore the guild DB (C2)

### Fixed
- remove hardcoded Discord link default


## [0.6.0] - 2026-06-21

### Added
- login digest — "since your last login" catch-up (A5)
- default officer threshold to rank 1; officer-only onboarding
- credit Chehul in the Settings > About section
- category sub-tabs + fill config gaps
- surface only the active loot system's UI
- honor the selected loot system (rolls/TMB/wishlist/DKP)
- UI access for all features + loot-system settings (officer)
- loot equity analytics (A3)
- DKP / EPGP / Loot Council economy (S1)
- CSV / TSV / Discord export + import parser (A6)
- "Is the raid ready?" rollup (S4)
- SyncService v2 — versioned envelope, dedup, revision, ACK

### Fixed
- clear FontString/texture regions on settings re-render


## [0.5.0] - 2026-06-20

### Added
- explicit Save buttons on text fields; silence keybind warning
- commercial polish — onboarding, error resilience, prune, keybinds, about (v0.4.0)

### Changed
- replace user-facing "BRutus"/"/brutus" with "Guild OS"/"/guildos"


## [0.4.0] - 2026-06-19

### Added
- audit suite, raid tools, loot equity, minimap & QoL (v0.3.0)


## [0.3.0] - 2026-06-18

### Added
- guild leadership suite + full i18n (EN/PT/ES/DE/FR)


## [0.2.1] - 2026-06-16

### Fixed
- allow clearing the class filter


## [0.2.0] - 2026-06-16

### Added
- obsidian theme, roster dashboard, and raid HUD/loot fixes


## [0.1.1] - 2026-06-16

### Fixed
- reconnect non-functional control and drop dead event registrations
- correct addon flaws found in full review


## [0.1.0] - 2026-05-20

### Added
- rename and migrate Guild OS, update documentation and commands
- enhance Master Looter checks for group and raid scenarios
- update roll popup visibility to show in groups instead of just raids
- restrict roll popup and bag roll functionality to raid only
- update Loot tab visibility to always show for officers
- enhance Loot Master and Roster Frame with conditional tab visibility and raid checks
- Add complete function catalog and Lua best practices documentation
- add addon version tracking to broadcast data and roster UI for version comparison
- update welcome message functionality to post in guild chat and add priority handling for message broadcasting
- modify HandleRequest to broadcast data to GUILD instead of WHISPER to prevent spam
- add support section to README with donation link
- update publish workflow to include Wago and clarify package publishing
- optimize memory usage by reusing member list table in roster frame
- add GetItemCount to read_globals for enhanced item tracking
- update attunement tracking logic and clarify account-wide limitations
- add attunement status and debug commands to chat interface
- refactor duplicate session merging logic for improved clarity
- update attunement display to show only game-verified data without alt-propagation
- enhance encounter tracking and deduplication logic in raid sessions
- improve session merging logic with debounce handling for incoming raid broadcasts
- migrate wishlist data structure to per-character storage and update related functionality
- add manual close flags for HUD and consumable popup to improve user experience
- debounce wishlist panel updates on item info received to improve performance
- enhance session merging by deduplicating encounters and normalizing snapshot data
- add guild-only filter to recent sessions retrieval in RaidTracker
- enhance wishlist functionality with item delivery tracking and improved UI display
- implement session deletion tracking and enhance loot award handling
- enhance OnEnterWorld to handle initial login and UI reload scenarios
- add RAID_DELETE message type and officer verification for raid session deletion
- add event listener to refresh wishlist frame on item info received
- restrict wishlist access and display to officers only during testing
- Implement Wishlist System for per-character item tracking and guild-wide synchronization
- add zone column to roster UI and update frame width
- add additional WoW API read globals for talent inspection functionality
- implement talent data collection and viewer for player specs
- add SpecChecker module to collect and display talent spec data
- Add functionality to record received loot, remove entries, and export as CSV
- update settings panel to mark certain features as officer-only
- add new WoW API globals for spell texture and invite functions
- add RaidHUD for tracking raid cooldowns and consumable checks
- enhance raid attendance tracking for 25-man raids and update UI components
- add welcome message claim functionality for officers
- implement full sync for officer data including raid attendance and officer notes
- enhance account-wide attunement support and improve UI for linked characters in README and CURSEFORGE
- implement alt/main linking for account-wide attunement propagation and enhance member detail UI
- add officer rank configuration panel and integrate WoW guild control API for rank management
- add support for new profession 'Poisons' and enhance profession checks in RecipeTracker
- enhance welcome message handling for new guild members with roster tracking
- enhance item and spell crafter indexing for improved tooltip information
- migrate data storage from BRutusDB to BRutus.db for improved modularity
- exclude gathering professions from stale profession checks and recipe listings
- improve recipe deduplication by skipping name-only entries without ID matches
- enhance tooltip display for recipe items and spells in the Recipes panel
- enrich recipe data by merging spellIds and enhance gem tooltips in member detail
- enhance recipe scanning to extract enchant IDs from item links and merge duplicate entries
- add item crafter index and tooltip enhancements for recipe visibility
- enhance whisper functionality to include item link in messages
- restrict officer-only module initialization and settings visibility
- enhance guild invitation tracking and welcome messaging
- enhance trial data broadcasting and handling for officers
- enhance profession handling and item display across various modules
- group crafters in recipe index and update online status display
- Implement profession freshness check and reminder system
- enhance WoW API integration and improve function parameters in LootMaster and UI panels
- implement publish workflow for CurseForge and trigger from release workflow
- update release workflow to include packaging and publishing to CurseForge
- update release workflow to remove re-checkout step and add publish workflow for CurseForge
- add re-checkout step for tagged commit in release workflow
- add right-click context menu for roster members with various actions

### Fixed
- correctly handle checkbox state in settings panel
- update isGuildRaid checks to include legacy session data
- streamline attendance migration check for old format
- correct registration of Mining profession to include the correct parameters
- remove redundant LibSerialize initialization in BroadcastAllNotes and HandleAllIncoming functions
- correct reference to guildKey in reset command for proper database reset functionality
- correct formatting in login message and streamline playerKey assignments in member detail population
- standardize text formatting and improve UI element labels across multiple files
- update descriptions and labels for clarity in CURSEFORGE.md, README.md, and RecruitmentSystem.lua
- update parameter name in ShowMemberContextMenu for consistency
- update parameter names in CreateTMBPanel and RenderItemRows for consistency
- format update TOC version step for better readability

### Changed
- simplify conditionals for guild-only session filtering and improve variable naming in session merging
- update variable naming for clarity and remove unused attendance export button
- update attendance merging logic to support new nested format
- remove unused variables in PopulateDetail function for improved clarity
- remove unused variables and improve code clarity in LootMaster and FeaturePanels
- remove unused ENCHANTABLE_SLOTS definition from MemberDetail.lua
- release workflow to include linting with Luacheck and version bumping logic

### Other
- Add Spec Checker, Trial Tracker, and Wishlist System modules
- Refactor attendance tracking and loot distribution features
- Add Recipe Tracker and Recipes Panel for guild tradeskill management
- Add Loot Tracker, Officer Notes, Raid Tracker, Trial Tracker, and UI Panels
- Add TMBIntegration.lua for That's My BiS integration
- Update release workflow to include version tagging and push to CurseForge
- Remove unused local variables in CreateRecruitmentPanel function
- Update luacheck ignore codes in CreateRecruitmentPanel function
- Refactor code for improved clarity and performance; update luacheck configuration and remove unnecessary externals
- Update luacheck configuration and correct Curse Project ID in toc file
- Update project metadata, add issue templates, and enhance documentation
- Implement recruitment system popups and manual send button; update documentation
- Initial commit


## [1.42.1] - 2026-05-05

### Fixed
- correctly handle checkbox state in settings panel


## [1.42.0] - 2026-05-04

### Added
- enhance Master Looter checks for group and raid scenarios


## [1.41.0] - 2026-05-03

### Added
- update roll popup visibility to show in groups instead of just raids


## [1.40.0] - 2026-05-03

### Added
- restrict roll popup and bag roll functionality to raid only


## [1.39.0] - 2026-05-03

### Added
- update Loot tab visibility to always show for officers


## [1.38.0] - 2026-05-03

### Added
- enhance Loot Master and Roster Frame with conditional tab visibility and raid checks


## [1.37.1] - 2026-05-03

### Other
- Add Spec Checker, Trial Tracker, and Wishlist System modules


## [1.37.0] - 2026-05-01

### Added
- Add complete function catalog and Lua best practices documentation


## [1.36.0] - 2026-04-27

### Added
- add addon version tracking to broadcast data and roster UI for version comparison
- update welcome message functionality to post in guild chat and add priority handling for message broadcasting


## [1.35.0] - 2026-04-26

### Added
- modify HandleRequest to broadcast data to GUILD instead of WHISPER to prevent spam


## [1.34.0] - 2026-04-26

### Added
- add support section to README with donation link
- update publish workflow to include Wago and clarify package publishing
- optimize memory usage by reusing member list table in roster frame


## [1.33.0] - 2026-04-26

### Added
- add GetItemCount to read_globals for enhanced item tracking
- update attunement tracking logic and clarify account-wide limitations
- add attunement status and debug commands to chat interface


## [1.32.0] - 2026-04-26

### Added
- refactor duplicate session merging logic for improved clarity
- update attunement display to show only game-verified data without alt-propagation
- enhance encounter tracking and deduplication logic in raid sessions
- improve session merging logic with debounce handling for incoming raid broadcasts


## [1.31.0] - 2026-04-26

### Added
- migrate wishlist data structure to per-character storage and update related functionality


## [1.30.0] - 2026-04-26

### Added
- add manual close flags for HUD and consumable popup to improve user experience


## [1.29.0] - 2026-04-26

### Added
- debounce wishlist panel updates on item info received to improve performance


## [1.28.0] - 2026-04-26

### Added
- enhance session merging by deduplicating encounters and normalizing snapshot data
- add guild-only filter to recent sessions retrieval in RaidTracker
- enhance wishlist functionality with item delivery tracking and improved UI display
- implement session deletion tracking and enhance loot award handling

### Changed
- simplify conditionals for guild-only session filtering and improve variable naming in session merging
- update variable naming for clarity and remove unused attendance export button


## [1.27.0] - 2026-04-26

### Added
- enhance OnEnterWorld to handle initial login and UI reload scenarios


## [1.26.0] - 2026-04-26

### Added
- add RAID_DELETE message type and officer verification for raid session deletion


## [1.25.1] - 2026-04-26

### Fixed
- update isGuildRaid checks to include legacy session data


## [1.25.0] - 2026-04-26

### Added
- add event listener to refresh wishlist frame on item info received


## [1.24.1] - 2026-04-26

### Changed
- update attendance merging logic to support new nested format


## [1.24.0] - 2026-04-26

### Added
- restrict wishlist access and display to officers only during testing


## [1.23.0] - 2026-04-26

### Added
- Implement Wishlist System for per-character item tracking and guild-wide synchronization

### Fixed
- streamline attendance migration check for old format


## [1.22.0] - 2026-04-26

### Added
- add zone column to roster UI and update frame width

### Fixed
- correct registration of Mining profession to include the correct parameters

### Other
- Refactor attendance tracking and loot distribution features


## [1.21.0] - 2026-04-25

### Added
- add additional WoW API read globals for talent inspection functionality
- implement talent data collection and viewer for player specs
- add SpecChecker module to collect and display talent spec data

### Changed
- remove unused variables in PopulateDetail function for improved clarity


## [1.20.0] - 2026-04-24

### Added
- Add functionality to record received loot, remove entries, and export as CSV

### Changed
- remove unused variables and improve code clarity in LootMaster and FeaturePanels


## [1.19.0] - 2026-04-23

### Added
- update settings panel to mark certain features as officer-only


## [1.18.0] - 2026-04-23

### Added
- add new WoW API globals for spell texture and invite functions
- add RaidHUD for tracking raid cooldowns and consumable checks
- enhance raid attendance tracking for 25-man raids and update UI components


## [1.17.0] - 2026-04-21

### Added
- add welcome message claim functionality for officers


## [1.16.0] - 2026-04-21

### Added
- implement full sync for officer data including raid attendance and officer notes

### Fixed
- remove redundant LibSerialize initialization in BroadcastAllNotes and HandleAllIncoming functions


## [1.15.0] - 2026-04-21

### Added
- enhance account-wide attunement support and improve UI for linked characters in README and CURSEFORGE
- implement alt/main linking for account-wide attunement propagation and enhance member detail UI
- add officer rank configuration panel and integrate WoW guild control API for rank management
- add support for new profession 'Poisons' and enhance profession checks in RecipeTracker
- enhance welcome message handling for new guild members with roster tracking
- enhance item and spell crafter indexing for improved tooltip information
- migrate data storage from BRutusDB to BRutus.db for improved modularity

### Fixed
- correct reference to guildKey in reset command for proper database reset functionality
- correct formatting in login message and streamline playerKey assignments in member detail population


## [1.14.0] - 2026-04-20

### Added
- exclude gathering professions from stale profession checks and recipe listings


## [1.13.0] - 2026-04-19

### Added
- improve recipe deduplication by skipping name-only entries without ID matches
- enhance tooltip display for recipe items and spells in the Recipes panel
- enrich recipe data by merging spellIds and enhance gem tooltips in member detail
- enhance recipe scanning to extract enchant IDs from item links and merge duplicate entries


## [1.12.0] - 2026-04-19

### Added
- add item crafter index and tooltip enhancements for recipe visibility
- enhance whisper functionality to include item link in messages
- restrict officer-only module initialization and settings visibility


## [1.11.0] - 2026-04-19

### Added
- enhance guild invitation tracking and welcome messaging


## [1.10.0] - 2026-04-19

### Added
- enhance trial data broadcasting and handling for officers


## [1.9.0] - 2026-04-19

### Added
- enhance profession handling and item display across various modules


## [1.8.0] - 2026-04-19

### Added
- group crafters in recipe index and update online status display


## [1.7.0] - 2026-04-19

### Added
- Implement profession freshness check and reminder system

### Changed
- remove unused ENCHANTABLE_SLOTS definition from MemberDetail.lua


## [1.6.0] - 2026-04-19

### Added
- enhance WoW API integration and improve function parameters in LootMaster and UI panels

### Other
- Add Recipe Tracker and Recipes Panel for guild tradeskill management


## [1.0.0] - 2026-04-18

### Added
- Full guild roster with sortable columns (name, level, class, race, item level, professions, attunements, last seen)
- Member detail panel with equipment inspection, profession progress bars, and raid attunement tracking
- Attunement tracking for all TBC raids (Karazhan, Gruul, Magtheridon, SSC, TK, Hyjal, BT, Sunwell) and heroic dungeon keys
- Compact attunement summary with color-coded progress and tooltip details
- Guild-wide data synchronization via addon messaging with compression (LibDeflate + LibSerialize)
- Chunked message protocol for large data transfers (230-byte chunks)
- Recruitment system with popup-based channel messaging (compliant with Blizzard hardware event requirements)
- Automatic welcome whisper for new guild members with customizable message and Discord link
- Tab-based UI: Roster tab (all members) and Recruitment tab (officers only)
- Officer permission system (rank-based + CanGuildInvite fallback)
- Search and filter functionality for the guild roster
- Offline member display with grayscale styling
- Integration with default guild frame (J key hook)
- Slash commands: `/brutus` with subcommands for roster, sync, recruitment management
