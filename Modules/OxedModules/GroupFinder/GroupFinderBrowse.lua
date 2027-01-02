-- ============================================================================
-- Group Finder, file 4 of 6: the Find page. On the left the dungeons of a
-- category with how many groups each has, in the middle the list, and along
-- the bottom the player's own listing.
-- The file list and the rules are at the top of GroupFinderData.lua.
--
-- The list never moves under the mouse: while the pointer is on it, rows keep
-- their places and only their texts change. What came in meanwhile is sorted
-- in when the pointer leaves.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer
local GF = OxedHub.GroupFinder
local Private = GF._private

local K, ROLES, DISCORD = Private.K, Private.ROLES, Private.DISCORD
local DEFAULTS = Private.DEFAULTS
local On, Say, Call = Private.On, Private.Say, Private.Call
local ClassColoured, AgeText, ShortName = Private.ClassColoured, Private.AgeText, Private.ShortName
local RoleMark, RoleTexture, ClassTexture = Private.RoleMark, Private.RoleTexture, Private.ClassTexture
local InGroup, MyLevel = Private.InGroup, Private.MyLevel
local GetCategories, GetActivities, CategoryInfo = Private.GetCategories, Private.GetActivities, Private.CategoryInfo
local IsPicked, SetPicked, PickedIn, NameList = Private.IsPicked, Private.SetPicked, Private.PickedIn, Private.NameList
local Mode, SearchIfStale, Fit = Private.Mode, Private.SearchIfStale, Private.Fit
local OpenWhisper, WhereText = Private.OpenWhisper, Private.WhereText

local INK, INK_CODE, OnPaper = OxedHub.INK, OxedHub.INK_CODE, OxedHub.OnPaper

local settings
Private.OnSettings(function(s) settings = s end)

-- Where things are on the page, which is 876 x 538.
local SIDE_W, MAIN_X = 246, 256
local LIST_TOP, LIST_H = 72, 412
local ROW_H, HEAD_H = 41, 22
local SIDE_TOP, SIDE_ROW, SIDE_ROWS = 62, 20, 22

local page                   -- the page's frame, nil until the window is first opened
local ui = {}                -- its parts
local list = { rows = {}, shown = 0, suits = 0, hidden = 0, groups = 0, players = 0, total = 0, perActivity = {} }
local first, sideFirst = 0, 0   -- rows scrolled past, in the list and in the dungeons
local waiting = false        -- something changed while the mouse held the list still
local queued = false

local Rebuild, DrawRows, DrawSide, DrawTop, DrawBar, DrawStatus, DrawFilters, Everything

-- The row that ticks nothing, by what the category on the page holds.
local ALL_TEXT = {
    dungeons = "All dungeons", raids = "All raids", quests = "All quests and zones",
    pvp = "All battlegrounds", custom = "Everything",
}

local function AllText() return L[ALL_TEXT[Private.CategoryKind()] or "Everything"] end

-- ── Small parts, shared with the other pages ────────────────────────────────

-- Text in ink that may carry class colours and other bright codes.
local function NewText(parent, font, width)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetJustifyH("LEFT")
    if width then text:SetWidth(width) end
    if text.SetWordWrap then text:SetWordWrap(false) end
    return OnPaper(text)
end

local function Ink(fs, colour)
    fs:SetTextColor(colour[1], colour[2], colour[3])
end

-- A new EditBox takes the keyboard by itself, and the player cannot move:
-- SetAutoFocus(false) comes first.
local function NewEdit(parent, width, height)
    local ok, box = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
    if not ok or not box then
        box = CreateFrame("EditBox", nil, parent)
        box:SetAutoFocus(false)
        box:SetFontObject("ChatFontNormal")
        local bg = box:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.5)
    end
    box:SetAutoFocus(false)
    box:SetSize(width, height or 20)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

-- A tick box whose words can be clicked too, not only the little square.
local function NewCheck(parent, label, onClick)
    local box = OxedHub:PageCheck(parent, "", onClick)
    function box:SetLabel(text)
        self.text:SetText(text)
        self:SetHitRectInsets(0, -((self.text:GetStringWidth() or 0) + 2), 0, 0)
    end
    box:SetLabel(label)
    return box
end

-- A tooltip: a title and, when given, a longer text. Either may be a function
-- that answers at the moment the mouse arrives.
local function Tip(frame, title, text, anchor)
    if frame.SetMotionScriptsWhileDisabled then frame:SetMotionScriptsWhileDisabled(true) end
    frame:HookScript("OnEnter", function(self)
        local head, body = title, text
        if type(head) == "function" then head = head(self) end
        if type(body) == "function" then body = body(self) end
        if not head and not body then return end
        GameTooltip:SetOwner(self, anchor or "ANCHOR_TOP")
        if head then GameTooltip:AddLine(head, 1, 0.82, 0) end
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Shade(parent, layer, r, g, b, a)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    tex:SetColorTexture(r, g, b, a)
    return tex
end

local function Hover(parent)
    Shade(parent, "HIGHLIGHT", 0.35, 0.2, 0.05, 0.14):SetAllPoints()
end

-- The game closes a menu as soon as its owner is hidden, so the owner must be
-- something that stays on screen until a choice is made.
local function OpenMenu(owner, build)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, build)
        return true
    end
    return false
end

