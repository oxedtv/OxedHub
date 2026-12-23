-- ============================================================================
-- Oxed Screen VFX: the three grand ones (part of the module in ScreenVFX.lua;
-- loads after Milestones.lua and draws with the pieces of Moments.lua)
--
--   * A new level: light gathers over your head, and the level's number slams
--     into a golden seal. Every tenth level adds fireworks, the last one a
--     wreath as well.
--   * A key in time: a keystone lands with its level on it, cracks and breaks,
--     then a star for each level it went up.
--   * Good loot: rare flies into the bags as it is, epic stands in a beam
--     first, legendary falls from the sky and hangs in the light.
--
-- ScreenVFX.lua and Moments.lua watch the game and decide when; this file only
-- draws. Numbers follow the section's "line of text" switch.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
local M = VFX and VFX.Moments
local Mile = VFX and VFX.Milestones
if not (M and M.Icon and Mile and Mile.Wave) then return end

local Triumphs = {}
VFX.Triumphs = Triumphs

local random, min, max, floor, cos, sin = math.random, math.min, math.max, math.floor, math.cos, math.sin
local PI = math.pi
local Wave, Rays, Edges = Mile.Wave, Mile.Rays, Mile.Edges

local GOLD   = { 1, 0.85, 0.3 }
local LIGHT  = { 1, 0.93, 0.65 }
local AMBER  = { 1, 0.6, 0.15 }
local ARCANE = { 0.45, 0.7, 1 }
local STONE  = { 0.62, 0.72, 1 }
local DUST   = { 0.55, 0.5, 0.42 }

-- ── A number that slams in ──────────────────────────────────────────────────
-- From `from` times its size to its own in `time`, then it stays `hold` and
-- fades. With `echo` it only grows and fades at once: the ghost of a blow.

local stamps = {}

