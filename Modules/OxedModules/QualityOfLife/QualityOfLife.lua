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
--   * Automation (Automation.lua, its own tab in the options window): skip cinematics,
--     hide chosen red errors, open boxes, learn mounts / pets / toys, the
--     combat log, and the keystone at the font.
--   * Social Guard (SocialGuard.lua, its own tab in the options window): decline duels
--     and invites from strangers, accept invites from guild and friends,
--     summons and resurrections.
--   * Healthstones (Healthstones.lua, its own tab): for a warlock, a list of
--     who in the group has a Healthstone; for everyone, telling the warlock.
--   * Call Me Back (CallBack.lua, its own tab): the taskbar icon flashes when
--     a wait is over or something needs you while you are alt-tabbed away.
--   * Player History (PlayerHistory.lua, its own tab): player since, Mythic+
--     rating, newest Cutting Edge / Ahead of the Curve in player tooltips.
--   * Target Range (Range.lua, its own tab): how far away your target is, on
--     a number coloured melee / in range / out of range.
--   * Friends List (FriendsDecor.lua, its own tab): class colours, level, realm
--     and faction on the rows of the game's friends list.
--   * Housing (Housing.lua and DecorSearch.lua, its own tab, main game): a
--     clock in the house editor, decor search by source, a teleport home macro.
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
    autoDelvePower = false,    -- take a delve's power when it is the only one offered
    -- Housing (Housing.lua).
    hClock   = false,          -- a clock in the house editor
    hClock24 = true,
    hMacro   = false,          -- the Teleport Home macro was made: keep its button
    -- Social Guard (SocialGuard.lua). Off until chosen: these answer popups.
    sgDuels          = false,  -- decline duels from strangers
    sgPetDuels       = false,  -- decline pet battle duels from strangers
    sgDeclineInvites = false,  -- decline group invites from strangers
    sgAcceptInvites  = false,  -- accept group invites from guild and friends
    sgSummons        = false,  -- accept summons
    sgResurrect      = false,  -- accept resurrections
    sgChat           = true,   -- say in chat what was done
    -- Healthstones (Healthstones.lua).
    hsPanel      = true,   -- warlocks in a group: the list of who has a Healthstone
    hsInCombat   = false,  -- keep that list on screen in a fight
    hsHideAllSet = false,  -- hide the list when everyone has one
    hsReply      = true,   -- tell a warlock in the group how many Healthstones you carry
    -- hsPoint / hsRelative / hsX / hsY are written when the list is moved.
    -- Soulstone (Soulstone.lua).
    ssPanel      = true,   -- warlocks: the Soulstone panel
    ssSolo       = false,  -- show it outside a group too
    ssReadySound = false,  -- a sound when the spell is ready again
    ssTarget     = "",     -- the pinned player ("" = your target)
    -- ssPoint / ssRelative / ssX / ssY are written when the panel is moved.
    -- Call Me Back (CallBack.lua). Off until switched on; the reasons under
    -- it are the ones most players want once it is.
    callBack      = false,  -- flash the taskbar icon when needed
    cbFlash       = "until", -- "until" (you come back), "brief" or "off"
    cbSoundMode   = "away", -- "off", "away" (only while Away) or "always"
    cbSound       = "",     -- an OxedHub sound; empty plays the game's alarm clock
    cbChat        = false,  -- a chat line saying why
    cbIdleMinutes = 20,     -- the idle warning, minutes after Away began
    cbFood     = true,
    cbMana     = false,
    cbFlight   = true,
    cbLoading  = false,
    cbCorpse   = true,
    cbCrafting = true,
    cbFollow   = false,
    cbCamp     = true,
    cbOffers   = true,
    cbReady    = true,
    cbTrade    = true,
    cbDuel     = false,
    cbGuild    = false,
    cbBags     = true,
    cbIdle     = true,
    -- Player History (PlayerHistory.lua).
    playerHistory = false,  -- lines in player tooltips
    phShift  = false,       -- only while Shift is held
    phBlank  = true,        -- an empty line above them
    phSince  = true,
    phMythic = true,
    phRaid   = true,
    phPoints = false,
    -- Target Range (Range.lua).
    targetRange  = false,   -- the number on screen
    trStyle      = "range", -- "range" (8-10 yd), "max" (10 yd) or "mid" (9 yd)
    trBadge      = true,    -- the zone name under the number
    trScale      = 100,     -- percent
    trLocked     = false,   -- unlocked: shown with no target, can be dragged
    trCombatOnly = false,
    trFriendly   = true,    -- friendly targets too
    trHideFar    = false,   -- hide while out of range
    trFocus      = false,   -- the focus under the target
    trMouseover  = false,   -- the unit under the mouse, beside the pointer
    trShowUnit   = true,    -- "yd" / "m" after the number
    trFontSize   = 24,
    trBadgeSize  = 11,      -- the zone name and the focus line
    trCursorSize = 15,      -- the number beside the pointer
    trOutline    = "outline", -- "outline", "thick" or "none"
    trBgAlpha    = 0,       -- percent; 0 = no background
    trOpacity    = 100,     -- percent
    trEdge       = true,    -- the last 5 yd of your reach in its own colour
    -- Friends List (FriendsDecor.lua).
    fdEnabled     = false,  -- more on the rows of the friends list
    fdClassColour = true,
    fdLevel       = true,   -- Battle.net friends; the game shows the others'
    fdRealm       = true,   -- after the zone, when it is not yours
    fdFaction     = false,  -- an icon after the name
    -- trColours (zone -> {r,g,b}) is a table, made in Range.lua's EnsureColours.
    -- trPoint / trRelative / trX / trY are written when the number is moved.
    -- phCache (name-realm -> what was read) is a table, made in History:Apply.
    -- It names players: never list it in shareTables.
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
        OxedHub:ClearMapPin()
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
    if not OxedHub:SetMapPin(mapID, x / 100, y / 100) then
        WayMessage(L["This map does not take a waypoint."])
        return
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
    local social = OxedHub.QoLSocial
    if social then
        if running then social:Start(settings) else social:Stop() end
    end
    local stones = OxedHub.QoLHealthstones
    if stones then
        if running then stones:Start(settings) else stones:Stop() end
    end
    local soul = OxedHub.QoLSoulstone
    if soul then
        if running then soul:Start(settings) else soul:Stop() end
    end
    local callBack = OxedHub.QoLCallBack
    if callBack then
        if running then callBack:Start(settings) else callBack:Stop() end
    end
    local history = OxedHub.QoLPlayerHistory
    if history then
        if running then history:Start(settings) else history:Stop() end
    end
    local range = OxedHub.QoLRange
    if range then
        if running then range:Start(settings) else range:Stop() end
    end
    local friends = OxedHub.QoLFriends
    if friends then
        if running then friends:Start(settings) else friends:Stop() end
    end
    local housing = OxedHub.QoLHousing
    if housing then
        if running then housing:Start(settings) else housing:Stop() end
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
    if OxedHub.QoLSocial then OxedHub.QoLSocial:Stop() end
    if OxedHub.QoLHealthstones then OxedHub.QoLHealthstones:Stop() end
    if OxedHub.QoLSoulstone then OxedHub.QoLSoulstone:Stop() end
    if OxedHub.QoLCallBack then OxedHub.QoLCallBack:Stop() end
    if OxedHub.QoLPlayerHistory then OxedHub.QoLPlayerHistory:Stop() end
    if OxedHub.QoLRange then OxedHub.QoLRange:Stop() end
    if OxedHub.QoLFriends then OxedHub.QoLFriends:Stop() end
    if OxedHub.QoLHousing then OxedHub.QoLHousing:Stop() end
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
                if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("secrets") end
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

