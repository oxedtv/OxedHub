-- ============================================================================
-- Copy Chat (built-in OxedHub module)
-- Puts a small button on each chat window that opens everything in it as
-- selectable text, so a link, a name or a whole conversation can be copied out
-- with Ctrl+C.
--
-- The chat frame itself cannot be selected, and retyping what someone said is
-- the usual answer. This gives the same lines back as plain text instead.
--
-- Colour codes, textures and links are stripped in the copy: pasting
-- "|cff00ff00|Hitem:..." outside the game is not what anyone wants. The
-- original is left untouched in the chat window.
--
-- It can also keep the chat across a reload or logout (see "Keeping the chat"),
-- off until the player ticks it.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local DEFAULTS = {
    enabled     = false,  -- off until the player switches it on (see ModuleAPI:Register)
    button      = true,    -- the button on each chat window
    strip       = true,    -- remove colour codes and link markup from the copy
    timestamps  = true,    -- keep the timestamp at the start of a line
    chatLog     = false,   -- keep /chatlog on across sessions
    -- Where the button sits, as an offset from the chat window's bottom right
    -- corner. Numbers rather than a table: ModuleAPI copies defaults by
    -- reference, and a table here would be shared with DEFAULTS itself.
    buttonX     = -2,
    buttonY     = 2,
    buttonUnlocked = false, -- while on, the button can be dragged
    keepHistory     = false, -- the last lines come back after a reload or login
    historyLines    = 100,   -- how many lines of each window
    historyWhispers = false, -- whispers too: they end up in the saved file as plain text
    historyDim      = true,  -- old lines a little darker
    -- history (character -> window -> lines) is a table, made in BindSettings.
    -- It is what people said: never list it in shareTables.
}

local settings          -- OxedHubDB.modules.copychat, bound at login
local window            -- the copy window, built on first use
local optionsHooked = false
local optionsWindow

local MAX_WINDOWS = 10  -- chat windows the game can have

-- The name the Key Bindings panel prints. Set as the file loads rather than
-- when the module starts: a module switched off still has its key listed, and
-- an unnamed binding shows the raw key instead.
BINDING_NAME_OXEDHUB_COPY_CHAT = "Copy Chat"

-- ── Turning a chat window into text ─────────────────────────────────────────

-- What the player sees, without the markup that carries it. Colour codes and
-- link wrappers are what make a pasted line unreadable, so they come off,
-- while the text inside a link -- the item name, the player name -- stays.
local function Clean(message)
    if type(message) ~= "string" then return tostring(message or "") end
    if not settings.strip then return message end

    local text = message
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")        -- keep the link's own words
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|n", "\n")
    return text
end

-- Reads a frame's history. A line the client refuses to hand over -- some
-- system text is protected -- is skipped rather than allowed to stop the copy
-- half way through the log.
local function Collect(frame)
    local out = {}
    if not (frame and frame.GetNumMessages) then return out, 0 end

    local count = frame:GetNumMessages() or 0
    for index = 1, count do
        local ok, message = pcall(frame.GetMessageInfo, frame, index)
        if ok and message then
            local line = Clean(message)
            if not settings.timestamps then
                line = line:gsub("^%[?%d%d?:%d%d[^%]]*%]?%s*", "")
            end
            out[#out + 1] = line
        end
    end
    return out, count
end

-- ── The copy window ─────────────────────────────────────────────────────────

-- One line of the copy. Each is its own read-only box, because the point of
-- the window is usually a single message: clicking a line selects that line
-- and nothing else, so Ctrl+C takes one link or one name rather than the log.
local function GetRow(index)
    local rows = window.rows
    local row = rows[index]
    if row then return row end

    row = CreateFrame("EditBox", nil, window.content)
    row:SetAutoFocus(false)
    row:SetFontObject("ChatFontNormal")
    row:SetHeight(14)

    row:SetScript("OnEscapePressed", function() window:Hide() end)
    -- A viewer, not an editor: an edit here would go nowhere, so it is undone.
    row:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(self.original or "") end
    end)
    -- Clicking anywhere in the line takes the whole line, not a caret position.
    row:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    row:SetScript("OnMouseUp", function(self)
        self:SetFocus()
        self:HighlightText()
    end)

    local highlight = row:CreateTexture(nil, "BACKGROUND")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.07)
    highlight:Hide()
    row:SetScript("OnEnter", function() highlight:Show() end)
    row:SetScript("OnLeave", function() highlight:Hide() end)

    rows[index] = row
    return row
