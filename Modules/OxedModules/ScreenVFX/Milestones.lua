-- ============================================================================
-- Oxed Screen VFX: milestones (part of the module in ScreenVFX.lua; loads
-- after Combo.lua and draws with Moments.lua's pieces)
--
--   * Back to life: a shaft of light, feathers drifting round it.
--   * A new rank with a faction, or a renown level: chevrons over green rays.
--   * A player killed: two strokes and red shards, more for kills in a row.
--   * Round numbers: gold, kills and mounts, each number once per character.
--   * Midnight on December 31, by the computer's clock: fireworks.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

local VFX = OxedHub.ScreenVFX
local M = VFX and VFX.Moments
if not (M and M.Bit) then return end

local Milestones = {}
VFX.Milestones = Milestones

local random, min = math.random, math.min

local GOLD  = { 1, 0.85, 0.3 }
local LIGHT = { 1, 0.93, 0.65 }
local GREEN = { 0.35, 1, 0.45 }
local RED   = { 1, 0.2, 0.16 }
local BLADE = { 1, 0.55, 0.45 }

local function Settings() return VFX.GetSettings() end
local function Secret(v) return issecretvalue and issecretvalue(v) or false end
local function Number(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end

-- ── A big line of text ──────────────────────────────────────────────────────

local banner
local function Banner(text, size)
    if not VFX.Of("moments", "Text") then return end
    local layer = VFX.Layer()
    if not banner then
        banner = CreateFrame("Frame", nil, layer)
        banner:SetSize(600, 70)
        banner:Hide()
        banner:SetFrameLevel(layer:GetFrameLevel() + 20)   -- over the rays and sparks
        -- A dark band behind the words, a golden line above and below them.
        local band = banner:CreateTexture(nil, "BACKGROUND")
        band:SetTexture(M.ART .. "band")
        band:SetVertexColor(0, 0, 0, 0.75)
        band:SetPoint("TOPLEFT", -40, 22)
        band:SetPoint("BOTTOMRIGHT", 40, -22)
        for _, side in ipairs({ "TOP", "BOTTOM" }) do
            local line = banner:CreateTexture(nil, "ARTWORK")
            line:SetTexture(M.ART .. "line")
            line:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
            line:SetSize(560, 10)
            line:SetPoint("CENTER", banner, side, 0, 0)
        end
        banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        banner.font = banner.text:GetFont()
        banner.text:SetPoint("CENTER")
        local g = banner:CreateAnimationGroup()
        local pop = g:CreateAnimation("Scale")
        pop:SetOrder(1)
        pop:SetDuration(0.25)
        M.SetGrow(pop, 0.3, 1)
        local fade = g:CreateAnimation("Alpha")
        fade:SetOrder(2)
        fade:SetStartDelay(2.6)
        fade:SetDuration(0.8)
        M.SetFade(fade, 1, 0)
        g:SetScript("OnFinished", function() banner:Hide() end)
        banner.group = g
    end
    size = size or 44
    if banner.font then banner.text:SetFont(banner.font, size, "OUTLINE") end
    banner:SetHeight(size + 30)
    banner.group:Stop()
    banner:ClearAllPoints()
    banner:SetPoint("CENTER", layer, "BOTTOMLEFT", layer:GetWidth() / 2, layer:GetHeight() * 0.68)
    banner.text:SetText(text)
    banner:Show()
    banner.group:Play()
end

-- ── What each looks like ────────────────────────────────────────────────────

-- Rays turning slowly behind something.
local function Rays(x, y, size, color, alpha, hold)
    M.Sprite({ art = "rays", color = color, w = size, x = x, y = y, alpha = alpha, spin = 40, fromX = 0.5,
        fadeIn = 0.25, hold = hold, fadeOut = 0.8 })
end

-- A shock wave; `h` makes it lie flat on the ground.
local function Wave(x, y, w, h, color, alpha, time)
    M.Sprite({ art = "wave", color = color, w = w, h = h, x = x, y = y, alpha = alpha, fromX = 0.12,
        fadeIn = 0.08, fadeOut = time })
end

local function ShowRevive()
    local x, y = VFX.Origin()
    local feet = y - 70
    -- The shaft of light, standing on the ground: a wide soft one and its core.
    local tall = VFX.Layer():GetHeight() - feet + 60
    M.Sprite({ art = "beam", color = GOLD, w = 420, h = tall, x = x, y = feet + tall / 2 - 12, alpha = 0.6,
        fromX = 0.15, fromY = 1, fadeIn = 0.25, hold = 1.0, fadeOut = 1.1 })
    M.Sprite({ art = "beam", color = LIGHT, w = 190, h = tall, x = x, y = feet + tall / 2 - 12, alpha = 0.85,
        fromX = 0.3, fromY = 1, fadeIn = 0.15, hold = 0.8, fadeOut = 0.9 })
    M.Sprite({ art = "glow", color = LIGHT, w = 380, h = 130, x = x, y = feet, alpha = 0.8,
        fromX = 0.4, fadeIn = 0.15, hold = 1.0, fadeOut = 1.0 })
    Rays(x, y, 520, GOLD, 0.35, 0.9)
    for i = 0, 2 do
        C_Timer.After(i * 0.35, function() Wave(x, feet, 440, 118, i == 1 and LIGHT or GOLD, 0.85, 0.9) end)
    end
    -- Motes going up in the light.
    for i = 1, M.Scaled(18) do
        C_Timer.After(random() * 1.4, function()
            M.Bit({
                texture = "Interface\\Cooldown\\star4", add = true, color = LIGHT, w = 8 + random() * 10,
                x = x + (random() - 0.5) * 150, y = feet + random() * 60,
                dx = (random() - 0.5) * 20, dy = 120 + random() * 120, t1 = 0.9, smooth1 = "NONE",
                dy2 = 90, t2 = 0.6, smooth2 = "NONE",
            })
        end)
    end
    for i = 1, M.Scaled(14) do
        C_Timer.After(0.15 + random() * 1.1, function()
            local sway = (random() < 0.5 and -1 or 1) * (25 + random() * 50)
            M.Bit({
                texture = M.ART .. "feather", color = { 1, 0.98, 0.92 }, w = 30 + random() * 26,
                angle = (random() - 0.5) * 3, swing = (random() < 0.5 and -1 or 1) * (25 + random() * 25),
                x = x + (random() - 0.5) * 340, y = y + 110 + random() * 190,
                dx = sway, dy = -110 - random() * 60, t1 = 1.6 + random() * 0.6, smooth1 = "NONE",
                dx2 = -sway * 0.7, dy2 = -80, t2 = 1.1, smooth2 = "NONE",
            })
        end)
    end
end

local function ShowRank(text)
    local x, y = VFX.Origin()
    y = y + 110
    M.Sprite({ art = "glow", color = GREEN, w = 420, x = x, y = y, alpha = 0.55, fromX = 0.4, hold = 0.9, fadeOut = 0.8 })
    Rays(x, y, 480, GREEN, 0.6, 1.1)
    Wave(x, y, 420, 420, GREEN, 0.9, 0.8)
    -- Three chevrons, one above the other, the last of them gold.
    for i = 0, 2 do
        C_Timer.After(0.12 + i * 0.16, function()
            local last = i == 2
            local cy = y - 58 + i * 50
            M.Sprite({ art = "chevron", solid = true, color = last and GOLD or GREEN, w = 126 - i * 12, x = x, y = cy,
                fromX = 0.7, fadeIn = 0.1, hold = 1.3 - i * 0.16, fadeOut = 0.5 })
            if last then
                Wave(x, y, 560, 560, GOLD, 0.6, 0.8)
                M.Ring(x, cy, M.Scaled(20), 200, GOLD)
            end
        end)
    end
    M.Ring(x, y, M.Scaled(18), 200, GREEN)
    VFX.GainBurst("rep", nil, 0.2)
    if text then VFX.ShowText("|cff5cf06e" .. text .. "|r", "moments") end
end

local function ShowPlayerKill(streak)
    local x, y = VFX.Origin()
    y = y + 90
    local size = min(480, 300 + streak * 30)
    -- Two strokes crossing, and the shards fly on the second.
    M.Sprite({ art = "slash", color = BLADE, w = size, x = x, y = y, fromX = 0.75, fadeIn = 0.05, hold = 0.18, fadeOut = 0.4 })
    C_Timer.After(0.13, function()
        M.Sprite({ art = "slash", color = BLADE, w = size, x = x, y = y, angle = math.pi / 2,
            fromX = 0.75, fadeIn = 0.05, hold = 0.12, fadeOut = 0.4 })
        M.Sprite({ art = "glow", color = RED, w = size * 1.15, x = x, y = y, alpha = 0.7, fromX = 0.4, fadeIn = 0.05, fadeOut = 0.7 })
        Wave(x, y, size * 1.1, size * 1.1, RED, 0.7, 0.6)
        local count = min(46, M.Scaled(9 + streak * 5))
        for i = 1, count do
            local t = (i + random() * 0.7) * 2 * math.pi / count
            local far = (0.35 + random() * 0.4) * size
            M.Bit({
                texture = M.ART .. "shard", color = RED, w = 18 + random() * 22, angle = random() * 6.3,
                swing = (random() - 0.5) * 240,
                x = x, y = y,
                dx = math.cos(t) * far, dy = math.sin(t) * far, t1 = 0.35 + random() * 0.15,
                dx2 = math.cos(t) * far * 0.25, dy2 = -110 - random() * 60, t2 = 0.6 + random() * 0.3,
            })
        end
    end)
    if streak > 1 then VFX.ShowText("|cffff3a30x" .. streak .. "|r", "moments") end
end

local function ShowRound(text)
    local layer = VFX.Layer()
    local x, y = layer:GetWidth() / 2, layer:GetHeight() * 0.68
    Rays(x, y, 620, GOLD, 0.6, 2.2)
    Wave(x, y, 560, 560, GOLD, 0.7, 0.8)
    M.Ring(x, y, M.Scaled(26), 240, GOLD)
    M.Fireworks(4, M.Scaled(14))
    Banner(text)
end

local function ShowNewYear(year)
    local layer = VFX.Layer()
    local x, y = layer:GetWidth() / 2, layer:GetHeight() * 0.68
    Rays(x, y, 760, GOLD, 0.6, 2.4)
    Wave(x, y, 700, 700, GOLD, 0.7, 0.9)
    Banner("|cffffd633" .. year .. "|r", 74)
    M.Fireworks(26, M.Scaled(16))
end

-- ── Numbers kept per character ──────────────────────────────────────────────
-- In a table, which the sharing of settings leaves out, and made here rather
-- than in the module's defaults, where every character would get the same one.

local function Marks()
    local s = Settings()
    local guid = UnitGUID and UnitGUID("player")
    if not s or Secret(guid) or type(guid) ~= "string" then return nil end
    if type(s.marks) ~= "table" then s.marks = {} end
    s.marks[guid] = s.marks[guid] or {}
    return s.marks[guid]
end

-- The highest of `steps` that lies above `before` and not above `now`.
local function Passed(steps, before, now)
    for i = #steps, 1, -1 do
        if steps[i] > before and steps[i] <= now then return steps[i] end
    end
end

local GOLD_STEPS = { 100, 500, 1000, 5000, 10000, 50000, 100000, 250000, 500000, 1000000, 2500000, 5000000, 9000000 }

-- The bags' copper (from ScreenVFX.lua). Counted from the most this character
-- has had, so spending and earning the same gold again is no milestone.
function Milestones:OnMoney(copper)
    local marks = Marks()
    if not marks then return end
    local gold = math.floor(copper / 10000)
    local before = marks.gold
    if before and gold <= before then return end
    marks.gold = gold
    local s = Settings()
    local step = before and s.enabled and s.round and Passed(GOLD_STEPS, before, gold)
    if step then
        ShowRound("|cffffffff" .. (GetCoinTextureString and GetCoinTextureString(step * 10000) or Number(step)) .. "|r")
    end
end

-- Kills (from Combo.lua), counted since the module was first switched on:
-- 100, 500 and every thousand.
function Milestones:OnKills(count)
    local marks = Marks()
    if not marks then return end
    local before = marks.kills or 0
    local now = before + count
    marks.kills = now
    local step = Passed({ 100, 500 }, before, now)
    local thousands = math.floor(now / 1000) * 1000
    if thousands > before then step = thousands end
    if step and Settings().round then ShowRound(L["%s kills"]:format(Number(step))) end
end

local function CountMounts()
    local C = C_MountJournal
    if not (C and C.GetMountIDs and C.GetMountInfoByID) then return nil end
    local ok, ids = pcall(C.GetMountIDs)
    if not ok or type(ids) ~= "table" then return nil end
    local count = 0
    for _, id in ipairs(ids) do
        local fine, _, _, _, _, _, _, _, _, _, _, have = pcall(C.GetMountInfoByID, id)
        if fine and not Secret(have) and have then count = count + 1 end
    end
    return count
end

local function OnMount()
    -- After the new mount's own fireworks.
    C_Timer.After(3, function()
        local count = CountMounts()
        if count and (count == 10 or count == 25 or (count > 0 and count % 50 == 0)) then
            ShowRound(L["%s mounts"]:format(Number(count)))
        end
    end)
end

-- ── Reputation ranks ────────────────────────────────────────────────────────

local ranks = {}

-- One faction by its place in the list: id, name, rank.
local function Faction(index)
    if C_Reputation and C_Reputation.GetFactionDataByIndex then
        local d = C_Reputation.GetFactionDataByIndex(index)
        if type(d) == "table" then return d.factionID, d.name, d.reaction end
    elseif GetFactionInfo then
        local name, _, rank = GetFactionInfo(index)
        return (select(14, GetFactionInfo(index))), name, rank
    end
end

local function ReadRanks(show)
    local howMany = (C_Reputation and C_Reputation.GetNumFactions) or GetNumFactions
    if not howMany then return end
    local ok, count = pcall(howMany)
    count = ok and VFX.Plain(count) or 0
    for i = 1, count do
        local fine, id, name, rank = pcall(Faction, i)
        id, rank = VFX.Plain(id), VFX.Plain(rank)
        if fine and id and id > 0 and rank then
            local before = ranks[id]
            ranks[id] = rank
            if show and before and rank > before and not Secret(name) and type(name) == "string" then
                local label = _G["FACTION_STANDING_LABEL" .. rank]
                ShowRank(type(label) == "string" and (name .. ", " .. label) or name)
            end
        end
    end
end

-- The list changes many times in a moment; read it once, a little later.
local ranksWaiting = false
local function RanksChanged()
    if ranksWaiting then return end
    ranksWaiting = true
    C_Timer.After(1.5, function()
        ranksWaiting = false
        local s = Settings()
        ReadRanks(s and s.enabled and s.repRank)
    end)
end

local function OnRenown(id, now, before)
    now, before = VFX.Plain(now), VFX.Plain(before)
    if not (now and before and now > before) then return end
    local C, name = C_MajorFactions, nil
    if C and C.GetMajorFactionData and VFX.Plain(id) then
        local ok, d = pcall(C.GetMajorFactionData, id)
        if ok and type(d) == "table" and not Secret(d.name) then name = d.name end
    end
    ShowRank(type(name) == "string" and (name .. " " .. now) or tostring(now))
end

-- ── Killing players ─────────────────────────────────────────────────────────

local STREAK_TIME = 60
local streak, lastKill, honorKills = 0, 0, nil

local function AddKill()
    local now = GetTime()
    if now - lastKill > STREAK_TIME then streak = 0 end
    streak, lastKill = streak + 1, now
    ShowPlayerKill(streak)
end

-- The running total of honorable kills, from their achievement.
local function HonorKills()
    local ok, count = pcall(function()
        return (select(9, GetAchievementCriteriaInfoByID(1487, 0)))
    end)
    return ok and not Secret(count) and tonumber(count) or nil
end

local function InPvP()
    local ok, _, kind = pcall(IsInInstance)
    if not ok or Secret(kind) then return false end
    return kind == "pvp" or kind == "arena"
end

local function OnPartyKill(attacker, target)
    if Secret(attacker) or Secret(target) then
        -- Battlegrounds and arenas hide who killed whom: there, a rise in our
        -- honorable kills tells that we had a hand in it.
        if not InPvP() then return end
        C_Timer.After(0.5, function()
            local now = HonorKills()
            if now and honorKills and now > honorKills then AddKill() end
            honorKills = now or honorKills
        end)
        return
    end
    if type(target) ~= "string" or target:sub(1, 7) ~= "Player-" then return end
    local me = UnitGUID("player")
    if not Secret(me) and attacker == me then AddKill() end
end

-- ── Back to life ────────────────────────────────────────────────────────────

local dead, lastRevive = false, 0

local function OnAlive()
    -- Also sent when the spirit is released: still a ghost then.
    C_Timer.After(0.3, function()
        if not dead then return end
        local ok, gone = pcall(UnitIsDeadOrGhost, "player")
        if not ok or Secret(gone) or gone then return end
        dead = false
        local s = Settings()
        if s and s.enabled and s.revive and GetTime() - lastRevive > 3 then
            lastRevive = GetTime()
            ShowRevive()
        end
    end)
end

-- ── New Year ────────────────────────────────────────────────────────────────

local yearSerial = 0
local function WatchNewYear()
    yearSerial = yearSerial + 1
    local mine = yearSerial
    local now = date and date("*t")
    if not (now and now.month == 12 and now.day == 31) then return end
    local left = 86400 - (now.hour * 3600 + now.min * 60 + now.sec)
    C_Timer.After(left, function()
        local s = Settings()
        if mine == yearSerial and s and s.enabled and s.newYear then ShowNewYear(now.year + 1) end
    end)
end

-- ── Watching ────────────────────────────────────────────────────────────────

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a1, a2, a3)
    local s = Settings()
    if not (s and s.enabled) then return end
    if event == "PLAYER_DEAD" then
        dead = true
        streak = 0
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        OnAlive()
    elseif event == "PARTY_KILL" then
        if s.pvpKill then OnPartyKill(a1, a2) end
    elseif event == "UPDATE_FACTION" then
        RanksChanged()
    elseif event == "MAJOR_FACTION_RENOWN_LEVEL_CHANGED" then
        if s.repRank then OnRenown(a1, a2, a3) end
    elseif event == "NEW_MOUNT_ADDED" then
        if s.round then OnMount() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        honorKills = HonorKills() or honorKills
        WatchNewYear()   -- a day may have passed since the last one
    end
end)

function Milestones:Start()
    for _, event in ipairs({
        "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PARTY_KILL", "UPDATE_FACTION",
        "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "NEW_MOUNT_ADDED", "PLAYER_ENTERING_WORLD",
    }) do
        pcall(events.RegisterEvent, events, event)   -- not every client has them all
    end
    ReadRanks(false)
    honorKills = HonorKills()
    WatchNewYear()
end

function Milestones:Stop()
    events:UnregisterAllEvents()
    yearSerial = yearSerial + 1
    dead, streak = false, 0
end

-- /oxvfx <name> and the options' buttons. True when the name is one of ours.
local TESTS = {
    revive  = ShowRevive,
    rank    = function() ShowRank(FACTION_STANDING_LABEL8) end,
    pvp     = function() ShowPlayerKill(random(1, 6)) end,
    round   = function() ShowRound(L["%s kills"]:format(Number(1000))) end,
    newyear = function()
        local now = date and date("*t")
        ShowNewYear((now and now.year or 2026) + 1)
    end,
}

function Milestones:Test(what)
    local run = TESTS[what]
    if not run then return false end
    VFX.Layer()
    run()
    return true
end
