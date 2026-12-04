-- Copyright (c) 2026 NeticSoul. Licensed under the MIT License; see LICENSE.
-- Rewritten from a base module contributed by PentSec, with thanks.

local addon = select(2, ...)
local L = addon.L

-- Retail's Map & Quest Log over the windowed map; nothing here writes what Blizzard's map reads.

local WorldMapModule = { initialized = false, applied = false }
addon.WorldMap = addon.WorldMap or {}
local WM = addon.WorldMap

if addon.RegisterModule then
    addon:RegisterModule("worldmap", WorldMapModule,
        L["World Map"],
        L["Retail-style world map with breadcrumb navigation and a quest log side panel"],
        { lifecyclePrefix = "WorldMap", loadOnce = true })
end

-- Retail's WorldMapFrame: 702x534 minimized, a 67px title band over a 697x465 canvas.
WM.SPACER_H = 67
WM.INSET_L, WM.INSET_R, WM.INSET_B = 2, 3, 2
WM.PANEL_W = 330
-- The UIPanel slot is (0,-104) and the corner art overhangs 13px; retail sits at (16,-116).
WM.FRAME_X, WM.FRAME_Y = 16, 12
WM.DETAIL_W, WM.DETAIL_H = 1002, 668
local WINDOWED_CANVAS_W = 697
local MIN_WINDOWED_SCALE, MAX_WINDOWED_SCALE = 0.6, 1.8
-- Minimal margin when maximized to full screen; legacy margins when maximizeFullscreen is off.
local FULL_MARGIN_X, FULL_MARGIN_Y = 6, 6
-- Kept clear of the action bars and the screen's right edge when maximizeFullscreen is off.
local MAX_BOTTOM_MARGIN, MAX_RIGHT_MARGIN = 96, 24
local MAP_REPLACERS = { "Mapster" }
local PORTRAIT = "Interface\\QuestFrame\\UI-QuestLog-BookIcon"
local ROCK = addon._dir .. "UI\\ui-background-rock"
-- Above canvas pins (WORLDMAP_POI_FRAMELEVEL + 102 = 202, pfQuest arrow = 255) in shared HIGH strata.
local BASE_LEVEL = 260

local function CP()
    return addon.CharacterPanel
end

local function loadedReplacer()
    for _, candidate in ipairs(MAP_REPLACERS) do
        if IsAddOnLoaded(candidate) then return candidate end
    end
end

-- Before login no replacer has loaded yet, so this asks whether one is going to.
local function replacerPending()
    for _, candidate in ipairs(MAP_REPLACERS) do
        local _, _, _, enabled, loadable = GetAddOnInfo(candidate)
        if enabled and loadable then return true end
    end
end

function WM:Config()
    return addon:GetModuleConfig("worldmap") or {}
end

function WM:Enabled()
    return addon:IsModuleEnabled("worldmap")
end

-- Booted, so the quest pick shown on the map is ours; its hooks stay until the reload.
function WM.IsApplied()
    return WorldMapModule.applied == true
end

-- The client's one "am I windowed" test, read and never written.
function WM.IsWindowed()
    return WORLDMAP_SETTINGS.size == WORLDMAP_WINDOWED_SIZE
end

-- Geometric, so the chrome answers for the canvas under it even though it takes no mouse itself.
function WM.CursorOverMap()
    if WM.border and WM.border:IsShown() then return WM.border:IsMouseOver() end
    return WorldMapFrame:IsMouseOver()
end

-- Overlays belong to the terrain view; Dalaran has none, its city and Underbelly are both floors.
function WM.OnTerrainFloor()
    local level = GetCurrentMapDungeonLevel()
    if DungeonUsesTerrainMap() then level = level - 1 end
    return level <= 0
end

-- WorldMap_OpenToQuest writes WorldMapFrame.blockWorldMapUpdate, re-read by its every WORLD_MAP_UPDATE.
function WM.OpenToQuest(questID)
    local shown = WorldMapFrame:IsShown()
    -- Only showing the map is protected; an open one moves freely in combat.
    if not questID or (InCombatLockdown() and not shown) then return false end
    -- Not a getter: it moves the map whatever it answers, so a quest it cannot place must not strand you.
    local before = (GetCurrentMapAreaID() or 0) - 1
    local area, floor = GetQuestWorldMapAreaID(questID)
    if area and area > 0 then
        SetMapByID(area)
        if floor and floor > 0 then SetDungeonMapLevel(floor) end
    elseif before > 0 then
        SetMapByID(before)
    end
    if not shown then ShowUIPanel(WorldMapFrame) end
    return true
end

