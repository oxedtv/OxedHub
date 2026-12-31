-- ============================================================================
-- Oxed Screen VFX: the winter page of the main window's slider
--
-- "Build your snowman!": the first page while Winter Veil runs (UI.lua gives it
-- its frame, its place and its turn). He is built once by himself when the page
-- opens; then the player builds one, a click for each part, and a click on the
-- finished snowman makes him wave or lift his hat. One button puts him on the
-- screen and a tick has him built on flights (Winter.lua), the module on or off.
--
-- From December 31 the page opens with the New Year's greeting beside him, and
-- a button that sets off the fireworks (NewYear.lua). Another button swaps the
-- greeting for the building, and back.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local VFX = OxedHub.ScreenVFX
local Winter = VFX and VFX.Winter
if not Winter then return end

local Card = {}
VFX.SnowmanCard = Card

-- What the button says before each step.
local STEPS = {
    "Roll the first ball", "Roll the second ball", "Now the head",
    "Give him arms", "Wrap him in a scarf", "Put on his hat", "Hand him his gear",
}

-- Whether the page has its turn: Winter Veil, and the Modules section in use.
function Card:IsAllowed()
    local S = OxedHub.Sections
    return Winter:IsSeason() and (not S or S:IsEnabled("Modules"))
end

local function Text(card, font, size, r, g, b, flags)
    local fs = card:CreateFontString(nil, "OVERLAY", font)
    local name = fs:GetFont()
    if name then fs:SetFont(OxedHub:GetFont(name), size, flags or "") end
    fs:SetTextColor(r, g, b, 1)
    fs:SetJustifyH("LEFT")
    return fs
end

local function RedButton(card, width, text)
    local b = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    b:SetSize(width, 26)
    b:SetText(text)
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
    return b
end

