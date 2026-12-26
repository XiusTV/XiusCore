local addonName, ns = ...

--[[
    Chat History
    Hooks ChatFrame1..NUM_CHAT_WINDOWS (skips Combat Log ChatFrame2), stores a
    200-line ring buffer per window in XiusUIDB.chatHistory, and replays those
    lines after /reload or relog with a muted divider. Toggle lives in QoL.
]]

local type = type
local tostring = tostring
local pairs = pairs
local pcall = pcall
local floor = math.floor
local find = string.find
local gsub = string.gsub
local CreateFrame = CreateFrame
local hooksecurefunc = hooksecurefunc

local CH = ns.ChatHistory or {}
ns.ChatHistory = CH

CH.VERSION = "1.0.0"
CH.MAX_LINES = 200
CH.COMBAT_LOG_INDEX = 2
CH.DIVIDER = "--- Chat Restored ---"
CH.MUTED_R = 0.55
CH.MUTED_G = 0.55
CH.MUTED_B = 0.58
CH.isRestoring = false
CH.restored = false
CH.captureEnabled = false
CH.hooks = CH.hooks or {}
CH.eventFrame = CH.eventFrame

local function Hidden(value)
    return XiusUI and XiusUI.Hidden and XiusUI:Hidden(value)
end

local function PlainNumber(value)
    if Hidden(value) then
        return nil
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "number" then
        return nil
    end
    return value
end

local function QoLDB()
    if XiusUI and XiusUI.modules and XiusUI.modules.QoL and XiusUI.modules.QoL.GetDB then
        local ok, db = pcall(XiusUI.modules.QoL.GetDB, XiusUI.modules.QoL)
        if ok and type(db) == "table" then
            return db
        end
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    return XiusCoreDB.qol
end

function CH:IsEnabled()
    local db = QoLDB()
    if db.saveChatHistory == nil then
        return true
    end
    return db.saveChatHistory and true or false
end

function CH:EnsureRoot()
    if type(_G.XiusUIDB) ~= "table" then
        _G.XiusUIDB = {}
    end
    XiusUIDB = _G.XiusUIDB
    if type(XiusUIDB.chatHistory) ~= "table" then
        XiusUIDB.chatHistory = {}
    end
    local root = XiusUIDB.chatHistory
    if type(root.frames) ~= "table" then
        root.frames = {}
    end
    if type(root.maxLines) ~= "number" or root.maxLines < 1 then
        root.maxLines = CH.MAX_LINES
    end
    return root
end

function CH:EnsureFrameStore(index)
    local root = self:EnsureRoot()
    local key = tostring(index)
    local store = root.frames[key]
    if type(store) ~= "table" then
        store = { head = 1, count = 0, lines = {} }
        root.frames[key] = store
    end
    if type(store.lines) ~= "table" then
        store.lines = {}
    end
    local maxLines = root.maxLines or CH.MAX_LINES
    if type(store.head) ~= "number" or store.head < 1 or store.head > maxLines then
        store.head = 1
    end
    if type(store.count) ~= "number" or store.count < 0 then
        store.count = 0
    elseif store.count > maxLines then
        store.count = maxLines
    end
    -- Pre-allocate reusable slot tables up to max capacity once per frame store.
    local lines = store.lines
    if store._readyMax ~= maxLines or type(lines[maxLines]) ~= "table" then
        for i = 1, maxLines do
            if type(lines[i]) ~= "table" then
                lines[i] = {
                    text = "",
                    r = 1,
                    g = 1,
                    b = 1,
                    lineID = nil,
                    accessID = nil,
                    typeID = nil,
                }
            end
        end
        store._readyMax = maxLines
    end
    return store, maxLines
end

function CH:IsSecret(value)
    if issecretvalue then
        local ok, secret = pcall(function()
            return issecretvalue(value) and true or false
        end)
        if ok and secret then
            return true
        end
        if not ok and type(secret) == "string" and find(secret, "secret", 1, true) then
            return true
        end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, value)
        if ok and not can then
            return true
        end
    end
    return Hidden(value) and true or false
