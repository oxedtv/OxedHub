-- ============================================================================
-- Quality of Life: housing (part of the Quality of Life module, main game)
--
--   * A clock in the house editor, which hides the minimap and its clock.
--   * Teleport home: the player's houses, for the Teleports module, and a
--     macro that takes you home from an action bar.
--   * Decor search is in DecorSearch.lua; its button is on this tab.
--
-- ⚠ Notes for whoever edits this next:
--   * C_Housing.TeleportHome is restricted: only a secure button may call it.
--     SecureActionButtonTemplate has an action for it, type "teleporthome",
--     which reads house-neighborhood-guid, house-guid and house-plot-id.
--   * The macro is "/click OxedHubTeleportHome", so that button has to exist
--     again after every login: it is made at Start once the macro was asked
--     for (hMacro), and only out of combat.
--   * The houses arrive by event (PLAYER_HOUSE_LIST_UPDATED) after asking.
-- ============================================================================

local addonName, OxedHub = ...
if not OxedHub.IsMainline then return end

local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer

local PREFIX = "|cff00ccffOxedHub:|r "

local function Plain(v)
    if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

-- ── The player's houses ─────────────────────────────────────────────────────
-- Shared with Teleports, whether Quality of Life is on or not. Nothing is
-- asked of the game until somebody calls Request.

local Housing = {}
OxedHub.Housing = Housing

local houses = {}
local listeners = {}
local houseEvents = CreateFrame("Frame")

function Housing:Houses() return houses end

-- fn runs whenever the list has changed.
function Housing:OnHouses(fn) listeners[#listeners + 1] = fn end

function Housing:Request()
    if not (C_Housing and C_Housing.GetPlayerOwnedHouses) then return end
    houseEvents:RegisterEvent("PLAYER_HOUSE_LIST_UPDATED")
    pcall(C_Housing.GetPlayerOwnedHouses)
end

-- Points a secure button at a house. Out of combat only. suffix "2" sets what
-- the right button does.
function Housing:Aim(button, house, suffix)
    suffix = suffix or ""
    button:SetAttribute("type" .. suffix, house and "teleporthome" or nil)
    button:SetAttribute("house-neighborhood-guid" .. suffix, house and house.neighborhood or nil)
    button:SetAttribute("house-guid" .. suffix, house and house.guid or nil)
    button:SetAttribute("house-plot-id" .. suffix, house and house.plot or nil)
end

houseEvents:SetScript("OnEvent", function(_, _, infos)
    if type(infos) ~= "table" then return end
    local list, same = {}, true
    for _, info in ipairs(infos) do
        local guid, neighborhood, plot = Plain(info.houseGUID), Plain(info.neighborhoodGUID), Plain(info.plotID)
        if guid and neighborhood and plot then
            local name = Plain(info.houseName)
            if name == "" then name = nil end
            list[#list + 1] = {
                guid = guid, neighborhood = neighborhood, plot = plot,
                name = name or L["Your house"], where = Plain(info.neighborhoodName),
            }
            local old = houses[#list]
            if not old or old.guid ~= guid or old.plot ~= plot or old.neighborhood ~= neighborhood then same = false end
        end
    end
    if same and #list == #houses then return end
    houses = list
    for _, fn in ipairs(listeners) do fn() end
end)

-- ── The tab's own part ──────────────────────────────────────────────────────

local Part = {}
OxedHub.QoLHousing = Part

local settings
local running = false
local events = CreateFrame("Frame")

-- ── Clock ───────────────────────────────────────────────────────────────────

local clock, clockHooked

-- Local or realm time, as the game's own clock is set.
local function TimeText()
    local hour, minute
    local useLocal = GetCVarBool and GetCVarBool("timeMgrUseLocalTime")
    if not useLocal and GetGameTime then
        hour, minute = GetGameTime()
    else
        local now = date("*t")
        hour, minute = now.hour, now.min
    end
    if settings.hClock24 then return ("%d:%02d"):format(hour, minute) end
    local suffix = hour >= 12 and (TIMEMANAGER_PM or "PM") or (TIMEMANAGER_AM or "AM")
    return ("%d:%02d %s"):format((hour + 11) % 12 + 1, minute, suffix)
end

local function UpdateClock()
    local editor = HouseEditorFrame
    if not editor then return end
    if not clockHooked then
        clockHooked = true
        editor:HookScript("OnShow", UpdateClock)
    end
    local on = running and settings.hClock == true
    if not on then
        if clock then clock:Hide() end
        return
    end
    if not clock then
        clock = CreateFrame("Frame", nil, editor)
        clock:SetSize(90, 26)
        clock:SetPoint("TOP", editor, "TOP", 0, -8)
        clock:SetFrameStrata("HIGH")
        local bg = clock:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.45)
        clock.text = clock:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        clock.text:SetPoint("CENTER")
        clock.wait = 0
        -- Runs only while the editor is open: the clock is its child.
        clock:SetScript("OnUpdate", function(self, elapsed)
            self.wait = self.wait - elapsed
            if self.wait > 0 then return end
            self.wait = 1
            self.text:SetText(TimeText())
        end)
    end
    clock.wait = 0
    clock:Show()
end

-- ── Teleport home macro ─────────────────────────────────────────────────────

local MACRO_NAME = "OxHome"
local BUTTON_NAME = "OxedHubTeleportHome"
local MACRO_ICON = "INV_Misc_Rune_01"
local homeButton

local function UpdateHomeButton()
    if InCombatLockdown() or not (settings and settings.hMacro) then return end
    if not homeButton then
        homeButton = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
        homeButton:SetSize(1, 1)
        homeButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
        homeButton:SetAlpha(0)
        homeButton:EnableMouse(false)
        homeButton:RegisterForClicks("AnyUp")
        -- "/click" is a release, whatever the player's "cast on key down" is.
        homeButton:SetAttribute("useOnKeyDown", false)
    end
    Housing:Aim(homeButton, running and houses[1] or nil, "1")
    Housing:Aim(homeButton, running and (houses[2] or houses[1]) or nil, "2")
end

local function MakeMacro()
    if InCombatLockdown() then
        print(PREFIX .. L["Macros cannot be changed in combat."])
        return
    end
    settings.hMacro = true
    Housing:Request()
    UpdateHomeButton()
    local body = "/click [btn:2] " .. BUTTON_NAME .. " RightButton; " .. BUTTON_NAME
    local index = GetMacroIndexByName and GetMacroIndexByName(MACRO_NAME) or 0
    local ok, made
    if index and index > 0 then
        ok, made = pcall(EditMacro, index, MACRO_NAME, MACRO_ICON, body)
    else
        ok, made = pcall(CreateMacro, MACRO_NAME, MACRO_ICON, body, false)
    end
    if ok and made then
        print(PREFIX .. (L["The macro %s is in your general macros. Drag it to an action bar."]):format("|cffffd100" .. MACRO_NAME .. "|r"))
        if ShowMacroFrame then pcall(ShowMacroFrame) end
    else
        print(PREFIX .. L["Your general macros are full. Delete one and try again."])
    end
end

-- ── Start and stop ──────────────────────────────────────────────────────────

Housing:OnHouses(function() UpdateHomeButton() end)

events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == "Blizzard_HouseEditor" then UpdateClock() end
    else
        UpdateHomeButton()
    end
end)

