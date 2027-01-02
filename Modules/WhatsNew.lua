local addonName, OxedHub = ...

-- ── What's New ───────────────────────────────────────────────────────────────
-- Shown once after an update, then never again for that version.
--
-- Two separate pieces of state, because they answer different questions:
--   seenVersion  -- the last version whose notes were displayed
--   disabled     -- the player ticked "don't show again" and wants out entirely
--
-- Both live in globalSettings rather than the profile: an update is an account
-- level event, and having the same notes pop up again on every character or
-- after a profile switch is exactly the annoyance this is meant to avoid.

local WhatsNew = {}
OxedHub.WhatsNew = WhatsNew

-- The day sounds and animations leave OxedHub for their own packs, and the days
-- until then. One copy, read by this window's header and the main page's card,
-- so the two can never disagree. Counted on the game's calendar (server date),
-- not the computer's clock.
OxedHub.PackMove = {
    deadline = { year = 2026, month = 12, day = 1 },
    -- The packs they move to; `global` is what a pack sets once it is installed.
    links = {
        sounds = {
            title = "OxedHub Sounds Pack",
            url = "https://www.curseforge.com/wow/addons/oxedhub-sounds-pack",
            global = "OxedHubSoundsPack",
        },
        animations = {
            title = "OxedHub Animations Pack",
            url = "https://www.curseforge.com/wow/addons/oxedhub-animations-pack",
            global = "OxedHubAnimationsPack",
        },
    },
}

function OxedHub.PackMove.DaysLeft()
    local deadline = OxedHub.PackMove.deadline
    local today
    local cal = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if cal and cal.year and cal.month and cal.monthDay then
        today = time({ year = cal.year, month = cal.month, day = cal.monthDay, hour = 12 })
    else
        local d = date("*t")
        today = time({ year = d.year, month = d.month, day = d.day, hour = 12 })
    end
    local due = time({ year = deadline.year, month = deadline.month, day = deadline.day, hour = 12 })
    return math.floor((due - today) / 86400 + 0.5)
end

local KIND_COLORS = {
    ADDED   = "ff40ff40",
    NEW     = "ff40ff40",   -- 2.4.10 wrote NEW; it showed grey without this
    CHANGED = "ffffd100",
    FIXED   = "ff40c0ff",
}

-- A line's optional third field names the client it is for: "forever",
-- "midnight" (or the old "retail") or "both". It is printed in front of the text.
local CLIENT_TAGS = {
    forever = "|cff4fc3f7Forever:|r ",
    retail  = "|cffffb347Midnight:|r ",
    midnight = "|cffffb347Midnight:|r ",
    both    = "|cffffb347Midnight|r + |cff4fc3f7Forever:|r ",
}

