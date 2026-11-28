-- ============================================================================
-- Quality of Life (built-in OxedHub module)
-- Small conveniences, each its own switch:
--
--   * Handy Lockpick (rogues, and mechagnomes with Skeleton Pinkie):
--     right-click a locked lockbox in your bags to pick it.
--
-- ⚠ Notes for whoever edits this next:
--   * Handy Lockpick puts a SecureActionButton over the bag slot while the
--     mouse is on a lockbox. A secure button can only be shown, moved or
--     given a macro out of combat, so everything happens only while
--     InCombatLockdown() is false, and PLAYER_REGEN_DISABLED (which still
--     allows it) hides the button on the way into a fight.
--   * The left button passes through to the bag slot (drag, pick up); only
--     the right button is the button's own.
--   * Whether a box is locked is read from its tooltip: a "Locked" line in
--     white can be picked, in red your skill is too low.
--   * Not at a bank, mailbox, merchant or trade window: there a right-click
--     on a bag item means something else.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled  = false,   -- off until the player switches it on
    lockpick = true,    -- Handy Lockpick
}

local settings
local optionsWindow
local running = false

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- ── Handy Lockpick ──────────────────────────────────────────────────────────

local ROGUE_PICK_LOCK = 1804
local PINKIE = 312890              -- Mechagnome: Skeleton Pinkie
local LOCKED_TEXT = LOCKED or "Locked"
local NPC_BANK, NPC_GUILDBANK, NPC_MAIL, NPC_TRADE, NPC_MERCHANT = 8, 10, 17, 1, 5
local NPC_CHAR_BANK, NPC_ACCOUNT_BANK = 67, 68

local pickButton                   -- the secure button, built on first use
local hookedTooltip = false
local lockEvents = CreateFrame("Frame")

-- The spell this character picks locks with, or nil.
local function PickLockSpell()
    local _, _, classID = UnitClass("player")
    local _, _, raceID = UnitRace("player")
    local spell
    if classID == 4 then spell = ROGUE_PICK_LOCK elseif raceID == 37 then spell = PINKIE end
    if not spell then return nil end
    if IsPlayerSpell and not IsPlayerSpell(spell) then return nil end
    return spell
end

local function SpellName(spell)
    if C_Spell and C_Spell.GetSpellName then return Plain(C_Spell.GetSpellName(spell)) end
    if GetSpellInfo then return Plain((GetSpellInfo(spell))) end
    return nil
end

local function Interacting(kind)
    local m = C_PlayerInteractionManager
    if not (m and m.IsInteractingWithNpcOfType) then return false end
    local ok, yes = pcall(m.IsInteractingWithNpcOfType, kind)
    return ok and Plain(yes) == true
end

local function BusyElsewhere()
    return Interacting(NPC_BANK) or Interacting(NPC_GUILDBANK) or Interacting(NPC_MAIL)
        or Interacting(NPC_TRADE) or Interacting(NPC_MERCHANT)
        or Interacting(NPC_CHAR_BANK) or Interacting(NPC_ACCOUNT_BANK)
        or (MerchantFrame and MerchantFrame:IsShown())
end

-- A white "Locked" line near the top of the tooltip: pickable.
local function IsPickable(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return false end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    for i = 2, math.min(#data.lines, 5) do
        local line = data.lines[i]
        local text = line and Plain(line.leftText)
        if type(text) == "string" and text:find(LOCKED_TEXT, 1, true) then
            local c = line.leftColor
            if c and c.GetRGB then
                local r, g, b = c:GetRGB()
                -- Red: the skill is too low to open it.
                if r > 0.9 and g < 0.3 and b < 0.3 then return false end
            end
            return true
        end
    end
    return false
end

local function MouseFocus()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        return foci and foci[1]
    end
    return GetMouseFocus and GetMouseFocus()
end

local function HidePickButton()
    if not pickButton or InCombatLockdown() then return end
    pickButton:Hide()
    pickButton.bag, pickButton.slot, pickButton.owner = nil, nil, nil
    pickButton:SetScript("OnUpdate", nil)
end

local function PickButton_OnEnter(self)
    if not (self.bag and self.slot) then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    self.ownTooltip = true
    GameTooltip:SetBagItem(self.bag, self.slot)
    self.ownTooltip = false
    GameTooltip:AddLine(L["<Right-click to pick the lock>"], 0.4, 0.73, 1, true)
    GameTooltip:Show()
end

local function BuildPickButton()
    if pickButton then return end
    local b = CreateFrame("Button", "OxedHubLockpickButton", UIParent, "SecureActionButtonTemplate")
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    b:RegisterForClicks("RightButtonUp", "RightButtonDown")
    if b.SetPassThroughButtons then b:SetPassThroughButtons("LeftButton") end
    b:SetAttribute("type2", "macro")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.4, 0.73, 1, 0.25)
    b:SetScript("OnEnter", PickButton_OnEnter)
    b:SetScript("OnLeave", function()
        GameTooltip:Hide()
        HidePickButton()
    end)
    b:Hide()
    pickButton = b
end

-- Gone once the bag slot under it is closed.
local function WatchOwner(self)
    if not (self.owner and self.owner:IsVisible()) then HidePickButton() end
end

local function ShowPickButton(owner, bag, slot)
    local spell = PickLockSpell()
    local name = spell and SpellName(spell)
    if not name then return end
    BuildPickButton()
    local b = pickButton
    b.bag, b.slot, b.owner = bag, slot, owner
    b:SetAttribute("macrotext2", ("/cast %s\n/use %d %d"):format(name, bag, slot))
    local x, y = owner:GetCenter()
    local w, h = owner:GetSize()
    if not (x and y and w and h) then return end
    local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    b:ClearAllPoints()
    b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * scale, y * scale)
    b:SetSize(w * scale, h * scale)
    b:SetScript("OnUpdate", WatchOwner)
    b:Show()
