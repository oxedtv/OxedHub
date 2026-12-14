-- ============================================================================
-- Gear Swap (built-in OxedHub module)
-- Change gear from one small window instead of the character sheet.
--
--   * A gear icon on screen (and, with Player Frame on, one over your
--     portrait). Click it: a window with your equipment sets, your specs and
--     a row of every slot you can swap.
--   * Each slot shows what you wear, its item level and, in green, how many
--     things in your bags fit it. Click a slot: those items appear under the
--     slots, best first. Click one to wear it; right-click a ring or trinket
--     to wear it in the other ring / trinket slot.
--   * Equipment sets come from the game's Equipment Manager; click one to
--     put it on.
--
-- ⚠ Notes for whoever edits this next:
--   * Nothing here is secure. Armour cannot be changed in combat at all, and
--     an addon swapping weapons in a fight risks a blocked-action report, so
--     every pick made in combat waits: it is queued and put on, spaced out,
--     at PLAYER_REGEN_ENABLED. Each queued item is checked again right before
--     it goes on (bags shift while a fight goes on).
--   * OxedHub.GearSwap (Toggle / IconTexture) is used by Player Frame's gear
--     icon and works with this module switched off: the window only listens
--     to events while it is open. The floating icon is the module's own.
--   * The window is named OxedHub* so Pet Battle Hide and the signature find
--     it; it is in UISpecialFrames, so Escape closes it.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local T = function(text) return OxedHub.T and OxedHub.T(text) or text end
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local PREFIX = "|cff00ccffOxedHub:|r "
local ICON = "Interface\\Icons\\INV_Misc_Gear_01"
local SLOT_SIZE = 34
local ITEM_SIZE = 32
local GAP = 4
local PAD = 12
local PER_ROW = 8
local MAX_ITEMS = 16
local QUEUE_STEP = 0.35     -- seconds between queued swaps after a fight

local DEFAULTS = {
    enabled    = false,   -- off until the player switches it on (see ModuleAPI:Register)
    floating   = true,    -- the gear icon on screen
    iconSize   = 36,
    locked     = false,   -- the icon cannot be dragged
    showLevel  = true,    -- item level on slots and items
    sortLevel  = false,   -- false: best quality first; true: highest item level first
    showSets   = true,
    showSpecs  = true,
    chatQueue  = true,    -- a chat line when a pick waits for the end of a fight
    -- point / x / y are written when the icon is moved.
}

-- The slots in the window, most swapped first. Labels go to the screen only.
local SLOTS = {
    { id = 13, key = "Trinket0Slot",      label = "Trinket 1" },
    { id = 14, key = "Trinket1Slot",      label = "Trinket 2" },
    { id = 11, key = "Finger0Slot",       label = "Ring 1" },
    { id = 12, key = "Finger1Slot",       label = "Ring 2" },
    { id = 2,  key = "NeckSlot",          label = "Neck" },
    { id = 16, key = "MainHandSlot",      label = "Main Hand" },
    { id = 17, key = "SecondaryHandSlot", label = "Off Hand" },
    { id = 18, key = "RangedSlot",        label = "Ranged" },
    { id = 1,  key = "HeadSlot",          label = "Head" },
    { id = 3,  key = "ShoulderSlot",      label = "Shoulder" },
    { id = 15, key = "BackSlot",          label = "Back" },
    { id = 5,  key = "ChestSlot",         label = "Chest" },
    { id = 9,  key = "WristSlot",         label = "Wrist" },
    { id = 10, key = "HandsSlot",         label = "Hands" },
    { id = 6,  key = "WaistSlot",         label = "Waist" },
    { id = 7,  key = "LegsSlot",          label = "Legs" },
    { id = 8,  key = "FeetSlot",          label = "Feet" },
}
local PAIR = { [11] = 12, [12] = 11, [13] = 14, [14] = 13 }

