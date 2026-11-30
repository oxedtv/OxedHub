-- ============================================================================
-- Teleports: what to look for
-- Plain data, read by Teleports.lua. Nothing here runs or registers events.
--
-- Every id is a candidate, never a promise. The module keeps a spell only when
-- the player knows it, a toy only when they own it, an item only when it is in
-- their bags, and gear only when it is worn. An id that is wrong, or that
-- Blizzard retires in a later patch, therefore shows up as nothing at all
-- rather than as a broken button.
--
-- Mage portals are listed per faction because the spells differ; the player's
-- faction picks the table at build time.
-- ============================================================================

local addonName, OxedHub = ...

local Data = {}
OxedHub.TeleportsData = Data

-- ── Class spells ────────────────────────────────────────────────────────────
-- Anything that moves you (or the group) by itself. "self" is a teleport that
-- takes you alone; "group" is a portal your party can step through.

Data.CLASS_SPELLS = {
    MAGE = {
        Alliance = {
            { spell = 3561,   kind = "self"  },  -- Teleport: Stormwind
            { spell = 3562,   kind = "self"  },  -- Teleport: Ironforge
            { spell = 3565,   kind = "self"  },  -- Teleport: Darnassus
            { spell = 32271,  kind = "self"  },  -- Teleport: Exodar
            { spell = 49359,  kind = "self"  },  -- Teleport: Theramore
            { spell = 33690,  kind = "self"  },  -- Teleport: Shattrath
            { spell = 53140,  kind = "self"  },  -- Teleport: Dalaran - Northrend
            { spell = 88342,  kind = "self"  },  -- Teleport: Tol Barad
            { spell = 132621, kind = "self"  },  -- Teleport: Vale of Eternal Blossoms
            { spell = 176248, kind = "self"  },  -- Teleport: Stormshield
            { spell = 224869, kind = "self"  },  -- Teleport: Dalaran - Broken Isles
            { spell = 281403, kind = "self"  },  -- Teleport: Boralus
            { spell = 344587, kind = "self"  },  -- Teleport: Oribos
            { spell = 395277, kind = "self"  },  -- Teleport: Valdrakken
            { spell = 446540, kind = "self"  },  -- Teleport: Dornogal
            { spell = 193759, kind = "self"  },  -- Teleport: Hall of the Guardian
            { spell = 120145, kind = "self"  },  -- Ancient Teleport: Dalaran
            { spell = 1259190, kind = "self" },  -- Teleport: Silvermoon City

            { spell = 10059,  kind = "group" },  -- Portal: Stormwind
            { spell = 11416,  kind = "group" },  -- Portal: Ironforge
            { spell = 11419,  kind = "group" },  -- Portal: Darnassus
            { spell = 32266,  kind = "group" },  -- Portal: Exodar
            { spell = 49360,  kind = "group" },  -- Portal: Theramore
            { spell = 33691,  kind = "group" },  -- Portal: Shattrath
            { spell = 53142,  kind = "group" },  -- Portal: Dalaran - Northrend
            { spell = 88345,  kind = "group" },  -- Portal: Tol Barad
            { spell = 132620, kind = "group" },  -- Portal: Vale of Eternal Blossoms
            { spell = 176246, kind = "group" },  -- Portal: Stormshield
            { spell = 224871, kind = "group" },  -- Portal: Dalaran - Broken Isles
            { spell = 281400, kind = "group" },  -- Portal: Boralus
            { spell = 344598, kind = "group" },  -- Portal: Oribos
            { spell = 395289, kind = "group" },  -- Portal: Valdrakken
            { spell = 446534, kind = "group" },  -- Portal: Dornogal
            { spell = 120146, kind = "group" },  -- Ancient Portal: Dalaran
            { spell = 1259194, kind = "group" }, -- Portal: Silvermoon City
        },
        Horde = {
            { spell = 3567,   kind = "self"  },  -- Teleport: Orgrimmar
            { spell = 3563,   kind = "self"  },  -- Teleport: Undercity
            { spell = 3566,   kind = "self"  },  -- Teleport: Thunder Bluff
            { spell = 32272,  kind = "self"  },  -- Teleport: Silvermoon
            { spell = 49358,  kind = "self"  },  -- Teleport: Stonard
            { spell = 35715,  kind = "self"  },  -- Teleport: Shattrath
            { spell = 53140,  kind = "self"  },  -- Teleport: Dalaran - Northrend
            { spell = 88344,  kind = "self"  },  -- Teleport: Tol Barad
            { spell = 132627, kind = "self"  },  -- Teleport: Vale of Eternal Blossoms
            { spell = 176242, kind = "self"  },  -- Teleport: Warspear
            { spell = 224869, kind = "self"  },  -- Teleport: Dalaran - Broken Isles
            { spell = 281404, kind = "self"  },  -- Teleport: Dazar'alor
            { spell = 344587, kind = "self"  },  -- Teleport: Oribos
            { spell = 395277, kind = "self"  },  -- Teleport: Valdrakken
            { spell = 446540, kind = "self"  },  -- Teleport: Dornogal
            { spell = 193759, kind = "self"  },  -- Teleport: Hall of the Guardian
            { spell = 120145, kind = "self"  },  -- Ancient Teleport: Dalaran
            { spell = 1259190, kind = "self" },  -- Teleport: Silvermoon City

            { spell = 11417,  kind = "group" },  -- Portal: Orgrimmar
            { spell = 11418,  kind = "group" },  -- Portal: Undercity
            { spell = 11420,  kind = "group" },  -- Portal: Thunder Bluff
            { spell = 32267,  kind = "group" },  -- Portal: Silvermoon
            { spell = 49361,  kind = "group" },  -- Portal: Stonard
            { spell = 35717,  kind = "group" },  -- Portal: Shattrath
            { spell = 53142,  kind = "group" },  -- Portal: Dalaran - Northrend
            { spell = 88346,  kind = "group" },  -- Portal: Tol Barad
            { spell = 132626, kind = "group" },  -- Portal: Vale of Eternal Blossoms
            { spell = 176244, kind = "group" },  -- Portal: Warspear
            { spell = 224871, kind = "group" },  -- Portal: Dalaran - Broken Isles
            { spell = 281402, kind = "group" },  -- Portal: Dazar'alor
            { spell = 344597, kind = "group" },  -- Portal: Oribos
            { spell = 395289, kind = "group" },  -- Portal: Valdrakken
            { spell = 446534, kind = "group" },  -- Portal: Dornogal
            { spell = 120146, kind = "group" },  -- Ancient Portal: Dalaran
            { spell = 1259194, kind = "group" }, -- Portal: Silvermoon City
        },
    },

    -- Everyone else gets the same list whatever their faction.
    DEATHKNIGHT = { { spell = 50977,  kind = "self" } },   -- Death Gate
    DRUID       = { { spell = 18960,  kind = "self" },     -- Teleport: Moonglade
                    { spell = 193753, kind = "self" } },   -- Dreamwalk
    SHAMAN      = { { spell = 556,    kind = "self" } },   -- Astral Recall
    MONK        = { { spell = 126892, kind = "self" } },   -- Zen Pilgrimage
    WARLOCK     = { { spell = 48020,  kind = "self" } },   -- Demonic Circle: Teleport
}

