-- An addon message's sender on WoW: Forever is filed under the roster's key in every module (2.9.6, #482), run
-- against the whole addon under tools/alloc-budget.lua's stubbed WoW: Forever client.
--
-- Forever's names carry a surname: the roster says "Ana Costa", an addon message's sender "Ana-Costa" (#448). 2.9.5
-- read the guild broadcast right (tools/forever-broadcast-key.lua); professions, sign-ups, the loot master's UNDO and
-- awards, recipes, the journal, the founding, the LFG board, groups, birthdays, RSVPs, polls, craft orders and Winter
-- Veil still cut the sender at its first hyphen: "Ana", a key no roster line has, or the key of
-- a guildmate named "Ana" with no surname. Each now asks GuildOS:SenderKey / ShortName / SenderRealm. This holds, for
-- "Ana-Costa" (the wire form of "Ana Costa"), "Bruno Lima" (a sender with the space) and "Caio" (no surname):
--   * what the sender says of themselves lands under the key of their roster line, never under "Ana"'s;
--   * an officer's UNDO and award are taken from an officer, refused from a member, and this client's own award
--     is never recorded a second time;
--   * the guild bank, CraftNet, recruiting relays and mod alert claims tell Ana Costa from a namesake Ana, and me
--     from an officer namesake Me;
--   * on Anniversary and retail every key is the one the cut at the hyphen gave ("Name-Realm" as before), and my own
--     sender is mine on a realm spelled with a space or an apostrophe ("Me-LivingFlame", "Me-NekRosh").
--
--   luajit -e 'ADDON="."' tools/forever-sender-keys.lua
--
-- Exits 1 on the first failed check.
ADDON = ADDON or "."

ALLOC_GUILD_N, ALLOC_ONLINE = 40, 10
function ALLOC_BEFORE_LOGIN()
  -- rank 0 is the GM, 1 an officer (the default officer threshold), above that members
  local rows = {
    [1] = { "Me Rocha", 1 },     -- this client: UnitName "Me", UnitFullName "Me", "Rocha"
    [5] = { "Ana Costa", 0 },    -- the GM, and so an officer
    [6] = { "Bruno Lima", 6 },
    [7] = { "Caio", 1 },
    [8] = { "Ana", 7 },          -- a namesake of Ana Costa with no surname: where the old cut filed her
    [9] = { "Me", 1 },           -- an officer namesake of this client: the old cut took my award for theirs
    [10] = { "Duda-Outra", 3 },  -- Anniversary and retail: a guildmate of another realm
    [11] = { "Eli", 3 },
  }
  for i, r in pairs(rows) do ROSTER_ROWS[i].name, ROSTER_ROWS[i].rankIndex = r[1], r[2] end
  function UnitFullName(u) if u == "player" then return "Me", "Rocha" end return UnitName(u) end
end

function ALLOC_HARNESS(H)
  local check = H.check
  local LS = LibStub("GuildOS-LibSerialize")
  local SS, db = GuildOS.SyncService, GuildOS.db
  local now = GetServerTime()
  check(GuildOS.Client.has and GuildOS.Client.has.surnames, "the stub is a client with surnames (WoW: Forever)")
  check(GuildOS:IsOnGuildDB(), "the guild's own db is loaded")
  local function rk(roster) return GuildOS:KeyOfRosterName(roster) end
  local anaKey = rk("Ana")
  local CASES = {
    { sender = "Ana-Costa", roster = "Ana Costa" },
    { sender = "Bruno Lima", roster = "Bruno Lima" },
    { sender = "Caio", roster = "Caio" },
  }
  check(anaKey ~= rk("Ana Costa"), "Ana and Ana Costa are two members")

  -- The helpers themselves.
  for _, c in ipairs(CASES) do
    check(GuildOS:SenderKey(c.sender) == rk(c.roster), c.sender .. ": SenderKey is the roster's key")
    check(GuildOS:ShortName(c.sender) == c.roster, c.sender .. ": ShortName is the roster's name")
    check(GuildOS:SenderRealm(c.sender) == nil, c.sender .. ": no realm on Forever")
  end

  -- Professions (ProfSync): the sender's own summary, under their key, and nothing under Ana's.
  local PS = GuildOS.ProfSync
  for _, c in ipairs(CASES) do
    local key = rk(c.roster)
    check(PS:SenderKey(c.sender) == key, c.sender .. ": professions sender key " .. tostring(PS:SenderKey(c.sender)))
    db.professions[key] = nil
    PS:OnEnvelope({ act = "sum", data = { p = {} } }, c.sender)
    check(db.professions[key] ~= nil, c.sender .. ": professions filed under " .. key)
  end
  check(db.professions[anaKey] == nil, "professions: nothing filed under the namesake Ana")
  check(PS:SenderKey("Nobody-Here") == nil, "professions: a sender off the roster is refused")

  -- Core sign-ups (an officer files them): the key and the name are the roster's.
  local CM = GuildOS.CoreManager
  check(GuildOS:IsOfficer(), "this client is an officer")
  for _, c in ipairs(CASES) do
    SS.handlers["core.signup"]({ data = { coreName = "Forever Core", info = { role = "tank", note = "hi" } } }, c.sender)
    local su = CM:GetCore("Forever Core").signups[rk(c.roster)]
    check(su ~= nil, c.sender .. ": signed up under " .. rk(c.roster))
    check(su and su.name == c.roster, c.sender .. ": the sign-up's name is the roster's: " .. tostring(su and su.name))
  end
  check(CM:GetCore("Forever Core").signups[anaKey] == nil, "sign-ups: nothing under the namesake Ana")

  -- The loot master: UNDO and AWARD from an officer only, my own award once.
  local LM, LT = GuildOS.LootMaster, GuildOS.LootTracker
  local forgot, recorded = {}, {}
  local forget0, record0 = LM.ForgetAward, LT.RecordMLAward
  LM.ForgetAward = function(who) forgot[#forgot + 1] = who end
  LT.RecordMLAward = function(_, e) recorded[#recorded + 1] = e.player end
  local link = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
  local function loot(sender)
    forgot, recorded = {}, {}
    LM:OnAddonMessage(LM.PREFIX, "UNDO|Eli|19019|" .. now, "RAID", sender)
    LM:OnAddonMessage(LM.PREFIX, "AWARD|Eli|19019|4|MC|" .. link, "RAID", sender)
    return #forgot, #recorded
  end
  for _, s in ipairs({ "Ana-Costa", "Caio" }) do
    local f, r = loot(s)
    check(f == 1, s .. ": an officer's UNDO is taken")
    check(r == 1, s .. ": an officer's award is recorded")
  end
  for _, s in ipairs({ "Bruno Lima", "Bruno-Lima", "Ana" }) do
    local f, r = loot(s)
    check(f == 0 and r == 0, s .. ": a member's UNDO and award are refused")
  end
  check(GuildOS.Compat.PlayerName() == "Me Rocha", "this client is Me Rocha")
  local f, r = loot("Me-Rocha")
  check(f == 0 and r == 0, "my own UNDO and award are not taken again (the officer namesake Me is somebody else)")
  f, r = loot("Me")
  check(f == 1 and r == 1, "the officer named Me is not me")
  check(LM._FromMe("Me-Rocha") and not LM._FromMe("Me"), "my own messages, by key")
  check(LM:SenderRaidIndex("Ana-Costa") == nil, "nobody in a raid that is not one")
  LM.ForgetAward, LT.RecordMLAward = forget0, record0

  -- Recipes (the Anniversary path: here with the profession model put aside).
  local RT, P = GuildOS.RecipeTracker, GuildOS.Professions
  GuildOS.Professions = nil
  for _, c in ipairs(CASES) do
    RT:HandleIncoming(c.sender, LS:Serialize({ prof = "Alchemy", recipes = { 2329 } }))
    check(type(RT:Store()[rk(c.roster)]) == "table", c.sender .. ": recipes filed under " .. rk(c.roster))
  end
  check(RT:Store()[anaKey] == nil, "recipes: nothing under the namesake Ana")
  GuildOS.Professions = P

  -- The journal: an entry about the sender, from the sender, is kept.
  for i, c in ipairs(CASES) do
    local id = "fsk-" .. i
    SS.handlers["journal"]({ act = "add", data = { entry = { id = id, subjectKey = rk(c.roster), at = now,
      type = "member.level60", data = {} } } }, c.sender)
    local kept = false
    for _, e in ipairs(db.journal.entries) do if e.id == id then kept = e.subjectKey == rk(c.roster) end end
    check(kept, c.sender .. ": the journal keeps their own entry")
  end

  -- The founding: a member's join under their key; the GM's suggestion is the GM's.
  local Fo = GuildOS.Founding
  for _, c in ipairs(CASES) do
    SS.handlers["foundingSelf"]({ act = "join", data = { joinedAt = Fo.FIRST_DAY + 86400 } }, c.sender)
    check(db.foundingJoins[rk(c.roster)] ~= nil, c.sender .. ": founding join under " .. rk(c.roster))
  end
  check(db.foundingJoins[anaKey] == nil, "founding: nothing under the namesake Ana")
  Fo:OnSync({ act = "suggest", data = { foundedAt = Fo.FIRST_DAY } }, "Ana-Costa")
  check(db.foundingSuggested and db.foundingSuggested.by == rk("Ana Costa"), "founding: suggested by the GM's key")

  -- The LFG board and groups.
  local LFG, G = GuildOS.LFGBoard, GuildOS.Groups
  db.lfgBoard, db.lfgGroups = db.lfgBoard or {}, db.lfgGroups or {}
  for _, c in ipairs(CASES) do
    LFG:HandleEntry(c.sender, LS:Serialize({ role = "tank", roles = "t", ttl = 3600, age = 0, note = "lfg" }), "GUILD")
    check(db.lfgBoard[rk(c.roster)] ~= nil, c.sender .. ": LFG listing under " .. rk(c.roster))
    G:HandleGroup(c.sender, LS:Serialize({ act = "deadmines", need = { D = 2 }, n = 2, max = 5, ttl = 3600, age = 0 }), "GUILD")
    check(db.lfgGroups[rk(c.roster)] ~= nil, c.sender .. ": group under " .. rk(c.roster))
  end
  check(db.lfgBoard[anaKey] == nil and db.lfgGroups[anaKey] == nil, "LFG and groups: nothing under the namesake Ana")

  -- Birthdays: a member sets their own; an officer anybody's.
  local B = GuildOS.Birthdays
  for _, s in ipairs({ "Bruno-Lima", "Bruno Lima", "Ana-Costa", "Caio" }) do
    local key = GuildOS:SenderKey(s)
    db.birthdays = db.birthdays or {}
    db.birthdays[key] = nil
    B:OnSync({ act = "set", data = { list = { { k = key, d = 12, m = 3, at = now } } } }, s)
    check(db.birthdays[key] and db.birthdays[key].d == 12, s .. ": their own birthday kept under " .. key)
  end
  db.birthdays[rk("Eli")] = nil
  B:OnSync({ act = "set", data = { list = { { k = rk("Eli"), d = 1, m = 1, at = now } } } }, "Bruno-Lima")
  check(db.birthdays[rk("Eli")] == nil, "birthdays: a member sets nobody else's")
  B:OnSync({ act = "set", data = { list = { { k = rk("Eli"), d = 1, m = 1, at = now } } } }, "Ana-Costa")
  check(db.birthdays[rk("Eli")] ~= nil, "birthdays: the officer Ana Costa sets anybody's")

  -- RSVPs and poll votes: under the key my own answer has.
  local Cal, Po = GuildOS.Calendar, GuildOS.Polls
  Cal:GetEvents()["fsk-ev"] = { id = "fsk-ev", title = "Raid", rsvps = {}, canceled = false }
  Po:GetList()["fsk-poll"] = { id = "fsk-poll", votes = {} }
  for _, c in ipairs(CASES) do
    SS.handlers["event"]({ act = "rsvp", data = { id = "fsk-ev", status = "yes" } }, c.sender)
    local rs = Cal:GetEvents()["fsk-ev"].rsvps[rk(c.roster)]
    check(rs and rs.name == c.roster, c.sender .. ": RSVP under " .. rk(c.roster) .. " as " .. tostring(rs and rs.name))
    SS.handlers["poll"]({ act = "vote", data = { id = "fsk-poll", opt = 1 } }, c.sender)
    check(Po:GetList()["fsk-poll"].votes[rk(c.roster)] == 1, c.sender .. ": poll vote under " .. rk(c.roster))
  end
  check(Cal:GetEvents()["fsk-ev"].rsvps[anaKey] == nil, "RSVPs: nothing under the namesake Ana")
  Cal:GetEvents()["fsk-ev"], Po:GetList()["fsk-poll"] = nil, nil

  -- Craft orders and Winter Veil: the key they act on is the sender's roster key.
  local CO, WV = GuildOS.CraftOrders, GuildOS.WinterVeil
  local seen
  local merge0, local0 = CO.Merge, GuildOS.LocalMemberKey
  CO.Merge = function(_, _, by) seen = by end
  for _, c in ipairs(CASES) do
    seen = nil
    CO:OnEnvelope({ act = "have", data = { l = {} } }, c.sender)
    check(seen == rk(c.roster), c.sender .. ": craft orders from " .. tostring(seen))
    local first
    GuildOS.LocalMemberKey = function(self, k) if first == nil then first = k end return local0(self, k) end
    WV:OnEnvelope({ act = "join", data = { k = rk(c.roster), at = now } }, c.sender)
    GuildOS.LocalMemberKey = local0
    check(first == rk(c.roster), c.sender .. ": Winter Veil from " .. tostring(first))
  end
  CO.Merge = merge0

  -- The guild bank: one member's requests are theirs alone, and my own ask is not answered.
  local GB = GuildOS.GuildBank
  check(not GB:SameName("Ana-Costa", "Ana"), "guild bank: Ana Costa is not the namesake Ana")
  check(GB:SameName("Ana-Costa", "Ana Costa"), "guild bank: Ana-Costa is Ana Costa")
  check(GB:IsMe("Me-Rocha") and GB:IsMe("Me Rocha") and not GB:IsMe("Me"), "guild bank: Me-Rocha is me, the officer Me is not")
  local reqs = GB:Store().requests
  GB:OnRequestSync({ act = "new", data = { id = "FSK1", item = 13444, n = 5 } }, "Ana-Costa")
  check(reqs.FSK1 and GB:SameName(reqs.FSK1.who, "Ana Costa"), "guild bank: Ana Costa's request is hers")
  GB:OnRequestSync({ act = "set", data = { id = "FSK1", st = "cancelled", at = now } }, "Ana")
  check(reqs.FSK1.st == "open", "guild bank: the namesake Ana cannot cancel Ana Costa's request")
  GB:OnRequestSync({ act = "set", data = { id = "FSK1", st = "cancelled", at = now } }, "Ana-Costa")
  check(reqs.FSK1.st == "cancelled", "guild bank: Ana Costa cancels her own")
  reqs.FSK1 = nil

  -- CraftNet: my own query is not answered by me, and two Anas are two crafters.
  local CN, mesh0, queue0, crafts0 = GuildOS.CraftNet, _G.ChehulMesh, GuildOS.WhisperQueue, RT.LocalCrafts
  local whispered = {}
  _G.ChehulMesh = { Whisper = function(_, _, _, to) whispered[#whispered + 1] = to; return true end }
  GuildOS.WhisperQueue = nil
  RT.LocalCrafts = function() return "Alchemy" end
  CN:OnMessage(table.concat({ CN.PROTO, "Q", 13444, "q1" }, "|"), "Me-Rocha", "GUILD")
  check(#whispered == 0, "craftnet: my own query is not answered")
  CN:OnMessage(table.concat({ CN.PROTO, "Q", 13444, "q1" }, "|"), "Ana-Costa", "GUILD")
  check(#whispered == 1, "craftnet: Ana Costa's query is answered")
  CN.active.fsk = { itemId = 13444, results = {}, ts = 0 }
  for _, s in ipairs({ "Ana-Costa", "Ana-Lima", "Me-Rocha", "Caio" }) do
    CN:OnMessage(table.concat({ CN.PROTO, "A", 13444, "fsk", "Alchemy" }, "|"), s, "WHISPER")
  end
  local res = CN.active.fsk.results
  check(res["Ana Costa"] and res["Ana Lima"] and res.Caio and not res.Ana and not res["Me Rocha"],
    "craftnet: Ana Costa and Ana Lima are two answers, mine none")
  CN.active.fsk = nil
  _G.ChehulMesh, GuildOS.WhisperQueue, RT.LocalCrafts = mesh0, queue0, crafts0

  -- Recruiting: a relayed ad from a guildmate with a surname is a guildmate's.
  local R = GuildOS.Recruitment
  check(R:_IsGuildmate("Ana-Costa") and R:_IsGuildmate("Caio"), "recruiting: Ana-Costa is a guildmate")
  check(not R:_IsGuildmate("Ana-Lima"), "recruiting: Ana-Lima is not")

  -- Mod alerts: an officer's claim is theirs, mine is mine, never the officer namesake Me's.
  local MA = GuildOS.ModAlerts
  for _, c in ipairs({ { "Me-Rocha", nil }, { "Ana-Costa", "Ana Costa" }, { "Me", "Me" } }) do
    local k = ("%08x"):format(#c[1] + 0xabc)   -- one claim key each sender
    MA.claims[k] = nil
    MA:OnClaim({ act = "claim", data = { k = k } }, c[1])
    local held = MA.claims[k]
    check((held and held.by) == c[2], c[1] .. ": mod alert claim by " .. tostring(held and held.by))
  end

  -- Anniversary and retail: every key is what the cut at the first hyphen gave, realm and all.
  local client = GuildOS.Client
  local saved = { isAnniversary = client.isAnniversary, isRetail = client.isRetail, surnames = client.has.surnames }
  local function oldKey(sender, orRealm)   -- the cut every site made before 2.9.6
    local short = sender:match("^([^-]+)") or sender
    return GuildOS:GetPlayerKey(short, sender:match("-(.+)$") or (orRealm and GetRealmName() or nil))
  end
  for _, game in ipairs({ "anniversary", "retail" }) do
    client.has.surnames, client.isAnniversary, client.isRetail = false, game == "anniversary", game == "retail"
    check(GuildOS:RealmBound(), game .. ": keys carry a realm")
    for _, s in ipairs({ "Duda-Outra", "Eli", "Eli-Forever", "Ana-Costa" }) do
      local key = GuildOS:SenderKey(s)
      check(key == oldKey(s) and key == oldKey(s, true), game .. ": " .. s .. " keeps its key " .. tostring(oldKey(s)))
      check(key == GuildOS:KeyOfRosterName(s), game .. ": " .. s .. " is the roster line's key")
      check(GuildOS:ShortName(s) == (s:match("^([^-]+)") or s), game .. ": " .. s .. " short name as before")
      check(GuildOS:SenderRealm(s) == s:match("-(.+)$"), game .. ": " .. s .. " realm as before")
    end
    check(GuildOS:SenderKey("Duda-Outra") == "Duda-Outra", game .. ": Name-Realm is the key byte for byte")
    -- And through the modules: the professions, the LFG board and a sign-up land where they always did.
    check(PS:SenderKey("Duda-Outra") == "Duda-Outra", game .. ": professions of Duda-Outra")
    check(PS:SenderKey("Eli") == oldKey("Eli"), game .. ": professions of Eli")
    SS.handlers["core.signup"]({ data = { coreName = "Forever Core", info = {} } }, "Duda-Outra")
    local su = CM:GetCore("Forever Core").signups["Duda-Outra"]
    check(su and su.name == "Duda", game .. ": Duda-Outra's sign-up, named Duda")
    local lfgKey = oldKey("Duda-Outra", true)
    db.lfgBoard[lfgKey] = { ts = now, ttl = 60 }
    LFG:HandleEntry("Duda-Outra", LS:Serialize({ clear = true }), "GUILD")
    check(db.lfgBoard[lfgKey] == nil, game .. ": Duda-Outra's listing is the one taken down")
  end
  -- Anniversary realms with a space or an apostrophe: the sender spells them without, the key with. My own award
  -- is still mine (the officer namesake "Me" of the roster would otherwise pass for its sender).
  client.has.surnames, client.isAnniversary, client.isRetail = false, true, false
  local realm0, norm0 = GetRealmName, GetNormalizedRealmName
  for _, r in ipairs({ { "Living Flame", "LivingFlame" }, { "Nek'Rosh", "NekRosh" } }) do
    GetRealmName = function() return r[1] end
    GetNormalizedRealmName = function() return r[2] end
    local wire = "Me-" .. r[2]
    check(GuildOS.Compat.PlayerName() == "Me", r[1] .. ": Anniversary's PlayerName is Me")
    check(GuildOS:IsMySender(wire) and GuildOS:IsMySender("Me") and GuildOS:IsMySender("Me-" .. r[1]),
      r[1] .. ": " .. wire .. ", Me and Me-" .. r[1] .. " are me")
    check(not GuildOS:IsMySender("Me-Outra") and not GuildOS:IsMySender("Mee-" .. r[2]), r[1] .. ": another realm's Me is not")
    check(GB:IsMe(wire) and GB:IsMe(GuildOS:GetPlayerKey("Me")), r[1] .. ": the guild bank knows my sender and my key")
    check(LM._FromMe(wire), r[1] .. ": the loot master knows my own message")
    forgot, recorded = {}, {}
    LM.ForgetAward = function(who) forgot[#forgot + 1] = who end
    LT.RecordMLAward = function(_, e) recorded[#recorded + 1] = e.player end
    LM:OnAddonMessage(LM.PREFIX, "AWARD|Eli|19019|4|MC|" .. link, "RAID", wire)
    check(#recorded == 0, r[1] .. ": my own award is not recorded a second time")
    LM.ForgetAward, LT.RecordMLAward = forget0, record0
  end
  GetRealmName, GetNormalizedRealmName = realm0, norm0
  client.isAnniversary, client.isRetail, client.has.surnames = saved.isAnniversary, saved.isRetail, saved.surnames

  check(#H.errors() == 0, "no handler raised: " .. tostring(H.errors()[1]))
  print(string.format("forever-sender-keys: %d checks passed", H.checks()))
  os.exit(0)
end
dofile(ADDON .. "/tools/alloc-budget.lua")