local settings
local running = false
local popup, floatButton, optionsWindow
local anchorFrame                 -- what the window was opened from
local selectedSlot                -- inventory slot whose items are listed
local queue = {}                  -- picks made in combat, in order
local events = CreateFrame("Frame")       -- the window's events (only while open)
local moduleEvents = CreateFrame("Frame") -- the module's own (floating icon, queue)
local Refresh, UpdateFloatIcon    -- defined below, used earlier

local function Say(text) print(PREFIX .. text) end

local function IsSecret(v) return issecretvalue and issecretvalue(v) or false end

-- ── What fits a slot ────────────────────────────────────────────────────────
-- GetInventoryItemsForSlot is the list the character sheet's Alt-flyout uses.
-- Its keys are item locations packed as bit fields.

local LOC_PLAYER = ITEM_INVENTORY_LOCATION_PLAYER or 0x00100000
local LOC_BAGS   = ITEM_INVENTORY_LOCATION_BAGS or 0x00200000
local LOC_BANK   = ITEM_INVENTORY_LOCATION_BANK or 0x00400000
local BAG_SHIFT  = ITEM_INVENTORY_BAG_BIT_OFFSET or 8

local found = {}
local waitingForInfo = false

local function SlotAvailable(slot)
    local ok, id, texture = pcall(GetInventorySlotInfo, slot.key)
    if not (ok and id) then return false end
    if slot.id == 18 then
        if not (C_PaperDollInfo and C_PaperDollInfo.IsRangedSlotShown) then
            -- No ranged slot on today's main game; older clients still have one.
            if OxedHub.IsMainline then return false end
        else
            local shownOK, shown = pcall(C_PaperDollInfo.IsRangedSlotShown)
            if shownOK and shown == false then return false end
        end
    end
    return true, texture
end

local function ItemLevelOf(link)
    if not link then return 0 end
    local level
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        level = C_Item.GetDetailedItemLevelInfo(link)
    elseif GetDetailedItemLevelInfo then
        level = GetDetailedItemLevelInfo(link)
    end
    if not level then
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local _, _, _, base = getInfo(link)
        level = base
    end
    return tonumber(level) or 0
end

local function Describe(entry)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality = getInfo(entry.link)
    if not name then waitingForInfo = true end
    entry.name = name or ""
    entry.quality = entry.quality or quality or 1
    entry.level = ItemLevelOf(entry.link)
    return entry
end

local function SortItems(a, b)
    if settings and settings.sortLevel then
        if a.level ~= b.level then return a.level > b.level end
        if a.quality ~= b.quality then return a.quality > b.quality end
    else
        if a.quality ~= b.quality then return a.quality > b.quality end
        if a.level ~= b.level then return a.level > b.level end
    end
    if a.name ~= b.name then return a.name < b.name end
    return a.link < b.link
end

