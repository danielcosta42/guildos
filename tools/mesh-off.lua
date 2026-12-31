-- No mesh left (hotfix 2.9.8): GuildOS no longer carries ChehulNet, the cross-addon network the other Chehul addons
-- share. Run against the whole addon (every file the TOC loads) under tools/alloc-budget.lua's stubbed WoW: Forever
-- client, first with no guild and then in one, a few simulated minutes each. It holds:
--   * nothing references ChehulNet: the TOC loads none of its files (LibChehulMesh, ChehulNet, ChehulNetWire, Mesh,
--     ChehulGossip, RecruitBeacon, CraftNet), they are gone from disk, and no line of code the TOC loads names them
--     (comments aside); no global of theirs exists after the boot;
--   * no channel is joined (the mesh's directory channel above all), no ChehulNet prefix is registered or sent
--     on, and no timer comes from a file the TOC does not load;
--   * every module the addon starts, starts: no start-up failure and no error;
--   * a character with no guild sees the site's list of guilds as a link to copy, and no mesh screen;
--   * what never rode the mesh still works: the alliance's own channel, the family, and the join requests the
--     site's block brings.
--
--   luajit -e 'ADDON="."' tools/mesh-off.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local URL = "https://guildos.me/guilds"
local GONE = { "Libs/LibChehulMesh.lua", "Modules/ChehulNet.lua", "Modules/ChehulNetWire.lua", "Modules/Mesh.lua",
               "Modules/ChehulGossip.lua", "Modules/RecruitBeacon.lua", "UI/RecruitBeacon.lua", "Modules/CraftNet.lua",
               "chehulnet.lock", "tools/chehulnet-lock.sh" }
-- The names of what was ChehulNet's, as code would reach them.
local NAMES = { "ChehulNet", "ChehulMesh", "LibChehulMesh", "GuildOS%.Mesh", "ChehulGossip", "RecruitBeacon", "CraftNet",
                "JoinDirectory" }
-- ChehulNet's addon-message prefixes. "ChehulCamp" is not among them: the guild map still reads the campfires that
-- Warmth announces, and sends none.
local MESH_PREFIX = { ChehulNet = true, ChehulPing = true, ChehulAlert = true, ChehulTrace = true, ChehulPeers = true,
                      ChehulRelay = true, ChehulRecruit = true, ChehulCraft = true, ChehulMesh = true }

local function read(path)
  local f = io.open(ADDON .. "/" .. path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- ── Static: the files and the names ─────────────────────────────────────
local fails = {}
local function precheck(cond, what) if not cond then fails[#fails + 1] = what end end
local toc = assert(read("GuildOS.toc"), "no GuildOS.toc")
local tocFiles = {}
for line in toc:gmatch("[^\r\n]+") do
  local rel = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
  if rel then tocFiles[#tocFiles + 1] = rel:gsub("\\", "/") end
end
for _, path in ipairs(GONE) do
  precheck(not toc:find((path:gsub("/", "\\")), 1, true), "the TOC still loads " .. path)
  precheck(read(path) == nil, path .. " is still on disk")
end
COMPAT_GUARD_LIBRARY = true
local G = dofile(ADDON .. "/tools/compat-guard.lua")
COMPAT_GUARD_LIBRARY = nil
local scanned = 0
for _, rel in ipairs(tocFiles) do
  local src = read(rel)
  precheck(src ~= nil, "the TOC loads " .. rel .. ", which is not on disk")
  if src and not rel:find("^Libs/") then
    scanned = scanned + 1
    local code = G.blank(src)
    local n = 0
    for line in (code .. "\n"):gmatch("([^\n]*)\n") do
      n = n + 1
      for _, name in ipairs(NAMES) do
        -- The WhisperQueue shares its limit with the mesh another addon may load (#780); it carries none.
        local shared = rel == "Core/WhisperQueue.lua" and name == "ChehulMesh"
        precheck(shared or not line:find(name), rel .. ":" .. n .. " still names " .. name:gsub("%%", ""))
      end
      for prefix in pairs(MESH_PREFIX) do
        precheck(not line:find('"' .. prefix .. '"', 1, true), rel .. ":" .. n .. " still uses the prefix " .. prefix)
      end
    end
  end
end
precheck(scanned > 150, "the scan read the addon's own files (" .. scanned .. ")")
local release = read(".github/workflows/release.yml") or ""
precheck(not release:find("chehulnet", 1, true) and not release:find("ChehulNet", 1, true), "CI still runs the ChehulNet lock")
if #fails > 0 then
  for _, f in ipairs(fails) do io.stderr:write("FAIL: " .. f .. "\n") end
  os.exit(1)
end
local staticChecks = 1

-- ── The client: alloc-budget's, watched ────────────────────────────────
ALLOC_GUILD_N, ALLOC_ONLINE = 40, 10
local guilded = false
local joins, sent, timerSrc = {}, {}, {}
local function src(fn)
  local i = type(fn) == "function" and debug.getinfo(fn, "S")
  return i and (i.short_src:gsub("^%./", "")) or "?"
end
function ALLOC_BEFORE_LOGIN()
  -- What ChehulNet left in the saved variables of an earlier version.
  GuildOSDB = GuildOSDB or {}
  GuildOSDB.meshPeers, GuildOSDB.camps, GuildOSDB.alertDismissed = { ["Some One"] = 1 }, { consent = true }, { a = true }
  -- No guild at login; the same client joins one later.
  local inGuild, guildInfo = IsInGuild, GetGuildInfo
  IsInGuild = function() return guilded and inGuild() end
  GetGuildInfo = function(...) if guilded then return guildInfo(...) end end
  local join = JoinChannelByName
  JoinChannelByName = function(name, ...) joins[#joins + 1] = tostring(name); return join(name, ...) end
  JoinTemporaryChannel = function(name, ...) joins[#joins + 1] = tostring(name); return join(name, ...) end
  local send, sendLogged = C_ChatInfo.SendAddonMessage, C_ChatInfo.SendAddonMessageLogged
  C_ChatInfo.SendAddonMessage = function(prefix, ...) sent[#sent + 1] = prefix; return send(prefix, ...) end
  C_ChatInfo.SendAddonMessageLogged = function(prefix, ...) sent[#sent + 1] = prefix; return sendLogged(prefix, ...) end
  local after, ticker, timer = C_Timer.After, C_Timer.NewTicker, C_Timer.NewTimer
  C_Timer.After = function(d, fn) timerSrc[src(fn)] = true; return after(d, fn) end
  C_Timer.NewTicker = function(d, fn, n) timerSrc[src(fn)] = true; return ticker(d, fn, n) end
  C_Timer.NewTimer = function(d, fn) timerSrc[src(fn)] = true; return timer(d, fn) end
end

-- Every text an object and what it holds shows, while shown.
local function texts(o, out)
  out = out or {}
  if type(o) ~= "table" or rawget(o, "__shown") == false then return out end
  local t = rawget(o, "__text")
  if type(t) == "string" then out[#out + 1] = t end
  for _, k in ipairs(rawget(o, "__kids") or {}) do texts(k, out) end
  return out
end
local function shows(o, text)
  for _, t in ipairs(texts(o)) do if t:find(text, 1, true) then return true end end
  return false
end

function ALLOC_HARNESS(H)
  local check = H.check
  local function nothingOfTheMesh(when)
    check(_G.ChehulNet == nil and _G.ChehulMesh == nil and GuildOS.Mesh == nil and GuildOS.ChehulGossip == nil
      and GuildOS.RecruitBeacon == nil and GuildOS.CraftNet == nil, when .. ": no global of ChehulNet's")
    check(LibStub("LibChehulMesh", true) == nil, when .. ": no LibChehulMesh in LibStub")
    check(#joins == 0, when .. ": no channel joined: " .. table.concat(joins, ", "))
    for _, prefix in ipairs(sent) do check(not MESH_PREFIX[prefix], when .. ": nothing sent on " .. prefix) end
    for _, prefix in ipairs(C_ChatInfo.GetRegisteredAddonMessagePrefixes()) do
      check(not MESH_PREFIX[prefix], when .. ": no ChehulNet prefix registered: " .. prefix)
    end
    local loaded = {}
    for _, rel in ipairs(tocFiles) do loaded[rel] = true end
    for file in pairs(timerSrc) do
      check(loaded[file] or file:find("^Libs/") or file:find("^tools/") or file == "?" or file == "=[C]",
        when .. ": a timer from " .. file .. ", a file the TOC does not load")
    end
    check(next(GuildOS.State.startup.failed) == nil, when .. ": every module started: "
      .. table.concat(GuildOS:ListStartupProblems(), "; "))
    check(#H.errors() == 0, when .. ": no error under the stub: " .. tostring(H.errors()[1]))
  end

  -- ── No guild ────────────────────────────────────────────────────────
  check(not IsInGuild() and GuildOS.db ~= nil and not GuildOS.isGuilded, "the boot ran with no guild, on the guildless db")
  check(GuildOSDB.meshPeers == nil and type(GuildOSDB.camps) == "table" and GuildOSDB.alertDismissed == nil,
    "what ChehulNet kept in the saved variables (the peers it heard, among them) is dropped")
  for _ = 1, 120 do H.simSecond(H.SC.idle) end
  nothingOfTheMesh("no guild")
  check(GuildOS.GuildFinder and GuildOS.GuildFinder.GUILDS_URL == URL, "the site's list of guilds is " .. URL)
  GuildOS:ToggleRoster()
  local finder = GuildOS.guildFinder
  check(finder and finder:IsShown(), "no guild: the roster opens the guild finder")
  check(shows(finder, "Find a guild at " .. URL), "with no list from the companion, it says where to find a guild")
  check(shows(finder, URL), "and the address is there to copy")
  check(not shows(finder, "heard") and not shows(finder, "network") and not shows(finder, "Beacon"),
    "and nothing of the mesh: no guild heard, no network, no beacon")
  check(GuildOS.ShowRecruitInbox == nil and GuildOS.ShowRecruitBeacon == nil and GuildOS.GuildFinderHeard == nil,
    "the screens of ads heard over the mesh are gone")
  finder:Hide()
  GuildOS.Client.isAnniversary = true
  GuildOS:ToggleRoster()
  GuildOS.Client.isAnniversary = false
  local link = GuildOS.guildSiteLink
  check(link and link:IsShown() and shows(link, "Find a guild at " .. URL), "where the finder is not (Anniversary), the site's link")
  link:Hide()

  -- ── In a guild ──────────────────────────────────────────────────────
  guilded = true
  H.FIRE("PLAYER_GUILD_UPDATE", "player")
  H.FIRE("GUILD_ROSTER_UPDATE", false)
  for _ = 1, 180 do H.simSecond(H.SC.idle) end
  GuildOS:ResolveGuildDB()
  check(IsInGuild() and GuildOS:IsOnGuildDB(), "the same client in a guild, on the guild's db")
  GuildOS.db.recruitBeacon, GuildOS.db.recruitRelay = { enabled = true }, {}
  GuildOS:DropMeshData()
  check(GuildOS.db.recruitBeacon == nil and GuildOS.db.recruitRelay == nil, "and so is the recruit beacon's, in the guild's db")
  for _ = 1, 120 do H.simSecond(H.SC.idle) end
  nothingOfTheMesh("in a guild")

  -- What never rode the mesh: the alliance's channel, the family, the site's join requests.
  local Link, Family, JR, A = GuildOS.AllianceLink, GuildOS.Family, GuildOS.JoinRequests, GuildOS.Alliance
  check(Link and Link.Active and Link.Build and Link.Code, "the alliance's own channel is there")
  check(type(A:OnlineNow()) == "table", "who is on in the alliance is read from its channel alone")
  check(Family and Family.SetBridge, "the family and its channel are there")
  check(JR and JR.Refresh and JR.ForExport and JR.Invite, "the join requests are there")
  local Companion, LD = GuildOS.Companion, LibStub("GuildOS-LibDeflate")
  local json = Companion.EncodeJson({ fmt = "GOSGILD1", v = 1, guild = "Big Guild", at = GetServerTime() - 60, joinRequests = {
    { id = "550e8400-e29b-41d4-a716-446655440000", character = "Davi Rocha", class = "MAGE", level = 60, role = "DPS",
      source = "site", status = "open", at = GetServerTime() - 3600 } } })
  GuildOSInbox = { "GOSGILD1:" .. LD:EncodeForPrint(LD:CompressDeflate(json)) }
  GuildOS.db.settings.companion = true
  local Import = GuildOS.CompanionImport
  Import._blockRaw, Import._blockData = nil, nil
  JR:Refresh()
  check(JR:OpenCount() == 1 and JR:List()[1].character == "Davi Rocha", "a request from the site's inbox becomes a row")
  check(JR:CanInvite(JR:List()[1].id), "and can be invited from the game")
  local before = #sent
  check(JR:Decide(JR:List()[1].id, "declined") and #sent == before, "an officer's decision sends nothing in the game: the export carries it")
  check(JR:ForExport()[1].status == "declined", "and the export does")
  nothingOfTheMesh("after the requests")

  print(("mesh-off: %d checks passed (%d static)"):format(H.checks() + staticChecks, staticChecks))
  os.exit(0)
end

dofile(ADDON .. "/tools/alloc-budget.lua")
