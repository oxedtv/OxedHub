-- ============================================================================
-- Secrets (part of the Quality of Life module)
-- A checklist of the game's secret collectibles: hidden mounts, pets, toys,
-- achievements and the puzzles behind them. Each one shows whether it is
-- collected, and its steps tick off by themselves as quests are flagged,
-- items reach your bags, criteria are earned or reputation is reached.
-- A step with a location sets a map pin (TomTom's too, when it is loaded).
--
-- Data: SecretsData.lua (Midnight) and SecretsDataForever.lua (Forever),
-- picked by OxedHub.IsMainline.
--
-- ⚠ Notes for whoever edits this next:
--   * Every game call that reads collections goes through pcall: the journals
--     answer nil (not false) until they have loaded, and that "cannot tell"
--     is kept apart from "missing" so nothing flashes red at login.
--   * Steps of an in-order chain (sequential = true) often leave nothing to
--     detect once the next one is done. The furthest step reached is saved
--     per character by its label, in settings.secretsChain.
--   * Alerts compare against the previous pass only after a first quiet pass,
--     so logging in never announces everything already done. Nothing is
--     recomputed in combat; the pass waits for the fight to end.
--   * The search box is created with SetAutoFocus(false): see CLAUDE.md.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Secrets = {}
OxedHub.QoLSecrets = Secrets

local PREFIX = "|cff00ccffOxedHub Secrets:|r "
local FALLBACK_ICON = 134400        -- question mark
local DONE, READY, MISSING = "done", "ready", "missing"

local settings                      -- the Quality of Life settings table
local running = false
local entries = {}                  -- the data for this client
local byName = {}                   -- [entry.name] = entry
local statusCache = {}              -- [entry] = "collected" / "missing" / "unknown"
local window                        -- the checklist window
local selected                      -- the entry shown on the right
local filterStatus = "all"          -- "all", "missing", "collected"
local filterKind = "all"
local searchText = ""
local lastSnapshot                  -- [entry] = { status, steps = { [label] = state } }
local pending = false
local events = CreateFrame("Frame")

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Calls fn, returning its first result, or nil when it errors.
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    return Plain(v)
end

-- ── Reading the game ────────────────────────────────────────────────────────

local function CharacterKey()
    local name, realm = UnitName("player"), GetRealmName and GetRealmName()
    if type(name) ~= "string" or type(realm) ~= "string" or realm == "" then return nil end
    return name .. "-" .. realm
end

-- Account-wide where the game can say so (what a secret means on Midnight),
-- else this character.
local function QuestDoneAccount(questID)
    if not C_QuestLog then return false end
    if C_QuestLog.IsQuestFlaggedCompletedOnAccount then
        return Ask(C_QuestLog.IsQuestFlaggedCompletedOnAccount, questID) == true
    end
    return Ask(C_QuestLog.IsQuestFlaggedCompleted, questID) == true
end

local function QuestDone(questID)
    return C_QuestLog and Ask(C_QuestLog.IsQuestFlaggedCompleted, questID) == true or false
end

local function OnQuest(questID)
    if C_QuestLog and C_QuestLog.IsOnQuest then return Ask(C_QuestLog.IsOnQuest, questID) == true end
    if GetQuestLogIndexByID then return (Ask(GetQuestLogIndexByID, questID) or 0) > 0 end
    return false
end

-- Bags, bank and warband bank.
local function ItemCount(itemID)
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, itemID, true, nil, nil, true)
        if ok and type(Plain(n)) == "number" then return n end
    end
    if GetItemCount then
        local ok, n = pcall(GetItemCount, itemID, true)
        if ok and type(Plain(n)) == "number" then return n end
    end
    return 0
end

local function Equipped(itemID)
    local fn = (C_Item and C_Item.IsEquippedItem) or IsEquippedItem
    return Ask(fn, itemID) == true
end

local function AchievementDone(id)
    if not GetAchievementInfo then return false end
    local ok, _, _, _, completed = pcall(GetAchievementInfo, id)
    return ok and Plain(completed) == true
end

local function MountIDOf(entry)
    if type(entry.mountID) == "number" then return entry.mountID end
    if type(entry.itemID) == "number" and C_MountJournal and C_MountJournal.GetMountFromItem then
        return Ask(C_MountJournal.GetMountFromItem, entry.itemID)
    end
    return nil
