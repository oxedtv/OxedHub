-- ============================================================================
-- Merchant Price Fix (built-in OxedHub module)
-- The vendor window paints every price of an item red as soon as you are
-- short of any one of them, so you cannot tell which currency is missing.
-- This colours each price on its own: red only where you have too little.
-- Hovering an item also lists every price with what you have, including any
-- the window has no room to show.
--
-- ⚠ Notes for whoever edits this next:
--   * Runs after MerchantFrame_UpdateMerchantInfo and repaints its texts; it
--     never changes what is sold or bought.
--   * The alternate-price buttons are numbered by prices that have an icon,
--     the way the game fills them, not by the price's own index.
--   * What you have is read by the link: a currency link is a currency, any
--     other link is an item (bags and reagent bags, as the vendor takes it).
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L

local DEFAULTS = {
    enabled  = false,   -- off until the player switches it on
    colours  = true,    -- red only on the prices you are short of
    tooltip  = true,    -- every price with have / need on hover
}

local settings
local optionsWindow
local hooked = false

local RED   = { 1, 0.25, 0.25 }
local WHITE = { 1, 1, 1 }

-- ── What you have ───────────────────────────────────────────────────────────

local function IsCurrencyLink(link)
    return type(link) == "string" and link:find("currency:", 1, true) ~= nil
end

local function Owned(link)
    if type(link) ~= "string" then return nil end
    if IsCurrencyLink(link) then
        if not C_CurrencyInfo then return nil end
        local info = C_CurrencyInfo.GetCurrencyInfoFromLink and C_CurrencyInfo.GetCurrencyInfoFromLink(link)
        if not info and C_CurrencyInfo.GetCurrencyInfo then
            local id = tonumber(link:match("currency:(%d+)"))
            info = id and C_CurrencyInfo.GetCurrencyInfo(id)
        end
        return info and info.quantity or nil
    end
    if C_Item and C_Item.GetItemCount then
        return C_Item.GetItemCount(link, false, false, true) or 0
    end
    return GetItemCount and GetItemCount(link, false, false, true) or nil
end

