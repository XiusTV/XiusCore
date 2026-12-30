--[[
    Xius Debug — Core
    Namespace, defaults, saved variables, slash commands, and shared helpers.
    Modern / Retail API. Lua 5.1 safe (namespace tables keep file-scope locals low).
]]

local coreAddonName, coreNS = ...

coreNS.Debug = coreNS.Debug or {}
local ns = coreNS.Debug

if type(_G.XiusCore) == "table" then
    _G.XiusCore.hasEmbeddedDebug = true
end
if type(_G.XiusUI) == "table" then
    _G.XiusUI.hasEmbeddedDebug = true
end

local addonName = coreAddonName

ns.State = ns.State or {}
ns.UI = ns.UI or {}
ns.Const = ns.Const or {}
ns.Fn = ns.Fn or {}

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local UI = ns.UI

Const.ADDON = addonName
Const.TITLE = "Xius Debug"
Const.VERSION = "1.3.2"
Const.DB_VERSION = 2
-- Cap stored history so XiusDebugDB never bloats reload times.
Const.MAX_ERRORS = 50
Const.WHITE = "Interface\\Buttons\\WHITE8X8"

--[[
    Taint / tooltip policy:
    - Never call SetAttribute on protected Blizzard frames (especially in combat).
    - Never register TooltipDataProcessor (no tooltip post-call loops).
    - Never SetHyperlink / SetBagItem / C_TooltipInfo from this addon.
    - Own frames only: StartMoving / UIPanel buttons / GameTooltip owner tips.
]]
Const.GOLD = { 1, 209 / 255, 0, 1 }
Const.CRIMSON = { 196 / 255, 30 / 255, 58 / 255, 1 }
Const.CYAN = { 0, 204 / 255, 1, 1 }
Const.SILVER = { 0.72, 0.74, 0.78, 1 }
Const.OFFWHITE = { 0.92, 0.92, 0.90, 1 }
Const.WINDOW_BG = { 18 / 255, 18 / 255, 20 / 255, 0.96 }
Const.ALERT_SOUND = 8959 -- SOUNDKIT.RAID_WARNING

-- Known Xius suite folder names for the "Xius Suite Only" filter.
Const.XIUS_SUITE = {
    XiusCore = true,
    XiusBuffTracker = true,
    XiusDebug = true,
    XiusFrames = true,
    XiusItsDead = true,
    XiusGearSet = true,
    XiusInstances = true,
    XiusLFG = true,
    XiusMaps = true,
    XiusOneBank = true,
    XiusTooltip = true,
    XiusXPRepTracker = true,
    XiusThreatMeter = true,
    XiusMaxGraphics = true,
    XiusMarksBar = true,
    XiusKillStreak = true,
    XiusLayer = true,
    XiusSpellUpgrade = true,
}

Const.ERROR_TYPES = {
    lua = { id = "lua", label = "LUA ERROR", color = "|cffff6b6b" },
    secret = { id = "secret", label = "SECRET VALUE", color = "|cffc48cff" },
    taint = { id = "taint", label = "TAINT / BLOCKED", color = "|cffffb347" },
    overflow = { id = "overflow", label = "STACK OVERFLOW", color = "|cffff3355" },
}

Const.DEFAULTS = {
    dbVersion = 2,
    suppressBlizzard = true,
    captureTaint = true,
    chatNotify = true,
    playSound = false,
    autoOpen = false,
    showMinimap = true,
    minimapAngle = 200,
    filterMode = "all", -- "all" | "xius"
    showLocals = true,
    fontSize = "GameFontHighlight",
    point = { "CENTER", "CENTER", 0, 80 },
    width = 780,
    height = 420,
    scale = 1,
}

State.sessionId = 0
State.sessionBumped = false
State.errors = nil
State.db = nil
State.ready = false
State.lastChatAt = 0
State.lastSoundAt = 0
State.sessionNewCount = 0
State.muted = State.muted or {} -- session-only mute map (error _key -> true)

local function CopyDefaults(src, dst)
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

