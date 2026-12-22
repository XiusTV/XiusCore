local addonName, ns = ...

--[[
    XiusCore Frame Mover Engine (WoW: Forever / Modern)
    - Toggleable alignment center crosshair + grid when Unlock Frames is active
    - 6px magnetic snapping to screen center and adjacent Xius* frame edges
    - Compact floating coordinates bar on the selected mover with 1px arrow-key
      nudging (Shift+Arrow = 10px) and a per-frame Reset button
    - Zero idle OnUpdate CPU and full combat-lockdown / secret-value safety
]]

local pairs = pairs
local type = type
local pcall = pcall
local floor = math.floor
local abs = math.abs
local max = math.max
local min = math.min
local format = string.format

local SNAP_PX = 6
local GRID_STEP = 48
local GOLD_R, GOLD_G, GOLD_B = 1.0, 209 / 255, 0.0
local BG_R, BG_G, BG_B = 17 / 255, 19 / 255, 24 / 255

ns.Movers = ns.Movers or {}
local M = ns.Movers
XiusUI.Movers = M

local function InCombat()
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

local function GeneralDB()
    local db = XiusUI and XiusUI.CoreDB and XiusUI:CoreDB() or XiusCoreDB
    if type(db) ~= "table" then
        return nil
    end
    if type(db.general) ~= "table" then
        db.general = {}
    end
    return db.general
end

local function Paint(tex, r, g, b, a)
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

local function ScreenSize()
    local sw = XiusUI:SafeWidth(UIParent, 1920) or 1920
    local sh = XiusUI:SafeHeight(UIParent, 1080) or 1080
    if sw < 100 then sw = 1920 end
    if sh < 100 then sh = 1080 end
    return sw, sh
end

local function BlockLayoutLocal(frame)
    if type(frame) ~= "table" or InCombat() then
        return
    end
    if type(frame.SetDontSavePosition) == "function" then
        pcall(frame.SetDontSavePosition, frame, true)
    end
    if type(frame.SetUserPlaced) == "function" then
        pcall(frame.SetUserPlaced, frame, false)
    end
end

-- Returns frame:GetEffectiveScale() / UIParent:GetEffectiveScale() so coordinate
-- conversions between frame-local space and UIParent space never drift across UI
-- scale changes or nested parent frames.
local function FrameScale(frame)
    if type(frame) ~= "table" then
        return 1
    end
    local uiScale = 1
    if UIParent and UIParent.GetEffectiveScale then
        local okU, us = pcall(UIParent.GetEffectiveScale, UIParent)
        us = okU and XiusUI:SafeNumber(us, 1) or 1
        if us and us > 0 then
            uiScale = us
        end
    end
    if frame.GetEffectiveScale then
        local okE, es = pcall(frame.GetEffectiveScale, frame)
        es = okE and XiusUI:SafeNumber(es, nil) or nil
        if es and es > 0 then
            return es / uiScale
        end
    end
    if not frame.GetScale then
        return 1
    end
    local ok, s = pcall(frame.GetScale, frame)
    s = ok and XiusUI:SafeNumber(s, 1) or 1
    if not s or s <= 0 then
        return 1
    end
    return s
end

-- Returns (left, bottom, width, height) normalized to UIParent coordinate space.
local function FrameRect(frame)
    if type(frame) ~= "table" then
        return nil
    end
    local l, b, w, h = XiusUI:SafeRect(frame)
    if not (l and b and w and h and w > 0 and h > 0) then
        return nil
    end
    local s = FrameScale(frame)
    return l * s, b * s, w * s, h * s
end

local function CaptureDefaultPos(entry)
    if not entry or entry.defaultPos or type(entry.frame) ~= "table" or not entry.frame.GetPoint then
        return
    end
    local ok, pt, rel, relPt, x, y = pcall(entry.frame.GetPoint, entry.frame, 1)
    if not ok or type(pt) ~= "string" then
        return
    end
    if XiusUI:Hidden(pt) or XiusUI:Hidden(relPt) then
        return
    end
    local nx = XiusUI:SafeNumber(x, 0) or 0
    local ny = XiusUI:SafeNumber(y, 0) or 0
    entry.defaultPos = {
        point = pt,
        relativeTo = (type(rel) == "table" and rel) or UIParent,
        relativePoint = type(relPt) == "string" and relPt or pt,
        x = nx,
        y = ny,
    }
end

