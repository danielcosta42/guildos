----------------------------------------------------------------------
-- Guild OS - Export / Import
-- Turns guild datasets (roster, attendance, loot, readiness, DKP
-- standings) into CSV (spreadsheets), TSV, or a Discord-ready fenced
-- code block; and parses CSV/TSV back into rows for import.
-- Business logic only — UI calls ShowExportPopup with the result.
----------------------------------------------------------------------
local Exporter = {}
GuildOS.Exporter = Exporter
local Importer = {}
GuildOS.Importer = Importer

----------------------------------------------------------------------
-- Rendering
----------------------------------------------------------------------
local function csvCell(v)
    v = tostring(v == nil and "" or v)
    if v:find('[",\n]') then
        v = '"' .. v:gsub('"', '""') .. '"'
    end
    return v
end

local function joinRow(cells, sep, esc)
    local out = {}
    for i = 1, #cells do
        out[i] = esc and esc(cells[i]) or tostring(cells[i])
    end
    return table.concat(out, sep)
end

-- Render (headers, rows) in the requested format: "csv" | "tsv" | "discord".
local function render(headers, rows, format, title)
    format = format or "csv"
    if format == "discord" then
        -- Fenced code block with tab-separated columns pastes cleanly into Discord.
        local lines = {}
        if title then lines[#lines + 1] = "**" .. title .. "**" end
        lines[#lines + 1] = "```"
        lines[#lines + 1] = table.concat(headers, "\t")
        for _, r in ipairs(rows) do lines[#lines + 1] = joinRow(r, "\t") end
        lines[#lines + 1] = "```"
        return table.concat(lines, "\n")
    elseif format == "tsv" then
        local lines = { table.concat(headers, "\t") }
        for _, r in ipairs(rows) do lines[#lines + 1] = joinRow(r, "\t") end
        return table.concat(lines, "\n")
    end
    -- csv (default)
    local lines = { joinRow(headers, ",", csvCell) }
    for _, r in ipairs(rows) do lines[#lines + 1] = joinRow(r, ",", csvCell) end
    return table.concat(lines, "\n")
end

----------------------------------------------------------------------
-- Dataset builders → (headers, rows)
----------------------------------------------------------------------
-- The roster: attunements only where the game has them (TBC, ADR-0014; issue #184). Then the roster maintenance's
-- columns (specs/salao/manutencao-roster.md): the main (for an alt), the join date and the days in the current rank
-- (the member history's, an officer's client; "~" before a date Guild OS only saw), the public note and, only for a
-- rank that reads officer notes, the officer note.
-- A note as one cell: no tabs or line breaks (the TSV and Discord formats split on them), a Secret Value as "".
local function noteCell(v)
    local RM = GuildOS.RosterMaint
    v = RM and RM.NoteText(v) or ((type(v) == "string") and v or "")
    return (v:gsub("[\t\r\n]+", " "))
end

function Exporter:RosterData()
    local AT = GuildOS.AttunementTracker
    local onotes = GuildOS.Compat.CanViewOfficerNote()
    local headers = AT and { "Name", "Class", "Level", "Rank", "iLvl", "Attendance%", "Attunements", "LastSeen" }
        or { "Name", "Class", "Level", "Rank", "iLvl", "Attendance%", "LastSeen" }
    for _, h in ipairs({ "Main", "JoinDate", "DaysInRank", "PublicNote" }) do headers[#headers + 1] = h end
    if onotes then headers[#headers + 1] = "OfficerNote" end
    local GS = GuildOS.GearScore   -- WoW: Forever only (issue #756); last, so no other column moves
    if GS then headers[#headers + 1] = "GuildOSScore" end
    local MH, RM = GuildOS.MemberHistory, GuildOS.RosterMaint
    local links = GuildOS.db.altLinks or {}
    local now = GetServerTime()
    local rows = {}
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, rankName, _, level, _, _, note, onote, _, _, classFile = GetGuildRosterInfo(i)
        if name then
            local short = name:match("^([^-]+)") or name
            local realm = name:match("-(.+)$") or GetRealmName()
            local key = GuildOS:GetPlayerKey(short, realm)
            local d = GuildOS.db.members[key] or {}
            local att = GuildOS.RaidTracker and GuildOS.RaidTracker:GetAttendance25ManPercent(key) or 0
            local lastSeen = (d.lastUpdate and d.lastUpdate > 0) and date("%Y-%m-%d", d.lastUpdate) or ""
            local row = { short, classFile or "", level or 0, rankName or "", d.avgIlvl or 0, att }
            if AT then
                local attDone, attTotal = 0, #AT:GetGuildColumns()
                for _, a in ipairs(AT:GetEffectiveAttunements(key)) do
                    if a.complete and a.questsTotal and a.questsTotal > 0 then attDone = attDone + 1 end
                end
                row[#row + 1] = attDone .. "/" .. attTotal
            end
            row[#row + 1] = lastSeen
            local main = links[key]
            row[#row + 1] = main and (main:match("^([^-]+)") or main) or ""
            local joinAt, est
            if MH then joinAt, est = MH:JoinedAt(key) end
            row[#row + 1] = joinAt and ((est and "~" or "") .. date("%Y-%m-%d", joinAt)) or ""
            local inRank = RM and RM:RankDays(key, now)
            row[#row + 1] = inRank or ""
            row[#row + 1] = noteCell(note)
            if onotes then row[#row + 1] = noteCell(onote) end
            if GS then
                local said = GS:Of(d, classFile, level)
                row[#row + 1] = said and said.score or ""
            end
            rows[#rows + 1] = row
        end
    end
    return headers, rows
end

function Exporter:AttendanceData()
    local headers = { "Name", "Class", "Attendance25%", "MissedStreak" }
    local rows = {}
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
        if name then
            local short = name:match("^([^-]+)") or name
            local realm = name:match("-(.+)$") or GetRealmName()
            local key = GuildOS:GetPlayerKey(short, realm)
            local att, streak = 0, 0
            if GuildOS.RaidTracker then
                local core = GuildOS.RaidTracker:GetPlayerGroup(key, "raids25")   -- one core for both (#134)
                att = GuildOS.RaidTracker:GetAttendance25ManPercent(key, core) or 0
                streak = GuildOS.RaidTracker:GetMissedStreak(key, core, 99) or 0
            end
            rows[#rows + 1] = { short, classFile or "", att, streak }
        end
    end
    return headers, rows
end

function Exporter:LootData()
    local headers = { "Date", "Item", "Player", "Raid" }
    local rows = {}
    for _, e in ipairs(GuildOS.db.lootHistory or {}) do
        local itemName = (e.itemLink and GuildOS.Compat.GetItemInfo(e.itemLink)) or e.itemName or "?"
        local dateStr = e.timestamp and date("%Y-%m-%d %H:%M", e.timestamp) or ""
        rows[#rows + 1] = { dateStr, itemName, e.player or "?", e.raid or "" }
    end
    return headers, rows
end

-- Readiness: the attunement and consumables columns only where the game has them (TBC,
-- ADR-0014; issue #184).
function Exporter:ReadinessData()
    local hasAttune, hasCons = GuildOS.AttunementTracker ~= nil, GuildOS.ConsumableChecker ~= nil
    local headers = { "Name", "Status", "iLvl" }
    if hasAttune then headers[#headers + 1] = "Attune" end
    headers[#headers + 1] = "MissingEnchants"
    if hasCons then headers[#headers + 1] = "MissingConsumes" end
    local rows = {}
    if GuildOS.Readiness then
        for _, r in ipairs(GuildOS.Readiness:GetReport()) do
            local row = { r.name, r.status, r.ilvl }
            if hasAttune then row[#row + 1] = (r.attTotal > 0) and (r.attDone .. "/" .. r.attTotal) or "" end
            row[#row + 1] = r.missEnch or 0
            if hasCons then row[#row + 1] = r.missCons == nil and "" or r.missCons end
            rows[#rows + 1] = row
        end
    end
    return headers, rows
end

function Exporter:StandingsData()
    -- DKP / EPGP standings. Works once the Points module exists; until
    -- then it simply exports an empty table with the right header.
    local headers = { "Name", "Points", "Earned", "Spent" }
    local rows = {}
    if GuildOS.Points and GuildOS.Points.GetStandings then
        for _, s in ipairs(GuildOS.Points:GetStandings()) do
            rows[#rows + 1] = { s.name, s.current or 0, s.earned or 0, s.spent or 0 }
        end
    end
    return headers, rows
end

function Exporter:EquityData()
    local headers = { "Player", "Items", "Epics", "Share%", "LastLoot" }
    local rows = {}
    if GuildOS.LootEquity then
        for _, r in ipairs(GuildOS.LootEquity:GetReport()) do
            rows[#rows + 1] = {
                r.name, r.total, r.epics, string.format("%.0f", r.share),
                r.last > 0 and date("%Y-%m-%d", r.last) or "",
            }
        end
    end
    return headers, rows
end

-- The guild's log (issue #425), oldest first: whatever this client's Roster Log holds (90 days, its own
-- cap). Action words as the log files them ("join", "kick", "level", ...), a rejoin as "rejoin".
function Exporter:LogData()
    local headers = { "Date", "Action", "Member", "Detail", "By" }
    local rows = {}
    local events = GuildOS.db.rosterLog and GuildOS.db.rosterLog.events or {}
    for _, e in ipairs(events) do
        local action = (e.action == "join" and e.rejoin) and "rejoin" or e.action
        rows[#rows + 1] = { e.timestamp and date("%Y-%m-%d %H:%M", e.timestamp) or "", action or "",
            e.target or "", e.detail ~= nil and tostring(e.detail) or "", e.author or "" }
    end
    return headers, rows
end

-- Former members (issue #425), the latest departure first: the first join GuildOS knows, the last
-- departure and how, the passages and the days in all. "Estimated" when a date is when GuildOS saw it.
function Exporter:FormerData()
    local headers = { "Name", "FirstJoined", "LastLeft", "How", "By", "Stints", "TotalDays", "Estimated" }
    local rows = {}
    local function day(ts) return ts and date("%Y-%m-%d", ts) or "" end
    for _, f in ipairs(GuildOS.MemberHistory and GuildOS.MemberHistory:Former() or {}) do
        local est = (f.first == nil or f.first.joinEst or f.last.leftEst) and "yes" or ""
        rows[#rows + 1] = { f.key, day(f.first and f.first.joinAt), day(f.last.leftAt), f.last.how or "",
            f.last.by or "", f.stints, f.days or "", est }
    end
    return headers, rows
end

-- `needs`: the module a dataset reads. Where it is absent (Points on retail, ADR-0026) the dataset is
-- too: the command says so and the chooser leaves its row out (issue #177). The loot history and its
-- equity are on retail since issue #183.
Exporter.DATASETS = {
    roster     = { fn = "RosterData",     title = "Roster" },
    attendance = { fn = "AttendanceData", title = "Attendance" },
    loot       = { fn = "LootData",       title = "Loot History", needs = "LootTracker" },
    readiness  = { fn = "ReadinessData",  title = "Readiness" },
    standings  = { fn = "StandingsData",  title = "DKP Standings", needs = "Points" },
    equity     = { fn = "EquityData",     title = "Loot Equity", needs = "LootEquity" },
    -- Officers only (issue #425): the log and who left are the officers' record.
    log        = { fn = "LogData",        title = "Guild Log", needs = "RosterLog", officer = true },
    former     = { fn = "FormerData",     title = "Former Members", needs = "MemberHistory", officer = true },
}
Exporter.ORDER = { "roster", "attendance", "loot", "readiness", "standings", "equity", "log", "former" }

-- Whether this client has the dataset: known, and its module present.
function Exporter:Has(dataset)
    local def = self.DATASETS[dataset]
    return def ~= nil and (not def.needs or GuildOS[def.needs] ~= nil)
end

-- The datasets this client has, in order, as the usage line lists them: "roster|attendance|...".
function Exporter:Names()
    local out = {}
    for _, key in ipairs(self.ORDER) do
        if self:Has(key) then out[#out + 1] = key end
    end
    return table.concat(out, "|")
end

-- Build an export string. Returns (text, title); nil for an unknown dataset, nil, "absent" for
-- one this client does not have, and nil, "officer" for an officers' one on a member's client.
function Exporter:Build(dataset, format)
    local def = self.DATASETS[dataset]
    if not def then return nil end
    if not self:Has(dataset) then return nil, "absent" end
    if def.officer and not GuildOS:IsOfficer() then return nil, "officer" end
    local headers, rows = self[def.fn](self)
    return render(headers, rows, format, def.title), def.title
end

----------------------------------------------------------------------
-- Import: parse CSV/TSV text back into rows keyed by header.
----------------------------------------------------------------------
local function splitCSV(line)
    local cells, cur, inQ = {}, {}, false
    local i, n = 1, #line
    while i <= n do
        local ch = line:sub(i, i)
        if inQ then
            if ch == '"' then
                if line:sub(i + 1, i + 1) == '"' then cur[#cur + 1] = '"'; i = i + 1
                else inQ = false end
            else
                cur[#cur + 1] = ch
            end
        else
            if ch == '"' then inQ = true
            elseif ch == ',' then cells[#cells + 1] = table.concat(cur); cur = {}
            else cur[#cur + 1] = ch end
        end
        i = i + 1
    end
    cells[#cells + 1] = table.concat(cur)
    return cells
end

local function splitTSV(line)
    local cells = {}
    for c in (line .. "\t"):gmatch("([^\t]*)\t") do cells[#cells + 1] = c end
    return cells
end

-- Returns { headers = {...}, rows = { { [header]=value, ... }, ... } } or nil.
function Importer:Parse(text)
    if not text or text == "" then return nil end
    local lines = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        if line:gsub("%s", "") ~= "" then lines[#lines + 1] = line end
    end
    if #lines == 0 then return nil end

    local split = lines[1]:find("\t") and splitTSV or splitCSV
    local headers = split(lines[1])
    for h = 1, #headers do headers[h] = strtrim(headers[h]) end

    local rows = {}
    for i = 2, #lines do
        local cells = split(lines[i])
        local row = {}
        for j = 1, #headers do row[headers[j]] = cells[j] and strtrim(cells[j]) or "" end
        rows[#rows + 1] = row
    end
    return { headers = headers, rows = rows }
end