-- ── Racial teleports ────────────────────────────────────────────────────────
-- Shown with the class teleports. No race test needed: only a player of that
-- race ever knows the spell.

Data.RACE_SPELLS = {
    { spell = 265225 },   -- Mole Machine (Dark Iron)
    { spell = 312372 },   -- Return to Camp (Vulpera)
    { spell = 1238686 },  -- Rootwalking (Haranir)
}

-- ── Dungeon and raid teleports ──────────────────────────────────────────────
-- The "Path of ..." spells earned in Mythic+ and the raid ones. `instance` is
-- the game's instance id: it gives the row its dungeon's name, and it is how
-- this season's dungeons are told apart (C_ChallengeMode lists them by the
-- same id), so nothing here needs touching when a season changes.

Data.DUNGEONS = {
    -- Pandaria
    { spell = 131204,  instance = 960  },  -- Temple of the Jade Serpent
    { spell = 131205,  instance = 961  },  -- Stormstout Brewery
    { spell = 131206,  instance = 959  },  -- Shado-Pan Monastery
    { spell = 131222,  instance = 994  },  -- Mogu'shan Palace
    { spell = 131225,  instance = 962  },  -- Gate of the Setting Sun
    { spell = 131228,  instance = 1011 },  -- Siege of Niuzao Temple
    { spell = 131229,  instance = 1004 },  -- Scarlet Monastery
    { spell = 131231,  instance = 1001 },  -- Scarlet Halls
    { spell = 131232,  instance = 1007 },  -- Scholomance
    -- Draenor
    { spell = 159895,  instance = 1175 },  -- Bloodmaul Slag Mines
    { spell = 159896,  instance = 1195 },  -- Iron Docks
    { spell = 159897,  instance = 1182 },  -- Auchindoun
    { spell = 159898,  instance = 1209 },  -- Skyreach
    { spell = 159899,  instance = 1176 },  -- Shadowmoon Burial Grounds
    { spell = 159900,  instance = 1208 },  -- Grimrail Depot
    { spell = 159901,  instance = 1279 },  -- The Everbloom
    { spell = 159902,  instance = 1358 },  -- Upper Blackrock Spire
    { spell = 1254557, instance = 1209 },  -- Skyreach (Midnight)
    -- Legion
    { spell = 393764,  instance = 1477 },  -- Halls of Valor
    { spell = 393766,  instance = 1571 },  -- Court of Stars
    { spell = 410078,  instance = 1458 },  -- Neltharion's Lair
    { spell = 424153,  instance = 1501 },  -- Black Rook Hold
    { spell = 424163,  instance = 1466 },  -- Darkheart Thicket
    { spell = 373262,  instance = 532  },  -- Karazhan
    { spell = 1254551, instance = 1753 },  -- Seat of the Triumvirate
    -- Battle for Azeroth
    { spell = 410071,  instance = 1754 },  -- Freehold
    { spell = 410074,  instance = 1841 },  -- The Underrot
    { spell = 424167,  instance = 1862 },  -- Waycrest Manor
    { spell = 424187,  instance = 1763 },  -- Atal'Dazar
    { spell = 445418,  instance = 1822 },  -- Siege of Boralus
    { spell = 464256,  instance = 1822 },  -- Siege of Boralus
    { spell = 467553,  instance = 1594 },  -- The MOTHERLODE!! (Alliance)
    { spell = 467555,  instance = 1594 },  -- The MOTHERLODE!! (Horde)
    { spell = 373274,  instance = 2097 },  -- Operation: Mechagon
    { spell = 1286828, instance = 1877 },  -- Temple of Sethraliss
    { spell = 1286831, instance = 1762 },  -- Kings' Rest
    -- Cataclysm and Northrend
    { spell = 410080,  instance = 657  },  -- The Vortex Pinnacle
    { spell = 424142,  instance = 643  },  -- Throne of the Tides
    { spell = 445424,  instance = 670  },  -- Grim Batol
    { spell = 1254555, instance = 658  },  -- Pit of Saron
    -- Shadowlands
    { spell = 354462,  instance = 2286 },  -- The Necrotic Wake
    { spell = 354463,  instance = 2289 },  -- Plaguefall
    { spell = 354464,  instance = 2290 },  -- Mists of Tirna Scithe
    { spell = 354465,  instance = 2287 },  -- Halls of Atonement
    { spell = 354466,  instance = 2285 },  -- Spires of Ascension
    { spell = 354467,  instance = 2293 },  -- Theater of Pain
    { spell = 354468,  instance = 2291 },  -- De Other Side
    { spell = 354469,  instance = 2284 },  -- Sanguine Depths
    { spell = 367416,  instance = 2441 },  -- Tazavesh, the Veiled Market
    { spell = 373190,  instance = 2296, raid = true },  -- Castle Nathria
    { spell = 373191,  instance = 2450, raid = true },  -- Sanctum of Domination
    { spell = 373192,  instance = 2481, raid = true },  -- Sepulcher of the First Ones
    -- Dragonflight
    { spell = 393222,  instance = 2451 },  -- Uldaman: Legacy of Tyr
    { spell = 393256,  instance = 2521 },  -- Ruby Life Pools
    { spell = 393262,  instance = 2516 },  -- The Nokhud Offensive
    { spell = 393267,  instance = 2520 },  -- Brackenhide Hollow
    { spell = 393273,  instance = 2526 },  -- Algeth'ar Academy
    { spell = 393276,  instance = 2519 },  -- Neltharus
    { spell = 393279,  instance = 2515 },  -- The Azure Vault
    { spell = 393283,  instance = 2527 },  -- Halls of Infusion
    { spell = 424197,  instance = 2579 },  -- Dawn of the Infinite
    { spell = 432254,  instance = 2522, raid = true },  -- Vault of the Incarnates
    { spell = 432257,  instance = 2569, raid = true },  -- Aberrus
    { spell = 432258,  instance = 2549, raid = true },  -- Amirdrassil
    -- The War Within
    { spell = 445269,  instance = 2652 },  -- The Stonevault
    { spell = 445414,  instance = 2662 },  -- The Dawnbreaker
    { spell = 445416,  instance = 2669 },  -- City of Threads
    { spell = 445417,  instance = 2660 },  -- Ara-Kara, City of Echoes
    { spell = 445440,  instance = 2661 },  -- Cinderbrew Meadery
    { spell = 467546,  instance = 2661 },  -- Cinderbrew Meadery
    { spell = 445441,  instance = 2651 },  -- Darkflame Cleft
    { spell = 445443,  instance = 2648 },  -- The Rookery
    { spell = 445444,  instance = 2649 },  -- Priory of the Sacred Flame
    { spell = 1216786, instance = 2773 },  -- Operation: Floodgate
    { spell = 1237215, instance = 2830 },  -- Eco-Dome Al'dani
    { spell = 1226482, instance = 2769, raid = true },  -- Liberation of Undermine
    { spell = 1239155, instance = 2810, raid = true },  -- Manaforge Omega
    -- Midnight
    { spell = 1254400, instance = 2805 },  -- Windrunner Spire
    { spell = 1254559, instance = 2874 },  -- Maisara Caverns
    { spell = 1254563, instance = 2915 },  -- Nexus-Point Xenas
    { spell = 1254572, instance = 2811 },  -- Magisters' Terrace
    { spell = 1286801, instance = 2859 },  -- The Blinding Vale
    { spell = 1286804, instance = 2923 },  -- Voidscar Arena
    { spell = 1286807, instance = 2825 },  -- Den of Nalorakk
    { spell = 1286809, instance = 2813 },  -- Murder Row
    { spell = 1286812, instance = 2993 },  -- Altar of Fangs
}