-- ============================================================================
-- GEOMETRY
-- ============================================================================

local function isFullscreenMaximize()
    return WM:Config().maximizeFullscreen ~= false
end

local function getWindowedScale()
    local s = tonumber(WM:Config().windowedScale) or 1
    return math.max(MIN_WINDOWED_SCALE, math.min(MAX_WINDOWED_SCALE, s))
end

local function maxCanvasSize(fullScreen)
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local panel = WM.PanelShown() and WM.PANEL_W or 0
    local w, h
    if fullScreen then
        h = sh - FULL_MARGIN_Y * 2 - WM.SPACER_H - WM.INSET_B
        w = sw - FULL_MARGIN_X * 2 - WM.INSET_L - WM.INSET_R - panel
    else
        local top = -(UIParent:GetAttribute("TOP_OFFSET") or -104)
        h = sh - top - WM.FRAME_Y - WM.SPACER_H - WM.INSET_B - MAX_BOTTOM_MARGIN
        w = sw - WM.FRAME_X - WM.INSET_L - WM.INSET_R - panel - MAX_RIGHT_MARGIN
    end
    local scale = math.max(math.min(h / WM.DETAIL_H, w / WM.DETAIL_W), 0.4)
    return math.floor(WM.DETAIL_W * scale), math.floor(WM.DETAIL_H * scale)
end

local function canvasSize()
    if WM:Config().maximized then
        local full = isFullscreenMaximize()
        local mw, mh = maxCanvasSize(full)
        if not full and mw < WINDOWED_CANVAS_W then
            mw = WINDOWED_CANVAS_W
            mh = math.floor(WINDOWED_CANVAS_W * WM.DETAIL_H / WM.DETAIL_W + 0.5)
        end
        return mw, mh
    end
    local desiredW = math.floor(WINDOWED_CANVAS_W * getWindowedScale() + 0.5)
    local maxW = maxCanvasSize(true)
    local w = math.min(desiredW, maxW)
    return w, math.floor(w * WM.DETAIL_H / WM.DETAIL_W + 0.5)
end

-- Both passes write implicitly protected frames, so both are combat-deferred.
local canvasW, canvasH

local function scaleArrows(value)
    for _, name in ipairs({ "PlayerArrowFrame", "PlayerArrowEffectFrame" }) do
        local arrow = _G[name]
        if arrow then arrow:SetScale(value) end
    end
end

local function layoutCanvas()
    local f = WorldMapFrame
    local detail = WorldMapDetailFrame
    canvasW, canvasH = canvasSize()
    WM.canvasW, WM.canvasH = canvasW, canvasH
    local scale = canvasW / WM.DETAIL_W * (WM.zoom or 1)
    WM.canvasScale = scale
    -- WorldMapButton_OnUpdate multiplies POI and arrow offsets by this size; ours differs by it.
    WM.poiScale = scale / WORLDMAP_SETTINGS.size

    detail:SetScale(scale)
    detail:ClearAllPoints()
    if not (WM.LayoutZoom and WM.LayoutZoom()) then
        detail:SetPoint("TOPLEFT", f, "TOPLEFT", (WM.FRAME_X + WM.INSET_L) / scale, -(WM.FRAME_Y + WM.SPACER_H) / scale)
    end
    WorldMapButton:SetScale(scale)
    WorldMapBlobFrame:SetScale(scale)
    -- Blizzard recomputes the blob hit box when this is nil, which keeps the value secure.
    WorldMapBlobFrame.xRatio = nil
    -- The window's scale whatever it hangs off: zoom.lua moves it out from under the button.
    local area = WorldMapFrameAreaFrame
    area:SetScale(f:GetEffectiveScale() / area:GetParent():GetEffectiveScale())

    scaleArrows(WM.poiScale)
    if WM.RefreshPlayerArrow then WM.RefreshPlayerArrow() end
    if WM.SizeGroupPins then WM.SizeGroupPins() end
    if WM.RefreshPins then WM.RefreshPins() end
    if WM.RefreshMapPins then WM.RefreshMapPins() end
    if WM.RefreshBlobs then WM.RefreshBlobs() end
end

local function windowSize()
    local panel = WM.PanelShown() and WM.PANEL_W or 0
    return WM.INSET_L + canvasW + WM.INSET_R + panel, WM.SPACER_H + canvasH + WM.INSET_B
end

