-- ============================================================================
-- Snowfall: light snow over the screen while an event that wants it is on
-- (the Feast of Winter Veil, `snow = true` in Modules\CalendarEvents.lua).
--
-- Every flake is a texture moved by the game's own animation system, not by
-- Lua: there is no OnUpdate here. Lua runs only when a flake reaches the
-- bottom and is sent back to the top, once every several seconds per flake,
-- so the cost in a raid or a key is a few hundred tiny calls a minute.
--
-- The layer sits on the BACKGROUND strata, over the world and under every
-- other frame, so bars, unit frames and windows stay clean. It takes no mouse
-- input. It is named OxedHub* so Core\PetBattleHide.lua hides it in a pet
-- battle; it is wider than any window, so Core\Signature.lua leaves it alone.
--
-- Account-wide switch and amount, like the decoration itself.
-- ============================================================================

local addonName, OxedHub = ...
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Snow = {}
OxedHub.Snowfall = Snow

local MAX_FLAKES     = 120   -- at amount 100
local DEFAULT_AMOUNT = 100   -- percent: full snow once switched on, until the player turns it down

-- Clumps of snow a little out of focus, and single six-armed crystals, drawn
-- by scripts\gen-winter-textures.js.
local ART      = "Interface\\AddOns\\OxedHub\\Media\\Textures\\VFX\\Winter\\"
local CLUMPS   = { ART .. "flake1", ART .. "flake2" }
local CRYSTALS = { ART .. "crystal1", ART .. "crystal2" }

local layer          -- the full-screen frame, built on first use
local pool = {}      -- every flake made so far; the first `wanted` of them fall
local wanted = 0
local wind = 0       -- px/s sideways, picked once per session so all snow leans one way

-- ── Settings ────────────────────────────────────────────────────────────────

local function Settings()
    if type(OxedHubDB) ~= "table" then return nil end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    return OxedHubDB.globalSettings
end

-- Off until the player ticks "Let it snow!" themselves: nothing falls on
-- anyone's screen just because they updated. Once ticked or unticked, their
-- choice is kept (true / false; nil means never chosen, so off).
function Snow:IsEnabled()
    local s = Settings()
    if not s then return false end
    return s.snowfall == true
end

function Snow:SetEnabled(on)
    local s = Settings()
    if not s then return end
    s.snowfall = on and true or false
    self:Refresh()
end

function Snow:GetAmount()
    local s = Settings()
    local v = s and tonumber(s.snowAmount) or DEFAULT_AMOUNT
    return math.max(5, math.min(100, math.floor(v + 0.5)))
end

function Snow:SetAmount(value)
    local s = Settings()
    if not s then return end
    s.snowAmount = math.max(5, math.min(100, math.floor((tonumber(value) or DEFAULT_AMOUNT) + 0.5)))
    self:Refresh()
end

-- ── Flakes ──────────────────────────────────────────────────────────────────

local function SetAlphaRange(anim, from, to)
    if anim.SetFromAlpha then
        anim:SetFromAlpha(from)
        anim:SetToAlpha(to)
    elseif anim.SetChange then
        anim:SetChange(to - from)
    end
end

-- Sends a flake from the top of the screen (or, on its first fall, from a
-- random height, so switching on does not drop one wall of snow) to just
-- below the bottom.
local function Launch(flake, anywhere)
    local w, h = layer:GetWidth(), layer:GetHeight()
    if not (w and h) or w < 10 or h < 10 then return end

    local size, speed, alpha
    if flake.star then
        size  = 10 + math.random() * 8
        speed = 30 + math.random() * 25
        alpha = 0.5 + math.random() * 0.35
    else
        -- Bigger flakes are nearer: faster and brighter.
        local near = math.random()
        size  = 4 + near * near * 11
        speed = 22 + near * 50
        alpha = 0.5 + near * 0.4
    end

    local startY = anywhere and math.random() * h or 0
    local distance = h - startY + size * 2
    local duration = distance / speed
    local drift = (wind + (math.random() - 0.5) * 16) * duration

    local tex = flake.tex
    tex:SetSize(size, size)
    tex:SetAlpha(alpha)
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", layer, "TOPLEFT", math.random() * w, -startY + size)

    flake.fall:SetOffset(drift, -distance)
    flake.fall:SetDuration(duration)

    local fade = math.min(1.5, duration * 0.25)
    SetAlphaRange(flake.fadeIn, 0, alpha)
    flake.fadeIn:SetDuration(fade)
    SetAlphaRange(flake.fadeOut, alpha, 0)
    flake.fadeOut:SetStartDelay(duration - fade)
    flake.fadeOut:SetDuration(fade)

    if flake.spin then
        flake.spin:SetDegrees(math.random() < 0.5 and -180 or 180)
        flake.spin:SetDuration(duration)
    end

    flake.group:Play()
