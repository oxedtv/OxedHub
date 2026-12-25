local addonName, OxedHub = ...
local print = OxedHub.Print or print

-- Setup wizard: lets the player choose which sections of the main window they
-- use (Core\Sections.lua holds the choice) and, when Modules is one of them,
-- which modules to switch on.
--
--   welcome    what the addon is, and the three steps ahead
--   sections   six cards, at least one must be ticked
--   modules    every module with what it is for, with a search; only when
--              Modules is ticked
--   done       what was chosen, what will be switched off, and where to
--              change it
--
-- A section that is left out is hidden at once and stops working after a
-- reload, which Finish offers. Nothing is saved before Finish: closing the
-- window part way through changes nothing.
--
-- It opens by itself once, the first time a new player opens the main window
-- (OfferFirstRun; "new" is decided at the first login, in Core.lua, as
-- globalSettings.wizardNewPlayer). Anybody can open it again from the
-- Dashboard's Wizard button or /oxedhub wizard. /oxedhub wizard reset forgets
-- the choice and makes the account count as new again, so it offers itself on
-- the next opening of the window.
--
-- Nothing is built at load. The window is made the first time it is asked for,
-- which is after login, so L already holds the player's language.

local Wizard = {}
OxedHub.Wizard = Wizard

local L = OxedHub.L

-- The wizard is drawn inside the main window, where the Dashboard is, so its
-- sizes come from that space and are worked out in Build (Measure). LEFT and
-- RIGHT points pin a region's vertical centre, so text here gets a width
-- instead of a second anchor, and the widths have to be known as numbers.
local CARD_GAP, CARD_H, CARD_ROW_GAP = 16, 120, 14
local CARD_ICON = 52
local ROW_GAP, ROW_H = 10, 74
local ROW_STEP = ROW_H + 8
local PAGE_W, CARD_W, CARD_TEXT_W
-- The module list: two columns inside a scroll frame, whose bar takes the
-- strip on the right.
local LIST_W, ROW_W, ROW_TEXT_W
-- The last page: sections in a panel on the left, the picked modules in a
-- scrolling panel on the right, two tiles to a line.
local DONE_SEC_W, DONE_GAP = 300, 16
local TILE_GAP, TILE_H, TILE_STEP = 10, 40, 44
local DONE_MOD_W, DONE_LIST_W, TILE_W

local function Measure(innerWidth)
    PAGE_W = innerWidth - 12
    CARD_W = (PAGE_W - CARD_GAP) / 2
    CARD_TEXT_W = CARD_W - 18 - CARD_ICON - 16 - 16
    LIST_W = PAGE_W - 28
    ROW_W = (LIST_W - ROW_GAP) / 2
    ROW_TEXT_W = ROW_W - 8 - 22 - 6 - 34 - 8 - 10
    DONE_MOD_W = PAGE_W - DONE_SEC_W - DONE_GAP
    DONE_LIST_W = DONE_MOD_W - 14 - 34
    TILE_W = (DONE_LIST_W - TILE_GAP) / 2
end

local frame = nil
local step = 1
local choice = {}          -- section key -> boolean
local moduleChoice = {}    -- module id -> boolean
local startModuleChoice = {}  -- the same, as it was when the wizard opened
local moduleRowsBuilt = false
-- Opened from the Modules page's "Add modules": the module list on its own,
-- with no way into the other steps and nothing but the pick being saved.
local modulesOnly = false
-- What the module list's search box holds, lower case and trimmed.
local searchText = ""

local function T(text)
    return OxedHub.T and OxedHub.T(text) or text
end

local function SectionLabel(key)
    return L["TAB_" .. key:upper()] or key
end

-- The steps for the current choice. The modules step exists only while the
-- Modules card is ticked, so the count on screen changes with that card.
local function StepList()
    if modulesOnly then
        return { "modules" }
    end
    local steps = { "welcome", "sections" }
    if choice.Modules then
        steps[#steps + 1] = "modules"
    end
    steps[#steps + 1] = "done"
    return steps
end

-- Every module the wizard offers: registered, and for this client. The
-- Modules page leaves the other client's modules out the same way.
local function ListedModules()
    local list = {}
    local API = OxedHub.ModuleAPI
    if not API or not API.modules then return list end
    for _, mod in pairs(API.modules) do
        if mod._registered and mod.id then
            local client = API.GetClient and API:GetClient(mod) or "both"
            local wrongClient = (client == "forever" and OxedHub.IsMainline)
                or (client == "midnight" and not OxedHub.IsMainline)
            if not wrongClient then
                list[#list + 1] = mod
            end
        end
    end
    return list
end

local function SortByName(list)
    table.sort(list, function(a, b)
        return tostring(a.name or a.id):lower() < tostring(b.name or b.id):lower()
    end)
    return list
end

local function CountModulesChosen()
    local count = 0
    for _, on in pairs(moduleChoice) do
        if on then count = count + 1 end
    end
    return count
end

local function CountModulesListed()
    local count = 0
    for _ in pairs(moduleChoice) do
        count = count + 1
    end
    return count
end

-- Whether a module answers the search: its name, id, description (English or
-- translated) or one of its keywords holds the text.
local function Matches(mod, filter)
    if filter == "" then return true end
    local function Has(text)
        return type(text) == "string" and text:lower():find(filter, 1, true) ~= nil
    end
    if Has(mod.name) or Has(mod.id) or Has(mod.desc) or Has(T(mod.desc)) then
        return true
    end
    local words = mod.keywords
    if type(words) == "table" then
        for _, word in ipairs(words) do
            if Has(word) then return true end
        end
    elseif Has(words) then
        return true
    end
    return false
end

local function ClickSound(on)
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
        PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
end

local function RedButton(parent, width, text)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 28)
    b:SetText(text)
    local Btn = OxedHub.UIComponents and OxedHub.UIComponents.Button
    if Btn and Btn.ApplyRedStyle then
        Btn.ApplyRedStyle(b)
    end
    return b
end

-- ── The look: the game's own dialog borders and action-slot frames ─────────
-- A ticked box wears the gold dialog border, an unticked one the silver one,
-- both over a dark see-through fill so the stone of the window shows. The
-- fill is drawn by the box itself (Fill), not the backdrop, for its gradient.
local function BoxBackdrop(edgeFile, edgeSize)
    return {
        edgeFile = edgeFile,
        tile = false, edgeSize = edgeSize,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    }
end
local CARD_BACKDROP_ON  = BoxBackdrop("Interface\\DialogFrame\\UI-DialogBox-Gold-Border", 20)
local CARD_BACKDROP_OFF = BoxBackdrop("Interface\\DialogFrame\\UI-DialogBox-Border", 20)
local ROW_BACKDROP_ON   = BoxBackdrop("Interface\\DialogFrame\\UI-DialogBox-Gold-Border", 16)
local ROW_BACKDROP_OFF  = BoxBackdrop("Interface\\DialogFrame\\UI-DialogBox-Border", 16)

-- A two-colour gradient on a texture. The call changed shape in Dragonflight
-- (colour objects instead of numbers) and Forever may have either, so the new
-- form is tried first and a flat colour is the last resort. "VERTICAL" runs
-- from the first colour at the bottom to the second at the top,
-- "HORIZONTAL" from left to right.
local function Gradient(tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetTexture("Interface\\Buttons\\WHITE8X8")
    tex:SetVertexColor(1, 1, 1, 1)
    if CreateColor and pcall(tex.SetGradient, tex, orientation,
            CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then
        return
    end
    if tex.SetGradientAlpha and pcall(tex.SetGradientAlpha, tex, orientation,
            r1, g1, b1, a1, r2, g2, b2, a2) then
        return
    end
    tex:SetColorTexture((r1 + r2) / 2, (g1 + g2) / 2, (b1 + b2) / 2, (a1 + a2) / 2)
end

-- The fill inside the border, and the hover glow of a quest title in the log.
local function AddFill(box)
    box.fill = box:CreateTexture(nil, "BACKGROUND")
    box.fill:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -5)
    box.fill:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -5, 5)

    local glow = box:CreateTexture(nil, "HIGHLIGHT")
    glow:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -5)
    glow:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -5, 5)
    glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.35)
