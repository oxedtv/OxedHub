-- ============================================================================
-- Buff Reminder: group check, shopping list, combat rebuff
-- Loaded after BuffReminder.lua and fed by what it leaves in
-- OxedHub.BuffReminderShared. Kept apart because that file is close to Lua's
-- limit of 200 locals in one main chunk.
--
--   * Group check: on a ready check, how many nearby players lack food, a
--     flask, a rune or a group buff. Out of combat only.
--   * Shopping list: how many of an item to keep, opened at the auction house
--     when something is short.
--   * Combat rebuff: one secure button for your class's group buff, where the
--     bar normally is. Its action is set out of combat; in a fight only its
--     look changes, which the game allows.
-- All three do nothing until BuffReminder calls OnStart (the module is on).
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Shared = OxedHub.BuffReminderShared
local Data = OxedHub.BuffReminderData
if not Shared or not Data then return end

local IsSecret = Shared.IsSecret
local running = false

local function Settings() return Shared.Settings() end

-- ── Group check ─────────────────────────────────────────────────────────────

local CHECK_SECONDS = 30
local CHECK_ICON = 34
local check, checkIcons = nil, {}
local checkUntil, checkTicker = 0, nil

local function Set(ids)
    local set = {}
    for _, id in ipairs(ids or {}) do set[id] = true end
    return set
end

-- The consumables looked for on everybody, taken from the reminders' own data.
local consumables
local function Consumables()
    if consumables then return consumables end
    consumables = {}
    local want = { food = true, flask = true, rune = true }
    for _, entry in ipairs(Data.CONSUMABLE) do
        if want[entry.key] then
            consumables[#consumables + 1] = {
                key = entry.key, entry = entry, spells = Set(entry.auras), food = entry.key == "food",
                texture = entry.icon or (entry.auras and Shared.SpellTexture(entry.auras[1])),
            }
        end
    end
    return consumables
end

-- Which consumables `unit` has, as { food = true, ... }; nil when the game
-- will not say, so nobody is named for something that cannot be seen.
local function HasConsumables(unit, wanted)
    local has = {}
    for i = 1, 60 do
        local ok, aura = pcall(Shared.AuraAt, unit, i)
        if not ok or IsSecret(aura) then return nil end
        if not aura then break end
        if IsSecret(aura.spellId) or IsSecret(aura.name) then return nil end
        for _, kind in ipairs(wanted) do
            if kind.food then
                if Shared.IsFoodAura(aura) then has[kind.key] = true end
            elseif aura.spellId and kind.spells[aura.spellId] then
                has[kind.key] = true
            end
        end
    end
    return has
end

