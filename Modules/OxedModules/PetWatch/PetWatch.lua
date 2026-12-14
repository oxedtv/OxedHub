-- ============================================================================
-- Pet Watch (built-in OxedHub module, both clients)
-- Icons on screen when a permanent pet needs you, for every class that keeps
-- one: hunters, warlocks, Unholy death knights and Frost mages.
--
--   * Status: the pet is missing, dead, or left on Passive. A warlock with
--     Grimoire of Sacrifice is told when the sacrifice buff is gone instead.
--   * Low health, with the percentage.
--   * Crowd control on the pet: the effect's own icon and time left.
--
-- Builds that play without a pet on purpose are never nagged (PetKind).
-- Hunter Pets is the Forever bestiary and feeding; Buff Reminder has the
-- buttons that call a pet. This one only warns, and also in a fight.
--
-- ⚠ Notes for whoever edits this next:
--   * Pet health is a secret in combat. A step curve turns it into alpha 1 or
--     0 inside the game and SetAlpha takes the answer, so nothing may animate
--     the alpha of the low health slot itself: only its child textures. For the
--     same reason a low health SOUND is possible only while health is plain.
--   * Pet debuffs are secret too. The game's own aura container draws the
--     crowd control icon; it is built out of combat and its button is set up
--     only inside initializeFrame. It is hidden through its host's alpha, never
--     by Show / Hide in a fight.
--   * Without the container (and for the sound) crowd control is read off the
--     pet bar: the game greys what the pet cannot do. See BarSaysControlled.
--   * C_UnitAuras.AddAuraSound is refused for addons: never use it for roots.
--   * Buff reads come back empty at random in combat, so the sacrifice buff is
--     read only out of combat and remembered for the fight.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local ICON = "Interface\\Icons\\Ability_Hunter_MendPet"
local BASE = 48             -- icons are built at this size, the root is scaled
local STEP = 84             -- from one icon to the next: room for the words
local LOOK_EVERY = 0.5
local GONE_HOLD = 1.5       -- a pet has to be gone this long: demons swap
local MOUNT_PAUSE = 3       -- the pet comes back on its own after a dismount
local ZONE_PAUSE = 5        -- and after a loading screen
local CC_HOLD = 0.3
local MIN_REFIRE = 6        -- seconds between two sounds of one kind
local LOW_REARM = 10        -- health must climb this far above the line again

local DEFAULTS = {
    enabled      = false,  -- off until the player switches it on (see ModuleAPI:Register)
    missing      = true,
    passive      = true,
    low          = true,
    lowAt        = 30,     -- %
    cc           = true,
    when         = "instance",  -- "combat", "instance" (and any fight), "always"
    size         = 56,
    grow         = "RIGHT",
    words        = true,
    locked       = false,
    soundOn      = true,
    soundMissing = "",     -- OxedHub sounds; empty plays the raid warning
    soundPassive = "",
    soundLow     = "",
    soundCC      = "",
    point = "CENTER", rel = "CENTER", x = 0, y = -150,
}

local SPELL = {
    CALL_PET = 883, REVIVE_PET = 982, LONE_WOLF = 155228, UNBREAKABLE_BOND = 1223323,
    IMP = 688, FELGUARD = 30146, SACRIFICE = 108503, SACRIFICE_BUFF = 196099,
    GHOUL = 46584, WATER_ELEMENTAL = 31687, LONELY_WINTER = 205024,
}
local DEMONS = { 688, 697, 712, 691, 30146 }
local SPEC = { MARKSMANSHIP = 254, DEMONOLOGY = 266, UNHOLY = 252, FROST_MAGE = 64 }
local PET_CLASSES = { HUNTER = true, WARLOCK = true, DEATHKNIGHT = true, MAGE = true }

local PASSIVE_ICON = 132311
local CC_ICON = 135860

local COLOURS = {
    missing   = { 0.95, 0.15, 0.1 },
    dead      = { 0.95, 0.15, 0.1 },
    sacrifice = { 0.65, 0.3, 1 },
    passive   = { 0.3, 0.65, 1 },
    low       = { 1, 0.5, 0.05 },
    cc        = { 1, 0.82, 0.1 },
}

local settings
local running = false
local inCombat = false
local optionsWindow
local root
local slots = {}            -- status, low, cc
local layoutPending = false
local ticker
local queued = false
local quietUntil = 0
local Evaluate              -- forward declared: the events below call it

