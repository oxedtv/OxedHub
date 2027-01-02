-- ============================================================================
-- Group Finder, file 5 of 6: the Post page (a post of the player's own for
-- chat, how they are listed, the ready-made whispers) and the Whispers page.
-- The file list and the rules are at the top of GroupFinderData.lua.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer
local GF = OxedHub.GroupFinder
local Private = GF._private

local K, DEFAULTS, DUNGEONS = Private.K, Private.DEFAULTS, Private.DUNGEONS
local On = Private.On
local ClassColoured, AgeText, ShortName = Private.ClassColoured, Private.AgeText, Private.ShortName
local NewText, NewEdit, Tip, Shade, Hover = Private.NewText, Private.NewEdit, Private.Tip, Private.Shade, Private.Hover
local Strip, OpenMenu = Private.Strip, Private.OpenMenu

local INK, INK_CODE = OxedHub.INK, OxedHub.INK_CODE

local settings
Private.OnSettings(function(s) settings = s end)

local PAGE_H = 538
local RIGHT_X, RIGHT_W = 548, 328    -- the second column of the Post page

-- ── The Post page ───────────────────────────────────────────────────────────

local postPage
local ui = {}
local ownWords = false       -- the player typed in the box: it is not filled in again

local function FillPost()
    ownWords = false
    ui.post:SetText((Private.PostText()))
    ui.post:SetCursorPosition(0)
end

