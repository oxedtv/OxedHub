-- ============================================================================
-- Quality of Life: Healthstones (part of the Quality of Life module)
-- For a warlock in a group: a small list of the group saying who has a
-- Healthstone, who used theirs, and who has not had one yet. Works on Forever
-- (stones are made and traded) and on the main game (Soulwell).
--
-- How it knows, best first:
--   * A member who also runs OxedHub says how many they carry, over the addon
--     channel, when it changes and when the warlock asks.
--   * A trade: a Healthstone you hand over marks the player you traded with.
--   * A Soulwell: a member taking a stone casts Create Healthstone.
--   * A member eating one (their cast of the stone's spell) has used it.
-- Anything else shows "?": the game does not show other players' bags.
-- Right-click a name to mark it by hand.
--
-- Settings live in OxedHubDB.modules.qualityoflife (the hs* keys in DEFAULTS
-- in QualityOfLife.lua). QualityOfLife.lua calls Start / Stop / Build.
--
-- ⚠ Notes for whoever edits this next:
--   * Item and spell ids are candidates: a wrong one finds nothing. The use
--     spells are also read from the items themselves (GetItemSpell).
--   * No combat log: it is closed to addons on 12.0. UNIT_SPELLCAST_SUCCEEDED
--     for other players can carry a secret spell id or name in combat there;
--     a secret is skipped, never compared. On Forever nothing is secret.
--   * Addon messages can be refused (throttled, or in an instance fight on
--     12.0). A refused count is sent again a few seconds later, and once more
--     when the fight ends.
--   * What is known about the group is kept for this group only and wiped
--     when you leave it.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Stones = {}
OxedHub.QoLHealthstones = Stones

local PREFIX = "|cff00ccffOxedHub:|r "
local COMM_PREFIX = "OxHubHS"          -- addon channel prefix, at most 16 characters
local QUERY_GAP = 15                   -- seconds between two "who has one?" questions
local SEND_RETRIES, SEND_RETRY_GAP = 3, 3
local ROW_H, PANEL_W, MAX_ROWS = 16, 220, 15
local ICON_FALLBACK = "Interface\\Icons\\INV_Stone_04"

-- Healthstones that can be carried: Minor, Lesser, Healthstone, Greater and
-- Major, the same with Improved Healthstone, Master, and the main game's.
local HEALTHSTONE_ITEMS = {
    5512, 5511, 5509, 5510, 9421,
    19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011, 19012, 19013,
    22103, 22104, 22105,
    224464,
}

-- The spells cast by eating one. More are added from the items at run time.
local USE_SPELL_IDS = {
    6262, 6263, 5720, 5723, 11732,
    23468, 23469, 23470, 23471, 23472, 23473, 23474, 23475, 23476, 23477,
}

-- Create Healthstone, every rank, and taking a stone from a Soulwell. Any
-- other spell whose name starts like Create Healthstone counts too.
local CREATE_SPELL_IDS = { 6201, 6202, 5699, 11729, 11730, 34130 }

local settings
local running = false
local isWarlock = false
local myName
local events = CreateFrame("Frame")

local useSpells, createSpells = {}, {}
local createNameCache = {}             -- spellID -> true / false, by name
local members = {}                     -- bare name -> { state, via, count, at }
local roster = {}                      -- { name, class } in group order
local warlockInGroup = false           -- another warlock is in the group
local lastQuery = 0
local lastSentCount
local pendingSend = false
local previewing = false
local panel
local Refresh                          -- defined with the panel

-- ── Small helpers ───────────────────────────────────────────────────────────

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Members are filed under the bare name: the addon channel names everyone
-- "Name-Realm" while UnitName hands back the realm apart.
local function BareName(name)
    name = Plain(name)
    if type(name) ~= "string" or name == "" then return nil end
    return name:match("^([^%-]+)") or name
end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, id)
        return ok and Plain(name) or nil
    end
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, id)
        return ok and Plain(name) or nil
    end
    return nil
end

-- "Create Healthstone (Minor)" -> "Create Healthstone".
local function BaseName(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("%s*%(.-%)%s*$", ""))
end

