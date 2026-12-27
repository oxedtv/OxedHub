-- ============================================================================
-- Item Tooltips: quests, reputation, knowledge and vendors
-- Four more lines on an item, each with its own switch:
--
--   * Quest items: the quest an item starts and whether you did it, or the
--     quest in your log that wants it.
--   * Reputation: an item that gives reputation, or needs it, shows where you
--     stand with that faction.
--   * Knowledge: an item that gives profession knowledge shows how much you
--     have not spent yet.
--   * Vendors: who sells the item, learned from the vendors you visit.
--
-- Loaded after ItemTooltips.lua, whose helpers it takes from _private.
--
-- ⚠ Notes for whoever edits this next:
--   * There is no list of reputation items here. The faction is found by its
--     name in the item's own "Use:" or "Requires" line, so it works in any
--     language, but only for a faction this account has met, and only when the
--     game writes the name the same way in both places.
--   * The bag slot comes from the tooltip's own getter, not from the button
--     under the mouse: bag addons use buttons of their own.
--   * The unspent knowledge can only be asked for once the skill line is
--     known, and the game lists those while the profession window is open.
--   * A vendor seen in two places far apart travels with a player (a mount or
--     a toy). It is marked and never shown.
--   * vendors, vendorNpcs and knowledge are private to the account and must
--     never be listed in SHARE_TABLES.
-- ============================================================================

local addonName, OxedHub = ...
local print = OxedHub.Print or print
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local ItemTooltips = OxedHub.ItemTooltips
local P = ItemTooltips and ItemTooltips._private
if not P then return end
local Clean, Ask, AddInfo, ClassHex = P.Clean, P.Ask, P.AddInfo, P.ClassHex

local Extras = {}
ItemTooltips.Extras = Extras

local PREFIX = "|cff00ff00OxedHub:|r "
local MAX_ITEMS = 6000      -- items remembered with their vendors
local FEW, MANY = 2, 5      -- vendors on a tooltip, and with Shift held
local SAME_PLACE = 150      -- yards; further apart and the vendor travels

local settings
local watcher = CreateFrame("Frame")

local function Text(v)
    v = Clean(v)
    return type(v) == "string" and v ~= "" and v or nil
end

local function Number(v)
    v = Clean(v)
    return type(v) == "number" and v or nil
end

-- ── What the tooltip is about ───────────────────────────────────────────────

-- The getter behind a tooltip and its first two arguments: "GetBagItem", 0, 3.
local function Source(tooltip)
    local info = tooltip.GetPrimaryTooltipInfo and tooltip:GetPrimaryTooltipInfo()
    if type(info) ~= "table" then return nil end
    local args = info.getterArgs
    if type(args) ~= "table" then return Text(info.getterName) end
    return Text(info.getterName), Number(args[1]), Number(args[2])
end

-- Calls fn(text) for each line of the item's own text until it returns
-- something, and returns that.
local function EachLine(data, fn)
    local lines = type(data) == "table" and data.lines
    if type(lines) ~= "table" then return nil end
    for _, line in ipairs(lines) do
        local text = type(line) == "table" and Text(line.leftText)
        local found = text and fn(text)
        if found then return found end
    end
    return nil
end

local function IsUseLine(text)
    return text:find(ITEM_SPELL_TRIGGER_ONUSE or "Use:", 1, true) ~= nil
end

-- ── Quest items ─────────────────────────────────────────────────────────────

local STATE = {
    done   = { "Done", 0.4, 1, 0.4 },
    active = { "In your log", 1, 0.82, 0 },
    new    = { "Not done yet", 1, 1, 1 },
}

-- The quest in the log with an objective that names this item.
local function QuestWanting(itemName)
    if not (C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives) then return nil end
    for i = 1, (Number(C_QuestLog.GetNumQuestLogEntries()) or 0) do
        local info = C_QuestLog.GetInfo(i)
        local id = type(info) == "table" and not info.isHeader and Number(info.questID)
        if id and id > 0 then
            for _, objective in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
                local text = Text(objective.text)
                if text and text:find(itemName, 1, true) then return Text(info.title) end
            end
        end
    end
    return nil
end

