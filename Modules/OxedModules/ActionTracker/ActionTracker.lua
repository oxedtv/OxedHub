-- ============================================================================
-- Action Tracker (built-in OxedHub module)
-- A row of the spells you just used, newest first. A cast you lost (moved,
-- were kicked, pressed something else) is crossed out, a channel cut short is
-- tinted, and the time you stood idle after a global cooldown ended is written
-- over the spell that ended it. Good for practising a rotation on a dummy.
--
-- Channels report "cast succeeded" on every tick (see CLAUDE.md), so a tick of
-- the channel in progress is never a new action here.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local History = OxedHub.SpellHistory   -- every cast of the last fights, and their window

local DEFAULTS = {
    enabled        = false,  -- off until the player switches it on (see ModuleAPI:Register)
    count          = 8,      -- icons in the row
    size           = 36,     -- icon size
    newest         = "left", -- "left", "right", "top" or "bottom": where the newest spell sits
    spacing        = 4,      -- pixels between icons
    bgAlpha        = 35,     -- background behind the row, in percent; 0 hides it
    opacity        = 100,    -- the whole row, in percent
    borders        = true,   -- a thin border round each icon (coloured for lost casts)
    fadeOlder      = true,   -- older icons a little paler
    gapFont        = "small",-- "small", "normal" or "large": the idle-time numbers
    showGaps       = true,   -- idle time after a global cooldown, over the next spell
    gapWarn        = 0.3,    -- seconds of idle time shown in red
    spellbookOnly  = true,   -- leave out items and hidden spells
    fadeOut        = true,   -- hide the row a while after the last spell, out of combat
    fadeAfter      = 8,      -- seconds before it hides
    summary        = true,   -- one line in chat at the end of a fight
    minimapButton  = true,   -- the icon at the minimap
    locked         = false,  -- unlocked: the row can be dragged
    point = nil, relPoint = nil, x = nil, y = nil,
}

local settings          -- OxedHubDB.modules.actiontracker, bound at login
local running = false
local optionsWindow
local minimapIcon         -- ModuleAPI:MinimapButton, made at login
local frame

local PREFIX = "|cff00ff00OxedHub:|r "
local GCD_SPELL = 61304          -- the global cooldown's own spell
local IGNORE = { [6603] = true, [75] = true }   -- Auto Attack, Auto Shot
local MAX_GAP = 5                -- longer than this is a pause, not a gap

local entries = {}       -- newest first: { spellID, icon, state, gap, at }
local currentCast        -- { guid, spellID, entry } for a cast with a cast time
local channel            -- { spellID, entry, endTime } while channelling
local freeAt             -- when the player could next have pressed something
local fight              -- numbers for the summary while in combat

local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- ── Reading the game ────────────────────────────────────────────────────────

local function GCDEnd()
    if not (C_Spell and C_Spell.GetSpellCooldown) then return nil end
    local ok, info = pcall(C_Spell.GetSpellCooldown, GCD_SPELL)
    if not ok or type(info) ~= "table" then return nil end
    local start, duration = Plain(info.startTime), Plain(info.duration)
    if type(start) ~= "number" or type(duration) ~= "number" or duration <= 0 then return nil end
    return start + duration
end

local function Texture(spellID)
    local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
    if not get then return nil end
    local ok, icon = pcall(get, spellID)
    return ok and Plain(icon) or nil
end

local function Known(fn, id)
    if not fn then return false end
    local ok, known = pcall(fn, id)
    return ok and Plain(known) == true
end

local function OwnSpell(spellID)
    if Known(IsPlayerSpell, spellID) or Known(IsSpellKnownOrOverridesKnown, spellID) then return true end
    if C_SpellBook and Known(C_SpellBook.IsSpellInSpellBook, spellID) then return true end
    -- A talent can turn a spell into another; the base one is what is known.
    if FindBaseSpellByID then
        local ok, base = pcall(FindBaseSpellByID, spellID)
        base = ok and Plain(base)
        if base and base ~= spellID and (Known(IsPlayerSpell, base) or Known(IsSpellKnownOrOverridesKnown, base)) then
            return true
        end
    end
    return false
end

