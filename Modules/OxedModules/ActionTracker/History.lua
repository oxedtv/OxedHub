-- ============================================================================
-- History.lua -- every spell you used, kept and shown in a window: the last
-- casts, in a fight or not, and each of the last fights by itself.
--
-- ActionTracker / RotationTracker decides what a cast was; this file writes it
-- down and draws it, cast by cast or summed up by spell. The same file, line
-- for line, is in OxedHub and in the standalone Rotation Tracker: it takes
-- only L, T and Sign from the addon it runs in. Copy it whole after a change.
--
-- config.recent = { casts = { { t, id, s, g }, ... } }, t the time of day
-- config.fights, newest first (private: never list either in SHARE_TABLES):
--   { name, when, len, casts = { { t, id, s, g }, ... } }
--   t seconds into the fight, id spell, g idle seconds before it,
--   s "done", "interrupted", "clipped", or "cast" / "channel" under way
-- ============================================================================

local addonName, NS = ...
local L, T = NS.L, NS.T

local History = {}
NS.SpellHistory = History

local KEEP_FIGHTS = 20
local KEEP_CASTS = 1000    -- in one fight
local KEEP_RECENT = 500
local MIN_CASTS = 3        -- fewer is not a fight worth keeping
local ROWS, ROW_H = 13, 24
local WIDTH, HEIGHT = 720, 520
local WINDOW = addonName .. "SpellHistory"

local INK    = { 0.24, 0.14, 0.05 }
local LABEL  = { 0.45, 0.30, 0.14 }
local RED    = { 0.70, 0.08, 0.05 }
local AMBER  = { 0.62, 0.38, 0.00 }

local config, openOptions
local current, startedAt      -- the fight under way, and GetTime() at its start
local boss, bossAt            -- the last boss pulled
local window
-- view.fight: the fight shown, nil for the last casts.
local view = { fight = nil, mode = "casts", mistakes = false, offset = 0 }

