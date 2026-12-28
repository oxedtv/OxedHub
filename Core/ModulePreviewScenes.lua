local addonName, OxedHub = ...

-- ── Module preview scenes ──────────────────────────────────────────────────
-- The small looping demo in the module preview (ModulePreview.lua): instead
-- of a mascot, a few seconds that show what the module actually does: junk
-- turning into gold, spam struck out of chat, a boss bar running down.
--
-- A scene is a table with a kind and that kind's data. The kinds are below
-- (flow, bars, alert, chat, list, popup, nameplate, window, track, cursor);
-- SCENES at the bottom holds one per module id. A module may also pass its
-- own as preview = { scene = { kind = ..., ... } } in ModuleAPI:Register.
--
-- Every text in a scene is plain English and goes through OxedHub.T, like a
-- module's desc. Names of players, NPCs and items are made up.
-- Icons are given by name ("INV_Misc_Coin_01", looked up in Interface\Icons),
-- by full path, or as "$mod" (the module's own icon) / "$faction" (the
-- player's Horde or Alliance banner).

local ModuleAPI = OxedHub.ModuleAPI
if not ModuleAPI then return end

local PERIOD = 4.6   -- seconds per loop
local sin, floor, ceil, min, pi = math.sin, math.floor, math.ceil, math.min, math.pi

local Kinds = {}

local function T(text)
    if type(text) == "string" and OxedHub.T then return OxedHub.T(text) end
    return text
end

local function clamp(x)
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
end

-- 0 before a, 1 after b, a straight line between.
local function ramp(t, a, b) return clamp((t - a) / (b - a)) end
local function ease(p) return p * p * (3 - 2 * p) end
-- Everything fades out at the end of the loop, before it starts again.
local function fadeOut(t) return 1 - ramp(t, PERIOD - 0.5, PERIOD - 0.1) end
-- 0..1 into a size factor that overshoots a little before settling.
local function pop(p)
    if p <= 0 then return 0.01 end
    if p >= 1 then return 1 end
    return sin(p * pi * 0.5) * (1 + 0.25 * sin(p * pi))
end

local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }

-- ── Icons ──────────────────────────────────────────────────────────────────
local function PlayerIsHorde()
    local ok, faction = pcall(UnitFactionGroup, "player")
    if not ok or type(faction) ~= "string" then return false end
    if issecretvalue and issecretvalue(faction) then return false end
    return faction == "Horde"
end

local function IconPath(name, mod)
    if name == "$mod" then
        return mod and mod.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
    end
    if name == "$faction" then
        return PlayerIsHorde() and "Interface\\Icons\\INV_BannerPVP_01"
            or "Interface\\Icons\\INV_BannerPVP_02"
    end
    if type(name) ~= "string" then return nil end
    if name:find("\\", 1, true) then return name end
    return "Interface\\Icons\\" .. name
end

local function IsSpellIcon(path)
    return type(path) == "string" and path:lower():find("interface\\icons\\", 1, true) ~= nil
end

local function SetTex(tex, path)
    tex:SetTexture(path)
    if IsSpellIcon(path) then
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        tex:SetTexCoord(0, 1, 0, 1)
    end
end

-- ── Widget pools, kept on the stage and reused by every scene ──────────────
local function Pool(S, key)
    local p = S[key]
    if not p then p = {}; S[key] = p end
    return p
end

-- A frame above everything else on the stage, for cursors and sparks.
local function Top(S)
    if not S._top then
        S._top = CreateFrame("Frame", nil, S)
        S._top:SetAllPoints(S)
    end
    S._top:SetFrameLevel(S:GetFrameLevel() + 8)
    S._top:Show()
    return S._top
end

local function Icon(S, i)
    local p = Pool(S, "_icons")
    local b = p[i]
    if not b then
        b = CreateFrame("Frame", nil, S)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.glow = b:CreateTexture(nil, "OVERLAY")
        b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        b.glow:SetBlendMode("ADD")
        b.glow:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, -1)
        p[i] = b
    end
    b:SetFrameLevel(S:GetFrameLevel() + 4)
    b:ClearAllPoints()
    b:SetAlpha(1)
    b.count:SetText("")
    b.glowOn = false
    b.glow:Hide()
    b.tex:SetDesaturated(false)
    b:Show()
    return b
end

local function IconSize(b, s)
    b:SetSize(s, s)
    b.glow:SetSize(s * 1.9, s * 1.9)
end

-- entry: an icon name, or { icon, count = "x20", glow = true, grey = true }
local function SetIcon(b, entry, mod)
    local e = type(entry) == "table" and entry or { entry }
    local path = IconPath(e[1] or e.icon, mod) or "Interface\\Icons\\INV_Misc_QuestionMark"
    SetTex(b.tex, path)
    b.tex:SetDesaturated(e.grey and true or false)
    b.count:SetText(e.count and T(e.count) or "")
    b.glowOn = e.glow and true or false
    b.glow:SetVertexColor(1, 0.85, 0.3)
    b.glow:Hide()
    IconSize(b, 32)
end

local function Glow(b, t)
    if b.glowOn then
        b.glow:Show()
        b.glow:SetAlpha(0.45 + 0.4 * sin(t * 4))
    else
        b.glow:Hide()
    end
end

