local coreAddonName, coreNS = ...
coreNS.MaxGraphics = coreNS.MaxGraphics or {}
local ADDON, NS = coreAddonName, coreNS.MaxGraphics

-- CVar API + mutable runtime live on ns tables to stay under Lua 5.1 local limits.
NS._cv = NS._cv or {
    Get = (C_CVar and C_CVar.GetCVar) or GetCVar,
    Set = (C_CVar and C_CVar.SetCVar) or SetCVar,
    GetInfo = C_CVar and C_CVar.GetCVarInfo,
    GetDefault = (C_CVar and C_CVar.GetCVarDefault) or GetCVarDefault,
}
NS._rt = NS._rt or {
    initialApplyDone = false,
    reapplyTimer = nil,
    settleTimer = nil,
    fogTimer = nil,
    fogSyncGen = 0,
    reloadPending = false,
    reloadAsked = nil,
    outlineFast = 0.5,
    loginSettleSeconds = 4.35,
    applyingProtect = false,
    missingCVars = {},
    readOnlyCVars = {},
    unwritableOutline = {},
    rejectedMaxCVars = {},
    managedCVarSet = nil,
    managedCVarList = nil,
    outlineTicker = nil,
    outlineQuiet = 0,
    outlineNames = {},
    tintLayer = nil,
    tintTexture = nil,
    reapplyLeft = 0,
    reloadParts = {},
    reloadLines = {},
    bundlePlan = {},
}

local CV = NS._cv
local RT = NS._rt
NS.State = RT
NS.Data.cvars = CV
local tonumber = tonumber
local tostring = tostring
local pairs = pairs
local next = next
local pcall = pcall
local type = type

local function SafeRegister(frame, event)
    pcall(frame.RegisterEvent, frame, event)
end

local function SafeUnregister(frame, event)
    pcall(frame.UnregisterEvent, frame, event)
end

-- Sparkles exist only while outline mode is disabled (0).
-- Turning them off means outline mode High (2) plus the loot-sparkle flag off.
-- Forever applies that change after a full game exit, not a UI reload.
NS.OUTLINE_ON = {
    outlineModeShowLootEffectWhenDisabled = 1,
    graphicsOutlineMode = 0,
    OutlineEngineMode = 0,
    raidGraphicsOutlineMode = 0,
    RAIDOutlineEngineMode = 0,
    Outline = 0,
    ShowQuestObjectHighlightEffect = 1,
}

NS.OUTLINE_OFF = {
    outlineModeShowLootEffectWhenDisabled = 0,
    graphicsOutlineMode = 2,
    OutlineEngineMode = 2,
    raidGraphicsOutlineMode = 2,
    RAIDOutlineEngineMode = 2,
    Outline = 2,
    ShowQuestObjectHighlightEffect = 0,
}

NS.OUTLINE_WATCH = {}
for k in pairs(NS.OUTLINE_OFF) do
    NS.OUTLINE_WATCH[k] = true
    NS.OUTLINE_WATCH[string.lower(k)] = true
end

NS.PROTECT_WATCH = {
    SoftTargetIconGameObject = true,
    SoftTargetIconInteract = true,
}
for k in pairs(NS.OUTLINE_WATCH) do
    NS.PROTECT_WATCH[k] = true
end
for k in pairs(NS.PROTECT_WATCH) do
    NS.PROTECT_WATCH[string.lower(k)] = true
end