-- Words that are a button: "Show all".
local function NewLink(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.text = OxedHub:InkText(b, "GameFontNormalSmall", INK.bad)
    b.text:SetPoint("LEFT")
    function b:SetLabel(value)
        self.text:SetText(value)
        self:SetSize(math.max(10, (self.text:GetStringWidth() or 0) + 2), 16)
        self.line:SetWidth(math.max(8, self.text:GetStringWidth() or 0))
    end
    b.line = Shade(b, "ARTWORK", INK.bad[1], INK.bad[2], INK.bad[3], 0.6)
    b.line:SetHeight(1)
    b.line:SetPoint("BOTTOMLEFT", 0, 1)
    b:SetLabel(text)
    Hover(b)
    b:SetScript("OnClick", onClick)
    return b
end

-- ── What a row says ─────────────────────────────────────────────────────────

local function Held()
    return #list.rows > 0 and ui.list ~= nil and ui.list:IsMouseOver() == true
end

-- The five places of a group: { role, taken }, the open ones as far as known.
local function PlacesOf(entry)
    local places = {}
    if entry.source == "chat" then
        for _, role in ipairs(ROLES) do
            if entry.needs and entry.needs[role] then places[#places + 1] = { role = role } end
        end
        return places
    end
    local size = entry.size or 5
    if size > 5 or entry.numMembers > 5 then return nil end
    local taken = 0
    for _, role in ipairs(ROLES) do
        for _ = 1, (entry.have and entry.have[role]) or 0 do
            if taken < entry.numMembers then
                taken = taken + 1
                places[#places + 1] = { role = role, taken = true }
            end
        end
    end
    while taken < entry.numMembers do
        taken = taken + 1
        places[#places + 1] = { taken = true }
    end
    for _, role in ipairs(ROLES) do
        for _ = 1, (entry.remaining and entry.remaining[role]) or 0 do
            if #places < size then places[#places + 1] = { role = role } end
        end
    end
    while #places < size do places[#places + 1] = {} end
    return places
end

local function FillPlaces(row, entry)
    local mine, need = Private.MyRoles(), nil
    local places = {}
    row.size:SetText("")
    if entry.isSolo then
        need = Private.NeededRoles()
        for _, role in ipairs(ROLES) do
            if entry.roles and entry.roles[role] then places[#places + 1] = { role = role, taken = true, lit = need[role] } end
        end
    else
        places = PlacesOf(entry)
        if not places then
            places = {}
            row.size:SetText(("%d/%d"):format(entry.numMembers, entry.size or 40))
        end
    end
    for i, icon in ipairs(row.places) do
        local place = places[i]
        icon:SetShown(place ~= nil)
        icon.lit:SetShown(place ~= nil and ((place.lit or (not place.taken and place.role and mine and mine[place.role])) and true or false))
        if place then
            if place.role then
                icon:SetTexCoord(0, 1, 0, 1)
                RoleTexture(icon, place.role)
                icon:SetDesaturated(not place.taken and not (mine and mine[place.role]))
                icon:SetAlpha(place.taken and 1 or ((mine and mine[place.role]) and 0.9 or 0.35))
            else
                icon:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking")
                icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                icon:SetDesaturated(true)
                icon:SetAlpha(place.taken and 0.8 or 0.2)
            end
        end
    end
end

-- How a dungeon's levels stand to mine, as an ink: see Fit.
local FIT_COLOUR = { low = "bad", near = "warn", fits = "good", easy = "dull" }

local function LevelRange(low, high)
    return low == high and tostring(low) or (low .. "-" .. high)
end

-- The bold line and the small one below it.
local function RowTexts(entry)
    local name = ClassColoured(ShortName(entry.name or "?"), entry.classFile)
    if Private.WhisperedLately(entry.name) then name = "|TInterface\\ChatFrame\\UI-ChatWhisperIcon:12:12|t " .. name end
    local known
    if (entry.friends or 0) > 0 then
        known = entry.isSolo and L["friend"] or L["with a friend"]
    elseif (entry.guildmates or 0) > 0 then
        known = entry.isSolo and L["guild"] or L["with guildmates"]
    end
    local title, parts = nil, {}
    local where = WhereText(entry, 2)
    if entry.source == "chat" and #entry.dungeons == 0 and entry.comment ~= "" then where = nil end
    if entry.level then name = name .. "  " .. entry.level end
    if known then name = name .. "  " .. INK_CODE.good .. "(" .. known .. ")|r" end
    if entry.isSolo then
        title = name
        parts[1] = where
    elseif not where then
        -- No dungeon in the post: its own words are the best title.
        return entry.comment, name
    else
        title = where
        parts[1] = name
        -- One dungeon: its levels, in the colour they have in the left column.
        local places = entry.source == "chat" and entry.dungeons or entry.activityIDs
        local low, high = Private.LevelsOf(entry)
        if #places == 1 and low and entry.levelFit then
            title = title .. "  " .. INK_CODE[FIT_COLOUR[entry.levelFit]] .. LevelRange(low, high) .. "|r"
        end
    end
    if entry.hasSelf then title = L["Your own listing"] .. ": " .. where end
    if entry.comment and entry.comment ~= "" then
        parts[#parts + 1] = entry.comment
    elseif entry.said then
        parts[#parts + 1] = entry.said.comment       -- what they wrote in chat
    else
        parts[#parts + 1] = Private.StyleName(entry.playstyle)
        if entry.voice == DISCORD then parts[#parts + 1] = "Discord" end
        if entry.newbie then parts[#parts + 1] = L["new players welcome"] end
        if entry.area and entry.area ~= "" then parts[#parts + 1] = entry.area end
    end
    return title, table.concat(parts, ", ")
end

local function RowIcon(tex, entry)
    tex:SetTexCoord(0, 1, 0, 1)
    if entry.isSolo then
        ClassTexture(tex, entry.classFile)
        return
    end
    local dungeon
    if entry.source == "chat" then
        dungeon = entry.dungeons[1]
    else
        local about = entry.activityIDs[1]
        for _, id in ipairs(entry.activityIDs) do
            if IsPicked(id) then about = id break end
        end
        dungeon = about and Private.DungeonsOf(about)[1]
    end
    if dungeon then
        tex:SetTexture(Private.DungeonArt(dungeon))
    else
        tex:SetTexture(entry.source == "chat" and "Interface\\Icons\\INV_Letter_02" or CategoryInfo(settings.categoryID).icon)
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
end

local function OpenRoles(entry)
    local open = {}
    for _, role in ipairs(ROLES) do
        local left = entry.remaining and entry.remaining[role]
        if left and left > 0 then open[#open + 1] = RoleMark(role) .. " " .. left end
    end
    return #open > 0 and table.concat(open, "  ") or nil
end

local function RowTooltip(row, entry)
    local tip = GameTooltip
    tip:SetOwner(row, "ANCHOR_RIGHT")
    local who = ClassColoured(ShortName(entry.name or "?"), entry.classFile)
    if entry.level then who = who .. "  " .. entry.level end
    tip:AddLine(who, 1, 1, 1)
    tip:AddLine(WhereText(entry, 8), 1, 0.82, 0, true)
    if entry.comment and entry.comment ~= "" then tip:AddLine(entry.comment, 1, 1, 1, true) end
    if entry.said then tip:AddLine(L["From chat"] .. ": " .. entry.said.comment, 0.4, 0.8, 1, true) end
    if entry.source == "chat" then
        tip:AddLine(" ")
        if entry.remote then
            tip:AddLine(L["Through the Group Finder network"], 0.4, 0.8, 1)
        else
            local channel = entry.channel and entry.channel ~= "" and (": " .. entry.channel) or ""
            tip:AddLine(L["From chat"] .. channel, 0.4, 0.8, 1)
        end
        local now = GetTime()
        tip:AddDoubleLine(L["Last posted"], AgeText(now - entry.last), 0.7, 0.7, 0.7, 0.4, 1, 0.4)
        if entry.last - entry.first > 60 then
            tip:AddDoubleLine(L["First posted"], AgeText(now - entry.first), 0.7, 0.7, 0.7, 0.5, 0.7, 1)
        end
        if not entry.isSolo and entry.needs then
            local marks = {}
            for _, role in ipairs(ROLES) do
                if entry.needs[role] then marks[#marks + 1] = RoleMark(role) end
            end
            tip:AddLine(L["Looking for"] .. ": " .. table.concat(marks, " "), 1, 1, 1)
        end
    else
        if #entry.members > 0 and not entry.isSolo then
            tip:AddLine(" ")
            for i, member in ipairs(entry.members) do
                if i > 10 then
                    tip:AddLine("+" .. (#entry.members - 10), 0.7, 0.7, 0.7)
                    break
                end
                local left = RoleMark(member.role) .. " " .. ClassColoured(member.name or "?", member.classFile)
                local right = member.level and tostring(member.level) or ""
                if member.spec and member.spec ~= "" then right = member.spec .. " " .. right end
                tip:AddDoubleLine(left, right, 1, 1, 1, 0.8, 0.8, 0.8)
            end
        end
        local open = not entry.isSolo and OpenRoles(entry)
        if open then tip:AddLine(L["Room for"] .. ": " .. open, 1, 1, 1) end
        -- Bosses dead already: a raid half done is another offer than a fresh one.
        local dead = C_LFGList and Call(C_LFGList.GetSearchResultEncounterInfo, entry.id)
        if type(dead) == "table" and #dead > 0 then
            local names = {}
            for _, boss in ipairs(dead) do
                if not Private.IsSecret(boss) then names[#names + 1] = tostring(boss) end
            end
            tip:AddLine(L["Killed already"] .. ": " .. table.concat(names, ", "), 1, 0.5, 0.4, true)
        end
        if entry.area and entry.area ~= "" then tip:AddLine(entry.area, 0.7, 0.7, 0.7) end
        local style = Private.StyleName(entry.playstyle)
        if style then tip:AddLine(style, 0.7, 0.7, 0.7) end
        if entry.voice == DISCORD then tip:AddLine("Discord", 0.45, 0.55, 1) end
        if entry.newbie then tip:AddLine(L["Friendly to new players"], 0.4, 1, 0.4) end
        if entry.delisted then tip:AddLine(L["No longer listed"], 1, 0.3, 0.3) end
    end
    if not entry.hasSelf then
        tip:AddLine(" ")
        tip:AddLine(L["Click the row for more"], 0.6, 0.6, 0.6)
    end
    tip:Show()
end

-- It belongs to the list, not to the row: rows change under an open menu.
local function RowMenu(entry)
    local name = entry.name
    if not name or entry.hasSelf then return end
    local opened = OpenMenu(ui.list, function(_, root)
        root:CreateTitle(ShortName(name))
        local label, run = Private.RowAction(entry)
        if run then root:CreateButton(label, run) end
        root:CreateButton(L["Whisper"], function() OpenWhisper(name) end)
        if not entry.isSolo then
            root:CreateButton(L["Whisper your request"], function() OpenWhisper(name, Private.AskText(entry)) end)
            if entry.source == "chat" then
                root:CreateButton(L["Send the game's join request"], function() Private.RequestJoin(name) end)
            end
        end
        if not (entry.isSolo and run) then
            root:CreateButton(L["Invite"], function() Private.Invite(name) end)
        end
        root:CreateButton(L["Who"], function() Private.Who(name) end)
        local theyDeclined, iDeclined = Private.RowPast(entry)
        if theyDeclined then
            root:CreateButton(L["Forget that they declined"], function() Private.ForgetDeclined(name) end)
        end
        if iDeclined then
            root:CreateButton(L["Undo decline"], function() Private.UndoDecline(name) end)
        elseif entry.isSolo then
            root:CreateButton(L["Decline"], function() Private.Decline(name) end)
        end
        root:CreateButton(L["Hide this player"], function() Private.HidePlayer(name) end)
    end)
    if not opened then OpenWhisper(name) end
end

-- ── The list ────────────────────────────────────────────────────────────────

local rows, heads = {}, {}

local function NewRow()
    local row = CreateFrame("Button", nil, ui.list)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.stripe = Shade(row, "BACKGROUND", 0.35, 0.22, 0.1, 0.08)
    row.stripe:SetAllPoints()
    row.glow = Shade(row, "BORDER", 1, 0.5, 1, 0.16)        -- whisper pink
    row.glow:SetAllPoints()
    row.own = Shade(row, "BORDER", 1, 0.75, 0.2, 0.22)
    row.own:SetAllPoints()
    row.fit = Shade(row, "ARTWORK", INK.good[1], INK.good[2], INK.good[3], 0.9)
    row.fit:SetPoint("TOPLEFT", 0, -2)
    row.fit:SetPoint("BOTTOMLEFT", 0, 2)
    row.fit:SetWidth(3)
    Hover(row)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(32, 32)
    row.icon:SetPoint("LEFT", 9, 0)

    row.action = OxedHub:PageButton(row, 104, "", function(self)
        local entry = row.entry
        if not entry then return end
        -- Shift on a chat group: see the whisper first and change it.
        if IsShiftKeyDown() and entry.source == "chat" and not entry.isSolo then
            OpenWhisper(entry.name, Private.AskText(entry))
        elseif self.run then
            self.run()
        end
        SearchIfStale()
    end)
    row.action:SetPoint("RIGHT", -4, 0)
    Tip(row.action, function(self) return self:GetText() end, function(self)
        local text = self.about
        if text and row.entry and row.entry.source == "chat" and not row.entry.isSolo and self.run then
            text = text .. "\n\n" .. L["Shift-click to change the words first."]
        end
        return text
    end)

    row.whisper = CreateFrame("Button", nil, row)
    row.whisper:SetSize(20, 20)
    row.whisper:SetPoint("RIGHT", row.action, "LEFT", -6, 0)
    row.whisper:SetNormalTexture("Interface\\GossipFrame\\GossipGossipIcon")
    row.whisper:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    row.whisper:SetScript("OnClick", function()
        if row.entry then OpenWhisper(row.entry.name) end
    end)
    Tip(row.whisper, L["Whisper"])

    row.age = NewText(row, "GameFontHighlightSmall", 44)
    row.age:SetPoint("RIGHT", row.whisper, "LEFT", -6, 7)
    row.age:SetJustifyH("RIGHT")
    row.from = NewText(row, "GameFontHighlightSmall", 44)
    row.from:SetPoint("RIGHT", row.whisper, "LEFT", -6, -7)
    row.from:SetJustifyH("RIGHT")
    Ink(row.from, { 0.10, 0.35, 0.55 })

    row.places = {}
    for i = 1, 5 do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18)
        icon:SetPoint("RIGHT", row, "RIGHT", -186 - (5 - i) * 20, 0)
        icon.lit = Shade(row, "BORDER", 0.20, 0.65, 0.15, 0.45)
        icon.lit:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 2)
        icon.lit:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -2)
        row.places[i] = icon
    end
    row.size = NewText(row, "GameFontNormal", 90)
    row.size:SetPoint("RIGHT", row, "RIGHT", -186, 0)
    row.size:SetJustifyH("RIGHT")

    row.title = NewText(row, "GameFontNormal")
    row.title:SetPoint("TOPLEFT", 49, -6)
    row.title:SetPoint("TOPRIGHT", -292, -6)
    row.detail = NewText(row, "GameFontHighlightSmall")
    row.detail:SetPoint("TOPLEFT", 49, -22)
    row.detail:SetPoint("TOPRIGHT", -292, -22)

    row:SetScript("OnClick", function(self)
        if self.entry then
            GameTooltip:Hide()
            RowMenu(self.entry)
            SearchIfStale()
        end
    end)
    row:SetScript("OnEnter", function(self)
        if self.entry then RowTooltip(self, self.entry) end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function FillRow(row, entry, index)
    row.entry = entry
    row.stripe:SetShown(index % 2 == 0)
    row.fit:SetShown(entry.fit == true and not entry.tooHigh and not entry.hasSelf)
    row.own:SetShown(entry.hasSelf == true)
    row.glow:SetShown(Private.WhisperedLately(entry.name))
    local title, detail = RowTexts(entry)
    row.title:SetText(title)
    row.detail:SetText(detail)
    RowIcon(row.icon, entry)
    FillPlaces(row, entry)
    local seconds = Private.AgeOf(entry)
    row.age:SetText(seconds and AgeText(seconds) or "")
    row.from:SetText(entry.source == "chat" and (entry.remote and L["net"] or L["chat"]) or "")
    local label, run, about = Private.RowAction(entry)
    row.action:SetShown(label ~= nil)
    row.action:SetText(label or "")
    row.action.run, row.action.about = run, about
    row.action:SetEnabled(run ~= nil)
    row.whisper:SetShown(entry.name ~= nil and not entry.hasSelf)
    row.icon:SetDesaturated(run == nil and not entry.hasSelf)
    row:SetAlpha(entry.delisted and 0.55 or 1)
    row:Show()
end

local function HeightOf(item) return item.header and HEAD_H or ROW_H end

-- The furthest the list can be scrolled: the rows before the last full page.
local function MaxFirst()
    local room, n = LIST_H, #list.rows
    while n > 0 do
        room = room - HeightOf(list.rows[n])
        if room < 0 then break end
        n = n - 1
    end
    return n
end

DrawRows = function()
    if not page then return end
    local furthest = MaxFirst()
    first = math.max(0, math.min(first, furthest))
    local y, usedRows, usedHeads = 0, 0, 0
    for i = first + 1, #list.rows do
        local item = list.rows[i]
        local height = HeightOf(item)
        if y + height > LIST_H then break end
        local frame
        if item.header then
            usedHeads = usedHeads + 1
            frame = heads[usedHeads]
            if not frame then
                frame = CreateFrame("Frame", nil, ui.list)
                frame:SetHeight(HEAD_H)
                frame.text = OxedHub:InkText(frame, "GameFontNormal", INK.label)
                frame.text:SetPoint("LEFT", 9, -2)
                local line = Shade(frame, "ARTWORK", 0.35, 0.22, 0.1, 0.35)
                line:SetHeight(1)
                line:SetPoint("LEFT", frame.text, "RIGHT", 8, 0)
                line:SetPoint("RIGHT", -6, -2)
                heads[usedHeads] = frame
            end
            frame.text:SetText(item.header)
            frame:Show()
        else
            usedRows = usedRows + 1
            frame = rows[usedRows]
            if not frame then
                frame = NewRow()
                rows[usedRows] = frame
            end
            FillRow(frame, item, i)
        end
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", ui.list, "TOPLEFT", 0, -y)
        frame:SetPoint("TOPRIGHT", ui.list, "TOPRIGHT", -14, -y)
        y = y + height
    end
    for i = usedRows + 1, #rows do
        rows[i].entry = nil
        rows[i]:Hide()
    end
    for i = usedHeads + 1, #heads do heads[i]:Hide() end
    ui.listBar:Sync(first, furthest, usedRows + usedHeads, #list.rows)
end

-- ── Nothing to show ─────────────────────────────────────────────────────────
-- An empty list says why, and offers what to do about it.

local function Empty(title, text, ...)
    ui.empty:SetShown(title ~= nil)
    if not title then return end
    ui.empty.title:SetText(title)
    ui.empty.text:SetText(text or "")
    local buttons, width = { ... }, 0
    for i, b in ipairs(ui.empty.buttons) do
        local want = buttons[i]
        b:SetShown(want ~= nil)
        if want then
            b:SetText(want[1])
            b.run = want[2]
            width = width + b:GetWidth() + (i > 1 and 6 or 0)
        end
    end
    ui.empty.buttons[1]:SetPoint("TOPLEFT", ui.empty, "TOP", -width / 2, -74)
end

local function ShowAll()
    Private.ResetFilters()
    if ui.search then ui.search:SetText("") end
    SearchIfStale()
    Everything()
end

-- No search after this one, nor after List me and Remove listing below: each
-- needs a click of its own, and the next click anywhere brings the search.
local function PostInChat()
    local text, named = Private.PostText()
    if not named then
        Say(L["Tick at least one dungeon on the left first."])
        return
    end
    Private.SendPost(text)
end

local function DrawEmpty()
    if #list.rows > 0 then
        Empty(nil)
        return
    end
    local state = Private.SearchState()
    local can, why = Private.CanSearch()
    local groups = Mode() == "groups"
    local picked = PickedIn()
    local switch = groups and list.players > 0 and { L["Show %d players"]:format(list.players), function() Private.SetMode("players") Everything() end }
        or (not groups and list.groups > 0) and { L["Show %d groups"]:format(list.groups), function() Private.SetMode("groups") Everything() end } or nil
    local listMe = Private.CanList() and not Private.MyListing() and #picked > 0 and can
        and { InGroup() and L["List my group"] or L["List me"], function() Private.ListMe() end } or nil
    local post = #picked > 0 and { L["Post in chat"], PostInChat } or nil
    local buttons = {}
    local function Add(button) if button and #buttons < 3 then buttons[#buttons + 1] = button end end

    if state.searching then
        Empty(L["Searching..."], nil)
    elseif list.hidden > 0 then
        Add({ L["Show all"], ShowAll })
        Add(switch)
        Empty(L["Your filters hide everything here"], L["%d more would show without them."]:format(list.hidden), unpack(buttons))
    elseif state.failed then
        Empty(L["The game did not answer"], L["Its group finder is slow at times. Try again in a moment."],
            { L["Refresh"], function() Private.Search() end })
    elseif not can then
        Add(post)
        Empty(L["Only posts from chat for now"], why, unpack(buttons))
    else
        if #picked > 0 and list.total > 0 then
            Add({ AllText(), function() Private.ClearPicks() Everything() end })
        end
        Add(switch)
        Add(listMe)
        Add(post)
        local title = groups and L["No groups here right now"] or L["Nobody is looking here right now"]
        local text
        if #picked == 0 then
            text = L["Tick the dungeons you want on the left. Then you can list yourself, and groups will find you."]
        elseif Private.MyListing() then
            text = L["You are listed, so others can find you. New ones show up here by themselves from chat."]
        else
            text = groups and L["Do not wait: list yourself, and groups that need you will find you."]
                or L["Do not wait: list your group, and players will find you."]
        end
        Empty(title, text, unpack(buttons))
    end
end

-- ── The line below the list ─────────────────────────────────────────────────

DrawStatus = function()
    if not page then return end
    local groups = Mode() == "groups"
    local state = Private.SearchState()
    local text
    if Held() and waiting then
        text = L["The list waits while your mouse is on it."]
    elseif state.secret then
        text = L["Some details are hidden in a boss fight."]
    elseif #list.rows > 0 then
        if groups and not Private.MyRoles() then
            text = L["Choose the role you play above, and the groups that need it come first."]
        else
            text = (groups and L["Groups that need you: %d of %d"] or L["Players who suit you: %d of %d"]):format(list.suits, groups and list.groups or list.players)
        end
    else
        text = ""
    end
    ui.status:SetText(text)
    ui.hiddenText:SetShown(list.hidden > 0 and #list.rows > 0)
    ui.showAll:SetShown(list.hidden > 0 and #list.rows > 0)
    ui.hiddenText:SetText(L["Hidden by filters: %d"]:format(list.hidden))

    ui.refresh:SetEnabled(not state.searching and Private.CanSearch())
    if state.searching then
        ui.updated:SetText(L["Searching..."])
    elseif state.failed then
        ui.updated:SetText(L["No answer"])
    elseif state.age then
        ui.updated:SetText(L["Updated %s ago"]:format(AgeText(state.age)))
    else
        ui.updated:SetText("")
    end
end

-- ── My own listing, along the bottom ────────────────────────────────────────

DrawBar = function()
    if not page then return end
    local listing = Private.MyListing()
    local picked = PickedIn()
    local can = Private.CanSearch()
    local canList = Private.CanList()
    local differs = listing ~= nil and canList and Private.ListingDiffers(listing)
    local text
    if listing then
        text = (InGroup() and L["Your group is listed: %s"] or L["You are listed: %s"]):format(NameList(listing.ids, 3))
        if listing.age then text = text .. "  (" .. AgeText(listing.age) .. ")" end
    elseif not can then
        text = L["Tick dungeons on the left and post in chat to be found."]
    elseif not canList then
        text = L["Only the group's leader can list it."]
    elseif #picked == 0 then
        text = L["Want to be found? Tick dungeons on the left and list yourself."]
    else
        text = (InGroup() and L["Your group is not listed yet: %s"] or L["You are not listed yet: %s"]):format(NameList(picked, 3))
    end
    ui.barText:SetText(text)
    ui.barDot:SetColorTexture(listing and 0.15 or 0.5, listing and 0.6 or 0.4, listing and 0.15 or 0.3, 1)

    ui.listMe:SetShown(listing == nil or differs)
    ui.listMe:SetText(listing and L["Update"] or (InGroup() and L["List my group"] or L["List me"]))
    ui.listMe:SetEnabled(can and canList and #picked > 0)
    ui.delist:SetShown(listing ~= nil and canList)
    ui.postChat:SetEnabled(#picked > 0)
    -- Right to left, whichever of them are there.
    local last
    for _, b in ipairs({ ui.postChat, ui.delist, ui.listMe }) do
        if b:IsShown() then
            b:ClearAllPoints()
            if last then b:SetPoint("RIGHT", last, "LEFT", -4, 0) else b:SetPoint("RIGHT", ui.bar, "RIGHT", -4, 0) end
            last = b
        end
    end
    ui.barText:SetPoint("RIGHT", last, "LEFT", -8, 0)
end

-- ── The bar above the list ──────────────────────────────────────────────────

local ROLE_NAME = { TANK = "Tank", HEALER = "Healer", DAMAGER = "Damage" }

local function NewRole(role)
    local b = CreateFrame("Button", nil, page)
    b:SetSize(28, 28)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    RoleTexture(b.icon, role)
    b.tick = b:CreateTexture(nil, "OVERLAY")
    b.tick:SetSize(20, 20)
    b.tick:SetPoint("BOTTOMRIGHT", 6, -5)
    b.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    function b:SetOn(on)
        self.on = on and true or false
        self.icon:SetDesaturated(not self.on)
        self.icon:SetAlpha(self.on and 1 or 0.4)
        self.tick:SetShown(self.on)
    end
    b:SetScript("OnClick", function(self)
        if Mode() == "groups" then
            Private.SetMyRole(role, not self.on)
        else
            Private.SetNeeded(role, not self.on)
        end
        SearchIfStale()
        Everything()
    end)
    Tip(b, function() return L[ROLE_NAME[role]] end, function()
        if Mode() == "groups" then
            return L["A role you play. Groups that need it come first, and the game's group finder lists you with it."]
        end
        return L["A role you need. It starts with what your group still lacks; click to change it."]
    end)
    return b
end

DrawTop = function()
    if not page then return end
    local groups = Mode() == "groups"
    ui.groupsTab:SetLabel(L["Find a group"] .. " (" .. list.groups .. ")")
    ui.playersTab:SetLabel(L["Find players"] .. " (" .. list.players .. ")")
    ui.groupsTab:SetActive(groups)
    ui.playersTab:SetActive(not groups)

    ui.roleLabel:SetText(groups and L["I play"] or L["I need"])
    local can, on = Private.ClassRoles(), groups and (Private.MyRoles() or {}) or (Private.NeededRoles())
    local previous
    for _, role in ipairs(ROLES) do
        local b = ui.roles[role]
        -- A role my class cannot play is not offered.
        b:SetShown(not groups or can[role] or on[role] == true)
        b:SetOn(on[role])
        if b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("LEFT", previous or ui.roleLabel, "RIGHT", previous and 6 or 8, 0)
            previous = b
        end
    end
    ui.suits:ClearAllPoints()
    ui.suits:SetPoint("LEFT", previous or ui.roleLabel, "RIGHT", 12, 0)
    ui.suits:SetChecked(settings.suitsOnly)
    ui.suits:SetLabel(groups and L["Only groups that need me"] or L["Only these roles"])

    local count = Private.FilterCount()
    ui.filters:SetText(count > 0 and (L["Filters"] .. " (" .. count .. ")") or L["Filters"])
    DrawFilters()
end

-- ── The filters ─────────────────────────────────────────────────────────────

local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function ClassName(classFile)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]) or classFile
end

local function PresetMenu(owner)
    ui.panel.inMenu = OpenMenu(owner, function(_, root)
        local any = false
        for i = 1, 3 do
            local name = Private.PresetName(i)
            if name then
                if not any then root:CreateTitle(L["Use"]) end
                any = true
                root:CreateButton(i .. ". " .. name, function()
                    Private.UsePreset(i)
                    SearchIfStale()
                    Everything()
                end)
            end
        end
        root:CreateTitle(L["Save the filters and dungeons as"])
        for i = 1, 3 do
            root:CreateButton(L["Preset %d"]:format(i), function()
                Private.SavePreset(i)
                Say(L["Saved as preset %d."]:format(i))
            end)
        end
    end)
end

local function Changed()
    SearchIfStale()
    Everything()
end

local function BuildFilters()
    local panel = CreateFrame("Frame", nil, page, BackdropTemplateMixin and "BackdropTemplate" or nil)
    ui.panel = panel
    panel:Hide()
    panel:SetSize(316, 396)
    panel:SetPoint("TOPRIGHT", ui.filters, "BOTTOMRIGHT", 0, -4)
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    OxedHub:Parchment(panel)

    local y = -14
    local function Title(text)
        local title = OxedHub:InkText(panel, "GameFontNormal", INK.label)
        title:SetPoint("TOPLEFT", 16, y)
        title:SetText(text)
        y = y - 18
    end
    local function Box(x, label, get, set)
        local box = NewCheck(panel, label, function(on)
            set(on)
            Changed()
        end)
        box:SetPoint("TOPLEFT", x, y)
        box.get = get
        ui.boxes[#ui.boxes + 1] = box
        return box
    end
    local function Flag(x, label, key)
        return Box(x, label, function() return settings[key] end, function(on) settings[key] = on end)
    end
    ui.boxes = {}

    Title(L["Level"])
    local function Level(label, value)
        return Box(14, label, function() return settings.levelMode == value end, function() settings.levelMode = value end)
    end
    Level(L["Any level"], "any")
    y = y - 22
    ui.near = Level("", "near")
    y = y - 22
    ui.range = Level(L["Levels from"], "range")
    local function Number(key)
        local box = NewEdit(panel, 28, 18)
        box:SetNumeric(true)
        box:SetMaxLetters(2)
        box:SetScript("OnTextChanged", function(self, byUser)
            if not byUser then return end
            settings[key] = tonumber(self:GetText()) or 0
            settings.levelMode = "range"
            Everything()
        end)
        return box
    end
    ui.levelMin = Number("levelMin")
    ui.levelMin:SetPoint("LEFT", ui.range.text, "RIGHT", 12, 0)
    local to = OxedHub:InkText(panel, "GameFontHighlightSmall")
    to:SetPoint("LEFT", ui.levelMin, "RIGHT", 6, 0)
    to:SetText(L["to"])
    ui.levelMax = Number("levelMax")
    ui.levelMax:SetPoint("LEFT", to, "RIGHT", 12, 0)
    y = y - 30

    Title(L["Groups"])
    Flag(14, L["Already has a tank"], "hasTank")
    Flag(164, L["Already has a healer"], "hasHealer")
    y = y - 22
    Flag(14, L["With Discord"], "discordOnly")
    Flag(164, L["New players welcome"], "newbieOnly")
    y = y - 22
    Flag(14, L["Show group posts from chat"], "showChat")
    y = y - 30

    local styles = {}
    for i = 1, 4 do
        local name = Private.StyleName(i)
        if name then styles[#styles + 1] = { i, name } end
    end
    if #styles > 0 then
        Title(L["Playstyle"])
        for n, style in ipairs(styles) do
            local i = style[1]
            Box(n % 2 == 1 and 14 or 164, style[2], function() return not settings.hiddenStyles[i] end,
                function(on) settings.hiddenStyles[i] = (not on) or nil end)
            if n % 2 == 0 or n == #styles then y = y - 22 end
        end
        y = y - 8
    end

    Title(L["Players of these classes"])
    ui.classes = {}
    for i, classFile in ipairs(CLASS_ORDER) do
        local b = CreateFrame("Button", nil, panel)
        b:SetSize(28, 28)
        b:SetPoint("TOPLEFT", 16 + (i - 1) * 32, y - 2)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        ClassTexture(b.icon, classFile)
        b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
        b:SetScript("OnClick", function()
            settings.hiddenClasses[classFile] = (not settings.hiddenClasses[classFile]) or nil
            Changed()
        end)
        Tip(b, function() return ClassColoured(ClassName(classFile), classFile) end, function()
            return settings.hiddenClasses[classFile] and L["Hidden. Click to show them."] or L["Shown. Click to hide them."]
        end)
        b.classFile = classFile
        ui.classes[i] = b
    end
    y = y - 42

    local reset = OxedHub:PageButton(panel, 136, L["Reset filters"], ShowAll)
    reset:SetPoint("TOPLEFT", 14, y)
    local presets = OxedHub:PageButton(panel, 136, L["Presets"], function(self) PresetMenu(self) end)
    presets:SetPoint("LEFT", reset, "RIGHT", 8, 0)
    Tip(presets, L["Presets"], L["Keeps the filters and ticked dungeons as they are now, to bring them back with one click."])
    panel:SetHeight(-y + 36)

    -- A click anywhere else closes it. The Filters button has its own opinion,
    -- and the click after Presets belongs to its menu: with this panel gone the
    -- game would close the menu before the choice is made.
    panel:SetScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
    panel:SetScript("OnHide", function(self)
        self.inMenu = nil
        self:UnregisterAllEvents()
    end)
    panel:SetScript("OnEvent", function(self)
        if self.inMenu then
            self.inMenu = nil
        elseif not self:IsMouseOver() and not ui.filters:IsMouseOver() then
            self:Hide()
        end
    end)
end

DrawFilters = function()
    if not (ui.panel and ui.panel:IsShown()) then return end
    for _, box in ipairs(ui.boxes) do box:SetChecked(box.get() and true or false) end
    ui.near:SetLabel(L["Within %d levels of mine"]:format(tonumber(settings.levelNear) or DEFAULTS.levelNear))
    for key, box in pairs({ levelMin = ui.levelMin, levelMax = ui.levelMax }) do
        local value = tonumber(settings[key]) or 0
        if not box:HasFocus() then box:SetText(value > 0 and tostring(value) or "") end
    end
    for _, b in ipairs(ui.classes) do
        local on = not settings.hiddenClasses[b.classFile]
        b.icon:SetDesaturated(not on)
        b.icon:SetAlpha(on and 1 or 0.35)
    end
end

-- ── The dungeons on the left ────────────────────────────────────────────────

local FIT_TEXT = {
    low = "Too high for your level", near = "Just above your level",
    fits = "Right for your level", easy = "Easy at your level",
}

-- What the column holds: the "All" row, the ones of my level, then the rest.
local function SideItems()
    local items, mine, rest = { { all = true } }, {}, {}
    for _, activity in ipairs(GetActivities(settings.categoryID)) do
        local to = Private.IsMyLevel(activity) and mine or rest
        to[#to + 1] = { activity = activity, fit = Fit(activity.min, activity.max) }
    end
    if #mine > 0 then
        items[#items + 1] = { header = L["For your level"], mine = true }
        for _, item in ipairs(mine) do items[#items + 1] = item end
        if #rest > 0 then items[#items + 1] = { header = L["Other levels"] } end
    end
    for _, item in ipairs(rest) do items[#items + 1] = item end
    return items
end

local function NewSideRow(i)
    local row = CreateFrame("Button", nil, ui.side)
    row:SetHeight(SIDE_ROW)
    row:SetPoint("TOPLEFT", ui.side, "TOPLEFT", 0, -(i - 1) * SIDE_ROW)
    row:SetPoint("TOPRIGHT", ui.side, "TOPRIGHT", -14, -(i - 1) * SIDE_ROW)
    row.on = Shade(row, "BACKGROUND", 0.35, 0.22, 0.1, 0.16)
    row.on:SetAllPoints()
    row.hover = Shade(row, "HIGHLIGHT", 0.35, 0.2, 0.05, 0.14)
    row.hover:SetAllPoints()
    row.box = row:CreateTexture(nil, "ARTWORK")
    row.box:SetSize(20, 20)
    row.box:SetPoint("LEFT", 1, 0)
    row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    row.tick = row:CreateTexture(nil, "OVERLAY")
    row.tick:SetSize(20, 20)
    row.tick:SetPoint("LEFT", 1, 0)
    row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.count = OxedHub:InkText(row, "GameFontNormalSmall")
    row.count:SetPoint("RIGHT", -4, 0)
    row.count:SetWidth(26)
    row.count:SetJustifyH("RIGHT")
    row.levels = OxedHub:InkText(row, "GameFontHighlightSmall")
    row.levels:SetPoint("RIGHT", -32, 0)
    row.levels:SetWidth(36)
    row.levels:SetJustifyH("RIGHT")
    row.name = OxedHub:InkText(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 23, 0)
    row.name:SetPoint("RIGHT", row.levels, "LEFT", -2, 0)
    row.header = OxedHub:InkText(row, "GameFontNormalSmall", INK.label)
    row.header:SetPoint("LEFT", 4, -2)

    row:SetScript("OnClick", function(self)
        local item = self.item
        if not item then return end
        if item.all then
            Private.ClearPicks()
        elseif item.header then
            if not item.mine then return end
            Private.PickMyLevel(not Private.MyLevelPicked())
        else
            SetPicked(item.activity.id, not IsPicked(item.activity.id))
        end
        first = 0
        SearchIfStale()
        Everything()
    end)
    Tip(row, function(self)
        local item = self.item
        if not item or item.all then return nil end
        if item.header then return item.mine and L["Every dungeon of your level"] or nil end
        return item.activity.name
    end, function(self)
        local item = self.item
        if not item or item.all or item.header then return nil end
        local activity, lines = item.activity, {}
        if activity.min then
            lines[1] = L["Levels %d to %d"]:format(activity.min, activity.max)
            lines[2] = item.fit and L[FIT_TEXT[item.fit]]
        end
        lines[#lines + 1] = L["Click to tick it. Several can be ticked at once."]
        return table.concat(lines, "\n")
    end, "ANCHOR_RIGHT")
    return row
end

local function FillSideRow(row, item)
    row.item = item
    row:SetShown(item ~= nil)
    if not item then return end
    local header = item.header ~= nil
    row.header:SetShown(header)
    row.box:SetShown(not header)
    row.name:SetShown(not header)
    row.count:SetShown(not header)
    row.levels:SetShown(not header)
    row.hover:SetAlpha((not header or item.mine) and 1 or 0)
    if header then
        row.on:Hide()
        row.tick:Hide()
        local text = item.header
        if item.mine then
            text = text .. "  " .. INK_CODE.bad .. (Private.MyLevelPicked() and L["untick all"] or L["tick all"]) .. "|r"
        end
        row.header:SetText(text)
        return
    end
    local ticked, count
    if item.all then
        ticked, count = #PickedIn() == 0, list.total
        row.name:SetText(AllText())
        row.levels:SetText("")
    else
        local activity = item.activity
        ticked, count = IsPicked(activity.id), list.perActivity[activity.id] or 0
        row.name:SetText(activity.name)
        row.levels:SetText(activity.min and LevelRange(activity.min, activity.max) or "")
        Ink(row.levels, INK[FIT_COLOUR[item.fit] or "dull"])
    end
    row.tick:SetShown(ticked)
    row.on:SetShown(ticked and not item.all)
    row.count:SetText(count > 0 and tostring(count) or "")
    Ink(row.name, (ticked or count > 0 or item.all) and INK.text or INK.dull)
end

DrawSide = function()
    if not page then return end
    for i, category in ipairs(GetCategories()) do
        local b = ui.categories[i]
        if b then
            b.id, b.name = category.id, category.name
            b.icon:SetTexture(CategoryInfo(category.id).icon)
            local on = category.id == settings.categoryID
            b.selected:SetShown(on)
            b.icon:SetDesaturated(not on)
            b.icon:SetAlpha(on and 1 or 0.7)
            b:Show()
        end
    end
    for i = #GetCategories() + 1, #ui.categories do ui.categories[i]:Hide() end
    ui.category:SetText(Private.CategoryName(settings.categoryID))

    local items = SideItems()
    local furthest = math.max(0, #items - SIDE_ROWS)
    sideFirst = math.max(0, math.min(sideFirst, furthest))
    for i = 1, SIDE_ROWS do FillSideRow(ui.sideRows[i], items[i + sideFirst]) end
    ui.sideBar:Sync(sideFirst, furthest, SIDE_ROWS, #items)
    ui.sideEmpty:SetShown(#items <= 1)
    ui.tell:SetChecked(settings.alertChat)
end

-- ── Drawing it ──────────────────────────────────────────────────────────────

local function Query()
    return ui.search and ui.search:GetText() or ""
end

-- fresh: the list, when it is made already.
Everything = function(fresh)
    if not (page and page:IsVisible()) then return end
    waiting = false
    list = fresh or Private.BuildList(Query())
    DrawRows()
    DrawEmpty()
    DrawSide()
    DrawTop()
    DrawStatus()
    DrawBar()
end

-- The same rows in the same places: nothing would move under the mouse.
local function SameOrder(a, b)
    if #a ~= #b then return false end
    for i, item in ipairs(a) do
        local other = b[i]
        if item.header ~= other.header or item.name ~= other.name or item.source ~= other.source
            or item.isSolo ~= other.isSolo then
            return false
        end
    end
    return true
end

-- New results or chat posts: sorted in at once, or when the mouse leaves.
Rebuild = function(force)
    queued = false
    if not (page and page:IsVisible()) then return end
    local fresh = Private.BuildList(Query())
    if Held() and not force and not SameOrder(list.rows, fresh.rows) then
        waiting = true
        DrawRows()
        DrawStatus()
        return
    end
    Everything(fresh)
end

-- Chat and search updates come in bursts: one pass serves them all.
On("list", function()
    if queued or not (page and page:IsVisible()) then return end
    queued = true
    C_Timer.After(0.4, function() Rebuild() end)
end)
On("listnow", function(force) Rebuild(force) end)
On("listing", function()
    if page and page:IsVisible() then
        DrawBar()
        DrawTop()
    end
end)

-- Twice a second: lets go of the list once the mouse has left it. The ages and
-- the line below follow every second, the whole page every ten.
local elapsedHalf, beats = 0, 0
local function OnUpdate(_, elapsed)
    elapsedHalf = elapsedHalf + elapsed
    if elapsedHalf < 0.5 then return end
    elapsedHalf = 0
    beats = beats + 1
    if (waiting and not Held()) or beats % 20 == 0 then
        Rebuild()
    elseif beats % 2 == 0 then
        DrawRows()
        DrawStatus()
        DrawBar()
    end
end

-- ── Building it ─────────────────────────────────────────────────────────────

local function BuildSide()
    ui.categories = {}
    for i = 1, 6 do
        local b = CreateFrame("Button", nil, page)
        b:SetSize(32, 32)
        b:SetPoint("TOPLEFT", 2 + (i - 1) * 40, 0)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.selected = b:CreateTexture(nil, "OVERLAY")
        b.selected:SetPoint("TOPLEFT", -3, 3)
        b.selected:SetPoint("BOTTOMRIGHT", 3, -3)
        b.selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
        b.selected:SetBlendMode("ADD")
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetScript("OnClick", function(self)
            settings.categoryID = self.id
            first, sideFirst = 0, 0
            SearchIfStale()
            Everything()
        end)
        Tip(b, function(self) return self.name end)
        ui.categories[i] = b
    end
    ui.category = OxedHub:InkText(page, "GameFontNormal")
    ui.category:SetPoint("TOPLEFT", 3, -41)
    ui.category:SetWidth(SIDE_W - 6)

    ui.side = CreateFrame("Frame", nil, page)
    ui.side:SetPoint("TOPLEFT", 0, -SIDE_TOP)
    ui.side:SetSize(SIDE_W, SIDE_ROWS * SIDE_ROW)
    ui.side:EnableMouseWheel(true)
    ui.side:SetScript("OnMouseWheel", function(_, delta)
        sideFirst = sideFirst - delta * 3
        DrawSide()
    end)
    Shade(ui.side, "BACKGROUND", 0.35, 0.22, 0.1, 0.07):SetAllPoints()
    ui.sideRows = {}
    for i = 1, SIDE_ROWS do ui.sideRows[i] = NewSideRow(i) end
    ui.sideEmpty = OxedHub:InkText(ui.side, "GameFontHighlightSmall", INK.dull)
    ui.sideEmpty:SetPoint("TOPLEFT", 8, -28)
    ui.sideEmpty:SetWidth(SIDE_W - 30)
    ui.sideEmpty:SetWordWrap(true)
    ui.sideEmpty:SetText(L["The game offers nothing to choose here right now."])
    ui.sideBar = OxedHub.UIComponents.Scroll.CreateMinimalBar(ui.side, -2, SIDE_ROWS * SIDE_ROW - 4, function(row)
        sideFirst = row
        DrawSide()
    end, -2)

    ui.tell = NewCheck(page, L["Tell me about new posts"], function(on) settings.alertChat = on end)
    ui.tell:SetPoint("BOTTOMLEFT", 0, 2)
    Tip(ui.tell, L["Tell me about new posts"], L["With this window closed, a new chat post for a dungeon you ticked shows a small card on screen. With no dungeon ticked nothing is shown."])
end

local function BuildTop()
    local CreateTab = OxedHub.UIComponents.Button.CreateTab
    local function ModeTab(mode, x)
        local b = CreateTab(page, 170, "", function()
            Private.SetMode(mode)
            first = 0
            SearchIfStale()
            Everything()
        end, 26)
        b:SetPoint("TOPLEFT", MAIN_X + x, 0)
        return b
    end
    ui.groupsTab = ModeTab("groups", 0)
    ui.playersTab = ModeTab("players", 174)

    ui.refresh = OxedHub:PageButton(page, 92, L["Refresh"], function() Private.Search() end)
    ui.refresh:SetPoint("TOPRIGHT", 0, -2)
    Tip(ui.refresh, L["Refresh"], L["Asks the game for its listings again. It happens by itself too, whenever you click something here and the list is older than half a minute. Posts from chat arrive on their own."])
    ui.updated = OxedHub:InkText(page, "GameFontHighlightSmall", INK.label)
    ui.updated:SetPoint("RIGHT", ui.refresh, "LEFT", -8, 0)
    ui.updated:SetPoint("LEFT", ui.playersTab, "RIGHT", 8, 0)
    ui.updated:SetJustifyH("RIGHT")

    ui.roleLabel = OxedHub:InkText(page, "GameFontNormal")
    ui.roleLabel:SetPoint("TOPLEFT", MAIN_X + 2, -43)
    ui.roles = {}
    for _, role in ipairs(ROLES) do ui.roles[role] = NewRole(role) end
    ui.suits = NewCheck(page, "", function(on)
        settings.suitsOnly = on
        first = 0
        Changed()
    end)

    ui.filters = OxedHub:PageButton(page, 112, L["Filters"], function()
        ui.panel:SetShown(not ui.panel:IsShown())
        DrawFilters()
    end)
    ui.filters:SetPoint("TOPRIGHT", 0, -38)
    ui.search = OxedHub:PageSearch(page, 140, function()
        first = 0
        Everything()
    end)
    ui.search:SetPoint("RIGHT", ui.filters, "LEFT", -8, 0)
    Tip(ui.search, L["Filter by text"], L["Name, dungeon, class or message. Space: all the words. a||b: either. !word: without it."])
end

local function BuildList()
    ui.list = CreateFrame("Frame", nil, page)
    ui.list:SetPoint("TOPLEFT", MAIN_X, -LIST_TOP)
    ui.list:SetPoint("TOPRIGHT", 0, -LIST_TOP)
    ui.list:SetHeight(LIST_H)
    ui.list:EnableMouseWheel(true)
    ui.list:SetScript("OnMouseWheel", function(_, delta)
        first = first - delta * 2
        DrawRows()
    end)
    Shade(ui.list, "BACKGROUND", 0.35, 0.22, 0.1, 0.10):SetAllPoints()
    ui.listBar = OxedHub.UIComponents.Scroll.CreateMinimalBar(ui.list, -2, LIST_H - 4, function(row)
        first = row
        DrawRows()
    end, -2)

    local empty = CreateFrame("Frame", nil, ui.list)
    empty:SetPoint("TOPLEFT", 40, -110)
    empty:SetPoint("TOPRIGHT", -40, -110)
    empty:SetHeight(110)
    empty.title = OxedHub:InkText(empty, "GameFontNormalLarge")
    empty.title:SetPoint("TOPLEFT")
    empty.title:SetPoint("TOPRIGHT")
    empty.title:SetJustifyH("CENTER")
    empty.text = OxedHub:InkText(empty, "GameFontHighlight", INK.label)
    empty.text:SetPoint("TOPLEFT", 0, -26)
    empty.text:SetPoint("TOPRIGHT", 0, -26)
    empty.text:SetJustifyH("CENTER")
    empty.text:SetWordWrap(true)
    empty.buttons = {}
    for i = 1, 3 do
        local b = OxedHub:PageButton(empty, 150, "", function(self)
            if self.run then self.run() end
        end)
        if i > 1 then b:SetPoint("LEFT", empty.buttons[i - 1], "RIGHT", 6, 0) end
        empty.buttons[i] = b
    end
    ui.empty = empty

    ui.status = OxedHub:InkText(page, "GameFontHighlightSmall", INK.label)
    ui.status:SetPoint("TOPLEFT", MAIN_X + 4, -(LIST_TOP + LIST_H + 5))
    ui.showAll = NewLink(page, L["Show all"], ShowAll)
    ui.showAll:SetPoint("TOPRIGHT", -4, -(LIST_TOP + LIST_H + 3))
    ui.hiddenText = OxedHub:InkText(page, "GameFontHighlightSmall", INK.label)
    ui.hiddenText:SetPoint("TOPRIGHT", ui.showAll, "TOPLEFT", -8, -2)     -- level with the status
    ui.status:SetPoint("TOPRIGHT", ui.hiddenText, "TOPLEFT", -8, 0)
end

local function BuildBar()
    ui.bar = CreateFrame("Frame", nil, page)
    ui.bar:SetPoint("BOTTOMLEFT", MAIN_X, 0)
    ui.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    ui.bar:SetHeight(30)
    Shade(ui.bar, "BACKGROUND", 0.35, 0.22, 0.1, 0.18):SetAllPoints()
    ui.barDot = ui.bar:CreateTexture(nil, "ARTWORK")
    ui.barDot:SetSize(8, 8)
    ui.barDot:SetPoint("LEFT", 8, 0)
    ui.barText = OxedHub:InkText(ui.bar, "GameFontHighlightSmall")
    ui.barText:SetPoint("LEFT", 22, 0)

    ui.listMe = OxedHub:PageButton(ui.bar, 112, "", function() Private.ListMe() end)
    Tip(ui.listMe, function(self) return self:GetText() end, function()
        local ids, none = Private.ToList()
        if #ids == 0 then return none end
        local who = InGroup() and L["Puts your group in the game's group finder, where players looking for one see it."]
            or L["Puts you in the game's group finder, where leaders looking for players see you."]
        return who .. "\n\n" .. NameList(ids, K.MAX_LISTED)
    end)
    ui.delist = OxedHub:PageButton(ui.bar, 112, L["Remove listing"], function() Private.Delist() end)
    ui.postChat = OxedHub:PageButton(ui.bar, 112, L["Post in chat"], PostInChat)
    Tip(ui.postChat, L["Post in chat"], function()
        local text, named = Private.PostText()
        if not named then return L["Tick at least one dungeon on the left first."] end
        local lines = { text, "", L["Goes to"] .. ": " .. (Private.PostTargets() or L["nowhere yet, choose channels on the Post page"]) }
        local ago = Private.PostedAgo()
        if ago then lines[#lines + 1] = L["Last posted"] .. ": " .. AgeText(ago) end
        return table.concat(lines, "\n")
    end)
end

local function BuildFind(parent)
    page = parent
    BuildSide()
    BuildTop()
    BuildFilters()
    BuildList()
    BuildBar()
    page:SetScript("OnUpdate", OnUpdate)
    page:SetScript("OnShow", function()
        beats = 0
        Everything()
    end)
    page:SetScript("OnHide", function() ui.panel:Hide() end)
end

-- ── Handed to the files after this one ──────────────────────────────────────

Private.NewText, Private.NewEdit, Private.NewCheck, Private.Ink = NewText, NewEdit, NewCheck, Ink
Private.Tip, Private.Shade, Private.Hover = Tip, Shade, Hover
Private.OpenMenu, Private.NewLink = OpenMenu, NewLink
Private.BuildFind, Private.OpenRoles = BuildFind, OpenRoles
Private.DrawFind = function() Everything() end
