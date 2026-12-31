-- ============================================================================
-- Oxed Screen VFX: New Year's wishes (part of the module in ScreenVFX.lua;
-- loads after Winter.lua and draws with the pieces of Moments.lua and
-- Milestones.lua)
--
-- The show behind the button on the snowman's page (SnowmanCard.lua), from
-- December 31 until Winter Veil is over. The world darkens, the snowman comes
-- to watch, and one rocket after another bursts into a wish, each with a
-- picture of its own. Then three seconds are counted and the new year is
-- written in sparks, the same as at midnight (Milestones.lua).
--
-- It plays with the module off as well, as it runs only when asked for. A
-- fight or Escape ends it. /oxvfx wishes starts it on any day of the year.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
local M, Milestones = VFX and VFX.Moments, VFX and VFX.Milestones
if not (M and M.Rocket and Milestones and Milestones.CountDown) then return end

local NewYear = {}
VFX.NewYear = NewYear

local random, min, max, cos, sin, atan2 = math.random, math.min, math.max, math.cos, math.sin, math.atan2
local PI = math.pi

local WHITE  = "Interface\\Buttons\\WHITE8X8"
local SOUNDS = "Interface\\AddOns\\OxedHub\\Media\\Sound\\Effects\\OxedHub_"

local GOLD   = { 1, 0.85, 0.3 }
local LIGHT  = { 1, 0.93, 0.65 }
local EMBER  = { 1, 0.45, 0.2 }
local ICE    = { 0.55, 0.85, 1 }
local GREEN  = { 0.45, 1, 0.5 }
local RED    = { 1, 0.35, 0.3 }
local VIOLET = { 0.78, 0.6, 1 }
local PINK   = { 1, 0.55, 0.75 }

-- ── When ────────────────────────────────────────────────────────────────────

-- From December 31. In January the page itself goes with Winter Veil.
function NewYear:IsOn()
    local Events = OxedHub.CalendarEvents
    if not (Events and Events.Today) then return false end
    local month, day = Events:Today()
    return (month == 12 and day == 31) or month == 1
end

-- The year being wished for.
function NewYear:Year()
    local now = date("*t")
    return now.month == 12 and now.year + 1 or now.year
end

-- ── The show's own timers ───────────────────────────────────────────────────

local serial = 0            -- another number: whatever is still to come does not
local playing = false
local visiting = false      -- the snowman came for the show and has to go again

local function Later(delay, run)
    local mine = serial
    C_Timer.After(delay, function() if mine == serial then run() end end)
end

local function Sound(name)
    PlaySoundFile(OxedHub.PackPath(SOUNDS .. name .. ".ogg"), "SFX")
end

local function Cheer(name)
    if VFX.Winter then VFX.Winter:Cheer(name) end
end

-- ── The words ───────────────────────────────────────────────────────────────
-- They slam in out of the burst, stay `hold` seconds and rise as they go.

local boards, nextBoard = {}, 1

local function NewBoard()
    local layer = VFX.Layer()
    local f = CreateFrame("Frame", nil, layer)
    f:SetFrameLevel(layer:GetFrameLevel() + 20)   -- over the sparks
    f:Hide()
    local band = f:CreateTexture(nil, "BACKGROUND")
    band:SetTexture(M.ART .. "band")
    band:SetVertexColor(0, 0, 0, 0.7)
    band:SetPoint("TOPLEFT", -70, 24)
    band:SetPoint("BOTTOMRIGHT", 70, -24)
    f.glow = f:CreateTexture(nil, "BORDER")
    f.glow:SetTexture(M.ART .. "glow")
    f.glow:SetBlendMode("ADD")
    f.glow:SetPoint("TOPLEFT", -90, 60)
    f.glow:SetPoint("BOTTOMRIGHT", 90, -60)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.font = f.text:GetFont()
    f.text:SetPoint("CENTER")
    f.text:SetJustifyH("CENTER")

    local g = f:CreateAnimationGroup()
    local slam = g:CreateAnimation("Scale")
    slam:SetOrder(1)
    slam:SetDuration(0.22)
    M.SetGrow(slam, 2.4, 1)
    local come = g:CreateAnimation("Alpha")
    come:SetOrder(1)
    come:SetDuration(0.16)
    M.SetFade(come, 0, 1)
    f.go = g:CreateAnimation("Alpha")
    f.go:SetOrder(2)
    f.go:SetDuration(0.6)
    M.SetFade(f.go, 1, 0)
    f.rise = g:CreateAnimation("Translation")
    f.rise:SetOrder(2)
    f.rise:SetDuration(0.6)
    f.rise:SetOffset(0, 36)
    g:SetScript("OnFinished", function() f:Hide() end)
    f.group = g
    return f
