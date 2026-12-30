# New look: which windows have it

The new look is the Dungeon Guide's: the game's portrait window, icon tabs,
search and a gear on the top bar, content on a parchment page in ink, red
buttons, and an Open button plus a breathing icon on the module card
(`OnOpen` in `ModuleAPI:Register`).

A new window gets this look from `OxedHub:PageWindow` (`Core\PageWindow.lua`):
portrait window, gear, parchment, ink text, red buttons and a choice menu.
`OxedHub:PageTab` makes the icon tabs; `OxedHub:Parchment` puts the page on a
small panel that is not a window of its own. `PageSearch` and `PageCheck` make
the search box and tick boxes. A label whose text carries colour codes (class
colours, translated strings) goes through `OxedHub.OnPaper(fontString)`, which
turns bright colours into inks; never call `SetFontObject` on it afterwards.

Only modules with a window of their own need this. Modules that are only a
bar, an icon, an alert or a tooltip line use the shared options window and
are not listed under "To do".

Legend: ✅ done · 🔜 next · ⬜ to do

## Forever first

| Module | Client | Window | New look | Open button |
|---|---|---|---|---|
| Dungeon Guide | Forever | OxedHubDungeonGuideWindow | ✅ | ✅ |
| Hunter Pets | Forever | OxedHubHunterPetsWindow | ✅ (My pet and the beast card still dark) | ✅ |
| Group Finder | Forever | OxedHubGroupFinderFrame | ✅ (invite popup still dark) | ✅ |
| Leveling Finds | Forever | OxedHubLevelingFindsWindow | ✅ (class menu still dark) | ✅ |
| Training Reminder | Forever | OxedHubTrainingReminderFrame, …Spellbook | ✅ (card on screen and Train All question still dark) | ✅ |

## Both clients

| Module | Window | New look | Open button |
|---|---|---|---|
| AddOn Manager | OxedHubAddonManager | ✅ | ✅ |
| Teleports | (its own panel) | 🔜 | ✅ |
| Gold Stock | OxedHubGoldStockWindow, …Export | ✅ | ✅ |
| Currencies | OxedHubCurrencies | ✅ (goal popup is the game's own) | ✅ |
| Reputations | OxedHubReputations | ✅ | ✅ |
| Chat Filter | OxedHubChatFilterWindow | ⬜ | ⬜ |
| Copy Chat | (copy window) | ⬜ | ⬜ |
| Craft Profit | OxedHubCraftProfitPanel | ⬜ | ⬜ |
| Inviter Info | OxedHubInviterGroupWindow | ⬜ | ⬜ |
| Rank Up | OxedHubRankUpWindow | ⬜ | ⬜ |
| Roll Advisor | OxedHubRollAdvisorLog | ⬜ | ⬜ |
| Quality of Life: Secrets | OxedHubSecrets | ⬜ | ⬜ |
| Bulk Buy | OxedHubBulkBuy | ⬜ | ⬜ |
| Game Events | (event window) | ⬜ | ⬜ |
| Main stat (Attributes) | OxedHubAttributesPicker | ⬜ | ⬜ |

## Midnight only

| Module | Window | New look | Open button |
|---|---|---|---|
| Mythic Journey | OxedHubMythicJourneyWindow, OxedHubMythicPlanner | ⬜ | ✅ |
| WQ Achievements | OxedHubWQAchievementsWindow | ⬜ | ✅ |
| Gold World Quests | OxedHubGoldWQFrame | ⬜ | ⬜ |
| This Week | OxedHubThisWeekWindow | ✅ | ✅ |
| Quality of Life: decor search | OxedHubDecorSearch | ✅ | (Housing tab) |
| MythicLooter | OxMythicLooterFrame (XML) | ⬜ | ⬜ |

## No window of their own

Auto Banker, Auto Confirm, Auto Gossip, Auto Quest, Auto Queue, Auto Vendor,
Bonus Roll Guard, Boss Timers, Boss Alerts, Boss Track, Boss Health, Trash
Timers, Break Time, BRes & Lust Tracker, Bubble Chat, Buff Tracker, Buff
Reminder, Camera, Chat Buttons, Chat Leave, Context Menu Links, Cooldown
Pulse, Currency Transfer, Cursor, Disenchant Info, Durability, Easy Experience
Bar, Enemy Casts, Fast Loot, Flight Timer, Frame Mover, Heartbeat, Instance
Difficulty, Instances, Item Tooltips, Keep Open, KickBar, Loot Banner, Mail,
Markers, OxMemes, Minimap Buttons, Missing Gems, Mouseover Info, Object Glow,
Party Interrupts, Player Frame, Prey Hunt, Purchase Guard, PvP Progress,
Quality of Life, Quest Item Alert, Quest Mobs, Smart Misdirect, Sound Muter,
Target Marker, Thanks for the Buff, Threat Bar, Train All, Trinket Ready,
Unit Frames.