local function IsSecret(v) return issecretvalue and issecretvalue(v) or false end

-- true / false, or nil when the game will not say.
local function Ask(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) then return nil end
    return value and true or false
end

local function Number(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

local function Knows(spellID)
    return Ask(IsPlayerSpell, spellID) == true
end

local function SpellIcon(spellID)
    local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
    local ok, icon = pcall(get, spellID)
    return ok and icon or ICON
end

local function PlayerClass()
    local _, class = UnitClass("player")
    return class
end

local function SpecID()
    if not (GetSpecialization and GetSpecializationInfo) then return nil end
    local ok, id = pcall(function() return (GetSpecializationInfo(GetSpecialization())) end)
    return ok and id or nil
end

-- ── Should this character have a pet ────────────────────────────────────────

local sacrificeUp = true    -- the last plain answer; true so a guess never nags

local function ReadSacrifice()
    if inCombat or not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and Ask(C_Secrets.ShouldAurasBeSecret) ~= false then return end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, SPELL.SACRIFICE_BUFF)
    if ok and not IsSecret(aura) then sacrificeUp = aura ~= nil end
end

-- The icon for a missing pet, or nil when this build plays without one.
-- A second value, true, means a Grimoire of Sacrifice build.
local function PetKind()
    local class = PlayerClass()
    if class == "HUNTER" then
        if not Knows(SPELL.CALL_PET) or Knows(SPELL.LONE_WOLF) then return nil end
        -- Marksmanship knows Call Pet either way; only this talent gives a pet.
        if SpecID() == SPEC.MARKSMANSHIP and not Knows(SPELL.UNBREAKABLE_BOND) then return nil end
        return SPELL.CALL_PET
    elseif class == "WARLOCK" then
        if Knows(SPELL.SACRIFICE) then return SPELL.SACRIFICE, true end
        for _, id in ipairs(DEMONS) do
            if Knows(id) then
                return SpecID() == SPEC.DEMONOLOGY and SPELL.FELGUARD or id
            end
        end
    elseif class == "DEATHKNIGHT" then
        if SpecID() == SPEC.UNHOLY and Knows(SPELL.GHOUL) then return SPELL.GHOUL end
    elseif class == "MAGE" then
        if SpecID() == SPEC.FROST_MAGE and Knows(SPELL.WATER_ELEMENTAL)
            and not Knows(SPELL.LONELY_WINTER) then
            return SPELL.WATER_ELEMENTAL
        end
    end
    return nil
end

-- ── What the pet is doing ───────────────────────────────────────────────────

local lastPet = "alive"

-- "alive", "dead" or "gone". When the game will not say, the last answer stands.
local function PetState()
    local exists = Ask(UnitExists, "pet")
    if exists == false then
        lastPet = "gone"
    elseif exists then
        local dead = Ask(UnitIsDead, "pet")
        if dead ~= nil then
            lastPet = dead and "dead" or "alive"
        elseif lastPet == "gone" then
            lastPet = "alive"
        end
    end
    return lastPet
end

local function IsPassive()
    if not GetPetActionInfo then return false end
    for i = 1, (NUM_PET_ACTION_SLOTS or 10) do
        local ok, name, _, _, active = pcall(GetPetActionInfo, i)
        if ok and not IsSecret(name) and name == "PET_MODE_PASSIVE" then
            return not IsSecret(active) and active == true
        end
    end
    return false
end

-- The game greys pet buttons the pet cannot use now. Stunned or feared, every
-- order (Attack, Follow...) or every ability greys together. The stances never
-- do: a grey stance means the player cannot command the pet at all, which is
-- something else. One grey ability is only short of energy, and on Forever
-- focus greys all of them at once, so abilities count on the main game only.
-- Roots grey nothing.
local function BarSaysControlled()
    if not (GetPetActionInfo and GetPetActionSlotUsable) then return false end
    local orders, greyOrders, skills, greySkills = 0, 0, 0, 0
    for i = 1, (NUM_PET_ACTION_SLOTS or 10) do
        local ok, name, _, isToken = pcall(GetPetActionInfo, i)
        local okUse, usable = pcall(GetPetActionSlotUsable, i)
        if not (ok and okUse) or IsSecret(name) or IsSecret(isToken) or IsSecret(usable) then return false end
        if type(name) == "string" then
            local grey = not usable and 1 or 0
            if not isToken then
                skills, greySkills = skills + 1, greySkills + grey
            elseif name:find("^PET_MODE") then
                if grey == 1 then return false end
            else
                orders, greyOrders = orders + 1, greyOrders + grey
            end
        end
    end
    if orders > 0 and greyOrders == orders then return true end
    return OxedHub.IsMainline and skills > 1 and greySkills == skills or false
