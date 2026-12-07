-- ============================================================================
-- Quest Focus Hotkeys (built-in OxedHub module)
-- Keys that move the focused quest (the one the map arrow points to) through
-- the quests in your tracker: next, previous, the closest one, or none.
-- Bind them in Key Bindings, Oxed Hub.
--
-- ⚠ Notes for whoever edits this next:
--   * Focusing goes through OxedHub:TrackQuest (Core\MapPins.lua), never
--     C_SuperTrack directly: in combat the map refresh it causes is blocked,
--     so the request waits for the fight to end.
--   * BINDING_NAME_* are set at file scope, so the keys keep their names
--     while the module is off.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local PREFIX = "|cff00ff00OxedHub:|r "

BINDING_NAME_OXEDHUB_QUESTFOCUS_NEXT = "Focus next tracked quest"
BINDING_NAME_OXEDHUB_QUESTFOCUS_PREV = "Focus previous tracked quest"
BINDING_NAME_OXEDHUB_QUESTFOCUS_CLOSEST = "Focus closest tracked quest"
BINDING_NAME_OXEDHUB_QUESTFOCUS_CLEAR = "Clear quest focus"

local DEFAULTS = {
    enabled     = false,   -- off until the player switches it on
    worldQuests = true,    -- tracked world quests are in the cycle too
    announce    = true,    -- the quest's name in the middle of the screen
    sound       = true,    -- a soft click on each change
}

local settings
local optionsWindow

-- ── The tracked quests ──────────────────────────────────────────────────────

local function TrackedQuests()
    local list, seen = {}, {}
    local log = C_QuestLog
    if not log then return list end
    local function Add(id)
        if type(id) == "number" and id > 0 and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    if log.GetNumQuestWatches and log.GetQuestIDForQuestWatchIndex then
        for i = 1, log.GetNumQuestWatches() or 0 do Add(log.GetQuestIDForQuestWatchIndex(i)) end
    end
    if settings.worldQuests and log.GetNumWorldQuestWatches and log.GetQuestIDForWorldQuestWatchIndex then
        for i = 1, log.GetNumWorldQuestWatches() or 0 do Add(log.GetQuestIDForWorldQuestWatchIndex(i)) end
    end
    return list
end

local function Current()
    local id = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    return type(id) == "number" and id or 0
end

local function Title(id)
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    return type(title) == "string" and title ~= "" and title or ("#" .. tostring(id))
end

local function Say(text)
    if settings.announce and UIErrorsFrame then
        UIErrorsFrame:AddMessage(text, 1, 0.82, 0, 1)
    end
end

local function Focus(id)
    local ranNow = OxedHub:TrackQuest(id)
    if settings.sound and PlaySound and SOUNDKIT then
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    end
    local text = id == 0 and L["Quest focus cleared"] or Title(id)
    if not ranNow and InCombatLockdown() then text = text .. " " .. L["(after combat)"] end
    Say(text)
end

-- ── The keys ────────────────────────────────────────────────────────────────

local function Ready()
    if not settings then return false end
    if not settings.enabled then
        print(PREFIX .. L["Switch on Quest Focus Hotkeys in Modules to use this key."])
        return false
    end
    if not (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then
        print(PREFIX .. L["Quest focus is not available on this client."])
        return false
    end
    return true
end

local function Step(direction)
    if not Ready() then return end
    local list = TrackedQuests()
    if #list == 0 then
        Say(L["No tracked quests"])
        return
    end
    local current, position = Current(), nil
    for i, id in ipairs(list) do
        if id == current then position = i break end
    end
    local nextIndex
    if not position then
        nextIndex = direction > 0 and 1 or #list
    else
        nextIndex = ((position - 1 + direction) % #list) + 1
    end
    Focus(list[nextIndex])
end

local function Closest()
    if not Ready() then return end
    local list = TrackedQuests()
    local best, bestDistance
    local distanceOf = C_QuestLog and C_QuestLog.GetDistanceSqToQuest
    for _, id in ipairs(list) do
        local distance, onContinent = nil, nil
        if distanceOf then distance, onContinent = distanceOf(id) end
        if type(distance) == "number" and onContinent ~= false and (not bestDistance or distance < bestDistance) then
            best, bestDistance = id, distance
        end
    end
    if best then
        Focus(best)
    else
        Say(#list == 0 and L["No tracked quests"] or L["No tracked quest nearby"])
    end
end

function OxedHub_QuestFocusNext() Step(1) end
function OxedHub_QuestFocusPrev() Step(-1) end
function OxedHub_QuestFocusClosest() Closest() end
function OxedHub_QuestFocusClear()
    if Ready() then Focus(0) end
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        optionsWindow = API:CreateOptionsWindow("Quest Focus Hotkeys", 420, 240)
        optionsWindow:AddCheckbox(settings, "worldQuests", "Include tracked world quests")
        optionsWindow:AddCheckbox(settings, "announce", "Show the quest's name on screen")
        optionsWindow:AddCheckbox(settings, "sound", "Click on each change")
        optionsWindow:AddNote("Bind the keys in the game's Key Bindings, under Oxed Hub: next, previous, closest and clear.")
    end
    optionsWindow:Show()
end

-- ── Login ───────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.questfocus
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.questfocus = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "questfocus",
        name     = "Quest Focus Hotkeys",
        version  = "1.0.0",
        author   = "Oxed",
        category = "quests",
        client   = "midnight",
        added    = 20261207,
        updated  = 20261207,
        keywords = { "quest", "focus", "track", "tracker", "arrow", "key", "binding", "hotkey", "supertrack" },
        desc     = "Keys to step the focused quest through your tracker, or jump to the closest one.",
        icon     = "Interface\\Icons\\INV_Misc_Map02",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        -- The keys only act while the module is on; nothing else runs.
        OnEnable = function(_, cfg) settings = cfg end,
        OnDisable = function() end,
    })
end)
