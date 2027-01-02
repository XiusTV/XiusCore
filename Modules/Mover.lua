local _, ns = ...

--[[
    XiusCore Unified Frame Mover (WoW Forever)
    - Public API on XiusCore.Mover:
        Register(key, frame, opts), Unregister(key), Reset(key), ResetAll(),
        ToggleUnlock(), SetUnlocked(on), IsUnlocked(), Apply(key), ApplyAll(),
        SetScale(key, scale), SetAlpha(key, alpha), SetHidden(key, hidden),
        Nudge(key, dx, dy), GetSaved(key), GetRegisteredKeys(),
        IsBlizzardEnabled(), SetBlizzardEnabled(on)
    - Weak-keyed side tables store all per-frame metadata (zero writes on Blizzard frames)
    - Profile-aware SavedVariables (XiusCoreDB.mover) + Forever-safe UnitGUID("player") overrides
    - Flat dark drag overlays shown only while unlocked; wheel-scale, right-click nudge/inspector,
      alignment grid, snap-to-grid, and automatic PLAYER_REGEN_DISABLED combat lock
]]

local pairs = pairs
local ipairs = ipairs
local type = type
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local floor = math.floor
local abs = math.abs
local max = math.max
local min = math.min
local format = string.format
local lower = string.lower
local match = string.match
local gsub = string.gsub
local sort = table.sort
local setmetatable = setmetatable

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local UnitGUID = UnitGUID
local IsShiftKeyDown = IsShiftKeyDown
local GetCurrentKeyBoardFocus = GetCurrentKeyBoardFocus
local hooksecurefunc = hooksecurefunc
local C_Timer = C_Timer

local GOLD_R, GOLD_G, GOLD_B = 1.0, 209 / 255, 0.0
local BG_R, BG_G, BG_B = 17 / 255, 19 / 255, 24 / 255
local BORDER_R, BORDER_G, BORDER_B = 74 / 255, 74 / 255, 80 / 255
local GRID_STEP = 48
local SNAP_PX = 8
local MIN_SCALE_DEF = 0.5
local MAX_SCALE_DEF = 2.0

ns.Mover = ns.Mover or {}
local Mover = ns.Mover
XiusUI.Mover = Mover
if XiusCore then
    XiusCore.Mover = Mover
end

-- Weak-keyed side tables: never write custom fields onto Blizzard-owned frames.
local frameMeta = setmetatable({}, { __mode = "k" })
local frameOverlay = setmetatable({}, { __mode = "k" })
local frameRepositionHooked = setmetatable({}, { __mode = "k" })

local legacyEntries = XiusUI.movers or {}
local registry, regOrder = {}, {}
XiusUI.movers, XiusUI.moverOrder = registry, regOrder
XiusUI.Movers, ns.Movers = Mover, Mover
local deferredApply = {}

local state = {
    unlocked = false,
    selectedKey = nil,
    reapplying = false,
    blizzardRegistered = false,
    blizzardHooksInstalled = false,
    tooltipHookInstalled = false,
    gridFrame = nil,
    nudgeBar = nil,
    tooltipAnchor = nil,
    combatPending = false,
}

---------------------------------------------------------------------------
-- Secret-Value, Combat, and Geometry Helpers
---------------------------------------------------------------------------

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

local function SafeNum(val, fallback)
    if XiusUI and XiusUI.SafeNumber then
        return XiusUI:SafeNumber(val, fallback)
    end
    if type(val) == "number" then
        return val
    end
    return fallback
end

local function SafeStr(val, fallback)
    if XiusUI and XiusUI.SafeString then
        local s = XiusUI:SafeString(val, fallback)
        if s ~= "" then
            return s
        end
        return fallback
    end
    if type(val) == "string" and val ~= "" then
        return val
    end
    return fallback
end

local function IsHiddenVal(val)
    if XiusUI and XiusUI.Hidden then
        return XiusUI:Hidden(val)
    end
    return false
end

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function Round(v)
    return floor(v + 0.5)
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
    local sw = (XiusUI and XiusUI.SafeWidth and XiusUI:SafeWidth(UIParent, 1920)) or 1920
    local sh = (XiusUI and XiusUI.SafeHeight and XiusUI:SafeHeight(UIParent, 1080)) or 1080
    if sw < 100 then sw = 1920 end
    if sh < 100 then sh = 1080 end
    return sw, sh
end

local function PlayerGUIDKey()
    if XiusUI.GetCharacterKey then return XiusUI:GetCharacterKey(true) end
    if type(UnitGUID) ~= "function" then
        return nil
    end
    local ok, guid = pcall(UnitGUID, "player")
    if not ok then
        return nil
    end
    return SafeStr(guid, nil)
end

local function ActiveProfileKey()
    if XiusUI and type(XiusUI.ActiveProfileName) == "function" then
        local ok, p = pcall(XiusUI.ActiveProfileName, XiusUI)
        local clean = ok and SafeStr(p, nil) or nil
        if clean then
            return clean
        end
    end
    return "Default"
end

---------------------------------------------------------------------------
-- SavedVariables (XiusCoreDB.mover — Profile-Aware + GUID Per-Char)
---------------------------------------------------------------------------

local function EnsureMoverDB()
    local core = (XiusUI and XiusUI.CoreDB and XiusUI:CoreDB()) or XiusCoreDB
    if type(core) ~= "table" then
        XiusCoreDB = {}
        core = XiusCoreDB
    end
    if type(core.mover) ~= "table" then
        core.mover = {}
    end
    local db = core.mover
    if db.grid == nil then db.grid = true end
    if db.snap == nil then db.snap = true end
    if type(db.snapStep) ~= "number" or db.snapStep < 1 then db.snapStep = SNAP_PX end
    if db.blizzardEnabled == nil then db.blizzardEnabled = false end
    if type(db.blizzardFrames) ~= "table" then db.blizzardFrames = {} end
    if type(db.profiles) ~= "table" then db.profiles = {} end
    if type(db.chars) ~= "table" then db.chars = {} end
    return db
end

local function GetStoreTable(entry, create)
    local db = EnsureMoverDB()
    if entry and entry.perChar then
        local guid = PlayerGUIDKey()
        if not guid then
            return nil
        end
        if type(db.chars[guid]) ~= "table" then
            if not create then return nil end
            db.chars[guid] = {}
        end
        return db.chars[guid]
    end
    local prof = ActiveProfileKey()
    if type(db.profiles[prof]) ~= "table" then
        if not create then return nil end
        db.profiles[prof] = {}
    end
    return db.profiles[prof]
end

local function Anchor(pos)
    if type(pos) ~= "table" or IsHiddenVal(pos) then return end
    local pt = SafeStr(pos.point or pos[1])
    local x, y = SafeNum(pos.x or pos[3]), SafeNum(pos.y or pos[4])
    if not pt or not x or not y then return end
    return { point = pt, relativePoint = SafeStr(pos.relativePoint or pos.relPoint or pos[2], pt),
        x = x, y = y, scale = SafeNum(pos.scale), alpha = SafeNum(pos.alpha), hidden = pos.hidden == true }
end

local function ReadPoint(frame)
    if not frame or not frame.GetPoint then return end
    local ok, pt, rel, rp, x, y = pcall(frame.GetPoint, frame, 1)
    if not ok or IsHiddenVal(rel) or (rel and rel ~= UIParent)
        or IsHiddenVal(pt) or IsHiddenVal(rp) or IsHiddenVal(x) or IsHiddenVal(y) then return end
    return Anchor({pt, rp, x, y})
end

local function Imports(entry)
    local db = EnsureMoverDB()
    db.imported = db.imported or {}
    local scope = entry.perChar and ("char:" .. (PlayerGUIDKey() or "")) or ("profile:" .. ActiveProfileKey())
    db.imported[scope] = db.imported[scope] or {}
    return db.imported[scope]
end