end

-- Called after the game fills the tooltip for a bag slot.
local function OnSetBagItem(_, bag, slot)
    if not (running and settings.lockpick) then return end
    if pickButton and pickButton.ownTooltip then return end
    if type(bag) ~= "number" or type(slot) ~= "number" then return end
    if pickButton and pickButton:IsShown() and pickButton.bag == bag and pickButton.slot == slot then return end
    -- Next frame: the mouse focus and the tooltip have settled.
    C_Timer.After(0, function()
        if InCombatLockdown() or not running or not settings.lockpick then return end
        if not PickLockSpell() or BusyElsewhere() then return end
        if GetCursorInfo() or (SpellIsTargeting and SpellIsTargeting()) then return end
        local owner = MouseFocus()
        if not (owner and owner.GetBagID and owner.GetID) then return end
        local okBag, ownerBag = pcall(owner.GetBagID, owner)
        if not okBag or ownerBag ~= bag or owner:GetID() ~= slot then return end
        if not IsPickable(bag, slot) then return end
        ShowPickButton(owner, bag, slot)
    end)
end

lockEvents:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed here, and not once the fight has begun.
        HidePickButton()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if spellID == ROGUE_PICK_LOCK or spellID == PINKIE then HidePickButton() end
    end
end)

local function StartLockpick()
    if not PickLockSpell() then return end
    if not hookedTooltip and GameTooltip and GameTooltip.SetBagItem then
        hookedTooltip = true
        hooksecurefunc(GameTooltip, "SetBagItem", OnSetBagItem)
    end
    lockEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
    pcall(lockEvents.RegisterUnitEvent, lockEvents, "UNIT_SPELLCAST_SUCCEEDED", "player")
end

local function StopLockpick()
    lockEvents:UnregisterAllEvents()
    HidePickButton()
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Apply()
    if running and settings.lockpick then StartLockpick() else StopLockpick() end
end

local function Start()
    running = true
    Apply()
end

local function Stop()
    running = false
    StopLockpick()
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Quality of Life", 440, 260)
        optionsWindow = w
        w:AddCheckbox(settings, "lockpick", "Handy Lockpick: right-click a lockbox to pick it",
            "Rogues, and mechagnomes with Skeleton Pinkie. Out of combat.", Apply)
        w:AddNote("A lockbox your skill is too low for is left alone. The lockpick does nothing at a bank, mailbox, merchant or trade window, where a right-click on a bag item does something else. Quest Item Alert is its own module.")
        if w.AddModuleLinks then w:AddModuleLinks("Related modules", { "questitemalert" }) end
    end
    optionsWindow:Show()
end

-- ── Login ───────────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.qualityoflife
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.qualityoflife = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "qualityoflife",
        name     = "Quality of Life",
        version  = "1.0.0",
        added    = 20261128,
        updated  = 20261128,
        author   = "Oxed",
        category = "items",
        keywords = { "quality of life", "qol", "lockpick", "pick lock", "lockbox", "rogue", "mechagnome" },
        desc     = "Small conveniences, each a switch: right-click a lockbox to pick it (rogues).",
        icon     = "Interface\\Icons\\INV_Misc_Lockbox_1",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg)
            settings = cfg
            Start()
        end,
        OnDisable = function()
            Stop()
        end,
    })
end)
