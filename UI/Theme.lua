--[[
    Xius Core — Centralized 3-Theme Token Architecture & Zero-Taint Skinning Helpers
    Styles:
      - "blizzard_modern" (Blizzard Modern: neutral dark-slate metallic #4A4A50, gold headers)
      - "classic_2005"    (Classic 2005: warm parchment/dialog gold borders, classic status bars)
      - "modern_dark"     (Modern Dark: flat obsidian surfaces, crisp 1px borders, high contrast)

    Public API on XiusCore:
      XiusCore:NormalizeStyle(raw)
      XiusCore:GetActiveStyle()
      XiusCore:SetActiveStyle(styleId)
      XiusCore:GetThemeTokens(styleId)
      XiusCore:RegisterThemeCallback(ownerKey, fn)
      XiusCore:UnregisterThemeCallback(ownerKey)
      XiusCore:ApplyPanelBackdrop(frame, variant)
      XiusCore:ApplyButtonStyle(btn, variant)
      XiusCore:ApplyInputStyle(editBox)
      XiusCore:ApplyDropdownStyle(dd)
      XiusCore:ApplyTabStyle(tab, active)
      XiusCore:ApplyScrollbarStyle(scrollFrame)
      XiusCore:ApplyHeaderFont(fontString)
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local setmetatable = setmetatable

local CreateFrame = CreateFrame

local core = _G.XiusCore or {}
local Theme = {}
ns.Theme = Theme
core.Theme = Theme

---------------------------------------------------------------------------
-- Secret-value & combat guards
---------------------------------------------------------------------------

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

---------------------------------------------------------------------------
-- Style IDs, Legacy Migration, and Flat Pre-Allocated Token Tables
---------------------------------------------------------------------------

Theme.STYLES = {
    { value = "blizzard_modern", text = "Blizzard Modern" },
    { value = "classic_2005", text = "Classic 2005" },
    { value = "modern_dark", text = "Modern Dark" },
}

local LEGACY_MAP = {
    blizzard_modern = "blizzard_modern",
    modern = "blizzard_modern",
    default = "blizzard_modern",
    classic_2005 = "classic_2005",
    blizzard_classic = "classic_2005",
    classic = "classic_2005",
    modern_dark = "modern_dark",
    dark = "modern_dark",
    minimal_dark = "modern_dark",
}

local function MakeReadOnly(tbl)
    return setmetatable({}, {
        __index = tbl,
        __newindex = function()
            error("XiusCore theme tokens are read-only", 2)
        end,
        __pairs = function()
            return pairs(tbl)
        end,
        __metatable = false,
    })
end

local FLAT_TEX = "Interface\\Buttons\\WHITE8X8"
local DIALOG_BG = "Interface\\DialogFrame\\UI-DialogBox-Background"
local DIALOG_BG_DARK = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark"
local DIALOG_EDGE = "Interface\\DialogFrame\\UI-DialogBox-Border"
local TOOLTIP_BG = "Interface\\Tooltips\\UI-Tooltip-Background"
local TOOLTIP_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local SLIDER_EDGE = "Interface\\Buttons\\UI-SliderBar-Border"
local CLASSIC_TAB_GLOW = "Interface\\Buttons\\UI-Listbox-Highlight2"
local FRIZQT_FONT = "Fonts\\FRIZQT__.TTF"
local MORPHEUS_FONT = "Fonts\\MORPHEUS.TTF"
local ARIALN_FONT = "Fonts\\ARIALN.TTF"

local RAW_TOKENS = {
    blizzard_modern = {
        id = "blizzard_modern",
        label = "Blizzard Modern",
        isClassic = false,
        isDark = false,
        -- Outer warm obsidian (#0E0C0A @ 0.92) & recessed inner panes (#15120F)
        bgR = 0.055, bgG = 0.047, bgB = 0.039, bgA = 0.92,
        panelR = 0.082, panelG = 0.071, panelB = 0.059, panelA = 0.88,
        insetR = 0.035, insetG = 0.031, insetB = 0.027, insetA = 0.92,
        hudR = 0.055, hudG = 0.047, hudB = 0.039, hudA = 0.84,
        -- Crisp metallic bronze beveled border (#A68B4B) & muted bronze (#6E5C34)
        borderR = 0.651, borderG = 0.545, borderB = 0.294, borderA = 0.95,
        borderDimR = 0.431, borderDimG = 0.361, borderDimB = 0.204, borderDimA = 0.85,
        -- Secondary warm slate (#26211B) & primary brushed crimson/rust (#6E2320 / #8A2C28 / #4D1816)
        btnR = 0.149, btnG = 0.129, btnB = 0.106, btnA = 0.94,
        btnHoverR = 0.212, btnHoverG = 0.184, btnHoverB = 0.149, btnHoverA = 0.98,
        btnPressedR = 0.110, btnPressedG = 0.094, btnPressedB = 0.078, btnPressedA = 0.98,
        btnPrimaryR = 0.431, btnPrimaryG = 0.137, btnPrimaryB = 0.125, btnPrimaryA = 0.96,
        btnPrimaryHoverR = 0.541, btnPrimaryHoverG = 0.173, btnPrimaryHoverB = 0.157, btnPrimaryHoverA = 0.98,
        btnPrimaryPressedR = 0.302, btnPrimaryPressedG = 0.094, btnPrimaryPressedB = 0.086, btnPrimaryPressedA = 0.98,
        btnDangerR = 0.431, btnDangerG = 0.110, btnDangerB = 0.110, btnDangerA = 0.96,
        btnTextR = 0.949, btnTextG = 0.902, btnTextB = 0.788, btnTextA = 1.00, -- #F2E6C9
        -- Recessed dark input wells (#090807), active tabs (#1E1914 + #FFD100), slim scrollbars
        inputR = 0.035, inputG = 0.031, inputB = 0.027, inputA = 0.94,
        tabActiveR = 0.118, tabActiveG = 0.098, tabActiveB = 0.078, tabActiveA = 0.96,
        tabIdleR = 0.068, tabIdleG = 0.058, tabIdleB = 0.048, tabIdleA = 0.84,
        sidebarMarkW = 2,
        scrollTrackR = 0.035, scrollTrackG = 0.031, scrollTrackB = 0.027, scrollTrackA = 0.78,
        scrollThumbR = 0.651, scrollThumbG = 0.545, scrollThumbB = 0.294, scrollThumbA = 0.92,
        -- Typography: FRIZQT__.TTF #FFD100 headers + #E6DFD3 high-contrast body
        headerR = 1.00, headerG = 0.82, headerB = 0.00, headerA = 1.00, -- #FFD100
        headerBarR = 0.118, headerBarG = 0.098, headerBarB = 0.078, headerBarA = 0.96,
        headerRuleR = 0.651, headerRuleG = 0.545, headerRuleB = 0.294, headerRuleA = 0.85,
        titleFontSize = 12,
        textR = 0.902, textG = 0.875, textB = 0.827, textA = 1.00,      -- #E6DFD3
        mutedR = 0.560, mutedG = 0.525, mutedB = 0.470, mutedA = 1.00,
        accentR = 1.00, accentG = 0.82, accentB = 0.00, accentA = 1.00, -- #FFD100
        -- Textures, fonts & spacing metrics (4px base)
        bgTexture = FLAT_TEX,
        edgeTexture = FLAT_TEX,
        statusBarTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        headerFontPath = FRIZQT_FONT,
        headerFontSize = 13,
        headerFont = "GameFontNormal",
        bodyFont = "GameFontHighlight",
        smallFont = "GameFontHighlightSmall",
        disabledFont = "GameFontDisable",
        edgeSize = 1,
        inset = 1,
        sliceMargin = 8,
        rowGap = 4,
        sectionPad = 8,
        outerMargin = 16,
        backdropWindow = { bgFile = FLAT_TEX, edgeFile = TOOLTIP_EDGE, tile = false, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } },
        backdropPanel = { bgFile = FLAT_TEX, edgeFile = FLAT_TEX, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
        backdropControl = { bgFile = FLAT_TEX, edgeFile = FLAT_TEX, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
    },

    classic_2005 = {
        id = "classic_2005",
        label = "Classic 2005",
        isClassic = true,
        isDark = false,
        -- Authentic 2005 warm dark-charcoal/brown (#171410) & classic stone/parchment borders
        bgR = 0.090, bgG = 0.078, bgB = 0.063, bgA = 0.94,
        panelR = 0.102, panelG = 0.086, panelB = 0.063, panelA = 0.86,
        insetR = 0.055, insetG = 0.050, insetB = 0.043, insetA = 0.90,
        hudR = 0.071, hudG = 0.071, hudB = 0.071, hudA = 0.84,
        borderR = 0.86, borderG = 0.72, borderB = 0.34, borderA = 0.95,
        borderDimR = 0.62, borderDimG = 0.56, borderDimB = 0.42, borderDimA = 0.85,
        -- Classic 2005 beveled red buttons (#7A1212 normal, #991A1A hover, #540B0B pressed)
        btnR = 0.478, btnG = 0.071, btnB = 0.071, btnA = 0.96,
        btnHoverR = 0.600, btnHoverG = 0.102, btnHoverB = 0.102, btnHoverA = 0.98,
        btnPressedR = 0.329, btnPressedG = 0.043, btnPressedB = 0.043, btnPressedA = 0.98,
        btnPrimaryR = 0.478, btnPrimaryG = 0.071, btnPrimaryB = 0.071, btnPrimaryA = 0.98,
        btnPrimaryHoverR = 0.600, btnPrimaryHoverG = 0.102, btnPrimaryHoverB = 0.102, btnPrimaryHoverA = 1.00,
        btnPrimaryPressedR = 0.329, btnPrimaryPressedG = 0.043, btnPrimaryPressedB = 0.043, btnPrimaryPressedA = 1.00,
        btnDangerR = 0.560, btnDangerG = 0.080, btnDangerB = 0.080, btnDangerA = 0.98,
        btnTextR = 1.00, btnTextG = 0.82, btnTextB = 0.00, btnTextA = 1.00, -- #FFD100 w/ 1px shadow
        btnDisabledR = 0.50, btnDisabledG = 0.50, btnDisabledB = 0.50, btnDisabledA = 1.00,
        inputR = 0.045, inputG = 0.040, inputB = 0.035, inputA = 0.94,
        tabActiveR = 0.24, tabActiveG = 0.18, tabActiveB = 0.10, tabActiveA = 0.94,
        tabIdleR = 0.11, tabIdleG = 0.09, tabIdleB = 0.06, tabIdleA = 0.84,
        tabGlowTex = CLASSIC_TAB_GLOW,
        sidebarMarkW = 3,
        scrollTrackR = 0.07, scrollTrackG = 0.06, scrollTrackB = 0.05, scrollTrackA = 0.82,
        scrollThumbR = 0.78, scrollThumbG = 0.64, scrollThumbB = 0.30, scrollThumbA = 0.95,
        -- Classic typography: FRIZQT__.TTF (#FFD100 headers, #FFFFFF text, #B8B0A0 desc) + optional MORPHEUS title
        headerR = 1.00, headerG = 0.82, headerB = 0.00, headerA = 1.00,
        headerBarR = 0.145, headerBarG = 0.118, headerBarB = 0.082, headerBarA = 0.95,
        headerRuleR = 0.86, headerRuleG = 0.72, headerRuleB = 0.34, headerRuleA = 0.90,
        titleFontSize = 12,
        textR = 1.00, textG = 1.00, textB = 1.00, textA = 1.00,
        mutedR = 0.722, mutedG = 0.690, mutedB = 0.627, mutedA = 1.00, -- #B8B0A0
        accentR = 1.00, accentG = 0.82, accentB = 0.00, accentA = 1.00,
        bgTexture = DIALOG_BG_DARK,
        edgeTexture = DIALOG_EDGE,
        dividerTexture = SLIDER_EDGE,
        statusBarTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        headerFontPath = FRIZQT_FONT,
        titleFontPath = MORPHEUS_FONT,
        headerFontSize = 13,
        headerFont = "GameFontNormal",
        bodyFont = "GameFontHighlight",
        smallFont = "GameFontHighlightSmall",
        disabledFont = "GameFontDisable",
        edgeSize = 16,
        inset = 4,
        rowGap = 4,
        sectionPad = 8,
        outerMargin = 16,
        backdropWindow = { bgFile = DIALOG_BG_DARK, edgeFile = DIALOG_EDGE, tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } },
        backdropPanel = { bgFile = DIALOG_BG, edgeFile = TOOLTIP_EDGE, tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } },
        backdropControl = { bgFile = TOOLTIP_BG, edgeFile = TOOLTIP_EDGE, tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } },
        backdropScrollbar = { bgFile = TOOLTIP_BG, edgeFile = SLIDER_EDGE, tile = true, tileSize = 16, edgeSize = 8, insets = { left = 2, right = 2, top = 2, bottom = 2 } },
    },

    modern_dark = {
        id = "modern_dark",
        label = "Modern Dark",
        isClassic = false,
        isDark = true,
        -- Flat matte WHITE8X8 surfaces: #101114 window (0.95), #16181D inner panes, #2A2E37 1px borders
        bgR = 0.063, bgG = 0.067, bgB = 0.078, bgA = 0.95,
        panelR = 0.086, panelG = 0.094, panelB = 0.114, panelA = 0.94,
        insetR = 0.043, insetG = 0.047, insetB = 0.059, insetA = 0.96,
        hudR = 0.063, hudG = 0.067, hudB = 0.078, hudA = 0.88,
        borderR = 0.165, borderG = 0.180, borderB = 0.216, borderA = 1.00,      -- #2A2E37
        borderDimR = 0.133, borderDimG = 0.149, borderDimB = 0.180, borderDimA = 0.92, -- #22262E
        btnBorderR = 0.196, btnBorderG = 0.220, btnBorderB = 0.271, btnBorderA = 1.00, -- #323845
        btnPrimaryBorderR = 0.294, btnPrimaryBorderG = 0.537, btnPrimaryBorderB = 0.780, btnPrimaryBorderA = 1.00, -- #4B89C7
        -- Secondary/utility/chips: matte cool-slate (#1E222A / #2A303B / #14171D); Primary: muted slate-blue (#25578A / #2F6CA8)
        btnR = 0.118, btnG = 0.133, btnB = 0.165, btnA = 0.96,                 -- #1E222A
        btnHoverR = 0.165, btnHoverG = 0.188, btnHoverB = 0.231, btnHoverA = 0.98, -- #2A303B
        btnPressedR = 0.078, btnPressedG = 0.090, btnPressedB = 0.114, btnPressedA = 0.98, -- #14171D
        btnPrimaryR = 0.145, btnPrimaryG = 0.341, btnPrimaryB = 0.541, btnPrimaryA = 0.96, -- #25578A
        btnPrimaryHoverR = 0.184, btnPrimaryHoverG = 0.424, btnPrimaryHoverB = 0.659, btnPrimaryHoverA = 0.98, -- #2F6CA8
        btnPrimaryPressedR = 0.110, btnPrimaryPressedG = 0.263, btnPrimaryPressedB = 0.420, btnPrimaryPressedA = 0.98, -- #1C436B
        btnDangerR = 0.360, btnDangerG = 0.130, btnDangerB = 0.145, btnDangerA = 0.96,
        btnTextR = 0.863, btnTextG = 0.886, btnTextB = 0.925, btnTextA = 1.00, -- #DCE2EC
        btnPrimaryTextR = 1.00, btnPrimaryTextG = 1.00, btnPrimaryTextB = 1.00, btnPrimaryTextA = 1.00, -- #FFFFFF
        btnDisabledR = 0.45, btnDisabledG = 0.48, btnDisabledB = 0.54, btnDisabledA = 1.00,
        -- Flat #0B0C0F inputs, #1D222B active tabs + #4B89C7 2px bar, ultra-slim 6px scrollbar (#14161B / #3E4654)
        inputR = 0.043, inputG = 0.047, inputB = 0.059, inputA = 0.96,
        tabActiveR = 0.114, tabActiveG = 0.133, tabActiveB = 0.169, tabActiveA = 0.96, -- #1D222B
        tabIdleR = 0.086, tabIdleG = 0.094, tabIdleB = 0.114, tabIdleA = 0.88,
        sidebarMarkW = 2,
        scrollWidth = 6,
        scrollTrackR = 0.078, scrollTrackG = 0.086, scrollTrackB = 0.106, scrollTrackA = 0.90, -- #14161B
        scrollThumbR = 0.243, scrollThumbG = 0.275, scrollThumbB = 0.329, scrollThumbA = 0.95, -- #3E4654
        -- Clean sans-serif ARIALN.TTF, unshadowed, #DCE2EC headers, #E8ECF2 text, #9AA3B2 muted
        headerR = 0.863, headerG = 0.886, headerB = 0.925, headerA = 1.00, -- #DCE2EC
        headerBarR = 0.086, headerBarG = 0.094, headerBarB = 0.114, headerBarA = 0.96, -- #16181D
        headerRuleR = 0.165, headerRuleG = 0.180, headerRuleB = 0.216, headerRuleA = 1.00, -- #2A2E37
        titleFontSize = 12,
        textR = 0.910, textG = 0.925, textB = 0.949, textA = 1.00,         -- #E8ECF2
        mutedR = 0.604, mutedG = 0.639, mutedB = 0.698, mutedA = 1.00,     -- #9AA3B2
        accentR = 0.294, accentG = 0.537, accentB = 0.780, accentA = 1.00, -- #4B89C7
        unshadowed = true,
        bgTexture = FLAT_TEX,
        edgeTexture = FLAT_TEX,
        statusBarTexture = FLAT_TEX,
        headerFontPath = ARIALN_FONT,
        headerFontSize = 13,
        headerFont = "GameFontNormal",
        bodyFont = "GameFontHighlight",
        smallFont = "GameFontHighlightSmall",
        disabledFont = "GameFontDisable",
        edgeSize = 1,
        inset = 1,
        rowGap = 4,
        sectionPad = 8,
        outerMargin = 16,
        backdropWindow = { bgFile = FLAT_TEX, edgeFile = FLAT_TEX, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
        backdropPanel = { bgFile = FLAT_TEX, edgeFile = FLAT_TEX, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
        backdropControl = { bgFile = FLAT_TEX, edgeFile = FLAT_TEX, tile = false, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } },
    },
}

local FROZEN_TOKENS = {
    blizzard_modern = MakeReadOnly(RAW_TOKENS.blizzard_modern),
    classic_2005 = MakeReadOnly(RAW_TOKENS.classic_2005),
    modern_dark = MakeReadOnly(RAW_TOKENS.modern_dark),
}

function Theme.NormalizeStyle(raw)
    local s = SafeStr(raw)
    if s and LEGACY_MAP[s] then
        return LEGACY_MAP[s]
    end
    return "blizzard_modern"
end

function Theme.GetActiveStyle()
    local db = _G.XiusCoreDB
    local general = (type(db) == "table" and type(db.general) == "table") and db.general or nil
    local raw = general and general.uiTheme or nil
    local norm = Theme.NormalizeStyle(raw)
    if general and raw ~= nil and raw ~= norm then
        general.uiTheme = norm
    end
    return norm
end

function Theme.GetThemeTokens(styleId)
    local norm = styleId ~= nil and Theme.NormalizeStyle(styleId) or Theme.GetActiveStyle()
    return FROZEN_TOKENS[norm] or FROZEN_TOKENS.blizzard_modern
end

---------------------------------------------------------------------------
-- Combat-Safe Callback Registry (Single Deferred Flush on PLAYER_REGEN_ENABLED)
---------------------------------------------------------------------------

local callbacks = {}
local pendingStyle = nil
local combatFrame = nil
local ReapplyAllTracked -- forward declaration

local function DispatchCallbacks(styleId)
    if ReapplyAllTracked then
        ReapplyAllTracked(styleId)
    end
    local tokens = Theme.GetThemeTokens(styleId)
    for _, fn in pairs(callbacks) do
        if type(fn) == "function" then
            pcall(fn, styleId, tokens)
        end
    end
end

local function EnsureCombatFrame()
    if combatFrame or type(CreateFrame) ~= "function" then
        return combatFrame
    end
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" then
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            local flushStyle = pendingStyle
            pendingStyle = nil
            if flushStyle then
                DispatchCallbacks(flushStyle)
            end
        end
    end)
    combatFrame = f
    return f
end

function Theme.NotifyChanged(styleId)
    local norm = Theme.NormalizeStyle(styleId or Theme.GetActiveStyle())
    if InCombat() then
        pendingStyle = norm
        local f = EnsureCombatFrame()
        if f then
            pcall(f.RegisterEvent, f, "PLAYER_REGEN_ENABLED")
        end
        return false
    end
    pendingStyle = nil
    DispatchCallbacks(norm)
    return true
end

function Theme.RegisterThemeCallback(ownerKey, fn)
    if type(ownerKey) == "function" and fn == nil then
        callbacks[ownerKey] = ownerKey
        return true
    end
    if (type(ownerKey) == "string" or type(ownerKey) == "table") and type(fn) == "function" then
        callbacks[ownerKey] = fn
        return true
    end
    return false
end

function Theme.UnregisterThemeCallback(ownerKey)
    if ownerKey ~= nil then
        callbacks[ownerKey] = nil
    end
end

function Theme.SetActiveStyle(styleId)
    local norm = Theme.NormalizeStyle(styleId)
    if type(_G.XiusCoreDB) ~= "table" then
        _G.XiusCoreDB = {}
    end
    if type(_G.XiusCoreDB.general) ~= "table" then
        _G.XiusCoreDB.general = {}
    end
    _G.XiusCoreDB.general.uiTheme = norm

    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if type(lib) == "table" and type(lib.SetTheme) == "function" and not Theme._inLibSync then
        Theme._inLibSync = true
        pcall(lib.SetTheme, lib, norm)
        Theme._inLibSync = nil
        return norm
    end
    Theme.NotifyChanged(norm)
    return norm
end

---------------------------------------------------------------------------
-- Zero-Taint Skinning Helpers (Weak-Keyed State Cache to Skip Redundant SetBackdrop)
---------------------------------------------------------------------------

local frameState = setmetatable({}, { __mode = "k" })

local function ShouldApply(obj, styleId, kind, variant)
    local st = frameState[obj]
    if st and st.style == styleId and st.kind == kind and st.variant == variant then
        return false
    end
    if not st then
        st = {}
        frameState[obj] = st
    end
    st.style = styleId
    st.kind = kind
    st.variant = variant
    return true
end

local function ApplySliceIfSupported(tex, margin)
    if type(tex) == "table" and type(tex.SetTextureSliceMargins) == "function" and margin and margin > 0 then
        pcall(tex.SetTextureSliceMargins, tex, margin, margin, margin, margin)
        if type(tex.SetTextureSliceMode) == "function" and _G.Enum and _G.Enum.UITextureSliceMode then
            pcall(tex.SetTextureSliceMode, tex, _G.Enum.UITextureSliceMode.Tiled)
        end
    end
end

local function ApplyBackdropSafe(frame, bd, bgR, bgG, bgB, bgA, brR, brG, brB, brA, sliceMargin)
    if type(frame.SetBackdrop) == "function" then
        pcall(frame.SetBackdrop, frame, bd)
        if type(frame.SetBackdropColor) == "function" then
            pcall(frame.SetBackdropColor, frame, bgR, bgG, bgB, bgA)
        end
        if type(frame.SetBackdropBorderColor) == "function" then
            pcall(frame.SetBackdropBorderColor, frame, brR, brG, brB, brA)
        end
        if sliceMargin and frame.Center then
            ApplySliceIfSupported(frame.Center, sliceMargin)
        end
        return true
    end
    return false
end

local buttonHoverHooked = setmetatable({}, { __mode = "k" })
local buttonOverlay = setmetatable({}, { __mode = "k" })

local function SetNativeButtonArtAlpha(btn, alpha)
    for _, key in pairs({ "Left", "Middle", "Right" }) do
        local tex = btn[key]
        if type(tex) == "table" and type(tex.SetAlpha) == "function" then
            pcall(tex.SetAlpha, tex, alpha)
        end
    end
    if type(btn.GetNormalTexture) == "function" then
        local ok, tex = pcall(btn.GetNormalTexture, btn)
        if ok and type(tex) == "table" and type(tex.SetAlpha) == "function" then
            pcall(tex.SetAlpha, tex, alpha)
        end
    end
    if type(btn.GetPushedTexture) == "function" then
        local ok, tex = pcall(btn.GetPushedTexture, btn)
        if ok and type(tex) == "table" and type(tex.SetAlpha) == "function" then
            pcall(tex.SetAlpha, tex, alpha)
        end
    end
end

local function EnsureButtonFlatLayers(btn)
    local ov = buttonOverlay[btn]
    if ov then
        return ov
    end
    if type(btn.CreateTexture) ~= "function" then
        return nil
    end
    local okBg, bg = pcall(btn.CreateTexture, btn, nil, "BACKGROUND", nil, 0)
    if not okBg or type(bg) ~= "table" then
        return nil
    end
    pcall(bg.SetAllPoints, bg, btn)
    local edges = {}
    local defs = {
        { "TOPLEFT", "TOPRIGHT", nil, 1 },
        { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1, nil },
        { "TOPRIGHT", "BOTTOMRIGHT", 1, nil },
    }
    for i = 1, 4 do
        local okE, e = pcall(btn.CreateTexture, btn, nil, "BORDER", nil, 1)
        if okE and type(e) == "table" then
            local d = defs[i]
            pcall(e.SetPoint, e, d[1], btn, d[1], 0, 0)
            pcall(e.SetPoint, e, d[2], btn, d[2], 0, 0)
            if d[3] then pcall(e.SetWidth, e, d[3]) end
            if d[4] then pcall(e.SetHeight, e, d[4]) end
            edges[#edges + 1] = e
        end
    end
    ov = { bg = bg, edges = edges }
    buttonOverlay[btn] = ov
    return ov
end

local function PaintButtonColors(btn, t, v, stateName)
    local bgR, bgG, bgB, bgA = t.btnR, t.btnG, t.btnB, t.btnA
    local brR = t.btnBorderR or t.borderR
    local brG = t.btnBorderG or t.borderG
    local brB = t.btnBorderB or t.borderB
    local brA = t.btnBorderA or t.borderA
    if v == "primary" or (v == "chrome" and not t.isDark) then
        if stateName == "pressed" then
            bgR, bgG, bgB, bgA = t.btnPrimaryPressedR or t.btnPrimaryR, t.btnPrimaryPressedG or t.btnPrimaryG, t.btnPrimaryPressedB or t.btnPrimaryB, t.btnPrimaryPressedA or t.btnPrimaryA
        elseif stateName == "hover" then
            bgR, bgG, bgB, bgA = t.btnPrimaryHoverR or t.btnHoverR, t.btnPrimaryHoverG or t.btnHoverG, t.btnPrimaryHoverB or t.btnHoverB, t.btnPrimaryHoverA or t.btnHoverA
        else
            bgR, bgG, bgB, bgA = t.btnPrimaryR, t.btnPrimaryG, t.btnPrimaryB, t.btnPrimaryA
        end
        brR = (v == "primary" and t.btnPrimaryBorderR) or (t.isDark and t.accentR or t.borderR)
        brG = (v == "primary" and t.btnPrimaryBorderG) or (t.isDark and t.accentG or t.borderG)
        brB = (v == "primary" and t.btnPrimaryBorderB) or (t.isDark and t.accentB or t.borderB)
        brA = (v == "primary" and t.btnPrimaryBorderA) or 0.96
    elseif v == "danger" then
        bgR, bgG, bgB, bgA = t.btnDangerR, t.btnDangerG, t.btnDangerB, t.btnDangerA
        brR, brG, brB, brA = 0.85, 0.28, 0.28, 0.95
    elseif v == "ghost" then
        bgR, bgG, bgB, bgA = t.panelR, t.panelG, t.panelB, stateName == "hover" and 0.65 or 0.35
        brR, brG, brB, brA = t.borderDimR, t.borderDimG, t.borderDimB, 0.55
    else
        if stateName == "pressed" then
            bgR, bgG, bgB, bgA = t.btnPressedR or t.btnR, t.btnPressedG or t.btnG, t.btnPressedB or t.btnB, t.btnPressedA or t.btnA
        elseif stateName == "hover" then
            bgR, bgG, bgB, bgA = t.btnHoverR, t.btnHoverG, t.btnHoverB, t.btnHoverA
        end
    end
    if type(btn.SetBackdropColor) == "function" then
        pcall(btn.SetBackdropColor, btn, bgR, bgG, bgB, bgA)
    end
    if type(btn.SetBackdropBorderColor) == "function" then
        pcall(btn.SetBackdropBorderColor, btn, brR, brG, brB, brA)
    end
    -- For UIPanelButtonTemplate buttons (which lack BackdropTemplate), paint flat
    -- WHITE8X8 layers and suppress native red Blizzard art so Modern Dark / Blizzard Modern
    -- / Classic 2005 are unmistakably distinct live without /reload.
    if type(btn.SetBackdrop) ~= "function" then
        if t.isClassic then
            SetNativeButtonArtAlpha(btn, 1)
            local ov = buttonOverlay[btn]
            if ov then
                if ov.bg and ov.bg.Hide then pcall(ov.bg.Hide, ov.bg) end
                for i = 1, #ov.edges do
                    if ov.edges[i].Hide then pcall(ov.edges[i].Hide, ov.edges[i]) end
                end
            end
        else
            SetNativeButtonArtAlpha(btn, 0)
            local ov = EnsureButtonFlatLayers(btn)
            if ov then
                if ov.bg then
                    if ov.bg.SetColorTexture then pcall(ov.bg.SetColorTexture, ov.bg, bgR, bgG, bgB, bgA) end
                    if ov.bg.Show then pcall(ov.bg.Show, ov.bg) end
                end
                for i = 1, #ov.edges do
                    local e = ov.edges[i]
                    if e.SetColorTexture then pcall(e.SetColorTexture, e, brR, brG, brB, brA) end
                    if e.Show then pcall(e.Show, e) end
                end
            end
        end
    end
end

function Theme.ApplyPanelBackdrop(frame, variant)
    if type(frame) ~= "table" then
        return false
    end
    local v = SafeStr(variant) or "panel"
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(frame, styleId, "panel", v) then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    local bd = (v == "window") and t.backdropWindow or t.backdropPanel
    local bgR, bgG, bgB, bgA = t.panelR, t.panelG, t.panelB, t.panelA
    local brR, brG, brB, brA = t.borderR, t.borderG, t.borderB, t.borderA
    if v == "window" then
        bgR, bgG, bgB, bgA = t.bgR, t.bgG, t.bgB, t.bgA
    elseif v == "inset" then
        bgR, bgG, bgB, bgA = t.insetR, t.insetG, t.insetB, t.insetA
        brR, brG, brB, brA = t.borderDimR, t.borderDimG, t.borderDimB, t.borderDimA
    elseif v == "hud" then
        bgR, bgG, bgB, bgA = t.hudR, t.hudG, t.hudB, t.hudA
    elseif v == "tooltip" then
        bgR, bgG, bgB, bgA = t.bgR, t.bgG, t.bgB, 0.94
    end
    return ApplyBackdropSafe(frame, bd, bgR, bgG, bgB, bgA, brR, brG, brB, brA, v == "window" and t.sliceMargin or nil)
end

function Theme.ApplyButtonStyle(btn, variant)
    if type(btn) ~= "table" then
        return false
    end
    local v = SafeStr(variant) or "default"
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(btn, styleId, "button", v) then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    if type(btn.SetBackdrop) == "function" then
        pcall(btn.SetBackdrop, btn, t.backdropControl)
    end
    PaintButtonColors(btn, t, v, "normal")
    if type(btn.GetFontString) == "function" then
        local ok, fs = pcall(btn.GetFontString, btn)
        if ok and type(fs) == "table" and type(fs.SetTextColor) == "function" then
            local enabled = true
            if type(btn.IsEnabled) == "function" then
                local okE, en = pcall(btn.IsEnabled, btn)
                if okE and en == false then
                    enabled = false
                end
            end
            if not enabled and t.btnDisabledR then
                pcall(fs.SetTextColor, fs, t.btnDisabledR, t.btnDisabledG, t.btnDisabledB, t.btnDisabledA or 1)
            elseif v == "primary" and t.btnPrimaryTextR then
                pcall(fs.SetTextColor, fs, t.btnPrimaryTextR, t.btnPrimaryTextG, t.btnPrimaryTextB, t.btnPrimaryTextA or 1)
            else
                local tr = t.btnTextR or t.textR
                local tg = t.btnTextG or t.textG
                local tb = t.btnTextB or t.textB
                local ta = t.btnTextA or t.textA
                pcall(fs.SetTextColor, fs, tr, tg, tb, ta)
            end
            if type(fs.SetShadowColor) == "function" then
                pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.95)
            end
            if type(fs.SetShadowOffset) == "function" then
                pcall(fs.SetShadowOffset, fs, 1, -1)
            end
        end
    end
    if not buttonHoverHooked[btn] and type(btn.HookScript) == "function" then
        buttonHoverHooked[btn] = true
        pcall(btn.HookScript, btn, "OnEnter", function(self)
            local st = frameState[self]
            if st and st.kind == "button" then
                PaintButtonColors(self, Theme.GetThemeTokens(st.style), st.variant, "hover")
            end
        end)
        pcall(btn.HookScript, btn, "OnLeave", function(self)
            local st = frameState[self]
            if st and st.kind == "button" then
                PaintButtonColors(self, Theme.GetThemeTokens(st.style), st.variant, "normal")
            end
        end)
        pcall(btn.HookScript, btn, "OnMouseDown", function(self)
            local st = frameState[self]
            if st and st.kind == "button" then
                PaintButtonColors(self, Theme.GetThemeTokens(st.style), st.variant, "pressed")
            end
        end)
        pcall(btn.HookScript, btn, "OnMouseUp", function(self)
            local st = frameState[self]
            if st and st.kind == "button" then
                PaintButtonColors(self, Theme.GetThemeTokens(st.style), st.variant, "hover")
            end
        end)
    end
    return true
end

local inputFocusHooked = setmetatable({}, { __mode = "k" })

function Theme.ApplyInputStyle(editBox)
    if type(editBox) ~= "table" then
        return false
    end
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(editBox, styleId, "input", "default") then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    ApplyBackdropSafe(editBox, t.backdropControl, t.inputR, t.inputG, t.inputB, t.inputA, t.borderDimR, t.borderDimG, t.borderDimB, t.borderDimA)
    if type(editBox.SetTextColor) == "function" then
        pcall(editBox.SetTextColor, editBox, t.textR, t.textG, t.textB, t.textA)
    end
    if not inputFocusHooked[editBox] and type(editBox.HookScript) == "function" then
        inputFocusHooked[editBox] = true
        pcall(editBox.HookScript, editBox, "OnEditFocusGained", function(self)
            local tok = Theme.GetThemeTokens()
            if type(self.SetBackdropBorderColor) == "function" then
                pcall(self.SetBackdropBorderColor, self, tok.accentR, tok.accentG, tok.accentB, 1)
            end
        end)
        pcall(editBox.HookScript, editBox, "OnEditFocusLost", function(self)
            local tok = Theme.GetThemeTokens()
            if type(self.SetBackdropBorderColor) == "function" then
                pcall(self.SetBackdropBorderColor, self, tok.borderDimR, tok.borderDimG, tok.borderDimB, tok.borderDimA)
            end
        end)
    end
    return true
end

function Theme.ApplyDropdownStyle(dd)
    if type(dd) ~= "table" then
        return false
    end
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(dd, styleId, "dropdown", "default") then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    ApplyBackdropSafe(dd, t.backdropControl, t.inputR, t.inputG, t.inputB, t.inputA, t.borderDimR, t.borderDimG, t.borderDimB, t.borderDimA)
    local arrow = dd.Arrow or dd.arrow or dd.Chevron or dd.chevron
    if type(arrow) == "table" and type(arrow.SetVertexColor) == "function" then
        pcall(arrow.SetVertexColor, arrow, t.accentR, t.accentG, t.accentB, 1)
    end
    return true
end

local tabGlowTex = setmetatable({}, { __mode = "k" })

function Theme.ApplyTabStyle(tab, active)
    if type(tab) ~= "table" then
        return false
    end
    local isActive = active and true or false
    local variant = isActive and "active" or "idle"
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(tab, styleId, "tab", variant) then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    if isActive then
        ApplyBackdropSafe(tab, t.backdropControl, t.tabActiveR, t.tabActiveG, t.tabActiveB, t.tabActiveA, t.accentR, t.accentG, t.accentB, 0.95)
    else
        ApplyBackdropSafe(tab, t.backdropControl, t.tabIdleR, t.tabIdleG, t.tabIdleB, t.tabIdleA, t.borderDimR, t.borderDimG, t.borderDimB, t.borderDimA)
    end
    -- Classic 2005 translucent gold tab highlight glow (cleanly hidden on modern themes)
    local glow = tabGlowTex[tab]
    if isActive and t.tabGlowTex then
        if not glow and type(tab.CreateTexture) == "function" then
            local okG, tex = pcall(tab.CreateTexture, tab, nil, "HIGHLIGHT")
            if okG and type(tex) == "table" then
                pcall(tex.SetAllPoints, tex, tab)
                glow = tex
                tabGlowTex[tab] = glow
            end
        end
        if glow then
            if type(glow.SetTexture) == "function" then
                pcall(glow.SetTexture, glow, t.tabGlowTex)
            end
            if type(glow.SetVertexColor) == "function" then
                pcall(glow.SetVertexColor, glow, 1.0, 0.82, 0.0, 0.28)
            end
            if type(glow.Show) == "function" then
                pcall(glow.Show, glow)
            end
        end
    elseif glow and type(glow.Hide) == "function" then
        pcall(glow.Hide, glow)
    end
    if type(tab.GetFontString) == "function" then
        local ok, fs = pcall(tab.GetFontString, tab)
        if ok and type(fs) == "table" and type(fs.SetTextColor) == "function" then
            if isActive then
                pcall(fs.SetTextColor, fs, t.headerR, t.headerG, t.headerB, t.headerA)
            else
                pcall(fs.SetTextColor, fs, t.mutedR, t.mutedG, t.mutedB, t.mutedA)
            end
        end
    end
    return true
end

function Theme.ApplyScrollbarStyle(scrollFrame)
    if type(scrollFrame) ~= "table" then
        return false
    end
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(scrollFrame, styleId, "scrollbar", "default") then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    local bar = scrollFrame.ScrollBar or scrollFrame.scrollBar
    if not bar and type(scrollFrame.GetName) == "function" then
        local okN, nm = pcall(scrollFrame.GetName, scrollFrame)
        nm = okN and SafeStr(nm) or nil
        if nm then
            bar = _G[nm .. "ScrollBar"]
        end
    end
    if type(bar) ~= "table" then
        return false
    end
    ApplyBackdropSafe(bar, t.backdropScrollbar or t.backdropControl, t.scrollTrackR, t.scrollTrackG, t.scrollTrackB, t.scrollTrackA, t.borderDimR, t.borderDimG, t.borderDimB, 0.72)
    if t.scrollWidth and type(bar.SetWidth) == "function" then
        pcall(bar.SetWidth, bar, t.scrollWidth)
    elseif not t.scrollWidth and type(bar.SetWidth) == "function" then
        pcall(bar.SetWidth, bar, 16)
    end
    local thumb = (type(bar.GetThumbTexture) == "function" and select(2, pcall(bar.GetThumbTexture, bar))) or bar.ThumbTexture
    if type(thumb) == "table" then
        if type(thumb.SetColorTexture) == "function" then
            pcall(thumb.SetColorTexture, thumb, t.scrollThumbR, t.scrollThumbG, t.scrollThumbB, t.scrollThumbA)
        elseif type(thumb.SetVertexColor) == "function" then
            pcall(thumb.SetVertexColor, thumb, t.scrollThumbR, t.scrollThumbG, t.scrollThumbB, t.scrollThumbA)
        end
    end
    return true
end

function Theme.ApplyHeaderFont(fontString, fontSize)
    if type(fontString) ~= "table" then
        return false
    end
    local sz = type(fontSize) == "number" and fontSize or nil
    local styleId = Theme.GetActiveStyle()
    if not ShouldApply(fontString, styleId, "headerFont", sz or "default") then
        return false
    end
    local t = Theme.GetThemeTokens(styleId)
    if type(fontString.SetFontObject) == "function" then
        pcall(fontString.SetFontObject, fontString, t.headerFont)
    end
    if t.headerFontPath and type(fontString.SetFont) == "function" then
        pcall(fontString.SetFont, fontString, t.headerFontPath, sz or t.headerFontSize or 13, "")
    end
    if type(fontString.SetShadowColor) == "function" then
        pcall(fontString.SetShadowColor, fontString, 0, 0, 0, t.unshadowed and 0 or 0.90)
    end
    if type(fontString.SetShadowOffset) == "function" then
        if t.unshadowed then
            pcall(fontString.SetShadowOffset, fontString, 0, 0)
        else
            pcall(fontString.SetShadowOffset, fontString, 1, -1)
        end
    end
    if type(fontString.SetTextColor) == "function" then
        pcall(fontString.SetTextColor, fontString, t.headerR, t.headerG, t.headerB, t.headerA)
    end
    return true
end

function Theme.ApplyHeaderBar(bgTex, ruleTex, titleFS, fontSize)
    local t = Theme.GetThemeTokens()
    if type(bgTex) == "table" then
        if type(bgTex.SetColorTexture) == "function" then
            pcall(bgTex.SetColorTexture, bgTex, t.headerBarR, t.headerBarG, t.headerBarB, t.headerBarA)
        elseif type(bgTex.SetVertexColor) == "function" then
            pcall(bgTex.SetVertexColor, bgTex, t.headerBarR, t.headerBarG, t.headerBarB, t.headerBarA)
        end
    end
    if type(ruleTex) == "table" then
        if type(ruleTex.SetColorTexture) == "function" then
            pcall(ruleTex.SetColorTexture, ruleTex, t.headerRuleR, t.headerRuleG, t.headerRuleB, t.headerRuleA)
        elseif type(ruleTex.SetVertexColor) == "function" then
            pcall(ruleTex.SetVertexColor, ruleTex, t.headerRuleR, t.headerRuleG, t.headerRuleB, t.headerRuleA)
        end
    end
    if type(titleFS) == "table" then
        Theme.ApplyHeaderFont(titleFS, fontSize or t.titleFontSize or 12)
    end
    return true
end

ReapplyAllTracked = function(styleId)
    for obj, st in pairs(frameState) do
        if type(obj) == "table" and type(st) == "table" and st.style ~= styleId then
            local kind = st.kind
            local variant = st.variant
            if kind == "panel" then
                Theme.ApplyPanelBackdrop(obj, variant)
            elseif kind == "button" then
                Theme.ApplyButtonStyle(obj, variant)
            elseif kind == "input" then
                Theme.ApplyInputStyle(obj)
            elseif kind == "dropdown" then
                Theme.ApplyDropdownStyle(obj)
            elseif kind == "tab" then
                Theme.ApplyTabStyle(obj, variant == "active")
            elseif kind == "scrollbar" then
                Theme.ApplyScrollbarStyle(obj)
            elseif kind == "headerFont" then
                Theme.ApplyHeaderFont(obj, type(variant) == "number" and variant or nil)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Public Methods on XiusCore
---------------------------------------------------------------------------

function core:NormalizeStyle(raw)
    return Theme.NormalizeStyle(raw)
end

function core:GetActiveStyle()
    return Theme.GetActiveStyle()
end

function core:SetActiveStyle(styleId)
    return Theme.SetActiveStyle(styleId)
end

function core:GetThemeTokens(styleId)
    return Theme.GetThemeTokens(styleId)
end

function core:RegisterThemeCallback(ownerKey, fn)
    return Theme.RegisterThemeCallback(ownerKey, fn)
end

function core:UnregisterThemeCallback(ownerKey)
    return Theme.UnregisterThemeCallback(ownerKey)
end

function core:ApplyPanelBackdrop(frame, variant)
    return Theme.ApplyPanelBackdrop(frame, variant)
end

function core:ApplyButtonStyle(btn, variant)
    return Theme.ApplyButtonStyle(btn, variant)
end

function core:ApplyInputStyle(editBox)
    return Theme.ApplyInputStyle(editBox)
end

function core:ApplyDropdownStyle(dd)
    return Theme.ApplyDropdownStyle(dd)
end

function core:ApplyTabStyle(tab, active)
    return Theme.ApplyTabStyle(tab, active)
end

function core:ApplyScrollbarStyle(scrollFrame)
    return Theme.ApplyScrollbarStyle(scrollFrame)
end

function core:ApplyHeaderFont(fontString, fontSize)
    return Theme.ApplyHeaderFont(fontString, fontSize)
end

function core:ApplyHeaderBar(bgTex, ruleTex, titleFS, fontSize)
    return Theme.ApplyHeaderBar(bgTex, ruleTex, titleFS, fontSize)
end