end

function CH:Plain(value)
    if self:IsSecret(value) then
        return ""
    end
    local core = XiusCore or XiusUI
    if core and core.UseService then
        if self.secrets == nil then
            self.secrets = core:UseService("SecretValue") or false
        end
        if self.secrets then
            return self.secrets:ReadableString(value, "")
        end
    end
    if XiusUI and XiusUI.ReadableString then
        return XiusUI:ReadableString(value, "")
    end
    if Hidden(value) then
        return ""
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "string" then
        return ""
    end
    return value
end

function CH:AddPlain(frame, text, r, g, b, lineID, accessID, typeID)
    text = self:Plain(text)
    if text == "" or not frame or type(frame.AddMessage) ~= "function" then
        return false
    end
    return pcall(frame.AddMessage, frame, text, PlainNumber(r) or 1, PlainNumber(g) or 1, PlainNumber(b) or 1, PlainNumber(lineID), PlainNumber(accessID), PlainNumber(typeID))
end

local function FilterHyperlink(link, label)
    if find(link, "^item:")
        or find(link, "^spell:")
        or find(link, "^enchant:")
        or find(link, "^currency:")
        or find(link, "^trade:") then
        return "|H" .. link .. "|h" .. label .. "|h"
    end
    return label
end

-- Keep stable item/spell/enchant/currency links; strip volatile hyperlink payloads.
function CH:SanitizeText(text)
    text = self:Plain(text)
    if text == "" then
        return ""
    end
    local cleaned = gsub(text, "|H(.-)|h(.-)|h", FilterHyperlink)
    -- Collapse empty color wraps that can appear after link stripping.
    cleaned = gsub(cleaned, "|c%x%x%x%x%x%x%x%x|r", "")
    return cleaned
end

function CH:Push(index, text, r, g, b, lineID, accessID, typeID)
    if self.isRestoring or not self.captureEnabled or not self:IsEnabled() then
        return
    end
    if index == self.COMBAT_LOG_INDEX then
        return
    end
    if self:IsSecret(text) then
        return
    end
    text = self:SanitizeText(text)
    if text == "" then
        return
    end
    -- Never persist our own restore divider.
    if text == self.DIVIDER or find(text, self.DIVIDER, 1, true) then
        return
    end

    local store, maxLines = self:EnsureFrameStore(index)
    local head = store.head
    local slot = store.lines[head]
    slot.text = text
    slot.r = PlainNumber(r) or 1
    slot.g = PlainNumber(g) or 1
    slot.b = PlainNumber(b) or 1
    slot.lineID = PlainNumber(lineID)
    slot.accessID = PlainNumber(accessID)
    slot.typeID = PlainNumber(typeID)

    store.head = (head % maxLines) + 1
    if store.count < maxLines then
        store.count = store.count + 1
    end
end

function CH:ForEachLine(index, callback)
    local store, maxLines = self:EnsureFrameStore(index)
    local count = store.count
    if count <= 0 or type(callback) ~= "function" then
        return
    end
    local start
    if count < maxLines then
        start = 1
    else
        start = store.head
    end
    for i = 0, count - 1 do
        local idx = ((start - 1 + i) % maxLines) + 1
        local slot = store.lines[idx]
        if type(slot) == "table" then
            local text = self:Plain(slot.text)
            if text ~= "" then
                slot.text = text
                callback(slot)
            end
        end
    end
end

function CH:Clear()
    local root = self:EnsureRoot()
    local frames = root.frames
    for key, store in pairs(frames) do
        local plainKey = self:Plain(key)
        if plainKey ~= "" then
            if type(store) == "table" then
                store.head = 1
                store.count = 0
                if type(store.lines) == "table" then
                    for i = 1, #store.lines do
                        local slot = store.lines[i]
                        if type(slot) == "table" then
                            slot.text = ""
                            slot.r = 1
                            slot.g = 1
                            slot.b = 1
                            slot.lineID = nil
                            slot.accessID = nil
                            slot.typeID = nil
                        end
                    end
                end
            else
                frames[plainKey] = nil
            end
        end
    end
    self:AddPlain(DEFAULT_CHAT_FRAME, "|cffE5A93CXius Core:|r Cleared saved chat history.")
