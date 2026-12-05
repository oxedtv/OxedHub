-- ============================================================================
-- Mythic+ Timer (built-in OxedHub module)
-- A box for the key you are running: the time left with the +3 and +2 marks,
-- enemy forces as a percentage and as a count, deaths and the time they cost,
-- the time each boss died, and how that compares with your best run of the
-- same dungeon.
--
-- Best runs are kept per dungeon and key level in
-- OxedHubDB.modules.mythictimer.best["<mapID>:<level>"] = { time, onTime,
-- splits = { boss 1 seconds, ... }, when }. A run with no best at its own
-- level is compared with the nearest level of the same dungeon.
--
-- ⚠ Notes for whoever edits this next:
--   * Enemy forces are a "weighted" criterion. Its quantity is a percentage;
--     the real count is the number in quantityString, against totalQuantity.
--   * The world timer only gives whole seconds. The box counts on from the
--     last reading with GetTime() and reads it again every second; a jump of
--     more than a second (a death adds its penalty to the timer) is taken
--     as the new start.
--   * The time a boss died is noted the moment its criterion completes. It
--     is kept in settings.run as well, so a /reload in the key keeps them.
--   * Scenario and timer reads go through pcall and Plain(): a secret or a
--     failed read keeps the figure already shown.
--   * The box has no BACKGROUND-layer texture or backdrop on purpose, so the
--     signature sweep (Core\Signature.lua) leaves it alone.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled      = false,   -- off until the player switches it on
    locked       = true,
    point        = "TOPRIGHT",
    relPoint     = "TOPRIGHT",
    x            = -90,
    y            = -260,
    scale        = 1,
    alpha        = 1,
    bgAlpha      = 0.75,
    timerMode    = "remaining",  -- "remaining" or "elapsed"
    forcesText   = "both",       -- "percent", "count" or "both"
    showChests   = true,         -- +3 / +2 time left
    showAffixes  = true,
    showBosses   = true,
    showCompare  = true,         -- against your best run
    hideBlizzard = true,         -- the game's own key block in the objective tracker
    -- best (best runs) and run (this key's boss times) are tables, made in Bind.
}

local PREFIX = "|cff00ccffOxedHub:|r "
local WIDTH = 270
local MAX_BOSSES = 8
local CHEST3, CHEST2 = 0.6, 0.8   -- share of the time limit for +3 and +2

local settings
local running = false
local optionsWindow
local box                         -- the frame, built on first use
local previewing = false
local events = CreateFrame("Frame")

-- Forward declarations
local Refresh, Layout, UpdateVisibility

