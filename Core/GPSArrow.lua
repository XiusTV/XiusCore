--[[
    Xius Core — Shared Navigation GPS Arrow HUD
    Single Classic-styled directional arrow card shared by XiusMaps and XiusGuide.
    Supports owner priority (manual XiusMaps waypoints override XiusGuide and
    automatically fall back on clear/arrival), dirty-checked updates, zero idle
    OnUpdate loops, and zero BackdropTemplate taint risk.
]]

local _, ns = ...
local XiusUI = ns.XiusUI or _G.XiusCore or _G.XiusUI
if type(XiusUI) ~= "table" then
    return
end

local type = type
local pairs = pairs
local pcall = pcall
local abs = math.abs
local floor = math.floor
local pi = math.pi
local twoPi = pi * 2

local CreateFrame = CreateFrame
local UIParent = UIParent

local GPSArrow = XiusUI.GPSArrow or {}
XiusUI.GPSArrow = GPSArrow
if type(_G.XiusCore) == "table" then
    _G.XiusCore.GPSArrow = GPSArrow
end

local FLIGHT_TEX = "Interface\\Minimap\\Tracking\\FlightMaster"
local STYLES = {
    compass = "Interface\\AddOns\\XiusMaps\\Art\\gps_arrow.tga",
    classic = "Interface\\Minimap\\MinimapArrow",
    minimal = "Interface\\Minimap\\ROTATING-MINIMAPGUIDEARROW",
}

local KIND_COLORS = {
    accept   = { 0.32, 0.94, 0.45 },
    combat   = { 1.00, 0.84, 0.22 },
    turnin   = { 0.35, 0.86, 1.00 },
    flight   = { 0.45, 0.80, 1.00 },
    ship     = { 0.34, 0.90, 0.96 },
    zeppelin = { 0.98, 0.64, 0.24 },
    hearth   = { 0.80, 0.50, 1.00 },
    corpse   = { 0.96, 0.34, 0.44 },
    nearby   = { 0.45, 1.00, 0.55 },
    travel   = { 1.00, 0.96, 0.88 },
}

local card
local enabled = true
local owners = {}
local activeOwner = nil
local lastState = {
    heading = nil,
    detail = nil,
    dist = nil,
    rot = nil,
    colorKey = nil,
    flying = nil,
    scale = nil,
    style = nil,
    showBox = nil,
    layout = nil,
    hasDetail = nil,
    travelWanted = nil,
}
local travelPending = nil
local travelWatch = nil
local travelBtn = nil
local pendingSizeUpdate = false
local pendingLayoutUpdate = false
local pendingPositionUpdate = false
local travelApplied = {
    kind = nil,
    id = nil,
    shown = false,
    usable = nil,
    cdStart = nil,
    cdDur = nil,
    layout = nil,
    pw = nil,
    ph = nil,
}
local userStyle = nil
local userShowBox = nil
local userLayout = nil
local CLASSIC_GRAY_TINT = { 0.76, 0.78, 0.82 }
local themeHooked = false

local function IsClassicUITheme()
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and type(lib.IsClassicTheme) == "function" then
        return lib:IsClassicTheme() and true or false
    end
    return false
end

local function ResolveStyle(configured)
    if configured == "auto" or configured == nil then
        return IsClassicUITheme() and "classic" or "minimal"
    end
    if configured == "minimal" or configured == "classic" or configured == "compass" then
        return configured
    end
    return IsClassicUITheme() and "classic" or "minimal"
end

local function DynamicModernColor(rot, fallbackKind)
    if type(rot) == "number" then
        local a = rot % twoPi
        if a > pi then
            a = a - twoPi
        end
        local diff = abs(a)
        if diff <= 0.62 then
            return 0.25, 0.95, 0.38 -- Approaching (green)
        elseif diff <= 2.00 then
            return 1.00, 0.86, 0.20 -- Turning / side-on (yellow)
        else
            return 0.96, 0.30, 0.28 -- Moving away (red)
        end
    end
    local c = KIND_COLORS[fallbackKind or "travel"] or KIND_COLORS.travel
    return c[1] or 1, c[2] or 1, c[3] or 1
end

local function EnsureThemeCallback()
    if themeHooked then
        return
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and type(lib.RegisterThemeCallback) == "function" then
        themeHooked = true
        lib:RegisterThemeCallback("XiusCoreGPSArrow", function()
            lastState.style = nil
            lastState.colorKey = nil
            GPSArrow.Refresh()
        end)
    end
end

local function GetDB()
    local db = XiusUI.CoreDB and XiusUI:CoreDB()
    if type(db) ~= "table" then
        return nil
    end
    if type(db.gpsArrow) ~= "table" then
        db.gpsArrow = {}
    end
    return db.gpsArrow
end

