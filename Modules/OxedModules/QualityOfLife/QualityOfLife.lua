-- ============================================================================
-- Quality of Life (built-in OxedHub module)
-- Small conveniences, each its own switch:
--
--   * Handy Lockpick (rogues, and mechagnomes with Skeleton Pinkie):
--     right-click a locked lockbox in your bags to pick it.
--   * Map Player Ping: your arrow on the world map pings when the map
--     opens, and whenever Alt is pressed with the map open.
--   * /way [#mapID] x y: a map pin from chat, and a countdown under the
--     waypoint when the event it points at has a time left.
--   * Screen clutter: hide the talking head, the zone name and the event
--     toasts, or let the toasts pass clicks through.
--   * Secrets: a checklist of secret mounts, pets, toys and puzzles whose
--     steps tick off by themselves (Secrets.lua, /oxsecrets).
--   * Automation (Automation.lua, its own options window): skip cinematics,
--     hide chosen red errors, open boxes, learn mounts / pets / toys, the
--     combat log, and the keystone at the font.
--
-- ⚠ Notes for whoever edits this next:
--   * Handy Lockpick puts a SecureActionButton over the bag slot while the
--     mouse is on a lockbox. A secure button can only be shown, moved or
--     given a macro out of combat, so everything happens only while
--     InCombatLockdown() is false, and PLAYER_REGEN_DISABLED (which still
--     allows it) hides the button on the way into a fight.
--   * The left button passes through to the bag slot (drag, pick up); only
--     the right button is the button's own.
--   * Whether a box is locked is read from its tooltip: a "Locked" line in
--     white can be picked, in red your skill is too low.
--   * Not at a bank, mailbox, merchant or trade window: there a right-click
--     on a bag item means something else.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled  = false,   -- off until the player switches it on
    lockpick = true,    -- Handy Lockpick
    lockpickHint      = true,    -- "<Right-click to pick the lock>" in the box's tooltip
    lockpickHighlight = true,    -- a blue glow over a box that can be picked
    lockpickSound     = "None",  -- played when the lock is picked
    secrets  = true,    -- the Secrets checklist
    secretsAlerts = true, -- a chat line when a secret's step is done
    secretsSound        = "None",  -- played when a secret is collected
    secretsStartMissing = false,   -- the list opens showing only what is missing
    secretsMinimap      = false,   -- a minimap button that opens the list
    mapPing    = true,     -- ping your arrow when the world map opens
    mapPingAlt = true,     -- and when Alt is pressed with the map open
    wayCommand    = true,  -- /way x y (only when no other addon has /way)
    waypointTimer = true,  -- a countdown under a tracked event's waypoint
    hideTalkingHead   = false, -- the talking head box is closed as it opens
    hideZoneText      = false, -- no zone name in the middle of the screen
    hideEventToasts   = false, -- no level up / renown / discovery toasts
    toastClickThrough = true,  -- toasts that show let clicks through
    -- Automation (Automation.lua). Off until chosen: these act on their own.
    skipCinematics = "off",    -- "off", "seen" (already watched) or "all"
    errResource    = false,    -- hide "Not enough rage" and the like
    errCooldown    = false,    -- hide "Spell is not ready yet" and the like
    errRange       = false,    -- hide out of range, facing, line of sight
    errTarget      = false,    -- hide no target / invalid target
    openBoxes      = false,    -- open "Right Click to Open" bags and boxes
    learnItems     = false,    -- a button to learn mounts, pets and toys in the bags
    combatLog      = false,    -- combat log on in the places ticked below
    logRaids       = true,
    logMythicPlus  = true,
    logDelves      = false,
    logPvP         = false,
    keyInsert      = false,    -- put the key into the font
    keyStartOnPull = false,    -- start the key when a pull timer ends
    -- learnPoint / learnX / learnY are written when the learn button is moved.
    -- secretsChain (furthest step of in-order chains, per character) is a
    -- table and is made in Secrets:Start.
}

local settings
local optionsWindow
local running = false

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- ── Handy Lockpick ──────────────────────────────────────────────────────────

