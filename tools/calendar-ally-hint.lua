-- The calendar editor's alliance hint (#541), run against the real Modules/Calendar.lua and the real
-- AllianceLink share readers (Link.ReadShare, Link:Share, Link:Shares) under a stubbed client.
--
-- The calendar shares nothing with an alliance (specs/salao/audit.md B29): alliance raids are opened on
-- guildos.me and reach the allies through GOSALLY1 under the leader's `raids` switch. The editor tells an
-- officer so, with the address in the copy box. Proves the line shows for a raid, to an officer, with an
-- alliance in force that sends raids, and for nothing else: another kind, a member, no alliance, raids
-- received but not sent, a pasted code (the defaults send no raids), no AllianceLink at all. And that the
-- editor asks it on open and on a change of kind, its string is in every locale, and Copy uses the copy box.
--
--   luajit -e 'ADDON="."' tools/calendar-ally-hint.lua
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

local function read(path)
  local f = assert(io.open(ADDON .. "/" .. path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- ── The client ──────────────────────────────────────────────────────────
local officer = true
GuildOS = { L = setmetatable({}, { __index = function(_, k) return k end }) }
function GuildOS:IsOfficer() return officer end
dofile(ADDON .. "/Modules/Calendar.lua")
local Calendar = GuildOS.Calendar

-- The real share readers on a link whose alliance is in force or not, its site block given.
local function linkWith(active, site)
  local chunk = read("Modules/AllianceLink.lua")
  -- Only the pure share half is needed: SHARE_ITEMS through Link:Shares.
  local from = chunk:find("Link.SHARE_ITEMS = ", 1, true)
  local to = select(2, chunk:find("function Link:Shares%(item, dir%).-\nend\n"))
  check(from and to, "AllianceLink's share readers are where this test reads them")
  local Link = {}
  local env = setmetatable({ Link = Link, GuildOS = { db = { allianceLinkSite = site } } }, { __index = _G })
  local fn = assert((loadstring or load)(chunk:sub(from, to), "share"))
  if setfenv then setfenv(fn, env) end
  fn()
  function Link:Config() return { site = site ~= nil } end
  function Link:Active() return active end
  return Link
end

local function share(raidsSend, raidsRecv)
  return { share = { raids = { send = raidsSend, recv = raidsRecv } } }
end

-- ── When the line shows ─────────────────────────────────────────────────
GuildOS.AllianceLink = linkWith(true, share(true, false))
check(Calendar:ShowsAllyShareHint("RAID") == true, "an officer's raid, the alliance sending raids: shown")
for _, k in ipairs({ "DUNGEON", "PVP", "FARM", "SOCIAL", "OTHER" }) do
  check(Calendar:ShowsAllyShareHint(k) == false, k .. ": hidden (only a raid is an alliance raid)")
end
check(Calendar:ShowsAllyShareHint(nil) == false, "no kind: hidden")

officer = false
check(Calendar:ShowsAllyShareHint("RAID") == false, "a member who creates events: hidden")
officer = true

GuildOS.AllianceLink = linkWith(false, share(true, true))
check(Calendar:ShowsAllyShareHint("RAID") == false, "no alliance in force: hidden")

GuildOS.AllianceLink = linkWith(true, share(false, true))
check(Calendar:ShowsAllyShareHint("RAID") == false, "raids received but not sent: hidden")

GuildOS.AllianceLink = linkWith(true, share(false, false))
check(Calendar:ShowsAllyShareHint("RAID") == false, "raids neither sent nor received: hidden")

GuildOS.AllianceLink = linkWith(true, nil)
check(Calendar:ShowsAllyShareHint("RAID") == false, "a pasted code (the defaults share no raids): hidden")

GuildOS.AllianceLink = linkWith(true, { share = "broken" })
check(Calendar:ShowsAllyShareHint("RAID") == false, "a malformed share: hidden")

GuildOS.AllianceLink = nil
check(Calendar:ShowsAllyShareHint("RAID") == false, "no AllianceLink loaded: hidden")
check(Calendar.AllyShareHintFor("RAID", true, {}) == false, "a link without its readers: hidden")

-- ── The editor ──────────────────────────────────────────────────────────
local panel = read("UI/CalendarPanel.lua")
check(panel:find('cal:ShowsAllyShareHint(f.kind)', 1, true), "the editor asks the module, not its own rule")
check(select(2, panel:gsub("refreshAllyHint%(%)", "")) >= 2, "the editor refreshes the line on open and on a change of kind")
check(panel:find('L["To share this raid with your allies, open it on guildos.me."]', 1, true), "the line's string")
check(panel:find('ShowExportPopup("guildos.me", SITE_URL)', 1, true), "Copy puts the address in the copy box")
check(panel:find('local SITE_URL = "https://guildos.me/?utm_source=addon"', 1, true), "the address is guildos.me, tagged as the addon's (#624)")

for _, loc in ipairs({ "enUS", "deDE", "esES", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
  local s = read("Locales/" .. loc .. ".lua")
  local v = s:match('\nL%["To share this raid with your allies, open it on guildos%.me%."%] = "([^\n]-)"\n')
  check(v and v:find("guildos.me", 1, true), loc .. ": translated, naming guildos.me")
end

print(string.format("calendar-ally-hint: %d checks passed", checks))
