-- The alliance's screens (specs/salao/alianca.md §3.5, audit #448), run against the real
-- Modules/Alliance.lua, Modules/AllianceChat.lua and UI/AlliancePanel.lua with stubbed frames.
--
-- Proves:
--   * Salão › Alliance names the alliance and its guilds as the code and the channel tell, ours
--     marked, who of them is on now with the note that it is a best effort, the alliance room and
--     the shared /g's switch; with no alliance it says so and where alliances live now;
--   * the raids open to the alliance show only once the site's hook has some;
--   * with the site's code in force: the alliance's name and its guilds from the directory with how many
--     it lists, the open raids with where, who leads, "as of" and that signing up is on the site or in
--     Discord; Officers' Room › Alliance says "From guildos.me", managed there, with no paste field; a
--     pasted code or another key version gets none of the block; the guilds blocked here (review A);
--   * Officers' Room › Alliance offers the code by hand with the line that it is the chat only, and
--     the alliance's bans only while the guild has an alliance on guildos.me (audit B7);
--   * the rooms open the two screens, the officers' one in the Officers' Room only;
--   * the Manage tab, its founding, ambassador and code sections are gone.
--
--   luajit -e 'ADDON="."' tools/alliance-panel.lua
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
  local fh = assert(io.open(ADDON .. "/" .. path, "rb"))
  local s = fh:read("*a")
  fh:close()
  return s
end

-- A frame that takes any call; texts and shown states are kept.
local Frame = {}
Frame.__index = function(_, k)
  return Frame[k] or function(self) return self end
