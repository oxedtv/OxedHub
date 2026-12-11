-- ============================================================================
-- Quality of Life: Target Range (part of the Quality of Life module)
-- How far away your target is, on a small number you place on the screen,
-- coloured by what you can do from there: blue in melee, green within reach
-- of your spells, grey past them. Optionally your focus under it and the unit
-- under the mouse beside the pointer.
--
-- The game gives addons no distance, only "is this in range". The number is
-- the step between the largest range the unit is out of and the smallest it
-- is in. Steps come from range-check items, the two interact distances and
-- the spells in your spellbook.
--
-- Settings live in OxedHubDB.modules.qualityoflife (targetRange and the tr*
-- keys in DEFAULTS in QualityOfLife.lua). QualityOfLife.lua calls Start /
-- Stop / Build.
--
-- ⚠ Notes for whoever edits this next:
--   * Items and CheckInteractDistance are protected in combat for FRIENDLY
--     units (ADDON_ACTION_BLOCKED, even inside pcall), not for enemies. In a
--     fight they are asked only about a unit UnitCanAttack plainly says is an
--     enemy; a friend, or an answer that came back secret, gets spells only.
--     Without them in a fight the number barely moved: only 5 / 30 / 40 yd.
--   * Spell range, UnitExists, UnitCanAttack and UnitIsUnit can all come back
--     secret in a fight: every read goes through Plain / Known, and "cannot
--     tell" keeps what is on screen.
-- ============================================================================

local addonName, OxedHub = ...
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local Range = {}
OxedHub.QoLRange = Range

local TICK = 0.1           -- seconds between range checks
local MELEE = 5            -- yd; a step this short or shorter is melee
local MAX_STEP = 100       -- spells that reach "anywhere" are not a range step
-- Your reach (green) counts only spells up to this far: Hunter's Mark and the
-- like reach 100 yd, and made a target 45-100 yd away read "In range".
local REACH_CAP = 50
local EDGE = 5             -- yd; the last stretch of your reach is "Edge of range"
local ERA = select(4, GetBuildInfo()) < 20000   -- Forever and Classic Era item list first

-- Most translations call the game's yard a metre without changing the number.
local METRES = { deDE = true, esES = true, esMX = true, frFR = true, itIT = true, ptBR = true,
    ruRU = true, koKR = true }
local UNIT = METRES[GetLocale and GetLocale() or ""] and "m" or "yd"

-- The starting colours; the player's own live in settings.trColours (made in
-- EnsureColours, never in DEFAULTS: a table there would be shared by reference).
local COLOURS = {
    melee = { 0.35, 0.65, 1 },
    near  = { 0.35, 0.95, 0.35 },
    edge  = { 1, 0.82, 0.2 },
    far   = { 0.62, 0.62, 0.62 },
}
local BADGES = { melee = "Melee", near = "In range", edge = "Edge of range", far = "Out of range" }
local OUTLINES = { none = "", outline = "OUTLINE", thick = "THICKOUTLINE" }

