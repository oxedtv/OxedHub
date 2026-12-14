-- ============================================================================
-- Targeted By (built-in OxedHub module)
-- How many enemies are on each of you.
--
--   * A small count on Blizzard's party and raid frames: how many enemies
--     are targeting that member (gold, orange, red as it grows).
--   * Your own count sits over your portrait (Player Frame's option).
--   * A sound when many enemies are on you at once.
--   * PvP: a short note at the top of the screen when an enemy player
--     targets you ("Name, level 80 Rogue, is targeting you").
--
-- Everything is read from enemy nameplates, so only enemies whose nameplate
-- is shown count (V turns them on).
--
-- ⚠ Notes for whoever edits this next:
--   * OxedHub.TargetCount is the shared scanner. Player Frame uses it with
--     this module switched off: users Acquire / Release it, and it only runs
--     while someone holds it.
--   * UnitExists, UnitIsUnit, UnitCanAttack, UnitName... can each answer
--     with a secret in combat. Known() turns every answer into true, false
--     or nil ("cannot tell"). Where an enemy's target cannot be told, its
--     threat is asked instead (status 2-3 = that member has its aggro).
--   * The counts flap when one read comes back secret: the "many on you"
--     sound fires on the way up only, and never twice within MIN_REFIRE.
--   * Badges on Blizzard's frames are our own plain frames, never moved
--     Blizzard frames. They change only alpha and text, so a fight is fine.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local T = function(text) return OxedHub.T and OxedHub.T(text) or text end
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local ICON = "Interface\\Icons\\Ability_Hunter_SniperShot"
local SCAN_EVERY = 0.5
local MAX_PLATES = 40
local MIN_REFIRE = 8        -- seconds between two "many on you" sounds
local HUNTED_COOLDOWN = 60  -- the same enemy player is announced once a minute at most
local HUNTED_HOLD = 5
local PREVIEW_SECONDS = 6

local DEFAULTS = {
    enabled      = false,  -- off until the player switches it on (see ModuleAPI:Register)
    groupFrames  = true,   -- counts on party and raid frames (raid-style and classic)
    largeRaids   = false,  -- also in raids above 20 players
    badgeSpot    = "RIGHT",
    badgeSize    = 100,    -- %
    warnAt       = 2,      -- orange from here
    dangerAt     = 3,      -- red from here
    selfSoundOn  = false,  -- a sound when many enemies are on you
    selfSoundAt  = 3,
    selfSound    = "",     -- an OxedHub sound; empty plays the raid warning
    hunted       = false,  -- PvP note when an enemy player targets you
    huntedSound  = true,
    huntedSoundID = "",
    huntedInside = false,  -- also in battlegrounds and arenas
}

local settings
local running = false
local optionsWindow

local function IsSecret(v) return issecretvalue and issecretvalue(v) or false end

-- true / false, or nil when the game will not say.
local function Known(...)
    local ok, value = pcall(...)
    if not ok or IsSecret(value) then return nil end
    return value and true or false
end

-- ════════════════════════════════════════════════════════════════════════════
-- The shared scanner
-- ════════════════════════════════════════════════════════════════════════════

local TC = {}
OxedHub.TargetCount = TC

local PLATES, PLATE_TARGETS = {}, {}
for i = 1, MAX_PLATES do
    PLATES[i] = "nameplate" .. i
    PLATE_TARGETS[i] = "nameplate" .. i .. "target"
end

local users = {}          -- key -> { collect = fn(add), update = fn() }
local units = {}          -- the units asked for this tick
local counts = {}         -- unit -> enemies on it
local onPlayer = {}       -- nameplate tokens whose target is you
local ticker
local previewUntil = 0

local function Add(unit)
    for i = 1, #units do if units[i] == unit then return end end
    units[#units + 1] = unit
end

local function ThreatHolder(plate)
    for i = 1, #units do
        local unit = units[i]
        local ok, status = pcall(UnitThreatSituation, unit, plate)
        if ok and not IsSecret(status) and type(status) == "number" and status >= 2 then return unit end
    end
    return nil
end

local function CountPlate(i)
    local plate, target = PLATES[i], PLATE_TARGETS[i]
    local exists = Known(UnitExists, target)
    if exists == false then return end
    if exists == true then
        local hidden = false
        for k = 1, #units do
            local unit = units[k]
            local same = Known(UnitIsUnit, target, unit)
            if same == nil then
                hidden = true
                break
            elseif same then
                counts[unit] = counts[unit] + 1
                if unit == "player" then onPlayer[#onPlayer + 1] = plate end
                return
            end
        end
        if not hidden then return end   -- on someone we do not show
    end
    -- The target is hidden here: whoever holds its aggro.
    local holder = ThreatHolder(plate)
    if holder then counts[holder] = counts[holder] + 1 end
end

local function Scan()
    wipe(counts)
    wipe(onPlayer)
    for i = 1, #units do counts[units[i]] = 0 end
    if #units == 0 then return end
    for i = 1, MAX_PLATES do
        if Known(UnitExists, PLATES[i]) then
            -- nil (cannot tell) still counts: only a plain "no" skips a plate.
            if Known(UnitCanAttack, "player", PLATES[i]) ~= false then CountPlate(i) end
        end
    end
    if previewUntil > 0 then
        if GetTime() < previewUntil then
            for i = 1, #units do
                local sample = units[i] == "player" and 2 or ((i - 1) % 3) + 1
                if sample > counts[units[i]] then counts[units[i]] = sample end
            end
        else
            previewUntil = 0
        end
    end
end

local function Tick()
    wipe(units)
    for _, user in pairs(users) do
        if user.collect then pcall(user.collect, Add) end
    end
    Scan()
    for _, user in pairs(users) do
        if user.update then pcall(user.update) end
    end
end

local function StartTicker()
    if ticker then return end
    ticker = C_Timer.NewTicker(SCAN_EVERY, Tick)
end

local function StopTicker()
    if ticker then ticker:Cancel() end
    ticker = nil
    wipe(counts)
    wipe(onPlayer)
end

-- key: a name for the user. collect(add) calls add(unit) for each unit it
-- wants counted; update() runs after each scan.
function TC:Acquire(key, collect, update)
    users[key] = { collect = collect, update = update }
    StartTicker()
    C_Timer.After(0, Tick)
end

function TC:Release(key)
    users[key] = nil
    if next(users) == nil then StopTicker() end
end

function TC:Get(unit) return counts[unit] or 0 end
function TC:OnPlayer() return onPlayer end
function TC:Refresh() if ticker then Tick() end end

function TC:Preview()
    previewUntil = GetTime() + PREVIEW_SECONDS
    if ticker then Tick() end
end

-- Gold, orange, red as the count grows (thresholds from this module).
function TC:Colour(count)
    local warn = settings and tonumber(settings.warnAt) or 2
    local danger = settings and tonumber(settings.dangerAt) or 3
    if count >= danger then return 1, 0.15, 0.1 end
    if count >= warn then return 1, 0.55, 0.05 end
    return 1, 0.82, 0
end

-- A round count badge: a coloured disc, a dark ring, a white number.
-- Its visibility is alpha only, so it may change in a fight.
function TC:CreateBadge(parent, size, name)
    local b = CreateFrame("Frame", name, parent)
    b:SetSize(size, size)
    b:EnableMouse(false)
    b.ring = b:CreateTexture(nil, "BACKGROUND")
    b.ring:SetAllPoints()
    b.ring:SetColorTexture(0, 0, 0, 0.85)
    b.disc = b:CreateTexture(nil, "ARTWORK")
    b.disc:SetPoint("TOPLEFT", 2, -2)
    b.disc:SetPoint("BOTTOMRIGHT", -2, 2)
    b.disc:SetColorTexture(1, 1, 1, 1)
    b.shine = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.shine:SetPoint("TOPLEFT", b.disc, "TOPLEFT")
    b.shine:SetPoint("BOTTOMRIGHT", b.disc, "RIGHT")
    b.shine:SetColorTexture(1, 1, 1, 0.18)
    local mask = b:CreateMaskTexture()
    mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints()
    b.ring:AddMaskTexture(mask)
    local inner = b:CreateMaskTexture()
    inner:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    inner:SetAllPoints(b.disc)
    b.disc:AddMaskTexture(inner)
    b.shine:AddMaskTexture(inner)
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(size * 0.62)), "OUTLINE")
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetTextColor(1, 1, 1)
    function b:SetCount(n, force)
        n = tonumber(n) or 0
        if n <= 0 and not force then
            self:SetAlpha(0)
            return
        end
        local r, g, bl = TC:Colour(n)
        self.disc:SetVertexColor(r * 0.85, g * 0.85, bl * 0.85)
        self.text:SetText(n > 9 and "9+" or n)
        self:SetAlpha(1)
    end
    function b:SetBadgeSize(s)
        self:SetSize(s, s)
        self.text:SetFont(STANDARD_TEXT_FONT, math.max(8, math.floor(s * 0.62)), "OUTLINE")
    end
    b:SetAlpha(0)
    return b
end

-- ════════════════════════════════════════════════════════════════════════════
-- Counts on the group frames
-- ════════════════════════════════════════════════════════════════════════════

local BADGE = 14
local MAX_FLOW = 80
local SPOTS = {
    RIGHT    = { "RIGHT", "RIGHT", -3, 0 },
    CENTER   = { "CENTER", "CENTER", 0, 0 },
    TOPRIGHT = { "TOPRIGHT", "TOPRIGHT", -2, -2 },
    TOPLEFT  = { "TOPLEFT", "TOPLEFT", 2, -2 },
    LEFT     = { "LEFT", "LEFT", 3, 0 },
}

local badges = {}        -- group frame -> our badge
local shownOn = {}       -- group frame -> unit this tick
local layoutVersion = 0

local function GroupToken(unit)
    if type(unit) ~= "string" or IsSecret(unit) then return nil end
    if unit == "player" or unit:find("^party%d+$") or unit:find("^raid%d+$") then return unit end
    return nil
end

local function PersonOf(unit)
    if unit == "player" then return "player" end
    if Known(UnitIsUnit, unit, "player") == true then return "player" end
    return unit
end

local function ForEachCompact(fn)
    for i = 1, 5 do
        local f = _G["CompactPartyFrameMember" .. i]
        if f then fn(f) end
    end
    for g = 1, 8 do
        for m = 1, 5 do
            local f = _G["CompactRaidGroup" .. g .. "Member" .. m]
            if f then fn(f) end
        end
    end
    for i = 1, MAX_FLOW do
        local f = _G["CompactRaidFrame" .. i]
        if not f then break end
        fn(f)
    end
end

local function BadgeSize()
    return math.floor(BADGE * (tonumber(settings and settings.badgeSize) or 100) / 100 + 0.5)
end

local function AnchorBadge(badge, frame)
    local spot = SPOTS[settings and settings.badgeSpot] or SPOTS.RIGHT
    badge:ClearAllPoints()
    badge:SetPoint(spot[1], frame.healthBar or frame, spot[2], spot[3], spot[4])
    badge:SetBadgeSize(BadgeSize())
    badge.version = layoutVersion
end

local function BadgeFor(frame)
    local badge = badges[frame]
    if not badge then
        badge = TC:CreateBadge(frame, BadgeSize())
        badge:SetFrameLevel((frame:GetFrameLevel() or 1) + 8)
        badges[frame] = badge
    end
    -- A new layout waits for the end of a fight; a new badge is placed at once.
    if badge.version ~= layoutVersion and not (badge.version and InCombatLockdown()) then
        AnchorBadge(badge, frame)
    end
    return badge
end

local collectAdd
local function CollectCompact(frame)
    local unit = GroupToken(frame.unit)
    if not unit or not frame:IsVisible() then return end
    if Known(UnitExists, unit) ~= true then return end
    unit = PersonOf(unit)
    shownOn[frame] = unit
    collectAdd(unit)
end

local function CollectGroup(add)
    wipe(shownOn)
    if not (running and settings) then return end
    if not IsInGroup() then return end
    if IsInRaid() and (GetNumGroupMembers() or 0) > 20 and not settings.largeRaids then return end
    collectAdd = add
    if settings.groupFrames then ForEachCompact(CollectCompact) end
    if settings.groupFrames and PartyFrame and not IsInRaid() then
        for i = 1, 4 do
            local f = PartyFrame["MemberFrame" .. i]
            if f and f:IsVisible() then CollectCompact(f) end
        end
    end
end

local function UpdateGroup()
    for frame, badge in pairs(badges) do
        if not shownOn[frame] then badge:SetCount(0) end
    end
    for frame, unit in pairs(shownOn) do
        local ok, badge = pcall(BadgeFor, frame)
        if ok and badge then badge:SetCount(TC:Get(unit)) end
    end
end

local function HideAllBadges()
    for _, badge in pairs(badges) do badge:SetCount(0) end
end

-- ════════════════════════════════════════════════════════════════════════════
-- "Many on you" sound
-- ════════════════════════════════════════════════════════════════════════════

local lastSelf = 0
local wasOver = false

local function PlayCue(id)
    local API = OxedHub.ModuleAPI
    if id and id ~= "" and API and API:PlaySound(id) then return end
    if SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING, "Master") end