-- Crafting is no part of a rotation. The cast bar says which casts are crafts;
-- that is remembered, since the success report comes without it. A craft with
-- no cast time is known from the recipe book.
local crafts = {}

local function NoteCraft(spellID)
    if not spellID or crafts[spellID] then return end
    local ok, _, _, _, _, _, isTradeSkill, _, _, barSpell = pcall(UnitCastingInfo, "player")
    -- The bar may be another spell's: an instant pressed while crafting.
    local craft = ok and Plain(isTradeSkill) == true and Plain(barSpell) == spellID
    if not craft and not InCombatLockdown() and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local found, recipe = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
        craft = found and type(recipe) == "table" and Plain(recipe.learned) == true
    end
    if craft then
        crafts[spellID] = true
        History:Forget(spellID)   -- written down before it was known for a craft
    end
end

local function Wanted(spellID)
    if not spellID or IGNORE[spellID] or crafts[spellID] then return false end
    if not Texture(spellID) then return false end
    if settings.spellbookOnly and not OwnSpell(spellID) then return false end
    return true
end

-- ── The row ─────────────────────────────────────────────────────────────────

local icons = {}

local function SavePosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    settings.point, settings.relPoint, settings.x, settings.y = point, relPoint, x, y
end

local GAP_FONTS = { small = "NumberFontNormalSmall", normal = "NumberFontNormal", large = "NumberFontNormalLarge" }

local function Vertical() return settings.newest == "top" or settings.newest == "bottom" end

local function ApplyLock()
    if not frame then return end
    local unlocked = not settings.locked
    frame:EnableMouse(unlocked)
    -- Unlocked, a faint background stays even at 0, so there is something to drag.
    local alpha = (tonumber(settings.bgAlpha) or 35) / 100
    if unlocked then alpha = math.max(alpha, 0.2) end
    frame.bg:SetColorTexture(0, 0, 0, alpha)
    frame.bg:SetShown(alpha > 0)
    frame.hint:SetShown(unlocked)
    frame:SetAlpha((tonumber(settings.opacity) or 100) / 100)
end

local function BuildFrame()
    if frame then return frame end
    frame = CreateFrame("Frame", "OxedHubActionTracker", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints()
    frame.bg:SetColorTexture(0, 0, 0, 0.35)
    frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.hint:SetPoint("BOTTOM", frame, "TOP", 0, 14)
    frame.hint:SetText(L["Action Tracker: drag to move, lock it in Options"])
    if settings.point then
        frame:SetPoint(settings.point, UIParent, settings.relPoint or settings.point, settings.x or 0, settings.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, -220)
    end
    frame:Hide()
    return frame
end

local function GetIcon(index)
    if icons[index] then return icons[index] end
    local b = CreateFrame("Frame", nil, frame)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetColorTexture(0, 0, 0, 1)
    b.cross = b:CreateTexture(nil, "OVERLAY")
    b.cross:SetPoint("CENTER")
    b.cross:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    b.gap = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icons[index] = b
    return b
end

local function Layout()
    if not frame then return end
    local size = settings.size or 36
    local count = settings.count or 8
    local spacing = tonumber(settings.spacing) or 4
    local step = size + spacing
    local vertical = Vertical()
    local length = count * step - spacing + 8
    -- Room for the idle-time numbers: above the icons, or beside them.
    local room = settings.showGaps and (vertical and 34 or 16) or 0
    if vertical then
        frame:SetSize(size + 8 + room, length)
    else
        frame:SetSize(length, size + 8 + room)
    end
    local gapFont = GAP_FONTS[settings.gapFont] or GAP_FONTS.small
    for index = 1, math.max(count, #icons) do
        local entry = entries[index]
        local b = icons[index]
        if entry and index <= count then
            b = GetIcon(index)
            b:SetSize(size, size)
            b:ClearAllPoints()
            local reversed = settings.newest == "right" or settings.newest == "bottom"
            local slot = reversed and (count - index) or (index - 1)
            b.gap:ClearAllPoints()
            if vertical then
                b:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -(4 + slot * step))
                b.gap:SetPoint("LEFT", b, "RIGHT", 4, 0)
            else
                b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4 + slot * step, 4)
                b.gap:SetPoint("BOTTOM", b, "TOP", 0, 2)
            end
            b.gap:SetFontObject(gapFont)
            b.border:SetShown(settings.borders ~= false)
            b.tex:SetTexture(entry.icon)
            b.cross:SetSize(size * 0.8, size * 0.8)
            b.cross:SetShown(entry.state == "interrupted")
            if entry.state == "interrupted" then
                b.tex:SetVertexColor(0.6, 0.35, 0.35)
                b.border:SetColorTexture(0.8, 0.1, 0.1, 1)
            elseif entry.state == "clipped" then
                b.tex:SetVertexColor(1, 0.85, 0.5)
                b.border:SetColorTexture(0.9, 0.7, 0.1, 1)
            elseif entry.state == "cast" or entry.state == "channel" then
                b.tex:SetVertexColor(0.8, 0.8, 0.8)
                b.border:SetColorTexture(1, 1, 1, 1)
            else
                b.tex:SetVertexColor(1, 1, 1)
                b.border:SetColorTexture(0, 0, 0, 1)
            end
            -- Older icons fade a little, so the eye finds the newest.
            b:SetAlpha(settings.fadeOlder ~= false and (1 - (index - 1) / (count * 1.6)) or 1)
            if settings.showGaps and entry.gap then
                b.gap:SetText(("%.1f"):format(entry.gap))
                if entry.gap >= (settings.gapWarn or 0.3) then
                    b.gap:SetTextColor(1, 0.3, 0.3)
                else
                    b.gap:SetTextColor(0.75, 0.75, 0.75)
                end
                b.gap:Show()
            else
                b.gap:Hide()
            end
            b:Show()
        elseif b then
            b:Hide()
        end
    end
