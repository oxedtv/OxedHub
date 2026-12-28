-- ============================================================================
-- Quality of Life: decor search (part of the Housing tab, main game)
-- A window that finds housing decor by its source. Each catalog entry carries
-- a text saying where it comes from, one "Label: value" a line; the labels in
-- that text are what the Source menu offers, so it works in every language
-- and there is no list to keep up to date here.
--
-- ⚠ The catalog is thousands of entries: it is read a few at a time while the
--   window is open (PER_FRAME), and once per session (again after REREAD).
--   How many you own is asked fresh for the rows on screen.
-- ============================================================================

local addonName, OxedHub = ...
if not OxedHub.IsMainline then return end

local print = OxedHub.Print or print
local L = OxedHub.L
local INK = OxedHub.INK

local Search = {}
OxedHub.DecorSearch = Search

local WIDTH, HEIGHT = 620, 660
local ROW_H, ROWS = 40, 12
local PER_FRAME = 40
local REREAD = 600          -- seconds before an open reads the catalog again
local MAX_SOURCES = 12      -- labels offered in the Source menu

local settings
local window
local searcher
local queue, queueAt = nil, 1
local index = {}            -- every entry read
local results = {}          -- the ones that match
local labels = {}           -- label -> how many entries have it
local readAt
local offset = 0
local source, missingOnly = nil, false
local Draw, Filter          -- forward declared

local function Plain(v)
    if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

-- ── Text ────────────────────────────────────────────────────────────────────

-- Lower case for Latin and Russian letters; string.lower leaves the second
-- alone.
local function Lower(s)
    s = s:lower()
    s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)
    s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)
    s = s:gsub("\208\129", "\209\145")
    return s
end

