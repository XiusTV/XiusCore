local addonName, ns = ...

--[[
    Druid Mana Bar (XiusCore built-in)
    Shows a mana bar under the player frame while a Druid is in a non-mana
    form (cat / bear / boomkin). In caster form, shows an energy bar so the
    Forever energy refill is visible. Optional always-on text and a
    five-second-rule sweep marker.
]]

local DM = {}
DM.VERSION = "1.1.0"

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local format = string.format
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitClass = UnitClass
local UnitPower = UnitPower
local UnitPowerMax = UnitPowerMax
local UnitPowerType = UnitPowerType
local GetCVar = GetCVar
local hooksecurefunc = hooksecurefunc

local powerTypeMana = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local powerTypeEnergy = (Enum and Enum.PowerType and Enum.PowerType.Energy) or 3
local DRUID_CLASS_ID = 11
local FIVE_SECOND_RULE = 5
local CLASSIC_BORDER = "Interface\\CharacterFrame\\UI-CharacterFrame-GroupIndicator"
local FONT_FILE = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local FONT_SIZE = 8
local FONT_FLAGS = "OUTLINE"

local playerArt = {
    Flash = "UI-HUD-UnitFrame-Player-PortraitOn-InCombat",
    FlashX = -1.5,
    FlashY = 1,
    ManaMask = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask",
}
local alternateArt = {
    Flash = "UI-HUD-UnitFrame-Player-PortraitOn-ClassResource-InCombat",
    FlashX = -2,
    FlashY = 0.5,
    ManaMask = "Unit_BarMask",
}

local DEFAULTS = {
    enabled = false,
    alwaysShowText = false,
    fiveSecondRule = true,
}

local State = {
    frame = nil,
    container = nil,
    blizzardManaBar = nil,
    fiveSecondFrame = nil,
    fiveSecondDriver = nil,
    fiveSecondEnd = 0,
    hovered = false,
    inited = false,
    isDruid = false,
    artHooked = false,
    comboShifted = false,
    barMode = nil,
    usedManaAtlas = false,
}

local function AtlasUseSize()
    if TextureKitConstants and TextureKitConstants.UseAtlasSize ~= nil then
        return TextureKitConstants.UseAtlasSize
    end
    return true
end

local function Abbreviate(value)
    if AbbreviateNumbers then
        local ok, text = pcall(AbbreviateNumbers, value)
        if ok and text ~= nil then
            return text
        end
    end
    local n = tonumber(value) or 0
    if n >= 1000000 then
        return format("%.1fM", n / 1000000)
    end
    if n >= 1000 then
        return format("%.1fK", n / 1000)
    end
    return tostring(n)
end

function DM:GetDB()
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.druidMana) ~= "table" then
        XiusCoreDB.druidMana = {}
    end
    local db = XiusCoreDB.druidMana
    for key, value in pairs(DEFAULTS) do
        if db[key] == nil then
            db[key] = value
        end
    end
    return db
end

function DM:ResetDefaults()
    local db = self:GetDB()
    for key, value in pairs(DEFAULTS) do
        db[key] = value
    end
    self:Apply()
end

function DM:HasFiveSecondRule()
    local project = WOW_PROJECT_ID
    if project == nil then
        -- Forever / Classic clients without the constant still have the FSR.
        return true
    end
    return project == WOW_PROJECT_CLASSIC
        or project == WOW_PROJECT_BURNING_CRUSADE_CLASSIC
        or project == WOW_PROJECT_WRATH_CLASSIC
        or project == WOW_PROJECT_CAMELOT
end

local function GetFlashOffset(art)
    if WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT then
        return 0, 0
    end
    return art.FlashX, art.FlashY
end

local function SafeNumber(value)
    local svc = XiusCore and XiusCore.UseService and XiusCore:UseService("SecretValue")
    if svc and svc.ReadableNumber then
        return svc:ReadableNumber(value, nil)
    end
    if XiusCore and XiusCore.ReadableNumber then
        return XiusCore:ReadableNumber(value, nil)
    end
    if issecretvalue and issecretvalue(value) then
        return nil
    end
    return type(value) == "number" and value or nil
