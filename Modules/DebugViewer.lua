--[[
    Xius Debug — Viewer
    BasicFrameTemplateWithInset Blizzard window.
    Filter, mute, type/source badges, Copy, ESC + resize.
]]

local _, coreNS = ...
coreNS.Debug = coreNS.Debug or {}
local ns = coreNS.Debug

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local UI = ns.UI

local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local format = string.format
local gsub = string.gsub
local date = date
local wipe = wipe or table.wipe
local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip

local GOLD = Const.GOLD

-- Viewer state lives on UI (file-scope local budget).
UI.tab = "session"
UI.index = 1
UI.list = UI.list or {}
UI.listBuf = UI.listBuf or {}
UI.copyBannerAt = 0
UI.tabs = UI.tabs or {}
UI.showLocals = true
UI.painting = false
UI.refreshing = false

-----------------------------------------------------------------------
-- Formatting
-----------------------------------------------------------------------

local function ColorStack(ret)
    ret = gsub(ret, "Interface[/\\]+AddOns[/\\]+", "")
    ret = gsub(ret, "%.%.%.[^/\\]+[/\\]+AddOns[/\\]+", "")
    ret = gsub(ret, "<([^>]+:)(%d+)>", "|cff00ccff<%1|cffffd200%2|r>|r")
    ret = gsub(ret, "%[([^%]]+)%]:(%d+):", "|cff00ccff[%1]:|cffffd200%2|r:|r")
    ret = gsub(ret, "([%w_]+[/\\][%w_./\\]+%.lua):(%d+)", "|cff00ccff%1|r:|cffffd200%2|r")
    ret = gsub(ret, "\"[^\"\n]-\"", "|cff8888ff%0|r")
    ret = gsub(ret, "'[^'\n ]-'", "|cff8888ff%0|r")
    return ret
end

local function ColorLocals(ret)
    ret = gsub(ret, "|(%a)", "||%1")
    ret = gsub(ret, "|$", "||")
    ret = gsub(ret, "> %@(.-):(%d+)", "> @|cff00ccff%1|r:|cffffd200%2|r")
    ret = gsub(ret, "(\n +)([^=\"\n]+)=", "%1|cffffff80%2|r=")
    ret = gsub(ret, "=(%-?%d%d*%.?%d*)\n", "=|cffff7fff%1|r\n")
    ret = gsub(ret, "=nil\n", "=|cffaaaaaanil|r\n")
    ret = gsub(ret, "=true\n", "=|cffff9100true|r\n")
    ret = gsub(ret, "=false\n", "=|cffff9100false|r\n")
    ret = gsub(ret, "=<([^>]+)>", "=|cffffea00<%1>|r")
    return ret
end

local function EscapePipes(text)
    if C_StringUtil and C_StringUtil.EscapeDecimalNonPrintables then
        local ok, out = pcall(C_StringUtil.EscapeDecimalNonPrintables, text)
        if ok and out then
            return out
        end
    end
    return text or ""
end

local function TypeMeta(err)
    local types = Const.ERROR_TYPES
    local id = err and err.errorType or "lua"
    return types[id] or types.lua
end

local function TypeBadgeText(err)
    local meta = TypeMeta(err)
    return meta.color .. "[" .. meta.label .. "]|r"
end

local function SourceBadgeText(err)
    local src = (err and err.source) or "Unknown"
    if Fn.IsXiusAddon and Fn.IsXiusAddon(src) then
        return "|cff00ccff[" .. src .. "]|r"
    end
    if src == "Blizzard" then
        return "|cff66ccff[Blizzard]|r"
    end
    return "|cffaaaaaa[" .. src .. "]|r"
end

