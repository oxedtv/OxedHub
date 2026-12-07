-- ============================================================================
-- Title Manager (built-in OxedHub module)
-- A search box over the titles list in the character window, and a button
-- that sorts the list A to Z or newest first.
--
-- ⚠ Notes for whoever edits this next:
--   * The game builds the list in PaperDollTitlesPane_Update and hands it to
--     the pane's ScrollBox. We run after it and, while a search or the other
--     sort is in use, give the ScrollBox a filtered copy. The "None" row
--     (id -1) is always kept first.
--   * The list's rows are read by field name (name / id). If a client stores
--     them differently the module leaves the list untouched rather than
--     guessing.
--   * The ScrollBox is moved down to make room for the box and put back
--     exactly where it was on disable.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local DEFAULTS = {
    enabled = false,    -- off until the player switches it on
    sort    = "name",   -- "name" (the game's own A to Z) or "newest"
}

local ROOM = 26     -- the height the search row takes above the list

local settings
local optionsWindow
local bar, searchBox, sortButton
local savedPoints        -- the ScrollBox's own anchors, for putting it back
local hooked = false
local query = ""

local function Pane()
    local pane = PaperDollFrame and PaperDollFrame.TitleManagerPane
    if pane and pane.ScrollBox and pane.ScrollBox.GetDataProvider then return pane end
    return nil
end

local function Lower(text)
    if type(text) ~= "string" then return nil end
    return text:lower()
end

-- ── The filter ──────────────────────────────────────────────────────────────

local function Filter()
    if not (settings and settings.enabled) then return end
    local pane = Pane()
    if not pane then return end
    local needle = Lower(query and strtrim(query) or "")
    local newest = settings.sort == "newest"
    if (not needle or needle == "") and not newest then return end

    local provider = pane.ScrollBox:GetDataProvider()
    if not (provider and provider.Enumerate) then return end

    local none, kept = nil, {}
    for _, element in provider:Enumerate() do
        if type(element) ~= "table" then return end
        local id = element.id or element.index
        local name = element.name or element.playerTitle
        if type(name) ~= "string" or type(id) ~= "number" then return end
        if id == -1 then
            none = element
        elseif not needle or needle == "" or Lower(name):find(needle, 1, true) then
            kept[#kept + 1] = element
        end
    end
    if newest then
        table.sort(kept, function(a, b) return (a.id or a.index) > (b.id or b.index) end)
    end
    if none then table.insert(kept, 1, none) end

    if CreateDataProvider then
        local retain = ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition
        pane.ScrollBox:SetDataProvider(CreateDataProvider(kept), retain)
    end
end

local function Refresh()
    if PaperDollTitlesPane_Update and Pane() and Pane():IsShown() then
        pcall(PaperDollTitlesPane_Update)
    end
end

-- ── The search row ──────────────────────────────────────────────────────────

local function SortLabel()
    return settings and settings.sort == "newest" and L["Newest first"] or L["A to Z"]
end

local function MakeSearchBox(parent)
    for _, template in ipairs({ "SearchBoxTemplate", "InputBoxTemplate" }) do
        local ok, box = pcall(CreateFrame, "EditBox", nil, parent, template)
        if ok and box then return box, template end
    end
    return CreateFrame("EditBox", nil, parent), nil
end

local function MoveList(down)
    local pane = Pane()
    if not pane then return end
    local box = pane.ScrollBox
    if down then
        if savedPoints then return end
        local points = {}
        for i = 1, box:GetNumPoints() do
            local ok, point, relativeTo, relativePoint, x, y = pcall(box.GetPoint, box, i)
            if not ok or type(point) ~= "string" or type(y) ~= "number" or issecretvalue and issecretvalue(y) then
                return
            end
            points[i] = { point, relativeTo, relativePoint, x, y }
        end
        if #points == 0 then return end
        savedPoints = points
        box:ClearAllPoints()
        for _, p in ipairs(points) do
            local y = p[5]
            if p[1]:find("TOP") then y = y - ROOM end
            box:SetPoint(p[1], p[2], p[3], p[4], y)
        end
    elseif savedPoints then
        box:ClearAllPoints()
        for _, p in ipairs(savedPoints) do
            pcall(box.SetPoint, box, p[1], p[2], p[3], p[4], p[5])
        end
        savedPoints = nil
    end
end

local function BuildBar()
    if bar then return bar end
    local pane = Pane()
    if not pane then return nil end

    bar = CreateFrame("Frame", nil, pane)
    bar:SetHeight(ROOM - 4)
    -- Above the list, in the room MoveList makes for it.
    bar:SetPoint("BOTTOMLEFT", pane.ScrollBox, "TOPLEFT", 0, 2)
    bar:SetPoint("BOTTOMRIGHT", pane.ScrollBox, "TOPRIGHT", 0, 2)
    bar:Hide()

    sortButton = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    sortButton:SetSize(84, 20)
    sortButton:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    sortButton:SetText(SortLabel())
    sortButton:SetScript("OnClick", function()
        settings.sort = settings.sort == "newest" and "name" or "newest"
        sortButton:SetText(SortLabel())
        Refresh()
    end)
    sortButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Sort titles"])
        GameTooltip:AddLine(L["A to Z, or the newest titles first."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    sortButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local template
    searchBox, template = MakeSearchBox(bar)
    searchBox:SetAutoFocus(false)
    searchBox:SetHeight(20)
    searchBox:SetPoint("LEFT", bar, "LEFT", template == "InputBoxTemplate" and 8 or 4, 0)
    searchBox:SetPoint("RIGHT", sortButton, "LEFT", -6, 0)
    if not template then
        searchBox:SetFontObject("ChatFontNormal")
    end
    if template ~= "SearchBoxTemplate" and searchBox.SetTextInsets then
        searchBox:SetTextInsets(2, 2, 0, 0)
    end
    searchBox:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        -- SearchBoxTemplate shows its "Search" placeholder as an instruction,
        -- not as text, but older builds put it in the box: ignore that.
        if SEARCH and text == SEARCH then text = "" end
        if text == query then return end
        query = text
        Refresh()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    -- A fresh, full list each time the character window opens.
    pane:HookScript("OnHide", function()
        if searchBox and searchBox:GetText() ~= "" then searchBox:SetText("") end
        query = ""
    end)
    return bar
end

local function Apply(on)
    if on then
        if not BuildBar() then return end
        MoveList(true)
        sortButton:SetText(SortLabel())
        bar:Show()
    else
        if bar then
            bar:Hide()
            if searchBox then searchBox:SetText(""); searchBox:ClearFocus() end
        end
        query = ""
        MoveList(false)
    end
    Refresh()
end

local function Hook()
    if hooked or not PaperDollTitlesPane_Update then return end
    hooked = true
    hooksecurefunc("PaperDollTitlesPane_Update", function()
        pcall(Filter)   -- a failed filter leaves the game's own list
    end)
    -- The pane may not exist yet when the module is switched on: add the
    -- search row the first time the character window opens.
    if CharacterFrame then
        CharacterFrame:HookScript("OnShow", function()
            if settings and settings.enabled and not bar then Apply(true) end
        end)
    end
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        optionsWindow = API:CreateOptionsWindow("Title Manager", 420, 160)
        optionsWindow:AddChoice(settings, "sort", "Sort titles", {
            { value = "name", text = "A to Z" },
            { value = "newest", text = "Newest first" },
        }, function()
            if sortButton then sortButton:SetText(SortLabel()) end
            Refresh()
        end)
        optionsWindow:AddNote("Open the character window, then the titles list: the search box is above it.")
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
    local config = OxedHubDB.modules.titlemanager
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.titlemanager = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "titlemanager",
        name     = "Title Manager",
        version  = "1.0.0",
        author   = "Oxed",
        category = "character",
        client   = "midnight",
        added    = 20261207,
        updated  = 20261207,
        keywords = { "title", "titles", "character", "search", "filter", "sort" },
        desc     = "A search box and A to Z or newest-first sorting for the titles list.",
        icon     = "Interface\\Icons\\INV_Scroll_11",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        -- The hook stays once made (hooks cannot be removed); it does
        -- nothing while the module is off.
        OnEnable = function(_, cfg)
            settings = cfg
            Hook()
            Apply(true)
        end,
        OnDisable = function() Apply(false) end,
    })
end)