-- Everything in your bags that fits `slot`, plus what you wear in its pair
-- (the other ring or trinket). Never the bank.
local function ItemsForSlot(slot)
    local list = {}
    if not GetInventoryItemsForSlot then return list end
    wipe(found)
    if not pcall(GetInventoryItemsForSlot, slot, found) then return list end
    for location, itemID in pairs(found) do
        if type(location) == "number" and location >= 0 and bit.band(location, LOC_BANK) == 0 then
            local rest = location
            if bit.band(rest, LOC_PLAYER) ~= 0 then rest = rest - LOC_PLAYER end
            local entry
            if bit.band(rest, LOC_BAGS) ~= 0 then
                rest = rest - LOC_BAGS
                local bag = bit.rshift(rest, BAG_SHIFT)
                local bagSlot = rest - bit.lshift(bag, BAG_SHIFT)
                local info = C_Container and C_Container.GetContainerItemInfo(bag, bagSlot)
                if info and info.hyperlink then
                    entry = { link = info.hyperlink, icon = info.iconFileID, quality = info.quality,
                              itemID = info.itemID or itemID, bag = bag, bagSlot = bagSlot }
                end
            elseif rest ~= slot then
                local link = GetInventoryItemLink("player", rest)
                if link then
                    entry = { link = link, icon = GetInventoryItemTexture("player", rest),
                              quality = GetInventoryItemQuality("player", rest),
                              itemID = itemID, invSlot = rest }
                end
            end
            if entry then list[#list + 1] = Describe(entry) end
        end
    end
    table.sort(list, SortItems)
    return list
end

-- ── Putting things on ───────────────────────────────────────────────────────

local EquipByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName

-- Is the item still where the list saw it? Bags shift as things stack.
local function StillThere(entry)
    if entry.bag then
        local info = C_Container and C_Container.GetContainerItemInfo(entry.bag, entry.bagSlot)
        return info ~= nil and info.itemID == entry.itemID
    end
    if entry.invSlot then
        return GetInventoryItemID("player", entry.invSlot) == entry.itemID
    end
    return false
end

local function WearNow(entry, slot)
    if not StillThere(entry) then
        Say(L["Gear Swap: that item has moved; pick it again."])
        return false
    end
    if not EquipByName then return false end
    ClearCursor()
    local ok = pcall(EquipByName, entry.link, slot)
    return ok
end

local function SetsAPI() return C_EquipmentSet end

local function UseSetNow(setID)
    local sets = SetsAPI()
    if not (sets and sets.UseEquipmentSet) then return false end
    local ok = pcall(sets.UseEquipmentSet, setID)
    return ok
end

local function WatchQueue()
    moduleEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
    if floatButton and floatButton.waiting then floatButton.waiting:Show() end
end

local function Queue(job)
    -- A newer pick for the same slot (or a newer set) replaces the old one.
    for i = #queue, 1, -1 do
        local old = queue[i]
        if (job.setID and old.setID) or (job.slot and old.slot == job.slot) then table.remove(queue, i) end
    end
    queue[#queue + 1] = job
    WatchQueue()
    if not settings or settings.chatQueue ~= false then
        Say(L["Gear Swap: in combat; it goes on when the fight ends."])
    end
end

local function RunQueue()
    if InCombatLockdown() then return end
    local job = table.remove(queue, 1)
    if not job then
        if floatButton and floatButton.waiting then floatButton.waiting:Hide() end
        return
    end
    if job.setID then UseSetNow(job.setID) else WearNow(job.entry, job.slot) end
    C_Timer.After(QUEUE_STEP, RunQueue)
end

local function Wear(entry, slot)
    if InCombatLockdown() then
        Queue({ entry = entry, slot = slot })
        return
    end
    WearNow(entry, slot)
end

local function UseSet(setID)
    if InCombatLockdown() then
        Queue({ setID = setID })
        return
    end
    UseSetNow(setID)
end

-- ── Sets and specs ──────────────────────────────────────────────────────────

local function SetList()
    local list = {}
    local sets = SetsAPI()
    if not (sets and sets.GetEquipmentSetIDs and sets.GetEquipmentSetInfo) then return list end
    local ok, ids = pcall(sets.GetEquipmentSetIDs)
    if not ok or type(ids) ~= "table" then return list end
    for _, setID in ipairs(ids) do
        local name, icon, _, isEquipped, _, _, _, numLost = sets.GetEquipmentSetInfo(setID)
        if name then
            list[#list + 1] = { setID = setID, name = name, icon = icon or ICON,
                                worn = isEquipped == true, lost = numLost or 0 }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function SpecIndex()
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        return C_SpecializationInfo.GetSpecialization()
    end
    return GetSpecialization and GetSpecialization()
end

local function SpecInfo(index)
    local get = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
    if not (get and index) then return nil end
    local ok, id, name, _, icon = pcall(get, index)
    if not ok then return nil end
    return id, name, icon
end

local function NumSpecs()
    local ok, n = pcall(function() return GetNumSpecializations and GetNumSpecializations() or 0 end)
    return ok and tonumber(n) or 0
end

local function SetSpec(index)
    if InCombatLockdown() then
        Say(L["Gear Swap: specs can only be switched out of combat."])
        return
    end
    if C_SpecializationInfo and C_SpecializationInfo.SetSpecialization then
        pcall(C_SpecializationInfo.SetSpecialization, index)
    elseif SetSpecialization then
        pcall(SetSpecialization, index)
    end
end

-- The icon for the gear buttons: the set you wear, else the gear.
local function IconTexture()
    for _, set in ipairs(SetList()) do
        if set.worn then return set.icon, set.name end
    end
    return ICON, nil
end

-- ── The window ──────────────────────────────────────────────────────────────

local function QualityColour(quality)
    if C_Item and C_Item.GetItemQualityColor then
        local r, g, b = C_Item.GetItemQualityColor(quality or 1)
        if r then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local BORDER = { edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }

local function IconButton(parent, size)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(size, size)
    b:SetBackdrop(BORDER)
    b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.level = b:CreateFontString(nil, "OVERLAY")
    b.level:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    b.level:SetPoint("BOTTOM", 0, 2)
    b.corner = b:CreateFontString(nil, "OVERLAY")
    b.corner:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    b.corner:SetPoint("TOPRIGHT", -2, -2)
    b.corner:SetTextColor(0.3, 1, 0.3)
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetPoint("TOPLEFT", -3, 3)
    b.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    b.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.glow:SetBlendMode("ADD")
    b.glow:Hide()
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnEnter", function(self)
        if not self.Tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self:Tip(GameTooltip)
        GameTooltip:Show()
    end)
    return b
end

local function ShowLevel(b, level, quality)
    if settings and settings.showLevel == false or not level or level <= 1 then
        b.level:SetText("")
        return
    end
    b.level:SetText(level)
    b.level:SetTextColor(QualityColour(quality))
end

local function Pool(parent, size)
    return { parent = parent, size = size, used = 0, list = {} }
end

local function Take(pool)
    pool.used = pool.used + 1
    local b = pool.list[pool.used]
    if not b then
        b = IconButton(pool.parent, pool.size)
        pool.list[pool.used] = b
    end
    b:Show()
    return b
end

local function Release(pool)
    for i = 1, #pool.list do pool.list[i]:Hide() end
    pool.used = 0
end

local setPool, specPool, slotPool, itemPool
local setsLabel, specsLabel, slotsLabel, itemsLabel, emptySets

local function Header(text)
    local fs = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetText(T(text))
    fs:SetJustifyH("LEFT")
    return fs
end

-- Lays b out as the n-th button of a grid starting at y. Returns the next y.
local function Place(b, n, y, size)
    local col = (n - 1) % PER_ROW
    local rowIndex = math.floor((n - 1) / PER_ROW)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD + col * (size + GAP), y - rowIndex * (size + GAP))