end
local Redraw   -- defined below, referenced while the window is built


local function BuildWindow()
    if window then return window end

    window = CreateFrame("Frame", "OxedHubCopyChatWindow", UIParent,
        "BasicFrameTemplate")
    window:SetSize(620, 440)
    window:SetPoint("CENTER")
    -- FULLSCREEN_DIALOG, like OxedHub's own popups: the main window lives in DIALOG
    -- with parts as high as level 500. Toplevel raises it on every click.
    window:SetFrameStrata("FULLSCREEN_DIALOG")
    window:SetFrameLevel(210)
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:SetResizable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    window.title:SetPoint("CENTER", window.TitleBg, "CENTER", 0, 0)

    local scroll = CreateFrame("ScrollFrame", "OxedHubCopyChatScroll", window,
        "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -32, 40)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(560, 1)
    scroll:SetScrollChild(content)
    window.scroll, window.content, window.rows = scroll, content, {}

    -- The whole log in one box, for when the point is the conversation rather
    -- than a line of it.
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetMaxLetters(0)            -- a long session is a lot of text
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetWidth(560)
    box:SetScript("OnEscapePressed", function() window:Hide() end)
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(self.original or "") end
    end)
    box:Hide()
    window.box = box

    local all = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    all:SetSize(110, 20)
    all:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -14, 12)
    all:SetText(L["Select all"])
    all:SetScript("OnClick", function(self)
        window.wholeLog = not window.wholeLog
        self:SetText(window.wholeLog and L["One line"] or L["Select all"])
        window:Redraw()
    end)

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 16, 16)
    hint:SetTextColor(0.75, 0.75, 0.75)
    hint:SetText(L["Click a line to select it, then Ctrl+C. Escape closes."])

    window.Redraw = Redraw

    tinsert(UISpecialFrames, "OxedHubCopyChatWindow")   -- Escape closes it
    window:Hide()
    return window
end

-- Draws whatever mode the window is in, from the lines it is already holding.
function Redraw(self)
    local lines = self.lines or {}

    if self.wholeLog then
        for _, row in ipairs(self.rows) do row:Hide() end
        self.content:Hide()

        local text = table.concat(lines, "\n")
        self.box:ClearAllPoints()
        self.box:SetPoint("TOPLEFT", self.scroll, "TOPLEFT", 0, 0)
        self.box:SetWidth(self.scroll:GetWidth())
        self.box.original = text
        self.box:SetText(text)
        self.scroll:SetScrollChild(self.box)
        self.box:Show()
        self.box:HighlightText()
        self.box:SetFocus()
        return
    end

    self.box:Hide()
    self.scroll:SetScrollChild(self.content)
    self.content:Show()
    self.content:SetWidth(self.scroll:GetWidth())

    -- Newest at the top: the line you came to copy is almost always the one
    -- that just went past.
    local y = 0
    for index = #lines, 1, -1 do
        local shown = #lines - index + 1
        local row = GetRow(shown)
        row.original = lines[index]
        row:SetText(lines[index])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", self.content, "TOPRIGHT", 0, -y)
        row:Show()
        y = y + 15
    end

    for index = #lines + 1, #self.rows do
        self.rows[index]:Hide()
    end

    self.content:SetHeight(math.max(1, y))
    self.scroll:SetVerticalScroll(0)