local function Text(S, i, font, colour, parent)
    local p = Pool(S, "_texts")
    local fs = p[i]
    if not fs then
        fs = S:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        p[i] = fs
    end
    fs:SetParent(parent or S)
    fs:SetDrawLayer("OVERLAY")
    fs:SetFontObject(font or "GameFontHighlightSmall")
    local c = colour or WHITE
    fs:SetTextColor(c[1], c[2], c[3])
    fs:ClearAllPoints()
    fs:SetWidth(0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(true)
    fs:SetText("")
    fs:SetAlpha(1)
    fs:Show()
    return fs
end

local function Tex(S, i, parent)
    local p = Pool(S, "_texs")
    local tx = p[i]
    if not tx then
        tx = S:CreateTexture(nil, "OVERLAY")
        p[i] = tx
    end
    tx:SetParent(parent or S)
    tx:SetDrawLayer("OVERLAY")
    tx:ClearAllPoints()
    tx:SetTexCoord(0, 1, 0, 1)
    tx:SetVertexColor(1, 1, 1, 1)
    tx:SetBlendMode("BLEND")
    tx:SetDesaturated(false)
    tx:SetAlpha(1)
    tx:Show()
    return tx
end

local function Bar(S, i)
    local p = Pool(S, "_bars")
    local b = p[i]
    if not b then
        b = CreateFrame("StatusBar", nil, S)
        b:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        b.bg:SetColorTexture(0, 0, 0, 0.6)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("RIGHT", b, "LEFT", -3, 0)
        b.left = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.left:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.left:SetWordWrap(false)
        b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.right:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.marks = {}
        p[i] = b
    end
    b:SetFrameLevel(S:GetFrameLevel() + 3)
    b:ClearAllPoints()
    b:SetAlpha(1)
    b.left:SetText("")
    b.left:SetTextColor(1, 1, 1)
    b.right:SetText("")
    b.icon:Hide()
    for _, m in ipairs(b.marks) do m:Hide() end
    b:Show()
    return b
end

local function Box(S, i)
    local p = Pool(S, "_boxes")
    local b = p[i]
    if not b then
        b = CreateFrame("Frame", nil, S, "BackdropTemplate")
        b:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets   = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        p[i] = b
    end
    b:SetFrameLevel(S:GetFrameLevel() + 1 + i)
    b:ClearAllPoints()
    b:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
    b:SetBackdropBorderColor(0.7, 0.6, 0.4, 1)
    b:SetAlpha(1)
    b:Show()
    return b
end

local function Clear(S)
    for _, key in ipairs({ "_icons", "_texts", "_texs", "_bars", "_boxes", "_vfx" }) do
        for _, w in pairs(S[key] or {}) do w:Hide() end
    end
end

local function Cursor(S, i)
    local c = Tex(S, i, Top(S))
    c:SetTexture("Interface\\CURSOR\\Point")
    c:SetSize(22, 22)
    return c
end

-- ── flow: things on the left turn into things on the right ─────────────────
-- from / to = up to 3 icons each, fromText / toText under them,
-- consume = true dims the left side once the right one appears.
Kinds.flow = {
    setup = function(S, spec, mod, st)
        st.from, st.to = {}, {}
        local n = 0
        local function Group(list, cx, into)
            local count = min(#list, 3)
            for k = 1, count do
                n = n + 1
                local b = Icon(S, n)
                SetIcon(b, list[k], mod)
                b:SetPoint("CENTER", S, "CENTER", cx + (k - (count + 1) / 2) * 38, 12)
                into[#into + 1] = b
            end
        end
        Group(spec.from or {}, -70, st.from)
        Group(spec.to or {}, 70, st.to)
        st.arrow = Tex(S, 1, Top(S))
        st.arrow:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
        st.arrow:SetSize(30, 30)
        st.arrow:SetPoint("CENTER", S, "CENTER", 0, 12)
        st.fromText = Text(S, 1, "GameFontHighlightSmall")
        st.fromText:SetWidth(118)
        st.fromText:SetPoint("TOP", S, "CENTER", -70, -12)
        st.fromText:SetText(T(spec.fromText or ""))
        st.toText = Text(S, 2, "GameFontNormalSmall", GOLD)
        st.toText:SetWidth(118)
        st.toText:SetPoint("TOP", S, "CENTER", 70, -12)
        st.toText:SetText(T(spec.toText or ""))
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        local dim = spec.consume and (1 - 0.6 * ramp(t, 1.7, 2.1)) or 1
        for k, b in ipairs(st.from) do
            local p = ramp(t, 0.1 + 0.15 * k, 0.45 + 0.15 * k)
            IconSize(b, 32 * pop(p))
            b:SetAlpha(min(1, p * 2) * out * dim)
            Glow(b, t)
        end
        st.fromText:SetAlpha(ramp(t, 0.5, 0.8) * out * dim)
        st.arrow:SetAlpha(ramp(t, 0.9, 1.2) * out)
        st.arrow:SetPoint("CENTER", S, "CENTER", 4 * sin(t * 6), 12)
        for k, b in ipairs(st.to) do
            local p = ramp(t, 1.4 + 0.15 * k, 1.75 + 0.15 * k)
            IconSize(b, 34 * pop(p))
            b:SetAlpha(min(1, p * 2) * out)
            Glow(b, t)
        end
        st.toText:SetAlpha(ramp(t, 1.9, 2.2) * out)
    end,
}

-- ── bars: status bars moving from one value to another ─────────────────────
-- bars = { { icon, label, from, to, max, fmt, color = {r,g,b}, redLow, marks = {0.65}, delay } }
-- fmt: "timer" (8.4), "clock" (1:05), "percent" (42%), "value" (1800).
-- done = text that pops up once the bars have run.
local function BarText(e, v)
    local fmt = e.fmt
    if fmt == "timer" then return ("%.1f"):format(v) end
    if fmt == "clock" then return ("%d:%02d"):format(floor(v / 60), floor(v % 60)) end
    if fmt == "percent" then return ("%d%%"):format(floor(v / (e.max or 100) * 100 + 0.5)) end
    if fmt == "value" then return tostring(floor(v + 0.5)) end
    return ""
end

Kinds.bars = {
    setup = function(S, spec, mod, st)
        st.bars = {}
        local list = spec.bars or {}
        local count = min(#list, 3)
        local y0 = (count - 1) * 13 + 14
        for k = 1, count do
            local e = list[k]
            local b = Bar(S, k)
            b:SetSize(196, 16)
            b:SetPoint("CENTER", S, "CENTER", 10, y0 - (k - 1) * 26)
            b:SetMinMaxValues(0, e.max or 100)
            b:SetValue(e.from or 0)
            local c = e.color or { 0.9, 0.5, 0.1 }
            b:SetStatusBarColor(c[1], c[2], c[3])
            if e.icon then
                SetTex(b.icon, IconPath(e.icon, mod))
                b.icon:SetSize(16, 16)
                b.icon:Show()
            end
            b.left:SetText(T(e.label or ""))
            for j, m in ipairs(e.marks or {}) do
                local mk = b.marks[j]
                if not mk then
                    mk = b:CreateTexture(nil, "OVERLAY")
                    b.marks[j] = mk
                end
                mk:SetColorTexture(1, 1, 1, 0.85)
                mk:SetSize(2, 16)
                mk:ClearAllPoints()
                mk:SetPoint("CENTER", b, "LEFT", m * 196, 0)
                mk:Show()
            end
            st.bars[k] = b
        end
        if spec.done then
            st.done = Text(S, 1, "GameFontNormal", GOLD)
            st.done:SetPoint("BOTTOM", S, "BOTTOM", 0, 8)
            st.done:SetText(T(spec.done))
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        for k, b in ipairs(st.bars) do
            local e = spec.bars[k]
            local p = ramp(t, 0.4 + (e.delay or 0), 3.4)
            local from, to = e.from or 0, e.to or 0
            local v = from + (to - from) * p
            b:SetValue(v)
            b.right:SetText(BarText(e, v))
            if e.redLow then
                local r = clamp(v / (e.max or 100))
                b:SetStatusBarColor(min(1, 2 * (1 - r)), min(1, 2 * r), 0)
            end
            b:SetAlpha(ramp(t, 0.1 * k, 0.1 * k + 0.3) * out)
        end
        if st.done then st.done:SetAlpha(ramp(t, 3.4, 3.6) * out) end
    end,
}

-- ── alert: a big icon and text in the middle, as the module shows it ───────
-- icon, text, sub, countdown = 3 (text counts down, then final), color
Kinds.alert = {
    setup = function(S, spec, mod, st)
        st.icon = Icon(S, 1)
        SetIcon(st.icon, spec.icon, mod)
        st.icon.glowOn = spec.glow ~= false
        st.icon:SetPoint("CENTER", S, "CENTER", 0, 22)
        st.burst = Tex(S, 1, Top(S))
        st.burst:SetTexture("Interface\\Cooldown\\star4")
        st.burst:SetBlendMode("ADD")
        local c = spec.color or GOLD
        st.burst:SetVertexColor(c[1], c[2], c[3])
        st.burst:SetPoint("CENTER", S, "CENTER", 0, 22)
        st.text = Text(S, 1, "GameFontNormalLarge", GOLD)
        st.text:SetWidth(240)
        st.text:SetPoint("CENTER", S, "CENTER", 0, -20)
        st.sub = Text(S, 2, "GameFontHighlightSmall")
        st.sub:SetWidth(240)
        st.sub:SetPoint("CENTER", S, "CENTER", 0, -40)
        st.sub:SetText(T(spec.sub or ""))
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        local p = ramp(t, 0.3, 0.7)
        IconSize(st.icon, 48 * pop(p))
        st.icon:SetAlpha(min(1, p * 2) * out)
        Glow(st.icon, t)
        local q = ramp(t, 0.45, 1.1)
        st.burst:SetSize(48 + 90 * q, 48 + 90 * q)
        st.burst:SetAlpha((q > 0 and q < 1) and (1 - q) * 0.9 or 0)
        local base = T(spec.text or "")
        if spec.countdown then
            local n = spec.countdown - floor(math.max(0, t - 0.8) / 0.9)
            if n >= 1 then
                st.text:SetText(base ~= "" and (base .. " " .. n) or tostring(n))
            else
                st.text:SetText(T(spec.final or spec.text or ""))
            end
        else
            st.text:SetText(base)
        end
        st.text:SetAlpha(ramp(t, 0.7, 1.0) * out)
        st.sub:SetAlpha(ramp(t, 1.2, 1.5) * out)
    end,
}

-- ── chat: lines arriving in a chat window; hide = true strikes one out ─────
-- lines = { { ch = "Trade", who = "Name", text = "...", hide = true } }
-- ch "System" and "Emote" are written the way the game writes them.
local CHANNEL_COLOURS = {
    Trade = "ffffc0c0", General = "ffffc0c0", Say = "ffffffff", Party = "ffaaaaff",
    Guild = "ff40ff40", Whisper = "ffff80ff", Emote = "ffff8040", System = "ffffff00",
    Raid = "ffff7f00", Yell = "ffff4040",
}

local function ChatLine(line)
    local ch = line.ch or "Say"
    local col = CHANNEL_COLOURS[ch] or "ffffffff"
    local text = T(line.text or "")
    if ch == "System" then return "|c" .. col .. text .. "|r" end
    if ch == "Emote" then return "|c" .. col .. (line.who or "") .. " " .. text .. "|r" end
    local label = (ch == "Say" or ch == "Yell") and "" or ("[" .. T(ch) .. "] ")
    return "|c" .. col .. label .. "[" .. (line.who or "") .. "]: " .. text .. "|r"
end

Kinds.chat = {
    setup = function(S, spec, mod, st)
        st.box = Box(S, 1)
        st.box:SetPoint("TOPLEFT", S, "TOPLEFT", 6, -6)
        st.box:SetPoint("BOTTOMRIGHT", S, "BOTTOMRIGHT", -6, spec.caption and 24 or 6)
        st.box:SetBackdropColor(0, 0, 0, 0.55)
        st.box:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)
        st.lines = {}
        for k = 1, min(#(spec.lines or {}), 5) do
            local line = spec.lines[k]
            local fs = Text(S, k, "GameFontHighlightSmall", WHITE, st.box)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            fs:SetWidth(226)
            fs:SetPoint("TOPLEFT", st.box, "TOPLEFT", 8, -7 - (k - 1) * 17)
            fs:SetText(ChatLine(line))
            local strike, tag
            if line.hide then
                strike = Tex(S, k, st.box)
                strike:SetColorTexture(1, 0.2, 0.2, 0.9)
                strike:SetHeight(1.5)
                strike:SetPoint("LEFT", fs, "LEFT", 0, 0)
                tag = Text(S, 10 + k, "GameFontNormalSmall", { 1, 0.25, 0.25 }, st.box)
                tag:SetPoint("TOPRIGHT", st.box, "TOPRIGHT", -8, -7 - (k - 1) * 17)
                tag:SetText(T(line.tag or "hidden"))
            end
            st.lines[k] = { fs = fs, strike = strike, tag = tag, hide = line.hide }
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        st.box:SetAlpha(ramp(t, 0, 0.25) * out)
        for k, l in ipairs(st.lines) do
            local a = ramp(t, 0.1 + 0.5 * k, 0.3 + 0.5 * k)
            if l.hide then
                local h = ramp(t, 0.8 + 0.5 * k, 1.1 + 0.5 * k)
                l.fs:SetAlpha(a * (1 - 0.65 * h) * out)
                local w = (l.fs:GetStringWidth() or 100) * h
                l.strike:SetWidth(math.max(0.01, w))
                l.strike:SetAlpha(h > 0 and out or 0)
                l.tag:SetAlpha(h * out)
            else
                l.fs:SetAlpha(a * out)
            end
        end
    end,
}

-- ── list: rows sliding in, like the module's own window ────────────────────
-- title, rows = { { icon, text, value, color = {r,g,b} } }, hl = row to light up, boxed
Kinds.list = {
    setup = function(S, spec, mod, st)
        local parent = S
        if spec.boxed then
            st.box = Box(S, 1)
            st.box:SetPoint("TOPLEFT", S, "TOPLEFT", 16, -4)
            st.box:SetPoint("BOTTOMRIGHT", S, "BOTTOMRIGHT", -16, spec.caption and 24 or 4)
            parent = st.box
        end
        local top = -12
        if spec.title then
            st.title = Text(S, 19, "GameFontNormal", GOLD, parent)
            st.title:SetPoint("TOP", S, "TOP", 0, -10)
            st.title:SetText(T(spec.title))
            top = -32
        end
        st.rows = {}
        for k = 1, min(#(spec.rows or {}), 5) do
            local e = spec.rows[k]
            local icon = Icon(S, k)
            local hasIcon = e[1] ~= nil and e[1] ~= ""
            if hasIcon then SetIcon(icon, e[1], mod) end
            IconSize(icon, 16)
            icon.glowOn = false
            if not hasIcon then icon.tex:SetTexture(nil) end
            local y = top - (k - 1) * 20
            icon:SetPoint("TOPLEFT", S, "TOPLEFT", 30, y)
            local left = Text(S, 2 * k - 1, "GameFontHighlightSmall", WHITE, parent)
            left:SetJustifyH("LEFT")
            left:SetWordWrap(false)
            if hasIcon then
                left:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            else
                left:SetPoint("LEFT", icon, "LEFT", 0, 0)
            end
            left:SetText(T(e[2] or ""))
            local right = Text(S, 2 * k, "GameFontHighlightSmall", e.color or GOLD, parent)
            right:SetJustifyH("RIGHT")
            right:SetPoint("RIGHT", icon, "LEFT", 194, 0)
            right:SetText(T(e[3] or ""))
            st.rows[k] = { icon = icon, left = left, right = right, y = y, hasIcon = hasIcon }
        end
        if spec.hl and st.rows[spec.hl] then
            st.hl = Tex(S, 1, parent)
            st.hl:SetColorTexture(1, 0.82, 0, 0.35)
            st.hl:SetBlendMode("ADD")
            st.hl:SetSize(202, 18)
            st.hl:SetPoint("LEFT", st.rows[spec.hl].icon, "LEFT", -4, 0)
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        if st.box then st.box:SetAlpha(ramp(t, 0, 0.25) * out) end
        if st.title then st.title:SetAlpha(ramp(t, 0.05, 0.35) * out) end
        for k, r in ipairs(st.rows) do
            local p = ramp(t, 0.2 + 0.22 * k, 0.5 + 0.22 * k)
            r.icon:SetPoint("TOPLEFT", S, "TOPLEFT", 30 + 24 * (1 - ease(p)), r.y)
            local a = p * out
            r.icon:SetAlpha(r.hasIcon and a or 0)
            r.left:SetAlpha(a)
            r.right:SetAlpha(a)
        end
        if st.hl then
            st.hl:SetAlpha((0.6 + 0.4 * sin(t * 5)) * ramp(t, 2.3, 2.6) * out)
        end
    end,
}

-- ── popup: a game dialog, answered for the player ──────────────────────────
-- text, input (typed in), button, lock = seconds the button stays grey, result
Kinds.popup = {
    setup = function(S, spec, mod, st)
        local h = spec.input and 96 or 74
        st.h = h
        st.box = Box(S, 1)
        st.box:SetSize(214, h)
        st.box:SetPoint("CENTER", S, "CENTER", 0, 10)
        st.box:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
        st.text = Text(S, 1, "GameFontHighlightSmall", WHITE, st.box)
        st.text:SetWidth(196)
        st.text:SetPoint("TOP", st.box, "TOP", 0, -10)
        st.text:SetText(T(spec.text or ""))
        if spec.input then
            st.input = Box(S, 2)
            st.input:SetSize(150, 20)
            st.input:SetPoint("BOTTOM", st.box, "BOTTOM", 0, 34)
            st.input:SetBackdropColor(0, 0, 0, 1)
            st.input:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
            st.inText = Text(S, 2, "GameFontHighlightSmall", WHITE, st.input)
            st.inText:SetJustifyH("LEFT")
            st.inText:SetWordWrap(false)
            st.inText:SetPoint("LEFT", st.input, "LEFT", 7, 0)
        end
        if spec.button then
            st.btn = Box(S, 3)
            st.btn:SetSize(86, 20)
            st.btn:SetPoint("BOTTOM", st.box, "BOTTOM", 0, 9)
            st.btnText = Text(S, 3, "GameFontNormalSmall", GOLD, st.btn)
            st.btnText:SetPoint("CENTER", st.btn, "CENTER", 0, 0)
            st.cursor = Cursor(S, 1)
        end
        if spec.result then
            st.result = Text(S, 4, "GameFontNormal", GOLD)
            st.result:SetWidth(230)
            st.result:SetPoint("CENTER", S, "CENTER", 0, 10)
            st.result:SetText(T(spec.result))
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        local gone = spec.result and ramp(t, 2.7, 3.0) or 0
        local a = ramp(t, 0.1, 0.35) * (1 - gone) * out
        st.box:SetAlpha(a)
        if st.input then
            st.input:SetAlpha(a)
            local word = T(spec.input)
            local n = floor(#word * ramp(t, 0.7, 1.6))
            local caret = ((t * 2) % 1 < 0.5) and "_" or ""
            st.inText:SetText(word:sub(1, n) .. caret)
        end
        if st.btn then
            st.btn:SetAlpha(a)
            local label = T(spec.button)
            local lockEnd = 0.6 + (spec.lock or 0) * 0.45
            if spec.lock and t < lockEnd then
                st.btnText:SetText(label .. " (" .. ceil((lockEnd - t) / 0.45) .. ")")
                st.btnText:SetTextColor(0.5, 0.5, 0.5)
            else
                st.btnText:SetText(label)
                st.btnText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            end
            local pressed = t >= 2.25 and t < 2.45
            if pressed then
                st.btn:SetBackdropColor(0.8, 0.2, 0.15, 1)
                st.btn:SetBackdropBorderColor(1, 1, 1, 1)
            else
                st.btn:SetBackdropColor(0.45, 0.06, 0.04, 1)
                st.btn:SetBackdropBorderColor(0.85, 0.7, 0.3, 1)
            end
            -- The pointer travels from the corner onto the button and clicks.
            local btnY = 10 - st.h / 2 + 19
            local m = ease(ramp(t, 1.6, 2.2))
            local x = 95 + (4 - 95) * m
            local y = -62 + (btnY - 4 - (-62)) * m
            st.cursor:ClearAllPoints()
            st.cursor:SetPoint("TOPLEFT", S, "CENTER", x, y)
            st.cursor:SetAlpha(ramp(t, 1.4, 1.6) * (1 - gone) * out)
        end
        if st.result then st.result:SetAlpha(ramp(t, 3.0, 3.3) * out) end
    end,
}

-- ── nameplate: an enemy's nameplate with what the module adds to it ────────
-- name, deco = "kick" (cast = spell name) | "quest" | "threat" | "marker" (marker = texture)
Kinds.nameplate = {
    setup = function(S, spec, mod, st)
        st.name = Text(S, 1, "GameFontNormalSmall", WHITE)
        st.name:SetPoint("CENTER", S, "CENTER", 0, 34)
        st.name:SetText(T(spec.name or ""))
        st.hp = Bar(S, 1)
        st.hp:SetSize(150, 10)
        st.hp:SetPoint("CENTER", S, "CENTER", 0, 20)
        st.hp:SetMinMaxValues(0, 100)
        st.hp:SetValue(100)
        st.hp:SetStatusBarColor(0.8, 0.1, 0.1)
        local deco = spec.deco
        if deco == "kick" then
            st.cast = Bar(S, 2)
            st.cast:SetSize(150, 10)
            st.cast:SetPoint("CENTER", S, "CENTER", 0, 6)
            st.cast:SetMinMaxValues(0, 100)
            st.cast:SetStatusBarColor(1, 0.7, 0)
            st.kick = Icon(S, 1)
            SetIcon(st.kick, { "Ability_Kick", glow = true }, mod)
            IconSize(st.kick, 26)
            st.kick:SetPoint("CENTER", S, "CENTER", -98, 13)
            st.burst = Tex(S, 1, Top(S))
            st.burst:SetTexture("Interface\\Cooldown\\star4")
            st.burst:SetBlendMode("ADD")
            st.burst:SetPoint("CENTER", S, "CENTER", -98, 13)
        elseif deco == "quest" then
            st.qi = Tex(S, 1)
            st.qi:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
            st.qi:SetSize(18, 18)
            st.qi:SetPoint("CENTER", S, "CENTER", 88, 20)
            st.qc = Text(S, 2, "GameFontNormalSmall", GOLD)
            st.qc:SetPoint("LEFT", st.qi, "RIGHT", 1, 0)
        elseif deco == "threat" then
            st.th = Bar(S, 2)
            st.th:SetSize(150, 5)
            st.th:SetPoint("CENTER", S, "CENTER", 0, 11)
            st.th:SetMinMaxValues(0, 100)
            st.glow = Tex(S, 1)
            st.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
            st.glow:SetBlendMode("ADD")
            st.glow:SetVertexColor(1, 0.15, 0.1)
            st.glow:SetSize(162, 26)
            st.glow:SetPoint("CENTER", S, "CENTER", 0, 16)
        elseif deco == "marker" then
            st.mark = Tex(S, 1, Top(S))
            SetTex(st.mark, spec.marker or "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
            st.mark:SetSize(24, 24)
            st.glow = Tex(S, 2)
            st.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
            st.glow:SetBlendMode("ADD")
            st.glow:SetVertexColor(1, 0.9, 0.3)
            st.glow:SetSize(162, 26)
            st.glow:SetPoint("CENTER", S, "CENTER", 0, 20)
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        local a = ramp(t, 0.1, 0.4) * out
        st.name:SetAlpha(a)
        st.hp:SetAlpha(a)
        local deco = spec.deco
        if deco == "kick" then
            local done = t >= 2.4
            st.cast:SetAlpha(a)
            st.cast:SetValue(done and 100 or 100 * ramp(t, 0.5, 3.2))
            if done then
                st.cast:SetStatusBarColor(0.6, 0.6, 0.6)
                st.cast.left:SetText(T("Interrupted"))
                st.cast.left:SetTextColor(1, 0.3, 0.3)
            else
                st.cast:SetStatusBarColor(1, 0.7, 0)
                st.cast.left:SetText(T(spec.cast or ""))
                st.cast.left:SetTextColor(1, 1, 1)
            end
            st.kick:SetAlpha(a)
            Glow(st.kick, t * 2)
            local q = ramp(t, 2.4, 3.0)
            st.burst:SetSize(26 + 70 * q, 26 + 70 * q)
            st.burst:SetAlpha((q > 0 and q < 1) and (1 - q) or 0)
        elseif deco == "quest" then
            local run = ramp(t, 0.5, 3.5) * 3
            local kills = math.min(3, floor(run))
            st.hp:SetValue(kills >= 3 and 0 or 100 * (1 - (run % 1)))
            st.qi:SetAlpha(a)
            st.qc:SetText(("%d/7"):format(2 + kills))
            st.qc:SetAlpha(a)
        elseif deco == "threat" then
            local v = ramp(t, 0.3, 3.2)
            st.th:SetValue(v * 100)
            st.th:SetStatusBarColor(1, 1 - v * 0.9, 0)
            st.th:SetAlpha(a)
            st.glow:SetAlpha(v > 0.75 and (0.25 + 0.2 * sin(t * 8)) * out or 0)
        elseif deco == "marker" then
            st.mark:ClearAllPoints()
            st.mark:SetPoint("CENTER", S, "CENTER", 0, 54 + 4 * sin(t * 5))
            st.mark:SetAlpha(ramp(t, 0.6, 0.9) * out)
            st.glow:SetAlpha((0.15 + 0.1 * sin(t * 5)) * ramp(t, 0.6, 0.9) * out)
        end
    end,
}

-- ── window: game windows being moved, or kept open side by side ────────────
-- title, move = true (dragged across) | two = true with title2 (both stay open)
local function MiniWindow(S, i, title, textIndex)
    local w = Box(S, i)
    w:SetSize(100, 72)
    local tt = Text(S, textIndex, "GameFontNormalSmall", GOLD, w)
    tt:SetPoint("TOP", w, "TOP", 0, -7)
    tt:SetText(T(title or ""))
    for k = 1, 3 do
        local line = Tex(S, textIndex * 4 + k, w)
        line:SetColorTexture(1, 1, 1, 0.18)
        line:SetSize(k == 3 and 50 or 76, 5)
        line:SetPoint("TOPLEFT", w, "TOPLEFT", 12, -24 - (k - 1) * 12)
    end
    return w
end

Kinds.window = {
    setup = function(S, spec, mod, st)
        st.w1 = MiniWindow(S, 1, spec.title, 1)
        st.w1:SetPoint("CENTER", S, "CENTER", -60, 12)
        if spec.two then
            st.w2 = MiniWindow(S, 2, spec.title2, 2)
            st.w2:SetPoint("CENTER", S, "CENTER", 60, 12)
        end
        if spec.move then
            st.cursor = Cursor(S, 1)
            st.ghost = Tex(S, 1)
            st.ghost:SetColorTexture(1, 0.82, 0, 0.12)
            st.ghost:SetSize(100, 72)
            st.ghost:SetPoint("CENTER", S, "CENTER", 60, 12)
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        if spec.move then
            local m = ease(ramp(t, 0.9, 2.6))
            local x = -60 + 120 * m
            st.w1:SetPoint("CENTER", S, "CENTER", x, 12)
            st.w1:SetAlpha(ramp(t, 0.1, 0.4) * out)
            st.cursor:ClearAllPoints()
            st.cursor:SetPoint("TOPLEFT", S, "CENTER", x + 6, 42)
            st.cursor:SetAlpha(ramp(t, 0.5, 0.8) * (1 - ramp(t, 3.0, 3.3)) * out)
            st.ghost:SetAlpha(ramp(t, 0.6, 0.9) * (1 - ramp(t, 2.4, 2.7)) * out)
        else
            st.w1:SetAlpha(ramp(t, 0.1, 0.4) * out)
            if st.w2 then
                local p = ease(ramp(t, 1.0, 1.5))
                st.w2:SetPoint("CENTER", S, "CENTER", 60 + 30 * (1 - p), 12)
                st.w2:SetAlpha(p * out)
            end
        end
    end,
}

-- ── track: ability icons sliding toward a line, a big icon as each lands ───
-- icons = { "Spell_...", ... } (up to 3), label = text under the big icon
Kinds.track = {
    setup = function(S, spec, mod, st)
        st.line = Tex(S, 1)
        st.line:SetColorTexture(1, 0.82, 0, 0.9)
        st.line:SetSize(2, 40)
        st.line:SetPoint("CENTER", S, "CENTER", -80, 34)
        st.items, st.paths = {}, {}
        for k = 1, min(#(spec.icons or {}), 3) do
            local b = Icon(S, k)
            SetIcon(b, spec.icons[k], mod)
            IconSize(b, 26)
            st.items[k] = b
            st.paths[k] = IconPath(type(spec.icons[k]) == "table" and spec.icons[k][1] or spec.icons[k], mod)
        end
        st.big = Icon(S, 4)
        SetIcon(st.big, { spec.icons and spec.icons[1], glow = true }, mod)
        st.big:SetPoint("CENTER", S, "CENTER", 0, -8)
        st.label = Text(S, 1, "GameFontNormal", GOLD)
        st.label:SetPoint("CENTER", S, "CENTER", 0, -40)
        st.label:SetText(T(spec.label or ""))
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        local active, since
        for k, b in ipairs(st.items) do
            local start = 0.2 + (k - 1) * 0.7
            local p = ramp(t, start, start + 2.0)
            b:SetPoint("CENTER", S, "CENTER", 110 - 190 * p, 34)
            b:SetAlpha((p > 0 and p < 1) and min(1, p * 6) * out or 0)
            if t >= start + 2.0 and t < start + 2.7 then
                active, since = k, t - (start + 2.0)
            end
        end
        st.line:SetAlpha(ramp(t, 0, 0.3) * out)
        if active then
            st.big.tex:SetTexture(st.paths[active])
            local q = ramp(since, 0, 0.3)
            IconSize(st.big, 38 * pop(q))
            st.big:SetAlpha(min(1, q * 2) * out)
            Glow(st.big, t)
            st.label:SetAlpha(out)
        else
            st.big:SetAlpha(0)
            st.label:SetAlpha(0)
        end
    end,
}

-- ── cursor: the mouse pointer with an effect, or finding a target ──────────
-- color = {r,g,b} of the sparks; target = icon the pointer goes to and lights up
local function TrailPos(tt) return 85 * sin(tt * 1.6), 10 + 30 * sin(tt * 3.2) end

Kinds.cursor = {
    setup = function(S, spec, mod, st)
        st.cur = Cursor(S, 1)
        local c = spec.color or { 1, 0.5, 0.1 }
        st.sparks = {}
        for k = 1, 10 do
            local s = Tex(S, 1 + k, Top(S))
            s:SetTexture("Interface\\Cooldown\\star4")
            s:SetBlendMode("ADD")
            s:SetVertexColor(c[1], c[2], c[3])
            st.sparks[k] = s
        end
        if spec.target then
            st.node = Icon(S, 1)
            SetIcon(st.node, spec.target, mod)
            IconSize(st.node, 30)
            st.node:SetPoint("CENTER", S, "CENTER", 50, 12)
        end
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        if st.node then
            local m = ease(ramp(t, 0.4, 1.6))
            local x, y = -90 + 140 * m, -34 + 46 * m
            st.cur:ClearAllPoints()
            st.cur:SetPoint("TOPLEFT", S, "CENTER", x - 2, y + 2)
            st.cur:SetAlpha(ramp(t, 0.1, 0.4) * out)
            st.node:SetAlpha(ramp(t, 0, 0.3) * out)
            local near = ramp(t, 1.5, 1.8) * out
            st.node.glowOn = near > 0
            Glow(st.node, t)
            for k, s in ipairs(st.sparks) do
                local ang = t * 3 + k * (2 * pi / 10)
                s:ClearAllPoints()
                s:SetPoint("CENTER", S, "CENTER", 50 + 24 * math.cos(ang), 12 + 24 * sin(ang))
                s:SetSize(12, 12)
                s:SetAlpha(0.8 * near)
            end
        else
            local x, y = TrailPos(t)
            st.cur:ClearAllPoints()
            st.cur:SetPoint("TOPLEFT", S, "CENTER", x - 2, y + 2)
            st.cur:SetAlpha(ramp(t, 0, 0.3) * out)
            for k, s in ipairs(st.sparks) do
                local sx, sy = TrailPos(t - k * 0.05)
                s:ClearAllPoints()
                s:SetPoint("CENTER", S, "CENTER", sx, sy)
                local size = 18 * (1 - k / 12)
                s:SetSize(size, size)
                s:SetAlpha(0.9 * (1 - k / 11) * ramp(t, 0, 0.3) * out)
            end
        end
    end,
}

-- ── vfx: crystals into the XP bar, coins into the bag (Oxed Screen VFX) ────
-- The pieces are the module's own (OxedHub.ScreenVFX.NewStatic), kept in
-- their own pool: their textures have moved corners, so they are never
-- handed to another scene. A soft glint stands in if the module is missing.
local STAR = "Interface\\Cooldown\\star4"

local function VfxPiece(S, key, shape, kind)
    local p = Pool(S, "_vfx")
    local f = p[key]
    if not f then
        local FX = OxedHub.ScreenVFX
        f = FX and FX.NewStatic and FX.NewStatic(S, shape, kind)
        if not f then
            f = CreateFrame("Frame", nil, S)
            f:SetSize(1, 1)
            local tx = f:CreateTexture(nil, "ARTWORK")
            tx:SetTexture(STAR)
            tx:SetBlendMode("ADD")
            tx:SetSize(18, 18)
            tx:SetPoint("CENTER")
        end
        p[key] = f
    end
    f:SetFrameLevel(S:GetFrameLevel() + 6)
    f:SetScale(1)
    f:SetAlpha(0)
    f:Show()
    return f
end

-- One piece's flight: out from (ox, oy) in a fan, then pulled into (tx, ty),
-- shrinking; then a spark where it landed. True once it has landed.
local function VfxFly(S, f, spark, t, start, angle, reach, ox, oy, tx, ty, size)
    local burstEnd, landAt = start + 0.35, start + 0.95
    local bx, by = ox + math.cos(angle) * reach, oy + sin(angle) * reach
    local x, y, sc
    if t >= start and t < burstEnd then
        local p = ease(ramp(t, start, burstEnd))
        x, y, sc = ox + (bx - ox) * p, oy + (by - oy) * p, size
    elseif t >= burstEnd and t < landAt then
        local p = ramp(t, burstEnd, landAt)
        p = p * p
        x, y, sc = bx + (tx - bx) * p, by + (ty - by) * p, size * (1 - 0.5 * p)
    end
    if x then
        f:SetScale(sc)
        f:ClearAllPoints()
        f:SetPoint("CENTER", S, "CENTER", x / sc, y / sc)
        f:SetAlpha(1)
        spark:SetAlpha(0)
        return false
    end
    f:SetAlpha(0)
    local p = ramp(t, landAt, landAt + 0.35)
    spark:ClearAllPoints()
    spark:SetPoint("CENTER", S, "CENTER", tx, ty)
    spark:SetSize(8 + 22 * p, 8 + 22 * p)
    spark:SetAlpha((t >= landAt and p < 1) and (1 - p) or 0)
    return t >= landAt
end

Kinds.vfx = {
    setup = function(S, spec, mod, st)
        st.hero = Icon(S, 1)
        SetIcon(st.hero, "INV_Misc_Head_Human_01", mod)
        IconSize(st.hero, 28)
        st.hero:SetPoint("CENTER", S, "CENTER", 0, 16)

        st.bar = Bar(S, 1)
        st.bar:SetSize(176, 9)
        st.bar:SetPoint("CENTER", S, "CENTER", -16, -38)
        st.bar:SetMinMaxValues(0, 100)
        st.bar:SetStatusBarColor(0.58, 0.35, 1)

        st.bag = Icon(S, 2)
        SetIcon(st.bag, { "INV_Misc_Bag_08", glow = true }, mod)
        IconSize(st.bag, 24)
        st.bag:SetPoint("CENTER", S, "CENTER", 96, -38)

        st.gems, st.coins, st.sparks = {}, {}, {}
        for k = 1, 7 do st.gems[k] = VfxPiece(S, "gem" .. k, "gem", k == 4 and "rep" or "xp") end
        for k = 1, 6 do st.coins[k] = VfxPiece(S, "coin" .. k, "coin", k % 3 == 0 and "silver" or "gold") end
        for k = 1, 13 do
            local sp = Tex(S, k, Top(S))
            sp:SetTexture(STAR)
            sp:SetBlendMode("ADD")
            sp:SetVertexColor(k <= 7 and 0.8 or 1, k <= 7 and 0.65 or 0.9, k <= 7 and 1 or 0.45)
            sp:SetAlpha(0)
            st.sparks[k] = sp
        end

        st.xpText = Text(S, 1, "GameFontNormal", { 0.7, 0.55, 1 })
        st.xpText:SetText(T("+%s experience"):format("1,234"))
        st.goldText = Text(S, 2, "GameFontNormal", GOLD)
        st.goldText:SetText("+" .. (GetCoinTextureString and GetCoinTextureString(123400) or "12g 34s"))
    end,
    draw = function(S, spec, t, st)
        local out = fadeOut(t)
        st.hero:SetAlpha(ramp(t, 0, 0.2) * out)
        st.bar:SetAlpha(ramp(t, 0, 0.2) * out)
        st.bag:SetAlpha(ramp(t, 0, 0.2) * out)

        local landed = 0
        for k, f in ipairs(st.gems) do
            local angle = pi * (0.12 + 0.76 * (k - 1) / 6)
            if VfxFly(S, f, st.sparks[k], t, 0.25 + 0.07 * k, angle, 34 + 10 * (k % 3), 0, 16, -98 + 24 * k, -38, 0.8) then
                landed = landed + 1
            end
        end
        st.bar:SetValue(22 + landed * 9)

        for k, f in ipairs(st.coins) do
            local angle = pi * (0.2 + 0.6 * (k - 1) / 5)
            VfxFly(S, f, st.sparks[7 + k], t, 2.1 + 0.08 * k, angle, 30 + 8 * (k % 2), 0, 16, 96, -38, 0.75)
        end
        st.bag.glowOn = t > 3.0 and t < 3.7
        Glow(st.bag, t)

        local p = ramp(t, 0.4, 2.0)
        st.xpText:ClearAllPoints()
        st.xpText:SetPoint("BOTTOM", S, "CENTER", 0, 34 + 18 * p)
        st.xpText:SetAlpha(ramp(t, 0.4, 0.6) * (1 - ramp(t, 1.6, 2.0)) * out)
        local q = ramp(t, 2.3, 4.0)
        st.goldText:ClearAllPoints()
        st.goldText:SetPoint("BOTTOM", S, "CENTER", 0, 34 + 18 * q)
        st.goldText:SetAlpha(ramp(t, 2.3, 2.5) * (1 - ramp(t, 3.6, 4.0)) * out)
    end,
}

-- ── The scenes, one per module id ──────────────────────────────────────────
local QUEST = "Interface\\GossipFrame\\AvailableQuestIcon"
local QUEST_DONE = "Interface\\GossipFrame\\ActiveQuestIcon"
local RED = { 1, 0.3, 0.3 }
local GREEN = { 0.3, 1, 0.3 }

local SCENES = {
    actiontracker = { kind = "list", title = "Last spells", hl = 2, caption = "Idle time between global cooldowns",
        rows = { { "Spell_Fire_Fireball02", "Fireball", "0.1 s" },
                 { "Spell_Frost_FrostNova", "Frost Nova", "0.8 s idle", color = RED },
                 { "Spell_Fire_Fireball02", "Pyroblast", "lost", color = RED } } },
    addonmanager = { kind = "list", title = "Addon sets", hl = 1, caption = "One click switches a whole set",
        rows = { { "INV_Misc_Gear_01", "Raid", "14 on" }, { "INV_Misc_Map_01", "Questing", "9 on" },
                 { "INV_Misc_Note_01", "Minimal", "3 on" } } },
    attributes = { kind = "list", title = "Character", boxed = true, caption = "Hidden stats, live",
        rows = { { "Ability_Rogue_Sprint", "Move speed", "130%" }, { "Spell_Shadow_DeathCoil", "Leech", "4.2%" },
                 { "Ability_Warrior_DefensiveStance", "Avoidance", "2.1%" } } },
    autobanker = { kind = "flow", consume = true, caption = "As soon as the bank opens",
        from = { { "INV_Ore_Copper_01", count = "60" }, { "INV_Fabric_Linen_01", count = "40" } },
        fromText = "Reagents in your bags", to = { { "INV_Misc_Bag_10", glow = true } }, toText = "Deposited" },
    autodelete = { kind = "popup", text = "Delete Cruel Barb?", input = "DELETE", button = "Accept",
        result = "Typed and confirmed for you" },
    autogossip = { kind = "popup", text = "Innkeeper\n\nMake this inn your home.", button = "Choose",
        result = "Only one option: picked for you" },
    autoquest = { kind = "flow", caption = "Just talk to the NPC",
        from = { QUEST }, fromText = "Quest offered", to = { { QUEST_DONE, glow = true } },
        toText = "Accepted, then handed in" },
    autoqueue = { kind = "popup", text = "Role check\nTank, Healer or Damage?", button = "Accept",
        result = "Answered for you" },
    autovendor = { kind = "flow", consume = true, caption = "At any vendor",
        from = { { "INV_Misc_Bone_HumanSkull_01", grey = true }, { "INV_Misc_Pelt_Wolf_01", grey = true }, "INV_Hammer_20" },
        fromText = "Junk and repairs", to = { { "INV_Misc_Coin_01", count = "+3g", glow = true } },
        toText = "Sold and repaired" },
    bonusrollguard = { kind = "popup", text = "Spend a Bonus Roll?\nLoot goes to: Frost", button = "Roll",
        result = "Asked before it is spent" },
    bossalerts = { kind = "alert", icon = "Spell_Fire_Fireball02", text = "Molten Slam in", countdown = 3,
        final = "Molten Slam!", sub = "Spread out" },
    bosshealth = { kind = "bars", caption = "Lines where the phase changes",
        bars = { { icon = "INV_Misc_Head_Dragon_01", label = "Onyxira", from = 100, to = 22, max = 100,
                   fmt = "percent", color = { 0.8, 0.1, 0.1 }, marks = { 0.65, 0.4 } } } },
    bosstimers = { kind = "bars", caption = "Each with its own sound and text",
        bars = { { icon = "Spell_Fire_Fireball02", label = "Molten Slam", from = 8, to = 0, max = 10, fmt = "timer" },
                 { icon = "Spell_Shadow_ShadowBolt", label = "Shadow Burst", from = 15, to = 7, max = 20,
                   fmt = "timer", color = { 0.6, 0.3, 0.9 } },
                 { icon = "Spell_Frost_FrostNova", label = "Frost Nova", from = 22, to = 14, max = 25,
                   fmt = "timer", color = { 0.3, 0.6, 1 } } } },
    bosstrack = { kind = "track", label = "Lands now",
        icons = { "Spell_Fire_Fireball02", "Spell_Shadow_ShadowBolt", "Spell_Frost_FrostNova" } },
    trashtimers = { kind = "bars", caption = "Dangerous trash, after each pull",
        bars = { { icon = "Ability_Warrior_Cleave", label = "Cleave", from = 6, to = 0, max = 8, fmt = "timer" },
                 { icon = "Spell_Nature_Cyclone", label = "Whirlwind", from = 12, to = 5, max = 15,
                   fmt = "timer", color = { 0.4, 0.8, 0.4 } } } },
    breaktime = { kind = "alert", icon = "INV_Misc_PocketWatch_01", text = "Time for a break?",
        sub = "Two hours played. Never in a fight." },
    breslusttracker = { kind = "list", title = "Group", caption = "Always on screen",
        rows = { { "Spell_Holy_Resurrection", "Battle res", "2 charges" },
                 { "Spell_Nature_Bloodlust", "Sated", "8:42", color = RED } } },
    bubblechat = { kind = "popup", text = "Brannoc says:\n\nShall we go?",
        result = "Your font, size and look" },
    bufficons = { kind = "alert", icon = "Spell_Holy_PowerWordShield", text = "", countdown = 9,
        final = "Shield fading", sub = "Any buff you pick, also in a fight" },
    buffreminder = { kind = "list", title = "Missing", hl = 1, caption = "Click one to cast it",
        rows = { { "Spell_Holy_WordFortitude", "Fortitude", "missing", color = RED },
                 { "Spell_Holy_MagicalSentry", "Intellect", "missing", color = RED },
                 { "INV_Drink_05", "Food buff", "missing", color = RED } } },
    bulkbuy = { kind = "popup", text = "Linen Cloth\nHow many?", input = "200", button = "Buy",
        result = "200 bought: 4g 20s" },
    camera = { kind = "list", title = "ActionCam", boxed = true, caption = "Set it in a window",
        rows = { { "Ability_EyeOfTheOwl", "Over the shoulder", "on" }, { "", "Tilt", "0.6" },
                 { "", "Field of view", "90" } } },
    characterpaneinfo = { kind = "list", title = "Character", boxed = true, caption = "Also on the inspect window",
        rows = { { "INV_Helmet_03", "Head  639", "Enchanted", color = GREEN },
                 { "INV_Jewelry_Ring_03", "Ring  636", "No enchant", color = RED },
                 { "INV_Chest_Plate04", "Chest  642", "46%" } } },
    chatbuttons = { kind = "list", title = "Beside the chat", hl = 1,
        rows = { { "INV_Letter_15", "Whispers", "3 new" }, { "INV_Misc_Note_01", "Quick lines", "5" },
                 { "Spell_ChargePositive", "Ready check", "go" } } },
    chatfilter = { kind = "chat", caption = "Spam and ignored players hidden",
        lines = { { ch = "Trade", who = "Gold4u", text = "CHEAP GOLD fast delivery!!!", hide = true },
                  { ch = "General", who = "Brannoc", text = "LF tank for Deadmines" },
                  { ch = "Trade", who = "Boostz", text = "WTS boost, whisper me", hide = true },
                  { ch = "Guild", who = "Mirabel", text = "grats on the mount!" } } },
    chatleave = { kind = "chat", caption = "Right-click the channel, done",
        lines = { { ch = "General", who = "Tovash", text = "anyone selling bags?" },
                  { ch = "Trade", who = "Kaelith", text = "WTB Linen Cloth" },
                  { ch = "System", text = "Left channel: 2. Trade" } } },
    contextlinks = { kind = "popup", text = "Kaelith\nCopy a link", input = "raider.io/characters/...",
        button = "Copy", result = "Ready to paste" },
    cooldownpulse = { kind = "alert", icon = "Spell_Fire_Fireball02", text = "Ready!",
        sub = "With a sound, the moment it is back" },
    copychat = { kind = "popup", text = "Chat as text", input = "[Guild] Mirabel: grats!", button = "Copy",
        result = "Select it and copy" },
    craftprofit = { kind = "list", title = "Recipes by profit", hl = 1,
        rows = { { "INV_Potion_51", "Healing Potion", "+42g" }, { "INV_Misc_Bandage_15", "Heavy Bandage", "+18g" },
                 { "INV_Fabric_Linen_01", "Bolt of Linen", "+3g" } } },
    currencies = { kind = "list", title = "All characters", hl = 4,
        rows = { { "$mod", "Kaelith", "120" }, { "$mod", "Brannoc", "85" }, { "$mod", "Mirabel", "40" },
                 { "", "Total", "245" } } },
    currencytransfer = { kind = "flow", caption = "A quick button for account currencies",
        from = { { "$mod", count = "500" } }, fromText = "Kaelith", to = { { "$mod", count = "500", glow = true } },
        toText = "Brannoc" },
    cursor = { kind = "cursor", color = { 1, 0.45, 0.1 }, caption = "Fire, frost, meteor and more" },
    dungeonguide = { kind = "list", title = "Deadmines  (17-26)", boxed = true,
        rows = { { "INV_Misc_Head_Dragon_01", "Rhahk'Zor", "boss" }, { "INV_Sword_04", "Cruel Barb", "8%" },
                 { "INV_Misc_Map_01", "Entrance", "Westfall" } } },
    durability = { kind = "bars", done = "Repair: 4g 12s",
        bars = { { icon = "INV_Chest_Plate04", label = "Chest", from = 100, to = 18, max = 100, fmt = "percent", redLow = true },
                 { icon = "INV_Gauntlets_04", label = "Hands", from = 100, to = 46, max = 100, fmt = "percent", redLow = true } } },
    easyexperiencebar = { kind = "bars", caption = "Quest XP and rested shown on top",
        bars = { { label = "Level 42", from = 30, to = 82, max = 100, fmt = "percent", color = { 0.6, 0.2, 0.9 } },
                 { label = "Rested", from = 82, to = 95, max = 100, color = { 0.2, 0.5, 1 }, delay = 1 } } },
    enemycasts = { kind = "list", title = "Enemy casts",
        rows = { { "Spell_Shadow_ShadowBolt", "Shadow Bolt > Kaelith", "kick", color = GREEN },
                 { "Spell_Fire_Fireball02", "Fireball > Brannoc", "kick", color = GREEN },
                 { "Spell_Holy_Heal02", "Dark Mending", "can't kick", color = { 0.6, 0.6, 0.6 } } } },
    fastloot = { kind = "flow", consume = true,
        from = { "INV_Misc_Coin_01", "INV_Sword_04", "INV_Fabric_Linen_01" }, fromText = "Loot window",
        to = { { "INV_Misc_Bag_08", glow = true } }, toText = "All taken at once" },
    flighttimer = { kind = "bars", done = "Landing soon",
        bars = { { icon = "Ability_Hunter_Pet_Bat", label = "To Ironforge", from = 75, to = 5, max = 80,
                   fmt = "clock", color = { 0.3, 0.7, 1 } } } },
    framemover = { kind = "window", move = true, title = "Bags", caption = "Opens there again next time" },
    gearswap = { kind = "flow", consume = true, caption = "Sets, specs and every slot in one window",
        from = { { "INV_Jewelry_Talisman_07", count = "398" } }, fromText = "Click the trinket slot",
        to = { { "INV_Jewelry_Talisman_12", count = "412", glow = true } }, toText = "Worn in one click" },
    gameevents = { kind = "list", title = "Today and soon",
        rows = { { "INV_Misc_Gift_01", "Darkmoon Faire", "2 days" }, { "INV_Misc_Fish_02", "Fishing contest", "Sunday" },
                 { "INV_Misc_MissileSmall_Red", "Fireworks", "today" } } },
    goldstock = { kind = "list", title = "Gold everywhere", hl = 4,
        rows = { { "INV_Misc_Coin_01", "Kaelith", "1,240g" }, { "INV_Misc_Coin_01", "Brannoc", "310g" },
                 { "INV_Misc_Bag_10", "Warband bank", "5,000g" }, { "", "Total", "6,550g" } } },
    goldwq = { kind = "list", title = "Gold to collect",
        rows = { { "INV_Misc_Coin_01", "World quest", "+850g" }, { "INV_Misc_Map_01", "Special assignment", "+1,200g" },
                 { "INV_Misc_Bag_10", "Weekly cache", "ready", color = GREEN } } },
    groupfinder = { kind = "list", title = "Groups", hl = 2,
        rows = { { "INV_Misc_Note_01", "Deadmines, need tank", "listing" },
                 { "INV_Letter_15", "LF healer Stockades", "chat" },
                 { "INV_Misc_Note_01", "Raid farm, all welcome", "listing" } } },
    heartbeat = { kind = "bars", caption = "Steady pulse, faster at 35%, flatline at 0",
        bars = { { icon = "Spell_Holy_Heal02", label = "Health", from = 100, to = 12, max = 100,
                   fmt = "percent", redLow = true } } },
    hunterpets = { kind = "list", title = "Tameable beasts",
        rows = { { "Ability_Hunter_Pet_Wolf", "Wolf", "Furious Howl" }, { "Ability_Hunter_Pet_Cat", "Cat", "Prowl" },
                 { "Ability_Hunter_Pet_Bear", "Bear", "Claw" } } },
    instancedifficulty = { kind = "popup", text = "Deadmines\nWhich difficulty?", button = "Heroic",
        result = "Lockout: 2 of 5 bosses" },
    instances = { kind = "list", title = "This hour",
        rows = { { "INV_Misc_PocketWatch_01", "Instances", "3 / 10" }, { "INV_Misc_Coin_01", "Last run", "+86g" },
                 { "INV_Misc_Bag_08", "Items", "14" } } },
    inviterinfo = { kind = "popup", text = "Mirabel invites you\nLevel 60 Priest, <Dawnbreakers>", button = "Accept" },
    itemtooltips = { kind = "list", title = "Cruel Barb", boxed = true,
        rows = { { "", "Item ID", "5191" }, { "", "On your alts", "2" }, { "", "Appearance", "collected", color = GREEN } } },
    keepwindowsopen = { kind = "window", two = true, title = "Bags", title2 = "Character",
        caption = "Both stay open" },
    kickbar = { kind = "nameplate", deco = "kick", name = "Defias Conjurer", cast = "Fireball",
        caption = "Kick icon on the caster" },
    levelingfinds = { kind = "list", title = "For your level", hl = 1,
        rows = { { QUEST, "The Defias Brotherhood", "120 yd" }, { "INV_Misc_Map_01", "Deadmines", "17-26" },
                 { "INV_Sword_04", "Cruel Barb", "upgrade", color = GREEN } } },
    lootbanner = { kind = "flow", consume = true,
        from = { "INV_Sword_04", { "INV_Fabric_Linen_01", grey = true }, { "INV_Misc_Pelt_Wolf_01", grey = true } },
        fromText = "Boss loot", to = { { "INV_Sword_04", glow = true } }, toText = "Only the good ones" },
    mail = { kind = "list", title = "Inbox", caption = "Open All takes everything",
        rows = { { "INV_Letter_15", "Auction sold", "45g" }, { "INV_Letter_15", "From Brannoc", "2 items" },
                 { "INV_Letter_15", "Auction expired", "1 item" } } },
    markers = { kind = "alert", icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", text = "Pull in",
        countdown = 3, final = "Pull!", glow = false, sub = "Marks, flares, ready check" },
    memedon = { kind = "chat", caption = "A keyword shakes the screen",
        lines = { { ch = "Say", who = "Brannoc", text = "that was EPIC" }, { ch = "Party", who = "Mirabel", text = "lol" },
                  { ch = "System", text = "EPIC: screen shake and sound" } } },
    merchantpricefix = { kind = "list", title = "Price", boxed = true, hl = 2, caption = "Red only where you are short",
        rows = { { "INV_Misc_Coin_01", "250g", "you have 4,100g", color = GREEN },
                 { "Spell_Holy_ChampionsBond", "500 Valor", "you have 320", color = RED },
                 { "INV_Misc_Gem_Variety_01", "15 Crests", "you have 40", color = GREEN } } },
    minimapbuttons = { kind = "flow", consume = true,
        from = { "INV_Misc_Gear_01", "INV_Misc_Note_01", "INV_Misc_Map_01" }, fromText = "Buttons round the minimap",
        to = { { "$mod", glow = true } }, toText = "One drawer" },
    missinggems = { kind = "list", title = "Empty sockets", caption = "Reminded before a dungeon",
        rows = { { "INV_Helmet_03", "Head", "empty", color = RED }, { "INV_Gauntlets_04", "Hands", "empty", color = RED } } },
    mouseoverinfo = { kind = "list", title = "Defias Pillager", boxed = true,
        rows = { { "", "Level", "15 elite" }, { "", "Target", "Kaelith" }, { QUEST, "Quest", "3/7" } } },
    mountspy = { kind = "flow", caption = "Their tooltip shows it too",
        from = { "Ability_Mount_RidingHorse" }, fromText = "A player rides by",
        to = { { "Ability_Mount_Drake_Proto", glow = true } }, toText = "Proto-Drake: you have it" },
    mythicjourney = { kind = "bars", done = "Best key: +12",
        bars = { { label = "Rating", from = 1800, to = 2450, max = 3000, fmt = "value", color = { 1, 0.5, 0 } } } },
    mythictimer = { kind = "bars", done = "+2 in time",
        bars = { { icon = "INV_Relics_Hourglass", label = "Key timer", from = 1500, to = 1260, max = 1800,
                   fmt = "clock", color = { 1, 0.5, 0 }, marks = { 0.6, 0.8 } },
                 { icon = "Ability_Warrior_Cleave", label = "Enemy forces", from = 64, to = 100, max = 100,
                   fmt = "percent", color = { 0.3, 0.8, 0.3 }, delay = 0.5 } } },
    mythiclooter = { kind = "list", title = "Best in slot", hl = 1,
        rows = { { "INV_Sword_04", "Cruel Barb", "BiS", color = GREEN }, { "INV_Helmet_03", "Defias Mask", "+6 ilvl" },
                 { "INV_Jewelry_Talisman_07", "Trinket", "drops here" } } },
    objectglow = { kind = "cursor", target = "INV_Ore_Copper_01", color = { 1, 0.9, 0.4 },
        caption = "Sparks on what you can gather" },
    partyinterrupts = { kind = "list", title = "Interrupts",
        rows = { { "Ability_Kick", "Brannoc kicked", "Shadow Bolt" }, { "Spell_Frost_FrostShock", "Mirabel kicked", "Heal" },
                 { "Ability_Kick", "Your kick", "ready", color = GREEN } } },
    petwatch = { kind = "list", title = "Your pet", hl = 1, caption = "Icons on screen, also in a fight",
        rows = { { "Ability_Hunter_BeastCall", "No pet", "missing", color = RED },
                 { "Ability_Hunter_MendPet", "Low health", "23%", color = RED },
                 { "Spell_Nature_Polymorph", "Crowd control", "6 s", color = GOLD } } },
    playerframe = { kind = "list", title = "Player frame", boxed = true,
        rows = { { "", "Loot spec", "Frost" }, { "", "Item level", "412" }, { "", "Difficulty", "Heroic" },
                 { "INV_Misc_Gear_01", "Gear Swap", "Raid set" },
                 { "Ability_Hunter_SniperShot", "Enemies on you", "3", color = RED } } },
    preyhunt = { kind = "bars", done = "Ambush!",
        bars = { { icon = "Ability_Hunter_Pet_Cat", label = "Hunt", from = 0, to = 100, max = 100, fmt = "percent",
                   color = { 0.8, 0.3, 0.1 }, marks = { 0.33, 0.66 } } } },
    purchaseguard = { kind = "popup", text = "Buy for 5,000g?\nThis cannot be undone.", button = "Yes", lock = 3,
        result = "Yes waits a moment, so you can read" },
    pvpprogress = { kind = "list", title = "PvP", boxed = true,
        rows = { { "$faction", "Honor", "1,250" }, { "", "Conquest", "800 / 1,350" }, { "", "Rating", "1,820" } } },
    qualityoflife = { kind = "list", title = "Small helpers",
        rows = { { "INV_Misc_Key_03", "Lockpicking", "ready" }, { "INV_Misc_Map_01", "Map ping", "who pinged" },
                 { "INV_Misc_Gift_01", "Boxes", "opened" } } },
    questfocus = { kind = "list", title = "Tracked quests", hl = 2, caption = "One key moves the arrow to the next",
        rows = { { "INV_Misc_Map02", "Bandit Trouble", "" },
                 { "INV_Misc_Map02", "Wanted: Hogger", "focused", color = GOLD },
                 { "INV_Misc_Map02", "The Lost Necklace", "" } } },
    questitemalert = { kind = "popup", text = "Delete Dusty Map?\nIt starts: The Lost Treasure", button = "Keep",
        result = "You know before it is gone" },
    questmobs = { kind = "nameplate", deco = "quest", name = "Kobold Miner", caption = "Mobs your quests need" },
    rankup = { kind = "flow", caption = "Down-ranks you choose stay",
        from = { { "Spell_Fire_Fireball02", count = "R3" } }, fromText = "Old rank on your bar",
        to = { { "Spell_Fire_Fireball02", count = "R7", glow = true } }, toText = "Highest rank" },
    reputations = { kind = "list", title = "Reputation", hl = 1,
        rows = { { "$faction", "Your faction", "Exalted", color = GREEN }, { "INV_Misc_Note_01", "Argent Dawn", "Revered" },
                 { "INV_Misc_Note_01", "Cenarion Circle", "Honored" } } },
    rolladvisor = { kind = "popup", text = "Cruel Barb\nUpgrade: +8%", button = "Need",
        result = "Press Need" },
    smartmisdirect = { kind = "flow", caption = "One secure button",
        from = { "Ability_Hunter_Misdirection" }, fromText = "One press",
        to = { { "Ability_Warrior_DefensiveStance", glow = true } }, toText = "On your tank" },
    soundmuter = { kind = "flow", consume = true,
        from = { "Ability_Warrior_BattleShout" }, fromText = "Annoying sound",
        to = { { "Spell_Holy_Silence", glow = true } }, toText = "Muted" },
    targetedby = { kind = "list", title = "Party", hl = 2, caption = "Gold, orange, red as it grows",
        rows = { { "Ability_Warrior_DefensiveStance", "Brannoc", "4", color = RED },
                 { "Spell_Holy_Renew", "Mirabel (healer)", "2", color = { 1, 0.55, 0.05 } },
                 { "Spell_Fire_Fireball02", "Kaelith", "1", color = GOLD },
                 { "Ability_Hunter_SniperShot", "Rogue, level 80, is targeting you", "PvP", color = RED } } },
    thisweek = { kind = "list", title = "This Week",
        rows = { { "INV_Misc_Key_14", "Great Vault, dungeons", "4 / 8" }, { "INV_Misc_Map_01", "Bountiful delve", "Harandar" },
                 { "INV_Misc_Head_Dragon_01", "Raid lockout", "6 / 8", color = GREEN } } },
    targetmarker = { kind = "nameplate", deco = "marker", name = "Defias Pillager",
        caption = "Your target, never lost" },
    talentreminder = { kind = "alert", icon = "Ability_Marksmanship", text = "Wrong talents",
        sub = "Chosen for this boss: a click switches" },
    teleports = { kind = "flow", caption = "Type /tp",
        from = { "$mod" }, fromText = "One button",
        to = { "Spell_Arcane_TeleportStormWind", "INV_Misc_Rune_01", "Spell_Arcane_TeleportIronForge" },
        toText = "Every teleport you have" },
    thanksbuff = { kind = "chat", caption = "Thanks said for you",
        lines = { { ch = "System", text = "Mirabel casts Fortitude on you." },
                  { ch = "Emote", who = "You", text = "thank Mirabel." },
                  { ch = "Say", who = "You", text = "Thanks for the buff!" } } },
    threatbar = { kind = "nameplate", deco = "threat", name = "Defias Overseer", caption = "Glows as you near the top" },
    titlemanager = { kind = "list", title = "Titles: \"slayer\"", hl = 1, caption = "Search, then A to Z or newest first",
        rows = { { "INV_Scroll_11", "Kingslayer", "newest" },
                 { "INV_Scroll_11", "Dragonslayer", "" },
                 { "INV_Scroll_11", "Slayer of the Lich King", "" } } },
    trainall = { kind = "flow",
        from = { "INV_Misc_Book_09" }, fromText = "One click at the trainer",
        to = { "Spell_Fire_Fireball02", "Spell_Frost_FrostNova", "Spell_Holy_MagicalSentry" }, toText = "All learned" },
    trainingreminder = { kind = "alert", icon = "INV_Misc_Book_09", text = "New spells to learn",
        sub = "Your trainer has 3 new ranks" },
    trinketready = { kind = "alert", icon = "INV_Jewelry_Talisman_07", text = "Trinket ready!",
        sub = "A sound and a line on screen" },
    unitframes = { kind = "list", title = "Target: Kaelith", boxed = true,
        rows = { { "", "Class", "Mage", color = { 0.41, 0.8, 0.94 } }, { "", "Rating", "2,100" }, { "", "Deaths", "1" } } },
    warbandgoldsync = { kind = "flow", consume = true, caption = "5,000g stays on every character",
        from = { { "INV_Misc_Coin_01", count = "12,400g" } }, fromText = "Bags, at the bank",
        to = { { "INV_Misc_Bag_10", count = "+7,400g", glow = true } }, toText = "Warband bank" },
    wqachievements = { kind = "list", title = "Still needed",
        rows = { { "INV_Misc_Map_01", "Beast quest", "pet" }, { "INV_Misc_Map_01", "Rare hunt", "mount" },
                 { "INV_Misc_Map_01", "Daily run", "achievement" } } },
    screenvfx = { kind = "vfx", caption = "Crystals for XP, coins for gold" },
    shattersight = { kind = "flow",
        from = { "INV_Sword_04" }, fromText = "Disenchant or sell?",
        to = { { "INV_Enchant_DustStrange", count = "2g", glow = true } }, toText = "Dust beats the vendor's 40s" },
}

-- ── For ModulePreview.lua ──────────────────────────────────────────────────
function ModuleAPI:PreviewSceneFor(mod)
    if not mod then return nil end
    if type(mod.preview) == "table" and type(mod.preview.scene) == "table" then
        return mod.preview.scene
    end
    return SCENES[mod.id]
end

-- Builds the scene on the stage; returns its state, or nil for an unknown kind.
function ModuleAPI:PreviewSceneSetup(S, spec, mod)
    Clear(S)
    local kind = spec and Kinds[spec.kind]
    if not kind then return nil end
    local st = {}
    kind.setup(S, spec, mod, st)
    if spec.caption then
        st.caption = Text(S, 20, "GameFontNormalSmall", GOLD, S._top and Top(S) or S)
        st.caption:SetWidth(240)
        st.caption:SetWordWrap(false)
        st.caption:SetPoint("BOTTOM", S, "BOTTOM", 0, 8)
        st.caption:SetText(T(spec.caption))
    end
    return st
end

function ModuleAPI:PreviewSceneDraw(S, spec, t, st)
    t = t % PERIOD
    Kinds[spec.kind].draw(S, spec, t, st)
    if st.caption then st.caption:SetAlpha(ramp(t, 1.8, 2.1) * fadeOut(t)) end
end

function ModuleAPI:PreviewSceneClear(S)
    Clear(S)
end
