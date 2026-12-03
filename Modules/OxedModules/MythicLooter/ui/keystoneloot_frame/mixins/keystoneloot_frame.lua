local AddonName, OxedHub = ...; local KeystoneLoot = OxedHub.MythicLooter; AddonName = "MythicLooter";

local DB = KeystoneLoot.DB;
local Favorites = KeystoneLoot.Favorites;
local Character = KeystoneLoot.Character;
local Voidcore = KeystoneLoot.Voidcore;
local RoleCheck = KeystoneLoot.RoleCheck;
local Keystone = KeystoneLoot.Keystone;
local Owned = KeystoneLoot.Owned;
local CopyPopup = KeystoneLoot.CopyPopup;
local L = KeystoneLoot.L;

local WEBSITE_URL = "keystoneloot.io";

local isResponsePaused = false;

OxMythicLooterFrameMixin = {};

function OxMythicLooterFrameMixin:OnLoad()
    self:RegisterEvent("PLAYER_ENTERING_WORLD");
    self:RegisterEvent("BONUS_ROLL_RESULT");
    self:RegisterEvent("LFG_ROLE_CHECK_SHOW");
    self:RegisterForDrag("LeftButton");

    CallbackRegistryMixin.OnLoad(self);
    TabSystemOwnerMixin.OnLoad(self);

    self:SetPortraitToAsset("Interface\\Icons\\INV_Relics_Hourglass_02");
    self:SetTitle(string.format(L['%s (%s Season %d)'], AddonName, KeystoneLoot.Config.expansionName, KeystoneLoot.Config.seasonNumber));

    -- No footer line: the tabs end at the window's edge.
    self.FooterText:SetText("");
    self.FooterText:Hide();
    self.FooterButton:Hide();

    table.insert(UISpecialFrames, self:GetName());
end

function OxMythicLooterFrameMixin:InitializeTabSystem()
    self:SetTabSystem(self.TabSystem);

    self.DungeonsFrame = CreateFrame("Frame", nil, self, "OxMythicLooterDungeonsFrameTemplate");
    self.DungeonsFrame:Init();
    self.dungeonsTabId = self:AddNamedTab(DUNGEONS, self.DungeonsFrame);

    self.RaidsFrame = CreateFrame("Frame", nil, self, "OxMythicLooterRaidsFrameTemplate");
    self.RaidsFrame:Init();
    self.raidsTabId = self:AddNamedTab(RAIDS, self.RaidsFrame);

    -- The party's keys (keys_tab.lua), for anyone who would rather not keep
    -- the Party Keystones list on screen.
    if (KeystoneLoot.KeysTab) then
        self.KeysFrame = KeystoneLoot.KeysTab.Create(self, self.DungeonsFrame);
        self.keysTabId = self:AddNamedTab("Keys", self.KeysFrame);
    end

    -- The player's own week (week_tab.lua): key, affixes, rating, vault.
    if (KeystoneLoot.WeekTab) then
        self.WeekFrame = KeystoneLoot.WeekTab.Create(self, self.DungeonsFrame);
        self.weekTabId = self:AddNamedTab(OxedHub.T("This Week"), self.WeekFrame);
    end

    self:SetTab(self.dungeonsTabId);
end

