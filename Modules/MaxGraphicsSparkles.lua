local _, coreNS = ...
coreNS.MaxGraphics = coreNS.MaxGraphics or {}
local NS = coreNS.MaxGraphics

NS.Sparkles = NS.Sparkles or {}

local sparkles = NS.Sparkles
-- Runtime + word lists on the ns table keep the Sparkles chunk under Lua 5.1 local limits.
sparkles.NUM_GLINTS = sparkles.NUM_GLINTS or 2
sparkles.STEP = sparkles.STEP or (1 / 12)
sparkles.shown = sparkles.shown or false
sparkles.lastAllowed = sparkles.lastAllowed or false
sparkles.colorMode = sparkles.colorMode or -1
sparkles.accum = sparkles.accum or 0
sparkles.pendingReparent = sparkles.pendingReparent or false
sparkles.raisedNameplate = sparkles.raisedNameplate or false
sparkles.eventsRegistered = sparkles.eventsRegistered or false

sparkles._api = sparkles._api or {
    pcall = pcall,
    type = type,
    GetTime = GetTime,
    sin = math.sin,
    cos = math.cos,
    PI2 = math.pi * 2,
    strfind = string.find,
    strlower = string.lower,
    strsub = string.sub,
    UnitExists = UnitExists,
    UnitGUID = UnitGUID,
    UnitName = UnitName,
    UnitCanAttack = UnitCanAttack,
    UnitIsUnit = UnitIsUnit,
    UnitIsInInteractRange = UnitIsInInteractRange,
    CheckInteractDistance = CheckInteractDistance,
}

local S = sparkles
local A = sparkles._api
S.Fn = S.Fn or {}
local Fn = S.Fn
-- Keep only hot-path API locals under the 140 file-scope budget.
local pcall = A.pcall
local type = A.type
local GetTime = A.GetTime
local sin = A.sin
local cos = A.cos
local strfind = A.strfind
local strlower = A.strlower
local strsub = A.strsub

S.ORE_WORDS = S.ORE_WORDS or {
    "vein", "deposit", "seam", "outcrop",
    "copper", "tin", "silver", "iron", "gold", "mithril", "truesilver", "thorium",
    "cobalt", "saronite", "titanium", "obsidium", "elementium", "pyrite",
    "kyparite", "trillium", "leystone", "felslate", "empyrium", "monelite",
    "platinum", "osmenite", "laestrite", "phaedrum", "sinvyr", "elethium",
    "serevite", "draconium", "khaz'gorite", "bismuth", "aqirite", "ironclaw",
}

S.HERB_WORDS = S.HERB_WORDS or {
    "peacebloom", "silverleaf", "earthroot", "mageroyal", "briarthorn", "stranglekelp",
    "bruiseweed", "steelbloom", "gravemoss", "kingsblood", "liferoot", "fadeleaf",
    "goldthorn", "wintersbite", "firebloom", "lotus", "arthas", "sungrass",
    "blindweed", "mushroom", "gromsblood", "sansam", "dreamfoil", "silversage",
    "plaguebloom", "icecap", "whisker", "felweed", "ragveil", "terocone",
    "netherbloom", "flamecap", "bloodthistle", "hochenblume", "saxifrage",
    "writhebark", "mycobloom", "luredrop", "orbinid", "arathor",
}

local function IsSecretTable(value)
    local sv = NS.Secrets and NS.Secrets()
    if sv and sv.IsSecretTable then
        return sv:IsSecretTable(value)
    end
    if type(issecrettable) ~= "function" then
        return false
    end
    local ok, secret = pcall(issecrettable, value)
    if not ok or secret then
        return true
    end
    return false
end

local function QueueSparklesAfterCombat()
    NS.DeferCombat("xmg-sparkles", function()
        if S.pendingReparent then
            if S.holder then
                pcall(S.holder.ClearAllPoints, S.holder)
                pcall(S.holder.SetParent, S.holder, UIParent)
            end
            S.pendingReparent = false
        end
        if S.Fn.Evaluate then
            S.Fn.Evaluate()
        end
    end)
end

local function SafeRegister(frame, event)
    pcall(frame.RegisterEvent, frame, event)
end

local function SafeUnregister(frame, event)
    pcall(frame.UnregisterEvent, frame, event)
end

local function Wanted()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return false
    end
    local db = NS.db
    return db and db.enabled and (db.herbSparkles or db.oreSparkles or db.questObjectSparkles)
end

local function SafeExists(unit)
    local ok, exists = pcall(A.UnitExists, unit)
    if not ok or NS.IsSecret(exists) then
        return false
    end
    return exists and true or false
end