end

-- true / false, or nil while the journal has not loaded.
local function MountOwned(mountID)
    if not (mountID and C_MountJournal and C_MountJournal.GetMountInfoByID) then return nil end
    local r = { pcall(C_MountJournal.GetMountInfoByID, mountID) }
    if not r[1] then return nil end
    local collected = Plain(r[12])
    if collected == nil then return nil end
    return collected == true
end

local function PetOwned(speciesID)
    if not (speciesID and C_PetJournal and C_PetJournal.GetNumCollectedInfo) then return nil end
    local owned = Ask(C_PetJournal.GetNumCollectedInfo, speciesID)
    if type(owned) ~= "number" then return nil end
    return owned > 0
end

local function ToyOwned(itemID)
    if not (itemID and PlayerHasToy) then return nil end
    local has = Ask(PlayerHasToy, itemID)
    if has == nil then return nil end
    return has == true
end

local function AppearanceOwned(itemID)
    if not (itemID and C_TransmogCollection) then return nil end
    if C_TransmogCollection.PlayerHasTransmog then
        local has = Ask(C_TransmogCollection.PlayerHasTransmog, itemID)
        if has ~= nil then return has == true end
    end
    if C_TransmogCollection.GetItemInfo and C_TransmogCollection.GetSourceInfo then
        local ok, _, sourceID = pcall(C_TransmogCollection.GetItemInfo, itemID)
        sourceID = ok and Plain(sourceID)
        if sourceID then
            local info = Ask(C_TransmogCollection.GetSourceInfo, sourceID)
            if type(info) == "table" and info.isCollected ~= nil then return info.isCollected == true end
        end
    end
    return nil
end

local function DecorOwned(itemID)
    if not (itemID and C_HousingCatalog and C_HousingCatalog.GetCatalogEntryInfoByItem) then return nil end
    local info = Ask(C_HousingCatalog.GetCatalogEntryInfoByItem, itemID, true)
    if type(info) ~= "table" then return nil end
    local total = (tonumber(info.totalNumStored) or 0) + (tonumber(info.numPlaced) or 0) + (tonumber(info.totalNumPlaced) or 0)
    if total > 0 then return true end
    local subtype = info.entryID and info.entryID.entrySubtype
    if not subtype or subtype == 0 then return nil end
    return subtype ~= 1
end

-- ── Steps ───────────────────────────────────────────────────────────────────

local EntryStatus   -- forward: a step can ask how many other secrets are collected

local function Faction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    return f == "Alliance" and "alliance" or "horde"
end

local function Substeps(step)
    if step.factionSubsteps then return step.factionSubsteps[Faction()] end
    return step.substeps
end

local function StepItems(step)
    if step.itemIDs then
        local n = 0
        for _, id in ipairs(step.itemIDs) do n = n + ItemCount(id) end
        return n
    elseif step.itemID then
        return ItemCount(step.itemID)
    end
    return 0
end

local function StepHasQuest(step)
    return step.questID ~= nil or step.questIDs ~= nil
end

local function StepQuestDone(step)
    if step.questID and QuestDone(step.questID) then return true end
    if step.questIDs then
        for _, id in ipairs(step.questIDs) do
            if QuestDone(id) then return true end
        end
    end
    return false
end

-- The collectible a "claim it" step's item turns into is owned: the item
-- itself is gone from the bags by then.
local function StepCollectibleOwned(step)
    local id = step.itemID
    if type(id) ~= "number" then return false end
    if ToyOwned(id) then return true end
    if step.speciesID and PetOwned(step.speciesID) then return true end
    if C_MountJournal and C_MountJournal.GetMountFromItem then
        local mountID = Ask(C_MountJournal.GetMountFromItem, id)
        if mountID and MountOwned(mountID) then return true end
    end
    if AppearanceOwned(id) then return true end
    if DecorOwned(id) then return true end
    return false
end