-- One result per thing somebody lacks: { label, texture, names }.
local function Survey()
    local units, count = Shared.GroupUnits()
    local wanted = Consumables()
    local results = {}
    local people = {}
    for i = 1, count do
        local unit = units[i]
        if Shared.Countable(unit) then
            local ok, name = pcall(UnitName, unit)
            if ok and not IsSecret(name) and type(name) == "string" then
                people[#people + 1] = { unit = unit, name = name, has = HasConsumables(unit, wanted) }
            end
        end
    end
    for _, kind in ipairs(wanted) do
        local names
        for _, person in ipairs(people) do
            if person.has and not person.has[kind.key] then
                names = names or {}
                names[#names + 1] = person.name
            end
        end
        if names then
            results[#results + 1] = { label = Shared.LabelOf(kind.entry), texture = kind.texture, names = names }
        end
    end
    for _, entry in ipairs(Data.RAID) do
        -- Shouts and auras reach one party only; opt-in ones are not expected.
        if not entry.noAsk and Shared.GroupHasClass(entry.class) then
            local names
            for _, person in ipairs(people) do
                if Shared.Benefits(entry, person.unit) and Shared.FindAura(person.unit, entry.auras) == false then
                    names = names or {}
                    names[#names + 1] = person.name
                end
            end
            if names then
                results[#results + 1] = { label = Shared.LabelOf(entry),
                    texture = Shared.SpellTexture(entry.known or entry.castList[1]), names = names }
            end
        end
    end
    return results
end

local function GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    return IsInGroup() and "PARTY" or nil
end

-- "Missing Flask: Ann, Bob". Chat lines end at 255 characters, so a long list
-- goes out in pieces. Only ever on the player's own click.
local function PostNames(result)
    local channel = GroupChannel()
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not channel or not send or InCombatLockdown() then return end
    local start = (L["Missing %s: "]):format(result.label)
    local line = start
    for _, name in ipairs(result.names) do
        local piece = (line == start and "" or ", ") .. name
        if #line + #piece > 240 then
            send(line, channel)
            line, piece = start, name
        end
        line = line .. piece
    end
    send(line, channel)
end

local function HideCheck()
    checkUntil = 0
    if checkTicker then checkTicker:Cancel() checkTicker = nil end
    if check then check:Hide() end
end

local function CheckIcon(i)
    local b = checkIcons[i]
    if b then return b end
    b = CreateFrame("Button", nil, check)
    b:SetSize(CHECK_ICON, CHECK_ICON)
    b:SetPoint("TOPLEFT", check, "TOPLEFT", 8 + (i - 1) * (CHECK_ICON + 6), -22)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.count:SetTextColor(1, 0.35, 0.35)
    b:SetScript("OnEnter", function(self)
        local result = self.result
        if not result then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText((L["Missing %s: "]):format(result.label))
        GameTooltip:AddLine(table.concat(result.names, ", "), 1, 1, 1, true)
        GameTooltip:AddLine(L["Click to post this in group chat"], 0.5, 1, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        if self.result and not IsShiftKeyDown() then PostNames(self.result) end
    end)
    -- The icons cover most of the frame, so it is dragged by them too.
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() check:GetScript("OnDragStart")(check) end)
    b:SetScript("OnDragStop", function() check:GetScript("OnDragStop")(check) end)
    checkIcons[i] = b
    return b
end

local function EnsureCheck()
    if check then return end
    check = CreateFrame("Frame", "OxedHubBuffGroupCheck", UIParent, "BackdropTemplate")
    check:SetFrameStrata("MEDIUM")
    check:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    check:SetBackdropColor(0, 0, 0, 0.8)
    check:SetBackdropBorderColor(0.5, 0.5, 0.5)
    check:SetClampedToScreen(true)
    check:SetMovable(true)
    check:EnableMouse(true)
    check:RegisterForDrag("LeftButton")
    check:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() then self.moving = true self:StartMoving() end
    end)
    check:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = false
        self:StopMovingOrSizing()
        local settings = Settings()
        local point, _, _, x, y = self:GetPoint(1)
        settings.groupCheckPoint, settings.groupCheckX, settings.groupCheckY = point, x, y
    end)
    check.title = check:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    check.title:SetPoint("TOPLEFT", 8, -7)
    local settings = Settings()
    local point = settings.groupCheckPoint or "CENTER"
    check:SetPoint(point, UIParent, point, settings.groupCheckX or 0, settings.groupCheckY or 260)
    check:Hide()
end

local function UpdateCheck()
    if not running or InCombatLockdown() or GetTime() >= checkUntil then return HideCheck() end
    local results = Survey()
    check.title:SetText(#results > 0 and L["Group check"] or L["Group check: nobody nearby lacks anything"])
    for i = 1, math.max(#results, #checkIcons) do
        local result = results[i]
        local b = checkIcons[i] or CheckIcon(i)
        b.result = result
        if result then
            b.icon:SetTexture(result.texture or 134400)
            b.count:SetText(#result.names)
        end
        b:SetShown(result ~= nil)
    end
    local width = math.max(#results * (CHECK_ICON + 6) + 10, check.title:GetStringWidth() + 18)
    check:SetSize(width, #results > 0 and CHECK_ICON + 30 or 26)
    check:Show()
end

-- asked: from the options button, which works alone and whatever the setting.
Shared.ShowGroupCheck = function(asked)
    local settings = Settings()
    if not settings or InCombatLockdown() then return end
    if not running then
        if asked then print("|cff00ccffOxedHub|r " .. L["Switch Buff Reminder on first."]) end
        return
    end
    if not asked then
        if not IsInGroup() or settings.groupCheck == "off" then return end
        if settings.groupCheck == "lead"
            and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then return end
    end
    EnsureCheck()
    checkUntil = GetTime() + CHECK_SECONDS
    if not checkTicker then checkTicker = C_Timer.NewTicker(2, UpdateCheck) end
    UpdateCheck()
end

-- ── Shopping list ───────────────────────────────────────────────────────────

local shop, shopRows = nil, {}
local MAX_SHOP = 15
local atAuctionHouse = false

local function ItemName(itemID)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    return name
end

-- Bags, bank and warband bank together: what is in the bank need not be bought.
local function Owned(itemID)
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    return count and count(itemID, true, false, true, true) or 0
end

-- The list in a steady order, what is short first.
local function StockList()
    local list = {}
    for id, keep in pairs(Settings().keepStock) do
        if type(id) == "number" and type(keep) == "number" then
            local have = Owned(id)
            list[#list + 1] = { id = id, keep = keep, have = have, short = have < keep }
        end
    end
    table.sort(list, function(a, b)
        if a.short ~= b.short then return a.short end
        return a.id < b.id
    end)
    return list
end

-- Types the name into the auction house's own search and starts it. The
-- window differs between the clients; with neither, nothing happens.
local function SearchAuctions(itemID)
    local name = ItemName(itemID)
    if not name or not atAuctionHouse then return end
    pcall(function()
        if AuctionHouseFrame and AuctionHouseFrame.SearchBar then
            if AuctionHouseFrameDisplayMode and AuctionHouseFrame.SetDisplayMode then
                AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
            end
            AuctionHouseFrame.SearchBar.SearchBox:SetText(name)
            AuctionHouseFrame.SearchBar:StartSearch()
        elseif BrowseName and AuctionFrameBrowse_Search then
            BrowseName:SetText(name)
            AuctionFrameBrowse_Search()
        end
    end)
end

local RefreshShop

local function SmallButton(row, text, width, onClick)
    local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Change(itemID, by)
    if IsShiftKeyDown() then by = by * 10 end
    local stock = Settings().keepStock
    stock[itemID] = math.max(1, math.min(999, (stock[itemID] or 1) + by))
    RefreshShop()
end

local function ShopRow(i)
    local row = shopRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, shop)
    row:SetSize(shop:GetWidth() - 30, 24)
    row:SetPoint("TOPLEFT", shop, "TOPLEFT", 16, shop.rowsTop - (i - 1) * 26)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.id)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT")
    row.remove = SmallButton(row, "x", 22, function()
        Settings().keepStock[row.id] = nil
        RefreshShop()
    end)
    row.remove:SetPoint("RIGHT")
    row.search = SmallButton(row, L["Search"], 64, function() SearchAuctions(row.id) end)
    row.search:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
    row.more = SmallButton(row, "+", 22, function() Change(row.id, 1) end)
    row.more:SetPoint("RIGHT", row.search, "LEFT", -4, 0)
    row.less = SmallButton(row, "-", 22, function() Change(row.id, -1) end)
    row.less:SetPoint("RIGHT", row.more, "LEFT", -2, 0)
    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.count:SetPoint("RIGHT", row.less, "LEFT", -6, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    shopRows[i] = row
    return row
end

RefreshShop = function()
    if not shop then return end
    local list = StockList()
    local waiting = false
    for i = 1, math.max(#list, #shopRows) do
        local item = list[i]
        local row = item and ShopRow(i) or shopRows[i]
        if item then
            local name = ItemName(item.id)
            if not name then waiting = true end
            row.id = item.id
            row.icon:SetTexture(Shared.ItemIcon(item.id) or 134400)
            row.name:SetText(name or (L["Item "] .. item.id))
            row.count:SetText(("%d/%d"):format(item.have, item.keep))
            if item.short then row.count:SetTextColor(1, 0.35, 0.35) else row.count:SetTextColor(0.5, 1, 0.5) end
            row.search:SetEnabled(atAuctionHouse and name ~= nil)
        end
        row:SetShown(item ~= nil)
    end
    shop.empty:SetShown(#list == 0)
    shop:SetHeight(-shop.rowsTop + math.max(1, #list) * 26 + 16)
    -- Names come from the server; look once more when they should be here.
    if waiting and not shop.waited then
        shop.waited = true
        C_Timer.After(1, function() if shop:IsShown() then RefreshShop() end end)
    elseif not waiting then
        shop.waited = nil
    end
end

local function DropOnShop()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not id then return end
    ClearCursor()
    local stock = Settings().keepStock
    if stock[id] then return end
    if #StockList() >= MAX_SHOP then
        shop.drop:SetText((L["The list holds %d items."]):format(MAX_SHOP))
        return
    end
    stock[id] = math.max(5, Owned(id))
    RefreshShop()
end

local function EnsureShop()
    if shop then return true end
    local API = OxedHub.ModuleAPI
    if not API or not Settings() then return false end
    shop = API:CreateOptionsWindow("Buff Reminder: Shopping list", 440, 200)
    shop:AddNote("Say how many of each item to keep. Bags and bank are counted together. + and - change the number, with Shift by ten.")
    shop.drop = CreateFrame("Button", nil, shop, "UIPanelButtonTemplate")
    shop.drop:SetSize(shop:GetWidth() - 40, 28)
    shop.drop:SetPoint("TOPLEFT", shop, "TOPLEFT", 20, shop.cursorY - 6)
    shop.drop:SetText(L["Drop an item here to add it"])
    shop.drop:SetScript("OnReceiveDrag", DropOnShop)
    shop.drop:SetScript("OnClick", DropOnShop)
    shop.rowsTop = shop.cursorY - 44
    shop.empty = shop:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    shop.empty:SetPoint("TOPLEFT", shop, "TOPLEFT", 22, shop.rowsTop - 6)
    shop.empty:SetText(L["Nothing on the list yet."])
    shop:HookScript("OnShow", RefreshShop)
    shop:RegisterEvent("BAG_UPDATE_DELAYED")
    shop:SetScript("OnEvent", function(self) if self:IsShown() then RefreshShop() end end)
    shop:Hide()
    return true
end

Shared.ToggleShopping = function()
    if not EnsureShop() then return end
    if shop:IsShown() then shop:Hide() else shop:Show() shop:Raise() end
end

local function AuctionHouse(open)
    atAuctionHouse = open
    if not open then
        if shop and shop.byAuctionHouse then shop:Hide() end
        if shop then shop.byAuctionHouse = nil RefreshShop() end
        return
    end
    local settings = Settings()
    if not settings then return end
    local short = false
    for _, item in ipairs(StockList()) do short = short or item.short end
    if settings.keepAtAH and short and EnsureShop() and not shop:IsShown() then
        shop.byAuctionHouse = true
        local house = AuctionHouseFrame or AuctionFrame
        if house then
            shop:ClearAllPoints()
            shop:SetPoint("TOPLEFT", house, "TOPRIGHT", 8, 0)
        end
        shop:Show()
    end
    RefreshShop()
end

-- ── Combat rebuff ───────────────────────────────────────────────────────────

local FAINT = 0.25
local rebuff, rebuffEntry, rebuffTicker
local misses = 0

-- Can this buff be read in a fight? Where auras are hidden, a read comes back
-- empty even when the buff is there, and an empty read must not light the
-- button up.
local function Readable(ids)
    if not C_Secrets then return true end
    if not C_Secrets.ShouldSpellAuraBeSecret then return false end
    for _, id in ipairs(ids) do
        local ok, secret = pcall(C_Secrets.ShouldSpellAuraBeSecret, id)
        if not ok or IsSecret(secret) or secret ~= false then return false end
    end
    return true
end

-- Only the look changes here: alpha, text and textures, never show, hide,
-- place or action, which are refused in combat.
local function Look(count)
    rebuff:SetAlpha(count > 0 and 1 or FAINT)
    rebuff.count:SetText(count > 0 and count or "")
    rebuff.edge:SetShown(count > 0)
end

local function CheckRebuff()
    if not rebuff or not rebuffEntry or not InCombatLockdown() then return end
    local missing = 0
    if Readable(rebuffEntry.auras) then
        local units, count = Shared.GroupUnits()
        for i = 1, count do
            local unit = units[i]
            if Shared.Countable(unit) and Shared.Benefits(rebuffEntry, unit)
                and Shared.FindAura(unit, rebuffEntry.auras) == false then
                missing = missing + 1
            end
        end
    end
    -- Two empty looks in a row, for the same reason as Readable.
    misses = missing > 0 and misses + 1 or 0
    Look(misses >= 2 and missing or 0)
end

local function StopTicker()
    if rebuffTicker then rebuffTicker:Cancel() rebuffTicker = nil end
end

local function MyGroupBuff()
    local _, class = UnitClass("player")
    for _, entry in ipairs(Data.RAID) do
        -- Blessings are one per player and each can want another: not one button.
        if entry.class == class and not entry.check and not entry.optIn then
            local spell = Shared.CastSpellFor(entry)
            if spell and Shared.Known(spell) then return entry, spell end
        end
    end
end

-- Builds, aims and places the button, or puts it away. Out of combat only;
-- in combat it waits for PLAYER_REGEN_ENABLED.
local function SetUpRebuff()
    if InCombatLockdown() then return end
    local settings = Settings()
    local entry, spell
    if running and settings and settings.combatRebuff then entry, spell = MyGroupBuff() end
    rebuffEntry = entry
    if not entry then
        if rebuff then
            UnregisterStateDriver(rebuff, "visibility")
            rebuff:Hide()
        end
        return
    end
    if not rebuff then
        rebuff = CreateFrame("Button", "OxedHubBuffCombatButton", UIParent, "SecureActionButtonTemplate")
        rebuff:RegisterForClicks("AnyUp", "AnyDown")
        rebuff:SetFrameStrata("MEDIUM")
        rebuff.edge = rebuff:CreateTexture(nil, "BACKGROUND")
        rebuff.edge:SetPoint("TOPLEFT", -2, 2)
        rebuff.edge:SetPoint("BOTTOMRIGHT", 2, -2)
        rebuff.edge:SetColorTexture(1, 0.3, 0.3, 0.9)
        rebuff.icon = rebuff:CreateTexture(nil, "ARTWORK")
        rebuff.icon:SetAllPoints()
        rebuff.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local over = Shared.AddGCD(rebuff)
        rebuff.count = over:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
        rebuff.count:SetPoint("BOTTOMRIGHT", -2, 2)
        rebuff:SetScript("PostClick", function(_, mouse)
            if mouse == "LeftButton" then Shared.WatchGCD() end
        end)
    end
    rebuff.record = { spell = spell }   -- what the global cooldown is asked about
    local size = Shared.IconSize()
    rebuff:SetSize(size, size)
    rebuff:ClearAllPoints()
    local point = settings.point or "CENTER"
    rebuff:SetPoint(point, UIParent, point, settings.x or 0, settings.y or 180)
    rebuff.icon:SetTexture(Shared.SpellTexture(spell) or 134400)
    local name = Shared.SpellName(spell)
    if entry.single and name then
        -- One player at a time: whoever the mouse or the target is on, else you.
        rebuff:SetAttribute("type1", "macro")
        rebuff:SetAttribute("macrotext1", ("/cast [@mouseover,help,nodead][@target,help,nodead][@player] %s"):format(name))
    else
        rebuff:SetAttribute("type1", "spell")
        rebuff:SetAttribute("spell1", spell)
        rebuff:SetAttribute("unit1", "player")
    end
    Look(0)
    RegisterStateDriver(rebuff, "visibility", "[combat,nodead,nopetbattle] show; hide")
end

-- ── Events ──────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
    if event == "READY_CHECK" then
        Shared.ShowGroupCheck()
    elseif event == "AUCTION_HOUSE_SHOW" then
        AuctionHouse(true)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        AuctionHouse(false)
    elseif event == "PLAYER_REGEN_DISABLED" then
        HideCheck()
        misses = 0
        if rebuffEntry and not rebuffTicker then rebuffTicker = C_Timer.NewTicker(1.5, CheckRebuff) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        StopTicker()
        SetUpRebuff()
        if not running then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    else
        SetUpRebuff()   -- a new spell, spec or rank
    end
end)

local EVENTS = { "READY_CHECK", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED" }

-- Called when the module starts, and again when a setting here changes.
Shared.OnStart = function()
    running = true
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    SetUpRebuff()
end

Shared.OnStop = function()
    running = false
    events:UnregisterAllEvents()
    HideCheck()
    StopTicker()
    -- A secure button cannot be put away in combat; it goes when that ends.
    if InCombatLockdown() then events:RegisterEvent("PLAYER_REGEN_ENABLED") else SetUpRebuff() end
end
