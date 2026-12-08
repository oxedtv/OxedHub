-- ============================================================================
-- Quality of Life: Soulstone (part of the Quality of Life module)
-- For a warlock on the main game: a small panel beside the Healthstones list.
--   * who carries your Soulstone and for how long, or that nobody does;
--   * when the spell is ready again;
--   * one button that stones the player you pinned (or your target);
--   * the group below it, healers and tanks first: click a name to pin it.
--
-- Settings live in OxedHubDB.modules.qualityoflife (the ss* keys in DEFAULTS
-- in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop / Build.
--
-- ⚠ Notes for whoever edits this next:
--   * The cast button is a SecureActionButton, which makes the whole panel
--     protected: in combat it cannot be shown, hidden, moved or resized, and
--     the button's macro cannot change. Everything that does so waits for
--     PLAYER_REGEN_ENABLED; in a fight only the texts change.
--   * Auras and cooldowns can read back secret or empty in combat. A holder
--     is only ever cleared out of combat; in a fight the last good read stays.
--   * The pinned name is also written to Buff Reminder's "Soulstone always
--     goes on", so both agree.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Soul = {}
OxedHub.QoLSoulstone = Soul

local PREFIX = "|cff00ccffOxedHub:|r "
local SOULSTONE_ID = 20707
local STONE_DURATION = 15 * 60      -- seconds the buff lasts on someone
local ROW_H, PANEL_W, MAX_ROWS = 16, 220, 8
local TOP_H = 76                    -- header, holder line and button
local ICON_FALLBACK = "Interface\\Icons\\Spell_Shadow_SoulGem"

local settings
local running = false
local isWarlock = false
local myName
local events = CreateFrame("Frame")

local roster = {}                   -- { name, full, class, role, dead } out of combat
local holder                        -- { name, class, expires (GetTime), dead }
local cdEnds = 0                    -- GetTime() when the spell is ready again
local readyAnnounced = true
local pendingTarget                 -- name from UNIT_SPELLCAST_SENT
local needLayout = false            -- a change that has to wait for the end of combat
local previewing = false
local panel
local Refresh                       -- defined with the panel
local StartTicking                  -- defined below Refresh

-- ── Small helpers ───────────────────────────────────────────────────────────

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function BareName(name)
    name = Plain(name)
    if type(name) ~= "string" or name == "" then return nil end
    return name:match("^([^%-]+)") or name
end

local function StoneName()
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, SOULSTONE_ID)
        if ok and Plain(name) then return name end
    end
    return "Soulstone"
end

local function StoneIcon()
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, SOULSTONE_ID)
        if ok and Plain(icon) then return icon end
    end
    return ICON_FALLBACK
end

local function KnowsSoulstone()
    if not IsPlayerSpell then return false end
    local ok, yes = pcall(IsPlayerSpell, SOULSTONE_ID)
    return ok and Plain(yes) == true
end

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. index end
    else
        units[1] = "player"
        for index = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. index end
    end
    return units
end

local function ClassColour(name, class)
    local colour = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if colour and colour.colorStr then return "|c" .. colour.colorStr .. name .. "|r" end
    return name
end

local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- Buff Reminder keeps its own copy of the pinned name; keep them alike.
local function BuffReminderTable()
    local modules = OxedHubDB and OxedHubDB.modules
    local br = modules and modules.buffreminder
    return type(br) == "table" and br or nil
end

local function PinnedName()
    local name = settings and settings.ssTarget
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

-- ── What is known ───────────────────────────────────────────────────────────

local ROLE_RANK = { HEALER = 1, TANK = 2, DAMAGER = 3, NONE = 4 }

local function ReadRoster()
    if InCombatLockdown() then return end
    local list, seen = {}, {}
    for _, unit in ipairs(GroupUnits()) do
        local okName, full = pcall(GetUnitName, unit, true)
        full = okName and Plain(full) or nil
        local name = BareName(full)
        if name and name ~= myName and not seen[name] then
            seen[name] = true
            local okClass, _, class = pcall(UnitClass, unit)
            local okRole, role = pcall(UnitGroupRolesAssigned, unit)
            local okDead, dead = pcall(UnitIsDeadOrGhost, unit)
            list[#list + 1] = {
                name = name, full = full,
                class = okClass and Plain(class) or nil,
                role = okRole and Plain(role) or "NONE",
                dead = okDead and Plain(dead) == true,
                unit = unit,
            }
        end
    end
    table.sort(list, function(a, b)
        local ra, rb = ROLE_RANK[a.role] or 4, ROLE_RANK[b.role] or 4
        if ra ~= rb then return ra < rb end
        return a.name < b.name
    end)
    roster = list