end

local function GridHeight(count, size)
    if count <= 0 then return 0 end
    return math.ceil(count / PER_ROW) * (size + GAP)
end

local function ItemTip(entry, slot)
    return function(_, t)
        if entry.bag and t.SetBagItem then
            t:SetBagItem(entry.bag, entry.bagSlot)
        elseif entry.invSlot then
            t:SetInventoryItem("player", entry.invSlot)
        else
            t:SetHyperlink(entry.link)
        end
        t:AddLine(" ")
        if entry.invSlot then
            t:AddLine(L["Worn in the other slot: click to swap the two."], 0.4, 0.8, 1, true)
        else
            t:AddLine(L["Click: wear it."], 0.6, 0.6, 0.6)
        end
        if PAIR[slot] and not entry.invSlot then
            t:AddLine(L["Right-click: wear it in the other slot."], 0.6, 0.6, 0.6)
        end
        if InCombatLockdown() then
            t:AddLine(L["In combat: it goes on when the fight ends."], 1, 0.5, 0.3, true)
        end
    end
end

local function SlotTip(slot, choices)
    return function(_, t)
        if GetInventoryItemLink("player", slot.id) then
            t:SetInventoryItem("player", slot.id)
        else
            t:SetText(T(slot.label))
            t:AddLine(L["Nothing worn here."], 0.6, 0.6, 0.6)
        end
        t:AddLine(" ")
        if choices > 0 then
            t:AddLine((L["%d in your bags fit here. Click to see them."]):format(choices), 0.3, 1, 0.3)
        else
            t:AddLine(L["Nothing in your bags fits here."], 0.6, 0.6, 0.6)
        end
    end
