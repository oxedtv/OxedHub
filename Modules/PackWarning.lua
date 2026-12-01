local addonName, OxedHub = ...

-- ── The packs warning ────────────────────────────────────────────────────────
-- A window at login, on top of everything, for anyone who has not installed
-- both media packs: how many days are left before OxedHub's sounds and
-- animations leave it (OxedHub.PackMove, in WhatsNew.lua), what that means,
-- and each pack's link to copy.
--
-- Once a day at most (the day is kept account-wide), never once both packs
-- are in, and never again after "Don't show this again".
--
-- ⚠ Its link boxes are EditBoxes: SetAutoFocus(false) on each, or the first
-- one takes the keyboard the moment the window is built.

local Warning = {}
OxedHub.PackWarning = Warning

local LOGO = {
    sounds     = "Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\OxedHub_SoundPack.png",
    animations = "Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\OxedHub_animationPack.png",
}

local frame

local function Store()
    if type(OxedHubDB) ~= "table" then return nil end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    return OxedHubDB.globalSettings
end

local function Installed(key)
    local pack = OxedHub.PackMove and OxedHub.PackMove.links[key]
    return pack and type(_G[pack.global]) == "table"
end

local function Today()
    return date("%Y-%m-%d")
end

local function Sized(fs, size, flags)
    local name = fs:GetFont()
    if name then fs:SetFont(OxedHub:GetFont(name), size, flags or "") end
end

-- One pack: its logo, whether it is installed, and its link to copy.
local function PackRow(f, key, index)
    local L = OxedHub.L
    local pack = OxedHub.PackMove.links[key]
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(250, 230)
    -- Under the explanation, however many lines that took.
    row:SetPoint("TOP", f.explain, "BOTTOM", index == 1 and -135 or 135, -18)

    local logo = row:CreateTexture(nil, "ARTWORK")
    logo:SetSize(130, 130)
    logo:SetPoint("TOP", row, "TOP", 0, 0)
    logo:SetTexture(LOGO[key])

    local status = row:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    status:SetPoint("TOP", logo, "BOTTOM", 0, -4)
    Sized(status, 18, "OUTLINE")
    row.status = status

    local hint = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", status, "BOTTOM", 0, -6)
    hint:SetText(L["Copy the link (Ctrl+C):"])

    local edit = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    edit:SetAutoFocus(false)   -- never take the keyboard on its own
    edit:SetSize(236, 20)
    edit:SetPoint("TOP", hint, "BOTTOM", 0, -4)
    edit:SetText(pack.url)
    edit:SetCursorPosition(0)
    -- Read only: whatever is typed, the link comes back.
    edit:SetScript("OnTextChanged", function(self, user)
        if user then
            self:SetText(pack.url)
            self:HighlightText()
        end
    end)
    edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    local copy = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    copy:SetSize(170, 24)
    copy:SetPoint("TOP", edit, "BOTTOM", 0, -6)
    copy:SetText(key == "sounds" and L["Sounds Pack Link"] or L["Animations Pack Link"])
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(copy) end
    copy:SetScript("OnClick", function()
        edit:SetFocus()
        edit:HighlightText()
    end)
    return row
end

