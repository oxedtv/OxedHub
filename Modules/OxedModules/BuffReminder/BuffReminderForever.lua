-- ============================================================================
-- Buff Reminder: what to look for on WoW Forever
-- Loaded after BuffReminderData.lua and replaces the parts of it that are
-- different there. On the main game this file does nothing.
--
-- What is different:
--   * Spells have ranks. `auras` lists every rank (and the group version), and
--     `castList` the ranks highest first, so a click casts the best one known.
--     Entries here have no `known`: any known rank of castList is enough.
--   * Most group buffs go on one player at a time (single = true): the click
--     aims at somebody who lacks it. groupCast is the version for everybody.
--   * Shouts and Trueshot Aura reach your own party only (subgroup = true).
--   * Items are found in the bags by what they are (SCAN_BAGS), since the
--     game keeps adding new food and elixirs.
-- ============================================================================

local addonName, OxedHub = ...
if OxedHub.IsMainline then return end

local Data = OxedHub.BuffReminderData
if not Data then return end

-- Highest rank first, from a list written lowest first.
local function Down(ranks)
    local out = {}
    for i = #ranks, 1, -1 do out[#out + 1] = ranks[i] end
    return out
end

local function Join(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, id in ipairs(list) do out[#out + 1] = id end
    end
    return out
end

-- ── Group buffs ─────────────────────────────────────────────────────────────
-- The last number of some `auras` is the campfire version of the same buff.

local INTELLECT = { 1459, 1460, 1461, 10156, 10157 }
local MARK      = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }
local FORTITUDE = { 1243, 1244, 1245, 2791, 10937, 10938 }
local SPIRIT    = { 14752, 14818, 14819, 27841 }
local SHADOW    = { 976, 10957, 10958 }
local SHOUT     = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }
local TRUESHOT  = { 1299346, 1299348, 19506, 20905, 20906 }

-- Paladin blessings: ranks to cast, and everything that counts as that
-- blessing being on somebody.
Data.BLESSINGS = {
    might     = { ranks = Down({ 19740, 19834, 19835, 19836, 19837, 19838, 25291 }), greater = { 25782, 25916, 1230164 } },
    wisdom    = { ranks = Down({ 19742, 19850, 19852, 19853, 19854, 25290 }), greater = { 25894, 25918, 1230587 } },
    kings     = { ranks = { 20217 }, greater = { 25898, 1230098 } },
    salvation = { ranks = { 1038 }, greater = { 25895 } },
    light     = { ranks = Down({ 19977, 19978, 19979 }), greater = { 25890 } },
}
local BLESSING_CASTS, BLESSING_AURAS = {}, {}
for _, name in ipairs({ "might", "wisdom", "kings", "salvation", "light" }) do
    local blessing = Data.BLESSINGS[name]
    blessing.auras = Join(blessing.ranks, blessing.greater)
    BLESSING_CASTS = Join(BLESSING_CASTS, blessing.ranks)
    BLESSING_AURAS = Join(BLESSING_AURAS, blessing.auras)
end
-- Which blessing each class gets: the first one you know that nobody else has
-- already put on them.
local MELEE = { "might", "kings", "light", "wisdom", "salvation" }
local CASTER = { "wisdom", "kings", "light", "salvation", "might" }
Data.BLESSING_ORDER = {
    WARRIOR = MELEE, ROGUE = MELEE, HUNTER = MELEE, PALADIN = MELEE, SHAMAN = MELEE,
    DRUID = CASTER, PRIEST = CASTER, MAGE = CASTER, WARLOCK = CASTER,
}

Data.RAID = {
    { key = "intellect", group = "raid", class = "MAGE", single = true,
      castList = Down(INTELLECT), groupCast = { 23028 }, auras = Join(INTELLECT, { 23028, 1229513 }) },
    { key = "versatility", group = "raid", class = "DRUID", single = true,
      castList = Down(MARK), groupCast = { 21850, 21849 }, auras = Join(MARK, { 21849, 21850, 1230653 }) },
    { key = "stamina", group = "raid", class = "PRIEST", single = true,
      castList = Down(FORTITUDE), groupCast = { 21564, 21562 }, auras = Join(FORTITUDE, { 21562, 21564, 1230124 }) },
    { key = "spirit", group = "raid", class = "PRIEST", single = true,
      castList = Down(SPIRIT), groupCast = { 27681 }, auras = Join(SPIRIT, { 27681, 1229718 }) },
    { key = "shadowProtection", group = "raid", class = "PRIEST", single = true, optIn = true, noAsk = true,
      castList = Down(SHADOW), groupCast = { 27683 }, auras = Join(SHADOW, { 27683 }) },
    { key = "blessing", group = "raid", class = "PALADIN", check = "blessing", askName = "a blessing",
      castList = BLESSING_CASTS, auras = BLESSING_AURAS },
    { key = "attackPower", group = "raid", class = "WARRIOR", subgroup = true, noAsk = true,
      castList = Down(SHOUT), auras = SHOUT },
    { key = "trueshot", group = "raid", class = "HUNTER", subgroup = true, noAsk = true,
      castList = Down(TRUESHOT), auras = TRUESHOT },
}

