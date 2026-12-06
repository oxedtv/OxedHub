-- ============================================================================
-- Warband Gold Sync (built-in OxedHub module)
-- Every character keeps a set amount of gold. When a bank is opened, anything
-- above it goes into the warband bank, and anything short of it comes out,
-- as far as the warband bank holds it. One amount for everyone, and an own
-- amount for any character that should keep more or less.
--
-- One move per visit, after a short wait so the bank is ready. Hold Shift
-- while opening the bank to leave the gold alone that time.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled   = false,  -- off until the player switches it on (see ModuleAPI:Register)
    keepGold  = 5000,   -- gold every character keeps, unless it has its own amount
    deposit   = true,   -- put what is above the amount into the warband bank
    withdraw  = true,   -- take what is missing out of it
    wholeGold = true,   -- move whole gold only; silver and copper stay in the bags
    chat      = true,   -- say what moved
}

local settings          -- OxedHubDB.modules.warbandgoldsync, bound at login
local running = false
local optionsWindow

local PREFIX = "|cff00ff00OxedHub:|r "
local COPPER_PER_GOLD = 10000
local MOVE_DELAY = 0.6   -- seconds after the bank opens

local function AccountBank()
    return Enum and Enum.BankType and Enum.BankType.Account
end

local function Supported()
    return C_Bank and C_Bank.DepositMoney and C_Bank.WithdrawMoney and C_Bank.FetchDepositedMoney
        and AccountBank() ~= nil
end

-- "Name-Realm"; nil while the realm is not known yet.
local function CharacterKey()
    local name = UnitName("player")
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if type(name) ~= "string" or type(realm) ~= "string" or realm == "" then return nil end
    return name .. "-" .. realm
end

-- Gold this character keeps, in copper.
local function KeepCopper()
    local key = CharacterKey()
    local own = key and settings.perChar[key]
    local gold = tonumber(own) or tonumber(settings.keepGold) or 0
    return math.max(0, math.floor(gold)) * COPPER_PER_GOLD
end

local function Allowed(check)
    if not check then return true end
    local ok, yes = pcall(check, AccountBank())
    return ok and yes ~= false
end

-- ── The move ────────────────────────────────────────────────────────────────

local function Coins(copper)
    if GetMoneyString then return GetMoneyString(copper, true) end
    return tostring(math.floor(copper / COPPER_PER_GOLD)) .. "g"
end

local function Sync()
    if not running or not Supported() then return end
    local money = GetMoney() or 0
    local keep = KeepCopper()
    local okBank, banked = pcall(C_Bank.FetchDepositedMoney, AccountBank())
    banked = okBank and tonumber(banked) or 0

    if money > keep and settings.deposit then
        local amount = money - keep
        if settings.wholeGold then amount = math.floor(amount / COPPER_PER_GOLD) * COPPER_PER_GOLD end
        if amount <= 0 or not Allowed(C_Bank.CanDepositMoney) then return end
        local ok = pcall(C_Bank.DepositMoney, AccountBank(), amount)
        if ok and settings.chat then
            print(PREFIX .. (L["Put %s into the warband bank, keeping %s."]):format(Coins(amount), Coins(keep)))
        end
    elseif money < keep and settings.withdraw then
        local amount = math.min(keep - money, banked)
        if settings.wholeGold then amount = math.ceil(amount / COPPER_PER_GOLD) * COPPER_PER_GOLD end
        -- Rounding up must not ask for more than is there.
        if amount > banked then amount = math.floor(banked / COPPER_PER_GOLD) * COPPER_PER_GOLD end
        if amount <= 0 then
            if settings.chat and banked < COPPER_PER_GOLD then
                print(PREFIX .. L["The warband bank has no gold to top this character up."])
            end
            return
        end
        if not Allowed(C_Bank.CanWithdrawMoney) then return end
        local ok = pcall(C_Bank.WithdrawMoney, AccountBank(), amount)
        if ok and settings.chat then
            print(PREFIX .. (L["Took %s from the warband bank, to keep %s."]):format(Coins(amount), Coins(keep)))
        end
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

local doneThisVisit = false

local function BankOpened()
    if doneThisVisit then return end
    doneThisVisit = true
    if IsShiftKeyDown() then
        if settings.chat then print(PREFIX .. L["Shift held: gold left as it is this time."]) end
        return
    end
    C_Timer.After(MOVE_DELAY, Sync)
end

