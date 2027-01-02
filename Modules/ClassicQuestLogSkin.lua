--[[
    Xius Core — Live 3-Theme Skinning for Classic Quest Log
    Skins XiusMapsClassicQuestLogFrame (and Blizzard QuestLogFrame if present)
    using XiusCore's centralized 3-theme engine (blizzard_modern / classic_2005 /
    modern_dark) with zero /reload required.
    - Non-destructive: preserves original textures/colors in weak-keyed side tables
    - Combat-safe (defers to PLAYER_REGEN_ENABLED), secret-safe, zero _G pollution
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local setmetatable = setmetatable

local CreateFrame = CreateFrame

local Skin = {}
ns.ClassicQuestLogSkin = Skin
if _G.XiusCore then
    _G.XiusCore.ClassicQuestLogSkin = Skin
end

local FLAT_TEX = "Interface\\Buttons\\WHITE8X8"
local TOOLTIP_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"

-- Weak-keyed side tables: zero custom keys written onto external/Blizzard frames
local hookedFrames = setmetatable({}, { __mode = "k" })
local frameChrome = setmetatable({}, { __mode = "k" })
local closeChrome = setmetatable({}, { __mode = "k" })
local origRegionShown = setmetatable({}, { __mode = "k" })

local themeRegistered = false
local selectHooked = false
local pendingApply = false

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

local function PaintTex(tex, r, g, b, a)
    if type(tex) ~= "table" then
        return
    end
    if type(tex.SetColorTexture) == "function" then
        pcall(tex.SetColorTexture, tex, r, g, b, a or 1)
    elseif type(tex.SetTexture) == "function" then
        pcall(tex.SetTexture, tex, FLAT_TEX)
        if type(tex.SetVertexColor) == "function" then
            pcall(tex.SetVertexColor, tex, r, g, b, a or 1)
        end
    end
end

local function SaveAndSetRegionShown(reg, shown)
    if type(reg) ~= "table" or IsSecret(reg) then
        return
    end
    if origRegionShown[reg] == nil and type(reg.IsShown) == "function" then
        local ok, sh = pcall(reg.IsShown, reg)
        origRegionShown[reg] = (ok and not IsSecret(sh) and sh == true) and true or false
    end
    if shown then
        if origRegionShown[reg] ~= false then
            if type(reg.Show) == "function" then pcall(reg.Show, reg) end
            if type(reg.SetAlpha) == "function" then pcall(reg.SetAlpha, reg, 1) end
        end
    else
        if type(reg.Hide) == "function" then pcall(reg.Hide, reg) end
    end
end

local function EnsureOuterChrome(frame)
    local ch = frameChrome[frame]
    if ch then
        return ch
    end
    if type(frame.CreateTexture) ~= "function" then
        return nil
    end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    if bg then
        pcall(bg.SetPoint, bg, "TOPLEFT", frame, "TOPLEFT", 1, -1)
        pcall(bg.SetPoint, bg, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
        pcall(bg.Hide, bg)
    end
    local headerBg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    if headerBg then
        pcall(headerBg.SetPoint, headerBg, "TOPLEFT", frame, "TOPLEFT", 1, -1)
        pcall(headerBg.SetPoint, headerBg, "TOPRIGHT", frame, "TOPRIGHT", -1, -1)
        pcall(headerBg.SetHeight, headerBg, 28)
        pcall(headerBg.Hide, headerBg)
    end
    local headerRule = frame:CreateTexture(nil, "BORDER", nil, 2)
    if headerRule then
        pcall(headerRule.SetPoint, headerRule, "BOTTOMLEFT", headerBg or frame, "BOTTOMLEFT", 0, 0)
        pcall(headerRule.SetPoint, headerRule, "BOTTOMRIGHT", headerBg or frame, "BOTTOMRIGHT", 0, 0)
        pcall(headerRule.SetHeight, headerRule, 1)
        pcall(headerRule.Hide, headerRule)
    end
    local edges = {}
    local defs = {
        { "TOPLEFT", "TOPRIGHT", nil, 1 },
        { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1, nil },
        { "TOPRIGHT", "BOTTOMRIGHT", 1, nil },
    }
    for i = 1, 4 do
        local e = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        if e then
            local d = defs[i]
            pcall(e.SetPoint, e, d[1], frame, d[1], 0, 0)
            pcall(e.SetPoint, e, d[2], frame, d[2], 0, 0)
            if d[3] then pcall(e.SetWidth, e, d[3]) end
            if d[4] then pcall(e.SetHeight, e, d[4]) end
            pcall(e.Hide, e)
            edges[#edges + 1] = e
        end
    end
    ch = { bg = bg, headerBg = headerBg, headerRule = headerRule, edges = edges }
    frameChrome[frame] = ch
    return ch
end

local function SkinCloseButton(btn, isDark)
    if type(btn) ~= "table" or IsSecret(btn) then
        return
    end
    local norm = type(btn.GetNormalTexture) == "function" and btn:GetNormalTexture() or nil
    local push = type(btn.GetPushedTexture) == "function" and btn:GetPushedTexture() or nil
    if isDark then
        if norm and norm.SetAlpha then pcall(norm.SetAlpha, norm, 0) end
        if push and push.SetAlpha then pcall(push.SetAlpha, push, 0) end
        local cc = closeChrome[btn]
        if not cc and type(btn.CreateTexture) == "function" then
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            pcall(bg.SetAllPoints, bg, btn)
            PaintTex(bg, 0.118, 0.133, 0.165, 0.96) -- #1E222A
            local xfs = type(btn.CreateFontString) == "function" and btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight") or nil
            if xfs then
                pcall(xfs.SetPoint, xfs, "CENTER", btn, "CENTER", 0, 1)
                pcall(xfs.SetText, xfs, "x")
                pcall(xfs.SetTextColor, xfs, 0.863, 0.886, 0.925, 1) -- #DCE2EC
            end
            cc = { bg = bg, xfs = xfs }
            closeChrome[btn] = cc
        end
        if cc then
            if cc.bg and cc.bg.Show then pcall(cc.bg.Show, cc.bg) end
            if cc.xfs and cc.xfs.Show then pcall(cc.xfs.Show, cc.xfs) end
        end
    else
        if norm and norm.SetAlpha then pcall(norm.SetAlpha, norm, 1) end
        if push and push.SetAlpha then pcall(push.SetAlpha, push, 1) end
        local cc = closeChrome[btn]
        if cc then
            if cc.bg and cc.bg.Hide then pcall(cc.bg.Hide, cc.bg) end
            if cc.xfs and cc.xfs.Hide then pcall(cc.xfs.Hide, cc.xfs) end
        end
    end
end

local function SetRightPaneParchment(rightPane, showParchment)
    if type(rightPane) ~= "table" or type(rightPane.GetRegions) ~= "function" then
        return
    end
    local regions = { pcall(rightPane.GetRegions, rightPane) }
    if not regions[1] then
        return
    end
    for i = 2, #regions do
        local reg = regions[i]
        if type(reg) == "table" and not IsSecret(reg) and type(reg.GetObjectType) == "function" then
            local okT, ot = pcall(reg.GetObjectType, reg)
            if okT and ot == "Texture" and type(reg.GetDrawLayer) == "function" then
                local okL, layer = pcall(reg.GetDrawLayer, reg)
                if okL and layer == "BACKGROUND" then
                    SaveAndSetRegionShown(reg, showParchment)
                end
            end
        end
    end
end

local function ApplyToFrame(frame)
    if type(frame) ~= "table" or IsSecret(frame) then
        return false
    end
    local core = _G.XiusCore
    local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
    if not tok then
        return false
    end

    ---@type any
    local f = frame
    local isDark = tok.isDark and true or false
    local isClassic = tok.isClassic and true or false

    -- 1. Outer frame chrome (PortraitFrameTemplate native chrome vs Modern Dark flat 1px #2A2E37)
    local ch = EnsureOuterChrome(f)
    local nativeKeys = { "NineSlice", "Bg", "PortraitContainer", "TitleBg", "TopTileStreaks" }
    for i = 1, #nativeKeys do
        local reg = f[nativeKeys[i]]
        if reg then
            SaveAndSetRegionShown(reg, not isDark)
        end
    end
    if ch then
        if isDark then
            if ch.bg then
                PaintTex(ch.bg, tok.bgR, tok.bgG, tok.bgB, tok.bgA) -- #101114 @ 0.95
                pcall(ch.bg.Show, ch.bg)
            end
            if ch.headerBg then
                PaintTex(ch.headerBg, tok.headerBarR, tok.headerBarG, tok.headerBarB, tok.headerBarA) -- #16181D
                pcall(ch.headerBg.Show, ch.headerBg)
            end
            if ch.headerRule then
                PaintTex(ch.headerRule, tok.borderDimR, tok.borderDimG, tok.borderDimB, tok.borderDimA) -- #22262E
                pcall(ch.headerRule.Show, ch.headerRule)
            end
            for i = 1, #ch.edges do
                PaintTex(ch.edges[i], tok.borderR, tok.borderG, tok.borderB, tok.borderA) -- #2A2E37
                pcall(ch.edges[i].Show, ch.edges[i])
            end
        else
            if ch.bg then pcall(ch.bg.Hide, ch.bg) end
            if ch.headerBg then pcall(ch.headerBg.Hide, ch.headerBg) end
            if ch.headerRule then pcall(ch.headerRule.Hide, ch.headerRule) end
            for i = 1, #ch.edges do
                pcall(ch.edges[i].Hide, ch.edges[i])
            end
        end
    end

    -- 2. Title text & close button
    local titleFS = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
    if titleFS and type(titleFS.SetTextColor) == "function" then
        if isDark then
            pcall(titleFS.SetTextColor, titleFS, tok.textR, tok.textG, tok.textB, 1) -- #E8ECF2
        else
            pcall(titleFS.SetTextColor, titleFS, tok.headerR, tok.headerG, tok.headerB, 1) -- #FFD100
        end
    end
    SkinCloseButton(f.CloseButton or f.ClosePanelButton, isDark)

    -- 3. Left quest list pane
    if f.leftPane and type(f.leftPane.SetBackdrop) == "function" then
        if isDark then
            pcall(f.leftPane.SetBackdrop, f.leftPane, {
                bgFile = FLAT_TEX,
                edgeFile = FLAT_TEX,
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            pcall(f.leftPane.SetBackdropColor, f.leftPane, tok.panelR, tok.panelG, tok.panelB, 0.94)
            pcall(f.leftPane.SetBackdropBorderColor, f.leftPane, tok.borderDimR, tok.borderDimG, tok.borderDimB, 0.92)
        else
            pcall(f.leftPane.SetBackdrop, f.leftPane, {
                bgFile = FLAT_TEX,
                edgeFile = TOOLTIP_EDGE,
                edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            pcall(f.leftPane.SetBackdropColor, f.leftPane, 0.05, 0.04, 0.03, 0.94)
            pcall(f.leftPane.SetBackdropBorderColor, f.leftPane, tok.borderR, tok.borderG, tok.borderB, 0.92)
        end
    end

    -- 4. Right detail pane (parchment in Blizzard Modern / Classic 2005; matte #16181D dark charcoal in Modern Dark)
    if f.rightPane then
        SetRightPaneParchment(f.rightPane, not isDark)
        if type(f.rightPane.SetBackdrop) == "function" then
            if isDark then
                pcall(f.rightPane.SetBackdrop, f.rightPane, {
                    bgFile = FLAT_TEX,
                    edgeFile = FLAT_TEX,
                    edgeSize = 1,
                    insets = { left = 1, right = 1, top = 1, bottom = 1 },
                })
                pcall(f.rightPane.SetBackdropColor, f.rightPane, tok.panelR, tok.panelG, tok.panelB, 0.96) -- #16181D
                pcall(f.rightPane.SetBackdropBorderColor, f.rightPane, tok.borderDimR, tok.borderDimG, tok.borderDimB, 0.92)
            else
                pcall(f.rightPane.SetBackdrop, f.rightPane, {
                    bgFile = nil,
                    edgeFile = TOOLTIP_EDGE,
                    edgeSize = 12,
                    insets = { left = 3, right = 3, top = 3, bottom = 3 },
                })
                pcall(f.rightPane.SetBackdropBorderColor, f.rightPane, tok.borderR, tok.borderG, tok.borderB, 0.92)
            end
        end
    end

    -- 5. Right detail pane headings & body typography (readable on dark charcoal vs classic parchment ink)
    local headings = { f.detailTitle, f.detailObjHeader, f.detailDescHeader, f.detailRewardsHeader }
    for i = 1, #headings do
        local h = headings[i]
        if h and type(h.SetTextColor) == "function" then
            if isDark then
                pcall(h.SetTextColor, h, tok.headerR, tok.headerG, tok.headerB, 1) -- #DCE2EC
            else
                pcall(h.SetTextColor, h, 0.18, 0.10, 0.02, 1) -- classic dark ink on parchment
            end
        end
    end
    local bodies = { f.detailBody, f.detailDesc, f.detailRewardsFS }
    for i = 1, #bodies do
        local b = bodies[i]
        if b and type(b.SetTextColor) == "function" then
            if isDark then
                pcall(b.SetTextColor, b, 0.769, 0.800, 0.847, 1) -- cool silver-gray readable on #16181D
            else
                pcall(b.SetTextColor, b, 0.15, 0.09, 0.03, 1) -- classic ink on parchment
            end
        end
    end

    -- 6. Embedded mini-map border
    if f.miniMap and type(f.miniMap.SetBackdrop) == "function" then
        if isDark then
            pcall(f.miniMap.SetBackdrop, f.miniMap, {
                bgFile = FLAT_TEX,
                edgeFile = FLAT_TEX,
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            pcall(f.miniMap.SetBackdropColor, f.miniMap, tok.insetR, tok.insetG, tok.insetB, 0.96)
            pcall(f.miniMap.SetBackdropBorderColor, f.miniMap, tok.borderR, tok.borderG, tok.borderB, 1)
        else
            pcall(f.miniMap.SetBackdrop, f.miniMap, {
                bgFile = FLAT_TEX,
                edgeFile = TOOLTIP_EDGE,
                edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            pcall(f.miniMap.SetBackdropColor, f.miniMap, 0.08, 0.06, 0.04, 0.95)
            pcall(f.miniMap.SetBackdropBorderColor, f.miniMap, tok.borderR, tok.borderG, tok.borderB, 0.95)
        end
    end

    -- 7. Bottom action buttons (Abandon, Share, Track/Untrack, Show on Map)
    if type(core.ApplyButtonStyle) == "function" then
        local btnVariant = isDark and "default" or (isClassic and "chrome" or "chrome")
        local btns = { f.abandonBtn, f.shareBtn, f.trackBtn, f.mapBtn }
        for i = 1, #btns do
            if btns[i] then
                core:ApplyButtonStyle(btns[i], btnVariant)
            end
        end
    end

    -- 8. Scrollbars
    if type(core.ApplyScrollbarStyle) == "function" then
        if f.listScroll then core:ApplyScrollbarStyle(f.listScroll) end
        if f.detailScroll then core:ApplyScrollbarStyle(f.detailScroll) end
    end

    return true
end

local eventFrame = type(CreateFrame) == "function" and CreateFrame("Frame") or nil

local function QueueCombatFlush()
    pendingApply = true
    if eventFrame and type(eventFrame.RegisterEvent) == "function" then
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    end
end

local function HookFrameOnce(frame)
    if type(frame) ~= "table" or IsSecret(frame) or hookedFrames[frame] then
        return
    end
    ---@type any
    local f = frame
    if type(f.HookScript) ~= "function" then
        return
    end
    hookedFrames[frame] = true
    pcall(f.HookScript, f, "OnShow", function()
        Skin.Apply()
    end)
end

local function EnsureHooks()
    if not themeRegistered and _G.XiusCore and type(_G.XiusCore.RegisterThemeCallback) == "function" then
        themeRegistered = true
        _G.XiusCore:RegisterThemeCallback("XiusCore_ClassicQuestLog", function()
            Skin.Apply()
        end)
    end
    ---@type any
    local hsf = _G.hooksecurefunc
    if not selectHooked and type(hsf) == "function"
        and type(_G.C_QuestLog) == "table" and type(_G.C_QuestLog.SetSelectedQuest) == "function" then
        selectHooked = true
        pcall(function()
            hsf(_G.C_QuestLog, "SetSelectedQuest", function()
                if _G.XiusMapsClassicQuestLogFrame and not hookedFrames[_G.XiusMapsClassicQuestLogFrame] then
                    Skin.Apply()
                end
            end)
        end)
    end
end

function Skin.Apply()
    EnsureHooks()
    if InCombat() then
        QueueCombatFlush()
        return false
    end
    pendingApply = false

    local applied = false
    local targets = { _G.XiusMapsClassicQuestLogFrame, _G.QuestLogFrame }
    for i = 1, #targets do
        local f = targets[i]
        if type(f) == "table" then
            HookFrameOnce(f)
            if ApplyToFrame(f) then
                applied = true
            end
        end
    end
    return applied
end

function Skin.GetChrome(frame)
    return frame and frameChrome[frame] or nil
end

if eventFrame and type(eventFrame.RegisterEvent) == "function" and type(eventFrame.SetScript) == "function" then
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_ENTERING_WORLD")
    pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_LOG_UPDATE")
    eventFrame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" then
            pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
            if pendingApply then
                Skin.Apply()
            end
        else
            Skin.Apply()
        end
    end)
end
