-- ============================================================================
-- Quality of Life: Friends List (part of the Quality of Life module)
-- More to read on each row of the game's friends list:
--
--   * a character's name in the colour of its class;
--   * a Battle.net friend's character level;
--   * the realm after the zone, when it is not yours;
--   * the faction's icon after the name, if wanted.
--
-- Settings live in OxedHubDB.modules.qualityoflife (the fd* keys in DEFAULTS
-- in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop.
--
-- ⚠ Notes for whoever edits this next:
--   * The game draws a row in FriendsFrame_UpdateFriendButton(button). That
--     global is hooked, and what the game wrote is kept per row (`originals`),
--     so switching off or changing an option repaints from it. Never call
--     FriendsList_Update from here: the rows hold invite and summon buttons,
--     and a list rebuilt by addon code would taint them.
--   * Only the parts of the game's text that are recognised are changed. A
--     text that looks different (another build, a mask on names) is left be.
--   * An account name is a |K...|k code: it can be joined to other text, not
--     read. Names, zones and texts can be secret: Plain() makes those nil.
--   * A friend in another game or another WoW version has a line of the game's
--     own on the second row; the realm is added only to a plain zone name.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local Friends = {}
OxedHub.QoLFriends = Friends

local settings
local running = false
local hooked = false
local events = CreateFrame("Frame")
-- row -> { name, info } as the game wrote them
local originals = setmetatable({}, { __mode = "k" })

local FACTION_ICONS = {
    Horde    = " |TInterface\\FriendsFrame\\PlusManz-Horde:14:14|t",
    Alliance = " |TInterface\\FriendsFrame\\PlusManz-Alliance:14:14|t",
}

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function PlainText(v)
    v = Plain(v)
    return type(v) == "string" and v ~= "" and v or nil
end

-- The friends list names a class in the player's language; colours are kept by
-- its file name.
local classFiles
local function ClassColour(className)
    className = PlainText(className)
    if not className then return nil end
    if not classFiles then
        classFiles = {}
        for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
            for file, name in pairs(names) do classFiles[name] = file end
        end
    end
    local file = classFiles[className]
    local colour = file and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[file])
        or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[file]))
    if not colour then return nil end
    if type(colour.colorStr) == "string" then return "|c" .. colour.colorStr end
    local function Byte(part) return math.floor(part * 255 + 0.5) end
    return ("|cff%02x%02x%02x"):format(Byte(colour.r), Byte(colour.g), Byte(colour.b))
end

-- ── One row ─────────────────────────────────────────────────────────────────