end

local function Words(text, color, x, y, hold)
    local f = boards[nextBoard] or NewBoard()
    boards[nextBoard] = f
    nextBoard = nextBoard % 2 + 1
    local layer = VFX.Layer()
    local wide = layer:GetWidth() * 0.62
    f.group:Stop()
    if f.font then f.text:SetFont(OxedHub:GetFont(f.font), max(32, min(54, layer:GetWidth() / 34)), "THICKOUTLINE") end
    f.text:SetWidth(wide)   -- a long wish takes two lines
    f.text:SetText(text)
    f.text:SetTextColor(color[1], color[2], color[3], 1)
    f.glow:SetVertexColor(color[1], color[2], color[3], 0.35)
    f:SetSize(min(wide, f.text:GetStringWidth()), f.text:GetStringHeight())
    f:ClearAllPoints()
    f:SetPoint("CENTER", layer, "BOTTOMLEFT", x, y)
    f.go:SetStartDelay(hold)
    f.rise:SetStartDelay(hold)
    f:Show()
    f.group:Play()
end

-- ── The pictures ────────────────────────────────────────────────────────────
-- One over each wish, at x, y.

-- The air cracks.
local function Strong(x, y)
    Milestones.Wave(x, y, 640, 640, EMBER, 0.8, 0.8)
    M.Sprite({ art = "crack", color = EMBER, w = 460, x = x, y = y, alpha = 0.9, angle = random() * 2 * PI,
        fromX = 0.3, growTime = 0.12, fadeIn = 0.03, hold = 1.3, fadeOut = 0.8 })
    M.Streaks(x, y, M.Scaled(28), 300, EMBER, 60)
end

-- Wings that open.
local function Rise(x, y)
    Milestones.Rays(x, y, 560, ICE, 0.4, 1.5)
    M.Sprite({ art = "wings", solid = true, level = 2, color = { 0.95, 0.98, 1 }, w = 480, h = 240, x = x, y = y, alpha = 0.95,
        fromX = 0.12, fromY = 0.65, growTime = 0.55, dy = 26, fadeIn = 0.18, hold = 1.5, fadeOut = 0.7 })
    M.Sprite({ art = "wings", level = 3, color = ICE, w = 480, h = 240, x = x, y = y, alpha = 0.8,
        fromX = 0.12, fromY = 0.65, growTime = 0.55, dy = 26, fadeIn = 0.3, hold = 0.2, fadeOut = 0.8 })
end

-- A wreath closes round a star.
local function Victory(x, y)
    Milestones.Rays(x, y, 520, GREEN, 0.5, 1.5)
    M.Sprite({ art = "laurel", solid = true, level = 2, color = GOLD, w = 250, x = x, y = y, fromX = 1.7, growTime = 0.4,
        fadeIn = 0.25, hold = 1.5, fadeOut = 0.6 })
    M.Sprite({ art = "star", level = 3, color = LIGHT, w = 120, x = x, y = y, fromX = 0.1, growTime = 0.5, spin = 40,
        fadeIn = 0.3, hold = 1.4, fadeOut = 0.6 })
    M.Ring(x, y, M.Scaled(18), 190, GOLD)
end

-- Three of the rarest mounts, by their place in the game's journal:
-- Mimiron's Head, Invincible and Ashes of Al'ar.
local RARE = { 304, 363, 183 }
local function MountIcon(id)
    local C = C_MountJournal
    if C and C.GetMountInfoByID then
        local ok, _, _, icon = pcall(C.GetMountInfoByID, id)
        if ok and icon and not (issecretvalue and issecretvalue(icon)) then return icon end
    end
    return "Interface\\Icons\\Ability_Mount_RidingHorse"
end