-- Newest version first. Only the entries newer than what the player last saw
-- are shown, so an update that skips a version still explains everything that
-- changed in between.
WhatsNew.RELEASES = {
    {
        version = "2.5.21",
        lines = {
            { "CHANGED", "Group Finder, rebuilt: one list holds the game's listings and the group posts from your chat channels. Tick your dungeons and your role, and the groups that need you come first, each with one button to join. A second tab finds players for your group the same way.", "forever" },
            { "NEW", "Group Finder: a new chat post for a dungeon you ticked shows a small card on screen with the button to answer. Posts in Russian are understood too, each character keeps their own dungeons, and the list renews itself as you click. /oxlfg, or a key of your own in Key Bindings.", "forever" },
            { "NEW", "Dungeon Guide: Find a group on a dungeon's page opens Group Finder on that dungeon.", "forever" },
            { "NEW", "Buff Reminder: click an icon and the global cooldown runs over the icons, so you see when the next click will work. Timing and group tools in its options turns it off.", "both" },
            { "CHANGED", "Buff Reminder speaks Russian throughout: every window and button, and the names of buffs, runes and demons on its icons.", "both" },
        },
    },
    {
        version = "2.5.20",
        lines = {
            { "NEW", "Happy New Year! From December 31 the snowman's page opens with our greeting and a button that sets off a show over the whole screen: every rocket bursts into a wish, then the seconds are counted and the new year is written in sparks. Escape or a fight ends it. /oxvfx wishes plays it on any day.", "both" },
            { "NEW", "Action Tracker: a spell history. Every spell you cast is written down with how it went and the idle time before it: your last casts and each of your last 20 fights, cast by cast or summed up by spell, and one button leaves only the mistakes. The Open button on its card, its icon at the minimap or /oxactions opens it, and /oxactions row shows the row.", "both" },
            { "FIXED", "Action Tracker: crafting stays out of your spells, and the spells you open a fight with count in its summary.", "both" },
        },
    },
    {
        version = "2.5.19",
        lines = {
            { "CHANGED", "AddOn Manager, Gold Stock, Currencies and Reputations have the new look: portrait windows with a parchment page, search on the top bar and a gear for the options. They stay where you drag them.", "both" },
            { "CHANGED", "Gold Stock: characters, realms and guilds are icon tabs, and the export window matches. /goldstock", "both" },
            { "CHANGED", "AddOn Manager has a scroll bar, and Currencies and Reputations have an Open button on their cards.", "both" },
        },
    },
    {
        version = "2.5.18",
        lines = {
            { "CHANGED", "Training Reminder has the new look: a portrait window with icon tabs on a parchment page, the panel beside the spellbook to match, and an Open button on its card. /oxtrain", "forever" },
        },
    },
    {
        version = "2.5.17",
        lines = {
            { "NEW", "This Week: a new module. One window with your Great Vault, bountiful delves, keys and crests, factions, weekly tasks and raid lockouts, and your other characters as they were when they last logged out. /oxweek", "midnight" },
            { "NEW", "Quality of Life: a Housing tab. A clock in the house editor, a search that finds decor by its vendor, zone, achievement or quest (/oxdecor), and a macro that takes you home from an action bar.", "midnight" },
            { "NEW", "Teleports: your houses are beside the hearthstones.", "midnight" },
            { "NEW", "Quality of Life: in a delve, a power can be taken for you when it is the only one offered. Two or more are always left to you. Off until you tick it on the Automation tab.", "midnight" },
            { "NEW", "Experience Bar: a bar that shows up when your Delver's Journey goes up, with how much you gained. Off until you tick it in its options.", "midnight" },
        },
    },
    {
        version = "2.5.16",
        lines = {
            { "NEW", "Item Tooltips: an item in your bags names the quest it starts and whether you did it, or the quest in your log that wants it. An item that gives or needs reputation shows your standing with that faction.", "both" },
            { "NEW", "Item Tooltips: who sells an item, learned from the vendors you visit, the nearest first and more with Shift held. /oxvendor and a Shift-clicked item puts a map pin on the nearest one.", "both" },
            { "NEW", "Item Tooltips: items that give profession knowledge show how much you have not spent yet. Open each profession's window once so it is known.", "midnight" },
        },
    },
    {
        version = "2.5.15",
        lines = {
            { "NEW", "Copy Chat can keep the chat: after a reload or logout the last lines of each chat window come back, a little darker, with a line saying when they are from. Whispers stay out unless you tick them. Off until you switch it on in its options.", "both" },
            { "NEW", "Quality of Life: a Friends List tab. Class colours for character names, the level of Battle.net friends' characters, the realm when it is not yours, and a faction icon if you want it. Off until you switch it on.", "both" },
        },
    },
    {
        version = "2.5.14",
        lines = {
            { "CHANGED", "Share all modules now carries which modules are on or off from the start; untick the box to leave that out. A module that arrives switched on or starred always gets its card on the Modules page, and Undo import takes it all back.", "both" },
            { "NEW", "Setup wizard: modules added since you made your pick have a heading of their own at the top of the list and a NEW tag. The Add modules button on the Modules page says how many are waiting.", "both" },
            { "FIXED", "Sharing a module left out some of its lists, such as the spells ignored in Cooldown Pulse, your own sounds in Sound Muter, the chosen buffs in Buff Tracker, the loadouts in Talent Reminder and every setting of Disenchant Info. They travel now.", "both" },
            { "FIXED", "A shared string could hold the name of the player you had chosen for your soulstone, or a realm typed into Smart Misdirect. Neither is ever included now.", "both" },
        },
    },
    {
        version = "2.5.13",
        lines = {
            { "NEW", "Build your own snowman! During Winter Veil the first page of the main window is his: one click, one part, and he waves when he is done. A button there puts him on your screen, on a snowdrift behind your bars.", "both" },
            { "NEW", "The snowman dresses as the class you are playing: its hat, a scarf in its colour and its gear in his hand, with a look of its own for every class. Untick it for a top hat and a red scarf.", "both" },
            { "NEW", "A snowman on every flight path: he is built part by part as you fly, is ready just before you land, then melts. Off until you tick it on his page or on the Winter tab of Oxed Screen VFX.", "both" },
            { "CHANGED", "Let it snow! has new, finer snowflakes, and all of them turn as they fall.", "both" },
        },
    },
    {
        version = "2.5.12",
        lines = {
            { "CHANGED", "Oxed Screen VFX: a new level is a real event. Light gathers over your head and the level's number slams into a golden seal. Every tenth level adds fireworks, the last one a wreath too.", "both" },
            { "CHANGED", "Oxed Screen VFX: grander loot. A legendary falls from the sky as a star and hangs in a shaft of light with its name before it flies into your bags, and an epic stands in a beam of its colour first.", "both" },
            { "CHANGED", "Oxed Screen VFX: a Mythic+ key in time. The keystone lands with its level on it, cracks and breaks apart, with a star for each level it went up. Three stars light up the whole screen.", "midnight" },
        },
    },
    {
        version = "2.5.11",
        lines = {
            { "NEW", "Modules page: the cards are sorted into sections such as Combat, Bosses, Bags and Interface, with new and updated modules first. Click a heading to fold a section away, or fold them all at once; your choice is remembered.", "both" },
            { "NEW", "Modules page: a new list beside the sort shows only the modules that are switched on, switched off, or new and updated.", "both" },
            { "FIXED", "Auto Confirm no longer stops you putting a new enchant over an old one, on a ring for example. The game does not let addons accept that popup, so it now waits for your click.", "both" },
            { "CHANGED", "Oxed Screen VFX: richer milestones. Wings unfold when you come back to life, a golden wreath closes round a new rank, and killing a player cracks the air, with a third stroke and red screen edges for kills in a row. Round amounts of gold throw up a fountain of coins.", "both" },
            { "CHANGED", "Oxed Screen VFX: new fireworks everywhere, with double balls, willows, rings, crackle and now and then a heart. On New Year's Eve the last five seconds are counted and the year is written in sparks.", "both" },
        },
    },
    {
        version = "2.5.10",
        lines = {
            { "NEW", "Oxed Screen VFX, new moments: a pillar of light when you come back to life, a green burst for a new reputation rank or renown level, red shards for killing a player, and fireworks for round numbers of gold, kills and mounts. Each has its own switch on the Moments tab.", "both" },
            { "NEW", "Oxed Screen VFX: New Year fireworks at midnight on December 31, by your computer's clock.", "both" },
        },
    },
    {
        version = "2.5.9",
        lines = {
            { "NEW", "Oxed Screen VFX: combo. Kills in a row count up beside you, x2, x3 and on, the experience crystals grow with them, and round numbers go off with a flash. Set the time and the side on the Combo tab, or turn it off there.", "both" },
            { "NEW", "Oxed Screen VFX: every section has its own look, amount and text. Experience, a new level, honor, reputation and money can each be crystals, stars, hearts, snowflakes, cubes, skulls or a bit of everything. The General tab is gone, and what you set there was kept.", "both" },
        },
    },
    {
        version = "2.5.8",
        lines = {
            { "NEW", "Oxed Screen VFX: a new Moments tab. Good loot flies into your bags, a new mount, pet or toy gets fireworks, coins spill out on a big purchase, and achievements, finished quests, profession points and beaten bosses each have their own effect and switch.", "both" },
            { "NEW", "Oxed Screen VFX: fireworks for a Mythic+ key in time, more of them the higher the key.", "midnight" },
        },
    },
    {
        version = "2.5.7",
        lines = {
            { "NEW", "Oxed Screen VFX, a new module: crystals burst from you into the XP bar when you gain experience, honor or reputation, coins fly into your bags when you gain money, and a new level is a golden burst. Kills, quests, honor, reputation and gold each have their own switch. /oxvfx", "both" },
            { "NEW", "Oxed Screen VFX: colourful spiders that dash across the screen, during Hallow's End or always, and a swarm of them when you die. Still in development, and off until you choose them.", "both" },
        },
    },
    {
        version = "2.5.6",
        lines = {
            { "NEW", "Feast of Winter Veil: tick Let it snow! at the top of the main page (or in Settings) and snow falls over the screen until January 2, behind every window and bar. The slider beside it sets how much.", "both" },
            { "NEW", "Leveling Finds: gear is scored for your talent spec, a 1% hit or crit counts as a percent and ratings by level, a bow counts for a hunter and an off hand at half. Dungeon loot is on the Gear page, with two rings and two trinkets marked Best now.", "forever" },
            { "NEW", "Leveling Finds: a green arrow on a slot in the character window when something better can be had at your level, and a small tick when nothing known beats what you wear. The slot's tooltip says what and where.", "forever" },
        },
    },
    {
        version = "2.5.5",
        lines = {
            { "FIXED", "Buff Reminder: any buff on you could count as Well Fed and hide the food reminder. Food is now told apart properly.", "both" },
            { "NEW", "Buff Reminder on Forever: every rank of a buff counts and a click casts your best one, on whoever lacks it. Blessings, Divine Spirit, Trueshot, Thorns, armors, shields and weapon imbues are covered, and food, flasks, stones, oils and poisons are found in your bags.", "forever" },
            { "NEW", "Buff Reminder: a group check on a ready check shows who lacks food, a flask or a group buff, and a click posts the names. Also a button for your group buff in combat. Both are off until you choose them in Timing and group tools.", "both" },
            { "NEW", "Buff Reminder: a shopping list of how many of each item to keep, opened at the auction house when you run short, and your own items as reminders: drag one onto the box in Custom buffs.", "both" },
            { "CHANGED", "Buff Reminder: a countdown while you eat, icons tinted when you lack the mana or reagent, and short buffs remind you only near their end.", "both" },
            { "CHANGED", "Mount Spy: a much smaller window with the mount you saw last. Click the + at Seen lately to open the list of every mount seen.", "midnight" },
        },
    },
    {
        version = "2.5.4",
        lines = {
            { "NEW", "Feast of Winter Veil: the OxedHub window is dressed for the holiday from December 15 to January 2, with garlands, icicles, presents and a hat for the dragon. It can be switched off in Settings or with /oxdecor off.", "both" },
        },
    },
    {
        version = "2.5.3",
        lines = {
            { "NEW", "Pet Watch, a new module: icons on screen when your pet is missing, dead, left on Passive, low on health or under crowd control, each with its own sound. For hunters, warlocks, Unholy death knights and Frost mages; builds without a pet are left alone. /oxpet", "both" },
            { "FIXED", "Gear Swap and Targeted By: their options windows open again instead of stopping with an error.", "both" },
        },
    },
    {
        version = "2.5.2",
        lines = {
            { "NEW", "Gear Swap, a new module: a gear icon opens a window with your equipment sets, your specs and every gear slot. Each slot shows how many things in your bags fit it; click one to wear it, right-click a ring or trinket to wear it in the other slot. Anything picked in combat goes on when the fight ends. /oxgear", "both" },
            { "NEW", "Targeted By, a new module: how many enemies target each member on party and raid frames, gold to orange to red. A sound when many enemies are on you, and in PvP a note when an enemy player targets you.", "both" },
            { "CHANGED", "Player Frame: a Gear Swap icon in the row over your portrait, and a badge by the portrait with how many enemies target you. Both can be moved and switched off.", "both" },
            { "CHANGED", "Module cards: Gear Swap, Targeted By and Mount Spy show a short scene of what they do.", "both" },
        },
    },
    {
        version = "2.5.1",
        lines = {
            { "NEW", "Mount Spy, a new module: target a mounted player and a chat line links their mount and says whether you have it; their tooltip shows it too. A window (/oxmountspy) shows the mount turning, where it comes from, and buttons to summon yours, open it in the Mount Journal or link it, with every mount seen lately below.", "midnight" },
            { "NEW", "Target Marker: icons above players' nameplates. Their class, or their role while they are in your group, own icons for friends and guild, pets if you want, a ring in the class colour, round or square. Works with the target marker itself off (/oxtarget icons).", "both" },
            { "FIXED", "Target Range: in combat the distance to an enemy moves in small steps again, not only at 5, 30 and 40 yards. Friendly targets still use your spells only in a fight.", "both" },
        },
    },
    {
        version = "2.4.100",
        lines = {
            { "NEW", "Quality of Life: a Target Range tab. A number you place on the screen shows how far away your target is, coloured by what you can do from there: blue in melee, green within reach of your spells, yellow at the edge of it, grey past it. Optionally your focus under it and the unit under the mouse beside the pointer.", "both" },
            { "NEW", "Target Range: number size, zone name size, outline, background, opacity and every zone colour are yours to set, so it can look the way you want.", "both" },
        },
    },
    {
        version = "2.4.99",
        lines = {
            { "CHANGED", "ActionHub: the node you are filling and its spell in the list are marked with a pulsing cyan frame, easy to see even on yellow icons. Nodes show the rank they hold, tooltips open above, and a dragged spell carries its name and rank and lights the node it will land on.", "both" },
            { "NEW", "ActionHub: Auto Shot, Shoot, Throw and Attack nodes show the weapon in your hand, and light up like the game's bars while they are running.", "forever" },
            { "CHANGED", "ActionHub: while moving nodes the button reads Stop and glows red, so the way out of move mode is clear.", "both" },
        },
    },
    {
        version = "2.4.98",
        lines = {
            { "NEW", "Quality of Life: a Call Me Back tab. Alt-tab away while you eat, fly or wait, and the game's taskbar icon flashes when it is time to come back: food and drink done, flight landed, corpse reached, crafting done, summon or resurrection, ready check, trade, bags full, an idle logout warning and more, each its own switch. A sound can play too, always or only while you are Away.", "both" },
            { "NEW", "Quality of Life: a Player History tab. A player's tooltip shows the year they started playing, their Mythic+ rating and best timed key, and whether they have the newest Cutting Edge or Ahead of the Curve. It is read live when you hover them, and remembered for next time.", "midnight" },
            { "CHANGED", "Quality of Life: the Healthstones tab shows only on warlocks. Everyone else still tells their warlock how many Healthstones they carry.", "both" },
        },
    },
    {
        version = "2.4.97",
        lines = {
            { "CHANGED", "Auto Queue: Ctrl+click the LFG Eye to lock or unlock its position.", "both" },
            { "NEW", "Quality of Life: a Healthstones tab. A warlock in a group gets a small list of who has a Healthstone, who used theirs and who has none, learned from trades, the Soulwell and members who run OxedHub. Tell group says who still needs one.", "both" },
            { "NEW", "Quality of Life: a Soulstone panel for warlocks, under the Healthstones list's options. It shows who carries your Soulstone and for how long, when the spell is ready, and one button that casts it on the player you pinned; click a name in the group below to pin it. /oxss test shows a made-up group.", "midnight" },
            { "CHANGED", "Chat Filter: an ignored player's note shows in their tooltip and when you hover their name in chat. Right-click a player to ignore them for 1, 7 or 30 days, or start the reason with 7d.", "both" },
            { "CHANGED", "Mail: the address book has tabs for saved and recent names, your alts, friends and guild, keeps a note per saved name, and offers saved names beside the To box as you type. Copy to all is now Copy to ticked and asks before more than five.", "both" },
        },
    },
    {
        version = "2.4.96",
        lines = {
            { "CHANGED", "ActionHub: the spell picker shows each spell's rank on its icon, the highest in gold. A slot holding your highest rank moves up by itself when you learn the next one; a lower rank you pick on purpose is kept and cast as that rank.", "forever" },
            { "NEW", "Merchant Price Fix, a new module: at a vendor only the currencies you are short of turn red, instead of every price of the item, and hovering an item lists each price beside what you have.", "both" },
            { "NEW", "Title Manager, a new module: a search box above the titles list in the character window, and a button that sorts it A to Z or newest first.", "midnight" },
            { "NEW", "Quest Focus Hotkeys, a new module: keys that move the focused quest to the next or previous one in your tracker, to the closest one, or clear it. Bind them under Oxed Hub in Key Bindings.", "midnight" },
            { "CHANGED", "Item Tooltips: more ID numbers, in two columns in its options: bonus IDs, item set and equipment set, talent node and entry in the talents window, quest IDs in the quest log, and toy IDs in the toy box.", "both" },
        },
    },
    {
        version = "2.4.95",
        lines = {
            { "NEW", "Talent Reminder, a new module: choose a talent loadout for each dungeon or raid and for any of its bosses. When a different one is in use, a bar says so and a click switches. A boss is recognised when you target it out of combat.", "midnight" },
            { "NEW", "Action Tracker, a new module: a row of your last spells, with lost casts crossed out, channels cut short marked, and the idle time after each global cooldown. Size, layout, background and more can be set, and each fight can be summed up in chat.", "both" },
            { "NEW", "Warband Gold Sync, a new module: every character keeps a set amount of gold, and opening a bank moves the rest into the warband bank or takes what is missing out of it. Any character can have its own amount; hold Shift to skip it once.", "midnight" },
            { "NEW", "Character Pane Info, a new module: item level, enchant, gems and empty sockets on every slot of the character and inspect windows, durability on your own gear, and movement speed and Catalyst charges under the model.", "both" },
            { "CHANGED", "Missing Gems leaves its slot marks to Character Pane Info while that shows gems and enchants. Its reminders before a run still work.", "midnight" },
            { "CHANGED", "Mythic+ Timer has its own preview on its module card.", "midnight" },
        },
    },
    {
        version = "2.4.94",
        lines = {
            { "NEW", "Mythic+ Timer, a new module: the time left with the +3 and +2 marks, enemy forces as a percentage and a count, deaths and the time they cost, when each boss died, and how that compares with your best run of the same dungeon.", "midnight" },
            { "NEW", "Quality of Life: Social Guard declines duels, pet battle duels and group invites from strangers, accepts invites from your guild and friends, and accepts summons and resurrections. Never in combat, and never from a caster who is dead or fighting.", "both" },
            { "CHANGED", "Quality of Life: the options window is wider and has tabs: General, Automation, Social Guard and Secrets.", "both" },
            { "NEW", "Cursor: shake the mouse and the game's own pointer grows for a moment, then goes back to your size. Sensitivity, how long it stays big, a flare when a fight starts, and your character highlighted in combat are in Shake options.", "both" },
            { "CHANGED", "Options windows show a small OxedHub logo under the close button.", "both" },
        },
    },
    {
        version = "2.4.93",
        lines = {
            { "NEW", "Module preview: rest the mouse on a card on the Modules page for a short demo of what the module does, how to switch it on and where its options are. It never opens in a fight.", "both" },
            { "CHANGED", "OxMemes: the alert in the middle of the screen looks like the game's own windows, with a gold OxMemes plate, the match in gold and who said or cast it under it.", "both" },
            { "NEW", "OxedHub Meme Pack has new sounds. Update it on CurseForge to get them.", "both" },
        },
    },
    {
        version = "2.4.92",
        lines = {
            { "FIXED", "Aura Gained/Lost triggers work in Forever: buffs such as the Warlock's Shadow Trance now set them off.", "forever" },
        },
    },
    {
        version = "2.4.91",
        lines = {
            { "NEW", "Hunter Pets reads Beast Training and your stable: every beast shows the ranks it would teach you that you do not know yet, and New for me lists only those.", "forever" },
            { "NEW", "Hunter Pets has a My pet page: experience, loyalty, training points, armour and resistances, food from your bags to feed with a click, and each ability's next step.", "forever" },
            { "CHANGED", "The new-look windows carry the OxedHub logo on their top bar, beside the gear.", "forever" },
            { "CHANGED", "Leveling Finds has the Dungeon Guide's look: the portrait window, icon tabs for Gear, Quests and Dungeons, a gear for options, and the list on parchment.", "forever" },
            { "CHANGED", "Group Finder has the Dungeon Guide's look: the game's portrait window, icon tabs with the whisper count, a gear, and the pages on parchment.", "forever" },
            { "CHANGED", "Module cards: Options is a gear now, and modules with a window have an Open button (or click the icon). The window opens on top of everything.", "both" },
            { "CHANGED", "Hunter Pets has the Dungeon Guide's look: the game's portrait window, icon tabs, a search box and a gear on top, and the list on a parchment page.", "forever" },
            { "ADDED", "Hunter Pets: pins on the world map for beasts that teach you something new, your wishlist and pet trainers; a panel under the target frame; Beast Lore marks a beast studied; a key to open the bestiary.", "forever" },
            { "NEW", "Dungeon Guide knows every dungeon without other addons: bosses, loot with drop chances, and a Tactics sheet with tips, how to get there, dangerous trash, each boss's tactics and abilities.", "forever" },
            { "NEW", "Dungeon Guide has a Best in slot tab: your slots with the best item you can get from dungeons, a route that says which dungeon to run at which level and which is most worth it, and what to take from each boss, drop chance included.", "forever" },
            { "FIXED", "Map pins, quest tracking and the map opened by OxedHub during a fight no longer get OxedHub blamed for a blocked action on the world map. They now wait until the fight ends, with one line in chat.", "midnight" },
        },
    },
    {
        version = "2.4.90",
        -- The wizard is news for everybody who already has the addon.
        important = true,
        lines = {
            { "NEW", "Setup wizard: choose which parts of OxedHub you use (Triggers, Reactions, Toys, OxedRing, ActionHub, Modules) and which modules to switch on. What you leave out is hidden and stops running.", "both" },
            { "NEW", "New players get the wizard at their first login. Everyone else finds a strip about it on the main page, and the Wizard button opens it any time.", "both" },
            { "NEW", "Nothing is lost: your setup from before the wizard is kept, and Restore previous setup in the wizard (or /oxedhub wizard restore) brings it back.", "both" },
            { "CHANGED", "Search, the minimap menu and icons, the main page and toy-mix keys leave out whatever you switched off in the wizard.", "both" },
            { "CHANGED", "Main page: the first slide now introduces the wizard, with the pack links and their status beside it.", "both" },
            { "FIXED", "Closing a game menu that showed a name in combat no longer raises an error.", "midnight" },
        },
    },
    {
        version = "2.4.88",
        lines = {
            { "FIXED", "Main page: the packs page's heading no longer covers its title, and the date line no longer runs under the pack logos.", "both" },
            { "CHANGED", "Main page: the packs page is the first slide again, now that sounds and animations live in the packs.", "both" },
        },
    },
    {
        version = "2.4.87",
        lines = {
            { "CHANGED", "From today OxedHub's sounds are in the OxedHub Sounds Pack and its animations in the OxedHub Animations Pack. Install both from CurseForge and they connect by themselves: every sound and animation you picked plays again and your triggers keep working, with nothing to set up.", "both" },
            { "CHANGED", "OxedHub itself keeps the Effects sounds and the two Hello mascots, and is less than half the size it was.", "both" },
            { "CHANGED", "Without a pack, a sound or animation from it is skipped with one line in chat saying which pack to install, and the trigger pickers only offer what can play.", "both" },
            { "CHANGED", "Reaction Showcase on the main page uses the Hello mascots and Effects sounds.", "both" },
            { "FIXED", "Animations in previews, the position preview, ActionHub and the pickers now also come from the Animations Pack.", "both" },
        },
    },
    {
        version = "2.4.86",
        lines = {
            { "CHANGED", "Sounds and animations leave OxedHub for their own packs on 1 December. Install both packs from CurseForge and everything you picked keeps working. A reminder opens at login until both are installed.", "both" },
            { "NEW", "Teleports: dungeon and raid teleports, named after the dungeon; this season's Mythic+ dungeons come first with a gold dot, or alone if you choose.", "midnight" },
            { "NEW", "Teleports: a teleport cloak, ring or tabard in your bags is put on by one click, and what you wore goes back after the teleport.", "both" },
            { "CHANGED", "Teleports: many more teleport items and toys, racial teleports, your home in the hearthstone tooltip, and a wrong mage portal fixed.", "both" },
            { "NEW", "Quality of Life: Automation window. Skip cinematics you have already seen, hide chosen red error messages.", "both" },
            { "NEW", "Quality of Life: open bags and boxes by themselves, and a button to learn mounts, pets and toys you carry.", "both" },
            { "NEW", "Quality of Life: the combat log switches on in raids, Mythic+, delves and PvP, and off again outside.", "both" },
            { "NEW", "Quality of Life: your key goes into the font by itself and starts when a pull timer ends.", "midnight" },
            { "CHANGED", "Instance Difficulty: a new look for the difficulty bar at entrances.", "midnight" },
            { "CHANGED", "Minimap Buttons: right-click opens the OxedHub window, Ctrl+click the options.", "both" },
            { "CHANGED", "Roll Advisor and Object Glow are out of development.", "both" },
            { "FIXED", "BRes & Lust Tracker: no Lua error when the battle-res charges are hidden in combat.", "midnight" },
        },
    },
    {
        version = "2.4.85",
        lines = {
            { "NEW", "Quality of Life: Secrets, a checklist of secret mounts, pets, toys and puzzles; steps tick off by themselves and set map pins. /oxsecrets", "both" },
            { "NEW", "Quality of Life: Map Player Ping, your arrow pulses when the world map opens or Alt is pressed.", "both" },
            { "NEW", "Quality of Life: /way x y sets a map pin from chat, and a timed event's waypoint counts down.", "both" },
            { "NEW", "Quality of Life: hide the talking head, the zone name or event toasts, and let toasts pass clicks through.", "both" },
            { "CHANGED", "Quality of Life: options split into clear sections, with sounds, a lockbox highlight and a Secrets minimap button.", "both" },
            { "NEW", "Mythic Journey: Push Planner, a target rating and the fewest keys to reach it, with region cutoffs. /mplan", "midnight" },
            { "FIXED", "Flight Timer: a flight far shorter or longer than usual no longer changes the learned route time.", "both" },
            { "FIXED", "Flight Timer: the flight time showed two or three times in the flight map tooltip; now once, and not at all where the game shows its own.", "both" },
        },
    },
    {
        version = "2.4.84",
        lines = {
            { "NEW", "Instance Difficulty module: at a dungeon or raid entrance, a bar picks the difficulty and shows the bosses killed on each; on entering, the difficulty and lockout show.", "midnight" },
            { "NEW", "Auto Queue: a ring round the queue eye fills as the group is found, with the time waited against the average under it.", "midnight" },
            { "NEW", "Quality of Life module: Handy Lockpick, right-click a lockbox in your bags to pick it (rogues, mechagnomes).", "both" },
            { "NEW", "Quest Mobs: \"+2\" on a nameplate when party members still need that mob, or a person icon when only they do.", "both" },
        },
    },
    {
        version = "2.4.83",
        lines = {
            { "CHANGED", "Context Menu Links: \"Copy link\" sits under an OxedHub heading in the right-click menu.", "midnight" },
            { "CHANGED", "The OxedHub signature under windows is gold and easier to read.", "both" },
        },
    },
    {
        version = "2.4.82",
        lines = {
            { "NEW", "Cooldown Pulse module: a spell's icon flashes mid-screen when it is ready again, with a sound if you choose one.", "both" },
            { "NEW", "Sound Muter module: mute Bloodlust, demon summons, chatty mounts and more, always or only in combat. /oxmute add <ID> for any other sound.", "both" },
            { "NEW", "Context Menu Links module: right-click a player or NPC to copy its Raider.IO, Warcraft Logs, Armory or Wowhead link.", "midnight" },
            { "NEW", "Train All module: a button on every trainer learns everything you can afford, one skill at a time.", "both" },
            { "NEW", "Flight Timer: a route shows its time and cost before you have ever flown it.", "both" },
            { "NEW", "Item Tooltips: a player's spec, realm, the mount they ride and their target.", "both" },
            { "NEW", "Modules page: a minimap button for every module, either standalone or gathered into the OxedHub button.", "both" },
            { "NEW", "Minimap Buttons: gather only OxedHub's own icons.", "both" },
            { "CHANGED", "Minimap Buttons: its button wears the Oxed logo and sits on the minimap's edge; Ctrl+click opens the OxedHub window.", "both" },
            { "NEW", "Teleports: random hearthstone, one icon and a different stone after each use.", "both" },
            { "NEW", "Craft Profit: choose which of this character's professions are scanned.", "both" },
            { "NEW", "Auto Confirm: the destroy popup says when the item is a quest item or a crafting material.", "both" },
            { "NEW", "Chat Filter: asks before deleting anything from its lists.", "both" },
            { "FIXED", "Chat Filter: the \"why are you ignoring\" popup no longer opens by itself after login.", "both" },
            { "CHANGED", "Modules page: modules made for the other client are no longer listed; only single-client modules carry a MIDNIGHT or FOREVER tag.", "both" },
            { "CHANGED", "OxedHub's windows carry a small OxedHub signature under the corner.", "both" },
        },
    },
    {
        version = "2.4.81",
        lines = {
            { "NEW", "Roll Advisor: who rolled what reads the game's loot history, showing Need main spec or off spec and Transmog." },
            { "NEW", "Roll Advisor: upgrade % for everyone who rolls (switch it on in List options): a green or red line under each player." },
            { "NEW", "Roll Advisor: the list is kept through a reload, a fresh one per dungeon or raid, with how many items each player has won." },
            { "NEW", "Roll Advisor: search the list, right-click an item to tell the group who won, and see its auction price (Auctionator, TSM, Auctioneer)." },
            { "NEW", "Roll Advisor: hide the Need and roll lines in chat, open the list only after a fight, and a key for it in Key Bindings." },
        },
    },
    {
        version = "2.4.80",
        lines = {
            { "CHANGED", "Layer Swap is removed. Blizzard is disabling the game functions that addons used to move players between layers, so the module can no longer work.", "forever" },
            { "NEW", "Object Glow: quest objects have their own on/off switch, like skinning and other objects." },
            { "FIXED", "Object Glow: the nearest quest NPC no longer gets a health bar and level over its quest mark when your interact settings were already on." },
        },
    },
    {
        version = "2.4.79",
        lines = {
            { "NEW", "Disenchant Info: choose how long before the auction house is scanned again, and a reload no longer starts a new scan." },
            { "NEW", "Craft Profit: choose how long before the auction house is scanned again (20 minutes until now)." },
        },
    },
    {
        version = "2.4.78",
        lines = {
            { "FIXED", "Object Glow: a friendly NPC near you shows its name and title again, never a health bar or a lone level badge over its head." },
            { "NEW", "Object Glow: choose the colour of a friendly NPC's name and title in Nodes near you." },
        },
    },
    {
        version = "2.4.77",
        lines = {
            { "FIXED", "Layer Swap: leaving the host's group after the move works again, also when the host passed you the lead.", "forever" },
            { "FIXED", "Item Tooltips: after a layer swap your character is no longer counted twice as an alt on another realm.", "forever" },
        },
    },
    {
        version = "2.4.76",
        lines = {
            { "FIXED", "Object Glow: the NPC nearest you keeps its name again. Only the health bar is hidden, so its quest mark stays clear." },
            { "CHANGED", "Roll Advisor: who rolled what shows the item's name and each player's name under their roll. Item icons no longer show a question mark." },
            { "CHANGED", "What's New opens on the sound and animation packs page. Each line says when a change is only for Forever or Retail." },
        },
    },
    {
        version = "2.4.75",
        lines = {
            { "NEW", "Craft Profit: beside a profession window or trainer, every recipe sorted by the gold it earns. It scans auction prices itself, no Auctionator needed. Every profession works, Cooking and First Aid too." },
            { "CHANGED", "Disenchant Info is now a module on the Modules page instead of a trigger. On WoW Forever it knows what each item disenchants into by its item level." },
            { "CHANGED", "Roll Advisor: who rolled what is narrower, each item shown as its icon with item level, the name on hover. /oxroll opens it." },
            { "FIXED", "Gold Stock: no error at login when the realm name is not known yet." },
        },
    },
    {
        version = "2.4.74",
        lines = {
            { "FIXED", "Object Glow: the name and health bar over the nearest NPC no longer cover its quest mark." },
            { "FIXED", "Layer Swap no longer switches nameplates on by itself. It shows them once when you click the portal.", "forever" },
        },
    },
    {
        version = "2.4.73",
        lines = {
            { "NEW", "Layer Swap: your layer as a portal on screen. Click it to move to another layer, right-click to pick one. Hosts other players, with guild layers, chat offers and host ranks.", "forever" },
            { "NEW", "Buff Reminder: a reminder when Find Minerals, Find Herbs, Find Fish or Find Treasure is off. Click the icon to switch it on." },
        },
    },
    {
        version = "2.4.72",
        lines = {
            { "CHANGED", "Rank Up speaks Russian, with wider buttons to fit.", "forever" },
        },
    },
    {
        version = "2.4.71",
        lines = {
            { "ADDED", "Rank Up, a new module: finds spells on your action bars at a lower rank than you know and swaps in the highest, after you look. Keep rank leaves a down-rank alone.", "forever" },
            { "ADDED", "Leveling Finds: a Close all button above the cards.", "forever" },
        },
    },
    {
        version = "2.4.70",
        lines = {
            { "FIXED", "Roll Advisor: Who rolled what shows each player once. On Forever a name with a surname no longer appears twice, once rolled and once waiting." },
            { "FIXED", "Roll Advisor: two copies of the same item are kept apart, each with its own rolls, and anyone who never chose shows as No roll." },
            { "ADDED", "Roll Advisor: loot is grouped by the boss that dropped it, trash in one group per zone. Older items fold to one line with the winner, click to open them." },
            { "CHANGED", "Roll Advisor: the window is only as tall as what it holds and scrolls after that. Options for how many lines, its size and hiding passes." },
            { "FIXED", "The close button works in combat on Who rolled what, Currencies, Reputations, the Attributes stat picker, the icon picker and the Shattersight windows." },
        },
    },
    {
        version = "2.4.69",
        lines = {
            { "FIXED", "Quest Mobs: no icon on the NPC a quest is handed in to, only on what you kill or loot." },
            { "FIXED", "Object Glow: a place you just gathered is no longer pointed at again after a reload. How long it keeps quiet is set in Pointer and counter." },
            { "CHANGED", "Object Glow: the sparks flying from your character toward old spots and marks are off by default. Switch them back on in Pointer and counter." },
        },
    },
    {
        version = "2.4.68",
        lines = {
            { "ADDED", "Object Glow: sparks on herbs, ore and quest objects near you, on the node itself, no mouse needed. In Options, Nodes near you." },
            { "ADDED", "Object Glow: an optional card with an arrow, the name and the distance to the nearest place where you gathered before. In Options, Pointer and counter." },
            { "FIXED", "Roll Advisor: Who rolled what no longer mixes up names, items and rolls, and long lines no longer overlap." },
            { "CHANGED", "Object Glow, Quest Mobs, Cursor and Auto Queue use less memory and processor time." },
        },
    },
    {
        version = "2.4.67",
        lines = {
            { "FIXED", "Object Glow: the game's own sparkle on things to pick up goes away when the module is off, and the outlines come back." },
            { "FIXED", "Object Glow and Quest Mobs no longer cause tooltip health bar errors on the main game, and Object Glow is lighter while the mouse rests on a corpse." },
            { "CHANGED", "Roll Advisor: the Show a sample button is gone. Who rolled what opens from its options or the minimap button." },
        },
    },
    {
        version = "2.4.66",
        lines = {
            { "FIXED", "Buff Reminder did not load in 2.4.65. It works again, with the new combat warnings." },
            { "FIXED", "On the main game, the health bar in unit tooltips no longer throws errors blamed on OxedHub." },
        },
    },
    {
        version = "2.4.65",
        lines = {
            { "NEW", "Thanks for the Buff: when a stranger buffs you, an emote at them and a line in your chat. Big spells from your group, like Power Infusion or a Soulstone, are noted too. /oxthanks thanks your target." },
            { "NEW", "Buff Reminder: a warning in combat for every class on WoW Forever. Cheetah or no aspect, no seal, travel form, no weapon imbue, no Battle Shout, no armor, no Inner Fire, no poison." },
            { "NEW", "Buff Reminder: hunters get an icon for Aspect of the Hawk when no aspect is on." },
            { "NEW", "Roll Advisor: a window shows who pressed Need, Greed or Pass on each item, their roll and who won." },
            { "NEW", "Group Finder: a Post LFG button makes a post from your picked dungeons and roles. Decline sends a polite no, and players who whispered you are lit up in the list." },
            { "CHANGED", "Leveling Finds: a two-hander now has to beat both hands together, and each item says why you cannot use it yet. A choice of weapons, and more on the item tooltip." },
        },
    },
    {
        version = "2.4.64",
        lines = {
            { "NEW", "Object Glow: sparks around the pointer on herbs, ore, quest objects and corpses you can skin, each in its own style. It can also switch on the game's own sparkle for things to pick up." },
            { "NEW", "Object Glow: a beacon of light stays where the mouse found something, so one sweep across the screen lights up every find. Its size, height, colour and parts are yours to set." },
            { "NEW", "Object Glow: sparks fly toward the game's own marks and toward places where you gathered before, and a counter shows the beasts left to skin." },
            { "NEW", "Roll Advisor: on a Need/Greed roll a panel says whether the item is an upgrade, by how much and what it replaces, and suggests a button. It never rolls for you." },
            { "NEW", "Roll Advisor on WoW Forever: it also says when the item is the best for its slot right now or is on your Leveling Finds wishlist." },
            { "CHANGED", "OxMemes: a new card on screen when something matches, with emoji icons." },
        },
    },
    {
        version = "2.4.63",
        lines = {
            { "NEW", "Training Reminder: hunter pet abilities, warlock demon tomes, prices with your reputation discount, and an optional Train All button at the class trainer." },
            { "NEW", "Training Reminder: a panel beside the spellbook shows what to learn for the page you have open, then the other pages." },
            { "CHANGED", "Training Reminder: a new window with tabs (All, Ready to learn, Coming soon, Other, Ignored), larger icons and the source of each spell." },
            { "CHANGED", "Hunter Pets and Training Reminder use the game's own tab buttons and scroll bar." },
            { "FIXED", "Training Reminder: the card no longer comes back on every level up, login or reload. The same list waits for your interval; new spells still show at once." },
            { "FIXED", "Training Reminder: a hunter's pet abilities no longer always show as unlearned, and druid Lacerate and Bear Form ranks are read right." },
            { "FIXED", "Options windows opened from another one, such as Hunter Pets' Box look, no longer pile up on top of each other or raise an error." },
        },
    },
    {
        version = "2.4.62",
        lines = {
            { "NEW", "Training Reminder: a card when your trainer has new spells for you, and again later if you forget. Talents, profession ranks and weapon skills too. /oxtrain" },
            { "NEW", "Group Finder (in development): the game's group listings and group posts from chat in one list, with filters. /oxlfg" },
            { "NEW", "Leveling Finds: each new best item comes up as a card on screen that stays until you close it. Click one to see the list." },
            { "CHANGED", "Modules still in development carry an IN DEVELOPMENT tag on their card." },
            { "FIXED", "Gold World Quests: the minimap button no longer raises an error." },
        },
    },
    {
        version = "2.4.61",
        lines = {
            { "NEW", "Quest Mobs: a quest icon and your progress (4/7) on the nameplate of every mob your quests need, so you see them from afar. Count left, quest name, health bar colour and a sound when an objective is done are in its options." },
            { "NEW", "Leveling Finds: Best now shows the best item you can get for each slot at your level, and tells you in chat when a new one opens up." },
            { "NEW", "Leveling Finds: upgrades are judged by stats for your class, not only item level. Item tooltips say when something is an upgrade." },
            { "NEW", "Leveling Finds: the best reward in the quest window gets a green outline, or gold for the one that sells for most, and is named in chat at hand-in." },
            { "NEW", "New and updated modules are tagged on their cards and shown first, and the Modules button says NEW until you look." },
        },
    },
    {
        version = "2.4.60",
        lines = {
            { "NEW", "Hunter Pets on WoW Forever: every beast has a card with a 3D model, what it teaches rank by rank and a map of where it lives." },
            { "NEW", "Hunter Pets: star beasts for a wishlist. You get an alert when one is near and marks on the minimap." },
            { "NEW", "Hunter Pets: new Families and Abilities pages, and sorting by nearest or fastest attack." },
            { "NEW", "Hunter Pets: a warning when your pet is low on health in a fight." },
            { "FIXED", "Hunter Pets no longer asks for food just after a meal or while the pet is being called or dismissed." },
        },
    },
    {
        version = "2.4.59",
        lines = {
            { "NEW", "Mouseover Info: a small panel for the unit under your cursor with name, level, guild, target and quest lines. Follows the cursor or stays where you put it." },
            { "NEW", "Export has All Profiles: one string with every profile. Paste it into Import on WoW Forever (or the main game) to copy them all over." },
            { "NEW", "Leveling Finds: Shift-click a row to get its Wowhead link." },
        },
    },
    {
        version = "2.4.58",
        lines = {
            { "CHANGED", "WoW Forever: the first page names the new Forever-only modules, Leveling Finds and Hunter Pets." },
        },
    },
    {
        version = "2.4.57",
        important = true,
        lines = {
            { "NEW", "WoW Forever: Leveling Finds shows quests and dungeons for your level with a map pin, and the gear quests give for your class, slot by slot. Tick several classes if you wear their gear too." },
            { "NEW", "WoW Forever: Hunter Pets. A pet box you can place anywhere with happiness and loyalty, click it to feed. Reminders when the pet is hungry, dead or not out, and a bestiary of every tameable beast with what it teaches and where it lives." },
        },
    },
    {
        version = "2.4.56",
        important = true,
        lines = {
            { "NEW", "OxedHub now runs on WoW Forever as a beta test. Leave feedback with the button on the first page of the main window." },
            { "CHANGED", "On WoW Forever, modules that need what only the main game has (Mythic+, world quests, boss timers and others) are hidden." },
            { "FIXED", "WoW Forever: fixed errors at login and when opening a trigger." },
        },
    },
    {
        version = "2.4.55",
        important = true,
        lines = {
            { "NEW", "MythicLooter: the new raid Kith'ix is on the Raids tab with all of its loot, and the latest enchants and Voidcore items are in." },
            { "NEW", "MythicLooter Run Tracker: a live pull line shows your forces now, plus what the mobs you are fighting will give, and the total after the pull. Move it, lock it, scale it, or show counts instead of percentages. Find it under Pull and nameplates in the Run Tracker options." },
            { "NEW", "Run Tracker's text on enemy nameplates can show the percentage, the count or both, in your own colour, size and position. The tooltip can show the count too." },
            { "CHANGED", "Share all modules brings your favourite stars along. An import only adds stars, and Undo import takes the new ones away again." },
        },
    },
    {
        version = "2.4.54",
        important = true,
        lines = {
            { "NEW", "Share all modules button on the Modules page: copy the settings of every module as one string and import them on another account. Tick Include on/off to bring along which modules are switched on. Undo import puts yours back." },
            { "FIXED", "The Share window's text box held only one character, so strings could not be copied or pasted." },
        },
    },
    {
        version = "2.4.53",
        important = true,
        lines = {
            { "NEW", "Share button on every built-in module's card: copy that module's settings as a string, or send them to chat as a link. Import shows every setting before it is applied, and Undo import puts yours back." },
            { "CHANGED", "A shared string carries a module's settings only: never whether it is on, and never private lists such as whispers, mail contacts or Auto Vendor's items." },
            { "FIXED", "Share links in chat: fixed an error from secret chat text in a fight, sending and receiving on the current game version, and clicking your own link in a whisper." },
        },
    },
    {
        version = "2.4.52",
        important = true,
        lines = {
            { "NEW", "Target Marker module (Modules, Combat): a marker on your current target's nameplate, in thirteen styles: arrows, a dot, a raid mark, a crosshair, a column of light, or a box, corners, glow, tint or line on the health bar. Choose its colour, a second colour for combat, size, opacity and animation, a sound on a new target, and whether it shows only on enemies or only in combat. Type /oxtarget." },
            { "NEW", "Game Events module (Modules, Quests & Travel): a list of what is on today and what is coming up, read from the game's calendar, and it opens beside the calendar too. Click a holiday for its Wowhead link. Type /oxevents." },
            { "NEW", "Keep Open module (Modules, Character & UI): opening a game window no longer closes the others, and Escape closes them. Pair it with Frame Mover to give each window its own place. Type /keepopen." },
            { "NEW", "Gold Stock is now its own module (Modules, Bags & Mail). Type /goldstock. If you already used it, it stays on and keeps your characters. /gwq gold still opens it." },
            { "NEW", "Gold Stock counts gold waiting in the mail, read when a character opens a mailbox. Gold you mail to your own characters stays in the total from the moment it is sent." },
            { "CHANGED", "Gold Stock's export now lists guild banks and the warband bank as well as characters, with bags, mail and total in their own columns." },
            { "FIXED", "Gold Stock keeps the warband bank's amount if the game has not sent it yet after login, instead of showing 0." },
            { "CHANGED", "MythicLooter: the automatic tank and healer marks are gone. The game refuses raid marks from addons, and each try raised an error." },
            { "CHANGED", "Copy Chat's button is round, like the Chat Buttons." },
            { "FIXED", "Unit Frames: with EllesmereUI, the spec icon, item level and range now show on its target and focus frames." },
            { "FIXED", "KickBar shows its spell icon again instead of an empty square." },
            { "FIXED", "Smart Misdirect: the macro's icon shows the cooldown, it no longer casts at a random target or brings up the targeting cursor when a button is empty, and a pet called after login is found. Pressing Create / Update Macro also switches the module on. Macros made before this update fix themselves." },
            { "CHANGED", "Game Events, Keep Open, Gold Stock and Target Marker each have a minimap icon, which you can turn off in their options." },
            { "CHANGED", "Gold Stock's list has the addon's own scroll bar and scrolls with the mouse wheel." },
            { "CHANGED", "What's New shows how many days are left until sounds and animations move to their own packs, with buttons for both packs and whether each one is installed." },
        },
    },
    {
        version = "2.4.51",
        important = true,
        lines = {
            { "FIXED", "Player Frame: the War Mode button opens your talents, where the switch is. Addons are not allowed to change War Mode themselves, so the button raised an error." },
            { "FIXED", "Unit Frames and Player Frame no longer raise an error when moving the pet frame's text and other pieces the game keeps secret in a fight." },
            { "FIXED", "Party Keystones: Announce works again. A character in the message made the game refuse it, and when chat is closed to addons the list is shown to you instead." },
            { "FIXED", "MythicLooter: when the game refuses raid marks or party messages it says so once, and stops trying until the next game patch." },
            { "FIXED", "MythicLooter no longer raises an error when its window changes size in combat. It waits for the fight to end." },
        },
    },
    {
        version = "2.4.50",
        important = true,
        lines = {
            { "NEW", "Player Frame module: your own frame tidied up, with buttons for dungeon and raid difficulty, loot spec, War Mode, your Mythic+ rating and key, item level and spec. Click for the quick choice, right-click to pick. Drag them where you want with /oxpf move." },
            { "NEW", "Unit Frames module: class colours and spec icons with item level on target, focus and party frames, range in yards, what each party member and boss is targeting, where your party is, their rating and deaths. Move the pieces with /oxuf move." },
            { "CHANGED", "Mythic Journey has the same look as MythicLooter, and its options have a button to open it." },
        },
    },
    {
        version = "2.4.49",
        important = true,
        lines = {
            { "NEW", "Mythic Journey module: your Mythic+ season at a glance. A rating graph, your best key in each dungeon, the milestones you have reached and your recent keys. Open it with /mjourney." },
            { "NEW", "WQ Achievements: a table of zones, so you choose which ones are checked. Scanning on its own is now off by default and runs only when you ask." },
            { "NEW", "Item Tooltips: counts in the warband bank, your bank and your guild banks. Race icons, place icons, a tick beside this character and new options for how the list looks." },
            { "FIXED", "Gold Stock asks before deleting a character, and the question is no longer hidden behind the window." },
            { "FIXED", "Trinket Ready ignores trinkets with no Use: effect, such as \"Equip: chance on hit\" ones." },
            { "CHANGED", "Chat Filter: the ignore reason window shows the OxedHub name, so you can tell it is ours." },
        },
    },
    {
        version = "2.4.48",
        important = true,
        lines = {
            { "NEW", "Trinket Ready module: a sound and an alert the moment an on-use trinket is ready again. Drag the alert where you want it, pick its size, colour and how long it stays, and whether it shows the icon, the name or both." },
            { "NEW", "MythicLooter: a This Week tab. Your keystone (click its icon to teleport), this week's affixes, your rating with the best run in each dungeon, and how far each Great Vault row has got, with the item level of every slot you have unlocked." },
        },
    },
    {
        version = "2.4.47",
        important = true,
        lines = {
            { "FIXED", "Triggers: the Interrupt rule hears your kick land again. It was only listening to you and your pet, so every kick, even a good one, counted as a miss. A kicked channel now counts as a success too." },
            { "NEW", "Triggers: Solar Beam, and the warlock Spell Lock and Axe Toss, count as interrupts." },
            { "FIXED", "MythicLooter: the tank and healer marks reach players already wearing another mark, and are also set on a ready check inside a dungeon, so they arrive whoever slots the key." },
            { "FIXED", "Buff Reminder keeps working inside Mythic+ dungeons. While the game hid auras the bar froze, and food, flasks and oils stayed on it after you had used them." },
        },
    },
    {
        version = "2.4.46",
        lines = {
            { "CHANGED", "Every message OxedHub writes to chat now starts with OxedHub:, so it is always clear where it came from." },
        },
    },
    {
        version = "2.4.45",
        important = true,
        lines = {
            { "NEW", "Triggers: a Meme action. Any trigger can shake, tilt or blow up the screen with one of OxMemes' effects, for example when you die. A click picks the effect, Shift-click shows it. It plays while the OxMemes module is on." },
            { "CHANGED", "OxedHub's bars and icons hide during pet battles and come back when the battle ends." },
            { "CHANGED", "OxMemes: \"69\" is no longer one of the preset keywords." },
            { "NEW", "Buff Reminder: /oxbuffs why says, for every group buff another class gives, why its \"ask\" icon is or is not showing." },
            { "FIXED", "KickBar and Threat Bar sit on EllesmereUI's nameplates. Before, they followed a hidden bar and ended up in the wrong place or out of sight." },
        },
    },
    {
        version = "2.4.44",
        important = true,
        lines = {
            { "NEW", "Russian language (testing). Pick it in OxedHub's settings; it follows that choice, not the game client's, and MythicLooter follows it too." },
            { "NEW", "AddOn Manager module (/oxaddons): a tidier addon list. Plugins sit under the addon they need, DBM- and BigWigs_ parts stay together, there is a search, switching for this character or for all of them, and saved sets to swap between. It says clearly when a reload is needed." },
            { "NEW", "Frame Mover module (/oxmove): drag any of the game's windows by an empty part and it opens there next time. Ctrl and the mouse wheel over a window make it bigger or smaller. Protected windows are never touched in combat." },
            { "NEW", "Toy mixes: a key for any saved mix (the Keybinds button by Save, or /oxmixkeys), without putting it on an ActionHub or OxedRing node first. It runs the mix's sound, animation, emote and chat too." },
            { "NEW", "One switch on the dashboard turns every module off, and on again brings back exactly the ones you had on." },
            { "NEW", "Inviter Info: a group window of its own when the group finder puts you in a group, in OxedHub's stone frame. The activity, your role, group name, leader, playstyle, item level, voice chat and description, and a teleport button for dungeons (or a plain \"Teleport not learned yet\"). It opens again when the group fills up, also for a group you listed, and a line in chat brings it back. Every row can be switched off, with Test and Reset position." },
            { "NEW", "Inviter Info: the line under a group invite has font, size, outline, colours, background, ornate frame, above or below, and the gap. Choose what it says (class, class colour, race, realm, friend or guild), a sound on an invite, and \"Show a test invite\" to see it in place." },
            { "CHANGED", "MythicLooter: its Mythic+ group window is gone; the group window is Inviter Info's now, and MythicLooter's options link there. MythicLooter's windows always keep OxedHub's look, even with EllesmereUI or another skin addon loaded." },
            { "NEW", "Buff Reminder: \"Choose your buffs\" at the top of its window. Every buff of every class with its icon and its own tick box, by section: talents and gear, group buffs you give, group buffs from others (each one on its own), your own buffs, buffs you put on others, pet, consumables, and your custom buffs." },
            { "NEW", "Buff Reminder: custom buffs drop down spell suggestions as you type, the same search the triggers use. Click one to add it." },
            { "NEW", "Buff Reminder: several demons per content for warlocks, and an opt-in \"not one of your demons\". Fel Domination before a summon, a pinned Soulstone target, a healthstone charge threshold, a repair icon that summons your repair mount or uses an Auto-Hammer or Jeeves, and a reminder before a Mythic+ key starts." },
            { "NEW", "Buff Reminder: hide items from older expansions, delve food only in delves (and gone after 30 seconds), food and flasks without any in your bags only on a ready check, the ask cooldown as a choice, only check yourself for group buffs, a ready-check-only bar, and a minimap button." },
            { "NEW", "Minimap buttons of their own for WQ Achievements, Chat Filter, Chat Buttons, Item Tooltips, Cursor, Camera and Durability: a click opens the module, a right-click its options." },
            { "FIXED", "Run Tracker: role marks now reach the healer too. They are set one at a time; in one burst only the tank's arrived." },
            { "FIXED", "Shattersight: holding Shift over enchanting dust or shards outside your bags (auction house, bank, another addon's window) no longer raises an error." },
        },
    },
    {
        version = "2.4.43",
        important = true,
        lines = {
            { "NEW", "Chat Buttons module (/oxchat): Say, Group and Guild buttons by the chat window. Say keeps who whispered you and what they said, with a count of unanswered ones. Group sends a line of your own on the mouse wheel and can answer ready checks for you (Alt stops it). Guild shows who is online and marks new applicants and unread community messages. Right-click any of them to whisper someone." },
            { "NEW", "WQ Achievements module (/wqach): the world quests up right now that count toward an achievement you still need, or reward a mount, pet or toy you do not have. Every criterion is checked against the game, not guessed. Still needed only or all, this expansion or every one, and which rewards to look for. Click a quest for the map, an achievement to open it, shift-click to link it, right-click for a web link." },
            { "NEW", "WQ Achievements: a screenshot the moment you earn an achievement, and a quest mark over the nameplate of any mob your quest log needs (it keeps working in combat)." },
            { "NEW", "Minimap Buttons module (/oxmb): every addon's minimap button gathered behind one button. A click opens them in a drawer that grows in the direction you pick, with the number per row and both sizes adjustable. It can close itself when the mouse leaves, hide the game's addon compartment and hide in pet battles. Switching it off puts every button back on the minimap." },
            { "NEW", "Gold World Quests: Gold Stock (/gwq gold). The gold on every character, each guild bank once you open it, and the warband bank, with totals. Three views (characters, realms, guilds), sorting by any column, a search and a least-gold filter, guild banks you can leave out of the total, and an export to CSV or JSON." },
            { "NEW", "MythicLooter: the window that opens when you join a Mythic+ group now also shows the group's name, leader, play style and description under the dungeon teleport, so they stay readable after the Group Finder closes. A line in chat says where you were invited, the play style and your role, with an [Open reminder] link that brings the window back." },
            { "NEW", "Chat Filter: a Last Match tab. Everyone from your last arena or battleground with the result (Victory, Defeat, or Rating up and down in Solo Shuffle), your rating and MMR change, and each player's rating change. Click a player to ignore, report or whisper them. It stays after you leave and has its own key in Key Bindings." },
            { "NEW", "Chat Filter: in a match it now also catches the enemy arena team, whoever your team targets and every nameplate you see, so a player who threw without a word can still be found. Battle.net friends get a Report entry on their menu." },
            { "CHANGED", "MemedOn is now called OxMemes. Your keywords, spells and settings stay as they were." },
            { "NEW", "OxMemes spells: suggestions with icons while you type a spell to add, the same search the triggers use (your spellbook and common spells of other classes). Click one to add it." },
            { "FIXED", "OxMemes: a long sound or effect name no longer runs over the next button; it is cut to fit, the full name in the tooltip." },
            { "CHANGED", "Chat Filter: the ignore list is a table now. Player, server, how many days on the list, when it expires and the reason you gave, each in its own column." },
            { "FIXED", "Bonus Roll Guard works again: Roll and Pass now open a question that names the spec the loot goes to. Confirm rolls, Cancel or Escape keeps the coin." },
            { "FIXED", "Party Keystones: clicking a dungeon icon teleports there for this season's dungeons too (Den of Nalorakk, Altar of Fangs, Voidscar Arena and the rest). Their icons did nothing before." },
        },
    },
    {
        version = "2.4.42",
        important = true,
        lines = {
            { "NEW", "Camera module (/camera): the game's hidden ActionCam in a window. Tilt the camera up (separate angles on foot and flying), over the shoulder, head movement, turn toward your enemy or the NPC you talk to; plus zoom distance and speed, turn speed, field of view, follow style, seeing through walls." },
            { "NEW", "Camera: presets (Subtle, Cinematic, Action, Off), enemy focus only in a fight, centred again while mounted, all of it off in raids. Switching the module off puts every camera setting back as it was." },
            { "CHANGED", "Cursor: does nothing while the mouse rests and nothing on it moves, instead of updating 50 times a second." },
            { "CHANGED", "Currencies: reads only the currency that changed, not every one of them. Looting no longer causes a short stutter, and far less memory is used." },
            { "CHANGED", "MemedOn: listens to your own buffs only. Before, every buff change on every unit around you reached it and was thrown away." },
            { "FIXED", "Currencies: hovering the gold line no longer raises an error." },
        },
    },
    {
        version = "2.4.41",
        important = true,
        lines = {
            { "NEW", "Item Tooltips module (/itt): ID numbers on items, spells, buffs, NPCs, quests, currencies, achievements, mounts, toys, pets and appearances, in the format and behind the key you pick." },
            { "NEW", "Item Tooltips: who cast a buff or debuff (class or reaction colour), its dispel type, time left and stacks; an item's expansion, type, max stack with the price of a full stack, and keystone affixes." },
            { "NEW", "Item Tooltips: collected or not for mounts, toys, battle pets and appearances, and how many of an item each of your characters holds in bags, worn, bank and mail, plus the warband bank and a total." },
            { "NEW", "Item Tooltips: an icon beside the tooltip and a border in the item's quality colour, both optional." },
            { "FIXED", "MemedOn spells: Test always plays (a quick second click, or any other alert just before, used to swallow it). A typed spell, id or shift-clicked link is checked and saved with the game's own spelling. \"Self\" buffs fire once when they land instead of every 4 seconds, and no longer error in combat." },
            { "FIXED", "Durability: far less memory use. The repair cost is worked out only when you hover the readout or a reminder goes out." },
        },
    },
    {
        version = "2.4.20",
        important = true,
        lines = {
            { "NEW", "Auto Queue: on the pinned list, the X on a row leaves that queue or cancels that application. Group Finder rows show the leader, the run's playstyle (Relaxed, Competitive...), the leader's score and 3/5 members; hover one for the full listing with its note." },
            { "NEW", "MythicLooter Run Tracker: every boss's target marked on the bar with your current section lit, and an optional big \"still needed\" number on screen in your own colours (Options, Look)." },
            { "NEW", "MythicLooter Run Tracker: targets from your very first key. Each boss gets an estimate until a timed run gives the dungeon real numbers; later timed runs are averaged in instead of replacing them. 2 decimals if you like." },
            { "NEW", "Durability module: your gear's durability on screen (lowest item or average, green to red, pulsing red below your warning line), every slot and the repair cost in its tooltip, and a chat reminder on entering a dungeon, raid, arena or delve, after death and in cities. /dura" },
            { "NEW", "Chat Filter ignore list: ignoring someone asks for a reason, also through the game's own Ignore and /ignore, which now join the account-wide list too." },
            { "NEW", "Chat Filter: Recent Players tab (/oxfilter). Everyone you grouped with or played a battleground or arena against in the last 7 days, with where. Click one to ignore, report or whisper them, even if they never said a word." },
            { "NEW", "Chat Filter: right-click a name in chat for \"Report this message\" and \"Ignore + report\". The report carries the message itself; the game's chat menu has no Report at all." },
            { "NEW", "Chat Filter ignore list: a warning with your reason when an ignored player whispers you, talks in your group, joins it, leads a group you sign up to or invites you, or applies to your listing." },
            { "CHANGED", "Prey Hunt is now a module (Modules > Prey Hunt) instead of a trigger. If you used the trigger, its settings and sounds are moved over and the module is switched on for you; the old trigger is switched off and can be deleted." },
            { "FIXED", "Bloodlust and buff (cooldown) sounds no longer play late, after the pull or on leaving a dungeon. A buff the game hid during the fight is taken in silently when it shows up later." },
            { "FIXED", "MythicLooter Run Tracker: the enemy forces bar was drawn empty." },
            { "FIXED", "Holiday decorations (pumpkins, cobwebs, the dated line) disappeared after the calendar was opened from the window and closed again." },
        },
    },
    {
        version = "2.4.19",
        important = true,
        lines = {
            { "NEW", "Auto Queue: a Queued For list names every dungeon you picked, each Raid Finder wing, your Group Finder applications and listing, and battlegrounds, arenas and brawls, with their pictures." },
            { "NEW", "Auto Queue: each row shows how long you have waited, the estimate, which roles are still missing and when an application expires." },
            { "NEW", "Auto Queue: keep the list on screen while you are queued (drag its header) or see it by hovering the eye. List Settings sets its size, width, opacity and rows; Preview List shows it without a queue." },
            { "NEW", "Auto Queue: when your group is ready, chat names the dungeon." },
            { "CHANGED", "Bloodlust and Heartbeat triggers make far less garbage in long fights. Gold World Quests no longer scans zones during a fight; it waits until the fight is over." },
            { "CHANGED", "/oxprofile tells apart files with the same name, no longer blames OxedHub for loading screens or for frames another addon spent, and says when a frame was not measured." },
            { "FIXED", "MythicLooter: the tank and healer are marked when the key goes in. Once the run had started the game refused marks from addons." },
            { "FIXED", "Holiday decorations could raise an error while another addon had the calendar open." },
        },
    },
    {
        version = "2.4.18",
        important = true,
        lines = {
            { "NEW", "OxedHub Sounds Pack and OxedHub Animations Pack are on CurseForge. To keep OxedHub light, its sounds and animations are moving into them; they leave the main addon on 1 December 2026." },
            { "NEW", "With the packs installed, every sound and animation you picked plays from them by itself. Your triggers and settings stay exactly as they are, with nothing to set up again." },
            { "NEW", "The main page opens with a countdown to the move, links to both packs and whether each one is installed. \"Got it, hide this\" takes the page away; /oxpacks brings it back." },
            { "CHANGED", "Holiday decorations take their dates from the game's own calendar, so they start and end on the real days of each event." },
            { "FIXED", "Hallow's End decorations did not appear during the first days of the event." },
        },
    },
    {
        version = "2.4.17",
        important = true,
        lines = {
            { "NEW", "Currencies module (/oxcurrency): every currency for all your characters in one list, grouped by expansion like the game's own tab, with search and Collapse all. Each character is saved when it logs in." },
            { "NEW", "Currencies: the total across your characters on each row; click a currency to see who holds how much. Transferable currencies use the warband's live amounts, so totals stay right after a transfer." },
            { "NEW", "Currencies: Shift-click a currency to pin it to a small bar on screen. Drag it anywhere, lock it, size it, or run it downwards. Pinned currencies get a green dot in the list." },
            { "NEW", "Currencies: right-click to set a goal (\"5,000 anima\"), shown on the row and the bar, with a message and sound when reached. Amber near a cap, red at it." },
            { "NEW", "Currencies: tooltips show this session's gains and spending, per hour, today, and the amount a week and a month ago." },
            { "NEW", "Currencies: gold for every character plus the warband bank; hover the summary for the breakdown and the WoW Token price." },
            { "NEW", "Currencies: your characters' amounts appear in the game's own currency tooltips, and hidden Shadowlands currencies (Reservoir Anima, Redeemed Soul and more) are listed." },
            { "CHANGED", "Reputations: the game's slim scrollbar, and the summary line no longer runs under the buttons." },
        },
    },
    {
        version = "2.4.16",
        important = true,
        lines = {
            { "CHANGED", "Cursor: the trail and sparks update at most 50 times a second and a still pointer costs almost nothing, so the module is much lighter at high frame rates." },
            { "CHANGED", "BRes & Lust: no longer redraws its whole layout ten times a second; it now makes about a tenth of the memory it did." },
            { "CHANGED", "Currency transfer: headers you had collapsed stay collapsed after a transfer, instead of the whole list opening again." },
            { "FIXED", "Run Tracker: its options window no longer opens when a camera turn ends over the panel, or at all in combat." },
            { "FIXED", "Options windows: the close button works in combat." },
            { "FIXED", "PvP triggers no longer cause \"blocked AddAuraSound\" errors; the first refusal now switches it off for good." },
            { "FIXED", "MythicLooter: its key binding and slash commands no longer clash with the KeystoneLoot addon (rebind its key once)." },
        },
    },
    {
        version = "2.4.15",
        important = true,
        lines = {
            { "NEW", "Buff Reminder: Preview fills the bar with sample icons (choose how many) in every state, to set size, spacing and position." },
            { "NEW", "Buff Reminder: Ask for buffs. A group buff you cannot give yourself, missing while its class is in the group, shows an icon; a click asks for it in group chat. Write your own wording if you like." },
            { "NEW", "Buff Reminder: Talents and gear. Pick a talent loadout and an equipment set per spec for the open world, dungeons, raids, delves and PvP; when another is in use, a click switches to it." },
            { "NEW", "Buff Reminder: the food, flask, rune or oil you used last on a spec is offered first; optionally only that one. Low stacks show in red." },
            { "NEW", "Buff Reminder: icon opacity, zoom, border and text size; group counts as \"3 missing\" or \"2/5\"; your own repair threshold." },
            { "CHANGED", "Buff Reminder: group buffs count only the players they help (no Arcane Intellect nagging for warriors), and warlocks choose the demon offered first per content." },
            { "CHANGED", "Options: choice buttons in every module open a dropdown list instead of stepping through one by one." },
            { "CHANGED", "Buff Reminder: its option windows open one at a time beside the main window instead of piling up in the middle." },
            { "FIXED", "MythicLooter no longer clashes with the KeystoneLoot addon: no more template and minimap errors when both are installed, even with the module off. Its saved settings start fresh." },
            { "FIXED", "Buff Reminder: the \"running out means under\" slider now works (it was always 5 minutes), and the pet reminder no longer flashes right after you dismount." },
        },
    },
    {
        version = "2.4.14",
        important = true,
        lines = {
            { "NEW", "Teleports: spiral patterns -- Rings (compact, the new default: everything close to the button), Galaxy, Sunburst, Whirlpool and Fan upward." },
            { "NEW", "Teleports, Reputations and BubbleChat each get a minimap button (click to open, right-click for options), with a checkbox to hide it." },
            { "NEW", "ToyBoxes: an Unsorted box with every toy you have not put in a box yet." },
            { "NEW", "Reputations: Collapse all / Expand all for the expansion groups." },
            { "CHANGED", "Faster and lighter in a fight: boss modules, KickBar, Party Interrupts, Threat Bar, ActionHub, aura triggers, icons and animations all do less work." },
            { "CHANGED", "Teleports: a teleport set to Hidden leaves the screen instead of staying grey. Spiral-only settings show only in the spiral." },
            { "CHANGED", "Minimap buttons say Oxed in their tooltip (Oxed Teleports, Oxed Reputations, ...)." },
            { "CHANGED", "ToyBoxes: the hint says to press Unlock before dragging toys." },
            { "FIXED", "Teleports: rows no longer cover the button when it sits near the edge of the screen; a row with no room opens the other way." },
            { "FIXED", "MythicLooter: its minimap button no longer shows while the module is switched off, and its Show Minimap Button option works." },
            { "FIXED", "Reputations: the character button no longer overlaps the list's top line." },
        },
    },
    {
        version = "2.4.13",
        important = true,
        lines = {
            { "NEW", "BubbleChat module (/oxbubble): chat bubbles with your own font (12 Google Fonts with Cyrillic, plus the game's), size, outline and look -- dark glass, OxedHub stone or text only -- and no bubbles in dungeons, raids, battlegrounds, arenas or delves if you like." },
            { "NEW", "MythicLooter Run Tracker: the enemy forces panel in a key, how much is left before the next boss, what the pull is worth, each mob's share on its nameplate and tooltip, alerts when ready or when a boss is pulled short. Targets are learnt from your timed runs." },
            { "NEW", "MythicLooter Keys tab: your party's keystones inside the loot window, with teleports, Sync and Announce. The floating list stays." },
            { "NEW", "Teleports spiral: every group is its own arm around the button. Edit the arms -- drag their points, Shift-click to add a point, Ctrl-click to remove one -- and drag a teleport onto another arm to move it. Icons per arm, round icons, a round main button, and Simulate +100 to try a big collection." },
            { "NEW", "Teleports: an All teleports list -- search, groups, Shown/Hidden, and Move to another group." },
            { "CHANGED", "KickSync removed: Party Interrupts already does it. Smart Misdirect now works fully on its own. Party Keystones lives on in MythicLooter: /kskeys opens it, /kskey announces." },
            { "CHANGED", "Party Keystones hides in a raid and comes back in a party." },
            { "CHANGED", "MythicLooter: no banner over the items, and no loot filters on the Keys tab." },
            { "CHANGED", "Lighter aura triggers: only the auras that changed are read, not every buff and debuff each time." },
            { "FIXED", "The first screen icon of a session (Anti-Magic Shell and others) no longer stutters." },
            { "FIXED", "The main window's close, ? and What's New buttons no longer show through module windows." },
            { "FIXED", "Performance recorder: the realm name in saved sessions, and memory growth per addon when recording starts in a fight." },
        },
    },
    {
        version = "2.4.12",
        important = true,
        lines = {
            { "NEW", "Reputations module (/oxrep): every reputation, renown and friendship in one list grouped by expansion, with search. Built for alts: open any character's full list, click a faction to see every character's bar for it, and each row shows which alt is furthest along. It also says when a paragon cache is waiting (with an optional sound), and can track the faction you last gained reputation with." },
            { "FIXED", "Party Keystones: keys of party members from other realms now show. They were thrown away before, so a group from the finder usually listed only your own key." },
            { "FIXED", "Party Keystones: your key is sent again a few seconds later when the game refuses an addon message (in a fight inside an instance), instead of being lost." },
            { "CHANGED", "Party Keystones: the Keystones Window and Announce Keystones buttons moved to MythicLooter's options. /ksync keys and /ksync announce still work." },
            { "CHANGED", "MythicLooter: dungeons and raids in one list-and-detail view, in OxedHub's own stone frame." },
            { "CHANGED", "Lighter ActionHub bars: a cooldown ending redraws its node once, not four times, and the global cooldown no longer redraws every node twice a second in a fight." },
            { "CHANGED", "Lighter Bloodlust trigger: far less memory churn while Sated is up. Potion & trinket and Prey hunt triggers also do less work in a fight." },
            { "CHANGED", "Boss Track and Boss Timers: no more short freeze on the first ability of a pull." },
            { "ADDED", "Performance recorder (/oxprofile): the report now shows Lua memory (start, peak, end, how often the game cleaned it up) and how much each addon holds, with growth since recording began." },
        },
    },
    {
        version = "2.4.11",
        important = false,
        lines = {
            { "CHANGED", "Added TOC interface 120105 for WoW Midnight / modern retail support." },
            { "FIXED", "ItemUse trigger: safely resolve item spell IDs using C_Item.GetItemSpell with legacy fallback." },
            { "FIXED", "Shattersight & item tooltips: resolved Lua error on item hover by migrating legacy GetItemInfo and GetItemCount calls to C_Item." },
            { "FIXED", "KickBar: enhanced castbar shield detection and cached spell importance checks to eliminate combat taint." },
        },
    },
    {
        version = "2.4.10",
        important = true,
        lines = {
            { "NEW", "MythicLooter: complete M+, Raid, Delves, and World Bosses loot browser. Filter by spec, slot, and item level, track Great Vault items, save favorites, and receive dungeon drop alerts." },
            { "NEW", "KickSync: cross-addon party interrupt tracker supporting ElvUI, Cell, Grid2, SUF, NDui, and Blizzard frames. Features wasted-kick watchdog and active defensive overlays." },
            { "NEW", "Party Keystones: redesigned keystone list (/kskeys) with clean Blizzard gold levels, class colors, and 1-click dungeon teleport shortcuts (including Kings' Rest)." },
            { "NEW", "SmartMisdirect: standalone 1-click secure macro generator (/smartmd) for Hunter (Misdirection) and Rogue (Tricks of the Trade) prioritizing tanks, focus, or pets." },
            { "CHANGED", "Auto Queue: fully integrated Movable LFG Eye. Drag the queue eye anywhere on screen, adjust scale, test live preview (/eye), and reset position with 1 click." },
            { "CHANGED", "KickBar: full taint-safe execution guards and unified OxedHub stone options panel with red buttons." },
            { "CHANGED", "Unified Design: all module options windows and party tools upgraded to authentic OxedHub stone frames with red action buttons." },
        },
    },
    {
        version = "2.4.7",
        important = true,
        lines = {
            { "FIXED", "Triggers work in player housing again: the neighbourhood and your house count as the open world, so rules with Open World ticked fire there." },
            { "FIXED", "No more stutter the first time a screen icon shows (Anti-Magic Shell and others): icons and fonts are loaded right after login." },
            { "FIXED", "Auto Confirm no longer tries to accept the \"use and bind\" popup, which the game blocks for addons and reported as an error." },
            { "FIXED", "Toy Box: no blocked-action errors when scrolling the toy list or clicking a quick slot in combat." },
            { "FIXED", "Break Time: Show it now no longer errors, and Later no longer resets how long you have been playing." },
        },
    },
    {
        version = "2.4.6",
        important = true,
        lines = {
            { "NEW", "Buff Reminder, much bigger: buffs you put on others (Beacons, Earth Shield, Source of Magic, Blistering Scales, Symbiotic Relationship, Soulstone on a ready check), pet on Passive, wrong demon, wrong form or stance, delve food and mage food." },
            { "NEW", "Buff Reminder: custom buffs by spell ID or name, a list to switch each reminder on or off, layout and glow, where it shows (open world, dungeons, raids, delves, PvP), right-click to hide an icon for a while, and a sound when something goes missing." },
            { "NEW", "Buff Reminder class choices: pick your rogue poisons (two of each with Dragon-Tempered Blades) and the death knight rune each spec should have." },
            { "FIXED", "Bulk Buy now buys with currencies, not only gold, and buys currencies themselves up to their cap." },
            { "NEW", "Attributes: a slider for the on-screen box's background opacity." },
            { "CHANGED", "Lighter in a fight: Boss Track and Boss Alerts rest until an ability comes near, Kick Bar only repaints when its state changes, and the first screen icon of a session no longer stutters." },
        },
    },
    {
        version = "2.4.5",
        important = true,
        lines = {
            { "NEW", "Gold World Quests: a Minimise button turns the window into a round gold coin showing how many gold quests are up. Click it to open the list, drag it to move both." },
            { "CHANGED", "Performance window: the small readout says Recording in green, recording starts and stops only from its top line, and it stays on screen when you open the full window." },
            { "CHANGED", "Lighter again: Buff Reminder checks the group at most every two seconds, Action Hub stops polling toys and remembers what to range-check, and its buttons make no garbage when they change colour." },
            { "FIXED", "Boss Timers no longer stutters on the first bar of a pull: the bars are prepared before the fight." },
        },
    },
    {
        version = "2.4.4",
        important = true,
        lines = {
            { "NEW", "Bulk Buy: Shift-click an item at a vendor to buy any amount, with Stack and Max buttons and the total cost. A big purchase asks once more, and it buys a stack at a time so nothing is lost." },
            { "NEW", "Bonus Roll Guard: a bonus roll needs two clicks, and the first one shows which spec the loot goes to." },
            { "NEW", "Loot Banner: drag the boss loot banner wherever you want it; a blue box shows its place while the options are open." },
            { "FIXED", "Auto Queue no longer clashes with Premade Groups Filter: with it installed, auto sign-up and keep my note leave the job to it, and the blocked-action error is gone." },
            { "CHANGED", "Lighter in a fight: Party Interrupts makes almost no garbage now, Action Hub looks at a node when its cooldown ends instead of every half second, and Bloodlust, Gold World Quests and the boss modules do much less work." },
            { "CHANGED", "Module options: a slider whose label is long gets a line of its own instead of covering the slider." },
        },
    },
    {
        version = "2.4.3",
        important = true,
        lines = {
            { "NEW", "Buff Tracker: a big icon with a timer while a chosen buff is on you, also in a fight. The game draws it itself. Add buffs with the same spell search the triggers use." },
            { "NEW", "Power Infusion trigger (Combat Triggers): one icon on screen while a priest's Power Infusion is on you. No sound: in a fight the game hides your buffs from addons." },
            { "CHANGED", "Currency Transfer: after Transfer Max, OxedHub says in chat what it moved, from whom and to whom." },
            { "CHANGED", "Chat Filter: the ignore list also shows the note you wrote in the game's own ignore window." },
            { "CHANGED", "My Buff (by Spell ID) asks the game one more way whether the buff is on you." },
            { "FIXED", "Opening or closing OxedHub in a fight from the minimap button no longer raises a blocked-action error." },
        },
    },
    {
        version = "2.4.2",
        important = true,
        lines = {
            { "NEW", "Fast Loot: takes all the loot at once, the moment the window opens. Follows the game's auto loot setting and key." },
            { "NEW", "Break Time: a friendly reminder to take a break after a long session, with your own sound. Never in a fight or a boss encounter." },
            { "NEW", "Inviter Info: under every group invite, the inviter's class, race and realm, and whether they are a friend or in your guild." },
            { "NEW", "Purchase Guard: Yes stays locked for a moment on purchases you cannot undo, with a red line saying why." },
            { "NEW", "Quest Item Alert: names the quest an item starts before you delete it, and whether you have done it." },
            { "NEW", "Chat Leave: right-click a channel's name in chat to leave it, no /leave needed." },
            { "NEW", "Loot Banner: trims the boss loot banner: none when you are alone, only good items, or only yours." },
            { "FIXED", "Boss and dungeon modules: the blue drag boxes only show while the module's options are open." },
            { "FIXED", "Module options: a window opened while another is open sits beside it, and the Works together with buttons swap one window for the other instead of stacking them." },
            { "CHANGED", "Boss Timers, Boss Alerts, Boss Track, Boss Health and Enemy Casts moved to the Dungeons & PvP tab." },
        },
    },
    {
        version = "2.4.1",
        important = true,
        lines = {
            { "NEW", "Boss Timers: bars for the boss abilities that are coming, in this season's dungeons and raids. Each ability is recognised, so each can be switched off or given its own sound, text and warning time in the Abilities window. Tank abilities only for tanks, healer abilities only for healers, colours by kind, and a full Look and Colours window." },
            { "NEW", "Boss Alerts: a countdown in the middle of the screen for abilities about to land, a text alert as each one comes close, and the game's own boss warnings, each severity with a sound of its own." },
            { "NEW", "Boss Track: abilities as icons sliding toward a line, and large glowing icons with a countdown as they land." },
            { "NEW", "Boss Health: a health bar for each boss, marked where the fight changes phase." },
            { "NEW", "Trash Timers: cooldowns of dangerous dungeon trash after each pull, shown by Boss Timers, Boss Alerts and Boss Track. An estimate: the game hides which mob is which in a fight." },
            { "NEW", "Enemy Casts: every enemy and boss cast in one list, with who it is aimed at, a mark when it is aimed at you, and grey when it cannot be interrupted." },
            { "NEW", "Party Interrupts: your interrupt's cooldown, and who in your group just interrupted what." },
            { "NEW", "Action Hub: More options for each hub. Show it always, only in combat, hidden in combat or on mouseover, hide it while mounted, blue icons when short of mana, dimmed icons on cooldown, item counts, icon zoom, and the key text and tooltips in combat can be switched off." },
            { "CHANGED", "Auto Gossip: picks the helper option in this season's dungeons (buffs, the cauldron, freeing prisoners) even when the NPC offers others." },
            { "CHANGED", "Module options: the new modules link to each other, so the ones that work together are one click apart." },
        },
    },
    {
        version = "2.4.0",
        important = true,
        lines = {
            { "NEW", "Action Hub: a Modules tab. Put any built-in module on a node: left-click opens its settings, right-click switches it on or off. Modules with quick actions (Gold World Quests: Show or hide) get those as nodes too." },
            { "NEW", "OxedRing: the same Modules tab. Each module offers Settings, On / off, and its own window where it has one (Gold World Quests: Show or hide), as separate slots, since a ring slot cannot tell a left click from a right one." },
            { "CHANGED", "Action Hub and OxedRing: the round tab buttons on the left sit higher and closer together, so every tab fits on the rail." },
            { "FIXED", "Action Hub: the Modules tab no longer shows a raw TAB_MODULE name, and its icon no longer looks like Settings." },
        },
    },
    {
        version = "2.3.99",
        important = true,
        lines = {
            { "FIXED", "ToyBox: a right-click copies the toy's Wowhead link and nothing else. It also used the toy and pinned it, so the toy jumped to the front of the list every time. Shift + right-click now keeps a toy always shown." },
            { "FIXED", "ToyBox can be minimised in a fight: it disappears at once and is put away properly when the fight ends. Opening it in a fight when it was put away before waits for the fight to end, with no blocked-action error." },
            { "CHANGED", "Action Hub settings: the preview keeps every node inside its box. A long aligned row or column is moved to the middle and scaled down to fit; the hubs on screen keep their real size." },
            { "CHANGED", "Action Hub positioning: the blue boxes around each hub are gone, a hub with only empty nodes no longer vanishes when the screen grid is on, and every node says how to move the whole hub (Shift + drag)." },
            { "FIXED", "Cursor: Class colour works on every theme by itself, no other tick needed." },
            { "FIXED", "Flight Timer no longer raises errors on tooltips that belong to other parts of the game, and a route flown for the first time says First time: calculating instead of a meaningless clock." },
            { "FIXED", "Disenchant Insight only scans the auction house when one of its rules is switched on." },
            { "CHANGED", "Debug page: only problems from the version you are running are listed, each with its version; Show older versions brings back the rest. A problem that happens again is marked new again." },
        },
    },
    {
        version = "2.3.98",
        important = true,
        lines = {
            { "FIXED", "Action Hub shows a trinket's or an on-use item's real cooldown. It showed the short lockout every on-use item shares (about 20 s) while the item itself sat on its two minutes." },
            { "FIXED", "Action Hub no longer raises a blocked-action error when you change target in a fight: item range is protected in combat, so item nodes keep their colour until the fight ends. Spells still turn red." },
            { "CHANGED", "Action Hub does far less after a click: only the node you pressed is looked at again, not every node five times over. The half-second check now only touches nodes whose swipe is running." },
            { "CHANGED", "Lighter in a fight: Kick Bar checks twenty times a second instead of every frame, BRes & Lust stops asking about a Sated it already knows, the Experience Bar reads quest ids instead of whole quest entries, and the trinket trigger folds bursts of cooldown events into one look." },
            { "CHANGED", "Screen icons with a countdown update twenty times a second instead of every frame. They look the same." },
            { "ADDED", "Performance (/oxprofile): click Stopped on the small window to start recording, and click it again to stop." },
            { "ADDED", "/oxedhub auratest <spell id> shows what OxedHub can see of a buff right now. In combat the game hides buffs from addons; this shows it." },
        },
    },
    {
        version = "2.3.97",
        important = true,
        lines = {
            { "FIXED", "Action Hub lost its cooldown swipes after a /reload or a portal: every real cooldown was taken for the global cooldown and hidden, because the addon only knew what you had cast since the last reload. Out of a fight it now goes by the length of the cooldown itself, and the swipes stay." },
            { "FIXED", "After any loading screen, Action Hub reads every cooldown again a few times over the next seconds, so one the game hands over late still gets its swipe." },
        },
    },
    {
        version = "2.3.96",
        important = true,
        lines = {
            { "ADDED", "Action Hub tints a node red while your target is out of its range, the way the default bars do. Range Check in a hub's settings turns it off for that hub." },
            { "CHANGED", "Action Hub costs a third of what it did: an item cooldown no longer redraws every node on every cast, a swipe already showing the right cooldown is left alone, a proc only wakes the nodes that show its spell, and the range check runs five times a second instead of twelve." },
            { "FIXED", "Action Hub's range check could raise an error in a fight, where the game keeps the target's state secret." },
            { "CHANGED", "Gold World Quests scans one zone a frame instead of all of them at once, and no longer builds a debug string for every quest: a scan that froze the game for 8 ms is now a few short frames." },
            { "FIXED", "Copy Chat shows its button on Chattynator's windows again. The current Chattynator keeps its windows one level deeper than before, and a window on its everything tab was not recognised at all." },
            { "CHANGED", "Mail no longer covers the mailbox with explanations when the mouse passes over its buttons. Explain the buttons, in the module's Options, brings them back." },
            { "CHANGED", "Action Hub is now five files instead of one of ten thousand lines: the hub data, what a node shows, the hubs on screen, the settings tab and the slot picker. Nothing changes in the game; the performance report names the hubs on screen and the settings separately." },
        },
    },
    {
        version = "2.3.95",
        important = true,
        lines = {
            { "CHANGED", "Chat Filter upgraded to full Global Ignore Suite: integrated LFG leader red highlighting, ignore notes in group tooltips, and right-click ignore in Group Finder." },
            { "ADDED", "Blizzard 50-slot native ignore synchronization: top 50 ignores are synced into WoW's engine list to block server-level whispers, duel requests, and matchmaking." },
            { "ADDED", "Manager UX: Live Search bar over ignores, one-click 'Add Target' button, Prune (90d+) cleanup button, and interactive Live Filter Tester in the manager (/oxfilter)." },
            { "ADDED", "Auto-decline guild invites and trade requests from ignored players, plus new link-joke (Thunderfury, Dirge, Anal) and political spam presets." },
            { "ADDED", "Flight Timer puts the price and the flying time in the tooltip of every destination on the flight master's map, before you pick one." },
            { "FIXED", "Flight Timer raised an error when picking its landing sound." },
            { "CHANGED", "Markers: the world flares are brighter and fill their buttons, and the bars have more room around them, so they still read with the background turned off." },
        },
    },
    {
        version = "2.3.94",
        important = true,
        lines = {
            { "ADDED", "Experience Bar module (Modules, Character & UI): a modern, customizable XP progression bar with completed quest XP overlays, rested bonus tracking, leveling rate (XP/hour), and session statistics. Type /oxexp." },
        },
    },
    {
        version = "2.3.93",
        important = true,
        lines = {
            { "ADDED", "Currency Transfer module (Modules, Character & UI): quickly transfer account-wide currencies, switch between personal and account currencies as default, and right-click to toggle quick transfer on specific currencies." },
        },
    },
    {
        version = "2.3.92",
        lines = {
            { "FIXED", "BRes & Lust Tracker switched itself on for everybody in 2.3.91. Like every other module it now ships off, and switching it on is yours to do on the Modules page." },
        },
    },
    {
        version = "2.3.91",
        important = true,
        lines = {
            { "ADDED", "BRes & Lust Tracker module (Modules, Combat): battle resurrection charges and the Sated debuff on screen, with the time left, a sound when lust goes out, and a choice of compact or full icons, side by side or stacked." },
            { "ADDED", "Gold World Quests module (Modules, Quests & Travel): the world quests that pay gold in Midnight, the special assignments and what unlocks them, and the weekly caches each of your characters has taken. It can lay out a TomTom route that moves on by itself. Type /gwq." },
            { "CHANGED", "BRes & Lust Tracker picks its sound through the addon's own sound picker: the search box, the categories, your favourites, your own sounds, a play button on every line and a Use None button." },
            { "ADDED", "A BRes & Lust category in the sound picker, with Bloodlust and five horns, sitting under Favourites and your own sounds." },
            { "FIXED", "The play buttons preview any sound from the catalogue straight away, and picking one updates the name in the settings window as it plays." },
        },
    },
    {
        version = "2.3.90",
        important = true,
        lines = {
            { "CHANGED", "OxedHub makes far less memory garbage in a fight, which means fewer pauses when the game clears it. Buff Reminder dropped from 33 KB to almost nothing per refresh, and the aura scan, the trigger rules, Bloodlust, My Buff, Kick Bar and Action Hub each lost most of theirs." },
            { "FIXED", "Threat Bar made a new bar for every nameplate that appeared and never reused it, so a long session piled up hundreds of them. The bars are handed out again now." },
            { "ADDED", "Performance report (/oxprofile): every lag now shows the seconds before and after it, with the frame rate, the worst frame, OxedHub's share and the memory, so you can see whether it was building up." },
            { "ADDED", "Performance report: lags less than two seconds apart are counted as one stutter, with its length, its worst frame and the cause most of it shares." },
            { "CHANGED", "Action Hub redraws only the item buttons when an item cooldown changes, and Prey Hunt stays quiet inside dungeons." },
        },
    },
    {
        version = "2.3.89",
        important = true,
        lines = {
            { "FIXED", "Threat Bar and Kick Bar show up again for players who use Platynator or another nameplate addon. Both now sit beside the health bar that is really on screen, and a tick box under Threat Bar's options turns that off." },
            { "FIXED", "Threat Bar no longer raised an error in a fight: the aura icons on a nameplate are the game's own and may not be touched by an addon, and the search for the health bar was touching them." },
            { "FIXED", "Auto Queue rang the ready check sound at login. It asks the game whether a group is really waiting instead of trusting the window, which reports itself open with nothing behind it." },
            { "ADDED", "Threat Bar: /oxthreat why prints, in a fight, every check the bar makes and which one is hiding it." },
            { "CHANGED", "Auto Queue's card no longer promises to enter the dungeon for you. Blizzard refuses that click to every addon; the module rings and writes in chat, and the Enter is yours." },
        },
    },
    {
        version = "2.3.88",
        important = true,
        lines = {
            { "ADDED", "Cursor: Pick trail colour now works on every theme, not only Custom. Fire in green still runs from a bright head to a dark tail, each theme remembers its own colour, and Reset this theme puts the original back." },
            { "ADDED", "Cursor: Rainbow runs through any theme, and a new Own colour for the trail tick box switches between your colour and the theme's." },
            { "FIXED", "Cursor: the straight, blurry sticks that appeared beside the trail on a fast flick with the density turned up. Sparks the frame could not fit are dropped instead of being laid in a line off the path." },
            { "FIXED", "Markers: the bars can be dragged anywhere again, the countdown no longer resets itself to zero, and the panel's transparency is yours to set. World flares go out through /wm and /cwm, which the game does allow." },
            { "CHANGED", "Chat Filter, Action Hub and the aura triggers read far less in a fight, and each handles the values the game now keeps secret without an error." },
        },
    },
    {
        version = "2.3.87",
        important = true,
        lines = {
            { "ADDED", "Flight Timer module (Modules, Quests & Travel): a bar with the time left on a flight path. It times each route the first time you fly it, remembers it, and can play a sound shortly before you land. Type /oxflight." },
            { "ADDED", "Instances module (Modules, Dungeons & PvP): how many instances you have entered this hour, how long until the next one is free, and a log of your runs with the time, the gold and the loot each one gave. Type /oxinst." },
            { "ADDED", "PvP Progress module (Modules, Dungeons & PvP): honour and conquest with the cap, your Great Vault progress, your rating in every bracket, and what this session has earned. Type /oxpvp." },
            { "ADDED", "Right-click the minimap icon for the module windows: the run log and the PvP panel open from there, with no slash command to remember." },
            { "CHANGED", "The Modules page has fewer, clearer tabs: Combat, Dungeons & PvP, Quests & Travel, Bags & Mail, Character & UI and Chat. General is gone, and nothing lands in it by accident any more." },
        },
    },
    {
        version = "2.3.86",
        important = true,
        lines = {
            { "ADDED", "Mail module (Modules, Inventory): a bar under the mailbox. Collect All takes the coins and the attachments one letter at a time and stops when your bags fill, Gold only leaves the attachments where they are, and the line above counts the letters, the gold and anything about to expire." },
            { "ADDED", "Mail: tick the letters to send them back, tidy away read letters that hold nothing, forward one to somebody else, attach from a searchable list of your bags, and keep an address book of the names you write to, with the last few a click away. Type /oxmail." },
            { "ADDED", "Markers module (Modules, Combat): the eight raid marks for your target, the eight world flares, and ready check, role check and a pull timer, on three bars you can drag where you like. Type /oxmark." },
            { "ADDED", "Threat Bar module (Modules, Combat): a bar under every enemy nameplate showing how close your threat is to whoever is holding it, with a glow around the plate as you close in and the name of the one holding it underneath. Type /oxthreat." },
            { "ADDED", "Threat Bar keeps working in a fight, where the game hides the exact threat from addons: the colours, the flash and the glow are drawn without ever reading the number. Only the printed percentage goes quiet." },
            { "ADDED", "Modules page: the cards scroll with the wheel and a bar, the title and the category tabs stay where they are, and a new dropdown under the search sorts them by name, newest, or switched on first." },
            { "CHANGED", "Auto Queue plays a sound and says so when your group is ready. Pressing Enter stays yours: the game refuses that click to addons, and every attempt only filled the error window." },
        },
    },
    {
        version = "2.3.83",
        important = true,
        lines = {
            { "FIXED", "The one lag spike OxedHub was still causing itself: on a raid pull the game sends twenty and more proc glow events in a single frame, and Action Hub redrew every node for each one. Frames of 29 ms, three quarters of them OxedHub, are now one redraw a frame." },
            { "CHANGED", "Action Hub asks the game far less: a cooldown change no longer re-checks every node's proc glow, and the greying of unusable icons happens at most ten times a second instead of on every event." },
            { "CHANGED", "Rules remember each spell's name instead of asking the game for it again on every cast, for every rule. That alone was 17 KB of memory per spell you cast." },
            { "CHANGED", "Buff Reminder finds your food buff by name in one read rather than walking all forty buffs, and the aura scan reuses its table instead of making a new one on every aura change." },
            { "CHANGED", "Shattersight only copies your bags when you actually have Enchanting; without it there is nothing to disenchant, and the copy cost 150 KB every time your bags changed." },
            { "FIXED", "Auto Gossip raised an error when the game kept an NPC's identity secret." },
        },
    },
    {
        version = "2.3.82",
        lines = {
            { "FIXED", "Attributes: the stats box on screen no longer raises an error in combat, where the game hides stat values. It keeps the last figures until they can be read again." },
            { "FIXED", "Cursor: the pointer drawn while the right button turns the camera is the size of the game's own pointer again, instead of a much bigger hand." },
            { "ADDED", "Cursor: untick Show the pointer while turning the camera and everything hides while you turn it, as it does without the module. /oxcursor prints the pointer's size figures." },
        },
    },
    {
        version = "2.3.81",
        important = true,
        lines = {
            { "ADDED", "Cursor: every theme is drawn in layers now. Frost drops turning snowflakes, Arcane opens runic rings, Lightning cracks real forked bolts, Nature sheds leaves that turn to autumn, Void hangs dark smoke and Holy lifts golden light." },
            { "ADDED", "Cursor: five new themes. Fel burns green, Blood falls in heavy drops, Bubbles rise and pop, Fairy leaves a glittering dust, and Windows 95 brings back the old pointer trails." },
            { "ADDED", "Cursor: a wider options window with a tab for every theme. Each theme keeps its own glow, shadow and trail, and Reset this theme puts one back as it was." },
            { "ADDED", "Cursor: choose how the pointer looks while the right button steers (arrow, ghost or glow), set the game's own pointer size, and how far the mouse moves before the camera turns. Both game settings go back as they were when you pick Game or switch the module off." },
            { "CHANGED", "Module windows use the modern frame of the Pick Sound window, and the Modules page has a soft gold line under its tabs." },
            { "ADDED", "Performance report (/oxprofile): every lag spike now says why it happened: OxedHub, another addon by name, a memory cleanup, a busy scene or the game itself. It lists the busiest addons, the events of that frame, each addon's average cost, and which parts of OxedHub make the most garbage." },
            { "FIXED", "Action Hub does far less work on every pass: nothing is redrawn that did not change, and hidden hubs are skipped." },
            { "FIXED", "Cursor: sparks no longer shoot across the screen as long streaks after a fast flick of the mouse." },
        },
    },
    {
        version = "2.3.80",
        important = true,
        lines = {
            { "ADDED", "Cursor module (Modules, Interface): a glow around your hand and a trail of sparks behind the pointer, so it is never lost in a fight. Choose whether the glow sits on the hand or the tip, pick its colour, and nudge it into place." },
            { "ADDED", "Cursor themes: Fire burns and smokes even while the mouse rests, Meteor lays a white-hot tail along the exact path and sheds falling debris, and Frost, Arcane, Lightning, Nature, Shadow and Holy each move their own way. Custom follows your class colour, your own colour or a rainbow." },
            { "ADDED", "Cursor: rest the mouse and the sparks spiral around the pointer instead of trailing behind it, and the wait before they start is yours to set. A ring spreads from every click, shaking the mouse flares the glow up to find it, and the pointer stays drawn where it froze while the right button steers." },
            { "ADDED", "Attributes: show your stats on screen. Drag the box anywhere, right-click it to tick the stats it shows, and set each target from the same place while the numbers move. Lock it, scale it, or show it only in combat. Type /oxstats." },
            { "FIXED", "Copy Chat no longer searches every frame in the game when it looks for a Chattynator window, which froze the game for several seconds." },
            { "FIXED", "Action Hub redraws its cooldowns once a frame rather than once per event, and potion rules no longer scan your bags on every cast." },
        },
    },
    {
        version = "2.3.79",
        lines = {
            { "ADDED", "Search on the Modules page: type in the box at the top and the cards narrow as you go. It looks at names, descriptions and hidden keywords, so \"repair\" finds Auto Vendor and \"interrupt\" finds KickBar." },
            { "ADDED", "Favourite modules: click the star on a card. Favourites come first on every tab, and get a Favorites tab of their own." },
        },
    },
    {
        version = "2.3.78",
        important = true,
        lines = {
            { "ADDED", "Teleports module (Modules, Travel & Tools): a button your teleports fly out of -- hearthstones, your class's own teleports, the portals you open for the group, teleport toys, what is in your bags and the cloak or ring you are wearing. It finds them itself: a spell only when you know it, a toy only when you own it, an item only while you carry it." },
            { "ADDED", "Teleports: each group flies out its own way -- right, left, up or down -- and groups sent the same way stack behind each other. Left-click an icon to travel, right-click to put it away. Type /tp." },
            { "ADDED", "Attributes: stat targets. Set a target per secondary for the specialisation you are playing, and the bar shows how far along you are and how much more rating it would take, with diminishing returns already counted. Without a target the bars compare your secondaries with each other." },
            { "ADDED", "The window now dresses up for the holiday running in the game, with a line at the foot naming it and its dates -- click it for the calendar, or the scroll beside it for the Wowhead guide. Switch it off in Settings, Ring and Display." },
            { "FIXED", "Attributes: the new bars sat on the line underneath them." },
        },
    },
    {
        version = "2.3.77",
        important = true,
        lines = {
            { "ADDED", "Auto Queue module (Modules, General): answers Dungeon Finder role checks and accepts \"Your group is ready\" for you, confirms Group Finder sign-ups with your roles, and signs you up when you double-click a listing. Hold Shift while signing up to write a note." },
            { "ADDED", "Auto Queue: a role picker above the Group Finder to queue as several roles or one your spec is not, saved per character. Groups that declined you show red, delisted or full ones orange, and you may apply again. Listing tooltips show how old a group is, and your sign-up note is kept. Type /aq for the status." },
            { "ADDED", "Auto Vendor: Export and Import buttons for the sell list -- share it with a friend or copy it to another account. Import adds to your list and keeps the higher quality limit." },
        },
    },
    {
        version = "2.3.76",
        important = true,
        lines = {
            { "ADDED", "Buff Reminder 1.2: a missing food, flask, rune or weapon oil shows every matching item in your bags as its own icon, with its count and stat -- click one to use it. Oil is offered per hand. Missing pets show each pet you can call plus Revive Pet; healthstones, low durability and, on a ready check, Soulwell and Refreshment Table are covered too." },
            { "ADDED", "Buff Reminder: choose the icon size with a slider, and show names under the icons." },
            { "ADDED", "Auto Quest: when a quest offers a choice, the reward worth the most gold gets a coin, and rewards above your item level get a green +N ilvl arrow." },
            { "ADDED", "Auto Vendor: bind a key (Key Bindings, Oxed Hub) and press it over any item to add it to the sell list, or take it off." },
            { "ADDED", "A What's New button at the top right of the Oxed Hub window opens these notes for every version." },
            { "CHANGED", "Copy Chat works with Chattynator: the button sits on its windows and opens its copy window." },
            { "FIXED", "Auto Vendor sold a better copy of an item on your list (an epic when you added the blue). The list now sells only at the quality you added, or lower." },
            { "FIXED", "Buff Reminder showed food as missing with Well Fed up, and a runeforge as missing on some weapons." },
            { "FIXED", "The \"protected function AddAuraSound\" error after each update. OxedHub no longer tries a call the game refuses." },
        },
    },
    {
        version = "2.3.75",
        important = true,
        lines = {
            { "ADDED", "Buff Reminder module (Modules, Combat): a row of icons for what is missing -- the group buff your class gives, your own poisons, shields, imbues, forms and runeforge, your pet, and food, flask, rune and weapon oil in instances. Click an icon to cast it or use the item." },
            { "ADDED", "Buff Reminder counts nearby group members missing your buff (names in the tooltip), warns about buffs with under five minutes left, finds flasks and runes in your bags on its own, and shows everything for 30 seconds on a ready check." },
            { "ADDED", "The bar hides in combat and never guesses from hidden combat data. Shift+drag an icon to move it." },
        },
    },
    {
        version = "2.3.74",
        lines = {
            { "ADDED", "Performance recordings are kept through /reload and logout -- the last ten -- so a lag can be looked at, and a report copied, later. Step through them with the button at the top right of the Performance window." },
            { "CHANGED", "The small performance monitor now sits below your bags and other windows instead of covering them, and its recording light is a clean dot inside the ring." },
        },
    },
    {
        version = "2.3.73",
        lines = {
            { "FIXED", "Two errors from 2.3.72: KickBar threw one every time you took a target that was not casting, and the performance monitor threw one while naming a timer during combat." },
        },
    },
    {
        version = "2.3.72",
        important = true,
        lines = {
            { "ADDED", "Performance monitor: how long every part of OxedHub takes and what ran during each lag spike, with a small on-screen readout. Ctrl+click the minimap button, or type /oxprofile." },
            { "ADDED", "Attributes: diminishing returns on each secondary stat (asked of the game, so it follows every patch), a snapshot to compare before and after a gear change, global cooldown, effective health, live skyriding speed and your weakest gear slot." },
            { "FIXED", "A short hitch when casting spells, caused by the toy usage counter. KickBar and Attributes no longer run every frame when they have nothing to show." },
        },
    },
    {
        version = "2.3.71",
        important = true,
        lines = {
            { "FIXED", "Spell Cast Success rules for a spell that leaves a buff -- a defensive cooldown, for example -- no longer play their sound again on every other spell you cast while that buff is up." },
        },
    },
    {
        version = "2.3.70",
        important = true,
        lines = {
            { "ADDED", "Auto Quest (accepts and hands in quests when you talk to NPCs) and Auto Gossip (picks an NPC's only menu option), both off until you switch them on. Copy Chat's button can now be moved." },
            { "FIXED", "KickBar no longer shows on casts that cannot be interrupted, and finds warlock pet interrupts. Holding Shift to skip a module is now a switch in its Options, off by default." },
        },
    },
    {
        version = "2.3.69",
        important = true,
        lines = {
            { "CHANGED", "Modules (Beta) are now off until you switch them on. Any module you had not turned on yourself was switched off once -- open Modules to turn back on the ones you use." },
            { "ADDED",   "Chat Filter (an unlimited ignore list, word filters and spam blocking), Missing Gems, a sell list and a Yes / No check for Auto Vendor and Auto Banker, and Auto Confirm to choose which game popups to skip." },
        },
    },
    {
        version = "2.3.67",
        important = true,
        lines = {
            { "ADDED",   "Three more Modules (Beta): Attributes, an Attributes tab on your character window with live movement speed and the stats the sheet leaves out. Auto Banker, which puts your reagents away and restocks whatever you already keep in the bank. Copy Chat, which opens any chat window as text you can copy -- set a key for it under Key Bindings, OxedHub." },
            { "FIXED",   "Repeating sounds: Bloodlust no longer replays itself when the game hides aura data mid-fight, and a channelled spell counts as one cast instead of one per tick." },
        },
    },
    {
        version = "2.3.66",
        important = true,
        lines = {
            { "ADDED",   "Modules (Beta): a new page of small tools built into OxedHub, sorted into categories and switched on and off from their cards. We're testing it live, so tell us what you think." },
            { "ADDED",   "KickBar: a kick alert on the enemy nameplate when your interrupt is ready. It now greys out while the interrupt is on cooldown, even in combat." },
            { "ADDED",   "Auto Vendor: sells your junk and repairs your gear whenever you open a vendor, using guild funds first if you want. Hold Shift to skip a visit." },
            { "ADDED",   "Auto Delete: types the confirmation word for you when you destroy an item. You still press Accept yourself." },
            { "CHANGED", "About has moved to the ? button next to the close button." },
        },
    },
    {
        version = "2.3.65",
        lines = {
            { "ADDED",   "Sort toys by how often you use them: a new option in ToyBoxes > Settings that puts the ones you actually reach for at the front." },
            { "ADDED",   "Wish List: a box holding every toy you have not collected yet, to browse and hunt down. Switch it off in the same settings if you would rather not see it." },
            { "CHANGED", "Toy use is counted from the toy going off, so it counts wherever you used it from -- the grid, the dock, a quick slot, a macro or a keybind." },
        },
    },
    {
        version = "2.3.64",
        lines = {
            { "FIXED",   "A huge pile of blocked-action errors in the log: the enemy buff watcher kept asking the client to register a sound it will not allow, once per spell per unit, on every arena and target change. It now asks once and remembers the answer." },
            { "FIXED",   "Minimising the toy dock during combat did nothing and logged an error. It now minimises the moment combat ends, and says so." },
            { "CHANGED", "What's New shows both packs, and the front page carries the Gaming Pack link." },
        },
    },
    {
        version = "2.3.63",
        important = true,
        lines = {
            { "ADDED",   "OxedHub Gaming Pack is out: a second pack of sounds and animations to sit alongside the Meme Pack. Both are on the front page, click either logo for its CurseForge link." },
            { "ADDED",   "An animation can now run for as long as the buff lasts instead of playing once -- tick Repeat while buff is up beside the animation." },
            { "CHANGED", "A buff that keeps refreshing itself plays continuously, and the animation clears the instant the buff drops." },
            { "CHANGED", "The front page now lists what actually changed in the latest releases, rather than features from long ago." },
        },
    },
    {
        version = "2.3.60",
        lines = {
            { "ADDED",   "Repeat while buff is up: an aura trigger can keep its animation running for as long as the buff lasts, and it disappears the moment the buff does." },
            { "CHANGED", "A buff refreshing itself no longer restarts the animation, so something you keep topped up plays continuously." },
            { "CHANGED", "Trinket Used is now Trinket Used (on-use), and a trinket that fires on its own says so: the game reports nothing an addon can react to." },
        },
    },
    {
        version = "2.3.59",
        lines = {
            { "ADDED",   "Potion and Trinket triggers: react when you drink a potion or one of your trinkets goes off, and pick exactly which ones count." },
            { "ADDED",   "Every picked item gets its own sound and animation -- click an item and the Actions section edits that one." },
            { "CHANGED", "Picked items are highlighted and refresh live, and a trinket you take off is dropped from the rule." },
            { "FIXED",   "Macros on an action hub never showed their cooldown." },
        },
    },
    {
        version = "2.3.58",
        lines = {
            { "ADDED",   "Restrict a trigger to specific specialisations, so a rule set up for healing stays quiet on your damage spec." },
            { "ADDED",   "Specialisations are listed by their real names -- Blood, Frost, Unholy -- because two of them can share a role but need different rules." },
            { "CHANGED", "The Zones & Groups tab is now Conditions: zone, group size and specialisation all live there." },
            { "FIXED",   "The Sound priority field stayed on screen over the Conditions and Tips tabs." },
        },
    },
    {
        version = "2.3.57",
        lines = {
            { "FIXED",   "Freezes and stutter, most noticeably while typing in the trigger search: the font resizer was walking every row's whole frame tree on every keystroke, usually to set each font to the size it already was." },
            { "FIXED",   "Action hub settings were rebuilt from scratch on every single lookup, a hundred and twenty times over across the addon." },
            { "ADDED",   "Undo for a deleted trigger: its row stays as a greyed placeholder until you reload." },
            { "ADDED",   "Control what happens when several triggers fire at once -- skip duplicates, let the more important rule win, or fade the previous sound." },
            { "CHANGED", "A refused aura sound is remembered, so it stops logging the same blocked call on every login. Settings has a button to test it again." },
        },
    },
    {
        version = "2.3.56",
        important = true,
        lines = {
            { "FIXED",   "The random toy and random hearthstone buttons did nothing for anyone who casts on key release." },
            { "FIXED",   "Toy boxes opened full of question marks; icons are now remembered and appear from the first frame." },
            { "ADDED",   "Closing a toy box locks it again, and a warning shows while unlocked, so toys never quietly stop working." },
            { "ADDED",   "Trigger search now matches what a rule does -- its sound, animation, toy, chat text, zones and more." },
            { "ADDED",   "Spell Cast Start: react the moment a cast begins instead of when it lands." },
            { "ADDED",   "An info icon beside the event picker explains the selected event in depth." },
            { "ADDED",   "Zones tab is now Zones & Groups: restrict a trigger to solo, party or raid." },
            { "ADDED",   "Trigger history: a Log column showing what fired today, and a full activity page." },
            { "ADDED",   "Optional backup before an import merges into a profile, with one-click restore." },
            { "CHANGED", "Faster and lighter: saved data is a quarter of its old size and login parses far less." },
        },
    },
    {
        version = "2.3.46",
        lines = {
            { "ADDED",   "Preview button in the trigger list: every animation on screen at once, labelled with the rule and what makes it fire." },
            { "ADDED",   "Drag a tile to place that animation, with an optional screen grid and snapping." },
            { "ADDED",   "Change a tile's sound or animation without leaving the preview, or right-click to play it." },
            { "FIXED",   "The animation preview in the picker vanished a moment after you hovered a row." },
        },
    },
    {
        version = "2.3.45",
        lines = {
            { "ADDED",   "The trigger list flags two rules that reuse one sound, on the rule and on its category heading." },
            { "ADDED",   "Right-click a trigger for open, enable, duplicate, copy to another profile, share and delete." },
            { "ADDED",   "A sound warning can be ignored per rule, from that same right-click menu." },
        },
    },
    {
        version = "2.3.44",
        lines = {
            { "ADDED",   "Move Mode unlocks several action hubs at once, so each hub's nodes can be dragged on their own." },
            { "FIXED",   "Only the active hub reacted to a node drag -- a second bar could just be shoved around whole." },
        },
    },
    {
        version = "2.3.43",
        lines = {
            { "FIXED",   "Reordering toy boxes threw away the previous arrangement, sending another box back to its old spot." },
            { "ADDED",   "A green line shows where a dragged toy box will land before you let go." },
        },
    },
    {
        version = "2.3.42",
        lines = {
            { "ADDED",   "Triggers are grouped by category, and a group folds away with a click." },
            { "ADDED",   "New rules are named after their event instead of \"New Trigger\"." },
            { "ADDED",   "A rule with no actions is dimmed and marked, so dead experiments stand out." },
            { "FIXED",   "Trigger repairs on load had never run -- rules could share one set of conditions." },
            { "CHANGED", "The zone column stays blank unless a rule is actually restricted." },
        },
    },
    {
        version = "2.3.41",
        lines = {
            { "ADDED",   "Macro Helper in both macro editors: templates, conditions and commands, inserted at the cursor." },
            { "ADDED",   "Templates use your own class ability -- Counterspell for a mage, Pummel for a warrior." },
            { "FIXED",   "The macro editor would not scroll up." },
            { "FIXED",   "Long macros drew their text twice, offset." },
            { "FIXED",   "Self Aura flooded the error log with blocked calls." },
        },
    },
    {
        version = "2.3.39",
        lines = {
            { "ADDED",   "Thirty-five toy categories with descriptions, filled from the toys you own." },
            { "ADDED",   "A My Mixes section in ToyBoxes, in the panel and the floating dock." },
            { "ADDED",   "Hide button on a box, and Copy on each Debug entry alongside Copy All." },
            { "FIXED",   "Clicking a toy in the ToyBoxes grid did nothing at all." },
            { "FIXED",   "Shipped categories could not be dragged to reorder them." },
            { "FIXED",   "The Debug tab stayed empty while BugSack showed the same errors." },
            { "CHANGED", "Locked uses a tile, unlocked moves it -- in both the panel and the dock." },
            { "CHANGED", "The Debug list marks what appeared since your last visit." },
        },
    },
    {
        version = "2.3.38",
        lines = {
            { "ADDED",   "This window: release notes shown once per update. Reopen any time with /oxedhub whatsnew." },
            { "ADDED",   "Debug tab in Settings: every OxedHub error and blocked call, with the trigger that caused it." },
            { "ADDED",   "Toy categories: eight ready-made boxes filled from the toys you own." },
            { "ADDED",   "Toy boxes can be hidden instead of deleted, and brought back from the Hidden button." },
            { "FIXED",   "An animation could leave its last frame stuck on screen until you reloaded." },
            { "FIXED",   "PvP Kill and Multi-Kill fired on raid and dungeon trash." },
            { "FIXED",   "Self Aura sounds were blocked by the client and never registered." },
            { "FIXED",   "PvP alerts (Enemy Buff, Self CC, Healer CC, Trinket, Consumable) never fired." },
            { "CHANGED", "PvP triggers now default to battlegrounds instead of every zone." },
        },
    },
}

