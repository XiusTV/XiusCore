local addonName, ns = ...

--[[
    Profile management, options window delegation, and /xius slash commands.
]]

local pairs = pairs
local type = type
local tostring = tostring
local pcall = pcall
local lower = string.lower
local gsub = string.gsub
local sort = table.sort
local remove = table.remove
local insert = table.insert

local UI = {}
XiusUI.options = UI

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

function UI:Refresh()
    local lib = SettingsLib()
    if lib and lib.frame and lib.frame:IsShown() and lib.RefreshPage then
        lib:RefreshPage()
    end
end

function UI:ApplyLibraryPolicy()
    -- Settings window stays in DIALOG, on top, above floating addon bars.
    local lib = SettingsLib()
    if lib and lib.EnforceStrata then
        lib:EnforceStrata()
    end
end

local PROFILE_KEYS = { "general", "mover", "quest", "qol", "druidMana", "threat", "xprep", "graphics", "marks", "itsdead", "tooltip", "onebank", "lfg", "debug", "gearset", "maps" }
local CORE_PROFILE_KEYS = { general = true, mover = true, qol = true, druidMana = true, debug = true }

local function CopyValue(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for key, inner in pairs(value) do
        if type(key) == "string" or type(key) == "number" then
            copy[key] = CopyValue(inner, seen)
        end
    end
    return copy
end

local function LiveSettings(key)
    if CORE_PROFILE_KEYS[key] and type(XiusCoreDB) == "table" and type(XiusCoreDB[key]) == "table" then
        return XiusCoreDB[key]
    end
    if key == "threat" and type(_G.XiusThreatMeterDB) == "table" then
        return _G.XiusThreatMeterDB
    end
    if type(XiusUIDB) == "table" then
        return XiusUIDB[key]
    end
end

local function ProfileSnapshot()
    local shot = { coreSettings = true }
    for i = 1, #PROFILE_KEYS do
        local key = PROFILE_KEYS[i]
        local src = LiveSettings(key)
        if type(src) == "table" then
            shot[key] = CopyValue(src)
        end
    end
    return shot
end

local function WriteTable(owner, key, src)
    if type(owner) ~= "table" or type(src) ~= "table" then
        return
    end
    if type(owner[key]) ~= "table" then
        owner[key] = {}
    end
    local dest = owner[key]
    for name in pairs(dest) do
        dest[name] = nil
    end
    for name, value in pairs(src) do
        dest[name] = CopyValue(value)
    end
end

local function RemergeQoLDefaults()
    local state = ns and ns.QoLState
    if type(state) == "table" then
        state.qolReady = false
    end
    local helpers = ns and ns.QoLHelpers
    if helpers and type(helpers.DB) == "function" then
        pcall(helpers.DB)
    end
end

local function ApplySnapshot(shot)
    if type(shot) ~= "table" or type(XiusUIDB) ~= "table" then
        return
    end
    for i = 1, #PROFILE_KEYS do
        local key = PROFILE_KEYS[i]
        local src = shot[key]
        if type(src) == "table" then
            WriteTable(XiusUIDB, key, src)
            if shot.coreSettings and CORE_PROFILE_KEYS[key] then
                if type(XiusCoreDB) ~= "table" then
                    XiusCoreDB = {}
                end
                WriteTable(XiusCoreDB, key, src)
            end
            if key == "threat" then
                WriteTable(_G, "XiusThreatMeterDB", src)
            end
        end
    end
    RemergeQoLDefaults()
end

function XiusUI:ApplyProfileModules()
    local general = (XiusCoreDB and XiusCoreDB.general) or (XiusUIDB and XiusUIDB.general)
    if general and general.accent and self.Media and self.Media.ApplyAccent then
        self.Media:ApplyAccent(general.accent.r, general.accent.g, general.accent.b)
    end
    if general and self.Movers then
        if self.Movers.SetGridEnabled then
            pcall(self.Movers.SetGridEnabled, self.Movers, general.moverGrid ~= false)
        end
        if self.Movers.SetSnapEnabled then
            pcall(self.Movers.SetSnapEnabled, self.Movers, general.moverSnap ~= false)
        end
    end
    if self.Mover and self.Mover.ApplyAll then
        pcall(self.Mover.ApplyAll, self.Mover)
    end
    local modules = self.modules
    if not modules then
        return
    end
    local threat = modules.Threat
    if threat and threat.ApplySettings then
        pcall(threat.ApplySettings, true)
    end
    local xp = modules.XPRep
    if xp and xp.ApplySettings then
        pcall(xp.ApplySettings, xp)
    end
    local graphics = modules.Graphics
    if graphics and graphics.ApplySettings then
        pcall(graphics.ApplySettings, graphics, true)
    end
    local marks = modules.Marks
    if marks and marks.ApplySettings then
        pcall(marks.ApplySettings, marks)
    end
    local itsDead = modules.ItsDead
    if itsDead and itsDead.ApplySettings then
        pcall(itsDead.ApplySettings, itsDead)
    elseif itsDead and itsDead.Apply then
        pcall(itsDead.Apply, itsDead)
    end
    local gearSet = modules.GearSet
    if gearSet and gearSet.ApplySettings then
        pcall(gearSet.ApplySettings, gearSet)
    elseif gearSet and gearSet.Apply then
        pcall(gearSet.Apply, gearSet)
    end
    local oneBank = modules.OneBank
    if oneBank and oneBank.ApplySettings then
        pcall(oneBank.ApplySettings, oneBank)
    elseif oneBank and oneBank.Apply then
        pcall(oneBank.Apply, oneBank)
    end
    local qol = modules.QoL
    if qol and qol.Apply then
        pcall(qol.Apply, qol)
    end
    local afk = modules.PvPAFK
    if afk and afk.Apply then
        pcall(afk.Apply, afk)
    end
    local tooltip = modules.Tooltip
    if tooltip and tooltip.ApplySettings then
        pcall(tooltip.ApplySettings, tooltip)
    elseif tooltip and tooltip.Apply then
        pcall(tooltip.Apply, tooltip)
    end
    local lfg = modules.LFG
    if lfg and lfg.Fn and lfg.Fn.ApplyLive then
        pcall(lfg.Fn.ApplyLive)
    elseif lfg and lfg.ApplySettings then
        pcall(lfg.ApplySettings, lfg)
    end
    local druidMana = modules.DruidMana
    if druidMana and druidMana.Apply then
        pcall(druidMana.Apply, druidMana)
    end
    local chatHistory = modules.ChatHistory
    if chatHistory and chatHistory.Apply then
        pcall(chatHistory.Apply, chatHistory)
    end
    local gold = modules.AccountGold
    if gold and gold.SyncEvents then
        pcall(gold.SyncEvents, gold)
    end
    local qolQuest = modules.QoL
    if qolQuest and qolQuest.ApplyQuestLog then
        pcall(qolQuest.ApplyQuestLog, qolQuest)
    end
end

function XiusUI:LegacyProfileKey()
    local name
    if UnitName then
        local ok, value = pcall(UnitName, "player")
        if ok and self.ReadableString then
            name = self:ReadableString(value)
        end
    end
    if type(name) ~= "string" or name == "" or name == "Unknown" then
        return nil
    end
    local realm = ""
    if GetRealmName then
        local ok, value = pcall(GetRealmName)
        if ok and self.ReadableString then
            realm = self:ReadableString(value) or ""
        end
    end
    local norm = string.lower(realm)
    norm = string.gsub(norm, "%s+realm%s*%d+", "")
    norm = string.gsub(norm, "%s*%-%s*%d+$", "")
    norm = string.gsub(norm, "%s*#%d+$", "")
    norm = string.gsub(norm, "[%s%-']", "")
    self._legacyCharacterKey = name .. " - " .. realm
    if norm == "" then
        return name
    end
    return name .. "-" .. norm
end

function XiusUI:CharacterKey()
    return self:GetCharacterKey(true)
end

function XiusUI:EnsureProfiles()
    if type(XiusUIDB) ~= "table" then
        XiusUIDB = {}
    end
    if type(XiusUIDB.profiles) ~= "table" then
        XiusUIDB.profiles = {}
    end
    if type(XiusUIDB.profileKeys) ~= "table" then
        XiusUIDB.profileKeys = {}
    end
    if type(XiusUIDB.profiles.Default) ~= "table" then
        XiusUIDB.profiles.Default = ProfileSnapshot()
    end
    if type(XiusUIDB.activeProfile) ~= "string" or type(XiusUIDB.profiles[XiusUIDB.activeProfile]) ~= "table" then
        XiusUIDB.activeProfile = "Default"
    end
    local key = self:CharacterKey()
    self._legacyCharacterKey = nil
    local legacy = self:LegacyProfileKey()
    if not legacy or type(XiusUIDB.profileKeys[legacy]) ~= "string" then
        legacy = self._legacyCharacterKey
    end
    if key and legacy and legacy ~= key and type(XiusUIDB.profileKeys[key]) ~= "string" and type(XiusUIDB.profileKeys[legacy]) == "string" then
        XiusUIDB.profileKeys[key] = XiusUIDB.profileKeys[legacy]
    end
    if key and type(XiusUIDB.profileKeys[key]) ~= "string" then
        if XiusUICharDB and XiusUICharDB.profileMode == "character" then
            if type(XiusUIDB.profiles[key]) ~= "table" then
                if type(XiusUICharDB.profile) == "table" and XiusUICharDB.profile.general then
                    XiusUIDB.profiles[key] = CopyValue(XiusUICharDB.profile)
                else
                    XiusUIDB.profiles[key] = ProfileSnapshot()
                end
            end
            XiusUIDB.profileKeys[key] = key
        else
            XiusUIDB.profileKeys[key] = "Default"
        end
    end
end

function XiusUI:ProfileNames()
    self:EnsureProfiles()
    local names = {}
    for name in pairs(XiusUIDB.profiles) do
        if type(name) == "string" then
            names[#names + 1] = name
        end
    end
    sort(names)
    for i = 1, #names do
        if names[i] == "Default" then
            remove(names, i)
            insert(names, 1, "Default")
            break
        end
    end
    return names
end

function XiusUI:ActiveProfileName()
    self:EnsureProfiles()
    local key = self:CharacterKey()
    local assigned = key and XiusUIDB.profileKeys[key]
    if type(assigned) == "string" and type(XiusUIDB.profiles[assigned]) == "table" then
        return assigned
    end
    return XiusUIDB.activeProfile or "Default"
end

function XiusUI:SaveActiveProfile()
    self:EnsureProfiles()
    local name = self:ActiveProfileName()
    XiusUIDB.profiles[name] = ProfileSnapshot()
    XiusUIDB.activeProfile = name
    local key = self:CharacterKey()
    if key then
        XiusUIDB.profileKeys[key] = name
    end
end

function XiusUI:SwitchProfile(name)
    self:EnsureProfiles()
    if type(name) ~= "string" or type(XiusUIDB.profiles[name]) ~= "table" then
        return
    end
    local current = self:ActiveProfileName()
    if current ~= name then
        XiusUIDB.profiles[current] = ProfileSnapshot()
        local shot = XiusUIDB.profiles[name]
        ApplySnapshot(shot)
        if type(shot) == "table" and not shot.coreSettings then
            XiusUIDB.profiles[name] = ProfileSnapshot()
        end
    end
    XiusUIDB.activeProfile = name
    local key = self:CharacterKey()
    if key then
        XiusUIDB.profileKeys[key] = name
    end
    if type(XiusUICharDB) ~= "table" then
        XiusUICharDB = {}
    end
    XiusUICharDB.profileMode = (name == "Default") and "global" or "character"
    self:ApplyProfileModules()
    local lib = SettingsLib()
    if lib then
        lib.profileMode = self:ProfileMode()
        if lib.RefreshFooter then
            lib:RefreshFooter()
        end
        if lib.frame and lib.frame:IsShown() and lib.RefreshPage then
            lib:RefreshPage()
        end
    end
    if self.RefreshMinimapButton then
        self:RefreshMinimapButton()
    end
end

function XiusUI:CreateProfile(name)
    self:EnsureProfiles()
    name = gsub(gsub(tostring(name or ""), "^%s+", ""), "%s+$", "")
    if name == "" or type(XiusUIDB.profiles[name]) == "table" then
        return false
    end
    self:SaveActiveProfile()
    XiusUIDB.profiles[name] = ProfileSnapshot()
    self:SwitchProfile(name)
    return true
end

function XiusUI:CopyProfileFrom(source)
    self:EnsureProfiles()
    local active = self:ActiveProfileName()
    if type(source) ~= "string" or source == active or type(XiusUIDB.profiles[source]) ~= "table" then
        return
    end
    ApplySnapshot(XiusUIDB.profiles[source])
    XiusUIDB.profiles[active] = ProfileSnapshot()
    self:ApplyProfileModules()
    UI:Refresh()
end

function XiusUI:DeleteProfile(name)
    self:EnsureProfiles()
    local active = self:ActiveProfileName()
    if type(name) ~= "string" or name == "Default" or name == active or type(XiusUIDB.profiles[name]) ~= "table" then
        return false
    end
    XiusUIDB.profiles[name] = nil
    for key, assigned in pairs(XiusUIDB.profileKeys) do
        if assigned == name then
            XiusUIDB.profileKeys[key] = "Default"
        end
    end
    UI:Refresh()
    return true
end

function XiusUI:ProfileMode()
    return self:ActiveProfileName() == "Default" and "global" or "character"
end

function XiusUI:SetProfileMode(mode)
    self:EnsureProfiles()
    if mode == "character" then
        local key = self:CharacterKey()
        if not key then return end
        if type(XiusUIDB.profiles[key]) ~= "table" then
            self:SaveActiveProfile()
            XiusUIDB.profiles[key] = ProfileSnapshot()
        end
        self:SwitchProfile(key)
    else
        self:SwitchProfile("Default")
    end
end

XiusUI:RegisterEvent("ADDON_LOADED", function(_, name)
    -- Live folder name is XiusCore. Keep XiusUI as a compatibility alias.
    if name == "XiusUI" or name == "XiusCore" then
        XiusUI:EnsureProfiles()
    end
end)

XiusUI:RegisterEvent("PLAYER_LOGIN", function()
    XiusUI:EnsureProfiles()
    local key = XiusUI:CharacterKey()
    local assigned = key and XiusUIDB.profileKeys[key]
    if type(assigned) == "string" and assigned ~= XiusUIDB.activeProfile and type(XiusUIDB.profiles[assigned]) == "table" then
        XiusUIDB.profiles[XiusUIDB.activeProfile] = ProfileSnapshot()
        ApplySnapshot(XiusUIDB.profiles[assigned])
        XiusUIDB.activeProfile = assigned
    end
    XiusUI:ApplyProfileModules()
end)

XiusUI:RegisterEvent("PLAYER_LOGOUT", function()
    XiusUI:SaveActiveProfile()
end)

local function Trim(text)
    return gsub(gsub(tostring(text or ""), "^%s+", ""), "%s+$", "")
end

local function OptionsInLockdown()
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if not ok then
            return true
        end
        if XiusUI.Hidden and XiusUI:Hidden(locked) then
            return true
        end
        return locked and true or false
    end
    return false
end

local function DeferOptionsOpen(key, fn)
    if type(fn) ~= "function" then
        return false
    end
    if not OptionsInLockdown() then
        pcall(fn)
        return true
    end
    if XiusCore and XiusCore.UseService then
        local gate = XiusCore:UseService("CombatGate")
        if gate and gate.Defer then
            if XiusUI.Print then
                XiusUI:Print("Options open after combat.", true)
            end
            return gate:Defer(key or "xius-open-options", fn)
        end
    end
    -- Fallback if CombatGate is unavailable: watch regen once.
    local watcher = CreateFrame("Frame")
    if XiusUI.Print then
        XiusUI:Print("Options open after combat.", true)
    end
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        self:SetScript("OnEvent", nil)
        if not OptionsInLockdown() then
            pcall(fn)
        end
    end)
    return true
end

function XiusUI:OpenOptions(page, subTab)
    DeferOptionsOpen("xius-open:" .. tostring(page or "General"), function()
        local lib = SettingsLib()
        if lib and lib.Open then
            lib:Open(page, subTab)
            if lib.EnforceStrata then
                lib:EnforceStrata()
            end
        end
    end)
end

function XiusUI:ToggleOptions(page, subTab)
    DeferOptionsOpen("xius-toggle:" .. tostring(page or "General"), function()
        local lib = SettingsLib()
        if lib and lib.Toggle then
            lib:Toggle(page, subTab)
            if lib.EnforceStrata then
                lib:EnforceStrata()
            end
        end
    end)
end

local SLASH_PAGES = {
    general = "General",
    threat = "Threat",
    xp = "XPRep",
    rep = "XPRep",
    xprep = "XPRep",
    tracker = "XPRep",
    gold = "XPRep",
    gph = "XPRep",
    marks = "Marks",
    mark = "Marks",
    itsdead = "ItsDead",
    dead = "ItsDead",
    xid = "ItsDead",
    xiusitsdead = "ItsDead",
    buff = "XPRep",
    buffs = "XPRep",
    bufftracker = "XPRep",
    xbt = "XPRep",
    xiusbufftracker = "XPRep",
    frames = "Frames",
    frame = "Frames",
    xf = "Frames",
    xframes = "Frames",
    xiusframes = "Frames",
    gearset = "GearSet",
    gear = "GearSet",
    xgs = "GearSet",
    xiusgearset = "GearSet",
    quest = "QoL",
    quests = "QoL",
    qlc = "QoL",
    qol = "QoL",
    life = "QoL",
    graphics = "Graphics",
    gfx = "Graphics",
    streak = "XPRep",
    kill = "XPRep",
    killstreak = "XPRep",
    spell = "XPRep",
    spells = "XPRep",
    ranks = "XPRep",
    spellranks = "XPRep",
    spellupgrade = "XPRep",
    layer = "LayerSwap",
    map = "Maps",
    maps = "Maps",
    flight = "Maps",
    dungeon = "Maps",
    tooltip = "Tooltip",
    tooltips = "Tooltip",
    class = "ClassQoL",
    classqol = "ClassQoL",
    druid = "ClassQoL",
    druidmana = "ClassQoL",
    mana = "ClassQoL",
    tip = "Tooltip",
    usage = "Usage",
    -- Standard Xius slash names also work as /xius <name>.
    xthreat = "Threat",
    xxp = "XPRep",
    xmark = "Marks",
    xdead = "ItsDead",
    xgear = "GearSet",
    xgfx = "Graphics",
    xkill = "XPRep",
    xspell = "XPRep",
    xmaps = "Maps",
    xtt = "Tooltip",
    xtooltip = "Tooltip",
    commerce = "Commerce",
    xcommerce = "Commerce",
    bank = "OneBank",
    onebank = "OneBank",
    xbank = "OneBank",
    lfg = "LFG",
    xlfg = "LFG",
    chat = "Chat",
    xchat = "Chat",
    xiuschat = "Chat",
    auction = "Auction",
    auctions = "Auction",
    xa = "Auction",
    xiusauction = "Auction",
    guildprofessions = "GuildProfessions",
    gprof = "GuildProfessions",
    xgprof = "GuildProfessions",
    professions = "GuildProfessions",
    guide = "Guide",
    guides = "Guide",
    xg = "Guide",
    xguide = "Guide",
    xiusguide = "Guide",
    guidenav = "GuideNav",
    nav = "GuideNav",
}

local SLASH_SUBTABS = {
    spell = "spellupgrade", spells = "spellupgrade", ranks = "spellupgrade",
    spellranks = "spellupgrade", spellupgrade = "spellupgrade", xspell = "spellupgrade",
    streak = "killstreak", kill = "killstreak", killstreak = "killstreak", xkill = "killstreak",
    buff = "bufftracker", buffs = "bufftracker", bufftracker = "bufftracker",
    xbt = "bufftracker", xiusbufftracker = "bufftracker",
}

SLASH_XIUSUI1 = "/xius"
SLASH_XIUSUI2 = "/xiuscore"
SLASH_XIUSUI3 = "/xc"
SlashCmdList.XIUSUI = function(message)
    local Lib = SettingsLib()
    if not Lib or not Lib.Open then
        return
    end
    local text = lower(Trim(message))
    if text == "" or text == "options" or text == "config" then
        XiusUI:ToggleOptions()
    elseif text == "unlock" or text == "move" or text == "movers" or text == "toggle" then
        if Lib.ToggleFramesUnlocked then
            Lib:ToggleFramesUnlocked()
        end
    elseif text == "lock" then
        if Lib.SetFramesUnlocked then
            Lib:SetFramesUnlocked(false)
        end
    elseif text == "threat abilities" or text == "threat ability" or text == "threat breakdown" then
        local threat = XiusUI.modules and XiusUI.modules.Threat
        if threat and threat.OpenAbilityThreatWindow then
            threat.OpenAbilityThreatWindow()
        else
            XiusUI:OpenOptions("Threat")
        end
    elseif text == "its dead" or text == "it's dead" or text == "itsdead" then
        XiusUI:OpenOptions("ItsDead")
    elseif text == "gear set" or text == "gearset" then
        XiusUI:OpenOptions("GearSet")
    elseif text == "debug" or text == "xdebug" or text == "xiusdebug" or text == "xbug" or text == "xius debug" then
        XiusUI:OpenOptions("General", "debug")
    elseif text == "buttons" or text == "minimap" or text == "minimap buttons" or string.find(text, "^buttons%s") then
        local collector = XiusUI.modules and XiusUI.modules.MinimapButtons
        local rest = ""
        if string.find(text, "^buttons%s") then
            rest = string.sub(text, 9)
        end
        if rest ~= "" and collector and collector.HandleSlash then
            collector:HandleSlash(rest)
        else
            XiusUI:OpenOptions("QoL", "minimap")
        end
    elseif text == "gold" then
        local gold = XiusUI.modules and XiusUI.modules.AccountGold
        if gold and gold.PrintDiagnostics then
            gold:PrintDiagnostics()
        else
            XiusUI:Print("Account Gold module is not loaded.", true)
        end
    elseif SLASH_PAGES[text] then
        local page = SLASH_PAGES[text]
        if text == "layer" and Lib.HasModule and not Lib:HasModule(page) then
            if Lib:HasModule("Layer") then
                page = "Layer"
            elseif Lib:HasModule("XiusLayer") then
                page = "XiusLayer"
            elseif type(SlashCmdList.LAYERSWAP) == "function" then
                DeferOptionsOpen("xius-open:layer", function()
                    SlashCmdList.LAYERSWAP("")
                end)
                return
            else
                XiusUI:Print("Layer settings are unavailable. No layer module is loaded.", true)
                return
            end
        end
        XiusUI:OpenOptions(page, SLASH_SUBTABS[text])
    elseif text == "help" then
        XiusUI:Print("Commands: /xius, /xius unlock, /xius lock, /xius gold, /xius buttons, /xius threat, /xius xp, /xius marks, /xius itsdead, /xius dead, /xius gearset, /xius gear, /xius debug, /xius qol, /xius quest, /xius graphics, /xius streak, /xius spell, /xius layer, /xius tooltip, /xius bank, /xius lfg, /xius class, /xius usage, /xusage.")
    else
        XiusUI:OpenOptions()
    end
end
