local addonName, ns = ...

--[[
    XiusCore Settings Library
    One shared settings window for Xius Core and all Xius suite addons.
    Drop this file into any Xius addon. The first copy to load wins.
    A newer VERSION replaces an older copy.
]]

local VERSION = 35

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local next = next
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local abs = math.abs
local lower = string.lower
local upper = string.upper
local find = string.find
local format = string.format
local gsub = string.gsub
local len = string.len
local sub = string.sub
local concat = table.concat
local insert = table.insert

local function Publish(lib)
    _G.XiusCoreSettingsLib = lib
    _G.XiusUISettingsLib = lib
    return lib
end

local existing = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
if existing and (existing.version or 0) >= VERSION then
    Publish(existing)
    return
end

local Lib = existing or {}
Publish(Lib)
Lib.version = VERSION
Lib.modules = Lib.modules or {}
Lib.order = Lib.order or {}
Lib.pageCache = {}
-- Force sidebar rebuild so wash/mark/label styles pick up this VERSION.
Lib.sideButtons = nil
Lib.sideContent = nil
Lib.suite = Lib.suite and true or false
Lib.profileMode = Lib.profileMode or "global"
Lib.mode = Lib.mode or "modules"
Lib.framesUnlocked = Lib.framesUnlocked and true or false

local GOLD = { 1, 209 / 255, 0, 1 }
local CLASSIC_BORDER = { 0.86, 0.72, 0.34, 0.95 }
local MODERN_WINDOW_BORDER = { 0.651, 0.545, 0.294, 0.95 } -- Warm metallic bronze (#A68B4B)
local MUTED = { 0.560, 0.525, 0.470, 1 }
Lib.GOLD = GOLD
Lib.CLASSIC_BORDER = CLASSIC_BORDER
Lib.CHARCOAL = { 0.07, 0.06, 0.06, 0.84 }
Lib.THEMES = {
    { value = "blizzard_modern", text = "Blizzard Modern" },
    { value = "classic_2005", text = "Classic 2005" },
    { value = "modern_dark", text = "Modern Dark" },
}
Lib.themeCallbacks = Lib.themeCallbacks or {}
Lib._themedFrames = Lib._themedFrames or setmetatable({}, { __mode = "k" })
Lib._themedBars = Lib._themedBars or setmetatable({}, { __mode = "k" })
Lib._themedDividers = Lib._themedDividers or setmetatable({}, { __mode = "k" })
Lib._themedSlots = Lib._themedSlots or setmetatable({}, { __mode = "k" })

local function ThemePaintTex(tex, r, g, b, a)
    if not tex then
        return
    end
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a or 1)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a or 1)
    end
end

function Lib:GetPixelSize(frame)
    if PixelUtil then
        return 1
    end
    local physH = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize()) or 768
    if type(physH) ~= "number" or physH <= 0 then
        physH = 768
    end
    local scale = 1
    if frame and frame.GetEffectiveScale then
        local ok, s = pcall(frame.GetEffectiveScale, frame)
        if ok and type(s) == "number" and s > 0 and not (issecretvalue and issecretvalue(s)) then
            scale = s
        end
    end
    local px = (768 / physH) / scale
    if px < 0.5 then
        px = 0.5
    elseif px > 2 then
        px = 2
    end
    return px
end

function Lib:NormalizeTheme(value)
    if value == "classic_2005" or value == "blizzard_classic" or value == "classic" then
        return "classic_2005"
    end
    if value == "modern_dark" or value == "dark" or value == "minimal_dark" then
        return "modern_dark"
    end
    return "blizzard_modern"
end

function Lib:GetTheme()
    local db = type(XiusCoreDB) == "table" and XiusCoreDB or nil
    local general = db and type(db.general) == "table" and db.general or nil
    local raw = general and general.uiTheme or nil
    local norm = self:NormalizeTheme(raw)
    if general and raw ~= nil and raw ~= norm then
        general.uiTheme = norm
    end
    return norm
end

function Lib:IsClassicTheme()
    return self:GetTheme() == "classic_2005"
end

function Lib:IsDarkTheme()
    return self:GetTheme() == "modern_dark"
end

function Lib:GetThemeAccent()
    local t = self:GetTheme()
    if t == "classic_2005" then
        return CLASSIC_BORDER[1], CLASSIC_BORDER[2], CLASSIC_BORDER[3]
    end
    if t == "modern_dark" then
        return 0.165, 0.180, 0.216 -- #2A2E37 crisp 1px border
    end
    return MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3]
end

function Lib:RegisterThemeCallback(keyOrFn, maybeFn)
    if type(keyOrFn) == "function" then
        self.themeCallbacks[keyOrFn] = keyOrFn
    elseif type(keyOrFn) == "string" and keyOrFn ~= "" and type(maybeFn) == "function" then
        self.themeCallbacks[keyOrFn] = maybeFn
    end
end

local function EnsureModernEdges(frame, px)
    local edges = frame._xiusModernEdges
    if not edges then
        edges = {}
        local names = { "top", "bottom", "left", "right" }
        for i = 1, 4 do
            local line = frame:CreateTexture(nil, "BORDER")
            line:SetTexture("Interface\\Buttons\\WHITE8X8")
            edges[names[i]] = line
        end
        frame._xiusModernEdges = edges
    end
    local p = px or 1
    edges.top:ClearAllPoints()
    edges.top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.top:SetHeight(p)
    edges.bottom:ClearAllPoints()
    edges.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    edges.bottom:SetHeight(p)
    edges.left:ClearAllPoints()
    edges.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.left:SetWidth(p)
    edges.right:ClearAllPoints()
    edges.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    edges.right:SetWidth(p)
    return edges
end

local function SetModernEdgesVisible(frame, shown, r, g, b, a, px)
    if not shown then
        local edges = frame._xiusModernEdges
        if edges then
            for _, line in pairs(edges) do
                line:Hide()
            end
        end
        return
    end
    local edges = EnsureModernEdges(frame, px)
    for _, line in pairs(edges) do
        ThemePaintTex(line, r, g, b, a or 0.90)
        line:Show()
    end
end

local function SetClassicHeaderRibbon(frame, shown, titleText)
    if not shown then
        if frame._xiusClassicHeader then
            frame._xiusClassicHeader:Hide()
        end
        return
    end
    local holder = frame._xiusClassicHeader
    if not holder then
        holder = CreateFrame("Frame", nil, frame)
        holder:SetSize(256, 64)
        holder:SetPoint("TOP", frame, "TOP", 0, 12)
        local tex = holder:CreateTexture(nil, "OVERLAY")
        tex:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
        tex:SetAllPoints()
        holder.bg = tex
        local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOP", holder, "TOP", 0, -14)
        if NORMAL_FONT_COLOR then
            fs:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
        else
            fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        end
        holder.titleFS = fs
        frame._xiusClassicHeader = holder
    end
    holder:SetFrameLevel((frame:GetFrameLevel() or 1) + 2)
    if titleText and titleText ~= "" then
        holder.titleFS:SetText(titleText)
    end
    holder:Show()
end

function Lib:ApplyFrameTheme(frame, role, opts)
    if type(frame) ~= "table" then
        return false
    end
    local normRole = role or "compact"
    if normRole == "window" then
        normRole = "dialog"
    elseif normRole == "hud" or normRole == "card" then
        normRole = "compact"
    end
    local alphaOverride = type(opts) == "number" and opts or (type(opts) == "table" and opts.alpha or nil)
    local titleText = type(opts) == "table" and opts.title or frame._xiusHeaderTitle
    local goldBorder = type(opts) == "table" and opts.goldBorder or false
    local darkBg = type(opts) == "table" and opts.darkBg or false
    local classBorder = type(opts) == "table" and opts.classBorder == true
    if titleText then
        frame._xiusHeaderTitle = titleText
    end
    self._themedFrames[frame] = {
        role = normRole,
        opts = {
            alpha = alphaOverride,
            title = titleText,
            goldBorder = goldBorder,
            darkBg = darkBg,
            classBorder = classBorder,
        },
    }
    if InCombatLockdown and InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
        return false
    end

    local classic = self:IsClassicTheme()
    local br, bg, bb
    if classBorder then
        br, bg, bb = self:GetClassColor()
    else
        br, bg, bb = MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3]
    end
    local canBd = frame.SetBackdrop
        and not (XiusCore and XiusCore.CanSkinFrame and not XiusCore:CanSkinFrame(frame))
        and self:HasReadableSize(frame)

    if classic then
        SetModernEdgesVisible(frame, false)
        if frame._xiusModernTitleStrip then
            frame._xiusModernTitleStrip:Hide()
        end
        if frame._xiusModernBg then
            frame._xiusModernBg:Hide()
        end

        if canBd then
            self:GuardBackdrop(frame)
            if normRole == "dialog" or normRole == "panel" then
                frame:SetBackdrop({
                    bgFile = darkBg and "Interface\\DialogFrame\\UI-DialogBox-Background-Dark"
                        or "Interface\\DialogFrame\\UI-DialogBox-Background",
                    edgeFile = goldBorder and "Interface\\DialogFrame\\UI-DialogBox-Gold-Border"
                        or "Interface\\DialogFrame\\UI-DialogBox-Border",
                    tile = true,
                    tileSize = 32,
                    edgeSize = 32,
                    insets = { left = 8, right = 8, top = 8, bottom = 8 },
                })
                frame:SetBackdropColor(0, 0, 0, alphaOverride or 0.90)
                frame:SetBackdropBorderColor(1, 1, 1, 1)
            elseif normRole == "inset" then
                frame:SetBackdrop({
                    bgFile = "Interface\\Buttons\\WHITE8X8",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true,
                    tileSize = 16,
                    edgeSize = 12,
                    insets = { left = 3, right = 3, top = 3, bottom = 3 },
                })
                frame:SetBackdropColor(0.05, 0.05, 0.05, alphaOverride or 0.65)
                frame:SetBackdropBorderColor(CLASSIC_BORDER[1], CLASSIC_BORDER[2], CLASSIC_BORDER[3], 0.90)
            else
                -- "compact" / "tooltip"
                frame:SetBackdrop({
                    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true,
                    tileSize = 16,
                    edgeSize = 16,
                    insets = { left = 4, right = 4, top = 4, bottom = 4 },
                })
                frame:SetBackdropColor(0, 0, 0, alphaOverride or 0.88)
                frame:SetBackdropBorderColor(CLASSIC_BORDER[1], CLASSIC_BORDER[2], CLASSIC_BORDER[3], 1)
            end
        elseif XiusUI and XiusUI.Media and XiusUI.Media.Paint then
            XiusUI.Media:Paint(frame, { 0.06, 0.05, 0.04, alphaOverride or 0.88 }, CLASSIC_BORDER)
        end

        if normRole == "dialog" and titleText and titleText ~= "" then
            SetClassicHeaderRibbon(frame, true, titleText)
        else
            SetClassicHeaderRibbon(frame, false)
        end
        if frame._xiusTitleAccent then
            frame._xiusTitleAccent:Hide()
        end
        return true
    end

    -- Blizzard Modern / Modern Dark: consume centralized XiusCore theme tokens
    SetClassicHeaderRibbon(frame, false)
    local px = self:GetPixelSize(frame)
    local tok = (_G.XiusCore and type(_G.XiusCore.GetThemeTokens) == "function") and _G.XiusCore:GetThemeTokens() or nil
    local bgR = tok and (normRole == "inset" and tok.insetR or (normRole == "dialog" and tok.bgR or tok.panelR)) or 0.055
    local bgG = tok and (normRole == "inset" and tok.insetG or (normRole == "dialog" and tok.bgG or tok.panelG)) or 0.047
    local bgB = tok and (normRole == "inset" and tok.insetB or (normRole == "dialog" and tok.bgB or tok.panelB)) or 0.039
    if not classBorder and tok then
        br, bg, bb = tok.borderR, tok.borderG, tok.borderB
    end
    local fillA = alphaOverride
        or (normRole == "inset" and (tok and tok.insetA or 0.84) or ((normRole == "dialog" or normRole == "panel") and (tok and tok.bgA or 0.92) or (tok and tok.hudA or 0.84)))
    local borderA = normRole == "inset" and 0.75 or (tok and tok.borderA or 0.95)

    if canBd then
        self:GuardBackdrop(frame)
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = nil,
            tile = false,
            insets = { left = 0, right = 0, top = 0, bottom = 0 },
        })
        frame:SetBackdropColor(bgR, bgG, bgB, fillA)
        if frame._xiusModernBg then
            frame._xiusModernBg:Hide()
        end
    else
        local bgTex = frame._xiusModernBg
        if not bgTex then
            bgTex = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
            bgTex:SetAllPoints()
            frame._xiusModernBg = bgTex
        end
        ThemePaintTex(bgTex, bgR, bgG, bgB, fillA)
        bgTex:Show()
    end

    SetModernEdgesVisible(frame, true, br, bg, bb, borderA, px)
    if normRole == "dialog" or normRole == "panel" then
        local strip = frame._xiusModernTitleStrip
        if not strip then
            strip = frame:CreateTexture(nil, "OVERLAY")
            strip:SetHeight(2)
            strip:SetPoint("TOPLEFT", frame, "TOPLEFT", px, -px)
            strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -px, -px)
            frame._xiusModernTitleStrip = strip
        end
        ThemePaintTex(strip, br, bg, bb, 0.90)
        strip:Show()
    elseif frame._xiusModernTitleStrip then
        frame._xiusModernTitleStrip:Hide()
    end
    if frame._xiusTitleAccent then
        ThemePaintTex(frame._xiusTitleAccent, br, bg, bb, 0.85)
        frame._xiusTitleAccent:Show()
    end
    return true
end

function Lib:ApplyTheme(frame, role, alphaOverride)
    return self:ApplyFrameTheme(frame, role, alphaOverride)
end

function Lib:ApplyStatusBarTheme(bar)
    if type(bar) ~= "table" then
        return false
    end
    self._themedBars[bar] = true
    local tex = self:IsClassicTheme() and "Interface\\TargetingFrame\\UI-StatusBar"
        or "Interface\\Buttons\\WHITE8X8"
    if bar.SetStatusBarTexture then
        pcall(bar.SetStatusBarTexture, bar, tex)
        return true
    elseif bar.SetTexture then
        pcall(bar.SetTexture, bar, tex)
        return true
    end
    return false
end

function Lib:ApplyDividerTheme(tex)
    if type(tex) ~= "table" then
        return false
    end
    self._themedDividers[tex] = true
    if self:IsClassicTheme() then
        tex:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
        tex:SetHeight(8)
        tex:SetVertexColor(1.0, 0.88, 0.55, 0.85)
    elseif self:IsDarkTheme() then
        ThemePaintTex(tex, 0.133, 0.149, 0.180, 0.90) -- #22262E crisp 1px inner divider
        tex:SetHeight(1)
    else
        ThemePaintTex(tex, MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3], 0.55)
        tex:SetHeight(1)
    end
    return true
end

function Lib:ApplySlotTheme(button)
    if type(button) ~= "table" then
        return false
    end
    self._themedSlots[button] = true
    local classic = self:IsClassicTheme()
    if classic then
        SetModernEdgesVisible(button, false)
        local bevel = button._xiusClassicSlot
        if not bevel then
            bevel = button:CreateTexture(nil, "OVERLAY")
            bevel:SetTexture("Interface\\Buttons\\UI-Quickslot2")
            bevel:SetPoint("CENTER", button, "CENTER", 0, -1)
            button._xiusClassicSlot = bevel
        end
        local w = self:SafeNum(button:GetWidth(), 32) or 32
        local h = self:SafeNum(button:GetHeight(), 32) or 32
        bevel:SetSize(floor(w * 1.66 + 0.5), floor(h * 1.66 + 0.5))
        bevel:Show()
        if button.SetHighlightTexture then
            pcall(button.SetHighlightTexture, button, "Interface\\Buttons\\ButtonHilight-Square", "ADD")
        end
        if button.SetPushedTexture then
            pcall(button.SetPushedTexture, button, "Interface\\Buttons\\UI-Quickslot-Depress")
        end
    else
        if button._xiusClassicSlot then
            button._xiusClassicSlot:Hide()
        end
        local px = self:GetPixelSize(button)
        SetModernEdgesVisible(button, true, MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3], 0.85, px)
    end
    return true
end