local function Build()
    local L = OxedHub.L
    local f = CreateFrame("Frame", "OxedHubPackWarningFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(620, 700)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    -- Over the What's New window (level 300 in the same strata).
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(400)
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "OxedHubPackWarningFrame")
    if f.TitleText then f.TitleText:SetText("Oxed Hub") end
    -- The template's X goes through HideUIPanel, which does nothing in combat.
    if f.CloseButton then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
    if OxedHub.UI and OxedHub.UI.ApplyToysBackground then
        OxedHub.UI.ApplyToysBackground(f, 0.97)
    end

    local attention = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    attention:SetPoint("TOP", f, "TOP", 0, -32)
    Sized(attention, 20, "OUTLINE")
    attention:SetTextColor(1, 0.82, 0, 1)
    attention:SetText(L["Please read this carefully"])

    -- "1 DAY LEFT", centred as one line.
    local count = CreateFrame("Frame", nil, f)
    count:SetSize(10, 76)
    count:SetPoint("TOP", f, "TOP", 0, -58)
    f.count = count
    local days = count:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    days:SetPoint("LEFT", count, "LEFT", 0, 0)
    Sized(days, 72, "THICKOUTLINE")
    f.days = days
    local daysLabel = count:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    daysLabel:SetPoint("BOTTOMLEFT", days, "BOTTOMRIGHT", 12, 8)
    Sized(daysLabel, 42, "THICKOUTLINE")
    f.daysLabel = daysLabel

    local message = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    message:SetPoint("TOPLEFT", f, "TOPLEFT", 34, -140)
    message:SetPoint("TOPRIGHT", f, "TOPRIGHT", -34, -140)
    message:SetJustifyH("CENTER")
    Sized(message, 20, "OUTLINE")
    message:SetTextColor(0.9, 0.15, 0.1, 1)
    f.message = message

    -- Why, then how. The window's background is dark: light text.
    local explain = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    explain:SetPoint("TOPLEFT", f, "TOPLEFT", 44, -200)
    explain:SetPoint("TOPRIGHT", f, "TOPRIGHT", -44, -200)
    explain:SetJustifyH("LEFT")
    explain:SetSpacing(4)
    Sized(explain, 15)
    explain:SetTextColor(0.92, 0.88, 0.8, 1)
    local lastBullet = L["    by itself. Your triggers keep working and there is nothing to set up again."]:gsub("^%s+", "")
    explain:SetText(table.concat({
        L["•  To make OxedHub lighter, its sounds and animations move into two packs."],
        L["•  A small set stays in OxedHub; the rest leaves it when the timer runs out."],
        L["•  Install the packs and every sound and animation you picked switches over"] .. " " .. lastBullet,
        "|cffffd100" .. L["Click a pack's link on the right, install it with CurseForge, then type /reload. Do it for both packs."] .. "|r",
    }, "\n"))
    f.explain = explain

    f.rows = {
        sounds = PackRow(f, "sounds", 1),
        animations = PackRow(f, "animations", 2),
    }

    local later = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    later:SetSize(190, 26)
    later:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 18)
    later:SetText(L["Remind me tomorrow"])
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(later) end
    later:SetScript("OnClick", function() f:Hide() end)

    local never = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    never:SetSize(190, 26)
    never:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 18)
    never:SetText(L["Don't show this again"])
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(never) end
    never:SetScript("OnClick", function()
        local db = Store()
        if db then db.packWarningOff = true end
        f:Hide()
    end)
    never:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["The packs stay on the main page's first card, and /oxpacks shows it."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    never:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Seen today, whichever way it is closed.
    f:SetScript("OnHide", function()
        local db = Store()
        if db then db.packWarningDay = Today() end
    end)

    if OxedHub.Sign then OxedHub:Sign(f) end
    return f
end

-- Fills in the count, the message and each pack's state.
local function Fill(f)
    local L = OxedHub.L
    local left = OxedHub.PackMove.DaysLeft()
    if left > 0 then
        f.days:SetText(tostring(left))
        f.daysLabel:SetText(left == 1 and L["DAY LEFT"] or L["DAYS LEFT"])
        f.message:SetText(L["Install both packs now, or OxedHub's sounds and animations will be gone!"])
        f.days:Show()
    else
        f.days:SetText("")
        f.days:Hide()
        f.daysLabel:SetText(L["Now in their own packs"])
        f.message:SetText(L["From today OxedHub's sounds and animations are in two packs. Install both: they connect by themselves."])
        -- Said as done, not as coming.
        f.explain:SetText(table.concat({
            L["•  Since 1 December, OxedHub's sounds are in the Sounds Pack and its animations in the Animations Pack."],
            L["•  Install both and they connect by themselves: every sound and animation you picked plays again, your triggers keep working, nothing to set up."],
            L["•  Without them OxedHub keeps only the Effects sounds and the two Hello mascots."],
            "|cffffd100" .. L["Click a pack's link below, install it with CurseForge, then type /reload. Do it for both packs."] .. "|r",
        }, "\n"))
    end
    local r, g, b = 1, 0.55, 0.1
    if left <= 3 then r, g, b = 0.9, 0.15, 0.1 end
    f.days:SetTextColor(r, g, b, 1)
    f.daysLabel:SetTextColor(r, g, b, 1)
    -- Centre "1 DAY LEFT" as a whole.
    local width = (left > 0 and (f.days:GetStringWidth() + 12) or 0) + f.daysLabel:GetStringWidth()
    f.count:SetWidth(math.max(10, width))
    if left > 0 then
        f.daysLabel:ClearAllPoints()
        f.daysLabel:SetPoint("BOTTOMLEFT", f.days, "BOTTOMRIGHT", 12, 8)
    else
        f.daysLabel:ClearAllPoints()
        f.daysLabel:SetPoint("LEFT", f.count, "LEFT", 0, 0)
    end
    for key, row in pairs(f.rows) do
        if Installed(key) then
            row.status:SetText(L["|cff20a020Installed|r"])
        else
            row.status:SetText(L["|cffb02020Not installed|r"])
        end
    end
end

function Warning:ShouldShow()
    if not OxedHub.PackMove then return false end
    if Installed("sounds") and Installed("animations") then return false end
    local db = Store()
    if not db or db.packWarningOff then return false end
    return db.packWarningDay ~= Today()
end

function Warning:Show()
    if InCombatLockdown() then return end
    frame = frame or Build()
    Fill(frame)
    frame:Show()
    frame:Raise()
end

-- After the What's New window (4 seconds), so this one lands on top.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.After(6, function()
        if Warning:ShouldShow() then Warning:Show() end
    end)
end)
