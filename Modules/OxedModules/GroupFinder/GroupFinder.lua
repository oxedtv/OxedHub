-- ============================================================================
-- Group Finder, file 6 of 6: the window, the button beside the game's own, the
-- two cards on screen, the word on entering a zone, events, options and the
-- registration.
-- The file list and the rules are at the top of GroupFinderData.lua.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer
local GF = OxedHub.GroupFinder
-- Updated with the game running: the files before this one are new, and a reload
-- may not load them. Then there is no module until the game is started again,
-- instead of an error that stops everything after it.
if not (GF and GF._private and GF._private.BuildWhispers) then return end
local Private = GF._private

local K, DEFAULTS, ROLES = Private.K, Private.DEFAULTS, Private.ROLES
local On, Tell, Say = Private.On, Private.Tell, Private.Say
local IsSecret, Call, Ask = Private.IsSecret, Private.Call, Private.Ask
local ClassColoured, ShortName, RoleMark = Private.ClassColoured, Private.ShortName, Private.RoleMark
local InGroup, DungeonsOf = Private.InGroup, Private.DungeonsOf
local NewText = Private.NewText

local GF_ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"

local settings
Private.OnSettings(function(s) settings = s end)

local ShowOptions            -- forward, the gear is built before it

-- ── The window ──────────────────────────────────────────────────────────────

local window
local pages = {}             -- { key, icon, title, Build, tab, frame }
local current = "find"
local ticker

-- How many whispers wait unread, on their tab.
local function DrawTabs()
    if not window then return end
    local _, unseen = Private.Whispers()
    for _, p in ipairs(pages) do
        if p.key == "whispers" then p.tab:SetCount(unseen) end
    end
end

local function ShowPage(key)
    current = key
    for _, p in ipairs(pages) do
        p.tab:SetActive(p.key == key)
        p.frame:SetShown(p.key == key)
    end
    DrawTabs()               -- opening the Whispers page has read them
end

-- The old version kept the roles as filters of the list. They were the
-- player's wish once, so they fill in for roles the game does not know yet.
local function OldRoles()
    local known = Private.MyRoles() ~= nil
    for key, role in pairs({ roleTank = "TANK", roleHealer = "HEALER", roleDamage = "DAMAGER" }) do
        if settings[key] and not known and Private.ClassRoles()[role] then Private.SetMyRole(role, true) end
        settings[key] = nil
    end
    settings.roleAuto, settings.show = nil, nil
end