local function SavePos()
    if not card then
        return
    end
    local ok, pt, _, rel, x, y = pcall(card.GetPoint, card, 1)
    if ok and type(pt) == "string" and type(x) == "number" and type(y) == "number" then
        local gdb = GetDB()
        if gdb then
            gdb.pos = { pt, type(rel) == "string" and rel or pt, floor(x + 0.5), floor(y + 0.5) }
        end
    end
end

local function IsSecret(value)
    if value == nil then
        return false
    end
    if issecretvalue then
        local ok, s = pcall(issecretvalue, value)
        if not ok or s == true then
            return true
        end
    end
    return false
end

local function ReadLockdown(fn)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, locked = pcall(fn)
    if not ok or IsSecret(locked) then
        return true
    end
    return locked and true or false
end

local function InLockdown()
    local restricted = _G.C_RestrictedActions
    if restricted and type(restricted.InCombatLockdown) == "function" then
        local locked = ReadLockdown(restricted.InCombatLockdown)
        if locked ~= nil then
            return locked
        end
    end
    if type(_G.InCombatLockdown) == "function" then
        return ReadLockdown(_G.InCombatLockdown) and true or false
    end
    return false
end

local function EnsureTravelWatch()
    if travelWatch then
        return
    end
    travelWatch = CreateFrame("Frame")
    travelWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
    travelWatch:SetScript("OnEvent", function()
        if pendingPositionUpdate then
            pendingPositionUpdate = false
            if card then
                local gdb = GetDB()
                local pos = gdb and gdb.pos
                card:ClearAllPoints()
                if type(pos) == "table" and type(pos[1]) == "string" and type(pos[3]) == "number" and type(pos[4]) == "number" then
                    local rel = type(pos[2]) == "string" and pos[2] or pos[1]
                    card:SetPoint(pos[1], UIParent, rel, pos[3], pos[4])
                else
                    if gdb and pos ~= nil then
                        gdb.pos = nil
                    end
                    card:SetPoint("TOP", UIParent, "TOP", 0, -110)
                end
            end
        end
        if pendingSizeUpdate or pendingLayoutUpdate then
            pendingSizeUpdate = false
            pendingLayoutUpdate = false
            lastState.layout = nil
            lastState.scale = nil
            if GPSArrow.Refresh then
                GPSArrow.Refresh()
            end
        end
        if travelPending and GPSArrow.ApplyTravelAction then
            GPSArrow.ApplyTravelAction()
        end
    end)
end

local function SafeSetSize(f, w, h)
    if not f or type(w) ~= "number" or type(h) ~= "number" then
        return false
    end
    local okW, curW = pcall(f.GetWidth, f)
    local okH, curH = pcall(f.GetHeight, f)
    if okW and okH and type(curW) == "number" and type(curH) == "number"
        and not IsSecret(curW) and not IsSecret(curH)
        and abs(curW - w) < 0.5 and abs(curH - h) < 0.5 then
        return true
    end
    if InLockdown() then
        pendingSizeUpdate = true
        EnsureTravelWatch()
        return false
    end
    f:SetSize(w, h)
    return true
end

local function ApplyPosition()
    if not card then
        return
    end
    if InLockdown() then
        pendingPositionUpdate = true
        EnsureTravelWatch()
        return
    end
    local gdb = GetDB()
    local pos = gdb and gdb.pos
    card:ClearAllPoints()
    if type(pos) == "table" and type(pos[1]) == "string" and type(pos[3]) == "number" and type(pos[4]) == "number" then
        local rel = type(pos[2]) == "string" and pos[2] or pos[1]
        card:SetPoint(pos[1], UIParent, rel, pos[3], pos[4])
    else
        if gdb and pos ~= nil then
            gdb.pos = nil
        end
        card:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end
end

