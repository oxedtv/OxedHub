-- ============================================================================
-- Oxed Screen VFX: winter (part of the module in ScreenVFX.lua; loads after it)
--
-- A snowman, built before your eyes: three balls of snow drop into place, then
-- come the arms, the scarf and the hat. After that he stands still, and every
-- so often waves, tilts his head, lifts his hat or shakes off the snow. When
-- his time is over he melts. He is seen in three places:
--
--   * At the foot of the screen on a snowdrift, during the Feast of Winter
--     Veil or always.
--   * On a flight path: he is built piece by piece as you fly, is ready just
--     before you land (the time comes from FlightTimer.lua), and melts then.
--   * On the main window's winter page (SnowmanCard.lua), where the player
--     builds him. Its switches work with the module off as well (winterPage),
--     the way Let it snow! has a switch of its own.
--
-- He is dressed for the class being played (winterClass): its hat, its colour
-- on the scarf and its weapon in his hand. OUTFITS below; with the setting off,
-- a top hat and a red scarf.
--
-- His parts are pictures of one lit model (scripts\gen-winter-textures.js);
-- PARTS below says where each belongs, in the model's units, and must match
-- the table of the same name there, as OUTFITS must match winter-outfits.js.
--
-- Lua runs every frame only while he moves: a part arriving, a gesture of two
-- or three seconds, a fade. The driver frame is hidden in between.
--
-- The layer sits on the BACKGROUND strata, over the world and under every
-- other frame, and takes no mouse input. It is named OxedHub* so
-- Core\PetBattleHide.lua hides it in a pet battle; it is wider than any
-- window, so Core\Signature.lua leaves it alone. The snow falling over the
-- screen is Modules\Snowfall.lua, with a switch of its own.
-- ============================================================================

local addonName, OxedHub = ...
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
if not (VFX and VFX.GetSettings) then return end

local Winter = {}
VFX.Winter = Winter

local min, max, sin, cos, exp, random = math.min, math.max, math.sin, math.cos, math.exp, math.random

local ART   = "Interface\\AddOns\\OxedHub\\Media\\Textures\\VFX\\Winter\\"
local SMOKE = "Interface\\AddOns\\OxedHub\\Media\\Textures\\VFX\\smoke"
local TALL  = 3.07            -- his height, in the model's units
local NECK_X, NECK_Y = 0.01, 1.87
local TEST_TIME = 25          -- seconds he stays for /oxvfx snowman
local SETTLE = 1.3            -- seconds after which a part that came lies still

-- From the back to the front. x, y, half: the middle of the picture over the
-- ground, and half its side. `at`: when it comes while he is being built;
-- `cover`: until that part has come it wears a picture (its name with a 0)
-- without the shadows of what is to come. `dress`: worn only with a class's
-- outfit; `plain`: only without one.
local PARTS = {
    { art = "tool",  x = -1.05, y = 1.5, half = 0.75, tall = 2, at = 4.3, how = "drop", from = 1.3, fall = 0.42, puff = 0.25, foot = 0.08, dress = true },
    { art = "armr",  x = -0.40, y = 1.59, half = 0.92, at = 2.3, how = "poke", side = -1 },
    { art = "arml",  x = 0.42,  y = 1.60, half = 0.92, at = 2.5, how = "poke", side = 1 },
    { art = "low",   x = 0,     y = 0.60, half = 0.86, at = 0.4, how = "drop", from = 1.6, fall = 0.42, puff = 1.0, foot = 0.1,  cover = "mid",  snow = true },
    { art = "mid",   x = 0.03,  y = 1.49, half = 0.64, at = 1.0, how = "drop", from = 1.5, fall = 0.40, puff = 0.7, foot = 1.05, cover = "scarf", snow = true },
    { art = "head",  x = 0.02,  y = 2.18, half = 0.48, at = 1.6, how = "drop", from = 1.4, fall = 0.38, puff = 0.5, foot = 1.86, cover = "hat", snow = true },
    { art = "scarf", x = -0.05, y = 1.60, half = 0.62, at = 3.0, how = "wrap", plain = true },
    { art = "dye",   x = -0.05, y = 1.60, half = 0.62, at = 3.0, how = "wrap", dress = true },   -- the scarf in the class's colour,
    { art = "trim",  x = -0.05, y = 1.60, half = 0.62, at = 3.0, how = "wrap", dress = true },   -- and its light stripes over it
    { art = "hat",   x = 0.015, y = 2.645, half = 0.50, at = 3.4, how = "drop", from = 2.0, fall = 0.60, puff = 0.35, foot = 2.45, turn = 0.5 },
    { art = "mound", x = 0,     y = 0.10, half = 1.70, tall = 0.25, at = 0, how = "grow", snow = true },
}
local INDEX = {}
for i, p in ipairs(PARTS) do INDEX[p.art] = i end

