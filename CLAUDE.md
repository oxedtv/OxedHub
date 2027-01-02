# OxedHub — notes for whoever edits this next

A World of Warcraft addon. Installed copy lives in the retail AddOns folder and
is also the git checkout of `github.com/oxedtv/OxedHub` (branch `main`).

There is no Lua interpreter on the machine this is usually edited from, so
**nothing here is syntax-checked before it ships**. Read carefully, and expect
the player to be the first one to run the code. Errors show up in their Lua
error window, and the line numbers in that report are the fastest way in.

## Ground rules

- **Never mention Claude** (or any AI tool) anywhere: not in code, comments,
  the What's New notes, commit messages, tags or the repo. No Co-Authored-By
  lines.
- Every release note says which client it is for: the third field of a
  `WhatsNew.RELEASES` line is `"midnight"`, `"forever"` or `"both"`.

- Load order is `OxedHub.toc`, top to bottom. A new file does nothing until it
  is listed there. `Core\Loader.lua` must stay first.
- A file that throws while loading takes **every file listed after it** down
  with it. This is why nothing fires events at load time.
- Forward-declare a local before anything references it. Assigning a `local
  function` to a table field above its definition stores `nil`, silently.
- ActionHub is five files in `Modules\ActionHub\` (data, nodes, the hubs on
  screen, the settings tab, the slot picker list), listed at the top of
  `ActionHubData.lua`. A function one file needs from another goes through
  `ActionHub._private`: set at the end of the file that defines it, taken at
  the top of the file that uses it. Only functions; a local holding state
  stays in the one file that changes it.
- Group Finder is six files the same way, listed at the top of
  `GroupFinderData.lua` and joined by `OxedHub.GroupFinder._private`. Its
  settings reach each file through `Private.OnSettings`, and the files tell
  each other about changes with `Private.On` / `Private.Tell`.
- Players update with the game running, and a `/reload` may not load files that
  are new in the `.toc`. An old file that starts to need new ones returns early
  when they are missing, as the top of `GroupFinder.lua` does.

## Traps that have already cost time

### Aura data is secret in combat

`C_UnitAuras` reads come back **empty at random** while in combat, even when
the aura is really there. Any code shaped like "it is gone, reset the state"
will flap: one bad read clears the state, the next good read looks like a fresh
aura, and the sound plays again. Several times per cast.

`Modules\Triggers\Bloodlust.lua` handles this by requiring a run of empty reads
(`CLEAR_AFTER_MISSES`) plus a minimum time between announcements
(`MIN_REFIRE`). **Do not "simplify" either of them away.** Copy the pattern for
any new aura trigger that polls.

### Channelled spells fire "cast succeeded" on every tick

`UNIT_SPELLCAST_SUCCEEDED` arrives once **per tick** of a channel — Arcane
Missiles, Penance, Fists of Fury, Mind Flay are four or five events for one
press. A short dedup window does not catch them, because the ticks are further
apart than the window.

`Core\Core.lua` tracks `OxedHub._activeChannel` from
`UNIT_SPELLCAST_CHANNEL_START` / `_STOP` and lets only the first tick through.
The channel start also clears `recentSpellCasts[spellID]` — without that, the
leftover entry from an earlier cast is mistaken for a tick and the spell goes
silent entirely. Both halves are needed.

### A cast rule must never match on "its aura is up"

`Triggers:ShouldTrigger` has a fallback that counts a rule as matched when the
rule's spell is currently an aura on the player. That is right for aura rules
and badly wrong for cast rules: a Spell Cast Success rule for a defensive
(Icebound Fortitude, Anti-Magic Shell) matched on **every** spell cast while
the buff was up, and played its sound each time. The fallback is now skipped
for `SPELL_EVENT_TYPES` and interrupt events, and `ProcessEvent` lets a rule
fire from a cast at most once per `CAST_REFIRE`. Keep both.

### Blizzard template names move between builds

`CreateFrame` with a template that does not exist in this client is an **error**,
not a `nil` return, so it cannot be tested for in advance. Ask for each
candidate inside `pcall` and keep a plain-frame fallback. See `CreateTabButton`
in `Modules\OxedModules\Attributes\Attributes.lua` — the tab template really did
have a different name than expected.

### Key binding names need two globals, not one

`BINDING_HEADER_<HEADER>` names the header, `BINDING_CATEGORY_<CATEGORY>` names
the category. Bindings.xml refers to both; missing either prints the raw key
(`OXEDHUB_CATEGORY`) in the game's panel. Both live at the top level of
`Modules\Toys\ToyDock.lua`, next to the `BINDING_NAME_*` entries — set those at
file scope, never inside a function, or a disabled module leaves its key unnamed.

### The module card clips long descriptions

`ModuleAPI` cards have a fixed height and no ellipsis handling, so `desc` in
`ModuleAPI:Register` must be short — roughly 100 characters — or it is cut off
mid-word. Put anything longer in the options window's `AddNote` instead.

### Chat filters run once per chat window, on possibly secret values

A function added with `ChatFrame_AddMessageEventFilter` is called for **every
chat window** that shows the line, so one message arrives three or four times.
Anything with a side effect — logging, counting repeats — must decide once per
`lineID` and hand every window the same answer (see `decisions` in
`Modules\OxedModules\ChatFilter\ChatFilter.lua`).

On 12.0 the text, the author, the line id and the GUID can each be a **secret
value**. Any string operation or comparison on one errors, so check
`issecretvalue` first and pass the line through untouched. A filter that throws
must return false: breaking chat is worse than letting spam through.

### Character stats are secret in combat too

`UnitStat`, crit, haste and the rest can come back as secret numbers in
combat, and comparing one is an error. Attributes' on-screen box updates in
combat, so it reads every stat inside `pcall` first and, if any read fails,
keeps the figures it already shows. Anything new that reads stats in combat
needs the same guard.

### Cooldown numbers are secret in a fight too

In combat, and between the pulls of a running key, `C_Spell.GetSpellCooldown`
answers with a secret `startTime` and `duration`, and `SetCooldown` refuses
those from an addon. `isActive` stays plain: test that one, then hand
`C_Spell.GetSpellCooldownDuration(spell)` to `SetCooldownFromDurationObject`
and `Show()` the swipe. For the global cooldown ask the icon's own spell (1.6 s
or less when the numbers are plain), not the dummy spell 61304, which Forever
may not have. `BuffReminder.lua` ("The global cooldown") does all of this.

### Plain unit questions answer with secrets in combat too

`UnitExists`, `UnitIsUnit`, `UnitAffectingCombat`, `UnitCanAttack`, `UnitName`
and `UnitClass` can all hand back a **secret** in combat, and `if value then`
on one is the error — testing it is what throws, not printing it. Ask through
a helper that returns true, false or nil ("cannot tell"), the way `Known` does
in `Modules\OxedModules\ThreatBar\ThreatBar.lua`, and decide what nil should
mean for that feature. Same for `UnitDetailedThreatSituation`: the tanking
flag, the status and the percentage are each secret in a fight.

### Show or hide on a secret with SetAlphaFromBoolean, not an if

Whether an enemy cast can be interrupted (`notInterruptible` from
`UnitCastingInfo` / `UnitChannelInfo`) is a secret in combat: Lua cannot read
or compare it. Guessing it from a castbar's shield is wrong whenever no castbar
is visible. Hand the secret to `frame:SetAlphaFromBoolean(secret, 0, alpha)`
and the game hides the frame itself. Two consequences, both seen in KickBar:

- **Nothing on that frame may animate its own alpha.** An Alpha animation on
  the frame drives its alpha while playing and overrides the secret, flashing
  the frame when it should be hidden. Animate child textures instead — their
  alpha multiplies the frame's.
- **Sounds cannot follow the secret.** Playing one is a decision Lua has to
  make, so a sound tied to "interruptible" can only ever use a best guess.

### UIPanelCloseButton does not close in combat

The template's own click goes through `HideUIPanel`, which is blocked in
combat, so the X does nothing until the fight ends (Escape still works).
Every close button made from it needs
`close:SetScript("OnClick", function() frame:Hide() end)`.

### Anchor list rows with TOPLEFT and TOPRIGHT

`LEFT` and `RIGHT` pin a frame's **vertical centre**. Adding a `TOP` point to a
row that already has them gives it two opinions about where it sits, and rows
drift toward the middle of the list. Clear the points and use `TOPLEFT` +
`TOPRIGHT` with the row's offset.

### Pet battles hide OxedHub's frames

`Core\PetBattleHide.lua` hides, for the length of a pet battle, every shown
UIParent child named `OxedHub*` / `OxedRing*` / `OxMythicLooter*` / `MemedOn*`
(except Escape-closable windows in `UISpecialFrames`), and shows them again
afterwards. An **unnamed** on-screen frame is invisible to it: pass it to
`OxedHub:HideInPetBattle(frame)` right after `CreateFrame`.

### Windows carry a small "OxedHub" signature

`Core\Signature.lua` puts a grey "OxedHub" under the bottom-right corner of
OxedHub's windows. Options windows get it from `CreateOptionsWindow`; named
`OxedHub*` / `OxMythicLooter*` windows (big enough, with a background) get it
from a sweep out of combat. An **unnamed** window needs
`OxedHub:Sign(frame)` after `CreateFrame`. Bars and icons are left alone.
A new-look (portrait) window also gets the OxedHub logo on its top bar,
always just left of the gear at TOPRIGHT: keep that 50px free, and call
`OxedHub:Sign(f)` when the window is built so the logo shows at once.
An options window (title bar and close X) gets a small logo inside, just
under the X: keep the right-most 40px of its first rows free.

### Friends list rows and saved chat

- Decorating the friends list (`FriendsDecor.lua`) hooks
  `FriendsFrame_UpdateFriendButton` and changes only the row's texts. Never call
  `FriendsList_Update` from OxedHub: the rows carry invite and summon buttons.
- Copy Chat puts saved lines back with `BackFillMessage`, so they land above the
  login messages and skip the chat filters. `|K...|k` Battle.net names die with
  the session: never save a line holding one. The saved lines are private and
  must never be listed in `SHARE_TABLES`.

### Never put a table in a module's DEFAULTS

`ModuleAPI` copies defaults key by key. A table value is copied **by
reference**, so the player's edits are written into `DEFAULTS` itself and every
character shares one list by accident. Create lists in a function after the
settings are bound.

## The profiler (/oxprofile)

`Core\Profiler.lua` loads **second**, right after the loader, and must stay
there. It names OxedHub's work three ways:

- **Methods** wrapped by name at login in `Instrument()` — events, rules,
  triggers, sounds, animations, icons. When adding a new place that does real
  work, add a `WrapMethod` line there rather than timing it by hand.
- **Script handlers**: `SetScript` is hooked on the frame types OxedHub uses, and
  OnUpdate / OnEvent handlers set from an OxedHub file are wrapped with the file
  and line. Protected frames are skipped — never remove that check.
- **Timers**: hot files start with
  `local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer`.
  Never replace the global `C_Timer`: every addon and Blizzard's own code would
  run through OxedHub and get tainted.

On a long frame it also asks the game's own `C_AddOnProfiler` which addons
were busy, lists the events that arrived (a frame with `RegisterAllEvents`,
registered only while recording), notes whether the garbage collector ran, and
files the hitch under one cause. Each wrapped call also counts the Lua memory
it made. Keep all of that on long frames or inside `active`: reading every
addon's metric every frame would cost more than it measures.

**Never create an EditBox without `SetAutoFocus(false)`**, and never one "just to
reach its methods". A new EditBox grabs keyboard focus immediately; an invisible
one locked the player's keyboard — no moving, no casting — until OxedHub was
disabled. The profiler's sample frames are hidden and exclude EditBox for this.

Every wrapper begins with `if not active then return fn(...) end`; keep it
first, so the profiler costs nothing while it is off. A wrapper must return
`fn`'s results unchanged — chat filters and event handlers depend on them.

## Writing a built-in module

`Modules\OxedModules\<Name>\<Name>.lua`, registered via `ModuleAPI:Register`.
Follow the existing ones (`AutoVendor`, `AutoBanker`, `CopyChat`, `Attributes`):

- **Modules ship switched off.** `DEFAULTS.enabled` is `false` in every one;
  players complained about modules acting without being asked. Nothing the
  module does may happen before `OnEnable` — build frames hidden, register
  events in `OnEnable`, and check `settings.enabled` in anything that runs
  earlier. `ModuleAPI:Register` turns off, once, any saved module the player
  never switched themselves (`playerSet` / `defaultOffSeen`) — do not remove it.
- `PLAYER_LOGIN` binds settings, then registers. Never touch `OxedHubDB` earlier.
- Settings live in `OxedHubDB.modules.<id>`; defaults are copied key by key, so
  a key added in a later version reaches players who already have saved data.
- A new module sets `added = YYYYMMDD` beside `updated`: that is what tags its
  card NEW rather than UPDATED and lights "NEW" on the Modules button until the
  page is opened (`modulesSeen`, "New and updated modules" in `Core\ModuleAPI.lua`).
- A module with a window of its own passes `OnOpen` to `ModuleAPI:Register`
  (usually `function() Toggle() end`): the card then shows an Open button and
  its icon breathes and opens the window on click. Options stay on the gear.
- `OnEnable` / `OnDisable` must actually start and stop the work — the module
  card toggles them live, with no reload.
- `category` must be one of the keys in `ModuleAPI.CATEGORIES`; anything else
  silently becomes `quests` (the old keys `general`, `pvp`, `inventory`, `interface`, `tools` are mapped by `OLD_CATEGORY`).
- Options windows come from `API:CreateOptionsWindow`: `AddCheckbox`, `AddSlider`,
  `AddChoice` (a button stepping through values), `AddColour` (config[key] = {r,g,b},
  built after binding), `AddSoundPicker` (play the choice with `API:PlaySound`),
  `AddModuleLinks` (buttons to related modules) and `AddNote`. Keep a window under
  about 700 high; split into a second window rather than run off the screen.
- Modules write their text in plain English and translate it with English-text
  keys (see Translations below), never named keys. The options-window builders
  (`CreateOptionsWindow`, `AddCheckbox`, `AddSlider`, `AddNote`, `AddChoice` and
  its choices, `AddSoundPicker`, `AddColour`, `AddModuleLinks`) translate their
  own text, so pass them plain English. The card shows `OxedHub.T(mod.desc)`:
  change a `desc` and its translation silently stops matching.

## Translations

Two kinds of key live in `OxedHub.L`:

- **Named keys** (`L["TAB_TRIGGERS"]`), defined in `ENLocalization.lua` and
  overridden per language.
- **English-text keys** (`L["Show on screen"]`). Nothing goes in the English
  file: `L` answers a missing key with the key itself. A language adds
  `L["Show on screen"] = "Показывать на экране"`. Most of the Russian file's
  second half is these. New player-facing text should be written this way.

Rules that keep this from breaking things:

- **Never wrap a value that is also compared or stored.** `"None"` is the
  stored "no sound" value and is compared in dozens of places, tab names go to
  `ShowTab("Triggers")`, and `CreateGenericPicker`'s first argument becomes a
  global frame name. Only wrap text that goes straight to the screen.
- `L` is filled at login, after every file has run. A table built at file scope
  holds English for good, so register it instead:
  `OxedHub:RegisterLocalizedTable(tbl, "label", "desc")`, and `ApplyLanguage`
  translates those fields in place (keeping the English in `_en_<field>`).
- Translate text held in a variable with `OxedHub.T(text)`: it passes nil,
  numbers and secrets through untouched. `L[secret]` is an error.
- The English text is the key, so editing an English string orphans its
  translations. Grep the language files for the old text when you change one.
- Format strings must keep their `%s` / `%d` in the same order, and colour codes
  must stay balanced.
- A text joined with `..` before it reaches a builder needs the whole joined text
  as its key; two halves as two keys are never asked for.
- The letters on Buff Reminder's icons ("Vers", "MH") have keys of their own,
  `L["Haste (icon)"]`: short words, as about five letters fit.

## The boss modules

`Modules\OxedModules\BossTimers\` holds a family of modules sharing one engine:

- `BossEngine.lua` follows `C_EncounterTimeline` and recognises each ability by
  its event's **duration** (the only plain field in a fight) against
  `BossData.lua`. It draws nothing; displays read `GetEvents()` and listen.
  Other modules add timed events with `AddCustomEvent` (Trash Timers does).
- Boss Timers (bars, and the per-ability settings every display shares, in
  `OxedHubDB.modules.bosstimers.abilities["<encounter>:<event>"]`), Boss Alerts,
  Boss Track, Boss Health, Trash Timers. Enemy Casts and Party Interrupts sit
  beside them and are linked from their options.
- `BossData.lua` and `TrashData.lua` are generated; never edit by hand. Never
  name where the data came from anywhere in the addon or the repo.
- An unrecognised event's name and icon are **secret**: hand them to
  SetText / SetTexture only. `ev.name or ""` is already an error.

## Dungeon Guide (Forever)

`Modules\OxedModules\DungeonGuide\` lists Forever's dungeons and raids. Forever's
own journal is empty, so bosses and loot come from three places:

- `ForeverGuide.lua`, generated by `scripts\gen-forever-guide.py` from a source
  addon folder: every dungeon (originals too), bosses, loot with drop chances,
  boss spells and tactics, tips, entrance directions per faction and trash.
  Shown in the Tactics sheet beside the page. Never edit by hand; only English
  text is kept (lines with Chinese are dropped by the script).
- The Best in slot tab (`DrawBis`) walks the dungeons in level order and scores
  their loot with Leveling Finds' weights through `OxedHub.LevelingFindsGear`
  (defined in `LevelingFinds.lua`, works with that module off). Change the
  scoring there, not in a second copy.
- `ForeverLoot.lua`, generated by `scripts\gen-forever-loot.py`: only Forever's
  **new** dungeons and raids (the player's own tables). Never edit by hand.
- AtlasLoot Forever, read at run time while it is installed, for the original
  dungeons. Those lists are OpenSource: copy them into OxedHub.

## Group Finder (Forever)

`Modules\OxedModules\GroupFinder\` puts the game's listings and the group
posts from chat in one list, with one button per row.

- `C_LFGList.Search`, `CreateListing`, `UpdateListing` and a post to a channel
  need a real click or key press. Never search from a timer or an event: every
  click in the window ends in `SearchIfStale()` instead. The clicks that list,
  delist or post do not, so that one click never makes two such calls.
- The list never moves under the mouse: new rows wait until it leaves
  (`Rebuild`). A menu is closed by the game as soon as its owner is hidden, so a
  row's menu belongs to the list, and the filters stay open under Presets.
- Chat is read by word lists in English and Russian (`GroupFinderChat.lua`).
  Try a new word on ordinary lines too ("need Linen Cloth" is no group), and
  both ways round: "healer LF SFK" is a player, "LF healer SFK" is a group.
- What goes to other players (posts, whispers) stays English in every language.
- `hidden` holds players' names and `charPicks` their GUIDs: neither may ever be
  listed in `SHARE_TABLES`.
- `OxedHub.GroupFinder:OpenFor(name, mapID)` opens it on one dungeon: from a
  click, and after asking `IsOn()`. The Dungeon Guide's Find a group does.

## Sending items to the server

Deposits, sales and other per-slot actions must go out **spaced** (see
`AutoBanker`'s `STEP`), not in one burst — a burst is partly dropped and the
dropped items give no error. Re-check each slot's `itemID` immediately before
acting on it: bags shift underneath a run as things stack and sort.

### Entering a dungeon when the group is ready is refused for addons

`AcceptProposal` is protected. Every route to it raises ADDON_ACTION_BLOCKED:
our own SecureActionButton, a `:Click()` on Blizzard's Enter button, or the
call itself — the stack ends in `AcceptProposal` either way and the player
gets the error. `Modules\OxedModules\AutoQueue\AutoQueue.lua` now only plays a
sound and says so in chat. Never add an automatic press back.

Role checks are different: `CompleteLFGRoleCheck(true)` is allowed and works.

### Teleporting to a house, and a delve's lone power

`C_Housing.TeleportHome` is restricted: only a secure button may call it. The
game's `SecureActionButtonTemplate` has the type `teleporthome` for it; aim one
with `OxedHub.Housing:Aim` (`QualityOfLife\Housing.lua`), out of combat.

`C_PlayerChoice.SendPlayerChoiceResponse` (Automation's delve power) carries no
restriction in the game's own documentation, but **has not been proven in the
game**. If it is refused, the blocked action is caught, remembered for that
build (`lastDelveRefused`) and a sound is played instead. Never drop that.

### Some popups cannot be accepted for the player

Auto Confirm (`AutoDelete.lua`) presses Accept on game popups. A popup whose
Accept calls a protected function is blocked when an addon presses it: the
"use this item and it binds" popup (`USE_BIND`) runs `ConfirmBindOnUse` and
raised ADDON_ACTION_FORBIDDEN every time. Replacing an enchant
(`REPLACE_ENCHANT`, `TRADE_REPLACE_ENCHANT`) is protected too: the press closed
the popup and the enchant was never applied. Keep such popups out of `RULES`.

### IsItemInRange is protected in combat

`C_Item.IsItemInRange` (and the old global) raise ADDON_ACTION_BLOCKED when an
addon calls them in combat, **even inside `pcall`**: pcall stops the error,
not the blocked-action report. ActionHub's range tint asks only while
`InCombatLockdown()` is false. Spell range (`C_Spell.IsSpellInRange`) is fine.

The block is for **friendly** units (CheckInteractDistance too). On a unit
`UnitCanAttack` plainly calls an enemy both still work in combat, and Quality of
Life's Target Range needs them there: with spells alone its number hardly moved
in a fight. Never guess "enemy" from a secret answer.

### C_UnitAuras.AddAuraSound is refused for addons

Every call so far has raised ADDON_ACTION_BLOCKED, in or out of combat. It
used to be probed once per OxedHub version + game build, which meant every
release produced a fresh blocked-action error for every player. It is now
treated as refused from the start (`nativeSoundUnavailable = true` in
`Modules\Triggers\SelfAura.lua`); only the Debug page's "Retry aura sound"
button asks the client, and a yes is saved per build. All five PvP trigger
files check `Triggers:IsSelfAuraNativeBlocked()` before calling it. Never add
an automatic probe back.

### Map pins, quest tracking and opening the map wait for the end of combat

`C_Map.SetUserWaypoint` / `ClearUserWaypoint`, `C_SuperTrack.SetSuperTracked*`,
`OpenWorldMap`, `ToggleWorldMap` and `WorldMapFrame:SetMapID` make the map
refresh its pins inside our call. A new pin runs `SetPassThroughButtons`,
protected in combat, so the player got ADDON_ACTION_BLOCKED naming OxedHub
(QuestDataProvider → AcquirePin → CheckMouseButtonPassthrough). Never call
them directly: use `OxedHub:SetMapPin`, `ClearMapPin`, `TrackQuest` and
`ShowWorldMap` from `Core\MapPins.lua`, which hold the request until
PLAYER_REGEN_ENABLED in combat.

### More things refused or secret (2.4.50 reports)

- `C_PvP.SetWarModeDesired` is forbidden to addons. Player Frame's War Mode
  button only opens the talents window, where the game's own switch is.
- `GetPoint` on Blizzard's unit frame regions can return **secret** points,
  and handing those back to `SetPoint` is an error. Unit Frames and Player
  Frame only move a region whose points read back plain (`Remember` returns
  true), and restore inside `pcall`.
- A `|` in `SendChatMessage` text is an "Invalid escape code" and the whole
  line is refused. Join chat lines with commas or `/`.
- `SetRaidTarget` is protected: from addon code it was forbidden even before the
  key started, and a once-per-build guard still left repeated reports. MythicLooter's
  automatic role marks were removed. Never add an automatic call back; only a
  secure button the player presses could do it.
- MythicLooter's party line during a key (`SendChatMessage` "PARTY") can be blocked
  too and uses the `Refusable` wrapper in `run_tracker.lua` (`chatRefusedBuild`).
- MythicLooter's window holds secure teleport buttons, so it is protected:
  `RefreshSize` waits for the end of combat.

### Dynamic audio switching and sound handles in combat

`PlaySoundFile(path, channel)` and `PlaySound(id, channel)` return `willPlay, soundHandle`.
To switch sound tracks dynamically in combat (e.g. switching heartbeat pulse at
35% HP or cutting to a death sound without audio overlap):
- Store `activeSoundHandle` returned by `PlaySoundFile`.
- Call `StopSound(activeSoundHandle, fadeMs)` before playing a new track. This
  cuts off the running audio stream immediately instead of queuing or overlapping.
- Audio APIs (`PlaySoundFile`, `StopSound`) and player health (`UnitHealth("player")`)
  are completely unprotected and safe to call during `InCombatLockdown()`.
- Pair health percentage checks with `_G["LowHealthFrame"]:IsShown()` to stay in sync
  with Blizzard's native low-health screen pulse.
- Always guard audio triggers with a debounce/cooldown window and auto-stop
  timers (`C_Timer.After`) so fluctuating HP around thresholds does not stutter
  or spam sound.

### Secret boolean values and UnitCastingInfo in tainted execution

In WoW 12.0 / Retail, when execution is tainted (e.g. following `TargetNearestEnemy`,
secure macro clicks, or action bar presses), `UnitCastingInfo` / `UnitChannelInfo`
return `notInterruptible` as a `<secret boolean>`.
- Any boolean test in Lua (`if val`, `not val`, `val or false`, `val and true`)
  raises a fatal Lua error:
  `attempt to perform boolean test on local 'notInterruptible' (a secret boolean value, while execution tainted by 'OxedHub')`
- You can store/assign it (`a = notInterruptible`), but NEVER test its truthiness
  outside of `pcall`.
- Wrap the test inside `pcall(function() if notInterruptible then isShielded = true end end)`:
  if `pcall` fails, the value is secret.
- When secret, pass it directly to C widget helpers like
  `frame:SetAlphaFromBoolean(val, falseAlpha, trueAlpha)` and fall back to visible
  UI textures (`TargetFrameSpellBar.BorderShield:IsVisible()`) for Lua-side logic.


## Sounds and animations live in the packs (since 1 December 2026)

`Media\Sound\` keeps only `Effects\`, and `Media\Animations\` only the two
Hello sheets; everything else is in `OxedHub_SoundsPack` / `OxedHub_AnimationsPack`,
which mirror the old folders file for file. Saved triggers and
`GeneratedSoundCatalog.lua` still name the old OxedHub paths on purpose:

- Every path into those folders must pass through `OxedHub.PackPath(path)`
  right before `PlaySoundFile` / `SetTexture`. A texture set straight from
  `anim.tgaPath` shows nothing once the file is gone, pack or no pack.
- `OxedHub.PackMissing(path)` says whether a path cannot play (moved, pack
  absent); players and pickers use it to skip the entry, and
  `OxedHub.SayPackMissing` says so in chat once a session.
- The kept set is `KEPT_SOUND_FOLDER` / `KEPT_ANIMATIONS` in `Modules\Sounds.lua`.

## Sharing a module's settings

The icon on a module card opens `Share:ShowModuleShare` (`Modules\ProfileShare.lua`):
a string to copy, a chat link through the usual share transfer, and paste-to-import.
A module's saved table also holds private data (whispers, contacts, alts' bags,
history), so `ShareableKey` in `Core\ModuleAPI.lua` shares plain values but a
**table only when listed** in `SHARE_TABLES` or the module's own `shareTables`.
A new list worth sharing must be added there; never list anything naming players.
`enabled` is never imported, and the filter runs again on the receiving end.

"Share all modules" on the Modules page opens the same window with no module and
uses scope `modules`: the same filter per module, no chat button. On/off travels
unless the exporter unticks it, and the confirmation lists every module it switches.
Favourites travel with it too, and an import only adds stars, never removes one.
A module the import switches on or stars also joins the player's wizard pick, or it
would run without a card. A plain value holding a player's name goes in `SHARE_NEVER`.
Only `OxedHubDB.modules.<id>` is shared: a module keeping its settings anywhere else
(MythicLooter does) shares nothing but its on/off.

New modules and the wizard's pick: once a player has picked, the Modules page lists
only the pick, so a module added later is announced by the wizard's list instead
(`CountNewLeftOut`, `SeenInWizard` in `Core\ModuleAPI.lua`; "New modules" heading in
`UI\Wizard.lua`). Opening the page must not mark such a module seen.

## Two clients, one folder

`_forever_\Interface\AddOns\OxedHub` is a junction to the retail folder, so WoW
Forever (Interface 16001) runs these same files; editing here changes both, and
deleting that folder from Explorer can follow the link. Saved settings stay apart in each client's `WTF`.
The list of versions is on the `## Interface` line of the one `.toc`. Where the
clients differ, test for the API (`if C_EncounterTimeline then`), not the version;
the build number is `select(4, GetBuildInfo())`. A call to a missing API at file
scope takes down every file after it, on that client only.

A module that makes no sense off the main game goes in `MAINLINE_ONLY` in
`Core\ModuleAPI.lua`. That stops registration only: anything starting itself at
load (XML frames, event frames) also needs `OxedHub.IsMainline`, as
MythicLooter's `ui\bootstrap.lua` does. A Forever-only module goes in
`FOREVER_ONLY` beside it. Those two lists (or `client = "midnight"/"forever"`
in the Register table) are what put the MIDNIGHT / FOREVER tag on the module
card (`ModuleAPI:GetClient`). Modules for both clients get no tag.

The four media packs (`OxedHub_GamingPack`, `_MemePack`, `_SoundsPack`,
`_AnimationsPack`) are junctioned into Forever the same way and list 16001 in
their own `.toc`. They are not in this repo.
