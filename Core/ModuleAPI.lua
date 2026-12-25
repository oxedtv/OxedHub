local addonName, OxedHub = ...
local print = OxedHub.Print or print
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile
local L = OxedHub.L

local ModuleAPI = {
    modules = {}
}
OxedHub.ModuleAPI = ModuleAPI

-- ── Categories ─────────────────────────────────────────────────────────────
-- The tabs across the top of the Modules page, in display order. "all" is not
-- a category a module can declare; it is the view of every one of them.
--
-- A module names its category in one of two places: its .toc, as
--   ## X-OxedHub-Category: combat
-- or the table it passes to ModuleAPI:Register, as category = "combat".
-- Anything missing or misspelled lands in General rather than vanishing.
ModuleAPI.CATEGORIES = {
    { key = "all",       label = "All" },
    -- Not a category a module can belong to: the player's own starred ones,
    -- shown second so they are one click from opening the page.
    { key = "favorites", label = "Favorites" },
    { key = "combat",    label = "Combat" },
    { key = "groups",    label = "Dungeons & PvP" },
    { key = "quests",    label = "Quests & Travel" },
    { key = "items",     label = "Bags & Mail" },
    { key = "character", label = "Character & UI" },
    { key = "chat",      label = "Chat" },
}
OxedHub:RegisterLocalizedTable(ModuleAPI.CATEGORIES, "label")

-- The categories before they were merged into fewer tabs. A module written
-- against an old key, or a saved tab, still lands in the right place.
local OLD_CATEGORY = {
    general   = "quests",
    pvp       = "groups",
    inventory = "items",
    interface = "character",
    tools     = "quests",
}

local VALID_CATEGORY = {}
for _, category in ipairs(ModuleAPI.CATEGORIES) do
    if category.key ~= "all" and category.key ~= "favorites" then
        VALID_CATEGORY[category.key] = true
    end
end

-- ── Favourites ──────────────────────────────────────────────────────────────
-- Starred on the card, kept account-wide by module id: a favourite is a habit of
-- the player's, not a setting of one character. The table is made the first
-- time a star is clicked, never earlier.

local function FavoriteKey(mod)
    return tostring(mod and mod.id or ""):lower()
end

function ModuleAPI:IsFavorite(mod)
    local store = OxedHubDB and OxedHubDB.globalSettings and OxedHubDB.globalSettings.moduleFavorites
    return type(store) == "table" and store[FavoriteKey(mod)] == true
end

function ModuleAPI:ToggleFavorite(mod)
    if type(OxedHubDB) ~= "table" or not mod then return end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    local store = OxedHubDB.globalSettings.moduleFavorites
    if type(store) ~= "table" then
        store = {}
        OxedHubDB.globalSettings.moduleFavorites = store
    end
    local key = FavoriteKey(mod)
    store[key] = (not store[key]) or nil
    self:RefreshModulesTab()
end

-- Modules published before categories existed, filed where they belong so they
-- do not all pile into General until their authors catch up.
local KNOWN_CATEGORY = {
    kickbar = "combat",
}
local DEFAULT_CATEGORY = "quests"

local function NormalizeCategory(value, moduleId)
    local key = type(value) == "string" and value:lower():gsub("%s", "") or nil
    if key and VALID_CATEGORY[key] then return key end
    if key and OLD_CATEGORY[key] then return OLD_CATEGORY[key] end
    local known = moduleId and KNOWN_CATEGORY[tostring(moduleId):lower()]
    return known or DEFAULT_CATEGORY
end

-- The tab a module is filed under, for anything outside the Modules page that
-- groups them the same way (the setup wizard does).
function ModuleAPI:CategoryOf(mod)
    return NormalizeCategory(mod and mod.category, mod and mod.id)
end

-- ── The player's pick of modules ────────────────────────────────────────────
-- The setup wizard lets a player pick the modules they want at all. Once a
-- pick exists (OxedHubDB.globalSettings.pickedModules, by lower-case id) the
-- Modules page lists only those; the rest are switched off and out of sight
-- until the player adds them with the page's "Add modules" button, which
-- opens the wizard's list again. No pick, which is every player who skipped
-- or never ran the wizard, means the page shows everything as it always did.
-- Addons the page only found on disk are not part of this and always show.

-- ── Held off with the Modules section ──────────────────────────────────────
-- With Modules left out in the setup wizard no module may do anything this
-- session. Not starting OnEnable is not enough on its own: some modules check
-- settings.enabled from hooks they set at login, and would act on it. So each
-- module the player has on is marked off for the session (config.enabled =
-- false) and remembered here; at logout the mark is put back, so the saved
-- choice is untouched and the modules return when the section does.
-- IsModuleEnabled answers the player's choice, held or not.
local heldOff = {}

local heldFrame = CreateFrame("Frame")
heldFrame:RegisterEvent("PLAYER_LOGOUT")
heldFrame:SetScript("OnEvent", function()
    local saved = type(OxedHubDB) == "table" and OxedHubDB.modules
    if type(saved) ~= "table" then return end
    for id in pairs(heldOff) do
        local config = saved[id]
        if type(config) == "table" and config.enabled == false then
            config.enabled = true
        end
    end
end)

local function ModulesSectionActive()
    return not OxedHub.Sections or OxedHub.Sections:IsActive("Modules")
end

local function PickStore()
    local gs = type(OxedHubDB) == "table" and OxedHubDB.globalSettings
    local store = type(gs) == "table" and gs.pickedModules
    return type(store) == "table" and store or nil
end

function ModuleAPI:HasModulePicks()
    return PickStore() ~= nil
end

function ModuleAPI:IsModulePicked(id)
    local store = PickStore()
    if not store then return true end
    return store[tostring(id or ""):lower()] == true
end

-- picks: module id -> boolean. Nil forgets the pick, so every module shows.
function ModuleAPI:SetModulePicks(picks)
    if type(OxedHubDB) ~= "table" then return end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    if type(picks) ~= "table" then
        OxedHubDB.globalSettings.pickedModules = nil
        return
    end
    local store = {}
    for id, on in pairs(picks) do
        if on then store[tostring(id):lower()] = true end
    end
    OxedHubDB.globalSettings.pickedModules = store
end

-- ── Registry ───────────────────────────────────────────────────────────────

local registerCount = 0

-- Modules built on things only the main game has (Mythic+, world quests, the
-- encounter timeline, gems). On any other client they do not register at all:
-- no card, no OnEnable, and the saved settings are left alone.
local MAINLINE_ONLY = {
    mythiclooter = true, mythicjourney = true, bonusrollguard = true,
    bosstimers = true, bossalerts = true, bosstrack = true, bosshealth = true,
    trashtimers = true, goldwq = true, wqachievements = true, preyhunt = true,
    currencytransfer = true, pvpprogress = true, missinggems = true,
    contextlinks = true, instancedifficulty = true, mythictimer = true,
    titlemanager = true, questfocus = true,
}

-- The other way round: built for WoW Forever (its group finder, hunter pet
-- happiness, trainers, its quests). Each of these also stops itself on the
-- main game before registering; listing them here is what labels the card.
local FOREVER_ONLY = {
    groupfinder = true, hunterpets = true, levelingfinds = true,
    trainingreminder = true, dungeonguide = true,
}

-- Which client a module is for: "midnight", "forever" or "both". A module can
-- say so itself with client = "midnight" / "forever" in its Register table.
function ModuleAPI:GetClient(mod)
    if type(mod) ~= "table" then mod = self.modules[mod] or { id = mod } end
    local c = mod.client
    if c == "midnight" or c == "forever" or c == "both" then return c end
    if MAINLINE_ONLY[mod.id] then return "midnight" end
    if FOREVER_ONLY[mod.id] then return "forever" end
    return "both"
end

-- Tag text and colour for each client, shared by the card and its tooltip.
-- Colours match the Forever / Retail tags in What's New.
ModuleAPI.CLIENT_TAGS = {
    midnight = { text = "MIDNIGHT", r = 0.85, g = 0.5,  b = 0.1 },
    forever  = { text = "FOREVER",  r = 0.15, g = 0.55, b = 0.75 },
    both     = { text = "MIDNIGHT + FOREVER", r = 0.3, g = 0.3, b = 0.3 },
}

function ModuleAPI:Register(moduleInfo)
    if not moduleInfo or not moduleInfo.id then return end
    if MAINLINE_ONLY[moduleInfo.id] and not OxedHub.IsMainline then return end
    if FOREVER_ONLY[moduleInfo.id] and OxedHub.IsMainline then return end

    -- Once every module has registered (they do at login), the per-module
    -- minimap icons are laid out (RefreshModuleIcons).
    if not self.iconsQueued then
        self.iconsQueued = true
        C_Timer.After(5, function() pcall(self.RefreshModuleIcons, self) end)
    end

    -- The order they arrive in is the order of the TOC, so the newest module
    -- is the one registered last. That is what "Newest first" sorts by.
    -- Modules declaring an explicit 'updated' timestamp receive priority.
    registerCount = registerCount + 1
    local updateBoost = (tonumber(moduleInfo.updated) or 0) * 1000
    moduleInfo._order = updateBoost + registerCount

    self.modules[moduleInfo.id] = moduleInfo

    -- Ensure saved vars exist for this module
    if not OxedHubDB.modules then
        OxedHubDB.modules = {}
    end

    -- Defaults are copied in key by key, never stored as the table itself.
    -- Storing the module's own DEFAULTS table meant every setting the player
    -- changed was written into the defaults, and a key added in a later version
    -- never reached anyone who already had a saved table.
    local config = OxedHubDB.modules[moduleInfo.id]
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules[moduleInfo.id] = config
    end
    for key, value in pairs(moduleInfo.defaults or {}) do
        if config[key] == nil then config[key] = value end
    end

    -- ⚠ Modules are off until the player switches them on. They used to start
    -- on, and players found things selling, depositing and typing for them that
    -- they had never asked for. Every built-in module's DEFAULTS now says
    -- enabled = false, which covers new installs.
    --
    -- A saved table from before the change still says enabled = true, and
    -- nothing records whether the player chose that or simply never touched the
    -- card. So once per module, a table the player has not switched through
    -- SetModuleEnabled since (playerSet) is turned off, and the names are
    -- announced at login so nobody is left wondering where a module went.
    -- defaultOffSeen makes it happen exactly once: a module the player turns
    -- back on afterwards stays on.
    if not config.defaultOffSeen then
        config.defaultOffSeen = true
        if not config.playerSet and config.enabled ~= false then
            config.enabled = false
            self:NoteTurnedOff(moduleInfo.name or moduleInfo.id)
        end
    end

    -- Create API object for the module
    local api = {
        sounds = OxedHub.Sounds,
        animations = OxedHub.Animations,
    }

    -- Kept so the Modules page can switch it on and off later, and so the page
    -- can tell a module running inside OxedHub from an addon it only found.
    moduleInfo._registered = true
    moduleInfo._api = api

    -- Modules left out in the setup wizard (CoreSections.lua): every module
    -- still registers, so its settings and its card are intact, but none is
    -- started. Each one's own on/off is left exactly as the player set it.
    local sectionOn = ModulesSectionActive()
    if not sectionOn and config.enabled ~= false then
        heldOff[moduleInfo.id] = true
        config.enabled = false
    end

    if sectionOn and config.enabled ~= false and moduleInfo.OnEnable then
        -- Run safe
        local ok, err = pcall(moduleInfo.OnEnable, moduleInfo, config, api)
        if not ok then
            print("|cffff0000OxedHub Module Error (" .. moduleInfo.name .. "):|r " .. tostring(err))
        end
    end
end