-- What each class puts on him. hat: the height of its picture's middle and half
-- its side; tool: x, height and half the width of a picture twice as tall.
-- `fixed`: a hood or a blindfold, not to be lifted in greeting; `stands`: the
-- totem beside him, not in his hand.
local OUTFITS = {
    WARRIOR     = { hat = { 2.62, 0.70 }, tool = { -1.05, 1.50, 0.75 } },
    PALADIN     = { hat = { 2.62, 0.70 }, tool = { -1.05, 1.50, 0.75 } },
    HUNTER      = { hat = { 2.62, 0.62 }, tool = { -1.05, 1.93, 0.52 } },
    ROGUE       = { hat = { 2.36, 0.60 }, tool = { -1.05, 2.20, 0.42 }, fixed = true },
    PRIEST      = { hat = { 2.72, 0.56 }, tool = { -1.05, 1.50, 0.75 } },
    DEATHKNIGHT = { hat = { 2.62, 0.62 }, tool = { -1.05, 2.20, 0.46 } },
    SHAMAN      = { hat = { 2.55, 0.60 }, tool = { -1.13, 0.90, 0.50 }, fixed = true, stands = true },
    MAGE        = { hat = { 2.78, 0.62 }, tool = { -1.05, 1.50, 0.75 } },
    WARLOCK     = { hat = { 2.46, 0.68 }, tool = { -1.05, 1.50, 0.75 }, fixed = true },
    MONK        = { hat = { 2.60, 0.62 }, tool = { -1.05, 1.50, 0.75 } },
    DRUID       = { hat = { 2.72, 0.66 }, tool = { -1.05, 1.50, 0.75 } },
    DEMONHUNTER = { hat = { 2.58, 0.66 }, tool = { -1.05, 1.95, 0.50 }, fixed = true },
    EVOKER      = { hat = { 2.70, 0.62 }, tool = { -1.05, 1.50, 0.75 } },
}
local GOLD_TRIM = { PRIEST = true }   -- a white scarf wants stripes that show

-- The steps of building him by hand or in flight; the last only when dressed.
local STAGES = { { "low" }, { "mid" }, { "head" }, { "armr", "arml" }, { "scarf", "dye", "trim" }, { "hat" }, { "tool" } }

local function Settings() return VFX.GetSettings() end

local function Smooth(v)
    v = max(0, min(1, v))
    return v * v * (3 - 2 * v)
end

-- How far into and out of a gesture: up over `rise` seconds, held, down again.
local function Envelope(time, length, rise)
    return Smooth(time / rise) * Smooth((length - time) / rise)
end

-- The gestures. Each gives the turn of the head (radians), of the waving arm,
-- how far the hat is lifted, a shake of the whole of him, and how far he
-- raises what he holds.
local ACTS = {
    wave = { 2.8, function(t, actSide)
        local e = Envelope(t, 2.8, 0.45)
        return -0.07 * e * actSide, e * (0.22 + 0.24 * sin(t * 9)), 0, 0
    end },
    tilt = { 3.4, function(t, actSide) return 0.11 * Envelope(t, 3.4, 0.7) * actSide, 0, 0, 0 end },
    tip  = { 2.6, function(t, actSide)
        local e = Envelope(t, 2.6, 0.5)
        return 0.05 * e, 0, e, 0
    end },
    shake = { 1.3, function(t, actSide)
        local e = Envelope(t, 1.3, 0.25)
        return 0.045 * e * sin(t * 34), 0.05 * e * sin(t * 30), 0.02 * e * math.abs(sin(t * 17)), 0.012 * e * sin(t * 34)
    end },
    -- Twice up, for his class.
    raise = { 2.0, function(t)
        local up = math.abs(sin(t * math.pi / 1.0)) ^ 0.7
        return -0.04 * up, 0.12 * up, 0, 0, up
    end },
}

local ORDER = { "wave", "tilt", "tip", "tilt", "shake", "raise" }

-- ── A snowman ───────────────────────────────────────────────────────────────
-- Man.mode: "build", "still", "act", "melt", or nil: not there. Man.at holds
-- when (on Man.clock) each part comes; none yet for a part still to be added.

local Man = {}
Man.__index = Man