-- Cached once — avoids per-call format + table index churn in chat spam paths.
Const.CHAT_PREFIX = Const.CHAT_PREFIX or "|cffFFD100[Xius Debug]|r "

function Fn.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(Const.CHAT_PREFIX .. tostring(msg or ""))
    end
end

function Fn.GetDB()
    return State.db
end

local function CopyValueDeep(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do
        copy[k] = CopyValueDeep(v, seen)
    end
    return copy
end

-- One-time, non-destructive migration from legacy XiusDebugDB into XiusCoreDB.debug.
local function MigrateLegacyDebugDB(dst)
    if type(dst) ~= "table" or dst._migratedFromLegacy then
        return
    end
    local legacy = _G.XiusDebugDB
    if type(legacy) ~= "table" or next(legacy) == nil then
        return
    end
    for k, v in pairs(legacy) do
        if k == "errors" then
            if type(v) == "table" and (type(dst.errors) ~= "table" or #dst.errors == 0) then
                dst.errors = CopyValueDeep(v)
            end
        elseif k == "showMinimap" then
            if type(v) == "boolean" and not dst._userSetMinimap then
                dst.showMinimap = v
            end
        elseif k == "minimapAngle" then
            if type(v) == "number" and not dst._userSetMinimapAngle then
                dst.minimapAngle = v
            end
        elseif dst[k] == nil then
            dst[k] = CopyValueDeep(v)
        end
    end
    dst._migratedFromLegacy = true
end

function Fn.EnsureDB()
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.debug) ~= "table" then
        XiusCoreDB.debug = {}
    end
    MigrateLegacyDebugDB(XiusCoreDB.debug)
    local db = CopyDefaults(Const.DEFAULTS, XiusCoreDB.debug)
    if type(db.errors) ~= "table" then
        db.errors = {}
    end
    if type(db.session) ~= "number" then
        db.session = 0
    end
    -- Only normalize unknown filter modes; never clobber a valid "xius"/"all" choice.
    if db.filterMode ~= "xius" and db.filterMode ~= "all" then
        db.filterMode = "all"
    end
    if type(db.showLocals) ~= "boolean" then
        db.showLocals = true
    end
    db.dbVersion = Const.DB_VERSION
    XiusCoreDB.debug = db
    if type(XiusUIDB) == "table" then
        XiusUIDB.debug = db
    end
    State.db = db
    State.errors = db.errors
    -- Trim any legacy saves that still hold > MAX_ERRORS entries.
    if ns.Grabber and ns.Grabber.PruneNow then
        ns.Grabber.PruneNow()
    else
        local maxErr = Const.MAX_ERRORS or 50
        while #db.errors > maxErr do
            local old = table.remove(db.errors, 1)
            if type(old) == "table" and wipe then
                wipe(old)
            end
        end
    end
    return db
end

function Fn.BumpSession()
    if State.sessionBumped then
        return State.sessionId
    end
    local db = Fn.EnsureDB()
    db.session = (tonumber(db.session) or 0) + 1
    State.sessionId = db.session
    State.sessionBumped = true
    State.sessionNewCount = 0
    State.muted = State.muted or {}
    wipe(State.muted)
    return State.sessionId
end

-- True while XiusCore is present (it always is when this addon is loaded).
function Fn.CoreReady()
    return _G.XiusCore ~= nil
end

-- Secret-value checks always go through XiusCore's SecretValue service.
function Fn.SecretSvc()
    if not State.secretSvc then
        local core = _G.XiusCore
        if core and core.UseService then
            local ok, svc = pcall(core.UseService, core, "SecretValue")
            if ok and svc then
                State.secretSvc = svc
            end
        end
    end
    return State.secretSvc
end

function Fn.IsSecret(value)
    if value == nil then
        return false
    end
    local svc = Fn.SecretSvc()
    if svc then
        return svc:IsSecret(value)
    end
    -- Service momentarily unavailable: fail closed so a hidden value is never read.
    return true
end

function Fn.InCombat()
    if type(InCombatLockdown) ~= "function" then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true -- fail closed: treat secret/error as in-combat
    end
    if Fn.IsSecret(locked) or locked == true then
        return true
    end
    return false
end

function Fn.PlayAlert()
    local db = State.db
    if not db or not db.playSound then
        return
    end
    local now = GetTime and GetTime() or 0
    if now - (State.lastSoundAt or 0) < 3 then
        return
    end
    State.lastSoundAt = now
    if PlaySound then
        pcall(PlaySound, Const.ALERT_SOUND, "Master")
    end
end

function Fn.ChatNotify(errorObject)
    local db = State.db
    if not db or not db.chatNotify then
        return
    end
    local now = GetTime and GetTime() or 0
    if now - (State.lastChatAt or 0) < 3 then
        return
    end
    State.lastChatAt = now
    State.sessionNewCount = (State.sessionNewCount or 0) + 1
    local n = State.sessionNewCount
    local label = n == 1 and "1 new error" or (tostring(n) .. " new errors")
    local id = errorObject and errorObject.id or 0
    Fn.Print(("|Haddon:xiusdebug:%d|h|cff00ccff[Xius Debug: %s]|r|h"):format(id, label))
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function RefreshDebugTab()
    local Lib = SettingsLib()
    local function Go()
        if Lib and Lib.ShowPage and Lib.page == "General" and Lib.frame and Lib.frame:IsShown() then
            Lib:ShowPage("General", "debug")
        elseif Lib and Lib.RefreshPage then
            Lib:RefreshPage()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Go)
    else
        Go()
    end