-- ── The options window ──────────────────────────────────────────────────────
-- One wide window, a tab per part and two columns on each tab. Each column is
-- given the window's own builders (AddCheckbox, AddChoice...) and a Heading,
-- so Automation.lua and SocialGuard.lua fill their tabs the same way
-- (Auto:Build / Social:Build). The columns share the window's checks list, so
-- opening the window refreshes every tab.

local WINDOW_W = 860
local COL_W = 420
local PAGE_Y = -78          -- under the tab strip
local BUILDERS = { "AddCheckbox", "AddSlider", "AddNote", "AddChoice", "AddSoundPicker", "AddColour", "AddModuleLinks" }
local TAB_TEMPLATES = { "PanelTopTabButtonTemplate", "TabButtonTemplate" }

local TABS = {
    { key = "general",    name = "General",
      intro = "Lockpicking, your arrow on the map, waypoints from chat and a quieter screen." },
    { key = "automation", name = "Automation",
      intro = "Things done for you: skipping cinematics, hiding red errors, opening boxes, the combat log and your keystone." },
    { key = "social",     name = "Social Guard",
      intro = "Duels, group invites, summons and resurrections answered for you." },
    { key = "friends",    name = "Friends List",
      intro = "More to read on each row of the game's friends list." },
    { key = "healthstones", name = "Healthstones", class = "WARLOCK",
      intro = "For warlocks: who in your group has a Healthstone, and a Soulstone panel. For everyone: telling your warlock whether you carry one." },
    { key = "callback",   name = "Call Me Back",
      intro = "Alt-tab away while you eat, fly or wait: the game's taskbar icon flashes when it is time to come back." },
    { key = "history",    name = "Player History",
      intro = "A player's history in their tooltip: player since, Mythic+ rating, newest raid achievement and achievement points." },
    { key = "range",      name = "Target Range",
      intro = "How far away your target is, on a number coloured by what you can do from there." },
    { key = "housing",    name = "Housing", part = "QoLHousing",
      intro = "A clock in the house editor, decor by where it comes from, and a way home." },
    { key = "secrets",    name = "Secrets",
      intro = "A checklist of secret mounts, pets, toys and puzzles that ticks itself off." },
}