end

-- Whether the alarms may speak here and now.
local function Allowed()
    local now = GetTime()
    if Ask(UnitIsDeadOrGhost, "player") then return false end
    if Ask(IsMounted) or Ask(UnitOnTaxi, "player") or Ask(UnitInVehicle, "player") then
        quietUntil = math.max(quietUntil, now + MOUNT_PAUSE)
        return false
    end
    if now < quietUntil then return false end
    if inCombat or settings.when == "always" then return true end
    if settings.when == "combat" then return false end
    local _, kind = IsInInstance()
    return kind == "party" or kind == "raid" or kind == "pvp" or kind == "arena" or kind == "scenario"
end

-- ── Sounds: once as an alarm comes up ───────────────────────────────────────

local sounding, soundedAt = {}, {}

local function PlayCue(id)
    local API = OxedHub.ModuleAPI
    if id and id ~= "" and API and API:PlaySound(id) then return end
    if SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING, "Master") end
end

local function Cue(kind, on, sound)
    if on and not sounding[kind] and settings.soundOn
        and GetTime() - (soundedAt[kind] or -MIN_REFIRE) >= MIN_REFIRE then
        soundedAt[kind] = GetTime()
        PlayCue(sound)
    end
    sounding[kind] = on and true or false
end

-- ── The icons ───────────────────────────────────────────────────────────────

local function CreateSlot(key)
    local s = CreateFrame("Frame", nil, root)
    s:SetSize(BASE, BASE)
    s:EnableMouse(false)
    s.glow = s:CreateTexture(nil, "BACKGROUND", nil, -2)
    s.glow:SetPoint("TOPLEFT", -6, 6)
    s.glow:SetPoint("BOTTOMRIGHT", 6, -6)
    s.glow:SetColorTexture(1, 1, 1, 1)
    s.edge = s:CreateTexture(nil, "BACKGROUND", nil, -1)
    s.edge:SetPoint("TOPLEFT", -3, 3)
    s.edge:SetPoint("BOTTOMRIGHT", 3, -3)
    s.edge:SetColorTexture(1, 1, 1, 1)
    local dark = s:CreateTexture(nil, "BACKGROUND", nil, 0)
    dark:SetPoint("TOPLEFT", -1, 1)
    dark:SetPoint("BOTTOMRIGHT", 1, -1)
    dark:SetColorTexture(0, 0, 0, 1)
    s.icon = s:CreateTexture(nil, "ARTWORK")
    s.icon:SetAllPoints()
    s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    s.label = s:CreateFontString(nil, "OVERLAY")
    s.label:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
    s.label:SetPoint("TOP", s, "BOTTOM", 0, -6)
    s.label:SetWidth(STEP - 2)

    -- The pulse is on a child texture: the slot's own alpha belongs to the game.
    local pulse = s.glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.1)
    fade:SetToAlpha(0.6)
    fade:SetDuration(0.5)
    s.pulse = pulse
    s:SetScript("OnShow", function() pulse:Play() end)
    s:SetScript("OnHide", function() pulse:Stop() end)
    s:Hide()
    slots[key] = s
    return s
end

local function Paint(slot, icon, text, colour)
    slot.icon:SetTexture(icon)
    slot.label:SetText(text)
    slot.label:SetTextColor(colour[1], colour[2], colour[3])
    slot.label:SetShown(settings.words)
    slot.edge:SetVertexColor(colour[1], colour[2], colour[3])
    slot.glow:SetVertexColor(colour[1], colour[2], colour[3])
    slot:Show()
end

local function Previewing()
    return running and optionsWindow and optionsWindow:IsShown() or false
end

local DIRECTIONS = { RIGHT = { 1, 0 }, LEFT = { -1, 0 }, DOWN = { 0, -1 }, UP = { 0, 1 } }

