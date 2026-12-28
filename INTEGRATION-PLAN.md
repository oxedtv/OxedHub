# Plan: nine requested features, folded into existing modules

Requested list: Mailbox Address Book, Ignore Notes + Temporary Ignore, Chat
History, Friends List Decor, Delves Dashboard, Delves Auto-Power, Delver's
Journey Bar, Expansion Summary, Housing Helpers, Small tooltip additions.

Goal: as few new modules as possible. Result: **8 of the 9 go into modules that
already exist; 1 new module** ("This Week") holds both dashboards. Several of
the features are already half built.

Done (27 December 2026): 1 Mail, 2 Chat Filter, 3 Chat History, 4 Friends list
(released), 8 Item Tooltips (released in 2.5.16; the unspent points on the
profession buttons themselves were left out), 6 Delver's Journey bar, 5 Delve power, 9 This Week,
7 Housing (released in 2.5.17).
Left out: the Gilded Stash count in This Week (no source for it was found).
To check in the game: whether SendPlayerChoiceResponse is allowed for addons,
the "bountiful" atlas name, the labels in the decor source texts, the
teleporthome button and the OxHome macro. The version
numbers under "Order of work" are out of date.

Not shipped: this file is listed in `.pkgmeta` `ignore`, like `RESTYLE.md`.

## Summary

| Requested | Goes into | Already there | Still to build | Client | Size |
|---|---|---|---|---|---|
| Mailbox Address Book | **Mail** (`Mail\Mail.lua`) | Book window, learned contacts, 8 recent names, copies | Alts, friends and guild sections, a note per name, suggestions in the To box, tabs | both | M |
| Ignore Notes + Temporary Ignore | **Chat Filter** (`ChatFilter\ChatFilter.lua`) | Notes, expiry in days, pruning, notes in the Group Finder tooltip | Note on the **unit** tooltip and on chat names, "Ignore for 1/7/30 days" in the right-click menu, a days choice in the reason popup | both | S |
| Chat History | **Copy Chat** (`CopyChat\CopyChat.lua`) | Reads every chat window's lines, `/chatlog` | Save the last N lines at logout, put them back after login or reload | both | M |
| Friends List Decor | **Quality of Life**, new file `FriendsDecor.lua`, new tab "Friends list" | Social Guard already tells friends from strangers | Class colours, level, zone and realm on friends list rows | both | M |
| Delves Auto-Power | **Quality of Life**, Automation tab (`Automation.lua`) | Automation tab pattern (cinematics, boxes) | Pick the only offered power in a delve | midnight | S |
| Delver's Journey Bar | **Experience Bar** (`EasyExperienceBar\EasyExperienceBar.lua`) | Bar drawing, styles, test mode | Short pop-up bar when Delver's Journey goes up | midnight | S–M |
| Housing Helpers | **Quality of Life**, new file `Housing.lua`, new tab "Housing" + **Teleports** "Home" button | `HouseEditorFrame` known to KeepWindowsOpen, decor ownership in Secrets | Clock in the editor, catalog search by source, Teleport Home button and macro | midnight | M–L |
| Small tooltip additions | **Item Tooltips** (`ItemTooltips\ItemTooltips.lua`) | Item hook, alts' data, per-line switches | Quest item line, rep token line, unspent knowledge, where a vendor sells it | both (knowledge: midnight) | M |
| Delves Dashboard + Expansion Summary | **New module "This Week"** (`ThisWeek\ThisWeek.lua`) | Data already read by Reputations, GoldWQ, Currencies, DungeonGuide | One window: vault, delves, keys and shards, factions and paragon, weekly tasks, lockouts | midnight | L |

S = an evening, M = a day, L = several days. Order to build in: the end of this file.

### Why one new module and not zero

Delves Dashboard and Expansion Summary are both "what is left this week".
None of the existing windows fits: Reputations is factions for every
character, GoldWQ is gold world quests (its name would be wrong), Instances
counts instances an hour, PvPProgress is PvP only. A single "This Week" module
holds both as sections and reads from the others' data instead of a second copy.

**Zero-new alternative**, if preferred: put the same page in as tabs in GoldWQ's
window and rename the card "Midnight Weekly" (the `id` stays `goldwq`, so
saved settings survive). Downsides: the gold-WQ players get a bigger window
they did not ask for, and the name change orphans the card's translations.

---

## Rules that apply to every step (from CLAUDE.md)

Check each change against this list before release:

1. **No Lua on this machine.** Read each edit twice. Forward-declare locals.
   A file that errors while loading takes down every file after it in the `.toc`.
2. **Off by default.** A new feature inside an existing module gets its own
   switch with `false` default when it acts for the player (Auto-Power,
   chat history replay, friends decor). Display-only lines in tooltips may
   default to `true`, as long as the module itself is off by default.
3. **No tables in `DEFAULTS`.** Every new list (`alts`, `notes`, `history`,
   `vendors`, `knowledge`) is created in `BindSettings` with `settings.x = settings.x or {}`.
4. **Secret values.** Names, GUIDs, chat text, unit questions and tooltips can
   be secret in combat. Use the module's own `Plain` / `Clean` / `Known`
   helpers; never `if value then` on a raw API answer.
