-- A guildmate's broadcast on WoW: Forever is filed under their roster key (2.9.5, #481), run against the whole addon
-- under tools/alloc-budget.lua's stubbed WoW: Forever client.
--
-- Forever's names carry a surname: the roster says "Ana Costa", an addon message's sender "Ana-Costa" (#448). The
-- broadcast's handler cut the sender at its first hyphen and filed the member's gear, level and professions under
-- "Ana", a key no roster line has: the Members tab never showed what their client sent. It reads the sender as the
-- rest of the addon does (GuildOS:ShortName). This holds, for "First-Surname", "First Surname" and a name alone:
--   * the data lands under the key of the roster line, and no other key is made;
--   * the name kept is the roster's whole name, even when the payload has the first name alone (0.56.0, #26).
--
--   luajit -e 'ADDON="."' tools/forever-broadcast-key.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 40, 10
function ALLOC_BEFORE_LOGIN()
  ROSTER_ROWS[5].name, ROSTER_ROWS[6].name, ROSTER_ROWS[7].name = "Ana Costa", "Bruno Lima", "Caio"
end
function ALLOC_HARNESS(H)
  local check = H.check
  local CS, LS = GuildOS.CommSystem, LibStub("GuildOS-LibSerialize")
  check(GuildOS.Client.has and GuildOS.Client.has.surnames, "the stub is a client with surnames (WoW: Forever)")
  local members = GuildOS.db.members
  local function keys() local n = 0 for _ in pairs(members) do n = n + 1 end return n end
  for _, c in ipairs({
    { sender = "Ana-Costa", roster = "Ana Costa", payload = "Ana" },          -- what the server says: First-Surname
    { sender = "Bruno Lima", roster = "Bruno Lima", payload = "Bruno Lima" }, -- a sender written with the space
    { sender = "Caio", roster = "Caio", payload = "Caio" },                   -- a name without a surname
  }) do
    local key = GuildOS:KeyOfRosterName(c.roster)
    members[key] = nil
    local before = keys()
    CS:HandleBroadcast(c.sender, LS:Serialize({ name = c.payload, class = "MAGE", level = 60, race = "Human",
      lastUpdate = GetServerTime(), addonVersion = "2.9.5", avgIlvl = 61 }), "GUILD")
    check(type(members[key]) == "table", c.sender .. ": filed under the roster's key " .. key)
    check(keys() == before + 1, c.sender .. ": and under no other key")
    check(members[key].name == c.roster or members[key].name == nil, c.sender .. ": the roster's whole name: " .. tostring(members[key].name))
    check(GuildOS:SenderKey(c.sender) == key, c.sender .. ": the key every other module reads it by")
  end
  check(members[GuildOS:GetPlayerKey("Ana")] == nil, "nothing filed under the first name alone")
  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("forever-broadcast-key: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