local function Mounts(x, y)
    Milestones.Rays(x, y, 560, GOLD, 0.5, 1.5)
    for i, id in ipairs(RARE) do
        local ix = x + (i - 2) * 112
        Later((i - 1) * 0.22, function()
            M.Flash(ix, y, 200, GOLD)
            M.Icon(MountIcon(id), GOLD, i == 2 and 88 or 72, ix, y)
            M.Ring(ix, y, M.Scaled(10), 100, GOLD)
        end)
    end
end

-- A skull that breaks apart.
local function Bosses(x, y)
    local burst = M.POP + 0.7
    M.Icon(M.SKULL, nil, 116, x, y, nil, nil, burst - M.POP)
    Later(burst, function()
        Sound("Blast")
        M.Flash(x, y, 560, GOLD)
        M.Flash(x, y, 320, RED)
        M.Ring(x, y, M.Scaled(22), 280, EMBER, WHITE, 11)
        M.Streaks(x, y, M.Scaled(24), 270, GOLD, 54)
    end)
end

-- Falling stars, to wish on.
local function Dreams(x, y)
    Milestones.Rays(x, y, 500, VIOLET, 0.5, 1.6)
    M.Sprite({ art = "star", level = 2, color = LIGHT, w = 190, x = x, y = y, fromX = 0.1, growTime = 0.4, spin = 60,
        fadeIn = 0.2, hold = 1.5, fadeOut = 0.7 })
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    for _ = 1, M.Scaled(22) do
        Later(random() * 1.8, function()
            local dx, dy = -W * (0.12 + random() * 0.12), -H * (0.1 + random() * 0.1)
            M.Bit({
                texture = M.ART .. "streak", add = true, color = random() < 0.5 and LIGHT or VIOLET, w = 50 + random() * 40,
                angle = atan2(dy, dx) - PI / 2, x = W * (0.2 + random() * 0.85), y = H * (0.7 + random() * 0.3),
                dx = dx, dy = dy, t1 = 0.55, smooth1 = "NONE", dx2 = dx * 0.4, dy2 = dy * 0.4, t2 = 0.3, smooth2 = "NONE",
            })
        end)
    end
end

-- Hearts, one for each.
local function Family(x, y)
    for i, color in ipairs({ PINK, RED, GOLD }) do
        local side = i == 1 and 0 or i == 2 and -1 or 1
        Later((i - 1) * 0.3, function()
            M.Shell(x + side * 330, y + 60 - math.abs(side) * 20, M.Scaled(26), M.HEART, color)
        end)
    end
    Milestones.Rays(x, y, 560, PINK, 0.4, 1.6)
end

-- ── The show ────────────────────────────────────────────────────────────────

-- In the order they go up. `act`: what the snowman does meanwhile.
local WISHES = {
    { text = "Be strong!",                               color = EMBER,  picture = Strong },
    { text = "Never give up!",                           color = ICE,    picture = Rise },
    { text = "New victories are waiting for you!",       color = GREEN,  picture = Victory, act = "raise" },
    { text = "May every rare mount be yours!",           color = GOLD,   picture = Mounts,  act = "wave" },
    { text = "May every boss fall before you!",          color = RED,    picture = Bosses,  act = "shake" },
    { text = "May everything you dream of come true!",   color = VIOLET, picture = Dreams,  act = "tilt" },
    { text = "All the best to you and your family!",     color = PINK,   picture = Family,  act = "wave" },
}
local PLACES = { 0.5, 0.41, 0.59 }   -- across the screen, in turn

local OPENING = 1.7                              -- seconds before the first wish
local BEAT    = 3.2                              -- from one wish to the next
local COUNT   = OPENING + #WISHES * BEAT + 0.3   -- "3"
local YEAR    = COUNT + 3
local LAST    = YEAR + 5.6                       -- the last words
local LENGTH  = YEAR + 10.5

