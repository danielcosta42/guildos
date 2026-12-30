----------------------------------------------------------------------
-- Guild OS - "Turn the roster upload on?" (#758; guildos-web#1761)
--
-- The upload is off until somebody turns it on (Modules/CompanionExport.lua says why), and guilds installed the addon
-- and the companion, signed in and waited for a roster that never went up. So the officer whose computer has the
-- companion is asked, once, with the button that turns it on. Either answer is remembered for the guild on this
-- account (settings.companionAsked), and so is turning the switch by hand.
--
-- Nobody else is asked: not a member (the export is the guild's), not an officer with no companion here (there is
-- nothing to send it with), not where the site already has the guild's roster (the inbox's ack counts its members).
----------------------------------------------------------------------
if GuildOS.__yield then return end  -- GuildOS Lite while the full addon is loaded (Lite/Gate.lua)

local Ask = {}
GuildOS.CompanionAsk = Ask
local L = GuildOS.L

Ask.DELAY = 25   -- seconds after login: past the roster's settle and the login popups' burst

--- Whether the question applies to this character now.
function Ask:Due()
    local C, I = GuildOS.Companion, GuildOS.CompanionImport
    if not (C and I) or not GuildOS:IsOnGuildDB() or not GuildOS:IsOfficer() then return false end
    if C:IsEnabled() or GuildOS:GetSetting("companionAsked") or C:Refused() then return false end
    if not I:InboxHasBlocks() then return false end
    local _, members = I:Ack()
    return (members or 0) == 0
end

GuildOS.Dialogs = GuildOS.Dialogs or {}
GuildOS.Dialogs["GUILDOS_COMPANION_ASK"] = {
    text = L["The GuildOS companion is on this computer, but the roster upload is off in the game, so guildos.me never gets your guild.\n\nTurn it on? It sends the guild's members, gear, attendance and loot to guildos.me."],
    button1 = L["Turn on"], button2 = L["No thanks"], noEnter = true,
    OnAccept = function()
        GuildOS.Companion:SetEnabled(true)
        GuildOS:Print(L["Web companion enabled."])
    end,
    OnCancel = function()
        GuildOS:SetSetting("companionAsked", true)
        GuildOS:Print(L["The roster upload stays off. Turn it on any time with /gos web on."])
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

function Ask:Offer()
    if not self:Due() then return end
    GuildOS:ShowWhenClear("companionask", function()
        if not Ask:Due() then return nil end   -- turned on, or left the guild, while it waited
        return GuildOS:ShowDialog("GUILDOS_COMPANION_ASK")
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    GuildOS.Compat.After(Ask.DELAY, function() GuildOS:SafeCall(Ask.Offer, Ask) end)
end)