function Lib:ApplyWindowTheme()
    local frame = self.frame
    if not frame then
        return
    end
    local classic = self:IsClassicTheme()
    local dark = self:IsDarkTheme()
    local px = self:GetPixelSize(frame)

    if frame._xiusWindowBg then
        local bg = frame._xiusWindowBg
        if classic then
            bg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Background-Dark")
            bg:SetVertexColor(0.95, 0.92, 0.88, 0.94)
        elseif dark then
            -- Modern Dark: matte #101114 @ 0.95
            ThemePaintTex(bg, 0.063, 0.067, 0.078, 0.95)
        else
            -- Blizzard Modern: warm obsidian backdrop (#0E0C0A @ 0.92)
            ThemePaintTex(bg, 0.055, 0.047, 0.039, 0.92)
        end
    end

    -- Classic stone border overlay vs Modern neutral dark-slate metallic 1px border (#4A4A50)
    if classic then
        SetModernEdgesVisible(frame, false)
        if frame._xiusTitleAccent then
            frame._xiusTitleAccent:Hide()
        end
        if frame._xiusTrimTop then
            frame._xiusTrimTop:Hide()
        end
        if frame._xiusTrimBot then
            frame._xiusTrimBot:Hide()
        end
        if not frame._xiusClassicBorder and BackdropTemplateMixin then
            local cbFrame = CreateFrame("Frame", nil, frame, "BackdropTemplate")
            cbFrame:SetAllPoints(frame)
            cbFrame:SetFrameLevel((frame:GetFrameLevel() or 1) + 1)
            self:GuardBackdrop(cbFrame)
            cbFrame:SetBackdrop({
                bgFile = nil,
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
                tile = true,
                tileSize = 32,
                edgeSize = 32,
                insets = { left = 8, right = 8, top = 8, bottom = 8 },
            })
            cbFrame:SetBackdropBorderColor(1, 1, 1, 1)
            frame._xiusClassicBorder = cbFrame
        end
        if frame._xiusClassicBorder then
            frame._xiusClassicBorder:Show()
        end
        SetClassicHeaderRibbon(frame, true, self:GetTitle())
        if frame.XiusCoreTitle then frame.XiusCoreTitle:Hide() end
        if frame.TitleText then frame.TitleText:Hide() end
        if frame.TitleContainer and frame.TitleContainer.TitleText then frame.TitleContainer.TitleText:Hide() end
    else
        SetClassicHeaderRibbon(frame, false)
        if frame._xiusClassicBorder then
            frame._xiusClassicBorder:Hide()
        end
        self:PlaceWindowTitle()
        local nr, ng, nb = self:GetThemeAccent()
        local na = 0.95
        if frame._xiusNativeChrome then
            -- Modern Dark removes all Blizzard NineSlice bronze/metal chrome and uses 1px #2A2E37 edges.
            if dark then
                if frame.NineSlice and frame.NineSlice.Hide then
                    pcall(frame.NineSlice.Hide, frame.NineSlice)
                end
                SetModernEdgesVisible(frame, true, nr, ng, nb, 1, px)
            else
                if frame.NineSlice and frame.NineSlice.Show then
                    pcall(frame.NineSlice.Show, frame.NineSlice)
                end
                SetModernEdgesVisible(frame, false)
            end
        else
            SetModernEdgesVisible(frame, true, nr, ng, nb, na, px)
            if frame.SetBackdropBorderColor then
                pcall(frame.SetBackdropBorderColor, frame, nr, ng, nb, na)
            end
        end
        if frame._xiusTitleAccent then
            if dark then
                ThemePaintTex(frame._xiusTitleAccent, 0.165, 0.180, 0.216, 0.95) -- #2A2E37 neutral charcoal-slate
            else
                ThemePaintTex(frame._xiusTitleAccent, nr, ng, nb, 0.85)
            end
            frame._xiusTitleAccent:Show()
        end
        if frame._xiusHeaderLine then
            if dark then
                ThemePaintTex(frame._xiusHeaderLine, 0.133, 0.149, 0.180, 0.92) -- #22262E
            else
                ThemePaintTex(frame._xiusHeaderLine, 0.45, 0.35, 0.16, 0.85)
            end
        end
        if self.sideDivider then
            if dark then
                ThemePaintTex(self.sideDivider, 0.133, 0.149, 0.180, 0.92) -- #22262E
            else
                ThemePaintTex(self.sideDivider, 0.45, 0.36, 0.18, 0.65)
            end
        end
        if frame._xiusTrimTop then
            frame._xiusTrimTop:Hide()
        end
        if frame._xiusTrimBot then
            frame._xiusTrimBot:Hide()
        end
    end

    if self.sideButtons then
        local mr, mg, mb = GOLD[1], GOLD[2], GOLD[3]
        if dark then
            mr, mg, mb = 0.294, 0.537, 0.780 -- #4B89C7 muted slate-blue indicator bar
        end
        for _, tab in pairs(self.sideButtons) do
            if tab and tab.mark then
                if tab.mark.SetWidth then
                    pcall(tab.mark.SetWidth, tab.mark, 2)
                end
                ThemePaintTex(tab.mark, mr, mg, mb, 1)
            end
        end
    end

    -- Skin XiusCoreClose button cleanly for Modern Dark (matte slate #1E222A + #323845 border + #DCE2EC x)
    local closeBtn = frame.XiusCoreClose
    if closeBtn then
        local normTex = closeBtn.GetNormalTexture and closeBtn:GetNormalTexture()
        local pushTex = closeBtn.GetPushedTexture and closeBtn:GetPushedTexture()
        if dark then
            if normTex and normTex.SetAlpha then pcall(normTex.SetAlpha, normTex, 0) end
            if pushTex and pushTex.SetAlpha then pcall(pushTex.SetAlpha, pushTex, 0) end
            if not closeBtn._xiusDarkBg then
                local bg = closeBtn:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                ThemePaintTex(bg, 0.118, 0.133, 0.165, 0.96) -- #1E222A
                closeBtn._xiusDarkBg = bg
                local xfs = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                xfs:SetPoint("CENTER", closeBtn, "CENTER", 0, 1)
                xfs:SetText("x")
                xfs:SetTextColor(0.863, 0.886, 0.925, 1) -- #DCE2EC
                closeBtn._xiusDarkX = xfs
            end
            closeBtn._xiusDarkBg:Show()
            closeBtn._xiusDarkX:Show()
            SetModernEdgesVisible(closeBtn, true, 0.196, 0.220, 0.271, 1, px) -- #323845
        else
            if normTex and normTex.SetAlpha then pcall(normTex.SetAlpha, normTex, 1) end
            if pushTex and pushTex.SetAlpha then pcall(pushTex.SetAlpha, pushTex, 1) end
            if closeBtn._xiusDarkBg then closeBtn._xiusDarkBg:Hide() end
            if closeBtn._xiusDarkX then closeBtn._xiusDarkX:Hide() end
            SetModernEdgesVisible(closeBtn, false)
        end
    end

    -- Update sub-tab active edges & bar (cool slate-blue #4B89C7 in Modern Dark, gold in Blizzard/Classic)
    if self.subTabBar and self.subTabBar.buttons then
        for i = 1, #self.subTabBar.buttons do
            local sb = self.subTabBar.buttons[i]
            if sb then
                if sb.edges then
                    for e = 1, #sb.edges do
                        if dark then
                            sb.edges[e]:SetAlpha(0)
                        else
                            sb.edges[e]:SetAlpha(1)
                            ThemePaintTex(sb.edges[e], GOLD[1], GOLD[2], GOLD[3], 0.9)
                        end
                    end
                end
                if sb.mark then
                    if dark then
                        ThemePaintTex(sb.mark, 0.294, 0.537, 0.780, 1) -- #4B89C7
                    else
                        ThemePaintTex(sb.mark, GOLD[1], GOLD[2], GOLD[3], 1)
                    end
                end
                if sb.UpdateVisual then
                    pcall(sb.UpdateVisual, sb)
                end
            end
        end
    end

    -- Re-skin all live XiusCore window headers, UIPanelButtonTemplate buttons, checkmarks, and dropdown chevrons
    local core = _G.XiusCore
    if type(core) == "table" and type(core.ApplyHeaderFont) == "function" and self.pageTitle then
        core:ApplyHeaderFont(self.pageTitle)
    end
    if type(core) == "table" and type(core.ApplyButtonStyle) == "function" then
        local function SkinTree(node, depth)
            if not node or (depth or 0) > 6 or type(node.GetChildren) ~= "function" then
                return
            end
            local okC, children = pcall(function() return { node:GetChildren() } end)
            if not okC or type(children) ~= "table" then
                return
            end
            for i = 1, #children do
                local ch = children[i]
                if type(ch) == "table" and type(ch.GetObjectType) == "function" then
                    local okT, otype = pcall(ch.GetObjectType, ch)
                    if okT and otype == "Button" and ch.Left and ch.Middle and ch.Right then
                        core:ApplyButtonStyle(ch, "default")
                    elseif okT and otype == "CheckButton" and type(ch.GetCheckedTexture) == "function" then
                        local okK, chk = pcall(ch.GetCheckedTexture, ch)
                        if okK and type(chk) == "table" then
                            if chk.SetDesaturated then pcall(chk.SetDesaturated, chk, dark) end
                            if chk.SetVertexColor then
                                if dark then
                                    pcall(chk.SetVertexColor, chk, 0.294, 0.537, 0.780, 1) -- #4B89C7
                                else
                                    pcall(chk.SetVertexColor, chk, 1, 1, 1, 1)
                                end
                            end
                        end
                    end
                    if ch._xiusChevron then
                        local chev = ch._xiusChevron
                        if chev.SetDesaturated then pcall(chev.SetDesaturated, chev, dark) end
                        if chev.SetVertexColor then
                            if dark then
                                pcall(chev.SetVertexColor, chev, 0.863, 0.886, 0.925, 0.95) -- #DCE2EC
                            else
                                pcall(chev.SetVertexColor, chev, 1, 1, 1, 1)
                            end
                        end
                    end
                end
                SkinTree(ch, (depth or 0) + 1)
            end
        end
        SkinTree(frame, 0)
    end
end

function Lib:SetTheme(theme)
    local norm = self:NormalizeTheme(theme)
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.general) ~= "table" then
        XiusCoreDB.general = {}
    end
    XiusCoreDB.general.uiTheme = norm
    self:ApplyWindowTheme()
    for f, info in pairs(self._themedFrames) do
        if type(f) == "table" and type(info) == "table" then
            pcall(self.ApplyFrameTheme, self, f, info.role, info.opts)
        end
    end
    for bar in pairs(self._themedBars) do
        if type(bar) == "table" then
            pcall(self.ApplyStatusBarTheme, self, bar)
        end
    end
    for div in pairs(self._themedDividers) do
        if type(div) == "table" then
            pcall(self.ApplyDividerTheme, self, div)
        end
    end
    for slot in pairs(self._themedSlots) do
        if type(slot) == "table" then
            pcall(self.ApplySlotTheme, self, slot)
        end
    end
    for _, fn in pairs(self.themeCallbacks) do
        pcall(fn, norm)
    end
    local core = _G.XiusCore
    if type(core) == "table" and type(core.Theme) == "table" and type(core.Theme.NotifyChanged) == "function" then
        core.Theme.NotifyChanged(norm)
    end
    if self.ApplySearch then
        pcall(self.ApplySearch, self)
    end
end

function Lib:GetClassColor()
    if XiusUI and XiusUI.Media and XiusUI.Media.GetClassColor then
        return XiusUI.Media:GetClassColor(GOLD[1], GOLD[2], GOLD[3])
    end
    if UnitClass then
        local _, classFile = UnitClass("player")
        if type(classFile) == "string" and classFile ~= "" then
            local tbl = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
            local c = tbl and tbl[classFile]
            if c and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
                return c.r, c.g, c.b
            end
        end
    end
    return GOLD[1], GOLD[2], GOLD[3]
end

local function IsSecretBackdropMetric(frame)
    if type(frame) ~= "table" then
        return true
    end
    if frame.GetWidth then
        local ok, w = pcall(frame.GetWidth, frame)
        if not ok or (issecretvalue and issecretvalue(w)) or type(w) ~= "number" or w ~= w then
            return true
        end
    end
    if frame.GetHeight then
        local ok, h = pcall(frame.GetHeight, frame)
        if not ok or (issecretvalue and issecretvalue(h)) or type(h) ~= "number" or h ~= h then
            return true
        end
    end
    if frame.GetEffectiveScale then
        local ok, sc = pcall(frame.GetEffectiveScale, frame)
        if not ok or (issecretvalue and issecretvalue(sc)) or type(sc) ~= "number" or sc ~= sc or sc <= 0 then
            return true
        end
    end
    return false
end

function Lib:HasReadableSize(frame)
    if IsSecretBackdropMetric(frame) then
        return false
    end
    if frame.GetWidth then
        local ok, w = pcall(frame.GetWidth, frame)
        if not ok or type(w) ~= "number" or w <= 0 then
            return false
        end
    end
    if frame.GetHeight then
        local ok, h = pcall(frame.GetHeight, frame)
        if not ok or type(h) ~= "number" or h <= 0 then
            return false
        end
    end
    return true
end

function Lib:GuardBackdrop(frame)
    if type(frame) ~= "table" or frame._xiusBackdropGuarded then
        return frame
    end
    if XiusCore and XiusCore.GuardBackdrop then
        return XiusCore:GuardBackdrop(frame)
    end
    frame._xiusBackdropGuarded = true
    if type(frame.SetupTextureCoordinates) == "function" then
        local origSetup = frame.SetupTextureCoordinates
        frame.SetupTextureCoordinates = function(self, ...)
            if IsSecretBackdropMetric(self) then
                return
            end
            return origSetup(self, ...)
        end
    end
    if type(frame.OnBackdropSizeChanged) == "function" then
        local origSize = frame.OnBackdropSizeChanged
        frame.OnBackdropSizeChanged = function(self, ...)
            if IsSecretBackdropMetric(self) then
                return
            end
            return origSize(self, ...)
        end
    end
    return frame
end

function Lib:ApplyDarkBackdrop(frame, withGoldBorder)
    return self:ApplyTheme(frame, withGoldBorder and "dialog" or "hud")
end
local CRIMSON = { 196 / 255, 30 / 255, 58 / 255, 1 }
-- Selected-uninstalled sidebar: cool slate so missing addons still read as active.
ns.SIDEBAR = {
    installedWash = { 0.22, 0.18, 0.08, 0.55 },
    missingWash = { 0.22, 0.25, 0.30, 0.45 },
    missingMark = { 0.45, 0.58, 0.72, 0.85 },
    missingLabel = { 0.78, 0.82, 0.88 },
    missingIdle = { 0.42, 0.45, 0.50 },
    installedIdle = { 0.82, 0.82, 0.85 },
}
local DIVIDER_X = 188
local INSET_LEFT = 198
local INSET_TOP = -66
local INSET_RIGHT = -26
local INSET_BOTTOM = 48
local FOOTER_H = 30

Lib.catalog = {
    Threat = {
        id = "Threat",
        menuTitle = "Threat Meter",
        title = "Threat Meter",
        curseForgeName = "Xius Threat Meter",
        group = "HUD & Combat",
        order = 10,
        description = "Shows who has the enemy's attention so you can see threat before you pull aggro. Also hosts Avoid hazard alerts. Type /xthreat or /xavoid.",
        url = "https://www.curseforge.com/wow/addons/xius-threat-meter",
        addon = "XiusThreatMeter",
    },
    XPRep = {
        id = "XPRep",
        menuTitle = "Tracker",
        title = "Xius Tracker",
        curseForgeName = "Xius Tracker",
        group = "HUD & Combat",
        order = 20,
        description = "Tracks experience, rested XP, reputation, farm GPH, session telemetry, and ten-tier kill streaks. Type /xxp or /xkill.",
        url = "https://www.curseforge.com/wow/addons/xius-xp-rep-tracker",
        addon = "XiusXPRepTracker",
    },
    Marks = {
        id = "Marks",
        menuTitle = "Marks Bar",
        title = "Marks Bar",
        curseForgeName = "Xius Marks Bar",
        group = "HUD & Combat",
        order = 30,
        description = "Puts raid target marks and world markers on a bar you can click or keybind.",
        url = "https://www.curseforge.com/wow/addons/xius-marks-bar",
        addon = "XiusMarksBar",
    },
    ItsDead = {
        id = "ItsDead",
        menuTitle = "It's Dead",
        title = "Xius It's Dead",
        curseForgeName = "Xius It's Dead",
        group = "HUD & Combat",
        order = 35,
        description = "Predicts lethal DoTs and finishers, and hosts lightweight Plater-style nameplates with threat colors, cast bars, and debuff tracking. Type /xdead or /xplates.",
        url = "https://www.curseforge.com/wow/addons/xius-its-dead/",
        addon = "XiusItsDead",
    },
    Frames = {
        id = "Frames",
        menuTitle = "Frames",
        title = "Xius Frames",
        curseForgeName = "Xius Frames",
        group = "HUD & Combat",
        order = 37,
        description = "Lightweight party, raid, main tank, and pet unit frames with click-casting and HoT/debuff tracking.",
        addon = "XiusFrames",
    },
    GearSet = {
        id = "GearSet",
        menuTitle = "Gear Set",
        title = "Xius Gear Set",
        curseForgeName = "Xius Gear Set",
        group = "Utilities & System",
        order = 55,
        description = "Gear sets, slot flyouts, event swaps, and trinket queue with a Xius dark-gold UI.",
        url = "https://www.curseforge.com/wow/addons/xius-gear-set/",
        addon = "XiusGearSet",
    },
    Commerce = {
        id = "Commerce",
        menuTitle = "Commerce",
        title = "Xius Commerce",
        curseForgeName = "Xius Commerce",
        group = "Utilities & System",
        order = 56,
        description = "Unified One Bank, Auction House, and Guild Professions suite. Type /xbank, /xa, or /xgprof.",
        addon = "XiusCommerce",
    },
    Loot = {
        id = "Loot",
        menuTitle = "Loot",
        title = "Xius Loot",
        curseForgeName = "Xius Loot",
        group = "Utilities & System",
        order = 58,
        description = "Raid loot rolls, soft reserves, priority lists, trade timers, and roster tools. Type /xloot.",
        addon = "XiusLoot",
    },
    Guide = {
        id = "Guide",
        menuTitle = "Guide",
        title = "Xius Guide",
        curseForgeName = "Xius Guide",
        group = "Utilities & System",
        order = 58,
        description = "Unified 3-mode leveling guide (Solo Fast, Group / Dungeon, Completionist) with shared GPS routing. Type /xguide.",
        addon = "XiusGuide",
    },
    Usage = {
        id = "Usage",
        menuTitle = "Addon Usage",
        title = "Addon Usage",
        group = "Core",
        order = 2,
        builtin = true,
        description = "Shows addon memory and CPU while this page is open. Type /xius usage or /xusage.",
    },
    QoL = {
        id = "QoL",
        menuTitle = "Quality of Life",
        title = "Quality of Life",
        group = "Utilities & System",
        order = 40,
        builtin = true,
        description = "Automates vendors, training, quests, groups, and the small combat chores.",
    },
    Graphics = {
        id = "Graphics",
        menuTitle = "Max Graphics",
        title = "Max Graphics",
        group = "Utilities & System",
        order = 50,
        builtin = true,
        description = "Raises view distance, lighting, and detail with one-click graphics presets.",
    },
    Tooltip = {
        id = "Tooltip",
        menuTitle = "Tooltip",
        title = "Xius Tooltip",
        curseForgeName = "Xius Tooltip",
        group = "Utilities & System",
        order = 46,
        description = "Unit and item tooltips with Gear Rating, average iLvl, talents, guild ranks, classic dark styling, class/quality borders, and docked bars. Type /xtt.",
        addon = "XiusTooltip",
    },
    LFG = {
        id = "LFG",
        menuTitle = "LFG",
        title = "Xius LFG",
        curseForgeName = "Xius LFG",
        group = "Utilities & System",
        order = 45,
        description = "Dual-pane Group Finder and messenger-style Chat suite. Type /xlfg or /xchat.",
        addon = "XiusLFG",
    },
    Maps = {
        id = "Maps",
        menuTitle = "Maps",
        title = "Xius Maps",
        curseForgeName = "Xius Maps",
        group = "Utilities & System",
        order = 44,
        description = "Unified Azeroth world map, dungeon maps & routing, and flight master map. Type /xmaps.",
        addon = "XiusMaps",
    },
    ClassQoL = {
        id = "ClassQoL",
        menuTitle = "Class QoL",
        title = "Class QoL",
        group = "Utilities & System",
        order = 47,
        builtin = true,
        description = "Class-specific quality-of-life tools.",
    },
    General = {
        id = "General",
        menuTitle = "General",
        title = "General",
        group = "Core",
        order = 1,
        builtin = true,
        description = "Shows the minimap button and resets this window.",
    },
    Profiles = {
        id = "Profiles",
        menuTitle = "Profiles",
        title = "Profiles",
        group = "Core",
        order = 3,
        builtin = true,
        description = "Switches Global and Per-Character settings and shows the active profile.",
    },
    About = {
        id = "About",
        menuTitle = "About",
        title = "About",
        group = "Info",
        order = 90,
        builtin = true,
        description = "Author, version, Twitch, and GitHub links for Xius Core.",
    },
}

Lib.groupOrder = {
    { title = "Core", ids = { "General", "Usage", "Profiles" } },
    { title = "HUD & Combat", ids = { "Threat", "XPRep", "Marks", "ItsDead", "Frames" } },
    { title = "Utilities & System", ids = { "QoL", "Maps", "LFG", "Tooltip", "ClassQoL", "Graphics", "GearSet", "Commerce", "Guide", "Loot" } },
    { title = "Info", ids = { "About" } },
}

function Lib:CatalogEntry(id)
    if type(id) ~= "string" then
        return nil
    end
    return self.catalog and self.catalog[id] or nil
end

local function CleanName(value)
    if type(value) ~= "string" then
        return nil
    end
    value = gsub(value, "^%s+", "")
    value = gsub(value, "%s+$", "")
    if value == "" then
        return nil
    end
    return value
end

function Lib:FullAddonName(entry, spec, fallback)
    local named = entry and (CleanName(entry.curseForgeName) or CleanName(entry.addonName))
    if named then
        return named
    end
    local title = entry and CleanName(entry.title)
    if title and (find(title, "^Xius ") or title == "Xius") then
        return title
    end
    local label = CleanName(fallback)
        or (spec and (CleanName(spec.menuTitle) or CleanName(spec.title)))
        or (entry and (CleanName(entry.menuTitle) or title))
        or "Addon"
    if find(label, "^Xius ") or label == "Xius" then
        return label
    end
    return "Xius " .. label
end

function Lib:PlaceholderAccent()
    -- Classic uses the gold window trim. Modern titles already use suite gold,
    -- which stays readable against the muted placeholder body text.
    if self:IsClassicTheme() then
        return CLASSIC_BORDER[1], CLASSIC_BORDER[2], CLASSIC_BORDER[3]
    end
    return GOLD[1], GOLD[2], GOLD[3]
end

function Lib:AccentHex()
    local r, g, b = self:PlaceholderAccent()
    return format("|cff%02x%02x%02x", floor((r or 1) * 255 + 0.5), floor((g or 0.82) * 255 + 0.5), floor((b or 0) * 255 + 0.5))
end

function Lib:IsModuleActive(id)
    local entry = self:CatalogEntry(id)
    if entry and entry.builtin then
        return true
    end
    local spec = self.modules[id]
    if not spec or spec.suiteOwned then
        return false
    end
    if type(spec.isInstalled) == "function" then
        local ok, installed = pcall(spec.isInstalled)
        if not ok or not installed then
            return false
        end
    end
    return true
end

function Lib:FirstActivePage()
    return "General"
end

local function Trim(text)
    return (gsub(text or "", "^%s*(.-)%s*$", "%1"))
end

local function CopyValue(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for key, inner in pairs(value) do
        copy[CopyValue(key, seen)] = CopyValue(inner, seen)
    end
    return copy
end

local function Snap(value, step, minimum, maximum)
    local n = tonumber(value) or minimum or 0
    if minimum and n < minimum then
        n = minimum
    end
    if maximum and n > maximum then
        n = maximum
    end
    if step and step > 0 then
        n = floor((n / step) + 0.5) * step
    end
    return n
end

function Lib:IsSuite()
    return false
end

function Lib:SetSuiteMode()
    self.suite = false
end

function Lib:HasModule(id)
    return self.modules[id] ~= nil
end

function Lib:GetModule(id)
    return self.modules[id]
end

function Lib:IsModuleClaimed(id)
    return self:IsModuleActive(id)
end

local TITLE_BY_ID = {
    Threat = "Threat Meter",
    XPRep = "Tracker",
    Marks = "Marks Bar",
    ItsDead = "It's Dead",
    BuffTracker = "Tracker",
    Frames = "Frames",
    Nameplates = "It's Dead",
    GearSet = "Gear Set",
    Usage = "Addon Usage",
    Graphics = "Max Graphics",
    QoL = "Quality of Life",
    Tooltip = "Tooltip",
    LFG = "LFG",
    ClassQoL = "Class QoL",
    DruidMana = "Class QoL",
    SpellUpgrade = "Tracker",
    SpellRanks = "Tracker",
    Maps = "Maps",
    Guide = "Guide",
    Commerce = "Commerce",
    Avoid = "Threat Meter",
    Loot = "Loot",
    Quest = "Quality of Life",
    General = "General",
}

function Lib:ActiveModules()
    local list = {}
    for i = 1, #self.order do
        local spec = self.modules[self.order[i]]
        if spec then
            list[#list + 1] = spec
        end
    end
    if #list == 0 and _G.XiusUI and type(XiusUI.moduleList) == "table" and not self:IsSuite() then
        for i = 1, #XiusUI.moduleList do
            local id = XiusUI.moduleList[i]
            if XiusUI.ModuleInstalled and XiusUI:ModuleInstalled(id) then
                list[#list + 1] = {
                    id = id,
                    title = TITLE_BY_ID[id] or id,
                }
            end
        end
    end
    return list
end

function Lib:GetTitle()
    return "Xius Core"
end

local function NormalizeSubTabs(spec)
    if type(spec) ~= "table" or type(spec.subTabs) ~= "table" or #spec.subTabs == 0 then
        return nil
    end
    local normalized = {}
    for i = 1, #spec.subTabs do
        local entry = spec.subTabs[i]
        if type(entry) == "string" and entry ~= "" then
            normalized[#normalized + 1] = {
                id = entry,
                text = entry,
                label = entry,
            }
        elseif type(entry) == "table" then
            local text = entry.text or entry.label or entry.title or entry.name or entry.id or (i == 1 and "General" or ("Tab " .. i))
            local id = entry.id or entry.key or entry.value or text
            entry.id = tostring(id)
            entry.text = tostring(text)
            entry.label = entry.label or entry.text
            normalized[#normalized + 1] = entry
        end
    end
    if #normalized == 0 then
        spec.subTabs = nil
        return nil
    end
    spec.subTabs = normalized
    local current = spec.activeSubTab
    local found = false
    if current ~= nil then
        for i = 1, #normalized do
            if normalized[i].id == current then
                found = true
                break
            end
        end
    end
    if not found then
        spec.activeSubTab = normalized[1].id
    end
    return normalized
end

function Lib:NormalizeSubTabs(spec)
    return NormalizeSubTabs(spec)
end

function Lib:RegisterModule(spec)
    if type(spec) ~= "table" or type(spec.id) ~= "string" or spec.id == "" then
        return nil
    end
    if spec.suiteOwned then
        return nil
    end
    -- Retired / renamed satellite ids → current suite ids.
    if spec.id == "Quest" or spec.id == "QuestCollapser" then
        spec.id = "QoL"
    end
    if spec.id == "SpellRanks" then
        spec.id = "SpellUpgrade"
    end
    if spec.id == "DruidMana" then
        spec.id = "ClassQoL"
    end
    if spec.id == "Avoid" then
        spec.id = "Threat"
    end
    if spec.id == "Nameplates" or spec.id == "Plates" or spec.id == "FlightMap" then
        return nil
    end
    local entry = self:CatalogEntry(spec.id)
    local existing = self.modules[spec.id]
    if existing and existing.builtin and not spec.builtin then
        return existing
    end
    if not existing then
        self.order[#self.order + 1] = spec.id
    end
    spec.group = (entry and entry.group) or spec.group or "AddOns"
    spec.order = (entry and entry.order) or tonumber(spec.order) or 100
    spec.menuTitle = spec.menuTitle or (entry and entry.menuTitle) or TITLE_BY_ID[spec.id] or spec.id
    spec.title = spec.title or (entry and entry.title) or spec.menuTitle
    if entry and entry.builtin then
        spec.builtin = true
    end
    NormalizeSubTabs(spec)
    self.modules[spec.id] = spec
    local cached = self.pageCache and self.pageCache[spec.id]
    if cached then
        cached:Hide()
        cached:SetParent(nil)
        self.pageCache[spec.id] = nil
    end
    if self.searchHits then
        wipe(self.searchHits)
    end
    if type(spec.slashCommands) == "table" then
        self:BindSlash(spec)
    end
    self:RefreshHost()
    if self.frame and self.frame:IsShown() and self.page == spec.id and not self._building then
        self:ShowPage(spec.id, true)
    end
    return spec
end

local slashSet

local function KnownSlash(command)
    if slashSet and slashSet[command] then
        return true
    end
    if type(SlashCmdList) ~= "table" then
        return false
    end
    for name in pairs(SlashCmdList) do
        if type(name) == "string" then
            local index = 1
            while true do
                local bound = _G["SLASH_" .. name .. index]
                if type(bound) ~= "string" then
                    break
                end
                if bound == command then
                    slashSet = slashSet or {}
                    slashSet[command] = true
                    return true
                end
                index = index + 1
            end
        end
    end
    return false
end

function Lib:BindSlash(spec)
    if type(spec.slashCommands) ~= "table" then
        return
    end
    local key = "XIUSLIB_" .. string.upper(spec.id)
    if SlashCmdList[key] then
        return
    end
    local bound = 0
    for i = 1, #spec.slashCommands do
        local command = spec.slashCommands[i]
        if type(command) == "string" and string.sub(command, 1, 1) == "/" and not KnownSlash(command) then
            bound = bound + 1
            _G["SLASH_" .. key .. bound] = command
            if slashSet then
                slashSet[command] = true
            end
        end
    end
    if bound > 0 then
        SlashCmdList[key] = function()
            Lib:OpenModule(spec.id)
        end
    end
end

function Lib:UsesCoreWindow()
    return false
end

-- Keeps the right-hand scroll area inside its box. The 6px pads at the top and bottom
-- plus clipping stop half-scrolled text and controls from showing outside the viewport.
Lib.SCROLL_PAD = 6

function Lib:PlaceScroll(topOffset)
    local scroll = self.scroll
    local inset = self.inset
    if not scroll or not inset then
        return
    end
    local pad = self.SCROLL_PAD
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 0, -((topOffset or 46) + pad))
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -22, 8 + pad)
    if scroll.SetClipsChildren then
        scroll:SetClipsChildren(true)
    end
    if self.child and self.child.SetClipsChildren then
        self.child:SetClipsChildren(true)
    end
end

-- The settings window always sits in the DIALOG strata and comes to the front when shown,
-- so floating HUD bars from other Xius addons never draw over its header or borders.
function Lib:EnforceStrata()
    local frame = self.frame
    if not frame then
        return
    end
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    if frame:IsShown() and frame.Raise then
        frame:Raise()
    end
end

function Lib:RefreshHost()
    if XiusUI and XiusUI.options and XiusUI.options.ApplyLibraryPolicy then
        XiusUI.options:ApplyLibraryPolicy()
    end
    if self.frame and self.frame.SetTitle then
        pcall(self.frame.SetTitle, self.frame, self:GetTitle())
    elseif self.frame and self.frame.TitleText then
        self.frame.TitleText:SetText(self:GetTitle())
    end
    if self.PlaceWindowTitle then
        self:PlaceWindowTitle()
    end
    if self.titleText then
        self.titleText:SetText(self:GetTitle())
    end
    if self.RebuildSidebar then
        self:RebuildSidebar()
    end
    if self.SyncSidebar then
        self:SyncSidebar()
    end
end

local function SettingsLockdown()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(locked) then
        return true
    end
    return locked and true or false
end

-- Queue settings opens until lockdown ends so "after combat" always pops the window.
local function DeferSettingsOpen(key, fn)
    if type(fn) ~= "function" then
        return false
    end
    if not SettingsLockdown() then
        pcall(fn)
        return true
    end
    if XiusCore and XiusCore.UseService then
        local gate = XiusCore:UseService("CombatGate")
        if gate and gate.Defer then
            if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
                DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Core]|r Options open after combat.")
            end
            return gate:Defer(key or "xius-settings-open", fn)
        end
    end
    Lib._openAfterCombat = Lib._openAfterCombat or {}
    Lib._openAfterCombat[key or "default"] = fn
    if not Lib._openRegen then
        local watcher = CreateFrame("Frame")
        watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
        watcher:SetScript("OnEvent", function(self)
            if SettingsLockdown() then
                return
            end
            local pending = Lib._openAfterCombat
            Lib._openAfterCombat = {}
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if type(pending) == "table" then
                for _, openFn in pairs(pending) do
                    pcall(openFn)
                end
            end
        end)
        Lib._openRegen = watcher
    else
        Lib._openRegen:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Core]|r Options open after combat.")
    end
    return true
end

local function ResolvePageRedirect(pageId, subTab)
    if pageId == "Quest" or pageId == "QuestCollapser" then
        return "QoL", subTab
    elseif pageId == "SpellRanks" or pageId == "Spell Ranks" or pageId == "SpellUpgrade" or pageId == "Spell Upgrade" or pageId == "XiusSpellUpgrade" then
        return "XPRep", "spellupgrade"
    elseif pageId == "DruidMana" then
        return "ClassQoL", subTab
    elseif pageId == "Avoid" then
        return "Threat", subTab or "avoid"
    elseif pageId == "Chat" or pageId == "XiusChat" then
        return "LFG", subTab or "chat"
    elseif pageId == "OneBank" or pageId == "One Bank" or pageId == "XiusOneBank" then
        return "Commerce", subTab or "onebank"
    elseif pageId == "Auction" or pageId == "XiusAuction" then
        return "Commerce", subTab or "auction"
    elseif pageId == "GuildProfessions" or pageId == "Guild Professions" or pageId == "XiusGuildProfessions" then
        return "Commerce", subTab or "guildprofessions"
    elseif pageId == "Debug" or pageId == "XiusDebug" then
        return "General", subTab or "debug"
    elseif pageId == "GuideNav" or pageId == "Guide Nav" or pageId == "XiusGuide_Nav" then
        return "Guide", subTab or "navigation"
    elseif pageId == "BuffTracker" or pageId == "Buff Tracker" or pageId == "XiusBuffTracker" then
        return "XPRep", "bufftracker"
    elseif pageId == "Nameplates" or pageId == "Plates" or pageId == "XiusPlates" then
        return "ItsDead", subTab or "plates"
    end
    return pageId, subTab
end

function Lib:Open(page, subTab)
    local targetPage, targetSub = ResolvePageRedirect(page, subTab)
    DeferSettingsOpen("open:" .. tostring(targetPage or "General") .. ":" .. tostring(targetSub or ""), function()
        Lib:OpenStandalone(targetPage, targetSub)
    end)
end

function Lib:OpenModule(id, subTab)
    self:Open(id, subTab)
end

function Lib:Toggle(page, subTab)
    -- Closing while shown is always safe in combat; only opening is deferred.
    local targetPage, targetSub = ResolvePageRedirect(page, subTab)
    self:CreateWindow()
    local spec = targetPage and self.modules and self.modules[targetPage]
    local sameSubTab = not targetSub or not spec or spec.activeSubTab == targetSub
    if self.frame and self.frame:IsShown() and (not targetPage or (self.page == targetPage and sameSubTab)) and self.mode ~= "profiles" then
        -- Direct Hide (not HideUIPanel): works in combat. SafeHideSettings is defined later.
        pcall(function()
            if self.CloseDropdownMenu then
                self:CloseDropdownMenu()
            end
        end)
        pcall(self.frame.Hide, self.frame)
        return
    end
    self:OpenModule(targetPage, targetSub)
end

function Lib:DoResetModule(id)
    local spec = self.modules[id]
    if not spec then
        return
    end
    if type(spec.onResetDefaults) == "function" then
        pcall(spec.onResetDefaults)
        if self.RefreshPage then
            self:RefreshPage()
        end
        return
    end
    local db = type(spec.getDB) == "function" and spec.getDB() or nil
    if type(spec.defaults) == "table" and type(db) == "table" then
        for key, value in pairs(spec.defaults) do
            db[key] = CopyValue(value)
        end
    end
    if self.RefreshPage then
        self:RefreshPage()
    end
end

function Lib:ResetModule(id)
    local spec = self.modules and self.modules[id]
    if not spec then
        return
    end
    local confirm = spec.resetConfirm
    if type(confirm) == "string" and confirm ~= "" and StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs.XIUS_RESET_MODULE = StaticPopupDialogs.XIUS_RESET_MODULE or {
            text = "%s",
            button1 = YES or "Yes",
            button2 = NO or "No",
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        StaticPopupDialogs.XIUS_RESET_MODULE.OnAccept = function()
            Lib:DoResetModule(id)
        end
        StaticPopup_Show("XIUS_RESET_MODULE", confirm)
        return
    end
    self:DoResetModule(id)
end

local function FramesInCombat()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(locked) then
        return true
    end
    return locked and true or false
end

-- SettingsFrameTemplate's built-in X often goes through HideUIPanel, which combat blocks.
-- A plain Hide() on this addon frame is always safe and works while fighting.
local function SafeHideSettings(frame)
    frame = frame or Lib.frame
    if not frame then
        return
    end
    pcall(function()
        if Lib.CloseDropdownMenu then
            Lib:CloseDropdownMenu()
        end
    end)
    pcall(frame.Hide, frame)
end

local function WireCloseButton(btn, frame)
    if not btn then
        return
    end
    btn:SetScript("OnClick", function()
        SafeHideSettings(frame)
    end)
end

-- Neutralize Blizzard template close buttons and install one unprotected X that always works.
local function InstallCombatSafeClose(frame)
    if not frame or frame.XiusCoreClose then
        return
    end
    local natives = {
        frame.CloseButton,
        frame.ClosePanelButton,
        frame.Close,
        frame.CloseButtonNineSlice and frame.CloseButtonNineSlice.Button,
    }
    if frame.TitleContainer then
        natives[#natives + 1] = frame.TitleContainer.CloseButton
    end
    for i = 1, #natives do
        local native = natives[i]
        if native then
            pcall(function()
                native:SetScript("OnClick", nil)
                if native.Disable then
                    native:Disable()
                end
                if native.EnableMouse then
                    native:EnableMouse(false)
                end
                if native.Hide then
                    native:Hide()
                end
                if native.SetAlpha then
                    native:SetAlpha(0)
                end
            end)
        end
    end
    local btn = CreateFrame("Button", nil, frame)
    btn:SetSize(24, 24)
    btn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    btn:SetFrameLevel((frame.GetFrameLevel and frame:GetFrameLevel() or 1) + 30)
    btn:EnableMouse(true)
    if btn.RegisterForClicks then
        btn:RegisterForClicks("LeftButtonUp")
    end
    local normal = btn:CreateTexture(nil, "ARTWORK")
    normal:SetAllPoints()
    normal:SetTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
    btn:SetNormalTexture(normal)
    local pushed = btn:CreateTexture(nil, "ARTWORK")
    pushed:SetAllPoints()
    pushed:SetTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
    btn:SetPushedTexture(pushed)
    local highlight = btn:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight")
    highlight:SetBlendMode("ADD")
    btn:SetHighlightTexture(highlight)
    WireCloseButton(btn, frame)
    btn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Close", 1, 0.82, 0)
            GameTooltip:AddLine("Works in combat.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    frame.XiusCoreClose = btn
end

function Lib:UnlockModule(id)
    if FramesInCombat() then
        return
    end
    local spec = self.modules[id]
    if spec then
        self:ApplyModuleFrames(spec, true)
    end
end

local function SayFrames(unlocked)
    local frame = DEFAULT_CHAT_FRAME
    if not (frame and frame.AddMessage) then
        return
    end
    if unlocked then
        frame:AddMessage("|cffFFD100[Xius Core]|r All Xius frames unlocked for moving.")
    else
        frame:AddMessage("|cffFFD100[Xius Core]|r All Xius frames locked.")
    end
end

function Lib:RegisterMover(key, frame, label, onUnlockChanged, onReset, onSave)
    if XiusUI and XiusUI.RegisterMover then
        return XiusUI:RegisterMover(key, frame, label, onUnlockChanged, onReset, onSave)
    end
end

function Lib:ApplyModuleFrames(spec, unlocked)
    if type(spec) ~= "table" then
        return
    end
    if type(spec.onUnlock) == "function" then
        pcall(spec.onUnlock, unlocked and true or false)
        return
    end
    if unlocked and type(spec.onUnlockFrames) == "function" then
        pcall(spec.onUnlockFrames)
    end
    if not unlocked and type(spec.onLock) == "function" then
        pcall(spec.onLock)
    end
end

function Lib:RefreshUnlockButton()
    local button = self.unlockButton
    if not button then
        return
    end
    local unlocked
    if XiusUI and XiusUI.FramesUnlocked then
        unlocked = XiusUI:FramesUnlocked()
    else
        unlocked = self.framesUnlockQueued
        if unlocked == nil then
            unlocked = self.framesUnlocked and true or false
        end
    end
    if unlocked then
        button:SetText("Lock Frames")
    else
        button:SetText("Unlock Frames")
    end
    local font = button.GetFontString and button:GetFontString()
    if not font and button.Text then
        font = button.Text
    end
    if font and font.SetTextColor then
        if unlocked then
            font:SetTextColor(1, 0.82, 0)
        else
            font:SetTextColor(1, 1, 1)
        end
    end
end

function Lib:NoteFramesLocked()
    self:SetFramesUnlocked(false)
end

local function EnsureFrameRegen()
    if Lib.framesRegen then
        return
    end
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function()
        local queued = Lib.framesUnlockQueued
        if queued == nil and XiusUI then
            queued = XiusUI.framesUnlockQueued
        end
        if queued == nil then
            return
        end
        Lib.framesUnlockQueued = nil
        if XiusUI then
            XiusUI.framesUnlockQueued = nil
        end
        Lib:SetFramesUnlocked(queued)
    end)
    Lib.framesRegen = watcher
end

function Lib:SetFramesUnlocked(unlocked)
    unlocked = unlocked and true or false
    if FramesInCombat() then
        self.framesUnlockQueued = unlocked
        if XiusUI then
            XiusUI.framesUnlockQueued = unlocked
        end
        EnsureFrameRegen()
        self:RefreshUnlockButton()
        return
    end
    self.framesUnlockQueued = nil
    if XiusUI then
        XiusUI.framesUnlockQueued = nil
    end
    local previous = XiusUI and XiusUI.framesUnlocked
    if previous == nil then
        previous = self.framesUnlocked
    end
    local changed = (previous and true or false) ~= unlocked
    self.framesUnlocked = unlocked
    if XiusUI then
        XiusUI.framesUnlocked = unlocked
        XiusUI.moversUnlocked = unlocked
        if XiusUI.ApplyRegisteredMovers then
            XiusUI:ApplyRegisteredMovers(unlocked)
        end
        if XiusUI.RefreshMoverButton then
            XiusUI:RefreshMoverButton()
        end
    end
    local modules = self.modules or {}
    for _, spec in pairs(modules) do
        self:ApplyModuleFrames(spec, unlocked)
    end
    self:RefreshUnlockButton()
    if self.frame and self.frame:IsShown() and self.RefreshPage then
        self:RefreshPage()
    end
    if changed then
        SayFrames(unlocked)
    end
end

function Lib:ToggleFramesUnlocked()
    local current
    if XiusUI and XiusUI.FramesUnlocked then
        current = XiusUI:FramesUnlocked()
    else
        current = self.framesUnlockQueued
        if current == nil then
            current = self.framesUnlocked and true or false
        end
    end
    self:SetFramesUnlocked(not current)
end

function Lib:RefreshPage()
    if SettingsLockdown() then
        self._combatRefreshDirty = true
        if not self._combatRefreshWatch then
            local watch = CreateFrame("Frame")
            self._combatRefreshWatch = watch
            watch:RegisterEvent("PLAYER_REGEN_ENABLED")
            watch:SetScript("OnEvent", function()
                if Lib._combatRefreshDirty then
                    Lib._combatRefreshDirty = nil
                    Lib:RefreshPage()
                end
            end)
        end
        return
    end
    local rows = self.rows
    if type(rows) ~= "table" then
        return
    end
    for i = 1, #rows do
        if rows[i].Refresh then
            pcall(rows[i].Refresh, rows[i])
        end
    end
end

function Lib:RefreshFooter()
    local character = self.profileMode == "character"
    if self.globalBtn then
        self.globalBtn:SetAlpha(character and 0.55 or 1)
    end
    if self.charBtn then
        self.charBtn:SetAlpha(character and 1 or 0.55)
    end
end

local function Tip(frame, title, text)
    if not text or text == "" or not frame.HookScript then
        return
    end
    frame:HookScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title or "", GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

local function WidgetAPI(parent)
    local api = {
        parent = parent,
        y = 0,
        rows = {},
        pageTitle = "",
        sawSection = false,
        currentSubTab = nil,
        currentSubTabTitle = nil,
        currentSectionTitle = nil,
        currentSectionRow = nil,
        explicitSubTabs = false,
        discoveredSubTabs = {},
    }
    local LABEL_R, LABEL_G, LABEL_B = 1.0, 1.0, 1.0
    local HELP_R, HELP_G, HELP_B = 0.50, 0.50, 0.50

    local function Paint(texture, r, g, b, a)
        if texture.SetColorTexture then
            texture:SetColorTexture(r, g, b, a)
        else
            texture:SetTexture("Interface\\Buttons\\WHITE8X8")
            texture:SetVertexColor(r, g, b, a)
        end
    end

    local function Track(row, height, searchText)
        row.rowHeight = height
        row.subTab = api.currentSubTab
        row.subTabTitle = api.currentSubTabTitle
        row.sectionTitle = api.currentSectionTitle
        if not row.isSection then
            row.sectionRow = api.currentSectionRow
        end
        local fullSearch = searchText or ""
        if not row.isSection then
            if api.currentSectionTitle and api.currentSectionTitle ~= "" then
                fullSearch = fullSearch .. " " .. api.currentSectionTitle
            end
            if api.currentSubTabTitle and api.currentSubTabTitle ~= "" then
                fullSearch = fullSearch .. " " .. api.currentSubTabTitle
            end
        end
        row.searchText = string.lower(fullSearch)
        row:SetHeight(height)
        row:EnableMouse(true)
        if not row.isSection then
            local searchHover = row:CreateTexture(nil, "BACKGROUND")
            local inset = row.gridHalf and 2 or 12
            searchHover:SetPoint("TOPLEFT", row, "TOPLEFT", inset, 0)
            searchHover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -inset, 1)
            Paint(searchHover, 0.22, 0.18, 0.08, 0.38)
            searchHover:Hide()
            row.searchHover = searchHover
            row:HookScript("OnEnter", function(self)
                if (Lib.query or "") ~= "" and self.subTab and self.searchHover then
                    self.searchHover:Show()
                end
            end)
            row:HookScript("OnLeave", function(self)
                if self.searchHover then
                    self.searchHover:Hide()
                end
            end)
        end
        row:SetScript("OnMouseUp", function(self, mouseButton)
            if mouseButton == "LeftButton" then
                if self.checkButton and self.checkButton.Click and self.gridHalf then
                    self.checkButton:Click()
                    return
                end
                if (Lib.query or "") ~= "" and self.subTab then
                    Lib:ActivateSearchResultRow(self)
                end
            end
        end)
        api.rows[#api.rows + 1] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, api.y)
        row:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
        api.y = api.y - height
        return row
    end

    local function CreateSubTabSearchHeader(tabId, tabTitle)
        local row = CreateFrame("Frame", nil, api.parent)
        row.isSection = true
        row.isSubTabHeader = true
        local raw = string.upper(tabTitle or tabId or "")
        row.rawSectionText = raw
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", row, "TOPLEFT", 16, -6)
        fs:SetText(raw)
        local font, _, flags = fs:GetFont()
        if font then
            fs:SetFont(font, 11, flags or "")
        end
        fs:SetTextColor(0.95, 0.78, 0.28)
        row.sectionFS = fs
        local line = row:CreateTexture(nil, "ARTWORK")
        line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 14, 1)
        line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -14, 1)
        Lib:ApplyDividerTheme(line)
        Track(row, 24, tabTitle or tabId or "")
        row:Hide()
        return row
    end

    function api:BeginSubTabPass(id, title)
        self.currentSubTab = id
        self.currentSubTabTitle = title or id
        self.currentSectionTitle = nil
        self.currentSectionRow = nil
        self.sawSection = false
        self.y = 0
        CreateSubTabSearchHeader(id, title or id)
    end

    function api:SetSubTab(id, title)
        if type(id) ~= "string" or id == "" then
            return
        end
        self.explicitSubTabs = true
        local label = (type(title) == "string" and title ~= "") and title or id
        local exists = false
        for i = 1, #self.discoveredSubTabs do
            if self.discoveredSubTabs[i].id == id then
                exists = true
                break
            end
        end
        if not exists then
            self.discoveredSubTabs[#self.discoveredSubTabs + 1] = {
                id = id,
                text = label,
                label = label,
            }
        end
        self:BeginSubTabPass(id, label)
    end

    function api:SubTab(id, title, buildFn)
        if type(title) == "function" then
            buildFn = title
            title = id
        end
        self:SetSubTab(id, title)
        if type(buildFn) == "function" then
            buildFn(self.parent, self)
        end
    end
    api.AddSubTab = api.SubTab

    local function RowDivider(row, isHalf)
        local line = row:CreateTexture(nil, "BORDER")
        line:SetHeight(1)
        local pad = isHalf and 2 or 14
        line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", pad, 0)
        line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -pad, 0)
        Paint(line, 0.28, 0.24, 0.16, isHalf and 0.14 or 0.20)
    end

    local function AnchorRight(widget, row, width, height, rightPad)
        widget:SetSize(width, height)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -(rightPad or 16), 0)
    end

    local function TextWidth(row, controlWidth, explicitHostWidth)
        local ctrlW = type(controlWidth) == "number" and controlWidth or 0
        local host = (type(explicitHostWidth) == "number" and explicitHostWidth) or Lib:SafeNum(row:GetWidth())
        if type(host) ~= "number" or host < 100 then
            host = Lib:SafeNum(parent:GetWidth())
        end
        if type(host) ~= "number" or host < 100 then
            host = 520
        end
        local padL = row.gridHalf and 4 or 14
        local padR = row.gridHalf and 6 or 16
        local gap = (ctrlW > 0) and 12 or 0
        local width = host - padL - padR - ctrlW - gap
        if width < 64 then
            width = 64
        end
        return width
    end

    local function MeasuredHeight(fontString)
        if not fontString or not fontString.GetStringHeight then
            return 0
        end
        local text = fontString.GetText and fontString:GetText() or ""
        if (issecretvalue and issecretvalue(text)) or type(text) ~= "string" or text == "" then
            return 0
        end
        local height = Lib:SafeNum(fontString:GetStringHeight(), 0)
        if height > 1 then
            return height
        end
        local width = Lib:SafeNum(fontString:GetWidth())
        if not width or width < 8 then
            width = 200
        end
        local lines = math.max(1, math.ceil(string.len(text) / math.max(8, math.floor(width / 6))))
        return lines * 12
    end

    local function StyleCaption(row, label, tip, controlWidth, showInlineHelp)
        row.controlWidth = controlWidth or 0
        local padL = row.gridHalf and 4 or 14
        local caption = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        local font, _, flags = caption:GetFont()
        if font then
            caption:SetFont(font, 11.5, flags or "")
        end
        caption:SetTextColor(LABEL_R, LABEL_G, LABEL_B)
        caption:SetJustifyH("LEFT")
        caption:SetWordWrap(not row.gridHalf)
        if row.gridHalf and caption.SetMaxLines then
            pcall(caption.SetMaxLines, caption, 1)
        end
        caption:SetText(label or "")
        row.caption = caption
        local help = (showInlineHelp == true) and (tip or "") or ""
        if help ~= "" and not row.gridHalf then
            caption:SetPoint("TOPLEFT", row, "TOPLEFT", padL, -5)
            local sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            local subFont, _, subFlags = sub:GetFont()
            if subFont then
                sub:SetFont(subFont, 10, subFlags or "")
            end
            sub:SetPoint("TOPLEFT", caption, "BOTTOMLEFT", 0, -2)
            sub:SetJustifyH("LEFT")
            sub:SetWordWrap(true)
            sub:SetTextColor(HELP_R, HELP_G, HELP_B)
            sub:SetText(help)
            row.helpText = sub
        else
            caption:SetPoint("LEFT", row, "LEFT", padL, 0)
        end
        local function Reflow(self, explicitW)
            local hostW = type(explicitW) == "number" and explicitW or (type(self) == "number" and self or nil)
            local width = TextWidth(row, row.controlWidth, hostW)
            caption:SetWidth(width)
            if row.gridHalf then
                row.rowHeight = 24
                row:SetHeight(24)
                return
            end
            local descHeight = 0
            if row.helpText then
                row.helpText:SetWidth(width)
                descHeight = MeasuredHeight(row.helpText) or 0
            end
            local labelHeight = MeasuredHeight(caption) or 0
            local height
            if descHeight > 0 then
                height = math.max(30, 18 + descHeight + 8)
            else
                height = 26
            end
            if labelHeight > 16 then
                height = height + (labelHeight - 14)
            end
            row.rowHeight = height
            row:SetHeight(height)
        end
        row.Reflow = Reflow
        Reflow(row)
        return row.rowHeight
    end

    function api:AddSection(text, tip)
        self.currentSectionTitle = text or ""
        local pageTitle = self.pageTitle or ""
        if not self.currentSubTab and pageTitle ~= "" and string.lower(text or "") == string.lower(pageTitle) then
            return nil
        end
        local gap = self.sawSection and 12 or 2
        self.sawSection = true
        local row = CreateFrame("Frame", nil, self.parent)
        row.isSection = true
        local raw = string.upper(text or "")
        row.rawSectionText = raw
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -gap)
        fs:SetText(raw)
        local font, _, flags = fs:GetFont()
        if font then
            fs:SetFont(font, 11.5, flags or "")
        end
        if _G.XiusCore and type(_G.XiusCore.ApplyHeaderFont) == "function" then
            _G.XiusCore:ApplyHeaderFont(fs)
        else
            fs:SetTextColor(1.0, 0.82, 0.0)
            if fs.SetShadowColor then pcall(fs.SetShadowColor, fs, 0, 0, 0, 1) end
            if fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
        end
        row.sectionFS = fs
        local line = row:CreateTexture(nil, "ARTWORK")
        line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 14, 1)
        line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -14, 1)
        Lib:ApplyDividerTheme(line)
        self.currentSectionRow = row
        if tip and tip ~= "" then
            Tip(row, text, tip)
        end
        return Track(row, gap + 20, text)
    end

    function api:AddNote(text, tip)
        local getter = type(text) == "function" and text or function()
            return text
        end
        local row = CreateFrame("Frame", nil, self.parent)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -1)
        fs:SetPoint("RIGHT", row, "RIGHT", -14, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        fs:SetTextColor(HELP_R, HELP_G, HELP_B)
        local shown = getter() or ""
        fs:SetText(shown)
        function row:Refresh()
            fs:SetText(getter() or "")
        end
        local lineCount = 1
        for _ in string.gmatch(shown, "\n") do
            lineCount = lineCount + 1
        end
        local height = lineCount > 1 and (lineCount * 15 + 4) or 18
        if lineCount == 1 then
            local len = string.len(shown)
            if len > 160 then
                height = 42
            elseif len > 90 then
                height = 28
            elseif len > 65 then
                height = 22
            end
        end
        if tip and tip ~= "" then
            Tip(row, shown, tip)
        end
        return Track(row, height, shown)
    end

    local function EvalDisabled(opts)
        if type(opts) ~= "table" or opts.disabled == nil then
            return false
        end
        if type(opts.disabled) == "function" then
            local ok, res = pcall(opts.disabled)
            return ok and res and true or false
        end
        return opts.disabled and true or false
    end

    function api:AddCheckbox(label, get, set, tip, opts)
        local isHalf = not (type(opts) == "table" and opts.width == "full")
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        local box
        local templates = { "UICheckButtonTemplate", "SettingsCheckboxTemplate" }
        for i = 1, #templates do
            local created
            local ok = pcall(function()
                created = CreateFrame("CheckButton", nil, row, templates[i])
            end)
            if ok and created then
                box = created
                break
            end
        end
        if not box then
            box = CreateFrame("CheckButton", nil, row)
        end
        box:SetSize(22, 22)
        if box.Text then
            box.Text:Hide()
        end
        if Lib:IsDarkTheme() and type(box.GetCheckedTexture) == "function" then
            local okK, chk = pcall(box.GetCheckedTexture, box)
            if okK and type(chk) == "table" then
                if chk.SetDesaturated then pcall(chk.SetDesaturated, chk, true) end
                if chk.SetVertexColor then pcall(chk.SetVertexColor, chk, 0.294, 0.537, 0.780, 1) end
            end
        end
        row.checkButton = box

        local rowHeight
        if isHalf then
            box:ClearAllPoints()
            box:SetPoint("LEFT", row, "LEFT", 2, 0)
            local caption = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            local font, _, flags = caption:GetFont()
            if font then
                caption:SetFont(font, 11.5, flags or "")
            end
            caption:SetTextColor(LABEL_R, LABEL_G, LABEL_B)
            caption:SetJustifyH("LEFT")
            caption:SetWordWrap(false)
            if caption.SetMaxLines then
                pcall(caption.SetMaxLines, caption, 1)
            end
            caption:SetPoint("LEFT", box, "RIGHT", 5, 0)
            caption:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            caption:SetText(label or "")
            row.caption = caption
            row.rowHeight = 24
            row:SetHeight(24)
            rowHeight = 24
            RowDivider(row, true)
        else
            local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
            rowHeight = StyleCaption(row, label, tip, 24, inlineDesc)
            RowDivider(row, false)
            AnchorRight(box, row, 22, 22, 16)
        end

        function row:Refresh()
            box:SetChecked(get and get() and true or false)
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if box.SetEnabled then
                box:SetEnabled(not dis)
            end
        end
        box:SetScript("OnClick", function(self)
            if EvalDisabled(opts) then
                row:Refresh()
                return
            end
            if set then
                set(self:GetChecked() and true or false)
            end
            row:Refresh()
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row)
            end
        end)
        row:Refresh()
        Tip(box, label, tip)
        Tip(row, label, tip)
        return Track(row, rowHeight, (label or "") .. " " .. (tip or ""))
    end

    function api:AddDropdown(label, items, get, set, tip, opts)
        local isHalf = (type(opts) == "table" and opts.width == "half") and true or false
        local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
        local ctrlW = isHalf and 126 or 210
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        local rowHeight = StyleCaption(row, label, tip, ctrlW, inlineDesc)
        RowDivider(row, isHalf)
        local button = CreateFrame("Button", nil, row, BackdropTemplateMixin and "BackdropTemplate" or nil)
        AnchorRight(button, row, ctrlW, 22, isHalf and 4 or 16)
        Lib:GuardBackdrop(button)
        if not Lib:ApplyDarkBackdrop(button, false) then
            local bg = button:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            Paint(bg, 0.06, 0.06, 0.08, 0.98)
        end
        local caption = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        caption:SetPoint("LEFT", button, "LEFT", 8, 0)
        caption:SetPoint("RIGHT", button, "RIGHT", -22, 0)
        caption:SetJustifyH("LEFT")
        caption:SetWordWrap(false)
        caption:SetTextColor(0.92, 0.92, 0.94)
        local font, _, flags = caption:GetFont()
        if font then
            caption:SetFont(font, 12, flags or "")
        end
        local chevron = button:CreateTexture(nil, "ARTWORK")
        chevron:SetSize(18, 18)
        chevron:SetPoint("RIGHT", button, "RIGHT", -3, 0)
        chevron:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        button._xiusChevron = chevron
        if Lib:IsDarkTheme() then
            if chevron.SetDesaturated then pcall(chevron.SetDesaturated, chevron, true) end
            if chevron.SetVertexColor then pcall(chevron.SetVertexColor, chevron, 0.863, 0.886, 0.925, 0.95) end
        end
        local chevronHl = button:CreateTexture(nil, "HIGHLIGHT")
        chevronHl:SetAllPoints(chevron)
        chevronHl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        chevronHl:SetBlendMode("ADD")
        local function SelectedValue()
            if get then return get() end
        end
        local function EntryText(entry)
            return entry.text or entry.label or tostring(entry.value)
        end
        local function Caption(value)
            if type(items) == "table" then
                for i = 1, #items do
                    if items[i].value == value then
                        return EntryText(items[i])
                    end
                end
            end
            return value ~= nil and tostring(value) or ""
        end
        function row:Refresh()
            caption:SetText(Caption(SelectedValue()))
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if button.SetEnabled then
                button:SetEnabled(not dis)
            end
        end
        button:SetScript("OnClick", function()
            if EvalDisabled(opts) then
                return
            end
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row)
            end
            if Lib.menu and Lib.menuButton == button and Lib.menu:IsShown() then
                Lib:CloseDropdownMenu()
                return
            end
            if Lib.dropdownClosedAt and GetTime and (GetTime() - Lib.dropdownClosedAt) < 0.05 then
                return
            end
            Lib:CloseDropdownMenu()
            local menu = Lib.menuPool
            if not menu then
                menu = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
                menu:SetSize(220, 32)
                menu:SetFrameStrata("TOOLTIP")
                menu:SetToplevel(true)
                menu:SetClampedToScreen(true)
                Lib:GuardBackdrop(menu)
                Lib:ApplyDarkBackdrop(menu, false)
                menu:EnableMouseWheel(true)
                menu:SetScript("OnHide", function(self)
                    if Lib.menu == self then
                        Lib.menu = nil
                        Lib.menuButton = nil
                    end
                    if Lib.menuCatcher then
                        Lib.menuCatcher:Hide()
                    end
                end)
                menu.choices = {}
                Lib.menuPool = menu
            end
            menu:SetFrameLevel((button:GetFrameLevel() or 1) + 50)
            local count = type(items) == "table" and #items or 0
            local limit = type(opts) == "table" and opts.maxVisible or count
            local visible = math.min(count, limit)
            local lastOffset = count - visible
            local offset = 0
            local selected = SelectedValue()
            if lastOffset > 0 then
                for i = 1, count do
                    if items[i].value == selected then
                        offset = math.min(i - 1, lastOffset)
                        break
                    end
                end
                if not menu.scrollHint then
                    local hint = menu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    hint:SetPoint("BOTTOM", menu, "BOTTOM", 0, 7)
                    menu.scrollHint = hint
                end
                menu.scrollHint:Show()
            elseif menu.scrollHint then
                menu.scrollHint:Hide()
            end
            menu:SetSize(220, max(28, visible * 22 + (lastOffset > 0 and 24 or 8)))
            menu:ClearAllPoints()
            menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -2)
            local choices = menu.choices
            for i = visible + 1, #choices do
                choices[i]:Hide()
            end
            local function RenderChoices()
                for i = 1, visible do
                    local item = items[offset + i]
                    local chosen = item.value == selected
                    local choice = choices[i]
                    if not choice then
                        choice = CreateFrame("Button", nil, menu)
                        choice:SetSize(204, 20)
                        local wash = choice:CreateTexture(nil, "BACKGROUND")
                        wash:SetAllPoints()
                        choice.wash = wash
                        local pip = choice:CreateTexture(nil, "ARTWORK")
                        pip:SetPoint("LEFT", choice, "LEFT", 0, 0)
                        pip:SetSize(2, 14)
                        choice.pip = pip
                        local choiceText = choice:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                        choiceText:SetPoint("LEFT", choice, "LEFT", 8, 0)
                        choiceText:SetPoint("RIGHT", choice, "RIGHT", -6, 0)
                        choiceText:SetJustifyH("LEFT")
                        choiceText:SetWordWrap(false)
                        choice.choiceText = choiceText
                        choice:SetScript("OnEnter", function(self)
                            Paint(self.wash, 0.32, 0.24, 0.08, 0.95)
                            self.choiceText:SetTextColor(1, 1, 1)
                        end)
                        choice:SetScript("OnLeave", function(self)
                            Paint(self.wash, 0.06, 0.06, 0.08, 0.98)
                            if self.chosen then
                                self.choiceText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                            else
                                self.choiceText:SetTextColor(1, 1, 1)
                            end
                        end)
                        choices[i] = choice
                    end
                    choice.chosen = chosen
                    choice:ClearAllPoints()
                    choice:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, -4 - (i - 1) * 22)
                    Paint(choice.wash, 0.06, 0.06, 0.08, 0.98)
                    Paint(choice.pip, GOLD[1], GOLD[2], GOLD[3], chosen and 1 or 0)
                    choice.choiceText:SetText(EntryText(item))
                    if chosen then
                        choice.choiceText:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                    else
                        choice.choiceText:SetTextColor(1, 1, 1)
                    end
                    choice:SetScript("OnClick", function()
                        if set then
                            set(item.value)
                        end
                        row:Refresh()
                        Lib:CloseDropdownMenu()
                    end)
                    choice:Show()
                end
                if lastOffset > 0 then
                    menu.scrollHint:SetText(string.format("Scroll to browse  %d-%d / %d", offset + 1, offset + visible, count))
                end
            end
            menu:SetScript("OnMouseWheel", function(_, delta)
                if lastOffset == 0 then
                    Lib:CloseDropdownMenu()
                    return
                end
                local nextOffset = max(0, math.min(lastOffset, offset - (delta > 0 and 3 or -3)))
                if nextOffset ~= offset then
                    offset = nextOffset
                    RenderChoices()
                end
            end)
            RenderChoices()
            local catcher = Lib.menuCatcher
            if not catcher then
                catcher = CreateFrame("Button", nil, UIParent)
                catcher:SetAllPoints(UIParent)
                catcher:SetFrameStrata("TOOLTIP")
                catcher:EnableMouse(true)
                catcher:EnableMouseWheel(true)
                catcher:RegisterForClicks("AnyUp")
                catcher:SetScript("OnMouseDown", function()
                    local open = Lib.menu
                    local owner = Lib.menuButton
                    if open and open:IsShown() and open:IsMouseOver() then
                        return
                    end
                    if owner and owner:IsShown() and owner:IsMouseOver() then
                        Lib:CloseDropdownMenu()
                        return
                    end
                    Lib:CloseDropdownMenu()
                end)
                catcher:SetScript("OnMouseWheel", function()
                    Lib:CloseDropdownMenu()
                end)
                Lib.menuCatcher = catcher
            end
            catcher:SetFrameLevel(max(1, (menu:GetFrameLevel() or 2) - 1))
            if catcher.EnableMouse then
                catcher:EnableMouse(true)
            end
            catcher:Show()
            if Lib.scroll and not Lib.scroll._xiusDropdownWheel then
                Lib.scroll._xiusDropdownWheel = true
                Lib.scroll:HookScript("OnMouseWheel", function()
                    if Lib.menu and Lib.menu:IsShown() then
                        Lib:CloseDropdownMenu()
                    end
                end)
            end
            Lib.menu = menu
            Lib.menuButton = button
            menu:Show()
        end)
        row:Refresh()
        Tip(button, label, tip)
        Tip(row, label, tip)
        return Track(row, rowHeight, (label or "") .. " " .. (tip or ""))
    end

    function api:AddSlider(label, minV, maxV, step, get, set, tip, opts)
        local minimum = tonumber(minV) or 0
        local maximum = tonumber(maxV) or 1
        local stride = tonumber(step) or 1
        local isHalf = (type(opts) == "table" and opts.width == "half") and true or false
        local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
        local barW = isHalf and 76 or 120
        local ctrlW = isHalf and 156 or 212
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        local rowHeight = StyleCaption(row, label, tip, ctrlW, inlineDesc)
        RowDivider(row, isHalf)

        local function Format(value)
            if stride < 1 then
                return string.format("%.2f", value)
            end
            return tostring(math.floor(value + 0.5))
        end

        local readout = CreateFrame("EditBox", nil, row)
        readout:SetSize(isHalf and 40 or 50, 18)
        readout:SetAutoFocus(false)
        readout:SetMaxLetters(8)
        readout:SetJustifyH("RIGHT")
        if GameFontHighlightSmall then
            readout:SetFontObject(GameFontHighlightSmall)
        end
        readout:SetPoint("RIGHT", row, "RIGHT", isHalf and -4 or -16, 0)

        local slider
        local control
        local backBtn
        local forwardBtn
        local okMinimal = pcall(function()
            control = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
        end)
        if okMinimal and control and control.Slider and control.Init then
            local steps = 1
            if stride > 0 and maximum > minimum then
                steps = math.max(1, math.floor(((maximum - minimum) / stride) + 0.5))
            end
            local initial = get and get() or minimum
            if pcall(control.Init, control, initial, minimum, maximum, steps) then
                slider = control.Slider
                slider:ClearAllPoints()
                slider:SetPoint("RIGHT", readout, "LEFT", -24, 0)
                slider:SetWidth(barW)
                slider:SetHeight(16)
                if control.Back then
                    backBtn = control.Back
                    control.Back:ClearAllPoints()
                    control.Back:SetSize(16, 16)
                    control.Back:SetPoint("RIGHT", slider, "LEFT", -4, 0)
                    if control.Back.HookScript then
                        control.Back:HookScript("OnClick", function()
                            if (Lib.query or "") ~= "" and row.subTab then
                                Lib:ActivateSearchResultRow(row)
                            end
                        end)
                    end
                end
                if control.Forward then
                    forwardBtn = control.Forward
                    control.Forward:ClearAllPoints()
                    control.Forward:SetSize(16, 16)
                    control.Forward:SetPoint("LEFT", slider, "RIGHT", 4, 0)
                    if control.Forward.HookScript then
                        control.Forward:HookScript("OnClick", function()
                            if (Lib.query or "") ~= "" and row.subTab then
                                Lib:ActivateSearchResultRow(row)
                            end
                        end)
                    end
                end
            else
                control:Hide()
                control = nil
            end
        end
        if not slider then
            local okOpt = pcall(function()
                slider = CreateFrame("Slider", nil, row, "OptionsSliderTemplate")
            end)
            if not okOpt or not slider then
                slider = CreateFrame("Slider", nil, row, BackdropTemplateMixin and "BackdropTemplate" or nil)
                slider:SetOrientation("HORIZONTAL")
                slider:SetSize(120, 17)
                Lib:GuardBackdrop(slider)
                if Lib:HasReadableSize(slider) and slider.SetBackdrop then
                    slider:SetBackdrop({
                        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
                        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
                        tile = true,
                        tileSize = 8,
                        edgeSize = 8,
                        insets = { left = 3, right = 3, top = 6, bottom = 6 },
                    })
                end
                slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
            end
            slider:ClearAllPoints()
            slider:SetPoint("RIGHT", readout, "LEFT", -24, 0)
            slider:SetSize(barW, 17)
            if slider.Low then slider.Low:Hide() end
            if slider.High then slider.High:Hide() end
            if slider.Text then slider.Text:Hide() end
            local back = CreateFrame("Button", nil, row)
            backBtn = back
            back:SetSize(16, 16)
            back:SetPoint("RIGHT", slider, "LEFT", -4, 0)
            back:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
            back:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
            local forward = CreateFrame("Button", nil, row)
            forwardBtn = forward
            forward:SetSize(16, 16)
            forward:SetPoint("LEFT", slider, "RIGHT", 4, 0)
            forward:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
            forward:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
            back:SetScript("OnClick", function()
                local cur = slider:GetValue()
                if (issecretvalue and issecretvalue(cur)) or type(cur) ~= "number" then cur = minimum end
                slider:SetValue(Snap(cur - stride, stride, minimum, maximum))
                if (Lib.query or "") ~= "" and row.subTab then
                    Lib:ActivateSearchResultRow(row)
                end
            end)
            forward:SetScript("OnClick", function()
                local cur = slider:GetValue()
                if (issecretvalue and issecretvalue(cur)) or type(cur) ~= "number" then cur = minimum end
                slider:SetValue(Snap(cur + stride, stride, minimum, maximum))
                if (Lib.query or "") ~= "" and row.subTab then
                    Lib:ActivateSearchResultRow(row)
                end
            end)
        end
        slider:SetMinMaxValues(minimum, maximum)
        if slider.SetValueStep then
            pcall(slider.SetValueStep, slider, stride)
        end
        if slider.SetObeyStepOnDrag then
            pcall(slider.SetObeyStepOnDrag, slider, true)
        end
        if slider.HookScript then
            slider:HookScript("OnMouseUp", function()
                if (Lib.query or "") ~= "" and row.subTab then
                    Lib:ActivateSearchResultRow(row)
                end
            end)
        end

        local function Push(value, fromSlider)
            local n = Snap(value, stride, minimum, maximum)
            if not fromSlider then
                slider.silent = true
                slider:SetValue(n)
                slider.silent = false
            end
            if not readout:HasFocus() then
                readout:SetText(Format(n))
            end
            if set then
                set(n)
            end
        end
        slider:SetScript("OnValueChanged", function(self, value)
            if self.silent then
                return
            end
            local n = Snap(value, stride, minimum, maximum)
            if not readout:HasFocus() then
                readout:SetText(Format(n))
            end
            if set then
                set(n)
            end
        end)
        readout:SetScript("OnEditFocusGained", function(self)
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row, self)
            end
        end)
        readout:SetScript("OnEnterPressed", function(self)
            Push(self:GetText(), false)
            self:ClearFocus()
        end)
        readout:SetScript("OnEditFocusLost", function(self)
            local n = tonumber(self:GetText())
            if not n then
                row:Refresh()
                return
            end
            Push(n, false)
        end)
        readout:SetScript("OnEscapePressed", function(self)
            self:ClearFocus()
            row:Refresh()
        end)
        function row:Refresh()
            local value = Snap(get and get() or minimum, stride, minimum, maximum)
            slider.silent = true
            if control and control.SetValue then
                pcall(control.SetValue, control, value)
            end
            slider:SetValue(value)
            slider.silent = false
            readout:SetText(Format(value))
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if slider.SetEnabled then
                pcall(slider.SetEnabled, slider, not dis)
            end
            if slider.EnableMouse then
                slider:EnableMouse(not dis)
            end
            if backBtn and backBtn.SetEnabled then
                pcall(backBtn.SetEnabled, backBtn, not dis)
            end
            if forwardBtn and forwardBtn.SetEnabled then
                pcall(forwardBtn.SetEnabled, forwardBtn, not dis)
            end
            if readout.EnableMouse then
                readout:EnableMouse(not dis)
            end
            if dis and readout:HasFocus() then
                readout:ClearFocus()
            end
        end
        row:Refresh()
        Tip(slider, label, tip)
        Tip(row, label, tip)
        return Track(row, math.max(isHalf and 24 or 28, rowHeight), (label or "") .. " " .. (tip or ""))
    end

    function api:AddButton(label, onClick, opts)
        local row = CreateFrame("Frame", nil, self.parent)
        local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        local height = label == "Prune / Reset Character Gold Data" and 24 or 22
        button:SetSize(label == "Prune / Reset Character Gold Data" and 245 or 180, height)
        button:SetPoint("RIGHT", row, "RIGHT", -16, 0)
        button:SetText(label or "")
        if _G.XiusCore and type(_G.XiusCore.ApplyButtonStyle) == "function" then
            local btnVar = (label == "Prune / Reset Character Gold Data") and "danger" or "default"
            _G.XiusCore:ApplyButtonStyle(button, btnVar)
        end
        if button.GetTextWidth then
            local textW = Lib:SafeNum(button:GetTextWidth(), 0) or 0
            local minW = label == "Prune / Reset Character Gold Data" and 245 or 180
            button:SetWidth(math.max(minW, math.ceil(textW + 28)))
        end
        if label == "Prune / Reset Character Gold Data" then
            local function PaintBtn()
                local font = button.GetFontString and button:GetFontString()
                if not font and button.Text then
                    font = button.Text
                end
                if font and font.SetTextColor then
                    font:SetTextColor(CRIMSON[1], CRIMSON[2], CRIMSON[3])
                end
                if font and font.SetWidth then
                    font:SetWidth(231)
                    font:SetWordWrap(false)
                end
            end
            PaintBtn()
            if button.HookScript then
                button:HookScript("OnShow", PaintBtn)
            end
        end
        function row:Refresh()
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if button.SetEnabled then
                button:SetEnabled(not dis)
            end
        end
        button:SetScript("OnClick", function(...)
            if EvalDisabled(opts) then
                return
            end
            if onClick then
                onClick(...)
            end
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row)
            end
        end)
        row:Refresh()
        return Track(row, 26, label)
    end

    function api:AddButtonRow(label, buttonText, onClick, tip, opts)
        local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
        local row = CreateFrame("Frame", nil, self.parent)
        local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        button:SetSize(140, 22)
        button:SetText(buttonText or label or "Open")
        local textW = button.GetTextWidth and (button:GetTextWidth() or 0) or 0
        local btnW = math.max(120, math.ceil(textW + 28))
        local rowHeight = StyleCaption(row, label, tip, btnW, inlineDesc)
        RowDivider(row)
        AnchorRight(button, row, btnW, 22)
        function row:Refresh()
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if button.SetEnabled then
                button:SetEnabled(not dis)
            end
        end
        button:SetScript("OnClick", function(...)
            if EvalDisabled(opts) then
                return
            end
            if onClick then
                onClick(...)
            end
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row)
            end
        end)
        row:Refresh()
        Tip(button, label, tip)
        Tip(row, label, tip)
        return Track(row, rowHeight, (label or "") .. " " .. (buttonText or "") .. " " .. (tip or ""))
    end

    function api:AddButtonGroup(buttons, align)
        local list = buttons
        local rowAlign = align
        if type(buttons) == "table" and type(buttons.buttons) == "table" then
            list = buttons.buttons
            if not rowAlign then
                rowAlign = buttons.align
            end
        end
        list = list or {}
        rowAlign = rowAlign == "CENTER" and "CENTER" or "RIGHT"
        local gap = 8
        local groupHeight = 22
        local groupWidth
        if type(buttons) == "table" then
            gap = tonumber(buttons.spacing) or tonumber(buttons.gap) or gap
            groupHeight = tonumber(buttons.height) or groupHeight
            groupWidth = tonumber(buttons.width)
        end
        if gap < 0 then
            gap = 0
        end
        local groupOpts = type(buttons) == "table" and buttons or nil
        local row = CreateFrame("Frame", nil, self.parent)
        RowDivider(row)
        local search = {}
        local built = {}
        for i = 1, #list do
            local spec = list[i]
            local text = "Button"
            local click
            local width = groupWidth or 100
            local height = groupHeight
            if type(spec) == "table" then
                text = spec.text or spec.label or spec[1] or text
                click = spec.onClick or spec.func or spec[2]
                width = tonumber(spec.width) or width
                height = tonumber(spec.height) or height
            elseif type(spec) == "string" then
                text = spec
            end
            local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            button:SetSize(width, height)
            button:SetText(text)
            button:SetScript("OnClick", function(...)
                if EvalDisabled(groupOpts) then
                    return
                end
                if click then
                    click(...)
                end
                if (Lib.query or "") ~= "" and row.subTab then
                    Lib:ActivateSearchResultRow(row)
                end
            end)
            built[#built + 1] = button
            search[#search + 1] = text
        end
        function row:Refresh()
            local dis = EvalDisabled(groupOpts)
            row:SetAlpha(dis and 0.45 or 1)
            for i = 1, #built do
                if built[i].SetEnabled then
                    built[i]:SetEnabled(not dis)
                end
            end
        end
        row:Refresh()
        if rowAlign == "CENTER" then
            local total = 0
            for i = 1, #built do
                total = total + (Lib:SafeNum(built[i]:GetWidth(), 0) or 0)
            end
            if #built > 1 then
                total = total + ((#built - 1) * gap)
            end
            local holder = CreateFrame("Frame", nil, row)
            holder:SetSize(math.max(groupHeight, total), groupHeight)
            holder:SetPoint("CENTER", row, "CENTER", 0, 0)
            for i = 1, #built do
                if i == 1 then
                    built[i]:SetPoint("LEFT", holder, "LEFT", 0, 0)
                else
                    built[i]:SetPoint("LEFT", built[i - 1], "RIGHT", gap, 0)
                end
            end
        else
            local previous
            for i = #built, 1, -1 do
                if previous then
                    built[i]:SetPoint("RIGHT", previous, "LEFT", -gap, 0)
                else
                    built[i]:SetPoint("RIGHT", row, "RIGHT", -16, 0)
                end
                previous = built[i]
            end
        end
        return Track(row, math.max(26, groupHeight + 4), table.concat(search, " "))
    end

    function api:AddRow(spec)
        if type(spec) ~= "table" then
            return nil
        end
        if spec.type == "buttonGroup" or spec.buttons then
            return self:AddButtonGroup(spec)
        end
        return nil
    end

    function api:Header(text)
        return self:AddSection(text)
    end
    function api:Note(text)
        return self:AddNote(text)
    end
    function api:Checkbox(label, get, set, tip, opts)
        return self:AddCheckbox(label, get, set, tip, opts)
    end
    function api:Dropdown(label, items, get, set, tip, opts)
        return self:AddDropdown(label, items, get, set, tip, opts)
    end
    function api:Slider(label, minV, maxV, step, get, set, tip, opts)
        return self:AddSlider(label, minV, maxV, step, get, set, tip, opts)
    end
    function api:Button(label, onClick)
        return self:AddButton(label, onClick)
    end
    function api:ButtonGroup(buttons)
        return self:AddButtonGroup(buttons)
    end
    function api:Row(spec)
        return self:AddRow(spec)
    end
    function api:AddEditBox(label, get, set, tip, opts)
        local isHalf = (type(opts) == "table" and opts.width == "half") and true or false
        local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
        local boxW = isHalf and 112 or 180
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        local rowHeight = StyleCaption(row, label, tip, boxW, inlineDesc)
        RowDivider(row, isHalf)
        local box
        local ok = pcall(function()
            box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        end)
        if not ok or not box then
            box = CreateFrame("EditBox", nil, row)
        end
        box:SetSize(boxW, 20)
        box:SetPoint("RIGHT", row, "RIGHT", isHalf and -4 or -16, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(80)
        if GameFontHighlightSmall then
            box:SetFontObject(GameFontHighlightSmall)
        end
        box:SetJustifyH("LEFT")
        pcall(box.SetTextInsets, box, 2, 2, 0, 0)
        box:SetText(get and get() or "")
        box:SetScript("OnEditFocusGained", function(self)
            if (Lib.query or "") ~= "" and row.subTab then
                Lib:ActivateSearchResultRow(row, self)
            end
        end)
        box:SetScript("OnEnterPressed", function(self)
            if set then
                set(self:GetText() or "")
            end
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", function(self)
            if set then
                set(self:GetText() or "")
            end
        end)
        box:SetScript("OnEscapePressed", function(self)
            self:SetText(get and get() or "")
            self:ClearFocus()
        end)
        function row:Refresh()
            if not box:HasFocus() then
                box:SetText(get and get() or "")
            end
            local dis = EvalDisabled(opts)
            row:SetAlpha(dis and 0.45 or 1)
            if box.SetEnabled then
                pcall(box.SetEnabled, box, not dis)
            end
            if box.EnableMouse then
                box:EnableMouse(not dis)
            end
            if dis and box:HasFocus() then
                box:ClearFocus()
            end
        end
        row:Refresh()
        Tip(box, label, tip)
        Tip(row, label, tip)
        return Track(row, rowHeight, (label or "") .. " " .. (tip or ""))
    end
    function api:EditBox(label, get, set, tip, opts)
        return self:AddEditBox(label, get, set, tip, opts)
    end
    function api:AddColorPicker(label, get, set, tip, opts)
        local isHalf = not (type(opts) == "table" and opts.width == "full")
        local inlineDesc = type(opts) == "table" and opts.inlineDesc == true
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        local rowHeight = StyleCaption(row, label, tip, 26, inlineDesc)
        RowDivider(row, isHalf)
        local swatch = CreateFrame("Button", nil, row, BackdropTemplateMixin and "BackdropTemplate" or nil)
        AnchorRight(swatch, row, 20, 20, isHalf and 4 or 16)
        Lib:GuardBackdrop(swatch)
        local swatchBg
        if Lib:HasReadableSize(swatch) and swatch.SetBackdrop then
            swatch:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            swatch:SetBackdropBorderColor(0.45, 0.35, 0.16, 0.9)
        else
            swatchBg = swatch:CreateTexture(nil, "BACKGROUND")
            swatchBg:SetAllPoints()
        end
        local function PaintSwatch(r, g, b)
            if not swatchBg and swatch.SetBackdropColor then
                swatch:SetBackdropColor(r, g, b, 1)
            elseif swatchBg then
                Paint(swatchBg, r, g, b, 1)
            end
        end
        function row:Refresh()
            local r, g, b = 0.9, 0.66, 0.24
            if get then
                local gr, gg, gb = get()
                if type(gr) == "number" and type(gg) == "number" and type(gb) == "number" then
                    r, g, b = gr, gg, gb
                end
            end
            PaintSwatch(r, g, b)
        end
        swatch:SetScript("OnClick", function()
            if not ColorPickerFrame then
                return
            end
            local r, g, b = 0.9, 0.66, 0.24
            if get then
                local gr, gg, gb = get()
                if type(gr) == "number" and type(gg) == "number" and type(gb) == "number" then
                    r, g, b = gr, gg, gb
                end
            end
            local function ApplyColor(nr, ng, nb)
                PaintSwatch(nr, ng, nb)
                if set then
                    set(nr, ng, nb)
                end
            end
            if ColorPickerFrame.SetupColorPickerAndShow then
                ColorPickerFrame:SetupColorPickerAndShow({
                    r = r,
                    g = g,
                    b = b,
                    hasOpacity = false,
                    swatchFunc = function()
                        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                        ApplyColor(nr, ng, nb)
                    end,
                    cancelFunc = function(previous)
                        local pr, pg, pb = r, g, b
                        if type(previous) == "table" then
                            pr = previous.r or previous[1] or r
                            pg = previous.g or previous[2] or g
                            pb = previous.b or previous[3] or b
                        end
                        ApplyColor(pr, pg, pb)
                    end,
                })
                return
            end
            ColorPickerFrame.func = function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                ApplyColor(nr, ng, nb)
            end
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.opacityFunc = nil
            ColorPickerFrame.previousValues = { r, g, b }
            ColorPickerFrame.cancelFunc = function(previous)
                local pr, pg, pb = r, g, b
                if type(previous) == "table" then
                    pr = previous[1] or previous.r or r
                    pg = previous[2] or previous.g or g
                    pb = previous[3] or previous.b or b
                end
                ApplyColor(pr, pg, pb)
            end
            ColorPickerFrame:SetColorRGB(r, g, b)
            ColorPickerFrame:Hide()
            ColorPickerFrame:Show()
        end)
        row:Refresh()
        Tip(swatch, label, tip)
        Tip(row, label, tip)
        return Track(row, rowHeight, (label or "") .. " " .. (tip or ""))
    end
    function api:ColorPicker(label, get, set, tip, opts)
        return self:AddColorPicker(label, get, set, tip, opts)
    end
    function api:AddCompactPair(leftText, rightText, opts)
        local isHalf = not (type(opts) == "table" and opts.width == "full")
        local row = CreateFrame("Frame", nil, self.parent)
        row.gridHalf = isHalf
        row.compactRow = true
        local h = (type(opts) == "table" and type(opts.height) == "number") and opts.height or 16
        if type(opts) == "table" and opts.alt then
            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            Paint(bg, 0.14, 0.13, 0.11, 0.26)
        end
        local rightFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local rFont, _, rFlags = rightFS:GetFont()
        if rFont then
            rightFS:SetFont(rFont, 11, rFlags or "")
        end
        rightFS:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        rightFS:SetJustifyH("RIGHT")
        rightFS:SetWordWrap(false)
        rightFS:SetTextColor(0.95, 0.92, 0.82)
        rightFS:SetText(rightText or "")
        row.rightFS = rightFS

        local leftFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local lFont, _, lFlags = leftFS:GetFont()
        if lFont then
            leftFS:SetFont(lFont, 11, lFlags or "")
        end
        leftFS:SetPoint("LEFT", row, "LEFT", 4, 0)
        leftFS:SetPoint("RIGHT", rightFS, "LEFT", -6, 0)
        leftFS:SetJustifyH("LEFT")
        leftFS:SetWordWrap(false)
        if leftFS.SetMaxLines then
            pcall(leftFS.SetMaxLines, leftFS, 1)
        end
        leftFS:SetTextColor(LABEL_R, LABEL_G, LABEL_B)
        leftFS:SetText(leftText or "")
        row.caption = leftFS
        if type(opts) == "table" and opts.tip and opts.tip ~= "" then
            Tip(row, leftText, opts.tip)
        end
        return Track(row, h, (leftText or "") .. " " .. (rightText or ""))
    end

    function api:AddCompactTable(columns, rowsData, opts)
        local lineH = (type(opts) == "table" and type(opts.lineHeight) == "number") and opts.lineHeight or 15
        local lineGap = (type(opts) == "table" and type(opts.lineGap) == "number") and opts.lineGap or 2
        local stepH = lineH + lineGap
        local count = type(rowsData) == "table" and #rowsData or 0
        local row = CreateFrame("Frame", nil, self.parent)
        row.compactRow = true
        local cells = {}
        local searchParts = {}
        for r = 1, count do
            local rdata = rowsData[r]
            local yOff = -((r - 1) * stepH)
            if r % 2 == 0 then
                local bg = row:CreateTexture(nil, "BACKGROUND")
                bg:SetPoint("TOPLEFT", row, "TOPLEFT", 14, yOff)
                bg:SetPoint("TOPRIGHT", row, "TOPRIGHT", -14, yOff)
                bg:SetHeight(lineH)
                Paint(bg, 0.14, 0.13, 0.11, 0.24)
            end
            local rowCells = {}
            for c = 1, #columns do
                local colSpec = columns[c]
                local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                local fName, _, fFlags = fs:GetFont()
                if fName then
                    fs:SetFont(fName, 11, fFlags or "")
                end
                fs:SetJustifyH(colSpec.align or "LEFT")
                fs:SetWordWrap(false)
                if fs.SetMaxLines then
                    pcall(fs.SetMaxLines, fs, 1)
                end
                if colSpec.color then
                    fs:SetTextColor(colSpec.color[1], colSpec.color[2], colSpec.color[3])
                else
                    fs:SetTextColor(LABEL_R, LABEL_G, LABEL_B)
                end
                local val = (type(rdata) == "table" and rdata[c]) or ""
                fs:SetText(val)
                if val ~= "" then
                    searchParts[#searchParts + 1] = val
                end
                rowCells[c] = fs
            end
            cells[r] = rowCells
        end
        local totalH = math.max(lineH, count * stepH)
        row.rowHeight = totalH
        local function Reflow(self, explicitW)
            local hostW = type(explicitW) == "number" and explicitW or (type(self) == "number" and self or nil)
            if type(hostW) ~= "number" or hostW < 200 then
                hostW = Lib:SafeNum(parent:GetWidth(), 560) or 560
            end
            local innerW = math.max(240, hostW - 28)
            for r = 1, #cells do
                local yOff = -((r - 1) * stepH)
                local rowCells = cells[r]
                for c = 1, #columns do
                    local colSpec = columns[c]
                    local fs = rowCells[c]
                    local x0 = math.floor(innerW * (colSpec.x0 or 0))
                    local x1 = math.floor(innerW * (colSpec.x1 or 1))
                    local w = math.max(24, x1 - x0 - 4)
                    fs:ClearAllPoints()
                    fs:SetPoint("TOPLEFT", row, "TOPLEFT", 14 + x0, yOff)
                    fs:SetWidth(w)
                    fs:SetHeight(lineH)
                end
            end
            row.rowHeight = totalH
            row:SetHeight(totalH)
        end
        row.Reflow = Reflow
        Reflow(row)
        return Track(row, totalH, table.concat(searchParts, " "))
    end

    function api:Gap(px)
        local row = CreateFrame("Frame", nil, self.parent)
        return Track(row, px or 8, "")
    end
    return api
end

function Lib:ActivateSearchResultRow(row, focusBox)
    if not row or not row.subTab then
        return false
    end
    local spec = self.page and self.modules and self.modules[self.page]
    if not spec then
        return false
    end
    local targetTab = row.subTab
    local changed = (spec.activeSubTab ~= targetTab)
    spec.activeSubTab = targetTab
    if changed and type(spec.onSubTabChanged) == "function" then
        pcall(spec.onSubTabChanged, targetTab)
    end
    self.query = ""
    if self.search then
        self._clearingSearch = true
        self.search:SetText("")
        self._clearingSearch = false
        if not focusBox and self.search.ClearFocus then
            self.search:ClearFocus()
        end
    end
    self:UpdateSubTabs(spec, true)
    self:ApplySearch()
    if self.scroll and row:IsShown() and row.placedY then
        local scrollH = Lib:SafeNum(self.scroll:GetHeight(), 400) or 400
        local targetScroll = max(0, abs(row.placedY) - floor(scrollH * 0.25))
        self.scroll:SetVerticalScroll(targetScroll)
    end
    if focusBox and focusBox.SetFocus then
        focusBox:SetFocus()
    end
    return true
end

local matchedRow = {}
local matchedSection = {}
local matchedSubTab = {}
local matchedSubTabNoSection = {}
local wipe = wipe or function(target)
    for k in pairs(target) do
        target[k] = nil
    end
end

-- Global search aliases & static keywords for custom non-widget pages (Usage, Profiles, About)
Lib.SEARCH_KEYWORDS = {
    General = "general minimap reset window account gold mover grid snap alignment debug lua error taint bug",
    Profiles = "profiles global per-character switch active profile",
    About = "about author version twitch github xius core",
    Usage = "addon usage performance memory kb kb/s delta cpu ms collect garbage gc sort diagnostic profiler",
    ItsDead = "its dead it's dead lethal dot finisher execute plates nameplates plater health cast threat quest elite stacking",
    Frames = "frames unit raid party tank pet click cast heal hot buff debuff dispel aggro range test preset",
    XPRep = "xp rep experience rested reputation gold gph farm kill streak banner sound pvp tracker buff buffs reminders missing raid class self pet consumable weapon poison oil flask food click glow campfire spell upgrade spell ranks downrank action bar rank",
    QoL = "quality of life qol loot vendor repair pvp afk quest chat summon minimap buttons collector tray",
    Threat = "threat meter aggro tank warning avoid hazard alert ground effect aoe cleave fire void sound flash warning tier",
    Marks = "marks bar raid target world marker",
    Graphics = "max graphics view distance lighting preset fps",
    GearSet = "gear set equipment trinket queue flyout",
    Maps = "map world continent dungeon raid route flight portal clouds town",
    Commerce = "commerce one bank onebank bags sort offline auction house undercut post buy cancel scan guild professions recipes crafter sync search tradeskill roster",
    Guide = "guide leveling solo group completionist navigation arrow route gps waypoints patrol pins",
    Loot = "loot roll softres reserve priority plus one trade timer raid leader master looter auto roll roster",
    Tooltip = "tooltip gear rating ilvl talents guild rank border bars health power cursor",
    LFG = "lfg group finder browse whispers invite distance dungeon players groups listing chat messenger channels history drafts",
    ClassQoL = "class qol druid mana bar form cat bear boomkin five second rule fsr shapeshift hunter mage paladin priest rogue shaman warlock warrior",
}

function Lib:EnsurePageBuilt(pageId)
    if not pageId or pageId == "Usage" or pageId == "Profiles" or pageId == "About" then
        return nil
    end
    if not self.child then
        return nil
    end
    self.pageCache = self.pageCache or {}
    if self.pageCache[pageId] then
        return self.pageCache[pageId]
    end
    if not self:IsModuleActive(pageId) then
        return nil
    end
    local spec = self.modules and self.modules[pageId]
    if not spec then
        return nil
    end
    if type(spec.subTabs) == "table" and #spec.subTabs > 0 then
        NormalizeSubTabs(spec)
    end
    local hasSubTabs = type(spec.subTabs) == "table" and #spec.subTabs > 0
    if not (hasSubTabs or type(spec.buildContent) == "function") then
        return nil
    end
    local prevBuilding = self._building
    local prevSubTab = spec.activeSubTab
    self._building = true
    local host = CreateFrame("Frame", nil, self.child)
    host:SetPoint("TOPLEFT", self.child, "TOPLEFT", 0, 0)
    host:SetPoint("TOPRIGHT", self.child, "TOPRIGHT", 0, 0)
    host:SetHeight(400)
    host:Hide()
    local api = WidgetAPI(host)
    local entry = self:CatalogEntry(pageId)
    api.pageTitle = (spec.menuTitle or spec.title) or (entry and (entry.menuTitle or entry.title)) or pageId
    if hasSubTabs then
        local list = spec.subTabs
        for i = 1, #list do
            local tab = list[i]
            local tabTitle = tab.text or tab.label or tab.id
            spec.activeSubTab = tab.id
            api:BeginSubTabPass(tab.id, tabTitle)
            local startRow = #api.rows + 1
            local builder = tab.build or tab.buildContent or spec.buildContent
            if type(builder) == "function" then
                pcall(builder, host, api, spec, tab.id)
            end
            for r = startRow, #api.rows do
                local row = api.rows[r]
                if row and not row.subTab then
                    row.subTab = tab.id
                    row.subTabTitle = tabTitle
                    if not row.isSection and tabTitle and tabTitle ~= "" then
                        local existingSearch = row.searchText or ""
                        local lowerTitle = lower(tabTitle)
                        if not find(existingSearch, lowerTitle, 1, true) then
                            row.searchText = existingSearch ~= "" and (existingSearch .. " " .. lowerTitle) or lowerTitle
                        end
                    end
                end
            end
            if api.explicitSubTabs then
                break
            end
        end
        spec.activeSubTab = prevSubTab or list[1].id
    else
        pcall(spec.buildContent, host, api, spec)
        if #api.discoveredSubTabs > 0 and (not spec.subTabs or #spec.subTabs == 0) then
            spec.subTabs = api.discoveredSubTabs
            NormalizeSubTabs(spec)
        end
    end
    host.rows = api.rows
    self.pageCache[pageId] = host
    self._building = prevBuilding
    return host
end

function Lib:CountPageMatches(pageId, query)
    if not query or query == "" then
        return 0, false
    end
    local entry = self:CatalogEntry(pageId)
    local spec = self.modules and self.modules[pageId]
    local meta = lower(concat({
        pageId or "",
        (spec and (spec.menuTitle or spec.title)) or "",
        (entry and (entry.menuTitle or entry.title)) or "",
        (entry and entry.description) or "",
        (self.SEARCH_KEYWORDS and self.SEARCH_KEYWORDS[pageId]) or "",
    }, " "))
    local titleMatch = find(meta, query, 1, true) ~= nil
    local rowHits = 0
    local host = (self.pageCache and self.pageCache[pageId]) or self:EnsurePageBuilt(pageId)
    local rows = host and host.rows
    if rows then
        for i = 1, #rows do
            local row = rows[i]
            if row and not row.isSection and not row.isSubTabHeader then
                local hay = row.searchText or ""
                if hay ~= "" and find(hay, query, 1, true) then
                    rowHits = rowHits + 1
                end
            end
        end
    end
    return rowHits, titleMatch
end

function Lib:FilterSidebar(query)
    local groups = self.sideGroups
    local content = self.navChild or self.sideContent
    if not groups or not content then
        return nil
    end
    self.searchHits = self.searchHits or {}
    wipe(self.searchHits)
    local firstActiveMatch, firstAnyMatch
    local y = 0
    local shownGroups = 0
    for g = 1, #groups do
        local grp = groups[g]
        local items = grp.items or {}
        local matchedItems = 0
        for i = 1, #items do
            local tab = items[i]
            local id = tab.itemId
            if query == "" then
                tab._searchMatch = false
                tab._searchCount = 0
                matchedItems = matchedItems + 1
            else
                local rowHits, titleMatch = self:CountPageMatches(id, query)
                local hit = (rowHits > 0) or titleMatch
                tab._searchMatch = hit
                tab._searchCount = rowHits
                if hit then
                    self.searchHits[id] = rowHits > 0 and rowHits or true
                    matchedItems = matchedItems + 1
                    if not firstAnyMatch then
                        firstAnyMatch = id
                    end
                    if not firstActiveMatch and self:IsModuleActive(id) then
                        firstActiveMatch = id
                    end
                end
            end
        end
        if matchedItems > 0 then
            shownGroups = shownGroups + 1
            if shownGroups > 1 then
                y = y - 16
            end
            if grp.head then
                grp.head:ClearAllPoints()
                grp.head:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y)
                grp.head:Show()
            end
            y = y - 16
            for i = 1, #items do
                local tab = items[i]
                if query == "" or tab._searchMatch then
                    tab:ClearAllPoints()
                    tab:SetPoint("TOPLEFT", content, "TOPLEFT", 26, y)
                    tab:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y)
                    if tab.label then
                        local base = tab.baseLabel or tab.itemId or ""
                        if query ~= "" and (tab._searchCount or 0) > 0 then
                            tab.label:SetText(format("%s |cffFFD100(%d)|r", base, tab._searchCount))
                        else
                            tab.label:SetText(base)
                        end
                    end
                    tab:Show()
                    y = y - 22
                else
                    tab:Hide()
                end
            end
        else
            if grp.head then
                grp.head:Hide()
            end
            for i = 1, #items do
                items[i]:Hide()
            end
        end
    end
    local listHeight = max(1, 12 - y)
    content:SetHeight(listHeight)
    self:UpdateSidebar()
    self:SyncSidebar()
    return firstActiveMatch or firstAnyMatch
end

function Lib:ApplySearch()
    local query = Trim(lower(self.query or ""))
    local firstSidebarMatch
    if not self._building and self.sideGroups then
        firstSidebarMatch = self:FilterSidebar(query)
        if query ~= "" and not self._autoSwitchingSearch and firstSidebarMatch then
            local curHit = self.searchHits and self.searchHits[self.page]
            if not curHit and firstSidebarMatch ~= self.page then
                self._autoSwitchingSearch = true
                self:ShowPage(firstSidebarMatch)
                self._autoSwitchingSearch = false
                return
            end
        end
    end
    local rows = self.rows
    local parent = self.activeHost or self.child
    if not rows or not parent then
        return
    end
    local spec = self.page and self.modules and self.modules[self.page]
    local hasSubTabs = spec and type(spec.subTabs) == "table" and #spec.subTabs > 0
    local activeSubTab = hasSubTabs and (spec.activeSubTab or spec.subTabs[1].id) or nil

    wipe(matchedRow)
    wipe(matchedSection)
    wipe(matchedSubTab)
    wipe(matchedSubTabNoSection)
    local anyRowMatch = false
    if query ~= "" then
        for i = 1, #rows do
            local row = rows[i]
            if not row.isSection then
                local hay = row.searchText or ""
                if hay ~= "" and find(hay, query, 1, true) then
                    matchedRow[row] = true
                    anyRowMatch = true
                    if row.subTab then
                        matchedSubTab[row.subTab] = true
                    end
                    if row.sectionRow then
                        matchedSection[row.sectionRow] = true
                    elseif row.subTab then
                        matchedSubTabNoSection[row.subTab] = true
                    end
                end
            end
        end
    end

    -- If the user searched the category name itself (e.g. "Threat") with zero row hits,
    -- keep the category's normal rows visible instead of blanking the panel.
    local showFullCategory = (query ~= "" and not anyRowMatch and self.searchHits and self.searchHits[self.page] ~= nil)

    if self.subTabButtons then
        for i = 1, #self.subTabButtons do
            local btn = self.subTabButtons[i]
            if btn and btn:IsShown() then
                btn.searchHit = (query ~= "" and btn.tabId and matchedSubTab[btn.tabId]) and true or false
                if btn.UpdateVisual then
                    btn:UpdateVisual()
                end
            end
        end
    end

    if parent.subTabFrames then
        for tabId, container in pairs(parent.subTabFrames) do
            if container and container.SetShown then
                if query == "" or showFullCategory then
                    container:SetShown(tabId == activeSubTab)
                else
                    container:SetShown(matchedSubTab[tabId] and true or false)
                end
            end
        end
    end

    local PAD_X = self:IsClassicTheme() and 20 or 16
    local COL_GUTTER = 16
    local ROW_GAP = 4
    local parentW = Lib:SafeNum(parent:GetWidth(), nil)
    if not parentW or parentW < 200 then
        parentW = Lib:SafeNum(self.child and self.child:GetWidth(), nil) or 560
    end
    local availW = max(320, parentW - (PAD_X * 2))
    local colW = floor((availW - COL_GUTTER) / 2)

    local y = 0
    local col = 0
    local pendingRowH = 0
    local pendingRowGap = ROW_GAP
    local firstMatchY

    local function FlushHalfRow()
        if col > 0 then
            y = y - pendingRowH - pendingRowGap
            col = 0
            pendingRowH = 0
            pendingRowGap = ROW_GAP
        end
    end

    for i = 1, #rows do
        local row = rows[i]
        local show = false
        local isHit = matchedRow[row] and true or false
        if query == "" or showFullCategory then
            if not row.isSubTabHeader then
                show = (not activeSubTab) or (not row.subTab) or (row.subTab == activeSubTab)
            end
            if row.sectionFS and row.rawSectionText then
                row.sectionFS:SetText(row.rawSectionText)
            end
            if row.searchHover then
                row.searchHover:Hide()
            end
        else
            if row.isSubTabHeader then
                show = matchedSubTabNoSection[row.subTab] and true or false
            elseif row.isSection then
                show = matchedSection[row] and true or false
                if show and row.sectionFS and row.rawSectionText then
                    if hasSubTabs and row.subTabTitle and row.subTabTitle ~= "" and lower(row.subTabTitle) ~= lower(row.sectionTitle or "") then
                        row.sectionFS:SetText(upper(row.subTabTitle) .. "  ·  " .. row.rawSectionText)
                    else
                        row.sectionFS:SetText(row.rawSectionText)
                    end
                end
            else
                show = isHit
            end
        end

        -- Highlight matching option labels in gold (#FFD100) with a subtle gold left bar
        if row.caption and row.caption.SetTextColor then
            if query ~= "" and isHit then
                row.caption:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            else
                row.caption:SetTextColor(0.92, 0.92, 0.94)
            end
        end
        if not row.isSection and not row.isSubTabHeader then
            if query ~= "" and isHit then
                if not row.searchAccent then
                    local bar = row:CreateTexture(nil, "ARTWORK")
                    local barX = row.gridHalf and 0 or 8
                    bar:SetWidth(2)
                    bar:SetPoint("TOPLEFT", row, "TOPLEFT", barX, -3)
                    bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", barX, 3)
                    if bar.SetColorTexture then
                        bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.95)
                    else
                        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
                        bar:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.95)
                    end
                    row.searchAccent = bar
                end
                row.searchAccent:Show()
            elseif row.searchAccent then
                row.searchAccent:Hide()
            end
        end

        if show then
            local rowParent = (row.GetParent and row:GetParent()) or parent
            row:Show()
            if row.gridHalf then
                local xOff = (col == 0) and PAD_X or (PAD_X + colW + COL_GUTTER)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", rowParent, "TOPLEFT", xOff, y)
                row:SetWidth(colW)
                if row.Reflow then
                    row:Reflow(colW)
                end
                row.placedY = y
                if query ~= "" and isHit and not firstMatchY then
                    firstMatchY = y
                end
                pendingRowH = max(pendingRowH, type(row.rowHeight) == "number" and row.rowHeight or 24)
                if row.compactRow then
                    pendingRowGap = min(pendingRowGap, 2)
                end
                if col == 0 then
                    col = 1
                else
                    y = y - pendingRowH - pendingRowGap
                    col = 0
                    pendingRowH = 0
                    pendingRowGap = ROW_GAP
                end
            else
                FlushHalfRow()
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", rowParent, "TOPLEFT", 0, y)
                row:SetPoint("RIGHT", rowParent, "RIGHT", 0, 0)
                if row.Reflow then
                    row:Reflow(parentW)
                end
                row.placedY = y
                if query ~= "" and isHit and not firstMatchY then
                    firstMatchY = y
                end
                local rowH = type(row.rowHeight) == "number" and row.rowHeight or 26
                local gapAfter = row.isSection and 2 or (row.compactRow and 2 or ROW_GAP)
                y = y - rowH - gapAfter
            end
        else
            row.placedY = nil
            row:ClearAllPoints()
            row:Hide()
        end
    end
    FlushHalfRow()
    local height = max(400, abs(y) + 32)
    parent:SetHeight(height)
    if self.child and self.child ~= parent then
        self.child:SetHeight(height)
    end
    if self.scroll and self.scroll.SetVerticalScroll and query ~= "" and firstMatchY then
        self.scroll:SetVerticalScroll(max(0, abs(firstMatchY) - 16))
    end
end

local function PaintCrimson(button)
    local font = button.GetFontString and button:GetFontString()
    if not font and button.Text then
        font = button.Text
    end
    if font and font.SetTextColor then
        font:SetTextColor(CRIMSON[1], CRIMSON[2], CRIMSON[3])
    end
end

function Lib:BuildMissingCard(parent, entry)
    local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:SetSize(560, 300)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -8)
    card:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    card:SetHeight(300)
    self:GuardBackdrop(card)
    if self:HasReadableSize(card) and card.SetBackdrop then
        card:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end

    local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 28, -28)
    title:SetPoint("RIGHT", card, "RIGHT", -24, 0)
    title:SetJustifyH("LEFT")
    local fullName = self:FullAddonName(entry, nil, entry.menuTitle or entry.title or entry.id)
    local accentR, accentG, accentB = self:PlaceholderAccent()
    title:SetText(fullName)
    title:SetTextColor(accentR, accentG, accentB)

    local badge = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    badge:SetPoint("RIGHT", card, "RIGHT", -24, 0)
    badge:SetJustifyH("LEFT")
    badge:SetWordWrap(true)
    badge:SetText(self:AccentHex() .. fullName .. "|r is not installed or has not added a settings page yet.")
    badge:SetTextColor(MUTED[1], MUTED[2], MUTED[3])

    local desc = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", badge, "BOTTOMLEFT", 0, -14)
    desc:SetPoint("RIGHT", card, "RIGHT", -28, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(true)
    desc:SetText(entry.description or "")

    local url = entry.url or ""
    local box
    local boxOk = pcall(function()
        box = CreateFrame("EditBox", nil, card, "InputBoxTemplate")
    end)
    if not boxOk or not box then
        box = CreateFrame("EditBox", nil, card)
    end
    box:SetHeight(24)
    box:SetAutoFocus(false)
    box:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 6, -18)
    box:SetPoint("RIGHT", card, "RIGHT", -168, 0)
    if GameFontHighlightSmall then
        box:SetFontObject(GameFontHighlightSmall)
    end
    box:SetJustifyH("LEFT")
    pcall(box.SetTextInsets, box, 4, 4, 0, 0)
    box:SetText(url)
    local function KeepURL(self)
        if self._lock then
            return
        end
        if self:GetText() ~= url then
            self._lock = true
            self:SetText(url)
            self._lock = false
        end
    end
    local function SelectURL(self)
        self:HighlightText()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if self.HasFocus and self:HasFocus() then
                    self:HighlightText()
                end
            end)
        end
    end
    box:SetScript("OnEditFocusGained", SelectURL)
    box:SetScript("OnTextChanged", KeepURL)
    box:SetScript("OnChar", function(self)
        KeepURL(self)
    end)
    box:SetScript("OnMouseDown", function(self)
        self:SetFocus()
        SelectURL(self)
    end)
    box:SetScript("OnMouseUp", SelectURL)
    pcall(box.SetScript, box, "OnClick", SelectURL)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        SelectURL(self)
    end)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if box.SetFocus then
                box:SetFocus()
            end
            box:HighlightText()
        end)
    else
        box:SetFocus()
        box:HighlightText()
    end

    local button = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    button:SetSize(120, 24)
    button:SetPoint("LEFT", box, "RIGHT", 12, 0)
    button:SetText("Select URL")
    PaintCrimson(button)
    button:SetScript("OnClick", function()
        box:SetFocus()
        box:HighlightText()
        PaintCrimson(button)
    end)
    if button.HookScript then
        button:HookScript("OnShow", function()
            PaintCrimson(button)
        end)
    end

    local help = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    help:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -12)
    help:SetPoint("RIGHT", card, "RIGHT", -28, 0)
    help:SetJustifyH("LEFT")
    help:SetWordWrap(true)
    help:SetText("Press Ctrl+C to copy and paste into your browser or CurseForge app")
    parent:SetHeight(360)
