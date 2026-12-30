----------------------------------------------------------------------
-- Guild OS - The rooms (the Salão, specs/salao, #445)
-- The window's top bar holds a few rooms named from the game instead of one tab per feature: the
-- Salão, Groups, Raids, Members, Loot, Workshop, Chronicle and, for officers, the Officers' Room. Settings
-- and Web are reached from the title bar's gear. A room is only a list of entries; an entry opens a
-- feature's panel as today, on one of its sub-tabs when it names one. The feature registry
-- (UI/Features.lua) is untouched: /gos open, the minimap menu and Settings keep reading it.
--
-- Frame-free, so tools/rooms.lua tests every lookup.
----------------------------------------------------------------------
local UI = GuildOS.UI
local L  = GuildOS.L

-- `officer`: an officers' entry in a room everybody has (Raids' Cores). `cond`: a test of its own (a sub-tab
-- whose module is absent). `run`: an action instead of a screen (Core Sign-up, the Guild Map; never where a room
-- opens, #599). `group`: its heading in a
-- side bar (`side` rooms).
-- `feature`: the feature whose panel the entry opens. `sub`: the panel's sub-tab, opened with its own
-- sub-tab bar hidden where the panel allows it (a hub split over rooms). `needs`: another feature the
-- entry also needs (the Guild hub's Achievements and Journal are WoW: Forever's). `members`: shown only
-- to non-officers (the read-only recruitment view, which helps spread the ad).
UI.ROOMS = {
    { id = "salao", label = L["Salão"], entries = {
        { id = "home",     label = L["Home"],         feature = "home" },
        { id = "bulletin", label = L["Notices"],      feature = "guild", sub = "bulletin" },
        { id = "rules",    label = L["Rules"],        feature = "guild", sub = "rules" },
        { id = "cta",      label = L["Call to Arms"], feature = "guild", sub = "cta" },
        { id = "chat",     label = L["Chat"],         feature = "guild", sub = "chat" },
        -- One place for the alliance and the family (#617): its own sub-tabs (Overview, Manage, Family, Code and bans).
        { id = "alliance", label = L["Alliance"],     feature = "alliance" },
        { id = "veil",     label = L["Secret Santa"], feature = "winterveil" },
        { id = "recruit",  label = L["Recruitment"],  feature = "recruitment", members = true },
    } },
    -- The guild's group finder, a room of its own (#599): its filters are the entries, the panel's chips give way.
    -- The Salão's "Groups now", the bar's Groups tool, /gos avail and /gos open groups land here.
    { id = "groups", label = L["Groups"], entries = {
        { id = "active",  label = L["All"],             feature = "groups", sub = "active" },
        { id = "dungeon", label = L["Dungeons"],        feature = "groups", sub = "dungeon" },
        { id = "raid",    label = L["Raids"],           feature = "groups", sub = "raid" },
        { id = "other",   label = L["Quests and more"], feature = "groups", sub = "other" },
    } },
    { id = "raids", label = L["Raids"], entries = {
        -- The next raid, my answer, my tasks, the loot rule and Sign up to a core (specs/tonight, #604): the
        -- room opens here. Core Sign-up, an action, is its button now, no longer an entry of the list.
        { id = "tonight",   label = L["Tonight"],     feature = "raids", sub = "tonight" },
        { id = "calendar",  label = L["Calendar"],    feature = "guild", sub = "calendar" },
        { id = "sessions",  label = L["Sessions"],    feature = "raids", sub = "sessions" },
        { id = "raiders",   label = L["Raiders"],     feature = "raids", sub = "raiders" },
        { id = "cores",     label = L["Cores"],       feature = "raids", sub = "cores", officer = true },
        { id = "audit",     label = L["Audit"],       feature = "raids", sub = "audit" },
        { id = "raidtools", label = L["Raid Tools"],  feature = "raids", sub = "raidtools" },
    } },
    -- The minimap menu's tools are entries too (#599), so the window's search finds them and a hidden minimap
    -- button loses nothing.
    { id = "members", label = L["Members"], entries = {
        { id = "roster", label = L["List"], feature = "roster" },
        { id = "map",    label = L["Guild Map"], feature = "roster",
          cond = function() return GuildOS.ToggleGuildMap ~= nil end,
          run = function() GuildOS:ToggleGuildMap() end },
        { id = "pug",    label = L["Do I know this pug?"], feature = "roster",
          cond = function() return GuildOS.TogglePugInspector ~= nil end,
          run = function() GuildOS:TogglePugInspector() end },
    } },
    { id = "loot", label = L["Loot"], entries = {
        { id = "rule",     label = L["Rule"],     feature = "loot", sub = "rule" },
        { id = "accounts", label = L["Accounts"], feature = "loot", sub = "accounts",
          -- Also with the points switched off while the rule needs them (#650): the tab says how to turn them on.
          cond = function()
              if GuildOS.Points ~= nil then return true end
              return GuildOS.PointsSwitchedOff ~= nil and GuildOS:PointsSwitchedOff() and GuildOS:LootSystemNeedsPoints()
          end },
        { id = "lists",    label = L["Lists"],    feature = "loot", sub = "lists",
          cond = function() return GuildOS.Wishlist ~= nil or GuildOS.SoftRes ~= nil end },
        { id = "history",  label = L["History"],  feature = "loot", sub = "history" },
    } },
    -- A side bar in groups (#599): the crafts, what guildmates want (#678), then the bank.
    { id = "workshop", label = L["Workshop"], side = true, entries = {
        { id = "crafts",   label = L["Crafts"],   feature = "recipes", group = L["Crafts"] },
        -- Who crafts an item on the whole realm, the guild's crafters first (audit B27): a screen of the Crafts tab
        -- (#449), GuildOS:ShowCraftFinder's and /gos craft's.
        { id = "realm",    label = L["Search the realm"], feature = "recipes", sub = "realm", group = L["Crafts"] },
        -- What members ask each other for, any item (#678): sent by mail or trade, lowered as it arrives.
        { id = "wanted",   label = L["Wanted"],   feature = "wanted", group = L["Guildmates"] },
        { id = "bank",     label = L["Bank"],     feature = "bank", sub = "inventory", group = L["Bank"] },
        { id = "tabs",     label = L["Tabs"],     feature = "bank", sub = "tabs",      group = L["Bank"] },
        { id = "ledger",   label = L["Ledger"],   feature = "bank", sub = "ledger",    group = L["Bank"] },
        { id = "needs",    label = L["Needs"],    feature = "bank", sub = "needs",     group = L["Bank"] },
        { id = "requests", label = L["Requests"], feature = "bank", sub = "requests",  group = L["Bank"] },
        { id = "cleanup",  label = L["Cleanup"],  feature = "bank", sub = "cleanup",   group = L["Bank"],
          cond = function() return GuildOS.GuildBankCleanup ~= nil end },
    } },
    { id = "chronicle", label = L["Chronicle"], entries = {
        { id = "achievements", label = L["Achievements"], feature = "guild", sub = "achievements", needs = "achievements" },
        { id = "journal",      label = L["Journal"],      feature = "guild", sub = "journal", needs = "journal" },
        { id = "activity",     label = L["Activity"],     feature = "guild", sub = "activity" },
        -- The guild's world PvP: leaderboard, bounties and nemeses by season (#694).
        { id = "pvp",          label = L["PvP"],          feature = "pvp" },
    } },
    -- Twenty-one entries: a side bar in groups instead of the row (`side`, UI/Window.lua). Members is the care of the
    -- members, Maintenance the rare clean-up (#599).
    -- `folded`: the groups that start folded in its side bar, the rare clean-up work (#599).
    { id = "officers", label = L["Officers' Room"], officer = true, side = true,
      folded = { [L["Maintenance"]] = true, [L["Guild"]] = true }, entries = {
        -- The site's and the game's join requests (Invite, Whisper, Decline), the minimap menu's (#599).
        { id = "requests",   label = L["Join requests"],    feature = "recruitment", group = L["Recruitment"], officer = true,
          count = "joinrequests",   -- Agora:OfficerCounts' by.joinrequests, read by UI/Window.lua's countOf (R3)
          cond = function() return GuildOS.JoinRequests ~= nil and GuildOS.ShowJoinRequests ~= nil end,
          run = function() GuildOS:ShowJoinRequests() end },
        { id = "recruiting", label = L["Recruiting"],       feature = "recruitment", sub = "recruiting", group = L["Recruitment"] },
        { id = "scanner",    label = L["Scanner"],          feature = "recruitment", sub = "scanner",    group = L["Recruitment"] },
        { id = "trials",     label = L["Trials"],           feature = "recruitment", sub = "trials",     group = L["Recruitment"],
          needs = "trials" },
        { id = "engage",     label = L["Engagement"],       feature = "management",  sub = "engage",     group = L["Recruitment"] },
        { id = "suggest",    label = L["Suggestions"],      feature = "management",  sub = "suggest",    group = L["Members"] },
        { id = "ranks",      label = L["Ranks"],            feature = "management",  sub = "ranks",      group = L["Members"] },
        { id = "inactive",   label = L["Inactivity"],       feature = "management",  sub = "inactive",   group = L["Members"] },
        { id = "remind",     label = L["Without GuildOS"],  feature = "management",  sub = "remind",     group = L["Members"] },
        { id = "absences",   label = L["Absences"],         feature = "management",  sub = "absences",   group = L["Members"] },
        { id = "marks",      label = L["Notes and marks"],  feature = "management",  sub = "marks",      group = L["Members"] },
        { id = "bulk",       label = L["Bulk actions"],     feature = "management",  sub = "bulk",       group = L["Maintenance"] },
        { id = "presets",    label = L["Presets"],          feature = "management",  sub = "presets",    group = L["Maintenance"] },
        -- Who lacks a real join date, an alt link, or has a note's date that is not the history's (manutencao-roster.md).
        { id = "audit",      label = L["Data audit"],       feature = "management",  sub = "audit",      group = L["Maintenance"] },
        -- Who left the guild: history, bans, notes and alts, and Ban / Invite back / Forget (manutencao-roster.md §6).
        { id = "former",     label = L["Former members"],   feature = "management",  sub = "former",     group = L["Maintenance"] },
        { id = "alerts",     label = L["Chat alerts"],      feature = "management",  sub = "alerts",     group = L["Moderation"] },
        { id = "alertrules", label = L["Alert rules"],      feature = "management",  sub = "alertrules", group = L["Moderation"] },
        { id = "ban",        label = L["Ban List"],         feature = "management",  sub = "ban",        group = L["Moderation"] },
        { id = "log",        label = L["Audit Log"],        feature = "management",  sub = "log",        group = L["Moderation"] },
        { id = "motd",       label = L["MOTD / Info"],      feature = "management",  sub = "motd",       group = L["Guild"] },
        -- A shortcut to Salão › Alliance › Manage (#617).
        { id = "alliance",   label = L["Alliance"],         feature = "alliance",    sub = "manage",     group = L["Guild"] },
    } },
    -- The Settings button in the title bar: never drawn among the rooms.
    { id = "settings", label = L["Settings"], gear = true, entries = {
        { id = "profile",   label = L["Profile"],          feature = "settings", sub = "profile" },
        { id = "interface", label = L["Interface"],        feature = "settings", sub = "interface" },
        { id = "chat",      label = L["Chat and alerts"],  feature = "settings", sub = "chat" },
        { id = "notifications", label = L["Notifications"], feature = "settings", sub = "notifications" },
        { id = "modules",   label = L["Modules"],          feature = "settings", sub = "modules" },
        { id = "rules",     label = L["Guild rules"],      feature = "settings", sub = "rules" },
        { id = "data",      label = L["Data and support"], feature = "settings", sub = "data" },
        { id = "performance", label = L["Performance"],    feature = "settings", sub = "performance" },
        { id = "credits",   label = L["Credits"],          feature = "settings", sub = "credits" },
        -- The help hub (specs/salao/onboarding.md): the tours, getting started, the guides; the title bar's "?".
        { id = "help",      label = L["Help"],             feature = "settings", sub = "help" },
        { id = "web",       label = L["Web"],              feature = "web" },
    } },
}

-- A split hub opened by its name alone (/gos open guild): the sub-tabs it opened on before the rooms, in
-- order, the first that may open (Achievements on WoW: Forever, else the calendar; #373).
UI.ROOM_PREFERRED = {
    guild = { "achievements", "calendar" }, raids = { "sessions" }, loot = { "rule" }, bank = { "inventory" },
    management = { "ranks" }, recruitment = { "recruiting" }, settings = { "profile" },
}

-- Where a tab another addon registers lands when no room names it: the Salão, so it stays reachable.
UI.ROOM_FALLBACK = "salao"

local function officer() return GuildOS:IsOfficer() and true or false end

local function room(id)
    for _, r in ipairs(UI.ROOMS) do if r.id == id then return r end end
    return nil
end
UI.RoomById = function(_, id) return room(id) end

-- Every feature some room names.
local function named()
    local out = {}
    for _, r in ipairs(UI.ROOMS) do
        for _, e in ipairs(r.entries) do out[e.feature] = true end
    end
    return out
end

-- The tab features no room names, as entries of the fallback room (a third-party tab).
local function strays()
    local seen, out = named(), {}
    for _, id in ipairs(UI.featureOrder or {}) do
        local def = UI.features[id]
        if def and def.tab and not seen[id] then
            out[#out + 1] = { id = "x:" .. id, label = def.label, feature = id }
        end
    end
    return out
end

-- May this entry open now? Its feature may (UI:IsFeatureAllowed: present, switched on, started, the
-- rank), so may the feature it needs, and a members-only entry is not an officer's.
function UI:EntryAllowed(e)
    if not e then return false end
    -- The window answers whether it built a panel for the feature (a tab another addon registered after it
    -- was built has none): an entry with no panel would be a button that does nothing.
    if self.HasPanel and not self:HasPanel(e.feature) then return false end
    if e.members and officer() then return false end
    if e.officer and not officer() then return false end
    if e.cond and not e.cond() then return false end
    if e.needs and not self:IsFeatureAllowed(self:GetFeature(e.needs)) then return false end
    return self:IsFeatureAllowed(self:GetFeature(e.feature))
end

-- A feature this player could have here but switched off in Settings › Modules: present on this client, its
-- condition met, the rank right, only its switch off.
function UI:SwitchedOff(id)
    local def = self:GetFeature(id)
    if not def or (self.IsFeatureAbsent and self:IsFeatureAbsent(def)) then return false end
    if def.condition and not def.condition() then return false end
    if def.officerOnly and not officer() then return false end
    return not GuildOS:IsFeatureEnabled(def.id)
end

-- An entry that would open but for a module switched off in Settings (ui-ux-pro-max `empty-nav-state`, #599):
-- the room shows it dimmed, saying where to turn it on, instead of leaving a hole. An entry hidden by rank, by
-- the client or by a module that is absent (a `cond`) stays hidden.
function UI:EntryOff(e)
    if not e or self:EntryAllowed(e) then return false end
    if e.members and officer() then return false end
    if e.officer and not officer() then return false end
    if e.cond and not e.cond() then return false end
    local off = false
    for _, id in ipairs({ e.feature, e.needs }) do
        if self:SwitchedOff(id) then
            off = true
        elseif not self:IsFeatureAllowed(self:GetFeature(id)) then
            return false
        end
    end
    return off
end

-- What a room's row or side bar draws: the entries that may open and, dimmed, those switched off (`off[e]`).
-- Nothing for a room that may not show: a room whose every screen is off is not drawn at all.
function UI:RoomNav(id)
    local list, off = {}, {}
    if not self:RoomAllowed(id) then return list, off end
    for _, e in ipairs(self:RoomEntries(id, true)) do
        if self:EntryAllowed(e) then
            list[#list + 1] = e
        elseif self:EntryOff(e) then
            list[#list + 1] = e
            off[e] = true
        end
    end
    return list, off
end

-- A room's entries in order, the strays after the fallback room's own; `all` keeps the ones that may
-- not open now.
function UI:RoomEntries(id, all)
    local r = room(id)
    if not r then return {} end
    local list = {}
    for _, e in ipairs(r.entries) do list[#list + 1] = e end
    if id == self.ROOM_FALLBACK then
        for _, e in ipairs(strays()) do list[#list + 1] = e end
    end
    if all then return list end
    local out = {}
    for _, e in ipairs(list) do
        if self:EntryAllowed(e) then out[#out + 1] = e end
    end
    return out
end

-- May this room show? An officers' room only to an officer, and any room only while one of its
-- screens may open: actions alone (the Guild Map with the roster off) are no room to open (#599).
function UI:RoomAllowed(id)
    local r = room(id)
    if not r then return false end
    if r.officer and not officer() then return false end
    for _, e in ipairs(self:RoomEntries(id)) do
        if not e.run then return true end
    end
    return false
end

-- The rooms the top bar draws, in order (never the gear's).
function UI:VisibleRooms()
    local out = {}
    for _, r in ipairs(self.ROOMS) do
        if not r.gear and self:RoomAllowed(r.id) then out[#out + 1] = r end
    end
    return out
end

-- The room and entry that open feature `id` (on sub-tab `sub`): the entry naming that sub-tab first,
-- then the one naming the feature with no sub-tab, then any entry of the feature. An officers' room is
-- skipped for a non-officer, so a deep link never lands there. Nil when no room holds it.
function UI:RoomOf(id, sub)
    if type(id) ~= "string" then return nil end
    local found = {}
    for _, r in ipairs(self.ROOMS) do
        if not (r.officer and not officer()) then
            for _, e in ipairs(self:RoomEntries(r.id, true)) do
                -- An action (Core Sign-up) is never where a screen opens.
                if e.feature == id and not e.run and not (e.members and officer()) then
                    found[#found + 1] = { r, e }
                end
            end
        end
    end
    local function first(test)
        for _, hit in ipairs(found) do if test(hit[2]) then return hit end end
    end
    -- A sub-tab this player may not open (a member's Cores, an absent module) falls through to the default.
    local hit = (sub and first(function(e) return e.sub == sub and self:EntryAllowed(e) end))
        or first(function(e) return not e.sub end)
    -- A hub split over rooms, opened by name alone, lands where the hub itself opened before the rooms.
    if not hit and self.ROOM_PREFERRED[id] then
        for _, want in ipairs(self.ROOM_PREFERRED[id]) do
            hit = first(function(e) return e.sub == want and self:EntryAllowed(e) end)
            if hit then break end
        end
    end
    hit = hit or found[1]
    if not hit then return nil end
    return hit[1], hit[2]
end

-- Whether a side room's group starts folded: as the player left it (the window's saved `sideFolded`), else as the
-- room says (`folded`).
function UI:SideFolded(roomId, group)
    local g = GuildOS.GetSetting and GuildOS:GetSetting("window")
    local mine = type(g) == "table" and type(g.sideFolded) == "table" and g.sideFolded[roomId]
    if type(mine) == "table" and mine[group] ~= nil then return mine[group] and true or false end
    local r = room(roomId)
    return (r and r.folded and r.folded[group]) and true or false
end

-- The entry a room opens on: the one saved for it when it may still open, else its first screen. Never an
-- action (#599): opening the Officers' Room must not pop the join requests up.
function UI:RoomDefault(id, saved)
    local list = self:RoomEntries(id)
    if saved then
        for _, e in ipairs(list) do if e.id == saved and not e.run then return e end end
    end
    for _, e in ipairs(list) do
        if not e.run then return e end
    end
    return nil
end