end
local all = {}
function Frame.new(parent)
  local f = setmetatable({ children = {}, shown = true, scripts = {} }, Frame)
  if parent and parent.children then parent.children[#parent.children + 1] = f; f.__parent = parent end
  all[#all + 1] = f
  return f
end
function Frame:GetWidth() return 700 end
function Frame:GetHeight() return 400 end
function Frame:GetStringWidth() return 40 end
function Frame:GetStringHeight() return 12 end
function Frame:IsVisible() return true end
function Frame:IsShown() return self.shown end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
function Frame:SetScript(k, fn) self.scripts[k] = fn end
function Frame:HookScript(k, fn) self.scripts[k] = fn end
-- Moved under another frame (a card's Flow holds its buttons): the walk then follows the new parent.
function Frame:SetParent(p)
  local old = rawget(self, "__parent")
  if old then
    for i, c in ipairs(old.children) do if c == self then table.remove(old.children, i) break end end
  end
  self.__parent = p
  if p and p.children then p.children[#p.children + 1] = self end
end
function Frame:HasFocus() return false end
function Frame:CreateTexture() return Frame.new(self) end
function Frame:CreateFontString() return Frame.new(self) end
function CreateFrame(_, _, parent) return Frame.new(parent) end

local NOW = 1794000000
function GetServerTime() return NOW end
time = function() return NOW end
function date(...) return os.date(...) end
function strtrim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function GetGuildInfo() return "Guilda A", "Officer", 1 end
function GetNumGuildMembers() return 0 end
function GetRealmName() return "Realm" end
function Ambiguate(name) return (tostring(name):gsub("%-.*$", "")) end

local officer = true
GuildOS = {
  L = setmetatable({}, { __index = function(_, k) return k end }),
  Colors = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, a = 1 } end }),
  Compat = { After = function() end, PlayerName = function() return "Ana" end },
  db = { members = {} },
}
function GuildOS:IsOfficer() return officer end
function GuildOS:SafeCall(fn, ...) return true, fn(...) end
function GuildOS:SanitizeUserText(t) return tostring(t or "") end
function GuildOS:SetTitleText(fs, t) fs:SetText(t) end   -- Core/Data.lua's, the face aside
function GuildOS:GetPlayerKey(n, r) return n .. "-" .. r end
function GuildOS:LocalDate(fmt, ts) return os.date(fmt, ts) end
function GuildOS:DateText(ts, rest) return os.date("%d/%m" .. (rest or ""), ts) end   -- Core/Utils.lua's, day first
function GuildOS:GetClassColor() return 1, 1, 1 end
function GuildOS:Print() end
function GuildOS.FoldCase(x) return tostring(x or ""):lower() end
function GuildOS.SameGuildName(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end
GuildOS.UI = setmetatable({ GAP = 8, SCROLL_GUTTER = 22 }, { __index = function(_, name)
  return function(_, parent, text)
    local f = Frame.new(type(parent) == "table" and parent or nil)
    f.helper = name
    f.label = Frame.new(f)
    if name == "CreateScrollFrame" then return f, Frame.new(f) end
    if name == "CreateCard" then f.title = Frame.new(f); f.title.text = text; f.ink = { r = 0, g = 0, b = 0 }; return f end
    if type(text) == "string" then
      if name == "CreateButton" or name == "CreateTab" then f.label.text = text else f.text = text end
    end
    return f
  end
end })
function GuildOS.UI:CollapsibleSubBar(host) host.SetSubBarShown = function() end end
function GuildOS.UI:MakeResponsive() end

dofile(ADDON .. "/Modules/Alliance.lua")
dofile(ADDON .. "/Modules/AllianceChat.lua")
local A, Chat = GuildOS.Alliance, GuildOS.AllianceChat
Chat:Prefs()

local pact, siteSays, joinErr = nil, false, nil
-- The leader's switches (site spec 123), as AllianceLink:Shares answers them: everything received unless a check
-- says otherwise.
local ITEMS = { "chat", "room", "raids", "directory", "crafters", "candidates", "bans", "map" }
local shareOn = {}
for _, item in ipairs(ITEMS) do shareOn[item] = { send = item == "chat" or item == "room", recv = true } end
GuildOS.AllianceLink = {
  Shares = function(_, item, dir) local v = shareOn[item]; return v ~= nil and v[dir] == true end,
  ShareLists = function(self)
    local s, r = {}, {}
    for _, item in ipairs(ITEMS) do
      if item ~= "candidates" then
        if self:Shares(item, "send") then s[#s + 1] = item end
        if self:Shares(item, "recv") then r[#r + 1] = item end
      end
    end
    return s, r
  end,
  Pact = function() return pact end,
  Active = function() return pact ~= nil end,
  ChannelName = function() return pact and "GOSANUCLEO" end,
  Config = function()
    return pact and { tag = "NUCLEO", key = "Kx7Pq2Lm9Z", open = true, line = "GOS=NUCLEO:Kx7Pq2Lm9Z", guilds = {}, order = {},
                      site = pact.site, name = pact.site and pact.name or nil, version = pact.version }
  end,
  Suggest = function() return pact and "GOS=NUCLEO:Kx7Pq2Lm9Z" end,
  Parse = function() return { tag = "NUCLEO" } end,
  -- What the companion's block says (nil: none to read), and why the channel was refused (#449).
  SiteCode = function() return siteSays end,
  JoinError = function() return joinErr end,
  JoinErrorText = function(e) return "Refused: " .. e.reason .. ". The fix." end,
}
local siteAlliance, bans = false, nil
GuildOS.BanList = {
  AllianceBans = function() return bans end,
  HasSiteAlliance = function() return siteAlliance end,
  AllianceLine = function(b) return "Banned in " .. b.guild .. " for " .. b.reason end,
}

-- The management desk (#617): the real module, on a guild block the test writes.
local gm = false
local inbox = {}
function GuildOS:IsGuildMaster() return gm end
function GuildOS:StillOnGuildDB() return true end
function GuildOS:Utf8Len(x) return #x end
function GuildOS.Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v or nil end
GuildOS.AllianceLink.CoversFamily = function() return false end
GuildOS.AllianceLink.Share = function() return shareOn end
local dialogs = {}
GuildOS.Dialogs = {}
function GuildOS:ShowDialog(which, a, _, data) dialogs[#dialogs + 1] = { which = which, arg = a, data = data } end
-- A checkbox that keeps its state (the panel reads and sets it).
function GuildOS.UI:CreateCheckbox(parent, text)
  local f = Frame.new(parent)
  f.label = Frame.new(f)
  f.label.text = text ~= "" and text or nil
  local cb = Frame.new(f)
  cb.checked, cb.enabled = false, true
  function cb:SetChecked(v) self.checked = v and true or false end
  function cb:GetChecked() return self.checked end
  function cb:Enable() self.enabled = true end
  function cb:Disable() self.enabled = false end
  function cb:Click() self.checked = not self.checked; if self.onChanged then self:onChanged(self.checked) end end
  f.checkbox = cb
  return f
end
dofile(ADDON .. "/Modules/AllianceDesk.lua")
GuildOS.CompanionImport = { GuildBlock = function() return inbox end }

dofile(ADDON .. "/UI/Spacing.lua"); rawset(GuildOS.UI, "SP", GuildOS.Spacing)   -- the spacing standard (#449)
dofile(ADDON .. "/UI/Forms.lua")
dofile(ADDON .. "/UI/AlliancePanel.lua")
local parent = Frame.new(nil)
GuildOS:CreateAlliancePanel(parent, nil)
check(type(parent.SelectSub) == "function" and parent.subPanels.hall and parent.subPanels.setup and parent.subPanels.manage,
  "the panel builds its two screens and exposes them")

-- Every text drawn under a frame, for the checks.
local function texts(root)
  local out = {}
  local function walk(f)
    if f.shown ~= false then
      if type(f.text) == "string" then out[#out + 1] = f.text end
      for _, c in ipairs(f.children) do walk(c) end
    end
  end
  walk(root)
  return table.concat(out, "\n")
end
local hall, setup = parent.subPanels.hall.panel, parent.subPanels.setup.panel

-- ── 1. No alliance ─────────────────────────────────────────────────────
parent.SelectSub("hall")
local t = texts(hall)
check(t:find("This guild is not in an alliance yet.", 1, true) and t:find("Create, invite and leave under Alliance › Manage (the guild master or an officer with the permission), or on guildos.me.", 1, true),
  "no alliance: the Salão says so, and where alliances live now")
check(not t:find("Alliance room", 1, true), "and shows no room")
-- No block to read (a member without the companion): the code may be on its way (#449).
siteSays = nil
parent.SelectSub("hall")
t = texts(hall)
check(t:find("the code arrives when an officer who runs the companion is online", 1, true),
  "no companion block: the Salão says where the code comes from")
parent.SelectSub("setup")
check(texts(setup):find("No alliance set up for this guild.\nIf the guild is in an alliance on guildos.me", 1, true),
  "and the Officers' Room too")
siteSays = false

-- ── 2. Salão › Alliance ────────────────────────────────────────────────
pact = { source = "link", tag = "NUCLEO", name = "NUCLEO", open = true,
         guilds = { ["Guilda A"] = {}, ["Guilda B"] = {}, ["Guilda C"] = {} } }
A:Heard("Bob", "Guilda B")   -- as AllianceLink names a speaker (Link.Speaker: no own realm)
A:Heard("Gui", "Guilda A")   -- ours: never counted as an ally on now
parent.SelectSub("hall")
t = texts(hall)
check(t:find("NUCLEO", 1, true), "the alliance's name")
check(t:find("Guilda A|r (you)", 1, true) and t:find("Guilda B|r", 1, true) and t:find("Guilda C|r", 1, true),
  "its guilds, ours marked")
check(t:find("Guilda B|r |cffffffff1 online", 1, true) and not t:find("Guilda C|r |cff", 1, true), "how many of an allied guild are seen on")
check(t:find("Online now", 1, true) and t:find("Bob |cff", 1, true) and not t:find("Gui |cff", 1, true),
  "who is on now, never ours")
check(t:find("Best effort: only who spoke on the alliance channel or runs GuildOS is seen.", 1, true),
  "saying it is a best effort")
check(t:find("Alliance room", 1, true), "the alliance room")
check(t:find("This guild sends: the shared /g, the alliance room.", 1, true)
  and t:find("This guild receives: the shared /g, the alliance room, open raids, the directory, crafters, bans, positions on the map.", 1, true),
  "what this guild sends and receives, as the site set it (site spec 123)")
shareOn.chat.send, shareOn.room.send = false, false
for _, item in ipairs(ITEMS) do shareOn[item].recv = false end
parent.SelectSub("hall")
t = texts(hall)
check(t:find("This guild sends: nothing.", 1, true) and t:find("This guild receives: nothing.", 1, true), "and nothing, said so")
parent.SelectSub("setup")
check(texts(setup):find("This guild sends: nothing.", 1, true), "the Officers' Room says it too")
shareOn.chat.send, shareOn.room.send = true, true
for _, item in ipairs(ITEMS) do shareOn[item].recv = true end
parent.SelectSub("hall")
t = texts(hall)
check(t:find("apart from /g. Every member of every allied guild can read it.", 1, true), "what the room is, under its title")
check(t:find("connecting...", 1, true), "joining: the room says connecting")
joinErr = { name = "GOSANUCLEO", reason = "WRONG_PASSWORD" }
parent.SelectSub("hall")
check(texts(hall):find("Refused: WRONG_PASSWORD. The fix.", 1, true) and not texts(hall):find("connecting...", 1, true),
  "a channel the server refused: said with its fix (#449)")
parent.SelectSub("setup")
check(texts(setup):find("Refused: WRONG_PASSWORD. The fix.", 1, true), "in the Officers' Room too")
joinErr = nil
parent.SelectSub("hall")
t = texts(hall)
check(t:find("Allied /g: shown", 1, true), "and the shared /g's switch, on by default")
check(not t:find("Open raids", 1, true), "no open raids until the site sends some")
local gchat
for _, f in ipairs(all) do local l = rawget(f, "label"); if l and l.text == "Allied /g: shown" then gchat = f end end
check(gchat and gchat.scripts.OnClick, "the switch is a button")
gchat.scripts.OnClick()
check(Chat:Route("alliance") == "off" and gchat.label.text == "Allied /g: hidden", "a click turns the shared /g off")
gchat.scripts.OnClick()
check(Chat:Prefs().guildBridge == true, "and on again")

-- The site's open raids (GOSALLY1's hook): shown once there are some.
local ownRaids = A.OpenRaids
A.OpenRaids = function() return { { guild = "Guilda B", title = "Karazhan", when = NOW + 3600, going = 7, size = 10 } } end
parent.SelectSub("hall")
t = texts(hall)
check(t:find("Open raids", 1, true) and t:find("Karazhan (7/10)", 1, true), "an open raid, with how many are going")
A.OpenRaids = ownRaids   -- back to the module's own (an empty list)
check(#A:OpenRaids() == 0, "the hook answers nothing by itself")

-- ── 3. Officers' Room › Alliance ───────────────────────────────────────
parent.SelectSub("setup")
t = texts(setup)
check(t:find("Active: NUCLEO, 3 guilds.", 1, true), "the code in force")
-- The setup is a parchment card titled with what it is (specs/salao/fase3.md).
check(read("UI/AlliancePanel.lua"):find('board:Card(L["Alliance code"]', 1, true), "under the card's title, Alliance code")
check(t:find("Chat only: the shared /g and the alliance room. Members, crafters, raids and bans come from guildos.me.", 1, true),
  "pasted by hand, it is the chat only, and the rest comes from the site")
check(t:find("Save for the guild", 1, true) and t:find("Generate", 1, true), "the field to paste it, and its buttons")
check(not t:find("The alliance's bans", 1, true), "B7: no alliance on guildos.me, no alliance's bans")
siteAlliance = true
parent.SelectSub("setup")
t = texts(setup)
check(t:find("The alliance's bans", 1, true) and t:find("No bans from the alliance.", 1, true),
  "with one, the alliance's bans, none yet")
bans = { { name = "Thrall", guild = "Guilda B", reason = "ninja" } }
parent.SelectSub("setup")
t = texts(setup)
check(t:find("Thrall", 1, true) and t:find("Banned in Guilda B for ninja", 1, true) and not t:find("No bans from the alliance.", 1, true),
  "each ban with the guild that banned and why")
officer = false
parent.SelectSub("setup")
t = texts(setup)
check(not t:find("The alliance's bans", 1, true) and not t:find("Save for the guild", 1, true), "a member sees neither")
officer = true

-- ── 3b. The site's code in force (alianca.md §3.2, §3.5) ───────────────
local allyBlock = {
  at = NOW - 1800, alliance = { name = "Pacto do Sul", tag = "NUCLEO", version = 2 },
  guilds = { { name = "Guilda A", self = true, members = {} },
             { name = "Guilda B", members = { { key = "Bob", name = "Bob", class = "MAGE", level = 70 },
                                              { key = "Bea", name = "Bea", class = "PRIEST", level = 70 } } },
             { name = "Guilda E", members = { { key = "Edu", name = "Edu", class = "ROGUE", level = 60 } } } },
  raids = { { id = "r1", guild = "Guilda B", title = "Gruul", where = "Gruul's Lair", startsAt = NOW + 7200,
              size = 25, lead = "Bob-Realm", going = 11 },
            { id = "r0", guild = "Guilda E", title = "Ontem", startsAt = NOW - 4 * 3600, size = 10, going = 2 } },
}
GuildOS.CompanionImport = { AllianceBlock = function() return allyBlock end }
pact.blocked = {}
check(#A:Directory() == 0 and #A:OpenRaids() == 0, "a pasted code gets none of the site's block: the chat only (§3.3)")
pact.site, pact.name, pact.version = true, "Pacto do Sul", 2
parent.SelectSub("hall")
t = texts(hall)
check(t:find("Pacto do Sul [NUCLEO]", 1, true), "Salão › Alliance names the alliance as the site does")
check(t:find("Guilda E|r", 1, true) and t:find("Guilda B|r |cffffffff(2 in the directory)", 1, true),
  "and its guilds from the directory, one nobody heard on the channel included, with how many it lists")
check(t:find("Gruul (11/25)", 1, true) and t:find("Gruul's Lair", 1, true) and t:find("led by Bob", 1, true)
  and not t:find("Ontem", 1, true), "the open raids: where, who leads, how many go; one long begun is not")
check(t:find("(as of ", 1, true) and t:find("Sign up in Discord or on the website.", 1, true),
  "as of when the site built them, and that signing up is on the site or in Discord")
pact.version = 3
check(#A:OpenRaids() == 0 and #A:Directory() == 0, "a block of another key version is not this alliance's")
pact.version = 2
check(A:Block("Guilda B"))
check(#A:OpenRaids() == 0 and #A:Directory() == 1, "a blocked guild's raids and members are left out")
check(A:Unblock("Guilda B") and #A:Directory() == 2, "and back once unblocked")

parent.SelectSub("setup")
t = texts(setup)
check(t:find("From guildos.me: Pacto do Sul [NUCLEO]", 1, true) and t:find("This alliance is managed on guildos.me", 1, true),
  "Officers' Room › Alliance: From guildos.me, with the alliance's name, managed there")
check(not t:find("Save for the guild", 1, true) and not t:find("Generate", 1, true) and not t:find("Chat only:", 1, true),
  "and no field to paste a code")
check(t:find("The alliance's bans", 1, true), "the alliance's bans stay")
-- Blocking a guild here (review A).
check(t:find("Ignore a guild locally", 1, true) and t:find("Lines from a blocked guild are not shown on this account.", 1, true),
  "the block list, empty")
local blockBox, blockBtn, unblockBtn
for _, f in ipairs(all) do
  local l = rawget(f, "label")
  if l and l.text == "Block" then blockBtn = f elseif l and l.text == "Unblock" then unblockBtn = f end
end
for _, f in ipairs(all) do if f.helper == "CreateInput" and f.scripts and blockBtn and f ~= blockBtn then blockBox = f end end
GuildOS.AllianceChat._Notify = function() end
A.Block = function(_, g) pact.blocked[g] = true; return true end
A.Unblock = function(_, g) pact.blocked[g] = nil; return true end
blockBox:SetText("Guilda E")
blockBtn.scripts.OnClick()
t = texts(setup)
check(pact.blocked["Guilda E"] and t:find("Blocked: Guilda E", 1, true), "Block adds the guild, and the list says it")
blockBox:SetText("Guilda E")
unblockBtn.scripts.OnClick()
check(not pact.blocked["Guilda E"], "Unblock lifts it")
pact.site, pact.name, pact.version = nil, "NUCLEO", nil
GuildOS.CompanionImport = nil

-- ── 5. Manage (#617) ───────────────────────────────────────────────────
local Desk = GuildOS.AllianceDesk
local manage = parent.subPanels.manage.panel
local parts = manage.deskParts
GuildOS.CompanionImport = { GuildBlock = function() return inbox end }
-- A shown button under a frame, by its label.
local function button(root, label)
  local found
  local function walk(f)
    if found or f.shown == false then return end
    local lb = rawget(f, "label")
    if type(lb) == "table" and lb.text == label and f.scripts.OnClick then found = f return end
    for _, c in ipairs(f.children) do walk(c) end
  end
  walk(root)
  return found
end
local function ops() local out = {} for _, r in ipairs(Desk:Store().list) do out[#out + 1] = r.op end return table.concat(out, ",") end
-- No alliance, a member: what an alliance is, and who decides; no button to press.
pact, siteSays = nil, false
gm = false
parent.SelectSub("manage")
t = texts(manage)
check(t:find("This guild is not in an alliance yet. An alliance joins independent guilds, up to 16", 1, true)
  and t:find("Ask your guild master, or an officer with the permission, to create or accept an alliance.", 1, true), "Manage, no alliance: what it is and who decides")
check(not button(manage, "Create alliance"), "a member gets no Create (read-only-distinction)")
-- A code alone in force (#794): the alliance is named, and where its code came from; never "not in an alliance".
do
  local Link, keepSource = GuildOS.AllianceLink, GuildOS.AllianceLink.Source
  for _, from in ipairs({ "note", "pasted" }) do
    pact = { tag = "NUCLEO", guilds = {} }
    Link.Source = function() return from end
    parent.SelectSub("manage")
    t = texts(manage)
    check(t:find("This guild is in the alliance NUCLEO.", 1, true) and not t:find("not in an alliance yet", 1, true), from .. ": Manage names the alliance")
    check((t:find("read from the guild master's public note", 1, true) ~= nil) == (from == "note")
      and (t:find("pasted by hand", 1, true) ~= nil) == (from == "pasted"), from .. ": and says where its code came from")
  end
  pact, Link.Source = nil, keepSource
end
-- The guild master: one primary way in, and the code.
gm = true
parent.SelectSub("manage")
check(button(manage, "Create alliance") and button(manage, "I have a code"), "the guild master gets Create and I have a code")
button(manage, "Create alliance").scripts.OnClick()
t = texts(manage)
check(t:find("Name (2 to 48 characters)", 1, true) and t:find("What the alliance shares", 1, true)
  and not t:find("This guild is not in an alliance yet.", 1, true), "Create opens its form, in place of the empty state")
check(parts.start.chat:GetChecked() and parts.start.room:GetChecked() and not parts.start.bans:GetChecked(),
  "the form starts on the site's items: chat and room")
button(manage, "Create").scripts.OnClick()
check(ops() == "", "an empty name is refused: nothing queued")
parts.name:SetText("Pacto do Norte")
parts.tag:SetText("pdn")
parts.start.bans:Click()
button(manage, "Create").scripts.OnClick()
check(ops() == "create,items", "Create queues the create, then the items chosen (bans on)")
check(Desk:Store().list[1].tag == "PDN" and Desk:Store().list[2].items.bans == true, "with the tag cleaned and bans on")
t = texts(manage)
check(t:find("2 change(s) waiting for the companion: they go out when you log out or /reload.", 1, true)
  and t:find("Create the alliance Pacto do Norte", 1, true), "the strip lists what waits, and when it goes out")
check(t:find("Waiting for the companion: Create the alliance Pacto do Norte.", 1, true) and not button(manage, "Create alliance"),
  "the empty state says it waits, with no second Create")
-- The site refuses it: the refusal stays, red, until dismissed (persistent-errors).
inbox.allianceDesk = { replies = { { id = Desk:Store().list[1].id, op = "create", ok = false, reason = "already-in", at = NOW } } }
Desk:Reconcile()
parent.SelectSub("manage")
t = texts(manage)
check(t:find("Refused by guildos.me", 1, true) and t:find("Create the alliance Pacto do Norte: This guild is already in an alliance.", 1, true),
  "a refusal shows with its reason")
button(manage, "Dismiss").scripts.OnClick()
parent.SelectSub("manage")
check(not texts(manage):find("Refused by guildos.me", 1, true), "Dismiss clears it")
Desk:Store().list = {}
-- An invite named for this guild: accept or decline.
inbox.allianceDesk = { invites = { { id = "inv1", alliance = "Pacto Norte", tag = "PDN", from = "Laminas", expiresAt = NOW + 86400 } } }
parent.SelectSub("manage")
t = texts(manage)
check(t:find("Laminas invited this guild to the alliance Pacto Norte [PDN].", 1, true), "an invite names who and which alliance")
button(manage, "Accept and join").scripts.OnClick()
check(ops() == "accept" and Desk:Store().list[1].invite == "inv1", "Accept and join queues the accept of that invite")
Desk:Store().list = {}
parent.SelectSub("manage")
button(manage, "Decline").scripts.OnClick()
parent.SelectSub("manage")
check(not texts(manage):find("Laminas invited", 1, true) and ops() == "", "Decline hides it here, nothing sent")
-- A code from another guild.
inbox.allianceDesk = nil
button(manage, "I have a code").scripts.OnClick()
parts.code:SetText("AB12CD34")
button(manage, "Accept and join").scripts.OnClick()
check(ops() == "accept" and Desk:Store().list[1].code == "AB12CD34", "a code is accepted by itself")
Desk:Store().list = {}
-- The site's alliance, this guild leading it.
pact = { source = "link", tag = "NUCLEO", name = "Pacto do Sul", open = true, site = true, version = 2,
         guilds = { ["Guilda A"] = {}, ["Guilda B"] = {} }, blocked = {} }
GuildOS.db.allianceLinkSite = { line = "GOS=NUCLEO:Kx7Pq2Lm9Z", name = "Pacto do Sul", version = 2, leader = "Guilda A",
  guilds = { { name = "Guilda A", self = true }, { name = "Guilda B" } },
  items = { chat = true, room = true, raids = true, directory = true, crafters = true, candidates = true, bans = true, map = false } }
parent.SelectSub("manage")
t = texts(manage)
check(t:find("Pacto do Sul [NUCLEO]", 1, true) and t:find("This guild leads the alliance.", 1, true)
  and t:find("Guilda A", 1, true) and t:find("leading guild", 1, true) and t:find("your guild", 1, true),
  "the alliance, its guilds and this guild's role")
check(t:find("The alliance's items", 1, true) and button(manage, "Dissolve the alliance") and not button(manage, "Leave the alliance"),
  "the leader gets the items and Dissolve, never Leave")
check(t:find("(off for the whole alliance)", 1, true), "an item the leader turned off says so")
local mapRow
for _, row in ipairs(parts.shareRows) do if row.item == "map" then mapRow = row end end
check(not mapRow.send.enabled and not mapRow.recv.enabled, "and its switches are locked")
local bansRow
for _, row in ipairs(parts.shareRows) do if row.item == "bans" then bansRow = row end end
bansRow.send:Click()
check(ops() == "share" and Desk:Store().list[1].share.bans.send == true, "a switch queues the whole share")
bansRow.recv:Click()
check(ops() == "share", "a second switch replaces the share still waiting")
parent.SelectSub("manage")
check(bansRow.send:GetChecked() and not bansRow.recv:GetChecked(), "the switches show the change that waits")
Desk:Store().list = {}
-- Invite by name; a code; the open invites with Cancel.
parts.guild:SetText("Ordem da Aurora")
button(manage, "Invite").scripts.OnClick()
check(ops() == "invite" and Desk:Store().list[1].guild == "Ordem da Aurora", "Invite queues a named invite")
Desk:Store().list = {}
inbox.allianceDesk = { sent = { { id = "s1", guild = "Corvos", expiresAt = NOW + 3600 },
                                { id = "s2", open = true, createdAt = NOW - 2 * 86400, expiresAt = NOW + 3600 } },
  replies = { } }
parent.SelectSub("manage")
t = texts(manage)
check(t:find("Invite: Corvos", 1, true) and t:find("Open invite: any guild with the code", 1, true)
  and button(manage, "Cancel open invite 2"), "the open invites are listed, named and open, each with Cancel")
button(manage, "Cancel Corvos").scripts.OnClick()
check(ops() == "revoke" and Desk:Store().list[1].invite == "s1", "Cancel queues the revoke of that invite")
parent.SelectSub("manage")
check(not texts(manage):find("Invite: Corvos", 1, true), "and it leaves the list while it waits")
Desk:Store().list = {}
inbox.allianceDesk = nil
-- Dissolve asks first, in a danger dialog.
button(manage, "Dissolve the alliance").scripts.OnClick()
local dlg = dialogs[#dialogs]
check(dlg and dlg.which == "GUILDOS_ALLY_DISSOLVE" and dlg.arg == "Pacto do Sul", "Dissolve opens its danger dialog")
check(GuildOS.Dialogs.GUILDOS_ALLY_DISSOLVE.danger and GuildOS.Dialogs.GUILDOS_ALLY_DISSOLVE.irreversible, "danger and irreversible")
check(ops() == "", "nothing queued before the dialog's yes")
GuildOS.Dialogs.GUILDOS_ALLY_DISSOLVE.OnAccept(nil, dlg.data)
check(ops() == "dissolve", "its yes queues the dissolve")
Desk:Store().list = {}
-- Remove names the guild in its dialog.
parts.who:SetText("Guilda B")
button(manage, "Remove").scripts.OnClick()
dlg = dialogs[#dialogs]
check(dlg.which == "GUILDOS_ALLY_REMOVE" and dlg.arg == "Guilda B", "Remove asks first, naming the guild")
GuildOS.Dialogs.GUILDOS_ALLY_REMOVE.OnAccept(nil, dlg.data)
check(ops() == "remove" and Desk:Store().list[1].guild == "Guilda B", "and removes that guild on yes")
Desk:Store().list = {}
-- A member: Leave, and Take the lead once offered.
GuildOS.db.allianceLinkSite.leader = "Guilda B"
parent.SelectSub("manage")
check(button(manage, "Leave the alliance") and not button(manage, "Dissolve the alliance") and not button(manage, "Take the lead"),
  "a member gets Leave, no Dissolve, no Take the lead unoffered")
GuildOS.db.allianceLinkSite.leadOffer = true
parent.SelectSub("manage")
check(texts(manage):find("The leading guild offered this guild the lead.", 1, true) and button(manage, "Take the lead"),
  "an offer of the lead shows Take the lead")
GuildOS.db.allianceLinkSite.leadOffer = nil
-- Read-only for everyone else.
gm = false
parent.SelectSub("manage")
t = texts(manage)
check(t:find("Only the guild master, or an officer who manages the guild on guildos.me, changes the alliance from the game. What you see here is read-only.", 1, true)
  and not button(manage, "Leave the alliance") and not t:find("Invite a guild", 1, true), "a member reads, with no buttons")
check(not bansRow.send.enabled, "and the switches are locked")
-- The chats' routes, each player's own.
check(t:find("Where the chats show", 1, true) and button(manage, "Alliance chat: with /g"), "the alliance chat's route, with /g")
button(manage, "Alliance chat: with /g").scripts.OnClick(nil, "RightButton")
check(Chat:Route("alliance") == "off", "a right click goes back: hidden")
parent.SelectSub("manage")
check(texts(manage):find("You will not see this chat.", 1, true), "hidden, it says so under the button")
button(manage, "Alliance chat: hidden").scripts.OnClick(nil, "LeftButton")
check(Chat:Route("alliance") == "guild", "a click moves on, back to /g")
Chat:SetRoute("alliance", "guild")
GuildOS.db.allianceLinkSite = nil
pact = nil
gm = false

-- ── 4. The rooms and what is gone ──────────────────────────────────────
local rooms = read("UI/Rooms.lua")
check(rooms:find('{ id = "alliance", label = L["Alliance"],     feature = "alliance" }', 1, true),
  "the Salão's Alliance opens the feature with its own sub-tabs")
check(not rooms:find('{ id = "family",   label = L["Family"],       feature = "family" }', 1, true),
  "the family is a sub-tab of the alliance now, not an entry of its own")
local officersAt = rooms:find('{ id = "officers"', 1, true)
local manageAt = rooms:find('feature = "alliance",    sub = "manage"', 1, true)
check(officersAt and manageAt and manageAt > officersAt, "the Officers' Room's Alliance is a shortcut to Manage")
local panelSrc = read("UI/AlliancePanel.lua")
for _, gone in ipairs({ "BuildManage", "BuildBulletin", "Claim ambassador", "Join code", "Found an alliance",
                        "PromoteAmbassadors", "RequestAllianceSlot", "ShowAllyCard" }) do
  check(not panelSrc:find(gone, 1, true), "the panel has no " .. gone)
end

print(("alliance-panel: %d checks passed"):format(checks))
