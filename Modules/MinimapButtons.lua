local addonName, ns = ...

local frameFlags = {
    collectorVisHooked = setmetatable({}, { __mode = "k" }),
    collectorLeaveHooked = setmetatable({}, { __mode = "k" }),
    collectorHooked = setmetatable({}, { __mode = "k" }),
}

--[[
    Minimap button collector (Quality of Life).
    Gathers addon minimap icons into one movable X button.
    Settings live in XiusCoreDB.qol.minimapButtons.
]]

if type(XiusUI.modules.QoL) ~= "table" then
    XiusUI:RegisterModule("QoL", {})
end

local QOL = XiusUI.modules.QoL
local MB = {}
QOL.MinimapButtons = MB
XiusUI.modules.MinimapButtons = MB

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local next = next
local unpack = unpack
local floor = math.floor
local ceil = math.ceil
local min = math.min
local max = math.max
local lower = string.lower
local find = string.find
local match = string.match
local gmatch = string.gmatch
local format = string.format
local gsub = string.gsub
local sort = table.sort
local insert = table.insert
local remove = table.remove
local wipe = wipe or function(target)
    for key in pairs(target) do
        target[key] = nil
    end
end

local Layout = {
    FRAME_STRATA = "MEDIUM",
    FRAME_LEVEL = 7,
    EDGE_SIZE = 16,
    EDGE_INSET = 4,
    MAIN_DEFAULT = 44,
    MAIN_MIN = 32,
    MAIN_MAX = 52,
    LOGO_SIZE = 18,
    BUTTON_SPACING = 0,
}

local DIRECTIONS = {
    leftdown = true,
    leftup = true,
    rightdown = true,
    rightup = true,
    upleft = true,
    upright = true,
    downleft = true,
    downright = true,
}

local DEFAULT_WHITELIST = {}

local BUTTON_PATTERNS = {
    "^LibDBIcon10_",
    "MinimapButton",
    "MinimapFrame",
    "MinimapIcon",
    "[-_]Minimap[-_]",
    "Minimap$",
}

local PIN_PATTERNS = {
    "^HandyNotes",
    "^TomTom",
    "^HereBeDragons",
    "^Questie",
    "^GatherMate",
    "^pin",
    "^Pin",
    "Pin$",
    "^EasyFind",
}

local SKIP_PATTERNS = {
    "VehicleLeave",
    "LeaveVehicle",
    "EarlyLanding",
    "TaxiButton",
    "^MiniMapTaxi",
    "^MinimapTaxi",
    "^MinimapZoom",
}

local SKIP_NAMES = {
    XiusMinimapCollectorButton = true,
    XiusMinimapCollectorContainer = true,
    GameTimeFrame = true,
    MiniMapTracking = true,
    MiniMapMailFrame = true,
    MiniMapBattlefieldFrame = true,
    MiniMapWorldMapButton = true,
    MiniMapVoiceChatFrame = true,
    QueueStatusMinimapButton = true,
    QueueStatusButton = true,
    MiniMapLFGFrame = true,
    MiniMapInstanceDifficulty = true,
    GuildInstanceDifficulty = true,
    MiniMapChallengeMode = true,
    TimeManagerClockButton = true,
    MiniMapPing = true,
    MinimapBackdrop = true,
    MinimapCluster = true,
    MinimapZoneTextButton = true,
    MiniMapMailBorder = true,
    MiniMapTrackingButton = true,
    MinimapZoomIn = true,
    MinimapZoomOut = true,
    MainMenuBarVehicleLeaveButton = true,
    MiniMapTaxiButton = true,
    MinimapTaxiButton = true,
    TaxiEarlyLandingButton = true,
    AddonCompartmentFrame = true,
    ExpansionLandingPageMinimapButton = true,
    GarrisonLandingPageMinimapButton = true,
    QuestieFrameGroup = true,
    SimpleRoutesMinimapLayer = true,
}

local collected = {}
local collectedMap = {}
local hookedAnims = setmetatable({}, { __mode = "k" })
local originals = setmetatable({}, { __mode = "k" })

local mainButton
local container
local logo
local xMark
local created = false
local started = false
local collectQueued = false
local combatQueued = false
local firstTipShown = false
local innerOffset = Layout.EDGE_INSET
local outerOffset = -2
local draftName = ""

local function Hidden(value)
    return XiusUI and XiusUI.Hidden and XiusUI:Hidden(value)
end

local function PlainString(value, fallback)
    if XiusUI and XiusUI.ReadableString then
        return XiusUI:ReadableString(value, fallback)
    end
    if Hidden(value) or type(value) ~= "string" then
        return fallback or ""
    end
    return value
end

local function PlainNumber(value, fallback)
    if XiusUI and XiusUI.ReadableNumber then
        return XiusUI:ReadableNumber(value, fallback)
    end
    if Hidden(value) or type(value) ~= "number" then
        return fallback
    end
    return value
end

local function InFight()
    return InCombatLockdown and InCombatLockdown()
end

local function Print(msg, isError)
    if XiusUI and XiusUI.Print then
        XiusUI:Print(msg, isError)
        return
    end
    local prefix = "|cffFFD100Xius|r "
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(prefix .. tostring(msg or ""))
    end
end

local function PrintReload(msg)
    Print(msg)
    Print("This requires a /reload to take effect.")
end

local function CopyTable(src)
    local out = {}
    if type(src) ~= "table" then
        return out
    end
    for key, value in pairs(src) do
        if type(key) == "string" then
            out[key] = value and true or false
        end
    end
    return out
end

local function DefaultSettings()
    return {
        enabled = true,
        direction = "leftdown",
        autoClose = false,
        hideLogo = false,
        buttonsPerRow = 5,
        scale = 10,
        buttonScale = 10,
        hidecompartment = false,
        buttonsShown = false,
        position = nil,
        blacklist = {},
        whitelist = CopyTable(DEFAULT_WHITELIST),
    }
end

local function QoLRoot()
    if QOL and QOL.GetDB then
        return QOL:GetDB()
    end
    if XiusUI.CoreDB then
        XiusUI:CoreDB()
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    return XiusCoreDB.qol
end