local function CreateWindow()
    -- Where the old, smaller window stood: its top left corner.
    if settings.windowX and settings.windowY and not settings.winPoint then
        settings.winPoint, settings.winX, settings.winY = "TOPLEFT", settings.windowX, settings.windowY - UIParent:GetHeight()
    end
    settings.windowX, settings.windowY = nil, nil

    window = OxedHub:PageWindow({
        name = "OxedHubGroupFinderFrame",
        title = L["Group Finder"], icon = GF_ICON,
        width = 920, height = 670,
        config = settings, prefix = "win",
        onGear = function() ShowOptions() end,
    })
    pages = {
        { key = "find", icon = "INV_Misc_Spyglass_02", title = L["Find"], Build = Private.BuildFind },
        { key = "post", icon = "INV_Misc_Note_01", title = L["Post"], Build = Private.BuildPost },
        { key = "whispers", icon = "INV_Letter_02", title = L["Whispers"], Build = Private.BuildWhispers },
    }
    for i, p in ipairs(pages) do
        p.tab = OxedHub:PageTab(window, i, "Interface\\Icons\\" .. p.icon, p.title, function() ShowPage(p.key) end)
        p.frame = CreateFrame("Frame", nil, window)
        p.frame:SetPoint("TOPLEFT", window.paper, "TOPLEFT", 12, -12)
        p.frame:SetPoint("BOTTOMRIGHT", window.paper, "BOTTOMRIGHT", -12, 12)
        p.frame:SetFrameLevel(window.paper:GetFrameLevel() + 2)
        p.frame:Hide()
        -- A page that fails to build is reported, and the others still work.
        local ok, problem = pcall(p.Build, p.frame)
        if not ok then print("|cff00ccffOxedHub|r Group Finder: " .. tostring(problem)) end
    end
    window:SetScript("OnShow", function()
        Private.EnsureCategory()
        OldRoles()
        Private.GuessRole()
        ShowPage(current)
        -- Ages count up while the window is open.
        if not ticker and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(5, function()
                Private.DrawPost()
                Private.DrawWhispers()
            end)
        end
    end)
    window:SetScript("OnHide", function()
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
end

-- ⚠ From a click or a key press only: it asks the game for its listings.
local function Open(key)
    if not Private.IsRunning() then
        Say(L["Group Finder is switched off. Switch it on in the Modules page."])
        return
    end
    if not window then CreateWindow() end
    if key then current = key end
    if window:IsShown() then ShowPage(current) else window:Show() end
    window:Raise()
    Private.SearchIfStale()
end

local function Toggle()
    if window and window:IsShown() then window:Hide() else Open() end
end

function GF:IsOn() return Private.IsRunning() end
function GF:Open() Open("find") end

-- Opens the list on one dungeon: its name, and its instance map id where the
-- caller knows it. False when the game's finder does not have it.
-- ⚠ From a click only.
function GF:OpenFor(name, map)
    if not Private.IsRunning() then
        Open()
        return false
    end
    local words = Private.Words(type(name) == "string" and name or "")
    local wanted = {}
    for _, dungeon in ipairs(Private.FindDungeons(words)) do wanted[dungeon] = true end
    for _, category in ipairs(Private.GetCategories()) do
        -- One wing of a dungeon is listed by itself, so a listing of exactly
        -- this name comes before everything else of the same dungeon.
        local ids, named = {}, {}
        for _, activity in ipairs(Private.GetActivities(category.id)) do
            if #words > 2 and Private.Words(Private.ActivityName(activity.id)):find(words, 1, true) then
                named[#named + 1] = activity.id
            end
            for _, dungeon in ipairs(DungeonsOf(activity.id)) do
                if wanted[dungeon] or (map and dungeon.map == map) then
                    ids[#ids + 1] = activity.id
                    break
                end
            end
        end
        if #named > 0 then ids = named end
        if #ids > 0 then
            settings.categoryID = category.id
            Private.ClearPicks(category.id)
            for _, id in ipairs(ids) do Private.SetPicked(id, true) end
            Open("find")
            Private.DrawFind()
            return true
        end
    end
    Say(L["The game's group finder has no entry for %s."]:format(tostring(name)))
    return false
end

-- ── A button beside the game's own window ───────────────────────────────────
-- The game's Looking For Group window must not be touched: a child of ours, a
-- hook or a call into it taints it and its searches break until a reload. So
-- this button belongs to UIParent, and a slow watch only READS where the
-- game's window is and puts the button above its top right corner. Every read
-- is in pcall: this client can hand out frames that throw on any question.

local HOST_CHECK = 0.2
local hostButton
local hostWatch = CreateFrame("Frame")
local hostElapsed = 0

local function HostCorner()
    local ok, right, top, scale = pcall(function()
        local host = LFGParentFrame
        if not host or (host.IsForbidden and host:IsForbidden()) or not host:IsShown() then return nil end
        return host:GetRight(), host:GetTop(), host:GetEffectiveScale()
    end)
    if not ok or type(right) ~= "number" or type(top) ~= "number" then return nil end
    if IsSecret(right) or IsSecret(top) or IsSecret(scale) then return nil end
    return right, top, (type(scale) == "number" and scale > 0) and scale or 1
end

local function UpdateHostButton()
    local right, top, scale
    if Private.IsRunning() and settings.gameButton then right, top, scale = HostCorner() end
    if not right then
        if hostButton then hostButton:Hide() end
        return
    end
    if not hostButton then
        hostButton = CreateFrame("Button", "OxedHubGroupFinderGameButton", UIParent, "UIPanelButtonTemplate")
        hostButton:SetSize(170, 22)
        hostButton:SetFrameStrata("HIGH")
        hostButton:SetClampedToScreen(true)
        hostButton:SetText(L["Oxed Group Finder"])
        hostButton:SetScript("OnClick", function() Open() end)
        Private.Tip(hostButton, L["Oxed Group Finder"], L["The game's listings and group posts from chat in one list, with filters."])
    end
    local ui = UIParent:GetEffectiveScale()
    if type(ui) ~= "number" or ui <= 0 then ui = 1 end
    local x, y = right * scale / ui, top * scale / ui
    if hostButton.x ~= x or hostButton.y ~= y then
        hostButton.x, hostButton.y = x, y
        hostButton:ClearAllPoints()
        hostButton:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", x - 36, y + 1)
    end
    hostButton:Show()
end

local function WatchHost(on)
    if on then
        hostWatch:SetScript("OnUpdate", function(_, elapsed)
            hostElapsed = hostElapsed + elapsed
            if hostElapsed < HOST_CHECK then return end
            hostElapsed = 0
            UpdateHostButton()
        end)
    else
        hostWatch:SetScript("OnUpdate", nil)
        if hostButton then hostButton:Hide() end
    end
end

-- ── The cards ───────────────────────────────────────────────────────────────
-- Two small pages on screen: who is inviting me, and a new post for a dungeon
-- I ticked. Both can be dragged, close by themselves, and wait while the mouse
-- is on them.

local function NewCard(name, width, key, x, y)
    local card = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:Hide()
    card:SetSize(width, 100)
    card:SetFrameStrata("DIALOG")
    card:SetClampedToScreen(true)
    card:EnableMouse(true)
    card:SetMovable(true)
    card:RegisterForDrag("LeftButton")
    card:SetScript("OnDragStart", card.StartMoving)
    card:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        settings[key .. "X"], settings[key .. "Y"] = self:GetLeft(), self:GetTop()
    end)
    card:SetScript("OnMouseUp", function(self, mouse)
        if mouse == "RightButton" then self:Hide() end
    end)
    OxedHub:Parchment(card)
    local close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() card:Hide() end)

    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(34, 34)
    card.icon:SetPoint("TOPLEFT", 12, -12)
    card.title = NewText(card, "GameFontNormal")
    card.title:SetPoint("TOPLEFT", 54, -13)
    card.title:SetPoint("TOPRIGHT", -28, -13)
    card.where = NewText(card, "GameFontHighlightSmall")
    card.where:SetPoint("TOPLEFT", 54, -30)
    card.where:SetPoint("TOPRIGHT", -14, -30)
    card.text = NewText(card, "GameFontHighlightSmall", width - 28)
    card.text:SetPoint("TOPLEFT", 14, -54)
    card.text:SetWordWrap(true)
    if card.text.SetSpacing then card.text:SetSpacing(2) end

    function card:Place()
        self:ClearAllPoints()
        if settings[key .. "X"] and settings[key .. "Y"] then
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", settings[key .. "X"], settings[key .. "Y"])
        else
            self:SetPoint("TOP", UIParent, "TOP", x, y)
        end
    end
    function card:ShowFor(seconds)
        self.untilWhen = GetTime() + seconds
        self:Show()
    end
    card:SetScript("OnUpdate", function(self)
        if self.untilWhen and GetTime() > self.untilWhen and not self:IsMouseOver() then self:Hide() end
    end)
    return card
end

local function CardIcon(card, entry)
    card.icon:SetTexCoord(0, 1, 0, 1)
    if entry.isSolo then
        Private.ClassTexture(card.icon, entry.classFile)
        return
    end
    local dungeon = entry.source == "chat" and entry.dungeons[1]
        or entry.activityIDs and entry.activityIDs[1] and DungeonsOf(entry.activityIDs[1])[1]
    if dungeon then
        card.icon:SetTexture(Private.DungeonArt(dungeon))
    else
        card.icon:SetTexture(GF_ICON)
        card.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
end

-- When the player inviting me is in the listings of the last search, or posted
-- in chat, this says what the group is for and who is in it.

local inviteCard

local function HideInviteCard()
    if inviteCard then inviteCard:Hide() end
end

local function ShowInviteCard(name)
    if not settings.inviteCard or IsSecret(name) or type(name) ~= "string" then return end
    local entry = Private.RememberedLeader(name) or Private.PostBy(name)
    if not entry then return end
    local card = inviteCard
    if not card then
        card = NewCard("OxedHubGroupFinderInvite", 320, "card", 342, -170)
        inviteCard = card
    end
    CardIcon(card, entry)
    card.title:SetText(L["%s invites you"]:format(ClassColoured(ShortName(entry.name or name), entry.classFile)))
    card.where:SetText(Private.WhereText(entry, 3))
    local lines = {}
    if entry.comment and entry.comment ~= "" then lines[#lines + 1] = entry.comment end
    if entry.source == "native" then
        for i, member in ipairs(entry.members) do
            if i > 10 then break end
            lines[#lines + 1] = RoleMark(member.role) .. " " .. ClassColoured(member.name or "?", member.classFile)
                .. (member.level and ("  " .. member.level) or "")
                .. ((member.spec and member.spec ~= "") and ("  |cff999999" .. member.spec .. "|r") or "")
        end
        local open = Private.OpenRoles(entry)
        if open then lines[#lines + 1] = L["Room for"] .. ": " .. open end
    else
        lines[#lines + 1] = "|cff66ccff" .. L["From chat"] .. "|r"
    end
    card.text:SetText(table.concat(lines, "\n"))
    card:SetHeight((card.text:GetStringHeight() or 0) + 70)
    card:Place()
    card:ShowFor(K.INVITE_CARD_TIME)
end

-- A new post in chat for a dungeon I ticked, with the button to answer it.

local postCard
local lastAlert = -1000
local heldAlert              -- the last one that came in a fight

-- Is it what I am looking for? Ticked, the right way round, and my role.
local function Interests(entry)
    if #entry.dungeons == 0 then return false end
    local players = Private.Mode() == "players"
    if players ~= (entry.isSolo == true) then return false end
    if Private.GroupIsFull() or (InGroup() and not Private.CanInvite()) then return false end
    if Private.RoleFit(entry, Private.MyRoles(), (Private.NeededRoles())) == false then return false end
    if entry.classFile and entry.isSolo and settings.hiddenClasses[entry.classFile] then return false end
    for _, id in ipairs(settings.picks) do
        for _, dungeon in ipairs(DungeonsOf(id)) do
            for _, named in ipairs(entry.dungeons) do
                if named == dungeon then return true end
            end
        end
    end
    return false
end

local function ShowPostCard(entry)
    local card = postCard
    if not card then
        card = NewCard("OxedHubGroupFinderPost", 340, "postCard", 0, -170)
        postCard = card
        card.action = OxedHub:PageButton(card, 112, "", function(self)
            if self.run then self.run() end
            card:Hide()
        end)
        card.action:SetPoint("BOTTOMLEFT", 12, 12)
        card.whisper = OxedHub:PageButton(card, 90, L["Whisper"], function()
            if card.entry then Private.OpenWhisper(card.entry.name) end
            card:Hide()
        end)
        card.whisper:SetPoint("LEFT", card.action, "RIGHT", 4, 0)
        card.list = OxedHub:PageButton(card, 104, L["Open the list"], function()
            card:Hide()
            Open("find")
        end)
        card.list:SetPoint("LEFT", card.whisper, "RIGHT", 4, 0)
    end
    card.entry = entry
    CardIcon(card, entry)
    local who = ClassColoured(ShortName(entry.name), entry.classFile)
    card.title:SetText(entry.isSolo and L["%s looks for a group"]:format(who) or L["%s looks for players"]:format(who))
    card.where:SetText(Private.WhereText(entry, 3))
    card.text:SetText(entry.comment or "")
    local label, run, about = Private.RowAction(entry)
    card.action:SetText(label or "")
    card.action.run = run
    card.action:SetEnabled(run ~= nil)
    if not card.action.tipped then
        card.action.tipped = true
        Private.Tip(card.action, function(self) return self:GetText() end, function(self) return self.about end)
    end
    card.action.about = about
    card:SetHeight((card.text:GetStringHeight() or 0) + 104)
    card:Place()
    card:ShowFor(K.POST_CARD_TIME)
end

local function Alert(entry)
    if not settings.alertChat or (window and window:IsShown()) then return end
    if Ask(IsInInstance) == true or not Interests(entry) then return end
    if settings.alertCard and InCombatLockdown() then
        heldAlert = entry
        return
    end
    local now = GetTime()
    if now - lastAlert < K.ALERT_GAP then return end
    lastAlert = now
    if settings.alertCard then
        ShowPostCard(entry)
    else
        Say(L["%s: %s. /oxlfg to open the list."]:format(ClassColoured(ShortName(entry.name), entry.classFile), Private.WhereText(entry, 3)))
    end
    Private.PlaySoundSetting(settings.alertSound)
end

On("newpost", function(entry) pcall(Alert, entry) end)

local function AfterCombat()
    local entry = heldAlert
    heldAlert = nil
    if entry and GetTime() - entry.last < K.ALERT_KEEP then pcall(Alert, entry) end
end

-- ── A word on entering a zone ───────────────────────────────────────────────
-- Which dungeons have their door in which zone. On entering one, a chat line
-- counts the groups and players already known for it: from the last search
-- and from chat. It never starts a search (that needs a click).

local ZONE_DUNGEONS = {
    ["Orgrimmar"] = { "Ragefire Chasm" },
    ["Ironforge"] = { "Hall of Thanes" },
    ["Tirisfal Glades"] = { "Ruins of Lordaeron", "Scarlet Monastery" },
    ["The Barrens"] = { "Wailing Caverns", "Razorfen Kraul", "Razorfen Downs" },
    ["Westfall"] = { "The Deadmines" },
    ["Silverpine Forest"] = { "Shadowfang Keep" },
    ["Ashenvale"] = { "Blackfathom Deeps" },
    ["Stormwind City"] = { "The Stockade" },
    ["Wetlands"] = { "Excavation Site" },
    ["Alterac Mountains"] = { "City of Dalaran" },
    ["Dun Morogh"] = { "Gnomeregan" },
    ["Stranglethorn Vale"] = { "The Drowned City", "Zul'Gurub" },
    ["Riverglades"] = { "Krol'dok Stronghold" },
    ["Badlands"] = { "Uldaman" },
    ["Tanaris"] = { "Zul'Farrak" },
    ["Desolace"] = { "Maraudon" },
    ["Dustwallow Marsh"] = { "Alcaz Prison", "Onyxia's Lair" },
    ["Swamp of Sorrows"] = { "Sunken Temple" },
    ["Searing Gorge"] = { "Blackrock Depths", "Lower Blackrock Spire", "Upper Blackrock Spire" },
    ["Burning Steppes"] = { "Blackrock Depths", "Lower Blackrock Spire", "Upper Blackrock Spire" },
    ["Azshara"] = { "Blackmaw Hold" },
    ["Feralas"] = { "Dire Maul" },
    ["Western Plaguelands"] = { "Scholomance" },
    ["Eastern Plaguelands"] = { "Stratholme" },
    ["Un'Goro Crater"] = { "Shaper's Terrace" },
}

local lastZone

local function CheckZone()
    if not settings.zoneNotice then return end
    local zone = Call(GetRealZoneText)
    if IsSecret(zone) or type(zone) ~= "string" then return end
    local names = ZONE_DUNGEONS[zone]
    if not names then
        lastZone = nil
        return
    end
    if lastZone == zone then return end       -- once per visit
    lastZone = zone
    local groups, players = {}, {}
    local function Count(entry, dungeons)
        if entry.delisted or entry.hasSelf then return end
        local to = entry.isSolo and players or groups
        for _, dungeon in ipairs(dungeons) do to[dungeon.name] = (to[dungeon.name] or 0) + 1 end
    end
    for _, entry in ipairs(Private.EachResult()) do
        local once, about = {}, {}
        for _, id in ipairs(entry.activityIDs) do
            for _, dungeon in ipairs(DungeonsOf(id)) do
                if not once[dungeon] then
                    once[dungeon] = true
                    about[#about + 1] = dungeon
                end
            end
        end
        Count(entry, about)
    end
    for _, entry in pairs(Private.EachPost()) do Count(entry, entry.dungeons) end
    local parts = {}
    for _, name in ipairs(names) do
        local g, p = groups[name] or 0, players[name] or 0
        if g + p > 0 then parts[#parts + 1] = L["%s: groups %d, players %d"]:format(name, g, p) end
    end
    if #parts > 0 then
        Say(table.concat(parts, ", ") .. ". " .. L["/oxlfg opens the list."])
    end
end

-- ── Events ──────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")

On("whispers", function()
    Private.DrawWhispers()       -- marks them read when its page is open
    DrawTabs()
end)

local HANDLERS = {
    -- The ninth value of a channel line is the channel's name, the twelfth the
    -- sender's GUID.
    CHAT_MSG_CHANNEL = function(text, author, ...)
        pcall(Private.OnChatLine, text, author, (select(7, ...)), (select(10, ...)))
    end,
    CHAT_MSG_YELL = function(text, author, ...)
        pcall(Private.OnChatLine, text, author, nil, (select(10, ...)))
    end,
    CHAT_MSG_WHISPER = function(text, author, ...)
        pcall(Private.OnWhisper, text, author, (select(10, ...)))
    end,
    CHAT_MSG_SYSTEM = function(text) pcall(Private.OnSystemLine, text) end,

    LFG_LIST_SEARCH_RESULTS_RECEIVED = function()
        Private.SearchDone(true)
        Tell("listnow")
    end,
    LFG_LIST_SEARCH_FAILED = function()
        Private.SearchDone(false)
        Tell("listnow")
    end,
    LFG_LIST_SEARCH_RESULT_UPDATED = function(id)
        if Private.UpdateResult(id) then Tell("list") end
    end,
    LFG_LIST_AVAILABILITY_UPDATE = function()
        Private.ForgetActivities()
        Tell("list")
    end,
    LFG_LIST_ACTIVE_ENTRY_UPDATE = function(created) Private.ListingChanged(created) end,
    LFG_LIST_ENTRY_CREATION_FAILED = function()
        Say(L["The game refused the listing."])
        Tell("listing")
    end,
    LFG_LIST_ENTRY_EXPIRED_TIMEOUT = function()
        Say(L["Your listing ran out. List yourself again to stay visible."])
        Tell("listing")
    end,
    LFG_LIST_ROLE_UPDATE = function()
        Tell("listing")
        Tell("list")
    end,

    GROUP_ROSTER_UPDATE = function()
        if InGroup() then HideInviteCard() end
        Private.GroupChanged()
        Tell("listing")
        Tell("list")
    end,
    PARTY_INVITE_REQUEST = function(name) pcall(ShowInviteCard, name) end,
    PARTY_INVITE_CANCEL = HideInviteCard,

    PLAYER_LEVEL_UP = function()
        Private.ForgetActivities()
        Tell("list")
    end,
    PLAYER_REGEN_ENABLED = AfterCombat,
    ZONE_CHANGED_NEW_AREA = function() pcall(CheckZone) end,
    CHANNEL_UI_UPDATE = function() Tell("channels") end,
}

events:SetScript("OnEvent", function(_, event, ...)
    if Private.IsRunning() and HANDLERS[event] then HANDLERS[event](...) end
end)

-- ── Options ─────────────────────────────────────────────────────────────────

local optionsWindow, minimapIcon
local MinimapIcon

local function Redraw() Tell("listnow", true) end

ShowOptions = function()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end
    if not optionsWindow then
        local w = API:CreateOptionsWindow("Group Finder", 460, 520)
        optionsWindow = w
        w:AddCheckbox(settings, "showChat", "Show group posts from chat in the list", nil, Redraw)
        w:AddSlider(settings, "chatMinutes", "A chat post stays for, minutes", 2, 30, 1, "%s: %d", Redraw)
        w:AddCheckbox(settings, "hideDelisted", "Hide listings that were taken down", nil, Redraw)
        w:AddCheckbox(settings, "hideDeclined", "Hide groups that declined your request", nil, Redraw)
        w:AddSlider(settings, "levelNear", "Levels above or below mine in the level filter", 1, 10, 1, "%s: %d", Redraw)
        w:AddCheckbox(settings, "inviteCard", "Show the group's details when a listed player invites me")
        w:AddCheckbox(settings, "alertChat", "Tell me about a new chat post for a ticked dungeon", nil, Redraw)
        w:AddCheckbox(settings, "alertCard", "Show it as a card on screen, not as a chat line",
            "The card has the button to answer on it. In a fight it waits until the fight is over.")
        w:AddSoundPicker(settings, "alertSound", "Sound for that post")
        w:AddSoundPicker(settings, "whisperSound", "Sound when someone whispers me")
        w:AddCheckbox(settings, "zoneNotice", "Tell me in chat when a zone I enter has groups for its dungeon",
            "Counts the groups and players already known from your last search and from chat. It never searches by itself.")
        w:AddCheckbox(settings, "network", "Join the Group Finder network",
            "A hidden chat channel shared by everyone who runs this module. A post you send from the Post page reaches them in every zone, and theirs reach you. Nothing shows in your chat windows.",
            function() Private.ApplyNet() end)
        w:AddCheckbox(settings, "gameButton", "Show a button on the game's Looking For Group window",
            "A button above the game's own window that opens this list. The game's window itself is left alone.")
        w:AddCheckbox(settings, "minimapButton", "Show minimap button", nil, function()
            local icon = MinimapIcon()
            if icon then icon:Apply(true) end
        end)
        local unhide = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        unhide:SetSize(250, 22)
        unhide:SetPoint("TOPLEFT", w, "TOPLEFT", 18, w.cursorY - 4)
        unhide:SetText(L["Show hidden players again"])
        unhide:SetScript("OnClick", function()
            wipe(settings.hidden)
            Private.ForgetDeclined()
            Redraw()
        end)
        w.cursorY = w.cursorY - 32
        w:AddNote("The game only answers a search started by a click. So the list asks again by itself when you click something in the window and it is older than half a minute. Posts from chat arrive on their own, from the channels you are in. The game's group finder opens at level 10; chat posts work at any level.")
        w:SetHeight(math.max(200, 16 - w.cursorY))
    end
    optionsWindow:Show()
end

MinimapIcon = function()
    if minimapIcon or not settings then return minimapIcon end
    local API = OxedHub.ModuleAPI
    minimapIcon = API and API.MinimapButton and API:MinimapButton({
        key = "groupfinder", label = L["Group Finder"], icon = GF_ICON, config = settings,
        hint = L["Click: the list. Right-click: options."],
        onClick = function(mouse)
            if mouse == "RightButton" then ShowOptions() else Toggle() end
        end,
    })
    return minimapIcon
end

-- The game reads this name while the files load, before any translation.
BINDING_NAME_OXEDHUB_GROUPFINDER_TOGGLE = (GetLocale and GetLocale() == "ruRU")
    and "Поиск группы" or "Open Group Finder"
function OxedHub_GroupFinderToggle()
    if settings then Toggle() end
end

-- ── Registration ────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- Built for WoW Forever's group finder. The main game's is another thing
    -- with another API, so there the module does not exist at all.
    if OxedHub.IsMainline then return end

    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.groupfinder
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.groupfinder = config
    end
    Private.Bind(config)

    SLASH_OXEDHUBGROUPFINDER1 = "/oxlfg"
    SlashCmdList.OXEDHUBGROUPFINDER = function(msg)
        msg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if msg == "options" then ShowOptions() else Toggle() end
    end

    if not OxedHub.ModuleAPI then return end

    OxedHub.ModuleAPI:Register({
        id       = "groupfinder",
        name     = "Group Finder",
        version  = "2.0.0",
        updated  = 20270101,  -- rebuilt: dungeons with counts, one button to join
        added    = 20261111,
        inDevelopment = true,
        author   = "Oxed",
        category = "groups",
        keywords = { "lfg", "lfm", "group", "finder", "dungeon", "party", "looking", "tank", "healer", "chat", "forever" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "Groups from the game's finder and from chat in one list, and one button to join. /oxlfg",
        icon     = GF_ICON,

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,
        OnOpen = function() Toggle() end,

        OnEnable = function(_, cfg)
            if cfg ~= settings then Private.Bind(cfg) end
            Private.ClaimPicks()
            Private.SetRunning(true)
            Private.GroupChanged()
            WatchHost(true)
            Private.StartNet()
            local icon = MinimapIcon()
            if icon then icon:Apply(true) end
            for event in pairs(HANDLERS) do pcall(events.RegisterEvent, events, event) end
        end,

        OnDisable = function()
            Private.SetRunning(false)
            WatchHost(false)
            Private.StopNet()
            if minimapIcon then minimapIcon:Apply(false) end
            events:UnregisterAllEvents()
            if window then window:Hide() end
            HideInviteCard()
            if postCard then postCard:Hide() end
            heldAlert = nil
            Private.ForgetChat()
            Private.ForgetResults()
            Private.ForgetActions()
        end,
    })
end)
