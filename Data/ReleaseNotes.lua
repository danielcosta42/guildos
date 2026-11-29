----------------------------------------------------------------------
-- Guild OS - this release's notes, written by the release workflow (tools/release_notes_lua.py).
-- What's new opens with them at the first login with this version (Modules/Onboarding.lua).
----------------------------------------------------------------------
GuildOS.RELEASE_NOTES = {
    version = "2.9.0",
    lines = {
        "The recruit scanner finds many more players without a guild: after the first Scan, the button becomes \"Next slice (k/N)\" and each click asks the server for a narrower slice of levels, classes, races and zones, merging everyone found into one list (thanks Justice).",
        "The scanner never triggers \"You are doing that too fast\": it waits at least 6 seconds between searches, counts the wait down on the button, and waits longer if the server still complains (thanks Justice).",
        "Closing the recruit scanner pauses its sweep: open it again and \"Next slice\" carries on, while New scan or a changed level or class starts over; every level band is searched once before the scanner goes deeper, and it tells you how many slices it did not get to (thanks Justice).",
        "The scanner shows how many players it found and how many slices were too crowded to list in full, and stops after 60 searches, 10 minutes or 200 candidates (thanks Justice).",
        "The recruit scanner and the automatic /who check of a whispering recruit no longer run at the same time: the check waits for the scanner's search to finish, so neither misreads the other's results (thanks Justice)."
    },
}