function UI.FormatError(err)
    if not err then
        return "|cff888888No error selected.|r"
    end
    local db = State.db
    local showLocals = not db or db.showLocals ~= false
    if UI.showLocals == false then
        showLocals = false
    end
    local count = err.counter or 1
    local message = EscapePipes(tostring(err.message or ""))
    local stack = err.stack and EscapePipes(tostring(err.stack)) or ""
    local body = format("%s  %s\n|cffff3355%dx|r |cffffd200%s|r",
        TypeBadgeText(err), SourceBadgeText(err), count, ColorStack(message))
    if stack ~= "" then
        body = body .. "\n\n|cffffd200Stack:|r\n|cffeaeaea" .. ColorStack(stack) .. "|r"
    end
    if showLocals and err.locals and tostring(err.locals) ~= "" then
        body = body .. "\n\n|cffb8bcc4Locals:|r\n|cffb8bcc4" .. ColorLocals(EscapePipes(tostring(err.locals))) .. "|r"
    elseif err.locals and tostring(err.locals) ~= "" then
        body = body .. "\n\n|cff888888Locals: (hidden — click Locals to show)|r"
    end
    return body
end

-----------------------------------------------------------------------
-- List / navigation
-----------------------------------------------------------------------

local function FilterMode()
    local db = State.db
    return (db and db.filterMode == "xius") and "xius" or "all"
end

local function CurrentList()
    local grabber = ns.Grabber
    local out = UI.listBuf
    wipe(out)
    if not grabber or not grabber.GetFilteredErrors then
        return out
    end
    local mode = FilterMode()
    local sessionId = (UI.tab == "session") and grabber.GetSessionId() or nil
    -- Reuse caller's buffer so Refresh never allocates a fresh list table.
    return grabber.GetFilteredErrors(sessionId, mode, out)
end

function UI.SafeNum(v, fallback)
    if Fn and Fn.IsSecret and Fn.IsSecret(v) then
        return fallback
    end
    if type(v) ~= "number" then
        return fallback
    end
    return v
end

local function SavePosition()
    local f = UI.frame
    local db = State.db
    if not f or not db then
        return
    end
    local point, _, relativePoint, x, y = f:GetPoint(1)
    if Fn and Fn.IsSecret and (Fn.IsSecret(point) or Fn.IsSecret(relativePoint)) then
        point, relativePoint = "CENTER", "CENTER"
    end
    db.point = { point or "CENTER", relativePoint or "CENTER", UI.SafeNum(x, 0), UI.SafeNum(y, 80) }
    local w = UI.SafeNum(f:GetWidth())
    local h = UI.SafeNum(f:GetHeight())
    if w and w > 0 then
        db.width = math.floor(w + 0.5)
    end
    if h and h > 0 then
        db.height = math.floor(h + 0.5)
    end
    db.scale = UI.SafeNum(f:GetScale(), 1)
end

local function ApplySavedSize()
    local f = UI.frame
    local db = State.db or Const.DEFAULTS
    if not f then
        return
    end
    f:SetSize(db.width or 780, db.height or 420)
    f:SetScale(db.scale or 1)
    f:ClearAllPoints()
    local p = db.point or Const.DEFAULTS.point
    f:SetPoint(p[1] or "CENTER", UIParent, p[2] or "CENTER", p[3] or 0, p[4] or 80)
end

local function ShowCopyBanner(text)
    local banner = UI.copyBanner
    if not banner then
        return
    end
    -- Green highlight via color code (SetTextColor stays white so |cff…|r renders).
    banner:SetText("|cff44ff88" .. (text or "Copied — Press Ctrl+C") .. "|r")
    banner:Show()
    UI.copyBannerAt = GetTime and GetTime() or 0
    if C_Timer and C_Timer.After then
        C_Timer.After(1.6, function()
            if banner and banner:IsShown() then
                local age = (GetTime and GetTime() or 0) - (UI.copyBannerAt or 0)
                if age >= 1.5 then
                    banner:Hide()
                end
            end
        end)
    end
end