5. **Plain-English text, translated with `L[...]` / `OxedHub.T`**. Builders
   translate their own arguments. Add the Russian lines (and ES/AR where the
   file already carries English-text keys) for every new string.
6. **Changing a card `desc` orphans its translation**: grep `Locales\*.lua`
   for the old `desc` and replace the key. Keep `desc` under about 100 characters.
7. **Bump `updated = 20261208`** (or the release date) on every module card
   that changes, so it shows UPDATED.
8. **Sharing**: none of the new tables goes into `SHARE_TABLES`. They hold
   player names, whispers or private notes.
9. **Two clients.** Test for the API (`if C_DelvesUI then`), never the version.
   Never call a missing API at file scope.
10. **Profiler.** New `OnUpdate`/`OnEvent` handlers are wrapped already; new
   timers use the module's `C_Timer` proxy. Add a `WrapMethod` line only for a
   new global method that does real work.
11. **EditBoxes**: `SetAutoFocus(false)` on every one.
12. **Close buttons** from `UIPanelCloseButton` get `OnClick = frame:Hide()`.
13. **Release notes**: one `WhatsNew.RELEASES` line per feature, third field
   `"midnight"`, `"forever"` or `"both"`. Never mention any AI tool.

---

## 1. Mailbox Address Book → Mail

**File:** `Modules\OxedModules\Mail\Mail.lua` (1257 lines). Address book code
is at lines 267–497 (`NameKey`, `Remember`, `Forget`, `SortedContacts`,
`WriteTo`, `BuildBook`).

### What exists
- `settings.contacts[name] = { at = time() }`, learned when a letter is sent
  (`learnNames`), `settings.recent` (8 newest), a Book button on the send
  page, a 300×420 `OxedHubMailBook` window with a search box, click to write,
  right-click to forget, "Add the To name", "Copy to all".
- `OxedHubDB` is account-wide, so contacts are already shared by all characters.

### To add

**1a. Alts list (automatic).**
- New table `settings.alts` built in `BindSettings`:
  `alts["Name-Realm"] = { class = "MAGE", faction = "Horde", level = 80, seen = time() }`.
- Record the current character on `PLAYER_LOGIN` (after binding) and on
  `PLAYER_LEVEL_UP`. Use `UnitFullName("player")`, `UnitClassBase("player")`,
  `UnitFactionGroup("player")`. Out of combat at login, these are plain.
- Only show alts that can receive mail from this character: same faction, and
  realm in `GetAutoCompleteRealms()` (connected realms) or the same realm.
  Never list the current character.
- Write the name without realm when it is the same realm (`Name`), with
  realm otherwise (`Name-Realm`), the form `SendMail` accepts.

**1b. Friends and guild (live, never stored).**
- Friends: `C_FriendList.GetNumFriends()` / `GetFriendInfoByIndex(i)` →
  `name`, `className`, `connected`.
- Battle.net friends playing WoW on this client and faction:
  `C_BattleNet.GetFriendNumGameAccounts` / `GetFriendGameAccountInfo` →
  `characterName`, `realmName`, `factionName`, `clientProgram == BNET_CLIENT_WOW`,
  `wowProjectID == WOW_PROJECT_ID`.
- Guild: `GetNumGuildMembers()` / `GetGuildRosterInfo(i)` (names come back
  `Name-Realm`). Call `C_GuildInfo.GuildRoster()` when the book opens; refresh on
  `GUILD_ROSTER_UPDATE` while the window is shown.
- Wrap every read in `pcall` and pass names through `SafeText` (Mail already has it).

**1c. Sections / tabs in the book window.**
- A row of small buttons under the title: **Saved · Recent · Alts · Friends · Guild**.
  Store the last chosen in `settings.bookTab` (a string, fine in DEFAULTS:
  `bookTab = "saved"`).
- Rows get a class colour (`RAID_CLASS_COLORS[class].colorStr`) where known,
  and a grey right-hand text: level for alts, "online" for friends, rank for guild.
- Rows use `TOPLEFT` + `TOPRIGHT` anchors (already the case: keep it).
- Search filters whichever tab is shown.
- Window height stays 420; widen to 320 if the right-hand text needs it.

**1d. A note per saved name.**
- `settings.contacts[name].note` (string). Shift-click a row (or a small pencil
  on hover) opens a `StaticPopup` with an edit box, like Chat Filter's `AskReason`.
- Note shows in the row's tooltip and as grey text after the name.
- Right-click keeps meaning "forget" on Saved only; on other tabs right-click
  = "Save to book".