end

local lastActionAt = 0

local function ScheduleFade()
    if not settings.fadeOut then return end
    local stamp = lastActionAt
    C_Timer.After((tonumber(settings.fadeAfter) or 8) + 0.1, function()
        if not running or stamp ~= lastActionAt or not frame then return end
        if InCombatLockdown() or not settings.locked then return end
        frame:Hide()
    end)
end

local function Show()
    BuildFrame()
    ApplyLock()
    Layout()
    frame:Show()
end

-- ── Recording ───────────────────────────────────────────────────────────────

local function UpdateFreeAt(castEnd)
    local now = GetTime()
    local candidate = math.max(GCDEnd() or now, castEnd or now)
    if not freeAt or candidate > freeAt then freeAt = candidate end
end

local function Add(spellID, state)
    local now = GetTime()
    local gap
    if freeAt then
        local idle = now - freeAt
        if idle > 0.05 and idle < MAX_GAP then gap = idle end
    end
    -- Out of combat a gap is only waiting around; it says nothing.
    if not InCombatLockdown() then gap = nil end

    local entry = { spellID = spellID, icon = Texture(spellID), state = state, gap = gap, at = now }
    table.insert(entries, 1, entry)
    local keep = math.max(settings.count or 8, 1)
    while #entries > keep do table.remove(entries) end

    if fight then
        fight.actions = fight.actions + 1
        if gap then
            fight.gaps = fight.gaps + gap
            if gap >= (settings.gapWarn or 0.3) then fight.longGaps = fight.longGaps + 1 end
        end
    end
    entry.line = History:Add(spellID, state, gap, now)
    lastActionAt = now
    Show()
    ScheduleFade()
    return entry
end

local function Finish(entry, state)
    if not entry then return end
    entry.state = state
    History:SetState(entry.line, state)
    if state == "interrupted" and fight then fight.lost = fight.lost + 1 end
    if state == "clipped" and fight then fight.clipped = fight.clipped + 1 end
    Layout()
end

local function CastEnd(info)
    local ok, _, _, _, _, endMS = pcall(info, "player")
    endMS = ok and Plain(endMS)
    return type(endMS) == "number" and endMS / 1000 or nil
end

local handlers = {}

handlers.UNIT_SPELLCAST_START = function(castGUID, spellID)
    NoteCraft(spellID)
    if not Wanted(spellID) then return end
    local entry = Add(spellID, "cast")
    currentCast = { guid = castGUID, spellID = spellID, entry = entry }
    UpdateFreeAt(CastEnd(UnitCastingInfo))
end
handlers.UNIT_SPELLCAST_EMPOWER_START = handlers.UNIT_SPELLCAST_START

