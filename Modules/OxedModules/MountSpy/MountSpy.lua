-- ============================================================================
-- Mount Spy (built-in OxedHub module)
-- Which mount a player is riding, and whether you have it.
--
--   * Target a mounted player: a chat line names the mount (a link) and says
--     whether it is in your collection. Their tooltip shows it too.
--   * A window (/oxmountspy) with the mount you saw last: its model, where it
--     comes from, and buttons to summon yours, open it in the Mount Journal or
--     link it in chat. The window is small; "Seen lately" under it folds open
--     to every mount seen, filterable to the ones you do not have. Click a row
--     to look at it again.
--
-- The mount comes from the player's buffs: riding a mount is an aura whose
-- spell is the mount's spell. C_MountJournal turns that spell into the mount.
--
-- ⚠ Notes for whoever edits this next:
--   * Aura data is secret in combat. A read that fails or comes back secret
--     means "cannot tell", never "not mounted". By default nothing is looked
--     at in a fight at all.
--   * settings.history names players. It is a table made in Bind (never in
--     DEFAULTS) and must never be listed in shareTables.
--   * The window's page is Leveling Finds' parchment (OxedHub.PaperLook). The
--     gear sits at TOPRIGHT with 50px left free for the OxedHub logo.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local PREFIX = "|cff00ccffOxedHub:|r "
local ICON = "Interface\\Icons\\Ability_Mount_RidingHorse"
local W = 400
local SIDE = 22               -- from the window's edge to what is on the page
local CARD_H = 156
local MAX_ROWS = 6            -- the open list scrolls after this many
local PAPER_TOP = 64
local ROW_H = 28
local AURA_CHECK = 0.5        -- seconds between looks at the target's buffs

local DEFAULTS = {
    enabled     = false,   -- off until the player switches it on
    auto        = true,    -- look at a player's mount when you target them
    chat        = true,    -- a chat line naming it
    onlyMissing = false,   -- the chat line only for mounts you do not have
    popup       = false,   -- open the window when a mount is spotted
    tooltip     = true,    -- the mount in a player's tooltip
    inCombat    = false,
    inInstances = false,   -- dungeons, raids, delves
    inPvP       = false,   -- battlegrounds and arenas
    historyMax  = 50,
    listOpen    = false,   -- "Seen lately" folded open under the mount
    listMissing = false,   -- the window's list: only mounts you do not have
    -- point / x / y are written when the window is moved.
    -- history is a table, made in Bind. It names players: never share it.
}

local settings
local running = false
local window, optionsWindow
local Refresh                 -- defined with the window
local current                 -- the history entry the card shows
local lastMount = {}          -- guid -> mountID announced, so a target is told once per mount
local spellToMount            -- spellID -> mountID, when GetMountFromSpell is missing
local events = CreateFrame("Frame")
local auraPending = false

-- ── Small helpers ───────────────────────────────────────────────────────────

local function IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

-- true / false, or nil when the call failed or the answer is secret.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecret(v) then return nil end
    return v and true or false
end

local function Say(text)
    print(PREFIX .. text)
end