-- The chrome is ours and follows the panel at once; the frame under it is protected in combat.
local function layoutChrome()
    local w, h = windowSize()
    WM.border:SetSize(w, h)
    local panel = WM.PanelShown() and WM.PANEL_W or 0
    WM.spacer:SetPoint("BOTTOMRIGHT", WM.border, "TOPRIGHT", -(WM.INSET_R + panel), -WM.SPACER_H)
    local toggleOffset = WM.PanelShown() and (WM.INSET_R + panel + 5) or (WM.INSET_R + 22)
    WM.sideToggle:ClearAllPoints()
    WM.sideToggle:SetPoint("BOTTOMRIGHT", WM.border, "BOTTOMRIGHT", -toggleOffset, WM.INSET_B + 5)
    if WM.sideShadow then
        WM.sideShadow:ClearAllPoints()
        WM.sideShadow:SetPoint("BOTTOMRIGHT", WM.border, "BOTTOMRIGHT", -(WM.INSET_R + panel), WM.INSET_B)
    end
    if WM.OnLayout then WM.OnLayout() end
end

local function placeCentered(w, h)
    local f = WorldMapFrame
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local x = math.floor((sw - w) * 0.5 + 0.5) - WM.FRAME_X
    local y = -math.floor((sh - h) * 0.5 + 0.5) + WM.FRAME_Y
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
end

local function layoutWindow()
    local w, h = windowSize()
    WorldMapFrame:SetSize(WM.FRAME_X + w, WM.FRAME_Y + h)
    layoutChrome()
    if WM:Config().maximized and isFullscreenMaximize() and WORLDMAP_SETTINGS.advanced then
        placeCentered(w, h)
    end
end

function WM.Layout(canvasChanged)
    if not (WM.border and WM.IsWindowed()) then return end
    if InCombatLockdown() then
        addon.CombatQueue:Add("worldmap_layout", WM.Layout, canvasChanged or WM.canvasDirty)
        WM.canvasDirty = WM.canvasDirty or canvasChanged
        if canvasW and not WM.canvasDirty then layoutChrome() end
        return
    end
    WM.canvasDirty = nil
    if canvasChanged or not canvasW then layoutCanvas() end
    layoutWindow()
end

-- ============================================================================
-- CHROME
-- ============================================================================

-- Hidden parent rather than a swapped Show: that method taints every secure caller reaching it.
local holder = CreateFrame("Frame", "DragonUIWorldMapHolder", UIParent)
holder:Hide()

local RETIRED = {
    "WorldMapZoneMinimapDropDown", "WorldMapContinentDropDown", "WorldMapZoneDropDown",
    "WorldMapZoomOutButton", "WorldMapMagnifyingGlassButton", "WorldMapLevelDropDown",
    "WorldMapLevelUpButton", "WorldMapLevelDownButton", "WorldMapFrameSizeUpButton",
    "WorldMapFrameSizeDownButton", "WorldMapTrackQuest", "WorldMapTitleButton",
}

-- Parked here between filter-menu visits; only a real click on it runs its OnClick clean.
local function retirePermanently()
    if WorldMapQuestShowObjectives:GetParent() == holder then return end
    WorldMapQuestShowObjectives:SetParent(holder)
end

-- _NPCScan.Overlay anchors this toggle to the objectives box, so it lives in the filter menu too.
function WM.NPCScanToggle()
    local overlay = _NPCScan and _NPCScan.Overlay
    local module = overlay and overlay.Modules and overlay.Modules.List and overlay.Modules.List.WorldMap
    return module and module.Loaded and module.Toggle or nil
end

-- Past VARIABLES_LOADED: that handler reads GetChecked() into WatchFrame.showObjectives.
local function retireAfterLogin()
    if IsLoggedIn() then
        retirePermanently()
        return
    end
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("PLAYER_LOGIN")
    waiter:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        retirePermanently()
    end)
end

local function retireBlizzardWidgets()
    for _, name in ipairs(RETIRED) do
        _G[name]:SetParent(holder)
    end
    local npcScan = WM.NPCScanToggle()
    if npcScan then npcScan:SetParent(holder) end
    WorldMapFrameTitle:Hide()
    WorldMapFrameMiniBorderLeft:Hide()
    WorldMapFrameMiniBorderRight:Hide()
end

-- The client's fullscreen map still needs its own controls.
local function restoreBlizzardWidgets()
    for _, name in ipairs(RETIRED) do
        _G[name]:SetParent(WorldMapFrame)
    end
    local npcScan = WM.NPCScanToggle()
    if npcScan then
        npcScan:SetParent(WorldMapFrame)
        -- A menu loan sets its strata explicitly, which a new parent may not override.
        npcScan:SetFrameStrata(WorldMapFrame:GetFrameStrata())
    end
    WorldMapFrameTitle:Show()
end

