-- ============================================================================
-- This Week (built-in OxedHub module, main game)
-- One window for the week: Great Vault, delves, keys and crests, factions,
-- weekly tasks and raid lockouts, for this character and, as each one last
-- logged out, for the others. /oxweek
--
-- Nothing here keeps its own copy of what another module knows:
--   * vault slots and the keystone  MythicLooter's This Week tab (week_tab.lua)
--   * renown and paragon            OxedHub.ReputationStanding (Reputations)
--   * caches, special assignments   OxedHub.GoldWQWeek (Gold World Quests)
-- All three answer with their module switched off, except the caches, which
-- Gold World Quests only counts while it is on.
--
-- ⚠ Notes for whoever edits this next:
--   * Everything is read out of combat only; in a fight the window shows what
--     was read last. Any figure can be a secret, so each goes through Num or
--     Str first.
--   * The window draws a snapshot (settings.chars), never the game directly:
--     that is what makes the other characters look the same. A snapshot from
--     before the weekly reset keeps only its factions.
--   * One section failing leaves that section as it was and the rest fine.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local PREFIX = "|cff00ccffOxedHub This Week:|r "
local ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"

local DEFAULTS = {
    enabled       = false,  -- off until the player switches it on
    minimapButton = true,
    showVault     = true,
    showDelves    = true,
    showKeys      = true,
    showFactions  = true,
    showTasks     = true,
    showRaids     = true,
    -- "chars" is a table and is built in BindSettings.
}

-- Currencies worth a line each week, shown once the character has met them.
local CURRENCIES = {
    3028,   -- Restored Coffer Key
    3310,   -- Coffer Key Shards
    2803,   -- Undercoin
}

-- Each season's upgrade crests, oldest season first; the newest season the
-- character has met is the one shown. A new season needs a new line here.
local CRESTS = {
    { 3383, 3341, 3343, 3345, 3347 },   -- Dawncrests
    { 3442, 3443, 3444, 3445, 3446 },   -- Mistcrests
    { 3596, 3604, 3598, 3600, 3602 },   -- Prismcrests
}

local WEEK = 7 * 86400
local FORGET_AFTER = 60 * 86400     -- characters not seen for this long go

local settings
local running = false
local window, optionsWindow, minimapIcon
local viewKey                       -- another character's key, or nil for this one
local events = CreateFrame("Frame")
local Draw, ShowOptions, MinimapIcon   -- forward declared

-- ── Helpers ─────────────────────────────────────────────────────────────────

local function Plain(v)
    if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

local function Num(v)
    v = Plain(v)
    return type(v) == "number" and v or nil
end

local function Str(v)
    v = Plain(v)
    return type(v) == "string" and v ~= "" and v or nil
end

-- The first results of a function that may be missing or may throw.
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local res = { pcall(fn, ...) }
    if not res[1] then return nil end
    return unpack(res, 2, 14)
end

local function CharKey()
    local name = Str(Ask(UnitName, "player")) or "?"
    local realm = Str(Ask(GetRealmName)) or ""
    return name .. "-" .. realm
end

local function Duration(seconds)
    if not seconds or seconds <= 0 then return "" end
    return SecondsToTime and SecondsToTime(seconds, true) or ("%dh"):format(math.ceil(seconds / 3600))
end

-- ── The sections ────────────────────────────────────────────────────────────
-- Each reads one part of the week into a list of rows:
--   { l = left text, r = right text, c = colour name for the right text,
--     cells = { { text, share 0-1 }, ... },   the vault's three slots
--     map, x, y }                             a click sets a map pin

