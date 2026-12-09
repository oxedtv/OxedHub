-- ============================================================================
-- Quality of Life: Call Me Back (part of the Quality of Life module)
-- Alt-tab away while you drink, fly or wait: when the wait is over or
-- something needs you, the game's taskbar icon flashes, and a sound can play.
-- Each reason is its own switch:
--
--   A wait is over:      eating and drinking done, mana full, flight landed,
--                        loading screen done, corpse reached, crafting done,
--                        follow ended, camp buffs ready (Forever).
--   Something needs you: summon or resurrection, ready check, trade, duel,
--                        guild invite, bags full, idle logout warning.
--
-- Settings live in OxedHubDB.modules.qualityoflife (the cb* keys and
-- callBack in DEFAULTS in QualityOfLife.lua). QualityOfLife.lua calls
-- Start / Stop.
--
-- ⚠ Notes for whoever edits this next:
--   * Aura reads come back empty at random in combat (see Bloodlust.lua). Food and
--     drink are only followed out of combat, and "the buff is gone" needs two
--     empty reads half a second apart before it alerts.
--   * Health and mana can be secret: Number() turns a secret into nil, and
--     nil means "cannot tell", which never alerts.
--   * Every trigger takes a fresh baseline at PLAYER_ENTERING_WORLD, so
--     logging in or /reload never alerts.
--   * Blizzard already flashes the icon for whispers, invites, role checks,
--     queue pops and entering combat; those are not repeated here.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local CallBack = {}
OxedHub.QoLCallBack = CallBack

