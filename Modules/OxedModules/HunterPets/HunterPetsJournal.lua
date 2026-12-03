-- ============================================================================
-- Hunter Pets, second file: the hunter's own journal. HunterPets.lua loads
-- first and hands its functions over through OxedHub.HunterPetsPrivate; this
-- file answers through OxedHub.HunterPetsJournal (J below).
--
--   * the ranks the hunter knows: read from Beast Training (Forever's trainer
--     window), from the pet's spellbook and from the beasts tamed (the
--     stable's creature ids). Then every beast shows what it would teach you
--     that you do not know yet, and the bestiary can list only those.
--   * My pet: experience, loyalty, training points, armour, resistances,
--     diet, the food in your bags (click one to feed it, out of combat; the
--     page learns what the pet eats and what it refuses), each ability's next
--     step, and the stable as it was at the last visit to a stable master.
--   * Beast Lore: a beast cast on is marked studied. Beasts of a pet family
--     that the data does not know are noted and can be exported.
--   * a panel under the target frame for beasts (off by default) and pins on
--     the world map: beasts that teach you something new, the wishlist and
--     the pet trainers.
--
-- Settings that differ per character (ranks, tamed beasts, the stable) live
-- in settings.chars["Name-Realm"], made when first needed. Never in DEFAULTS.
-- ============================================================================

local addonName, OxedHub = ...
local P = OxedHub.HunterPetsPrivate
if not P then return end   -- HunterPets.lua did not load; nothing to add to
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local T, Plain, Secret = P.T, P.Plain, P.Secret

local J = {}
OxedHub.HunterPetsJournal = J

local BEAST_TRAINING, BEAST_LORE, FEED_PET = 5149, 1462, 6991
local GREEN, GREY, GOLD = "|cff40ff40", "|cff909090", "|cffffd100"

local events = CreateFrame("Frame")
local started = false

local function S() return P.Settings() end
local function Active() return P.Active() and S() ~= nil end
local function InCombat() return InCombatLockdown and InCombatLockdown() or false end

-- ── Per character ───────────────────────────────────────────────────────────

local function CharKey()
    local name = Plain(UnitName, "player")
    if type(name) ~= "string" then return nil end
    local realm = GetRealmName and Plain(GetRealmName)
    return name .. "-" .. (type(realm) == "string" and realm or "")
end

local function Char()
    local s = S()
    local key = s and CharKey()
    if not key then return nil end
    if type(s.chars) ~= "table" then s.chars = {} end
    local c = s.chars[key]
    if type(c) ~= "table" then
        c = {}
        s.chars[key] = c
    end
    if type(c.ranks) ~= "table" then c.ranks = {} end       -- ability key -> best rank, from Beast Training
    if type(c.petRanks) ~= "table" then c.petRanks = {} end -- the same from pets' spellbooks
    if type(c.tamed) ~= "table" then c.tamed = {} end       -- creature ids of the beasts tamed
    if type(c.studied) ~= "table" then c.studied = {} end   -- npc id -> time of Beast Lore
    if type(c.stable) ~= "table" then c.stable = {} end     -- the stable at the last visit
    return c
end

-- Account-wide lists, made when first needed.
local function List(name)
    local s = S()
    if not s then return {} end
    if type(s[name]) ~= "table" then s[name] = {} end
    return s[name]
end

-- ── Names ───────────────────────────────────────────────────────────────────

local nameToKey, nameBuiltAt = nil, 0

-- The ability key for a name as the game writes it ("Bite", "Morsure",
-- "Bite (Rank 3)", "Bite 3"), in any language.
local function AbilityKey(name)
    if type(name) ~= "string" or Secret(name) or name == "" then return nil end
    local clean = name:gsub("%s*%(.-%)%s*$", ""):gsub("%s+%d+$", "")
    clean = clean:lower()
    if nameToKey and nameToKey[clean] then return nameToKey[clean] end
    -- Spell names can arrive late: build again on a miss, now and then.
    if nameToKey and GetTime() - nameBuiltAt < 10 then return nil end
    nameToKey, nameBuiltAt = {}, GetTime()
    for key, ab in pairs(P.Abilities()) do
        if type(ab.name) == "string" then nameToKey[ab.name:lower()] = key end
        for _, rank in ipairs(ab.ranks or {}) do
            local n = rank.spell_id and P.SpellName(rank.spell_id)
            if type(n) == "string" and not Secret(n) then nameToKey[n:lower()] = key end
        end
    end
    return nameToKey[clean]
end

local function RankOf(text, name)
    local r = type(text) == "string" and not Secret(text) and tonumber(text:match("(%d+)")) or nil
    if not r and type(name) == "string" and not Secret(name) then r = tonumber(name:match("(%d+)%D*$")) end
    return r or 1
end

local FAMILY_ALIAS = { ["Owl"] = "Bird of Prey", ["Wind Serpents"] = "Wind Serpent" }
local familyByLocal