end

-- Built-in Addon Performance & Memory Diagnostics fallback (live KB, KB/s delta, CPU ms, Collect Garbage, Sort by Memory/Name)
function Lib:BuildUsageDiagnostics(host)
    local st = { sortKey = "memory", prevKB = {}, rows = {}, pool = {} }
    local bar = CreateFrame("Frame", nil, host)
    bar:SetPoint("TOPLEFT", host, "TOPLEFT", 12, -4)
    bar:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12, -4)
    bar:SetHeight(52)

    local summary = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    summary:SetPoint("TOPLEFT", bar, "TOPLEFT", 2, -2)
    summary:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -2, -2)
    summary:SetJustifyH("LEFT")
    summary:SetWordWrap(false)

    local sortBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    sortBtn:SetSize(108, 22)
    sortBtn:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -24)
    sortBtn:SetText("Sort: Memory")

    local gcBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    gcBtn:SetSize(116, 22)
    gcBtn:SetPoint("LEFT", sortBtn, "RIGHT", 8, 0)
    gcBtn:SetText("Collect Garbage")

    local listBox = CreateFrame("Frame", nil, host, BackdropTemplateMixin and "BackdropTemplate" or nil)
    listBox:SetSize(560, 340)
    listBox:SetPoint("TOPLEFT", host, "TOPLEFT", 12, -62)
    listBox:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12, -62)
    listBox:SetHeight(340)
    self:GuardBackdrop(listBox)
    self:ApplyDarkBackdrop(listBox, true)

    local function fmtKB(kb)
        if kb >= 1000 then
            return format("%.0f KB", kb)
        end
        return format("%.1f KB", kb)
    end

    local function Refresh()
        if not host:IsVisible() then return end
        if UpdateAddOnMemoryUsage then pcall(UpdateAddOnMemoryUsage) end
        local scriptOn = C_CVar and C_CVar.GetCVar and (select(2, pcall(C_CVar.GetCVar, "scriptProfile")) == "1")
        if scriptOn and UpdateAddOnCPUUsage then pcall(UpdateAddOnCPUUsage) end
        local now = GetTime and GetTime() or 0
        local dt = (st.prevT and now > st.prevT) and (now - st.prevT) or nil
        st.prevT = now
        local list = st.rows
        local count, totalKB, xiusKB = 0, 0, 0
        local n = (C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns()) or 0
        for i = 1, n do
            local okL, loaded = pcall(C_AddOns.IsAddOnLoaded, i)
            if okL and loaded then
                local name = C_AddOns.GetAddOnInfo(i)
                if type(name) == "string" and sub(lower(name), 1, 4) == "xius" then
                    local kb = self:SafeNum(GetAddOnMemoryUsage and GetAddOnMemoryUsage(i), 0) or 0
                    local last = st.prevKB[name]
                    local delta = (dt and last ~= nil) and ((kb - last) / dt) or 0
                    st.prevKB[name] = kb
                    local cpu = (scriptOn and GetAddOnCPUUsage) and (self:SafeNum(GetAddOnCPUUsage(i), 0) or 0) or nil
                    count = count + 1
                    local rec = list[count]
                    if not rec then rec = {} list[count] = rec end
                    rec.name, rec.sortName, rec.kb, rec.delta, rec.cpu = name, lower(name), kb, delta, cpu
                    xiusKB = xiusKB + kb
                end
            end
        end
        for i = count + 1, #list do list[i] = nil end
        table.sort(list, function(a, b)
            if st.sortKey == "name" then
                return a.sortName < b.sortName
            end
            if a.kb == b.kb then return a.sortName < b.sortName end
            return a.kb > b.kb
        end)
        summary:SetText(format("|cffFFD100Xius Suite|r  %s across %d modules  %s", fmtKB(xiusKB), count, scriptOn and "(CPU: scriptProfile)" or "(CPU: Off)"))
        for i = 1, count do
            local r = st.pool[i]
            if not r then
                r = CreateFrame("Frame", nil, listBox)
                r:SetHeight(20)
                r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                r.name:SetPoint("LEFT", r, "LEFT", 8, 0)
                r.name:SetWidth(180)
                r.name:SetJustifyH("LEFT")
                r.mem = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                r.mem:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
                r.mem:SetWidth(90)
                r.mem:SetJustifyH("RIGHT")
                r.delta = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                r.delta:SetPoint("LEFT", r.mem, "RIGHT", 8, 0)
                r.delta:SetWidth(90)
                r.delta:SetJustifyH("RIGHT")
                r.cpu = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                r.cpu:SetPoint("LEFT", r.delta, "RIGHT", 8, 0)
                r.cpu:SetWidth(80)
                r.cpu:SetJustifyH("RIGHT")
                st.pool[i] = r
            end
            local d = list[i]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", listBox, "TOPLEFT", 6, -8 - (i - 1) * 20)
            r:SetPoint("TOPRIGHT", listBox, "TOPRIGHT", -6, -8 - (i - 1) * 20)
            r.name:SetText(d.name)
            r.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            r.mem:SetText(fmtKB(d.kb))
            r.delta:SetText(format("%+.1f KB/s", d.delta))
            r.cpu:SetText(d.cpu and format("%.1f ms", d.cpu) or "Off")
            r:Show()
        end
        for i = count + 1, #st.pool do st.pool[i]:Hide() end
        listBox:SetHeight(max(120, count * 20 + 20))
        host:SetHeight(max(400, count * 20 + 96))
    end

    sortBtn:SetScript("OnClick", function()
        st.sortKey = (st.sortKey == "name") and "memory" or "name"
        sortBtn:SetText(st.sortKey == "name" and "Sort: Name" or "Sort: Memory")
        Refresh()
    end)
    gcBtn:SetScript("OnClick", function()
        if collectgarbage then pcall(collectgarbage, "collect") end
        st.prevT = nil
        Refresh()
    end)
    local Schedule
    local function OnPerfTick()
        st.timerPending = false
        if host:IsVisible() then
            Refresh()
            Schedule()
        end
    end
    Schedule = function()
        if st.timerPending or not host:IsVisible() or not (C_Timer and C_Timer.After) then return end
        st.timerPending = true
        C_Timer.After(1.5, OnPerfTick)
    end
    host:SetScript("OnShow", function()
        Refresh()
        Schedule()
    end)
    Refresh()
    Schedule()
