-- ============================================================================
-- Experience Bar: the Delver's Journey pop-up
-- A second bar in the look of the experience bar that comes up for a few
-- seconds when the season's Delver's Journey goes up, then fades. It stands
-- above the experience bar, or in its place while that one is hidden, which
-- at the highest level it usually is.
--
-- Loaded after EasyExperienceBar.lua, whose helpers it takes from _private.
--
-- ⚠ Notes for whoever edits this next:
--   * Main game only. Forever has the same function names but no delves.
--   * Standings are read out of combat only: they can be secret in a fight.
--     A gain made in combat shows when it ends.
--   * The first read after a loading screen only sets the baseline. The game
--     may still answer zero there, and the real figure a moment later would
--     look like a huge gain.
--   * One OnUpdate does the filling, the holding and the fading. It does not
--     run while the frame is hidden, so a pet battle only pauses it.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer

local P = OxedHub.ExperienceBar and OxedHub.ExperienceBar._private
if not (P and OxedHub.IsMainline) then return end
if not (C_DelvesUI and C_DelvesUI.GetDelvesFactionForSeason and C_MajorFactions and C_MajorFactions.GetMajorFactionData) then return end

local Journey = {}
OxedHub.ExperienceBar.Journey = Journey

local FILL_TIME, FADE_TIME, FLASH_TIME = 0.4, 0.6, 1.2

local settings
local frame
local watcher = CreateFrame("Frame")
local running, preview = false, false
local owed, queued = false, false   -- a change seen in combat; a read on its way
local last                          -- { id, level, earned, need, capped }

local function Num(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return type(v) == "number" and v or nil
end

-- ── Reading ─────────────────────────────────────────────────────────────────

local function Read()
    local okID, id = pcall(C_DelvesUI.GetDelvesFactionForSeason)
    id = okID and Num(id)
    if not id or id <= 0 then return nil end
    local ok, data = pcall(C_MajorFactions.GetMajorFactionData, id)
    if not ok or type(data) ~= "table" then return nil end
    local level, earned, need = Num(data.renownLevel), Num(data.renownReputationEarned), Num(data.renownLevelThreshold)
    if not (level and earned and need) or need <= 0 then return nil end
    local capped = level > 0 and level == Num(data.maxLevel)
    -- Past the last level it goes on like a paragon reputation, and the game's
    -- own page counts those rounds as further levels.
    if capped and C_Reputation and C_Reputation.GetFactionParagonInfo then
        local okP, value, threshold, _, _, _, round = pcall(C_Reputation.GetFactionParagonInfo, id)
        value, threshold, round = okP and Num(value), okP and Num(threshold), okP and Num(round)
        if value and threshold and threshold > 0 and round then
            capped = false
            level, earned, need = level + round, math.max(0, value - threshold * round), threshold
        end
    end
    local name = data.name
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) or name == "" then name = L["Delver's Journey"] end
    return { id = id, name = name, level = level, earned = capped and need or earned, need = need, capped = capped }
end

-- What was earned between two reads, or nil when it did not go up.
local function Gained(old, new)
    if old.id ~= new.id or old.capped then return nil end
    -- Nothing known yet: the game had not sent the figures.
    if old.level == 0 and old.earned == 0 then return nil end
    local gain
    if new.level == old.level then
        gain = new.earned - old.earned
    elseif new.level > old.level then
        gain = (old.need - old.earned) + (new.level - old.level - 1) * new.need + (new.capped and 0 or new.earned)
    end
    return gain and gain > 0 and gain or nil
end

-- ── The bar ─────────────────────────────────────────────────────────────────

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "OxedHubJourneyBar", UIParent)
    frame:SetClampedToScreen(true)
    frame:SetFrameLevel(20)
    frame:Hide()

    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(frame)
    bg:SetColorTexture(0.08, 0.08, 0.10, 0.85)

    frame.bar = CreateFrame("StatusBar", nil, frame)
    frame.bar:SetAllPoints(frame)
    frame.bar:SetMinMaxValues(0, 1)

    frame.border = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.border:SetAllPoints(frame)
    frame.border:SetFrameLevel(28)
    frame.border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })

    local function Label(point, x, r, g, b)
        local text = frame.border:CreateFontString(nil, "OVERLAY")
        text:SetPoint(point, frame, point, x, 0)
        text:SetTextColor(r, g, b, 1)
        text:SetShadowOffset(1, -1)
        text:SetShadowColor(0, 0, 0, 1)
        return text
    end
    frame.left = Label("LEFT", 8, 1, 1, 1)
    frame.center = Label("CENTER", 0, 1, 1, 1)
    frame.right = Label("RIGHT", -8, 0.4, 1, 0.4)

    frame:SetScript("OnUpdate", function(self, elapsed)
        self.t = self.t + elapsed
        local t = self.t
        local part = math.min(1, t / FILL_TIME)
        self.bar:SetValue(self.from + (self.to - self.from) * part)
        if self.levelled and t < FLASH_TIME then
            local glow = 1 - t / FLASH_TIME
            self.border:SetBackdropBorderColor(glow, 0.82 * glow, 0, 1)
        else
            self.border:SetBackdropBorderColor(0, 0, 0, 0.9)
        end
        if preview then return end
        local over = t - FILL_TIME - (tonumber(settings.journeySeconds) or 8)
        if over >= FADE_TIME then
            self:Hide()
            self.gain = nil
        elseif over > 0 then
            self:SetAlpha(1 - over / FADE_TIME)
        end
    end)