local function PaintClassicCard(f)
    local boxTex = {}
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
    bg:SetVertexColor(0.95, 0.92, 0.86, 0.94)
    boxTex[#boxTex + 1] = bg

    local wash = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    wash:SetPoint("TOPLEFT", 4, -4)
    wash:SetPoint("BOTTOMRIGHT", -4, 4)
    wash:SetColorTexture(0.11, 0.09, 0.07, 0.36)
    boxTex[#boxTex + 1] = wash

    local layers = {
        { inset = 0, thick = 1.5, r = 0.78, g = 0.64, b = 0.28, a = 0.95 },
        { inset = 1.5, thick = 1.5, r = 0.22, g = 0.18, b = 0.13, a = 0.95 },
        { inset = 3, thick = 1, r = 0.56, g = 0.45, b = 0.22, a = 0.82 },
    }
    for i = 1, #layers do
        local L = layers[i]
        local top = f:CreateTexture(nil, "BORDER", nil, i)
        top:SetPoint("TOPLEFT", L.inset, -L.inset)
        top:SetPoint("TOPRIGHT", -L.inset, -L.inset)
        top:SetHeight(L.thick)
        top:SetColorTexture(L.r, L.g, L.b, L.a)
        boxTex[#boxTex + 1] = top

        local bot = f:CreateTexture(nil, "BORDER", nil, i)
        bot:SetPoint("BOTTOMLEFT", L.inset, L.inset)
        bot:SetPoint("BOTTOMRIGHT", -L.inset, L.inset)
        bot:SetHeight(L.thick)
        bot:SetColorTexture(L.r, L.g, L.b, L.a)
        boxTex[#boxTex + 1] = bot

        local left = f:CreateTexture(nil, "BORDER", nil, i)
        left:SetPoint("TOPLEFT", L.inset, -L.inset)
        left:SetPoint("BOTTOMLEFT", L.inset, L.inset)
        left:SetWidth(L.thick)
        left:SetColorTexture(L.r, L.g, L.b, L.a)
        boxTex[#boxTex + 1] = left

        local right = f:CreateTexture(nil, "BORDER", nil, i)
        right:SetPoint("TOPRIGHT", -L.inset, -L.inset)
        right:SetPoint("BOTTOMRIGHT", -L.inset, L.inset)
        right:SetWidth(L.thick)
        right:SetColorTexture(L.r, L.g, L.b, L.a)
        boxTex[#boxTex + 1] = right
    end
    f._boxTex = boxTex
end

local function SetFontOutline(fs, wantOutline)
    if not fs or not fs.GetFont or not fs.SetFont then return end
    local path, sz = fs:GetFont()
    if path and sz then
        pcall(fs.SetFont, fs, path, sz, wantOutline and "OUTLINE" or "")
    end
end

local function CleanStackedText(heading, detail)
    local h = heading or "Destination"
    local d = detail or ""
    h = h:gsub("^Walk to ", ""):gsub("^Head to ", ""):gsub("^Complete:%s*", "")
    d = d:gsub("^Complete:%s*", "")
    local hl = h:lower()
    local dl = d:lower()
    if dl == "" or dl == hl or hl:find(dl, 1, true) or dl:find(hl, 1, true) then
        if #d > #h and dl:find(hl, 1, true) then
            h = d
        end
        d = ""
    end
    return h, d
end

local function PickActiveOwner()
    local bestName = nil
    local bestPrio = -1
    local bestOpts = nil
    for name, opts in pairs(owners) do
        if type(opts) == "table" then
            local prio = type(opts.priority) == "number" and opts.priority or 50
            if prio > bestPrio then
                bestPrio = prio
                bestName = name
                bestOpts = opts
            end
        end
    end
    return bestName, bestOpts
end

local function SpellTexture(spellID)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and icon and not IsSecret(icon) then
            return icon
        end
    end
    return 134400
end

local function ItemTexture(itemID)
    if C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
        if ok and icon and not IsSecret(icon) then
            return icon
        end
    end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, _, icon = pcall(C_Item.GetItemInfoInstant, itemID)
        if ok and icon and not IsSecret(icon) then
            return icon
        end
    end
    return 134414
end

local function SpellIsKnown(spellID)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and not IsSecret(known) then
            return known and true or false
        end
    end
    return true
end

local function ItemOwned(itemID)
    if C_Item and C_Item.GetItemCount then
        local ok, count = pcall(C_Item.GetItemCount, itemID)
        if ok and type(count) == "number" and not IsSecret(count) then
            return count > 0
        end
    end
    return false
end

local function ReadCooldown(kind, id)
    local start, duration = 0, 0
    if kind == "spell" and C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(info) == "table" and not IsSecret(info) then
            if IsSecret(info.startTime) or IsSecret(info.duration) then
                return nil, nil
            end
            start = tonumber(info.startTime) or 0
            duration = tonumber(info.duration) or 0
        end
    elseif kind == "item" and C_Item and C_Item.GetItemCooldown then
        local ok, a, b = pcall(C_Item.GetItemCooldown, id)
        if ok then
            if IsSecret(a) or IsSecret(b) then
                return nil, nil
            end
            start = tonumber(a) or 0
            duration = tonumber(b) or 0
        end
    end
    return start, duration
end

local function CooldownActive(start, duration)
    if not start or not duration then
        return false
    end
    if duration <= 1.5 or start <= 0 then
        return false
    end
    local now = GetTime and GetTime() or 0
    return (start + duration) > now
end

local function FormatRemain(start, duration)
    if not CooldownActive(start, duration) then
        return nil
    end
    local remain = (start + duration) - ((GetTime and GetTime()) or 0)
    if remain < 0 then
        remain = 0
    end
    local mins = floor(remain / 60)
    local secs = floor(remain - mins * 60)
    if mins > 0 then
        return mins .. "m " .. secs .. "s"
    end
    return secs .. "s"
end

local function EnsureTravelButton(parent)
    if travelBtn then
        return travelBtn
    end
    if InLockdown() then
        return nil
    end
    local btn = CreateFrame("Button", "XiusCoreGPSTravelAction", parent, "SecureActionButtonTemplate")
    btn:SetSize(30, 30)
    btn:SetFrameLevel((parent:GetFrameLevel() or 1) + 8)
    btn:RegisterForClicks("LeftButtonUp")
    btn:EnableMouse(true)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    border:SetSize(54, 54)
    border:SetPoint("CENTER", btn, "CENTER", 0, -1)
    btn.border = border

    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    btn.cooldown = cd

    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local kind = self.travelKind
        local id = self.travelID
        local shown = false
        if kind == "spell" and id and GameTooltip.SetSpellByID then
            shown = pcall(GameTooltip.SetSpellByID, GameTooltip, id)
        elseif kind == "item" and id and GameTooltip.SetItemByID then
            shown = pcall(GameTooltip.SetItemByID, GameTooltip, id)
        end
        if not shown then
            GameTooltip:SetText(self.travelName or "Travel", 1, 0.82, 0.2)
        end
        if self.travelDest and self.travelDest ~= "" then
            GameTooltip:AddLine(self.travelDest, 0.92, 0.90, 0.85, true)
        end
        local start, duration = ReadCooldown(kind, id)
        local remain = FormatRemain(start, duration)
        if remain then
            GameTooltip:AddLine("Cooldown: " .. remain, 1, 0.35, 0.30)
        elseif self.travelUsable == false then
            GameTooltip:AddLine("Unavailable", 0.70, 0.70, 0.70)
        else
            GameTooltip:AddLine("Left-click to use", 0.65, 0.88, 1)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    btn:Hide()
    travelBtn = btn
    parent.travelBtn = btn
    EnsureTravelWatch()
    return btn
end

local function PaintTravelButton(btn, kind, id, usable, start, duration)
    if travelApplied.kind ~= kind or travelApplied.id ~= id then
        local tex = (kind == "item") and ItemTexture(id) or SpellTexture(id)
        btn.icon:SetTexture(tex)
        travelApplied.kind = kind
        travelApplied.id = id
        travelApplied.cdStart = nil
        travelApplied.cdDur = nil
        travelApplied.usable = nil
    end
    if travelApplied.usable ~= usable then
        travelApplied.usable = usable
        if btn.icon.SetDesaturated then
            btn.icon:SetDesaturated(not usable)
        end
        if usable then
            btn.icon:SetVertexColor(1, 1, 1, 1)
        else
            btn.icon:SetVertexColor(0.45, 0.45, 0.45, 1)
        end
        btn:SetAlpha(usable and 1 or 0.72)
    end
    if start and duration and (travelApplied.cdStart ~= start or travelApplied.cdDur ~= duration) then
        travelApplied.cdStart = start
        travelApplied.cdDur = duration
        if type(_G.CooldownFrame_Set) == "function" and btn.cooldown then
            pcall(_G.CooldownFrame_Set, btn.cooldown, start, duration, 1)
        end
    end
end

function GPSArrow.LayoutTravelButton()
    local f = card
    local btn = travelBtn
    if not f or not btn or InLockdown() then
        return
    end
    local wanted = f.travelWanted and true or false
    local layout = lastState.layout or "card"
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    if travelApplied.shown == wanted and travelApplied.layout == layout
        and travelApplied.pw == w and travelApplied.ph == h
        and ((wanted and btn:IsShown()) or ((not wanted) and (not btn:IsShown()))) then
        return
    end
    if not wanted then
        if btn:IsShown() then
            btn:Hide()
        end
        travelApplied.shown = false
        travelApplied.layout = layout
        travelApplied.pw = w
        travelApplied.ph = h
        return
    end
    btn:ClearAllPoints()
    if layout == "stacked" then
        -- Secure buttons cannot anchor to a FontString. Place the travel
        -- button on the card, 4px below the distance label.
        local yOff = -4
        local label = f.dist
        if label and label.GetBottom and f.GetTop then
            local okBottom, bottom = pcall(label.GetBottom, label)
            local okTop, top = pcall(f.GetTop, f)
            if okBottom and okTop and type(bottom) == "number" and type(top) == "number"
                and not IsSecret(bottom) and not IsSecret(top) then
                yOff = (bottom - top) - 4
            end
        end
        btn:SetPoint("TOP", f, "TOP", 0, yOff)
        local targetW = (w < 72) and 72 or w
        local targetH = (h < 110) and (h + 36) or h
        SafeSetSize(f, targetW, targetH)
    else
        btn:SetPoint("RIGHT", f, "RIGHT", -8, 0)
        if w < 270 then
            SafeSetSize(f, w + 38, h)
        end
        local _, _, _, _, titleY = f.title:GetPoint(1)
        if f.title then
            f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -44, titleY or -9)
        end
        if f.detail then
            f.detail:SetPoint("RIGHT", f, "RIGHT", -44, 0)
        end
        if f.dist then
            f.dist:SetPoint("RIGHT", f, "RIGHT", -44, 0)
        end
    end
    if not btn:IsShown() then
        btn:Show()
    end
    travelApplied.shown = true
    travelApplied.layout = layout
    travelApplied.pw = f:GetWidth() or 0
    travelApplied.ph = f:GetHeight() or 0
end

function GPSArrow.ApplyTravelAction()
    local f = card
    if not f then
        return
    end
    local pending = travelPending
    local kind = pending and pending.kind or nil
    local id = pending and pending.id or nil
    local wanted = kind and id and true or false
    f.travelWanted = wanted

    if InLockdown() then
        local btn = travelBtn
        if btn and wanted and btn:IsShown() and travelApplied.kind == kind and travelApplied.id == id then
            local usable = pending.usable
            local start, duration = ReadCooldown(kind, id)
            if start then
                usable = usable and not CooldownActive(start, duration)
            end
            PaintTravelButton(btn, kind, id, usable, start, duration)
            btn.travelUsable = usable
        end
        return
    end

    local btn = EnsureTravelButton(f)
    if not btn then
        return
    end
    if not wanted then
        btn.travelKind = nil
        btn.travelID = nil
        GPSArrow.LayoutTravelButton()
        return
    end

    if travelApplied.kind ~= kind or travelApplied.id ~= id or btn:GetAttribute("type") ~= kind then
        btn:SetAttribute("type", kind)
        if kind == "spell" then
            btn:SetAttribute("spell", id)
            btn:SetAttribute("item", nil)
        else
            btn:SetAttribute("item", id)
            btn:SetAttribute("spell", nil)
        end
    end
    btn.travelKind = kind
    btn.travelID = id
    btn.travelName = pending.name
    btn.travelDest = pending.dest
    local usable = pending.usable
    local start, duration = ReadCooldown(kind, id)
    if start then
        usable = usable and not CooldownActive(start, duration)
    end
    btn.travelUsable = usable
    PaintTravelButton(btn, kind, id, usable, start, duration)
    GPSArrow.LayoutTravelButton()
end

local function QueueTravelAction(opts)
    local kind = opts and opts.travelKind or nil
    local id = opts and opts.travelID or nil
    if kind ~= "spell" and kind ~= "item" then
        kind, id = nil, nil
    end
    if type(id) ~= "number" then
        id = tonumber(id)
    end
    if not id then
        kind = nil
    end
    local usable = false
    if kind == "spell" then
        usable = SpellIsKnown(id)
    elseif kind == "item" then
        usable = ItemOwned(id)
    end
    if not travelPending then
        travelPending = {}
    end
    travelPending.kind = kind
    travelPending.id = id
    travelPending.name = opts and opts.travelName or nil
    travelPending.dest = opts and opts.travelDest or nil
    travelPending.usable = usable
    GPSArrow.ApplyTravelAction()
end

local function EnsureCard()
    if card then
        return card
    end
    local f = CreateFrame("Button", "XiusCoreGPSArrow", UIParent)
    f:SetSize(244, 56)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("RightButtonUp")
    PaintClassicCard(f)

    local dial = f:CreateTexture(nil, "ARTWORK", nil, 0)
    dial:SetSize(32, 32)
    dial:SetPoint("LEFT", f, "LEFT", 12, 0)
    dial:SetColorTexture(0.05, 0.045, 0.04, 0.90)
    if f.CreateMaskTexture and dial.AddMaskTexture then
        local mask = f:CreateMaskTexture()
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(dial)
        dial:AddMaskTexture(mask)
    end
    dial:Hide()
    f.dial = dial

    local ring = f:CreateTexture(nil, "OVERLAY", nil, 1)
    ring:SetSize(46, 46)
    ring:SetPoint("CENTER", dial, "CENTER", 0, 0)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetTexCoord(0.0, 0.60, 0.0, 0.60)
    ring:Hide()
    f.ring = ring

    local texShadow = f:CreateTexture(nil, "ARTWORK", nil, 1)
    texShadow:SetSize(36, 36)
    texShadow:SetPoint("CENTER", dial, "CENTER", 1.5, -1.5)
    texShadow:SetTexture(STYLES.classic)
    texShadow:SetVertexColor(0, 0, 0, 0.55)
    texShadow:Hide()
    f.texShadow = texShadow

    local tex = f:CreateTexture(nil, "ARTWORK", nil, 2)
    tex:SetSize(28, 28)
    tex:SetPoint("CENTER", dial, "CENTER", 0, 0)
    tex:SetTexture(STYLES.compass)
    f.tex = tex

    local sep = f:CreateTexture(nil, "BORDER", nil, 4)
    sep:SetWidth(1)
    sep:SetPoint("TOPLEFT", f, "TOPLEFT", 54, -9)
    sep:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 54, 9)
    sep:SetColorTexture(0.76, 0.62, 0.28, 0.45)
    f.sep = sep

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -10)
    icon:SetTexture(FLIGHT_TEX)
    icon:Hide()
    f.icon = icon

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -9)
    title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -22, -9)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetTextColor(1, 0.84, 0.22)
    title:SetShadowOffset(1, -1)
    title:SetShadowColor(0, 0, 0, 1)
    f.title = title

    local detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -26)
    detail:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    detail:SetJustifyH("LEFT")
    detail:SetWordWrap(false)
    detail:SetTextColor(0.92, 0.90, 0.85)
    detail:SetShadowOffset(1, -1)
    detail:SetShadowColor(0, 0, 0, 1)
    f.detail = detail

    local dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dist:SetPoint("TOPLEFT", detail, "BOTTOMLEFT", 0, -1)
    dist:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    dist:SetJustifyH("LEFT")
    dist:SetTextColor(0.65, 0.88, 1)
    dist:SetShadowOffset(1, -1)
    dist:SetShadowColor(0, 0, 0, 1)
    f.dist = dist

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(14, 14)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    f.closeBtn = closeBtn
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    closeTxt:SetPoint("CENTER", 0, 0)
    closeTxt:SetText("x")
    closeTxt:SetTextColor(0.78, 0.68, 0.48)
    closeBtn:SetScript("OnEnter", function() closeTxt:SetTextColor(1, 0.35, 0.30) end)
    closeBtn:SetScript("OnLeave", function() closeTxt:SetTextColor(0.78, 0.68, 0.48) end)

    local function HandleDismiss(isRightClick)
        if activeOwner and owners[activeOwner] then
            local opts = owners[activeOwner]
            local cb = isRightClick and (opts.onRightClick or opts.onDisable or opts.onClose) or opts.onClose
            owners[activeOwner] = nil
            if type(cb) == "function" then
                pcall(cb)
            end
            GPSArrow.Refresh()
        end
    end
    closeBtn:SetScript("OnClick", function() HandleDismiss(false) end)
    f:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            HandleDismiss(true)
        end
    end)

    f:SetScript("OnDragStart", function(self)
        local gdb = GetDB()
        if not (gdb and gdb.locked) then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos()
    end)

    card = f
    EnsureTravelWatch()
    ApplyPosition()
    EnsureTravelButton(f)
    f:Hide()

    if type(XiusUI.RegisterMover) == "function" then
        pcall(XiusUI.RegisterMover, XiusUI, "XiusGPSArrow", f, "Xius GPS Arrow", nil, GPSArrow.ResetPosition, SavePos)
    end
    return f
