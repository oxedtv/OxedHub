-- ============================================================================
-- The new-look window (see RESTYLE.md) in one call: the game's portrait
-- window with a gear on the top bar and one parchment page below it.
--
--   local f = OxedHub:PageWindow({
--       name   = "OxedHubThisWeekWindow",  -- global name, closes with Escape
--       title  = L["This Week"], icon = "Interface\\Icons\\...",
--       width  = 760, height = 640,
--       config = settings, prefix = "win",  -- where winPoint/winX/winY are kept
--       onGear = function() ShowOptions() end,  -- no gear without it
--   })
--
-- f.paper is the page, f.paperTop how far below the top edge it starts; the
-- bar between the title and the page is free from x = 74 to 110 px from the
-- right (gear and logo). The window is made hidden.
--
-- Also here: PageTab (icon tabs for that bar), Parchment (the page alone, for
-- a small panel), InkText, INK and INK_CODE, OnPaper (text written for a dark
-- window, turned to ink), PageSearch, PageCheck, PageButton and ChoiceMenu.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local PAPER_TOP = 84

OxedHub.INK = {
    text  = { 0.24, 0.14, 0.05 },
    label = { 0.48, 0.36, 0.22 },
    good  = { 0.10, 0.45, 0.10 },
    bad   = { 0.62, 0.12, 0.05 },
    warn  = { 0.70, 0.38, 0.02 },
    dull  = { 0.42, 0.38, 0.32 },
}

-- The same inks as colour codes, for a word inside a text: INK_CODE.bad .. "x|r".
OxedHub.INK_CODE = {}
for name, c in pairs(OxedHub.INK) do
    OxedHub.INK_CODE[name] = ("|cff%02x%02x%02x"):format(
        math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- The first of these atlases this client has, or nil.
local function FirstAtlas(tex, atlases)
    for _, atlas in ipairs(atlases) do
        if C_Texture and C_Texture.GetAtlasInfo then
            local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
            if ok and info then
                tex:SetAtlas(atlas)
                return true
            end
        end
    end
    return false
end

-- Worn, darker edges: a gradient from brown to clear.
local function Edge(paper, orient, fromDark, size, ...)
    local t = paper:CreateTexture(nil, "BACKGROUND", nil, -1)
    t:SetColorTexture(1, 1, 1, 1)
    for _, point in ipairs({ ... }) do t:SetPoint(point) end
    if orient == "HORIZONTAL" then t:SetWidth(size) else t:SetHeight(size) end
    local ok = false
    if CreateColor and t.SetGradient then
        local dark, clear = CreateColor(0.25, 0.14, 0.04, 0.45), CreateColor(0.25, 0.14, 0.04, 0)
        ok = pcall(t.SetGradient, t, orient, fromDark and dark or clear, fromDark and clear or dark)
    end
    if not ok then t:Hide() end
end

-- Parchment, worn edges and a brown border on a frame made with
-- BackdropTemplate.
function OxedHub:Parchment(paper)
    local base = paper:CreateTexture(nil, "BACKGROUND", nil, -3)
    base:SetAllPoints()
    base:SetColorTexture(0.86, 0.76, 0.56, 1)
    local grain = paper:CreateTexture(nil, "BACKGROUND", nil, -2)
    grain:SetAllPoints()
    if not FirstAtlas(grain, { "QuestBG-Parchment" }) then
        grain:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    end
    Edge(paper, "HORIZONTAL", true, 40, "TOPLEFT", "BOTTOMLEFT")
    Edge(paper, "HORIZONTAL", false, 40, "TOPRIGHT", "BOTTOMRIGHT")
    Edge(paper, "VERTICAL", false, 34, "TOPLEFT", "TOPRIGHT")
    Edge(paper, "VERTICAL", true, 34, "BOTTOMLEFT", "BOTTOMRIGHT")
    if paper.SetBackdrop then
        paper:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        paper:SetBackdropBorderColor(0.35, 0.22, 0.1, 1)
    end
end

function OxedHub:PageWindow(o)
    local f
    -- Template names differ between clients and a missing one is an error.
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplate" }) do
        local ok, made = pcall(CreateFrame, "Frame", o.name, UIParent, template)
        if ok and made then f = made break end
    end
    if not f then
        f = CreateFrame("Frame", o.name, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.04, 0.03, 0.95)
    end
    f:Hide()
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
    if f.Inset then f.Inset:Hide() end

    if f.SetTitle then
        pcall(f.SetTitle, f, o.title)
    elseif f.TitleText then
        f.TitleText:SetText(o.title)
    end
    if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, o.icon) end

    if not f.CloseButton then
        f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        f.CloseButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    end
    -- The template's own click goes through HideUIPanel, blocked in combat.
    f.CloseButton:SetScript("OnClick", function() f:Hide() end)

    local config, key = o.config, o.prefix or "win"
    f:SetSize(o.width, o.height)
    f:ClearAllPoints()
    local point = config[key .. "Point"] or "CENTER"
    f:SetPoint(point, UIParent, point, config[key .. "X"] or 0, config[key .. "Y"] or 0)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, _, x, y = self:GetPoint(1)
        config[key .. "Point"], config[key .. "X"], config[key .. "Y"] = p, x, y
    end)
    tinsert(UISpecialFrames, o.name)

    if o.onGear then
        local gear = CreateFrame("Button", nil, f)
        gear:SetSize(26, 26)
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -40)
        local tex = gear:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        if not FirstAtlas(tex, { "QuestLog-icon-setting", "GM-icon-settings" }) then
            tex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
        end
        gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        gear:SetScript("OnClick", o.onGear)
        gear:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(L["Options"], 1, 1, 1)
            GameTooltip:Show()
        end)
        gear:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.gear = gear
    end

    local paper = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    paper:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -PAPER_TOP)
    paper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 24)
    self:Parchment(paper)
    f.paper, f.paperTop = paper, PAPER_TOP

    if self.Sign then self:Sign(f) end
    return f