local function NewStamp()
    local s = {}
    local frame = CreateFrame("Frame", nil, VFX.Layer())
    frame:SetSize(400, 140)
    frame:Hide()
    s.frame = frame
    s.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    s.text:SetPoint("CENTER")
    s.font = s.text:GetFont()
    local g = frame:CreateAnimationGroup()
    s.group = g
    s.grow = g:CreateAnimation("Scale")
    s.grow:SetOrder(1)
    s.fade = g:CreateAnimation("Alpha")
    g:SetScript("OnFinished", function()
        frame:Hide()
        stamps[#stamps + 1] = s
    end)
    return s
end

local function Stamp(o)
    local s = table.remove(stamps) or NewStamp()
    local layer, echo = VFX.Layer(), o.echo
    if s.font then s.text:SetFont(s.font, o.size, "THICKOUTLINE") end
    s.text:SetText(o.text)
    s.text:SetTextColor(o.color[1], o.color[2], o.color[3])
    M.SetGrow(s.grow, o.from or 2.6, echo and 1.9 or 1)
    s.grow:SetDuration(o.time or 0.16)
    s.grow:SetSmoothing(echo and "OUT" or "IN")
    s.fade:SetOrder(echo and 1 or 2)
    s.fade:SetStartDelay(echo and 0 or o.hold)
    s.fade:SetDuration(echo and o.time or 0.6)
    M.SetFade(s.fade, echo and 0.6 or 1, 0)
    s.frame:ClearAllPoints()
    s.frame:SetPoint("CENTER", layer, "BOTTOMLEFT", o.x, o.y)
    s.frame:SetFrameLevel(layer:GetFrameLevel() + (echo and 9 or 10))
    s.frame:Show()
    s.group:Play()
end

local function Echo(text, size, x, y, color)
    Stamp({ text = text, size = size, x = x, y = y, color = color, from = 1, time = 0.5, echo = true })
end

-- ── Pieces the three share ──────────────────────────────────────────────────

-- The seal of light, turning.
local function Seal(x, y, size, color, alpha, hold, spin)
    M.Sprite({ art = "sigil", color = color, w = size, x = x, y = y, alpha = alpha, spin = spin, fromX = 0.3,
        growTime = 0.45, fadeIn = 0.2, hold = hold, fadeOut = 0.7 })
end

local function Glow(x, y, w, h, color, alpha, hold)
    M.Sprite({ art = "glow", color = color, w = w, h = h, x = x, y = y, alpha = alpha, fromX = 0.4,
        growTime = 0.4, fadeIn = 0.12, hold = hold, fadeOut = 0.8 })
end

-- A shaft of light standing at x, foot: a wide one in a colour and its core.
local function Shaft(x, foot, tall, wide, color, hold)
    local y = foot + tall / 2 - 12
    M.Sprite({ art = "beam", color = color, w = wide, h = tall, x = x, y = y, alpha = 0.75, fromX = 0.12, fromY = 1,
        growTime = 0.4, fadeIn = 0.12, hold = hold, fadeOut = 0.8 })
    M.Sprite({ art = "beam", color = LIGHT, w = wide * 0.36, h = tall, x = x, y = y, alpha = 0.8, fromX = 0.3, fromY = 1,
        growTime = 0.3, fadeIn = 0.08, hold = hold, fadeOut = 0.6 })
end

-- Motes going up round x over `time` seconds.
local function Motes(x, y, count, wide, color, time)
    for _ = 1, count do
        C_Timer.After(random() * time, function()
            M.Bit({
                texture = M.ART .. "spark", add = true, color = random() < 0.35 and LIGHT or color, w = 8 + random() * 12,
                x = x + (random() - 0.5) * wide, y = y + random() * 50,
                dx = (random() - 0.5) * 24, dy = 100 + random() * 120, t1 = 0.8, smooth1 = "NONE",
                dy2 = 70, t2 = 0.5, smooth2 = "NONE",
            })
        end)
    end
end

-- Puffs of dust rolling away along the ground from under a blow.
local function Dust(x, y, wide)
    for side = -1, 1, 2 do
        M.Sprite({ art = "smoke", solid = true, color = DUST, w = wide, h = wide * 0.38, x = x + side * wide * 0.25, y = y + 8,
            alpha = 0.35, fromX = 0.4, growTime = 0.8, dx = side * wide * 0.4, dy = 10, fadeIn = 0.1, hold = 0.15, fadeOut = 0.9 })
    end
end

-- ── A new level ─────────────────────────────────────────────────────────────

local function LevelShare(n)
    return max(1, floor(n * VFX.Of("level", "Amount") / 100 + 0.5))
end

-- `grand`: 1 for a tenth level, 2 for the last there is.
function Triumphs:Level(level, grand)
    local layer = VFX.Layer()
    local x, oy = VFX.Origin()
    local feet, y = oy - 70, oy + 195
    local hit = 0.55

    -- Light stands up from the ground and gathers over your head.
    Shaft(x, feet, layer:GetHeight() - feet + 60, 380, GOLD, 1.7)
    Glow(x, feet, 380, 130, LIGHT, 0.8, 1.7)
    Wave(x, feet, 440, 118, GOLD, 0.85, 0.8)
    for i = 1, LevelShare(22) do
        local t, far = i * 2.4, 150 + random() * 130
        C_Timer.After(random() * 0.18, function()
            M.Bit({
                texture = M.ART .. "spark", add = true, color = i % 3 == 0 and LIGHT or GOLD, w = 12 + random() * 12,
                x = x + cos(t) * far, y = y + sin(t) * far, dx = -cos(t) * far, dy = -sin(t) * far,
                t1 = hit - 0.2, smooth1 = "IN", t2 = 0.06,
            })
        end)
    end

    -- The seal opens, and the number slams into it.
    C_Timer.After(hit - 0.2, function()
        Seal(x, y, 330, GOLD, 0.9, 2.0, 70)
        Rays(x, y, 560, GOLD, 0.55, 1.9)
        M.Sprite({ art = "rays", color = AMBER, w = 430, x = x, y = y, alpha = 0.45, angle = 0.4, spin = -55, fromX = 0.5,
            fadeIn = 0.3, hold = 1.8, fadeOut = 0.8 })
    end)
    local text = VFX.Of("level", "Text") and tostring(level)
    C_Timer.After(hit - 0.16, function()
        if text then
            Stamp({ text = text, size = 92, x = x, y = y, color = LIGHT, hold = 1.9 })
        else
            M.Sprite({ art = "star", solid = true, level = 4, color = GOLD, w = 120, x = x, y = y, fromX = 2.6, growTime = 0.16,
                fadeIn = 0.08, hold = 1.9, fadeOut = 0.6 })
        end
    end)
    C_Timer.After(hit, function()
        if text then Echo(text, 92, x, y, GOLD) end
        M.Flash(x, y, 620, LIGHT)
        Glow(x, y, 380, 380, AMBER, 0.7, 1.4)
        Edges(GOLD, 0.45, 0.2)
        Wave(x, y, 560, 560, GOLD, 0.9, 0.7)
        C_Timer.After(0.14, function() Wave(x, y, 720, 720, AMBER, 0.5, 0.8) end)
        Wave(x, feet, 760, 200, LIGHT, 0.8, 0.9)
        Dust(x, feet, 280)
        M.Streaks(x, y, LevelShare(28), 270, GOLD, 58)
        VFX.GainBurst("level", level, 1)
        Motes(x, feet, LevelShare(22), 200, GOLD, 1.5)
    end)

    if not grand then return end
    if grand == 2 then
        C_Timer.After(hit + 0.25, function()
            M.Sprite({ art = "laurel", solid = true, level = 5, color = GOLD, w = 380, x = x, y = y, fromX = 1.7, growTime = 0.35,
                fadeIn = 0.2, hold = 1.7, fadeOut = 0.6 })
        end)
        C_Timer.After(hit + 0.6, function()
            M.Flash(x, y, 500, GOLD)
            M.Sprite({ art = "laurel", level = 6, color = LIGHT, w = 380, x = x, y = y, alpha = 0.9, fadeIn = 0.06, fadeOut = 0.6 })
            M.Streaks(x, y, LevelShare(24), 330, LIGHT, 58)
        end)
    end
    C_Timer.After(hit + 0.5, function() M.Fireworks(grand == 2 and 12 or 4, LevelShare(16)) end)
end

-- The level the game just gave (from ScreenVFX.lua). Only the drawing knows
-- which levels are special.
function Triumphs:OnLevel(level)
    local ask = GetMaxLevelForPlayerExpansion or GetMaxPlayerLevel
    local ok, top = pcall(ask or tostring)
    top = ok and VFX.Plain(top)
    self:Level(level, top and level >= top and 2 or level % 10 == 0 and 1 or nil)
end

-- ── A key in time ───────────────────────────────────────────────────────────

-- The way each of the stone's five pieces goes, in the order they were cut.
local PIECES = { { 0.55, 0.62 }, { -0.12, 0.85 }, { -0.75, 0.3 }, { -0.4, -0.35 }, { 0.6, -0.3 } }

function Triumphs:Key(level, upgrades)
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    local x, y, size = W / 2, H * 0.66, 260
    local land, crack = 0.18, 0.6
    local broken = 1.3

    -- The stone drops into its seal.
    Seal(x, y, 420, ARCANE, 0.75, 1.5, 60)
    Glow(x, y, 440, 440, ARCANE, 0.5, 1.2)
    M.Sprite({ art = "stone", solid = true, level = 2, color = STONE, w = size, x = x, y = y, fromX = 2.4, growTime = land,
        fadeIn = 0.1, hold = broken - 0.1, fadeOut = 0.04 })
    C_Timer.After(land, function()
        M.Flash(x, y, 460, ARCANE)
        Wave(x, y, 520, 520, ARCANE, 0.9, 0.7)
        M.Streaks(x, y, M.Scaled(18), 230, ARCANE, 48)
        Dust(x, y - size * 0.45, 260)
    end)
    local text = level > 0 and VFX.Of("moments", "Text") and "+" .. level
    if text then
        C_Timer.After(land + 0.12, function() Stamp({ text = text, size = 78, x = x, y = y, color = LIGHT, hold = 3.4 }) end)
    end

    -- Light breaks through the cracks, chips jump off.
    C_Timer.After(crack, function()
        M.Sprite({ art = "seams", level = 3, color = GOLD, w = size, x = x, y = y, fadeIn = 0.5, hold = broken - crack - 0.5,
            fadeOut = 0.08 })
        Glow(x, y, 300, 300, AMBER, 0.6, broken - crack - 0.1)
    end)
    for i = 1, M.Scaled(12) do
        C_Timer.After(crack + random() * (broken - crack), function()
            local t = random() * 2 * PI
            M.Bit({
                texture = M.ART .. "shard", color = STONE, w = 8 + random() * 10, angle = random() * 6, swing = 120,
                x = x + cos(t) * 60, y = y + sin(t) * 60, dx = cos(t) * 50, dy = sin(t) * 40 + 25, t1 = 0.25,
                dx2 = cos(t) * 20, dy2 = -90, t2 = 0.45,
            })
        end)
    end

    -- It breaks, and the number is left in gold light.
    C_Timer.After(broken, function()
        M.Flash(x, y, 760, LIGHT)
        Rays(x, y, 620, GOLD, 0.6, 2.0)
        M.Sprite({ art = "rays", color = AMBER, w = 480, x = x, y = y, alpha = 0.45, angle = 0.4, spin = -50, fromX = 0.5,
            fadeIn = 0.2, hold = 1.9, fadeOut = 0.8 })
        Glow(x, y, 420, 420, AMBER, 0.6, 1.6)
        Wave(x, y, 640, 640, GOLD, 0.9, 0.7)
        M.Streaks(x, y, M.Scaled(28), 300, GOLD, 58)
        if text then Echo(text, 78, x, y, GOLD) end
        for i, way in ipairs(PIECES) do
            M.Bit({
                texture = M.ART .. "stone" .. i, color = STONE, w = size, x = x, y = y,
                swing = (way[1] > 0 and -1 or 1) * (40 + random() * 40),
                dx = way[1] * 190, dy = way[2] * 150, t1 = 0.35,
                dx2 = way[1] * 130, dy2 = -300, t2 = 0.8,
            })
        end
        for i = 1, M.Scaled(22) do
            local t, far = i * 2.4, 120 + random() * 150
            M.Bit({
                texture = M.ART .. "shard", color = STONE, w = 14 + random() * 18, angle = random() * 6,
                swing = (random() - 0.5) * 240, x = x, y = y, dx = cos(t) * far, dy = sin(t) * far, t1 = 0.35 + random() * 0.15,
                dx2 = cos(t) * far * 0.25, dy2 = -140 - random() * 80, t2 = 0.6 + random() * 0.3,
            })
        end
    end)

    -- A star for each level the key went up.
    local count = max(1, min(3, upgrades or 1))
    for i = 1, count do
        local at = broken + 0.35 + (i - 1) * 0.26
        local middle = count == 3 and i == 2
        local sx, sy, w = x + (i - (count + 1) / 2) * 100, y + 125 + (middle and 24 or 0), middle and 104 or 84
        C_Timer.After(at, function()
            M.Sprite({ art = "star", solid = true, level = 4, color = GOLD, w = w, x = sx, y = sy, fromX = 2.8, growTime = 0.16,
                fadeIn = 0.08, hold = 2.1 - i * 0.26, fadeOut = 0.5 })
        end)
        C_Timer.After(at + 0.15, function()
            M.Flash(sx, sy, 260, LIGHT)
            Wave(sx, sy, 230, 230, GOLD, 0.8, 0.5)
            M.Streaks(sx, sy, M.Scaled(12), 110, GOLD, 38)
            if i < 3 then return end
            -- All three: the whole screen lights up.
            Edges(GOLD, 0.55, 0.4)
            M.Shell(W * 0.3, H * 0.74, M.Scaled(18))
            M.Shell(W * 0.7, H * 0.74, M.Scaled(18))
        end)
    end
    C_Timer.After(broken + 0.5 + count * 0.26, function()
        VFX.ShowText("|cffffd633" .. L["Keystone upgraded by %d"]:format(count) .. "|r", "moments")
        M.Fireworks(min(12, 3 + floor(level / 2)), M.Scaled(min(26, 12 + level)))
    end)
end

-- ── Good loot ───────────────────────────────────────────────────────────────

-- How long after one item the next may start.
function Triumphs:LootGap(quality)
    return (quality == 5 or quality == 6) and 1.8 or quality >= 4 and 0.7 or 0.35
end

-- The icon's trail on its way to the bags, left where it is at that moment.
-- `grand` leaves more of it.
local function Trail(x, y, tx, ty, starts, color, grand)
    local steps = grand and 24 or 14
    for i = 1, steps do
        local p = i / steps
        C_Timer.After(starts + M.FLY * p, function()
            local px, py = x + (tx - x) * p, y + (ty - y) * p
            M.Bit({
                texture = M.GLINT, add = true, color = color, w = (grand and 46 or 26) - 10 * p, x = px, y = py,
                dx = (random() - 0.5) * 14, dy = (random() - 0.5) * 14, t1 = 0.12, dy2 = -12, t2 = 0.4,
            })
            if not grand then return end
            M.Bit({
                texture = M.ART .. "spark", add = true, color = LIGHT, w = 10 + random() * 12, x = px, y = py,
                dx = (random() - 0.5) * 60, dy = (random() - 0.5) * 60, t1 = 0.25, dy2 = -50, t2 = 0.6,
            })
        end)
    end
end

-- `name` is only shown for a legendary; nil is fine.
function Triumphs:Loot(texture, quality, name)
    local layer = VFX.Layer()
    local ox, oy = VFX.Origin()
    local tx, ty = VFX.BagPoint()
    local item = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local color = item and item.r and { item.r, item.g, item.b } or GOLD

    if quality < 4 then
        local x, y = ox + (random() - 0.5) * 80, oy + 40
        M.Icon(texture, color, 40, x, y, tx, ty)
        Trail(x, y, tx, ty, M.POP + M.HOLD, color)
        return
    end

    if quality ~= 5 and quality ~= 6 then
        local x, y, hold = ox + (random() - 0.5) * 80, oy + 70, 0.8
        local leaves = M.POP + hold
        Shaft(x, y - 34, 360, 170, color, hold - 0.2)
        Glow(x, y, 240, 240, color, 0.7, hold - 0.1)
        M.Flash(x, y, 280, color)
        Wave(x, y, 260, 260, color, 0.8, 0.6)
        M.Ring(x, y, M.Scaled(16), 120, color)
        M.Icon(texture, color, 54, x, y, tx, ty, hold)
        Trail(x, y, tx, ty, leaves, color)
        C_Timer.After(leaves + M.FLY, function()
            M.Flash(tx, ty, 170, color)
            M.Ring(tx, ty, M.Scaled(8), 60, color)
        end)
        return
    end

    -- Legendary. A star falls, shedding sparks...
    local x, y, hold = ox, oy + 195, 1.6
    local top, fall = layer:GetHeight() + 40, 0.4
    local leaves = fall + M.POP + hold
    M.Bit({
        texture = M.ART .. "streak", add = true, color = LIGHT, w = 150, angle = PI, x = x, y = top,
        dy = y - top, t1 = fall, smooth1 = "IN", t2 = 0.05,
    })
    for i = 1, 8 do
        local p = i / 9
        C_Timer.After(fall * p, function()
            M.Bit({
                texture = M.GLINT, add = true, color = color, w = 18 + random() * 18, x = x, y = top + (y - top) * p * p,
                dx = (random() - 0.5) * 40, dy = 20, t1 = 0.2, dy2 = -30, t2 = 0.5,
            })
        end)
    end
    -- ...and where it stops the item hangs in a shaft of light.
    C_Timer.After(fall, function()
        local feet = oy - 70
        M.Flash(x, y, 760, color)
        M.Flash(x, y, 360, LIGHT)
        Edges(color, 0.55, 0.3)
        Shaft(x, feet, top - feet + 20, 320, color, hold + 0.1)
        Glow(x, feet, 360, 120, color, 0.8, hold)
        Wave(x, feet, 620, 165, color, 0.9, 0.9)
        Dust(x, feet, 240)
        Seal(x, y, 300, color, 0.9, hold - 0.1, 90)
        Rays(x, y, 520, color, 0.6, hold - 0.1)
        Glow(x, y, 280, 280, color, 0.8, hold)
        Wave(x, y, 520, 520, LIGHT, 0.8, 0.6)
        M.Streaks(x, y, M.Scaled(26), 260, color, 56)
        M.Ring(x, y, M.Scaled(16), 200, LIGHT)
        M.Icon(texture, color, 76, x, y, tx, ty, hold)
        Motes(x, feet, M.Scaled(26), 180, color, hold)
        if name then
            VFX.ShowText(("|cff%02x%02x%02x%s|r"):format(floor(color[1] * 255), floor(color[2] * 255), floor(color[3] * 255), name), "moments")
        end
    end)
    Trail(x, y, tx, ty, leaves, color, true)
    C_Timer.After(leaves, function()
        M.Flash(x, y, 320, LIGHT)
        Wave(x, y, 300, 300, color, 0.8, 0.5)
    end)
    C_Timer.After(leaves + M.FLY, function()
        M.Flash(tx, ty, 420, color)
        Wave(tx, ty, 300, 300, color, 0.9, 0.6)
        M.Ring(tx, ty, M.Scaled(18), 130, color)
        M.Streaks(tx, ty, M.Scaled(14), 150, LIGHT, 42)
    end)
end