end

function GPSArrow.Refresh()
    local name, opts = PickActiveOwner()
    activeOwner = name
    if not enabled or not opts then
        if card and card:IsShown() then
            if InLockdown() then
                pendingLayoutUpdate = true
                EnsureTravelWatch()
            else
                card:Hide()
            end
        end
        QueueTravelAction(nil)
        return
    end

    local f = EnsureCard()
    EnsureThemeCallback()
    if not f:IsShown() then
        if InLockdown() then
            pendingLayoutUpdate = true
            EnsureTravelWatch()
        else
            f:Show()
        end
    end

    local scale = type(opts.scale) == "number" and opts.scale or 1
    if scale < 0.6 then scale = 0.6 elseif scale > 2.0 then scale = 2.0 end
    if lastState.scale ~= scale then
        if InLockdown() then
            pendingSizeUpdate = true
            EnsureTravelWatch()
        else
            lastState.scale = scale
            f:SetScale(scale)
        end
    end

    local gdb = GetDB()
    local rawStyle = opts.style or userStyle or (gdb and gdb.style) or "auto"
    local style = ResolveStyle(rawStyle)
    local showBox
    if userShowBox ~= nil then
        showBox = userShowBox
    elseif gdb and gdb.showBox ~= nil then
        showBox = gdb.showBox ~= false
    elseif opts.showBox ~= nil then
        showBox = opts.showBox ~= false
    else
        showBox = true
    end
    local layout = userLayout or (gdb and gdb.layout) or opts.layout or "card"
    if layout ~= "stacked" then
        layout = "card"
    end

    local heading = opts.heading or "Destination"
    local detail = opts.detail or ""
    if layout == "stacked" then
        heading, detail = CleanStackedText(heading, detail)
    end
    local hasDetail = (detail ~= "")
    local flying = opts.flying and true or false
    local travelWanted = (opts.travelKind == "spell" or opts.travelKind == "item") and opts.travelID and true or false

    local layoutDirty = (lastState.layout ~= layout) or (lastState.showBox ~= showBox)
        or (lastState.flying ~= flying) or (lastState.hasDetail ~= hasDetail)
        or (lastState.travelWanted ~= travelWanted)
    lastState.travelWanted = travelWanted

    if lastState.style ~= style then
        lastState.style = style
        lastState.colorKey = nil
        if style == "compass" then
            f.dial:Show()
            f.ring:Show()
            if f.texShadow then f.texShadow:Hide() end
            f.tex:SetSize(22, 22)
            f.tex:SetTexture(STYLES.compass)
            if f.tex.SetDesaturated then f.tex:SetDesaturated(false) end
        elseif style == "classic" then
            f.dial:Hide()
            f.ring:Hide()
            f.tex:SetSize(36, 36)
            f.tex:SetTexture(STYLES.classic)
            if f.tex.SetDesaturated then f.tex:SetDesaturated(true) end
            if f.texShadow then
                f.texShadow:SetSize(36, 36)
                f.texShadow:SetTexture(STYLES.classic)
                f.texShadow:Show()
            end
        else
            f.dial:Hide()
            f.ring:Hide()
            if f.texShadow then f.texShadow:Hide() end
            f.tex:SetSize(24, 24)
            f.tex:SetTexture(STYLES.compass)
            if f.tex.SetDesaturated then f.tex:SetDesaturated(false) end
        end

        if style == "classic" then
            if f.title then f.title:SetTextColor(1.00, 0.82, 0.00) end
            if f.detail then f.detail:SetTextColor(0.96, 0.94, 0.88) end
            if f.dist then f.dist:SetTextColor(0.92, 0.86, 0.68) end
        else
            if f.title then f.title:SetTextColor(1.00, 0.84, 0.22) end
            if f.detail then f.detail:SetTextColor(0.92, 0.90, 0.85) end
            if f.dist then f.dist:SetTextColor(0.65, 0.88, 1.00) end
        end
    end

    if layoutDirty then
        lastState.layout = layout
        lastState.showBox = showBox
        lastState.flying = flying
        lastState.hasDetail = hasDetail

        if f._boxTex then
            for i = 1, #f._boxTex do
                f._boxTex[i]:SetShown(showBox)
            end
        end
        if f.closeBtn then
            f.closeBtn:SetShown(showBox)
        end
        if f.sep then
            f.sep:SetShown(showBox and layout == "card")
        end

        local wantOutline = not showBox
        SetFontOutline(f.title, wantOutline)
        SetFontOutline(f.detail, wantOutline)
        SetFontOutline(f.dist, wantOutline)

        f.dial:ClearAllPoints()
        f.title:ClearAllPoints()
        f.detail:ClearAllPoints()
        f.dist:ClearAllPoints()

        if layout == "stacked" then
            f.dial:SetPoint("TOP", f, "TOP", 0, -6)
            f.icon:SetShown(false)

            -- Anchor text strictly downward from f.dial:BOTTOM so the arrow is never
            -- squished or overlapped when a 3rd text line (NPC / subtitle) appears.
            f.title:SetPoint("TOP", f.dial, "BOTTOM", 0, -6)
            f.title:SetPoint("LEFT", f, "LEFT", 8, 0)
            f.title:SetPoint("RIGHT", f, "RIGHT", -8, 0)
            f.title:SetJustifyH("CENTER")

            if hasDetail then
                f.detail:Show()
                f.detail:SetPoint("TOP", f.title, "BOTTOM", 0, -2)
                f.detail:SetPoint("LEFT", f, "LEFT", 8, 0)
                f.detail:SetPoint("RIGHT", f, "RIGHT", -8, 0)
                f.detail:SetJustifyH("CENTER")
                f.dist:SetPoint("TOP", f.detail, "BOTTOM", 0, -2)
                f.dist:SetPoint("LEFT", f, "LEFT", 8, 0)
                f.dist:SetPoint("RIGHT", f, "RIGHT", -8, 0)
            else
                f.detail:Hide()
                f.dist:SetPoint("TOP", f.title, "BOTTOM", 0, -2)
                f.dist:SetPoint("LEFT", f, "LEFT", 8, 0)
                f.dist:SetPoint("RIGHT", f, "RIGHT", -8, 0)
            end
            f.dist:SetJustifyH("CENTER")

            local dialH = (f.dial and f.dial.GetHeight and f.dial:GetHeight()) or 32
            local minH = floor(dialH + (hasDetail and 62 or 46) + 0.5)
            local curW = (f.GetWidth and f:GetWidth()) or 166
            SafeSetSize(f, curW > 166 and curW or 166, minH)
        else
            SafeSetSize(f, 244, 56)
            f.dial:SetPoint("LEFT", f, "LEFT", 12, 0)
            f.icon:SetShown(flying)

            f.title:SetPoint("TOPLEFT", f, "TOPLEFT", flying and 80 or 62, -9)
            f.title:SetPoint("TOPRIGHT", f, "TOPRIGHT", showBox and -22 or -8, -9)
            f.title:SetJustifyH("LEFT")

            f.detail:Show()
            f.detail:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -26)
            f.detail:SetPoint("RIGHT", f, "RIGHT", -10, 0)
            f.detail:SetJustifyH("LEFT")

            f.dist:SetPoint("TOPLEFT", f.detail, "BOTTOMLEFT", 0, -1)
            f.dist:SetPoint("RIGHT", f, "RIGHT", -10, 0)
            f.dist:SetJustifyH("LEFT")
        end
    end

    local rot = opts.rotation
    if type(rot) == "number" and f.tex.SetRotation then
        if not lastState.rot or abs(rot - lastState.rot) >= 0.015 then
            lastState.rot = rot
            f.tex:SetRotation(rot)
            if f.texShadow and f.texShadow.SetRotation then
                f.texShadow:SetRotation(rot)
            end
        end
    end

    local colorKey
    local cr, cg, cb
    if style == "classic" then
        colorKey = "classic_gray"
        cr, cg, cb = CLASSIC_GRAY_TINT[1], CLASSIC_GRAY_TINT[2], CLASSIC_GRAY_TINT[3]
    elseif style == "minimal" and type(opts.color) ~= "table" then
        cr, cg, cb = DynamicModernColor(rot, opts.kind)
        colorKey = "modern:" .. cr .. ":" .. cg .. ":" .. cb
    elseif type(opts.color) == "table" then
        cr, cg, cb = opts.color[1] or 1, opts.color[2] or 1, opts.color[3] or 1
        colorKey = "custom:" .. cr .. ":" .. cg .. ":" .. cb
    else
        colorKey = opts.kind or "travel"
        local c = KIND_COLORS[colorKey] or KIND_COLORS.travel
        cr, cg, cb = c[1] or 1, c[2] or 1, c[3] or 1
    end
    if lastState.colorKey ~= colorKey then
        lastState.colorKey = colorKey
        f.tex:SetVertexColor(cr, cg, cb, 1)
    end

    if lastState.heading ~= heading then
        lastState.heading = heading
        f.title:SetText(heading)
    end

    if lastState.detail ~= detail then
        lastState.detail = detail
        f.detail:SetText(detail)
    end

    local distText = opts.distText or ""
    if lastState.dist ~= distText then
        lastState.dist = distText
        f.dist:SetText(distText)
    end

    QueueTravelAction(opts)