**1e. Suggestions in the To box.**
- Hook `SendMailNameEditBox` `OnTextChanged` with `HookScript` (never
  `SetScript`, Blizzard's own autocomplete must still run).
- When 2+ letters are typed and `settings.suggest` is on (new default `true`),
  show a small list frame (max 6 rows) under the box with matches from
  saved, alts, friends, guild (in that order, no duplicates). Click or Tab fills it.
- Hide the list on `OnEditFocusLost`, on Escape, and when `MailFrame` hides.
- **Check first** that the game's own autocomplete popup (`AutoCompleteBox`)
  does not overlap ours; if it does, anchor ours to the right of the box instead.
  If they clash badly, make this off by default.

**1f. Fix while there:** "Copy to all" currently sends to *every* saved name
matching the search. Change it to the names ticked in the list (add a small
check box per row on the Saved tab only), so one click cannot mail 40 people.
Ask before a run over 5 names with a `StaticPopup` ("Send N copies?").

**Options window:** add `AddCheckbox(settings, "suggest", "Suggest names while typing")`,
`"bookAlts"`, `"bookFriends"`, `"bookGuild"` (show those tabs, default true).
**Card desc** stays the same (already mentions the address book).
**Release note:** `"Mail: the address book lists your alts, friends and guild, keeps a note per name and suggests names as you type."` → `"both"`.

### Test in game
- Alt on another faction does not show. Connected-realm alt shows with realm.
- Typing 2 letters shows the list; Tab fills; Escape closes; the game's own
  list still works.
- Shift-click note survives `/reload`.
- Copy to all with 0 ticks does nothing; with 6 ticks asks first.

---

## 2. Ignore Notes and Temporary Ignore → Chat Filter

**File:** `Modules\OxedModules\ChatFilter\ChatFilter.lua` (2397 lines).

### What exists
- Account-wide ignore list with `note` and `expires` per entry (`SetIgnored(full, on, note, days)`, line 146).
- `PruneExpired()` (line 122), `askReason` popup (`AskReason`, line 181),
  `NoteFor(full)` (line 249) which also reads the game's own ignore note.
- Notes in the Group Finder tooltip (`TooltipLFGIgnore`, line 1134).
- Right-click menu entries "Ignore (OxedHub)" / "Unignore" (`InstallMenus`, line 1217).
- The manager has an expiry chooser (line ~1462: "Never expires", "Expires in Nd").

So the feature is ~70% done. What is missing is **seeing** the note where you
meet the player, and a quick way to ignore for a while.

### To add

**2a. Note on the unit tooltip.**
- `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, fn)`,
  installed once in `OnEnable` (guard with a `hooked` flag; the function checks
  `settings.enabled and settings.tooltipNote` first, since post-calls cannot be removed).
- In `fn(tooltip, data)`: `local _, unit = tooltip:GetUnit()`; bail if unit is
  nil or secret; `UnitIsPlayer(unit)` through `Known`; name via
  `UnitFullName(unit)` → both parts through `SecretValue`/`Plain`; build `FullName`.
- If `IsIgnoredPlayer(full)`: add a red line `"Ignored by OxedHub"` and, if
  `NoteFor(full)` returns a note, `"Note: <note>"` (wrapping), plus
  `"Expires in 3d"` when `expires > 0`.
- New DEFAULT `tooltipNote = true`.
- Item Tooltips also post-calls on Unit; both add lines, order does not matter.

**2b. Note when hovering a name in chat.**
- Use the chat frames' `OnHyperlinkEnter` (not `ChatFrame_OnHyperlinkShow`,
  which is a click) (`HookScript` on each `ChatFrameN`, and on new frames via
  `hooksecurefunc("FCF_OpenTemporaryWindow", ...)`). For `player:` links,
  parse the name (plain only: `issecretvalue` check first), and if ignored,
  show `GameTooltip` with the name, note and expiry; hide on `OnHyperlinkLeave`.
- New DEFAULT `chatHoverNote = true`. Skip in combat to stay cheap.

**2c. Temporary ignore from the right-click menu.**
- In `InstallMenus`, for a player not yet ignored, add a submenu:
  `local sub = root:CreateButton(L["Ignore for..."])` then
  `sub:CreateButton(L["1 day"], ...)`, `"7 days"`, `"30 days"`, `"Until I remove it"`.
  Each calls `SetIgnored(full, true, nil, days)` and then `AskReason(full)` when `askReason` is on.
- Guard: `Menu` API exists only on clients that have it (already checked in `InstallMenus`).

**2d. Days in the reason popup.**
- `AskReason` uses Blizzard's popup with one edit box. Add a second line of
  four small buttons ("Forever / 1d / 7d / 30d") parented to the dialog while it
  is ours, hidden on `OnHide`. The chosen one sets `entry.expires`.
- Simpler fallback if the popup is cramped: type `"7d spam in trade"` and parse a
  leading `(%d+)d%s+` as days. Do the parse in any case; it costs nothing.

**2e. A warning a day before it ends (optional, off).**
- New DEFAULT `expiryNotice = false`: at login, print one line per ignore
  expiring within 24 h: `"Ignore on Name ends in 5 h (note)."`

**Options:** three checkboxes under the existing ignore section:
"Show the ignore note in player tooltips", "Show it when hovering a name in chat",
"Say at login when an ignore ends within a day".
**Card desc** unchanged (it is near the 100-character limit already).
**Release note:** `"Chat Filter: an ignored player's note shows in their tooltip and on their name in chat; right-click to ignore for 1, 7 or 30 days."` → `"both"`.

### Test in game
- Mouse over an ignored player in a city: lines show; not ignored: nothing.
- In combat over an ignored player: no error (secret name → nothing shown).
- Ignore for 1 day, `/reload`, the expiry column says 1d.
- Chat link hover on an ignored name in General and in a whisper tab.

---

## 3. Chat History → Copy Chat

**File:** `Modules\OxedModules\CopyChat\CopyChat.lua` (672 lines). It already
reads a chat window's lines (comment at line 63: "Reads a frame's history"),
handles lines the client refuses, strips codes and has `chatLog`.