-- done / total for a step with substeps.
local function SubstepProgress(step)
    local subs = Substeps(step)
    if not subs then return 0, 0 end
    if step.chain then
        -- A trading chain: how far along it is the item now held.
        local held = 0
        for i, sub in ipairs(subs) do
            if sub.itemID and ItemCount(sub.itemID) >= 1 then held = i end
        end
        return held, #subs
    end
    local done, total = 0, 0
    for _, sub in ipairs(subs) do
        local need = sub.count or 1
        total = total + need
        if sub.questID and QuestDone(sub.questID) then
            done = done + need
        elseif sub.itemID then
            done = done + math.min(ItemCount(sub.itemID), need)
        end
    end
    return done, total
end

local mindseekerBusy = false

local function StepState(step)
    if StepQuestDone(step) then return DONE end
    if step.onQuestID and (OnQuest(step.onQuestID) or QuestDoneAccount(step.onQuestID)) then return DONE end
    if step.criteriaID and step.achievementID and GetAchievementCriteriaInfoByID then
        local ok, _, _, completed = pcall(GetAchievementCriteriaInfoByID, step.achievementID, step.criteriaID)
        if ok and Plain(completed) then return DONE end
    end
    if step.achievementID and AchievementDone(step.achievementID) then return DONE end
    if step.renownReq then
        if C_MajorFactions and C_MajorFactions.GetCurrentRenownLevel then
            local level = Ask(C_MajorFactions.GetCurrentRenownLevel, step.renownReq.factionID)
            if type(level) == "number" and level >= step.renownReq.level then return DONE end
        end
        return MISSING
    end
    if step.mindseekerReq then
        if mindseekerBusy then return MISSING end
        mindseekerBusy = true
        local count = 0
        for _, e in ipairs(entries) do
            if e.mindSeeker and EntryStatus(e) == "collected" then count = count + 1 end
        end
        mindseekerBusy = false
        return count >= step.mindseekerReq and DONE or MISSING
    end
    if step.repReq then
        local data = C_Reputation and C_Reputation.GetFactionDataByID
            and Ask(C_Reputation.GetFactionDataByID, step.repReq.factionID)
        local standing = type(data) == "table" and tonumber(data.reaction) or 0
        return standing >= step.repReq.standingID and DONE or MISSING
    end
    if Substeps(step) then
        local need = step.count or 1
        if (step.itemID or step.itemIDs) and StepItems(step) >= need then return DONE end
        if step.itemID or step.itemIDs then return MISSING end
        local done, total = SubstepProgress(step)
        return (total > 0 and done >= total) and DONE or MISSING
    end
    if step.itemID or step.itemIDs then
        if StepItems(step) >= (step.count or 1) then
            -- Holding the item of a quest step: ready to hand in.
            return StepHasQuest(step) and READY or DONE
        end
        if StepCollectibleOwned(step) then return DONE end
        if Equipped(step.itemID) then return StepHasQuest(step) and READY or DONE end
    end
    return MISSING
end

local function StepsOf(entry)
    if entry.stepsRef and byName[entry.stepsRef] then return byName[entry.stepsRef].steps end
    return entry.steps
end

-- The furthest step of an in-order chain, live or remembered (0 for none).
local function ChainProgress(entry, steps)
    local live = 0
    for i = #steps, 1, -1 do
        if StepState(steps[i]) == DONE then live = i break end
    end
    local key = CharacterKey()
    if not (key and settings and type(settings.secretsChain) == "table") then return live end
    local mine = settings.secretsChain[key]
    if type(mine) ~= "table" then
        mine = {}
        settings.secretsChain[key] = mine
    end
    local saved = 0
    if mine[entry.name] then
        for i, step in ipairs(steps) do
            if step.label == mine[entry.name] then saved = i break end
        end
    end
    if live > saved then
        mine[entry.name] = steps[live].label
        return live
    end
    return saved
end

-- The state of every top-level step, in order.
local function StepStates(entry)
    local steps = StepsOf(entry)
    local states = {}
    if not steps then return states end
    local reached = entry.sequential and ChainProgress(entry, steps) or 0
    for i, step in ipairs(steps) do
        states[i] = (i <= reached) and DONE or StepState(step)
    end
    return states
end

-- ── Entries ─────────────────────────────────────────────────────────────────