-- By class only: specialisations mean something else here.
local MANA = { MAGE = true, WARLOCK = true, PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true, HUNTER = true }
local FIGHTER = { WARRIOR = true, ROGUE = true, HUNTER = true, PALADIN = true, SHAMAN = true, DRUID = true }
Data.BENEFIT_SPECS = {}
Data.BENEFIT_CLASSES = { intellect = MANA, spirit = MANA, attackPower = FIGHTER, trueshot = FIGHTER }

-- ── Your own buffs ──────────────────────────────────────────────────────────

local LIGHTNING = { 324, 325, 905, 945, 8134, 10431, 10432 }
local ARMOR_M, ARMOR_W = Data.MAGE_ARMORS, Data.WARLOCK_ARMORS
local IMBUES = Data.SHAMAN_IMBUES

Data.SELF = {
    { key = "mageArmor", group = "self", class = "MAGE",
      castList = Join(Down(ARMOR_M.molten), Down(ARMOR_M.ice), Down(ARMOR_M.frost), Down(ARMOR_M.mage)),
      auras = Join(ARMOR_M.molten, ARMOR_M.ice, ARMOR_M.frost, ARMOR_M.mage) },
    { key = "warlockArmor", group = "self", class = "WARLOCK",
      castList = Join(Down(ARMOR_W.fel), Down(ARMOR_W.demonArmor), Down(ARMOR_W.demonSkin)),
      auras = Join(ARMOR_W.fel, ARMOR_W.demonArmor, ARMOR_W.demonSkin) },
    { key = "soulLink", group = "self", class = "WARLOCK", known = 19028, auras = { 19028, 25228 }, needsPet = true },
    { key = "innerFire", group = "self", class = "PRIEST", castList = Down(Data.INNER_FIRE), auras = Data.INNER_FIRE },
    { key = "shadowform", group = "self", class = "PRIEST", known = 15473, auras = { 15473 } },
    { key = "shamanShield", group = "self", class = "SHAMAN",
      castList = Join(Down(LIGHTNING), { 408510 }), auras = Join(LIGHTNING, { 408510, 408514, 974 }) },
    { key = "shamanImbue", group = "self", class = "SHAMAN", check = "imbue",
      castList = Join(Down(IMBUES.windfury), Down(IMBUES.flametongue), Down(IMBUES.rockbiter)) },
    { key = "paladinAura", group = "self", class = "PALADIN", form = true,
      castList = Join(Down(Data.DEVOTION_AURA), Down(Data.RETRIBUTION_AURA)) },
    { key = "righteousFury", group = "self", class = "PALADIN", optIn = true,
      castList = { 25780, 407627 }, auras = { 25780, 407627 } },
    { key = "hunterAspect", group = "self", class = "HUNTER", check = "aspect" },
}

local THORNS = { 467, 782, 1075, 8914, 9756, 9910 }
Data.TARGETED = {
    { key = "thorns", group = "targeted", class = "DRUID", castList = Down(THORNS), auras = THORNS, role = "TANK" },
}

-- ── Consumables ─────────────────────────────────────────────────────────────

Data.CONSUMABLE = {
    { key = "food",  group = "consumable", check = "food",  instance = true, icon = 136000 },
    { key = "flask", group = "consumable", check = "flask", instance = true, icon = 134842,
      auras = { 17624, 17626, 17627, 17628, 17629, 1293740, 1293741, 1293742, 1293743 } },
    -- Every elixir carried whose effect is not on you. Off until ticked:
    -- while levelling the bags are full of odd ones.
    { key = "elixir", group = "consumable", check = "elixir", instance = true, optIn = true, icon = 134838 },
    { key = "weaponOil", group = "consumable", check = "oil", instance = true, icon = 135248 },
    { key = "healthstone", group = "consumable", check = "healthstone", instance = true, icon = 135230 },
    { key = "repair", group = "consumable", check = "repair" },
}

