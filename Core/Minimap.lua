local addonName, ns = ...

--[[
    Round minimap button.
    Click bindings live in the Core General settings.
    Drag moves the icon. Angle lives on XiusCoreDB.minimapAngle.
]]

local type = type
local pcall = pcall
local issecretvalue = issecretvalue
local rad = math.rad
local deg = math.deg
local cos = math.cos
local sin = math.sin
local atan2 = math.atan2

local Media = XiusUI.Media
local button

local function Angle()
    local db = XiusUI.CoreDB and XiusUI:CoreDB()
    if db and type(db.minimapAngle) == "number" then
        return db.minimapAngle
    end
    return 210
end

local function SaveAngle(angle)
    local db = XiusUI.CoreDB and XiusUI:CoreDB() or {}
    db.minimapAngle = angle
end

local function Radius()
    if Minimap and Minimap.GetWidth then
        local ok, rawWidth = pcall(Minimap.GetWidth, Minimap)
        local width = ok and XiusCore:ReadableNumber(rawWidth) or nil
        if width and width > 0 then
            return (width / 2) + 10
        end
    end
    return 80
end

local placePending = false

local function InFight()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    if issecretvalue then
        local sok, secret = pcall(issecretvalue, locked)
        if sok and secret then
            return true
        end
    end
    return locked and true or false
end

local function Place()
    if not button or not Minimap then
        return
    end
    if InFight() then
        placePending = true
        return
    end
    placePending = false
    local rad = math.rad(Angle())
    local radius = Radius()
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

local function Shown()
    local db = XiusUI.CoreDB and XiusUI:CoreDB()
    local general = db and db.general
    if general and general.showMinimap == false then
        return false
    end
    return true
end

local function HideTip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

local function ToggleMovers()
    if XiusCore and XiusCore.ToggleFramesUnlocked then
        XiusCore:ToggleFramesUnlocked()
        return
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ToggleFramesUnlocked then
        lib:ToggleFramesUnlocked()
    end
end

local function OpenSettings()
    if XiusUI.ToggleOptions then
        XiusUI:ToggleOptions()
        return
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.Toggle then
        lib:Toggle()
    end
end