local function ClassColour(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c and c.colorStr then return "|c" .. c.colorStr .. name .. "|r" end
    return name
end

local function Ago(stamp)
    local s = math.max(0, time() - (tonumber(stamp) or time()))
    if s < 60 then return L["just now"] end
    if s < 3600 then return (L["%d min ago"]):format(math.floor(s / 60)) end
    if s < 86400 then return (L["%d h ago"]):format(math.floor(s / 3600)) end
    return (L["%d d ago"]):format(math.floor(s / 86400))
end

-- ── Mounts ──────────────────────────────────────────────────────────────────

local function MountFromSpell(spellID)
    if C_MountJournal.GetMountFromSpell then
        local ok, id = pcall(C_MountJournal.GetMountFromSpell, spellID)
        id = ok and Plain(id)
        if type(id) == "number" and id > 0 then return id end
        return nil
    end
    if not spellToMount then
        spellToMount = {}
        local ok, ids = pcall(C_MountJournal.GetMountIDs)
        for _, mountID in ipairs(ok and ids or {}) do
            local _, spell = C_MountJournal.GetMountInfoByID(mountID)
            if spell then spellToMount[spell] = mountID end
        end
    end
    return spellToMount[spellID]
end

-- { id, name, spell, icon, collected, usable, source, display } or nil
local function MountInfo(mountID)
    local ok, name, spell, icon, _, usable, _, _, _, _, _, collected = pcall(C_MountJournal.GetMountInfoByID, mountID)
    if not ok or not name then return nil end
    local info = { id = mountID, name = name, spell = spell, icon = icon,
                   collected = collected and true or false, usable = usable and true or false }
    if C_MountJournal.GetMountInfoExtraByID then
        local okX, display, _, source = pcall(C_MountJournal.GetMountInfoExtraByID, mountID)
        if okX then
            info.display = display
            if type(source) == "string" then
                info.source = strtrim((source:gsub("|n", "  ")))
            end
        end
    end
    return info
end

local function SpellLink(spell)
    if not spell then return nil end
    if C_Spell and C_Spell.GetSpellLink then
        local ok, link = pcall(C_Spell.GetSpellLink, spell)
        if ok and link then return link end
    end
    if GetSpellLink then
        local ok, link = pcall(GetSpellLink, spell)
        if ok and link then return link end
    end
    return nil
end

-- The mount the unit is riding (mountID), false when it plainly rides none,
-- nil when that cannot be told.
local function MountOf(unit)
    if not (C_UnitAuras and C_UnitAuras.GetBuffDataByIndex) then return nil end
    local unsure = false
    for i = 1, 40 do
        -- Even testing the aura for nil can be an error when it is secret.
        local ok, finished, id = pcall(function()
            local aura = C_UnitAuras.GetBuffDataByIndex(unit, i)
            if aura == nil then return true end
            return false, aura.spellId
        end)
        if not ok then unsure = true break end
        if finished then break end
        id = Plain(id)
        if type(id) == "number" then
            local mountID = MountFromSpell(id)
            if mountID then return mountID end
        else
            unsure = true
        end
    end
    if unsure then return nil end
    return false
end

-- Where you are lets it look?
local function Allowed()
    if not settings.inCombat and InCombatLockdown() then return false end
    local ok, inside, kind = pcall(IsInInstance)
    if ok and Plain(inside) == true then
        if (kind == "pvp" or kind == "arena") then return settings.inPvP and true or false end
        return settings.inInstances and true or false
    end
    return true
end

-- ── History ─────────────────────────────────────────────────────────────────

local function History()
    if type(settings.history) ~= "table" then settings.history = {} end
    return settings.history
end

local function Remember(entry)
    local list = History()
    for i = #list, 1, -1 do
        local e = list[i]
        if e.mount == entry.mount and e.who == entry.who then table.remove(list, i) end
    end
    table.insert(list, 1, entry)
    local max = math.max(10, math.min(200, tonumber(settings.historyMax) or 50))
    while #list > max do table.remove(list) end
end

local function ShowWindow() end   -- replaced with the window below

local function Spotted(unit, mountID)
    local info = MountInfo(mountID)
    if not info then return end
    local okName, name = pcall(UnitName, unit)
    name = okName and Plain(name) or "?"
    local okClass, _, class = pcall(UnitClass, unit)
    class = okClass and Plain(class) or nil
    local entry = { mount = mountID, who = name, class = class, at = time(), zone = GetZoneText and GetZoneText() or "" }
    Remember(entry)
    current = entry

    if settings.chat and not (settings.onlyMissing and info.collected) then
        local link = SpellLink(info.spell) or ("[" .. info.name .. "]")
        local state = info.collected and ("|cff40ff40" .. L["You have it."] .. "|r")
            or ("|cffff6060" .. L["You do not have it."] .. "|r")
        Say((L["%s is riding %s."]):format(ClassColour(name, class), link) .. " " .. state)
    end
    if settings.popup and not (settings.onlyMissing and info.collected) then ShowWindow() end
    if window and window:IsShown() then Refresh() end
end

-- Look at the target; tell once per player and mount.
local function CheckTarget()
    if not (running and settings.auto) then return end
    if Known(UnitIsPlayer, "target") ~= true then return end
    if Known(UnitIsUnit, "target", "player") ~= false then return end
    if not Allowed() then return end
    local mountID = MountOf("target")
    if mountID == nil then return end   -- cannot tell: change nothing
    local okGuid, guid = pcall(UnitGUID, "target")
    guid = okGuid and Plain(guid) or "?"
    if not mountID then
        lastMount[guid] = nil
        return
    end
    if lastMount[guid] == mountID then return end
    lastMount[guid] = mountID
    Spotted("target", mountID)
end

-- ── The window ──────────────────────────────────────────────────────────────

local Look = OxedHub.PaperLook
local function Ink(fs, label)
    if Look and Look.Ink then return Look.Ink(fs, label) end
    if label then fs:SetTextColor(0.75, 0.75, 0.75) end
    return fs
end

local function Button(parent, width, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(b) end
    return b
end

local function OpenJournal(mountID)
    if InCombatLockdown() then Say(L["Mount Spy: the Mount Journal opens after combat."]) return end
    if not CollectionsJournal then
        if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_Collections")
        elseif LoadAddOn then pcall(LoadAddOn, "Blizzard_Collections") end
    end
    if SetCollectionsJournalShown then
        pcall(SetCollectionsJournalShown, true, COLLECTIONS_JOURNAL_TAB_INDEX_MOUNTS or 1)
    elseif ToggleCollectionsJournal then
        pcall(ToggleCollectionsJournal, 1)
    end
    if MountJournal_SelectByMountID then pcall(MountJournal_SelectByMountID, mountID) end
end

local function Summon(info)
    if not info.collected then return end
    if InCombatLockdown() then Say(L["Mount Spy: no summoning in combat."]) return end
    if IsFlying and IsFlying() then Say(L["Mount Spy: not while flying."]) return end
    pcall(C_MountJournal.SummonByID, info.id)
end

local function LinkInChat(info)
    local link = SpellLink(info.spell)
    if not link then return end
    local done = ChatEdit_InsertLink and ChatEdit_InsertLink(link)
    if not done and ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
end

local function BuildCard(f)
    local card = CreateFrame("Frame", nil, f)
    card:SetPoint("TOPLEFT", f, "TOPLEFT", SIDE, -(PAPER_TOP + 12))
    card:SetPoint("TOPRIGHT", f, "TOPRIGHT", -SIDE, -(PAPER_TOP + 12))
    card:SetHeight(CARD_H)
    f.card = card

    -- The mount itself, turning slowly. Drag to turn it yourself.
    local model = CreateFrame("PlayerModel", nil, card)
    model:SetSize(126, 126)
    model:SetPoint("TOPRIGHT", card, "TOPRIGHT", 4, 6)
    model:EnableMouse(true)
    model.facing = 0.6
    model:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
    model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
    model:SetScript("OnUpdate", function(self, dt)
        if self.dragX then
            local x = GetCursorPosition()
            self.facing = self.facing + (x - self.dragX) * 0.02
            self.dragX = x
        else
            self.facing = self.facing + dt * 0.35
        end
        pcall(self.SetFacing, self, self.facing)
    end)
    card.model = model

    local iconButton = CreateFrame("Button", nil, card)
    iconButton:SetSize(40, 40)
    iconButton:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
    iconButton.tex = iconButton:CreateTexture(nil, "ARTWORK")
    iconButton.tex:SetAllPoints()
    iconButton.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local edge = iconButton:CreateTexture(nil, "OVERLAY")
    edge:SetSize(66, 66)
    edge:SetPoint("CENTER")
    edge:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    iconButton:SetScript("OnEnter", function(self)
        if not self.spell then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetSpellByID, GameTooltip, self.spell)
        -- In full here: a long one is cut short on the card.
        if card.info and card.info.source then GameTooltip:AddLine(card.info.source, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    card.icon = iconButton

    card.name = Ink(card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"))
    card.name:SetPoint("TOPLEFT", iconButton, "TOPRIGHT", 10, -2)
    card.name:SetPoint("RIGHT", model, "LEFT", -6, 0)
    card.name:SetJustifyH("LEFT")
    card.name:SetWordWrap(true)
    if card.name.SetMaxLines then card.name:SetMaxLines(2) end

    card.rider = Ink(card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
    card.rider:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    card.rider:SetPoint("RIGHT", model, "LEFT", -6, 0)
    card.rider:SetJustifyH("LEFT")

    card.state = Ink(card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
    card.state:SetPoint("TOPLEFT", card.rider, "BOTTOMLEFT", 0, -5)   -- under the rider, however many lines that takes
    card.state:SetPoint("RIGHT", model, "LEFT", -6, 0)
    card.state:SetJustifyH("LEFT")

    card.source = Ink(card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), true)
    card.source:SetPoint("TOPLEFT", card.state, "BOTTOMLEFT", 0, -5)
    card.source:SetPoint("RIGHT", model, "LEFT", -6, 0)
    card.source:SetJustifyH("LEFT")
    card.source:SetJustifyV("TOP")
    card.source:SetPoint("BOTTOM", card, "BOTTOM", 0, 28)   -- stops above the buttons
    card.source:SetWordWrap(true)

    card.empty = Ink(card:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), true)
    card.empty:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -30)
    card.empty:SetPoint("RIGHT", card, "RIGHT", 0, 0)
    card.empty:SetJustifyH("CENTER")
    card.empty:SetText(L["Target a player on a mount, and it shows here."])

    card.summon = Button(card, 114, L["Summon yours"], function() if card.info then Summon(card.info) end end)
    card.summon:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
    card.journal = Button(card, 114, L["Mount Journal"], function() if card.info then OpenJournal(card.info.id) end end)
    card.journal:SetPoint("LEFT", card.summon, "RIGHT", 7, 0)
    card.link = Button(card, 114, L["Link in chat"], function() if card.info then LinkInChat(card.info) end end)
    card.link:SetPoint("LEFT", card.journal, "RIGHT", 7, 0)
end

local function PaintCard(card, entry)
    local info = entry and MountInfo(entry.mount)
    card.info = info
    local parts = { card.icon, card.name, card.rider, card.state, card.source, card.model,
                    card.summon, card.journal, card.link }
    for _, part in ipairs(parts) do part:SetShown(info ~= nil) end
    card.empty:SetShown(info == nil)
    if not info then return end
    card.icon.tex:SetTexture(info.icon)
    card.icon.spell = info.spell
    card.name:SetText(info.name)
    card.rider:SetText((L["Ridden by %s, %s"]):format(ClassColour(entry.who or "?", entry.class), Ago(entry.at)))
    if info.collected then
        card.state:SetText("|cff40ff40" .. L["In your collection"] .. "|r")
    else
        card.state:SetText("|cffff6060" .. L["Not in your collection"] .. "|r")
    end
    card.source:SetText(info.source or "")
    if info.display then pcall(card.model.SetDisplayInfo, card.model, info.display) else card.model:Hide() end
    card.summon:SetEnabled(info.collected and info.usable)
end

local function BuildList(f)
    -- The fold: a click opens or closes the list under the mount. A frame of
    -- its own, since text made on the window lies behind the parchment.
    local fold = CreateFrame("Button", nil, f)
    fold:SetHeight(22)
    fold:SetPoint("TOPLEFT", f.card, "BOTTOMLEFT", 0, -8)
    fold:SetPoint("TOPRIGHT", f.card, "BOTTOMRIGHT", 0, -8)
    local hl = fold:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.45, 0.3, 0.1, 0.18)
    fold.sign = fold:CreateTexture(nil, "ARTWORK")
    fold.sign:SetSize(16, 16)
    fold.sign:SetPoint("LEFT", 2, 0)
    fold.text = Ink(fold:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
    fold.text:SetPoint("LEFT", fold.sign, "RIGHT", 6, 0)
    fold:SetScript("OnClick", function()
        settings.listOpen = not settings.listOpen
        Refresh()
    end)
    f.fold = fold

    -- Everything that folds away, so one Show or Hide does it.
    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", fold, "BOTTOMLEFT", 0, -4)
    list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -SIDE, 32)
    f.list = list

    local missing = CreateFrame("CheckButton", nil, list, "UICheckButtonTemplate")
    missing:SetSize(22, 22)
    missing:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
    local label = missing.text or missing.Text
    if label then
        Ink(label)
        label:SetFontObject("GameFontHighlightSmall")
        label:SetText(L["Only ones you do not have"])
    end
    missing:SetScript("OnClick", function(self)
        settings.listMissing = self:GetChecked() and true or false
        Refresh()
    end)
    f.missingBox = missing

    local clear = Button(list, 70, L["Clear"], function()
        settings.history = {}
        wipe(lastMount)
        current = nil
        Refresh()
    end)
    clear:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)

    local scroll = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -28)
    scroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -20, 0)
    if OxedHub.UI and OxedHub.UI.StyleScrollFrame then OxedHub.UI:StyleScrollFrame(scroll) end
    -- No bar while everything fits. The style shows it again on every open.
    scroll:HookScript("OnShow", function(self)
        if self.oxedMinimalScrollBar then self.oxedMinimalScrollBar:SetShown(f.listLong == true) end
    end)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - SIDE * 2 - 20, 10)
    scroll:SetScrollChild(content)
    f.scroll, f.content, f.rows = scroll, content, {}

    f.listEmpty = Ink(content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), true)
    f.listEmpty:SetPoint("TOPLEFT", 4, -6)
    f.listEmpty:SetText(L["Nothing seen yet."])