local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function Ask(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return Plain(value) end
end

local function Round(value) return math.floor(value * 100 + 0.5) / 100 end

-- ── Writing it down ─────────────────────────────────────────────────────────

local Refresh

-- What to call a fight: the boss, else the enemy in target, else the zone.
local function FightName()
    if boss and GetTime() - bossAt < 10 then return boss end
    if Ask(UnitCanAttack, "player", "target") == true then
        local name = Ask(UnitName, "target")
        if type(name) == "string" and name ~= "" then return name end
    end
    return Ask(GetZoneText) or ""
end

function History:Start(at)
    startedAt = at
    current = { name = FightName(), when = time(), len = 0, casts = {} }
end

local function Redraw()
    if window and window:IsShown() then Refresh() end
end

local function WriteToFight(entry, at)
    if not current or #current.casts >= KEEP_CASTS then return end
    local r = entry.recent
    entry.fight = { t = Round(math.max(at - startedAt, 0)), id = r.id, s = r.s, g = r.g }
    table.insert(current.casts, entry.fight)
end

-- Writes a cast among the last ones, and in the fight if there is one.
-- Returns { recent, fight }, the lines written, for SetState once it is over.
function History:Add(spellID, state, gap, at)
    local entry = { recent = { t = time(), id = spellID, s = state, g = gap and Round(gap) } }
    local recent = config.recent.casts
    table.insert(recent, entry.recent)
    if #recent > KEEP_RECENT then table.remove(recent, 1) end
    WriteToFight(entry, at)
    Redraw()
    return entry
end

-- A cast made just before the fight began, now part of it.
function History:AddOpener(entry, at)
    WriteToFight(entry, at)
    Redraw()
end

function History:SetState(entry, state)
    if not entry then return end
    entry.recent.s = state
    if entry.fight then entry.fight.s = state end
    Redraw()
end

-- Takes a spell out of the last casts, one that turned out to be a craft.
function History:Forget(spellID)
    local casts = config.recent.casts
    for i = #casts, 1, -1 do
        if casts[i].id == spellID then table.remove(casts, i) end
    end
    Redraw()
end

function History:Finish()
    local fight = current
    current = nil
    if not fight then return end
    fight.len = Round(GetTime() - startedAt)
    if #fight.casts >= MIN_CASTS then
        table.insert(config.fights, 1, fight)
        while #config.fights > KEEP_FIGHTS do table.remove(config.fights) end
    elseif view.fight == fight then
        view.fight = nil
    end
    Redraw()
end

local bosses = CreateFrame("Frame")
bosses:SetScript("OnEvent", function(_, _, _, name)
    name = Plain(name)
    if type(name) ~= "string" or name == "" then return end
    boss, bossAt = name, GetTime()
    if current then current.name = name end
end)

-- options: opens the tracker's options, for the gear.
function History:Enable(settings, options)
    config, openOptions = settings, options
    if type(config.fights) ~= "table" then config.fights = {} end
    if type(config.recent) ~= "table" or type(config.recent.casts) ~= "table" then
        config.recent = { casts = {} }
    end
    pcall(bosses.RegisterEvent, bosses, "ENCOUNTER_START")
end

function History:Disable()
    current, view.fight = nil, nil
    bosses:UnregisterAllEvents()
    if window then window:Hide() end
end

-- ── Reading it back ─────────────────────────────────────────────────────────

local function Fights()
    local list = {}
    if current then list[1] = current end
    for _, fight in ipairs(config.fights) do list[#list + 1] = fight end
    return list
end

local function Length(fight)
    return fight == current and GetTime() - startedAt or fight.len or 0
end

local function LongGap() return tonumber(config.gapWarn) or 0.3 end

local function SpellName(id)
    local name = Ask(C_Spell and C_Spell.GetSpellName or GetSpellInfo, id)
    return name or ("#" .. tostring(id))
end

local function SpellIcon(id)
    return Ask(C_Spell and C_Spell.GetSpellTexture or GetSpellTexture, id)
        or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function Totals(casts)
    local sum = { idle = 0, lost = 0, cut = 0, spells = {} }
    local bySpell = {}
    for _, cast in ipairs(casts) do
        local spell = bySpell[cast.id]
        if not spell then
            spell = { id = cast.id, count = 0, lost = 0, cut = 0, idle = 0 }
            bySpell[cast.id] = spell
            table.insert(sum.spells, spell)
        end
        spell.count = spell.count + 1
        if cast.g then
            sum.idle = sum.idle + cast.g
            spell.idle = spell.idle + cast.g
        end
        if cast.s == "interrupted" then
            sum.lost, spell.lost = sum.lost + 1, spell.lost + 1
        elseif cast.s == "clipped" then
            sum.cut, spell.cut = sum.cut + 1, spell.cut + 1
        end
    end
    table.sort(sum.spells, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.id < b.id
    end)
    return sum
end

local function Clock(seconds)
    return ("%d:%04.1f"):format(math.floor(seconds / 60), math.floor(seconds % 60 * 10) / 10)
end

local function FightTitle(fight)
    local name = (fight.name or "") ~= "" and fight.name or L["Fight"]
    if fight == current then return name .. " (" .. L["now"] .. ")" end
    return name
end

-- ── The window ──────────────────────────────────────────────────────────────

local function Ink(text, colour)
    text:SetTextColor(colour[1], colour[2], colour[3])
    text:SetShadowOffset(0, 0)
end

local function InkText(parent, font, x, y, width, justify)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    text:SetWidth(width)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    Ink(text, INK)
    return text
end

local function RedButton(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if NS.UI and NS.UI.ApplyRedButtonStyle then NS.UI:ApplyRedButtonStyle(b) end
    return b
end

local function Tooltip(frame, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(text, 1, 1, 1)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function MakeTab(f, mode, icon, tooltip, x)
    local t = CreateFrame("Button", nil, f)
    t:SetSize(36, 36)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, -34)
    local tex = t:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture(icon)
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = t:CreateTexture(nil, "OVERLAY")
    border:SetSize(60, 60)
    border:SetPoint("CENTER")
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    t.selected = t:CreateTexture(nil, "OVERLAY", nil, 2)
    t.selected:SetPoint("TOPLEFT", -3, 3)
    t.selected:SetPoint("BOTTOMRIGHT", 3, -3)
    t.selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    t.selected:SetBlendMode("ADD")
    t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    t:SetScript("OnClick", function()
        view.mode, view.offset = mode, 0
        Refresh()
    end)
    Tooltip(t, tooltip)
    return t
end

local function PickFight(fight)
    view.fight, view.offset = fight, 0
    Refresh()
end

local function FightMenu(button)
    local fights = Fights()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        -- No menu here: each click goes to the next one, then to the last casts.
        local index = 0
        for i, fight in ipairs(fights) do if fight == view.fight then index = i end end
        PickFight(fights[index + 1])
        return
    end
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateRadio(L["Last casts"], function() return view.fight == nil end, function() PickFight(nil) end)
        for _, fight in ipairs(fights) do
            local label = ("%s  %s  %s"):format(date("%d.%m %H:%M", fight.when), FightTitle(fight), Clock(Length(fight)))
            root:CreateRadio(label, function() return view.fight == fight end, function() PickFight(fight) end)
        end
        if root.CreateDivider then root:CreateDivider() end
        root:CreateButton(L["Clear the history"], function()
            wipe(config.fights)
            wipe(config.recent.casts)
            PickFight(nil)
        end)
    end)
end

-- The columns: x, width and heading of each, for the two pages.
local COLUMNS = {
    casts  = { { 0, 68, "Time" }, { 98, 210, "Spell" }, { 318, 130, "Result" }, { 458, 60, "Idle" } },
    spells = { { 0, 60, "Casts" }, { 98, 210, "Spell" }, { 318, 60, "Lost" }, { 388, 60, "Cut short" }, { 458, 60, "Idle" } },
}
local BAR_X, BAR_W = 522, 118

local function MakeRow(paper, index)
    local row = CreateFrame("Frame", nil, paper)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", paper, "TOPLEFT", 24, -(104 + (index - 1) * ROW_H))
    row:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -34, -(104 + (index - 1) * ROW_H))
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(0.25, 0.14, 0.04, 0.08)
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("TOPLEFT", 70, -2)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.text = {}
    for i = 1, 5 do row.text[i] = InkText(row, "GameFontNormal", 0, -5, 60) end
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetHeight(10)
    row.bar:SetPoint("TOPLEFT", BAR_X, -7)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        if not self.id then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        if GameTooltip.SetSpellByID then pcall(GameTooltip.SetSpellByID, GameTooltip, self.id) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function MakePaper(f)
    local paper = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    paper:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -78)
    paper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 24)
    local base = paper:CreateTexture(nil, "BACKGROUND", nil, -3)
    base:SetAllPoints()
    base:SetColorTexture(0.86, 0.76, 0.56, 1)
    local grain = paper:CreateTexture(nil, "BACKGROUND", nil, -2)
    grain:SetAllPoints()
    if C_Texture and Ask(C_Texture.GetAtlasInfo, "QuestBG-Parchment") then
        grain:SetAtlas("QuestBG-Parchment")
    else
        grain:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    end
    if paper.SetBackdrop then
        paper:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        paper:SetBackdropBorderColor(0.35, 0.22, 0.1, 1)
    end
    return paper
