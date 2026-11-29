-- ============================================================================
-- Push Planner (part of the Mythic Journey module)
-- Set a target Mythic+ rating and see the fewest keys that reach it: which
-- dungeons, what level and how fast. Also the single easiest key that raises
-- the rating, and where the region's top 40% / 25% / 10% / 1% start.
--
-- The score model and the fewest-runs method follow SamFarah/RatingCalculator
-- (MIT licence; Copyright (c) SamFarah/RatingCalculator contributors), as
-- used by the PushPlanner addon (MIT).
--
-- ⚠ Notes for whoever edits this next:
--   * SCORING holds this season's per-level base scores. When a season's
--     scoring changes, this table (and CUTOFFS) is all that needs updating.
--   * Each dungeon's score comes from the game's own rating summary; nothing
--     is worked out from runs we recorded.
--   * The target box is made with SetAutoFocus(false): see CLAUDE.md.
--   * planAvoid (dungeons to leave out) is a table, made in Bind() after the
--     settings exist, never in DEFAULTS.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local Planner = {}
OxedHub.MythicPlanner = Planner

local settings
local window

-- ── This season's scoring ───────────────────────────────────────────────────

local SCORING = {
    base = { [2] = 155, [3] = 170, [4] = 185, [5] = 215, [6] = 230, [7] = 260,
             [8] = 275, [9] = 290, [10] = 320, [11] = 335, [12] = 365 },
    slope = 15, offset = 185,         -- above +12: offset + slope * level
    timingWeight = 37.5,              -- score for beating the timer...
    timingCap = 0.4,                  -- ...by up to 40%
    overtimeFlat = 15,                -- lost for going over time
    chest = { [2] = 0.2, [3] = 0.4 }, -- share of the timer saved for +2 / +3
}

-- Where the top 0.1% / 1% / 10% / 25% / 40% of the season start, by region
-- (1 US, 2 KR, 3 EU, 4 TW). Updated 2026-11-28.
local CUTOFFS = {
    [1] = { p999 = 4093, p990 = 3807, p900 = 3303, p750 = 3010, p600 = 2686 },
    [2] = { p999 = 4144, p990 = 3890, p900 = 3332, p750 = 3033, p600 = 2860 },
    [3] = { p999 = 4132, p990 = 3896, p900 = 3413, p750 = 3049, p600 = 2786 },
    [4] = { p999 = 4147, p990 = 3944, p900 = 3578, p750 = 3180, p600 = 3003 },
}
local CUTOFF_ORDER = {
    { key = "p600", text = "Top 40%" }, { key = "p750", text = "Top 25%" },
    { key = "p900", text = "Top 10%" }, { key = "p990", text = "Top 1%" },
}

local function Base(level)
    return SCORING.base[level] or (SCORING.offset + SCORING.slope * level)
end

local function RunScore(time, limit, level)
    if level > 10 and time > limit then level = 10 end
    local over = time > limit
    local share = math.min(math.abs(limit - time) / limit, SCORING.timingCap)
    local score = Base(level) + (over and -share or share) * SCORING.timingWeight
    if over then score = score - SCORING.overtimeFlat end
    return score
end

local function ChestLevel(time, limit)
    if time > limit then return 0 end
    local saved = (limit - time) / limit
    if saved >= SCORING.chest[3] then return 3 end
    if saved >= SCORING.chest[2] then return 2 end
    return 1
end

-- The lowest key level able to give `wanted`, and its base score.
local function LevelFor(wanted)
    if wanted > 380 then
        local level = math.floor((wanted - SCORING.offset) / SCORING.slope)
        return level, SCORING.offset + SCORING.slope * level
    end
    for level = 2, 12 do
        if Base(level) + 15 >= wanted then return level, Base(level) end
    end
    return 12, Base(12)
end

-- How fast to finish that key for `wanted`, and the score it then gives.
local function TimeFor(wanted, level, base, limit)
    local time
    if wanted < base - 15 then
        time = limit + limit * math.min(SCORING.timingCap, (base - wanted - 15) / SCORING.timingWeight)
    else
        time = limit - limit * math.max(0, math.min(SCORING.timingCap, (wanted - base) / SCORING.timingWeight))
    end
    return time, RunScore(time, limit, level)
end

-- ── Planning ────────────────────────────────────────────────────────────────