local function SafeString(fn, unit)
    if not fn then
        return nil
    end
    local ok, value = pcall(fn, unit)
    if not ok or NS.IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

local function Has(text, word)
    return text ~= nil and strfind(text, word, 1, true) ~= nil
end

local function HasAny(text, list)
    if not text then
        return false
    end
    for i = 1, #list do
        local word = list[i]
        local start = 1
        local step = #word
        while true do
            local found = strfind(text, word, start, true)
            if not found then
                break
            end
            local prev = found > 1 and strsub(text, found - 1, found - 1) or ""
            local prevOk = prev == "" or strfind(prev, "%a") == nil
            if prevOk then
                local nextc = strsub(text, found + step, found + step)
                local nextOk = nextc == "" or strfind(nextc, "%a") == nil
                -- Short names must be a whole word so "gold" does not match "golden".
                if nextOk or step >= 6 then
                    return true
                end
            end
            start = found + 1
        end
    end
    return false
end

-- Reads C_TooltipInfo outside any tooltip post-call / hook (never SetHyperlink here).
local function ClassifyTooltipData(data)
    local lines = data.lines
    if NS.IsSecret(lines) or IsSecretTable(lines) or type(lines) ~= "table" then
        return nil
    end
    local sawQuest = false
    for i = 1, #lines do
        local line = lines[i]
        if not NS.IsSecret(line) and not IsSecretTable(line) and line then
            local left = line.leftText
            if not NS.IsSecret(left) and type(left) == "string" and left ~= "" then
                local text = strlower(left)
                if Has(text, "herbalism") or Has(text, "herb") then
                    return "herb"
                end
                if Has(text, "mining") then
                    return "ore"
                end
                if Has(text, "quest") then
                    sawQuest = true
                end
            end
        end
    end
    if sawQuest then
        return "quest"
    end
    return nil
end