end

local function GetPowerPercentage(powerType)
    if UnitPowerPercent then
        local curve = CurveConstants and CurveConstants.ScaleTo100
        local ok, pct = pcall(UnitPowerPercent, "player", powerType, true, curve)
        local safePct = ok and SafeNumber(pct) or nil
        if safePct ~= nil then
            return safePct
        end
    end
    local current = SafeNumber(UnitPower("player", powerType))
    local maximum = SafeNumber(UnitPowerMax("player", powerType))
    if not current or not maximum or maximum <= 0 then
        return nil
    end
    return (current / maximum) * 100
end

local function UpdateBarText(rawValue, rawMax, powerType)
    local container = State.container
    if not container then
        return
    end
    local db = DM:GetDB()
    local centreText = container.ManaText
    local percentageText = container.ManaPercentage
    local valueText = container.ManaValue
    local mode = GetCVar and GetCVar("statusTextDisplay") or "NONE"

    centreText:SetText("")
    percentageText:SetText("")
    valueText:SetText("")

    local value = SafeNumber(rawValue)
    local maximum = SafeNumber(rawMax)
    if mode == "NUMERIC" then
        if value ~= nil and maximum ~= nil then
            centreText:SetText(format("%s / %s", Abbreviate(value), Abbreviate(maximum)))
        end
    elseif mode == "PERCENT" then
        local pct = GetPowerPercentage(powerType)
        if pct ~= nil then
            centreText:SetText(format("%d%%", pct))
        end
    elseif mode == "BOTH" or db.alwaysShowText or State.hovered then
        local pct = GetPowerPercentage(powerType)
        if pct ~= nil then
            percentageText:SetText(format("%d%%", pct))
        end
        if value ~= nil then
            valueText:SetText(Abbreviate(value))
        end
    end
end

local function GetEnergyColor()
    local c = _G.PowerBarColor and (_G.PowerBarColor["ENERGY"] or _G.PowerBarColor[powerTypeEnergy])
    if type(c) == "table" and c.r and c.g and c.b then
        return c.r, c.g, c.b
    end
    return 1.0, 1.0, 0.0
end

local function GetManaColor()
    local c = _G.PowerBarColor and (_G.PowerBarColor["MANA"] or _G.PowerBarColor[powerTypeMana])
    if type(c) == "table" and c.r and c.g and c.b then
        return c.r, c.g, c.b
    end
    return 0.0, 0.45, 1.0
end