-- dungeons: { mapID, name, icon, limit, score }. Returns status and a list of
-- options, each { runs = { { dungeon, level, time, newScore, oldScore, chest } } }.
local function Plan(dungeons, current, target, avoid, maxLevel)
    if current >= target then return "already", {} end
    local all = #dungeons
    local left = 0
    for _, d in ipairs(dungeons) do if not avoid[d.mapID] then left = left + 1 end end
    if left == 0 then return "all_avoided", {} end

    -- What each dungeon would need on average; dungeons already above that
    -- lower the need of the others, and are left out of the pool.
    local perDungeon = target / left
    local desc = {}
    for i, d in ipairs(dungeons) do desc[i] = d end
    table.sort(desc, function(a, b) return a.score > b.score end)
    local pool = {}
    for _, d in ipairs(desc) do
        if d.score > perDungeon then
            perDungeon = perDungeon - (d.score - perDungeon) / all
        elseif not avoid[d.mapID] then
            pool[#pool + 1] = d
        end
    end
    table.sort(pool, function(a, b) return a.score < b.score end)

    local gap = target - current
    local options, seen = {}, {}
    for i = 1, #pool do
        local sum = 0
        for j = 1, i do sum = sum + pool[j].score end
        local each = (target - (current - sum)) / i
        local runs, tooHigh = {}, false
        for j = 1, i do
            local d = pool[j]
            local level, base = LevelFor(each)
            if level > maxLevel then tooHigh = true break end
            local time, newScore = TimeFor(each, level, base, d.limit)
            if newScore > d.score then
                runs[#runs + 1] = { dungeon = d, level = level, time = time, newScore = newScore,
                                    oldScore = d.score, chest = ChestLevel(time, d.limit) }
            end
        end
        if not tooHigh and #runs > 0 then
            local gained, final = 0, {}
            for _, run in ipairs(runs) do
                final[#final + 1] = run
                gained = gained + (run.newScore - run.oldScore)
                if gained >= gap then break end
            end
            if gained >= gap then
                local sig = {}
                for _, run in ipairs(final) do sig[#sig + 1] = run.dungeon.mapID .. ":" .. run.level end
                table.sort(sig)
                local key = table.concat(sig, ",")
                if not seen[key] then
                    seen[key] = true
                    options[#options + 1] = { runs = final }
                end
            end
        end
    end
    table.sort(options, function(a, b) return #a.runs < #b.runs end)
    return (#options > 0) and "ok" or "unreachable", options
end

-- The lowest key that raises a dungeon's score when timed on the timer; of
-- those, the biggest gain.
local function BestNext(dungeons, avoid, maxLevel)
    local best
    for _, d in ipairs(dungeons) do
        if not avoid[d.mapID] then
            for level = 2, maxLevel do
                local gain = Base(level) - d.score
                if gain > 0 then
                    if not best or level < best.level or (level == best.level and gain > best.gain) then
                        best = { dungeon = d, level = level, gain = gain }
                    end
                    break
                end
            end
        end
    end
    return best
end

-- ── Reading the game ────────────────────────────────────────────────────────

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Current()
    if not (C_ChallengeMode and C_ChallengeMode.GetOverallDungeonScore) then return 0 end
    local ok, score = pcall(C_ChallengeMode.GetOverallDungeonScore)
    return ok and tonumber(Plain(score)) or 0
end

local function Dungeons()
    local list = {}
    if not (C_ChallengeMode and C_ChallengeMode.GetMapTable) then return list end
    local ok, maps = pcall(C_ChallengeMode.GetMapTable)
    if not ok or type(maps) ~= "table" then return list end

    -- The game's own score per dungeon.
    local scores, levels = {}, {}
    if C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary then
        local okSum, summary = pcall(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, "player")
        if okSum and type(summary) == "table" and type(summary.runs) == "table" then
            for _, run in ipairs(summary.runs) do
                local id = Plain(run.challengeModeID)
                if id then
                    scores[id] = tonumber(Plain(run.mapScore)) or 0
                    levels[id] = tonumber(Plain(run.bestRunLevel)) or 0
                end
            end
        end
    end

    for _, mapID in ipairs(maps) do
        local okInfo, name, _, limit, texture = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
        limit = okInfo and tonumber(Plain(limit))
        if limit and limit > 0 then
            list[#list + 1] = {
                mapID = mapID,
                name = Plain(name) or ("#" .. mapID),
                icon = Plain(texture),
                limit = limit,
                score = scores[mapID] or 0,
                best = levels[mapID] or 0,
            }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function Colour(score)
    if C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor then
        local ok, c = pcall(C_ChallengeMode.GetDungeonScoreRarityColor, score or 0)
        if ok and c and c.GenerateHexColor then
            local okHex, hex = pcall(c.GenerateHexColor, c)
            if okHex and type(hex) == "string" then return "|c" .. hex end
        end
    end
    return "|cffffffff"
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

-- ── The window ──────────────────────────────────────────────────────────────

local W, H = 520, 600
local LINE_H = 16

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Button(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local Refresh   -- forward

local function SetTarget(value)
    value = math.floor((tonumber(value) or 0) + 0.5)
    if value <= 0 then return end
    settings.planTarget = value
    if window then window.target:SetText(tostring(value)) end
    Refresh()
end

local function Build()
    if window then return end
    local f = CreateFrame("Frame", "OxedHubMythicPlanner", UIParent)
    local Panel = OxedHub.UIComponents and OxedHub.UIComponents.Panel
    if Panel and Panel.ApplyOrnateFrame then
        local shell = CreateFrame("Frame", nil, f, "BackdropTemplate")
        shell:SetAllPoints(f)
        shell:SetFrameLevel(f:GetFrameLevel())
        shell:EnableMouse(false)
        Panel.ApplyOrnateFrame(shell, L["Push Planner"], 0.96)
    else
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.04, 0.04, 0.05, 0.95)
    end
    f:SetSize(W, H)
    f:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "OxedHubMythicPlanner")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() f:Hide() end)

    f.current = Text(f, "GameFontNormalLarge")
    f.current:SetPoint("TOPLEFT", 18, -36)

    -- Target row.
    local tLabel = Text(f, "GameFontNormal")
    tLabel:SetPoint("TOPLEFT", f.current, "BOTTOMLEFT", 0, -12)
    tLabel:SetText(L["Target rating:"])
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(5)
    box:SetSize(60, 20)
    box:SetPoint("LEFT", tLabel, "RIGHT", 10, 0)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() SetTarget(self:GetNumber()) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusLost", function(self) SetTarget(self:GetNumber()) end)
    f.target = box
    local plus = Button(f, 52, "+100", function() SetTarget(Current() + 100) end)
    plus:SetPoint("LEFT", box, "RIGHT", 8, 0)
    local mLabel = Text(f, "GameFontNormal")
    mLabel:SetPoint("LEFT", plus, "RIGHT", 14, 0)
    mLabel:SetText(L["Highest key:"])
    local maxBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    maxBox:SetAutoFocus(false)
    maxBox:SetNumeric(true)
    maxBox:SetMaxLetters(2)
    maxBox:SetSize(30, 20)
    maxBox:SetPoint("LEFT", mLabel, "RIGHT", 8, 0)
    local function SetMax(self)
        local v = self:GetNumber()
        if v >= 2 then settings.planMaxLevel = v end
        self:SetText(tostring(settings.planMaxLevel))
        Refresh()
    end
    maxBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() SetMax(self) end)
    maxBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    maxBox:SetScript("OnEditFocusLost", SetMax)
    f.maxBox = maxBox

    -- Region cutoffs as quick targets.
    f.cutoffs = {}
    local prev
    for i, c in ipairs(CUTOFF_ORDER) do
        local b = Button(f, 112, "", function(self) if self.value then SetTarget(self.value) end end)
        if i == 1 then
            b:SetPoint("TOPLEFT", tLabel, "BOTTOMLEFT", 0, -12)
        else
            b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
        end
        b.key, b.label = c.key, c.text
        f.cutoffs[i] = b
        prev = b
    end

    f.next = Text(f, "GameFontHighlight")
    f.next:SetPoint("TOPLEFT", f.cutoffs[1], "BOTTOMLEFT", 0, -12)
    f.next:SetPoint("RIGHT", f, "RIGHT", -18, 0)

    local planHead = Text(f, "GameFontNormalLarge")
    planHead:SetPoint("TOPLEFT", f.next, "BOTTOMLEFT", 0, -12)
    planHead:SetText(L["Fewest keys to the target"])
    f.plan = Text(f, "GameFontHighlightSmall")
    f.plan:SetPoint("TOPLEFT", planHead, "BOTTOMLEFT", 0, -6)
    f.plan:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    f.plan:SetSpacing(3)

    local dHead = Text(f, "GameFontNormalLarge")
    dHead:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 10 + 8 * LINE_H + 8)
    dHead:SetText(L["Dungeons (click to leave one out)"])
    f.rows = {}
    for i = 1, 8 do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(LINE_H)
        r:SetPoint("TOPLEFT", dHead, "BOTTOMLEFT", 0, -4 - (i - 1) * LINE_H)
        r:SetPoint("RIGHT", f, "RIGHT", -18, 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(LINE_H - 2, LINE_H - 2)
        r.icon:SetPoint("LEFT")
        r.name = Text(r)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.score = Text(r, "GameFontHighlightSmall", "RIGHT")
        r.score:SetPoint("RIGHT", 0, 0)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.07)
        r:SetScript("OnClick", function(self)
            if not self.mapID then return end
            settings.planAvoid[self.mapID] = (not settings.planAvoid[self.mapID]) or nil
            Refresh()
        end)
        r:Hide()
        f.rows[i] = r
    end

    f:SetScript("OnShow", function()
        if C_MythicPlus and C_MythicPlus.RequestMapInfo then pcall(C_MythicPlus.RequestMapInfo) end
        Refresh()
    end)
    window = f
end

local function RunLine(run)
    local d = run.dungeon
    local chest = run.chest > 0 and (" |cff40ff40+" .. run.chest .. "|r") or " |cffff6060" .. L["over time"] .. "|r"
    return ("%s  |cffffd100+%d|r%s   %s %s   |cff80ff80+%d|r"):format(
        d.name, run.level, chest, L["in"], Clock(run.time), math.floor(run.newScore - run.oldScore + 0.5))
end

Refresh = function()
    if not (window and window:IsShown() and settings) then return end
    local current = Current()
    local dungeons = Dungeons()
    local target = tonumber(settings.planTarget) or 0
    if target <= 0 then target = math.floor(current / 100 + 1) * 100 end
    local maxLevel = tonumber(settings.planMaxLevel) or 20
    local avoid = settings.planAvoid

    window.current:SetText((L["Rating now: %s"]):format(Colour(current) .. math.floor(current + 0.5) .. "|r"))
    if not window.target:HasFocus() then window.target:SetText(tostring(target)) end
    if not window.maxBox:HasFocus() then window.maxBox:SetText(tostring(maxLevel)) end

    local region = GetCurrentRegion and tonumber(Plain(GetCurrentRegion())) or nil
    local cut = region and CUTOFFS[region]
    for _, b in ipairs(window.cutoffs) do
        b.value = cut and cut[b.key]
        b:SetText(b.value and (L[b.label] .. ": " .. b.value) or L[b.label])
        b:SetEnabled(b.value ~= nil)
    end

    local best = BestNext(dungeons, avoid, maxLevel)
    if best then
        window.next:SetText((L["Easiest key that raises it: %s +%d (about +%d)"]):format(
            best.dungeon.name, best.level, math.floor(best.gain + 0.5)))
    else
        window.next:SetText(L["No key up to the highest level raises your rating."])
    end

    local status, options = Plan(dungeons, current, target, avoid, maxLevel)
    local lines = {}
    if #dungeons == 0 then
        lines[1] = L["The season's dungeons have not loaded yet."]
    elseif status == "already" then
        lines[1] = "|cff40ff40" .. L["You are already there."] .. "|r"
    elseif status == "all_avoided" then
        lines[1] = L["Every dungeon is left out."]
    elseif status == "unreachable" then
        lines[1] = "|cffff6060" .. L["Out of reach with keys up to the highest level."] .. "|r"
    else
        -- As many options as fit above the dungeon list (about 13 lines).
        for i = 1, math.min(3, #options) do
            local runs = options[i].runs
            if i > 1 and #lines + #runs + 1 > 12 then break end
            lines[#lines + 1] = ("|cffffd100" .. L["Option %d: %d keys"] .. "|r"):format(i, #runs)
            for _, run in ipairs(runs) do lines[#lines + 1] = "   " .. RunLine(run) end
        end
        lines[#lines + 1] = "|cff9d9d9d" .. L["Time is the slowest finish that still gives the score."] .. "|r"
    end
    window.plan:SetText(table.concat(lines, "\n"))

    for i, r in ipairs(window.rows) do
        local d = dungeons[i]
        if d then
            r.mapID = d.mapID
            r.icon:SetTexture(d.icon)
            local out = avoid[d.mapID]
            r.name:SetText(out and ("|cff666666" .. d.name .. "  (" .. L["left out"] .. ")|r") or d.name)
            r.icon:SetDesaturated(out == true)
            local level = d.best > 0 and ("  |cff9d9d9d+" .. d.best .. "|r") or ""
            r.score:SetText(Colour(d.score) .. math.floor(d.score + 0.5) .. "|r" .. level)
            r:Show()
        else
            r.mapID = nil
            r:Hide()
        end
    end
end

-- ── Public ──────────────────────────────────────────────────────────────────

function Planner:Bind(cfg)
    settings = cfg
    if type(settings.planAvoid) ~= "table" then settings.planAvoid = {} end
    if type(settings.planMaxLevel) ~= "number" then settings.planMaxLevel = 20 end
end

function Planner:Toggle()
    if not settings then return end
    Build()
    window:SetShown(not window:IsShown())
end

function Planner:Hide()
    if window then window:Hide() end
end

function Planner:Refresh()
    Refresh()
end