local function ClassifyTooltip(unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then
        return nil
    end
    local ok, data = pcall(C_TooltipInfo.GetUnit, unit)
    if not ok or NS.IsSecret(data) or IsSecretTable(data) or data == nil then
        return nil
    end
    local readOk, kind = pcall(ClassifyTooltipData, data)
    if readOk then
        return kind
    end
    return nil
end

local function Classify(unit, guid)
    if guid and S.classifyGuid == guid and S.classifyKind ~= nil then
        return S.classifyKind
    end
    local tipKind = ClassifyTooltip(unit)
    local kind = tipKind
    if not kind then
        local name = SafeString(A.UnitName, unit)
        if name then
            name = strlower(name)
            if HasAny(name, S.ORE_WORDS) then
                kind = "ore"
            elseif HasAny(name, S.HERB_WORDS) then
                kind = "herb"
            else
                kind = "object"
            end
        else
            kind = "object"
        end
    end
    S.classifyGuid = guid
    S.classifyKind = kind
    return kind
end

local function KindAllowed(kind)
    local db = NS.db
    if not db then
        return false
    end
    if kind == "herb" then
        return db.herbSparkles and true or false
    end
    if kind == "ore" then
        return db.oreSparkles and true or false
    end
    if kind == "quest" or kind == "object" then
        return db.questObjectSparkles and true or false
    end
    return false
end

local function ReadableBoolean(value)
    if NS.IsSecret(value) then
        return nil
    end
    return value and true or false
end

local function InRange()
    if A.UnitIsInInteractRange then
        local ok, value = pcall(A.UnitIsInInteractRange, "softinteract")
        if ok then
            local readable = ReadableBoolean(value)
            if readable ~= nil then
                return readable
            end
            return true
        end
    end
    if not A.CheckInteractDistance then
        return true
    end
    local ok, value = pcall(A.CheckInteractDistance, "softinteract", 3)
    if ok then
        local readable = ReadableBoolean(value)
        if readable ~= nil then
            return readable
        end
    end
    return true
end

local function CanUse()
    if not A.UnitCanAttack then
        return true
    end
    local ok, can = pcall(A.UnitCanAttack, "player", "softinteract")
    if not ok or NS.IsSecret(can) then
        return true
    end
    return can ~= true
end

local function EnsureHolder()
    if S.holder then
        return
    end
    S.holder = CreateFrame("Frame", nil, UIParent)
    S.holder:SetSize(32, 32)
    S.holder:SetFrameStrata("HIGH")
    S.holder:Hide()
    NS.UI.sparkleHolder = S.holder

    S.glints = {}
    local n = S.NUM_GLINTS
    local slice = A.PI2 / n
    for i = 1, n do
        local g = S.holder:CreateTexture(nil, "OVERLAY")
        g:SetTexture("Interface\\Cooldown\\star4")
        g:SetBlendMode("ADD")
        g:SetSize(12, 12)
        g:SetPoint("CENTER", S.holder, "CENTER", 0, 0)
        g.angle = (i - 1) * slice
        g.radius = (i == 1) and 10 or 16
        g.speed = 1.4 + i * 0.25
        S.glints[i] = g
    end
end

-- Throttled animation (~12 Hz). No table/string allocs per tick.
local function GlintOnUpdate(self, elapsed)
    if not self:IsVisible() or NS.IsSecret(elapsed) then
        return
    end
    S.accum = S.accum + (elapsed or 0)
    if S.accum < S.STEP then
        return
    end
    S.accum = S.accum - S.STEP
    if S.accum > S.STEP then
        S.accum = S.STEP
    end
    local t = GetTime()
    if not t or NS.IsSecret(t) then
        return
    end
    local glints = S.glints
    for i = 1, S.NUM_GLINTS do
        local g = glints[i]
        local angle = g.angle + t * g.speed
        local pulse = 0.7 + 0.3 * sin(t * 6 + g.angle)
        g:SetPoint("CENTER", self, "CENTER", cos(angle) * g.radius, sin(angle) * g.radius * pulse)
        g:SetAlpha(0.4 + 0.6 * pulse)
    end
end

local function SetColor(mode)
    if S.colorMode == mode or not S.glints then
        return
    end
    S.colorMode = mode
    local r, g, b, a
    if mode == 1 then
        local c = NS.COLOR and NS.COLOR.sparkle
        if c then
            r, g, b, a = c[1], c[2], c[3], 1
        else
            r, g, b, a = 1.0, 0.88, 0.35, 1
        end
    elseif mode == 2 then
        r, g, b, a = 0.75, 0.65, 0.25, 0.55
    else
        r, g, b, a = 0.55, 0.55, 0.55, 0.8
    end
    for i = 1, S.NUM_GLINTS do
        S.glints[i]:SetVertexColor(r, g, b, a)
    end
end

local function ReleaseHolder()
    if not S.holder then
        return
    end
    S.holder:SetScript("OnUpdate", nil)
    S.holder:Hide()
    if NS.InCombat() then
        S.pendingReparent = true
        QueueSparklesAfterCombat()
        return
    end
    pcall(S.holder.ClearAllPoints, S.holder)
    pcall(S.holder.SetParent, S.holder, UIParent)
    S.pendingReparent = false
end

local function ReadPlateUnitFrame(p)
    return p.UnitFrame
end

local function Attach()
    if NS.InCombat() or not S.holder or not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then
        return false
    end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "softinteract")
    if not ok or NS.IsSecret(plate) or plate == nil then
        return false
    end
    if plate.IsForbidden and plate:IsForbidden() then
        return false
    end
    -- Nameplate base rejects addon anchors; only reparent to non-forbidden UnitFrame out of combat.
    local hostOk, host = pcall(ReadPlateUnitFrame, plate)
    if not hostOk or NS.IsSecret(host) or host == nil then
        return false
    end
    if host.IsForbidden and host:IsForbidden() then
        return false
    end
    if S.attachedPlate == host and not S.pendingReparent then
        return true
    end
    if not pcall(S.holder.SetParent, S.holder, host) then
        return false
    end
    pcall(S.holder.ClearAllPoints, S.holder)
    if not pcall(S.holder.SetPoint, S.holder, "CENTER", host, "CENTER", 0, 8) then
        pcall(S.holder.SetParent, S.holder, UIParent)
        S.attachedPlate = nil
        S.pendingReparent = false
        return false
    end
    S.attachedPlate = host
    S.pendingReparent = false
    return true
end

local function DropNameplateCVar()
    if not S.raisedNameplate then
        return
    end
    if NS.InCombat() then
        QueueSparklesAfterCombat()
        return
    end
    NS.SetCVarIfChanged("SoftTargetNameplateInteract", 0)
    S.raisedNameplate = false
end

local function StopTicker()
    if S.ticker then
        S.ticker:Cancel()
        S.ticker = nil
    end
end

local function Hide()
    StopTicker()
    if not S.shown and not S.pendingReparent and not S.raisedNameplate then
        return
    end
    local wasShown = S.shown
    S.shown = false
    S.colorMode = -1
    S.attachedPlate = nil
    S.classifyGuid = nil
    S.classifyKind = nil
    if S.holder and (wasShown or S.pendingReparent) then
        ReleaseHolder()
    end
    if not S.pendingReparent then
        DropNameplateCVar()
    end
end