-- The advanced map is a "center" panel the manager never re-anchors, so a drag keeps its spot.
local function savePosition()
    local f = WorldMapFrame
    WM:Config().position = { x = f:GetLeft(), y = f:GetTop() - UIParent:GetHeight() }
end

local HIGHER_STRATA = {
    DIALOG = true,
    FULLSCREEN_DIALOG = true,
    TOOLTIP = true,
}

local MAP_TOOLTIPS = {
    "WorldMapTooltip",
    "WorldMapCompareTooltip1",
    "WorldMapCompareTooltip2",
    "WorldMapCompareTooltip3",
}

local function ensureWindowedStrata()
    if not WM.IsWindowed() or InCombatLockdown() then return end
    local f = WorldMapFrame
    if f:GetFrameStrata() ~= "HIGH" then
        -- SetFrameStrata propagates to children; preserve tooltip/dialog children above HIGH.
        local saved = {}
        for _, child in ipairs({ f:GetChildren() }) do
            local s = child.GetFrameStrata and child:GetFrameStrata()
            if s and HIGHER_STRATA[s] then
                saved[child] = s
            end
        end
        f:SetFrameStrata("HIGH")
        for child, s in pairs(saved) do
            child:SetFrameStrata(s)
        end
    end
    for _, name in ipairs(MAP_TOOLTIPS) do
        local tip = _G[name]
        if tip and tip:GetFrameStrata() ~= "TOOLTIP" then
            tip:SetFrameStrata("TOOLTIP")
        end
    end
    if f.SetClampRectInsets then
        f:SetClampRectInsets(WM.FRAME_X, 0, -WM.FRAME_Y, 0)
    end
end

function WM.Place()
    -- Interface Options' Okay re-applies the advanced-map CVar, reaching here mid-combat via SetMiniMode.
    if InCombatLockdown() then
        addon.CombatQueue:Add("worldmap_place", WM.Place)
        return
    end
    local f = WorldMapFrame
    f:SetMovable(true)
    ensureWindowedStrata()
    if not WORLDMAP_SETTINGS.advanced then return end
    if WM:Config().maximized and isFullscreenMaximize() and canvasW then
        local w, h = windowSize()
        placeCentered(w, h)
        return
    end
    local position = WM:Config().position
    f:ClearAllPoints()
    if position then
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", position.x, position.y)
    else
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, UIParent:GetAttribute("TOP_OFFSET") or -104)
    end
end

