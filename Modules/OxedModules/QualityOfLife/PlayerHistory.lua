-- ============================================================================
-- Quality of Life: Player History (part of the Quality of Life module)
-- A few lines in a player's tooltip, read live from the game:
--
--   * Player since: the year their account first reached level 10 (the
--     earliest of the old level achievements, which are account-wide).
--   * Mythic+ rating this season and their best timed key.
--   * Raid: the newest Cutting Edge or Ahead of the Curve they have.
--   * Achievement points.
--
-- Rating comes from C_PlayerInfo straight away. The rest needs the game's
-- achievement comparison, which answers only within inspect range: asked once
-- per player every few hours, out of combat, one at a time. Answers are kept
-- per name-realm in settings.phCache, so the next hover shows them at once,
-- wherever the player is.
--
-- Settings live in OxedHubDB.modules.qualityoflife (playerHistory and the ph*
-- keys in DEFAULTS in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop.
--
-- ⚠ Notes for whoever edits this next:
--   * Nothing happens in combat: a unit's name, GUID and "is a player" can be
--     secret there, and the comparison is not worth the risk.
--   * The comparison is one shared slot in the client. Never ask while the
--     achievement or inspect window is open (the player may be comparing),
--     and only clear it after an answer we asked for ourselves.
--   * Achievement dates come back with a two-digit year (8 = 2008).
--   * phCache names players: it must never go into the module's shareTables.
--   * The newest Cutting Edge / Ahead of the Curve are found by name, so the
--     two English prefixes need a translation for other game languages
--     (L["Ahead of the Curve"], L["Cutting Edge"]); without one the raid line
--     simply does not show.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local History = {}
OxedHub.QoLPlayerHistory = History

local settings
local running = false
local events = CreateFrame("Frame")

local SINCE_ACHIEVEMENTS = { 6, 7, 8, 9, 10, 11 }   -- Level 10 ... Level 60
local REFRESH_AFTER = 6 * 3600     -- ask the comparison again after this long
local REQUEST_GAP   = 2            -- seconds between two comparison requests
local REQUEST_WAIT  = 4            -- give up on an answer after this long
local CACHE_MAX     = 3000

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- true, false, or nil when the answer is secret or the call failed.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    if issecretvalue and issecretvalue(value) then return nil end
    return value and true or false
end

local function Cache()
    if type(settings.phCache) ~= "table" then settings.phCache = {} end
    return settings.phCache
end

-- Oldest entries go once the cache passes CACHE_MAX.
local function Prune()
    local cache = Cache()
    local list = {}
    for key, entry in pairs(cache) do
        list[#list + 1] = { key = key, t = type(entry) == "table" and (entry.seen or 0) or 0 }
    end
    if #list <= CACHE_MAX then return end
    table.sort(list, function(a, b) return a.t < b.t end)
    for i = 1, #list - CACHE_MAX do cache[list[i].key] = nil end
end

-- "Name-Realm" for a unit, or nil.
local function KeyFor(unit)
    local ok, name, realm = pcall(UnitName, unit)
    if not ok then return nil end
    name, realm = Plain(name), Plain(realm)
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then return nil end
    if type(realm) ~= "string" or realm == "" then
        realm = GetNormalizedRealmName and Plain(GetNormalizedRealmName()) or nil
    end
    if type(realm) ~= "string" or realm == "" then return name end
    return name .. "-" .. realm:gsub("%s", "")
end

local function Entry(key)
    local cache = Cache()
    local entry = cache[key]
    if type(entry) ~= "table" then
        entry = {}
        cache[key] = entry
    end
    entry.seen = time()
    return entry
end

local function FullYear(year)
    year = tonumber(year)
    if not year then return nil end
    if year < 100 then year = year + 2000 end
    return year
end

-- ── The newest raid achievements ────────────────────────────────────────────
-- Found once by name: the highest-numbered "Ahead of the Curve..." and
-- "Cutting Edge..." in the achievement list. false when none were found.

local raidIDs
local function RaidAchievements()
    if raidIDs ~= nil then return raidIDs end
    raidIDs = false
    if not (OxedHub.IsMainline and GetCategoryList and GetCategoryNumAchievements and GetAchievementInfo) then
        return raidIDs
    end
    local aotc, ce = OxedHub.T("Ahead of the Curve"), OxedHub.T("Cutting Edge")
    local found = {}
    local ok = pcall(function()
        for _, cat in ipairs(GetCategoryList() or {}) do
            local total = GetCategoryNumAchievements(cat, true) or 0
            for i = 1, total do
                local id, name = GetAchievementInfo(cat, i)
                if type(id) == "number" and type(name) == "string" then
                    if name:sub(1, #aotc) == aotc then
                        if not found.aotc or id > found.aotc then found.aotc = id end
                    elseif name:sub(1, #ce) == ce then
                        if not found.ce or id > found.ce then found.ce = id end
                    end
                end
            end
        end
    end)
    if ok and (found.aotc or found.ce) then raidIDs = found end
    return raidIDs
end

local function AchievementName(id)
    local ok, _, name = pcall(GetAchievementInfo, id)
    return ok and Plain(name) or nil
end

-- ── Reading ─────────────────────────────────────────────────────────────────

-- completed, year for an achievement: our own, or the compared player's.
local function OwnInfo(id)
    local ok, _, _, _, completed, _, _, year = pcall(GetAchievementInfo, id)
    if not ok then return nil end
    return Plain(completed) and true or false, FullYear(Plain(year))
end

local function ComparedInfo(id)
    if not GetAchievementComparisonInfo then return nil end
    local ok, completed, _, _, year = pcall(GetAchievementComparisonInfo, id)
    if not ok then return nil end
    return Plain(completed) and true or false, FullYear(Plain(year))
end

-- Fills entry from one of the two readers above.
local function ReadAchievements(entry, info, points)
    local since
    for _, id in ipairs(SINCE_ACHIEVEMENTS) do
        local done, year = info(id)
        if done and year and (not since or year < since) then since = year end
    end
    entry.since = since

    local raid = RaidAchievements()
    entry.raid = nil
    if raid then
        if raid.ce and info(raid.ce) then
            entry.raid = raid.ce
        elseif raid.aotc and info(raid.aotc) then
            entry.raid = raid.aotc
        else
            entry.raid = 0          -- known: neither
        end
    end

    entry.points = type(points) == "number" and points or nil
    entry.ach = time()
end

local function ReadOwn(key)
    local entry = Entry(key)
    if entry.ach and time() - entry.ach < 60 then return end
    local points = GetTotalAchievementPoints and Plain(select(2, pcall(GetTotalAchievementPoints)))
    ReadAchievements(entry, OwnInfo, points)
end

local function ReadMythic(unit, key)
    if not (C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary) then return end
    local ok, summary = pcall(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, unit)
    if not ok or type(Plain(summary)) ~= "table" then return end
    local score = Plain(summary.currentSeasonScore)
    -- No data for a player far away reads as 0: keep what we had then.
    if type(score) ~= "number" or score <= 0 then return end
    local best = 0
    local runs = Plain(summary.runs)
    if type(runs) == "table" then
        for _, run in ipairs(runs) do
            local level = type(run) == "table" and Plain(run.bestRunLevel)
            local timed = type(run) == "table" and Plain(run.finishedSuccess)
            if type(level) == "number" and timed and level > best then best = level end
        end
    end
    local entry = Entry(key)
    entry.score = math.floor(score + 0.5)
    entry.best = best > 0 and best or nil
    entry.mplus = time()
end

-- ── The comparison request ──────────────────────────────────────────────────

local pending          -- { guid, key, at }
local lastRequest = -math.huge

local function WindowsBusy()
    if AchievementFrame and AchievementFrame:IsShown() then return true end
    if InspectFrame and InspectFrame:IsShown() then return true end
    return false
end

local function MaybeRequest(unit, guid, key)
    if not (SetAchievementComparisonUnit and ClearAchievementComparisonUnit) then return end
    if not (settings.phSince or settings.phRaid or settings.phPoints) then return end
    if InCombatLockdown() or WindowsBusy() then return end
    local now = GetTime()
    if pending and now - pending.at < REQUEST_WAIT then return end
    pending = nil
    if now - lastRequest < REQUEST_GAP then return end
    local entry = Cache()[key]
    if type(entry) == "table" and entry.ach and time() - entry.ach < REFRESH_AFTER then return end
    if type(guid) ~= "string" then return end
    if Known(CanInspect, unit) ~= true then return end
    lastRequest = now
    pending = { guid = guid, key = key, at = now }
    if not pcall(SetAchievementComparisonUnit, unit) then pending = nil end
end

-- ── The tooltip ─────────────────────────────────────────────────────────────

local GREY = { 0.6, 0.6, 0.6 }
local LABEL = { 0.5, 0.8, 1 }

local function MythicText(entry)
    local text = tostring(entry.score)
    if C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor then
        local ok, colour = pcall(C_ChallengeMode.GetDungeonScoreRarityColor, entry.score)
        if ok and colour and colour.WrapTextInColorCode then text = colour:WrapTextInColorCode(text) end
    end
    if entry.best then
        text = text .. "  |cffffffff(" .. (L["best +%d"]):format(entry.best) .. ")|r"
    end
    return text
end

local function AddLines(tooltip, entry)
    if type(entry) ~= "table" then return end
    local added = false
    local function Line(label, value, r, g, b)
        if not added and settings.phBlank then tooltip:AddLine(" ") end
        added = true
        tooltip:AddDoubleLine(L[label], value, LABEL[1], LABEL[2], LABEL[3], r or 1, g or 1, b or 1)
    end
    if settings.phSince and entry.since then
        Line("Player since", tostring(entry.since))
    end
    if settings.phMythic and entry.score then
        Line("Mythic+ rating", MythicText(entry))
    end
    if settings.phRaid and entry.raid then
        local raid = RaidAchievements()
        if entry.raid == 0 then
            Line("Raid", L["No Ahead of the Curve yet"], GREY[1], GREY[2], GREY[3])
        else
            local name = AchievementName(entry.raid) or "?"
            if raid and entry.raid == raid.ce then
                Line("Raid", name, 1, 0.5, 0)
            else
                Line("Raid", name, 0.64, 0.21, 0.93)
            end
        end
    end
    if settings.phPoints and entry.points then
        Line("Achievement points", BreakUpLargeNumbers and BreakUpLargeNumbers(entry.points) or tostring(entry.points))
    end
    if added then tooltip:Show() end
end

local function OnUnitTooltip(tooltip)
    if tooltip ~= GameTooltip then return end
    if not (running and settings and settings.playerHistory) then return end
    if InCombatLockdown() then return end
    if settings.phShift and not IsShiftKeyDown() then return end
    local okUnit, _, unit = pcall(tooltip.GetUnit, tooltip)
    unit = okUnit and Plain(unit)
    if type(unit) ~= "string" then return end
    if Known(UnitIsPlayer, unit) ~= true then return end
    local key = KeyFor(unit)
    if not key then return end
    local okGuid, guid = pcall(UnitGUID, unit)
    guid = okGuid and Plain(guid) or nil

    ReadMythic(unit, key)
    if Known(UnitIsUnit, unit, "player") == true then
        ReadOwn(key)
    else
        MaybeRequest(unit, guid, key)
    end
    AddLines(tooltip, Cache()[key])
end

local hooked = false
local function HookTooltip()
    if hooked then return end
    hooked = true
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            pcall(OnUnitTooltip, tooltip)
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tooltip)
            pcall(OnUnitTooltip, tooltip)
        end)
    end
end

-- Redraws the tooltip when it still shows this player (guid nil: anyone).
local function RefreshTooltip(guid)
    if not (GameTooltip and GameTooltip:IsShown()) then return end
    local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
    unit = ok and Plain(unit)
    if type(unit) ~= "string" then return end
    if guid then
        local okGuid, shown = pcall(UnitGUID, unit)
        if not okGuid or Plain(shown) ~= guid then return end
    end
    if GameTooltip.RefreshData then
        pcall(GameTooltip.RefreshData, GameTooltip)
    else
        pcall(GameTooltip.SetUnit, GameTooltip, unit)
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

events:SetScript("OnEvent", function(_, event, ...)
    if not running then return end
    if event == "INSPECT_ACHIEVEMENT_READY" then
        local guid = Plain(...)
        if not pending or guid ~= pending.guid then return end   -- someone else's request
        local key = pending.key
        pending = nil
        local points = GetComparisonAchievementPoints and Plain(select(2, pcall(GetComparisonAchievementPoints)))
        ReadAchievements(Entry(key), ComparedInfo, points)
        pcall(ClearAchievementComparisonUnit)
        C_Timer.After(0, function() RefreshTooltip(guid) end)
    elseif event == "MODIFIER_STATE_CHANGED" then
        local key = ...
        if settings.phShift and (key == "LSHIFT" or key == "RSHIFT") and not InCombatLockdown() then
            RefreshTooltip(nil)
        end
    end
end)

-- ── Start and stop ──────────────────────────────────────────────────────────

function History:Apply()
    events:UnregisterAllEvents()
    pending = nil
    if not (running and settings and settings.playerHistory) then return end
    Cache()
    HookTooltip()
    events:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
    events:RegisterEvent("MODIFIER_STATE_CHANGED")
end

function History:Start(config)
    settings = config
    running = true
    self:Apply()
    C_Timer.After(10, function()
        if not (running and settings) then return end
        pcall(Prune)
        -- Find the raid achievements now, out of combat, rather than on the
        -- first hover: it walks the whole achievement list once.
        if settings.playerHistory and settings.phRaid and not InCombatLockdown() then RaidAchievements() end
    end)
end

function History:Stop()
    running = false
    events:UnregisterAllEvents()
    pending = nil
end

-- How many players are remembered (the options window says so).
function History:Count()
    if not settings or type(settings.phCache) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(settings.phCache) do n = n + 1 end
    return n
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Player History tab of Quality of Life's window.

function History:Build(left, right, config)
    settings = settings or config
    local function Changed() History:Apply() end

    left:Heading("Player History")
    left:AddCheckbox(settings, "playerHistory", "Add a player's history to their tooltip",
        "Read live from the game when you hover a player, and remembered for next time.", Changed)
    left:AddCheckbox(settings, "phShift", "Only while holding Shift")
    left:AddCheckbox(settings, "phBlank", "An empty line above the history")
    left:AddNote("Nothing is added in combat. Achievements are read only when the player is close enough to inspect; after that they show from anywhere.")

    right:Heading("Lines")
    right:AddCheckbox(settings, "phSince", "Player since",
        "The year their account first reached level 10. Achievements from before 2008 all carry 2008.")
    if C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary then
        right:AddCheckbox(settings, "phMythic", "Mythic+ rating and best timed key",
            "This season's rating. The game sends it for players near you.")
    end
    if OxedHub.IsMainline then
        right:AddCheckbox(settings, "phRaid", "Newest Cutting Edge or Ahead of the Curve",
            "Whether they have the newest raid's Cutting Edge (orange) or Ahead of the Curve (purple).")
    end
    right:AddCheckbox(settings, "phPoints", "Achievement points")

    local clear = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
    clear:SetSize(180, 22)
    clear:SetPoint("TOPLEFT", right, "TOPLEFT", 22, right.cursorY - 6)
    clear:SetText(L["Forget remembered players"])
    clear:SetScript("OnClick", function()
        if settings then settings.phCache = {} end
        print("|cff00ccffOxedHub:|r " .. L["Player History: remembered players forgotten."])
    end)
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(clear) end
    right.cursorY = right.cursorY - 34

    right:AddModuleLinks("Related modules", { "mouseoverinfo", "unitframes" })
    right:AddNote("Mouseover Info shows a panel for the unit under the mouse; Unit Frames can show party ratings.")
end

function History:ShowOptions()
    if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("history") end
end