local function Show()
    EnsureHolder()
    if not S.raisedNameplate then
        NS.SetCVarIfChanged("SoftTargetNameplateInteract", 1)
        S.raisedNameplate = true
    end
    if not Attach() then
        return
    end
    S.shown = true
    if CanUse() then
        SetColor(InRange() and 1 or 2)
    else
        SetColor(0)
    end
    if S.holder:GetScript("OnUpdate") ~= GlintOnUpdate then
        S.holder:SetScript("OnUpdate", GlintOnUpdate)
    end
    S.holder:Show()
end

local Evaluate

local function EnsureTicker()
    if S.ticker or not S.lastAllowed or not Wanted() or not (C_Timer and C_Timer.NewTicker) then
        return
    end
    -- 0.2s is enough for range/color; animation is separate OnUpdate throttle.
    S.ticker = C_Timer.NewTicker(0.2, Evaluate)
end

Evaluate = function()
    if S.inEvaluate then
        return
    end
    S.inEvaluate = true
    if S.pendingReparent and not NS.InCombat() then
        ReleaseHolder()
    end
    if not Wanted() then
        S.lastGuid = nil
        S.lastAllowed = false
        Hide()
        S.inEvaluate = false
        return
    end
    if NS.InCombat() then
        Hide()
        QueueSparklesAfterCombat()
        S.inEvaluate = false
        return
    end
    if not SafeExists("softinteract") then
        S.lastGuid = nil
        S.lastAllowed = false
        Hide()
        S.inEvaluate = false
        return
    end
    -- Quest givers and other NPCs can be the soft-interact target. Never sparkle them.
    local guid = SafeString(A.UnitGUID, "softinteract")
    if not guid or strsub(guid, 1, 10) ~= "GameObject" then
        S.lastGuid = nil
        S.lastAllowed = false
        Hide()
        S.inEvaluate = false
        return
    end

    if guid == S.lastGuid then
        if not S.lastAllowed then
            StopTicker()
            S.inEvaluate = false
            return
        end
        if S.shown then
            if CanUse() then
                SetColor(InRange() and 1 or 2)
            else
                SetColor(0)
            end
            Attach()
        else
            Show()
        end
        EnsureTicker()
        S.inEvaluate = false
        return
    end

    S.lastGuid = guid
    S.lastAllowed = KindAllowed(Classify("softinteract", guid))
    if S.lastAllowed then
        Show()
        EnsureTicker()
    else
        Hide()
    end
    S.inEvaluate = false
end

Fn.Evaluate = Evaluate
S.events = S.events or CreateFrame("Frame")
NS.UI.sparkleEvents = S.events
local events = S.events

local function OnSparklesCombatEnter()
    if not S.eventsRegistered then
        return
    end
    Hide()
    QueueSparklesAfterCombat()
end

local function SyncEvents()
    local want = Wanted()
    local core = _G.XiusCore
    if want and not S.eventsRegistered then
        SafeRegister(events, "PLAYER_SOFT_INTERACT_CHANGED")
        SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
        if type(core) == "table" and type(core.RegisterCallback) == "function" then
            if not S.combatBusBound then
                S.combatBusBound = true
                core:RegisterCallback("XIUS_COMBAT_ENTER", sparkles, OnSparklesCombatEnter)
            end
        else
            SafeRegister(events, "PLAYER_REGEN_DISABLED")
        end
        SafeRegister(events, "PLAYER_ENTERING_WORLD")
        S.eventsRegistered = true
    elseif not want and S.eventsRegistered then
        SafeUnregister(events, "PLAYER_SOFT_INTERACT_CHANGED")
        SafeUnregister(events, "NAME_PLATE_UNIT_ADDED")
        if not S.combatBusBound then
            SafeUnregister(events, "PLAYER_REGEN_DISABLED")
        end
        SafeUnregister(events, "PLAYER_ENTERING_WORLD")
        S.eventsRegistered = false
    end
end

function sparkles.Refresh()
    S.lastGuid = nil
    S.lastAllowed = false
    S.classifyGuid = nil
    S.classifyKind = nil
    SyncEvents()
    Evaluate()
end

-- CombatGate flushes xmg-sparkles; keep this for any external callers.
function sparkles.OnCombatEnd()
    SyncEvents()
    Evaluate()
end

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_ENTERING_WORLD" then
        S.lastGuid = nil
        S.lastAllowed = false
        S.classifyGuid = nil
        S.classifyKind = nil
    elseif event == "PLAYER_REGEN_DISABLED" then
        Hide()
        QueueSparklesAfterCombat()
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if not S.lastAllowed then
            return
        end
        if A.UnitIsUnit and not NS.IsSecret(arg1) and type(arg1) == "string" then
            local ok, same = pcall(A.UnitIsUnit, arg1, "softinteract")
            if not (ok and canaccessvalue(same) and same) then
                return
            end
        end
    end
    Evaluate()
end)