end

local function CheckSelfSound()
    if not settings.selfSoundOn then wasOver = false return end
    local over = TC:Get("player") >= (tonumber(settings.selfSoundAt) or 3)
    if over and not wasOver and GetTime() - lastSelf >= MIN_REFIRE then
        lastSelf = GetTime()
        PlayCue(settings.selfSound)
    end
    wasOver = over
end

-- ════════════════════════════════════════════════════════════════════════════
-- Hunted: an enemy player targets you (PvP)
-- ════════════════════════════════════════════════════════════════════════════

local note
local noteLines = {}
local seenNow, lastAnnounced = {}, {}

local function ClassColoured(unit, text)
    local ok, _, class = pcall(UnitClass, unit)
    if not ok or IsSecret(class) or type(class) ~= "string" then return text end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return text end
    return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, text)
end

local function BuildNote()
    if note then return end
    note = CreateFrame("Frame", "OxedHubTargetedByNote", UIParent, "BackdropTemplate")
    note:SetFrameStrata("HIGH")
    note:SetPoint("TOP", UIParent, "TOP", 0, -190)
    note:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    note:SetBackdropColor(0.05, 0.02, 0.02, 0.88)
    note:SetBackdropBorderColor(0.8, 0.15, 0.1, 1)
    note:EnableMouse(false)
    note.icon = note:CreateTexture(nil, "ARTWORK")
    note.icon:SetSize(26, 26)
    note.icon:SetPoint("LEFT", 8, 0)
    note.icon:SetTexture(ICON)
    note.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    note.text = note:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note.text:SetPoint("LEFT", note.icon, "RIGHT", 8, 0)
    note.text:SetJustifyH("LEFT")
    -- Holds, then fades; shown again from full when a new line comes in.
    note.fade = note:CreateAnimationGroup()
    local out = note.fade:CreateAnimation("Alpha")
    out:SetFromAlpha(1)
    out:SetToAlpha(0)
    out:SetStartDelay(HUNTED_HOLD)
    out:SetDuration(1.2)
    note.fade:SetScript("OnFinished", function()
        note:Hide()
        wipe(noteLines)
    end)
    note:Hide()