local PREFIX = "|cff00ccffOxedHub:|r "
local settings
local running = false
local events = CreateFrame("Frame")

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- A plain number from fn(...), or nil when it failed or is secret.
local function Number(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    value = Plain(value)
    return type(value) == "number" and value or nil
end

-- true, false, or nil when the answer is secret or the call failed.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok then return nil end
    if issecretvalue and issecretvalue(value) then return nil end
    return value and true or false
end

-- ── The reasons ─────────────────────────────────────────────────────────────
-- key: the setting; why: the chat line; tip: the checkbox's tooltip.

local TRIGGERS = {
    { key = "cbFood",     section = "wait", label = "Eating and drinking done", why = "Eating and drinking done.",
      tip = "When your last Food or Drink buff ends, or sooner when your health and mana are full (when the game lets addons read them)." },
    { key = "cbMana",     section = "wait", label = "Mana full", why = "Mana full.",
      tip = "When your mana fills up out of combat after dropping below 80%, even without drinking." },
    { key = "cbFlight",   section = "wait", label = "Flight landed", why = "Flight landed.",
      tip = "When a flight path lands and you have control again." },
    { key = "cbLoading",  section = "wait", label = "Loading screen done", why = "Loading screen done.",
      tip = "When a loading screen ends: changing continents, entering an instance. Not after /reload." },
    { key = "cbCorpse",   section = "wait", label = "Corpse reached", why = "Corpse reached.",
      tip = "When your ghost reaches your corpse, and again when you can resurrect." },
    { key = "cbCrafting", section = "wait", label = "Crafting done", why = "Crafting done.",
      tip = "When a Create All (or any craft of more than one) finishes or stops early." },
    { key = "cbFollow",   section = "wait", label = "Follow ended", why = "You stopped following.",
      tip = "When you stop following another player: they moved away, mounted or zoned." },
    { key = "cbCamp",     section = "wait", label = "Camp buffs ready", why = "Camp buffs ready.",
      tip = "Forever: when your minute by the campfire is up and Camp Benefits is granted." },
    { key = "cbOffers",   section = "needs", label = "Summon or resurrection", why = "Summon or resurrection offered.",
      tip = "When someone offers to summon or resurrect you, and again when a delayed resurrection can be accepted." },
    { key = "cbReady",    section = "needs", label = "Ready check", why = "Ready check.",
      tip = "When someone else starts a ready check in your group." },
    { key = "cbTrade",    section = "needs", label = "Trade request", why = "Trade request.",
      tip = "When another player opens a trade with you. Not when you started it." },
    { key = "cbDuel",     section = "needs", label = "Duel request", why = "Duel request.",
      tip = "When someone challenges you to a duel." },
    { key = "cbGuild",    section = "needs", label = "Guild invite", why = "Guild invite.",
      tip = "When a guild invites you." },
    { key = "cbBags",     section = "needs", label = "Bags full", why = "Bags full.",
      tip = "When your last free bag slot fills up. Profession bags do not count." },
    { key = "cbIdle",     section = "needs", label = "Idle logout warning", why = "You have been Away for a while: move or type to stay online.",
      tip = "When you have been Away for the minutes set below (the game logs idle characters out after about 30), and when the logout countdown starts while you are Away." },
}
local byKey = {}
for _, t in ipairs(TRIGGERS) do byKey[t.key] = t end

-- ── The alert ───────────────────────────────────────────────────────────────

local GAME_SOUND = (SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12889
local THROTTLE = 3
local lastAlert = -math.huge

local function IsAway()
    return Known(UnitIsAFK, "player") == true
end

local function Flash()
    if not FlashClientIcon or settings.cbFlash == "off" then return end
    if settings.cbFlash == "brief" then
        -- The short flash takes an argument on newer clients; an older one
        -- refuses it and flashes until the player is back.
        if not pcall(FlashClientIcon, true) then pcall(FlashClientIcon) end
    else
        pcall(FlashClientIcon)
    end
end

local function PlayAlertSound()
    local API = OxedHub.ModuleAPI
    if API and API:PlaySound(settings.cbSound) then return end
    local ok, willPlay = pcall(PlaySound, GAME_SOUND, "Master")
    if not (ok and willPlay) then pcall(PlaySound, GAME_SOUND) end
end

-- why: a line for chat other than the trigger's own. force: skip the switch
-- and the throttle (the Test button). Returns true when it alerted.
local function Alert(key, why, force)
    if not force then
        if not (running and settings and settings.callBack and settings[key]) then return false end
        local now = GetTime()
        if now - lastAlert < THROTTLE then return false end
        lastAlert = now
    end
    Flash()
    local mode = settings.cbSoundMode
    if mode == "always" or (mode == "away" and IsAway()) or force then PlayAlertSound() end
    if settings.cbChat or force then
        local text = why or (byKey[key] and byKey[key].why) or "?"
        print(PREFIX .. L["Call Me Back"] .. ": " .. OxedHub.T(text))
    end
    return true
end

-- ── Combat ──────────────────────────────────────────────────────────────────

local inCombat = false

local function InCombatNow()
    if inCombat or InCombatLockdown() then return true end
    return Known(UnitAffectingCombat, "player") ~= false   -- cannot tell: treat as a fight
end

local function IsDead()
    return Known(UnitIsDeadOrGhost, "player") == true
end

-- ── Eating and drinking, mana ───────────────────────────────────────────────
-- The buffs share a few names over many spell IDs, so they are found by name
-- (localized: built on first use). Refreshment and Food & Drink do both.

local FOOD_SPELL, DRINK_SPELL, BOTH_SPELLS = 433, 430, { 167152, 170906 }
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local restNames

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, id)
        if ok then return Plain(name) end
    elseif GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, id)
        if ok then return Plain(name) end
    end
    return nil
end

local function RestNames()
    if restNames then return restNames end
    restNames = {}
    local food, drink = SpellName(FOOD_SPELL), SpellName(DRINK_SPELL)
    if food then restNames[food] = { food = true } end
    if drink then restNames[drink] = { drink = true } end
    for _, id in ipairs(BOTH_SPELLS) do
        local name = SpellName(id)
        if name then restNames[name] = { food = true, drink = true } end
    end
    return restNames
end

local function ReadRest()
    local eatingNow, drinkingNow = false, false
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return false, false end
    for name, kind in pairs(RestNames()) do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
        if ok and aura ~= nil and Plain(aura) then
            eatingNow = eatingNow or kind.food == true
            drinkingNow = drinkingNow or kind.drink == true
        end
    end
    return eatingNow, drinkingNow
end

local eating, drinking = false, false
local restAlerted = false       -- this sit-down has alerted already (or began full)
local restCheck = 0             -- bumps on every change, so a pending check knows it is stale

