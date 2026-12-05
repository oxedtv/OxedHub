-- ============================================================================
-- Quality of Life: Social Guard (part of the Quality of Life module)
-- Answers the game's social popups for you, each its own switch:
--
--   * Duels and pet-battle duels from strangers are declined.
--   * Group invites from strangers are declined; from your guild, friends and
--     Battle.net friends they are accepted.
--   * Summons and resurrections are accepted.
--
-- A "stranger" is anyone who is not on your friends list, a Battle.net friend
-- or in your guild. Nothing is accepted in combat (yours or the caster's),
-- nor when the caster is dead. Anything we cannot tell is left to the player:
-- the popup stays up as the game made it.
--
-- Settings live in OxedHubDB.modules.qualityoflife (the sg* keys in DEFAULTS
-- in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop.
--
-- ⚠ Notes for whoever edits this next:
--   * Names and GUIDs from these events can be secret on 12.0. Plain() turns
--     a secret into nil, and nil means "cannot tell": do nothing.
--   * UnitAffectingCombat / UnitIsDeadOrGhost answer with secrets in combat;
--     ask through Known(), never with a bare if.
--   * An accepted group invite marks the popup (inviteAccepted) before hiding
--     it, so the popup's own OnHide does not decline it again.
--   * Strangers' invites are left alone while a Group Finder application is
--     out: the leader of a group you applied to is a stranger too.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Social = {}
OxedHub.QoLSocial = Social

local PREFIX = "|cff00ccffOxedHub:|r "
local settings
local running = false
local events = CreateFrame("Frame")

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- true, false, or nil when the answer is secret or the call failed.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    if issecretvalue and issecretvalue(value) then return nil end
    return value and true or false
end

local function Say(text, name)
    if not (settings and settings.sgChat) then return end
    print(PREFIX .. text:format(name or "?"))
end

-- ── Who is who ──────────────────────────────────────────────────────────────

local function ShortName(name)
    if type(name) ~= "string" then return nil end
    return (name:match("^([^%-]+)")) or name
end

local function SameName(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if a == b then return true end
    -- "Name" from our realm against "Name-Realm", either way round.
    local aHas, bHas = a:find("-", 1, true), b:find("-", 1, true)
    if aHas and bHas then return false end
    return ShortName(a) == ShortName(b)
end

local function IsFriendByGUID(guid)
    if C_FriendList and C_FriendList.IsFriend and Known(C_FriendList.IsFriend, guid) then return true end
    if C_BattleNet and C_BattleNet.GetGameAccountInfoByGUID then
        local ok, info = pcall(C_BattleNet.GetGameAccountInfoByGUID, guid)
        if ok and type(info) == "table" then return true end
    end
    return false
end

local function IsGuildByGUID(guid)
    if not IsGuildMember then return false end
    return Known(IsGuildMember, guid) == true
end

local function IsFriendByName(name)
    if C_FriendList and C_FriendList.GetFriendInfo then
        local ok, info = pcall(C_FriendList.GetFriendInfo, name)
        if ok and type(info) == "table" then return true end
        local short = ShortName(name)
        if short ~= name then
            ok, info = pcall(C_FriendList.GetFriendInfo, short)
            if ok and type(info) == "table" then return true end
        end
    end
    -- Battle.net friends, by the character they are on now.
    if BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo then
        local ok, count = pcall(BNGetNumFriends)
        count = ok and Plain(count) or 0
        for i = 1, (type(count) == "number" and count or 0) do
            local okInfo, info = pcall(C_BattleNet.GetFriendAccountInfo, i)
            local game = okInfo and type(info) == "table" and info.gameAccountInfo
            local char = game and Plain(game.characterName)
            if char then
                local realm = Plain(game.realmName)
                local full = realm and realm ~= "" and (char .. "-" .. realm:gsub("%s", "")) or char
                if SameName(name, full) or SameName(name, char) then return true end
            end
        end
    end
    return false
end

local function IsGuildByName(name)
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return false end
    local ok, total = pcall(GetNumGuildMembers)
    total = ok and Plain(total) or 0
    for i = 1, (type(total) == "number" and total or 0) do
        local okInfo, member = pcall(GetGuildRosterInfo, i)
        member = okInfo and Plain(member)
        if member and SameName(name, member) then return true end
    end
    return false
end

-- "friend", "guild" or "stranger"; nil when it cannot be told.
local function Relation(name, guid)
    name, guid = Plain(name), Plain(guid)
    if type(name) ~= "string" and type(guid) ~= "string" then return nil end
    if type(guid) == "string" and guid ~= "" then
        if IsFriendByGUID(guid) then return "friend" end
        if IsGuildByGUID(guid) then return "guild" end
    end
    if type(name) == "string" and name ~= "" then
        if IsFriendByName(name) then return "friend" end
        if IsGuildByName(name) then return "guild" end
    end
    return "stranger"
end

-- The unit token of a group member by name, or nil.
local function GroupUnit(name)
    name = Plain(name)
    if type(name) ~= "string" then return nil end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local prefix = IsInRaid and IsInRaid() and "raid" or "party"
    for i = 1, n do
        local unit = prefix .. i
        local okName, uName, uRealm = pcall(UnitName, unit)
        uName, uRealm = okName and Plain(uName), okName and Plain(uRealm)
        if uName then
            local full = (uRealm and uRealm ~= "") and (uName .. "-" .. uRealm) or uName
            if SameName(name, full) then return unit end
        end
    end
    return nil
end

-- Whether accepting from this caster is fine: nobody in combat, caster alive.
-- false when the caster is in a fight or dead, or when we cannot tell that
-- the player is out of combat.
local function SafeToAccept(casterName)
    if InCombatLockdown() then return false end
    if Known(UnitAffectingCombat, "player") ~= false then return false end
    local unit = GroupUnit(casterName)
    if unit then
        if Known(UnitIsDeadOrGhost, unit) == true then return false end
        if Known(UnitAffectingCombat, unit) == true then return false end
    end
    return true
end

-- ── Popups ──────────────────────────────────────────────────────────────────

local function FindPopup(which)
    local API = OxedHub.ModuleAPI
    if API and API.FindPopup then return API:FindPopup(which) end
    return nil
end

local function HidePopup(which)
    if StaticPopup_Hide then pcall(StaticPopup_Hide, which) end
end

-- An application is waiting for an answer from a Group Finder group.
local function ApplicationOut()
    if not (C_LFGList and C_LFGList.GetApplications) then return false end
    local ok, apps = pcall(C_LFGList.GetApplications)
    if not ok or type(apps) ~= "table" then return true end   -- cannot tell: stay out of it
    return #apps > 0
end

-- ── Events ──────────────────────────────────────────────────────────────────

local function OnDuel(name)
    if not settings.sgDuels then return end
    if Relation(name) ~= "stranger" then return end
    if CancelDuel then pcall(CancelDuel) end
    HidePopup("DUEL_REQUESTED")
    Say(L["Declined a duel from %s."], Plain(name))
end

local function OnPetDuel(name)
    if not settings.sgPetDuels then return end
    if Relation(name) ~= "stranger" then return end
    if C_PetBattles and C_PetBattles.CancelPVPDuel then pcall(C_PetBattles.CancelPVPDuel) end
    HidePopup("PET_BATTLE_PVP_DUEL_REQUESTED")
    Say(L["Declined a pet battle duel from %s."], Plain(name))
end

local function OnInvite(name, guid)
    if not (settings.sgDeclineInvites or settings.sgAcceptInvites) then return end
    local who = Relation(name, guid)
    if who == "stranger" then
        if not settings.sgDeclineInvites or ApplicationOut() then return end
        if DeclineGroup then pcall(DeclineGroup) end
        HidePopup("PARTY_INVITE")
        Say(L["Declined a group invite from %s."], Plain(name))
    elseif (who == "friend" or who == "guild") and settings.sgAcceptInvites then
        if InCombatLockdown() then return end
        if not AcceptGroup then return end
        pcall(AcceptGroup)
        local dialog = FindPopup("PARTY_INVITE")
        if dialog then dialog.inviteAccepted = 1 end
        HidePopup("PARTY_INVITE")
        Say(L["Accepted a group invite from %s."], Plain(name))
    end
end

local function OnSummon()
    if not settings.sgSummons then return end
    local summoner = C_SummonInfo and C_SummonInfo.GetSummonConfirmSummoner and Plain(C_SummonInfo.GetSummonConfirmSummoner())
        or (GetSummonConfirmSummoner and Plain(GetSummonConfirmSummoner()))
    if not SafeToAccept(summoner) then return end
    -- The popup is not always up yet on the same frame.
    C_Timer.After(0.3, function()
        if not (running and settings.sgSummons) or not SafeToAccept(summoner) then return end
        local confirm = (C_SummonInfo and C_SummonInfo.ConfirmSummon) or ConfirmSummon
        if not confirm then return end
        local ok = pcall(confirm)
        if not ok then return end
        HidePopup("CONFIRM_SUMMON")
        Say(L["Accepted a summon from %s."], summoner)
    end)
end

local function OnResurrect(caster)
    if not settings.sgResurrect then return end
    if not SafeToAccept(caster) then return end
    C_Timer.After(0.3, function()
        if not (running and settings.sgResurrect) or not SafeToAccept(caster) then return end
        if not AcceptResurrect then return end
        local ok = pcall(AcceptResurrect)
        if not ok then return end
        HidePopup("RESURRECT")
        HidePopup("RESURRECT_NO_SICKNESS")
        HidePopup("RESURRECT_NO_TIMER")
        Say(L["Accepted a resurrection from %s."], Plain(caster))
    end)
end

events:SetScript("OnEvent", function(_, event, ...)
    if not (running and settings) then return end
    if event == "DUEL_REQUESTED" then
        OnDuel(...)
    elseif event == "PET_BATTLE_PVP_DUEL_REQUESTED" then
        OnPetDuel(...)
    elseif event == "PARTY_INVITE_REQUEST" then
        local name, _, _, _, _, _, guid = ...
        OnInvite(name, guid)
    elseif event == "CONFIRM_SUMMON" then
        OnSummon()
    elseif event == "RESURRECT_REQUEST" then
        OnResurrect(...)
    end
end)

local function Listen(event, on)
    if on then
        pcall(events.RegisterEvent, events, event)   -- not every client has every event
    else
        pcall(events.UnregisterEvent, events, event)
    end
end

-- ── Start and stop ──────────────────────────────────────────────────────────

function Social:Apply()
    if not (running and settings) then
        events:UnregisterAllEvents()
        return
    end
    Listen("DUEL_REQUESTED", settings.sgDuels)
    Listen("PET_BATTLE_PVP_DUEL_REQUESTED", settings.sgPetDuels)
    Listen("PARTY_INVITE_REQUEST", settings.sgDeclineInvites or settings.sgAcceptInvites)
    Listen("CONFIRM_SUMMON", settings.sgSummons)
    Listen("RESURRECT_REQUEST", settings.sgResurrect)
    -- The guild list is read by name; ask for it once so it is filled.
    if (settings.sgDuels or settings.sgPetDuels or settings.sgDeclineInvites or settings.sgAcceptInvites)
        and IsInGuild and IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    end
end

function Social:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Social:Stop()
    running = false
    events:UnregisterAllEvents()
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Social Guard tab of Quality of Life's window (see Automation.lua).

function Social:Build(left, right, config)
    settings = settings or config
    local function Changed() Social:Apply() end

    left:Heading("Strangers")
    left:AddNote("A stranger is anyone not on your friends list, a Battle.net friend or in your guild.")
    left:AddCheckbox(settings, "sgDuels", "Decline duels from strangers", nil, Changed)
    left:AddCheckbox(settings, "sgPetDuels", "Decline pet battle duels from strangers", nil, Changed)
    left:AddCheckbox(settings, "sgDeclineInvites", "Decline group invites from strangers",
        "Not while you have signed up to a Group Finder group: its leader may be a stranger too.", Changed)

    left:Heading("Friends and guild")
    left:AddCheckbox(settings, "sgAcceptInvites", "Accept group invites from guild and friends",
        "Not in combat.", Changed)

    right:Heading("Summons and resurrections")
    right:AddCheckbox(settings, "sgSummons", "Accept summons",
        "Not in combat, and not when the summoner is dead or fighting.", Changed)
    right:AddCheckbox(settings, "sgResurrect", "Accept resurrections",
        "Not in combat, and not when the caster is dead or fighting: a battle resurrection is left to you.", Changed)

    right:Heading("Chat")
    right:AddCheckbox(settings, "sgChat", "Say in chat what was declined or accepted")

    right:AddModuleLinks("Related modules", { "chatfilter", "inviterinfo" })
    right:AddNote("Chat Filter declines duels and invites from players on your ignore list; Inviter Info shows who is inviting you.")
end

function Social:ShowOptions()
    if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("social") end
end