-- Places and sizes are changed out of combat only: the game's own container
-- hangs under this frame.
local function Layout()
    if not root then return end
    if InCombatLockdown() then layoutPending = true return end
    layoutPending = false
    local scale = (tonumber(settings.size) or BASE) / BASE
    root:SetScale(scale)
    root:ClearAllPoints()
    -- Saved in screen units, so a new size keeps the spot.
    root:SetPoint(settings.point or "CENTER", UIParent, settings.rel or "CENTER",
        (settings.x or 0) / scale, (settings.y or 0) / scale)
    local dir = DIRECTIONS[settings.grow] or DIRECTIONS.RIGHT
    local n = 0
    local function Place(slot, wanted)
        slot:ClearAllPoints()
        slot:SetPoint("CENTER", root, "CENTER", dir[1] * STEP * n, dir[2] * STEP * n)
        if wanted then n = n + 1 end
    end
    Place(slots.status, settings.missing or settings.passive)
    Place(slots.low, settings.low)
    Place(slots.cc, settings.cc)
end

local function BuildRoot()
    if root then return end
    root = CreateFrame("Frame", "OxedHubPetWatch", UIParent)
    root:SetSize(BASE, BASE)
    root:SetFrameStrata("HIGH")
    root:SetClampedToScreen(true)
    root:SetMovable(true)
    root:EnableMouse(false)
    root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart", function(self)
        if settings.locked or InCombatLockdown() then return end
        self:StartMoving()
    end)
    root:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        if not point then return end
        local scale = self:GetScale()
        settings.point, settings.rel = point, rel
        settings.x, settings.y = (x or 0) * scale, (y or 0) * scale
    end)
    root.hint = root:CreateFontString(nil, "OVERLAY")
    root.hint:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    root.hint:SetPoint("BOTTOM", root, "TOP", 0, 10)
    root.hint:SetTextColor(0.5, 0.85, 1)
    root.hint:Hide()
    CreateSlot("status")
    CreateSlot("low")
    CreateSlot("cc")
    root:Hide()
end

-- ── Crowd control, drawn by the game ────────────────────────────────────────

local ccHost, ccContainer
local ccRefused = false     -- this client has no such container: the bar is used
local editMode = false      -- the game fills containers with samples in Edit Mode

local function SetUpCCButton(button)
    local c = COLOURS.cc
    if button.SetSize then pcall(button.SetSize, button, BASE, BASE) end
    local edge = button:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetPoint("TOPLEFT", -3, 3)
    edge:SetPoint("BOTTOMRIGHT", 3, -3)
    edge:SetColorTexture(c[1], c[2], c[3], 1)
    local dark = button:CreateTexture(nil, "BACKGROUND", nil, 0)
    dark:SetPoint("TOPLEFT", -1, 1)
    dark:SetPoint("BOTTOMRIGHT", 1, -1)
    dark:SetColorTexture(0, 0, 0, 1)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetIcon(icon)
    if button.SetDurationCooldown then
        local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        cooldown:SetAllPoints()
        cooldown:SetDrawEdge(false)
        cooldown:SetReverse(true)
        if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(false) end
        pcall(button.SetDurationCooldown, button, cooldown)
    end
    if settings.words then
        local label = button:CreateFontString(nil, "OVERLAY")
        label:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
        label:SetPoint("TOP", button, "BOTTOM", 0, -6)
        label:SetWidth(STEP - 2)
        label:SetTextColor(c[1], c[2], c[3])
        label:SetText(L["CONTROLLED"])
    end
    if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
    if button.SetMouseMotionEnabled then pcall(button.SetMouseMotionEnabled, button, false) end
end

local function FillCCContainer(c)
    c:SetPoint("TOPLEFT")
    c:SetSize(BASE, BASE)
    c:Show()
    -- Without a start corner and a line width the button is never placed.
    if c.SetFlowLayoutAnchorPoint then
        c:SetFlowLayoutAnchorPoint("TOPLEFT")
    elseif c.SetAuraLayoutAnchorPoint then
        c:SetAuraLayoutAnchorPoint("TOPLEFT")
    end
    if c.SetFlowLayoutMaximumLineSize then
        c:SetFlowLayoutMaximumLineSize(BASE)
    elseif c.SetAuraLayoutRowWidth then
        c:SetAuraLayoutRowWidth(BASE)
    end
    -- The game's own crowd control flag, roots included.
    c:AddAuraGroup("oxedhubpet", "HARMFUL|CROWD_CONTROL", {
        maxFrameCount = 1,
        initializeFrame = SetUpCCButton,
        layout = {
            elementSpacing = 0, lineSpacing = 0, groupSpacing = 0, groupLineSpacing = 0,
            forceNewLine = false, elementWidth = BASE, elementHeight = BASE, layoutIndex = 1,
        },
    })
    c:SetUnit("pet")
    if c.SetEnabled then c:SetEnabled(true) end
    if c.UpdateAllAuras then c:UpdateAllAuras() end
    c:SetSize(BASE, BASE)
    if c.SetClipsChildren then c:SetClipsChildren(false) end
