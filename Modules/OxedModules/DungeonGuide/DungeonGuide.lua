-- ============================================================================
-- Dungeon Guide (built-in OxedHub module, WoW Forever only)
-- A handbook of Forever's dungeons and raids in the game's own look, laid out
-- like a field guide: tabs for dungeons and raids, a parchment page of cards
-- turned a page at a time; a dungeon's card opens its levels, a map pin for
-- the entrance and its bosses, and a boss's card opens its loot.
--
-- Everything is read, nothing is copied in:
--   * the game's Encounter Journal: names, descriptions, pictures, bosses,
--     boss portraits and loot, in the client's own language;
--   * the game's group finder: level ranges, also in the client's language;
--   * LevelingFindsData (Map Genie, used with permission): level ranges and
--     the entrance position, through OxedHub.LevelingFindsMap;
--   * ForeverGuide.lua (generated): every dungeon's bosses, loot and drop
--     chances, boss abilities and tactics, tips, entrance directions and
--     dangerous trash, so the guide works with no other addon;
--   * ForeverLoot.lua (generated): bosses and loot of Forever's own new
--     dungeons and raids that ForeverGuide.lua does not have;
--   * AtlasLoot Forever, when the player has it installed: bosses, their
--     portraits and loot of the original dungeons too (Forever's own journal
--     is empty). Its tables are read in place at run time, never copied into
--     OxedHub: the original dungeons' lists are GPL and stay in AtlasLoot.
--
-- ⚠ Selecting a journal instance changes what Blizzard's own Adventure Guide
--   shows, so nothing is read while that window is open.
-- ⚠ The window is not protected: it holds no secure buttons and is safe to
--   open, fill and move in combat. Only loading Blizzard's journal addon
--   waits for the end of combat.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local PREFIX = "|cff33ff99OxedHub Dungeon Guide:|r "
local ICON = "Interface\\Icons\\INV_Misc_Book_11"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local COLS, ROWS = 3, 5        -- cards on one page of the grid

-- Ink on parchment.
local INK   = { 0.24, 0.14, 0.05 }
local LABEL = { 0.48, 0.36, 0.22 }
local GOOD  = { 0.10, 0.45, 0.10 }
local BAD   = { 0.62, 0.12, 0.05 }
local WARN  = { 0.70, 0.38, 0.02 }
local DULL  = { 0.42, 0.38, 0.32 }

local DEFAULTS = {
    enabled       = false,  -- off until the player switches it on
    minimapButton = true,
    show          = "dungeons", -- the tab last open: "dungeons" or "raids"
    fitsOnly      = false,  -- only what suits the character's level
    myClass       = true,   -- loot: only what the character's class can use
    showNotes     = true,   -- the tactics sheet beside the page
    bisAhead      = 10,     -- BiS page: how many levels above the character to plan for
    point = "CENTER", x = 0, y = 0,
}

local settings
local running = false
local window, optionsWindow, minimapIcon
local Refresh, ShowOptions, MinimapIcon, Toggle   -- forward declared
local StepAhead                                    -- forward declared
local events = CreateFrame("Frame")

-- ── Helpers ─────────────────────────────────────────────────────────────────

local function Secret(v) return issecretvalue and issecretvalue(v) or false end

-- Calls a function that may be missing or may throw. Nothing on either.
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local res = { pcall(fn, ...) }
    if not res[1] then return nil end
    return unpack(res, 2)
end

local function Plain(v)
    if Secret(v) then return nil end
    return v
end

local function PlayerLevel()
    local lv = Plain(Call(UnitLevel, "player"))
    return type(lv) == "number" and lv or nil
end

local function PlayerClassID()
    local _, _, id = Call(UnitClass, "player")
    id = Plain(id)
    return type(id) == "number" and id or nil
end

-- A name as a key for matching: lower case, no spaces, no punctuation, no
-- leading "The". Letters outside ASCII are kept as they are, so a Russian or
-- German name still has a key.
local function Key(s)
    if type(s) ~= "string" or Secret(s) then return nil end
    s = s:lower()
    s = s:gsub("^the ", "")
    s = s:gsub("[%s%p]", "")
    if s == "" then return nil end
    return s
end

local function Ink(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function Data() return OxedHub.LevelingFindsData or {} end

local function JournalBusy()
    return EncounterJournal ~= nil and EncounterJournal.IsShown ~= nil and EncounterJournal:IsShown()
end

local function HasJournal()
    return type(EJ_GetInstanceByIndex) == "function" and type(EJ_GetInstanceInfo) == "function"
        and type(EJ_SelectInstance) == "function" and type(EJ_GetEncounterInfoByIndex) == "function"
end

-- ── Where a dungeon stands for this character ───────────────────────────────

-- "low" (more than 2 levels short), "near" (1-2 short), "fits", "easy"
-- (above the top of the range) or nil when either level is unknown.
local function Fit(e)
    local lv = PlayerLevel()
    if not (lv and e.min and e.max) then return nil end
    if lv < e.min - 2 then return "low" end
    if lv < e.min then return "near" end
    if lv <= e.max then return "fits" end
    return "easy"
end

local FIT_TEXT = { low = "Too low", near = "Almost", fits = "Your level", easy = "Too easy" }
local FIT_PAGE = { low = BAD, near = WARN, fits = GOOD, easy = DULL }

-- ── The dungeons, from the journal, the group finder and Map Genie ──────────

-- Instance map ids of the original dungeons and raids, with their English
-- names, so Map Genie's English rows still find their journal entry on a
-- client in another language. Forever's own new dungeons are matched by name.
local CLASSIC_NAMES = {
    [389] = "Ragefire Chasm",     [43]  = "Wailing Caverns",      [36]  = "The Deadmines",
    [33]  = "Shadowfang Keep",    [34]  = "The Stockade",         [48]  = "Blackfathom Deeps",
    [90]  = "Gnomeregan",         [47]  = "Razorfen Kraul",       [129] = "Razorfen Downs",
    [189] = "Scarlet Monastery",  [70]  = "Uldaman",              [209] = "Zul'Farrak",
    [349] = "Maraudon",           [109] = "Temple of Atal'Hakkar", [230] = "Blackrock Depths",
    [229] = "Blackrock Spire",    [429] = "Dire Maul",            [329] = "Stratholme",
    [289] = "Scholomance",        [249] = "Onyxia's Lair",        [309] = "Zul'Gurub",
    [409] = "Molten Core",        [469] = "Blackwing Lair",       [509] = "Ruins of Ahn'Qiraj",
    [531] = "Temple of Ahn'Qiraj", [533] = "Naxxramas",
}

local entries = {}      -- every dungeon and raid, sorted by level
local built = false
local saved = {}        -- Key(name) -> { index, progress, total, diff }

local function ReadSaved()
    wipe(saved)
    local n = Plain(Call(GetNumSavedInstances))
    if type(n) ~= "number" then return end
    for i = 1, n do
        local name, _, _, _, locked, _, _, _, _, diffName, numEnc, progress = Call(GetSavedInstanceInfo, i)
        local k = Key(Plain(name))
        if k and Plain(locked) then
            saved[k] = {
                index = i,
                total = type(numEnc) == "number" and numEnc or nil,
                progress = type(progress) == "number" and progress or nil,
                diff = type(diffName) == "string" and diffName or nil,
            }
        end
    end
end

-- Bosses already killed this lockout, by Key(boss name).
local function KilledBosses(e)
    local out = {}
    local s = saved[e.key or ""]
    if not (s and s.index and s.total) then return out end
    for b = 1, s.total do
        local bossName, _, isKilled = Call(GetSavedInstanceEncounterInfo, s.index, b)
        local k = Key(Plain(bossName))
        if k and Plain(isKilled) then out[k] = true end
    end
    return out
end

-- ── AtlasLoot Forever, when the player has it installed ─────────────────────
-- Forever's own journal is empty, but AtlasLoot Forever lists every boss and
-- its loot, Forever's new dungeons included. Its tables are read where they
-- are, while it is installed; nothing of it is copied into OxedHub.

local AL_MODULE = "AtlasLootClassic_DungeonsAndRaids"
local atlasAsked = false
local builtWithAtlas = false

-- AtlasLoot's store of dungeons and raids, or nil. With ask, AtlasLoot is
-- asked once to load that module (it waits for the end of combat itself);
-- the list is built again when it arrives.
local function AtlasStore(ask)
    local AL = rawget(_G, "AtlasLoot")
    if type(AL) ~= "table" or type(AL.ItemDB) ~= "table" or type(AL.ItemDB.Storage) ~= "table" then return nil end
    local store = AL.ItemDB.Storage[AL_MODULE]
    if type(store) == "table" then return store end
    if ask and not atlasAsked and type(AL.Loader) == "table" and type(AL.Loader.LoadModule) == "function" then
        atlasAsked = true
        pcall(AL.Loader.LoadModule, AL.Loader, AL_MODULE, function()
            -- Never rebuild inside AtlasLoot's own call: wait a frame.
            C_Timer.After(0, function()
                built = false
                Refresh()
            end)
        end)
    end
    return nil
end

-- A name without AtlasLoot's inline icons and colours.
local function CleanName(s)
    if type(s) ~= "string" or Secret(s) then return nil end
    s = s:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:match("^%s*(.-)%s*$")
    if s == "" then return nil end
    return s
end

local ATLAS_SKIP = { WorldBosses = true }

-- Forever's own dungeons from ForeverLoot.lua, shaped like AtlasLoot's
-- entries so the same code reads both. Used when AtlasLoot is not there.
-- ForeverGuide.lua (every dungeon, originals included) comes first;
-- ForeverLoot.lua adds any dungeon it does not have.
local ownContents
local function OwnContents()
    if ownContents then return ownContents end
    ownContents = {}
    local have = {}
    local function Add(d, forever)
        if type(d) ~= "table" or type(d.name) ~= "string" then return end
        local key = Key(d.name)
        if not key or have[key] then return end
        have[key] = true
        local items = {}
        for _, b in ipairs(d.bosses or {}) do
            local rows = {}
            local chance = type(b.chance) == "table" and b.chance or nil
            for i, id in ipairs(b.items or {}) do rows[i] = { i, id, chance and chance[id] or nil } end
            local lv = b.level and tonumber(b.level) or nil
            items[#items + 1] = { name = b.name, specialType = b.rare and "rare" or nil, ExtraList = b.trash or nil,
                                  Level = lv, [1] = rows }
        end
        ownContents[#ownContents + 1] = {
            id = d.id, content = { items = items, LoadDifficulty = 1 }, own = true,
            name = d.name, key = key, raid = d.raid and true or false, forever = forever,
            min = d.min, max = d.max,
        }
    end
    for _, d in ipairs(OxedHub.DungeonGuideBook or {}) do Add(d, d.new and true or false) end
    for _, d in ipairs(OxedHub.DungeonGuideForever or {}) do Add(d, true) end
    return ownContents
end

-- ── Tips, entrance directions, tactics and abilities (ForeverGuide.lua) ─────
-- Matched by name, so they show whichever list the bosses came from.

local bookDungeons, bookBosses
local function BookIndex()
    if bookDungeons then return end
    bookDungeons, bookBosses = {}, {}
    for _, d in ipairs(OxedHub.DungeonGuideBook or {}) do
        local k = type(d) == "table" and Key(d.name)
        if k then
            bookDungeons[k] = d
            for _, b in ipairs(d.bosses or {}) do
                local bk = Key(b.name)
                if bk and not bookBosses[bk] then bookBosses[bk] = b end
            end
        end
    end
end

-- The guide's pages for a dungeon: one, or every wing of it.
local function BookFor(e)
    BookIndex()
    local out = {}
    if e.key and bookDungeons[e.key] then out[1] = bookDungeons[e.key] end
    for _, a in ipairs(e.atlas or {}) do
        local d = a.key and bookDungeons[a.key]
        if d and d ~= out[1] then out[#out + 1] = d end
    end
    return out
end

local function BookBoss(b)
    BookIndex()
    return b and b.key and bookBosses[b.key] or nil
end

-- Every dungeon and raid AtlasLoot lists, sorted by level; without
-- AtlasLoot, Forever's own dungeons from ForeverLoot.lua.
local function AtlasContents()
    local store = AtlasStore(false)
    if not store then return OwnContents() end
    local function TypeName(c) return (Call(c.GetContentType, c)) end
    -- AtlasLoot's type names are translated; learn them from known entries.
    local raidTypes, dungeonTypes = { ["Forever Raids"] = true }, { ["Forever Dungeons"] = true }
    for _, sample in ipairs({ "MoltenCore", "Zul'Gurub", "Naxxramas" }) do
        local c = rawget(store, sample)
        local t = type(c) == "table" and TypeName(c)
        if t then raidTypes[t] = true end
    end
    local sample = rawget(store, "TheDeadmines")
    local dt = type(sample) == "table" and TypeName(sample)
    if dt then dungeonTypes[dt] = true end

    local out = {}
    for id, c in pairs(store) do
        if type(id) == "string" and id:sub(1, 2) ~= "__" and type(c) == "table" and type(c.items) == "table"
            and not ATLAS_SKIP[id] then
            local t = TypeName(c)
            local raid = (t and raidTypes[t]) and true or false
            if raid or (t and dungeonTypes[t]) then
                local name = CleanName(Call(c.GetName, c, true)) or CleanName(c.name)
                if name then
                    local lr = type(c.LevelRange) == "table" and c.LevelRange or nil
                    out[#out + 1] = {
                        id = id, content = c, name = name, key = Key(name), raid = raid,
                        forever = (t == "Forever Raids" or t == "Forever Dungeons"),
                        area = type(c.MapID) == "number" and CleanName(Call(C_Map and C_Map.GetAreaInfo, c.MapID)) or nil,
                        instanceID = type(c.InstanceID) == "number" and c.InstanceID or nil,
                        min = lr and type(lr[2]) == "number" and lr[2] or nil,
                        max = lr and type(lr[3]) == "number" and lr[3] or nil,
                    }
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local la, lb = a.min or 999, b.min or 999
        if la ~= lb then return la < lb end
        return a.id < b.id
    end)
    return out
end

-- A dungeon's bosses as AtlasLoot lists them, over all its wings.
local function AtlasBosses(e)
    if e.atlasBosses then return e.atlasBosses end
    -- Forever's remade version of a dungeon (Onyxia's Lair) replaces the
    -- original; wings of one dungeon (Scarlet Monastery) are all kept.
    local anyForever = false
    for _, a in ipairs(e.atlas) do
        if a.forever then anyForever = true end
    end
    local use = {}
    for _, a in ipairs(e.atlas) do
        if a.forever or not anyForever then use[#use + 1] = a end
    end
    local list = {}
    local several = #use > 1
    local number = 0
    for _, a in ipairs(use) do
        for i, boss in ipairs(a.content.items) do
            -- A list with its own TableType (tier sets, keys) holds set
            -- numbers or other things that are not one boss's items.
            local name = type(boss) == "table" and boss.TableType == nil and CleanName(boss.name)
            if name then
                -- Lists that are not a boss (trash, quest rewards, sets) are
                -- kept, but not counted as bosses.
                local extra = boss.ExtraList and true or false
                if not extra then number = number + 1 end
                local disp = type(boss.DisplayIDs) == "table" and type(boss.DisplayIDs[1]) == "table"
                    and boss.DisplayIDs[1][1] or nil
                local lv = boss.Level
                if type(lv) == "table" and type(lv[1]) == "number" and type(lv[2]) == "number" then
                    lv = ("%d-%d"):format(lv[1], lv[2])
                elseif type(lv) == "number" then
                    lv = tostring(lv)
                else
                    lv = nil
                end
                local wing = several and a.name or nil
                if wing then wing = wing:match(" %- (.+)$") or wing end
                list[#list + 1] = {
                    name = name, key = Key(name),
                    display = type(disp) == "number" and disp or nil,
                    level = lv, rare = boss.specialType == "rare", wing = wing,
                    extra = extra, number = not extra and number or nil,
                    atlas = a, atlasIndex = i,
                }
            end
        end
    end
    e.atlasBosses = list
    return list
end

-- Item ids a boss drops, as AtlasLoot lists them.
local function AtlasItems(b)
    local a = b.atlas
    local AL = rawget(_G, "AtlasLoot")
    local tbl
    if not a.own and type(AL) == "table" and type(AL.ItemDB) == "table" and AL.ItemDB.GetItemTable then
        tbl = Call(AL.ItemDB.GetItemTable, AL.ItemDB, AL_MODULE, a.id, b.atlasIndex, a.content.LoadDifficulty)
    end
    if type(tbl) ~= "table" then
        local boss = a.content.items[b.atlasIndex]
        tbl = type(boss) == "table" and boss[a.content.LoadDifficulty] or nil
        if type(tbl) ~= "table" and type(boss) == "table" then
            for k, v in pairs(boss) do
                if type(k) == "number" and type(v) == "table" then tbl = v break end
            end
        end
    end
    local list, got = {}, {}
    for _, row in ipairs(type(tbl) == "table" and tbl or {}) do
        local id = type(row) == "table" and row[2] or nil
        if type(id) == "string" then id = tonumber(id:match("^(%d+)")) end
        if type(id) == "number" and id > 0 and not got[id] then
            got[id] = true
            local chance = a.own and type(row[3]) == "number" and row[3] or nil
            list[#list + 1] = { itemID = id, chance = chance }
        end
    end
    return list
end

-- Whether the character's class can use an item at all (wear the armour,
-- wield the weapon). Anything it cannot tell about passes.
local ARMOR_MAX = { [1] = 4, [2] = 4, [3] = 3, [4] = 2, [5] = 1, [6] = 4, [7] = 3, [8] = 1, [9] = 1, [11] = 2 }
local SHIELD_CLASSES = { [1] = true, [2] = true, [7] = true }
local RELIC_CLASS = { [7] = 2, [8] = 11, [9] = 7, [10] = 6 }   -- libram, idol, totem, sigil
local function Set(...)
    local t = {}
    for i = 1, select("#", ...) do t[select(i, ...)] = true end
    return t
end
local WEAPONS = {                 -- weapon subclasses each class can learn
    [1]  = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),   -- warrior
    [2]  = Set(0, 1, 4, 5, 6, 7, 8),                             -- paladin
    [3]  = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),         -- hunter
    [4]  = Set(2, 3, 4, 7, 13, 15, 16, 18),                      -- rogue
    [5]  = Set(4, 10, 15, 19),                                   -- priest
    [6]  = Set(0, 1, 4, 5, 6, 7, 8),                             -- death knight
    [7]  = Set(0, 1, 4, 5, 10, 13, 15),                          -- shaman
    [8]  = Set(7, 10, 15, 19),                                   -- mage
    [9]  = Set(7, 10, 15, 19),                                   -- warlock
    [11] = Set(4, 5, 6, 10, 13, 15),                             -- druid
}
local function UsableByClass(itemID, classID)
    if not classID then return true end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local _, _, _, equipLoc, _, itemClass, subClass = Call(fn, itemID)
    if type(itemClass) ~= "number" or type(subClass) ~= "number" then return true end
    if itemClass == 4 then                                       -- armour
        if equipLoc == "INVTYPE_CLOAK" or subClass == 0 then return true end
        if subClass >= 1 and subClass <= 4 then return subClass <= (ARMOR_MAX[classID] or 4) end
        if subClass == 6 then return SHIELD_CLASSES[classID] or false end
        if RELIC_CLASS[subClass] then return RELIC_CLASS[subClass] == classID end
        return true
    elseif itemClass == 2 then                                   -- weapons
        local allowed = WEAPONS[classID]
        if not allowed or subClass == 14 or subClass == 20 then return true end
        return allowed[subClass] or false
    end
    return true