end

local function CreateWindow()
    local f
    -- Template names differ between clients, and a missing one is an error.
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplate" }) do
        local ok, made = pcall(CreateFrame, "Frame", WINDOW, UIParent, template)
        if ok and made then f = made break end
    end
    window = f
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
    if f.Inset then f.Inset:Hide() end
    if f.SetTitle then
        pcall(f.SetTitle, f, L["Spell History"])
    elseif f.TitleText then
        f.TitleText:SetText(L["Spell History"])
    end
    if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, "Interface\\Icons\\Ability_Rogue_Sprint") end
    -- The template's own click does nothing in combat.
    if f.CloseButton then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end

    f:SetSize(WIDTH, HEIGHT)
    f:ClearAllPoints()
    f:SetPoint(config.historyPoint or "CENTER", UIParent, config.historyRel or "CENTER", config.historyX or 0, config.historyY or 0)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        config.historyPoint, config.historyRel, config.historyX, config.historyY = point, rel, x, y
    end)
    f:Hide()
    tinsert(UISpecialFrames, WINDOW)

    -- Top bar: two pages, the fight, mistakes only, the gear.
    f.tabs = {
        casts = MakeTab(f, "casts", "Interface\\Icons\\INV_Misc_PocketWatch_01", L["Cast by cast"], 74),
        spells = MakeTab(f, "spells", "Interface\\Icons\\INV_Misc_Book_09", L["By spell"], 128),
    }
    f.pick = RedButton(f, 160, L["Choose a fight"], FightMenu)
    f.pick:SetPoint("TOPLEFT", f, "TOPLEFT", 186, -42)
    f.mistakes = RedButton(f, 160, "", function()
        view.mistakes, view.offset = not view.mistakes, 0
        Refresh()
    end)
    f.mistakes:SetPoint("LEFT", f.pick, "RIGHT", 8, 0)
    Tooltip(f.mistakes, L["Mistakes: lost casts, channels cut short and long idle time."])

    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(26, 26)
    gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -40)
    local cog = gear:CreateTexture(nil, "ARTWORK")
    cog:SetAllPoints()
    if C_Texture and Ask(C_Texture.GetAtlasInfo, "QuestLog-icon-setting") then
        cog:SetAtlas("QuestLog-icon-setting")
    else
        cog:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    end
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear:SetScript("OnClick", function() if openOptions then openOptions() end end)
    Tooltip(gear, L["Options"])

    local paper = MakePaper(f)
    f.title = InkText(paper, "GameFontNormalLarge", 24, -16, 200)
    f.when = InkText(paper, "GameFontNormalSmall", 24, -38, 200)
    Ink(f.when, LABEL)
    f.stats, f.captions = {}, {}
    for i = 1, 5 do
        local x = 232 + (i - 1) * 90
        local label = InkText(paper, "GameFontNormalSmall", x, -18, 88)
        Ink(label, LABEL)
        f.captions[i] = label
        f.stats[i] = InkText(paper, "GameFontNormalLarge", x, -34, 88)
    end
    local rule = paper:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(2)
    rule:SetPoint("TOPLEFT", paper, "TOPLEFT", 24, -62)
    rule:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -24, -62)
    rule:SetColorTexture(LABEL[1], LABEL[2], LABEL[3], 0.6)

    f.heads = {}
    for i = 1, 5 do
        f.heads[i] = InkText(paper, "GameFontNormalSmall", 24, -80, 60)
        Ink(f.heads[i], LABEL)
    end
    f.rows = {}
    for i = 1, ROWS do f.rows[i] = MakeRow(paper, i) end
    f.empty = InkText(paper, "GameFontNormal", 60, -200, WIDTH - 140, "CENTER")
    f.empty:SetWordWrap(true)

    local bar = CreateFrame("Slider", nil, paper)
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(12)
    bar:SetPoint("TOPRIGHT", paper, "TOPRIGHT", -12, -104)
    bar:SetPoint("BOTTOMRIGHT", paper, "BOTTOMRIGHT", -12, 12)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0.25, 0.14, 0.04, 0.2)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(12, 40)
    thumb:SetColorTexture(0.45, 0.30, 0.14, 0.9)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if f.drawing or value == view.offset then return end
        view.offset = value
        Refresh()
    end)
    f.bar = bar
    paper:EnableMouseWheel(true)
    paper:SetScript("OnMouseWheel", function(_, delta)
        view.offset = view.offset - delta * 3   -- Refresh keeps it in range
        Refresh()
    end)

    -- The length of a fight under way moves on by itself.
    local since = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.5 then return end
        since = 0
        if current and view.fight == current then Refresh() end
    end)
    if NS.Sign then NS:Sign(f) end
    return f