end

local function Row(f, i)
    local row = f.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, f.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", f.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.45, 0.3, 0.1, 0.18)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.45, 0.3, 0.1, 0.28)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.mark = row:CreateTexture(nil, "OVERLAY")
    row.mark:SetSize(16, 16)
    row.mark:SetPoint("RIGHT", -4, 0)
    row.when = Ink(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), true)
    row.when:SetPoint("RIGHT", row.mark, "LEFT", -6, 0)
    row.name = Ink(row:CreateFontString(nil, "OVERLAY", "GameFontHighlight"))
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.when, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.who = Ink(row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), true)
    row.who:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 0)
    row.who:SetPoint("RIGHT", row.when, "LEFT", -6, 0)
    row.who:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(self)
        current = self.entry
        Refresh()
    end)
    f.rows[i] = row
    return row
end

local function PaintList(f)
    local shown = 0
    for _, entry in ipairs(History()) do
        local info = MountInfo(entry.mount)
        if info and not (settings.listMissing and info.collected) then
            shown = shown + 1
            local row = Row(f, shown)
            row.entry = entry
            row.icon:SetTexture(info.icon)
            row.name:SetText(info.name)
            row.who:SetText(ClassColour(entry.who or "?", entry.class)
                .. ((entry.zone and entry.zone ~= "") and ("  ·  " .. entry.zone) or ""))
            row.when:SetText(Ago(entry.at))
            row.mark:SetTexture(info.collected and "Interface\\RaidFrame\\ReadyCheck-Ready"
                or "Interface\\RaidFrame\\ReadyCheck-NotReady")
            row.sel:SetShown(entry == current)
            row:Show()
        end
    end
    for i = shown + 1, #f.rows do f.rows[i]:Hide() end
    f.content:SetHeight(math.max(10, shown * ROW_H))
    f.listEmpty:SetShown(shown == 0)
    f.listLong = shown > MAX_ROWS
    if f.scroll.oxedMinimalScrollBar then f.scroll.oxedMinimalScrollBar:SetShown(f.listLong) end
    return shown