local function Wish(i)
    local wish = WISHES[i]
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    local x, y = W * PLACES[(i - 1) % #PLACES + 1], H * 0.54
    local top = y + max(120, H * 0.16)
    Sound("DoubleWhoosh")
    M.Rocket(x, top, H * 0.5, function()
        if not playing then return end
        Sound("Blast")
        M.Flash(x, top, 420, wish.color)
        M.Sprite({ art = "glow", color = wish.color, w = 520, x = x, y = top, alpha = 0.5, fromX = 0.4, hold = 1.4, fadeOut = 0.8 })
        wish.picture(x, top)
        Words(L[wish.text], wish.color, x, y, 2)
        if wish.act then Cheer(wish.act) end
    end)
    -- Two more on each side of it, in turn.
    for n = 0, 3 do
        local side = n % 2
        Later(0.35 + n * 0.42, function()
            local sx, sy = W * (0.08 + side * 0.68 + random() * 0.16), H * (0.52 + random() * 0.32)
            M.Rocket(sx, sy, H * 0.35, function() M.Shell(sx, sy, M.Scaled(14)) end)
        end)
    end
end

-- The night sky: a shade over the world, under every bar and window. It is
-- also what Escape closes, so hiding it ends the show.
local sky
local function BuildSky()
    if sky then return end
    sky = CreateFrame("Frame", "OxedHubNewYearSky", UIParent)
    sky:SetAllPoints(UIParent)
    sky:SetFrameStrata("BACKGROUND")
    sky:SetFrameLevel(0)
    sky:EnableMouse(false)
    sky:Hide()
    local shade = sky:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetTexture(WHITE)
    shade:SetVertexColor(0.01, 0.01, 0.06, 0.5)
    sky.come = sky:CreateAnimationGroup()
    local come = sky.come:CreateAnimation("Alpha")
    come:SetDuration(1.2)
    M.SetFade(come, 0, 1)
    sky.go = sky:CreateAnimationGroup()
    local go = sky.go:CreateAnimation("Alpha")
    go:SetDuration(1.2)
    M.SetFade(go, 1, 0)
    sky.go:SetScript("OnFinished", function() sky:Hide() end)
    sky:SetScript("OnHide", function() NewYear:Stop() end)
    sky:SetScript("OnEvent", function() NewYear:Stop() end)   -- a fight
    tinsert(UISpecialFrames, "OxedHubNewYearSky")
end

function NewYear:Stop()
    if not playing then return end
    playing = false
    serial = serial + 1
    sky:UnregisterEvent("PLAYER_REGEN_DISABLED")
    sky.come:Stop()
    sky.go:Stop()
    sky:Hide()
    for _, f in pairs(boards) do
        f.group:Stop()
        f:Hide()
    end
    if visiting then
        visiting = false
        VFX.Winter:EndVisit()
    end
end

function NewYear:Play()
    if InCombatLockdown() then
        print(L["|cff00ff00OxedHub:|r the fireworks have to wait until the fight is over."])
        return
    end
    self:Stop()
    BuildSky()
    serial = serial + 1
    playing = true
    local mine = serial
    local function Goes() return mine == serial end

    sky:RegisterEvent("PLAYER_REGEN_DISABLED")
    sky:Show()
    sky.come:Play()
    -- He is built while the first wishes go up.
    visiting = VFX.Winter and VFX.Winter:Visit(LENGTH + 5) or false

    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    Milestones.Edges(GOLD, 0.5, 0.8)
    for i = 1, 3 do
        Later(0.1 + i * 0.2, function()
            local x, y = W * i * 0.25, H * (i == 2 and 0.78 or 0.66)
            M.Rocket(x, y, H * 0.45, function()
                if i == 1 then Sound("Blast") end
                M.Shell(x, y, M.Scaled(18))
            end)
        end)
    end

    for i = 1, #WISHES do
        Later(OPENING + (i - 1) * BEAT, function() Wish(i) end)
    end

    Later(COUNT, function() Milestones.CountDown(3, self:Year(), Goes, true) end)
    for i = 0, 2 do Later(COUNT + i, function() Sound("Drums") end) end
    Later(YEAR, function()
        Sound("TadaFanfare")
        Sound("Applause")
        M.Cannons(0.1, M.Scaled(60))
        M.Rain(1.2, M.Scaled(70), 6, Goes)
        Cheer("tip")
    end)
    for _, after in ipairs({ 1.1, 2.6, 4.1, 6.4, 8.6 }) do
        Later(YEAR + after, function() Sound("Blast") end)
    end
    Later(LAST, function()
        Words(L["With love, the OxedHub team"], LIGHT, W / 2, H * 0.5, 3)
        Cheer("wave")
    end)
    Later(LENGTH, function() sky.go:Play() end)
end
