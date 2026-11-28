----------------------------------------------------------------------
-- Guild OS - !note command
-- A member types "!note <text>" in guild chat; any online client with
-- public-note-edit permission applies it to that member's public note.
-- Useful on Classic/TBC where members can't self-edit notes. Every such
-- client sees the same line, so the write is jittered and skipped when the
-- note already matches (see _SetupHook) instead of N clients writing at once.
----------------------------------------------------------------------
local CreateFrame = rawget(GuildOS, "CountedCreateFrame") or function(...) return _G.CreateFrame(...) end   -- counted: /gos debug mem
local NoteCommand = {}
GuildOS.NoteCommand = NoteCommand
local L = GuildOS.L

local NOTE_MAX   = 31   -- server cap on a guild public note, in bytes as the write cuts it
local SENDER_CD  = 15   -- per-sender cooldown
NoteCommand.NOTE_MAX = NOTE_MAX  -- the roster's "Add note" box is sized to it

function NoteCommand:Initialize()
    GuildOS.db.noteCommand = GuildOS.db.noteCommand or {}
    if GuildOS.db.noteCommand.enabled == nil then GuildOS.db.noteCommand.enabled = true end
    self._cd = {}
    -- Only TBC Anniversary lets a member's client not edit their own note while an addon may (audit B11): the
    -- !note listener and its setting exist there only. The roster's "Add note" box (Set) works everywhere.
    if GuildOS.Client and GuildOS.Client.isAnniversary then self:_SetupHook() end
    self:_RegisterTests()
end

