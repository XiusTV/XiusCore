--[[
    Xius Core — Forever Game Settings (Hidden CVars) & SoundFileID Muter
    1. Hidden Forever CVars: saves each CVar's original value via C_CVar.GetCVarInfo
       before applying and restores the exact original value when disabled or reset.
    2. SoundFileID Muter: mutes common noisy Forever/Classic sound groups (fizzle,
       mounts, trains, chimes/vaults) plus user-specified custom SoundFileIDs via
       MuteSoundFile / UnmuteSoundFile.
]]

local _, ns = ...
local XiusUI = _G.XiusCore or _G.XiusUI
if type(XiusUI) ~= "table" then
    return
end

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local gmatch = string.gmatch

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local C_CVar = C_CVar
local MuteSoundFile = MuteSoundFile
local UnmuteSoundFile = UnmuteSoundFile

local FT = {}
XiusUI.ForeverTweaks = FT
ns.ForeverTweaks = FT

---------------------------------------------------------------------------
-- Hidden Forever CVars with Original Backup & Restore
---------------------------------------------------------------------------

FT.CVAR_DEFS = {
    {
        key = "maxCameraZoom",
        cvar = "cameraDistanceMaxZoomFactor",
        label = "Max camera zoom distance (3.34x)",
        tip = "Raises cameraDistanceMaxZoomFactor to 3.34 on Forever. Unchecking restores your original value.",
        onValue = "3.34",
    },
    {
        key = "maxNameplateDist",
        cvar = "nameplateMaxDistance",
        label = "Max nameplate distance (45 yd)",
        tip = "Sets nameplateMaxDistance to Forever's 45-yard cap. Unchecking restores your original value.",
        onValue = "45",
    },
    {
        key = "tightSpellQueue",
        cvar = "SpellQueueWindow",
        label = "Responsive SpellQueueWindow (150ms)",
        tip = "Sets SpellQueueWindow to 150ms for snappier ability queueing. Unchecking restores your original value.",
        onValue = "150",
    },
    {
        key = "showThreatNumeric",
        cvar = "threatShowNumeric",
        label = "Show numeric threat percentage",
        tip = "Enables Blizzard's threatShowNumeric CVar. Unchecking restores your original value.",
        onValue = "1",
    },
    {
        key = "showAllTargetDebuffs",
        cvar = "noBuffDebuffFilterOnTarget",
        label = "Show all target buffs and debuffs",
        tip = "Sets noBuffDebuffFilterOnTarget=1 so all raid debuffs appear on target frames. Unchecking restores your original value.",
        onValue = "1",
    },
    {
        key = "alwaysCompareItems",
        cvar = "alwaysCompareItems",
        label = "Always compare equipped items on hover",
        tip = "Sets alwaysCompareItems=1 without holding Shift. Unchecking restores your original value.",
        onValue = "1",
    },
    {
        key = "noMapFade",
        cvar = "mapFade",
        label = "Disable World Map fade while moving",
        tip = "Sets mapFade=0 so the World Map stays opaque while running. Unchecking restores your original value.",
        onValue = "0",
    },
}

local CVAR_BY_KEY = {}
for i = 1, #FT.CVAR_DEFS do
    CVAR_BY_KEY[FT.CVAR_DEFS[i].key] = FT.CVAR_DEFS[i]
end

---------------------------------------------------------------------------
-- SoundFileID Muter Presets & Custom IDs
---------------------------------------------------------------------------

FT.SOUND_GROUPS = {
    {
        key = "muteFizzle",
        label = "Mute spell fizzle sounds",
        tip = "Mutes the repetitive spell fizzle / out-of-range cast failure sounds.",
        ids = { 569772, 569773, 569774, 569775, 569776 },
    },
    {
        key = "muteMounts",
        label = "Mute noisy mount sounds (horses / mechanostriders)",
        tip = "Mutes repetitive mount summon, horse whinny, and mechanostrider loop sounds.",
        ids = { 556718, 556719, 556720, 556721, 556722, 556723, 557128, 557129, 557130, 557131 },
    },
    {
        key = "muteTrains",
        label = "Mute Toy Train & Piccolo sounds",
        tip = "Mutes Toy Train Set chug/whistle and Piccolo of the Flaming Fire.",
        ids = { 539219, 539220, 539221, 569473 },
    },
    {
        key = "muteChimes",
        label = "Mute auction/mailbox/guild vault hum",
        tip = "Mutes ambient guild bank vault hum and repetitive UI chimes.",
        ids = { 567482, 567483, 567456 },
    },
}

local activeMutedIDs = {}

---------------------------------------------------------------------------
-- SavedVariables Helpers
---------------------------------------------------------------------------