end

-- Text in ink on the page: no shadow, which smears on a light ground.
function OxedHub:InkText(parent, font, colour)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    fs:SetJustifyH("LEFT")
    fs:SetShadowOffset(0, 0)
    fs:SetWordWrap(false)
    local c = colour or self.INK.text
    fs:SetTextColor(c[1], c[2], c[3])
    return fs
end

-- ── Text written for a dark window ──────────────────────────────────────────
-- OxedHub.OnPaper(fontString) makes a label safe for parchment whatever it is
-- given: bright colour codes become inks and light colours are darkened, so
-- class colours, item qualities and translated texts need no second version.

local ON_PAPER = {
    ["ffffff"] = "3d2408", ["cccccc"] = "6b4a2a", ["999999"] = "5c4630", ["aaaaaa"] = "5c4630",
    ["9d9d9d"] = "6b5638", ["808080"] = "7a6448", ["777777"] = "7a6448", ["606060"] = "8a7458",
    ["40ff40"] = "1a731a", ["00ff00"] = "1a731a", ["80ff80"] = "1a731a", ["ff80ff"] = "8a1f8a",
    ["ffd100"] = "6e4700", ["ffff00"] = "6e4700", ["ff5555"] = "9e1f0d", ["ff4040"] = "9e1f0d",
    ["ff0000"] = "9e1f0d", ["ff6060"] = "9e1f0d", ["ff6040"] = "9e1f0d", ["66ccff"] = "1a5a8a",
    ["00ccff"] = "1a5a8a", ["ff9933"] = "a04a00", ["ffb040"] = "a85a00", ["b380ff"] = "6a2fa8",
    ["e6cc80"] = "8a5a00", ["33ff99"] = "1a731a",
}

local function Paper(text)
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return text end
    return (text:gsub("|c[fF][fF](%x%x%x%x%x%x)", function(hex)
        local to = ON_PAPER[hex:lower()]
        if to then return "|cff" .. to end
        -- Any other colour (class colours, item qualities): darkened until it
        -- reads on parchment, keeping its hue.
        local r, g, b = tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
        local light = 0.3 * r + 0.59 * g + 0.11 * b
        if light <= 0.24 then return nil end
        local k = 0.24 / light
        return string.format("|cff%02x%02x%02x", math.floor(r * k * 255), math.floor(g * k * 255), math.floor(b * k * 255))
    end))
end

