-- ============================================================================
-- Talent Reminder (built-in OxedHub module)
-- Pick a talent loadout for a dungeon or raid, and for any of its bosses. When
-- you arrive, or target one of those bosses out of combat, and a different
-- loadout is in use, a bar says so; a click on it switches.
--
-- Buff Reminder already does this per kind of content (all dungeons, all
-- raids). This one is per place and per boss, and wins where both have a say:
-- they are not meant to be set for the same thing.
--
-- Bosses come from the game's own journal for the instance you are in, so the
-- window can only list them while you are inside. A boss is recognised by its
-- name when you target it, which works out of combat only (names are secret in
-- a fight) -- and that is the only time talents can be changed anyway.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled      = false,  -- off until the player switches it on (see ModuleAPI:Register)
    showBar      = true,   -- the bar on screen while the loadout is wrong
    chat         = true,   -- one line in chat when it becomes wrong
    bosses       = true,   -- per-boss choices, recognised by targeting the boss
    hideInCombat = true,   -- nothing can be switched in a fight
    sound        = "",     -- OxedHub sound id; empty plays nothing
    -- Where the bar sits (plain values, set when the player drags it).
    point = nil, relPoint = nil, x = nil, y = nil,
}

local settings          -- OxedHubDB.modules.talentreminder, bound at login
local running = false
local optionsWindow
local bar

local PREFIX = "|cff00ff00OxedHub:|r "
local ICON = "Interface\\Icons\\Ability_Marksmanship"

-- ── Reading the talents ─────────────────────────────────────────────────────

local function CurrentSpecID()
    if not GetSpecialization then return nil end
    local index = GetSpecialization()
    if not index then return nil end
    return (GetSpecializationInfo(index))
end

local function SpecKey(specID) return tostring(specID or 0) end

-- The saved loadouts of a spec, as { name, configID } pairs.
local function Loadouts(specID)
    local list = {}
    if not (specID and C_ClassTalents and C_ClassTalents.GetConfigIDsBySpecID and C_Traits) then return list end
    local ok, ids = pcall(C_ClassTalents.GetConfigIDsBySpecID, specID)
    if not ok or type(ids) ~= "table" then return list end
    for _, id in ipairs(ids) do
        local okInfo, info = pcall(C_Traits.GetConfigInfo, id)
        if okInfo and info and type(info.name) == "string" and info.name ~= "" then
            list[#list + 1] = { name = info.name, configID = id }
        end
    end
    return list
end

local function LoadoutID(specID, name)
    for _, loadout in ipairs(Loadouts(specID)) do
        if loadout.name == name then return loadout.configID end
    end
    return nil
end

-- Name of the loadout in use; false on an unsaved build; nil when unknown.
local function ActiveLoadoutName(specID)
    if not (specID and C_ClassTalents and C_ClassTalents.GetLastSelectedSavedConfigID and C_Traits) then return nil end
    local ok, id = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, specID)
    if not ok then return nil end
    if not id then return false end
    local okInfo, info = pcall(C_Traits.GetConfigInfo, id)
    if okInfo and info and type(info.name) == "string" then return info.name end
    return nil
end

-- ── Where the player is ─────────────────────────────────────────────────────

local encounterCache = {}   -- instanceID -> { { id, name, names = { [name] = true } }, ... }

-- The instance the player is in, when it is one a loadout can be chosen for.
local function CurrentPlace()
    local inInstance, kind = IsInInstance()
    if not inInstance or not (kind == "party" or kind == "raid" or kind == "scenario") then return nil end
    local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
    if not instanceID then return nil end
    return { id = instanceID, name = name or "?" }
end

