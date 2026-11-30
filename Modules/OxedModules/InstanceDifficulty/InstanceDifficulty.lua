-- ============================================================================
-- Instance Difficulty (built-in OxedHub module)
-- Standing at a dungeon or raid entrance shows a bar at the top of the screen
-- with every difficulty the instance has, the bosses already killed on each,
-- and the one currently chosen. Click one to switch to it. Hovering a button
-- lists the bosses, alive or defeated.
--
-- On entering an instance, its name, difficulty and lockout show at the top
-- of the screen for a few seconds.
--
-- ⚠ Notes for whoever edits this next:
--   * Entrances come from C_EncounterJournal.GetDungeonEntrancesForMap (the
--     map pins). A few pins sit far from the real door, or are missing until
--     a quest is done; POS_OVERRIDE and EXTRA_PINS fix those by hand.
--   * The difficulty list and boss lists come from the Encounter Journal API,
--     which works on one "selected" instance and difficulty shared with the
--     journal window. Nothing is asked while the journal is open, and the
--     journal's difficulty is put back after every read.
--   * Difficulty 250 (world raid lairs) can only be chosen in the game's own
--     window; its button shows, but clicking it only says so.
--   * Group questions (leader, in a group) are asked through Bool(), which
--     treats a secret answer as "cannot tell". The bar hides in combat.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled      = false,   -- off until the player switches it on
    selector     = true,    -- the bar at entrances
    announce     = true,    -- the banner on entering
    announceTime = 6,       -- seconds the banner stays
    range        = 30,      -- yards from the entrance the bar appears
    scale        = 1,
    y            = -40,     -- offset from the top of the screen
}

local PREFIX = "|cff00ccffOxedHub Instance Difficulty:|r "
local TICK_NEAR, TICK_FAR = 0.5, 2
local WORLD_RAID = 250

-- Difficulties that can be set outside an instance, in the order shown.
local POOL = { 1, 2, 23, 3, 4, 5, 6, 9, 14, 15, 16, WORLD_RAID }
local POOL_ORDER = {}
for i, id in ipairs(POOL) do POOL_ORDER[id] = i end

-- Flexible raid sizes: no "(25)" in front of the name.
local FLEX = { [14] = true, [15] = true, [16] = true, [17] = true, [WORLD_RAID] = true }

-- [journalInstanceID] = { x, y, indoors } where the map pin is off.
-- indoors: true/false limits the entrance to inside or outside; nil either.
local POS_OVERRIDE = {
    [74]   = { 0.38465, 0.80562 },          -- Throne of the Four Winds
    [75]   = { 0.47643, 0.51756 },          -- Baradin Hold
    [184]  = { 0.57381, 0.29142 },          -- End Time
    [187]  = { 0.61534, 0.26397 },          -- Dragon Soul
    [251]  = { 0.26814, 0.35114 },          -- Old Hillsbrad Foothills
    [255]  = { 0.35972, 0.83893 },          -- The Black Morass
    [279]  = { 0.57488, 0.82711 },          -- The Culling of Stratholme
    [285]  = { 0.57287, 0.46811, true },    -- Utgarde Keep
    [286]  = { 0.57252, 0.46620, false },   -- Utgarde Pinnacle
    [726]  = { 0.41068, 0.61744, true },    -- The Arcway
    [750]  = { 0.35528, 0.15325 },          -- The Battle for Mount Hyjal
    [786]  = { 0.44148, 0.59743, true },    -- The Nighthold
    [1200] = { 0.73039, 0.55700 },          -- Vault of the Incarnates
    [1304] = { 0.56979, 0.61049, false },   -- Murder Row
    [1317] = { 0.59800, 0.66200 },          -- The Tidebound Grotto
}

-- [uiMapID] = entrances the map does not pin.
local EXTRA_PINS = {
    [42]   = { { x = 0.46691, y = 0.70226, journalInstanceID = 860 } },   -- Return to Karazhan
    [55]   = { { x = 0.25667, y = 0.50933, journalInstanceID = 63 } },    -- Deadmines
    [1528] = { { x = 0.47607, y = 0.32849, journalInstanceID = 1179 } },  -- The Eternal Palace
    [2512] = { { x = 0.59800, y = 0.66200, journalInstanceID = 1317 } },  -- The Tidebound Grotto
}