local function IsBankInteraction(kind)
    local types = Enum and Enum.PlayerInteractionType
    if not types or not kind then return false end
    return kind == types.Banker or kind == types.AccountBanker or kind == types.CharacterBanker
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, kind)
    if not running then return end
    if event == "BANKFRAME_OPENED" then
        BankOpened()
    elseif event == "BANKFRAME_CLOSED" then
        doneThisVisit = false
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if IsBankInteraction(kind) then BankOpened() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if IsBankInteraction(kind) then doneThisVisit = false end
    end
end)

local EVENTS = {
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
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
    local config = OxedHubDB.modules.warbandgoldsync
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.warbandgoldsync = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    -- "Name-Realm" -> gold that character keeps instead of keepGold. Names
    -- players, so it is never shared (ShareableKey leaves unlisted tables out).
    if type(config.perChar) ~= "table" then config.perChar = {} end
    settings = config
end

-- A box for a whole number of gold. get() gives the number or nil, set(n)
-- saves it (nil for an empty box).
local function AddGoldBox(w, caption, get, set)
    local label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("TOPLEFT", w, "TOPLEFT", 20, w.cursorY - 6)
    label:SetText(caption)

    -- ⚠ SetAutoFocus(false): a new EditBox takes the keyboard at once.
    local box = CreateFrame("EditBox", nil, w, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(9)
    box:SetSize(110, 22)
    box:SetPoint("TOPLEFT", w, "TOPLEFT", w:GetWidth() - 170, w.cursorY - 2)
    local unit = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    unit:SetPoint("LEFT", box, "RIGHT", 6, 0)
    unit:SetText(L["gold"])

    local function Show()
        local value = get()
        box:SetText(value and tostring(value) or "")
    end
    local function Save()
        local text = strtrim(box:GetText() or "")
        set(text ~= "" and tonumber(text) or nil)
        box:ClearFocus()
        Show()
    end
    box:SetScript("OnEnterPressed", Save)
    box:SetScript("OnEditFocusLost", Save)
    box:SetScript("OnEscapePressed", function(self)
        Show()
        self:ClearFocus()
    end)
    box.Refresh = Show
    w:HookScript("OnHide", function() box:ClearFocus() end)
    table.insert(w.checks, box)
    w.cursorY = w.cursorY - 30
    return box, label
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        local w = API:CreateOptionsWindow("Warband Gold Sync", 460, 340)
        AddGoldBox(w, L["Every character keeps"],
            function() return tonumber(settings.keepGold) or 0 end,
            function(value) settings.keepGold = value or 0 end)
        local _, ownLabel = AddGoldBox(w, L["This character keeps"],
            function()
                local key = CharacterKey()
                return key and tonumber(settings.perChar[key]) or nil
            end,
            function(value)
                local key = CharacterKey()
                if key then settings.perChar[key] = value end
            end)
        w:HookScript("OnShow", function()
            ownLabel:SetText((L["%s keeps"]):format(UnitName("player") or "?"))
        end)
        w:AddNote("Leave a character's own box empty to use the amount for everyone.")
        w:AddCheckbox(settings, "deposit", "Put gold above it into the warband bank")
        w:AddCheckbox(settings, "withdraw", "Take missing gold out of the warband bank")
        w:AddCheckbox(settings, "wholeGold", "Move whole gold only",
            "Silver and copper stay in the bags.")
        w:AddCheckbox(settings, "chat", "Say in chat what moved")
        w:AddNote("It happens when you open a bank. Hold Shift while opening it to leave the gold alone that time.")
        w:AddModuleLinks("Works together with", { "goldstock" })
        optionsWindow = w
    end
    optionsWindow:Show()
end

-- ── Registration ────────────────────────────────────────────────────────────

local function Start()
    if running then return end
    running = true
    doneThisVisit = false
    SetEvents(true)
end

local function Stop()
    running = false
    SetEvents(false)
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- The warband bank is the main game's; nothing to do without it.
    if not Supported() then return end
    BindSettings()
    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "warbandgoldsync",
        name     = "Warband Gold Sync",
        version  = "1.0.0",
        author   = "Oxed",
        category = "items",
        client   = "midnight",
        added    = 20261206,
        updated  = 20261206,
        keywords = { "gold", "money", "warband", "bank", "deposit", "withdraw", "alts" },
        desc     = "Each character keeps a set amount of gold; the rest goes to or from the warband bank.",
        icon     = "Interface\\Icons\\INV_Misc_Coin_02",

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, config)
            settings = config
            if type(settings.perChar) ~= "table" then settings.perChar = {} end
            Start()
        end,

        OnDisable = function() Stop() end,
    })
end)