local Actions = {
    bindings = {
        { key = "LeftButton", text = "Left Click", legend = "Left-Click" },
        { key = "RightButton", text = "Right Click", legend = "Right-Click" },
        { key = "MiddleButton", text = "Middle Click", legend = "Middle-Click" },
        { key = "Button4", text = "Button 4" },
        { key = "Button5", text = "Button 5" },
    },
    modifiers = {
        { value = "none", text = "No Modifier" },
        { value = "shift", text = "Shift", isDown = IsShiftKeyDown },
        { value = "ctrl", text = "Ctrl", isDown = IsControlKeyDown },
        { value = "alt", text = "Alt", isDown = IsAltKeyDown },
    },
    defaults = {
        none = { LeftButton = "settings", RightButton = "unlock", MiddleButton = "guideWindow" },
        shift = { LeftButton = "settings", RightButton = "unlock" },
    },
    legacy = {
        none = { LeftButton = "LeftButton", RightButton = "RightButton", MiddleButton = "MiddleButton" },
        shift = { shiftLeftButton = "LeftButton", shiftRightButton = "RightButton" },
    },
    choices = {
        { value = "none", text = "None" },
        { value = "settings", text = "Open Xius Core Settings", run = OpenSettings },
        { value = "unlock", text = "Toggle Unlock Frames", run = ToggleMovers },
        { value = "movers", text = "Open Movers Tab", page = "General", subTab = "movers" },
        { value = "debug", text = "Open Debug Tab", page = "General", subTab = "debug" },
        { value = "profiles", text = "Open Profiles Tab", page = "Profiles" },
        { value = "usage", text = "Open Addon Usage Tab", page = "Usage" },
        { value = "reload", text = "Reload UI", run = ReloadUI },
        { value = "collector", text = "Toggle Minimap Button Collector", run = function()
            local collector = XiusUI.modules and XiusUI.modules.MinimapButtons
            if not collector or not collector.ToggleDrawer then
                return false
            end
            return collector:ToggleDrawer()
        end },
        { value = "threat", text = "Threat Meter Settings", page = "Threat" },
        { value = "tracker", text = "Tracker Settings", page = "XPRep" },
        { value = "marks", text = "Marks Bar Settings", page = "Marks" },
        { value = "itsDead", text = "It's Dead Settings", page = "ItsDead" },
        { value = "frames", text = "Frames Settings", page = "Frames" },
        { value = "qol", text = "Quality of Life Settings", page = "QoL" },
        { value = "maps", text = "Maps Settings", page = "Maps" },
        { value = "lfg", text = "LFG Settings", page = "LFG" },
        { value = "tooltip", text = "Tooltip Settings", page = "Tooltip" },
        { value = "classQol", text = "Class QoL Settings", page = "ClassQoL" },
        { value = "graphics", text = "Max Graphics Settings", page = "Graphics" },
        { value = "gearSet", text = "Gear Set Settings", page = "GearSet" },
        { value = "commerce", text = "Commerce Settings", page = "Commerce" },
        { value = "guide", text = "Guide Settings", page = "Guide" },
        { value = "loot", text = "Loot Settings", page = "Loot" },
        { value = "lfgWindow", text = "Open LFG Window", slash = "XIUSLFG" },
        { value = "auctionWindow", text = "Open Auction Window", slash = "XIUSAUCTION", args = "show" },
        { value = "bankWindow", text = "Open OneBank Window", slash = "XIUSONEBANK" },
        { value = "commerceWindow", text = "Open Commerce Panel", page = "Commerce" },
        { value = "mapWindow", text = "Open World Map", slash = "XIUSMAPS", args = "world" },
        { value = "flightWindow", text = "Open Flight Window", slash = "XIUSMAPS", args = "flight" },
        { value = "dungeonWindow", text = "Open Dungeon Window", slash = "XIUSMAPS", args = "dungeon" },
        { value = "trackerWindow", text = "Open Tracker Panel", slash = "XIUSXPTRACKER" },
        { value = "farmWindow", text = "Open Farm Menu", run = function(owner)
            local tracker = _G.XiusTracker
            local farm = tracker and tracker.Farm
            if not farm or not farm.ToggleMenu then
                return false
            end
            farm:ToggleMenu(owner)
        end },
        { value = "instanceWindow", text = "Open Instance Window", slash = "XIUSINSTANCETRACKER" },
        { value = "gearWindow", text = "Open Gear Set Panel", slash = "XIUSGEARSET" },
        { value = "guideWindow", text = "Open Guide Window", run = function()
            local guide = _G.XiusGuide
            if type(guide) ~= "table" or type(guide.ToggleWindow) ~= "function" then
                return false
            end
            guide.ToggleWindow()
        end },
        { value = "readyWindow", text = "Open Ready Check Window", slash = "XIUSFRAMES", args = "ready" },
    },
    byValue = {},
    byClick = {},
}
ns.MinimapActions = Actions

for _, action in ipairs(Actions.choices) do
    Actions.byValue[action.value] = action
end
for _, binding in ipairs(Actions.bindings) do
    Actions.byClick[binding.key] = binding
end

local function GetSavedActions()
    local general = XiusUI:CoreDB().general
    local saved = general.minimapClickActions
    if type(saved) ~= "table" then
        return nil
    end
    if saved.version ~= 2 then
        for modifier, keys in pairs(Actions.legacy) do
            for oldKey, buttonKey in pairs(keys) do
                local value = saved[oldKey]
                if Actions.byValue[value] then
                    if type(saved[modifier]) ~= "table" then saved[modifier] = {} end
                    if saved[modifier][buttonKey] == nil then saved[modifier][buttonKey] = value end
                    saved[oldKey] = nil
                end
            end
        end
        saved.version = 2
    end
    return saved