-- ── State ────────────────────────────────────────────────────────────────────

local function Store()
    if type(OxedHubDB) ~= "table" then return nil end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    return OxedHubDB.globalSettings
end

local function CurrentVersion()
    return (OxedHub.CONFIG and OxedHub.CONFIG.VERSION) or "0.0.0"
end

-- "2.3.34" -> 2003034, so versions compare as numbers instead of strings.
-- String comparison would put "2.3.9" after "2.3.34".
local function VersionValue(version)
    local major, minor, patch = tostring(version or ""):match("^(%d+)%.(%d+)%.(%d+)$")
    if not major then return 0 end
    return (tonumber(major) * 1000000) + (tonumber(minor) * 1000) + tonumber(patch)
end

local function VersionParts(version)
    local major, minor, patch = tostring(version or ""):match("^(%d+)%.(%d+)%.(%d+)$")
    if not major then return nil end
    return tonumber(major), tonumber(minor), tonumber(patch)
end

-- Opening on every release is noise: most are a fix or two. The window waits
-- until this many patch versions have gone by, so it appears with something
-- worth reading rather than interrupting after each small update.
local PATCH_GAP = 5

function WhatsNew:ShouldShow()
    local db = Store()
    if not db or db.whatsNewDisabled then return false end

    -- A new player gets the setup wizard at first login instead; the whole
    -- history of releases would mean nothing to them. Counted as read, so
    -- the next window is the next real release.
    if db.wizardNewPlayer and OxedHub.Sections and not OxedHub.Sections:HasChosen() then
        self:MarkSeen()
        return false
    end

    local current = CurrentVersion()
    if VersionValue(current) <= VersionValue(db.whatsNewSeenVersion) then
        return false
    end

    -- Nothing seen yet: a fresh install gets it once.
    local seenMajor, seenMinor, seenPatch = VersionParts(db.whatsNewSeenVersion)
    if not seenMajor then return true end

    local major, minor, patch = VersionParts(current)
    if not major then return true end

    -- A new major or minor is a real release, not a patch, and is shown
    -- regardless of how recently the player last read the notes.
    if major ~= seenMajor or minor ~= seenMinor then return true end

    if (patch - seenPatch) >= PATCH_GAP then return true end

    -- An entry can ask to be shown anyway, for the occasional patch that
    -- changes something the player has to know about.
    for _, release in ipairs(self.RELEASES) do
        if release.important
            and VersionValue(release.version) > VersionValue(db.whatsNewSeenVersion) then
            return true
        end
    end

    return false