local function EnsureSettings(db)
    local defaults = DefaultSettings()
    if type(db.minimapButtons) ~= "table" then
        db.minimapButtons = defaults
        return db.minimapButtons
    end
    local cfg = db.minimapButtons
    for key, value in pairs(defaults) do
        if cfg[key] == nil then
            if type(value) == "table" then
                cfg[key] = CopyTable(value)
            else
                cfg[key] = value
            end
        end
    end
    if type(cfg.blacklist) ~= "table" then
        cfg.blacklist = {}
    end
    if type(cfg.whitelist) ~= "table" then
        cfg.whitelist = CopyTable(DEFAULT_WHITELIST)
    end
    if not DIRECTIONS[cfg.direction] then
        cfg.direction = "leftdown"
    end
    cfg.buttonsPerRow = max(1, floor(PlainNumber(cfg.buttonsPerRow, 5) or 5))
    cfg.scale = max(1, floor(PlainNumber(cfg.scale, 10) or 10))
    cfg.buttonScale = max(1, floor(PlainNumber(cfg.buttonScale, 10) or 10))
    cfg.enabled = cfg.enabled ~= false
    cfg.autoClose = cfg.autoClose and true or false
    cfg.hideLogo = cfg.hideLogo and true or false
    cfg.hidecompartment = cfg.hidecompartment and true or false
    cfg.buttonsShown = cfg.buttonsShown and true or false
    return cfg
end

function MB:GetDB()
    return EnsureSettings(QoLRoot())
end

local function FrameName(frame)
    if type(frame) ~= "table" or not frame.GetName then
        return nil
    end
    local ok, name = pcall(frame.GetName, frame)
    if not ok then
        return nil
    end
    name = PlainString(name)
    if name == "" then
        return nil
    end
    return name
end

local function IsValidFrame(frame)
    if type(frame) ~= "table" or not frame.IsObjectType then
        return false
    end
    local ok, isFrame = pcall(frame.IsObjectType, frame, "Frame")
    return ok and isFrame and true or false
end

local function SortedKeys(map)
    local keys = {}
    if type(map) ~= "table" then
        return keys
    end
    for key in pairs(map) do
        if type(key) == "string" then
            insert(keys, key)
        end
    end
    sort(keys)
    return keys
end

local function FindKey(map, name)
    if type(map) ~= "table" or type(name) ~= "string" then
        return nil
    end
    if map[name] ~= nil then
        return name
    end
    local want = lower(name)
    for key in pairs(map) do
        if type(key) == "string" and lower(key) == want then
            return key
        end
    end
    return nil
end

local function IsBlacklisted(frame)
    local name = FrameName(frame)
    if not name then
        return false
    end
    local cfg = MB:GetDB()
    return cfg.blacklist[name] ~= nil or FindKey(cfg.blacklist, name) ~= nil
end

local function NameEndsWithNumber(name)
    return match(name, "%d$") ~= nil
end

local function MatchesAny(name, patterns)
    for i = 1, #patterns do
        if match(name, patterns[i]) then
            return true
        end
    end
    return false
end

local function IsSecureName(name)
    if not name or not issecurevariable then
        return false
    end
    local ok, secure = pcall(issecurevariable, _G, name)
    return ok and secure and true or false
end

local function IsButtonFrame(frame)
    if type(frame) ~= "table" or not frame.IsObjectType then
        return false
    end
    local okButton, isButton = pcall(frame.IsObjectType, frame, "Button")
    if okButton and isButton then
        return true
    end
    local okCheck, isCheck = pcall(frame.IsObjectType, frame, "CheckButton")
    return okCheck and isCheck and true or false
end

local function FrameParent(frame)
    if type(frame) ~= "table" or not frame.GetParent then
        return nil
    end
    local ok, parent = pcall(frame.GetParent, frame)
    if not ok or Hidden(parent) then
        return nil
    end
    return parent
end

local function LooksLikeMinimapButton(frame)
    local name = FrameName(frame)
    if not name or SKIP_NAMES[name] then
        return false
    end
    if not IsButtonFrame(frame) then
        return false
    end
    if IsSecureName(name) then
        return false
    end
    if NameEndsWithNumber(name) then
        return false
    end
    if MatchesAny(name, PIN_PATTERNS) then
        return false
    end
    if MatchesAny(name, SKIP_PATTERNS) then
        return false
    end
    if MatchesAny(name, BUTTON_PATTERNS) then
        return true
    end
    return FrameParent(frame) == Minimap
end

local function ShouldCollect(button)
    if collectedMap[button] ~= nil then
        return false
    end
    if not IsValidFrame(button) then
        return false
    end
    if IsBlacklisted(button) then
        return false
    end
    if button.IsForbidden then
        local ok, forbidden = pcall(button.IsForbidden, button)
        if ok and forbidden then
            return false
        end
    end
    if button.IsProtected then
        local ok, protected = pcall(button.IsProtected, button)
        if ok and protected then
            return false
        end
    end
    return LooksLikeMinimapButton(button)
end

local function SavePoints(frame)
    local points = {}
    local count = 1
    if frame.GetNumPoints then
        local ok, n = pcall(frame.GetNumPoints, frame)
        n = ok and PlainNumber(n, 1) or 1
        if n and n > 0 then
            count = n
        end
    end
    for i = 1, count do
        local ok, point, relativeTo, relativePoint, x, y = pcall(frame.GetPoint, frame, i)
        if ok then
            points[i] = {
                PlainString(point, "CENTER"),
                relativeTo,
                PlainString(relativePoint, "CENTER"),
                PlainNumber(x, 0) or 0,
                PlainNumber(y, 0) or 0,
            }
        end
    end
    return points
end

local function CallOriginal(button, method, ...)
    local saved = originals[button]
    local fn = saved and saved[method]
    if type(fn) == "function" then
        return pcall(fn, button, ...)
    end
    if UIParent and type(UIParent[method]) == "function" then
        return pcall(UIParent[method], button, ...)
    end
    return false
end

local function StopAnim(anim)
    if anim and anim.Stop then
        pcall(anim.Stop, anim)
    end
end

local function HookAnimations(button)
    if not button.GetAnimationGroups then
        return
    end
    local ok, groups = pcall(function()
        return { button:GetAnimationGroups() }
    end)
    if not ok or type(groups) ~= "table" then
        return
    end
    for i = 1, #groups do
        local group = groups[i]
        if group and not hookedAnims[group] then
            StopAnim(group)
            if hooksecurefunc then
                pcall(hooksecurefunc, group, "Play", StopAnim)
            end
            hookedAnims[group] = true
        end
    end