end

local function AddonVersion(name)
    local text
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        local ok, value = pcall(C_AddOns.GetAddOnMetadata, name, "Version")
        if ok then
            text = value
        end
    end
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(text) then
        return nil
    end
    if type(text) ~= "string" or text == "" then
        return XiusUI and XiusUI.VERSION or nil
    end
    return text
end

local function SelectAllLater(box)
    box:HighlightText()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if box.HasFocus and box:HasFocus() then
                box:HighlightText()
            end
        end)
    end
end

local function MakeCard(parent, height)
    local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:SetSize(560, height)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -4)
    card:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    card:SetHeight(height)
    Lib:GuardBackdrop(card)
    if Lib:HasReadableSize(card) and card.SetBackdrop then
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        card:SetBackdropColor(0.05, 0.05, 0.06, 0.94)
        card:SetBackdropBorderColor(0.40, 0.32, 0.14, 0.75)
    end
    return card
end

function Lib:BuildProfilesCard(parent)
    local card = MakeCard(parent, 236)
    local mode = "global"
    if XiusUI and XiusUI.ProfileMode then
        local ok, value = pcall(XiusUI.ProfileMode, XiusUI)
        if ok and value == "character" then
            mode = "character"
        end
    elseif self.profileMode == "character" then
        mode = "character"
    end
    local profileName = "Default"
    if XiusUI and XiusUI.ActiveProfileName then
        local ok, name = pcall(XiusUI.ActiveProfileName, XiusUI)
        if ok and type(name) == "string" and name ~= "" and not (XiusUI.Hidden and XiusUI:Hidden(name)) then
            profileName = name
        end
    end

    local heading = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heading:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -18)
    heading:SetText("CURRENT MODE")
    heading:SetTextColor(0.95, 0.78, 0.28)
    local headFont, _, headFlags = heading:GetFont()
    if headFont then
        heading:SetFont(headFont, 11, headFlags or "")
    end
    heading:SetTextColor(0.95, 0.78, 0.28)

    local status = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    status:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -10)
    status:SetText(mode == "character" and "Per-Character" or "Global")
    status:SetTextColor(0.92, 0.92, 0.94)
    local font, _, flags = status:GetFont()
    if font then
        status:SetFont(font, 12, flags or "")
    end

    local active = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    active:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -4)
    active:SetText("Active profile: " .. profileName)
    active:SetTextColor(0.62, 0.64, 0.68)

    local note = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", active, "BOTTOMLEFT", 0, -10)
    note:SetPoint("RIGHT", card, "RIGHT", -20, 0)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)
    note:SetText("Global stores Quality of Life and General settings for every character. Per-Character keeps a separate copy for the character you are playing. The footer buttons switch the same mode.")
    note:SetTextColor(0.62, 0.64, 0.68)

    local function ModeButton(text, width, chosen)
        local button = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
        button:SetSize(width, 22)
        button:SetText(text)
        if chosen then
            local fontString = button.GetFontString and button:GetFontString()
            if fontString and fontString.SetTextColor then
                fontString:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            end
        end
        return button
    end

    local globalBtn = ModeButton("Use Global", 110, mode ~= "character")
    globalBtn:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -16)
    local charBtn = ModeButton("Use Per-Character", 140, mode == "character")
    charBtn:SetPoint("LEFT", globalBtn, "RIGHT", 8, 0)
    local resetBtn = ModeButton("Reset Window", 120, false)
    resetBtn:SetPoint("TOPLEFT", globalBtn, "BOTTOMLEFT", 0, -8)
    local reloadBtn = ModeButton("Reload UI", 100, false)
    reloadBtn:SetPoint("LEFT", resetBtn, "RIGHT", 8, 0)

    globalBtn:SetScript("OnClick", function()
        if XiusUI and XiusUI.SetProfileMode then
            XiusUI:SetProfileMode("global")
        else
            Lib.profileMode = "global"
            Lib:RefreshFooter()
        end
        Lib:ShowPage("Profiles")
    end)
    charBtn:SetScript("OnClick", function()
        if XiusUI and XiusUI.SetProfileMode then
            XiusUI:SetProfileMode("character")
        else
            Lib.profileMode = "character"
            Lib:RefreshFooter()
        end
        Lib:ShowPage("Profiles")
    end)
    resetBtn:SetScript("OnClick", function()
        if Lib.ResetWindow then
            Lib:ResetWindow()
        end
    end)
    reloadBtn:SetScript("OnClick", function()
        ReloadUI()
    end)
    parent:SetHeight(280)