-- Maps whose pin points at an entrance that is really on another map.
local IGNORED_MAP = { [52] = true }   -- Westfall: the Deadmines door is on 55

local settings
local optionsWindow
local running = false
local watcher = CreateFrame("Frame")
local selector, banner                -- frames, built on first use
local entrancesByMap = {}             -- [uiMapID] = list, or false for none
local current                         -- the instance the bar shows
local bannerKey                       -- instance + difficulty last announced

-- ── Small helpers ───────────────────────────────────────────────────────────

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- true / false, or nil when the answer is secret or the call fails.
local function Bool(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    local okTest, result = pcall(function() if v then return true end return false end)
    if not okTest then return nil end
    return result
end

local function InInstance()
    return Bool(IsInInstance) == true
end

local function JournalOpen()
    return EncounterJournal and EncounterJournal.IsShown and EncounterJournal:IsShown()
end

-- Runs fn against the Encounter Journal API and puts the journal's own
-- difficulty back afterwards. nil when the journal is open.
local function WithJournal(fn)
    if JournalOpen() or not EJ_SelectInstance then return nil end
    local oldDifficulty = EJ_GetDifficulty and Plain(EJ_GetDifficulty())
    local ok, result = pcall(fn)
    if oldDifficulty and EJ_SetDifficulty then pcall(EJ_SetDifficulty, oldDifficulty) end
    if ok then return result end
    return nil
end

local function DifficultyLabel(id)
    local name, maxPlayers
    if GetDifficultyInfo then
        local info = { pcall(GetDifficultyInfo, id) }
        if info[1] then name, maxPlayers = Plain(info[2]), Plain(info[11]) end
    end
    name = name or ("#" .. id)
    if not FLEX[id] and type(maxPlayers) == "number" and maxPlayers > 0 then
        return ("(%d) %s"):format(maxPlayers, name)
    end
    return name
end

local function IsLegacy(id)
    return IsLegacyDifficulty and Bool(IsLegacyDifficulty, id) == true
end

local function EncounterDone(mapID, encounterID, difficultyID)
    if not (C_RaidLocks and C_RaidLocks.IsEncounterComplete) then return false end
    if not (mapID and encounterID and difficultyID) then return false end
    return Bool(C_RaidLocks.IsEncounterComplete, mapID, encounterID, difficultyID) == true
end

-- The bosses of the selected journal instance on one difficulty.
local function ReadBosses(journalInstanceID, difficultyID)
    if EJ_SetDifficulty then EJ_SetDifficulty(difficultyID) end
    local bosses = {}
    local i = 1
    while true do
        local name, _, encounterID, _, _, _, dungeonEncounterID = EJ_GetEncounterInfoByIndex(i, journalInstanceID)
        if not encounterID then break end
        bosses[i] = { name = name, encounterID = Plain(dungeonEncounterID) }
        i = i + 1
        if i > 40 then break end
    end
    return bosses
end

-- Name, raid or not, game map, and { {id, label, legacy, bosses} } for an
-- instance, or nil when it has nothing to choose.
local function ReadInstance(journalInstanceID)
    return WithJournal(function()
        EJ_SelectInstance(journalInstanceID)
        local name, _, _, _, _, _, _, _, _, mapID, _, isRaid = EJ_GetInstanceInfo(journalInstanceID)
        local valid = function(id) return Bool(EJ_IsValidInstanceDifficulty, id) == true end
        local hasOwn = function(id)
            return C_EncounterJournal.InstanceHasDifficultyID
                and Bool(C_EncounterJournal.InstanceHasDifficultyID, id) == true
        end
        local baseOf = C_EncounterJournal.GetBaseDifficultyID

        -- A difficulty that replaces a base one (Mythic for a base Mythic,
        -- say) shows instead of the base, and only if the instance has it.
        local chosen, skip = {}, {}
        for _, id in ipairs(POOL) do
            if valid(id) and baseOf then
                local ok, base = pcall(baseOf, id)
                base = ok and Plain(base)
                if base and base ~= id and valid(base) then
                    skip[id] = true
                    if hasOwn(id) then
                        chosen[id] = true
                        skip[base] = true
                    end
                end
            end
        end
        for _, id in ipairs(POOL) do
            if valid(id) and not skip[id] then chosen[id] = true end
        end

        local list = {}
        for id in pairs(chosen) do list[#list + 1] = id end
        if #list == 0 then return nil end
        table.sort(list, function(a, b) return POOL_ORDER[a] < POOL_ORDER[b] end)

        local info = {
            journalInstanceID = journalInstanceID,
            name = Plain(name) or "",
            mapID = Plain(mapID),
            isRaid = Plain(isRaid) and true or false,
            difficulties = {},
        }
        for i, id in ipairs(list) do
            local legacy = IsLegacy(id)
            if legacy then info.isLegacyRaid = true end
            info.difficulties[i] = {
                id = id,
                label = DifficultyLabel(id),
                legacy = legacy,
                bosses = ReadBosses(journalInstanceID, id),
            }
        end
        return info
    end)
end

local function CountDone(info, d)
    local done = 0
    for _, boss in ipairs(d.bosses) do
        if EncounterDone(info.mapID, boss.encounterID, d.id) then done = done + 1 end
    end
    return done, #d.bosses
end

-- ── Choosing a difficulty ───────────────────────────────────────────────────

-- nil when it can be changed, else the reason it cannot.
local function CannotChange()
    if InInstance() then return L["Leave the instance to change its difficulty."] end
    local instanceGroup = LE_PARTY_CATEGORY_INSTANCE or 2
    if Bool(IsInGroup, instanceGroup) then return L["Not while in a group finder group."] end
    local inGroup = Bool(IsInGroup)
    if inGroup == nil then return L["Cannot tell who leads the group right now."] end
    if inGroup then
        local leader = Bool(UnitIsGroupLeader, "player")
        if leader == nil then return L["Cannot tell who leads the group right now."] end
        if not leader then return L["Only the group leader can change the difficulty."] end
    end
    return nil
end

-- The difficulty now chosen for this kind of instance, or nil when the game
-- does not say (a party member looking at a raid: the leader's choice wins).
local function ChosenDifficulty(info)
    if info.isRaid then
        if Bool(IsInGroup) and not Bool(IsInRaid) and not Bool(UnitIsGroupLeader, "player") then
            return nil
        end
        if info.isLegacyRaid then
            return GetLegacyRaidDifficultyID and Plain(GetLegacyRaidDifficultyID())
        end
        return GetRaidDifficultyID and Plain(GetRaidDifficultyID())
    end
    return GetDungeonDifficultyID and Plain(GetDungeonDifficultyID())
end

local function Choose(info, d)
    if d.id == WORLD_RAID then
        UIErrorsFrame:AddMessage(L["This difficulty can only be chosen in the game's own window at the entrance."], 1, 0.82, 0)
        return
    end
    local reason = CannotChange()
    if reason then
        UIErrorsFrame:AddMessage(reason, 1, 0.2, 0.2)
        return
    end
    if info.isRaid then
        if d.legacy then
            SetLegacyRaidDifficultyID(d.id)
        else
            SetRaidDifficultyID(d.id)
        end
    else
        SetDungeonDifficultyID(d.id)
    end
end

-- ── The bar at the entrance ─────────────────────────────────────────────────
-- A dark OxedHub panel: the instance name beside a cyan accent, then one tile
-- per difficulty. Each tile has a coloured strip on top (green Normal, blue
-- Heroic, purple Mythic...), its name, a kill count, and a row of segments,
-- one per boss, lit red for every boss already killed on it.

local TILE_H, GAP, PAD, MIN_W = 44, 6, 10, 112
local HEADER_H = 30
local SEG_H, SEG_GAP = 4, 2
local ACCENT = { 0, 0.8, 1 }
local KILLED = { 0.95, 0.32, 0.32 }

local GREEN, BLUE, PURPLE = { 0.35, 0.85, 0.45 }, { 0.30, 0.62, 1 }, { 0.72, 0.42, 1 }
local DIFF_COLOUR = {
    [1] = GREEN, [3] = GREEN, [4] = GREEN, [14] = GREEN,
    [2] = BLUE,  [5] = BLUE,  [6] = BLUE,  [15] = BLUE,
    [23] = PURPLE, [16] = PURPLE,
    [9] = { 0.85, 0.65, 0.35 },
    [WORLD_RAID] = { 1, 0.55, 0.2 },
}

local function ColourOf(id)
    return DIFF_COLOUR[id] or ACCENT
end

-- Four 1px edges around a frame.
local function Edges(frame, layer)
    local edges = {}
    for i, point in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local e = frame:CreateTexture(nil, layer or "BORDER")
        if i <= 2 then
            e:SetHeight(1)
            e:SetPoint(point .. "LEFT", frame, point .. "LEFT", 0, 0)
            e:SetPoint(point .. "RIGHT", frame, point .. "RIGHT", 0, 0)
        else
            e:SetWidth(1)
            e:SetPoint("TOP" .. point, frame, "TOP" .. point, 0, 0)
            e:SetPoint("BOTTOM" .. point, frame, "BOTTOM" .. point, 0, 0)
        end
        edges[i] = e
    end
    return edges
end

local function ColourEdges(edges, r, g, b, a)
    for _, e in ipairs(edges) do e:SetColorTexture(r, g, b, a) end
end

local function ShowBossTooltip(button)
    local info, d = current, button.difficulty
    if not (info and d) then return end
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOP", button, "BOTTOM", 0, -6)
    local c = ColourOf(d.id)
    GameTooltip:AddDoubleLine(info.name, d.label, 1, 1, 1, c[1], c[2], c[3])
    GameTooltip:AddLine(" ")
    local alive, dead = BOSS_ALIVE or "Available", BOSS_DEAD or "Defeated"
    for _, boss in ipairs(d.bosses) do
        if EncounterDone(info.mapID, boss.encounterID, d.id) then
            GameTooltip:AddDoubleLine(boss.name or "?", dead, 0.6, 0.6, 0.6, KILLED[1], KILLED[2], KILLED[3])
        else
            GameTooltip:AddDoubleLine(boss.name or "?", alive, 1, 1, 1, 0.2, 1, 0.2)
        end
    end
    if d.id == WORLD_RAID then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["This difficulty can only be chosen in the game's own window at the entrance."], 0.6, 0.6, 0.6, true)
    else
        local reason = CannotChange()
        if reason then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(reason, 1, 0.2, 0.2, true)
        end
    end
    GameTooltip:Show()
end

local function CreateDifficultyButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(TILE_H)

    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetAllPoints()
    b.edges = Edges(b, "BORDER")

    b.strip = b:CreateTexture(nil, "ARTWORK")
    b.strip:SetHeight(2)
    b.strip:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.strip:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)

    b.hover = b:CreateTexture(nil, "HIGHLIGHT")
    b.hover:SetAllPoints()
    b.hover:SetColorTexture(1, 1, 1, 0.06)

    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetPoint("TOPLEFT", b, "TOPLEFT", 8, -10)
    b.text:SetJustifyH("LEFT")

    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.count:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -11)
    b.count:SetJustifyH("RIGHT")

    b.segments = {}

    b:SetScript("OnEnter", ShowBossTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        if current and self.difficulty then
            Choose(current, self.difficulty)
            C_Timer.After(0.3, function()
                if selector and selector:IsShown() then selector:Refresh() end
            end)
        end
    end)
    return b