local function buildChrome()
    local f = WorldMapFrame

    -- The stone sits at the map's own level so the detail frame draws over it.
    local ground = CreateFrame("Frame", "DragonUIWorldMapGround", f)
    ground:SetFrameLevel(f:GetFrameLevel())
    ground:EnableMouse(false)
    WM.ground = ground

    local border = CreateFrame("Frame", "DragonUIWorldMapBorder", f)
    border:SetFrameStrata("HIGH")
    border:SetFrameLevel(BASE_LEVEL)
    border:SetPoint("TOPLEFT", f, "TOPLEFT", WM.FRAME_X, -WM.FRAME_Y)
    border:EnableMouse(false)
    WM.border = border

    ground:SetPoint("TOPLEFT", border, "TOPLEFT", 2, -21)
    ground:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -2, 2)
    local rock = ground:CreateTexture(nil, "BACKGROUND")
    rock:SetTexture(ROCK, "REPEAT", "REPEAT")
    rock:SetHorizTile(true)
    rock:SetVertTile(true)
    rock:SetAllPoints(ground)

    DragonUI_NineSlice.ApplyLayout(border, DragonUI_NineSlice.GetLayout("PortraitFrameTemplateMinimizable"))

    -- Retail's TitleCanvasSpacerFrame: the band the breadcrumb lives in, stopping at the canvas.
    local spacer = CreateFrame("Frame", "DragonUIWorldMapSpacer", border)
    spacer:SetPoint("TOPLEFT", border, "TOPLEFT", WM.INSET_L, 0)
    spacer:SetFrameLevel(BASE_LEVEL + 1)
    spacer:EnableMouse(true)
    WM.spacer = spacer

    local separator = border:CreateTexture(nil, "BACKGROUND", nil, -5)
    separator:SetAtlasTexture("_UI-Frame-InnerTopTile")
    separator:SetHeight(3)
    separator:SetPoint("TOPLEFT", border, "TOPLEFT", WM.INSET_L, -(WM.SPACER_H - 4))
    separator:SetPoint("RIGHT", spacer, "RIGHT", 0, 0)

    -- ARTWORK, under the OVERLAY corner whose ring frames it. Square art shrinks to clear the ring.
    local portrait = border:CreateTexture(nil, "ARTWORK")
    portrait:SetTexture(PORTRAIT)
    portrait:SetSize(56, 56)
    -- The book does not fill its own art, so it hangs low unless lifted inside the ring.
    portrait:SetPoint("TOPLEFT", border, "TOPLEFT", -2, 7)

    local title = border:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", border, "TOP", 0, -5)
    title:SetText(L["Map & Quest Log"])
    WM.title = title

    -- The title band drags the window. The frame is protected, so never in combat.
    local titleBar = CreateFrame("Frame", "DragonUIWorldMapTitleBar", border)
    -- Over the spacer and the panel: at a shared level the spacer won, so only its right end dragged.
    titleBar:SetFrameLevel(BASE_LEVEL + 4)
    titleBar:SetPoint("TOPLEFT", border, "TOPLEFT", 58, -1)
    titleBar:SetPoint("TOPRIGHT", border, "TOPRIGHT", -52, -1)
    titleBar:SetHeight(20)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    local dragging, lastLeft, lastTop
    -- Blobs are rasterised where they were drawn, so they are redrawn wherever the window goes.
    local function follow()
        local left, top = f:GetLeft(), f:GetTop()
        if left == lastLeft and top == lastTop then return end
        lastLeft, lastTop = left, top
        if WM.RedrawBlobs then WM.RedrawBlobs() end
    end
    local function drop()
        if not dragging then return end
        dragging = nil
        titleBar:SetScript("OnUpdate", nil)
        f:StopMovingOrSizing()
        if not (WM:Config().maximized and isFullscreenMaximize()) then
            savePosition()
        end
        -- Blizzard recomputes the blob hit box when this is nil.
        WorldMapBlobFrame.xRatio = nil
        if WM.RefreshBlobs then WM.RefreshBlobs() end
    end
    titleBar:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        dragging = true
        lastLeft, lastTop = f:GetLeft(), f:GetTop()
        titleBar:SetScript("OnUpdate", follow)
        f:StartMoving()
    end)
    titleBar:SetScript("OnDragStop", function()
        addon:SafeExecute("worldmap", "drop", drop)
    end)
    -- The client keeps moving the window in combat but refuses the stop, so drop it before lockdown.
    titleBar:RegisterEvent("PLAYER_REGEN_DISABLED")
    titleBar:SetScript("OnEvent", function()
        if dragging then addon:SafeExecute("worldmap", "drop", drop) end
    end)

    -- Textures only: the close button's secure OnClick is what closes the map in combat.
    local close = WorldMapFrameCloseButton
    close:SetFrameStrata("HIGH")
    close:SetFrameLevel(BASE_LEVEL + 5)
    CP().ModernizeCloseButton(close, border, 1, 0)

    WM.maxMin = WM.BuildMaxMinButton(border, close)
    WM.sideToggle = WM.BuildSideToggle(border)
    WM.resizeGrip = WM.BuildResizeGrip(border)
end

local function chromeAlpha(opacity)
    local alpha = 0.5 + (1 - (opacity or 0)) * 0.5
    WM.border:SetAlpha(alpha)
    WM.ground:SetAlpha(alpha)
end

-- ============================================================================
-- CONTROLS
-- ============================================================================

local sizeNotifyQueued
local function notifySizeOptions()
    addon.core:SendMessage("DRAGONUI_WINDOW_SETTING_CHANGED", "worldmap")
end

local function queueSizeNotify()
    if sizeNotifyQueued then return end
    sizeNotifyQueued = true
    addon:After(0.2, function()
        sizeNotifyQueued = nil
        notifySizeOptions()
    end)
end

local function formatPercent(value)
    return math.floor(value * 100 + 0.5) .. "%"
end

local function setButtonState(button, atlas)
    button:GetNormalTexture():SetAtlasTexture(atlas)
    button:GetPushedTexture():SetAtlasTexture(atlas .. "-pressed")
    button:GetDisabledTexture():SetAtlasTexture(atlas .. "-disabled")
end

function WM.BuildMaxMinButton(border, close)
    local button = CreateFrame("Button", "DragonUIWorldMapMaximizeButton", border)
    button:SetSize(24, 24)
    button:SetPoint("RIGHT", close, "LEFT", -1, 0)
    button:SetFrameLevel(BASE_LEVEL + 5)
    button:SetNormalTexture(ROCK)
    button:SetPushedTexture(ROCK)
    button:SetDisabledTexture(ROCK)
    button:SetHighlightTexture(ROCK)
    button:GetHighlightTexture():SetAtlasTexture("redbutton-highlight")
    button:GetHighlightTexture():SetBlendMode("ADD")

    function button:Refresh()
        setButtonState(self, WM:Config().maximized and "redbutton-condense" or "redbutton-expand")
    end
    button:SetScript("OnClick", function()
        -- Rescaling the canvas writes the protected blob frame; the client refuses that in combat.
        if InCombatLockdown() then
            UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.1, 0.1, 1.0)
            return
        end
        WM:Config().maximized = not WM:Config().maximized
        button:Refresh()
        WM.Layout(true)
        if not WM:Config().maximized then
            WM.Place()
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(WM:Config().maximized and MINIMIZE or L["Maximize"])
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Refresh()
    return button