end

-- An icon set in the frame of an action-bar slot. The slot art is drawn
-- larger than the icon by the same ratio the action bars use (66 for 36).
local function AddIcon(box, size, texture)
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local slot = box:CreateTexture(nil, "OVERLAY")
    slot:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    slot:SetSize(size * 66 / 36, size * 66 / 36)
    slot:SetPoint("CENTER", icon, "CENTER", 0, -1)
    return icon
end

-- A thin gold rule under a title, fading out to the right.
local function AddRule(box, under, width)
    local rule = box:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetWidth(width)
    rule:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -4)
    Gradient(rule, "HORIZONTAL", 1, 0.82, 0, 0.75, 1, 0.82, 0, 0)
    return rule
end

-- A box shows its state four ways: the tick, the border, the fill and the
-- icon's colour. Section cards and module rows share it; the backdrop is set
-- again only when the state really changes.
local function PaintBox(box, on)
    box.check:SetChecked(on)
    box.icon:SetDesaturated(not on)
    if box.paintedOn ~= on then
        box.paintedOn = on
        local small = box.isRow
        if on then
            box:SetBackdrop(small and ROW_BACKDROP_ON or CARD_BACKDROP_ON)
            box:SetBackdropBorderColor(1, 1, 1, 1)
            -- Warm at the top, dark at the bottom.
            Gradient(box.fill, "VERTICAL", 0.06, 0.04, 0.01, 0.88, 0.24, 0.17, 0.04, 0.88)
        else
            box:SetBackdrop(small and ROW_BACKDROP_OFF or CARD_BACKDROP_OFF)
            box:SetBackdropBorderColor(0.75, 0.75, 0.75, 1)
            Gradient(box.fill, "VERTICAL", 0.02, 0.02, 0.03, 0.80, 0.09, 0.09, 0.10, 0.80)
        end
    end
    if on then
        box.title:SetTextColor(1, 0.82, 0, 1)
        if box.desc then box.desc:SetTextColor(1, 1, 1, 1) end
        if box.rule then box.rule:SetAlpha(1) end
    else
        box.title:SetTextColor(0.62, 0.62, 0.62, 1)
        if box.desc then box.desc:SetTextColor(0.72, 0.72, 0.72, 1) end
        if box.rule then box.rule:SetAlpha(0.35) end
    end
end

-- ── Section cards ───────────────────────────────────────────────────────────

local function CreateCard(parent, entry)
    local card = CreateFrame("Button", nil, parent, "BackdropTemplate")
    card:SetSize(CARD_W, CARD_H)
    card.key = entry.key
    AddFill(card)

    card.icon = AddIcon(card, CARD_ICON, entry.icon)
    card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 18, -20)

    -- The tick is only a picture of the state: the whole card is the button.
    card.check = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
    card.check:SetSize(30, 30)
    card.check:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
    card.check:EnableMouse(false)

    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 16, 2)
    card.title:SetWidth(CARD_TEXT_W - 30)
    card.title:SetJustifyH("LEFT")
    card.title:SetWordWrap(false)
    card.title:SetText(SectionLabel(entry.key))
    card.rule = AddRule(card, card.title, CARD_TEXT_W)

    -- What it is, in white.
    card.desc = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.desc:SetPoint("TOPLEFT", card.rule, "BOTTOMLEFT", 0, -6)
    card.desc:SetWidth(CARD_TEXT_W)
    card.desc:SetJustifyH("LEFT")
    card.desc:SetJustifyV("TOP")
    card.desc:SetText(T(entry.desc))

    -- Why you would want it, dimmer, underneath.
    card.detail = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.detail:SetPoint("TOPLEFT", card.desc, "BOTTOMLEFT", 0, -6)
    card.detail:SetWidth(CARD_TEXT_W)
    card.detail:SetJustifyH("LEFT")
    card.detail:SetJustifyV("TOP")
    card.detail:SetTextColor(0.78, 0.68, 0.42, 1)
    card.detail:SetText(T(entry.detail))

    card:SetScript("OnClick", function(self)
        choice[self.key] = not choice[self.key]
        ClickSound(choice[self.key])
        Wizard:Refresh()
    end)

    return card
end

-- ── Module rows ─────────────────────────────────────────────────────────────

local function CreateModuleRow(parent, mod, isNew)
    local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetSize(ROW_W, ROW_H)
    row.isRow = true
    row.id = mod.id
    row.mod = mod
    AddFill(row)

    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(22, 22)
    row.check:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.check:EnableMouse(false)

    row.icon = AddIcon(row, 34, mod.icon)
    row.icon:SetPoint("LEFT", row.check, "RIGHT", 6, 0)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 8 + 22 + 6 + 34 + 8, -8)
    row.title:SetWidth(ROW_TEXT_W)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.title:SetText(mod.name or mod.id)

    if isNew then
        local tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tag:SetPoint("TOPRIGHT", row, "TOPRIGHT", -12, -11)
        tag:SetText("|cff40ff40" .. L["NEW"] .. "|r")
        row.title:SetWidth(ROW_TEXT_W - tag:GetStringWidth() - 8)
    end

    -- Width and height both set: a description longer than three lines is cut
    -- off inside the row instead of running into the one below.
    row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.desc:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.desc:SetSize(ROW_TEXT_W, 40)
    row.desc:SetJustifyH("LEFT")
    row.desc:SetJustifyV("TOP")
    row.desc:SetTextColor(0.85, 0.85, 0.85, 1)
    row.desc:SetText(T(mod.desc) or "")

    row:SetScript("OnClick", function(self)
        moduleChoice[self.id] = not moduleChoice[self.id]
        ClickSound(moduleChoice[self.id])
        PaintBox(self, moduleChoice[self.id] == true)
        Wizard:UpdateModuleCount()
    end)

    return row
end

-- Scroll frame names have moved between builds, and a missing template is an
-- error rather than nil, so ask inside pcall and keep a plain one to fall back on.
local function CreateScroll(parent, width)
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    if not ok or not scroll then
        scroll = CreateFrame("ScrollFrame", nil, parent)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local limit = self:GetVerticalScrollRange() or 0
            local value = (self:GetVerticalScroll() or 0) - delta * 70
            if value < 0 then value = 0 elseif value > limit then value = limit end
            self:SetVerticalScroll(value)
        end)
    end
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, 10)
    scroll:SetScrollChild(child)
    return scroll, child
end

