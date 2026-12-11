-- ============================================================================
-- Target Marker: icons on nameplates (part of the Target Marker module)
-- A small icon above other units' nameplates, so a crowd reads at a glance:
--
--   * players: their class, or their role (tank, healer, damage) while they
--     are in your group;
--   * your Battle.net and character friends and your guild get an icon of
--     their own;
--   * pets (yours and other players') if wanted.
--
-- Optionally a ring in the unit's class colour behind the icon, a round or
-- square cut, and only in battlegrounds and arenas.
--
-- Settings live in OxedHubDB.modules.targetmarker (the pi* keys in DEFAULTS in
-- TargetMarker.lua). TargetMarker.lua calls Start / Stop / ShowOptions; the
-- icons work with the target marker itself switched off.
--
-- ⚠ Notes for whoever edits this next:
--   * The icon is textures made on the plate itself, never a frame of ours
--     anchored to it. Plates are reused for other units, so every plate keeps
--     its pieces in plate.oxedPlateIcon and each NAME_PLATE_UNIT_ADDED
--     repaints them. A forbidden plate (friendly plates in dungeons and raids)
--     is left alone: touching one is an error.
--   * UnitIsPlayer, UnitClass, UnitIsFriend, UnitName... come back secret on
--     enemy plates in a fight. Every read goes through Known / Plain; a unit
--     whose class cannot be read gets no icon rather than a wrong one.
--   * Work arrives in bursts (a city fills forty plates at once), so it is
--     queued and done on the next frame, after other nameplate addons.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Icons = {}
OxedHub.TargetMarkerPlateIcons = Icons

local CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local SQUARE = "Interface\\Buttons\\WHITE8X8"
local CLASS_FILE = "Interface\\TargetingFrame\\UI-Classes-Circles"
local ROLE_FILE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local FRIEND_ICON = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon"
local BNET_ICON = "Interface\\FriendsFrame\\Battlenet-Battleneticon"
local GUILD_ICON = "Interface\\Icons\\INV_Shirt_GuildTabard_01"
local PET_ICON = "Interface\\Icons\\Ability_Hunter_BeastCall"
local ROLE_ATLAS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }

local settings
local running = false
local events = CreateFrame("Frame")
local pending = {}        -- unit token -> true (added) / false (removed)
local everything = false  -- one pass over every plate supersedes pending
local queued = false
local bnFriends, bnValid = {}, false
local optionsWindow

-- ── Small helpers ───────────────────────────────────────────────────────────

local function IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

-- true / false, or nil when the call failed or the answer is secret.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecret(v) then return nil end
    return v and true or false
end

local function AtlasExists(name)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
    local ok, info = pcall(C_Texture.GetAtlasInfo, name)
    return ok and info ~= nil
end

local function InPvP()
    local ok, inside, kind = pcall(IsInInstance)
    if not ok then return false end
    return Plain(inside) == true and (kind == "pvp" or kind == "arena")
end

local function InMyGroup(unit)
    return Known(UnitInParty, unit) == true or Known(UnitInRaid, unit) == true
end

local function RebuildBNFriends()
    wipe(bnFriends)
    bnValid = true
    if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then return end
    local okCount, count = pcall(BNGetNumFriends)
    if not okCount or type(count) ~= "number" then return end
    for i = 1, count do
        local ok, info = pcall(C_BattleNet.GetFriendAccountInfo, i)
        local game = ok and type(info) == "table" and info.gameAccountInfo
        if game and game.isOnline and game.clientProgram == BNET_CLIENT_WOW and game.characterName then
            local realm = game.realmName
            if not realm or realm == "" then realm = GetNormalizedRealmName and GetNormalizedRealmName() or "" end
            bnFriends[game.characterName .. "-" .. realm:gsub("%s", "")] = true
        end
    end
end