-- The key being shown.
local run = {
    active = false,      -- a key is running (or waiting at 0:00)
    done = false,        -- finished; the box stays until you leave
    mapID = nil, level = 0, name = "", limit = 0, affixes = {},
    elapsedAt = 0,       -- world timer reading
    readAt = nil,        -- GetTime() of that reading; nil while the timer is not going
    finalTime = nil,
    deaths = 0, lost = 0,
    forcesPct = 0, forcesCount = nil, forcesTotal = nil,
    bosses = {},         -- { name, done, time }
}

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Clock(seconds)
    seconds = math.floor(math.abs(seconds or 0) + 0.5)
    if seconds >= 3600 then
        return ("%d:%02d:%02d"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
    end
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function Delta(seconds)
    if not seconds then return "" end
    if math.abs(seconds) < 0.5 then return "|cffbbbbbb±0:00|r" end
    if seconds < 0 then return "|cff40ff40-" .. Clock(seconds) .. "|r" end
    return "|cffff5050+" .. Clock(seconds) .. "|r"
end

local function Elapsed()
    if run.finalTime then return run.finalTime end
    if not run.readAt then return run.elapsedAt or 0 end
    return (run.elapsedAt or 0) + (GetTime() - run.readAt)
end

-- ── Reading the game ────────────────────────────────────────────────────────

local function ChallengeTimerType()
    local enum = Enum and Enum.WorldElapsedTimerTypes
    return (enum and enum.ChallengeMode) or LE_WORLD_ELAPSED_TIMER_TYPE_CHALLENGE_MODE or 1
end

-- Seconds on the key's world timer, or nil when there is none.
local function ReadTimer()
    if not (GetWorldElapsedTimers and GetWorldElapsedTime) then return nil end
    local ok, ids = pcall(function() return { GetWorldElapsedTimers() } end)
    if not ok or type(ids) ~= "table" then return nil end
    local want = ChallengeTimerType()
    for _, id in ipairs(ids) do
        local okTime, _, elapsed, kind = pcall(GetWorldElapsedTime, id)
        elapsed, kind = Plain(elapsed), Plain(kind)
        if okTime and kind == want and type(elapsed) == "number" then return elapsed end
    end
    return nil
end

local function SyncTimer(force)
    if run.finalTime then return end
    local now = ReadTimer()
    if not now then return end
    -- The same reading for longer than a second and a half: the timer is not
    -- going (the countdown at the font). Show it as it is.
    local t = GetTime()
    if now ~= run.lastRead then
        run.lastRead, run.lastChange, run.paused = now, t, false
    elseif run.lastChange and t - run.lastChange > 1.6 then
        run.paused = true
    end
    if run.paused then
        run.elapsedAt, run.readAt = now, nil
        return
    end
    local shown = Elapsed()
    -- Whole seconds only: keep counting unless it is clearly somewhere else.
    if force or not run.readAt or math.abs(now - shown) > 1.2 then
        run.elapsedAt = now
        run.readAt = GetTime()
    end
end

local function ReadDeaths()
    if not (C_ChallengeMode and C_ChallengeMode.GetDeathCount) then return end
    local ok, count, lost = pcall(C_ChallengeMode.GetDeathCount)
    count, lost = ok and Plain(count), ok and Plain(lost)
    if type(count) == "number" then run.deaths = count end
    if type(lost) == "number" then run.lost = lost end
end

local function ForcesFrom(info)
    local qs = Plain(info.quantityString)
    local total = tonumber(Plain(info.totalQuantity))
    local count = type(qs) == "string" and tonumber(qs:match("%d+"))
    if count and total and total > 0 then
        return count / total * 100, count, total
    end
    local pct = tonumber(Plain(info.quantity))
    return pct, nil, nil
end

-- Saved boss times for this key, for a /reload in the middle of it.
local function SavedSplits()
    local saved = settings and settings.run
    if type(saved) ~= "table" or saved.mapID ~= run.mapID or saved.level ~= run.level then return nil end
    if type(saved.splits) ~= "table" then return nil end
    return saved.splits
end

local function SaveSplit(index, seconds)
    if not settings then return end
    if type(settings.run) ~= "table" or settings.run.mapID ~= run.mapID or settings.run.level ~= run.level then
        settings.run = { mapID = run.mapID, level = run.level, splits = {} }
    end
    settings.run.splits[index] = seconds
end

local function ReadCriteria()
    if not (C_ScenarioInfo and C_ScenarioInfo.GetScenarioStepInfo and C_ScenarioInfo.GetCriteriaInfo) then return end
    local ok, step = pcall(C_ScenarioInfo.GetScenarioStepInfo)
    local num = ok and type(step) == "table" and tonumber(Plain(step.numCriteria)) or 0
    local bossIndex = 0
    local saved = SavedSplits()
    for i = 1, num do
        local okInfo, info = pcall(C_ScenarioInfo.GetCriteriaInfo, i)
        if okInfo and type(info) == "table" then
            local done = Plain(info.completed)
            if Plain(info.isWeightedProgress) then
                local pct, count, total = ForcesFrom(info)
                if done == true then
                    pct = 100
                    if total then count = total end
                end
                if pct then run.forcesPct = math.max(0, math.min(100, pct)) end
                if count then run.forcesCount = count end
                if total then run.forcesTotal = total end
            else
                bossIndex = bossIndex + 1
                local boss = run.bosses[bossIndex]
                if not boss then
                    boss = { name = "", done = false }
                    run.bosses[bossIndex] = boss
                end
                local name = Plain(info.description)
                if type(name) == "string" and name ~= "" then boss.name = name end
                if done == true and not boss.done then
                    boss.done = true
                    -- Killed before the box saw it (a /reload): the saved time,
                    -- else nothing rather than a wrong one.
                    if not boss.time then
                        if saved and saved[bossIndex] then
                            boss.time = saved[bossIndex]
                        elseif run.seenAlive and run.seenAlive[bossIndex] then
                            boss.time = Elapsed()
                            SaveSplit(bossIndex, boss.time)
                        end
                    end
                elseif done == false then
                    run.seenAlive = run.seenAlive or {}
                    run.seenAlive[bossIndex] = true
                end
            end
        end
    end
end

local function ReadKey()
    local mapID = C_ChallengeMode and C_ChallengeMode.GetActiveChallengeMapID and Plain(C_ChallengeMode.GetActiveChallengeMapID())
    if not mapID then return false end
    if mapID ~= run.mapID then
        run.bosses = {}
        run.seenAlive = nil
        run.forcesPct, run.forcesCount, run.forcesTotal = 0, nil, nil
        run.finalTime = nil
        run.done = false
    end
    run.mapID = mapID
    local ok, name, _, limit = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
    if ok then
        run.name = Plain(name) or run.name or ""
        run.limit = tonumber(Plain(limit)) or run.limit or 0
    end
    local okKey, level, affixes = pcall(C_ChallengeMode.GetActiveKeystoneInfo)
    if okKey then
        run.level = tonumber(Plain(level)) or run.level or 0
        run.affixes = type(affixes) == "table" and affixes or {}
    end
    run.active = true
    return true
end

-- ── Best runs ───────────────────────────────────────────────────────────────

local function BestKey(mapID, level) return tostring(mapID) .. ":" .. tostring(level) end

-- The best run to compare with, and its level.
local function BestRun()
    if not (settings and type(settings.best) == "table" and run.mapID) then return nil end
    local exact = settings.best[BestKey(run.mapID, run.level)]
    if type(exact) == "table" then return exact, run.level end
    local found, foundLevel, gap
    local prefix = tostring(run.mapID) .. ":"
    for key, rec in pairs(settings.best) do
        if type(key) == "string" and key:sub(1, #prefix) == prefix and type(rec) == "table" then
            local level = tonumber(key:sub(#prefix + 1))
            if level then
                local d = math.abs(level - run.level)
                -- Nearest level; between two as near, the higher one.
                if not gap or d < gap or (d == gap and level > foundLevel) then
                    found, foundLevel, gap = rec, level, d
                end
            end
        end
    end
    return found, foundLevel
end

local function FinalTime()
    local info
    if C_ChallengeMode and C_ChallengeMode.GetChallengeCompletionInfo then
        local ok, t = pcall(C_ChallengeMode.GetChallengeCompletionInfo)
        if ok and type(t) == "table" then info = t end
    end
    if info then
        local ms = tonumber(Plain(info.time))
        local onTime = Plain(info.onTime)
        if ms and ms > 0 then return ms / 1000, onTime end
    elseif C_ChallengeMode and C_ChallengeMode.GetCompletionInfo then
        local ok, _, _, ms, onTime = pcall(C_ChallengeMode.GetCompletionInfo)
        ms = ok and tonumber(Plain(ms))
        if ms and ms > 0 then return ms / 1000, Plain(onTime) end
    end
    return Elapsed(), nil
end

local function Finish()
    if not run.active or run.done then return end
    ReadCriteria()
    local seconds, onTime = FinalTime()
    run.finalTime = seconds
    run.done = true
    run.forcesPct = 100
    if run.forcesTotal then run.forcesCount = run.forcesTotal end
    if onTime == nil then onTime = seconds <= run.limit end
    run.onTime = onTime

    if settings and run.mapID then
        settings.best = type(settings.best) == "table" and settings.best or {}
        local key = BestKey(run.mapID, run.level)
        local old = settings.best[key]
        if type(old) ~= "table" or not old.time or seconds < old.time then
            local splits = {}
            for i, boss in ipairs(run.bosses) do splits[i] = boss.time or false end
            settings.best[key] = { time = seconds, onTime = onTime and true or false, splits = splits, when = time() }
            if type(old) == "table" and old.time then
                print(PREFIX .. (L["New best for %s +%d: %s (%s)."]):format(run.name, run.level, Clock(seconds), Delta(seconds - old.time)))
            end
        end
        settings.run = nil
    end
end

local function Reset()
    run.active, run.done = false, false
    run.mapID, run.level, run.name, run.limit, run.affixes = nil, 0, "", 0, {}
    run.elapsedAt, run.readAt, run.finalTime, run.onTime = 0, nil, nil, nil
    run.lastRead, run.lastChange, run.paused = nil, nil, false
    run.deaths, run.lost = 0, 0
    run.forcesPct, run.forcesCount, run.forcesTotal = 0, nil, nil
    run.bosses = {}
    run.seenAlive = nil
end

-- ── The game's own key block ────────────────────────────────────────────────

local blizzardHidden = false

local function BlizzardBlock()
    return _G.ScenarioObjectiveTracker or _G.ScenarioBlocksFrame
end

local function SetBlizzardHidden(hide)
    local block = BlizzardBlock()
    if not block then return end
    if hide and not blizzardHidden then
        blizzardHidden = true
        pcall(block.SetAlpha, block, 0)
    elseif not hide and blizzardHidden then
        blizzardHidden = false
        pcall(block.SetAlpha, block, 1)
    end
end

-- ── The box ─────────────────────────────────────────────────────────────────

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

local function Text(parent, size, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, flags or "OUTLINE")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Bar(parent, height, r, g, b)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetHeight(height)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(r, g, b)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local back = bar:CreateTexture(nil, "BORDER")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.55)
    return bar
end

local function SavePosition()
    if not (box and settings) then return end
    local point, _, relPoint, x, y = box:GetPoint(1)
    if not point then return end
    settings.point, settings.relPoint = point, relPoint
    settings.x, settings.y = math.floor(x + 0.5), math.floor(y + 0.5)
end

local function PlaceBox()
    if not (box and settings) then return end
    box:ClearAllPoints()
    box:SetPoint(settings.point or "TOPRIGHT", UIParent, settings.relPoint or "TOPRIGHT", settings.x or -90, settings.y or -260)
end

local function BuildBox()
    if box then return box end
    local f = CreateFrame("Frame", "OxedHubMythicTimer", UIParent)
    box = f
    f:SetSize(WIDTH, 200)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if settings and not settings.locked then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and settings and not settings.locked then
            settings.locked = true
            print(PREFIX .. L["Mythic+ Timer locked in place."])
            UpdateVisibility()
        end
    end)
    f:Hide()

    -- Not BACKGROUND: see the header.
    f.shade = f:CreateTexture(nil, "BORDER", nil, -8)
    f.shade:SetAllPoints()
    f.shade:SetColorTexture(0.03, 0.03, 0.05, 1)

    f.edge = f:CreateTexture(nil, "BORDER", nil, -7)
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(2)
    f.edge:SetColorTexture(0.85, 0.68, 0.32, 0.9)

    f.moveHint = Text(f, 10)
    f.moveHint:SetPoint("BOTTOM", f, "TOP", 0, 3)
    f.moveHint:SetJustifyH("CENTER")
    f.moveHint:SetTextColor(1, 0.82, 0)

    -- Title: key level, dungeon, affixes.
    f.level = Text(f, 15)
    f.level:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    f.level:SetTextColor(1, 0.82, 0)
    f.title = Text(f, 13)
    f.title:SetPoint("LEFT", f.level, "RIGHT", 6, 0)
    f.title:SetTextColor(1, 1, 1)
    f.affixes = {}
    for i = 1, 4 do
        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if i == 1 then
            icon:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
        else
            icon:SetPoint("RIGHT", f.affixes[i - 1], "LEFT", -2, 0)
        end
        f.affixes[i] = icon
    end
    f.title:SetWidth(WIDTH - 140)

    -- The clock.
    f.clock = Text(f, 26, "THICKOUTLINE")
    f.clock:SetPoint("TOPLEFT", f.level, "BOTTOMLEFT", 0, -6)
    f.limit = Text(f, 12)
    f.limit:SetPoint("BOTTOMLEFT", f.clock, "BOTTOMRIGHT", 6, 3)
    f.limit:SetTextColor(0.75, 0.75, 0.75)
    f.timeBar = Bar(f, 8, 0.3, 0.65, 1)
    f.timeBar:SetPoint("TOPLEFT", f.clock, "BOTTOMLEFT", 0, -6)
    f.timeBar:SetWidth(WIDTH - 20)

    f.best = Text(f, 11)
    f.best:SetPoint("BOTTOMRIGHT", f.timeBar, "TOPRIGHT", 0, 6)
    f.best:SetJustifyH("RIGHT")
    f.marks = {}
    for i, share in ipairs({ CHEST3, CHEST2 }) do
        local mark = f.timeBar:CreateTexture(nil, "OVERLAY")
        mark:SetSize(2, 12)
        mark:SetColorTexture(1, 0.82, 0, 1)
        f.marks[i] = { tex = mark, share = share }
    end

    f.chests = Text(f, 11)
    f.chests:SetPoint("TOPLEFT", f.timeBar, "BOTTOMLEFT", 0, -4)
    f.chests:SetWidth(WIDTH - 20)

    -- Enemy forces.
    f.forcesBar = Bar(f, 14, 0.85, 0.55, 0.2)
    f.forcesBar:SetWidth(WIDTH - 20)
    f.forcesText = Text(f, 11)
    f.forcesText:SetPoint("LEFT", f.forcesBar, "LEFT", 4, 0)
    f.forcesText:SetPoint("RIGHT", f.forcesBar, "RIGHT", -4, 0)
    f.forcesText:SetJustifyH("CENTER")

    f.deaths = Text(f, 11)
    f.deaths:SetWidth(WIDTH - 20)

    -- Bosses.
    f.rows = {}
    for i = 1, MAX_BOSSES do
        local row = CreateFrame("Frame", nil, f)
        row:SetHeight(15)
        row.name = Text(row, 11)
        row.name:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.name:SetPoint("RIGHT", row, "RIGHT", -100, 0)
        row.time = Text(row, 11)
        row.time:SetPoint("RIGHT", row, "RIGHT", -52, 0)
        row.time:SetJustifyH("RIGHT")
        row.delta = Text(row, 11)
        row.delta:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.delta:SetJustifyH("RIGHT")
        row:Hide()
        f.rows[i] = row
    end

    f.elapsedSince = 0
    f.syncSince = 0
    f:SetScript("OnUpdate", function(self, dt)
        if not (run.active and not run.done) or previewing then return end
        self.elapsedSince = self.elapsedSince + dt
        self.syncSince = self.syncSince + dt
        if self.syncSince >= 1 then
            self.syncSince = 0
            SyncTimer(false)
        end
        if self.elapsedSince >= 0.1 then
            self.elapsedSince = 0
            Refresh(true)
        end
    end)
    return f
end

-- Rows are laid out each time something is shown or hidden; y counts down.
Layout = function()
    local f = box
    if not f then return end
    local y = -8 - 18 - 6 - 30 - 6 - 8   -- title, clock, bar
    if settings.showChests then
        f.chests:Show()
        y = y - 4 - 13
    else
        f.chests:Hide()
    end
    f.forcesBar:ClearAllPoints()
    f.forcesBar:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y - 8)
    y = y - 8 - 14
    f.deaths:ClearAllPoints()
    f.deaths:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y - 6)
    y = y - 6 - 13

    local shown = 0
    if settings.showBosses then
        y = y - 4
        for i = 1, MAX_BOSSES do
            local row = f.rows[i]
            if run.bosses[i] then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y - 2)
                row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, y - 2)
                row:Show()
                y = y - 2 - 15
                shown = shown + 1
            else
                row:Hide()
            end
        end
    else
        for i = 1, MAX_BOSSES do f.rows[i]:Hide() end
    end
    f:SetHeight(-y + 8)
    f.shownBosses = shown