local function QuestLine(tooltip, itemId, getter, bag, slot)
    if getter ~= "GetBagItem" or not (bag and slot) then return end
    local info = Ask(C_Container.GetContainerItemQuestInfo, bag, slot)
    if type(info) ~= "table" then return end
    local questID = Number(info.questID)
    if questID and OxedHub.QuestItemState then
        local title, state = OxedHub.QuestItemState(questID, info.isActive)
        local s = STATE[state]
        if s then
            AddInfo(tooltip, L["Starts a quest"], ("%s (%s)"):format(title, L[s[1]]), s[2], s[3], s[4])
        end
    elseif Clean(info.isQuestItem) == true then
        local name = Text((C_Item.GetItemInfo(itemId)))
        local title = name and QuestWanting(name)
        if title then AddInfo(tooltip, L["Quest"], title, 1, 0.82, 0) end
    end
end

-- ── Reputation ──────────────────────────────────────────────────────────────

-- The word for reputation without its first letter and last two: capitals and
-- word endings differ inside a sentence. Short words are kept whole.
local function Stem(word)
    local chars = {}
    for c in word:gmatch("[^\128-\191][\128-\191]*") do chars[#chars + 1] = c end
    if #chars <= 4 then return word end
    return table.concat(chars, "", 2, #chars - 2)
end

local repStem, needPrefix
local factions, factionsAt = {}, nil    -- { name, id }, longest name first

-- Every faction with a name: the open part of the game's list, the renown
-- factions, and what the Reputations module has learned.
local function Factions()
    if factionsAt and GetTime() - factionsAt < 120 then return factions end
    factionsAt = GetTime()
    wipe(factions)
    local seen = {}
    local function Add(id, name)
        id, name = Number(id), Text(name)
        if id and id > 0 and name and not seen[id] then
            seen[id] = true
            factions[#factions + 1] = { name, id }
        end
    end
    if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        for i = 1, (Number(C_Reputation.GetNumFactions()) or 0) do
            local data = Ask(C_Reputation.GetFactionDataByIndex, i)
            if type(data) == "table" and (not data.isHeader or data.isHeaderWithRep) then
                Add(data.factionID, data.name)
            end
        end
    end
    if C_MajorFactions and C_MajorFactions.GetMajorFactionIDs and C_MajorFactions.GetMajorFactionData then
        for _, id in ipairs(Ask(C_MajorFactions.GetMajorFactionIDs) or {}) do
            local data = Ask(C_MajorFactions.GetMajorFactionData, id)
            if type(data) == "table" then Add(id, data.name) end
        end
    end
    local saved = OxedHubDB and OxedHubDB.modules and OxedHubDB.modules.reputations
    if type(saved) == "table" and type(saved.known) == "table" then
        for id, known in pairs(saved.known) do
            if type(known) == "table" then Add(id, known.n) end
        end
    end
    table.sort(factions, function(a, b)
        if #a[1] ~= #b[1] then return #a[1] > #b[1] end
        return a[2] < b[2]
    end)
    return factions
end

local function FactionIn(text)
    if not repStem then
        repStem = Stem(REPUTATION or "Reputation")
        needPrefix = (ITEM_REQ_REPUTATION or "Requires %s - %s"):match("^(.-)%%") or ""
    end
    local gives = IsUseLine(text) and text:find(repStem, 1, true)
    local needs = needPrefix ~= "" and text:find(needPrefix, 1, true) == 1
    if not (gives or needs) then return nil end
    for _, f in ipairs(Factions()) do
        if text:find(f[1], 1, true) then return f end
    end
    return nil
end

local function ReputationLine(tooltip, data)
    -- Standings can be secret in a fight.
    if InCombatLockdown() or not OxedHub.ReputationStanding then return end
    local faction = EachLine(data, FactionIn)
    if not faction then return end
    local e, best, who = OxedHub.ReputationStanding(faction[2])
    if not e then return end
    local text = e.l
    if not e.done and e.m and e.m > 1 then
        text = ("%s  %s / %s"):format(text, BreakUpLargeNumbers(e.c), BreakUpLargeNumbers(e.m))
    end
    AddInfo(tooltip, faction[1], text)
    if e.p then tooltip:AddLine(L["A paragon cache is waiting"], 0.4, 1, 0.4) end
    if best then
        AddInfo(tooltip, L["Furthest along"], ("|c%s%s|r  %s"):format(ClassHex(who.class), who.name or "?", best.l or ""))
    end
end

-- ── Unspent knowledge ───────────────────────────────────────────────────────
-- settings.knowledge["Name-Realm"] = { [skillLine] = { n = 12, name = "Midnight
-- Alchemy", currency = "Midnight Alchemy Knowledge" } }

local function ReadKnowledge(skillLine, record)
    local info = Ask(C_ProfSpecs.GetCurrencyInfoForSkillLine, skillLine)
    local n = type(info) == "table" and Number(info.numAvailable)
    if not n then return end
    record.n, record.currency = n, Text(info.currencyName) or record.currency
end

local function RefreshKnowledge()
    if not (settings and C_ProfSpecs and C_ProfSpecs.GetCurrencyInfoForSkillLine) then return end
    local key = P.PlayerKey()
    for skillLine, record in pairs(key and settings.knowledge[key] or {}) do ReadKnowledge(skillLine, record) end
end

-- The profession window is open: note its skill lines that take knowledge.
local function LearnSkillLines()
    if not (settings and settings.enabled and C_ProfSpecs and C_ProfSpecs.GetCurrencyInfoForSkillLine
        and C_ProfSpecs.SkillLineHasSpecialization and C_TradeSkillUI and C_TradeSkillUI.GetChildProfessionInfos) then return end
    -- Somebody else's profession, opened from a link or the guild list.
    if Ask(C_TradeSkillUI.IsTradeSkillLinked) or Ask(C_TradeSkillUI.IsTradeSkillGuild) then return end
    local key = P.PlayerKey()
    if not key then return end
    for _, child in ipairs(Ask(C_TradeSkillUI.GetChildProfessionInfos) or {}) do
        local skillLine, name = Number(child.professionID), Text(child.professionName)
        if skillLine and name and Ask(C_ProfSpecs.SkillLineHasSpecialization, skillLine) == true then
            local mine = settings.knowledge[key]
            if type(mine) ~= "table" then
                mine = {}
                settings.knowledge[key] = mine
            end
            mine[skillLine] = mine[skillLine] or {}
            mine[skillLine].name = name
            ReadKnowledge(skillLine, mine[skillLine])
        end
    end
end

-- The skill line whose knowledge a "Use:" line names, among all characters'.
local function SkillLineIn(text)
    if not IsUseLine(text) then return nil end
    for _, lines in pairs(settings.knowledge) do
        for skillLine, record in pairs(lines) do
            if (record.currency and text:find(record.currency, 1, true))
                or (record.name and text:find(record.name, 1, true)) then
                return skillLine
            end
        end
    end
    return nil
end

local function KnowledgeLine(tooltip, data)
    if InCombatLockdown() or not next(settings.knowledge) then return end
    local skillLine = EachLine(data, SkillLineIn)
    if not skillLine then return end
    RefreshKnowledge()
    local key = P.PlayerKey()
    local mine = key and settings.knowledge[key] and settings.knowledge[key][skillLine]
    if mine and mine.n then
        AddInfo(tooltip, L["Unspent knowledge"], tostring(mine.n), 1, 0.82, 0)
    end
    for altKey, lines in pairs(settings.knowledge) do
        local record = altKey ~= key and lines[skillLine]
        if record and (record.n or 0) > 0 then
            Extras.moreWithShift = true   -- also while held, so letting go redraws
            if IsShiftKeyDown() then
                local who = settings.characters[altKey] or {}
                AddInfo(tooltip, ("|c%s%s|r"):format(ClassHex(who.class), who.name or altKey), tostring(record.n))
            end
        end
    end
end

-- ── Vendors ─────────────────────────────────────────────────────────────────
-- settings.vendors[itemID] = { [npcID] = true }
-- settings.vendorNpcs[npcID] = { n = name, m = map, x, y = place on it,
--   c, wx, wy = the same in yards, f = faction, s = last seen, w = travels }

-- Where the player stands in yards, and on which continent. nil in instances.
local function Yards()
    if not UnitPosition then return nil end
    local ok, a, b, _, continent = pcall(UnitPosition, "player")
    if not ok then return nil end
    return Number(continent), Number(a), Number(b)
end

local function Distance(npc, c, wx, wy)
    if not (c and wx and wy and npc.wx and npc.wy) or npc.c ~= c then return nil end
    return math.sqrt((npc.wx - wx) ^ 2 + (npc.wy - wy) ^ 2)
end

-- Too many items: the vendors seen longest ago go first.
local function Prune()
    local count = 0
    for _ in pairs(settings.vendors) do count = count + 1 end
    if count <= MAX_ITEMS then return end
    local order = {}
    for id in pairs(settings.vendorNpcs) do order[#order + 1] = id end
    table.sort(order, function(a, b)
        return (settings.vendorNpcs[a].s or 0) < (settings.vendorNpcs[b].s or 0)
    end)
    -- Always keep the newest one: it is the vendor just read.
    for i = 1, math.min(math.ceil(#order / 5), #order - 1) do settings.vendorNpcs[order[i]] = nil end
    for itemID, sellers in pairs(settings.vendors) do
        for id in pairs(sellers) do
            if not settings.vendorNpcs[id] then sellers[id] = nil end
        end
        if not next(sellers) then settings.vendors[itemID] = nil end
    end
end

local function ReadVendor()
    if not (settings and settings.enabled and settings.showVendor) or InCombatLockdown() then return end
    if not (GetMerchantNumItems and GetMerchantItemID) then return end
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local guid, name = Text(Ask(UnitGUID, "npc")), Text(Ask(UnitName, "npc"))
    if not (guid and name) then return end
    local kind, _, _, _, _, npcID = strsplit("-", guid)
    npcID = tonumber(npcID)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not npcID then return end

    local npc = settings.vendorNpcs[npcID]
    if type(npc) ~= "table" then
        npc = {}
        settings.vendorNpcs[npcID] = npc
    end
    local c, wx, wy = Yards()
    if c and npc.c then
        local far = Distance(npc, c, wx, wy)
        if npc.c ~= c or (far and far > SAME_PLACE) then npc.w = true end
    end
    npc.n, npc.s, npc.f = name, time(), Text(Ask(UnitFactionGroup, "npc"))
    npc.c, npc.wx, npc.wy = c, wx, wy
    npc.m = C_Map and C_Map.GetBestMapForUnit and Number(Ask(C_Map.GetBestMapForUnit, "player"))
    npc.x, npc.y = nil, nil
    local pos = npc.m and Ask(C_Map.GetPlayerMapPosition, npc.m, "player")
    if type(pos) == "table" and pos.GetXY then
        local x, y = pos:GetXY()
        npc.x, npc.y = Number(x), Number(y)
    end

    for i = 1, (Number(GetMerchantNumItems()) or 0) do
        local id = Number(GetMerchantItemID(i))
        if id then
            settings.vendors[id] = settings.vendors[id] or {}
            settings.vendors[id][npcID] = true
        end
    end
    Prune()
end

local readQueued = false
local function QueueVendor()
    if readQueued then return end
    readQueued = true
    C_Timer.After(0.3, function()
        readQueued = false
        ReadVendor()
    end)
end

-- The vendors selling an item that this character can use, nearest first.
local function Sellers(itemID)
    local list = {}
    local faction = UnitFactionGroup("player")
    local c, wx, wy = Yards()
    for id in pairs(settings.vendors[itemID] or {}) do
        local npc = settings.vendorNpcs[id]
        if npc and not npc.w and (not npc.f or npc.f == faction) then
            list[#list + 1] = { npc = npc, far = Distance(npc, c, wx, wy) or math.huge }
        end
    end
    table.sort(list, function(a, b)
        if a.far ~= b.far then return a.far < b.far end
        return a.npc.n < b.npc.n
    end)
    return list
end

local function Place(npc)
    local info = npc.m and C_Map.GetMapInfo and C_Map.GetMapInfo(npc.m)
    local zone = type(info) == "table" and info.name or ""
    if npc.x and npc.y then
        return ("%s (%.1f, %.1f)"):format(zone, npc.x * 100, npc.y * 100)
    end
    return zone
end

local function VendorLines(tooltip, itemID, getter)
    if getter == "GetMerchantItem" then return end   -- you are standing at one
    local list = Sellers(itemID)
    local limit = IsShiftKeyDown() and MANY or FEW
    for i = 1, math.min(limit, #list) do
        local npc = list[i].npc
        AddInfo(tooltip, i == 1 and L["Sold by"] or " ", ("%s  |cff9d9d9d%s|r"):format(npc.n, Place(npc)))
    end
    if #list > FEW then Extras.moreWithShift = true end
end

-- A pin on the nearest vendor known to sell the item in the message.
local function PinVendor(msg)
    if not settings then return end
    local itemID = tonumber((msg or ""):match("item:(%d+)") or (msg or ""):match("^%s*(%d+)%s*$"))
    if not itemID then
        print(PREFIX .. L["/oxvendor and a Shift-clicked item puts a map pin on the nearest vendor you have visited that sells it."])
        return
    end
    local first = Sellers(itemID)[1]
    if not first then
        print(PREFIX .. L["No vendor you have visited sells that."])
        return
    end
    local npc = first.npc
    print(PREFIX .. ("%s: %s"):format(npc.n, Place(npc)))
    if not (npc.m and npc.x and npc.y and OxedHub:SetMapPin(npc.m, npc.x, npc.y)) then
        print(PREFIX .. L["This map takes no pin."])
    end
end

SLASH_OXEDHUB_VENDOR1 = "/oxvendor"
SlashCmdList["OXEDHUB_VENDOR"] = PinVendor

-- ── For ItemTooltips.lua ────────────────────────────────────────────────────

function Extras:Bind(config)
    settings = config
    for _, key in ipairs({ "vendors", "vendorNpcs", "knowledge" }) do
        if type(config[key]) ~= "table" then config[key] = {} end
    end
end

-- moreWithShift says the last tooltip has more to show while Shift is held.
function Extras:AddLines(tooltip, itemID, data)
    self.moreWithShift = false
    local getter, a, b = Source(tooltip)
    -- One line that fails must not take the others with it.
    if settings.showQuestItem then pcall(QuestLine, tooltip, itemID, getter, a, b) end
    if settings.showRepItem then pcall(ReputationLine, tooltip, data) end
    if settings.showKnowledge then pcall(KnowledgeLine, tooltip, data) end
    if settings.showVendor then pcall(VendorLines, tooltip, itemID, getter) end
end

watcher:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        QueueVendor()
    elseif event == "TRADE_SKILL_SHOW" then
        C_Timer.After(1, LearnSkillLines)
    elseif event == "PLAYER_LOGOUT" then
        pcall(RefreshKnowledge)
    end
end)

function Extras:Start()
    for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "TRADE_SKILL_SHOW", "PLAYER_LOGOUT" }) do
        pcall(watcher.RegisterEvent, watcher, event)
    end
end

function Extras:Stop()
    watcher:UnregisterAllEvents()
end

function Extras:BuildWindow(API, choices)
    local w = API:CreateOptionsWindow("Item Tooltips: Quests and Vendors", 460, 420)
    w:AddCheckbox(settings, "showQuestItem", "Quest items", "The quest an item in your bags starts and whether you did it, or the quest in your log that wants it.")
    w:AddCheckbox(settings, "showRepItem", "Reputation items", "Your standing with the faction an item gives reputation with, or needs it from. Out of combat.")
    if C_ProfSpecs then
        w:AddCheckbox(settings, "showKnowledge", "Unspent profession knowledge", "On items that give knowledge. Open each profession's window once so it is known.")
    end
    w:AddCheckbox(settings, "showVendor", "Who sells it", "Learned from the vendors you visit, the nearest first.")
    w:AddChoice(settings, "mod_extras", "Show these", choices)
    w:AddNote("Hold Shift for more vendors and for your other characters' knowledge. /oxvendor and a Shift-clicked item puts a map pin on the nearest vendor.")
    local forget = P.Button(w, L["Forget all vendors"], 200, function()
        API:Confirm(L["Forget every vendor you have visited?"], function()
            wipe(settings.vendors)
            wipe(settings.vendorNpcs)
        end)
    end)
    forget:SetPoint("TOPLEFT", w, "TOPLEFT", 20, w.cursorY - 4)
    w.cursorY = w.cursorY - 34
    P.FitHeight(w)
    return w
end