end

-- One segment per boss along the bottom of the tile.
local function LayoutSegments(b, width, n)
    for _, s in ipairs(b.segments) do s:Hide() end
    if n <= 0 then return end
    local inner = width - 16
    local segW = math.max(1, (inner - (n - 1) * SEG_GAP) / n)
    for i = 1, n do
        local s = b.segments[i]
        if not s then
            s = b:CreateTexture(nil, "ARTWORK")
            s:SetHeight(SEG_H)
            b.segments[i] = s
        end
        s:ClearAllPoints()
        s:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8 + (i - 1) * (segW + SEG_GAP), 8)
        s:SetWidth(segW)
        s:Show()
    end
end

local function PaintTile(b, d, chosen, killed, done, total)
    local c = ColourOf(d.id)
    local cleared = total > 0 and done >= total

    if chosen then
        b.fill:SetColorTexture(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 0.85)
        ColourEdges(b.edges, c[1], c[2], c[3], 0.95)
        b.strip:SetColorTexture(c[1], c[2], c[3], 1)
        b.text:SetTextColor(1, 1, 1)
    else
        b.fill:SetColorTexture(1, 1, 1, 0.035)
        ColourEdges(b.edges, 1, 1, 1, 0.10)
        b.strip:SetColorTexture(c[1], c[2], c[3], cleared and 0.2 or 0.45)
        if cleared then
            b.text:SetTextColor(0.5, 0.5, 0.5)
        else
            b.text:SetTextColor(0.85, 0.85, 0.85)
        end
    end
    b.text:SetText(d.label)

    if total > 0 then
        if done > 0 then
            b.count:SetText(("|cffff6060%d|r|cff808080/%d|r"):format(done, total))
        else
            b.count:SetText(("|cff808080%d/%d|r"):format(done, total))
        end
    else
        b.count:SetText("")
    end

    for i, s in ipairs(b.segments) do
        if s:IsShown() then
            if killed[i] then
                s:SetColorTexture(KILLED[1], KILLED[2], KILLED[3], 0.95)
            elseif chosen then
                s:SetColorTexture(c[1], c[2], c[3], 0.45)
            else
                s:SetColorTexture(1, 1, 1, 0.12)
            end
        end
    end