end

local function BuildEntries()
    wipe(entries)
    local byKey, byMap = {}, {}
    local journalCount = 0
    -- With Blizzard's journal open nothing is read from it; the list is
    -- built again on the next draw instead of being kept without it.
    local journalWaits = HasJournal() and JournalBusy()

    local function Index(e)
        if e.key and not byKey[e.key] then byKey[e.key] = e end
        if e.mapID and not byMap[e.mapID] then byMap[e.mapID] = e end
    end

    -- 1. The journal: every instance of every tier, dungeons then raids.
    if HasJournal() and not JournalBusy() then
        local prevTier = Call(EJ_GetCurrentTier)
        local tiers = Call(EJ_GetNumTiers)
        if type(tiers) ~= "number" or tiers < 1 then tiers = 1 end
        local seen = {}
        for tier = 1, tiers do
            if EJ_SelectTier then Call(EJ_SelectTier, tier) end
            for _, isRaid in ipairs({ false, true }) do
                for i = 1, 200 do
                    local id, name = Call(EJ_GetInstanceByIndex, i, isRaid)
                    if not id then break end
                    if not seen[id] and type(name) == "string" then
                        seen[id] = true
                        local _, desc, bg, button, lore, _, _, _, _, mapID = Call(EJ_GetInstanceInfo, id)
                        local e = {
                            name = name, raid = isRaid, journalID = id, key = Key(name),
                            desc = type(desc) == "string" and desc or nil,
                            image = button or bg or lore,
                            mapID = type(mapID) == "number" and mapID or nil,
                        }
                        entries[#entries + 1] = e
                        Index(e)
                        journalCount = journalCount + 1
                    end
                end
            end
        end
        if prevTier and EJ_SelectTier then Call(EJ_SelectTier, prevTier) end
    end

    -- 2. Map Genie's list (English): levels and the entrance. A row with no
    --    journal entry becomes an entry of its own, but only on an English
    --    client or with no journal at all: elsewhere it would sit beside the
    --    same dungeon under its translated name.
    local english = (Call(GetLocale) or "enUS"):find("^en") ~= nil
    local classicByKey = {}
    for mapID, en in pairs(CLASSIC_NAMES) do classicByKey[Key(en)] = mapID end
    for _, d in ipairs(Data().dungeons or {}) do
        if type(d) == "table" and type(d[1]) == "string" then
            local k = Key(d[1])
            local e = k and byKey[k]
            if not e and k and classicByKey[k] then e = byMap[classicByKey[k]] end
            if e then
                e.mg = d
                e.min, e.max = e.min or d[2], e.max or d[3]
            elseif english or journalCount == 0 then
                e = { name = d[1], raid = d[4] and true or false, key = k, mg = d, min = d[2], max = d[3],
                      mapID = k and classicByKey[k] or nil }
                entries[#entries + 1] = e
                Index(e)
            end
        end
    end

    -- 3. AtlasLoot, when installed: bosses and loot, and Forever's own
    --    dungeons. Matched by instance id, by name, or as a wing of a listed
    --    dungeon ("Dire Maul East" of "Dire Maul"). Wings of one dungeon
    --    become one entry.
    local atlasList = AtlasContents()
    builtWithAtlas = AtlasStore(false) ~= nil
    for _, a in ipairs(atlasList) do
        local e = (a.instanceID and byMap[a.instanceID]) or (a.key and byKey[a.key])
            or (a.area and byKey[Key(a.area) or ""])
        if not e and a.key then
            for k, cand in pairs(byKey) do
                if #k >= 6 and cand.raid == a.raid and a.key:sub(1, #k) == k then
                    e = cand
                    break
                end
            end
        end
        if e then
            e.atlas = e.atlas or {}
            e.atlas[#e.atlas + 1] = a
            -- No journal entry: the client's own name from the map, so a
            -- German or Russian client reads its own language.
            if not english and not e.journalID and a.area then e.name = a.area end
            if not e.min and a.min then e.min, e.max = a.min, a.max end
        else
            e = { name = a.area or a.name, raid = a.raid, key = Key(a.area) or a.key, mapID = a.instanceID,
                  min = a.min, max = a.max, atlas = { a } }
            entries[#entries + 1] = e
            Index(e)
        end
    end

    -- 4. The group finder: the game's own level ranges, preferred to the
    --    map's. Matched by instance map id, else by name.
    if C_LFGList and C_LFGList.GetAvailableCategories then
        local cats = Call(C_LFGList.GetAvailableCategories)
        for _, cat in ipairs(type(cats) == "table" and cats or {}) do
            local acts = Call(C_LFGList.GetAvailableActivities, cat)
            for _, act in ipairs(type(acts) == "table" and acts or {}) do
                local info = Call(C_LFGList.GetActivityInfoTable, act)
                if type(info) == "table" then
                    local lo = Plain(info.minLevelSuggestion) or Plain(info.minLevel)
                    local hi = Plain(info.maxLevelSuggestion) or Plain(info.maxLevel)
                    local mapID = Plain(info.mapID)
                    local e = (type(mapID) == "number" and byMap[mapID])
                        or byKey[Key(Plain(info.fullName)) or ""]
                        or byKey[Key(Plain(info.shortName)) or ""]
                    if e and type(lo) == "number" and lo > 0 and type(hi) == "number" and hi >= lo then
                        e.min, e.max = lo, hi
                    end
                end
            end
        end
    end

    table.sort(entries, function(a, b)
        local la, lb = a.min or 999, b.min or 999
        if la ~= lb then return la < lb end
        if a.raid ~= b.raid then return not a.raid end
        return a.name < b.name
    end)
    built = not journalWaits
end

-- ── Bosses and loot from the journal ────────────────────────────────────────

-- The game's journal first; AtlasLoot where the journal has nothing.
local function ReadBosses(e)
    if e.bosses then return e.bosses end
    local why = "none"
    if e.journalID and HasJournal() then
        if JournalBusy() then
            why = "busy"
        elseif pcall(EJ_SelectInstance, e.journalID) then
            local list = {}
            for i = 1, 40 do
                local name, desc, encounterID = Call(EJ_GetEncounterInfoByIndex, i, e.journalID)
                if type(name) ~= "string" then break end
                local b = { name = name, desc = type(desc) == "string" and desc or nil, encounterID = encounterID, key = Key(name) }
                if EJ_GetCreatureInfo and encounterID then
                    local _, _, _, displayInfo, iconImage = Call(EJ_GetCreatureInfo, 1, encounterID)
                    b.display = type(displayInfo) == "number" and displayInfo or nil
                    b.iconImage = iconImage
                end
                list[#list + 1] = b
            end
            if #list > 0 then
                e.bosses = list
                return list
            end
        end
    end
    if e.atlas then
        local list = AtlasBosses(e)
        if #list > 0 then
            e.bosses = list
            return list
        end
    end
    return nil, why
end

local function LootCount()
    if C_EncounterJournal and C_EncounterJournal.GetNumLoot then
        local n = Call(C_EncounterJournal.GetNumLoot)
        if type(n) == "number" then return n end
    end
    local n = Call(EJ_GetNumLoot)
    return type(n) == "number" and n or 0
end

local function LootItem(i)
    if C_EncounterJournal and C_EncounterJournal.GetLootInfoByIndex then
        local info = Call(C_EncounterJournal.GetLootInfoByIndex, i)
        if type(info) == "table" and info.itemID then return info.itemID, info.link end
    end
    local itemID, _, _, _, _, _, link = Call(EJ_GetLootInfoByIndex, i)
    if type(itemID) == "number" then return itemID, link end
    return nil
end

-- Item ids a boss drops, for the character's class or for everyone. Kept per
-- boss and filter; names and icons are looked up when drawn, since the game
-- may not have them yet.
local function ReadLoot(e, b)
    -- AtlasLoot's lists hold every class; DrawLoot filters them.
    if b.atlas then
        b.atlasLoot = b.atlasLoot or AtlasItems(b)
        return b.atlasLoot
    end
    local filter = settings.myClass and (PlayerClassID() or 0) or 0
    b.loot = b.loot or {}
    if b.loot[filter] then return b.loot[filter] end
    if not (e.journalID and b.encounterID and HasJournal() and EJ_SelectEncounter) then return nil, "none" end
    if JournalBusy() then return nil, "busy" end

    -- The journal's own class filter is changed for the read and put back.
    local prevClass, prevSpec = Call(EJ_GetLootFilter)
    if EJ_SetLootFilter then Call(EJ_SetLootFilter, filter, 0) end
    local list = {}
    if pcall(EJ_SelectInstance, e.journalID) and pcall(EJ_SelectEncounter, b.encounterID) then
        local got = {}
        for i = 1, LootCount() do
            local itemID, link = LootItem(i)
            if itemID and not got[itemID] then
                got[itemID] = true
                list[#list + 1] = { itemID = itemID, link = link }
            end
        end
    end
    if EJ_SetLootFilter then
        if type(prevClass) == "number" then
            Call(EJ_SetLootFilter, prevClass, type(prevSpec) == "number" and prevSpec or 0)
        elseif EJ_ResetLootFilter then
            Call(EJ_ResetLootFilter)
        end
    end
    -- An empty answer may only mean the journal had not loaded it yet.
    if #list > 0 then b.loot[filter] = list end
    return list
end

local function ItemInfo(itemID)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality, _, reqLevel, _, subType, _, equipLoc, icon = Call(fn, itemID)
    if not name then
        if C_Item and C_Item.RequestLoadItemDataByID then Call(C_Item.RequestLoadItemDataByID, itemID) end
        local instIcon = select(5, Call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, itemID))
        return nil, nil, nil, nil, nil, nil, instIcon
    end
    return name, link, quality, reqLevel, subType, equipLoc, icon
end

-- Quality colours are made for a dark background: on parchment white and grey
-- would vanish and green would be faint. Poor and common items are written in
-- ink, the rest a shade darker than usual.
local function QualityColour(q)
    if type(q) == "number" and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
        local c = ITEM_QUALITY_COLORS[q]
        return c.r * 0.72, c.g * 0.72, c.b * 0.72
    end
    return INK[1], INK[2], INK[3]
end

-- ── The map pin ─────────────────────────────────────────────────────────────

local function PinEntrance(e)
    local map = OxedHub.LevelingFindsMap
    local loc = map and e.mg and map.LocateDungeon(e.mg)
    if not loc then
        print(PREFIX .. L["No map position for this dungeon on this client."])
        return
    end
    local mapID, x, y = loc.zone or loc.cont, loc.zx or loc.x, loc.zy or loc.y
    local placed = OxedHub:SetMapPin(mapID, x, y)
    local where = loc.zoneName and ("%s %.1f, %.1f"):format(loc.zoneName, x * 100, y * 100) or e.name
    if placed then
        print(PREFIX .. (L["Pin placed at the entrance: %s"]):format(e.name .. ", " .. where))
        OxedHub:ShowWorldMap(mapID)
    else
        print(PREFIX .. (L["The entrance is at %s"]):format(where))
    end
end

local function OpenAdventureGuide(e)
    if not EncounterJournal then
        if InCombatLockdown() then
            print(PREFIX .. L["The Adventure Guide opens after combat."])
            return
        end
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        Call(load, "Blizzard_EncounterJournal")
    end
    if EncounterJournal_OpenJournal and e.journalID then
        pcall(EncounterJournal_OpenJournal, nil, e.journalID)
    elseif ToggleEncounterJournal then
        pcall(ToggleEncounterJournal)
    end
end

-- ── The window ──────────────────────────────────────────────────────────────
-- Laid out like a field guide: on top two tabs, a search box, Back, Filter
-- and a gear; below them one parchment page with a title, a row of figures,
-- two lines of facts and a grid of cards, turned a page at a time (arrows or
-- the mouse wheel). The grid holds dungeons, then a dungeon's bosses, then a
-- boss's loot; Back goes one step up.

local PW, PH = 860, 770        -- the window
local PAPER_TOP = 84           -- where the parchment starts, below the top bar
local CARD_STEP = 82           -- height of one card row
local PER_PAGE = COLS * ROWS

local view = { tab = "dungeons", mode = "list", entry = nil, boss = nil, page = 1, listPage = 1 }
local cards = {}
local Draw                     -- forward declared
local errorShown = false

local function RedButton(parent, w, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
    return b
end

-- A texture from the first of several atlases or files this client has.
local function SetFirstTexture(tex, atlases, files)
    for _, atlas in ipairs(atlases or {}) do
        if C_Texture and C_Texture.GetAtlasInfo and Call(C_Texture.GetAtlasInfo, atlas) then
            tex:SetAtlas(atlas)
            return true
        end
    end
    for _, file in ipairs(files or {}) do
        if tex:SetTexture(file) ~= false then return true end
    end
    return false
end

local function SetTitle(f, text)
    if f.SetTitle then
        pcall(f.SetTitle, f, text)
    elseif f.TitleContainer and f.TitleContainer.TitleText then
        f.TitleContainer.TitleText:SetText(text)
    elseif f.TitleText then
        f.TitleText:SetText(text)
    end
end

-- A drawing error is said once in chat with its line, besides the game's own
-- error window (which many players keep switched off).
local function Report(err)
    if not errorShown then
        errorShown = true
        print(PREFIX .. L["Something went wrong drawing the guide:"] .. " " .. tostring(err))
    end
    local handler = geterrorhandler and geterrorhandler()
    if handler then pcall(handler, err) end
end

local function SearchText()
    local box = window and window.search
    local text = box and box:GetText() or ""
    if text == "" or Secret(text) then return nil end
    return text:lower()
end

local function Matches(name, needle)
    if not needle then return true end
    return type(name) == "string" and name:lower():find(needle, 1, true) ~= nil
end

local function DefaultIcon(e)
    return e.raid and "Interface\\Icons\\INV_Misc_Head_Dragon_01" or "Interface\\Icons\\INV_Misc_Key_14"
end

local BOSS_ICON = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01"

-- The game's own dungeon pictures (the group finder's), by instance map id.
local LFG_ICON = {
    [389] = "Ragefire",        [43]  = "WailingCaverns",     [36]  = "Deadmines",
    [33]  = "ShadowFang",      [34]  = "StormwindStockades", [48]  = "BlackfathomDeeps",
    [90]  = "Gnomeregan",      [47]  = "RazorfenKraul",      [129] = "RazorfenDowns",
    [189] = "ScarletMonastery", [70] = "Uldaman",            [209] = "ZulFarak",
    [349] = "Maraudon",        [109] = "SunkenTemple",       [230] = "BlackrockDepths",
    [229] = "BlackrockSpire",  [429] = "DireMaul",           [329] = "Stratholme",
    [289] = "Scholomance",     [249] = "OnyxiaEncounter",    [309] = "ZulGurub",
    [409] = "MoltenCore",      [469] = "BlackwingLair",      [509] = "AQRuins",
    [531] = "AQTemple",        [533] = "Naxxramas",
}

-- true, false, or nil when this client cannot say.
local function FileExists(path)
    if type(GetFileIDFromPath) ~= "function" then return nil end
    local id = Call(GetFileIDFromPath, path)
    return type(id) == "number" and id > 0
end

-- A dungeon card's picture: the journal's, the game's dungeon icon, or the
-- portrait of its last boss. Worked out once per entry.
local function DungeonPicture(e)
    if e.picture ~= nil then return e.picture or nil end
    local pic = false
    if e.image then
        pic = { file = e.image, coords = { 0.22, 0.78, 0, 1 } }   -- the journal's wide picture, cut square
    else
        local stem = e.mapID and LFG_ICON[e.mapID]
        local path = stem and ("Interface\\LFGFrame\\LFGIcon-" .. stem)
        if path and FileExists(path) ~= false then
            pic = { file = path }
        elseif e.atlas then
            local bosses = AtlasBosses(e)
            for i = #bosses, 1, -1 do
                if bosses[i].display then
                    pic = { display = bosses[i].display }
                    break
                end
            end
        end
    end
    e.picture = pic
    return pic or nil
end

local function ShowPicture(c, e)
    local pic = DungeonPicture(e)
    if pic and pic.display and SetPortraitTextureFromCreatureDisplayID
        and pcall(SetPortraitTextureFromCreatureDisplayID, c.icon, pic.display) then
        return
    end
    if pic and pic.file then
        c.icon:SetTexture(pic.file)
        if pic.coords then c.icon:SetTexCoord(pic.coords[1], pic.coords[2], pic.coords[3], pic.coords[4]) end
        return
    end
    c.icon:SetTexture(DefaultIcon(e))
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

local function LevelText(e)
    if e.min and e.max then
        if e.min == e.max then return tostring(e.min) end
        return ("%d-%d"):format(e.min, e.max)
    end
    return "?"
end

-- ── Cards ───────────────────────────────────────────────────────────────────

local function MakeCard(parent, i)
    local c = CreateFrame("Button", nil, parent)
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(46, 46)
    c.icon:SetPoint("LEFT", 14, 0)

    -- The game's slot frame round the icon, and a gold glow for the cards
    -- that matter most (a dungeon for your level, a boss already killed).
    c.frame = c:CreateTexture(nil, "OVERLAY")
    c.frame:SetSize(76, 76)
    c.frame:SetPoint("CENTER", c.icon, "CENTER", 0, 0)
    if not SetFirstTexture(c.frame, nil, { "Interface\\Buttons\\UI-Quickslot2" }) then c.frame:Hide() end
    c.glow = c:CreateTexture(nil, "OVERLAY", nil, 2)
    c.glow:SetSize(88, 88)
    c.glow:SetPoint("CENTER", c.icon, "CENTER", 0, 0)
    if not SetFirstTexture(c.glow, nil, { "Interface\\Buttons\\UI-ActionButton-Border" }) then c.glow:SetAlpha(0) end
    c.glow:SetBlendMode("ADD")
    c.glow:Hide()

    c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 16, -3)
    c.name:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c.name:SetJustifyH("LEFT")
    c.name:SetWordWrap(false)
    c.name:SetShadowOffset(0, 0)

    c.sub = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 16, 4)
    c.sub:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c.sub:SetJustifyH("LEFT")
    c.sub:SetWordWrap(false)
    c.sub:SetShadowOffset(0, 0)

    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.45, 0.3, 0.1, 0.12)

    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.item then
            if self.item.link then
                GameTooltip:SetHyperlink(self.item.link)
            else
                GameTooltip:SetItemByID(self.item.itemID)
            end
        elseif self.boss then
            GameTooltip:AddLine(self.boss.name, 1, 0.82, 0)
            if self.boss.desc then GameTooltip:AddLine(self.boss.desc, 1, 1, 1, true) end
            GameTooltip:AddLine(L["Click: what this boss drops."], 0.6, 0.6, 0.6)
        elseif self.entry then
            local e = self.entry
            GameTooltip:AddLine(e.name, 1, 0.82, 0)
            GameTooltip:AddLine((e.raid and L["Raid, levels %s"] or L["Dungeon, levels %s"]):format(LevelText(e)), 1, 1, 1)
            if e.desc then GameTooltip:AddLine(e.desc, 0.9, 0.9, 0.9, true) end
            GameTooltip:AddLine(L["Click: its bosses and loot."], 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", function(self)
        if self.item then
            local link = self.item.link or select(2, ItemInfo(self.item.itemID))
            if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
        elseif self.boss then
            view.mode, view.boss, view.page = "loot", self.boss, 1
            Refresh()
        elseif self.entry then
            view.listPage = view.page
            view.mode, view.entry, view.boss, view.page = "dungeon", self.entry, nil, 1
            Refresh()
        end
    end)
    cards[i] = c
    return c
end

local function PlaceCard(c, slot)
    local grid = window.grid
    local cardW = math.floor((grid:GetWidth() - (COLS - 1) * 12) / COLS)
    if cardW < 120 then cardW = 260 end
    local col = (slot - 1) % COLS
    local row = math.floor((slot - 1) / COLS)
    c:ClearAllPoints()
    c:SetSize(cardW, CARD_STEP - 6)
    c:SetPoint("TOPLEFT", grid, "TOPLEFT", col * (cardW + 12), -row * CARD_STEP)
end

local function NextCard(slot)
    local c = cards[slot] or MakeCard(window.grid, slot)
    c.item, c.boss, c.entry = nil, nil, nil
    c.icon:SetTexCoord(0, 1, 0, 1)
    c.icon:SetDesaturated(false)
    c.glow:Hide()
    Ink(c.name, INK)
    Ink(c.sub, LABEL)
    PlaceCard(c, slot)
    c:Show()
    return c
end

local function HideCards(from)
    for i = from, #cards do
        cards[i]:Hide()
        cards[i].item, cards[i].boss, cards[i].entry = nil, nil, nil
    end
end

-- The page the grid is on, kept inside 1..pages; returns the index before
-- the first card of that page.
local function Pager(total)
    local pages = math.max(1, math.ceil(total / PER_PAGE))
    if view.page > pages then view.page = pages end
    if view.page < 1 then view.page = 1 end
    window.pageText:SetText((L["Page %d/%d"]):format(view.page, pages))
    window.prev:SetEnabled(view.page > 1)
    window.next:SetEnabled(view.page < pages)
    window.pages = pages
    return (view.page - 1) * PER_PAGE
end

local function Note(text)
    window.note:SetText(text or "")
    window.note:SetShown(text ~= nil)
end

-- ── The page's header ───────────────────────────────────────────────────────

local function Stat(i, label, value, colour)
    local s = window.stats[i]
    s.label:SetText(label and label:upper() or "")
    s.value:SetText(value or "")
    Ink(s.value, colour or INK)
end

local function Fact(i, label, value)
    local r = window.facts[i]
    r.label:SetText(label and label:upper() or "")
    r.value:SetText(value or "")
    r.value:ClearAllPoints()
    r.value:SetPoint("TOPLEFT", r.label, "TOPLEFT", 110, 0)
    r.value:SetPoint("RIGHT", window.paper, "RIGHT", -30, 0)
end

local function HideFactButtons()
    window.pinButton:Hide()
    window.guideButton:Hide()
    window.groupButton:Hide()
end

-- ── The notes sheet ─────────────────────────────────────────────────────────

local HEAD = "|cff7a1e05%s|r"

local function SpellLine(id)
    local name, icon, desc
    if C_Spell and C_Spell.GetSpellName then
        name = Call(C_Spell.GetSpellName, id)
        icon = Call(C_Spell.GetSpellTexture, id)
        desc = Call(C_Spell.GetSpellDescription, id)
    elseif GetSpellInfo then
        local n, _, ic = Call(GetSpellInfo, id)
        name, icon = n, ic
        desc = Call(GetSpellDescription, id)
    end
    name, icon, desc = Plain(name), Plain(icon), Plain(desc)
    if type(name) ~= "string" or name == "" then
        if C_Spell and C_Spell.RequestLoadSpellData then Call(C_Spell.RequestLoadSpellData, id) end
        return nil
    end
    local line = (icon and ("|T" .. tostring(icon) .. ":16:16:0:0:64:64:5:59:5:59|t ") or "") .. "|cff3d2408" .. name .. "|r"
    if type(desc) == "string" and desc ~= "" then line = line .. ": " .. desc end
    return line
end

local function DungeonNotes(e)
    local parts = {}
    local side = Plain(Call(UnitFactionGroup, "player"))
    for _, d in ipairs(BookFor(e)) do
        if #BookFor(e) > 1 then parts[#parts + 1] = (HEAD):format(d.name:upper()) end
        if d.tips and #d.tips > 0 then
            parts[#parts + 1] = (HEAD):format(L["Tips"])
            for _, t in ipairs(d.tips) do parts[#parts + 1] = "• " .. t end
        end
        local ent = (side == "Alliance" and d.entranceA) or (side == "Horde" and d.entranceH)
            or d.entranceH or d.entranceA
        if ent and #ent > 0 then
            parts[#parts + 1] = (HEAD):format(L["Getting there"])
            parts[#parts + 1] = table.concat(ent, " ")
        end
        if d.trash and #d.trash > 0 then
            parts[#parts + 1] = (HEAD):format(L["Dangerous trash"])
            for _, t in ipairs(d.trash) do
                parts[#parts + 1] = (t.title ~= "" and ("|cff3d2408" .. t.title .. ":|r ") or "") .. t.text
            end
        end
    end
    return #parts > 0 and table.concat(parts, "\n\n") or nil
end

local function BossNotes(b)
    local g = BookBoss(b)
    if not g then return nil end
    local parts = {}
    if g.tactic then
        parts[#parts + 1] = (HEAD):format(L["Tactics"])
        parts[#parts + 1] = g.tactic
    end
    local lines = {}
    for _, id in ipairs(g.spells or {}) do
        local line = SpellLine(id)
        if line then lines[#lines + 1] = line end
    end
    if #lines > 0 then
        parts[#parts + 1] = (HEAD):format(L["Abilities"])
        parts[#parts + 1] = table.concat(lines, "\n\n")
    end
    return #parts > 0 and table.concat(parts, "\n\n") or nil
end

-- Shows the Tactics button when there is something to read, and the sheet
-- when the player keeps it open.
local function ShowNotes(text)
    local n = window.notes
    window.notesButton:SetShown(text ~= nil)
    if not (text and settings.showNotes) then
        n:Hide()
        return
    end
    n:Show()
    if n.shownText ~= text then
        n.shownText = text
        n.text:SetText(text)
        n.body:SetHeight(math.max(10, n.text:GetStringHeight() + 10))
        n.scroll:SetVerticalScroll(0)
    end
end

-- ── The three views ─────────────────────────────────────────────────────────

local function OnTab(e)
    return (view.tab == "raids") == (e.raid and true or false)
end

local function ListEntries()
    local out = {}
    local needle = SearchText()
    for _, e in ipairs(entries) do
        local ok = OnTab(e)
        if ok and settings.fitsOnly then
            local fit = Fit(e)
            ok = (fit == nil) or fit == "fits" or fit == "near"
        end
        if ok then ok = Matches(e.name, needle) end
        if ok then out[#out + 1] = e end
    end
    return out
end

local function DrawList()
    local list = ListEntries()
    local fits, savedCount = 0, 0
    for _, e in ipairs(entries) do
        if OnTab(e) then
            if Fit(e) == "fits" then fits = fits + 1 end
            if saved[e.key or ""] then savedCount = savedCount + 1 end
        end
    end
    window.title:SetText(view.tab == "raids" and L["Raids"] or L["Dungeons"])
    Stat(1, L["Listed"], tostring(#list))
    Stat(2, L["Your level"], tostring(PlayerLevel() or "?"))
    Stat(3, L["For you"], tostring(fits), fits > 0 and GOOD or DULL)
    Stat(4, L["Saved"], tostring(savedCount), savedCount > 0 and BAD or DULL)
    Stat(5)
    HideFactButtons()
    Fact(1, L["Showing"], settings.fitsOnly and L["Only the ones for your level"] or L["All levels"])
    Fact(2, L["Tip"], L["Click a card for its bosses. The mouse wheel turns the pages."])

    local first = Pager(#list)
    local slot = 0
    for i = first + 1, math.min(#list, first + PER_PAGE) do
        local e = list[i]
        slot = slot + 1
        local c = NextCard(slot)
        c.entry = e
        ShowPicture(c, e)
        c.name:SetText(e.name)
        local fit = Fit(e)
        local text = (L["Levels %s"]):format(LevelText(e))
        local s = saved[e.key or ""]
        if s then
            if s.progress and s.total then
                text = text .. ", " .. ("%s %d/%d"):format(L["saved"], s.progress, s.total)
            else
                text = text .. ", " .. L["saved"]
            end
        end
        c.sub:SetText(text)
        Ink(c.sub, FIT_PAGE[fit] or LABEL)
        if fit == "fits" then c.glow:Show() end
    end
    HideCards(slot + 1)
    if #list == 0 then
        Note(built and L["Nothing matches. Clear the search, or set Filter to all levels."]
            or L["The dungeon list is not ready. Close the Adventure Guide and open this window again."])
    else
        Note(nil)
    end
end

local function DrawDungeon(e)
    window.title:SetText(e.name)
    local bosses, why = ReadBosses(e)
    local killed = KilledBosses(e)
    local killedCount = 0
    for _ in pairs(killed) do killedCount = killedCount + 1 end
    local fit = Fit(e)
    local bossCount = 0
    for _, b in ipairs(bosses or {}) do
        if not b.extra then bossCount = bossCount + 1 end
    end
    Stat(1, L["Levels"], LevelText(e))
    Stat(2, L["Type"], e.raid and L["Raid"] or L["Dungeon"])
    Stat(3, L["Bosses"], bosses and tostring(bossCount) or "?")
    Stat(4, L["You"], fit and L[FIT_TEXT[fit]] or "?", FIT_PAGE[fit])
    if saved[e.key or ""] then
        Stat(5, L["Killed"], ("%d/%d"):format(killedCount, bosses and bossCount or killedCount), BAD)
    else
        Stat(5, L["Lockout"], L["Free"], GOOD)
    end

    Fact(1, L["Entrance"], (e.mg or e.journalID) and "" or L["Not known"])
    local r1 = window.facts[1]
    window.pinButton:ClearAllPoints()
    window.pinButton:SetPoint("LEFT", r1.label, "LEFT", 110, 0)
    window.pinButton:SetShown(e.mg ~= nil)
    window.guideButton:ClearAllPoints()
    if e.mg then
        window.guideButton:SetPoint("LEFT", window.pinButton, "RIGHT", 6, 0)
    else
        window.guideButton:SetPoint("LEFT", r1.label, "LEFT", 110, 0)
    end
    window.guideButton:SetShown(e.journalID ~= nil)
    -- After whichever of the two is there, or after the words "Not known".
    local last = (e.journalID and window.guideButton) or (e.mg and window.pinButton)
    window.groupButton:ClearAllPoints()
    if last then
        window.groupButton:SetPoint("LEFT", last, "RIGHT", 6, 0)
    else
        window.groupButton:SetPoint("LEFT", r1.label, "LEFT", 250, 0)
    end
    window.groupButton:SetShown(OxedHub.GroupFinder ~= nil and OxedHub.GroupFinder:IsOn())
    Fact(2, L["About"], e.desc or "")

    local needle = SearchText()
    local list = {}
    for i, b in ipairs(bosses or {}) do
        if Matches(b.name, needle) then list[#list + 1] = { b = b, n = i } end
    end
    local first = Pager(#list)
    local slot = 0
    for i = first + 1, math.min(#list, first + PER_PAGE) do
        local b, n = list[i].b, list[i].n
        slot = slot + 1
        local c = NextCard(slot)
        c.boss = b
        local drawn = false
        if b.display and SetPortraitTextureFromCreatureDisplayID then
            drawn = pcall(SetPortraitTextureFromCreatureDisplayID, c.icon, b.display)
        end
        if not drawn then
            c.icon:SetTexture(b.iconImage or (b.extra and "Interface\\Icons\\INV_Misc_Bag_10") or BOSS_ICON)
            c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        c.name:SetText(b.name)
        if b.key and killed[b.key] then
            c.sub:SetText(L["Killed this lockout"])
            Ink(c.sub, GOOD)
            c.glow:Show()
        else
            local text
            if b.extra then
                text = L["Other loot"]
            else
                text = b.wing or (L["Boss %d"]):format(b.number or n)
            end
            if b.rare then text = text .. ", " .. L["rare"] end
            if b.level then text = text .. ", " .. (L["level %s"]):format(b.level) end
            c.sub:SetText(text)
        end
    end
    HideCards(slot + 1)
    if not bosses or #bosses == 0 then
        local text
        if why == "busy" then
            text = L["Close the Adventure Guide to read the bosses here."]
        elseif not e.atlas and not AtlasStore(false) then
            text = L["The game's journal has no bosses for this one. Install AtlasLoot Forever and the guide shows every boss and its loot."]
        else
            text = L["No bosses known for this one yet."]
        end
        Note(text)
    elseif #list == 0 then
        Note(L["No boss matches the search."])
    else
        Note(nil)
    end
end

local function DrawLoot(e, b)
    window.title:SetText(b.name)
    local loot, why = ReadLoot(e, b)
    local className = Call(UnitClass, "player")
    if type(className) ~= "string" or Secret(className) then className = "" end
    Stat(2, L["Levels"], LevelText(e))
    Stat(3, L["Your level"], tostring(PlayerLevel() or "?"))
    Stat(4)
    Stat(5)
    HideFactButtons()
    Fact(1, e.raid and L["Raid"] or L["Dungeon"], e.name)
    local lootText = L["All classes"]
    if settings.myClass then
        lootText = L["For your class"] .. (className ~= "" and (" (" .. className .. ")") or "")
    end
    Fact(2, L["Loot"], lootText)

    local needle = SearchText()
    local lv = PlayerLevel()
    -- AtlasLoot's lists are for every class: filtered here.
    local classID = settings.myClass and b.atlas and PlayerClassID() or nil
    local list = {}
    for _, it in ipairs(loot or {}) do
        if (not needle or Matches((ItemInfo(it.itemID)), needle)) and UsableByClass(it.itemID, classID) then
            list[#list + 1] = it
        end
    end
    Stat(1, L["Items"], loot and tostring(#list) or "?")
    local first = Pager(#list)
    local slot = 0
    for i = first + 1, math.min(#list, first + PER_PAGE) do
        local it = list[i]
        slot = slot + 1
        local c = NextCard(slot)
        c.item = it
        local name, link, quality, reqLevel, subType, equipLoc, icon = ItemInfo(it.itemID)
        if link and not it.link then it.link = link end
        c.icon:SetTexture(icon or QUESTION)
        c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        c.name:SetText(name or L["Loading..."])
        c.name:SetTextColor(QualityColour(quality))
        local where = (type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc]) or nil
        local parts = {}
        if where then parts[#parts + 1] = where end
        if type(subType) == "string" and subType ~= "" and subType ~= where then parts[#parts + 1] = subType end
        if type(reqLevel) == "number" and reqLevel > 1 then parts[#parts + 1] = (L["level %d"]):format(reqLevel) end
        if it.chance then parts[#parts + 1] = ("%d%%"):format(math.floor(it.chance + 0.5)) end
        c.sub:SetText(table.concat(parts, ", "))
        if lv and type(reqLevel) == "number" and reqLevel > lv then Ink(c.sub, BAD) end
    end
    HideCards(slot + 1)
    if not loot or #loot == 0 then
        Note(why == "busy" and L["Close the Adventure Guide to read the loot here."]
            or L["No loot listed for this boss. It may still be loading: open it again in a moment."])
    elseif #list == 0 then
        Note(needle and L["No item matches the search."]
            or L["Nothing here for your class. Set Filter to all classes."])
    else
        Note(nil)
    end
end

-- ── BiS: where to go, level by level, and what to take ──────────────────────
-- Walks the dungeons in level order, from just under the character's level
-- to settings.bisAhead levels above it. In each, every item the class can use
-- is scored (Leveling Finds' stat weights, else item level) against the best
-- so far in its slot, starting from what is worn: an item that beats it is a
-- step on the way. The last step in a slot is its best in slot for the range.

local BIS_GROUPS = {
    { key = "head",     slots = { 1 },      label = "HEADSLOT",          en = "Head" },
    { key = "neck",     slots = { 2 },      label = "NECKSLOT",          en = "Neck" },
    { key = "shoulder", slots = { 3 },      label = "SHOULDERSLOT",      en = "Shoulder" },
    { key = "back",     slots = { 15 },     label = "BACKSLOT",          en = "Back" },
    { key = "chest",    slots = { 5 },      label = "CHESTSLOT",         en = "Chest" },
    { key = "wrist",    slots = { 9 },      label = "WRISTSLOT",         en = "Wrist" },
    { key = "hands",    slots = { 10 },     label = "HANDSSLOT",         en = "Hands" },
    { key = "waist",    slots = { 6 },      label = "WAISTSLOT",         en = "Waist" },
    { key = "legs",     slots = { 7 },      label = "LEGSSLOT",          en = "Legs" },
    { key = "feet",     slots = { 8 },      label = "FEETSLOT",          en = "Feet" },
    { key = "finger",   slots = { 11, 12 }, label = "FINGER0SLOT",       en = "Finger" },
    { key = "trinket",  slots = { 13, 14 }, label = "TRINKET0SLOT",      en = "Trinket" },
    { key = "mainhand", slots = { 16 },     label = "MAINHANDSLOT",      en = "Main Hand" },
    { key = "offhand",  slots = { 17 },     label = "SECONDARYHANDSLOT", en = "Off Hand" },
    { key = "ranged",   slots = { 18 },     label = "RANGEDSLOT",        en = "Ranged" },
}
local BIS_LABEL = {}
for _, g in ipairs(BIS_GROUPS) do BIS_LABEL[g.key] = g end
local BIS_OF = {
    INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
    INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
    INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
    INVTYPE_TRINKET = "trinket", INVTYPE_WEAPON = "mainhand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_2HWEAPON = "mainhand", INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "offhand",
    INVTYPE_HOLDABLE = "offhand", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged",
}

local function SlotLabel(g)
    local s = rawget(_G, g.label)
    return (type(s) == "string" and s ~= "") and s or L[g.en]
end

local function BisPlan()
    local G = OxedHub.LevelingFindsGear
    if not G then return nil end
    local weights = G.Weights()
    local cls = G.PlayerClass()
    local lv = PlayerLevel() or 1
    local ahead = settings.bisAhead or 10
    local best = {}
    for _, g in ipairs(BIS_GROUPS) do
        local vals = {}
        for i, s in ipairs(g.slots) do vals[i] = G.Worn(s, weights) or 0 end
        table.sort(vals)
        best[g.key] = vals
    end
    -- A two-hander replaces both hands.
    local bothHands = (G.Worn(16, weights) or 0) + (weights and (G.Worn(17, weights) or 0) or 0)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local stops, nextBy, lastBy, taken = {}, {}, {}, {}
    local loading = 0
    for _, e in ipairs(entries) do
        if e.min and e.max and e.max >= lv - 2 and e.min <= lv + ahead then
            local cands = {}
            for _, b in ipairs(ReadBosses(e) or {}) do
                for _, it in ipairs(ReadLoot(e, b) or {}) do
                    local name, _, quality, _, req, _, _, _, equipLoc, icon, _, itemClass, sub = Call(fn, it.itemID)
                    if not name then
                        loading = loading + 1
                        if C_Item and C_Item.RequestLoadItemDataByID then Call(C_Item.RequestLoadItemDataByID, it.itemID) end
                    else
                        local g = BIS_OF[equipLoc]
                        local need = math.max(1, type(req) == "number" and req or 1)
                        if g and not taken[it.itemID] and need <= e.max + 1
                            and G.Usable(itemClass, sub, equipLoc, cls, math.max(lv, need))
                            and G.WeaponWanted(equipLoc) then
                            local v = G.Value(it.itemID, weights)
                            if v then
                                cands[#cands + 1] = { itemID = it.itemID, name = name, quality = quality, icon = icon,
                                    group = g, loc = equipLoc, need = need, value = v, chance = it.chance, boss = b }
                            else
                                loading = loading + 1
                            end
                        end
                    end
                end
            end
            table.sort(cands, function(a, b) return a.value > b.value end)
            local stop = { entry = e, items = {} }
            for _, c in ipairs(cands) do
                local vals = best[c.group]
                local base = vals[1]
                if c.loc == "INVTYPE_2HWEAPON" then base = math.max(base, bothHands) end
                if not taken[c.itemID] and c.value > base + 0.1 then
                    taken[c.itemID] = true
                    c.gain = c.value - base
                    vals[1] = c.value
                    table.sort(vals)
                    if c.group == "mainhand" then
                        bothHands = c.loc == "INVTYPE_2HWEAPON" and c.value
                            or (c.value + (weights and (best.offhand[1] or 0) or 0))
                    end
                    c.entry = e
                    stop.items[#stop.items + 1] = c
                    nextBy[c.group] = nextBy[c.group] or c
                    lastBy[c.group] = c
                end
            end
            if #stop.items > 0 then stops[#stops + 1] = stop end
        end
    end
    return stops, nextBy, lastBy, loading, weights ~= nil
end

local function BisRow(i)
    local bis = window.bis
    local r = bis.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, bis.list)
    r:SetHeight(26)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(22, 22)
    r.icon:SetPoint("LEFT", 14, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
    r.name:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.name:SetShadowOffset(0, 0)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.sub:SetJustifyH("LEFT")
    r.sub:SetWordWrap(false)
    r.sub:SetShadowOffset(0, 0)
    r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.head:SetPoint("LEFT", 0, 0)
    r.head:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.head:SetJustifyH("LEFT")
    r.head:SetShadowOffset(0, 0)
    r.head:SetWordWrap(false)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then
            pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
        elseif self.entry then
            GameTooltip:AddLine(self.entry.name, 1, 1, 1)
            GameTooltip:AddLine(L["Click to open its bosses."], 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self)
        if self.entry then
            view.mode, view.entry, view.boss, view.page = "dungeon", self.entry, nil, 1
            Refresh()
        end
    end)
    bis.rows[i] = r
    return r
end

local function ItemSub(c, withPlace)
    local parts = {}
    local g = BIS_LABEL[c.group]
    if g then parts[#parts + 1] = SlotLabel(g) end
    if withPlace then parts[#parts + 1] = c.entry.name end
    if c.boss and c.boss.name then parts[#parts + 1] = c.boss.name end
    if c.chance then parts[#parts + 1] = ("%d%%"):format(math.floor(c.chance + 0.5)) end
    if c.need and c.need > 1 then parts[#parts + 1] = (L["level %d"]):format(c.need) end
    return table.concat(parts, ", ")
end

local AHEAD_STEPS = { 3, 5, 10, 15, 20, 30, 60 }

-- One step more or fewer levels ahead on the BiS page.
StepAhead = function(dir)
    local cur = settings.bisAhead or 10
    local at = 1
    for i, v in ipairs(AHEAD_STEPS) do
        if v <= cur then at = i end
    end
    local want = AHEAD_STEPS[math.max(1, math.min(#AHEAD_STEPS, at + dir))]
    if want ~= cur then
        settings.bisAhead = want
        Refresh()
    end
end

local function DrawBis()
    local bis = window.bis
    HideCards(1)
    HideFactButtons()
    Pager(0)
    window.title:SetText(L["Best in slot"])
    local stops, nextBy, lastBy, loading, weighted = BisPlan()
    if not stops then
        Note(L["Needs the Leveling Finds module files: they score the items."])
        bis:Hide()
        return
    end
    Note(nil)
    bis:Show()
    local upgrades = 0
    for _ in pairs(nextBy) do upgrades = upgrades + 1 end
    Stat(1, L["Your level"], tostring(PlayerLevel() or "?"))
    Stat(2, L["Upgrades"], tostring(upgrades), upgrades > 0 and GOOD or DULL)
    Stat(3, L["Dungeons"], tostring(#stops))
    Stat(4, L["Looking ahead"], ("+%d"):format(settings.bisAhead or 10))
    local ahead = settings.bisAhead or 10
    window.aheadLess:Show()
    window.aheadMore:Show()
    window.aheadLess:SetEnabled(ahead > AHEAD_STEPS[1])
    window.aheadMore:SetEnabled(ahead < AHEAD_STEPS[#AHEAD_STEPS])
    Stat(5, L["Loading"], loading > 0 and tostring(loading) or "", WARN)
    if loading == 0 then Stat(5) end
    local className = Plain(Call(UnitClass, "player"))
    Fact(1, L["Scored by"], (weighted and L["Stats for your class (Leveling Finds weights)"] or L["Item level"])
        .. ((type(className) == "string") and (", " .. className) or ""))
    Fact(2, L["Tip"], L["Left: your slots and the best you can get. Right: the dungeons by level and what to take."])

    -- Left: per slot, what is worn and the best on the way.
    for i, g in ipairs(BIS_GROUPS) do
        local r = bis.slots[i]
        local c = lastBy[g.key]
        local wornTex = Call(GetInventoryItemTexture, "player", g.slots[1])
        r.worn:SetTexture(Plain(wornTex) or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        r.itemID, r.entry = c and c.itemID or nil, c and c.entry or nil
        if c then
            r.icon:SetTexture(c.icon or QUESTION)
            r.icon:Show()
            r.arrow:Show()
            r.name:SetText(c.name)
            r.name:SetTextColor(QualityColour(c.quality))
            local text = c.entry.name
            local n = nextBy[g.key]
            if n and n ~= c then text = text .. "  |cff6b4a2a(" .. (L["first: %s"]):format(n.entry.name) .. ")|r" end
            r.sub:SetText(SlotLabel(g) .. ": " .. text)
            Ink(r.sub, LABEL)
        else
            r.icon:Hide()
            r.arrow:Hide()
            r.name:SetText(SlotLabel(g))
            Ink(r.name, DULL)
            r.sub:SetText(L["Nothing better in these dungeons"])
            Ink(r.sub, DULL)
        end
        r:Show()
    end

    -- Right: the dungeons in order, each with its steps.
    local n = 0
    local y = 0
    local function Row()
        n = n + 1
        local r = BisRow(n)
        r.itemID, r.entry = nil, nil
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", bis.list, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", bis.list, "TOPRIGHT", 0, -y)
        r:Show()
        return r
    end
    local function TextRow(text, colour, height)
        local r = Row()
        r.icon:Hide(); r.name:Hide(); r.sub:Hide(); r.head:Show()
        r.head:SetText(text)
        Ink(r.head, colour or INK)
        y = y + (height or 20)
        return r
    end

    -- The route: when to run each dungeon and what it is worth, so the
    -- player can plan the levels ahead. A dungeon about to go grey is said.
    if #stops > 0 then
        local lv = PlayerLevel() or 1
        local route = {}
        for _, stop in ipairs(stops) do
            local e = stop.entry
            local gain = 0
            for _, c in ipairs(stop.items) do gain = gain + (c.gain or 0) end
            route[#route + 1] = { stop = stop, when = math.max(lv, e.min or lv), gain = gain }
        end
        table.sort(route, function(a, b)
            if a.when ~= b.when then return a.when < b.when end
            local ma, mb = a.stop.entry.max or 99, b.stop.entry.max or 99
            if ma ~= mb then return ma < mb end
            return a.gain > b.gain
        end)
        local top = 0
        for _, r in ipairs(route) do top = math.max(top, r.gain) end
        TextRow(L["Your route"], BAD, 24)
        for i, r in ipairs(route) do
            local e = r.stop.entry
            local when = r.when <= lv and L["Now"] or (L["At level %d"]):format(r.when)
            local text = ("%d. |cff3d2408%s|r  %s"):format(i, when, e.name)
            local parts = { (#r.stop.items == 1 and L["1 upgrade"] or (L["%d upgrades"]):format(#r.stop.items)) }
            if r.gain >= 1 then parts[#parts + 1] = ("+%d"):format(math.floor(r.gain + 0.5)) end
            if r.gain == top and #route > 1 then parts[#parts + 1] = "|cff1a731a" .. L["most worth it"] .. "|r" end
            if e.max and e.max <= lv + 1 then parts[#parts + 1] = "|cff9e1f0d" .. L["last chance, it goes grey soon"] .. "|r" end
            local row = TextRow(text .. "  |cff6b4a2a(" .. table.concat(parts, ", ") .. ")|r", INK, 20)
            row.entry = e
        end
        y = y + 12
    end

    for _, stop in ipairs(stops) do
        local e = stop.entry
        local h = Row()
        h.entry = e
        h.icon:Hide(); h.name:Hide(); h.sub:Hide(); h.head:Show()
        local fit = Fit(e)
        h.head:SetText(("%s  |cff6b4a2a%s|r"):format(e.name, (L["Levels %s"]):format(LevelText(e))))
        Ink(h.head, FIT_PAGE[fit] or INK)
        if fit == "fits" or fit == "easy" then Ink(h.head, INK) end
        y = y + 24
        for _, c in ipairs(stop.items) do
            local r = Row()
            r.itemID, r.entry = c.itemID, e
            r.head:Hide(); r.icon:Show(); r.name:Show(); r.sub:Show()
            r.icon:SetTexture(c.icon or QUESTION)
            local gain = c.gain and c.gain >= 1 and ("  |cff1a731a+%d|r"):format(math.floor(c.gain + 0.5)) or ""
            r.name:SetText(c.name .. gain)
            r.name:SetTextColor(QualityColour(c.quality))
            r.sub:SetText(ItemSub(c, false))
            Ink(r.sub, LABEL)
            y = y + 27
        end
        y = y + 8
    end
    for i = n + 1, #bis.rows do bis.rows[i]:Hide() end
    bis.list:SetHeight(math.max(10, y))
    bis.empty:SetText(loading > 0 and L["Loading the items. A moment..."]
        or L["Nothing in these dungeons beats what you wear. Set Filter to look further ahead."])
    bis.empty:SetShown(#stops == 0)
end

Draw = function()
    if not built then
        BuildEntries()
        -- The tables were made anew: keep the same dungeon open.
        if view.entry then
            local old = view.entry
            view.entry, view.boss = nil, nil
            for _, e in ipairs(entries) do
                if (old.key and e.key == old.key) or e.name == old.name then view.entry = e break end
            end
            if view.mode == "loot" then view.mode = "dungeon" end
        end
    end
    if view.mode ~= "list" and not view.entry then view.mode = "list" end
    if view.mode == "loot" and not view.boss then view.mode = "dungeon" end

    for key, tab in pairs(window.tabs) do
        tab.selected:SetShown(key == view.tab)
    end
    window.back:SetShown(view.mode ~= "list")
    window.filter:SetShown(view.mode ~= "dungeon")

    window.bis:SetShown(false)
    window.aheadLess:Hide()
    window.aheadMore:Hide()
    if view.mode == "list" and view.tab == "bis" then
        SetTitle(window, L["Dungeon Guide"] .. " - " .. L["Best in slot"])
        DrawBis()
        ShowNotes(nil)
    elseif view.mode == "loot" then
        SetTitle(window, L["Dungeon Guide"] .. " - " .. view.boss.name)
        DrawLoot(view.entry, view.boss)
        ShowNotes(BossNotes(view.boss))
    elseif view.mode == "dungeon" then
        SetTitle(window, L["Dungeon Guide"] .. " - " .. view.entry.name)
        DrawDungeon(view.entry)
        ShowNotes(DungeonNotes(view.entry))
    else
        SetTitle(window, L["Dungeon Guide"])
        DrawList()
        ShowNotes(nil)
    end
end

Refresh = function()
    if not (window and window:IsShown() and settings) then return end
    local ok, err = pcall(Draw)
    if not ok then Report(err) end
end

local function TurnPage(delta)
    local pages = window and window.pages or 1
    local want = math.max(1, math.min(pages, view.page + delta))
    if want ~= view.page then
        view.page = want
        Refresh()
    end
end

-- Filter: the levels on the dungeon list, the class on a loot page. A small
-- menu where the game has one, else the button switches between the two.
local function FilterChoices()
    if view.mode == "list" and view.tab == "bis" then
        local choices = {}
        for _, v in ipairs(AHEAD_STEPS) do
            choices[#choices + 1] = { v, v >= 60 and L["Up to the top level"] or L["Next " .. v .. " levels"] }
        end
        return "bisAhead", choices
    end
    if view.mode == "loot" then
        return "myClass", { { true, L["Only my class"] }, { false, L["All classes"] } }
    end
    return "fitsOnly", { { true, L["Only my level"] }, { false, L["All levels"] } }
end

local function SetFilter(key, value)
    settings[key] = value
    view.page = 1
    Refresh()
end

local function ShowFilter(button)
    local key, choices = FilterChoices()
    local shown = false
    if MenuUtil and MenuUtil.CreateContextMenu then
        shown = pcall(MenuUtil.CreateContextMenu, button, function(_, root)
            for _, choice in ipairs(choices) do
                root:CreateRadio(choice[2],
                    function() return settings[key] == choice[1] end,
                    function() SetFilter(key, choice[1]) end)
            end
        end)
    end
    -- No menu: the button steps to the next choice.
    if not shown then
        local nextValue = choices[1][1]
        for i, choice in ipairs(choices) do
            if settings[key] == choice[1] then nextValue = (choices[i + 1] or choices[1])[1] end
        end
        SetFilter(key, nextValue)
    end
end

local function MakeTab(f, key, icon, fallback, tooltip, x)
    local t = CreateFrame("Button", nil, f)
    t:SetSize(36, 36)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -34)
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetAllPoints()
    if not SetFirstTexture(t.icon, nil, { icon }) then t.icon:SetTexture(fallback) end
    t.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    t.border = t:CreateTexture(nil, "OVERLAY")
    t.border:SetSize(60, 60)
    t.border:SetPoint("CENTER")
    if not SetFirstTexture(t.border, nil, { "Interface\\Buttons\\UI-Quickslot2" }) then t.border:Hide() end
    t.selected = t:CreateTexture(nil, "OVERLAY", nil, 2)
    t.selected:SetPoint("TOPLEFT", -3, 3)
    t.selected:SetPoint("BOTTOMRIGHT", 3, -3)
    if SetFirstTexture(t.selected, nil, { "Interface\\Buttons\\CheckButtonHilight" }) then
        t.selected:SetBlendMode("ADD")
    else
        t.selected:SetColorTexture(1, 0.82, 0, 0.35)
    end
    t.selected:Hide()
    t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    t:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t:SetScript("OnClick", function()
        view.tab = key
        settings.show = key
        view.mode, view.entry, view.boss, view.page, view.listPage = "list", nil, nil, 1, 1
        Refresh()
    end)
    return t
end

-- Darker, worn edges on the parchment: a gradient from brown to clear.
local function Edge(paper, orient, fromDark)
    local t = paper:CreateTexture(nil, "BACKGROUND", nil, -1)
    t:SetColorTexture(1, 1, 1, 1)
    local ok = false
    if CreateColor and t.SetGradient then
        local dark, clear = CreateColor(0.25, 0.14, 0.04, 0.45), CreateColor(0.25, 0.14, 0.04, 0)
        ok = pcall(t.SetGradient, t, orient, fromDark and dark or clear, fromDark and clear or dark)
    end
    if not ok then t:Hide() end
    return t
end

local function CreateWindow()
    if window then return window end
    local f
    -- The game's own portrait window; the template names differ between
    -- clients, and asking for a missing one is an error, so each is tried.
    for _, tpl in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplate" }) do
        local ok, made = pcall(CreateFrame, "Frame", "OxedHubDungeonGuideWindow", UIParent, tpl)
        if ok and made then f = made break end
    end
    if not f then
        f = CreateFrame("Frame", "OxedHubDungeonGuideWindow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.04, 0.03, 0.95)
    end
    window = f
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
    if f.Inset then f.Inset:Hide() end

    SetTitle(f, L["Dungeon Guide"])
    local portrait = f.PortraitContainer and f.PortraitContainer.portrait or f.portrait
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, ICON)
    elseif portrait and SetPortraitToTexture then
        pcall(SetPortraitToTexture, portrait, ICON)
    end

    if not f.CloseButton then
        f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        f.CloseButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    end
    -- The template's own click goes through HideUIPanel, blocked in combat.
    f.CloseButton:SetScript("OnClick", function() f:Hide() end)

    f:SetSize(PW, PH)
    f:ClearAllPoints()
    f:SetPoint(settings.point or "CENTER", UIParent, settings.point or "CENTER", settings.x or 0, settings.y or 0)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        settings.point, settings.x, settings.y = point, x, y
    end)
    f:Hide()
    tinsert(UISpecialFrames, "OxedHubDungeonGuideWindow")

    -- Top bar: two tabs, the search box, Back, Filter and the gear.
    f.tabs = {
        dungeons = MakeTab(f, "dungeons", "Interface\\Icons\\Achievement_Dungeon_GloryoftheHero",
            "Interface\\Icons\\INV_Misc_Key_14", L["Dungeons"], 74),
        raids = MakeTab(f, "raids", "Interface\\Icons\\Achievement_Dungeon_GloryoftheRaider",
            "Interface\\Icons\\INV_Misc_Head_Dragon_01", L["Raids"], 128),
        bis = MakeTab(f, "bis", "Interface\\Icons\\INV_Chest_Plate16",
            "Interface\\Icons\\INV_Misc_Bag_10", L["Best in slot: where to go, level by level"], 182),
    }

    local okSearch, search = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
    if not okSearch or not search then
        search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    end
    -- A new EditBox takes the keyboard at once: it must never keep it.
    search:SetAutoFocus(false)
    search:ClearFocus()
    search:SetSize(220, 20)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 244, -42)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:HookScript("OnTextChanged", function()
        view.page = 1
        if Refresh then Refresh() end
    end)
    f.search = search

    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(26, 26)
    gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -40)
    gear.tex = gear:CreateTexture(nil, "ARTWORK")
    gear.tex:SetAllPoints()
    if not SetFirstTexture(gear.tex, { "QuestLog-icon-setting", "GM-icon-settings" },
        { "Interface\\Buttons\\UI-OptionsButton" }) then
        gear.tex:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    end
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear:SetScript("OnClick", function() ShowOptions() end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Options"], 1, 1, 1)
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.filter = RedButton(f, 84, L["Filter"], function(self) ShowFilter(self) end)
    f.filter:SetPoint("RIGHT", gear, "LEFT", -60, 0)   -- room for the OxedHub logo beside the gear
    f.back = RedButton(f, 84, L["Back"], function()
        if view.mode == "loot" then
            view.mode, view.boss, view.page = "dungeon", nil, 1
        else
            view.mode, view.entry, view.boss, view.page = "list", nil, nil, view.listPage or 1
        end
        Refresh()
    end)
    f.back:SetPoint("RIGHT", f.filter, "LEFT", -8, 0)

    -- The parchment page.
    local paper = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    paper:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -PAPER_TOP)
    paper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
    f.paper = paper
    local base = paper:CreateTexture(nil, "BACKGROUND", nil, -3)
    base:SetAllPoints()
    base:SetColorTexture(0.86, 0.76, 0.56, 1)
    local grain = paper:CreateTexture(nil, "BACKGROUND", nil, -2)
    grain:SetAllPoints()
    if not SetFirstTexture(grain, { "QuestBG-Parchment" }, {
        "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal",
        "Interface\\QuestFrame\\QuestBG",
    }) then grain:Hide() end
    local edgeL = Edge(paper, "HORIZONTAL", true)
    edgeL:SetPoint("TOPLEFT")
    edgeL:SetPoint("BOTTOMLEFT")
    edgeL:SetWidth(40)
    local edgeR = Edge(paper, "HORIZONTAL", false)
    edgeR:SetPoint("TOPRIGHT")
    edgeR:SetPoint("BOTTOMRIGHT")
    edgeR:SetWidth(40)
    local edgeT = Edge(paper, "VERTICAL", false)
    edgeT:SetPoint("TOPLEFT")
    edgeT:SetPoint("TOPRIGHT")
    edgeT:SetHeight(34)
    local edgeB = Edge(paper, "VERTICAL", true)
    edgeB:SetPoint("BOTTOMLEFT")
    edgeB:SetPoint("BOTTOMRIGHT")
    edgeB:SetHeight(34)
    if paper.SetBackdrop then
        paper:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        paper:SetBackdropBorderColor(0.35, 0.22, 0.1, 1)
    end
    paper:EnableMouseWheel(true)
    paper:SetScript("OnMouseWheel", function(_, delta) TurnPage(delta > 0 and -1 or 1) end)

    -- Title and the row of figures.
    f.title = paper:CreateFontString(nil, "OVERLAY")
    f.title:SetFontObject(_G.Fancy24Font or GameFontNormalHuge)
    f.title:SetPoint("TOPLEFT", paper, "TOPLEFT", 28, -22)
    f.title:SetWidth(250)
    f.title:SetJustifyH("LEFT")
    f.title:SetShadowOffset(0, 0)
    if f.title.SetMaxLines then f.title:SetMaxLines(2) end
    Ink(f.title, INK)

    f.stats = {}
    for i = 1, 5 do
        local s = {}
        s.label = paper:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        s.label:SetPoint("TOPLEFT", paper, "TOPLEFT", 296 + (i - 1) * 108, -24)
        s.label:SetShadowOffset(0, 0)
        Ink(s.label, LABEL)
        s.value = paper:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        s.value:SetPoint("TOPLEFT", s.label, "BOTTOMLEFT", 0, -3)
        s.value:SetWidth(104)
        s.value:SetJustifyH("LEFT")
        s.value:SetWordWrap(false)
        s.value:SetShadowOffset(0, 0)
        f.stats[i] = s
    end

    -- Arrows beside the BiS page's "Looking ahead": plan fewer or more levels.
    local function AheadArrow(dir, step)
        local b = CreateFrame("Button", nil, paper)
        b:SetSize(24, 24)
        local stem = "Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-"
        b:SetNormalTexture(stem .. "Up")
        b:SetPushedTexture(stem .. "Down")
        b:SetDisabledTexture(stem .. "Disabled")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b:SetScript("OnClick", function() StepAhead(step) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(step > 0 and L["See dungeons further ahead"] or L["Look fewer levels ahead"], 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        return b
    end
    f.aheadLess = AheadArrow("Prev", -1)
    f.aheadLess:SetPoint("LEFT", f.stats[4].value, "LEFT", 40, 0)
    f.aheadMore = AheadArrow("Next", 1)
    f.aheadMore:SetPoint("LEFT", f.aheadLess, "RIGHT", 2, 0)

    local rule = paper:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(2)
    rule:SetPoint("TOPLEFT", paper, "TOPLEFT", 30, -78)
    rule:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -30, -78)
    rule:SetColorTexture(LABEL[1], LABEL[2], LABEL[3], 0.6)
    local knot = paper:CreateTexture(nil, "ARTWORK")
    knot:SetSize(8, 8)
    knot:SetPoint("CENTER", rule, "LEFT", 0, 0)
    knot:SetColorTexture(LABEL[1], LABEL[2], LABEL[3], 0.9)
    if knot.SetRotation then pcall(knot.SetRotation, knot, math.pi / 4) end

    -- Two lines of facts, label then value.
    f.facts = {}
    for i = 1, 2 do
        local row = {}
        row.label = paper:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.label:SetPoint("TOPLEFT", paper, "TOPLEFT", 44, -92 - (i - 1) * 24)
        row.label:SetShadowOffset(0, 0)
        Ink(row.label, LABEL)
        row.value = paper:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.value:SetJustifyH("LEFT")
        row.value:SetJustifyV("TOP")
        row.value:SetShadowOffset(0, 0)
        if row.value.SetMaxLines then row.value:SetMaxLines(2) end
        Ink(row.value, INK)
        f.facts[i] = row
    end
    f.pinButton = RedButton(paper, 130, L["Show entrance"], function()
        if view.entry then PinEntrance(view.entry) end
    end)
    f.pinButton:SetHeight(20)
    f.guideButton = RedButton(paper, 130, L["Adventure Guide"], function()
        if view.entry then OpenAdventureGuide(view.entry) end
    end)
    f.guideButton:SetHeight(20)
    -- The Group Finder module's list, opened on this dungeon. Shown while that
    -- module is switched on.
    f.groupButton = RedButton(paper, 130, L["Find a group"], function()
        if view.entry then OxedHub.GroupFinder:OpenFor(view.entry.name, view.entry.mapID) end
    end)
    f.groupButton:SetHeight(20)

    -- The notes sheet beside the page: tips and entrance for a dungeon,
    -- tactics and abilities for a boss. Opened and closed with Tactics.
    f.notesButton = RedButton(paper, 110, L["Tactics"], function()
        settings.showNotes = not settings.showNotes
        Refresh()
    end)
    f.notesButton:SetHeight(20)
    f.notesButton:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -30, -88)
    local notes = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    notes:SetPoint("TOPLEFT", f, "TOPRIGHT", -2, -PAPER_TOP)
    notes:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", -2, 10)
    notes:SetWidth(380)
    notes:EnableMouse(true)
    local nbase = notes:CreateTexture(nil, "BACKGROUND", nil, -3)
    nbase:SetAllPoints()
    nbase:SetColorTexture(0.86, 0.76, 0.56, 1)
    local ngrain = notes:CreateTexture(nil, "BACKGROUND", nil, -2)
    ngrain:SetAllPoints()
    if not SetFirstTexture(ngrain, { "QuestBG-Parchment" }, {
        "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal",
        "Interface\\QuestFrame\\QuestBG",
    }) then ngrain:Hide() end
    if notes.SetBackdrop then
        notes:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        notes:SetBackdropBorderColor(0.35, 0.22, 0.1, 1)
    end
    local nclose = CreateFrame("Button", nil, notes, "UIPanelCloseButton")
    nclose:SetPoint("TOPRIGHT", notes, "TOPRIGHT", 0, 0)
    nclose:SetScript("OnClick", function()
        settings.showNotes = false
        Refresh()
    end)
    local scroll = CreateFrame("ScrollFrame", nil, notes)
    scroll:SetPoint("TOPLEFT", notes, "TOPLEFT", 18, -28)
    scroll:SetPoint("BOTTOMRIGHT", notes, "BOTTOMRIGHT", -18, 16)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(340, 10)
    scroll:SetScrollChild(body)
    notes.text = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    notes.text:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    notes.text:SetWidth(340)
    notes.text:SetJustifyH("LEFT")
    notes.text:SetJustifyV("TOP")
    notes.text:SetShadowOffset(0, 0)
    if notes.text.SetSpacing then notes.text:SetSpacing(2) end
    Ink(notes.text, INK)
    notes.body, notes.scroll = body, scroll
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local most = math.max(0, body:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(most, self:GetVerticalScroll() - delta * 40)))
    end)
    notes:Hide()
    f.notes = notes

    -- The grid of cards.
    f.grid = CreateFrame("Frame", nil, paper)
    f.grid:SetPoint("TOPLEFT", paper, "TOPLEFT", 26, -156)
    f.grid:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -26, -156)
    f.grid:SetHeight(ROWS * CARD_STEP)
    f.note = f.grid:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.note:SetPoint("TOPLEFT", 20, -20)
    f.note:SetPoint("RIGHT", f.grid, "RIGHT", -20, 0)
    f.note:SetJustifyH("LEFT")
    f.note:SetShadowOffset(0, 0)
    Ink(f.note, DULL)
    f.note:Hide()

    -- The BiS page: the character's slots on the left, the dungeons in level
    -- order on the right with what to take from each.
    local bis = CreateFrame("Frame", nil, paper)
    bis:SetPoint("TOPLEFT", f.grid, "TOPLEFT", 0, 0)
    bis:SetPoint("BOTTOMRIGHT", f.grid, "BOTTOMRIGHT", 0, 0)
    bis.slots = {}
    for i = 1, 15 do
        local r = CreateFrame("Button", nil, bis)
        r:SetSize(330, 26)
        r:SetPoint("TOPLEFT", bis, "TOPLEFT", 4, -(i - 1) * 27)
        r.worn = r:CreateTexture(nil, "ARTWORK")
        r.worn:SetSize(22, 22)
        r.worn:SetPoint("LEFT", 0, 0)
        r.worn:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.arrow = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.arrow:SetPoint("LEFT", r.worn, "RIGHT", 4, 0)
        r.arrow:SetShadowOffset(0, 0)
        r.arrow:SetText(">")
        Ink(r.arrow, LABEL)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22)
        r.icon:SetPoint("LEFT", r.arrow, "RIGHT", 4, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
        r.name:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.name:SetShadowOffset(0, 0)
        r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
        r.sub:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.sub:SetJustifyH("LEFT")
        r.sub:SetWordWrap(false)
        r.sub:SetShadowOffset(0, 0)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r:SetScript("OnEnter", function(self)
            if not self.itemID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self)
            if self.entry then
                view.mode, view.entry, view.boss, view.page = "dungeon", self.entry, nil, 1
                Refresh()
            end
        end)
        bis.slots[i] = r
    end
    local divider = bis:CreateTexture(nil, "ARTWORK")
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", bis, "TOPLEFT", 346, 0)
    divider:SetPoint("BOTTOMLEFT", bis, "BOTTOMLEFT", 346, 0)
    divider:SetColorTexture(LABEL[1], LABEL[2], LABEL[3], 0.5)
    local scroll = CreateFrame("ScrollFrame", nil, bis)
    scroll:SetPoint("TOPLEFT", bis, "TOPLEFT", 358, 0)
    scroll:SetPoint("BOTTOMRIGHT", bis, "BOTTOMRIGHT", 0, 0)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(400, 10)
    scroll:SetScrollChild(list)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local most = math.max(0, list:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(most, self:GetVerticalScroll() - delta * 50)))
    end)
    scroll:SetScript("OnSizeChanged", function(self, w) if w and w > 0 then list:SetWidth(w) end end)
    bis.scroll, bis.list, bis.rows = scroll, list, {}
    bis.empty = bis:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    bis.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -10)
    bis.empty:SetPoint("RIGHT", bis, "RIGHT", -10, 0)
    bis.empty:SetJustifyH("LEFT")
    bis.empty:SetShadowOffset(0, 0)
    Ink(bis.empty, DULL)
    bis:Hide()
    f.bis = bis

    -- Page 1/1 and the two arrows, as in the spellbook.
    local function Arrow(dir)
        local btn = CreateFrame("Button", nil, paper)
        btn:SetSize(30, 30)
        local stem = "Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-"
        btn:SetNormalTexture(stem .. "Up")
        btn:SetPushedTexture(stem .. "Down")
        btn:SetDisabledTexture(stem .. "Disabled")
        btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        return btn
    end
    f.next = Arrow("Next")
    f.next:SetPoint("BOTTOMRIGHT", paper, "BOTTOMRIGHT", -26, 18)
    f.next:SetScript("OnClick", function() TurnPage(1) end)
    f.prev = Arrow("Prev")
    f.prev:SetPoint("RIGHT", f.next, "LEFT", -6, 0)
    f.prev:SetScript("OnClick", function() TurnPage(-1) end)
    f.pageText = paper:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.pageText:SetPoint("RIGHT", f.prev, "LEFT", -10, 0)
    f.pageText:SetShadowOffset(0, 0)
    Ink(f.pageText, INK)

    -- The OxedHub logo sits on the grey top bar (Core\Signature.lua), right of the search.
    if OxedHub.Sign then pcall(OxedHub.Sign, OxedHub, f) end   -- the logo at once, not at the next sweep

    f:SetScript("OnShow", function()
        -- Lockouts: what is known now, and the server's answer when it comes
        -- (UPDATE_INSTANCE_INFO).
        Call(RequestRaidInfo)
        ReadSaved()
        -- AtlasLoot's bosses and loot: loaded on first use, and the list is
        -- built again if they arrived since it was last built.
        if AtlasStore(true) and not builtWithAtlas then built = false end
        events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        pcall(events.RegisterEvent, events, "EJ_LOOT_DATA_RECIEVED")
        pcall(events.RegisterEvent, events, "SPELL_DATA_LOAD_RESULT")
        Refresh()
    end)
    f:SetScript("OnHide", function()
        events:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
        pcall(events.UnregisterEvent, events, "EJ_LOOT_DATA_RECIEVED")
        pcall(events.UnregisterEvent, events, "SPELL_DATA_LOAD_RESULT")
        search:ClearFocus()
    end)
    return f
end

-- Item names arrive a moment after they are asked for: one redraw for a burst.
local redrawQueued = false
local function QueueRedraw()
    if redrawQueued then return end
    redrawQueued = true
    C_Timer.After(0.2, function()
        redrawQueued = false
        if window and window:IsShown() and view.mode == "loot" then Refresh() end
    end)
end

events:SetScript("OnEvent", function(_, event)
    if not running then return end
    if event == "UPDATE_INSTANCE_INFO" then
        ReadSaved()
        Refresh()
    elseif event == "PLAYER_LEVEL_UP" then
        C_Timer.After(0.5, function() Refresh() end)
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "EJ_LOOT_DATA_RECIEVED"
        or event == "SPELL_DATA_LOAD_RESULT" then
        QueueRedraw()
    end
end)

-- Opens the guide (show = true), closes it (false) or switches (nil).
local function OpenGuide(show)
    if not (settings and running) then
        print(PREFIX .. L["Switch the module on in OxedHub's Modules page first."])
        return
    end
    local ok, f = pcall(CreateWindow)
    if not ok then
        Report(f)
        return
    end
    if show == nil then show = not f:IsShown() end
    if not f:IsShown() then
        view.tab = (settings.show == "raids" or settings.show == "bis") and settings.show or "dungeons"
    end
    f:SetShown(show)
end

Toggle = function() OpenGuide(nil) end

-- ── Options ─────────────────────────────────────────────────────────────────

ShowOptions = function()
    local API = OxedHub.ModuleAPI
    if not (API and settings) then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Dungeon Guide", 420, 380)
        w:AddCheckbox(settings, "fitsOnly", "List only the dungeons for your level", nil, function() Refresh() end)
        w:AddCheckbox(settings, "myClass", "Loot: only what your class can use", nil, function()
            view.page = 1
            Refresh()
        end)
        w:AddCheckbox(settings, "minimapButton", "Show minimap button", nil, function()
            local icon = MinimapIcon()
            if icon then icon:Apply(running) end
        end)
        w:AddNote("Forever's new dungeons show their bosses and loot on their own. For the original dungeons, install AtlasLoot Forever. Levels come from the game's group finder. The entrance pin uses the same map data as Leveling Finds. /dguide opens the guide.")
        w:AddModuleLinks("Works together with", { "levelingfinds", "groupfinder" })
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Start()
    if running then return end
    running = true
    events:RegisterEvent("UPDATE_INSTANCE_INFO")
    events:RegisterEvent("PLAYER_LEVEL_UP")
end

local function Stop()
    running = false
    events:UnregisterAllEvents()
    if window then window:Hide() end
end

MinimapIcon = function()
    if minimapIcon or not settings then return minimapIcon end
    local API = OxedHub.ModuleAPI
    minimapIcon = API and API.MinimapButton and API:MinimapButton({
        key = "dungeonguide", label = L["Dungeon Guide"], icon = ICON, config = settings,
        hint = L["Click: the guide. Right-click: options."],
        onClick = function(mouse)
            if mouse == "RightButton" then ShowOptions() else Toggle() end
        end,
    })
    return minimapIcon
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- Forever's dungeons; the main game has its own journal and Mythic Looter.
    if OxedHub.IsMainline then return end
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.dungeonguide
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.dungeonguide = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    if config.show ~= "dungeons" and config.show ~= "raids" then config.show = "dungeons" end
    settings = config

    SLASH_OXEDDUNGEONGUIDE1 = "/dguide"
    SLASH_OXEDDUNGEONGUIDE2 = "/oxdungeons"
    SlashCmdList.OXEDDUNGEONGUIDE = function(msg)
        msg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if msg == "options" or msg == "config" then ShowOptions() else Toggle() end
    end

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "dungeonguide",
        name     = "Dungeon Guide",
        version  = "1.0.0",
        added    = 20261202,
        updated  = 20261202,
        client   = "forever",
        author   = "Oxed",
        category = "groups",
        keywords = { "dungeon", "raid", "guide", "handbook", "boss", "loot", "journal", "entrance", "forever" },
        desc     = "Every Forever dungeon and raid: levels, entrance pin, bosses and their loot.",
        icon     = ICON,
        defaults = DEFAULTS,
        quick = {
            { text = L["Show or hide"], func = function() Toggle() end },
            { text = L["Options"], func = function() ShowOptions() end },
        },
        -- The card's button opens the guide itself; its settings are behind
        -- the gear in the guide's top right corner.
        OnOptionsShow = function() OpenGuide(true) end,
        OnOpen = function() Toggle() end,
        OnEnable = function(_, cfg)
            settings = cfg
            local icon = MinimapIcon()
            if icon then icon:Apply(true) end
            Start()
        end,
        OnDisable = function()
            if minimapIcon then minimapIcon:Apply(false) end
            Stop()
        end,
    })
end)