local ROGUE_PICK_LOCK = 1804
local PINKIE = 312890              -- Mechagnome: Skeleton Pinkie
local LOCKED_TEXT = LOCKED or "Locked"
local NPC_BANK, NPC_GUILDBANK, NPC_MAIL, NPC_TRADE, NPC_MERCHANT = 8, 10, 17, 1, 5
local NPC_CHAR_BANK, NPC_ACCOUNT_BANK = 67, 68

local pickButton                   -- the secure button, built on first use
local hookedTooltip = false
local lockEvents = CreateFrame("Frame")

-- The spell this character picks locks with, or nil.
local function PickLockSpell()
    local _, _, classID = UnitClass("player")
    local _, _, raceID = UnitRace("player")
    local spell
    if classID == 4 then spell = ROGUE_PICK_LOCK elseif raceID == 37 then spell = PINKIE end
    if not spell then return nil end
    if IsPlayerSpell and not IsPlayerSpell(spell) then return nil end
    return spell
end

local function SpellName(spell)
    if C_Spell and C_Spell.GetSpellName then return Plain(C_Spell.GetSpellName(spell)) end
    if GetSpellInfo then return Plain((GetSpellInfo(spell))) end
    return nil
end

local function Interacting(kind)
    local m = C_PlayerInteractionManager
    if not (m and m.IsInteractingWithNpcOfType) then return false end
    local ok, yes = pcall(m.IsInteractingWithNpcOfType, kind)
    return ok and Plain(yes) == true
end

local function BusyElsewhere()
    return Interacting(NPC_BANK) or Interacting(NPC_GUILDBANK) or Interacting(NPC_MAIL)
        or Interacting(NPC_TRADE) or Interacting(NPC_MERCHANT)
        or Interacting(NPC_CHAR_BANK) or Interacting(NPC_ACCOUNT_BANK)
        or (MerchantFrame and MerchantFrame:IsShown())
end

-- A white "Locked" line near the top of the tooltip: pickable.
local function IsPickable(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    for i = 2, math.min(#data.lines, 5) do
        local line = data.lines[i]
        local text = line and Plain(line.leftText)
        if type(text) == "string" and text:find(LOCKED_TEXT, 1, true) then
            local c = line.leftColor
            if c and c.GetRGB then
                local r, g, b = c:GetRGB()
                -- Red: the skill is too low to open it.
                if r > 0.9 and g < 0.3 and b < 0.3 then return false end
            end
            return true
        end
    end
    return false
end

local function MouseFocus()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        return foci and foci[1]
    end
    return GetMouseFocus and GetMouseFocus()
end

local function HidePickButton()
    if not pickButton or InCombatLockdown() then return end
    pickButton:Hide()
    pickButton.bag, pickButton.slot, pickButton.owner = nil, nil, nil
    pickButton:SetScript("OnUpdate", nil)
end

local function PickButton_OnEnter(self)
    if not (self.bag and self.slot) then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    self.ownTooltip = true
    GameTooltip:SetBagItem(self.bag, self.slot)
    self.ownTooltip = false
    if settings.lockpickHint then
        GameTooltip:AddLine(L["<Right-click to pick the lock>"], 0.4, 0.73, 1, true)
    end
    GameTooltip:Show()
end

local function BuildPickButton()
    if pickButton then return end
    local b = CreateFrame("Button", "OxedHubLockpickButton", UIParent, "SecureActionButtonTemplate")
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    b:RegisterForClicks("RightButtonUp", "RightButtonDown")
    if b.SetPassThroughButtons then b:SetPassThroughButtons("LeftButton") end
    b:SetAttribute("type2", "macro")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.4, 0.73, 1, 0.25)
    b.glow = hl
    b:SetScript("OnEnter", PickButton_OnEnter)
    b:SetScript("OnLeave", function()
        GameTooltip:Hide()
        HidePickButton()
    end)
    b:Hide()
    pickButton = b
end

-- Gone once the bag slot under it is closed.
local function WatchOwner(self)
    if not (self.owner and self.owner:IsVisible()) then HidePickButton() end
end

local function ShowPickButton(owner, bag, slot)
    local spell = PickLockSpell()
    local name = spell and SpellName(spell)
    if not name then return end
    BuildPickButton()
    local b = pickButton
    b.bag, b.slot, b.owner = bag, slot, owner
    b:SetAttribute("macrotext2", ("/cast %s\n/use %d %d"):format(name, bag, slot))
    local x, y = owner:GetCenter()
    local w, h = owner:GetSize()
    if not (x and y and w and h) then return end
    local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    b:ClearAllPoints()
    b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * scale, y * scale)
    b:SetSize(w * scale, h * scale)
    b.glow:SetShown(settings.lockpickHighlight ~= false)
    b:SetScript("OnUpdate", WatchOwner)
    b:Show()