-- The English family name the data uses, from the client's own word.
local function EnglishFamily(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    local fams = P.Families()
    if fams[name] then return name end
    if FAMILY_ALIAS[name] then return FAMILY_ALIAS[name] end
    if not familyByLocal then
        familyByLocal = {}
        if C_CreatureInfo and C_CreatureInfo.GetCreatureFamilyInfo then
            for en, fam in pairs(fams) do
                local info = fam.id and Plain(C_CreatureInfo.GetCreatureFamilyInfo, fam.id)
                if type(info) == "table" and type(info.name) == "string" and not Secret(info.name) then
                    familyByLocal[info.name] = en
                end
            end
        end
    end
    return familyByLocal[name]
end

local english = (GetLocale and GetLocale() or "enUS"):find("^en") ~= nil

-- A beast's name in the client's language once it has been seen, else the
-- data's English name.
function J.Name(id, npc)
    local s = S()
    local own = s and type(s.names) == "table" and s.names[id]
    return own or (npc and npc.name) or "?"
end

-- ── What the hunter knows ───────────────────────────────────────────────────

local tamedCache, tamedFor
local function TamedRanks(c)
    if tamedCache and tamedFor == c then return tamedCache end
    tamedCache, tamedFor = {}, c
    for id in pairs(c.tamed) do
        for _, t in ipairs(P.TeachInfo(id) or {}) do
            if t.key and t.rank > (tamedCache[t.key] or 0) then tamedCache[t.key] = t.rank end
        end
    end
    return tamedCache
end

local version = 0      -- goes up whenever what the hunter knows changes
local function Changed()
    tamedCache = nil
    version = version + 1
end

-- Best rank of an ability the hunter knows. Beast Training is the word on
-- it once read; until then the pets' spellbooks stand in. Beasts tamed count
-- either way: they are the only record of pets the hunter no longer keeps.
local function KnownRank(key)
    local c = Char()
    if not (c and key) then return 0 end
    local base
    if next(c.ranks) then base = c.ranks[key] else base = c.petRanks[key] end
    return math.max(base or 0, TamedRanks(c)[key] or 0)
end
J.KnownRank = KnownRank

function J.HasKnowledge()
    local c = Char()
    return c ~= nil and (next(c.ranks) ~= nil or next(c.petRanks) ~= nil or next(c.tamed) ~= nil)
end

-- The ranks a beast teaches above what the hunter knows, or nil.
function J.NewRanks(id)
    local info = P.TeachInfo(id)
    if not (info and J.HasKnowledge()) then return nil end
    local out
    for _, t in ipairs(info) do
        if t.key and t.rank > KnownRank(t.key) then
            out = out or {}
            out[#out + 1] = t
        end
    end
    return out
end

function J.TeachesNew(id) return J.NewRanks(id) ~= nil end

-- "Bite 3, Dash 1" with new ranks green and known ones grey; nil when the
-- beast teaches nothing.
function J.TeachLine(id)
    local info = P.TeachInfo(id)
    if not info then return nil end
    local know = J.HasKnowledge()
    local parts = {}
    for _, t in ipairs(info) do
        local text = t.name .. " " .. t.rank
        if not know or not t.key then
            text = "|cffe6cc80" .. text .. "|r"
        elseif t.rank > KnownRank(t.key) then
            text = GREEN .. text .. "|r"
        else
            text = GREY .. text .. "|r"
        end
        parts[#parts + 1] = text
    end
    return table.concat(parts, ", ")
end

-- For an ability's row: the rank you know and the best one a beast at your
-- level would teach you. Also returns that beast's id.
function J.AbilityNote(key)
    local ab = P.Abilities()[key]
    if not (ab and not ab.passive and J.HasKnowledge()) then return nil end
    local known = KnownRank(key)
    local mine = P.PlayerLevel()
    local best, bestID
    for _, rank in ipairs(ab.ranks or {}) do
        local r = rank.rank or 1
        if r > known and r > (best or 0) then
            for _, id in ipairs(rank.npc_ids or {}) do
                local npc = P.NPCs()[id]
                if npc and (npc.min or 0) <= mine then
                    best, bestID = r, id
                    break
                end
            end
        end
    end
    local text = known > 0 and string.format(T("You know rank %d"), known) or T("Not learned yet")
    if best then text = text .. "  " .. GREEN .. string.format(T("Rank %d to tame"), best) .. "|r" end
    return text, bestID
end

function J.IsStudied(id)
    local c = Char()
    return c and c.studied[id] ~= nil or false
end

-- Seen near you lately but its card not opened yet.
function J.IsFresh(id)
    local s = S()
    if not (s and type(s.seen) == "table" and s.seen[id]) then return false end
    local opened = type(s.opened) == "table" and s.opened[id]
    return not opened and time() - (s.seen[id].t or 0) < 3 * 86400
end

function J.CardOpened(id)
    List("opened")[id] = true
end

-- Lines for a beast's tooltip.
function J.TooltipLines(tt, id)
    local new = J.NewRanks(id)
    if new then
        local names = {}
        for _, t in ipairs(new) do names[#names + 1] = t.name .. " " .. t.rank end
        tt:AddLine(T("New for you") .. ": " .. table.concat(names, ", "), 0.25, 1, 0.25, true)
    end
    if J.IsStudied(id) then tt:AddLine(T("Studied with Beast Lore"), 0.6, 0.85, 1) end
end

-- Lines for the beast card.
function J.CardLines(id)
    local lines = {}
    local c = Char()
    local new = J.NewRanks(id)
    if new then
        local names = {}
        for _, t in ipairs(new) do names[#names + 1] = t.name .. " " .. t.rank end
        lines[#lines + 1] = GOLD .. T("New for you") .. ":|r " .. GREEN .. table.concat(names, ", ") .. "|r"
    elseif P.TeachInfo(id) and J.HasKnowledge() then
        lines[#lines + 1] = GREY .. T("You know everything it teaches.") .. "|r"
    end
    if c and c.studied[id] then lines[#lines + 1] = GOLD .. T("Studied with Beast Lore") .. "|r" end
    if c and c.tamed[id] then lines[#lines + 1] = GOLD .. T("You have tamed one.") .. "|r" end
    return lines
end

-- ── Reading what the hunter knows ───────────────────────────────────────────

local TRAINER_TYPES = { available = true, unavailable = true, used = true }
local reading, btCastAt, readAt = false, 0, 0

-- Beast Training opens the trainer window with no trainer standing there.
local function IsBeastTraining()
    if GetTime() - btCastAt < 6 then return true end
    local ok, npc = pcall(UnitExists, "npc")
    return ok and not Secret(npc) and not npc
end

local function ReadBeastTraining()
    if reading or not Active() or not (GetNumTrainerServices and GetTrainerServiceInfo) then return end
    if not IsBeastTraining() then return end
    -- Switching the window's filters for the read sends TRAINER_UPDATE again;
    -- what the hunter knows cannot change that fast, so one read is enough.
    if GetTime() - readAt < 2 then return end
    local c = Char()
    if not c then return end
    reading, readAt = true, GetTime()
    -- The window may hide ranks already known: show every kind for the read
    -- and put the player's choice back.
    local get, set = GetTrainerServiceTypeFilter, SetTrainerServiceTypeFilter
    local hidden = {}
    if get and set then
        for kind in pairs(TRAINER_TYPES) do
            local ok, on = pcall(get, kind)
            if ok and not Secret(on) and not on then
                hidden[#hidden + 1] = kind
                pcall(set, kind, true)
            end
        end
    end
    local found = {}
    local n = Plain(GetNumTrainerServices)
    for i = 1, type(n) == "number" and n or 0 do
        local ok, name, a, b = pcall(GetTrainerServiceInfo, i)
        if ok and type(name) == "string" and not Secret(name) and not Secret(a) and not Secret(b) then
            local kind, sub = a, b
            if not TRAINER_TYPES[kind] then kind, sub = b, a end
            if TRAINER_TYPES[kind] then
                local key = AbilityKey(name)
                if key then
                    local r = RankOf(sub, name)
                    if r > (found[key] or 0) then found[key] = r end
                end
            end
        end
    end
    for _, kind in ipairs(hidden) do pcall(set, kind, false) end
    reading = false
    if not next(found) then return end
    local fresh = next(c.ranks) == nil
    for key, r in pairs(found) do
        if r > (c.ranks[key] or 0) then c.ranks[key] = r end
    end
    c.trainedAt = time()
    Changed()
    if fresh then P.Say(T("Read Beast Training: the bestiary now shows what each beast would teach you that you do not know.")) end
    P.Refresh()
    if J.UpdateMapPins then J.UpdateMapPins(true) end
end

-- The pet's abilities now: ability key -> rank.
local function CurrentPetRanks()
    local out = {}
    local count = HasPetSpells or (C_SpellBook and C_SpellBook.HasPetSpells)
    local n = count and Plain(count)
    if type(n) ~= "number" or n <= 0 then return out end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
    for i = 1, math.min(n, 40) do
        local name, rank
        if GetSpellBookItemName then name, rank = Plain(GetSpellBookItemName, i, BOOKTYPE_PET or "pet") end
        if not name and GetSpellName then name, rank = Plain(GetSpellName, i, BOOKTYPE_PET or "pet") end
        if not name and bank and C_SpellBook and C_SpellBook.GetSpellBookItemName then
            name, rank = Plain(C_SpellBook.GetSpellBookItemName, i, bank)
        end
        local key = AbilityKey(name)
        if key then
            local r = RankOf(rank, name)
            if r > (out[key] or 0) then out[key] = r end
        end
    end
    return out
end
J.CurrentPetRanks = CurrentPetRanks

local function ReadPetBook()
    if not Active() or not P.HasPet() then return end
    local c = Char()
    if not c then return end
    local changed = false
    for key, r in pairs(CurrentPetRanks()) do
        if r > (c.petRanks[key] or 0) then
            c.petRanks[key] = r
            changed = true
        end
    end
    if changed then
        Changed()
        P.Refresh()
    end
end

-- Pets from the stable's own lists: active ones and stabled ones.
local function StableList()
    local pets = {}
    local C = C_StableInfo
    local function Add(name, level, family, loyalty, creatureID, active)
        if type(name) ~= "string" or Secret(name) or name == "" then return end
        pets[#pets + 1] = {
            name = name,
            level = type(level) == "number" and not Secret(level) and level or nil,
            family = type(family) == "string" and not Secret(family) and family or nil,
            loyalty = type(loyalty) == "string" and not Secret(loyalty) and loyalty ~= "" and loyalty or nil,
            creatureID = type(creatureID) == "number" and not Secret(creatureID) and creatureID or nil,
            active = active or nil,
        }
    end
    local listed = false
    for _, which in ipairs({ "GetActivePetList", "GetStabledPetList" }) do
        if C and C[which] then
            local ok, list = pcall(C[which])
            if ok and type(list) == "table" then
                listed = true
                for _, p in ipairs(list) do
                    if type(p) == "table" then
                        Add(p.name, p.level, p.familyName, p.loyaltyName, p.creatureID, which == "GetActivePetList")
                    end
                end
            end
        end
    end
    if not listed and GetStablePetInfo and GetNumStableSlots then
        -- Older clients: the pet you have from the unit, the stabled ones by slot.
        if P.HasPet() then
            Add(Plain(UnitName, "pet"), Plain(UnitLevel, "pet"), Plain(UnitCreatureFamily, "pet"),
                GetPetLoyalty and Plain(GetPetLoyalty), nil, true)
        end
        local slots = Plain(GetNumStableSlots)
        for i = 1, type(slots) == "number" and slots or 0 do
            local ok, _, name, level, family, loyalty = pcall(GetStablePetInfo, i)
            if ok then Add(name, level, family, loyalty, nil, false) end
        end
    end
    return pets
end

-- atMaster: the list is the whole stable and is kept for the My pet page.
local function ReadStable(atMaster)
    if not Active() then return end
    local c = Char()
    if not c then return end
    local pets = StableList()
    local changed = false
    for _, p in ipairs(pets) do
        if p.creatureID and P.NPCs()[p.creatureID] and not c.tamed[p.creatureID] then
            c.tamed[p.creatureID] = time()
            changed = true
        end
    end
    if atMaster and #pets > 0 then
        c.stable = pets
        c.stableAt = time()
    end
    if changed then Changed() end
    if changed or atMaster then P.Refresh() end
end

-- ── Beasts met ──────────────────────────────────────────────────────────────

local loggedAt = {}

-- Called for every beast the module notices (nameplate, mouse, target).
-- Keeps its name in the client's language, and notes a beast of a pet
-- family that the data does not have.
function J.Seen(unit, id, npc)
    local s = S()
    if not (s and id) then return end
    if npc then
        if not english then
            local name = Plain(UnitName, unit)
            if type(name) == "string" and name ~= "" then List("names")[id] = name end
        end
        return
    end
    if loggedAt[id] then return end
    loggedAt[id] = true
    local fam = EnglishFamily(Plain(UnitCreatureFamily, unit))
    if not fam then return end
    local found = List("found")
    if found[id] then return end
    local name = Plain(UnitName, unit)
    local level = Plain(UnitLevel, unit)
    local mapID, x, y = P.PlayerSpot()
    found[id] = {
        n = type(name) == "string" and name or "?", f = fam,
        l = type(level) == "number" and level or nil,
        m = mapID, x = x, y = y, t = time(),
    }
end

local function OnBeastLore()
    local c = Char()
    local id = P.NpcIDFromUnit("target")
    if not (c and id) then return end
    c.studied[id] = time()
    local npc = P.NPCs()[id]
    if not npc then
        loggedAt[id] = nil
        J.Seen("target", id, nil)
    end
    P.Refresh()
end

-- ── Panel under the target frame ────────────────────────────────────────────

local panel

local function PlacePanel()
    local s = S()
    panel:ClearAllPoints()
    if s and s.tpPoint then
        panel:SetPoint(s.tpPoint, UIParent, s.tpPoint, s.tpX or 0, s.tpY or 0)
    elseif TargetFrame then
        panel:SetPoint("TOPLEFT", TargetFrame, "BOTTOMLEFT", 10, 18)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
    end
end

local function BuildPanel()
    if panel then return panel end
    local f = CreateFrame("Frame", "OxedHubHunterPetsTargetPanel", UIParent)
    panel = f
    f:SetSize(240, 50)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.65)
    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", 0, 0)
    edge:SetPoint("TOPRIGHT", 0, 0)
    edge:SetHeight(2)
    edge:SetColorTexture(0.9, 0.75, 0.3, 0.8)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(30, 30)
    f.icon:SetPoint("LEFT", 6, 0)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 6, 0)
    f.title:SetPoint("RIGHT", -6, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.line = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.line:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.line:SetPoint("RIGHT", -6, 0)
    f.line:SetJustifyH("LEFT")
    f.line:SetJustifyV("TOP")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local s = S()
        if s then
            local p, _, _, x, y = self:GetPoint(1)
            s.tpPoint, s.tpX, s.tpY = p, x, y
        end
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            local s = S()
            if s then s.tpPoint, s.tpX, s.tpY = nil, nil, nil end
            PlacePanel()
        end
    end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Oxed " .. T("Hunter Pets"))
        GameTooltip:AddLine(T("Drag to move. Right-click: back under the target frame."), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:Hide()
    PlacePanel()
    return f
end

function J.UpdateTargetPanel()
    local s = S()
    if not (Active() and s and s.targetPanel) then
        if panel then panel:Hide() end
        return
    end
    local id = P.NpcIDFromUnit("target")
    local npc = id and P.NPCs()[id]
    local found = id and not npc and type(s.found) == "table" and s.found[id]
    if not (npc or found) then
        if panel then panel:Hide() end
        return
    end
    BuildPanel()
    PlacePanel()
    if npc then
        local fam = P.Families()[npc.family or ""]
        panel.icon:SetTexture(fam and fam.icon or P.ICON)
        local tag = J.IsStudied(id) and ("  " .. GREY .. T("studied") .. "|r") or ""
        panel.title:SetText(GOLD .. (npc.family or "?") .. "|r  " .. T("Level") .. " " .. P.LevelText(npc) .. tag)
        local line = J.TeachLine(id)
        panel.line:SetText(line or (GREY .. T("Teaches nothing when tamed.") .. "|r"))
    else
        panel.icon:SetTexture(P.ICON)
        panel.title:SetText(GOLD .. (found.f or "?") .. "|r")
        panel.line:SetText(T("Not in the bestiary yet. Noted for the export."))
    end
    panel:SetHeight(math.max(44, 20 + panel.line:GetStringHeight() + 8))
    panel:Show()
end

-- ── Pins on the world map ───────────────────────────────────────────────────

local MAP_MAX, MAP_PER_BEAST = 150, 4
local mapPins = {}
local mapHooked = false
local pinCache = { map = nil, version = -1, level = -1, list = {} }

local function Canvas()
    local m = WorldMapFrame
    return m and m.ScrollContainer and m.ScrollContainer.Child or nil
end

local function MapPin(i, canvas)
    local p = mapPins[i]
    if p then return p end
    p = CreateFrame("Button", nil, canvas)
    p:SetSize(16, 16)
    p:RegisterForClicks("LeftButtonUp")
    p.ring = p:CreateTexture(nil, "BACKGROUND")
    p.ring:SetAllPoints()
    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetPoint("TOPLEFT", 2, -2)
    p.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    p.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    p:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if e.npc then
            GameTooltip:AddLine(J.Name(e.id, e.npc), 1, 0.82, 0)
            GameTooltip:AddLine((e.npc.family or "") .. ", " .. T("Level") .. " " .. P.LevelText(e.npc), 0.8, 0.8, 0.8)
            local line = J.TeachLine(e.id)
            if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
            GameTooltip:AddLine(T("Click: its card. Shift-click: map pin."), 0.6, 1, 0.6)
        else
            GameTooltip:AddLine(e.label or "", 1, 0.82, 0)
            GameTooltip:AddLine(T("Pet Trainer"), 0.8, 0.8, 0.8)
            GameTooltip:AddLine(T("Shift-click: map pin."), 0.6, 1, 0.6)
        end
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p:SetScript("OnClick", function(self)
        local e = self.entry
        if not e then return end
        if IsShiftKeyDown() then
            P.SetPin(e.map, e.x, e.y, e.npc and J.Name(e.id, e.npc) or e.label)
        elseif e.npc then
            P.ShowCard(e.id)
        end
    end)
    mapPins[i] = p
    return p
end

-- What goes on this map, worked out again only when the map, the level or
-- what the hunter knows changed.
local function PinList(mapID)
    local s = S()
    local level = P.PlayerLevel()
    if pinCache.map == mapID and pinCache.version == version and pinCache.level == level then return pinCache.list end
    local out = {}
    local function Beast(id, npc, kind)
        local pts = P.Points(npc.maps and npc.maps[mapID])
        if #pts == 0 then return end
        local step = math.max(1, math.ceil(#pts / MAP_PER_BEAST))
        for i = 1, #pts, step do
            out[#out + 1] = { kind = kind, id = id, npc = npc, map = mapID, x = pts[i].x, y = pts[i].y }
        end
    end
    local wish = type(s.wish) == "table" and s.wish or {}
    for id, npc in pairs(P.NPCs()) do
        if npc.maps and npc.maps[mapID] then
            if s.mapWish and wish[id] then
                Beast(id, npc, "wish")
            elseif s.mapNew and (npc.min or 0) <= level and J.TeachesNew(id) then
                Beast(id, npc, "new")
            end
        end
    end
    if s.mapTrainers then
        local side = P.PlayerSide()
        for _, t in pairs(P.Trainers()) do
            if t.ui_map_id == mapID and (t.side == "both" or not side or t.side == side) then
                for _, c in ipairs(t.coords or {}) do
                    out[#out + 1] = { kind = "trainer", label = t.name, map = mapID, x = c.x / 100, y = c.y / 100 }
                end
            end
        end
    end
    pinCache.map, pinCache.version, pinCache.level, pinCache.list = mapID, version, level, out
    return out
end

local PIN_RING = { new = { 0.25, 1, 0.25 }, wish = { 1, 0.82, 0 }, trainer = { 0.35, 0.7, 1 } }

-- force: what the hunter knows changed.
function J.UpdateMapPins(force)
    if force then pinCache.map = nil end
    local map, canvas = WorldMapFrame, Canvas()
    if not (map and canvas) then return end
    local n = 0
    local s = S()
    if Active() and s and map:IsShown() and (s.mapNew or s.mapWish or s.mapTrainers) then
        local mapID = map.GetMapID and map:GetMapID()
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        local cs = map.GetCanvasScale and map:GetCanvasScale() or 1
        if type(cs) ~= "number" or cs <= 0 then cs = 1 end
        if mapID and w and h and w > 0 and h > 0 then
            for _, e in ipairs(PinList(mapID)) do
                if n >= MAP_MAX then break end
                n = n + 1
                local p = MapPin(n, canvas)
                p.entry = e
                -- The canvas grows with the zoom; the pins keep their size.
                p:SetScale(1 / cs)
                p:ClearAllPoints()
                p:SetPoint("CENTER", canvas, "TOPLEFT", e.x * w * cs, -e.y * h * cs)
                p:SetFrameLevel(canvas:GetFrameLevel() + 50)
                local ring = PIN_RING[e.kind] or PIN_RING.trainer
                p.ring:SetColorTexture(ring[1], ring[2], ring[3], 0.95)
                if e.npc then
                    local fam = P.Families()[e.npc.family or ""]
                    p.icon:SetTexture(fam and fam.icon or P.ICON)
                else
                    p.icon:SetTexture("Interface\\Icons\\Ability_Hunter_BeastTraining")
                end
                p:Show()
            end
        end
    end
    for i = n + 1, #mapPins do
        mapPins[i]:Hide()
        mapPins[i].entry = nil
    end
end

local function HookMap()
    if mapHooked or not WorldMapFrame then return end
    mapHooked = true
    WorldMapFrame:HookScript("OnShow", function() J.UpdateMapPins() end)
    WorldMapFrame:HookScript("OnHide", function() J.UpdateMapPins() end)
    if WorldMapFrame.OnMapChanged then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function() J.UpdateMapPins() end)
    end
    if WorldMapFrame.OnCanvasScaleChanged then
        hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function() J.UpdateMapPins() end)
    end
end

-- ── Feeding from the bags ───────────────────────────────────────────────────
-- Secure buttons, so the click itself feeds: "/cast Feed Pet" then "/use" on
-- the bag slot. They hang from UIParent (a secure child would make the whole
-- bestiary window protected) and are only shown out of combat: they go away
-- when a fight starts, while hiding them is still allowed.

local FOOD_MAX = 8
local foodButtons = {}
local pendingFood

-- Hidden and unanchored: a secure button anchored to the bestiary would
-- make the window protected in a fight.
local function HideFood()
    if InCombat() then return end
    for _, b in ipairs(foodButtons) do
        b:Hide()
        b:ClearAllPoints()
    end
end
J.HideFood = HideFood

local function FoodButton(i)
    local b = foodButtons[i]
    if b or InCombat() then return b end
    b = CreateFrame("Button", "OxedHubHunterPetsFood" .. i, UIParent, "SecureActionButtonTemplate")
    b:SetSize(34, 34)
    b:SetFrameStrata("DIALOG")
    b:RegisterForClicks("LeftButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.liked = b:CreateTexture(nil, "OVERLAY")
    b.liked:SetSize(12, 12)
    b.liked:SetPoint("TOPLEFT", 1, -1)
    b.liked:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("PreClick", function(self)
        pendingFood = { id = self.itemID, family = self.family, at = GetTime() }
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.bag and self.slot then pcall(GameTooltip.SetBagItem, GameTooltip, self.bag, self.slot) end
        if self.isLiked then GameTooltip:AddLine(T("Your pet has eaten this before."), 0.25, 1, 0.25) end
        GameTooltip:AddLine(T("Click: feed it to your pet."), 0.6, 1, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    foodButtons[i] = b
    return b
end

-- What can be offered: food and drink, and raw meat and fish (trade goods).
local function MaybeFood(classID, subID)
    return (classID == 0 and subID == 5) or (classID == 7 and subID == 8)
end

-- Food in the bags that this family has not refused, eaten-before first.
local function BagFood(family)
    local no = family and List("foodNo")[family] or {}
    local yes = family and List("foodYes")[family] or {}
    local byID, out = {}, {}
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local itemAt = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (numSlots and itemAt and instant) then return out end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local slots = Plain(numSlots, bag)
        for slot = 1, type(slots) == "number" and slots or 0 do
            local id = Plain(itemAt, bag, slot)
            if type(id) == "number" and not no[id] then
                local ok, _, _, _, _, icon, classID, subID = pcall(instant, id)
                if ok and (MaybeFood(classID, subID) or yes[id]) then
                    local count = 1
                    if C_Container and C_Container.GetContainerItemInfo then
                        local info = Plain(C_Container.GetContainerItemInfo, bag, slot)
                        if type(info) == "table" and type(info.stackCount) == "number" then count = info.stackCount end
                    elseif GetContainerItemInfo then
                        local _, c = Plain(GetContainerItemInfo, bag, slot)
                        if type(c) == "number" then count = c end
                    end
                    local e = byID[id]
                    if e then
                        e.count = e.count + count
                    else
                        e = { id = id, bag = bag, slot = slot, count = count, icon = icon, liked = yes[id] and true or false }
                        byID[id] = e
                        out[#out + 1] = e
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.liked ~= b.liked then return a.liked end
        if a.count ~= b.count then return a.count > b.count end
        return a.id < b.id
    end)
    return out
end

local function FoodAnswer(ate)
    local f = pendingFood
    pendingFood = nil
    if not (f and f.id and f.family and GetTime() - f.at < 4) then return end
    local yes, no = List("foodYes"), List("foodNo")
    yes[f.family] = yes[f.family] or {}
    no[f.family] = no[f.family] or {}
    if ate then
        yes[f.family][f.id] = true
        no[f.family][f.id] = nil
    else
        no[f.family][f.id] = true
        yes[f.family][f.id] = nil
    end
end

-- ── My pet page ─────────────────────────────────────────────────────────────

local page
local ABILITY_ROWS, STABLE_ROWS = 11, 4
local RESIST = { { 2, "Fire" }, { 3, "Nature" }, { 4, "Frost" }, { 5, "Shadow" }, { 6, "Arcane" } }

local function Text(parent, template, x, y, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    fs:SetPoint("TOPLEFT", x, y)
    if width then fs:SetWidth(width) end
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    return fs
end

local function BuildPage(win)
    if page then return page end
    local f = CreateFrame("Frame", nil, win)
    page = f
    f:SetPoint("TOPLEFT", win, "TOPLEFT", 18, -80)
    f:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -18, 14)
    f:SetFrameLevel(win:GetFrameLevel() + 5)
    f:SetScript("OnHide", function() HideFood() end)

    f.portrait = f:CreateTexture(nil, "ARTWORK")
    f.portrait:SetSize(56, 56)
    f.portrait:SetPoint("TOPLEFT", 8, -8)
    f.name = Text(f, "GameFontNormalLarge", 72, -10, 240)
    f.name:SetWordWrap(false)
    f.sub = Text(f, "GameFontHighlightSmall", 72, -32, 240)
    f.mood = Text(f, "GameFontHighlightSmall", 72, -48, 240)

    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetPoint("TOPLEFT", 8, -72)
    bar:SetSize(300, 14)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.58, 0.0, 0.55)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0, 0, 0, 0.5)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("CENTER")
    f.xp = bar

    f.facts = Text(f, "GameFontHighlightSmall", 8, -94, 310)
    f.facts:SetSpacing(3)

    f.foodTitle = Text(f, "GameFontNormal", 330, -8)
    f.foodTitle:SetText(T("Food in your bags"))
    f.foodNote = Text(f, "GameFontDisableSmall", 330, -28, 260)
    f.foodSpots = {}
    for i = 1, FOOD_MAX do
        local spot = CreateFrame("Frame", nil, f)
        spot:SetSize(34, 34)
        spot:SetPoint("TOPLEFT", 330 + ((i - 1) % 4) * 40, -26 - math.floor((i - 1) / 4) * 38)
        f.foodSpots[i] = spot
    end

    f.stableTitle = Text(f, "GameFontNormal", 330, -108)
    f.stableTitle:SetText(T("Stable"))
    f.stableNote = Text(f, "GameFontDisableSmall", 400, -110, 190)
    f.stableNote:SetWordWrap(false)
    f.stableRows = {}
    for i = 1, STABLE_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(16)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 330, -126 - (i - 1) * 17)
        r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -126 - (i - 1) * 17)
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.text:SetAllPoints()
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.82, 0.4, 0.1)
        r:SetScript("OnClick", function(self) if self.npcID then P.ShowCard(self.npcID) end end)
        r:Hide()
        f.stableRows[i] = r
    end

    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, 0.12)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 8, -200)
    divider:SetPoint("TOPRIGHT", -8, -200)
    f.abTitle = Text(f, "GameFontNormal", 8, -208)
    f.abTitle:SetText(T("Abilities and what comes next"))
    f.abRows = {}
    for i = 1, ABILITY_ROWS do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(21)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -228 - (i - 1) * 22)
        r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -228 - (i - 1) * 22)
        local bg = r:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0.06)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.82, 0.4, 0.08)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 2, 0)
        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetWidth(150)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.note = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.note:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
        r.note:SetPoint("RIGHT", -4, 0)
        r.note:SetJustifyH("LEFT")
        r.note:SetWordWrap(false)
        r:SetScript("OnClick", function(self) if self.npcID then P.ShowCard(self.npcID) end end)
        r:SetScript("OnEnter", function(self)
            if not self.spellID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if not pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID) then
                GameTooltip:AddLine(self.name:GetText() or "")
            end
            if self.npcID then GameTooltip:AddLine(T("Click: the beast's card."), 0.6, 1, 0.6) end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:Hide()
        f.abRows[i] = r
    end
    f.none = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.none:SetPoint("TOPLEFT", 8, -10)
    f.none:SetWidth(300)
    f.none:SetJustifyH("LEFT")
    f.none:SetText(T("No pet out. Call Pet to see its page."))
    f.none:Hide()
    f:Hide()
    return f
end

-- The next thing to do for one ability: text, and the beast to tame if any.
local function NextStep(key, have, petLevel)
    local ab = P.Abilities()[key]
    local nextRank = ab and ab.ranks and ab.ranks[have + 1]
    if not nextRank then return GREY .. T("Highest rank") .. "|r" end
    local r = nextRank.rank or (have + 1)
    local need = nextRank.pet_level
    if need and petLevel and petLevel < need then
        return string.format(T("Rank %d at pet level %d"), r, need)
    end
    if ab.passive then return string.format(T("Rank %d from the pet trainer"), r) end
    if KnownRank(key) >= r then
        return GREEN .. string.format(T("Rank %d: teach it with Beast Training (%d points)"), r, nextRank.training_cost or 0) .. "|r"
    end
    local mine = P.PlayerLevel()
    local bestID, best
    for _, id in ipairs(nextRank.npc_ids or {}) do
        local npc = P.NPCs()[id]
        if npc and (npc.min or 0) <= mine and (not best or (npc.min or 0) > (best.min or 0)) then
            bestID, best = id, npc
        end
    end
    if best then
        return string.format(T("Rank %d: tame %s (level %s)"), r, J.Name(bestID, best), P.LevelText(best)), bestID
    end
    return GREY .. string.format(T("Rank %d: no beast at your level teaches it yet"), r) .. "|r"
end

local function AbilityList(family, have)
    local keys, seen = {}, {}
    for key in pairs(have) do
        if P.Abilities()[key] then
            keys[#keys + 1] = key
            seen[key] = true
        end
    end
    if family then
        for key, ab in pairs(P.Abilities()) do
            if not seen[key] and not ab.passive then
                for _, f in ipairs(ab.learned_by or {}) do
                    if f == family then
                        keys[#keys + 1] = key
                        seen[key] = true
                        break
                    end
                end
            end
        end
    end
    table.sort(keys, function(a, b)
        local ha, hb = (have[a] or 0) > 0, (have[b] or 0) > 0
        if ha ~= hb then return ha end
        return (P.Abilities()[a].name or a) < (P.Abilities()[b].name or b)
    end)
    return keys
end

local function DrawFood(f, family, out)
    local list = out and family and BagFood(family) or {}
    local shown = 0
    if not InCombat() then
        for i = 1, FOOD_MAX do
            local e = list[i]
            local b = e and FoodButton(i)
            if b and e then
                shown = shown + 1
                b.itemID, b.family, b.bag, b.slot, b.isLiked = e.id, family, e.bag, e.slot, e.liked
                b:SetAttribute("type1", "macro")
                b:SetAttribute("macrotext1", "/cast " .. (P.SpellName(FEED_PET) or "Feed Pet") .. "\n/use " .. e.bag .. " " .. e.slot)
                b.icon:SetTexture(e.icon or P.ICON)
                b.count:SetText(e.count > 1 and e.count or "")
                b.liked:SetShown(e.liked)
                b:ClearAllPoints()
                b:SetPoint("CENTER", f.foodSpots[i], "CENTER")
                b:SetFrameLevel(f:GetFrameLevel() + 20)
                b:Show()
            elseif foodButtons[i] then
                foodButtons[i]:Hide()
            end
        end
    end
    if not out then
        f.foodNote:SetText(T("Call your pet to feed it from here."))
    elseif InCombat() then
        f.foodNote:SetText(T("Feeding from here waits until the fight ends."))
    elseif shown == 0 then
        f.foodNote:SetText(T("No food in your bags that your pet has not refused."))
    else
        f.foodNote:SetText("")
    end
    f.foodNote:SetShown(f.foodNote:GetText() ~= "")
end

local function DrawStable(f, c)
    local list = c and c.stable or {}
    for i, r in ipairs(f.stableRows) do
        local p = list[i]
        if p then
            local fam = p.family and EnglishFamily(p.family) or p.family
            local text = (p.active and GOLD or "|cffffffff") .. p.name .. "|r"
                .. GREY .. "  " .. (p.level and (T("Level") .. " " .. p.level) or "") .. "  " .. (fam or "")
                .. (p.loyalty and ("  " .. p.loyalty) or "") .. "|r"
            r.text:SetText(text)
            r.npcID = p.creatureID and P.NPCs()[p.creatureID] and p.creatureID or nil
            r:Show()
        else
            r.npcID = nil
            r:Hide()
        end
    end
    if c and c.stableAt then
        f.stableNote:SetText(string.format(T("as of %s"), date("%d.%m %H:%M", c.stableAt)))
    else
        f.stableNote:SetText(T("Visit a stable master once."))
    end
end

function J.DrawPetPage(win)
    if not win then return end
    local f = BuildPage(win)
    f:Show()
    local c = Char()
    local out = P.HasPet() and P.HunterPetUI()
    f.none:SetShown(not out)
    for _, w in ipairs({ f.portrait, f.name, f.sub, f.mood, f.xp, f.facts }) do w:SetShown(out and true or false) end

    local family
    local petLevel
    if out then
        SetPortraitTexture(f.portrait, "pet")
        f.name:SetText(Plain(UnitName, "pet") or T("Pet"))
        local famLocal = Plain(UnitCreatureFamily, "pet")
        family = EnglishFamily(famLocal)
        petLevel = Plain(UnitLevel, "pet")
        f.sub:SetText(string.format("%s  %s", type(petLevel) == "number" and (T("Level") .. " " .. petLevel) or "",
            famLocal or ""))
        local h, dmg = nil, nil
        if GetPetHappiness then h, dmg = Plain(GetPetHappiness) end
        local mood = {}
        if type(h) == "number" and P.HAPPY_TEXT[h] then
            local col = P.HAPPY_COLOUR[h]
            mood[#mood + 1] = string.format("|cff%02x%02x%02x%s|r", col[1] * 255, col[2] * 255, col[3] * 255, T(P.HAPPY_TEXT[h]))
        end
        if type(dmg) == "number" then mood[#mood + 1] = string.format(T("Damage: %d%%"), dmg) end
        local loyalty = GetPetLoyalty and Plain(GetPetLoyalty)
        if type(loyalty) == "string" and loyalty ~= "" then mood[#mood + 1] = loyalty end
        f.mood:SetText(table.concat(mood, "   "))

        local cur, max = nil, nil
        if GetPetExperience then cur, max = Plain(GetPetExperience) end
        if type(cur) == "number" and type(max) == "number" and max > 0 then
            f.xp:SetMinMaxValues(0, max)
            f.xp:SetValue(cur)
            f.xp.text:SetText(string.format(T("Experience %d / %d (%d%%)"), cur, max, math.floor(cur / max * 100)))
        else
            f.xp:SetMinMaxValues(0, 1)
            f.xp:SetValue(1)
            f.xp.text:SetText(T("Experience: top level"))
        end

        local facts = {}
        local total, spent = nil, nil
        if GetPetTrainingPoints then total, spent = Plain(GetPetTrainingPoints) end
        if type(total) == "number" and type(spent) == "number" then
            facts[#facts + 1] = GOLD .. T("Training points") .. ":|r " .. string.format(T("%d free of %d"), total - spent, total)
        end
        local food = P.FoodText()
        if food then facts[#facts + 1] = GOLD .. T("Eats") .. ":|r " .. food end
        local _, armor = Plain(UnitArmor, "pet")
        if type(armor) == "number" then facts[#facts + 1] = GOLD .. T("Armor") .. ":|r " .. math.floor(armor) end
        local res = {}
        for _, r in ipairs(RESIST) do
            local _, v = Plain(UnitResistance, "pet", r[1])
            if type(v) == "number" then res[#res + 1] = T(r[2]) .. " " .. math.floor(v) end
        end
        if #res > 0 then facts[#facts + 1] = GOLD .. T("Resistances") .. ":|r " .. table.concat(res, ", ") end
        f.facts:SetText(table.concat(facts, "\n"))
    end

    DrawFood(f, family, out)
    DrawStable(f, c)

    local have = out and CurrentPetRanks() or {}
    local keys = out and AbilityList(family, have) or {}
    for i, r in ipairs(f.abRows) do
        local key = keys[i]
        local ab = key and P.Abilities()[key]
        if ab then
            local rank = have[key] or 0
            local top = ab.ranks and ab.ranks[math.max(1, rank)]
            r.spellID = top and top.spell_id or nil
            r.icon:SetTexture((r.spellID and P.SpellIcon(r.spellID)) or P.ICON)
            r.icon:SetDesaturated(rank == 0)
            r.name:SetText(rank > 0 and (ab.name .. " " .. rank) or (GREY .. ab.name .. "|r"))
            local note, npcID = NextStep(key, rank, type(petLevel) == "number" and petLevel or nil)
            r.note:SetText(note or "")
            r.npcID = npcID
            r:Show()
        else
            r.spellID, r.npcID = nil, nil
            r:Hide()
        end
    end
    f.abTitle:SetShown(out and true or false)
end

function J.HidePetPage()
    if page then page:Hide() end
end

local redrawQueued = false
local function RedrawPageSoon()
    if redrawQueued or not (page and page:IsShown()) then return end
    redrawQueued = true
    C_Timer.After(0.3, function()
        redrawQueued = false
        if page and page:IsShown() then J.DrawPetPage(P.Window()) end
    end)
end

-- ── Export of beasts the data does not know ─────────────────────────────────

local exportFrame

function J.FoundCount()
    local s = S()
    local n = 0
    for _ in pairs(s and type(s.found) == "table" and s.found or {}) do n = n + 1 end
    return n
end

function J.ShowExport()
    local lines = {}
    local s = S()
    for id, e in pairs(s and type(s.found) == "table" and s.found or {}) do
        lines[#lines + 1] = table.concat({ id, e.n or "?", e.f or "?", e.l or "?", e.m or "?",
            e.x and string.format("%.3f", e.x) or "?", e.y and string.format("%.3f", e.y) or "?" }, ";")
    end
    table.sort(lines)
    local text = #lines > 0 and table.concat(lines, "\n") or T("No new beasts noted yet.")
    if not exportFrame then
        local f = CreateFrame("Frame", "OxedHubHunterPetsExport", UIParent, "BackdropTemplate")
        exportFrame = f
        f:SetSize(460, 320)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.06, 0.95)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText(T("New beasts: press Ctrl+A, then Ctrl+C"))
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        close:SetScript("OnClick", function() f:Hide() end)
        local okScroll, scroll = pcall(CreateFrame, "ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        if not okScroll or not scroll then scroll = CreateFrame("ScrollFrame", nil, f) end
        scroll:SetPoint("TOPLEFT", 12, -34)
        scroll:SetPoint("BOTTOMRIGHT", -30, 12)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetAutoFocus(false)  -- never steal the keyboard
        box:SetMultiLine(true)
        box:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        box:SetWidth(410)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() f:Hide() end)
        scroll:SetScrollChild(box)
        f.box = box
        f:SetScript("OnHide", function() box:ClearFocus() end)
        tinsert(UISpecialFrames, "OxedHubHunterPetsExport")
    end
    exportFrame.box:SetText(text)
    exportFrame.box:SetCursorPosition(0)
    exportFrame:Show()
end

-- ── Events ──────────────────────────────────────────────────────────────────

local EVENTS = { "TRAINER_SHOW", "TRAINER_UPDATE", "PET_STABLE_SHOW", "PET_STABLE_UPDATE", "UNIT_PET",
                 "PET_BAR_UPDATE", "SPELLS_CHANGED", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_PET_EXPERIENCE",
                 "BAG_UPDATE_DELAYED", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
                 "UI_ERROR_MESSAGE", "UNIT_HAPPINESS", "PET_UI_UPDATE", "PLAYER_LEVEL_UP", "ADDON_LOADED" }

local petBookQueued = false
local function ReadPetBookSoon()
    if petBookQueued then return end
    petBookQueued = true
    C_Timer.After(1, function()
        petBookQueued = false
        ReadPetBook()
    end)
end

local function IsRefusal(a, b)
    for _, msg in ipairs({ a, b }) do
        if type(msg) == "string" and not Secret(msg) then
            if (SPELL_FAILED_WRONG_PET_FOOD and msg == SPELL_FAILED_WRONG_PET_FOOD)
                or (SPELL_FAILED_FOOD_LOWLEVEL and msg == SPELL_FAILED_FOOD_LOWLEVEL) then
                return true
            end
        end
    end
    return false
end

events:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "ADDON_LOADED" then
        if a == "Blizzard_WorldMap" then HookMap() end
        return
    end
    if not Active() then return end
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        ReadBeastTraining()
    elseif event == "PET_STABLE_SHOW" or event == "PET_STABLE_UPDATE" then
        ReadStable(true)
        RedrawPageSoon()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a ~= "player" or Secret(c) then return end
        if c == BEAST_TRAINING then
            btCastAt = GetTime()
        elseif c == BEAST_LORE then
            OnBeastLore()
        elseif c == FEED_PET then
            FoodAnswer(true)
            RedrawPageSoon()
        end
    elseif event == "UI_ERROR_MESSAGE" then
        if pendingFood and IsRefusal(a, b) then
            FoodAnswer(false)
            RedrawPageSoon()
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        J.UpdateTargetPanel()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed here, the moment the fight starts.
        for _, btn in ipairs(foodButtons) do
            btn:Hide()
            btn:ClearAllPoints()
        end
        RedrawPageSoon()
    elseif event == "PLAYER_REGEN_ENABLED" then
        RedrawPageSoon()
    elseif event == "UNIT_PET" then
        if a == "player" then
            ReadPetBookSoon()
            ReadStable(false)
            RedrawPageSoon()
        end
    elseif event == "PET_BAR_UPDATE" or event == "SPELLS_CHANGED" then
        ReadPetBookSoon()
        RedrawPageSoon()
    elseif event == "PLAYER_LEVEL_UP" then
        J.UpdateMapPins(true)
    else
        if (event == "UNIT_PET_EXPERIENCE" or event == "UNIT_HAPPINESS") and a ~= "pet" then return end
        RedrawPageSoon()
    end
end)

function J.Start()
    if started then return end
    started = true
    for _, e in ipairs(EVENTS) do pcall(events.RegisterEvent, events, e) end
    HookMap()
    C_Timer.After(3, function()
        if not started then return end
        ReadPetBook()
        ReadStable(false)
        J.UpdateMapPins(true)
    end)
end

function J.Stop()
    if not started then return end
    started = false
    events:UnregisterAllEvents()
    -- The world map hooks stay but do nothing while the module is off.
    events:RegisterEvent("ADDON_LOADED")
    if panel then panel:Hide() end
    J.UpdateMapPins()
    HideFood()
    J.HidePetPage()
end

events:RegisterEvent("ADDON_LOADED")
