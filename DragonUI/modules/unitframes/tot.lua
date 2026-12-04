-- Copyright (c) 2026 NeticSoul. Licensed under the MIT License; see LICENSE.

--[[
  DragonUI - Target of Target (ToT)

  ToT-specific configuration passed to the UF.SmallFrame closure factory.
]]

local _, addon = ...
local UF = addon.UF

local UNIT = "targettarget"
local CVAR = "showTargetOfTarget"
local nativeFrame = TargetFrameToT
local frame = CreateFrame("Button", "DragonUIToTFrame", UIParent, "SecureUnitButtonTemplate")
-- Match TargetFrame's LOW strata so ToTBG on frame never draws over LOW-strata health/power bars.
frame:SetFrameStrata((TargetFrame and TargetFrame:GetFrameStrata()) or "LOW")
frame:SetFrameLevel(((TargetFrame and TargetFrame:GetFrameLevel()) or 1) + 4)
frame:SetSize(93, 47)
frame:SetAttribute("unit", UNIT)
frame:SetAttribute("*type1", "target")
frame:SetAttribute("*type2", "menu")
frame:RegisterForClicks("AnyUp")
frame.unit = UNIT
frame:SetScript("OnEnter", UnitFrame_OnEnter)
frame:SetScript("OnLeave", UnitFrame_OnLeave)
frame:Hide()

local function GetDisplayUnitName(unit)
    local raw = UnitName(unit)
    if not raw or raw == "" or UnitIsPlayer(unit) then
        return raw
    end
    local nl = _G.pfCoA and _G.pfCoA.nativeLocale
    if nl and type(nl.unitChineseName) == "function" then
        local zh = nl.unitChineseName(unit, raw)
        if zh and zh ~= "" then return zh end
    end
    local hm = _G.HM_pfQuest
    if hm and type(hm.UnitToCN) == "function" then
        local zh = hm:UnitToCN(raw)
        if zh and zh ~= "" then return zh end
    end
    return raw
end

-- Taint-free right-click menu (avoids Blizzard's protected SET_FOCUS popup).
local totDropdown
local RAID_ICON_TEX = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"

local function RaidIconString(index)
    local left = ((index - 1) % 4) * 16
    local top = math.floor((index - 1) / 4) * 16
    return string.format(
        "|T%s:16:16:0:0:64:64:%d:%d:%d:%d|t",
        RAID_ICON_TEX, left, left + 16, top, top + 16)
end

local function InitializeToTMenu(self, level)
    local unit = self.unit or UNIT
    if not UnitExists(unit) then return end
    level = level or 1

    if level == 1 then
        local title = UIDropDownMenu_CreateInfo()
        title.text = GetDisplayUnitName(unit) or UnitName(unit) or ""
        title.isTitle = true
        title.notCheckable = true
        UIDropDownMenu_AddButton(title, level)

        if UnitIsPlayer(unit) and not UnitIsUnit(unit, "player") and UnitIsFriend("player", unit) then
            local targetName = UnitName(unit)
            if targetName then
                local info = UIDropDownMenu_CreateInfo()
                info.text = WHISPER
                info.notCheckable = true
                info.func = function() ChatFrame_SendTell(targetName) end
                UIDropDownMenu_AddButton(info, level)

                info = UIDropDownMenu_CreateInfo()
                info.text = INVITE
                info.notCheckable = true
                info.func = function() InviteUnit(targetName) end
                UIDropDownMenu_AddButton(info, level)
            end

            local info = UIDropDownMenu_CreateInfo()
            info.text = TRADE
            info.notCheckable = true
            info.func = function() TradeUnit(unit) end
            UIDropDownMenu_AddButton(info, level)

            info = UIDropDownMenu_CreateInfo()
            info.text = FOLLOW
            info.notCheckable = true
            info.func = function() FollowUnit(unit) end
            UIDropDownMenu_AddButton(info, level)

            info = UIDropDownMenu_CreateInfo()
            info.text = INSPECT
            info.notCheckable = true
            info.func = function() InspectUnit(unit) end
            UIDropDownMenu_AddButton(info, level)
        end

        local raidInfo = UIDropDownMenu_CreateInfo()
        raidInfo.text = RAID_TARGET_ICON
        raidInfo.hasArrow = true
        raidInfo.notCheckable = true
        raidInfo.func = function() end
        UIDropDownMenu_AddButton(raidInfo, level)

        local cancelInfo = UIDropDownMenu_CreateInfo()
        cancelInfo.text = CANCEL
        cancelInfo.notCheckable = true
        cancelInfo.func = function() CloseDropDownMenus() end
        UIDropDownMenu_AddButton(cancelInfo, level)

    elseif level == 2 then
        for i = 1, 8 do
            local info = UIDropDownMenu_CreateInfo()
            info.text = RaidIconString(i)
            info.notCheckable = true
            info.func = function() SetRaidTargetIcon(unit, i) end
            UIDropDownMenu_AddButton(info, level)
        end

        local info = UIDropDownMenu_CreateInfo()
        info.text = RAID_TARGET_NONE
        info.notCheckable = true
        info.func = function() SetRaidTargetIcon(unit, 0) end
        UIDropDownMenu_AddButton(info, level)
    end
end

frame.menu = function(self, unit)
    if not UnitExists(unit or UNIT) then return end
    if not totDropdown then
        totDropdown = CreateFrame("Frame", "DragonUIToTDropdown", UIParent, "UIDropDownMenuTemplate")
        totDropdown:SetID(1)
        UIDropDownMenu_Initialize(totDropdown, InitializeToTMenu, "MENU")
    end
    totDropdown.unit = unit or UNIT
    ToggleDropDownMenu(1, nil, totDropdown, "cursor")
end

local portrait = frame:CreateTexture(nil, "ARTWORK")
portrait:SetSize(26, 26)
portrait:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)