-- One who lives on `parent`, his foot put down by Man:Place.
function Winter:NewMan(parent)
    local man = setmetatable({ parts = {}, at = {}, landed = {}, isBare = {}, tex = {}, puffs = {}, nextPuff = 1,
        clock = 0, serial = 0, thud = 0, thudAt = 0, x = 0, ground = 0, unit = 100, light = { 1, 1, 1 } }, Man)
    man.frame = parent
    for i, p in ipairs(PARTS) do
        local tex = parent:CreateTexture(nil, "ARTWORK", nil, i - 7)
        tex:Hide()
        man.tex[i] = tex
    end
    man:Dress(nil)
    man.driver = CreateFrame("Frame", nil, parent)
    man.driver:Hide()
    man.driver:SetScript("OnUpdate", function(_, elapsed) man:Update(elapsed) end)
    return man
end

function Man:Tint(r, g, b)
    self.light = { r, g, b }
    for i, tex in ipairs(self.tex) do
        local c = PARTS[i].art == "dye" and self.dye or PARTS[i].art == "trim" and self.trim
        if c then tex:SetVertexColor(r * c[1], g * c[2], b * c[3]) else tex:SetVertexColor(r, g, b) end
    end
end

-- What he wears: a class ("MAGE"), or nil for the top hat and the red scarf.
-- self.parts is PARTS as it is for him; false where he has no such part.
function Man:Dress(class)
    local fit = class and OUTFITS[class] or nil
    self.class, self.fit = fit and class or nil, fit
    local colour = fit and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    self.dye = colour and { colour.r, colour.g, colour.b } or { 1, 1, 1 }
    self.trim = GOLD_TRIM[class or ""] and { 1, 0.78, 0.36 } or { 1, 1, 1 }

    for i, p in ipairs(PARTS) do
        local own = p
        if (p.dress and not fit) or (p.plain and fit) then
            own = false
        elseif fit and (p.art == "tool" or p.art == "hat" or p.art == "head" or p.art == "mid") then
            own = {}
            for k, v in pairs(p) do own[k] = v end
            if p.art == "hat" then
                own.file, own.y, own.half = class:lower() .. "_hat", fit.hat[1], fit.hat[2]
            elseif p.art == "tool" then
                own.file, own.x, own.y, own.half = class:lower() .. "_tool", fit.tool[1], fit.tool[2], fit.tool[3]
                -- What he holds up goes into his hand, not into the snow.
                if own.y - own.half * 2 > 0.3 then own.foot, own.puff, own.from = 1.95, 0.12, 0.8 end
            elseif p.art == "head" then
                own.file, own.cover = "head0", nil   -- the hat brings its own shadow
            else
                own.cover = "dye"
            end
        end
        self.parts[i] = own
        self.isBare[i] = false
        if own then self.tex[i]:SetTexture(ART .. (own.file or own.art)) else self.tex[i]:Hide() end
    end
    self:Tint(self.light[1], self.light[2], self.light[3])
end

-- The class he should be dressed for now.
local playerClass
local function WantedClass()
    if Winter.tryClass then return Winter.tryClass end
    local s = Settings()
    if not (s and s.winterClass) then return nil end
    if not playerClass then
        local _, class = UnitClass("player")
        if issecretvalue and issecretvalue(class) then return nil end   -- asked again next time
        playerClass = class
    end
    return OUTFITS[playerClass] and playerClass or nil
end

-- Another outfit was chosen: changed at once if he stands complete.
function Man:Redress()
    if self.class == WantedClass() then return end
    if self.mode == "still" or self.mode == "act" then
        self.mode, self.act = "still", nil
        self:Dress(WantedClass())
        for i in ipairs(PARTS) do self.at[i] = self.parts[i] and 0 or nil end
        self:Pose()
        self:Rest()
    elseif not self.mode then
        self:Dress(WantedClass())
    end
end

-- How many steps there are to him as he is dressed.
function Man:Stages()
    return self.fit and #STAGES or #STAGES - 1
end

-- x, ground: his foot, from the parent's bottom left; unit: his size.
function Man:Place(x, ground, unit)
    self.x, self.ground, self.unit = x, ground, unit
    if self.mode then self:Pose() end
end