-- Collects the modules the switch-off in Register turned off during this login
-- and names them in one chat line once every module has registered, instead
-- of one line per module scattered through the login messages.
local turnedOff = {}
function ModuleAPI:NoteTurnedOff(name)
    turnedOff[#turnedOff + 1] = name
    if #turnedOff > 1 then return end
    C_Timer.After(6, function()
        print(L["|cff00ff00OxedHub:|r modules are now |cffffd100off until you switch them on|r. "]
            .. L["Turned off: "] .. table.concat(turnedOff, ", ")
            .. L[". Open |cffffd100/ohub|r > Modules to turn back on the ones you use."])
    end)
end

function ModuleAPI:GetModule(id)
    return self.modules[id]
end

-- Whether a registered module is switched on. A module that has never been
-- touched counts as on, which is what Register assumes as well.
function ModuleAPI:IsModuleEnabled(id)
    if MAINLINE_ONLY[id] and not OxedHub.IsMainline then return false end
    if heldOff[id] then return true end
    local config = OxedHubDB and OxedHubDB.modules and OxedHubDB.modules[id]
    return not config or config.enabled ~= false
end

-- Switch a registered module on or off, now, without a reload.
--
-- Goes through the module's own OnEnable / OnDisable, so whatever it runs --
-- an update loop, an event watcher, a frame on screen -- is started or taken
-- down by the code that knows about it. One route for the card's tick box and
-- for anything else that wants to do the same, such as a slash command.
function ModuleAPI:SetModuleEnabled(id, on)
    local mod = self.modules[id]
    if not mod then return end

    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules[id]
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules[id] = config
    end
    heldOff[id] = nil
    config.enabled = on and true or false
    -- The player's own choice, which the one-time switch-off in Register leaves
    -- alone.
    config.playerSet = true
    config.defaultOffSeen = true

    local handler = on and mod.OnEnable or mod.OnDisable
    -- With the Modules section left out nothing may start; the tick is held
    -- (see heldOff) and saved at logout, so the module comes on when the
    -- section does.
    if on and not ModulesSectionActive() then
        handler = nil
        config.enabled = false
        heldOff[id] = true
    end
    if handler then
        local ok, err = pcall(handler, mod, config, mod._api)
        if not ok then
            print("|cffff0000OxedHub Module Error (" .. tostring(mod.name or id) .. "):|r " .. tostring(err))
        end
    end

    if self.RefreshModuleIcons then pcall(self.RefreshModuleIcons, self) end
    if not self.switchingAll then self:RefreshModulesTab() end
end

-- Whether any registered module is switched on. The dashboard's one switch
-- for all of them reads this.
function ModuleAPI:AnyModuleEnabled()
    for id in pairs(self.modules) do
        if self:IsModuleEnabled(id) then return true end
    end
    return false
end

-- One switch for every module. Off remembers which were on, account-wide like
-- the module settings themselves, and on brings back exactly those: a player
-- who picked eight modules gets their eight back, not all fifty.
-- Refused in combat: some modules show or hide secure buttons, which the game
-- does not allow then. Returns false when it did nothing.
function ModuleAPI:SetAllModulesEnabled(on)
    if InCombatLockdown() then return false end
    OxedHubDB.modules = OxedHubDB.modules or {}
    self.switchingAll = true
    if on then
        local saved = OxedHubDB.modulesSwitchedOff
        if type(saved) == "table" then
            for _, id in ipairs(saved) do
                if self.modules[id] then self:SetModuleEnabled(id, true) end
            end
        end
        OxedHubDB.modulesSwitchedOff = nil
    else
        local saved = {}
        for id in pairs(self.modules) do
            if self:IsModuleEnabled(id) then
                saved[#saved + 1] = id
                self:SetModuleEnabled(id, false)
            end
        end
        if #saved > 0 then OxedHubDB.modulesSwitchedOff = saved end
    end
    self.switchingAll = nil
    self:RefreshModulesTab()
    return true
end

-- A module's own minimap icon, through LibDBIcon (shipped in Lib\).
--   opts = { key, label, icon, config, onClick(mouseButton), hint }
-- config.minimap (position) is created here, after binding -- never put it in
-- DEFAULTS. config.minimapButton == false is the player's "no icon".
-- Returns a handle: handle:Apply(on) shows the icon only while `on` (the
-- module is running) and the player wants it. Call it from OnEnable and
-- OnDisable, and from the options checkbox. Nil when the library is missing.
function ModuleAPI:MinimapButton(opts)
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBIcon and opts and opts.config) then return nil end
    if type(opts.config.minimap) ~= "table" then opts.config.minimap = {} end

    local name = "OxedHub_" .. opts.key
    -- Remembered so RefreshModuleIcons gives this module no second icon.
    self.ownIcons = self.ownIcons or {}
    self.ownIcons[tostring(opts.key):lower()] = true
    local obj = LDB:GetDataObjectByName(name) or LDB:NewDataObject(name, {
        type = "launcher",
        label = opts.label,
        icon = opts.icon,
        OnClick = function(_, mouse) if opts.onClick then opts.onClick(mouse) end end,
        OnTooltipShow = function(tt)
            tt:AddLine("Oxed " .. opts.label)
            if opts.hint then tt:AddLine(opts.hint, 1, 1, 1) end
            tt:AddLine(L["Drag to move it round the minimap."], 0.6, 0.6, 0.6)
        end,
    })
    if not DBIcon:IsRegistered(name) then
        -- Hidden until Apply says otherwise: nothing shows before OnEnable.
        opts.config.minimap.hide = true
        DBIcon:Register(name, obj, opts.config.minimap)
    end

    local handle = {}
    function handle:Apply(on)
        if on and opts.config.minimapButton ~= false then
            DBIcon:Show(name)
        else
            DBIcon:Hide(name)
        end
    end
    return handle
end

-- "Minimap button for every module" (Modules page). A module with an icon of
-- its own keeps that one; every other switched-on module with options gets a
-- plain icon that opens them. Named OxedHub_auto_<id>, so Minimap Buttons'
-- "Only OxedHub's own icons" gathers them. Positions live in the module's
-- saved table as autoMinimap, made here, never in DEFAULTS.
function ModuleAPI:RefreshModuleIcons()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBIcon and OxedHubDB) then return end
    local g = OxedHubDB.globalSettings
    local on = g and g.moduleMinimapIcons == true
    self.ownIcons = self.ownIcons or {}
    -- Icons modules made through LibDataBroker by hand (GoldWQ), any case.
    local made = {}
    if LDB.DataObjectIterator then
        for objName in LDB:DataObjectIterator() do
            local key = type(objName) == "string" and objName:match("^OxedHub_(.+)$")
            if key and not key:find("^auto_") then made[key:lower()] = true end
        end
    end

    for id, mod in pairs(self.modules) do
        local lower = tostring(id):lower()
        local own = self.ownIcons[lower] or made[lower]
        local name = "OxedHub_auto_" .. lower
        -- No icon for a module while the Modules section is left out.
        local wanted = on and not own and mod.OnOptionsShow and self:IsModuleEnabled(id)
            and ModulesSectionActive()
        if wanted and not DBIcon:IsRegistered(name) then
            local config = OxedHubDB.modules and OxedHubDB.modules[id]
            if type(config) == "table" then
                if type(config.autoMinimap) ~= "table" then config.autoMinimap = {} end
                local obj = LDB:GetDataObjectByName(name) or LDB:NewDataObject(name, {
                    type = "launcher",
                    label = mod.name or id,
                    icon = mod.icon or "Interface\\Icons\\inv_misc_questionmark",
                    OnClick = function() if mod.OnOptionsShow then mod.OnOptionsShow(mod) end end,
                    OnTooltipShow = function(tt)
                        tt:AddLine("Oxed " .. OxedHub.T(mod.name or id))
                        tt:AddLine(L["Click: options"], 1, 1, 1)
                        tt:AddLine(L["Drag to move it round the minimap."], 0.6, 0.6, 0.6)
                    end,
                })
                config.autoMinimap.hide = false
                DBIcon:Register(name, obj, config.autoMinimap)
            end
        end
        if DBIcon:IsRegistered(name) then
            if wanted then DBIcon:Show(name) else DBIcon:Hide(name) end
        end
    end
end

function ModuleAPI:GetAllModules()
    return self.modules
end

-- ── UI Implementation ───────────────────────────────────────────────────────

-- ── Options windows ────────────────────────────────────────────────────────
-- One small settings window, built the same way for every module.
--
-- KickBar grew its own by hand, and sixty modules each doing that would be
-- sixty slightly different windows. This gives a module a titled, draggable
-- frame and a way to add tick boxes bound straight to its saved settings.
--
-- DIALOG at level 200: above the OxedHub window, whose sidebar sits at 150,
-- and below the sound and animation pickers at 220, so a picker opened from
-- one of these is never hidden behind it.
-- Every options window, so a new one never opens on top of another.
local optionWindows = {}
local lastShownWindow
-- Set by a module link: the window being replaced, whose place the next
-- window takes.
local replacing

-- Puts a window that is opening beside the one already open (right of it,
-- or left when there is no room), or in the place of the one it replaces.
local function PlaceWindow(f)
    if replacing then
        local old = replacing
        replacing = nil
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", old:GetLeft() or 0, old:GetTop() or 0)
        return
    end
    -- Only a window that is really on screen with a place of its own counts.
    local other, left, right, top
    for _, w in ipairs(optionWindows) do
        if w ~= f and w:IsVisible() then
            local l, r, t = w:GetLeft(), w:GetRight(), w:GetTop()
            if l and r and t and (not other or w == lastShownWindow) then
                other, left, right, top = w, l, r, t
            end
        end
    end
    if not other then
        if f:GetNumPoints() == 0 then f:SetPoint("CENTER") end
        return
    end
    -- The other window's place is read before this one lets go of its own,
    -- and this one is pinned to the screen, never to the other window: a
    -- window placed against this one earlier would lose its place (GetRight
    -- nil, an error) the moment this one cleared its points.
    local width = f:GetWidth()
    local roomRight = UIParent:GetWidth() - right - 8
    local roomLeft = left - 8
    f:ClearAllPoints()
    if roomRight >= width or roomRight >= roomLeft then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right + 8, top)
    else
        f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - 8, top)
    end
end