end

local function ShowNote(line)
    BuildNote()
    table.insert(noteLines, 1, line)
    while #noteLines > 3 do table.remove(noteLines) end
    note.text:SetText(table.concat(noteLines, "\n"))
    note:SetSize(note.text:GetStringWidth() + 54, math.max(40, note.text:GetStringHeight() + 18))
    note.fade:Stop()
    note:SetAlpha(1)
    note:Show()
    note.fade:Play()
end

local function HuntedAllowedHere()
    local inInstance, kind = IsInInstance()
    if not inInstance then return true end
    if kind == "pvp" or kind == "arena" then return settings.huntedInside == true end
    return false
end

local function CheckHunted()
    if not settings.hunted or not HuntedAllowedHere() then
        wipe(seenNow)
        return
    end
    local now = GetTime()
    local still = {}
    for _, plate in ipairs(onPlayer) do
        if Known(UnitIsPlayer, plate) == true then
            local okName, name = pcall(UnitName, plate)
            if okName and not IsSecret(name) and type(name) == "string" and name ~= "" then
                local okGuid, guid = pcall(UnitGUID, plate)
                local key = (okGuid and not IsSecret(guid) and guid) or name
                still[key] = true
                if not seenNow[key] and now - (lastAnnounced[key] or 0) >= HUNTED_COOLDOWN then
                    lastAnnounced[key] = now
                    local okLevel, level = pcall(UnitLevel, plate)
                    if not okLevel or IsSecret(level) or type(level) ~= "number" or level <= 0 then level = "??" end
                    local okClass, className = pcall(UnitClass, plate)
                    if not okClass or IsSecret(className) or type(className) ~= "string" then className = "" end
                    ShowNote((L["%s, level %s %s, is targeting you"]):format(ClassColoured(plate, name), level, className))
                    if settings.huntedSound then PlayCue(settings.huntedSoundID) end
                end
            end
        end
    end
    seenNow = still