end

-- Called after the game fills the tooltip for a bag slot.
local function OnSetBagItem(_, bag, slot)
    if not (running and settings.lockpick) then return end
    if pickButton and pickButton.ownTooltip then return end
    if type(bag) ~= "number" or type(slot) ~= "number" then return end
    if pickButton and pickButton:IsShown() and pickButton.bag == bag and pickButton.slot == slot then return end
    -- Next frame: the mouse focus and the tooltip have settled.
    C_Timer.After(0, function()
        if InCombatLockdown() or not running or not settings.lockpick then return end
        if not PickLockSpell() or BusyElsewhere() then return end
        if GetCursorInfo() or (SpellIsTargeting and SpellIsTargeting()) then return end
        local owner = MouseFocus()
        if not (owner and owner.GetBagID and owner.GetID) then return end
        local okBag, ownerBag = pcall(owner.GetBagID, owner)
        if not okBag or ownerBag ~= bag or owner:GetID() ~= slot then return end
        if not IsPickable(bag, slot) then return end
        ShowPickButton(owner, bag, slot)
    end)
end

lockEvents:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed here, and not once the fight has begun.
        HidePickButton()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if spellID == ROGUE_PICK_LOCK or spellID == PINKIE then
            HidePickButton()
            local sound = settings and settings.lockpickSound
            if sound and sound ~= "None" and sound ~= "" and OxedHub.ModuleAPI then
                OxedHub.ModuleAPI:PlaySound(sound)
            end
        end
    end
end)

local function StartLockpick()
    if not PickLockSpell() then return end
    if not hookedTooltip and GameTooltip and GameTooltip.SetBagItem then
        hookedTooltip = true
        hooksecurefunc(GameTooltip, "SetBagItem", OnSetBagItem)
    end
    lockEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
    pcall(lockEvents.RegisterUnitEvent, lockEvents, "UNIT_SPELLCAST_SUCCEEDED", "player")
end

local function StopLockpick()
    lockEvents:UnregisterAllEvents()
    HidePickButton()
end

-- ── Map Player Ping ─────────────────────────────────────────────────────────
-- The game pings the arrow only when the map changes zone. The player's pin
-- (GroupMembersPinTemplate) has its own StartPlayerPing; it is asked inside
-- pcall, since the pin is the game's and could change.

local pingHooked = false
local pingEvents = CreateFrame("Frame")
local lastPing = 0

local function PingPlayer()
    if not (running and settings.mapPing) then return end
    local map = WorldMapFrame
    if not (map and map:IsShown() and map.EnumeratePinsByTemplate) then return end
    if GetTime() - lastPing < 0.3 then return end
    lastPing = GetTime()
    local ok, iter = pcall(map.EnumeratePinsByTemplate, map, "GroupMembersPinTemplate")
    if not ok or not iter then return end
    for pin in iter do
        if pin.StartPlayerPing then pcall(pin.StartPlayerPing, pin, 2.75, 0.5) end
    end
end

pingEvents:SetScript("OnEvent", function(_, _, key, down)
    if (key == "LALT" or key == "RALT") and down == 1 and settings.mapPingAlt then PingPlayer() end
end)

local function StartPing()
    local map = WorldMapFrame
    if not map then return end
    if not pingHooked then
        pingHooked = true
        -- A moment after opening: the pins are placed on the first frame.
        map:HookScript("OnShow", function() C_Timer.After(0.15, PingPlayer) end)
    end
    pingEvents:RegisterEvent("MODIFIER_STATE_CHANGED")
end

local function StopPing()
    pingEvents:UnregisterAllEvents()
end

