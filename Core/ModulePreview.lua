local addonName, OxedHub = ...
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer  -- timers named in /oxprofile

-- ── Module preview ─────────────────────────────────────────────────────────
-- Hovering a card on the Modules page opens a small WoW-style frame beside it:
-- a looping demo of what the module does, the module's name, two or three
-- steps and a hint that the gear opens the options. It closes as soon as the
-- mouse leaves the card, and never opens in combat (a fight starting closes it).
--
-- The demos ("scenes") are in ModulePreviewScenes.lua, one per module id.
-- A module may give its own steps and scene in ModuleAPI:Register:
--   preview = {
--       steps = { "Plain English step", "Another step" },   -- up to 3
--       scene = { kind = "flow", from = {...}, to = {...} }, -- see the scenes file
--       anim  = { path = "Interface\\...\\sheet.png", frames = 25, fps = 24 },
--   }
-- Steps are translated with OxedHub.T, like desc. Without them the preview
-- says how to switch the module on and open it. A module with no scene (an
-- addon OxedHub only found) plays anim, else one of the two Hello sheets.

local ModuleAPI = OxedHub.ModuleAPI
if not ModuleAPI then return end

local WIDTH = 290
local PAD = 18
local HEADER = 28
local ANIM_SIZE = 128
local SHOW_DELAY = 0.25
local MAX_STEPS = 3

local ANIM_DIR = "Interface\\AddOns\\OxedHub\\Media\\Animations\\"
local HELLO = {
    ANIM_DIR .. "Oxed-female-Hello.png",
    ANIM_DIR .. "Oxed-male-hello.png",
}

local frame          -- built on first hover
local owner          -- the card the preview belongs to
local ownerMod       -- the module it was built for (cards are reused)
local pending        -- the card waiting for SHOW_DELAY

local function T(text)
    if OxedHub.T then return OxedHub.T(text) end
    return text
end

local function HidePreview()
    owner, ownerMod = nil, nil
    if frame then frame:Hide() end
end

-- The same Hello for the same module every time, half of them each.
local function IsMale(mod)
    local id = tostring(mod and mod.id or "")
    local sum = 0
    for i = 1, #id do sum = sum + id:byte(i) end
    return sum % 2 == 1
end

local function AnimFor(mod)
    local custom = type(mod.preview) == "table" and mod.preview.anim
    if type(custom) == "table" and type(custom.path) == "string"
        and not (OxedHub.PackMissing and OxedHub.PackMissing(custom.path)) then
        return custom.path, tonumber(custom.frames) or 25, tonumber(custom.columns),
            tonumber(custom.rows), tonumber(custom.fps) or 24
    end
    return HELLO[IsMale(mod) and 2 or 1], 25, 5, 5, 24
end