-- True only when everything being restored reads plain and full.
local function RestoredFull()
    if not (eating or drinking) then return false end
    if drinking then
        local mana, maxMana = Number(UnitPower, "player", MANA), Number(UnitPowerMax, "player", MANA)
        if not (mana and maxMana) or maxMana <= 0 or mana < maxMana then return false end
    end
    if eating then
        local hp, maxHp = Number(UnitHealth, "player"), Number(UnitHealthMax, "player")
        if not (hp and maxHp) or maxHp <= 0 or hp < maxHp then return false end
    end
    return true
end

local function UpdateRest()
    if InCombatNow() then
        eating, drinking = false, false     -- a fight ends the sit-down; the game flashes for combat itself
        return
    end
    local was = eating or drinking
    local e, d = ReadRest()
    if e or d then
        eating, drinking = e, d
        if not was then restAlerted = RestoredFull() end   -- sat down full: you are at the keyboard
        return
    end
    if not was then return end
    -- The buff looks gone: read again twice, half a second apart, before
    -- believing it (a new food swaps the buff; a hit can end it a moment
    -- before combat is reported).
    restCheck = restCheck + 1
    local mine = restCheck
    local misses = 0
    local function Check()
        if mine ~= restCheck or not running then return end
        local e2, d2 = ReadRest()
        if e2 or d2 then eating, drinking = e2, d2 return end
        misses = misses + 1
        if misses < 2 then C_Timer.After(0.5, Check) return end
        local alerted = restAlerted
        eating, drinking, restAlerted = false, false, false
        if not alerted and not InCombatNow() and not IsDead() then Alert("cbFood") end
    end
    C_Timer.After(0.5, Check)
end

local function CheckRestFull()
    if (eating or drinking) and not restAlerted and not inCombat and RestoredFull() then
        restAlerted = true
        Alert("cbFood")
    end
end

local manaWasLow = false
local function CheckManaFull()
    if inCombat then return end
    local mana, maxMana = Number(UnitPower, "player", MANA), Number(UnitPowerMax, "player", MANA)
    if not (mana and maxMana) or maxMana <= 0 then return end
    if mana < maxMana * 0.8 then
        manaWasLow = true
    elseif mana >= maxMana and manaWasLow then
        manaWasLow = false
        if not IsDead() then Alert("cbMana") end
    end
end

-- ── Flight ──────────────────────────────────────────────────────────────────

local onTaxi = false

local function OnTaxiNow()
    return Known(UnitOnTaxi, "player") == true
end

-- ── Corpse, summon, resurrection ────────────────────────────────────────────

local corpseAlerted, corpseInRange = false, false
local corpseTimer

local function ResetDeath()
    corpseAlerted, corpseInRange = false, false
    if corpseTimer then corpseTimer:Cancel() end
    corpseTimer = nil
end

local function RecoveryDelay()
    return Number(GetCorpseRecoveryDelay) or 0
end

local function IsHardcore()
    return C_GameRules and C_GameRules.IsHardcoreActive and Known(C_GameRules.IsHardcoreActive) == true
end

local function OnCorpseInRange()
    if IsHardcore() then return end
    corpseInRange = true
    if not corpseAlerted then
        corpseAlerted = true
        Alert("cbCorpse")
    end
    -- The Resurrect button stays locked until the recovery delay is over.
    local delay = RecoveryDelay()
    if delay > 0 and not corpseTimer then
        corpseTimer = C_Timer.NewTimer(delay + 0.5, function()
            corpseTimer = nil
            if corpseInRange and Known(UnitIsGhost, "player") == true then
                lastAlert = -math.huge
                Alert("cbCorpse", "You can resurrect now.")
            end
        end)
    end
end

local function OnResurrectRequest()
    if IsHardcore() then return end
    Alert("cbOffers", "Resurrection offered.")
    local delay = RecoveryDelay()
    if delay > 3 then
        C_Timer.After(delay + 0.5, function()
            -- Still dead and the offer still standing.
            local offered = true
            if ResurrectGetOfferer then
                local ok, who = pcall(ResurrectGetOfferer)
                offered = ok and who ~= nil
            end
            if offered and IsDead() then
                lastAlert = -math.huge
                Alert("cbOffers", "You can accept the resurrection now.")
            end
        end)
    end
end

-- ── Trade ───────────────────────────────────────────────────────────────────
-- A trade the player starts opens the same window: InitiateTrade is the unit
-- menu's Trade, DropItemOnUnit an item dragged onto a player, BeginTrade the
-- Yes on "Trade with...?". Those are skipped.

