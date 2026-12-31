----------------------------------------------------------------------
-- Guild OS - Slash Commands
-- /guildos and /gos dispatch table.
----------------------------------------------------------------------

-- Primary slash command: /guildos and /gos
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
SLASH_GUILDOS1 = "/guildos"
SLASH_GUILDOS2 = "/gos"


local L = GuildOS.L

----------------------------------------------------------------------
-- /gos help listing
--
-- Lives in helpers so the command branch stays a single call. Colour
-- escapes are built here and never stored inside an L[] key, so a
-- translation can never break "|cff......" / "|r".
----------------------------------------------------------------------
local HELP_HEADER_COLOR = "|cff00CCFF"   -- section headers
local HELP_CMD_COLOR    = "|cffFFD700"   -- command verbs (addon gold)
-- The diagnostics under /gos debug, as the help lists them (audit B22).
local DEBUG_VERBS = { "selftest", "errors", "perf [reset]", "mem [rate]", "svsize", "spikes [off | reset]", "probe [chat | channel | invite]", "scan", "mergeraids" }

-- /gos debug mem (memory audit): Guild OS's memory as the client counts it, before and after a full garbage
-- collection, the frames it made this session (GuildOS.framesMade, Core/Core.lua: the client never frees one, so a
-- number that grows while nothing new is on screen is a leak), and how much the largest saved tables hold.
local function countOf(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end
function GuildOS:PrintMemoryReport()
    -- Said before the collection (2.9.5): with a big saved file it can hold the game a moment, and a command that
    -- froze and printed nothing read as a hang.
    GuildOS:Print(L["Measuring GuildOS's memory: a full garbage collection, the game may stall for a moment..."])
    local before = GuildOS.Compat.AddonMemoryKB(GuildOS.ADDON_NAME or "GuildOS")
    collectgarbage("collect")
    local after = GuildOS.Compat.AddonMemoryKB(GuildOS.ADDON_NAME or "GuildOS")
    if before and after then
        GuildOS:Print(string.format(L["GuildOS memory: %.1f MB, %.1f MB after a full garbage collection."], before / 1024, after / 1024))
    else
        GuildOS:Print(L["The game does not report addon memory on this client."])
    end
    GuildOS:Print(string.format(L["Frames GuildOS made this session: %d (the game never frees a frame)."], GuildOS.framesMade or 0))
    local db = GuildOS.db or {}
    local raids = db.raidTracker and db.raidTracker.sessions
    local log = db.rosterLog and db.rosterLog.events
    GuildOS:Print(string.format(L["Saved data of this guild: %d members, %d recipe lists, %d professions, %d in the member history, %d roster log lines, %d raid sessions, %d loot records."],
        countOf(db.members), countOf(db.recipeIds) + countOf(db.recipes), countOf(db.professions), countOf(db.memberHistory),
        type(log) == "table" and #log or 0, countOf(raids), type(db.lootHistory) == "table" and #db.lootHistory or 0))
    GuildOS:PrintCompactSizes(db)
    local dbs, total = 0, 0
    for k, v in pairs(GuildOSDB or {}) do
        if GuildOS.IsGuildDBKey(k, v) then
            dbs = dbs + 1
            total = total + GuildOS.EstimateBytes(v)
        end
    end
    GuildOS:Print(string.format(L["Guild databases in the saved variables: %d."], dbs))
    GuildOS:Print(string.format(L["All of them: about %.1f MB in the saved variables (Settings › Data and support lists them)."],
        total / (1024 * 1024)))
end

-- /gos debug svsize (2.16.0-perf3): about how many bytes each key takes in the SavedVariables file
-- (GuildOS.EstimateBytes), the account's keys and this guild's database key by key, another guild's database as one;
-- the biggest SVSIZE_SHOWN of them and the total. Measured a key a frame: a big guild's file is megabytes, and
-- walking it in one go would be the very spike this looks for.
GuildOS.SVSIZE_SHOWN = 15
function GuildOS:PrintSVSize(done)
    local root = GuildOSDB
    if type(root) ~= "table" then return end
    local jobs, rows = {}, {}
    for k, v in pairs(root) do
        if k == self.guildKey and type(v) == "table" then
            for k2, v2 in pairs(v) do jobs[#jobs + 1] = { tostring(k) .. "." .. tostring(k2), v2 } end
        elseif GuildOS.IsGuildDBKey(k, v) then
            jobs[#jobs + 1] = { tostring(k) .. " (another guild's database)", v }
        else
            jobs[#jobs + 1] = { tostring(k), v }
        end
    end
    local i, total = 0, 0
    local function size(v)
        local t = type(v)
        if t == "table" then return GuildOS.EstimateBytes(v) end
        if t == "string" then return #v + 4 end
        return 10
    end
    local function step()
        i = i + 1
        local job = jobs[i]
        if job then
            local b = size(job[2]) + #job[1] + 7
            total = total + b
            rows[#rows + 1] = { job[1], b }
            return GuildOS.Compat.After(0, step)
        end
        table.sort(rows, function(a, b) return a[2] > b[2] end)
        GuildOS:Print(string.format("SavedVariables (GuildOSDB): about %.2f MB in %d keys. The biggest:",
            total / (1024 * 1024), #rows))
        for n = 1, math.min(GuildOS.SVSIZE_SHOWN, #rows) do
            GuildOS:Print(string.format("  %8.1f KB  %s", rows[n][2] / 1024, rows[n][1]))
        end
        if done then done(rows, total) end
    end
    GuildOS:Print("Measuring the saved variables, a key a frame...")
    GuildOS.Compat.After(0, step)
end

-- /gos debug mem rate (memory audit, third pass: memoria.md): how fast Guild OS allocates, as the client counts it,
-- over RATE_SECONDS without forcing a collection. Read once a second; a reading lower than the last is the
-- collector's work, so only the rises add up: the rate is a floor (what a collection freed inside a second is
-- not seen). /gos debug mem forces a collection, which is not what the incremental collector does in play.
-- The same window also says where it went, by file (Core/MemWho.lua, issue #501): the RATE_SHOWN largest here,
-- every one up to MemWho.SHOWN with /gos debug mem who (`full`).
local RATE_SECONDS = 10
local RATE_SHOWN = 8
function GuildOS:PrintMemoryRate(seconds, full)
    seconds = seconds or RATE_SECONDS
    local Compat = GuildOS.Compat
    local first = Compat.AddonMemoryKB(GuildOS.ADDON_NAME or "GuildOS")
    if not first then
        GuildOS:Print(L["The game does not report addon memory on this client."])
    end
    if self._memRate then
        GuildOS:Print(L["Already measuring; the result comes in a few seconds."])
        return
    end
    local st = { last = first, grown = 0, n = 0, t0 = GetTime() }
    self._memRate = st
    local W = GuildOS.MemWho
    if W then W:Start() end
    GuildOS:Print(string.format(L["Measuring GuildOS's allocation for %d seconds, without a garbage collection..."], seconds))
    local ticker = Compat.NewTicker(1, function()
        local kb = first and Compat.AddonMemoryKB(GuildOS.ADDON_NAME or "GuildOS")
        if kb then
            if kb > st.last then st.grown = st.grown + (kb - st.last) end
            st.last = kb
        end
        st.n = st.n + 1
        if st.n < seconds then return end
        self._memRate = nil
        local open = W and W:Stop() or math.max(1, GetTime() - st.t0)
        local rate = first and st.grown / math.max(1, GetTime() - st.t0) or nil
        if rate then
            GuildOS:Print(string.format(L["GuildOS allocated about %.1f KB/s (%.1f MB a minute) over %d s; it holds %.1f MB now."],
                rate, rate * 60 / 1024, seconds, st.last / 1024))
        end
        if W then W:Report(open, rate, function(text) GuildOS:Print(text) end, not full and RATE_SHOWN or nil) end
    end, seconds)
    -- No timer (off the game): nothing would ever close the window.
    if not ticker then
        self._memRate = nil
        if W then W:Stop() end
    end
end

-- /gos debug mem, the compact stores (memoria.md): what each holds, about how many bytes the saved variables
-- spend on it, and per row, and how many rows an older version left in the old shape (converted at the next load).
function GuildOS:PrintCompactSizes(db)
    db = db or GuildOS.db or {}
    local KB = 1024
    -- Recipes: TBC Anniversary's lists; WoW: Forever and retail keep none (db.professions is the record).
    local lists, recipes = 0, 0
    for _, profs in pairs(type(db.recipeIds) == "table" and db.recipeIds or {}) do
        for _, list in pairs(type(profs) == "table" and profs or {}) do
            if type(list) == "table" then
                lists = lists + 1
                recipes = recipes + math.floor(#list / 2)
            end
        end
    end
    local rBytes = GuildOS.EstimateBytes(db.recipeIds)
    GuildOS:Print(string.format(L["Recipes (compact): %d lists, %d recipes, about %.1f KB (%.0f bytes a recipe); %d lists in the old shape."],
        lists, recipes, rBytes / KB, recipes > 0 and rBytes / recipes or 0, countOf(db.recipes)))
    -- Gear: one string per slot.
    local rows, old, gBytes = 0, 0, 0
    for _, row in pairs(type(db.members) == "table" and db.members or {}) do
        if type(row) == "table" then
            if type(row.gc) == "table" then
                rows = rows + 1
                gBytes = gBytes + GuildOS.EstimateBytes(row.gc)
            end
            if type(row.gear) == "table" then old = old + 1 end
        end
    end
    local mBytes = GuildOS.EstimateBytes(db.members)
    GuildOS:Print(string.format(L["Members: about %.1f KB (%.0f bytes a row); gear compact on %d rows (%.0f bytes a row), %d rows in the old shape."],
        mBytes / KB, countOf(db.members) > 0 and mBytes / countOf(db.members) or 0, rows, rows > 0 and gBytes / rows or 0, old))
    -- The member history: keys against its ceiling.
    local MH = GuildOS.MemberHistory
    local hBytes = GuildOS.EstimateBytes(db.memberHistory)
    local hKeys = countOf(db.memberHistory)
    GuildOS:Print(string.format(L["Member history: %d of %d keys, about %.1f KB (%.0f bytes a key)."],
        hKeys, MH and MH.MAX_KEYS or 0, hBytes / KB, hKeys > 0 and hBytes / hKeys or 0))
end

local function helpHeader(text)
    GuildOS:Print(HELP_HEADER_COLOR .. text .. "|r")
end

local function helpLine(verb, desc)
    GuildOS:Print("  " .. HELP_CMD_COLOR .. verb .. "|r  " .. desc)
end

-- A short list (audit B22): every tab opens with /gos open, and the window holds the rest. The other
-- verbs still work; the diagnostics are under /gos debug.
local function printHelp()
    GuildOS:Print(HELP_CMD_COLOR .. L["GuildOS commands (/gos or /guildos):"] .. "|r")

    helpHeader(L["General"])
    helpLine("/gos",             L["Open GuildOS"])
    helpLine("/gos open <feature>", L["Open a tab (roster, raids, loot, guild...)"])
    helpLine("/gos find <text>", L["Search members by name, class, level or note"])
    helpLine("/gos sync",        L["Force a full data sync"])
    helpLine("/gos tour [member | officer | gm]", L["Take a guided tour of the window"])
    helpLine("/gos whatsnew",    L["What's new in this version"])
    helpLine("/gos popups",      L["List or turn off the join, leave and alt popups"])
    if GuildOS.GuildMap then helpLine("/gos map", L["Open the live guild map"]) end
    helpLine("/gos craft <item>",  L["Who can craft an item"])
    helpLine("/gos order <item>",  L["Ask the guild's crafters to make an item"])
    helpLine("/gos shop",          L["What your craft orders still need, to buy"])
    if GuildOS.Wanted then helpLine("/gos want <item> [count]", L["Ask your guildmates for an item"]) end
    if GuildOS.Tickets then helpLine("/gos ticket", L["Ask your officers a question, privately"]) end
    if GuildOS.Companion then helpLine("/gos web [on|off]", L["Copy your guild into the web companion"]) end

    helpHeader(L["Raid and loot"])
    if GuildOS.LootMaster then helpLine("/gos lm", L["Reopen the loot table, or the Master Loot status"]) end  -- not on retail (ADR-0026)
    if GuildOS.SoftResGame and GuildOS.ShowSoftResPicker then helpLine("/gos sr [open|close|post]", L["Pick your soft reserves, or host the raid's window"]) end
    if GuildOS.Points then helpLine("/gos points", L["Points and DKP window"]) end
    if GuildOS.Wishlist then helpLine("/gos wish", L["Open My Wishlist"]) end
    if GuildOS.TradeCouncil then   -- retail's loot council by trade (issue #185)
        helpLine("/gos offer [item]", L["Offer a tradeable item to the raid, or open the loot council"])
    end
    if GuildOS.ConsumableChecker then  -- Anniversary and retail, not Forever (ADR-0014, issue #187)
        helpLine("/gos cons",      L["Check raid consumables"])
    end
    if GuildOS.ScoreTip then helpLine("/gos score [name]", L["Your GuildOS Score, or a guildmate's"]) end
    helpLine("/gos specs",         L["Scan group talent specs"])
    helpLine("/gos export <what>", GuildOS.LootTracker and L["Export roster, attendance or loot"]
        or L["Export roster or attendance"])   -- the loot history is on retail too since issue #183
    if GuildOS.CompanionImport then helpLine("/gos roster", L["Bring the raid roster in from the website"]) end
    if GuildOS.RaidStart then   -- issue #400: the Iniciar raide button's next step
        helpLine("/gos raid start", L["Start the website's raid: invite and arrange, one step a click"])
    end

    -- These verbs are refused inside their own modules for non-officers, so
    -- showing them to a member would only advertise commands that do nothing.
    if GuildOS:IsOfficer() then
        helpHeader(L["Officers"])
        helpLine("/gos ban <name>",            L["Ban a player from invites"])
        helpLine("/gos unban <name>",          L["Lift a ban"])
        helpLine("/gos warn <name> [reason]",  L["Warn a member, with one click"])
        helpLine("/gos note <name> <text>",    L["Add an officer note"])
        if GuildOS.Points then
            helpLine("/gos points correct <ep|gp> <name> <amount>", L["Take back EP or GP given by mistake (EPGP)"])
        end
        if GuildOS.BulkActions then
            helpLine("/gos bulk [next | skip | retry | stop]",L["Promote, demote or remove by rules, one member per click"])
        end
        if GuildOS.ActionQueue then
            helpLine("/gos queue [next | clear | bind <key>]", L["The invites and whispers waiting for a key press"])
        end
    end

    helpHeader(L["Diagnostics"])
    helpLine("/gos debug [" .. table.concat(DEBUG_VERBS, " | ") .. "]", L["Toggle debug output, or run one diagnostic"])
end

----------------------------------------------------------------------
-- What a command and a button share (#142): every /gos command has a way in
-- from the interface too, and both call the one function here, so the button
-- does exactly what the command does.
----------------------------------------------------------------------
function GuildOS:CollectMyDataNow()
    if not GuildOS.DataCollector then return end
    GuildOS.DataCollector:CollectMyData()
    GuildOS:Print(L["Data collected."])
end

function GuildOS:MergeRaidSessions()
    if not GuildOS.RaidTracker then return end
    GuildOS:Print(L["Merging duplicate raid sessions\226\128\166"])
    if GuildOS.RaidTracker:MergeDuplicateSessions() == 0 then
        GuildOS:Print(L["|cffAAAAAA[GuildOS] No duplicates found.|r"])
    end
end

-- Data audit's Merge duplicate sessions: asked first, with how many it folds (issue #596). None: said, nothing asked.
-- `after` runs once they were merged (the panel's refresh).
function GuildOS:AskMergeRaidSessions(after)
    local RT = GuildOS.RaidTracker
    if not RT then return end
    local n = RT.CountDuplicateSessions and RT:CountDuplicateSessions() or 0
    if n == 0 then
        GuildOS:Print(L["|cffAAAAAA[GuildOS] No duplicates found.|r"])
        return
    end
    GuildOS.Dialogs["GUILDOS_MERGE_RAID_SESSIONS"] = GuildOS.Dialogs["GUILDOS_MERGE_RAID_SESSIONS"] or {
        text = L["Merge %d duplicate raid session(s)? Each joins the session it repeats, and this cannot be undone."],
        button1 = function(data) return string.format(L["Merge %d"], data and data.n or 0) end,
        button2 = L["Cancel"], danger = true,
        OnAccept = function(_, data)
            GuildOS:MergeRaidSessions()
            if data and data.after then data.after() end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    GuildOS:ShowDialog("GUILDOS_MERGE_RAID_SESSIONS", n, nil, { n = n, after = after })
end

-- Data audit's Zero the counters (/gos perf reset): asked first (issue #596). `after` runs once they were zeroed.
function GuildOS:AskZeroPerfCounters(after)
    if not GuildOS.Perf then return end
    GuildOS.Dialogs["GUILDOS_ZERO_PERF"] = GuildOS.Dialogs["GUILDOS_ZERO_PERF"] or {
        text = L["Zero this session's performance counters? What they measured so far is lost."],
        button1 = L["Zero the counters"], button2 = L["Cancel"], danger = true, irreversible = true,
        OnAccept = function(_, data)
            GuildOS.Perf:Reset()
            if data and data.after then data.after() end
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    GuildOS:ShowDialog("GUILDOS_ZERO_PERF", nil, nil, { after = after })
end

-- Start-up problems first: the ring below is capped and shared with runtime
-- errors, so it can already have lost them.
function GuildOS:ShowErrors()
    local startup = GuildOS:ListStartupProblems()
    local shown = {}
    if #startup > 0 then
        GuildOS:Print(string.format(L["%d start-up problem(s):"], #startup))
        for _, line in ipairs(startup) do
            shown[line] = true
            GuildOS:Print("|cffFF8800" .. line .. "|r")
        end
    end
    -- The ring also holds the start-up problems just listed; skip those.
    local ring, rest = (GuildOS.State and GuildOS.State.errors) or {}, {}
    for _, e in ipairs(ring) do
        if not shown[e.msg] then rest[#rest + 1] = e end
    end
    if #rest == 0 then
        if #startup == 0 then GuildOS:Print(L["No errors recorded this session."]) end
    else
        GuildOS:Print(string.format(L["%d recent error(s):"], #rest))
        for i = math.max(1, #rest - 9), #rest do
            GuildOS:Print("|cffFF4444" .. (rest[i].msg or "?") .. "|r")
        end
    end
end

-- Whether this client is the Master Looter, as one line.
function GuildOS:LootMasterStatus()
    if not GuildOS.LootMaster then return nil end
    return GuildOS.LootMaster:IsMasterLooter() and L["Loot Master mode active. Open loot to start."]
        or L["You are not the Master Looter."]
end

-- The string to paste into the web companion, in a popup; or why there is none.
function GuildOS:ShowWebString()
    local C = GuildOS.Companion
    if not C then return end
    if not C:IsEnabled() then
        GuildOS:Print(L["The web companion is off. Turn it on with /gos web on."])
        return
    end
    local text, countOrErr = C:Build()
    if text then
        GuildOS:ShowExportPopup(string.format(L["Web Companion (%d members)"], countOrErr), text)
    else
        GuildOS:Print(L["|cffFF4444Export failed:|r "] .. tostring(countOrErr))
    end
end

-- Every Guild OS record of this guild, gone, and the interface reloaded.
function GuildOS:EraseGuildData()
    if GuildOS.guildKey and GuildOSDB then GuildOSDB[GuildOS.guildKey] = nil end
    ReloadUI()
end

-- What the Erase dialog says: the exact database it erases (the one in use, by name and size), and, when an older
-- copy of this guild is also on the account (#460), that Merge in Settings is what joins the two, not this.
function GuildOS:EraseGuildDataText()
    local text = L["Erase all GuildOS data for this guild and reload the interface? This cannot be undone."]
    if not (self.guildKey and self.GuildDatabases) then return text end
    local current, copy
    for _, e in ipairs(self:GuildDatabases()) do
        if e.current then current = e elseif e.copy and not e.merged and not copy then copy = e end
    end
    if current then
        text = string.format(L["Erase %s, the GuildOS data in use (%s), and reload the interface? This cannot be undone."],
            self:GuildDBLabel(current), self.GuildDBSizeText(current.bytes))
    end
    if copy then
        text = text .. "\n\n" .. string.format(L["An older copy of this guild is also on this account: %s (%s). To keep both, use Merge in Settings › Data and support instead."],
            self:GuildDBLabel(copy), self.GuildDBSizeText(copy.bytes))
    end
    return text
end

-- /gos reset and Settings' Erase guild data: asked first, since it cannot be undone (audit C15).
function GuildOS:AskEraseGuildData()
    GuildOS.Dialogs["GUILDOS_ERASE_GUILD"] = GuildOS.Dialogs["GUILDOS_ERASE_GUILD"] or {
        text = "%s",
        button1 = L["Erase guild data"], button2 = L["Cancel"], danger = true,
        OnAccept = function() GuildOS:EraseGuildData() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    GuildOS:ShowDialog("GUILDOS_ERASE_GUILD", GuildOS:EraseGuildDataText())
end

-- The verbs of what retail does not have (ADR-0026): no Master Loot, and no soft reserves (softres.it
-- runs Classic raids only). Each module is absent, so its verb says so rather than doing nothing or
-- raising. The site's verbs (web, companion, roster) are retail's too since issue #182, equity since
-- issue #183, and points, dkp and wish since issue #185.
local RETAIL_ABSENT = { "^lm$", "^lm%s", "^lootmaster$", "^softres" }

local function absentHere(msg)
    if not GuildOS.Client.isRetail then return false end
    for _, pat in ipairs(RETAIL_ABSENT) do
        if msg:match(pat) then return true end
    end
    return false
end

-- The commands of two words whose second word is a keyword: lowercased with the verb (audit C16). Any other
-- second word is a name, an item or a note, and keeps its case.
local KEYWORD_PAIRS = {
    ["probe chat"] = true, ["probe channel"] = true, ["probe invite"] = true, ["perf reset"] = true, ["lm undo"] = true,
    ["lm announce"] = true, ["raid start"] = true, ["attune debug"] = true, ["attunements debug"] = true,
    ["attune dumpquests"] = true, ["record term"] = true, ["web on"] = true, ["web off"] = true,
    ["companion on"] = true, ["companion off"] = true, ["points correct"] = true, ["points info"] = true,
}

-- The verb in any case: "/gos Help" is "/gos help" (audit C16). After /gos debug, every word is a keyword.
local function normalize(text)
    local verb, rest = text:match("^(%S+)(.*)$")
    if not verb then return text end
    verb = verb:lower()
    if verb == "debug" then return verb .. rest:lower() end
    local gap, second, tail = rest:match("^(%s+)(%S+)(.*)$")
    if second and KEYWORD_PAIRS[verb .. " " .. second:lower()] then rest = gap .. second:lower() .. tail end
    return verb .. rest
end

-- The diagnostics' old verbs (audit B22), kept unlisted for one release: each is its /gos debug one.
local DEBUG_ALIAS = {
    scan = "scan", selftest = "selftest", errors = "errors", perf = "perf", ["perf reset"] = "perf reset",
    probe = "probe", ["probe chat"] = "probe chat", ["probe channel"] = "probe channel", ["probe invite"] = "probe invite", resscan = "resscan",
    mergeraids = "mergeraids", ["attune debug"] = "attune", ["attunements debug"] = "attune",
    ["attune dumpquests"] = "dumpquests",
}

local function handleCommand(msg)
    msg = normalize(strtrim(msg or ""))
    if DEBUG_ALIAS[msg] then msg = "debug " .. DEBUG_ALIAS[msg] end
    if absentHere(msg) then
        GuildOS:Print(L["Not available on this client."])
        return
    end
    -- Deliberately the first branch: "help", "?" and "commands" are exact
    -- literals, so this can never swallow another verb, and sitting at the top
    -- means no present or future prefix pattern below can ever swallow them.
    if msg == "help" or msg == "?" or msg == "commands" then
        printHelp()
    elseif msg == "tour" or msg:match("^tour%s") then
        -- The guided tours (specs/salao/onboarding.md): /gos tour [member | officer | gm].
        if GuildOS.Onboarding then GuildOS.Onboarding:Command("tour", msg:match("^tour%s+(%S+)")) end
    elseif msg == "whatsnew" or msg == "news" then
        if GuildOS.Onboarding then GuildOS.Onboarding:Command("whatsnew") end
    elseif msg == "debug scan" then
        GuildOS:CollectMyDataNow()
    elseif msg == "debug selftest" then
        if GuildOS.SelfTest then GuildOS.SelfTest:Run() end
    elseif msg == "myalts" then
        if GuildOS.AltAutoDetect then GuildOS.AltAutoDetect:PromptNow() end
    elseif msg == "popups" or msg:match("^popups%s") then
        -- /gos popups [join/leave/alt/all] [on/off]: this character's popup switches (#539), also in Settings.
        GuildOS:PopupsCommand(msg:match("^popups%s+(.-)%s*$"))
    elseif msg == "myalts reset" then
        -- The account's answers to the login prompt forgotten (#449): it may ask about each character again.
        if GuildOS.AltAutoDetect then GuildOS.AltAutoDetect:ResetAnswers() end
    elseif (msg == "lite show" or msg == "lite hide") and GuildOS.LiteGuildWindow then
        -- GuildOS Lite on the game's guild window (Lite/GuildWindow.lua): back, or hidden.
        GuildOS.LiteGuildWindow:SetMode(msg == "lite hide" and "hidden" or "min")
    elseif msg == "lite" then
        -- GuildOS Lite's status (issue #480): Lite's own report, or Lite's word that it rests beside the full addon.
        if GuildOS.LiteStatus then
            GuildOS:LiteStatus()
        elseif type(GuildOSLite_Status) == "function" then
            for _, line in ipairs(GuildOSLite_Status()) do GuildOS:Print(line) end
        else
            GuildOS:Print(L["GuildOS Lite is not enabled."])
        end
    elseif msg == "sync" then
        if GuildOS.CommSystem then
            GuildOS.CommSystem:FullSync()
        end
    elseif msg == "debug perf" then
        GuildOS.Perf:Print()
    elseif msg == "debug mem" then
        GuildOS:PrintMemoryReport()
    elseif msg == "debug mem rate" then
        GuildOS:PrintMemoryRate()
    elseif msg == "debug mem who" then
        GuildOS:PrintMemoryRate(nil, true)
    elseif msg == "debug svsize" then
        GuildOS:PrintSVSize()
    elseif msg == "debug spikes" or msg:match("^debug spikes%s") then
        -- The five slowest GuildOS calls this session (Core/Spikes.lua): on when typed, listed when typed again.
        if GuildOS.Spikes then GuildOS.Spikes:Command(msg:match("^debug spikes%s+(%S+)")) end
    elseif msg == "debug perf reset" then
        GuildOS.Perf:Reset()
        GuildOS:Print(L["Performance counters zeroed."])
    elseif msg == "points" or msg == "dkp" then
        if GuildOS.ShowPointsFrame then
            GuildOS:ShowPointsFrame()
        end
    elseif msg == "points info" then
        -- /gos points info: every pool here, its mode and settings (#724), for support.
        if GuildOS.Points and GuildOS.Points.InfoLines then
            for _, line in ipairs(GuildOS.Points:InfoLines()) do GuildOS:Print(line) end
        end
    elseif msg:match("^points correct") then
        -- /gos points correct <ep|gp> <name> <amount> [reason]: EPGP corrections (#511).
        local said = GuildOS.Points and GuildOS.Points:Command(msg:match("^points%s+(.*)$"))
        if said then GuildOS:Print(said) end
    elseif msg == "equity" or msg == "lootequity" then
        if GuildOS.LootEquity then
            GuildOS.LootEquity:PrintSummary(15)
        end
    elseif msg == "digest" then
        if GuildOS.Digest then
            GuildOS.Digest:Show()
        end
    elseif msg == "backup" or msg:match("^backup%s") then
        -- /gos backup [previous | forget]: the backup string, and the previous version's data kept at an upgrade.
        if GuildOS.Backup then GuildOS.Backup:Command(msg:match("^backup%s+(.-)%s*$")) end
    elseif msg == "restore" then
        if GuildOS.Backup then GuildOS.Backup:ShowRestore() end
    elseif msg == "bank" or msg:match("^bank%s") then
        -- /gos bank [sort [all] | stop | sync | need]: the guild bank (issue #380)
        if GuildOS.GuildBank then
            local a = {}
            for w in msg:gmatch("%S+") do a[#a + 1] = w end
            table.remove(a, 1)
            GuildOS.GuildBank:HandleCommand(a)
        end
    elseif msg == "rules" then
        -- /gos rules: the guild's rules, for any member (#407).
        if GuildOS.GuildRules then GuildOS.GuildRules:Show() end
    elseif msg == "bulletin" or msg == "board" then
        if GuildOS.Bulletin then GuildOS.Bulletin:Show() end
    elseif msg == "cta" or msg:match("^cta%s") then
        -- /gos cta: the panel. /gos cta <type> [message]: send it (issue #108).
        local rest = strtrim((msg:gsub("^cta%s*", "")))
        local kind = rest:match("^(%S+)")
        local CTA = GuildOS.CallToArms
        if not kind then
            GuildOS.UI:OpenWindow("guild", "cta")
        elseif CTA and CTA:Template(kind:lower()) then
            CTA:Send(kind:lower(), rest:match("^%S+%s+(.+)$"))
        else
            GuildOS:Print(L["Usage: /gos cta [worldboss|pvp|defend|event|rally] [message]"])
        end
    elseif msg == "family" and GuildOS.FamilyHealth and GuildOS.FamilyHealth:Shown() and GuildOS.UI:GetFeature("family") then
        -- /gos family alone opens the Family tab (ADR-0048); its words (status, join, gchat, send) stay below.
        GuildOS.UI:OpenWindow("family")
    elseif msg == "family" or msg:match("^family%s") then
        -- The guild family (site spec 127): its status, its channel again, the shared /g's switch.
        if GuildOS.Family then
            GuildOS.Family:HandleCommand(msg:match("^%a+%s+(.*)$") or "")
        end
    elseif msg == "ally" or msg:match("^ally%s") or msg == "alliance" or msg:match("^alliance%s") then
        -- The alliance: its status and the shared /g's switch; the pact's old verbs say where
        -- alliances live now (Modules/Alliance.lua).
        if GuildOS.Alliance then
            GuildOS.Alliance:HandleCommand(msg:match("^%a+%s+(.*)$") or "")
        end
    elseif msg == "analytics" or msg == "stats" then
        if GuildOS.GuildAnalytics then GuildOS.GuildAnalytics:Show() end
    elseif msg == "polls" or msg == "poll" then
        if GuildOS.Polls then GuildOS.Polls:Show() end
    elseif msg == "calendar" or msg == "cal" or msg == "events" then
        if GuildOS.ShowCalendar then GuildOS:ShowCalendar() end
    elseif msg == "search" or msg == "find" or msg:match("^find%s") then
        if GuildOS.Search then
            local q = strtrim((msg:gsub("^find%s*", "")))
            GuildOS.Search:Show(q ~= "search" and q or "")
        end
    elseif (msg == "order" or msg:match("^order%s")) and GuildOS.ShowCraftOrderDialog then
        -- /guildos order [item link or id] — a craft order (issue #389); no item opens the Orders tab.
        local arg = strtrim((msg:gsub("^order%s*", "")))
        local itemId = tonumber(arg:match("item:(%d+)")) or tonumber(arg:match("^(%d+)$"))
        if itemId then
            GuildOS:ShowCraftFor(itemId)
        else
            GuildOS.UI:OpenWindow("recipes", "mine")
        end
    elseif msg == "shop" and GuildOS.CraftShopping then
        -- /guildos shop — what the craft orders still need, to buy (issue #766).
        GuildOS.UI:OpenWindow("recipes", "shop")
    elseif (msg == "sr" or msg:match("^sr%s")) and GuildOS.SoftResGame and GuildOS.ShowSoftResPicker then
        -- /guildos sr [open|close|post] — soft reserves in the game (issue #544): no word opens the picker.
        local arg = strlower(strtrim((msg:gsub("^sr%s*", ""))))
        local G = GuildOS.SoftResGame
        if arg == "open" then
            GuildOS:ShowSoftResHost()
        elseif arg == "close" then
            if not G:Close() then GuildOS:Print(L["No soft reserve window is open in your raid."]) end
        elseif arg == "post" then
            local ok, why = G:PostToRaid()
            if not ok then GuildOS:Print(why) end
        else
            GuildOS:ShowSoftResPicker()
        end
    elseif msg == "ticket" and GuildOS.Tickets then
        -- /guildos ticket — Ask the officers (issue #700): Settings › Profile, where the ticket is written.
        GuildOS.UI:OpenWindow("settings", "profile")
    elseif (msg == "want" or msg:match("^want%s")) and GuildOS.Wanted then
        -- /guildos want [item link or id] [how many] [note] — ask the guild for an item (issue #678); no item
        -- opens the Wanted screen.
        local arg = strtrim((msg:gsub("^want%s*", "")))
        local itemId = tonumber(arg:match("item:(%d+)")) or tonumber(arg:match("^(%d+)"))
        if not itemId then
            if GuildOS.ShowWanted then GuildOS:ShowWanted() end
            return
        end
        local rest = arg:gsub("^.-|h|r", ""):gsub("^%d+", "", arg:match("item:") and 0 or 1)
        local n, note = rest:match("^%s*(%d+)%s*(.-)%s*$")
        if not n then note = strtrim(rest) end
        local w, why, added = GuildOS.Wanted:Post(itemId, tonumber(n) or 1, note)
        if not w then
            GuildOS:Print(why or L["The want could not be posted."])
        else
            GuildOS:Print(added and string.format(L["Added to your want for %s: %d in all."], GuildOS.Wanted.ItemText(w.item), w.n)
                or string.format(L["Your want for %s is posted to the guild."], GuildOS.Wanted.ItemText(w.item)))
        end
    elseif msg == "craft" or msg:match("^craft%s") then
        -- /guildos craft <item link or id> — who can craft this, the guild and the alliance.
        local arg = strtrim((msg:gsub("^craft%s*", "")))
        local itemId = tonumber(arg:match("item:(%d+)")) or tonumber(arg:match("^(%d+)$"))
        -- The Workshop's Search the realm (#449), on the item when one is given.
        if GuildOS.ShowCraftFinder and GuildOS:ShowCraftFinder(itemId) ~= false then
            return
        end
        if not itemId then
            GuildOS:Print(L["Usage: /guildos craft [item link or id]"])
        else
            local itemName = GuildOS.Compat.GetItemInfo(itemId) or ("item:" .. itemId)
            local seen = {}
            -- Guild crafters are already known locally (RecipeTracker sync).
            local guild = GuildOS.RecipeTracker and GuildOS.RecipeTracker:GetCraftersForItem(itemId)
            if guild and #guild > 0 then
                local names = {}
                for _, c in ipairs(guild) do
                    if not seen[c.playerName] then
                        seen[c.playerName] = true
                        names[#names + 1] = c.playerName .. (GuildOS.SelfFound and GuildOS.SelfFound:Is(c.playerKey)
                            and (" (" .. L["Self-Found"] .. ")") or "")
                    end
                end
                GuildOS:Print(string.format(L["Crafters for %s in guild: %s"], itemName, table.concat(names, ", ")))
            else
                GuildOS:Print(itemName .. ": " .. L["Nobody in the guild crafts this."])
            end
            -- Alliance: from guildos.me's directory (Alliance:FindCrafters), offline crafters included.
            if GuildOS.Alliance and GuildOS.Alliance:Get() then
                for _, c in ipairs(GuildOS.Alliance:FindCrafters(itemId)) do
                    if not seen[c.name] then
                        seen[c.name] = true
                        GuildOS:Print("   " .. string.format(L["%s of %s can craft %s (%s)"],
                            c.name, c.guild, itemName, L[c.prof or "?"])
                            .. (c.online and "" or " " .. L["(offline)"]))
                    end
                end
            end
        end
    elseif msg == "scout" or msg == "recruitscan" then
        -- Officer: /who-scan unguilded candidates, mass-whisper a template.
        if GuildOS.RecruitScanner then GuildOS.RecruitScanner:Show() end
    elseif msg == "lfg" then
        -- Anyone: guilds that are recruiting. The guild finder on Forever and retail, the site's list elsewhere.
        GuildOS:OpenGuildFinder()
    elseif msg == "map" or msg == "guildmap" then
        -- Anyone: the live guild map (world map pins and the list on it; issue #449).
        if GuildOS.ToggleGuildMap then GuildOS:ToggleGuildMap() end
    elseif msg == "score" or msg:match("^score%s") then
        -- Anyone, WoW: Forever: my GuildOS Score, or a guildmate's by name (issue #756).
        if GuildOS.ScoreTip then GuildOS.ScoreTip:Tell(msg:match("^score%s+(.-)%s*$"))
        else GuildOS:Print(L["The GuildOS Score is in the full GuildOS, on WoW: Forever."]) end
    elseif msg == "pug" then
        -- Anyone: classify the current party/raid against what GuildOS knows.
        if GuildOS.TogglePugInspector then GuildOS:TogglePugInspector() end
    elseif msg == "minimap" then
        if GuildOS.ToggleMinimapButton then
            local shown = GuildOS:ToggleMinimapButton()
            GuildOS:Print(shown and L["Minimap button shown."] or L["Minimap button hidden."])
        end
    elseif msg == "guildbutton" then
        -- Toggle whether the guild micro button / "J" opens Guild OS or Blizzard's
        -- guild UI. Lets people keep the modern guild UI and reach Guild OS elsewhere.
        local on = not GuildOS:IsGuildButtonHijacked()
        GuildOS:SetSetting("hijackGuildButton", on)
        GuildOS:Print(on and L["Guild button now opens GuildOS."]
            or L["Guild button now opens the Blizzard guild UI. Open GuildOS from the minimap button."])
    elseif msg == "debug" then
        GuildOS.Logger.debug = not GuildOS.Logger.debug
        GuildOS:Print(GuildOS.Logger.debug and L["Debug mode ON."] or L["Debug mode OFF."])
    elseif msg == "debug resscan" then
        -- Diagnostic: run the resistance scan (equipped + bags) and print the max
        -- wearable per school, so the tooltip-based read can be verified in-game.
        local r = GuildOS.Resistances and GuildOS.DataCollector and GuildOS.DataCollector:CollectResistances()
        if not GuildOS.Resistances then
            GuildOS:Print(L["Not available on this client."])   -- no resistance gear on retail (#184)
        elseif r then
            GuildOS:Print(string.format(
                "Resistances (max wearable) - Shadow %d | Nature %d | Frost %d | Fire %d | Arcane %d",
                r.shadow or 0, r.nature or 0, r.frost or 0, r.fire or 0, r.arcane or 0))
        else
            GuildOS:Print("Resistance scan unavailable.")
        end
    elseif msg == "debug errors" then
        GuildOS:ShowErrors()
    elseif msg == "style" or msg:match("^style%s") then
        -- The interface style (#122): list, switch, or show the Forever pieces side by side.
        local arg = strtrim((msg:gsub("^style%s*", ""))):lower()
        if not GuildOS.Style then
            -- GuildOS Lite (issue #480): the game's own look, no style to choose.
            GuildOS:Print(L["Not available on this client."])
        elseif arg == "" then
            GuildOS.Style:PrintList()
        elseif arg == "preview" then
            GuildOS.Style:ShowPreview()
        else
            GuildOS.Style:Apply(arg)
        end
    elseif msg == "debug probe" then
        -- Client facts for the WoW: Forever beta, into GuildOSDB.probe (ADR-0015).
        if GuildOS.Probe then GuildOS.Probe:Run() end
    elseif msg == "debug probe chat" then
        -- Whether chat from a timer gets through, measured (issue #75).
        if GuildOS.Probe then GuildOS.Probe:RunChat() end
    elseif msg == "debug probe invite" then
        -- What needs a key press here, measured without inviting anybody (#449, specs/salao/convites.md).
        if GuildOS.Probe then GuildOS.Probe:RunInvite() end
    elseif msg == "debug probe channel" then
        -- Whether an addon message may go through a created channel, measured (specs/071-o-recrutamento).
        if GuildOS.Probe then GuildOS.Probe:RunChannel() end
    elseif msg == "reset" then
        GuildOS:AskEraseGuildData()
    elseif msg == "welcome" or msg:match("^welcome%s") then
        -- /gos welcome why (and on, off, msg): the recruit command's welcome, one word shorter.
        local args = { "welcome" }
        for word in msg:gsub("^welcome%s*", ""):gmatch("%S+") do args[#args + 1] = word end
        if GuildOS.Recruitment then GuildOS.Recruitment:HandleCommand(args) end
    elseif msg == "recruit" or msg:match("^recruit%s") then
        local rest = msg:gsub("^recruit%s*", "")
        local args = {}
        for word in rest:gmatch("%S+") do
            table.insert(args, word)
        end
        if GuildOS.Recruitment then
            GuildOS.Recruitment:HandleCommand(args)
        end
    elseif msg == "consumables" or msg == "cons" then
        if GuildOS.ConsumableChecker then
            local results = GuildOS.ConsumableChecker:CheckRaid()
            if results then
                local missing = GuildOS.ConsumableChecker:GetMissingCount(results)
                GuildOS:Print(string.format(L["Consumable check done. %d players missing buffs."], missing))
                -- Retail: what the client could not read is said apart, never counted as missing (#187).
                local unknown = GuildOS.ConsumableChecker:GetUnknownCount(results)
                if unknown > 0 then
                    GuildOS:Print(string.format(L["%d could not be read (out of range, or hidden by the game)."], unknown))
                end
            end
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "consreport" then
        if GuildOS.ConsumableChecker then
            GuildOS.ConsumableChecker:ReportToChat("RAID")
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "trial" or msg:match("^trial%s") then
        -- The roster's key, so a guildmate on a connected realm is found as the roster menu finds
        -- them: the whole rest when it is somebody (two words on Forever), else the first word, as
        -- it always was (issue #177).
        local rest = strtrim((msg:gsub("^trial%s*", "")))
        local key = GuildOS:RosterKey(rest)
        local name = rest:match("^(%S+)")
        if not key and name then key = GuildOS:RosterKey(name) or GuildOS:GetPlayerKey(name) end
        if key and GuildOS.TrialTracker then
            GuildOS.TrialTracker:AddTrial(key)
        else
            GuildOS:Print(L["Usage: /guildos trial <PlayerName>"])
        end
    elseif msg == "note" or msg:match("^note%s") then
        local rest = msg:gsub("^note%s*", "")
        -- A Forever name is two words, and the note lands on the key the roster gives (issue #49).
        local target, noteText = GuildOS:SplitNameAndText(rest)
        if target and noteText and GuildOS.OfficerNotes then
            local key = GuildOS:RosterKey(target)
            -- Somebody off the roster still gets the note (the PUG inspector reads them), but
            -- the officer is told: "Lethaniel" on Forever is nobody's sheet.
            if GuildOS.OfficerNotes:AddNote(key or GuildOS:GetPlayerKey(target), noteText) then
                GuildOS:Print(key and (L["Note added for "] .. target)
                    or string.format(L["Note added for %s, who matches no single guild member: check the full name."], target))
            end
        else
            GuildOS:Print(L["Usage: /guildos note <PlayerName> <text>"])
        end
    elseif msg == "offer" or msg:match("^offer%s") then
        -- /gos offer [item link]: retail's loot council by trade (issue #185); the link keeps its case.
        local link = strtrim((msg:gsub("^offer%s*", "")))
        if not GuildOS.TradeCouncil then
            GuildOS:Print(L["Not available on this client."])
        elseif link == "" then
            GuildOS:ShowTradeCouncil()
        else
            GuildOS.TradeCouncil:Offer(link)
        end
    elseif msg == "lm undo" then
        -- /guildos lm undo - take the last award back (issue #294), as the Master Loot window's button
        if GuildOS.LootMaster then
            local award, why = GuildOS.LootMaster:UndoLastAward()
            GuildOS:Print(award and string.format(L["|cffFFD700Undone:|r %s"], award.link) or why)
        end
    elseif msg == "lm" or msg == "lootmaster" then
        -- The loot table closed with an item still to give comes back (Discord 1575506871723364392); else the status.
        local reopened = GuildOS.LootMaster and GuildOS.LootMaster.Reopen and GuildOS.LootMaster:Reopen()
        -- The table has nothing left, but items rolled later may still wait for their trade (issue #768).
        reopened = reopened or (GuildOS.LootMaster and GuildOS.LootMaster.ShowHandover and GuildOS.LootMaster:ShowHandover())
        local status = not reopened and GuildOS:LootMasterStatus()
        if status then GuildOS:Print(status) end
    elseif msg:match("^lm announce") then
        -- /guildos lm announce - manually announce item from target tooltip
        GuildOS:Print(L["Open loot window as Master Looter to announce items."])
    elseif msg == "web" or msg:match("^web%s") or msg == "companion" or msg:match("^companion%s") then
        -- /guildos web [on|off] - the string you paste into the web companion.
        local C = GuildOS.Companion
        local arg = C and msg:match("^%S+%s+(%S+)")
        if C and (arg == "on" or arg == "off") then
            C:SetEnabled(arg == "on")
            GuildOS:Print(arg == "on" and L["Web companion enabled."] or L["Web companion disabled."])
        else
            -- Whether a /reload sends the roster now, beside the text to paste.
            if C and C:IsEnabled() then
                GuildOS:Print(L["Web companion enabled."])
                C:SayState()
            end
            GuildOS:ShowWebString()
        end
    elseif msg == "roster" or msg:match("^roster%s") then
        -- /guildos roster [invite|groups|trim] — the roster the website planned: the raid of the window when
        -- there is one (issue #400), as the Web tab's buttons.
        local I = GuildOS.CompanionImport
        local sub = I and msg:match("^roster%s+(%S+)")
        if not I then
            GuildOS:Print(L["|cffFF4444Export failed:|r "] .. "CompanionImport")
        elseif sub == "invite" then
            local n, here, err, offline = I:InviteAll()
            if err then GuildOS:Print(err)
            else GuildOS:Print(string.format(L["Invited %d, already here %d."], n, here)) end
            local off = I.OfflineLine(offline)
            if off then GuildOS:Print(off) end
        elseif sub == "groups" then
            local moved, err = I:OrganizeGroups()
            if err then GuildOS:Print(err)
            else GuildOS:Print(string.format(L["Moved %d into their groups."], moved)) end
        elseif sub == "trim" then
            -- Out of the group whoever is not in the plan, after asking (issue #292).
            I:AskTrim()
        elseif sub == "plan" and GuildOS.RaidPlan then
            -- The night's notes, tasks and loot rules from the site (issue #296).
            GuildOS.RaidPlan:Show()
        else
            GuildOS:ShowImportPopup()
        end
    elseif msg == "raid start" then
        -- /guildos raid start — one step of the Iniciar raide button, as its click (issue #400): typed, it is a key
        -- press, which WoW: Forever lets an invite out of. On the raid near now (ButtonRaid: the site's, or one pasted
        -- by hand), never a kept raid days away; with none, it says no raid starts around this time. The line it
        -- prints starts with the raid's name.
        local I, RS = GuildOS.CompanionImport, GuildOS.RaidStart
        if I and RS then RS:Click(I:ButtonRaid(), true) end
    elseif msg == "exportatt" or msg == "exportattendance" then
        if GuildOS.RaidTracker then
            local json, err = GuildOS.RaidTracker:ExportForTMB()
            if json then
                GuildOS:ShowExportPopup(L["Attendance Export"], json)
            else
                GuildOS:Print(L["|cffFF4444Export failed:|r "] .. (err or L["unknown error"]))
            end
        end
    elseif msg == "export" or msg:match("^export%s") then
        -- /guildos export <roster|attendance|loot|readiness|standings|equity> [csv|tsv|discord]
        local rest = strtrim((msg:gsub("^export%s*", "")))
        local dataset, fmt = rest:match("^(%S*)%s*(%S*)$")
        dataset = (dataset and dataset ~= "") and dataset or "roster"
        fmt = (fmt and fmt ~= "") and fmt or "csv"
        local text, title = nil, nil
        if GuildOS.Exporter then
            text, title = GuildOS.Exporter:Build(dataset, fmt)
        end
        if text then
            GuildOS:ShowExportPopup(string.format("%s (%s)", title or L["Export"], fmt), text)
        elseif title == "absent" then
            GuildOS:Print(L["Not available on this client."])
        elseif title == "officer" then
            GuildOS:Print(L["|cffFF4444Officers only.|r"])
        elseif GuildOS.Exporter then
            GuildOS:Print(string.format(L["Usage: /guildos export <%s> [csv|tsv|discord]"], GuildOS.Exporter:Names()))
        end
    elseif msg == "wish" or msg:match("^wish%s") then
        -- Everybody's own list (#742): only the guild's lists and the priorities are the officers'.
        local rest = strtrim((msg:gsub("^wish%s*", "")))
        if rest == "" or rest == "list" then
            -- Show wishlist frame
            GuildOS:ShowWishlistFrame()
        elseif rest:match("^remove%s+") then
            local link = rest:match("^remove%s+(.+)$")
            local itemId = link and tonumber(link:match("item:(%d+)"))
            if itemId and GuildOS.Wishlist then
                GuildOS.Wishlist:RemoveFromWishlist(itemId)
            else
                GuildOS:Print(L["Usage: /guildos wish remove [itemlink]"])
            end
        else
            -- Treat remainder as an item link to add
            local itemId = tonumber(rest:match("item:(%d+)"))
            if itemId and GuildOS.Wishlist then
                GuildOS.Wishlist:AddToWishlist(itemId, rest, false)
            else
                GuildOS:Print(L["Usage: /guildos wish [itemlink] | /guildos wish remove [itemlink]"])
            end
        end
    elseif msg == "debug mergeraids" then
        GuildOS:MergeRaidSessions()
    elseif msg == "specs" then
        if GuildOS.SpecChecker then
            GuildOS.SpecChecker:ScanGroup()
        end
    elseif msg == "attune" or msg == "attunements" then
        -- Print attunement status for the logged-in character to chat.
        if GuildOS.AttunementTracker then
            local atts = GuildOS.AttunementTracker:ScanAttunements()
            GuildOS:Print(L["|cffFFD700Attunements:|r"])
            for _, att in ipairs(atts) do
                if not att.alwaysComplete then
                    local status
                    if att.complete then
                        status = L["|cff00FF00Done|r"]
                    elseif att.progress and att.progress > 0 then
                        status = format("|cffFFD700%d%%|r", math.floor(att.progress * 100))
                    elseif att.isKey then
                        status = L["|cffFF4444No key|r"]   -- a Forever key: held or not, no chain
                    else
                        status = L["|cffFF4444Not started|r"]
                    end
                    GuildOS:Print(format("  [%s] %s \226\128\148 %s", GuildOS.AttunementTracker.TierLabel(att), att.name, status))
                end
            end
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "debug attune" then
        -- Debug mode: prints per-quest IsQuestFlaggedCompleted results.
        if GuildOS.AttunementTracker then
            GuildOS:Print("|cffFFD700Attunement debug (per quest):|r")
            local AT = GuildOS.AttunementTracker
            for _, attDef in ipairs(AT.ATTUNEMENTS) do
                -- A chain per faction (Forever's Onyxia): the one this character walks.
                local chain = AT.ChainOf and AT.ChainOf(attDef, UnitFactionGroup and UnitFactionGroup("player")) or attDef
                if not attDef.alwaysComplete and chain.finalQuestId then
                    GuildOS:Print(format("|cffAAAAAA--- %s (final=%d) ---|r", attDef.name, chain.finalQuestId))
                    for _, q in ipairs(chain.quests) do
                        if q.ids then
                            local anyDone = false
                            for _, qid in ipairs(q.ids) do
                                if GuildOS.AttunementTracker:IsQuestComplete(qid) then anyDone = true end
                            end
                            local col = anyDone and "|cff00FF00" or "|cffFF4444"
                            local ids = table.concat(q.ids, "/")
                            GuildOS:Print(format("  %s[%s] %s (Aldor|Scryers)|r", col, ids, q.name))
                        else
                            local done = GuildOS.AttunementTracker:IsQuestComplete(q.id)
                            local col = done and "|cff00FF00" or "|cffFF4444"
                            GuildOS:Print(format("  %s[%d] %s|r", col, q.id, q.name))
                        end
                    end
                    if attDef.keyItemId then
                        local count = GuildOS.Compat.GetItemCount(attDef.keyItemId) or 0
                        local col = count > 0 and "|cff00FF00" or "|cffFF4444"
                        GuildOS:Print(format("  %sKey item %d: %d in bags|r", col, attDef.keyItemId, count))
                    end
                end
            end
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "debug dumpquests" and not GuildOS.AttunementTracker then
        GuildOS:Print(L["Not available on this client."])   -- TBC's attunement quests (issue #184)
    elseif msg == "debug dumpquests" then
        -- Dumps all completed quest IDs in the TBC attunement range.
        -- Covers T4/T5/T6 + some headroom for anniversary-specific hidden flags.
        GuildOS:Print("|cffFFD700Completed quests in range 9800-11500:|r")
        local found = 0
        for qid = 9800, 11500 do
            -- Compat, not the tracker: the tracker does not exist outside TBC Anniversary.
            if GuildOS.Compat.IsQuestComplete(qid) then
                -- Try to get the quest title (may be nil for hidden server-side quests)
                local title = GuildOS.Compat.QuestTitle(qid)
                if title and title ~= "" then
                    GuildOS:Print(format("  |cff00FF00[%d]|r %s", qid, title))
                else
                    GuildOS:Print(format("  |cff00FF00[%d]|r |cffAAAAAA(no title \226\128\148 hidden/anniversary quest)|r", qid))
                end
                found = found + 1
            end
        end
        if found == 0 then
            GuildOS:Print("|cffFF4444No completed quests found in that range.|r")
        else
            GuildOS:Print(format("|cffAAAAAA%d quests found. Run on main to compare IDs.|r", found))
        end
    elseif msg == "signup" or msg:match("^signup%s") then
        -- /gos signup <CoreName> [tank|healer|melee|ranged] [note]
        local rest     = strtrim((msg:gsub("^signup%s*", "")))
        local coreName = rest:match("^(%S+)")
        local note     = rest:match("^%S+%s+(.+)$") or ""
        -- A role word right after the core is the role (issue #94); one the class cannot play
        -- falls back to the class's own in BroadcastSignup.
        local word = note:match("^(%S+)")
        local role = word and GuildOS.CoreManager and GuildOS.CoreManager.ROLE_WORDS[word:lower()]
        if role then note = note:match("^%S+%s+(.+)$") or "" end
        if (not coreName or coreName == "") and GuildOS.ShowCoreSignupFrame then
            -- The window, as the Raids tab's button opens it: the way in at any width, and with the
            -- Raids tab switched off (#377).
            GuildOS:ShowCoreSignupFrame()
        elseif not coreName or coreName == "" then
            GuildOS:Print(L["Usage: /gos signup <CoreName> [tank|healer|melee|ranged] [note]"])
        elseif not GuildOS.CoreManager then
            GuildOS:Print(L["Core Manager not loaded."])
        elseif not GuildOS.CoreManager:Exists(coreName) then
            GuildOS:Print(string.format(L["Core \"%s\" not found."], coreName))
        else
            GuildOS.CoreManager:BroadcastSignup(coreName, note, role)
            GuildOS:Print(string.format(L["Sign-up sent for core: %s"], coreName))
        end
    elseif msg == "unsignup" or msg:match("^unsignup%s") then
        -- /gos unsignup <CoreName>  — withdraw your own application
        local coreName = strtrim((msg:gsub("^unsignup%s*", "")))
        if coreName == "" then
            GuildOS:Print(L["Usage: /gos unsignup <CoreName>"])
        elseif GuildOS.CoreManager then
            local playerKey = GuildOS:GetPlayerKey(GuildOS.Compat.PlayerName(), GetRealmName())
            GuildOS.CoreManager:DeclineSignup(playerKey, coreName)
            GuildOS:Print(string.format(L["Sign-up withdrawn from core: %s"], coreName))
        end
    elseif msg:match("^tempban%s") then
        -- /gos tempban <name> <days> [reason]  — officer-gated inside BanList:Add.
        local rest = strtrim((msg:gsub("^tempban%s+", "")))
        -- Forever's two-word names (issue #49): the name runs up to the days, the first all-digit
        -- word (a name never holds a digit).
        -- With a reason first: a reason that ends in a number must not swallow the name and the days.
        local name, days, reason = rest:match("^(.-)%s+(%d+)%s+(.*)$")
        if not name then name, days = rest:match("^(.-)%s+(%d+)$") end
        name = name and strtrim(name)
        if name == "" then name = nil end
        reason = reason or ""
        local numDays = days and tonumber(days)
        if name and numDays and numDays > 0 then
            if GuildOS.BanList and GuildOS.BanList:Add(name, reason, numDays * 86400) then
                GuildOS:Print(L["Temp-banned "] .. name .. " (" .. days .. L[" days)"])
            end
        else
            GuildOS:Print(L["Usage: /gos tempban <name> <days> [reason]"])
        end
    elseif msg:match("^ban%s") then
        -- /gos ban <name> [reason]  — officer-gated inside BanList:Add.
        local rest = strtrim((msg:gsub("^ban%s+", "")))
        -- "<name>: <reason>" says where the name ends (a two-word Forever name not on the roster: an
        -- ex-member, an applicant). Else a whole two-word name on the roster, as /gos warn reads it (#49).
        local name, reason = rest:match("^([^:]-)%s*:%s*(.*)$")
        if name then
            name = strtrim(name)
            if name == "" then name = nil end
        else
            name, reason = GuildOS:SplitNameAndText(rest)
            if not name and rest ~= "" then name, reason = rest, "" end
            -- A surname client and a first word alone: say how to ban a two-word name.
            if name and reason and reason ~= "" and GuildOS.Client.has.surnames and not name:find(" ", 1, true) then
                GuildOS:Print(string.format(L["Read as %s, reason \"%s\". For a two-word name: /gos ban First Last: reason"], name, reason))
            end
        end
        if name then
            if GuildOS.BanList and GuildOS.BanList:Add(name, reason) then
                GuildOS:Print(L["Banned "] .. name)
            end
        else
            GuildOS:Print(L["Usage: /gos ban <name> [reason]"])
        end
    elseif msg:match("^unban%s") then
        -- /gos unban <name>  — officer-gated inside BanList:Remove.
        local name = strtrim((msg:gsub("^unban%s+", "")))
        if name ~= "" and GuildOS.BanList and GuildOS.BanList:Remove(name) then
            GuildOS:Print(L["Unbanned "] .. name)
        elseif name ~= "" and GuildOS.BanList and GuildOS:IsOfficer() then
            GuildOS:Print(string.format(L["No ban to lift for %s."], name))   -- nothing stood there (#184)
        end
    elseif msg:match("^warn%s") then
        -- /gos warn <name> [reason]  — the Warn window (#403), officers only.
        local name, rest = GuildOS:SplitNameAndText(strtrim((msg:gsub("^warn%s+", ""))))
        name = name or strtrim((msg:gsub("^warn%s+", "")))
        local key = GuildOS:RosterKey(name)
        if not GuildOS:IsOfficer() then
            GuildOS:Print(L["|cffFF4444Officers only.|r"])
        elseif not key then
            GuildOS:Print(string.format(L["%s is not on the guild roster."], name))
        else
            local _, shown = GuildOS:RosterKey(name)
            GuildOS:ShowWarnDialog(key, shown, { reason = rest and strtrim(rest):lower() or nil })
        end
    elseif msg:match("^record%s+term%s") then
        -- /gos record term <days>  — the guild's term for warnings (#402), officers only.
        local days = strtrim((msg:gsub("^record%s+term%s+", "")))
        local ok, why = false, "range"
        if GuildOS.Discipline then ok, why = GuildOS.Discipline:SetTerm(days) end
        if ok then
            GuildOS:Print(string.format(L["Warnings now count for %d days."], GuildOS.Discipline:GetTerm()))
        elseif why == "officer" then
            GuildOS:Print(L["|cffFF4444Officers only.|r"])
        else
            GuildOS:Print(L["Usage: /gos record term <1-365>"])
        end
    elseif msg:match("^record%s") then
        -- /gos record <name>  — a member's disciplinary record (#402), officers only.
        local name = strtrim((msg:gsub("^record%s+", "")))
        local D = GuildOS.Discipline
        if not (D and GuildOS:IsOfficer()) then
            GuildOS:Print(L["|cffFF4444Officers only.|r"])
        elseif name == "" then
            GuildOS:Print(L["Usage: /gos record <name>"])
        else
            local key = GuildOS:RosterKey(name) or GuildOS:GetPlayerKey(name)
            local now, term = GetServerTime(), D:GetTerm()
            local record = D:Record(key)
            GuildOS:Print(string.format(L["%s: step %d, %d warning(s)."], name, D.Step(record, term, now), #record))
            for i = 1, math.min(5, #record) do
                local w = record[i]
                local state = w.revokedAt and L["revoked"] or (D.Active(w, term, now) and L["standing"] or L["lapsed"])
                GuildOS:Print(string.format("  %s  %s  %s (%s)", GuildOS:DateText(w.at or 0), D.ReasonText(w.reason), state, w.by or "?"))
            end
        end
    elseif msg == "bulk" or msg:match("^bulk%s") then
        -- /gos bulk [next | skip | stop] — Leadership > Bulk actions (#420). A typed command is addon code, which may
        -- not run the game's protected rank commands: `next` says who is next; the Next button or a
        -- /click GuildOSBulkNext macro acts.
        if GuildOS.BulkActions then
            GuildOS.BulkActions:Command((msg:gsub("^bulk%s*", "")))
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "queue" or msg:match("^queue%s") then
        -- /gos queue [next | clear | bind <key>]: the officer action queue (#449). The Enter is a key press.
        if GuildOS.ActionQueue then
            GuildOS.ActionQueue:Command((msg:gsub("^queue%s*", "")))
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "altgroup" or msg:match("^altgroup%s") then
        -- /gos altgroup <promote | demote> <name> [rank] (#424): a queue in Leadership > Bulk actions, one alt per click.
        if GuildOS.BulkActions then
            GuildOS.BulkActions:CommandGroup((msg:gsub("^altgroup%s*", "")))
        else
            GuildOS:Print(L["Not available on this client."])
        end
    elseif msg == "birthday" or msg:match("^birthday%s") or msg == "aniversario" or msg:match("^aniversario%s") then
        -- /gos birthday [DD/MM | off] (#428), Settings > Profile's Birthday; an officer adds a name first.
        if GuildOS.Birthdays then GuildOS.Birthdays:Command((msg:gsub("^%a+%s*", ""))) end
    elseif msg == "joindate" or msg:match("^joindate%s") then
        -- /gos joindate [<name> | all | import] (#429): Leadership > Notes and marks.
        if GuildOS.NoteDates then GuildOS.NoteDates:Command((msg:gsub("^joindate%s*", ""))) end
    elseif msg == "safe" or msg:match("^safe%s") then
        -- /gos safe [<name>] (#429): the safe list the bulk actions never remove or demote.
        if GuildOS.MemberMarks then GuildOS.MemberMarks:CommandSafe((msg:gsub("^safe%s*", ""))) end
    elseif msg == "nick" or msg:match("^nick%s") then
        -- /gos nick <name> [nickname] (#429): the officers' nickname, on the tooltip and in chat.
        if GuildOS.MemberMarks then GuildOS.MemberMarks:CommandNick((msg:gsub("^nick%s*", ""))) end
    elseif msg == "altlimit" or msg:match("^altlimit%s") then
        -- /gos altlimit N (#424): the groups with more than N alts, in chat.
        if GuildOS.AltSync then GuildOS.AltSync:CommandLimit((msg:gsub("^altlimit%s*", ""))) end
    elseif msg == "banlist" then
        GuildOS.UI:OpenWindow("management", "ban")
    elseif msg == "autoinvite" or msg:match("^autoinvite%s") or msg == "ai" or msg:match("^ai%s") then
        if GuildOS.Recruitment then
            local rest = strtrim((msg:gsub("^ai%s*", ""):gsub("^autoinvite%s*", "")))
            local a = {}
            for w in rest:gmatch("%S+") do a[#a + 1] = w end
            GuildOS.Recruitment:HandleAutoInviteCommand(a)
        end
    elseif msg == "mentions" or msg:match("^mentions%s") then
        if GuildOS.Mentions then
            local rest = strtrim((msg:gsub("^mentions%s*", "")))
            local a = {}
            for w in rest:gmatch("%S+") do a[#a + 1] = w end
            GuildOS.Mentions:HandleCommand(a)
        end
    elseif msg == "notecmd" or msg:match("^notecmd%s") then
        if GuildOS.NoteCommand then
            local rest = strtrim((msg:gsub("^notecmd%s*", "")))
            local a = {}; for w in rest:gmatch("%S+") do a[#a+1] = w end
            GuildOS.NoteCommand:HandleCommand(a)
        end
    elseif msg == "avail" or msg:match("^avail%s") then
        -- /gos avail [off | notify [on|off] | [tank|healer|dps|any] <text>]
        -- Anchored on "^avail%s" so it can never swallow a sibling verb.
        -- (/gos lfg is already the guild finder, hence "avail".)
        if GuildOS.LFGBoard then
            -- gsub returns (string, count); the extra parens drop the count so it
            -- cannot reach strtrim's optional "characters to trim" argument. The
            -- note here is free text, so "avail 10 man" must not lose its "1".
            local rest = strtrim((msg:gsub("^avail%s*", "")))
            local a = {}; for w in rest:gmatch("%S+") do a[#a+1] = w end
            GuildOS.LFGBoard:HandleCommand(a, rest)
        end
    elseif msg == "open" or msg:match("^open%s") then
        -- /gos open <feature> [sub] — one uniform way to open any feature
        -- tab. A dedicated verb rather than a bare-id fallback: several
        -- feature ids (roster, trials, dkp, alliance) are already verbs
        -- above, and "^trial" would even prefix-match "trials" and eat the
        -- "s" as a player name. "open" itself is not a prefix of, nor
        -- prefixed by, any other verb in this chain.
        local id  = msg:match("^open%s+(%S+)")
        local sub = msg:match("^open%s+%S+%s+(%S+)")
        local def = id and GuildOS.UI and GuildOS.UI.GetFeature and GuildOS.UI:GetFeature(id)
        if def and (def.tab or def.opens) then
            GuildOS.UI:OpenWindow(id, sub)
        else
            GuildOS:Print(L["Usage: /gos open <feature>. Try /gos open roster."])
        end
    else
        -- A bare /gos is the documented way to open the window. An unknown verb opens nothing and points
        -- at the listing (audit C16): a typo used to open the roster.
        local verb = string.match(msg, "%S+")   -- the first word: not a verb of the router (tools/commands-in-ui.lua)
        if verb and DEBUG_ALIAS[verb] then
            -- A diagnostic's old verb with words its alias does not know (/gos probe nonsense): where it lives now.
            GuildOS:Print(string.format(L["Moved: %s"], "|cffFFD700/gos debug " .. (verb == "probe"
                and "probe [chat | channel | invite]" or verb) .. "|r"))
        elseif msg ~= "" then
            GuildOS:Print(string.format(L["Unknown command. Type %s for the list."], "|cffFFD700/gos help|r"))
        else
            GuildOS:ToggleRoster()
        end
    end
end

-- A command that raises says so in the chat (2.9.5): the error and where it came from, a few lines of the stack,
-- also kept in the session's errors (/gos debug errors). The client's own error frame may be off, and a command
-- that printed nothing was all a report had to go on.
local TRACE_LINES = 4
function GuildOS:ReportCommandError(msg, err, trace)
    local text = tostring(err)
    GuildOS:RecordError("/gos " .. tostring(msg) .. ": " .. text)   -- which prints it itself in debug mode
    if not GuildOS.Logger.debug then GuildOS:Print("|cffFF4444[error]|r /gos " .. tostring(msg) .. ": " .. text) end
    local n = 0
    for line in tostring(trace or ""):gmatch("[^\n]+") do
        line = strtrim(line)
        if line ~= "" and not line:find("^stack traceback") and not line:find("xpcall", 1, true) then
            n = n + 1
            GuildOS:Print("|cff888888  " .. line .. "|r")
            if n >= TRACE_LINES then break end
        end
    end
end

local function guardedCommand(msg)
    local trace
    local ok, err = xpcall(function() return handleCommand(msg) end, function(e)
        trace = debugstack and debugstack(2, TRACE_LINES + 2, 0)
        if (trace == nil or trace == "") and debug and debug.traceback then trace = debug.traceback("", 2) end
        return e
    end)
    if not ok then
        GuildOS:ReportCommandError(msg, err, trace)
        -- And to the client's error handler, so BugSack or Swatter users see it there too.
        local handler = type(geterrorhandler) == "function" and geterrorhandler()
        if type(handler) == "function" then pcall(handler, err) end
    end
end

-- Dispatch: /guildos and /gos (primary)
SlashCmdList["GUILDOS"] = guardedCommand