end

function Lib:BuildAboutCard(parent)
    local card = MakeCard(parent, 292)
    local heading = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -18)
    heading:SetPoint("RIGHT", card, "RIGHT", -20, 0)
    heading:SetJustifyH("LEFT")
    heading:SetText("Xius Core — Modular AddOn Suite")
    heading:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    local headFont, _, headFlags = heading:GetFont()
    if headFont then
        heading:SetFont(headFont, 16, headFlags or "")
    end

    local version = AddonVersion("XiusCore")
    local byline = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    byline:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    byline:SetText("Author: Xius")
    byline:SetTextColor(0.92, 0.92, 0.94)
    local byFont, _, byFlags = byline:GetFont()
    if byFont then
        byline:SetFont(byFont, 12, byFlags or "")
    end
    if version then
        local ver = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        ver:SetPoint("LEFT", byline, "RIGHT", 10, 0)
        ver:SetText("Version " .. version)
        ver:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        if byFont then
            ver:SetFont(byFont, 12, byFlags or "")
        end
    end

    local stream = CreateFrame("Frame", nil, card, BackdropTemplateMixin and "BackdropTemplate" or nil)
    stream:SetSize(520, 216)
    stream:SetPoint("TOPLEFT", byline, "BOTTOMLEFT", 0, -16)
    stream:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    stream:SetHeight(216)
    Lib:GuardBackdrop(stream)
    if Lib:HasReadableSize(stream) and stream.SetBackdrop then
        stream:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        stream:SetBackdropColor(0.02, 0.02, 0.03, 0.95)
        stream:SetBackdropBorderColor(0.35, 0.28, 0.14, 0.65)
    end

    local streamTitle = stream:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    streamTitle:SetPoint("TOPLEFT", stream, "TOPLEFT", 14, -12)
    streamTitle:SetText("Watch Live & Follow Development")
    streamTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])

    local streamNote = stream:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    streamNote:SetPoint("TOPLEFT", streamTitle, "BOTTOMLEFT", 0, -6)
    streamNote:SetPoint("RIGHT", stream, "RIGHT", -14, 0)
    streamNote:SetJustifyH("LEFT")
    streamNote:SetWordWrap(true)
    streamNote:SetText("Catch live WoW raids, addon development, and source releases:")
    streamNote:SetTextColor(0.62, 0.64, 0.68)

    local function MakeUrlRow(anchor, offsetY, url, btnText)
        local box
        local boxOk = pcall(function()
            box = CreateFrame("EditBox", nil, stream, "InputBoxTemplate")
        end)
        if not boxOk or not box then
            box = CreateFrame("EditBox", nil, stream)
        end
        box:SetHeight(24)
        box:SetAutoFocus(false)
        box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == streamNote and 6 or 0, offsetY)
        box:SetPoint("RIGHT", stream, "RIGHT", -150, 0)
        if GameFontHighlightSmall then
            box:SetFontObject(GameFontHighlightSmall)
        end
        box:SetJustifyH("LEFT")
        pcall(box.SetTextInsets, box, 4, 4, 0, 0)
        box:SetText(url)
        box:SetScript("OnEditFocusGained", SelectAllLater)
        box:SetScript("OnTextChanged", function(self)
            if self._lock then
                return
            end
            if self:GetText() ~= url then
                self._lock = true
                self:SetText(url)
                self._lock = false
            end
        end)
        box:SetScript("OnMouseUp", SelectAllLater)
        box:SetScript("OnEscapePressed", function(self)
            self:ClearFocus()
        end)

        local button = CreateFrame("Button", nil, stream, "UIPanelButtonTemplate")
        button:SetSize(120, 22)
        button:SetPoint("LEFT", box, "RIGHT", 10, 0)
        button:SetText(btnText)
        PaintCrimson(button)
        button:SetScript("OnClick", function()
            box:SetFocus()
            SelectAllLater(box)
            PaintCrimson(button)
        end)
        return box
    end

    local twitchBox = MakeUrlRow(streamNote, -12, "https://www.twitch.tv/xiustv", "Select Twitch")
    local githubBox = MakeUrlRow(twitchBox, -10, "https://github.com/XiusTV", "Select GitHub")

    local help = stream:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    help:SetPoint("TOPLEFT", githubBox, "BOTTOMLEFT", -6, -10)
    help:SetPoint("RIGHT", stream, "RIGHT", -14, 0)
    help:SetJustifyH("LEFT")
    help:SetText("Press Ctrl+C to copy and paste into your browser")
    card:SetHeight(332)
    parent:SetHeight(380)