end

-- Who has the stone: read from the group's auras. Only trusted out of combat;
-- in a fight a read that finds nothing is ignored.
local function ScanHolder()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return end
    local stone = StoneName()
    local found
    for _, unit in ipairs(GroupUnits()) do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, stone, "HELPFUL|PLAYER")
        if ok and type(aura) == "table" then
            local expires = Plain(aura.expirationTime)
            local okName, name = pcall(UnitName, unit)
            name = okName and BareName(name)
            if name then
                local okClass, _, class = pcall(UnitClass, unit)
                local okDead, dead = pcall(UnitIsDeadOrGhost, unit)
                found = {
                    name = name,
                    class = okClass and Plain(class) or nil,
                    expires = type(expires) == "number" and expires > 0 and expires or nil,
                    dead = okDead and Plain(dead) == true,
                }
                break
            end
        end
    end
    if found then
        if not found.expires and holder and holder.name == found.name then found.expires = holder.expires end
        holder = found
    elseif not InCombatLockdown() then
        holder = nil
    end
end

local function ReadCooldown()
    if not (C_Spell and C_Spell.GetSpellCooldown) then return end
    local ok, info = pcall(C_Spell.GetSpellCooldown, SOULSTONE_ID)
    if not ok or type(info) ~= "table" then return end
    local start, duration = Plain(info.startTime), Plain(info.duration)
    if type(start) ~= "number" or type(duration) ~= "number" then return end   -- secret: keep the old one
    if duration > 2 then                    -- longer than a global cooldown
        cdEnds = start + duration
    elseif start == 0 then
        cdEnds = 0
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

local function OnSent(unit, target, _, spellID)
    if unit ~= "player" or tonumber(Plain(spellID)) ~= SOULSTONE_ID then return end
    pendingTarget = BareName(target)
end

local function OnCast(unit, _, spellID)
    if unit ~= "player" or tonumber(Plain(spellID)) ~= SOULSTONE_ID then return end
    local name = pendingTarget
    pendingTarget = nil
    if name then
        local class
        for _, member in ipairs(roster) do
            if member.name == name then class = member.class break end
        end
        holder = { name = name, class = class, expires = GetTime() + STONE_DURATION }
    end
    readyAnnounced = false
    C_Timer.After(0.2, function() ReadCooldown() if Refresh then Refresh() end end)
end

local function OnRoster()
    if not InCombatLockdown() then
        ReadRoster()
        ScanHolder()
        needLayout = true
    end
    if Refresh then Refresh() end
end

events:SetScript("OnEvent", function(_, event, ...)
    if not running then return end
    if event == "UNIT_SPELLCAST_SENT" then
        pcall(OnSent, ...)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        pcall(OnCast, ...)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD"
        or event == "PLAYER_ROLES_ASSIGNED" then
        pcall(OnRoster)
    elseif event == "PLAYER_REGEN_ENABLED" then
        needLayout = true
        pcall(OnRoster)
    elseif event == "SPELLS_CHANGED" then
        if Refresh then needLayout = true Refresh() end
    end
end)

-- ── The panel ───────────────────────────────────────────────────────────────

local function SavePosition(frame)
    local point, _, relative, x, y = frame:GetPoint()
    settings.ssPoint, settings.ssRelative, settings.ssX, settings.ssY = point, relative, x, y
end

local function PlacePanel(frame)
    if InCombatLockdown() then return end
    frame:ClearAllPoints()
    frame:SetPoint(settings.ssPoint or "CENTER", UIParent, settings.ssRelative or settings.ssPoint or "CENTER",
        settings.ssX or 360, settings.ssY or -80)
end

local function StartDrag()
    if panel and not InCombatLockdown() then panel:StartMoving() end