local function PaintSecondaryBar(mode)
    local manaBar = State.container and State.container.ManaBar
    if not manaBar then
        return
    end
    if mode == "energy" then
        -- Never tint the pre-colored blue mana atlas with yellow (blue * yellow = green).
        manaBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        local r, g, b = GetEnergyColor()
        manaBar:SetStatusBarColor(r, g, b, 1)
        return
    end
    if State.usedManaAtlas then
        local ok = pcall(manaBar.SetStatusBarTexture, manaBar, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")
        if ok then
            manaBar:SetStatusBarColor(1, 1, 1, 1)
            return
        end
    end
    manaBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    local r, g, b = GetManaColor()
    manaBar:SetStatusBarColor(r, g, b, 1)
end

local function HasEnergyPool()
    local maxEnergy = SafeNumber(UnitPowerMax("player", powerTypeEnergy))
    if maxEnergy ~= nil then
        return maxEnergy > 0
    end
    -- Secret max values still mean the energy pool exists; paint it with pcall.
    return true
end

local function UpdateManaBar()
    local container = State.container
    if not container then
        return
    end
    if not DM:GetDB().enabled or not State.isDruid then
        State.barMode = nil
        container:Hide()
        return
    end

    local powerType = UnitPowerType("player")
    local blizzard = State.blizzardManaBar
    local showMana = powerType ~= powerTypeMana and not (blizzard and blizzard:IsVisible())
    local showEnergy = powerType == powerTypeMana and HasEnergyPool()
    local manaBar = container.ManaBar

    if showMana then
        State.barMode = "mana"
        PaintSecondaryBar("mana")
        local mana = UnitPower("player", powerTypeMana)
        local maxMana = UnitPowerMax("player", powerTypeMana)
        pcall(manaBar.SetMinMaxValues, manaBar, 0, maxMana or 0)
        pcall(manaBar.SetValue, manaBar, mana or 0)
        UpdateBarText(mana, maxMana, powerTypeMana)
        container:Show()
    elseif showEnergy then
        State.barMode = "energy"
        PaintSecondaryBar("energy")
        local energy = UnitPower("player", powerTypeEnergy)
        local maxEnergy = UnitPowerMax("player", powerTypeEnergy)
        pcall(manaBar.SetMinMaxValues, manaBar, 0, maxEnergy or 0)
        pcall(manaBar.SetValue, manaBar, energy or 0)
        UpdateBarText(energy, maxEnergy, powerTypeEnergy)
        container:Show()
    else
        State.barMode = nil
        container:Hide()
    end
end

local function OnBarEnter()
    State.hovered = true
    UpdateManaBar()
end

local function OnBarLeave()
    State.hovered = false
    UpdateManaBar()
end

local function GetFrameArt()
    local frameContainer = PlayerFrame and PlayerFrame.PlayerFrameContainer
    if frameContainer and frameContainer.AlternatePowerFrameTexture then
        return frameContainer
    end
    return nil
end

local function SyncFrameArt()
    if not State.container or not PlayerFrame or not PlayerFrame.PlayerFrameContainer then
        return
    end
    if PlayerFrame.state == "vehicle" or UNIT_FRAME_SHOW_HEALTH_ONLY then
        return
    end
    local frameContainer = PlayerFrame.PlayerFrameContainer
    local alternate = State.container:IsShown()
    if PlayerFrame_GetAlternatePowerBar and PlayerFrame_GetAlternatePowerBar() ~= nil then
        alternate = true
    end
    local art = alternate and alternateArt or playerArt
    local flash = frameContainer.FrameFlash
    local manaBarMask = PlayerFrame.manabar and PlayerFrame.manabar.ManaBarMask

    if frameContainer.FrameTexture then
        frameContainer.FrameTexture:SetShown(not alternate)
    end
    if frameContainer.AlternatePowerFrameTexture then
        frameContainer.AlternatePowerFrameTexture:SetShown(alternate)
    end
    if flash and flash.SetAtlas then
        pcall(flash.SetAtlas, flash, art.Flash, AtlasUseSize())
        local flashX, flashY = GetFlashOffset(art)
        flash:ClearAllPoints()
        flash:SetPoint("CENTER", flash:GetParent(), "CENTER", flashX, flashY)
    end
    if manaBarMask and manaBarMask.SetAtlas then
        pcall(manaBarMask.SetAtlas, manaBarMask, art.ManaMask, AtlasUseSize())
    end
end

local function InitBarChrome(container)
    local bg = container:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.03, 0.03, 0.05, 0.88)

    local function Edge(a, b, w, h, r, g, bl, al)
        local t = container:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetColorTexture(r, g, bl, al)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        t:SetPoint(a, container, a, 0, 0)
        t:SetPoint(b, container, b, 0, 0)
        return t
    end

    -- Crisp 1px dark-metallic border matching PlayerFrame health/mana bar framing
    -- without using BackdropTemplate (avoids secret-dimension taint).
    Edge("TOPLEFT", "TOPRIGHT", nil, 1, 0.12, 0.10, 0.08, 0.95)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1, 0.12, 0.10, 0.08, 0.95)
    Edge("TOPLEFT", "BOTTOMLEFT", 1, nil, 0.12, 0.10, 0.08, 0.95)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil, 0.12, 0.10, 0.08, 0.95)

    local innerTop = container:CreateTexture(nil, "OVERLAY", nil, 1)
    innerTop:SetColorTexture(0.45, 0.40, 0.30, 0.45)
    innerTop:SetHeight(1)
    innerTop:SetPoint("TOPLEFT", container, "TOPLEFT", 1, -1)
    innerTop:SetPoint("TOPRIGHT", container, "TOPRIGHT", -1, -1)
end