local function Price(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(index)
        if info then return info.price end
    end
    return (select(3, GetMerchantItemInfo(index)))
end

-- Every price of one vendor item: { texture, value, link, name, owned }.
local function Costs(index)
    local out = {}
    local count = GetMerchantItemCostInfo and GetMerchantItemCostInfo(index) or 0
    for i = 1, count do
        local texture, value, link, name = GetMerchantItemCostItem(index, i)
        out[#out + 1] = { texture = texture, value = value, link = link, name = name, owned = Owned(link) }
    end
    return out
end

-- true, false, or nil while the game has not said what it is yet.
local function Enough(cost)
    if type(cost.value) ~= "number" or cost.value <= 0 then return true end
    if type(cost.owned) ~= "number" then return nil end
    return cost.owned >= cost.value
end

-- ── Colouring the window ────────────────────────────────────────────────────

local function SetTextColour(text, colour)
    if text and text.SetTextColor then text:SetTextColor(colour[1], colour[2], colour[3]) end
end

local function Repaint()
    if not (settings and settings.enabled and settings.colours) then return end
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    if MerchantFrame.selectedTab and MerchantFrame.selectedTab ~= 1 then return end

    local perPage = MERCHANT_ITEMS_PER_PAGE or 10
    local money = GetMoney()
    for i = 1, perPage do
        local itemButton = _G["MerchantItem" .. i .. "ItemButton"]
        local index = itemButton and itemButton:IsShown() and itemButton:GetID()
        if type(index) == "number" and index > 0 then
            -- Gold
            local price = Price(index)
            local moneyFrame = _G["MerchantItem" .. i .. "MoneyFrame"]
            if moneyFrame and moneyFrame:IsShown() and type(price) == "number" and price > 0 and SetMoneyFrameColor then
                pcall(SetMoneyFrameColor, moneyFrame:GetName(), money >= price and "white" or "red")
            end
            -- Currencies and items, numbered the way the game fills them.
            local shown = 0
            for _, cost in ipairs(Costs(index)) do
                if cost.texture then
                    shown = shown + 1
                    local name = "MerchantItem" .. i .. "AltCurrencyFrameItem" .. shown
                    local button = _G[name]
                    if not button then break end
                    local enough = Enough(cost)
                    if enough ~= nil then
                        SetTextColour(button.Text or _G[name .. "Text"], enough and WHITE or RED)
                    end
                end
            end
        end
    end
end

-- ── Every price on hover ────────────────────────────────────────────────────

local function Amount(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end

local function AddCosts(tooltip)
    if not (settings and settings.enabled and settings.tooltip) then return end
    if tooltip ~= GameTooltip then return end
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    if MerchantFrame.selectedTab and MerchantFrame.selectedTab ~= 1 then return end
    local owner = tooltip:GetOwner()
    local ownerName = owner and owner.GetName and owner:GetName()
    if type(ownerName) ~= "string" or not ownerName:match("^MerchantItem%d+ItemButton$") then return end
    local index = owner:GetID()
    if type(index) ~= "number" or index <= 0 then return end

    local lines = {}
    local price = Price(index)
    if type(price) == "number" and price > 0 and GetMoneyString then
        local have = GetMoney()
        lines[#lines + 1] = { GetMoneyString(price, true), GetMoneyString(have, true), have >= price }
    end
    for _, cost in ipairs(Costs(index)) do
        if type(cost.value) == "number" and cost.value > 0 then
            local icon = cost.texture and ("|T" .. tostring(cost.texture) .. ":14|t ") or ""
            local label = icon .. Amount(cost.value) .. (type(cost.name) == "string" and (" " .. cost.name) or "")
            local have = type(cost.owned) == "number" and Amount(cost.owned) or "?"
            lines[#lines + 1] = { label, have, Enough(cost) }
        end
    end
    if #lines == 0 then return end

    tooltip:AddLine(" ")
    tooltip:AddDoubleLine(L["Price"], L["You have"], 1, 0.82, 0, 1, 0.82, 0)
    for _, line in ipairs(lines) do
        local colour = line[3] == false and RED or WHITE
        tooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, colour[1], colour[2], colour[3])
    end
    tooltip:Show()
end

-- ── Hooks, made once, quiet while the module is off ─────────────────────────

local function Hook()
    if hooked then return end
    hooked = true
    if MerchantFrame_UpdateMerchantInfo then
        hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function() pcall(Repaint) end)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
            if settings and settings.enabled then pcall(AddCosts, tooltip) end
        end)
    elseif GameTooltip then
        GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
            if settings and settings.enabled then pcall(AddCosts, tooltip) end
        end)
    end
end

-- The window as the game would draw it, once the module is switched on or off.
local function Redraw()
    if MerchantFrame and MerchantFrame:IsShown() and MerchantFrame_Update then
        pcall(MerchantFrame_Update)
    end
end

-- ── Options ─────────────────────────────────────────────────────────────────

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        optionsWindow = API:CreateOptionsWindow("Merchant Price Fix", 420, 200)
        optionsWindow:AddCheckbox(settings, "colours", "Red only on what you are short of",
            "Each price on its own: the ones you have enough of stay white.", Redraw)
        optionsWindow:AddCheckbox(settings, "tooltip", "Every price on hover",
            "Lists each price of the item with how much you have, including any the window has no room for.")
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
    local config = OxedHubDB.modules.merchantpricefix
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.merchantpricefix = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    settings = config

    if not OxedHub.ModuleAPI then return end
    OxedHub.ModuleAPI:Register({
        id       = "merchantpricefix",
        name     = "Merchant Price Fix",
        version  = "1.0.0",
        author   = "Oxed",
        category = "items",
        added    = 20261207,
        updated  = 20261207,
        keywords = { "vendor", "merchant", "price", "currency", "cost", "afford", "red" },
        desc     = "Reds out only the currencies you are short of, and lists every price on hover.",
        icon     = "Interface\\Icons\\INV_Misc_Coin_17",
        defaults = DEFAULTS,
        OnOptionsShow = function() ShowOptions() end,
        OnEnable = function(_, cfg)
            settings = cfg
            Hook()
            Redraw()
        end,
        OnDisable = function() Redraw() end,
    })
end)