handlers.UNIT_SPELLCAST_SUCCEEDED = function(castGUID, spellID)
    if not spellID then return end
    -- A tick of the channel in progress, or the channel's own start report.
    if channel and channel.spellID == spellID then return end
    if currentCast and ((castGUID and castGUID == currentCast.guid) or currentCast.spellID == spellID) then
        Finish(currentCast.entry, "done")
        currentCast = nil
        UpdateFreeAt()
        return
    end
    if not currentCast then NoteCraft(spellID) end
    if not Wanted(spellID) then return end
    Add(spellID, "done")
    UpdateFreeAt()
end

handlers.UNIT_SPELLCAST_INTERRUPTED = function(castGUID, spellID)
    if currentCast and ((castGUID and castGUID == currentCast.guid) or currentCast.spellID == spellID) then
        Finish(currentCast.entry, "interrupted")
        currentCast = nil
        freeAt = GetTime()
    end
end

-- A cast stopped without a report of why (cancelled, jumped): if no success
-- follows a moment later, it was lost.
handlers.UNIT_SPELLCAST_STOP = function(castGUID, spellID)
    local cast = currentCast
    if not cast or not ((castGUID and castGUID == cast.guid) or cast.spellID == spellID) then return end
    C_Timer.After(0.15, function()
        if currentCast == cast and cast.entry.state == "cast" then
            Finish(cast.entry, "interrupted")
            currentCast = nil
            freeAt = GetTime()
        end
    end)
end

handlers.UNIT_SPELLCAST_EMPOWER_STOP = function(castGUID, spellID)
    if currentCast and currentCast.spellID == spellID then
        Finish(currentCast.entry, "done")
        currentCast = nil
        UpdateFreeAt()
    end
end

handlers.UNIT_SPELLCAST_CHANNEL_START = function(castGUID, spellID)
    if not Wanted(spellID) then return end
    local now = GetTime()
    local entry = entries[1]
    -- The cast report for this channel may have come first: that icon is it.
    if entry and entry.spellID == spellID and now - entry.at < 0.3 then
        entry.state = "channel"
        History:SetState(entry.line, "channel")
        Layout()
    else
        entry = Add(spellID, "channel")
    end
    local endTime = CastEnd(UnitChannelInfo)
    channel = { spellID = spellID, entry = entry, endTime = endTime }
    UpdateFreeAt(endTime)
end

handlers.UNIT_SPELLCAST_CHANNEL_STOP = function(castGUID, spellID)
    if not channel then return end
    local now = GetTime()
    local cut = channel.endTime and now < channel.endTime - 0.25
    Finish(channel.entry, cut and "clipped" or "done")
    channel = nil
    -- Cut short: the player is free now, not when it would have ended.
    if cut then freeAt = math.max(GCDEnd() or now, now) end
end

local function StartFight()
    fight = { actions = 0, gaps = 0, longGaps = 0, lost = 0, clipped = 0, started = GetTime() }
    -- The opener went out before the game called it a fight: it counts too.
    local openers = {}
    for _, entry in ipairs(entries) do
        local recent = fight.started - entry.at < 3 or (currentCast and currentCast.entry == entry)
        if entry.line and not entry.line.fight and recent then table.insert(openers, 1, entry) end
    end
    if openers[1] then fight.started = openers[1].at end
    History:Start(fight.started)
    for _, entry in ipairs(openers) do
        fight.actions = fight.actions + 1
        if entry.state == "interrupted" then fight.lost = fight.lost + 1 end
        if entry.state == "clipped" then fight.clipped = fight.clipped + 1 end
        History:AddOpener(entry.line, entry.at)
    end
end

local function EndFight()
    if not fight then return end
    History:Finish()
    local f = fight
    fight = nil
    if not settings.summary or f.actions < 5 then return end
    local length = GetTime() - f.started
    print(PREFIX .. (L["Action Tracker: %d actions in %.0f s, %.1f s idle (%d long gaps), %d casts lost, %d channels cut short."]):format(
        f.actions, length, f.gaps, f.longGaps, f.lost, f.clipped))
    lastActionAt = GetTime()
    ScheduleFade()
end