-- A gold heading with a line under it, starting a part of a column.
local function Heading(col, text)
    local fs = col:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", col, "TOPLEFT", 20, col.cursorY - 12)
    fs:SetText(L[text])
    local line = col:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.85, 0.68, 0.32, 0.5)
    line:SetSize(COL_W - 40, 1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    col.cursorY = col.cursorY - 12 - fs:GetStringHeight() - 8
end

-- A one-line state under a heading, refreshed whenever the window opens.
local function StatusLine(col)
    local fs = col:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", col, "TOPLEFT", 22, col.cursorY - 2)
    fs:SetWidth(COL_W - 44)
    fs:SetJustifyH("LEFT")
    col.cursorY = col.cursorY - 18
    return fs
end

local function Buttons(col, list)
    local prev
    for _, item in ipairs(list) do
        local b = CreateFrame("Button", nil, col, "UIPanelButtonTemplate")
        b:SetSize(item.width or 150, 22)
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", 8, 0)
        else
            b:SetPoint("TOPLEFT", col, "TOPLEFT", 22, col.cursorY - 6)
        end
        b:SetText(L[item.text])
        b:SetScript("OnClick", item.onClick)
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
        prev = b
    end
    col.cursorY = col.cursorY - 34
end

local function NewColumn(w, page, x, y)
    local col = CreateFrame("Frame", nil, page)
    col:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
    col:SetSize(COL_W, 10)
    col.cursorY = 0
    col.checks = w.checks
    for _, name in ipairs(BUILDERS) do col[name] = w[name] end
    col.Heading = Heading
    col.Buttons = Buttons
    -- AddModuleLinks closes "its window" and opens the other module's in its
    -- place: that is the whole window, not the column.
    col.Hide = function() w:Hide() end
    col.GetLeft = function() return w:GetLeft() end
    col.GetTop = function() return w:GetTop() end
    return col
end

local function NewPage(w, tab)
    local page = CreateFrame("Frame", nil, w)
    page:SetPoint("TOPLEFT", w, "TOPLEFT", 0, PAGE_Y)
    page:SetSize(WINDOW_W, 10)
    page:Hide()

    local intro = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", page, "TOPLEFT", 24, 0)
    intro:SetWidth(WINDOW_W - 48)
    intro:SetJustifyH("LEFT")
    intro:SetTextColor(0.85, 0.85, 0.85)
    intro:SetText(L[tab.intro])
    page.top = -(intro:GetStringHeight() + 4)

    page.left = NewColumn(w, page, 0, page.top)
    page.right = NewColumn(w, page, COL_W + 10, page.top)

    -- A faint line between the two columns.
    page.divider = page:CreateTexture(nil, "ARTWORK")
    page.divider:SetColorTexture(0.85, 0.68, 0.32, 0.18)
    page.divider:SetWidth(1)
    page.divider:SetPoint("TOPLEFT", page, "TOPLEFT", COL_W + 5, page.top - 14)
    return page
end

-- Once both columns are filled: how tall the page is.
local function FinishPage(page)
    local used = math.max(-page.left.cursorY, -page.right.cursorY)
    page.divider:SetHeight(math.max(1, used - 14))
    page.height = -page.top + used
end

local function NewTab(parent)
    for _, template in ipairs(TAB_TEMPLATES) do
        local ok, button = pcall(CreateFrame, "Button", nil, parent, template)
        if ok and button then return button, true end
    end
    return CreateFrame("Button", nil, parent, "UIPanelButtonTemplate"), false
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
    if running then
        w.offNote:Hide()
    else
        w.offNote:Show()
    end
end

local function ShowTab(w, key)
    w.current = key
    local base = w.strip:GetFrameLevel() + 5
    for _, tab in ipairs(w.tabs) do
        local on = tab.key == key
        tab.page:SetShown(on)
        local b = tab.button
        if b.isTab then
            if on then
                if PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, b) end
                b:SetFrameLevel(base + 5)
            else
                if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, b) end
                b:SetFrameLevel(base)
            end
        else
            b:SetNormalFontObject(on and "GameFontNormal" or "GameFontDisableSmall")
        end
        if on then
            w:SetHeight(math.max(260, -PAGE_Y + (tab.page.height or 200) + 40))
        end
    end