local function Strip(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
    s = s:gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|n", "\n"):gsub("\r", "")
    return s
end

-- "Vendor: Somebody\nZone: Somewhere" -> its lines, each with its label.
local function ParseSource(text)
    local lines, shown = {}, {}
    for line in (Strip(text) .. "\n"):gmatch("(.-)\n") do
        line = line:match("^%s*(.-)%s*$")
        if line ~= "" then
            shown[#shown + 1] = line
            local label, value = line:match("^([^:]+):%s*(.+)$")
            if label and #label > 48 then label, value = nil, nil end
            lines[#lines + 1] = { label = label, text = Lower(value or line) }
        end
    end
    return lines, table.concat(shown, "   ")
end

-- ── Reading the catalog ─────────────────────────────────────────────────────

local function Info(id)
    local ok, info = pcall(C_HousingCatalog.GetCatalogEntryInfo, id)
    return ok and type(info) == "table" and info or nil
end

local function Owned(info)
    return (Plain(info.totalNumStored) or 0) + (Plain(info.remainingRedeemable) or 0) + (Plain(info.totalNumPlaced) or 0)
end

local function ReadOne(id)
    local info = Info(id)
    local name = info and Plain(info.name)
    if not name or name == "" then return end
    local lines, shown = ParseSource(Plain(info.sourceText) or "")
    local seen = {}
    for _, line in ipairs(lines) do
        if line.label and not seen[line.label] then
            seen[line.label] = true
            labels[line.label] = (labels[line.label] or 0) + 1
        end
    end
    index[#index + 1] = {
        id = id, name = name, lower = Lower(name), lines = lines, source = shown,
        icon = Plain(info.iconTexture), atlas = Plain(info.iconAtlas), itemID = Plain(info.itemID),
        owned = Owned(info),
    }
end

local function OnResults()
    if not searcher then return end
    local ok, list = pcall(searcher.GetCatalogSearchResults, searcher)
    if not ok or type(list) ~= "table" or #list == 0 then return end
    -- A read under way, or a finished one, is not started over by a late answer.
    if queue or readAt then return end
    queue, queueAt = list, 1
    wipe(index)
    wipe(labels)
    if window and window:IsShown() then Draw() end
end

local function ReadCatalog()
    if queue then return end
    if readAt and GetTime() - readAt < REREAD then return end
    readAt = nil
    if not searcher then
        local ok, made = pcall(C_HousingCatalog.CreateCatalogSearcher)
        if not ok or not made then return end
        searcher = made
        local function Set(method, ...)
            if searcher[method] then pcall(searcher[method], searcher, ...) end
        end
        Set("SetResultsUpdatedCallback", OnResults)
        Set("SetAutoUpdateOnParamChanges", false)
        Set("SetStoredOnly", false)
        Set("SetBaseVariantOnly", true)
        Set("SetCollected", true)
        Set("SetUncollected", true)
        local mode = Enum and Enum.HouseEditorMode and Enum.HouseEditorMode.BasicDecor
        if mode then Set("SetEditorModeContext", mode) end   -- decor, not rooms
    end
    pcall(searcher.RunSearch, searcher)
end

local function Step()
    if not queue then return end
    for _ = 1, PER_FRAME do
        local id = queue[queueAt]
        if not id then
            queue, readAt = nil, GetTime()
            table.sort(index, function(a, b) return a.name < b.name end)
            Filter()
            return
        end
        queueAt = queueAt + 1
        ReadOne(id)
    end
    window.status:SetText((L["Reading the catalog: %d of %d"]):format(queueAt - 1, #queue))
end

-- ── Matching ────────────────────────────────────────────────────────────────

local words = {}

-- Every word typed has to be there: in the lines of the chosen source, or,
-- with no source chosen, anywhere in the name or the source.
local function Matches(e)
    if missingOnly and e.owned > 0 then return false end
    if source then
        local has = false
        for _, line in ipairs(e.lines) do
            if line.label == source then
                local all = true
                for _, word in ipairs(words) do
                    if not line.text:find(word, 1, true) then all = false break end
                end
                if all then has = true break end
            end
        end
        return has
    end
    for _, word in ipairs(words) do
        local found = e.lower:find(word, 1, true) ~= nil
        if not found then
            for _, line in ipairs(e.lines) do
                if line.text:find(word, 1, true) then found = true break end
            end
        end
        if not found then return false end
    end
    return true
end

Filter = function()
    wipe(words)
    local text = Plain(window.search:GetText()) or ""
    for word in Lower(text):gmatch("%S+") do words[#words + 1] = word end
    wipe(results)
    for _, e in ipairs(index) do
        if Matches(e) then results[#results + 1] = e end
    end
    offset = 0
    Draw()
end

-- ── The window ──────────────────────────────────────────────────────────────

local function MakeRow(paper, i)
    local r = CreateFrame("Button", nil, paper)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", paper, "TOPLEFT", 18, -34 - (i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -34, -34 - (i - 1) * ROW_H)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.48, 0.36, 0.22, 0.18)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(34, 34)
    r.icon:SetPoint("LEFT", 2, 0)
    r.count = OxedHub:InkText(r, "GameFontNormal")
    r.count:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
    r.count:SetJustifyH("RIGHT")
    r.name = OxedHub:InkText(r, "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -5)
    r.name:SetPoint("RIGHT", r.count, "LEFT", -8, 0)
    r.source = OxedHub:InkText(r, "GameFontHighlightSmall", INK.label)
    r.source:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 44, 5)
    r.source:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.name, 1, 1, 1)
        local info = Info(e.id)
        local text = info and Plain(info.sourceText)
        if text and text ~= "" then GameTooltip:AddLine(text, 1, 0.82, 0, true) end
        if e.itemID then GameTooltip:AddLine(L["Shift-click to link it in chat."], 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self)
        local e = self.entry
        if not (e and e.itemID and IsModifiedClick and IsModifiedClick("CHATLINK")) then return end
        local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
        local link = select(2, getInfo(e.itemID))
        if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
    end)
    return r
end

local function Scroll(to)
    local last = math.max(0, #results - ROWS)
    offset = math.max(0, math.min(last, math.floor(to + 0.5)))
    Draw()
end

Draw = function()
    if not window then return end
    window.sourceButton:SetText(source or L["Any source"])
    local last = math.max(0, #results - ROWS)
    window.bar.quiet = true
    window.bar:SetMinMaxValues(0, last)
    window.bar:SetValue(offset)
    window.bar.quiet = false
    window.bar:SetShown(last > 0)
    for i = 1, ROWS do
        local r, e = window.rows[i], results[offset + i]
        r.entry = e
        r:SetShown(e ~= nil)
        if e then
            -- SetAtlas leaves its own texture coordinates behind on the row.
            if e.atlas then
                r.icon:SetAtlas(e.atlas)
            else
                r.icon:SetTexCoord(0, 1, 0, 1)
                r.icon:SetTexture(e.icon or 134400)
            end
            local info = Info(e.id)
            if info then e.owned = Owned(info) end
            r.name:SetText(e.name)
            r.source:SetText(e.source ~= "" and e.source or L["The game does not say where it comes from."])
            r.count:SetText(e.owned > 0 and (L["You have %d"]):format(e.owned) or L["Missing"])
            local c = e.owned > 0 and INK.good or INK.bad
            r.count:SetTextColor(c[1], c[2], c[3])
        end
    end
    if queue then return end   -- Step writes the status meanwhile
    if #index == 0 then
        window.status:SetText(L["Waiting for the game's decor catalog..."])
    else
        window.status:SetText((L["%d of %d decor items"]):format(#results, #index))
    end
end

local function PickSource(button)
    local list = {}
    for label, count in pairs(labels) do list[#list + 1] = { label, ("%s (%d)"):format(label, count), count } end
    table.sort(list, function(a, b)
        if a[3] ~= b[3] then return a[3] > b[3] end
        return a[1] < b[1]
    end)
    local options = { { "", L["Any source"] } }
    for i = 1, math.min(MAX_SOURCES, #list) do options[#options + 1] = list[i] end
    OxedHub:ChoiceMenu(button, L["Where it comes from"], options,
        function() return source or "" end,
        function(value)
            source = value ~= "" and value or nil
            Filter()
        end)
end

local function Build()
    local f = OxedHub:PageWindow({
        name = "OxedHubDecorSearch", title = L["Decor search"], icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
        width = WIDTH, height = HEIGHT, config = settings, prefix = "decor",
        onGear = function() if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("housing") end end,
    })
    window = f

    local ok, box = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
    -- A new EditBox takes the keyboard at once: it must never keep it.
    box:SetAutoFocus(false)
    box:ClearFocus()
    box:SetSize(200, 20)
    box:SetPoint("TOPLEFT", f, "TOPLEFT", 80, -42)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:HookScript("OnTextChanged", function() if not queue then Filter() end end)
    f.search = box

    f.sourceButton = OxedHub:PageButton(f, 130, L["Any source"], PickSource)
    f.sourceButton:SetPoint("LEFT", box, "RIGHT", 10, 0)

    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("LEFT", f.sourceButton, "RIGHT", 6, 0)
    check.text:SetFontObject("GameFontHighlightSmall")
    check.text:SetText(L["Missing"])
    check:SetScript("OnClick", function(self)
        missingOnly = self:GetChecked() and true or false
        Filter()
    end)

    local paper = f.paper
    f.status = OxedHub:InkText(paper, "GameFontNormalSmall", INK.label)
    f.status:SetPoint("TOPLEFT", paper, "TOPLEFT", 22, -14)
    f.rows = {}
    for i = 1, ROWS do f.rows[i] = MakeRow(paper, i) end

    local bar = CreateFrame("Slider", nil, paper)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(12)
    bar:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -14, -34)
    bar:SetPoint("BOTTOMRIGHT", paper, "BOTTOMRIGHT", -14, 16)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0.3, 0.2, 0.1, 0.25)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(12, 40)
    thumb:SetColorTexture(0.4, 0.26, 0.12, 0.9)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetScript("OnValueChanged", function(self, value)
        if not self.quiet then Scroll(value) end
    end)
    f.bar = bar
    paper:EnableMouseWheel(true)
    paper:SetScript("OnMouseWheel", function(_, delta) Scroll(offset - delta * 3) end)

    f:HookScript("OnUpdate", Step)
    f:HookScript("OnShow", function(self)
        -- The catalog may still be on its way from the server.
        pcall(self.RegisterEvent, self, "HOUSING_STORAGE_UPDATED")
        ReadCatalog()
        Draw()
    end)
    f:HookScript("OnHide", function(self) self:UnregisterEvent("HOUSING_STORAGE_UPDATED") end)
    f:HookScript("OnEvent", function(_, event)
        if event ~= "HOUSING_STORAGE_UPDATED" then return end
        if #index == 0 then ReadCatalog() elseif not queue then Draw() end
    end)
end

function Search:Toggle(config)
    settings = config or settings or (OxedHubDB and OxedHubDB.modules and OxedHubDB.modules.qualityoflife)
    if not settings then return end
    if not (C_HousingCatalog and C_HousingCatalog.CreateCatalogSearcher) then
        print("|cff00ccffOxedHub:|r " .. L["This client has no housing catalog."])
        return
    end
    if not window then Build() end
    window:SetShown(not window:IsShown())
end

SLASH_OXEDHUBDECOR1 = "/oxdecor"
SlashCmdList.OXEDHUBDECOR = function() Search:Toggle() end
