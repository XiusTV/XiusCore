local addonName, ns = ...

--[[
    Xius UI
    Shared namespace, module registry, and saved-variable migration.
    Modern and WoW Forever clients.
]]

local pairs = pairs
local type = type
local tostring = tostring
local pcall = pcall
local next = next
local remove = table.remove

XiusUI = XiusUI or {}

XiusUI.VERSION = "1.5.6"
XiusUI.TITLE = "Xius Core"
XiusUI.isCore = true

function XiusUI:IsForeverClient()
    local proj = _G.WOW_PROJECT_ID
    local camelot = _G.WOW_PROJECT_CAMELOT
    if proj ~= nil and camelot ~= nil and proj == camelot then
        return true
    end
    if proj == 18 then
        return true
    end
    if type(_G.GetBuildInfo) == "function" then
        local ok, _, _, _, iface = pcall(_G.GetBuildInfo)
        if ok and type(iface) == "number" and iface >= 16000 and iface < 20000 then
            return true
        end
    end
    return false
end

-- Modern / Forever can hand back secret values or secret tables. Reading or comparing one throws.
-- issecretvalue / issecrettable / canaccessvalue run before type(), tostring, format, or concat.
function XiusUI:Hidden(value)
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if ok then
            if secret then
                return true
            end
        elseif type(secret) == "string" and string.find(secret, "secret", 1, true) then
            return true
        end
    end
    if issecrettable then
        local ok, secret = pcall(issecrettable, value)
        if ok and secret then
            return true
        end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, value)
        if ok and not can then
            return true
        end
        if not ok and type(can) == "string" and string.find(can, "secret", 1, true) then
            return true
        end
    end
    return false
end

function XiusUI:SafeTable(value)
    if value == nil or self:Hidden(value) then
        return nil
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "table" then
        return nil
    end
    return value
end

function XiusUI:ReadableString(value, fallback)
    if self:Hidden(value) then
        return fallback or ""
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "string" then
        return fallback or ""
    end
    return value
end

function XiusUI:ReadableNumber(value, fallback)
    if self:Hidden(value) then
        return fallback
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "number" then
        return fallback
    end
    return value
end

function XiusUI:SafeNumber(value, fallback)
    return self:ReadableNumber(value, fallback)
end

function XiusUI:SafeString(value, fallback)
    return self:ReadableString(value, fallback)
end

function XiusUI:SafeWidth(frame, fallback)
    if type(frame) ~= "table" or not frame.GetWidth then
        return fallback
    end
    local ok, w = pcall(frame.GetWidth, frame)
    if not ok then
        return fallback
    end
    return self:ReadableNumber(w, fallback)
end

function XiusUI:SafeHeight(frame, fallback)
    if type(frame) ~= "table" or not frame.GetHeight then
        return fallback
    end
    local ok, h = pcall(frame.GetHeight, frame)
    if not ok then
        return fallback
    end
    return self:ReadableNumber(h, fallback)
end

function XiusUI:SafeRect(frame)
    if type(frame) ~= "table" or not frame.GetRect then
        return nil, nil, nil, nil
    end
    local ok, l, b, w, h = pcall(frame.GetRect, frame)
    if not ok then
        return nil, nil, nil, nil
    end
    return self:ReadableNumber(l), self:ReadableNumber(b), self:ReadableNumber(w), self:ReadableNumber(h)
end
XiusUI.modules = XiusUI.modules or {}
XiusUI.moduleList = XiusUI.moduleList or {}
XiusUI._registered = XiusUI._registered or {}
XiusUI._installed = XiusUI._installed or {}
XiusUI._pages = XiusUI._pages or {}
XiusUI.movers = XiusUI.movers or {}
XiusUI.moverOrder = XiusUI.moverOrder or {}
XiusUI.framesUnlocked = XiusUI.framesUnlocked and true or false

-- XiusCore is the name modules call. It is the same table as XiusUI.
XiusCore = XiusUI