-- The search over the module list. Same caution as the scroll frame for the
-- template. ⚠ An EditBox takes the keyboard as soon as it can: SetAutoFocus
-- (false) straight after it is made, and focus let go whenever the page hides,
-- or a hidden box could hold the keys and the player could not move.
local function CreateSearch(parent, onChange)
    local ok, box = pcall(CreateFrame, "EditBox", nil, parent, "SearchBoxTemplate")
    if not ok or not box then
        ok, box = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
    end
    if not ok or not box then
        box = CreateFrame("EditBox", nil, parent)
        box:SetFontObject(ChatFontNormal)
    end
    box:SetAutoFocus(false)
    box:ClearFocus()
    box:SetMaxLetters(40)
    -- Hooked, not set: the template's own handlers draw the placeholder and
    -- the clear button.
    box:HookScript("OnTextChanged", function(self)
        onChange(self:GetText() or "")
    end)
    box:HookScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:HookScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    return box
end

-- Places the rows that answer the search, under their headings, and hides the
-- rest; a heading with nothing left under it goes too. Rows already ticked
-- keep their tick while hidden.
local function LayoutModuleRows(page)
    if not page.groups then return end
    local y, shown = 0, 0
    for _, group in ipairs(page.groups) do
        local visible = {}
        for _, row in ipairs(group.rows) do
            if Matches(row.mod, searchText) then
                visible[#visible + 1] = row
            else
                row:Hide()
            end
        end
        group.visible = visible

        local any = #visible > 0
        group.header:SetShown(any)
        group.line:SetShown(any)
        group.all:SetShown(any)
        if any then
            group.header:ClearAllPoints()
            group.header:SetPoint("TOPLEFT", page.child, "TOPLEFT", 4, -(y + 6))
            group.line:ClearAllPoints()
            group.line:SetPoint("TOPLEFT", page.child, "TOPLEFT", 0, -(y + 28))
            group.all:ClearAllPoints()
            group.all:SetPoint("TOPRIGHT", page.child, "TOPLEFT", LIST_W, -(y + 4))
            y = y + 36

            for i, row in ipairs(visible) do
                local column = (i - 1) % 2
                local rowIndex = math.floor((i - 1) / 2)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", page.child, "TOPLEFT",
                    column * (ROW_W + ROW_GAP), -(y + rowIndex * ROW_STEP))
                row:Show()
            end
            y = y + math.ceil(#visible / 2) * ROW_STEP + 6
            shown = shown + #visible
        end
    end
    page.child:SetHeight(math.max(y, 10))
    page.empty:SetShown(shown == 0)
    -- Back to the top: what sat under the old position may be gone.
    if page.scroll.SetVerticalScroll then
        page.scroll:SetVerticalScroll(0)
    end
end

-- Builds the list once, the first time the modules step is shown: by then
-- every module has registered. Grouped under the Modules page's own headings.
local function BuildModuleRows(page)
    if moduleRowsBuilt then return end
    local API = OxedHub.ModuleAPI
    if not API or not API.modules then return end
    moduleRowsBuilt = true

    -- New modules carry a tag, except for a new player, to whom all are new.
    -- For a player who made a pick before, the ones that came since are the
    -- reason to be here, so they get a heading of their own at the top.
    local gs = type(OxedHubDB) == "table" and OxedHubDB.globalSettings
    local newPlayer = type(gs) == "table" and gs.wizardNewPlayer
    local hasPicks = API.HasModulePicks and API:HasModulePicks()
    local isNew = {}

    local byCategory = {}
    for _, mod in ipairs(ListedModules()) do
        local key = API.CategoryOf and API:CategoryOf(mod) or "quests"
        if not newPlayer and API.IsNewModule and API:IsNewModule(mod) then
            isNew[mod.id] = true
            if hasPicks and not API:IsModulePicked(mod.id) then key = "new" end
        end
        byCategory[key] = byCategory[key] or {}
        table.insert(byCategory[key], mod)
    end

    local categories = { { key = "new", label = "New modules" } }
    for _, category in ipairs(API.CATEGORIES or {}) do
        categories[#categories + 1] = category
    end

    page.rows = {}
    page.groups = {}
    for _, category in ipairs(categories) do
        local list = byCategory[category.key]
        if list and #list > 0 then
            SortByName(list)
            local group = { key = category.key, rows = {}, visible = {} }

            group.header = page.child:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            group.header:SetTextColor(1, 0.82, 0, 1)
            group.header:SetText(T(category.label))
            group.line = page.child:CreateTexture(nil, "ARTWORK")
            group.line:SetColorTexture(1, 0.82, 0, 0.35)
            group.line:SetHeight(1)
            group.line:SetWidth(LIST_W)

            -- One click for the whole heading: ticks every module under it
            -- that the search shows, or unticks them when they are all ticked
            -- already. The label is kept right by UpdateModuleCount.
            local all = CreateFrame("Button", nil, page.child)
            all:SetSize(180, 22)
            all.label = all:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            all.label:SetPoint("RIGHT", all, "RIGHT", -4, 0)
            all.label:SetJustifyH("RIGHT")
            all.label:SetTextColor(0.55, 0.78, 1, 1)
            all.group = group
            all:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1, 1) end)
            all:SetScript("OnLeave", function(self) self.label:SetTextColor(0.55, 0.78, 1, 1) end)
            all:SetScript("OnClick", function(self)
                local turnOn = not self.allOn
                for _, row in ipairs(self.group.visible) do
                    moduleChoice[row.id] = turnOn
                end
                ClickSound(turnOn)
                Wizard:Refresh()
            end)
            group.all = all

            for _, mod in ipairs(list) do
                local row = CreateModuleRow(page.child, mod, isNew[mod.id])
                group.rows[#group.rows + 1] = row
                page.rows[#page.rows + 1] = row
            end
            page.groups[#page.groups + 1] = group
        end
    end
    LayoutModuleRows(page)
end

function Wizard:UpdateModuleCount()
    if not frame then return end
    local page = frame.pages.modules
    page.count:SetText(string.format(L["Selected: %d of %d"], CountModulesChosen(), CountModulesListed()))

    for _, group in ipairs(page.groups or {}) do
        local allOn = true
        for _, row in ipairs(group.visible) do
            if not moduleChoice[row.id] then
                allOn = false
                break
            end
        end
        group.all.allOn = allOn
        group.all.label:SetText(allOn and L["Clear this group"] or L["Select this group"])
    end
end

-- Ticks or unticks every module the search shows (all of them, with no search).
local function SetAllVisible(on)
    if not frame then return end
    local page = frame.pages.modules
    for _, group in ipairs(page.groups or {}) do
        for _, row in ipairs(group.visible) do
            moduleChoice[row.id] = on
        end
    end
    ClickSound(on)
    Wizard:Refresh()
end

-- ── Pages ───────────────────────────────────────────────────────────────────

local function CreatePage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -4)
    page:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 44)
    page:Hide()

    page.heading = page:CreateFontString(nil, "OVERLAY", "QuestFont_Shadow_Huge")
    page.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    page.heading:SetWidth(PAGE_W)
    page.heading:SetJustifyH("LEFT")
    page.heading:SetTextColor(1, 0.82, 0, 1)

    page.text = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    page.text:SetPoint("TOPLEFT", page.heading, "BOTTOMLEFT", 0, -8)
    page.text:SetWidth(PAGE_W)
    page.text:SetJustifyH("LEFT")
    page.text:SetTextColor(0.85, 0.85, 0.85, 1)

    return page
end

-- A framed panel in the cards' style (gold border, dark fill), with a title
-- and a gold rule under it. Width is needed for the rule.
local function CreatePanel(parent, width, titleText)
    local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    panel:SetBackdrop(CARD_BACKDROP_ON)
    panel:SetBackdropBorderColor(1, 1, 1, 1)
    panel.fill = panel:CreateTexture(nil, "BACKGROUND")
    panel.fill:SetPoint("TOPLEFT", panel, "TOPLEFT", 5, -5)
    panel.fill:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -5, 5)
    Gradient(panel.fill, "VERTICAL", 0.02, 0.02, 0.03, 0.82, 0.12, 0.09, 0.03, 0.82)

    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -16)
    panel.title:SetWidth(width - 36)
    panel.title:SetJustifyH("LEFT")
    panel.title:SetWordWrap(false)
    panel.title:SetText(titleText or "")
    panel.rule = AddRule(panel, panel.title, width - 36)
    return panel