end

-- The window is as tall as what it shows. It grows and shrinks at the bottom:
-- the top edge stays where the player put it.
local function FitWindow(f, rows)
    local height = PAPER_TOP + 12 + CARD_H + 8 + 22 + 32
    if rows then height = height + 4 + 28 + math.min(math.max(rows, 1), MAX_ROWS) * ROW_H end
    if f.fitted == height then return end
    f.fitted = height
    local left, top, screen = f:GetLeft(), f:GetTop(), UIParent:GetHeight()
    if left and top and screen then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - screen)
    end
    f:SetHeight(height)
end

Refresh = function()
    if not window then return end
    if not current then current = History()[1] end
    PaintCard(window.card, current)
    window.missingBox:SetChecked(settings.listMissing and true or false)
    local open = settings.listOpen and true or false
    window.fold.sign:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    window.fold.text:SetText(("%s (%d)"):format(L["Seen lately"], #History()))
    window.list:SetShown(open)
    FitWindow(window, open and PaintList(window) or nil)
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Mount Spy", 440, 560)
        optionsWindow = w
        w:AddCheckbox(settings, "auto", "Look at a player's mount when you target them")
        w:AddCheckbox(settings, "chat", "Say it in chat",
            "The mount as a link, and whether you have it. Each player and mount once.")
        w:AddCheckbox(settings, "onlyMissing", "Only for mounts you do not have",
            "The chat line and the window opening, not the list: that keeps every mount seen.")
        w:AddCheckbox(settings, "popup", "Open the window when a mount is spotted")
        w:AddCheckbox(settings, "tooltip", "The mount in a player's tooltip")
        w:AddCheckbox(settings, "inCombat", "In combat too",
            "The game often hides buffs in a fight, so mounts are missed there.")
        w:AddCheckbox(settings, "inInstances", "In dungeons, raids and delves")
        w:AddCheckbox(settings, "inPvP", "In battlegrounds and arenas")
        w:AddSlider(settings, "historyMax", "Mounts kept in the list", 10, 200, 10, "%s: %d")
        w:AddNote("/oxmountspy opens the window. The list is kept per character and is never shared with module settings.")
        w:SetHeight(math.max(200, 16 - w.cursorY))
    end
    optionsWindow:Show()
end

local function BuildWindow()
    if window then return end
    local f
    -- The game's portrait window; template names differ between clients and a
    -- missing one is an error, so each is tried.
    for _, tpl in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplate" }) do
        local ok, made = pcall(CreateFrame, "Frame", "OxedHubMountSpyWindow", UIParent, tpl)
        if ok and made then f = made break end
    end
    if not f then
        f = CreateFrame("Frame", "OxedHubMountSpyWindow", UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.1, 0.1, 0.1, 0.95)
    end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
    local portrait = f.PortraitContainer and f.PortraitContainer.portrait or f.portrait
    if f.SetPortraitToAsset then
        pcall(f.SetPortraitToAsset, f, ICON)
    elseif portrait and SetPortraitToTexture then
        pcall(SetPortraitToTexture, portrait, ICON)
    end
    if f.SetTitle then
        pcall(f.SetTitle, f, L["Mount Spy"])
    else
        local title = (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
        if not title then
            title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            title:SetPoint("TOP", 0, -6)
        end
        title:SetText(L["Mount Spy"])
    end
    if Look and Look.BuildPaper then f.paper = Look.BuildPaper(f, PAPER_TOP) end
    -- Room under the page for the "OxedHub" signature, which the page covered.
    if f.paper then f.paper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 22) end
    if OxedHub.Sign then pcall(OxedHub.Sign, OxedHub, f) end   -- the logo at once, not at the next sweep
    if not f.CloseButton then
        f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        f.CloseButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    end
    f.CloseButton:SetScript("OnClick", function() f:Hide() end)   -- the template's own click does nothing in combat
    f:SetSize(W, 300)   -- the height follows what is shown, see FitWindow
    f:SetPoint(settings.point or "CENTER", UIParent, settings.point or "CENTER", settings.x or 0, settings.y or 0)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- Kept by the top left corner, so folding the list never moves it.
        local left, top, screen = self:GetLeft(), self:GetTop(), UIParent:GetHeight()
        if not left or not top or not screen then return end
        settings.point, settings.x, settings.y = "TOPLEFT", left, top - screen
    end)
    f:Hide()
    tinsert(UISpecialFrames, "OxedHubMountSpyWindow")

    -- The gear on the top bar; the 50px left of it are the logo's.
    local opt = CreateFrame("Button", nil, f)
    opt:SetSize(26, 26)
    opt:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -32)
    opt.tex = opt:CreateTexture(nil, "ARTWORK")
    opt.tex:SetAllPoints()
    if not (Look and Look.SetFirst and Look.SetFirst(opt.tex, { "QuestLog-icon-setting", "GM-icon-settings" },
            { "Interface\\Buttons\\UI-OptionsButton" })) then
        opt.tex:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    end
    opt:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    opt:SetScript("OnClick", ShowOptions)
    opt:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Options"], 1, 1, 1)
        GameTooltip:Show()
    end)
    opt:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Look at your target now, whatever the automatic settings say.
    local look = Button(f, 130, L["Look at target"], function()
        if Known(UnitIsPlayer, "target") ~= true then Say(L["Mount Spy: target a player first."]) return end
        local mountID = MountOf("target")
        if mountID then
            local okGuid, guid = pcall(UnitGUID, "target")
            if okGuid and Plain(guid) then lastMount[guid] = mountID end
            local chat = settings.chat
            settings.chat = false
            Spotted("target", mountID)
            settings.chat = chat
        elseif mountID == false then
            Say(L["Mount Spy: your target is not on a mount."])
        else
            Say(L["Mount Spy: the game hides your target's buffs right now."])
        end
    end)
    look:SetPoint("RIGHT", opt, "LEFT", -60, 0)

    BuildCard(f)
    BuildList(f)
    f:SetScript("OnShow", function() Refresh() end)
    window = f