-- A cloud or a flake thrown from x, y by dx, dy as it fades.
function Man:Puff(art, x, y, size, dx, dy, time, strength)
    local f = self.puffs[self.nextPuff]
    if not f then
        f = self.frame:CreateTexture(nil, "OVERLAY")
        local g = f:CreateAnimationGroup()
        f.grow = g:CreateAnimation("Scale")
        if f.grow.SetScaleFrom then
            f.grow:SetScaleFrom(0.5, 0.5)
            f.grow:SetScaleTo(1.3, 1.3)
        else
            f.grow:SetScale(1.6, 1.6)
        end
        if f.grow.SetOrigin then f.grow:SetOrigin("CENTER", 0, 0) end
        f.move = g:CreateAnimation("Translation")
        f.move:SetSmoothing("OUT")
        f.fade = g:CreateAnimation("Alpha")
        if f.fade.SetFromAlpha then
            f.fade:SetFromAlpha(1)
            f.fade:SetToAlpha(0)
        else
            f.fade:SetChange(-1)
        end
        g:SetScript("OnFinished", function() f:Hide() end)
        f.group = g
        self.puffs[self.nextPuff] = f
    end
    self.nextPuff = self.nextPuff % 40 + 1
    f.group:Stop()
    f:SetTexture(art)
    f:SetSize(size, size)
    f:SetVertexColor(self.light[1], self.light[2], self.light[3], strength or 1)
    f:ClearAllPoints()
    f:SetPoint("CENTER", self.frame, "BOTTOMLEFT", x, y)
    f.move:SetOffset(dx, dy)
    f.grow:SetDuration(time)
    f.move:SetDuration(time)
    f.fade:SetDuration(time)
    f:Show()
    f.group:Play()
end

-- Powder thrown to both sides at height `y` (units), as wide as `size`.
function Man:Burst(y, size)
    local unit = self.unit
    local x, h = self.x, self.ground + y * unit
    for i = 1, 6 do
        local side = i % 2 == 0 and 1 or -1
        self:Puff(SMOKE, x + side * size * unit * (0.2 + random() * 0.4), h, size * unit * (0.5 + random() * 0.4),
            side * size * unit * (0.3 + random() * 0.6), size * unit * (0.05 + random() * 0.25), 0.7 + random() * 0.5, 0.5)
    end
    for i = 1, 8 do
        local side = i % 2 == 0 and 1 or -1
        self:Puff(ART .. (i % 3 == 0 and "flake2" or "flake1"), x + side * size * unit * 0.5, h, unit * (0.04 + random() * 0.06),
            side * size * unit * (0.3 + random() * 0.7), size * unit * (random() * 0.8 - 0.2), 0.5 + random() * 0.5, 0.95)
    end
end

function Man:Pose()
    local since = GetTime() - self.thudAt
    local jolt = self.thud * exp(-9 * since) * cos(24 * since)
    local mode, clock, unit = self.mode, self.clock, self.unit
    local head, arm, lift, sway, hoist = 0, 0, 0, 0, 0
    if mode == "act" and self.act then head, arm, lift, sway, hoist = self.act[2](self.actTime, self.actSide) end
    hoist = hoist or 0
    local headCos, headSin = cos(head), sin(head)
    local melt = mode == "melt" and 1 - Smooth(clock / 2.4) or 1

    for i, p in ipairs(self.parts) do if p then
        local x, y, sx, sy, turn, a = p.x + sway * p.y, p.y, 1, 1, 0, 1
        local tex, at = self.tex[i], self.at[i]
        local shown = at ~= nil

        local covered = not p.cover
        if p.cover then
            local over = INDEX[p.cover]
            local came = self.at[over]
            covered = came ~= nil and (mode ~= "build" or clock >= came + (PARTS[over].fall or 0.2))
        end
        if self.isBare[i] == covered then
            self.isBare[i] = not covered
            tex:SetTexture(ART .. (p.file or p.art) .. (covered and "" or "0"))
        end

        if shown and mode == "build" then
            local age = clock - at
            if age < 0 then
                shown = false
            elseif p.how == "grow" then
                local k = Smooth(age / 0.8)
                sx, sy, a = 0.5 + 0.5 * k, max(0.02, k), k * 2
                y = y - (1 - k) * 0.25
            elseif p.how == "poke" then
                local k = min(1, age / 0.45) - 1
                sx = max(0.05, 1 + 2.7 * k * k * k + 1.7 * k * k)   -- a little past its length, and back
                sy, a = sx, age / 0.15
            elseif p.how == "wrap" then
                local k = 1 - min(1, age / 0.55)
                sx, a = 1 + 0.35 * k * k, 1 - k
            elseif age < p.fall then
                local k = age / p.fall
                y = y + p.from * (1 - k * k)
                a = k * 3
                turn = (p.turn or 0) * (1 - k)
            else
                if not self.landed[i] then
                    self.landed[i] = true
                    self.thud, self.thudAt = p.snow and 0.05 or 0.02, GetTime()
                    self:Burst(p.foot, p.puff)
                end
                local after = age - p.fall
                local squash = (p.snow and 0.10 or 0.05) * exp(-8 * after) * cos(20 * after)
                sy, sx = 1 - squash, 1 + squash * 0.7
                y = y - squash * p.half * 0.8
            end
        elseif shown and mode == "melt" then
            if p.snow then
                y, sx, sy, a = y * melt, 1 + 0.3 * (1 - melt), max(0.02, melt), melt * 5
            elseif p.art == "tool" then
                -- Left standing in the snow.
                y = min(y, p.half * 1.8 + (y - p.half * 1.8) * melt)
                a = 1 - (clock - 2.7) / 0.9
            else
                -- What he wore is left lying, then fades.
                y = 0.15 + (y - 0.15) * melt
                turn = (p.side or 0.25) * -0.55 * (1 - melt)
                a = 1 - (clock - 2.7) / 0.9
                if p.how == "wrap" then sy = 0.45 + 0.55 * melt end
            end
        end

        if p.side == 1 then turn = turn + arm end
        if hoist > 0 then
            if p.side == -1 then turn = turn - 0.17 * hoist elseif p.art == "tool" then y = y + 0.11 * hoist end
        end
        if p.art == "head" or p.art == "hat" then
            local dx, dy = x - NECK_X, y - NECK_Y
            x, y = NECK_X + dx * headCos - dy * headSin, NECK_Y + dx * headSin + dy * headCos
            turn = turn + head
            if p.art == "hat" and lift > 0 then
                x, y, turn = x - 0.10 * lift, y + 0.24 * lift, turn + 0.28 * lift
            end
        end

        if shown then
            local side = p.half * 2 * unit
            tex:SetSize(max(1, side * sx), max(1, side * sy * (p.tall or 1)))
            tex:SetRotation(turn)
            tex:SetAlpha(max(0, min(1, a)))
            tex:ClearAllPoints()
            tex:SetPoint("CENTER", self.frame, "BOTTOMLEFT", self.x + x * unit, self.ground + (y - jolt * y * 0.4) * unit)
            tex:Show()
        else
            tex:Hide()
        end
    end end