end

function WM.BuildSideToggle(border)
    local button = CreateFrame("Button", "DragonUIWorldMapQuestLogToggle", border)
    button:SetSize(32, 32)
    button:SetFrameLevel(BASE_LEVEL + 5)
    button:SetNormalTexture(ROCK)
    button:SetPushedTexture(ROCK)
    button:SetHighlightTexture(ROCK)
    button:GetHighlightTexture():SetBlendMode("ADD")

    -- On the frame like its left twin, not the button: the button's level put it over the bottom rail.
    local shadow = border:CreateTexture(nil, "ARTWORK")
    shadow:SetAtlasTexture("mapcornershadow-right", true)
    shadow:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -WM.INSET_R, WM.INSET_B)
    WM.sideShadow = shadow

    -- No highlight cell in the sheet, so the arrow brightens itself and follows the pressed art.
    function button:SetHighlightArt(pressed)
        local state = WM.PanelShown() and "hide" or "show"
        self:GetHighlightTexture():SetAtlasTexture("questcollapse-" .. state .. (pressed and "-down" or "-up"))
    end

    function button:Refresh()
        local state = WM.PanelShown() and "hide" or "show"
        self:GetNormalTexture():SetAtlasTexture("questcollapse-" .. state .. "-up")
        self:GetPushedTexture():SetAtlasTexture("questcollapse-" .. state .. "-down")
        self:SetHighlightArt(false)
    end
    button:SetScript("OnMouseDown", function(self) self:SetHighlightArt(true) end)
    button:SetScript("OnMouseUp", function(self) self:SetHighlightArt(false) end)
    button:SetScript("OnClick", function()
        WM.SetPanelShown(not WM.PanelShown())
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(WM.PanelShown() and L["Hide Quest Log"] or L["Show Quest Log"])
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Refresh()
    return button
end

function WM.BuildResizeGrip(border)
    local grip = CreateFrame("Button", "DragonUIWorldMapResizeGrip", border)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(BASE_LEVEL + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:EnableMouse(true)

    local resizing, startX, startY, startW, uiScale
    local aspect = WM.DETAIL_W / WM.DETAIL_H

    local function stopResize()
        if not resizing then return end
        resizing = nil
        grip:SetScript("OnUpdate", nil)
        if not InCombatLockdown() then
            WorldMapBlobFrame.xRatio = nil
            if WM.RefreshBlobs then WM.RefreshBlobs() end
        end
        notifySizeOptions()
        addon.Menu.Refresh()
    end

    local function updateResize()
        if InCombatLockdown() or not IsMouseButtonDown("LeftButton") then
            stopResize()
            return
        end
        local cx, cy = GetCursorPosition()
        local dx = (cx - startX) / uiScale
        local dy = (startY - cy) / uiScale
        local deltaW = (math.abs(dx) >= math.abs(dy * aspect)) and dx or (dy * aspect)
        local maxW = maxCanvasSize(true)
        local minW = math.floor(WINDOWED_CANVAS_W * MIN_WINDOWED_SCALE + 0.5)
        local targetW = math.max(minW, math.min(maxW, math.floor(startW + deltaW + 0.5)))
        if targetW == canvasW then return end
        local newScale = math.max(MIN_WINDOWED_SCALE, math.min(MAX_WINDOWED_SCALE, targetW / WINDOWED_CANVAS_W))
        WM:Config().windowedScale = math.floor(newScale * 100 + 0.5) / 100
        WM.Layout(true)
        if WM.RedrawBlobs then WM.RedrawBlobs() end
    end

    grip:SetScript("OnMouseDown", function(_, button)
        if not WM.IsWindowed() then return end
        if InCombatLockdown() then
            UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.1, 0.1, 1.0)
            return
        end
        if button == "RightButton" then
            WM:Config().maximized = false
            WM:Config().windowedScale = 1
            if WM.maxMin and WM.maxMin.Refresh then WM.maxMin:Refresh() end
            WM.Layout(true)
            WM.Place()
            notifySizeOptions()
            addon.Menu.Refresh()
            return
        end
        if button ~= "LeftButton" then return end
        -- Dragging the grip from maximized mode seamlessly switches to custom windowed sizing without jumping.
        if WM:Config().maximized then
            local f = WorldMapFrame
            local left, top = f:GetLeft(), f:GetTop()
            WM:Config().maximized = false
            WM:Config().windowedScale = math.max(MIN_WINDOWED_SCALE,
                math.min(MAX_WINDOWED_SCALE, math.floor((canvasW / WINDOWED_CANVAS_W) * 100 + 0.5) / 100))
            if left and top then
                WM:Config().position = { x = left, y = top - UIParent:GetHeight() }
            end
            if WM.maxMin and WM.maxMin.Refresh then WM.maxMin:Refresh() end
        end
        resizing = true
        startX, startY = GetCursorPosition()
        startW = canvasW or WINDOWED_CANVAS_W
        uiScale = UIParent:GetEffectiveScale()
        grip:SetScript("OnUpdate", updateResize)
    end)

    grip:SetScript("OnMouseUp", stopResize)
    grip:SetScript("OnHide", stopResize)
    grip:RegisterEvent("PLAYER_REGEN_DISABLED")
    grip:SetScript("OnEvent", stopResize)

    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Resize Map"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag to resize. Right-click to reset."], 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return grip
