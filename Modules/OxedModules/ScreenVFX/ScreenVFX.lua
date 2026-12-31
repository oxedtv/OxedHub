-- ============================================================================
-- Oxed Screen VFX (built-in OxedHub module)
-- Things on screen that are there only because they are fun:
--
--   * XP crystals: when you gain experience, honor or reputation, small cut
--     crystals burst out from under your character, fan out, and are pulled
--     into the XP bar, each landing with a spark. A line such as
--     "+1,234 experience" rises and fades.
--   * Coins: when you gain money, gold, silver and copper coins spin out the
--     same way and fly into your bags.
--   * Spiders: colourful spiders dash across the screen, during Hallow's End
--     or always (Spiders.lua, in this folder).
--   * Moments: good loot, new mounts, achievements, bosses and the like
--     (Moments.lua, loaded after this file).
--   * Combo: kills in a row count up and make the crystals bigger (Combo.lua).
--   * Milestones: back to life, new ranks, player kills, round numbers and
--     New Year (Milestones.lua).
--   * Triumphs: how a new level, a key in time and good loot look
--     (Triumphs.lua).
--   * Winter: a snowman on a snowdrift for Winter Veil, and one built while you
--     fly (Winter.lua); his page on the main window (SnowmanCard.lua).
--   * New Year's wishes: the fireworks show that page starts (NewYear.lua).
--
-- Nothing runs between gains. A crystal or coin is a frame of plain colour
-- triangles (corners placed with SetVertexOffset, set once when it is made)
-- moved by the game's own animation system; Lua only starts a flight and
-- puts the piece back in its pool when it lands. A client without
-- SetVertexOffset gets a round disc instead of the cut shape.
--
-- The layer is on the HIGH strata, so pieces pass over the action bars into
-- the bar or the bags, and takes no mouse input. It is named OxedHub* so
-- Core\PetBattleHide.lua hides it in a pet battle; it covers the screen, so
-- Core\Signature.lua leaves it alone.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local random, floor, min, max, sqrt, cos, sin, log10 =
    math.random, math.floor, math.min, math.max, math.sqrt, math.cos, math.sin, math.log10
local PI = math.pi