end

-- ── What he does ────────────────────────────────────────────────────────────

function Man:Clear()
    self.mode, self.act = nil, nil
    self.serial = self.serial + 1
    for i, tex in ipairs(self.tex) do
        tex:Hide()
        self.at[i], self.landed[i] = nil, nil
    end
    self.driver:Hide()
end

-- An empty heap of snow, to be built on with Man:Add.
function Man:Begin()
    self:Clear()
    self:Dress(WantedClass())
    self.mode, self.clock, self.thud = "build", 0, 0
    self.at[INDEX.mound] = 0
    self.driver:Show()
end

-- The next step, 1 to Man:Stages().
function Man:Add(stage)
    if self.mode ~= "build" or not STAGES[stage] then return end
    for n, art in ipairs(STAGES[stage]) do
        local i = INDEX[art]
        if self.parts[i] then self.at[i] = self.clock + (self.parts[i].how == "poke" and (n - 1) * 0.15 or 0) end
    end
    self.driver:Show()
end

-- All of him, one part after another.
function Man:Build()
    self:Begin()
    for i, p in ipairs(self.parts) do self.at[i] = p and p.at or nil end
end

function Man:Melt()
    if not self.mode or self.mode == "melt" then return end
    self.mode, self.clock, self.act = "melt", 0, nil
    self.serial = self.serial + 1
    self.driver:Show()
end