function Mover:GetSaved(key)
    local entry = registry[key]
    if not entry then return end
    local store = GetStoreTable(entry, false)
    if store and type(store[key]) == "table" then
        local saved = store[key]
        if not saved.point or saved.relPoint then
            local converted = Anchor(saved)
            if converted then store[key] = converted end
        end
        return store[key]
    end
    if not entry.legacy and not entry.legacyPos then return end
    store = GetStoreTable(entry, true)
    if not store then return end
    local db = EnsureMoverDB()
    local core = XiusUI.CoreDB and XiusUI:CoreDB() or XiusCoreDB
    -- Mark the import per store so a later Reset cannot resurrect an old anchor.
    local imported = Imports(entry)
    if imported[key] then return end
    local old = legacyEntries[key] or (type(core.movers) == "table" and core.movers[key])
    local pos = Anchor(entry.legacyPos) or Anchor(type(old) == "table" and (old.savedPos or old))
        or Anchor(type(db.anchors) == "table" and db.anchors[key])
        or Anchor(type(core.anchors) == "table" and core.anchors[key])
    if not pos and entry.legacy then pos = ReadPoint(entry.frame) end
    if pos then
        store[key] = pos
        imported[key] = true
    end
    return pos
end

local function WriteSaved(entry, data)
    if not entry then
        return
    end
    local store = GetStoreTable(entry, true)
    if not store then
        return
    end
    store[entry.key] = data
end

local function ClearSaved(entry)
    if not entry then
        return
    end
    local store = GetStoreTable(entry, false)
    if store then
        store[entry.key] = nil
    end
end

---------------------------------------------------------------------------
-- Frame Resolution & Original State Capture (Side Tables Only)
---------------------------------------------------------------------------

local function ResolveTargetFrame(entry)
    if not entry then
        return nil
    end
    local f = entry.frame
    if type(f) == "table" and f.GetObjectType then
        return f
    end
    if type(entry.frameName) == "string" and entry.frameName ~= "" then
        local found = _G[entry.frameName]
        if type(found) == "table" and found.GetObjectType then
            entry.frame = found
            return found
        end
    end
    if type(entry.fallbackName) == "string" and entry.fallbackName ~= "" then
        local found = _G[entry.fallbackName]
        if type(found) == "table" and found.GetObjectType then
            entry.frame = found
            return found
        end
    end
    return nil
end

local function CaptureOriginal(entry, frame)
    if not entry or not frame then
        return nil
    end
    local meta = frameMeta[frame]
    if not meta then
        meta = { key = entry.key, isBlizzard = entry.isBlizzard and true or false }
        frameMeta[frame] = meta
    end
    if meta.original then
        return meta
    end

    local orig = {
        point = entry.defaultPoint or "CENTER",
        relativeTo = UIParent,
        relativePoint = entry.defaultRelativePoint or entry.defaultPoint or "CENTER",
        x = entry.defaultX or 0,
        y = entry.defaultY or 0,
        scale = entry.defaultScale or 1,
        alpha = entry.defaultAlpha or 1,
    }
    if not entry.defaultPoint and frame.GetPoint then
        local ok, pt, rel, relPt, x, y = pcall(frame.GetPoint, frame, 1)
        if ok and type(pt) == "string" and not IsHiddenVal(pt) and not IsHiddenVal(relPt) then
            orig.point = pt
            orig.relativeTo = (type(rel) == "table" and not IsHiddenVal(rel)) and rel or UIParent
            orig.relativePoint = type(relPt) == "string" and relPt or pt
            orig.x = SafeNum(x, 0) or 0
            orig.y = SafeNum(y, 0) or 0
        end
    end
    if not entry.defaultScale and frame.GetScale then
        local okS, sc = pcall(frame.GetScale, frame)
        local n = okS and SafeNum(sc, nil) or nil
        if n and n > 0 then
            orig.scale = n
        end
    end
    if not entry.defaultAlpha and frame.GetAlpha then
        local okA, al = pcall(frame.GetAlpha, frame)
        local n = okA and SafeNum(al, nil) or nil
        if n and n >= 0 then
            orig.alpha = n
        end
    end
    meta.original = orig
    return meta
end

local function GetFrameRectUIParent(frame)
    if type(frame) ~= "table" or not XiusUI or not XiusUI.SafeRect then
        return nil
    end
    local l, b, w, h = XiusUI:SafeRect(frame)
    if not (l and b and w and h and w > 0 and h > 0) then
        return nil
    end
    local uiScale = 1
    if UIParent and UIParent.GetEffectiveScale then
        local okU, us = pcall(UIParent.GetEffectiveScale, UIParent)
        us = okU and SafeNum(us, 1) or 1
        if us and us > 0 then uiScale = us end
    end
    local fScale = 1
    if frame.GetEffectiveScale then
        local okF, fs = pcall(frame.GetEffectiveScale, frame)
        fs = okF and SafeNum(fs, 1) or 1
        if fs and fs > 0 then fScale = fs end
    end
    local ratio = fScale / uiScale
    return l * ratio, b * ratio, w * ratio, h * ratio
end

---------------------------------------------------------------------------
-- Combat-Safe Apply & Restore
---------------------------------------------------------------------------

-- Latest layout per owner wins. Ordered edits (e.g. two nudges) are replayed separately.
local layouts, edits = {}, {}
function Mover:Defer(owner, fn)
    if not InCombat() then return false end
    layouts[owner] = fn
    return true
end