-- No icon for these unless one is in the bags: few players own them.
Data.CARRIED_ONLY = { flask = true, weaponOil = true, rune = true, elixir = true }
-- Rogue poisons are items here, put on the weapon like an oil.
Data.NO_OIL_CLASS = { SHAMAN = true }

-- Items are looked for in the bags and told apart by the game's own item
-- type; the lists only name what the type does not say.
Data.SCAN_BAGS = true
local EDGE = { 2862, 2863, 2871, 7964, 12404, 18262, 23122 }          -- sharpening stones
local BLUNT = { 3239, 3240, 3241, 7965, 12643 }                       -- weightstones
local OILS = { 3824, 3829, 20744, 20745, 20746, 20747, 20748, 20749, 20750, 23123, 211845 }
local POISONS = { 6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844,
    3775, 3776, 5237, 6951, 9186, 10918, 10920, 10921, 10922 }
Data.ITEM_KIND, Data.WEAPON_KIND = {}, {}
for _, list in ipairs({ EDGE, BLUNT, OILS, POISONS }) do
    for _, id in ipairs(list) do Data.ITEM_KIND[id] = "weaponOil" end
end
for _, id in ipairs(EDGE) do Data.WEAPON_KIND[id] = "edge" end
for _, id in ipairs(BLUNT) do Data.WEAPON_KIND[id] = "blunt" end
for _, id in ipairs({ 13506, 13510, 13511, 13512, 13513, 274273, 274274, 274275, 274276 }) do
    Data.ITEM_KIND[id] = "flask"
end
-- Food that feeds you well, where the game's text cannot be matched (other
-- languages); new food is recognised by its own text.
for _, id in ipairs({ 724, 733, 1017, 1082, 2680, 2683, 2684, 2687, 2888, 3220, 3662, 3663, 3664, 3665, 3666,
    3726, 3727, 3728, 3729, 4457, 5472, 5474, 5476, 5477, 5479, 5480, 5525, 5527, 6038, 6888, 7806, 7807, 7808,
    10841, 11584, 12209, 12210, 12212, 12213, 12214, 12215, 12216, 12218, 12224, 13810, 13851, 13927, 13928,
    13929, 13931, 13932, 13934, 16971, 17197, 17198, 17222, 18045, 18254, 20074, 20452, 21023, 21072, 21217 }) do
    Data.ITEM_KIND[id] = "food"
end
for _, id in ipairs({ 2454, 2457, 2458, 3382, 3383, 3388, 3389, 3390, 3391, 3825, 3826, 5997, 6373, 8949, 8951,
    9088, 9155, 9179, 9187, 9206, 9224, 9264, 13445, 13447, 13452, 13453, 13454, 17708, 20004, 20007, 21546 }) do
    Data.ITEM_KIND[id] = "elixir"
end
Data.ITEMS = { flask = {}, rune = {}, food = {}, weaponOil = {}, elixir = {} }

Data.HEALTHSTONES = { 5512, 5511, 5509, 5510, 9421, 19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011, 19012, 19013 }
Data.CREATE_HEALTHSTONES = { 11730, 11729, 5699, 6202, 6201 }
Data.ASK_HEALTHSTONE = "Could I get a Healthstone, please?"
Data.REPAIR_MOUNTS, Data.REPAIR_ITEMS = {}, {}

-- ── Labels ──────────────────────────────────────────────────────────────────

local LABELS = Data.LABELS
LABELS.spirit = "Divine Spirit"
LABELS.shadowProtection = "Shadow Protection"
LABELS.blessing = "Paladin blessing"
LABELS.trueshot = "Trueshot Aura"
LABELS.mageArmor = "Mage armor"
LABELS.warlockArmor = "Warlock armor"
LABELS.soulLink = "Soul Link"
LABELS.innerFire = "Inner Fire"
LABELS.shamanImbue = "Weapon imbue"
LABELS.righteousFury = "Righteous Fury"
LABELS.thorns = "Thorns on the tank"
LABELS.elixir = "Elixirs you carry"
LABELS.weaponOil = "Weapon stone, oil or poison"