local function InitFrameArt()
    State.container:SetScript("OnShow", SyncFrameArt)
    State.container:SetScript("OnHide", SyncFrameArt)

    if not State.artHooked then
        if PlayerFrame_ToPlayerArt then
            hooksecurefunc("PlayerFrame_ToPlayerArt", SyncFrameArt)
        end
        if PlayerFrame_ToVehicleArt then
            hooksecurefunc("PlayerFrame_ToVehicleArt", SyncFrameArt)
        end
        State.artHooked = true
    end
end

local function CreateClassicBorderPiece(manaBar, left, right)
    local piece = manaBar:CreateTexture(nil, "OVERLAY", nil, -1)
    piece:SetTexture(CLASSIC_BORDER)
    piece:SetSize(16, 16)
    piece:SetTexCoord(left, right, 1, 0)
    return piece
end

local function InitClassicBorder(manaBar)
    local bg = manaBar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)

    local middle = CreateClassicBorderPiece(manaBar, 0.125, 0.25)
    middle:SetPoint("TOPLEFT", manaBar, "TOPLEFT", 4, 0)
    middle:SetPoint("TOPRIGHT", manaBar, "TOPRIGHT", -4, 0)

    local left = CreateClassicBorderPiece(manaBar, 0, 0.125)
    left:SetPoint("RIGHT", middle, "LEFT")

    local right = CreateClassicBorderPiece(manaBar, 0.125, 0)
    right:SetPoint("LEFT", middle, "RIGHT")

    State.container.BorderLeft = left
    State.container.BorderMiddle = middle
    State.container.BorderRight = right
end

local function ShiftComboPoints()
    if State.comboShifted or not PlayerFrameBottomManagedFramesContainer then
        return
    end
    local point, relativeTo, relativeToPoint, xOffset, yOffset = PlayerFrameBottomManagedFramesContainer:GetPoint()
    if not point then
        return
    end
    PlayerFrameBottomManagedFramesContainer:ClearAllPoints()
    PlayerFrameBottomManagedFramesContainer:SetPoint(point, relativeTo, relativeToPoint, xOffset, (yOffset or 0) - 5)
    State.comboShifted = true
end

