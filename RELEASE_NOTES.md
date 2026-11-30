## [2.9.5] - 2026-11-30

### Other
- Fixed: the game no longer freezes for a moment about 45 seconds after an officer logs in. The member history scan is spread over frames, and sync replies and backfills go out paced instead of all at once.
- Fixed: trials sync only what changed, so officers online together stop resending the same trials to each other, and a decision still reaches an officer who missed it.
- Fixed: /gos commands now print their error instead of failing silently, and /gos debug mem warns before collecting garbage.
- Fixed: on WoW: Forever, guild messages from characters named First-Surname are matched to the right member.
