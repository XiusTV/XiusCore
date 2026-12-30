--[[
    Xius Debug — Grabber
    Silent Lua error, taint, and blocked-action capture.
    Classifies error type, detects source addon, and honors session mutes / suite filter.
]]

local _, coreNS = ...
coreNS.Debug = coreNS.Debug or {}
local ns = coreNS.Debug

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn

ns.Grabber = ns.Grabber or {}
local Grabber = ns.Grabber

local type = type
local tostring = tostring
local tonumber = tonumber
local pairs = pairs
local pcall = pcall
local select = select
local time = time
local GetTime = GetTime
local wipe = wipe or table.wipe
local tinsert = table.insert
local tremove = table.remove
local format = string.format
local find = string.find
local gsub = string.gsub
local lower = string.lower
local match = string.match

local real_seterrorhandler = seterrorhandler

local MAX = Const.MAX_ERRORS or 50
local THROTTLE_PER_SEC = 10

local loadErrors = {}
local loadErrorsMerged = false
local paused = false
local grabbing = false
local msgsAllowed = THROTTLE_PER_SEC
local msgsAllowedLastTime = GetTime and GetTime() or 0
local lastWarningTime = 0
local nextId = 1
local freePool = {}
local owningHandler = false
local filterBuf = {}

-----------------------------------------------------------------------
-- Helpers
-----------------------------------------------------------------------

local function IsSecret(value)
    return Fn.IsSecret(value)
end

local function SafeString(value)
    if value == nil then
        return ""
    end
    if IsSecret(value) then
        return "<secret>"
    end
    local ok, text = pcall(tostring, value)
    if not ok or IsSecret(text) then
        return "<secret>"
    end
    return text
end

local function NormalizeStack(stack)
    stack = SafeString(stack)
    if stack == "" then
        return ""
    end
    stack = gsub(stack, "Interface[/\\]+AddOns[/\\]+", "")
    stack = gsub(stack, "%.%.%.[^/\\]+[/\\]+AddOns[/\\]+", "")
    stack = gsub(stack, "\\", "/")
    stack = gsub(stack, "%s+$", "")
    return stack
end

local function ErrorKey(message, stack)
    return SafeString(message) .. "\0" .. NormalizeStack(stack)
end

local function ErrorsDB()
    if State.errors then
        return State.errors
    end
    if State.db and type(State.db.errors) == "table" then
        State.errors = State.db.errors
        return State.errors
    end
    if type(XiusCoreDB) == "table" and type(XiusCoreDB.debug) == "table" and type(XiusCoreDB.debug.errors) == "table" then
        State.db = XiusCoreDB.debug
        State.errors = XiusCoreDB.debug.errors
        return State.errors
    end
    -- Never return nil — pre-SV captures stay in loadErrors until merged.
    return loadErrors
end

local function SessionId()
    if State.sessionId and State.sessionId > 0 then
        return State.sessionId
    end
    if State.db and type(State.db.session) == "number" then
        return State.db.session
    end
    return -1
end

local function AcquireErrorTable()
    local n = #freePool
    if n > 0 then
        local t = freePool[n]
        freePool[n] = nil
        return t
    end
    return {}
end