local function SelectTabVisual()
    local tabs = UI.tabs
    if not tabs or #tabs == 0 then
        return
    end
    for i = 1, #tabs do
        local tab = tabs[i]
        local selected = tab.tabId == UI.tab
        if selected then
            if PanelTemplates_SelectTab then
                pcall(PanelTemplates_SelectTab, tab)
            end
        elseif PanelTemplates_DeselectTab then
            pcall(PanelTemplates_DeselectTab, tab)
        end
        if tab.isDarkFallback and tab.Text then
            if selected then
                tab.Text:SetTextColor(1, 1, 1)
                if tab.SetBackdropColor then
                    tab:SetBackdropColor(0.14, 0.12, 0.08, 0.98)
                end
            else
                tab.Text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
                if tab.SetBackdropColor then
                    tab:SetBackdropColor(0.06, 0.06, 0.08, 0.98)
                end
            end
        end
    end
end

local function FitEditWidth()
    local f = UI.frame
    local edit = UI.edit
    local inset = UI.inset
    if f and edit then
        local w = UI.SafeNum(inset and inset:GetWidth() or f:GetWidth(), 740)
        edit:SetWidth(math.max(200, w - 40))
    end
end

local function UpdateFilterButton()
    if not UI.filterBtn then
        return
    end
    if FilterMode() == "xius" then
        UI.filterBtn:SetText("Xius Only")
    else
        UI.filterBtn:SetText("All Addons")
    end
end

local function UpdateLocalsButton()
    if not UI.localsBtn then
        return
    end
    local on = UI.showLocals ~= false and (not State.db or State.db.showLocals ~= false)
    UI.localsBtn:SetText(on and "Locals: On" or "Locals: Off")
end

local function UpdateHeader(err)
    if UI.sessionLabel then
        if not err then
            local sid = ns.Grabber and ns.Grabber.GetSessionId() or 0
            UI.sessionLabel:SetText(format("Session %d", sid))
        else
            local when = type(err.time) == "number" and date("%H:%M:%S", err.time) or "?"
            UI.sessionLabel:SetText(format("%s  ·  sess %s  ·  ×%d", when, tostring(err.session or "?"), err.counter or 1))
        end
    end
    if UI.typeBadge then
        UI.typeBadge:SetText(err and TypeBadgeText(err) or "")
    end
    if UI.sourceBadge then
        UI.sourceBadge:SetText(err and SourceBadgeText(err) or "")
    end
end

local function SetEditText(text)
    local edit = UI.edit
    if not edit then
        return
    end
    UI.painting = true
    edit:SetText(text or "")
    edit:SetCursorPosition(0)
    UI.painting = false
end

local function RefreshBody(forceNewest)
    local list = CurrentList()
    UI.list = list
    local size = #list
    SelectTabVisual()
    UpdateFilterButton()
    UpdateLocalsButton()

    if size == 0 then
        UI.index = 0
        if UI.countLabel then
            UI.countLabel:SetText("0/0")
        end
        UpdateHeader(nil)
        if FilterMode() == "xius" then
            SetEditText("|cff888888No Xius suite bugs in this view.|r")
        else
            SetEditText("|cff888888You have no bugs, yay!|r")
        end
        if UI.prevBtn then UI.prevBtn:Disable() end
        if UI.nextBtn then UI.nextBtn:Disable() end
        if UI.copyBtn then UI.copyBtn:Disable() end
        if UI.muteBtn then UI.muteBtn:Disable() end
        return
    end

    if forceNewest or not UI.index or UI.index < 1 or UI.index > size then
        UI.index = size
    end

    local err = list[UI.index]
    if UI.countLabel then
        UI.countLabel:SetText(format("%d/%d", UI.index, size))
    end
    UpdateHeader(err)
    SetEditText(UI.FormatError(err))

    if UI.prevBtn then
        if UI.index <= 1 then UI.prevBtn:Disable() else UI.prevBtn:Enable() end
    end
    if UI.nextBtn then
        if UI.index >= size then UI.nextBtn:Disable() else UI.nextBtn:Enable() end
    end
    if UI.copyBtn then UI.copyBtn:Enable() end
    if UI.muteBtn then UI.muteBtn:Enable() end
end

function UI.Refresh(forceNewest)
    if not UI.frame or UI.refreshing then
        return
    end
    UI.refreshing = true
    pcall(RefreshBody, forceNewest)
    UI.refreshing = false
end

