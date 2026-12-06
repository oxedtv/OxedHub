-- ============================================================================
-- Character Pane Info (built-in OxedHub module)
-- On every gear slot of the character window, and of the inspect window:
-- the item level, the enchant (or that one is missing), the gems and the empty
-- sockets, and on your own gear the durability once it has worn. Under the
-- model: movement speed and the Catalyst charges you have.
--
-- Which slots take an enchant is Missing Gems' list (OxedHub.EnchantSlots),
-- read here too so the two modules always agree. While this module draws
-- gems, Missing Gems leaves its own slot marks off (OxedHub.CharacterPaneInfoGems).
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled     = false,  -- off until the player switches it on (see ModuleAPI:Register)
    itemLevel   = true,   -- item level on each slot
    enchants    = true,   -- enchant name beside the slot, red when missing
    gems        = true,   -- gems and empty sockets beside the slot
    durability  = true,   -- your own gear's durability, once below 100%
    inspect     = true,   -- the same on the inspect window
    speed       = true,   -- movement speed under the model
    catalyst    = true,   -- Catalyst charges under the model
}

local settings          -- OxedHubDB.modules.characterpaneinfo, bound at login
local running = false
local optionsWindow

local SOCKET_ICON = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Prismatic"
local BASE_SPEED = BASE_MOVEMENT_SPEED or 7

-- The Catalyst's charges are a currency that changes every season. The one
-- the player last used at the Catalyst is learned (settings.catalystCurrency);
-- until then these are tried, newest first.
local CATALYST_CANDIDATES = { 3378 }

-- Gear slots, and which side of the button the text goes on (towards the model).
local SLOTS = {
    { "Head", "right" }, { "Neck", "right" }, { "Shoulder", "right" }, { "Back", "right" },
    { "Chest", "right" }, { "Wrist", "right" },
    { "Hands", "left" }, { "Waist", "left" }, { "Legs", "left" }, { "Feet", "left" },
    { "Finger0", "left" }, { "Finger1", "left" }, { "Trinket0", "left" }, { "Trinket1", "left" },
    { "MainHand", "left" }, { "SecondaryHand", "right" },
}

-- Used only if Missing Gems has not run (it sets OxedHub.EnchantSlots).
local FALLBACK_ENCHANT_SLOTS = {
    Head = true, Shoulder = true, Chest = true, Legs = true, Feet = true,
    Finger0 = true, Finger1 = true, MainHand = true,
}

local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- ── Reading one item ────────────────────────────────────────────────────────