function OxMythicLooterFrameMixin:OnEvent(event, ...)
    if (event == "ACTIVE_TALENT_GROUP_CHANGED") then
        self:SyncSpecFilter();
        return;
    elseif (event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "ITEM_DATA_LOAD_RESULT") then
        self:RefreshOwnedIcons();
        return;
    elseif (event == "BONUS_ROLL_RESULT") then
        local rewardType, rewardLink = ...;
        if (rewardType ~= "item" or not rewardLink) then
            return;
        end

        local itemId = tonumber(string.match(rewardLink, "item:(%d+)"));
        if (not itemId) then
            return;
        end

        Voidcore:OnBonusRoll(itemId);
        return;
    elseif (event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED") then
        Owned:ScanBank();
        self:RefreshOwnedIcons();
        return;
    elseif (event == "LFG_ROLE_CHECK_SHOW") then
        RoleCheck:OnRoleCheckShow();
        return;
    elseif (event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER" or event == "CHAT_MSG_GUILD") then
        if (not DB:Get("settings.keyCommand." .. event) or isResponsePaused) then
            return;
        end

        local msg = ...;
        if (not issecretvalue(msg) and string.match(string.lower(msg), "^!key")) then
            local link = Keystone:GetKeystoneItemLink();
            if (not link) then
                return;
            end

            local channel = event == "CHAT_MSG_GUILD" and "GUILD" or "PARTY";
            C_ChatInfo.SendChatMessage("[KeystoneLoot]: " .. link, channel);

            isResponsePaused = true;
            C_Timer.After(2, function()
                isResponsePaused = false;
            end);
        end
        return;
    end

    self:UnregisterEvent("PLAYER_ENTERING_WORLD");
    self:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED");
    self:RegisterEvent("CHAT_MSG_PARTY");
    self:RegisterEvent("CHAT_MSG_PARTY_LEADER");
    self:RegisterEvent("CHAT_MSG_GUILD");
    self:RegisterEvent("BANKFRAME_OPENED");
    self:RegisterEvent("BANKFRAME_CLOSED");

    DB:Init();
    Favorites:Init();

    self:InitSpecFilter();
    self:InitScale();
    self:InitOwnedCheck();

    self:InitializeTabSystem();

    self.ClassDropdown:Init();
    self.SlotDropdown:Init();
    self.ItemLevelDropdown:Init();
    self.CharacterDropdown:Init();
    self.SettingsDropdown:Init();
    self.CatalystFrame:Init();
    self.CustomItemFrame:Init();
    OxMythicLooterMinimapButton:Init();

    KeystoneLoot.APIInternal.SetReady();
end

function OxMythicLooterFrameMixin:SyncSpecFilter()
    local currentClassId = Character:GetCurrentClassId();

    if (DB:Get("filters.classId") == currentClassId) then
        DB:Set("filters.classId", currentClassId);
        DB:Set("filters.specId", Character:GetCurrentSpecId());
    end
end

function OxMythicLooterFrameMixin:InitOwnedCheck()
    DB:AddObserver("settings.ownedCheck", function()
        self:RefreshOwnedIcons();
    end);
end

function OxMythicLooterFrameMixin:InitScale()
    self:SetScale(DB:Get("settings.windowScale") / 100);

    DB:AddObserver("settings.windowScale", function(percent)
        self:SetScale(percent / 100);
    end);
end

function OxMythicLooterFrameMixin:InitSpecFilter()
    local currentClassId = Character:GetCurrentClassId();
    local currentSpecId = Character:GetCurrentSpecId();

    if (DB:Get("filters.classId") ~= currentClassId) then
        DB:Set("filters.classId", currentClassId);
        DB:Set("filters.specId", currentSpecId);
    elseif (DB:Get("filters.specId") ~= 0) then
        DB:Set("filters.specId", currentSpecId);
    end
end

function OxMythicLooterFrameMixin:SetTab(tabId)
    TabSystemOwnerMixin.SetTab(self, tabId);

    local tabName = self:GetTabName(tabId);
    -- The Keys and This Week tabs have no loot: the loot views and the
    -- filters keep the dungeons or raids they were on (they only know those two).
    local onKeys = (tabName == "keys" or tabName == "week");
    if (not onKeys) then
        DB:Set("ui.selectedTab", tabName);
    end

    -- The loot filters mean nothing on those tabs, and they sat under the
    -- Keys tab's Sync and Announce buttons.
    for _, dropdown in ipairs({ self.SlotDropdown, self.ClassDropdown, self.ItemLevelDropdown, self.CharacterDropdown }) do
        if (dropdown) then dropdown:SetShown(not onKeys); end
    end

    self:RefreshSize(tabId);
end

function OxMythicLooterFrameMixin:RefreshOwnedIcons()
    Owned:RefreshTracks();

    for _, Frame in ipairs({ self.DungeonsFrame, self.RaidsFrame, self.CatalystFrame, self.CustomItemFrame }) do
        Frame:RefreshOwnedIcons();
    end
end

function OxMythicLooterFrameMixin:OnShow()
    PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN);

    self:RegisterEvent("BAG_UPDATE_DELAYED");
    self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED");
    self:RegisterEvent("ITEM_DATA_LOAD_RESULT");

    -- Past bonus rolls, once per character, from SimulationCraft's saved data
    -- when that addon is installed. Not in combat: it is retried next time.
    if (SimulationCraftDB and not DB:Get("simcImported") and not InCombatLockdown()) then
        Voidcore:ImportSimc();
        DB:Set("simcImported", true);
    end

    self:RefreshOwnedIcons();
end

function OxMythicLooterFrameMixin:OnHide()
    PlaySound(SOUNDKIT.IG_QUEST_LOG_CLOSE);

    self:UnregisterEvent("BAG_UPDATE_DELAYED");
    self:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED");
    self:UnregisterEvent("ITEM_DATA_LOAD_RESULT");
end

function OxMythicLooterFrameMixin:OnDragStart()
    self:StartMoving();
    self:SetUserPlaced(true);
end

function OxMythicLooterFrameMixin:OnDragStop()
    self:StopMovingOrSizing();
end

-- ⚠ The window holds secure teleport buttons, which makes it protected:
-- resizing it in combat is blocked (a spec change mid-fight did it). The
-- size waits for the fight to end.
local sizeAfterCombat = CreateFrame("Frame");

function OxMythicLooterFrameMixin:RefreshSize(tabId)
    if (InCombatLockdown()) then
        sizeAfterCombat.tabId = tabId;
        sizeAfterCombat:RegisterEvent("PLAYER_REGEN_ENABLED");
        sizeAfterCombat:SetScript("OnEvent", function(watch)
            watch:UnregisterEvent("PLAYER_REGEN_ENABLED");
            self:RefreshSize(watch.tabId);
        end);
        return;
    end
    local Frame = self:GetElementsForTab(tabId)[1];
    -- The Keys and This Week tabs take the window's dungeons size, so
    -- switching to them does not make the window jump.
    if ((Frame == self.KeysFrame or Frame == self.WeekFrame) and self.DungeonsFrame) then
        Frame:SetSize(self.DungeonsFrame:GetSize());
    end
    -- This Week is taller than the Dungeons tab: it grows to what it needs.
    if (Frame == self.WeekFrame and Frame.neededHeight and Frame:GetHeight() < Frame.neededHeight) then
        Frame:SetHeight(Frame.neededHeight);
    end
    self:SetSize(Frame:GetSize());
end

function OxMythicLooterFrameMixin:GetTabName(tabId)
    if (tabId == self.dungeonsTabId) then
        return "dungeons";
    elseif (tabId == self.raidsTabId) then
        return "raids";
    elseif (self.keysTabId and tabId == self.keysTabId) then
        return "keys";
    elseif (self.weekTabId and tabId == self.weekTabId) then
        return "week";
    end

    return "dungeons"; -- Fallback
end