UI.RefreshDisplay = function()
    if UI.frame and UI.frame:IsShown() then
        UI.Refresh(false)
    end
end

-----------------------------------------------------------------------
-- Native frame helpers
-----------------------------------------------------------------------

local function TryCreateFrame(name, parent, templates)
    for i = 1, #templates do
        local frame
        local ok = pcall(function()
            frame = CreateFrame("Frame", name, parent, templates[i])
        end)
        if ok and frame then
            return frame, templates[i]
        end
    end
    return CreateFrame("Frame", name, parent), nil
end

local function TitleParent(f)
    return f.TitleContainer or f
end

local function CloseButton(f)
    return f.CloseButton or f.closeButton
end

local function SetNativeTitle(f, text)
    if f.SetTitle then
        pcall(f.SetTitle, f, text)
    elseif f.TitleText then
        f.TitleText:SetText(text)
    else
        local parent = TitleParent(f)
        if parent.TitleText then
            parent.TitleText:SetText(text)
        end
    end
end

local function ResolveInset(f)
    return f.InsetBg or (f.Inset and (f.Inset.Bg or f.Inset)) or f.NineSlice or f
end

local function MakePanelButton(parent, name, width, height, label)
    local btn = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, height)
    btn:SetText(label)
    return btn
end

-----------------------------------------------------------------------
-- Build window
-----------------------------------------------------------------------

