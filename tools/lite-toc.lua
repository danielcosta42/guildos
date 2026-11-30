-- GuildOS Lite's TOC (issue #480) against the full addon's: one source tree, two TOCs.
--   * every file Lite lists is on disk, and every shared one (not Lite/) is in GuildOS.toc, in the same order;
--   * Lite/Gate.lua comes first, Lite/Identity.lua right before Core/Config.lua, Lite/Done.lua last;
--   * the header: its own SavedVariable, ## OptionalDeps: GuildOS, the same Version and Interface as the full addon
--     (and Core/Config.lua's VERSION), its own CurseForge project, an icon that ships;
--   * Lite loads none of the full addon's UI (UI/, Core/Style.lua) nor its in-game extras (DROPPED_MODULES);
--   * every shared file Lite loads returns at its first statement while Lite yields (`if GuildOS.__yield then
--     return end`), but the byte-identical ChehulNet copies (chehulnet.lock) and the libraries, which are made to
--     load twice;
--   * what Lite needs is there: the modules the site's data comes from (REQUIRED_MODULES);
--   * the packages: .pkgmeta-lite leaves exactly the Lite TOC's files, the TOC and the Lite logo in GuildOSLite/,
--     and .pkgmeta keeps Lite's own files out of GuildOS/.
--
--   luajit -e 'ADDON="."' tools/lite-toc.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local checks = 0
local function check(cond, what)
  checks = checks + 1
  if not cond then
    io.stderr:write("FAIL: " .. what .. "\n")
    os.exit(1)
  end
end

local function read(rel)
  local f = io.open(ADDON .. "/" .. rel, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function toc(rel)
  local src = read(rel)
  check(src ~= nil, rel .. " exists")
  local files, meta = {}, {}
  for line in src:gmatch("[^\r\n]+") do
    local k, v = line:match("^##%s*([%w%-]+):%s*(.-)%s*$")
    if k then meta[k] = v
    elseif not line:match("^%s*#") and line:match("%S") then files[#files + 1] = (line:gsub("%s+$", ""):gsub("\\", "/")) end
  end
  return files, meta
end

local full, fullMeta = toc("GuildOS.toc")
local lite, liteMeta = toc("GuildOSLite.toc")

-- The header.
check(liteMeta.SavedVariables == "GuildOSLiteDB", "Lite saves GuildOSLiteDB")
check(liteMeta.OptionalDeps == "GuildOS", "## OptionalDeps: GuildOS (the full addon loads first, and Lite yields)")
check(liteMeta.Version == fullMeta.Version, "Lite's Version is the full addon's: " .. tostring(liteMeta.Version))
check(liteMeta.Interface == fullMeta.Interface, "Lite's Interface is the full addon's")
local config = read("Core/Config.lua")
check(config:find('GuildOS.VERSION%s*=%s*"' .. (fullMeta.Version or ""):gsub("%.", "%%.") .. '"'), "Core/Config.lua's VERSION is the TOCs'")
check(liteMeta["X-Curse-Project-ID"] == "1842195", "Lite's CurseForge project")
check(liteMeta["X-Curse-Project-ID"] ~= fullMeta["X-Curse-Project-ID"], "not the full addon's project")
local icon = liteMeta.IconTexture or ""
check(icon:find("^Interface\\AddOns\\GuildOSLite\\Media\\"), "the icon is under GuildOSLite: " .. icon)
local iconRel = icon:gsub("^Interface\\AddOns\\GuildOSLite\\", ""):gsub("\\", "/")
check(read(iconRel .. ".tga") or read(iconRel .. ".blp"), "the icon ships: " .. iconRel)

-- The order.
check(lite[1] == "Lite/Gate.lua", "Lite/Gate.lua is the first file")
check(lite[#lite] == "Lite/Done.lua", "Lite/Done.lua is the last file")
local at = {}
for i, f in ipairs(lite) do at[f] = i end
check(at["Lite/Identity.lua"] and at["Lite/Identity.lua"] + 1 == at["Core/Config.lua"], "Lite/Identity.lua right before Core/Config.lua")
check(at["Lite/Gate.lua"] < (at["Inbox.lua"] or 0), "the gate before Lite's Inbox.lua (it keeps the full addon's)")
local fullAt = {}
for i, f in ipairs(full) do fullAt[f] = i end
local last = 0
for _, f in ipairs(lite) do
  check(read(f) ~= nil, f .. " is on disk")
  if not f:find("^Lite/") then
    check(fullAt[f] ~= nil, f .. " is a file of the full addon")
    check(fullAt[f] > last, f .. " keeps the full addon's order")
    last = fullAt[f]
  end
end

-- Nothing of the full addon's UI, nor its in-game extras.
local DROPPED_MODULES = { "GuildBank", "GuildBankPlan", "GuildBankCleanup", "CraftOrders", "CraftNet", "RecipeTracker",
  "AllianceChat", "AllianceMap", "GuildMap", "Groups", "LFGBoard", "GroupQuests", "RecruitmentSystem", "RecruitScanner",
  "RecruitEngagement", "ModAlerts", "ModFlood", "ModPresets", "MemberMarks", "NoteDates", "OfficerNotes",
  "GuildAnalytics", "Onboarding", "Achievements", "Birthdays", "Polls", "Bulletin", "CallToArms", "ChatTweaks",
  "Mentions", "RaidHUD", "RaidTools", "PugInspector", "ChehulGossip", "Digest", "Search" }
for _, f in ipairs(lite) do
  check(not f:find("^UI/"), "no UI file in Lite: " .. f)
  check(f ~= "Core/Style.lua" and f ~= "Core/Probe.lua", "no skin or probe in Lite: " .. f)
end
for _, m in ipairs(DROPPED_MODULES) do check(not at["Modules/" .. m .. ".lua"], "Lite drops " .. m) end
local REQUIRED_MODULES = { "CommSystem", "SyncService", "DataCollector", "CompanionExport", "CompanionImport",
  "RaidTracker", "LootTracker", "LootMaster", "LootRule", "LootCouncil", "Points", "SoftResSystem", "WishlistSystem",
  "CoreManager", "TrialTracker", "MemberHistory", "RosterLog", "Professions", "ProfSync", "AllianceLink", "Family",
  "GuildChat", "JoinRequests", "RaidPlan", "Discipline", "BanList", "GuildRules", "Readiness", "Journal", "Founding",
  "CalendarSnapshot" }
for _, m in ipairs(REQUIRED_MODULES) do check(at["Modules/" .. m .. ".lua"], "Lite keeps " .. m) end

-- The yield guard.
local LOCKED = {}
for line in (read("chehulnet.lock") or ""):gmatch("[^\n]+") do
  local path = line:match("^file%s+(%S+)")
  if path then LOCKED[path] = true end
end
local guarded = 0
for _, f in ipairs(lite) do
  if not (f:find("^Lite/") or f:find("^Libs/") or f == "Inbox.lua" or LOCKED[f]) then
    local first
    for line in read(f):gmatch("[^\r\n]+") do
      if not (line:match("^%s*%-%-") or line:match("^%s*$") or line == "local ADDON_NAME, ns = ..."
              or line == "_G.GuildOS = _G.GuildOS or {}") then
        first = line
        break
      end
    end
    check(first and first:find("^if GuildOS%.__yield then return end"), f .. " returns at its first statement while Lite yields")
    guarded = guarded + 1
  end
end
-- The packages: what each pkgmeta's ignore list leaves of the repository's files (tracked, and new ones not ignored).
local function ignores(rel)
  local list, on = {}, false
  for line in (read(rel) or ""):gmatch("[^\r\n]+") do
    if line:match("^ignore:") then on = true
    elseif line:match("^%S") then on = false
    elseif on then
      local p = line:match("^%s+%-%s+\"?([^\"]-)\"?%s*$")
      if p and not p:find("^#") then list[#list + 1] = p end
    end
  end
  return list
end
local function ignored(path, list)
  for _, p in ipairs(list) do
    if path == p or path:sub(1, #p + 1) == p .. "/" then return true end
    local ext = p:match("^%*(%.%w+)$")
    if ext and path:sub(-#ext) == ext then return true end
  end
  return false
end
local repo = {}
local p = io.popen('git -C "' .. ADDON .. '" ls-files --cached --others --exclude-standard')
for line in p:lines() do repo[#repo + 1] = line end
p:close()
check(#repo > 500, "the repository's files are listed (" .. #repo .. ")")
local liteIgnore = ignores(".pkgmeta-lite")
check(#liteIgnore > 20, ".pkgmeta-lite has its ignore list")
check((read(".pkgmeta-lite") or ""):find("\npackage%-as: GuildOSLite") or (read(".pkgmeta-lite") or ""):find("^package%-as: GuildOSLite"),
  ".pkgmeta-lite packages as GuildOSLite")
-- The Lite art: the logo (the AddOns list's icon) and the minimap button's round shield, each on disk.
local LITE_MEDIA = { "Media/lite-logo.tga", "Media/lite-minimap.tga" }
local want = { ["GuildOSLite.toc"] = true }
for _, m in ipairs(LITE_MEDIA) do
  check(read(m) ~= nil, m .. " is on disk")
  want[m] = true
end
for _, f in ipairs(lite) do want[f] = true end
local shipped = 0
for _, f in ipairs(repo) do
  if not ignored(f, liteIgnore) then
    shipped = shipped + 1
    check(want[f], "GuildOSLite/ ships only what Lite loads: " .. f .. " (name it in .pkgmeta-lite's ignore list)")
  end
end
for f in pairs(want) do check(not ignored(f, liteIgnore), "GuildOSLite/ ships " .. f) end
local fullIgnore = ignores(".pkgmeta")
for _, f in ipairs({ "GuildOSLite.toc", "Lite/Gate.lua", "Lite/Done.lua", "Media/lite-logo.tga", "Media/lite-minimap.tga", ".pkgmeta-lite" }) do
  check(ignored(f, fullIgnore), "GuildOS/ leaves out Lite's " .. f)
end
for _, f in ipairs(full) do check(not ignored(f, fullIgnore), "GuildOS/ still ships " .. f) end

print(string.format("lite-toc: %d checks passed (%d of %d files, %d guarded; GuildOSLite/ ships %d files)", checks, #lite,
  #full, guarded, shipped))