end

local function BuildCC()
    if ccContainer or ccRefused or InCombatLockdown() then return end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and Ask(C_Secrets.ShouldAurasBeSecret) ~= false then return end
    if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
    ccHost = ccHost or CreateFrame("Frame", nil, root)
    ccHost:SetAllPoints(slots.cc)
    ccHost:EnableMouse(false)
    ccHost:SetAlpha(0)
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, ccHost, "CustomAuraContainerTemplate")
    if not (ok and container) then ccRefused = true return end
    if not pcall(FillCCContainer, container) then
        ccRefused = true
        if container.SetEnabled then pcall(container.SetEnabled, container, false) end
        pcall(container.Hide, container)
        return
    end
    ccContainer = container
end

-- Another pet behind the same "pet" token: have the container look again.
local function RescanCC()
    if not ccContainer then return end
    pcall(ccContainer.SetUnit, ccContainer, "none")
    pcall(ccContainer.SetUnit, ccContainer, "pet")
    if ccContainer.UpdateAllAuras then pcall(ccContainer.UpdateAllAuras, ccContainer) end
end

-- ── Low health ──────────────────────────────────────────────────────────────

local lowCurve, lowCurveAt
local lowDown = false       -- below the line, for the sound (plain health only)

local function LowCurve()
    local at = tonumber(settings.lowAt) or 30
    if lowCurve and lowCurveAt == at then return lowCurve end
    if not (C_CurveUtil and C_CurveUtil.CreateCurve and Enum and Enum.LuaCurveType) then return nil end
    local ok, curve = pcall(function()
        local c = C_CurveUtil.CreateCurve()
        c:SetType(Enum.LuaCurveType.Step)
        c:AddPoint(0, 0)        -- dead has its own alarm
        c:AddPoint(0.001, 1)
        c:AddPoint(at / 100, 0)
        return c
    end)
    if not ok then return nil end
    lowCurve, lowCurveAt = curve, at
    return curve
end

local function DrawLow()
    local slot = slots.low
    local at = tonumber(settings.lowAt) or 30
    local health, most = Number(UnitHealth, "pet"), Number(UnitHealthMax, "pet")
    if health and most and most > 0 then
        local percent = health / most * 100
        if percent > 0 and percent <= at then
            lowDown = true
        elseif percent >= math.min(100, at + LOW_REARM) then
            lowDown = false
        end
        Cue("low", lowDown, settings.soundLow)
        if percent <= 0 or percent > at then slot:Hide() return end
        Paint(slot, ICON, L["LOW %d%%"]:format(math.floor(percent + 0.5)), COLOURS.low)
        slot:SetAlpha(1)
        return
    end
    local curve = LowCurve()
    if not (curve and UnitHealthPercent) then slot:Hide() return end
    Paint(slot, ICON, L["LOW HEALTH"], COLOURS.low)
    local ok = pcall(function() slot:SetAlpha(UnitHealthPercent("pet", true, curve)) end)
    if not ok then slot:Hide() return end
    if CurveConstants and CurveConstants.ScaleTo100 then
        pcall(function()
            slot.label:SetFormattedText(L["LOW %d%%"], UnitHealthPercent("pet", true, CurveConstants.ScaleTo100))
        end)
    end
end

-- ── Putting it together ─────────────────────────────────────────────────────

local goneSince, ccSince

local function DrawSamples()
    root.hint:SetText(settings.locked and L["Pet Watch"] or L["Pet Watch: drag me"])
    root.hint:Show()
    if settings.missing then
        Paint(slots.status, SpellIcon(PetKind() or SPELL.CALL_PET), L["NO PET"], COLOURS.missing)
    elseif settings.passive then
        Paint(slots.status, PASSIVE_ICON, L["PASSIVE"], COLOURS.passive)
    else
        slots.status:Hide()
    end
    if settings.low then
        Paint(slots.low, ICON, L["LOW %d%%"]:format(settings.lowAt), COLOURS.low)
        slots.low:SetAlpha(1)
    else
        slots.low:Hide()
    end
    if settings.cc then Paint(slots.cc, CC_ICON, L["CONTROLLED"], COLOURS.cc) else slots.cc:Hide() end
    if ccHost then ccHost:SetAlpha(0) end