-- A colour for parchment: light ones darkened, dark ones kept.
local function PaperColour(r, g, b)
    local ink = OxedHub.INK.text
    if type(r) ~= "number" then return ink[1], ink[2], ink[3] end
    local light = 0.3 * r + 0.59 * (g or 0) + 0.11 * (b or 0)
    if light > 0.45 then
        if math.abs(r - (g or r)) < 0.1 and math.abs(r - (b or r)) < 0.1 then
            -- Greys and white: ink, or a lighter ink for greys.
            if light > 0.85 then return ink[1], ink[2], ink[3] end
            return 0.36, 0.25, 0.13
        end
        local k = 0.24 / light
        return r * k, (g or 0) * k, (b or 0) * k
    end
    return r, g, b
end

-- ⚠ SetFontObject afterwards brings the font's own bright colour back; use a
-- second label rather than switching fonts.
function OxedHub.OnPaper(fs)
    fs:SetShadowOffset(0, 0)
    local setText, setColour = fs.SetText, fs.SetTextColor
    fs.SetText = function(self, s, ...) return setText(self, Paper(s), ...) end
    fs.SetFormattedText = function(self, s, ...) return setText(self, Paper(string.format(s, ...))) end
    fs.SetTextColor = function(self, r, g, b, a)
        local nr, ng, nb = PaperColour(r, g, b)
        return setColour(self, nr, ng, nb, a or 1)
    end
    fs:SetTextColor(1, 1, 1)
    return fs
end

-- The game's search box. onChange(text) runs on every change.
function OxedHub:PageSearch(parent, width, onChange)
    -- ⚠ SetAutoFocus(false) first thing: a new EditBox takes the keyboard.
    local ok, box = pcall(CreateFrame, "EditBox", nil, parent, "SearchBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate") end
    box:SetAutoFocus(false)
    box:SetSize(width, 20)
    box:HookScript("OnTextChanged", function(self) onChange(self:GetText() or "") end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

-- A tick box on the page with its label in ink. onClick(on).
function OxedHub:PageCheck(parent, label, onClick)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(22, 22)
    box.text:SetFontObject("GameFontHighlightSmall")
    OxedHub.OnPaper(box.text)
    box.text:SetText(label)
    box:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return box
end

-- An icon tab on the top bar, number i from the left. SetActive(on) lights it,
-- SetCount(n) writes a number in its corner (none at 0).
function OxedHub:PageTab(f, i, icon, label, onClick)
    local t = CreateFrame("Button", nil, f)
    t:SetSize(36, 36)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", 74 + (i - 1) * 46, -34)
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetAllPoints()
    t.icon:SetTexture(icon)
    t.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    t.border = t:CreateTexture(nil, "OVERLAY")
    t.border:SetSize(60, 60)
    t.border:SetPoint("CENTER")
    t.border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    t.selected = t:CreateTexture(nil, "OVERLAY", nil, 2)
    t.selected:SetPoint("TOPLEFT", -3, 3)
    t.selected:SetPoint("BOTTOMRIGHT", 3, -3)
    t.selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    t.selected:SetBlendMode("ADD")
    t.selected:Hide()
    t.count = t:CreateFontString(nil, "OVERLAY", "NumberFontNormal", 3)
    t.count:SetPoint("BOTTOMRIGHT", -1, 2)
    t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    t:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(label, 1, 1, 1)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t:SetScript("OnClick", onClick)
    function t:SetActive(on) self.selected:SetShown(on and true or false) end
    function t:SetCount(n) self.count:SetText(n > 0 and tostring(n) or "") end
    return t
end

-- The house's red button.
function OxedHub:PageButton(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if self.UI and self.UI.ApplyRedButtonStyle then self.UI:ApplyRedButtonStyle(b) end
    return b
end

-- A menu of one choice: options is a list of { value, text }. Without the
-- game's menus a click steps to the next one.
function OxedHub:ChoiceMenu(owner, title, options, current, onPick)
    local shown = false
    if MenuUtil and MenuUtil.CreateContextMenu then
        shown = pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
            if title then root:CreateTitle(title) end
            for _, option in ipairs(options) do
                root:CreateRadio(option[2],
                    function() return current() == option[1] end,
                    function() onPick(option[1]) end)
            end
        end)
    end
    if shown or #options == 0 then return end
    local nextOne = options[1][1]
    for i, option in ipairs(options) do
        if option[1] == current() then nextOne = (options[i + 1] or options[1])[1] end
    end
    onPick(nextOne)
end