end

function WM.RefreshSize()
    if not WM.border or not WM.IsWindowed() then return end
    if WM.maxMin and WM.maxMin.Refresh then WM.maxMin:Refresh() end
    WM.Layout(true)
    if not (WM:Config().maximized and isFullscreenMaximize()) then
        WM.Place()
    end
end

function WM.AddSizeEntries(entries)
    entries[#entries + 1] = { isDivider = true }
    entries[#entries + 1] = {
        text = L["Maximize to Full Screen"],
        checked = isFullscreenMaximize,
        keepShown = true,
        func = function()
            WM:Config().maximizeFullscreen = not isFullscreenMaximize()
            WM.RefreshSize()
            notifySizeOptions()
        end,
    }
    entries[#entries + 1] = {
        text = L["Windowed Map Scale"],
        slider = {
            min = MIN_WINDOWED_SCALE, max = MAX_WINDOWED_SCALE, step = 0.05, format = formatPercent,
            get = getWindowedScale,
            set = function(value)
                if InCombatLockdown() then
                    UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.1, 0.1, 1.0)
                    return
                end
                WM:Config().windowedScale = value
                if WM:Config().maximized then
                    WM:Config().maximized = false
                    if WM.maxMin and WM.maxMin.Refresh then WM.maxMin:Refresh() end
                    WM.Place()
                end
                WM.Layout(true)
                queueSizeNotify()
            end,
        },
    }
end

function WM.PanelShown()
    return WM:Config().questLog ~= false
end

-- The panel is ours and shows at once; the window width it needs is the protected part.
function WM.SetPanelShown(shown)
    -- Maximized, the canvas is sized around the panel, and the canvas is protected in combat.
    if WM:Config().maximized and InCombatLockdown() then
        UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.1, 0.1, 1.0)
        return
    end
    WM:Config().questLog = shown and true or false
    WM.sideToggle:Refresh()
    if WM.SetQuestLogShown then WM.SetQuestLogShown(shown) end
    WM.Layout(WM:Config().maximized or (not InCombatLockdown() and getWindowedScale() > 1))
end

-- ============================================================================
-- BLIZZARD SIZE MODES
-- ============================================================================

-- The size keybind still reaches Blizzard's fullscreen map, where our chrome gets out of the way.
local function onWindowedChanged()
    -- Its release would hand lent widgets back to the parents they had before this switch.
    addon.Menu.Close()
    -- The clip is sized to the windowed canvas and would crop Blizzard's fullscreen map.
    if WM.ResetZoom then WM.ResetZoom() end
    local windowed = WM.IsWindowed()
    if windowed then
        WM.border:Show()
        WM.ground:Show()
        retireBlizzardWidgets()
        WM.Place()
        -- Both size toggles re-anchor the close button to the chrome they just showed.
        WorldMapFrameCloseButton:SetFrameStrata("HIGH")
        WorldMapFrameCloseButton:SetFrameLevel(WM.border:GetFrameLevel() + 5)
        WorldMapFrameCloseButton:ClearAllPoints()
        WorldMapFrameCloseButton:SetPoint("TOPRIGHT", WM.border, "TOPRIGHT", 1, 0)
        WM.Layout(true)
    else
        WM.border:Hide()
        WM.ground:Hide()
        if not InCombatLockdown() then
            WorldMapFrameCloseButton:SetFrameStrata(WorldMapFrame:GetFrameStrata())
        end
        -- Blizzard never touches this scale, so our canvas compensation would follow it into fullscreen.
        scaleArrows(1)
        -- No canvas layout runs fullscreen, so the pins take Blizzard's scale here.
        if WM.SizeGroupPins then WM.SizeGroupPins() end
        restoreBlizzardWidgets()
    end
    if WM.OnModeChanged then WM.OnModeChanged(windowed) end