local DEFAULTS = {
    enabled = false,     -- off until the player switches it on
    xpKill  = true,      -- experience from kills
    xpQuest = true,      -- experience from handing in a quest
    xpOther = true,      -- any other experience: exploring, gathering, dungeon ends
    level   = true,      -- the golden burst on a new level
    honor   = true,
    rep     = true,
    money   = true,
    -- Each section has its own look (a key of STYLES, "coin" or "mix"), share
    -- of pieces in percent, and line such as "+1,234 experience".
    xpStyle    = "gem",  xpAmount    = 100, xpText    = true,
    levelStyle = "gem",  levelAmount = 100, levelText = true,
    honorStyle = "gem",  honorAmount = 100, honorText = true,
    repStyle   = "gem",  repAmount   = 100, repText   = true,
    moneyStyle = "coin", moneyAmount = 100, moneyText = true,
    momentsStyle = "spark", momentsAmount = 100, momentsText = true,  -- sparks: Moments.lua
    comboStyle = "spark",
    combo   = true,      -- kills in a row (Combo.lua)
    comboTime = 15,      -- seconds a combo waits for the next kill
    comboSide = "right", -- of your character: "left" or "right"
    spiders = "off",     -- "off", "event" (Hallow's End) or "always"; off until chosen
    deathSpiders = false, -- a swarm of spiders when you die; off until chosen
    spidersOff = false,  -- every spider off at once, whatever else says
    -- Moments.lua:
    loot    = true,      -- good loot flies into the bags
    lootFrom = 3,        -- from this quality up: 3 rare, 4 epic, 5 legendary
    collected = true,    -- a new mount, pet or toy
    spend   = true,      -- coins spill out on a big purchase
    achievement = true,
    questDone = true,    -- a quest's last objective
    craft   = true,      -- a profession point
    boss    = true,      -- skull, confetti and fireworks
    key     = true,      -- fireworks for a key in time
    -- Milestones.lua:
    revive  = true,      -- back to life
    repRank = true,      -- a new rank or renown level
    pvpKill = true,
    round   = true,      -- round numbers of gold, kills and mounts
    newYear = true,      -- midnight on December 31
    -- Winter.lua:
    winter  = "off",     -- "off", "event" (Winter Veil) or "always"; off until chosen
    winterMan = true,    -- the snowman
    winterDrift = true,  -- the snowdrift along the foot of the screen
    winterFlakes = true, -- snowflakes instead of the plain crystals
    winterFight = true,  -- gone during a fight
    winterClass = true,  -- he wears the hat, colour and weapon of the class played
    winterFlight = false, -- one built over every flight; off until chosen
    winterAlone = false, -- put on the screen from the main window's winter page
    winterPage = false,  -- that page switched something on with the module off
    winterX = 84,        -- where he stands, percent of the screen's width
    winterSize = 100,
}

local settings
local optionsWindow

-- One setting of a section: Of("xp", "Amount") is settings.xpAmount.
local function Of(section, what)
    local value = settings and settings[section .. what]
    if value == nil then return DEFAULTS[section .. what] end
    return value
end

-- 2.5.8 and before had one line and one amount for everything: hand them to
-- every section once, so nobody's choice is lost.
local function SplitOldSettings(config)
    for _, section in ipairs({ "xp", "level", "honor", "rep", "money", "moments" }) do
        if config[section .. "Text"] == nil then config[section .. "Text"] = config.text end
        if config[section .. "Amount"] == nil then config[section .. "Amount"] = config.amount end
        if section ~= "money" and section ~= "moments" and config[section .. "Style"] == nil then
            config[section .. "Style"] = config.style
        end
    end
    config.text, config.amount, config.style = nil, nil, nil
end

local GLINT = "Interface\\Cooldown\\star4"                          -- a four-point additive glint
local DOT   = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"   -- a white disc
local MAX_PER_SHAPE = 60   -- never more of one shape on screen than this

-- ── Shapes ──────────────────────────────────────────────────────────────────
-- Each facet: three points (in radii), a brightness from a light at the top
-- left, and which of its kind's three colours it takes.

local function Facet(list, a, b, c, colour, flat)
    local mx, my = (a[1] + b[1] + c[1]) / 3, (a[2] + b[2] + c[2]) / 3
    local d = sqrt(mx * mx + my * my)
    local shade = flat or 1.05
    if not flat and d > 0.3 then shade = 0.8 + 0.35 * (-mx * 0.6 + my * 0.8) / d end
    list[#list + 1] = { a, b, c, shade, colour }
end

local function Ring(n, r, offset)
    local pts = {}
    for k = 0, n - 1 do
        local t = k * 2 * PI / n + (offset or 0)
        pts[k] = { r * cos(t), r * sin(t) }
    end
    return pts
end

-- A hexagonal stone seen from above: a flat table and a ring of facets.
local GEM = {}
do
    local outer, inner = Ring(6, 1, PI / 6), Ring(6, 0.5, PI / 6)
    local centre = { 0, 0 }
    for k = 0, 5 do
        local k1 = (k + 1) % 6
        Facet(GEM, centre, inner[k], inner[k1], (k % 3) + 1)
        Facet(GEM, outer[k], outer[k1], inner[k], ((k + 1) % 3) + 1)
        Facet(GEM, outer[k1], inner[k1], inner[k], ((k + 2) % 3) + 1)
    end
end

-- A coin: a bevelled rim (colour 2) round a flat face (colour 1) with a
-- raised star in the middle (colour 3), lit from the top left.
local COIN = {}
do
    local n = 12
    local outer, inner = Ring(n, 1, 0), Ring(n, 0.78, 0)
    local centre = { 0, 0 }
    for k = 0, n - 1 do
        local k1 = (k + 1) % n
        Facet(COIN, outer[k], outer[k1], inner[k], 2)
        Facet(COIN, outer[k1], inner[k1], inner[k], 2)
        -- The face: one even brightness, a touch lighter towards the light.
        local mid = (k + 0.5) * 2 * PI / n
        Facet(COIN, centre, inner[k], inner[k1], 1, 0.95 + 0.12 * (-cos(mid) * 0.6 + sin(mid) * 0.8))
    end
    -- The star: four points (tips at 0, 90, 180, 270 degrees, the waist
    -- between them at 45, 135...), each point two facets, lit by the same
    -- light as the rim, so one side of each point is bright and one dark.
    local waist, tips = Ring(4, 0.16, PI / 4 - PI / 2), Ring(4, 0.5, 0)
    for k = 0, 3 do
        local k1 = (k + 1) % 4
        for _, pair in ipairs({ { waist[k], tips[k] }, { tips[k], waist[k1] } }) do
            local a, b = pair[1], pair[2]
            local mx, my = (a[1] + b[1]) / 3, (a[2] + b[2]) / 3
            local d = sqrt(mx * mx + my * my)
            Facet(COIN, centre, a, b, 3, 0.95 + 0.3 * (-mx * 0.6 + my * 0.8) / d)
        end
    end
end

-- A five-pointed star, each point half light and half dark.
local STAR = {}
do
    local centre = { 0, 0 }
    local tips, waist = Ring(5, 1.15, PI / 2), Ring(5, 0.5, PI / 2 + PI / 5)
    for k = 0, 4 do
        Facet(STAR, centre, tips[k], waist[k], 1)
        Facet(STAR, centre, waist[k], tips[(k + 1) % 5], 3)
    end
end

-- A heart, as a fan round its middle.
local HEART = {}
do
    local n, pts = 18, {}
    for k = 0, n - 1 do
        local t = -k * 2 * PI / n
        pts[k] = { 16 * sin(t) ^ 3 / 16,
                   (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)) / 16 }
    end
    local centre = { 0, 0 }
    for k = 0, n - 1 do
        Facet(HEART, centre, pts[k], pts[(k + 1) % n], (k % 3 == 1) and 3 or 1)
    end
end

-- A snowflake: six arms, each a thin blade with two short branches.
local SNOW = {}
do
    for k = 0, 5 do
        local t = k * PI / 3 + PI / 6
        local dx, dy = cos(t), sin(t)
        -- A point so far along the arm and so far to its left.
        local function P(along, aside)
            return { (dx * along - dy * aside) * 1.2, (dy * along + dx * aside) * 1.2 }
        end
        local centre, tip = { 0, 0 }, P(1, 0)
        Facet(SNOW, centre, P(0.5, -0.1), tip, 1, 1)
        Facet(SNOW, centre, tip, P(0.5, 0.1), 3, 1.1)
        Facet(SNOW, P(0.46, 0), P(0.62, 0), P(0.82, 0.34), 3, 1.1)
        Facet(SNOW, P(0.62, 0), P(0.46, 0), P(0.82, -0.34), 1, 1)
    end
end

-- A cube seen from its corner: a light top, a middling and a dark side.
local CUBE = {}
do
    local p, centre = Ring(6, 1, PI / 6), { 0, 0 }
    for face, shade in pairs({ [0] = 1.3, [2] = 0.95, [4] = 0.65 }) do
        Facet(CUBE, centre, p[face], p[face + 1], 1, shade)
        Facet(CUBE, centre, p[face + 1], p[(face + 2) % 6], 1, shade)
    end
end

-- `texture` instead of facets: a picture, tinted in the kind's first colour.
local SHAPES = {
    gem   = { tris = GEM,   radius = 9 },
    coin  = { tris = COIN,  radius = 10, flip = true },
    star  = { tris = STAR,  radius = 9 },
    heart = { tris = HEART, radius = 9 },
    snow  = { tris = SNOW,  radius = 10 },
    cube  = { tris = CUBE,  radius = 9 },
    skull = { tris = {}, texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", radius = 10 },
}

-- What "a bit of everything" picks from.
local STYLES = { "gem", "star", "heart", "snow", "cube", "skull" }

-- ── Kinds ───────────────────────────────────────────────────────────────────

local KINDS = {
    xp     = { shape = "gem", hex = "b38cff", label = "+%s experience", spark = { 0.75, 0.6, 1 },
               colors = { { 0.55, 0.30, 1 }, { 0.30, 0.50, 1 }, { 0.80, 0.55, 1 } } },
    honor  = { shape = "gem", hex = "ff6040", label = "+%s honor", spark = { 1, 0.55, 0.3 },
               colors = { { 1, 0.22, 0.15 }, { 1, 0.48, 0.10 }, { 0.75, 0.06, 0.10 } } },
    rep    = { shape = "gem", hex = "5cf06e", label = "+%s reputation", spark = { 0.55, 1, 0.55 },
               colors = { { 0.20, 0.90, 0.30 }, { 0.10, 0.65, 0.45 }, { 0.65, 1, 0.30 } } },
    level  = { shape = "gem", hex = "ffd633", label = "Level %s!", spark = { 1, 0.9, 0.4 },
               colors = { { 1, 0.85, 0.20 }, { 1, 0.60, 0.10 }, { 1, 1, 0.60 } } },
    gold   = { shape = "coin", spark = { 1, 0.9, 0.45 },
               colors = { { 1, 0.80, 0.22 }, { 0.80, 0.52, 0.08 }, { 1, 0.95, 0.55 } } },
    silver = { shape = "coin", spark = { 0.9, 0.95, 1 },
               colors = { { 0.82, 0.85, 0.90 }, { 0.55, 0.58, 0.64 }, { 1, 1, 1 } } },
    copper = { shape = "coin", spark = { 1, 0.7, 0.45 },
               colors = { { 0.85, 0.50, 0.25 }, { 0.58, 0.30, 0.12 }, { 1, 0.72, 0.45 } } },
}

-- ── The layer and the pools ─────────────────────────────────────────────────

local layer
local pools, made = {}, {}              -- pieces waiting to fly, and how many exist, by shape
for key in pairs(SHAPES) do pools[key], made[key] = {}, 0 end
local texts = {}                        -- the rising "+1,234 experience" lines
local nextText = 1
local canCut                            -- nil until asked: can this client move texture corners?

local function BuildLayer()
    if layer then return end
    layer = CreateFrame("Frame", "OxedHubScreenVFX", UIParent)
    layer:SetAllPoints(UIParent)
    layer:SetFrameStrata("HIGH")
    layer:EnableMouse(false)
end

-- Draws a shape on `body` (a 1x1 frame): its facets, or a plain disc on a
-- client that cannot move texture corners. Returns facets, disc.
local function Cut(body, shapeKey)
    local shape = SHAPES[shapeKey]
    local R = shape.radius
    if canCut == nil then
        local probe = body:CreateTexture(nil, "ARTWORK")
        probe:Hide()
        canCut = (probe.SetVertexOffset and pcall(probe.SetVertexOffset, probe, 1, 0, 0)) and true or false
    end

    local facets = {}
    if not canCut or shape.texture then
        local disc = body:CreateTexture(nil, "ARTWORK")
        disc:SetTexture(shape.texture or DOT)
        disc:SetSize(R * 1.8, R * 1.8)
        disc:SetPoint("CENTER")
        return facets, disc
    end
    for i, t in ipairs(shape.tris) do
        local tex = body:CreateTexture(nil, "ARTWORK")
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetSize(1, 1)
        tex:SetPoint("CENTER", body, "CENTER", 0, 0)
        -- A 1x1 texture whose corners are moved onto the facet's three
        -- points; the fourth corner joins the third.
        local a, b, p = t[1], t[2], t[3]
        tex:SetVertexOffset(1, a[1] * R + 0.5, a[2] * R - 0.5)
        tex:SetVertexOffset(2, b[1] * R + 0.5, b[2] * R + 0.5)
        tex:SetVertexOffset(3, p[1] * R - 0.5, p[2] * R - 0.5)
        tex:SetVertexOffset(4, p[1] * R - 0.5, p[2] * R + 0.5)
        facets[i] = tex
    end
    return facets
end

-- Colours a shape's facets (or disc) for a kind, each facet a touch
-- different (`jitter`), so no two pieces are quite alike.
local function Paint(facets, disc, shapeKey, kind, jitter)
    local tris = SHAPES[shapeKey].tris
    for i, tex in ipairs(facets) do
        local t = tris[i]
        local col = kind.colors[t[5]]
        local s = t[4] * (1 + (random() - 0.5) * jitter)
        tex:SetColorTexture(min(1, col[1] * s), min(1, col[2] * s), min(1, col[3] * s), 1)
    end
    if disc then
        local col = kind.colors[1]
        disc:SetVertexColor(col[1], col[2], col[3], 1)
    end
end

-- A still crystal or coin on `parent`, for the module card's preview scene
-- (Core\ModulePreviewScenes.lua): a 1x1 frame to place and scale.
OxedHub.ScreenVFX = {}
function OxedHub.ScreenVFX.NewStatic(parent, shapeKey, kindKey)
    local kind = KINDS[kindKey]
    if not (SHAPES[shapeKey] and kind) then return nil end
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(1, 1)
    local body = CreateFrame("Frame", nil, frame)
    body:SetSize(1, 1)
    body:SetPoint("CENTER")
    local facets, disc = Cut(body, shapeKey)
    Paint(facets, disc, shapeKey, kind, 0)
    return frame
end

local function NewPiece(shapeKey)
    local shape = SHAPES[shapeKey]
    local R = shape.radius
    local c = { shape = shapeKey }

    -- The outer frame flies; the inner one holds the drawing and, for a
    -- coin, turns over and over (its own animation, under the flight's).
    local frame = CreateFrame("Frame", nil, layer)
    frame:SetSize(1, 1)
    frame:Hide()
    c.frame = frame
    local body = CreateFrame("Frame", nil, frame)
    body:SetSize(1, 1)
    body:SetPoint("CENTER")

    c.facets, c.disc = Cut(body, shapeKey)

    if shape.flip then
        local flip = body:CreateAnimationGroup()
        flip:SetLooping("BOUNCE")
        local squash = flip:CreateAnimation("Scale")
        if squash.SetScaleFrom then
            squash:SetScaleFrom(1, 1)
            squash:SetScaleTo(0.1, 1)
        else
            squash:SetScale(0.1, 1)
        end
        if squash.SetOrigin then squash:SetOrigin("CENTER", 0, 0) end
        c.flipAnim = squash
        c.flip = flip
    end

    -- A turning glint over the piece (its own animation, on the texture).
    local glint = frame:CreateTexture(nil, "OVERLAY")
    glint:SetTexture(GLINT)
    glint:SetBlendMode("ADD")
    glint:SetSize(R * 2.4, R * 2.4)
    glint:SetPoint("CENTER", frame, "CENTER", -R * 0.3, R * 0.3)
    c.glint = glint
    local spin = glint:CreateAnimationGroup()
    spin:SetLooping("REPEAT")
    local turn = spin:CreateAnimation("Rotation")
    turn:SetDegrees(-360)
    turn:SetDuration(1.4)
    c.spin = spin

    -- The flight: out in a fan, then pulled into the target, shrinking.
    local g = frame:CreateAnimationGroup()
    c.group = g
    c.burst = g:CreateAnimation("Translation")
    c.burst:SetOrder(1)
    c.burst:SetSmoothing("OUT")
    local fadeIn = g:CreateAnimation("Alpha")
    fadeIn:SetOrder(1)
    fadeIn:SetDuration(0.12)
    if fadeIn.SetFromAlpha then
        fadeIn:SetFromAlpha(0)
        fadeIn:SetToAlpha(1)
    end
    c.fly = g:CreateAnimation("Translation")
    c.fly:SetOrder(2)
    c.fly:SetSmoothing("IN")
    c.shrink = g:CreateAnimation("Scale")
    c.shrink:SetOrder(2)
    if c.shrink.SetScaleFrom then
        c.shrink:SetScaleFrom(1, 1)
        c.shrink:SetScaleTo(0.45, 0.45)
    else
        c.shrink:SetScale(0.45, 0.45)
    end
    if c.shrink.SetOrigin then c.shrink:SetOrigin("CENTER", 0, 0) end

    -- The spark where it lands: on the layer, not the piece, so it stays put.
    local spark = layer:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(GLINT)
    spark:SetBlendMode("ADD")
    spark:SetSize(30, 30)
    spark:Hide()
    local sg = spark:CreateAnimationGroup()
    local grow = sg:CreateAnimation("Scale")
    if grow.SetScaleFrom then
        grow:SetScaleFrom(0.3, 0.3)
        grow:SetScaleTo(1.6, 1.6)
    else
        grow:SetScale(5, 5)
    end
    grow:SetDuration(0.35)
    local fade = sg:CreateAnimation("Alpha")
    if fade.SetFromAlpha then
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0)
    else
        fade:SetChange(-1)
    end
    fade:SetDuration(0.35)
    sg:SetScript("OnFinished", function() spark:Hide() end)
    c.spark = spark

    g:SetScript("OnFinished", function()
        frame:Hide()
        spin:Stop()
        if c.flip then c.flip:Stop() end
        spark:ClearAllPoints()
        spark:SetPoint("CENTER", layer, "BOTTOMLEFT", c.tx, c.ty)
        spark:Show()
        sg:Stop()
        sg:Play()
        local pool = pools[shapeKey]
        pool[#pool + 1] = c
    end)
    return c
end

local function Acquire(shapeKey)
    local c = table.remove(pools[shapeKey])
    if c then return c end
    if made[shapeKey] >= MAX_PER_SHAPE then return nil end
    made[shapeKey] = made[shapeKey] + 1
    return NewPiece(shapeKey)
end

-- ── Where from, where to ────────────────────────────────────────────────────

local function Plain(v)
    return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v or nil
end

-- The first of these frames that is on screen, as left, bottom, width,
-- height in the layer's units. Read inside pcall, used only when plain.
local function RectOf(names)
    for _, name in ipairs(names) do
        local f = _G[name]
        if f and f.IsVisible and f:IsVisible() then
            local ok, l, b, w, h = pcall(f.GetRect, f)
            l, b, w, h = Plain(l), Plain(b), Plain(w), Plain(h)
            if ok and l and b and w and h and w > 10 then
                local k = f:GetEffectiveScale() / layer:GetEffectiveScale()
                return l * k, b * k, w * k, h * k
            end
        end
    end
end

-- XP pieces go into the game's XP / reputation bar, somewhere along it.
local BARS = { "MainStatusTrackingBarContainer", "StatusTrackingBarManager", "MainMenuExpBar", "ReputationWatchBar" }
local function BarPoint()
    local l, b, w, h = RectOf(BARS)
    if not l then
        local W = layer:GetWidth()
        l, b, w, h = W * 0.3, 4, W * 0.4, 10
    end
    return l + w * (0.05 + random() * 0.9), b + h / 2
end

-- Coins go into the backpack button.
local BAGS = { "MainMenuBarBackpackButton", "BagsBar", "MicroButtonAndBagsBar" }
local function BagPoint()
    local l, b, w, h = RectOf(BAGS)
    if not l then return layer:GetWidth() - 60 + (random() - 0.5) * 20, 40 end
    return l + w * (0.3 + random() * 0.4), b + h * (0.3 + random() * 0.4)
end

-- Roughly where the character stands in the usual camera: the middle of the
-- screen, a little low.
local function Origin()
    return layer:GetWidth() / 2, layer:GetHeight() * 0.42
end

-- ── A burst ─────────────────────────────────────────────────────────────────

local function LaunchOne(c, kind, big, tx, ty, boost)
    local ox, oy = Origin()
    local scale = (big and (1.3 + random() * 0.7) or (0.8 + random() * 0.6)) * (boost or 1)

    -- Out in a fan, mostly upwards and to the sides.
    local angle = 0.15 * PI + random() * 0.7 * PI
    if random() < 0.25 then angle = -angle * 0.4 end
    local dist = (big and 90 or 40) + random() * (big and 140 or 80)
    local bx, by = cos(angle) * dist, sin(angle) * dist

    local sx, sy = ox + (random() - 0.5) * 30, oy + (random() - 0.5) * 20
    c.tx, c.ty = tx, ty

    Paint(c.facets, c.disc, c.shape, kind, 0.16)
    c.glint:SetVertexColor(kind.spark[1], kind.spark[2], kind.spark[3], 0.8)
    c.spark:SetVertexColor(kind.spark[1], kind.spark[2], kind.spark[3], 1)

    local frame = c.frame
    frame:SetScale(scale)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", layer, "BOTTOMLEFT", sx / scale, sy / scale)

    -- Offsets are in the frame's own (scaled) units.
    c.burst:SetOffset(bx / scale, by / scale)
    c.burst:SetDuration(0.3 + random() * 0.2)
    c.fly:SetOffset((tx - sx - bx) / scale, (ty - sy - by) / scale)
    c.fly:SetDuration(0.5 + random() * 0.35)
    c.shrink:SetDuration(c.fly:GetDuration())

    frame:Show()
    c.spin:Play()
    if c.flip then
        c.flipAnim:SetDuration(0.15 + random() * 0.15)
        c.flip:Play()
    end
    c.group:Play()
end

local function ShowText(text, section)
    if not (settings and Of(section, "Text")) then return end
    BuildLayer()
    local fs = texts[nextText]
    if not fs then
        fs = layer:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        local font = fs:GetFont()
        if font then fs:SetFont(font, 22, "OUTLINE") end
        local g = fs:CreateAnimationGroup()
        local rise = g:CreateAnimation("Translation")
        rise:SetOffset(0, 60)
        rise:SetDuration(1.8)
        rise:SetSmoothing("OUT")
        local fade = g:CreateAnimation("Alpha")
        if fade.SetFromAlpha then
            fade:SetFromAlpha(1)
            fade:SetToAlpha(0)
        else
            fade:SetChange(-1)
        end
        fade:SetStartDelay(1.0)
        fade:SetDuration(0.8)
        g:SetScript("OnFinished", function() fs:Hide() end)
        fs.group = g
        texts[nextText] = fs
    end
    nextText = nextText % 3 + 1

    local ox, oy = Origin()
    fs:ClearAllPoints()
    fs:SetPoint("BOTTOM", layer, "BOTTOMLEFT", ox, oy + 40)
    fs:SetText(text)
    fs:Show()
    fs.group:Stop()
    fs.group:Play()
end

-- The player's choice of piece for a section.
local function StyleShape(section)
    local style = Of(section, "Style")
    if style == "mix" then return STYLES[random(#STYLES)] end
    -- In winter the plain crystals are snowflakes; a look the player chose stays.
    if style == "gem" and OxedHub.ScreenVFX.Winter and OxedHub.ScreenVFX.Winter:Flakes() then return "snow" end
    return SHAPES[style] and style or (section == "money" and "coin" or "gem")
end

-- `count` pieces, each of the kind `pick(i)` returns, flying to `target()`,
-- in the section's look and `boost` times their usual size.
local function Burst(section, count, pick, target, big, boost)
    BuildLayer()
    for i = 1, count do
        C_Timer.After((i - 1) * (big and 0.025 or 0.045) + random() * 0.04, function()
            local kind = KINDS[pick(i)]
            local c = Acquire(StyleShape(section))
            if c then
                local tx, ty = target()
                LaunchOne(c, kind, big, tx, ty, boost)
            end
        end)
    end
end

local function Scaled(section, n, most)
    return max(1, min(most or 24, floor(n * Of(section, "Amount") / 100 + 0.5)))
end

local function Number(value)
    return type(value) == "number" and (BreakUpLargeNumbers or tostring)(value) or tostring(value)
end

-- `ratio` is the gain as a share of what the bar holds (a level, a rank):
-- a mob is two or three crystals, a quest a handful, a level thirty.
local function GainBurst(kindKey, value, ratio)
    local kind = KINDS[kindKey]
    local big = kindKey == "level"
    local Combo = OxedHub.ScreenVFX.Combo
    local boost = kindKey == "xp" and Combo and Combo:Boost() or 1
    local count = big and Scaled(kindKey, 30, 50) or Scaled(kindKey, (2 + (ratio or 0.02) * 80) * boost)
    Burst(kindKey, count, function() return kindKey end, BarPoint, big, boost)
    if value then
        ShowText("|cff" .. kind.hex .. L[kind.label]:format(Number(value)) .. "|r", kindKey)
    end
end

-- Money, in copper. More coins the more it is, on a log scale: a few
-- copper is two coins, a gold piece four, a hundred gold fourteen. Gold
-- coins for gold, with some silver; silver and copper below that.
local function MoneyBurst(copper)
    local goldValue = copper / 10000
    local big = goldValue >= 1000
    local count = big and Scaled("money", 30, 50) or Scaled("money", 2 + floor(log10(1 + goldValue) * 6 + 0.5))
    local function Pick()
        local r = random()
        if copper >= 10000 then return r < 0.75 and "gold" or "silver" end
        if copper >= 100 then return r < 0.7 and "silver" or "copper" end
        return "copper"
    end
    Burst("money", count, Pick, BagPoint, big)
    local shown = GetCoinTextureString and GetCoinTextureString(copper) or (Number(copper) .. "c")
    ShowText("|cffffffff+" .. shown .. "|r", "money")
end

-- What Moments.lua draws with.
do
    local VFX = OxedHub.ScreenVFX
    function VFX.Layer() BuildLayer(); return layer end
    function VFX.GetSettings() return settings end
    VFX.Plain, VFX.Origin, VFX.BagPoint, VFX.ShowText = Plain, Origin, BagPoint, ShowText
    VFX.GainBurst = GainBurst
    VFX.Of = Of
end

-- ── Watching the gains ──────────────────────────────────────────────────────

local lastXP, lastMax, lastHonor, lastHonorMax, lastMoney
local pendingMoney = 0

local function Read(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    return ok and Plain(v) or nil
end

local function Remember()
    lastXP, lastMax = Read(UnitXP, "player"), Read(UnitXPMax, "player")
    lastHonor, lastHonorMax = Read(UnitHonor, "player"), Read(UnitHonorMax, "player")
    lastMoney = Read(GetMoney)
end

-- Where a gain of experience came from, told by what happened around it:
-- a quest handed in within a moment either side, a fight in the last few
-- seconds (the game does not say which kill, and its chat line can be
-- secret in combat), or something else.
local lastQuestDone, lastCombat, inCombat = 0, 0, false

local function XPSource()
    local now = GetTime()
    if now - lastQuestDone < 1.5 then return "xpQuest" end
    if inCombat or now - lastCombat < 4 then return "xpKill" end
    return "xpOther"
end

local function OnXP()
    local cur, maxXP = Read(UnitXP, "player"), Read(UnitXPMax, "player")
    if not (cur and maxXP and lastXP and lastMax) then Remember(); return end
    local gained = cur - lastXP
    if gained < 0 then gained = (lastMax - lastXP) + cur end   -- went over a level
    lastXP, lastMax = cur, maxXP
    if gained <= 0 or maxXP <= 0 then return end
    -- A moment's wait: the quest's own event can come just after the XP.
    C_Timer.After(0.2, function()
        local source, Combo = XPSource(), OxedHub.ScreenVFX.Combo
        if source == "xpKill" and Combo then Combo:OnKillXP() end
        if settings[source] then GainBurst("xp", gained, gained / maxXP) end
    end)
end

local function OnHonor(unit)
    if unit and unit ~= "player" then return end
    local cur, maxH = Read(UnitHonor, "player"), Read(UnitHonorMax, "player")
    if not (cur and maxH and lastHonor and lastHonorMax) then Remember(); return end
    local gained = cur - lastHonor
    if gained < 0 then gained = (lastHonorMax - lastHonor) + cur end
    lastHonor, lastHonorMax = cur, maxH
    if gained > 0 and settings.honor and maxH > 0 then
        GainBurst("honor", gained, gained / maxH)
    end
end

-- Several sales or loots in a moment (a vendor run) make one burst.
local function OnMoney()
    local cur = Read(GetMoney)
    if not (cur and lastMoney) then lastMoney = cur; return end
    local before, gained = lastMoney, cur - lastMoney
    lastMoney = cur
    local M = OxedHub.ScreenVFX.Moments
    if gained < 0 and M then M:OnSpent(-gained, before) end
    if gained > 0 and OxedHub.ScreenVFX.Milestones then OxedHub.ScreenVFX.Milestones:OnMoney(cur) end
    if gained <= 0 or not settings.money then return end
    if pendingMoney == 0 then
        C_Timer.After(0.3, function()
            local total = pendingMoney
            pendingMoney = 0
            if total > 0 then MoneyBurst(total) end
        end)
    end
    pendingMoney = pendingMoney + gained
end

-- The game's "reputation decreased" line, turned into a pattern, so a loss
-- is not celebrated. Built once; false if the string is not there.
local decreasePattern
local function Decreased(msg)
    if decreasePattern == nil then
        decreasePattern = false
        local fmt = FACTION_STANDING_DECREASED
        if type(fmt) == "string" then
            local p = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
            p = p:gsub("%%[%d%%%$]*[sd]", ".+")
            decreasePattern = "^" .. p .. "$"
        end
    end
    if not decreasePattern then return false end
    local ok, hit = pcall(string.find, msg, decreasePattern)
    return ok and hit ~= nil
end

local function OnReputation(msg)
    if not settings.rep then return end
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
    if Decreased(msg) then return end
    local digits = msg:match("(%d[%d%.,%s]*)")
    local value = digits and tonumber((digits:gsub("[^%d]", "")))
    if not value or value <= 0 then return end
    -- A rank is a few thousand: a quest's 250 is a handful of crystals.
    GainBurst("rep", value, value / 3000)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, arg1)
    if not (settings and settings.enabled) then return end
    if event == "PLAYER_XP_UPDATE" then
        OnXP()
    elseif event == "PLAYER_MONEY" then
        OnMoney()
    elseif event == "HONOR_XP_UPDATE" then
        OnHonor(arg1)
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        OnReputation(arg1)
    elseif event == "PLAYER_LEVEL_UP" then
        local T, level = OxedHub.ScreenVFX.Triumphs, Plain(arg1)
        if settings.level and T and level then
            T:OnLevel(level)
        elseif settings.level then
            GainBurst("level", arg1, 1)
        end
    elseif event == "QUEST_TURNED_IN" then
        lastQuestDone = GetTime()
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat, lastCombat = false, GetTime()
    elseif event == "PLAYER_DEAD" then
        if settings.deathSpiders and OxedHub.Spiders then OxedHub.Spiders:Swarm() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        Remember()
    end
end)

-- A moment later, so the module's own on/off has been saved by then.
local function RefreshSpiders()
    C_Timer.After(0, function()
        if OxedHub.Spiders then OxedHub.Spiders:Refresh() end
    end)
end

local function RefreshWinter()
    C_Timer.After(0, function()
        if OxedHub.ScreenVFX.Winter then OxedHub.ScreenVFX.Winter:Refresh() end
    end)
end

local function Start()
    Remember()
    events:RegisterEvent("PLAYER_XP_UPDATE")
    events:RegisterEvent("PLAYER_LEVEL_UP")
    events:RegisterEvent("QUEST_TURNED_IN")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:RegisterEvent("PLAYER_DEAD")
    events:RegisterEvent("PLAYER_MONEY")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("CHAT_MSG_COMBAT_FACTION_CHANGE")
    pcall(events.RegisterEvent, events, "HONOR_XP_UPDATE")   -- not in every client
    if OxedHub.ScreenVFX.Moments then OxedHub.ScreenVFX.Moments:Start() end
    if OxedHub.ScreenVFX.Combo then OxedHub.ScreenVFX.Combo:Start() end
    if OxedHub.ScreenVFX.Milestones then
        OxedHub.ScreenVFX.Milestones:Start()
        if lastMoney then OxedHub.ScreenVFX.Milestones:OnMoney(lastMoney) end
    end
    RefreshSpiders()
    RefreshWinter()
end

local function Stop()
    events:UnregisterAllEvents()
    if OxedHub.ScreenVFX.Moments then OxedHub.ScreenVFX.Moments:Stop() end
    if OxedHub.ScreenVFX.Combo then OxedHub.ScreenVFX.Combo:Stop() end
    if OxedHub.ScreenVFX.Milestones then OxedHub.ScreenVFX.Milestones:Stop() end
    if OxedHub.ScreenVFX.Winter then OxedHub.ScreenVFX.Winter:ModuleOff() end
    RefreshSpiders()
    RefreshWinter()
end

-- ── Trying it out ───────────────────────────────────────────────────────────

-- /oxvfx [xp | quest | honor | rep | level | gold | rich | death | loot |
-- mount | spend | achievement | done | craft | boss | key | combo |
-- revive | rank | pvp | round | newyear | wishes | snowman | flight]: a burst
-- (or the death swarm) now, module on or off. "snowman mage" dresses him for
-- that class. /oxspiders lets the spiders
-- out until it is typed again.
local function Test(what)
    local rest
    what, rest = (what or ""):lower():match("^%s*(%S*)%s*(.*)")
    local M = OxedHub.ScreenVFX.Moments
    if M and M:Test(what) then return end
    local Mile = OxedHub.ScreenVFX.Milestones
    if Mile and Mile:Test(what) then return end
    if what == "snowman" then
        if OxedHub.ScreenVFX.Winter then OxedHub.ScreenVFX.Winter:Test(rest) end
        return
    end
    if what == "wishes" then
        if OxedHub.ScreenVFX.NewYear then OxedHub.ScreenVFX.NewYear:Play() end
        return
    end
    if what == "flight" then
        if OxedHub.ScreenVFX.Winter then OxedHub.ScreenVFX.Winter:TestFlight() end
        return
    end
    if what == "combo" then
        if OxedHub.ScreenVFX.Combo then OxedHub.ScreenVFX.Combo:Test() end
        return
    end
    local T = OxedHub.ScreenVFX.Triumphs
    if T and (what == "level" or what == "max") then
        BuildLayer()
        T:Level((UnitLevel and Plain(UnitLevel("player")) or 1) + (what == "max" and 0 or 1), what == "max" and 2 or nil)
    elseif what == "honor" then
        GainBurst("honor", 150, 0.03)
    elseif what == "rep" then
        GainBurst("rep", 250, 250 / 3000)
    elseif what == "quest" then
        GainBurst("xp", 12500, 0.08)
    elseif what == "gold" then
        MoneyBurst(random(2000, 40000))
    elseif what == "rich" then
        MoneyBurst(random(500, 3000) * 10000)
    elseif what == "death" then
        if OxedHub.Spiders then OxedHub.Spiders:Swarm() end
    else
        GainBurst("xp", 1234, 0.02)
    end
end

SLASH_OXEDHUBSCREENVFX1 = "/oxvfx"
SlashCmdList["OXEDHUBSCREENVFX"] = function(msg) Test(msg) end

-- ── Options ─────────────────────────────────────────────────────────────────
-- One wide window, a tab per effect and two columns on each tab, built the
-- way Quality of Life's is: each column gets the window's own builders and a
-- Heading; the columns share the window's checks list, so opening the window
-- refreshes every tab.

local WINDOW_W = 860
local COL_W = 420
local PAGE_Y = -78          -- under the tab strip
local BUILDERS = { "AddCheckbox", "AddSlider", "AddNote", "AddChoice", "AddSoundPicker", "AddColour", "AddModuleLinks" }
local TAB_TEMPLATES = { "PanelTopTabButtonTemplate", "TabButtonTemplate" }

local TABS = {
    { key = "xp",      name = "Experience",
      intro = "Crystals fly from you into the XP bar when you gain experience. Pick which kinds." },
    { key = "honor",   name = "Honor & Reputation",
      intro = "Red crystals for honor and green ones for reputation, into the same bar." },
    { key = "gold",    name = "Gold",
      intro = "Gold, silver and copper coins spin out and fly into your bags when you gain money." },
    { key = "combo",   name = "Combo",
      intro = "Kills in a row count up beside you, and the crystals grow with them." },
    { key = "moments", name = "Moments",
      intro = "Small celebrations for the good moments. Each has its own switch." },
    { key = "winter",  name = "Winter",
      intro = "A snowman at the foot of the screen, built before your eyes, and snow around him." },
    { key = "spiders", name = "Spiders",
      intro = "|cffff9a3cIn development.|r Colourful spiders dashing across the screen." },
}

-- A gold heading with a line under it, starting a part of a column.
local function Heading(col, text)
    local fs = col:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", col, "TOPLEFT", 20, col.cursorY - 12)
    fs:SetText(L[text])
    local line = col:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.85, 0.68, 0.32, 0.5)
    line:SetSize(COL_W - 40, 1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    col.cursorY = col.cursorY - 12 - fs:GetStringHeight() - 8
end

-- A row of red buttons.
local function Buttons(col, list)
    local prev
    for _, item in ipairs(list) do
        local b = CreateFrame("Button", nil, col, "UIPanelButtonTemplate")
        b:SetSize(item.width or 120, 22)
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", 8, 0)
        else
            b:SetPoint("TOPLEFT", col, "TOPLEFT", 22, col.cursorY - 6)
        end
        b:SetText(L[item.text])
        b:SetScript("OnClick", item.onClick)
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
        prev = b
    end
    col.cursorY = col.cursorY - 34
end

local function NewColumn(w, page, x, y)
    local col = CreateFrame("Frame", nil, page)
    col:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
    col:SetSize(COL_W, 10)
    col.cursorY = 0
    col.checks = w.checks
    for _, name in ipairs(BUILDERS) do col[name] = w[name] end
    col.Heading = Heading
    col.Hide = function() w:Hide() end
    col.GetLeft = function() return w:GetLeft() end
    col.GetTop = function() return w:GetTop() end
    return col
end

local function NewPage(w, tab)
    local page = CreateFrame("Frame", nil, w)
    page:SetPoint("TOPLEFT", w, "TOPLEFT", 0, PAGE_Y)
    page:SetSize(WINDOW_W, 10)
    page:Hide()

    local intro = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", page, "TOPLEFT", 24, 0)
    intro:SetWidth(WINDOW_W - 48)
    intro:SetJustifyH("LEFT")
    intro:SetTextColor(0.85, 0.85, 0.85)
    intro:SetText(L[tab.intro])
    page.top = -(intro:GetStringHeight() + 4)

    page.left = NewColumn(w, page, 0, page.top)
    page.right = NewColumn(w, page, COL_W + 10, page.top)

    page.divider = page:CreateTexture(nil, "ARTWORK")
    page.divider:SetColorTexture(0.85, 0.68, 0.32, 0.18)
    page.divider:SetWidth(1)
    page.divider:SetPoint("TOPLEFT", page, "TOPLEFT", COL_W + 5, page.top - 14)
    return page
end

local function FinishPage(page)
    local used = math.max(-page.left.cursorY, -page.right.cursorY)
    page.divider:SetHeight(math.max(1, used - 14))
    page.height = -page.top + used
end

local function NewTab(parent)
    for _, template in ipairs(TAB_TEMPLATES) do
        local ok, button = pcall(CreateFrame, "Button", nil, parent, template)
        if ok and button then return button, true end
    end
    return CreateFrame("Button", nil, parent, "UIPanelButtonTemplate"), false
end

local function ShowTab(w, key)
    w.current = key
    local base = w.strip:GetFrameLevel() + 5
    for _, tab in ipairs(w.tabs) do
        local on = tab.key == key
        tab.page:SetShown(on)
        local b = tab.button
        if b.isTab then
            if on then
                if PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, b) end
                b:SetFrameLevel(base + 5)
            else
                if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, b) end
                b:SetFrameLevel(base)
            end
        else
            b:SetNormalFontObject(on and "GameFontNormal" or "GameFontDisableSmall")
        end
        if on then
            w:SetHeight(math.max(260, -PAGE_Y + (tab.page.height or 200) + 40))
        end
    end
end

local CRYSTAL_LOOKS = {
    { value = "gem",   text = "Crystals" },
    { value = "star",  text = "Stars" },
    { value = "heart", text = "Hearts" },
    { value = "snow",  text = "Snowflakes" },
    { value = "cube",  text = "Cubes" },
    { value = "skull", text = "Skulls" },
    { value = "mix",   text = "A bit of everything" },
}
local COIN_LOOKS = { { value = "coin", text = "Coins" } }
for _, look in ipairs(CRYSTAL_LOOKS) do COIN_LOOKS[#COIN_LOOKS + 1] = look end
local SPARK_LOOKS = {
    { value = "spark",   text = "Sparks" },
    { value = "star",    text = "Stars" },
    { value = "diamond", text = "Diamonds" },
    { value = "moon",    text = "Moons" },
    { value = "skull",   text = "Skulls" },
    { value = "mix",     text = "A bit of everything" },
}

-- The rows every section ends with: its look, how much of it, its line.
-- Choosing a look shows it at once (`test`).
local function LookRows(col, section, looks, test)
    col:AddChoice(settings, section .. "Style", "Look", looks, function() Test(test) end)
    col:AddSlider(settings, section .. "Amount", "How many", 25, 200, 25, "%s: %d%%")
    col:AddCheckbox(settings, section .. "Text", "Show the rising line of text")
end

local BUILD = {
    xp = function(left, right)
        left:Heading("Experience")
        left:AddCheckbox(settings, "xpKill", "Crystals for experience from kills")
        left:AddCheckbox(settings, "xpQuest", "Crystals for experience from quests")
        left:AddCheckbox(settings, "xpOther", "Crystals for other experience",
            "Exploring, gathering, the end of a dungeon and the like.")
        LookRows(left, "xp", CRYSTAL_LOOKS, "quest")
        left:Heading("New level")
        left:AddCheckbox(settings, "level", "A golden burst on a new level",
            "The level's number slams into a seal of light over your head. Every tenth level adds fireworks, the last one a wreath too.")
        LookRows(left, "level", CRYSTAL_LOOKS, "level")

        right:Heading("Try it")
        Buttons(right, {
            { text = "Mob",   onClick = function() Test("xp") end },
            { text = "Quest", onClick = function() Test("quest") end },
            { text = "Level", onClick = function() Test("level") end },
        })
        right:AddNote("/oxvfx xp, quest or level does the same, with the module on or off.")
        right:AddNote("The game does not say where experience came from: a quest handed in a moment before counts as a quest, a fight in the last few seconds as a kill.")
    end,
    honor = function(left, right)
        left:Heading("Honor")
        left:AddCheckbox(settings, "honor", "Crystals for honor")
        LookRows(left, "honor", CRYSTAL_LOOKS, "honor")
        left:Heading("Reputation")
        left:AddCheckbox(settings, "rep", "Crystals for reputation")
        LookRows(left, "rep", CRYSTAL_LOOKS, "rep")
        left:AddNote("A loss of reputation shows nothing.")

        right:Heading("Try it")
        Buttons(right, {
            { text = "Honor",      onClick = function() Test("honor") end },
            { text = "Reputation", onClick = function() Test("rep") end },
        })
        right:AddNote("/oxvfx honor or rep does the same.")
    end,
    gold = function(left, right)
        left:Heading("Gold")
        left:AddCheckbox(settings, "money", "Coins flying into your bags for money")
        LookRows(left, "money", COIN_LOOKS, "gold")
        left:AddNote("Loot, quests, mail and sales alike. Several sales in a moment make one burst; a thousand gold or more is a big one.")

        right:Heading("Try it")
        Buttons(right, {
            { text = "Gold",         onClick = function() Test("gold") end },
            { text = "Lots of gold", onClick = function() Test("rich") end, width = 140 },
        })
        right:AddNote("/oxvfx gold or rich does the same.")
    end,
    combo = function(left, right)
        left:Heading("Combo")
        left:AddCheckbox(settings, "combo", "Count kills in a row",
            "x2, x3, x4 and on, with a flash at 5, 10, 20 and every ten after.", function()
                if OxedHub.ScreenVFX.Combo then OxedHub.ScreenVFX.Combo:Reset() end
            end)
        left:AddSlider(settings, "comboTime", "Time for the next kill", 5, 40, 1, "%s: %d s")
        left:AddChoice(settings, "comboSide", "Side of the screen", {
            { value = "right", text = "Right" },
            { value = "left",  text = "Left" },
        })
        left:AddChoice(settings, "comboStyle", "Look", SPARK_LOOKS, function() Test("combo") end)

        right:Heading("Try it")
        Buttons(right, { { text = "Combo", onClick = function() Test("combo") end } })
        right:AddNote("/oxvfx combo does the same.")
        right:AddNote("Your own kills and your pet's count. In dungeons and raids the game hides who made the kill, so the whole group's count there. Dying ends the combo.")
    end,
    moments = function(left, right)
        left:Heading("Loot and money")
        left:AddCheckbox(settings, "loot", "Good loot flies into your bags",
            "Its icon, with a trail in the colour of its quality. An epic stands in a beam of light first, a legendary falls from the sky.")
        left:AddChoice(settings, "lootFrom", "Loot from", {
            { value = 3, text = "Rare" },
            { value = 4, text = "Epic" },
            { value = 5, text = "Legendary" },
        })
        left:AddCheckbox(settings, "collected", "Fireworks for a new mount, pet or toy")
        left:AddCheckbox(settings, "spend", "Coins spill out on a big purchase",
            "A tenth of your money or more, or a thousand gold.")
        left:Heading("Progress")
        left:AddCheckbox(settings, "achievement", "Golden stars for an achievement")
        left:AddCheckbox(settings, "questDone", "A tick when a quest's last objective is done")
        left:AddCheckbox(settings, "craft", "Sparks for a profession point")
        left:AddCheckbox(settings, "repRank", "A green burst for a new reputation rank")
        left:AddCheckbox(settings, "round", "Fireworks for round numbers",
            "Gold, kills and mounts: 100,000 gold, the 1,000th kill, the 50th mount. Kills are counted from now on.")
        left:Heading("Holidays")
        left:AddCheckbox(settings, "newYear", "New Year fireworks",
            "At midnight on December 31, by your computer's clock.")

        right:Heading("Fights")
        right:AddCheckbox(settings, "boss", "A big finish when a boss is beaten",
            "A skull bursts over the boss's name, confetti flies from both sides and fireworks go up.")
        if OxedHub.IsMainline then
            right:AddCheckbox(settings, "key", "Fireworks for a Mythic+ key in time",
                "The keystone breaks over its level, with a star for each level it went up. The higher the key, the more fireworks.")
        end
        right:AddCheckbox(settings, "pvpKill", "Red shards for killing a player",
            "More of them for kills in a row. In battlegrounds and arenas an assist counts too.")
        right:AddCheckbox(settings, "revive", "A pillar of light when you come back to life")
        right:Heading("For all of these")
        LookRows(right, "moments", SPARK_LOOKS, "done")
        right:Heading("Try it")
        local function Try(text, what)
            return { text = text, width = 118, onClick = function() Test(what) end }
        end
        Buttons(right, { Try("Loot", "loot"), Try("Mount", "mount"), Try("Purchase", "spend") })
        Buttons(right, { Try("Achievement", "achievement"), Try("Quest", "done"), Try("Profession", "craft") })
        local last = { Try("Boss", "boss") }
        if OxedHub.IsMainline then last[2] = Try("Key", "key") end
        last[#last + 1] = Try("PvP kill", "pvp")
        Buttons(right, last)
        Buttons(right, { Try("Back to life", "revive"), Try("New rank", "rank"), Try("Round number", "round") })
        Buttons(right, { Try("New Year", "newyear") })
        right:AddNote("The game can hide loot messages from addons during a fight or in an instance. Such an item shows nothing.")
    end,
    winter = function(left, right)
        local function Place()
            if OxedHub.ScreenVFX.Winter then OxedHub.ScreenVFX.Winter:Place() end
        end
        left:Heading("Winter")
        left:AddChoice(settings, "winter", "Show winter", {
            { value = "off",    text = "Off" },
            { value = "event",  text = "During Winter Veil" },
            { value = "always", text = "Always" },
        }, RefreshWinter)
        left:AddCheckbox(settings, "winterMan", "A snowman",
            "Three balls of snow drop into place, then come the arms, the scarf and the hat. Now and then he waves, tilts his head or lifts his hat. When his time is over he melts.",
            RefreshWinter)
        left:AddCheckbox(settings, "winterDrift", "A snowdrift along the foot of the screen", nil, RefreshWinter)
        left:AddCheckbox(settings, "winterFlakes", "Snowflakes instead of crystals",
            "For experience, honor and reputation. A look you chose yourself stays.")
        left:AddCheckbox(settings, "winterFight", "Hide in a fight", nil, RefreshWinter)
        left:Heading("On a flight path")
        left:AddCheckbox(settings, "winterFlight", "Build a snowman while you fly",
            "Part by part over the whole flight, ready just before you land; then he melts. All year round.", RefreshWinter)
        left:Heading("The snowman")
        left:AddCheckbox(settings, "winterClass", "Dress him as the class I am playing",
            "The hat and the weapon of your class, and a scarf in its colour. Off: a top hat and a red scarf.", RefreshWinter)
        left:AddSlider(settings, "winterX", "Left to right", 5, 95, 1, "%s: %d%%", Place)
        left:AddSlider(settings, "winterSize", "Size", 50, 200, 5, "%s: %d%%", Place)

        right:Heading("Try it")
        Buttons(right, {
            { text = "Build a snowman", width = 160, onClick = function() Test("snowman") end },
            { text = "A flight", width = 120, onClick = function() Test("flight") end },
        })
        right:AddNote("/oxvfx snowman does the same: he stays for 25 seconds, then melts.")
        right:AddNote("/oxvfx snowman mage shows him dressed as a mage; any class works.")
        right:AddNote("/oxvfx flight shows a flight of 20 seconds without leaving the ground.")
        right:AddNote("Everything here is behind your bars and windows and takes no clicks. At night, by the realm's time, he is darker.")
        right:Heading("Falling snow")
        Buttons(right, { { text = "Let it snow!", width = 160, onClick = function()
            local Snow = OxedHub.Snowfall
            if Snow then Snow:SetEnabled(not Snow:IsEnabled()) end
        end } })
        right:AddNote("Turns the snowfall over the screen on and off, the same as Let it snow! on the main page. It falls only during Winter Veil.")
    end,
    spiders = function(left, right)
        left:Heading("Spiders")
        left:AddCheckbox(settings, "spidersOff", "Turn all spiders off",
            "Clears every spider from the screen at once, the swarm and /oxspiders too, and keeps them away until you untick it.",
            RefreshSpiders)
        left:AddChoice(settings, "spiders", "Show spiders", {
            { value = "off",    text = "Off" },
            { value = "event",  text = "During Hallow's End" },
            { value = "always", text = "Always" },
        }, RefreshSpiders)
        left:Heading("When you die")
        left:AddCheckbox(settings, "deathSpiders", "A swarm of spiders when you die",
            "Eight spiders for fifteen seconds, whatever the setting above says.")

        right:Heading("Try it")
        Buttons(right, {
            { text = "Die", onClick = function() Test("death") end },
            { text = "Let them out", width = 140, onClick = function()
                local S = OxedHub.Spiders
                if not S then return end
                if S:IsBlocked() then
                    print(L["|cff00ff00OxedHub:|r all spiders are turned off. Untick Turn all spiders off first."])
                    return
                end
                S.forced = not S.forced
                S:Refresh()
            end },
        })
        right:AddNote("/oxvfx death sets off the swarm; /oxspiders lets the spiders out until you type it again.")
    end,

}

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Oxed Screen VFX", WINDOW_W, 400)
        optionsWindow = w

        local strip = CreateFrame("Frame", nil, w)
        strip:SetPoint("TOPLEFT", w, "TOPLEFT", 16, -34)
        strip:SetPoint("TOPRIGHT", w, "TOPRIGHT", -16, -34)
        strip:SetHeight(32)
        w.strip = strip
        if API.AddTabLine then API:AddTabLine(w, strip, 0, 0) end
        w.tabs = {}
        local previous
        for _, tab in ipairs(TABS) do
            local button, isTab = NewTab(strip)
            button:SetText(L[tab.name])
            if isTab and PanelTemplates_TabResize then
                pcall(PanelTemplates_TabResize, button, 14, nil, 90)
            else
                button:SetSize(130, 24)
            end
            if previous then
                button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
            else
                button:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
            end
            previous = button
            button.isTab = isTab
            local key = tab.key
            button:SetScript("OnClick", function() ShowTab(w, key) end)
            w.tabs[#w.tabs + 1] = { key = key, button = button, page = NewPage(w, tab) }
        end

        for _, tab in ipairs(w.tabs) do
            BUILD[tab.key](tab.page.left, tab.page.right)
            FinishPage(tab.page)
        end
    end
    ShowTab(optionsWindow, optionsWindow.current or "xp")
    optionsWindow:Show()
end

-- ── Registering ─────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.screenvfx
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.screenvfx = config
    end
    SplitOldSettings(config)
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "screenvfx",
        name     = "Oxed Screen VFX",
        version  = "1.7.0",
        author   = "Oxed",
        category = "character",
        added    = 20261218,
        updated  = 20261231,
        keywords = { "xp", "experience", "honor", "reputation", "level", "gold", "coins", "money",
                     "spiders", "halloween", "bubbles", "crystals", "effect", "fun",
                     "loot", "mount", "achievement", "confetti", "fireworks", "combo", "kills", "pvp", "new year", "winter", "snowman", "snow", "flight", "resurrection", "boss", "quest", "profession" },
        desc     = "Crystals for XP, coins for gold flying into your bags, spiders on screen. Just for fun.",
        icon     = "Interface\\Icons\\INV_Misc_Gem_Amethyst_02",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg) settings = cfg; Start() end,
        OnDisable = function() Stop() end,
    })
end)