local KIND_CHECK = {
    toy = function(e) return ToyOwned(e.itemID) end,
    mount = function(e) return MountOwned(MountIDOf(e)) end,
    pet = function(e) return PetOwned(e.speciesID) end,
    achievement = function(e) return e.achievementID and AchievementDone(e.achievementID) or nil end,
    transmog = function(e) return AppearanceOwned(e.itemID) end,
    housing = function(e) return DecorOwned(e.itemID) end,
    quest = function(e)
        if e.questIDs then
            for _, id in ipairs(e.questIDs) do
                if QuestDoneAccount(id) then return true end
            end
            return false
        end
        if e.questID then return QuestDoneAccount(e.questID) end
        return nil
    end,
    mystery = function(e)
        local steps = StepsOf(e)
        if not steps or #steps == 0 then return nil end
        if e.sequential then
            return ChainProgress(e, steps) == #steps or nil
        end
        for _, step in ipairs(steps) do
            if StepState(step) ~= DONE then return nil end
        end
        return true
    end,
}

-- "collected", "missing" or "unknown".
EntryStatus = function(entry)
    local cached = statusCache[entry]
    if cached then return cached end
    local have
    -- Most secrets flag a hidden quest when they are done.
    if type(entry.questID) == "number" and QuestDoneAccount(entry.questID) then
        have = true
    else
        local check = KIND_CHECK[entry.kind]
        if check then
            local ok, v = pcall(check, entry)
            if ok then have = v end
        end
    end
    local status = (have == true and "collected") or (have == false and "missing") or "unknown"
    if status ~= "unknown" then statusCache[entry] = status end
    return status
end

local function EntryName(entry)
    local name
    if entry.kind == "mount" then
        local mountID = MountIDOf(entry)
        if mountID and C_MountJournal and C_MountJournal.GetMountInfoByID then name = Ask(C_MountJournal.GetMountInfoByID, mountID) end
    elseif entry.kind == "pet" and entry.speciesID and C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID then
        name = Ask(C_PetJournal.GetPetInfoBySpeciesID, entry.speciesID)
    elseif entry.kind == "achievement" and entry.achievementID and GetAchievementInfo then
        local ok, _, n = pcall(GetAchievementInfo, entry.achievementID)
        name = ok and Plain(n)
    end
    if type(name) == "string" and name ~= "" then return name end
    return entry.name
end

local function EntryIcon(entry)
    if entry.kind == "mount" then
        local mountID = MountIDOf(entry)
        if mountID and C_MountJournal and C_MountJournal.GetMountInfoByID then
            local ok, _, _, icon = pcall(C_MountJournal.GetMountInfoByID, mountID)
            if ok and Plain(icon) then return icon end
        end
    end
    if entry.speciesID and C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID then
        local ok, _, icon = pcall(C_PetJournal.GetPetInfoBySpeciesID, entry.speciesID)
        if ok and Plain(icon) then return icon end
    end
    if entry.itemID and C_Item and C_Item.GetItemIconByID then
        local icon = Ask(C_Item.GetItemIconByID, entry.itemID)
        if icon then return icon end
    end
    if entry.achievementID and GetAchievementInfo then
        local r = { pcall(GetAchievementInfo, entry.achievementID) }
        if r[1] and Plain(r[11]) then return r[11] end
    end
    return entry.icon or FALLBACK_ICON
end

local KIND_LABEL = {
    mount = "Mount", pet = "Pet", toy = "Toy", achievement = "Achievement",
    transmog = "Appearance", housing = "Decor", quest = "Quest", mystery = "Mystery",
}

local function StepCounts(entry)
    local states = StepStates(entry)
    local done = 0
    for _, s in ipairs(states) do if s == DONE then done = done + 1 end end
    return done, #states, states
end

local function Load()
    entries = (OxedHub.IsMainline and OxedHub.SecretsRetail) or OxedHub.SecretsForever or {}
    wipe(byName)
    for _, e in ipairs(entries) do byName[e.name] = e end
end

-- ── Map pins ────────────────────────────────────────────────────────────────

local function PinsOf(step)
    if step.factionWaypoint then
        local p = step.factionWaypoint[Faction()]
        return p and { p } or {}
    end
    if step.waypoints then return step.waypoints end
    if step.waypoint then return { step.waypoint } end
    return {}
end

