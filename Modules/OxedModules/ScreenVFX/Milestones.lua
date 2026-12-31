-- ============================================================================
-- Oxed Screen VFX: milestones (part of the module in ScreenVFX.lua; loads
-- after Combo.lua and draws with Moments.lua's pieces)
--
--   * Back to life: a shaft of light, wings that spread and shed feathers.
--   * A new rank with a faction, or a renown level: chevrons slam into a
--     golden wreath over green rays.
--   * A player killed: strokes that crack the air and red shards. A third
--     stroke from the third kill in a row, red screen edges from the fifth.
--   * Round numbers: gold, kills and mounts, each number once per character.
--     Gold also throws up a fountain of coins, kills a pair of strokes.
--   * Midnight on December 31, by the computer's clock: the last seconds are
--     counted, then the year is written in sparks under fireworks.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
local M = VFX and VFX.Moments
if not (M and M.Bit) then return end

local Milestones = {}
VFX.Milestones = Milestones

local random, min, floor = math.random, math.min, math.floor
local PI = math.pi

local GOLD  = { 1, 0.85, 0.3 }
local LIGHT = { 1, 0.93, 0.65 }
local GREEN = { 0.35, 1, 0.45 }
local RED   = { 1, 0.2, 0.16 }
local BLADE = { 1, 0.55, 0.45 }
local PALE  = { 1, 0.86, 0.8 }
local EMBER = { 1, 0.42, 0.2 }

local function Settings() return VFX.GetSettings() end
local function Secret(v) return issecretvalue and issecretvalue(v) or false end
local function Number(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end

-- ── A big line of text ──────────────────────────────────────────────────────

-- `high` is how far up the screen it stands, 0.68 unless told; `always` shows
-- it with the lines of text switched off too.
local banner
local function Banner(text, size, high, always)
    if not (always or VFX.Of("moments", "Text")) then return end
    local layer = VFX.Layer()
    if not banner then
        banner = CreateFrame("Frame", nil, layer)
        banner:SetSize(600, 70)
        banner:Hide()
        banner:SetFrameLevel(layer:GetFrameLevel() + 20)   -- over the rays and sparks
        -- A dark band behind the words, a golden line above and below them.
        local band = banner:CreateTexture(nil, "BACKGROUND")
        band:SetTexture(M.ART .. "band")
        band:SetVertexColor(0, 0, 0, 0.75)
        band:SetPoint("TOPLEFT", -40, 22)
        band:SetPoint("BOTTOMRIGHT", 40, -22)
        local lines = {}
        for _, side in ipairs({ "TOP", "BOTTOM" }) do
            local line = banner:CreateTexture(nil, "ARTWORK")
            line:SetTexture(M.ART .. "line")
            line:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
            line:SetSize(560, 10)
            line:SetPoint("CENTER", banner, side, 0, 0)
            lines[#lines + 1] = line
        end
        banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        banner.font = banner.text:GetFont()
        banner.text:SetPoint("CENTER")
        local g = banner:CreateAnimationGroup()
        local pop = g:CreateAnimation("Scale")
        pop:SetOrder(1)
        pop:SetDuration(0.25)
        M.SetGrow(pop, 0.3, 1)
        local fade = g:CreateAnimation("Alpha")
        fade:SetOrder(2)
        fade:SetStartDelay(2.6)
        fade:SetDuration(0.8)
        M.SetFade(fade, 1, 0)
        g:SetScript("OnFinished", function() banner:Hide() end)
        banner.group = g

        -- The lines draw themselves out from the middle, and a gleam passes
        -- over the words. Each picture moves in a group of its own.
        banner.extras = {}
        for _, line in ipairs(lines) do
            local lg = line:CreateAnimationGroup()
            local draw = lg:CreateAnimation("Scale")
            draw:SetDuration(0.7)
            draw:SetSmoothing("OUT")
            M.SetGrow(draw, 0.05, 1)
            banner.extras[#banner.extras + 1] = lg
        end
        local gleam = banner:CreateTexture(nil, "OVERLAY", nil, 7)
        gleam:SetTexture(M.ART .. "glow")
        gleam:SetBlendMode("ADD")
        gleam:SetVertexColor(1, 0.95, 0.75, 1)
        gleam:SetSize(150, 90)
        gleam:SetPoint("CENTER", -270, 0)
        gleam:SetAlpha(0)
        local gg = gleam:CreateAnimationGroup()
        local pass = gg:CreateAnimation("Translation")
        pass:SetStartDelay(0.45)
        pass:SetDuration(0.9)
        pass:SetOffset(540, 0)
        pass:SetSmoothing("IN_OUT")
        banner.extras[#banner.extras + 1] = gg
        local shine = gleam:CreateAnimationGroup()
        local lit = shine:CreateAnimation("Alpha")
        lit:SetOrder(1)
        lit:SetStartDelay(0.45)
        lit:SetDuration(0.3)
        M.SetFade(lit, 0, 0.8)
        local dim = shine:CreateAnimation("Alpha")
        dim:SetOrder(2)
        dim:SetStartDelay(0.3)
        dim:SetDuration(0.3)
        M.SetFade(dim, 0.8, 0)
        banner.extras[#banner.extras + 1] = shine
    end
    size = size or 44
    if banner.font then banner.text:SetFont(banner.font, size, "OUTLINE") end
    banner:SetHeight(size + 30)
    banner.group:Stop()
    banner:ClearAllPoints()
    banner:SetPoint("CENTER", layer, "BOTTOMLEFT", layer:GetWidth() / 2, layer:GetHeight() * (high or 0.68))
    banner.text:SetText(text)
    banner:Show()
    banner.group:Play()
    for _, extra in ipairs(banner.extras) do
        extra:Stop()
        extra:Play()
    end
end

-- ── What each looks like ────────────────────────────────────────────────────

-- Rays turning slowly behind something.
local function Rays(x, y, size, color, alpha, hold)
    M.Sprite({ art = "rays", color = color, w = size, x = x, y = y, alpha = alpha, spin = 40, fromX = 0.5,
        fadeIn = 0.25, hold = hold, fadeOut = 0.8 })
end

-- A shock wave; `h` makes it lie flat on the ground.
local function Wave(x, y, w, h, color, alpha, time)
    M.Sprite({ art = "wave", color = color, w = w, h = h, x = x, y = y, alpha = alpha, fromX = 0.12,
        fadeIn = 0.08, fadeOut = time })
end

-- The edges of the screen lit in a colour.
local function Edges(color, alpha, hold)
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    M.Sprite({ art = "edge", color = color, w = W, h = H, x = W / 2, y = H / 2, alpha = alpha,
        fadeIn = 0.12, hold = hold, fadeOut = 0.9 })
end

Milestones.Rays, Milestones.Wave, Milestones.Edges = Rays, Wave, Edges   -- for Triumphs.lua

local FEATHER = { 1, 0.98, 0.92 }
local function Feather(x, y, dx, dy)
    M.Bit({
        texture = M.ART .. "feather", color = FEATHER, w = 28 + random() * 26,
        angle = (random() - 0.5) * 3, swing = (random() < 0.5 and -1 or 1) * (25 + random() * 25),
        x = x, y = y, dx = dx, dy = dy, t1 = 1.4 + random() * 0.6, smooth1 = "NONE",
        dx2 = -dx * 0.7, dy2 = -80, t2 = 1.1, smooth2 = "NONE",
    })
end

local function ShowRevive()
    local x, y = VFX.Origin()
    local feet = y - 70
    -- The shaft of light, standing on the ground: a wide soft one and its core.
    local tall = VFX.Layer():GetHeight() - feet + 60
    M.Sprite({ art = "beam", color = GOLD, w = 420, h = tall, x = x, y = feet + tall / 2 - 12, alpha = 0.6,
        fromX = 0.15, fromY = 1, growTime = 0.9, fadeIn = 0.25, hold = 1.5, fadeOut = 1.1 })
    M.Sprite({ art = "beam", color = LIGHT, w = 190, h = tall, x = x, y = feet + tall / 2 - 12, alpha = 0.8,
        fromX = 0.3, fromY = 1, growTime = 0.7, fadeIn = 0.15, hold = 1.2, fadeOut = 0.9 })
    M.Sprite({ art = "glow", color = LIGHT, w = 380, h = 130, x = x, y = feet, alpha = 0.8,
        fromX = 0.4, fadeIn = 0.15, hold = 1.5, fadeOut = 1.0 })
    Rays(x, y + 30, 560, GOLD, 0.35, 1.4)
    Edges(LIGHT, 0.35, 0.3)
    for i = 0, 2 do
        C_Timer.After(i * 0.35, function() Wave(x, feet, 440, 118, i == 1 and LIGHT or GOLD, 0.85, 0.9) end)
    end

    -- Wings unfold, white over a golden glow, and go up a little as they fade.
    C_Timer.After(0.3, function()
        local wy = y + 45
        M.Sprite({ art = "glow", color = GOLD, w = 620, h = 330, x = x, y = wy, alpha = 0.45, fromX = 0.3,
            growTime = 0.6, fadeIn = 0.2, hold = 1.1, fadeOut = 0.8 })
        M.Sprite({ art = "wings", solid = true, level = 2, color = FEATHER, w = 500, h = 250, x = x, y = wy, alpha = 0.95,
            fromX = 0.12, fromY = 0.65, growTime = 0.55, dy = 26, fadeIn = 0.18, hold = 1.1, fadeOut = 0.7 })
        -- Light running over them as they open.
        M.Sprite({ art = "wings", level = 3, color = LIGHT, w = 500, h = 250, x = x, y = wy, alpha = 0.8,
            fromX = 0.12, fromY = 0.65, growTime = 0.55, dy = 26, fadeIn = 0.3, hold = 0.15, fadeOut = 0.7 })
        -- A halo.
        M.Sprite({ art = "wave", level = 3, color = GOLD, w = 104, h = 30, x = x, y = y + 112, alpha = 1,
            fromX = 0.3, growTime = 0.5, dy = 26, fadeIn = 0.25, hold = 1.0, fadeOut = 0.8 })
    end)
    C_Timer.After(0.75, function() M.Flash(x, y + 50, 420, LIGHT) end)
    -- The wings come apart in feathers.
    for i = 1, M.Scaled(16) do
        C_Timer.After(1.4 + random() * 0.6, function()
            local side, out = i % 2 == 0 and 1 or -1, 50 + random() * 180
            Feather(x + side * out, y + 45 + random() * 80, side * (20 + random() * 50), -70 - random() * 60)
        end)
    end
    -- Motes going up in the light.
    for i = 1, M.Scaled(24) do
        C_Timer.After(random() * 1.8, function()
            M.Bit({
                texture = M.ART .. "spark", add = true, color = LIGHT, w = 8 + random() * 12,
                x = x + (random() - 0.5) * 170, y = feet + random() * 60,
                dx = (random() - 0.5) * 24, dy = 130 + random() * 130, t1 = 0.9, smooth1 = "NONE",
                dy2 = 90, t2 = 0.6, smooth2 = "NONE",
            })
        end)
    end
    for i = 1, M.Scaled(8) do
        C_Timer.After(0.15 + random() * 0.9, function()
            Feather(x + (random() - 0.5) * 340, y + 130 + random() * 190,
                (random() < 0.5 and -1 or 1) * (25 + random() * 50), -110 - random() * 60)
        end)
    end
end

local function ShowRank(text)
    local x, y = VFX.Origin()
    y = y + 205   -- clear of the line of text under it
    M.Sprite({ art = "glow", color = GREEN, w = 460, x = x, y = y, alpha = 0.5, fromX = 0.4, hold = 1.5, fadeOut = 0.8 })
    -- Two sets of rays, turning against each other.
    Rays(x, y, 540, GREEN, 0.55, 1.6)
    M.Sprite({ art = "rays", color = GOLD, w = 430, x = x, y = y, alpha = 0.4, angle = 0.4, spin = -50, fromX = 0.5,
        fadeIn = 0.4, hold = 1.4, fadeOut = 0.8 })
    Wave(x, y, 420, 420, GREEN, 0.9, 0.8)
    M.Streaks(x, y, M.Scaled(20), 220, GREEN, 50)
    -- The wreath closes round them.
    M.Sprite({ art = "laurel", solid = true, level = 2, color = GOLD, w = 270, x = x, y = y, fromX = 1.7, growTime = 0.4,
        fadeIn = 0.25, hold = 1.75, fadeOut = 0.5 })
    -- Three chevrons slam in, one above the other, the last of them gold.
    for i = 0, 2 do
        C_Timer.After(0.35 + i * 0.2, function()
            local last = i == 2
            local cy, color = y - 46 + i * 42, last and GOLD or GREEN
            M.Sprite({ art = "chevron", solid = true, level = 3, color = color, w = 116 - i * 12, x = x, y = cy,
                fromX = 2.4, growTime = 0.16, fadeIn = 0.1, hold = 1.45 - i * 0.2, fadeOut = 0.5 })
            C_Timer.After(0.14, function()
                M.Flash(x, cy, last and 340 or 170, color)
                if not last then return end
                Wave(x, y, 600, 600, GOLD, 0.7, 0.8)
                M.Streaks(x, y, M.Scaled(24), 250, GOLD, 54)
                M.Ring(x, cy, M.Scaled(18), 190, GOLD)
                -- A light over the whole emblem.
                M.Sprite({ art = "laurel", level = 4, color = LIGHT, w = 270, x = x, y = y, alpha = 0.9, fadeIn = 0.06, fadeOut = 0.6 })
            end)
        end)
    end
    -- Sparks going up round it while it stands.
    for i = 1, M.Scaled(16) do
        C_Timer.After(0.9 + random() * 1.0, function()
            local t = random() * 2 * PI
            M.Bit({ texture = M.ART .. "spark", add = true, color = random() < 0.5 and GOLD or GREEN, w = 10 + random() * 10,
                x = x + math.cos(t) * 125, y = y + math.sin(t) * 125, dy = 40, t1 = 0.5, dy2 = 30, t2 = 0.5, smooth2 = "NONE" })
        end)
    end
    VFX.GainBurst("rep", nil, 0.2)
    if text then VFX.ShowText("|cff5cf06e" .. text .. "|r", "moments") end
end

-- One stroke through x, y, drawn along its own way: a wide red one and its
-- white heart. `angle` turns it from the rising diagonal.
local function Stroke(x, y, size, angle)
    local way = PI / 4 + angle
    local dx, dy = math.cos(way) * size * 0.12, math.sin(way) * size * 0.12
    M.Sprite({ art = "slash", level = 2, color = RED, w = size * 1.15, x = x - dx, y = y - dy, angle = angle, dx = dx * 2, dy = dy * 2,
        fromX = 0.5, growTime = 0.14, fadeIn = 0.04, hold = 0.3, fadeOut = 0.5 })
    M.Sprite({ art = "slash", level = 3, color = PALE, w = size, x = x - dx, y = y - dy, angle = angle, dx = dx * 2, dy = dy * 2,
        fromX = 0.5, growTime = 0.12, fadeIn = 0.03, hold = 0.14, fadeOut = 0.35 })
end

local function ShowPlayerKill(streak)
    local x, y = VFX.Origin()
    y = y + 130
    local size = min(480, 300 + streak * 30)
    Stroke(x, y, size, 0)
    C_Timer.After(0.13, function() Stroke(x, y, size, PI / 2) end)
    local hit = 0.2
    if streak >= 3 then
        hit = 0.33
        C_Timer.After(0.26, function() Stroke(x, y, size * 1.2, -PI / 4) end)
    end
    -- The air cracks where they meet, and the shards fly.
    C_Timer.After(hit, function()
        M.Flash(x, y, size, PALE)
        M.Sprite({ art = "smoke", solid = true, color = { 0.4, 0.03, 0.03 }, w = size * 1.2, x = x, y = y, alpha = 0.55,
            fromX = 0.4, growTime = 0.8, spin = 25, fadeIn = 0.08, hold = 0.25, fadeOut = 0.9 })
        M.Sprite({ art = "crack", color = BLADE, w = size * 1.25, x = x, y = y, alpha = 0.95, angle = random() * 2 * PI,
            fromX = 0.3, growTime = 0.12, fadeIn = 0.03, hold = 0.35, fadeOut = 0.5 })
        M.Sprite({ art = "glow", color = RED, w = size * 1.15, x = x, y = y, alpha = 0.7, fromX = 0.4, fadeIn = 0.05, fadeOut = 0.7 })
        Wave(x, y, size * 1.2, size * 1.2, RED, 0.7, 0.6)
        M.Streaks(x, y, min(30, M.Scaled(10 + streak * 2)), size * 0.6, EMBER, 52)
        if streak >= 5 then Edges(RED, min(0.8, 0.35 + streak * 0.05), 0.3) end
        local count = min(46, M.Scaled(9 + streak * 5))
        for i = 1, count do
            local t = (i + random() * 0.7) * 2 * PI / count
            local far = (0.35 + random() * 0.4) * size
            M.Bit({
                texture = M.ART .. "shard", color = RED, w = 18 + random() * 22, angle = random() * 6.3,
                swing = (random() - 0.5) * 240,
                x = x, y = y,
                dx = math.cos(t) * far, dy = math.sin(t) * far, t1 = 0.35 + random() * 0.15,
                dx2 = math.cos(t) * far * 0.25, dy2 = -110 - random() * 60, t2 = 0.6 + random() * 0.3,
            })
        end
    end)
    if streak > 1 then VFX.ShowText("|cffff3a30x" .. streak .. "|r", "moments") end
end

-- Coins thrown up from the banner's foot, falling off the screen.
local function CoinFountain(x, y)
    for i = 1, M.Scaled(46) do
        C_Timer.After(0.2 + i * 0.035, function()
            local lean = (random() - 0.5) * 420
            M.Bit({
                texture = M.COINS[random() < 0.8 and 1 or 2], w = 16 + random() * 12, flutter = true,
                x = x + (random() - 0.5) * 60, y = y, dx = lean, dy = 150 + random() * 170, t1 = 0.5 + random() * 0.2,
                dx2 = lean * 0.9, dy2 = -y - 60, t2 = 0.9 + random() * 0.3,
            })
        end)
    end
end

-- `kind`: "gold" or "kills" adds something of its own.
local function ShowRound(text, kind)
    local layer = VFX.Layer()
    local x, y = layer:GetWidth() / 2, layer:GetHeight() * 0.68
    Rays(x, y, 660, GOLD, 0.6, 2.4)
    M.Sprite({ art = "rays", color = LIGHT, w = 520, x = x, y = y, alpha = 0.35, angle = 0.5, spin = -45, fromX = 0.5,
        fadeIn = 0.3, hold = 2.3, fadeOut = 0.8 })
    M.Flash(x, y, 520, LIGHT)
    for i = 0, 1 do
        C_Timer.After(i * 0.18, function() Wave(x, y, 560 + i * 140, 560 + i * 140, GOLD, 0.7 - i * 0.2, 0.8) end)
    end
    M.Streaks(x, y, M.Scaled(30), 280, GOLD, 58)
    M.Ring(x, y, M.Scaled(20), 240, GOLD)
    if kind == "gold" then
        CoinFountain(x, y - 40)
    elseif kind == "kills" then
        Stroke(x, y, 460, 0)
        C_Timer.After(0.15, function() Stroke(x, y, 460, PI / 2) end)
    end
    C_Timer.After(0.5, function() M.Fireworks(5, M.Scaled(16)) end)
    Banner(text)
end

-- ── The year in sparks ──────────────────────────────────────────────────────

-- Five dots across, seven down, from the top row.
local DIGITS = {
    [0] = { "01110", "10001", "10011", "10101", "11001", "10001", "01110" },
    { "00100", "01100", "00100", "00100", "00100", "00100", "01110" },
    { "01110", "10001", "00001", "00110", "01000", "10000", "11111" },
    { "01110", "10001", "00001", "00110", "00001", "10001", "01110" },
    { "00010", "00110", "01010", "10010", "11111", "00010", "00010" },
    { "11111", "10000", "11110", "00001", "00001", "10001", "01110" },
    { "00110", "01000", "10000", "11110", "10001", "10001", "01110" },
    { "11111", "00001", "00010", "00100", "01000", "01000", "01000" },
    { "01110", "10001", "10001", "01110", "10001", "10001", "01110" },
    { "01110", "10001", "10001", "01111", "00001", "00010", "01100" },
}

-- Writes a number round x, y: every spark flies from the middle to its place,
-- stays `hold` seconds twinkling, then drips away.
local function SparkNumber(number, x, y, hold)
    local layer = VFX.Layer()
    local text = tostring(number)
    local wide = #text * 6 - 1
    local cell = min(layer:GetWidth() * 0.5 / wide, layer:GetHeight() * 0.035)
    for n = 1, #text do
        local color = M.PARTY[(n - 1) % #M.PARTY + 1]
        local rows = DIGITS[tonumber(text:sub(n, n)) or 0]
        for row = 1, 7 do
            for col = 1, 5 do
                if rows[row]:sub(col, col) == "1" then
                    M.Bit({
                        texture = M.ART .. "spark", add = true, color = color, w = cell * 1.7, x = x, y = y,
                        dx = ((n - 1) * 6 + col - 1 - (wide - 1) / 2) * cell, dy = (4 - row) * cell,
                        t1 = 0.6 + random() * 0.25, hold = hold + random() * 0.5,
                        dx2 = (random() - 0.5) * 30, dy2 = -90 - random() * 90, t2 = 0.8 + random() * 0.6,
                    })
                end
            end
        end
    end
end

local function ShowNewYear(year, goes, always)
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    local x, y = W / 2, H * 0.72
    M.Flash(x, y, 900, LIGHT)
    Edges(GOLD, 0.5, 0.6)
    Rays(x, y, 860, GOLD, 0.5, 3.2)
    for i = 0, 2 do
        C_Timer.After(i * 0.2, function() Wave(x, y, 700 + i * 160, 700 + i * 160, M.PARTY[i + 2], 0.7, 0.9) end)
    end
    M.Streaks(x, y, M.Scaled(34), 340, GOLD, 64)
    SparkNumber(year, x, y, 3.4)
    Banner("|cffffd633" .. L["Happy New Year!"] .. "|r", 40, 0.5, always)
    C_Timer.After(0.6, function() M.Fireworks(26, M.Scaled(16), goes) end)
    -- The end of it: a row of them all at once.
    C_Timer.After(8.6, function()
        if goes and not goes() then return end
        for i = 1, 5 do M.Shell(W * (0.1 + i * 0.133), H * (0.66 + (i % 2) * 0.12), M.Scaled(18)) end
    end)
end

-- One of the last seconds of the year.
local function ShowSecond(left)
    local layer = VFX.Layer()
    local x, y = layer:GetWidth() / 2, layer:GetHeight() * 0.72
    M.Flash(x, y, 300, GOLD)
    Wave(x, y, 420, 420, GOLD, 0.7, 0.7)
    SparkNumber(left, x, y, 0)
end

-- `from` seconds of countdown, then the year; `goes` is asked before each and
-- before every firework, `always` is Banner's.
local function CountDown(from, year, goes, always)
    for i = 0, from do
        C_Timer.After(i, function()
            if goes and not goes() then return end
            if i == from then ShowNewYear(year, goes, always) else ShowSecond(from - i) end
        end)
    end
end

Milestones.CountDown = CountDown   -- for NewYear.lua

-- ── Numbers kept per character ──────────────────────────────────────────────
-- In a table, which the sharing of settings leaves out, and made here rather
-- than in the module's defaults, where every character would get the same one.

local function Marks()
    local s = Settings()
    local guid = UnitGUID and UnitGUID("player")
    if not s or Secret(guid) or type(guid) ~= "string" then return nil end
    if type(s.marks) ~= "table" then s.marks = {} end
    s.marks[guid] = s.marks[guid] or {}
    return s.marks[guid]
end

-- The highest of `steps` that lies above `before` and not above `now`.
local function Passed(steps, before, now)
    for i = #steps, 1, -1 do
        if steps[i] > before and steps[i] <= now then return steps[i] end
    end
end

local GOLD_STEPS = { 100, 500, 1000, 5000, 10000, 50000, 100000, 250000, 500000, 1000000, 2500000, 5000000, 9000000 }

-- The bags' copper (from ScreenVFX.lua). Counted from the most this character
-- has had, so spending and earning the same gold again is no milestone.
function Milestones:OnMoney(copper)
    local marks = Marks()
    if not marks then return end
    local gold = floor(copper / 10000)
    local before = marks.gold
    if before and gold <= before then return end
    marks.gold = gold
    local s = Settings()
    local step = before and s.enabled and s.round and Passed(GOLD_STEPS, before, gold)
    if step then
        ShowRound("|cffffffff" .. (GetCoinTextureString and GetCoinTextureString(step * 10000) or Number(step)) .. "|r", "gold")
    end
end

-- Kills (from Combo.lua), counted since the module was first switched on:
-- 100, 500 and every thousand.
function Milestones:OnKills(count)
    local marks = Marks()
    if not marks then return end
    local before = marks.kills or 0
    local now = before + count
    marks.kills = now
    local step = Passed({ 100, 500 }, before, now)
    local thousands = floor(now / 1000) * 1000
    if thousands > before then step = thousands end
    if step and Settings().round then ShowRound(L["%s kills"]:format(Number(step)), "kills") end
end

local function CountMounts()
    local C = C_MountJournal
    if not (C and C.GetMountIDs and C.GetMountInfoByID) then return nil end
    local ok, ids = pcall(C.GetMountIDs)
    if not ok or type(ids) ~= "table" then return nil end
    local count = 0
    for _, id in ipairs(ids) do
        local fine, _, _, _, _, _, _, _, _, _, _, have = pcall(C.GetMountInfoByID, id)
        if fine and not Secret(have) and have then count = count + 1 end
    end
    return count
end

local function OnMount()
    -- After the new mount's own fireworks.
    C_Timer.After(3, function()
        local count = CountMounts()
        if count and (count == 10 or count == 25 or (count > 0 and count % 50 == 0)) then
            ShowRound(L["%s mounts"]:format(Number(count)))
        end
    end)
end

-- ── Reputation ranks ────────────────────────────────────────────────────────

local ranks = {}

-- One faction by its place in the list: id, name, rank.
local function Faction(index)
    if C_Reputation and C_Reputation.GetFactionDataByIndex then
        local d = C_Reputation.GetFactionDataByIndex(index)
        if type(d) == "table" then return d.factionID, d.name, d.reaction end
    elseif GetFactionInfo then
        local name, _, rank = GetFactionInfo(index)
        return (select(14, GetFactionInfo(index))), name, rank
    end
end

local function ReadRanks(show)
    local howMany = (C_Reputation and C_Reputation.GetNumFactions) or GetNumFactions
    if not howMany then return end
    local ok, count = pcall(howMany)
    count = ok and VFX.Plain(count) or 0
    for i = 1, count do
        local fine, id, name, rank = pcall(Faction, i)
        id, rank = VFX.Plain(id), VFX.Plain(rank)
        if fine and id and id > 0 and rank then
            local before = ranks[id]
            ranks[id] = rank
            if show and before and rank > before and not Secret(name) and type(name) == "string" then
                local label = _G["FACTION_STANDING_LABEL" .. rank]
                ShowRank(type(label) == "string" and (name .. ", " .. label) or name)
            end
        end
    end
end

-- The list changes many times in a moment; read it once, a little later.
local ranksWaiting = false
local function RanksChanged()
    if ranksWaiting then return end
    ranksWaiting = true
    C_Timer.After(1.5, function()
        ranksWaiting = false
        local s = Settings()
        ReadRanks(s and s.enabled and s.repRank)
    end)
end

local function OnRenown(id, now, before)
    now, before = VFX.Plain(now), VFX.Plain(before)
    if not (now and before and now > before) then return end
    local C, name = C_MajorFactions, nil
    if C and C.GetMajorFactionData and VFX.Plain(id) then
        local ok, d = pcall(C.GetMajorFactionData, id)
        if ok and type(d) == "table" and not Secret(d.name) then name = d.name end
    end
    ShowRank(type(name) == "string" and (name .. " " .. now) or tostring(now))
end

-- ── Killing players ─────────────────────────────────────────────────────────

local STREAK_TIME = 60
local streak, lastKill, honorKills = 0, 0, nil

local function AddKill()
    local now = GetTime()
    if now - lastKill > STREAK_TIME then streak = 0 end
    streak, lastKill = streak + 1, now
    ShowPlayerKill(streak)
end

-- The running total of honorable kills, from their achievement.
local function HonorKills()
    local ok, count = pcall(function()
        return (select(9, GetAchievementCriteriaInfoByID(1487, 0)))
    end)
    return ok and not Secret(count) and tonumber(count) or nil
end

local function InPvP()
    local ok, _, kind = pcall(IsInInstance)
    if not ok or Secret(kind) then return false end
    return kind == "pvp" or kind == "arena"
end

local function OnPartyKill(attacker, target)
    if Secret(attacker) or Secret(target) then
        -- Battlegrounds and arenas hide who killed whom: there, a rise in our
        -- honorable kills tells that we had a hand in it.
        if not InPvP() then return end
        C_Timer.After(0.5, function()
            local now = HonorKills()
            if now and honorKills and now > honorKills then AddKill() end
            honorKills = now or honorKills
        end)
        return
    end
    if type(target) ~= "string" or target:sub(1, 7) ~= "Player-" then return end
    local me = UnitGUID("player")
    if not Secret(me) and attacker == me then AddKill() end
end

-- ── Back to life ────────────────────────────────────────────────────────────

local dead, lastRevive = false, 0

local function OnAlive()
    -- Also sent when the spirit is released: still a ghost then.
    C_Timer.After(0.3, function()
        if not dead then return end
        local ok, gone = pcall(UnitIsDeadOrGhost, "player")
        if not ok or Secret(gone) or gone then return end
        dead = false
        local s = Settings()
        if s and s.enabled and s.revive and GetTime() - lastRevive > 3 then
            lastRevive = GetTime()
            ShowRevive()
        end
    end)
end

-- ── New Year ────────────────────────────────────────────────────────────────

local yearSerial = 0
local function WatchNewYear()
    yearSerial = yearSerial + 1
    local mine = yearSerial
    local now = date and date("*t")
    if not (now and now.month == 12 and now.day == 31) then return end
    local left = 86400 - (now.hour * 3600 + now.min * 60 + now.sec)
    local from = min(5, left)
    C_Timer.After(left - from, function()
        CountDown(from, now.year + 1, function()
            local s = Settings()
            return mine == yearSerial and s and s.enabled and s.newYear
        end)
    end)
end

-- ── Watching ────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a1, a2, a3)
    local s = Settings()
    if not (s and s.enabled) then return end
    if event == "PLAYER_DEAD" then
        dead = true
        streak = 0
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        OnAlive()
    elseif event == "PARTY_KILL" then
        if s.pvpKill then OnPartyKill(a1, a2) end
    elseif event == "UPDATE_FACTION" then
        RanksChanged()
    elseif event == "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then
        if s.repRank then OnRenown(a1, a2, a3) end
    elseif event == "NEW_MOUNT_ADDED" then
        if s.round then OnMount() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        honorKills = HonorKills() or honorKills
        WatchNewYear()   -- a day may have passed since the last one
    end
end)

function Milestones:Start()
    for _, event in ipairs({
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PARTY_KILL", "UPDATE_FACTION",
        "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "NEW_MOUNT_ADDED", "PLAYER_ENTERING_WORLD",
    }) do
        pcall(events.RegisterEvent, events, event)   -- not every client has them all
    end
    ReadRanks(false)
    honorKills = HonorKills()
    WatchNewYear()
end

function Milestones:Stop()
    events:UnregisterAllEvents()
    yearSerial = yearSerial + 1
    dead, streak = false, 0
end

-- /oxvfx <name> and the options' buttons. True when the name is one of ours.
local TESTS = {
    revive  = ShowRevive,
    rank    = function() ShowRank(FACTION_STANDING_LABEL8) end,
    pvp     = function() ShowPlayerKill(random(1, 6)) end,
    round   = function() ShowRound(L["%s kills"]:format(Number(1000)), "kills") end,
    newyear = function()
        local now = date and date("*t")
        CountDown(3, (now and now.year or 2026) + 1)
    end,
}

function Milestones:Test(what)
    local run = TESTS[what]
    if not run then return false end
    VFX.Layer()
    run()
    return true
end