local function ReadVault()
    local tab = OxedHub.MythicLooter and OxedHub.MythicLooter.WeekTab
    if not (tab and tab.VaultSlots) then return nil end
    local rows = {}
    if Plain(Ask(C_WeeklyRewards and C_WeeklyRewards.HasAvailableRewards)) == true then
        rows[1] = { l = L["Rewards are waiting in your vault."], c = "good", waiting = true }
    end
    local found = false
    for _, def in ipairs({ { "Raid", RAID or L["Raid"] }, { "Activities", DUNGEONS or L["Dungeons"] },
        { "World", WORLD or L["World"] } }) do
        local slots = tab.VaultSlots(def[1])
        if slots then
            found = true
            local cells = {}
            for i = 1, math.min(3, #slots) do
                local slot = slots[i]
                if slot.threshold > 0 and slot.progress >= slot.threshold then
                    local ilvl = tab.SlotItemLevel(def[1], slot)
                    local what = tab.SlotWhat(def[1], slot)
                    local text = ilvl and (L["item level %d"]):format(ilvl) or what
                    cells[i] = { text ~= "" and text or L["Unlocked"], 1 }
                else
                    cells[i] = { ("%d / %d"):format(slot.progress, slot.threshold),
                        slot.threshold > 0 and slot.progress / slot.threshold or 0 }
                end
            end
            rows[#rows + 1] = { l = def[2], cells = cells }
        end
    end
    -- Nothing at all is the server not having answered yet.
    if not found then return nil end
    return rows
end

local function StandingRow(id, name)
    local e = OxedHub.ReputationStanding and OxedHub.ReputationStanding(id)
    if not e then return nil end
    local row = { l = name, r = e.l }
    if e.p then
        row.r, row.c = L["a cache is waiting"], "good"
    elseif e.done then
        row.c = "dull"
    elseif e.c and e.m and e.m > 1 then
        row.r = ("%s   %d / %d"):format(e.l, e.c, e.m)
    end
    return row
end

local function JourneyFaction()
    return Num(Ask(C_DelvesUI and C_DelvesUI.GetDelvesFactionForSeason))
end

local function ReadDelves()
    local rows = {}
    local id = JourneyFaction()
    if id and id > 0 then rows[1] = StandingRow(id, L["Delver's Journey"]) end

    if C_AreaPoiInfo and C_AreaPoiInfo.GetDelvesForMap then
        local seen, any = {}, false
        for _, zone in ipairs(OxedHub.GoldWQData and OxedHub.GoldWQData.ZONES or {}) do
            local mapID = zone[1]
            local list = Ask(C_AreaPoiInfo.GetDelvesForMap, mapID)
            for _, poiID in ipairs(type(list) == "table" and list or {}) do
                local info = Ask(C_AreaPoiInfo.GetAreaPOIInfo, mapID, poiID)
                local name = type(info) == "table" and Str(info.name)
                if name and not seen[name] then
                    any = true
                    local atlas = Str(info.atlasName)
                    if atlas and atlas:lower():find("bountiful", 1, true) then
                        seen[name] = true
                        local mapInfo = Ask(C_Map and C_Map.GetMapInfo, mapID)
                        rows[#rows + 1] = {
                            l = (L["Bountiful: %s"]):format(name), r = mapInfo and Str(mapInfo.name) or "",
                            map = mapID, x = info.position and Num(info.position.x), y = info.position and Num(info.position.y),
                        }
                    end
                end
            end
        end
        if any and not next(seen) then rows[#rows + 1] = { l = L["No bountiful delve left today."], c = "dull" } end
    end
    return rows
end

local function Currency(id)
    local info = Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, id)
    if type(info) ~= "table" or not Str(info.name) then return nil end
    local have = Num(info.quantity) or 0
    if have == 0 and Plain(info.discovered) ~= true then return nil end
    local row = { l = Str(info.name), r = BreakUpLargeNumbers and BreakUpLargeNumbers(have) or tostring(have) }
    local weekly, cap = Num(info.maxWeeklyQuantity) or 0, Num(info.maxQuantity) or 0
    local got
    if weekly > 0 then
        got, cap = Num(info.quantityEarnedThisWeek) or 0, weekly
        row.r = row.r .. "   " .. (L["this week %d / %d"]):format(got, cap)
    elseif cap > 0 and Plain(info.useTotalEarnedForMaxQty) == true then
        got = Num(info.totalEarned) or 0
        row.r = row.r .. "   " .. (L["earned %d / %d"]):format(got, cap)
    end
    if got and got >= cap then row.c = "good" end
    return row
end

local function ReadKeys()
    local rows = {}
    local tab = OxedHub.MythicLooter and OxedHub.MythicLooter.WeekTab
    local key = tab and tab.OwnKeystone and Ask(tab.OwnKeystone)
    if key then rows[1] = { l = L["Your keystone"], r = ("%s +%d"):format(Str(key.name) or "Mythic+", key.level) } end
    for _, id in ipairs(CURRENCIES) do rows[#rows + 1] = Currency(id) end
    for season = #CRESTS, 1, -1 do
        local found = false
        for _, id in ipairs(CRESTS[season]) do
            local row = Currency(id)
            if row then
                found = true
                rows[#rows + 1] = row
            end
        end
        if found then break end
    end
    return rows
end

local function ReadFactions()
    local ids = Ask(C_MajorFactions and C_MajorFactions.GetMajorFactionIDs, LE_EXPANSION_LEVEL_CURRENT)
    if type(ids) ~= "table" then return nil end
    local rows, journey = {}, JourneyFaction()
    for _, id in ipairs(ids) do
        local data = Ask(C_MajorFactions.GetMajorFactionData, id)
        if id ~= journey and type(data) == "table" and Str(data.name) and Plain(data.isUnlocked) ~= false then
            rows[#rows + 1] = StandingRow(id, Str(data.name))
        end
    end
    table.sort(rows, function(a, b) return a.l < b.l end)
    return rows
end

local ASSIGNMENT = { done = { "Done", "good" }, up = { "Open now", "warn" }, locked = { "Needs 3 world quests", "bad" } }

local function ReadTasks()
    if not OxedHub.GoldWQWeek then return nil end
    local week = OxedHub.GoldWQWeek()
    local rows = {}
    for _, task in ipairs(week.assignments) do
        local state = ASSIGNMENT[task.state]
        rows[#rows + 1] = { l = task.name, r = L[state[1]], c = state[2] }
    end
    for _, cache in ipairs(week.caches or {}) do
        rows[#rows + 1] = { l = cache.name, r = cache.done and L["Done"] or L["To do"], c = cache.done and "good" or "bad" }
    end
    if not week.caches then
        rows[#rows + 1] = { l = L["Switch on Gold World Quests to track weekly caches."], c = "dull" }
    end
    return rows
end

local function ReadRaids()
    local rows = {}
    for i = 1, Num(Ask(GetNumSavedInstances)) or 0 do
        local name, _, reset, _, locked, extended, _, _, _, difficulty, bosses, killed = Ask(GetSavedInstanceInfo, i)
        name, reset = Str(name), Num(reset)
        if name and (Plain(locked) == true or Plain(extended) == true) then
            bosses, killed = Num(bosses) or 0, Num(killed) or 0
            local r = Str(difficulty) or ""
            if bosses > 0 then r = r .. ("   %d / %d"):format(killed, bosses) end
            rows[#rows + 1] = { l = name, r = r, c = bosses > 0 and killed >= bosses and "good" or nil,
                tip = reset and reset > 0 and (L["Resets in %s"]):format(Duration(reset)) or nil }
        end
    end
    for i = 1, Num(Ask(GetNumSavedWorldBosses)) or 0 do
        local name = Str((Ask(GetSavedWorldBossInfo, i)))
        if name then rows[#rows + 1] = { l = name, r = L["World boss, done"], c = "good" } end
    end
    return rows
end

-- Titles are English; the window translates them. column 1 is the left one.
local SECTIONS = {
    { key = "vault",    title = "Great Vault",             show = "showVault",    column = 1, read = ReadVault },
    { key = "delves",   title = "Delves this week",           show = "showDelves",   column = 1, read = ReadDelves },
    { key = "keys",     title = "Keys and crests",         show = "showKeys",     column = 1, read = ReadKeys },
    { key = "factions", title = "Factions",                show = "showFactions", column = 2, read = ReadFactions, lasts = true },
    { key = "tasks",    title = "Weekly tasks",            show = "showTasks",    column = 2, read = ReadTasks },
    { key = "raids",    title = "Raids and world bosses",  show = "showRaids",    column = 2, read = ReadRaids },
}

-- ── Snapshots ───────────────────────────────────────────────────────────────

local function Snapshot()
    if not (settings and running) or InCombatLockdown() then return end
    local key, now = CharKey(), time()
    local snap = settings.chars[key]
    if type(snap) ~= "table" or type(snap.rows) ~= "table" or (snap.reset or 0) <= now then
        snap = { rows = {} }
        settings.chars[key] = snap
    end
    snap.at = now
    snap.reset = now + (Num(Ask(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset)) or WEEK)
    snap.name = Str(Ask(UnitName, "player")) or key
    snap.class = Str((select(2, Ask(UnitClass, "player"))))
    for _, section in ipairs(SECTIONS) do
        local ok, rows = pcall(section.read)
        if ok and rows then snap.rows[section.key] = rows end
    end
end

local function RequestAll()
    if RequestRaidInfo then pcall(RequestRaidInfo) end
    if C_MythicPlus and C_MythicPlus.RequestMapInfo then pcall(C_MythicPlus.RequestMapInfo) end
end

local function Prune()
    local now = time()
    for key, snap in pairs(settings.chars) do
        if type(snap) ~= "table" or now - (snap.at or 0) > FORGET_AFTER then settings.chars[key] = nil end
    end
end

-- A slot filled last week: the vault has something in it for that character.
local function VaultWasFilled(snap)
    for _, row in ipairs(snap.rows.vault or {}) do
        if row.waiting then return true end
        for _, cell in ipairs(row.cells or {}) do
            if cell[2] >= 1 then return true end
        end
    end
    return false
end

-- What the window shows of a section for a snapshot.
local function RowsFor(snap, section)
    if (snap.reset or 0) > time() or section.lasts then return snap.rows[section.key] end
    if section.key == "vault" and VaultWasFilled(snap) then
        return { { l = L["Rewards are waiting in the vault."], c = "good" } }
    end
    return { { l = L["Not logged in since the weekly reset."], c = "dull" } }
end

-- ── The window ──────────────────────────────────────────────────────────────

local WIDTH, HEIGHT = 820, 640
local COL_W, COL_GAP = 370, 24
local ROW_H = 20
local rowPool, headPool = {}, {}
local queued = false

local function OnRowEnter(self)
    local row = self.row
    if not row then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(row.l, 1, 1, 1, true)
    if row.r and row.r ~= "" then GameTooltip:AddLine(row.r, 1, 0.82, 0, true) end
    if row.tip then GameTooltip:AddLine(row.tip, 0.8, 0.8, 0.8) end
    if row.x then GameTooltip:AddLine(L["Click for a map pin."], 0, 0.8, 1) end
    GameTooltip:Show()
end

local function OnRowClick(self)
    local row = self.row
    if not (row and row.x and row.y) then return end
    if OxedHub:SetMapPin(row.map, row.x, row.y) then
        print(PREFIX .. (L["Pin placed: %s"]):format(row.l))
    else
        print(PREFIX .. L["No map pin can be placed there."])
    end
end

local function GetRow(i)
    local r = rowPool[i]
    if r then return r end
    r = CreateFrame("Button", nil, window.body)
    r:SetSize(COL_W, ROW_H)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.48, 0.36, 0.22, 0.16)
    r.right = OxedHub:InkText(r, "GameFontNormalSmall")
    r.right:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.right:SetJustifyH("RIGHT")
    r.left = OxedHub:InkText(r, "GameFontNormalSmall")
    r.cells = {}
    for c = 1, 3 do
        local cell = CreateFrame("Frame", nil, r)
        cell:SetSize(90, ROW_H - 4)
        cell:SetPoint("RIGHT", r, "RIGHT", -4 - (3 - c) * 94, 0)
        local bg = cell:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.3, 0.2, 0.1, 0.18)
        cell.fill = cell:CreateTexture(nil, "BORDER")
        cell.fill:SetPoint("TOPLEFT")
        cell.fill:SetPoint("BOTTOMLEFT")
        cell.text = OxedHub:InkText(cell, "GameFontNormalSmall")
        cell.text:SetPoint("CENTER")
        r.cells[c] = cell
    end
    r:SetScript("OnEnter", OnRowEnter)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", OnRowClick)
    rowPool[i] = r
    return r
end

local function PaintRow(r, row)
    local INK = OxedHub.INK
    r.row = row
    local colour = INK[row.c or "text"] or INK.text
    r.right:SetText(row.r or "")
    r.right:SetTextColor(colour[1], colour[2], colour[3])
    r.left:SetText(row.l or "")
    -- A line with nothing on the right takes the colour itself.
    local leftColour = (row.r or row.cells) and INK.text or colour
    r.left:SetTextColor(leftColour[1], leftColour[2], leftColour[3])
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", r, "LEFT", 4, 0)
    if row.cells then
        r.left:SetPoint("RIGHT", r.cells[1], "LEFT", -6, 0)
    else
        r.left:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
    end
    for c = 1, 3 do
        local cell, data = r.cells[c], row.cells and row.cells[c]
        cell:SetShown(data ~= nil)
        if data then
            local full = data[2] >= 1
            cell.fill:SetWidth(math.max(0.01, 90 * math.min(1, data[2])))
            if full then
                cell.fill:SetColorTexture(0.10, 0.45, 0.10, 0.30)
            else
                cell.fill:SetColorTexture(0.70, 0.45, 0.05, 0.30)
            end
            local ink = full and INK.good or INK.text
            cell.text:SetText(data[1])
            cell.text:SetTextColor(ink[1], ink[2], ink[3])
        end
    end
end

local function GetHead(i)
    local h = headPool[i]
    if h then return h end
    h = OxedHub:InkText(window.body, "GameFontNormalLarge")
    h.line = window.body:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(0.48, 0.36, 0.22, 0.6)
    h.line:SetSize(COL_W, 1)
    h.line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -3)
    headPool[i] = h
    return h
end

local function ScrollTo(to)
    local most = math.max(0, window.bodyHeight - window.scroll:GetHeight())
    window.scroll:SetVerticalScroll(math.max(0, math.min(most, to)))
end

Draw = function()
    if not (window and window:IsShown()) then return end
    local snap = settings.chars[viewKey or CharKey()]
    if type(snap) ~= "table" then
        viewKey = nil
        snap = settings.chars[CharKey()]
    end

    window.who:SetText(snap and snap.name or L["This character"])
    local left = Num(Ask(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset))
    local bar = left and (L["Weekly reset in %s"]):format(Duration(left)) or ""
    if viewKey and snap then
        bar = (L["Seen %s ago"]):format(Duration(math.max(60, time() - snap.at))) .. "   " .. bar
    end
    window.reset:SetText(bar)

    local rowCount, headCount = 0, 0
    local y = { 0, 0 }
    for _, section in ipairs(SECTIONS) do
        if snap and settings[section.show] then
            local column = section.column
            local x = (column - 1) * (COL_W + COL_GAP)
            headCount = headCount + 1
            local head = GetHead(headCount)
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", window.body, "TOPLEFT", x, -y[column])
            head:SetText(L[section.title])
            head:Show()
            head.line:Show()
            y[column] = y[column] + 26
            local rows = RowsFor(snap, section)
            if not rows then rows = { { l = L["The game has not said yet."], c = "dull" } } end
            if #rows == 0 then rows = { { l = L["Nothing this week."], c = "dull" } } end
            for _, row in ipairs(rows) do
                rowCount = rowCount + 1
                local r = GetRow(rowCount)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", window.body, "TOPLEFT", x, -y[column])
                PaintRow(r, row)
                r:Show()
                y[column] = y[column] + ROW_H
            end
            y[column] = y[column] + 14
        end
    end
    for i = rowCount + 1, #rowPool do rowPool[i]:Hide() end
    for i = headCount + 1, #headPool do
        headPool[i]:Hide()
        headPool[i].line:Hide()
    end
    window.bodyHeight = math.max(1, y[1], y[2])
    window.body:SetHeight(window.bodyHeight)
    ScrollTo(window.scroll:GetVerticalScroll() or 0)
end

-- Several events arrive together; read once for all of them.
local function Refresh()
    if queued then return end
    queued = true
    C_Timer.After(0.4, function()
        queued = false
        if not (running and window and window:IsShown()) then return end
        Snapshot()
        Draw()
    end)
end

local function PickCharacter(button)
    local mine = CharKey()
    local list = {}
    for key, snap in pairs(settings.chars) do
        if key ~= mine and type(snap) == "table" then
            local colour = snap.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[snap.class]
            local text = colour and colour.WrapTextInColorCode and colour:WrapTextInColorCode(key) or key
            list[#list + 1] = { key, text }
        end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    table.insert(list, 1, { mine, L["This character"] })
    OxedHub:ChoiceMenu(button, L["Whose week"], list, function() return viewKey or mine end, function(key)
        viewKey = key ~= mine and key or nil
        window.scroll:SetVerticalScroll(0)
        Draw()
    end)
end

local WHILE_OPEN = {
    "WEEKLY_REWARDS_UPDATE", "UPDATE_INSTANCE_INFO", "CURRENCY_DISPLAY_UPDATE", "CHALLENGE_MODE_MAPS_UPDATE",
    "UPDATE_FACTION", "QUEST_TURNED_IN", "PLAYER_REGEN_ENABLED",
}

local function Build()
    local f = OxedHub:PageWindow({
        name = "OxedHubThisWeekWindow", title = L["This Week"], icon = ICON,
        width = WIDTH, height = HEIGHT, config = settings, prefix = "win",
        onGear = function() ShowOptions() end,
    })
    window = f
    f.who = OxedHub:PageButton(f, 190, L["This character"], PickCharacter)
    f.who:SetPoint("TOPLEFT", f, "TOPLEFT", 76, -42)
    f.reset = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.reset:SetPoint("LEFT", f.who, "RIGHT", 14, 0)

    f.scroll = CreateFrame("ScrollFrame", nil, f.paper)
    f.scroll:SetPoint("TOPLEFT", f.paper, "TOPLEFT", 18, -16)
    f.scroll:SetPoint("BOTTOMRIGHT", f.paper, "BOTTOMRIGHT", -14, 12)
    f.body = CreateFrame("Frame", nil, f.scroll)
    f.body:SetSize(COL_W * 2 + COL_GAP, 10)
    f.bodyHeight = 10
    f.scroll:SetScrollChild(f.body)
    f.scroll:EnableMouseWheel(true)
    f.scroll:SetScript("OnMouseWheel", function(self, delta) ScrollTo((self:GetVerticalScroll() or 0) - delta * 40) end)

    f:HookScript("OnShow", function()
        for _, event in ipairs(WHILE_OPEN) do pcall(events.RegisterEvent, events, event) end
        RequestAll()
        Snapshot()
        Draw()
    end)
    f:HookScript("OnHide", function()
        for _, event in ipairs(WHILE_OPEN) do pcall(events.UnregisterEvent, events, event) end
    end)
end

local function Toggle()
    if not (settings and running) then
        print(PREFIX .. L["Switch the module on in OxedHub's Modules page first."])
        return
    end
    if not window then Build() end
    window:SetShown(not window:IsShown())
end

-- ── Options ─────────────────────────────────────────────────────────────────

ShowOptions = function()
    local API = OxedHub.ModuleAPI
    if not (API and settings) then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("This Week", 420, 430)
        for _, section in ipairs(SECTIONS) do
            w:AddCheckbox(settings, section.show, section.title, nil, function() Draw() end)
        end
        w:AddCheckbox(settings, "minimapButton", "Show minimap button", nil, function()
            local icon = MinimapIcon()
            if icon then icon:Apply(running) end
        end)
        w:AddNote("Your other characters show their week as it was when they last logged out. Weekly caches are counted by Gold World Quests while it is on. /oxweek opens the window.")
        w:AddModuleLinks("Works together with", { "mythiclooter", "reputations", "goldwq", "currencies" })
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- ── Start and stop ──────────────────────────────────────────────────────────

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then
        Snapshot()
    else
        Refresh()
    end
end)

local function Start()
    if running then return end
    running = true
    events:RegisterEvent("PLAYER_LOGOUT")
    -- So that a character who never opens the window has something to save.
    C_Timer.After(12, function() if running then RequestAll() end end)
end

local function Stop()
    running = false
    if window then window:Hide() end
    events:UnregisterAllEvents()
end

MinimapIcon = function()
    if minimapIcon or not settings then return minimapIcon end
    local API = OxedHub.ModuleAPI
    minimapIcon = API and API.MinimapButton and API:MinimapButton({
        key = "thisweek", label = L["This Week"], icon = ICON, config = settings,
        hint = L["Click: your week. Right-click: options."],
        onClick = function(mouse)
            if mouse == "RightButton" then ShowOptions() else Toggle() end
        end,
    })
    return minimapIcon
end

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.thisweek
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.thisweek = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    if type(config.chars) ~= "table" then config.chars = {} end
    settings = config
    Prune()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not OxedHub.IsMainline then return end
    BindSettings()

    SLASH_OXEDHUBWEEK1 = "/oxweek"
    SlashCmdList.OXEDHUBWEEK = function() Toggle() end

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "thisweek",
        name     = "This Week",
        version  = "1.0.0",
        added    = 20261228,
        updated  = 20261228,
        client   = "midnight",
        author   = "Oxed",
        category = "character",
        keywords = { "week", "weekly", "vault", "great vault", "delve", "bountiful", "coffer key", "crest", "renown",
                     "paragon", "lockout", "raid", "world boss", "cache", "alts", "reset" },
        desc     = "Vault, delves, crests, factions, weekly tasks and raid lockouts in one window. /oxweek",
        icon     = ICON,
        defaults = DEFAULTS,
        quick = {
            { text = L["Show or hide"], func = function() Toggle() end },
            { text = L["Options"], func = function() ShowOptions() end },
        },
        OnOptionsShow = function() ShowOptions() end,
        OnOpen = function() Toggle() end,
        OnEnable = function(_, config)
            settings = config
            if type(settings.chars) ~= "table" then settings.chars = {} end
            local icon = MinimapIcon()
            if icon then icon:Apply(true) end
            Start()
        end,
        OnDisable = function()
            if minimapIcon then minimapIcon:Apply(false) end
            Stop()
        end,
    })
end)