-- The bosses of the instance the player is in, from the journal.
local function Encounters(instanceID)
    if encounterCache[instanceID] then return encounterCache[instanceID] end
    local list = {}
    if not (EJ_GetInstanceForMap and EJ_GetEncounterInfoByIndex and C_Map and C_Map.GetBestMapForUnit) then
        return list
    end
    local okMap, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    local okJ, journalID = pcall(EJ_GetInstanceForMap, okMap and mapID or 0)
    if not okJ or not journalID or journalID == 0 then return list end   -- not cached: try again on a later map

    for index = 1, 30 do
        local ok, name, _, encounterID = pcall(EJ_GetEncounterInfoByIndex, index, journalID)
        if not ok or not name then break end
        local boss = { id = encounterID, name = name, names = { [name] = true } }
        -- Councils and duos: each creature's own name counts too.
        if EJ_GetCreatureInfo then
            for c = 1, 6 do
                local okC, _, creature = pcall(EJ_GetCreatureInfo, c, encounterID)
                if not okC or not creature then break end
                boss.names[creature] = true
            end
        end
        list[#list + 1] = boss
    end
    encounterCache[instanceID] = list
    return list
end

local function Choices(specID)
    settings.choices = type(settings.choices) == "table" and settings.choices or {}
    local key = SpecKey(specID)
    if type(settings.choices[key]) ~= "table" then settings.choices[key] = {} end
    return settings.choices[key]
end

-- ── What should be in use ───────────────────────────────────────────────────

local focusBoss            -- the boss last targeted here, out of combat
local dismissedFor         -- the "want|where" the player right-clicked away
local lastAnnounced        -- the same, for the chat line and the sound
local pending              -- a loadout that is still being applied

-- Returns wanted loadout, where it was chosen for, and the loadout in use.
local function Wanted()
    local specID = CurrentSpecID()
    local place = CurrentPlace()
    if not (specID and place) then return nil end
    local mine = Choices(specID)
    local want, where
    if settings.bosses and focusBoss and mine["e" .. focusBoss.id] then
        want, where = mine["e" .. focusBoss.id], focusBoss.name
    elseif mine["i" .. place.id] then
        want, where = mine["i" .. place.id], place.name
    end
    if not want then return nil end
    -- A loadout deleted since it was chosen: nothing a click could load.
    if not LoadoutID(specID, want) then return nil end
    return want, where, ActiveLoadoutName(specID), specID
end

-- ── The bar ─────────────────────────────────────────────────────────────────

local function SavePosition(frame)
    local point, _, relPoint, x, y = frame:GetPoint()
    settings.point, settings.relPoint, settings.x, settings.y = point, relPoint, x, y
end

local function Switch(want, specID)
    if InCombatLockdown() then
        print(PREFIX .. L["Talents cannot be changed in combat."])
        return
    end
    local configID = LoadoutID(specID, want)
    if not (configID and C_ClassTalents and C_ClassTalents.LoadConfig) then return end
    local ok, result = pcall(C_ClassTalents.LoadConfig, configID, true)
    local codes = Enum and Enum.LoadConfigResult
    if not ok or result == nil or (codes and result == codes.Error) then
        if PlayerSpellsUtil and PlayerSpellsUtil.OpenToClassTalentsTab then PlayerSpellsUtil.OpenToClassTalentsTab() end
        return
    end
    if codes and result == codes.LoadInProgress then
        pending = { specID = specID, configID = configID, untilTime = GetTime() + 10 }
    elseif C_ClassTalents.UpdateLastSelectedSavedConfigID then
        pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, specID, configID)
    end
end

local function BuildBar()
    if bar then return bar end
    bar = CreateFrame("Button", "OxedHubTalentReminderBar", UIParent, "BackdropTemplate")
    bar:SetSize(320, 46)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:RegisterForDrag("LeftButton")
    bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    bar:SetBackdropColor(0.08, 0.05, 0.02, 0.88)
    bar:SetBackdropBorderColor(1, 0.55, 0.1, 0.9)
    bar:Hide()

    bar.icon = bar:CreateTexture(nil, "ARTWORK")
    bar.icon:SetSize(36, 36)
    bar.icon:SetPoint("LEFT", 5, 0)
    bar.icon:SetTexture(ICON)

    bar.title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    bar.title:SetPoint("TOPLEFT", bar.icon, "TOPRIGHT", 8, -2)
    bar.title:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    bar.title:SetJustifyH("LEFT")

    bar.line = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.line:SetPoint("BOTTOMLEFT", bar.icon, "BOTTOMRIGHT", 8, 2)
    bar.line:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    bar.line:SetJustifyH("LEFT")

    bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    bar:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            dismissedFor = self.key
            self:Hide()
        elseif self.want then
            Switch(self.want, self.specID)
        end
    end)
    bar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Talent Reminder"])
        GameTooltip:AddLine(L["Left-click: switch to this loadout."], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: hide until something changes."], 1, 1, 1)
        GameTooltip:AddLine(L["Drag to move."], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)

    if settings.point then
        bar:SetPoint(settings.point, UIParent, settings.relPoint or settings.point, settings.x or 0, settings.y or 0)
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -170)
    end
    if OxedHub.HideInPetBattle then OxedHub:HideInPetBattle(bar) end
    return bar
end

local function HideBar()
    if bar then bar:Hide() end
end