end

local function BuildGeneral(w, page)
    local left, right = page.left, page.right
    local function Changed() Apply() ApplyIcon() UpdateStatus() end

    left:Heading("Handy Lockpick")
    w.lockStatus = StatusLine(left)
    left:AddCheckbox(settings, "lockpick", "Right-click a locked lockbox in your bags to pick it",
        "Casts Pick Lock (or Skeleton Pinkie) on it for you. Out of combat only.", Changed)
    left:AddCheckbox(settings, "lockpickHint", "Show \"Right-click to pick the lock\" in its tooltip")
    left:AddCheckbox(settings, "lockpickHighlight", "Light up the lockbox under the mouse")
    left:AddSoundPicker(settings, "lockpickSound", "Sound when the lock is picked", "None")
    left:AddNote("A lockbox your skill is too low for is left alone. Nothing happens at a bank, mailbox, merchant or trade window, where right-click does something else there.")

    left:Heading("Screen clutter")
    left:AddCheckbox(settings, "hideTalkingHead", "Hide the talking head",
        "The box with an NPC's face and voice line closes as it opens, voice and all.", Changed)
    left:AddCheckbox(settings, "hideZoneText", "Hide the zone name in the middle of the screen", nil, Changed)
    left:AddCheckbox(settings, "hideEventToasts", "Hide event toasts",
        "Level up, renown, new area and the other banners at the top of the screen.", Changed)
    left:AddCheckbox(settings, "toastClickThrough", "Toasts that show let clicks through",
        "You can click the world behind a toast instead of the toast.", Changed)

    right:Heading("Map Player Ping")
    right:AddCheckbox(settings, "mapPing", "Ping your arrow when the world map opens",
        "A ring pulses round your arrow so you find it at once.", Changed)
    right:AddCheckbox(settings, "mapPingAlt", "Ping it again when Alt is pressed with the map open")

    right:Heading("Waypoints")
    right:AddCheckbox(settings, "wayCommand", "/way x y sets a map pin from chat",
        "/way 45.2 63.8, /way #2339 45 63 a name, /way clear. Left to TomTom or another addon when one already has /way; /oxway always works.", Changed)
    right:AddCheckbox(settings, "waypointTimer", "Countdown under the waypoint of a timed event",
        "When the tracked map pin is an event with a time left, it counts down under the distance.", Changed)

    right:AddModuleLinks("Related modules", { "questitemalert" })
    right:AddNote("Quest Item Alert names the quest an item starts before you delete it.")