local function SetPins(step, title)
    local pins = PinsOf(step)
    if #pins == 0 then return end
    local first = pins[1]
    local placed = false
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local can = not C_Map.CanSetUserWaypointOnMap or Ask(C_Map.CanSetUserWaypointOnMap, first.mapID)
        if can then
            local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(first.mapID, first.x, first.y))
            if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
            placed = ok
        end
    end
    local tom = _G.TomTom
    if tom and tom.AddWaypoint then
        for _, p in ipairs(pins) do
            pcall(tom.AddWaypoint, tom, p.mapID, p.x, p.y, { title = title, persistent = false })
        end
        placed = true
    end
    if placed then
        print(PREFIX .. (L["Map pin set: %s (%.1f, %.1f)"]):format(title, first.x * 100, first.y * 100))
    else
        print(PREFIX .. L["This map does not take a pin."])
    end
end

-- ── Alerts ──────────────────────────────────────────────────────────────────

local function Snapshot()
    local snap = {}
    for _, e in ipairs(entries) do
        local _, _, states = StepCounts(e)
        snap[e] = { status = EntryStatus(e), steps = states }
    end
    return snap
end

local function Announce(old, new)
    if not (settings and settings.secretsAlerts) then return end
    for _, e in ipairs(entries) do
        local before, now = old[e], new[e]
        if before and now then
            if now.status == "collected" and before.status ~= "collected" then
                print(PREFIX .. "|cff40ff40" .. (L["Collected: %s"]):format(EntryName(e)) .. "|r")
                local sound = settings.secretsSound
                if sound and sound ~= "None" and sound ~= "" and OxedHub.ModuleAPI then
                    OxedHub.ModuleAPI:PlaySound(sound)
                end
            elseif now.status ~= "collected" then
                local steps = StepsOf(e) or {}
                for i, state in ipairs(now.steps) do
                    if state == DONE and before.steps[i] ~= DONE and steps[i] then
                        print(PREFIX .. (L["%s: step done - %s"]):format(EntryName(e), steps[i].label))
                    end
                end
            end
        end
    end
end

local RefreshWindow   -- forward

local function Pass()
    pending = false
    if not running then return end
    if InCombatLockdown() then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    wipe(statusCache)
    local snap = Snapshot()
    if lastSnapshot then Announce(lastSnapshot, snap) end
    lastSnapshot = snap
    if window and window:IsShown() then RefreshWindow() end
end

local function QueuePass(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay or 1.5, Pass)
end

events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        QueuePass(0.5)
    else
        QueuePass()
    end
end)

local EVENTS = {
    "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "BAG_UPDATE_DELAYED",
    "NEW_MOUNT_ADDED", "NEW_PET_ADDED", "NEW_TOY_ADDED", "ACHIEVEMENT_EARNED",
    "CRITERIA_UPDATE", "UPDATE_FACTION", "TRANSMOG_COLLECTION_UPDATED",
}

-- ── The window ──────────────────────────────────────────────────────────────

local W, H = 860, 540
local LIST_W, ROW_H, STEP_H = 300, 26, 22
local rows, stepRows = {}, {}
local filtered = {}

local STATUS_COLOUR = {
    collected = { 0.25, 1, 0.25 },
    missing   = { 0.85, 0.85, 0.85 },
    unknown   = { 1, 0.82, 0 },
}
local STATE_ICON = {
    [DONE]    = "Interface\\RaidFrame\\ReadyCheck-Ready",
    [READY]   = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    [MISSING] = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}

local STATUS_CHOICES = { "all", "missing", "collected" }
local STATUS_TEXT = { all = "Show: all", missing = "Show: missing", collected = "Show: collected" }
local KIND_CHOICES = { "all", "mount", "pet", "toy", "achievement", "transmog", "housing", "quest", "mystery" }