end

local function installHooks()
    retireAfterLogin()
    hooksecurefunc("WorldMap_ToggleSizeUp", onWindowedChanged)
    hooksecurefunc("WorldMap_ToggleSizeDown", onWindowedChanged)
    -- Every windowed re-layout of Blizzard's runs through here and re-anchors the canvas.
    hooksecurefunc("WorldMapFrame_SetMiniMode", function()
        if WM.IsWindowed() then
            WM.Place()
            WM.Layout(true)
        end
    end)
    hooksecurefunc("WorldMapFrame_SetOpacity", chromeAlpha)
    WorldMapFrame:HookScript("OnShow", function()
        if WM.IsWindowed() and not InCombatLockdown() then
            ensureWindowedStrata()
            WorldMapFrame:Raise()
        end
    end)

    local function relayout()
        if WM.IsWindowed() then WM.Layout(true) end
    end
    local events = CreateFrame("Frame")
    events:RegisterEvent("DISPLAY_SIZE_CHANGED")
    events:RegisterEvent("UI_SCALE_CHANGED")
    events:SetScript("OnEvent", relayout)
    addon.core.RegisterMessage(WM, "DRAGONUI_UI_SCALE_CHANGED", relayout)
end

-- ============================================================================
-- BOOT
-- ============================================================================

-- Blizzard reads these once, at VARIABLES_LOADED, and toggles itself down there; later costs a reload.
local function prepareWindowedMode()
    if not GetCVarBool("miniWorldMap") then SetCVar("miniWorldMap", 1) end
    if not GetCVarBool("advancedWorldMap") then SetCVar("advancedWorldMap", 1) end
end

local function boot()
    -- OnInitialize refreshes every module at our own ADDON_LOADED, when addons after us are still
    -- unloaded and no map replacer would be seen. Only the CVars are worth doing that early.
    if not IsLoggedIn() then
        -- Mapster drops the map from UIPanelWindows, so a forced miniWorldMap breaks Blizzard's late toggle.
        if not replacerPending() then prepareWindowedMode() end
        return
    end
    if InCombatLockdown() then
        addon.CombatQueue:Add("worldmap_boot", boot)
        return
    end
    if WorldMapModule.initialized then return end
    WorldMapModule.initialized = true

    -- They reparent the same frame and drag it out of windowed mode on login; the two cannot share it.
    local replacer = loadedReplacer()
    if replacer then
        addon:Print(format(L["World map module disabled: %s replaces the same map frame."], replacer))
        return
    end

    prepareWindowedMode()

    buildChrome()
    installHooks()
    if WM.BuildNavBar then WM.BuildNavBar() end
    if WM.BuildPins then WM.BuildPins() end
    if WM.BuildQuestLog then WM.BuildQuestLog() end
    if WM.BuildFog then WM.BuildFog() end
    if WM.BuildMapPins then WM.BuildMapPins() end
    if WM.BuildCoords then WM.BuildCoords() end
    if WM.BuildPlayerArrow then WM.BuildPlayerArrow() end
    if WM.BuildGroupPins then WM.BuildGroupPins() end
    if WM.BuildFade then WM.BuildFade() end
    if WM.BuildZoom then WM.BuildZoom() end

    chromeAlpha(WORLDMAP_SETTINGS.opacity)
    onWindowedChanged()
    WorldMapModule.applied = true
end

function addon.ApplyWorldMapSystem()
    if WM:Enabled() and not WorldMapModule.applied then boot() end
end

function addon.RefreshWorldMapSystem()
    if not WorldMapModule.applied then
        addon.ApplyWorldMapSystem()
        return
    end
    WM.RefreshLandmarks()
    WM.RefreshFog()
    WM.RefreshMapPins()
    WM.RefreshNavBar()
    WM.RefreshZoneLabel()
    WM.RefreshCoords()
    WM.RefreshGroupPins()
    WM.RefreshFade()
    WM.RefreshSize()
end

-- Hooks and reparented widgets cannot be undone in-session, so a disable waits for the reload.
function addon.RestoreWorldMapSystem()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    addon.ApplyWorldMapSystem()
end)
