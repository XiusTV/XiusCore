local addonName, ns = ...

--[[
    Authentic Blizzard Default UI styling & shared widget factories (XiusCore.UI / XiusUI.Media)
    shared across all Xius addons for WoW: Forever and Modern clients.
]]

local type = type
local pcall = pcall
local tostring = tostring
local math_max = math.max
local math_floor = math.floor

local Media = {}
XiusUI.Media = Media

Media.bg = { 0.06, 0.06, 0.08, 0.84 }
Media.hudBg = { 0.06, 0.06, 0.08, 0.82 }
Media.border = { 1.0, 0.82, 0.35, 0.95 }
Media.borderDim = { 0.72, 0.58, 0.24, 0.85 }
Media.sidebar = { 0.06, 0.06, 0.08, 0.84 }
Media.panel = { 0.06, 0.06, 0.08, 0.82 }
Media.raised = { 0.11, 0.10, 0.09, 0.85 }
Media.headerBar = { 0.09, 0.08, 0.07, 0.85 }
Media.menuBg = { 0.06, 0.06, 0.08, 0.92 }
Media.menuBorder = { 1.0, 0.82, 0.35, 0.95 }
Media.text = { 1, 1, 1, 1 }
Media.muted = { 0.50, 0.50, 0.50, 1 }
Media.accent = { 1.0, 0.82, 0.0, 1 }
Media.hover = { 1.0, 0.92, 0.45, 1 }
Media.SPACING = {
    row = 4,
    section = 8,
    sectionTop = 12,
    outer = 16,
    gutter = 16,
}
Media.DENSITY = {
    toggle = 24,
    control = 26,
    slider = 28,
    list = 16,
}

function Media:GetTheme()
    if _G.XiusCore and type(_G.XiusCore.GetActiveStyle) == "function" then
        return _G.XiusCore:GetActiveStyle()
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.GetTheme then
        return lib:GetTheme()
    end
    local db = type(XiusCoreDB) == "table" and XiusCoreDB or nil
    local general = db and type(db.general) == "table" and db.general or nil
    if general and (general.uiTheme == "classic_2005" or general.uiTheme == "blizzard_classic") then
        return "classic_2005"
    end
    if general and general.uiTheme == "modern_dark" then
        return "modern_dark"
    end
    return "blizzard_modern"
end

function Media:ApplyFrameTheme(frame, role, opts)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyFrameTheme then
        return lib:ApplyFrameTheme(frame, role, opts)
    end
    return false
end

function Media:ApplyTheme(frame, role, alphaOverride)
    return self:ApplyFrameTheme(frame, role, alphaOverride)
end

function Media:ApplyStatusBarTheme(bar)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyStatusBarTheme then
        return lib:ApplyStatusBarTheme(bar)
    end
    return false
end

function Media:ApplyDividerTheme(tex)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyDividerTheme then
        return lib:ApplyDividerTheme(tex)
    end
    return false
end

function Media:ApplySlotTheme(button)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplySlotTheme then
        return lib:ApplySlotTheme(button)
    end
    return false
end

function Media:RegisterThemeCallback(keyOrFn, maybeFn)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.RegisterThemeCallback then
        lib:RegisterThemeCallback(keyOrFn, maybeFn)
    end
end

function Media:GetClassColor(fallbackR, fallbackG, fallbackB)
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
    return fallbackR or 1.0, fallbackG or 0.82, fallbackB or 0.0
end

function Media:ApplyClassBorder(frame, alpha)
    if type(frame) ~= "table" then
        return false
    end
    local r, g, b = self:GetClassColor()
    local a = alpha or 0.90
    if frame.SetBackdropBorderColor then
        pcall(frame.SetBackdropBorderColor, frame, r, g, b, a)
        return true
    end
    if frame._xiusEdges then
        local e = frame._xiusEdges
        if e.top then e.top:SetVertexColor(r, g, b, a) end
        if e.bottom then e.bottom:SetVertexColor(r, g, b, a) end
        if e.left then e.left:SetVertexColor(r, g, b, a) end
        if e.right then e.right:SetVertexColor(r, g, b, a) end
        return true
    end
    return false