local function Refresh()
    if not running then HideBar() return end
    local want, where, active, specID = Wanted()
    -- Unknown (nil) is not wrong: say nothing rather than guess.
    if not want or active == nil or active == want then
        HideBar()
        lastAnnounced = nil
        return
    end

    local key = want .. "|" .. tostring(where)
    if key ~= lastAnnounced then
        lastAnnounced = key
        dismissedFor = nil
        if settings.chat then
            print(PREFIX .. (L["%s wants the talent loadout |cffffd100%s|r (in use: %s)."]):format(
                where, want, active or L["an unsaved build"]))
        end
        if settings.sound and settings.sound ~= "" and OxedHub.ModuleAPI then
            OxedHub.ModuleAPI:PlaySound(settings.sound)
        end
    end

    if not settings.showBar or dismissedFor == key
        or (settings.hideInCombat and InCombatLockdown()) then
        HideBar()
        return
    end
    local frame = BuildBar()
    frame.want, frame.specID, frame.key = want, specID, key
    frame.title:SetText((L["Wrong talents for %s"]):format(where))
    frame.line:SetText((L["Wanted: |cffffd100%s|r   In use: %s"]):format(want, active or L["an unsaved build"]))
    frame:Show()
end

-- A short wait after a burst of events (loading in, a talent swap) reads the
-- settled state once.
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.5, function()
        refreshQueued = false
        Refresh()
    end)
end

-- ── Recognising a boss ──────────────────────────────────────────────────────

local function TargetName()
    local okE, exists = pcall(UnitExists, "target")
    if not okE or (issecretvalue and issecretvalue(exists)) or not exists then return nil end
    local ok, name = pcall(UnitName, "target")
    if not ok or type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return nil end
    return name
end

local function CheckTarget()
    if not settings.bosses or InCombatLockdown() then return end
    local place = CurrentPlace()
    if not place then return end
    local name = TargetName()
    if not name then return end
    for _, boss in ipairs(Encounters(place.id)) do
        if boss.names[name] then
            if not focusBoss or focusBoss.id ~= boss.id then
                focusBoss = boss
                QueueRefresh()
            end
            return
        end
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

local lastInstanceID

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, ...)
    if not running then return end
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        local place = CurrentPlace()
        local id = place and place.id
        if id ~= lastInstanceID then
            lastInstanceID = id
            focusBoss, dismissedFor, lastAnnounced = nil, nil, nil
        end
        QueueRefresh()
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckTarget()
    elseif event == "ENCOUNTER_END" then
        -- Killed or wiped: the next boss is not known until it is targeted.
        focusBoss = nil
        QueueRefresh()
    elseif event == "TRAIT_CONFIG_UPDATED" then
        if pending and GetTime() < pending.untilTime and C_ClassTalents.UpdateLastSelectedSavedConfigID then
            pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, pending.specID, pending.configID)
        end
        pending = nil
        QueueRefresh()
    else
        QueueRefresh()
    end
end)

local EVENTS = {
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_TARGET_CHANGED", "ENCOUNTER_END",
    "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
}

local function SetEvents(on)
    for _, event in ipairs(EVENTS) do
        if on then pcall(watcher.RegisterEvent, watcher, event) else pcall(watcher.UnregisterEvent, watcher, event) end
    end
end

-- ── Settings ────────────────────────────────────────────────────────────────

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.talentreminder
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.talentreminder = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    -- spec -> { ["i<instanceID>"] = loadout name, ["e<encounterID>"] = loadout name }
    if type(config.choices) ~= "table" then config.choices = {} end
    settings = config
end

-- One row of the place list: a label and a button opening a list of loadouts.
local function MakeRow(w)
    local row = {}
    row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.label:SetJustifyH("LEFT")
    row.label:SetWidth(210)
    row.label:SetWordWrap(false)
    row.button = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    row.button:SetSize(190, 22)
    row.button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return row
end

local MAX_ROWS = 14