-- ── Events ──────────────────────────────────────────────────────────────────

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
    if not running then return end
    if event == "PLAYER_REGEN_DISABLED" then
        StartFight()
        Show()
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        EndFight()
        return
    end
    local handler = handlers[event]
    if handler then
        handler(Plain(castGUID), Plain(spellID))
    end
end)

local UNIT_EVENTS = {
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_EMPOWER_STOP",
}

local function SetEvents(on)
    for _, event in ipairs(UNIT_EVENTS) do
        if on then pcall(watcher.RegisterUnitEvent, watcher, event, "player") else pcall(watcher.UnregisterEvent, watcher, event) end
    end
    for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
        if on then watcher:RegisterEvent(event) else watcher:UnregisterEvent(event) end
    end
end

-- ── Settings ────────────────────────────────────────────────────────────────

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.actiontracker
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.actiontracker = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config
end

local function Relayout()
    while #entries > (settings.count or 8) do table.remove(entries) end
    if frame then
        ApplyLock()
        Layout()
    end
end

-- A few made-up icons, so a change in Options can be seen before casting.
-- Real spells push them out of the row.
local DEMO = {
    { "Interface\\Icons\\Spell_Fire_Fireball02", "done", 0.1 },
    { "Interface\\Icons\\Spell_Frost_FrostNova", "done", 0.8 },
    { "Interface\\Icons\\Spell_Fire_Fireball02", "interrupted" },
    { "Interface\\Icons\\Spell_Arcane_Blast", "clipped", 0.2 },
    { "Interface\\Icons\\Spell_Frost_FrostBolt02", "done" },
}