end

function Media:AddTitleAccent(frame, height, topOffset)
    if type(frame) ~= "table" or not frame.CreateTexture then
        return nil
    end
    local bar = frame._xiusTitleAccent
    if not bar then
        bar = frame:CreateTexture(nil, "OVERLAY")
        bar:SetTexture(self.white)
        frame._xiusTitleAccent = bar
    end
    local r, g, b = self:GetClassColor()
    bar:SetHeight(height or 2)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -(topOffset or 24))
    bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -(topOffset or 24))
    bar:SetVertexColor(r, g, b, 0.85)
    return bar
end
Media.white = "Interface\\Buttons\\WHITE8X8"
Media.statusBar = "Interface\\TargetingFrame\\UI-StatusBar"
Media.dialogBg = "Interface\\DialogFrame\\UI-DialogBox-Background"
Media.dialogBorder = "Interface\\DialogFrame\\UI-DialogBox-Border"
Media.tooltipBorder = "Interface\\Tooltips\\UI-Tooltip-Border"
Media.font = "Fonts\\FRIZQT__.TTF"

Media.backdrop = {
    bgFile = Media.dialogBg,
    edgeFile = Media.tooltipBorder,
    tile = true,
    tileSize = 32,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

Media.dialogBackdrop = {
    bgFile = Media.dialogBg,
    edgeFile = Media.dialogBorder,
    tile = true,
    tileSize = 32,
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

Media.hudBackdrop10 = {
    bgFile = Media.white,
    edgeFile = Media.tooltipBorder,
    tile = false,
    edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

Media.hudBackdrop12 = {
    bgFile = Media.white,
    edgeFile = Media.tooltipBorder,
    tile = false,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function Media:Template()
    if BackdropTemplateMixin then
        return "BackdropTemplate"
    end
    return nil
end

function Media:ApplyAccent(r, g, b)
    self.accent[1] = r
    self.accent[2] = g
    self.accent[3] = b
    self.accent[4] = 1
end

local function FontApplied(fs)
    if not fs or not fs.GetFont then
        return false
    end
    local ok, face = pcall(fs.GetFont, fs)
    return ok and type(face) == "string" and face ~= ""
end

local function TryFace(fs, face, size, flags)
    if type(face) ~= "string" or face == "" then
        return false
    end
    local ok = pcall(fs.SetFont, fs, face, size, flags or "")
    if ok and FontApplied(fs) then
        return true
    end
    ok = pcall(fs.SetFont, fs, face, size, "OUTLINE")
    return ok and FontApplied(fs)
end

local fontFaces

local function FontFaces()
    if fontFaces then
        return fontFaces
    end
    fontFaces = {
        "Fonts\\FRIZQT__.TTF",
        Media.font,
    }
    if type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT ~= "" then
        fontFaces[#fontFaces + 1] = STANDARD_TEXT_FONT
    end
    local fontObject = GameFontHighlight or GameFontNormal or GameFontDisable
    if fontObject and fontObject.GetFont then
        local ok, face = pcall(fontObject.GetFont, fontObject)
        if ok and type(face) == "string" and face ~= "" then
            fontFaces[#fontFaces + 1] = face
        end
    end
    return fontFaces
end

function Media:Font(fs, size, color, flags)
    if not fs then
        return
    end
    local sizeN = size or 12
    local faces = FontFaces()
    local applied = false
    for i = 1, #faces do
        if TryFace(fs, faces[i], sizeN, flags) then
            applied = true
            break
        end
    end
    local fontObject = GameFontHighlight or GameFontNormal or GameFontDisable
    if not applied and fs.SetFontObject and fontObject then
        pcall(fs.SetFontObject, fs, fontObject)
        if fontObject.GetFont then
            local ok, face, _, objFlags = pcall(fontObject.GetFont, fontObject)
            if ok then
                TryFace(fs, face, sizeN, objFlags)
            end
        end
    end
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 1)
    pcall(fs.SetShadowOffset, fs, 1, -1)
    local tint = color or self.text
    pcall(fs.SetTextColor, fs, tint[1], tint[2], tint[3], tint[4] or 1)
end

local function EnsureEdges(frame)
    if frame._xiusEdges then
        return frame._xiusEdges
    end
    local edges = {}
    local names = { "top", "bottom", "left", "right" }
    for i = 1, 4 do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetTexture(Media.white)
        edges[names[i]] = line
    end
    edges.top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.top:SetHeight(1)
    edges.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    edges.bottom:SetHeight(1)
    edges.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    edges.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    edges.left:SetWidth(1)
    edges.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    edges.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    edges.right:SetWidth(1)
    frame._xiusEdges = edges
    return edges
end

function Media:Paint(frame, bg, border)
    if not frame then
        return
    end
    local fill = bg or self.bg
    local edge = border
    if not edge then
        edge = { 0.29, 0.29, 0.31, 0.95 }
    end
    local canSkin = true
    if XiusUI.UI and XiusUI.UI.CanSkin then
        canSkin = XiusUI.UI.CanSkin(frame) and true or false
    elseif XiusCore and XiusCore.CanSkinFrame then
        canSkin = XiusCore:CanSkinFrame(frame) and true or false
    end
    -- Prefer texture edges when the frame cannot be safely backdropped (secret width / GameTooltip).
    if canSkin and frame.SetBackdrop then
        if XiusUI.UI and XiusUI.UI.GuardBackdrop then
            XiusUI.UI.GuardBackdrop(frame)
        end
        frame:SetBackdrop(self.backdrop)
        frame:SetBackdropColor(fill[1], fill[2], fill[3], fill[4] or 1)
        frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1)
        return
    end
    if not frame._xiusBg then
        local tex = frame:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints()
        tex:SetTexture(self.white)
        frame._xiusBg = tex
    end
    frame._xiusBg:SetVertexColor(fill[1], fill[2], fill[3], fill[4] or 1)
    local edges = EnsureEdges(frame)
    edges.top:SetVertexColor(edge[1], edge[2], edge[3], edge[4] or 1)
    edges.bottom:SetVertexColor(edge[1], edge[2], edge[3], edge[4] or 1)
    edges.left:SetVertexColor(edge[1], edge[2], edge[3], edge[4] or 1)
    edges.right:SetVertexColor(edge[1], edge[2], edge[3], edge[4] or 1)
end

function Media:Solid(parent, layer, r, g, b, a)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    tex:SetTexture(self.white)
    tex:SetVertexColor(r, g, b, a or 1)
    return tex
end

----------------------------------------------------------------------
-- Centralized Blizzard Default UI Chrome & Widget Factories (XiusCore.UI)
----------------------------------------------------------------------

local UI = XiusUI.UI or {}
XiusUI.UI = UI
ns.UI = UI

UI.STATUSBAR = Media.statusBar
UI.DIALOG_BG = Media.dialogBg
UI.DIALOG_BORDER = Media.dialogBorder
UI.TOOLTIP_BORDER = Media.tooltipBorder
UI.HUD_BG = Media.hudBg
UI.GOLD_BORDER = Media.border
UI.GOLD_DIM = Media.borderDim
UI.GOLD_TEXT = Media.accent
UI.SPACING = Media.SPACING
UI.DENSITY = Media.DENSITY

function UI.GetTheme()
    return Media:GetTheme()
end

function UI.ApplyFrameTheme(frame, role, opts)
    return Media:ApplyFrameTheme(frame, role, opts)
end

function UI.ApplyTheme(frame, role, alphaOverride)
    return Media:ApplyFrameTheme(frame, role, alphaOverride)
end

function UI.ApplyStatusBarTheme(bar)
    return Media:ApplyStatusBarTheme(bar)
end

function UI.ApplyDividerTheme(tex)
    return Media:ApplyDividerTheme(tex)
end

function UI.ApplySlotTheme(button)
    return Media:ApplySlotTheme(button)
end

function UI.RegisterThemeCallback(keyOrFn, maybeFn)
    Media:RegisterThemeCallback(keyOrFn, maybeFn)
end

function UI.GetClassColor(fallbackR, fallbackG, fallbackB)
    return Media:GetClassColor(fallbackR, fallbackG, fallbackB)
end

function UI.ApplyClassBorder(frame, alpha)
    return Media:ApplyClassBorder(frame, alpha)
end

function UI.AddTitleAccent(frame, height, topOffset)
    return Media:AddTitleAccent(frame, height, topOffset)
end

-- Backdrops go only on plain addon frames with readable sizes. GameTooltip,
-- protected frames, and secret-sized widgets are refused so Blizzard's
-- BackdropTemplateMixin never does size math on a secret width.
local function HasSecretMetric(frame)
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

function UI.GuardBackdrop(frame)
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
            if HasSecretMetric(self) then
                return
            end
            return origSetup(self, ...)
        end
    end
    if type(frame.OnBackdropSizeChanged) == "function" then
        local origSize = frame.OnBackdropSizeChanged
        frame.OnBackdropSizeChanged = function(self, ...)
            if HasSecretMetric(self) then
                return
            end
            return origSize(self, ...)
        end
    end
    return frame
end

function UI.CanSkin(frame)
    if type(frame) ~= "table" then
        return false
    end
    if XiusCore and XiusCore.CanSkinFrame then
        return XiusCore:CanSkinFrame(frame)
    end
    if frame.GetObjectType then
        local ok, kind = pcall(frame.GetObjectType, frame)
        if not ok or kind == "GameTooltip" then
            return false
        end
    end
    return true
end

function UI.ApplyDialogBackdrop(frame, useDialogBorder, alpha)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyTheme then
        return lib:ApplyTheme(frame, "dialog", alpha)
    end
    local edge = { 0.29, 0.29, 0.31, 0.95 }
    if not UI.CanSkin(frame) or not frame.SetBackdrop then
        Media:Paint(frame, { 0.06, 0.06, 0.08, alpha or 0.84 }, edge)
        return false
    end
    UI.GuardBackdrop(frame)
    local bd = useDialogBorder and Media.dialogBackdrop or Media.backdrop
    frame:SetBackdrop(bd)
    frame:SetBackdropColor(0.06, 0.06, 0.08, alpha or 0.84)
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
    return true
end

function UI.ApplyHudBackdrop(frame, edgeSize, bgAlpha, borderColor)
    if not borderColor then
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if lib and lib.ApplyTheme then
            return lib:ApplyTheme(frame, "hud", bgAlpha)
        end
    end
    local bc = borderColor
    if not bc then
        bc = { 0.29, 0.29, 0.31, 0.95 }
    end
    if not UI.CanSkin(frame) or not frame.SetBackdrop then
        Media:Paint(frame, { 0.06, 0.06, 0.08, bgAlpha or 0.82 }, bc)
        return false
    end
    UI.GuardBackdrop(frame)
    local bd = (edgeSize and edgeSize <= 10) and Media.hudBackdrop10 or Media.hudBackdrop12
    frame:SetBackdrop(bd)
    frame:SetBackdropColor(0.06, 0.06, 0.08, bgAlpha or 0.82)
    frame:SetBackdropBorderColor(bc[1], bc[2], bc[3], bc[4] or 0.90)
    return true
end

function UI.StyleStatusBar(bar, r, g, b, a)
    if not bar then
        return bar
    end
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ApplyStatusBarTheme then
        lib:ApplyStatusBarTheme(bar)
    elseif bar.SetStatusBarTexture then
        bar:SetStatusBarTexture(Media.statusBar)
    elseif bar.SetTexture then
        bar:SetTexture(Media.statusBar)
    end
    if r and g and b then
        if bar.SetStatusBarColor then
            bar:SetStatusBarColor(r, g, b, a or 1)
        elseif bar.SetVertexColor then
            bar:SetVertexColor(r, g, b, a or 1)
        end
    end
    return bar
end

function UI.StyleHudText(fs, fontObj, size, r, g, b)
    if not fs then
        return fs
    end
    local fo = fontObj or GameFontHighlightSmall or NumberFontNormal
    if fo and fs.SetFontObject then
        pcall(fs.SetFontObject, fs, fo)
    end
    if size and fs.GetFont and fs.SetFont then
        local ok, face, _, flags = pcall(fs.GetFont, fs)
        if ok and type(face) == "string" and face ~= "" then
            pcall(fs.SetFont, fs, face, size, flags or "")
        end
    end
    if fs.SetShadowColor then
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 1)
    end
    if fs.SetShadowOffset then
        pcall(fs.SetShadowOffset, fs, 1, -1)
    end
    if r and g and b and fs.SetTextColor then
        pcall(fs.SetTextColor, fs, r, g, b, 1)
    end
    return fs
end

function UI.CreateButton(parent, text, width, height, onClick)
    local btn
    local ok = pcall(function()
        btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    end)
    if not ok or not btn then
        btn = CreateFrame("Button", nil, parent)
        if btn.SetNormalTexture then
            btn:SetNormalTexture("Interface\\Buttons\\UI-Panel-Button-Up")
            btn:SetPushedTexture("Interface\\Buttons\\UI-Panel-Button-Down")
            btn:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight", "ADD")
            btn:SetDisabledTexture("Interface\\Buttons\\UI-Panel-Button-Disabled")
        end
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("CENTER", 0, 0)
        btn:SetFontString(fs)
    end
    btn:SetSize(width or 110, height or 22)
    if text ~= nil and btn.SetText then
        btn:SetText(tostring(text))
    end
    local fs = (btn.GetFontString and btn:GetFontString()) or btn.Text
    if fs then
        if fs.SetShadowColor then pcall(fs.SetShadowColor, fs, 0, 0, 0, 1) end
        if fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
    end
    if type(onClick) == "function" then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function UI.CreateCloseButton(parent, onClick)
    local btn
    local ok = pcall(function()
        btn = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    end)
    if not ok or not btn then
        btn = UI.CreateButton(parent, "X", 22, 22, onClick)
    elseif type(onClick) == "function" then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function UI.CreateCheckbox(parent, label)
    local box
    local ok = pcall(function()
        box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    end)
    if not ok or not box then
        box = CreateFrame("CheckButton", nil, parent)
    end
    box:SetSize(24, 24)
    local lbl = box.Text or box.text
    if lbl and label then
        lbl:SetText(tostring(label))
    end
    return box
end

function UI.CreateSlider(parent, minV, maxV, step)
    local slider
    local ok = pcall(function()
        slider = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
    end)
    if not ok or not slider then
        slider = CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        slider:SetOrientation("HORIZONTAL")
        slider:SetSize(140, 17)
        UI.GuardBackdrop(slider)
        if UI.CanSkin(slider) and slider.SetBackdrop then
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
    slider:SetSize(140, 17)
    slider:SetMinMaxValues(minV or 0, maxV or 100)
    if slider.SetValueStep then
        pcall(slider.SetValueStep, slider, step or 1)
    end
    if slider.SetObeyStepOnDrag then
        pcall(slider.SetObeyStepOnDrag, slider, true)
    end
    return slider
end

function UI.CreateDropdownBox(parent, width, height)
    local btn = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    btn:SetSize(width or 180, height or 24)
    UI.GuardBackdrop(btn)
    UI.ApplyDialogBackdrop(btn, false, 0.94)
    local caption = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("LEFT", btn, "LEFT", 8, 0)
    caption:SetPoint("RIGHT", btn, "RIGHT", -24, 0)
    caption:SetJustifyH("LEFT")
    caption:SetWordWrap(false)
    UI.StyleHudText(caption, GameFontHighlightSmall, 11, 0.95, 0.95, 0.95)
    btn.caption = caption

    local arrow = btn:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(18, 18)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    btn.arrow = arrow

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(arrow)
    hl:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
    hl:SetBlendMode("ADD")
    return btn
end

function UI.StyleNavTab(btn, active, hovered)
    if not btn then
        return
    end
    if not btn._xiusTabStyled then
        btn._xiusTabStyled = true
        UI.ApplyHudBackdrop(btn, 10, 0.88, Media.borderDim)
        local mark = btn:CreateTexture(nil, "OVERLAY")
        mark:SetHeight(2)
        mark:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 3, 2)
        mark:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 2)
        mark:SetTexture(Media.white)
        mark:SetVertexColor(1.0, 0.82, 0.0, 1.0)
        mark:Hide()
        btn._xiusTabMark = mark
    end
    local fs = (btn.GetFontString and btn:GetFontString()) or btn.Label or btn.Text or btn.label
    if active then
        if btn.SetBackdropColor then btn:SetBackdropColor(0.18, 0.14, 0.06, 0.96) end
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(1.0, 0.82, 0.20, 1.0) end
        if btn._xiusTabMark then btn._xiusTabMark:Show() end
        if fs then UI.StyleHudText(fs, GameFontNormalSmall, nil, 1.0, 0.82, 0.0) end
    elseif hovered then
        if btn.SetBackdropColor then btn:SetBackdropColor(0.12, 0.11, 0.09, 0.95) end
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.92, 0.76, 0.30, 0.95) end
        if btn._xiusTabMark then btn._xiusTabMark:Hide() end
        if fs then UI.StyleHudText(fs, GameFontNormalSmall, nil, 1.0, 0.95, 0.72) end
    else
        if btn.SetBackdropColor then btn:SetBackdropColor(0.05, 0.05, 0.07, 0.86) end
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.55, 0.44, 0.18, 0.75) end
        if btn._xiusTabMark then btn._xiusTabMark:Hide() end
        if fs then UI.StyleHudText(fs, GameFontNormalSmall, nil, 0.85, 0.85, 0.88) end
    end