-- ── Toys ────────────────────────────────────────────────────────────────────
-- Kept apart from the hearthstones, which the toy module already collects
-- (Toys.HearthstoneIds): a stone listed here as well would show twice.

Data.TOYS = {
    -- Engineering
    { toy = 18984 },   -- Dimensional Ripper - Everlook
    { toy = 18986 },   -- Ultrasafe Transporter: Gadgetzan
    { toy = 30542 },   -- Dimensional Ripper - Area 52
    { toy = 30544 },   -- Ultrasafe Transporter: Toshley's Station
    { toy = 48933 },   -- Wormhole Generator: Northrend
    { toy = 87215 },   -- Wormhole Generator: Pandaria
    { toy = 112059 },  -- Wormhole Centrifuge
    { toy = 151652 },  -- Wormhole Generator: Argus
    { toy = 168807 },  -- Wormhole Generator: Kul Tiras
    { toy = 168808 },  -- Wormhole Generator: Zandalar
    { toy = 172924 },  -- Wormhole Generator: Shadowlands
    { toy = 198156 },  -- Wyrmhole Generator: Dragon Isles
    { toy = 221966 },  -- Wormhole Generator: Khaz Algar
    { toy = 248485 },  -- Wormhole Generator: Quel'Thalas
    -- Places of your own
    { toy = 110560 },  -- Garrison Hearthstone
    { toy = 140192 },  -- Dalaran Hearthstone
    { toy = 128353 },  -- Admiral's Compass
    { toy = 253629 },  -- Personal Key to the Arcantina
    -- Everything else that moves you
    { toy = 141605 },  -- Flight Master's Whistle
    { toy = 151016 },  -- Fractured Necrolyte Skull
    { toy = 205255 },  -- Niffen Diggin' Mitts
    { toy = 211788 },  -- Tess's Peacebloom
    { toy = 230850 },  -- Delve-O-Bot 7001
    { toy = 243056 },  -- Delver's Mana-Bound Ethergate
    { toy = 266370 },  -- Dundun's Abundant Travel Method
    { toy = 95567 },   -- Kirin Tor Beacon
    { toy = 95568 },   -- Sunreaver Beacon
    { toy = 169297 },  -- Stormpike Insignia
    { toy = 169298 },  -- Frostwolf Insignia
    { toy = 276371 },  -- Lightveil Recall Beacon
    { toy = 286643 },  -- Kinduru's Spiriting Quill
}