end

ShowWindow = function()
    if not settings then return end
    BuildWindow()
    window:Show()
    Refresh()
end

local function Toggle()
    if window and window:IsShown() then window:Hide() else ShowWindow() end
end

-- ── Tooltip ─────────────────────────────────────────────────────────────────

local function OnUnitTooltip(tooltip)
    if not (running and settings.tooltip) or tooltip ~= GameTooltip then return end
    if InCombatLockdown() and not settings.inCombat then return end
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    unit = ok and Plain(unit)
    if type(unit) ~= "string" then return end
    if Known(UnitIsPlayer, unit) ~= true then return end
    local mountID = MountOf(unit)
    if not mountID then return end
    local info = MountInfo(mountID)
    if not info then return end
    local mark = info.collected and "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
        or "|TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t"
    tooltip:AddLine(("|T%s:0|t %s %s"):format(info.icon or ICON, info.name, mark),
        info.collected and 0.5 or 1, info.collected and 1 or 0.55, info.collected and 0.5 or 0.55)
end

local hooked = false
local function HookTooltip()
    if hooked then return end
    hooked = true
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
            and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            pcall(OnUnitTooltip, tooltip)
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tooltip)
            pcall(OnUnitTooltip, tooltip)
        end)
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_TARGET_CHANGED" then
        pcall(CheckTarget)
    elseif event == "UNIT_AURA" then
        -- The target mounting up: buffs change in bursts, look once shortly after.
        if auraPending then return end
        auraPending = true
        C_Timer.After(AURA_CHECK, function()
            auraPending = false
            pcall(CheckTarget)
        end)
    elseif event == "NEW_MOUNT_ADDED" or event == "COMPANION_LEARNED" then
        spellToMount = nil
        if window and window:IsShown() then Refresh() end
    end