local function ItemSpellID(itemID)
    local get = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not get then return nil end
    local ok, _, spellID = pcall(get, itemID)
    return ok and tonumber(Plain(spellID)) or nil
end

local function ItemCount(itemID)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return 0 end
    -- includeUses: a stone with charges counts each charge.
    local ok, n = pcall(get, itemID, false, true)
    return ok and tonumber(Plain(n)) or 0
end

local function OwnStoneCount()
    local total = 0
    for _, id in ipairs(HEALTHSTONE_ITEMS) do total = total + ItemCount(id) end
    return total
end

local function StoneIcon()
    local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if get then
        for _, id in ipairs({ 5512, 224464 }) do
            local ok, icon = pcall(get, id)
            if ok and Plain(icon) then return icon end
        end
    end
    return ICON_FALLBACK
end

local function LearnSpells()
    for _, id in ipairs(USE_SPELL_IDS) do useSpells[id] = true end
    for _, id in ipairs(CREATE_SPELL_IDS) do createSpells[id] = true end
    for _, itemID in ipairs(HEALTHSTONE_ITEMS) do
        local spellID = ItemSpellID(itemID)
        if spellID then
            useSpells[spellID] = true
        elseif C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, itemID)   -- read again on the next roster change
        end
    end
end

local createBase
local function IsCreateSpell(spellID)
    if createSpells[spellID] then return true end
    local known = createNameCache[spellID]
    if known ~= nil then return known end
    createBase = createBase or BaseName(SpellName(6201))
    local name = BaseName(SpellName(spellID))
    known = (createBase ~= nil and name ~= nil and name == createBase) or false
    createNameCache[spellID] = known
    return known
end

local function GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. index end
    else
        units[1] = "player"
        for index = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. index end
    end
    return units
end

-- ── The addon channel ───────────────────────────────────────────────────────
--   Q      the warlock asks: how many do you carry?
--   C:<n>  a member's answer, also sent when the number changes

local function SendAddon(msg, tries)
    local channel = GroupChannel()
    local send = C_ChatInfo and (C_ChatInfo.SendAddonMessage or C_ChatInfo.SendAddOnMessage)
    if not (channel and send) then return end
    local ok, result = pcall(send, COMM_PREFIX, msg, channel)
    -- Success is 0 in the result enum; older clients answered true or nothing.
    local sent = ok and (result == nil or result == true or result == 0)
    tries = tries or 0
    if sent then
        if msg:sub(1, 2) == "C:" then pendingSend = false end
    elseif tries < SEND_RETRIES then
        C_Timer.After(SEND_RETRY_GAP, function() SendAddon(msg, tries + 1) end)
    elseif msg:sub(1, 2) == "C:" then
        pendingSend = true   -- tried once more when the fight ends
    end
end

local function SendCount(force)
    if not (running and settings.hsReply and GroupChannel()) then return end
    local n = OwnStoneCount()
    if not force and n == lastSentCount then return end
    lastSentCount = n
    SendAddon("C:" .. n)
end

local function Query(force)
    if not (running and isWarlock and settings.hsPanel and GroupChannel()) then return end
    local now = GetTime()
    if not force and now - lastQuery < QUERY_GAP then return end
    lastQuery = now
    SendAddon("Q")
end

-- ── What is known ───────────────────────────────────────────────────────────

local function Mark(name, state, via, count)
    name = BareName(name)
    if not name or name == myName then return end
    members[name] = { state = state, via = via, count = count, at = time() }
    if Refresh then Refresh() end
end