end

function Lib:CloseDropdownMenu()
    self.dropdownClosedAt = GetTime and GetTime() or 0
    if self.menuCatcher then
        -- Fully disarm the full-screen catcher so it cannot steal clicks while hidden.
        self.menuCatcher:EnableKeyboard(false)
        if self.menuCatcher.EnableMouse then
            self.menuCatcher:EnableMouse(false)
        end
        self.menuCatcher:Hide()
    end
    if self.menu then
        self.menu:Hide()
    end
    self.menu = nil
    self.menuButton = nil
end

local function PaintSubTabTex(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

local function CreateSubTabButton(bar)
    local btn
    local templated = pcall(function()
        btn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    end)
    if not templated or not btn then
        btn = CreateFrame("Button", nil, bar)
    end
    btn:SetHeight(24)
    btn:EnableMouse(true)
    if btn.RegisterForClicks then
        btn:RegisterForClicks("LeftButtonUp")
    end

    local function MakeEdge(point, relPoint, w, h)
        local tex = btn:CreateTexture(nil, "OVERLAY")
        if h then
            tex:SetHeight(h)
        end
        if w then
            tex:SetWidth(w)
        end
        if Lib:IsDarkTheme() then
            tex:SetAlpha(0)
        else
            PaintSubTabTex(tex, GOLD[1], GOLD[2], GOLD[3], 0.9)
        end
        tex:Hide()
        return tex
    end

    local topEdge = MakeEdge("TOPLEFT", "TOPRIGHT", nil, 1)
    topEdge:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    topEdge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)

    local leftEdge = MakeEdge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    leftEdge:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    leftEdge:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 1)

    local rightEdge = MakeEdge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    rightEdge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)
    rightEdge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)

    btn.edges = { topEdge, leftEdge, rightEdge }

    local mark = btn:CreateTexture(nil, "OVERLAY")
    mark:SetHeight(2)
    mark:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 1)
    mark:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 1)
    if Lib:IsDarkTheme() then
        PaintSubTabTex(mark, 0.294, 0.537, 0.780, 1)
    else
        PaintSubTabTex(mark, GOLD[1], GOLD[2], GOLD[3], 1)
    end
    mark:Hide()
    btn.mark = mark

    local fs = (btn.GetFontString and btn:GetFontString()) or btn.Text
    if not fs then
        fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn.Text = fs
    end
    btn.label = fs

    function btn:SetTabText(text)
        if self.SetText then
            self:SetText(text)
        elseif self.label and self.label.SetText then
            self.label:SetText(text)
        end
        self:UpdateVisual()
    end

    function btn:GetTabTextWidth(text)
        local label = (self.GetFontString and self:GetFontString()) or self.Text or self.label
        local measured = (label and label.GetStringWidth and Lib:SafeNum(label:GetStringWidth(), 0)) or 0
        local estimated = string.len(text or "") * 6.8
        return math.max(measured, estimated)
    end

    function btn:UpdateVisual()
        local isSelected = self.selected and true or false
        local isHovered = self.hovered and true or false
        local isSearchHit = self.searchHit and true or false
        local dark = Lib:IsDarkTheme()
        local label = (self.GetFontString and self:GetFontString()) or self.Text or self.label
        if isSelected then
            self:SetAlpha(1)
            for i = 1, #self.edges do
                if dark then
                    self.edges[i]:Hide()
                else
                    self.edges[i]:SetAlpha(1)
                    PaintSubTabTex(self.edges[i], GOLD[1], GOLD[2], GOLD[3], 0.9)
                    self.edges[i]:Show()
                end
            end
            if dark then
                PaintSubTabTex(self.mark, 0.294, 0.537, 0.780, 1) -- #4B89C7
            else
                PaintSubTabTex(self.mark, GOLD[1], GOLD[2], GOLD[3], 1)
            end
            self.mark:Show()
            if label and label.SetTextColor then
                if dark then
                    label:SetTextColor(0.910, 0.925, 0.949) -- #E8ECF2
                else
                    label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                end
            end
        elseif isHovered then
            self:SetAlpha(1)
            for i = 1, #self.edges do
                self.edges[i]:Hide()
            end
            if isSearchHit then
                if dark then
                    PaintSubTabTex(self.mark, 0.294, 0.537, 0.780, 0.55)
                else
                    PaintSubTabTex(self.mark, GOLD[1], GOLD[2], GOLD[3], 0.55)
                end
                self.mark:Show()
            else
                self.mark:Hide()
            end
            if label and label.SetTextColor then
                if dark then
                    label:SetTextColor(0.863, 0.886, 0.925) -- #DCE2EC
                else
                    label:SetTextColor(1, 0.96, 0.78)
                end
            end
        elseif isSearchHit then
            self:SetAlpha(0.95)
            for i = 1, #self.edges do
                self.edges[i]:Hide()
            end
            if dark then
                PaintSubTabTex(self.mark, 0.294, 0.537, 0.780, 0.45)
            else
                PaintSubTabTex(self.mark, GOLD[1], GOLD[2], GOLD[3], 0.45)
            end
            self.mark:Show()
            if label and label.SetTextColor then
                if dark then
                    label:SetTextColor(0.863, 0.886, 0.925)
                else
                    label:SetTextColor(1, 0.88, 0.50)
                end
            end
        else
            self:SetAlpha(0.84)
            for i = 1, #self.edges do
                self.edges[i]:Hide()
            end
            self.mark:Hide()
            if label and label.SetTextColor then
                if dark then
                    label:SetTextColor(0.604, 0.639, 0.698) -- #9AA3B2
                else
                    label:SetTextColor(0.92, 0.92, 0.94)
                end
            end
        end
    end

    btn:HookScript("OnEnter", function(self)
        self.hovered = true
        self:UpdateVisual()
    end)
    btn:HookScript("OnLeave", function(self)
        self.hovered = false
        self:UpdateVisual()
    end)
    btn:HookScript("OnShow", function(self)
        self:UpdateVisual()
    end)

    return btn
end

function Lib:UpdateSubTabs(spec, active)
    local bar = self.subTabBar
    if not bar then
        return false
    end
    local buttons = self.subTabButtons or {}
    self.subTabButtons = buttons
    for i = 1, #buttons do
        buttons[i].selected = false
        buttons[i].hovered = false
        buttons[i].searchHit = false
        if buttons[i].UpdateVisual then
            buttons[i]:UpdateVisual()
        end
        buttons[i]:Hide()
    end
    if self.subTabStatus then
        self.subTabStatus:SetText("")
        self.subTabStatus:Hide()
    end
    if not active or not spec or type(spec.subTabs) ~= "table" or #spec.subTabs == 0 then
        bar:Hide()
        self:PlaceScroll(46)
        return false
    end
    NormalizeSubTabs(spec)
    local list = spec.subTabs
    if not list or #list == 0 then
        bar:Hide()
        self:PlaceScroll(46)
        return false
    end
    local current = spec.activeSubTab
    local found = false
    for i = 1, #list do
        if list[i].id == current then
            found = true
            break
        end
    end
    if not found then
        current = list[1].id
        spec.activeSubTab = current
    end

    local baseLevel = (self.inset and self.inset:GetFrameLevel()) or (self.frame and self.frame:GetFrameLevel()) or 1
    bar:SetFrameLevel(baseLevel + 10)
    bar:EnableMouse(false)

    local availW = Lib:SafeNum(bar:GetWidth(), 0) or 0
    if availW < 120 then
        local frameW = (self.frame and Lib:SafeNum(self.frame:GetWidth(), 860)) or 860
        availW = frameW - INSET_LEFT + INSET_RIGHT - 40
    end

    local tabH = 24
    local gapX = 6
    local gapY = 5
    local x = 0
    local y = 0
    local lastBtn

    for i = 1, #list do
        local item = list[i]
        local btn = buttons[i]
        if not btn or not btn.SetTabText then
            if btn then
                btn:Hide()
                btn:SetParent(nil)
            end
            btn = CreateSubTabButton(bar)
            buttons[i] = btn
        end
        local text = item.text or item.label or item.id or "Tab"
        if type(item.getText) == "function" then
            local ok, value = pcall(item.getText)
            if ok and type(value) == "string" and value ~= "" then
                text = value
            end
        end
        btn:SetTabText(text)
        local textW = btn:GetTabTextWidth(text) or 0
        local minW = tonumber(item.minWidth) or 76
        local btnW = math.max(minW, math.ceil(textW + 28))
        if tonumber(item.width) and tonumber(item.width) > btnW then
            btnW = tonumber(item.width)
        end
        if x > 0 and (x + btnW > availW) then
            x = 0
            y = y - (tabH + gapY)
        end
        btn:SetSize(btnW, tabH)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", bar, "TOPLEFT", x, y)
        btn:EnableMouse(true)
        btn:SetFrameLevel(bar:GetFrameLevel() + 2)
        x = x + btnW + gapX

        local tabId = item.id
        btn.tabId = tabId
        btn.selected = (tabId == current)
        btn:UpdateVisual()
        btn:SetScript("OnClick", function()
            Lib:CloseDropdownMenu()
            local hadSearch = (Lib.query or "") ~= ""
            if spec.activeSubTab == tabId and not hadSearch then
                return
            end
            spec.activeSubTab = tabId
            if hadSearch then
                Lib.query = ""
                if Lib.search then
                    Lib._clearingSearch = true
                    Lib.search:SetText("")
                    Lib._clearingSearch = false
                    if Lib.search.ClearFocus then
                        Lib.search:ClearFocus()
                    end
                end
            end
            if type(spec.onSubTabChanged) == "function" then
                pcall(spec.onSubTabChanged, tabId)
            end
            Lib:ShowPage(spec.id, tabId)
        end)
        btn:Show()
        lastBtn = btn
    end

    if self.subTabStatus and type(spec.getSubTabStatus) == "function" then
        local ok, text, r, g, b = pcall(spec.getSubTabStatus, spec)
        if ok and type(text) == "string" and text ~= "" then
            self.subTabStatus:SetText(text)
            local statusW = math.max(80, (Lib:SafeNum(self.subTabStatus:GetStringWidth(), nil) or (string.len(text) * 6.5)) + 16)
            self.subTabStatus:ClearAllPoints()
            if lastBtn and (x + statusW <= availW) then
                self.subTabStatus:SetPoint("LEFT", lastBtn, "RIGHT", 12, 0)
                self.subTabStatus:SetPoint("RIGHT", bar, "RIGHT", -4, y)
            else
                y = y - (tabH + gapY)
                self.subTabStatus:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, y - 4)
                self.subTabStatus:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -4, y - 4)
            end
            self.subTabStatus:SetTextColor(r or GOLD[1], g or GOLD[2], b or GOLD[3])
            self.subTabStatus:Show()
        end
    end

    local barH = math.abs(y) + tabH + 6
    bar:SetHeight(barH)
    bar:Show()
    self:PlaceScroll(10 + barH + 6)
    return true