local function FillWindow(w)
    local specID = CurrentSpecID()
    local place = CurrentPlace()
    local y = w.listTop
    for _, row in ipairs(w.rows) do row.label:Hide() row.button:Hide() end

    if not specID then
        w.status:SetText(L["Choose a specialisation first."])
    elseif not place then
        w.status:SetText(L["Enter a dungeon or raid: its bosses are listed here while you are inside."])
    else
        local specName = GetSpecializationInfoByID and select(2, GetSpecializationInfoByID(specID))
        w.status:SetText((L["%s, for %s"]):format(place.name, specName or "?"))
    end
    y = y - 22

    if specID and place then
        local mine = Choices(specID)
        local loadouts = Loadouts(specID)
        local entries = { { key = "i" .. place.id, text = L["The whole instance"], gold = true } }
        if settings.bosses then
            for _, boss in ipairs(Encounters(place.id)) do
                entries[#entries + 1] = { key = "e" .. boss.id, text = boss.name }
            end
        end
        for index, entry in ipairs(entries) do
            if index > MAX_ROWS then break end
            local row = w.rows[index]
            if not row then
                row = MakeRow(w)
                w.rows[index] = row
            end
            row.label:ClearAllPoints()
            row.label:SetPoint("TOPLEFT", w, "TOPLEFT", 20, y - 4)
            row.label:SetText(entry.text)
            if entry.gold then row.label:SetTextColor(1, 0.82, 0) else row.label:SetTextColor(1, 1, 1) end
            row.button:ClearAllPoints()
            row.button:SetPoint("TOPLEFT", w, "TOPLEFT", 240, y)
            local function Label()
                row.button:SetText(mine[entry.key] or L["Don't care"])
            end
            local function Pick(value)
                mine[entry.key] = value
                Label()
                lastAnnounced, dismissedFor = nil, nil
                QueueRefresh()
            end
            row.button:SetScript("OnClick", function(self, mouse)
                if mouse == "RightButton" then Pick(nil) return end
                if MenuUtil and MenuUtil.CreateContextMenu then
                    MenuUtil.CreateContextMenu(self, function(_, root)
                        root:CreateRadio(L["Don't care"], function() return mine[entry.key] == nil end,
                            function() Pick(nil) end)
                        for _, loadout in ipairs(loadouts) do
                            local name = loadout.name
                            root:CreateRadio(name, function() return mine[entry.key] == name end,
                                function() Pick(name) end)
                        end
                    end)
                    return
                end
                -- No menus on this client: step through the choices.
                local nextName, found = nil, mine[entry.key] == nil
                for _, loadout in ipairs(loadouts) do
                    if found then nextName = loadout.name break end
                    if loadout.name == mine[entry.key] then found = true end
                end
                Pick(nextName)
            end)
            Label()
            row.label:Show()
            row.button:Show()
            y = y - 26
        end
    end
    w.note:ClearAllPoints()
    w.note:SetPoint("TOPLEFT", w, "TOPLEFT", 20, y - 8)
    w:SetHeight(math.max(220, -(y - 8) + w.note:GetStringHeight() + 60))
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        local w = API:CreateOptionsWindow("Talent Reminder", 470, 400)
        w:AddCheckbox(settings, "showBar", "Show a bar while the loadout is wrong",
            "Click it to switch, right-click to hide it until something changes.", QueueRefresh)
        w:AddCheckbox(settings, "chat", "Say it in chat")
        w:AddCheckbox(settings, "bosses", "Choices per boss",
            "A boss is recognised when you target it out of combat.", function()
                focusBoss = nil
                if w:IsShown() then FillWindow(w) end
                QueueRefresh()
            end)
        w:AddCheckbox(settings, "hideInCombat", "Hide the bar in combat", nil, QueueRefresh)
        w:AddSoundPicker(settings, "sound", "Sound", "None")
        w:AddModuleLinks("Talents per kind of content:", { "buffreminder" })

        w.status = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        w.status:SetPoint("TOPLEFT", w, "TOPLEFT", 18, w.cursorY - 8)
        w.status:SetPoint("RIGHT", w, "RIGHT", -18, 0)
        w.status:SetJustifyH("LEFT")
        w.listTop = w.cursorY - 8
        w.rows = {}
        w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.note:SetWidth(430)
        w.note:SetJustifyH("LEFT")
        w.note:SetTextColor(0.75, 0.75, 0.75)
        w.note:SetText(L["Choices are kept per specialisation. A boss choice wins while that boss is your focus; after a kill or a wipe the instance choice is back. Right-click a choice to clear it. In a Mythic+ key talents are locked once the timer starts."])
        w:HookScript("OnShow", function(self) FillWindow(self) end)
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- ── Registration ────────────────────────────────────────────────────────────

local function Start()
    if running then return end
    running = true
    lastInstanceID = nil
    SetEvents(true)
    QueueRefresh()
end

local function Stop()
    running = false
    SetEvents(false)
    focusBoss, dismissedFor, lastAnnounced, pending = nil, nil, nil, nil
    HideBar()
end

SLASH_OXEDTALENTREMINDER1 = "/oxtalents"
SlashCmdList["OXEDTALENTREMINDER"] = function() ShowOptions() end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- Loadouts are the main game's; there is nothing to watch without them.
    if not (C_ClassTalents and C_ClassTalents.GetConfigIDsBySpecID) then return end
    BindSettings()
    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "talentreminder",
        name     = "Talent Reminder",
        version  = "1.0.0",
        author   = "Oxed",
        category = "groups",
        client   = "midnight",
        added    = 20261206,
        updated  = 20261206,
        keywords = { "talent", "talents", "loadout", "build", "boss", "dungeon", "raid", "spec" },
        desc     = "Warns when the loadout is wrong for this dungeon or boss. A click switches. /oxtalents",
        icon     = ICON,

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, config)
            settings = config
            if type(settings.choices) ~= "table" then settings.choices = {} end
            Start()
        end,

        OnDisable = function() Stop() end,
    })
end)