local function MoverDrag(entry, unlocked)
    local frame = entry.frame
    if type(frame) ~= "table" or not frame.SetMovable then
        return
    end
    -- A callback owns that frame. Core only reports the new state.
    if entry.onUnlockChanged then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        XiusCore.framesUnlockQueued = unlocked and true or false
        return
    end
    if not entry.dragReady then
        entry.dragReady = true
        if frame.SetClampedToScreen then
            pcall(frame.SetClampedToScreen, frame, true)
        end
        frame:SetScript("OnDragStart", function(self)
            if not XiusCore.framesUnlocked or (InCombatLockdown and InCombatLockdown()) then
                return
            end
            if self.StartMoving then
                self:StartMoving()
            end
        end)
        frame:SetScript("OnDragStop", function(self)
            if InCombatLockdown and InCombatLockdown() then
                return
            end
            if self.StopMovingOrSizing then
                self:StopMovingOrSizing()
            end
        end)
    end
    pcall(frame.SetMovable, frame, unlocked and true or false)
    if unlocked and frame.RegisterForDrag then
        pcall(frame.RegisterForDrag, frame, "LeftButton")
    end
end

function XiusUI:RegisterMover(key, frame, label, onUnlockChanged)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    if type(label) == "function" then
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
    local unlocked = self.framesUnlocked and true or false
    if entry.onUnlockChanged then
        pcall(entry.onUnlockChanged, unlocked, entry)
    end
    MoverDrag(entry, unlocked)
    return entry
end

function XiusUI:UnregisterMover(key)
    local entry = self.movers[key]
    if not entry then
        return
    end
    self.movers[key] = nil
    for i = #self.moverOrder, 1, -1 do
        if self.moverOrder[i] == key then
            table.remove(self.moverOrder, i)
        end
    end
end

function XiusUI:FramesUnlocked()
    if self.framesUnlockQueued ~= nil then
        return self.framesUnlockQueued and true or false
    end
    return self.framesUnlocked and true or false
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
        end
    end
end

function XiusUI:SetFramesUnlocked(unlocked)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.SetFramesUnlocked then
        return lib:SetFramesUnlocked(unlocked)
    end
    unlocked = unlocked and true or false
    self.framesUnlockQueued = nil
    self.framesUnlocked = unlocked
    self.moversUnlocked = unlocked
    self:ApplyRegisteredMovers(unlocked)
end

function XiusUI:ToggleFramesUnlocked()
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.ToggleFramesUnlocked then
        return lib:ToggleFramesUnlocked()
    end
    self:SetFramesUnlocked(not self:FramesUnlocked())
end

function XiusUI:ToggleMovers()
    self:ToggleFramesUnlocked()
end

function XiusUI:RefreshMoverHandles()
    self:ApplyRegisteredMovers(self:FramesUnlocked())
end