-- ── Items carried in bags ───────────────────────────────────────────────────
-- Used straight from the bags, so they only appear while one is held.

Data.ITEMS = {
    { item = 21711 },   -- Lunar Festival Invitation
    { item = 37863 },   -- Direbrew's Remote
    { item = 52251 },   -- Jaina's Locket
    { item = 58487 },   -- Potion of Deepholm
    { item = 64457 },   -- The Last Relic of Argus
    { item = 118662 },  -- Bladespire Relic
    { item = 118663 },  -- Relic of Karabor
    { item = 129276 },  -- Beginner's Guide to Dimensional Rifting
    { item = 132523 },  -- Reaves Battery
    { item = 136849 },  -- Nature's Beacon
    { item = 138448 },  -- Emblem of Margoss
    { item = 139590 },  -- Scroll of Teleport: Ravenholdt
    { item = 144341 },  -- Rechargeable Reaves Battery
    { item = 167075 },  -- Ultrasafe Transporter: Mechagon
    { item = 202046 },  -- Lucky Tortollan Charm
    { item = 219222 },  -- Time-Lost Artifact
}

-- ── Gear ────────────────────────────────────────────────────────────────────
-- Cloaks, rings, tabards and the rest whose on-use is a teleport. Worn, they
-- are used as they are. In the bags, the first click puts one on and the old
-- piece goes back once the teleport is cast (see Teleports.lua, "Gear").