-- "bnet", "friend", "guild" or nil.
local function Relation(unit)
    local okName, name, realm = pcall(UnitName, unit)
    name, realm = okName and Plain(name), okName and Plain(realm)
    if type(name) ~= "string" then return nil end
    if not bnValid then RebuildBNFriends() end
    local myRealm = GetNormalizedRealmName and GetNormalizedRealmName() or ""
    local full = name .. "-" .. ((realm and realm ~= "") and realm:gsub("%s", "") or myRealm)
    if bnFriends[full] then return "bnet" end
    if C_FriendList and C_FriendList.IsFriend then
        local okGuid, guid = pcall(UnitGUID, unit)
        guid = okGuid and Plain(guid)
        if guid and Known(C_FriendList.IsFriend, guid) then return "friend" end
    end
    if Known(UnitIsInMyGuild, unit) then return "guild" end
    return nil
end

-- ── What a unit gets ────────────────────────────────────────────────────────
-- Returns { atlas or file, coords, colour (class r g b or nil) } or nil.

local function ClassColour(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return { c.r, c.g, c.b } end
    return nil
end

local function ClassIcon(class)
    local atlas = "classicon-" .. class:lower()
    if AtlasExists(atlas) then return { atlas = atlas } end
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if coords then return { file = CLASS_FILE, coords = coords } end
    return nil
end

local function RoleIcon(role)
    if ROLE_ATLAS[role] and AtlasExists(ROLE_ATLAS[role]) then return { atlas = ROLE_ATLAS[role] } end
    if GetTexCoordsForRoleSmallCircle then
        local ok, l, r, t, b = pcall(GetTexCoordsForRoleSmallCircle, role)
        if ok and l then return { file = ROLE_FILE, coords = { l, r, t, b } } end
    end
    return nil
end

local function Choose(unit)
    if Known(UnitIsUnit, unit, "player") ~= false then return nil end
    if settings.piPvPOnly and not InPvP() then return nil end

    local isPlayer = Known(UnitIsPlayer, unit)
    if isPlayer == nil then return nil end
    if not isPlayer then
        if not settings.piPets then return nil end
        local mine = Known(UnitIsUnit, unit, "pet") == true
        local theirs = Known(UnitIsOtherPlayersPet, unit) == true
        if not (mine or theirs) then return nil end
        return { file = PET_ICON, small = true }
    end

    local friendly = Known(UnitIsFriend, "player", unit)
    local grouped = InMyGroup(unit)
    if grouped then friendly = true end
    if friendly == nil then return nil end
    if friendly and not settings.piFriendly then return nil end
    if not friendly and not settings.piEnemies then return nil end

    local okClass, _, class = pcall(UnitClass, unit)
    class = okClass and Plain(class) or nil
    local colour = type(class) == "string" and ClassColour(class) or nil

    if friendly and settings.piRelations then
        local rel = Relation(unit)
        if rel == "bnet" then return { file = BNET_ICON, colour = colour } end
        if rel == "friend" then return { file = FRIEND_ICON, colour = colour } end
        if rel == "guild" then return { file = GUILD_ICON, colour = colour } end
    end

    if grouped and settings.piRoles then
        local okRole, role = pcall(UnitGroupRolesAssigned, unit)
        role = okRole and Plain(role)
        local icon = role and role ~= "NONE" and RoleIcon(role)
        if icon then icon.colour = colour return icon end
    end

    if type(class) ~= "string" then return nil end
    local icon = ClassIcon(class)
    if icon then icon.colour = colour end
    return icon
end

-- ── On the plate ────────────────────────────────────────────────────────────

local function Pieces(plate)
    local p = plate.oxedPlateIcon
    if p then return p end
    p = {}
    p.ring = plate:CreateTexture(nil, "OVERLAY", nil, 5)
    p.back = plate:CreateTexture(nil, "OVERLAY", nil, 6)
    p.icon = plate:CreateTexture(nil, "OVERLAY", nil, 7)
    p.mask = plate.CreateMaskTexture and plate:CreateMaskTexture() or nil
    if p.mask then
        p.mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        p.mask:SetAllPoints(p.icon)
    end
    p.ringMask = plate.CreateMaskTexture and plate:CreateMaskTexture() or nil
    if p.ringMask then
        p.ringMask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        p.ringMask:SetAllPoints(p.ring)
    end
    p.backMask = plate.CreateMaskTexture and plate:CreateMaskTexture() or nil
    if p.backMask then
        p.backMask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        p.backMask:SetAllPoints(p.back)
    end
    for _, t in ipairs({ p.ring, p.back, p.icon }) do
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) t:SetTexelSnappingBias(0) end
        t:Hide()
    end
    plate.oxedPlateIcon = p
    return p
