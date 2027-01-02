-- ============================================================================
-- Group Finder (built-in OxedHub module, WoW Forever only)
-- One window for finding a group: the listings of the game's own group finder
-- and the group posts people type in chat, in one list, with the groups that
-- need the player on top and one button on every row to get in.
--
-- The module is split over six files, loaded in this order:
--   GroupFinderData.lua    settings, helpers, dungeons, my roles, the game's search
--   GroupFinderChat.lua    group posts read from chat, whispers, posts sent
--   GroupFinderList.lua    what is shown and in which order, what a row can do,
--                          my own listing
--   GroupFinderBrowse.lua  the Find page
--   GroupFinderPages.lua   the Post page and the Whispers page
--   GroupFinder.lua        the window, the cards on screen, events, options
-- A local a later file needs goes through Private: set at the end of the file
-- that defines it, taken at the top of the file that uses it.
-- ⚠ Only functions and constants go through it. A local that holds state stays
--   in the one file that changes it: a copy taken at load would never update.
--   The settings table does not exist while the files load: see OnSettings.
--
-- Rules this client taught everyone who tried:
--   * Never call into or hook the game's own Looking For Group window. It gets
--     tainted and its searches break until a reload. This module has its own
--     window and uses only C_LFGList.
--   * C_LFGList.Search needs a real click or key press. A search started from a
--     timer or an event is dropped without an answer, so Search is only ever
--     called straight from a click: Refresh, opening the window, choosing a
--     category or a dungeon. A search that never answers is given up on after
--     K.SEARCH_TIMEOUT.
--   * Listing, updating a listing and a post to a channel need a click too.
--     None of them searches in the same click: one click, one such call (a post
--     may still go to several channels at once).
--   * The game closes a menu as soon as the frame it belongs to is hidden.
--   * Search data comes back secret in a boss fight. Every read goes through
--     Safe(), and a secret counts as "unknown", never as a value to compare.
--   * Chat text and its author can be secret too: such a line is skipped.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer

local GF = {}
OxedHub.GroupFinder = GF
local Private = {}
GF._private = Private

-- ── Settings ────────────────────────────────────────────────────────────────

local DEFAULTS = {
    enabled       = false,   -- off until the player switches it on
    minimapButton = true,
    -- The list
    suitsOnly     = false,   -- hide what does not suit my role (or the roles my group lacks)
    levelMode     = "any",   -- "any", "near" or "range"
    levelNear     = 4,
    levelMin      = 0,       -- for levelMode "range"; 0 is "no limit"
    levelMax      = 0,
    hasTank       = false,   -- only groups that already have one
    hasHealer     = false,
    discordOnly   = false,   -- only groups that use Discord
    newbieOnly    = false,   -- only groups friendly to new players
    hideDelisted  = true,
    hideDeclined  = true,
    showChat      = true,    -- group posts from chat in the same list
    chatMinutes   = 10,      -- how long a chat post stays
    -- My own listing
    listStyle     = 2,       -- the playstyle it is listed with: 2 is relaxed
    listNewbies   = false,   -- new players are welcome
    -- Extras
    zoneNotice    = true,    -- a chat line on entering a zone whose dungeon has groups
    gameButton    = true,    -- a button of ours beside the game's Looking For Group window
    inviteCard    = true,    -- the group's details when a listed player invites you
    alertChat     = true,    -- tell me about a new post for a ticked dungeon
    alertCard     = true,    -- with a card on screen, not only a line in chat
    alertSound    = "None",
    network       = true,    -- the hidden channel that carries posts to every zone
    askText       = "Hi! Level {level} {class}, {role}. Do you have room for me in {dungeon}?",
    declineText   = "Sorry, the group is full. Good luck!",   -- whispered by Decline
    whisperSound  = "None",  -- played when a whisper arrives
    -- The tables below are made at login, never here (they would be shared).
}

local TABLES = { "picks", "hidden", "hiddenClasses", "hiddenStyles", "presets", "posts", "postChannels", "charPicks" }

local PREFIX = "|cff00ccffOxedHub|r "

-- Timings, limits and patterns.
local K = {
    SEARCH_TIMEOUT = 12,    -- a search with no answer is given up on
    SEARCH_STALE = 30,      -- after this long a click on the page asks the game again by itself
    SEARCH_GAP = 3,         -- but never more often than this
    SEARCH_FULL = 90,       -- this many answers may be a cut-short list: ask for the ticked dungeons only
    LEADER_KEEP = 300,      -- a listing is remembered this long for the invite card
    ALERT_GAP = 30,         -- at most one alert line in this many seconds
    ALERT_KEEP = 120,       -- a post seen in a fight is still worth a card this long after
    SEND_GAP = 10,          -- between two posts to chat
    ASK_KEEP = 60,          -- "Asked" turns back into the button after this long
    INVITE_CARD_TIME = 60,  -- the invite card closes itself
    POST_CARD_TIME = 25,    -- and the card for a new post
    MAX_POSTS = 8,          -- saved posts
    MAX_WHISPERS = 30,
    WHISPER_GLOW = 600,     -- a row stays lit this long after a whisper
    MIN_LEVEL = 10,         -- the game's group finder opens at this level
    MAX_LISTED = 16,        -- the game takes no more dungeons in one listing
    -- The network: one custom chat channel (those are realm-wide, where General
    -- and Trade only reach a zone or a city) that every copy of this module
    -- joins. A post goes there too, as an ordinary chat line, and every other
    -- copy reads it like any other group post. The channel is kept out of the
    -- chat windows. It carries only posts a player sends with a click: sending
    -- to a channel needs one, and this server refuses addon messages in custom
    -- channels, so other people's posts cannot be passed on automatically.
    NET_CHANNEL = "OxedHubLFG",
    NET_JOIN_DELAY = 8,     -- after the game's own channels, so theirs keep their numbers
    NET_CHECK = 60,         -- rejoin if the server dropped us
    -- The line this server prints when a leader turns a request to join down.
    DECLINE_PATTERN = "^(.+) declines your group invitation request%.$",
}