end

local RESULTS = {
    done        = { "Cast", INK },
    interrupted = { "Lost", RED },
    clipped     = { "Cut short", AMBER },
    cast        = { "Casting", LABEL },
    channel     = { "Casting", LABEL },
}

local function Cell(row, index, text, colour)
    row.text[index]:SetText(text or "")
    Ink(row.text[index], colour or INK)
end

local function DrawBar(row, share, colour)
    row.bar:SetShown(share > 0)
    row.bar:SetWidth(math.max(math.min(share, 1) * BAR_W, 1))
    row.bar:SetColorTexture(colour[1], colour[2], colour[3], 0.55)
end

-- timeOfDay: among the last casts, t is a time of day and not of the fight.
local function DrawCast(row, cast, timeOfDay)
    local result = RESULTS[cast.s] or RESULTS.done
    local long = cast.g and cast.g >= LongGap()
    Cell(row, 1, timeOfDay and date("%H:%M:%S", cast.t) or Clock(cast.t))
    Cell(row, 2, SpellName(cast.id), result[2])
    Cell(row, 3, L[result[1]], result[2])
    Cell(row, 4, cast.g and L["%.1f s"]:format(cast.g), long and RED or LABEL)
    Cell(row, 5)
    DrawBar(row, (cast.g or 0) / 3, long and RED or LABEL)   -- full at 3 seconds
end

