-- ============================================================================
-- Quality of Life: automation (part of the Quality of Life module)
-- The helpers that do something for you, each its own switch, with their own
-- tab in the Quality of Life options window (Auto:Build):
--
--   * Cinematics: skip the ones you have already seen, or all of them.
--   * Red error messages: hide chosen kinds ("Not enough rage", "Spell is not
--     ready yet", ...), voice line and all. Everything else still shows.
--   * Boxes: open safe bags and boxes in your bags; a button to learn mounts,
--     pets and toys you carry.
--   * Combat log: on in raids, Mythic+, delves and PvP, off again outside,
--     with advanced logging switched on, ready for log upload sites.
--   * Keystone: put your key into the font when it opens, and start the key
--     when a pull timer reaches zero.
--   * Delve power: taken for you when only one is offered (main game).
--
-- Settings live in OxedHubDB.modules.qualityoflife beside the module's own
-- (DEFAULTS in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop.
--
-- ⚠ Notes for whoever edits this next:
--   * Opening a box is a plain item use, which is allowed; learning a mount,
--     pet or toy is not (it casts a spell), so that one is a secure button
--     the player clicks. Only items already bound to you are offered, so a
--     mount kept to sell is never learned by accident.
--   * Never use a bag item at a merchant, bank, mailbox or trade window: a
--     "use" there sells, deposits or attaches it. Boxes and keys wait.
--   * Uses go out spaced (OPEN_STEP), never in a burst; see AutoBanker.
--   * Error hiding takes UI_ERROR_MESSAGE away from UIErrorsFrame and hands
--     every message it does not hide back to the frame's own handler. Stop
--     gives the event back. A secret message is always passed on.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Auto = {}
OxedHub.QoLAuto = Auto

local PREFIX = "|cff00ccffOxedHub:|r "
local settings
local running = false

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Say(text) print(PREFIX .. text) end

-- Kinds of NPC window where using a bag item means something else.
local NPC_BANK, NPC_GUILDBANK, NPC_MAIL, NPC_TRADE, NPC_MERCHANT = 8, 10, 17, 1, 5
local NPC_CHAR_BANK, NPC_ACCOUNT_BANK = 67, 68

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
        or (BankFrame and BankFrame:IsShown())
        or (SendMailFrame and SendMailFrame:IsShown())
        or (TradeFrame and TradeFrame:IsShown())
end

local function LastBag()
    return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- The tooltip lines of a bag slot, or nil.
local function BagLines(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    return data.lines
end

-- A red line below the name: a level or skill the character lacks, or
-- "Already known".
local function HasRedLine(lines)
    for i = 2, #lines do
        local c = lines[i] and lines[i].leftColor
        local r = c and Plain(c.r or c[1])
        local g = c and Plain(c.g or c[2])
        local b = c and Plain(c.b or c[3])
        if type(r) == "number" and type(g) == "number" and type(b) == "number"
            and r >= 0.9 and g <= 0.25 and b <= 0.25 then
            return true
        end
    end
    return false
end

-- ── Cinematics ──────────────────────────────────────────────────────────────
-- Pre-rendered movies come with an id. In-game cinematics do not, so one is
-- known by where it started: the map and the player's spot on it, to the
-- nearest fiftieth. Seen lists are account-wide (OxedHubDB.qolSeen).

local cineEvents = CreateFrame("Frame")

local function SeenList()
    OxedHubDB.qolSeen = type(OxedHubDB.qolSeen) == "table" and OxedHubDB.qolSeen or {}
    local seen = OxedHubDB.qolSeen
    if type(seen.movies) ~= "table" then seen.movies = {} end
    if type(seen.scenes) ~= "table" then seen.scenes = {} end
    return seen
end

local function SceneKey()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local mapID = Plain(C_Map.GetBestMapForUnit("player"))
    if type(mapID) ~= "number" then return nil end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    local x, y = ok and pos and Plain(pos.x), ok and pos and Plain(pos.y)
    -- No position (many instances have none): it cannot be told apart from
    -- another cinematic on this map, so it counts as never seen.
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return ("%d:%d:%d"):format(mapID, math.floor(x * 50 + 0.5), math.floor(y * 50 + 0.5))
end

-- "all", or "seen" with this one seen before.
local function ShouldSkip(seenBefore)
    local mode = settings.skipCinematics
    return mode == "all" or (mode == "seen" and seenBefore)
end

local function StopMovie()
    if MovieFrame and MovieFrame:IsShown() then MovieFrame:Hide() end
end

local function StopScene()
    if CinematicFrame and CinematicFrame.isRealCinematic and StopCinematic then
        StopCinematic()
    elseif CanCancelScene and CanCancelScene() and CancelScene then
        CancelScene()
    end
end

cineEvents:SetScript("OnEvent", function(_, event, ...)
    if not (running and settings) then return end
    local seen = SeenList()
    if event == "PLAY_MOVIE" then
        local movieID = Plain(...)
        local key = movieID and tostring(movieID)
        local before = key and seen.movies[key] == true
        if key then seen.movies[key] = true end
        if ShouldSkip(before) then
            -- The game's own handler may show the movie after this one runs.
            StopMovie()
            C_Timer.After(0, StopMovie)
        end
    elseif event == "CINEMATIC_START" then
        local key = SceneKey()
        local before = key and seen.scenes[key] == true
        if key then seen.scenes[key] = true end
        -- A moment later, once the cinematic frame knows what it is showing.
        if ShouldSkip(before) then C_Timer.After(0.1, StopScene) end
    end
end)

local function StartCinematics()
    if settings.skipCinematics == "seen" or settings.skipCinematics == "all" then
        cineEvents:RegisterEvent("PLAY_MOVIE")
        cineEvents:RegisterEvent("CINEMATIC_START")
    else
        cineEvents:UnregisterAllEvents()
    end
end

-- ── Red error messages ──────────────────────────────────────────────────────
-- Each kind is a list of the game's own error strings (by global name, so
-- every language works); a missing name is skipped. A string with %s or %d
-- in it is matched as a pattern.

local ERROR_KINDS = {
    errResource = {
        "ERR_OUT_OF_RAGE", "ERR_OUT_OF_ENERGY", "ERR_OUT_OF_MANA", "ERR_OUT_OF_FOCUS",
        "ERR_OUT_OF_RUNIC_POWER", "ERR_OUT_OF_RUNES", "ERR_OUT_OF_HOLY_POWER", "ERR_OUT_OF_CHI",
        "ERR_OUT_OF_COMBO_POINTS", "ERR_OUT_OF_ARCANE_CHARGES", "ERR_OUT_OF_SOUL_SHARDS",
        "ERR_OUT_OF_LUNAR_POWER", "ERR_OUT_OF_INSANITY", "ERR_OUT_OF_MAELSTROM", "ERR_OUT_OF_FURY",
        "ERR_OUT_OF_PAIN", "ERR_OUT_OF_ESSENCE", "ERR_OUT_OF_HEALTH", "ERR_OUT_OF_POWER_DISPLAY",
        "SPELL_FAILED_NO_COMBO_POINTS",
    },
    errCooldown = {
        "ERR_ABILITY_COOLDOWN", "ERR_SPELL_COOLDOWN", "ERR_ITEM_COOLDOWN", "SPELL_FAILED_NOT_READY",
        "SPELL_FAILED_SPELL_IN_PROGRESS", "ERR_SPELL_FAILED_ANOTHER_IN_PROGRESS",
    },
    errRange = {
        "ERR_OUT_OF_RANGE", "SPELL_FAILED_OUT_OF_RANGE", "SPELL_FAILED_TOO_CLOSE",
        "ERR_BADATTACKFACING", "ERR_BADATTACKPOS", "SPELL_FAILED_UNIT_NOT_INFRONT",
        "SPELL_FAILED_NOT_BEHIND", "SPELL_FAILED_LINE_OF_SIGHT", "SPELL_FAILED_MOVING",
    },
    errTarget = {
        "ERR_NO_ATTACK_TARGET", "ERR_GENERIC_NO_TARGET", "ERR_INVALID_ATTACK_TARGET",
        "SPELL_FAILED_BAD_TARGETS", "SPELL_FAILED_BAD_IMPLICIT_TARGETS", "SPELL_FAILED_TARGETS_DEAD",
    },
}

local errEvents = CreateFrame("Frame")
local errExact, errPatterns = {}, {}
local errorsTaken = false
local blizzardErrorHandler

local function BuildErrorLists()
    wipe(errExact)
    wipe(errPatterns)
    for settingKey, names in pairs(ERROR_KINDS) do
        if settings[settingKey] then
            for _, name in ipairs(names) do
                local text = _G[name]
                if type(text) == "string" and text ~= "" then
                    if text:find("%", 1, true) then
                        -- %s / %d become a marker, everything else is
                        -- escaped (a lone % included), then the marker ".+".
                        local pattern = text:gsub("%%%d?%$?[sd]", "\1")
                        pattern = pattern:gsub("[%%%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
                        pattern = pattern:gsub("\1", ".+")
                        errPatterns[#errPatterns + 1] = "^" .. pattern .. "$"
                    else
                        errExact[text] = true
                    end
                end
            end
        end
    end
end

local function Hidden(message)
    if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return false end
    if errExact[message] then return true end
    for _, pattern in ipairs(errPatterns) do
        if message:find(pattern) then return true end
    end
    return false
end

errEvents:SetScript("OnEvent", function(_, event, errorType, message, ...)
    if Hidden(message) then return end
    if blizzardErrorHandler and UIErrorsFrame then
        blizzardErrorHandler(UIErrorsFrame, event, errorType, message, ...)
    end
end)

local function GiveErrorsBack()
    if not errorsTaken then return end
    errEvents:UnregisterEvent("UI_ERROR_MESSAGE")
    if UIErrorsFrame then UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE") end
    errorsTaken = false
end

local function StartErrors()
    BuildErrorLists()
    local any = next(errExact) ~= nil or #errPatterns > 0
    if not any then
        GiveErrorsBack()
        return
    end
    if errorsTaken or not UIErrorsFrame then return end
    blizzardErrorHandler = UIErrorsFrame:GetScript("OnEvent")
    if not blizzardErrorHandler then return end   -- nothing to hand messages back to
    UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
    errEvents:RegisterEvent("UI_ERROR_MESSAGE")
    errorsTaken = true
end

-- ── Boxes ───────────────────────────────────────────────────────────────────

local OPEN_STEP = 0.5   -- seconds between two boxes
-- Boxes that open a choice of reward: left for the player.
local NEVER_OPEN = {
    [240175] = true, [259996] = true, [277124] = true, [278004] = true, [278005] = true,
    [278006] = true, [278007] = true, [278008] = true, [278009] = true, [278010] = true,
    [278011] = true, [278012] = true, [278013] = true, [278014] = true, [278015] = true,
}
local OPENABLE_TEXT = ITEM_OPENABLE or "<Right Click to Open>"

local boxEvents = CreateFrame("Frame")
local openableCache = {}   -- [itemID] = true / false, once its tooltip was read
local opening = false
local scanQueued = false
local tries = {}           -- [itemID] = uses this run: a box that will not open is given up on

local function FreeSlots()
    local free = 0
    if not (C_Container and C_Container.GetContainerNumFreeSlots) then return 99 end
    for bag = 0, LastBag() do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family == nil or family == 0) and type(n) == "number" then free = free + n end
    end
    return free
end

local function IsOpenable(bag, slot, itemID)
    if NEVER_OPEN[itemID] then return false end
    local known = openableCache[itemID]
    if known ~= nil then return known end
    local lines = BagLines(bag, slot)
    if not lines or #lines == 0 then return false end   -- not loaded yet: ask again later
    local yes = false
    for _, line in ipairs(lines) do
        if Plain(line.leftText) == OPENABLE_TEXT then yes = true break end
    end
    if yes and HasRedLine(lines) then return false end    -- not for this character yet
    openableCache[itemID] = yes
    return yes
end

local function CanUseBags()
    return running and not InCombatLockdown() and not BusyElsewhere()
        and not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
end

local function NextBox()
    if not (C_Container and C_Container.GetContainerItemInfo) then return nil end
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and Plain(info.itemID)
            if itemID and not info.isLocked and (tries[itemID] or 0) < 3
                and IsOpenable(bag, slot, itemID) then
                return bag, slot, itemID
            end
        end
    end
    return nil
end

local function OpenOne()
    if not (settings.openBoxes and CanUseBags()) then opening = false return end
    if FreeSlots() < 1 then opening = false return end   -- the loot would have nowhere to go
    -- A loot window still open: wait for it to close (LOOT_CLOSED scans again).
    if LootFrame and LootFrame:IsShown() then opening = false return end
    local bag, slot, itemID = NextBox()
    if not bag then opening = false return end
    -- Checked again right before: bags shift as things stack.
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and Plain(info.itemID) == itemID then
        tries[itemID] = (tries[itemID] or 0) + 1
        C_Container.UseContainerItem(bag, slot)
    end
    C_Timer.After(OPEN_STEP, OpenOne)
end

-- ── Learning mounts, pets and toys ──────────────────────────────────────────

local learnButton
local learnQueue = {}

local function IsBound(bag, slot)
    if not (C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return false end
    local ok, bound = pcall(C_Item.IsBound, ItemLocation:CreateFromBagAndSlot(bag, slot))
    return ok and Plain(bound) == true
end

local function Learnable(itemID)
    if C_MountJournal and C_MountJournal.GetMountFromItem then
        local mountID = Plain(C_MountJournal.GetMountFromItem(itemID))
        if mountID then
            local isCollected = select(11, C_MountJournal.GetMountInfoByID(mountID))
            return Plain(isCollected) ~= true
        end
    end
    if C_PetJournal and C_PetJournal.GetPetInfoByItemID then
        local speciesID = Plain(select(13, C_PetJournal.GetPetInfoByItemID(itemID)))
        if type(speciesID) == "number" and speciesID > 0 then
            local owned = Plain(C_PetJournal.GetNumCollectedInfo(speciesID))
            return owned == 0
        end
    end
    if C_ToyBox and C_ToyBox.GetToyInfo and PlayerHasToy then
        if Plain(C_ToyBox.GetToyInfo(itemID)) then return not PlayerHasToy(itemID) end
    end
    return false
end

local function FindLearnables()
    wipe(learnQueue)
    if not (C_Container and C_Container.GetContainerItemInfo) then return learnQueue end
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and Plain(info.itemID)
            if itemID and not info.isLocked and Learnable(itemID) and IsBound(bag, slot) then
                local lines = BagLines(bag, slot)
                if lines and not HasRedLine(lines) then
                    learnQueue[#learnQueue + 1] = { bag = bag, slot = slot, itemID = itemID,
                        icon = Plain(info.iconFileID) }
                end
            end
        end
    end
    return learnQueue
end

local function PlaceLearnButton()
    learnButton:ClearAllPoints()
    learnButton:SetPoint(settings.learnPoint or "CENTER", UIParent, settings.learnPoint or "CENTER",
        tonumber(settings.learnX) or 0, tonumber(settings.learnY) or -180)
end

local function BuildLearnButton()
    if learnButton then return end
    local b = CreateFrame("Button", "OxedHubQoLLearnButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(42, 42)
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    -- Both edges: the secure action follows the "cast on key down" setting.
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:RegisterForDrag("LeftButton")
    b:Hide()

    local edge = b:CreateTexture(nil, "BACKGROUND")
    edge:SetPoint("TOPLEFT", -2, 2)
    edge:SetPoint("BOTTOMRIGHT", 2, -2)
    edge:SetColorTexture(0, 0.8, 1, 0.9)
    local dark = b:CreateTexture(nil, "BORDER")
    dark:SetPoint("TOPLEFT", -1, 1)
    dark:SetPoint("BOTTOMRIGHT", 1, -1)
    dark:SetColorTexture(0, 0, 0, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.bag and self.slot then GameTooltip:SetBagItem(self.bag, self.slot) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click to learn it."], 0, 0.8, 1)
        GameTooltip:AddLine(L["Shift-drag to move this button."], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and not InCombatLockdown() then
            self.dragging = true
            self:StartMoving()
        end
    end)
    b:SetScript("OnDragStop", function(self)
        if not self.dragging then return end
        self.dragging = false
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        settings.learnPoint, settings.learnX, settings.learnY = point, x, y
    end)
    b:SetScript("PostClick", function()
        C_Timer.After(1.5, function() Auto:ScanBags() end)
    end)
    learnButton = b
    PlaceLearnButton()
end

-- Aims the button at the first learnable item, or hides it. Out of combat
-- only: a secure button cannot change in a fight.
local function UpdateLearnButton()
    if InCombatLockdown() then return end
    local list = (running and settings.learnItems) and FindLearnables() or {}
    if #list == 0 then
        if learnButton then
            learnButton:Hide()
            learnButton:SetAttribute("type1", nil)
            learnButton:SetAttribute("item", nil)
        end
        return
    end
    BuildLearnButton()
    local first = list[1]
    learnButton.bag, learnButton.slot = first.bag, first.slot
    learnButton:SetAttribute("type1", "item")
    learnButton:SetAttribute("item", first.bag .. " " .. first.slot)
    learnButton.icon:SetTexture(first.icon or 134400)
    learnButton.count:SetText(#list > 1 and #list or "")
    learnButton:Show()
end

function Auto:ScanBags()
    if not running then return end
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(0.3, function()
        scanQueued = false
        if not running then return end
        UpdateLearnButton()
        if settings.openBoxes and not opening and CanUseBags() then
            opening = true
            wipe(tries)
            OpenOne()
        end
    end)
end

boxEvents:SetScript("OnEvent", function() Auto:ScanBags() end)

local function StartBoxes()
    if settings.openBoxes or settings.learnItems then
        boxEvents:RegisterEvent("BAG_UPDATE_DELAYED")
        boxEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
        boxEvents:RegisterEvent("LOOT_CLOSED")
        boxEvents:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
        boxEvents:RegisterEvent("NEW_MOUNT_ADDED")
        boxEvents:RegisterEvent("NEW_PET_ADDED")
        boxEvents:RegisterEvent("NEW_TOY_ADDED")
        Auto:ScanBags()
    else
        boxEvents:UnregisterAllEvents()
    end
    if not settings.learnItems then UpdateLearnButton() end
end

-- ── Combat log ──────────────────────────────────────────────────────────────

local DELVE_DIFFICULTY = 208
local MYTHIC_PLUS_DIFFICULTY = 8
local logEvents = CreateFrame("Frame")
local weStartedLog = false

local function IsLogging()
    if C_ChatInfo and C_ChatInfo.IsLoggingCombat then return C_ChatInfo.IsLoggingCombat() == true end
    return LoggingCombat and LoggingCombat() == true
end

-- Whether this place wants a log, by the switches.
local function WantLog()
    local info = { pcall(GetInstanceInfo) }
    if not info[1] then return false end
    local instanceType, difficultyID = Plain(info[3]), Plain(info[4])
    if instanceType == "raid" then return settings.logRaids == true end
    if instanceType == "party" then return settings.logMythicPlus == true and difficultyID == MYTHIC_PLUS_DIFFICULTY end
    if instanceType == "scenario" then return settings.logDelves == true and difficultyID == DELVE_DIFFICULTY end
    if instanceType == "pvp" or instanceType == "arena" then return settings.logPvP == true end
    return false
end

local function UpdateLog()
    if not LoggingCombat then return end
    local want = running and settings.combatLog and WantLog()
    if want then
        if not IsLogging() then
            -- Log sites need the advanced fields.
            if GetCVar and SetCVar and GetCVar("advancedCombatLogging") ~= "1" and not InCombatLockdown() then
                pcall(SetCVar, "advancedCombatLogging", "1")
            end
            LoggingCombat(true)
            weStartedLog = true
            Say(L["Combat log is on."])
        end
    elseif weStartedLog then
        -- Only a log this module started is stopped.
        if IsLogging() then
            LoggingCombat(false)
            Say(L["Combat log is off."])
        end
        weStartedLog = false
    end
end

logEvents:SetScript("OnEvent", function()
    -- The difficulty is not always settled on the first event.
    C_Timer.After(1, UpdateLog)
end)

local function StartLog()
    if settings.combatLog then
        logEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
        logEvents:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        logEvents:RegisterEvent("CHALLENGE_MODE_START")
        logEvents:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
    else
        logEvents:UnregisterAllEvents()
    end
    UpdateLog()
end

-- ── Keystone ────────────────────────────────────────────────────────────────

local KEYSTONE_IDS = { [180653] = true, [151086] = true, [158923] = true, [187786] = true }
local keyEvents = CreateFrame("Frame")
local pullTimer

local function IsKeystone(itemID)
    if C_Item and C_Item.IsItemKeystoneByID then
        local ok, yes = pcall(C_Item.IsItemKeystoneByID, itemID)
        if ok and Plain(yes) == true then return true end
    end
    return KEYSTONE_IDS[itemID] == true
end

local function InsertKey()
    if not (settings.keyInsert and running) or InCombatLockdown() then return end
    if C_ChallengeMode and C_ChallengeMode.GetSlottedKeystoneInfo and C_ChallengeMode.GetSlottedKeystoneInfo() then
        return   -- a key is in already
    end
    -- Only the key for this dungeon.
    local owned = C_MythicPlus and C_MythicPlus.GetOwnedKeystoneMapID and Plain(C_MythicPlus.GetOwnedKeystoneMapID())
    local here = Plain(select(8, GetInstanceInfo()))
    if not owned or owned ~= here then return end
    for bag = 0, LastBag() do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local itemID = Plain(C_Container.GetContainerItemID(bag, slot))
            if itemID and IsKeystone(itemID) then
                C_Container.UseContainerItem(bag, slot)
                return
            end
        end
    end
end

local function CancelPull()
    if pullTimer then
        pullTimer:Cancel()
        pullTimer = nil
    end
end

local function StartKeyNow()
    pullTimer = nil
    if not (settings.keyStartOnPull and running) or InCombatLockdown() then return end
    if not (ChallengesKeystoneFrame and ChallengesKeystoneFrame:IsShown()) then return end
    if not (C_ChallengeMode and C_ChallengeMode.GetSlottedKeystoneInfo and C_ChallengeMode.StartChallengeMode) then return end
    if not C_ChallengeMode.GetSlottedKeystoneInfo() then return end
    C_ChallengeMode.StartChallengeMode()
end

keyEvents:SetScript("OnEvent", function(_, event, ...)
    if event == "CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN" then
        -- The font's window needs a moment before it takes the key.
        C_Timer.After(0.2, InsertKey)
    elseif event == "START_PLAYER_COUNTDOWN" then
        local _, timeRemaining = ...
        timeRemaining = tonumber(Plain(timeRemaining))
        CancelPull()
        if settings.keyStartOnPull and timeRemaining and timeRemaining > 0 then
            pullTimer = C_Timer.NewTimer(timeRemaining, StartKeyNow)
        end
    elseif event == "CANCEL_PLAYER_COUNTDOWN" then
        CancelPull()
    end
end)

local function StartKeys()
    if settings.keyInsert or settings.keyStartOnPull then
        keyEvents:RegisterEvent("CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN")
        keyEvents:RegisterEvent("START_PLAYER_COUNTDOWN")
        keyEvents:RegisterEvent("CANCEL_PLAYER_COUNTDOWN")
    else
        keyEvents:UnregisterAllEvents()
        CancelPull()
    end
end

-- ── Delve power ─────────────────────────────────────────────────────────────
-- A delve's choice window with a single power in it asks nothing: it is taken.
-- Two or more are the player's call and are never touched.
--
-- ⚠ The game may refuse this call from an addon. That shows up as a blocked
--   action, not as a Lua error, so pcall cannot catch it. The first refusal is
--   remembered for this game build (lastDelveRefused) and from then on a sound
--   and a chat line say that a power is waiting. Never drop that check.

local delveEvents = CreateFrame("Frame")
local delvePressing = false     -- our own call is being judged right now
local delveDone, delveDoneAt    -- the last choice handled, and when
local delveWaited = false       -- a choice came up in a fight

local function Build()
    return GetBuildInfo and select(4, GetBuildInfo()) or 0
end

local function DelveWaiting()
    Say(L["A delve power is waiting for you."])
    if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then PlaySound(SOUNDKIT.READY_CHECK, "Master") end
end

-- The one power on offer: its button's id and its name, or nil.
local function OnlyPower()
    local info = C_PlayerChoice.GetCurrentPlayerChoiceInfo and C_PlayerChoice.GetCurrentPlayerChoiceInfo()
    local options = type(info) == "table" and info.options
    if type(options) ~= "table" or #options ~= 1 then return nil end
    local option = options[1]
    local buttons = option.buttons
    if type(buttons) ~= "table" or #buttons ~= 1 or Plain(option.disabledOption) ~= false then return nil end
    local button = buttons[1]
    -- A button that asks "are you sure" or hands out a quest is no power.
    if Plain(button.disabled) ~= false or button.confirmation ~= nil or button.rewardQuestID ~= nil then return nil end
    local id = Plain(button.id)
    if type(id) ~= "number" then return nil end
    return id, Plain(option.header) or "", tostring(Plain(info.choiceID)) .. ":" .. id
end

local function TakeDelvePower()
    if not (running and settings.autoDelvePower) then return end
    delveWaited = InCombatLockdown()
    if delveWaited then return end
    local ok, _, _, difficultyID = pcall(GetInstanceInfo)
    if not ok or Plain(difficultyID) ~= DELVE_DIFFICULTY then return end
    local okPower, id, name, key = pcall(OnlyPower)
    if not okPower or not id then return end
    -- The game sends the same choice several times over.
    if key == delveDone and GetTime() - delveDoneAt < 5 then return end
    delveDone, delveDoneAt = key, GetTime()
    if settings.lastDelveRefused == Build() then
        DelveWaiting()
        return
    end
    delvePressing = true
    pcall(C_PlayerChoice.SendPlayerChoiceResponse, id)
    C_Timer.After(0.3, function()
        if not delvePressing then return end   -- refused; said already
        delvePressing = false
        Say((L["Delve power taken: %s"]):format(name ~= "" and name or "?"))
    end)
end

delveEvents:SetScript("OnEvent", function(_, event, who)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if delvePressing and Plain(who) == addonName then
            delvePressing = false
            settings.lastDelveRefused = Build()
            DelveWaiting()
        end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" and not delveWaited then return end
    -- The window fills in a moment after the event; after a fight, a choice
    -- that came up during it is looked at again.
    C_Timer.After(0.2, TakeDelvePower)
end)

local function StartDelvePower()
    if settings.autoDelvePower and C_PlayerChoice and C_PlayerChoice.SendPlayerChoiceResponse then
        delveEvents:RegisterEvent("PLAYER_CHOICE_UPDATE")
        delveEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
        delveEvents:RegisterEvent("ADDON_ACTION_BLOCKED")
        delveEvents:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    else
        delveEvents:UnregisterAllEvents()
    end
end

-- ── Start and stop ──────────────────────────────────────────────────────────

function Auto:Apply()
    if not (running and settings) then return end
    StartCinematics()
    StartErrors()
    StartBoxes()
    StartLog()
    StartKeys()
    StartDelvePower()
end

function Auto:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Auto:Stop()
    running = false
    cineEvents:UnregisterAllEvents()
    GiveErrorsBack()
    boxEvents:UnregisterAllEvents()
    opening = false
    if settings then UpdateLearnButton() end
    if settings then UpdateLog() end   -- stops a log this module started
    logEvents:UnregisterAllEvents()
    keyEvents:UnregisterAllEvents()
    delveEvents:UnregisterAllEvents()
    CancelPull()
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Automation tab of Quality of Life's window. QualityOfLife.lua makes the
-- window and its tabs and hands over two columns, each with the window's
-- builders (AddCheckbox, AddChoice...) and a Heading.

function Auto:Build(left, right, config)
    settings = settings or config
    local function Changed() Auto:Apply() end

    left:Heading("Cinematics")
    left:AddChoice(settings, "skipCinematics", "Skip cinematics", {
        { value = "off",  text = "Never" },
        { value = "seen", text = "Ones already seen" },
        { value = "all",  text = "All of them" },
    }, Changed)

    left:Heading("Red error messages")
    left:AddCheckbox(settings, "errResource", "Hide \"Not enough rage\" and the like",
        "Rage, energy, mana, runes, combo points and every other resource.", Changed)
    left:AddCheckbox(settings, "errCooldown", "Hide \"Spell is not ready yet\" and the like",
        "Cooldowns, and another action already in progress.", Changed)
    left:AddCheckbox(settings, "errRange", "Hide \"Out of range\", facing and line of sight", nil, Changed)
    left:AddCheckbox(settings, "errTarget", "Hide \"You have no target\" and invalid target", nil, Changed)

    left:Heading("Boxes")
    left:AddCheckbox(settings, "openBoxes", "Open bags and boxes in your bags",
        "Anything that says \"Right Click to Open\". Not in combat, not at a vendor, bank or mailbox, and never with full bags.", Changed)
    left:AddCheckbox(settings, "learnItems", "Button to learn mounts, pets and toys you carry",
        "Shows when one you do not have yet is in your bags. Only items already bound to you, so nothing you mean to sell.", Changed)

    right:Heading("Combat log")
    right:AddCheckbox(settings, "combatLog", "Switch the combat log on by itself",
        "On when you enter, off when you leave (only if this switched it on). Advanced logging is turned on too.", Changed)
    right:AddCheckbox(settings, "logRaids", "In raids", nil, Changed)
    right:AddCheckbox(settings, "logMythicPlus", "In Mythic+", nil, Changed)
    right:AddCheckbox(settings, "logDelves", "In delves", nil, Changed)
    right:AddCheckbox(settings, "logPvP", "In battlegrounds and arenas", nil, Changed)

    right:Heading("Keystone")
    right:AddCheckbox(settings, "keyInsert", "Put your key into the font when it opens",
        "Only the key for the dungeon you are in.", Changed)
    right:AddCheckbox(settings, "keyStartOnPull", "Start the key when a pull timer ends",
        "With your key in the open font, the key starts as the countdown reaches zero.", Changed)

    if C_PlayerChoice and OxedHub.IsMainline then
        right:Heading("Delve power")
        right:AddCheckbox(settings, "autoDelvePower", "Take the delve power when only one is offered",
            "Two or more are always left to you. Should the game refuse it, a sound tells you a power is waiting.", Changed)
    end

    right:AddModuleLinks("Related modules", { "mythiclooter", "breslusttracker" })
    right:AddNote("The party's keys are in Mythic Looter's Keys tab; battle-res charges and the Bloodlust lockout in BRes & Lust Tracker.")
end

-- Opens Quality of Life's window on this tab.
function Auto:ShowOptions()
    if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("automation") end
end