local ROLES = { "TANK", "HEALER", "DAMAGER" }
local ROLE_FIELD = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }
local EXPECTED = { TANK = 1, HEALER = 1, DAMAGER = 3 }
local DISCORD = Enum and Enum.LFGEntryVoiceMode and Enum.LFGEntryVoiceMode.Discord or 2

local settings
local running = false
local bound = {}

-- The settings table is made at login, after every file has loaded. A file
-- that needs it asks here and is handed it, now or as soon as it exists.
local function OnSettings(fn)
    bound[#bound + 1] = fn
    if settings then fn(settings) end
end

local function Bind(config)
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    for _, key in ipairs(TABLES) do
        if type(config[key]) ~= "table" then config[key] = {} end
    end
    if config.postChannels[K.NET_CHANNEL] == nil then config.postChannels[K.NET_CHANNEL] = true end
    settings = config
    for _, fn in ipairs(bound) do fn(config) end
end

local function IsRunning() return running end
local function SetRunning(on) running = on and true or false end

-- ── What changed ────────────────────────────────────────────────────────────
-- The files that gather data know nothing about the window: they say what
-- changed, and the pages that care listen.
--   "list"      the list may look different: draw it soon
--   "listnow"   the player did something: draw it at once. With true after it
--               even while the mouse holds the list still: a row is gone
--   "listing"   my own listing, my roles or my group changed
--   "whispers"  a whisper arrived or was answered
--   "channels"  a chat channel was joined or left
--   "newpost"   (entry) a group post nobody has seen yet

local listeners = {}

local function On(what, fn)
    listeners[what] = listeners[what] or {}
    table.insert(listeners[what], fn)
end

local function Tell(what, ...)
    for _, fn in ipairs(listeners[what] or {}) do fn(...) end
end

-- ── Small helpers ───────────────────────────────────────────────────────────

local sawSecret = false      -- something in the last search could not be read

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end

-- A value read from the game, or nil when it is secret.
local function Safe(value)
    if IsSecret(value) then
        sawSecret = true
        return nil
    end
    return value
end

-- Calls a function that may be missing or may throw. Nil on either.
local function Call(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end

-- A plain yes or no from the game: true, false, or nil for "cannot tell".
local function Ask(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) then return nil end
    return value and true or false
end

local function Number(value)
    if IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

local function Say(text)
    print(PREFIX .. text)
end

local lastLevel = 1

local function MyLevel()
    local level = Number(Call(UnitLevel, "player"))
    if level and level > 0 then lastLevel = level end
    return lastLevel
end

-- The player's class: the game's name for it, and its plain key ("PRIEST").
local function MyClass()
    local name, file = Call(UnitClass, "player")
    if IsSecret(name) or IsSecret(file) or type(file) ~= "string" then return nil end
    return name, file
end

local function ClassColoured(name, classFile)
    local colour = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not colour then return name end
    return ("|cff%02x%02x%02x%s|r"):format(colour.r * 255, colour.g * 255, colour.b * 255, name)
end

local function ClassOfGUID(guid)
    if IsSecret(guid) or not guid or not GetPlayerInfoByGUID then return nil end
    local ok, _, classFile = pcall(GetPlayerInfoByGUID, guid)
    if ok and type(classFile) == "string" and not IsSecret(classFile) and classFile ~= "" then return classFile end
    return nil
end

local function AgeText(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds < 60 then return L["%ds"]:format(seconds) end
    if seconds < 3600 then return L["%dm"]:format(math.floor(seconds / 60)) end
    return L["%dh"]:format(math.floor(seconds / 3600))
end

local function ShortName(name)
    if Ambiguate then
        local ok, short = pcall(Ambiguate, name, "none")
        if ok and type(short) == "string" and not IsSecret(short) and short ~= "" then return short end
    end
    return name
end

local function InGroup() return Ask(IsInGroup) == true end
local function InRaid() return Ask(IsInRaid) == true end

-- Alone, or the one in the group who may invite.
local function CanInvite()
    if not InGroup() then return true end
    return Ask(UnitIsGroupLeader, "player") == true or Ask(UnitIsGroupAssistant, "player") == true
end

-- Alone, or the leader: the game lets nobody else list the group.
local function CanList()
    return not InGroup() or Ask(UnitIsGroupLeader, "player") == true
end

local function GroupSize()
    local n = Number(Call(GetNumGroupMembers))
    return (n and n > 0) and n or 1
end

local function GroupIsFull()
    if not InGroup() then return false end
    if InRaid() then return GroupSize() >= (MAX_RAID_MEMBERS or 40) end
    return GroupSize() >= ((MAX_PARTY_MEMBERS or 4) + 1)
end

local function PlaySoundSetting(id)
    local API = OxedHub.ModuleAPI
    if id and id ~= "" and id ~= "None" and API and API.PlaySound then pcall(API.PlaySound, API, id) end
end

-- ── Icons ───────────────────────────────────────────────────────────────────

local ROLE_ATLAS = {
    TANK = "groupfinder-icon-role-large-tank",
    HEALER = "groupfinder-icon-role-large-heal",
    DAMAGER = "groupfinder-icon-role-large-dps",
}
-- Where each role sits on the old portrait sheet, for a client without them.
local ROLE_SHEET = {
    TANK = { 0, 19 / 64, 22 / 64, 41 / 64 },
    HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}
local ROLE_LETTER = { TANK = "|cff4da6ffT|r", HEALER = "|cff40e040H|r", DAMAGER = "|cffff5555D|r" }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local atlasKnown = {}
local function HasAtlas(name)
    local known = atlasKnown[name]
    if known == nil then
        known = C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and Call(C_Texture.GetAtlasInfo, name) ~= nil
        atlasKnown[name] = known
    end
    return known
end

-- The role as an icon inside a text, or a coloured letter without icons.
local function RoleMark(role, size)
    if not ROLE_ATLAS[role] then return "" end
    if HasAtlas(ROLE_ATLAS[role]) then
        size = size or 15
        return ("|A:%s:%d:%d|a"):format(ROLE_ATLAS[role], size, size)
    end
    return ROLE_LETTER[role]
end

local function RoleTexture(tex, role)
    if HasAtlas(ROLE_ATLAS[role]) then
        tex:SetAtlas(ROLE_ATLAS[role])
        return
    end
    local c = ROLE_SHEET[role]
    tex:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
    tex:SetTexCoord(c[1], c[2], c[3], c[4])
end

local function ClassMark(classFile)
    if type(classFile) ~= "string" then return "" end
    local atlas = "groupfinder-icon-class-" .. classFile:lower()
    return HasAtlas(atlas) and ("|A:" .. atlas .. ":14:14|a") or ""
end

local function ClassTexture(tex, classFile)
    local atlas = type(classFile) == "string" and "groupfinder-icon-class-" .. classFile:lower() or nil
    if atlas and HasAtlas(atlas) then
        tex:SetAtlas(atlas)
        return
    end
    local c = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
    if c then
        tex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
        return
    end
    tex:SetTexture(QUESTION)
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

-- False only when this client can say the file is not there.
local function FileExists(path)
    if type(GetFileIDFromPath) ~= "function" then return true end
    local id = Call(GetFileIDFromPath, path)
    return type(id) == "number" and id > 0
end

-- ── Dungeons ────────────────────────────────────────────────────────────────
-- For filing chat posts, for telling which of the game's activities is which
-- dungeon, and for their pictures. words are matched as whole words, on text
-- put in lower case with its punctuation and apostrophes taken out. The
-- longest match wins, so "ruins of lordaeron" is never filed under the Ruins
-- of Ahn'Qiraj. ru is the same for Russian, without the letter yo. map is the
-- instance map id, for a client whose names are not in English. lfg is the
-- game's own picture of it, art an icon in its place.

local DUNGEONS = {
    { name = "Ragefire Chasm",       min = 13, max = 18, map = 389, lfg = "Ragefire", words = { "rfc", "ragefire" },
      ru = { "огненная пропасть", "огненную пропасть", "пропасть" } },
    { name = "Hall of Thanes",       min = 13, max = 18, art = "INV_Hammer_06", words = { "thanes" } },
    { name = "Ruins of Lordaeron",   min = 15, max = 20, art = "Spell_Shadow_RaiseDead", words = { "rol", "lordaeron" } },
    { name = "Wailing Caverns",      min = 17, max = 24, map = 43, lfg = "WailingCaverns", words = { "wc", "wailing" },
      ru = { "пещеры стенаний", "стенаний", "пс" } },
    { name = "The Deadmines",        min = 17, max = 26, map = 36, lfg = "Deadmines", words = { "deadmines", "dead mines", "vc", "van cleef", "vancleef" },
      ru = { "мертвые копи", "мертвых копей", "копи", "мк" } },
    { name = "Shadowfang Keep",      min = 22, max = 30, map = 33, lfg = "ShadowFang", words = { "sfk", "shadowfang" },
      ru = { "крепость темного клыка", "темного клыка", "ктк" } },
    { name = "Blackfathom Deeps",    min = 24, max = 32, map = 48, lfg = "BlackfathomDeeps", words = { "bfd", "blackfathom" },
      ru = { "непроглядная пучина", "непроглядную пучину", "пучина", "пучину" } },
    { name = "The Stockade",         min = 24, max = 32, map = 34, lfg = "StormwindStockades", words = { "stockade", "stockades", "stocks" },
      ru = { "тюрьма", "тюрьму" } },
    { name = "Excavation Site",      min = 24, max = 29, art = "INV_Pick_02", words = { "excavation", "exc site" } },
    { name = "City of Dalaran",      min = 28, max = 33, art = "Spell_Holy_MagicalSentry", words = { "dalaran" } },
    { name = "Gnomeregan",           min = 29, max = 38, map = 90, lfg = "Gnomeregan", words = { "gnomer", "gnomeregan" },
      ru = { "гномреган", "гномер" } },
    { name = "Razorfen Kraul",       min = 29, max = 38, map = 47, lfg = "RazorfenKraul", words = { "rfk", "kraul" },
      ru = { "лабиринты иглошкурых", "лабиринты" } },
    { name = "Scarlet Monastery",    min = 28, max = 45, map = 189, lfg = "ScarletMonastery", words = { "sm", "scarlet", "monastery", "sm gy", "sm lib", "sm arm", "sm armory", "sm cath", "sm library", "sm graveyard", "sm cathedral" },
      ru = { "монастырь алого ордена", "монастырь", "мао" } },
    { name = "The Drowned City",     min = 35, max = 40, art = "Spell_Shadow_DemonBreath", words = { "drowned city", "drowned" } },
    { name = "Razorfen Downs",       min = 37, max = 46, map = 129, lfg = "RazorfenDowns", words = { "rfd", "razorfen downs" },
      ru = { "курганы иглошкурых", "курганы" } },
    { name = "Krol'dok Stronghold",  min = 40, max = 45, art = "Ability_Warrior_WarCry", words = { "kroldok", "krol dok", "stronghold" } },
    { name = "Uldaman",              min = 41, max = 51, map = 70, lfg = "Uldaman", words = { "ulda", "uldaman" },
      ru = { "ульдаман", "ульда" } },
    { name = "Zul'Farrak",           min = 44, max = 54, map = 209, lfg = "ZulFarak", words = { "zf", "zulfarrak", "zul farrak" },
      ru = { "зулфаррак", "зф" } },
    { name = "Maraudon",             min = 46, max = 55, map = 349, lfg = "Maraudon", words = { "mara", "maraudon" },
      ru = { "мародон", "мара" } },
    { name = "Alcaz Prison",         min = 48, max = 53, art = "INV_Misc_Key_13", words = { "alcaz" } },
    { name = "Sunken Temple",        min = 50, max = 56, map = 109, lfg = "SunkenTemple", words = { "st", "sunken temple", "sunken", "atalhakkar" },
      ru = { "затонувший храм", "храм аталхаккара", "зх" } },
    { name = "Blackrock Depths",     min = 52, max = 60, map = 230, lfg = "BlackrockDepths", words = { "brd", "blackrock depths" },
      ru = { "глубины черной горы", "гчг", "брд" } },
    { name = "Lower Blackrock Spire", min = 55, max = 60, map = 229, lfg = "BlackrockSpire", words = { "lbrs", "lower blackrock" },
      ru = { "нижний пик черной горы", "нижний пик", "нпчг", "лбрс" } },
    { name = "Upper Blackrock Spire", min = 55, max = 60, map = 229, lfg = "BlackrockSpire", words = { "ubrs", "upper blackrock" },
      ru = { "верхний пик черной горы", "верхний пик", "впчг", "убрс" } },
    { name = "Blackmaw Hold",        min = 55, max = 60, art = "Ability_Hunter_Pet_Bear", words = { "blackmaw" } },
    { name = "Dire Maul",            min = 55, max = 60, map = 429, lfg = "DireMaul", words = { "dire maul", "diremaul", "dm east", "dm west", "dm north", "dme", "dmw", "dmn", "dm tribute" },
      ru = { "забытый город" } },
    { name = "Scholomance",          min = 58, max = 60, map = 289, lfg = "Scholomance", words = { "scholo", "scholomance" },
      ru = { "некроситет" } },
    { name = "Stratholme",           min = 58, max = 60, map = 329, lfg = "Stratholme", words = { "strat", "stratholme", "strat live", "strat ud", "strat undead" },
      ru = { "стратхольм", "страт" } },
    { name = "Shaper's Terrace",     min = 58, max = 60, art = "INV_Misc_StoneTablet_11", words = { "shapers terrace", "shapers", "terrace" } },
    { name = "Onyxia's Lair",        min = 60, max = 60, raid = true, map = 249, lfg = "OnyxiaEncounter", words = { "ony", "onyxia" },
      ru = { "логово ониксии", "ониксия", "ониксию", "оня", "оню" } },
    { name = "Hyjal Summit",         min = 60, max = 60, raid = true, art = "Spell_Nature_ResistNature", words = { "hyjal" },
      ru = { "хиджал" } },
    { name = "Barrow Deeps",         min = 60, max = 60, raid = true, art = "Spell_Nature_Sleep", words = { "barrow deeps", "barrow" } },
    { name = "Molten Core",          min = 60, max = 60, raid = true, map = 409, lfg = "MoltenCore", words = { "mc", "molten core" },
      ru = { "огненные недра", "недра" } },
    { name = "Blackwing Lair",       min = 60, max = 60, raid = true, map = 469, lfg = "BlackwingLair", words = { "bwl", "blackwing" },
      ru = { "логово крыла тьмы", "крыла тьмы", "бвл" } },
    { name = "Zul'Gurub",            min = 60, max = 60, raid = true, map = 309, lfg = "ZulGurub", words = { "zg", "zulgurub", "zul gurub" },
      ru = { "зулгуруб", "зг" } },
    { name = "Ruins of Ahn'Qiraj",   min = 60, max = 60, raid = true, map = 509, lfg = "AQRuins", words = { "aq20", "ruins of ahnqiraj" },
      ru = { "руины анкиража", "аку20" } },
    { name = "Temple of Ahn'Qiraj",  min = 60, max = 60, raid = true, map = 531, lfg = "AQTemple", words = { "aq40", "temple of ahnqiraj" },
      ru = { "храм анкиража", "аку40" } },
    { name = "Naxxramas",            min = 60, max = 60, raid = true, map = 533, lfg = "Naxxramas", words = { "naxx", "naxxramas" },
      ru = { "наксрамас", "накс" } },
}
for _, dungeon in ipairs(DUNGEONS) do
    dungeon.key = (dungeon.name:lower():gsub("^the ", ""))
end

-- A dungeon's picture, worked out once.
local function DungeonArt(dungeon)
    if dungeon.picture then return dungeon.picture end
    local path = dungeon.lfg and ("Interface\\LFGFrame\\LFGIcon-" .. dungeon.lfg)
    if not (path and FileExists(path)) then path = dungeon.art and ("Interface\\Icons\\" .. dungeon.art) end
    if not (path and FileExists(path)) then
        path = dungeon.raid and "Interface\\Icons\\INV_Misc_Head_Dragon_01" or "Interface\\Icons\\INV_Misc_Key_14"
    end
    dungeon.picture = path
    return path
end

-- ── The game's group finder ─────────────────────────────────────────────────

-- The categories this client is known to have; one it adds later gets the
-- plain look. kind decides which chat posts belong in it.
local CATEGORY = {
    [2]   = { kind = "dungeons", icon = "Interface\\Icons\\INV_Misc_Key_14" },
    [114] = { kind = "raids",    icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    [116] = { kind = "quests",   icon = "Interface\\Icons\\INV_Misc_Map_01" },
    [118] = { kind = "pvp",      icon = "Interface\\Icons\\INV_BannerPVP_02" },
    [120] = { kind = "custom",   icon = "Interface\\Icons\\INV_Misc_Note_01" },
}
local CATEGORY_PLAIN = { kind = "custom", icon = "Interface\\Icons\\INV_Misc_GroupLooking" }

local function CategoryInfo(id) return CATEGORY[id] or CATEGORY_PLAIN end

local function HasFinder()
    return C_LFGList ~= nil and C_LFGList.Search ~= nil
end

local categories             -- kept until the game says what it offers changed
local activityLists = {}     -- categoryID -> list, the same
local activityCache = {}
local activityDungeons = {}

local function ForgetActivities()
    categories = nil
    wipe(activityLists)
    wipe(activityCache)
    wipe(activityDungeons)
end

local function GetCategories()
    if categories then return categories end
    local list = {}
    local ids = Call(C_LFGList and C_LFGList.GetAvailableCategories)
    if type(ids) ~= "table" then return list end
    for _, id in ipairs(ids) do
        local info = Call(C_LFGList.GetLfgCategoryInfo, id)
        local name = type(info) == "table" and Safe(info.name) or nil
        list[#list + 1] = { id = id, name = name or (L["Category"] .. " " .. id) }
    end
    if #list > 0 then categories = list end
    return list
end

local function CategoryName(id)
    for _, category in ipairs(GetCategories()) do
        if category.id == id then return category.name end
    end
    return L["Category"]
end

local function ActivityInfo(id)
    if not id then return nil end
    local info = activityCache[id]
    if info == nil then
        info = Call(C_LFGList and C_LFGList.GetActivityInfoTable, id)
        if type(info) ~= "table" then return nil end
        activityCache[id] = info
    end
    return info
end

local function ActivityName(id, short)
    local info = ActivityInfo(id)
    local name
    if info then
        name = short and Safe(info.shortName) or nil
        if not name or name == "" then name = Safe(info.fullName) or Safe(info.shortName) end
    end
    return name or (L["Activity"] .. " " .. tostring(id))
end

-- Its levels, or nil when it has none.
local function ActivityLevels(id)
    local info = ActivityInfo(id)
    if not info then return nil end
    local low = Number(info.minLevelSuggestion)
    if not low or low <= 0 then low = Number(info.minLevel) end
    local high = Number(info.maxLevelSuggestion)
    if not low or low <= 0 or not high or high <= 0 then return nil end
    return low, math.max(low, high)
end

-- How many players it takes: 5 in a dungeon, up to 40 in a raid.
local function ActivitySize(id)
    local info = ActivityInfo(id)
    local size = info and Number(info.maxNumPlayers)
    return (size and size > 1) and size or nil
end

local function GetActivities(categoryID)
    if not categoryID then return {} end
    if activityLists[categoryID] then return activityLists[categoryID] end
    local list = {}
    local ids = Call(C_LFGList and C_LFGList.GetAvailableActivities, categoryID)
    if type(ids) ~= "table" then return list end
    for _, id in ipairs(ids) do
        local low, high = ActivityLevels(id)
        list[#list + 1] = { id = id, name = ActivityName(id), min = low, max = high }
    end
    table.sort(list, function(a, b)
        if (a.min or 0) ~= (b.min or 0) then return (a.min or 0) < (b.min or 0) end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    if #list > 0 then activityLists[categoryID] = list end
    return list
end

-- Which of the dungeons above an activity is about: by name, and by its
-- instance map where this client's names are not in English.
local function DungeonsOf(id)
    local found = activityDungeons[id]
    if found then return found end
    found = {}
    local info = ActivityInfo(id)
    if not info then return found end
    local name = ActivityName(id):lower()
    for _, dungeon in ipairs(DUNGEONS) do
        if name:find(dungeon.key, 1, true) then found[#found + 1] = dungeon end
    end
    local map = Number(info.mapID)
    if #found == 0 and map and map > 0 then
        for _, dungeon in ipairs(DUNGEONS) do
            if dungeon.map == map then found[#found + 1] = dungeon end
        end
    end
    -- Still none: by the short names players use, as in "SM: Graveyard". Only
    -- where dungeons are listed: a zone's name may hold such a word too.
    local kind = CategoryInfo(Number(info.categoryID)).kind
    if #found == 0 and (kind == "dungeons" or kind == "raids") then
        found = Private.FindDungeons(Private.Words(name))
    end
    activityDungeons[id] = found
    return found
end

-- The dungeons category when nothing was chosen yet, else the first one.
local function EnsureCategory()
    if settings.categoryID then return end
    local list = GetCategories()
    for _, category in ipairs(list) do
        if CategoryInfo(category.id).kind == "dungeons" or category.name:lower():find("dungeon", 1, true) then
            settings.categoryID = category.id
            return
        end
    end
    if list[1] then settings.categoryID = list[1].id end
end

local function CategoryKind()
    return CategoryInfo(settings.categoryID).kind
end

-- "low" (more than 2 levels short), "near" (1 or 2 short), "fits", "easy"
-- (above the top of its range), or nil when it has no levels.
local function Fit(low, high)
    if not (low and high) then return nil end
    local level = MyLevel()
    if level < low - 2 then return "low" end
    if level < low then return "near" end
    if level <= high then return "fits" end
    return "easy"
end

-- ── The ticked dungeons ─────────────────────────────────────────────────────
-- settings.picks holds what this character ticked, in every category. Other
-- characters' ticks wait in settings.charPicks: a level 60's raids are no use
-- to a level 20. They are kept under the character's GUID, never a name.

local function ClaimPicks()
    local me = Call(UnitGUID, "player")
    if IsSecret(me) or type(me) ~= "string" then return end
    local store = settings.charPicks
    if store.owner == me then return end
    if store.owner then
        local copy = {}
        for i, id in ipairs(settings.picks) do copy[i] = id end
        store[store.owner] = #copy > 0 and copy or nil
        wipe(settings.picks)
        if type(store[me]) == "table" then
            for i, id in ipairs(store[me]) do settings.picks[i] = id end
        end
        store[me] = nil
    end
    store.owner = me
end

local function IsPicked(id)
    for _, picked in ipairs(settings.picks) do
        if picked == id then return true end
    end
    return false
end

local function SetPicked(id, on)
    for i = #settings.picks, 1, -1 do
        if settings.picks[i] == id then table.remove(settings.picks, i) end
    end
    if on then settings.picks[#settings.picks + 1] = id end
end

-- The ticked ones in one category (the one on the page when none is named).
local function PickedIn(categoryID)
    local list = {}
    for _, activity in ipairs(GetActivities(categoryID or settings.categoryID)) do
        if IsPicked(activity.id) then list[#list + 1] = activity.id end
    end
    return list
end

local function ClearPicks(categoryID)
    for _, id in ipairs(PickedIn(categoryID)) do SetPicked(id, false) end
end

-- The names of some activities, for a line of text: three, then "+2".
local function NameList(ids, most, separator)
    local names = {}
    most = most or 3
    for i, id in ipairs(ids) do
        if i > most then break end
        names[#names + 1] = ActivityName(id, true)
    end
    local text = table.concat(names, separator or ", ")
    if #ids > most then text = text .. " +" .. (#ids - most) end
    return text
end

-- ── My roles ────────────────────────────────────────────────────────────────
-- The game keeps them, for each character: they are what it lists a player
-- with. ownRoles stands in on a client that does not answer.

local ownRoles, ownAt
local OWN_ROLES_FOR = 1.5    -- seconds: the game may take a moment to agree

local function RolesFrom(source)
    if type(source) ~= "table" then return nil end
    local roles = {
        TANK = Safe(source.tank) and true or false,
        HEALER = Safe(source.healer) and true or false,
        DAMAGER = Safe(source.dps) and true or false,
    }
    if roles.TANK or roles.HEALER or roles.DAMAGER then return roles end
    return nil
end

-- What my class can do at all.
local function ClassRoles()
    local tank, healer, damage = Call(UnitGetAvailableRoles, "player")
    if not (IsSecret(tank) or IsSecret(healer) or IsSecret(damage)) and (tank or healer or damage) then
        return { TANK = tank and true or false, HEALER = healer and true or false, DAMAGER = damage and true or false }
    end
    return { TANK = true, HEALER = true, DAMAGER = true }
end

-- The roles I play, or nil when none is chosen yet.
local function MyRoles()
    if ownAt and GetTime() - ownAt < OWN_ROLES_FOR then return ownRoles end
    return RolesFrom(Call(C_LFGListRoles and C_LFGListRoles.GetRoles)) or ownRoles
end

local function SetMyRole(role, on)
    local now = MyRoles() or {}
    local roles, any = {}, false
    for _, each in ipairs(ROLES) do
        roles[each] = now[each] and true or false
        if each == role then roles[each] = on and true or false end
        any = any or roles[each]
    end
    ownRoles, ownAt = any and roles or nil, GetTime()
    if C_LFGListRoles and C_LFGListRoles.SetRoles then
        pcall(C_LFGListRoles.SetRoles, { tank = roles.TANK, healer = roles.HEALER, dps = roles.DAMAGER })
    end
    Tell("listing")
    Tell("listnow")
end

-- A mage has one thing to choose: it is chosen already.
local function GuessRole()
    if MyRoles() then return end
    local can, only, count = ClassRoles(), nil, 0
    for _, role in ipairs(ROLES) do
        if can[role] then only, count = role, count + 1 end
    end
    if count == 1 then SetMyRole(only, true) end
end

-- "Healer", "Tank / Damage", or nil.
local function RoleWords(roles, separator, words)
    if not roles then return nil end
    words = words or { TANK = L["Tank"], HEALER = L["Healer"], DAMAGER = L["Damage"] }
    local list = {}
    for _, role in ipairs(ROLES) do
        if roles[role] then list[#list + 1] = words[role] end
    end
    return #list > 0 and table.concat(list, separator or " / ") or nil
end

-- ── The game's listings ─────────────────────────────────────────────────────

local results = {}           -- parsed listings of the last search
local byID = {}              -- their search result id -> the same entry
local leaders = {}           -- leader name -> { entry, at }, for the invite card
local searching, searchFailed, searchToken = false, false, 0
local lastSearch, lastAsked              -- when the game answered, when it was asked
local searchedCategory, resultsCategory  -- what was asked for, what the results are about
local cutShort = {}          -- categoryID -> true: its full list is too long for one answer
local askedFor               -- the activities asked for, as one text

-- Reads one listing. Given an entry it is filled again in place, so a row on
-- screen that shows it goes on showing the same one.
local function ParseResult(id, entry)
    local info = Call(C_LFGList.GetSearchResultInfo, id)
    if type(info) ~= "table" then return nil end
    entry = entry or { source = "native", id = id }
    entry.name = Safe(info.leaderName) or entry.name
    entry.numMembers = Number(Safe(info.numMembers)) or entry.numMembers or 1
    entry.delisted = Safe(info.isDelisted) and true or false
    entry.hasSelf = Safe(info.hasSelf) and true or false
    entry.comment = Safe(info.comment) or ""
    entry.age, entry.ageAt = Number(Safe(info.age)), GetTime()
    entry.playstyle = Safe(info.generalPlaystyle)
    entry.voice = Safe(info.voiceMode)
    entry.newbie = Safe(info.newPlayerFriendly) and true or false
    entry.friends = (Number(Safe(info.numBNetFriends)) or 0) + (Number(Safe(info.numCharFriends)) or 0)
    entry.guildmates = Number(Safe(info.numGuildMates)) or 0
    entry.isSolo = entry.numMembers <= 1

    entry.activityIDs = {}
    if type(info.activityIDs) == "table" then
        for _, activityID in ipairs(info.activityIDs) do
            local plain = Safe(activityID)
            if plain then entry.activityIDs[#entry.activityIDs + 1] = plain end
        end
    else
        entry.activityIDs[1] = Safe(info.activityID)
    end
    -- Room and roles go by the activities it is listed for.
    entry.size, entry.usesRoles = nil, false
    for _, activityID in ipairs(entry.activityIDs) do
        local size = ActivitySize(activityID)
        if size then entry.size = math.min(entry.size or size, size) end
        local about = ActivityInfo(activityID)
        local uses = about and Safe(about.useDungeonRoleExpectations)
        if uses or (uses == nil and entry.size == 5) then entry.usesRoles = true end
    end
    entry.full = entry.size ~= nil and entry.numMembers >= entry.size

    local leader = Call(C_LFGList.GetSearchResultLeaderInfo, id)
    if type(leader) == "table" then
        entry.name = entry.name or Safe(leader.name)
        entry.classFile = Safe(leader.classFilename) or entry.classFile
        entry.level = Number(Safe(leader.level)) or entry.level
        entry.roles = RolesFrom(leader.lfgRoles) or entry.roles
        entry.area = Safe(leader.areaName) or entry.area
    end

    entry.members = {}
    if C_LFGList.GetSearchResultPlayerInfo and entry.numMembers <= 40 then
        for i = 1, entry.numMembers do
            local member = Call(C_LFGList.GetSearchResultPlayerInfo, id, i)
            if type(member) == "table" then
                local m = {
                    name = Safe(member.name),
                    classFile = Safe(member.classFilename),
                    level = Number(Safe(member.level)),
                    role = Safe(member.assignedRole),
                    spec = Safe(member.specName),
                }
                entry.members[#entry.members + 1] = m
                if entry.isSolo then
                    entry.classFile = entry.classFile or m.classFile
                    entry.level = entry.level or m.level
                    entry.roles = entry.roles or RolesFrom(member.lfgRoles)
                end
            end
        end
    end

    entry.have, entry.remaining = nil, nil
    local counts = Call(C_LFGList.GetSearchResultMemberCounts, id)
    if type(counts) == "table" then
        entry.have, entry.remaining = {}, {}
        for _, role in ipairs(ROLES) do
            entry.have[role] = Number(Safe(counts[role]))
            entry.remaining[role] = Number(Safe(counts[role .. "_REMAINING"]))
        end
    end
    return entry
end

local function CollectResults()
    wipe(results)
    wipe(byID)
    sawSecret = false
    if not C_LFGList then return end
    local total, ids = Call(C_LFGList.GetFilteredSearchResults or C_LFGList.GetSearchResults)
    if type(ids) ~= "table" then return end
    local now = GetTime()
    for i, id in ipairs(ids) do
        local entry = ParseResult(id)
        if entry then
            entry.order = i
            results[#results + 1] = entry
            byID[id] = entry
            if entry.name then leaders[entry.name] = { entry = entry, at = now } end
        end
    end
    -- What they are about is read off the first one: the game's own window asks
    -- for its own categories, and its answers arrive here too.
    local first = results[1] and ActivityInfo(results[1].activityIDs[1])
    resultsCategory = first and Number(first.categoryID) or searchedCategory
    total = Number(total) or #ids
    if searchedCategory and math.max(total, #ids) >= K.SEARCH_FULL then cutShort[searchedCategory] = true end
    for name, kept in pairs(leaders) do
        if now - kept.at > K.LEADER_KEEP then leaders[name] = nil end
    end
end

-- One listing changed: read again in place. True when it is one of ours.
local function UpdateResult(id)
    if IsSecret(id) then return false end
    local entry = byID[id]
    if not entry then return false end
    if not ParseResult(id, entry) then entry.delisted = true end
    return true
end

local function EachResult() return results end

-- The listing (at most K.LEADER_KEEP old) of a leader by this name.
local function RememberedLeader(name)
    local short, now = ShortName(name), GetTime()
    for leader, kept in pairs(leaders) do
        if (leader == name or ShortName(leader) == short) and now - kept.at <= K.LEADER_KEEP then
            return kept.entry
        end
    end
    return nil
end

-- True when the game's finder can be asked, else false and why not.
local function CanSearch()
    if not HasFinder() then return false, L["This client has no group search. Chat posts still show."] end
    if MyLevel() < K.MIN_LEVEL then
        return false, L["The game's group finder opens at level 10. Chat posts still show."]
    end
    return true
end

-- What to ask the game for: everything in the category, so the list beside it
-- can say how many groups each dungeon has. Only where that is too long for one
-- answer are the ticked ones asked for by themselves.
local function SearchIds()
    local ids = cutShort[settings.categoryID] and PickedIn() or {}
    if #ids == 0 then
        for _, activity in ipairs(GetActivities(settings.categoryID)) do ids[#ids + 1] = activity.id end
    end
    return ids, table.concat(ids, ",")
end

-- ⚠ Only ever called straight from a click: see the note at the top.
local function Search(quiet)
    local can, why = CanSearch()
    if not can then
        if not quiet then Say(why) end
        return
    end
    EnsureCategory()
    local categoryID = settings.categoryID
    if not categoryID then
        if not quiet then Say(L["The game offers no group categories right now."]) end
        return
    end
    local ids, asText = SearchIds()
    searchedCategory, lastAsked, askedFor = categoryID, GetTime(), asText
    searching = pcall(C_LFGList.Search, categoryID, 0, 0, nil, false, nil, ids)
    searchFailed = not searching
    searchToken = searchToken + 1
    local token = searchToken
    if searching then
        C_Timer.After(K.SEARCH_TIMEOUT, function()
            if searching and searchToken == token then
                searching, searchFailed = false, true
                Tell("listnow")
            end
        end)
    end
    Tell("listnow")
end

-- Asks again when what is shown is old or about something else. Every click
-- that may search calls this, so the list stays fresh without a thought.
-- ⚠ From a click only, the same as Search.
local function SearchIfStale()
    if not running or not CanSearch() then return end
    EnsureCategory()
    local now = GetTime()
    local _, asText = SearchIds()
    if searchedCategory == settings.categoryID and askedFor == asText then
        if searching or (lastAsked and now - lastAsked < K.SEARCH_GAP) then return end
        if lastSearch and resultsCategory == settings.categoryID and now - lastSearch < K.SEARCH_STALE then return end
    end
    Search(true)
end

-- The game answered.
local function SearchDone(ok)
    searching, searchFailed = false, not ok
    if ok then
        lastSearch = GetTime()
        CollectResults()
    end
end

local function SearchState()
    return {
        searching = searching,
        failed = searchFailed,
        age = lastSearch and resultsCategory == settings.categoryID and GetTime() - lastSearch or nil,
        secret = sawSecret,
    }
end

local function ForgetResults()
    wipe(results)
    wipe(byID)
    searching, searchFailed, lastSearch, lastAsked, askedFor = false, false, nil, nil, nil
end

-- "Relaxed", "Competitive" and so on, in the game's own words.
local function StyleName(index)
    if type(index) ~= "number" or index <= 0 then return nil end
    local text = Call(GetGeneralPlaystyleString, index)
    if type(text) == "string" and not IsSecret(text) and text ~= "" then return text end
    return nil
end

-- ── Handed to the files after this one ──────────────────────────────────────

Private.DEFAULTS, Private.K, Private.ROLES = DEFAULTS, K, ROLES
Private.ROLE_FIELD, Private.EXPECTED, Private.DISCORD = ROLE_FIELD, EXPECTED, DISCORD
Private.DUNGEONS, Private.QUESTION = DUNGEONS, QUESTION
Private.OnSettings, Private.Bind = OnSettings, Bind
Private.IsRunning, Private.SetRunning = IsRunning, SetRunning
Private.On, Private.Tell = On, Tell
Private.IsSecret, Private.Safe, Private.Call, Private.Ask, Private.Number, Private.Say = IsSecret, Safe, Call, Ask, Number, Say
Private.MyLevel, Private.MyClass = MyLevel, MyClass
Private.ClassColoured, Private.ClassOfGUID = ClassColoured, ClassOfGUID
Private.AgeText, Private.ShortName = AgeText, ShortName
Private.InGroup, Private.InRaid, Private.CanInvite, Private.CanList = InGroup, InRaid, CanInvite, CanList
Private.GroupSize, Private.GroupIsFull = GroupSize, GroupIsFull
Private.PlaySoundSetting = PlaySoundSetting
Private.RoleMark, Private.RoleTexture = RoleMark, RoleTexture
Private.ClassMark, Private.ClassTexture = ClassMark, ClassTexture
Private.DungeonArt = DungeonArt
Private.CategoryInfo, Private.CategoryKind, Private.CategoryName = CategoryInfo, CategoryKind, CategoryName
Private.GetCategories, Private.GetActivities, Private.EnsureCategory = GetCategories, GetActivities, EnsureCategory
Private.ForgetActivities = ForgetActivities
Private.ActivityInfo, Private.ActivityName, Private.ActivityLevels = ActivityInfo, ActivityName, ActivityLevels
Private.ActivitySize, Private.DungeonsOf, Private.Fit = ActivitySize, DungeonsOf, Fit
Private.ClaimPicks, Private.IsPicked, Private.SetPicked = ClaimPicks, IsPicked, SetPicked
Private.PickedIn, Private.ClearPicks, Private.NameList = PickedIn, ClearPicks, NameList
Private.RolesFrom, Private.ClassRoles, Private.MyRoles = RolesFrom, ClassRoles, MyRoles
Private.SetMyRole, Private.GuessRole, Private.RoleWords = SetMyRole, GuessRole, RoleWords
Private.EachResult, Private.UpdateResult, Private.RememberedLeader = EachResult, UpdateResult, RememberedLeader
Private.CanSearch, Private.Search, Private.SearchIfStale = CanSearch, Search, SearchIfStale
Private.SearchDone, Private.SearchState, Private.ForgetResults = SearchDone, SearchState, ForgetResults
Private.HasFinder, Private.StyleName = HasFinder, StyleName