end

local function BuildSecrets(w, page)
    local left, right = page.left, page.right
    local function Changed() Apply() ApplyIcon() UpdateStatus() end

    left:Heading("Secrets")
    w.secretStatus = StatusLine(left)
    left:AddCheckbox(settings, "secrets", "Checklist of secret mounts, pets, toys and puzzles",
        "Steps tick off by themselves as you do them. Click a step for a map pin.", Changed)
    left:AddCheckbox(settings, "secretsAlerts", "Say in chat when a step is done or a secret collected")
    left:AddSoundPicker(settings, "secretsSound", "Sound when a secret is collected", "None")

    right:Heading("The list")
    right:AddCheckbox(settings, "secretsStartMissing", "Open the list showing only what is missing")
    right:AddCheckbox(settings, "secretsMinimap", "Minimap button for the list", nil, Changed)
    Buttons(right, {
        { text = "Open Secrets", onClick = function()
            if OxedHub.QoLSecrets then OxedHub.QoLSecrets:Toggle() end
        end },
    })
    right:AddNote("/oxsecrets opens the list too.")
end

-- The player's class file name ("WARLOCK"), or nil when it cannot be read.
local function PlayerClass()
    local ok, _, classFile = pcall(UnitClass, "player")
    return ok and Plain(classFile) or nil
end

-- A tab with a class is only for that class (Healthstones: warlocks). The
-- parts behind it keep running for everyone: telling the warlock how many
-- Healthstones you carry still needs no tab.
-- A tab with a part is only where that part loaded (Housing: main game).
local function TabShown(tab)
    if tab.part and not OxedHub[tab.part] then return false end
    return not tab.class or PlayerClass() == tab.class
end