local function CreateWindow()
    if UI.frame then
        return UI.frame
    end

    local f, usedTemplate = TryCreateFrame("XiusDebugFrame", UIParent, {
        "BasicFrameTemplateWithInset",
        "BasicFrameTemplate",
        "PortraitFrameTemplate",
    })
    UI.frameTemplate = usedTemplate

    -- Never keep a portrait if a portrait template was the only fallback.
    if f.PortraitContainer then
        f.PortraitContainer:Hide()
    end
    if f.portrait then
        f.portrait:Hide()
    end

    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(200)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if f.SetResizeBounds then
        f:SetResizeBounds(480, 260, 1100, 750)
    elseif f.SetMinResize then
        f:SetMinResize(480, 260)
        f:SetMaxResize(1100, 750)
    end

    SetNativeTitle(f, "Xius Debug")

    local close = CloseButton(f)
    if close then
        close:SetScript("OnClick", function()
            f:Hide()
        end)
        if close.UnregisterAllEvents then
            pcall(close.UnregisterAllEvents, close)
        end
    end

    f:SetScript("OnDragStart", function(self)
        -- Own (non-secure) frame only — never SetAttribute / never touch protected frames.
        if Fn.InCombat and Fn.InCombat() then
            return
        end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    f:SetScript("OnShow", function()
        SetNativeTitle(f, "Xius Debug")
        UI.Refresh(true)
        if PlaySound then
            pcall(PlaySound, 844)
        end
    end)
    f:SetScript("OnHide", function()
        SavePosition()
        if PlaySound then
            pcall(PlaySound, 845)
        end
    end)
    f:SetScript("OnSizeChanged", function()
        FitEditWidth()
    end)
    UI.frame = f

    local titleHost = TitleParent(f)
    titleHost:EnableMouse(true)
    titleHost:RegisterForDrag("LeftButton")
    titleHost:SetScript("OnDragStart", function()
        if Fn.InCombat and Fn.InCombat() then
            return
        end
        f:StartMoving()
    end)
    titleHost:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        SavePosition()
    end)

    -- Header right cluster: Wipe | 1/N | Gear | Close
    local gear = CreateFrame("Button", nil, titleHost)
    gear:SetSize(18, 18)
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
    else
        gear:SetPoint("TOPRIGHT", titleHost, "TOPRIGHT", -8, -4)
    end
    local gearTex = gear:CreateTexture(nil, "ARTWORK")
    gearTex:SetAllPoints()
    gearTex:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    gear:SetScript("OnClick", function()
        Fn.OpenConfig()
    end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Debug Settings", GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine("Opens the Debug tab under Xius Core -> General.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    UI.gearBtn = gear

    local countLabel = titleHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    countLabel:SetPoint("RIGHT", gear, "LEFT", -8, 0)
    countLabel:SetJustifyH("RIGHT")
    countLabel:SetTextColor(1, 1, 1)
    countLabel:SetText("0/0")
    UI.countLabel = countLabel

    local wipeBtn = MakePanelButton(titleHost, "XiusDebugWipeButton", 52, 20, "Wipe")
    wipeBtn:SetPoint("RIGHT", countLabel, "LEFT", -6, 0)
    wipeBtn:SetScript("OnClick", function()
        Fn.WipeErrors()
    end)
    UI.wipeBtn = wipeBtn

    -- Toolbar row under the title (inside inset top)
    local inset = ResolveInset(f)
    UI.inset = inset

    local toolbar = CreateFrame("Frame", nil, f)
    toolbar:SetHeight(22)
    toolbar:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -6)
    toolbar:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -8, -6)
    UI.toolbar = toolbar

    local typeBadge = toolbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    typeBadge:SetPoint("LEFT", 0, 0)
    typeBadge:SetJustifyH("LEFT")
    typeBadge:SetWordWrap(false)
    UI.typeBadge = typeBadge

    local sourceBadge = toolbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sourceBadge:SetPoint("LEFT", typeBadge, "RIGHT", 8, 0)
    sourceBadge:SetJustifyH("LEFT")
    sourceBadge:SetWordWrap(false)
    UI.sourceBadge = sourceBadge

    -- sessionLabel RIGHT is pinned to localsBtn after that button is created (no underlap).
    local sessionLabel = toolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sessionLabel:SetPoint("LEFT", sourceBadge, "RIGHT", 10, 0)
    sessionLabel:SetJustifyH("LEFT")
    sessionLabel:SetWordWrap(false)
    sessionLabel:SetTextColor(0.85, 0.85, 0.85)
    UI.sessionLabel = sessionLabel

    local filterBtn = MakePanelButton(toolbar, "XiusDebugFilterButton", 90, 20, "All Addons")
    filterBtn:SetPoint("RIGHT", 0, 0)
    filterBtn:SetScript("OnClick", function()
        local db = State.db or Fn.EnsureDB()
        if db.filterMode == "xius" then
            db.filterMode = "all"
        else
            db.filterMode = "xius"
        end
        UI.Refresh(true)
    end)
    filterBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Addon Filter", GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine("Toggle between All Addons and Xius Suite Only.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    filterBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    UI.filterBtn = filterBtn

    local muteBtn = MakePanelButton(toolbar, "XiusDebugMuteButton", 52, 20, "Mute")
    muteBtn:SetPoint("RIGHT", filterBtn, "LEFT", -4, 0)
    muteBtn:SetScript("OnClick", function()
        local err = UI.list and UI.list[UI.index or 0]
        if not err or not err._key or not ns.Grabber then
            return
        end
        ns.Grabber.MuteKey(err._key)
        Fn.Print("Muted for this session: " .. tostring(err.source or "error"))
        UI.Refresh(true)
    end)
    muteBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Mute Error", GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine("Ignore this error signature for the rest of this session.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    muteBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    UI.muteBtn = muteBtn

    local localsBtn = MakePanelButton(toolbar, "XiusDebugLocalsButton", 84, 20, "Locals: On")
    localsBtn:SetPoint("RIGHT", muteBtn, "LEFT", -4, 0)
    localsBtn:SetScript("OnClick", function()
        local db = State.db or Fn.EnsureDB()
        local on = not (UI.showLocals ~= false and db.showLocals ~= false)
        UI.showLocals = on
        db.showLocals = on
        UI.Refresh(false)
    end)
    UI.localsBtn = localsBtn
    -- Truncate header metadata cleanly before Locals / Mute / Filter.
    sessionLabel:SetPoint("RIGHT", localsBtn, "LEFT", -8, 0)

    -- Bottom action bar: Previous left, Copy center, Next right (even margins).
    local prevBtn = MakePanelButton(f, "XiusDebugPrevButton", 110, 22, "< Previous")
    prevBtn:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 4, 6)
    prevBtn:SetScript("OnClick", function()
        if IsShiftKeyDown and IsShiftKeyDown() then
            UI.index = 1
        else
            UI.index = (UI.index or 1) - 1
        end
        UI.Refresh(false)
    end)
    UI.prevBtn = prevBtn

    local nextBtn = MakePanelButton(f, "XiusDebugNextButton", 110, 22, "Next >")
    nextBtn:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -4, 6)
    nextBtn:SetScript("OnClick", function()
        local size = #(UI.list or {})
        if IsShiftKeyDown and IsShiftKeyDown() then
            UI.index = size
        else
            UI.index = (UI.index or 1) + 1
        end
        UI.Refresh(false)
    end)
    UI.nextBtn = nextBtn

    local copyBtn = MakePanelButton(f, "XiusDebugCopyButton", 90, 22, "Copy")
    copyBtn:SetPoint("BOTTOM", inset, "BOTTOM", 0, 6)
    copyBtn:SetScript("OnClick", function()
        local err = UI.list and UI.list[UI.index or 0]
        local edit = UI.edit
        if not edit then
            return
        end
        if err then
            SetEditText(UI.FormatError(err))
        end
        edit:SetFocus()
        edit:HighlightText()
        ShowCopyBanner("Copied — Press Ctrl+C")
    end)
    UI.copyBtn = copyBtn

    -- Scroll: top below toolbar; bottom leaves a strip for the copy banner above the bar.
    local scroll = CreateFrame("ScrollFrame", "XiusDebugScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, -4)
    scroll:SetPoint("TOPRIGHT", toolbar, "BOTTOMRIGHT", -18, -4)
    scroll:SetPoint("BOTTOMLEFT", prevBtn, "TOPLEFT", 0, 22)
    scroll:SetPoint("BOTTOMRIGHT", nextBtn, "TOPRIGHT", -18, 22)
    UI.scroll = scroll

    local edit = CreateFrame("EditBox", "XiusDebugScrollText", scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:EnableMouse(true)
    edit:SetFontObject(GameFontHighlight)
    edit:SetTextColor(Const.OFFWHITE[1], Const.OFFWHITE[2], Const.OFFWHITE[3])
    edit:SetMaxLetters(99999)
    edit:SetWidth(720)
    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        f:Hide()
    end)
    -- Read-only display: ignore programmatic SetText; never Refresh from typing
    -- (Refresh→SetText→OnTextChanged recursion / cursor-jump bugs).
    edit:SetScript("OnTextChanged", function(_, userInput)
        if UI.painting or UI.refreshing or not userInput then
            return
        end
        -- Revert accidental edits without a full list rebuild.
        local err = UI.list and UI.list[UI.index or 0]
        if err then
            SetEditText(UI.FormatError(err))
        end
    end)
    scroll:SetScrollChild(edit)
    UI.edit = edit

    -- Copy confirmation: inset inside the content box, flush above the button bar.
    local banner = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    banner:SetPoint("BOTTOMLEFT", prevBtn, "TOPLEFT", 2, 6)
    banner:SetPoint("RIGHT", nextBtn, "RIGHT", -2, 0)
    banner:SetJustifyH("LEFT")
    banner:SetWordWrap(false)
    banner:SetTextColor(1, 1, 1)
    banner:Hide()
    UI.copyBanner = banner

    -- Bottom tabs (PanelTabButtonTemplate, never Classic CharacterFrameTabButtonTemplate)
    local function MakeTab(id, label, after)
        local tab
        local ok = pcall(function()
            tab = CreateFrame("Button", "XiusDebugTab_" .. id, f, "PanelTabButtonTemplate")
        end)
        if not ok or not tab then
            -- Dark-styled Retail button via XiusUISettingsLib (BackdropTemplate when present).
            local template = BackdropTemplateMixin and "BackdropTemplate" or nil
            if template then
                tab = CreateFrame("Button", "XiusDebugTab_" .. id, f, template)
            else
                tab = CreateFrame("Button", "XiusDebugTab_" .. id, f)
            end
            tab:SetSize(120, 22)
            local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
            if lib and lib.ApplyDarkBackdrop then
                pcall(lib.ApplyDarkBackdrop, lib, tab, true)
            end
            local fs = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            fs:SetPoint("CENTER")
            fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            fs:SetText(label)
            tab.Text = fs
            tab.isDarkFallback = true
            tab:SetScript("OnEnter", function(self)
                if self.SetBackdropBorderColor then
                    self:SetBackdropBorderColor(1, 0.92, 0.55, 1)
                end
            end)
            tab:SetScript("OnLeave", function(self)
                if self.SetBackdropBorderColor then
                    self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 0.85)
                end
            end)
        end
        tab.tabId = id
        if tab.Text and tab.Text.SetText then
            tab.Text:SetText(label)
        elseif tab.SetText then
            tab:SetText(label)
        end
        if after then
            tab:SetPoint("LEFT", after, "RIGHT", -14, 0)
        else
            tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 10, 2)
        end
        tab:SetClampedToScreen(true)
        if PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, tab, 0)
        end
        tab:SetScript("OnClick", function(self)
            UI.tab = self.tabId
            UI.Refresh(true)
        end)
        return tab
    end

    local tabAll = MakeTab("all", "All bugs")
    local tabSession = MakeTab("session", "Current session", tabAll)
    UI.tabAll = tabAll
    UI.tabSession = tabSession
    UI.tabs = { tabAll, tabSession }
    if PanelTemplates_SetNumTabs then
        pcall(PanelTemplates_SetNumTabs, f, 2)
    end
    SelectTabVisual()

    -- Resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    local gripTex = grip:CreateTexture(nil, "OVERLAY")
    gripTex:SetAllPoints()
    gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetScript("OnMouseDown", function()
        if Fn.InCombat and Fn.InCombat() then
            return
        end
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        SavePosition()
        FitEditWidth()
        UI.Refresh(false)
    end)
    UI.grip = grip

    if UISpecialFrames then
        local listed = false
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "XiusDebugFrame" then
                listed = true
                break
            end
        end
        if not listed then
            UISpecialFrames[#UISpecialFrames + 1] = "XiusDebugFrame"
        end
    end

    if State.db then
        UI.showLocals = State.db.showLocals ~= false
    end

    ApplySavedSize()
    FitEditWidth()
    return f
end

function UI.Open()
    -- /xbug, minimap, settings, and auto-open all land on Current session.
    UI.tab = "session"
    local f = CreateWindow()
    ApplySavedSize()
    FitEditWidth()
    f:Show()
    UI.Refresh(true)
end

function UI.Close()
    if UI.frame then
        UI.frame:Hide()
    end
end

function UI.Toggle()
    local f = CreateWindow()
    if f:IsShown() then
        f:Hide()
    else
        UI.Open()
    end
end

function UI.OpenToId(id)
    UI.Open()
    id = tonumber(id)
    if not id then
        return
    end
    local grabber = ns.Grabber
    local targetSession
    -- Unmute the target if it was silenced so chat links still open it.
    if grabber and grabber.GetDB then
        local all = grabber.GetDB()
        if type(all) == "table" then
            for i = 1, #all do
                local err = all[i]
                if err and err.id == id then
                    targetSession = err.session
                    if grabber.IsMuted and grabber.IsMuted(err._key) and grabber.UnmuteKey then
                        grabber.UnmuteKey(err._key)
                    end
                    break
                end
            end
        end
    end
    -- Current-session links stay on Current session; older-session links
    -- switch to All bugs so the stored error is still reachable.
    local currentSession = grabber and grabber.GetSessionId and grabber.GetSessionId()
    if targetSession and currentSession and targetSession ~= currentSession then
        UI.tab = "all"
    else
        UI.tab = "session"
    end
    local prevFilter = State.db and State.db.filterMode
    if State.db then
        State.db.filterMode = "all"
    end
    local list = CurrentList()
    local found = false
    for i = 1, #list do
        if list[i].id == id then
            UI.index = i
            found = true
            break
        end
    end
    if State.db and prevFilter then
        State.db.filterMode = prevFilter
    end
    if found then
        -- Re-resolve index under the user's preferred filter when possible.
        list = CurrentList()
        for i = 1, #list do
            if list[i].id == id then
                UI.index = i
                UI.Refresh(false)
                return
            end
        end
        -- Target hidden by Xius-only filter — keep All Addons for this view.
        if State.db then
            State.db.filterMode = "all"
        end
        list = CurrentList()
        for i = 1, #list do
            if list[i].id == id then
                UI.index = i
                break
            end
        end
        UI.Refresh(false)
        return
    end
    UI.Refresh(true)
end

-----------------------------------------------------------------------
-- Minimap button (enabled by default; persisted in XiusCoreDB.debug)
-----------------------------------------------------------------------

function UI.EnsureMinimap()
    local db = (Fn.EnsureDB and Fn.EnsureDB()) or State.db
    if not db or db.showMinimap == false then
        if UI.minimap and UI.minimap:IsShown() then
            UI.minimap:Hide()
        end
        return
    end
    if UI.minimap then
        if UI._placeMinimap then
            UI._placeMinimap()
        end
        UI.minimap:Show()
        return
    end
    if not Minimap then
        return
    end
    local btn = CreateFrame("Button", "XiusDebugMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(25, 25)
    bg:SetPoint("TOPLEFT", 2, -4)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetVertexColor(0, 0, 0, 0.9)
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture("Interface\\Icons\\INV_Misc_PunchCards_Red")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    btn:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            Fn.OpenConfig()
        else
            UI.Toggle()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Xius Debug", GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine("Left-Click: Toggle viewer", 1, 1, 1)
        GameTooltip:AddLine("Right-Click: Debug settings", 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    local function Place()
        if Fn.InCombat() then
            return
        end
        local curDB = (Fn.EnsureDB and Fn.EnsureDB()) or State.db
        local angle = (curDB and type(curDB.minimapAngle) == "number") and curDB.minimapAngle or 200
        local rad = math.rad(angle)
        local r = 80
        if Minimap.GetWidth then
            local okW, w = pcall(Minimap.GetWidth, Minimap)
            if okW and type(w) == "number" and not Fn.IsSecret(w) and w > 0 then
                r = (w / 2) + 10
            end
        end
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
    end
    local function MinimapDragUpdate(self)
        if Fn.InCombat() then
            self:SetScript("OnUpdate", nil)
            return
        end
        local okCur, mx, my = pcall(GetCursorPosition)
        if not okCur or type(mx) ~= "number" or type(my) ~= "number" or Fn.IsSecret(mx) or Fn.IsSecret(my) then
            return
        end
        local okSc, scale = pcall(Minimap.GetEffectiveScale, Minimap)
        scale = (okSc and type(scale) == "number" and not Fn.IsSecret(scale) and scale > 0) and scale or 1
        mx, my = mx / scale, my / scale
        local okC, cx, cy = pcall(Minimap.GetCenter, Minimap)
        if not okC or type(cx) ~= "number" or type(cy) ~= "number" or Fn.IsSecret(cx) or Fn.IsSecret(cy) then
            return
        end
        local angle = math.deg(math.atan2(my - cy, mx - cx))
        local curDB = (Fn.EnsureDB and Fn.EnsureDB()) or State.db
        if curDB then
            curDB.minimapAngle = angle
            curDB._userSetMinimapAngle = true
        end
        Place()
    end
    btn:SetScript("OnDragStart", function(self)
        if Fn.InCombat() then
            return
        end
        self:SetScript("OnUpdate", MinimapDragUpdate)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    btn:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    UI._placeMinimap = Place
    Place()
    btn:Show()
    UI.minimap = btn
end

function UI.ApplyMinimapSetting()
    UI.EnsureMinimap()
    local ui = _G.XiusUI or _G.XiusCore
    if type(ui) == "table" and type(ui.RefreshMinimapCollector) == "function" then
        pcall(ui.RefreshMinimapCollector, ui)
    end
end