XiusUI.PAGE_ORDER = {
    { id = "General", label = "General", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
    { id = "Usage", label = "Addon Usage", icon = "Interface\\Icons\\INV_Gizmo_01" },
    { id = "Threat", label = "Threat Meter", icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance" },
    { id = "XPRep", label = "XP & Rep", icon = "Interface\\Icons\\INV_Misc_Coin_01" },
    { id = "Marks", label = "Marks Bar", icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath" },
    { id = "ItsDead", label = "It's Dead", icon = "Interface\\AddOns\\XiusItsDead\\icon" },
    { id = "BuffTracker", label = "Buff Tracker", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry" },
    { id = "Frames", label = "Frames", icon = "Interface\\Icons\\Spell_Holy_FlashHeal" },
    { id = "QoL", label = "Quality of Life", icon = "Interface\\Icons\\INV_Misc_Wrench_01" },
    { id = "Maps", label = "Maps", icon = "Interface\\Icons\\INV_Misc_Map_01" },
    { id = "LFG", label = "LFG", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore" },
    { id = "Tooltip", label = "Tooltip", icon = "Interface\\Icons\\INV_Misc_Note_01" },
    { id = "ClassQoL", label = "Class QoL", icon = "Interface\\Icons\\Ability_Druid_TreeofLife" },
    { id = "Graphics", label = "Max Graphics", icon = "Interface\\Icons\\INV_Misc_Gem_Pearl_03" },
    { id = "Debug", label = "Debug", icon = "Interface\\Icons\\INV_Misc_PunchCards_Red" },
    { id = "GearSet", label = "Gear Set", icon = "Interface\\Icons\\INV_Chest_Plate_20" },
    { id = "OneBank", label = "One Bank", icon = "Interface\\Icons\\INV_Box_02" },
    { id = "Auction", label = "Auction", icon = "Interface\\Icons\\INV_Misc_Coin_02" },
    { id = "Guide", label = "Guide", icon = "Interface\\Icons\\INV_Misc_Book_09" },
    { id = "KillStreak", label = "Kill Streak", icon = "Interface\\Icons\\Ability_DualWield" },
    { id = "SpellUpgrade", label = "Spell Upgrade", icon = "Interface\\Icons\\INV_Misc_Book_09" },
}

function XiusUI:Print(msg, important)
    local db = self.CoreDB and self:CoreDB()
    local general = db and db.general
    if not important and general and general.chat == false then
        return
    end
    local text = "|cffFFD100[Xius Core]|r " .. tostring(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    end
end

function XiusUI:ModuleInstalled(name)
    if name == "General" then
        return true
    end
    return self._installed[name] and true or false
end

function XiusUI:NormalizeSubTabs(spec)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.NormalizeSubTabs then
        return lib:NormalizeSubTabs(spec)
    end
    if type(spec) ~= "table" or type(spec.subTabs) ~= "table" or #spec.subTabs == 0 then
        return nil
    end
    local normalized = {}
    for i = 1, #spec.subTabs do
        local entry = spec.subTabs[i]
        if type(entry) == "string" and entry ~= "" then
            normalized[#normalized + 1] = {
                id = entry,
                text = entry,
                label = entry,
            }
        elseif type(entry) == "table" then
            local text = entry.text or entry.label or entry.title or entry.name or entry.id or (i == 1 and "General" or ("Tab " .. i))
            local id = entry.id or entry.key or entry.value or text
            entry.id = tostring(id)
            entry.text = tostring(text)
            entry.label = entry.label or entry.text
            normalized[#normalized + 1] = entry
        end
    end
    if #normalized == 0 then
        spec.subTabs = nil
        return nil
    end
    spec.subTabs = normalized
    spec.activeSubTab = normalized[1].id
    return normalized
end

function XiusUI:OpenPage(page, subTab)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.Open then
        return lib:Open(page, subTab)
    end
    if self.OpenOptions then
        return self:OpenOptions(page, subTab)
    end
end

function XiusUI:TogglePage(page, subTab)
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if lib and lib.Toggle then
        return lib:Toggle(page, subTab)
    end
    if self.ToggleOptions then
        return self:ToggleOptions(page, subTab)
    end
end

function XiusUI:RegisterModule(name, moduleTable)
    if type(name) == "table" then
        self:NormalizeSubTabs(name)
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if lib and lib.RegisterModule then
            return lib:RegisterModule(name)
        end
        return nil
    end
    if type(name) ~= "string" or name == "" then
        return
    end
    -- Suite alignment: rename/reject retired satellite module ids.
    if name == "SpellRanks" then
        name = "SpellUpgrade"
    end
    -- Retired satellites stay blocked.
    if name == "QuestCollapser" then
        return
    end
    moduleTable = moduleTable or {}
    self:NormalizeSubTabs(moduleTable)
    local pageOnly = (moduleTable.label or moduleTable.build or moduleTable.blurb or moduleTable.subTabs) and not moduleTable.ApplySettings and not moduleTable.db and not moduleTable.VERSION
    if pageOnly then
        self._pages[name] = moduleTable
        if moduleTable.installed ~= false then
            self._installed[name] = true
        end
        if moduleTable.buildContent then
            moduleTable.id = moduleTable.id or name
            local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
            if lib and lib.RegisterModule then
                lib:RegisterModule(moduleTable)
            end
        end
        if self.RefreshSidebar then
            self:RefreshSidebar()
        end
        return self.modules[name]
    end
    local existing = self.modules[name]
    if existing and existing ~= moduleTable then
        for key, value in pairs(moduleTable) do
            existing[key] = value
        end
        moduleTable = existing
    end
    self.modules[name] = moduleTable
    self._installed[name] = true
    if not self._registered[name] then
        self._registered[name] = true
        self.moduleList[#self.moduleList + 1] = name
    end
    if moduleTable.label or moduleTable.build or moduleTable.blurb or moduleTable.subTabs then
        self._pages[name] = moduleTable
    end
    if moduleTable.buildContent then
        moduleTable.id = moduleTable.id or name
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if lib and lib.RegisterModule then
            lib:RegisterModule(moduleTable)
        end
    end
    if self.RefreshSidebar then
        self:RefreshSidebar()
    end
    return moduleTable
end

local function DeepCopy(value, seen)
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
        copy[DeepCopy(key, seen)] = DeepCopy(inner, seen)
    end
    return copy
end

local function HasData(value)
    return type(value) == "table" and next(value) ~= nil
end

local coreReady = false

function XiusUI:CoreDB()
    if coreReady and type(XiusCoreDB) == "table" and type(XiusCoreDB.general) == "table" and type(XiusCoreDB.qol) == "table" then
        return XiusCoreDB
    end
    local empty = type(XiusCoreDB) ~= "table" or next(XiusCoreDB) == nil
    if empty and type(XiusUICoreDB) == "table" and next(XiusUICoreDB) ~= nil then
        XiusCoreDB = DeepCopy(XiusUICoreDB)
        XiusCoreDB.migratedFromUICore = true
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if not XiusCoreDB.legacyImported then
        if type(XiusCoreDB.qol) ~= "table" and type(XiusUIDB) == "table" and type(XiusUIDB.qol) == "table" then
            XiusCoreDB.qol = DeepCopy(XiusUIDB.qol)
        end
        if type(XiusCoreDB.general) ~= "table" and type(XiusUIDB) == "table" and type(XiusUIDB.general) == "table" then
            XiusCoreDB.general = DeepCopy(XiusUIDB.general)
        end
        if type(XiusCoreDB.minimapAngle) ~= "number" then
            if type(XiusUIDB) == "table" and type(XiusUIDB.minimapAngle) == "number" then
                XiusCoreDB.minimapAngle = XiusUIDB.minimapAngle
            elseif type(XiusUICharDB) == "table" and type(XiusUICharDB.minimapAngle) == "number" then
                XiusCoreDB.minimapAngle = XiusUICharDB.minimapAngle
            end
        end
        if type(XiusCoreDB.window) ~= "table" then
            if type(XiusUICharDB) == "table" and type(XiusUICharDB.window) == "table" then
                XiusCoreDB.window = DeepCopy(XiusUICharDB.window)
            elseif type(XiusUIDB) == "table" and (type(XiusUIDB.windowWidth) == "number" or type(XiusUIDB.windowHeight) == "number") then
                XiusCoreDB.window = {
                    point = "CENTER",
                    relativePoint = "CENTER",
                    x = 0,
                    y = 40,
                    width = XiusUIDB.windowWidth or 860,
                    height = XiusUIDB.windowHeight or 560,
                }
            end
            if type(XiusCoreDB.window) == "table" and type(XiusUIDB) == "table" then
                if type(XiusCoreDB.window.width) ~= "number" and type(XiusUIDB.windowWidth) == "number" then
                    XiusCoreDB.window.width = XiusUIDB.windowWidth
                end
                if type(XiusCoreDB.window.height) ~= "number" and type(XiusUIDB.windowHeight) == "number" then
                    XiusCoreDB.window.height = XiusUIDB.windowHeight
                end
            end
        end
        XiusCoreDB.legacyImported = true
    end
    if type(XiusCoreDB.general) ~= "table" then
        XiusCoreDB.general = {}
    end
    local general = XiusCoreDB.general
    if general.showMinimap == nil then
        general.showMinimap = true
    end
    if general.chat == nil then
        general.chat = true
    end
    if type(general.accent) ~= "table" or type(general.accent.r) ~= "number" then
        general.accent = { r = 0.898039, g = 0.662745, b = 0.235294 }
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    if XiusCoreDB.qol.saveChatHistory == nil then
        XiusCoreDB.qol.saveChatHistory = true
    end
    if XiusCoreDB.qol.hideBlizzardPartyRaid == nil then
        XiusCoreDB.qol.hideBlizzardPartyRaid = false
    end
    if XiusCoreDB.qol.chatCopyButton == nil then
        XiusCoreDB.qol.chatCopyButton = true
    end
    if XiusCoreDB.qol.chatCopyUrl == nil then
        XiusCoreDB.qol.chatCopyUrl = true
    end
    if XiusCoreDB.qol.chatDisableFade == nil then
        XiusCoreDB.qol.chatDisableFade = false
    end
    if type(XiusCoreDB.qol.chatCopyMaxLines) ~= "number" or XiusCoreDB.qol.chatCopyMaxLines < 50 then
        XiusCoreDB.qol.chatCopyMaxLines = 500
    end
    if type(XiusCoreDB.qol.chatUrlColor) ~= "table" or type(XiusCoreDB.qol.chatUrlColor.r) ~= "number" then
        XiusCoreDB.qol.chatUrlColor = { r = 0, g = 0.678431, b = 1 }
    end
    if XiusCoreDB.qol.chatHistoryArrows == nil then
        XiusCoreDB.qol.chatHistoryArrows = true
    end
    if XiusCoreDB.qol.pvpAfkWarning == nil then
        XiusCoreDB.qol.pvpAfkWarning = true
    end
    if XiusCoreDB.qol.pvpAfkSound == nil then
        XiusCoreDB.qol.pvpAfkSound = false
    end
    coreReady = true
    return XiusCoreDB
end

local LEGACY = {
    { key = "threat", name = "XiusThreatMeterDB" },
    { key = "xprep", name = "XiusXPRepTrackerDB" },
    { key = "graphics", name = "XiusMaxGraphicsDB" },
    { key = "marks", name = "XiusMarksBarDB" },
    { key = "killstreak", name = "XiusKillStreakDB" },
    { key = "itsdead", name = "XiusItsDeadDB" },
}

function XiusUI:Migrate()
    -- Always write the account-wide table on _G so it matches ## SavedVariables: XiusUIDB.
    if type(_G.XiusUIDB) ~= "table" then
        _G.XiusUIDB = {}
    end
    XiusUIDB = _G.XiusUIDB
    if type(XiusUICharDB) ~= "table" then
        XiusUICharDB = {}
    end

    -- Account Gold: merge defaults only. Never replace accountGold or wipe
    -- CharacterName-Realm keys already stored on disk. The AccountGold module
    -- owns GetMoney timing (no 0c writes before PLAYER_MONEY) and key merges.
    if type(XiusUIDB.accountGold) ~= "table" then
        XiusUIDB.accountGold = {}
    end
    if type(XiusUIDB.accountGold.characters) ~= "table" then
        XiusUIDB.accountGold.characters = {}
    end
    if XiusUIDB.accountGold.enabled == nil then
        XiusUIDB.accountGold.enabled = true
    end
    if XiusUIDB.accountGold.showAllRealms == nil then
        XiusUIDB.accountGold.showAllRealms = true
    end
    if XiusUIDB.accountGold.showLastNames == nil then
        XiusUIDB.accountGold.showLastNames = true
    end
    if XiusUIDB.accountGold.hideZero == nil then
        XiusUIDB.accountGold.hideZero = false
    end

    local imported = false
    for i = 1, #LEGACY do
        local entry = LEGACY[i]
        local source = _G[entry.name]
        local current = XiusUIDB[entry.key]
        if not HasData(current) and HasData(source) and not XiusUIDB.migrated then
            XiusUIDB[entry.key] = DeepCopy(source)
            imported = true
        elseif type(current) ~= "table" then
            XiusUIDB[entry.key] = {}
        end
        _G[entry.name] = XiusUIDB[entry.key]
    end
    XiusUIDB.migrated = true

    if type(XiusUIDB.general) ~= "table" then
        XiusUIDB.general = {}
    end
    local general = XiusUIDB.general
    if general.showMinimap == nil then
        general.showMinimap = true
    end
    if general.chat == nil then
        general.chat = true
    end
    if type(general.accent) ~= "table" or type(general.accent.r) ~= "number" then
        general.accent = { r = 0.898039, g = 0.662745, b = 0.235294 }
    end
    if type(XiusUIDB.quest) ~= "table" then
        XiusUIDB.quest = {}
    end
    if XiusUIDB.quest.enabled == nil then
        XiusUIDB.quest.enabled = true
    end
    if type(XiusUIDB.qol) ~= "table" then
        XiusUIDB.qol = {}
    end
    local qol = XiusUIDB.qol
    if qol.repairMode ~= "guild" and qol.repairMode ~= "personal" then
        qol.repairMode = "personal"
    end
    if type(qol.inviteWords) ~= "string" or qol.inviteWords == "" then
        qol.inviteWords = "inv,invite,stax"
    end
    if qol.saveChatHistory == nil then
        qol.saveChatHistory = true
    end
    if qol.chatCopyButton == nil then
        qol.chatCopyButton = true
    end
    if qol.chatCopyUrl == nil then
        qol.chatCopyUrl = true
    end
    if qol.chatDisableFade == nil then
        qol.chatDisableFade = false
    end
    if type(qol.chatCopyMaxLines) ~= "number" or qol.chatCopyMaxLines < 50 then
        qol.chatCopyMaxLines = 500
    end
    if type(qol.chatUrlColor) ~= "table" or type(qol.chatUrlColor.r) ~= "number" then
        qol.chatUrlColor = { r = 0, g = 0.678431, b = 1 }
    end
    if qol.chatHistoryArrows == nil then
        qol.chatHistoryArrows = true
    end
    if qol.pvpAfkWarning == nil then
        qol.pvpAfkWarning = true
    end
    if qol.pvpAfkSound == nil then
        qol.pvpAfkSound = false
    end

    -- Chat history ring buffers (ChatFrame1..N, Combat Log excluded at runtime).
    if type(XiusUIDB.chatHistory) ~= "table" then
        XiusUIDB.chatHistory = {}
    end
    if type(XiusUIDB.chatHistory.frames) ~= "table" then
        XiusUIDB.chatHistory.frames = {}
    end
    if type(XiusUIDB.chatHistory.maxLines) ~= "number" or XiusUIDB.chatHistory.maxLines < 1 then
        XiusUIDB.chatHistory.maxLines = 200
    end

    if type(XiusUICharDB.page) ~= "string" or XiusUICharDB.page == "Quest" then
        XiusUICharDB.page = (XiusUICharDB.page == "Quest") and "QoL" or "General"
    end
    if type(XiusUIDB.minimapAngle) ~= "number" then
        if type(XiusUICharDB.minimapAngle) == "number" then
            XiusUIDB.minimapAngle = XiusUICharDB.minimapAngle
        else
            XiusUIDB.minimapAngle = 210
        end
    end
    XiusUICharDB.minimapAngle = XiusUIDB.minimapAngle
    XiusUICharDB.version = 1
    XiusUIDB.version = 1

    local core = self:CoreDB()
    local accent = core.general and core.general.accent
    if self.Media and self.Media.ApplyAccent and accent then
        self.Media:ApplyAccent(accent.r, accent.g, accent.b)
    end

    if imported then
        self:Print("Imported settings from your older Xius addons.")
    end
end
