----------------------------------------------------------------------
-- Guild OS — SoftRes System
-- Imports soft reservation data from softres.it; the reserves taken in the game are Modules/SoftResGame.lua (#544).
-- Supports the Gargul export format (base64 → zlib → JSON) and
-- softres.it's CSV, its columns found by their header (#652).
----------------------------------------------------------------------
-- Not on retail, which is personal loot only (ADR-0026): absent there, as TBC content is elsewhere.
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)
if GuildOS.Client.isRetail then return end

local SoftRes = {}
GuildOS.SoftRes = SoftRes

local L = GuildOS.L
local C = GuildOS.Colors

----------------------------------------------------------------------
-- Base64 decoder (standard RFC 4648, no external library needed)
----------------------------------------------------------------------
local _B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local _B64MAP = {}
for i = 0, 63 do _B64MAP[_B64:sub(i+1, i+1)] = i end

local function Base64Decode(str)
    str = str:gsub("[^%w+/=]", "")
    local out = {}
    for i = 1, #str, 4 do
        local b0 = _B64MAP[str:sub(i,   i  )] or 0
        local b1 = _B64MAP[str:sub(i+1, i+1)] or 0
        local b2 = _B64MAP[str:sub(i+2, i+2)] or 0
        local b3 = _B64MAP[str:sub(i+3, i+3)] or 0
        out[#out+1] = string.char(b0 * 4 + math.floor(b1 / 16))
        if str:sub(i+2, i+2) ~= "=" then
            out[#out+1] = string.char((b1 % 16) * 16 + math.floor(b2 / 4))
        end
        if str:sub(i+3, i+3) ~= "=" then
            out[#out+1] = string.char((b2 % 4) * 64 + b3)
        end
    end
    return table.concat(out)
end

-- The JSON decoder is Core/Utils.lua's (GuildOS.JsonDecode): the companion import needs it on
-- retail, where this module is absent (issue #182).
local JsonDecode = GuildOS.JsonDecode

----------------------------------------------------------------------
-- Initialize: ensure DB keys exist
----------------------------------------------------------------------
function SoftRes:Initialize()
    if not GuildOS.db then return end
    GuildOS.db.softRes = GuildOS.db.softRes or { items = {}, meta = {}, distributed = {} }
    self:HookTooltips()
end

----------------------------------------------------------------------
-- Import: auto-detect format (Gargul base64 or CSV) and load
----------------------------------------------------------------------
function SoftRes:Import(raw)
    if not raw or raw == "" then
        GuildOS:Print(L["SoftRes: no data to import."])
        return false
    end
    raw = raw:gsub("^%s+", ""):gsub("%s+$", "")

    -- A Gargul string is base64 and never holds a comma; anything with one is a CSV (Gargul's own rule).
    if raw:find(",", 1, true) then
        return self:ImportCSV(raw)
    end

    return self:ImportGargul(raw)
end

----------------------------------------------------------------------
-- Gargul export: base64 → zlib decompress → JSON
----------------------------------------------------------------------
function SoftRes:ImportGargul(raw)
    local compressed = Base64Decode(raw)
    if not compressed or #compressed == 0 then
        GuildOS:Print(L["SoftRes: could not base64-decode import string."])
        return false
    end

    local LibDeflate = LibStub and LibStub("GuildOS-LibDeflate", true)
    if not LibDeflate then
        GuildOS:Print(L["SoftRes: LibDeflate not available."])
        return false
    end

    local jsonStr = LibDeflate:DecompressZlib(compressed)
    if not jsonStr then
        GuildOS:Print(L["SoftRes: decompression failed. Make sure you copied the full Gargul export."])
        return false
    end

    local ok, data = pcall(JsonDecode, jsonStr)
    if not ok or type(data) ~= "table" then
        GuildOS:Print(L["SoftRes: failed to parse JSON. The import string may be corrupted."])
        return false
    end

    return self:LoadFromParsed(data, "gargul")
end

----------------------------------------------------------------------
-- CSV (#652). softres.it's export starts with a header row and its columns move: the API's
-- `Item,ItemId,From,Name,Class,Spec,Note,Plus,Date`, the export dialog's own names
-- (`Item Name,Item ID,From,Raider Name,Raider Class,Raider Spec,Raider Note,Extra Reserves,Date`, any of
-- them left out) and the old `ItemId,Name,Class,Note,Plus`. Columns are found by their name, as Gargul
-- does; a file with no header row is read as the old order. Values may be quoted ("a, b", "" for ").
----------------------------------------------------------------------
local CSV_COLUMNS = {
    itemid = "id", ["item id"] = "id",
    name = "name", ["raider name"] = "name",
    class = "class", ["raider class"] = "class",
    note = "note", ["raider note"] = "note",
    plus = "plus", ["extra reserves"] = "plus",
}
local LEGACY = { id = 1, name = 2, class = 3, note = 4, plus = 5 }

-- One CSV line as its fields: commas inside quotes kept, "" inside quotes read as one ".
local function SplitCSVLine(line)
    local out, field, quoted, i = {}, {}, false, 1
    while i <= #line do
        local ch = line:sub(i, i)
        if quoted then
            if ch == '"' and line:sub(i + 1, i + 1) == '"' then
                field[#field + 1] = '"'; i = i + 1
            elseif ch == '"' then
                quoted = false
            else
                field[#field + 1] = ch
            end
        elseif ch == '"' then
            quoted = true
        elseif ch == "," then
            out[#out + 1] = table.concat(field); field = {}
        else
            field[#field + 1] = ch
        end
        i = i + 1
    end
    out[#out + 1] = table.concat(field)
    return out
end

local function Trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- The header row's columns by what they hold, or nil when the row is not a header (no item id column).
local function HeaderOf(fields)
    local cols = {}
    for i, f in ipairs(fields) do
        local key = CSV_COLUMNS[strlower(Trim(f))]
        if key and not cols[key] then cols[key] = i end
    end
    return cols.id and cols or nil
end

function SoftRes:ImportCSV(raw)
    local items = {}
    local cols
    for line in (raw .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        if Trim(line) ~= "" then
            local fields = SplitCSVLine(line)
            if not cols then
                cols = HeaderOf(fields)
                if not cols then cols = LEGACY end   -- no header: the old order, and this line is a reserve
            end
            local itemId = tonumber(Trim(fields[cols.id]))
            local name = cols.name and Trim(fields[cols.name]) or ""
            if itemId and itemId > 0 and name ~= "" then
                items[itemId] = items[itemId] or {}
                table.insert(items[itemId], {
                    name     = name,
                    class    = cols.class and Trim(fields[cols.class]) or "",
                    note     = cols.note and Trim(fields[cols.note]) or "",
                    plusOnes = math.max(0, math.floor(tonumber(cols.plus and Trim(fields[cols.plus]) or "") or 0)),
                })
            end
        end
    end
    if not next(items) then
        GuildOS:Print(L["SoftRes: no reserves found in the CSV. Export it from softres.it with the Item ID and Raider Name columns."])
        return false
    end
    return self:LoadItems(items, "csv", nil)
end

----------------------------------------------------------------------
-- Parse the decoded Gargul JSON structure
----------------------------------------------------------------------
function SoftRes:LoadFromParsed(data, source)
    local items = {}

    -- softreserves: each entry has a player name and a list of item IDs
    if type(data.softreserves) == "table" then
        for _, sr in ipairs(data.softreserves) do
            local name  = sr.name  or sr.Name  or ""
            local class = sr.class or sr.Class or ""
            local note  = sr.note  or ""
            local plus  = math.max(0, tonumber(sr.plusOnes) or 0)
            local list  = sr.Items or sr.items or {}
            if name ~= "" and type(list) == "table" then
                for _, rawId in ipairs(list) do
                    -- softres.it's Gargul export gives each reserve as { id = 12345, ... } (#652); a bare id still reads
                    local itemId = tonumber(type(rawId) == "table" and (rawId.id or rawId.Id) or rawId)
                    if itemId then
                        items[itemId] = items[itemId] or {}
                        table.insert(items[itemId], {
                            name     = name,
                            class    = class,
                            note     = note,
                            plusOnes = plus,
                        })
                    end
                end
            end
        end
    end

    -- hardreserves: item reserved for a specific player
    if type(data.hardreserves) == "table" then
        for _, hr in ipairs(data.hardreserves) do
            local itemId = tonumber(hr.id or hr.Id)
            local for_   = hr["for"] or ""
            if itemId and for_ ~= "" then
                items[itemId] = items[itemId] or {}
                table.insert(items[itemId], {
                    name     = for_,
                    class    = "",
                    note     = hr.note or "",
                    plusOnes = 0,
                    hard     = true,
                })
            end
        end
    end

    return self:LoadItems(items, source, data.metadata)
end

----------------------------------------------------------------------
-- Commit item table to DB and print a summary
----------------------------------------------------------------------
function SoftRes:LoadItems(items, source, meta)
    GuildOS.db.softRes = {
        items       = items,
        distributed = {},
        meta        = {
            importedAt   = GetServerTime(),   -- the server's clock, as the raid sessions it is read against (#433)
            raidStartsAt = meta and (meta.raidStartsAt or 0) or 0,
            source       = source or "unknown",
            listId       = meta and (meta.id or "") or "",
        },
    }

    -- Count unique items and players
    local itemCount, playerSeen = 0, {}
    for _, list in pairs(items) do
        itemCount = itemCount + 1
        for _, e in ipairs(list) do
            playerSeen[strlower(e.name or "")] = true
        end
    end
    local playerCount = 0
    for _ in pairs(playerSeen) do playerCount = playerCount + 1 end

    GuildOS:Print(string.format(L["SoftRes imported: %d items, %d reservations (%s)"],
        itemCount, playerCount, source))

    -- Notify UI to refresh if the SoftRes panel is visible
    if GuildOS.softResRefresh then GuildOS.softResRefresh() end

    return true
end

----------------------------------------------------------------------
-- Accessors
----------------------------------------------------------------------
function SoftRes:GetDB()
    return GuildOS.db and GuildOS.db.softRes
end

-- Whether the imported sheet still counts (audit B14): until its raid night is over, in the window the
-- site's sheets keep (LootRule.InWindow). Its night starts at the sheet's own raid time when it gave one,
-- else when it was imported; a night still to come counts too.
function SoftRes:SheetInForce(now)
    local db = self:GetDB()
    local meta = db and db.meta or {}
    local startsAt = tonumber(meta.raidStartsAt) or 0
    if startsAt <= 0 then startsAt = tonumber(meta.importedAt) or 0 end
    if startsAt <= 0 then return true end   -- a sheet from before the import was stamped: as before
    now = now or GetServerTime()
    local LR = GuildOS.LootRule
    return now < startsAt or (LR and LR.InWindow and LR.InWindow(startsAt, now)) or false
end

-- The reserves in force: the site's while its raid's night lasts (never copied into db.softRes), else
-- the imported sheet's while its own night lasts. Every reader goes through here.
-- The sheet under the game's reserves: the site's while its raid's night lasts, else the imported one's.
function SoftRes:BaseItems()
    local site = GuildOS.SiteLoot and GuildOS.SiteLoot:Reserves()
    if site then return site.items end
    local db = self:GetDB()
    if not (db and self:SheetInForce()) then return nil end
    return db.items
end

-- The base sheet with the reserves taken in the game on top (#544, Modules/SoftResGame.lua): a raider named twice
-- for one item is listed once. Kept until either side changes.
local merged = { base = nil, version = -1, items = nil }
function SoftRes:ActiveItems()
    local base = self:BaseItems()
    local G = GuildOS.SoftResGame
    local game = G and G:Items()
    if not game then return base end
    if merged.base == base and merged.version == G:Version() and merged.items then return merged.items end
    local out = {}
    for id, list in pairs(base or {}) do
        local copy = {}
        for i, e in ipairs(list) do copy[i] = e end
        out[id] = copy
    end
    for id, list in pairs(game) do
        out[id] = out[id] or {}
        for _, e in ipairs(list) do
            local dup = false
            for _, o in ipairs(out[id]) do
                if G.SameRaider(o.name, e.name) then dup = true; break end
            end
            if not dup then table.insert(out[id], e) end
        end
    end
    merged.base, merged.version, merged.items = base, G:Version(), out
    return out
end

-- Raw list of reservers for an item (all players, any status)
function SoftRes:GetReserves(itemId)
    local items = self:ActiveItems()
    return (items and items[itemId]) or {}
end

-- A sheet the site hides from the raiders (R8): the roll and the loot master's window still use it.
function SoftRes:Hidden()
    local site = GuildOS.SiteLoot and GuildOS.SiteLoot:Reserves()
    return site ~= nil and site.hidden == true
end

-- Who reads the other players' reserves: everybody unless the site hides the sheet (R8), and then the
-- master looter and the officers. Tooltips and the tab go through here; a RAID-chat line never reveals a
-- hidden sheet at all (it asks Hidden).
function SoftRes:OthersVisible()
    if not self:Hidden() then return true end
    local lm = GuildOS.LootMaster
    return (GuildOS.IsOfficer and GuildOS:IsOfficer() or lm and lm:IsMasterLooter()) and true or false
end

-- `list` cut to the player's own reserves when the others' are not theirs to read, whole otherwise.
function SoftRes:OwnOnly(list)
    if self:OthersVisible() then return list end
    local me = strlower(GuildOS.Compat.PlayerName() or "")
    local out = {}
    for _, e in ipairs(list) do
        if strlower(e.name or "") == me then out[#out + 1] = e end
    end
    return out
end

-- Returns reservers enriched with an inRaid flag, in-raid players first
function SoftRes:GetReservesForDisplay(itemId)
    local list = self:GetReserves(itemId)
    if #list == 0 then return {} end

    -- On WoW: Forever by the whole name (GroupNameMap).
    local inRaid, wholes = GuildOS:GroupNameMap("raid", GetNumGroupMembers and GetNumGroupMembers() or 0)
    -- Solo / test: treat the local player as "in raid"
    local me = GuildOS.Compat.PlayerName()
    if me then inRaid[strlower(me)] = true end

    local out = {}
    for _, e in ipairs(list) do
        out[#out+1] = {
            name     = wholes[strlower(e.name or "")] or e.name,   -- the raider's whole name (GroupNameMap)
            class    = e.class,
            note     = e.note,
            plusOnes = e.plusOnes,
            hard     = e.hard,
            inRaid   = inRaid[strlower(e.name or "")] or false,
        }
    end
    table.sort(out, function(a, b)
        if a.inRaid ~= b.inRaid then return a.inRaid end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

-- Only in-raid soft reservers for an item
function SoftRes:GetInRaidReserves(itemId)
    local out = {}
    for _, e in ipairs(self:GetReservesForDisplay(itemId)) do
        if e.inRaid then out[#out+1] = e end
    end
    return out
end

-- All items that have at least one reservation, sorted by itemId
function SoftRes:GetAllItems()
    local items = self:ActiveItems()
    if not items then return {} end
    local out = {}
    for itemId, list in pairs(items) do
        out[#out+1] = { itemId = itemId, count = #list }
    end
    table.sort(out, function(a, b) return a.itemId < b.itemId end)
    return out
end

-- Mark an item as distributed to a player (so the UI can flag it)
function SoftRes:MarkDistributed(itemId, playerName)
    local db = self:GetDB()
    if not db then return end
    db.distributed = db.distributed or {}
    db.distributed[itemId] = db.distributed[itemId] or {}
    db.distributed[itemId][strlower(playerName)] = true
end

function SoftRes:IsDistributed(itemId, playerName)
    local db = self:GetDB()
    if not db or not db.distributed then return false end
    return db.distributed[itemId] and db.distributed[itemId][strlower(playerName or "")]
end

function SoftRes:Clear()
    if GuildOS.db then
        GuildOS.db.softRes = { items = {}, meta = {}, distributed = {} }
        -- This client's copy of the game's reserves too, unless a window is open (#544): its host sends it again.
        local G = GuildOS.SoftResGame
        if G and not G:IsOpen() then GuildOS.db.softResGame = nil; G._Changed() end
    end
    GuildOS:Print(L["SoftRes data cleared."])
    if GuildOS.softResRefresh then GuildOS.softResRefresh() end
end

----------------------------------------------------------------------
-- Tooltip: show soft reservers when hovering an item
----------------------------------------------------------------------
function SoftRes:HookTooltips()
    GuildOS.Compat.HookTooltip(GameTooltip, "OnTooltipSetItem", function(tt)
        if not GuildOS:ShowsItemTooltipInfo(tt) then return end
        local _, link = GuildOS.Compat.TooltipItem(tt)
        if not link then return end
        local itemId = tonumber(link:match("item:(%d+)"))
        if not itemId then return end
        local reserves = SoftRes:OwnOnly(SoftRes:GetReservesForDisplay(itemId))
        if #reserves == 0 then return end

        tt:AddLine(" ")
        tt:AddLine(L["Soft Reserves:"], C.gold.r, C.gold.g, C.gold.b)
        for i, e in ipairs(reserves) do
            if i > 5 then
                tt:AddLine(string.format("  ... +%d %s", #reserves - 5, L["more"]),
                    0.55, 0.55, 0.55)
                break
            end
            local r, g, b = e.inRaid and 0.3 or 0.5, e.inRaid and 1.0 or 0.5, e.inRaid and 0.3 or 0.5
            local label = "  " .. (e.name or "?")
            if e.hard     then label = label .. " [HR]"            end
            if (e.plusOnes or 0) > 0 then label = label .. " (+" .. e.plusOnes .. ")" end
            if e.note and e.note ~= "" then label = label .. "  – " .. e.note end
            tt:AddLine(label, r, g, b)
        end
        tt:Show()
    end)
end