local function Later(fn)
    edits[#edits + 1] = fn
    return true
end

function Mover:SyncSavedPosition(key, point, relativePoint, x, y)
    local entry = registry[key]
    if not entry then return end
    local pos = Anchor({point, relativePoint, x, y})
    if not pos then return end
    local saved = self:GetSaved(key) or {}
    saved.point, saved.relativePoint, saved.x, saved.y = pos.point, pos.relativePoint, pos.x, pos.y
    WriteSaved(entry, saved)
end

function Mover:ClearSavedPosition(key)
    local entry = registry[key]
    if entry then
        Imports(entry)[key] = true
        entry.legacyPos = nil
        ClearSaved(entry)
    end
end

function Mover:CapturePosition(key)
    local entry = registry[key]
    if not entry then return end
    if InCombat() then return Later(function() self:CapturePosition(key) end) end
    local pos = ReadPoint(entry.frame)
    if pos then self:SyncSavedPosition(key, pos.point, pos.relativePoint, pos.x, pos.y) end
end

local function SaveOwner(entry)
    local frame = entry.frame
    local pos = ReadPoint(frame)
    if not pos then return end
    if entry.onSave then
        pcall(entry.onSave, frame, pos.point, pos.relativePoint, pos.x, pos.y)
    end
    Mover:CapturePosition(entry.key)
end

function Mover:SetDefaultPosition(key, pt, rp, x, y)
    local entry = registry[key]
    local meta = entry and frameMeta[entry.frame]
    if meta and meta.original then
        local orig = meta.original
        orig.point, orig.relativeTo, orig.relativePoint, orig.x, orig.y = pt, UIParent, rp or pt, x, y
    end
end

local function QueueDeferredApply(key)
    deferredApply[key] = true
    state.combatPending = true
end

local function SafeApplyFrame(entry, saved)
    local frame = ResolveTargetFrame(entry)
    if not entry or not frame then
        return false
    end
    if InCombat() then
        QueueDeferredApply(entry.key)
        return false
    end

    local meta = CaptureOriginal(entry, frame)
    if not saved then
        return true
    end

    state.reapplying = true
    if type(saved.scale) == "number" and saved.scale > 0 and frame.SetScale then
        local sc = Clamp(saved.scale, entry.minScale, entry.maxScale)
        pcall(frame.SetScale, frame, sc)
    end
    if type(saved.point) == "string" and frame.ClearAllPoints and frame.SetPoint then
        if not entry.isBlizzard and frame.SetDontSavePosition then
            pcall(frame.SetDontSavePosition, frame, true)
        end
        pcall(frame.ClearAllPoints, frame)
        pcall(
            frame.SetPoint,
            frame,
            saved.point,
            UIParent,
            saved.relativePoint or saved.point,
            SafeNum(saved.x, 0) or 0,
            SafeNum(saved.y, 0) or 0
        )
    end
    if saved.hidden then
        if entry.isBlizzard then
            -- Avoid tainting Blizzard secure show/hide state; fade & disable mouse cleanly.
            if frame.SetAlpha then pcall(frame.SetAlpha, frame, 0) end
        elseif frame.Hide then
            pcall(frame.Hide, frame)
        end
    else
        local targetAlpha = Clamp(SafeNum(saved.alpha, meta and meta.original and meta.original.alpha or 1) or 1, 0.1, 1)
        if frame.SetAlpha and (saved.alpha or entry.wasHidden) then
            pcall(frame.SetAlpha, frame, targetAlpha)
        end
        if not entry.isBlizzard and frame.Show and entry.showOnRestore then
            pcall(frame.Show, frame)
        end
    end
    entry.wasHidden = saved.hidden
    state.reapplying = false

    if type(entry.onApply) == "function" then
        pcall(entry.onApply, frame, saved)
    end
    return true
end

function Mover:Apply(key)
    local entry = registry[key]
    if not entry then
        return false
    end
    if entry.isBlizzard and not self:IsBlizzardFrameEnabled(key) then
        return false
    end
    local saved = self:GetSaved(key)
    if not saved then
        return false
    end
    return SafeApplyFrame(entry, saved)
end

function Mover:ApplyAll()
    for i = 1, #regOrder do
        local key = regOrder[i]
        local entry = registry[key]
        if entry and (not entry.isBlizzard or self:IsBlizzardFrameEnabled(key)) then
            local saved = self:GetSaved(key)
            if saved then
                SafeApplyFrame(entry, saved)
            end
        end
    end
end

local function HookBlizzardReposition(entry, frame)
    if not entry or not entry.isBlizzard or not frame then
        return
    end
    if frameRepositionHooked[frame] then
        return
    end
    frameRepositionHooked[frame] = true
    if type(frame.SetPoint) == "function" then
        hooksecurefunc(frame, "SetPoint", function()
            if state.reapplying then
                return
            end
            if not Mover:IsBlizzardFrameEnabled(entry.key) then
                return
            end
            local saved = Mover:GetSaved(entry.key)
            if not saved or not saved.point then
                return
            end
            if InCombat() then
                QueueDeferredApply(entry.key)
                return
            end
            SafeApplyFrame(entry, saved)
        end)
    end
end

---------------------------------------------------------------------------
-- Grid Overlay (Shown Behind Overlays Only While Unlocked)
---------------------------------------------------------------------------

local function EnsureGrid()
    if state.gridFrame then
        return state.gridFrame
    end
    local grid = CreateFrame("Frame", "XiusCoreMoverUnifiedGrid", UIParent)
    grid:SetAllPoints(UIParent)
    grid:SetFrameStrata("BACKGROUND")
    grid:SetFrameLevel(1)
    grid:EnableMouse(false)
    grid:Hide()
    grid.lines = {}
    state.gridFrame = grid
    return grid
end

local function LayoutGrid()
    local grid = EnsureGrid()
    local sw, sh = ScreenSize()
    local halfW, halfH = sw * 0.5, sh * 0.5
    local lines = grid.lines
    local used = 0

    local function Line()
        used = used + 1
        local tex = lines[used]
        if not tex then
            tex = grid:CreateTexture(nil, "ARTWORK")
            lines[used] = tex
        end
        tex:Show()
        return tex
    end

    local cols = floor(halfW / GRID_STEP)
    for i = -cols, cols do
        if i ~= 0 then
            local t = Line()
            t:ClearAllPoints()
            t:SetWidth(1)
            t:SetPoint("TOP", grid, "TOP", i * GRID_STEP, 0)
            t:SetPoint("BOTTOM", grid, "BOTTOM", i * GRID_STEP, 0)
            Paint(t, 0.65, 0.58, 0.35, 0.11)
        end
    end
    local rows = floor(halfH / GRID_STEP)
    for i = -rows, rows do
        if i ~= 0 then
            local t = Line()
            t:ClearAllPoints()
            t:SetHeight(1)
            t:SetPoint("LEFT", grid, "LEFT", 0, i * GRID_STEP)
            t:SetPoint("RIGHT", grid, "RIGHT", 0, i * GRID_STEP)
            Paint(t, 0.65, 0.58, 0.35, 0.11)
        end
    end
    local cx = Line()
    cx:ClearAllPoints()
    cx:SetWidth(1)
    cx:SetPoint("TOP", grid, "TOP", 0, 0)
    cx:SetPoint("BOTTOM", grid, "BOTTOM", 0, 0)
    Paint(cx, GOLD_R, GOLD_G, GOLD_B, 0.38)

    local cy = Line()
    cy:ClearAllPoints()
    cy:SetHeight(1)
    cy:SetPoint("LEFT", grid, "LEFT", 0, 0)
    cy:SetPoint("RIGHT", grid, "RIGHT", 0, 0)
    Paint(cy, GOLD_R, GOLD_G, GOLD_B, 0.38)

    for i = used + 1, #lines do
        lines[i]:Hide()
    end
end

local function RefreshGrid()
    if Mover:Defer("grid", RefreshGrid) then return end
    local db = EnsureMoverDB()
    if state.unlocked and db.grid and not InCombat() then
        LayoutGrid()
        state.gridFrame:Show()
    elseif state.gridFrame then
        state.gridFrame:Hide()
    end
end

---------------------------------------------------------------------------
-- Compact Nudge & Inspector Bar (Right-Click Overlay)
---------------------------------------------------------------------------

local function MakeFlatBtn(parent, text, w, onClick, tip)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w, 20)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, 0.13, 0.14, 0.18, 1)
    btn.bg = bg
    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    fs:SetText(text)
    fs:SetTextColor(0.95, 0.95, 0.97)
    btn.label = fs
    btn:SetScript("OnEnter", function(self)
        Paint(self.bg, 0.24, 0.20, 0.10, 1)
        self.label:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
        if tip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        Paint(self.bg, 0.13, 0.14, 0.18, 1)
        self.label:SetTextColor(0.95, 0.95, 0.97)
        if GameTooltip then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function RefreshNudgeBar()
    if Mover:Defer("bar", RefreshNudgeBar) then return end
    local bar = state.nudgeBar
    if not bar then
        return
    end
    if not state.unlocked or InCombat() or not state.selectedKey then
        bar:EnableKeyboard(false)
        bar:Hide()
        return
    end
    local entry = registry[state.selectedKey]
    if not entry then
        bar:EnableKeyboard(false)
        bar:Hide()
        return
    end
    local saved = Mover:GetSaved(entry.key)
    local sc = (saved and saved.scale) or entry.defaultScale or 1
    local al = (saved and saved.alpha) or entry.defaultAlpha or 1
    local hidden = saved and saved.hidden and true or false
    local x = saved and Round(saved.x or 0) or 0
    local y = saved and Round(saved.y or 0) or 0
    bar.titleFS:SetText(format("%s  |cffcccccc(%d, %d)  %.2fx  %d%%|r", entry.label, x, y, sc, Round(al * 100)))
    bar.hideBtn.label:SetText(hidden and "Show" or "Hide")
    local db = EnsureMoverDB()
    bar.gridBtn.label:SetText(db.grid and "Grid:On" or "Grid:Off")
    bar.snapBtn.label:SetText(db.snap and "Snap:On" or "Snap:Off")
    bar:EnableKeyboard(true)
    bar:Show()
end

local function EnsureNudgeBar()
    if state.nudgeBar then
        return state.nudgeBar
    end
    local bar = CreateFrame("Frame", "XiusCoreMoverNudgeBar", UIParent, "BackdropTemplate")
    bar:SetSize(468, 54)
    bar:SetPoint("TOP", UIParent, "TOP", 0, -48)
    bar:SetFrameStrata("DIALOG")
    bar:SetFrameLevel(120)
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
    if bar.SetBackdrop then
        bar:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        bar:SetBackdropColor(BG_R, BG_G, BG_B, 0.95)
        bar:SetBackdropBorderColor(GOLD_R, GOLD_G, GOLD_B, 0.90)
    end

    local titleFS = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetPoint("TOPLEFT", bar, "TOPLEFT", 8, -6)
    titleFS:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -8, -6)
    titleFS:SetJustifyH("LEFT")
    titleFS:SetWordWrap(false)
    titleFS:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
    bar.titleFS = titleFS

    local function Nudge(dx, dy)
        if not state.selectedKey then return end
        local mult = (IsShiftKeyDown and IsShiftKeyDown()) and 10 or 1
        Mover:Nudge(state.selectedKey, dx * mult, dy * mult)
    end

    local bL = MakeFlatBtn(bar, "<", 20, function() Nudge(-1, 0) end, "Nudge Left 1px (Shift: 10px)")
    bL:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 8, 6)
    local bU = MakeFlatBtn(bar, "^", 20, function() Nudge(0, 1) end, "Nudge Up 1px (Shift: 10px)")
    bU:SetPoint("LEFT", bL, "RIGHT", 2, 0)
    local bD = MakeFlatBtn(bar, "v", 20, function() Nudge(0, -1) end, "Nudge Down 1px (Shift: 10px)")
    bD:SetPoint("LEFT", bU, "RIGHT", 2, 0)
    local bR = MakeFlatBtn(bar, ">", 20, function() Nudge(1, 0) end, "Nudge Right 1px (Shift: 10px)")
    bR:SetPoint("LEFT", bD, "RIGHT", 2, 0)

    local sDown = MakeFlatBtn(bar, "S-", 24, function()
        if not state.selectedKey then return end
        local saved = Mover:GetSaved(state.selectedKey)
        local cur = (saved and saved.scale) or 1
        local step = (IsShiftKeyDown and IsShiftKeyDown()) and 0.01 or 0.05
        Mover:SetScale(state.selectedKey, cur - step)
    end, "Decrease Scale (Shift: 0.01)")
    sDown:SetPoint("LEFT", bR, "RIGHT", 6, 0)

    local sUp = MakeFlatBtn(bar, "S+", 24, function()
        if not state.selectedKey then return end
        local saved = Mover:GetSaved(state.selectedKey)
        local cur = (saved and saved.scale) or 1
        local step = (IsShiftKeyDown and IsShiftKeyDown()) and 0.01 or 0.05
        Mover:SetScale(state.selectedKey, cur + step)
    end, "Increase Scale (Shift: 0.01)")
    sUp:SetPoint("LEFT", sDown, "RIGHT", 2, 0)

    local aDown = MakeFlatBtn(bar, "A-", 24, function()
        if not state.selectedKey then return end
        local saved = Mover:GetSaved(state.selectedKey)
        local cur = (saved and saved.alpha) or 1
        Mover:SetAlpha(state.selectedKey, cur - 0.1)
    end, "Decrease Alpha (-10%)")
    aDown:SetPoint("LEFT", sUp, "RIGHT", 6, 0)

    local aUp = MakeFlatBtn(bar, "A+", 24, function()
        if not state.selectedKey then return end
        local saved = Mover:GetSaved(state.selectedKey)
        local cur = (saved and saved.alpha) or 1
        Mover:SetAlpha(state.selectedKey, cur + 0.1)
    end, "Increase Alpha (+10%)")
    aUp:SetPoint("LEFT", aDown, "RIGHT", 2, 0)

    local hideBtn = MakeFlatBtn(bar, "Hide", 40, function()
        if not state.selectedKey then return end
        local saved = Mover:GetSaved(state.selectedKey)
        Mover:SetHidden(state.selectedKey, not (saved and saved.hidden))
    end, "Toggle Frame Visibility")
    hideBtn:SetPoint("LEFT", aUp, "RIGHT", 6, 0)
    bar.hideBtn = hideBtn

    local resetBtn = MakeFlatBtn(bar, "Reset", 44, function()
        if state.selectedKey then
            Mover:Reset(state.selectedKey)
        end
    end, "Reset Selected Frame")
    resetBtn:SetPoint("LEFT", hideBtn, "RIGHT", 4, 0)

    local gridBtn = MakeFlatBtn(bar, "Grid:On", 52, function()
        local db = EnsureMoverDB()
        db.grid = not db.grid
        RefreshGrid()
        RefreshNudgeBar()
    end, "Toggle Alignment Grid")
    gridBtn:SetPoint("LEFT", resetBtn, "RIGHT", 4, 0)
    bar.gridBtn = gridBtn

    local snapBtn = MakeFlatBtn(bar, "Snap:On", 54, function()
        local db = EnsureMoverDB()
        db.snap = not db.snap
        RefreshNudgeBar()
    end, "Toggle Grid Snapping")
    snapBtn:SetPoint("LEFT", gridBtn, "RIGHT", 4, 0)
    bar.snapBtn = snapBtn

    local lockBtn = MakeFlatBtn(bar, "Lock", 38, function()
        Mover:SetUnlocked(false)
    end, "Lock All Frames (/xmove)")
    lockBtn:SetPoint("LEFT", snapBtn, "RIGHT", 4, 0)

    bar:SetScript("OnKeyDown", function(self, key)
        if InCombat() or not state.unlocked or not state.selectedKey then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
            return
        end
        if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil then
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
            return
        end
        local handled = false
        if key == "LEFT" then Nudge(-1, 0); handled = true
        elseif key == "RIGHT" then Nudge(1, 0); handled = true
        elseif key == "UP" then Nudge(0, 1); handled = true
        elseif key == "DOWN" then Nudge(0, -1); handled = true
        elseif key == "ESCAPE" then Mover:SetUnlocked(false); handled = true
        end
        if self.SetPropagateKeyboardInput then
            pcall(self.SetPropagateKeyboardInput, self, not handled)
        end
    end)

    bar:Hide()
    state.nudgeBar = bar
    return bar