function ModuleAPI:CreateOptionsWindow(title, width, height)
    -- BasicFrameTemplate, the same frame as the Pick Sound window: the modern
    -- stone panel. The "WithInset" one used to be here, and its dark inset
    -- read as a window from an older expansion next to everything else.
    local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "BasicFrameTemplate")
    if not ok or not f then
        f = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    end
    f:SetSize(width or 380, height or 220)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(200)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    -- The template's own title where it has one, so it sits where the Pick
    -- Sound title does; a string of our own otherwise.
    local titleText = f.TitleText
    if not titleText then
        titleText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        titleText:SetPoint("CENTER", f.TitleBg or f, f.TitleBg and "CENTER" or "TOP", 0, f.TitleBg and 0 or -12)
    end
    titleText:SetText(OxedHub.T(title) or L["Settings"])

    -- Close plainly ourselves: the template's handler goes through the panel
    -- manager, which a player could not get past in combat.
    if f.CloseButton then
        f.CloseButton:SetScript("OnClick", function() f:Hide() end)
    end
    -- "OxedHub" under the corner (Core\Signature.lua).
    if OxedHub.Sign then OxedHub:Sign(f) end

    f.cursorY = -36
    f.checks = {}

    -- A tick box for one boolean setting. It reads the saved value each time
    -- the window opens rather than once, so a change made elsewhere -- a slash
    -- command, another window -- is what the box shows.
    function f:AddCheckbox(config, key, label, tooltip, onChange)
        label, tooltip = OxedHub.T(label), OxedHub.T(tooltip)
        local box = CreateFrame("CheckButton", nil, self, "UICheckButtonTemplate")
        box:SetSize(24, 24)
        box:SetPoint("TOPLEFT", self, "TOPLEFT", 16, self.cursorY)
        box.text:SetFontObject("GameFontHighlight")
        box.text:SetText(label)

        box:SetScript("OnClick", function(button)
            config[key] = button:GetChecked() and true or false
            if onChange then onChange(config[key]) end
        end)

        if tooltip then
            box:SetScript("OnEnter", function(button)
                GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
                GameTooltip:SetText(label)
                GameTooltip:AddLine(tooltip, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            box:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end

        box.Refresh = function() box:SetChecked(config[key] == true) end
        table.insert(self.checks, box)
        self.cursorY = self.cursorY - 28
        return box
    end

    -- A line of explanation under the boxes, wrapped to the window.
    function f:AddNote(text)
        text = OxedHub.T(text)
        local note = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        note:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 6)
        note:SetWidth(self:GetWidth() - 40)
        note:SetJustifyH("LEFT")
        note:SetTextColor(0.75, 0.75, 0.75, 1)
        note:SetText(text)
        self.cursorY = self.cursorY - 6 - note:GetStringHeight() - 8
        return note
    end

    -- A slider for one number. A fresh slider holds 0 and the template moves
    -- it while the window is laid out, so nothing is saved until it has been
    -- told the real value. format gets the caption and the value: "%s: %d s".
    function f:AddSlider(config, key, caption, minValue, maxValue, step, format, onChange)
        caption, format = OxedHub.T(caption), OxedHub.T(format)
        local label = self:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 4)

        local slider = CreateFrame("Slider", nil, self, "OptionsSliderTemplate")
        slider:SetOrientation("HORIZONTAL")
        slider:SetSize(190, 16)
        -- A caption too long for the space left of the slider (measured at
        -- its widest value) gets a line of its own, the slider under it.
        local sliderX = self:GetWidth() - 230
        label:SetText((format or "%s: %s"):format(caption, maxValue))
        local ownLine = label:GetStringWidth() > sliderX - 30
        if ownLine then
            slider:SetPoint("TOPLEFT", self, "TOPLEFT", 30, self.cursorY - 24)
        else
            slider:SetPoint("TOPLEFT", self, "TOPLEFT", sliderX, self.cursorY - 5)
        end
        slider:SetMinMaxValues(minValue, maxValue)
        slider:SetValueStep(step)
        slider:SetObeyStepOnDrag(true)
        for _, part in ipairs({ L["Low"], L["High"], L["Text"] }) do
            local region = slider[part] or (slider:GetName() and _G[slider:GetName() .. part])
            if region then region:SetText("") end
        end

        local ready, refreshing = false, false
        local function Show(value) label:SetText((format or "%s: %s"):format(caption, value)) end
        slider:SetScript("OnValueChanged", function(_, value)
            value = math.floor(value / step + 0.5) * step
            Show(value)
            if refreshing or not ready then return end
            config[key] = value
            if onChange then onChange(value) end
        end)
        slider.Refresh = function()
            refreshing = true
            local value = tonumber(config[key]) or minValue
            slider:SetValue(value)
            Show(value)
            refreshing = false
            ready = true
        end
        table.insert(self.checks, slider)
        self.cursorY = self.cursorY - (ownLine and 50 or 30)
        -- The extra line makes the window that much taller, so nothing below
        -- is pushed out of it.
        if ownLine then self:SetHeight(self:GetHeight() + 20) end
        return slider
    end

    -- A sound choice for one setting: what is chosen, and a button that opens
    -- the same Pick Sound window the triggers use. The setting holds an
    -- OxedHub sound id; empty means "none chosen", and the module decides
    -- what that plays. Play it with ModuleAPI:PlaySound.
    function f:AddSoundPicker(config, key, caption, emptyText)
        caption, emptyText = OxedHub.T(caption), OxedHub.T(emptyText)
        local label = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 6)
        label:SetTextColor(0.8, 0.8, 0.8)

        local function Refresh()
            label:SetText((caption or "Sound") .. ": " .. ModuleAPI:SoundName(config[key], emptyText))
        end

        local button = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
        button:SetSize(140, 22)
        button:SetPoint("TOPLEFT", self, "TOPLEFT", self:GetWidth() - 180, self.cursorY - 2)
        button:SetText(L["Choose a sound"])
        button:SetScript("OnClick", function()
            local Triggers = OxedHub.Triggers
            if not (Triggers and Triggers.ShowSoundPicker) then return end
            local mock = { actions = { sound = config[key] or "" } }
            Triggers:ShowSoundPicker(mock, "sound", function(id)
                if not id or id == "" or id == "None" or id == "none" then
                    config[key] = ""
                else
                    config[key] = id
                end
                Refresh()
            end)
        end)

        button.Refresh = Refresh
        table.insert(self.checks, button)
        self.cursorY = self.cursorY - 30
        return button
    end

    -- One of a few choices, as a button that steps to the next on a click
    -- (right-click steps back). choices = { { value = "left", text = "Left" }, ... }
    function f:AddChoice(config, key, caption, choices, onChange)
        caption = OxedHub.T(caption)
        local label = self:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 6)
        label:SetText(caption)

        local button = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
        button:SetSize(170, 22)
        button:SetPoint("TOPLEFT", self, "TOPLEFT", self:GetWidth() - 210, self.cursorY - 2)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local function Index()
            for i, choice in ipairs(choices) do
                if choice.value == config[key] then return i end
            end
            return 1
        end
        button.Refresh = function()
            local choice = choices[Index()]
            button:SetText(choice and OxedHub.T(choice.text) or "")
        end
        local function Pick(value)
            config[key] = value
            button.Refresh()
            if onChange then onChange(config[key]) end
        end
        -- A click opens a list of every choice (the game's own menu). Clients
        -- without MenuUtil step through the choices instead; right-click steps back.
        button:SetScript("OnClick", function(self, mouse)
            if MenuUtil and MenuUtil.CreateContextMenu and mouse ~= "RightButton" then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    for _, choice in ipairs(choices) do
                        local value = choice.value
                        root:CreateRadio(OxedHub.T(choice.text),
                            function() return config[key] == value end,
                            function() Pick(value) end)
                    end
                end)
                return
            end
            local i = Index() + (mouse == "RightButton" and -1 or 1)
            if i > #choices then i = 1 elseif i < 1 then i = #choices end
            Pick(choices[i].value)
        end)
        -- A small arrow says it is a list.
        local arrow = button:CreateTexture(nil, "OVERLAY")
        arrow:SetSize(12, 12)
        arrow:SetPoint("RIGHT", -6, 0)
        arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        arrow:SetRotation(-math.pi / 2)   -- points down

        table.insert(self.checks, button)
        self.cursorY = self.cursorY - 30
        return button
    end

    -- A colour swatch for config[key] = { r, g, b }. The table must exist
    -- before the window is built (never in DEFAULTS: it would be shared).
    function f:AddColour(config, key, caption, onChange)
        caption = OxedHub.T(caption)
        local label = self:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 6)
        label:SetText(caption)

        local swatch = CreateFrame("Button", nil, self, "BackdropTemplate")
        swatch:SetSize(40, 18)
        swatch:SetPoint("TOPLEFT", self, "TOPLEFT", self:GetWidth() - 210, self.cursorY - 4)
        swatch:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        swatch:SetBackdropBorderColor(0, 0, 0, 1)

        swatch.Refresh = function()
            local c = config[key]
            if type(c) == "table" then swatch:SetBackdropColor(c[1] or 1, c[2] or 1, c[3] or 1, 1) end
        end
        swatch:SetScript("OnClick", function()
            local c = config[key]
            if type(c) ~= "table" or not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then return end
            local before = { c[1], c[2], c[3] }
            ColorPickerFrame:SetupColorPickerAndShow({
                r = c[1], g = c[2], b = c[3],
                swatchFunc = function()
                    c[1], c[2], c[3] = ColorPickerFrame:GetColorRGB()
                    swatch.Refresh()
                    if onChange then onChange(c) end
                end,
                cancelFunc = function()
                    c[1], c[2], c[3] = before[1], before[2], before[3]
                    swatch.Refresh()
                    if onChange then onChange(c) end
                end,
            })
        end)

        table.insert(self.checks, swatch)
        self.cursorY = self.cursorY - 26
        return swatch
    end

    -- Buttons to modules that work together with this one: each opens that
    -- module's options, and says when the module is switched off.
    function f:AddModuleLinks(caption, ids)
        caption = OxedHub.T(caption)
        local label = self:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("TOPLEFT", self, "TOPLEFT", 20, self.cursorY - 4)
        label:SetText(caption)
        self.cursorY = self.cursorY - 22

        local perRow = math.max(1, math.floor((self:GetWidth() - 40) / 140))
        local shown = 0
        for _, id in ipairs(ids) do
            local mod = ModuleAPI.modules and ModuleAPI.modules[id]
            if mod then
                local col = shown % perRow
                if shown > 0 and col == 0 then self.cursorY = self.cursorY - 26 end
                local button = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
                button:SetSize(134, 22)
                button:SetPoint("TOPLEFT", self, "TOPLEFT", 20 + col * 140, self.cursorY)
                button.Refresh = function()
                    local on = ModuleAPI:IsModuleEnabled(id)
                    button:SetText(on and mod.name or (mod.name .. L[" (off)"]))
                end
                button:SetScript("OnClick", function()
                    -- The linked module's window takes this one's place.
                    replacing = self
                    self:Hide()
                    if mod.OnOptionsShow then pcall(mod.OnOptionsShow, mod) end
                    replacing = nil
                end)
                button:SetScript("OnEnter", function(b)
                    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                    GameTooltip:SetText(mod.name)
                    if mod.desc then GameTooltip:AddLine(OxedHub.T(mod.desc), 1, 1, 1, true) end
                    if not ModuleAPI:IsModuleEnabled(id) then
                        GameTooltip:AddLine(L["Switched off: switch it on on the Modules page."], 1, 0.5, 0.3, true)
                    end
                    GameTooltip:Show()
                end)
                button:SetScript("OnLeave", function() GameTooltip:Hide() end)
                table.insert(self.checks, button)
                shown = shown + 1
            end
        end
        self.cursorY = self.cursorY - 30
    end

    f:SetScript("OnShow", function(self)
        PlaceWindow(self)
        lastShownWindow = self
        for _, box in ipairs(self.checks) do box.Refresh() end
    end)
    table.insert(optionWindows, f)

    f:Hide()
    return f
end