end

local function SetTip(set)
    return function(_, t)
        t:SetText(set.name)
        if set.worn then t:AddLine(L["Wearing it now."], 0.3, 1, 0.3) end
        if set.lost and set.lost > 0 then
            t:AddLine((L["%d items of it are missing."]):format(set.lost), 1, 0.3, 0.3)
        end
        t:AddLine(" ")
        t:AddLine(L["Click: put this set on."], 0.6, 0.6, 0.6)
        if InCombatLockdown() then
            t:AddLine(L["In combat: it goes on when the fight ends."], 1, 0.5, 0.3, true)
        end
    end
end

-- Placed on UIParent at the anchor's spot, never anchored to it: Player
-- Frame's icon hangs off the protected player frame, and a window anchored
-- to it could no longer be shown or hidden in a fight.
local function AnchorRect(a)
    if not (a and a.GetCenter) then return nil end
    local x, y = a:GetCenter()
    local top, bottom = a:GetTop(), a:GetBottom()
    if not (x and y and top and bottom) then return nil end
    if IsSecret(x) or IsSecret(y) or IsSecret(top) or IsSecret(bottom) then return nil end
    local s = a:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return x * s, y * s, top * s, bottom * s
end

local function Position()
    if not popup then return end
    popup:ClearAllPoints()
    local ok, x, y, top, bottom = pcall(AnchorRect, anchorFrame)
    if ok and x then
        if y > UIParent:GetHeight() / 2 then
            popup:SetPoint("TOP", UIParent, "BOTTOMLEFT", x, bottom - 4)
        else
            popup:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x, top + 4)
        end
    else
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
    end
end

local refreshQueued = false

