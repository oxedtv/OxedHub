-- ============================================================================
-- Mail (built-in OxedHub module)
-- What the mailbox leaves you to do by hand:
--
--   open all      one button takes the gold and the attachments of every
--                 letter, one letter at a time, and stops when the bags fill
--   summary       how many letters, how much gold, what expires soon
--   address book  the names you write to, with the last ones a click away,
--                 your alts, friends and guild, and a note per saved name;
--                 saved names are offered beside the To box as you type
--   copies        the same letter sent to several people in turn
--   session       what the visit was worth, printed when the box closes
--
-- A bar under the mailbox window holds all of it, so nothing of Blizzard's is
-- moved or covered.
--
-- ⚠ Mail actions go to the server one at a time, spaced (STEP). A burst is
-- partly dropped, and a dropped take gives no error -- the letter simply stays
-- there. The same rule as AutoBanker's deposits.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled      = false,   -- off until the player switches it on

    takeGold     = true,    -- collect the coins as well as the attachments
    skipCOD      = true,    -- never pay a cash on delivery letter
    keepUnread   = false,   -- leave letters you have not opened yet alone
    summaryBar   = true,    -- the line of figures above the buttons
    warnExpiring = true,    -- letters with less than three days left
    sessionTotal = true,    -- print what the visit was worth when it closes

    addressBook  = true,    -- the Book button on the send page
    learnNames   = true,    -- remember who you write to
    copies       = true,    -- the recent names on the bar
    ticks        = true,    -- a box on every letter, for Return and Tidy up
    attaching    = true,    -- the Attach button on the send page
    forwarding   = true,    -- the Forward button on an open letter

    suggest      = true,    -- saved names offered beside the To box while typing
    bookAlts     = true,    -- the Alts tab in the address book
    bookFriends  = true,    -- the Friends tab
    bookGuild    = true,    -- the Guild tab
    bookTab      = "saved", -- the tab the book last showed

    -- Off by default: the explanations are long and the tooltips sat on top
    -- of the mailbox itself, over the letters the player was reaching for.
    tooltips     = false,

    -- "contacts", "recent" and "alts" are tables and are built in
    -- BindSettings: a table in DEFAULTS is copied by reference and the
    -- player's edits would be written into DEFAULTS itself.
}

local settings          -- OxedHubDB.modules.mail, bound at login
local optionsWindow
local bar               -- our strip under the mailbox
local bookWindow
local suggestList       -- the names offered beside the To box
local attachWindow
local watcher = CreateFrame("Frame")

local PREFIX = "|cff00ccffOxedHub Mail:|r "
local STEP = 0.35       -- seconds between one take and the next
local MAX_TRIES = 6     -- attempts on one letter before moving on
local EXPIRING_DAYS = 3
local RECENT_KEEP = 8
local COPIES_WITHOUT_ASKING = 5   -- Copy to ticked asks first above this many
local SUGGEST_ROWS = 6            -- names offered beside the To box at most

-- ── Reading the inbox ───────────────────────────────────────────────────────
-- ⚠ On 12.0 a sender's name and a subject can be secret values, and a string
-- operation on one is an error. Everything read here goes through these, so a
-- secret simply reads as "unknown" rather than breaking the letter's row.

local function IsSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function SafeText(value)
    if IsSecret(value) or type(value) ~= "string" then return nil end
    return value
end

local function SafeNumber(value)
    if IsSecret(value) or type(value) ~= "number" then return 0 end
    return value
end

-- One letter, in plain fields. Nil when the index holds nothing.
local function LetterAt(index)
    if not GetInboxHeaderInfo then return nil end
    local ok, _, _, sender, subject, money, cod, daysLeft, itemCount, wasRead = pcall(GetInboxHeaderInfo, index)
    if not ok then return nil end
    -- An index past the last letter answers with nothing at all. Without this
    -- the empty rows of the last page were given a tick box of their own.
    if sender == nil and subject == nil and daysLeft == nil and itemCount == nil then
        return nil
    end
    return {
        sender = SafeText(sender),
        subject = SafeText(subject),
        money = SafeNumber(money),
        cod = SafeNumber(cod),
        daysLeft = SafeNumber(daysLeft),
        items = SafeNumber(itemCount),
        read = wasRead and true or false,
    }
end

local function FreeBagSlots()
    if CalculateTotalNumberOfFreeBagSlots then
        local ok, free = pcall(CalculateTotalNumberOfFreeBagSlots)
        if ok and type(free) == "number" then return free end
    end
    local free = 0
    if C_Container and C_Container.GetContainerNumFreeSlots then
        for bag = 0, 4 do
            local ok, slots = pcall(C_Container.GetContainerNumFreeSlots, bag)
            if ok and type(slots) == "number" then free = free + slots end
        end
    end
    return free
end

local function Gold(copper)
    if GetMoneyString then
        local ok, text = pcall(GetMoneyString, copper, true)
        if ok and text then return text end
    end
    return ("%dg"):format(math.floor((copper or 0) / 10000))
end

-- ── What the box holds ──────────────────────────────────────────────────────

local function Survey()
    local letters, items, money, expiring, cod = 0, 0, 0, 0, 0
    local count = GetInboxNumItems and GetInboxNumItems() or 0
    for index = 1, count do
        local letter = LetterAt(index)
        if letter then
            letters = letters + 1
            items = items + letter.items
            money = money + letter.money
            if letter.cod > 0 then cod = cod + 1 end
            if letter.daysLeft > 0 and letter.daysLeft < EXPIRING_DAYS then
                expiring = expiring + 1
            end
        end
    end
    return letters, items, money, expiring, cod
end

-- ── Taking it all ───────────────────────────────────────────────────────────
-- Downward through the list: taking a letter empty deletes it and shifts every
-- index above it down, and those are the ones already done.

local run = { active = false }