end
local function StopDrag()
    if not panel then return end
    panel:StopMovingOrSizing()
    if not InCombatLockdown() then SavePosition(panel) end
end

-- The macro the button runs. Only changed out of combat.
local function UpdateButton()
    if not panel or InCombatLockdown() then return false end
    local stone = StoneName()
    local pinned = PinnedName()
    local fullTarget = pinned
    for _, member in ipairs(roster) do
        if member.name == pinned then fullTarget = member.full break end
    end
    local text
    if fullTarget then
        -- Not in the group (or out of reach): fall through to the target.
        text = ("/cast [@%s,exists][] %s"):format(fullTarget, stone)
    else
        text = ("/cast %s"):format(stone)
    end
    panel.cast:SetAttribute("type", "macro")
    panel.cast:SetAttribute("macrotext", text)
    panel.cast:SetText(pinned and (L["Stone %s"]):format(pinned) or L["Stone your target"])
    return true
end

local function Pin(name)
    if previewing or not settings then return end
    if InCombatLockdown() then
        print(PREFIX .. L["the Soulstone pin changes after combat."])
        return
    end
    if settings.ssTarget == name then name = "" end
    settings.ssTarget = name or ""
    local br = BuffReminderTable()
    if br then br.soulstoneTarget = settings.ssTarget end
    UpdateButton()
    Refresh()
end