end

function ns.ResetDefaults()
    local db = State.db or Fn.EnsureDB()
    if not db then
        return
    end
    local errors = db.errors
    local session = db.session
    local migrated = db._migratedFromLegacy
    if wipe then
        wipe(db)
    else
        for k in pairs(db) do
            db[k] = nil
        end
    end
    for k, v in pairs(Const.DEFAULTS) do
        db[k] = CopyValueDeep(v)
    end
    db.errors = errors or {}
    db.session = session or 1
    if migrated then
        db._migratedFromLegacy = true
    end
    if UI.ApplyMinimapSetting then
        UI.ApplyMinimapSetting()
    end
    if ns.Grabber and ns.Grabber.ApplySuppressSetting then
        ns.Grabber.ApplySuppressSetting()
    end
    UI.showLocals = db.showLocals ~= false
    if UI.Refresh then
        UI.Refresh(false)
    end
    RefreshDebugTab()
end

function ns.BuildOptionsContent(api)
    local db = State.db or Fn.EnsureDB()
    if not db then
        api:AddNote("Xius Debug is still loading. Close this window and open it again.")
        return
    end

    api:AddSection("Capture")
    api:AddCheckbox("Suppress Blizzard Error Popup", function()
        return db.suppressBlizzard ~= false
    end, function(value)
        db.suppressBlizzard = value and true or false
        if ns.Grabber and ns.Grabber.ApplySuppressSetting then
            ns.Grabber.ApplySuppressSetting()
        end
    end, "Owns the Lua error handler so Blizzard's red error frame never pops up. Errors still go into Xius Debug.")

    api:AddCheckbox("Capture Taint / Blocked Actions", function()
        return db.captureTaint ~= false
    end, function(value)
        db.captureTaint = value and true or false
    end, "Records ADDON_ACTION_BLOCKED / FORBIDDEN, MACRO_ACTION_BLOCKED / FORBIDDEN, and LUA_WARNING events.")

    api:AddSection("Alerts")
    api:AddCheckbox("Print Chat Notification", function()
        return db.chatNotify ~= false
    end, function(value)
        db.chatNotify = value and true or false
    end, "Prints a clickable [Xius Debug: N new error] link in chat when a new unique error is captured.")

    api:AddCheckbox("Play Alert Sound", function()
        return db.playSound and true or false
    end, function(value)
        db.playSound = value and true or false
    end, "Plays the raid-warning sound when a new error is captured (throttled).")

    api:AddCheckbox("Auto-Open Viewer on Error (Out of Combat Only)", function()
        return db.autoOpen and true or false
    end, function(value)
        db.autoOpen = value and true or false
    end, "Opens the Xius Debug window when a new error arrives, but never while you are in combat.")

    api:AddSection("Window")
    api:AddCheckbox("Show Minimap Button", function()
        local cur = Fn.EnsureDB()
        return cur.showMinimap ~= false
    end, function(value)
        local cur = Fn.EnsureDB()
        cur.showMinimap = value and true or false
        cur._userSetMinimap = true
        if UI.ApplyMinimapSetting then
            UI.ApplyMinimapSetting()
        end
    end, "Shows Xius Debug's own minimap button (saved in XiusCoreDB.debug.showMinimap).")

    api:AddCheckbox("Xius Suite filter by default", function()
        return db.filterMode == "xius"
    end, function(value)
        db.filterMode = value and "xius" or "all"
        if UI.Refresh then
            UI.Refresh(true)
        end
    end, "When on, the viewer opens filtered to Xius* addons. You can still toggle All Addons in the window toolbar.")

    api:AddCheckbox("Show Locals by default", function()
        return db.showLocals ~= false
    end, function(value)
        db.showLocals = value and true or false
        if UI then
            UI.showLocals = db.showLocals
            if UI.Refresh then
                UI.Refresh(false)
            end
        end
    end, "Includes the Locals snapshot in the error readout. Toggleable live via the Locals button.")

    if api.AddButtonRow then
        api:AddButtonRow("Open error viewer", "Open Viewer", function()
            if UI.Open then
                UI.Open()
            end
        end, "Shows the dark-charcoal Xius Debug window.")
    else
        api:AddButton("Open Viewer", function()
            if UI.Open then
                UI.Open()
            end
        end)
    end

    api:AddSection("Data")
    local count = db.errors and #db.errors or 0
    api:AddNote(("Stored errors: %d / %d"):format(count, Const.MAX_ERRORS or 50))

    if api.AddButtonRow then
        api:AddButtonRow("Wipe stored errors", "Wipe Errors", function()
            Fn.WipeErrors()
            RefreshDebugTab()
        end, "Deletes every captured error from XiusCoreDB.debug. Cannot be undone.")
    else
        api:AddButton("Wipe Stored Errors", function()
            Fn.WipeErrors()
            RefreshDebugTab()
        end)
    end