local function NextOf(list, value)
    for i, v in ipairs(list) do
        if v == value then return list[i % #list + 1] end
    end
    return list[1]
end

local function Filter()
    wipe(filtered)
    local needle = searchText:lower()
    for _, e in ipairs(entries) do
        local status = EntryStatus(e)
        local okStatus = filterStatus == "all"
            or (filterStatus == "collected" and status == "collected")
            or (filterStatus == "missing" and status ~= "collected")
        local okKind = filterKind == "all" or e.kind == filterKind
        local okText = needle == "" or e.name:lower():find(needle, 1, true)
            or EntryName(e):lower():find(needle, 1, true)
        if okStatus and okKind and okText then filtered[#filtered + 1] = e end
    end
    table.sort(filtered, function(a, b)
        local ca, cb = EntryStatus(a) == "collected", EntryStatus(b) == "collected"
        if ca ~= cb then return cb end      -- missing first
        return EntryName(a) < EntryName(b)
    end)
end

local function MakeRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 4, ROW_H - 4)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r, "RIGHT", -46, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.count = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.count:SetPoint("RIGHT", -6, 0)
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(1, 0.82, 0, 0.15)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)
    r:SetScript("OnClick", function(self)
        selected = self.entry
        RefreshWindow()
    end)
    return r
end

local function StepTooltip(row)
    local step = row.step
    if not step then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(step.label, 1, 0.82, 0, true)
    if step.note then GameTooltip:AddLine(step.note, 1, 1, 1, true) end
    local subs = Substeps(step)
    if subs then
        GameTooltip:AddLine(" ")
        for _, sub in ipairs(subs) do
            local ok = (sub.questID and QuestDone(sub.questID)) or (sub.itemID and ItemCount(sub.itemID) >= (sub.count or 1))
            GameTooltip:AddLine((ok and "|cff40ff40" or "|cffaaaaaa") .. "- " .. (sub.label or "?") .. "|r", 1, 1, 1, true)
        end
    end
    if #PinsOf(step) > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: set a map pin."], 0.4, 0.73, 1)
    end
    GameTooltip:Show()
end

local function MakeStepRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(STEP_H)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(14, 14)
    r.mark:SetPoint("TOPLEFT", 2, -3)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("TOPLEFT", r.mark, "TOPRIGHT", 6, 1)
    r.text:SetPoint("RIGHT", r, "RIGHT", -24, 0)
    r.text:SetJustifyH("LEFT")
    r.pin = r:CreateTexture(nil, "OVERLAY")
    r.pin:SetSize(14, 14)
    r.pin:SetPoint("TOPRIGHT", -4, -3)
    r.pin:SetTexture("Interface\\Minimap\\Tracking\\None")
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    r:SetScript("OnEnter", StepTooltip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self)
        if self.step then SetPins(self.step, self.step.label) end
    end)
    return r
end

local function ShowLinkBox(url)
    if not window.linkBox then
        local f = CreateFrame("Frame", nil, window, "BackdropTemplate")
        f:SetSize(460, 60)
        f:SetPoint("BOTTOM", window, "BOTTOM", 0, 50)
        f:SetFrameLevel(window:GetFrameLevel() + 20)
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
        local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hint:SetPoint("TOP", 0, -8)
        hint:SetText(L["Ctrl+C to copy, Escape to close."])
        local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        box:SetAutoFocus(false)
        box:SetSize(420, 20)
        box:SetPoint("BOTTOM", 0, 10)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() f:Hide() end)
        box:SetScript("OnEditFocusLost", function() f:Hide() end)
        f.box = box
        window.linkBox = f
    end
    local f = window.linkBox
    f.box:SetText(url)
    f:Show()
    f.box:SetFocus()
    f.box:HighlightText()
end