local function GetRow(index)
    local row = panel.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp")
    row.mark = row:CreateTexture(nil, "OVERLAY")
    row.mark:SetSize(12, 12)
    row.mark:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.role = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.role:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.role:SetJustifyH("RIGHT")
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", row, "LEFT", 22, 0)
    row.label:SetPoint("RIGHT", row.role, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
    row:SetScript("OnClick", function(self) Pin(self.entryName) end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.entryName or "")
        if self.entryName and self.entryName == PinnedName() then
            GameTooltip:AddLine(L["Pinned: the button stones this player. Click to unpin."], 1, 1, 1, true)
        else
            GameTooltip:AddLine(L["Click: the button stones this player."], 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.rows[index] = row
    return row
end

local function MakeCastButton(parent)
    -- ⚠ A missing template is an error, not nil: ask inside pcall.
    for _, template in ipairs({ "SecureActionButtonTemplate,UIPanelButtonTemplate", "SecureActionButtonTemplate" }) do
        local ok, button = pcall(CreateFrame, "Button", "OxedHubSoulstoneCast", parent, template)
        if ok and button then return button end
    end
    return nil
end

local function BuildPanel()
    if panel then return panel end
    if InCombatLockdown() then return nil end
    -- Unnamed on purpose: a small panel, not a window, so no signature.
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(PANEL_W, TOP_H)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", StartDrag)
    f:SetScript("OnDragStop", StopDrag)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.05, 0.07, 0.85)
        f:SetBackdropBorderColor(0.45, 0.25, 0.55, 0.9)
    end

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(16, 16)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -6)
    f.icon:SetTexture(StoneIcon())

    f.cd = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.cd:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    f.cd:SetJustifyH("RIGHT")

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.title:SetPoint("RIGHT", f.cd, "LEFT", -4, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.title:SetText(StoneName())

    f.holder = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.holder:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -28)
    f.holder:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -28)
    f.holder:SetJustifyH("LEFT")
    f.holder:SetWordWrap(false)

    f.cast = MakeCastButton(f)
    if f.cast then
        f.cast:SetSize(PANEL_W - 12, 22)
        f.cast:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -46)
        f.cast:RegisterForClicks("AnyUp", "AnyDown")
        if not f.cast:GetFontString() then
            -- No button look in this client: a plain label at least.
            local label = f.cast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            label:SetAllPoints()
            f.cast:SetFontString(label)
        end
        f.cast:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(StoneName())
            local pinned = PinnedName()
            if pinned then
                GameTooltip:AddLine((L["Casts it on %s; on your target if they are not in the group."]):format(pinned), 1, 1, 1, true)
            else
                GameTooltip:AddLine(L["Casts it on your target. Click a name below to pin someone."], 1, 1, 1, true)
            end
            GameTooltip:AddLine(L["On a dead player it brings them back."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        f.cast:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    f.rows = {}
    panel = f
    PlacePanel(f)
    f:Hide()
    if OxedHub.HideInPetBattle then OxedHub:HideInPetBattle(f) end
    UpdateButton()
    return f
end

local function ShouldShow()
    if not (running and settings and settings.ssPanel and isWarlock) then return false end
    if previewing then return true end
    if not KnowsSoulstone() then return false end
    if not IsInGroup() and not settings.ssSolo then return false end
    return true
end

local function PreviewData()
    return {
        { name = "Brenna", class = "PRIEST", role = "HEALER" },
        { name = "Aldric", class = "WARRIOR", role = "TANK" },
        { name = "Corvin", class = "MAGE", role = "DAMAGER" },
        { name = "Dahlia", class = "ROGUE", role = "DAMAGER" },
    }, { name = "Brenna", class = "PRIEST", expires = GetTime() + 9 * 60 + 12 }
end

local ROLE_TEXT = { HEALER = "healer", TANK = "tank", DAMAGER = "", NONE = "" }

-- The texts: safe in combat.
local function DrawTexts(list, stone)
    local now = GetTime()
    if cdEnds > now then
        panel.cd:SetText(Clock(cdEnds - now))
        panel.cd:SetTextColor(1, 0.3, 0.3)
    else
        panel.cd:SetText(L["Ready"])
        panel.cd:SetTextColor(0.25, 1, 0.25)
    end

    if stone then
        local text = (L["On %s"]):format(ClassColour(stone.name, stone.class))
        if stone.dead then
            text = text .. "  |cffff4040" .. L["dead: click to bring back"] .. "|r"
        elseif stone.expires and stone.expires > now then
            text = text .. "  |cff9d9d9d" .. Clock(stone.expires - now) .. "|r"
        end
        panel.holder:SetText(text)
    else
        panel.holder:SetText("|cffffa040" .. L["Not on anyone"] .. "|r")
    end

    local pinned = PinnedName()
    for index, row in ipairs(panel.rows) do
        local entry = list[index]
        if entry and row:IsShown() then
            local label = ClassColour(entry.name, entry.class)
            if entry.dead then label = label .. " |cffff4040" .. L["(dead)"] .. "|r" end
            row.label:SetText(label)
            row.role:SetText(L[ROLE_TEXT[entry.role] or ""] or "")
            row.mark:SetShown(entry.name == pinned)
        end
    end
end

-- Size, rows and visibility: out of combat only (the panel is protected).
local function Layout(list)
    local shown = math.min(#list, MAX_ROWS)
    for index = 1, shown do
        local entry = list[index]
        local row = GetRow(index)
        row.entryName = entry.name
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -TOP_H - (index - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -TOP_H - (index - 1) * ROW_H)
        row:Show()
    end
    for index = shown + 1, #panel.rows do
        panel.rows[index].entryName = nil
        panel.rows[index]:Hide()
    end
    panel:SetHeight(TOP_H + shown * ROW_H + (shown > 0 and 4 or 0))
    UpdateButton()
end

local function Draw()
    local combat = InCombatLockdown()
    local want = ShouldShow()
    if not want then
        if panel and panel:IsShown() and not combat then panel:Hide() end
        return
    end
    if not panel then
        if combat then return end
        BuildPanel()
        needLayout = true
    end
    if not panel then return end

    local list, stone
    if previewing then
        list, stone = PreviewData()
    else
        if not combat then ScanHolder() end
        ReadCooldown()
        list, stone = roster, holder
        if stone and stone.expires and stone.expires <= GetTime() then
            holder, stone = nil, nil
        end
    end

    if not combat then
        if needLayout or not panel:IsShown() then
            Layout(list)
            needLayout = false
        end
        if not panel:IsShown() then panel:Show() end
    end
    if panel:IsShown() then DrawTexts(list, stone) end

    -- The spell came off cooldown.
    if not readyAnnounced and cdEnds <= GetTime() then
        readyAnnounced = true
        if settings.ssReadySound and PlaySound and SOUNDKIT then
            PlaySound(SOUNDKIT.READY_CHECK or 8960)
        end
    end
end

local drawQueued = false
Refresh = function()
    if drawQueued then return end
    drawQueued = true
    C_Timer.After(0.1, function()
        drawQueued = false
        pcall(Draw)
        if panel and panel:IsShown() and StartTicking then StartTicking() end
    end)
end

-- Once a second while the panel is up: the clocks.
local ticking = false
local function Tick()
    if not running or not (panel and panel:IsShown()) then
        ticking = false
        return
    end
    pcall(Draw)
    C_Timer.After(1, Tick)
end

StartTicking = function()
    if ticking then return end
    ticking = true
    C_Timer.After(1, Tick)
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local EVENTS = {
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD", "PLAYER_ROLES_ASSIGNED", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
}

-- Hiding a protected panel in a fight is refused: wait for the end of it,
-- even when the module was switched off meanwhile.
local hideLater = CreateFrame("Frame")
hideLater:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if panel and panel:IsShown() and not ShouldShow() then panel:Hide() end
end)

local function HidePanel()
    if panel and panel:IsShown() then
        if InCombatLockdown() then
            hideLater:RegisterEvent("PLAYER_REGEN_ENABLED")
        else
            panel:Hide()
        end
    end
end

function Soul:Apply()
    events:UnregisterAllEvents()
    if not (running and settings) then
        HidePanel()
        return
    end
    local _, class = UnitClass("player")
    isWarlock = Plain(class) == "WARLOCK"
    myName = BareName(UnitName("player"))
    if not (isWarlock and settings.ssPanel) then
        HidePanel()
        return
    end
    -- An old pin from Buff Reminder, the first time.
    if PinnedName() == nil then
        local br = BuffReminderTable()
        if br and type(br.soulstoneTarget) == "string" and br.soulstoneTarget ~= "" then
            settings.ssTarget = br.soulstoneTarget
        end
    end
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    if not InCombatLockdown() then
        ReadRoster()
        needLayout = true
    end
    Refresh()
    C_Timer.After(0.3, StartTicking)
end

function Soul:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Soul:Stop()
    running = false
    previewing = false
    events:UnregisterAllEvents()
    HidePanel()
end

function Soul:TogglePreview()
    if not running then
        print(PREFIX .. L["switch Quality of Life on first (Enabled on its card)."])
        return
    end
    if not isWarlock then
        print(PREFIX .. L["the Soulstone panel is for warlocks."])
        return
    end
    if InCombatLockdown() then
        print(PREFIX .. L["the Soulstone panel changes after combat."])
        return
    end
    previewing = not previewing
    needLayout = true
    Refresh()
    C_Timer.After(0.3, StartTicking)
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- Under the Healthstones options, in the same tab.

function Soul:Build(left, right, config)
    settings = settings or config
    local function Changed() Soul:Apply() end
    -- Only a warlock has any use for these, so nobody else sees them.
    local _, class = UnitClass("player")
    if Plain(class) ~= "WARLOCK" then return end

    right:Heading("Soulstone")
    right:AddCheckbox(settings, "ssPanel", "Show the Soulstone panel",
        "Warlocks: who has your Soulstone, when it is ready, and a button that casts it on the player you pinned.", Changed)
    right:AddCheckbox(settings, "ssSolo", "Show it outside a group too", nil, Changed)
    right:AddCheckbox(settings, "ssReadySound", "Play a sound when Soulstone is ready again", nil, Changed)
    right:AddNote("Click a name in the panel to pin it; the pin is shared with Buff Reminder. The panel cannot move or change size in a fight. /oxss test shows a made-up group.")
end

-- ── Slash command ───────────────────────────────────────────────────────────

SLASH_OXEDHUBSOULSTONE1 = "/oxss"
SlashCmdList.OXEDHUBSOULSTONE = function(msg)
    msg = (type(msg) == "string" and msg or ""):lower():match("^%s*(%S*)")
    if msg == "test" then
        Soul:TogglePreview()
    elseif msg == "reset" then
        if settings and not InCombatLockdown() then
            settings.ssPoint, settings.ssRelative, settings.ssX, settings.ssY = nil, nil, nil, nil
            if panel then PlacePanel(panel) end
        end
    elseif OxedHub.QoLShowOptions then
        OxedHub.QoLShowOptions("healthstones")
    end
end