local textures = UF.TEXTURES.smallStyle
local health = CreateFrame("StatusBar", nil, frame)
health:SetStatusBarTexture(textures.BAR_PREFIX .. "Health")
local power = CreateFrame("StatusBar", nil, frame)
power:SetStatusBarTexture(textures.BAR_PREFIX .. "Mana")
frame.healthbar, frame.manabar = health, power
frame.DragonUI_IndependentToT = true
local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
local dead = health:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dead:SetText(DEAD)

-- Debuffs (Blizzard's ToT showed up to 4, 2x2 to the right of the frame).
-- Plain (insecure) children, created before combat, so they are safe to update.
local DEBUFF_SIZE = 15
local debuffs = {}
for i = 1, 4 do
    local button = CreateFrame("Frame", nil, frame)
    button:SetSize(DEBUFF_SIZE, DEBUFF_SIZE)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.border = button:CreateTexture(nil, "OVERLAY")
    button.border:SetTexture("Interface\\Buttons\\UI-Debuff-Overlays")
    button.border:SetTexCoord(0.296875, 0.5703125, 0, 0.515625)
    button.border:SetPoint("TOPLEFT", -1, 1)
    button.border:SetPoint("BOTTOMRIGHT", 1, -1)
    button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    button.count:SetPoint("BOTTOMRIGHT", 2, -2)
    button:EnableMouse(true)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetUnitDebuff(UNIT, self.index)
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    debuffs[i] = button
end
debuffs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 120, 35)
debuffs[2]:SetPoint("LEFT", debuffs[1], "RIGHT", 2, 0)
debuffs[3]:SetPoint("TOP", debuffs[1], "BOTTOM", 0, -2)
debuffs[4]:SetPoint("LEFT", debuffs[3], "RIGHT", 2, 0)

local function UpdateDebuffs()
    for i = 1, 4 do
        local button = debuffs[i]
        local _, _, icon, count, debuffType = UnitDebuff(UNIT, i)
        if icon then
            button.index = i
            button.icon:SetTexture(icon)
            button.count:SetText((count and count > 1) and count or "")
            local color = DebuffTypeColor[debuffType or "none"] or DebuffTypeColor["none"]
            button.border:SetVertexColor(color.r, color.g, color.b)
            button:Show()
        else
            button:Hide()
        end
    end
end

local editorPreview = false
local activeRule
local ToTModule
local RefreshVisibility
local RefreshSelfTarget