end

local function ReadBinding(saved, modifier, binding)
    local row = saved and saved[modifier]
    local value = type(row) == "table" and row[binding.key]
    local defaults = Actions.defaults[modifier]
    return Actions.byValue[value] and value or (defaults and defaults[binding.key]) or "none"
end

function Actions.Get(modifier, binding)
    return ReadBinding(GetSavedActions(), modifier, binding)
end

function Actions.Set(modifier, binding, value)
    if not Actions.byValue[value] then
        return
    end
    local saved = GetSavedActions()
    if not saved then
        saved = { version = 2 }
        XiusUI:CoreDB().general.minimapClickActions = saved
    end
    local row = saved[modifier]
    if type(row) ~= "table" then
        row = {}
        saved[modifier] = row
    end
    row[binding.key] = value
end

local function ClickModifier()
    local modifier = "none"
    for _, entry in ipairs(Actions.modifiers) do
        if entry.isDown then
            local down = entry.isDown()
            if issecretvalue and issecretvalue(down) then return nil end
            if down then
                if modifier ~= "none" then return nil end
                modifier = entry.value
            end
        end
    end
    return modifier
end

local function RunAction(action, owner)
    if action.run then
        return action.run(owner)
    elseif action.slash then
        local handler = _G.SlashCmdList and _G.SlashCmdList[action.slash]
        if type(handler) == "function" then
            handler(action.args or "")
            return
        end
    elseif action.page then
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if lib and lib:HasModule(action.page) and XiusUI.OpenOptions then
            XiusUI:OpenOptions(action.page, action.subTab)
            return
        end
    end
    return false
end

local function ExecuteAction(action, owner)
    if action.value == "none" then
        return
    end
    if InFight() then
        XiusUI:Print("Minimap action unavailable in combat.", true)
        return
    end
    if RunAction(action, owner) == false then
        XiusUI:Print(action.text .. " is unavailable.", true)
    end
end

