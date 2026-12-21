-- ============================================================================
-- Oxed Screen VFX: combo (part of the module in ScreenVFX.lua; loads after
-- Moments.lua, whose flash and ring it draws with)
--
-- Kills in a row count up beside your character, x2, x3, x4..., with a bar
-- that runs down; a kill before it is empty keeps the combo going. The higher
-- the combo, the bigger and more plentiful the experience crystals, and every
-- round number (5, 10, 20...) goes off with a flash.
--
-- A kill is told two ways: by its experience, and by the game's PARTY_KILL
-- event (the only one left at the top level). Both see the same kill, so each
-- keeps its own tally and the combo is the larger of the two. In instances the
-- event hides who made the kill: there the whole group's kills count, except
-- in battlegrounds and arenas, where a hidden kill is left out.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
local Moments = VFX and VFX.Moments
if not Moments then return end

local Combo = {}
VFX.Combo = Combo

local max, min, floor = math.max, math.min, math.floor

local byXP, byEvent, shown = 0, 0, 0
local serial = 0          -- which kill the running clock belongs to
local box

-- From this many kills, this colour.
local TIERS = {
    { 50, { 1, 0.25, 0.25 } },
    { 30, { 1, 0.5, 0 } },
    { 20, { 0.75, 0.35, 1 } },
    { 10, { 0.2, 0.6, 1 } },
    { 5,  { 0.3, 1, 0.3 } },
    { 0,  { 1, 1, 1 } },
}

local function ColorFor(count)
    for _, tier in ipairs(TIERS) do
        if count >= tier[1] then return tier[2] end
    end
    return TIERS[#TIERS][2]
end

local function IsRound(count)
    return count == 5 or (count > 0 and count % 10 == 0)
end

local function Window()
    local s = VFX.GetSettings()
    return (s and s.comboTime) or 15
end

local function BuildBox()
    if box then return end
    box = CreateFrame("Frame", nil, VFX.Layer())
    box:SetSize(150, 80)
    box:Hide()

    -- The number sits in a frame of its own, so its punch moves nothing else.
    local holder = CreateFrame("Frame", nil, box)
    holder:SetSize(150, 50)
    holder:SetPoint("TOP")
    box.number = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    local font = box.number:GetFont()
    if font then box.number:SetFont(font, 40, "OUTLINE") end
    box.number:SetPoint("CENTER")

    box.word = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.word:SetPoint("TOP", holder, "BOTTOM", 0, 2)
    box.word:SetText(L["COMBO"])

    local punch = holder:CreateAnimationGroup()
    local hit = punch:CreateAnimation("Scale")
    if hit.SetScaleFrom then
        hit:SetScaleFrom(1.7, 1.7)
        hit:SetScaleTo(1, 1)
    else
        hit:SetScale(1, 1)
    end
    if hit.SetOrigin then hit:SetOrigin("CENTER", 0, 0) end
    hit:SetDuration(0.2)
    hit:SetSmoothing("OUT")
    box.punch = punch

    -- What is left of the time: a line the game shrinks by itself.
    box.bar = box:CreateTexture(nil, "ARTWORK")
    box.bar:SetColorTexture(1, 1, 1, 1)
    box.bar:SetSize(110, 4)
    box.bar:SetPoint("TOP", box.word, "BOTTOM", 0, -4)
    local run = box.bar:CreateAnimationGroup()
    box.shrink = run:CreateAnimation("Scale")
    if box.shrink.SetScaleFrom then
        box.shrink:SetScaleFrom(1, 1)
        box.shrink:SetScaleTo(0.01, 1)
    else
        box.shrink:SetScale(0.01, 1)
    end
    if box.shrink.SetOrigin then box.shrink:SetOrigin("LEFT", 0, 0) end
    box.run = run
end

local function Place()
    local s = VFX.GetSettings()
    local layer = VFX.Layer()
    local x = layer:GetWidth() * ((s and s.comboSide == "left") and 0.34 or 0.66)
    local y = layer:GetHeight() * 0.56
    box:ClearAllPoints()
    box:SetPoint("CENTER", layer, "BOTTOMLEFT", x, y)
    return x, y
end

function Combo:Reset()
    byXP, byEvent, shown = 0, 0, 0
    serial = serial + 1
    if box then
        box.run:Stop()
        box:Hide()
    end
end

local function On()
    local s = VFX.GetSettings()
    return s and s.combo
end

-- The tally runs even with the combo switched off: Milestones.lua counts by it.
local function Count(testing)
    local count = max(byXP, byEvent)
    if count <= shown then return end   -- the other way already told of this kill
    if not testing and VFX.Milestones then VFX.Milestones:OnKills(count - shown) end
    shown = count

    local time = Window()
    serial = serial + 1
    local mine = serial
    C_Timer.After(time, function()
        if mine == serial then Combo:Reset() end
    end)
    if count < 2 or not (On() or testing) then return end

    BuildBox()
    local x, y = Place()
    local color = ColorFor(count)
    box.number:SetText("x" .. count)
    box.number:SetTextColor(color[1], color[2], color[3])
    box.bar:SetVertexColor(color[1], color[2], color[3], 0.9)
    box:Show()
    box.punch:Stop()
    box.punch:Play()
    box.run:Stop()
    box.shrink:SetDuration(time)
    box.run:Play()

    if IsRound(count) then
        Moments.Flash(x, y + 15, min(420, 200 + count * 5), color)
        Moments.Ring(x, y + 15, min(30, 12 + floor(count / 3)), min(220, 110 + count * 2), color, nil, nil, "combo")
    end
end

-- A kill's experience arrived (from ScreenVFX.lua).
function Combo:OnKillXP()
    byXP = byXP + 1
    Count()
end

-- How much bigger the crystals are: 1, and up to half as big again at x20.
function Combo:Boost()
    if shown < 2 or not On() then return 1 end
    return 1 + min(shown, 20) * 0.025
end

local function Secret(v) return issecretvalue and issecretvalue(v) or false end

local function InPvP()
    local ok, _, kind = pcall(IsInInstance)
    if not ok or Secret(kind) then return false end
    return kind == "pvp" or kind == "arena"
end

local function OwnKill(attacker)
    if Secret(attacker) then return not InPvP() end
    if type(attacker) ~= "string" then return false end
    for _, unit in ipairs({ "player", "pet" }) do
        local guid = UnitGUID(unit)
        if not Secret(guid) and guid == attacker then return true end
    end
    return false
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, attacker)
    local s = VFX.GetSettings()
    if not (s and s.enabled) then return end
    if event == "PARTY_KILL" then
        if not OwnKill(attacker) then return end
        byEvent = byEvent + 1
        Count()
    else   -- died, or a loading screen
        Combo:Reset()
    end
end)

function Combo:Start()
    pcall(events.RegisterEvent, events, "PARTY_KILL")   -- not every client has it
    events:RegisterEvent("PLAYER_DEAD")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
end

function Combo:Stop()
    events:UnregisterAllEvents()
    self:Reset()
end

-- /oxvfx combo: a dozen kills in a few seconds.
function Combo:Test()
    self:Reset()
    for i = 1, 12 do
        C_Timer.After((i - 1) * 0.4, function()
            byXP = byXP + 1
            Count(true)
            VFX.GainBurst("xp", nil, 0.02)
        end)
    end
end