end

function GPSArrow.SetTarget(owner, opts)
    if type(owner) ~= "string" or owner == "" then
        return
    end
    if type(opts) ~= "table" then
        owners[owner] = nil
    else
        owners[owner] = opts
    end
    GPSArrow.Refresh()
end

function GPSArrow.ClearTarget(owner)
    if type(owner) ~= "string" or owner == "" then
        return
    end
    if owners[owner] ~= nil then
        owners[owner] = nil
        GPSArrow.Refresh()
    end
end

function GPSArrow.SetEnabled(flag)
    enabled = flag and true or false
    GPSArrow.Refresh()
end

function GPSArrow.SetDisplayOptions(opts)
    if type(opts) ~= "table" then
        return
    end
    local gdb = GetDB()
    if opts.style == "auto" or opts.style == "minimal" or opts.style == "classic" or opts.style == "compass" then
        userStyle = opts.style
        if gdb then gdb.style = opts.style end
    end
    if opts.showBox ~= nil then
        userShowBox = opts.showBox and true or false
        if gdb then gdb.showBox = userShowBox end
    end
    if opts.layout == "card" or opts.layout == "stacked" then
        userLayout = opts.layout
        if gdb then gdb.layout = opts.layout end
    end
    GPSArrow.Refresh()
end

function GPSArrow.SetStyle(style)
    GPSArrow.SetDisplayOptions({ style = style })
end

function GPSArrow.GetStyle()
    local gdb = GetDB()
    return userStyle or (gdb and gdb.style) or "auto"
end

function GPSArrow.SetLocked(flag)
    local gdb = GetDB()
    if gdb then
        gdb.locked = flag and true or false
    end
end

function GPSArrow.ResetPosition()
    local gdb = GetDB()
    if gdb then
        gdb.pos = nil
    end
    ApplyPosition()
end