end

local function ResolveSubTab(spec, requested)
    if not spec or type(spec.subTabs) ~= "table" or #spec.subTabs == 0 then
        return nil
    end
    local list = spec.subTabs
    if requested == true then
        local current = spec.activeSubTab
        for i = 1, #list do
            if list[i].id == current then
                return current
            end
        end
        return list[1].id
    end
    if type(requested) == "string" and requested ~= "" then
        local lowerReq = string.lower(requested)
        for i = 1, #list do
            if list[i].id == requested or string.lower(list[i].id or "") == lowerReq or string.lower(list[i].text or "") == lowerReq then
                return list[i].id
            end
        end
    end
    return list[1].id
end

function Lib:ShowPage(pageId, subTab)
    if self._building then
        return
    end
    self:CloseDropdownMenu()
    self.mode = "modules"
    pageId, subTab = ResolvePageRedirect(pageId, subTab)
    if not pageId or not (self:CatalogEntry(pageId) or self:IsModuleActive(pageId)) then
        pageId = "General"
    end
    local entry = self:CatalogEntry(pageId)
    local spec = self.modules[pageId]
    local active = self:IsModuleActive(pageId)
    if spec and type(spec.subTabs) == "table" and #spec.subTabs > 0 then
        NormalizeSubTabs(spec)
    end
    local hasSubTabs = active and spec and type(spec.subTabs) == "table" and #spec.subTabs > 0
    local resolvedSubTab
    if hasSubTabs then
        resolvedSubTab = ResolveSubTab(spec, subTab)
        spec.activeSubTab = resolvedSubTab
    end
    local rebuild = (self.page == pageId and not hasSubTabs) or (spec and spec.noCache and true or false)
    self.page = pageId
    local child = self.child
    if not child then
        return
    end
    self.pageCache = self.pageCache or {}
    if rebuild then
        local stale = self.pageCache[pageId]
        if stale then
            stale:Hide()
            stale:SetParent(nil)
            self.pageCache[pageId] = nil
        end
    end
    local title = (spec and (spec.menuTitle or spec.title)) or (entry and (entry.menuTitle or entry.title)) or ""
    local usedSubTabs = self:UpdateSubTabs(spec, active)
    local hidePageTitle = usedSubTabs or (spec and spec.hidePageTitle)
    if self.pageTitle then
        if hidePageTitle then
            self.pageTitle:SetText("")
            self.pageTitle:Hide()
        else
            self.pageTitle:SetFontObject(GameFontNormalLarge)
            local font, _, flags = self.pageTitle:GetFont()
            if font then
                self.pageTitle:SetFont(font, 16, flags or "")
            end
            self.pageTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            self.pageTitle:SetText(title)
            self.pageTitle:Show()
        end
    end
    -- Sub-tab pages already reposition the scroll; title-less pages pull content up.
    if not usedSubTabs then
        self:PlaceScroll(hidePageTitle and 8 or 46)
    end
    if self.activeHost then
        self.activeHost:Hide()
    end
    local host = self.pageCache[pageId]
    if host then
        host:Show()
        self.activeHost = host
        self.rows = host.rows or {}
        self:RefreshPage()
        self:ApplySearch()
        if self.scroll and Trim(self.query or "") == "" then
            self.scroll:SetVerticalScroll(0)
        end
        self:UpdateSidebar()
        self:RefreshFooter()
        return
    end
    host = CreateFrame("Frame", nil, child)
    host:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
    host:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, 0)
    host:SetHeight(400)
    self.pageCache[pageId] = host
    self.activeHost = host
    local api = WidgetAPI(host)
    self.rows = api.rows
    api.pageTitle = title
    self._building = true
    if pageId == "Profiles" then
        self.rows = {}
        self:BuildProfilesCard(host)
    elseif pageId == "About" then
        self.rows = {}
        self:BuildAboutCard(host)
    elseif pageId == "Usage" and not (spec and type(spec.buildContent) == "function") then
        self.rows = {}
        self:BuildUsageDiagnostics(host)
    elseif active and spec and (hasSubTabs or type(spec.buildContent) == "function") then
        if hasSubTabs then
            local list = spec.subTabs
            for i = 1, #list do
                local tab = list[i]
                local tabTitle = tab.text or tab.label or tab.id
                spec.activeSubTab = tab.id
                api:BeginSubTabPass(tab.id, tabTitle)
                local startRow = #api.rows + 1
                local builder = tab.build or tab.buildContent or spec.buildContent
                if type(builder) == "function" then
                    local ok, err = pcall(builder, host, api, spec, tab.id)
                    if not ok then
                        api:AddNote("This page hit an error: " .. tostring(err))
                    end
                end
                for r = startRow, #api.rows do
                    local row = api.rows[r]
                    if row and not row.subTab then
                        row.subTab = tab.id
                        row.subTabTitle = tabTitle
                        if not row.isSection and tabTitle and tabTitle ~= "" then
                            local existingSearch = row.searchText or ""
                            local lowerTitle = string.lower(tabTitle)
                            if not string.find(existingSearch, lowerTitle, 1, true) then
                                row.searchText = existingSearch ~= "" and (existingSearch .. " " .. lowerTitle) or lowerTitle
                            end
                        end
                    end
                end
                if api.explicitSubTabs then
                    break
                end
            end
            spec.activeSubTab = resolvedSubTab
        else
            local ok, err = pcall(spec.buildContent, host, api, spec)
            if not ok then
                api:AddNote("This page hit an error: " .. tostring(err))
            end
            if #api.discoveredSubTabs > 0 and (not spec.subTabs or #spec.subTabs == 0) then
                spec.subTabs = api.discoveredSubTabs
                NormalizeSubTabs(spec)
                spec.activeSubTab = ResolveSubTab(spec, subTab)
                usedSubTabs = self:UpdateSubTabs(spec, active)
                if usedSubTabs and self.pageTitle then
                    self.pageTitle:SetText("")
                    self.pageTitle:Hide()
                end
            end
        end
        self.rows = api.rows
    elseif entry and entry.url then
        self.rows = {}
        self:BuildMissingCard(host, entry)
        if self.pageTitle and self.pageTitle:IsShown() then
            local fullName = self:FullAddonName(entry, spec, title)
            local accentR, accentG, accentB = self:PlaceholderAccent()
            self.pageTitle:SetText(fullName)
            self.pageTitle:SetTextColor(accentR, accentG, accentB)
        end
    else
        local fullName = self:FullAddonName(entry, spec, title ~= "" and title or self:GetTitle())
        local accent = self:AccentHex()
        if self.pageTitle and self.pageTitle:IsShown() then
            local accentR, accentG, accentB = self:PlaceholderAccent()
            self.pageTitle:SetText(fullName)
            self.pageTitle:SetTextColor(accentR, accentG, accentB)
        end
        api:AddSection(fullName)
        api:AddNote(accent .. fullName .. "|r is not installed or has not added a settings page yet.")
        api:AddNote("Look for it soon on CurseForge under " .. accent .. fullName .. "|r.")
        self.rows = api.rows
    end
    self._building = false
    host.rows = self.rows
    self:ApplySearch()
    if self.scroll and Trim(self.query or "") == "" then
        self.scroll:SetVerticalScroll(0)
    end
    self:UpdateSidebar()
    self:RefreshFooter()
end

local function PaintSidebar(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

local function StyleSidebar(fontString, size)
    local font, _, flags = fontString:GetFont()
    if font then
        fontString:SetFont(font, size, flags or "")
    end
end

function Lib:UpdateSidebar()
    local buttons = self.sideButtons
    if not buttons then
        self:RebuildSidebar()
        return
    end
    local side = ns.SIDEBAR or {
        installedWash = { 0.22, 0.18, 0.08, 0.55 },
        missingWash = { 0.22, 0.25, 0.30, 0.45 },
        missingMark = { 0.45, 0.58, 0.72, 0.85 },
        missingLabel = { 0.78, 0.82, 0.88 },
        missingIdle = { 0.42, 0.45, 0.50 },
        installedIdle = { 0.82, 0.82, 0.85 },
    }
    for id, tab in pairs(buttons) do
        local installed = self:IsModuleActive(id)
        local selected = id == self.page
        tab.installed = installed
        tab.selected = selected
        if tab.wash then
            if selected and installed then
                PaintSidebar(tab.wash, side.installedWash[1], side.installedWash[2], side.installedWash[3], side.installedWash[4])
                tab.wash:Show()
            elseif selected and not installed then
                PaintSidebar(tab.wash, side.missingWash[1], side.missingWash[2], side.missingWash[3], side.missingWash[4])
                tab.wash:Show()
            else
                tab.wash:Hide()
            end
        end
        if tab.mark then
            if selected and installed then
                PaintSidebar(tab.mark, GOLD[1], GOLD[2], GOLD[3], 1)
                tab.mark:Show()
            elseif selected and not installed then
                PaintSidebar(tab.mark, side.missingMark[1], side.missingMark[2], side.missingMark[3], side.missingMark[4])
                tab.mark:Show()
            else
                tab.mark:Hide()
            end
        end
        local label = tab.label
        if label then
            if selected and not installed then
                label:SetTextColor(side.missingLabel[1], side.missingLabel[2], side.missingLabel[3])
            elseif not installed then
                label:SetTextColor(side.missingIdle[1], side.missingIdle[2], side.missingIdle[3])
            elseif selected then
                label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            elseif tab._searchMatch then
                label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            else
                label:SetTextColor(side.installedIdle[1], side.installedIdle[2], side.installedIdle[3])
            end
        end
    end
end

function Lib:AnchorSidebar()
    local frame = self.frame
    local sidebar = self.navBg or self.sidebar
    if not frame or not sidebar then
        return
    end
    sidebar:ClearAllPoints()
    local top = -76
    local lineY = -62
    sidebar:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, top)
    sidebar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 48)
    sidebar:SetWidth(176)
    if sidebar.SetClipsChildren then
        sidebar:SetClipsChildren(true)
    end
    local bg = self.sideBg
    if bg and bg.ClearAllPoints then
        bg:ClearAllPoints()
        bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, top)
        bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 188, 48)
    end
    local divider = self.sideDivider
    if divider and divider.ClearAllPoints then
        divider:ClearAllPoints()
        divider:SetWidth(1)
        divider:SetPoint("TOPLEFT", frame, "TOPLEFT", DIVIDER_X, lineY)
        divider:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", DIVIDER_X, 48)
    end
end

function Lib:SidebarWheel(delta)
    local scroll = self.navScroll or self.sidebarScroll
    if not scroll or not scroll.SetVerticalScroll or not delta or delta == 0 then
        return
    end
    local range = 0
    if scroll.GetVerticalScrollRange then
        range = scroll:GetVerticalScrollRange() or 0
    end
    if range <= 0 then
        scroll:SetVerticalScroll(0)
        return
    end
    local pos = (scroll:GetVerticalScroll() or 0) - (delta * 44)
    if pos < 0 then
        pos = 0
    elseif pos > range then
        pos = range
    end
    if self._navWheeling then
        return
    end
    self._navWheeling = true
    scroll:SetVerticalScroll(pos)
    local bar = self.navBar
    if bar and bar.SetValue and bar.GetValue then
        local curVal = bar:GetValue()
        if (issecretvalue and issecretvalue(curVal)) or type(curVal) ~= "number" or abs(curVal - pos) > 0.5 then
            bar:SetValue(pos)
        end
    end
    self._navWheeling = false
end

function Lib:BuildSidebarChrome(sidebar)
    if self.navScroll or not sidebar then
        return
    end
    if not self._sidebarReset then
        self._sidebarReset = true
        local old = { sidebar:GetChildren() }
        for i = 1, #old do
            local child = old[i]
            if child and child.Hide then
                child:Hide()
                if child.SetParent then
                    child:SetParent(nil)
                end
            end
        end
    end
    local navScroll = CreateFrame("ScrollFrame", "XiusUISettingsLibNavScroll", sidebar, "UIPanelScrollFrameTemplate")
    navScroll:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 2, -2)
    navScroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -18, 2)
    if navScroll.SetClipsChildren then
        navScroll:SetClipsChildren(true)
    end
    if navScroll.EnableMouseWheel then
        navScroll:EnableMouseWheel(true)
    end
    local navChild = CreateFrame("Frame", nil, navScroll)
    navChild:SetSize(150, 20)
    navScroll:SetScrollChild(navChild)
    if navChild.EnableMouse then
        navChild:EnableMouse(true)
    end
    if navChild.EnableMouseWheel then
        navChild:EnableMouseWheel(true)
        navChild:SetScript("OnMouseWheel", function(_, delta)
            Lib:SidebarWheel(delta)
        end)
    end
    local barName = navScroll:GetName()
    local bar = navScroll.ScrollBar or (barName and _G[barName .. "ScrollBar"])
    if bar then
        bar:SetParent(sidebar)
        bar:ClearAllPoints()
        bar:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -2, -20)
        bar:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -2, 20)
        bar:SetScript("OnValueChanged", function(_, value)
            if Lib._navWheeling then
                return
            end
            if navScroll.SetVerticalScroll then
                navScroll:SetVerticalScroll(tonumber(value) or 0)
            end
        end)
        local function Tint(region)
            if region and region.SetVertexColor then
                region:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
            end
        end
        if bar.GetThumbTexture then
            Tint(bar:GetThumbTexture())
        end
        local up = bar.ScrollUpButton or (barName and _G[barName .. "ScrollBarScrollUpButton"])
        local down = bar.ScrollDownButton or (barName and _G[barName .. "ScrollBarScrollDownButton"])
        if up and up.GetNormalTexture then
            Tint(up:GetNormalTexture())
        end
        if down and down.GetNormalTexture then
            Tint(down:GetNormalTexture())
        end
        bar:Hide()
    end
    self.navBg = sidebar
    self.navScroll = navScroll
    self.sidebarScroll = navScroll
    self.navChild = navChild
    self.navBar = bar
    self.sideContent = navChild
end

function Lib:SyncSidebar()
    local sidebar = self.navBg or self.sidebar
    local scroll = self.navScroll or self.sidebarScroll
    local child = self.navChild or self.sideContent
    if not sidebar or not scroll or not child then
        return
    end
    local viewH = self:SafeNum(scroll:GetHeight(), 0)
    if viewH < 1 and self.frame and self.frame.GetHeight then
        viewH = self:SafeNum(self.frame:GetHeight(), 0) - 76 - 48
    end
    if viewH < 1 then
        return
    end
    local childH = self:SafeNum(child:GetHeight(), 0)
    local overflow = childH > viewH + 1
    local anchorsChanged = self.navOverflow ~= overflow
    if anchorsChanged then
        self.navOverflow = overflow and true or false
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 2, -2)
        if overflow then
            scroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -18, 2)
        else
            scroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -4, 2)
        end
    end
    local viewW = self:SafeNum(scroll:GetWidth())
    if anchorsChanged or not viewW or viewW < 40 then
        local sideW = self:SafeNum(sidebar:GetWidth())
        if not sideW or sideW < 40 then
            sideW = 176
        end
        viewW = sideW - (overflow and 22 or 8)
    end
    if viewW < 40 then
        viewW = 40
    end
    child:SetWidth(viewW)
    if scroll.UpdateScrollChildRect then
        scroll:UpdateScrollChildRect()
    end
    local range = 0
    if scroll.GetVerticalScrollRange then
        range = scroll:GetVerticalScrollRange() or 0
    end
    if range < 0 then
        range = 0
    end
    local bar = self.navBar
    if bar then
        if overflow then
            local maxVal = range
            if maxVal < 1 then
                maxVal = childH - viewH
            end
            if maxVal < 1 then
                maxVal = 1
            end
            if bar.SetMinMaxValues then
                bar:SetMinMaxValues(0, maxVal)
            end
            bar:Show()
        else
            bar:Hide()
        end
    end
    if scroll.GetVerticalScroll and scroll.SetVerticalScroll then
        local pos = scroll:GetVerticalScroll() or 0
        if not overflow then
            scroll:SetVerticalScroll(0)
            if bar and bar.SetValue then
                bar:SetValue(0)
            end
        elseif pos > range then
            scroll:SetVerticalScroll(range)
            if bar and bar.SetValue then
                bar:SetValue(range)
            end
        end
    end
end