end

local function IsDescendant(parent, child)
    if parent == child then
        return true
    end
    if type(child) ~= "table" or not child.GetParent then
        return false
    end
    local ok, nextParent = pcall(child.GetParent, child)
    if not ok or not nextParent then
        return false
    end
    return IsDescendant(parent, nextParent)
end

local function MouseFrames()
    if GetMouseFoci then
        local ok, foci = pcall(GetMouseFoci)
        if ok and type(foci) == "table" then
            return foci
        end
    end
    if GetMouseFocus then
        local ok, focus = pcall(GetMouseFocus)
        if ok and focus then
            return { focus }
        end
    end
    return {}
end

local function HideButtons()
    local cfg = MB:GetDB()
    cfg.buttonsShown = false
    if container then
        container:Hide()
    end
end

local function CheckHover()
    local cfg = MB:GetDB()
    if not cfg.autoClose or not container or not container:IsShown() then
        return
    end
    local frames = MouseFrames()
    for i = 1, #frames do
        local frame = frames[i]
        if IsDescendant(container, frame) or IsDescendant(mainButton, frame) then
            return
        end
    end
    HideButtons()
end

local UpdateLayout

local function VisibilityChanged(frame)
    if collectedMap[frame] == nil then
        return
    end
    local shown = false
    if frame.IsShown then
        local ok, value = pcall(frame.IsShown, frame)
        shown = ok and value and true or false
    end
    if collectedMap[frame] ~= shown then
        collectedMap[frame] = shown
        if UpdateLayout then
            UpdateLayout()
        end
    end
end

local function FreezeButton(button)
    if originals[button] then
        return
    end
    local parent
    if button.GetParent then
        local ok, value = pcall(button.GetParent, button)
        if ok then
            parent = value
        end
    end
    local scale = 1
    if button.GetScale then
        local ok, value = pcall(button.GetScale, button)
        scale = ok and (PlainNumber(value, 1) or 1) or 1
    end
    local alpha = 1
    if button.GetAlpha then
        local ok, value = pcall(button.GetAlpha, button)
        alpha = ok and (PlainNumber(value, 1) or 1) or 1
    end
    originals[button] = {
        parent = parent,
        points = SavePoints(button),
        scale = scale,
        alpha = alpha,
        ClearAllPoints = button.ClearAllPoints,
        SetPoint = button.SetPoint,
        SetParent = button.SetParent,
        SetScale = button.SetScale,
        SetAlpha = button.SetAlpha,
        dragStart = button.GetScript and button:GetScript("OnDragStart") or nil,
        dragStop = button.GetScript and button:GetScript("OnDragStop") or nil,
    }
    local function nothing()
    end
    button.ClearAllPoints = nothing
    button.SetPoint = nothing
    button.SetParent = nothing
    button.SetScale = nothing
    button.SetAlpha = nothing
end

local function ThawButton(button)
    local saved = originals[button]
    if not saved then
        return
    end
    if saved.ClearAllPoints then
        button.ClearAllPoints = saved.ClearAllPoints
    end
    if saved.SetPoint then
        button.SetPoint = saved.SetPoint
    end
    if saved.SetParent then
        button.SetParent = saved.SetParent
    end
    if saved.SetScale then
        button.SetScale = saved.SetScale
    end
    if saved.SetAlpha then
        button.SetAlpha = saved.SetAlpha
    end
    if button.SetScript then
        pcall(button.SetScript, button, "OnDragStart", saved.dragStart)
        pcall(button.SetScript, button, "OnDragStop", saved.dragStop)
    end
    if saved.parent and button.SetParent then
        pcall(button.SetParent, button, saved.parent)
    end
    if button.ClearAllPoints then
        pcall(button.ClearAllPoints, button)
    end
    if saved.points and button.SetPoint then
        for i = 1, #saved.points do
            local point = saved.points[i]
            if point then
                pcall(button.SetPoint, button, point[1], point[2], point[3], point[4], point[5])
            end
        end
    end
    if saved.scale and button.SetScale then
        pcall(button.SetScale, button, saved.scale)
    end
    if saved.alpha and button.SetAlpha then
        pcall(button.SetAlpha, button, saved.alpha)
    end
    originals[button] = nil
end

local function CollectButton(button)
    if not container or not button then
        return
    end
    local cfg = MB:GetDB()
    FreezeButton(button)
    CallOriginal(button, "SetParent", container)
    if button.SetFrameStrata then
        pcall(button.SetFrameStrata, button, Layout.FRAME_STRATA)
    end
    if button.SetScript then
        pcall(button.SetScript, button, "OnDragStart", nil)
        pcall(button.SetScript, button, "OnDragStop", nil)
    end
    if button.SetIgnoreParentScale then
        pcall(button.SetIgnoreParentScale, button, false)
    end
    CallOriginal(button, "SetScale", (cfg.buttonScale or 10) / 10)
    CallOriginal(button, "SetAlpha", 1)
    if hooksecurefunc and not frameFlags.collectorVisHooked[button] then
        if type(button.Show) == "function" then
            pcall(hooksecurefunc, button, "Show", VisibilityChanged)
        end
        if type(button.Hide) == "function" then
            pcall(hooksecurefunc, button, "Hide", VisibilityChanged)
        end
        frameFlags.collectorVisHooked[button] = true
    end
    HookAnimations(button)
    if button.HookScript and not frameFlags.collectorLeaveHooked[button] then
        pcall(button.HookScript, button, "OnLeave", CheckHover)
        frameFlags.collectorLeaveHooked[button] = true
    end
    insert(collected, button)
    local shown = false
    if button.IsShown then
        local ok, value = pcall(button.IsShown, button)
        shown = ok and value and true or false
    end
    collectedMap[button] = shown
end

local function GetButtonByPath(path)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    local parent = _G
    for part in gmatch(path, "[^.]+") do
        if type(parent) ~= "table" then
            return nil
        end
        parent = parent[part]
    end
    return parent
end

local function CollectWhitelist()
    local cfg = MB:GetDB()
    for path in pairs(cfg.whitelist) do
        local button = GetButtonByPath(path)
        if IsValidFrame(button) and IsButtonFrame(button) and collectedMap[button] == nil and not IsBlacklisted(button) then
            CollectButton(button)
        end
    end