local function DrawSpell(row, spell, most)
    Cell(row, 1, spell.count)
    Cell(row, 2, SpellName(spell.id))
    Cell(row, 3, spell.lost > 0 and spell.lost or "-", spell.lost > 0 and RED or LABEL)
    Cell(row, 4, spell.cut > 0 and spell.cut or "-", spell.cut > 0 and AMBER or LABEL)
    Cell(row, 5, spell.idle > 0 and L["%.1f s"]:format(spell.idle) or "-", LABEL)
    DrawBar(row, spell.count / most, LABEL)
end

local function IsMistake(cast)
    return cast.s == "interrupted" or cast.s == "clipped" or (cast.g and cast.g >= LongGap()) or false
end

Refresh = function()
    local f = window
    if not f then return end
    local fight = view.fight
    local casts = (fight or config.recent).casts
    local sum = Totals(casts)

    for mode, tab in pairs(f.tabs) do tab.selected:SetShown(mode == view.mode) end
    f.mistakes:SetShown(view.mode == "casts")
    f.mistakes:SetText(view.mistakes and L["Show every cast"] or L["Only mistakes"])

    local captions, idle = nil, "%.1f"
    if fight then
        local length = math.max(Length(fight), 0.1)
        f.title:SetText(FightTitle(fight))
        f.when:SetText(date("%d.%m.%Y %H:%M", fight.when))
        captions = { "Duration", "Casts a minute" }
        f.stats[1]:SetText(Clock(length))
        f.stats[2]:SetText(("%.1f"):format(#casts / length * 60))
        idle = "%.1f (" .. math.floor(sum.idle / length * 100 + 0.5) .. "%%)"
    else
        f.title:SetText(L["Last casts"])
        f.when:SetText(L["In a fight or not, newest first"])
        captions = { "Casts", "Spells" }
        f.stats[1]:SetText(#casts)
        f.stats[2]:SetText(#sum.spells)
    end
    captions[3], captions[4], captions[5] = "Idle", "Lost", "Cut short"
    for i, label in ipairs(f.captions) do label:SetText(T(captions[i])) end
    f.stats[3]:SetText(idle:format(sum.idle))
    f.stats[4]:SetText(sum.lost)
    f.stats[5]:SetText(sum.cut)

    local list, most = {}, 1
    if view.mode == "spells" then
        list = sum.spells
        most = list[1] and list[1].count or 1
    else
        -- A fight reads from its start; the last casts have the newest on top.
        local from, to, step = 1, #casts, 1
        if not fight then from, to, step = #casts, 1, -1 end
        for i = from, to, step do
            if not view.mistakes or IsMistake(casts[i]) then list[#list + 1] = casts[i] end
        end
    end

    f.empty:SetShown(#list == 0)
    if #casts == 0 then
        f.empty:SetText(L["Use any spell: everything you cast is written down here."])
    else
        f.empty:SetText(L["No mistakes here."])
    end

    local columns = COLUMNS[view.mode]
    for i, head in ipairs(f.heads) do
        local column = columns[i]
        head:SetShown(column ~= nil and #list > 0)
        if column then
            head:SetPoint("TOPLEFT", 24 + column[1], -80)
            head:SetWidth(column[2])
            head:SetText(T(column[3]))
        end
    end

    local last = math.max(#list - ROWS, 0)
    view.offset = math.max(0, math.min(view.offset, last))
    f.drawing = true
    f.bar:SetMinMaxValues(0, last)
    f.bar:SetValue(view.offset)
    f.bar:SetShown(last > 0)
    f.drawing = false

    for i, row in ipairs(f.rows) do
        local item = list[view.offset + i]
        row:SetShown(item ~= nil)
        if item then
            row.id = item.id
            row.icon:SetTexture(SpellIcon(item.id))
            for c, text in ipairs(row.text) do
                local column = columns[c]
                if column then
                    text:SetPoint("TOPLEFT", column[1], -5)
                    text:SetWidth(column[2])
                end
            end
            if view.mode == "spells" then DrawSpell(row, item, most) else DrawCast(row, item, not fight) end
        end
    end
end

function History:Toggle()
    if not config then return end
    if not window then CreateWindow() end
    if window:IsShown() then
        window:Hide()
    else
        view.fight, view.offset = nil, 0
        Refresh()
        window:Show()
    end
end

-- A row in an options window (CreateOptionsWindow) with a button to the history.
function History:AddOpenButton(w)
    local b = RedButton(w, 220, L["Open the spell history"], function() History:Toggle() end)
    b:SetPoint("TOP", w, "TOP", 0, w.cursorY - 4)
    w.cursorY = w.cursorY - 32
end