end

local function ShowText(frame, title)
    BuildWindow()

    local lines, count = Collect(frame)

    -- An empty window is worth saying out loud: a blank page looks like the
    -- copy failed, when the window simply has nothing in it.
    if count == 0 then
        lines = { (L["This chat window (%s) holds no messages."]):format(frame:GetName() or "?") }
    end

    window.lines = lines
    window.title:SetText(("%s  |cffffffff%d|r"):format(title or CHAT or "Chat", count))
    window:Show()
    window:Redraw()
end

local function TabTitle(index)
    local tab = _G["ChatFrame" .. index .. "Tab"]
    return (tab and tab:GetText()) or CHAT or "Chat"
end

-- ── The button on a chat window ─────────────────────────────────────────────

-- Puts a window's button where the player left it. One position for every
-- chat window, measured from each window's own corner, so the button sits in
-- the same place on all of them however big each window is.
local function PlaceButton(button, frame)
    button:ClearAllPoints()
    button:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", settings.buttonX or -2, settings.buttonY or 2)
    button:SetMovable(settings.buttonUnlocked == true)
    if settings.buttonUnlocked then
        button:RegisterForDrag("LeftButton")
    else
        button:RegisterForDrag()
    end
end

-- ── Chattynator ─────────────────────────────────────────────────────────────
-- Chattynator hides the game's chat windows and draws its own, so a button on
-- ChatFrame1..10 is never seen. While it is loaded, the button goes on each of
-- its windows instead, and a click opens Chattynator's own copy window for
-- that window: its messages live in its own store, not in the game's chat
-- frames, so reading those would give an empty copy.

local chattyWindows = {}

local function ChattynatorActive()
    local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    return isLoaded and isLoaded("Chattynator") and type(Chattynator) == "table" or false
end

-- Its windows have no global names; they are the frames carrying a
-- ScrollingMessages display. Looked for once after login and whenever a
-- button is asked for, never every frame.
-- One check, defined once. The old search built a fresh closure and a pcall for
-- every frame it looked at.
--
-- ⚠ Not "has a filter": a window on its "everything" tab has no filter at
-- all (filterFunc is nil), and those windows were never found. What every
-- window does have is the message display with its SetFilter method.
local function IsChattynatorWindow(frame)
    if frame:IsForbidden() then return false end
    local messages = frame.ScrollingMessages
    return type(messages) == "table" and type(messages.SetFilter) == "function"
        and frame.GetID ~= nil
end