local function Button(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function BuildWindow()
    if window then return end
    local f = CreateFrame("Frame", "OxedHubSecrets", UIParent, "BackdropTemplate")
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.04, 0.04, 0.05, 0.96)
    f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    f:Hide()
    tinsert(UISpecialFrames, "OxedHubSecrets")

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText(L["Secrets"])
    f.total = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.total:SetPoint("LEFT", title, "RIGHT", 12, 0)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() f:Hide() end)

    -- Filters along the top.
    f.statusBtn = Button(f, 130, "", function()
        filterStatus = NextOf(STATUS_CHOICES, filterStatus)
        RefreshWindow()
    end)
    f.statusBtn:SetPoint("TOPLEFT", 16, -40)
    f.kindBtn = Button(f, 130, "", function()
        filterKind = NextOf(KIND_CHOICES, filterKind)
        RefreshWindow()
    end)
    f.kindBtn:SetPoint("LEFT", f.statusBtn, "RIGHT", 6, 0)

    local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    search:SetAutoFocus(false)
    search:SetSize(160, 20)
    search:SetPoint("LEFT", f.kindBtn, "RIGHT", 14, 0)
    search:SetScript("OnTextChanged", function(self)
        local t = self:GetText()
        searchText = (type(t) == "string") and t or ""
        RefreshWindow()
    end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local searchHint = search:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    searchHint:SetPoint("LEFT", 2, 0)
    searchHint:SetText(L["Search"])
    search:HookScript("OnTextChanged", function(self) searchHint:SetShown(self:GetText() == "") end)

    -- The list on the left.
    local listScroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 12, -72)
    listScroll:SetSize(LIST_W, H - 90)
    local list = CreateFrame("Frame", nil, listScroll)
    list:SetSize(LIST_W, 10)
    listScroll:SetScrollChild(list)
    f.list = list

    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(0.4, 0.4, 0.4, 0.6)
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", listScroll, "TOPRIGHT", 26, 0)
    divider:SetPoint("BOTTOMLEFT", listScroll, "BOTTOMRIGHT", 26, 0)

    -- The details on the right.
    local d = CreateFrame("Frame", nil, f)
    d:SetPoint("TOPLEFT", listScroll, "TOPRIGHT", 36, 0)
    d:SetPoint("BOTTOMRIGHT", -16, 14)
    f.detail = d
    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(44, 44)
    d.icon:SetPoint("TOPLEFT")
    d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    d.name = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 10, -2)
    d.name:SetPoint("RIGHT", d, "RIGHT", 0, 0)
    d.name:SetJustifyH("LEFT")
    d.sub = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
    d.source = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.source:SetPoint("TOPLEFT", d.icon, "BOTTOMLEFT", 0, -10)
    d.source:SetPoint("RIGHT", d, "RIGHT", 0, 0)
    d.source:SetJustifyH("LEFT")
    d.source:SetTextColor(0.8, 0.8, 0.8)
    d.guide = Button(d, 110, L["Guide link"], function()
        if selected and selected.guideURL then ShowLinkBox(selected.guideURL) end
    end)
    d.guide:SetPoint("TOPRIGHT", d, "TOPRIGHT", 0, -20)

    local stepScroll = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    stepScroll:SetPoint("TOPLEFT", d.source, "BOTTOMLEFT", 0, -10)
    stepScroll:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -24, 0)
    local steps = CreateFrame("Frame", nil, stepScroll)
    steps:SetSize(W - LIST_W - 110, 10)
    stepScroll:SetScrollChild(steps)
    d.steps = steps
    d.stepScroll = stepScroll

    f:SetScript("OnShow", function() wipe(statusCache) RefreshWindow() end)
    if settings and settings.secretsStartMissing then filterStatus = "missing" end
    window = f
end