end)

local function Start()
    running = true
    events:RegisterEvent("PLAYER_TARGET_CHANGED")
    if events.RegisterUnitEvent then
        events:RegisterUnitEvent("UNIT_AURA", "target")
    else
        events:RegisterEvent("UNIT_AURA")
    end
    pcall(events.RegisterEvent, events, "NEW_MOUNT_ADDED")
    pcall(events.RegisterEvent, events, "COMPANION_LEARNED")
    HookTooltip()   -- checks running itself, so it can stay hooked
end

local function Stop()
    running = false
    events:UnregisterAllEvents()
    if window then window:Hide() end
end

SLASH_OXEDHUBMOUNTSPY1 = "/oxmountspy"
SlashCmdList.OXEDHUBMOUNTSPY = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "options" then return ShowOptions() end
    if not running then
        Say(L["Mount Spy is switched off. Turn it on in OxedHub's Modules page."])
        return
    end
    Toggle()
end

-- ── Registration ────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- A client without a Mount Journal has nothing to look mounts up in.
    if not (C_MountJournal and C_MountJournal.GetMountInfoByID) then return end

    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.mountspy
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.mountspy = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config
    History()

    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "mountspy",
        name     = "Mount Spy",
        version  = "1.1.0",
        added    = 20261211,
        updated  = 20261216,
        author   = "Oxed",
        category = "quests",
        keywords = { "mount", "mounts", "mount spy", "riding", "what mount", "collection", "mount journal", "spy", "model" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "Which mount a player rides, whether you have it, where it is from. /oxmountspy",
        icon     = ICON,
        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,
        OnOpen = function() Toggle() end,

        OnEnable = function(_, cfg)
            settings = cfg
            History()
            Start()
        end,

        OnDisable = function()
            Stop()
        end,
    })
end)
