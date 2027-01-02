--[[
    Xius Core — Square Minimap (Quality of Life)
    Swaps the round Minimap mask for a square mask, hides default round ring
    textures safely, draws a 3-theme-aware square border tightly anchored to
    Minimap, and wraps/restores GetMinimapShape() cleanly.
    Combat-safe (defers protected calls to PLAYER_REGEN_ENABLED), secret-safe,
    and uses weak-keyed side tables for all Blizzard-frame metadata.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local setmetatable = setmetatable

local CreateFrame = CreateFrame

local SM = {}
ns.SquareMinimap = SM
if _G.XiusCore then
    _G.XiusCore.SquareMinimap = SM
end

local SQUARE_MASK = "Interface\\ChatFrame\\ChatFrameBackground"
local DEFAULT_ROUND_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local LEGACY_BROKEN_MASK = "Textures\\MinimapMask"
local FLAT_TEX = "Interface\\Buttons\\WHITE8X8"
local TOOLTIP_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"

local ringOrigShown = setmetatable({}, { __mode = "k" })
local borderFrame = nil
local borderEdges = nil
local origMaskTexture = nil
local maskCaptured = false
local origGetMinimapShape = nil
local shapeWrapped = false
local appliedSquare = false
local pendingApply = false
local themeRegistered = false

local function IsSecret(v)
    local fn = _G.issecretvalue
    if type(fn) == "function" then
        local ok, res = pcall(fn, v)
        if ok and res then
            return true
        end
    end
    return false
end

local function SafeStr(v)
    if type(v) ~= "string" or IsSecret(v) then
        return nil
    end
    return v
end

local function InCombat()
    local fn = _G.InCombatLockdown
    if type(fn) == "function" then
        local ok, locked = pcall(fn)
        if ok and not IsSecret(locked) and locked then
            return true
        end
    end
    return false
end

local function EnsureDB()
    local xui = _G.XiusUI
    local qolMod = type(xui) == "table" and type(xui.modules) == "table" and xui.modules.QoL or nil
    if type(qolMod) == "table" and type(qolMod.GetDB) == "function" then
        local ok, db = pcall(qolMod.GetDB, qolMod)
        if ok and type(db) == "table" then
            if db.squareMinimap == nil then
                db.squareMinimap = false
            end
            return db
        end
    end
    local root = (type(_G.XiusCoreDB) == "table" and _G.XiusCoreDB)
        or (type(_G.XiusUIDB) == "table" and _G.XiusUIDB)
        or nil
    if type(root) ~= "table" then
        return nil
    end
    if type(root.qol) ~= "table" then
        root.qol = {}
    end
    if root.qol.squareMinimap == nil then
        root.qol.squareMinimap = false
    end
    return root.qol
end

function SM.IsEnabled()
    local qol = EnsureDB()
    return (qol and qol.squareMinimap == true) and true or false
end

local function GetRoundRingTextures()
    local list = {}
    local function add(obj)
        if type(obj) == "table" and type(obj.Hide) == "function" and type(obj.Show) == "function" then
            list[#list + 1] = obj
        end
    end
    add(_G.MinimapBorder)
    add(_G.MinimapCompassTexture)
    add(_G.MinimapCompassTextureUnderlay)
    ---@type any
    local mm = _G.Minimap
    if type(mm) == "table" then
        add(mm.CompassTexture)
        add(mm.Border)
    end
    local cluster = _G.MinimapCluster
    if type(cluster) == "table" then
        add(cluster.BorderTop)
    end
    return list
end

local function EnsureBorderFrame()
    if borderFrame then
        return borderFrame
    end
    local mm = _G.Minimap
    if type(mm) ~= "table" or type(CreateFrame) ~= "function" then
        return nil
    end
    local tmpl = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusCoreSquareMinimapBorder", mm, tmpl)
    if not f then
        return nil
    end
    pcall(f.SetFrameStrata, f, "MEDIUM")
    if type(mm.GetFrameLevel) == "function" then
        local okL, lvl = pcall(mm.GetFrameLevel, mm)
        if okL and type(lvl) == "number" and not IsSecret(lvl) then
            pcall(f.SetFrameLevel, f, lvl + 2)
        end
    end
    if type(f.EnableMouse) == "function" then
        pcall(f.EnableMouse, f, false)
    end
    if type(f.ClearAllPoints) == "function" then
        pcall(f.ClearAllPoints, f)
    end
    if type(f.SetPoint) == "function" then
        pcall(f.SetPoint, f, "TOPLEFT", mm, "TOPLEFT", -2, 2)
        pcall(f.SetPoint, f, "BOTTOMRIGHT", mm, "BOTTOMRIGHT", 2, -2)
    end
    if type(f.SetBackdrop) ~= "function" and type(f.CreateTexture) == "function" then
        local edges = {}
        local defs = {
            { p1 = "TOPLEFT", p2 = "TOPRIGHT", w = nil, h = 1 },
            { p1 = "BOTTOMLEFT", p2 = "BOTTOMRIGHT", w = nil, h = 1 },
            { p1 = "TOPLEFT", p2 = "BOTTOMLEFT", w = 1, h = nil },
            { p1 = "TOPRIGHT", p2 = "BOTTOMRIGHT", w = 1, h = nil },
        }
        for i = 1, 4 do
            local okE, e = pcall(f.CreateTexture, f, nil, "OVERLAY")
            if okE and type(e) == "table" then
                local d = defs[i]
                pcall(e.SetPoint, e, d.p1, f, d.p1, 0, 0)
                pcall(e.SetPoint, e, d.p2, f, d.p2, 0, 0)
                if d.w then pcall(e.SetWidth, e, d.w) end
                if d.h then pcall(e.SetHeight, e, d.h) end
                edges[#edges + 1] = e
            end
        end
        borderEdges = edges
    end
    borderFrame = f
    return f
end

function SM.ApplyTheme()
    if not borderFrame then
        return false
    end
    local core = _G.XiusCore
    local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
    local brR = tok and tok.borderR or 0.651
    local brG = tok and tok.borderG or 0.545
    local brB = tok and tok.borderB or 0.294
    local brA = tok and tok.borderA or 0.95
    local isDark = tok and tok.isDark or false
    local isClassic = tok and tok.isClassic or false

    if type(borderFrame.SetBackdrop) == "function" then
        if isDark then
            pcall(borderFrame.SetBackdrop, borderFrame, {
                bgFile = nil,
                edgeFile = FLAT_TEX,
                tile = false,
                edgeSize = 1,
                insets = { left = 0, right = 0, top = 0, bottom = 0 },
            })
        elseif isClassic then
            pcall(borderFrame.SetBackdrop, borderFrame, {
                bgFile = nil,
                edgeFile = TOOLTIP_EDGE,
                tile = false,
                edgeSize = 12,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
        else
            pcall(borderFrame.SetBackdrop, borderFrame, {
                bgFile = nil,
                edgeFile = TOOLTIP_EDGE,
                tile = false,
                edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
        end
        if type(borderFrame.SetBackdropBorderColor) == "function" then
            pcall(borderFrame.SetBackdropBorderColor, borderFrame, brR, brG, brB, brA)
        end
    elseif borderEdges then
        for i = 1, #borderEdges do
            local e = borderEdges[i]
            if type(e.SetColorTexture) == "function" then
                pcall(e.SetColorTexture, e, brR, brG, brB, brA)
            end
        end
    end
    return true
end

local function EnsureThemeCallback()
    if themeRegistered then
        return
    end
    local core = _G.XiusCore
    if type(core) == "table" and type(core.RegisterThemeCallback) == "function" then
        themeRegistered = true
        core:RegisterThemeCallback("XiusCore_SquareMinimap", function()
            if borderFrame and SM.IsEnabled() then
                SM.ApplyTheme()
            end
        end)
    end
end

local eventFrame = type(CreateFrame) == "function" and CreateFrame("Frame") or nil

local function QueueCombatFlush()
    pendingApply = true
    if eventFrame and type(eventFrame.RegisterEvent) == "function" then
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    end
end

local function SquareShapeFn()
    return "SQUARE"
end

function SM.Apply()
    if InCombat() then
        QueueCombatFlush()
        return false
    end
    pendingApply = false
    EnsureThemeCallback()

    ---@type any
    local mm = _G.Minimap
    if type(mm) ~= "table" then
        return false
    end

    local wantSquare = SM.IsEnabled()
    if wantSquare then
        if not maskCaptured then
            maskCaptured = true
            if type(mm.GetMaskTexture) == "function" then
                local okM, curMask = pcall(mm.GetMaskTexture, mm)
                local clean = okM and SafeStr(curMask) or nil
                if clean and clean ~= "" and clean ~= SQUARE_MASK and clean ~= LEGACY_BROKEN_MASK then
                    origMaskTexture = clean
                end
            end
            if not origMaskTexture or origMaskTexture == "" then
                origMaskTexture = DEFAULT_ROUND_MASK
            end
        end
        if type(mm.SetMaskTexture) == "function" then
            pcall(mm.SetMaskTexture, mm, SQUARE_MASK)
        end
        if type(mm.SetAlpha) == "function" then
            pcall(mm.SetAlpha, mm, 1)
        end
        if type(mm.Show) == "function" then
            pcall(mm.Show, mm)
        end

        local rings = GetRoundRingTextures()
        for i = 1, #rings do
            local r = rings[i]
            if ringOrigShown[r] == nil and type(r.IsShown) == "function" then
                local okS, shown = pcall(r.IsShown, r)
                ringOrigShown[r] = (okS and not IsSecret(shown) and shown == true) and true or false
            end
            pcall(r.Hide, r)
        end

        local bf = EnsureBorderFrame()
        if bf then
            SM.ApplyTheme()
            if type(bf.Show) == "function" then
                pcall(bf.Show, bf)
            end
        end

        if not shapeWrapped then
            local prev = _G.GetMinimapShape
            if type(prev) == "function" and prev ~= SquareShapeFn then
                origGetMinimapShape = prev
            end
            _G.GetMinimapShape = SquareShapeFn
            shapeWrapped = true
        end
        appliedSquare = true
    elseif appliedSquare or shapeWrapped or borderFrame then
        local roundMask = (type(origMaskTexture) == "string" and origMaskTexture ~= "" and origMaskTexture ~= SQUARE_MASK and origMaskTexture ~= LEGACY_BROKEN_MASK)
            and origMaskTexture or DEFAULT_ROUND_MASK
        if type(mm.SetMaskTexture) == "function" then
            pcall(mm.SetMaskTexture, mm, roundMask)
        end
        if type(mm.SetAlpha) == "function" then
            pcall(mm.SetAlpha, mm, 1)
        end
        if type(mm.Show) == "function" then
            pcall(mm.Show, mm)
        end
        local rings = GetRoundRingTextures()
        for i = 1, #rings do
            local r = rings[i]
            local wasShown = ringOrigShown[r]
            if wasShown == nil or wasShown == true then
                pcall(r.Show, r)
            end
            ringOrigShown[r] = nil
        end
        if borderFrame and type(borderFrame.Hide) == "function" then
            pcall(borderFrame.Hide, borderFrame)
        end
        if shapeWrapped then
            if type(origGetMinimapShape) == "function" then
                _G.GetMinimapShape = origGetMinimapShape
            else
                _G.GetMinimapShape = function()
                    return "ROUND"
                end
            end
            shapeWrapped = false
        end
        appliedSquare = false
    end
    return true
end

function SM.SetEnabled(value)
    local qol = EnsureDB()
    if qol then
        qol.squareMinimap = value and true or false
    end
    return SM.Apply()
end

function SM.GetBorderFrame()
    return borderFrame
end

if eventFrame and type(eventFrame.RegisterEvent) == "function" and type(eventFrame.SetScript) == "function" then
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_ENTERING_WORLD")
    eventFrame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_ENTERING_WORLD" then
            SM.Apply()
        elseif event == "PLAYER_REGEN_ENABLED" then
            pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
            if pendingApply then
                SM.Apply()
            end
        end
    end)
end