end

local function HidePlate(plate)
    local p = plate and plate.oxedPlateIcon
    if not p then return end
    p.ring:Hide()
    p.back:Hide()
    p.icon:Hide()
end

-- A mask goes on or off with the shape: a square cut uses none.
local function Masked(texture, mask, on)
    if not mask then return end
    if on and not texture.oxedMasked then
        texture:AddMaskTexture(mask)
        texture.oxedMasked = true
    elseif not on and texture.oxedMasked then
        texture:RemoveMaskTexture(mask)
        texture.oxedMasked = false
    end
end

local function Paint(unit, plate)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local choice = running and settings.piEnabled and Choose(unit)
    if not choice then HidePlate(plate) return end
    local p = Pieces(plate)
    local size = tonumber(settings.piSize) or 22
    if choice.small then size = math.floor(size * 0.75 + 0.5) end
    local round = settings.piShape ~= "square"
    local alpha = (tonumber(settings.piOpacity) or 100) / 100

    local icon = p.icon
    if choice.atlas then
        icon:SetAtlas(choice.atlas, false)
        icon:SetTexCoord(0, 1, 0, 1)
    else
        icon:SetTexture(choice.file)
        local c = choice.coords
        if c then icon:SetTexCoord(c[1], c[2], c[3], c[4]) else icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    end
    icon:SetVertexColor(1, 1, 1, 1)
    icon:SetAlpha(alpha)
    icon:SetSize(size, size)
    Masked(icon, p.mask, round)

    local bar = OxedHub.VisiblePlateBar and OxedHub.VisiblePlateBar(plate) or plate
    icon:ClearAllPoints()
    icon:SetPoint("BOTTOM", bar, "TOP", tonumber(settings.piOffsetX) or 0, tonumber(settings.piOffsetY) or 6)
    icon:Show()

    -- A dark disc behind the icon, and the ring around it.
    local pad = settings.piBackground and 2 or 0
    if settings.piBackground then
        p.back:SetTexture(SQUARE)
        p.back:SetVertexColor(0, 0, 0, 0.75 * alpha)
        p.back:SetSize(size + pad * 2, size + pad * 2)
        p.back:ClearAllPoints()
        p.back:SetPoint("CENTER", icon, "CENTER")
        Masked(p.back, p.backMask, round)
        p.back:Show()
    else
        p.back:Hide()
    end
    local colour = settings.piRing and choice.colour
    if colour then
        local width = size + pad * 2 + 4
        p.ring:SetTexture(SQUARE)
        p.ring:SetVertexColor(colour[1], colour[2], colour[3], alpha)
        p.ring:SetSize(width, width)
        p.ring:ClearAllPoints()
        p.ring:SetPoint("CENTER", icon, "CENTER")
        Masked(p.ring, p.ringMask, round)
        p.ring:Show()
    else
        p.ring:Hide()
    end
end