local function GetMarksBarDBTables()
    local out = {}
    if type(_G.XiusMarksBarDB) == "table" then
        out[#out + 1] = _G.XiusMarksBarDB
    end
    if type(_G.XiusUIDB) == "table" and type(_G.XiusUIDB.marks) == "table"
        and _G.XiusUIDB.marks ~= _G.XiusMarksBarDB then
        out[#out + 1] = _G.XiusUIDB.marks
    end
    return out
end

function M:SyncMarksBarDB(frame, point, relativePoint, x, y)
    if type(frame) ~= "table" or InCombat() then
        return
    end
    local l, b, _, h = FrameRect(frame)
    local tables = GetMarksBarDBTables()
    if #tables == 0 then
        return
    end
    local span = (h and h > 0) and h or (26 * FrameScale(frame))
    local pos = {
        point = type(point) == "string" and point or "BOTTOMLEFT",
        relativePoint = type(relativePoint) == "string" and relativePoint or (type(point) == "string" and point or "BOTTOMLEFT"),
        x = XiusUI:SafeNumber(x, 0) or 0,
        y = XiusUI:SafeNumber(y, 0) or 0,
    }
    for i = 1, #tables do
        local db = tables[i]
        if l and b then
            db.headerLeft = floor(l + 0.5)
            db.headerBottom = floor(b + 0.5)
            db.headerTop = db.headerBottom + span
        end
        db.pos = {
            point = pos.point,
            relativePoint = pos.relativePoint,
            x = pos.x,
            y = pos.y,
        }
    end
end

function M:ReadMarksBarSavedPos(frame)
    local tables = GetMarksBarDBTables()
    local s = FrameScale(frame)
    if s <= 0 then
        s = 1
    end
    for i = 1, #tables do
        local db = tables[i]
        if type(db.pos) == "table" and type(db.pos.point) == "string" and not XiusUI:Hidden(db.pos.point)
            and XiusUI:SafeNumber(db.pos.x) and XiusUI:SafeNumber(db.pos.y) then
            return {
                point = db.pos.point,
                relativePoint = (type(db.pos.relativePoint) == "string" and not XiusUI:Hidden(db.pos.relativePoint)) and db.pos.relativePoint or db.pos.point,
                x = db.pos.x,
                y = db.pos.y,
            }
        end
        local l = XiusUI:SafeNumber(db.headerLeft)
        local b = XiusUI:SafeNumber(db.headerBottom)
        local t = XiusUI:SafeNumber(db.headerTop)
        if l and b and t and t > b then
            return {
                point = "BOTTOMLEFT",
                relativePoint = "BOTTOMLEFT",
                x = l / s,
                y = b / s,
            }
        end
    end
    return nil
end

local function PersistFramePosition(entry, handlerName)
    local frame = entry and entry.frame
    if not frame or entry._resaving or InCombat() then
        return
    end
    BlockLayoutLocal(frame)
    local pt, relPt, nx, ny = "CENTER", "CENTER", 0, 0
    if frame.GetPoint then
        local ok, p, _, rp, x, y = pcall(frame.GetPoint, frame, 1)
        if ok and type(p) == "string" and not XiusUI:Hidden(p) then
            pt = p
            relPt = (type(rp) == "string" and not XiusUI:Hidden(rp)) and rp or p
            nx = XiusUI:SafeNumber(x, 0) or 0
            ny = XiusUI:SafeNumber(y, 0) or 0
        end
    end
    entry.savedPos = { point = pt, relativePoint = relPt, x = nx, y = ny }
    if entry.key == "Marks" then
        M:SyncMarksBarDB(frame, pt, relPt, nx, ny)
    end
    if type(entry.onSave) == "function" then
        entry._resaving = true
        pcall(entry.onSave, frame, pt, relPt, nx, ny)
        entry._resaving = false
        if entry.key == "Marks" then
            M:SyncMarksBarDB(frame, pt, relPt, nx, ny)
        end
        return
    end
    local fn = frame.GetScript and (frame:GetScript(handlerName or "OnDragStop") or frame:GetScript("OnDragStop") or frame:GetScript("OnMouseUp"))
    if type(fn) ~= "function" then
        return
    end
    entry._resaving = true
    pcall(fn, frame, "LeftButton")
    entry._resaving = false
end

function M:GridEnabled()
    local g = GeneralDB()
    if g and g.moverGrid ~= nil then
        return g.moverGrid and true or false
    end
    return true
end

function M:SetGridEnabled(on)
    local g = GeneralDB()
    if g then
        g.moverGrid = on and true or false
    end
    self:RefreshGrid()
    self:RefreshBar()
end

function M:SnapEnabled()
    local g = GeneralDB()
    if g and g.moverSnap ~= nil then
        return g.moverSnap and true or false
    end
    return true
end

function M:SetSnapEnabled(on)
    local g = GeneralDB()
    if g then
        g.moverSnap = on and true or false
    end
end

function M:EnsureGrid()
    if self.gridFrame then
        return self.gridFrame
    end
    local grid = CreateFrame("Frame", "XiusCoreMoverGrid", UIParent)
    grid:SetAllPoints(UIParent)
    grid:SetFrameStrata("BACKGROUND")
    grid:SetFrameLevel(1)
    grid:EnableMouse(false)
    grid:Hide()
    grid.lines = {}
    self.gridFrame = grid

    local guides = CreateFrame("Frame", "XiusCoreMoverGuides", UIParent)
    guides:SetAllPoints(UIParent)
    guides:SetFrameStrata("TOOLTIP")
    guides:SetFrameLevel(10)
    guides:EnableMouse(false)
    guides:Hide()

    local gv = guides:CreateTexture(nil, "OVERLAY")
    gv:SetWidth(1)
    Paint(gv, GOLD_R, GOLD_G, GOLD_B, 0.85)
    gv:Hide()

    local gh = guides:CreateTexture(nil, "OVERLAY")
    gh:SetHeight(1)
    Paint(gh, GOLD_R, GOLD_G, GOLD_B, 0.85)
    gh:Hide()

    self.guideFrame = guides
    self.guideV = gv
    self.guideH = gh
    return grid
end

function M:LayoutGrid()
    local grid = self:EnsureGrid()
    local sw, sh = ScreenSize()
    local halfW, halfH = sw * 0.5, sh * 0.5
    local step = GRID_STEP
    local lines = grid.lines
    local used = 0

    local function GetLine()
        used = used + 1
        local tex = lines[used]
        if not tex then
            tex = grid:CreateTexture(nil, "ARTWORK")
            lines[used] = tex
        end
        tex:Show()
        return tex
    end

    -- Subtle grid lines radiating symmetrically from screen center
    local cols = floor(halfW / step)
    for i = -cols, cols do
        if i ~= 0 then
            local tex = GetLine()
            tex:ClearAllPoints()
            tex:SetWidth(1)
            tex:SetPoint("TOP", grid, "TOP", i * step, 0)
            tex:SetPoint("BOTTOM", grid, "BOTTOM", i * step, 0)
            Paint(tex, 0.65, 0.58, 0.35, 0.11)
        end
    end
    local rows = floor(halfH / step)
    for i = -rows, rows do
        if i ~= 0 then
            local tex = GetLine()
            tex:ClearAllPoints()
            tex:SetHeight(1)
            tex:SetPoint("LEFT", grid, "LEFT", 0, i * step)
            tex:SetPoint("RIGHT", grid, "RIGHT", 0, i * step)
            Paint(tex, 0.65, 0.58, 0.35, 0.11)
        end
    end

    -- Crisp center crosshair (X = 0, Y = 0)
    local cx = GetLine()
    cx:ClearAllPoints()
    cx:SetWidth(1)
    cx:SetPoint("TOP", grid, "TOP", 0, 0)
    cx:SetPoint("BOTTOM", grid, "BOTTOM", 0, 0)
    Paint(cx, GOLD_R, GOLD_G, GOLD_B, 0.38)

    local cy = GetLine()
    cy:ClearAllPoints()
    cy:SetHeight(1)
    cy:SetPoint("LEFT", grid, "LEFT", 0, 0)
    cy:SetPoint("RIGHT", grid, "RIGHT", 0, 0)
    Paint(cy, GOLD_R, GOLD_G, GOLD_B, 0.38)

    for i = used + 1, #lines do
        lines[i]:Hide()
    end
end

function M:RefreshGrid()
    local unlocked = XiusUI and XiusUI.framesUnlocked and not InCombat()
    if unlocked and self:GridEnabled() then
        self:LayoutGrid()
        self.gridFrame:Show()
    elseif self.gridFrame then
        self.gridFrame:Hide()
    end
end

function M:ShowSnapGuides(snapX, snapY)
    if not self.guideFrame then
        self:EnsureGrid()
    end
    if snapX or snapY then
        self.guideFrame:Show()
    else
        self.guideFrame:Hide()
    end
    if snapX then
        self.guideV:ClearAllPoints()
        self.guideV:SetPoint("TOP", self.guideFrame, "TOPLEFT", snapX, 0)
        self.guideV:SetPoint("BOTTOM", self.guideFrame, "BOTTOMLEFT", snapX, 0)
        self.guideV:Show()
    else
        self.guideV:Hide()
    end
    if snapY then
        self.guideH:ClearAllPoints()
        self.guideH:SetPoint("LEFT", self.guideFrame, "BOTTOMLEFT", 0, snapY)
        self.guideH:SetPoint("RIGHT", self.guideFrame, "BOTTOMRIGHT", 0, snapY)
        self.guideH:Show()
    else
        self.guideH:Hide()
    end
end

function M:ComputeSnap(entry)
    local frame = entry and entry.frame
    local l, b, w, h = FrameRect(frame)
    if not l then
        return nil
    end
    local sw, sh = ScreenSize()
    local r, t = l + w, b + h
    local cx, cy = l + w * 0.5, b + h * 0.5
    local halfW, halfH = sw * 0.5, sh * 0.5

    local bestDX, snapLineX
    local bestDY, snapLineY

    local function TryX(delta, lineX)
        local ad = abs(delta)
        if ad <= SNAP_PX and (not bestDX or ad < abs(bestDX)) then
            bestDX = delta
            snapLineX = lineX
        end
    end

    local function TryY(delta, lineY)
        local ad = abs(delta)
        if ad <= SNAP_PX and (not bestDY or ad < abs(bestDY)) then
            bestDY = delta
            snapLineY = lineY
        end
    end

    if self:SnapEnabled() then
        -- 1. Screen center X & Y
        TryX(halfW - cx, halfW)
        TryY(halfH - cy, halfH)

        -- 2. Adjacent & aligned edges of every other visible Xius* mover frame
        local movers = XiusUI and XiusUI.movers
        if movers then
            for _, other in pairs(movers) do
                if other ~= entry and type(other.frame) == "table" and other.frame ~= frame then
                    local vis = other.frame.IsVisible and other.frame:IsVisible()
                    if vis then
                        local ol, ob, ow, oh = FrameRect(other.frame)
                        if ol then
                            local oright, otop = ol + ow, ob + oh
                            local ocx, ocy = ol + ow * 0.5, ob + oh * 0.5
                            TryX(oright - l, oright)
                            TryX(ol - r, ol)
                            TryX(ol - l, ol)
                            TryX(oright - r, oright)
                            TryX(ocx - cx, ocx)
                            TryY(otop - b, otop)
                            TryY(ob - t, ob)
                            TryY(ob - b, ob)
                            TryY(otop - t, otop)
                            TryY(ocy - cy, ocy)
                        end
                    end
                end
            end
        end
    end

    local finalCX = cx + (bestDX or 0)
    local finalCY = cy + (bestDY or 0)
    local offX = floor((finalCX - halfW) + 0.5)
    local offY = floor((finalCY - halfH) + 0.5)
    return offX, offY, snapLineX, snapLineY, (bestDX ~= nil or bestDY ~= nil)
end

function M:EnsureHighlight()
    if self.highlight then
        return self.highlight
    end
    local hl = CreateFrame("Frame", "XiusCoreMoverHighlight", UIParent)
    hl:SetFrameStrata("DIALOG")
    hl:SetFrameLevel(40)
    hl:EnableMouse(false)
    local edges = {}
    for i = 1, 4 do
        edges[i] = hl:CreateTexture(nil, "OVERLAY")
        Paint(edges[i], GOLD_R, GOLD_G, GOLD_B, 0.95)
    end
    edges[1]:SetPoint("TOPLEFT", hl, "TOPLEFT", -1, 1)
    edges[1]:SetPoint("TOPRIGHT", hl, "TOPRIGHT", 1, 1)
    edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT", hl, "BOTTOMLEFT", -1, -1)
    edges[2]:SetPoint("BOTTOMRIGHT", hl, "BOTTOMRIGHT", 1, -1)
    edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT", hl, "TOPLEFT", -1, 1)
    edges[3]:SetPoint("BOTTOMLEFT", hl, "BOTTOMLEFT", -1, -1)
    edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT", hl, "TOPRIGHT", 1, 1)
    edges[4]:SetPoint("BOTTOMRIGHT", hl, "BOTTOMRIGHT", 1, -1)
    edges[4]:SetWidth(1)
    hl:Hide()
    self.highlight = hl
    return hl
end

local function MakeMiniButton(parent, label, width, onClick, tip)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, 20)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, 0.12, 0.13, 0.17, 1)
    btn.bg = bg
    local e = {}
    for i = 1, 4 do
        e[i] = btn:CreateTexture(nil, "BORDER")
        Paint(e[i], GOLD_R, GOLD_G, GOLD_B, 0.45)
    end
    e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
    e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
    e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
    e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
    btn.edges = e
    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    fs:SetTextColor(0.95, 0.95, 0.97)
    btn.label = fs
    btn:SetScript("OnEnter", function(self)
        Paint(self.bg, 0.20, 0.18, 0.10, 1)
        for i = 1, 4 do Paint(self.edges[i], GOLD_R, GOLD_G, GOLD_B, 0.95) end
        self.label:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
        if tip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        Paint(self.bg, 0.12, 0.13, 0.17, 1)
        for i = 1, 4 do Paint(self.edges[i], GOLD_R, GOLD_G, GOLD_B, 0.45) end
        self.label:SetTextColor(0.95, 0.95, 0.97)
        if GameTooltip then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

function M:EnsureCoordsBar()
    if self.coordsBar then
        return self.coordsBar
    end
    local bar = CreateFrame("Frame", "XiusCoreMoverCoordsBar", UIParent)
    bar:SetSize(420, 28)
    bar:SetFrameStrata("DIALOG")
    bar:SetFrameLevel(90)
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:SetMovable(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self)
        if not InCombat() then self:StartMoving() end
    end)
    bar:SetScript("OnDragStop", function(self)
        if not InCombat() then self:StopMovingOrSizing() end
    end)

    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, BG_R, BG_G, BG_B, 0.95)
    for i = 1, 4 do
        local edge = bar:CreateTexture(nil, "BORDER")
        Paint(edge, GOLD_R, GOLD_G, GOLD_B, 0.9)
        if i == 1 then edge:SetPoint("TOPLEFT") edge:SetPoint("TOPRIGHT") edge:SetHeight(1)
        elseif i == 2 then edge:SetPoint("BOTTOMLEFT") edge:SetPoint("BOTTOMRIGHT") edge:SetHeight(1)
        elseif i == 3 then edge:SetPoint("TOPLEFT") edge:SetPoint("BOTTOMLEFT") edge:SetWidth(1)
        else edge:SetPoint("TOPRIGHT") edge:SetPoint("BOTTOMRIGHT") edge:SetWidth(1) end
    end

    local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("LEFT", bar, "LEFT", 8, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
    bar.title = title

    local coords = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    coords:SetPoint("LEFT", title, "RIGHT", 6, 0)
    coords:SetJustifyH("LEFT")
    coords:SetWordWrap(false)
    coords:SetTextColor(0.92, 0.93, 0.96)
    bar.coords = coords

    local function NudgeBtn(lbl, dx, dy, tip)
        return MakeMiniButton(bar, lbl, 18, function()
            local mult = IsShiftKeyDown and IsShiftKeyDown() and 10 or 1
            M:NudgeSelected(dx * mult, dy * mult)
        end, tip)
    end

    local btnL = NudgeBtn("<", -1, 0, "Nudge Left 1px (Shift: 10px)")
    btnL:SetPoint("LEFT", coords, "RIGHT", 6, 0)
    local btnU = NudgeBtn("^", 0, 1, "Nudge Up 1px (Shift: 10px)")
    btnU:SetPoint("LEFT", btnL, "RIGHT", 2, 0)
    local btnD = NudgeBtn("v", 0, -1, "Nudge Down 1px (Shift: 10px)")
    btnD:SetPoint("LEFT", btnU, "RIGHT", 2, 0)
    local btnR = NudgeBtn(">", 1, 0, "Nudge Right 1px (Shift: 10px)")
    btnR:SetPoint("LEFT", btnD, "RIGHT", 2, 0)

    local resetBtn = MakeMiniButton(bar, "Reset", 42, function()
        M:ResetSelected()
    end, "Reset selected frame to its default position")
    resetBtn:SetPoint("LEFT", btnR, "RIGHT", 6, 0)
    bar.resetBtn = resetBtn

    local gridBtn = MakeMiniButton(bar, "Grid: On", 56, function()
        M:SetGridEnabled(not M:GridEnabled())
    end, "Toggle alignment grid & center crosshair")
    gridBtn:SetPoint("LEFT", resetBtn, "RIGHT", 4, 0)
    bar.gridBtn = gridBtn

    local lockBtn = MakeMiniButton(bar, "Lock", 36, function()
        if XiusUI and XiusUI.SetFramesUnlocked then
            XiusUI:SetFramesUnlocked(false)
        end
    end, "Lock all Xius frames")
    lockBtn:SetPoint("LEFT", gridBtn, "RIGHT", 4, 0)
    bar.lockBtn = lockBtn

    bar.nudgeBtns = { btnL, btnU, btnD, btnR }

    -- Arrow-key 1px nudging (Shift+Arrow = 10px) while unlocked & out of combat
    bar:SetScript("OnKeyDown", function(self, key)
        if InCombat() or not (XiusUI and XiusUI.framesUnlocked) or not M.selected then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
            return
        end
        if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
            return
        end
        local step = (IsShiftKeyDown and IsShiftKeyDown()) and 10 or 1
        if key == "LEFT" then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
            M:NudgeSelected(-step, 0)
        elseif key == "RIGHT" then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
            M:NudgeSelected(step, 0)
        elseif key == "UP" then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
            M:NudgeSelected(0, step)
        elseif key == "DOWN" then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
            M:NudgeSelected(0, -step)
        else
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
        end
    end)

    bar:Hide()
    self.coordsBar = bar
    return bar
end

local function MeasureFontWidth(fs, minW, maxW)
    local w = 0
    if fs and fs.GetStringWidth then
        -- Temporarily unclamp width so GetStringWidth measures the true natural text width.
        if fs.SetWidth then
            fs:SetWidth(0)
        end
        local ok, raw = pcall(fs.GetStringWidth, fs)
        raw = ok and XiusUI:SafeNumber(raw, 0) or 0
        w = floor((raw or 0) + 0.5)
    end
    if minW and w < minW then
        w = minW
    end
    if maxW and w > maxW then
        w = maxW
    end
    return w
end

function M:LayoutCoordsBar(bar)
    bar = bar or self.coordsBar
    if not bar then
        return 420, 28
    end
    local titleW = MeasureFontWidth(bar.title, 48, 128)
    local coordsW = MeasureFontWidth(bar.coords, 68, 108)
    local resetW = max(42, MeasureFontWidth(bar.resetBtn and bar.resetBtn.label, 30, 56) + 12)
    local gridW = max(54, MeasureFontWidth(bar.gridBtn and bar.gridBtn.label, 42, 72) + 12)
    local lockW = max(36, MeasureFontWidth(bar.lockBtn and bar.lockBtn.label, 24, 52) + 12)

    bar.title:SetWidth(titleW)
    bar.coords:SetWidth(coordsW)
    bar.resetBtn:SetWidth(resetW)
    bar.gridBtn:SetWidth(gridW)
    bar.lockBtn:SetWidth(lockW)

    -- Left pad(8) + title + gap(6) + coords + gap(6) + 4x18 nudge(78) + gap(6)
    -- + reset + gap(4) + grid + gap(4) + lock + Right pad(8)
    local nudgeW = (4 * 18) + (3 * 2)
    local totalW = 8 + titleW + 6 + coordsW + 6 + nudgeW + 6 + resetW + 4 + gridW + 4 + lockW + 8
    local totalH = 28
    bar:SetSize(totalW, totalH)
    return totalW, totalH
end

function M:PlaceBarForSelected()
    local bar = self:EnsureCoordsBar()
    local barW, barH = self:LayoutCoordsBar(bar)
    local entry = self.selected
    local frame = entry and entry.frame
    local sw, sh = ScreenSize()
    local pad = 6
    bar:ClearAllPoints()
    if frame and frame.IsVisible and frame:IsVisible() then
        local l, b, w, h = FrameRect(frame)
        if l and b and w and h then
            local barLeft = floor((l + w * 0.5) - barW * 0.5 + 0.5)
            barLeft = max(pad, min(sw - barW - pad, barLeft))
            local barBottom
            if (b + h + pad + barH) <= (sh - pad) then
                barBottom = floor(b + h + pad + 0.5)
            else
                barBottom = floor(b - pad - barH + 0.5)
            end
            barBottom = max(pad, min(sh - barH - pad, barBottom))
            bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", barLeft, barBottom)
            return
        end
    end
    local defLeft = max(pad, floor((sw - barW) * 0.5 + 0.5))
    local defBottom = max(pad, floor(sh - 48 - barH + 0.5))
    bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", defLeft, defBottom)
end

function M:RefreshBar(overrideX, overrideY)
    local unlocked = XiusUI and XiusUI.framesUnlocked and not InCombat()
    if not unlocked then
        if self.coordsBar then
            self.coordsBar:EnableKeyboard(false)
            self.coordsBar:Hide()
        end
        if self.highlight then
            self.highlight:Hide()
        end
        self:ShowSnapGuides(nil, nil)
        return
    end

    local bar = self:EnsureCoordsBar()
    bar.gridBtn.label:SetText(self:GridEnabled() and "Grid: On" or "Grid: Off")

    local entry = self.selected
    local frame = entry and entry.frame
    if entry and frame then
        bar.title:SetText(entry.label or entry.key or "Frame")
        local offX, offY = overrideX, overrideY
        if not (offX and offY) then
            local l, b, w, h = FrameRect(frame)
            if l then
                local sw, sh = ScreenSize()
                offX = floor((l + w * 0.5 - sw * 0.5) + 0.5)
                offY = floor((b + h * 0.5 - sh * 0.5) + 0.5)
            end
        end
        if offX and offY then
            bar.coords:SetText(format("X: %d  Y: %d", offX, offY))
        else
            bar.coords:SetText("X: --  Y: --")
        end
        local hl = self:EnsureHighlight()
        if frame.IsVisible and frame:IsVisible() then
            hl:ClearAllPoints()
            hl:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
            hl:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
            hl:Show()
        else
            hl:Hide()
        end
        if not self.activeDrag then
            self:PlaceBarForSelected()
        else
            self:LayoutCoordsBar(bar)
        end
        bar:EnableKeyboard(true)
    else
        bar.title:SetText("Click a Xius frame")
        bar.coords:SetText("Arrows: 1px")
        if self.highlight then
            self.highlight:Hide()
        end
        self:PlaceBarForSelected()
        bar:EnableKeyboard(false)
    end
    bar:Show()
end

function M:Select(entry)
    if InCombat() or not (XiusUI and XiusUI.framesUnlocked) then
        return
    end
    self.selected = entry
    if entry then
        CaptureDefaultPos(entry)
    end
    self:RefreshBar()
end

function M:SelectKey(key)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if entry then
        self:Select(entry)
    end
end

function M:SyncSavedPosition(key, point, relativePoint, x, y)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if not entry then
        return
    end
    if type(point) == "string" and XiusUI:SafeNumber(x) and XiusUI:SafeNumber(y) then
        entry.savedPos = {
            point = point,
            relativePoint = type(relativePoint) == "string" and relativePoint or point,
            x = x,
            y = y,
        }
    end
end

function M:ClearSavedPosition(key)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if entry then
        entry.savedPos = nil
    end
end

-- Lets the owning addon declare the real default anchor for its frame. Without this the first anchor
-- found at registration time (which may already be a restored or transient position) is used.
function M:SetDefaultPosition(key, point, relativePoint, x, y)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if not entry or type(point) ~= "string" then
        return
    end
    local nx, ny = XiusUI:SafeNumber(x, 0) or 0, XiusUI:SafeNumber(y, 0) or 0
    entry.defaultPos = {
        point = point,
        relativeTo = UIParent,
        relativePoint = type(relativePoint) == "string" and relativePoint or point,
        x = nx,
        y = ny,
    }
end

function M:BeginDragKey(key)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if entry then
        self:BeginDrag(entry)
    end
end

function M:EndDragKey(key)
    local entry = key and XiusUI and XiusUI.movers and XiusUI.movers[key]
    if entry then
        self:EndDrag(entry, "OnDragStop")
    end
end

function M:NudgeSelected(dx, dy)
    local entry = self.selected
    local frame = entry and entry.frame
    if not frame or InCombat() or not (XiusUI and XiusUI.framesUnlocked) then
        return
    end
    local l, b, w, h = FrameRect(frame)
    if not l then
        return
    end
    local sw, sh = ScreenSize()
    local s = FrameScale(frame)
    local newX = floor((l + w * 0.5 - sw * 0.5) + 0.5) + (dx or 0)
    local newY = floor((b + h * 0.5 - sh * 0.5) + 0.5) + (dy or 0)
    BlockLayoutLocal(frame)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", newX / s, newY / s)
    PersistFramePosition(entry)
    self:RefreshBar(newX, newY)
end

function M:ResetSelected()
    local entry = self.selected
    local frame = entry and entry.frame
    if not entry or InCombat() then
        return
    end
    entry.savedPos = nil
    if entry.key == "Marks" then
        local tables = GetMarksBarDBTables()
        for i = 1, #tables do
            local db = tables[i]
            db.headerLeft, db.headerBottom, db.headerTop, db.pos = nil, nil, nil, nil
        end
    end
    if type(entry.onReset) == "function" then
        pcall(entry.onReset, entry)
        if entry.key == "Marks" and frame then
            local saved = M:ReadMarksBarSavedPos(frame)
            if saved then
                entry.savedPos = saved
            elseif frame.GetPoint then
                local ok, p, _, rp, x, y = pcall(frame.GetPoint, frame, 1)
                if ok and type(p) == "string" and not XiusUI:Hidden(p) then
                    entry.savedPos = {
                        point = p,
                        relativePoint = (type(rp) == "string" and not XiusUI:Hidden(rp)) and rp or p,
                        x = XiusUI:SafeNumber(x, 0) or 0,
                        y = XiusUI:SafeNumber(y, 0) or 0,
                    }
                    M:SyncMarksBarDB(frame, entry.savedPos.point, entry.savedPos.relativePoint, entry.savedPos.x, entry.savedPos.y)
                end
            end
        end
    elseif frame then
        local def = entry.defaultPos
        BlockLayoutLocal(frame)
        frame:ClearAllPoints()
        if def and def.point then
            frame:SetPoint(def.point, def.relativeTo or UIParent, def.relativePoint or def.point, def.x or 0, def.y or 0)
        else
            frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        PersistFramePosition(entry)
    end
    self:RefreshBar()
    if XiusUI and XiusUI.Print then
        XiusUI:Print(format("Reset position for |cffffd100%s|r.", entry.label or entry.key or "frame"))
    end
end

function M:EnsureDragWatcher()
    if self.dragWatcher then
        return self.dragWatcher
    end
    local watcher = CreateFrame("Frame")
    watcher:Hide()
    watcher._accum = 0
    watcher:SetScript("OnUpdate", function(self, dt)
        local entry = M.activeDrag
        if not entry or InCombat() or not (XiusUI and XiusUI.framesUnlocked) then
            M.activeDrag = nil
            M:ShowSnapGuides(nil, nil)
            self._accum = 0
            self:Hide()
            return
        end
        self._accum = (self._accum or 0) + (dt or 0)
        if self._accum < 0.03 then
            return
        end
        self._accum = 0
        local offX, offY, lineX, lineY = M:ComputeSnap(entry)
        M:ShowSnapGuides(lineX, lineY)
        if offX and offY then
            M:RefreshBar(offX, offY)
        end
    end)
    self.dragWatcher = watcher
    return watcher
end

function M:BeginDrag(entry)
    if InCombat() or not (XiusUI and XiusUI.framesUnlocked) then
        return
    end
    self.selected = entry
    CaptureDefaultPos(entry)
    self.activeDrag = entry
    self:EnsureDragWatcher():Show()
    self:RefreshBar()
end

function M:EndDrag(entry, handlerName)
    if self.dragWatcher then
        self.dragWatcher:Hide()
    end
    self.activeDrag = nil
    self:ShowSnapGuides(nil, nil)
    if InCombat() or not entry or not entry.frame then
        return
    end
    if XiusUI and XiusUI.framesUnlocked and not entry._resaving then
        local offX, offY, _, _, didSnap = self:ComputeSnap(entry)
        BlockLayoutLocal(entry.frame)
        if didSnap and offX and offY then
            local s = FrameScale(entry.frame)
            entry.frame:ClearAllPoints()
            entry.frame:SetPoint("CENTER", UIParent, "CENTER", offX / s, offY / s)
            PersistFramePosition(entry, handlerName)
        elseif type(entry.onSave) == "function" then
            PersistFramePosition(entry, handlerName)
        end
        self:RefreshBar(offX, offY)
    end
end

function M:HookFrame(entry)
    if not entry then
        return
    end
    local frame = entry.frame
    if type(frame) ~= "table" or entry._moverHooked or not frame.HookScript then
        return
    end
    entry._moverHooked = true
    CaptureDefaultPos(entry)
    pcall(frame.HookScript, frame, "OnMouseDown", function(_, button)
        if XiusUI and XiusUI.framesUnlocked and not InCombat() then
            M:Select(entry)
            if button == "LeftButton" and not M.activeDrag then
                M.activeDrag = entry
                M:EnsureDragWatcher():Show()
            end
        end
    end)
    pcall(frame.HookScript, frame, "OnMouseUp", function(_, button)
        if entry._resaving then
            return
        end
        if button == "LeftButton" and M.activeDrag == entry and XiusUI and XiusUI.framesUnlocked and not InCombat() then
            M:EndDrag(entry, "OnMouseUp")
        end
    end)
    pcall(frame.HookScript, frame, "OnDragStart", function()
        if XiusUI and XiusUI.framesUnlocked and not InCombat() then
            M:BeginDrag(entry)
        end
    end)
    pcall(frame.HookScript, frame, "OnDragStop", function()
        if entry._resaving then
            return
        end
        if M.activeDrag == entry and XiusUI and XiusUI.framesUnlocked and not InCombat() then
            M:EndDrag(entry, "OnDragStop")
        end
    end)
end

local function MoverDrag(entry, unlocked)
    local frame = entry.frame
    if type(frame) ~= "table" or not frame.SetMovable then
        return
    end
    if entry.onUnlockChanged then
        return
    end
    if InCombat() then
        XiusCore.framesUnlockQueued = unlocked and true or false
        return
    end
    if not entry.dragReady then
        entry.dragReady = true
        if frame.SetClampedToScreen then
            pcall(frame.SetClampedToScreen, frame, true)
        end
        frame:SetScript("OnDragStart", function(self)
            if not XiusCore.framesUnlocked or InCombat() then
                return
            end
            if self.StartMoving then
                self:StartMoving()
            end
        end)
        frame:SetScript("OnDragStop", function(self)
            if InCombat() then
                return
            end
            if self.StopMovingOrSizing then
                self:StopMovingOrSizing()
            end
            -- Owners that persist their own position (they pass onSave) must not also be saved by WoW's
            -- layout-local.txt, or it restores an old position over theirs on /reload.
            if entry.onSave then
                BlockLayoutLocal(self)
            end
        end)
    end
    pcall(frame.SetMovable, frame, unlocked and true or false)
    if unlocked and frame.RegisterForDrag then
        pcall(frame.RegisterForDrag, frame, "LeftButton")
    end
end

function XiusUI:RegisterMover(key, frame, label, onUnlockChanged, onReset, onSave)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    if type(label) == "function" then
        onSave = onReset
        onReset = onUnlockChanged
        onUnlockChanged = label
        label = nil
    end
    local entry = self.movers[key]
    if not entry then
        entry = {}
        self.movers[key] = entry
        self.moverOrder[#self.moverOrder + 1] = key
    end
    entry.key = key
    entry.frame = frame
    entry.label = type(label) == "string" and label or entry.label or key
    if type(onUnlockChanged) == "function" then
        entry.onUnlockChanged = onUnlockChanged
    end
    if type(onReset) == "function" then
        entry.onReset = onReset
    end
    if type(onSave) == "function" then
        entry.onSave = onSave
    end
    if key == "Marks" then
        local saved = M:ReadMarksBarSavedPos(frame)
        if saved then
            entry.savedPos = saved
        end
    end
    local unlocked = self.framesUnlocked and true or false
    if entry.onUnlockChanged then
        pcall(entry.onUnlockChanged, unlocked, entry)
    end
    MoverDrag(entry, unlocked)
    M:HookFrame(entry)
    return entry
end

function XiusUI:UnregisterMover(key)
    local entry = self.movers[key]
    if not entry then
        return
    end
    if M.selected == entry then
        M.selected = nil
    end
    self.movers[key] = nil
    for i = #self.moverOrder, 1, -1 do
        if self.moverOrder[i] == key then
            table.remove(self.moverOrder, i)
        end
    end
end

function XiusUI:ApplyRegisteredMovers(unlocked)
    unlocked = unlocked and true or false
    for i = 1, #self.moverOrder do
        local entry = self.movers[self.moverOrder[i]]
        if entry then
            if type(entry.onUnlockChanged) == "function" then
                pcall(entry.onUnlockChanged, unlocked, entry)
            end
            MoverDrag(entry, unlocked)
            M:HookFrame(entry)
        end
    end
    if not unlocked then
        M.selected = nil
        M.activeDrag = nil
        if M.dragWatcher then
            M.dragWatcher:Hide()
        end
    end
    M:RefreshGrid()
    M:RefreshBar()
end

-- Auto-hide overlays & release keyboard capture on combat start; restore on combat end or resize
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        M.activeDrag = nil
        if M.dragWatcher then M.dragWatcher:Hide() end
        M:ShowSnapGuides(nil, nil)
        if M.coordsBar then
            M.coordsBar:EnableKeyboard(false)
            M.coordsBar:Hide()
        end
        if M.gridFrame then M.gridFrame:Hide() end
        if M.highlight then M.highlight:Hide() end
    elseif XiusUI and XiusUI.framesUnlocked then
        M:RefreshGrid()
        M:RefreshBar()
    end
end)
