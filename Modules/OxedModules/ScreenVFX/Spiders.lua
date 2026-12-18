-- ============================================================================
-- Spiders: while an event that wants them is on (Hallow's End, `spiders =
-- true` in Modules\CalendarEvents.lua), or after /oxspiders, colourful
-- low-poly spiders dash across the screen, stop short, dash again and leave
-- by an edge, their legs stepping in the real alternating gait.
--
-- No image files. The body is cut into triangles, each a plain colour
-- texture whose four corners are moved with SetVertexOffset (the fourth
-- corner sits on the third), so the spider can be turned to face where it
-- runs. Legs are lines. A client without SetVertexOffset gets two plain
-- discs for a body instead.
--
-- Lua runs every frame only while a spider is on screen (a few seconds, then
-- a long rest). Legs are redrawn at most 60 times a second, the body only
-- when the spider has turned and at most 30 times a second. No new run
-- starts in combat.
--
-- The layer sits on the BACKGROUND strata, over the world and under every
-- other frame, so bars, unit frames and windows stay clean. It takes no mouse
-- input. It is named OxedHub* so Core\PetBattleHide.lua hides it in a pet
-- battle; it is wider than any window, so Core\Signature.lua leaves it alone.
--
-- Switched by the Oxed Screen VFX module (off, during Hallow's End, always).
-- ============================================================================

local addonName, OxedHub = ...
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Spiders = {}
OxedHub.Spiders = Spiders

local sin, cos, sqrt, atan2, random, min, abs, floor =
    math.sin, math.cos, math.sqrt, math.atan2, math.random, math.min, math.abs, math.floor
local PI = math.pi

local SIZES = { 120, 100, 140, 110, 85, 95, 75, 105 }   -- body length in pixels, one per spider
local USUAL = 4   -- how many of them run normally; the rest join a swarm
local DOT = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"   -- a soft white disc
local STRIDE = 0.18                    -- how far a foot swings, in body lengths

local layer          -- the full-screen frame, built on first use
local runners = {}

-- ── Settings ────────────────────────────────────────────────────────────────
-- Part of the Oxed Screen VFX module (ScreenVFX.lua): its saved table holds
-- `spiders` = "off", "event" (while Hallow's End runs) or "always".

local function Settings()
    local db = type(OxedHubDB) == "table" and OxedHubDB.modules
    local cfg = db and db.screenvfx
    return type(cfg) == "table" and cfg or nil
end

-- "Turn all spiders off": wins over everything else, /oxspiders and the
-- death swarm included, and clears them from the screen at once.
function Spiders:IsBlocked()
    local cfg = Settings()
    return cfg ~= nil and cfg.spidersOff == true
end

-- Spiders wanted now by the module (not counting /oxspiders).
function Spiders:IsEnabled()
    local cfg = Settings()
    if not (cfg and cfg.enabled) then return false end
    if cfg.spiders == "always" then return true end
    return cfg.spiders == "event" and self:IsSeason()
end

-- ── The shape ───────────────────────────────────────────────────────────────
-- In body lengths: lx to the spider's right, ly forward.

local VERTS = {}   -- { lx, ly }
local TRIS = {}    -- { a, b, c, part, angle, shade }

local function V(x, y)
    VERTS[#VERTS + 1] = { x, y }
    return #VERTS
end

-- One facet. Its colour comes from where it sits around the part's centre
-- (so the colours run round the body), its brightness from a light at the
-- front left, which is what makes the facets read as a cut gem.
local function Tri(a, b, c, part, cx, cy)
    local A, B, C = VERTS[a], VERTS[b], VERTS[c]
    local mx = (A[1] + B[1] + C[1]) / 3 - cx
    local my = (A[2] + B[2] + C[2]) / 3 - cy
    local d = sqrt(mx * mx + my * my)
    local shade = 0.85
    if d > 0.001 then
        shade = 0.82 + 0.3 * ((-mx * 0.6 + my * 0.8) / d) * min(1, d * 8)
    end
    TRIS[#TRIS + 1] = { a, b, c, part, atan2(my, mx), shade }
end

-- An oval cut into facets: a centre, an inner ring and an outer ring.
local function Gem(part, cx, cy, rx, ry, n)
    local c = V(cx, cy)
    local outer, inner = {}, {}
    for k = 0, n - 1 do
        local t = k * 2 * PI / n + PI / 2
        outer[k] = V(cx + rx * cos(t), cy + ry * sin(t))
        local u = t + PI / n
        inner[k] = V(cx + rx * 0.55 * cos(u), cy + ry * 0.55 * sin(u))
    end
    for k = 0, n - 1 do
        local k1 = (k + 1) % n
        Tri(c, inner[k], inner[k1], part, cx, cy)
        Tri(outer[k], outer[k1], inner[k], part, cx, cy)
        Tri(outer[k1], inner[k], inner[k1], part, cx, cy)
    end
end

Gem(1, 0, -0.34, 0.25, 0.31, 8)   -- abdomen
Gem(2, 0, 0.08, 0.15, 0.17, 5)    -- cephalothorax
do                                -- jaws: a small diamond in front
    local a, b, c, d = V(0, 0.37), V(-0.08, 0.27), V(0.08, 0.27), V(0, 0.21)
    Tri(a, b, c, 3, 0, 0.28)
    Tri(b, c, d, 3, 0, 0.28)
end

-- Legs on the right side (the left mirrors them): where each leaves the body
-- and where its foot rests. Long, as the picture asked for.
local HIPS = { { 0.09, 0.18 }, { 0.12, 0.11 }, { 0.12, 0.04 }, { 0.09, -0.03 } }
local FEET = { { 0.62, 0.98 }, { 0.90, 0.36 }, { 0.90, -0.30 }, { 0.66, -0.92 } }
local THICKNESS = { 0.045, 0.036, 0.024 }   -- thigh, shin, foot

-- Colours, one set picked at random each time a spider appears: the colours
-- run round the body (and keep turning while it runs, so it shimmers); the
-- legs go from the first leg colour at the hip to the last at the foot.
local PALETTES = {
    { name = "rainbow",
      body = { { 0.92, 0.10, 0.35 }, { 1, 0.45, 0.10 }, { 1, 0.85, 0.15 }, { 0.35, 0.80, 0.25 }, { 0.10, 0.65, 0.65 }, { 0.45, 0.20, 0.75 } },
      legs = { { 0.85, 0.10, 0.40 }, { 0.10, 0.60, 0.60 }, { 0.75, 0.90, 0.20 } } },
    { name = "fire",
      body = { { 0.60, 0.05, 0.10 }, { 0.92, 0.15, 0.10 }, { 1, 0.45, 0.05 }, { 1, 0.75, 0.10 }, { 1, 0.95, 0.40 } },
      legs = { { 0.70, 0.05, 0.10 }, { 1, 0.50, 0.05 }, { 1, 0.90, 0.30 } } },
    { name = "ocean",
      body = { { 0.05, 0.15, 0.50 }, { 0.10, 0.40, 0.85 }, { 0.10, 0.70, 0.80 }, { 0.30, 0.90, 0.70 }, { 0.60, 0.95, 1 } },
      legs = { { 0.10, 0.20, 0.60 }, { 0.10, 0.70, 0.80 }, { 0.60, 1, 0.80 } } },
    { name = "violet",
      body = { { 0.30, 0.05, 0.50 }, { 0.55, 0.15, 0.80 }, { 0.85, 0.20, 0.75 }, { 1, 0.45, 0.70 }, { 1, 0.75, 0.90 } },
      legs = { { 0.40, 0.10, 0.60 }, { 0.90, 0.30, 0.70 }, { 1, 0.80, 0.95 } } },
    { name = "toxic",
      body = { { 0.10, 0.35, 0.10 }, { 0.20, 0.60, 0.15 }, { 0.50, 0.85, 0.15 }, { 0.85, 1, 0.20 }, { 1, 0.90, 0.10 } },
      legs = { { 0.15, 0.45, 0.10 }, { 0.60, 0.90, 0.15 }, { 1, 1, 0.40 } } },
    { name = "candy",
      body = { { 1, 0.40, 0.70 }, { 0.70, 0.35, 1 }, { 0.30, 0.80, 1 }, { 1, 0.90, 0.30 }, { 1, 0.55, 0.40 } },
      legs = { { 0.90, 0.30, 0.70 }, { 0.30, 0.80, 1 }, { 1, 0.95, 0.40 } } },
    { name = "pumpkin",
      body = { { 0.95, 0.40, 0.05 }, { 1, 0.60, 0.10 }, { 0.20, 0.10, 0.05 }, { 0.55, 0.20, 0.70 }, { 1, 0.75, 0.20 } },
      legs = { { 0.15, 0.08, 0.04 }, { 0.95, 0.50, 0.08 }, { 0.55, 0.20, 0.70 } } },
    { name = "neon",
      body = { { 1, 0.10, 0.60 }, { 0.10, 1, 0.90 }, { 0.70, 1, 0.10 }, { 1, 0.90, 0.10 }, { 0.60, 0.20, 1 } },
      legs = { { 1, 0.10, 0.60 }, { 0.10, 1, 0.90 }, { 0.70, 1, 0.10 } } },
    { name = "galaxy",
      body = { { 0.08, 0.03, 0.20 }, { 0.25, 0.05, 0.45 }, { 0.10, 0.15, 0.50 }, { 0.60, 0.30, 0.90 }, { 0.95, 0.90, 1 }, { 0.15, 0.05, 0.35 } },
      legs = { { 0.15, 0.05, 0.35 }, { 0.45, 0.25, 0.85 }, { 0.90, 0.85, 1 } } },
    { name = "gold",
      body = { { 0.55, 0.35, 0.05 }, { 0.85, 0.65, 0.15 }, { 1, 0.85, 0.35 }, { 1, 0.97, 0.70 }, { 0.70, 0.50, 0.10 } },
      legs = { { 0.10, 0.07, 0.03 }, { 0.85, 0.65, 0.15 }, { 1, 0.90, 0.50 } } },
    { name = "ice",
      body = { { 0.75, 0.90, 1 }, { 0.40, 0.70, 1 }, { 0.92, 1, 1 }, { 0.20, 0.50, 0.90 }, { 0.60, 0.85, 0.95 } },
      legs = { { 0.30, 0.55, 0.90 }, { 0.60, 0.85, 1 }, { 0.95, 1, 1 } } },
    { name = "lava",
      body = { { 0.15, 0.03, 0.02 }, { 0.45, 0.06, 0.02 }, { 1, 0.30, 0.02 }, { 1, 0.65, 0.05 }, { 0.25, 0.04, 0.02 } },
      legs = { { 0.12, 0.03, 0.02 }, { 0.90, 0.25, 0.02 }, { 1, 0.75, 0.10 } } },
    { name = "halloween",
      body = { { 1, 0.50, 0.05 }, { 0.50, 0.10, 0.70 }, { 0.40, 0.90, 0.10 }, { 0.10, 0.05, 0.10 } },
      legs = { { 0.10, 0.05, 0.10 }, { 1, 0.50, 0.05 }, { 0.40, 0.90, 0.10 } } },
    { name = "zebra",
      body = { { 0.06, 0.06, 0.06 }, { 1, 1, 1 }, { 0.06, 0.06, 0.06 }, { 1, 1, 1 } },
      legs = { { 0.06, 0.06, 0.06 }, { 1, 1, 1 }, { 0.06, 0.06, 0.06 } } },
    { name = "pastel",
      body = { { 1, 0.75, 0.85 }, { 0.75, 0.85, 1 }, { 0.80, 1, 0.85 }, { 1, 0.95, 0.75 }, { 0.90, 0.80, 1 } },
      legs = { { 0.90, 0.70, 0.90 }, { 0.70, 0.85, 1 }, { 1, 1, 0.80 } } },
}

-- ── Building a spider ───────────────────────────────────────────────────────

local function NewLine(frame, thickness, S)
    local line = frame:CreateLine(nil, "ARTWORK", nil, -2)
    line:SetColorTexture(1, 1, 1, 1)
    line:SetThickness(math.max(1, thickness * S))
    return line
end

local function NewFacet(frame)
    local tex = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    tex:SetColorTexture(1, 1, 1, 1)
    tex:SetSize(1, 1)
    tex:SetPoint("CENTER", frame, "CENTER", 0, 0)
    return tex
end

local function NewDisc(frame, w, h, sub)
    local tex = frame:CreateTexture(nil, "ARTWORK", nil, sub)
    tex:SetTexture(DOT)
    tex:SetSize(w, h)
    return tex
end

local function NewBody(frame, S)
    local b = { frame = frame, S = S, facets = {}, legs = {}, wx = {}, wy = {} }

    -- No shadow or halo under it: the only soft-looking disc the game has
    -- is hard-edged at this size and showed as a flat coloured oval.

    -- Ask the client once, on a texture made for the question and kept hidden.
    local probe = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    probe:Hide()
    if probe.SetVertexOffset and pcall(probe.SetVertexOffset, probe, 1, 0, 0) then
        for i = 1, #TRIS do
            b.facets[i] = NewFacet(frame)
        end
    else
        b.discs = {
            { tex = NewDisc(frame, 0.5 * S, 0.62 * S, 1), ly = -0.34, part = 1 },
            { tex = NewDisc(frame, 0.3 * S, 0.34 * S, 2), ly = 0.08, part = 2 },
        }
    end

    if frame.CreateLine then
        for i = 1, 4 do
            for side = -1, 1, 2 do
                local ok, l1 = pcall(NewLine, frame, THICKNESS[1], S)
                local ok2, l2 = pcall(NewLine, frame, THICKNESS[2], S)
                local ok3, l3 = pcall(NewLine, frame, THICKNESS[3], S)
                if ok and ok2 and ok3 then
                    b.legs[#b.legs + 1] = { i = i, side = side, l1 = l1, l2 = l2, l3 = l3 }
                end
            end
        end
        for side = -1, 1, 2 do   -- the two short feelers by the jaws
            local ok, palp = pcall(NewLine, frame, THICKNESS[2], S * 0.8)
            if ok then b.legs[#b.legs + 1] = { palp = true, side = side, l1 = palp } end
        end
    end
    return b
end

-- The body's colours at the spider's current turn.
local function PaintBody(b)
    local list = b.pal.body
    local n = #list
    local turn = b.turn
    for i, tex in ipairs(b.facets) do
        local t = TRIS[i]
        local pos = (t[5] + PI) / (2 * PI) * n + turn + (t[4] - 1) * (n / 2)
        local c = list[floor(pos) % n + 1]
        local shade = t[6]
        tex:SetColorTexture(min(1, c[1] * shade), min(1, c[2] * shade), min(1, c[3] * shade), 1)
    end
    if b.discs then
        for _, d in ipairs(b.discs) do
            local c = list[floor(d.part * 2 + turn) % n + 1]
            d.tex:SetVertexColor(c[1], c[2], c[3], 1)
        end
    end
end

-- Paints a spider in one of the PALETTES, picked at random, the colours
-- turned round the body by a random amount so no two look alike, and sets
-- how fast (and which way) they keep turning while it runs.
local function Recolor(b)
    local pal = PALETTES[random(#PALETTES)]
    b.pal = pal
    b.turn = random() * #pal.body
    b.spin = (random() < 0.5 and -1 or 1) * (1 + random() * 2.5)   -- colours per second
    PaintBody(b)

    local l = pal.legs
    for _, leg in ipairs(b.legs) do
        if leg.palp then
            leg.l1:SetColorTexture(l[1][1], l[1][2], l[1][3], 1)
        else
            leg.l1:SetColorTexture(l[1][1], l[1][2], l[1][3], 1)
            leg.l2:SetColorTexture(l[2][1], l[2][2], l[2][3], 1)
            leg.l3:SetColorTexture(l[3][1], l[3][2], l[3][3], 1)
        end
    end

end

-- ── Drawing it ──────────────────────────────────────────────────────────────

-- The body, turned to face (fx, fy).
local function PoseBody(b, fx, fy, heading)
    local S, frame = b.S, b.frame

    if b.discs then
        for _, d in ipairs(b.discs) do
            d.tex:SetPoint("CENTER", frame, "CENTER", d.ly * fx * S, d.ly * fy * S)
            d.tex:SetRotation(heading - PI / 2)
        end
        return
    end

    local wx, wy = b.wx, b.wy
    for i, v in ipairs(VERTS) do
        local lx, ly = v[1], v[2]
        wx[i] = (lx * fy + ly * fx) * S
        wy[i] = (-lx * fx + ly * fy) * S
    end
    -- A 1x1 texture at the centre; each corner is moved from where it would
    -- be (half a pixel out) to its vertex. The fourth corner joins the third.
    for i, tex in ipairs(b.facets) do
        local t = TRIS[i]
        local a, bb, c = t[1], t[2], t[3]
        tex:SetVertexOffset(1, wx[a] + 0.5, wy[a] - 0.5)
        tex:SetVertexOffset(2, wx[bb] + 0.5, wy[bb] + 0.5)
        tex:SetVertexOffset(3, wx[c] - 0.5, wy[c] - 0.5)
        tex:SetVertexOffset(4, wx[c] - 0.5, wy[c] + 0.5)
    end
end

-- The legs at `phase` of their step cycle.
local function PoseLegs(b, fx, fy, phase)
    local frame, S = b.frame, b.S
    for _, leg in ipairs(b.legs) do
        local s = leg.side
        if leg.palp then
            local wig = 0.02 * sin(phase * 2)
            local hx, hy, tx, ty = s * 0.05, 0.29, s * (0.10 + wig), 0.44
            leg.l1:SetStartPoint("CENTER", frame, (hx * fy + hy * fx) * S, (-hx * fx + hy * fy) * S)
            leg.l1:SetEndPoint("CENTER", frame, (tx * fy + ty * fx) * S, (-tx * fx + ty * fy) * S)
        else
            local hip, foot = HIPS[leg.i], FEET[leg.i]
            local hx, hy = s * hip[1], hip[2]
            local tx, ty = s * foot[1], foot[2]

            -- Alternating tetrapod gait: left 1 and 3 with right 2 and 4, then
            -- the other four. A foot moving forward is lifted, so it comes in a
            -- little towards the body.
            local p = phase + ((leg.i + (s > 0 and 1 or 0)) % 2) * PI
            ty = ty + STRIDE * sin(p)
            local lift = cos(p)
            if lift > 0 then tx = tx * (1 - 0.12 * lift) end

            -- The knee bows outwards, away from the body.
            local vx, vy = tx - hx, ty - hy
            local len = sqrt(vx * vx + vy * vy)
            if len < 0.001 then len = 0.001 end
            local px, py = -vy / len, vx / len
            if px * s < 0 then px, py = -px, -py end
            local kx, ky = hx + vx * 0.4 + px * len * 0.22, hy + vy * 0.4 + py * len * 0.22
            local ax, ay = kx + (tx - kx) * 0.6 + px * len * 0.04, ky + (ty - ky) * 0.6 + py * len * 0.04

            local x1, y1 = (hx * fy + hy * fx) * S, (-hx * fx + hy * fy) * S
            local x2, y2 = (kx * fy + ky * fx) * S, (-kx * fx + ky * fy) * S
            local x3, y3 = (ax * fy + ay * fx) * S, (-ax * fx + ay * fy) * S
            local x4, y4 = (tx * fy + ty * fx) * S, (-tx * fx + ty * fy) * S
            leg.l1:SetStartPoint("CENTER", frame, x1, y1)
            leg.l1:SetEndPoint("CENTER", frame, x2, y2)
            leg.l2:SetStartPoint("CENTER", frame, x2, y2)
            leg.l2:SetEndPoint("CENTER", frame, x3, y3)
            leg.l3:SetStartPoint("CENTER", frame, x3, y3)
            leg.l3:SetEndPoint("CENTER", frame, x4, y4)
        end
    end
end

-- ── Running ─────────────────────────────────────────────────────────────────

local StartRun   -- defined below; a run that ends calls it again later

-- A point inside the screen, away from the very edges.
local function InsidePoint(w, ht)
    return w * (0.12 + random() * 0.76), ht * (0.15 + random() * 0.7)
end

-- A point past a random edge, where the runner leaves.
local function OutsidePoint(w, ht, margin)
    local edge = random(4)
    if edge == 1 then return -margin, random() * ht end
    if edge == 2 then return w + margin, random() * ht end
    if edge == 3 then return random() * w, -margin end
    return random() * w, ht + margin
end

local function FinishRun(r)
    r.active = false
    r.frame:Hide()
    -- A long rest between visits; hardly any during a swarm.
    C_Timer.After(Spiders.swarming and (0.3 + random() * 1.2) or (5 + random() * 15), function()
        if r.on then StartRun(r) end
    end)
end

local function Draw(r, elapsed, force)
    local b = r.body
    local fx, fy = cos(r.heading), sin(r.heading)
    r.sinceBody = r.sinceBody + elapsed
    if force or (r.sinceBody >= 1 / 30 and abs(r.heading - r.bodyHeading) > 0.02) then
        r.sinceBody = 0
        r.bodyHeading = r.heading
        PoseBody(b, fx, fy, r.heading)
    end
    PoseLegs(b, fx, fy, r.phase)

    -- The shimmer: the colours step round the body ten times a second.
    r.sinceColor = r.sinceColor + elapsed
    if r.sinceColor >= 0.1 then
        b.turn = b.turn + b.spin * r.sinceColor
        r.sinceColor = 0
        PaintBody(b)
    end
end

local function RunnerUpdate(frame, elapsed)
    local r = frame.runner
    if not r or not r.active then return end
    if elapsed > 0.05 then elapsed = 0.05 end   -- after a hitch or Alt+Z
    local w, ht = layer:GetWidth(), layer:GetHeight()
    local S = r.body.S

    if r.paused then
        r.pauseLeft = r.pauseLeft - elapsed
        if r.pauseLeft > 0 then return end
        r.paused = false
        r.runLeft = 0.35 + random() * 1.1
        r.runT = 0
    end
    r.runT = r.runT + elapsed
    r.runLeft = r.runLeft - elapsed

    -- Steer towards the target, quick but not instant, with a little wander.
    local dx, dy = r.tx - r.x, r.ty - r.y
    local diff = (atan2(dy, dx) - r.heading + PI) % (2 * PI) - PI
    local maxTurn = 6 * elapsed
    if diff > maxTurn then diff = maxTurn elseif diff < -maxTurn then diff = -maxTurn end
    r.heading = r.heading + diff + (random() - 0.5) * 2 * elapsed

    -- Full speed within a fraction of a second of starting off.
    local step = r.speed * min(1, r.runT / 0.12) * elapsed
    r.x = r.x + cos(r.heading) * step
    r.y = r.y + sin(r.heading) * step
    r.phase = r.phase + step / (2 * STRIDE * S) * PI
    frame:SetPoint("CENTER", layer, "BOTTOMLEFT", r.x, r.y)

    r.sinceDraw = r.sinceDraw + elapsed
    if r.sinceDraw >= 1 / 60 then
        Draw(r, r.sinceDraw, false)
        r.sinceDraw = 0
    end

    local margin = S * 1.4
    if r.exiting and (r.x < -margin or r.x > w + margin or r.y < -margin or r.y > ht + margin) then
        FinishRun(r)
        return
    end

    if dx * dx + dy * dy < S * S then
        if r.waypoints > 0 then
            r.waypoints = r.waypoints - 1
            r.tx, r.ty = InsidePoint(w, ht)
        else
            r.exiting = true
            r.tx, r.ty = OutsidePoint(w, ht, S * 3)
        end
    end

    -- Stop dead for a moment now and then, the way spiders do.
    if r.runLeft <= 0 then
        r.paused = true
        r.pauseLeft = 0.15 + random() * 0.7
    end
end

local function BuildRunner(index)
    local S = SIZES[index]
    local frame = CreateFrame("Frame", nil, layer)
    frame:SetSize(S, S)
    frame:SetFrameLevel(2 + index * 2)
    frame:Hide()
    local r = { frame = frame, index = index }
    r.body = NewBody(frame, S)
    frame.runner = r
    frame:SetScript("OnUpdate", RunnerUpdate)
    return r
end

StartRun = function(r)
    if not r.on or r.active then return end
    local w, ht = layer:GetWidth(), layer:GetHeight()
    if not (w and ht) or w < 100 or ht < 100 or (InCombatLockdown() and not Spiders.swarming) then
        C_Timer.After(5, function() if r.on then StartRun(r) end end)
        return
    end
    local S = r.body.S
    r.x, r.y = OutsidePoint(w, ht, S * 1.3)
    r.tx, r.ty = InsidePoint(w, ht)
    r.heading = atan2(r.ty - r.y, r.tx - r.x)
    r.bodyHeading = r.heading
    r.speed = ht * (0.55 + random() * 0.5)   -- across the screen in about a second
    r.waypoints = random(0, 2)
    r.exiting = false
    r.paused = false
    r.runLeft = 0.5 + random() * 1.2
    r.runT = 0
    r.phase = random() * 2 * PI
    r.sinceDraw = 0
    r.sinceBody = 0
    r.sinceColor = 0
    r.active = true
    r.frame:ClearAllPoints()
    r.frame:SetPoint("CENTER", layer, "BOTTOMLEFT", r.x, r.y)
    Recolor(r.body)
    Draw(r, 0, true)
    r.frame:Show()
end

-- ── On or off ───────────────────────────────────────────────────────────────

local function BuildLayer()
    if layer then return end
    layer = CreateFrame("Frame", "OxedHubSpiders", UIParent)
    layer:SetAllPoints(UIParent)
    layer:SetFrameStrata("BACKGROUND")
    layer:SetFrameLevel(0)
    layer:EnableMouse(false)
    layer:Hide()
end

-- An event that wants spiders is running today (or is being previewed with
-- /oxdecor halloween).
function Spiders:IsSeason()
    local Events = OxedHub.CalendarEvents
    local event = Events and Events.GetRunning and Events:GetRunning()
    return event and event.spiders and true or false
end

-- /oxspiders: spiders now, whatever the date and the switch say, for this
-- session only. A second /oxspiders sends them away again.
Spiders.forced = false

-- `gentle`: spiders already running finish their run and leave by an edge
-- instead of vanishing (the end of a swarm).
local function Apply(gentle)
    if Spiders:IsBlocked() then
        Spiders.forced, Spiders.swarming = false, false
        gentle = false
    end
    local wanted = Spiders.forced or Spiders.swarming or Spiders:IsEnabled()
    local count = Spiders.swarming and #SIZES or (wanted and USUAL or 0)

    if count > 0 then
        BuildLayer()
        layer:Show()
    end
    for i = 1, #SIZES do
        local r = runners[i]
        if i <= count then
            if not r then
                r = BuildRunner(i)
                runners[i] = r
            end
            if r.on and Spiders.swarming and not r.active then
                StartRun(r)
            elseif not r.on then
                r.on = true
                -- The first one comes almost at once, the others a little later.
                local wait = Spiders.swarming and (i - 1) * 0.3 or (i - 1) * 2.5 + random() * 1.5
                C_Timer.After(wait, function() StartRun(r) end)
            end
        elseif r and r.on then
            r.on = false            -- no new run after this one
            if not gentle then
                r.active = false
                r.frame:Hide()
            end
        end
    end
    if count == 0 and layer and not gentle then layer:Hide() end
end

-- When you die (Oxed Screen VFX's "A swarm of spiders when you die"): every
-- spider at once, coming back again and again, for a while, whatever the
-- switch says.
local SWARM_TIME = 15

function Spiders:Swarm()
    if self:IsBlocked() then return end
    self.swarmUntil = GetTime() + SWARM_TIME
    self.swarming = true
    self:Refresh()
    C_Timer.After(SWARM_TIME, function()
        if Spiders.swarming and GetTime() >= (Spiders.swarmUntil or 0) - 0.05 then
            Spiders.swarming = false
            Apply(true)
        end
    end)
end

function Spiders:Refresh()
    Apply()
end

SLASH_OXEDHUBSPIDERS1 = "/oxspiders"
SlashCmdList["OXEDHUBSPIDERS"] = function()
    local L = OxedHub.L or {}
    if Spiders:IsBlocked() then
        print(L["|cff00ff00OxedHub:|r all spiders are turned off. Untick Turn all spiders off first."]
            or "|cff00ff00OxedHub:|r all spiders are turned off. Untick Turn all spiders off first.")
        return
    end
    Spiders.forced = not Spiders.forced
    Spiders:Refresh()
    if Spiders.forced then
        print(L["|cff00ff00OxedHub:|r spiders released. Type /oxspiders again to send them away."]
            or "|cff00ff00OxedHub:|r spiders released. Type /oxspiders again to send them away.")
    else
        print(L["|cff00ff00OxedHub:|r spiders sent away."] or "|cff00ff00OxedHub:|r spiders sent away.")
    end
end

-- ── When to look ────────────────────────────────────────────────────────────
-- The same moments Snowfall looks: every loading screen, when the game's
-- calendar arrives, and whenever the decoration is applied again.

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        pcall(self.RegisterEvent, self, "CALENDAR_UPDATE_EVENT_LIST")
        local Events = OxedHub.CalendarEvents
        if Events and Events.Apply then
            hooksecurefunc(Events, "Apply", function() Spiders:Refresh() end)
        end
        return
    end
    C_Timer.After(1, function() Spiders:Refresh() end)
end)