end

---------------------------------------------------------------------------
-- Drag Overlay Frames (Flat Dark Xius Styling — Created Lazily on Unlock)
---------------------------------------------------------------------------

local function UpdateOverlayVisual(entry)
    if not entry then
        return
    end
    local frame = ResolveTargetFrame(entry)
    local ov = frame and frameOverlay[frame]
    if not ov then
        return
    end
    local saved = Mover:GetSaved(entry.key)
    local sc = (saved and saved.scale) or entry.defaultScale or 1
    local isSelected = (state.selectedKey == entry.key)
    local core = _G.XiusCore
    local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
    if ov.SetBackdropColor then
        if tok then
            ov:SetBackdropColor(tok.panelR, tok.panelG, tok.panelB, 0.78)
        else
            ov:SetBackdropColor(BG_R, BG_G, BG_B, 0.76)
        end
    end
    if ov.SetBackdropBorderColor then
        if isSelected then
            if tok then
                ov:SetBackdropBorderColor(tok.accentR, tok.accentG, tok.accentB, 0.98)
            else
                ov:SetBackdropBorderColor(GOLD_R, GOLD_G, GOLD_B, 0.95)
            end
        else
            if tok then
                ov:SetBackdropBorderColor(tok.borderR, tok.borderG, tok.borderB, 0.90)
            else
                ov:SetBackdropBorderColor(BORDER_R, BORDER_G, BORDER_B, 0.90)
            end
        end
    end
    if ov.labelFS and tok then
        ov.labelFS:SetTextColor(tok.textR, tok.textG, tok.textB, tok.textA)
    end
    local hiddenTag = (saved and saved.hidden) and " |cffff6666[Hidden]|r" or ""
    ov.labelFS:SetText(format("%s%s\n|cffaaaaaa%.2fx|r", entry.label, hiddenTag, sc))
end

local function SyncOverlayToFrame(entry)
    if InCombat() then return end
    local frame = ResolveTargetFrame(entry)
    local ov = frame and frameOverlay[frame]
    if not entry or not frame or not ov then
        return
    end
    local l, b, w, h = GetFrameRectUIParent(frame)
    if l and b and w and h then
        ov:ClearAllPoints()
        ov:SetSize(max(44, Round(w)), max(22, Round(h)))
        ov:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", Round(l), Round(b))
    else
        local saved = Mover:GetSaved(entry.key)
        ov:ClearAllPoints()
        ov:SetSize(120, 32)
        if saved and saved.point then
            ov:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
        else
            ov:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
    end
    UpdateOverlayVisual(entry)