-- A gesture, any if not named; only when he stands complete and still.
function Man:Act(name)
    if self.mode ~= "still" then return end
    name = ACTS[name] and name or ORDER[random(#ORDER)]
    if name == "tip" and self.fit and self.fit.fixed then name = "tilt" end
    if name == "raise" and (not self.fit or self.fit.stands) then name = "wave" end
    self.mode, self.act, self.actTime = "act", ACTS[name], 0
    self.actSide = random() < 0.5 and -1 or 1
    if name == "shake" then
        C_Timer.After(0.35, function() if self.mode == "act" then self:Burst(2.7, 0.35) end end)
    end
    self.driver:Show()
end

function Man:Rest()
    self.serial = self.serial + 1
    local mine = self.serial
    C_Timer.After(9 + random() * 15, function()
        if mine ~= self.serial or self.mode ~= "still" then return end
        if self.OnRest then self:OnRest() end
        if self.frame:IsVisible() then self:Act() else self:Rest() end
    end)
end

function Man:Update(elapsed)
    self.clock = self.clock + min(elapsed, 0.05)   -- after a hitch or Alt+Z
    if self.mode == "act" then
        self.actTime = self.actTime + min(elapsed, 0.05)
        if self.actTime >= self.act[1] then
            self.mode, self.act = "still", nil
            self:Redress()   -- chosen while he was being built
            self:Rest()
        end
    elseif self.mode == "melt" and self.clock >= 3.7 then
        self:Clear()
        if self.OnMelted then self:OnMelted() end
    end
    if not self.mode then return end
    self:Pose()

    if self.mode == "build" then
        local last, whole = 0, true
        for i = 1, #PARTS do
            if self.at[i] then last = max(last, self.at[i]) elseif self.parts[i] then whole = false end
        end
        if self.clock < last + SETTLE then return end
        if whole then
            self.mode = "still"
            self:Act(self.fit and "raise" or "wave")
        else
            self.driver:Hide()   -- until the next part
        end
    elseif self.mode == "still" then
        self.driver:Hide()
    end
end

-- ── Whether he is wanted on the screen ──────────────────────────────────────

local layer, fader, drift, man
local alpha, alphaTo = 0, 1
local leaving = false         -- he melts, then everything fades
local forced = false          -- /oxvfx snowman
local forcedSerial = 0
local flying = false          -- true, or "test"
local flightSerial = 0

function Winter:IsSeason()
    local Snow = OxedHub.Snowfall
    return Snow and Snow.IsSeason and Snow:IsSeason() or false
end

-- The module is on, or the main window's winter page switched something on by
-- itself. Never with the Modules section left out.
local function Allowed(s)
    if not s then return false end
    if OxedHub.Sections and not OxedHub.Sections:IsActive("Modules") then return false end
    return s.enabled or s.winterPage or false
end

function Winter:IsOn()
    local s = Settings()
    if not (s and s.enabled) then return false end
    return s.winter == "always" or (s.winter == "event" and self:IsSeason())
end

-- On the screen to stay, not for a flight or a try: he, and the drift.
local function Standing()
    local s = Settings()
    if not s then return false, false end
    local on = Winter:IsOn()
    local alone = Allowed(s) and s.winterAlone and Winter:IsSeason() or false
    return (on and s.winterMan) or alone, (on or alone) and s.winterDrift
end

-- Snowflakes in place of the plain crystals (asked by ScreenVFX.lua).
function Winter:Flakes()
    local s = Settings()
    return s and s.winterFlakes and self:IsOn() or false
end

-- ── The layer ───────────────────────────────────────────────────────────────

-- He stands in the world's light: the realm's own time of day tints him.
local function Daylight()
    local hour, minute = 12, 0
    if GetGameTime then
        local ok, h, m = pcall(GetGameTime)
        h, m = VFX.Plain(h), VFX.Plain(m)
        if ok and h then hour, minute = h, m or 0 end
    end
    local t = hour + minute / 60
    local day = Smooth((t - 5) / 3) * (1 - Smooth((t - 18) / 3))
    local dusk = max(0, 1 - math.abs(t - 6.5) / 1.5, 1 - math.abs(t - 19.2) / 1.5) * 0.5
    return 0.60 + 0.40 * day + 0.10 * dusk, 0.67 + 0.33 * day - 0.02 * dusk, 0.80 + 0.20 * day - 0.10 * dusk
end

local function Tint()
    local r, g, b = Daylight()
    drift:SetVertexColor(r, g, b)
    man:Tint(r, g, b)
end

local function Fade(_, elapsed)
    local step = min(elapsed, 0.05) * 1.6
    alpha = alpha < alphaTo and min(alphaTo, alpha + step) or max(alphaTo, alpha - step)
    layer:SetAlpha(alpha)
    if alpha ~= alphaTo then return end
    fader:Hide()
    if alpha == 0 then
        layer:Hide()
        if leaving then
            man:Clear()
            drift:Hide()
        end
    end
end

local function FadeTo(value)
    alphaTo = value
    if value == 1 then layer:Show() end
    layer:SetAlpha(alpha)
    fader:SetShown(alpha ~= alphaTo)
end

local function BuildLayer()
    if layer then return end
    layer = CreateFrame("Frame", "OxedHubWinter", UIParent)
    layer:SetAllPoints(UIParent)
    layer:SetFrameStrata("BACKGROUND")
    layer:SetFrameLevel(1)
    layer:EnableMouse(false)
    layer:Hide()

    drift = layer:CreateTexture(nil, "BACKGROUND")
    drift:SetTexture(ART .. "drift", "REPEAT", "CLAMP")
    drift:Hide()
    local g = drift:CreateAnimationGroup()
    local rise = g:CreateAnimation("Scale")
    if rise.SetScaleFrom then
        rise:SetScaleFrom(1, 0.1)
        rise:SetScaleTo(1, 1)
    else
        rise:SetScale(1, 1)
    end
    if rise.SetOrigin then rise:SetOrigin("BOTTOM", 0, 0) end
    rise:SetDuration(12)
    rise:SetSmoothing("OUT")
    drift.rise = g

    man = Winter:NewMan(layer)
    man.OnRest = Tint   -- the hour may have moved on
    man.OnMelted = function() if leaving then FadeTo(0) end end

    fader = CreateFrame("Frame", nil, layer)
    fader:Hide()
    fader:SetScript("OnUpdate", Fade)
    layer:SetScript("OnSizeChanged", function() Winter:Place() end)
end

function Winter:Place()
    if not layer then return end
    local s = Settings()
    local w, h = layer:GetWidth(), layer:GetHeight()
    if not (s and w and h) or w < 100 or h < 100 then return end
    local unit = h * 0.27 / TALL * (s.winterSize or 100) / 100

    local deep = h * 0.095
    drift:ClearAllPoints()
    drift:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", 0, -deep * 0.12)
    drift:SetSize(w, deep)
    drift:SetTexCoord(0, max(1, w / deep / 11.5), 0, 1)
    -- Without the drift his own heap of snow is all he has to stand on.
    man:Place(w * (s.winterX or 84) / 100, drift:IsShown() and deep * 0.38 or 0.2 * unit, unit)
end

-- ── On or off ───────────────────────────────────────────────────────────────

local function Fighting()
    local s = Settings()
    return s and s.winterFight and not forced and flying ~= "test" and InCombatLockdown() or false
end

local function FlightWanted()
    local s = Settings()
    return Allowed(s) and s.winterFlight or false
end

-- `gentle`: he melts instead of vanishing (his time is over, not his switch).
local function Apply(gentle)
    if not Settings() then return end
    if flying == true and not FlightWanted() then
        flying = false
        flightSerial = flightSerial + 1   -- no more parts of it
        if man then man:Clear() end
    end
    local wantMan, wantSnow = Standing()
    if forced then wantMan, wantSnow = true, Settings().winterDrift end
    if flying then wantMan = true end

    if not (wantMan or wantSnow) then
        if not layer then return end
        if not layer:IsShown() then
            man:Clear()
            drift:Hide()
        elseif gentle and man.mode then
            leaving = true
            man:Melt()
        elseif not (gentle and leaving) then
            man:Clear()
            drift:Hide()
            layer:Hide()
            alpha = 0
        end
        return
    end

    BuildLayer()
    leaving = false
    Tint()
    if wantSnow and not drift:IsShown() then
        drift:Show()
        drift.rise:Stop()
        drift.rise:Play()
    elseif not wantSnow then
        drift:Hide()
    end
    Winter:Place()
    man:Redress()
    if not wantMan then
        if gentle then man:Melt() else man:Clear() end
    elseif not flying and (man.mode == nil or man.mode == "melt") then
        man:Build()
    end
    FadeTo(Fighting() and 0 or 1)
end

function Winter:Refresh() Apply() end

-- For the winter page: whether he stands on the screen, and putting him there
-- or taking him away, the module on or off.
function Winter:IsStanding()
    return Standing() and true or false
end

function Winter:SetStanding(on)
    local s = Settings()
    if not s then return end
    s.winterAlone = on and true or false
    if on and not s.enabled then s.winterPage = true end
    if not on and Standing() then s.winterMan = false end   -- the module had put him there
    Apply(true)
end

function Winter:SetFlights(on)
    local s = Settings()
    if not s then return end
    s.winterFlight = on and true or false
    if on and not s.enabled then s.winterPage = true end
    Apply(true)
end

-- The module was switched off: what the winter page started goes with it.
function Winter:ModuleOff()
    local s = Settings()
    if s and not s.enabled then s.winterPage, s.winterAlone = false, false end
end

-- ── In flight ───────────────────────────────────────────────────────────────

-- true, false, or nil when the game will not say.
local function OnTaxi()
    if not UnitOnTaxi then return false end
    local ok, on = pcall(UnitOnTaxi, "player")
    if not ok or (issecretvalue and issecretvalue(on)) then return nil end
    return on and true or false
end

local function EndFlight()
    if not flying then return end
    flying = false
    flightSerial = flightSerial + 1
    if not (forced or Standing()) then
        Apply(true)
        return
    end
    -- He stays: what is still missing comes at once.
    local missing = 0
    for stage = 1, man:Stages() do
        local here = false
        for _, art in ipairs(STAGES[stage]) do here = here or man.at[INDEX[art]] ~= nil end
        if man.mode == "build" and not here then
            C_Timer.After(missing * 0.6, function() man:Add(stage) end)
            missing = missing + 1
        end
    end
    Apply(true)
end

-- `seconds`: how long the flight takes, nil when nobody has timed it yet.
local function StartFlight(seconds, test)
    flying = test and "test" or true
    flightSerial = flightSerial + 1
    local mine = flightSerial
    Apply()
    man:Begin()
    -- He is ready a little before landing. Untimed: a part every 12 seconds.
    local gap = seconds and max(1.2, min(60, (seconds * 0.85 - 4) / (man:Stages() - 1))) or 12
    for stage = 1, man:Stages() do
        C_Timer.After(1.5 + (stage - 1) * gap, function()
            if mine == flightSerial then man:Add(stage) end
        end)
    end
    if test then
        C_Timer.After(seconds, function() if mine == flightSerial then EndFlight() end end)
        return
    end
    -- Landed when twice in a row the game says so: a loading screen on the way
    -- can make it say no for a moment.
    local off = 0
    local function Look()
        if mine ~= flightSerial then return end
        off = OnTaxi() == false and off + 1 or 0
        if off >= 2 then EndFlight() else C_Timer.After(0.5, Look) end
    end
    C_Timer.After(1, Look)
end

-- A destination was clicked. Boarding comes a moment later, or never (too
-- little gold, the map closed).
local function OnTakeTaxi(slot)
    if not FlightWanted() then return end
    local seconds = OxedHub.FlightTimeTo and OxedHub.FlightTimeTo(slot) or nil
    local tries = 0
    local function Wait()
        tries = tries + 1
        if OnTaxi() then
            if not flying and FlightWanted() then StartFlight(seconds) end
        elseif tries < 20 then
            C_Timer.After(0.5, Wait)
        end
    end
    Wait()
end

-- ── Trying it out, and a visit ──────────────────────────────────────────────

-- On the screen for so many seconds whatever the settings say, then he melts.
local function Force(seconds)
    forced = true
    forcedSerial = forcedSerial + 1
    local mine = forcedSerial
    Apply()
    C_Timer.After(seconds, function()
        if mine ~= forcedSerial then return end
        forced, Winter.tryClass = false, nil
        Apply(true)
    end)
end

-- For NewYear.lua: he comes to watch the fireworks, unless he stands there
-- already or is being built over a flight. True when he came.
function Winter:Visit(seconds)
    if not Settings() or forced or flying or Standing() then return false end
    Force(seconds)
    return true
end

function Winter:EndVisit()
    if not forced then return end
    forced, self.tryClass = false, nil
    forcedSerial = forcedSerial + 1
    Apply(true)
end

-- A gesture of the one on the screen, if he is there and has nothing to do.
function Winter:Cheer(name)
    if man and layer:IsShown() then man:Act(name) end
end

-- /oxvfx snowman: built anew at once, for a while, module on or off.
-- /oxvfx snowman mage: dressed for that class.
function Winter:Test(class)
    if not Settings() then return end
    class = type(class) == "string" and class:gsub("%s", ""):upper() or nil
    self.tryClass = class and OUTFITS[class] and class or nil
    flying = false
    flightSerial = flightSerial + 1
    if man then man:Clear() end
    Force(TEST_TIME)
end

-- /oxvfx flight: a flight of twenty seconds, without leaving the ground.
function Winter:TestFlight()
    if not Settings() then return end
    forced, self.tryClass = false, nil
    forcedSerial = forcedSerial + 1
    StartFlight(20, true)
end

-- ── When to look ────────────────────────────────────────────────────────────
-- The same moments Snowfall looks: every loading screen, when the game's
-- calendar arrives, and whenever the decoration is applied again. And fights,
-- which he sits out.

local function LookLater(delay)
    C_Timer.After(delay, function()
        if not flying and OnTaxi() and FlightWanted() then
            StartFlight(nil)   -- logged in, or came out of a loading screen, in the air
        else
            Apply(true)
        end
    end)
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        pcall(self.RegisterEvent, self, "CALENDAR_UPDATE_EVENT_LIST")
        local Events = OxedHub.CalendarEvents
        if Events and Events.Apply then
            hooksecurefunc(Events, "Apply", function() LookLater(0) end)
        end
        -- Hooked, never replaced: the flight map's own buttons call it.
        if type(TakeTaxiNode) == "function" then hooksecurefunc("TakeTaxiNode", OnTakeTaxi) end
    elseif event == "PLAYER_REGEN_DISABLED" then
        local s = Settings()
        if layer and layer:IsShown() and s and s.winterFight and not forced then FadeTo(0) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- Not between two pulls: a few quiet seconds first.
        if layer and (man.mode or drift:IsShown()) and not leaving then
            C_Timer.After(4, function() if not InCombatLockdown() then Apply(true) end end)
        end
    else
        LookLater(1.5)
    end
end)