end

function Journey:Restyle()
    if not (frame and settings) then return end
    local w, h, size, font, outline, texture = P.Look()
    frame:SetSize(w, h)
    frame:SetFrameStrata(settings.strata or "MEDIUM")
    frame.bar:SetStatusBarTexture(texture)
    frame.bar:SetStatusBarColor(0.10, 0.70, 0.55, 1)
    for _, text in ipairs({ frame.left, frame.center, frame.right }) do text:SetFont(font, size, outline) end
    -- A narrow bar has no room for all three.
    frame.center:SetShown(w >= 360)
end

local function Place()
    local bar = P.Bar()
    frame:ClearAllPoints()
    if not bar then
        frame:SetPoint("TOP", UIParent, "TOP", 0, -65)
    elseif bar:IsShown() then
        -- Clear of the line of text above the experience bar.
        local texts = settings.showLevelTime or settings.showTotalPlayed or settings.showSessionTime
        local _, _, size = P.Look()
        frame:SetPoint("BOTTOM", bar, "TOP", 0, texts and size + 10 or 6)
    else
        frame:SetPoint("CENTER", bar, "CENTER", 0, 0)
    end
end

local function Show(new, gain, from, levelled)
    Build()
    -- Still up from the last gain: one figure for both, and the time again.
    if frame:IsShown() and frame.gain and not preview then
        gain = gain + frame.gain
    end
    frame.gain, frame.levelled = gain, levelled
    frame.from, frame.to, frame.t = math.min(1, from), math.min(1, new.earned / new.need), 0
    Journey:Restyle()
    Place()
    frame.left:SetText(("%s %d"):format(new.name, new.level))
    frame.center:SetText(new.capped and L["Highest level reached"]
        or ("%s / %s"):format(P.FormatXP(new.earned), P.FormatXP(new.need)))
    frame.right:SetText("+" .. P.FormatXP(gain))
    frame.bar:SetValue(frame.from)
    frame:SetAlpha(1)
    frame:Show()
end

-- ── Following the figures ───────────────────────────────────────────────────

local function Check(quiet)
    if not running then return end
    if InCombatLockdown() then
        owed = true
        return
    end
    owed = false
    local new = Read()
    if not new then return end
    local old = last
    last = new
    if quiet or not old or preview then return end
    local gain = Gained(old, new)
    if not gain then return end
    local levelled = new.level > old.level
    Show(new, gain, levelled and 0 or old.earned / old.need, levelled)
    if levelled and settings.journeySound ~= "" and OxedHub.ModuleAPI then
        OxedHub.ModuleAPI:PlaySound(settings.journeySound)
    end
end

-- UPDATE_FACTION comes in bursts; one read a second is enough.
local function QueueCheck()
    if queued then return end
    queued = true
    C_Timer.After(1, function()
        queued = false
        Check(false)
    end)
end

watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, function() Check(last == nil) end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if owed then QueueCheck() end
    else
        QueueCheck()
    end
end)

-- ── For EasyExperienceBar.lua ───────────────────────────────────────────────

-- Starts or stops with the module and with its own switch.
function Journey:Apply(config, on)
    settings = config
    local want = on and settings.journeyPopup == true
    if want and not running then
        running, last = true, nil
        for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "UPDATE_FACTION", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "PLAYER_REGEN_ENABLED" }) do
            pcall(watcher.RegisterEvent, watcher, event)
        end
        Check(true)
    elseif not want and running then
        running, owed = false, false
        watcher:UnregisterAllEvents()
        if frame then frame:Hide() end
    end
end

-- The bar with made-up figures, for as long as test mode is on.
function Journey:Preview(on)
    on = on and running
    if on then
        preview = false
        if frame then frame.gain = nil end
        Show({ name = L["Delver's Journey"], level = 7, earned = 1240, need = 2500 }, 180, 1060 / 2500, false)
        preview = true
    elseif preview then
        preview = false
        frame.gain = nil
        frame:Hide()
    end
end