local function ShowDemo()
    if not running then return end
    if #entries == 0 then
        local now = GetTime()
        for _, demo in ipairs(DEMO) do
            entries[#entries + 1] = { icon = demo[1], state = demo[2], gap = demo[3], at = now }
        end
    end
    lastActionAt = GetTime()
    Show()
    ScheduleFade()
end

local function Changed()
    Relayout()
    ShowDemo()
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        local w = API:CreateOptionsWindow("Action Tracker", 460, 600)
        w:AddCheckbox(settings, "locked", "Lock the row",
            "Unlocked, the row can be dragged. Locked, clicks go through it.", Changed)

        -- Layout
        w:AddSlider(settings, "count", "Icons", 3, 15, 1, "%s: %d", Changed)
        w:AddSlider(settings, "size", "Icon size", 20, 64, 2, "%s: %d", Changed)
        w:AddSlider(settings, "spacing", "Space between icons", 0, 16, 1, "%s: %d", Changed)
        w:AddChoice(settings, "newest", "Newest spell", {
            { value = "left", text = "On the left" }, { value = "right", text = "On the right" },
            { value = "top", text = "At the top" }, { value = "bottom", text = "At the bottom" },
        }, Changed)

        -- Look
        w:AddSlider(settings, "bgAlpha", "Background", 0, 100, 5, "%s: %d%%", Changed)
        w:AddSlider(settings, "opacity", "Row opacity", 20, 100, 5, "%s: %d%%", Changed)
        w:AddCheckbox(settings, "borders", "Borders round the icons",
            "Red round a lost cast, yellow round a channel cut short, white while casting.", Changed)
        w:AddCheckbox(settings, "fadeOlder", "Older spells paler", nil, Changed)

        -- Idle time
        w:AddCheckbox(settings, "showGaps", "Show idle time between global cooldowns",
            "By each spell: how long nothing was pressed after the global cooldown ended. In combat only.", Changed)
        w:AddSlider(settings, "gapWarn", "Red from", 0.1, 1.5, 0.1, "%s: %.1f s", Changed)
        w:AddChoice(settings, "gapFont", "Idle time text", {
            { value = "small", text = "Small" }, { value = "normal", text = "Normal" }, { value = "large", text = "Large" },
        }, Changed)

        -- Behaviour
        w:AddCheckbox(settings, "spellbookOnly", "Only spells from your spellbook",
            "Off: potions, trinkets and other items show too.")
        w:AddCheckbox(settings, "fadeOut", "Hide the row when you stop casting",
            "Out of combat, after the time below. Only while the row is locked.")
        w:AddSlider(settings, "fadeAfter", "Hide after", 3, 30, 1, "%s: %d s")
        w:AddCheckbox(settings, "summary", "Sum up each fight in chat")
        w:AddNote("A cast you lost is crossed out; a channel cut short is yellow. /oxactions opens the history, /oxactions row shows the row, /oxactions s these settings.")
        w:AddCheckbox(settings, "minimapButton", "Icon at the minimap", nil, function()
            if minimapIcon then minimapIcon:Apply(running) end
        end)
        History:AddOpenButton(w)
        w:SetHeight(-w.cursorY + 24)
        w:HookScript("OnShow", ShowDemo)
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- Shared by /oxactions and /om rt: the history, "s" the settings, "row" the row.
local function Command(text)
    if not running then
        print(PREFIX .. L["Action Tracker is switched off: switch it on on the Modules page."])
        return
    end
    local word = (text or ""):lower():match("^%s*(%S*)")
    if word == "s" or word == "settings" or word == "options" then
        ShowOptions()
    elseif word == "lock" or word == "unlock" then
        settings.locked = word == "lock"
        Changed()
        if optionsWindow and optionsWindow:IsShown() then
            for _, part in ipairs(optionsWindow.checks) do part.Refresh() end
        end
    elseif word == "row" then
        lastActionAt = GetTime()
        Show()
        ScheduleFade()
    else
        History:Toggle()
    end
end

SLASH_OXEDACTIONTRACKER1 = "/oxactions"
SlashCmdList["OXEDACTIONTRACKER"] = Command

-- /om is the command of the standalone OxedModules addons (Core\Core.lua in
-- each). The same words work here for a player with only OxedHub; with the
-- standalone Rotation Tracker installed too, "rt" is its own.
local function AddShortCommand()
    OxedModulesCommands = OxedModulesCommands or {}
    if OxedModulesCommands.rt then return end
    OxedModulesCommands.rt = { name = "Action Tracker", run = Command }
    SLASH_OXEDMODULES1 = "/om"
    SlashCmdList["OXEDMODULES"] = function(text)
        local short, rest = (text or ""):lower():match("^%s*(%S*)%s*(.*)$")
        local addon = OxedModulesCommands[short]
        if addon then return addon.run(rest) end
        for word, other in pairs(OxedModulesCommands) do
            print("|cff00ff00OxedHub:|r /om " .. word .. " - " .. other.name)
        end
    end
end

-- ── Registration ────────────────────────────────────────────────────────────

local function Start()
    if running then return end
    running = true
    wipe(entries)
    currentCast, channel, freeAt, fight = nil, nil, nil, nil
    SetEvents(true)
    History:Enable(settings, ShowOptions)
    if minimapIcon then minimapIcon:Apply(true) end
    if InCombatLockdown() then StartFight() end
    -- Unlocked, the row shows at once so it can be placed.
    if not settings.locked then Show() end
end

local function Stop()
    running = false
    SetEvents(false)
    History:Disable()
    if minimapIcon then minimapIcon:Apply(false) end
    currentCast, channel, fight = nil, nil, nil
    if frame then frame:Hide() end
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    BindSettings()
    if not OxedHub.ModuleAPI then return end
    AddShortCommand()
    if OxedHub.ModuleAPI.MinimapButton then
        minimapIcon = OxedHub.ModuleAPI:MinimapButton({
            key = "ActionTracker", label = L["Spell History"], icon = "Interface\\Icons\\Ability_Rogue_Sprint",
            config = settings, hint = L["Click to open"],
            onClick = function() History:Toggle() end,
        })
    end

    OxedHub.ModuleAPI:Register({
        id       = "actiontracker",
        name     = "Action Tracker",
        version  = "1.1.0",
        author   = "Oxed",
        category = "combat",
        added    = 20261206,
        updated  = 20261228,
        keywords = { "rotation", "spell", "history", "cast", "gcd", "practice", "dummy", "trufigcd" },
        desc     = "Your last spells in a row, and a full history of each fight: lost casts and idle time.",
        icon     = "Interface\\Icons\\Ability_Rogue_Sprint",

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,
        OnOpen = function() History:Toggle() end,

        OnEnable = function(_, config)
            settings = config
            Start()
        end,

        OnDisable = function() Stop() end,
    })
end)
