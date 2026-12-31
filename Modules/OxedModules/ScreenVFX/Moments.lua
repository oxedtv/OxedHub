-- ============================================================================
-- Oxed Screen VFX: moments (part of the module in ScreenVFX.lua, which loads
-- first and starts and stops this file)
--
--   * Good loot: its icon pops out and flies into your bags with a trail in
--     its quality's colour; epic and legendary do more first (Triumphs.lua).
--   * A new mount, pet or toy: its icon opens on screen under fireworks.
--   * A big purchase: coins spill out of your bags.
--   * An achievement: golden stars burst from its pop-up.
--   * A quest's last objective: a tick and a ring of sparks.
--   * A profession point: sparks in the profession's own colour.
--   * A boss beaten: a skull bursts under the boss's name, confetti cannons and
--     fireworks. A key in time is drawn in Triumphs.lua too.
--
-- Everything here is a small texture moved by the game's animation system.
-- Nothing runs between moments. Loot lines can be secret in a fight or an
-- instance: those are left alone, so such an item shows nothing.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
if not VFX then return end

local Moments = {}
VFX.Moments = Moments

local random, floor, min, max, cos, sin = math.random, math.floor, math.min, math.max, math.cos, math.sin
local PI = math.pi

local GLINT = "Interface\\Cooldown\\star4"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local STAR  = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local TICK  = "Interface\\RaidFrame\\ReadyCheck-Ready"
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local COINS = { "Interface\\MoneyFrame\\UI-GoldIcon", "Interface\\MoneyFrame\\UI-SilverIcon" }
local ART   = "Interface\\AddOns\\OxedHub\\Media\\Textures\\VFX\\"   -- drawn by scripts\gen-vfx-textures.js
local MAX_BITS = 420   -- never more small pieces on screen than this

local GOLD = { 1, 0.85, 0.3 }
local EMBER = { 1, 0.4, 0.15 }
local PARTY = {
    { 1, 0.3, 0.35 }, { 1, 0.8, 0.2 }, { 0.35, 0.9, 0.45 },
    { 0.3, 0.65, 1 }, { 0.75, 0.45, 1 }, { 1, 0.55, 0.85 },
}

local function Settings() return VFX.GetSettings() end

local function Secret(v) return issecretvalue and issecretvalue(v) or false end

local function Scaled(n)
    return max(1, floor(n * VFX.Of("moments", "Amount") / 100 + 0.5))
end

local function SetFade(anim, from, to)
    if anim.SetFromAlpha then
        anim:SetFromAlpha(from)
        anim:SetToAlpha(to)
    else
        anim:SetChange(to - from)
    end
end

local function SetGrow(anim, from, to)
    if anim.SetScaleFrom then
        anim:SetScaleFrom(from, from)
        anim:SetScaleTo(to, to)
    else
        anim:SetScale(to / from, to / from)
    end
    if anim.SetOrigin then anim:SetOrigin("CENTER", 0, 0) end
end

-- ── Small pieces ────────────────────────────────────────────────────────────

local bits, bitsMade = {}, 0

local function NewBit()
    local b = {}
    -- The frame travels; the texture in it flutters, each on its own.
    local frame = CreateFrame("Frame", nil, VFX.Layer())
    frame:SetSize(1, 1)
    frame:Hide()
    b.frame = frame
    b.tex = frame:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("CENTER")

    b.flutter = b.tex:CreateAnimationGroup()
    b.flutter:SetLooping("BOUNCE")
    b.squash = b.flutter:CreateAnimation("Scale")
    if b.squash.SetScaleFrom then
        b.squash:SetScaleFrom(1, 1)
        b.squash:SetScaleTo(1, 0.1)
    else
        b.squash:SetScale(1, 0.1)
    end
    if b.squash.SetOrigin then b.squash:SetOrigin("CENTER", 0, 0) end

    -- Swinging from side to side, for a feather.
    b.swing = b.tex:CreateAnimationGroup()
    b.swing:SetLooping("BOUNCE")
    b.turn = b.swing:CreateAnimation("Rotation")
    if b.turn.SetOrigin then b.turn:SetOrigin("CENTER", 0, 0) end
    b.turn:SetSmoothing("IN_OUT")

    local g = frame:CreateAnimationGroup()
    b.group = g
    b.first = g:CreateAnimation("Translation")
    b.first:SetOrder(1)
    b.second = g:CreateAnimation("Translation")
    b.second:SetOrder(2)
    b.fade = g:CreateAnimation("Alpha")
    b.fade:SetOrder(2)
    SetFade(b.fade, 1, 0)
    g:SetScript("OnFinished", function()
        frame:Hide()
        b.flutter:Stop()
        b.swing:Stop()
        bits[#bits + 1] = b
    end)
    return b
end

-- One piece: from x, y it moves by dx, dy in t1 seconds, then by dx2, dy2 in
-- t2 while it fades. `add` glows, `flutter` turns it over as it goes, `angle`
-- (radians) sets it askew and `swing` (degrees) rocks it. `hold` keeps it
-- where it arrived for so long before the second part.
local function Bit(o)
    local b = table.remove(bits)
    if not b then
        if bitsMade >= MAX_BITS then return end
        bitsMade = bitsMade + 1
        b = NewBit()
    end
    local c = o.color
    b.tex:SetTexture(o.texture)
    b.tex:SetRotation(o.angle or 0)
    b.tex:SetBlendMode(o.add and "ADD" or "BLEND")
    b.tex:SetSize(o.w, o.h or o.w)
    b.tex:SetVertexColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1, o.alpha or 1)
    b.first:SetOffset(o.dx or 0, o.dy or 0)
    b.first:SetDuration(o.t1)
    b.first:SetSmoothing(o.smooth1 or "OUT")
    b.second:SetOffset(o.dx2 or 0, o.dy2 or 0)
    b.second:SetDuration(o.t2)
    b.second:SetSmoothing(o.smooth2 or "IN")
    b.second:SetStartDelay(o.hold or 0)
    b.fade:SetDuration(o.t2)
    b.fade:SetStartDelay(o.hold or 0)

    b.frame:ClearAllPoints()
    b.frame:SetPoint("CENTER", VFX.Layer(), "BOTTOMLEFT", o.x, o.y)
    b.frame:Show()
    if o.flutter then
        b.squash:SetDuration(0.15 + random() * 0.25)
        b.flutter:Play()
    end
    if o.swing then
        b.turn:SetDegrees(o.swing)
        b.turn:SetDuration(0.7 + random() * 0.4)
        b.swing:Play()
    end
    b.group:Play()