-- ── Sharing a module's settings ─────────────────────────────────────────────
-- A module's saved table also holds things that are not settings at all: other
-- players' whispers, mail contacts, what every alt carries, run history. So a
-- plain value is shared unless named below, and a table only when listed here
-- (or in the module's own shareTables = { "key" }). Colours are always fine.
-- The same filter runs on both ends: a string is never trusted to contain only
-- what our own export would have put in it.
local SHARE_TABLES = {
    addonmanager = { sets = true },
    attributes = { statTargets = true, hudStats = true },
    autoqueue = { roles = true, eyePoint = true, queuePoint = true },
    bosstimers = { abilities = true, colours = true },
    -- pick is what the search box holds; spells is worked out from it again.
    bufficons = { spells = true, pick = true },
    buffreminder = { customBuffs = true, customItems = true, keepStock = true,
        demons_raid = true, demons_dungeon = true, demons_pvp = true, demons_openWorld = true },
    chatfilter = { filters = true },
    cooldownpulse = { ignore = true },
    craftprofit = { scanProfs = true },
    currencies = { goals = true, tracked = true },
    currencytransfer = { currencies = true },
    cursor = { themeSettings = true },
    framemover = { positions = true, scales = true },
    goldwq = { ui = true, disabledCaches = true },
    -- Never its `hidden`: those are players' names.
    groupfinder = { picks = true, presets = true, hiddenClasses = true,
        hiddenStyles = true, postChannels = true },
    hunterpets = { wish = true },
    levelingfinds = { wish = true, planClasses = true },
    memedon = { keywords = true, keywordConfig = true, spellTriggers = true,
        spellConfig = true, messageExclusions = true },
    minimapbuttons = { ignore = true, include = true, position = true },
    mythicjourney = { planAvoid = true },
    playerframe = { offsets = true },
    qualityoflife = { trColours = true },
    soundmuter = { custom = true },
    talentreminder = { choices = true },
    teleports = { hidden = true },
    trainingreminder = { ignored = true },
    unitframes = { offsets = true },
    wqachievements = { skipZones = true },
}

-- Whether a module runs is the player's own choice, never an import's.
local SHARE_NEVER = {
    enabled = true, playerSet = true, defaultOffSeen = true, minimap = true,
    manualName = true, manualRealm = true,       -- a character's name, in Smart Misdirect
    soulstoneTarget = true, ssTarget = true,     -- and in Buff Reminder and Quality of Life
    settingsMoved = true, migratedFromTrigger = true,   -- done once per account
    resetAt = true,      -- when Gold World Quests' own week ends
    winterAlone = true, winterPage = true,   -- on with Screen VFX off: its owner's click only
}

local MAX_SHARE_DEPTH = 10

local function CopyPlain(value, depth)
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then return value end
    if kind ~= "table" or depth > MAX_SHARE_DEPTH then return nil end
    local out = {}
    for k, v in pairs(value) do
        local keyKind = type(k)
        if keyKind == "string" or keyKind == "number" then
            out[k] = CopyPlain(v, depth + 1)
        end
    end
    return out
end

local function IsColour(value)
    if #value < 3 or #value > 4 then return false end
    for k, v in pairs(value) do
        if type(k) ~= "number" or type(v) ~= "number" then return false end
    end
    return true
end

-- Empties and refills dst rather than swapping it: modules hold on to their
-- tables, a colour swatch for one, and would go on using the old one.
local function Overwrite(dst, src)
    for k in pairs(dst) do
        if src[k] == nil then dst[k] = nil end
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            Overwrite(dst[k], v)
        else
            dst[k] = v
        end
    end
end

local function ShareableKey(mod, key, value)
    if type(key) ~= "string" or SHARE_NEVER[key] or key:find("^last") then return false end
    if type(value) ~= "table" then return true end
    if IsColour(value) then return true end
    local listed = SHARE_TABLES[tostring(mod.id):lower()]
    if listed and listed[key] then return true end
    if type(mod.shareTables) == "table" then
        for _, name in ipairs(mod.shareTables) do
            if name == key then return true end
        end
    end
    return false
end

local function FilterSettings(mod, source)
    local out = {}
    for key, value in pairs(source) do
        if ShareableKey(mod, key, value) then
            -- A setting of the wrong kind would break the module that reads it.
            local default = mod.defaults and mod.defaults[key]
            if default == nil or type(default) == type(value) then
                out[key] = CopyPlain(value, 1)
            end
        end
    end
    return out
end

function ModuleAPI:BuildSharePayload(id)
    local mod = self.modules[id]
    local config = OxedHubDB and OxedHubDB.modules and OxedHubDB.modules[id]
    if not (mod and type(config) == "table") then return nil end
    local settings = FilterSettings(mod, config)
    if not next(settings) then return nil end
    return { moduleId = id, moduleName = mod.name, moduleVersion = mod.version, settings = settings }
end

-- What an incoming string would change, for the confirmation window: a sorted
-- list of { key, value, changed }. Nil when this client has no such module.
function ModuleAPI:DescribeSharedSettings(payload)
    local mod = type(payload) == "table" and self.modules[payload.moduleId]
    local config = mod and OxedHubDB.modules and OxedHubDB.modules[payload.moduleId]
    if not (config and type(payload.settings) == "table") then return nil end
    local out = {}
    for key, value in pairs(FilterSettings(mod, payload.settings)) do
        local changed = type(value) == "table" or config[key] ~= value
        out[#out + 1] = { key = key, value = value, changed = changed }
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out, mod
end

-- Writes the settings over this module's, keeping the ones replaced so that one
-- import can be taken back. A module that is running restarts to pick them up.
function ModuleAPI:ApplySharedSettings(payload)
    local list, mod = self:DescribeSharedSettings(payload)
    if not list then return false, L["You do not have this module. Update Oxed Hub."] end
    if InCombatLockdown() then return false, L["Cannot import in combat."] end

    local id = payload.moduleId
    local config = OxedHubDB.modules[id]
    OxedHubDB.moduleImportBackups = OxedHubDB.moduleImportBackups or {}
    OxedHubDB.moduleImportBackups[id] = FilterSettings(mod, config)

    for _, entry in ipairs(list) do
        if type(entry.value) == "table" then
            if type(config[entry.key]) ~= "table" then config[entry.key] = {} end
            Overwrite(config[entry.key], entry.value)
        else
            config[entry.key] = entry.value
        end
    end
    self:RestartAfterImport(mod, config)
    return true, #list
end

function ModuleAPI:HasImportBackup(id)
    local backups = OxedHubDB and OxedHubDB.moduleImportBackups
    return backups and backups[id] ~= nil
end

function ModuleAPI:UndoSharedImport(id)
    local mod = self.modules[id]
    local backup = OxedHubDB.moduleImportBackups and OxedHubDB.moduleImportBackups[id]
    if not (mod and backup) then return false end
    if InCombatLockdown() then return false, L["Cannot import in combat."] end
    local config = OxedHubDB.modules[id]
    -- Anything shareable the import added is taken out again as well.
    for key, value in pairs(FilterSettings(mod, config)) do
        if backup[key] == nil and value ~= nil then config[key] = nil end
    end
    for key, value in pairs(backup) do
        if type(value) == "table" then
            if type(config[key]) ~= "table" then config[key] = {} end
            Overwrite(config[key], value)
        else
            config[key] = value
        end
    end
    OxedHubDB.moduleImportBackups[id] = nil
    -- A default the undo just removed comes back, as it would at the next login.
    for key, value in pairs(mod.defaults or {}) do
        if config[key] == nil then config[key] = value end
    end
    self:RestartAfterImport(mod, config)
    return true
end

-- Every module at once, for moving to another account. The same filter applies
-- as for one module; which ones are on travels only if the player ticks it.
function ModuleAPI:BuildShareAllPayload(includeEnabled)
    local modules = {}
    for id in pairs(self.modules) do
        modules[id] = self:BuildSharePayload(id)
    end
    if not next(modules) then return nil end
    local payload = { modules = modules, favorites = {} }
    for _, mod in pairs(self.modules) do
        if self:IsFavorite(mod) then payload.favorites[FavoriteKey(mod)] = true end
    end
    if includeEnabled then
        payload.enabled = {}
        for id in pairs(self.modules) do
            payload.enabled[id] = self:IsModuleEnabled(id)
        end
    end
    return payload
end

-- Which modules an all-modules string would switch, as { id, name, on }.
function ModuleAPI:DescribeSharedSwitches(payload)
    local out = {}
    if type(payload.enabled) ~= "table" then return out end
    for id, on in pairs(payload.enabled) do
        local mod = self.modules[id]
        if mod and type(on) == "boolean" and self:IsModuleEnabled(id) ~= on then
            out[#out + 1] = { id = id, name = tostring(mod.name or id), on = on }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- The incoming stars this account does not have yet, as a list of module keys.
-- Stars are only ever added: an import never takes one away.
function ModuleAPI:NewSharedFavorites(payload)
    local out = {}
    if type(payload.favorites) ~= "table" then return out end
    for _, mod in pairs(self.modules) do
        if payload.favorites[FavoriteKey(mod)] == true and not self:IsFavorite(mod) then
            out[#out + 1] = FavoriteKey(mod)
        end
    end
    return out
end

-- Modules this client does not have are skipped and counted. What was replaced
-- is noted, so that Undo takes back this import and not an older one.
function ModuleAPI:ApplyAllSharedSettings(payload)
    if type(payload.modules) ~= "table" then return false, L["Invalid import string."] end
    if InCombatLockdown() then return false, L["Cannot import in combat."] end

    local undo = { ids = {}, enabled = {} }
    local skipped = 0
    for id, shared in pairs(payload.modules) do
        if self.modules[id] and type(shared) == "table" and shared.moduleId == id
            and self:ApplySharedSettings(shared) then
            undo.ids[#undo.ids + 1] = id
        else
            skipped = skipped + 1
        end
    end

    self.switchingAll = true
    for _, entry in ipairs(self:DescribeSharedSwitches(payload)) do
        undo.enabled[entry.id] = not entry.on
        self:SetModuleEnabled(entry.id, entry.on)
    end
    self.switchingAll = false

    local newStars = self:NewSharedFavorites(payload)
    if #newStars > 0 then
        OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
        local store = OxedHubDB.globalSettings.moduleFavorites
        if type(store) ~= "table" then
            store = {}
            OxedHubDB.globalSettings.moduleFavorites = store
        end
        for _, key in ipairs(newStars) do store[key] = true end
        undo.favorites = newStars
    end

    -- With a pick from the setup wizard the Modules page lists only the picked
    -- ones, so a module this import switched on or starred joins the pick:
    -- otherwise it would run, or be a favourite, out of sight.
    local picks = PickStore()
    if picks then
        undo.picked = {}
        for id, mod in pairs(self.modules) do
            local key = FavoriteKey(mod)
            local on = type(payload.enabled) == "table" and payload.enabled[id] == true
            local starred = type(payload.favorites) == "table" and payload.favorites[key] == true
            if (on or starred) and not picks[key] then
                picks[key] = true
                undo.picked[#undo.picked + 1] = key
            end
        end
    end

    OxedHubDB.moduleImportAll = undo
    self:RefreshModulesTab()
    return true, #undo.ids, skipped
end

function ModuleAPI:HasAllImportBackup()
    return OxedHubDB and OxedHubDB.moduleImportAll ~= nil
end

function ModuleAPI:UndoAllSharedImport()
    local undo = OxedHubDB.moduleImportAll
    if not undo then return false end
    if InCombatLockdown() then return false, L["Cannot import in combat."] end
    for _, id in ipairs(undo.ids or {}) do
        self:UndoSharedImport(id)
    end
    self.switchingAll = true
    for id, on in pairs(undo.enabled or {}) do
        if self.modules[id] then self:SetModuleEnabled(id, on) end
    end
    self.switchingAll = false
    local store = OxedHubDB.globalSettings and OxedHubDB.globalSettings.moduleFavorites
    if type(store) == "table" then
        for _, key in ipairs(undo.favorites or {}) do store[key] = nil end
    end
    local picks = PickStore()
    if picks then
        for _, key in ipairs(undo.picked or {}) do picks[key] = nil end
    end
    OxedHubDB.moduleImportAll = nil
    self:RefreshModulesTab()
    return true
end

function ModuleAPI:RestartAfterImport(mod, config)
    if config.enabled ~= false then
        for _, handler in ipairs({ mod.OnDisable or false, mod.OnEnable or false }) do
            if handler then
                local ok, err = pcall(handler, mod, config, mod._api)
                if not ok then
                    print("|cffff0000OxedHub Module Error (" .. tostring(mod.name or mod.id) .. "):|r " .. tostring(err))
                end
            end
        end
    end
    for _, window in ipairs(optionWindows) do
        if window:IsShown() then
            for _, box in ipairs(window.checks) do box.Refresh() end
        end
    end
end

-- The name of an OxedHub sound id, for an options window. The library is
-- shared across characters where the player chose that.
function ModuleAPI:SoundName(id, emptyText)
    if not id or id == "" then return emptyText or "None" end
    local library = (OxedHub.GetSharedCustomSounds and OxedHub:GetSharedCustomSounds())
        or (OxedHub.db and OxedHub.db.profile and OxedHub.db.profile.customSounds) or {}
    local sound = library[id]
    return (sound and sound.name) or tostring(id)
end

-- ── The game's confirmation popups ──────────────────────────────────────────
-- The shown popup of a given kind ("PARTY_INVITE", "DELETE_ITEM"...), or nil.
-- The popup frames were reworked in 12.0, so each way of finding one is tried.
function ModuleAPI:FindPopup(which)
    if StaticPopup_FindVisible then
        local ok, dialog = pcall(StaticPopup_FindVisible, which)
        if ok and dialog then return dialog end
    end
    for i = 1, 4 do
        local dialog = _G["StaticPopup" .. i]
        if dialog and dialog:IsShown() and dialog.which == which then return dialog end
    end
    return nil
end

-- The popup's first button ("Yes", "Accept").
function ModuleAPI:PopupButton(dialog)
    if not dialog then return nil end
    return dialog.button1
        or (dialog.ButtonContainer and dialog.ButtonContainer.Button1)
        or (dialog.GetName and dialog:GetName() and _G[dialog:GetName() .. "Button1"])
end

-- A line of our own under a popup; one shared note, moved to whichever
-- popup asks. Hidden again when that popup closes.
local popupNote
local hookedPopups = setmetatable({}, { __mode = "k" })  -- never write into Blizzard's frames
function ModuleAPI:PopupNote(dialog, text, r, g, b)
    if not dialog then return end
    if not popupNote then
        popupNote = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        popupNote:SetFrameStrata("DIALOG")
        popupNote:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        popupNote:SetBackdropColor(0, 0, 0, 0.85)
        popupNote:SetBackdropBorderColor(0.6, 0.5, 0.2, 1)
        popupNote.text = popupNote:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        popupNote.text:SetPoint("CENTER")
        popupNote.text:SetJustifyH("CENTER")
    end
    popupNote:SetParent(dialog)
    popupNote:SetFrameLevel(dialog:GetFrameLevel() + 5)
    popupNote:ClearAllPoints()
    popupNote:SetPoint("TOP", dialog, "BOTTOM", 0, -2)
    popupNote.text:SetWidth(math.max(200, (dialog:GetWidth() or 320) - 24))
    popupNote.text:SetText(text)
    popupNote.text:SetTextColor(r or 1, g or 0.82, b or 0)
    popupNote:SetSize(math.max(220, dialog:GetWidth() or 320), popupNote.text:GetStringHeight() + 14)
    popupNote:Show()
    if not hookedPopups[dialog] then
        hookedPopups[dialog] = true
        dialog:HookScript("OnHide", function() if popupNote then popupNote:Hide() end end)
    end
end

-- Plays a sound chosen with AddSoundPicker through OxedHub's own player, so
-- the player's "sounds off" switch is respected. Returns false when there was
-- nothing to play, so the module can fall back to a game sound.
function ModuleAPI:PlaySound(id)
    if not id or id == "" then return false end
    if not (OxedHub.Sounds and OxedHub.Sounds.Play) then return false end
    local ok = pcall(OxedHub.Sounds.Play, OxedHub.Sounds, id)
    return ok
end

-- ── The line under a row of tabs ────────────────────────────────────────────
-- A soft gold line that fades out toward both ends, with a faint glow under
-- it, like the one under the Toys page's tabs. Two halves each, since a
-- gradient only runs between two colours: bright in the middle, gone at the
-- edges. Anchored under whatever frame holds the tabs.
function ModuleAPI:AddTabLine(parent, under, leftInset, rightInset)
    local function Half(layer, height, alpha, left)
        local tex = parent:CreateTexture(nil, layer)
        tex:SetColorTexture(1, 1, 1, 1)
        tex:SetHeight(height)
        if left then
            tex:SetPoint("TOPLEFT", under, "BOTTOMLEFT", -(leftInset or 0), 0)
            tex:SetPoint("TOPRIGHT", under, "BOTTOM", 0, 0)
        else
            tex:SetPoint("TOPLEFT", under, "BOTTOM", 0, 0)
            tex:SetPoint("TOPRIGHT", under, "BOTTOMRIGHT", rightInset or 0, 0)
        end
        local clear, gold = CreateColor(1, 0.82, 0, 0), CreateColor(1, 0.82, 0, alpha)
        if tex.SetGradient then
            if left then tex:SetGradient("HORIZONTAL", clear, gold)
            else tex:SetGradient("HORIZONTAL", gold, clear) end
        else
            tex:SetColorTexture(1, 0.82, 0, alpha * 0.5)
        end
        return tex
    end
    -- The glow first, wider and fainter, then the line on top of it.
    Half("BACKGROUND", 6, 0.08, true)
    Half("BACKGROUND", 6, 0.08, false)
    Half("ARTWORK", 1, 0.55, true)
    Half("ARTWORK", 1, 0.55, false)
end

-- ── Asking first ───────────────────────────────────────────────────────────
-- One Yes / No popup for every module that acts on the player's behalf, so a
-- player who wants to see what is about to happen can have that on any of them.
-- A module describes what it is about to do; Yes runs it, No or Escape does not.
--
-- ModuleAPI:Confirm("Sell 5 items for 1g?", function() ... end)
-- ModuleAPI:HideConfirm()   -- when the thing being asked about went away
--
-- The name starts with OXEDHUB_ so Auto Confirm, which watches every popup the
-- game shows, knows it is ours and never tries to answer it.
local CONFIRM_POPUP = "OXEDHUB_MODULE_CONFIRM"

function ModuleAPI:Confirm(text, onAccept, onCancel)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        -- No popup system to ask with: acting silently would defeat the point
        -- of asking, so nothing happens.
        return
    end

    if not StaticPopupDialogs[CONFIRM_POPUP] then
        StaticPopupDialogs[CONFIRM_POPUP] = {
            text = "%s",
            button1 = YES or L["Yes"],
            button2 = NO or L["No"],
            -- The callbacks ride in the popup's data, so two questions in a row
            -- each run their own answer rather than whichever was set last.
            OnAccept = function(self, data)
                data = data or (self and self.data)
                if data and data.accept then data.accept() end
            end,
            OnCancel = function(self, data)
                data = data or (self and self.data)
                if data and data.cancel then data.cancel() end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end

    StaticPopup_Hide(CONFIRM_POPUP)
    StaticPopup_Show(CONFIRM_POPUP, "|cff00ff00OxedHub|r\n\n" .. tostring(text), nil,
        { accept = onAccept, cancel = onCancel })
end

function ModuleAPI:HideConfirm()
    if StaticPopup_Hide then StaticPopup_Hide(CONFIRM_POPUP) end
end

-- Adds one bag slot to a list of items for a question, merging stacks of the
-- same item so twelve slots of the same ore read as one line.
--   list: the table being built, reused between calls
--   info: a C_Container.GetContainerItemInfo result
--   value: copper this slot is worth, or nil
function ModuleAPI:AddItemToList(list, info, value)
    if type(info) ~= "table" or not info.itemID then return end
    list.byID = list.byID or {}
    local entry = list.byID[info.itemID]
    if not entry then
        entry = { icon = info.iconFileID, link = info.hyperlink, itemID = info.itemID, count = 0, value = 0 }
        list.byID[info.itemID] = entry
        list[#list + 1] = entry
    end
    entry.count = entry.count + (info.stackCount or 1)
    entry.value = entry.value + (value or 0)
end

-- The items as lines of text: icon, name in its quality colour, how many, and
-- the value when a formatter is given. Most valuable first, then largest
-- stacks, so the lines worth a second look are the ones at the top. Long lists
-- stop at `limit` and say how many more there are, because a popup that runs
-- off the screen hides its own Yes button.
function ModuleAPI:FormatItemList(list, limit, formatValue)
    limit = limit or 10
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.count > b.count
    end)

    local lines = {}
    for index, entry in ipairs(list) do
        if index > limit then
            lines[#lines + 1] = (L["|cff9d9d9d...and %d more|r"]):format(#list - limit)
            break
        end
        -- The link without its clickable wrapper: a popup cannot open it, and
        -- the bare "[Name]" keeps its quality colour.
        local name = entry.link and entry.link:gsub("|H.-|h(.-)|h", "%1") or ("item " .. entry.itemID)
        local line = ("|T%s:14:14:0:0|t %s"):format(tostring(entry.icon or 134400), name)
        if entry.count > 1 then line = line .. (" x%d"):format(entry.count) end
        if formatValue and entry.value > 0 then
            line = line .. "  |cffffffff" .. formatValue(entry.value) .. "|r"
        end
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n")
end

local function AutoDiscoverModules()
    local getNumAddOns = C_AddOns and C_AddOns.GetNumAddOns or GetNumAddOns
    local getAddOnMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local isAddOnLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    local getAddOnInfo = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
    
    local discovered = {}
    
    for i = 1, getNumAddOns() do
        local isModule = getAddOnMetadata(i, "X-OxedHub-Module")
        if isModule == "true" or isModule == "1" then
            local name, title, notes = getAddOnInfo(i)
            local lowerName = name and string.lower(name)
            if lowerName then
                discovered[lowerName] = {
                    id = name,
                name = getAddOnMetadata(i, "Title") or name,
                version = getAddOnMetadata(i, "Version") or "1.0",
                author = getAddOnMetadata(i, "Author") or L["Unknown"],
                desc = getAddOnMetadata(i, "Notes") or "",
                icon = getAddOnMetadata(i, "IconTexture") or "Interface\\Icons\\inv_misc_questionmark",
                category = NormalizeCategory(getAddOnMetadata(i, "X-OxedHub-Category"), name),
                keywords = getAddOnMetadata(i, "X-OxedHub-Keywords"),
                isLoaded = isAddOnLoaded(i)
            }
            end
        end
    end
    
    return discovered
end

-- Which tab is open. Remembered account-wide: it is a viewing preference, not
-- part of a profile, and reopening the page on the tab you left is the point.
function ModuleAPI:GetSelectedCategory()
    local settings = OxedHubDB and OxedHubDB.globalSettings
    local saved = settings and settings.modulesCategory
    if saved == "all" or saved == "favorites" or VALID_CATEGORY[saved] then return saved end
    if OLD_CATEGORY[saved] then return OLD_CATEGORY[saved] end
    return "all"
end

function ModuleAPI:SetSelectedCategory(key)
    if type(OxedHubDB) ~= "table" then return end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    OxedHubDB.globalSettings.modulesCategory = key
end

-- The tab strip under the page title.
--
-- Only categories that hold at least one module get a tab. Eight empty tabs
-- would be most of the strip on day one, and a tab that opens onto nothing
-- reads as broken rather than as "coming later". They appear as modules do.
--
-- Built with PanelTopTabButtonTemplate, the same tabs as the trigger page and
-- the toy categories, so the page does not invent a third look.
function ModuleAPI:RebuildCategoryTabs(tab, allModules, selected)
    local scrollChild = tab.scrollChild
    if not scrollChild then return end

    local host = tab.header or scrollChild
    local strip = tab.categoryStrip
    if not strip then
        strip = CreateFrame("Frame", nil, host)
        strip:SetPoint("TOPLEFT", host, "TOPLEFT", 16, -62)
        strip:SetSize(960, 30)
        tab.categoryStrip = strip
        -- Across the whole page, not just the strip: the tabs can run wider.
        local under = CreateFrame("Frame", nil, host)
        under:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, 0)
        under:SetPoint("TOPRIGHT", host, "TOPRIGHT", -16, -62)
        under:SetHeight(30)
        ModuleAPI:AddTabLine(host, under, 0, 0)
    end

    -- ⚠ A retired tab keeps its parent. The template's OnShow and OnEvent read
    -- self:GetParent().tabPadding, so a tab with no parent is an error the
    -- moment either runs, and OnShow can run late: when the page is shown from
    -- inside another frame's OnHide (the setup wizard closing does that), the
    -- game holds the tabs' OnShow back until that Hide has finished, by which
    -- time this function has already retired them. Hidden and deaf to events
    -- is enough; never SetParent(nil) here.
    for _, button in ipairs(tab.categoryTabs or {}) do
        button:Hide()
        button:UnregisterAllEvents()
    end
    tab.categoryTabs = {}

    local counts, total = {}, 0
    for _, mod in pairs(allModules) do
        counts[mod.category] = (counts[mod.category] or 0) + 1
        if self:IsFavorite(mod) then counts.favorites = (counts.favorites or 0) + 1 end
        total = total + 1
    end
    counts.all = total

    -- The remembered tab may have been emptied since -- its only module
    -- uninstalled -- so fall back to All rather than open onto nothing.
    if selected ~= "all" and not counts[selected] then
        selected = "all"
        self:SetSelectedCategory("all")
    end

    local baseLevel = strip:GetFrameLevel() + 10
    local previous

    for _, category in ipairs(self.CATEGORIES) do
        local count = counts[category.key]
        if count and count > 0 then
            local button = CreateFrame("Button", nil, strip, "PanelTopTabButtonTemplate")
            -- rawget, not L[...]: the locale table answers a missing key with
            -- the key itself, so a translation lacking these would print
            -- MODULES_CAT_COMBAT on the tab instead of falling back.
            local label = (L and rawget(L, "MODULES_CAT_" .. category.key:upper()))
                or category.label
            button:SetText(("%s (%d)"):format(label, count))
            PanelTemplates_TabResize(button, 15, nil, 70)

            if previous then
                button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
            else
                button:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
            end
            previous = button

            if category.key == selected then
                PanelTemplates_SelectTab(button)
                button:SetFrameLevel(baseLevel + 5)
            else
                PanelTemplates_DeselectTab(button)
                button:SetFrameLevel(baseLevel)
            end

            local key = category.key
            button:SetScript("OnClick", function()
                if ModuleAPI:GetSelectedCategory() == key then return end
                ModuleAPI:SetSelectedCategory(key)
                ModuleAPI:RefreshModulesTab()
            end)

            table.insert(tab.categoryTabs, button)
        end
    end
end

-- ── New and updated modules ─────────────────────────────────────────────────
-- A module the player has not seen since it was added or changed gets a NEW
-- or UPDATED tag on its card, sits above every other card whatever the sort,
-- and lights "NEW" on the Modules button in the sidebar.
--
-- OxedHubDB.globalSettings.modulesSeen[id] = the module's `updated` stamp the
-- last time the Modules page was open. Opening the page marks everything
-- seen at once, which puts the sidebar light out, but the tags and the place
-- at the top stay until the next reload (sessionFresh): the player came to
-- look at them, they must not vanish on the first refresh.
--
-- "new" needs the module to say when it first shipped: added = YYYYMMDD in
-- ModuleAPI:Register. Without it a module never seen before is new, and one
-- seen before is only ever "updated".

-- Players who had OxedHub before these marks existed have no record at all.
-- Their first record calls everything seen, except what changed from this
-- day on, so the marks have something to show without flagging 50 modules.
local FRESH_BASELINE = 20261110

local sessionFresh = {}
local navBadge

local function SeenTable()
    if type(OxedHubDB) ~= "table" then return nil end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    local global = OxedHubDB.globalSettings
    if type(global.modulesSeen) ~= "table" then
        global.modulesSeen = {}
        for id, mod in pairs(ModuleAPI.modules) do
            local stamp = tonumber(mod.updated) or 0
            global.modulesSeen[id] = stamp >= FRESH_BASELINE and 0 or stamp
        end
    end
    return global.modulesSeen
end

-- "new", "updated" or nil, by the saved record.
local function UnseenState(mod, seen)
    local last = seen[mod.id]
    if last == nil then return "new" end
    last = tonumber(last) or 0
    if (tonumber(mod.added) or 0) > last then return "new" end
    local updated = tonumber(mod.updated) or 0
    if updated > last then
        -- Changes made on the day the module was added (updated = added.n)
        -- are still part of it being new, not an update to it.
        local added = tonumber(mod.added) or 0
        if added > 0 and math.floor(updated) <= added then return "new" end
        return "updated"
    end
    return nil
end

-- Left out of the player's pick, so not on the page. One that is new since the
-- pick was made stays unseen until the wizard's list has shown it (SeenInWizard):
-- the page cannot show it, so opening the page must not call it seen. What
-- changed in a module the player left out is nothing to announce.
local function LeftOut(mod)
    return not ModuleAPI:IsModulePicked(mod.id)
end

function ModuleAPI:CountFresh()
    local seen = SeenTable()
    if not seen then return 0 end
    local count = 0
    for _, mod in pairs(self.modules) do
        local state = mod.id and UnseenState(mod, seen)
        if state and (state == "new" or not LeftOut(mod)) then count = count + 1 end
    end
    return count
end

-- Whether to tag a module NEW in the wizard's list.
function ModuleAPI:IsNewModule(mod)
    if not (mod and mod.id) then return false end
    if sessionFresh[mod.id] then return sessionFresh[mod.id] == "new" end
    local seen = SeenTable()
    return seen ~= nil and UnseenState(mod, seen) == "new"
end

-- New modules that only the wizard's list can show.
function ModuleAPI:CountNewLeftOut()
    local seen = SeenTable()
    if not seen or not self:HasModulePicks() then return 0 end
    local count = 0
    for _, mod in pairs(self.modules) do
        if mod.id and LeftOut(mod) and UnseenState(mod, seen) == "new" then count = count + 1 end
    end
    return count
end

-- "Add modules" on the page says how many new ones wait behind it.
function ModuleAPI:UpdateAddButton()
    local button = OxedHub.UI and OxedHub.UI.addModulesBtn
    if not button then return end
    local count = self:CountNewLeftOut()
    button:SetText(L["Add modules"] .. (count > 0 and (" |cff40ff40+" .. count .. "|r") or ""))
end

-- "new", "updated" or nil, for the tags: what was unseen when the page was
-- opened this session.
function ModuleAPI:FreshState(mod)
    return mod and mod.id and sessionFresh[mod.id] or nil
end

function ModuleAPI:UpdateNavBadge()
    if not navBadge then return end
    if self:CountFresh() > 0 then
        navBadge:Show()
        if navBadge.pulse and not navBadge.pulse:IsPlaying() then navBadge.pulse:Play() end
    else
        if navBadge.pulse then navBadge.pulse:Stop() end
        navBadge:Hide()
    end
end

-- The page is open: remember what was unseen for the tags, then call it seen.
function ModuleAPI:BeginVisit()
    local seen = SeenTable()
    if not seen then return end
    for _, mod in pairs(self.modules) do
        if mod.id then
            local state = UnseenState(mod, seen)
            if not (state == "new" and LeftOut(mod)) then
                if state then sessionFresh[mod.id] = state end
                seen[mod.id] = math.max(tonumber(mod.updated) or 0, tonumber(mod.added) or 0)
            end
        end
    end
    self:UpdateNavBadge()
    self:UpdateAddButton()
end

-- The wizard's list is open, or its choice was just saved: the modules outside
-- the pick have been offered. Tags stay until the next reload, as on the page.
function ModuleAPI:SeenInWizard()
    local seen = SeenTable()
    if not seen then return end
    for _, mod in pairs(self.modules) do
        if mod.id and LeftOut(mod) then
            local state = UnseenState(mod, seen)
            if state then
                sessionFresh[mod.id] = state
                seen[mod.id] = math.max(tonumber(mod.updated) or 0, tonumber(mod.added) or 0)
            end
        end
    end
    self:UpdateNavBadge()
    self:UpdateAddButton()
end

-- Called by the sidebar for its Modules button.
function ModuleAPI:AttachNavBadge(button)
    if navBadge or not button then return end
    local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("RIGHT", button, "RIGHT", -10, 0)
    text:SetText("|cff40ff40" .. L["NEW"] .. "|r")
    text:Hide()
    local ok, pulse = pcall(text.CreateAnimationGroup, text)
    if ok and pulse then
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.35)
        fade:SetDuration(0.7)
        text.pulse = pulse
    end
    navBadge = text
    -- Each time the window opens: a module may have registered since.
    button:HookScript("OnShow", function() ModuleAPI:UpdateNavBadge() end)
    self:UpdateNavBadge()
end

-- ── Sorting ─────────────────────────────────────────────────────────────────
-- How the cards are ordered. A viewing preference, kept account-wide next to
-- the open tab rather than in a profile.

-- "favorites" is the one that pins the starred modules above everything; the
-- rest are pure orders. Pinning them under every sort made "Newest first"
-- look broken: the newest module sat below seven favourites.
ModuleAPI.SORTS = {
    { key = "favorites", label = "Favourites first" },
    { key = "name",      label = "Name A to Z" },
    { key = "nameDesc",  label = "Name Z to A" },
    { key = "newest",    label = "Newest first" },
    { key = "enabled",   label = "Switched on first" },
}
OxedHub:RegisterLocalizedTable(ModuleAPI.SORTS, "label")

function ModuleAPI:GetSort()
    local saved = OxedHubDB and OxedHubDB.globalSettings and OxedHubDB.globalSettings.moduleSort
    for _, entry in ipairs(self.SORTS) do
        if entry.key == saved then return saved end
    end
    return "favorites"
end

function ModuleAPI:GetSortLabel()
    local key = self:GetSort()
    for _, entry in ipairs(self.SORTS) do
        if entry.key == key then return entry.label end
    end
    return self.SORTS[1].label
end

function ModuleAPI:SetSort(key)
    if type(OxedHubDB) ~= "table" then return end
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    OxedHubDB.globalSettings.moduleSort = key
    self:RefreshModulesTab()
end

-- ── Showing only some: on, off, new ─────────────────────────────────────────
-- Beside the sort, and on top of the tabs and the search. Kept for the session
-- only: a page that opens days later showing three cards out of ninety, for a
-- choice long forgotten, looks broken.

ModuleAPI.STATES = {
    { key = "all", label = "All modules" },
    { key = "on",  label = "Switched on" },
    { key = "off", label = "Switched off" },
    { key = "new", label = "New and updated" },
}
OxedHub:RegisterLocalizedTable(ModuleAPI.STATES, "label")

ModuleAPI.stateFilter = "all"

function ModuleAPI:GetStateLabel()
    for _, entry in ipairs(self.STATES) do
        if entry.key == self.stateFilter then return entry.label end
    end
    return self.STATES[1].label
end

function ModuleAPI:SetStateFilter(key)
    self.stateFilter = key
    self:RefreshModulesTab()
end

local function InState(mod, state)
    if state == "all" then return true end
    if state == "new" then return ModuleAPI:FreshState(mod) ~= nil end
    -- The same test the card's Active / Disabled line uses.
    local active
    if mod._registered then active = ModuleAPI:IsModuleEnabled(mod.id) else active = mod.isLoaded end
    return (active and true or false) == (state == "on")
end

-- ── Sections ────────────────────────────────────────────────────────────────
-- Headings between the cards; a click folds one away. The two biggest
-- categories are two sections each. A module lands in the section named after
-- its category unless SECTION_OF says otherwise, so a new one always shows.

ModuleAPI.SECTIONS = {
    { key = "fresh",     label = "New and updated" },
    { key = "favorites", label = "Favorites" },
    { key = "combat",    label = "Combat" },
    { key = "bosses",    label = "Bosses & enemy casts" },
    { key = "groups",    label = "Dungeons & groups" },
    { key = "quests",    label = "Quests & Travel" },
    { key = "items",     label = "Bags & Mail" },
    { key = "character", label = "Character" },
    { key = "interface", label = "Interface" },
    { key = "chat",      label = "Chat" },
}
OxedHub:RegisterLocalizedTable(ModuleAPI.SECTIONS, "label")

local SECTION_OF = {
    bosstimers = "bosses", bossalerts = "bosses", bosstrack = "bosses",
    bosshealth = "bosses", trashtimers = "bosses", enemycasts = "bosses",
    partyinterrupts = "bosses",

    addonmanager = "interface", breaktime = "interface", camera = "interface",
    cursor = "interface", framemover = "interface", keepwindowsopen = "interface",
    minimapbuttons = "interface", mouseoverinfo = "interface",
    playerframe = "interface", screenvfx = "interface", soundmuter = "interface",
    unitframes = "interface",
}

-- "Newest first" and "Switched on first" order the whole page, so cutting it
-- into sections would hide the very order that was asked for.
local SECTIONED_SORT = { favorites = true, name = true, nameDesc = true }

local function SectionOf(mod, sortKey)
    if ModuleAPI:FreshState(mod) then return "fresh" end
    if sortKey == "favorites" and ModuleAPI:IsFavorite(mod) then return "favorites" end
    return SECTION_OF[tostring(mod.id):lower()] or mod.category
end

local function CollapsedTable()
    OxedHubDB.globalSettings = OxedHubDB.globalSettings or {}
    local global = OxedHubDB.globalSettings
    if type(global.modulesCollapsed) ~= "table" then global.modulesCollapsed = {} end
    return global.modulesCollapsed
end

local SECTION_HEIGHT = 34

local function SectionHeader(tab, index)
    tab.sectionHeaders = tab.sectionHeaders or {}
    local header = tab.sectionHeaders[index]
    if header then return header end

    header = CreateFrame("Button", nil, tab.scrollChild)
    header:SetSize(962, 26)
    header.arrow = header:CreateTexture(nil, "ARTWORK")
    header.arrow:SetSize(16, 16)
    header.arrow:SetPoint("LEFT", header, "LEFT", 2, 0)
    header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header.text:SetPoint("LEFT", header, "LEFT", 24, 0)
    header.line = header:CreateTexture(nil, "ARTWORK")
    header.line:SetColorTexture(1, 0.82, 0, 0.35)
    header.line:SetHeight(1)
    header.line:SetPoint("BOTTOMLEFT")
    header.line:SetPoint("BOTTOMRIGHT")
    local glow = header:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 0.82, 0, 0.08)
    header:SetScript("OnClick", function(self)
        local collapsed = CollapsedTable()
        collapsed[self.key] = not collapsed[self.key] or nil
        ModuleAPI:RefreshModulesTab()
    end)

    -- On the first heading only: every section at once.
    if index == 1 then
        local all = CreateFrame("Button", nil, header)
        all:SetSize(180, 22)
        all:SetPoint("RIGHT", header, "RIGHT", 0, 0)
        all.label = all:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        all.label:SetPoint("RIGHT", all, "RIGHT", -4, 0)
        all.label:SetTextColor(0.55, 0.78, 1, 1)
        all:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1, 1) end)
        all:SetScript("OnLeave", function(self) self.label:SetTextColor(0.55, 0.78, 1, 1) end)
        all:SetScript("OnClick", function(self)
            local collapsed = CollapsedTable()
            for _, key in ipairs(self.keys) do collapsed[key] = self.fold or nil end
            ModuleAPI:RefreshModulesTab()
        end)
        header.all = all
    end

    tab.sectionHeaders[index] = header
    return header
end

-- Places the headings and works out where each card goes. Takes the sorted
-- modules, returns the ones to draw (folded sections left out), a matching list
-- of { x, y }, and the y below the last row.
--   sectioned  headings wanted at all; with one section there is still none
--   allOpen    searching or filtering: nothing found may hide in a folded one
local function LayoutSections(tab, sorted, sortKey, sectioned, allOpen, grid)
    for _, header in ipairs(tab.sectionHeaders or {}) do header:Hide() end

    local groups, keys = {}, {}
    if sectioned then
        local bySection = {}
        for _, mod in ipairs(sorted) do
            local key = SectionOf(mod, sortKey)
            bySection[key] = bySection[key] or {}
            table.insert(bySection[key], mod)
        end
        for _, section in ipairs(ModuleAPI.SECTIONS) do
            local mods = bySection[section.key]
            if mods then
                groups[#groups + 1] = { key = section.key, label = section.label, mods = mods }
                keys[#keys + 1] = section.key
            end
        end
    end
    local headed = #groups > 1
    if not headed then groups = { { mods = sorted } } end

    local collapsed = CollapsedTable()
    local anyOpen = false
    local shown, places = {}, {}
    local y = grid.startY
    for index, group in ipairs(groups) do
        local folded = headed and not allOpen and collapsed[group.key] or false
        if not folded then anyOpen = true end
        if headed then
            local header = SectionHeader(tab, index)
            header.key = group.key
            header.text:SetText(("%s |cff999999(%d)|r"):format(group.label, #group.mods))
            header.arrow:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up"
                or "Interface\\Buttons\\UI-MinusButton-Up")
            header.arrow:SetShown(not allOpen)
            header:EnableMouse(not allOpen)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", tab.scrollChild, "TOPLEFT", grid.startX, y)
            header:Show()
            -- Room for the tags that stick out above the cards' top edge.
            y = y - SECTION_HEIGHT - (folded and 0 or 6)
        end
        if not folded then
            for i, mod in ipairs(group.mods) do
                local col = (i - 1) % grid.columns
                local row = math.floor((i - 1) / grid.columns)
                shown[#shown + 1] = mod
                places[#places + 1] = { x = grid.startX + col * grid.stepX, y = y - row * grid.stepY }
            end
            y = y - math.ceil(#group.mods / grid.columns) * grid.stepY
        end
    end

    if headed then
        local all = tab.sectionHeaders[1].all
        all.keys = keys
        all.fold = anyOpen
        all.label:SetText(anyOpen and L["Collapse all"] or L["Expand all"])
        all:SetShown(not allOpen)
    end
    return shown, places, y
end

-- ── Search ──────────────────────────────────────────────────────────────────
-- The box at the top of the window filters the cards while the Modules page is
-- open. A card matches when every word typed appears somewhere in its name,
-- its description, its category or the keywords the module declares -- so
-- "repair" finds Auto Vendor although its name never says so, and "auto sell"
-- does not also bring back Auto Quest.
--
-- Keywords come from the registration (keywords = { "repair", "junk" }) or,
-- for an addon that was only discovered, from its .toc:
--   ## X-OxedHub-Keywords: repair, junk, sell

ModuleAPI.searchQuery = nil

local function SearchWords(query)
    if type(query) ~= "string" then return nil end
    local words = {}
    for word in query:lower():gmatch("%S+") do words[#words + 1] = word end
    return #words > 0 and words or nil
end

local function CategoryLabel(key)
    for _, category in ipairs(ModuleAPI.CATEGORIES) do
        if category.key == key then return category.label end
    end
    return ""
end

local function Haystack(mod)
    -- Both the English and the translated description, so a search in
    -- either language finds the module.
    local parts = { mod.name or "", mod.desc or "", OxedHub.T(mod.desc) or "", CategoryLabel(mod.category) }
    local keywords = mod.keywords
    if type(keywords) == "table" then
        for _, word in ipairs(keywords) do parts[#parts + 1] = tostring(word) end
    elseif type(keywords) == "string" then
        parts[#parts + 1] = keywords
    end
    return table.concat(parts, " "):lower()
end

local function Matches(mod, words)
    local haystack = Haystack(mod)
    for _, word in ipairs(words) do
        -- Plain find: a word such as "+" or "." is text to look for here, not a
        -- pattern character.
        if not haystack:find(word, 1, true) then return false end
    end
    return true
end

function ModuleAPI:SetSearch(query)
    self.searchQuery = query
    self:RefreshModulesTab()
end

function ModuleAPI:RefreshModulesTab()
    local tab = OxedHub.UI.contentArea and OxedHub.UI.contentArea.Modules
    if not tab then return end
    
    local scrollChild = tab.scrollChild
    if not scrollChild then return end
    
    -- Only while the page is really on screen: a refresh behind another page
    -- must not call the new modules seen.
    if tab.IsVisible and tab:IsVisible() then self:BeginVisit() end

    -- Clear existing cards
    if not tab.cards then tab.cards = {} end
    for _, card in ipairs(tab.cards) do
        card:Hide()
    end
    
    -- Merge auto-discovered modules with registered ones
    local allModules = AutoDiscoverModules()
    for id, mod in pairs(self.modules) do
        local lowerId = string.lower(id)
        if not allModules[lowerId] then
            allModules[lowerId] = mod
            allModules[lowerId].isLoaded = true
        else
            -- Use registered data if available, but keep isLoaded flag
            allModules[lowerId].icon = mod.icon or allModules[lowerId].icon
            allModules[lowerId].name = mod.name or allModules[lowerId].name
            allModules[lowerId].desc = mod.desc or allModules[lowerId].desc
            allModules[lowerId].version = mod.version or allModules[lowerId].version
            allModules[lowerId].author = mod.author or allModules[lowerId].author
            allModules[lowerId].OnOptionsShow = mod.OnOptionsShow
            -- The registration wins: it is the module's own code speaking,
            -- where the .toc may be older than it.
            if mod.category then allModules[lowerId].category = mod.category end
            if mod.keywords then allModules[lowerId].keywords = mod.keywords end

            -- Registered means it is running inside OxedHub, whatever the
            -- addon list says. A module that moved in from its own folder can
            -- still be found there as a disabled addon, and trusting that
            -- flag showed it as Disabled while it was working.
            allModules[lowerId].id = mod.id
            allModules[lowerId].isLoaded = true
            allModules[lowerId]._registered = true
            allModules[lowerId]._order = mod._order
            allModules[lowerId].updated = mod.updated
            allModules[lowerId].added = mod.added
            allModules[lowerId].inDevelopment = mod.inDevelopment
        end
    end

    -- Every module ends up with a valid category, whichever route it came by.
    for id, mod in pairs(allModules) do
        mod.category = NormalizeCategory(mod.category, mod.id or id)
    end

    -- A module for the other client is never listed: Forever-only ones stay
    -- off the page in Midnight and Midnight-only ones off it in Forever,
    -- whichever route (registration or the addon list) brought them here.
    for id, mod in pairs(allModules) do
        local client = self:GetClient(mod.id or id)
        if (client == "forever" and OxedHub.IsMainline)
            or (client == "midnight" and not OxedHub.IsMainline) then
            allModules[id] = nil
        end
    end

    -- Modules the player left out in the setup wizard are not listed at all.
    if self:HasModulePicks() then
        for id, mod in pairs(allModules) do
            if mod._registered and not self:IsModulePicked(mod.id or id) then
                allModules[id] = nil
            end
        end
    end

    -- Narrow to what the search box asks for, before anything is counted: the
    -- category tabs then show how many matches each holds, and the ones with
    -- none drop out of the strip the same way empty categories always have.
    local words = SearchWords(self.searchQuery)
    local shownModules = allModules
    if words then
        shownModules = {}
        for id, mod in pairs(allModules) do
            if Matches(mod, words) then shownModules[id] = mod end
        end
    end

    -- Then to the chosen state. A search that finds something only outside it
    -- looks past it: "no module matches" about a module that exists is worse.
    local state = self.stateFilter
    if state ~= "all" then
        local inState = {}
        for id, mod in pairs(shownModules) do
            if InState(mod, state) then inState[id] = mod end
        end
        if next(inState) or not words then shownModules = inState end
    end
    local narrowed = (words or state ~= "all") and true or false

    local selected = self:GetSelectedCategory()

    -- While searching or filtering, a tab with no matches is looked past for the moment
    -- rather than switched away from for good: typing must not quietly change
    -- which tab the page opens on next time.
    if narrowed and selected ~= "all" then
        local any = false
        for _, mod in pairs(shownModules) do
            if mod.category == selected or (selected == "favorites" and self:IsFavorite(mod)) then
                any = true
                break
            end
        end
        if not any then selected = "all" end
    end

    self:RebuildCategoryTabs(tab, shownModules, selected)
    -- The tab builder may have fallen back to All when the saved one is empty.
    if not narrowed then selected = self:GetSelectedCategory() end

    -- Said out loud when nothing matches, instead of an empty page.
    if not tab.noMatches then
        tab.noMatches = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        tab.noMatches:SetPoint("TOP", scrollChild, "TOP", 0, -40)
        tab.noMatches:SetWidth(700)
    end
    local noneFound = narrowed and next(shownModules) == nil
    if noneFound then
        tab.noMatches:SetText(words
            and (L["No module matches \"%s\"."]):format(self.searchQuery or "")
            or L["No modules here. Choose \"All modules\" above to see the rest."])
    end
    tab.noMatches:SetShown(noneFound and true or false)

    local cardIndex = 1
    local columns = 3
    local cardWidth = 310
    local cardHeight = 110
    local paddingX = 16
    local paddingY = 16
    local startX = 16
    -- Below the title, the description and the category tabs.
    -- The head is its own frame above the scrolling part now, so the cards
    -- begin at the top of it rather than below a title that scrolled with them.
    local startY = -8
    
    -- Convert to sorted array for consistent display
    local sortedModules = {}
    for id, mod in pairs(shownModules) do
        if selected == "all" or mod.category == selected
            or (selected == "favorites" and self:IsFavorite(mod)) then
            table.insert(sortedModules, mod)
        end
    end
    local sortKey = self:GetSort()
    table.sort(sortedModules, function(a, b)
        -- New and updated modules first, under every order, newest on top.
        local na, nb = self:FreshState(a), self:FreshState(b)
        if (na ~= nil) ~= (nb ~= nil) then return na ~= nil end
        if na and nb then
            local ua, ub = tonumber(a.updated) or 0, tonumber(b.updated) or 0
            if ua ~= ub then return ua > ub end
        end
        -- Only the favourites order pins them; the others are what they say.
        if sortKey == "favorites" then
            local fa, fb = self:IsFavorite(a), self:IsFavorite(b)
            if fa ~= fb then return fa end
        elseif sortKey == "nameDesc" then
            return (a.name or "") > (b.name or "")
        elseif sortKey == "newest" then
            local ua = a.updated or 0
            local ub = b.updated or 0
            if ua ~= ub then return ua > ub end

            -- A module OxedHub only found, and never registered, has no place
            -- in that order and goes last.
            local oa, ob = a._order or 0, b._order or 0
            if oa ~= ob then return oa > ob end
        elseif sortKey == "enabled" then
            local ea = self:IsModuleEnabled(a.id) and a._registered
            local eb = self:IsModuleEnabled(b.id) and b._registered
            if (ea and true or false) ~= (eb and true or false) then return ea and true or false end
        end
        return (a.name or "") < (b.name or "")
    end)
    
    -- The favourites tab is short and hand-picked: no headings there.
    local shown, places, bottomY = LayoutSections(tab, sortedModules, sortKey,
        selected ~= "favorites" and SECTIONED_SORT[sortKey], narrowed, {
            startX = startX, startY = startY, columns = columns,
            stepX = cardWidth + paddingX, stepY = cardHeight + paddingY,
        })

    for i, mod in ipairs(shown) do
        local card = tab.cards[cardIndex]
        if not card then
            card = CreateFrame("Frame", nil, scrollChild, "BackdropTemplate")
            card:SetSize(cardWidth, cardHeight)
            
            card:SetBackdrop({
                bgFile   = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize = 14,
                insets   = { left = 4, right = 4, top = 4, bottom = 4 },
            })
            card:SetBackdropColor(0.1, 0.1, 0.1, 0.8)
            card:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)

            -- Hovering the card opens the preview beside it (ModulePreview.lua).
            -- It closes itself once the mouse is off the card, so the card's
            -- own buttons keep it open and no OnLeave is needed here.
            card:EnableMouse(true)
            card:SetScript("OnEnter", function(self)
                if ModuleAPI.QueuePreview then ModuleAPI:QueuePreview(self) end
            end)

            local icon = card:CreateTexture(nil, "ARTWORK")
            icon:SetSize(40, 40)
            icon:SetPoint("TOPLEFT", card, "TOPLEFT", 15, -15)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            card.icon = icon

            -- The star, on the icon's corner. Same star the sound list uses for
            -- its favourites, so it reads the same wherever it appears: bright
            -- when starred, a faint outline of itself when not.
            local star = CreateFrame("Button", nil, card)
            star:SetSize(18, 18)
            star:SetPoint("CENTER", icon, "TOPLEFT", 2, -2)
            star:SetFrameLevel(card:GetFrameLevel() + 5)
            star.tex = star:CreateTexture(nil, "OVERLAY")
            star.tex:SetAllPoints()
            star.tex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
            star:SetScript("OnClick", function()
                if card.mod then ModuleAPI:ToggleFavorite(card.mod) end
            end)
            star:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(card.mod and ModuleAPI:IsFavorite(card.mod)
                    and L["Remove from favourites"] or L["Add to favourites"])
                GameTooltip:Show()
            end)
            star:SetScript("OnLeave", function() GameTooltip:Hide() end)
            card.star = star
            
            local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 0)
            title:SetPoint("RIGHT", card, "RIGHT", -15, 0)
            title:SetJustifyH("LEFT")
            card.title = title
            
            local status = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            status:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
            status:SetJustifyH("LEFT")
            card.status = status
            
            local desc = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            desc:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -10)
            desc:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -15, 15)
            desc:SetJustifyV("TOP")
            card.desc = desc
            
            -- Options: a gear, as on the modules' own windows.
            local optionsBtn = CreateFrame("Button", nil, card)
            optionsBtn:SetSize(24, 24)
            optionsBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
            optionsBtn.tex = optionsBtn:CreateTexture(nil, "ARTWORK")
            optionsBtn.tex:SetAllPoints()
            local gearAtlas = false
            for _, atlas in ipairs({ "QuestLog-icon-setting", "GM-icon-settings" }) do
                local okA, info = pcall(C_Texture and C_Texture.GetAtlasInfo or function() end, atlas)
                if okA and info then
                    optionsBtn.tex:SetAtlas(atlas)
                    gearAtlas = true
                    break
                end
            end
            if not gearAtlas then optionsBtn.tex:SetTexture("Interface\\Icons\\INV_Misc_Gear_01") end
            optionsBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            optionsBtn:SetScript("OnClick", function()
                if card.mod and card.mod.OnOptionsShow then
                    card.mod.OnOptionsShow(card.mod)
                end
            end)
            optionsBtn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(L["Options"])
                GameTooltip:Show()
            end)
            optionsBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            card.optionsBtn = optionsBtn

            -- Open: the module's own window, for modules that have one
            -- (OnOpen in ModuleAPI:Register). The icon opens it too.
            local function OpenModule()
                local m = card.mod
                if m and m.OnOpen and ModuleAPI:IsModuleEnabled(m.id) then
                    -- Windows shown by this click go above the hub, on top.
                    -- Forbidden frames (the shop, some popups) may not even be
                    -- asked IsShown: skip them.
                    local function Visible(child)
                        if child.IsForbidden and child:IsForbidden() then return false end
                        local ok, shown = pcall(child.IsShown, child)
                        return ok and shown == true
                    end
                    local before = {}
                    for _, child in ipairs({ UIParent:GetChildren() }) do
                        if Visible(child) then before[child] = true end
                    end
                    local ok, err = pcall(m.OnOpen, m)
                    if not ok and OxedHub.Print then OxedHub.Print(tostring(err)) end
                    if not InCombatLockdown() then
                        for _, child in ipairs({ UIParent:GetChildren() }) do
                            if not before[child] and Visible(child)
                                and not child:IsProtected() then
                                pcall(child.SetFrameStrata, child, "DIALOG")
                                pcall(child.SetToplevel, child, true)
                                pcall(child.Raise, child)
                            end
                        end
                    end
                end
            end
            local openBtn = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
            openBtn:SetSize(58, 22)
            openBtn:SetPoint("RIGHT", optionsBtn, "LEFT", -6, 0)
            openBtn:SetText(L["Open"])
            openBtn:SetScript("OnClick", OpenModule)
            card.openBtn = openBtn

            -- The icon as a button: it breathes softly while the module has a
            -- window to open, and glows under the mouse.
            local iconBtn = CreateFrame("Button", nil, card)
            iconBtn:SetAllPoints(icon)
            iconBtn:SetFrameLevel(card:GetFrameLevel() + 2)
            iconBtn:SetScript("OnClick", OpenModule)
            iconBtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            local glow = iconBtn:CreateTexture(nil, "OVERLAY")
            -- The border texture's ring fills only the middle of the file, so
            -- it is drawn at about twice the icon's size to sit around it.
            glow:SetSize(78, 78)
            glow:SetPoint("CENTER", icon, "CENTER", 0, 0)
            glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            glow:SetBlendMode("ADD")
            glow:SetVertexColor(1, 0.8, 0.25)
            glow:SetAlpha(0)
            local pulse = glow:CreateAnimationGroup()
            pulse:SetLooping("BOUNCE")
            local fade = pulse:CreateAnimation("Alpha")
            fade:SetFromAlpha(0.2)
            fade:SetToAlpha(1)
            fade:SetDuration(0.9)
            if fade.SetSmoothing then fade:SetSmoothing("IN_OUT") end
            -- A second ring under it doubles the light at the peak.
            local glow2 = iconBtn:CreateTexture(nil, "OVERLAY")
            glow2:SetSize(78, 78)
            glow2:SetPoint("CENTER", icon, "CENTER", 0, 0)
            glow2:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            glow2:SetBlendMode("ADD")
            glow2:SetVertexColor(1, 0.65, 0.1)
            glow2:SetAlpha(0)
            local pulse2 = glow2:CreateAnimationGroup()
            pulse2:SetLooping("BOUNCE")
            local fade2 = pulse2:CreateAnimation("Alpha")
            fade2:SetFromAlpha(0)
            fade2:SetToAlpha(0.8)
            fade2:SetDuration(0.9)
            if fade2.SetSmoothing then fade2:SetSmoothing("IN_OUT") end
            iconBtn.glow2, iconBtn.pulse2 = glow2, pulse2
            iconBtn.glow, iconBtn.pulse = glow, pulse
            iconBtn:SetScript("OnEnter", function(self)
                if not self.canOpen then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText((L["Open %s"]):format(card.mod and OxedHub.T(card.mod.name) or ""))
                GameTooltip:Show()
            end)
            iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            card.iconBtn = iconBtn

            -- On / off, for modules that run inside OxedHub. An addon that was
            -- only discovered has no switch here: loading or unloading one
            -- takes a reload and belongs to the game's addon list.
            local enableCheck = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
            enableCheck:SetSize(22, 22)
            enableCheck:SetPoint("TOPRIGHT", optionsBtn, "BOTTOMRIGHT", 0, -4)
            enableCheck.text:ClearAllPoints()
            enableCheck.text:SetPoint("RIGHT", enableCheck, "LEFT", -2, 1)
            enableCheck.text:SetFontObject("GameFontHighlightSmall")
            enableCheck.text:SetText(L and rawget(L, "MODULES_ENABLED") or L["Enabled"])
            enableCheck:SetScript("OnClick", function(self)
                local current = card.mod
                if not current or not current._registered then return end
                ModuleAPI:SetModuleEnabled(current.id, self:GetChecked() and true or false)
            end)
            card.enableCheck = enableCheck

            -- An icon: the words would run into the status line in Russian.
            local shareBtn = CreateFrame("Button", nil, card)
            shareBtn:SetSize(20, 20)
            shareBtn:SetPoint("RIGHT", enableCheck.text, "LEFT", -6, 0)
            shareBtn:SetNormalTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
            shareBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            shareBtn:SetScript("OnClick", function()
                if card.mod and OxedHub.Share then OxedHub.Share:ShowModuleShare(card.mod) end
            end)
            shareBtn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(L["Share settings"])
                GameTooltip:AddLine(L["Copy them as a string, post them in chat, or import someone else's."], 1, 1, 1, true)
                GameTooltip:Show()
            end)
            shareBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            card.shareBtn = shareBtn

            -- NEW / UPDATED, sitting on the card's top edge.
            local fresh = CreateFrame("Frame", nil, card)
            fresh:SetFrameLevel(card:GetFrameLevel() + 6)
            fresh:SetHeight(16)
            fresh:SetPoint("BOTTOMLEFT", card, "TOPLEFT", 12, -8)
            fresh.bg = fresh:CreateTexture(nil, "BACKGROUND")
            fresh.bg:SetAllPoints()
            fresh.text = fresh:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fresh.text:SetPoint("CENTER")
            fresh:Hide()
            card.fresh = fresh

            -- Which client the module is for, on the top edge at the right.
            local clientTag = CreateFrame("Frame", nil, card)
            clientTag:SetFrameLevel(card:GetFrameLevel() + 6)
            clientTag:SetHeight(16)
            clientTag:SetPoint("BOTTOMRIGHT", card, "TOPRIGHT", -12, -8)
            clientTag.bg = clientTag:CreateTexture(nil, "BACKGROUND")
            clientTag.bg:SetAllPoints()
            clientTag.text = clientTag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            clientTag.text:SetPoint("CENTER")
            clientTag:EnableMouse(true)
            clientTag:SetScript("OnEnter", function(self)
                local c = self.client
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if c == "midnight" then
                    GameTooltip:SetText(L["Midnight only"])
                    GameTooltip:AddLine(L["Works in the main game (Midnight). Not available in WoW Forever."], 1, 1, 1, true)
                elseif c == "forever" then
                    GameTooltip:SetText(L["WoW Forever only"])
                    GameTooltip:AddLine(L["Works in WoW Forever. Not available in the main game (Midnight)."], 1, 1, 1, true)
                else
                    GameTooltip:SetText(L["Both clients"])
                    GameTooltip:AddLine(L["Works in the main game (Midnight) and in WoW Forever."], 1, 1, 1, true)
                end
                GameTooltip:Show()
            end)
            clientTag:SetScript("OnLeave", function() GameTooltip:Hide() end)
            card.clientTag = clientTag

            tab.cards[cardIndex] = card
        end
        
        card.mod = mod

        if self:IsFavorite(mod) then
            card.star.tex:SetVertexColor(1, 1, 1, 1)
            card.star.tex:SetDesaturated(false)
        else
            card.star.tex:SetVertexColor(0.6, 0.6, 0.6, 0.45)
            card.star.tex:SetDesaturated(true)
        end
        
        card.icon:SetTexture(mod.icon or "Interface\\Icons\\inv_misc_questionmark")
        card.title:SetText(mod.name or mod.id)
        
        -- A built-in module is active when its own setting says so; a found
        -- addon is active when the game has loaded it.
        local active
        if mod._registered then
            active = self:IsModuleEnabled(mod.id)
            card.enableCheck:SetChecked(active)
            card.enableCheck:Show()
            card.shareBtn:Show()
        else
            active = mod.isLoaded
            card.enableCheck:Hide()
            card.shareBtn:Hide()
        end

        if active then
            card.status:SetText(L["|cff00ff00Active|r - v"] .. (mod.version or "1.0"))
            card:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
            card.icon:SetDesaturated(false)
        else
            card.status:SetText(L["|cffff0000Disabled|r - v"] .. (mod.version or "1.0"))
            card:SetBackdropBorderColor(0.3, 0.1, 0.1, 1)
            card.icon:SetDesaturated(true)
        end
        
        -- A module marked inDevelopment keeps its tag and border for good:
        -- unlike NEW / UPDATED, opening the page does not clear it.
        local state = self:FreshState(mod)
        if mod.inDevelopment then
            card.fresh.text:SetText(L["IN DEVELOPMENT"])
            card.fresh:SetWidth((card.fresh.text:GetStringWidth() or 80) + 14)
            card.fresh.bg:SetColorTexture(0.45, 0.2, 0.7, 0.95)
            card:SetBackdropBorderColor(0.7, 0.4, 1, 1)
            card.fresh:Show()
        elseif state then
            local new = state == "new"
            card.fresh.text:SetText(new and L["NEW"] or L["UPDATED"])
            card.fresh:SetWidth((card.fresh.text:GetStringWidth() or 30) + 14)
            if new then
                card.fresh.bg:SetColorTexture(0.1, 0.55, 0.1, 0.95)
                card:SetBackdropBorderColor(0.25, 1, 0.25, 1)
            else
                card.fresh.bg:SetColorTexture(0.65, 0.45, 0, 0.95)
                card:SetBackdropBorderColor(1, 0.82, 0, 1)
            end
            card.fresh:Show()
        else
            card.fresh:Hide()
        end

        -- Only built-in modules have a known client; a found addon gets none.
        -- Modules for both clients (most of them) carry no tag: on every card
        -- it took too much room and said nothing. Only the exclusive ones show.
        local client = mod._registered and self:GetClient(mod)
        if client and client ~= "both" then
            local tag = self.CLIENT_TAGS[client]
            card.clientTag.client = client
            card.clientTag.text:SetText(L[tag.text])
            card.clientTag:SetWidth((card.clientTag.text:GetStringWidth() or 60) + 14)
            card.clientTag.bg:SetColorTexture(tag.r, tag.g, tag.b, 0.95)
            card.clientTag:Show()
        else
            card.clientTag:Hide()
        end

        -- ⚠ The card has a fixed height and no ellipsis handling, so a long
        -- desc is cut off mid-word with no sign that anything is missing. Keep
        -- desc in ModuleAPI:Register to roughly 100 characters; anything longer
        -- belongs in the module's options window, via AddNote.
        card.desc:SetText(OxedHub.T(mod.desc) or "")
        
        if mod.OnOptionsShow then
            card.optionsBtn:Show()
        else
            card.optionsBtn:Hide()
        end

        -- Open and the breathing icon only while the module is on and has a
        -- window of its own.
        local canOpen = (mod._registered and mod.OnOpen and active) and true or false
        card.openBtn:SetShown(canOpen)
        card.iconBtn.canOpen = canOpen
        card.iconBtn:EnableMouse(canOpen)
        -- No breathing: the Open button already says the window is there.
        do
            card.iconBtn.pulse:Stop()
            card.iconBtn.pulse2:Stop()
            card.iconBtn.glow:SetAlpha(0)
            card.iconBtn.glow2:SetAlpha(0)
        end
        
        -- Cards are reused, so a card that sat elsewhere last time must lose
        -- its old anchor or it stretches between the two positions.
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", places[i].x, places[i].y)
        card:Show()

        cardIndex = cardIndex + 1
    end

    -- Tall enough to scroll to the last row once a category has more modules
    -- than fit on the page.
    local scroll = tab.scrollFrame
    local needed = -bottomY + 16
    scrollChild:SetHeight(math.max(scroll and scroll:GetHeight() or 480, needed))

    -- A category with fewer modules than the last one is shorter, and a page
    -- left scrolled past its own end shows nothing at all.
    if scroll then
        local limit = math.max(0, scrollChild:GetHeight() - scroll:GetHeight())
        if scroll:GetVerticalScroll() > limit then scroll:SetVerticalScroll(limit) end
    end
end