-- Range-check item IDs, from LibRangeCheck-3.0 (MIT). Range in yd = { item IDs }.
-- HARM / FRIEND are the main game's; ERA_* Classic Era and WoW: Forever's.
local HARM = {
    [2] = { 168948, 194718 }, [3] = { 42732, 200469 }, [4] = { 129055 },
    [5] = { 8149, 15826, 17117, 22259 }, [6] = { 164766, 219525 },
    [7] = { 61323, 62899, 63350, 153249 }, [8] = { 33278, 34368, 35943, 37932 },
    [9] = { 212453 }, [10] = { 9606, 9618, 9619, 9620 }, [12] = { 208068 },
    [15] = { 30651, 30652, 30653, 30654 }, [20] = { 1191, 4388, 10645, 13892 },
    [25] = { 13289, 24268, 31463, 32408 }, [30] = { 835, 1399, 1434, 4479 },
    [35] = { 18904, 24269, 24501, 35121 }, [38] = { 140786 },
    [40] = { 4945, 28767, 33581, 34255 }, [45] = { 23836, 28369, 32698, 34691 },
    [46] = { 202610 }, [50] = { 116139, 129372, 134836, 147017 }, [55] = { 74637 },
    [60] = { 32825, 34111, 34121, 37877 }, [70] = { 41265, 202642 }, [75] = { 185949 },
    [80] = { 35278, 35506, 42769, 49596 }, [90] = { 133925 },
    [100] = { 33119, 41058, 44212, 83134 },
}
local FRIEND = {
    [2] = { 168948, 194718 }, [3] = { 42732, 200469 }, [4] = { 129055 },
    [5] = { 1970, 8149, 15826, 16991 }, [6] = { 164766, 219525 },
    [7] = { 61323, 62899, 63350, 88589 }, [8] = { 33278, 34368, 35943, 37932 },
    [10] = { 17626, 17689, 21267, 22962 }, [12] = { 208068 },
    [15] = { 1251, 2581, 3530, 3531 }, [20] = { 17757, 21519, 22473, 23394 },
    [25] = { 13289, 31463, 34979, 46885 }, [30] = { 954, 955, 1180, 1181 },
    [35] = { 18904, 24501, 35121, 41505 }, [38] = { 140786 },
    [40] = { 1713, 5232, 5323, 8346 }, [45] = { 28369, 32698, 34691, 49647 },
    [46] = { 219320 }, [50] = { 110009, 116139, 147006, 147007 }, [55] = { 74637 },
    [60] = { 32825, 34111, 34121, 37877 }, [70] = { 41265, 202642 },
    [80] = { 35278, 35506, 42769, 50031 }, [90] = { 133925 },
    [100] = { 41058, 44212, 83134, 109082 },
}
local ERA_HARM = {
    [5] = { 8149, 15826, 16308, 17117 }, [10] = { 9606, 9618, 9619, 9620 },
    [15] = { 4559 }, [20] = { 1191, 2012, 4388, 10645 }, [25] = { 13289 },
    [30] = { 835, 1404, 1434, 1444 }, [35] = { 1258, 1399, 1402, 8688 },
    [40] = { 4945, 8348, 191414, 208773 }, [45] = { 221316 },
    [100] = { 5418, 17162, 23715, 23718 },
}
local ERA_FRIEND = {
    [5] = { 1970, 8149, 15826, 16308 }, [10] = { 17626, 17689, 21267, 23164 },
    [15] = { 1251, 2581, 3530, 3531 }, [20] = { 12450, 12451, 12455, 12457 },
    [25] = { 13289 }, [30] = { 954, 955, 1180, 1181 }, [35] = { 18904 },
    [40] = { 1713, 5205, 5323, 8346 }, [45] = { 221316 }, [50] = { 221315 },
    [100] = { 5418, 17162, 23715, 23718 },
}

-- CheckInteractDistance index -> yd (some races stand a little further off).
local INTERACT = { [3] = 8, [4] = 28 }
local INTERACT_RACE = { Tauren = { [3] = 6, [4] = 25 }, Scourge = { [3] = 7, [4] = 27 } }

local settings
local running = false
local enabled = false
local steps = {}                    -- ascending: { range, harm, help, interact, spells = { {id, name} } }
local reach = { harm = MELEE, help = 0 }
local itemsMissing = false
local rebuildPending = false
local frame, cursorFrame
local ticker = CreateFrame("Frame")
local events = CreateFrame("Frame")
local elapsed = 0
local memo = { target = {}, focus = {}, mouseover = {} }

-- ── Small helpers ───────────────────────────────────────────────────────────

local function IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