end

function WhatsNew:MarkSeen()
    local db = Store()
    if db then db.whatsNewSeenVersion = CurrentVersion() end
end

-- Everything newer than the last version the player saw. Opened by hand it
-- returns the full history instead, since nothing is "new" at that point.
function WhatsNew:GetReleasesToShow(all)
    local db = Store()
    local since = VersionValue(db and db.whatsNewSeenVersion)
    local out = {}

    for _, release in ipairs(self.RELEASES) do
        if all or VersionValue(release.version) > since then
            table.insert(out, release)
        end
    end

    -- A fresh install has no seen version, so nothing would be filtered and the
    -- newest release still shows. An empty result only happens when opened by
    -- hand with no releases listed at all.
    if #out == 0 and self.RELEASES[1] then
        table.insert(out, self.RELEASES[1])
    end
    return out
end

-- ── Window ───────────────────────────────────────────────────────────────────

local LOGO_TEXTURE = "Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\128.png"
local MEMEPACK_TEXTURE = "Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\OxedHubMemePack.png"
local MEMEPACK_URL = "https://www.curseforge.com/wow/addons/oxed-hub-meme-pack"

-- Both packs, in the order they came out. Described in a table because the
-- panel below is now built twice, and two hand-written copies of it is how the
-- second one ends up with the first one's link.
local PACKS = {
    {
        key = "meme",
        title = "Oxed Hub Meme Pack",
        texture = MEMEPACK_TEXTURE,
        url = MEMEPACK_URL,
        button = "Get the Meme Pack",
        body = "Updated 2-3 times a week with new animations and sounds. "
            .. "Install it alongside Oxed Hub and everything new shows up in your pickers automatically.",
    },
    {
        key = "gaming",
        title = "Oxed Hub Gaming Pack",
        texture = "Interface\\AddOns\\OxedHub\\Media\\Textures\\logo\\OxedHubGamingPack.png",
        url = "https://www.curseforge.com/wow/addons/oxedhub-gaming-pack",
        button = "Get the Gaming Pack",
        body = "Sounds and animations from the games everyone knows. "
            .. "A separate pack, installed the same way, and it fills the same pickers.",
    },
}