end

-- Draws the box from run. clockOnly: just the parts that move with time.
Refresh = function(clockOnly)
    local f = box
    if not (f and settings and run.active) then return end
    local elapsed = Elapsed()
    local limit = run.limit or 0
    local left = limit - elapsed
    local best, bestLevel = nil, nil
    if settings.showCompare then best, bestLevel = BestRun() end

    -- Clock.
    if settings.timerMode == "elapsed" then
        f.clock:SetText(Clock(elapsed))
    else
        f.clock:SetText((left < 0 and "-" or "") .. Clock(left))
    end
    if run.done then
        if run.onTime then f.clock:SetTextColor(0.25, 1, 0.25) else f.clock:SetTextColor(1, 0.3, 0.3) end
    elseif left < 0 then
        f.clock:SetTextColor(1, 0.3, 0.3)
    else
        f.clock:SetTextColor(1, 1, 1)
    end
    f.limit:SetText("/ " .. Clock(limit))
    f.timeBar:SetMinMaxValues(0, math.max(1, limit))
    f.timeBar:SetValue(math.min(elapsed, limit))
    if left < 0 then f.timeBar:SetStatusBarColor(0.8, 0.2, 0.2) else f.timeBar:SetStatusBarColor(0.3, 0.65, 1) end

    if settings.showChests then
        local parts = {}
        for _, chest in ipairs({ { "+3", CHEST3 }, { "+2", CHEST2 }, { "+1", 1 } }) do
            local rest = limit * chest[2] - elapsed
            if rest > 0 then
                parts[#parts + 1] = ("|cffffd100%s|r %s"):format(chest[1], Clock(rest))
            else
                parts[#parts + 1] = ("|cff666666%s %s|r"):format(chest[1], "-")
            end
        end
        if run.done then
            local up = elapsed <= limit * CHEST3 and "+3" or elapsed <= limit * CHEST2 and "+2" or elapsed <= limit and "+1" or nil
            f.chests:SetText(up and ("|cff40ff40" .. (L["Timed: %s"]):format(up) .. "|r") or ("|cffff5050" .. L["Out of time"] .. "|r"))
        else
            f.chests:SetText(table.concat(parts, "   "))
        end
    end
    if clockOnly then return end

    -- Title.
    f.level:SetText(run.level and run.level > 0 and ("+" .. run.level) or "")
    f.title:SetText(run.name or "")
    for i, icon in ipairs(f.affixes) do
        local id = settings.showAffixes and run.affixes and run.affixes[i]
        local texture
        if id and C_ChallengeMode and C_ChallengeMode.GetAffixInfo then
            local ok, _, _, fileID = pcall(C_ChallengeMode.GetAffixInfo, id)
            texture = ok and Plain(fileID) or nil
        end
        if texture then icon:SetTexture(texture) icon:Show() else icon:Hide() end
    end

    -- Chest marks along the bar.
    local barWidth = f.timeBar:GetWidth()
    if not barWidth or barWidth <= 1 then barWidth = WIDTH - 20 end
    for _, mark in ipairs(f.marks) do
        mark.tex:ClearAllPoints()
        mark.tex:SetPoint("CENTER", f.timeBar, "LEFT", barWidth * mark.share, 0)
    end

    -- Against the best run.
    if best and best.time then
        local label = bestLevel == run.level and L["Best"] or ("%s +%d"):format(L["Best"], bestLevel or 0)
        if run.done and run.finalTime then
            f.best:SetText(("|cffbbbbbb%s %s|r  %s"):format(label, Clock(best.time), Delta(run.finalTime - best.time)))
        else
            f.best:SetText(("|cffbbbbbb%s %s|r"):format(label, Clock(best.time)))
        end
        f.best:Show()
    else
        f.best:Hide()
    end

    -- Forces.
    f.forcesBar:SetMinMaxValues(0, 100)
    f.forcesBar:SetValue(run.forcesPct or 0)
    if (run.forcesPct or 0) >= 100 then f.forcesBar:SetStatusBarColor(0.25, 0.8, 0.3) else f.forcesBar:SetStatusBarColor(0.85, 0.55, 0.2) end
    local pctText = ("%.1f%%"):format(run.forcesPct or 0)
    local countText = run.forcesCount and run.forcesTotal and ("%d / %d"):format(run.forcesCount, run.forcesTotal) or nil
    local shownForces
    if settings.forcesText == "count" and countText then
        shownForces = countText
    elseif settings.forcesText == "both" and countText then
        shownForces = pctText .. "  (" .. countText .. ")"
    else
        shownForces = pctText
    end
    f.forcesText:SetText(L["Enemy forces"] .. "  " .. shownForces)

    -- Deaths.
    if (run.deaths or 0) > 0 then
        f.deaths:SetText(("%s |cffffffff%d|r  |cffff5050(-%s)|r"):format(L["Deaths:"], run.deaths, Clock(run.lost or 0)))
    else
        f.deaths:SetText(("%s |cffffffff0|r"):format(L["Deaths:"]))
    end
    f.deaths:SetTextColor(0.85, 0.85, 0.85)

    -- Bosses.
    if (f.shownBosses or 0) ~= (settings.showBosses and #run.bosses or 0) then Layout() end
    if settings.showBosses then
        for i = 1, MAX_BOSSES do
            local boss, row = run.bosses[i], f.rows[i]
            if boss then
                row.name:SetText(boss.name or "")
                if boss.done then
                    row.name:SetTextColor(0.5, 0.9, 0.5)
                    row.time:SetText(boss.time and Clock(boss.time) or "|cff888888?|r")
                    local bestSplit = best and type(best.splits) == "table" and best.splits[i]
                    row.delta:SetText((boss.time and type(bestSplit) == "number") and Delta(boss.time - bestSplit) or "")
                else
                    row.name:SetTextColor(0.85, 0.85, 0.85)
                    local bestSplit = best and type(best.splits) == "table" and best.splits[i]
                    row.time:SetText("|cff666666-|r")
                    row.delta:SetText(type(bestSplit) == "number" and ("|cff888888" .. Clock(bestSplit) .. "|r") or "")
                end
            end
        end
    end
end

-- ── Preview ─────────────────────────────────────────────────────────────────

local function LoadPreview()
    Reset()
    run.active = true
    run.mapID = 0
    run.level = 12
    run.name = L["Preview dungeon"]
    run.limit = 1980
    run.elapsedAt = 1062
    run.deaths, run.lost = 3, 45
    run.forcesPct, run.forcesCount, run.forcesTotal = 76.4, 382, 500
    run.bosses = {
        { name = L["First boss"], done = true, time = 412 },
        { name = L["Second boss"], done = true, time = 898 },
        { name = L["Third boss"], done = false },
        { name = L["Last boss"], done = false },
    }
end

-- ── Showing and hiding ──────────────────────────────────────────────────────

UpdateVisibility = function()
    if not (running and settings) then
        if box then box:Hide() end
        SetBlizzardHidden(false)
        return
    end
    local moving = not settings.locked
    if (moving or previewing) and not run.active then
        LoadPreview()
        previewing = true
    end
    local show = run.active or moving or previewing
    if not show then
        if box then box:Hide() end
        SetBlizzardHidden(false)
        return
    end
    BuildBox()
    box:SetScale(math.max(0.5, math.min(2, tonumber(settings.scale) or 1)))
    box:SetAlpha(math.max(0.2, math.min(1, tonumber(settings.alpha) or 1)))
    box.shade:SetAlpha(math.max(0, math.min(1, tonumber(settings.bgAlpha) or 0.75)))
    box:EnableMouse(moving)
    box.moveHint:SetText(moving and L["Drag to move. Right-click to lock."] or "")
    PlaceBox()
    Layout()
    Refresh(false)
    box:Show()
    SetBlizzardHidden(settings.hideBlizzard and not previewing and run.active)
end

local function StopPreview()
    if not previewing then return end
    previewing = false
    Reset()
end

-- A key started, a criterion moved, or we came into the world: read it all.
local function InDungeon()
    local ok, inside, kind = pcall(IsInInstance)
    return ok and Plain(inside) == true and Plain(kind) == "party"
end

local function ReadAll(forceSync)
    if previewing then StopPreview() end
    if run.done then
        -- Finished: stays as it was until the key is reset, another starts or
        -- you leave the dungeon.
        if InDungeon() then UpdateVisibility() return end
        Reset()
    end
    if ReadKey() then
        SyncTimer(forceSync)
        ReadDeaths()
        ReadCriteria()
    else
        Reset()
    end
    UpdateVisibility()
end

events:SetScript("OnEvent", function(_, event)
    if not (running and settings) then return end
    if event == "CHALLENGE_MODE_COMPLETED" then
        if run.active and not previewing then
            Finish()
            UpdateVisibility()
        end
    elseif event == "CHALLENGE_MODE_RESET" then
        Reset()
        if settings then settings.run = nil end
        UpdateVisibility()
    elseif event == "CHALLENGE_MODE_DEATH_COUNT_UPDATED" then
        if run.active and not run.done and not previewing then
            ReadDeaths()
            SyncTimer(true)
            Refresh(false)
        end
    elseif event == "SCENARIO_CRITERIA_UPDATE" or event == "SCENARIO_UPDATE" then
        if run.active and not run.done and not previewing then
            local before = #run.bosses
            ReadCriteria()
            if #run.bosses ~= before then Layout() end
            Refresh(false)
        elseif not run.active then
            ReadAll(false)
        end
    elseif event == "CHALLENGE_MODE_START" then
        Reset()
        if settings then settings.run = nil end
        ReadAll(true)
        C_Timer.After(1, function() if running then ReadAll(true) end end)
    else
        -- PLAYER_ENTERING_WORLD, WORLD_STATE_TIMER_START / STOP
        ReadAll(true)
        if event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(2, function() if running then ReadAll(true) end end)
        end
    end
end)

local EVENTS = {
    "PLAYER_ENTERING_WORLD", "CHALLENGE_MODE_START", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_RESET",
    "CHALLENGE_MODE_DEATH_COUNT_UPDATED", "WORLD_STATE_TIMER_START", "WORLD_STATE_TIMER_STOP",
    "SCENARIO_CRITERIA_UPDATE", "SCENARIO_UPDATE",
}

local function Start()
    running = true
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    ReadAll(true)
end

local function Stop()
    running = false
    events:UnregisterAllEvents()
    previewing = false
    if box then box:Hide() end
    SetBlizzardHidden(false)
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function Heading(w, text)
    local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", w, "TOPLEFT", 20, w.cursorY - 12)
    fs:SetText(L[text])
    local line = w:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.85, 0.68, 0.32, 0.5)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    line:SetPoint("RIGHT", w, "RIGHT", -20, 0)
    w.cursorY = w.cursorY - 12 - fs:GetStringHeight() - 8
end

local function Buttons(w, list)
    local prev
    for _, item in ipairs(list) do
        local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        b:SetSize(item.width or 130, 22)
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", 8, 0)
        else
            b:SetPoint("TOPLEFT", w, "TOPLEFT", 22, w.cursorY - 6)
        end
        b:SetText(L[item.text])
        b:SetScript("OnClick", item.onClick)
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
        prev = b
    end
    w.cursorY = w.cursorY - 34
end

local function CountBest()
    local n = 0
    if settings and type(settings.best) == "table" then
        for _ in pairs(settings.best) do n = n + 1 end
    end
    return n
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not (API and settings) then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Mythic+ Timer", 460, 660)
        optionsWindow = w
        local function Changed() UpdateVisibility() end
        local function Moved() if box and box:IsShown() then UpdateVisibility() end end

        w:AddNote("Shows by itself when a key starts. Enable the module, then use Move to place it.")
        Buttons(w, {
            { text = "Move", onClick = function()
                settings.locked = not settings.locked
                if settings.locked then StopPreview() end
                UpdateVisibility()
            end },
            { text = "Preview", onClick = function()
                if run.active and not previewing then return end
                if previewing then StopPreview() else previewing = true end
                UpdateVisibility()
            end },
            { text = "Reset position", onClick = function()
                settings.point, settings.relPoint = DEFAULTS.point, DEFAULTS.relPoint
                settings.x, settings.y = DEFAULTS.x, DEFAULTS.y
                PlaceBox()
            end },
        })

        Heading(w, "What it shows")
        w:AddChoice(settings, "timerMode", "Clock", {
            { value = "remaining", text = "Time left" },
            { value = "elapsed",   text = "Time spent" },
        }, Changed)
        w:AddChoice(settings, "forcesText", "Enemy forces", {
            { value = "both",    text = "Percent and count" },
            { value = "percent", text = "Percent" },
            { value = "count",   text = "Count" },
        }, Changed)
        w:AddCheckbox(settings, "showChests", "Time left for +3, +2 and +1", nil, Changed)
        w:AddCheckbox(settings, "showAffixes", "Affix icons", nil, Changed)
        w:AddCheckbox(settings, "showBosses", "Bosses and the time each one died", nil, Changed)
        w:AddCheckbox(settings, "showCompare", "Compare with your best run",
            "Your fastest finish of this dungeon at this level, or the nearest level you have done.", Changed)
        w:AddCheckbox(settings, "hideBlizzard", "Hide the game's own key timer",
            "The Mythic+ block in the objective tracker, only while a key is running.", Changed)

        Heading(w, "Look")
        w:AddSlider(settings, "scale", "Size", 0.6, 1.6, 0.05, "%s: %.2f", Moved)
        w:AddSlider(settings, "alpha", "Opacity", 0.3, 1, 0.05, "%s: %.2f", Moved)
        w:AddSlider(settings, "bgAlpha", "Background", 0, 1, 0.05, "%s: %.2f", Moved)

        Heading(w, "Best runs")
        w.bestStatus = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.bestStatus:SetPoint("TOPLEFT", w, "TOPLEFT", 22, w.cursorY - 2)
        w.bestStatus:SetJustifyH("LEFT")
        w.cursorY = w.cursorY - 18
        Buttons(w, {
            { text = "Forget best runs", width = 180, onClick = function()
                API:Confirm(L["Forget every best run Mythic+ Timer has kept?"], function()
                    settings.best = {}
                    w.bestStatus:SetText((L["Best runs kept: %d"]):format(0))
                    if box and box:IsShown() then Refresh(false) end
                end)
            end },
        })

        if w.AddModuleLinks then
            w:AddModuleLinks("Related modules", { "mythicjourney", "mythiclooter", "breslusttracker" })
        end
        w:AddNote("Mythic Journey keeps your season's runs and rating; BRes & Lust Tracker shows battle-res charges.")

        w:SetHeight(math.max(200, 16 - w.cursorY))
        w:HookScript("OnShow", function()
            w.bestStatus:SetText((L["Best runs kept: %d"]):format(CountBest()))
        end)
    end
    optionsWindow.bestStatus:SetText((L["Best runs kept: %d"]):format(CountBest()))
    optionsWindow:Show()
end

-- ── Login ───────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.mythictimer
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.mythictimer = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    if type(config.best) ~= "table" then config.best = {} end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "mythictimer",
        name     = "Mythic+ Timer",
        version  = "1.0.0",
        added    = 20261205,
        updated  = 20261205,
        author   = "Oxed",
        category = "groups",
        keywords = { "mythic", "m+", "keystone", "key", "timer", "chest", "+2", "+3", "enemy forces", "count",
                     "trash", "deaths", "boss", "split", "best", "pace" },
        desc     = "Key timer with +2/+3 marks, enemy forces, deaths, boss times and pace against your best run.",
        icon     = "Interface\\Icons\\INV_Misc_PocketWatch_01",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg)
            settings = cfg
            if type(settings.best) ~= "table" then settings.best = {} end
            Start()
        end,
        OnDisable = function()
            Stop()
        end,
    })
end)
