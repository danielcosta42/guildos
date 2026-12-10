-- The login's sliced read of the companion's inbox (issue #484) is finished by whatever reads the inbox first, however
-- slow the frames. Run against the whole addon under tools/alloc-budget.lua's stubbed WoW: Forever client, with the
-- client's own timer rule: a C_Timer.After due in a frame runs in that frame, and one made inside a callback (the
-- slices' After(0)) runs in the NEXT frame, never the same one. Every frame here is FRAME_S seconds long (a long
-- loading screen, a client at a frame every few seconds), so the timers the login sets at 1, 4 and 5 seconds all come
-- in the first frames, while the slices still have rosters left. Each still sees the whole inbox:
--   * a raid session's RaidFor (RaidTracker's StartSession, one second in) finds tonight's planned raid;
--   * the raid owner's login prompt (RaidStart:OnLogin, four seconds in) knows the owned raids and arms the later ones;
--   * the officers' start (five seconds in) puts every site raid on the calendar (CalendarFromInbox, #146);
--   * the inbox is read once, and the slices left over do nothing.
--
--   luajit -e 'ADDON="."' tools/inbox-slices.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

local FRAME_S = 5
local RAIDS = 10

ALLOC_GUILD_N, ALLOC_ONLINE = 60, 20

-- ── The client's timers, frame by frame ──
local vclock = 0              -- seconds since login, this test's clock
local queue = {}              -- { at, fn, frame }
local frameNo = 0
local function after(d, fn) queue[#queue + 1] = { at = vclock + (tonumber(d) or 0), fn = fn, made = frameNo } end
local function frame()
  frameNo = frameNo + 1
  vclock = vclock + FRAME_S
  local due, keep = {}, {}
  for _, t in ipairs(queue) do
    if t.at <= vclock and t.made < frameNo then due[#due + 1] = t else keep[#keep + 1] = t end
  end
  queue = keep
  table.sort(due, function(a, b) return a.at < b.at end)
  for _, t in ipairs(due) do
    local ok, e = pcall(t.fn)
    if not ok then io.stderr:write("timer: " .. tostring(e) .. "\n") end
  end
end

local seen = {}               -- what each consumer saw
local reads = 0

function ALLOC_BEFORE_LOGIN()
  local LD = LibStub("GuildOS-LibDeflate")
  local enc = GuildOS.Companion.EncodeJson
  local function pack(prefix, t) return prefix .. ":" .. LD:EncodeForPrint(LD:CompressDeflate(enc(t))) end
  local now = GetServerTime()
  local inbox = {}
  for r = 1, RAIDS do
    local members = {}
    for i = 1, 10 do members[i] = { key = "Member" .. (i + 1), name = "Member" .. (i + 1), class = "MAGE", slot = "RANGED" } end
    inbox[#inbox + 1] = pack("GOSROST1", { fmt = "GOSROST1", v = 6, raidId = "raid-" .. r, title = "Molten Core " .. r,
      startsAt = r == 1 and now - 1800 or now + r * 86400, instance = "Molten Core", instanceKey = "mc", size = 40,
      guild = "Big Guild", members = members, owners = { GuildOS.Compat.PlayerName() } })
  end
  _G.GuildOSInbox = inbox
  _G.GuildOSInboxAck = { at = now - 1800, members = 60 }
  C_Timer.After = after   -- the client's rule, from the login on

  local Import, RS = GuildOS.CompanionImport, GuildOS.RaidStart
  local rawRead = Import.ReadInbox
  Import.ReadInbox = function(...) reads = reads + 1; return rawRead(...) end
  local rawLogin = RS.OnLogin
  RS.OnLogin = function(self, ...)
    local res = rawLogin(self, ...)
    seen.prompt = { owned = #self:Owned(), armed = self._armed and next(self._armed) ~= nil, frame = frameNo }
    return res
  end
  local rawCal = Import.CalendarFromInbox
  Import.CalendarFromInbox = function(self, ...)
    local res = rawCal(self, ...)
    seen.calendar = { raids = #(self._webRaids or {}), frame = frameNo }
    return res
  end
  local init = GuildOS.InitModules
  GuildOS.InitModules = function(self, ...)
    if self.db and self.db.settings then self.db.settings.companion = true end
    self.db.companionRaids = nil   -- nothing from a login before: only this login's inbox can answer
    local res = init(self, ...)
    -- A raid session starting a second in, as RaidTracker's ResumeAtLogin / CheckZone may.
    after(1, function()
      seen.raidFor = { id = Import:RaidFor("mc", GetServerTime()), frame = frameNo }
    end)
    return res
  end
end

function ALLOC_HARNESS(H)
  local check = H.check
  local Import = GuildOS.CompanionImport
  check(seen.raidFor == nil and seen.prompt == nil and reads == 0, "nothing ran yet: the login's timers wait for frames")
  check(Import._inboxJob ~= nil, "the login started the sliced read")
  for _ = 1, 4 do frame() end
  check(seen.raidFor and seen.raidFor.frame == 1 and seen.raidFor.id == "raid-1",
    "a raid session in the first frame finds tonight's raid: " .. tostring(seen.raidFor and seen.raidFor.id))
  check(seen.prompt and seen.prompt.frame == 1 and seen.prompt.owned == RAIDS and seen.prompt.armed,
    "the owner's prompt in the first frame knows every owned raid and arms the later ones: "
    .. tostring(seen.prompt and seen.prompt.frame) .. " " .. tostring(seen.prompt and seen.prompt.owned) .. " "
    .. tostring(seen.prompt and seen.prompt.armed))
  for _ = 1, 30 do frame() end
  check(seen.calendar and seen.calendar.raids == RAIDS, "the officers' start puts every site raid on the calendar: "
    .. tostring(seen.calendar and seen.calendar.raids))
  check(reads == 1 and Import._inboxJob == nil and Import._parsed == nil, "the inbox was read once, the slices left done")
  print(string.format("inbox-slices: %d checks passed", H.checks()))
end

dofile(ADDON .. "/tools/alloc-budget.lua")