function Refresh()
    refreshQueued = false
    if not (popup and popup:IsShown()) then return end
    waitingForInfo = false
    Release(setPool); Release(specPool); Release(slotPool); Release(itemPool)
    local y = -32

    -- Equipment sets
    local showSets = not settings or settings.showSets ~= false
    setsLabel:SetShown(showSets)
    emptySets:Hide()
    if showSets then
        setsLabel:ClearAllPoints()
        setsLabel:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y)
        y = y - 16
        local sets = SetList()
        for i, set in ipairs(sets) do
            local b = Take(setPool)
            Place(b, i, y, SLOT_SIZE)
            b.icon:SetTexture(set.icon)
            b.icon:SetDesaturated(false)
            b.glow:SetShown(set.worn)
            b:SetBackdropBorderColor(set.worn and 0.3 or 0.3, set.worn and 1 or 0.3, set.worn and 0.3 or 0.3, 1)
            b.level:SetText("")
            b.corner:SetText(set.lost > 0 and "|cffff4040!|r" or "")
            b.Tip = SetTip(set)
            b:SetScript("OnClick", function() UseSet(set.setID) end)
        end
        if #sets == 0 then
            emptySets:ClearAllPoints()
            emptySets:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y - 2)
            emptySets:Show()
            y = y - 20
        else
            y = y - GridHeight(#sets, SLOT_SIZE) - 4
        end
    end

    -- Specs
    local showSpecs = (not settings or settings.showSpecs ~= false) and NumSpecs() > 1
    specsLabel:SetShown(showSpecs)
    if showSpecs then
        specsLabel:ClearAllPoints()
        specsLabel:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y)
        y = y - 16
        local current = SpecIndex()
        local n = 0
        for i = 1, NumSpecs() do
            local id, name, icon = SpecInfo(i)
            if id then
                n = n + 1
                local b = Take(specPool)
                Place(b, n, y, SLOT_SIZE)
                b.icon:SetTexture(icon or 134400)
                local active = current == i
                b.icon:SetDesaturated(not active)
                b.glow:SetShown(active)
                b:SetBackdropBorderColor(active and 1 or 0.3, active and 0.82 or 0.3, active and 0 or 0.3, 1)
                b.level:SetText("")
                b.corner:SetText("")
                b.Tip = function(_, t)
                    t:SetText(name or "?")
                    t:AddLine(active and L["Your current specialization."] or L["Click: switch to it."], 0.6, 0.6, 0.6)
                end
                b:SetScript("OnClick", function() if not active then SetSpec(i) end end)
            end
        end
        y = y - GridHeight(n, SLOT_SIZE) - 4
    end

    -- Slots
    slotsLabel:ClearAllPoints()
    slotsLabel:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y)
    y = y - 16
    local n = 0
    local selectedItems
    for _, slot in ipairs(SLOTS) do
        local available, emptyTexture = SlotAvailable(slot)
        if available then
            n = n + 1
            local items = ItemsForSlot(slot.id)
            if slot.id == selectedSlot then selectedItems = items end
            local b = Take(slotPool)
            Place(b, n, y, SLOT_SIZE)
            local link = GetInventoryItemLink("player", slot.id)
            b.icon:SetTexture(link and GetInventoryItemTexture("player", slot.id) or emptyTexture)
            b.icon:SetDesaturated(#items == 0)
            local quality = link and GetInventoryItemQuality("player", slot.id)
            if quality and quality >= 2 then
                b:SetBackdropBorderColor(QualityColour(quality))
            else
                b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
            end
            ShowLevel(b, link and ItemLevelOf(link), quality)
            b.corner:SetText(#items > 0 and #items or "")
            b.glow:SetShown(slot.id == selectedSlot)
            b.Tip = SlotTip(slot, #items)
            b:SetScript("OnClick", function()
                selectedSlot = (selectedSlot ~= slot.id) and slot.id or nil
                Refresh()
            end)
        end
    end
    y = y - GridHeight(n, SLOT_SIZE) - 4

    -- The chosen slot's items
    itemsLabel:Hide()
    if selectedSlot and selectedItems then
        local slotLabel
        for _, slot in ipairs(SLOTS) do if slot.id == selectedSlot then slotLabel = T(slot.label) end end
        itemsLabel:ClearAllPoints()
        itemsLabel:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y)
        itemsLabel:SetText((L["Fits %s:"]):format(slotLabel or "?"))
        itemsLabel:Show()
        y = y - 16
        if #selectedItems == 0 then
            itemsLabel:SetText((L["Nothing in your bags fits %s."]):format(slotLabel or "?"))
        end
        local count = math.min(#selectedItems, MAX_ITEMS)
        for i = 1, count do
            local entry = selectedItems[i]
            local slotID = selectedSlot
            local b = Take(itemPool)
            Place(b, i, y, ITEM_SIZE)
            b.icon:SetTexture(entry.icon)
            b.icon:SetDesaturated(false)
            if entry.quality and entry.quality >= 2 then
                b:SetBackdropBorderColor(QualityColour(entry.quality))
            else
                b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
            end
            ShowLevel(b, entry.level, entry.quality)
            b.corner:SetText(entry.invSlot and "|cff66ccff<>|r" or "")
            b.glow:Hide()
            b.Tip = ItemTip(entry, slotID)
            b:SetScript("OnClick", function(_, mouse)
                if mouse == "RightButton" and PAIR[slotID] and not entry.invSlot then
                    Wear(entry, PAIR[slotID])
                else
                    Wear(entry, slotID)
                end
            end)
        end
        y = y - GridHeight(count, ITEM_SIZE)
    end

    local width = PAD * 2 + PER_ROW * (SLOT_SIZE + GAP) - GAP
    popup:SetSize(width, -y + PAD)
end

local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.1, Refresh)
end

events:SetScript("OnEvent", function(_, event)
    if event == "GLOBAL_MOUSE_DOWN" then
        if not popup or not popup:IsShown() then return end
        if popup:IsMouseOver() then return end
        if anchorFrame and anchorFrame.IsMouseOver and anchorFrame:IsMouseOver() then return end
        popup:Hide()
        return
    end
    if event == "GET_ITEM_INFO_RECEIVED" and not waitingForInfo then return end
    QueueRefresh()
end)

local WINDOW_EVENTS = {
    "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED",
    "GET_ITEM_INFO_RECEIVED", "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "GLOBAL_MOUSE_DOWN",
}

local function BuildPopup()
    if popup then return end
    popup = CreateFrame("Frame", "OxedHubGearSwapWindow", UIParent, "BackdropTemplate")
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    popup:SetBackdropColor(0.04, 0.04, 0.05, 0.94)
    popup:SetBackdropBorderColor(0.6, 0.5, 0.2, 1)
    popup:Hide()
    tinsert(UISpecialFrames, "OxedHubGearSwapWindow")

    local title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", PAD, -10)
    title:SetText(T("Gear Swap"))

    local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    -- UIPanelCloseButton's own click is blocked in combat.
    close:SetScript("OnClick", function() popup:Hide() end)

    setsLabel = Header("Equipment sets")
    specsLabel = Header("Specialization")
    slotsLabel = Header("Slots")
    itemsLabel = Header("")
    itemsLabel:SetTextColor(0.3, 1, 0.3)
    emptySets = popup:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptySets:SetText(L["No sets yet: make one in the character window's Equipment Manager."])

    setPool = Pool(popup, SLOT_SIZE)
    specPool = Pool(popup, SLOT_SIZE)
    slotPool = Pool(popup, SLOT_SIZE)
    itemPool = Pool(popup, ITEM_SIZE)

    popup:SetScript("OnShow", function()
        for _, event in ipairs(WINDOW_EVENTS) do pcall(events.RegisterEvent, events, event) end
        Refresh()
    end)
    popup:SetScript("OnHide", function()
        events:UnregisterAllEvents()
        selectedSlot = nil
        GameTooltip:Hide()
    end)
    if OxedHub.Sign then pcall(OxedHub.Sign, OxedHub, popup) end
end

local function Toggle(anchor)
    BuildPopup()
    if popup:IsShown() and anchorFrame == anchor then
        popup:Hide()
        return
    end
    anchorFrame = anchor
    Position()
    if popup:IsShown() then Refresh() else popup:Show() end
end

-- Used by Player Frame's gear icon.
OxedHub.GearSwap = {
    Toggle = function(_, anchor) Toggle(anchor) end,
    IconTexture = function() return IconTexture() end,
    HasQueue = function() return #queue > 0 end,
}

-- ── The floating icon ───────────────────────────────────────────────────────

function UpdateFloatIcon()
    if not floatButton then return end
    local icon = IconTexture()
    floatButton.icon:SetTexture(icon)
    floatButton.waiting:SetShown(#queue > 0)
end

local function PlaceFloat()
    if not floatButton then return end
    floatButton:ClearAllPoints()
    if settings and settings.point then
        floatButton:SetPoint(settings.point, UIParent, settings.point, settings.x or 0, settings.y or 0)
    else
        floatButton:SetPoint("CENTER", UIParent, "CENTER", 300, -200)
    end
end

local ShowOptions  -- defined with the options

local function BuildFloat()
    if floatButton then return end
    local b = CreateFrame("Button", "OxedHubGearSwapButton", UIParent, "BackdropTemplate")
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetBackdrop(BORDER)
    b:SetBackdropBorderColor(0.6, 0.5, 0.2, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    -- A small clock while picks wait for the end of a fight.
    b.waiting = b:CreateTexture(nil, "OVERLAY")
    b.waiting:SetSize(14, 14)
    b.waiting:SetPoint("TOPRIGHT", 3, 3)
    b.waiting:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    b.waiting:Hide()
    b:SetScript("OnDragStart", function(self)
        if settings and settings.locked then return end
        if InCombatLockdown() then return end
        self:StartMoving()
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        if settings and point then
            settings.point, settings.x, settings.y = point, math.floor(x + 0.5), math.floor(y + 0.5)
        end
    end)
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            if ShowOptions then ShowOptions() end
            return
        end
        Toggle(self)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(T("Gear Swap"))
        local _, setName = IconTexture()
        if setName then GameTooltip:AddLine((L["Wearing: %s"]):format(setName), 0.3, 1, 0.3) end
        if #queue > 0 then
            GameTooltip:AddLine((L["%d swaps wait for the end of the fight."]):format(#queue), 1, 0.5, 0.3)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: sets, specs and slots."], 0.6, 0.6, 0.6)
        GameTooltip:AddLine(L["Right-click: options. Drag: move."], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    floatButton = b
    PlaceFloat()
end

local function ApplyFloat()
    local want = running and settings and settings.floating ~= false
    if want then BuildFloat() end
    if not floatButton then return end
    local size = tonumber(settings and settings.iconSize) or 36
    floatButton:SetSize(size, size)
    UpdateFloatIcon()
    floatButton:SetShown(want and true or false)
end

-- ── Module events ───────────────────────────────────────────────────────────

moduleEvents:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if #queue > 0 then
            C_Timer.After(0.2, RunQueue)
        end
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    UpdateFloatIcon()
end)

local MODULE_EVENTS = { "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED", "PLAYER_ENTERING_WORLD" }

local function Start()
    running = true
    for _, event in ipairs(MODULE_EVENTS) do pcall(moduleEvents.RegisterEvent, moduleEvents, event) end
    if #queue > 0 then WatchQueue() end
    ApplyFloat()
end

local function Stop()
    running = false
    moduleEvents:UnregisterAllEvents()
    -- Picks already made still go on after the fight.
    if #queue > 0 then moduleEvents:RegisterEvent("PLAYER_REGEN_ENABLED") end
    if floatButton then floatButton:Hide() end
    if popup then popup:Hide() end
end

-- ── Options ─────────────────────────────────────────────────────────────────

function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local o = API:CreateOptionsWindow("Gear Swap", 440, 470)
        o:AddCheckbox(settings, "floating", "Gear icon on screen", "Click it for sets, specs and slots. Drag to move.", ApplyFloat)
        o:AddCheckbox(settings, "locked", "Lock the icon in place", nil, ApplyFloat)
        o:AddSlider(settings, "iconSize", "Icon size", 24, 64, 1, "%s: %d", ApplyFloat)
        o:AddCheckbox(settings, "showSets", "Equipment sets in the window", nil, Refresh)
        o:AddCheckbox(settings, "showSpecs", "Specs in the window", nil, Refresh)
        o:AddCheckbox(settings, "showLevel", "Item level on slots and items", nil, Refresh)
        o:AddChoice(settings, "sortLevel", "Best first by", {
            { value = false, text = "Quality, then item level" },
            { value = true,  text = "Item level, then quality" },
        }, Refresh)
        o:AddCheckbox(settings, "chatQueue", "Say in chat when a pick waits for the end of a fight", nil)
        o:AddModuleLinks("Also on your portrait:", { "playerframe" })
        o:AddNote("Armour can't be changed in combat, so anything picked in a fight goes on as soon as it ends. Player Frame puts the same gear icon over your portrait. /oxgear opens the window.")
        optionsWindow = o
    end
    optionsWindow:Show()
end

SLASH_OXEDHUBGEARSWAP1 = "/oxgear"
SlashCmdList.OXEDHUBGEARSWAP = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "options" then
        if ShowOptions then ShowOptions() end
        return
    end
    Toggle(running and floatButton and floatButton:IsShown() and floatButton or nil)
end

-- ── Registration ────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.gearswap
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.gearswap = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "gearswap",
        name     = "Gear Swap",
        version  = "1.0.0",
        added    = 20261213,
        updated  = 20261213,
        author   = "Oxed",
        category = "character",
        keywords = { "gear", "swap", "equip", "equipment", "set", "outfit", "trinket", "ring", "weapon", "spec", "item level" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "A gear icon: equipment sets, specs and every slot's swaps from your bags. /oxgear",
        icon     = ICON,
        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,
        OnOpen = function() Toggle(floatButton and floatButton:IsShown() and floatButton or nil) end,

        OnEnable = function(_, cfg)
            settings = cfg
            Start()
        end,

        OnDisable = function()
            Stop()
        end,
    })
end)