end

-- ── Pictures that stay in place ─────────────────────────────────────────────
-- One picture from ART (`art`) at x, y: grows from fromX, fromY of its size
-- to the whole of it, comes in over `fadeIn`, stays `hold`, goes over
-- `fadeOut`. `spin` turns it by so many degrees meanwhile, `dx`, `dy` carry it
-- along. `growTime` has it full size sooner: with fromX above 1 it slams in.
-- `level` puts it over the pictures with a lower one.

local sprites = {}

local function NewSprite()
    local p = {}
    local frame = CreateFrame("Frame", nil, VFX.Layer())
    frame:SetSize(1, 1)
    frame:Hide()
    p.frame = frame
    p.tex = frame:CreateTexture(nil, "BACKGROUND")
    p.tex:SetPoint("CENTER")

    -- The picture grows and turns; the frame it is in comes and goes.
    p.move = p.tex:CreateAnimationGroup()
    p.grow = p.move:CreateAnimation("Scale")
    if p.grow.SetOrigin then p.grow:SetOrigin("CENTER", 0, 0) end
    p.grow:SetSmoothing("OUT")
    p.turn = p.move:CreateAnimation("Rotation")
    if p.turn.SetOrigin then p.turn:SetOrigin("CENTER", 0, 0) end

    p.slide = frame:CreateAnimationGroup()
    p.carry = p.slide:CreateAnimation("Translation")
    p.carry:SetSmoothing("OUT")

    local g = frame:CreateAnimationGroup()
    p.group = g
    p.come = g:CreateAnimation("Alpha")
    p.come:SetOrder(1)
    SetFade(p.come, 0, 1)
    p.go = g:CreateAnimation("Alpha")
    p.go:SetOrder(2)
    SetFade(p.go, 1, 0)
    g:SetScript("OnFinished", function()
        frame:Hide()
        p.move:Stop()
        p.slide:Stop()
        sprites[#sprites + 1] = p
    end)
    return p
end

local function Sprite(o)
    local p = table.remove(sprites) or NewSprite()
    local c = o.color
    p.tex:SetTexture(ART .. o.art)
    p.tex:SetRotation(o.angle or 0)
    p.tex:SetBlendMode(o.solid and "BLEND" or "ADD")
    p.tex:SetSize(o.w, o.h or o.w)
    p.tex:SetVertexColor(c[1], c[2], c[3], o.alpha or 1)

    -- A touch longer than the fade, so it never snaps back in sight.
    local life = (o.fadeIn or 0.15) + (o.hold or 0) + (o.fadeOut or 0.5) + 0.1
    local fx, fy = o.fromX or 1, o.fromY or o.fromX or 1
    if p.grow.SetScaleFrom then
        p.grow:SetScaleFrom(fx, fy)
        p.grow:SetScaleTo(1, 1)
    else
        p.grow:SetScale(1, 1)
    end
    p.grow:SetDuration(o.growTime or life)
    p.turn:SetDegrees(o.spin or 0)
    p.turn:SetDuration(life)
    p.come:SetDuration(o.fadeIn or 0.15)
    p.go:SetStartDelay(o.hold or 0)
    p.go:SetDuration(o.fadeOut or 0.5)

    p.frame:ClearAllPoints()
    p.frame:SetPoint("CENTER", VFX.Layer(), "BOTTOMLEFT", o.x, o.y)
    p.frame:SetFrameLevel(VFX.Layer():GetFrameLevel() + (o.level or 1))
    p.frame:Show()
    if o.dx or o.dy then
        p.carry:SetOffset(o.dx or 0, o.dy or 0)
        p.carry:SetDuration(life)
        p.slide:Play()
    end
    p.move:Play()
    p.group:Play()
end

-- What the sparks can be instead: the game's raid marks, in their own colours.
local SPARKS = {
    star    = STAR,
    diamond = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3",
    moon    = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_5",
    skull   = SKULL,
}
local MIX = { "spark", "star", "diamond", "moon", "skull" }

-- The player's choice for a section, as a texture; nil is the plain spark.
local function SparkTexture(section)
    local style = VFX.Of(section, "Style")
    if style == "mix" then style = MIX[random(#MIX)] end
    return SPARKS[style]
end

-- A ring of pieces thrown out from a point, then falling as they fade: the
-- given texture, or the section's sparks.
local function Ring(x, y, count, reach, color, given, size, section)
    for i = 1, count do
        local texture = given or SparkTexture(section or "moments")
        local color = color
        if texture and not given then color = nil end   -- a mark keeps its own colours
        local angle = (i + random() * 0.6) * 2 * PI / count
        local far = reach * (0.55 + random() * 0.45)
        Bit({
            texture = texture or GLINT, add = not texture, color = color,
            w = (size or 18) * (0.7 + random() * 0.6),
            x = x, y = y,
            dx = cos(angle) * far, dy = sin(angle) * far, t1 = 0.4 + random() * 0.2,
            dx2 = cos(angle) * far * 0.2, dy2 = -reach * (0.25 + random() * 0.25), t2 = 0.6 + random() * 0.4,
        })
    end
end

-- A soft flash of light at a point.
local flashes, nextFlash = {}, 1
local function Flash(x, y, size, color)
    local f = flashes[nextFlash]
    if not f then
        f = VFX.Layer():CreateTexture(nil, "ARTWORK")
        f:SetTexture(GLINT)
        f:SetBlendMode("ADD")
        local g = f:CreateAnimationGroup()
        local grow = g:CreateAnimation("Scale")
        SetGrow(grow, 0.2, 1.5)
        grow:SetDuration(0.5)
        local fade = g:CreateAnimation("Alpha")
        SetFade(fade, 1, 0)
        fade:SetDuration(0.5)
        g:SetScript("OnFinished", function() f:Hide() end)
        f.group = g
        flashes[nextFlash] = f
    end
    nextFlash = nextFlash % 8 + 1
    f.group:Stop()
    f:SetSize(size, size)
    f:SetVertexColor(color[1], color[2], color[3], 1)
    f:ClearAllPoints()
    f:SetPoint("CENTER", VFX.Layer(), "BOTTOMLEFT", x, y)
    f:Show()
    f.group:Play()
end

-- One streak of light thrown from x, y at `angle`, its tail behind it. `drop`
-- is how far it sinks as it goes out, over `t2`.
local function Streak(x, y, angle, reach, color, size, drop, t2)
    local dx, dy = cos(angle) * reach, sin(angle) * reach
    Bit({
        texture = ART .. "streak", add = true, color = color, w = size, angle = angle - PI / 2,
        x = x, y = y, dx = dx, dy = dy, t1 = 0.4 + random() * 0.12,
        dx2 = dx * 0.18, dy2 = dy * 0.18 - (drop or 20), t2 = t2 or 0.5 + random() * 0.25,
    })
end

local function Streaks(x, y, count, reach, color, size)
    for i = 1, count do
        Streak(x, y, (i + random() * 0.5) * 2 * PI / count, reach * (0.75 + random() * 0.25), color, size or 46)
    end
end

-- The kinds of firework. Each gets the point, the number of sparks, how far
-- they go and two colours.
local SHELLS = {
    -- Two balls of streaks, one inside the other.
    function(x, y, sparks, reach, color, second)
        Streaks(x, y, sparks, reach, color, 50)
        Streaks(x, y, floor(sparks * 0.6), reach * 0.5, second, 36)
    end,
    -- A willow: golden streaks that hang in the air and sink slowly.
    function(x, y, sparks, reach)
        for i = 1, sparks do
            Streak(x, y, (i + random() * 0.6) * 2 * PI / sparks, reach * (0.5 + random() * 0.5), GOLD, 46,
                100 + random() * 70, 1.3 + random() * 0.5)
        end
    end,
    -- A tilted ring round a small ball.
    function(x, y, sparks, reach, color, second)
        local tilt = random() * PI
        for i = 1, sparks do
            local t = i * 2 * PI / sparks
            local u, v = cos(t) * reach * 1.15, sin(t) * reach * 0.4
            Bit({
                texture = ART .. "spark", add = true, color = color, w = 22, x = x, y = y,
                dx = u * cos(tilt) - v * sin(tilt), dy = u * sin(tilt) + v * cos(tilt), t1 = 0.5,
                dy2 = -35, t2 = 0.8,
            })
        end
        Streaks(x, y, floor(sparks * 0.6), reach * 0.5, second, 36)
    end,
    -- A ball that goes on crackling where its sparks went out.
    function(x, y, sparks, reach, color)
        Streaks(x, y, sparks, reach, color, 46)
        for _ = 1, sparks do
            C_Timer.After(0.55 + random() * 0.6, function()
                local t, far = random() * 2 * PI, reach * (0.4 + random() * 0.7)
                Bit({
                    texture = GLINT, add = true, color = random() < 0.5 and GOLD or nil, w = 16 + random() * 16,
                    x = x + cos(t) * far, y = y + sin(t) * far - 12, t1 = 0.05, dy2 = -8, t2 = 0.2,
                })
            end)
        end
    end,
    -- A heart.
    function(x, y, sparks, reach, color)
        local count = max(16, sparks)
        for i = 1, count do
            local t = i * 2 * PI / count
            local across = sin(t) ^ 3
            local up = (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)) / 16
            Bit({
                texture = ART .. "spark", add = true, color = color, w = 24, x = x, y = y,
                dx = across * reach, dy = up * reach, t1 = 0.5, hold = 0.25, dy2 = -40, t2 = 0.7,
            })
        end
    end,
}

local HEART = 5

-- One firework going off at x, y: any kind in any colour unless told.
local function Shell(x, y, sparks, kind, own)
    local first = random(#PARTY)
    local color, second = own or PARTY[first], PARTY[(first + random(#PARTY - 1) - 1) % #PARTY + 1]
    local reach = 110 + random() * 60
    Flash(x, y, 150, color)
    Sprite({ art = "glow", color = color, w = 320, x = x, y = y, alpha = 0.6, fromX = 0.4, fadeIn = 0.05, fadeOut = 0.6 })
    -- Its smoke, lit by its colour, drifts off.
    Sprite({ art = "smoke", solid = true, color = { 0.25 + color[1] * 0.4, 0.25 + color[2] * 0.4, 0.25 + color[3] * 0.4 },
        w = reach * 2, x = x, y = y, alpha = 0.28, fromX = 0.5, spin = 20, dx = 30, dy = -14,
        fadeIn = 0.3, hold = 0.2, fadeOut = 1.4 })
    if not kind and SparkTexture("moments") then
        Ring(x, y, sparks, reach, color)   -- the player chose stars, moons or skulls
    else
        -- The heart is a rare one.
        SHELLS[kind or random() < 0.08 and HEART or random(4)](x, y, sparks, reach, color, second)
    end
end

-- A rocket that climbs to x, y from `climb` below it, shedding embers, and
-- calls `burst` where it stops.
local function Rocket(x, y, climb, burst)
    local lean = (random() - 0.5) * 50
    Bit({
        texture = ART .. "streak", add = true, color = GOLD, w = 64, angle = -lean / climb,
        x = x - lean, y = y - climb, dx = lean, dy = climb, t1 = 0.45, smooth1 = "NONE", t2 = 0.08,
    })
    for k = 1, 4 do
        local p = k / 5
        C_Timer.After(0.45 * p, function()
            Bit({
                texture = GLINT, add = true, color = EMBER, w = 9 + random() * 6,
                x = x - lean * (1 - p), y = y - climb * (1 - p) - 14, t1 = 0.05,
                dx2 = (random() - 0.5) * 24, dy2 = -30, t2 = 0.5,
            })
        end)
    end
    C_Timer.After(0.42, burst)
end

-- `shots` fireworks over the upper part of the screen, one after another;
-- `goes`, if given, is asked before each.
local function Fireworks(shots, sparks, goes)
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    for i = 1, shots do
        C_Timer.After((i - 1) * 0.28 + random() * 0.1, function()
            if goes and not goes() then return end
            local x, y = W * (0.22 + random() * 0.56), H * (0.58 + random() * 0.27)
            Rocket(x, y, H * (0.25 + random() * 0.1), function() Shell(x, y, sparks) end)
        end)
    end
end

-- ── Big icons ───────────────────────────────────────────────────────────────
-- Pops up at x, y; then either flies to tx, ty in FLY seconds or fades.

local icons = {}
local POP, HOLD, FLY = 0.25, 0.5, 0.6

local function NewIcon()
    local n = {}
    local frame = CreateFrame("Frame", nil, VFX.Layer())
    frame:Hide()
    n.frame = frame
    n.edge = frame:CreateTexture(nil, "BACKGROUND")
    n.edge:SetTexture(WHITE)
    n.edge:SetAllPoints()
    n.tex = frame:CreateTexture(nil, "ARTWORK")

    local _
    local function Build(flies)
        local g = frame:CreateAnimationGroup()
        local pop = g:CreateAnimation("Scale")
        pop:SetOrder(1)
        pop:SetDuration(POP)
        SetGrow(pop, 0.2, 1)
        local move
        if flies then
            -- No smoothing: the trail works out where the icon is by time.
            move = g:CreateAnimation("Translation")
            move:SetOrder(2)
        end
        local fade = g:CreateAnimation("Alpha")
        fade:SetOrder(2)
        SetFade(fade, 1, 0)
        g:SetScript("OnFinished", function()
            frame:Hide()
            icons[#icons + 1] = n
        end)
        return g, move, fade
    end
    n.flyGroup, n.move, n.flyFade = Build(true)
    n.stayGroup, _, n.stayFade = Build(false)
    return n
end

-- `hold` is how long a flying icon waits first (HOLD unless told); it bursts
-- an icon that stays: gone in a blink after that long.
local function Icon(texture, color, size, x, y, tx, ty, hold)
    local n = table.remove(icons) or NewIcon()
    local layer = VFX.Layer()
    n.frame:SetSize(size, size)
    n.frame:ClearAllPoints()
    n.frame:SetPoint("CENTER", layer, "BOTTOMLEFT", x, y)
    n.frame:SetFrameLevel(layer:GetFrameLevel() + 7)   -- over the light behind it
    n.tex:SetTexture(texture)
    n.tex:ClearAllPoints()
    if color then
        n.edge:SetVertexColor(color[1], color[2], color[3], 1)
        n.edge:Show()
        n.tex:SetPoint("TOPLEFT", 2, -2)
        n.tex:SetPoint("BOTTOMRIGHT", -2, 2)
        n.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        n.edge:Hide()
        n.tex:SetAllPoints()
        n.tex:SetTexCoord(0, 1, 0, 1)
    end
    n.frame:Show()
    if tx then
        n.move:SetOffset(tx - x, ty - y)
        n.move:SetStartDelay(hold or HOLD)
        n.move:SetDuration(FLY)
        -- It fades only as it reaches the bags.
        n.flyFade:SetStartDelay((hold or HOLD) + FLY - 0.12)
        n.flyFade:SetDuration(0.12)
        n.flyGroup:Play()
    else
        n.stayFade:SetStartDelay(hold or 1.5)
        n.stayFade:SetDuration(hold and 0.1 or 0.6)
        n.stayGroup:Play()
    end
end

-- For Combo.lua, Milestones.lua, Triumphs.lua and NewYear.lua.
Moments.Flash, Moments.Ring, Moments.Bit, Moments.Fireworks = Flash, Ring, Bit, Fireworks
Moments.Sprite, Moments.ART = Sprite, ART
Moments.Streaks, Moments.Shell, Moments.COINS, Moments.PARTY = Streaks, Shell, COINS, PARTY
Moments.Scaled, Moments.SetGrow, Moments.SetFade = Scaled, SetGrow, SetFade
Moments.Icon, Moments.GLINT = Icon, GLINT
Moments.POP, Moments.HOLD, Moments.FLY = POP, HOLD, FLY
Moments.Rocket, Moments.HEART, Moments.SKULL, Moments.STAR = Rocket, HEART, SKULL, STAR

-- ── The moments ─────────────────────────────────────────────────────────────

local function ShowLoot(texture, quality, name)
    if VFX.Triumphs then VFX.Triumphs:Loot(texture, quality, name) end
end

-- Several items at once go one after another, a better one taking longer. No
-- more than five wait, but a legendary is never left out.
local waiting, freeAt = 0, 0
local function QueueLoot(texture, quality, name)
    if not VFX.Triumphs or (waiting >= 5 and quality < 5) then return end
    local now = GetTime()
    local start = max(now, freeAt)
    freeAt = start + VFX.Triumphs:LootGap(quality)
    waiting = waiting + 1
    C_Timer.After(start - now, function()
        waiting = waiting - 1
        ShowLoot(texture, quality, name)
    end)
end

local function ShowCollected(texture)
    local ox, oy = VFX.Origin()
    local y = oy + 130
    Flash(ox, y, 340, GOLD)
    Icon(texture, GOLD, 72, ox, y)
    Ring(ox, y, Scaled(22), 150, GOLD)
    Fireworks(4, Scaled(16))
end

local function ShowSpent(copper)
    for i = 1, min(50, Scaled(18)) do
        C_Timer.After((i - 1) * 0.04, function()
            local x, y = VFX.BagPoint()
            Bit({
                texture = COINS[random() < 0.75 and 1 or 2], w = 15 + random() * 7, flutter = true,
                x = x, y = y,
                dx = -20 - random() * 110, dy = 40 + random() * 70, t1 = 0.35 + random() * 0.15,
                dx2 = -15 - random() * 50, dy2 = -(y + 130), t2 = 0.6 + random() * 0.3,
            })
        end)
    end
    if GetCoinTextureString then
        VFX.ShowText("|cffffffff-" .. GetCoinTextureString(copper) .. "|r", "moments")
    end
end

-- Where the game's achievement pop-up is, or the usual place for it.
local function AchievementPoint()
    local layer = VFX.Layer()
    local pool = AchievementAlertSystem and AchievementAlertSystem.alertFramePool
    local x, y
    pcall(function()
        for f in pool:EnumerateActive() do
            local cx, cy = f:GetCenter()
            if f:IsVisible() and VFX.Plain(cx) and VFX.Plain(cy) then
                local k = f:GetEffectiveScale() / layer:GetEffectiveScale()
                x, y = cx * k, cy * k
            end
        end
    end)
    if x and y then return x, y end
    return layer:GetWidth() / 2, layer:GetHeight() * 0.25
end

local function ShowAchievement()
    local x, y = AchievementPoint()
    Flash(x, y, 260, GOLD)
    Ring(x, y, Scaled(16), 170, nil, STAR, 20)
    Ring(x, y, Scaled(14), 130, GOLD)
end

local function ShowQuestDone()
    local ox, oy = VFX.Origin()
    local y = oy + 110
    Flash(ox, y, 190, GOLD)
    Icon(TICK, nil, 54, ox, y)
    Ring(ox, y, Scaled(14), 90, GOLD)
end

-- Sparks by profession (its skill line); gold for any other.
local CRAFT_COLORS = {
    [164] = { 1, 0.5, 0.15 },     -- blacksmithing
    [165] = { 0.8, 0.55, 0.3 },   -- leatherworking
    [171] = { 0.6, 0.35, 1 },     -- alchemy
    [182] = { 0.35, 0.95, 0.35 }, -- herbalism
    [185] = { 1, 0.7, 0.35 },     -- cooking
    [186] = { 0.75, 0.8, 0.9 },   -- mining
    [197] = { 1, 0.5, 0.8 },      -- tailoring
    [202] = { 1, 0.85, 0.3 },     -- engineering
    [333] = { 0.75, 0.45, 1 },    -- enchanting
    [356] = { 0.3, 0.7, 1 },      -- fishing
    [393] = { 0.85, 0.45, 0.3 },  -- skinning
    [755] = { 1, 0.3, 0.45 },     -- jewelcrafting
    [773] = { 0.4, 0.85, 0.95 },  -- inscription
}

local function ShowCraft(line, name, rank)
    local color = CRAFT_COLORS[line] or GOLD
    local ox, oy = VFX.Origin()
    for i = 1, Scaled(16) do
        Bit({
            texture = GLINT, add = true, color = color, w = 12 + random() * 12,
            x = ox + (random() - 0.5) * 40, y = oy - 20,
            dx = (random() - 0.5) * 160, dy = 50 + random() * 90, t1 = 0.35 + random() * 0.2,
            dx2 = (random() - 0.5) * 40, dy2 = -90 - random() * 60, t2 = 0.5 + random() * 0.3,
        })
    end
    if name and rank then
        VFX.ShowText(("|cff%02x%02x%02x%s %d|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, name, rank), "moments")
    end
end

local function Confetti(x, y, dx, dy, t, dx2, dy2, t2, smooth)
    Bit({
        texture = WHITE, color = PARTY[random(#PARTY)], flutter = true,
        w = 5 + random() * 5, h = 9 + random() * 7,
        x = x, y = y, dx = dx, dy = dy, t1 = t, smooth1 = smooth,
        dx2 = dx2, dy2 = dy2, t2 = t2, smooth2 = smooth == "NONE" and "NONE" or "IN",
    })
end

-- Confetti fired from both lower corners, `delay` seconds from now.
local function Cannons(delay, count)
    local W, H = VFX.Layer():GetWidth(), VFX.Layer():GetHeight()
    for i = 1, count do
        local side = i % 2 == 0 and 1 or -1
        C_Timer.After(delay + random() * 0.5, function()
            local reach, up = W * (0.08 + random() * 0.36), H * (0.4 + random() * 0.45)
            Confetti(W / 2 + side * W * 0.5, H * 0.04, -side * reach, up, 0.7 + random() * 0.3,
                -side * reach * 0.25, -up * 0.8, 1.6 + random() * 0.8)
        end)
    end
end

-- Confetti coming down from the top of the screen over `time` seconds; `goes`
-- as for Fireworks.
local function Rain(delay, count, time, goes)
    local W, H = VFX.Layer():GetWidth(), VFX.Layer():GetHeight()
    for i = 1, count do
        C_Timer.After(delay + random() * time, function()
            if goes and not goes() then return end
            local fall, sway = H * (0.5 + random() * 0.3), (random() - 0.5) * 120
            local t = 1.6 + random() * 0.9
            Confetti(W * random(), H + 12, sway, -fall, t, -sway * 0.3, -fall * 0.35, t * 0.35, "NONE")
        end)
    end
end

Moments.Cannons, Moments.Rain = Cannons, Rain

-- A boss beaten, in four beats: a skull slams in under the boss's name, it
-- bursts into shards, confetti cannons fire from both lower corners, and
-- fireworks go up while more confetti rains down.
local function ShowBoss(name)
    local layer = VFX.Layer()
    local W, H = layer:GetWidth(), layer:GetHeight()
    local x, y = W / 2, H * 0.64
    local burst = POP + 0.75

    Flash(x, y, 420, EMBER)
    Icon(SKULL, nil, 120, x, y, nil, nil, burst - POP)
    -- The name can be secret: handed on as it is, never looked at.
    if Secret(name) or type(name) == "string" then VFX.ShowText(name, "moments") end

    C_Timer.After(burst, function()
        Flash(x, y, 700, GOLD)
        Flash(x, y, 380, EMBER)
        Ring(x, y, Scaled(22), 300, EMBER, WHITE, 11)
        Ring(x, y, Scaled(26), 230, GOLD, nil, 26)
    end)

    Cannons(burst + 0.1, Scaled(70))
    C_Timer.After(burst + 0.7, function() Fireworks(5, Scaled(14)) end)
    Rain(burst + 0.8, Scaled(60), 1.6)
end

local function ShowKey(level, upgrades)
    if VFX.Triumphs then VFX.Triumphs:Key(level, upgrades) end
end

-- ── Loot lines ──────────────────────────────────────────────────────────────

-- How the game's "you receive" lines begin in this language. Built once.
local lootStarts
local function IsOwnLoot(msg)
    if not lootStarts then
        lootStarts = {}
        for _, name in ipairs({ "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_CREATED_SELF" }) do
            local start = type(_G[name]) == "string" and _G[name]:match("^([^%%]+)%%")
            if start then lootStarts[#lootStarts + 1] = start end
        end
    end
    for _, start in ipairs(lootStarts) do
        if msg:sub(1, #start) == start then return true end
    end
    return false
end

local HEX_QUALITY = { ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7 }

local function OnLoot(msg)
    if Secret(msg) or type(msg) ~= "string" or not IsOwnLoot(msg) then return end
    local id = tonumber(msg:match("|Hitem:(%d+)"))
    if not id then return end
    -- From the link's own colour; the item itself may not be loaded yet.
    local hex = msg:match("|cff(%x%x%x%x%x%x)|Hitem")
    local quality = tonumber(msg:match("|cnIQ(%d+):")) or (hex and HEX_QUALITY[hex:lower()])
    if not quality or quality < (Settings().lootFrom or 3) then return end
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not instant then return end
    local ok, _, _, _, _, texture, class = pcall(instant, id)
    if not (ok and texture) then return end
    -- Blue crafting materials drop by the dozen.
    if class == 7 and quality < 4 then return end
    QueueLoot(texture, quality, msg:match("|h%[(.-)%]|h"))
end

-- ── Mounts, pets and toys ───────────────────────────────────────────────────

local function CollectedIcon(event, id)
    if Secret(id) or id == nil then return nil end
    local ok, icon
    if event == "NEW_MOUNT_ADDED" and C_MountJournal and C_MountJournal.GetMountInfoByID then
        local _
        ok, _, _, icon = pcall(C_MountJournal.GetMountInfoByID, id)
    elseif event == "NEW_PET_ADDED" and C_PetJournal and C_PetJournal.GetPetInfoByPetID then
        ok, icon = pcall(function() return (select(9, C_PetJournal.GetPetInfoByPetID(id))) end)
    elseif event == "NEW_TOY_ADDED" then
        local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if instant then ok, icon = pcall(function() return (select(5, instant(id))) end) end
    end
    return ok and icon or nil
end

-- ── Professions ─────────────────────────────────────────────────────────────

local ranks = {}

-- Reads every profession's rank; with `show`, a point or a few gained sparks.
-- A bigger jump is the game still loading, or another expansion's skill.
local function ReadCrafts(show)
    if not (GetProfessions and GetProfessionInfo) then return end
    local got = { pcall(GetProfessions) }
    if not got[1] then return end
    for i = 2, 7 do
        if got[i] then
            local ok, name, _, rank, _, _, _, line = pcall(GetProfessionInfo, got[i])
            rank, line = VFX.Plain(rank), VFX.Plain(line)
            if ok and rank and line then
                local before = ranks[line]
                ranks[line] = rank
                if show and before and before > 0 and rank > before and rank - before <= 10 then
                    ShowCraft(line, name, rank)
                end
            end
        end
    end
end

-- ── Quests ──────────────────────────────────────────────────────────────────

local finished = {}

local function QuestComplete(id)
    local ask = (C_QuestLog and C_QuestLog.IsComplete) or IsQuestComplete
    if not ask then return false end
    local ok, done = pcall(ask, id)
    return ok and not Secret(done) and done == true
end

local function OnQuestProgress(id)
    if not VFX.Plain(id) or finished[id] then return end
    -- The event comes a moment before the quest log itself changes.
    C_Timer.After(0.5, function()
        if finished[id] or not QuestComplete(id) then return end
        finished[id] = true
        ShowQuestDone()
    end)
end

-- ── Keys ────────────────────────────────────────────────────────────────────

local function OnKeyDone()
    local C = C_ChallengeMode
    if not (C and C.GetChallengeCompletionInfo) then return end
    local ok, info = pcall(C.GetChallengeCompletionInfo)
    if not ok or type(info) ~= "table" or Secret(info.onTime) or not info.onTime then return end
    ShowKey(VFX.Plain(info.level) or 0, VFX.Plain(info.keystoneUpgradeLevels))
end

-- ── Watching ────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
    local s = Settings()
    if not (s and s.enabled) then return end
    if event == "CHAT_MSG_LOOT" then
        if s.loot then OnLoot(a1) end
    elseif event == "NEW_MOUNT_ADDED" or event == "NEW_PET_ADDED" or event == "NEW_TOY_ADDED" then
        local icon = s.collected and CollectedIcon(event, a1)
        if icon then ShowCollected(icon) end
    elseif event == "ACHIEVEMENT_EARNED" then
        -- a2: already earned on another character. The pop-up needs a moment.
        if s.achievement and not (Secret(a2) or a2) then C_Timer.After(0.5, ShowAchievement) end
    elseif event == "QUEST_WATCH_UPDATE" then
        if s.questDone then OnQuestProgress(a1) end
    elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        if VFX.Plain(a1) then finished[a1] = nil end
    elseif event == "SKILL_LINES_CHANGED" then
        ReadCrafts(s.craft)
    elseif event == "ENCOUNTER_END" then
        if s.boss and VFX.Plain(a5) == 1 then ShowBoss(a2) end
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        -- The result is ready a moment after the event.
        if s.key then C_Timer.After(1, OnKeyDone) end
    end
end)

local WATCHED = {
    "CHAT_MSG_LOOT", "NEW_MOUNT_ADDED", "NEW_PET_ADDED", "NEW_TOY_ADDED", "ACHIEVEMENT_EARNED",
    "QUEST_WATCH_UPDATE", "QUEST_REMOVED", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED",
    "ENCOUNTER_END", "CHALLENGE_MODE_COMPLETED",
}

function Moments:Start()
    VFX.Layer()   -- every moment measures from it, so it has to exist
    ReadCrafts(false)
    for _, event in ipairs(WATCHED) do
        pcall(events.RegisterEvent, events, event)   -- not every client has them all
    end
end

function Moments:Stop()
    events:UnregisterAllEvents()
end

-- Money left the bags (from ScreenVFX.lua): `before` is what there was. Big
-- is a tenth of it and at least a gold piece, or a thousand gold outright.
function Moments:OnSpent(copper, before)
    local s = Settings()
    if not (s and s.spend) then return end
    if copper >= 10000000 or (copper >= 10000 and copper >= before * 0.1) then ShowSpent(copper) end
end

-- /oxvfx <name> and the options' buttons. True when the name is one of ours.
local function TestLoot(quality)
    ShowLoot("Interface\\Icons\\INV_Sword_39", quality, "Thunderfury")
end
local testQuality = 5
local TESTS = {
    -- Rare, epic, legendary, one after another.
    loot = function()
        testQuality = testQuality % 5 + 1
        if testQuality < 3 then testQuality = 3 end
        TestLoot(testQuality)
    end,
    rare = function() TestLoot(3) end,
    epic = function() TestLoot(4) end,
    legendary = function() TestLoot(5) end,
    mount = function() ShowCollected("Interface\\Icons\\Ability_Mount_RidingHorse") end,
    spend = function() ShowSpent(random(1000, 5000) * 10000) end,
    achievement = ShowAchievement,
    done = ShowQuestDone,
    craft = function()
        local lines = {}
        for line in pairs(CRAFT_COLORS) do lines[#lines + 1] = line end
        ShowCraft(lines[random(#lines)])
    end,
    boss = function() ShowBoss("Ragnaros") end,
    key = function() ShowKey(random(2, 20), random(1, 3)) end,
}

function Moments:Test(what)
    local run = TESTS[what]
    if not run then return false end
    VFX.Layer()
    run()
    return true
end