local function RecycleErrorTable(err)
    if type(err) ~= "table" then
        return
    end
    wipe(err)
    if #freePool < 32 then
        freePool[#freePool + 1] = err
    end
end

local function PruneToCap(db)
    if type(db) ~= "table" then
        return
    end
    -- Drop oldest first; recycle tables via wipe() to limit GC churn.
    while #db > MAX do
        RecycleErrorTable(tremove(db, 1))
    end
end

function Grabber.PruneNow()
    PruneToCap(ErrorsDB())
end

local function FindByKey(db, key)
    for i = #db, 1, -1 do
        local err = db[i]
        if err and err._key == key then
            return err, i
        end
    end
end

-----------------------------------------------------------------------
-- Source + type classification
-----------------------------------------------------------------------

local function DetectSource(message, stack)
    local msg = SafeString(message)
    local stk = SafeString(stack)

    local taintAddon = match(msg, "AddOn '([^']+)'")
    if taintAddon and taintAddon ~= "" then
        return taintAddon
    end

    local fromStack = match(stk, "AddOns[/\\]([^/\\]+)[/\\]")
        or match(stk, "^([^/\\%\n]+)[/\\][^%\n]+%.lua")
        or match(stk, "%[([^%]/\\]+)/[^%]]+%.lua%]")
        or match(stk, "<([^>/\\]+)/[^>]+%.lua")
    if fromStack and fromStack ~= "" then
        if find(fromStack, "^Blizzard") or fromStack == "FrameXML" then
            return "Blizzard"
        end
        return fromStack
    end

    local fromMsg = match(msg, "AddOns[/\\]([^/\\]+)[/\\]")
        or match(msg, "([^/\\%\n]+)/[^%\n]+%.lua")
    if fromMsg and fromMsg ~= "" then
        if find(fromMsg, "^Blizzard") or fromMsg == "FrameXML" then
            return "Blizzard"
        end
        return fromMsg
    end

    if find(msg, "FrameXML", 1, true) or find(stk, "FrameXML", 1, true) then
        return "Blizzard"
    end
    return "Unknown"
end

local function ClassifyError(message, stack, isSimple, forcedType)
    if forcedType then
        return forcedType
    end
    local msg = lower(SafeString(message))
    local stk = lower(SafeString(stack))
    if find(msg, "stack overflow", 1, true) or find(stk, "stack overflow", 1, true) then
        return "overflow"
    end
    if find(msg, "secret", 1, true) or find(stk, "secret", 1, true)
        or find(msg, "issecretvalue", 1, true) or find(stk, "issecretvalue", 1, true)
        or find(msg, "cannot access", 1, true) or find(stk, "cannot access", 1, true) then
        return "secret"
    end
    if find(msg, "addon_action_", 1, true) or find(msg, "macro_action_", 1, true)
        or find(msg, "protected function", 1, true)
        or find(stk, "addon_action_", 1, true) or find(stk, "macro_action_", 1, true) then
        return "taint"
    end
    if isSimple and (find(msg, "taint", 1, true) or find(msg, "lua_warning", 1, true)) then
        return "taint"
    end
    return "lua"
end

local function EnrichError(err, message, stack, isSimple, forcedType)
    err.source = DetectSource(message, stack)
    err.errorType = ClassifyError(message, stack, isSimple, forcedType)
    err.isXius = Fn.IsXiusAddon and Fn.IsXiusAddon(err.source) or false
end

function Grabber.IsMuted(key)
    return key and State.muted and State.muted[key] == true
end

function Grabber.MuteKey(key)
    if not key then
        return
    end
    State.muted = State.muted or {}
    State.muted[key] = true
end

function Grabber.UnmuteKey(key)
    if State.muted and key then
        State.muted[key] = nil
    end
end

function Grabber.ClearMutes()
    wipe(State.muted or {})
end

-----------------------------------------------------------------------
-- Stack / locals
-----------------------------------------------------------------------

local function GetErrorStack()
    local GetCallstackHeight = _G.GetCallstackHeight
    local GetErrorCallstackHeight = _G.GetErrorCallstackHeight
    local debugstack = _G.debugstack
    if type(debugstack) ~= "function" then
        return "", 3
    end
    local level = 3
    if type(GetCallstackHeight) == "function" and type(GetErrorCallstackHeight) == "function" then
        local current = GetCallstackHeight()
        local errorHeight = GetErrorCallstackHeight()
        if type(current) == "number" and type(errorHeight) == "number" then
            level = current - (errorHeight - 1)
            if level < 1 then
                level = 3
            end
        end
    end
    local ok, stack = pcall(debugstack, level)
    if not ok or IsSecret(stack) then
        return "debugstack() returned secrets.", level
    end
    if not stack then
        return "debugstack() returned nil.", level
    end
    return SafeString(stack), level
end

local function GetErrorLocals(level)
    local debuglocals = _G.debuglocals
    if type(debuglocals) ~= "function" then
        return nil
    end
    local ok, locals = pcall(debuglocals, level or 3)
    if not ok or IsSecret(locals) then
        return "debuglocals() returned secrets."
    end
    if not locals then
        return nil
    end
    return SafeString(locals)
end

-----------------------------------------------------------------------
-- Suppress Blizzard popups
-----------------------------------------------------------------------

local function RestoreBlizzardPopups()
    if Fn.InCombat() then
        return
    end
    if ScriptErrorsFrame then
        pcall(ScriptErrorsFrame.RegisterEvent, ScriptErrorsFrame, "LUA_WARNING")
    end
    if UIParent then
        pcall(UIParent.RegisterEvent, UIParent, "ADDON_ACTION_FORBIDDEN")
        pcall(UIParent.RegisterEvent, UIParent, "ADDON_ACTION_BLOCKED")
        pcall(UIParent.RegisterEvent, UIParent, "MACRO_ACTION_FORBIDDEN")
        pcall(UIParent.RegisterEvent, UIParent, "MACRO_ACTION_BLOCKED")
    end
    if GameEvent and GameEvent.RegisterInternalEvent then
        pcall(GameEvent.RegisterInternalEvent, "ADDON_ACTION_BLOCKED")
        pcall(GameEvent.RegisterInternalEvent, "ADDON_ACTION_FORBIDDEN")
        pcall(GameEvent.RegisterInternalEvent, "MACRO_ACTION_BLOCKED")
        pcall(GameEvent.RegisterInternalEvent, "MACRO_ACTION_FORBIDDEN")
    end
end

local function SuppressBlizzardPopups()
    local db = State.db
    if db and db.suppressBlizzard == false then
        RestoreBlizzardPopups()
        return
    end
    if Fn.InCombat() then
        return
    end
    if ScriptErrorsFrame then
        pcall(ScriptErrorsFrame.UnregisterEvent, ScriptErrorsFrame, "LUA_WARNING")
        if ScriptErrorsFrame.Hide then
            pcall(ScriptErrorsFrame.Hide, ScriptErrorsFrame)
        end
    end
    if UIParent then
        pcall(UIParent.UnregisterEvent, UIParent, "ADDON_ACTION_FORBIDDEN")
        pcall(UIParent.UnregisterEvent, UIParent, "ADDON_ACTION_BLOCKED")
        pcall(UIParent.UnregisterEvent, UIParent, "MACRO_ACTION_FORBIDDEN")
        pcall(UIParent.UnregisterEvent, UIParent, "MACRO_ACTION_BLOCKED")
    end
    if GameEvent and GameEvent.UnregisterInternalEvent then
        pcall(GameEvent.UnregisterInternalEvent, "ADDON_ACTION_BLOCKED")
        pcall(GameEvent.UnregisterInternalEvent, "ADDON_ACTION_FORBIDDEN")
        pcall(GameEvent.UnregisterInternalEvent, "MACRO_ACTION_BLOCKED")
        pcall(GameEvent.UnregisterInternalEvent, "MACRO_ACTION_FORBIDDEN")
    end
end

-----------------------------------------------------------------------
-- Store / notify
-----------------------------------------------------------------------

local function Notify(errorObject, isNew)
    if EventRegistry and EventRegistry.TriggerEvent then
        pcall(EventRegistry.TriggerEvent, EventRegistry, "XiusDebug.BugGrabbed", errorObject)
    end
    if isNew then
        Fn.PlayAlert()
        Fn.ChatNotify(errorObject)
        local db = State.db
        if db and db.autoOpen and not Fn.InCombat() then
            if ns.UI and ns.UI.Open then
                ns.UI.Open()
            end
        elseif ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.Refresh then
            ns.UI.Refresh(false)
        elseif ns.UI and ns.UI.RefreshDisplay then
            ns.UI.RefreshDisplay()
        end
    elseif ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.Refresh then
        ns.UI.Refresh(false)
    end
end

local function StoreError(errorObject)
    local db = ErrorsDB()
    if type(db) ~= "table" then
        return
    end
    tinsert(db, errorObject)
    PruneToCap(db)
end

-----------------------------------------------------------------------
-- Capture
-----------------------------------------------------------------------

local function GrabErrorBody(errorMessage, isSimple, forcedType)
    local now = GetTime and GetTime() or 0
    msgsAllowed = msgsAllowed + (now - msgsAllowedLastTime) * THROTTLE_PER_SEC
    msgsAllowedLastTime = now
    if msgsAllowed < 1 then
        if not paused then
            paused = true
            if now > lastWarningTime + 10 then
                lastWarningTime = now
                pcall(Fn.Print, "|cffffff00Too many errors — capture paused briefly.|r")
            end
        end
        return
    end
    paused = false
    if msgsAllowed > THROTTLE_PER_SEC then
        msgsAllowed = THROTTLE_PER_SEC
    end
    msgsAllowed = msgsAllowed - 1

    if IsSecret(errorMessage) then
        errorMessage = "Secret value error (details hidden by the client)."
        forcedType = forcedType or "secret"
    else
        errorMessage = SafeString(errorMessage)
    end
    if errorMessage == "" then
        return
    end
    if find(errorMessage, "XiusDebug", 1, true) then
        return
    end

    local stack, level
    local locals
    if not isSimple then
        stack, level = GetErrorStack()
        locals = GetErrorLocals(level)
    else
        stack = ""
    end

    local key = ErrorKey(errorMessage, stack)
    if Grabber.IsMuted(key) then
        return
    end

    local db = ErrorsDB()
    if type(db) ~= "table" then
        return
    end
    local existing, position = FindByKey(db, key)

    if existing then
        local prevBump = existing._lastBump or existing.time or 0
        local nowTime = time()
        local elapsed = nowTime - prevBump
        existing.counter = (existing.counter or 1) + 1
        existing.time = nowTime
        existing._lastBump = nowTime
        EnrichError(existing, existing.message, existing.stack or stack, isSimple, forcedType or existing.errorType)
        local session = SessionId()
        if existing.session ~= session then
            tremove(db, position)
            existing.session = session
            if not isSimple then
                existing.stack = stack
                existing.locals = locals
            end
            StoreError(existing)
            pcall(Notify, existing, true)
        else
            if elapsed > 10 then
                tremove(db, position)
                StoreError(existing)
            end
            if elapsed > 30 then
                pcall(Notify, existing, true)
            else
                pcall(Notify, existing, false)
            end
        end
        return
    end

    local errorObject = AcquireErrorTable()
    errorObject.message = errorMessage
    errorObject.stack = stack
    errorObject.locals = locals
    errorObject.session = SessionId()
    errorObject.time = time()
    errorObject.counter = 1
    errorObject.id = nextId
    errorObject._key = key
    errorObject._lastBump = errorObject.time
    EnrichError(errorObject, errorMessage, stack, isSimple, forcedType)
    nextId = nextId + 1

    StoreError(errorObject)
    pcall(Notify, errorObject, true)
end

local function GrabError(errorMessage, isSimple, forcedType)
    -- Re-entrancy guard: Notify / UI.Open must never re-enter (C stack overflow).
    if grabbing then
        return
    end
    grabbing = true
    pcall(GrabErrorBody, errorMessage, isSimple, forcedType)
    grabbing = false
end

Grabber.Grab = GrabError

-----------------------------------------------------------------------
-- Filtering helpers used by the viewer
-----------------------------------------------------------------------

function Grabber.PassesFilter(err, filterMode)
    if not err then
        return false
    end
    if Grabber.IsMuted(err._key) then
        return false
    end
    if filterMode == "xius" then
        return err.isXius == true or (Fn.IsXiusAddon and Fn.IsXiusAddon(err.source))
    end
    return true
end

function Grabber.GetFilteredErrors(sessionId, filterMode, into)
    local db = ErrorsDB()
    local out = into or filterBuf
    wipe(out)
    if type(db) ~= "table" then
        return out
    end
    filterMode = filterMode or (State.db and State.db.filterMode) or "all"
    for i = 1, #db do
        local err = db[i]
        if err and (not sessionId or err.session == sessionId) and Grabber.PassesFilter(err, filterMode) then
            -- Backfill classification for older saved errors.
            if not err.source or not err.errorType then
                EnrichError(err, err.message, err.stack, false, err.errorType)
            end
            out[#out + 1] = err
        end
    end
    return out
end

-----------------------------------------------------------------------
-- Public API
-----------------------------------------------------------------------

function Grabber.GetDB()
    return ErrorsDB()
end

function Grabber.GetSessionId()
    return SessionId()
end

function Grabber.IsPaused()
    return paused
end

function Grabber.GetErrorByID(tableID)
    local db = ErrorsDB()
    if not db then
        return nil
    end
    local want = tostring(tableID)
    for i = #db, 1, -1 do
        local err = db[i]
        if tostring(err) == want or tostring(err.id) == want then
            return err
        end
    end
end

function Grabber.GetErrors(sessionId)
    local db = ErrorsDB()
    if not db then
        return {}
    end
    if not sessionId then
        return db
    end
    local out = {}
    for i = 1, #db do
        local err = db[i]
        if err and err.session == sessionId then
            out[#out + 1] = err
        end
    end
    return out
end

function Grabber.StoreError(errorObject)
    if type(errorObject) ~= "table" then
        return
    end
    if not errorObject.id then
        errorObject.id = nextId
        nextId = nextId + 1
    end
    if not errorObject._key then
        errorObject._key = ErrorKey(errorObject.message, errorObject.stack)
    end
    if not errorObject.counter then
        errorObject.counter = 1
    end
    if not errorObject.session then
        errorObject.session = SessionId()
    end
    if not errorObject.time then
        errorObject.time = time()
    end
    EnrichError(errorObject, errorObject.message, errorObject.stack, false, errorObject.errorType)
    if Grabber.IsMuted(errorObject._key) then
        return
    end
    StoreError(errorObject)
end

function Grabber.Reset()
    local db = ErrorsDB()
    if db then
        for i = #db, 1, -1 do
            RecycleErrorTable(db[i])
            db[i] = nil
        end
    end
    if State.db then
        State.db.errors = db
        State.errors = db
    end
    State.sessionNewCount = 0
    if EventRegistry and EventRegistry.TriggerEvent then
        pcall(EventRegistry.TriggerEvent, EventRegistry, "XiusDebug.BugsWiped")
    end
end

function Grabber.GetChatLink(errorObject)
    local id = errorObject and errorObject.id or 0
    return ("|Haddon:xiusdebug:%d|h|cffff0000[Error %s]|r|h"):format(id, tostring(id))
end

function Grabber.OnDBReady()
    local db = Fn.EnsureDB()
    State.errors = db.errors
    if not loadErrorsMerged and #loadErrors > 0 then
        for i = 1, #loadErrors do
            local err = loadErrors[i]
            err.session = SessionId()
            EnrichError(err, err.message, err.stack, false, err.errorType)
            local existing = FindByKey(db.errors, err._key or ErrorKey(err.message, err.stack))
            if existing then
                existing.counter = (existing.counter or 1) + (err.counter or 1)
                RecycleErrorTable(err)
            else
                StoreError(err)
            end
        end
        wipe(loadErrors)
    end
    loadErrorsMerged = true
    PruneToCap(db.errors)
    local maxId = 0
    for i = 1, #db.errors do
        local err = db.errors[i]
        local id = tonumber(err.id) or 0
        if id > maxId then
            maxId = id
        end
        if not err._key then
            err._key = ErrorKey(err.message, err.stack)
        end
        if not err.source or not err.errorType then
            EnrichError(err, err.message, err.stack, false, err.errorType)
        end
    end
    nextId = maxId + 1
    SuppressBlizzardPopups()
end

function Grabber.OnLogin()
    SuppressBlizzardPopups()
end

function Grabber.ApplySuppressSetting()
    SuppressBlizzardPopups()
end

-----------------------------------------------------------------------
-- Taint / blocked / forbidden / LUA_WARNING events
-----------------------------------------------------------------------

local events = {}
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local handler = events[event]
    if handler then
        handler(...)
    end
end)

local function ShouldCaptureTaint()
    local db = State.db
    return not db or db.captureTaint ~= false
end

local badAddons = {}

local function RecordAddonTaint(tag, addonNameArg, addonFunc)
    if not ShouldCaptureTaint() then
        return
    end
    local name = SafeString(addonNameArg)
    if name == "" then
        name = "<name>"
    end
    local key = tag .. ":" .. name
    if badAddons[key] then
        return
    end
    badAddons[key] = true
    local fnName = SafeString(addonFunc)
    if fnName == "" then
        fnName = "<func>"
    end
    GrabError(format("[%s] AddOn '%s' tried to call the protected function '%s'.",
        tag, name, fnName), true, "taint")
end

function events.ADDON_ACTION_FORBIDDEN(addonNameArg, addonFunc)
    RecordAddonTaint("ADDON_ACTION_FORBIDDEN", addonNameArg, addonFunc)
end

function events.ADDON_ACTION_BLOCKED(addonNameArg, addonFunc)
    RecordAddonTaint("ADDON_ACTION_BLOCKED", addonNameArg, addonFunc)
end

local function RecordMacroTaint(tag, funcName)
    if not ShouldCaptureTaint() then
        return
    end
    local fnName = SafeString(funcName)
    if fnName == "" then
        fnName = "<func>"
    end
    GrabError(format("[%s] Macro tried to call the protected function '%s'.",
        tag, fnName), true, "taint")
end

function events.MACRO_ACTION_FORBIDDEN(funcName)
    RecordMacroTaint("MACRO_ACTION_FORBIDDEN", funcName)
end

function events.MACRO_ACTION_BLOCKED(funcName)
    RecordMacroTaint("MACRO_ACTION_BLOCKED", funcName)
end

function events.LUA_WARNING(warningText, ...)
    if not ShouldCaptureTaint() then
        return
    end
    local text = warningText
    if select("#", ...) >= 1 then
        local second = ...
        if type(second) == "string" then
            text = second
        end
    end
    if not text then
        text = ""
    end
    local forced
    local low = lower(SafeString(text))
    if find(low, "secret", 1, true) then
        forced = "secret"
    end
    GrabError("LUA_WARNING: " .. SafeString(text), true, forced)
end

eventFrame:RegisterEvent("ADDON_ACTION_BLOCKED")
eventFrame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
eventFrame:RegisterEvent("LUA_WARNING")
pcall(eventFrame.RegisterEvent, eventFrame, "MACRO_ACTION_BLOCKED")
pcall(eventFrame.RegisterEvent, eventFrame, "MACRO_ACTION_FORBIDDEN")

do
    local noop = function() end
    eventFrame.RegisterEvent = noop
    eventFrame.UnregisterEvent = noop
    eventFrame.SetScript = noop
end

-----------------------------------------------------------------------
-- Install error handler
-----------------------------------------------------------------------

local function InstallHandler()
    owningHandler = true
    real_seterrorhandler(function(msg)
        -- pcall so a failure inside capture never re-enters the error handler.
        pcall(GrabError, msg, false, nil)
    end)
    SuppressBlizzardPopups()
end

InstallHandler()

if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link)
        local safeLink = SafeString(link)
        local id = safeLink ~= "" and safeLink:match("^addon:xiusdebug:(%d+)")
        if not id then
            return
        end
        if ns.UI and ns.UI.OpenToId then
            ns.UI.OpenToId(tonumber(id))
        elseif ns.UI and ns.UI.Open then
            ns.UI.Open()
        end
    end, {})
end

ns.FormatError = function(_, err)
    if ns.UI and ns.UI.FormatError then
        return ns.UI.FormatError(err)
    end
    return err and err.message or ""
end