end

function UI.AddSectionHeader(parent, text, yOffset)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, yOffset or -8)
    fs:SetText(tostring(text or ""))
    fs:SetTextColor(1.0, 0.82, 0.0, 1)
    if fs.SetShadowColor then pcall(fs.SetShadowColor, fs, 0, 0, 0, 1) end
    if fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
    line:SetPoint("RIGHT", parent, "RIGHT", -12, 0)
    line:SetTexture(Media.white)
    line:SetVertexColor(0.75, 0.60, 0.22, 0.65)
    return fs, line
end

function UI.ShowTooltip(owner, anchor, title, body)
    if not owner or not GameTooltip then
        return
    end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if title and title ~= "" then
        GameTooltip:SetText(tostring(title), 1.0, 0.82, 0.0)
    end
    if type(body) == "table" then
        for i = 1, #body do
            local line = body[i]
            if type(line) == "string" and line ~= "" then
                GameTooltip:AddLine(line, 0.92, 0.92, 0.92, true)
            end
        end
    elseif type(body) == "string" and body ~= "" then
        for line in body:gmatch("([^\n]+)") do
            GameTooltip:AddLine(line, 0.92, 0.92, 0.92, true)
        end
    end
    if XiusCore and XiusCore.SafeTooltipShow then
        XiusCore:SafeTooltipShow(GameTooltip)
    elseif not (XiusCore and XiusCore.TooltipHasSecrets and XiusCore:TooltipHasSecrets(GameTooltip)) then
        pcall(GameTooltip.Show, GameTooltip)
    end
end

function UI.HideTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end