end

local function NewFlake(index)
    local flake = {}
    -- About one in six is a single crystal; the rest are clumps.
    flake.star = (index % 6 == 0)

    local tex = layer:CreateTexture(nil, "ARTWORK")
    tex:SetTexture((flake.star and CRYSTALS or CLUMPS)[math.random(2)])
    tex:SetVertexColor(0.92, 0.96, 1)
    tex:Hide()
    flake.tex = tex

    local group = tex:CreateAnimationGroup()
    flake.group = group
    flake.fall = group:CreateAnimation("Translation")
    flake.fadeIn = group:CreateAnimation("Alpha")
    flake.fadeOut = group:CreateAnimation("Alpha")
    flake.spin = group:CreateAnimation("Rotation")
    if flake.spin.SetOrigin then flake.spin:SetOrigin("CENTER", 0, 0) end
    group:SetScript("OnFinished", function()
        if flake.on then Launch(flake) end
    end)
    return flake
end

local function StartFlake(flake)
    flake.on = true
    flake.tex:Show()
    Launch(flake, true)
end

local function StopFlake(flake)
    flake.on = false
    flake.group:Stop()
    flake.tex:Hide()
end

-- After the layer was hidden (Alt+Z, a pet battle, a cinematic) or the screen
-- changed size, every falling flake starts again from a fresh place.
local function Restart()
    for i = 1, wanted do
        local flake = pool[i]
        if flake and flake.on then
            flake.group:Stop()
            Launch(flake, true)
        end
    end
end

local function BuildLayer()
    if layer then return end
    layer = CreateFrame("Frame", "OxedHubSnowfall", UIParent)
    layer:SetAllPoints(UIParent)
    layer:SetFrameStrata("BACKGROUND")
    layer:SetFrameLevel(0)
    layer:EnableMouse(false)
    layer:Hide()
    layer:SetScript("OnShow", Restart)
    layer:SetScript("OnSizeChanged", Restart)
    wind = (math.random() - 0.5) * 24
end

-- ── On or off ───────────────────────────────────────────────────────────────

-- An event that wants snow is running today, whatever the switch says. The
-- "Let it snow!" switch on the main page shows only while this is true.
function Snow:IsSeason()
    local Events = OxedHub.CalendarEvents
    local event = Events and Events.GetRunning and Events:GetRunning()
    return event and event.snow and true or false
end

local function ShouldSnow()
    return Snow:IsEnabled() and Snow:IsSeason()
end

function Snow:IsFalling()
    return layer ~= nil and layer:IsShown() and wanted > 0
end

-- The two switches (main page, Settings) are told after every change, so a
-- click on one is seen on the other.
local function SyncSwitches()
    local UI = OxedHub.UI
    if not UI then return end
    for _, switch in ipairs({ UI.snowSwitch, UI.snowSettingsToggle, UI.snowSettingsSlider }) do
        if switch and switch.Sync then switch:Sync() end
    end
end

local function Apply()
    if not ShouldSnow() then
        for _, flake in ipairs(pool) do
            if flake.on then StopFlake(flake) end
        end
        wanted = 0
        if layer then layer:Hide() end
        return
    end

    BuildLayer()
    wanted = math.max(1, math.floor(Snow:GetAmount() / 100 * MAX_FLAKES + 0.5))
    layer:Show()
    for i = 1, math.max(wanted, #pool) do
        if i <= wanted then
            pool[i] = pool[i] or NewFlake(i)
            if not pool[i].on then StartFlake(pool[i]) end
        elseif pool[i].on then
            StopFlake(pool[i])
        end
    end
end

function Snow:Refresh()
    Apply()
    SyncSwitches()
end

-- ── When to look ────────────────────────────────────────────────────────────
-- The same moments the decoration is decided: every loading screen (the date
-- may have rolled over), when the game's calendar arrives, and whenever the
-- decoration is applied again (/oxdecor and its preview included).

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        pcall(self.RegisterEvent, self, "CALENDAR_UPDATE_EVENT_LIST")
        local Events = OxedHub.CalendarEvents
        if Events and Events.Apply then
            hooksecurefunc(Events, "Apply", function() Snow:Refresh() end)
        end
        return
    end
    -- A moment after the loading screen, so the first snow does not land in it.
    C_Timer.After(1, function() Snow:Refresh() end)
end)