end

local function BuildSelector()
    if selector then return end
    selector = CreateFrame("Frame", "OxedHubInstanceDifficulty", UIParent)
    selector:SetFrameStrata("MEDIUM")
    selector:SetSize(300, HEADER_H + TILE_H + PAD)
    selector:Hide()

    -- The background sits on a child, so the signature sweep leaves this
    -- small bar alone.
    local panel = CreateFrame("Frame", nil, selector)
    panel:SetAllPoints()
    selector.panel = panel
    local fill = panel:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.04, 0.045, 0.06, 0.88)
    ColourEdges(Edges(panel, "BORDER"), 1, 1, 1, 0.12)

    local accent = panel:CreateTexture(nil, "ARTWORK")
    accent:SetSize(3, 14)
    accent:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -9)
    accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)

    selector.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    selector.title:SetPoint("LEFT", accent, "RIGHT", 7, 0)
    selector.title:SetTextColor(1, 1, 1)
    selector.title:SetJustifyH("LEFT")

    selector.kind = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    selector.kind:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -11)
    selector.kind:SetJustifyH("RIGHT")

    local rule = panel:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(HEADER_H - 2))
    rule:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -(HEADER_H - 2))
    rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)

    selector.buttons = {}

    function selector:Place()
        self:ClearAllPoints()
        self:SetPoint("TOP", UIParent, "TOP", 0, tonumber(settings.y) or -40)
        self:SetScale(tonumber(settings.scale) or 1)
    end

    -- Lays the tiles out for the instance in `current`.
    function selector:Layout()
        local info = current
        for _, b in ipairs(self.buttons) do b:Hide() b.difficulty = nil end
        self.title:SetText(info.name)
        self.kind:SetText(info.isRaid and (RAID or "Raid") or (LFG_TYPE_DUNGEON or "Dungeon"))
        local width = MIN_W
        for i, d in ipairs(info.difficulties) do
            local b = self.buttons[i]
            if not b then
                b = CreateDifficultyButton(self.panel)
                self.buttons[i] = b
            end
            b.difficulty = d
            b.text:SetText(d.label)
            b.count:SetText("00/00")
            width = math.max(width, math.ceil(b.text:GetStringWidth() + b.count:GetStringWidth()) + 30)
            b:Show()
        end
        local n = #info.difficulties
        local rowWidth = 2 * PAD + n * width + (n - 1) * GAP
        local headWidth = 2 * PAD + 10 + math.ceil(self.title:GetStringWidth() + self.kind:GetStringWidth()) + 24
        local total = math.max(rowWidth, headWidth)
        self:SetWidth(total)
        self:SetHeight(HEADER_H + TILE_H + PAD)
        -- A wide name: spread the tiles to fill the panel.
        if total > rowWidth and n > 0 then
            width = (total - 2 * PAD - (n - 1) * GAP) / n
        end
        for i = 1, n do
            local b = self.buttons[i]
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self.panel, "TOPLEFT", PAD + (i - 1) * (width + GAP), -HEADER_H)
            b:SetWidth(width)
            LayoutSegments(b, width, #info.difficulties[i].bosses)
        end
        self:Refresh()
    end

    -- Progress and the chosen difficulty; no journal reads.
    function selector:Refresh()
        local info = current
        if not info then return end
        local chosen = ChosenDifficulty(info)
        for i, d in ipairs(info.difficulties) do
            local b = self.buttons[i]
            local killed, done = {}, 0
            for k, boss in ipairs(d.bosses) do
                if EncounterDone(info.mapID, boss.encounterID, d.id) then
                    killed[k] = true
                    done = done + 1
                end
            end
            PaintTile(b, d, d.id == chosen, killed, done, #d.bosses)
        end
        if GameTooltip:IsShown() then
            local owner = GameTooltip:GetOwner()
            for _, b in ipairs(self.buttons) do
                if owner == b and b:IsShown() then ShowBossTooltip(b) end
            end
        end
    end

    selector:SetScript("OnEvent", function(self, event)
        if event == "UPDATE_INSTANCE_INFO" or event == "PLAYER_DIFFICULTY_CHANGED"
            or event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
            self:Refresh()
        end
    end)
    selector:SetScript("OnShow", function(self)
        self:RegisterEvent("UPDATE_INSTANCE_INFO")
        self:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("PARTY_LEADER_CHANGED")
        if RequestRaidInfo then RequestRaidInfo() end
    end)
    selector:SetScript("OnHide", function(self)
        self:UnregisterAllEvents()
    end)
end

local function HideSelector()
    if selector and selector:IsShown() then
        GameTooltip:Hide()
        selector:Hide()
    end
end

local function ShowSelector(journalInstanceID)
    if not current or current.journalInstanceID ~= journalInstanceID then
        local info = ReadInstance(journalInstanceID)
        if not info then
            -- The journal is open, or nothing to choose: try again next tick
            -- only in the first case.
            if not JournalOpen() then current = { journalInstanceID = journalInstanceID, empty = true } end
            HideSelector()
            return
        end
        current = info
        BuildSelector()
        selector:Place()
        selector:Layout()
    end
    if current.empty then return end
    if not selector:IsShown() then
        selector:Place()
        selector:Show()
        selector:Refresh()
    end
end

-- ── Where the player is ─────────────────────────────────────────────────────

local function Entrances(uiMapID)
    local cached = entrancesByMap[uiMapID]
    if cached ~= nil then return cached end
    local list = {}
    if not IGNORED_MAP[uiMapID] and C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap then
        local ok, pins = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, uiMapID)
        if ok and type(pins) == "table" then
            for _, pin in ipairs(pins) do
                local id = Plain(pin.journalInstanceID)
                if id and pin.position then
                    local fix = POS_OVERRIDE[id]
                    list[#list + 1] = {
                        x = fix and fix[1] or Plain(pin.position.x),
                        y = fix and fix[2] or Plain(pin.position.y),
                        indoors = fix and fix[3],
                        journalInstanceID = id,
                    }
                end
            end
        end
    end
    for _, extra in ipairs(EXTRA_PINS[uiMapID] or {}) do
        list[#list + 1] = extra
    end
    -- Drop any whose position did not read plain.
    for i = #list, 1, -1 do
        if type(list[i].x) ~= "number" or type(list[i].y) ~= "number" then table.remove(list, i) end
    end
    entrancesByMap[uiMapID] = #list > 0 and list or false
    return entrancesByMap[uiMapID]
end

-- The journal instance whose entrance is within range, or nil; and whether
-- any entrance is on this map at all (to slow the polling when not).
local function NearbyEntrance()
    local uiMapID = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    if not uiMapID then return nil, false end
    local list = Entrances(uiMapID)
    if not list then return nil, false end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, uiMapID, "player")
    if not ok or not pos then return nil, true end
    local px, py = Plain(pos.x), Plain(pos.y)
    if type(px) ~= "number" or type(py) ~= "number" then return nil, true end
    local okSize, w, h = pcall(C_Map.GetMapWorldSize, uiMapID)
    w, h = okSize and Plain(w), okSize and Plain(h)
    if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil, true end

    local range = tonumber(settings.range) or 30
    local best, bestDistance = nil, range * range
    local indoors
    for _, e in ipairs(list) do
        local dx, dy = (px - e.x) * w, (py - e.y) * h
        local d = dx * dx + dy * dy
        if d < bestDistance then
            if e.indoors ~= nil and indoors == nil then indoors = Bool(IsIndoors) end
            if e.indoors == nil or indoors == nil or e.indoors == indoors then
                best, bestDistance = e.journalInstanceID, d
            end
        end
    end
    return best, true
end

local since, wait = 0, 0
local function OnUpdate(_, elapsed)
    since = since + elapsed
    if since < wait then return end
    since = 0
    if not settings.selector or InInstance() or InCombatLockdown() then
        HideSelector()
        wait = TICK_FAR
        return
    end
    local journalInstanceID, anyHere = NearbyEntrance()
    wait = anyHere and TICK_NEAR or TICK_FAR
    if journalInstanceID then
        ShowSelector(journalInstanceID)
    else
        HideSelector()
    end
end

-- ── The banner on entering ──────────────────────────────────────────────────

local FADE_IN, FADE_OUT = 0.3, 1

local function BuildBanner()
    if banner then return end
    banner = CreateFrame("Frame", "OxedHubInstanceDifficultyBanner", UIParent)
    banner:SetFrameStrata("HIGH")
    banner:SetSize(400, 50)
    banner:Hide()
    -- Everything that fades sits on this child, not on the frame itself.
    local body = CreateFrame("Frame", nil, banner)
    body:SetAllPoints()
    banner.body = body
    banner.name = body:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    banner.name:SetPoint("TOP", body, "TOP", 0, 0)
    banner.line = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    banner.line:SetPoint("TOP", banner.name, "BOTTOM", 0, -4)
    banner.lock = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    banner.lock:SetPoint("TOP", banner.line, "BOTTOM", 0, -3)
    banner.lock:SetTextColor(0.75, 0.75, 0.75)

    banner:SetScript("OnUpdate", function(self)
        local t = GetTime() - (self.shownAt or 0)
        local hold = tonumber(settings.announceTime) or 6
        local alpha
        if t < FADE_IN then
            alpha = t / FADE_IN
        elseif t < FADE_IN + hold then
            alpha = 1
        elseif t < FADE_IN + hold + FADE_OUT then
            alpha = 1 - (t - FADE_IN - hold) / FADE_OUT
        else
            self:Hide()
            return
        end
        self.body:SetAlpha(alpha)
    end)
end

-- The lockout line for this instance and difficulty, from the saved list.
local function SavedLine(instanceID, difficultyID)
    if not (GetNumSavedInstances and GetSavedInstanceInfo) then return nil end
    for i = 1, (Plain(GetNumSavedInstances()) or 0) do
        local _, _, reset, savedDifficulty, locked, _, _, _, _, _, numEncounters, progress, _, savedInstance
            = GetSavedInstanceInfo(i)
        if Plain(savedInstance) == instanceID and Plain(savedDifficulty) == difficultyID then
            if Plain(locked) and type(Plain(reset)) == "number" then
                local text = (L["Saved: %d/%d bosses, resets in %s"]):format(
                    Plain(progress) or 0, Plain(numEncounters) or 0, SecondsToTime(reset, true))
                return text, Plain(progress), Plain(numEncounters)
            end
        end
    end
    return nil
end

local function Announce()
    if not (settings.announce and running) then return end
    local info = { pcall(GetInstanceInfo) }
    if not info[1] then return end
    local name, instanceType, difficultyID, difficultyName = info[2], Plain(info[3]), Plain(info[4]), info[5]
    local instanceID = Plain(info[9])
    if instanceType ~= "party" and instanceType ~= "raid" then
        bannerKey = nil
        return
    end
    if not (difficultyID and instanceID) then return end
    local key = instanceID .. ":" .. difficultyID
    if key == bannerKey then return end
    bannerKey = key

    BuildBanner()
    banner.name:SetText(name)

    local lockText, done, total = SavedLine(instanceID, difficultyID)
    if not total then
        -- Not saved yet: count the bosses from the journal.
        local journalID = C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap
            and Plain(C_EncounterJournal.GetInstanceForGameMap(instanceID))
        if journalID then
            local bosses = WithJournal(function()
                EJ_SelectInstance(journalID)
                return ReadBosses(journalID, difficultyID)
            end)
            if bosses and #bosses > 0 then
                done, total = 0, #bosses
                for _, boss in ipairs(bosses) do
                    if EncounterDone(instanceID, boss.encounterID, difficultyID) then done = done + 1 end
                end
            end
        end
    end

    local label = DifficultyLabel(difficultyID)
    if total and total > 0 then
        banner.line:SetText(("|cffffd100%s|r  (%d/%d)"):format(label, done or 0, total))
    else
        banner.line:SetText(("|cffffd100%s|r"):format(label))
    end
    banner.lock:SetText(lockText or L["Not saved to this instance."])

    banner:ClearAllPoints()
    banner:SetPoint("TOP", UIParent, "TOP", 0, tonumber(settings.y) or -40)
    banner:SetScale(tonumber(settings.scale) or 1)
    banner.body:SetAlpha(0)
    banner.shownAt = GetTime()
    banner:Show()
end

-- ── Events, start and stop ──────────────────────────────────────────────────

watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" or event == "LOADING_SCREEN_DISABLED" then
        current = nil
        HideSelector()
        if not InInstance() then
            bannerKey = nil
        else
            if RequestRaidInfo then RequestRaidInfo() end
            -- The saved list arrives a moment later.
            C_Timer.After(1.5, Announce)
        end
    elseif event == "UPDATE_INSTANCE_INFO" then
        -- A lockout that appeared or changed: rebuild the bar's lists next time.
        if current and current.empty then current = nil end
    end
end)