local function ReadRoster()
    local list, present = {}, {}
    local otherWarlock = false
    for _, unit in ipairs(GroupUnits()) do
        local okName, name = pcall(UnitName, unit)
        name = okName and BareName(name)
        if name and not present[name] then
            present[name] = true
            local okClass, _, class = pcall(UnitClass, unit)
            class = okClass and Plain(class) or nil
            list[#list + 1] = { name = name, class = class }
            if class == "WARLOCK" and name ~= myName then otherWarlock = true end
        end
    end
    -- In combat the names can be secret and the list comes back short: keep
    -- the old one rather than forget half the group.
    if #list == 0 and IsInGroup() then return end
    for name in pairs(members) do
        if not present[name] then members[name] = nil end
    end
    roster = list
    warlockInGroup = otherWarlock
end

local RANK = { none = 1, used = 2, unknown = 3, has = 4 }

-- The rows to draw: you first, then whoever most needs a stone.
local function Entries()
    if previewing then
        return {
            { name = myName or "You", class = "WARLOCK", state = "has", count = 1, via = "self", me = true },
            { name = "Aldric", class = "WARRIOR", state = "none", count = 0, via = "addon", at = time() - 40 },
            { name = "Brenna", class = "PRIEST", state = "used", via = "cast", at = time() - 300 },
            { name = "Corvin", class = "MAGE", state = "unknown" },
            { name = "Dahlia", class = "ROGUE", state = "has", count = 1, via = "trade", at = time() - 90 },
        }
    end
    local list, mine = {}, nil
    for _, member in ipairs(roster) do
        local entry = { name = member.name, class = member.class }
        if member.name == myName then
            local n = OwnStoneCount()
            entry.state, entry.count, entry.via, entry.me = n > 0 and "has" or "none", n, "self", true
            mine = entry
        else
            local known = members[member.name]
            if known then
                entry.state, entry.count, entry.via, entry.at = known.state, known.count, known.via, known.at
            else
                entry.state = "unknown"
            end
            list[#list + 1] = entry
        end
    end
    table.sort(list, function(a, b)
        if RANK[a.state] ~= RANK[b.state] then return RANK[a.state] < RANK[b.state] end
        return a.name < b.name
    end)
    if mine then table.insert(list, 1, mine) end
    return list
end

-- ── Events ──────────────────────────────────────────────────────────────────

local trade = {}   -- the trade in progress: target, givesStone

local function TradeGivesStone()
    for index = 1, (MAX_TRADABLE_ITEMS or 6) do
        local ok, link = pcall(GetTradePlayerItemLink, index)
        link = ok and Plain(link)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then
            for _, stone in ipairs(HEALTHSTONE_ITEMS) do
                if stone == id then return true end
            end
        end
    end
    return false
end

local function OnTradeShow()
    wipe(trade)
    local ok, name = pcall(UnitName, "NPC")
    trade.target = ok and BareName(name) or nil
end

local function OnTradeAccept()
    trade.givesStone = TradeGivesStone()
    if not trade.target then
        local ok, name = pcall(UnitName, "NPC")
        trade.target = ok and BareName(name) or nil
    end
end

local function OnInfoMessage(first, second)
    local msg = type(second) == "string" and second or first
    if Plain(msg) == nil or msg ~= ERR_TRADE_COMPLETE then return end
    if trade.givesStone and trade.target then
        Mark(trade.target, "has", "trade", 1)
    end
    wipe(trade)
end

local function OnCast(unit, _, spellID)
    if type(unit) ~= "string" or not (unit:find("^party%d") or unit:find("^raid%d")) then return end
    spellID = tonumber(Plain(spellID))
    if not spellID then return end
    local using = useSpells[spellID]
    if not using and not IsCreateSpell(spellID) then return end
    local ok, name = pcall(UnitName, unit)
    name = ok and BareName(name)
    if not name then return end
    if using then
        local known = members[name]
        -- A stone with charges (main game) still has some after one use.
        if known and known.count and known.count > 1 then
            Mark(name, "has", "cast", known.count - 1)
        else
            Mark(name, "used", "cast", 0)
        end
    else
        Mark(name, "has", "well")
    end
end

local function OnAddon(prefix, text, _, sender)
    if Plain(prefix) ~= COMM_PREFIX then return end
    text = Plain(text)
    sender = BareName(sender)
    if type(text) ~= "string" or not sender or sender == myName then return end
    if text == "Q" then
        if settings.hsReply then
            -- Spread out, so a whole raid does not answer in the same moment.
            C_Timer.After(math.random() * 1.5, function() SendCount(true) end)
        end
        return
    end
    local n = tonumber(text:match("^C:(%d+)$"))
    if n and isWarlock then
        Mark(sender, n > 0 and "has" or "none", "addon", n)
    end
end

local bagsQueued = false
local function OnBags()
    if bagsQueued then return end
    bagsQueued = true
    C_Timer.After(1, function()
        bagsQueued = false
        if not running then return end
        if warlockInGroup then SendCount(false) end
        if Refresh then Refresh() end
    end)
end

local function OnRoster()
    if not IsInGroup() then
        wipe(members)
        wipe(roster)
        warlockInGroup = false
        lastSentCount = nil
        if Refresh then Refresh() end
        return
    end
    if not InCombatLockdown() then
        LearnSpells()
        ReadRoster()
    end
    Query(false)
    if Refresh then Refresh() end
end

events:SetScript("OnEvent", function(_, event, ...)
    if not running then return end
    local ok
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        ok = pcall(OnCast, ...)
    elseif event == "CHAT_MSG_ADDON" then
        ok = pcall(OnAddon, ...)
    elseif event == "BAG_UPDATE_DELAYED" then
        ok = pcall(OnBags)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        ok = pcall(OnRoster)
    elseif event == "TRADE_SHOW" then
        ok = pcall(OnTradeShow)
    elseif event == "TRADE_ACCEPT_UPDATE" then
        ok = pcall(OnTradeAccept)
    elseif event == "UI_INFO_MESSAGE" then
        ok = pcall(OnInfoMessage, ...)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingSend then SendCount(true) end
        ok = pcall(OnRoster)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if Refresh then ok = pcall(Refresh) end
    end
end)

-- ── The list on screen ──────────────────────────────────────────────────────

local STATE_TEXT = {
    has     = { "has one", 0.25, 1, 0.25 },
    used    = { "used it", 1, 0.82, 0 },
    none    = { "none", 1, 0.3, 0.3 },
    unknown = { "?", 0.6, 0.6, 0.6 },
}

local VIA_TEXT = {
    self  = "Your bags",
    addon = "Said by their OxedHub",
    trade = "You traded them one",
    well  = "Took one from a Soulwell",
    hand  = "Marked by hand",
    cast  = "Used one",
}

local function Ago(at)
    if not at then return nil end
    local minutes = math.floor((time() - at) / 60)
    if minutes < 1 then return L["just now"] end
    return (L["%d min ago"]):format(minutes)
end

local function ClassColour(name, class)
    local colour = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if colour and colour.colorStr then return "|c" .. colour.colorStr .. name .. "|r" end
    return name
end

-- Right-click: a name without a stone gets one, a name with one loses it.
local function ToggleByHand(name)
    if not name or name == myName or previewing then return end
    local known = members[name]
    if known and known.state == "has" then
        Mark(name, "none", "hand", 0)
    else
        Mark(name, "has", "hand", 1)
    end
end

local function TellGroup()
    if previewing then return end
    local need = {}
    for _, entry in ipairs(Entries()) do
        if not entry.me and entry.state ~= "has" then need[#need + 1] = entry.name end
    end
    if #need == 0 then
        print(PREFIX .. L["everyone in the group has a Healthstone."])
        return
    end
    local channel = GroupChannel()
    if not channel then return end
    -- ⚠ No "|" in chat text: the whole line is refused as an invalid escape.
    local names = table.concat(need, ", ")
    if #names > 180 then names = names:sub(1, 177) .. "..." end
    local text = (L["Healthstones: none seen for %s. Ask me for one."]):format(names)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, text, channel) end
end

local function SavePosition(frame)
    local point, _, relative, x, y = frame:GetPoint()
    settings.hsPoint, settings.hsRelative, settings.hsX, settings.hsY = point, relative, x, y
end

local function PlacePanel(frame)
    frame:ClearAllPoints()
    frame:SetPoint(settings.hsPoint or "CENTER", UIParent, settings.hsRelative or settings.hsPoint or "CENTER",
        settings.hsX or 360, settings.hsY or 120)
end

local function StartDrag() if panel then panel:StartMoving() end end
local function StopDrag()
    if not panel then return end
    panel:StopMovingOrSizing()
    SavePosition(panel)
end

local function GetRow(index)
    local row = panel.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("RightButtonUp")
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", StartDrag)
    row:SetScript("OnDragStop", StopDrag)
    row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.state:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.state:SetJustifyH("RIGHT")
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.label:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
    row:SetScript("OnClick", function(self) ToggleByHand(self.entryName) end)
    row:SetScript("OnEnter", function(self)
        local entry = self.entry
        if not entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(entry.name)
        if entry.via then
            local line = L[VIA_TEXT[entry.via] or ""]
            local ago = Ago(entry.at)
            if ago then line = line .. ", " .. ago end
            GameTooltip:AddLine(line, 1, 1, 1)
        else
            GameTooltip:AddLine(L["Nothing seen yet: no trade, Soulwell or OxedHub answer."], 1, 1, 1, true)
        end
        if not entry.me then
            GameTooltip:AddLine(L["Right-click: mark by hand."], 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.rows[index] = row
    return row
end

local function BuildPanel()
    if panel then return panel end
    -- Unnamed on purpose: a small list, not a window, so no signature.
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(PANEL_W, 60)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", StartDrag)
    f:SetScript("OnDragStop", StopDrag)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.05, 0.07, 0.85)
        f:SetBackdropBorderColor(0.45, 0.25, 0.55, 0.9)
    end

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(16, 16)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -6)
    f.icon:SetTexture(StoneIcon())

    f.tell = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.tell:SetSize(74, 18)
    f.tell:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -5)
    f.tell:SetNormalFontObject("GameFontHighlightSmall")
    f.tell:SetText(L["Tell group"])
    f.tell:SetScript("OnClick", TellGroup)
    f.tell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Tell group"])
        GameTooltip:AddLine(L["Says in group chat who has no Healthstone you know of."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.tell:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.title:SetPoint("RIGHT", f.tell, "LEFT", -4, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.more:SetJustifyH("LEFT")

    f.rows = {}
    PlacePanel(f)
    f:Hide()
    if OxedHub.HideInPetBattle then OxedHub:HideInPetBattle(f) end
    panel = f
    return f
end

local function ShouldShow()
    if not (running and settings and settings.hsPanel and isWarlock) then return false end
    if previewing then return true end
    if not IsInGroup() then return false end
    if InCombatLockdown() and not settings.hsInCombat then return false end
    return true
end

local function Draw()
    if not ShouldShow() then
        if panel then panel:Hide() end
        return
    end
    BuildPanel()
    local entries = Entries()
    local have, others = 0, 0
    for _, entry in ipairs(entries) do
        if not entry.me then
            others = others + 1
            if entry.state == "has" then have = have + 1 end
        end
    end
    if settings.hsHideAllSet and not previewing and others > 0 and have == others then
        panel:Hide()
        return
    end
    panel.title:SetText((L["Healthstones %d/%d"]):format(have, others))

    local shown = math.min(#entries, MAX_ROWS)
    for index = 1, shown do
        local entry = entries[index]
        local row = GetRow(index)
        row.entry = entry
        row.entryName = entry.name
        local label = ClassColour(entry.name, entry.class)
        if entry.me then label = label .. " |cff9d9d9d" .. L["(you)"] .. "|r" end
        row.label:SetText(label)
        local look = STATE_TEXT[entry.state] or STATE_TEXT.unknown
        local text = L[look[1]]
        if entry.state == "has" and entry.count and entry.count > 1 then
            text = (L["%d charges"]):format(entry.count)
        end
        row.state:SetText(text)
        row.state:SetTextColor(look[2], look[3], look[4])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -26 - (index - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -26 - (index - 1) * ROW_H)
        row:Show()
    end
    for index = shown + 1, #panel.rows do
        panel.rows[index].entry = nil
        panel.rows[index]:Hide()
    end

    local height = 26 + shown * ROW_H + 6
    if #entries > shown then
        panel.more:ClearAllPoints()
        panel.more:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -26 - shown * ROW_H - 2)
        panel.more:SetText((L["+%d more"]):format(#entries - shown))
        panel.more:Show()
        height = height + 14
    else
        panel.more:Hide()
    end
    panel:SetHeight(height)
    panel:Show()
end

local drawQueued = false
Refresh = function()
    if drawQueued then return end
    drawQueued = true
    C_Timer.After(0.1, function()
        drawQueued = false
        local ok = pcall(Draw)
        if not ok and panel then panel:Hide() end
    end)
end

-- ── Start and stop ──────────────────────────────────────────────────────────

local function Listen(event, on)
    if on then
        pcall(events.RegisterEvent, events, event)   -- not every client has every event
    else
        pcall(events.UnregisterEvent, events, event)
    end
end

function Stones:Apply()
    if not (running and settings) then
        events:UnregisterAllEvents()
        if panel then panel:Hide() end
        return
    end
    local _, class = UnitClass("player")
    isWarlock = Plain(class) == "WARLOCK"
    myName = BareName(UnitName("player"))

    local watch = isWarlock and settings.hsPanel == true
    local reply = settings.hsReply == true
    if (watch or reply) and C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, COMM_PREFIX)
    end
    Listen("CHAT_MSG_ADDON", watch or reply)
    Listen("GROUP_ROSTER_UPDATE", watch or reply)
    Listen("PLAYER_ENTERING_WORLD", watch or reply)
    Listen("BAG_UPDATE_DELAYED", watch or reply)
    Listen("PLAYER_REGEN_ENABLED", watch or reply)
    Listen("PLAYER_REGEN_DISABLED", watch)
    Listen("UNIT_SPELLCAST_SUCCEEDED", watch)
    Listen("TRADE_SHOW", watch)
    Listen("TRADE_ACCEPT_UPDATE", watch)
    Listen("UI_INFO_MESSAGE", watch)

    if watch or reply then
        LearnSpells()
        if not InCombatLockdown() then ReadRoster() end
        Query(false)   -- not forced: ticking options must not spam the group
    end
    Refresh()
end

function Stones:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Stones:Stop()
    running = false
    previewing = false
    events:UnregisterAllEvents()
    if panel then panel:Hide() end
end

-- A made-up group, to place the list and see it without one.
function Stones:TogglePreview()
    if not running then
        print(PREFIX .. L["switch Quality of Life on first (Enabled on its card)."])
        return
    end
    if not isWarlock then
        print(PREFIX .. L["the Healthstones list is for warlocks."])
        return
    end
    previewing = not previewing
    Refresh()
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Healthstones tab of Quality of Life's window (see Automation.lua).

function Stones:Build(left, right, config)
    settings = settings or config
    local function Changed() Stones:Apply() end

    left:Heading("For warlocks")
    left:AddCheckbox(settings, "hsPanel", "Show who in your group has a Healthstone",
        "A small list while you are in a group: has one, used it, none, or ? when nothing is known.", Changed)
    left:AddCheckbox(settings, "hsInCombat", "Keep the list on screen in a fight", nil, Changed)
    left:AddCheckbox(settings, "hsHideAllSet", "Hide the list when everyone has one", nil, Changed)
    left:AddNote("It learns from your trades, from Soulwell use, from members eating a stone, and exactly from members who also run OxedHub. Right-click a name to mark it by hand. Drag the list to move it.")
    left:AddNote("/oxhs test shows a made-up group, /oxhs ask asks the group again, /oxhs reset puts the list back in the middle.")

    right:Heading("For everyone")
    right:AddCheckbox(settings, "hsReply", "Tell your group's warlock how many Healthstones you carry",
        "Only the number, over OxedHub's own addon channel, and only while a warlock is in your group.", Changed)
end

function Stones:ShowOptions()
    if OxedHub.QoLShowOptions then OxedHub.QoLShowOptions("healthstones") end
end

-- ── Slash command ───────────────────────────────────────────────────────────

SLASH_OXEDHUBHEALTHSTONES1 = "/oxhs"
SlashCmdList.OXEDHUBHEALTHSTONES = function(msg)
    msg = (type(msg) == "string" and msg or ""):lower():match("^%s*(%S*)")
    if msg == "test" then
        Stones:TogglePreview()
    elseif msg == "ask" then
        if running then Query(true) end
    elseif msg == "reset" then
        if settings then
            settings.hsPoint, settings.hsRelative, settings.hsX, settings.hsY = nil, nil, nil, nil
            if panel then PlacePanel(panel) end
        end
    else
        Stones:ShowOptions()
    end
end