-- "Name, Level 80 Mage": the name takes the colour, the rest stays.
local function WoWFriendName(text, info)
    local name = PlainText(info.name)
    local colour = settings.fdClassColour and ClassColour(info.className)
    if not (name and colour) or text:sub(1, #name) ~= name then return nil end
    return colour .. name .. "|r" .. text:sub(#name + 1)
end

-- "Account |c...(Character)|r": the part in brackets takes the colour, then
-- the level and the faction.
local function BNetFriendName(text, game)
    local before, code, character = text:match("^(.*)(|c%x%x%x%x%x%x%x%x)(%(.*%))|r$")
    if not before then
        before, code, character = text:match("^(.*)(|cn[^:]+:)(%(.*%))|r$")
    end
    if not before then return nil end

    local out = before .. ((settings.fdClassColour and ClassColour(game.className)) or code) .. character .. "|r"
    local level = tonumber(Plain(game.characterLevel))
    if settings.fdLevel and level and level > 0 then
        out = out .. " |cff9d9d9d" .. level .. "|r"
    end
    local faction = settings.fdFaction and PlainText(game.factionName)
    if faction and FACTION_ICONS[faction] then out = out .. FACTION_ICONS[faction] end
    return out
end

-- "Zone" becomes "Zone - Realm" for a character on another realm.
local function WithRealm(text, game)
    if not settings.fdRealm then return nil end
    local zone = PlainText(game.areaName)
    local realm = PlainText(game.realmDisplayName) or PlainText(game.realmName)
    if not (zone and realm) or realm == Plain(GetRealmName()) then return nil end
    if not text:find(zone, 1, true) or text:find(realm, 1, true) then return nil end
    return text .. " - " .. realm
end

local function Paint(button)
    local kept = originals[button]
    if not (kept and button.name and button.info) then return end
    local name, info = kept.name, kept.info

    if running and settings.fdEnabled then
        local nameText, infoText = PlainText(name), PlainText(info)
        local id = Plain(button.id)
        if id and button.buttonType == FRIENDS_BUTTON_TYPE_WOW then
            local friend = C_FriendList.GetFriendInfoByIndex(id)
            if type(friend) == "table" and Plain(friend.connected) and nameText then
                name = WoWFriendName(nameText, friend) or name
            end
        elseif id and button.buttonType == FRIENDS_BUTTON_TYPE_BNET then
            local account = C_BattleNet.GetFriendAccountInfo(id)
            local game = type(account) == "table" and account.gameAccountInfo
            if game and Plain(game.isOnline) and Plain(game.clientProgram) == BNET_CLIENT_WOW then
                name = nameText and BNetFriendName(nameText, game) or name
                info = infoText and WithRealm(infoText, game) or info
            end
        end
    end

    button.name:SetText(name)
    button.info:SetText(info)
    -- The favourite's star sits at the end of the name.
    local star = button.Favorite
    if star and star:IsShown() then
        local width = Plain(button.name:GetStringWidth())
        if width then
            star:ClearAllPoints()
            star:SetPoint("TOPLEFT", button.name, "TOPLEFT", width, 0)
        end
    end
end

-- After the game has drawn a row. Kept even while the option is off, so that
-- ticking it repaints an open list.
local function OnRowDrawn(button)
    if not running then return end
    if not (button and button.name and button.info) then return end
    if button.buttonType ~= FRIENDS_BUTTON_TYPE_WOW and button.buttonType ~= FRIENDS_BUTTON_TYPE_BNET then return end
    local kept = originals[button]
    if not kept then
        kept = {}
        originals[button] = kept
    end
    kept.name, kept.info = button.name:GetText(), button.info:GetText()
    if settings.fdEnabled then pcall(Paint, button) end
end

local function RepaintAll()
    local box = FriendsListFrame and FriendsListFrame.ScrollBox
    if not (box and box.ForEachFrame) then return end
    pcall(box.ForEachFrame, box, function(button)
        if originals[button] then pcall(Paint, button) end
    end)
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Hook()
    if hooked then return true end
    if type(FriendsFrame_UpdateFriendButton) ~= "function" then return false end
    hooked = true
    hooksecurefunc("FriendsFrame_UpdateFriendButton", OnRowDrawn)
    return true
end

events:SetScript("OnEvent", function(self)
    if Hook() then self:UnregisterAllEvents() end
end)

function Friends:Start(config)
    settings = config
    running = true
    -- The friends window may come later than we do.
    if not Hook() then events:RegisterEvent("ADDON_LOADED") end
    RepaintAll()
end

function Friends:Stop()
    if not running then return end
    running = false
    events:UnregisterAllEvents()
    RepaintAll()
    wipe(originals)
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Friends List tab of Quality of Life's window.

function Friends:Build(left, right, config)
    settings = settings or config

    left:Heading("Friends list")
    left:AddCheckbox(settings, "fdEnabled", "Add more to the friends list",
        "The rows of the game's own friends list. Nothing below shows without this.", RepaintAll)
    left:AddCheckbox(settings, "fdClassColour", "Character names in their class colour", nil, RepaintAll)
    left:AddCheckbox(settings, "fdLevel", "Level of a Battle.net friend's character", nil, RepaintAll)

    right:Heading("Where they are")
    right:AddCheckbox(settings, "fdRealm", "Realm after the zone, when it is not yours", nil, RepaintAll)
    right:AddCheckbox(settings, "fdFaction", "Faction icon after a Battle.net friend's character", nil, RepaintAll)
    right:AddNote("Offline friends and friends in other games stay as the game shows them.")
end