function Part:Apply()
    if not (running and settings) then return end
    events:RegisterEvent("ADDON_LOADED")
    UpdateClock()
    if settings.hMacro then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        if #houses == 0 then
            C_Timer.After(4, function() if running then Housing:Request() end end)
        end
        UpdateHomeButton()
    end
end

function Part:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Part:Stop()
    running = false
    events:UnregisterAllEvents()
    if settings then
        UpdateClock()
        UpdateHomeButton()
    end
end

-- ── Options ─────────────────────────────────────────────────────────────────

function Part:Build(left, right, config)
    settings = settings or config
    local function Changed() Part:Apply() UpdateClock() end

    left:Heading("House editor")
    left:AddCheckbox(settings, "hClock", "Show a clock in the house editor",
        "The editor hides the minimap and its clock. Local or realm time, as your game clock is set.", Changed)
    left:AddCheckbox(settings, "hClock24", "24-hour clock", nil, Changed)

    left:Heading("Teleport home")
    left:AddNote("Teleports shows your houses beside the hearthstones. The macro does the same from an action bar: left click your first house, right click your second.")
    left:Buttons({ { text = "Make a Teleport Home macro", width = 230, onClick = MakeMacro } })
    left:AddModuleLinks("Related modules", { "teleports" })

    right:Heading("Decor search")
    right:AddNote("Finds decor by where it comes from: a vendor, a zone, an achievement, a quest.")
    right:Buttons({ { text = "Open decor search", width = 190, onClick = function()
        if OxedHub.DecorSearch then OxedHub.DecorSearch:Toggle(settings) end
    end } })
    right:AddNote("/oxdecor opens it too.")
end