Why here: the reading code exists, and both features are "chat window
contents". Chat Buttons keeps whisper history for its own buttons; leave it alone.

### Design
- New DEFAULTS: `keepHistory = false`, `historyLines = 100` (slider 25–300),
  `historyWhispers = false` (privacy: whispers are written to the saved file
  in plain text), `historyDim = true`.
- New table `settings.history` built in `BindSettings`:
  `history[frameIndex] = { saved = time(), lines = { {t = "text", r, g, b}, ... } }`.
  Per character? `OxedHubDB` is account-wide: key it by character so an alt
  does not get another character's chat: `history["Name-Realm"][frameIndex]`.
- **Saving**: on `PLAYER_LOGOUT` (fires for `/reload` too), for each
  `ChatFrameN` that is shown or docked (`FCF_GetNumActiveChatFrames` /
  `NUM_CHAT_WINDOWS`), read the last `historyLines` lines with
  `frame:GetNumMessages()` + `frame:GetMessageInfo(i)` (the same calls CopyChat
  uses). Keep only lines whose text is a plain string (`issecretvalue` false).
  Keep colour codes, links and textures (`|T...|t`): they replay as they were.
  - Skip the combat log frame (`ChatFrame2` when it is the combat log).
  - When `historyWhispers` is off, skip lines whose message info type is a
    whisper. `GetMessageInfo` returns `text, r, g, b, infoID, ...`; `infoID`
    is the chat type id: compare with `ChatTypeInfo.WHISPER.id`,
    `WHISPER_INFORM`, `BN_WHISPER`, `BN_WHISPER_INFORM`. If the id is not
    available on a client, fall back to skipping lines whose colour equals the
    whisper colour.
  - Store at most `historyLines` lines per frame, and drop the whole table for
    a frame that has none.
- **Replaying**: on `PLAYER_ENTERING_WORLD` with `isInitialLogin or
  isReloadingUi`, once, `C_Timer.After(1, ...)` so the frames exist and
  Blizzard's own login lines come after. For each saved frame: add a grey
  divider `"—— chat before " .. date("%H:%M", saved) .. " ——"`, then each line
  with `frame:AddMessage(text, r, g, b)` (dimmed by 0.6 when `historyDim`).
  Then clear `history` for this character so it is not replayed twice.
- **Do not** run the replay through Chat Filter: `AddMessage` bypasses
  message-event filters, which is right (they were filtered when they arrived).
- A replayed line must not be saved again next logout as a "new" line in a
  loop: it will be (it is in the frame), but the cap keeps it bounded, and
  that matches what players expect ("what was on screen"). Mark the divider
  so a second save keeps only lines after the most recent divider? Optional.
- Size: 7 frames × 100 lines × ~120 bytes ≈ 84 KB per character. Fine. Cap at 300.

**Options:** "Keep chat after a reload or logout", slider "Lines kept per
window", "Include whispers (saved as plain text)", "Show old lines dimmed".
Add an `AddNote` about privacy for the whisper option.
**Card desc**: `"Opens the chat as text to copy, and keeps chat across reloads. Copy needs a key binding."`
(check length ≤100; replace the old key in `Locales\RULocalization.lua` etc.).
**Release note:** `"Copy Chat: chat windows keep their last lines across a reload or logout."` → `"both"`.

### Test in game
- Talk in General, `/reload`: lines come back, divider shows, no duplicates
  after a second `/reload` beyond the cap.
- With whispers off: a whisper does not come back.
- Forever client: the same (all calls exist there; check `GetMessageInfo`).

---

## 4. Friends List Decor → Quality of Life ("Friends list" tab)

**Files:** new `Modules\OxedModules\QualityOfLife\FriendsDecor.lua`, listed in
`OxedHub.toc` **before** `QualityOfLife.lua` (after `SocialGuard.lua`, line 200).
Edits to `QualityOfLife.lua`: a 5th entry in `TABS` (line ~704), the builder
dispatch (line ~958), Start/Stop calls (line ~661).

Why here: Quality of Life is already the home of small social conveniences
(Social Guard) and has a tab-per-file pattern (`OxedHub.QoLSocial`, `OxedHub.QoLAuto`).

### Design
- Follow `SocialGuard.lua`: `local Friends = {}; OxedHub.QoLFriends = Friends`,
  with `Friends:Start(config)`, `Friends:Stop()`, `Friends:Build(left, right, config)`.
- New DEFAULTS in `QualityOfLife.lua` (prefix `fd`): `fdEnabled = false`,
  `fdClassColour = true`, `fdLevel = true`, `fdZone = true`, `fdRealm = true`,
  `fdFaction = false`, `fdBnetGame = true` (show which game a Battle.net friend plays).
- Hook: `hooksecurefunc("FriendsFrame_UpdateFriendButton", function(button, elementData) ... end)`
  if that global exists (retail ScrollBox friends list). Fallback for clients
  without it: hook `FriendsList_Update` and walk
  `FriendsListFrame.ScrollBox:ForEachFrame(fn)`.
  **Verify the name in this client first** with `/dump FriendsFrame_UpdateFriendButton`
  in both retail and Forever; the Blizzard file is `Blizzard_FriendsFrame`.