-- Chattynator's windows are top-level: they hang off UIParent. The search used
-- to walk every frame in the game with EnumerateFrames instead -- hundreds of
-- thousands of them in a UI with a few large addons -- and it ran after every
-- loading screen. The performance recorder caught it at sixteen seconds a time.
-- UIParent's own children are a few hundred frames and hold every chat window.
--
-- A window that ever turned up somewhere deeper would lose its button, not its
-- copy: /copychat falls back to Chattynator's own copy command.
--
-- ⚠ They hang off Chattynator's own ChattynatorHyperlinkHandler frame now,
-- not off UIParent: its window pool is created with that frame as the parent.
-- Looking only under UIParent found nothing, and no button was ever shown.
-- Both places are looked in, so an older or newer Chattynator still works.
local function CollectWindows(parent)
    if not (parent and parent.GetChildren) then return end
    local children = { parent:GetChildren() }
    for _, frame in ipairs(children) do
        local ok, isWindow = pcall(IsChattynatorWindow, frame)
        if ok and isWindow then
            local seen = false
            for _, known in ipairs(chattyWindows) do
                if known == frame then seen = true break end
            end
            if not seen then chattyWindows[#chattyWindows + 1] = frame end
        end
    end
end

local function FindChattynatorWindows()
    wipe(chattyWindows)
    if not ChattynatorActive() then return chattyWindows end

    CollectWindows(_G.ChattynatorHyperlinkHandler)
    if #chattyWindows == 0 then CollectWindows(UIParent) end

    table.sort(chattyWindows, function(a, b) return (a:GetID() or 0) < (b:GetID() or 0) end)
    return chattyWindows
end

local function ChattynatorCopy(frame)
    local dialog = _G.ChattynatorCopyChatDialog
    local messages = frame and frame.ScrollingMessages
    if dialog and dialog.LoadMessages and messages then
        if dialog:IsShown() then dialog:Hide() end
        if pcall(dialog.LoadMessages, dialog, messages.filterFunc, messages.startingIndex) then return true end
    end
    -- Its slash command copies the first window; better than nothing.
    if SlashCmdList and SlashCmdList.ChattynatorCopy then
        SlashCmdList.ChattynatorCopy()
        return true
    end
    return false
end

-- ── The button itself ───────────────────────────────────────────────────────

local allButtons = {}   -- button -> the window it sits on

local function PlaceAllButtons()
    for button, frame in pairs(allButtons) do PlaceButton(button, frame) end
end

local BUTTON_SIZE = 26   -- the same as the Chat Buttons module's

-- One button on `frame`. `describe(tooltip)` fills the tooltip, `copy()` runs
-- on click. Used for the game's chat windows and for Chattynator's alike.
local function MakeButton(frame, name, describe, copy)
    local button = CreateFrame("Button", name, frame)
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:EnableMouse(true)
    -- Above the chat text, or the frame swallows the click.
    button:SetFrameStrata("HIGH")
    button:SetFrameLevel((frame:GetFrameLevel() or 1) + 10)

    -- Round, like the Chat Buttons module's: a dark disc, the icon, the minimap's
    -- border. That border's art sits in the top-left of its file.
    local disc = button:CreateTexture(nil, "BACKGROUND")
    disc:SetAllPoints()
    disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    disc:SetVertexColor(0, 0, 0, 0.7)

    -- An atlas that is not in this build leaves an empty disc, which looks
    -- exactly like a broken button. A plain texture is used if the atlas does
    -- not take.
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 4, -4)
    icon:SetPoint("BOTTOMRIGHT", -4, 4)
    local ok = pcall(icon.SetAtlas, icon, "poi-workorders")
    if not ok or not icon:GetAtlas() then
        icon:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
    end

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(BUTTON_SIZE * 54 / 32, BUTTON_SIZE * 54 / 32)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    pcall(button.SetHighlightTexture, button, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- The bottom right corner by default: the one part of a chat window that is
    -- never text. The player can move it from Options.
    button:SetClampedToScreen(true)
    allButtons[button] = frame
    PlaceButton(button, frame)

    button:SetScript("OnDragStart", function(self)
        if settings.buttonUnlocked then
            self.justDragged = true
            self:StartMoving()
        end
    end)
    -- Dropped anywhere, the spot is saved as an offset from the window's
    -- corner and every window's button follows, so they never drift apart.
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        -- Released off the button there is no click to swallow, and the flag
        -- would eat the next real one; it clears itself a moment later.
        C_Timer.After(0.2, function() self.justDragged = nil end)
        local right, bottom = self:GetRight(), self:GetBottom()
        local frameRight, frameBottom = frame:GetRight(), frame:GetBottom()
        if right and bottom and frameRight and frameBottom then
            settings.buttonX = math.floor(right - frameRight + 0.5)
            settings.buttonY = math.floor(bottom - frameBottom + 0.5)
        end
        PlaceAllButtons()
    end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        describe(GameTooltip)
        if settings.buttonUnlocked then
            GameTooltip:AddLine(L["Unlocked: drag to move. Lock it again in Options."], 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(self)
        -- Letting go after a drag also counts as a click; that one only moved it.
        if self.justDragged then self.justDragged = nil return end
        copy()
    end)
    return button
end

local function AttachButton(index)
    local frame = _G["ChatFrame" .. index]
    if not (frame and frame.GetNumMessages) then return end

    if frame.OxedCopyButton then
        frame.OxedCopyButton:SetShown(settings.button ~= false)
        PlaceButton(frame.OxedCopyButton, frame)
        return
    end
    if settings.button == false then return end

    frame.OxedCopyButton = MakeButton(frame, "OxedHubCopyChatButton" .. index,
        function(tooltip)
            tooltip:SetText((L["Copy %s"]):format(TabTitle(index)))
            tooltip:AddLine((L["%d line(s) in this window."]):format(frame:GetNumMessages() or 0), 1, 1, 1)
        end,
        function() ShowText(frame, TabTitle(index)) end)
end

local function AttachChattynatorButtons()
    for index, frame in ipairs(FindChattynatorWindows()) do
        if frame.OxedCopyButton then
            frame.OxedCopyButton:SetShown(settings.button ~= false)
            PlaceButton(frame.OxedCopyButton, frame)
        elseif settings.button ~= false then
            frame.OxedCopyButton = MakeButton(frame, "OxedHubCopyChattynatorButton" .. index,
                function(tooltip)
                    tooltip:SetText(L["Copy this chat window"])
                    tooltip:AddLine(L["Opens Chattynator's copy window for it."], 1, 1, 1, true)
                end,
                function() ChattynatorCopy(frame) end)
        end
    end
end

local function AttachAll()
    for index = 1, MAX_WINDOWS do
        AttachButton(index)
    end
    if ChattynatorActive() then AttachChattynatorButtons() end
end

local function HideAllButtons()
    for button in pairs(allButtons) do button:Hide() end
end

-- Copy the chat the player is looking at: Chattynator's first window while it
-- runs, else the selected game chat window. `index` picks a window.
local function CopyCurrent(index)
    if ChattynatorActive() then
        local windows = #chattyWindows > 0 and chattyWindows or FindChattynatorWindows()
        if ChattynatorCopy(windows[index or 1] or windows[1]) then return end
    end
    local frame = (index and _G["ChatFrame" .. index]) or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
    if not frame then
        print(L["|cffff5555OxedHub:|r no chat window found."])
        return
    end
    ShowText(frame, TabTitle(frame:GetID() or 1))
end

-- ── Keeping the chat ────────────────────────────────────────────────────────
-- At logout (a reload counts) the last lines of each chat window are saved, and
-- put back above the new ones at the next login on the same character.
--
-- ⚠ Notes for whoever edits this next:
--   * Lines go back in with BackFillMessage, which adds at the old end. The
--     login lines are already in the window by then, and AddMessage would put
--     the old chat under them. It also skips chat filters and message events,
--     as it should: these lines have been through both.
--   * A game chat window holds 128 lines, hence the slider's limit of 100.
--   * Battle.net names are |K...|k codes that only mean something in the
--     session that made them, so a line holding one is never saved.
--   * A line can be secret (chat in a fight or a key): those are skipped too.
--   * The chat type's id goes back in with the line, so a whisper that came
--     back is still known as one at the next save.

local HISTORY_DAYS = 30        -- a character not seen for this long is forgotten
local DIM = 0.6
local WHISPER_TYPES = { "WHISPER", "WHISPER_INFORM", "BN_WHISPER", "BN_WHISPER_INFORM", "AFK", "DND" }

local historyFrame = CreateFrame("Frame")
local restorePending = false   -- last time's lines are not back in the windows yet
local characterKey             -- "Name-Realm", read at login
local dividers = {}            -- window index -> the line put between old and new
local brightness = {}          -- window index -> dimmed line -> its own colour

local function Plain(value)
    if value == nil or (issecretvalue and issecretvalue(value)) then return nil end
    return value
end

local function IsWhisperID(id)
    if not (id and ChatTypeInfo) then return false end
    for _, kind in ipairs(WHISPER_TYPES) do
        local info = ChatTypeInfo[kind]
        if info and info.id == id then return true end
    end
    return false
end

-- A window worth saving: open, the player's own, and not the combat log.
local function KeepsHistory(frame)
    if not (frame and frame.GetNumMessages and frame.GetMessageInfo) then return false end
    if frame.isTemporary or frame == (COMBATLOG or ChatFrame2) then return false end
    return frame == ChatFrame1 or frame.isDocked or frame:IsShown()
end

local function SavedLine(index, frame, position)
    local ok, text, r, g, b, id = pcall(frame.GetMessageInfo, frame, position)
    if not ok or type(Plain(text)) ~= "string" or text == "" then return nil end
    if text == dividers[index] or text:find("|K", 1, true) then return nil end
    if not settings.historyWhispers then
        -- An id that cannot be read could be a whisper's: left out.
        if id ~= nil and Plain(id) == nil then return nil end
        if IsWhisperID(id) then return nil end
    end
    -- A line that came back dimmed is saved in its own colour, or it would
    -- get darker with every reload.
    local own = brightness[index] and brightness[index][text]
    if own then
        r, g, b = own[1], own[2], own[3]
    else
        r, g, b = Plain(r), Plain(g), Plain(b)
    end
    return { t = text, r = r or 1, g = g or 1, b = b or 1, id = Plain(id) }
end

local function SaveHistory()
    if not (settings and characterKey) then return end
    if restorePending then return end         -- a reload within that second: keep what there is
    settings.history[characterKey] = nil
    if not (settings.enabled and settings.keepHistory) or ChattynatorActive() then return end

    local windows, any = {}, false
    for index = 1, MAX_WINDOWS do
        local frame = _G["ChatFrame" .. index]
        if KeepsHistory(frame) then
            -- From the newest back until there are enough, then turned round.
            local newest = {}
            for position = frame:GetNumMessages() or 0, 1, -1 do
                if #newest >= settings.historyLines then break end
                newest[#newest + 1] = SavedLine(index, frame, position)
            end
            if #newest > 0 then
                local lines = {}
                for i = #newest, 1, -1 do lines[#lines + 1] = newest[i] end
                windows[index], any = lines, true
            end
        end
    end
    if any then settings.history[characterKey] = { saved = time(), windows = windows } end
end

local function RestoreHistory()
    restorePending = false
    if not (settings and characterKey) then return end
    local kept = settings.history[characterKey]
    settings.history[characterKey] = nil      -- once only
    if not (settings.enabled and settings.keepHistory) or ChattynatorActive() then return end
    if type(kept) ~= "table" or type(kept.windows) ~= "table" then return end

    local saved = kept.saved or time()
    local today = date("%Y%m%d", saved) == date("%Y%m%d")
    local divider = "---- " .. L["Chat before %s"]:format(date(today and "%H:%M" or "%d.%m %H:%M", saved)) .. " ----"
    local dim = settings.historyDim and DIM or 1

    for index, lines in pairs(kept.windows) do
        local frame = _G["ChatFrame" .. index]
        if frame and frame.BackFillMessage and type(lines) == "table" then
            dividers[index], brightness[index] = divider, {}
            frame:BackFillMessage(divider, 0.5, 0.5, 0.5)
            for i = #lines, 1, -1 do
                local line = lines[i]
                if settings.historyWhispers or not IsWhisperID(line.id) then
                    brightness[index][line.t] = { line.r, line.g, line.b }
                    frame:BackFillMessage(line.t, line.r * dim, line.g * dim, line.b * dim, line.id)
                end
            end
        end
    end
end

-- Characters not played for a while, and everything once the option is off.
local function PruneHistory()
    local oldest = time() - HISTORY_DAYS * 86400
    for key, kept in pairs(settings.history) do
        if not settings.keepHistory or type(kept) ~= "table" or (kept.saved or 0) < oldest then
            settings.history[key] = nil
        end
    end
end

-- Whispers unticked: the ones other characters saved go now, not at their
-- next login.
local function ForgetWhispers()
    if settings.historyWhispers then return end
    for _, kept in pairs(settings.history) do
        for _, lines in pairs(type(kept) == "table" and kept.windows or {}) do
            for i = #lines, 1, -1 do
                if IsWhisperID(lines[i].id) then table.remove(lines, i) end
            end
        end
    end
end

historyFrame:SetScript("OnEvent", function(self, event, isLogin, isReload)
    if event == "PLAYER_LOGOUT" then
        SaveHistory()
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        -- A moment later: the game sets its chat windows up during login.
        if isLogin or isReload then
            restorePending = true
            C_Timer.After(1, RestoreHistory)
        end
    end
end)

local function StartHistory()
    local name, realm = Plain(UnitName("player")), Plain(GetRealmName())
    if not name then return end
    characterKey = name .. "-" .. (realm or "?")
    PruneHistory()
    historyFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    historyFrame:RegisterEvent("PLAYER_LOGOUT")
end

-- ── Wiring ──────────────────────────────────────────────────────────────────

local function InstallHooks()
    if optionsHooked then return end
    optionsHooked = true

    AttachAll()

    function OxedHub_CopyChat()
        CopyCurrent()
    end

    -- Chattynator builds its windows after login; look again once it has,
    -- and after each loading screen in case windows were added.
    C_Timer.After(2, AttachAll)
    local rescan = CreateFrame("Frame")
    rescan:RegisterEvent("PLAYER_ENTERING_WORLD")
    rescan:SetScript("OnEvent", function()
        if settings and settings.enabled ~= false then C_Timer.After(1, AttachAll) end
    end)

    -- A way in that does not depend on finding a small button: /copychat for
    -- the window you are looking at, /copychat 3 for a particular one.
    SLASH_OXEDCOPYCHAT1 = "/copychat"
    SLASH_OXEDCOPYCHAT2 = "/oxedcopy"
    SlashCmdList["OXEDCOPYCHAT"] = function(argument)
        CopyCurrent(tonumber(argument and argument:match("%d+") or ""))
    end

    -- A window opened later gets its button too.
    if FCF_OpenNewWindow then
        hooksecurefunc("FCF_OpenNewWindow", function()
            C_Timer.After(0, AttachAll)
        end)
    end

    -- The right-click menu on a chat tab is where a player already looks for
    -- things to do with that window, so the copy is offered there as well.
    if Menu and Menu.ModifyMenu then
        pcall(Menu.ModifyMenu, "MENU_FCF_TAB", function(owner, root)
            if not settings or settings.enabled == false then return end
            local frame = FCF_GetCurrentChatFrame and FCF_GetCurrentChatFrame()
            if not frame then return end
            root:CreateDivider()
            root:CreateButton(L["Copy this window"], function()
                ShowText(frame, TabTitle(frame:GetID() or 1))
            end)
        end)
    end
end

-- ── Settings ────────────────────────────────────────────────────────────────

local function BindSettings()
    OxedHubDB = OxedHubDB or {}
    OxedHubDB.modules = OxedHubDB.modules or {}
    local config = OxedHubDB.modules.copychat
    if type(config) ~= "table" then
        config = {}
        OxedHubDB.modules.copychat = config
    end
    for key, value in pairs(DEFAULTS) do
        if config[key] == nil then config[key] = value end
    end
    if type(config.history) ~= "table" then config.history = {} end
    settings = config
end

-- /chatlog is the game's own file log, and it forgets the setting between
-- sessions. Turning it back on is only done when the player asked for it.
local function ApplyChatLog()
    if not (settings.chatLog and LoggingChat and C_ChatInfo) then return end
    if C_ChatInfo.IsLoggingChat and not C_ChatInfo.IsLoggingChat() then
        LoggingChat(true)
    end
end

local function ShowOptions()
    local API = OxedHub.ModuleAPI
    if not API or not settings then return end

    if not optionsWindow then
        optionsWindow = API:CreateOptionsWindow("Copy Chat", 420, 600)
        optionsWindow:AddCheckbox(settings, "button", "Button on each chat window",
            "A small button in the corner of each chat window. Without it, use the right-click menu on a chat tab.",
            AttachAll)
        optionsWindow:AddCheckbox(settings, "buttonUnlocked", "Unlock the button to move it",
            "While ticked, drag the button with the mouse to anywhere on the chat window. Untick to lock it in place.",
            PlaceAllButtons)

        local reset = CreateFrame("Button", nil, optionsWindow, "UIPanelButtonTemplate")
        reset:SetSize(140, 22)
        reset:SetPoint("TOPLEFT", optionsWindow, "TOPLEFT", 44, optionsWindow.cursorY + 2)
        reset:SetText(L["Reset position"])
        reset:SetScript("OnClick", function()
            settings.buttonX, settings.buttonY = DEFAULTS.buttonX, DEFAULTS.buttonY
            PlaceAllButtons()
        end)
        optionsWindow.cursorY = optionsWindow.cursorY - 28

        optionsWindow:AddCheckbox(settings, "strip", "Plain text",
            "Remove colour codes and link markup from the copy, keeping the words inside a link.")
        optionsWindow:AddCheckbox(settings, "timestamps", "Keep timestamps",
            "Leave the time at the start of each line in the copy.")
        optionsWindow:AddCheckbox(settings, "chatLog", "Keep /chatlog on",
            "Turns the game's chat log file back on at login. The file is Logs/WoWChatLog.txt.",
            ApplyChatLog)

        optionsWindow:AddCheckbox(settings, "keepHistory", "Keep the chat after a reload or logout",
            "The last lines of each chat window come back the next time this character logs in.", PruneHistory)
        optionsWindow:AddSlider(settings, "historyLines", "Lines kept per window", 25, 100, 5, "%s: %d")
        optionsWindow:AddCheckbox(settings, "historyWhispers", "Keep whispers too",
            "They are written to OxedHub's saved settings file as plain text. Battle.net whispers are never kept.", ForgetWhispers)
        optionsWindow:AddCheckbox(settings, "historyDim", "Show the old lines darker")
        optionsWindow:AddNote("Set the key first: Escape, Options, Key Bindings, OxedHub, Copy Chat. Without a key, use /copychat or the button on the chat window.\n\nIn the window, click a line to select it and press Ctrl+C. Select all takes the whole log.")
    end
    optionsWindow:Show()
end

-- ── Registration ────────────────────────────────────────────────────────────

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    BindSettings()
    ApplyChatLog()
    StartHistory()

    if not OxedHub.ModuleAPI then
        if settings.enabled ~= false then InstallHooks() end
        return
    end

    OxedHub.ModuleAPI:Register({
        id       = "copychat",
        name     = "Copy Chat",
        version  = "1.3.0",
        updated  = 20261226,  -- keeps the chat across a reload
        author   = "Oxed",
        category = "chat",
        keywords = { "copy", "chat", "text", "clipboard", "chattynator", "history", "reload", "keep" },
        -- Short enough to be read in full on the card, which clips what does
        -- not fit. The key comes first because without one the module does
        -- nothing at all.
        desc     = "Opens the chat as text to copy (set a key in Key Bindings), and can keep it after a reload.",
        icon     = "Interface\\Icons\\INV_Misc_Note_01",

        defaults = DEFAULTS,

        OnOptionsShow = function() ShowOptions() end,

        OnEnable = function(_, config)
            settings = config
            InstallHooks()
            AttachAll()
        end,

        OnDisable = function()
            if window then window:Hide() end
            HideAllButtons()
        end,
    })
end)