end

local function Quiet()
    for _, slot in pairs(slots) do slot:Hide() end
    if ccHost then ccHost:SetAlpha(0) end
    goneSince, ccSince, lowDown = nil, nil, false
    for kind in pairs(sounding) do sounding[kind] = false end
end

Evaluate = function()
    if not (running and root) then return end
    root:EnableMouse(Previewing() and not settings.locked)
    if Previewing() then DrawSamples() return end
    root.hint:Hide()

    local spell, sacrifice = PetKind()
    -- Before anything else: in a fight it is too late to build it.
    if spell and settings.cc then BuildCC() end
    if not spell or not Allowed() then Quiet() return end

    local now = GetTime()
    local state
    local pet = PetState()
    if sacrifice then
        ReadSacrifice()
        if settings.missing and not sacrificeUp then state = "sacrifice" end
    elseif pet == "gone" then
        goneSince = goneSince or now
        if settings.missing and now - goneSince >= GONE_HOLD then state = "missing" end
    elseif pet == "dead" then
        if settings.missing then state = "dead" end
    end
    if pet ~= "gone" then goneSince = nil end

    -- A sacrifice build has no pet to look after until the next fight.
    local care = pet == "alive" and not sacrifice
    if care and settings.passive and IsPassive() then state = "passive" end

    if state == "passive" then
        Paint(slots.status, PASSIVE_ICON, L["PASSIVE"], COLOURS.passive)
    elseif state == "dead" then
        Paint(slots.status, SpellIcon(PlayerClass() == "HUNTER" and SPELL.REVIVE_PET or spell), L["PET DEAD"], COLOURS.dead)
    elseif state == "sacrifice" then
        Paint(slots.status, SpellIcon(spell), L["SACRIFICE"], COLOURS.sacrifice)
    elseif state == "missing" then
        Paint(slots.status, SpellIcon(spell), L["NO PET"], COLOURS.missing)
    else
        slots.status:Hide()
    end
    Cue("missing", state ~= nil and state ~= "passive", settings.soundMissing)
    Cue("passive", state == "passive", settings.soundPassive)

    if care and settings.low then
        DrawLow()
    else
        slots.low:Hide()
        lowDown = false
        Cue("low", false)
    end

    local controlled = care and settings.cc and BarSaysControlled()
    if controlled then ccSince = ccSince or now else ccSince = nil end
    controlled = controlled and now - ccSince >= CC_HOLD or false
    Cue("cc", controlled, settings.soundCC)
    if controlled and not ccContainer then
        Paint(slots.cc, CC_ICON, L["CONTROLLED"], COLOURS.cc)
    else
        slots.cc:Hide()
    end
    if ccHost then ccHost:SetAlpha(care and settings.cc and ccContainer and not editMode and 1 or 0) end
end

local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        Evaluate()
    end)
end

-- ── Events ──────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")
local EVENTS = {
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "PLAYER_MOUNT_DISPLAY_CHANGED",
    "PLAYER_SPECIALIZATION_CHANGED", "SPELLS_CHANGED", "PET_BAR_UPDATE", "PET_BAR_UPDATE_USABLE",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
}
local UNIT_EVENTS = { UNIT_PET = "player", UNIT_HEALTH = "pet", UNIT_MAXHEALTH = "pet", UNIT_FLAGS = "pet" }

events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
        if layoutPending then Layout() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        quietUntil = math.max(quietUntil, GetTime() + ZONE_PAUSE)
    elseif event == "UNIT_PET" then
        RescanCC()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Sacrificed in a fight, where the buff itself cannot be read.
        if not IsSecret(spellID) and spellID == SPELL.SACRIFICE then sacrificeUp = true end
    end
    Queue()
end)

if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() editMode = true Queue() end, events)
    EventRegistry:RegisterCallback("EditMode.Exit", function() editMode = false Queue() end, events)
end