local function FillDetail()
    local d = window.detail
    local e = selected
    for _, r in ipairs(stepRows) do r:Hide() r.step = nil end
    if not e then
        d.icon:SetTexture(nil)
        d.name:SetText(L["Pick a secret on the left."])
        d.sub:SetText("")
        d.source:SetText("")
        d.guide:Hide()
        return
    end
    local status = EntryStatus(e)
    local c = STATUS_COLOUR[status]
    d.icon:SetTexture(EntryIcon(e))
    d.name:SetText(EntryName(e))
    local statusText = (status == "collected" and L["Collected"]) or (status == "missing" and L["Not collected"]) or L["Cannot tell yet"]
    d.sub:SetText(("%s  -  |cff%02x%02x%02x%s|r"):format(L[KIND_LABEL[e.kind] or "Secret"],
        math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), statusText))

    local lines = {}
    if e.source then lines[#lines + 1] = e.source end
    if e.requires then
        lines[#lines + 1] = "|cffffd100" .. L["Needs first:"] .. "|r " .. table.concat(e.requires, ", ")
    end
    if e.requiredFor then
        lines[#lines + 1] = "|cffffd100" .. L["Needed for:"] .. "|r " .. table.concat(e.requiredFor, ", ")
    end
    if e.partOf then lines[#lines + 1] = "|cffffd100" .. L["Part of:"] .. "|r " .. e.partOf end
    d.source:SetText(table.concat(lines, "\n"))
    d.guide:SetShown(e.guideURL ~= nil)

    local steps = StepsOf(e) or {}
    local _, _, states = StepCounts(e)
    local width = d.stepScroll:GetWidth()
    if not width or width < 50 then width = W - LIST_W - 110 end
    d.steps:SetWidth(width)
    local y = 0
    for i, step in ipairs(steps) do
        local r = stepRows[i]
        if not r then
            r = MakeStepRow(d.steps, i)
            stepRows[i] = r
        end
        r.step = step
        local state = (status == "collected") and DONE or states[i] or MISSING
        r.mark:SetTexture(STATE_ICON[state])
        local text = step.label or "?"
        if Substeps(step) then
            local done, total = SubstepProgress(step)
            text = text .. ("  |cffaaaaaa(%d/%d)|r"):format(done, total)
        elseif (step.count or 1) > 1 and (step.itemID or step.itemIDs) then
            text = text .. ("  |cffaaaaaa(%d/%d)|r"):format(math.min(StepItems(step), step.count), step.count)
        end
        r.text:SetText(text)
        if state == DONE then r.text:SetTextColor(0.55, 0.85, 0.55) else r.text:SetTextColor(1, 1, 1) end
        r.pin:SetShown(#PinsOf(step) > 0)
        r:SetWidth(width)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", d.steps, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", d.steps, "TOPRIGHT", 0, -y)
        local h = math.max(STEP_H, math.ceil(r.text:GetStringHeight() or 0) + 8)
        r:SetHeight(h)
        r:Show()
        y = y + h + 2
    end
    d.steps:SetHeight(math.max(10, y))
end

RefreshWindow = function()
    if not window then return end
    Filter()
    local collected = 0
    for _, e in ipairs(entries) do
        if EntryStatus(e) == "collected" then collected = collected + 1 end
    end
    window.total:SetText((L["%d of %d collected"]):format(collected, #entries))
    window.statusBtn:SetText(L[STATUS_TEXT[filterStatus]])
    window.kindBtn:SetText(filterKind == "all" and L["Every kind"] or L[KIND_LABEL[filterKind]])

    for i, e in ipairs(filtered) do
        local r = rows[i]
        if not r then
            r = MakeRow(window.list, i)
            rows[i] = r
        end
        r.entry = e
        r.icon:SetTexture(EntryIcon(e))
        r.name:SetText(EntryName(e))
        local c = STATUS_COLOUR[EntryStatus(e)]
        r.name:SetTextColor(c[1], c[2], c[3])
        local done, total = StepCounts(e)
        if EntryStatus(e) == "collected" then
            r.count:SetText("|cff40ff40" .. L["Done"] .. "|r")
        elseif total > 0 then
            r.count:SetText(done .. "/" .. total)
        else
            r.count:SetText("")
        end
        r.sel:SetShown(e == selected)
        r:Show()
    end
    for i = #filtered + 1, #rows do rows[i]:Hide() rows[i].entry = nil end
    window.list:SetHeight(math.max(10, #filtered * ROW_H))
    if selected == nil and filtered[1] then selected = filtered[1] end
    FillDetail()
end

-- ── Public ──────────────────────────────────────────────────────────────────

function Secrets:Toggle()
    if not running then
        print(PREFIX .. L["Switch on Secrets in Quality of Life's options first."])
        return
    end
    BuildWindow()
    if window:IsShown() then window:Hide() else window:Show() end
end

function Secrets:Start(cfg)
    settings = cfg
    if type(settings.secretsChain) ~= "table" then settings.secretsChain = {} end
    if running then return end
    running = true
    Load()
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    lastSnapshot = nil
    -- The first pass is quiet: it only sets the picture to compare against.
    -- Late, so the journals have loaded.
    C_Timer.After(5, function() if running then QueuePass(0) end end)
end

function Secrets:Stop()
    running = false
    events:UnregisterAllEvents()
    lastSnapshot = nil
    if window then window:Hide() end
end

function Secrets:Count()
    wipe(statusCache)
    local collected = 0
    for _, e in ipairs(entries) do
        if EntryStatus(e) == "collected" then collected = collected + 1 end
    end
    return collected, #entries
end