end

local function CommitOverlayPosition(entry, ov)
    if InCombat() or not entry or not ov then
        return
    end
    local l, b, w, h = GetFrameRectUIParent(ov)
    if not l then
        return
    end
    local sw, sh = ScreenSize()
    local cx = (l + w * 0.5) - (sw * 0.5)
    local cy = (b + h * 0.5) - (sh * 0.5)
    local db = EnsureMoverDB()
    if db.snap then
        local step = db.snapStep or SNAP_PX
        if abs(cx) <= step then
            cx = 0
        else
            cx = Round(cx / step) * step
        end
        if abs(cy) <= step then
            cy = 0
        else
            cy = Round(cy / step) * step
        end
    else
        cx = Round(cx)
        cy = Round(cy)
    end

    local saved = Mover:GetSaved(entry.key)
    local sc = (saved and saved.scale) or entry.defaultScale or 1
    local al = saved and saved.alpha
    local hidden = (saved and saved.hidden) or false

    local nextData = {
        point = "CENTER",
        relativePoint = "CENTER",
        x = cx / sc,
        y = cy / sc,
        scale = sc,
        alpha = al,
        hidden = hidden,
    }
    WriteSaved(entry, nextData)
    SafeApplyFrame(entry, nextData)
    SaveOwner(entry)
    SyncOverlayToFrame(entry)
    RefreshNudgeBar()
end

local function EnsureOverlay(entry)
    if not entry then
        return nil
    end
    local frame = ResolveTargetFrame(entry)
    if not frame then
        return nil
    end
    CaptureOriginal(entry, frame)
    local ov = frameOverlay[frame]
    if ov then
        return ov
    end

    local overlay = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    overlay:SetFrameStrata("DIALOG")
    overlay:SetFrameLevel(80)
    overlay:SetClampedToScreen(true)
    overlay:EnableMouse(true)
    overlay:EnableMouseWheel(true)
    overlay:SetMovable(true)
    overlay:RegisterForDrag("LeftButton")
    if overlay.SetBackdrop then
        overlay:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        overlay:SetBackdropColor(BG_R, BG_G, BG_B, 0.78)
        overlay:SetBackdropBorderColor(BORDER_R, BORDER_G, BORDER_B, 0.90)
    end

    local lbl = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    lbl:SetJustifyH("CENTER")
    lbl:SetTextColor(1, 1, 1)
    overlay.labelFS = lbl

    overlay:SetScript("OnDragStart", function(self)
        if InCombat() or not state.unlocked then return end
        state.selectedKey = entry.key
        for i = 1, #regOrder do
            UpdateOverlayVisual(registry[regOrder[i]])
        end
        self:StartMoving()
    end)

    overlay:SetScript("OnDragStop", function(self)
        if InCombat() then
            Later(function() self:StopMovingOrSizing() end)
            return
        end
        self:StopMovingOrSizing()
        if not state.unlocked then return end
        CommitOverlayPosition(entry, self)
    end)

    overlay:SetScript("OnMouseUp", function(_, button)
        if InCombat() or not state.unlocked then return end
        state.selectedKey = entry.key
        for i = 1, #regOrder do
            UpdateOverlayVisual(registry[regOrder[i]])
        end
        if button == "RightButton" then
            if IsShiftKeyDown and IsShiftKeyDown() then
                Mover:Reset(entry.key)
            else
                EnsureNudgeBar()
                RefreshNudgeBar()
            end
        else
            EnsureNudgeBar()
            RefreshNudgeBar()
        end
    end)

    overlay:SetScript("OnMouseWheel", function(_, delta)
        if InCombat() or not state.unlocked then return end
        state.selectedKey = entry.key
        local saved = Mover:GetSaved(entry.key)
        local cur = (saved and saved.scale) or entry.defaultScale or 1
        local step = (IsShiftKeyDown and IsShiftKeyDown()) and 0.01 or 0.05
        Mover:SetScale(entry.key, cur + (delta * step))
    end)

    overlay:SetScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(GOLD_R, GOLD_G, GOLD_B, 1)
        end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(entry.label, GOLD_R, GOLD_G, GOLD_B)
            GameTooltip:AddLine("Left-Drag: Move  |  Wheel: Scale (Shift: 0.01)", 0.9, 0.9, 0.9)
            GameTooltip:AddLine("Right-Click: Nudge Bar  |  Shift+Right-Click: Reset", 0.75, 0.75, 0.75)
            GameTooltip:Show()
        end
    end)

    overlay:SetScript("OnLeave", function()
        UpdateOverlayVisual(entry)
        if GameTooltip then GameTooltip:Hide() end
    end)

    overlay:Hide()
    frameOverlay[frame] = overlay
    return overlay
end

local function RefreshAllOverlays()
    if Mover:Defer("overlays", RefreshAllOverlays) then return end
    for i = 1, #regOrder do
        local entry = registry[regOrder[i]]
        if entry then
            local frame = ResolveTargetFrame(entry)
            local allowed = (not entry.isBlizzard) or Mover:IsBlizzardFrameEnabled(entry.key)
            if state.unlocked and not InCombat() and allowed and frame then
                local ov = EnsureOverlay(entry)
                if ov then
                    SyncOverlayToFrame(entry)
                    ov:Show()
                end
            elseif frame and frameOverlay[frame] then
                frameOverlay[frame]:Hide()
            end
        end
    end
    RefreshGrid()
    RefreshNudgeBar()
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

-- Addon HUDs keep their own drag policy and native SavedVariables mirror.
function Mover:BindHUD(key, frame, opts)
    local entry = self:Register(key, frame, opts)
    if not entry then return end
    if opts.defaultPoint and not self:GetSaved(key) then
        local function PlaceDefault()
            if registry[key] ~= entry or self:GetSaved(key) then return end
            local point = frame:GetPoint(1)
            if IsHiddenVal(point) or point then return end
            frame:SetPoint(opts.defaultPoint, UIParent, opts.defaultRelativePoint or opts.defaultPoint,
                opts.defaultX or 0, opts.defaultY or 0)
        end
        if not self:Defer(frame, PlaceDefault) then PlaceDefault() end
    end
    local function Finish()
        if not entry.dragging then return end
        entry.dragging = false
        frame:StopMovingOrSizing()
        if opts.onStop then opts.onStop(frame) end
        SaveOwner(entry)
    end
    frame:SetScript("OnDragStart", function()
        if InCombat() or (opts.canDrag and not opts.canDrag()) then return end
        if opts.onStart then opts.onStart(frame) end
        entry.dragging = true
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        if entry.dragging and not self:Defer(entry, Finish) then Finish() end
    end)
    return entry
end

function Mover:SetGridEnabled(on)
    if EnsureMoverDB().grid == (on and true or false) then return end
    EnsureMoverDB().grid = on and true or false
    RefreshGrid()
end
function Mover:SetSnapEnabled(on)
    EnsureMoverDB().snap = on and true or false
end
function Mover:GridEnabled() return EnsureMoverDB().grid end
function Mover:SnapEnabled() return EnsureMoverDB().snap end
function Mover:SelectKey(key)
    if state.unlocked and not InCombat() and registry[key] then
        state.selectedKey = key
        EnsureNudgeBar()
        RefreshNudgeBar()
    end
end
Mover.BeginDragKey = Mover.SelectKey
function Mover:EndDragKey(key) self:CapturePosition(key) end

