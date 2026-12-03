-- MapPins.lua
-- The one way OxedHub places map pins, tracks quests and opens the world map.
--
-- Setting the user waypoint, super-tracking or opening / moving the world map
-- from addon code makes the map refresh its pins at once, inside OxedHub's
-- call. Each new pin runs SetPassThroughButtons, which is protected in combat,
-- so in a fight the game reports OxedHub for an ADDON_ACTION_BLOCKED
-- (QuestDataProvider -> AcquirePin -> CheckMouseButtonPassthrough).
--
-- So in combat nothing is done: the request is kept (a newer one of the same
-- kind replaces it) and carried out when the fight ends, with one chat line
-- saying so. Out of combat it happens straight away.

local addonName, OxedHub = ...

local PREFIX = "|cff00ccffOxedHub:|r "

local pending = {}   -- ordered list of { kind = "pin" | "track" | "map" | "clear", fn = function }
local told = false

local events = CreateFrame("Frame")

local function RunPending()
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local list = pending
    pending = {}
    told = false
    for _, entry in ipairs(list) do pcall(entry.fn) end
end

events:SetScript("OnEvent", function()
    if InCombatLockdown() then return end
    RunPending()
end)

-- Returns true when fn ran now, false when it waits for the end of combat.
local function RunOrQueue(kind, fn)
    if not InCombatLockdown() then
        return pcall(fn) and true or false, true
    end
    -- A pin and a cleared pin are the same slot: the later one wins.
    local slot = (kind == "clear") and "pin" or kind
    for i = #pending, 1, -1 do
        local k = pending[i].kind
        if ((k == "clear") and "pin" or k) == slot then table.remove(pending, i) end
    end
    pending[#pending + 1] = { kind = kind, fn = fn }
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    if not told then
        told = true
        print(PREFIX .. OxedHub.T("In combat: the map pin and the map wait until the fight ends."))
    end
    return false, false
end

-- True while a request made in combat is still waiting.
function OxedHub:MapWaiting()
    return #pending > 0
end

-- Puts the game's own map pin at x, y (0..1) on mapID and tracks it.
-- Returns "placed", "later" (in combat, done when it ends) or nil (this map
-- takes no pin).
function OxedHub:SetMapPin(mapID, x, y)
    if not (mapID and x and y and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
        return nil
    end
    if C_Map.CanSetUserWaypointOnMap then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
        if ok and can == false then return nil end
    end
    local placed
    local ranNow = select(2, RunOrQueue("pin", function()
        placed = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(mapID, x, y))
        if placed and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
    end))
    if not ranNow then return "later" end
    return placed and "placed" or nil
end

function OxedHub:ClearMapPin()
    if not (C_Map and C_Map.ClearUserWaypoint) then return end
    RunOrQueue("clear", function() C_Map.ClearUserWaypoint() end)
end

-- Super-tracks a quest. Returns true if done now, false if it waits.
function OxedHub:TrackQuest(questID)
    if not (questID and C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then return false end
    local ranNow = select(2, RunOrQueue("track", function()
        C_SuperTrack.SetSuperTrackedQuestID(questID)
    end))
    return ranNow
end

-- Opens the world map on mapID (or just opens it, without one).
function OxedHub:ShowWorldMap(mapID)
    RunOrQueue("map", function()
        local map = WorldMapFrame
        if mapID and OpenWorldMap then
            OpenWorldMap(mapID)
        elseif map and not map:IsShown() and ToggleWorldMap then
            ToggleWorldMap()
        end
        if mapID and map and map.SetMapID and map:IsShown() and map.GetMapID and map:GetMapID() ~= mapID then
            map:SetMapID(mapID)
        end
    end)
end