local function StepsFor(mod)
    local list = {}
    local custom = type(mod.preview) == "table" and mod.preview.steps
    if type(custom) == "table" then
        for i = 1, math.min(MAX_STEPS, #custom) do
            if type(custom[i]) == "string" then list[#list + 1] = T(custom[i]) end
        end
    end
    if #list > 0 then return list end

    if mod._registered then
        if ModuleAPI:IsModuleEnabled(mod.id) then
            list[1] = T("It is on. Untick Enabled on the card to stop it.")
        else
            list[1] = T("Tick Enabled on the card to switch it on.")
        end
        if mod.OnOpen then
            list[2] = T("Click Open, or the icon, to show its window.")
        else
            list[2] = T("It then works on its own, with nothing to open.")
        end
    else
        list[1] = T("An addon OxedHub found installed.")
        list[2] = T("Switch it on or off in the game's AddOns list.")
    end
    return list
end

local function ShowStep(f, step)
    local cols, rows = f.cols, f.rows
    local col = step % cols
    local row = math.floor(step / cols)
    f.anim:SetTexCoord(col / cols, (col + 1) / cols, row / rows, (row + 1) / rows)
end

local function OnUpdate(self, elapsed)
    -- Closed the moment the mouse is off the card, the page is gone, the card
    -- now shows another module, or a fight has started.
    if not owner or owner.mod ~= ownerMod or not owner:IsVisible()
        or not owner:IsMouseOver() or InCombatLockdown() then
        HidePreview()
        return
    end
    self.animTime = self.animTime + elapsed
    if self.scene then
        -- A scene that errors is dropped for the Hello sheet, rather than
        -- throwing on every frame.
        local ok = pcall(ModuleAPI.PreviewSceneDraw, ModuleAPI, self.stage,
            self.scene, self.animTime, self.sceneState)
        if not ok then
            self.scene, self.sceneState = nil, nil
            pcall(ModuleAPI.PreviewSceneClear, ModuleAPI, self.stage)
            self.anim:Show()
        end
        return
    end
    local step = math.floor(self.animTime * self.fps) % self.frames
    if step ~= self.lastStep then
        self.lastStep = step
        ShowStep(self, step)
    end
end

local function Build()
    local f = CreateFrame("Frame", "OxedHubModulePreview", UIParent, "BackdropTemplate")
    f:SetFrameStrata("TOOLTIP")
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    f:SetWidth(WIDTH)
    f:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    f:Hide()

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(HEADER, HEADER)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PAD)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.title:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    -- The stage: a dark inset with the animation in the middle.
    local stage = CreateFrame("Frame", nil, f, "BackdropTemplate")
    stage:SetSize(WIDTH - 2 * PAD, ANIM_SIZE + 12)
    stage:SetPoint("TOP", f, "TOP", 0, -(PAD + HEADER + 10))
    stage:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets   = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    stage:SetBackdropColor(0, 0, 0, 0.55)
    stage:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
    -- Scenes slide things in from the sides: keep them inside the inset.
    if stage.SetClipsChildren then stage:SetClipsChildren(true) end
    f.stage = stage

    f.anim = stage:CreateTexture(nil, "ARTWORK")
    f.anim:SetSize(ANIM_SIZE, ANIM_SIZE)
    f.anim:SetPoint("CENTER", stage, "CENTER", 0, 0)

    f.steps = {}
    for i = 1, MAX_STEPS do
        local s = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        s:SetWidth(WIDTH - 2 * PAD)
        s:SetJustifyH("LEFT")
        s:SetJustifyV("TOP")
        f.steps[i] = s
    end

    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetWidth(WIDTH - 2 * PAD)
    f.hint:SetJustifyH("LEFT")

    f.animTime, f.fps, f.frames, f.cols, f.rows, f.lastStep = 0, 24, 25, 5, 5, -1
    f:SetScript("OnUpdate", OnUpdate)
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:SetScript("OnEvent", function() HidePreview() end)
    return f
end

-- Beside the card: to its right, or to its left when the right edge of the
-- screen is too close. Clamping keeps it on screen top and bottom.
local function Place(f, card)
    f:ClearAllPoints()
    local cardRight = (card:GetRight() or 0) * card:GetEffectiveScale()
    local screenRight = (UIParent:GetRight() or 0) * UIParent:GetEffectiveScale()
    local need = (f:GetWidth() + 8) * f:GetEffectiveScale()
    if cardRight + need <= screenRight then
        f:SetPoint("TOPLEFT", card, "TOPRIGHT", 6, 4)
    else
        f:SetPoint("TOPRIGHT", card, "TOPLEFT", -6, 4)
    end
end

local function Open(card)
    local mod = card.mod
    if not mod or InCombatLockdown() then return end
    frame = frame or Build()
    local f = frame

    f.icon:SetTexture(mod.icon or "Interface\\Icons\\inv_misc_questionmark")
    f.title:SetText(T(mod.name) or mod.id)

    local path, frames, cols, rows, fps = AnimFor(mod)
    cols = cols or math.ceil(math.sqrt(frames))
    rows = rows or cols
    if cols < 1 then cols = 1 end
    if rows < 1 then rows = 1 end
    if frames < 1 then frames = 1 end
    if fps < 1 then fps = 24 end
    f.anim:SetTexture(OxedHub.PackPath and OxedHub.PackPath(path) or path)
    f.cols, f.rows, f.frames, f.fps = cols, rows, frames, fps
    f.animTime, f.lastStep = 0, 0
    ShowStep(f, 0)

    -- The module's scene (ModulePreviewScenes.lua) in place of the Hello sheet.
    f.scene, f.sceneState = nil, nil
    local spec = ModuleAPI.PreviewSceneFor and ModuleAPI:PreviewSceneFor(mod)
    if spec then
        local ok, st = pcall(ModuleAPI.PreviewSceneSetup, ModuleAPI, f.stage, spec, mod)
        if ok and st then
            f.scene, f.sceneState = spec, st
            ok = pcall(ModuleAPI.PreviewSceneDraw, ModuleAPI, f.stage, spec, 0, st)
            if not ok then f.scene, f.sceneState = nil, nil end
        end
    end
    if f.scene then
        f.anim:Hide()
    else
        if ModuleAPI.PreviewSceneClear then pcall(ModuleAPI.PreviewSceneClear, ModuleAPI, f.stage) end
        f.anim:Show()
    end

    -- Steps under the stage, numbered in gold, then the options hint.
    local y = -(PAD + HEADER + 10 + f.stage:GetHeight() + 12)
    local list = StepsFor(mod)
    for i, s in ipairs(f.steps) do
        local text = list[i]
        if text then
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
            s:SetText("|cffffd100" .. i .. ".|r " .. text)
            s:Show()
            y = y - (s:GetStringHeight() or 14) - 6
        else
            s:Hide()
        end
    end
    if mod.OnOptionsShow then
        f.hint:ClearAllPoints()
        f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y - 4)
        f.hint:SetText("|cffffd100" .. T("Open options") .. ":|r " .. T("the gear at the card's top right"))
        f.hint:Show()
        y = y - 4 - (f.hint:GetStringHeight() or 12) - 4
    else
        f.hint:Hide()
    end
    f:SetHeight(-y + PAD - 4)

    owner, ownerMod = card, mod
    Place(f, card)
    f:Show()
end

-- Called from a card's OnEnter. Opens after a short pause, so sweeping the
-- mouse across the page does not flash a preview on every card it crosses.
function ModuleAPI:QueuePreview(card)
    if not card or InCombatLockdown() then return end
    if owner == card and frame and frame:IsShown() then return end
    pending = card
    C_Timer.After(SHOW_DELAY, function()
        if pending ~= card then return end
        pending = nil
        if InCombatLockdown() or not card:IsVisible() or not card:IsMouseOver() then return end
        local ok, err = pcall(Open, card)
        if not ok then
            HidePreview()
            if OxedHub.debug and OxedHub.Print then OxedHub.Print(tostring(err)) end
        end
    end)
end

function ModuleAPI:HidePreview()
    pending = nil
    HidePreview()
end
