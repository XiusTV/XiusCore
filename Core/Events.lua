local addonName, ns = ...

--[[
    Central event dispatcher.
    Modules with their own combat-sensitive frames keep those frames.
    Shell code registers here so login, logout, and combat share one path.
    High-frequency scan events are coalesced so suite listeners run once per burst.
]]

local type = type
local tostring = tostring
local pcall = pcall
local pairs = pairs
local wipe = wipe
local CreateFrame = CreateFrame
local C_Timer = C_Timer

XiusUI._handlers = XiusUI._handlers or {}

local dispatcher = CreateFrame("Frame", "XiusUIEventFrame")
XiusUI.eventFrame = dispatcher

local COALESCE = {
    UNIT_AURA = 0.05,
    BAG_UPDATE = 0.10,
    BAG_UPDATE_DELAYED = 0.05,
    SPELLS_CHANGED = 0.10,
    GROUP_ROSTER_UPDATE = 0.15,
    PLAYER_ENTERING_WORLD = 0.05,
    UNIT_INVENTORY_CHANGED = 0.10,
    PLAYER_MONEY = 0.05,
    ZONE_CHANGED_NEW_AREA = 0.15,
    PLAYER_EQUIPMENT_CHANGED = 0.10,
}

local pending = {}
local unitAuraUnits = {}
local unitAuraQueued = false

local function After(delay, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
        return
    end
    fn()
end

local function FlushEvent(event)
    local slot = pending[event]
    pending[event] = nil
    if not slot then
        return
    end
    XiusUI:FireEvent(event, slot.a, slot.b, slot.c, slot.d, slot.e)
end

local function FlushUnitAuras()
    unitAuraQueued = false
    for unit in pairs(unitAuraUnits) do
        unitAuraUnits[unit] = nil
        XiusUI:FireEvent("UNIT_AURA", unit)
    end
end

local function QueueCoalesced(event, a, b, c, d, e)
    local delay = COALESCE[event]
    if event == "UNIT_AURA" and _G.InCombatLockdown then
        local ok, locked = pcall(_G.InCombatLockdown)
        if ok and locked then
            delay = 0.12
        end
    end
    if event == "UNIT_AURA" then
        if type(a) == "string" and a ~= "" then
            unitAuraUnits[a] = true
        end
        if not unitAuraQueued then
            unitAuraQueued = true
            After(delay, FlushUnitAuras)
        end
        return
    end
    local slot = pending[event]
    if not slot then
        slot = {}
        pending[event] = slot
        After(delay, function()
            FlushEvent(event)
        end)
    end
    slot.a, slot.b, slot.c, slot.d, slot.e = a, b, c, d, e
end

function XiusUI:RegisterEvent(event, handler)
    if type(event) ~= "string" or type(handler) ~= "function" then
        return
    end
    local bucket = self._handlers[event]
    if not bucket then
        bucket = {}
        self._handlers[event] = bucket
        dispatcher:RegisterEvent(event)
    end
    for i = 1, #bucket do
        if bucket[i] == handler then
            return
        end
    end
    bucket[#bucket + 1] = handler
end

function XiusUI:UnregisterEvent(event, handler)
    local bucket = self._handlers[event]
    if not bucket then
        return
    end
    for i = #bucket, 1, -1 do
        if bucket[i] == handler then
            table.remove(bucket, i)
        end
    end
    if #bucket == 0 then
        self._handlers[event] = nil
        dispatcher:UnregisterEvent(event)
        pending[event] = nil
        if event == "UNIT_AURA" then
            if wipe then
                wipe(unitAuraUnits)
            else
                for unit in pairs(unitAuraUnits) do
                    unitAuraUnits[unit] = nil
                end
            end
            unitAuraQueued = false
        end
    end
end

function XiusUI:CountRegisteredEvents()
    local n = 0
    for _, bucket in pairs(self._handlers) do
        if bucket and #bucket > 0 then
            n = n + 1
        end
    end
    return n
end

function XiusUI:ListRegisteredEvents()
    local out = {}
    for event, bucket in pairs(self._handlers) do
        if bucket and #bucket > 0 then
            out[#out + 1] = event
        end
    end
    table.sort(out)
    return out
end

function XiusUI:FireEvent(event, ...)
    local bucket = self._handlers[event]
    if not bucket then
        return
    end
    for i = 1, #bucket do
        local handler = bucket[i]
        local ok, err = pcall(handler, event, ...)
        if not ok then
            self:Print("Problem during " .. event .. ": " .. tostring(err), true)
        end
    end
end

dispatcher:SetScript("OnEvent", function(_, event, ...)
    if COALESCE[event] then
        QueueCoalesced(event, ...)
        return
    end
    XiusUI:FireEvent(event, ...)
end)

XiusUI:RegisterEvent("ADDON_LOADED", function(_, name)
    -- Live folder name is XiusCore. Keep XiusUI as a compatibility alias.
    if name == "XiusUI" then
        XiusUI:Migrate()
        return
    end
    if name == "XiusCore" then
        XiusUI:Migrate()
        if XiusCore and XiusCore.InstallTooltipAnchorGuard then
            pcall(XiusCore.InstallTooltipAnchorGuard, XiusCore)
        end
    end
end)

-- Install as soon as Services has defined the guard (file load order).
if XiusCore and XiusCore.InstallTooltipAnchorGuard then
    pcall(XiusCore.InstallTooltipAnchorGuard, XiusCore)
end