local function AppendWord(word)
    local text = ui.post:GetText() or ""
    if text ~= "" and text:sub(-1) ~= " " then text = text .. " " end
    ownWords = true
    ui.post:SetText(text .. word .. " ")
    ui.post:SetCursorPosition(#ui.post:GetText())
end

local function DungeonMenu(owner)
    OpenMenu(owner, function(_, root)
        if root.SetScrollMode then root:SetScrollMode(420) end
        for _, dungeon in ipairs(DUNGEONS) do
            local levels = dungeon.min == dungeon.max and dungeon.min or (dungeon.min .. "-" .. dungeon.max)
            local fits = Private.Fit(dungeon.min, dungeon.max)
            local name = (fits == "fits" or fits == "near") and ("|cff40ff40" .. dungeon.name .. "|r") or dungeon.name
            root:CreateButton(name .. "  |cff999999" .. levels .. "|r", function() AppendWord(dungeon.name) end)
        end
    end)
end

local function StyleText()
    local style = tonumber(settings.listStyle) or DEFAULTS.listStyle
    return Private.StyleName(style) or tostring(style)
end

local function DrawPreview()
    local picked = Private.PickedIn()
    local example = { source = "native", activityIDs = picked, dungeons = {} }
    ui.preview:SetText(L["They read"] .. ": " .. Private.AskText(example))
end

local function DrawPost()
    if not (postPage and postPage:IsVisible()) then return end
    local channels = Private.ChannelList()
    for i, box in ipairs(ui.channels) do
        local channel = channels[i]
        box:SetShown(channel ~= nil)
        if channel then
            box.channel = channel.name
            box:SetLabel(channel.net and ("|cff66ccff" .. L["Group Finder network, every zone"] .. "|r") or (channel.id .. ". " .. channel.name))
            box:SetChecked(Private.PostsTo(channel))
        end
    end
    ui.noChannels:SetShown(#channels == 0)
    for i, row in ipairs(ui.saved) do
        local text = settings.posts[i]
        row.index = i
        row:SetShown(text ~= nil)
        if text then row.label:SetText(text) end
    end
    ui.noSaved:SetShown(#settings.posts == 0)
    local ago = Private.PostedAgo()
    ui.sent:SetText(ago and L["Posted %s ago"]:format(AgeText(ago)) or "")
    ui.style:SetText(L["Playstyle"] .. ": " .. StyleText())
    ui.newbies:SetChecked(settings.listNewbies)
    for key, box in pairs(ui.words) do
        if not box:HasFocus() then
            box:SetText(settings[key] or "")
            box:SetCursorPosition(0)     -- or a long text shows only its end
        end
    end
    DrawPreview()
    -- What stands under the channels moves up when there are few of them.
    ui.below:SetPoint("TOPLEFT", 0, -112 - math.max(1, math.ceil(#channels / 2)) * 22)
end

local function Title(parent, x, y, text)
    local title = OxedHub:InkText(parent, "GameFontNormal")
    title:SetPoint("TOPLEFT", x, y)
    title:SetText(text)
    return title
end

local function Small(parent, x, y, width, text, lines)
    local label = NewText(parent, "GameFontHighlightSmall", width)
    label:SetPoint("TOPLEFT", x, y)
    if lines then
        label:SetWordWrap(true)
        label:SetJustifyV("TOP")
        label:SetHeight(lines * 12 + 2)
    end
    label:SetTextColor(INK.label[1], INK.label[2], INK.label[3])
    label:SetText(text or "")
    return label
end

local function BuildChatPost(page)
    Title(page, 2, 0, L["A post for chat"])
    ui.post = NewEdit(page, 452, 22)
    ui.post:SetPoint("TOPLEFT", 8, -20)
    ui.post:SetMaxBytes(255)                 -- the last one is the end mark
    ui.count = OxedHub:InkText(page, "GameFontHighlightSmall", INK.label)
    ui.count:SetPoint("LEFT", ui.post, "RIGHT", 8, 0)
    ui.post:SetScript("OnTextChanged", function(self, byUser)
        if byUser then ownWords = true end
        ui.count:SetText(#(self:GetText() or "") .. "/254")
    end)

    local fill = OxedHub:PageButton(page, 130, L["Write it for me"], FillPost)
    fill:SetPoint("TOPLEFT", 2, -50)
    Tip(fill, L["Write it for me"], L["Made from the dungeons ticked on the Find page and your roles, or the roles your group lacks."])
    local previous = fill
    for _, word in ipairs({ "LFG", "LFM", "Tank", "Healer", "DPS" }) do
        local b = OxedHub:PageButton(page, 56, word, function() AppendWord(word) end)
        b:SetPoint("LEFT", previous, "RIGHT", 2, 0)
        previous = b
    end
    local dungeon = OxedHub:PageButton(page, 92, L["Dungeon"], function(self) DungeonMenu(self) end)
    dungeon:SetPoint("LEFT", previous, "RIGHT", 2, 0)

    Title(page, 2, -88, L["Post to"])
    ui.channels = {}
    for i = 1, 10 do
        local box = Private.NewCheck(page, "", function() end)
        local column, line = (i - 1) % 2, math.floor((i - 1) / 2)
        box:SetPoint("TOPLEFT", column * 256, -104 - line * 22)
        box:SetScript("OnClick", function(self)
            if self.channel then settings.postChannels[self.channel] = self:GetChecked() and true or false end
        end)
        ui.channels[i] = box
    end
    ui.noChannels = Small(page, 8, -110, 480, L["You are in no chat channel right now."])

    local below = CreateFrame("Frame", nil, page)
    below:SetSize(514, 260)
    ui.below = below
    local send = OxedHub:PageButton(below, 120, L["Post now"], function()
        if Private.SendPost(ui.post:GetText()) then DrawPost() end
    end)
    send:SetPoint("TOPLEFT", 2, 0)
    local save = OxedHub:PageButton(below, 160, L["Save this post"], function()
        local text = Strip(ui.post:GetText() or "")
        if text == "" then return end
        for _, saved in ipairs(settings.posts) do
            if saved == text then return end
        end
        if #settings.posts >= K.MAX_POSTS then table.remove(settings.posts, 1) end
        settings.posts[#settings.posts + 1] = text
        DrawPost()
    end)
    save:SetPoint("LEFT", send, "RIGHT", 4, 0)
    ui.sent = OxedHub:InkText(below, "GameFontHighlightSmall", INK.label)
    ui.sent:SetPoint("LEFT", save, "RIGHT", 10, 0)

    Title(below, 2, -38, L["Saved posts"])
    ui.noSaved = Small(below, 8, -60, 480, L["None yet. Save a post you use often, and one click brings it back."])
    ui.saved = {}
    for i = 1, K.MAX_POSTS do
        local row = CreateFrame("Button", nil, below)
        row:SetSize(514, 22)
        row:SetPoint("TOPLEFT", 2, -56 - (i - 1) * 22)
        if i % 2 == 0 then Shade(row, "BACKGROUND", 0.35, 0.22, 0.1, 0.08):SetAllPoints() end
        Hover(row)
        row.label = OxedHub:InkText(row, "GameFontHighlightSmall")
        row.label:SetPoint("LEFT", 6, 0)
        row.label:SetPoint("RIGHT", -30, 0)
        row:SetScript("OnClick", function(self)
            ownWords = true
            ui.post:SetText(settings.posts[self.index] or "")
            ui.post:SetCursorPosition(0)
        end)
        Tip(row, L["Click to put it in the box above"], function(self) return settings.posts[self.index] end)
        local drop = CreateFrame("Button", nil, row)
        drop:SetSize(18, 18)
        drop:SetPoint("RIGHT", -4, 0)
        drop:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
        drop:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
        drop:SetScript("OnClick", function()
            table.remove(settings.posts, row.index)
            DrawPost()
        end)
        Tip(drop, L["Delete this post"])
        ui.saved[i] = row
    end
end

local function BuildOwnWords(page)
    local x = RIGHT_X
    local line = Shade(page, "ARTWORK", 0.35, 0.22, 0.1, 0.35)
    line:SetWidth(1)
    line:SetPoint("TOPLEFT", x - 16, 0)
    line:SetPoint("BOTTOMLEFT", x - 16, 0)

    Title(page, x, 0, L["When you list yourself"])
    ui.style = OxedHub:PageButton(page, 220, "", function(self)
        local styles = {}
        for i = 1, 4 do
            local name = Private.StyleName(i)
            if name then styles[#styles + 1] = { i, name } end
        end
        OxedHub:ChoiceMenu(self, L["Playstyle"], styles, function() return settings.listStyle end, function(value)
            settings.listStyle = value
            DrawPost()
        end)
    end)
    ui.style:SetPoint("TOPLEFT", x, -20)
    ui.newbies = Private.NewCheck(page, L["New players are welcome"], function(on) settings.listNewbies = on end)
    ui.newbies:SetPoint("TOPLEFT", x - 3, -46)
    Small(page, x, -72, RIGHT_W, L["Used the next time you press List me on the Find page. A listing that stands keeps its playstyle."], 3)

    Title(page, x, -126, L["Ready-made whispers"])
    ui.words = {}
    local function Words(key, y, label)
        Small(page, x, y, RIGHT_W, label)
        local box = NewEdit(page, RIGHT_W - 10, 20)
        box:SetPoint("TOPLEFT", x + 6, y - 14)
        box:SetMaxLetters(200)
        box:SetScript("OnTextChanged", function(self, byUser)
            if not byUser then return end
            settings[key] = self:GetText() or ""
            DrawPreview()
        end)
        ui.words[key] = box
    end
    Words("askText", -148, L["To a group from chat, when you press Ask to join"])
    Small(page, x, -188, RIGHT_W, L["{level}, {class}, {role} and {dungeon} are filled in for you."])
    ui.preview = Small(page, x, -206, RIGHT_W, "", 4)
    Words("declineText", -264, L["To a player you turn down"])
    local standard = OxedHub:PageButton(page, 220, L["Back to the standard texts"], function()
        settings.askText, settings.declineText = DEFAULTS.askText, DEFAULTS.declineText
        for _, box in pairs(ui.words) do box:ClearFocus() end
        DrawPost()
    end)
    standard:SetPoint("TOPLEFT", x, -312)
end

local function BuildPost(page)
    postPage = page
    BuildChatPost(page)
    BuildOwnWords(page)
    page:SetScript("OnShow", function()
        -- A ready post every time the page opens, until the player writes one.
        if not ownWords then FillPost() end
        DrawPost()
    end)
end

On("channels", DrawPost)

-- ── The Whispers page ───────────────────────────────────────────────────────

local WHISPER_H = 44
local WHISPER_ROWS = math.floor(PAGE_H / WHISPER_H)

local whisperPage
local wrows = {}
local wbar, wempty
local wfirst = 0
local dimming = false        -- new ones are on screen and about to dim

local DrawWhispers

local function NewWhisperRow(i)
    local row = CreateFrame("Frame", nil, whisperPage)
    row:SetHeight(WHISPER_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * WHISPER_H)
    row:SetPoint("TOPRIGHT", -14, -(i - 1) * WHISPER_H)
    row:EnableMouse(true)
    if i % 2 == 0 then Shade(row, "BACKGROUND", 0.35, 0.22, 0.1, 0.08):SetAllPoints() end
    row.glow = Shade(row, "BORDER", 1, 0.5, 1, 0.18)        -- whisper pink
    row.glow:SetAllPoints()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", 8, 0)

    row.decline = OxedHub:PageButton(row, 90, L["Decline"], function()
        if row.item then Private.Decline(row.item.name) end
    end)
    row.decline:SetPoint("RIGHT", -4, 0)
    Tip(row.decline, L["Decline"], function() return L["Whispers"] .. ": " .. Private.DeclineText() end)
    row.reply = OxedHub:PageButton(row, 90, L["Reply"], function()
        if row.item then Private.OpenWhisper(row.item.name) end
    end)
    row.reply:SetPoint("RIGHT", row.decline, "LEFT", -4, 0)
    row.invite = OxedHub:PageButton(row, 100, L["Invite"], function()
        if row.item then Private.Invite(row.item.name) end
    end)
    row.invite:SetPoint("RIGHT", row.reply, "LEFT", -4, 0)

    row.age = NewText(row, "GameFontHighlightSmall", 44)
    row.age:SetPoint("RIGHT", row.invite, "LEFT", -10, 0)
    row.age:SetJustifyH("RIGHT")
    row.name = NewText(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 46, -4)
    row.name:SetPoint("TOPRIGHT", -354, -4)               -- clear of the age and the buttons
    row.text = OxedHub:InkText(row, "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", 46, -18)
    row.text:SetPoint("TOPRIGHT", -354, -18)
    row.text:SetWordWrap(true)
    row.text:SetJustifyV("TOP")
    row.text:SetHeight(24)
    row:SetScript("OnEnter", function(self)
        if not self.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(ClassColoured(ShortName(self.item.name), self.item.classFile), 1, 1, 1)
        GameTooltip:AddLine(self.item.text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

DrawWhispers = function()
    if not (whisperPage and whisperPage:IsVisible()) then return end
    Private.ReadWhispers()
    local whispers = Private.Whispers()
    local now = GetTime()
    local furthest = math.max(0, #whispers - WHISPER_ROWS)
    wfirst = math.max(0, math.min(wfirst, furthest))
    local full, lit = Private.GroupIsFull(), false
    for i, row in ipairs(wrows) do
        local item = whispers[i + wfirst]
        row.item = item
        row:SetShown(item ~= nil)
        if item then
            Private.ClassTexture(row.icon, item.classFile)
            row.name:SetText(ClassColoured(ShortName(item.name), item.classFile))
            row.text:SetText(item.text)
            row.age:SetText(AgeText(now - item.at))
            row.invite:SetText(full and L["Full"] or (Private.CanInvite() and L["Invite"] or L["Suggest"]))
            row.invite:SetEnabled(not full)
            -- New ones lit until read, the rest lit faintly while recent.
            row.glow:SetShown(item.isNew == true or now - item.at < K.WHISPER_GLOW)
            row.glow:SetAlpha(item.isNew and 1 or 0.45)
            lit = lit or item.isNew == true
        end
    end
    -- Read now: they stay lit for a moment, and dim.
    if lit and not dimming then
        dimming = true
        C_Timer.After(4, function()
            dimming = false
            if not whisperPage:IsVisible() then return end
            Private.SawWhispers()
            DrawWhispers()
        end)
    end
    wempty:SetShown(#whispers == 0)
    wbar:Sync(wfirst, furthest, WHISPER_ROWS, #whispers)
end

local function BuildWhispers(page)
    whisperPage = page
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function(_, delta)
        wfirst = wfirst - delta
        DrawWhispers()
    end)
    for i = 1, WHISPER_ROWS do wrows[i] = NewWhisperRow(i) end
    wbar = OxedHub.UIComponents.Scroll.CreateMinimalBar(page, -2, PAGE_H - 4, function(row)
        wfirst = row
        DrawWhispers()
    end, -2)
    wempty = CreateFrame("Frame", nil, page)
    wempty:SetPoint("TOPLEFT", 120, -200)
    wempty:SetPoint("TOPRIGHT", -120, -200)
    wempty:SetHeight(60)
    local title = OxedHub:InkText(wempty, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT")
    title:SetJustifyH("CENTER")
    title:SetText(L["No whispers yet"])
    local text = OxedHub:InkText(wempty, "GameFontHighlight", INK.label)
    text:SetPoint("TOPLEFT", 0, -26)
    text:SetPoint("TOPRIGHT", 0, -26)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(true)
    text:SetText(L["The answers to your posts land here, with a button to invite whoever wrote."])
    page:SetScript("OnShow", function()
        wfirst = 0
        DrawWhispers()
    end)
end

-- ── Handed to the files after this one ──────────────────────────────────────

Private.BuildPost, Private.DrawPost = BuildPost, DrawPost
Private.BuildWhispers, Private.DrawWhispers = BuildWhispers, DrawWhispers