function Lib:RebuildSidebar()
    local sidebar = self.sidebar
    if not sidebar then
        return
    end
    self.navBg = sidebar
    self:AnchorSidebar()
    if sidebar.EnableMouseWheel then
        sidebar:EnableMouseWheel(true)
        if not sidebar._xiusWheel then
            sidebar._xiusWheel = true
            sidebar:SetScript("OnMouseWheel", function(_, delta)
                Lib:SidebarWheel(delta)
            end)
        end
    end
    if self.sideButtons then
        self:UpdateSidebar()
        self:SyncSidebar()
        return
    end
    if not self.navScroll then
        self:BuildSidebarChrome(sidebar)
    end
    local content = self.navChild
    if not content then
        return
    end
    self.sideContent = content
    local buttons = {}
    self.sideButtons = buttons
    local sideGroups = {}
    self.sideGroups = sideGroups
    local y = 0
    local groups = self.groupOrder or {}
    for g = 1, #groups do
        if g > 1 then
            y = y - 16
        end
        local group = groups[g]
        local head = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        StyleSidebar(head, 10)
        head:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y)
        head:SetText(string.upper(group.title or ""))
        head:SetTextColor(0.68, 0.65, 0.58)
        local grpRec = { head = head, items = {} }
        sideGroups[#sideGroups + 1] = grpRec
        y = y - 16
        local ids = group.ids or {}
        for n = 1, #ids do
            local id = ids[n]
            local entry = self:CatalogEntry(id) or { id = id, menuTitle = id }
            local tab = CreateFrame("Button", nil, content)
            tab:SetHeight(20)
            tab:SetPoint("TOPLEFT", content, "TOPLEFT", 26, y)
            tab:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y)
            local side = ns.SIDEBAR
            local wash = tab:CreateTexture(nil, "BACKGROUND")
            wash:SetAllPoints()
            PaintSidebar(wash, side.installedWash[1], side.installedWash[2], side.installedWash[3], side.installedWash[4])
            wash:Hide()
            local mark = tab:CreateTexture(nil, "ARTWORK")
            mark:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, -2)
            mark:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 2)
            mark:SetWidth(2)
            PaintSidebar(mark, GOLD[1], GOLD[2], GOLD[3], 1)
            mark:Hide()
            local label = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            StyleSidebar(label, 11.5)
            label:SetPoint("LEFT", tab, "LEFT", 8, 0)
            label:SetPoint("RIGHT", tab, "RIGHT", -6, 0)
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)
            local baseLabel = entry.menuTitle or entry.title or id
            label:SetText(baseLabel)
            tab.wash = wash
            tab.mark = mark
            tab.label = label
            tab.itemId = id
            tab.baseLabel = baseLabel
            tab.installed = false
            tab.selected = false
            buttons[id] = tab
            grpRec.items[#grpRec.items + 1] = tab
            local itemId = id
            tab:SetScript("OnEnter", function(self)
                if self.installed and not self.selected and self.label then
                    self.label:SetTextColor(1, 1, 1)
                elseif (not self.installed) and self.selected and self.label then
                    local c = ns.SIDEBAR.missingLabel
                    self.label:SetTextColor(c[1], c[2], c[3])
                elseif (not self.installed) and self.label then
                    local c = ns.SIDEBAR.missingLabel
                    self.label:SetTextColor(c[1] * 0.92, c[2] * 0.92, c[3] * 0.92)
                end
            end)
            tab:SetScript("OnLeave", function(self)
                local text = self.label
                if not text then
                    return
                end
                local c = ns.SIDEBAR
                if self.selected and not self.installed then
                    text:SetTextColor(c.missingLabel[1], c.missingLabel[2], c.missingLabel[3])
                elseif not self.installed then
                    text:SetTextColor(c.missingIdle[1], c.missingIdle[2], c.missingIdle[3])
                elseif self.selected or self._searchMatch then
                    text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                else
                    text:SetTextColor(c.installedIdle[1], c.installedIdle[2], c.installedIdle[3])
                end
            end)
            tab:SetScript("OnClick", function()
                Lib:CloseDropdownMenu()
                Lib.mode = "modules"
                Lib:ShowPage(itemId)
            end)
            if tab.EnableMouseWheel then
                tab:EnableMouseWheel(true)
                tab:SetScript("OnMouseWheel", function(_, delta)
                    Lib:SidebarWheel(delta)
                end)
            end
            y = y - 22
        end
    end
    local listHeight = 12 - y
    if listHeight < 1 then
        listHeight = 1
    end
    content:SetHeight(listHeight)
    self:UpdateSidebar()
    self:SyncSidebar()
end

local function FooterButton(parent, text, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    return button
end

local function FillTexture(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

local function MakePanel(parent, layer, subLevel, r, g, b, a)
    local texture
    local ok = pcall(function()
        texture = parent:CreateTexture(nil, layer, nil, subLevel)
    end)
    if not ok or not texture then
        texture = parent:CreateTexture(nil, layer)
    end
    FillTexture(texture, r, g, b, a)
    return texture
end

local function PlaceWindowTitle(frame)
    local text = "Xius Core"
    local primary = frame.TitleText
    local secondary
    if frame.TitleContainer then
        secondary = frame.TitleContainer.Text or frame.TitleContainer.TitleText
    end
    if not primary then
        primary = secondary
        secondary = nil
    end
        if primary and primary.ClearAllPoints then
        primary:SetFontObject(GameFontNormal)
        local font, _, flags = primary:GetFont()
        if font then
            primary:SetFont(font, 12, flags or "")
        end
        if Lib:IsDarkTheme() then
            primary:SetTextColor(0.910, 0.925, 0.949) -- #E8ECF2
        else
            primary:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        end
        primary:ClearAllPoints()
        primary:SetPoint("TOP", frame, "TOP", 0, -9)
        primary:SetText(text)
        primary:Show()
        if secondary and secondary ~= primary and secondary.Hide then
            secondary:Hide()
        end
        return
    end
    if not frame.XiusCoreTitle then
        local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.XiusCoreTitle = title
    end
    frame.XiusCoreTitle:SetFontObject(GameFontNormal)
    local font, _, flags = frame.XiusCoreTitle:GetFont()
    if font then
        frame.XiusCoreTitle:SetFont(font, 12, flags or "")
    end
    if Lib:IsDarkTheme() then
        frame.XiusCoreTitle:SetTextColor(0.910, 0.925, 0.949) -- #E8ECF2
    else
        frame.XiusCoreTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    end
    frame.XiusCoreTitle:ClearAllPoints()
    frame.XiusCoreTitle:SetPoint("TOP", frame, "TOP", 0, -9)
    frame.XiusCoreTitle:SetText(text)
    frame.XiusCoreTitle:Show()
end

function Lib:PlaceWindowTitle()
    if self.frame then
        PlaceWindowTitle(self.frame)
    end
end

local function SettingsDB()
    local empty = type(XiusCoreDB) ~= "table" or next(XiusCoreDB) == nil
    if empty and type(XiusUICoreDB) == "table" and next(XiusUICoreDB) ~= nil then
        XiusCoreDB = CopyValue(XiusUICoreDB)
        XiusCoreDB.migratedFromUICore = true
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    return XiusCoreDB
end

function Lib:SafeNum(v, fallback)
    if issecretvalue then
        local ok, s = pcall(issecretvalue, v)
        if not ok or s then
            return fallback
        end
    end
    if type(v) ~= "number" then
        return fallback
    end
    return v
end

function Lib:SaveWindow()
    local frame = self.frame
    if not frame then
        return
    end
    local db = SettingsDB()
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    db.window = {
        point = (type(point) == "string" and not (issecretvalue and issecretvalue(point))) and point or "CENTER",
        relativePoint = (type(relativePoint) == "string" and not (issecretvalue and issecretvalue(relativePoint))) and relativePoint or "CENTER",
        x = self:SafeNum(x, 0),
        y = self:SafeNum(y, 0),
        width = self:SafeNum(frame:GetWidth(), 860),
        height = self:SafeNum(frame:GetHeight(), 560),
    }
end

function Lib:RestoreWindow()
    local frame = self.frame
    if not frame then
        return
    end
    local saved = SettingsDB().window
    frame:ClearAllPoints()
    if type(saved) == "table" and type(saved.point) == "string" then
        local width = tonumber(saved.width) or 860
        local height = tonumber(saved.height) or 560
        if width < 800 then
            width = 800
        elseif width > 1200 then
            width = 1200
        end
        if height < 480 then
            height = 480
        elseif height > 860 then
            height = 860
        end
        frame:SetSize(width, height)
        frame:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetSize(860, 560)
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
end

function Lib:ResetWindow()
    SettingsDB().window = nil
    self:RestoreWindow()
end

function Lib:CreateWindow()
    if self.frame or self:UsesCoreWindow() then
        return
    end
    local frame
    local native = false
    local ok = pcall(function()
        frame = CreateFrame("Frame", "XiusUISettingsLibFrame", UIParent, "SettingsFrameTemplate")
    end)
    if ok and frame then
        native = true
    else
        frame = CreateFrame("Frame", "XiusUISettingsLibFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        frame:SetSize(860, 560)
        Lib:GuardBackdrop(frame)
        if Lib:HasReadableSize(frame) and frame.SetBackdrop then
            frame:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true,
                tileSize = 32,
                edgeSize = 16,
                insets = { left = 4, right = 4, top = 4, bottom = 4 },
            })
            frame:SetBackdropColor(0.06, 0.06, 0.08, 0.94)
            frame:SetBackdropBorderColor(MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3], MODERN_WINDOW_BORDER[4])
        end
    end
    frame:SetSize(860, 560)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(800, 480, 1200, 860)
    elseif frame.SetMinResize then
        frame:SetMinResize(800, 480)
        frame:SetMaxResize(1200, 860)
    end
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:HookScript("OnMouseDown", function()
        if Lib.menu and Lib.menu:IsShown() and not Lib.menu:IsMouseOver() then
            Lib:CloseDropdownMenu()
        end
    end)
    frame:SetScript("OnDragStart", function(self)
        if FramesInCombat() then
            return
        end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not FramesInCombat() then
            Lib:SaveWindow()
        end
    end)
    frame:SetScript("OnShow", function(self)
        Lib:EnforceStrata()
        if self.SetTitle then
            pcall(self.SetTitle, self, "Xius Core")
        end
        PlaceWindowTitle(self)
        Lib:RefreshUnlockButton()
        if not Lib._openingPage and Lib.page and Lib.modules and Lib.modules[Lib.page] then
            local spec = Lib.modules[Lib.page]
            if type(spec.subTabs) == "table" and #spec.subTabs > 0 then
                spec.activeSubTab = spec.subTabs[1].id
                if not Lib._building then
                    Lib:ShowPage(Lib.page)
                end
            end
        end
        if Lib.FitChild then
            Lib:FitChild()
        end
    end)
    frame:HookScript("OnHide", function()
        Lib:CloseDropdownMenu()
        Lib:SetFramesUnlocked(false)
        -- Releasing move lock and menus on hide avoids leftover DIALOG/TOOLTIP input.
        if Lib.menuCatcher and Lib.menuCatcher:IsShown() then
            Lib.menuCatcher:Hide()
        end
    end)
    if frame.SetTitle then
        pcall(frame.SetTitle, frame, "Xius Core")
    end
    PlaceWindowTitle(frame)
    InstallCombatSafeClose(frame)
    if frame.portrait then
        frame.portrait:Hide()
    end
    if frame.PortraitContainer then
        frame.PortraitContainer:Hide()
    end
    -- Esc still closes via UISpecialFrames, but CloseSpecialWindows can be blocked in combat;
    -- the custom X / footer Close always use SafeHideSettings instead.
    if UISpecialFrames then
        local listed = false
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "XiusUISettingsLibFrame" then
                listed = true
                break
            end
        end
        if not listed then
            table.insert(UISpecialFrames, "XiusUISettingsLibFrame")
        end
    end
    self.frame = frame

    if frame.Bg and frame.Bg.SetAlpha then
        frame.Bg:SetAlpha(0)
    end
    if frame.Background and frame.Background.SetAlpha then
        frame.Background:SetAlpha(0)
    end

    local windowBg = MakePanel(frame, "BACKGROUND", -8, 0.07, 0.06, 0.06, 0.80)
    windowBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    windowBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    local glassOk = false
    if windowBg.SetGradient and CreateColor then
        windowBg:SetTexture("Interface\\Buttons\\WHITE8X8")
        glassOk = pcall(function()
            windowBg:SetGradient("VERTICAL", CreateColor(0.05, 0.04, 0.04, 0.84), CreateColor(0.09, 0.08, 0.07, 0.76))
        end)
    end
    -- Theme-driven title bar accent & subtle inner frame trim (neutral metallic in Modern)
    local nr, ng, nb = MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3]
    local titleAccent = MakePanel(frame, "OVERLAY", 2, nr, ng, nb, 0.85)
    titleAccent:SetHeight(2)
    titleAccent:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -24)
    titleAccent:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -24)
    local trimTop = MakePanel(frame, "BORDER", 2, nr, ng, nb, 0.55)
    trimTop:SetHeight(1)
    trimTop:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    trimTop:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    local trimBot = MakePanel(frame, "BORDER", 2, nr, ng, nb, 0.55)
    trimBot:SetHeight(1)
    trimBot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 4)
    trimBot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    frame._xiusNativeChrome = native
    frame._xiusWindowBg = windowBg
    frame._xiusTitleAccent = titleAccent
    frame._xiusTrimTop = trimTop
    frame._xiusTrimBot = trimBot
    self:ApplyWindowTheme()
    if not glassOk then
        FillTexture(windowBg, 0.07, 0.06, 0.06, 0.80)
    end

    local sideBg = MakePanel(frame, "BACKGROUND", -6, 0.0, 0.0, 0.0, 0.25)
    sideBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -76)
    sideBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 188, 48)
    self.sideBg = sideBg

    local headerLine = MakePanel(frame, "ARTWORK", 1, 0.45, 0.35, 0.16, 0.85)
    headerLine:SetHeight(1)
    headerLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -62)
    headerLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -62)
    frame._xiusHeaderLine = headerLine

    local bronze = MakePanel(frame, "ARTWORK", 2, 0.45, 0.36, 0.18, 0.65)
    bronze:SetWidth(1)
    bronze:SetPoint("TOPLEFT", frame, "TOPLEFT", DIVIDER_X, -62)
    bronze:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", DIVIDER_X, 48)
    self.sideDivider = bronze

    local search
    local searchOk = pcall(function()
        search = CreateFrame("EditBox", "XiusUISettingsLibSearch", frame, "SearchBoxTemplate")
    end)
    if not searchOk or not search then
        search = CreateFrame("EditBox", "XiusUISettingsLibSearch", frame, "InputBoxTemplate")
    end
    search:SetSize(160, 22)
    search:ClearAllPoints()
    search:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -34)
    search:SetFrameLevel(frame:GetFrameLevel() + 8)
    search:SetAutoFocus(false)
    search:SetMaxLetters(32)
    if search.Instructions then
        search.Instructions:SetText("Search")
        search.Instructions:Show()
    end
    local function OnSearch(self)
        if Lib._clearingSearch then
            return
        end
        Lib.query = self:GetText() or ""
        Lib:ApplySearch()
    end
    if search.HookScript then
        search:HookScript("OnTextChanged", OnSearch)
    else
        search:SetScript("OnTextChanged", OnSearch)
    end
    search:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    search:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    if search.clearButton and search.clearButton.HookScript then
        search.clearButton:HookScript("OnClick", function()
            Lib.query = ""
            Lib:ApplySearch()
        end)
    end
    self.search = search

    local unlock = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    unlock:SetSize(135, 24)
    unlock:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -34)
    unlock:SetFrameLevel(frame:GetFrameLevel() + 8)
    unlock:SetText("Unlock Frames")
    unlock:SetScript("OnClick", function()
        if XiusCore and XiusCore.ToggleFramesUnlocked then
            XiusCore:ToggleFramesUnlocked()
        else
            Lib:ToggleFramesUnlocked()
        end
    end)
    if unlock.HookScript then
        unlock:HookScript("OnShow", function()
            Lib:RefreshUnlockButton()
        end)
    end
    self.unlockButton = unlock
    self:RefreshUnlockButton()

    local defaultsBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    defaultsBtn:SetSize(90, 24)
    defaultsBtn:SetPoint("LEFT", unlock, "RIGHT", 8, 0)
    defaultsBtn:SetFrameLevel(frame:GetFrameLevel() + 8)
    defaultsBtn:SetText("Defaults")
    defaultsBtn:SetScript("OnClick", function()
        if Lib.page then
            Lib:ResetModule(Lib.page)
        end
    end)
    defaultsBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        local spec = Lib.page and Lib.modules and Lib.modules[Lib.page]
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText((spec and spec.resetLabel) or "Defaults", 1, 0.82, 0)
        GameTooltip:AddLine((spec and spec.resetTip) or "Restore this page to its default settings.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    defaultsBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    self.defaultsButton = defaultsBtn

    local sidebar = CreateFrame("Frame", nil, frame)
    sidebar:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -76)
    sidebar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 48)
    sidebar:SetWidth(176)
    if sidebar.SetClipsChildren then
        sidebar:SetClipsChildren(true)
    end
    self.sidebar = sidebar
    self.navBg = sidebar
    self:BuildSidebarChrome(sidebar)

    local inset = CreateFrame("Frame", nil, frame)
    inset:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET_LEFT, INSET_TOP)
    inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", INSET_RIGHT, INSET_BOTTOM)
    self.inset = inset

    local pageTitle = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    pageTitle:SetPoint("TOPLEFT", inset, "TOPLEFT", 16, -14)
    pageTitle:SetPoint("RIGHT", inset, "RIGHT", -28, 0)
    pageTitle:SetJustifyH("LEFT")
    pageTitle:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    local titleFont, _, titleFlags = pageTitle:GetFont()
    if titleFont then
        pageTitle:SetFont(titleFont, 16, titleFlags or "")
    end
    self.pageTitle = pageTitle

    local subTabBar = CreateFrame("Frame", nil, inset)
    subTabBar:SetPoint("TOPLEFT", inset, "TOPLEFT", 16, -10)
    subTabBar:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -24, -10)
    subTabBar:SetHeight(30)
    subTabBar:SetFrameLevel(inset:GetFrameLevel() + 10)
    subTabBar:EnableMouse(false)
    subTabBar:Hide()
    local subTabLine = MakePanel(subTabBar, "BORDER", 1, 0.40, 0.32, 0.14, 0.65)
    subTabLine:SetHeight(1)
    subTabLine:SetPoint("BOTTOMLEFT", subTabBar, "BOTTOMLEFT", 0, 0)
    subTabLine:SetPoint("BOTTOMRIGHT", subTabBar, "BOTTOMRIGHT", 0, 0)
    local subTabStatus = subTabBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabStatus:SetJustifyH("RIGHT")
    subTabStatus:SetWordWrap(false)
    subTabStatus:Hide()
    self.subTabBar = subTabBar
    self.subTabStatus = subTabStatus

    local scroll = CreateFrame("ScrollFrame", "XiusUISettingsLibScroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetFrameLevel(inset:GetFrameLevel() + 2)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(520, 800)
    scroll:SetScrollChild(child)
    self.scroll = scroll
    self.child = child
    self.inset = self.inset or inset
    self:PlaceScroll(46)
    local barName = scroll:GetName()
    local bar = scroll.ScrollBar or (barName and _G[barName .. "ScrollBar"])
    if bar then
        local function Tint(region)
            if region and region.SetVertexColor then
                region:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
            end
        end
        if bar.GetThumbTexture then
            Tint(bar:GetThumbTexture())
        end
        if bar.Track and bar.Track.Thumb then
            Tint(bar.Track.Thumb)
            Tint(bar.Track.Thumb.Begin)
            Tint(bar.Track.Thumb.Middle)
            Tint(bar.Track.Thumb.End)
        end
        local up = bar.ScrollUpButton or (barName and _G[barName .. "ScrollBarScrollUpButton"])
        local down = bar.ScrollDownButton or (barName and _G[barName .. "ScrollBarScrollDownButton"])
        if up and up.GetNormalTexture then
            Tint(up:GetNormalTexture())
        end
        if down and down.GetNormalTexture then
            Tint(down:GetNormalTexture())
        end
    end

    local function FitChild()
        if Lib.page and Lib.modules and Lib.modules[Lib.page] then
            local spec = Lib.modules[Lib.page]
            if Lib:IsModuleActive(Lib.page) and type(spec.subTabs) == "table" and #spec.subTabs > 0 then
                Lib:UpdateSubTabs(spec, true)
            end
        end
        local width = Lib:SafeNum(scroll:GetWidth(), nil)
        if width and width > 80 then
            child:SetWidth(width)
            Lib:ApplySearch()
        end
        if Lib.SyncSidebar then
            Lib:SyncSidebar()
        end
    end
    self.FitChild = FitChild
    frame:SetScript("OnSizeChanged", FitChild)

    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 15)
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, 15)
    footer:SetHeight(FOOTER_H)
    footer:SetFrameLevel(frame:GetFrameLevel() + 6)
    local globalBtn = FooterButton(footer, "Global", 80)
    globalBtn:SetPoint("LEFT", footer, "LEFT", 0, 0)
    local charBtn = FooterButton(footer, "Per-Character", 120)
    charBtn:SetPoint("LEFT", globalBtn, "RIGHT", 10, 0)
    local reloadBtn = FooterButton(footer, "Reload UI", 90)
    reloadBtn:SetPoint("LEFT", charBtn, "RIGHT", 10, 0)
    local closeBtn = FooterButton(footer, "Close", 80)
    closeBtn:SetPoint("RIGHT", footer, "RIGHT", 0, 0)
    globalBtn:SetScript("OnClick", function()
        if XiusUI and XiusUI.SetProfileMode then
            XiusUI:SetProfileMode("global")
        else
            Lib.profileMode = "global"
            Lib:RefreshFooter()
        end
    end)
    charBtn:SetScript("OnClick", function()
        if XiusUI and XiusUI.SetProfileMode then
            XiusUI:SetProfileMode("character")
        else
            Lib.profileMode = "character"
            Lib:RefreshFooter()
        end
    end)
    reloadBtn:SetScript("OnClick", function()
        ReloadUI()
    end)
    WireCloseButton(closeBtn, frame)
    self.globalBtn = globalBtn
    self.charBtn = charBtn

    local grip = CreateFrame("Button", nil, frame)
    frame._xiusResizeGrip = grip
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        if FramesInCombat() then
            return
        end
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        if FramesInCombat() then
            return
        end
        frame:StopMovingOrSizing()
        local width = Lib:SafeNum(scroll:GetWidth(), nil)
        if width and width > 0 then
            child:SetWidth(width)
        end
        if Lib.SyncSidebar then
            Lib:SyncSidebar()
        end
        Lib:SaveWindow()
    end)

    self:RestoreWindow()
    self:StripSettingsSuiteTabs()
    frame:Hide()
    self:ShowPage("General")
end

function Lib:StripSettingsSuiteTabs()
    local frame = self.frame
    if not frame then
        return
    end
    local holder = frame._xiusSuiteTabs
    if holder then
        if holder.Hide then
            holder:Hide()
        end
        if holder.SetParent then
            holder:SetParent(nil)
        end
        frame._xiusSuiteTabs = nil
    end
    local header = frame._xiusMapLootTabs
    if header then
        if header.Hide then
            header:Hide()
        end
        if header.SetParent then
            header:SetParent(nil)
        end
        frame._xiusMapLootTabs = nil
    end
end

function Lib:OpenStandalone(page, subTab)
    self:CreateWindow()
    self:StripSettingsSuiteTabs()
    local frame = self.frame
    if frame then
        -- Keep the settings window independent of WorldMapFrame.
        if frame.GetParent and frame:GetParent() ~= UIParent then
            frame:SetParent(UIParent)
            self:RestoreWindow()
        end
        if frame.SetMovable then
            frame:SetMovable(true)
        end
        if frame.SetResizable then
            frame:SetResizable(true)
        end
        if frame.XiusCoreClose then
            frame.XiusCoreClose:SetAlpha(1)
            frame.XiusCoreClose:EnableMouse(true)
            frame.XiusCoreClose:Show()
        end
        if frame._xiusResizeGrip then
            frame._xiusResizeGrip:Show()
        end
        PlaceWindowTitle(frame)
        if self.unlockButton then
            self.unlockButton:ClearAllPoints()
            self.unlockButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -34)
        end
        if self.search then
            self.search:ClearAllPoints()
            self.search:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -34)
        end
        if frame._xiusHeaderLine then
            frame._xiusHeaderLine:ClearAllPoints()
            frame._xiusHeaderLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -62)
            frame._xiusHeaderLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -62)
        end
        if self.inset then
            self.inset:ClearAllPoints()
            self.inset:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET_LEFT, INSET_TOP)
            self.inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", INSET_RIGHT, INSET_BOTTOM)
        end
        self:AnchorSidebar()
    end
    if self:UsesCoreWindow() then
        self.mode = "modules"
        if frame then
            local targetPage = page or self.page or "General"
            self._openingPage = true
            frame:Show()
            self._openingPage = false
            self:ShowPage(targetPage, subTab)
        end
        return
    end
    self.mode = "modules"
    if not frame then
        return
    end
    if XiusUI and XiusUI.ProfileMode then
        self.profileMode = XiusUI:ProfileMode()
        self:RefreshFooter()
    end
    local targetPage = page or self.page or "General"
    self._openingPage = true
    frame:Show()
    self._openingPage = false
    self:ShowPage(targetPage, subTab)
end

-- Xius Core settings stay in their own window. Map embedding is not used.

---------------------------------------------------------------------------
-- Shared Right-Side Vertical Icon Suite Tabs (Guild/Spellbook Style)
---------------------------------------------------------------------------

local SUITE_TABS = {
    {
        id = "map",
        title = "Xius Maps",
        tip = "Open World Map",
        icon = "Interface\\Icons\\INV_Misc_Map_01",
    },
    {
        id = "loot",
        title = "Xius Dungeons",
        tip = "Open dungeon maps and loot",
        icon = "Interface\\Icons\\INV_Misc_Key_04",
    },
    {
        id = "core",
        title = "Xius Core",
        tip = "Open Xius Core Options",
        icon = "Interface\\Icons\\INV_Misc_Gear_01",
    },
}

function Lib:AttachSuiteSideTabs(parentFrame, activeId, opts)
    if type(parentFrame) ~= "table" or not parentFrame.CreateTexture then
        return nil
    end
    -- Suite tabs belong on WorldMapFrame. Never hang them off the standalone Core window.
    if parentFrame == self.frame then
        self:StripSettingsSuiteTabs()
        return nil
    end
    local parentName = parentFrame.GetName and parentFrame:GetName()
    if parentName == "XiusUISettingsLibFrame" then
        self:StripSettingsSuiteTabs()
        return nil
    end
    opts = type(opts) == "table" and opts or {}
    local holder = parentFrame._xiusSuiteTabs
    if holder then
        holder._opts = opts
        holder._activeId = activeId
        if holder.Refresh then
            holder:Refresh()
        end
        return holder
    end

    local tabAtlasInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-sidetab") or nil
    local useNativeSideTab = tabAtlasInfo ~= nil
    local tabW = useNativeSideTab and (tabAtlasInfo.width or 48) or 36
    local tabH = useNativeSideTab and math.max(32, (tabAtlasInfo.height or 55) - 5) or 34
    local tabStepGap = useNativeSideTab and 0 or 2

    holder = CreateFrame("Frame", nil, parentFrame)
    holder:SetSize(tabW, (#SUITE_TABS * tabH) + ((#SUITE_TABS - 1) * tabStepGap))
    holder:SetPoint("TOPLEFT", parentFrame, "TOPRIGHT", opts.xOffset or -2, opts.yOffset or -58)
    holder:SetFrameLevel((parentFrame:GetFrameLevel() or 1) + 15)
    holder._opts = opts
    holder._activeId = activeId
    holder.buttons = {}

    local function StyleTab(btn, isActive)
        if btn._nativeTab then
            if btn._selectedTex then
                btn._selectedTex:SetShown(isActive)
            end
            if btn._bg then
                if isActive then
                    btn._bg:SetVertexColor(1, 1, 1, 1)
                else
                    btn._bg:SetVertexColor(0.80, 0.80, 0.84, 0.96)
                end
            end
            if btn._icon then
                if isActive then
                    btn._icon:SetVertexColor(1, 1, 1, 1)
                else
                    btn._icon:SetVertexColor(0.90, 0.90, 0.92, 1)
                end
            end
            return
        end

        local classic = Lib:IsClassicTheme()
        if btn._bg then
            if isActive then
                ThemePaintTex(btn._bg, 0.14, 0.12, 0.08, 0.96)
            else
                ThemePaintTex(btn._bg, 0.06, 0.06, 0.08, 0.90)
            end
        end
        local br, bg, bb, ba
        if isActive then
            br, bg, bb, ba = GOLD[1], GOLD[2], GOLD[3], 0.98
        elseif classic then
            br, bg, bb, ba = CLASSIC_BORDER[1], CLASSIC_BORDER[2], CLASSIC_BORDER[3], 0.80
        else
            br, bg, bb, ba = MODERN_WINDOW_BORDER[1], MODERN_WINDOW_BORDER[2], MODERN_WINDOW_BORDER[3], 0.90
        end
        if btn._edges then
            for _, edge in pairs(btn._edges) do
                ThemePaintTex(edge, br, bg, bb, ba)
            end
        end
        if btn._activeMark then
            btn._activeMark:SetShown(isActive)
        end
    end

    local prevBtn = nil
    for i = 1, #SUITE_TABS do
        local def = SUITE_TABS[i]
        local btn = CreateFrame("Button", nil, holder)
        btn:SetSize(tabW, tabH)
        if prevBtn then
            btn:SetPoint("TOPLEFT", prevBtn, "BOTTOMLEFT", 0, -tabStepGap)
        else
            btn:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
        end
        btn:RegisterForClicks("LeftButtonUp")
        btn._tabId = def.id
        btn._nativeTab = useNativeSideTab

        if useNativeSideTab then
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetPoint("CENTER", btn, "CENTER", 0, 0)
            bg:SetAtlas("common-sidetab", true)
            btn._bg = bg

            local icon = btn:CreateTexture(nil, "ARTWORK")
            icon:SetSize(50, 50)
            icon:SetPoint("CENTER", btn, "CENTER", -4, 0)
            icon:SetTexture(def.icon)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn._icon = icon

            if btn.CreateMaskTexture and icon.AddMaskTexture then
                local mask = btn:CreateMaskTexture()
                mask:SetPoint("CENTER", btn, "CENTER", 0, 0)
                mask:SetAtlas("common-sidetab-mask", true)
                icon:AddMaskTexture(mask)
                btn._mask = mask
            end

            local selectedTex = btn:CreateTexture(nil, "OVERLAY")
            selectedTex:SetPoint("CENTER", btn, "CENTER", 0, 0)
            selectedTex:SetAtlas("common-sidetab-selected", true)
            selectedTex:Hide()
            btn._selectedTex = selectedTex

            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetPoint("CENTER", btn, "CENTER", 0, 0)
            hl:SetAtlas("common-sidetab-hover", true)
            hl:SetBlendMode("ADD")
            hl:SetAlpha(0.75)
            btn._hl = hl
        else
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            btn._bg = bg

            local edges = {}
            local topE = btn:CreateTexture(nil, "BORDER")
            topE:SetPoint("TOPLEFT") topE:SetPoint("TOPRIGHT") topE:SetHeight(1)
            edges.top = topE
            local botE = btn:CreateTexture(nil, "BORDER")
            botE:SetPoint("BOTTOMLEFT") botE:SetPoint("BOTTOMRIGHT") botE:SetHeight(1)
            edges.bottom = botE
            local rightE = btn:CreateTexture(nil, "BORDER")
            rightE:SetPoint("TOPRIGHT") rightE:SetPoint("BOTTOMRIGHT") rightE:SetWidth(1)
            edges.right = rightE
            local leftE = btn:CreateTexture(nil, "BORDER")
            leftE:SetPoint("TOPLEFT") leftE:SetPoint("BOTTOMLEFT") leftE:SetWidth(1)
            edges.left = leftE
            btn._edges = edges

            local mark = btn:CreateTexture(nil, "OVERLAY")
            mark:SetWidth(3)
            mark:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, -1)
            mark:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 1)
            ThemePaintTex(mark, GOLD[1], GOLD[2], GOLD[3], 1)
            mark:Hide()
            btn._activeMark = mark

            local icon = btn:CreateTexture(nil, "ARTWORK")
            icon:SetSize(28, 28)
            icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
            icon:SetTexture(def.icon)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn._icon = icon

            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(icon)
            hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
            hl:SetBlendMode("ADD")
        end

        btn:SetScript("OnEnter", function(self)
            if self._nativeTab and self._icon then
                self._icon:SetVertexColor(1, 1, 1, 1)
            end
            if not GameTooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT", -4, -4)
            GameTooltip:SetText(def.title, GOLD[1], GOLD[2], GOLD[3])
            local tipText = def.tip
            if def.id == "core" and holder._opts and holder._opts.corePage then
                tipText = "Open Xius Core (" .. tostring(holder._opts.corePage) .. ")"
            elseif def.id == "loot" and holder._opts and holder._opts.lootTip then
                tipText = holder._opts.lootTip
            end
            GameTooltip:AddLine(tipText, 0.90, 0.90, 0.90)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function(self)
            if self._nativeTab and self._icon and self._tabId ~= holder._activeId then
                self._icon:SetVertexColor(0.90, 0.90, 0.92, 1)
            end
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        btn:SetScript("OnClick", function()
            local o = holder._opts or {}
            if def.id == "map" then
                if type(o.onMap) == "function" then
                    pcall(o.onMap)
                elseif WorldMapFrame and not (InCombatLockdown and InCombatLockdown()) then
                    if not WorldMapFrame:IsShown() then
                        if type(_G.ToggleWorldMap) == "function" then
                            pcall(_G.ToggleWorldMap)
                        else
                            pcall(WorldMapFrame.Show, WorldMapFrame)
                        end
                    end
                end
            elseif def.id == "loot" then
                if type(o.onLoot) == "function" then
                    pcall(o.onLoot)
                else
                    if WorldMapFrame and not WorldMapFrame:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
                        if type(_G.ToggleWorldMap) == "function" then
                            pcall(_G.ToggleWorldMap)
                        elseif WorldMapFrame.Show then
                            pcall(WorldMapFrame.Show, WorldMapFrame)
                        end
                    end
                    local mapFrame = WorldMapFrame
                    local openDungeons = mapFrame and mapFrame["_xiusShowDungeons"]
                    if type(openDungeons) == "function" then
                        pcall(openDungeons)
                    end
                end
            elseif def.id == "core" then
                if type(o.onCore) == "function" then
                    pcall(o.onCore)
                else
                    Lib:Open(o.corePage or "General")
                end
            end
        end)

        holder.buttons[i] = btn
        prevBtn = btn
    end

    function holder:Refresh()
        for i = 1, #self.buttons do
            local b = self.buttons[i]
            StyleTab(b, b._tabId == self._activeId)
        end
    end

    holder:Refresh()
    parentFrame._xiusSuiteTabs = holder
    self:RegisterThemeCallback("SuiteSideTabs_" .. tostring(parentFrame:GetName() or activeId), function()
        if holder and holder.Refresh then
            holder:Refresh()
        end
    end)
    return holder
end

if not Lib._loadedNote then
    Lib._loadedNote = true
end