end

local function ScanMinimapChildren()
    if not Minimap or not Minimap.GetChildren then
        return
    end
    local ok, children = pcall(function()
        return { Minimap:GetChildren() }
    end)
    if not ok or type(children) ~= "table" then
        return
    end
    for i = 1, #children do
        local child = children[i]
        if ShouldCollect(child) then
            CollectButton(child)
        end
    end
end

local function SortCollected()
    sort(collected, function(a, b)
        return (FrameName(a) or "") < (FrameName(b) or "")
    end)
end

local function ButtonHasSize(frame)
    local width, height = 0, 0
    if frame and frame.GetWidth then
        local ok, value = pcall(frame.GetWidth, frame)
        width = ok and (PlainNumber(value, 0) or 0) or 0
    end
    if frame and frame.GetHeight then
        local ok, value = pcall(frame.GetHeight, frame)
        height = ok and (PlainNumber(value, 0) or 0) or 0
    end
    return width >= 8 and height >= 8
end

local function ShownButtons()
    local list = {}
    for i = 1, #collected do
        local button = collected[i]
        local shown = false
        if button and button.IsShown then
            local ok, value = pcall(button.IsShown, button)
            shown = ok and value and true or false
        end
        if shown and ButtonHasSize(button) and IsButtonFrame(button) then
            insert(list, button)
        end
    end
    return list
end

local function EffectiveSize(frame)
    local width, height, scale = 0, 0, 1
    if frame.GetWidth then
        local ok, value = pcall(frame.GetWidth, frame)
        width = ok and (PlainNumber(value, 0) or 0) or 0
    end
    if frame.GetHeight then
        local ok, value = pcall(frame.GetHeight, frame)
        height = ok and (PlainNumber(value, 0) or 0) or 0
    end
    if frame.GetScale then
        local ok, value = pcall(frame.GetScale, frame)
        scale = ok and (PlainNumber(value, 1) or 1) or 1
    end
    if scale <= 0 then
        scale = 1
    end
    return width * scale, height * scale
end

local function MaxButtonSize(list)
    local maxW, maxH = 0, 0
    for i = 1, #list do
        local w, h = EffectiveSize(list[i])
        maxW = max(maxW, w)
        maxH = max(maxH, h)
    end
    if maxW <= 0 then
        maxW = Layout.MAIN_MIN
    end
    if maxH <= 0 then
        maxH = Layout.MAIN_MIN
    end
    return maxW, maxH
end

local function AreaSize(buttonDim, count)
    local size = innerOffset * 2 + buttonDim
    if count > 1 then
        size = size + (count - 1) * (buttonDim + Layout.BUTTON_SPACING)
    end
    return size
end

local function EnforceMain(dimension)
    if dimension < Layout.MAIN_MIN or dimension > Layout.MAIN_MAX then
        return Layout.MAIN_DEFAULT
    end
    return dimension
end

local function IsVertical(direction)
    return direction == "upleft" or direction == "upright" or direction == "downleft" or direction == "downright"
end

local function ButtonOffset(buttonDim, index)
    return (buttonDim + Layout.BUTTON_SPACING) * index + innerOffset + buttonDim / 2
end

local function AnchorCollected(button, anchor, parentAnchor, x, y)
    local scale = 1
    if button.GetScale then
        local ok, value = pcall(button.GetScale, button)
        scale = ok and (PlainNumber(value, 1) or 1) or 1
    end
    if scale <= 0 then
        scale = 1
    end
    CallOriginal(button, "ClearAllPoints")
    CallOriginal(button, "SetPoint", anchor, container, parentAnchor, x / scale, y / scale)
end

UpdateLayout = function()
    if not mainButton or not container then
        return
    end
    local cfg = MB:GetDB()
    local direction = cfg.direction or "leftdown"
    local perRow = max(1, floor(cfg.buttonsPerRow or 5))
    local shown = ShownButtons()
    local count = #shown
    local buttonW, buttonH = MaxButtonSize(shown)
    local vertical = IsVertical(direction)
    local columns, rows
    if vertical then
        columns = ceil(max(count, 1) / perRow)
        rows = min(max(count, 1), perRow)
        if count == 0 then
            columns, rows = 1, 1
        end
    else
        columns = min(max(count, 1), perRow)
        rows = ceil(max(count, 1) / perRow)
        if count == 0 then
            columns, rows = 1, 1
        end
    end
    local areaW = AreaSize(buttonW, columns)
    local areaH = AreaSize(buttonH, rows)
    if vertical then
        local width = EnforceMain(AreaSize(buttonW, 1))
        mainButton:SetSize(width, width * 5 / 6)
    else
        local height = EnforceMain(AreaSize(buttonH, 1))
        mainButton:SetSize(height * 5 / 6, height)
    end
    container:SetSize(areaW, areaH)
    container:ClearAllPoints()
    if direction == "leftdown" then
        container:SetPoint("TOPRIGHT", mainButton, "TOPLEFT", -outerOffset, 0)
    elseif direction == "leftup" then
        container:SetPoint("BOTTOMRIGHT", mainButton, "BOTTOMLEFT", -outerOffset, 0)
    elseif direction == "rightdown" then
        container:SetPoint("TOPLEFT", mainButton, "TOPRIGHT", outerOffset, 0)
    elseif direction == "rightup" then
        container:SetPoint("BOTTOMLEFT", mainButton, "BOTTOMRIGHT", outerOffset, 0)
    elseif direction == "upleft" then
        container:SetPoint("BOTTOMRIGHT", mainButton, "TOPRIGHT", 0, outerOffset)
    elseif direction == "upright" then
        container:SetPoint("BOTTOMLEFT", mainButton, "TOPLEFT", 0, outerOffset)
    elseif direction == "downleft" then
        container:SetPoint("TOPRIGHT", mainButton, "BOTTOMRIGHT", 0, -outerOffset)
    else
        container:SetPoint("TOPLEFT", mainButton, "BOTTOMLEFT", 0, -outerOffset)
    end

    local row, column = 0, 0
    for i = 1, count do
        local button = shown[i]
        if column >= perRow then
            column = column - perRow
            row = row + 1
        end
        local x = ButtonOffset(buttonW, column)
        local y = ButtonOffset(buttonH, row)
        if direction == "leftdown" then
            AnchorCollected(button, "CENTER", "TOPRIGHT", -x, -y)
        elseif direction == "leftup" then
            AnchorCollected(button, "CENTER", "BOTTOMRIGHT", -x, y)
        elseif direction == "rightdown" then
            AnchorCollected(button, "CENTER", "TOPLEFT", x, -y)
        elseif direction == "rightup" then
            AnchorCollected(button, "CENTER", "BOTTOMLEFT", x, y)
        elseif direction == "upleft" then
            local vx = ButtonOffset(buttonW, row)
            local vy = ButtonOffset(buttonH, column)
            AnchorCollected(button, "CENTER", "BOTTOMRIGHT", -vx, vy)
        elseif direction == "upright" then
            local vx = ButtonOffset(buttonW, row)
            local vy = ButtonOffset(buttonH, column)
            AnchorCollected(button, "CENTER", "BOTTOMLEFT", vx, vy)
        elseif direction == "downleft" then
            local vx = ButtonOffset(buttonW, row)
            local vy = ButtonOffset(buttonH, column)
            AnchorCollected(button, "CENTER", "TOPRIGHT", -vx, -vy)
        else
            local vx = ButtonOffset(buttonW, row)
            local vy = ButtonOffset(buttonH, column)
            AnchorCollected(button, "CENTER", "TOPLEFT", vx, -vy)
        end
        column = column + 1
    end