local function ShowTip(owner, compartment)
    if not GameTooltip or not owner then
        return
    end
    local accent = Media.accent
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:SetText("Xius Core", accent[1], accent[2], accent[3])
    local saved = not compartment and GetSavedActions() or nil
    for index = 1, compartment and 1 or #Actions.modifiers do
        local modifier = Actions.modifiers[index]
        local prefix = index == 1 and "" or (modifier.text .. " + ")
        for buttonIndex = 1, compartment and 2 or #Actions.bindings do
            local binding = Actions.bindings[buttonIndex]
            local value = ReadBinding(saved, modifier.value, binding)
            if value ~= "none" then
                GameTooltip:AddLine(prefix .. (binding.legend or binding.text) .. ": " .. Actions.byValue[value].text, 1, 1, 1)
            end
        end
    end
    if not compartment then
        GameTooltip:AddLine("Drag: Move Minimap Icon", 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end

local function DragUpdate(self)
    if not self.dragging or not Minimap then
        return
    end
    if InFight() then
        self.dragging = false
        self:SetScript("OnUpdate", nil)
        placePending = true
        return
    end
    local okCur, rawMx, rawMy = pcall(GetCursorPosition)
    local mx = okCur and XiusCore:ReadableNumber(rawMx) or nil
    local my = okCur and XiusCore:ReadableNumber(rawMy) or nil
    if not mx or not my then
        return
    end
    local okSc, rawScale = pcall(Minimap.GetEffectiveScale, Minimap)
    local scale = okSc and XiusCore:ReadableNumber(rawScale) or nil
    if scale and scale > 0 then
        mx, my = mx / scale, my / scale
    end
    local okC, rawCx, rawCy = pcall(Minimap.GetCenter, Minimap)
    local cx = okC and XiusCore:ReadableNumber(rawCx) or nil
    local cy = okC and XiusCore:ReadableNumber(rawCy) or nil
    if not cx or not cy then
        return
    end
    SaveAngle(math.deg(math.atan2(my - cy, mx - cx)))
    Place()
end

function XiusUI:RefreshMinimapButton()
    if not button then
        return
    end
    if InFight() then
        placePending = true
        return
    end
    Place()
    if Shown() then
        button:Show()
    else
        button:Hide()
    end
    if button.letter and Media.accent then
        button.letter:SetTextColor(Media.accent[1], Media.accent[2], Media.accent[3], 1)
    end
end

local function CreateButton()
    if button or not Minimap then
        return
    end
    button = CreateFrame("Button", "XiusUIMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("AnyUp")
    button:RegisterForDrag("LeftButton")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetDrawLayer("BACKGROUND", 0)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(25, 25)
    background:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -4)
    background:SetVertexColor(0, 0, 0, 0.92)
    button.background = background

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetDrawLayer("ARTWORK", 1)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -6)
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    icon:SetVertexColor(0.32, 0.34, 0.40, 0.85)
    if icon.SetMask then
        pcall(icon.SetMask, icon, "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    end
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetDrawLayer("OVERLAY", 1)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    button.border = border

    local letter = button:CreateFontString(nil, "OVERLAY")
    letter:SetDrawLayer("OVERLAY", 2)
    letter:SetPoint("CENTER", icon, "CENTER", 1, -1)
    letter:SetJustifyH("CENTER")
    letter:SetJustifyV("MIDDLE")
    local ok, applied = pcall(letter.SetFont, letter, "Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    if not ok or not applied or not letter:GetFont() then
        if Media and Media.Font then
            Media:Font(letter, 14, Media.accent, "OUTLINE")
        end
    end
    letter:SetText("X")
    letter:SetShadowColor(0, 0, 0, 1)
    letter:SetShadowOffset(1, -1)
    button.letter = letter

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    highlight:SetBlendMode("ADD")
    highlight:SetAllPoints(button)
    button.highlight = highlight

    local function PlaceIcon(x, y)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", button, "TOPLEFT", x, y)
    end
    button:SetScript("OnMouseDown", function()
        PlaceIcon(8, -7)
    end)
    button:SetScript("OnMouseUp", function()
        PlaceIcon(7, -6)
    end)
    button:SetScript("OnEnter", function(self)
        ShowTip(self)
    end)
    button:SetScript("OnLeave", HideTip)
    button:SetScript("OnClick", function(self, mouseButton)
        if self.dragged then
            self.dragged = false
            return
        end
        local binding = Actions.byClick[mouseButton]
        local modifier = binding and ClickModifier()
        if modifier then
            ExecuteAction(Actions.byValue[Actions.Get(modifier, binding)], self)
        end
    end)
    button:SetScript("OnDragStart", function(self)
        if InFight() then
            placePending = true
            return
        end
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -6)
        self.dragging = true
        self.dragged = true
        self:SetScript("OnUpdate", DragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", nil)
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                self.dragged = false
            end)
        else
            self.dragged = false
        end
    end)

    XiusUI:RefreshMinimapButton()
end

XiusUI:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if placePending then
        if not button then
            CreateButton()
        else
            XiusUI:RefreshMinimapButton()
        end
    end
end)

XiusUI:RegisterEvent("PLAYER_LOGIN", function()
    if XiusUI.CoreDB then
        XiusUI:CoreDB()
    end
    local db = XiusUI.CoreDB and XiusUI:CoreDB()
    if type(db) == "table" and type(db.minimapAngle) ~= "number" then
        db.minimapAngle = 210
    end
    if InFight() then
        placePending = true
    else
        CreateButton()
    end
end)

function XiusUI_OnAddonCompartmentClick(_, mouseButton)
    ExecuteAction(Actions.byValue[mouseButton == "RightButton" and "unlock" or "settings"])
end

function XiusUI_OnAddonCompartmentEnter(_, owner)
    ShowTip(owner, true)
end

function XiusUI_OnAddonCompartmentLeave()
    HideTip()
end