end

-- One picked module on the last page: its icon in a slot frame and its name,
-- with what it does in the tooltip.
local function CreateTile(parent)
    local tile = CreateFrame("Frame", nil, parent)
    tile:SetSize(TILE_W, TILE_H)

    local strip = tile:CreateTexture(nil, "BACKGROUND")
    strip:SetAllPoints(tile)
    Gradient(strip, "HORIZONTAL", 1, 0.82, 0, 0.10, 1, 0.82, 0, 0)

    tile.icon = AddIcon(tile, 28, nil)
    tile.icon:SetPoint("LEFT", tile, "LEFT", 8, 0)

    tile.name = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tile.name:SetPoint("LEFT", tile.icon, "RIGHT", 12, 0)
    tile.name:SetWidth(TILE_W - 8 - 28 - 12 - 6)
    tile.name:SetJustifyH("LEFT")
    tile.name:SetWordWrap(false)

    tile:EnableMouse(true)
    tile:SetScript("OnEnter", function(self)
        local mod = self.mod
        if not mod then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tostring(mod.name or mod.id))
        local desc = T(mod.desc)
        if type(desc) == "string" and desc ~= "" then
            GameTooltip:AddLine(desc, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return tile
end

local function Build()
    local Sections = OxedHub.Sections

    local UI = OxedHub.UI
    local host, insets
    if UI and UI.GetWizardHost then
        host, insets = UI:GetWizardHost()
    end
    if not host then return end
    insets = insets or { left = 42, right = 56, top = 66, bottom = 54 }

    -- Fills the content area and wears the same ornate background as the
    -- pages, so it reads as one more page of the window rather than a popup.
    local outer = CreateFrame("Frame", "OxedHubWizardFrame", host)
    outer:SetAllPoints(host)
    outer:SetFrameLevel(host:GetFrameLevel() + 20)
    outer:EnableMouse(true)
    outer:Hide()
    if UI.ApplyToysBackground then
        UI.ApplyToysBackground(outer)
    end

    -- Hidden for any reason (Skip, Finish, the window closing, Escape): the
    -- sidebar comes back. The explicit Hide matters when it was the window
    -- that closed, or the wizard would reappear with it the next time.
    outer:SetScript("OnHide", function(self)
        self:Hide()
        if frame and frame.search then
            frame.search:ClearFocus()
        end
        if OxedHub.UI and OxedHub.UI.SetWizardMode then
            OxedHub.UI:SetWizardMode(false)
            -- SetWizardMode leaves the Dashboard up. Opened from the Modules
            -- page, the player goes back there, saved or cancelled.
            if modulesOnly and OxedHub.UI.ShowTab then
                OxedHub.UI:ShowTab("Modules")
            end
        end
    end)

    -- Everything sits in the space inside the ornate border.
    local f = CreateFrame("Frame", nil, outer)
    f:SetPoint("TOPLEFT", outer, "TOPLEFT", insets.left, -insets.top)
    f:SetPoint("BOTTOMRIGHT", outer, "BOTTOMRIGHT", -insets.right, insets.bottom)
    f.outer = outer

    local hostWidth = host:GetWidth() or 0
    local innerWidth = hostWidth - insets.left - insets.right
    if innerWidth < 600 then innerWidth = 992 end
    Measure(innerWidth)

    f.stepText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.stepText:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
    f.stepText:SetTextColor(0.7, 0.7, 0.7, 1)

    f.pages = {}

    -- Welcome
    local p1 = CreatePage(f)
    p1.logo = p1:CreateTexture(nil, "ARTWORK")
    p1.logo:SetSize(150, 150)
    p1.logo:SetPoint("TOP", p1, "TOP", 0, -24)
    p1.logo:SetTexture("Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\128.png")
    p1.heading:ClearAllPoints()
    p1.heading:SetPoint("TOP", p1.logo, "BOTTOM", 0, -18)
    p1.heading:SetJustifyH("CENTER")
    p1.heading:SetText(L["Welcome to Oxed Hub"])
    p1.text:SetFontObject(GameFontHighlightLarge)
    p1.text:ClearAllPoints()
    p1.text:SetPoint("TOP", p1.heading, "BOTTOM", 0, -16)
    p1.text:SetWidth(PAGE_W - 120)
    p1.text:SetJustifyH("CENTER")
    p1.text:SetSpacing(4)
    p1.text:SetText(L["Oxed Hub is several tools in one window. Choose the ones you want, and the rest stay out of your way."]
        .. "\n\n" .. L["Dashboard and Settings are always there."]
        .. "\n\n" .. L["It takes a minute. Nothing is deleted, and you can come back to this at any time."])
    -- The road ahead, in one line: gold numbers, white names.
    p1.plan = p1:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    p1.plan:SetPoint("TOP", p1.text, "BOTTOM", 0, -30)
    p1.plan:SetWidth(PAGE_W - 120)
    p1.plan:SetJustifyH("CENTER")
    p1.plan:SetText("|cffffd1001|r  " .. L["Choose sections"]
        .. "          |cffffd1002|r  " .. L["Pick modules"]
        .. "          |cffffd1003|r  " .. L["Done"])
    f.pages.welcome = p1

    -- Sections
    local p2 = CreatePage(f)
    p2.heading:SetText(L["What do you need?"])
    p2.text:SetText(L["Click a card to add or remove it. Choose at least one. You can change this later."])
    p2.cards = {}
    for i, entry in ipairs(Sections.LIST) do
        local card = CreateCard(p2, entry)
        local column = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        card:SetPoint("TOPLEFT", p2, "TOPLEFT", column * (CARD_W + CARD_GAP), -(64 + row * (CARD_H + CARD_ROW_GAP)))
        p2.cards[i] = card
    end
    -- Said only while nothing is ticked, so a greyed Next explains itself.
    -- Under the last row of cards (three rows of two).
    p2.warning = p2:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p2.warning:SetPoint("TOPLEFT", p2, "TOPLEFT", 0, -(64 + 3 * (CARD_H + CARD_ROW_GAP) + 2))
    p2.warning:SetWidth(PAGE_W)
    p2.warning:SetJustifyH("LEFT")
    p2.warning:SetTextColor(1, 0.45, 0.3, 1)
    p2.warning:SetText(L["Choose at least one section to go on."])
    f.pages.sections = p2

    -- Modules
    local p3 = CreatePage(f)
    p3.heading:SetWidth(PAGE_W - 480)
    p3.heading:SetText(L["Which modules?"])
    p3.text:SetWidth(PAGE_W - 250)
    p3.text:SetText(L["Tick the modules you want. Only these are switched on and listed in the Modules page. You can add more there later."])
    p3.clear = RedButton(p3, 110, L["Clear all"])
    p3.clear:SetPoint("TOPRIGHT", p3, "TOPRIGHT", 0, 2)
    p3.clear:SetScript("OnClick", function()
        SetAllVisible(false)
    end)
    p3.selectAll = RedButton(p3, 110, L["Select all"])
    p3.selectAll:SetPoint("RIGHT", p3.clear, "LEFT", -8, 0)
    p3.selectAll:SetScript("OnClick", function()
        SetAllVisible(true)
    end)
    p3.count = p3:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    p3.count:SetPoint("RIGHT", p3.selectAll, "LEFT", -16, 0)
    p3.count:SetJustifyH("RIGHT")
    p3.count:SetTextColor(0.4, 1, 0.4, 1)
    p3.scroll, p3.child = CreateScroll(p3, LIST_W)
    p3.scroll:SetPoint("TOPLEFT", p3, "TOPLEFT", 0, -70)
    p3.scroll:SetPoint("BOTTOMRIGHT", p3, "BOTTOMRIGHT", -26, 0)
    local Scroll = OxedHub.UIComponents and OxedHub.UIComponents.Scroll
    if Scroll and Scroll.StyleFrame then
        pcall(Scroll.StyleFrame, p3.scroll)
    end
    p3.search = CreateSearch(p3, function(text)
        local cleaned = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if cleaned == searchText then return end
        searchText = cleaned
        LayoutModuleRows(p3)
        Wizard:UpdateModuleCount()
    end)
    p3.search:SetSize(224, 20)
    p3.search:SetPoint("TOPRIGHT", p3, "TOPRIGHT", -2, -36)
    -- The search template writes "Search" inside the empty box itself; the
    -- plain box it may fall back to gets the word beside it instead.
    if not p3.search.Instructions then
        p3.searchHint = p3:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        p3.searchHint:SetPoint("RIGHT", p3.search, "LEFT", -10, 0)
        p3.searchHint:SetText(L["Search"])
    end
    p3.empty = p3:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    p3.empty:SetPoint("TOP", p3.scroll, "TOP", 0, -60)
    p3.empty:SetTextColor(0.7, 0.7, 0.7, 1)
    p3.empty:SetText(L["No module matches your search."])
    p3.empty:Hide()
    p3:SetScript("OnHide", function(self)
        self.search:ClearFocus()
    end)
    f.search = p3.search
    f.pages.modules = p3

    -- Done
    local p4 = CreatePage(f)
    p4.heading:SetText(L["All set"])
    p4.text:SetText(L["Check your choice and press Finish to save it."])

    -- Left: the sections that will be in the window. A line for each of the
    -- six is made now; FillDonePage shows the chosen ones, one under another.
    p4.sectionsPanel = CreatePanel(p4, DONE_SEC_W, L["Sections"])
    p4.sectionsPanel:SetWidth(DONE_SEC_W)
    p4.sectionsPanel:SetPoint("TOPLEFT", p4.text, "BOTTOMLEFT", 0, -16)
    p4.sectionsPanel:SetPoint("BOTTOMLEFT", p4, "BOTTOMLEFT", 0, 60)
    p4.sectionRows = {}
    for _, entry in ipairs(Sections.LIST) do
        local line = CreateFrame("Frame", nil, p4.sectionsPanel)
        line:SetSize(DONE_SEC_W - 44, 40)
        line.key = entry.key
        line.icon = AddIcon(line, 30, entry.icon)
        line.icon:SetPoint("LEFT", line, "LEFT", 4, 0)
        line.label = line:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        line.label:SetPoint("LEFT", line.icon, "RIGHT", 14, 0)
        line.label:SetWidth(DONE_SEC_W - 44 - 4 - 30 - 14)
        line.label:SetJustifyH("LEFT")
        line.label:SetWordWrap(false)
        line.label:SetText(SectionLabel(entry.key))
        p4.sectionRows[#p4.sectionRows + 1] = line
    end

    -- Right: every module that will be on, in a list that scrolls.
    p4.modulesPanel = CreatePanel(p4, DONE_MOD_W, "")
    p4.modulesPanel:SetPoint("TOPLEFT", p4.text, "BOTTOMLEFT", DONE_SEC_W + DONE_GAP, -16)
    p4.modulesPanel:SetPoint("BOTTOMRIGHT", p4, "BOTTOMRIGHT", 0, 60)
    p4.moduleScroll, p4.moduleChild = CreateScroll(p4.modulesPanel, DONE_LIST_W)
    p4.moduleScroll:SetPoint("TOPLEFT", p4.modulesPanel, "TOPLEFT", 14, -48)
    p4.moduleScroll:SetPoint("BOTTOMRIGHT", p4.modulesPanel, "BOTTOMRIGHT", -34, 12)
    if Scroll and Scroll.StyleFrame then
        pcall(Scroll.StyleFrame, p4.moduleScroll)
    end
    p4.tiles = {}
    -- Said instead of the list when there is nothing to list.
    p4.modulesMessage = p4.modulesPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    p4.modulesMessage:SetPoint("TOP", p4.modulesPanel, "TOP", 0, -90)
    p4.modulesMessage:SetWidth(DONE_MOD_W - 80)
    p4.modulesMessage:SetJustifyH("CENTER")
    p4.modulesMessage:SetTextColor(0.8, 0.8, 0.8, 1)
    p4.modulesMessage:SetSpacing(4)

    p4.switchOff = p4:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p4.switchOff:SetPoint("BOTTOMLEFT", p4, "BOTTOMLEFT", 0, 34)
    p4.switchOff:SetWidth(PAGE_W)
    p4.switchOff:SetJustifyH("LEFT")
    p4.switchOff:SetTextColor(1, 0.6, 0.2, 1)
    p4.note = p4:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p4.note:SetPoint("BOTTOMLEFT", p4, "BOTTOMLEFT", 0, 6)
    p4.note:SetWidth(PAGE_W)
    p4.note:SetJustifyH("LEFT")
    p4.note:SetTextColor(0.7, 0.7, 0.7, 1)
    p4.note:SetText(L["To change this later, press Wizard on the Dashboard."])
    f.pages.done = p4

    -- The way out for a player who does not want to choose: the addon as it
    -- comes, every section on and no module switched (Wizard:Skip).
    f.skipBtn = RedButton(f, 110, L["Skip"])
    f.skipBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 4)
    f.skipBtn:SetScript("OnClick", function()
        Wizard:ConfirmSkip()
    end)
    f.skipBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Skip"])
        GameTooltip:AddLine(L["Keep every section, as the addon comes. Your modules are left exactly as they are."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.skipBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.backBtn = RedButton(f, 130, L["Back"])
    f.backBtn:SetPoint("LEFT", f.skipBtn, "RIGHT", 10, 0)
    f.backBtn:SetScript("OnClick", function()
        -- On its own the list has no step to go back to: the button is
        -- Cancel there, and leaves without saving.
        if modulesOnly then
            outer:Hide()
            return
        end
        if step > 1 then
            step = step - 1
            Wizard:Refresh()
        end
    end)

    f.nextBtn = RedButton(f, 130, L["Next"])
    f.nextBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 4)
    f.nextBtn:SetScript("OnClick", function()
        local steps = StepList()
        if step < #steps then
            -- The button is disabled when nothing is ticked; this is the second lock.
            if steps[step] == "sections" and Sections:CountChosen(choice) < 1 then
                return
            end
            step = step + 1
            Wizard:Refresh()
        else
            Wizard:Finish()
        end
    end)

    -- The way back to the setup from before the wizard, a link beside Next.
    -- Only there while a backup exists (Refresh).
    f.restoreBtn = CreateFrame("Button", nil, f)
    f.restoreBtn:SetSize(240, 22)
    f.restoreBtn:SetPoint("RIGHT", f.nextBtn, "LEFT", -16, 0)
    f.restoreBtn.label = f.restoreBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.restoreBtn.label:SetPoint("RIGHT", f.restoreBtn, "RIGHT", 0, 0)
    f.restoreBtn.label:SetJustifyH("RIGHT")
    f.restoreBtn.label:SetTextColor(0.55, 0.78, 1, 1)
    f.restoreBtn.label:SetText(L["Restore previous setup"])
    f.restoreBtn:SetScript("OnClick", function()
        Wizard:ConfirmRestore()
    end)
    f.restoreBtn:SetScript("OnEnter", function(self)
        self.label:SetTextColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Restore previous setup"])
        GameTooltip:AddLine(string.format(L["Your sections and modules as they were before the wizard, kept on %s."],
            Wizard:GetBackupDate()), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.restoreBtn:SetScript("OnLeave", function(self)
        self.label:SetTextColor(0.55, 0.78, 1, 1)
        GameTooltip:Hide()
    end)
    f.restoreBtn:Hide()

    frame = f
end

-- The last page: the sections, every module that will be on, and how many
-- will be switched off, so nothing changes that the player has not seen.
local function FillDonePage(page)
    local y = 54
    for _, line in ipairs(page.sectionRows) do
        if choice[line.key] then
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", page.sectionsPanel, "TOPLEFT", 20, -y)
            line:Show()
            y = y + 46
        else
            line:Hide()
        end
    end

    for _, tile in ipairs(page.tiles) do
        tile:Hide()
    end
    page.switchOff:SetText("")
    page.modulesMessage:SetText("")
    local panel = page.modulesPanel

    if not choice.Modules then
        panel.title:SetText(SectionLabel("Modules"))
        page.moduleScroll:Hide()
        page.modulesMessage:SetText(L["Modules are left out: none of them runs, and their settings are kept."])
        return
    end
    page.moduleScroll:Show()

    local API = OxedHub.ModuleAPI
    local picked, turningOff = {}, 0
    for _, mod in ipairs(SortByName(ListedModules())) do
        if moduleChoice[mod.id] then
            picked[#picked + 1] = mod
        elseif API and API.IsModuleEnabled and API:IsModuleEnabled(mod.id) then
            turningOff = turningOff + 1
        end
    end

    panel.title:SetText(string.format(L["Modules you picked: %d"], #picked))
    if #picked == 0 then
        page.modulesMessage:SetText(L["No modules picked."] .. "\n\n"
            .. L["You can add them any time with Add modules on the Modules page."])
    end
    for i, mod in ipairs(picked) do
        local tile = page.tiles[i]
        if not tile then
            tile = CreateTile(page.moduleChild)
            page.tiles[i] = tile
        end
        tile.mod = mod
        tile.icon:SetTexture(mod.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        tile.name:SetText(tostring(mod.name or mod.id))
        local column = (i - 1) % 2
        local rowIndex = math.floor((i - 1) / 2)
        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", page.moduleChild, "TOPLEFT",
            column * (TILE_W + TILE_GAP), -(rowIndex * TILE_STEP))
        tile:Show()
    end
    page.moduleChild:SetHeight(math.max(math.ceil(#picked / 2) * TILE_STEP, 10))
    if page.moduleScroll.SetVerticalScroll then
        page.moduleScroll:SetVerticalScroll(0)
    end

    if turningOff > 0 then
        page.switchOff:SetText(string.format(L["%d modules that are on now will be switched off."], turningOff))
    end
end

function Wizard:Refresh()
    if not frame then return end
    local Sections = OxedHub.Sections

    local steps = StepList()
    if step > #steps then step = #steps end
    if step < 1 then step = 1 end
    local name = steps[step]

    for key, page in pairs(frame.pages) do
        page:SetShown(key == name)
    end

    if modulesOnly then
        frame.stepText:SetText("")
        frame.skipBtn:Hide()
        frame.backBtn:Show()
        frame.backBtn:SetText(L["Cancel"])
        frame.backBtn:ClearAllPoints()
        frame.backBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 6, 4)
        frame.nextBtn:SetText(L["Save"])
    else
        frame.stepText:SetText(string.format(L["Step %d of %d"], step, #steps))
        frame.skipBtn:Show()
        frame.backBtn:SetShown(step > 1)
        frame.backBtn:SetText(L["Back"])
        frame.backBtn:ClearAllPoints()
        frame.backBtn:SetPoint("LEFT", frame.skipBtn, "RIGHT", 10, 0)
        frame.nextBtn:SetText(step == #steps and L["Finish"] or L["Next"])
    end

    frame.restoreBtn:SetShown(not modulesOnly and self:HasBackup())

    local canGoOn = name ~= "sections" or Sections:CountChosen(choice) >= 1
    frame.nextBtn:SetEnabled(canGoOn)
    frame.nextBtn:SetAlpha(canGoOn and 1 or 0.45)

    if name == "sections" then
        for _, card in ipairs(frame.pages.sections.cards) do
            PaintBox(card, choice[card.key] == true)
        end
        frame.pages.sections.warning:SetShown(not canGoOn)
    elseif name == "modules" then
        local page = frame.pages.modules
        BuildModuleRows(page)
        -- After the rows, which are tagged by what was still unseen.
        local API = OxedHub.ModuleAPI
        if API and API.SeenInWizard then API:SeenInWizard() end
        for _, row in ipairs(page.rows or {}) do
            PaintBox(row, moduleChoice[row.id] == true)
        end
        self:UpdateModuleCount()
    elseif name == "done" then
        FillDonePage(frame.pages.done)
    end
end

-- ── The setup from before the wizard ───────────────────────────────────────
-- The first time the wizard saves anything (Finish, Skip, Save from "Add
-- modules"), what it is about to change is kept in
-- globalSettings.wizardBackup: the sections, the pick of modules, and every
-- module's on/off. Only the first one is kept, so "Restore" always goes back
-- to how the addon was before the player tried the wizard, however many times
-- it has been run since. Restoring forgets the backup; the next save takes a
-- new one. Nothing else (triggers, profiles, module settings) is touched by
-- the wizard, so nothing else needs keeping.

local function CopyFlat(tbl)
    if type(tbl) ~= "table" then return nil end
    local copy = {}
    for k, v in pairs(tbl) do copy[k] = v end
    return copy
end

local function GlobalSettings()
    return type(OxedHubDB) == "table" and type(OxedHubDB.globalSettings) == "table"
        and OxedHubDB.globalSettings or nil
end

local function TakeBackup()
    local gs = GlobalSettings()
    if not gs or type(gs.wizardBackup) == "table" then return false end
    local backup = {
        time = time(),
        sections = CopyFlat(gs.sections),
        pickedModules = CopyFlat(gs.pickedModules),
        modules = {},
    }
    local API = OxedHub.ModuleAPI
    if API and API.modules then
        for id, mod in pairs(API.modules) do
            if mod._registered then
                backup.modules[id] = API:IsModuleEnabled(id) and true or false
            end
        end
    end
    gs.wizardBackup = backup
    return true
end

function Wizard:GetBackupDate()
    local gs = GlobalSettings()
    local stamp = gs and type(gs.wizardBackup) == "table" and gs.wizardBackup.time
    if type(stamp) ~= "number" then return "" end
    return date("%d.%m.%Y", stamp)
end

function Wizard:HasBackup()
    local gs = GlobalSettings()
    return gs ~= nil and type(gs.wizardBackup) == "table"
end

-- Puts sections, pick and modules back as they were in the backup. A module
-- that is newer than the backup is left as it is.
function Wizard:Restore()
    local gs = GlobalSettings()
    local backup = gs and gs.wizardBackup
    if type(backup) ~= "table" then return end
    if InCombatLockdown() then
        print(L["|cffff0000[OxedHub]|r Finish the setup after combat."])
        return
    end
    if frame and frame.outer:IsShown() then
        frame.outer:Hide()
    end

    gs.sections = CopyFlat(backup.sections)
    gs.pickedModules = CopyFlat(backup.pickedModules)
    local API = OxedHub.ModuleAPI
    if API and API.SetModuleEnabled and type(backup.modules) == "table" then
        API.switchingAll = true
        for id, on in pairs(backup.modules) do
            if API.modules[id] and (API:IsModuleEnabled(id) and true or false) ~= (on and true or false) then
                pcall(API.SetModuleEnabled, API, id, on and true or false)
            end
        end
        API.switchingAll = nil
    end
    gs.wizardBackup = nil

    local UI = OxedHub.UI
    if UI then
        if UI.ApplySections then UI:ApplySections() end
        if UI.ShowTab then UI:ShowTab("Dashboard") end
    end
    if API and API.RefreshModulesTab then
        pcall(API.RefreshModulesTab, API)
    end
    print(L["|cff00ff00Oxed Hub:|r your setup from before the wizard is back."])
    self:OfferReload()
end

-- Asked first: it undoes everything the wizard has changed since.
function Wizard:ConfirmRestore()
    if not self:HasBackup() then
        print(L["|cff00ff00Oxed Hub:|r there is no earlier setup to go back to."])
        return
    end
    StaticPopupDialogs["OXEDHUB_WIZARD_RESTORE"] = {
        text = string.format(L["Go back to your setup from before the wizard (%s)?"], self:GetBackupDate())
            .. "\n\n" .. L["Sections and modules return to how they were. Triggers, profiles and module settings are not changed."],
        button1 = L["Restore"],
        button2 = L["Cancel"],
        OnAccept = function()
            Wizard:Restore()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("OXEDHUB_WIZARD_RESTORE")
end

-- Called before anything is saved; says once in chat where the way back is.
local function KeepOldSetup()
    if TakeBackup() then
        print(L["|cff00ff00Oxed Hub:|r your previous setup is kept. Wizard > Restore previous setup brings it back."])
    end
end

-- Makes the ticks the player's pick of modules: the Modules page lists only
-- these from now on. A module ticked for the first time is switched on, one
-- that was left out is switched off, and one that was already in the pick
-- keeps whatever the player set on its card since.
local function ApplyModuleChoice()
    local API = OxedHub.ModuleAPI
    if not API or not API.SetModuleEnabled then return end
    local hadPicks = API.HasModulePicks and API:HasModulePicks()
    API.switchingAll = true
    for id, on in pairs(moduleChoice) do
        if API.modules and API.modules[id] then
            local enabled = API:IsModuleEnabled(id)
            if on then
                local alreadyPicked = hadPicks and API:IsModulePicked(id)
                if not alreadyPicked and not enabled then
                    pcall(API.SetModuleEnabled, API, id, true)
                end
            elseif enabled then
                pcall(API.SetModuleEnabled, API, id, false)
            end
        end
    end
    API.switchingAll = nil
    if API.SetModulePicks then
        API:SetModulePicks(moduleChoice)
    end
    -- What was left out just now was left out knowingly: not news any more.
    if API.SeenInWizard then API:SeenInWizard() end
    if API.RefreshModulesTab then
        pcall(API.RefreshModulesTab, API)
    end
end

function Wizard:Finish()
    local Sections = OxedHub.Sections
    if not Sections then return end
    -- Some modules show or hide secure buttons when they start, which the game
    -- refuses in combat, so the whole choice waits.
    if InCombatLockdown() then
        print(L["|cffff0000[OxedHub]|r Finish the setup after combat."])
        return
    end
    -- From "Add modules" only the pick of modules is saved, and the player is
    -- put back on the Modules page they came from.
    if modulesOnly then
        KeepOldSetup()
        if frame then
            frame.outer:Hide()
        end
        ApplyModuleChoice()
        local UI = OxedHub.UI
        if UI then
            if UI.ApplySections then UI:ApplySections() end
            if UI.ShowTab then UI:ShowTab("Modules") end
        end
        return
    end
    if Sections:CountChosen(choice) < 1 then
        return
    end
    KeepOldSetup()
    if not Sections:Save(choice) then
        return
    end
    -- Through the setup once: no longer a new player (What's New opens again).
    if GlobalSettings() then GlobalSettings().wizardNewPlayer = nil end
    -- Hiding it hands the window back: sidebar live, Dashboard shown.
    if frame then
        frame.outer:Hide()
    end

    -- Left out of the choice, the module ticks are not touched at all.
    if choice.Modules then
        ApplyModuleChoice()
    end

    local UI = OxedHub.UI
    if UI then
        if UI.ApplySections then
            UI:ApplySections()
        end
        if UI.ShowTab then
            UI:ShowTab("Dashboard")
        end
    end
    print(L["|cff00ff00Oxed Hub:|r setup saved."])
    self:OfferReload()
end

-- Skip is asked about first, so nobody lands in the full addon by a stray
-- click: the popup says what will be running.
function Wizard:ConfirmSkip()
    local Sections = OxedHub.Sections
    if not Sections then return end
    local names = {}
    for _, entry in ipairs(Sections.LIST) do
        names[#names + 1] = SectionLabel(entry.key)
    end
    -- Skip saves no module, so ticks the player has already changed in the
    -- list would be lost without a word; say so, and where they would count.
    local changed = false
    for id, on in pairs(moduleChoice) do
        if (startModuleChoice[id] and true or false) ~= (on and true or false) then
            changed = true
            break
        end
    end
    local text = L["Skip the setup?"] .. "\n\n"
        .. L["Oxed Hub will start with all its standard features:"] .. "\n|cffffd100"
        .. table.concat(names, ", ") .. "|r\n\n"
        .. L["Your modules are left exactly as they are."]
    if changed then
        text = text .. "\n\n|cffff8040"
            .. L["The modules you ticked here are not saved. To switch them on, press Next."] .. "|r"
    end
    StaticPopupDialogs["OXEDHUB_WIZARD_SKIP"] = {
        text = text,
        button1 = L["Skip"],
        button2 = L["Back"],
        OnAccept = function()
            Wizard:Skip()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("OXEDHUB_WIZARD_SKIP")
end

-- Shown by itself the first time a new player opens the main window
-- (UI:ShowMainWindow calls this). Only for an account that was new when this
-- version first loaded (globalSettings.wizardNewPlayer, set in Core.lua):
-- players who already use the addon are not interrupted, and find it on the
-- Dashboard's Wizard button. Offered once: closing the window without
-- answering does not bring it back every time.
--
-- Waits a moment rather than opening from inside ShowMainWindow: at login
-- that call comes before the modules have registered, and the window may be
-- closed again straight away.
local AUTO_OFFER = true

function Wizard:OfferFirstRun()
    if not AUTO_OFFER or self.opening or self.offerPending then return end
    local Sections = OxedHub.Sections
    if not Sections or Sections:HasChosen() then return end
    local gs = type(OxedHubDB) == "table" and OxedHubDB.globalSettings
    if type(gs) ~= "table" or gs.wizardOffered or not gs.wizardNewPlayer then return end
    if InCombatLockdown() then return end
    self.offerPending = true
    C_Timer.After(0.5, function()
        self.offerPending = nil
        if Sections:HasChosen() or gs.wizardOffered then return end
        local UI = OxedHub.UI
        local host = UI and UI.GetWizardHost and UI:GetWizardHost()
        -- Window shut again, or a fight started: the next opening asks again.
        if not host or not host:IsVisible() or InCombatLockdown() then return end
        gs.wizardOffered = true
        self:Show(1)
    end)
end

-- The first login of a new player: the wizard opens by itself a few seconds
-- after the loading screen, without waiting for the window to be opened. In
-- combat it waits; the first opening of the window then offers it instead
-- (OfferFirstRun). What's New stays shut for a new player (WhatsNew.lua), so
-- the two windows never arrive together.
function Wizard:OfferAtLogin()
    if not AUTO_OFFER then return end
    local Sections = OxedHub.Sections
    if not Sections or Sections:HasChosen() then return end
    local gs = GlobalSettings()
    if not gs or gs.wizardOffered or not gs.wizardNewPlayer then return end
    if InCombatLockdown() then return end
    gs.wizardOffered = true
    self:Show(1)
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
loginFrame:SetScript("OnEvent", function(self)
    -- Once per session: this fires again on every loading screen.
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.After(3, function()
        Wizard:OfferAtLogin()
    end)
end)

-- Skip: the addon as it comes. Every section is saved as on, whatever was
-- ticked on the cards, and no module is switched either way. Saving (rather
-- than leaving no choice at all) records that the player has been through
-- setup, so it does not offer itself again.
function Wizard:Skip()
    local Sections = OxedHub.Sections
    if not Sections then return end
    local all = {}
    for _, entry in ipairs(Sections.LIST) do
        all[entry.key] = true
    end
    KeepOldSetup()
    if not Sections:Save(all) then
        return
    end
    if GlobalSettings() then GlobalSettings().wizardNewPlayer = nil end
    -- As the addon comes: the Modules page lists every module.
    if OxedHub.ModuleAPI and OxedHub.ModuleAPI.SetModulePicks then
        OxedHub.ModuleAPI:SetModulePicks(nil)
    end
    if frame then
        frame.outer:Hide()
    end
    local UI = OxedHub.UI
    if UI then
        if UI.ApplySections then
            UI:ApplySections()
        end
        if UI.ShowTab then
            UI:ShowTab("Dashboard")
        end
        local API = OxedHub.ModuleAPI
        if API and API.RefreshModulesTab then
            pcall(API.RefreshModulesTab, API)
        end
    end
    print(L["|cff00ff00Oxed Hub:|r setup skipped. Every section is on."])
    self:OfferReload()
end

-- The window follows a new choice at once, but the work of a section (rules,
-- the ring's key, hubs, the dock, modules) starts and stops only at login. So
-- when the choice differs from what this session is running, ask for a reload.
function Wizard:OfferReload()
    local Sections = OxedHub.Sections
    if not Sections or not Sections:NeedsReload() then
        return
    end
    StaticPopupDialogs["OXEDHUB_SECTIONS_RELOAD"] = {
        text = L["Oxed Hub switches sections on and off when the interface reloads. Reload now?"],
        button1 = L["Reload"],
        button2 = L["Later"],
        OnAccept = function()
            ReloadUI()
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("OXEDHUB_SECTIONS_RELOAD")
end

-- startStep is optional. Without it a player who has already chosen goes
-- straight to the cards, and a new one starts at the welcome.
function Wizard:Show(startStep, onlyModules)
    local Sections = OxedHub.Sections
    local UI = OxedHub.UI
    if not Sections or not UI or not UI.SetWizardMode then return end
    -- It lives inside the main window, which cannot be opened in combat.
    if InCombatLockdown() then
        print(L["|cffff0000[OxedHub]|r The setup cannot be opened in combat."])
        return
    end
    modulesOnly = onlyModules and true or false
    -- Opening the window asks OfferFirstRun, which must not open a second
    -- wizard on top of this one.
    self.opening = true
    UI:ShowMainWindow()
    self.opening = nil
    if not frame then
        Build()
    end
    if not frame then return end

    -- Seen once: the NEW tag on the Dashboard's Wizard button goes away.
    if type(OxedHubDB) == "table" and type(OxedHubDB.globalSettings) == "table" then
        OxedHubDB.globalSettings.wizardOpened = true
    end
    if UI.RefreshWizardNewTag then UI:RefreshWizardNewTag() end

    -- Asked before anything can be changed, so the session's own state is on
    -- record even if nothing else has asked yet.
    Sections:NeedsReload()
    choice = Sections:GetChoice()

    step = startStep or (Sections:HasChosen() and 2 or 1)

    -- The ticks start from what is true now: the modules picked last time,
    -- or, with no pick yet, the ones switched on. A new player has none on,
    -- so the list starts empty; a player who has used the addon for a while
    -- keeps their modules unless they untick them, and the last page names
    -- how many would be switched off.
    moduleChoice = {}
    local API = OxedHub.ModuleAPI
    if API then
        local hasPicks = API.HasModulePicks and API:HasModulePicks()
        for _, mod in ipairs(ListedModules()) do
            local ticked
            if hasPicks then
                ticked = API:IsModulePicked(mod.id)
            else
                ticked = API:IsModuleEnabled(mod.id)
            end
            moduleChoice[mod.id] = ticked and true or false
        end
    end
    -- Kept to tell, on Skip, whether the player changed any tick.
    startModuleChoice = {}
    for id, on in pairs(moduleChoice) do
        startModuleChoice[id] = on
    end

    -- A fresh search every time. Emptying the box lays the list out again
    -- through its OnTextChanged; the explicit layout covers the box already
    -- being empty.
    searchText = ""
    if frame.search then
        frame.search:SetText("")
        frame.search:ClearFocus()
    end
    LayoutModuleRows(frame.pages.modules)

    self:Refresh()
    UI:SetWizardMode(true)
    frame.outer:Show()
end

-- Straight to the module list, from the Modules page's "Add modules".
function Wizard:ShowModules()
    self:Show(1, true)
end

function Wizard:Hide()
    if frame then
        frame.outer:Hide()
    end
end