end

local function ReleaseCollected(index)
    local button = collected[index]
    if not button then
        return
    end
    ThawButton(button)
    collectedMap[button] = nil
    remove(collected, index)
end

local function ReleaseIgnored()
    for i = #collected, 1, -1 do
        local button = collected[i]
        local name = FrameName(button)
        if IsBlacklisted(button) or not IsButtonFrame(button) or (name and SKIP_NAMES[name]) then
            ReleaseCollected(i)
        end
    end
end

local function CollectAll()
    if InFight() then
        combatQueued = true
        return
    end
    if not MB:IsActive() then
        return
    end
    ReleaseIgnored()
    local previous = #collected
    CollectWhitelist()
    ScanMinimapChildren()
    if #collected > previous then
        SortCollected()
    end
    UpdateLayout()
end

local pendingCollect = nil

local function QueueCollect(delay)
    local wait = delay or 0
    if collectQueued then
        if not pendingCollect or wait > pendingCollect then
            pendingCollect = wait
        end
        return
    end
    collectQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(wait, function()
            collectQueued = false
            CollectAll()
            if pendingCollect then
                local nextWait = pendingCollect
                pendingCollect = nil
                QueueCollect(nextWait)
            end
        end)
    else
        collectQueued = false
        CollectAll()
    end
end

local function ShowButtons()
    local cfg = MB:GetDB()
    for i = 1, #collected do
        local button = collected[i]
        HookAnimations(button)
        CallOriginal(button, "SetAlpha", 1)
        CallOriginal(button, "SetScale", (cfg.buttonScale or 10) / 10)
    end
    cfg.buttonsShown = true
    if container then
        container:Show()
    end
    UpdateLayout()
end

local function ToggleButtons()
    CollectAll()
    if container and container:IsShown() then
        HideButtons()
    else
        ShowButtons()
    end
end

local function StorePosition()
    if not mainButton then
        return
    end
    local ok, point, relativeTo, relativePoint, x, y = pcall(mainButton.GetPoint, mainButton, 1)
    if not ok then
        return
    end
    local cfg = MB:GetDB()
    local relativeName = "UIParent"
    if relativeTo and relativeTo.GetName then
        relativeName = FrameName(relativeTo) or "UIParent"
    end
    cfg.position = {
        PlainString(point, "CENTER"),
        relativeName,
        PlainString(relativePoint, "CENTER"),
        PlainNumber(x, 0) or 0,
        PlainNumber(y, 0) or 0,
    }
end

local function ApplyPosition()
    if not mainButton then
        return
    end
    local cfg = MB:GetDB()
    mainButton:ClearAllPoints()
    local pos = cfg.position
    if type(pos) == "table" and pos[1] then
        local relative = _G[pos[2]] or UIParent
        pcall(mainButton.SetPoint, mainButton, pos[1], relative, pos[3] or pos[1], pos[4] or 0, pos[5] or 0)
    else
        mainButton:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function ApplyScale()
    if not mainButton then
        return
    end
    local cfg = MB:GetDB()
    mainButton:SetScale((cfg.scale or 10) / 10)
end

local function ApplyButtonScale()
    local cfg = MB:GetDB()
    local scale = (cfg.buttonScale or 10) / 10
    for i = 1, #collected do
        CallOriginal(collected[i], "SetScale", scale)
    end
    UpdateLayout()
end

local function ApplyLogo()
    local cfg = MB:GetDB()
    if not xMark then
        return
    end
    if cfg.hideLogo then
        xMark:Hide()
        if logo then
            logo:Hide()
        end
    else
        xMark:Show()
        if logo then
            logo:Show()
        end
    end
end

local function ApplyBackdrop(frame, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA)
    if not frame then
        return
    end
    if frame.SetBackdrop then
        pcall(frame.SetBackdrop, frame, {
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = Layout.EDGE_SIZE,
            insets = { left = Layout.EDGE_INSET, right = Layout.EDGE_INSET, top = Layout.EDGE_INSET, bottom = Layout.EDGE_INSET },
        })
        pcall(frame.SetBackdropColor, frame, bgR, bgG, bgB, bgA)
        pcall(frame.SetBackdropBorderColor, frame, borderR, borderG, borderB, borderA)
    end
end

local function Accent()
    local media = XiusUI and XiusUI.Media
    if media and media.accent then
        return media.accent[1] or 1, media.accent[2] or 0.82, media.accent[3] or 0
    end
    return 1, 0.82, 0
end

local function ApplyDefaultSkin()
    innerOffset = Layout.EDGE_INSET
    outerOffset = -2
    local ar, ag, ab = Accent()
    ApplyBackdrop(mainButton, 0.06, 0.06, 0.08, 0.95, ar, ag, ab, 0.95)
    ApplyBackdrop(container, 0, 0, 0, 0.95, ar, ag, ab, 0.95)
    if xMark then
        xMark:SetTextColor(ar, ag, ab, 1)
    end