local function InitManaBar()
    if State.container then
        return
    end

    local container = CreateFrame("Frame", "XiusCoreDruidManaContainer", PlayerFrame or UIParent)
    State.container = container

    local frameArt = GetFrameArt()
    local refBar = PlayerFrameManaBar or (PlayerFrame and PlayerFrame.manabar)
    local leftInset = 4
    local rightInset = 4

    if refBar then
        container:SetPoint("TOPLEFT", refBar, "BOTTOMLEFT", 0, -2)
        container:SetPoint("TOPRIGHT", refBar, "BOTTOMRIGHT", 0, -2)
        local refH = refBar.GetHeight and SafeNumber(refBar:GetHeight()) or 12
        container:SetHeight(math.max(10, math.min(12, math.floor(refH))))
    elseif PlayerFrame then
        container:SetSize(125, 11)
        container:SetPoint("BOTTOMLEFT", PlayerFrame, "BOTTOMLEFT", 85, 19)
    else
        container:SetSize(125, 11)
        container:SetPoint("CENTER", UIParent, "CENTER", 0, -120)
    end

    InitBarChrome(container)

    local manaBar = CreateFrame("StatusBar", nil, container)
    manaBar:SetPoint("TOPLEFT", container, "TOPLEFT", 1, -1)
    manaBar:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -1, 1)
    if manaBar.SetStatusBarTexture then
        local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and pcall(C_Texture.GetAtlasInfo, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")
        local ok = hasAtlas and pcall(manaBar.SetStatusBarTexture, manaBar, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")
        if ok then
            State.usedManaAtlas = true
            manaBar:SetStatusBarColor(1, 1, 1, 1)
        else
            State.usedManaAtlas = false
            manaBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            local r, g, b = GetManaColor()
            manaBar:SetStatusBarColor(r, g, b, 1)
        end
    end
    manaBar:SetMinMaxValues(0, 100)
    manaBar:Show()

    local manaText = manaBar:CreateFontString(nil, "OVERLAY")
    manaText:SetFont(FONT_FILE, FONT_SIZE, FONT_FLAGS)
    manaText:SetPoint("CENTER", container, "CENTER", 0, 0)

    local manaPercentage = manaBar:CreateFontString(nil, "OVERLAY")
    manaPercentage:SetFont(FONT_FILE, FONT_SIZE, FONT_FLAGS)
    manaPercentage:SetPoint("LEFT", container, "LEFT", leftInset, 0)

    local manaValue = manaBar:CreateFontString(nil, "OVERLAY")
    manaValue:SetFont(FONT_FILE, FONT_SIZE, FONT_FLAGS)
    manaValue:SetPoint("RIGHT", container, "RIGHT", -rightInset, 0)

    manaBar:SetScript("OnEnter", OnBarEnter)
    manaBar:SetScript("OnLeave", OnBarLeave)
    if manaBar.SetMouseMotionEnabled then
        manaBar:SetMouseMotionEnabled(true)
    end
    if manaBar.SetMouseClickEnabled then
        manaBar:SetMouseClickEnabled(false)
    else
        manaBar:EnableMouse(true)
    end

    if frameArt then
        InitFrameArt()
    else
        InitClassicBorder(manaBar)
    end

    ShiftComboPoints()

    State.blizzardManaBar = AlternatePowerBar or PlayerFrameAlternateManaBar
    if State.blizzardManaBar then
        State.blizzardManaBar:HookScript("OnShow", UpdateManaBar)
        State.blizzardManaBar:HookScript("OnHide", UpdateManaBar)
    end

    container.ManaBar = manaBar
    container.ManaText = manaText
    container.ManaPercentage = manaPercentage
    container.ManaValue = manaValue
    container:Hide()

    UpdateManaBar()
    if frameArt then
        SyncFrameArt()
    end
end

local function GetFiveSecondBar()
    if State.container and State.container:IsShown() and State.barMode == "mana" then
        return State.container.ManaBar
    end
    if State.blizzardManaBar and State.blizzardManaBar:IsShown() then
        return State.blizzardManaBar
    end
    if UnitPowerType("player") ~= powerTypeMana then
        return nil
    end
    return PlayerFrameManaBar or (PlayerFrame and PlayerFrame.manabar)
end

local function StopFiveSecondRule()
    State.fiveSecondEnd = 0
    if State.fiveSecondDriver then
        State.fiveSecondDriver:SetScript("OnUpdate", nil)
    end
    if State.fiveSecondFrame then
        State.fiveSecondFrame:Hide()
    end
end

local function OnFiveSecondUpdate(_, elapsed)
    State.fsrAcc = (State.fsrAcc or 0) + (elapsed or 0)
    if State.fsrAcc < 0.05 then
        return
    end
    State.fsrAcc = 0
    local remaining = State.fiveSecondEnd - GetTime()
    local bar = GetFiveSecondBar()
    local fiveSecondFrame = State.fiveSecondFrame

    if remaining <= 0 then
        StopFiveSecondRule()
        return
    end
    if not bar or not fiveSecondFrame then
        if fiveSecondFrame then
            fiveSecondFrame:Hide()
        end
        return
    end

    if fiveSecondFrame:GetParent() ~= bar then
        fiveSecondFrame:SetParent(bar)
        fiveSecondFrame:ClearAllPoints()
        fiveSecondFrame:SetAllPoints(bar)
    end

    local progress = (FIVE_SECOND_RULE - remaining) / FIVE_SECOND_RULE
    local width = bar:GetWidth() or 0
    fiveSecondFrame.Marker:ClearAllPoints()
    fiveSecondFrame.Marker:SetPoint("CENTER", fiveSecondFrame, "LEFT", progress * width, 0)
    local tenths = math.floor(remaining * 10 + 0.5)
    if State.lastFsrTenths ~= tenths then
        State.lastFsrTenths = tenths
        fiveSecondFrame.Text:SetText(format("%.1f", tenths / 10))
    end
    fiveSecondFrame:Show()
end

local function SpellSpendsMana(spellId)
    local getCost = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    if not spellId or not getCost then
        return false
    end
    local ok, costs = pcall(getCost, spellId)
    if not ok then
        return false
    end
    for _, cost in ipairs(costs or {}) do
        if cost.type == powerTypeMana and cost.cost and cost.cost > 0 then
            return true
        end
    end
    return false
end

local function OnSpellCastSucceeded(_, _, _, _, spellId)
    if not DM:GetDB().enabled or not DM:GetDB().fiveSecondRule then
        return
    end
    if not SpellSpendsMana(spellId) then
        return
    end
    State.fiveSecondEnd = GetTime() + FIVE_SECOND_RULE
    if State.fiveSecondDriver then
        State.fiveSecondDriver:SetScript("OnUpdate", OnFiveSecondUpdate)
    end
    OnFiveSecondUpdate()
end

local function UpdateFiveSecondRule()
    if not State.fiveSecondDriver then
        return
    end
    local db = DM:GetDB()
    if db.enabled and db.fiveSecondRule and DM:HasFiveSecondRule() then
        State.fiveSecondDriver:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        State.fiveSecondDriver:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        StopFiveSecondRule()
    end
end

local function InitFiveSecondRule()
    if not DM:HasFiveSecondRule() then
        return
    end
    if State.fiveSecondFrame then
        return
    end

    local fiveSecondFrame = CreateFrame("Frame", nil, UIParent)
    fiveSecondFrame:Hide()

    local marker = fiveSecondFrame:CreateTexture(nil, "OVERLAY")
    marker:SetColorTexture(1, 1, 1, 0.95)
    marker:SetSize(2, 12)

    local text = fiveSecondFrame:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT_FILE, FONT_SIZE, FONT_FLAGS)
    text:SetPoint("TOP", fiveSecondFrame, "BOTTOM", 0, -2)

    fiveSecondFrame.Marker = marker
    fiveSecondFrame.Text = text
    State.fiveSecondFrame = fiveSecondFrame

    local driver = CreateFrame("Frame")
    driver:SetScript("OnEvent", OnSpellCastSucceeded)
    State.fiveSecondDriver = driver
    UpdateFiveSecondRule()
end

local function OnPowerEvent(_, event, _, powerType)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
        if powerType ~= "MANA" and powerType ~= "ENERGY" then
            return
        end
    end
    UpdateManaBar()
end

local function RegisterDruidEvents()
    local frame = State.frame
    if not frame then
        return
    end
    frame:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
    frame:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    frame:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    frame:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    frame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("CVAR_UPDATE")
    frame:SetScript("OnEvent", OnPowerEvent)
end

local function UnregisterDruidEvents()
    local frame = State.frame
    if not frame then
        return
    end
    frame:UnregisterEvent("UNIT_POWER_UPDATE")
    frame:UnregisterEvent("UNIT_POWER_FREQUENT")
    frame:UnregisterEvent("UNIT_MAXPOWER")
    frame:UnregisterEvent("UNIT_DISPLAYPOWER")
    frame:UnregisterEvent("UPDATE_SHAPESHIFT_FORM")
    frame:UnregisterEvent("CVAR_UPDATE")
    -- Keep PLAYER_ENTERING_WORLD for re-apply after zoning.
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" then
            DM:Apply()
        end
    end)
end

function DM:Apply()
    self:GetDB()
    local _, _, classId = UnitClass("player")
    State.isDruid = classId == DRUID_CLASS_ID

    if not State.frame then
        State.frame = CreateFrame("Frame")
        State.frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        State.frame:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_ENTERING_WORLD" then
                DM:Apply()
            end
        end)
    end

    local enabled = self:GetDB().enabled

    if enabled and State.isDruid then
        InitManaBar()
        RegisterDruidEvents()
        UpdateManaBar()
    else
        if State.container then
            State.container:Hide()
        end
        UnregisterDruidEvents()
    end

    if enabled then
        InitFiveSecondRule()
    end
    UpdateFiveSecondRule()
end

if XiusUI and XiusUI.RegisterEvent then
    XiusUI:RegisterEvent("PLAYER_LOGIN", function()
        DM:Apply()
    end)
end

if XiusUI and XiusUI.RegisterModule then
    XiusUI:RegisterModule("DruidMana", DM)
end