local function ShowOptions(tabKey)
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Quality of Life", WINDOW_W, 500)
        optionsWindow = w

        -- Tabs, one row, each as wide as its name.
        local strip = CreateFrame("Frame", nil, w)
        strip:SetPoint("TOPLEFT", w, "TOPLEFT", 16, -34)
        strip:SetPoint("TOPRIGHT", w, "TOPRIGHT", -16, -34)
        strip:SetHeight(32)
        w.strip = strip
        if API.AddTabLine then API:AddTabLine(w, strip, 0, 0) end
        w.tabs = {}
        local previous
        for _, tab in ipairs(TABS) do
          if TabShown(tab) then
            local button, isTab = NewTab(strip)
            button:SetText(L[tab.name])
            if isTab and PanelTemplates_TabResize then
                pcall(PanelTemplates_TabResize, button, 14, nil, 90)
            else
                button:SetSize(120, 24)
            end
            if previous then
                button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
            else
                button:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
            end
            previous = button
            button.isTab = isTab
            local key = tab.key
            button:SetScript("OnClick", function() ShowTab(w, key) end)
            w.tabs[#w.tabs + 1] = { key = key, button = button, page = NewPage(w, tab) }
          end
        end

        -- A row wider than the window (more tabs, longer translations) gets
        -- less padding in each tab.
        local rowWidth, room = 0, (w:GetWidth() or 0) - 32
        for _, tab in ipairs(w.tabs) do rowWidth = rowWidth + (tab.button:GetWidth() or 0) + 2 end
        if room > 0 and rowWidth > room and PanelTemplates_TabResize then
            for _, tab in ipairs(w.tabs) do
                if tab.button.isTab then pcall(PanelTemplates_TabResize, tab.button, 2, nil, 60) end
            end
        end
        -- Still too wide: every tab a little smaller, never off the window.
        rowWidth = 0
        for _, tab in ipairs(w.tabs) do rowWidth = rowWidth + (tab.button:GetWidth() or 0) + 2 end
        if room > 0 and rowWidth > room then
            for _, tab in ipairs(w.tabs) do tab.button:SetScale(room / rowWidth) end
        end

        for _, tab in ipairs(w.tabs) do
            if tab.key == "general" then
                BuildGeneral(w, tab.page)
            elseif tab.key == "automation" then
                if OxedHub.QoLAuto then OxedHub.QoLAuto:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "social" then
                if OxedHub.QoLSocial then OxedHub.QoLSocial:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "friends" then
                if OxedHub.QoLFriends then OxedHub.QoLFriends:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "healthstones" then
                if OxedHub.QoLHealthstones then OxedHub.QoLHealthstones:Build(tab.page.left, tab.page.right, settings) end
                if OxedHub.QoLSoulstone then OxedHub.QoLSoulstone:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "callback" then
                if OxedHub.QoLCallBack then OxedHub.QoLCallBack:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "history" then
                if OxedHub.QoLPlayerHistory then OxedHub.QoLPlayerHistory:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "range" then
                if OxedHub.QoLRange then OxedHub.QoLRange:Build(tab.page.left, tab.page.right, settings) end
            elseif tab.key == "housing" then
                OxedHub.QoLHousing:Build(tab.page.left, tab.page.right, settings)
            elseif tab.key == "secrets" then
                BuildSecrets(w, tab.page)
            end
            FinishPage(tab.page)
        end

        -- Said at the bottom while the module is off: nothing above works yet.
        w.offNote = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        w.offNote:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", 24, 14)
        w.offNote:SetTextColor(1, 0.45, 0.3)
        w.offNote:SetText(L["Switch the module on (Enabled on its card) to use these."])

        w:HookScript("OnShow", UpdateStatus)
    end
    -- A tab this character does not have (Healthstones for a non-warlock)
    -- opens General instead.
    local want = tabKey or optionsWindow.current or "general"
    local exists = false
    for _, tab in ipairs(optionsWindow.tabs) do
        if tab.key == want then exists = true end
    end
    ShowTab(optionsWindow, exists and want or "general")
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
        version  = "1.12.0",
        added    = 20261128,
        updated  = 20261228,    -- Housing, delve power
        author   = "Oxed",
        category = "items",
        keywords = { "quality of life", "qol", "map", "ping", "arrow", "way", "waypoint", "timer", "coordinates", "talking head", "zone text", "toast", "lockpick", "pick lock", "lockbox", "rogue", "mechagnome",
                     "secrets", "secret", "checklist", "hidden mount", "puzzle",
                     "cinematic", "skip", "error", "not enough rage", "open", "container", "unwrap", "combat log", "keystone", "font",
                     "social guard", "duel", "decline", "invite", "accept", "summon", "resurrect", "res", "stranger",
                     "healthstone", "warlock", "soulwell", "lock", "soulstone", "ss", "hs",
                     "call me back", "tabback", "alt-tab", "alt tab", "taskbar", "flash", "afk", "idle", "logout", "drink", "flight landed", "ready check",
                     "player history", "player since", "account age", "mythic+ rating", "rio", "score", "cutting edge", "ahead of the curve", "aotc", "achievement points",
                     "target range", "range", "distance", "yards", "yd", "how far", "melee range", "range check", "goodrange",
                     "friends", "friends list", "class colour", "battle.net", "realm",
                     "housing", "house", "decor", "home", "clock", "delve", "power" },
        desc     = "Lockpicking, map ping, secrets, automation, Social Guard, friends list, Call Me Back, Player History.",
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