end

function Fn.OpenConfig()
    local function openNow()
        local Lib = SettingsLib()
        if Lib and Lib.OpenModule then
            Lib:OpenModule("General", "debug")
        elseif Lib and Lib.Open then
            Lib:Open("General", "debug")
        end
    end
    if Fn.InCombat() then
        Fn.Print("Options open after combat.")
        local core = _G.XiusCore
        local gate = core and core.UseService and core:UseService("CombatGate")
        if gate and gate.Defer then
            gate:Defer("xdebug-open-options", openNow)
            return
        end
        return
    end
    openNow()
end

function Fn.ToggleViewer()
    if UI.Toggle then
        UI.Toggle()
        return
    end
    Fn.Print("Viewer is still loading.")
end

function Fn.WipeErrors()
    if ns.Grabber and ns.Grabber.Reset then
        ns.Grabber.Reset()
    elseif State.errors then
        wipe(State.errors)
    end
    State.sessionNewCount = 0
    if UI.Refresh then
        UI.Refresh(true)
    end
    Fn.Print("All stored errors wiped.")
end

function Fn.IsXiusAddon(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    if Const.XIUS_SUITE[name] then
        return true
    end
    return string.sub(name, 1, 4) == "Xius"
end

local function SlashHandler(msg)
    if not Fn.CoreReady() then
        Fn.Print(ns.CORE_REQUIRED_MSG)
        return
    end
    if Fn.IsSecret(msg) or type(msg) ~= "string" then
        msg = ""
    else
        msg = msg:match("^%s*(.-)%s*$") or ""
    end
    local lower = string.lower(msg)
    if lower == "config" or lower == "options" or lower == "opt" or lower == "settings" then
        Fn.OpenConfig()
        return
    end
    if lower == "wipe" or lower == "reset" or lower == "clear" then
        Fn.WipeErrors()
        return
    end
    if lower == "help" then
        Fn.Print("/xbug — toggle error viewer")
        Fn.Print("/xbug config — open Debug settings in XiusCore")
        Fn.Print("/xbug wipe — clear stored errors")
        Fn.Print("/xbug bench — snapshot Lua memory, suite memory, events, and frames")
        Fn.Print("/xbug bench start|stop — measure a toggle or window open")
        return
    end
    if lower == "bench" or lower:match("^bench%s+") then
        local arg = lower:match("^bench%s+(%S+)") or ""
        if ns.Bench and ns.Bench.Run then
            ns.Bench.Run(arg)
        else
            Fn.Print("Benchmark helper is still loading.")
        end
        return
    end
    Fn.ToggleViewer()
end

SlashCmdList.XIUSDEBUG = SlashHandler
SLASH_XIUSDEBUG1 = "/xbug"
SLASH_XIUSDEBUG2 = "/xdebug"
SLASH_XIUSDEBUG3 = "/xiusdebug"

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == addonName then
        Fn.EnsureDB()
        Fn.BumpSession()
        State.ready = true
        if ns.Grabber and ns.Grabber.OnDBReady then
            ns.Grabber.OnDBReady()
        end
        if ns.Options and ns.Options.OnLoaded then
            ns.Options.OnLoaded()
        end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        if not State.ready then
            Fn.EnsureDB()
            Fn.BumpSession()
            State.ready = true
            if ns.Grabber and ns.Grabber.OnDBReady then
                ns.Grabber.OnDBReady()
            end
        else
            -- Legacy XiusDebugDB loads after XiusCore; run one-time migration now if not yet migrated.
            Fn.EnsureDB()
        end
        if ns.Grabber and ns.Grabber.OnLogin then
            ns.Grabber.OnLogin()
        end
        if ns.Options and ns.Options.OnLoaded then
            ns.Options.OnLoaded()
        end
        if ns.UI and ns.UI.EnsureMinimap then
            ns.UI.EnsureMinimap()
        end
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

-- SavedVariables are available (LoadSavedVariablesFirst). Do NOT bump session here.
Fn.EnsureDB()
if State.db and type(State.db.session) == "number" and State.sessionId == 0 then
    State.sessionId = State.db.session
end

if _G.XiusUI and _G.XiusUI.RegisterModule then
    _G.XiusUI:RegisterModule("Debug", ns)
end

--[[
    Xius Debug — on-demand idle/runtime benchmark helper.
    Measures Lua memory, suite addon memory, XiusCore event-bus size, and
    created frame count. Runs only when /xbug bench is invoked.
]]

ns.Bench = ns.Bench or {}
local Bench = ns.Bench

local type = type
local pcall = pcall
local format = string.format
local collectgarbage = collectgarbage

local baseline = nil

local function LuaMemoryKB()
    if not collectgarbage then
        return 0
    end
    local ok, kb = pcall(collectgarbage, "count")
    if ok and type(kb) == "number" then
        return kb
    end
    return 0
end

local function SuiteMemoryKB()
    if type(UpdateAddOnMemoryUsage) == "function" then
        pcall(UpdateAddOnMemoryUsage)
    end
    if type(GetAddOnMemoryUsage) ~= "function" then
        return 0, 0
    end
    local total = 0
    local loaded = 0
    local n = 0
    if C_AddOns and C_AddOns.GetNumAddOns then
        n = C_AddOns.GetNumAddOns() or 0
    elseif GetNumAddOns then
        n = GetNumAddOns() or 0
    end
    for i = 1, n do
        local name
        if C_AddOns and C_AddOns.GetAddOnInfo then
            name = C_AddOns.GetAddOnInfo(i)
        elseif GetAddOnInfo then
            name = GetAddOnInfo(i)
        end
        if type(name) == "string" and Fn.IsXiusAddon and Fn.IsXiusAddon(name) then
            local ok, kb = pcall(GetAddOnMemoryUsage, name)
            if ok and type(kb) == "number" then
                total = total + kb
                loaded = loaded + 1
            end
        end
    end
    return total, loaded
end

local function CountFrames(root, depth)
    if not root or depth > 14 then
        return 0
    end
    local n = 1
    if root.GetChildren then
        local ok, a, b, c, d, e, f, g, h, i, j = pcall(root.GetChildren, root)
        if ok then
            local kids = { a, b, c, d, e, f, g, h, i, j }
            -- GetChildren can return more than 10 frames; fall back to a second pass.
            if root.GetNumChildren then
                local nOk, count = pcall(root.GetNumChildren, root)
                if nOk and type(count) == "number" and count > 10 then
                    kids = { root:GetChildren() }
                end
            end
            for idx = 1, #kids do
                n = n + CountFrames(kids[idx], depth + 1)
            end
        end
    end
    return n
end

local function CoreEventCount()
    local ui = _G.XiusUI or _G.XiusCore
    if ui and type(ui.CountRegisteredEvents) == "function" then
        local ok, n = pcall(ui.CountRegisteredEvents, ui)
        if ok and type(n) == "number" then
            return n
        end
    end
    return 0
end

function Bench.Snapshot()
    local suiteKB, suiteAddons = SuiteMemoryKB()
    local frames = 0
    if _G.UIParent then
        frames = CountFrames(_G.UIParent, 0)
    end
    if _G.EnumerateFrames then
        local counted = 0
        local frame = _G.EnumerateFrames()
        while frame do
            counted = counted + 1
            frame = _G.EnumerateFrames(frame)
        end
        if counted > frames then
            frames = counted
        end
    end
    return {
        luaKB = LuaMemoryKB(),
        suiteKB = suiteKB,
        suiteAddons = suiteAddons,
        coreEvents = CoreEventCount(),
        frames = frames,
    }
end

local function PrintSnap(label, snap)
    Fn.Print(format(
        "%s — Lua %.1f KB | suite %.1f KB (%d addons) | XiusCore events %d | frames %d",
        label,
        snap.luaKB or 0,
        snap.suiteKB or 0,
        snap.suiteAddons or 0,
        snap.coreEvents or 0,
        snap.frames or 0
    ))
end

function Bench.Run(msg)
    msg = type(msg) == "string" and msg or ""
    local snap = Bench.Snapshot()
    if msg == "start" or msg == "mark" then
        baseline = snap
        PrintSnap("Bench baseline", snap)
        Fn.Print("Toggle a module or open a window, then /xbug bench stop")
        return snap
    end
    if msg == "stop" or msg == "delta" then
        PrintSnap("Bench now", snap)
        if not baseline then
            Fn.Print("No baseline yet. Use /xbug bench start first.")
            return snap
        end
        Fn.Print(format(
            "Delta — Lua %+.1f KB | suite %+.1f KB | XiusCore events %+d | frames %+d",
            (snap.luaKB or 0) - (baseline.luaKB or 0),
            (snap.suiteKB or 0) - (baseline.suiteKB or 0),
            (snap.coreEvents or 0) - (baseline.coreEvents or 0),
            (snap.frames or 0) - (baseline.frames or 0)
        ))
        return snap
    end
    PrintSnap("Bench", snap)
    local ui = _G.XiusUI or _G.XiusCore
    if ui and type(ui.ListRegisteredEvents) == "function" then
        local ok, list = pcall(ui.ListRegisteredEvents, ui)
        if ok and type(list) == "table" and #list > 0 then
            Fn.Print("XiusCore events: " .. table.concat(list, ", "))
        end
    end
    Fn.Print("/xbug bench start — capture a baseline")
    Fn.Print("/xbug bench stop — compare against the baseline")
    return snap
end