-- A thin gold rule, used to separate the header and the footer from the notes.
local function AddDivider(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(2)
    line:SetColorTexture(1, 0.82, 0, 0.18)
    return line
end

local function BuildWindow()
    local L = OxedHub.L
    local f = CreateFrame("Frame", "OxedHubWhatsNewFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(640, 600)
    f:SetPoint("CENTER")
    -- Above the main window, whose parts reach level 500 in DIALOG: it now
    -- opens from the main window's What's New button and must not sit behind it.
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(300)
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "OxedHubWhatsNewFrame")

    if f.TitleText then f.TitleText:SetText("Oxed Hub") end

    -- Same parchment the Toys and Settings tabs use, so this reads as part of
    -- the addon rather than as a stray Blizzard dialog.
    if OxedHub.UI and OxedHub.UI.ApplyToysBackground then
        OxedHub.UI.ApplyToysBackground(f, 0.95)
    end

    -- ── Header ───────────────────────────────────────────────────────────
    -- Centred stack: logo, title, version. The whole header reads as one block
    -- rather than as a badge with text stuck to its side.
    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(76, 76)
    logo:SetPoint("TOP", f, "TOP", 0, -30)
    logo:SetTexture(LOGO_TEXTURE)

    -- The packs flanking the addon's own mark.
    --
    -- There are three things a player can install now, and the header showed
    -- one of them. Small, and to the sides, so the heading below still reads
    -- as the title of the window rather than competing with them.
    local packMarks = { PACKS[1], PACKS[2] }
    for index, pack in ipairs(packMarks) do
        local mark = f:CreateTexture(nil, "ARTWORK")
        mark:SetSize(62, 62)
        if index == 1 then
            mark:SetPoint("RIGHT", logo, "LEFT", -10, 0)
        else
            mark:SetPoint("LEFT", logo, "RIGHT", 10, 0)
        end
        mark:SetTexture(pack.texture)
    end

    local heading = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    heading:SetPoint("TOP", logo, "BOTTOM", 0, -6)
    heading:SetText("What's New")
    heading:SetTextColor(1, 0.82, 0, 1)

    local subheading = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    subheading:SetPoint("TOP", heading, "BOTTOM", 0, -3)
    f.subheading = subheading

    -- The countdown to the packs, in the free space left of the logos: a big
    -- number like the main page's card. Filled in on every Show.
    local packCountdown = CreateFrame("Frame", nil, f)
    packCountdown:SetSize(180, 110)
    packCountdown:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -34)
    f.packCountdown = packCountdown

    local packDays = packCountdown:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    packDays:SetPoint("TOPLEFT", packCountdown, "TOPLEFT", 0, 0)
    local daysFont = packDays:GetFont()
    if daysFont then packDays:SetFont(OxedHub:GetFont(daysFont), 56, "THICKOUTLINE") end
    f.packDays = packDays

    local packDaysLabel = packCountdown:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    packDaysLabel:SetPoint("BOTTOMLEFT", packDays, "BOTTOMRIGHT", 6, 8)
    f.packDaysLabel = packDaysLabel

    local packDaysNote = packCountdown:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    packDaysNote:SetPoint("TOPLEFT", packDays, "BOTTOMLEFT", 0, -4)
    packDaysNote:SetWidth(180)
    packDaysNote:SetJustifyH("LEFT")
    f.packDaysNote = packDaysNote

    -- Its own box for the link, over this window: the game's popup sits in a
    -- lower strata and would open behind it, so the button would seem dead.
    local linkBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    linkBox:SetSize(380, 100)
    linkBox:SetPoint("TOP", f, "TOP", 0, -60)
    linkBox:SetFrameLevel(f:GetFrameLevel() + 20)
    linkBox:EnableMouse(true)
    linkBox:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 },
    })
    linkBox:Hide()

    local linkText = linkBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    linkText:SetPoint("TOP", linkBox, "TOP", 0, -16)

    local linkEdit = CreateFrame("EditBox", nil, linkBox, "InputBoxTemplate")
    linkEdit:SetAutoFocus(false)   -- never take the keyboard on its own
    linkEdit:SetSize(340, 20)
    linkEdit:SetPoint("TOP", linkBox, "TOP", 0, -36)
    linkEdit:SetScript("OnEscapePressed", function() linkBox:Hide() end)
    linkEdit:SetScript("OnEnterPressed", function() linkBox:Hide() end)
    -- Read only: typing puts the link back.
    linkEdit:SetScript("OnTextChanged", function(self, user)
        if user and linkBox.url then
            self:SetText(linkBox.url)
            self:HighlightText()
        end
    end)
    linkBox:SetScript("OnHide", function() linkEdit:ClearFocus() end)

    local linkDone = CreateFrame("Button", nil, linkBox, "UIPanelButtonTemplate")
    linkDone:SetSize(100, 22)
    linkDone:SetPoint("BOTTOM", linkBox, "BOTTOM", 0, 12)
    linkDone:SetText(L["Done"])
    linkDone:SetScript("OnClick", function() linkBox:Hide() end)

    -- The two packs, on the right of the logos, each with whether it is installed.
    f.packLinks = {}
    for index, key in ipairs({ "sounds", "animations" }) do
        local pack = OxedHub.PackMove.links[key]
        local button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        button:SetSize(150, 22)
        button:SetPoint("TOPRIGHT", f, "TOPRIGHT", -28, -40 - (index - 1) * 50)
        button:SetText(key == "sounds" and L["Sounds Pack Link"] or L["Animations Pack Link"])
        button:SetNormalFontObject("GameFontNormalSmall")
        if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(button) end
        button:SetScript("OnClick", function()
            linkBox.url = pack.url
            linkText:SetText(L["Copy the "] .. pack.title .. L[" link (Ctrl+C):"])
            linkEdit:SetText(pack.url)
            linkBox:Show()
            linkEdit:SetFocus()
            linkEdit:HighlightText()
        end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(pack.title, 1, 0.82, 0)
            GameTooltip:AddLine(L["Click to copy the CurseForge link."], 1, 1, 1)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        status:SetPoint("TOP", button, "BOTTOM", 0, -3)
        f.packLinks[index] = { pack = pack, status = status }
    end

    local headerLine = AddDivider(f)
    headerLine:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -160)
    headerLine:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -160)

    local footerLine = AddDivider(f)
    footerLine:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 46)
    footerLine:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 46)

    local scroll = CreateFrame("ScrollFrame", "OxedHubWhatsNewScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -170)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -30, 56)

    -- The default template's chunky up/down arrows and stone trough are heavier
    -- than this window needs; the addon's own thin bar is used everywhere else.
    if OxedHub.UIComponents and OxedHub.UIComponents.Scroll
        and OxedHub.UIComponents.Scroll.StyleFrame then
        OxedHub.UIComponents.Scroll.StyleFrame(scroll)
    elseif OxedHub.UI and OxedHub.UI.StyleScrollFrame then
        OxedHub.UI.StyleScrollFrame(scroll)
    end

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(560, 1)
    scroll:SetScrollChild(content)
    f.content = content

    -- ── Pack panels ──────────────────────────────────────────────────────
    -- One per pack, built from the table above. Inside the scroll child rather
    -- than pinned to the window, so they sit after the notes instead of
    -- stealing the space the notes need.
    f.promos = {}
    for _, pack in ipairs(PACKS) do
        local promo = CreateFrame("Frame", nil, content, "BackdropTemplate")
        promo:SetWidth(524)
        promo:SetBackdrop({
            bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 12, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        promo:SetBackdropColor(0.06, 0.05, 0.03, 0.85)
        promo:SetBackdropBorderColor(1, 0.82, 0, 0.35)

        local packLogo = promo:CreateTexture(nil, "ARTWORK")
        packLogo:SetSize(64, 64)
        packLogo:SetPoint("TOPLEFT", promo, "TOPLEFT", 12, -12)
        packLogo:SetTexture(pack.texture)

        local packTitle = promo:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        packTitle:SetPoint("TOPLEFT", packLogo, "TOPRIGHT", 12, -2)
        packTitle:SetText(pack.title)
        packTitle:SetTextColor(1, 0.82, 0, 1)

        local packBody = promo:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        packBody:SetPoint("TOPLEFT", packTitle, "BOTTOMLEFT", 0, -6)
        packBody:SetWidth(410)
        packBody:SetJustifyH("LEFT")
        packBody:SetText(pack.body)

        local packBtn = CreateFrame("Button", nil, promo, "UIPanelButtonTemplate")
        packBtn:SetSize(150, 22)
        packBtn:SetPoint("TOPLEFT", packBody, "BOTTOMLEFT", 0, -8)
        packBtn:SetText(pack.button)
        packBtn:SetNormalFontObject("GameFontNormalSmall")
        packBtn:SetScript("OnClick", function()
            StaticPopupDialogs["OXEDHUB_WHATSNEW_PACK_URL"] = {
                text = "Copy the " .. pack.title .. " link (Ctrl+C):",
                button1 = "Done",
                hasEditBox = true,
                OnShow = function(dialog)
                    dialog.EditBox:SetText(pack.url)
                    dialog.EditBox:HighlightText()
                    dialog.EditBox:SetFocus()
                end,
                EditBoxOnEscapePressed = function(dialog) dialog:GetParent():Hide() end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
            StaticPopup_Show("OXEDHUB_WHATSNEW_PACK_URL")
        end)

        -- Height is set in RenderReleases, once the body text has wrapped and
        -- its real height is known.
        promo.body = packBody
        promo.button = packBtn
        promo.logo = packLogo
        table.insert(f.promos, promo)
    end
    content.promos = f.promos

    -- Bottom row: the opt-out on the left, where it reads as a footnote rather
    -- than as the main action, and Close on the right.
    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 16)

    local checkLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    checkLabel:SetPoint("LEFT", check, "RIGHT", 2, 0)
    checkLabel:SetText("Don't show this again")

    check:SetScript("OnClick", function(self)
        local db = Store()
        if db then db.whatsNewDisabled = self:GetChecked() and true or nil end
    end)
    f.check = check

    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(100, 24)
    close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    close:SetText(CLOSE or "Close")
    close:SetScript("OnClick", function() f:Hide() end)

    -- Marking on hide rather than on the close button covers Escape and the
    -- title-bar X too; otherwise dismissing that way would bring it straight
    -- back on the next login.
    f:SetScript("OnHide", function()
        WhatsNew:MarkSeen()
    end)

    return f
end

local BADGE_WIDTH = 74
local TEXT_LEFT = 14 + BADGE_WIDTH + 12

-- Rows are two columns rather than one run of text: a fixed-width badge and the
-- description beside it. Inline badges made every wrapped line start under the
-- word ADDED, which is what turned the list into a wall.
local function RenderReleases(content, releases)
    content.rows = content.rows or {}
    for _, row in ipairs(content.rows) do row:Hide() end

    local index, y = 0, 0

    local function AcquireRow()
        index = index + 1
        local row = content.rows[index]
        if not row then
            row = CreateFrame("Frame", nil, content)

            row.badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            row.badge:SetPoint("TOPLEFT", row, "TOPLEFT", 14, 0)
            row.badge:SetWidth(BADGE_WIDTH)
            row.badge:SetJustifyH("RIGHT")

            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            row.text:SetPoint("TOPLEFT", row, "TOPLEFT", TEXT_LEFT, 0)
            row.text:SetWidth(430)
            row.text:SetJustifyH("LEFT")

            -- Version headers reuse the same frame; the rule is only shown for
            -- them, so the pool stays one type of object.
            row.rule = row:CreateTexture(nil, "ARTWORK")
            row.rule:SetHeight(1)
            row.rule:SetColorTexture(1, 0.82, 0, 0.15)

            content.rows[index] = row
        end
        row:SetWidth(540)
        row:Show()
        return row
    end

    for releaseIndex, release in ipairs(releases) do
        if releaseIndex > 1 then y = y + 10 end

        local header = AcquireRow()
        header.badge:SetText("")
        header.text:ClearAllPoints()
        header.text:SetPoint("TOPLEFT", header, "TOPLEFT", 14, 0)
        header.text:SetWidth(160)
        header.text:SetFontObject("GameFontNormalLarge")
        header.text:SetText(("|cffffd100%s|r"):format(release.version))

        header.rule:ClearAllPoints()
        header.rule:SetPoint("LEFT", header.text, "RIGHT", 8, -1)
        header.rule:SetPoint("RIGHT", header, "RIGHT", -8, 0)
        header.rule:Show()

        header:SetHeight(header.text:GetStringHeight() + 10)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        y = y + header:GetHeight() + 6

        for _, line in ipairs(release.lines) do
            local kind, text = line[1], line[2]
            local client = line[3] and CLIENT_TAGS[line[3]]
            if client then text = client .. (OxedHub.T and OxedHub.T(text) or text) end
            local row = AcquireRow()

            row.rule:Hide()
            row.badge:SetText(("|c%s%s|r"):format(KIND_COLORS[kind] or "ffaaaaaa", kind))

            row.text:ClearAllPoints()
            row.text:SetPoint("TOPLEFT", row, "TOPLEFT", TEXT_LEFT, 0)
            row.text:SetWidth(430)
            row.text:SetFontObject("GameFontHighlight")
            row.text:SetText(text)

            row:SetHeight(math.max(row.text:GetStringHeight(), 12) + 8)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            y = y + row:GetHeight()
        end
    end

    for _, promo in ipairs(content.promos or {}) do
        y = y + 16

        -- Measured rather than guessed: the body wraps to a different number of
        -- lines depending on the font scale the player runs.
        local textColumn = 22 + 6 + promo.body:GetStringHeight() + 8 + 22
        promo:SetHeight(12 + math.max(64, textColumn) + 12)

        promo:ClearAllPoints()
        promo:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -y)
        promo:Show()
        y = y + promo:GetHeight()
    end

    content:SetHeight(math.max(y, 1))
end

function WhatsNew:Show(all)
    self.frame = self.frame or BuildWindow()

    local db = Store()
    self.frame.check:SetChecked(db and db.whatsNewDisabled and true or false)
    self.frame.subheading:SetText(("Version %s"):format(CurrentVersion()))

    -- Worked out here rather than once, so it is right after midnight too. Gone
    -- on the day itself: by then there is nothing left to count down to.
    local left = OxedHub.PackMove.DaysLeft()
    local L = OxedHub.L
    self.frame.packCountdown:SetShown(left > 0)
    if left > 0 then
        self.frame.packDays:SetText(tostring(left))
        self.frame.packDaysLabel:SetText(left == 1 and L["DAY LEFT"] or L["DAYS LEFT"])
        self.frame.packDaysNote:SetText(L["until sounds and animations move to their own packs"])
        -- Orange, and red for the last three days, as on the main page.
        if left <= 3 then
            self.frame.packDays:SetTextColor(0.9, 0.15, 0.1, 1)
        else
            self.frame.packDays:SetTextColor(1, 0.55, 0.1, 1)
        end
    end
    -- The packs stay useful after the day itself, so these are not tied to it.
    for _, link in ipairs(self.frame.packLinks) do
        if type(_G[link.pack.global]) == "table" then
            link.status:SetText(L["|cff20a020Installed|r"])
        else
            link.status:SetText(L["|cffb02020Not installed|r"])
        end
    end

    RenderReleases(self.frame.content, self:GetReleasesToShow(all))
    self.frame:Show()
    self.frame:Raise()
end

-- ── Auto-open ────────────────────────────────────────────────────────────────

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function(self)
    -- Once per session only: this fires again on every zone change and loading
    -- screen, and the window reopening after a portal would be maddening.
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")

    -- A short delay keeps it from fighting the login clutter for attention.
    C_Timer.After(4, function()
        if WhatsNew:ShouldShow() then
            WhatsNew:Show(false)
        end
    end)
end)