Data.EQUIP = {
    { item = 22589 },   -- Atiesh, Greatstaff of the Guardian
    { item = 22630 },   -- Atiesh, Greatstaff of the Guardian
    { item = 22631 },   -- Atiesh, Greatstaff of the Guardian
    { item = 22632 },   -- Atiesh, Greatstaff of the Guardian
    { item = 32757 },   -- Blessed Medallion of Karabor
    { item = 40585 },   -- Signet of the Kirin Tor
    { item = 40586 },   -- Band of the Kirin Tor
    { item = 44934 },   -- Loop of the Kirin Tor
    { item = 44935 },   -- Ring of the Kirin Tor
    { item = 45688 },   -- Inscribed Band of the Kirin Tor
    { item = 45689 },   -- Inscribed Loop of the Kirin Tor
    { item = 45690 },   -- Inscribed Ring of the Kirin Tor
    { item = 45691 },   -- Inscribed Signet of the Kirin Tor
    { item = 48954 },   -- Etched Band of the Kirin Tor
    { item = 48955 },   -- Etched Loop of the Kirin Tor
    { item = 48956 },   -- Etched Ring of the Kirin Tor
    { item = 48957 },   -- Etched Signet of the Kirin Tor
    { item = 51557 },   -- Runed Signet of the Kirin Tor
    { item = 51558 },   -- Runed Loop of the Kirin Tor
    { item = 51559 },   -- Runed Ring of the Kirin Tor
    { item = 51560 },   -- Runed Band of the Kirin Tor
    { item = 139599 },  -- Empowered Ring of the Kirin Tor
    { item = 46874 },   -- Argent Crusader's Tabard
    { item = 50287 },   -- Boots of the Bay
    { item = 63206 },   -- Wrap of Unity
    { item = 63207 },   -- Wrap of Unity
    { item = 63352 },   -- Shroud of Cooperation
    { item = 63353 },   -- Shroud of Cooperation
    { item = 65274 },   -- Cloak of Coordination
    { item = 65360 },   -- Cloak of Coordination
    { item = 63378 },   -- Hellscream's Reach Tabard
    { item = 63379 },   -- Baradin's Wardens Tabard
    { item = 95050 },   -- The Brassiest Knuckle
    { item = 95051 },   -- The Brassiest Knuckle
    { item = 103678 },  -- Time-Lost Artifact
    { item = 118907 },  -- Pit Fighter's Punching Ring
    { item = 118908 },  -- Pit Fighter's Punching Ring
    { item = 142469 },  -- Violet Seal of the Grand Magus
    { item = 144391 },  -- Pugilist's Powerful Punching Ring
    { item = 144392 },  -- Pugilist's Powerful Punching Ring
    { item = 166559 },  -- Commander's Signet of Battle
    { item = 166560 },  -- Captain's Signet of Command
    { item = 17690 },   -- Frostwolf Insignia Rank 1
    { item = 17905 },   -- Frostwolf Insignia Rank 2
    { item = 17906 },   -- Frostwolf Insignia Rank 3
    { item = 17907 },   -- Frostwolf Insignia Rank 4
    { item = 17908 },   -- Frostwolf Insignia Rank 5
    { item = 17909 },   -- Frostwolf Insignia Rank 6
    { item = 17691 },   -- Stormpike Insignia Rank 1
    { item = 17900 },   -- Stormpike Insignia Rank 2
    { item = 17901 },   -- Stormpike Insignia Rank 3
    { item = 17902 },   -- Stormpike Insignia Rank 4
    { item = 17903 },   -- Stormpike Insignia Rank 5
    { item = 17904 },   -- Stormpike Insignia Rank 6
}

-- Slots worth checking for worn teleports: neck, feet, rings, trinkets, back,
-- main hand and tabard.
Data.EQUIP_SLOTS = { 2, 8, 11, 12, 13, 14, 15, 16, 19 }

-- Slots remembered before a teleport is put on, so they can be put back:
-- the above plus the off hand, which a two-handed staff pushes off.
Data.RESTORE_SLOTS = { 2, 8, 11, 12, 13, 14, 15, 16, 17, 19 }

Data.GROUP_LABELS = {
    hearth  = "Hearthstones",
    class   = "Class teleports",
    portal  = "Portals for the group",
    dungeon = "Dungeons and raids",
    toy     = "Toys",
    item    = "In your bags",
    equip   = "Worn",
}

-- The order the groups appear in the window.
Data.GROUP_ORDER = { "hearth", "class", "portal", "dungeon", "toy", "item", "equip" }