end

local function ApplySkin()
    ApplyDefaultSkin()
end

local function ShowTip(owner)
    if not GameTooltip or not owner then
        return
    end
    local ar, ag, ab = Accent()
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 0)
    GameTooltip:SetText("Xius Minimap Buttons", ar, ag, ab)
    GameTooltip:AddLine("Left-Click: Show or hide collected buttons", 1, 1, 1)
    GameTooltip:AddLine("Middle-Click or Alt-Click: Move this button", 1, 1, 1)
    if not MB:GetDB().position and not firstTipShown then
        GameTooltip:AddLine("Drag with middle mouse, or hold Alt and drag.", 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end

local function HideTip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

local function StopMoving()
    if not mainButton then
        return
    end
    mainButton:SetScript("OnMouseUp", nil)
    mainButton:SetMovable(false)
    mainButton:StopMovingOrSizing()
    StorePosition()
    firstTipShown = true
end

local function StartMoving()
    if not mainButton or InFight() then
        return
    end
    mainButton:SetMovable(true)
    mainButton:StartMoving()
    mainButton:SetScript("OnMouseUp", StopMoving)
end

local function CompartmentFrame()
    return _G.AddonCompartmentFrame
end

local function ApplyCompartment()
    local frame = CompartmentFrame()
    if not frame then
        return
    end
    local cfg = MB:GetDB()
    if not cfg.hidecompartment then
        if MB._hidCompartment then
            frame:Show()
            MB._hidCompartment = false
        end
        return
    end
    if MB:IsActive() then
        frame:Hide()
        MB._hidCompartment = true
    elseif MB._hidCompartment then
        frame:Show()
        MB._hidCompartment = false
    end
end

local function HookCompartment()
    local frame = CompartmentFrame()
    if not frame or frameFlags.collectorHooked[frame] then
        return
    end
    frameFlags.collectorHooked[frame] = true
    if frame.HookScript then
        frame:HookScript("OnShow", function(self)
            local cfg = MB:GetDB()
            if cfg.hidecompartment and MB:IsActive() then
                self:Hide()
            end
        end)
    end
end

local function CreateFrames()
    if created or not UIParent then
        return
    end
    created = true
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    mainButton = CreateFrame("Button", "XiusMinimapCollectorButton", UIParent, template)
    mainButton:SetFrameStrata(Layout.FRAME_STRATA)
    mainButton:SetFrameLevel(Layout.FRAME_LEVEL)
    mainButton:SetSize(Layout.MAIN_DEFAULT, Layout.MAIN_DEFAULT)
    mainButton:SetClampedToScreen(true)
    mainButton:RegisterForClicks("LeftButtonUp", "MiddleButtonUp")
    mainButton:EnableMouse(true)
    mainButton:Hide()

    container = CreateFrame("Frame", "XiusMinimapCollectorContainer", mainButton, template)
    container:SetFrameLevel(Layout.FRAME_LEVEL)
    container:Hide()
    container:SetScript("OnLeave", CheckHover)

    logo = mainButton:CreateTexture(nil, "ARTWORK")
    logo:SetSize(Layout.LOGO_SIZE, Layout.LOGO_SIZE)
    logo:SetPoint("CENTER", mainButton, "CENTER", 0, 0)
    logo:SetColorTexture(0, 0, 0, 0)

    xMark = mainButton:CreateFontString(nil, "OVERLAY")
    xMark:SetPoint("CENTER", mainButton, "CENTER", 0, 0)
    xMark:SetJustifyH("CENTER")
    xMark:SetJustifyV("MIDDLE")
    local media = XiusUI and XiusUI.Media
    if media and media.Font then
        media:Font(xMark, 20, media.accent, "OUTLINE")
    else
        pcall(xMark.SetFont, xMark, "Fonts\\FRIZQT__.TTF", 20, "OUTLINE")
    end
    xMark:SetText("X")
    xMark:SetShadowColor(0, 0, 0, 1)
    xMark:SetShadowOffset(1, -1)

    mainButton:SetScript("OnEnter", ShowTip)
    mainButton:SetScript("OnLeave", function()
        HideTip()
        CheckHover()
    end)
    mainButton:SetScript("OnMouseDown", function(_, button)
        if button == "MiddleButton" or (IsAltKeyDown and IsAltKeyDown()) then
            StartMoving()
        elseif button == "LeftButton" then
            ToggleButtons()
        end
    end)

    ApplySkin()
    ApplyPosition()
    ApplyScale()
    ApplyLogo()
end

local function RestoreAll()
    HideButtons()
    for i = 1, #collected do
        ThawButton(collected[i])
    end
    wipe(collected)
    wipe(collectedMap)
    if mainButton then
        mainButton:Hide()
    end
end

function MB:IsActive()
    local cfg = self:GetDB()
    return cfg.enabled and true or false
end

function MB:ToggleDrawer()
    if not self:IsActive() or not container or InFight() then
        return false
    end
    ToggleButtons()
end

function MB:Apply()
    local cfg = self:GetDB()
    CreateFrames()
    HookCompartment()
    if not self:IsActive() then
        if InFight() then
            combatQueued = true
            return
        end
        RestoreAll()
        ApplyCompartment()
        return
    end
    if InFight() then
        combatQueued = true
        return
    end
    ApplySkin()
    ApplyPosition()
    ApplyScale()
    ApplyLogo()
    ApplyButtonScale()
    ApplyCompartment()
    if mainButton then
        mainButton:Show()
    end
    if cfg.buttonsShown then
        ShowButtons()
    else
        HideButtons()
    end
    CollectAll()
end

function MB:ResetDefaults()
    local root = QoLRoot()
    root.minimapButtons = DefaultSettings()
    self:Apply()
end

function MB:ResetPosition()
    local cfg = self:GetDB()
    cfg.position = nil
    firstTipShown = false
    ApplyPosition()
    Print("Minimap button collector position reset to the center of the screen.")
end

function MB:ListButtons()
    if #collected > 0 then
        Print("Buttons currently being collected:")
        for i = 1, #collected do
            Print(FrameName(collected[i]) or "(unnamed)")
        end
    else
        Print("No buttons are currently being collected.")
    end
    local cfg = self:GetDB()
    local white = SortedKeys(cfg.whitelist)
    if #white > 0 then
        Print("Buttons currently being manually collected:")
        for i = 1, #white do
            Print(white[i])
        end
    end
    local black = SortedKeys(cfg.blacklist)
    if #black > 0 then
        Print("Buttons currently being ignored:")
        for i = 1, #black do
            Print(black[i])
        end
    end
end

local function FindFrameInParent(parent, name)
    if type(parent) ~= "table" then
        return {}, {}
    end
    if parent[name] ~= nil and type(parent[name]) == "table" then
        return { parent[name] }, { name }
    end
    local matches, keys = {}, {}
    local want = lower(name)
    for key, child in pairs(parent) do
        if type(key) == "string" and type(child) == "table" and find(lower(key), want, 1, true) then
            insert(matches, child)
            insert(keys, key)
        end
    end
    return matches, keys
end

function MB:SearchButton(name)
    if type(name) ~= "string" or name == "" then
        return {}, nil, {}
    end
    local parent = _G
    local matches, keys, path
    for part in gmatch(name, "[^.]+") do
        matches, keys = FindFrameInParent(parent, part)
        if #matches == 0 or #matches > 1 then
            return matches, path, keys
        end
        parent = matches[1]
        path = path and (path .. "." .. keys[1]) or keys[1]
    end
    return matches, path, keys
end

local function FoundPaths(path, keys)
    local results = {}
    for i = 1, #keys do
        insert(results, path and (path .. "." .. keys[i]) or keys[i])
    end
    return results
end

function MB:IncludeButton(name)
    name = PlainString(name)
    if name == "" then
        Print("Please add a button name.", true)
        return false
    end
    local matches, path, keys = self:SearchButton(name)
    local cfg = self:GetDB()
    if #matches == 0 then
        local black = FindKey(cfg.blacklist, name)
        if black then
            cfg.blacklist[black] = nil
            self:Apply()
            Print(format('Button "%s" is no longer being ignored.', black))
            return true
        end
        Print(format('No frame named "%s" was found.', name), true)
        return false
    end
    if #matches > 1 then
        Print(format('More than one frame containing "%s" was found:', name), true)
        local paths = FoundPaths(path, keys)
        sort(paths)
        for i = 1, #paths do
            Print(paths[i])
        end
        return false
    end
    local button = matches[1]
    if not IsValidFrame(button) then
        Print(format('"%s" is not a valid frame.', path or name), true)
        return false
    end
    local frameName = FrameName(button)
    if frameName then
        local black = FindKey(cfg.blacklist, frameName)
        if black then
            cfg.blacklist[black] = nil
        end
    end
    cfg.whitelist[path or name] = true
    self:Apply()
    Print(format('Button "%s" is now manually being collected.', path or name))
    return true
end

function MB:IgnoreButton(name)
    name = PlainString(name)
    if name == "" then
        Print("Please add a button name.", true)
        return false
    end
    local matches, path = self:SearchButton(name)
    local cfg = self:GetDB()
    if #matches == 1 and IsValidFrame(matches[1]) then
        local button = matches[1]
        local frameName = FrameName(button) or path or name
        local white = FindKey(cfg.whitelist, path or name)
        if white then
            cfg.whitelist[white] = nil
        end
        cfg.blacklist[frameName] = true
        if collectedMap[button] ~= nil then
            PrintReload(format('Button "%s" is now being ignored.', frameName))
        else
            Print(format('Button "%s" is now being ignored.', frameName))
        end
        self:Apply()
        return true
    end
    local white = FindKey(cfg.whitelist, name)
    if white then
        cfg.whitelist[white] = nil
        PrintReload(format('Button "%s" is no longer being collected manually.', white))
        return true
    end
    Print(format('No frame named "%s" was found.', name), true)
    return false
end

function MB:IncludeAll()
    local cfg = self:GetDB()
    if next(cfg.blacklist) == nil then
        Print("No buttons are currently being ignored.")
        return
    end
    wipe(cfg.blacklist)
    self:Apply()
    Print("No more buttons are being ignored.")
end

function MB:IgnoreAllManual()
    local cfg = self:GetDB()
    if next(cfg.whitelist) == nil then
        Print("No buttons are currently being manually collected.")
        return
    end
    wipe(cfg.whitelist)
    PrintReload("No more buttons are being manually collected.")
end

local SETTING_HELP = {
    direction = "Growth layout: leftdown, leftup, rightdown, rightup, upleft, upright, downleft, downright.",
    buttonsperrow = "How many buttons sit in one row or column at most.",
    scale = "Scale of the X collector button. 10 means 1.0.",
    buttonscale = "Scale of the collected buttons. 10 means 1.0.",
    autoclose = "Close the button tray when the mouse leaves it. Use true or false.",
    hidecompartment = "Hide the Blizzard addon compartment button. Use true or false.",
    hidelogo = "Hide the X icon on the collector button. Use true or false.",
}

function MB:SetSetting(setting, value)
    setting = lower(PlainString(setting))
    local cfg = self:GetDB()
    if setting == "direction" then
        value = lower(PlainString(value))
        if not DIRECTIONS[value] then
            return false
        end
        cfg.direction = value
        self:Apply()
        return true
    end
    if setting == "buttonsperrow" then
        local numberValue = tonumber(value)
        if not numberValue or numberValue <= 0 then
            return false
        end
        cfg.buttonsPerRow = floor(numberValue)
        UpdateLayout()
        return true
    end
    if setting == "scale" then
        local numberValue = tonumber(value)
        if not numberValue or numberValue <= 0 then
            return false
        end
        cfg.scale = numberValue
        ApplyScale()
        return true
    end
    if setting == "buttonscale" then
        local numberValue = tonumber(value)
        if not numberValue or numberValue <= 0 then
            return false
        end
        cfg.buttonScale = numberValue
        ApplyButtonScale()
        return true
    end
    if setting == "autoclose" then
        if value == true or value == "true" then
            cfg.autoClose = true
            HideButtons()
            return true
        end
        if value == false or value == "false" then
            cfg.autoClose = false
            return true
        end
        return false
    end
    if setting == "hidecompartment" then
        if not CompartmentFrame() then
            Print("This setting is unavailable because the compartment frame is not in this client.", true)
            return false
        end
        if value == true or value == "true" then
            cfg.hidecompartment = true
            ApplyCompartment()
            return true
        end
        if value == false or value == "false" then
            cfg.hidecompartment = false
            ApplyCompartment()
            return true
        end
        return false
    end
    if setting == "hidelogo" then
        if value == true or value == "true" then
            cfg.hideLogo = true
            ApplyLogo()
            return true
        end
        if value == false or value == "false" then
            cfg.hideLogo = false
            ApplyLogo()
            return true
        end
        return false
    end
    return nil
end

function MB:GetSetting(setting)
    setting = lower(PlainString(setting))
    local cfg = self:GetDB()
    if setting == "direction" then
        return cfg.direction
    end
    if setting == "buttonsperrow" then
        return cfg.buttonsPerRow
    end
    if setting == "scale" then
        return cfg.scale
    end
    if setting == "buttonscale" then
        return cfg.buttonScale
    end
    if setting == "autoclose" then
        return cfg.autoClose
    end
    if setting == "hidecompartment" then
        return cfg.hidecompartment
    end
    if setting == "hidelogo" then
        return cfg.hideLogo
    end
    return nil
end

function MB:HandleSlash(message)
    local text = PlainString(message)
    text = gsub and gsub(text, "^%s+", "") or text
    text = gsub and gsub(text, "%s+$", "") or text
    if text == "" or text == "help" then
        Print("Minimap button collector commands:")
        Print("/xius buttons list - list collected, included, and ignored buttons")
        Print("/xius buttons reset - reset the X button to the center of the screen")
        Print("/xius buttons set <setting> [value] - change a setting")
        Print("/xius buttons include <name> - collect a button by name")
        Print("/xius buttons ignore <name> - stop collecting a button")
        Print("/xius buttons includeall - clear the ignore list")
        Print("/xius buttons ignoreall - clear the manual include list")
        Print("Settings: direction, buttonsperrow, scale, buttonscale, autoclose, hidecompartment, hidelogo")
        return
    end
    local command, rest = match(text, "^(%S+)%s*(.-)$")
    command = lower(command or "")
    rest = rest or ""
    if command == "list" then
        self:ListButtons()
        return
    end
    if command == "reset" then
        self:ResetPosition()
        return
    end
    if command == "include" or command == "unignore" then
        self:IncludeButton(rest)
        return
    end
    if command == "ignore" or command == "uninclude" then
        self:IgnoreButton(rest)
        return
    end
    if command == "includeall" or command == "unignoreall" then
        self:IncludeAll()
        return
    end
    if command == "ignoreall" or command == "unincludeall" then
        self:IgnoreAllManual()
        return
    end
    if command == "set" then
        local setting, value = match(rest, "^(%S+)%s*(.-)$")
        if not setting then
            Print("The available settings are:")
            local keys = SortedKeys(SETTING_HELP)
            for i = 1, #keys do
                Print(keys[i])
            end
            return
        end
        setting = lower(setting)
        if value == "" then
            local current = self:GetSetting(setting)
            if current == nil then
                Print("Unknown setting: " .. setting, true)
                return
            end
            Print(format("Current value of setting %s is %s", setting, tostring(current)))
            return
        end
        local status = self:SetSetting(setting, value)
        if status == true then
            Print(format("setting %s was set to %s", setting, value))
        elseif status == false then
            Print(format("%s is not a valid value for setting %s", value, setting), true)
        else
            Print("Unknown setting: " .. setting, true)
        end
        return
    end
    if command == "help" then
        local help = SETTING_HELP[lower(rest)]
        if help then
            Print(help)
        else
            self:HandleSlash("help")
        end
        return
    end
    Print('Unknown collector command "' .. command .. '". Type /xius buttons help.', true)
end

function MB:GetDraftName()
    return draftName
end

function MB:SetDraftName(value)
    draftName = PlainString(value)
end

function MB:CollectedCount()
    return #collected
end

function MB:StatusText()
    if not self:GetDB().enabled then
        return "Collector is off. Addon minimap buttons stay where they are."
    end
    return format("Collecting %d minimap button(s). Left-click the X button to open the tray. Middle-click or Alt-click to move it.", #collected)
end

local function Start()
    if started then
        return
    end
    started = true
    CreateFrames()
    MB:Apply()
    QueueCollect(0)
    QueueCollect(0.5)
    QueueCollect(2)
end

local oldApply = QOL.Apply
function QOL:Apply()
    if oldApply then
        oldApply(self)
    end
    if MB.Apply then
        MB:Apply()
    end
end

local oldReset = QOL.ResetDefaults
function QOL:ResetDefaults()
    if oldReset then
        oldReset(self)
    end
    if MB.ResetDefaults then
        MB:ResetDefaults()
    end
end

XiusUI:RegisterEvent("PLAYER_LOGIN", function()
    Start()
end)

XiusUI:RegisterEvent("ADDON_LOADED", function(_, name)
    if name == "XiusCore" then
        MB:GetDB()
        return
    end
    if started then
        QueueCollect(0.2)
    end
end)

XiusUI:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    if started then
        QueueCollect(0.5)
    end
end)

XiusUI:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if combatQueued then
        combatQueued = false
        MB:Apply()
    end
end)

local function PetBattleStart()
    if mainButton then
        mainButton:Hide()
    end
end

local function PetBattleEnd()
    if mainButton and MB:IsActive() then
        mainButton:Show()
    end
end

if C_EventUtils and C_EventUtils.IsEventValid then
    local okStart, startValid = pcall(C_EventUtils.IsEventValid, "PET_BATTLE_OPENING_START")
    local okClose, closeValid = pcall(C_EventUtils.IsEventValid, "PET_BATTLE_CLOSE")
    if okStart and startValid then
        XiusUI:RegisterEvent("PET_BATTLE_OPENING_START", PetBattleStart)
    end
    if okClose and closeValid then
        XiusUI:RegisterEvent("PET_BATTLE_CLOSE", PetBattleEnd)
    end
end

SLASH_XIUSBUTTONS1 = "/xiusbuttons"
SLASH_XIUSBUTTONS2 = "/xbuttons"
SlashCmdList.XIUSBUTTONS = function(message)
    MB:HandleSlash(message)
end