function Mover:Register(key, frame, opts)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    opts = type(opts) == "table" and opts or {}

    local entry = registry[key]
    if not entry then
        entry = { key = key }
        registry[key] = entry
        regOrder[#regOrder + 1] = key
    end

    if entry.frame and type(frame) == "table" and entry.frame ~= frame then
        local old = frameOverlay[entry.frame]
        if old then
            if not self:Defer(old, function() old:Hide() end) then old:Hide() end
            frameOverlay[entry.frame] = nil
        end
    end
    if type(frame) == "string" then
        entry.frameName = frame
        entry.frame = _G[frame]
    elseif type(frame) == "table" then
        entry.frame = frame
    end

    entry.fallbackName = opts.fallbackName or entry.fallbackName
    entry.label = SafeStr(opts.label, entry.label or key)
    entry.defaultPoint = opts.defaultPoint or entry.defaultPoint
    entry.defaultRelativePoint = opts.defaultRelativePoint or entry.defaultRelativePoint
    entry.defaultX = opts.defaultX ~= nil and opts.defaultX or entry.defaultX
    entry.defaultY = opts.defaultY ~= nil and opts.defaultY or entry.defaultY
    local sc = entry.frame and entry.frame.GetScale and SafeNum(entry.frame:GetScale())
    entry.defaultScale = SafeNum(opts.defaultScale, entry.defaultScale or sc or 1)
    entry.defaultAlpha = SafeNum(opts.defaultAlpha, entry.defaultAlpha or 1)
    entry.legacy = opts.legacy
    entry.legacyPos = opts.legacyPos
    entry.onSave = opts.onSave or entry.onSave
    entry.onUnlockChanged = opts.onUnlockChanged or entry.onUnlockChanged
    entry.minScale = SafeNum(opts.minScale, entry.minScale or MIN_SCALE_DEF) or MIN_SCALE_DEF
    entry.maxScale = SafeNum(opts.maxScale, entry.maxScale or MAX_SCALE_DEF) or MAX_SCALE_DEF
    entry.combatSafe = opts.combatSafe and true or false
    entry.isBlizzard = opts.isBlizzard and true or false
    entry.perChar = opts.perChar and true or false
    entry.showOnRestore = opts.showOnRestore and true or false
    entry.onApply = type(opts.onApply) == "function" and opts.onApply or entry.onApply
    entry.onReset = type(opts.onReset) == "function" and opts.onReset or entry.onReset

    local resolved = ResolveTargetFrame(entry)
    if resolved then
        local meta = CaptureOriginal(entry, resolved)
        if entry.legacy and meta and not meta.dragHook and resolved.HookScript then
            meta.dragHook = true
            resolved:HookScript("OnDragStop", function(f)
                local active = registry[key]
                if active and active.frame == f then Mover:CapturePosition(key) end
            end)
        end
        if entry.isBlizzard then
            HookBlizzardReposition(entry, resolved)
        end
        local saved = self:GetSaved(key)
        if saved and (not entry.isBlizzard or self:IsBlizzardFrameEnabled(key)) then
            SafeApplyFrame(entry, saved)
        end
    end
    if state.unlocked then
        RefreshAllOverlays()
    end
    return entry
end

function Mover:Unregister(key)
    local entry = registry[key]
    if not entry then
        return
    end
    if InCombat() then return Later(function() if registry[key] == entry then self:Unregister(key) end end) end
    local frame = ResolveTargetFrame(entry)
    if frame and frameOverlay[frame] then
        frameOverlay[frame]:Hide()
        frameOverlay[frame] = nil
    end
    if state.selectedKey == key then
        state.selectedKey = nil
    end
    registry[key] = nil
    for i = #regOrder, 1, -1 do
        if regOrder[i] == key then
            table.remove(regOrder, i)
        end
    end
    RefreshNudgeBar()
end

function Mover:Reset(key)
    local entry = registry[key]
    if not entry then
        return false
    end
    if InCombat() then return Later(function() self:Reset(key) end) end
    self:ClearSavedPosition(key)
    local frame = ResolveTargetFrame(entry)
    local meta = frame and frameMeta[frame]
    local orig = meta and meta.original
    if frame and orig then
        state.reapplying = true
        if frame.SetScale then pcall(frame.SetScale, frame, orig.scale or 1) end
        if frame.SetAlpha then pcall(frame.SetAlpha, frame, orig.alpha or 1) end
        if frame.ClearAllPoints and frame.SetPoint then
            pcall(frame.ClearAllPoints, frame)
            pcall(frame.SetPoint, frame, orig.point, orig.relativeTo or UIParent, orig.relativePoint or orig.point, orig.x or 0, orig.y or 0)
        end
        state.reapplying = false
    end
    if type(entry.onReset) == "function" then
        pcall(entry.onReset, frame, entry)
    end
    if state.unlocked then
        SyncOverlayToFrame(entry)
        RefreshNudgeBar()
    end
    if XiusUI and XiusUI.Print then
        XiusUI:Print(format("Reset mover |cffFFD100%s|r.", entry.label))
    end
    return true
end

function Mover:ResetAll()
    if InCombat() then return Later(function() self:ResetAll() end) end
    for i = 1, #regOrder do
        self:Reset(regOrder[i])
    end
    return true
end

local function EnsureSavedRecord(entry)
    if not entry then
        return { point = "CENTER", relativePoint = "CENTER", x = 0, y = 0, scale = 1, alpha = 1, hidden = false }
    end
    local saved = Mover:GetSaved(entry.key)
    if saved then
        return saved
    end
    local frame = ResolveTargetFrame(entry)
    local cx, cy = 0, 0
    if frame then
        local l, b, w, h = GetFrameRectUIParent(frame)
        if l and b and w and h then
            local sw, sh = ScreenSize()
            cx = Round((l + w * 0.5) - (sw * 0.5))
            cy = Round((b + h * 0.5) - (sh * 0.5))
        end
    end
    local sc = entry.defaultScale or 1
    local rec = {
        point = "CENTER",
        relativePoint = "CENTER",
        x = cx / sc,
        y = cy / sc,
        scale = sc,
        alpha = nil,
        hidden = false,
    }
    WriteSaved(entry, rec)
    return rec
end

function Mover:SetScale(key, scale)
    local entry = registry[key]
    if not entry then return false end
    if InCombat() then return Later(function() self:SetScale(key, scale) end) end
    local rec = EnsureSavedRecord(entry)
    local clamped = Round(Clamp(SafeNum(scale, 1) or 1, entry.minScale, entry.maxScale) * 100) / 100
    rec.scale = clamped
    WriteSaved(entry, rec)
    SafeApplyFrame(entry, rec)
    if state.unlocked then
        SyncOverlayToFrame(entry)
        RefreshNudgeBar()
    end
    return true
end

function Mover:SetAlpha(key, alpha)
    local entry = registry[key]
    if not entry then return false end
    if InCombat() then return Later(function() self:SetAlpha(key, alpha) end) end
    local rec = EnsureSavedRecord(entry)
    rec.alpha = Round(Clamp(SafeNum(alpha, 1) or 1, 0.1, 1.0) * 100) / 100
    WriteSaved(entry, rec)
    SafeApplyFrame(entry, rec)
    if state.unlocked then
        UpdateOverlayVisual(entry)
        RefreshNudgeBar()
    end
    return true
end

function Mover:SetHidden(key, hidden)
    local entry = registry[key]
    if not entry then return false end
    if InCombat() then return Later(function() self:SetHidden(key, hidden) end) end
    local rec = EnsureSavedRecord(entry)
    rec.hidden = hidden and true or false
    WriteSaved(entry, rec)
    SafeApplyFrame(entry, rec)
    if state.unlocked then
        UpdateOverlayVisual(entry)
        RefreshNudgeBar()
    end
    return true
end

function Mover:Nudge(key, dx, dy)
    local entry = registry[key]
    if not entry then return false end
    if InCombat() then return Later(function() self:Nudge(key, dx, dy) end) end
    local rec = EnsureSavedRecord(entry)
    local sc = rec.scale or entry.defaultScale or 1
    rec.x = (rec.x or 0) + ((SafeNum(dx, 0) or 0) / sc)
    rec.y = (rec.y or 0) + ((SafeNum(dy, 0) or 0) / sc)
    WriteSaved(entry, rec)
    SafeApplyFrame(entry, rec)
    SaveOwner(entry)
    if state.unlocked then
        SyncOverlayToFrame(entry)
        RefreshNudgeBar()
    end
    return true
end

function Mover:IsUnlocked()
    return state.unlocked and true or false
end

function Mover:SetUnlocked(unlocked, fromCoreSync)
    unlocked = unlocked and true or false
    if self:Defer("unlock", function() self:SetUnlocked(unlocked, fromCoreSync) end) then return true end
    local changed = state.unlocked ~= unlocked
    state.unlocked = unlocked
    if changed then
        for i = 1, #regOrder do
            local entry = registry[regOrder[i]]
            if entry and entry.onUnlockChanged then
                pcall(entry.onUnlockChanged, unlocked, entry)
            end
        end
    end
    if not unlocked then
        state.selectedKey = nil
    end
    if not fromCoreSync and XiusUI and XiusUI.SetFramesUnlocked and XiusUI.FramesUnlocked then
        if (XiusUI:FramesUnlocked() and true or false) ~= unlocked then
            XiusUI:SetFramesUnlocked(unlocked)
            return true
        end
    end
    RefreshAllOverlays()
    return true
end

function Mover:ToggleUnlock()
    return self:SetUnlocked(not self:IsUnlocked())
end

function Mover:GetRegisteredKeys()
    local copy = {}
    for i = 1, #regOrder do
        copy[i] = regOrder[i]
    end
    return copy
end

function Mover:IsBlizzardEnabled()
    return EnsureMoverDB().blizzardEnabled and true or false
end

function Mover:IsBlizzardFrameEnabled(key)
    local db = EnsureMoverDB()
    if type(key) == "string" and type(db.blizzardFrames) == "table" and db.blizzardFrames[key] ~= nil then
        return db.blizzardFrames[key] == true
    end
    return db.blizzardEnabled == true
end

function Mover:HasAnyBlizzardFrameEnabled()
    local db = EnsureMoverDB()
    if db.blizzardEnabled == true then
        return true
    end
    if type(db.blizzardFrames) == "table" then
        for _, v in pairs(db.blizzardFrames) do
            if v == true then
                return true
            end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Opt-In Safe Blizzard / Non-Xius Frame Support (MoveAny Forever Catalog)
---------------------------------------------------------------------------

local DEFAULT_BLIZZARD_FRAMES = {
    { key = "Blizz_PlayerFrame", frame = "PlayerFrame",                       label = "Player Frame" },
    { key = "Blizz_TargetFrame", frame = "TargetFrame",                       label = "Target Frame" },
    { key = "Blizz_TargetToT",   frame = "TargetFrameToT",                    label = "Target of Target" },
    { key = "Blizz_FocusFrame",  frame = "FocusFrame",                        label = "Focus Frame" },
    { key = "Blizz_BuffFrame",   frame = "BuffFrame",                         label = "Buff Frame" },
    { key = "Blizz_DebuffFrame", frame = "DebuffFrame",                       label = "Debuff Frame" },
    { key = "Blizz_Minimap",     frame = "MinimapCluster",                    label = "Minimap" },
    { key = "Blizz_CastingBar",  frame = "CastingBarFrame",                   fallback = "PlayerCastingBarFrame", label = "Cast Bar" },
    { key = "Blizz_Tracker",     frame = "ObjectiveTrackerFrame",             fallback = "QuestWatchFrame",       label = "Quest Tracker" },
    { key = "Blizz_QuestTimer",  frame = "QuestTimerFrame",                   label = "Quest Timer (Blizzard)" },
    { key = "Blizz_MainMenuBar", frame = "MainMenuBar",                       fallback = "MainActionBar",         label = "Main Action Bar" },
    { key = "Blizz_MultiBarBottomLeft",  frame = "MultiBarBottomLeft",        label = "Bottom Left Action Bar" },
    { key = "Blizz_MultiBarBottomRight", frame = "MultiBarBottomRight",       label = "Bottom Right Action Bar" },
    { key = "Blizz_MultiBarRight",       frame = "MultiBarRight",             label = "Right Action Bar 1" },
    { key = "Blizz_MultiBarLeft",        frame = "MultiBarLeft",              label = "Right Action Bar 2" },
    { key = "Blizz_MultiBar5",           frame = "MultiBar5",                 label = "Action Bar 5" },
    { key = "Blizz_MultiBar6",           frame = "MultiBar6",                 label = "Action Bar 6" },
    { key = "Blizz_MultiBar7",           frame = "MultiBar7",                 label = "Action Bar 7" },
    { key = "Blizz_StanceBar",   frame = "StanceBarFrame",                    fallback = "StanceBar",             label = "Stance Bar" },
    { key = "Blizz_PetBar",      frame = "PetActionBarFrame",                 fallback = "PetActionBar",          label = "Pet Action Bar" },
    { key = "Blizz_BagsBar",     frame = "BagsBar",                           fallback = "MainMenuBarBackpackButton", label = "Bags Bar" },
    { key = "Blizz_MicroMenu",   frame = "MicroMenu",                         fallback = "MicroButtonAndBagsBar", label = "Micro Menu" },
    { key = "Blizz_MirrorTimer1",frame = "MirrorTimer1",                      label = "Mirror Timer" },
    { key = "Blizz_Durability",  frame = "DurabilityFrame",                   label = "Durability Frame" },
    { key = "Blizz_ZoneText",    frame = "ZoneTextFrame",                     label = "Zone Text" },
    { key = "Blizz_ChatFrame1",  frame = "ChatFrame1",                        label = "Main Chat" },
    { key = "Blizz_TopWidgets",  frame = "UIWidgetTopCenterContainerFrame",   label = "Top Widgets" },
    { key = "Blizz_GroupLoot",   frame = "GroupLootContainer",                label = "Group Loot Rolls" },
    { key = "Blizz_Errors",      frame = "UIErrorsFrame",                     label = "Error Frame" },
}

function Mover:GetBlizzardCatalog()
    local list = {}
    for i = 1, #DEFAULT_BLIZZARD_FRAMES do
        local def = DEFAULT_BLIZZARD_FRAMES[i]
        local target = (type(def.frame) == "string" and _G[def.frame])
            or (type(def.fallback) == "string" and _G[def.fallback])
            or nil
        if type(target) == "table" and target.GetObjectType then
            list[#list + 1] = {
                key = def.key,
                label = def.label,
                frame = def.frame,
                fallback = def.fallback,
            }
        end
    end
    if not state.tooltipOwner then
        list[#list + 1] = {
            key = "Blizz_Tooltip",
            label = "Tooltip Anchor",
            frame = "XiusCoreTooltipAnchor",
        }
    end
    return list
end

-- A late-loaded Tooltip takes over the existing secure hook without stacking another.
function Mover:ClaimTooltip(handler)
    local store = GetStoreTable(nil, true)
    if store and not store.TooltipAnchor and not Imports({})["TooltipAnchor"] and self:IsBlizzardEnabled() then
        state.previousTooltip = Anchor(store.Blizz_Tooltip)
    end
    state.tooltipOwner = handler
    if registry.Blizz_Tooltip then self:Unregister("Blizz_Tooltip") end
    if state.tooltipHookInstalled then return true end
    return false
end

function Mover:LegacyTooltipPosition()
    return state.previousTooltip
end

local function EnsureTooltipAnchor()
    if state.tooltipAnchor then return state.tooltipAnchor end
    local anchor = CreateFrame("Frame", "XiusCoreTooltipAnchor", UIParent)
    anchor:SetSize(140, 44)
    anchor:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -16, 120)
    state.tooltipAnchor = anchor
    if not state.tooltipHookInstalled and type(_G.GameTooltip_SetDefaultAnchor) == "function" then
        state.tooltipHookInstalled = true
        hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tooltip, parent)
            if state.tooltipOwner then return state.tooltipOwner(tooltip, parent) end
            if not Mover:IsBlizzardEnabled() or not Mover:GetSaved("Blizz_Tooltip") then return end
            if IsHiddenVal(tooltip) or tooltip ~= GameTooltip or IsHiddenVal(parent) then return end
            if InCombat() then
                Mover:Defer("tooltip", function()
                    if not state.tooltipOwner and tooltip:IsShown() and tooltip:GetOwner() == parent then
                        pcall(tooltip.ClearAllPoints, tooltip)
                        pcall(tooltip.SetPoint, tooltip, "BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
                    end
                end)
                return
            end
            if tooltip.SetOwner and parent then pcall(tooltip.SetOwner, tooltip, parent, "ANCHOR_NONE") end
            pcall(tooltip.ClearAllPoints, tooltip)
            pcall(tooltip.SetPoint, tooltip, "BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
        end)
    end
    return anchor
end

local function InstallBlizzardRepositionHooks()
    if state.blizzardHooksInstalled then
        return
    end
    state.blizzardHooksInstalled = true

    local function ReapplyBlizzardFrames()
        if not Mover:HasAnyBlizzardFrameEnabled() then
            return
        end
        if InCombat() then
            for i = 1, #regOrder do
                local entry = registry[regOrder[i]]
                if entry and entry.isBlizzard and Mover:IsBlizzardFrameEnabled(entry.key) and Mover:GetSaved(entry.key) then
                    QueueDeferredApply(entry.key)
                end
            end
            return
        end
        for i = 1, #regOrder do
            local entry = registry[regOrder[i]]
            if entry and entry.isBlizzard and Mover:IsBlizzardFrameEnabled(entry.key) then
                local saved = Mover:GetSaved(entry.key)
                if saved then
                    SafeApplyFrame(entry, saved)
                end
            end
        end
    end

    if type(_G.UIParent_ManageFramePositions) == "function" then
        hooksecurefunc("UIParent_ManageFramePositions", ReapplyBlizzardFrames)
    end
    if type(_G.UpdateContainerFrameAnchors) == "function" then
        hooksecurefunc("UpdateContainerFrameAnchors", ReapplyBlizzardFrames)
    end
    if type(_G.MultiActionBar_Update) == "function" then
        hooksecurefunc("MultiActionBar_Update", ReapplyBlizzardFrames)
    end
end

local function RegisterDefaultBlizzardFrames()
    if Mover:Defer("blizzard", RegisterDefaultBlizzardFrames) then return end
    if state.blizzardRegistered then
        return
    end
    state.blizzardRegistered = true
    InstallBlizzardRepositionHooks()

    for i = 1, #DEFAULT_BLIZZARD_FRAMES do
        local def = DEFAULT_BLIZZARD_FRAMES[i]
        Mover:Register(def.key, def.frame, {
            fallbackName = def.fallback,
            label = def.label,
            isBlizzard = true,
            combatSafe = false,
        })
    end

    if state.tooltipOwner then return end
    local tipAnchor = EnsureTooltipAnchor()
    Mover:Register("Blizz_Tooltip", tipAnchor, {
        label = "Tooltip Anchor",
        defaultPoint = "BOTTOMRIGHT",
        defaultRelativePoint = "BOTTOMRIGHT",
        defaultX = -16,
        defaultY = 120,
        isBlizzard = true,
        combatSafe = false,
    })
end

function Mover:SetBlizzardEnabled(enabled)
    local db = EnsureMoverDB()
    db.blizzardEnabled = enabled and true or false
    if db.blizzardEnabled then
        RegisterDefaultBlizzardFrames()
        self:ApplyAll()
    end
    if state.unlocked then
        RefreshAllOverlays()
    end
end

function Mover:SetBlizzardFrameEnabled(key, enabled)
    if type(key) ~= "string" or key == "" then
        return false
    end
    local db = EnsureMoverDB()
    db.blizzardFrames[key] = enabled and true or false
    if enabled then
        RegisterDefaultBlizzardFrames()
        self:Apply(key)
    else
        local entry = registry[key]
        local frame = entry and ResolveTargetFrame(entry) or nil
        if frame and frameOverlay[frame] and not InCombat() then
            frameOverlay[frame]:Hide()
        end
    end
    if state.unlocked then
        RefreshAllOverlays()
    end
    return true
end

---------------------------------------------------------------------------
-- Slash Commands (/xmove, /xiusmove)
---------------------------------------------------------------------------

local function HandleSlash(msg)
    local raw = gsub(gsub(tostring(msg or ""), "^%s+", ""), "%s+$", "")
    local cmd, arg = match(raw, "^(%S+)%s*(.-)$")
    cmd = cmd and lower(cmd) or ""

    if cmd == "unlock" then
        Mover:SetUnlocked(true)
    elseif cmd == "" or cmd == "toggle" then
        Mover:ToggleUnlock()
    elseif cmd == "lock" then
        Mover:SetUnlocked(false)
    elseif cmd == "grid" then
        local db = EnsureMoverDB()
        db.grid = not db.grid
        RefreshGrid()
        RefreshNudgeBar()
    elseif cmd == "snap" then
        local db = EnsureMoverDB()
        db.snap = not db.snap
        RefreshNudgeBar()
        if XiusUI and XiusUI.Print then
            XiusUI:Print("Mover snap: " .. (db.snap and "On" or "Off"), true)
        end
    elseif cmd == "blizz" or cmd == "blizzard" then
        Mover:SetBlizzardEnabled(not Mover:IsBlizzardEnabled())
        if XiusUI and XiusUI.Print then
            XiusUI:Print("Blizzard frame movers: " .. (Mover:IsBlizzardEnabled() and "Enabled" or "Disabled"), true)
        end
    elseif cmd == "resetall" then
        Mover:ResetAll()
    elseif cmd == "reset" and arg ~= "" then
        if not Mover:Reset(arg) and XiusUI and XiusUI.Print then
            XiusUI:Print("Unknown mover key: " .. arg, true)
        end
    elseif cmd == "list" then
        local keys = Mover:GetRegisteredKeys()
        sort(keys)
        if XiusUI and XiusUI.Print then
            XiusUI:Print("Registered movers (" .. tostring(#keys) .. "): " .. table.concat(keys, ", "), true)
        end
    else
        if XiusUI and XiusUI.Print then
            XiusUI:Print("Usage: /xmove [unlock | lock | grid | snap | blizz | reset <key> | resetall | list]", true)
        end
    end
end

if type(_G.SlashCmdList) == "table" and not _G.SlashCmdList.XIUSMOVER then
    _G.SLASH_XIUSMOVER1 = "/xmove"
    _G.SLASH_XIUSMOVER2 = "/xiusmove"
    _G.SlashCmdList.XIUSMOVER = HandleSlash
end

---------------------------------------------------------------------------
-- Lifecycle & Combat Auto-Lock Frame
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        EnsureMoverDB()
        if Mover:HasAnyBlizzardFrameEnabled() then
            RegisterDefaultBlizzardFrames()
        end
        if _G.XiusCore and type(_G.XiusCore.RegisterThemeCallback) == "function" then
            _G.XiusCore:RegisterThemeCallback("XiusCore_MoverOverlays", function()
                if state.unlocked and not InCombat() then
                    RefreshAllOverlays()
                end
            end)
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.5, function()
                Mover:ApplyAll()
            end)
        else
            Mover:ApplyAll()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        EnsureMoverDB()
        if Mover:HasAnyBlizzardFrameEnabled() then
            RegisterDefaultBlizzardFrames()
        end
        Mover:ApplyAll()
    elseif event == "PLAYER_REGEN_DISABLED" then
        if state.unlocked then Mover:SetUnlocked(false) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if InCombat() then return end
        local pending, ordered = layouts, edits
        layouts, edits = {}, {}
        for i = 1, #ordered do pcall(ordered[i]) end
        for _, fn in pairs(pending) do pcall(fn) end
        if state.combatPending then
            state.combatPending = false
            for key in pairs(deferredApply) do
                deferredApply[key] = nil
                Mover:Apply(key)
            end
        end
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
        if state.unlocked and not InCombat() then
            RefreshAllOverlays()
        end
    end
end)