local function UpdateUnitData()
    if not UnitExists(UNIT) then
        if editorPreview then
            for i = 1, 4 do debuffs[i]:Hide() end
            name:SetText(UnitName("player") or "ToT")
            dead:Hide()
            health:SetMinMaxValues(0, 100)
            health:SetValue(100)
            local hTex = health:GetStatusBarTexture()
            if hTex then
                local cfg = ToTModule and ToTModule.GetConfig and ToTModule.GetConfig()
                local clsColor = cfg and cfg.classcolor and UF.GetUnitClassColor("player") or nil
                local prefix = UF.IsCompact("tot") and UF.TEXTURES.compact.BAR_PREFIX or UF.TEXTURES.smallStyle.BAR_PREFIX
                hTex:SetTexture(prefix .. (clsColor and "Health-Status" or "Health"))
                hTex:SetTexCoord(0, 1, 0, 1)
                if clsColor then
                    hTex:SetVertexColor(clsColor.r, clsColor.g, clsColor.b)
                else
                    hTex:SetVertexColor(1, 1, 1)
                end
            end
            power:SetMinMaxValues(0, 100)
            power:SetValue(100)
            local pTex = power:GetStatusBarTexture()
            if pTex then
                local pType = UnitPowerType("player")
                local pName = UF.POWER_MAP[pType] or "Mana"
                local prefix = UF.IsCompact("tot") and UF.TEXTURES.compact.BAR_PREFIX or UF.TEXTURES.smallStyle.BAR_PREFIX
                pTex:SetTexture(prefix .. pName)
                pTex:SetTexCoord(0, 1, 0, 1)
                pTex:SetVertexColor(1, 1, 1)
            end
            power:Show()
            SetPortraitTexture(portrait, "player")
            return
        end
        name:SetText("")
        dead:Hide()
        health:SetValue(0)
        power:SetValue(0)
        for i = 1, 4 do debuffs[i]:Hide() end
        return
    end

    UpdateDebuffs()

    name:SetText(GetDisplayUnitName(UNIT))
    local isDead = UnitIsDeadOrGhost(UNIT)
    if isDead then dead:Show() else dead:Hide() end
    health:SetMinMaxValues(0, math.max(1, UnitHealthMax(UNIT)))
    health:SetValue(UnitHealth(UNIT))

    local powerType = UnitPowerType(UNIT)
    local maxPower = UnitPowerMax(UNIT, powerType)
    power:SetMinMaxValues(0, math.max(1, maxPower))
    power:SetValue(UnitPower(UNIT, powerType))
    if addon.RefreshIndependentToTLayers then addon.RefreshIndependentToTLayers(frame) end
    if maxPower > 0 then power:Show() else power:Hide() end

    local guid = UnitGUID(UNIT)
    if frame.DragonUI_UnitGUID ~= guid then
        frame.DragonUI_UnitGUID = guid
        SetPortraitTexture(portrait, UNIT)
        addon.TargetOfTarget.UpdateClassPortrait()
    end
end

ToTModule = UF.SmallFrame.Create({
    configKey         = "tot",
    unitToken         = UNIT,
    parentUnit        = "target",
    unitEvent         = "PLAYER_TARGET_CHANGED",
    unitTargetFilters = {"target"},
    secureVisibility  = true,
    namePrefix        = "ToT",
    frames = {
        main      = frame,
        healthBar = health,
        manaBar   = power,
        portrait  = portrait,
        nameText  = name,
        deadText  = dead,
        parent    = TargetFrame,
    },
    defaultAnchor       = "BOTTOMRIGHT",
    defaultAnchorParent = "BOTTOMRIGHT",
    defaultX            = -35,
    defaultY            = -30,
    cvar                = CVAR,
    onShowTest = function()
        editorPreview = true
        if not InCombatLockdown() then
            if UnregisterStateDriver then UnregisterStateDriver(frame, "visibility") end
            activeRule = nil
            frame:Show()
            frame:SetAlpha(1)
        end
        if RefreshSelfTarget then RefreshSelfTarget() end
        UpdateUnitData()
    end,
    onHideTest = function()
        editorPreview = false
        activeRule = nil
        if RefreshVisibility then RefreshVisibility() end
        if RefreshSelfTarget then RefreshSelfTarget() end
        if frame:IsShown() then UpdateUnitData() end
    end,
})

-- The parent frame can also invoke the native updater. Give that updater
-- a parent without a real unit and keep the retired button out of hit testing.
local nativeParking = CreateFrame("Frame")
nativeParking.unit = "none"
nativeParking:Hide()