do
    local names = RT.outlineNames
    for i = #names, 1, -1 do
        names[i] = nil
    end
    for name in pairs(NS.OUTLINE_OFF) do
        names[#names + 1] = name
    end
end

local function CVarGet(name)
    if type(name) ~= "string" or name == "" or not CV.Get or RT.missingCVars[name] then
        return nil, "missing"
    end
    local ok, value = pcall(CV.Get, name)
    if not ok or value == nil then
        return nil, "missing"
    end
    if NS.IsSecret(value) then
        return nil, "secret"
    end
    return value, "ok"
end

-- Existence + writability check. Never call SetCVar for missing, read-only, or user-locked CVars.
local function CVarExists(name)
    if type(name) ~= "string" or name == "" or RT.missingCVars[name] then
        return false
    end
    if CV.GetInfo then
        local ok, value, defaultValue, _, _, isLockedFromUser, _, isReadOnly = pcall(CV.GetInfo, name)
        if ok then
            if (not NS.IsSecret(isReadOnly) and isReadOnly == true)
                or (not NS.IsSecret(isLockedFromUser) and isLockedFromUser == true) then
                RT.readOnlyCVars[name] = true
            end
            if NS.IsSecret(value) or NS.IsSecret(defaultValue) then
                return true
            end
            if value ~= nil or defaultValue ~= nil then
                return true
            end
        end
    end
    if CV.GetDefault then
        local ok, defaultValue = pcall(CV.GetDefault, name)
        if ok then
            if NS.IsSecret(defaultValue) then
                return true
            end
            if defaultValue ~= nil then
                return true
            end
        end
    end
    local _, status = CVarGet(name)
    return status == "ok" or status == "secret"
end

local function CVarSet(name, value)
    if type(name) ~= "string" or name == "" or RT.missingCVars[name] or RT.readOnlyCVars[name] or not CV.Set then
        return false
    end
    -- Hard gate: never SetCVar on unsupported, renamed, read-only, or locked CVars.
    if not CVarExists(name) then
        RT.missingCVars[name] = true
        return false
    end
    if RT.readOnlyCVars[name] then
        return false
    end
    value = tostring(value)
    -- SetCVar returns true, false, or nil. Nil means a secure CVar refused the write.
    local ok, result = pcall(CV.Set, name, value)
    if ok and result == true then
        return true
    end
    return false
end

local function ValuesMatch(a, b)
    if NS.IsSecret(a) or NS.IsSecret(b) or a == nil or b == nil then
        return false
    end
    local na, nb = tonumber(a), tonumber(b)
    if NS.IsSecret(na) or NS.IsSecret(nb) then
        return false
    end
    if na and nb then
        local delta = na - nb
        if NS.IsSecret(delta) then
            return false
        end
        if delta < 0 then
            delta = -delta
        end
        return delta < 0.001
    end
    return tostring(a) == tostring(b)
end

local function ResolveTargetValue(name, value)
    local fallback = NS.FALLBACK_CVARS and NS.FALLBACK_CVARS[name]
    if fallback ~= nil and RT.rejectedMaxCVars[name] then
        local nv, nf = tonumber(value), tonumber(fallback)
        if nv and nf and nv > nf then
            return fallback
        end
    end
    return value
end

function NS.SyncSavedVariables()
    if NS.db then
        if type(XiusCoreDB) ~= "table" then
            XiusCoreDB = {}
        end
        XiusCoreDB.maxGraphics = NS.db
        if type(XiusUIDB) == "table" and not (NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded()) then
            XiusUIDB.graphics = NS.db
        end
    end
end

local function AddManagedName(set, list, name)
    if type(name) ~= "string" or name == "" or set[name] then
        return
    end
    set[name] = true
    list[#list + 1] = name
end

local function AddManagedBundle(set, list, bundle)
    if type(bundle) ~= "table" then
        return
    end
    for name in pairs(bundle) do
        AddManagedName(set, list, name)
    end
end

function NS.GetManagedCVarNames()
    if RT.managedCVarSet and RT.managedCVarList then
        return RT.managedCVarSet, RT.managedCVarList
    end
    local set, list = {}, {}
    if type(NS.MENU_GRAPHICS) == "table" then
        for _, bundle in pairs(NS.MENU_GRAPHICS) do
            AddManagedBundle(set, list, bundle)
        end
    end
    if type(NS.FEATURES) == "table" then
        for i = 1, #NS.FEATURES do
            local feature = NS.FEATURES[i]
            if feature then
                AddManagedBundle(set, list, feature.ultimate)
                AddManagedBundle(set, list, feature.balance)
                AddManagedBundle(set, list, feature.low)
                AddManagedBundle(set, list, feature.off)
                if type(feature.offByBase) == "table" then
                    for _, bundle in pairs(feature.offByBase) do
                        AddManagedBundle(set, list, bundle)
                    end
                end
            end
        end
    end
    AddManagedBundle(set, list, NS.SAFE_LIGHTING_RESET)
    AddManagedBundle(set, list, NS.FALLBACK_CVARS)
    AddManagedBundle(set, list, NS.OUTLINE_ON)
    AddManagedBundle(set, list, NS.OUTLINE_OFF)
    AddManagedName(set, list, "graphicsQuality")
    AddManagedName(set, list, "RAIDgraphicsQuality")
    AddManagedName(set, list, "SoftTargetIconGameObject")
    AddManagedName(set, list, "SoftTargetIconInteract")
    AddManagedName(set, list, "SoftTargetInteract")
    AddManagedName(set, list, "SoftTargetInteractRange")
    AddManagedName(set, list, "SoftTargetInteractArc")
    AddManagedName(set, list, "SoftTargetInteractOnlyInRange")
    AddManagedName(set, list, "SoftTargetNameplateInteract")
    RT.managedCVarSet = set
    RT.managedCVarList = list
    return set, list
end

-- Snapshot live engine values once before this addon rewrites them.
function NS.CaptureEngineBackup(force)
    if not NS.db or NS.InCombat() then
        return false
    end
    if type(NS.db.engineBackup) ~= "table" then
        NS.db.engineBackup = {}
    end
    local backup = NS.db.engineBackup
    if not force and next(backup) ~= nil then
        return false
    end
    local _, list = NS.GetManagedCVarNames()
    for i = 1, #list do
        local name = list[i]
        if force or backup[name] == nil then
            if CVarExists(name) then
                local value, status = CVarGet(name)
                if status == "ok" and value ~= nil then
                    backup[name] = tostring(value)
                end
            else
                RT.missingCVars[name] = true
            end
        end
    end
    NS.SyncSavedVariables()
    return true
end

function NS.RestoreEngineBackup()
    if NS.InCombat() then
        NS.QueueRestore()
        return false
    end
    local backup = NS.db and NS.db.engineBackup
    local restored = false
    if type(backup) == "table" and next(backup) ~= nil then
        local sliderSet = NS.SLIDER_CVARS
        -- Pass 1: master quality presets first so their callbacks settle before child CVars.
        if backup.graphicsQuality ~= nil and NS.SetCVarIfChanged("graphicsQuality", backup.graphicsQuality) then
            restored = true
        end
        if backup.RAIDgraphicsQuality ~= nil and NS.SetCVarIfChanged("RAIDgraphicsQuality", backup.RAIDgraphicsQuality) then
            restored = true
        end
        -- Pass 2: menu slider CVars before raw CVars.
        for name, value in pairs(backup) do
            if name ~= "graphicsQuality" and name ~= "RAIDgraphicsQuality" and sliderSet and sliderSet[name] then
                if NS.SetCVarIfChanged(name, value) then
                    restored = true
                end
            end
        end
        -- Pass 3a: farclip before horizonStart so fog ratio checks see the restored farclip.
        if backup.farclip ~= nil and NS.SetCVarIfChanged("farclip", backup.farclip) then
            restored = true
        end
        if backup.RAIDfarclip ~= nil and NS.SetCVarIfChanged("RAIDfarclip", backup.RAIDfarclip) then
            restored = true
        end
        -- Pass 3b: remaining raw CVars.
        for name, value in pairs(backup) do
            if name ~= "graphicsQuality" and name ~= "RAIDgraphicsQuality"
                and name ~= "farclip" and name ~= "RAIDfarclip"
                and not (sliderSet and sliderSet[name]) then
                if NS.SetCVarIfChanged(name, value) then
                    restored = true
                end
            end
        end
        -- Only apply safe lighting reset for lighting CVars that were not captured in backup.
        if NS.SAFE_LIGHTING_RESET then
            for name, value in pairs(NS.SAFE_LIGHTING_RESET) do
                if backup[name] == nil then
                    NS.SetCVarIfChanged(name, value)
                end
            end
        end
    elseif NS.SAFE_LIGHTING_RESET then
        NS.ApplyCVarBundle(NS.SAFE_LIGHTING_RESET)
    end
    return restored
end

function NS.SanitizeCustomCVars()
    local db = NS.db
    if not db or type(db.customCVars) ~= "table" then
        return
    end
    local lighting = NS.SAFE_LIGHTING_RESET
    local protected = NS.PRESET_PROTECTED_CVARS
    for name, value in pairs(db.customCVars) do
        local drop = false
        if type(name) ~= "string" or name == "" then
            drop = true
        elseif lighting and lighting[name] ~= nil then
            drop = true
        elseif protected and protected[name] then
            -- Soft-target icons, outline mode, and renderScale are not custom overrides.
            drop = true
        elseif tonumber(value) == nil then
            drop = true
        elseif not NS.InCombat() and not CVarExists(name) then
            RT.missingCVars[name] = true
            drop = true
        end
        if drop then
            db.customCVars[name] = nil
        end
    end
    NS.SyncSavedVariables()
end

-- Diff-only writes. Existence is verified before any SetCVar call.
function NS.SetCVarIfChanged(name, value)
    if type(name) ~= "string" or name == "" or value == nil or NS.IsSecret(value) or RT.missingCVars[name] then
        return false
    end
    -- renderScale (and aliases) stay under the user's display control.
    if NS.PRESET_PROTECTED_CVARS and NS.PRESET_PROTECTED_CVARS[name]
        and (name == "renderScale" or name == "RaidRenderScale") then
        return false
    end
    if not CVarExists(name) then
        RT.missingCVars[name] = true
        return false
    end
    value = ResolveTargetValue(name, value)
    -- Never let horizonStart meet/exceed farclip (strips zone atmospheric fog).
    if NS.SanitizeFogCVar then
        value = NS.SanitizeFogCVar(name, value)
    end
    local current, status = CVarGet(name)
    if NS.InCombat() then
        if status ~= "ok" or not ValuesMatch(current, value) then
            NS.QueueApply()
        end
        return false
    end
    if status == "secret" then
        -- Exists, but the live value is secret: write once without compare.
        return CVarSet(name, value)
    end
    if status ~= "ok" then
        return false
    end
    if ValuesMatch(current, value) or tostring(current) == tostring(value) then
        return false
    end
    local wrote = CVarSet(name, value)
    -- Forever rejects out-of-bounds CVar values and keeps the old value.
    -- Read back the live value; if the engine refused a higher value, apply the Forever ceiling.
    local fallback = NS.FALLBACK_CVARS and NS.FALLBACK_CVARS[name]
    if fallback ~= nil and not ValuesMatch(value, fallback) then
        local nv, nf = tonumber(value), tonumber(fallback)
        if nv and nf and nv > nf then
            local after, afterStatus = CVarGet(name)
            if afterStatus == "ok" and not ValuesMatch(after, value) then
                RT.rejectedMaxCVars[name] = true
                if not ValuesMatch(after, fallback) then
                    wrote = CVarSet(name, fallback) or wrote
                end
            end
        end
    end
    -- After farclip changes, pull horizonStart back under the new ceiling if needed.
    if wrote and (name == "farclip" or name == "RAIDfarclip") and NS.EnsureFogRatio then
        NS.EnsureFogRatio()
    end
    return wrote
end

function NS.GetCVarNumber(name, fallback)
    if NS.db and NS.db.profile == "custom" and type(NS.db.customCVars) == "table" and NS.db.customCVars[name] ~= nil then
        local saved = tonumber(NS.db.customCVars[name])
        if saved then
            return saved
        end
    end
    local val, status = CVarGet(name)
    if status == "ok" then
        local n = tonumber(val)
        if n and not NS.IsSecret(n) then
            return n
        end
    end
    local base = (NS.db and (NS.MENU_GRAPHICS[NS.db.profile] or NS.MENU_GRAPHICS[NS.db.baseProfile])) or NS.MENU_GRAPHICS.ultimate
    if base and base[name] ~= nil then
        return tonumber(base[name]) or fallback
    end
    return fallback
end

function NS.SetCustomCVar(name, value, raidName)
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    if type(name) ~= "string" or name == "" then
        return
    end
    if not CVarExists(name) then
        RT.missingCVars[name] = true
        return
    end
    if raidName and type(raidName) == "string" and raidName ~= "" and not CVarExists(raidName) then
        RT.missingCVars[raidName] = true
        raidName = nil
    end
    local n = tonumber(value)
    if n == nil then
        return
    end
    if NS.SanitizeFogCVar then
        n = tonumber(NS.SanitizeFogCVar(name, n)) or n
    end
    NS.SnapshotPresetToCustom()
    NS.db.customCVars = NS.db.customCVars or {}
    NS.db.customCVars[name] = n
    if raidName then
        local raidVal = n
        if NS.SanitizeFogCVar then
            raidVal = tonumber(NS.SanitizeFogCVar(raidName, n)) or n
        end
        NS.db.customCVars[raidName] = raidVal
    end
    NS.SyncSavedVariables()
    if NS.db.enabled then
        NS.SetCVarIfChanged(name, n)
        if raidName then
            NS.SetCVarIfChanged(raidName, NS.db.customCVars[raidName])
        end
        if (name == "farclip" or name == "horizonStart" or raidName == "RAIDfarclip" or raidName == "RAIDhorizonStart")
            and NS.EnsureFogRatio then
            NS.EnsureFogRatio()
        end
    end
    NS.RefreshOptions()
end

function NS.ApplyCustomCVars()
    local db = NS.db
    if not db or db.profile ~= "custom" or type(db.customCVars) ~= "table" then
        return
    end
    NS.SanitizeCustomCVars()
    for name, val in pairs(db.customCVars) do
        NS.SetCVarIfChanged(name, val)
    end
end


local function BundlePlan(bundle)
    local plan = RT.bundlePlan[bundle]
    if plan then
        return plan
    end
    local sliders, raw = {}, {}
    local sliderSet = NS.SLIDER_CVARS
    for name in pairs(bundle) do
        if sliderSet and sliderSet[name] then
            sliders[#sliders + 1] = name
        else
            raw[#raw + 1] = name
        end
    end
    plan = { sliders, raw }
    RT.bundlePlan[bundle] = plan
    return plan
end

function NS.ApplyCVarBundle(bundle, skipMap, allowProtected)
    if not bundle then
        return false
    end
    if NS.SanitizeFogBundle then
        NS.SanitizeFogBundle(bundle)
    end
    local protected = (not allowProtected) and NS.PRESET_PROTECTED_CVARS or nil
    -- Pass 1 writes menu slider CVars so their engine callbacks run before
    -- pass 2 writes the raw CVars those callbacks would otherwise reset.
    local plan = BundlePlan(bundle)
    local sliderNames, rawNames = plan[1], plan[2]
    local wroteSlider = false
    for i = 1, #sliderNames do
        local name = sliderNames[i]
        local value = bundle[name]
        if value ~= nil and not (skipMap and skipMap[name]) and not (protected and protected[name]) then
            if NS.SetCVarIfChanged(name, value) then
                wroteSlider = true
            end
        end
    end
    for i = 1, #rawNames do
        local name = rawNames[i]
        local value = bundle[name]
        if value ~= nil and not (skipMap and skipMap[name]) and not (protected and protected[name]) then
            NS.SetCVarIfChanged(name, value)
        end
    end
    if NS.EnsureFogRatio then
        NS.EnsureFogRatio()
    end
    return wroteSlider
end

function NS.ApplyMenuGraphics(profile, skipFeatures)
    -- Soft-target icons + outline mode are never part of preset menu writes.
    return NS.ApplyCVarBundle(NS.MENU_GRAPHICS[profile], skipFeatures and NS.FEATURE_CVARS or nil, false)
end

function NS.ApplyGraphicsQuality(profile)
    local quality = NS.PROFILE_QUALITY[profile]
    if quality == nil then
        return false
    end
    local wrote = false
    if NS.SetCVarIfChanged("graphicsQuality", quality) then
        wrote = true
    end
    if NS.SetCVarIfChanged("RAIDgraphicsQuality", quality) then
        wrote = true
    end
    return wrote
end

function NS.ApplySoftTargetIcons()
    local db = NS.db
    if not db then
        return
    end
    if NS.InCombat() then
        NS.QueueApply()
        return
    end
    NS.SetCVarIfChanged("SoftTargetIconGameObject", db.showSoftTargetObjectIcons and 1 or 0)
    NS.SetCVarIfChanged("SoftTargetIconInteract", db.showSoftTargetInteractIcons and 1 or 0)
end

function NS.ApplySoftTargetCVars()
    local db = NS.db
    if not db then
        return
    end
    if NS.InCombat() then
        NS.QueueApply()
        return
    end
    local want = db.enabled and (db.herbSparkles or db.oreSparkles or db.questObjectSparkles)
    if want then
        -- In front of the camera only, gather range. A wide arc was locking onto quest givers.
        local range = db.questObjectSparkles and 28 or 20
        local arc = db.questObjectSparkles and 2 or 1
        NS.SetCVarIfChanged("SoftTargetInteract", 3)
        NS.SetCVarIfChanged("SoftTargetInteractRange", range)
        NS.SetCVarIfChanged("SoftTargetInteractArc", arc)
        NS.SetCVarIfChanged("SoftTargetInteractOnlyInRange", 1)
    else
        -- Mode 3 is this addon's gather targeting. Put it back when sparkles are off while enabled;
        -- when the addon is disabled, RestoreEngineBackup already restored the user's SoftTargetInteract.
        local hasBackup = not db.enabled and type(db.engineBackup) == "table" and db.engineBackup.SoftTargetInteract ~= nil
        if not hasBackup then
            local current, status = CVarGet("SoftTargetInteract")
            if status == "ok" and ValuesMatch(current, 3) then
                NS.SetCVarIfChanged("SoftTargetInteract", 1)
            end
        end
    end
    if db.enabled then
        NS.ApplySoftTargetIcons()
    end
end

function NS.ApplyGathering()
    NS.ApplySoftTargetCVars()
    if NS.Sparkles and NS.Sparkles.Refresh then
        NS.Sparkles.Refresh()
    end
end

local function StopOutlineTicker()
    if RT.outlineTicker then
        RT.outlineTicker:Cancel()
        RT.outlineTicker = nil
    end
end

local function StartOutlineTicker()
    if RT.outlineTicker or not (C_Timer and C_Timer.NewTicker) then
        return
    end
    RT.outlineTicker = C_Timer.NewTicker(RT.outlineFast, function()
        NS.PulseOutline()
    end)
end

function NS.PulseOutline()
    if NS.InCombat() then
        return
    end
    local busy = false
    for i = 1, #RT.outlineNames do
        local name = RT.outlineNames[i]
        if not RT.missingCVars[name] and not RT.unwritableOutline[name] then
            local value = NS.OUTLINE_OFF[name]
            local live, status = CVarGet(name)
            if status == "secret" then
                -- Leave this CVar alone until its value can be read.
            elseif status ~= "ok" then
                if not CVarExists(name) then
                    RT.missingCVars[name] = true
                else
                    RT.unwritableOutline[name] = true
                end
            elseif not ValuesMatch(live, value) then
                busy = true
                NS.SetCVarIfChanged(name, value)
                if RT.missingCVars[name] then
                    RT.unwritableOutline[name] = true
                else
                    local after, afterStatus = CVarGet(name)
                    if afterStatus == "ok" and not ValuesMatch(after, value) then
                        RT.unwritableOutline[name] = true
                    end
                end
            end
        end
    end
    if not RT.outlineTicker then
        return
    end
    if busy then
        RT.outlineQuiet = 0
    else
        RT.outlineQuiet = RT.outlineQuiet + 1
        if RT.outlineQuiet >= 4 then
            StopOutlineTicker()
        end
    end
end

function NS.SyncOutlineSuppressor()
    local db = NS.db
    -- Graphics quality turns outline mode off, and disabled outline mode is the
    -- quest-giver sparkle. Hold High outline mode and the loot-sparkle flag off.
    local want = db and db.enabled and not db.questItemSparkles
    if want then
        RT.outlineQuiet = 0
        StartOutlineTicker()
        NS.PulseOutline()
    else
        StopOutlineTicker()
    end
    if NS.SyncProtectWatch then
        NS.SyncProtectWatch()
    end
end

function NS.ApplySparkleCVars()
    local db = NS.db
    if not db then
        return
    end
    if NS.InCombat() then
        NS.QueueApply()
        NS.SyncOutlineSuppressor()
        return
    end
    local bundle = (db.enabled and db.questItemSparkles) and NS.OUTLINE_ON or NS.OUTLINE_OFF
    -- Outline CVars are owned by the sparkle toggle, not by presets.
    NS.ApplyCVarBundle(bundle, nil, true)
    NS.SyncOutlineSuppressor()
end

function NS.ApplyFeature(def)
    if not def then
        return false
    end
    if NS.InCombat() then
        NS.QueueApply()
        return false
    end
    local intensity = NS.GetFeatureIntensity(def.key)
    if intensity == "off" then
        local offBundle = (NS.GetFeatureOffBundle and NS.GetFeatureOffBundle(def)) or def.off
        return NS.ApplyCVarBundle(offBundle)
    end
    return NS.ApplyCVarBundle(def[intensity] or def.ultimate)
end

function NS.ApplyAllFeatures()
    local list = NS.FEATURES
    local wroteSlider = false
    for i = 1, #list do
        if NS.ApplyFeature(list[i]) then
            wroteSlider = true
        end
    end
    return wroteSlider
end


function NS.ApplyTint()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    local db = NS.db
    local tints = NS.TINTS
    local tintIndex = db and tonumber(db.tint) or 0
    local strength = db and tonumber(db.tintStrength) or 0
    local entry = (db and db.enabled and tints and tintIndex > 0 and strength > 0) and tints[tintIndex] or nil
    local color = entry and entry.color or nil
    if not color then
        if RT.tintLayer then
            RT.tintLayer:Hide()
        end
        return
    end
    if not RT.tintLayer then
        local parent = WorldFrame or UIParent
        local layer = CreateFrame("Frame", nil, parent)
        layer:SetAllPoints()
        layer:SetFrameStrata("BACKGROUND")
        local tex = layer:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints()
        tex:SetBlendMode("MOD")
        RT.tintLayer = layer
        RT.tintTexture = tex
        NS.UI.tintLayer = layer
    end
    local factor = math.max(0, math.min(1, strength / 100))
    local r = 1 - factor * (1 - color[1])
    local g = 1 - factor * (1 - color[2])
    local b = 1 - factor * (1 - color[3])
    if RT.tintTexture then
        RT.tintTexture:SetColorTexture(r, g, b, 1)
    end
    if RT.tintLayer then
        RT.tintLayer:Show()
    end
end

function NS.SetTint(tintIndex, silent)
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    local idx = math.floor((tonumber(tintIndex) or 0) + 0.5)
    local tints = NS.TINTS or {}
    if idx < 0 or idx > #tints then
        idx = 0
    end
    NS.db.tint = idx
    if idx > 0 and (tonumber(NS.db.tintStrength) or 0) <= 0 then
        NS.db.tintStrength = 50
    end
    NS.ApplyTint()
    NS.RefreshOptions()
    if not silent then
        if idx == 0 then
            NS.Print("Color tint disabled (default).")
        else
            NS.Print("Color tint: " .. (tints[idx] and tints[idx].name or tostring(idx)) .. " (" .. tostring(NS.db.tintStrength or 50) .. "%)")
        end
    end
end

function NS.SetTintStrength(strength)
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    local n = math.floor(((tonumber(strength) or 0) / 5) + 0.5) * 5
    NS.db.tintStrength = math.max(0, math.min(100, n))
    NS.ApplyTint()
    NS.RefreshOptions()
end

function NS.ResetTint(silent)
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    NS.db.tint = 0
    NS.db.tintStrength = 50
    NS.ApplyTint()
    NS.RefreshOptions()
    if not silent then
        NS.Print("Color tint reset to default (None).")
    end
end

local function CancelReapplyTimer()
    if RT.reapplyTimer then
        RT.reapplyTimer:Cancel()
        RT.reapplyTimer = nil
    end
end

local function CancelSettleTimer()
    if RT.settleTimer then
        RT.settleTimer:Cancel()
        RT.settleTimer = nil
    end
end

function NS.ApplyAll(full)
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return false
    end
    local db = NS.db
    if not db or not db.enabled then
        CancelReapplyTimer()
        CancelSettleTimer()
        -- Restore the pre-addon engine snapshot, then keep bloom/glow pinned safe.
        NS.RestoreEngineBackup()
        NS.ApplyTint()
        NS.SyncOutlineSuppressor()
        NS.ApplySoftTargetCVars()
        if NS.Sparkles and NS.Sparkles.Refresh then
            NS.Sparkles.Refresh()
        end
        return false
    end
    NS.ApplyTint()
    if NS.InCombat() then
        NS.QueueApply()
        return false
    end
    -- Capture live values once before this addon rewrites them.
    NS.CaptureEngineBackup(false)
    NS.SanitizeCustomCVars()
    local profile = db.profile
    if not (NS.VALID_PROFILES and NS.VALID_PROFILES[profile]) then
        profile = "ultimate"
        db.profile = profile
    end
    local base = db.baseProfile
    if not (NS.VALID_BASE_PROFILES and NS.VALID_BASE_PROFILES[base]) then
        base = (profile ~= "custom" and NS.VALID_BASE_PROFILES and NS.VALID_BASE_PROFILES[profile]) and profile or "ultimate"
        db.baseProfile = base
    end
    local useFeatureBundles = (profile == "custom" or profile == "defaults")
    -- Quality first. Writing it or menu sliders can reset raw CVars a moment later, so reapply.
    local wroteMaster = false
    if profile ~= "custom" or full then
        local targetProfile = (profile ~= "custom") and profile or base
        if NS.ApplyGraphicsQuality(targetProfile) then
            wroteMaster = true
        end
        -- Skip feature-owned CVars when ApplyAllFeatures is about to write their final values.
        if NS.ApplyMenuGraphics(targetProfile, useFeatureBundles) then
            wroteMaster = true
        end
    end
    -- Defaults still runs each feature's off bundle. Fog and sun shafts are on in
    -- the menu baseline and off only in those bundles. Projected textures stay on.
    if useFeatureBundles then
        if NS.ApplyAllFeatures() then
            wroteMaster = true
        end
        NS.ApplyCustomCVars()
    end
    if NS.SAFE_LIGHTING_RESET then
        NS.ApplyCVarBundle(NS.SAFE_LIGHTING_RESET)
    end
    -- Bloom multipliers stay at 0 via SAFE_LIGHTING_RESET. Feature bundles already
    -- write the user's sunShafts intensity — do not force the checkbox off here.
    NS.ApplySparkleCVars()
    NS.ApplySoftTargetCVars()
    if NS.Sparkles and NS.Sparkles.Refresh then
        NS.Sparkles.Refresh()
    end
    RT.initialApplyDone = true
    return wroteMaster
end


local function ScheduleReapply()
    RT.reapplyLeft = 2
    CancelReapplyTimer()
    if not (C_Timer and C_Timer.NewTimer) then
        return
    end
    local function Fire()
        RT.reapplyTimer = nil
        local wroteMaster = NS.ApplyAll(true)
        if wroteMaster and RT.reapplyLeft > 0 then
            RT.reapplyLeft = RT.reapplyLeft - 1
            RT.reapplyTimer = C_Timer.NewTimer(0.35, Fire)
        else
            RT.reapplyLeft = 0
        end
    end
    RT.reapplyTimer = C_Timer.NewTimer(0.4, Fire)
end

-- Combat-deferred CVar apply / restore via XiusCore CombatGate (no local REGEN listener).
function NS.QueueApply()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    NS.DeferCombat("xmg-apply", function()
        if not NS.db or not NS.db.enabled then
            return
        end
        if NS.ApplyAll(true) then
            ScheduleReapply()
        end
    end)
end

function NS.QueueRestore()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    NS.DeferCombat("xmg-restore", function()
        if NS.db and NS.db.enabled then
            return
        end
        NS.RestoreEngineBackup()
        NS.ApplyTint()
        NS.ApplySoftTargetCVars()
    end)
end

-- Keep live horizonStart below live farclip (no Brightness / Contrast / gamma writes).
function NS.EnsureFogRatio()
    if not NS.db or not NS.db.enabled or NS.InCombat() then
        return false
    end
    if not NS.SafeHorizonStart then
        return false
    end
    local function LiveNumber(name)
        local val, status = CVarGet(name)
        if status ~= "ok" then
            return nil
        end
        local n = tonumber(val)
        if n and not NS.IsSecret(n) then
            return n
        end
        return nil
    end
    local wrote = false
    local farclip = LiveNumber("farclip")
    local horizonStart = LiveNumber("horizonStart")
    if farclip and horizonStart then
        local safe = NS.SafeHorizonStart(farclip, horizonStart)
        if safe and not ValuesMatch(safe, horizonStart) then
            if CVarSet("horizonStart", safe) then
                wrote = true
            end
        end
    end
    local raidFar = LiveNumber("RAIDfarclip") or farclip
    local raidStart = LiveNumber("RAIDhorizonStart") or horizonStart
    if raidFar and raidStart then
        local safeRaid = NS.SafeHorizonStart(raidFar, raidStart)
        if safeRaid and not ValuesMatch(safeRaid, raidStart) then
            if CVarSet("RAIDhorizonStart", safeRaid) then
                wrote = true
            end
        end
    end
    -- Pin bloom off; never touch Brightness / Contrast / Gamma.
    if NS.SAFE_LIGHTING_RESET and NS.SAFE_LIGHTING_RESET.ffxGlow ~= nil then
        local glow = LiveNumber("ffxGlow")
        local want = NS.SAFE_LIGHTING_RESET.ffxGlow
        if glow == nil or not ValuesMatch(glow, want) then
            if CVarSet("ffxGlow", want) then
                wrote = true
            end
        end
    end
    return wrote
end

-- Lightweight fog/view re-sync after zone borders — SetCVar nudge, never RestartGx.
function NS.ResyncFogDistances(forceNudge)
    if not NS.db or not NS.db.enabled then
        return false
    end
    if NS.InCombat() then
        NS.DeferCombat("xmg-fog", function()
            NS.ResyncFogDistances(true)
        end)
        return false
    end
    if not NS.GetActiveFogTargets then
        return NS.EnsureFogRatio()
    end
    local targets = NS.GetActiveFogTargets()
    local wrote = false
    local names = (NS.Fog and NS.Fog.NAMES) or {
        "farclip", "RAIDfarclip", "horizonClip", "RAIDhorizonClip", "horizonStart", "RAIDhorizonStart",
    }
    for i = 1, #names do
        local name = names[i]
        local target = targets[name]
        if target ~= nil then
            local live, status = CVarGet(name)
            local drifted = status ~= "ok" or not ValuesMatch(live, target)
            if drifted then
                if NS.SetCVarIfChanged(name, target) then
                    wrote = true
                end
            elseif forceNudge and (name == "farclip" or name == "RAIDfarclip") then
                -- Re-assert farclip so the client refreshes horizon fog blending without gxRestart.
                if CVarSet(name, target) then
                    wrote = true
                end
            end
        end
    end
    if NS.EnsureFogRatio() then
        wrote = true
    end
    return wrote
end

function NS.ScheduleFogResync()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    if not NS.db or not NS.db.enabled then
        return
    end
    RT.fogSyncGen = (RT.fogSyncGen or 0) + 1
    local gen = RT.fogSyncGen
    local delay = (NS.Fog and NS.Fog.ZONE_DEBOUNCE) or 0.25
    if RT.fogTimer then
        RT.fogTimer:Cancel()
        RT.fogTimer = nil
    end
    if not (C_Timer and C_Timer.After) then
        NS.ResyncFogDistances(true)
        return
    end
    RT.fogTimer = C_Timer.After(delay, function()
        RT.fogTimer = nil
        if gen ~= RT.fogSyncGen then
            return
        end
        NS.ResyncFogDistances(true)
    end)
end

-- Forever continues loading server/default CVars up to ~4 seconds after login.
-- Schedule a final settle pass at 4.35s so the client does not undo raw CVars.
local function ScheduleLoginSettle()
    CancelSettleTimer()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    if not (C_Timer and C_Timer.NewTimer) then
        return
    end
    RT.settleTimer = C_Timer.NewTimer(RT.loginSettleSeconds, function()
        RT.settleTimer = nil
        if NS.db and NS.db.enabled then
            if NS.ApplyAll(true) then
                ScheduleReapply()
            end
            if NS.Options and NS.Options.Refresh then
                NS.Options.Refresh()
            end
        end
    end)
end

function NS.ApplySettings(a, b)
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    local silent = a
    if a == NS then
        silent = b
        if NS.InitDB then
            NS.InitDB()
        end
    end
    NS.SyncSavedVariables()
    if NS.ApplyAll(true) then
        ScheduleReapply()
    end
    if NS.Options and NS.Options.Refresh then
        NS.Options.Refresh()
    end
    if not silent then
        NS.Print(NS.PresetChatName() .. " Graphics Applied")
    end
end

function NS.SnapshotPresetToCustom()
    local db = NS.db
    if not db or db.profile == "custom" then
        return
    end
    local fallback = "ultimate"
    if db.baseProfile == "balance" or db.profile == "balance" then
        fallback = "balance"
    elseif db.baseProfile == "low" or db.profile == "low" then
        fallback = "low"
    end
    local list = NS.FEATURES
    for i = 1, #list do
        local k = list[i].key
        local cur = NS.GetFeatureIntensity(k)
        db[k] = cur ~= "off"
        db.intensity[k] = (cur == "off") and fallback or cur
    end
    db.profile = "custom"
end

function NS.ApplySingleFeature(key)
    local feature = NS.FEATURE_BY_KEY[key]
    if not feature then
        return
    end
    if NS.db and type(NS.db.customCVars) == "table" then
        local bundles = { feature.ultimate, feature.balance, feature.low, feature.off }
        for b = 1, #bundles do
            local bundle = bundles[b]
            if type(bundle) == "table" then
                for name in pairs(bundle) do
                    NS.db.customCVars[name] = nil
                end
            end
        end
    end
    if not RT.initialApplyDone then
        NS.ApplySettings(true)
        return
    end
    if NS.db and NS.db.enabled then
        if NS.InCombat() then
            NS.QueueApply()
            return
        end
        if NS.ApplyFeature(feature) then
            if NS.SAFE_LIGHTING_RESET then
                NS.ApplyCVarBundle(NS.SAFE_LIGHTING_RESET)
            end
            if C_Timer and C_Timer.After then
                -- Re-assert raw CVars after the engine's slider callback settles.
                C_Timer.After(0.2, function()
                    if NS.db and NS.db.enabled and not NS.InCombat() then
                        NS.ApplyFeature(feature)
                        if NS.SAFE_LIGHTING_RESET then
                            NS.ApplyCVarBundle(NS.SAFE_LIGHTING_RESET)
                        end
                    elseif NS.db and NS.db.enabled then
                        NS.QueueApply()
                    end
                end)
            end
        end
    end
    if NS.Options and NS.Options.Refresh then
        NS.Options.Refresh()
    end
end

function NS.SetProfile(profile, silent)
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    if not (NS.VALID_BASE_PROFILES and NS.VALID_BASE_PROFILES[profile]) then
        profile = "ultimate"
    end
    NS.db.profile = profile
    NS.db.baseProfile = profile
    NS.db.enabled = true
    NS.db.customCVars = {}
    NS.SyncSavedVariables()
    if profile == "defaults" or profile == "potato" then
        NS.db.tint = 0
    end
    -- Soft-target icon toggles are independent of presets and are never cleared here.
    local list = NS.FEATURES
    for i = 1, #list do
        local key = list[i].key
        if NS.ALWAYS_MAX_FEATURES and NS.ALWAYS_MAX_FEATURES[key] then
            NS.db[key] = true
            NS.db.intensity[key] = "ultimate"
        elseif profile == "potato" then
            NS.db[key] = false
            NS.db.intensity[key] = "off"
        elseif profile == "defaults" then
            NS.db[key] = key == "projectedTextures"
            NS.db.intensity[key] = "ultimate"
        elseif profile == "low" then
            if key == "projectedTextures" then
                NS.db[key] = true
                NS.db.intensity[key] = "ultimate"
            elseif NS.LOW_OFF_FEATURES and NS.LOW_OFF_FEATURES[key] then
                NS.db[key] = false
                NS.db.intensity[key] = "off"
            else
                NS.db[key] = true
                NS.db.intensity[key] = "low"
            end
        elseif profile == "balance" then
            if key == "volumeFog" or key == "sunShafts" or key == "maxStreaming" then
                NS.db[key] = false
                NS.db.intensity[key] = "off"
            else
                NS.db[key] = true
                NS.db.intensity[key] = "balance"
            end
        else
            -- Ultimate: every graphics feature at its Forever ceiling.
            NS.db[key] = true
            NS.db.intensity[key] = "ultimate"
        end
    end
    if NS.ApplyAll(true) then
        ScheduleReapply()
    end
    if NS.Options and NS.Options.Refresh then
        NS.Options.Refresh()
    end
    if not silent then
        NS.Print(NS.PresetChatName(profile) .. " Graphics Applied")
    end
end

function NS.RestartGraphics()
    if NS.InCombat and NS.InCombat() then
        NS.Print("Leave combat before restarting the graphics engine.")
        return
    end
    if ConsoleExec then
        pcall(ConsoleExec, "gxRestart")
        NS.Print("Graphics engine restarted.")
    end
end

function NS.ToggleEnabled()
    NS.db.enabled = not NS.db.enabled
    NS.SyncProtectWatch()
    NS.SyncOutlineSuppressor()
    NS.SyncSavedVariables()
    if NS.db.enabled then
        if NS.ApplyAll(true) then
            ScheduleReapply()
        end
        NS.Print("On.")
    else
        -- Cancel a deferred apply by replacing it with a no-op; restore still runs.
        NS.DeferCombat("xmg-apply", function() end)
        CancelReapplyTimer()
        CancelSettleTimer()
        NS.RestoreEngineBackup()
        NS.ApplyTint()
        NS.ApplySoftTargetCVars()
        if NS.Sparkles and NS.Sparkles.Refresh then
            NS.Sparkles.Refresh()
        end
        NS.Print("Off. Restored the graphics backup snapshot.")
    end
    if NS.Options and NS.Options.Refresh then
        NS.Options.Refresh()
    end
end

function NS.ToggleFeature(key, enabled)
    local feature = NS.FEATURE_BY_KEY[key]
    if feature == nil
        and key ~= "questItemSparkles"
        and key ~= "herbSparkles"
        and key ~= "oreSparkles"
        and key ~= "questObjectSparkles"
        and key ~= "showSoftTargetObjectIcons"
        and key ~= "showSoftTargetInteractIcons"
        and key ~= "protect"
        and key ~= "enabled"
        and key ~= "chatMessages" then
        return
    end
    local checked = enabled and true or false
    if feature then
        NS.SnapshotPresetToCustom()
        NS.db[key] = checked
        if checked and (not NS.db.intensity[key] or NS.db.intensity[key] == "off") then
            if NS.db.baseProfile == "balance" then
                NS.db.intensity[key] = "balance"
            elseif NS.db.baseProfile == "low" then
                NS.db.intensity[key] = "low"
            else
                NS.db.intensity[key] = "ultimate"
            end
        elseif not checked then
            NS.db.intensity[key] = "off"
        end
        NS.ApplySingleFeature(key)
        return
    end
    NS.db[key] = checked
    if key == "protect" or key == "enabled" then
        NS.SyncProtectWatch()
        NS.SyncOutlineSuppressor()
        if key == "enabled" then
            if checked then
                NS.ApplySettings(true)
            else
                NS.DeferCombat("xmg-apply", function() end)
                CancelReapplyTimer()
                CancelSettleTimer()
                NS.RestoreEngineBackup()
                NS.ApplyTint()
                NS.ApplySoftTargetCVars()
                if NS.Sparkles and NS.Sparkles.Refresh then
                    NS.Sparkles.Refresh()
                end
            end
            NS.SyncSavedVariables()
        end
        NS.RefreshOptions()
        return
    end
    if key == "chatMessages" then
        NS.RefreshOptions()
        return
    end
    if key == "questItemSparkles" or key == "herbSparkles" or key == "oreSparkles"
        or key == "questObjectSparkles" or key == "showSoftTargetObjectIcons"
        or key == "showSoftTargetInteractIcons" then
        if key == "questItemSparkles" then
            NS.ApplySparkleCVars()
            NS.Print(checked
                and "Quest sparkles on. Fully exit the game and start it again. A UI reload will not show them."
                or "Quest sparkles off. Fully exit the game and start it again. A UI reload will not remove them.")
        end
        NS.ApplyGathering()
        NS.RefreshOptions()
        if NS.RELOAD_OPTIONS and NS.RELOAD_OPTIONS[key] then
            NS.SyncReloadFlag()
            NS.PromptReload()
        end
        return
    end
end

function NS.CaptureReloadBaseline()
    NS.reloadBaseline = NS.reloadBaseline or {}
    if not NS.db or not NS.RELOAD_OPTIONS then
        return
    end
    for key in pairs(NS.RELOAD_OPTIONS) do
        NS.reloadBaseline[key] = NS.db[key] and true or false
    end
    RT.reloadPending = false
end

function NS.SyncReloadFlag()
    local baseline = NS.reloadBaseline
    if not baseline or not NS.db or not NS.RELOAD_OPTIONS then
        RT.reloadPending = false
        return
    end
    local pending = false
    for key in pairs(NS.RELOAD_OPTIONS) do
        if (NS.db[key] and true or false) ~= baseline[key] then
            pending = true
            break
        end
    end
    RT.reloadPending = pending
end


local function ReloadSignature()
    if not NS.db or not NS.RELOAD_OPTIONS then
        return ""
    end
    local count = 0
    for key in pairs(NS.RELOAD_OPTIONS) do
        count = count + 1
        RT.reloadParts[count] = key .. "=" .. (NS.db[key] and "1" or "0")
    end
    for i = count + 1, #RT.reloadParts do
        RT.reloadParts[i] = nil
    end
    table.sort(RT.reloadParts)
    return table.concat(RT.reloadParts, "|")
end

function NS.PromptReload()
    NS.SyncReloadFlag()
    if not RT.reloadPending then
        RT.reloadAsked = nil
        return
    end
    local signature = ReloadSignature()
    if signature == RT.reloadAsked then
        return
    end
    local dialogInfo = StaticPopupDialogs and StaticPopupDialogs["XIUSMAXGRAPHICS_RELOAD"]
    if not dialogInfo or not StaticPopup_Show then
        return
    end
    local count = 0
    local baseline = NS.reloadBaseline or {}
    for key, label in pairs(NS.RELOAD_OPTIONS) do
        local now = NS.db[key] and true or false
        if now ~= baseline[key] then
            count = count + 1
            RT.reloadLines[count] = label .. " (" .. (now and "on" or "off") .. ")"
        end
    end
    for i = count + 1, #RT.reloadLines do
        RT.reloadLines[i] = nil
    end
    table.sort(RT.reloadLines)
    local body = "A UI reload is required before this change finishes."
    if count > 0 then
        body = body .. "\n\n" .. table.concat(RT.reloadLines, "\n")
    end
    body = body .. "\n\nReload now?"
    dialogInfo.text = body
    RT.reloadAsked = signature
    if StaticPopup_Visible and StaticPopup_Visible("XIUSMAXGRAPHICS_RELOAD") then
        if StaticPopup_FindVisible then
            local dialog = StaticPopup_FindVisible("XIUSMAXGRAPHICS_RELOAD")
            if dialog then
                local textRegion = (dialog.GetTextFontString and dialog:GetTextFontString()) or dialog.text or dialog.Text
                if textRegion and textRegion.SetText then
                    textRegion:SetText(body)
                end
            end
        end
        return
    end
    StaticPopup_Show("XIUSMAXGRAPHICS_RELOAD")
end

function NS.RefreshOptions()
    if NS.Options and NS.Options.Refresh then
        NS.Options.Refresh()
    end
end

SLASH_XIUSMAXGRAPHICS1 = "/xgfx"
-- Legacy aliases stay bound silently so old macros keep working.
SLASH_XIUSMAXGRAPHICS2 = "/xmg"
SLASH_XIUSMAXGRAPHICS3 = "/xiusmax"
SlashCmdList.XIUSMAXGRAPHICS = function(msg)
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        return
    end
    if not NS.db then
        NS.InitDB()
    end
    if not NS.db then
        return
    end
    msg = string.lower(strtrim(msg or ""))
    if msg == "on" or msg == "enable" then
        NS.db.enabled = true
        NS.SyncProtectWatch()
        NS.SyncSavedVariables()
        if NS.ApplyAll(true) then
            ScheduleReapply()
        end
        NS.Print("On.")
        NS.RefreshOptions()
    elseif msg == "off" or msg == "disable" then
        NS.db.enabled = false
        NS.DeferCombat("xmg-apply", function() end)
        CancelReapplyTimer()
        CancelSettleTimer()
        NS.RestoreEngineBackup()
        NS.ApplyTint()
        NS.ApplySoftTargetCVars()
        NS.SyncProtectWatch()
        NS.SyncOutlineSuppressor()
        NS.SyncSavedVariables()
        if NS.Sparkles and NS.Sparkles.Refresh then
            NS.Sparkles.Refresh()
        end
        NS.Print("Off. Restored the graphics backup snapshot.")
        NS.RefreshOptions()
    elseif msg == "ultimate" or msg == "ultra" or msg == "max" then
        NS.SetProfile("ultimate")
    elseif msg == "balance" or msg == "balanced" then
        NS.SetProfile("balance")
    elseif msg == "defaults" or msg == "default" or msg == "reset" then
        NS.SetProfile("defaults")
    elseif msg == "restore" then
        NS.RestoreEngineBackup()
        NS.Print("Restored the pre-addon graphics backup snapshot.")
    elseif msg == "low" then
        NS.SetProfile("low")
    elseif msg == "potato" or msg == "min" then
        NS.SetProfile("potato")
    elseif msg == "restart" or msg == "gxrestart" then
        NS.RestartGraphics()
    elseif string.sub(msg, 1, 4) == "tint" then
        local arg = strtrim(string.sub(msg, 5))
        if arg == "" or arg == "off" or arg == "none" or arg == "default" or arg == "reset" or arg == "0" then
            NS.ResetTint()
        else
            local found = tonumber(arg)
            if not found and NS.TINTS then
                for i = 1, #NS.TINTS do
                    if string.lower(NS.TINTS[i].name) == arg then
                        found = i
                        break
                    end
                end
            end
            if found then
                NS.SetTint(found)
            else
                NS.Print("Tint options: off, sepia, warm, cold, night, emerald, dusk.")
            end
        end
    elseif msg == "protect" then
        NS.db.protect = not NS.db.protect
        NS.SyncProtectWatch()
        NS.Print("Protect icons: " .. (NS.db.protect and "ON" or "OFF"))
        NS.RefreshOptions()
    elseif msg == "sparkles" or msg == "loot" then
        NS.ToggleFeature("questItemSparkles", not NS.db.questItemSparkles)
    elseif msg == "general" then
        NS.OpenGraphicsOptions("general")
    elseif msg == "world" or msg == "terrain" then
        NS.OpenGraphicsOptions("world")
    elseif msg == "lighting" or msg == "effects" or msg == "shadows" then
        NS.OpenGraphicsOptions("lighting")
    elseif msg == "camera" then
        NS.OpenGraphicsOptions("camera")
    else
        local Lib = _G.XiusCoreSettingsLib
        if Lib and type(Lib.Toggle) == "function" then
            Lib:Toggle("Graphics")
        elseif NS.ToggleOptions then
            NS.ToggleOptions()
        end
    end
end

StaticPopupDialogs["XIUSMAXGRAPHICS_RELOAD"] = {
    text = "One or more Xius Max Graphics options need a UI reload to finish applying.\n\nReload now?",
    button1 = "Reload",
    button2 = "Later",
    OnAccept = function()
        ReloadUI()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function OnCoreZoneUpdated()
    if NS.db and NS.db.enabled then
        NS.ScheduleFogResync()
    end
end

NS.UI.events = NS.UI.events or CreateFrame("Frame")
local events = NS.UI.events
SafeRegister(events, "ADDON_LOADED")
SafeRegister(events, "PLAYER_LOGIN")
SafeRegister(events, "VARIABLES_LOADED")
SafeRegister(events, "PLAYER_ENTERING_WORLD")
local core = _G.XiusCore
if type(core) == "table" and type(core.RegisterCallback) == "function" then
    core:RegisterCallback("XIUS_ZONE_UPDATED", NS, OnCoreZoneUpdated)
else
    SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
end
-- PLAYER_REGEN_ENABLED is owned by XiusCore CombatGate; use NS.QueueApply / QueueRestore.

function NS.SyncProtectWatch()
    if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
        SafeUnregister(events, "CVAR_UPDATE")
        return
    end
    local db = NS.db
    if db and db.enabled and (db.protect or not db.questItemSparkles) then
        SafeRegister(events, "CVAR_UPDATE")
    else
        SafeUnregister(events, "CVAR_UPDATE")
    end
end

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if not NS.IsSecret(arg1) and arg1 == ADDON then
            NS.InitDB()
            SafeUnregister(events, "ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        if not NS.db then
            NS.InitDB()
        end
        -- Warm SecretValue / CombatGate once at login.
        NS.Secrets()
        NS.CombatGate()
        if NS.SanitizeAllFogPresets then
            NS.SanitizeAllFogPresets()
        end
        -- Old standalone XiusMaxGraphics loads after Core. Leave CVars, slash,
        -- and the settings page with that addon until the user uninstalls it.
        if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
            NS.SyncProtectWatch()
            NS.Print("Standalone Max Graphics is still enabled. Core will stay idle until that addon is removed.")
            SafeUnregister(events, "PLAYER_LOGIN")
            return
        end
        NS.SyncProtectWatch()
        if NS.Options and NS.Options.RegisterSettings then
            NS.Options.RegisterSettings()
        end
        NS.CaptureReloadBaseline()
        ScheduleLoginSettle()
        NS.Print("Loaded v" .. NS.VERSION .. ". Type |cffffd100/xgfx|r for options.")
        SafeUnregister(events, "PLAYER_LOGIN")
    elseif event == "VARIABLES_LOADED" then
        if NS.StandaloneGraphicsEnabled and NS.StandaloneGraphicsEnabled() then
            SafeUnregister(events, "VARIABLES_LOADED")
            return
        end
        if NS.db and NS.db.enabled then
            if NS.ApplyAll(true) then
                ScheduleReapply()
            end
        end
        SafeUnregister(events, "VARIABLES_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin = not NS.IsSecret(arg1) and arg1
        local isReloadingUi = not NS.IsSecret(arg2) and arg2
        if (isInitialLogin or isReloadingUi) and NS.db then
            if NS.ApplyAll(true) then
                ScheduleReapply()
            end
            ScheduleLoginSettle()
        elseif NS.db and NS.db.enabled then
            -- Instance/world swaps also drift fog; lightweight re-sync (no gxRestart).
            NS.ScheduleFogResync()
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        OnCoreZoneUpdated()
    elseif event == "CVAR_UPDATE" then
        local db = NS.db
        -- applyingProtect is the re-entrancy guard (SetCVar from protect must not re-enter).
        if not db or not db.enabled or RT.applyingProtect then
            return
        end
        if NS.StandaloneGraphicsLoaded and NS.StandaloneGraphicsLoaded() then
            return
        end
        if NS.IsSecret(arg1) or type(arg1) ~= "string" then
            return
        end
        local lower = string.lower(arg1)
        local isOutline = NS.OUTLINE_WATCH[arg1] or NS.OUTLINE_WATCH[lower]
        if db.protect and (NS.PROTECT_WATCH[arg1] or NS.PROTECT_WATCH[lower]) then
            if NS.InCombat() then
                NS.QueueApply()
                return
            end
            RT.applyingProtect = true
            NS.ApplySparkleCVars()
            NS.ApplySoftTargetIcons()
            RT.applyingProtect = false
        elseif not db.questItemSparkles and isOutline then
            if NS.InCombat() then
                NS.QueueApply()
                return
            end
            RT.applyingProtect = true
            NS.SyncOutlineSuppressor()
            RT.applyingProtect = false
        end
    end
end)