- The hook body: `if not running then return end`, then `pcall` the decorator.
  - `button.buttonType == FRIENDS_BUTTON_TYPE_WOW`: `C_FriendList.GetFriendInfoByIndex(button.id)`
    → `className` (localized), `level`, `area`, `connected`, `name`.
  - `FRIENDS_BUTTON_TYPE_BNET`: `C_BattleNet.GetFriendAccountInfo(button.id)`
    → `.gameAccountInfo` with `className`, `characterLevel`, `areaName`,
    `realmName`, `factionName`, `clientProgram`, `isOnline`.
  - Localized class → class file: build once a reverse map from
    `LOCALIZED_CLASS_NAMES_MALE` and `_FEMALE`.
  - `button.name:SetText(colouredName)` (class colour, then grey level),
    `button.info:SetText("Zone - Realm")` (realm only when different from
    the player's). Offline friends: leave Blizzard's text.
  - Every value through `Plain()`; a nil means leave the line as Blizzard drew it.
- `Stop()`: `running = false`, then `if FriendsList_Update then pcall(FriendsList_Update, true) end`
  so the rows redraw plain.
- `Build(left, right, config)`: checkboxes for each `fd*` key; each change
  calls `FriendsList_Update` when the friends frame is shown.

**Card desc** of Quality of Life: `"Lockpicking, map ping, secrets, cinematic skip, keystone, Social Guard, friends list and housing."`
(≤100 chars; update translations of the old desc).
**Release note:** `"Quality of Life: class colours, level, zone and realm in the friends list."` → `"both"`.

### Test in game
- Online WoW friend, Battle.net friend in WoW, one in another game, offline
  friend: each row correct, nothing breaks.
- Switch off live: rows go back to Blizzard's look without a reload.
- Forever: if the hook global does not exist, the tab still shows and says
  "Not available in this client" (`AddNote`), no error.

---

## 5. Delves Auto-Power → Quality of Life, Automation tab

**File:** `Modules\OxedModules\QualityOfLife\Automation.lua` (+ DEFAULT in `QualityOfLife.lua`).

### Design
- New DEFAULT `autoDelvePower = false`.
- Events while on: `PLAYER_CHOICE_UPDATE`.
- On the event: `C_Timer.After(0.2, Try)`. In `Try`:
  1. Bail if `InCombatLockdown()`.
  2. Bail unless in a delve: `C_DelvesUI` exists and the instance is a delve
     (`select(2, IsInInstance()) == "scenario"` and `C_PartyInfo.IsDelveInProgress
     and C_PartyInfo.IsDelveInProgress()`; check the exact name in this build,
     BuffReminder's `InDelve()` at line 198 already solves this: expose it or copy it).
  3. `local info = C_PlayerChoice.GetCurrentPlayerChoiceInfo()` (older name
     `GetPlayerChoiceInfo`); bail if nil.
  4. Count options that have a usable button: `#info.options == 1` and
     `info.options[1].buttons[1]` not disabled.
  5. `C_PlayerChoice.SendPlayerChoiceResponse(info.options[1].buttons[1].id)`;
     print `"Delve power taken: <name>"` once.
- **Risk:** `SendPlayerChoiceResponse` may be protected for addons. pcall does
  **not** hide the blocked-action report (see CLAUDE.md, `IsItemInRange`).
  So: test it in game on a dev build before release. If blocked, do not ship
  an automatic press; instead play a sound + glow the button (same as AutoQueue).
  Write the outcome into CLAUDE.md either way.
- Never pick when there are 2+ options; that is the player's call.

**Options:** in Automation's build: `"Take the delve power when only one is offered"`.
**Release note:** `"Quality of Life: in a delve, the power is taken for you when only one is offered."` → `"midnight"`.

---

## 6. Delver's Journey Bar → Experience Bar

**File:** `Modules\OxedModules\EasyExperienceBar\EasyExperienceBar.lua` (1175 lines).

Why here: it already draws a styled bar with test mode; a second, temporary
bar reuses the look. Reputations has no on-screen bar.

### Design
- New DEFAULTS: `journeyPopup = false`, `journeySeconds = 8` (slider 3–20),
  `journeySound = ""` (sound picker; empty = none).
- Find the season's faction: `C_DelvesUI.GetDelvesFactionForSeason()` → factionID
  (verify the name with `/dump`). Then `C_MajorFactions.GetMajorFactionData(id)`
  → `renownLevel`, `renownReputationEarned`, `renownLevelThreshold`.
  Cache the last value at login (out of combat).
- Events: `UPDATE_FACTION`, `MAJOR_FACTION_RENOWN_LEVEL_CHANGED`. Throttle to
  one read a second (the same reason as Reputations, line 367). In combat,
  remember "changed" and read on `PLAYER_REGEN_ENABLED` (renown figures can be
  secret in a fight; read through `pcall` + `issecretvalue`).
- When the earned value rose (or the level rose): show the pop-up bar.
  - A separate frame `OxedHubJourneyBar`, same width/texture as the XP bar,
    anchored above it when the XP bar is shown, otherwise at the XP bar's
    saved spot. Text: `"Delver's Journey 7 — 1,240 / 2,500 (+180)"`.
  - Fill animates from the old to the new value over 0.4 s on the **status bar
    value** (not the frame alpha), then holds `journeySeconds`, then fades.
  - On a level up, flash the border once and play `journeySound`.
- Works at max level even if the XP bar is hidden (`showMaxLevel` false) —
  delves are mostly an endgame thing; this is the main case.
- Test mode (`previewMode`) also shows the journey bar with fake numbers.
- `OnDisable` hides it and unregisters the two events.

**Card desc**: `"A sleek experience bar with quest XP, rested bonus and pace, plus a Delver's Journey pop-up. /oxexp"`
(check ≤100; update translations).
**Release note:** `"Experience Bar: a short progress bar when you gain Delver's Journey."` → `"midnight"`.

---

## 7. Housing Helpers → Quality of Life ("Housing" tab) + Teleports

**Files:** new `Modules\OxedModules\QualityOfLife\Housing.lua` (listed before
`QualityOfLife.lua` in the `.toc`), 6th tab in `TABS`. Teleports gets a "Home" entry.

Whole feature is **midnight only**: `if not C_Housing then` the tab shows a
note and nothing is hooked.

### 7a. Clock in the editor
- The house editor hides the minimap and its clock.
- DEFAULT `hClock = false`, `hClock24 = true`.
- When `HouseEditorFrame` exists (it may be load-on-demand: listen for
  `ADDON_LOADED` with the Blizzard housing addon name, or hook on
  `HOUSE_EDITOR_MODE_CHANGED` if that event exists; verify with `/etrace`),
  create a small frame parented to `HouseEditorFrame`, top centre, with a
  `FontString`, updated once a second by a ticker that runs only while shown.
  Show realm time (`GameTime_GetTime`) or local per the game's own clock setting.
- `OxedHub:Sign` not needed (it is not a window). `HideInPetBattle` not needed
  (parented to Blizzard's frame).

### 7b. Catalog search by vendor, zone or achievement
- **Investigate first** (half a day): what `C_HousingCatalog` returns per entry.
  `/dump C_HousingCatalog.GetCatalogEntryInfoByItem(itemID, true)` and look
  for a source field (`sourceText`, `sourceType`, `acquisitionInfo`).
  Secrets.lua line 167 already calls this API.
- If a source text exists: add a small search box (`SetAutoFocus(false)`) with a
  "Source" choice (Vendor / Zone / Achievement / Any) next to the catalog's own
  search in `HousingDashboardFrame`'s catalog page. Filter by walking the
  catalog entries, matching the source text case-insensitively, and feeding the
  result into the catalog's own filter if it has one (`C_HousingCatalog.SetSearchText`?
  verify), or showing our own list window (`OxedHubHousingSearch`, signed,
  Escape-closable) with icon, name, source, owned yes/no (`DecorOwned` from Secrets).
- If no source text is exposed: drop this part and say so in the release
  notes. Do not ship a hand-made data table without a generator script.

### 7c. Teleport Home
- **Investigate first**: how the game's own "Teleport to your house" works.
  Candidates: a spell in the spellbook (then it is a normal Teleports `spell`
  entry), or `C_Housing.TeleportHome(neighborhoodGUID, houseGUID, plotID)`
  (then it needs the player's house from `C_Housing.GetPlayerOwnedHouses()`
  and is probably protected → only a secure macro button can call it).
- Teleports: new group entry in the `hearth` group (`TeleportsData.lua`),
  `{ kind = "macro", macrotext = "...", name = "Teleport Home", icon = ... }`,
  shown only when the player owns a house. The button is already a secure
  action button: set `type = "macro"` + `macrotext`. Check that
  `Teleports.lua`'s `AddEntry` handles a `macro` kind; add it if not.
- Housing tab: a button **"Make a Teleport Home macro"**: `CreateMacro("OxHome", icon, body, nil)`
  out of combat only (`InCombatLockdown()` check), or `EditMacro` if it exists.
  Say in chat where it went (general macros) and that it can be dragged to a bar.

**Release note:** `"Quality of Life: a clock in the house editor, decor search by source, and a Teleport Home button and macro."` → `"midnight"`.

---

## 8. Small tooltip additions → Item Tooltips

**File:** `Modules\OxedModules\ItemTooltips\ItemTooltips.lua` (+ `ItemTooltipsData.lua` for the rep token list).
Hooks live in `InstallHooks()` (line 976); item lines are added in
`ProcessItem`. Each new line gets its own DEFAULT switch, shown in the
existing options window (or one of its `subWindows`).

### 8a. Quest items
- DEFAULT `showQuestItem = true`.
- When the tooltip's owner is a bag slot (`tooltip:GetOwner()` has `GetBagID`
  and `GetID`), `C_Container.GetContainerItemQuestInfo(bag, slot)` →
  `isQuestItem`, `questID`, `isActive`. QuestItemAlert (line 29) already does this.
- Lines: `"Starts: <quest name>"` (`C_QuestLog.GetTitleForQuestID`, may need
  `C_QuestLog.RequestLoadQuestByID` and a second hover) with a tag: green
  "done" (`IsQuestFlaggedCompleted`), yellow "in your log", white "not done".
  For a quest item that is not a starter: `"For: <quest name>"` from
  `C_QuestLog.GetQuestIDForQuestItem`? (verify) or skip.
- Move the shared bit (questID → name + state) into a small function
  `OxedHub.QuestItemState(questID)` defined in `ItemTooltips.lua` and used by
  QuestItemAlert, so the two never disagree. QuestItemAlert loads after? Check
  the `.toc` order; call it at run time only, never at file scope.

### 8b. Reputation tokens
- DEFAULT `showRepToken = true`.
- `ItemTooltipsData.lua`: `Data.REP_TOKENS = { [itemID] = { faction = id, amount = n }, ... }`.
  Start with Midnight's current tokens and the common Dragonflight/War Within
  ones; listed by hand with a comment per line naming the item. Keep it short.
- Fallback for unlisted items (English client only, `GetLocale() == "enUS"`):
  scan the tooltip's own lines (`data.lines[i].leftText`) for
  `"[Rr]eputation with (.-)[%.%s]"` and look the faction up by name in
  Reputations' known list if that module has data (`OxedHubDB.modules.reputations.known`),
  else skip.
- Line: `"Reputation: <faction> — Renown 14 (1,240 / 2,500)"` or
  `"Revered 4,200 / 21,000"`; `"Paragon cache waiting"` when so. Read through
  `C_Reputation.GetFactionDataByID` / `C_MajorFactions.GetMajorFactionData`,
  out of combat only (tooltips in combat: skip the line).
- With Reputations' per-character data available, add `"Best: <alt> Exalted"`
  for factions not shared by the warband.

### 8c. Unspent knowledge
- DEFAULT `showKnowledge = true`. Midnight only (`C_ProfSpecs`).
- Cache per character and profession on `TRADE_SKILL_SHOW`,
  `SKILL_LINES_CHANGED`, `TRAIT_CONFIG_UPDATED` and at login:
  `C_ProfSpecs.GetCurrencyInfoForSkillLine(skillLineID).numAvailable`
  → `settings.knowledge["Name-Realm"][skillLineID] = { n = 12, name = "Alchemy" }`
  (new table, built in BindSettings). Profession skill lines from
  `GetProfessions()` + `GetProfessionInfo`, then the expansion's child skill
  line via `C_TradeSkillUI.GetChildProfessionInfos()` (verify).
- Where it shows:
  1. On items that give knowledge (treatises, notebooks, "Knowledge" in the
     item's use text): `"Unspent: 12 Alchemy knowledge"`.
  2. On the profession buttons in the Professions book (hook
     `ProfessionsBookFrame` buttons' `OnEnter` with `HookScript`).
  3. Optional: alts with unspent points, one line each, Shift to show.

### 8d. Where a vendor sells it
- DEFAULT `showVendor = true`, `vendorLearn = true`.
- Learn as you go, no data file: on `MERCHANT_SHOW` (and `MERCHANT_UPDATE`
  once after), out of combat, read the vendor:
  `UnitGUID("npc")` → npcID (6th field of the GUID; plain out of combat),
  `UnitName("npc")`, `C_Map.GetBestMapForUnit("player")`,
  `C_Map.GetPlayerMapPosition(map, "player"):GetXY()`.
  For `i = 1, GetMerchantNumItems()`: `GetMerchantItemID(i)` →
  `vendors[itemID][npcID] = true` and `npcs[npcID] = { n = name, m = map, x = .4123, y = .5521, s = time() }`.
- Storage `settings.vendors` / `settings.vendorNpcs`, account-wide (vendors do
  not move per character). Cap: 6000 items; when over, drop the items whose
  vendors were seen longest ago. Never shared.
- Spread the scan: one merchant page per frame is fine (≤ 200 items); no burst problem (no server calls).
- Tooltip line: `"Sold by: Name — Zone (41.2, 55.2)"`, up to 2 vendors, the
  nearest first when on the same map. Hold Shift: up to 5.
- `/oxvendor <item link>` puts a map pin on the nearest known vendor through
  `OxedHub:SetMapPin` (never `C_Map.SetUserWaypoint` directly).
- Skip on the merchant frame itself (you are standing at it).

**Card desc**: `"IDs, aura info, collections, alts' counts, quest and rep items, knowledge and where vendors sell it."`
(check ≤100; update translations of the old desc).
**Release note:** `"Item Tooltips: quest items name their quest, rep tokens show your standing, unspent profession knowledge, and where a vendor you visited sells the item."` → `"both"`.

### Test in game
- Each line on/off from options; Shift variants.
- In combat: no new line errors (rep line skipped).
- Merchant learning survives reload; a second visit does not duplicate.
- Forever: knowledge line absent, nothing errors.

---

## 9. Delves Dashboard + Expansion Summary → new module "This Week"

**Files:** `Modules\OxedModules\ThisWeek\ThisWeek.lua` (window + module card),
listed in `OxedHub.toc` after Reputations, Currencies and GoldWQ.
`MAINLINE_ONLY` in `Core\ModuleAPI.lua` (or `client = "midnight"` in Register).

### Card
```lua
ModuleAPI:Register({
    id = "thisweek", name = "This Week", category = "character",
    added = 20261208, updated = 20261208, client = "midnight",
    desc = "Vault, delves, keys, factions, weekly tasks and raid lockouts in one window. /oxweek",
    OnOpen = function() Toggle() end,
    OnEnable = ..., OnDisable = ...,
})
```
DEFAULTS: `enabled = false`, `minimapButton = true`, section switches
`showVault`, `showDelves`, `showKeys`, `showFactions`, `showWeekly`,
`showLockouts` (all `true`), `allChars = false` (this character or all).
Per-character snapshots in `settings.chars["Name-Realm"]`, built in BindSettings.

### Window
New look (portrait window, like Dungeon Guide; see `RESTYLE.md`), named
`OxedHubThisWeekWindow`, `UISpecialFrames`, close button with the combat fix,
`OxedHub:Sign(f)` when built, logo space top-right kept free. Under ~700 high.
Left: sections as cards; right: a character dropdown when `allChars`.

### Sections and where the data comes from
1. **Great Vault** — `C_WeeklyRewards.GetActivities()` for each type
   (`Enum.WeeklyRewardChestThresholdType.Activities` (M+), `.Raid`, `.World` (delves)):
   three slots per row, `progress / threshold`, item level of each unlocked slot
   (`C_WeeklyRewards.GetExampleRewardItemHyperlinks(id)`). Call
   `C_WeeklyRewards.OnUIInteract()`? No: reading needs `WEEKLY_REWARDS_UPDATE`
   after login; request once with `C_MythicPlus.RequestMapInfo()`.
2. **Delves** — Gilded Stash progress (find the source: likely a UI widget or a
   spell description on the delves map; **investigate**: `/dump C_UIWidgetManager`
   for the stash widget id, or `C_DelvesUI` functions), bountiful delves today
   (`C_AreaPoiInfo` on the zone maps, pois whose atlas is the bountiful one),
   current Delver's Journey level (shared helper with item 6).
3. **Keys and shards** — Restored Coffer Keys, Coffer Key Shards and the
   season's crests as currencies: `C_CurrencyInfo.GetCurrencyInfo(id)` with
   `quantity`, `maxWeeklyQuantity`, `quantityEarnedThisWeek`. The currency IDs
   go in a small table at the top of the file. If Currencies is on, read its
   per-character totals for the alts view instead of keeping a copy.
4. **Factions and paragon** — this expansion's renown factions:
   `C_MajorFactions.GetMajorFactionIDs(LE_EXPANSION_LEVEL_CURRENT)` → renown,
   progress, paragon cache waiting (`C_Reputation.GetFactionParagonInfo`).
   Click opens Reputations (`ModuleAPI` open) when it is on.
5. **Weekly tasks** — GoldWQ's data (`OxedHub.GoldWQData`: weekly caches,
   special assignments) read with `C_QuestLog.IsQuestFlaggedCompleted`; plus
   a short list of the expansion's weekly quests in a table at the top of the file.
   Reuse, never copy, GoldWQ's quest lists.
6. **Raid lockouts** — `RequestRaidInfo()` on open, then on
   `UPDATE_INSTANCE_INFO`: `GetNumSavedInstances` / `GetSavedInstanceInfo`
   (DungeonGuide line 163 does the same), plus world bosses via
   `GetNumSavedWorldBosses`. Rows: name, difficulty, `progress/encounters`, reset in.

### Rules for this module
- Read everything **out of combat**; the window does not refresh in combat.
- Snapshot the current character on open, on `PLAYER_LOGOUT`, and on
  `WEEKLY_REWARDS_UPDATE`. Clear a character's weekly figures when the saved
  snapshot is older than the last weekly reset
  (`time() + C_DateAndTime.GetSecondsUntilWeeklyReset() - 7*86400`).
- Each section `pcall`s its reader; a failing one shows "—", never breaks the window.
- `/oxweek` slash command.

**Release note:** `"This Week: a new window with your vault, delves, keys and shards, factions and paragon, weekly tasks and raid lockouts."` → `"midnight"`.

---

## Order of work

Smallest and safest first, so each release has something finished:

| Release | Contents | Why this order |
|---|---|---|
| 2.4.97 | 2 Chat Filter notes + temp ignore, 1 Mail address book | Mostly built already; low risk |
| 2.4.98 | 3 Chat History, 4 Friends list | Self-contained, both clients |
| 2.4.99 | 8 Item Tooltips (quest, rep, vendor; knowledge last) | Tooltip-only, no protected calls |
| 2.5.0 | 6 Journey bar, 5 Auto-Power (only if not blocked), 9 This Week | Midnight features, share the delve helpers |
| 2.5.1 | 7 Housing | Needs the most in-game investigation |

### In-game checks needed before writing code (not knowable from here)
1. `SendPlayerChoiceResponse` allowed for addons? (item 5)
2. Exact friends-list hook global in retail and Forever. (item 4)
3. `C_DelvesUI` faction-for-season and Gilded Stash source. (items 6, 9)
4. Catalog entry source field; Teleport Home mechanism. (item 7)
5. `GetMessageInfo` returns the chat type on both clients. (item 3)

Each answer should go into CLAUDE.md under "Traps" if it turns out to be a trap.

### Every release
- Version via the version script, `Release x.y.z: ...` commit, tag push
  (packager uploads). Release notes per feature with their client field.
- Translations: Russian for every new string; grep for each changed `desc`.
- `updated =` bumped on every touched card.