local function DisableNativeToT()
    if not nativeFrame or nativeFrame.DragonUI_ToTReplaced then return end
    nativeFrame:UnregisterAllEvents()
    nativeFrame:SetScript("OnUpdate", nil)
    nativeFrame:SetAlpha(0)
    nativeFrame:EnableMouse(false)
    nativeFrame:SetParent(nativeParking)
    nativeFrame:Hide()
    nativeFrame.DragonUI_ToTReplaced = true
end

-- Arden visibility modes: raid, party, solo, either group, or always.
local MODE_CONDITIONS = {
    ["1"] = "group:raid",
    ["2"] = "group:party,nogroup:raid",
    ["3"] = "nogroup",
    ["4"] = "group",
}

local function BuildVisibilityRule()
    if editorPreview then
        return "show"
    end
    if not ToTModule.IsEnabled() or GetCVar(CVAR) == "0" or UnitIsUnit("target", "player") then
        return "hide"
    end
    local ok, cvarMode = pcall(GetCVar, "targetOfTargetMode")
    local mode = (ok and cvarMode) or _G.SHOW_TARGET_OF_TARGET_STATE or "5"
    local group = MODE_CONDITIONS[tostring(mode)]
    -- Blizzard also hides ToT while the target is dead.
    return "[target=target,dead] hide; [target=targettarget,exists"
        .. (group and ("," .. group) or "") .. "] show; hide"
end

RefreshVisibility = function()
    if InCombatLockdown() then return end
    DisableNativeToT()

    if editorPreview then
        if UnregisterStateDriver then UnregisterStateDriver(frame, "visibility") end
        activeRule = nil
        frame:Show()
        return
    end

    local rule = BuildVisibilityRule()
    if activeRule ~= rule then
        RegisterStateDriver(frame, "visibility", rule)
        activeRule = rule
    end
end

-- The target frame's aura rows make room beside a visible ToT (target.lua);
-- Blizzard used to re-lay them out from TargetofTarget_Update, now we do.
local function RelayoutTargetAuras()
    if addon.RelayoutTargetAurasForToT then
        addon.RelayoutTargetAurasForToT()
    end
end

RefreshSelfTarget = function()
    local hide = (not editorPreview) and UnitIsUnit("target", "player") and true or false
    if frame.DragonUI_SuppressAlpha == hide then return end
    frame.DragonUI_SuppressAlpha = hide
    frame:SetAlpha(hide and 0 or (TargetFrame and TargetFrame:GetAlpha() or 1))
    if addon.VisibilityFade then addon.VisibilityFade.Update("target") end
    RelayoutTargetAuras()
end

local elapsed = 0
frame:HookScript("OnShow", function()
    RefreshSelfTarget()
    UpdateUnitData()
    RelayoutTargetAuras()
end)
frame:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed < 0.15 then return end
    elapsed = 0
    UpdateUnitData()
end)
frame:HookScript("OnHide", function()
    frame.DragonUI_UnitGUID = nil
    RelayoutTargetAuras()
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UNIT_TARGET")
events:RegisterEvent("CVAR_UPDATE")
events:RegisterEvent("UNIT_PORTRAIT_UPDATE")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_PORTRAIT_UPDATE" then
        if unit == UNIT and frame:IsShown() then
            frame.DragonUI_UnitGUID = nil
            UpdateUnitData()
        end
    elseif event == "UNIT_TARGET" then
        if unit == "target" and frame:IsShown() then
            elapsed = 0
            UpdateUnitData()
        end
    else
        -- CVAR_UPDATE passes the option's global name (e.g. SHOW_TARGET_OF_TARGET),
        -- not the CVar name; RefreshVisibility only re-registers when the rule changes.
        if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            RefreshSelfTarget()
            if frame:IsShown() then
                elapsed = 0
                UpdateUnitData()
            end
        end
        RefreshVisibility()
    end
end)

local function RefreshToT()
    ToTModule.Refresh()
    RefreshVisibility()
    if frame:IsShown() then UpdateUnitData() end
end

-- Export public API (must match names used by DragonUI_Options/unitframes.lua)
addon.TargetOfTarget = {
    Refresh = RefreshToT,
    frame = frame,
    RefreshToTFrame = RefreshToT,
    Reset = ToTModule.Reset,
    anchor = ToTModule.anchor,
    UpdateClassPortrait = ToTModule.UpdateClassPortrait,
}

function addon:RefreshToTFrame()
    RefreshToT()
end