-- The New Year's greeting, over the whole of `card` but his place on the right.
-- `onBuild` is called by the button that goes to the building.
local function NewGreeting(card, onBuild)
    local page = CreateFrame("Frame", nil, card)
    page:SetAllPoints(card)
    page:Hide()

    local title = Text(page, "QuestFont_Shadow_Huge", 20, 1, 0.82, 0)
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 55, -30)
    title:SetText(L["From our family to yours"])

    local heading = Text(page, "GameFontNormalHuge", 30, 0.62, 0.87, 1, "THICKOUTLINE")
    heading:SetPoint("TOPLEFT", card, "TOPLEFT", 55, -58)
    heading:SetPoint("TOPRIGHT", card, "TOPRIGHT", -372, -58)

    local text = Text(page, "GameFontHighlight", 17, 0.22, 0.16, 0.12)
    text:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -10)
    text:SetPoint("TOPRIGHT", heading, "BOTTOMRIGHT", 0, -10)
    text:SetShadowOffset(0, 0)
    text:SetText(L["May you find every rare mount, beat every boss in the game and stay strong in life! All the best to you and your family."])

    local sign = Text(page, "QuestFont_Shadow_Huge", 18, 1, 0.82, 0)
    sign:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -10)
    sign:SetText(L["The OxedHub team"])

    local launch = RedButton(page, 230, L["Set off the fireworks!"])
    launch:SetHeight(32)
    launch:SetPoint("TOPLEFT", sign, "BOTTOMLEFT", 0, -14)
    launch:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:AddLine(L["New Year's wishes"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Fireworks over the whole screen for about 40 seconds, with sound and a wish in every burst. This window closes for them. Escape or a fight ends the show."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    launch:SetScript("OnLeave", function() GameTooltip:Hide() end)
    launch:SetScript("OnClick", function()
        VFX.NewYear:Play()
        -- It would stand in front of them. In a fight nothing started: it stays.
        if not InCombatLockdown() and OxedHub.UI and OxedHub.UI.HideMainWindow then OxedHub.UI:HideMainWindow() end
    end)

    local build = RedButton(page, 200, L["Build a snowman"])
    build:SetPoint("LEFT", launch, "RIGHT", 10, 0)
    build:SetScript("OnClick", onBuild)

    page:SetScript("OnShow", function()
        heading:SetText(L["HAPPY NEW YEAR %d!"]:format(VFX.NewYear:Year()))
    end)
    return page
end

-- Fills `slide`, a page of the slider.
function Card:Fill(slide)
    if self.man then return end

    -- The building: all but the snowman himself.
    local card = CreateFrame("Frame", nil, slide)
    card:SetAllPoints(slide)

    local title = Text(card, "QuestFont_Shadow_Huge", 20, 1, 0.82, 0)
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 55, -34)
    title:SetText(L["Happy Winter Veil"])

    local heading = Text(card, "GameFontNormalHuge", 28, 0.62, 0.87, 1, "THICKOUTLINE")
    heading:SetPoint("TOPLEFT", card, "TOPLEFT", 55, -62)
    heading:SetPoint("TOPRIGHT", card, "TOPRIGHT", -372, -62)
    heading:SetText(L["BUILD YOUR SNOWMAN!"])

    local text = Text(card, "GameFontHighlight", 15, 0.22, 0.16, 0.12)
    text:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -10)
    text:SetPoint("TOPRIGHT", heading, "BOTTOMRIGHT", 0, -10)
    text:SetShadowOffset(0, 0)
    text:SetText(L["One click, one part: three balls of snow, arms, a scarf, then the hat and gear of your class. When he is ready, click him and see what he does."])

    local build = RedButton(card, 200, L["Build your own"])
    build:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)

    local screen = RedButton(card, 200, "")
    screen:SetPoint("LEFT", build, "RIGHT", 10, 0)
    screen:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:AddLine(L["The snowman on your screen"], 1, 0.82, 0)
        GameTooltip:AddLine(L["He stands on a snowdrift at the foot of the screen while Winter Veil runs, behind your bars and windows, and leaves during a fight. His place and size are in the options of Oxed Screen VFX, on the Winter tab."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    screen:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local flights = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
    flights:SetSize(26, 26)
    flights:SetPoint("TOPLEFT", build, "BOTTOMLEFT", -4, -10)
    local label = Text(card, "GameFontHighlight", 15, 0.22, 0.16, 0.12)
    label:SetPoint("LEFT", flights, "RIGHT", 4, 0)
    label:SetShadowOffset(0, 0)
    label:SetText(L["Build one on every flight path: ready when you land"])

    local dress = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
    dress:SetSize(26, 26)
    dress:SetPoint("TOPLEFT", flights, "BOTTOMLEFT", 0, 2)
    local dressLabel = Text(card, "GameFontHighlight", 15, 0.22, 0.16, 0.12)
    dressLabel:SetPoint("LEFT", dress, "RIGHT", 4, 0)
    dressLabel:SetShadowOffset(0, 0)
    dressLabel:SetText(L["Dress him as the class I am playing"])

    -- He stands on the right, a button over him so he can be clicked.
    local stage = CreateFrame("Button", nil, slide)
    stage:SetPoint("TOPRIGHT", slide, "TOPRIGHT", -45, 0)
    stage:SetPoint("BOTTOMRIGHT", slide, "BOTTOMRIGHT", -45, 0)
    stage:SetWidth(310)
    local man = Winter:NewMan(stage)
    self.man = man

    local step = 0   -- parts the player has added; 0: he is not building

    -- The greeting has the page first, until the player asks for the building.
    local greeting, back
    local building = false
    local function Turn()
        local NewYear = VFX.NewYear
        local on = NewYear and NewYear:IsOn() or false
        if on and not greeting then
            greeting = NewGreeting(slide, function() building = true; Turn() end)
            back = RedButton(card, 170, L["New Year's wishes"])
            back:SetPoint("TOPRIGHT", card, "TOPRIGHT", -372, -28)
            back:SetScript("OnClick", function() building = false; Turn() end)
        end
        if greeting then
            greeting:SetShown(on and not building)
            back:SetShown(on)
        end
        card:SetShown(building or not on)
    end

    local function Label()
        if step > 0 or man.byHand then
            build:SetText(step < man:Stages() and L[STEPS[step + 1]] or L["Build another"])
        else
            build:SetText(L["Build your own"])
        end
    end

    local function Refresh()
        screen:SetText(Winter:IsStanding() and L["Take him off my screen"] or L["Put him on my screen"])
        local s = VFX.GetSettings()
        flights:SetChecked(s and s.winterFlight and true or false)
        dress:SetChecked(s and s.winterClass and true or false)
        Label()
    end

    local function Next()
        if not man.byHand or step >= man:Stages() then
            man.byHand, step = true, 0
            man:Begin()
        else
            step = step + 1
            man:Add(step)
        end
        Label()
    end

    build:SetScript("OnClick", Next)
    stage:SetScript("OnClick", function()
        if man.byHand and step < man:Stages() then Next() else man:Act() end
    end)
    screen:SetScript("OnClick", function()
        Winter:SetStanding(not Winter:IsStanding())
        Refresh()
    end)
    flights:SetScript("OnClick", function(b)
        Winter:SetFlights(b:GetChecked() and true or false)
    end)

    dress:SetScript("OnClick", function(b)
        local s = VFX.GetSettings()
        if not s then return end
        s.winterClass = b:GetChecked() and true or false
        Winter:Refresh()
        if man.byHand and step < man:Stages() then   -- half built: from the start
            man.byHand, step = nil, 0
            man:Build()
        else
            man:Redress()
            if man.byHand then step = man:Stages() end
        end
        Label()
    end)

    local function Place()
        local h = stage:GetHeight()
        if not h or h < 50 then return end
        man:Place(155, h * 0.13, h * 0.8 / 3.07)
    end
    stage:SetScript("OnSizeChanged", Place)

    -- The page's turn in the slider came or went, or the window opened.
    local active = false
    local function Look()
        Turn()
        Refresh()
        Place()
        if active and slide:IsVisible() then
            if man.mode then man:Redress() else man:Build() end
        end
    end
    function slide:SetActive(on)
        active = on
        if on then Look() end
    end
    slide:SetScript("OnShow", Look)
    slide:SetScript("OnHide", function()
        building = false
        man.byHand, step = nil, 0
        man:Clear()
    end)
end