local function StopRun(reason)
    if not run.active then return end
    run.active = false
    if run.timer then run.timer:Cancel() run.timer = nil end

    local parts = {}
    if run.money > 0 then parts[#parts + 1] = Gold(run.money) end
    if run.items > 0 then parts[#parts + 1] = ("%d items"):format(run.items) end
    local took = #parts > 0 and table.concat(parts, " and ") or "nothing"

    if reason == "full" then
        print(PREFIX .. (L["bags are full. Took %s; make room and press it again."]):format(took))
    elseif reason == "done" then
        print(PREFIX .. (L["took %s."]):format(took))
    end

    run.sessionMoney = (run.sessionMoney or 0) + run.money
    run.sessionItems = (run.sessionItems or 0) + run.items
    if bar then bar.Refresh() end
end

local Take   -- one step, defined below

local function Schedule()
    run.timer = C_Timer.NewTimer(STEP, Take)
end

Take = function()
    run.timer = nil
    if not run.active then return end
    if not (MailFrame and MailFrame:IsShown()) then return StopRun("closed") end

    local count = GetInboxNumItems and GetInboxNumItems() or 0
    if run.index > count then run.index = count end
    if run.index < 1 then return StopRun("done") end

    local letter = LetterAt(run.index)
    if not letter then
        run.index = run.index - 1
        return Schedule()
    end

    -- Left alone: a letter that would cost money, an unread one when asked,
    -- and anyone on the skip list.
    local skip = (settings.skipCOD and letter.cod > 0)
        or (settings.keepUnread and not letter.read)
    if skip then
        run.index = run.index - 1
        return Schedule()
    end

    local wantsItems = letter.items > 0
    local wantsMoney = settings.takeGold and letter.money > 0

    if wantsItems and FreeBagSlots() < 1 then
        return StopRun("full")
    end

    if not wantsItems and not wantsMoney then
        run.index = run.index - 1
        return Schedule()
    end

    -- The same letter is only worth so many tries: a take the server drops
    -- leaves it exactly as it was, and without this the run would sit on it.
    run.tries = (run.tries or 0) + 1
    if run.tries > MAX_TRIES then
        run.tries = 0
        run.index = run.index - 1
        return Schedule()
    end

    -- Counted before the take, since the letter is gone once it empties.
    if wantsItems then
        if AutoLootMailItem then pcall(AutoLootMailItem, run.index) end
        run.items = run.items + letter.items
        if settings.takeGold then run.money = run.money + letter.money end
    else
        if TakeInboxMoney then pcall(TakeInboxMoney, run.index) end
        run.money = run.money + letter.money
    end

    -- Read again on the next step: if it emptied, the letter is gone and this
    -- index now holds the one that was above it.
    local expected = run.index
    C_Timer.After(STEP * 0.5, function()
        if not run.active then return end
        local now = LetterAt(expected)
        local emptied = not now
            or (now.items == 0 and (now.money == 0 or not settings.takeGold))
        if emptied then
            run.tries = 0
            run.index = run.index - 1
        end
    end)
    Schedule()
end

local function StartRun()
    if run.active then return StopRun("stopped") end
    if not (MailFrame and MailFrame:IsShown()) then return end

    local count = GetInboxNumItems and GetInboxNumItems() or 0
    if count < 1 then
        print(PREFIX .. L["the box is empty."])
        return
    end

    run.active, run.index, run.tries = true, count, 0
    run.money, run.items = 0, 0
    if bar then bar.Refresh() end
    Take()
end

-- ── The address book ────────────────────────────────────────────────────────

local function NameKey(name)
    return type(name) == "string" and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
end

local function Remember(name)
    name = NameKey(name)
    if name == "" or not settings then return end

    settings.contacts[name] = settings.contacts[name] or { at = time() }
    settings.contacts[name].at = time()

    -- The recent list, newest first, without repeats.
    local recent = settings.recent
    for index = #recent, 1, -1 do
        if recent[index] == name then table.remove(recent, index) end
    end
    table.insert(recent, 1, name)
    while #recent > RECENT_KEEP do table.remove(recent) end
end

-- Names ticked on the Saved tab for Copy to ticked. This visit only.
local picked = {}

local function Forget(name)
    if not settings then return end
    settings.contacts[NameKey(name)] = nil
    picked[NameKey(name)] = nil
    for index = #settings.recent, 1, -1 do
        if settings.recent[index] == name then table.remove(settings.recent, index) end
    end
end

-- ── Alts, friends and guild ─────────────────────────────────────────────────
-- Alts are remembered as each character logs in (OxedHubDB is shared by the
-- whole account). Friends and guild are read live when the book shows them
-- and never stored. Only names this character can actually mail are listed:
-- same faction, and the same or a connected realm.

local function MyRealm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if IsSecret(realm) or type(realm) ~= "string" or realm == "" then
        realm = (GetRealmName and GetRealmName() or ""):gsub("[%s%-]", "")
    end
    return realm
end

local function RealmKey(realm)
    realm = SafeText(realm)
    if not realm then return nil end
    realm = realm:gsub("[%s%-]", "")
    if realm == "" then return nil end
    return realm
end

-- Realms this character can mail: its own and the connected ones.
local function MailableRealms()
    local set = { [MyRealm()] = true }
    if GetAutoCompleteRealms then
        local ok, list = pcall(GetAutoCompleteRealms)
        if ok and type(list) == "table" then
            for _, realm in ipairs(list) do
                local key = RealmKey(realm)
                if key then set[key] = true end
            end
        end
    end
    return set
end

-- "Name" for this realm, "Name-Realm" for another: what SendMail takes.
local function MailName(name, realm)
    name = SafeText(name)
    if not name or name == "" then return nil end
    local short, fromName = name:match("^([^%-]+)%-(.+)$")
    if short then name, realm = short, fromName end
    realm = RealmKey(realm) or MyRealm()
    if realm == MyRealm() then return name end
    return name .. "-" .. realm
end

local function RealmOf(mailName)
    return mailName:match("%-(.+)$") or MyRealm()
end

local CLASS_FILE   -- localized class name -> "MAGE", built on first use
local function ClassFile(localized)
    localized = SafeText(localized)
    if not localized then return nil end
    if not CLASS_FILE then
        CLASS_FILE = {}
        for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
            for file, text in pairs(names) do CLASS_FILE[text] = file end
        end
    end
    return CLASS_FILE[localized] or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[localized] and localized) or nil
end

local function Coloured(name, class)
    local colour = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if colour and colour.colorStr then return "|c" .. colour.colorStr .. name .. "|r" end
    return name
end

-- The character playing now, kept for the Alts tab of every other one.
local function RecordSelf()
    if not (settings and type(settings.alts) == "table") then return end
    local name = SafeText(UnitName("player"))
    if not name then return end
    local _, class = UnitClass("player")
    settings.alts[name .. "-" .. MyRealm()] = {
        class   = SafeText(class),
        faction = SafeText(UnitFactionGroup("player")),
        level   = SafeNumber(UnitLevel("player")),
        seen    = time(),
    }
end

local function AltEntries()
    local list, realms = {}, MailableRealms()
    local me = SafeText(UnitName("player"))
    local myFaction = SafeText(UnitFactionGroup("player"))
    for full, alt in pairs(settings.alts or {}) do
        local name, realm = full:match("^([^%-]+)%-(.+)$")
        if name and type(alt) == "table" and realms[realm]
            and not (name == me and realm == MyRealm())
            and (not myFaction or not alt.faction or alt.faction == myFaction) then
            list[#list + 1] = {
                name  = MailName(name, realm),
                class = alt.class,
                right = (alt.level or 0) > 0 and (L["level %d"]):format(alt.level) or nil,
            }
        end
    end
    return list
end

local function FriendEntries()
    local list, seen, realms = {}, {}, MailableRealms()
    local function Add(name, realm, class, online)
        local mailName = MailName(name, realm)
        if not mailName or seen[mailName] or not realms[RealmOf(mailName)] then return end
        seen[mailName] = true
        list[#list + 1] = { name = mailName, class = class, right = online and L["online"] or nil }
    end

    if C_FriendList and C_FriendList.GetNumFriends then
        local okCount, count = pcall(C_FriendList.GetNumFriends)
        for index = 1, (okCount and SafeNumber(count) or 0) do
            local ok, info = pcall(C_FriendList.GetFriendInfoByIndex, index)
            if ok and type(info) == "table" then
                Add(info.name, nil, ClassFile(info.className), info.connected == true)
            end
        end
    end

    -- Battle.net friends playing this game, on this faction, right now.
    if BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo then
        local myFaction = SafeText(UnitFactionGroup("player"))
        local okCount, count = pcall(BNGetNumFriends)
        for index = 1, (okCount and SafeNumber(count) or 0) do
            local ok, account = pcall(C_BattleNet.GetFriendAccountInfo, index)
            local game = ok and type(account) == "table" and account.gameAccountInfo
            if type(game) == "table" and game.isOnline == true
                and game.clientProgram == BNET_CLIENT_WOW
                and (not WOW_PROJECT_ID or game.wowProjectID == WOW_PROJECT_ID)
                and (not myFaction or SafeText(game.factionName) == myFaction) then
                Add(game.characterName, game.realmName, ClassFile(game.className), true)
            end
        end
    end
    return list
end

local function GuildEntries()
    local list = {}
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return list end
    local realms = MailableRealms()
    local me = MailName(UnitName("player"))
    local okCount, count = pcall(GetNumGuildMembers)
    for index = 1, (okCount and SafeNumber(count) or 0) do
        local ok, name, rank, _, level, _, _, _, _, online, _, class = pcall(GetGuildRosterInfo, index)
        local mailName = ok and MailName(name)
        if mailName and mailName ~= me and realms[RealmOf(mailName)] then
            list[#list + 1] = {
                name  = mailName,
                class = SafeText(class),
                right = online == true and L["online"] or SafeText(rank),
            }
        end
    end
    return list
end

local function SavedEntries()
    local list = {}
    for name, contact in pairs(settings.contacts or {}) do
        local note = type(contact) == "table" and SafeText(contact.note) or nil
        list[#list + 1] = { name = name, note = note, right = note, saved = true }
    end
    return list
end

local function RecentEntries()
    local list = {}
    for _, name in ipairs(settings.recent or {}) do
        local contact = settings.contacts[name]
        local note = type(contact) == "table" and SafeText(contact.note) or nil
        list[#list + 1] = { name = name, note = note, right = note, saved = contact ~= nil }
    end
    return list
end

-- The book's tabs, in order. "wanted" names the setting that shows a tab.
local BOOK_TABS = {
    { key = "saved",   label = "Saved",   read = SavedEntries,  sorted = true },
    { key = "recent",  label = "Recent",  read = RecentEntries },
    { key = "alts",    label = "Alts",    read = AltEntries,    sorted = true, wanted = "bookAlts" },
    { key = "friends", label = "Friends", read = FriendEntries, sorted = true, wanted = "bookFriends" },
    { key = "guild",   label = "Guild",   read = GuildEntries,  sorted = true, wanted = "bookGuild" },
}

local function TabWanted(tab)
    return not tab.wanted or settings[tab.wanted] ~= false
end

local function EntriesFor(tabKey, filter)
    local tab
    for _, candidate in ipairs(BOOK_TABS) do
        if candidate.key == tabKey and TabWanted(candidate) then tab = candidate end
    end
    tab = tab or BOOK_TABS[1]
    local ok, all = pcall(tab.read)
    if not ok or type(all) ~= "table" then all = {} end

    filter = (filter or ""):lower()
    local list = {}
    for _, entry in ipairs(all) do
        if filter == "" or entry.name:lower():find(filter, 1, true)
            or (entry.note and entry.note:lower():find(filter, 1, true)) then
            list[#list + 1] = entry
        end
    end
    if tab.sorted then
        table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    end
    return list, tab
end

-- A note on a saved name, asked in the game's own popup.
local function AskNote(name)
    name = NameKey(name)
    if name == "" or not settings.contacts[name] then return end
    if not StaticPopupDialogs.OXEDHUB_MAIL_NOTE then
        local function Box(dialog) return dialog and (dialog.EditBox or dialog.editBox) end
        local function Save(dialog, data)
            local box = Box(dialog)
            local contact = data and settings.contacts[data]
            if not (box and type(contact) == "table") then return end
            local text = (box:GetText() or ""):match("^%s*(.-)%s*$")
            contact.note = text ~= "" and text or nil
            if bookWindow and bookWindow:IsShown() then bookWindow.Refresh() end
        end
        StaticPopupDialogs.OXEDHUB_MAIL_NOTE = {
            text = "|cff00ff00OxedHub|r |cff9d9d9d" .. L["Mail"] .. "|r\n\n" .. L["A note for |cffffd100%s|r:"],
            button1 = L["Save"],
            button2 = L["Cancel"],
            hasEditBox = true,
            maxLetters = 80,
            OnShow = function(dialog, data)
                local box = Box(dialog)
                local contact = data and settings.contacts[data]
                if box then box:SetText(type(contact) == "table" and contact.note or "") end
            end,
            OnAccept = Save,
            EditBoxOnEnterPressed = function(box)
                local dialog = box:GetParent()
                Save(dialog, dialog and dialog.data)
                dialog:Hide()
            end,
            EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("OXEDHUB_MAIL_NOTE", name, nil, name)
end

local function SortedContacts(filter)
    local list = {}
    filter = (filter or ""):lower()
    for name in pairs(settings.contacts or {}) do
        if filter == "" or name:lower():find(filter, 1, true) then
            list[#list + 1] = name
        end
    end
    table.sort(list)
    return list
end

local function WriteTo(name)
    if not (MailFrameTab2 and SendMailNameEditBox) then return end
    if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, MailFrameTab2, 2) end
    SendMailNameEditBox:SetText(name)
    SendMailNameEditBox:SetFocus()
end

-- ── Copies ──────────────────────────────────────────────────────────────────
-- The same letter to several people. Text only: an attachment exists once and
-- cannot be sent twice, so copies carry the subject and the body.

local queue = {}

local function SendNext()
    local entry = table.remove(queue, 1)
    if not entry then return end
    if SendMail then pcall(SendMail, entry.name, entry.subject, entry.body) end
    print(PREFIX .. (L["copy sent to |cffffd100%s|r."]):format(entry.name))
    if #queue > 0 then C_Timer.After(1.2, SendNext) end
end

local function QueueCopies(names, subject, body)
    for _, name in ipairs(names) do
        queue[#queue + 1] = { name = name, subject = subject, body = body }
    end
    -- After the letter the player sent themselves, spaced: several SendMail
    -- calls in one moment are dropped by the server.
    if #queue > 0 then C_Timer.After(1.5, SendNext) end
end

-- A scroll area with the addon's own slim bar rather than the old template,
-- whose arrow buttons hang outside the window's edge.
local function ScrollArea(window, bottomInset, topInset)
    local scroll = CreateFrame("ScrollFrame", nil, window)
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -(topInset or 66))
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -26, bottomInset)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local limit = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        self:SetVerticalScroll(math.max(0, math.min(limit, self:GetVerticalScroll() - delta * 40)))
    end)
    if OxedHub.UIComponents and OxedHub.UIComponents.Scroll then
        OxedHub.UIComponents.Scroll.StyleFrame(scroll)
    end

    scroll:HookScript("OnSizeChanged", function(self)
        content:SetWidth(self:GetWidth())
    end)
    content:SetWidth(window:GetWidth() - 40)
    return scroll, content
end

-- Only one of the two side windows at a time: opened together they landed on
-- the same spot and sat on top of each other.
local function ShowOnly(which)
    if which ~= bookWindow and bookWindow then bookWindow:Hide() end
    if which ~= attachWindow and attachWindow then attachWindow:Hide() end
    if which then which:Show() end
end

-- ── The book window ─────────────────────────────────────────────────────────

local function BuildBook()
    if bookWindow then return bookWindow end

    local ok, window = pcall(CreateFrame, "Frame", "OxedHubMailBook", UIParent, "BasicFrameTemplate")
    if not ok or not window then return nil end
    window:SetSize(330, 440)
    window:SetPoint("TOPLEFT", MailFrame or UIParent, "TOPRIGHT", 6, 0)
    -- The template's close goes through the panel manager, blocked in combat.
    if window.CloseButton then
        window.CloseButton:SetScript("OnClick", function() window:Hide() end)
    end
    window:SetFrameStrata("HIGH")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    if window.TitleText then window.TitleText:SetText(L["Address Book"]) end
    tinsert(UISpecialFrames, "OxedHubMailBook")

    -- One button per tab, laid out by LayoutTabs (some tabs can be switched off).
    window.tabButtons = {}
    for _, tab in ipairs(BOOK_TABS) do
        local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
        button:SetHeight(20)
        button:SetNormalFontObject("GameFontHighlightSmall")
        button:SetHighlightFontObject("GameFontHighlightSmall")
        button:SetText(L[tab.label])
        button.tab = tab
        button:SetScript("OnClick", function(self)
            settings.bookTab = self.tab.key
            if self.tab.key == "guild" and C_GuildInfo and C_GuildInfo.GuildRoster then
                pcall(C_GuildInfo.GuildRoster)   -- the roster answers with GUILD_ROSTER_UPDATE
            end
            window.Refresh()
        end)
        window.tabButtons[#window.tabButtons + 1] = button
    end

    local function LayoutTabs()
        local shown = {}
        for _, button in ipairs(window.tabButtons) do
            if TabWanted(button.tab) then shown[#shown + 1] = button else button:Hide() end
        end
        local width = (window:GetWidth() - 28 - 3 * (#shown - 1)) / math.max(1, #shown)
        for index, button in ipairs(shown) do
            button:ClearAllPoints()
            button:SetWidth(width)
            button:SetPoint("TOPLEFT", window, "TOPLEFT", 14 + (index - 1) * (width + 3), -28)
            button:Show()
        end
    end

    -- ⚠ SetAutoFocus(false): a new EditBox takes the keyboard the moment it
    -- exists, and an addon that swallows every key is unusable.
    local search = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    search:SetAutoFocus(false)
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", window, "TOPLEFT", 20, -52)
    search:SetPoint("TOPRIGHT", window, "TOPRIGHT", -16, -52)
    window.search = search

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -4, -4)
    hint:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 0, -4)
    hint:SetJustifyH("LEFT")

    -- Room for the hint on two lines: the Saved tab's is long.
    local scroll, content = ScrollArea(window, 44, 106)

    local rows = {}
    local function Refresh()
        LayoutTabs()
        local entries, tab = EntriesFor(settings.bookTab, search:GetText())
        for _, button in ipairs(window.tabButtons) do
            if button.tab == tab then button:LockHighlight() else button:UnlockHighlight() end
        end
        if tab.key == "saved" then
            hint:SetText(L["Click: write. Shift-click: a note. Right-click: forget. Tick names for Copy to ticked."])
        else
            hint:SetText(L["Click: write. Right-click: save to the book."])
        end

        local y = 0
        for index, entry in ipairs(entries) do
            local row = rows[index]
            if not row then
                row = CreateFrame("Button", nil, content)
                row:SetHeight(20)
                row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
                row.check:SetSize(18, 18)
                row.check:SetPoint("LEFT", row, "LEFT", 2, 0)
                row.check:SetScript("OnClick", function(self)
                    picked[self:GetParent().entry.name] = self:GetChecked() and true or nil
                end)
                row.right = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                row.right:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                row.right:SetJustifyH("RIGHT")
                row.right:SetWordWrap(false)
                row.right:SetWidth(110)
                row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                row.text:SetJustifyH("LEFT")
                row.text:SetWordWrap(false)
                row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
                row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
                row:SetScript("OnClick", function(self, button)
                    local item = self.entry
                    if not item then return end
                    if button == "RightButton" then
                        if self.onSaved then
                            Forget(item.name)
                        else
                            Remember(item.name)
                            print(PREFIX .. (L["|cffffd100%s|r saved to the address book."]):format(item.name))
                        end
                        window.Refresh()
                    elseif IsShiftKeyDown() and self.onSaved then
                        AskNote(item.name)
                    else
                        WriteTo(item.name)
                    end
                end)
                row:SetScript("OnEnter", function(self)
                    local item = self.entry
                    if not (item and item.note) then return end
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(item.name)
                    GameTooltip:AddLine(item.note, 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
                rows[index] = row
            end
            row.entry = entry
            row.onSaved = tab.key == "saved"
            row.check:SetShown(row.onSaved)
            row.check:SetChecked(picked[entry.name] == true)
            row.text:ClearAllPoints()
            row.text:SetPoint("LEFT", row, "LEFT", row.onSaved and 24 or 6, 0)
            row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
            row.text:SetText(Coloured(entry.name, entry.class))
            row.right:SetText(entry.right or "")
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
            row:Show()
            y = y + 20
        end
        for index = #entries + 1, #rows do
            rows[index].entry = nil
            rows[index]:Hide()
        end
        content:SetHeight(math.max(1, y))
        window.empty:SetShown(#entries == 0)
        window.copies:SetShown(tab.key == "saved")
    end
    window.Refresh = Refresh

    window.empty = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    window.empty:SetPoint("CENTER", scroll, "CENTER")
    window.empty:SetText(L["No names yet"])

    -- The guild roster arrives a moment after it is asked for.
    window:RegisterEvent("GUILD_ROSTER_UPDATE")
    window:SetScript("OnEvent", function(self)
        if self:IsShown() and settings.bookTab == "guild" then self.Refresh() end
    end)

    search:SetScript("OnTextChanged", Refresh)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    -- Add whoever is in the To box right now.
    local add = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    add:SetSize(110, 22)
    add:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 14, 14)
    add:SetText(L["Add the To name"])
    add:SetScript("OnClick", function()
        local name = SendMailNameEditBox and SendMailNameEditBox:GetText()
        if NameKey(name) == "" then
            print(PREFIX .. L["write a name on the send page first."])
            return
        end
        Remember(name)
        Refresh()
    end)

    -- Every ticked name gets a copy of the letter being written. Only the
    -- ticked ones: it used to mean every saved name, and one click could mail
    -- the whole book. More than a handful asks first.
    local copies = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    copies:SetSize(120, 22)
    copies:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -14, 14)
    copies:SetText(L["Copy to ticked"])
    copies:SetScript("OnClick", function()
        local subject = SendMailSubjectEditBox and SendMailSubjectEditBox:GetText() or ""
        local body = SendMailBodyEditBox and SendMailBodyEditBox:GetText() or ""
        local to = NameKey(SendMailNameEditBox and SendMailNameEditBox:GetText() or "")
        local names = {}
        for _, name in ipairs(SortedContacts()) do
            if picked[name] and name ~= to then names[#names + 1] = name end
        end
        if #names == 0 then
            print(PREFIX .. L["tick the names to copy to first."])
            return
        end
        if subject == "" and body == "" then
            print(PREFIX .. L["write the letter first; copies carry its text, never its attachments."])
            return
        end
        local function Send()
            QueueCopies(names, subject, body)
            print(PREFIX .. (L["sending %d copies, one a second."]):format(#names))
        end
        if #names <= COPIES_WITHOUT_ASKING then
            Send()
            return
        end
        if not StaticPopupDialogs.OXEDHUB_MAIL_COPIES then
            StaticPopupDialogs.OXEDHUB_MAIL_COPIES = {
                text = "|cff00ff00OxedHub|r |cff9d9d9d" .. L["Mail"] .. "|r\n\n" .. L["Send %d copies of this letter?"],
                button1 = L["Send"],
                button2 = L["Cancel"],
                OnAccept = function(_, data) if data then data() end end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
        end
        StaticPopup_Show("OXEDHUB_MAIL_COPIES", #names, nil, Send)
    end)
    window.copies = copies

    window:SetScript("OnShow", Refresh)
    window:Hide()
    bookWindow = window
    return window
end

-- ── Names beside the To box ─────────────────────────────────────────────────
-- Recent and saved names, then alts, starting with what has been typed.
-- Beside the box rather than under it: under it is where the game's own
-- autocomplete (friends and guild) opens, and the two lists sat on each other.
-- Click only; Tab is left to the game's own list.

local suggestPool       -- the names to offer, gathered when the To box takes focus
local suggestHooked = false

local function GatherSuggestions()
    local pool, seen = {}, {}
    local function Add(name)
        if type(name) ~= "string" or name == "" or seen[name:lower()] then return end
        seen[name:lower()] = true
        pool[#pool + 1] = name
    end
    for _, name in ipairs(settings.recent or {}) do Add(name) end
    for _, name in ipairs(SortedContacts()) do Add(name) end
    local ok, alts = pcall(AltEntries)
    if ok and type(alts) == "table" then
        table.sort(alts, function(a, b) return a.name:lower() < b.name:lower() end)
        for _, entry in ipairs(alts) do Add(entry.name) end
    end
    return pool
end

local function HideSuggestions()
    if suggestList then suggestList:Hide() end
end

local function BuildSuggestList()
    if suggestList or not SendMailNameEditBox then return suggestList end
    -- Unnamed: a small list, not a window, so it gets no signature.
    local list = CreateFrame("Frame", nil, SendMailNameEditBox, "BackdropTemplate")
    list:SetFrameStrata("DIALOG")
    list:SetPoint("TOPLEFT", SendMailNameEditBox, "TOPRIGHT", 8, 2)
    list:SetWidth(150)
    list:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    list:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    list:SetBackdropBorderColor(0.35, 0.3, 0.2, 0.9)
    list.rows = {}
    for index = 1, SUGGEST_ROWS do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4 - (index - 1) * 18)
        row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -4 - (index - 1) * 18)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
        row:SetScript("OnClick", function(self)
            if self.name and SendMailNameEditBox then
                SendMailNameEditBox:SetText(self.name)
            end
            list:Hide()
        end)
        list.rows[index] = row
    end
    list:Hide()
    suggestList = list
    return list
end

local function UpdateSuggestions(box, userInput)
    if not userInput then return end
    if not (settings and settings.enabled and settings.suggest) then
        HideSuggestions()
        return
    end
    local typed = NameKey(SafeText(box:GetText()) or ""):lower()
    if #typed < 2 then
        HideSuggestions()
        return
    end
    local list = BuildSuggestList()
    if not list then return end
    suggestPool = suggestPool or GatherSuggestions()

    local shown = 0
    for _, name in ipairs(suggestPool) do
        local lower = name:lower()
        if lower ~= typed and lower:sub(1, #typed) == typed then
            shown = shown + 1
            local row = list.rows[shown]
            row.name = name
            row.text:SetText(name)
            row:Show()
            if shown >= SUGGEST_ROWS then break end
        end
    end
    for index = shown + 1, SUGGEST_ROWS do
        list.rows[index].name = nil
        list.rows[index]:Hide()
    end
    if shown == 0 then
        list:Hide()
        return
    end
    list:SetHeight(8 + shown * 18)
    list:Show()
end

-- HookScript, never SetScript: the game's own autocomplete runs on the same
-- box and must keep working. The hooks stay once made and ask the settings.
local function EnsureSuggestHooks()
    if suggestHooked or not SendMailNameEditBox then return end
    suggestHooked = true
    SendMailNameEditBox:HookScript("OnTextChanged", function(self, userInput)
        local ok = pcall(UpdateSuggestions, self, userInput)
        if not ok then HideSuggestions() end
    end)
    SendMailNameEditBox:HookScript("OnEditFocusGained", function() suggestPool = nil end)
    -- A moment's grace: the click on a suggestion takes the focus away first.
    SendMailNameEditBox:HookScript("OnEditFocusLost", function()
        C_Timer.After(0.3, function()
            if suggestList and not suggestList:IsMouseOver() then suggestList:Hide() end
        end)
    end)
end

-- ── Ticking letters ─────────────────────────────────────────────────────────
-- A box on every row of the inbox. The selection is by index and is dropped
-- whenever the inbox changes, because the indices move underneath it: tick,
-- then press, and what you ticked is what happens.

local selected = {}
local ROWS_PER_PAGE = 7
local checks = {}

local function ClearSelection()
    wipe(selected)
    for _, box in pairs(checks) do box:SetChecked(false) end
end

local function SelectedIndices()
    local list = {}
    for index, on in pairs(selected) do
        if on then list[#list + 1] = index end
    end
    -- Highest first: acting on one letter shifts every index above it down,
    -- and those are the ones already dealt with.
    table.sort(list, function(a, b) return a > b end)
    return list
end

local function PageOffset()
    local page = InboxFrame and InboxFrame.pageNum or 1
    return (page - 1) * ROWS_PER_PAGE
end

local function RefreshChecks()
    if not settings or settings.enabled == false then return end
    local offset = PageOffset()
    for row = 1, ROWS_PER_PAGE do
        local parent = _G["MailItem" .. row]
        if parent then
            local box = checks[row]
            if not box then
                box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
                box:SetSize(20, 20)
                -- Bottom right: the days left are printed at the top right.
                box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, 4)
                box:SetScript("OnClick", function(self)
                    if self.mailIndex then
                        selected[self.mailIndex] = self:GetChecked() and true or nil
                    end
                end)
                box:SetScript("OnEnter", function(self)
                    if not settings.tooltips then return end
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(L["Pick this letter"])
                    GameTooltip:AddLine(L["Then use Return or Tidy up on the bar below."], 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                box:SetScript("OnLeave", function() GameTooltip:Hide() end)
                checks[row] = box
            end
            local index = offset + row
            local letter = LetterAt(index)
            box.mailIndex = index
            box:SetChecked(selected[index] and true or false)
            box:SetShown(settings.ticks == true and letter ~= nil and parent:IsShown())
        end
    end
end

-- Runs one action over a list of letters, spaced, and says what it did.
local function RunOver(indices, action, verb)
    if #indices == 0 then
        print(PREFIX .. L["no letters picked."])
        return
    end
    for step, index in ipairs(indices) do
        C_Timer.After(STEP * step, function()
            if MailFrame and MailFrame:IsShown() then pcall(action, index) end
        end)
    end
    print(PREFIX .. (L["%s %d letters."]):format(verb, #indices))
    C_Timer.After(STEP * (#indices + 1), function()
        ClearSelection()
        if CheckInbox then pcall(CheckInbox) end
    end)
end

local function ReturnSelected()
    local indices = SelectedIndices()
    if #indices == 0 then return print(PREFIX .. L["tick the letters to send back first."]) end
    OxedHub.ModuleAPI:Confirm((L["Send %d letters back to their senders?"]):format(#indices), function()
        RunOver(indices, ReturnInboxItem, L["sending back"])
    end)
end

-- Only letters that are read, hold nothing and owe nothing: throwing one of
-- those away loses nothing. Anything with an attachment or a coin in it is
-- never touched, ticked or not.
local function TidyUp()
    local count = GetInboxNumItems and GetInboxNumItems() or 0
    local empties = {}
    for index = count, 1, -1 do
        local letter = LetterAt(index)
        if letter and letter.read and letter.items == 0 and letter.money == 0 and letter.cod == 0 then
            empties[#empties + 1] = index
        end
    end
    if #empties == 0 then
        print(PREFIX .. L["nothing to tidy: every letter still holds something."])
        return
    end
    OxedHub.ModuleAPI:Confirm((L["Throw away %d read letters that hold nothing?"]):format(#empties), function()
        RunOver(empties, DeleteInboxItem, L["throwing away"])
    end)
end

-- ── Attaching from the bags ─────────────────────────────────────────────────

local ATTACH_SLOTS = 12

local function BagItems(filter)
    local list = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return list end
    filter = (filter or ""):lower()
    for bag = 0, 4 do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok and info and info.itemID then
                local name
                if C_Item and C_Item.GetItemNameByID then
                    local okName, itemName = pcall(C_Item.GetItemNameByID, info.itemID)
                    if okName then name = SafeText(itemName) end
                end
                name = name or (L["Item "] .. tostring(info.itemID))
                if filter == "" or name:lower():find(filter, 1, true) then
                    list[#list + 1] = {
                        bag = bag, slot = slot, name = name,
                        icon = info.iconFileID, count = info.stackCount or 1,
                        locked = info.isLocked,
                    }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function AttachedCount()
    local used = 0
    for slot = 1, ATTACH_SLOTS do
        if GetSendMailItem and GetSendMailItem(slot) then used = used + 1 end
    end
    return used
end

-- One item onto the letter. The cursor is ours for that instant only.
local function AttachItem(bag, slot)
    if AttachedCount() >= ATTACH_SLOTS then
        print(PREFIX .. L["the letter is full: twelve attachments is the limit."])
        return false
    end
    if not (C_Container and C_Container.PickupContainerItem and ClickSendMailItemButton) then return false end
    if CursorHasItem and CursorHasItem() then ClearCursor() end
    local ok = pcall(C_Container.PickupContainerItem, bag, slot)
    if not ok then return false end
    local placed = pcall(ClickSendMailItemButton)
    if not placed then
        if ClearCursor then ClearCursor() end
        return false
    end
    return true
end

local function BuildAttachWindow()
    if attachWindow then return attachWindow end
    local ok, window = pcall(CreateFrame, "Frame", "OxedHubMailAttach", UIParent, "BasicFrameTemplate")
    if not ok or not window then return nil end
    window:SetSize(300, 420)
    window:SetPoint("TOPLEFT", MailFrame or UIParent, "TOPRIGHT", 6, 0)
    window:SetFrameStrata("HIGH")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    if window.TitleText then window.TitleText:SetText(L["Attach from bags"]) end
    tinsert(UISpecialFrames, "OxedHubMailAttach")

    local search = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    search:SetAutoFocus(false)   -- ⚠ never a focused EditBox: it eats every key
    search:SetSize(236, 20)
    search:SetPoint("TOPLEFT", window, "TOPLEFT", 18, -32)

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -4)
    hint:SetText(L["Click an item to attach it. Twelve fit on a letter."])

    local scroll, content = ScrollArea(window, 14)

    local rows = {}
    local function Refresh()
        local items = BagItems(search:GetText())
        local y = 0
        for index, item in ipairs(items) do
            local row = rows[index]
            if not row then
                row = CreateFrame("Button", nil, content)
                row:SetHeight(22)
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(18, 18)
                row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
                row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
                row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                row.text:SetJustifyH("LEFT")
                row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
                rows[index] = row
            end
            row.icon:SetTexture(item.icon)
            row.text:SetText(item.count > 1 and ("%s |cff808080x%d|r"):format(item.name, item.count) or item.name)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
            row:SetScript("OnClick", function()
                if AttachItem(item.bag, item.slot) then
                    C_Timer.After(0.1, Refresh)
                end
            end)
            row:Show()
            y = y + 22
        end
        for index = #items + 1, #rows do rows[index]:Hide() end
        content:SetHeight(math.max(1, y))
    end
    window.Refresh = Refresh

    search:SetScript("OnTextChanged", Refresh)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    window:SetScript("OnShow", Refresh)
    window:Hide()
    attachWindow = window
    return window
end

-- ── Passing a letter on ─────────────────────────────────────────────────────
-- The open letter's text goes to someone else. Its attachments come to the
-- bags first and are put back on the new letter: an attachment exists once,
-- so it has to travel through you.

local function OpenLetterIndex()
    local index = InboxFrame and InboxFrame.openMailID
    return type(index) == "number" and index or nil
end

local function BagSnapshot()
    local snapshot = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return snapshot end
    for bag = 0, 4 do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok and info and info.itemID then
                snapshot[bag * 100 + slot] = info.itemID
            end
        end
    end
    return snapshot
end

local function NewSlotsSince(before)
    local fresh = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return fresh end
    for bag = 0, 4 do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok and info and info.itemID and before[bag * 100 + slot] ~= info.itemID then
                fresh[#fresh + 1] = { bag = bag, slot = slot }
            end
        end
    end
    return fresh
end

local function Forward(to)
    local index = OpenLetterIndex()
    if not index then
        print(PREFIX .. L["open a letter first."])
        return
    end
    local letter = LetterAt(index)
    if not letter then return end

    local body = ""
    if GetInboxText then
        local ok, text = pcall(GetInboxText, index)
        if ok then body = SafeText(text) or "" end
    end
    local subject = letter.subject or L["Forwarded mail"]
    if not subject:find("^Fwd: ") then subject = "Fwd: " .. subject end

    local function WriteIt(attachments)
        if MailFrameTab_OnClick and MailFrameTab2 then pcall(MailFrameTab_OnClick, MailFrameTab2, 2) end
        if SendMailNameEditBox then SendMailNameEditBox:SetText(to) end
        if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(subject) end
        if SendMailBodyEditBox then SendMailBodyEditBox:SetText(body) end
        local attached = 0
        for _, place in ipairs(attachments or {}) do
            if AttachItem(place.bag, place.slot) then attached = attached + 1 end
        end
        Remember(to)
        print(PREFIX .. (L["ready to forward to |cffffd100%s|r%s. Press Send when it looks right."]):format(
            to, attached > 0 and (L[" with %d attachments"]):format(attached) or ""))
    end

    if letter.items > 0 then
        if FreeBagSlots() < letter.items then
            print(PREFIX .. L["not enough room in the bags to hold the attachments on the way."])
            return
        end
        local before = BagSnapshot()
        if AutoLootMailItem then pcall(AutoLootMailItem, index) end
        -- The server answers in its own time; the bags are read once it has.
        C_Timer.After(0.6, function() WriteIt(NewSlotsSince(before)) end)
    else
        WriteIt(nil)
    end
end

local function AskForward()
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    if not StaticPopupDialogs["OXEDHUB_MAIL_FORWARD"] then
        StaticPopupDialogs["OXEDHUB_MAIL_FORWARD"] = {
            text = L["Forward this letter to:"],
            button1 = ACCEPT or L["Accept"],
            button2 = CANCEL or L["Cancel"],
            hasEditBox = true,
            maxLetters = 60,
            OnShow = function(self)
                local box = self.editBox or (self.GetEditBox and self:GetEditBox())
                if box then
                    box:SetText(settings.recent[1] or "")
                    box:HighlightText()
                end
            end,
            OnAccept = function(self)
                local box = self.editBox or (self.GetEditBox and self:GetEditBox())
                local name = NameKey(box and box:GetText() or "")
                if name ~= "" then Forward(name) end
            end,
            EditBoxOnEnterPressed = function(self)
                local parent = self:GetParent()
                local name = NameKey(self:GetText())
                if name ~= "" then Forward(name) end
                parent:Hide()
            end,
            EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
    end
    StaticPopup_Show("OXEDHUB_MAIL_FORWARD")
end

-- ── The bar ─────────────────────────────────────────────────────────────────

local function BarTip(button, title, body)
    button:SetScript("OnEnter", function(self)
        if not settings.tooltips then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 0.82, 0)
        GameTooltip:AddLine(body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function BuildBar()
    if bar or not _G.MailFrame then return end

    bar = CreateFrame("Frame", "OxedHubMailBar", MailFrame, "BackdropTemplate")
    -- Above the window, on a layer of its own. Below it are Blizzard's Inbox
    -- and Send Mail tabs, which the bar sat on top of.
    bar:SetPoint("BOTTOMLEFT", MailFrame, "TOPLEFT", 6, 2)
    bar:SetPoint("BOTTOMRIGHT", MailFrame, "TOPRIGHT", -6, 2)
    bar:SetFrameStrata("HIGH")
    bar:SetHeight(92)
    bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    bar:SetBackdropColor(0.05, 0.05, 0.07, 0.85)
    bar:SetBackdropBorderColor(0.35, 0.3, 0.2, 0.9)

    local summary = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summary:SetPoint("TOPLEFT", bar, "TOPLEFT", 10, -7)
    summary:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -10, -7)
    summary:SetWordWrap(false)
    summary:SetJustifyH("LEFT")
    bar.summary = summary

    bar.rows = { {}, {}, {} }   -- filled below, then laid out by Layout()

    local openAll = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    openAll:SetText(L["Collect All"])
    openAll:SetScript("OnClick", StartRun)
    BarTip(openAll, L["Collect All"],
        L["Takes the attachments and the coins, one letter at a time, and stops when the bags fill rather than leaving half a letter behind. Cash on delivery letters are walked past. Press again to stop."])
    bar.openAll = openAll

    local gold = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    gold:SetText(L["Gold only"])
    BarTip(gold, L["Gold only"], L["Takes the coins and leaves every attachment where it is, for when the bags are full."])
    gold:SetScript("OnClick", function()
        -- Coins only: the attachments are left where they are, which is what
        -- you want when the bags are full and the auction house has paid.
        local count = GetInboxNumItems and GetInboxNumItems() or 0
        local taken, total = 0, 0
        for index = count, 1, -1 do
            local letter = LetterAt(index)
            if letter and letter.money > 0 and not (settings.skipCOD and letter.cod > 0) then
                total = total + letter.money
                taken = taken + 1
                local at = index
                C_Timer.After(STEP * taken, function()
                    if TakeInboxMoney then pcall(TakeInboxMoney, at) end
                end)
            end
        end
        if taken == 0 then
            print(PREFIX .. L["no coins waiting."])
        else
            print(PREFIX .. (L["taking %s from %d letters."]):format(Gold(total), taken))
            run.sessionMoney = (run.sessionMoney or 0) + total
        end
    end)
    bar.gold = gold

    local book = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    book:SetText(L["Address Book"])
    BarTip(book, L["Address Book"], L["The names you write to. Click one to start a letter, right-click to forget it."])
    book:SetScript("OnClick", function()
        local window = BuildBook()
        if window then ShowOnly(not window:IsShown() and window or nil) end
    end)
    bar.book = book

    -- Second row: what to do with the letters you ticked, and the button
    -- that fills a letter from the bags.
    local returnPicked = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    returnPicked:SetText(L["Return picked"])
    BarTip(returnPicked, L["Return picked"], L["Sends the ticked letters back to whoever sent them. It asks first."])
    returnPicked:SetScript("OnClick", ReturnSelected)

    local tidy = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    tidy:SetText(L["Tidy up"])
    BarTip(tidy, L["Tidy up"], L["Throws away read letters that hold nothing at all: no attachment, no coin, nothing owed. It asks first."])
    tidy:SetScript("OnClick", TidyUp)

    local attach = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    -- Just "Bags": the long name did not fit the button on a mailbox this narrow.
    attach:SetText(L["Bags"])
    BarTip(attach, L["Attach from bags"], L["A searchable list of your bags. Click an item to put it on the letter."])
    attach:SetScript("OnClick", function()
        local window = BuildAttachWindow()
        if window then ShowOnly(not window:IsShown() and window or nil) end
    end)

    -- The last few names, one click each.
    bar.recent = {}
    for index = 1, 4 do
        local button = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        button:SetNormalFontObject("GameFontHighlightSmall")
        button:SetScript("OnClick", function(self)
            if self.contact then WriteTo(self.contact) end
        end)
        bar.recent[index] = button
    end

    bar.rows[1] = { returnPicked, tidy, attach }
    bar.rows[2] = { openAll, gold, book }
    bar.rows[3] = bar.recent

    -- Every row fills the bar: each button is a share of what is left after
    -- the padding and the gaps, so nothing runs past the edge however narrow
    -- the mailbox is.
    local PAD, GAP, ROW_H = 8, 4, 22
    function bar.Layout()
        local width = bar:GetWidth()
        if not width or width < 40 then return end

        local y = 26   -- the summary line sits above the rows
        local rows = 0
        for _, row in ipairs(bar.rows) do
            local shown = {}
            for _, button in ipairs(row) do
                if button.wanted ~= false then shown[#shown + 1] = button end
            end
            if #shown > 0 then
                rows = rows + 1
                local each = (width - PAD * 2 - GAP * (#shown - 1)) / #shown
                for index, button in ipairs(shown) do
                    button:ClearAllPoints()
                    button:SetSize(each, ROW_H)
                    button:SetPoint("TOPLEFT", bar, "TOPLEFT",
                        PAD + (index - 1) * (each + GAP), -y)
                    button:Show()
                end
                y = y + ROW_H + GAP
            end
        end
        bar:SetHeight(math.max(40, y + 4))
    end
    bar:HookScript("OnSizeChanged", bar.Layout)

    function bar.Refresh()
        if not settings then return end
        local letters, items, money, expiring, cod = Survey()

        if settings.summaryBar then
            local parts = { ("%d letters"):format(letters) }
            if items > 0 then parts[#parts + 1] = ("%d attachments"):format(items) end
            if money > 0 then parts[#parts + 1] = Gold(money) end
            if cod > 0 then parts[#parts + 1] = (L["|cffff8800%d cash on delivery|r"]):format(cod) end
            if settings.warnExpiring and expiring > 0 then
                parts[#parts + 1] = (L["|cffff3333%d expire within %d days|r"]):format(expiring, EXPIRING_DAYS)
            end
            summary:SetText(table.concat(parts, "   "))
            summary:Show()
        else
            summary:Hide()
        end

        openAll:SetText(run.active and L["Stop"] or L["Collect All"])
        book.wanted = settings.addressBook == true
        returnPicked.wanted = settings.ticks == true
        tidy.wanted = settings.ticks == true
        attach.wanted = settings.attaching == true
        for _, button in ipairs({ book, returnPicked, tidy, attach }) do
            if not button.wanted then button:Hide() end
        end
        RefreshChecks()

        for index, button in ipairs(bar.recent) do
            local name = settings.copies ~= false and settings.recent[index] or nil
            button.contact = name
            button.wanted = name ~= nil
            if name then
                button:SetText(name)
            else
                button:Hide()
            end
        end

        bar.Layout()
    end

    bar:Hide()
end

-- ── Events ──────────────────────────────────────────────────────────────────

-- A Forward button on the open letter, beside Blizzard's own Reply.
local forwardButton

local function EnsureForwardButton()
    if forwardButton or not _G.OpenMailFrame then return end
    forwardButton = CreateFrame("Button", nil, OpenMailFrame, "UIPanelButtonTemplate")
    forwardButton:SetSize(80, 20)
    -- Above Reply, not beside it: that row is already full of Blizzard's own
    -- Reply, Delete and Close, and ours landed on top of them.
    if _G.OpenMailReplyButton then
        forwardButton:SetPoint("BOTTOMLEFT", OpenMailReplyButton, "TOPLEFT", 0, 3)
    else
        forwardButton:SetPoint("BOTTOMLEFT", OpenMailFrame, "BOTTOMLEFT", 22, 56)
    end
    forwardButton:SetText(L["Forward"])
    forwardButton:SetScript("OnClick", AskForward)
    forwardButton:SetScript("OnEnter", function(self)
        if not settings.tooltips then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Forward this letter"])
        GameTooltip:AddLine(L["Its text goes to the name you give. Attachments come to your bags and are put back on the new letter, so look it over before you press Send."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    forwardButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    OpenMailFrame:HookScript("OnShow", function()
        if forwardButton then forwardButton:SetShown(settings and settings.forwarding == true) end
    end)
end

local function OnMailShown()
    BuildBar()
    EnsureForwardButton()
    EnsureSuggestHooks()
    RecordSelf()   -- the level may have gone up since login
    if not bar then return end
    bar:Show()
    bar.Refresh()
    run.sessionMoney, run.sessionItems = 0, 0
end

local function OnMailClosed()
    StopRun("closed")
    if bar then bar:Hide() end
    if bookWindow then bookWindow:Hide() end
    if attachWindow then attachWindow:Hide() end
    HideSuggestions()
    wipe(picked)
    ClearSelection()

    if settings and settings.sessionTotal then
        local money, items = run.sessionMoney or 0, run.sessionItems or 0
        if money > 0 or items > 0 then
            print(PREFIX .. (L["this visit: %s and %d items."]):format(Gold(money), items))
        end
    end
    run.sessionMoney, run.sessionItems = 0, 0
end

watcher:SetScript("OnEvent", function(_, event, arg1)
    if not settings or settings.enabled == false then return end

    if event == "MAIL_SHOW" then
        OnMailShown()
    elseif event == "MAIL_CLOSED" then
        OnMailClosed()
    elseif event == "MAIL_INBOX_UPDATE" or event == "UPDATE_PENDING_MAIL" then
        -- The letters moved, so what was ticked no longer means anything.
        ClearSelection()
        if bar and bar:IsShown() then bar.Refresh() end
    elseif event == "MAIL_SEND_SUCCESS" then
        if settings.learnNames and SendMailNameEditBox then
            Remember(SafeText(SendMailNameEditBox:GetText()))
        end
        HideSuggestions()
        if bar and bar:IsShown() then bar.Refresh() end
    end
end)

local function Start()
    for _, event in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE",
            "MAIL_SEND_SUCCESS", "UPDATE_PENDING_MAIL" }) do
        pcall(watcher.RegisterEvent, watcher, event)
    end
    RecordSelf()
    -- Already standing at a mailbox when the module is switched on.
    if MailFrame and MailFrame:IsShown() then OnMailShown() end
end

local function Stop()
    watcher:UnregisterAllEvents()
    StopRun("closed")
    if bar then bar:Hide() end
    if bookWindow then bookWindow:Hide() end
    HideSuggestions()
end

-- ── Settings ────────────────────────────────────────────────────────────────

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.mail
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.mail = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    -- Built here rather than in DEFAULTS: a table there is shared by reference.
    if type(config.contacts) ~= "table" then config.contacts = {} end
    if type(config.recent) ~= "table" then config.recent = {} end
    if type(config.alts) ~= "table" then config.alts = {} end
    settings = config
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        optionsWindow = API:CreateOptionsWindow("Mail", 480, 690)
        local w = optionsWindow
        local function Redraw() if bar then bar.Refresh() end end

        w:AddCheckbox(settings, "takeGold", "Open All takes the coins too",
            "Off, it collects the attachments and leaves the gold where it is.", Redraw)
        w:AddCheckbox(settings, "skipCOD", "Never open a cash on delivery letter",
            "Those cost money to accept, so Open All walks past them.")
        w:AddCheckbox(settings, "keepUnread", "Leave unread letters alone",
            "Open All only empties the letters you have already read.")
        w:AddCheckbox(settings, "summaryBar", "Show the summary line", nil, Redraw)
        w:AddCheckbox(settings, "warnExpiring", "Warn about letters running out of time",
            "Letters with less than three days left are counted in red.", Redraw)
        w:AddCheckbox(settings, "sessionTotal", "Print what the visit was worth")
        w:AddCheckbox(settings, "addressBook", "Address Book button", nil, Redraw)
        w:AddCheckbox(settings, "learnNames", "Remember who you write to")
        local function RedrawBook() if bookWindow and bookWindow:IsShown() then bookWindow.Refresh() end end
        w:AddCheckbox(settings, "bookAlts", "Alts tab in the Address Book",
            "Your characters on this account that this one can mail. Each is added when it logs in with Mail switched on.", RedrawBook)
        w:AddCheckbox(settings, "bookFriends", "Friends tab in the Address Book", nil, RedrawBook)
        w:AddCheckbox(settings, "bookGuild", "Guild tab in the Address Book", nil, RedrawBook)
        w:AddCheckbox(settings, "suggest", "Suggest saved names while typing",
            "Recent and saved names, and your alts, in a small list beside the To box.", HideSuggestions)
        w:AddCheckbox(settings, "copies", "Recent names on the bar", nil, Redraw)
        w:AddCheckbox(settings, "ticks", "Tick boxes on the letters",
            "For Return picked and Tidy up. Tidy up only throws away read letters that hold nothing at all.", Redraw)
        w:AddCheckbox(settings, "attaching", "Attach from bags button", nil, Redraw)
        w:AddCheckbox(settings, "forwarding", "Forward button on an open letter")
        w:AddCheckbox(settings, "tooltips", "Explain the buttons when the mouse is over them")

        w:AddNote("The bar sits under the mailbox window. Open All takes one letter at a time, a third of a second apart: mail sent to the server in a burst is partly dropped, and a dropped take leaves the letter sitting there.")
        w:AddNote("Copy to ticked, in the Address Book, sends the letter's subject and text to every name you ticked. Attachments exist once and are never copied.")
    end
    optionsWindow:Show()
end

SLASH_OXEDHUBMAIL1 = "/oxmail"
SlashCmdList.OXEDHUBMAIL = function(msg)
    if not settings then return end
    msg = (msg or ""):lower()
    if msg == "book" then
        local window = BuildBook()
        ShowOnly(window)
        return
    end
    if msg == "all" then
        StartRun()
        return
    end
    local count = 0
    for _ in pairs(settings.contacts) do count = count + 1 end
    print(PREFIX .. (L["%s, %d names in the book. /oxmail all collects, /oxmail book opens it."])
        :format(settings.enabled == false and L["switched off"] or "on", count))
end

-- ── Registration ────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    BindSettings()

    if not OxedHub.ModuleAPI then
        if settings.enabled == true then Start() end
        return
    end

    OxedHub.ModuleAPI:Register({
        id       = "mail",
        name     = "Mail",
        version  = "1.1.0",
        updated  = 20261208,    -- address book: alts, friends, guild, notes, suggestions
        author   = "Oxed",
        category = "items",
        keywords = { "mail", "mailbox", "post", "letters", "open all", "address book", "contacts", "gold" },
        -- Clipped at about 100 characters on the card; detail goes in Options.
        desc     = "Open All, return, forward, an address book and bag attaching. Type /oxmail.",
        icon     = "Interface\\Icons\\INV_Letter_15",

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, config)
            settings = config
            if type(settings.contacts) ~= "table" then settings.contacts = {} end
            if type(settings.recent) ~= "table" then settings.recent = {} end
            if type(settings.alts) ~= "table" then settings.alts = {} end
            Start()
        end,

        OnDisable = function()
            Stop()
        end,
    })
end)