end

function CH:ChatFrame(index)
    return _G["ChatFrame" .. tostring(index)]
end

function CH:WindowCount()
    local n = tonumber(PlainNumber(NUM_CHAT_WINDOWS))
    if not n or n < 1 then
        n = 10
    end
    return floor(n)
end

function CH:HookFrame(index)
    if index == self.COMBAT_LOG_INDEX then
        return
    end
    local frame = self:ChatFrame(index)
    if not frame or type(frame.AddMessage) ~= "function" then
        return
    end
    if self.hooks[frame] then
        return
    end
    self.hooks[frame] = index
    hooksecurefunc(frame, "AddMessage", function(_, text, r, g, b, lineID, accessID, typeID)
        if CH:IsSecret(text) then
            return
        end
        CH:Push(index, text, r, g, b, lineID, accessID, typeID)
    end)
end

function CH:HookAll()
    local n = self:WindowCount()
    for i = 1, n do
        self:HookFrame(i)
    end
end

function CH:RestoreFrame(index)
    if index == self.COMBAT_LOG_INDEX then
        return false
    end
    local frame = self:ChatFrame(index)
    if not frame or type(frame.AddMessage) ~= "function" then
        return false
    end
    local store = self:EnsureFrameStore(index)
    if store.count <= 0 then
        return false
    end

    local wrote = false
    self.isRestoring = true
    self:ForEachLine(index, function(slot)
        if self:AddPlain(frame, slot.text, slot.r, slot.g, slot.b, slot.lineID, slot.accessID, slot.typeID) then
            wrote = true
        end
    end)
    if wrote then
        self:AddPlain(frame, self.DIVIDER, self.MUTED_R, self.MUTED_G, self.MUTED_B)
    end
    self.isRestoring = false
    return wrote
end

function CH:RestoreAll()
    if self.restored then
        return
    end
    self.restored = true
    self:HookAll()
    if self:IsEnabled() then
        local n = self:WindowCount()
        for i = 1, n do
            self:RestoreFrame(i)
        end
    end
    -- Start capturing only after replay so login spam cannot interleave above history.
    self.captureEnabled = self:IsEnabled() and true or false
end

function CH:Apply()
    self:EnsureRoot()
    self:HookAll()
    if self.restored then
        self.captureEnabled = self:IsEnabled() and true or false
    end
end

function CH:OnEvent(event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        self:EnsureRoot()
        local db = QoLDB()
        if db.saveChatHistory == nil then
            db.saveChatHistory = true
        end
        self:HookAll()
    elseif event == "PLAYER_LOGIN" then
        self:HookAll()
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:HookAll()
        -- Defer one frame so other chat filters finish installing first.
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                CH:RestoreAll()
            end)
        else
            self:RestoreAll()
        end
    end
end

local eventFrame = CH.eventFrame
if not eventFrame then
    eventFrame = CreateFrame("Frame")
    CH.eventFrame = eventFrame
end
eventFrame:UnregisterAllEvents()
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    CH:OnEvent(event, arg1)
end)

if XiusUI and XiusUI.RegisterModule then
    XiusUI:RegisterModule("ChatHistory", CH)
end
if XiusUI and XiusUI.modules then
    XiusUI.modules.ChatHistory = CH
end

-- Attach helpers onto QoL so Builtin/Apply can reach Clear without a new page.
local function AttachQoL()
    if not (XiusUI and XiusUI.modules and XiusUI.modules.QoL) then
        return
    end
    local QOL = XiusUI.modules.QoL
    QOL.ApplyChatHistory = function()
        CH:Apply()
    end
    QOL.ClearChatHistory = function()
        CH:Clear()
    end
end
AttachQoL()

-- SV is already available (LoadSavedVariablesFirst); install hooks during file load.
CH:EnsureRoot()
CH:HookAll()