-- ── /way and the waypoint countdown ─────────────────────────────────────────
-- /way [#mapID] x y [name] puts the game's own map pin there and tracks it;
-- /way clear removes it. Registered at login only when no other addon
-- (TomTom, say) already answers /way: two would fight over it. /oxway always.
--
-- The countdown: when the tracked pin is an event on the map (an area POI)
-- that has a time left, the time shows under the waypoint's distance. It is
-- read from C_AreaPoiInfo.GetAreaPOISecondsLeft, else from the timer line of
-- the pin's tooltip, counted down locally and checked again every 5 seconds.

local WAY_PREFIX = "|cff00ccffOxedHub:|r "

local function WayMessage(text) print(WAY_PREFIX .. text) end

local function ParseWay(msg)
    msg = (msg or ""):gsub(",", " ")
    local mapID = tonumber(msg:match("#(%d+)"))
    msg = msg:gsub("#%d+", "")
    local x, y, rest = msg:match("^%s*([%d%.]+)%s+([%d%.]+)%s*(.-)%s*$")
    x, y = tonumber(x), tonumber(y)
    if not (x and y) then return nil end
    return mapID, x, y, (rest ~= "" and rest or nil)
end

local function SetWay(msg)
    if not (running and settings.wayCommand) then
        WayMessage(L["Switch on /way in Quality of Life's options first."])
        return
    end
    local cmd = ((msg or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "clear" or cmd == "reset" then
        if C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
        WayMessage(L["Waypoint cleared."])
        return
    end
    local mapID, x, y, name = ParseWay(msg)
    if not x then
        WayMessage(L["Usage: /way [#mapID] x y [name], or /way clear"])
        return
    end
    mapID = mapID or (C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player")))
    if not (mapID and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
        WayMessage(L["Cannot tell which map you are on."])
        return
    end
    if x < 0 or x > 100 or y < 0 or y > 100 then
        WayMessage(L["Coordinates go from 0 to 100."])
        return
    end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(mapID) then
        WayMessage(L["This map does not take a waypoint."])
        return
    end
    local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
    if not ok then
        WayMessage(L["This map does not take a waypoint."])
        return
    end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    local zone = info and Plain(info.name) or ("#" .. mapID)
    WayMessage((L["Waypoint: %s %.1f, %.1f"]):format(zone, x, y) .. (name and ("  (" .. name .. ")") or ""))
end

SLASH_OXEDHUBOXWAY1 = "/oxway"
SlashCmdList.OXEDHUBOXWAY = SetWay

-- Whether some other addon already answers /way.
local function WayTaken()
    for key in pairs(SlashCmdList) do
        if key ~= "OXEDHUBWAY" then
            for i = 1, 9 do
                local cmd = _G["SLASH_" .. key .. i]
                if cmd == nil then break end
                if type(cmd) == "string" and cmd:lower() == "/way" then return true end
            end
        end
    end
    return false
end

local wayRegistered = false
local function RegisterWay()
    if wayRegistered or WayTaken() then return end
    wayRegistered = true
    SLASH_OXEDHUBWAY1 = "/way"
    SlashCmdList.OXEDHUBWAY = SetWay
end

-- The countdown.

local wayTimer          -- the text under the waypoint
local wayEvents = CreateFrame("Frame")

-- "1 hr 5 min", "12 min", "45 sec", "1:05:00", in English or Russian.
local function TextToSeconds(text)
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local h, m, s = text:match("(%d+):(%d%d):(%d%d)")
    if h then return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s) end
    m, s = text:match("(%d+):(%d%d)")
    if m then return tonumber(m) * 60 + tonumber(s) end
    local total, found = 0, false
    for n, unit in text:lower():gmatch("(%d+)%s*([^%d%s]+)") do
        n = tonumber(n)
        local u = unit:sub(1, 1)
        if u == "d" or unit:find("^д") then total, found = total + n * 86400, true
        elseif u == "h" or unit:find("^ч") then total, found = total + n * 3600, true
        elseif u == "m" or unit:find("^мин") then total, found = total + n * 60, true
        elseif u == "s" or unit:find("^сек") then total, found = total + n, true
        end
    end
    return (found and total > 0) and total or nil
end

-- Seconds left on the tracked map event, or nil.
local function TrackedEventSeconds()
    if not (C_SuperTrack and C_SuperTrack.GetSuperTrackedMapPin and C_AreaPoiInfo) then return nil end
    local ok, kind, poiID = pcall(C_SuperTrack.GetSuperTrackedMapPin)
    if not ok then return nil end
    kind, poiID = Plain(kind), Plain(poiID)
    if kind ~= 0 or not poiID then return nil end   -- 0: an area POI
    if C_AreaPoiInfo.GetAreaPOISecondsLeft then
        local okLeft, left = pcall(C_AreaPoiInfo.GetAreaPOISecondsLeft, poiID)
        left = okLeft and tonumber(Plain(left))
        if left and left > 0 then return left end
    end
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    if not (map and C_AreaPoiInfo.GetAreaPOIInfo) then return nil end
    local okInfo, info = pcall(C_AreaPoiInfo.GetAreaPOIInfo, map, poiID)
    if not okInfo or type(info) ~= "table" then return nil end
    local set = Plain(info.tooltipWidgetSet)
    if not (set and set ~= 0 and C_UIWidgetManager and C_UIWidgetManager.GetAllWidgetsBySetID) then return nil end
    local okW, widgets = pcall(C_UIWidgetManager.GetAllWidgetsBySetID, set)
    if not okW or type(widgets) ~= "table" then return nil end
    for _, w in ipairs(widgets) do
        if w.widgetType == 8 and C_UIWidgetManager.GetTextWithStateWidgetVisualizationInfo then
            local okT, t = pcall(C_UIWidgetManager.GetTextWithStateWidgetVisualizationInfo, w.widgetID)
            if okT and type(t) == "table" and t.shownState == 1 then
                local seconds = TextToSeconds(t.text)
                if seconds then return seconds end
            end
        end
    end
    return nil
end

local function ClockText(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds >= 3600 then
        return ("%d:%02d:%02d"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
    end
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function HideWayTimer()
    if wayTimer then
        wayTimer:SetScript("OnUpdate", nil)
        wayTimer:Hide()
    end
end

local function WayTimerTick(self, elapsed)
    self.left = self.left - elapsed
    self.sync = self.sync + elapsed
    if self.sync >= 5 then
        self.sync = 0
        local fresh = TrackedEventSeconds()
        if not fresh then return HideWayTimer() end
        if math.abs(fresh - self.left) > 2 then self.left = fresh end
    end
    if self.left <= 0 then return HideWayTimer() end
    self.text:SetText(ClockText(self.left))
end

local function UpdateWayTimer()
    if not (running and settings.waypointTimer) then return HideWayTimer() end
    local owner = SuperTrackedFrame
    if not owner then return end
    local left = TrackedEventSeconds()
    if not left then return HideWayTimer() end
    if not wayTimer then
        wayTimer = CreateFrame("Frame", nil, owner)
        wayTimer:SetSize(12, 12)
        wayTimer.text = wayTimer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        wayTimer.text:SetPoint("TOP")
        wayTimer.text:SetTextColor(1, 0.82, 0)
    end
    wayTimer:ClearAllPoints()
    wayTimer:SetPoint("TOP", owner.DistanceText or owner, "BOTTOM", 0, -2)
    wayTimer.left, wayTimer.sync = left, 0
    wayTimer.text:SetText(ClockText(left))
    wayTimer:SetScript("OnUpdate", WayTimerTick)
    wayTimer:Show()
end

wayEvents:SetScript("OnEvent", function() C_Timer.After(0.2, UpdateWayTimer) end)

local function StartWay()
    if settings.wayCommand then RegisterWay() end
    if settings.waypointTimer then
        wayEvents:RegisterEvent("SUPER_TRACKING_CHANGED")
        UpdateWayTimer()
    else
        wayEvents:UnregisterAllEvents()
        HideWayTimer()
    end
end

local function StopWay()
    wayEvents:UnregisterAllEvents()
    HideWayTimer()
end

-- ── Screen clutter ──────────────────────────────────────────────────────────
-- Hides the talking head, the zone name in the middle of the screen and the
-- event toasts (level up, renown, "new area discovered"...), each by its own
-- switch. Toasts that stay can be made to let clicks through to the world.
--
-- ⚠ All of these are the game's frames, none of them protected. They are
--   hooked (HookScript / hooksecurefunc), never replaced, and a hook only
--   acts while its switch is on, so turning a switch off needs no unhooking.
--   The talking head is closed with its own CloseImmediately, which also
--   stops the voice.

local clutterHooked = {}

local function ClutterOn(key)
    return running and settings[key] == true
end

local function HookTalkingHead()
    local f = TalkingHeadFrame
    if clutterHooked.talk or not f then return end
    clutterHooked.talk = true
    local function Close()
        if ClutterOn("hideTalkingHead") and f.CloseImmediately then pcall(f.CloseImmediately, f) end
    end
    if f.PlayCurrent then hooksecurefunc(f, "PlayCurrent", Close) end
    f:HookScript("OnShow", Close)
end

local function HookZoneText()
    if clutterHooked.zone then return end
    clutterHooked.zone = true
    for _, name in ipairs({ "ZoneTextFrame", "SubZoneTextFrame" }) do
        local f = _G[name]
        if f then
            f:HookScript("OnShow", function(self)
                if ClutterOn("hideZoneText") then self:Hide() end
            end)
        end
    end
end

-- Every part of a toast that catches the mouse lets go of it.
local function ToastsLetClicksThrough(manager)
    if manager.EnableMouse then manager:EnableMouse(false) end
    local toast = manager.currentDisplayingToast
    if toast and toast.EnableMouse then
        toast:EnableMouse(false)
        if toast.TitleTextMouseOverFrame then toast.TitleTextMouseOverFrame:EnableMouse(false) end
        if toast.SubTitleMouseOverFrame then toast.SubTitleMouseOverFrame:EnableMouse(false) end
    end
end

local function OnToastShown(manager)
    if ClutterOn("hideEventToasts") then
        if manager.CloseActiveToasts then pcall(manager.CloseActiveToasts, manager) end
        manager:Hide()
    elseif ClutterOn("toastClickThrough") then
        -- Next frame: the toast is laid out after the manager is shown.
        C_Timer.After(0, function() pcall(ToastsLetClicksThrough, manager) end)
    end
end

local function HookToasts()
    local m = EventToastManagerFrame
    if clutterHooked.toast or not m then return end
    clutterHooked.toast = true
    m:HookScript("OnShow", OnToastShown)
    if m.DisplayToast then hooksecurefunc(m, "DisplayToast", OnToastShown) end
end

local clutterEvents = CreateFrame("Frame")
clutterEvents:SetScript("OnEvent", function(_, _, name)
    if name == "Blizzard_TalkingHeadUI" then HookTalkingHead() end
end)

local function StartClutter()
    HookTalkingHead()
    HookZoneText()
    HookToasts()
    if not clutterHooked.talk then clutterEvents:RegisterEvent("ADDON_LOADED") end
    -- Switched off again: the toasts catch the mouse as the game made them.
    local m = EventToastManagerFrame
    if m and m.EnableMouse and not ClutterOn("toastClickThrough") then m:EnableMouse(true) end
end

local function StopClutter()
    clutterEvents:UnregisterAllEvents()
    local m = EventToastManagerFrame
    if m and m.EnableMouse then m:EnableMouse(true) end
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Apply()
    if running and settings.mapPing then StartPing() else StopPing() end
    if running then StartWay() else StopWay() end
    if running then StartClutter() else StopClutter() end
    if running and settings.lockpick then StartLockpick() else StopLockpick() end
    local secrets = OxedHub.QoLSecrets
    if secrets then
        if running and settings.secrets then secrets:Start(settings) else secrets:Stop() end
    end
    local auto = OxedHub.QoLAuto
    if auto then
        if running then auto:Start(settings) else auto:Stop() end
    end
end

local function Start()
    running = true
    Apply()
end

local function Stop()
    running = false
    StopLockpick()
    StopPing()
    StopWay()
    StopClutter()
    if OxedHub.QoLSecrets then OxedHub.QoLSecrets:Stop() end
    if OxedHub.QoLAuto then OxedHub.QoLAuto:Stop() end
end

-- ── Options ─────────────────────────────────────────────────────────────────

-- The minimap button that opens the Secrets list.
local secretsIcon
local function SecretsIcon()
    if secretsIcon or not settings then return secretsIcon end
    local API = OxedHub.ModuleAPI
    secretsIcon = API and API.MinimapButton and API:MinimapButton({
        key = "qolsecrets", label = L["Secrets"], icon = "Interface\\Icons\\INV_Misc_Lockbox_1", config = settings,
        hint = L["Click: the Secrets list. Right-click: options."],
        onClick = function(mouse)
            if mouse == "RightButton" then
                if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions() end
            elseif OxedHub.QoLSecrets then
                OxedHub.QoLSecrets:Toggle()
            end
        end,
    })
    return secretsIcon
end

local function ApplyIcon()
    local icon = SecretsIcon()
    if icon then icon:Apply(running and settings.secrets and settings.secretsMinimap == true) end
end

-- A gold heading with a line under it, starting a part of the window.
local function Heading(w, text)
    local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", w, "TOPLEFT", 20, w.cursorY - 12)
    fs:SetText(L[text])
    local line = w:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.85, 0.68, 0.32, 0.5)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    line:SetPoint("RIGHT", w, "RIGHT", -20, 0)
    w.cursorY = w.cursorY - 12 - fs:GetStringHeight() - 8
end

-- A one-line state under a heading, refreshed whenever the window opens.
local function StatusLine(w)
    local fs = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", w, "TOPLEFT", 22, w.cursorY - 2)
    fs:SetWidth(w:GetWidth() - 44)
    fs:SetJustifyH("LEFT")
    w.cursorY = w.cursorY - 18
    return fs
end

local function Buttons(w, list)
    local prev
    for _, item in ipairs(list) do
        local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        b:SetSize(item.width or 150, 22)
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", 8, 0)
        else
            b:SetPoint("TOPLEFT", w, "TOPLEFT", 22, w.cursorY - 6)
        end
        b:SetText(L[item.text])
        b:SetScript("OnClick", item.onClick)
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
        prev = b
    end
    w.cursorY = w.cursorY - 34
end

local function UpdateStatus()
    local w = optionsWindow
    if not w then return end
    if PickLockSpell() then
        w.lockStatus:SetText("|cff40ff40" .. L["This character can pick locks."] .. "|r")
    else
        w.lockStatus:SetText("|cff9d9d9d" .. L["This character cannot pick locks: rogues and mechagnomes only."] .. "|r")
    end
    local secrets = OxedHub.QoLSecrets
    if running and settings.secrets and secrets then
        local have, total = secrets:Count()
        w.secretStatus:SetText((L["%d of %d secrets collected on this account."]):format(have, total))
    elseif not running then
        w.secretStatus:SetText("|cff9d9d9d" .. L["Switch the module on (Enabled on its card) to use these."] .. "|r")
    else
        w.secretStatus:SetText("|cff9d9d9d" .. L["Secrets is switched off."] .. "|r")
    end
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Quality of Life", 460, 700)
        optionsWindow = w
        local function Changed() Apply() ApplyIcon() UpdateStatus() end

        w:AddNote("Small helpers, each with its own switch. Switch the module on with Enabled on its card; the parts below can then be turned on and off one by one.")
        Buttons(w, {
            { text = "Automation...", width = 200, onClick = function()
                if OxedHub.QoLAuto then OxedHub.QoLAuto:ShowOptions(settings) end
            end },
        })
        w:AddNote("Cinematics, red error messages, opening boxes, the combat log and your keystone.")

        Heading(w, "Handy Lockpick")
        w.lockStatus = StatusLine(w)
        w:AddCheckbox(settings, "lockpick", "Right-click a locked lockbox in your bags to pick it",
            "Casts Pick Lock (or Skeleton Pinkie) on it for you. Out of combat only.", Changed)
        w:AddCheckbox(settings, "lockpickHint", "Show \"Right-click to pick the lock\" in its tooltip")
        w:AddCheckbox(settings, "lockpickHighlight", "Light up the lockbox under the mouse")
        w:AddSoundPicker(settings, "lockpickSound", "Sound when the lock is picked", "None")
        w:AddNote("A lockbox your skill is too low for is left alone. Nothing happens at a bank, mailbox, merchant or trade window, where right-click does something else there.")

        Heading(w, "Map Player Ping")
        w:AddCheckbox(settings, "mapPing", "Ping your arrow when the world map opens",
            "A ring pulses round your arrow so you find it at once.", Changed)
        w:AddCheckbox(settings, "mapPingAlt", "Ping it again when Alt is pressed with the map open")

        Heading(w, "Waypoints")
        w:AddCheckbox(settings, "wayCommand", "/way x y sets a map pin from chat",
            "/way 45.2 63.8, /way #2339 45 63 a name, /way clear. Left to TomTom or another addon when one already has /way; /oxway always works.", Changed)
        w:AddCheckbox(settings, "waypointTimer", "Countdown under the waypoint of a timed event",
            "When the tracked map pin is an event with a time left, it counts down under the distance.", Changed)

        Heading(w, "Screen clutter")
        w:AddCheckbox(settings, "hideTalkingHead", "Hide the talking head",
            "The box with an NPC's face and voice line closes as it opens, voice and all.", Changed)
        w:AddCheckbox(settings, "hideZoneText", "Hide the zone name in the middle of the screen", nil, Changed)
        w:AddCheckbox(settings, "hideEventToasts", "Hide event toasts",
            "Level up, renown, new area and the other banners at the top of the screen.", Changed)
        w:AddCheckbox(settings, "toastClickThrough", "Toasts that show let clicks through",
            "You can click the world behind a toast instead of the toast.", Changed)

        Heading(w, "Secrets")
        w.secretStatus = StatusLine(w)
        w:AddCheckbox(settings, "secrets", "Checklist of secret mounts, pets, toys and puzzles",
            "Steps tick off by themselves as you do them. Click a step for a map pin.", Changed)
        w:AddCheckbox(settings, "secretsAlerts", "Say in chat when a step is done or a secret collected")
        w:AddSoundPicker(settings, "secretsSound", "Sound when a secret is collected", "None")
        w:AddCheckbox(settings, "secretsStartMissing", "Open the list showing only what is missing")
        w:AddCheckbox(settings, "secretsMinimap", "Minimap button for the list", nil, Changed)
        Buttons(w, {
            { text = "Open Secrets", onClick = function()
                if OxedHub.QoLSecrets then OxedHub.QoLSecrets:Toggle() end
            end },
        })
        w:AddNote("/oxsecrets opens the list too.")

        if w.AddModuleLinks then w:AddModuleLinks("Related modules", { "questitemalert" }) end
        w:AddNote("Quest Item Alert names the quest an item starts before you delete it.")

        -- Exactly as tall as what went in it, whichever language that was in.
        w:SetHeight(math.max(200, 16 - w.cursorY))
        w:HookScript("OnShow", UpdateStatus)
    end
    UpdateStatus()
    optionsWindow:Show()
end
OxedHub.QoLShowOptions = ShowOptions

-- ── Slash command ───────────────────────────────────────────────────────────

SLASH_OXEDHUBSECRETS1 = "/oxsecrets"
SlashCmdList.OXEDHUBSECRETS = function()
    if OxedHub.QoLSecrets then OxedHub.QoLSecrets:Toggle() end
end

-- ── Login ───────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.qualityoflife
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.qualityoflife = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "qualityoflife",
        name     = "Quality of Life",
        version  = "1.6.0",
        added    = 20261128,
        updated  = 20261130,
        author   = "Oxed",
        category = "items",
        keywords = { "quality of life", "qol", "map", "ping", "arrow", "way", "waypoint", "timer", "coordinates", "talking head", "zone text", "toast", "lockpick", "pick lock", "lockbox", "rogue", "mechagnome",
                     "secrets", "secret", "checklist", "hidden mount", "puzzle",
                     "cinematic", "skip", "error", "not enough rage", "open", "container", "unwrap", "combat log", "keystone", "font" },
        desc     = "Lockpicking, map ping, secrets, cinematic skip, box opening, combat log and keystone.",
        icon     = "Interface\\Icons\\INV_Misc_Lockbox_1",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg)
            settings = cfg
            Start()
            ApplyIcon()
        end,
        OnDisable = function()
            Stop()
            ApplyIcon()
        end,
    })
end)