-- How this client edits a member's public note from Guild OS (the roster's right-click, Discord, thanks chioku_k):
-- "write" where the game lets an addon write it (TBC Anniversary, with the rank's permission), "game" where the
-- rank may edit notes but the client forbids an addon to (WoW: Forever, retail: the game's own roster does it), nil
-- when this rank may not edit public notes at all.
function NoteCommand:EditMode()
    local Compat = GuildOS.Compat
    if Compat.CanEditPublicNote() then return "write" end
    if Compat.RankEditsNote("public") then return "game" end
    return nil
end

-- Pure: returns the note text (<=31 bytes, "" to clear) or nil if not a !note
-- command. The text is member-authored and every OTHER client renders it, so it
-- goes through the shared sanitizer: UI escapes stripped (a bare "|T...|t" would
-- otherwise inflate every roster row with a 99px texture, and a cut "|cff..."
-- would bleed colour), and the cap backs off a split UTF-8 codepoint.
function NoteCommand:_Parse(msg)
    if not msg then return nil end
    if msg:match("^!note%s*$") then return "" end
    local rest = msg:match("^!note%s+(.+)$")
    if not rest then return nil end
    rest = GuildOS:SanitizeUserText(rest, NOTE_MAX)
    if rest:lower() == "clear" then return "" end
    return rest
end

-- Why a write this client tried did not happen (issue #5). Only clients that
-- had the permission when the line arrived get this far.
local REFUSED = {
    absent            = L["Could not set %s's note: not found in the guild roster."],
    ambiguous         = L["Could not set %s's note: more than one guild member has that name."],
    ["no-guid"]       = L["Could not set %s's note: the guild roster did not return the member's GUID."],
    ["no-api"]        = L["Could not set %s's note: this client has no public note API."],
    ["no-permission"] = L["Could not set %s's note: this character can no longer edit public notes."],
}

function NoteCommand:_Refused(sender, why)
    if REFUSED[why] then GuildOS:Print(string.format(REFUSED[why], sender)) end
end

-- Applies the note after the jitter window. Everything is re-checked here
-- because several seconds have passed since the chat line arrived.
function NoteCommand:_Apply(sender, realm, text)
    local Compat = GuildOS.Compat
    -- It had the permission when the line arrived; a rank change in the jitter window takes it away.
    if not Compat.CanEditPublicNote() then return self:_Refused(sender, "no-permission") end
    local want = GuildOS:SanitizeUserText(text, NOTE_MAX)
    local current, why = Compat.GetGuildPublicNote(sender, realm)
    if current == nil then
        -- An empty roster has not loaded yet: "not found" would be wrong, and another officer can apply it.
        if why == "absent" and (GetNumGuildMembers() or 0) == 0 then return end
        return self:_Refused(sender, why)
    end
    if current == want then return end      -- somebody else already applied it
    local ok, failure = Compat.SetGuildPublicNote(sender, want, realm)
    if not ok then return self:_Refused(sender, failure) end
    self:_Written(sender, realm, want)
end

-- A note that went in: logged for the officers and said, the same for !note and the roster's menu.
function NoteCommand:_Written(name, realm, want)
    local who = realm and (name .. "-" .. realm) or name
    if GuildOS.GuildManager and GuildOS.GuildManager.LogAction then
        GuildOS.GuildManager:LogAction("note", who, want ~= "" and want or L["(cleared)"])
    end
    GuildOS:Print(string.format(L["Set %s's note: |cffFFFFFF%s|r"], name, want ~= "" and want or L["(cleared)"]))
end

-- The roster's right-click "Add note" (issue #162): the public note everybody sees. Somebody typed it
-- and is waiting, so it is written now — no jitter, nobody else is racing to apply it — and every
-- refusal is said. An empty box clears the note; no text at all (a box that could not be read) clears
-- nothing; a note saved as it already reads is not written again — a write updates the whole guild's
-- roster and leaves a log line. Returns true when the note reads as asked.
function NoteCommand:Set(name, realm, text)
    if text == nil then return false end
    local Compat = GuildOS.Compat
    if not Compat.CanEditPublicNote() then return self:_Refused(name, "no-permission") end
    local want = GuildOS:SanitizeUserText(text, NOTE_MAX)
    local current = Compat.GetGuildPublicNote(name, realm)
    if current and GuildOS:SanitizeUserText(current, NOTE_MAX) == want then return true end
    local ok, failure = Compat.SetGuildPublicNote(name, want, realm)
    if not ok then return self:_Refused(name, failure) end
    self:_Written(name, realm, want)
    return true
end

-- The public note as it reads now, for the box to open with; "" when the roster cannot pin the name down.
function NoteCommand:Current(name, realm)
    return GuildOS.Compat.GetGuildPublicNote(name, realm) or ""
end

function NoteCommand:_SetupHook()
    local f = CreateFrame("Frame")
    GuildOS.Compat.RegisterEvent(f, "CHAT_MSG_GUILD")
    f:SetScript("OnEvent", function(_, _, msg, author)
        if GuildOS.Compat.IsSecret(msg, author) then return end  -- chat in lockdown: nothing readable
        local cfg = GuildOS.db.noteCommand
        if not cfg or not cfg.enabled then return end
        local text = NoteCommand:_Parse(msg)
        if text == nil then return end
        if not author then return end
        local sender = author:match("^([^-]+)") or author
        local realm  = author:match("^[^-]+%-(.+)$")
        if not sender or sender == "" then return end
        if not GuildOS.Compat.CanEditPublicNote() then
            -- Every member's client sees the line; only the sender's own client says why
            -- nothing happens here, so the member who typed it is told and nobody else is.
            -- ponytail: short-name match; a same-named member on another realm would see the
            -- hint too, which is local and harmless. Compare the realm if that ever matters.
            if sender == GuildOS.Compat.PlayerName() then
                GuildOS:Print(L["You cannot edit public notes. Only an officer who is online now and running Guild OS can apply !note; if none is, type it again later."])
            end
            return
        end
        -- Per-sender only, deliberately. A module-wide gate would silently
        -- discard a second member's legitimate !note typed moments after the
        -- first, and the write volume is already bounded: one command converges
        -- on one write (below), and one member can only issue four a minute.
        if NoteCommand._cd[sender] then return end
        NoteCommand._cd[sender] = true
        GuildOS.Compat.After(SENDER_CD, function() NoteCommand._cd[sender] = nil end)
        -- Guilds commonly grant "Edit Public Note" to every rank, so one !note
        -- would otherwise fire N simultaneous server writes (one per online
        -- holder of the permission), each broadcasting GUILD_ROSTER_UPDATE.
        -- There is no leader election here: wait a random beat, refresh the
        -- roster meanwhile, and skip the write if the note already reads the
        -- way we would have set it. That converges on roughly one write.
        GuildOS.Compat.GuildRoster()
        GuildOS.Compat.After(1 + math.random() * 4, function()
            NoteCommand:_Apply(sender, realm, text)
        end)
    end)
end

function NoteCommand:HandleCommand(args)
    local cfg = GuildOS.db.noteCommand
    if not cfg then return end
    local sub = args[1]
    if sub == "on" then cfg.enabled = true; GuildOS:Print(L["!note command |cff4CFF4Con|r."])
    elseif sub == "off" then cfg.enabled = false; GuildOS:Print(L["!note command |cffFF4444off|r."])
    else
        local st = cfg.enabled and L["|cff4CFF4CON|r"] or L["|cffFF4444OFF|r"]
        GuildOS:Print(L["!note command: "] .. st .. L[" — members type !note <text> in guild chat; officers apply it."])
    end
end

function NoteCommand:_RegisterTests()
    if not GuildOS.SelfTest then return end
    local S = GuildOS.SelfTest
    S:Register("notecmd.parse_text", function()
        if NoteCommand:_Parse("!note LFG Kara") ~= "LFG Kara" then return false, "text" end
        return true
    end)
    S:Register("notecmd.parse_clear", function()
        if NoteCommand:_Parse("!note") ~= "" then return false, "bare" end
        if NoteCommand:_Parse("!note clear") ~= "" then return false, "clear" end
        return true
    end)
    S:Register("notecmd.not_a_command", function()
        if NoteCommand:_Parse("hello world") ~= nil then return false, "plain" end
        if NoteCommand:_Parse("!notepad rocks") ~= nil then return false, "!notepad must not match" end
        return true
    end)
    S:Register("notecmd.cap31", function()
        local long = "!note " .. string.rep("x", 50)
        if #NoteCommand:_Parse(long) ~= 31 then return false, "cap" end
        return true
    end)
    S:Register("notecmd.sanitize", function()
        -- UI escapes must not reach the note write (C_GuildInfo.SetNote or the old global).
        if NoteCommand:_Parse("!note |cffFF0000LFG|r Kara") ~= "cffFF0000LFGr Kara" then
            return false, "colour escape survived"
        end
        if NoteCommand:_Parse("!note a\tb") ~= "a b" then return false, "control char" end
        -- The 31-byte cap must not leave half of a two-byte codepoint behind:
        -- byte 31 here is the \195 lead byte, so it is dropped whole.
        local out = NoteCommand:_Parse("!note " .. string.rep("x", 30) .. "\195\167ao")
        if out ~= string.rep("x", 30) then return false, "split codepoint kept" end
        return true
    end)
end