local function Start()
    running = true
    inCombat = InCombatLockdown()
    BuildRoot()
    Layout()
    root:Show()
    -- Other classes have nothing to watch: only the samples in Options.
    if PET_CLASSES[PlayerClass()] then
        quietUntil = GetTime() + ZONE_PAUSE
        -- Not every event exists on both clients.
        for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
        for event, unit in pairs(UNIT_EVENTS) do pcall(events.RegisterUnitEvent, events, event, unit) end
        if PlayerClass() == "WARLOCK" then
            pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
        end
        if ccContainer and ccContainer.SetEnabled then pcall(ccContainer.SetEnabled, ccContainer, true) end
        if not ticker then ticker = C_Timer.NewTicker(LOOK_EVERY, function() Evaluate() end) end
    end
    Queue()
end

local function Stop()
    running = false
    events:UnregisterAllEvents()
    if ticker then ticker:Cancel() end
    ticker = nil
    if ccContainer and ccContainer.SetEnabled then pcall(ccContainer.SetEnabled, ccContainer, false) end
    if root then
        Quiet()
        root.hint:Hide()
        root:EnableMouse(false)
        root:Hide()
    end
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local function Changed()
            if not running then return end
            Layout()
            Queue()
        end
        local o = API:CreateOptionsWindow("Pet Watch", 460, 690)
        o:AddCheckbox(settings, "missing", "Pet missing or dead", "A warlock with Grimoire of Sacrifice is told when the sacrifice buff is gone instead.", Changed)
        o:AddCheckbox(settings, "passive", "Pet left on Passive", nil, Changed)
        o:AddCheckbox(settings, "low", "Pet low on health", nil, Changed)
        o:AddSlider(settings, "lowAt", "Low health from", 10, 80, 5, "%s: %d%%", Changed)
        o:AddCheckbox(settings, "cc", "Crowd control on the pet", "The effect's own icon with the time left, where the game can draw it.", Changed)
        o:AddChoice(settings, "when", "When to warn", {
            { value = "combat",   text = "Combat only" },
            { value = "instance", text = "Instances and combat" },
            { value = "always",   text = "Always" },
        }, Changed)
        o:AddSlider(settings, "size", "Icon size", 32, 128, 4, "%s: %d", Changed)
        o:AddChoice(settings, "grow", "Next icons go", {
            { value = "RIGHT", text = "To the right" },
            { value = "LEFT",  text = "To the left" },
            { value = "DOWN",  text = "Downwards" },
            { value = "UP",    text = "Upwards" },
        }, Changed)
        o:AddCheckbox(settings, "words", "Words under the icons", "The crowd control icon follows after a reload.", Changed)
        o:AddCheckbox(settings, "locked", "Lock position", nil, Changed)
        o:AddCheckbox(settings, "soundOn", "Play sounds", nil)
        o:AddSoundPicker(settings, "soundMissing", "Missing or dead", "Raid warning")
        o:AddSoundPicker(settings, "soundPassive", "On Passive", "Raid warning")
        o:AddSoundPicker(settings, "soundLow", "Low health", "Raid warning")
        o:AddSoundPicker(settings, "soundCC", "Crowd control", "Raid warning")
        o:AddModuleLinks("Related:", { "buffreminder", "hunterpets" })
        o:AddNote("For hunters, warlocks, Unholy death knights and Frost mages; builds without a pet are left alone. While this window is open the icons show samples: drag them where you want them. On Midnight the game hides the pet's health and debuffs in a fight, so low health and roots show an icon but play no sound there.")
        o:HookScript("OnShow", Queue)
        o:HookScript("OnHide", Queue)
        optionsWindow = o
    end
    optionsWindow:Show()
    if not running then
        print("|cff00ccffOxedHub:|r " .. L["Pet Watch is switched off. Turn it on in OxedHub's Modules page."])
    end
end

SLASH_OXEDHUBPETWATCH1 = "/oxpet"
SlashCmdList.OXEDHUBPETWATCH = function() ShowOptions() end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.petwatch
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.petwatch = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "petwatch",
        name     = "Pet Watch",
        version  = "1.0.0",
        added    = 20261214,
        updated  = 20261214,
        author   = "Oxed",
        category = "combat",
        keywords = { "pet", "missing", "passive", "dead", "health", "hunter", "warlock", "demon", "ghoul",
                     "water elemental", "sacrifice", "crowd control", "alarm" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "Warns when your pet is missing, dead, on Passive, low on health or crowd controlled.",
        icon     = ICON,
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