function FT.GetDB()
    local root = _G.XiusUIDB
    if type(root) ~= "table" then
        root = {}
        _G.XiusUIDB = root
    end
    if type(root.foreverTweaks) ~= "table" then
        root.foreverTweaks = {}
    end
    local db = root.foreverTweaks
    if type(db.cvars) ~= "table" then db.cvars = {} end
    if type(db.cvarBackups) ~= "table" then db.cvarBackups = {} end
    if type(db.sounds) ~= "table" then db.sounds = {} end
    if type(db.customSoundIDs) ~= "string" then db.customSoundIDs = "" end
    return db
end

---------------------------------------------------------------------------
-- CVar Application & Restore
---------------------------------------------------------------------------

local function ReadCVar(name)
    if C_CVar and C_CVar.GetCVarInfo then
        local ok, val, defVal = pcall(C_CVar.GetCVarInfo, name)
        if ok then
            return val, defVal
        end
    end
    if _G.GetCVar then
        local ok, val = pcall(_G.GetCVar, name)
        if ok then
            return val, nil
        end
    end
    return nil, nil
end

local function WriteCVar(name, value)
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    if C_CVar and C_CVar.SetCVar then
        return pcall(C_CVar.SetCVar, name, tostring(value))
    end
    if _G.SetCVar then
        return pcall(_G.SetCVar, name, tostring(value))
    end
    return false
end

function FT.GetCVarToggle(key)
    return FT.GetDB().cvars[key] and true or false
end

function FT.SetCVarToggle(key, enabled)
    local def = CVAR_BY_KEY[key]
    if not def then
        return
    end
    local db = FT.GetDB()
    enabled = enabled and true or false
    db.cvars[key] = enabled

    if enabled then
        if db.cvarBackups[def.cvar] == nil then
            local cur, defaultVal = ReadCVar(def.cvar)
            db.cvarBackups[def.cvar] = (cur ~= nil) and tostring(cur) or (defaultVal ~= nil and tostring(defaultVal) or "")
        end
        WriteCVar(def.cvar, def.onValue)
    else
        local orig = db.cvarBackups[def.cvar]
        if orig ~= nil and orig ~= "" then
            WriteCVar(def.cvar, orig)
        end
        db.cvarBackups[def.cvar] = nil
    end
end

function FT.ApplyAllCVars()
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local db = FT.GetDB()
    for i = 1, #FT.CVAR_DEFS do
        local def = FT.CVAR_DEFS[i]
        if db.cvars[def.key] then
            if db.cvarBackups[def.cvar] == nil then
                local cur, defaultVal = ReadCVar(def.cvar)
                db.cvarBackups[def.cvar] = (cur ~= nil) and tostring(cur) or (defaultVal ~= nil and tostring(defaultVal) or "")
            end
            WriteCVar(def.cvar, def.onValue)
        end
    end
end

function FT.RestoreAllCVars()
    local db = FT.GetDB()
    for i = 1, #FT.CVAR_DEFS do
        local def = FT.CVAR_DEFS[i]
        db.cvars[def.key] = false
        local orig = db.cvarBackups[def.cvar]
        if orig ~= nil and orig ~= "" then
            WriteCVar(def.cvar, orig)
        end
        db.cvarBackups[def.cvar] = nil
    end
end

---------------------------------------------------------------------------
-- SoundFileID Muter Application
---------------------------------------------------------------------------

function FT.GetSoundToggle(key)
    return FT.GetDB().sounds[key] and true or false
end

function FT.SetSoundToggle(key, enabled)
    FT.GetDB().sounds[key] = enabled and true or false
    FT.ApplyMutedSounds()
end

function FT.GetCustomSoundIDs()
    return FT.GetDB().customSoundIDs or ""
end

function FT.SetCustomSoundIDs(str)
    FT.GetDB().customSoundIDs = type(str) == "string" and str or ""
    FT.ApplyMutedSounds()
end

function FT.ApplyMutedSounds()
    if type(MuteSoundFile) ~= "function" or type(UnmuteSoundFile) ~= "function" then
        return
    end
    local db = FT.GetDB()
    local wanted = {}
    for i = 1, #FT.SOUND_GROUPS do
        local grp = FT.SOUND_GROUPS[i]
        if db.sounds[grp.key] then
            for j = 1, #grp.ids do
                wanted[grp.ids[j]] = true
            end
        end
    end
    local custom = db.customSoundIDs or ""
    for idStr in gmatch(custom, "%d+") do
        local id = tonumber(idStr)
        if id and id > 0 then
            wanted[id] = true
        end
    end

    for id in pairs(activeMutedIDs) do
        if not wanted[id] then
            pcall(UnmuteSoundFile, id)
            activeMutedIDs[id] = nil
        end
    end
    for id in pairs(wanted) do
        if not activeMutedIDs[id] then
            pcall(MuteSoundFile, id)
            activeMutedIDs[id] = true
        end
    end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------

local evt = CreateFrame("Frame")
evt:RegisterEvent("PLAYER_LOGIN")
evt:SetScript("OnEvent", function()
    FT.ApplyAllCVars()
    FT.ApplyMutedSounds()
end)