-- true / false, or nil when the call failed or the answer is secret.
local function Known(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecret(v) then return nil end
    return v and true or false
end

local function Round(v)
    return math.floor(v + 0.5)
end

-- name, minRange, maxRange (plain values or nil)
local function SpellInfo(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(info) == "table" then
            return Plain(info.name), Plain(info.minRange), Plain(info.maxRange)
        end
        return nil
    end
    if GetSpellInfo then
        local ok, name, _, _, _, minRange, maxRange = pcall(GetSpellInfo, id)
        if ok then return Plain(name), Plain(minRange), Plain(maxRange) end
    end
    return nil
end

local function SpellInRange(id, name, unit)
    local ok, v
    if C_Spell and C_Spell.IsSpellInRange then
        ok, v = pcall(C_Spell.IsSpellInRange, id, unit)
    elseif IsSpellInRange and name then
        ok, v = pcall(IsSpellInRange, name, unit)
    end
    if not ok or IsSecret(v) then return nil end
    if v == true or v == 1 then return true end
    if v == false or v == 0 then return false end
    return nil
end

-- harmful, helpful (true / false / nil)
local function SpellKind(id, name)
    if C_Spell and C_Spell.IsSpellHarmful then
        return Known(C_Spell.IsSpellHarmful, id), Known(C_Spell.IsSpellHelpful, id)
    end
    if name and IsHarmfulSpell then
        return Known(IsHarmfulSpell, name), Known(IsHelpfulSpell, name)
    end
    return nil, nil
end

-- Spell IDs of the active, non-passive spells in your spellbook.
local function Spellbook()
    local out = {}
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank then
        local bank = Enum.SpellBookSpellBank.Player
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
            if info and not info.shouldHide then
                for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local item = C_SpellBook.GetSpellBookItemInfo(i, bank)
                    if item and item.itemType == Enum.SpellBookItemType.Spell and not item.isPassive
                            and not item.isOffSpec and item.spellID then
                        out[#out + 1] = item.spellID
                    end
                end
            end
        end
        if #out > 0 or not GetNumSpellTabs then return out end
    end
    if not GetNumSpellTabs then return out end
    local book = BOOKTYPE_SPELL or "spell"
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, count = GetSpellTabInfo(tab)
        for i = offset + 1, offset + count do
            local kind, id = GetSpellBookItemInfo(i, book)
            if kind == "SPELL" and id and not IsPassiveSpell(i, book) then out[#out + 1] = id end
        end
    end
    return out
end

local GetItemInfoFn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local IsItemInRangeFn = (C_Item and C_Item.IsItemInRange) or IsItemInRange

-- The first item of the list the client has loaded; asks for the others.
local function PickItem(ids)
    for _, id in ipairs(ids) do
        local cached = true
        if C_Item and C_Item.IsItemDataCachedByID then cached = C_Item.IsItemDataCachedByID(id) end
        if cached and GetItemInfoFn and GetItemInfoFn(id) then return id end
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    end
    itemsMissing = true
    return nil
end

local function ItemInRange(item, unit)
    if not IsItemInRangeFn then return nil end
    local ok, v = pcall(IsItemInRangeFn, item, unit)
    if not ok or v == nil or IsSecret(v) then return nil end
    return v == true or v == 1
end

-- ── The range steps ─────────────────────────────────────────────────────────

local function Step(list, range)
    for _, s in ipairs(list) do
        if s.range == range then return s end
    end
    local s = { range = range, spells = {} }
    list[#list + 1] = s
    return s
end

local function Merge(a, b)
    local out = {}
    for _, source in ipairs({ a, b }) do
        for range, ids in pairs(source) do
            out[range] = out[range] or {}
            for _, id in ipairs(ids) do table.insert(out[range], id) end
        end
    end
    return out
end

local function Build()
    local list = {}
    itemsMissing = false
    local harm = ERA and Merge(ERA_HARM, HARM) or Merge(HARM, ERA_HARM)
    local friend = ERA and Merge(ERA_FRIEND, FRIEND) or Merge(FRIEND, ERA_FRIEND)
    for range, ids in pairs(harm) do
        local id = PickItem(ids)
        if id then Step(list, range).harm = id end
    end
    for range, ids in pairs(friend) do
        local id = PickItem(ids)
        if id then Step(list, range).help = id end
    end
    local okRace, _, race = pcall(UnitRace, "player")
    race = okRace and Plain(race) or nil
    for index, range in pairs(INTERACT_RACE[race] or INTERACT) do
        Step(list, range).interact = index
    end

    local harmMax, helpMax = 0, 0
    -- A spellbook that cannot be read still leaves the items and interact steps.
    local okBook, book = pcall(Spellbook)
    for _, id in ipairs(okBook and book or {}) do
        local name, minRange, maxRange = SpellInfo(id)
        minRange, maxRange = tonumber(minRange) or 0, tonumber(maxRange) or 0
        if name and maxRange <= MAX_STEP then
            local isHarm, isHelp = SpellKind(id, name)
            -- A spell with a minimum range says "no" up close too, so it
            -- cannot mark a step by its reach.
            if maxRange > 0 and minRange == 0 then
                table.insert(Step(list, maxRange).spells, { id, name })
            elseif maxRange == 0 and isHarm then
                table.insert(Step(list, MELEE).spells, { id, name })   -- melee abilities
            end
            if maxRange <= REACH_CAP then
                if isHarm and maxRange > harmMax then harmMax = maxRange end
                if isHelp and maxRange > helpMax then helpMax = maxRange end
            end
        end
    end

    for i = #list, 1, -1 do
        local s = list[i]
        if not s.harm and not s.help and not s.interact and #s.spells == 0 then table.remove(list, i) end
    end
    table.sort(list, function(a, b) return a.range < b.range end)
    steps = list
    reach.harm = harmMax > MELEE and harmMax or MELEE
    reach.help = helpMax
end

local function RebuildSoon()
    if rebuildPending then return end
    rebuildPending = true
    C_Timer.After(1, function()
        rebuildPending = false
        if enabled then pcall(Build) end
    end)
end

-- true / false / nil (no answer) for one step.
local function Check(step, unit, hostile, calm)
    if calm then
        local item = hostile and step.harm or step.help
        if item then
            local v = ItemInRange(item, unit)
            if v ~= nil then return v end
        end
        if step.interact and CheckInteractDistance then
            local v = Known(CheckInteractDistance, unit, step.interact)
            if v ~= nil then return v end
        end
    end
    for _, spell in ipairs(step.spells) do
        local v = SpellInRange(spell[1], spell[2], unit)
        if v ~= nil then return v end
    end
    return nil
end

-- lo: the largest step the unit is out of (0 if none),
-- hi: the smallest step it is in (nil past every step).
-- sure: UnitCanAttack said "enemy" in a plain value just now.
local function Measure(unit, hostile, sure)
    local calm = not InCombatLockdown() or (hostile and sure)
    local lo, hi = 0, nil
    for _, step in ipairs(steps) do
        local v = Check(step, unit, hostile, calm)
        if v == true then
            hi = step.range
            break
        elseif v == false then
            lo = step.range
        end
    end
    return lo, hi
end

local function Zone(lo, hi, hostile)
    if hostile and hi and hi <= MELEE then return "melee" end
    local limit = hostile and reach.harm or reach.help
    if hi and limit > 0 and hi <= limit then
        if settings.trEdge and limit > MELEE + EDGE and lo >= limit - EDGE then return "edge" end
        return "near"
    end
    return "far"
end

local function RangeText(lo, hi)
    local unit = settings.trShowUnit and (" " .. UNIT) or ""
    if not hi then return ("%d+%s"):format(Round(lo), unit) end
    local style = settings.trStyle
    if style == "max" then return ("%d%s"):format(Round(hi), unit) end
    if style == "mid" then return ("%d%s"):format(Round((lo + hi) / 2), unit) end
    return ("%d-%d%s"):format(Round(lo), Round(hi), unit)
end

-- true: memo filled; false: nothing to show; nil: cannot tell (keep the screen).
local function Read(unit)
    local m = memo[unit]
    local exists = Known(UnitExists, unit)
    if exists == nil then return nil end
    if not exists then return false end
    if Known(UnitIsUnit, unit, "player") then return false end
    local hostile = Known(UnitCanAttack, "player", unit)
    local sure = hostile == true
    if hostile == nil then hostile = m.hostile ~= false else m.hostile = hostile end
    if not hostile and not settings.trFriendly then return false end
    local lo, hi = Measure(unit, hostile, sure)
    m.lo, m.hi, m.zone = lo, hi, Zone(lo, hi, hostile)
    m.text = RangeText(lo, hi)
    return true
end

-- ── On screen ───────────────────────────────────────────────────────────────

local function SavePosition()
    local point, _, relative, x, y = frame:GetPoint(1)
    settings.trPoint, settings.trRelative, settings.trX, settings.trY = point, relative, x, y
end

local function Place()
    frame:ClearAllPoints()
    if settings.trPoint then
        frame:SetPoint(settings.trPoint, UIParent, settings.trRelative or settings.trPoint,
            settings.trX or 0, settings.trY or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    end
end

-- The player's colours, made once settings are bound (see COLOURS).
local function EnsureColours()
    if type(settings.trColours) ~= "table" then settings.trColours = {} end
    for zone, c in pairs(COLOURS) do
        local own = settings.trColours[zone]
        if type(own) ~= "table" then settings.trColours[zone] = { c[1], c[2], c[3] } end
    end
end

local function SetFontSize(text, size)
    if not text.fontPath then text.fontPath = text:GetFont() end
    if not text.fontPath then return end
    local flags = OUTLINES[settings.trOutline] or "OUTLINE"
    pcall(text.SetFont, text, text.fontPath, size, flags)
end

local function CreateFrames()
    if frame then return end
    local f = CreateFrame("Frame", "OxedHubTargetRange", UIParent)
    f:SetSize(150, 58)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    f:Hide()

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.45)

    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.text:SetPoint("TOP", f, "TOP", 0, -4)

    f.badge = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.badge:SetPoint("TOP", f.text, "BOTTOM", 0, -2)

    f.focus = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.focus:SetPoint("TOP", f.badge, "BOTTOM", 0, -2)
    frame = f

    local c = CreateFrame("Frame", "OxedHubTargetRangeCursor", UIParent)
    c:SetSize(80, 20)
    c:SetFrameStrata("TOOLTIP")
    c:EnableMouse(false)
    c:Hide()
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.text:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 0, 0)
    -- Only runs while shown.
    c:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale + 16, y / scale + 4)
    end)
    cursorFrame = c
end

local function Colour(fontString, zone)
    local own = settings.trColours
    local c = own and own[zone] or COLOURS[zone] or COLOURS.far
    fontString:SetTextColor(c[1] or 1, c[2] or 1, c[3] or 1, 1)
end

local function Clamp(v, lo, hi, default)
    v = tonumber(v) or default
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local function ApplyLook()
    if not frame then return end
    EnsureColours()
    frame:SetScale(Clamp(settings.trScale, 50, 200, 100) / 100)
    frame:SetAlpha(Clamp(settings.trOpacity, 10, 100, 100) / 100)
    local size = Clamp(settings.trFontSize, 10, 60, 24)
    SetFontSize(frame.text, size)
    SetFontSize(frame.badge, Clamp(settings.trBadgeSize, 6, 30, 11))
    SetFontSize(frame.focus, Clamp(settings.trBadgeSize, 6, 30, 11) + 1)
    SetFontSize(cursorFrame.text, Clamp(settings.trCursorSize, 8, 40, 15))
    cursorFrame:SetAlpha(Clamp(settings.trOpacity, 10, 100, 100) / 100)
    frame:EnableMouse(not settings.trLocked)
    Place()
end

-- The frame hugs its text, so a background sits close around the number.
-- While unlocked with nothing to show it keeps a faint one, to be found.
local function Layout(placeholder)
    local function W(fs) local t = fs:GetText(); return t and t ~= "" and fs:GetStringWidth() or 0 end
    local function H(fs) local t = fs:GetText(); return t and t ~= "" and (fs:GetStringHeight() + 2) or 0 end
    local width = math.max(W(frame.text), W(frame.badge), W(frame.focus), 20) + 16
    local height = H(frame.text) + H(frame.badge) + H(frame.focus) + 8
    frame:SetSize(width, math.max(height, 20))
    local alpha = Clamp(settings.trBgAlpha, 0, 100, 0) / 100
    if placeholder and alpha < 0.3 then alpha = 0.3 end
    frame.bg:SetColorTexture(0, 0, 0, alpha)
    frame.bg:SetShown(alpha > 0)
end

local function Hidden(m)
    return settings.trHideFar and m.zone == "far"
end

local function Tick()
    local allowed = not settings.trCombatOnly or InCombatLockdown()
    local unlocked = not settings.trLocked

    -- The target, and the focus under it. Read's nil ("cannot tell") must
    -- stay nil, so no `allowed and Read() or false` here.
    local t, fo = false, false
    if allowed then t = Read("target") end
    if t == true and Hidden(memo.target) then t = false end
    if allowed and settings.trFocus then fo = Read("focus") end
    if fo == true and Hidden(memo.focus) then fo = false end

    if t == true then
        frame.text:SetText(memo.target.text)
        Colour(frame.text, memo.target.zone)
        frame.badge:SetText(settings.trBadge and OxedHub.T(BADGES[memo.target.zone]) or "")
        Colour(frame.badge, memo.target.zone)
    elseif t == false then
        if unlocked then
            frame.text:SetText(OxedHub.T("Target Range"))
            frame.text:SetTextColor(1, 0.82, 0, 1)
            frame.badge:SetText(OxedHub.T("Drag to move"))
            frame.badge:SetTextColor(0.8, 0.8, 0.8, 1)
        else
            frame.text:SetText("")
            frame.badge:SetText("")
        end
    end
    if fo == true then
        frame.focus:SetText(OxedHub.T("Focus") .. ": " .. memo.focus.text)
        Colour(frame.focus, memo.focus.zone)
    elseif fo == false then
        frame.focus:SetText("")
    end
    local text = frame.text:GetText()
    local focusText = frame.focus:GetText()
    Layout(unlocked and t == false)
    frame:SetShown(unlocked or (text and text ~= "") or (focusText and focusText ~= ""))

    -- Beside the mouse pointer.
    if settings.trMouseover then
        local mo = false
        if allowed then mo = Read("mouseover") end
        if mo == true and Hidden(memo.mouseover) then mo = false end
        if mo == true then
            cursorFrame.text:SetText(memo.mouseover.text)
            Colour(cursorFrame.text, memo.mouseover.zone)
            cursorFrame:Show()
        elseif mo == false then
            cursorFrame:Hide()
        end
    else
        cursorFrame:Hide()
    end
end

local function OnUpdate(_, dt)
    elapsed = elapsed + dt
    if elapsed < TICK then return end
    elapsed = 0
    local ok, err = pcall(Tick)
    if not ok and not Range.warned then
        Range.warned = true
        geterrorhandler()(err)
    end
end

events:SetScript("OnEvent", function(_, event)
    if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
            or event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_SPECIALIZATION_CHANGED" then
        RebuildSoon()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if itemsMissing then RebuildSoon() end
    else
        elapsed = TICK   -- target, focus or combat changed: check on the next frame
    end
end)

local EVENTS = { "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_SPECIALIZATION_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

local function Enable()
    CreateFrames()
    if not enabled then
        enabled = true
        pcall(Build)
        -- An event this client does not have is an error: ask for each alone.
        for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
        elapsed = TICK
        ticker:SetScript("OnUpdate", OnUpdate)
    end
    ApplyLook()
end

local function Disable()
    if not enabled then return end
    enabled = false
    events:UnregisterAllEvents()
    ticker:SetScript("OnUpdate", nil)
    if frame then frame:Hide() end
    if cursorFrame then cursorFrame:Hide() end
end

function Range:Apply()
    if running and settings and settings.targetRange then Enable() else Disable() end
end

function Range:Start(config)
    settings = config
    running = true
    self:Apply()
end

function Range:Stop()
    running = false
    Disable()
end

-- ── Options ─────────────────────────────────────────────────────────────────
-- The Target Range tab of Quality of Life's window.

local STYLE_CHOICES = {
    { value = "range", text = "Between two steps (8-10 yd)" },
    { value = "max",   text = "The step it is within (10 yd)" },
    { value = "mid",   text = "Middle of the step (9 yd)" },
}

local OUTLINE_CHOICES = {
    { value = "outline", text = "Outline" },
    { value = "thick",   text = "Thick outline" },
    { value = "none",    text = "No outline" },
}

function Range:Build(left, right, config)
    settings = settings or config
    EnsureColours()
    local function Changed() Range:Apply() end

    left:Heading("Target Range")
    left:AddCheckbox(settings, "targetRange", "Show how far away your target is",
        "A number you place on the screen, coloured by what you can do from there: blue in melee, green within reach of your spells, grey past them.", Changed)
    left:AddChoice(settings, "trStyle", "Number", STYLE_CHOICES, Changed)
    left:AddCheckbox(settings, "trShowUnit", "Show the unit after the number", nil, Changed)
    left:AddCheckbox(settings, "trBadge", "Zone name under the number", nil, Changed)
    left:AddSlider(settings, "trFontSize", "Number size", 10, 60, 1, "%s: %d", Changed)
    left:AddSlider(settings, "trBadgeSize", "Zone name size", 6, 30, 1, "%s: %d", Changed)
    left:AddChoice(settings, "trOutline", "Text edge", OUTLINE_CHOICES, Changed)
    left:AddSlider(settings, "trBgAlpha", "Background", 0, 100, 5, "%s: %d%%", Changed)
    left:AddSlider(settings, "trOpacity", "Opacity", 10, 100, 5, "%s: %d%%", Changed)
    left:AddSlider(settings, "trScale", "Size", 50, 200, 10, "%s: %d%%", Changed)
    left:AddCheckbox(settings, "trLocked", "Lock in place",
        "While unlocked the number stays on screen with no target, and you can drag it.", Changed)

    right:Heading("When")
    right:AddCheckbox(settings, "trCombatOnly", "Only in combat", nil, Changed)
    right:AddCheckbox(settings, "trFriendly", "Friendly targets too",
        "Green while one of your heals or buffs reaches them.", Changed)
    right:AddCheckbox(settings, "trHideFar", "Hide while out of range", nil, Changed)
    right:Heading("More")
    if FocusFrame then
        right:AddCheckbox(settings, "trFocus", "Your focus under it", nil, Changed)
    end
    right:AddCheckbox(settings, "trMouseover", "Distance beside the mouse pointer",
        "For the unit under the mouse, in the world or on a unit frame.", Changed)
    right:AddSlider(settings, "trCursorSize", "Pointer number size", 8, 40, 1, "%s: %d", Changed)
    right:Heading("Colours")
    right:AddColour(settings.trColours, "melee", "Melee", Changed)
    right:AddColour(settings.trColours, "near", "In range", Changed)
    right:AddCheckbox(settings, "trEdge", "Edge of range: its own colour",
        "The last 5 yards of your reach, so you see you are about to step out of it.", Changed)
    right:AddColour(settings.trColours, "edge", "Edge of range", Changed)
    right:AddColour(settings.trColours, "far", "Out of range", Changed)
    right:AddNote("The game tells addons only whether something is in range, not how far, so the number is a step between two ranges. In combat a friendly target can be asked only with your spells, so its steps are wider.")
end