local function Start()
    if running then return end
    running = true
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:RegisterEvent("LOADING_SCREEN_DISABLED")
    watcher:RegisterEvent("UPDATE_INSTANCE_INFO")
    since, wait = 0, 0
    watcher:SetScript("OnUpdate", OnUpdate)
    if InInstance() then C_Timer.After(1, Announce) end
end

local function Stop()
    running = false
    watcher:UnregisterAllEvents()
    watcher:SetScript("OnUpdate", nil)
    HideSelector()
    if banner then banner:Hide() end
    current = nil
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Instance Difficulty", 460, 470)
        optionsWindow = w
        w:AddCheckbox(settings, "selector", "Difficulty bar at dungeon and raid entrances")
        w:AddCheckbox(settings, "announce", "Show the difficulty and lockout on entering")
        w:AddSlider(settings, "announceTime", "Seconds the banner stays", 2, 20, 1, "%s: %d")
        w:AddSlider(settings, "range", "Distance from the entrance, yards", 10, 80, 5, "%s: %d")
        w:AddSlider(settings, "scale", "Size", 0.6, 1.6, 0.05, "%s: %.2f")
        w:AddSlider(settings, "y", "Distance from the top of the screen", -400, 0, 5, "%s: %d")
        local test = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        test:SetSize(160, 22)
        test:SetPoint("TOPLEFT", w, "TOPLEFT", 20, w.cursorY - 4)
        test:SetText(L["Show the banner"])
        test:SetScript("OnClick", function()
            bannerKey = nil
            if InInstance() then
                Announce()
            else
                BuildBanner()
                banner.name:SetText(L["Instance Difficulty"])
                banner.line:SetText(("|cffffd100%s|r  (0/4)"):format(DifficultyLabel(2)))
                banner.lock:SetText(L["Not saved to this instance."])
                banner:ClearAllPoints()
                banner:SetPoint("TOP", UIParent, "TOP", 0, tonumber(settings.y) or -40)
                banner:SetScale(tonumber(settings.scale) or 1)
                banner.body:SetAlpha(0)
                banner.shownAt = GetTime()
                banner:Show()
            end
        end)
        w.cursorY = w.cursorY - 32
        w:AddNote("Walk up to a dungeon or raid entrance and the bar appears at the top of the screen. Click a difficulty to switch to it; only the group leader can. Hover one to see which bosses you have already killed on it. The bar hides in combat and inside instances.")
    end
    optionsWindow:Show()
end

-- ── Login ───────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.instancedifficulty
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.instancedifficulty = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "instancedifficulty",
        name     = "Instance Difficulty",
        version  = "1.0.0",
        added    = 20261128,
        updated  = 20261128,
        author   = "Oxed",
        category = "groups",
        client   = "midnight",
        keywords = { "difficulty", "dungeon", "raid", "heroic", "mythic", "lockout", "entrance", "saved" },
        desc     = "Pick a dungeon or raid's difficulty at its entrance; shows the lockout on entering.",
        icon     = "Interface\\Icons\\INV_Misc_Map02",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg)
            settings = cfg
            Start()
        end,
        OnDisable = function()
            Stop()
        end,
    })
end)