end

-- ════════════════════════════════════════════════════════════════════════════
-- The module
-- ════════════════════════════════════════════════════════════════════════════

local function Collect(add)
    CollectGroup(add)
    if settings.selfSoundOn or settings.hunted then add("player") end
end

local function Update()
    if not running then return end
    UpdateGroup()
    CheckSelfSound()
    CheckHunted()
end

local function Relayout()
    layoutVersion = layoutVersion + 1
    TC:Refresh()
end

local roster = CreateFrame("Frame")
roster:SetScript("OnEvent", function()
    -- Blizzard reassigns its group frames on the same event: look right after.
    C_Timer.After(0, function() TC:Refresh() end)
end)

local function Start()
    running = true
    TC:Acquire("targetedby", Collect, Update)
    roster:RegisterEvent("GROUP_ROSTER_UPDATE")
    roster:RegisterEvent("PLAYER_ENTERING_WORLD")
end

local function Stop()
    running = false
    roster:UnregisterAllEvents()
    TC:Release("targetedby")
    HideAllBadges()
    if note then note:Hide() end
end

local function PlatesOn()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local ok, value = pcall(get, "nameplateShowEnemies")
    return ok and (value == "1" or value == 1 or value == true)
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local o = API:CreateOptionsWindow("Targeted By", 460, 680)
        o:AddCheckbox(settings, "groupFrames", "Counts on party and raid frames", nil, Relayout)
        o:AddCheckbox(settings, "largeRaids", "Also in raids above 20 players", "Many frames to look at every half second.", Relayout)
        o:AddChoice(settings, "badgeSpot", "Where on the frame", {
            { value = "RIGHT",    text = "Right edge" },
            { value = "CENTER",   text = "Centre" },
            { value = "TOPRIGHT", text = "Top right corner" },
            { value = "TOPLEFT",  text = "Top left corner" },
            { value = "LEFT",     text = "Left edge" },
        }, Relayout)
        o:AddSlider(settings, "badgeSize", "Count size", 60, 200, 10, "%s: %d%%", Relayout)
        o:AddSlider(settings, "warnAt", "Orange from", 1, 10, 1, "%s: %d", Relayout)
        o:AddSlider(settings, "dangerAt", "Red from", 2, 15, 1, "%s: %d", Relayout)
        o:AddCheckbox(settings, "selfSoundOn", "Sound when many enemies are on you", nil)
        o:AddSlider(settings, "selfSoundAt", "How many", 1, 10, 1, "%s: %d")
        o:AddSoundPicker(settings, "selfSound", "Sound", "Raid warning")
        o:AddCheckbox(settings, "hunted", "PvP: note when an enemy player targets you", "Name, level and class at the top of the screen, once a minute per player. Open world only.", nil)
        o:AddCheckbox(settings, "huntedInside", "Also in battlegrounds and arenas", nil)
        o:AddCheckbox(settings, "huntedSound", "With a sound", nil)
        o:AddSoundPicker(settings, "huntedSoundID", "Sound", "Raid warning")

        local preview = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
        preview:SetSize(150, 22)
        preview:SetPoint("TOPLEFT", o, "TOPLEFT", 20, o.cursorY - 2)
        preview:SetText(L["Show samples"])
        preview:SetScript("OnClick", function()
            if not running then
                print("|cff00ccffOxedHub:|r " .. L["Targeted By is switched off. Turn it on in OxedHub's Modules page."])
                return
            end
            TC:Preview()
        end)
        local plates = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
        plates:SetSize(170, 22)
        plates:SetPoint("LEFT", preview, "RIGHT", 8, 0)
        plates:SetText(L["Turn on enemy nameplates"])
        plates:SetScript("OnClick", function()
            if InCombatLockdown() then return end
            local set = (C_CVar and C_CVar.SetCVar) or SetCVar
            pcall(set, "nameplateShowEnemies", "1")
            print("|cff00ccffOxedHub:|r " .. (PlatesOn() and L["enemy nameplates are on."] or L["the game did not turn enemy nameplates on."]))
        end)
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then
            OxedHub.UI:ApplyRedButtonStyle(preview)
            OxedHub.UI:ApplyRedButtonStyle(plates)
        end
        o.cursorY = o.cursorY - 32

        o:AddModuleLinks("Your own count over your portrait:", { "playerframe", "threatbar" })
        o:AddNote("Counted from enemy nameplates, so only enemies with a nameplate shown count. Where the game hides an enemy's target, the member holding its aggro gets it.")
        optionsWindow = o
    end
    optionsWindow:Show()
end

SLASH_OXEDHUBTARGETEDBY1 = "/oxtargeted"
SlashCmdList.OXEDHUBTARGETEDBY = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "test" and running then
        TC:Preview()
        return
    end
    ShowOptions()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.targetedby
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.targetedby = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "targetedby",
        name     = "Targeted By",
        version  = "1.0.0",
        added    = 20261213,
        updated  = 20261213,
        author   = "Oxed",
        category = "combat",
        keywords = { "target", "targeted", "targeting", "aggro", "enemies", "count", "party", "raid", "frames", "pvp", "hunted" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "Enemies targeting each of you, on party and raid frames. PvP note when a player targets you.",
        icon     = ICON,
        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, cfg)
            settings = cfg
            Start()
        end,

        OnDisable = function()
            Stop()
        end,
    })
end)