local selfTradeUntil = 0
local tradeHooked = false
local function HookTrade()
    if tradeHooked then return end
    tradeHooked = true
    for _, name in ipairs({ "InitiateTrade", "DropItemOnUnit", "BeginTrade" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function() selfTradeUntil = GetTime() + 5 end)
        end
    end
end

-- ── Camp buffs (Forever) ────────────────────────────────────────────────────
-- Sit by a campfire: Welcoming Campfire counts down a minute, then Camp
-- Benefits is granted or refreshed.

local CAMP_BENEFITS = 1229741
local WELCOMING_CAMPFIRE = { 1229739, 1289723 }
local campPresent, campExpires = false, 0
local welcomingSeenAt = -math.huge
local campAvailable

local function CampAvailable()
    if campAvailable == nil then campAvailable = SpellName(CAMP_BENEFITS) ~= nil end
    return campAvailable
end

local function PlayerAura(spellID)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return nil end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
    if not ok or type(Plain(aura)) ~= "table" then return nil end
    return aura
end

local function CampState()
    local aura = PlayerAura(CAMP_BENEFITS)
    if not aura then return false, 0 end
    local expires = Plain(aura.expirationTime)
    return true, type(expires) == "number" and expires or 0
end

local function UpdateCamp()
    if inCombat or not CampAvailable() then return end
    for _, id in ipairs(WELCOMING_CAMPFIRE) do
        if PlayerAura(id) then welcomingSeenAt = GetTime() end
    end
    local present, expires = CampState()
    local granted = present and (not campPresent or expires > campExpires + 60)
    if granted and GetTime() - welcomingSeenAt < 120 then Alert("cbCamp") end
    campPresent, campExpires = present, expires
end

-- ── Bags ────────────────────────────────────────────────────────────────────

local BAGS_COOLDOWN = 60
local lastFree, lastBagsAlert = nil, -math.huge

local function FreeSlots()
    if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local ok, slots, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
        if ok and type(slots) == "number" and (family == nil or family == 0) then free = free + slots end
    end
    return free
end

local function OnBags()
    local free = FreeSlots()
    if not free then return end
    if free == 0 and lastFree and lastFree > 0 and GetTime() - lastBagsAlert > BAGS_COOLDOWN then
        if Alert("cbBags") then lastBagsAlert = GetTime() end
    end
    lastFree = free
end

-- ── Crafting ────────────────────────────────────────────────────────────────

local function CraftsLeft()
    if C_TradeSkillUI and C_TradeSkillUI.GetRemainingRecasts then
        return Number(C_TradeSkillUI.GetRemainingRecasts) or 0
    elseif GetTradeskillRepeatCount then
        local count = Number(GetTradeskillRepeatCount)
        return count and count - 1 or 0
    end
    return 0
end

local craftRun = false   -- a craft of more than one is going
local castStarts = 0     -- a pending "done" is dropped when the next craft starts

local function IsCasting()
    if not UnitCastingInfo then return false end
    local ok, name = pcall(UnitCastingInfo, "player")
    return ok and name ~= nil
end

local function CraftMaybeDone(stopped)
    if not craftRun then return end
    local before = castStarts
    C_Timer.After(1.5, function()
        if craftRun and castStarts == before and not IsCasting() and (stopped or CraftsLeft() <= 0) then
            craftRun = false
            Alert("cbCrafting")
        end
    end)
end

-- ── Idle logout warning ─────────────────────────────────────────────────────
-- The game marks you Away after 5 idle minutes and logs you out after about
-- 30; nothing says the real time left. Warn cbIdleMinutes after Away began.

local awayTimer, awayStartedAt
local awaySeen = false

local function StopAwayTimer()
    if awayTimer then awayTimer:Cancel() end
    awayTimer = nil
end

local function ScheduleAwayWarning()
    StopAwayTimer()
    if not awayStartedAt then return end
    local minutes = tonumber(settings.cbIdleMinutes) or 20
    local left = math.max(1, awayStartedAt + minutes * 60 - GetTime())
    awayTimer = C_Timer.NewTimer(left, function()
        awayTimer = nil
        if IsAway() then
            lastAlert = -math.huge
            Alert("cbIdle", (L["You have been Away for %d minutes: move or type to stay online."]):format(minutes))
        end
    end)
end

local function UpdateAway()
    local away = IsAway()
    if away and not awaySeen then
        awayStartedAt = GetTime()
        ScheduleAwayWarning()
    elseif not away and awaySeen then
        awayStartedAt = nil
        StopAwayTimer()
    end
    awaySeen = away
end

-- ── Baselines ───────────────────────────────────────────────────────────────

local function Baseline()
    inCombat = InCombatLockdown() and true or false
    eating, drinking = ReadRest()
    restAlerted = true          -- a sit-down already going doesn't alert
    restCheck = restCheck + 1
    manaWasLow = false
    onTaxi = OnTaxiNow()
    campPresent, campExpires = CampState()
    lastFree = FreeSlots()
    craftRun = false
    if not IsDead() then ResetDeath() end
    UpdateAway()
end

-- ── Events ──────────────────────────────────────────────────────────────────

local HANDLERS = {
    PLAYER_REGEN_DISABLED = function() inCombat = true end,
    PLAYER_REGEN_ENABLED  = function() inCombat = false end,
    UNIT_AURA = function(unit)
        if unit ~= "player" then return end
        UpdateRest()
        UpdateCamp()
    end,
    UNIT_POWER_FREQUENT = function(unit, token)
        if unit ~= "player" or token ~= "MANA" then return end
        CheckRestFull()
        CheckManaFull()
    end,
    UNIT_HEALTH = function(unit)
        if unit == "player" then CheckRestFull() end
    end,
    PLAYER_CONTROL_LOST = function()
        if OnTaxiNow() then onTaxi = true end
        -- The taxi flag can arrive a moment later.
        C_Timer.After(1, function() if OnTaxiNow() then onTaxi = true end end)
    end,
    PLAYER_CONTROL_GAINED = function()
        if onTaxi then
            onTaxi = false
            Alert("cbFlight")
        end
    end,
    CORPSE_IN_RANGE     = OnCorpseInRange,
    CORPSE_OUT_OF_RANGE = function() corpseInRange = false end,
    PLAYER_DEAD         = ResetDeath,
    PLAYER_ALIVE        = ResetDeath,
    PLAYER_UNGHOST      = ResetDeath,
    CONFIRM_SUMMON      = function() Alert("cbOffers", "Summon offered.") end,
    RESURRECT_REQUEST   = OnResurrectRequest,
    TRADE_REQUEST       = function() Alert("cbTrade") end,
    TRADE_SHOW          = function()
        if GetTime() > selfTradeUntil then Alert("cbTrade") end
    end,
    DUEL_REQUESTED              = function() Alert("cbDuel") end,
    DUEL_TO_THE_DEATH_REQUESTED = function() Alert("cbDuel") end,
    GUILD_INVITE_REQUEST        = function() Alert("cbGuild") end,
    READY_CHECK = function(initiator)
        initiator = Plain(initiator)
        if type(initiator) == "string" then
            local me = Plain(UnitName("player"))
            if me and (initiator == me or initiator:match("^([^%-]+)") == me) then return end
        end
        Alert("cbReady")
    end,
    AUTOFOLLOW_END = function() Alert("cbFollow") end,
    PLAYER_ENTERING_WORLD = function(isLogin, isReload)
        Baseline()
        if not isLogin and not isReload then Alert("cbLoading") end
    end,
    BAG_UPDATE_DELAYED = OnBags,
    UNIT_SPELLCAST_START = function(unit)
        if unit ~= "player" then return end
        castStarts = castStarts + 1
        if CraftsLeft() > 0 then craftRun = true end
    end,
    UNIT_SPELLCAST_SUCCEEDED = function(unit)
        if unit == "player" and CraftsLeft() <= 0 then CraftMaybeDone(false) end
    end,
    UNIT_SPELLCAST_INTERRUPTED = function(unit)
        if unit == "player" then CraftMaybeDone(true) end
    end,
    UNIT_SPELLCAST_FAILED = function(unit)
        if unit == "player" then CraftMaybeDone(true) end
    end,
    PLAYER_FLAGS_CHANGED = function(unit)
        if unit == "player" then UpdateAway() end
    end,
    -- The logout countdown; only while Away (a logout you start yourself is you).
    PLAYER_CAMPING = function()
        if IsAway() then
            lastAlert = -math.huge
            Alert("cbIdle", "Logout countdown started while you are Away.")
        end
    end,
}

-- Events that only matter for the player; registered as unit events.
local UNIT_EVENTS = {
    UNIT_AURA = true, UNIT_POWER_FREQUENT = true, UNIT_HEALTH = true,
    UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_SUCCEEDED = true,
    UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_FAILED = true,
}

events:SetScript("OnEvent", function(_, event, ...)
    if not running then return end
    local fn = HANDLERS[event]
    if fn then fn(...) end
end)

-- ── Start and stop ──────────────────────────────────────────────────────────

local function StopAll()
    events:UnregisterAllEvents()
    StopAwayTimer()
    ResetDeath()
    restCheck = restCheck + 1
end

function CallBack:Apply()
    if not (running and settings and settings.callBack) then
        StopAll()
        return
    end
    HookTrade()
    for event in pairs(HANDLERS) do
        if UNIT_EVENTS[event] then
            pcall(events.RegisterUnitEvent, events, event, "player")
        else
            pcall(events.RegisterEvent, events, event)   -- not every client has every event
        end
    end
    Baseline()
end

function CallBack:Start(config)
    settings = config
    running = true
    self:Apply()
end

function CallBack:Stop()
    running = false
    StopAll()
end

-- The Test button: the same alert, five seconds later, so there is time to
-- alt-tab away and see it.
local testTimer
function CallBack:Test()
    if not settings then return end
    if testTimer then testTimer:Cancel() end
    print(PREFIX .. L["Call Me Back: switch to another window now. The alert comes in 5 seconds."])
    testTimer = C_Timer.NewTimer(5, function()
        testTimer = nil
        Alert("cbTest", "This is what an alert looks like.", true)
    end)
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Call Me Back tab of Quality of Life's window.

local FLASH_CHOICES = {
    { value = "until", text = "Until you come back" },
    { value = "brief", text = "A few flashes" },
    { value = "off",   text = "Off" },
}
local SOUND_CHOICES = {
    { value = "off",    text = "Off" },
    { value = "away",   text = "Only while Away" },
    { value = "always", text = "Always" },
}

function CallBack:Build(left, right, config)
    settings = settings or config
    local function Changed() CallBack:Apply() end

    left:Heading("Call Me Back")
    left:AddCheckbox(settings, "callBack", "Flash the game's taskbar icon when you are needed",
        "Alt-tab away while you drink, fly or wait: the icon flashes when it is time to come back.", Changed)
    left:AddChoice(settings, "cbFlash", "How the icon flashes", FLASH_CHOICES)
    left:AddChoice(settings, "cbSoundMode", "Sound", SOUND_CHOICES)
    left:AddSoundPicker(settings, "cbSound", "Sound to play", "Alarm clock")
    left:AddCheckbox(settings, "cbChat", "Say in chat why it called you")

    local test = CreateFrame("Button", nil, left, "UIPanelButtonTemplate")
    test:SetSize(150, 22)
    test:SetPoint("TOPLEFT", left, "TOPLEFT", 22, left.cursorY - 6)
    test:SetText(L["Test"])
    test:SetScript("OnClick", function() CallBack:Test() end)
    if OxedHub.UI and OxedHub.UI.ApplyRedButtonStyle then OxedHub.UI:ApplyRedButtonStyle(test) end
    left.cursorY = left.cursorY - 34
    left:AddNote("The game already flashes for whispers, invites, queues and combat by itself.")

    left:Heading("When a wait is over")
    for _, t in ipairs(TRIGGERS) do
        if t.section == "wait" and (t.key ~= "cbCamp" or CampAvailable()) then
            left:AddCheckbox(settings, t.key, t.label, t.tip)
        end
    end

    right:Heading("When something needs you")
    for _, t in ipairs(TRIGGERS) do
        if t.section == "needs" then
            right:AddCheckbox(settings, t.key, t.label, t.tip)
        end
    end
    right:AddSlider(settings, "cbIdleMinutes", "Idle warning after Away for", 10, 25, 1, "%s: %d min",
        function() if awayTimer then ScheduleAwayWarning() end end)
    right:AddModuleLinks("Related modules", { "flighttimer" })
    right:AddNote("Flight Timer shows how long a flight has left.")
end

function CallBack:ShowOptions()
    if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("callback") end
end