-- The fields of an item link, empty ones kept: "item:id:enchant:gem1:gem2..."
local function LinkFields(link)
    local itemString = type(link) == "string" and link:match("item:([^|]+)")
    if not itemString then return nil end
    local fields = {}
    for value in (itemString .. ":"):gmatch("([^:]*):") do
        fields[#fields + 1] = value
    end
    return fields
end

local function SocketCount(link)
    local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
    if not getStats then return nil end
    local ok, stats = pcall(getStats, link)
    if not ok or type(stats) ~= "table" then return nil end
    local sockets = 0
    for key, value in pairs(stats) do
        if type(key) == "string" and key:find("^EMPTY_SOCKET_") then
            sockets = sockets + (tonumber(value) or 0)
        end
    end
    return sockets
end

-- "Enchanted: %s" as a pattern that captures the enchant's name.
local enchantPattern
local function EnchantPattern()
    if enchantPattern ~= nil then return enchantPattern end
    local line = ENCHANTED_TOOLTIP_LINE
    if type(line) ~= "string" or not line:find("%%s") then
        enchantPattern = false
        return enchantPattern
    end
    local before, after = line:match("^(.-)%%s(.*)$")
    local function Escape(text) return (text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end
    enchantPattern = "^" .. Escape(before) .. "(.+)" .. Escape(after) .. "$"
    return enchantPattern
end

-- The enchant's name from the item's tooltip, or nil.
local function EnchantName(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local wanted = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent
    local pattern = EnchantPattern()
    for _, line in ipairs(data.lines) do
        local text = Plain(line.leftText)
        if type(text) == "string" then
            if wanted and line.type == wanted then
                return pattern and text:match(pattern) or text
            elseif pattern and not wanted then
                local name = text:match(pattern)
                if name then return name end
            end
        end
    end
    return nil
end

local function ItemLevel(unit, slotID, link)
    if unit == "player" and ItemLocation and ItemLocation.CreateFromEquipmentSlot
        and C_Item and C_Item.GetCurrentItemLevel then
        local okLoc, location = pcall(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slotID)
        if okLoc and location then
            local ok, level = pcall(C_Item.GetCurrentItemLevel, location)
            if ok and type(level) == "number" and level > 0 then return level end
        end
    end
    local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if detailed then
        local ok, level = pcall(detailed, link)
        if ok and type(level) == "number" and level > 0 then return level end
    end
    return nil
end

local function QualityColour(unit, slotID)
    local ok, quality = pcall(GetInventoryItemQuality, unit, slotID)
    quality = ok and Plain(quality)
    if not quality then return 1, 1, 1 end
    if C_Item and C_Item.GetItemQualityColor then
        local okC, r, g, b = pcall(C_Item.GetItemQualityColor, quality)
        if okC and r then return r, g, b end
    end
    local colour = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if colour then return colour.r, colour.g, colour.b end
    return 1, 1, 1
end

local function GemIcon(gemID)
    local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if not get then return nil end
    local ok, icon = pcall(get, gemID)
    return ok and icon or nil
end

-- ── Marks on a slot ─────────────────────────────────────────────────────────

local overlays = {}   -- "Character"/"Inspect" .. slot -> overlay

local function GetOverlay(prefix, slotName, side)
    local key = prefix .. slotName
    if overlays[key] then return overlays[key] end
    local button = _G[prefix .. slotName .. "Slot"]
    if not button then return nil end

    local o = CreateFrame("Frame", nil, button)
    o:SetAllPoints()
    o:SetFrameLevel(button:GetFrameLevel() + 6)

    o.level = o:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    o.level:SetPoint("BOTTOM", o, "BOTTOM", 0, 2)

    o.durability = o:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    o.durability:SetPoint("TOPLEFT", o, "TOPLEFT", 1, -2)

    local anchor, relative, x = "LEFT", "RIGHT", 6
    if side == "left" then anchor, relative, x = "RIGHT", "LEFT", -6 end
    o.enchant = o:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    o.enchant:SetPoint(anchor == "LEFT" and "BOTTOMLEFT" or "BOTTOMRIGHT", o, relative == "RIGHT" and "RIGHT" or "LEFT", x, 1)
    o.enchant:SetWidth(120)
    o.enchant:SetWordWrap(false)
    o.enchant:SetJustifyH(anchor)

    o.gems = o:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    o.gems:SetPoint(anchor == "LEFT" and "TOPLEFT" or "TOPRIGHT", o, relative == "RIGHT" and "RIGHT" or "LEFT", x, -1)
    o.gems:SetJustifyH(anchor)

    overlays[key] = o
    return o
end

local function HideAll(prefix)
    for key, o in pairs(overlays) do
        if not prefix or key:sub(1, #prefix) == prefix then o:Hide() end
    end
end

local function FillSlot(o, unit, slotName, slotID, isPlayer)
    local link = GetInventoryItemLink(unit, slotID)
    if not link then o:Hide() return end

    if settings.itemLevel then
        local level = ItemLevel(unit, slotID, link)
        o.level:SetText(level and tostring(math.floor(level)) or "")
        o.level:SetTextColor(QualityColour(unit, slotID))
        o.level:Show()
    else
        o.level:Hide()
    end

    o.durability:Hide()
    if isPlayer and settings.durability then
        local ok, cur, max = pcall(GetInventoryItemDurability, slotID)
        cur, max = ok and Plain(cur), ok and Plain(max)
        if type(cur) == "number" and type(max) == "number" and max > 0 and cur < max then
            local pct = cur / max
            o.durability:SetText(("%d%%"):format(math.floor(pct * 100 + 0.5)))
            if pct < 0.25 then o.durability:SetTextColor(1, 0.2, 0.2)
            elseif pct < 0.6 then o.durability:SetTextColor(1, 0.8, 0.2)
            else o.durability:SetTextColor(0.8, 0.8, 0.8) end
            o.durability:Show()
        end
    end

    local fields = LinkFields(link) or {}
    o.enchant:Hide()
    if settings.enchants then
        local hasEnchant = fields[2] and fields[2] ~= "" and fields[2] ~= "0"
        if hasEnchant then
            local name = EnchantName(link)
            o.enchant:SetText(name or L["Enchanted"])
            o.enchant:SetTextColor(0.3, 1, 0.3)
            o.enchant:Show()
        else
            local slots = OxedHub.EnchantSlots or FALLBACK_ENCHANT_SLOTS
            -- Which slots take an enchant is known for the main game only.
            if OxedHub.IsMainline and slots[slotName] and slotName ~= "SecondaryHand" then
                o.enchant:SetText(L["No enchant"])
                o.enchant:SetTextColor(1, 0.3, 0.3)
                o.enchant:Show()
            end
        end
    end

    o.gems:Hide()
    if settings.gems then
        local parts = {}
        local filled = 0
        for index = 3, 6 do
            local gemID = tonumber(fields[index])
            if gemID and gemID > 0 then
                filled = filled + 1
                local icon = GemIcon(gemID)
                if icon then parts[#parts + 1] = ("|T%s:14:14:0:0:64:64:5:59:5:59|t"):format(icon) end
            end
        end
        local sockets = SocketCount(link) or 0
        for _ = 1, math.max(0, sockets - filled) do
            parts[#parts + 1] = ("|T%s:14|t"):format(SOCKET_ICON)
        end
        if #parts > 0 then
            o.gems:SetText(table.concat(parts, " "))
            o.gems:Show()
        end
    end

    o:Show()
end

local function RefreshUnit(prefix, unit, isPlayer)
    HideAll(prefix)
    if not running then return end
    for _, slot in ipairs(SLOTS) do
        local slotName, side = slot[1], slot[2]
        local slotID = GetInventorySlotInfo(slotName .. "Slot")
        if slotID then
            local o = GetOverlay(prefix, slotName, side)
            if o then FillSlot(o, unit, slotName, slotID, isPlayer) end
        end
    end
end

-- ── Speed and Catalyst under the model ──────────────────────────────────────

local info   -- the lines under the model

local function CatalystLine()
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local ids = {}
    if tonumber(settings.catalystCurrency) then ids[1] = tonumber(settings.catalystCurrency) end
    for _, id in ipairs(CATALYST_CANDIDATES) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        local ok, currency = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
        if ok and type(currency) == "table" and type(currency.quantity) == "number"
            and (currency.discovered or currency.quantity > 0) then
            local max = tonumber(currency.maxQuantity) or 0
            if max > 0 then
                return (L["Catalyst charges: %d / %d"]):format(currency.quantity, max)
            end
            return (L["Catalyst charges: %d"]):format(currency.quantity)
        end
    end
    return nil
end

local function SpeedLine()
    if not GetUnitSpeed then return nil end
    local ok, current, run, flight, swim = pcall(GetUnitSpeed, "player")
    if not ok then return nil end
    current, run, flight, swim = Plain(current), Plain(run), Plain(flight), Plain(swim)
    if type(current) ~= "number" then return nil end
    local speed = current
    if speed <= 0 then
        if IsSwimming and IsSwimming() and type(swim) == "number" then speed = swim
        elseif IsFlying and IsFlying() and type(flight) == "number" then speed = flight
        else speed = type(run) == "number" and run or 0 end
    end
    return (L["Movement speed: %d%%"]):format(math.floor(speed / BASE_SPEED * 100 + 0.5))
end

local function RefreshInfo()
    if not info then return end
    if not running or not (settings.speed or settings.catalyst) then info:Hide() return end
    local lines = {}
    if settings.speed then
        local line = SpeedLine()
        if line then lines[#lines + 1] = line end
    end
    if settings.catalyst then
        local line = CatalystLine()
        if line then lines[#lines + 1] = line end
    end
    info.text:SetText(table.concat(lines, "\n"))
    info:SetShown(#lines > 0)
end

local function BuildInfo()
    if info or not CharacterMainHandSlot then return end
    info = CreateFrame("Frame", nil, CharacterMainHandSlot)
    info:SetSize(200, 30)
    info:SetPoint("BOTTOM", CharacterMainHandSlot, "TOPRIGHT", 3, 10)
    info.text = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info.text:SetPoint("BOTTOM")
    info.text:SetJustifyH("CENTER")
    -- Speed changes as you move: a few reads a second while the window is open.
    local elapsed = 0
    info:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.25 then return end
        elapsed = 0
        RefreshInfo()
    end)
end

-- ── Hooks and events ────────────────────────────────────────────────────────

local function RefreshCharacter()
    if not running then return end
    if CharacterFrame and CharacterFrame:IsShown() then
        RefreshUnit("Character", "player", true)
        BuildInfo()
        RefreshInfo()
    end
end

local function InspectUnit()
    return InspectFrame and InspectFrame:IsShown() and InspectFrame.unit
end

local inspectLevel
local function RefreshInspect()
    if not running then return end
    local unit = InspectUnit()
    if not unit or not settings.inspect then
        HideAll("Inspect")
        if inspectLevel then inspectLevel:Hide() end
        return
    end
    RefreshUnit("Inspect", unit, false)

    if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel and InspectPaperDollFrame then
        if not inspectLevel then
            inspectLevel = InspectPaperDollFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            if InspectLevelText then
                inspectLevel:SetPoint("TOP", InspectLevelText, "BOTTOM", 0, -3)
            else
                inspectLevel:SetPoint("TOP", InspectPaperDollFrame, "TOP", 0, -52)
            end
        end
        local ok, level = pcall(C_PaperDollInfo.GetInspectItemLevel, unit)
        level = ok and Plain(level)
        if type(level) == "number" and level > 0 then
            inspectLevel:SetText((L["Item level %d"]):format(math.floor(level)))
            inspectLevel:Show()
        else
            inspectLevel:Hide()
        end
    end
end

-- Many item and inventory events arrive in bursts; one read after them.
local queued = false
local function QueueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        RefreshCharacter()
        RefreshInspect()
    end)
end

local hookedCharacter, hookedInspect = false, false
local function Hook()
    if not hookedCharacter and CharacterFrame then
        hookedCharacter = true
        CharacterFrame:HookScript("OnShow", function() if running then QueueRefresh() end end)
    end
    if not hookedInspect and InspectFrame then
        hookedInspect = true
        InspectFrame:HookScript("OnShow", function() if running then QueueRefresh() end end)
        InspectFrame:HookScript("OnHide", function() HideAll("Inspect") end)
    end
end

-- The Catalyst tells which currency it spends while its window is open.
local function LearnCatalyst()
    if not (C_ItemInteraction and C_ItemInteraction.GetItemInteractionInfo) then return end
    local ok, data = pcall(C_ItemInteraction.GetItemInteractionInfo)
    if not ok or type(data) ~= "table" then return end
    local id = tonumber(data.currencyTypeId or data.currencyTypeID)
    if id and id > 0 then settings.catalystCurrency = id end
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        Hook()
        return
    end
    if not running then return end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        local types = Enum and Enum.PlayerInteractionType
        if types and arg1 == types.ItemInteraction then C_Timer.After(0.5, LearnCatalyst) end
        return
    end
    QueueRefresh()
end)
watcher:RegisterEvent("ADDON_LOADED")

local EVENTS = {
    "PLAYER_EQUIPMENT_CHANGED", "UPDATE_INVENTORY_DURABILITY", "SOCKET_INFO_UPDATE",
    "GET_ITEM_INFO_RECEIVED", "INSPECT_READY", "CURRENCY_DISPLAY_UPDATE",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
}

local function SetEvents(on)
    for _, event in ipairs(EVENTS) do
        if on then pcall(watcher.RegisterEvent, watcher, event) else pcall(watcher.UnregisterEvent, watcher, event) end
    end
end

-- ── Settings ────────────────────────────────────────────────────────────────

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.characterpaneinfo
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.characterpaneinfo = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config
end

local function GemsFlag()
    OxedHub.CharacterPaneInfoGems = (running and settings.gems and settings.enchants) or nil
end

local function Changed()
    GemsFlag()
    QueueRefresh()
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        local w = API:CreateOptionsWindow("Character Pane Info", 440, 380)
        w:AddCheckbox(settings, "itemLevel", "Item level on each slot", nil, Changed)
        w:AddCheckbox(settings, "enchants", "Enchant beside each slot",
            "Green with its name, or red when an enchantable slot has none.", Changed)
        w:AddCheckbox(settings, "gems", "Gems and empty sockets beside each slot", nil, Changed)
        w:AddCheckbox(settings, "durability", "Durability on your own gear",
            "Only once an item has worn below 100%.", Changed)
        w:AddCheckbox(settings, "inspect", "The same on the inspect window", nil, Changed)
        w:AddCheckbox(settings, "speed", "Movement speed under the model", nil, Changed)
        w:AddCheckbox(settings, "catalyst", "Catalyst charges under the model",
            "Learned anew each season the first time you open the Catalyst.", Changed)
        w:AddNote("With enchants and gems both on, Missing Gems leaves its own slot marks off; its reminders before a run still work.")
        w:AddModuleLinks("Works together with", { "missinggems", "durability", "attributes" })
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- ── Registration ────────────────────────────────────────────────────────────

local function Start()
    if running then return end
    running = true
    GemsFlag()
    Hook()
    SetEvents(true)
    QueueRefresh()
end

local function Stop()
    running = false
    GemsFlag()
    SetEvents(false)
    HideAll()
    if info then info:Hide() end
    if inspectLevel then inspectLevel:Hide() end
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    BindSettings()
    Hook()
    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "characterpaneinfo",
        name     = "Character Pane Info",
        version  = "1.0.0",
        author   = "Oxed",
        category = "character",
        added    = 20261206,
        updated  = 20261206,
        keywords = { "item level", "ilvl", "enchant", "gem", "socket", "durability", "inspect", "catalyst", "speed" },
        desc     = "Item level, enchants, gems and durability on the character and inspect windows.",
        icon     = "Interface\\Icons\\INV_Helmet_03",

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, config)
            settings = config
            Start()
        end,

        OnDisable = function() Stop() end,
    })
end)