local function PlateFor(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    return ok and plate or nil
end

local function PaintAll()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local ok, plates = pcall(C_NamePlate.GetNamePlates, false)
    if not ok or type(plates) ~= "table" then return end
    for _, plate in ipairs(plates) do
        if not (plate.IsForbidden and plate:IsForbidden()) then
            local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
            if unit and not IsSecret(unit) then
                pcall(Paint, unit, plate)
            else
                HidePlate(plate)
            end
        end
    end
end

local function Flush()
    queued = false
    if everything then
        everything = false
        wipe(pending)
        PaintAll()
        return
    end
    for unit, added in pairs(pending) do
        local plate = PlateFor(unit)
        if plate and not (plate.IsForbidden and plate:IsForbidden()) then
            if added then pcall(Paint, unit, plate) else HidePlate(plate) end
        end
    end
    wipe(pending)
end

local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0, Flush)   -- next frame: other nameplate addons go first
end

events:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        if unit then pending[unit] = true end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if unit then pending[unit] = false end
    else
        if event == "BN_FRIEND_INFO_CHANGED" or event == "BN_FRIEND_ACCOUNT_ONLINE"
                or event == "BN_FRIEND_ACCOUNT_OFFLINE" or event == "FRIENDLIST_UPDATE" then
            bnValid = false
        end
        everything = true
    end
    Queue()
end)

local EVENTS = { "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_ENTERING_WORLD",
    "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE",
    "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE", "UNIT_PET" }

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Hook()
    if Icons.registered then return end
    Icons.registered = true
    -- An event this client does not have is an error: ask for each alone.
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
end

function Icons:Apply()
    if running and settings and settings.piEnabled then
        Hook()
        everything = true
        Queue()
    else
        events:UnregisterAllEvents()
        Icons.registered = false
        wipe(pending)
        -- Hide what is already drawn.
        if C_NamePlate and C_NamePlate.GetNamePlates then
            local ok, plates = pcall(C_NamePlate.GetNamePlates, false)
            if ok and type(plates) == "table" then
                for _, plate in ipairs(plates) do HidePlate(plate) end
            end
        end
    end
end

function Icons:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Icons:Stop()
    running = false
    self:Apply()
end

-- ── Options ─────────────────────────────────────────────────────────────────

function Icons:ShowOptions(config)
    settings = settings or config
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Icons on nameplates", 460, 600)
        optionsWindow = w
        local function Changed() Icons:Apply() end

        w:AddCheckbox(settings, "piEnabled", "Icons above players' nameplates",
            "Their class, or their role while they are in your group. Works with the target marker off.", Changed)
        w:AddCheckbox(settings, "piEnemies", "Enemy players", nil, Changed)
        w:AddCheckbox(settings, "piFriendly", "Friendly players", nil, Changed)
        w:AddCheckbox(settings, "piRoles", "Role instead of class for your group", nil, Changed)
        w:AddCheckbox(settings, "piRelations", "Own icons for friends and guild",
            "Battle.net friends, character friends and your guild.", Changed)
        w:AddCheckbox(settings, "piPets", "Pets too", nil, Changed)
        w:AddCheckbox(settings, "piPvPOnly", "Only in battlegrounds and arenas", nil, Changed)
        w:AddChoice(settings, "piShape", "Shape", {
            { value = "circle", text = "Round" },
            { value = "square", text = "Square" },
        }, Changed)
        w:AddCheckbox(settings, "piRing", "Ring in the class colour", nil, Changed)
        w:AddCheckbox(settings, "piBackground", "Dark background", nil, Changed)
        w:AddSlider(settings, "piSize", "Size", 12, 48, 1, "%s: %d", Changed)
        w:AddSlider(settings, "piOffsetY", "Height", -20, 60, 1, "%s: %d", Changed)
        w:AddSlider(settings, "piOffsetX", "Offset X", -60, 60, 1, "%s: %d", Changed)
        w:AddSlider(settings, "piOpacity", "Opacity", 10, 100, 5, "%s: %d%%", Changed)
        w:AddNote("Icons hang on nameplates, so they show only where plates do. In dungeons and raids the game keeps friendly nameplates from addons, and in a fight it can hide who an enemy is: such a plate gets no icon.")
        w:SetHeight(math.max(200, 16 - w.cursorY))
    end
    optionsWindow:Show()
end
