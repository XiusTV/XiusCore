local addonName, ns = ...

--[[
    Lazy on-demand service bus for the Xius addons.
    Modern and WoW Forever C_ APIs.

    Nothing in this file creates a frame, cache, or timer until an addon
    calls XiusCore:UseService(name) or XiusCore:AddItemTooltipHandler.

    Public:
      XiusCore:RegisterService(name, factoryFn)
      XiusCore:UseService(name)
      XiusCore:RegisterCallback(event, owner, fn)   -- fn(owner, ...)
      XiusCore:UnregisterCallback(event, owner)
      XiusCore:FireCallback(event, ...)
      XiusCore:AddItemTooltipHandler(id, priority, fn)
      XiusCore:AddUnitTooltipHandler(id, priority, fn)
      XiusCore:AddSpellTooltipHandler(id, priority, fn)
      XiusCore:RemoveItemTooltipHandler(id)
      XiusCore:RemoveUnitTooltipHandler(id)
      XiusCore:RemoveSpellTooltipHandler(id)
      XiusCore:SafeDimension(value, fallback)
      XiusCore:FrameHasSecrets(frame)
      XiusCore:TooltipHasSecrets(tooltip)
      XiusCore:CanSkinFrame(frame)
      XiusCore:GetMarketPrice(itemIDOrLink)
      XiusCore:SetMarketPriceProvider(fn)
      XiusCore:GetVendorSellPrice(itemIDOrLink)
      XiusCore:FormatMoney(copper)

    Built-in services (dormant until UseService):
      ItemScanner, InventoryCache, SpecTracker, TooltipBus,
      SecretValue, CombatGate, ZoneBus, RosterBus, GuildRosterCache,
      ProfessionCache, SpellCache, QuestCache, AuraCache
    Cache snapshots and their rows are borrowed, read-only views. Keep a scalar
    revision (or copy the fields you need) across updates.
]]

local S = {}
ns.Svc = S
S.addon = addonName

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local next = next
local format = string.format
local floor = math.floor
local abs = math.abs
local math_huge = math.huge
local sort = table.sort
local concat = table.concat
local remove = table.remove
local unpack = unpack

XiusUI = XiusUI or {}
XiusCore = XiusUI

S.CAPS = {
    defense = 440,
    hit = 8,
    expertiseSoft = 6.5,
    expertiseHard = 14,
    expPerPct = 3.9423,
}

---------------------------------------------------------------------------
-- Small value helpers (secret-safe on retail builds that mark values)
---------------------------------------------------------------------------

---@secret-guard value is-secret
function S.Hidden(value)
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

---@return number?
function S.Num(value)
    if S.Hidden(value) then
        return nil
    end
    local ok, kind = pcall(type, value)
    if not ok then
        return nil
    end
    if kind == "number" then
        return value
    end
    if kind ~= "string" then
        return nil
    end
    local nOk, n = pcall(tonumber, value)
    if not nOk then
        return nil
    end
    return n
end

---@return string?
function S.Str(value)
    if S.Hidden(value) then
        return nil
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "string" then
        return nil
    end
    if value == "" then
        return nil
    end
    return value
end

function S.Wipe(target)
    if type(target) ~= "table" then
        return target
    end
    if wipe then
        return wipe(target)
    end
    for key in pairs(target) do
        target[key] = nil
    end
    return target
end

function S.After(delay, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
        return
    end
    local wait = CreateFrame("Frame")
    local elapsed = 0
    wait:SetScript("OnUpdate", function(frame, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed >= delay then
            frame:SetScript("OnUpdate", nil)
            frame:Hide()
            fn()
        end
    end)
end

-- Invalidate queued cold starts even on clients with only C_Timer.After.
function S.CancelRebuild(state)
    state.pending = nil
    if state.timer then
        state.timer:Cancel()
        state.timer = nil
    end
end

function S.QueueRebuild(state, delay, rebuild)
    if state.pending then return end
    state.generation = (state.generation or 0) + 1
    local token = state.generation
    state.pending = token
    local function Run()
        if state.pending ~= token then return end
        state.pending, state.timer = nil, nil
        rebuild(state)
    end
    if C_Timer and C_Timer.NewTimer then
        state.timer = C_Timer.NewTimer(delay, Run)
    else
        S.After(delay, Run)
    end
end

function S.Register(frame, events)
    for i = 1, #events do
        pcall(frame.RegisterEvent, frame, events[i])
    end
end

-- Shared lightweight convenience wrappers so child addons never duplicate secret guards or chat-send probes.
function XiusCore:Hidden(value)
    return S.Hidden(value)
end

function XiusCore:SafeString(value, fallback)
    local s = S.Str(value)
    if s ~= nil then
        return s
    end
    return fallback
end

function XiusCore:SafeNumber(value, fallback)
    local n = S.Num(value)
    if n ~= nil then
        return n
    end
    return fallback
end

function XiusCore:SafeBool(value)
    if S.Hidden(value) then
        return false
    end
    return value and true or false
end

function XiusCore:SendChat(msg, channel, target)
    local text = S.Str(msg)
    if not text then
        return false
    end
    local ch = S.Str(channel) or "SAY"
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        local ok = pcall(C_ChatInfo.SendChatMessage, text, ch, nil, target)
        if ok then
            return true
        end
    end
    local legacy = _G.SendChatMessage
    if type(legacy) == "function" then
        return pcall(legacy, text, ch, nil, target) and true or false
    end
    return false
end

function S.Gap(current, cap)
    local gap = (cap or 0) - (current or 0)
    if gap < 0 then
        return 0
    end
    return gap
end

function S.ItemID(link)
    link = S.Str(link)
    if not link then
        return nil
    end
    return tonumber(link:match("item:(%d+)"))
end

function S.Clean(value)
    local text = S.Str(value)
    if not text then
        return nil
    end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|C%x%x%x%x%x%x%x%x", ""):gsub("|R", "")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then
        return nil
    end
    return text
end

function S.Merge(out, key, amount)
    amount = S.Num(amount)
    if type(key) ~= "string" or not amount or amount == 0 then
        return
    end
    out[key] = (out[key] or 0) + amount
end

function S.Alias(out, left, right)
    if out[left] == nil and out[right] ~= nil then
        out[left] = out[right]
    elseif out[right] == nil and out[left] ~= nil then
        out[right] = out[left]
    end
end

---------------------------------------------------------------------------
-- Service registry + callback bus (no frames)
---------------------------------------------------------------------------

function XiusCore:RegisterService(name, factoryFn)
    if type(name) ~= "string" or name == "" or type(factoryFn) ~= "function" then
        return false
    end
    self._serviceRegistry = self._serviceRegistry or {}
    local entry = self._serviceRegistry[name]
    if entry and type(entry.instance) == "table" then
        return false
    end
    self._serviceRegistry[name] = {
        factory = factoryFn,
        instance = nil,
    }
    return true
end

function XiusCore:UseService(name)
    local registry = self._serviceRegistry
    local entry = registry and registry[name]
    if not entry then
        return nil
    end
    if entry.instance == false then
        return nil
    end
    if type(entry.instance) == "table" then
        return entry.instance
    end
    if entry.busy then
        return nil
    end
    entry.busy = true
    local ok, inst = pcall(entry.factory)
    entry.busy = false
    if not ok or type(inst) ~= "table" then
        entry.instance = false
        if self.Print then
            self:Print("Service " .. name .. " did not start: " .. tostring(inst), true)
        end
        return nil
    end
    inst.name = name
    entry.instance = inst
    return inst
end

S.CALLBACK_PRODUCERS = {
    XIUS_INVENTORY_UPDATED = "InventoryCache",
    XIUS_GEAR_UPDATED = "InventoryCache",
    XIUS_SPEC_UPDATED = "SpecTracker",
    XIUS_ZONE_UPDATED = "ZoneBus",
    XIUS_PROFESSIONS_UPDATED = "ProfessionCache",
    XIUS_ROSTER_UPDATED = "RosterBus",
    XIUS_GUILD_ROSTER_UPDATED = "GuildRosterCache",
    XIUS_SPELLS_UPDATED = "SpellCache",
    XIUS_QUESTLOG_UPDATED = "QuestCache",
    XIUS_PLAYER_AURA_UPDATED = "AuraCache",
    XIUS_GROUP_AURA_UPDATED = "AuraCache",
    XIUS_UNIT_AURA_UPDATED = "AuraCache",
    XIUS_TARGET_CHANGED = "AuraCache",
    XIUS_COMBAT_ENTER = "CombatGate",
    XIUS_COMBAT_LEAVE = "CombatGate",
    XIUS_PLAYER_META_UPDATED = "PlayerMeta",
    XIUS_MONEY_UPDATED = "MoneyBus",
    XIUS_COMBAT_FEED = "CombatFeed",
}

function XiusCore:RegisterCallback(event, owner, fn)
    if type(event) ~= "string" or event == "" or owner == nil or type(fn) ~= "function" then
        return false
    end
    -- Auto-boot the lazy producer service so subscribers never miss invalidation callbacks.
    local producer = S.CALLBACK_PRODUCERS[event]
    if producer and self.UseService then
        self:UseService(producer)
    end
    self._callbacks = self._callbacks or {}
    local bucket = self._callbacks[event]
    if not bucket then
        bucket = {}
        self._callbacks[event] = bucket
        if event == "XIUS_GROUP_AURA_UPDATED" then
            local aura = self:UseService("AuraCache")
            if aura then aura:EnableGroupAuras(bucket) end
        end
    end
    for i = 1, #bucket do
        if bucket[i].owner == owner then
            bucket[i].fn = fn
            bucket[i].broke = nil
            return true
        end
    end
    bucket[#bucket + 1] = { owner = owner, fn = fn }
    return true
end

function XiusCore:UnregisterCallback(event, owner)
    local bucket = self._callbacks and self._callbacks[event]
    if not bucket then
        return
    end
    for i = #bucket, 1, -1 do
        if bucket[i].owner == owner then
            remove(bucket, i)
        end
    end
    if #bucket == 0 then
        self._callbacks[event] = nil
        if event == "XIUS_GROUP_AURA_UPDATED" then
            local aura = self:UseService("AuraCache")
            if aura then aura:DisableGroupAuras(bucket) end
        end
    end
end

function XiusCore:FireCallback(event, ...)
    local bucket = self._callbacks and self._callbacks[event]
    if not bucket then
        return
    end
    -- A nested dispatch borrows its own buffer; subscriber changes affect
    -- later dispatches without shifting the current iteration.
    local pool = S.callbackBuffers
    if not pool then pool = {}; S.callbackBuffers = pool end
    local copy = remove(pool) or {}
    for i = 1, #bucket do
        copy[i] = bucket[i]
    end
    for i = 1, #copy do
        local row = copy[i]
        if row.fn then
            local ok, err = pcall(row.fn, row.owner, ...)
            if not ok and not row.broke then
                row.broke = true
                if self.Print then
                    self:Print(tostring(event) .. ": " .. tostring(err), true)
                end
            end
        end
    end
    S.Wipe(copy)
    pool[#pool + 1] = copy
end

---------------------------------------------------------------------------
-- ItemScanner — tooltip + C_Item.GetItemStats, cached by item link
---------------------------------------------------------------------------

function S.EnsureLabels()
    if S.statLabels then
        return S.statLabels
    end
    local keys = {
        "ITEM_MOD_STRENGTH_SHORT",
        "ITEM_MOD_AGILITY_SHORT",
        "ITEM_MOD_STAMINA_SHORT",
        "ITEM_MOD_INTELLECT_SHORT",
        "ITEM_MOD_SPIRIT_SHORT",
        "ITEM_MOD_ATTACK_POWER_SHORT",
        "ITEM_MOD_MELEE_ATTACK_POWER_SHORT",
        "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
        "ITEM_MOD_FERAL_ATTACK_POWER_SHORT",
        "ITEM_MOD_SPELL_POWER_SHORT",
        "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
        "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
        "ITEM_MOD_CRIT_RATING_SHORT",
        "ITEM_MOD_HIT_RATING_SHORT",
        "ITEM_MOD_HASTE_RATING_SHORT",
        "ITEM_MOD_EXPERTISE_RATING_SHORT",
        "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
        "ITEM_MOD_DODGE_RATING_SHORT",
        "ITEM_MOD_PARRY_RATING_SHORT",
        "ITEM_MOD_BLOCK_RATING_SHORT",
        "ITEM_MOD_BLOCK_VALUE_SHORT",
        "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT",
        "ITEM_MOD_SPELL_PENETRATION_SHORT",
        "ITEM_MOD_MANA_REGENERATION_SHORT",
        "ITEM_MOD_POWER_REGEN0_SHORT",
        "ITEM_MOD_HEALTH_REGEN",
        "ITEM_MOD_HEALTH_SHORT",
        "ITEM_MOD_MANA_SHORT",
        "ITEM_MOD_EXTRA_ARMOR_SHORT",
        "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
        "RESISTANCE0_NAME",
        "RESISTANCE1_NAME",
        "RESISTANCE2_NAME",
        "RESISTANCE3_NAME",
        "RESISTANCE4_NAME",
        "RESISTANCE5_NAME",
        "RESISTANCE6_NAME",
    }
    local map = {}
    for i = 1, #keys do
        local key = keys[i]
        local label = S.Str(_G[key])
        if label then
            local lower = label:lower()
            map[lower] = key
            map[lower:gsub(":%s*$", "")] = key
        end
    end
    if not map.armor then map.armor = "RESISTANCE0_NAME" end
    if not map.strength then map.strength = "ITEM_MOD_STRENGTH_SHORT" end
    if not map.agility then map.agility = "ITEM_MOD_AGILITY_SHORT" end
    if not map.stamina then map.stamina = "ITEM_MOD_STAMINA_SHORT" end
    if not map.intellect then map.intellect = "ITEM_MOD_INTELLECT_SHORT" end
    if not map.spirit then map.spirit = "ITEM_MOD_SPIRIT_SHORT" end
    if not map["attack power"] then map["attack power"] = "ITEM_MOD_ATTACK_POWER_SHORT" end
    if not map["feral attack power"] then map["feral attack power"] = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" end
    if not map["spell power"] then map["spell power"] = "ITEM_MOD_SPELL_POWER_SHORT" end
    if not map["shadow resistance"] then map["shadow resistance"] = "RESISTANCE5_NAME" end
    if not map["fire resistance"] then map["fire resistance"] = "RESISTANCE2_NAME" end
    if not map["nature resistance"] then map["nature resistance"] = "RESISTANCE3_NAME" end
    if not map["frost resistance"] then map["frost resistance"] = "RESISTANCE4_NAME" end
    if not map["arcane resistance"] then map["arcane resistance"] = "RESISTANCE6_NAME" end
    if not map["holy resistance"] then map["holy resistance"] = "RESISTANCE1_NAME" end
    S.statLabels = map
    return map
end

function S.EnsureRules()
    if S.greenRules then
        return S.greenRules
    end
    local HP5 = "ITEM_MOD_HEALTH_REGEN"
    local MP5 = "ITEM_MOD_POWER_REGEN0_SHORT"
    local AP = "ITEM_MOD_ATTACK_POWER_SHORT"
    local FAP = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT"
    local SP = "ITEM_MOD_SPELL_POWER_SHORT"
    local SPDMG = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"
    local HEAL = "ITEM_MOD_SPELL_HEALING_DONE_SHORT"
    local DEF = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"
    local BLOCKVAL = "ITEM_MOD_BLOCK_VALUE_SHORT"
    local HIT = "XIUS_HIT_PCT"
    local CRIT = "XIUS_CRIT_PCT"
    local SPELLHIT = "XIUS_SPELL_HIT_PCT"
    local SPELLCRIT = "XIUS_SPELL_CRIT_PCT"
    local HASTE = "XIUS_HASTE_PCT"
    local DODGE = "XIUS_DODGE_PCT"
    local PARRY = "XIUS_PARRY_PCT"
    local BLOCK = "XIUS_BLOCK_PCT"
    local THORNS = "XIUS_THORNS"
    local MOVE = "XIUS_MOVEMENT_SPEED"
    local PROC = "XIUS_PROC_DAMAGE"
    S.greenRules = {
        { "(%d+) health.-every 5", HP5 },
        { "(%d+) health.-per 5", HP5 },
        { "(%d+) mana.-every 5", MP5 },
        { "(%d+) mana.-per 5", MP5 },
        { "increases attack power by (%d+)", AP },
        { "increases your attack power by (%d+)", AP },
        { "%+(%d+) attack power", AP },
        { "increases feral attack power by (%d+)", FAP },
        { "increases your feral attack power by (%d+)", FAP },
        { "increases damage and healing done by magical spells and effects by up to (%d+)", SP, "both" },
        { "improves your spell power by (%d+)", SP },
        { "increases healing done by spells and effects by up to (%d+)", HEAL },
        { "increases damage done by .- spells and effects by up to (%d+)", SPDMG },
        { "increases spell damage by up to (%d+)", SPDMG },
        { "improves your chance to hit by (%d+)%%", HIT },
        { "increases your chance to hit by (%d+)%%", HIT },
        { "improves your chance to get a critical strike by (%d+)%%", CRIT },
        { "increases your critical strike chance by (%d+)%%", CRIT },
        { "improves your chance to hit with spells by (%d+)%%", SPELLHIT },
        { "improves your chance to get a critical strike with spells by (%d+)%%", SPELLCRIT },
        { "increases your attack speed by (%d+)%%", HASTE },
        { "increases your haste by (%d+)%%", HASTE },
        { "increases your hit rating by (%d+)", "ITEM_MOD_HIT_RATING_SHORT" },
        { "increases your critical strike rating by (%d+)", "ITEM_MOD_CRIT_RATING_SHORT" },
        { "increases your haste rating by (%d+)", "ITEM_MOD_HASTE_RATING_SHORT" },
        { "increases your expertise rating by (%d+)", "ITEM_MOD_EXPERTISE_RATING_SHORT" },
        { "increases expertise rating by (%d+)", "ITEM_MOD_EXPERTISE_RATING_SHORT" },
        { "increased defense %+(%d+)", DEF },
        { "increases defense by (%d+)", DEF },
        { "increases your defense skill by (%d+)", DEF },
        { "increases your chance to dodge an attack by (%d+)%%", DODGE },
        { "increases your chance to parry an attack by (%d+)%%", PARRY },
        { "increases your chance to block attacks with a shield by (%d+)%%", BLOCK },
        { "increases the block value of your shield by (%d+)", BLOCKVAL },
        { "increases your dodge rating by (%d+)", "ITEM_MOD_DODGE_RATING_SHORT" },
        { "increases your parry rating by (%d+)", "ITEM_MOD_PARRY_RATING_SHORT" },
        { "increases your block rating by (%d+)", "ITEM_MOD_BLOCK_RATING_SHORT" },
        { "causes (%d+) .- damage to .+attacker", THORNS },
        { "causes (%d+) damage to attacker", THORNS },
        { "inflicts (%d+) .- damage to anyone who strikes you", THORNS },
        { "deals (%d+) .- damage to attackers", THORNS },
        { "%+(%d+) fire resistance", "RESISTANCE2_NAME" },
        { "%+(%d+) frost resistance", "RESISTANCE4_NAME" },
        { "%+(%d+) nature resistance", "RESISTANCE3_NAME" },
        { "%+(%d+) shadow resistance", "RESISTANCE5_NAME" },
        { "%+(%d+) arcane resistance", "RESISTANCE6_NAME" },
        { "%+(%d+) holy resistance", "RESISTANCE1_NAME" },
        { "increases your fire resistance by (%d+)", "RESISTANCE2_NAME" },
        { "increases your frost resistance by (%d+)", "RESISTANCE4_NAME" },
        { "increases your nature resistance by (%d+)", "RESISTANCE3_NAME" },
        { "increases your shadow resistance by (%d+)", "RESISTANCE5_NAME" },
        { "increases your arcane resistance by (%d+)", "RESISTANCE6_NAME" },
        { "increases your holy resistance by (%d+)", "RESISTANCE1_NAME" },
        { "increases movement speed by (%d+)%%", MOVE },
        { "increases your movement speed by (%d+)%%", MOVE },
        { "run speed increased by (%d+)%%", MOVE },
        { "blasts a target for (%d+)", PROC },
        { "blasts .+ for (%d+)", PROC },
        { "inflicts (%d+) to (%d+) .- damage", PROC, "range" },
        { "for (%d+) to (%d+) .- damage", PROC, "range" },
        { "deals (%d+) to (%d+) .- damage", PROC, "range" },
        { "inflicts (%d+) .- damage", PROC },
        { "deals (%d+) .- damage", PROC },
        { "strikes for (%d+)", PROC },
    }
    return S.greenRules
end

function S.ApplyGreen(out, body)
    local rules = S.EnsureRules()
    -- Thorns lines also contain "deals/inflicts N damage". Don't count them as procs.
    local skipProc = body:find("attacker", 1, true) or body:find("strikes you", 1, true)
    for i = 1, #rules do
        local rule = rules[i]
        local pattern, key, mode = rule[1], rule[2], rule[3]
        if skipProc and key == "XIUS_PROC_DAMAGE" then
            -- Reflect/thorns text, not a chance-on-hit proc.
        elseif mode == "range" then
            for loText, hiText in body:gmatch(pattern) do
                local lo = tonumber(loText)
                local hi = tonumber(hiText)
                if lo and hi then
                    S.Merge(out, key, (lo + hi) * 0.5)
                end
            end
        elseif mode == "both" then
            for amount in body:gmatch(pattern) do
                local n = tonumber(amount)
                if n then
                    S.Merge(out, "ITEM_MOD_SPELL_POWER_SHORT", n)
                    S.Merge(out, "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", n)
                    S.Merge(out, "ITEM_MOD_SPELL_HEALING_DONE_SHORT", n)
                end
            end
        else
            for amount in body:gmatch(pattern) do
                S.Merge(out, key, tonumber(amount))
            end
        end
    end
end

function S.ParseGreen(out, text)
    local lower = text:lower()
    local body
    if lower:sub(1, 6) == "equip:" then
        body = lower:gsub("^equip:%s*", "")
    elseif lower:sub(1, 14) == "chance on hit:" then
        body = lower:gsub("^chance on hit:%s*", "")
    elseif lower:sub(1, 4) == "use:" then
        body = lower:gsub("^use:%s*", "")
    else
        return false
    end
    body = body:gsub(";", " ")
    S.ApplyGreen(out, body)
    local labels = S.EnsureLabels()
    local amount, statName = body:match("%+(%d+)%.?%d*%s+([%a][%a%s]-)$")
    if amount and statName and labels[statName] then
        S.Merge(out, labels[statName], amount)
    end
    return true
end

function S.ParseWeapon(weapon, left, right)
    local found = false
    local function take(text, other)
        if not text then
            return
        end
        local lower = text:lower()
        local minD, maxD = text:match("(%d+)%s*%-%s*(%d+)%s+[Dd]amage")
        if minD and maxD then
            weapon.damageMin = tonumber(minD)
            weapon.damageMax = tonumber(maxD)
            found = true
        end
        local dps = lower:match("([%d%.]+)%s*damage per second")
        if dps then
            weapon.dps = tonumber(dps)
            found = true
        end
        local speed = lower:match("speed%s*([%d%.]+)")
        if not speed then
            speed = lower:match("([%d%.]+)%s*speed")
        end
        if speed then
            local n = tonumber(speed)
            if n and n >= 0.5 and n <= 5.5 then
                weapon.speed = n
                found = true
            end
        end
        if other and lower:find("speed", 1, true) then
            local n = tonumber(other) or tonumber(other:match("([%d%.]+)"))
            if n and n >= 0.5 and n <= 5.5 then
                weapon.speed = n
                found = true
            end
        end
    end
    take(left, right)
    take(right, left)
    return found
end

function S.ParseWhite(out, text, right)
    local labels = S.EnsureLabels()
    local lower = text:lower()
    local armorAmt = text:match("^(%d+)%s+[Aa]rmor$")
    if armorAmt then
        S.Merge(out, "RESISTANCE0_NAME", armorAmt)
        return
    end
    armorAmt = text:match("^[Aa]rmor%s+(%d+)$")
    if armorAmt then
        S.Merge(out, "RESISTANCE0_NAME", armorAmt)
        return
    end
    local amount, statName = text:match("^%+(%d+)%.?%d*%s+(.+)$")
    if not amount then
        amount, statName = text:match("^(%d+)%.?%d*%s+(.+)$")
    end
    if amount and statName then
        statName = statName:lower():gsub("%s+%b()", ""):gsub(":%s*$", ""):gsub("%s+$", "")
        if labels[statName] then
            S.Merge(out, labels[statName], amount)
            return
        end
    end
    if right then
        local rightAmt = right:match("^%+?([%d%.]+)%s*$")
        if rightAmt and labels[lower] then
            S.Merge(out, labels[lower], rightAmt)
        end
    end
end

function S.Absorb(out, weapon, left, right)
    left = S.Clean(left)
    right = S.Clean(right)
    if left and S.ParseGreen(out, left) then
        return
    end
    if S.ParseWeapon(weapon, left, right) then
        return
    end
    if left then
        S.ParseWhite(out, left, right)
    end
end

function S.ParseTip(data)
    local out = {}
    local weapon = {}
    if S.Hidden(data) then
        return out, weapon
    end
    local okData, dataKind = pcall(type, data)
    if not okData or dataKind ~= "table" then
        return out, weapon
    end
    local lines = data.lines
    if S.Hidden(lines) then
        return out, weapon
    end
    local okLines, linesKind = pcall(type, lines)
    if not okLines or linesKind ~= "table" then
        return out, weapon
    end
    local okCount, count = pcall(function()
        return #lines
    end)
    count = okCount and S.Num(count) or nil
    if not count or count < 1 then
        return out, weapon
    end
    for i = 1, count do
        local line = lines[i]
        if line and not S.Hidden(line) then
            local okLine, lineKind = pcall(type, line)
            if okLine and lineKind == "table" then
                -- leftText / rightText are Blizzard strings and may be secret.
                S.Absorb(out, weapon, line.leftText, line.rightText)
            end
        end
    end
    return out, weapon
end

function S.TooltipData(link, slot)
    if not C_TooltipInfo then
        return nil
    end
    if slot and C_TooltipInfo.GetInventoryItem then
        local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slot)
        if ok and type(data) == "table" then
            return data
        end
    end
    if link and C_TooltipInfo.GetHyperlink then
        local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
        if ok and type(data) == "table" then
            return data
        end
    end
    if link and C_TooltipInfo.GetItemByID then
        local id = S.ItemID(link)
        if id then
            local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
            if ok and type(data) == "table" then
                return data
            end
        end
    end
    return nil
end

function S.APIStats(link)
    link = S.Str(link)
    if not link or not (C_Item and C_Item.GetItemStats) then
        return nil
    end
    local ok, stats = pcall(C_Item.GetItemStats, link)
    if (not ok or type(stats) ~= "table") then
        local id = S.ItemID(link)
        if id then
            ok, stats = pcall(C_Item.GetItemStats, "item:" .. id)
        end
    end
    if not ok or type(stats) ~= "table" then
        return nil
    end
    local out = {}
    for name, amount in pairs(stats) do
        local key = S.Str(name)
        local n = S.Num(amount)
        if key and n and n ~= 0 then
            out[key] = n
        end
    end
    if not next(out) then
        return nil
    end
    return out
end

function S.Finish(link, out, weapon)
    local speed = weapon.speed
    local minD = weapon.damageMin
    local maxD = weapon.damageMax
    local dps = weapon.dps
    if (not dps) and speed and minD and maxD and speed > 0 then
        dps = ((minD + maxD) * 0.5) / speed
    end
    -- Tooltip speed/damage wins over C_Item.GetItemStats when both exist.
    if dps and dps > 0 then
        out["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = dps
    end
    local proc = out.XIUS_PROC_DAMAGE
    if proc and proc > 0 and not out.XIUS_PROC_DPS then
        local swing = speed or 2
        if swing < 1 then
            swing = 1
        end
        out.XIUS_PROC_DPS = (proc / swing) * 0.25
    end
    S.Alias(out, "ITEM_MOD_POWER_REGEN0_SHORT", "ITEM_MOD_MANA_REGENERATION_SHORT")
    return {
        link = link,
        itemID = S.ItemID(link),
        stats = out,
        armor = out.RESISTANCE0_NAME or 0,
        speed = speed,
        dps = dps,
        damageMin = minD,
        damageMax = maxD,
    }
end

function S.ScanLink(cache, link, slot)
    link = S.Str(link)
    if not link then
        return nil
    end
    local cached = cache[link]
    if type(cached) == "table" then
        return cached
    end
    local data = S.TooltipData(link, slot)
    local api = S.APIStats(link)
    local useful = false
    if data and not S.Hidden(data) then
        local okData, dataKind = pcall(type, data)
        local lines = okData and dataKind == "table" and data.lines or nil
        if lines and not S.Hidden(lines) then
            local okLines, linesKind = pcall(type, lines)
            local okCount, count = pcall(function()
                return #lines
            end)
            count = okCount and S.Num(count) or nil
            useful = okLines and linesKind == "table" and count ~= nil and count > 0
        end
    end
    -- A loading tooltip is not a result. Leave it uncached so the next read retries.
    -- A real result is dropped only when GET_ITEM_INFO_RECEIVED fires for that item.
    if not useful and not api then
        return nil
    end
    local out, weapon
    if data then
        out, weapon = S.ParseTip(data)
    else
        out, weapon = {}, {}
    end
    if api then
        for name, amount in pairs(api) do
            if out[name] == nil then
                out[name] = amount
            end
        end
    end
    local record = S.Finish(link, out, weapon)
    local count = (cache._count or 0) + 1
    if count > 512 then
        wipe(cache)
        count = 1
    end
    cache._count = count
    cache[link] = record
    return record
end

function S.EquipLink(slot)
    if ItemLocation and ItemLocation.CreateFromEquipmentSlot and C_Item and C_Item.GetItemLink and C_Item.DoesItemExist then
        local okLoc, loc = pcall(function()
            return ItemLocation:CreateFromEquipmentSlot(slot)
        end)
        if okLoc and loc then
            local okExists, exists = pcall(C_Item.DoesItemExist, loc)
            if okExists and exists then
                local ok, link = pcall(C_Item.GetItemLink, loc)
                link = ok and S.Str(link) or nil
                if link then
                    return link
                end
            end
        end
    end
    if GetInventoryItemLink then
        local ok, link = pcall(GetInventoryItemLink, "player", slot)
        return ok and S.Str(link) or nil
    end
    return nil
end

function S.ScanSlot(cache, slot)
    slot = S.Num(slot)
    if not slot then
        return nil
    end
    local link = S.EquipLink(slot)
    if not link then
        return nil
    end
    return S.ScanLink(cache, link, slot)
end

function S.InvalidateItem(cache, itemID)
    itemID = S.Num(itemID)
    if not itemID then
        return
    end
    itemID = floor(itemID)
    for key in pairs(cache) do
        if type(key) == "string" then
            local found = tonumber(key:match("item:(%d+)"))
            if found == itemID then
                cache[key] = nil
            end
        end
    end
end

function S.MakeItemScanner()
    local cache = {}
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, _, itemID)
        S.InvalidateItem(cache, itemID)
    end)
    pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
    return {
        frame = frame,
        Scan = function(_, link)
            return S.ScanLink(cache, link, nil)
        end,
        ScanSlot = function(_, slot)
            return S.ScanSlot(cache, slot)
        end,
        GetCached = function(_, link)
            local row = cache[S.Str(link) or ""]
            if type(row) == "table" then
                return row
            end
            return nil
        end,
        Invalidate = function(_, itemID)
            S.InvalidateItem(cache, itemID)
        end,
        Clear = function()
            S.Wipe(cache)
        end,
    }
end

---------------------------------------------------------------------------
-- InventoryCache — one debounced snapshot of gear, bags, and bank
---------------------------------------------------------------------------

function S.AddID(ids, seen, id)
    id = tonumber(id)
    if not id or seen[id] then
        return
    end
    seen[id] = true
    ids[#ids + 1] = id
end

function S.IsBankBagKey(key)
    return key:lower():find("bank", 1, true) ~= nil
end

function S.IsPlayerBagKey(key)
    if S.IsBankBagKey(key) then
        return false
    end
    local lower = key:lower()
    if lower == "backpack" then
        return true
    end
    if lower == "keyring" then
        return false
    end
    if lower:find("bag", 1, true) or lower:find("reagent", 1, true) then
        return true
    end
    return false
end

function S.BagIDs(kind)
    local ids = {}
    local seen = {}
    local enum = Enum and Enum.BagIndex
    if type(enum) == "table" then
        for key, id in pairs(enum) do
            if type(key) == "string" and type(id) == "number" then
                if kind == "bank" and S.IsBankBagKey(key) then
                    S.AddID(ids, seen, id)
                elseif kind == "bags" and S.IsPlayerBagKey(key) then
                    S.AddID(ids, seen, id)
                end
            end
        end
    end
    if #ids == 0 then
        if kind == "bags" then
            local n = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
            for i = 0, n do
                S.AddID(ids, seen, i)
            end
        else
            S.AddID(ids, seen, BANK_CONTAINER or -1)
            if REAGENTBANK_CONTAINER then
                S.AddID(ids, seen, REAGENTBANK_CONTAINER)
            end
            local bags = NUM_BAG_SLOTS or 4
            local banks = NUM_BANKBAGSLOTS or 7
            for i = 1, banks do
                S.AddID(ids, seen, bags + i)
            end
        end
    end
    sort(ids)
    return ids
end

function S.NumSlots(bag)
    if not (C_Container and C_Container.GetContainerNumSlots) then
        return 0
    end
    local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
    if not ok then
        return 0
    end
    return S.Num(n) or 0
end

function S.BagLink(bag, slot)
    if not (C_Container and C_Container.GetContainerItemLink) then
        return nil
    end
    local ok, link = pcall(C_Container.GetContainerItemLink, bag, slot)
    if not ok then
        return nil
    end
    return S.Str(link)
end

function S.BagCount(bag, slot)
    if not (C_Container and C_Container.GetContainerItemInfo) then
        return 1
    end
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if ok and not S.Hidden(info) and type(info) == "table" then
        return S.Num(info.stackCount) or 1
    end
    return 1
end

function S.IndexRow(index, row)
    local id = row and row.itemID
    if not id then
        return
    end
    local list = index[id]
    if not list then
        list = {}
        index[id] = list
    end
    list[#list + 1] = row
end

function S.IndexList(index, rows)
    for i = 1, #rows do
        S.IndexRow(index, rows[i])
    end
end

function S.SlotInfo(bag, slot, row)
    local link, count, itemID, quality, locked, noValue
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and not S.Hidden(info) then
            link = S.Str(info.hyperlink)
            count = S.Num(info.stackCount) or 1
            itemID = S.Num(info.itemID)
            quality = S.Num(info.quality)
            locked = S.Hidden(info.isLocked) or (info.isLocked and true or false)
            noValue = S.Hidden(info.hasNoValue) or (info.hasNoValue and true or false)
        end
    end
    if not link then
        link = S.BagLink(bag, slot)
    end
    if not link then
        return nil
    end
    itemID = itemID or S.ItemID(link)
    if quality == nil and itemID and C_Item and C_Item.GetItemQualityByID then
        local ok, value = pcall(C_Item.GetItemQualityByID, itemID)
        if ok then
            quality = S.Num(value)
        end
    end
    count = count or S.BagCount(bag, slot)
    local changed = not row or row.bag ~= bag or row.slot ~= slot or row.itemID ~= itemID
        or row.link ~= link or row.count ~= count
    row = row or {}
    S.Wipe(row)
    row.bag, row.slot, row.itemID = bag, slot, itemID
    row.link, row.count, row.quality = link, count, quality
    row.locked, row.noValue = locked and true or false, noValue and true or false
    return row, changed
end

function S.ReadContainer(ids, where, rows, pool)
    local readable, changed, count, previous = false, false, 0, #rows
    for i = 1, #ids do
        local bag = ids[i]
        local n = S.NumSlots(bag)
        if n > 0 then
            readable = true
            for slot = 1, n do
                local info, different = S.SlotInfo(bag, slot, pool[count + 1])
                if info then
                    count = count + 1
                    info.where = where
                    rows[count], pool[count] = info, info
                    changed = changed or different
                end
            end
        end
    end
    -- Closing the bank must not erase its last readable snapshot.
    if readable or where == "bag" then
        changed = changed or count ~= previous
        for i = #rows, count + 1, -1 do rows[i] = nil end
    end
    return changed, readable
end

function S.InvRebuild(state)
    S.CancelRebuild(state)
    state.combatDirty = nil
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    local snap = state.snap or { equipped = {}, bags = {}, bank = {}, index = {}, bagRevision = 0 }
    local index = snap.index
    for _, list in pairs(index) do S.Wipe(list) end
    local gearChanged = not state.snap
    for slot = 1, 19 do
        local link = S.EquipLink(slot)
        local row = snap.equipped[slot] or {}
        if row.link ~= link then gearChanged = true end
        row.where, row.slot, row.link, row.itemID = "equip", slot, link, S.ItemID(link)
        snap.equipped[slot] = row
        S.IndexRow(index, row)
    end
    local bagsChanged = S.ReadContainer(state.bagIDs, "bag", snap.bags, state.bagPool)
    local bankChanged, readable = S.ReadContainer(state.bankIDs, "bank", snap.bank, state.bankPool)
    S.IndexList(index, snap.bags)
    S.IndexList(index, snap.bank)
    for id, list in pairs(index) do
        if #list == 0 then index[id] = nil end
    end
    if bagsChanged then snap.bagRevision = snap.bagRevision + 1 end
    snap.revision = snap.bagRevision
    snap.bankOpen = state.bankOpen
    snap.bankSeen = state.bankSeen or readable
    state.bankSeen = snap.bankSeen
    snap.time = (GetTime and GetTime()) or 0
    local changed = gearChanged or bagsChanged or bankChanged
    state.snap = snap
    state.rebuilding = false
    if changed then
        XiusCore:FireCallback("XIUS_INVENTORY_UPDATED", snap)
    end
    if gearChanged then
        XiusCore:FireCallback("XIUS_GEAR_UPDATED", snap)
    end
    if state.again then
        state.again = false
        S.InvSchedule(state)
    end
end

function S.InvSchedule(state)
    if state.pending then
        return
    end
    if S.CombatLockdown and S.CombatLockdown() then
        state.combatDirty = true
        return
    end
    S.QueueRebuild(state, 0.15, S.InvRebuild)
end

function S.InvOnEvent(state, event, unit)
    if event == "PLAYER_REGEN_ENABLED" then
        if state.combatDirty then
            state.combatDirty = nil
            S.InvSchedule(state)
        end
        return
    end
    if event == "UNIT_INVENTORY_CHANGED" then
        local u = S.Str(unit)
        if u and u ~= "player" then
            return
        end
    end
    if event == "BANKFRAME_OPENED" then
        state.bankOpen = true
        state.bankSeen = true
    elseif event == "BANKFRAME_CLOSED" then
        state.bankOpen = false
    end
    S.InvSchedule(state)
end

function S.MakeInventory()
    local state = {
        pending = false,
        snap = nil,
        bagIDs = S.BagIDs("bags"), bankIDs = S.BagIDs("bank"),
        bagPool = {}, bankPool = {},
        bankOpen = false,
        bankSeen = false,
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function(_, event, unit)
        S.InvOnEvent(state, event, unit)
    end)
    S.Register(state.frame, {
        "PLAYER_EQUIPMENT_CHANGED",
        "BAG_UPDATE_DELAYED",
        "BANKFRAME_OPENED",
        "BANKFRAME_CLOSED",
        "PLAYER_ENTERING_WORLD",
        "PLAYER_REGEN_ENABLED",
    })
    if state.frame.RegisterUnitEvent then
        pcall(state.frame.RegisterUnitEvent, state.frame, "UNIT_INVENTORY_CHANGED", "player")
    else
        pcall(state.frame.RegisterEvent, state.frame, "UNIT_INVENTORY_CHANGED")
    end
    S.InvSchedule(state)
    return {
        frame = state.frame,
        GetSnapshot = function()
            if not state.snap then
                S.InvRebuild(state)
            end
            return state.snap
        end,
        GetBagRevision = function()
            if not state.snap then S.InvRebuild(state) end
            return state.snap and state.snap.bagRevision or 0
        end,
        Refresh = function()
            S.InvRebuild(state)
            return state.snap
        end,
        Find = function(_, itemID)
            if not state.snap then
                S.InvRebuild(state)
            end
            itemID = S.Num(itemID)
            if not itemID or not state.snap or not state.snap.index then
                return nil
            end
            return state.snap.index[itemID]
        end,
        GetBagCount = function(_, itemID)
            if not state.snap then
                S.InvRebuild(state)
            end
            itemID = S.Num(itemID)
            if not itemID or not state.snap or not state.snap.index then
                return 0
            end
            local list = state.snap.index[itemID]
            if type(list) ~= "table" then
                return 0
            end
            local total = 0
            for i = 1, #list do
                local row = list[i]
                if row and row.where == "bag" then
                    total = total + (S.Num(row.count) or 1)
                end
            end
            return total
        end,
        HasWeaponInSlot = function(_, slotID)
            if not state.snap then
                S.InvRebuild(state)
            end
            slotID = S.Num(slotID)
            local eq = slotID and state.snap and state.snap.equipped and state.snap.equipped[slotID]
            local itemID = eq and S.Num(eq.itemID)
            if not itemID then
                return false, nil
            end
            if C_Item and C_Item.GetItemInfoInstant then
                local ok, _, _, _, _, _, classID, subClassID = pcall(C_Item.GetItemInfoInstant, itemID)
                if ok and S.Num(classID) == 2 then
                    return true, S.Num(subClassID)
                end
            end
            return false, nil
        end,
    }
end

---------------------------------------------------------------------------
-- SpecTracker — class, spec, level, faction, live rating caps
---------------------------------------------------------------------------

function S.RatingConst(globalName, names, fallback)
    local n = S.Num(_G[globalName])
    if n then
        return n
    end
    local enum = Enum and Enum.CombatRating
    if type(enum) == "table" then
        for i = 1, #names do
            n = S.Num(enum[names[i]])
            if n then
                return n
            end
        end
    end
    return fallback
end

function S.ReadRatings()
    local defense, hitPct, expertisePct = 0, 0, 0
    local defenseRating, hitRating, expertiseRating = 0, 0, 0
    local crDef = S.RatingConst("CR_DEFENSE_SKILL", { "DefenseSkill", "Defense" }, 2)
    local crHit = S.RatingConst("CR_HIT_MELEE", { "HitMelee" }, 6)
    local crExp = S.RatingConst("CR_EXPERTISE", { "Expertise" }, 24)

    if GetCombatRating then
        local ok, value = pcall(GetCombatRating, crDef)
        if ok then
            defenseRating = S.Num(value) or 0
        end
        ok, value = pcall(GetCombatRating, crHit)
        if ok then
            hitRating = S.Num(value) or 0
        end
        ok, value = pcall(GetCombatRating, crExp)
        if ok then
            expertiseRating = S.Num(value) or 0
        end
    end

    if UnitDefense then
        local ok, base, modifier = pcall(UnitDefense, "player")
        if ok then
            defense = (S.Num(base) or 0) + (S.Num(modifier) or 0)
        end
    end
    if defense <= 0 and GetCombatRatingBonus then
        local ok, bonus = pcall(GetCombatRatingBonus, crDef)
        local level = (UnitLevel and S.Num(UnitLevel("player"))) or 70
        if ok then
            defense = (level * 5) + (S.Num(bonus) or 0)
        end
    end

    -- Forever: GetHitModifier is talent/buff hit. Rating bonus is separate.
    if GetHitModifier then
        local ok, value = pcall(GetHitModifier)
        if ok then
            hitPct = S.Num(value) or 0
        end
    end
    if GetCombatRatingBonus then
        local ok, bonus = pcall(GetCombatRatingBonus, crHit)
        if ok then
            hitPct = hitPct + (S.Num(bonus) or 0)
        end
    end

    if GetExpertise then
        local ok, primary, secondary = pcall(GetExpertise)
        if ok then
            local expertise = S.Num(primary) or 0
            if expertise > 40 then
                expertise = expertise / S.CAPS.expPerPct
            end
            expertisePct = expertise
            local offhand = S.Num(secondary)
            if offhand and offhand > expertisePct then
                if offhand > 40 then
                    offhand = offhand / S.CAPS.expPerPct
                end
                expertisePct = offhand
            end
        end
    elseif GetCombatRatingBonus then
        local ok, bonus = pcall(GetCombatRatingBonus, crExp)
        if ok then
            expertisePct = S.Num(bonus) or 0
        end
    end

    return defense, hitPct, expertisePct, defenseRating, hitRating, expertiseRating
end

-- Live hit percents for melee, ranged, and spell. Rating bonus plus talent/buff modifiers.
-- Missing APIs fall back to the last successful read, then to 0.
S._hitLive = S._hitLive or { melee = 0, ranged = 0, spell = 0, ok = false }

function S.HitRatingPerPercent(kind)
    local crMelee = S.RatingConst("CR_HIT_MELEE", { "HitMelee" }, 6)
    local crRanged = S.RatingConst("CR_HIT_RANGED", { "HitRanged" }, 7)
    local crSpell = S.RatingConst("CR_HIT_SPELL", { "HitSpell" }, 8)
    local cr = crMelee
    if kind == "ranged" then
        cr = crRanged
    elseif kind == "spell" then
        cr = crSpell
    end
    if GetCombatRating and GetCombatRatingBonus then
        local okR, rating = pcall(GetCombatRating, cr)
        local okB, bonus = pcall(GetCombatRatingBonus, cr)
        rating = okR and S.Num(rating) or nil
        bonus = okB and S.Num(bonus) or nil
        if rating and bonus and bonus > 0.05 and rating > 0 then
            return rating / bonus
        end
    end
    return 10
end

function S.ReadHitPercents()
    local live = S._hitLive
    local melee, ranged, spell = 0, 0, 0
    local got = false
    local crMelee = S.RatingConst("CR_HIT_MELEE", { "HitMelee" }, 6)
    local crRanged = S.RatingConst("CR_HIT_RANGED", { "HitRanged" }, 7)
    local crSpell = S.RatingConst("CR_HIT_SPELL", { "HitSpell" }, 8)

    if GetHitModifier then
        local ok, value = pcall(GetHitModifier)
        local n = ok and S.Num(value) or nil
        if n then
            melee = melee + n
            got = true
        end
    end
    if GetRangedHitModifier then
        local ok, value = pcall(GetRangedHitModifier)
        local n = ok and S.Num(value) or nil
        if n then
            ranged = ranged + n
            got = true
        end
    elseif GetHitModifier then
        ranged = melee
    end
    if GetSpellHitModifier then
        local ok, value = pcall(GetSpellHitModifier)
        local n = ok and S.Num(value) or nil
        if n then
            spell = spell + n
            got = true
        end
    end
    if GetCombatRatingBonus then
        local ok, bonus = pcall(GetCombatRatingBonus, crMelee)
        local n = ok and S.Num(bonus) or nil
        if n then
            melee = melee + n
            got = true
        end
        ok, bonus = pcall(GetCombatRatingBonus, crRanged)
        n = ok and S.Num(bonus) or nil
        if n then
            ranged = ranged + n
            got = true
        end
        ok, bonus = pcall(GetCombatRatingBonus, crSpell)
        n = ok and S.Num(bonus) or nil
        if n then
            spell = spell + n
            got = true
        end
    end
    if got then
        live.melee, live.ranged, live.spell, live.ok = melee, ranged, spell, true
    end
    return live.melee, live.ranged, live.spell, live.ok
end

function S.HitCapForRole(role)
    if role == "caster" or role == "healer" then
        return "spell", 16
    end
    if role == "hunter" then
        return "ranged", 8
    end
    return "melee", 8
end

-- Portion of an item's hit that still counts, in the same units GetItemStats returned.
-- livePct already includes the equipped piece. equippedAmount is removed so the
-- comparison starts from hit without that slot.
function S.UsefulHitAmount(itemAmount, equippedAmount, livePct, capPct, ratingPerPct)
    itemAmount = S.Num(itemAmount) or 0
    equippedAmount = S.Num(equippedAmount) or 0
    livePct = S.Num(livePct) or 0
    capPct = S.Num(capPct) or 8
    ratingPerPct = S.Num(ratingPerPct) or 10
    if ratingPerPct <= 0 then
        ratingPerPct = 10
    end
    if itemAmount <= 0 then
        return 0
    end
    local itemIsRating = itemAmount > 25
    local eqIsRating = equippedAmount > 25
    local itemPct = itemIsRating and (itemAmount / ratingPerPct) or itemAmount
    local eqPct = eqIsRating and (equippedAmount / ratingPerPct) or equippedAmount
    local base = livePct - eqPct
    if base < 0 then
        base = 0
    end
    local room = capPct - base
    if room <= 0 then
        return 0
    end
    local usefulPct = itemPct
    if usefulPct > room then
        usefulPct = room
    end
    if itemIsRating then
        return usefulPct * ratingPerPct
    end
    return usefulPct
end

function S.ReadRetailSpec()
    local getter = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
    if type(getter) ~= "function" then
        getter = GetSpecialization
    end
    local infoFn = C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo
    if type(infoFn) ~= "function" then
        infoFn = GetSpecializationInfo
    end
    if type(getter) ~= "function" or type(infoFn) ~= "function" then
        return nil
    end
    local ok, index = pcall(getter)
    index = ok and S.Num(index) or nil
    if not index or index < 1 then
        return nil
    end
    local okInfo, id, name, _, _, role = pcall(infoFn, index)
    if not okInfo then
        return nil
    end
    name = S.Str(name)
    if not name and not S.Num(id) then
        return nil
    end
    return {
        index = index,
        id = S.Num(id),
        name = name,
        role = S.Str(role),
        source = "specialization",
    }
end

function S.ReadTraitSpec()
    if not (C_ClassTalents and C_Traits and C_ClassTalents.GetActiveConfigID and C_Traits.GetConfigInfo) then
        return nil
    end
    local okCfg, config = pcall(C_ClassTalents.GetActiveConfigID)
    if not okCfg or type(config) ~= "number" then
        return nil
    end
    local okInfo, info = pcall(C_Traits.GetConfigInfo, config)
    local tree = type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs[1] or nil
    if type(tree) ~= "number" or not C_Traits.GetGroupDisplayInfoByTreeID then
        return nil
    end
    local okGroups, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, tree)
    if not okGroups or type(groups) ~= "table" or #groups == 0 then
        return nil
    end
    local order = {}
    local ids = {}
    for i = 1, #groups do
        order[i] = groups[i]
        ids[i] = groups[i].groupID
    end
    sort(order, function(a, b)
        local aIndex = a.orderIndex or 0
        local bIndex = b.orderIndex or 0
        if aIndex ~= bIndex then
            return aIndex < bIndex
        end
        return (a.groupID or 0) < (b.groupID or 0)
    end)
    local spent = {}
    if C_Traits.GetGroupCurrencyInfo then
        local okCur, currencies = pcall(C_Traits.GetGroupCurrencyInfo, config, ids)
        if okCur and type(currencies) == "table" then
            for i = 1, #currencies do
                local counted = currencies[i]
                if type(counted) == "table" then
                    local currency = type(counted.currencyInfos) == "table" and counted.currencyInfos[1] or nil
                    local points = type(currency) == "table" and S.Num(currency.spent) or nil
                    if points and counted.traitNodeGroupID then
                        spent[counted.traitNodeGroupID] = points
                    end
                end
            end
        end
    end
    local best, most, name, index
    most = 0
    for place = 1, #order do
        local points = spent[order[place].groupID] or 0
        if points > most then
            most = points
            best = order[place]
            name = S.Str(order[place].displayName)
            index = place
        end
    end
    if not best or most < 1 then
        return nil
    end
    return {
        index = index,
        id = best.groupID,
        name = name,
        points = most,
        source = "traits",
    }
end

function S.ReadTalentSpec()
    -- Forever talent tabs. Used only when retail spec APIs return nothing.
    if type(GetNumTalentTabs) ~= "function" or type(GetTalentTabInfo) ~= "function" then
        return nil
    end
    local okTabs, numTabs = pcall(GetNumTalentTabs)
    numTabs = okTabs and S.Num(numTabs) or nil
    if not numTabs or numTabs < 1 then
        return nil
    end
    local bestPlace, bestPoints, bestName
    bestPoints = -1
    for i = 1, numTabs do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
        if ok and not S.Hidden(a) then
            local name, points
            if type(c) == "number" then
                name, points = a, c
            elseif type(e) == "number" then
                name, points = b, e
            elseif type(b) == "number" then
                name, points = a, b
            else
                name, points = a, c
            end
            points = S.Num(points) or 0
            name = S.Str(name)
            if points > bestPoints then
                bestPoints = points
                bestPlace = i
                bestName = name
            end
        end
    end
    if not bestPlace or bestPoints < 1 then
        return nil
    end
    return {
        index = bestPlace,
        name = bestName,
        points = bestPoints,
        tabs = numTabs,
        source = "talents",
    }
end

function S.ReadSpecIdentity()
    local spec = S.ReadRetailSpec()
    if spec then
        return spec
    end
    spec = S.ReadTraitSpec()
    if spec then
        return spec
    end
    return S.ReadTalentSpec()
end

function S.BuildSpec()
    local snap = {
        defense = {},
        hit = {},
        expertise = {},
    }
    if UnitClass then
        local ok, localized, file, classID = pcall(UnitClass, "player")
        if ok then
            snap.className = S.Str(localized)
            snap.class = S.Str(file)
            snap.classID = S.Num(classID)
        end
    end
    snap.level = (UnitLevel and S.Num(UnitLevel("player"))) or 0
    if UnitFactionGroup then
        local ok, english, localized = pcall(UnitFactionGroup, "player")
        if ok then
            snap.faction = S.Str(english)
            snap.factionName = S.Str(localized)
        end
    end
    if GetShapeshiftForm then
        local ok, form = pcall(GetShapeshiftForm)
        if ok then
            snap.form = S.Num(form) or 0
        end
    end
    snap.spec = S.ReadSpecIdentity()
    local defense, hitPct, expertisePct, defenseRating, hitRating, expertiseRating = S.ReadRatings()
    local caps = S.CAPS
    snap.defense.current = defense
    snap.defense.cap = caps.defense
    snap.defense.gap = S.Gap(defense, caps.defense)
    snap.defense.rating = defenseRating
    snap.hit.current = hitPct
    snap.hit.cap = caps.hit
    snap.hit.gap = S.Gap(hitPct, caps.hit)
    snap.hit.rating = hitRating
    snap.expertise.current = expertisePct
    snap.expertise.soft = caps.expertiseSoft
    snap.expertise.hard = caps.expertiseHard
    snap.expertise.gapSoft = S.Gap(expertisePct, caps.expertiseSoft)
    snap.expertise.gapHard = S.Gap(expertisePct, caps.expertiseHard)
    snap.expertise.rating = expertiseRating
    return snap
end

function S.SpecKey(snap)
    local spec = snap.spec
    return format(
        "%s|%s|%s|%s|%s|%d|%.2f|%.2f|%s",
        snap.class or "",
        spec and (spec.name or "") or "",
        spec and tostring(spec.index or 0) or "0",
        tostring(snap.level or 0),
        snap.faction or "",
        floor((snap.defense and snap.defense.current) or 0),
        (snap.hit and snap.hit.current) or 0,
        (snap.expertise and snap.expertise.current) or 0,
        tostring(snap.form or 0)
    )
end

function S.SpecRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    local snap = S.BuildSpec()
    local sig = S.SpecKey(snap)
    local changed = state.sig ~= sig
    state.snap = snap
    state.sig = sig
    state.rebuilding = false
    if changed then
        XiusCore:FireCallback("XIUS_SPEC_UPDATED", snap)
    end
    if state.again then
        state.again = false
        S.SpecSchedule(state)
    end
end

function S.SpecSchedule(state)
    S.QueueRebuild(state, 0.15, S.SpecRebuild)
end

function S.MakeSpec()
    local state = {
        pending = false,
        snap = nil,
        sig = nil,
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_STATS" or event == "UNIT_AURA" then
            local u = S.Str(unit)
            if u and u ~= "player" then
                return
            end
        end
        S.SpecSchedule(state)
    end)
    S.Register(state.frame, {
        "PLAYER_ENTERING_WORLD",
        "PLAYER_LEVEL_UP",
        "PLAYER_TALENT_UPDATE",
        "CHARACTER_POINTS_CHANGED",
        "COMBAT_RATING_UPDATE",
        "PLAYER_EQUIPMENT_CHANGED",
        "PLAYER_SPECIALIZATION_CHANGED",
        "ACTIVE_TALENT_GROUP_CHANGED",
        "TRAIT_CONFIG_UPDATED",
        "UPDATE_SHAPESHIFT_FORM",
        "PLAYER_DAMAGE_DONE_MODS",
    })
    if state.frame.RegisterUnitEvent then
        pcall(state.frame.RegisterUnitEvent, state.frame, "UNIT_STATS", "player")
    else
        pcall(state.frame.RegisterEvent, state.frame, "UNIT_STATS")
    end
    S.SpecSchedule(state)
    return {
        frame = state.frame,
        Get = function()
            if not state.snap then
                S.SpecRebuild(state)
            end
            return state.snap
        end,
        Refresh = function()
            S.SpecRebuild(state)
            return state.snap
        end,
    }
end

---------------------------------------------------------------------------
-- SecretValue — one secret/readable check for every Xius addon
---------------------------------------------------------------------------

function S.MakeSecretValue()
    local api = {}

    ---@secret-guard value is-secret
    function api:IsSecret(value)
        return S.Hidden(value)
    end

    ---@secret-guard value is-secret
    function api:IsSecretTable(value)
        if issecrettable then
            local ok, secret = pcall(issecrettable, value)
            if ok and secret then
                return true
            end
        end
        return S.Hidden(value)
    end

    ---@return table?
    function api:SafeTable(value)
        if value == nil or self:IsSecretTable(value) then
            return nil
        end
        local ok, kind = pcall(type, value)
        if not ok or kind ~= "table" then
            return nil
        end
        return value
    end

    ---@return string
    function api:ReadableString(value, fallback)
        if self:IsSecret(value) then
            return fallback or ""
        end
        local ok, kind = pcall(type, value)
        if not ok or kind ~= "string" then
            return fallback or ""
        end
        return value
    end

    ---@return string?
    function api:SafeString(value, fallback)
        if self:IsSecret(value) then
            return fallback
        end
        local ok, kind = pcall(type, value)
        if not ok or kind ~= "string" then
            return fallback
        end
        return value
    end

    ---@return boolean?
    function api:ReadableBool(value, fallback)
        if self:IsSecret(value) then
            return fallback
        end
        if value == true or value == 1 then
            return true
        end
        if value == false or value == 0 then
            return false
        end
        return fallback
    end

    ---@return boolean
    function api:SafeEquals(a, b)
        if self:IsSecret(a) or self:IsSecret(b) then
            return false
        end
        return a == b
    end

    ---@return number?
    function api:ReadableNumber(value, fallback)
        if self:IsSecret(value) then
            return fallback
        end
        local ok, kind = pcall(type, value)
        if not ok then
            return fallback
        end
        if kind == "number" then
            if value == value and value > -math_huge and value < math_huge then
                return value
            end
            return fallback
        end
        if kind ~= "string" then
            return fallback
        end
        local nOk, number = pcall(tonumber, value)
        if not nOk or type(number) ~= "number" or number ~= number or number <= -math_huge or number >= math_huge then
            return fallback
        end
        return number
    end

    return api
end

---------------------------------------------------------------------------
-- CombatGate — one regen listener, queued out-of-combat UI work
---------------------------------------------------------------------------

-- Lockdown only. UnitAffectingCombat can stay true (or secret) after regen and
-- must not block draining the defer queue, or "opens after combat" never runs.
function S.CombatLockdown()
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or S.Hidden(locked) or locked == true then
            return true
        end
    end
    return false
end

function S.CombatNow()
    if S.CombatLockdown() then
        return true
    end
    if UnitAffectingCombat then
        local ok, fighting = pcall(UnitAffectingCombat, "player")
        -- Treat unreadable/secret as combat for safety, but never for flush gating.
        if not ok or S.Hidden(fighting) or fighting == true then
            return true
        end
    end
    return false
end

function S.CombatFlush(state)
    -- PLAYER_REGEN_ENABLED means lockdown is over. Always drain.
    if S.CombatLockdown() then
        return
    end
    local order = state.order
    local queue = state.queue
    state.order = {}
    state.queue = {}
    for i = 1, #order do
        local fn = queue[order[i]]
        if type(fn) == "function" then
            local ok, err = pcall(fn)
            if not ok and XiusCore.Print then
                XiusCore:Print("Combat defer: " .. tostring(err), true)
            end
        end
    end
end

function S.MakeCombatGate()
    local state = {
        order = {},
        queue = {},
        seq = 0,
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            state.inCombat = true
            XiusCore:FireCallback("XIUS_COMBAT_ENTER")
        elseif event == "PLAYER_REGEN_ENABLED" then
            state.inCombat = false
            -- Drain now; if anything re-queues while still "affecting combat",
            -- a short follow-up pass catches it once lockdown is definitely clear.
            S.CombatFlush(state)
            if C_Timer and C_Timer.After then
                C_Timer.After(0.15, function()
                    if not S.CombatLockdown() then
                        S.CombatFlush(state)
                    end
                end)
            end
            XiusCore:FireCallback("XIUS_COMBAT_LEAVE")
        end
    end)
    S.Register(state.frame, { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" })
    state.inCombat = S.CombatNow()
    return {
        frame = state.frame,
        InCombat = function()
            return S.CombatNow()
        end,
        InLockdown = function()
            return S.CombatLockdown()
        end,
        Defer = function(_, key, fn)
            if type(fn) ~= "function" then
                return false
            end
            -- Settings / UI opens only need lockdown clear, not UnitAffectingCombat.
            if not S.CombatLockdown() then
                pcall(fn)
                return true
            end
            if key == nil then
                state.seq = state.seq + 1
                key = state.seq
            end
            if state.queue[key] == nil then
                state.order[#state.order + 1] = key
            end
            state.queue[key] = fn
            return true
        end,
        Flush = function()
            S.CombatFlush(state)
        end,
    }
end

---------------------------------------------------------------------------
-- ZoneBus — entering world and new area, one coalesced callback
---------------------------------------------------------------------------

function S.ZoneSnapshot()
    local snap = {
        inInstance = false,
        instanceType = "",
    }
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then
            snap.mapID = S.Num(mapID)
        end
    end
    if snap.mapID and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, snap.mapID)
        if ok and type(info) == "table" then
            snap.mapName = S.Str(info.name)
        end
    end
    if GetRealZoneText then
        local ok, text = pcall(GetRealZoneText)
        if ok then
            snap.realZone = S.Str(text)
        end
    end
    if GetZoneText then
        local ok, text = pcall(GetZoneText)
        if ok then
            snap.zone = S.Str(text)
        end
    end
    if GetSubZoneText then
        local ok, text = pcall(GetSubZoneText)
        if ok then
            snap.subZone = S.Str(text)
        end
    end
    if IsInInstance then
        local ok, inside, kind = pcall(IsInInstance)
        if ok then
            snap.inInstance = inside and true or false
            snap.instanceType = S.Str(kind) or ""
        end
    end
    snap.name = snap.subZone or snap.zone or snap.mapName or snap.realZone
    return snap
end

function S.ZoneKey(snap)
    return format(
        "%s|%s|%s|%s|%s|%s",
        tostring(snap.mapID or 0),
        snap.mapName or "",
        snap.zone or "",
        snap.subZone or "",
        snap.inInstance and "1" or "0",
        snap.instanceType or ""
    )
end

function S.ZoneRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    local snap = S.ZoneSnapshot()
    local sig = S.ZoneKey(snap)
    local changed = state.sig ~= sig
    state.snap = snap
    state.sig = sig
    state.rebuilding = false
    if changed then
        XiusCore:FireCallback("XIUS_ZONE_UPDATED", snap)
    end
    if state.again then
        state.again = false
        S.ZoneSchedule(state)
    end
end

function S.ZoneSchedule(state)
    S.QueueRebuild(state, 0.15, S.ZoneRebuild)
end

function S.MakeZoneBus()
    local state = {
        pending = false,
        snap = nil,
        sig = nil,
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function()
        S.ZoneSchedule(state)
    end)
    S.Register(state.frame, { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" })
    S.ZoneSchedule(state)
    return {
        frame = state.frame,
        Get = function()
            if not state.snap then
                S.ZoneRebuild(state)
            end
            return state.snap
        end,
        Refresh = function()
            S.ZoneRebuild(state)
            return state.snap
        end,
    }
end

---------------------------------------------------------------------------
-- TooltipBus — item, unit, and spell post-calls, one ordered list each
---------------------------------------------------------------------------

function S.IsCompareTooltip(tooltip)
    local name
    if type(tooltip) == "table" and tooltip.GetName then
        local ok, value = pcall(tooltip.GetName, tooltip)
        if ok then
            name = S.Str(value)
        end
    end
    if type(name) ~= "string" or name == "" then
        return false
    end
    -- Forever Equipped panels + ItemRef compares. Writing lines or re-anchoring
    -- these while the client rebuilds them causes the Equipped tip to blink.
    if name == "ShoppingTooltip1" or name == "ShoppingTooltip2" or name == "ShoppingTooltip3" then
        return true
    end
    if name == "ItemRefShoppingTooltip1" or name == "ItemRefShoppingTooltip2" or name == "ItemRefShoppingTooltip3" then
        return true
    end
    return name:find("ShoppingTooltip", 1, true) ~= nil
end

function S.SkipTooltipCore(tooltip)
    if (S.tipDepth or 0) > 0 or S.Hidden(tooltip) then
        return true
    end
    if type(tooltip) ~= "table" or tooltip.xiusScanner then
        return true
    end
    if tooltip.IsForbidden then
        local ok, forbidden = pcall(tooltip.IsForbidden, tooltip)
        if not ok or S.Hidden(forbidden) or forbidden then
            return true
        end
    end
    return false
end

function S.IsTooltipAnchorNone(tooltip)
    local name
    if tooltip.GetName then
        local ok, value = pcall(tooltip.GetName, tooltip)
        if ok then
            name = S.Str(value)
        end
    end
    if name == "GameTooltip" or name == "ItemRefTooltip" then
        return false
    end
    if tooltip.IsShown then
        local ok, shown = pcall(tooltip.IsShown, tooltip)
        if ok and S.Hidden(shown) then
            return true
        end
        if ok and shown then
            return false
        end
    end
    if tooltip.GetAnchorType then
        local ok, anchor = pcall(tooltip.GetAnchorType, tooltip)
        if ok then
            anchor = S.Str(anchor)
            if anchor == "ANCHOR_NONE" then
                return true
            end
        end
    end
    return false
end

function S.SkipTooltip(tooltip)
    return S.SkipTooltipCore(tooltip) or S.IsTooltipAnchorNone(tooltip)
end

function S.TipChannel(name)
    local channels = S.tipChannels
    if not channels then
        return nil
    end
    return channels[name]
end

function S.DispatchTooltip(channel, tooltip, data)
    if S.SkipTooltipCore(tooltip) then
        return
    end
    local list = channel and channel.handlers
    if not list or #list == 0 then
        return
    end
    local checkedCompare, isCompare = false, false
    local checkedAnchor, anchorNone = false, false
    local checkedSecret, hasSecrets = false, false
    S.tipDepth = (S.tipDepth or 0) + 1
    for i = 1, #list do
        local row = list[i]
        local skip = false
        if not row.allowCompare then
            if not checkedCompare then
                checkedCompare = true
                isCompare = S.IsCompareTooltip(tooltip)
            end
            if isCompare then
                skip = true
            end
        end
        if not skip and not row.allowAnchorNone then
            if not checkedAnchor then
                checkedAnchor = true
                anchorNone = S.IsTooltipAnchorNone(tooltip)
            end
            if anchorNone then
                skip = true
            end
        end
        if not skip and not row.allowSecret then
            if not checkedSecret then
                checkedSecret = true
                hasSecrets = S.TooltipHasSecrets(tooltip)
            end
            if hasSecrets then
                skip = true
            end
        end
        if not skip then
            local ok, err = pcall(row.fn, tooltip, data)
            if not ok and not row.failed then
                row.failed = true
                if XiusCore.Print then
                    XiusCore:Print("Tooltip handler " .. row.id .. ": " .. tostring(err), true)
                end
            end
        end
    end
    S.tipDepth = S.tipDepth - 1
end

function S.OnItemTooltip(tooltip, data)
    S.DispatchTooltip(S.TipChannel("Item"), tooltip, data)
    -- Do not re-anchor ShoppingTooltip here. Forever rebuilds Equipped compare
    -- tips often; ClearAllPoints from Xius made the Equipped panel blink.
end

function S.OnUnitTooltip(tooltip, data)
    S.DispatchTooltip(S.TipChannel("Unit"), tooltip, data)
end

function S.OnSpellTooltip(tooltip, data)
    S.DispatchTooltip(S.TipChannel("Spell"), tooltip, data)
end

function S.SortTipChannel(channel)
    sort(channel.handlers, function(a, b)
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        return a.order < b.order
    end)
end

function S.HookTipChannel(name, dataType, callback)
    local channel = S.TipChannel(name)
    if not channel or channel.hooked or dataType == nil then
        return
    end
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then
        return
    end
    local ok, err = pcall(TooltipDataProcessor.AddTooltipPostCall, dataType, callback)
    if ok then
        channel.hooked = true
    elseif XiusCore.Print then
        XiusCore:Print("Tooltip bus did not hook " .. name .. ": " .. tostring(err), true)
    end
end

function S.TipAddChannel(_, channelName, id, priority, fn, opts)
    local channel = S.TipChannel(channelName)
    if not channel or type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false
    end
    priority = tonumber(priority) or 0
    local allowSecret = type(opts) == "table" and opts.allowSecret == true or false
    local allowAnchorNone = type(opts) == "table" and opts.allowAnchorNone == true or false
    local allowCompare = type(opts) == "table" and opts.allowCompare == true or false
    local list = channel.handlers
    for i = 1, #list do
        if list[i].id == id then
            list[i].priority = priority
            list[i].fn = fn
            list[i].allowSecret = allowSecret
            list[i].allowAnchorNone = allowAnchorNone
            list[i].allowCompare = allowCompare
            list[i].failed = nil
            S.SortTipChannel(channel)
            return true
        end
    end
    channel.order = (channel.order or 0) + 1
    list[#list + 1] = {
        id = id,
        priority = priority,
        fn = fn,
        allowSecret = allowSecret,
        allowAnchorNone = allowAnchorNone,
        allowCompare = allowCompare,
        order = channel.order,
    }
    S.SortTipChannel(channel)
    return true
end

function S.TipRemoveChannel(_, channelName, id)
    local channel = S.TipChannel(channelName)
    local list = channel and channel.handlers
    if not list or type(id) ~= "string" then
        return false
    end
    for i = #list, 1, -1 do
        if list[i].id == id then
            remove(list, i)
            return true
        end
    end
    return false
end

function S.TipAdd(self, id, priority, fn, opts)
    return S.TipAddChannel(self, "Item", id, priority, fn, opts)
end

function S.TipRemove(self, id)
    return S.TipRemoveChannel(self, "Item", id)
end

function S.MakeTooltipBus()
    S.tipDepth = 0
    S.tipChannels = {
        Item = { handlers = {}, order = 0 },
        Unit = { handlers = {}, order = 0 },
        Spell = { handlers = {}, order = 0 },
    }
    local types = Enum and Enum.TooltipDataType
    if types then
        S.HookTipChannel("Item", types.Item, S.OnItemTooltip)
        S.HookTipChannel("Unit", types.Unit, S.OnUnitTooltip)
        S.HookTipChannel("Spell", types.Spell, S.OnSpellTooltip)
    elseif XiusCore.Print then
        XiusCore:Print("TooltipDataProcessor is not available.", true)
    end
    return {
        Add = S.TipAdd,
        Remove = S.TipRemove,
        AddChannel = S.TipAddChannel,
        RemoveChannel = S.TipRemoveChannel,
    }
end

function S.AddTipHandler(channel, id, priority, fn, opts)
    local bus = XiusCore:UseService("TooltipBus")
    if not bus or type(bus.AddChannel) ~= "function" then
        return false
    end
    return bus:AddChannel(channel, id, priority, fn, opts)
end

function S.RemoveTipHandler(channel, id)
    local entry = XiusCore._serviceRegistry and XiusCore._serviceRegistry.TooltipBus
    local bus = entry and entry.instance
    if type(bus) ~= "table" or type(bus.RemoveChannel) ~= "function" then
        return false
    end
    return bus:RemoveChannel(channel, id)
end

function XiusCore:AddItemTooltipHandler(id, priority, fn, opts)
    return S.AddTipHandler("Item", id, priority, fn, opts)
end

function XiusCore:RemoveItemTooltipHandler(id)
    return S.RemoveTipHandler("Item", id)
end

function XiusCore:AddUnitTooltipHandler(id, priority, fn, opts)
    return S.AddTipHandler("Unit", id, priority, fn, opts)
end

function XiusCore:RemoveUnitTooltipHandler(id)
    return S.RemoveTipHandler("Unit", id)
end

function XiusCore:AddSpellTooltipHandler(id, priority, fn, opts)
    return S.AddTipHandler("Spell", id, priority, fn, opts)
end

function XiusCore:RemoveSpellTooltipHandler(id)
    return S.RemoveTipHandler("Spell", id)
end

---------------------------------------------------------------------------
-- Secret-size guards — a frame whose size or text is secret must never be
-- measured, resized, re-shown, or backdropped by addon code. Blizzard's
-- BackdropTemplateMixin math on that frame would then run tainted and fail.
---------------------------------------------------------------------------

function S.SafeDimension(value, fallback)
    local n = S.Num(value)
    if n == nil or n ~= n then
        return fallback
    end
    return n
end

function S.HasSecretBackdropMetrics(frame)
    if type(frame) ~= "table" then
        return true
    end
    if frame.GetWidth then
        local ok, w = pcall(frame.GetWidth, frame)
        w = ok and S.Num(w) or nil
        if not w or w ~= w then
            return true
        end
    end
    if frame.GetHeight then
        local ok, h = pcall(frame.GetHeight, frame)
        h = ok and S.Num(h) or nil
        if not h or h ~= h then
            return true
        end
    end
    if frame.GetEffectiveScale then
        local ok, sc = pcall(frame.GetEffectiveScale, frame)
        sc = ok and S.Num(sc) or nil
        if not sc or sc ~= sc or sc <= 0 then
            return true
        end
    end
    return false
end

function S.IsBlizzardOwnedName(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local exact = name == "GameTooltip" or name == "ItemRefTooltip"
        or name == "PlayerFrame" or name == "TargetFrame" or name == "FocusFrame"
        or name == "WorldMapFrame" or name == "QuestLogFrame"
    if exact then
        return true
    end
    return string.find(name, "NamePlate", 1, true) == 1
        or string.find(name, "GameTooltip", 1, true) == 1
        or string.find(name, "ItemRefTooltip", 1, true) == 1
        or string.find(name, "PlayerFrame", 1, true) == 1
        or string.find(name, "TargetFrame", 1, true) == 1
        or string.find(name, "FocusFrame", 1, true) == 1
end

-- Shared helper for weak-keyed side tables so Blizzard frame metadata stays
-- off Blizzard frames (taint-free and GC-friendly).
function XiusCore:NewWeakTable()
    return setmetatable({}, { __mode = "k" })
end

local backdropGuarded = setmetatable({}, { __mode = "k" })

function S.GuardBackdrop(frame)
    if type(frame) ~= "table" or backdropGuarded[frame] then
        return frame
    end
    backdropGuarded[frame] = true
    if type(frame.SetupTextureCoordinates) == "function" then
        local origSetup = frame.SetupTextureCoordinates
        frame.SetupTextureCoordinates = function(self, ...)
            if S.HasSecretBackdropMetrics(self) then
                return
            end
            return origSetup(self, ...)
        end
    end
    if type(frame.OnBackdropSizeChanged) == "function" then
        local origSize = frame.OnBackdropSizeChanged
        frame.OnBackdropSizeChanged = function(self, ...)
            if S.HasSecretBackdropMetrics(self) then
                return
            end
            return origSize(self, ...)
        end
    end
    return frame
end

function S.FrameHasSecrets(frame)
    if type(frame) ~= "table" then
        return true
    end
    if frame.IsForbidden then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or S.Hidden(forbidden) or forbidden then
            return true
        end
    end
    if frame.HasSecretValues then
        local ok, secret = pcall(frame.HasSecretValues, frame)
        if not ok or S.Hidden(secret) or secret == true then
            return true
        end
    end
    if frame.GetWidth then
        local ok, w = pcall(frame.GetWidth, frame)
        if not ok or S.Hidden(w) then
            return true
        end
    end
    if frame.GetHeight then
        local ok, h = pcall(frame.GetHeight, frame)
        if not ok or S.Hidden(h) then
            return true
        end
    end
    if frame.GetEffectiveScale then
        local ok, sc = pcall(frame.GetEffectiveScale, frame)
        if not ok or S.Hidden(sc) then
            return true
        end
    end
    return false
end

function S.TooltipHasSecrets(tooltip)
    if S.FrameHasSecrets(tooltip) then
        return true
    end
    if not tooltip.NumLines or not tooltip.GetName then
        return false
    end
    local okName, rawName = pcall(tooltip.GetName, tooltip)
    local name = okName and S.Str(rawName) or nil
    local okNum, rawNum = pcall(tooltip.NumLines, tooltip)
    if not okNum or S.Hidden(rawNum) then
        return true
    end
    local count = S.Num(rawNum) or 0
    if not name or count <= 0 then
        return false
    end
    for i = 1, count do
        local left = _G[name .. "TextLeft" .. i]
        local right = _G[name .. "TextRight" .. i]
        if left and left.GetText then
            local ok, text = pcall(left.GetText, left)
            if not ok or S.Hidden(text) then
                return true
            end
        end
        if right and right.GetText then
            local ok, text = pcall(right.GetText, right)
            if not ok or S.Hidden(text) then
                return true
            end
        end
    end
    return false
end

function S.CanSkinFrame(frame)
    if type(frame) ~= "table" then
        return false
    end
    if frame.GetObjectType then
        local ok, kind = pcall(frame.GetObjectType, frame)
        kind = ok and S.Str(kind) or nil
        -- Never SetBackdrop on GameTooltip / ItemRefTooltip (Backdrop.lua:226 secret width).
        if not kind or kind == "GameTooltip" then
            return false
        end
    end
    if frame.GetName then
        local okN, name = pcall(frame.GetName, frame)
        name = okN and S.Str(name) or nil
        if S.IsBlizzardOwnedName(name) then
            return false
        end
    end
    -- Reject opposing-anchor stretches relative to Blizzard frames whose geometry can become secret.
    if frame.GetNumPoints and frame.GetPoint then
        local okNP, numPts = pcall(frame.GetNumPoints, frame)
        numPts = okNP and S.Num(numPts) or 0
        if numPts >= 2 then
            for i = 1, numPts do
                local okP, _, rel = pcall(frame.GetPoint, frame, i)
                if okP and type(rel) == "table" and rel ~= frame then
                    local relName = rel.GetName and select(2, pcall(rel.GetName, rel))
                    local relType = rel.GetObjectType and select(2, pcall(rel.GetObjectType, rel))
                    if S.IsBlizzardOwnedName(S.Str(relName)) or S.Str(relType) == "GameTooltip" then
                        return false
                    end
                end
            end
        end
    end
    if frame.IsProtected and InCombatLockdown then
        local ok, protected = pcall(frame.IsProtected, frame)
        local okLock, locked = pcall(InCombatLockdown)
        if not ok or S.Hidden(protected) or (protected and (not okLock or S.Hidden(locked) or locked)) then
            return false
        end
    end
    if S.FrameHasSecrets(frame) then
        return false
    end
    -- BackdropTemplateMixin does arithmetic on GetWidth/GetHeight/GetEffectiveScale; require readable positive sizes.
    if frame.GetWidth then
        local okW, w = pcall(frame.GetWidth, frame)
        w = okW and S.Num(w) or nil
        if not w or w ~= w or w <= 0 then
            return false
        end
    end
    if frame.GetHeight then
        local okH, h = pcall(frame.GetHeight, frame)
        h = okH and S.Num(h) or nil
        if not h or h ~= h or h <= 0 then
            return false
        end
    end
    if frame.GetEffectiveScale then
        local okS, sc = pcall(frame.GetEffectiveScale, frame)
        sc = okS and S.Num(sc) or nil
        if not sc or sc ~= sc or sc <= 0 then
            return false
        end
    end
    return true
end

function S.SafeTooltipShow(tooltip)
    if type(tooltip) ~= "table" or not tooltip.Show then
        return false
    end
    if S.TooltipHasSecrets(tooltip) then
        return false
    end
    local ok = pcall(tooltip.Show, tooltip)
    return ok and true or false
end

-- Blizzard GameTooltip_SetDefaultAnchor SetPoints to GameTooltipDefaultContainer
-- without ClearAllPoints. Never overwrite _G.GameTooltip_SetDefaultAnchor (that
-- taints secure Blizzard tooltip callers). Instead, hook GameTooltip OnHide to
-- clear any leftover addon anchors once the tooltip closes so Blizzard's next
-- default anchor never hits an anchor-family connection error.
function S.InstallTooltipAnchorGuard()
    if S.tooltipAnchorGuarded then
        return true
    end
    local tip = _G.GameTooltip
    if type(tip) ~= "table" or type(tip.HookScript) ~= "function" then
        return false
    end
    local ok = pcall(tip.HookScript, tip, "OnHide", function(self)
        if type(self) ~= "table" or S.FrameHasSecrets(self) then
            return
        end
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if type(self.ClearAllPoints) == "function" then
            pcall(self.ClearAllPoints, self)
        end
    end)
    if ok then
        S.tooltipAnchorGuarded = true
    end
    return ok and true or false
end

function XiusCore:SafeDimension(value, fallback)
    return S.SafeDimension(value, fallback)
end

function XiusCore:FrameHasSecrets(frame)
    return S.FrameHasSecrets(frame)
end

function XiusCore:TooltipHasSecrets(tooltip)
    return S.TooltipHasSecrets(tooltip)
end

function XiusCore:CanSkinFrame(frame)
    return S.CanSkinFrame(frame)
end

function XiusCore:GuardBackdrop(frame)
    return S.GuardBackdrop(frame)
end

function XiusCore:SafeTooltipShow(tooltip)
    return S.SafeTooltipShow(tooltip)
end

function XiusCore:InstallTooltipAnchorGuard()
    return S.InstallTooltipAnchorGuard()
end

function XiusCore:SafeFrameSize(frame, fbW, fbH)
    if S.Hidden(frame) or type(frame) ~= "table" then
        return fbW, fbH
    end
    local w, h = fbW, fbH
    if type(frame.GetWidth) == "function" then
        local okW, rawW = pcall(frame.GetWidth, frame)
        if okW then
            w = S.SafeDimension(rawW, fbW)
        end
    end
    if type(frame.GetHeight) == "function" then
        local okH, rawH = pcall(frame.GetHeight, frame)
        if okH then
            h = S.SafeDimension(rawH, fbH)
        end
    end
    return w, h
end

function XiusCore:GetUnitClass(unit)
    if unit == "player" and S._playerClassFile then
        return S._playerClassName, S._playerClassFile, S._playerClassID
    end
    if type(UnitClass) ~= "function" then
        return nil, nil, nil
    end
    local ok, loc, file, id = pcall(UnitClass, unit)
    if not ok then
        return nil, nil, nil
    end
    loc = S.Str(loc)
    file = S.Str(file)
    id = S.Num(id)
    if unit == "player" and file then
        S._playerClassName = loc
        S._playerClassFile = file
        S._playerClassID = id
    end
    return loc, file, id
end

function XiusCore:GetClassColor(classFile)
    classFile = S.Str(classFile)
    if not classFile then
        return 1, 1, 1, "ffffffff"
    end
    local cc = _G.C_ClassColor
    if type(cc) == "table" and type(cc.GetClassColor) == "function" then
        local ok, c = pcall(cc.GetClassColor, classFile)
        if ok and not S.Hidden(c) and type(c) == "table" then
            local r, g, b = S.Num(c.r), S.Num(c.g), S.Num(c.b)
            local hex = S.Str(c.colorStr) or format("ff%02x%02x%02x", floor((r or 1) * 255 + 0.5), floor((g or 1) * 255 + 0.5), floor((b or 1) * 255 + 0.5))
            if r and g and b then
                return r, g, b, hex
            end
        end
    end
    local rcc = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
    local c = type(rcc) == "table" and rcc[classFile]
    if type(c) == "table" and not S.Hidden(c) then
        local r, g, b = S.Num(c.r), S.Num(c.g), S.Num(c.b)
        if r and g and b then
            local hex = S.Str(c.colorStr) or format("ff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
            return r, g, b, hex
        end
    end
    return 1, 1, 1, "ffffffff"
end

---------------------------------------------------------------------------
-- ProfessionCache — learned professions & skill ranks, one coalesced scan
---------------------------------------------------------------------------

function S.BuildProfessions()
    local bySkillLine = {}
    local byName = {}
    if GetProfessions and GetProfessionInfo then
        local res = { pcall(GetProfessions) }
        if res[1] then
            for i = 2, 6 do
                local idx = S.Num(res[i])
                if idx then
                    local ok, name, icon, rank, maxRank, _, _, skillLine = pcall(GetProfessionInfo, idx)
                    if ok then
                        local sl = S.Num(skillLine)
                        local nm = S.Str(name)
                        local rk = S.Num(rank) or 0
                        local mx = S.Num(maxRank) or 0
                        if sl then
                            bySkillLine[sl] = { name = nm, icon = icon, rank = rk, maxRank = mx, skillLine = sl }
                        end
                        if nm then
                            byName[nm:lower()] = { name = nm, icon = icon, rank = rk, maxRank = mx, skillLine = sl }
                        end
                    end
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local okN, num = pcall(GetNumSkillLines)
        num = okN and S.Num(num) or 0
        for i = 1, num do
            local ok, name, isHeader, _, rank, _, _, maxRank = pcall(GetSkillLineInfo, i)
            if ok and not isHeader then
                local nm = S.Str(name)
                if nm then
                    local rk = S.Num(rank) or 0
                    local mx = S.Num(maxRank) or 0
                    local key = nm:lower()
                    if not byName[key] then
                        byName[key] = { name = nm, rank = rk, maxRank = mx }
                    end
                end
            end
        end
    end
    return {
        bySkillLine = bySkillLine,
        byName = byName,
        time = (GetTime and S.Num(GetTime())) or 0,
    }
end

function S.ProfKey(snap)
    local parts = {}
    for sl, info in pairs(snap.bySkillLine) do
        parts[#parts + 1] = tostring(sl) .. ":" .. tostring(info.rank or 0)
    end
    for k, info in pairs(snap.byName) do
        parts[#parts + 1] = k .. "=" .. tostring(info.rank or 0)
    end
    sort(parts)
    return concat(parts, ";")
end

function S.ProfRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    local snap = S.BuildProfessions()
    local sig = S.ProfKey(snap)
    local changed = state.sig ~= sig
    state.snap = snap
    state.sig = sig
    state.rebuilding = false
    if changed then
        XiusCore:FireCallback("XIUS_PROFESSIONS_UPDATED", snap)
    end
    if state.again then
        state.again = false
        S.ProfSchedule(state)
    end
end

function S.ProfSchedule(state)
    S.QueueRebuild(state, 0.2, S.ProfRebuild)
end

function S.MakeProfessionCache()
    local state = {
        pending = false,
        snap = nil,
        sig = nil,
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function()
        S.ProfSchedule(state)
    end)
    S.Register(state.frame, {
        "PLAYER_ENTERING_WORLD",
        "SKILL_LINES_CHANGED",
        "CHAT_MSG_SKILL",
        "TRADE_SKILL_LIST_UPDATE",
        "SPELLS_CHANGED",
    })
    S.ProfSchedule(state)
    return {
        frame = state.frame,
        Get = function()
            if not state.snap then
                S.ProfRebuild(state)
            end
            return state.snap
        end,
        GetRank = function(_, skillLineID, fallbackName)
            if not state.snap then
                S.ProfRebuild(state)
            end
            local snap = state.snap
            if not snap then
                return 0, nil, 0
            end
            if skillLineID and snap.bySkillLine then
                local info = snap.bySkillLine[skillLineID]
                if info and info.rank and info.rank > 0 then
                    return info.rank, info.name, info.maxRank or 0
                end
            end
            if type(fallbackName) == "string" and fallbackName ~= "" and snap.byName then
                local info = snap.byName[fallbackName:lower()]
                if info and info.rank and info.rank > 0 then
                    return info.rank, info.name, info.maxRank or 0
                end
            end
            return 0, nil, 0
        end,
        Refresh = function()
            S.ProfRebuild(state)
            return state.snap
        end,
    }
end

---------------------------------------------------------------------------
-- RosterBus — party/raid roster cache, secret-safe unit reads (reused pools)
---------------------------------------------------------------------------

function S.BuildRosterInto(state)
    local members = state.members
    local pool = state.memberPool
    local byUnit = state.byUnit
    S.Wipe(members)
    S.Wipe(byUnit)

    local inRaid = IsInRaid and S.Num(IsInRaid() and 1 or 0) == 1 or false
    local inGroup = IsInGroup and S.Num(IsInGroup() and 1 or 0) == 1 or false
    local count = (GetNumGroupMembers and S.Num(GetNumGroupMembers())) or 0
    local n = 0

    local function pushUnit(unit)
        n = n + 1
        local row = pool[n]
        if not row then
            row = {}
            pool[n] = row
        end
        local okN, name = pcall(UnitName, unit)
        local okG, guid = pcall(UnitGUID, unit)
        local okC, _, classFile = pcall(UnitClass, unit)
        row.unit = unit
        row.name = okN and S.Str(name) or nil
        row.guid = okG and S.Str(guid) or nil
        row.class = okC and S.Str(classFile) or nil
        members[n] = row
        byUnit[unit] = row
    end

    if inRaid and count > 0 then
        for i = 1, count do
            local unit = "raid" .. i
            local isSelf = false
            if UnitIsUnit then
                local okSelf, same = pcall(UnitIsUnit, unit, "player")
                if okSelf and not S.Hidden(same) and same then
                    isSelf = true
                end
            end
            if UnitExists and UnitExists(unit) and not isSelf then
                pushUnit(unit)
            end
        end
    elseif inGroup then
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists and UnitExists(unit) then
                pushUnit(unit)
            end
        end
    end

    local snap = state.snap
    snap.inRaid = inRaid
    snap.inGroup = inGroup or inRaid
    snap.count = count
    snap.members = members
    snap.byUnit = byUnit
    snap.time = (GetTime and S.Num(GetTime())) or 0
    return snap
end

function S.RosterRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    state.snap = S.BuildRosterInto(state)
    state.built = true
    state.rebuilding = false
    XiusCore:FireCallback("XIUS_ROSTER_UPDATED", state.snap)
    if state.again then
        state.again = false
        S.RosterSchedule(state)
    end
end

function S.RosterSchedule(state)
    S.QueueRebuild(state, 0.15, S.RosterRebuild)
end

function S.MakeRosterBus()
    local state = {
        pending = false,
        built = false,
        members = {},
        memberPool = {},
        byUnit = {},
        snap = { inRaid = false, inGroup = false, count = 0, members = {}, byUnit = {}, time = 0 },
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function()
        S.RosterSchedule(state)
    end)
    S.Register(state.frame, { "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "GROUP_JOINED", "GROUP_LEFT" })
    S.RosterSchedule(state)
    return {
        frame = state.frame,
        Get = function()
            if not state.built then
                S.RosterRebuild(state)
            end
            return state.snap
        end,
        IsInRaid = function()
            if not state.built then
                S.RosterRebuild(state)
            end
            return state.snap.inRaid
        end,
        IsInGroup = function()
            if not state.built then
                S.RosterRebuild(state)
            end
            return state.snap.inGroup
        end,
        GetCount = function()
            if not state.built then
                S.RosterRebuild(state)
            end
            return state.snap.count
        end,
        Refresh = function()
            S.RosterRebuild(state)
            return state.snap
        end,
    }
end

-- Guild roster requests are per membership, never per world transition.
function S.MakeGuildRosterCache()
    local frame = CreateFrame("Frame")
    local snap = { members = {}, byGUID = {}, byName = {}, byShortName = {}, revision = 0, count = 0 }
    local pool, requested, built = {}, false, false
    local function InGuild()
        local ok, yes = pcall(IsInGuild)
        if not ok or S.Hidden(yes) then return nil end
        return yes == true
    end
    local function Read()
        local guild = InGuild()
        if guild == nil then return end
        local count = 0
        if guild then
            local ok, n = pcall(GetNumGuildMembers)
            count = ok and S.Num(n) or nil
            if not count then return end
        end
        S.Wipe(snap.members)
        S.Wipe(snap.byGUID)
        S.Wipe(snap.byName)
        S.Wipe(snap.byShortName)
        local size = 0
        for i = 1, count do
            local ok, name, rank, rankIndex, level, class, zone, _, _, online, _, token, _, _, _, _, _, guid =
                pcall(GetGuildRosterInfo, i)
            name = ok and S.Str(name) or nil
            if name then
                size = size + 1
                local row = pool[size] or {}
                pool[size] = row
                row.name, row.guid, row.index = name, S.Str(guid), i
                row.rank, row.rankIndex, row.level = S.Str(rank), S.Num(rankIndex), S.Num(level)
                row.class, row.classFile, row.zone = S.Str(class), S.Str(token), S.Str(zone)
                row.online = not S.Hidden(online) and online == true
                snap.members[size], snap.byName[name] = row, row
                local short = name:match("^([^%-]+)")
                if short then
                    if snap.byShortName[short] == nil then snap.byShortName[short] = row
                    else snap.byShortName[short] = false end
                end
                if row.guid then snap.byGUID[row.guid] = row end
            end
        end
        snap.count, snap.revision, built = size, snap.revision + 1, true
        XiusCore:FireCallback("XIUS_GUILD_ROSTER_UPDATED", snap)
    end
    local function Request()
        local guild = InGuild()
        if guild == false then
            if requested or snap.count > 0 then Read() end
            requested = false
        elseif guild and not requested and C_GuildInfo and C_GuildInfo.GuildRoster then
            requested = true
            if not pcall(C_GuildInfo.GuildRoster) then requested = false end
        end
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "GUILD_ROSTER_UPDATE" then
            Read()
        else
            Request()
        end
    end)
    S.Register(frame, { "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" })
    if IsLoggedIn and IsLoggedIn() then Request() end
    local function Get()
        if not built then Read() end
        return snap
    end
    return { frame = frame, Get = Get, GetSnapshot = Get,
        Find = function(_, key)
            key = S.Str(key)
            local roster = Get()
            return key and (roster.byGUID[key] or roster.byName[key]) or nil
        end }
end

---------------------------------------------------------------------------
-- SpellCache — debounced spellbook + talent rank index (single scan)
---------------------------------------------------------------------------

function S.BuildSpellsInto(state)
    local spells = state.spells
    local pool = state.spellPool
    local byID = state.byID
    local byName = state.byName
    local talents = state.talents
    S.Wipe(spells)
    S.Wipe(byID)
    S.Wipe(byName)
    S.Wipe(talents)

    local n = 0
    local function pushSpell(spellID, subName)
        spellID = S.Num(spellID)
        if not spellID or spellID <= 0 or byID[spellID] then
            return
        end
        local name, iconID, castTime
        if C_Spell and C_Spell.GetSpellInfo then
            local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
            if ok and type(info) == "table" and not S.Hidden(info) then
                name = S.Str(info.name)
                iconID = S.Num(info.iconID)
                castTime = S.Num(info.castTime) or 0
            end
        end
        if not name then
            return
        end
        n = n + 1
        local row = pool[n]
        if not row then
            row = {}
            pool[n] = row
        end
        row.spellID = spellID
        row.name = name
        row.subName = S.Str(subName) or ""
        row.iconID = iconID
        row.castTime = castTime or 0
        spells[n] = row
        byID[spellID] = row
        byName[name] = row
    end

    local scanned = false
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo and C_SpellBook.GetSpellBookItemInfo then
        local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
        local spellType = (Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell) or 1
        local okN, rawLines = pcall(C_SpellBook.GetNumSpellBookSkillLines)
        local numLines = okN and S.Num(rawLines) or 0
        if numLines > 0 then
            scanned = true
            for line = 1, numLines do
                local okL, lineInfo = pcall(C_SpellBook.GetSpellBookSkillLineInfo, line)
                if okL and type(lineInfo) == "table" and not S.Hidden(lineInfo) then
                    local offSpec = S.Num(lineInfo.offSpecID)
                    if not offSpec or offSpec == 0 then
                        local offset = S.Num(lineInfo.itemIndexOffset) or 0
                        local count = S.Num(lineInfo.numSpellBookItems) or 0
                        for slot = offset + 1, offset + count do
                            local okI, itemInfo = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
                            if okI and type(itemInfo) == "table" and not S.Hidden(itemInfo) then
                                local it = itemInfo.itemType
                                local passive = itemInfo.isPassive
                                if not S.Hidden(it) and it == spellType and not S.Hidden(passive) and not passive then
                                    pushSpell(itemInfo.spellID, itemInfo.subName)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not scanned and GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemInfo then
        local okT, numTabs = pcall(GetNumSpellTabs)
        numTabs = okT and S.Num(numTabs) or 0
        for tab = 1, numTabs do
            local okTab, _, _, offset, numSpells, _, offSpecID = pcall(GetSpellTabInfo, tab)
            if okTab and (not offSpecID or offSpecID == 0) then
                offset = S.Num(offset) or 0
                numSpells = S.Num(numSpells) or 0
                for slot = offset + 1, offset + numSpells do
                    local okI, skillType, spellID = pcall(GetSpellBookItemInfo, slot, "spell")
                    if okI and skillType == "SPELL" and spellID then
                        local passive = false
                        if IsPassiveSpell then
                            local okP, rawP = pcall(IsPassiveSpell, slot, "spell")
                            passive = okP and not S.Hidden(rawP) and rawP and true or false
                        end
                        if not passive then
                            local subName
                            if GetSpellBookItemName then
                                local okNm, _, sub = pcall(GetSpellBookItemName, slot, "spell")
                                if okNm then subName = sub end
                            end
                            pushSpell(spellID, subName)
                        end
                    end
                end
            end
        end
    end

    -- Scan talent ranks once into talents[name] = rank.
    if GetNumTalentTabs and GetNumTalents and GetTalentInfo then
        local okTabs, numTabs = pcall(GetNumTalentTabs)
        numTabs = okTabs and S.Num(numTabs) or 0
        for t = 1, numTabs do
            local okNum, numTalents = pcall(GetNumTalents, t)
            numTalents = okNum and S.Num(numTalents) or 0
            for i = 1, numTalents do
                local okInfo, tName, _, _, _, rank = pcall(GetTalentInfo, t, i)
                if okInfo then
                    local nm = S.Str(tName)
                    local rk = S.Num(rank)
                    if nm and rk then
                        talents[nm] = rk
                    end
                end
            end
        end
    end

    local snap = state.snap
    snap.spells = spells
    snap.byID = byID
    snap.byName = byName
    snap.talents = talents
    snap.count = n
    snap.time = (GetTime and S.Num(GetTime())) or 0
    return snap
end

function S.SpellRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    state.snap = S.BuildSpellsInto(state)
    state.built = true
    state.rebuilding = false
    XiusCore:FireCallback("XIUS_SPELLS_UPDATED", state.snap)
    if state.again then
        state.again = false
        S.SpellSchedule(state)
    end
end

function S.SpellSchedule(state)
    S.QueueRebuild(state, 0.15, S.SpellRebuild)
end

function S.MakeSpellCache()
    local state = {
        pending = false,
        built = false,
        spells = {},
        spellPool = {},
        byID = {},
        byName = {},
        talents = {},
        snap = { spells = {}, byID = {}, byName = {}, talents = {}, count = 0, time = 0 },
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function()
        S.SpellSchedule(state)
    end)
    S.Register(state.frame, {
        "PLAYER_ENTERING_WORLD",
        "SPELLS_CHANGED",
        "LEARNED_SPELL_IN_TAB",
        "CHARACTER_POINTS_CHANGED",
        "PLAYER_TALENT_UPDATE",
        "ACTIVE_TALENT_GROUP_CHANGED",
        "PLAYER_LEVEL_UP",
    })
    S.SpellSchedule(state)
    return {
        frame = state.frame,
        Get = function()
            if not state.built then
                S.SpellRebuild(state)
            end
            return state.snap
        end,
        GetTalentRank = function(_, talentName)
            if not state.built then
                S.SpellRebuild(state)
            end
            return (talentName and state.talents[talentName]) or 0
        end,
        GetSpell = function(_, spellID)
            if not state.built then
                S.SpellRebuild(state)
            end
            return spellID and state.byID[spellID] or nil
        end,
        GetSpellByName = function(_, name)
            if not state.built then
                S.SpellRebuild(state)
            end
            return name and state.byName[name] or nil
        end,
        Refresh = function()
            S.SpellRebuild(state)
            return state.snap
        end,
    }
end

---------------------------------------------------------------------------
-- QuestCache — debounced quest log snapshot (single coalesced 0.15s scan)
---------------------------------------------------------------------------

function S.ReadQuestObjectives(state, row)
    local objectives = row.objectives
    S.Wipe(objectives)
    if not C_QuestLog.GetQuestObjectives then return end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, row.questID)
    if not ok or S.Hidden(list) or type(list) ~= "table" then return end
    for i = 1, #list do
        local obj = list[i]
        if not S.Hidden(obj) and type(obj) == "table" then
            local n = state.objectiveCount + 1
            state.objectiveCount = n
            local entry = state.objectivePool[n] or {}
            state.objectivePool[n] = entry
            entry.questID, entry.index = row.questID, i
            entry.text, entry.type = S.Str(obj.text) or "", S.Str(obj.type)
            entry.numFulfilled, entry.numRequired = S.Num(obj.numFulfilled), S.Num(obj.numRequired)
            entry.finished = not S.Hidden(obj.finished) and obj.finished == true
            entry.itemID = S.Num(rawget(obj, "itemID")) or S.ItemID(entry.text)
            objectives[#objectives + 1] = entry
            if entry.itemID and not entry.finished and not row.isComplete then
                state.byItem[entry.itemID] = entry
            end
        end
    end
end

function S.BuildQuestsInto(state)
    S.Wipe(state.byItem)
    state.objectiveCount = 0
    local entries = state.entries
    local pool = state.entryPool
    local byID = state.byID
    S.Wipe(entries)
    S.Wipe(byID)

    local QL = C_QuestLog
    local num, zone, total = 0, "", nil
    if QL and QL.GetNumQuestLogEntries then
        local ok, n, quests = pcall(QL.GetNumQuestLogEntries)
        num = ok and S.Num(n) or 0
        total = ok and S.Num(quests) or nil
    end

    local count = 0
    for i = 1, num do
        local questID, title, level, isComplete, isHeader, isHidden
        if QL and QL.GetInfo then
            local ok, info = pcall(QL.GetInfo, i)
            if ok and type(info) == "table" and not S.Hidden(info) then
                isHeader = (not S.Hidden(info.isHeader)) and info.isHeader or false
                isHidden = (not S.Hidden(info.isHidden)) and info.isHidden or false
                questID = S.Num(info.questID)
                title = S.Str(info.title)
                if isHeader then zone = title or "" end
                level = S.Num(info.level) or S.Num(info.difficultyLevel) or 0
                if not isHeader and not isHidden and questID and questID > 0 and QL.IsComplete then
                    local okC, done = pcall(QL.IsComplete, questID)
                    isComplete = okC and not S.Hidden(done) and done and true or false
                end
            end
        end
        if not isHeader and not isHidden and questID and questID > 0 then
            count = count + 1
            local row = pool[count]
            if not row then
                row = { objectives = {} }
                pool[count] = row
            end
            row.zone = zone
            row.questID = questID
            row.index = i
            row.title = title or ""
            row.level = level or 0
            row.isComplete = isComplete and true or false
            S.ReadQuestObjectives(state, row)
            entries[count] = row
            byID[questID] = row
        end
    end

    local snap = state.snap
    snap.entries = entries
    snap.byID = byID
    snap.total = total or count
    snap.count = count
    snap.revision = (snap.revision or 0) + 1
    snap.byItem = state.byItem
    snap.time = (GetTime and S.Num(GetTime())) or 0
    return snap
end

function S.QuestRebuild(state)
    S.CancelRebuild(state)
    if state.rebuilding then
        state.again = true
        return
    end
    state.rebuilding = true
    state.snap = S.BuildQuestsInto(state)
    state.built = true
    state.rebuilding = false
    XiusCore:FireCallback("XIUS_QUESTLOG_UPDATED", state.snap)
    if state.again then
        state.again = false
        S.QuestSchedule(state)
    end
end

function S.QuestSchedule(state)
    S.QueueRebuild(state, 0.15, S.QuestRebuild)
end

function S.MakeQuestCache()
    local state = {
        pending = false,
        built = false,
        entries = {},
        entryPool = {},
        byID = {},
        byItem = {}, objectivePool = {},
        snap = { entries = {}, byID = {}, count = 0, time = 0, revision = 0 },
        frame = CreateFrame("Frame"),
    }
    state.frame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_QUEST_LOG_CHANGED" and (S.Hidden(unit) or (unit ~= nil and unit ~= "player")) then
            return
        end
        S.QuestSchedule(state)
    end)
    S.Register(state.frame, {
        "PLAYER_ENTERING_WORLD",
        "QUEST_LOG_UPDATE",
        "QUEST_ACCEPTED",
        "QUEST_REMOVED",
        "UNIT_QUEST_LOG_CHANGED",
    })
    S.QuestSchedule(state)
    return {
        frame = state.frame,
        IsPending = function() return state.built and state.pending ~= nil end,
        Get = function()
            if not state.built then
                S.QuestRebuild(state)
            end
            return state.snap
        end,
        GetRevision = function()
            if not state.built then S.QuestRebuild(state) end
            return state.snap.revision
        end,
        GetObjectives = function(_, questID)
            if not state.built then S.QuestRebuild(state) end
            local row = state.byID[S.Num(questID)]
            return row and row.objectives
        end,
        -- First unfinished match. Some Forever objectives only expose localized text.
        FindItemObjective = function(_, itemID, name)
            if not state.built then S.QuestRebuild(state) end
            local direct = state.byItem[S.Num(itemID)]
            if direct then return direct end
            name = S.Str(name)
            if not name then return end
            local needle = string.lower(name)
            for i = 1, state.objectiveCount do
                local obj = state.objectivePool[i]
                if not obj.finished and not state.byID[obj.questID].isComplete
                    and string.find(string.lower(obj.text), needle, 1, true) then
                    return obj
                end
            end
        end,
        GetByID = function(_, questID)
            if not state.built then
                S.QuestRebuild(state)
            end
            return questID and state.byID[questID] or nil
        end,
        IsOnQuest = function(_, questID)
            if not state.built then
                S.QuestRebuild(state)
            end
            return (questID and state.byID[questID]) ~= nil
        end,
        Refresh = function()
            S.QuestRebuild(state)
            return state.snap
        end,
    }
end

---------------------------------------------------------------------------
-- AuraCache — zero-alloc player helpful buffs & target player debuffs
---------------------------------------------------------------------------

function S.AurasRestricted()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
        if not ok or S.Hidden(v) then
            return true
        end
        return v == true
    end
    return false
end

local spellSecrecyCache = {}
local spellSecrecyCount = 0

function S.IsAuraSpellTrackable(spellID)
    spellID = S.Num(spellID)
    if not spellID then
        return false
    end
    local cached = spellSecrecyCache[spellID]
    if cached ~= nil then
        return cached
    end
    local result = false
    local neverSecret = Enum and Enum.SecrecyLevel and Enum.SecrecyLevel.NeverSecret
    if neverSecret ~= nil and C_Secrets and C_Secrets.GetSpellAuraSecrecy then
        local ok, level = pcall(C_Secrets.GetSpellAuraSecrecy, spellID)
        result = ok and (not S.Hidden(level)) and level == neverSecret
    end
    spellSecrecyCount = spellSecrecyCount + 1
    if spellSecrecyCount > 512 then
        wipe(spellSecrecyCache)
        spellSecrecyCount = 1
    end
    spellSecrecyCache[spellID] = result
    return result
end

function S.AuraUnitExists(unit)
    if unit == "player" then return true end
    if not UnitExists then return false end
    local ok, exists = pcall(UnitExists, unit)
    return ok and not S.Hidden(exists) and exists and true or false
end

function S.ReadDirectUnitAura(state, unit, spellID)
    unit = S.Str(unit)
    spellID = S.Num(spellID)
    if not unit or not spellID then
        return nil
    end
    if not (C_UnitAuras and (C_UnitAuras.GetUnitAuraBySpellID or (unit == "player" and C_UnitAuras.GetPlayerAuraBySpellID))) then
        return nil
    end
    if not S.AuraUnitExists(unit) or S.AurasRestricted() then
        return nil
    end
    local ok, aura
    if unit == "player" and C_UnitAuras.GetPlayerAuraBySpellID then
        ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
    end
    if ok and S.Hidden(aura) then return nil end
    if (not ok or aura == nil) and C_UnitAuras.GetUnitAuraBySpellID then
        ok, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, spellID)
    end
    if not ok or S.Hidden(aura) or type(aura) ~= "table" then
        return nil
    end
    local row = state.directAuraRow
    if not row then
        row = {}
        state.directAuraRow = row
    end
    row.spellId = S.Num(aura.spellId) or spellID
    row.name = S.Str(aura.name)
    row.icon = S.Num(aura.icon)
    row.expirationTime = S.Num(aura.expirationTime) or 0
    row.duration = S.Num(aura.duration) or 0
    row.applications = S.Num(aura.applications) or 0
    row.sourceUnit = S.Str(aura.sourceUnit)
    return row
end

-- One pooled helpful-aura snapshot per unit, including the player.
function S.ScanUnitHelpfulAuras(state, unit)
    local cache = state.unitCaches[unit]
    if not cache then
        cache = { unit = unit, byID = {}, byName = {}, metaByID = {}, metaByName = {},
            metaByIcon = {}, pool = {}, auras = {}, revision = 0 }
        state.unitCaches[unit] = cache
    end
    S.Wipe(cache.byID)
    S.Wipe(cache.byName)
    S.Wipe(cache.metaByID)
    S.Wipe(cache.metaByName)
    S.Wipe(cache.metaByIcon)
    S.Wipe(cache.auras)
    cache.secret = S.AurasRestricted()
    if not cache.secret and S.AuraUnitExists(unit) and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
            if not ok or S.Hidden(aura) then
                cache.secret = true
                break
            end
            if type(aura) ~= "table" then break end
            if S.Hidden(aura.spellId) then
                cache.secret = true
            else
                local sid, name, icon = S.Num(aura.spellId), S.Str(aura.name), S.Num(aura.icon)
                if sid or name or icon then
                    local n = #cache.auras + 1
                    local row = cache.pool[n] or {}
                    cache.pool[n], cache.auras[n] = row, row
                    row.spellId, row.name, row.icon = sid, name, icon
                    row.expirationTime = S.Num(aura.expirationTime) or 0
                    row.duration = S.Num(aura.duration) or 0
                    row.applications = S.Num(aura.applications) or 0
                    row.sourceUnit = S.Str(aura.sourceUnit)
                    row.auraInstanceID = S.Num(aura.auraInstanceID)
                    if sid then cache.byID[sid], cache.metaByID[sid] = true, row end
                    if name then cache.byName[name], cache.metaByName[name] = true, row end
                    if icon and not cache.metaByIcon[icon] then cache.metaByIcon[icon] = row end
                end
            end
        end
    end
    cache.dirty = false
    cache.revision = cache.revision + 1
    if unit == "player" then
        state.playerDirty, state.playerSecret = false, cache.secret
    end
    return cache
end

function S.ScanPlayerAuras(state)
    return S.ScanUnitHelpfulAuras(state, "player")
end

function S.ScanUnitPlayerDebuffs(unit, list, pool)
    S.Wipe(list)
    local n = 0
    if type(unit) ~= "string" or unit == "" then
        return list
    end
    if not S.AurasRestricted() and S.AuraUnitExists(unit) and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL|PLAYER")
            if not ok or type(aura) ~= "table" then
                break
            end
            if not S.Hidden(aura) then
                local nm = S.Str(aura.name)
                local expTime = S.Num(aura.expirationTime)
                local dur = S.Num(aura.duration) or 0
                local sid = S.Num(aura.spellId)
                if nm and expTime then
                    n = n + 1
                    local row = pool[n]
                    if not row then
                        row = {}
                        pool[n] = row
                    end
                    row.name = nm
                    row.spellId = sid
                    row.expirationTime = expTime
                    row.duration = dur
                    row.unit = unit
                    list[n] = row
                end
            end
        end
    end
    return list
end

function S.ScanTargetPlayerDebuffs(state)
    S.ScanUnitPlayerDebuffs("target", state.targetDebuffs, state.debuffPool)
    state.targetDirty = false
    return state.targetDebuffs
end

function S.AuraUnitCache(state, unit)
    local cache = state.debuffUnits[unit]
    if not cache then
        cache = { list = {}, pool = {}, dirty = true }
        state.debuffUnits[unit] = cache
    end
    return cache
end

function S.FillAuraUnits(state)
    local units = state.auraUnits
    S.Wipe(units)
    units[#units + 1] = "player"
    units[#units + 1] = "target"
    units[#units + 1] = "focus"
    if state.groupEnabled then
        for i = 1, 4 do
            units[#units + 1] = "party" .. i
        end
        for i = 1, 40 do
            units[#units + 1] = "raid" .. i
        end
    end
    if state.platesEnabled then
        for i = 1, 40 do
            units[#units + 1] = "nameplate" .. i
        end
    end
    return units
end

local AURA_UNIT_BATCH = 8

local function UnbindAuraFrames(state)
    if state.frame then
        pcall(state.frame.UnregisterEvent, state.frame, "UNIT_AURA")
    end
    local extra = state.auraBindFrames
    if type(extra) == "table" then
        for i = 1, #extra do
            pcall(extra[i].UnregisterEvent, extra[i], "UNIT_AURA")
        end
    end
end

local function AuraBindFrame(state, index)
    if index == 1 then
        return state.frame
    end
    state.auraBindFrames = state.auraBindFrames or {}
    local slot = index - 1
    local frame = state.auraBindFrames[slot]
    if not frame then
        frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", state.frame:GetScript("OnEvent"))
        state.auraBindFrames[slot] = frame
    end
    return frame
end

function S.BindAuraUnits(state)
    local frame = state.frame
    if not frame then
        return
    end
    UnbindAuraFrames(state)
    local units = S.FillAuraUnits(state)
    if not frame.RegisterUnitEvent then
        return
    end
    local batchIndex = 0
    local i = 1
    while i <= #units do
        local last = i + AURA_UNIT_BATCH - 1
        if last > #units then
            last = #units
        end
        batchIndex = batchIndex + 1
        local bindFrame = AuraBindFrame(state, batchIndex)
        local ok = bindFrame and pcall(bindFrame.RegisterUnitEvent, bindFrame, "UNIT_AURA", unpack(units, i, last))
        if not ok then
            -- Keep the unit filter. Do not fall back to unfiltered UNIT_AURA.
            for u = i, last do
                batchIndex = batchIndex + 1
                local one = AuraBindFrame(state, batchIndex)
                if one then
                    pcall(one.RegisterUnitEvent, one, "UNIT_AURA", units[u])
                end
            end
        end
        i = last + 1
    end
end

function S.MakeAuraCache()
    local state = {
        playerDirty = true,
        targetDirty = true,
        focusDirty = true,
        groupEnabled = false,
        groupOwners = {}, anonymousRefs = 0,
        platesEnabled = false,
        groupPending = false,
        unitAuraPending = false,
        playerByID = {},
        playerByName = {},
        playerMetaByID = {},
        playerMetaByName = {},
        playerMetaByIcon = {},
        playerAuraPool = {},
        unitCaches = {},
        targetDebuffs = {},
        debuffPool = {},
        debuffUnits = {},
        auraUnits = {},
        pendingUnits = {},
        frame = CreateFrame("Frame"),
    }
    state.unitCaches.player = { unit = "player", byID = state.playerByID, byName = state.playerByName,
        metaByID = state.playerMetaByID, metaByName = state.playerMetaByName, metaByIcon = state.playerMetaByIcon,
        pool = state.playerAuraPool, auras = {}, revision = 0, dirty = true }
    local function InvalidateUnit(unit)
        local helpful, harmful = state.unitCaches[unit], state.debuffUnits[unit]
        if helpful then helpful.dirty = true end
        if harmful then harmful.dirty = true end
        if unit == "player" then state.playerDirty = true end
        if unit == "target" then state.targetDirty = true end
        if unit == "focus" then state.focusDirty = true end
    end
    local function ScheduleGroupFire()
        if state.groupPending then
            return
        end
        state.groupPending = true
        S.After(0.15, function()
            state.groupPending = false
            if state.groupEnabled then XiusCore:FireCallback("XIUS_GROUP_AURA_UPDATED") end
        end)
    end
    local function ScheduleUnitAuraFire()
        if state.unitAuraPending then
            return
        end
        state.unitAuraPending = true
        local delay = 0.05
        if S.CombatLockdown and S.CombatLockdown() then
            delay = 0.12
        end
        S.After(delay, function()
            state.unitAuraPending = false
            for unit in pairs(state.pendingUnits) do
                state.pendingUnits[unit] = nil
                XiusCore:FireCallback("XIUS_UNIT_AURA_UPDATED", unit)
            end
        end)
    end
    state.frame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_AURA" then
            if S.Hidden(unit) then
                return
            end
            unit = S.Str(unit)
            if not unit then
                return
            end
            InvalidateUnit(unit)
            if unit == "player" then
                XiusCore:FireCallback("XIUS_PLAYER_AURA_UPDATED")
            elseif state.groupEnabled and (unit:sub(1, 5) == "party" or unit:sub(1, 4) == "raid") then
                ScheduleGroupFire()
            end
            state.pendingUnits[unit] = true
            ScheduleUnitAuraFire()
        elseif event == "PLAYER_TARGET_CHANGED" then
            InvalidateUnit("target")
            XiusCore:FireCallback("XIUS_TARGET_CHANGED")
        elseif event == "PLAYER_FOCUS_CHANGED" then
            InvalidateUnit("focus")
            XiusCore:FireCallback("XIUS_UNIT_AURA_UPDATED", "focus")
        elseif event == "GROUP_ROSTER_UPDATE" then
            for token in pairs(state.unitCaches) do
                if token:match("^party") or token:match("^raid") then InvalidateUnit(token) end
            end
            for token, cache in pairs(state.debuffUnits) do
                if token:match("^party") or token:match("^raid") then cache.dirty = true end
            end
            if state.groupEnabled then
                ScheduleGroupFire()
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            for token, cache in pairs(state.unitCaches) do
                if cache.secret then InvalidateUnit(token) end
            end
            state.targetDirty = true
            for _, cache in pairs(state.debuffUnits) do cache.dirty = true end
        else
            state.playerDirty = true
            state.targetDirty = true
            state.focusDirty = true
            for _, c in pairs(state.unitCaches) do
                c.dirty = true
            end
            for _, cache in pairs(state.debuffUnits) do
                cache.dirty = true
            end
        end
    end)
    S.Register(state.frame, { "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_REGEN_ENABLED" })
    S.BindAuraUnits(state)
    -- Named subscriptions are idempotent. Preserve both dot and colon legacy calls.
    local api
    local function EnableGroupAuras(self, owner)
        if self ~= api then owner = self end
        if owner == nil then
            state.anonymousRefs = state.anonymousRefs + 1
        else
            state.groupOwners[owner] = true
        end
        if state.groupEnabled then
            return
        end
        state.groupEnabled = true
        for token in pairs(state.unitCaches) do
            if token:match("^party") or token:match("^raid") then InvalidateUnit(token) end
        end
        for token, cache in pairs(state.debuffUnits) do
            if token:match("^party") or token:match("^raid") then cache.dirty = true end
        end
        S.BindAuraUnits(state)
        pcall(state.frame.RegisterEvent, state.frame, "GROUP_ROSTER_UPDATE")
    end
    local function DisableGroupAuras(self, owner)
        if self ~= api then owner = self end
        if owner ~= nil then
            state.groupOwners[owner] = nil
        elseif state.anonymousRefs > 0 then
            state.anonymousRefs = state.anonymousRefs - 1
        end
        if not state.groupEnabled or state.anonymousRefs > 0 or next(state.groupOwners) then
            return
        end
        state.groupEnabled = false
        pcall(state.frame.UnregisterEvent, state.frame, "GROUP_ROSTER_UPDATE")
        S.BindAuraUnits(state)
    end
    local function EnableNameplateAuras()
        if state.platesEnabled then
            return
        end
        state.platesEnabled = true
        S.BindAuraUnits(state)
    end
    local function DisableNameplateAuras()
        if not state.platesEnabled then
            return
        end
        state.platesEnabled = false
        S.BindAuraUnits(state)
    end
    local function GetUnitSnapshot(_, unit)
        unit = S.Str(unit)
        if not unit then return end
        if not state.groupEnabled and (unit:match("^party") or unit:match("^raid")) then
            EnableGroupAuras()
        end
        local cache = state.unitCaches[unit]
        if not cache or cache.dirty then return S.ScanUnitHelpfulAuras(state, unit) end
        return cache
    end
    api = {
        GetUnitSnapshot = GetUnitSnapshot,
        InvalidateUnit = function(_, unit)
            unit = S.Str(unit)
            if unit then InvalidateUnit(unit) end
        end,
        frame = state.frame,
        EnableGroupAuras = EnableGroupAuras,
        DisableGroupAuras = DisableGroupAuras,
        HasPlayerAura = function(_, spellID, fallbackName)
            if S.Hidden(spellID) or S.Hidden(fallbackName) then return false end
            if state.playerDirty then
                S.ScanPlayerAuras(state)
            end
            if spellID and state.playerByID[spellID] then
                return true
            end
            if fallbackName and state.playerByName[fallbackName] then
                return true
            end
            return false
        end,
        GetPlayerAuraInfo = function(_, spellID, fallbackName)
            if S.Hidden(spellID) or S.Hidden(fallbackName) then return nil end
            if state.playerDirty then
                S.ScanPlayerAuras(state)
            end
            if spellID and state.playerMetaByID[spellID] then
                return state.playerMetaByID[spellID]
            end
            if fallbackName and state.playerMetaByName[fallbackName] then
                return state.playerMetaByName[fallbackName]
            end
            return nil
        end,
        GetPlayerAuraByIcon = function(_, iconID)
            if S.Hidden(iconID) then return nil end
            if state.playerDirty then
                S.ScanPlayerAuras(state)
            end
            return iconID and state.playerMetaByIcon[iconID] or nil
        end,
        GetPlayerAuras = function()
            if state.playerDirty then
                S.ScanPlayerAuras(state)
            end
            return state.playerByID, state.playerByName
        end,
        ArePlayerAurasSecret = function()
            if S.AurasRestricted() then
                return true
            end
            if state.playerDirty then
                S.ScanPlayerAuras(state)
            end
            return state.playerSecret == true
        end,
        AreAurasRestricted = function()
            return S.AurasRestricted()
        end,
        IsSpellTrackable = function(_, spellID)
            return S.IsAuraSpellTrackable(spellID)
        end,
        GetUnitAuraBySpellID = function(_, unit, spellID)
            return S.ReadDirectUnitAura(state, unit, spellID)
        end,
        GetUnitAuraInfo = function(_, unit, spellID, fallbackName)
            spellID, fallbackName = S.Num(spellID), S.Str(fallbackName)
            if not spellID and not fallbackName then return nil end
            local cache = GetUnitSnapshot(nil, unit)
            if not cache then return nil end
            return cache.metaByID[spellID] or cache.metaByName[fallbackName]
        end,
        GetWeaponEnchants = function()
            if type(GetWeaponEnchantInfo) ~= "function" then
                return false, 0, 0, nil, false, 0, 0, nil
            end
            local ok, hasMH, mhExp, mhChg, mhID, hasOH, ohExp, ohChg, ohID = pcall(GetWeaponEnchantInfo)
            if not ok then
                return false, 0, 0, nil, false, 0, 0, nil
            end
            local mh = (not S.Hidden(hasMH)) and hasMH and true or false
            local oh = (not S.Hidden(hasOH)) and hasOH and true or false
            return mh, S.Num(mhExp) or 0, S.Num(mhChg) or 0, S.Num(mhID),
                oh, S.Num(ohExp) or 0, S.Num(ohChg) or 0, S.Num(ohID)
        end,
        GetTargetPlayerDebuffs = function()
            if state.targetDirty then
                S.ScanTargetPlayerDebuffs(state)
            end
            return state.targetDebuffs
        end,
        GetUnitPlayerDebuffs = function(_, unit)
            unit = S.Str(unit)
            if not unit then
                return nil
            end
            if unit == "target" then
                if state.targetDirty then
                    S.ScanTargetPlayerDebuffs(state)
                end
                return state.targetDebuffs
            end
            local cache = S.AuraUnitCache(state, unit)
            if cache.dirty or (unit == "focus" and state.focusDirty) then
                S.ScanUnitPlayerDebuffs(unit, cache.list, cache.pool)
                cache.dirty = false
                if unit == "focus" then
                    state.focusDirty = false
                end
            end
            return cache.list
        end,
        EnableNameplateAuras = function()
            EnableNameplateAuras()
        end,
        DisableNameplateAuras = function()
            DisableNameplateAuras()
        end,
        Refresh = function(_, unit)
            if S.Hidden(unit) then return end
            if unit then
                unit = S.Str(unit)
                if not unit then return end
                InvalidateUnit(unit)
            end
            if not unit or unit == "player" then
                S.ScanPlayerAuras(state)
            end
            if not unit or unit == "target" then
                S.ScanTargetPlayerDebuffs(state)
            end
            if unit and unit ~= "player" and unit ~= "target" then
                S.ScanUnitHelpfulAuras(state, unit)
                local cache = S.AuraUnitCache(state, unit)
                S.ScanUnitPlayerDebuffs(unit, cache.list, cache.pool)
                cache.dirty = false
            end
        end,
    }
    return api
end

---------------------------------------------------------------------------
-- PlayerMeta — one player name/class/level snapshot
---------------------------------------------------------------------------

function S.MakePlayerMeta()
    local snap = {
        name = nil,
        surname = nil,
        fullName = nil,
        realm = nil,
        guid = nil,
        charKey = nil,
        class = nil,
        level = 0,
        time = 0,
    }
    local dirty = true
    local frame = CreateFrame("Frame")
    local function Rebuild()
        local name, second, realm
        if GetRealmName then
            local ok, r = pcall(GetRealmName)
            realm = ok and S.Str(r) or nil
        end
        if UnitFullName then
            local ok, n, r = pcall(UnitFullName, "player")
            if ok then
                name = S.Str(n)
                second = S.Str(r)
            end
        end
        if not name and UnitName then
            local ok, n, s = pcall(UnitName, "player")
            if ok then
                name = S.Str(n)
                if not second then
                    second = S.Str(s)
                end
            end
        end
        local surname
        if second and second ~= "" and (not realm or second ~= realm) then
            surname = second
        elseif not realm and second and second ~= "" then
            realm = second
        end
        local fullName = name
        if name and surname and surname ~= "" then
            fullName = name .. " " .. surname
        end
        local guid
        if UnitGUID then
            local ok, g = pcall(UnitGUID, "player")
            guid = ok and S.Str(g) or nil
        end
        local charKey = guid
        if not charKey or charKey == "" then
            if fullName and realm and realm ~= "" then
                charKey = fullName .. "-" .. realm
            else
                charKey = fullName
            end
        end
        local classFile
        if UnitClass then
            local ok, _, cf = pcall(UnitClass, "player")
            classFile = ok and S.Str(cf) or nil
        end
        local level = 0
        if UnitLevel then
            local ok, lv = pcall(UnitLevel, "player")
            level = (ok and S.Num(lv)) or 0
        end
        snap.name = name
        snap.surname = surname
        snap.fullName = fullName
        snap.realm = realm
        snap.guid = guid
        snap.charKey = charKey
        snap.class = classFile
        snap.level = level
        snap.time = (GetTime and S.Num(GetTime())) or 0
        dirty = false
        XiusCore:FireCallback("XIUS_PLAYER_META_UPDATED", snap)
        return snap
    end
    frame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_NAME_UPDATE" then
            local u = S.Str(unit)
            if u and u ~= "player" then
                return
            end
        end
        dirty = true
        Rebuild()
    end)
    S.Register(frame, { "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "UNIT_NAME_UPDATE" })
    return {
        frame = frame,
        Get = function()
            if dirty then
                Rebuild()
            end
            return snap
        end,
        GetCharKey = function()
            if dirty then
                Rebuild()
            end
            return snap.charKey
        end,
        Refresh = Rebuild,
    }
end

-- Shared Forever-safe character key helper: prefers UnitGUID("player") so alts
-- sharing a first name never collide in SavedVariables, with First+Surname /
-- Name-Realm fallback only if GUID is unavailable.
function XiusCore:GetCharacterKey(guidOnly)
    local guid
    if UnitGUID then
        local ok, g = pcall(UnitGUID, "player")
        guid = ok and S.Str(g) or nil
    end
    if guid and guid ~= "" then
        return guid
    end
    if guidOnly then return nil end
    local meta = self.UseService and self:UseService("PlayerMeta")
    if meta and meta.Get then
        local snap = meta:Get()
        if snap and snap.charKey and snap.charKey ~= "" then
            return snap.charKey
        end
    end
    local first, second
    if UnitFullName then
        local ok, n, s = pcall(UnitFullName, "player")
        if ok then
            first = S.Str(n)
            second = S.Str(s)
        end
    end
    if not first and UnitName then
        local ok, n, s = pcall(UnitName, "player")
        if ok then
            first = S.Str(n)
            second = second or S.Str(s)
        end
    end
    local realm = GetRealmName and select(2, pcall(GetRealmName)) or nil
    realm = S.Str(realm)
    if first and first ~= "" then
        if second and second ~= "" and (not realm or second ~= realm) then
            return first .. " " .. second
        end
        if realm and realm ~= "" then
            return first .. "-" .. realm
        end
        return first
    end
    return nil
end

function XiusCore:IsCurrentCharacterKey(key)
    key = S.Str(key)
    if not key or key == "" then
        return false
    end
    local current = self:GetCharacterKey()
    if current and key == current then
        return true
    end
    local meta = self.UseService and self:UseService("PlayerMeta")
    local snap = meta and meta.Get and meta:Get() or nil
    if snap then
        if snap.fullName and key == snap.fullName then
            return true
        end
        if snap.fullName and snap.realm and key == (snap.fullName .. "-" .. snap.realm) then
            return true
        end
        if snap.name and snap.realm and key == (snap.name .. "-" .. snap.realm) then
            return true
        end
    end
    return false
end

---------------------------------------------------------------------------
-- ItemMetaCache — bounded item name/quality/iLvl/type lookups
---------------------------------------------------------------------------

function S.MakeItemMetaCache()
    local cache = {}
    local count = 0
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, _, itemID)
        itemID = S.Num(itemID)
        if not itemID then
            return
        end
        local needle = "item:" .. itemID
        for key in pairs(cache) do
            if key == itemID or key == ("id:" .. itemID) or (type(key) == "string" and key:find(needle, 1, true)) then
                cache[key] = nil
                if count > 0 then
                    count = count - 1
                end
            end
        end
    end)
    pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
    local function Read(query)
        local name, quality, itemLevel, itemType, subType, equipLoc, icon, classID, link
        if C_Item and C_Item.GetItemInfo then
            local ok, n, itemLink, q, iLvl, _, iType, iSub, _, iEquip, iTex, _, iClass = pcall(C_Item.GetItemInfo, query)
            if ok then
                name = S.Str(n)
                link = S.Str(itemLink)
                quality = S.Num(q)
                itemLevel = S.Num(iLvl)
                itemType = S.Str(iType)
                subType = S.Str(iSub)
                equipLoc = S.Str(iEquip)
                icon = S.Num(iTex) or S.Str(iTex)
                classID = S.Num(iClass)
            end
        elseif GetItemInfo then
            local ok, n, itemLink, q, iLvl, _, iType, iSub, _, iEquip, iTex, _, iClass = pcall(GetItemInfo, query)
            if ok then
                name = S.Str(n)
                link = S.Str(itemLink)
                quality = S.Num(q)
                itemLevel = S.Num(iLvl)
                itemType = S.Str(iType)
                subType = S.Str(iSub)
                equipLoc = S.Str(iEquip)
                icon = S.Num(iTex) or S.Str(iTex)
                classID = S.Num(iClass)
            end
        end
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, _, iType, iSub, iEquip, iTex, iClass = pcall(C_Item.GetItemInfoInstant, query)
            if ok then
                itemType = itemType or S.Str(iType)
                subType = subType or S.Str(iSub)
                equipLoc = equipLoc or S.Str(iEquip)
                icon = icon or S.Num(iTex) or S.Str(iTex)
                classID = classID or S.Num(iClass)
            end
        end
        if link and C_Item and C_Item.GetDetailedItemLevelInfo then
            local ok, eff = pcall(C_Item.GetDetailedItemLevelInfo, link)
            local n = ok and S.Num(eff)
            if n and n > 0 then
                itemLevel = n
            end
        end
        return name, quality, itemLevel, itemType, subType, equipLoc, icon, classID, link
    end
    return {
        frame = frame,
        Get = function(_, linkOrID)
            local key = S.Str(linkOrID) or (S.Num(linkOrID) and ("id:" .. S.Num(linkOrID)))
            if not key then
                return nil
            end
            local hit = cache[key]
            if hit then
                return hit
            end
            local query = S.Str(linkOrID) or S.Num(linkOrID)
            local name, quality, itemLevel, itemType, subType, equipLoc, icon, classID, link = Read(query)
            if not name then
                local itemID = S.ResolveItemID and S.ResolveItemID(linkOrID)
                if itemID and C_Item and C_Item.RequestLoadItemDataByID then
                    pcall(C_Item.RequestLoadItemDataByID, itemID)
                end
                return nil
            end
            local row = {
                name = name,
                quality = quality,
                itemLevel = itemLevel,
                itemType = itemType,
                subType = subType,
                equipLoc = equipLoc,
                icon = icon,
                classID = classID,
                link = link,
            }
            if count >= 512 then
                S.Wipe(cache)
                count = 0
            end
            cache[key] = row
            count = count + 1
            return row
        end,
        Clear = function()
            S.Wipe(cache)
            count = 0
        end,
    }
end

---------------------------------------------------------------------------
-- MoneyBus — one PLAYER_MONEY snapshot
---------------------------------------------------------------------------

function S.MakeMoneyBus()
    local copper = nil
    local pending = false
    local frame = CreateFrame("Frame")
    local function Read()
        if GetMoney then
            local ok, value = pcall(GetMoney)
            copper = (ok and S.Num(value)) or copper
        end
        XiusCore:FireCallback("XIUS_MONEY_UPDATED", copper)
        return copper
    end
    frame:SetScript("OnEvent", function()
        if pending then
            return
        end
        pending = true
        S.After(0.05, function()
            pending = false
            Read()
        end)
    end)
    S.Register(frame, { "PLAYER_ENTERING_WORLD", "PLAYER_MONEY" })
    return {
        frame = frame,
        Get = function()
            if copper == nil then
                Read()
            end
            return copper or 0
        end,
        Refresh = Read,
    }
end

---------------------------------------------------------------------------
-- CombatFeed — kill/death chat and PARTY_KILL. Never registers CLEU.
---------------------------------------------------------------------------

function S.MakeCombatFeed()
    local frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, event, ...)
        XiusCore:FireCallback("XIUS_COMBAT_FEED", event, ...)
    end)
    S.Register(frame, {
        "PARTY_KILL",
        "CHAT_MSG_COMBAT_HOSTILE_DEATH",
        "CHAT_MSG_COMBAT_XP_GAIN",
        "CHAT_MSG_COMBAT_HONOR_GAIN",
        "PLAYER_PVP_KILLS_CHANGED",
    })
    if frame.RegisterUnitEvent then
        pcall(frame.RegisterUnitEvent, frame, "UNIT_DIED", "target")
    else
        pcall(frame.RegisterEvent, frame, "UNIT_DIED")
    end
    return {
        frame = frame,
    }
end

---------------------------------------------------------------------------
-- Shared Xius service names and the dormant factories
---------------------------------------------------------------------------

XiusCore.Service = {
    ItemScanner = "ItemScanner",
    InventoryCache = "InventoryCache",
    SpecTracker = "SpecTracker",
    TooltipBus = "TooltipBus",
    SecretValue = "SecretValue",
    CombatGate = "CombatGate",
    ZoneBus = "ZoneBus",
    ProfessionCache = "ProfessionCache",
    RosterBus = "RosterBus",
    GuildRosterCache = "GuildRosterCache",
    SpellCache = "SpellCache",
    QuestCache = "QuestCache",
    AuraCache = "AuraCache",
    PlayerMeta = "PlayerMeta",
    ItemMetaCache = "ItemMetaCache",
    MoneyBus = "MoneyBus",
    CombatFeed = "CombatFeed",
}

XiusCore.Callback = {
    Inventory = "XIUS_INVENTORY_UPDATED",
    Gear = "XIUS_GEAR_UPDATED",
    Spec = "XIUS_SPEC_UPDATED",
    Zone = "XIUS_ZONE_UPDATED",
    Professions = "XIUS_PROFESSIONS_UPDATED",
    Roster = "XIUS_ROSTER_UPDATED",
    GuildRoster = "XIUS_GUILD_ROSTER_UPDATED",
    Spells = "XIUS_SPELLS_UPDATED",
    QuestLog = "XIUS_QUESTLOG_UPDATED",
    PlayerAura = "XIUS_PLAYER_AURA_UPDATED",
    GroupAura = "XIUS_GROUP_AURA_UPDATED",
    UnitAura = "XIUS_UNIT_AURA_UPDATED",
    TargetChanged = "XIUS_TARGET_CHANGED",
    CombatEnter = "XIUS_COMBAT_ENTER",
    CombatLeave = "XIUS_COMBAT_LEAVE",
    PlayerMeta = "XIUS_PLAYER_META_UPDATED",
    Money = "XIUS_MONEY_UPDATED",
    CombatFeed = "XIUS_COMBAT_FEED",
    OpenInstanceBoss = "XIUS_OPEN_INSTANCE_BOSS",
    SaveGearSet = "XIUS_SAVE_GEARSET",
}

XiusCore:RegisterService("ItemScanner", S.MakeItemScanner)
XiusCore:RegisterService("InventoryCache", S.MakeInventory)
XiusCore:RegisterService("SpecTracker", S.MakeSpec)
XiusCore:RegisterService("TooltipBus", S.MakeTooltipBus)
XiusCore:RegisterService("SecretValue", S.MakeSecretValue)
XiusCore:RegisterService("CombatGate", S.MakeCombatGate)
XiusCore:RegisterService("ZoneBus", S.MakeZoneBus)
XiusCore:RegisterService("ProfessionCache", S.MakeProfessionCache)
XiusCore:RegisterService("RosterBus", S.MakeRosterBus)
XiusCore:RegisterService("GuildRosterCache", S.MakeGuildRosterCache)
XiusCore:RegisterService("SpellCache", S.MakeSpellCache)
XiusCore:RegisterService("QuestCache", S.MakeQuestCache)
XiusCore:RegisterService("AuraCache", S.MakeAuraCache)
XiusCore:RegisterService("PlayerMeta", S.MakePlayerMeta)
XiusCore:RegisterService("ItemMetaCache", S.MakeItemMetaCache)
XiusCore:RegisterService("MoneyBus", S.MakeMoneyBus)
XiusCore:RegisterService("CombatFeed", S.MakeCombatFeed)

---------------------------------------------------------------------------
-- Shared item value helpers
-- Vendor sell cache + optional market-price provider. Addons that scan the
-- auction house can register a provider later; the default hook returns nil.
---------------------------------------------------------------------------

S.itemValue = S.itemValue or {
    vendor = {},
    names = {},
    quality = {},
    provider = nil,
    frame = nil,
}

function S.ResolveItemID(itemIDOrLink)
    local asNum = S.Num(itemIDOrLink)
    if asNum and asNum > 0 then
        return asNum
    end
    local text = S.Str(itemIDOrLink)
    if not text then
        return nil
    end
    local fromLink = S.ItemID(text)
    if fromLink then
        return fromLink
    end
    return S.Num(text)
end

function S.EnsureItemValueCache()
    local cache = S.itemValue
    if cache.frame then
        return cache
    end
    local frame = CreateFrame("Frame")
    pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
    frame:SetScript("OnEvent", function(_, _, itemID)
        itemID = S.Num(itemID)
        if not itemID then
            return
        end
        cache.vendor[itemID] = nil
        cache.names[itemID] = nil
        cache.quality[itemID] = nil
    end)
    cache.frame = frame
    return cache
end

function S.ReadItemInfo(itemID)
    itemID = S.Num(itemID)
    if not itemID then
        return nil, nil, nil, nil
    end
    local cache = S.EnsureItemValueCache()
    if cache.vendor[itemID] ~= nil then
        return cache.names[itemID], cache.vendor[itemID], cache.quality[itemID], itemID
    end
    local name, sell, quality, link
    if C_Item and C_Item.GetItemInfo then
        local ok, n, itemLink, q, _, _, _, _, _, _, _, vendorPrice = pcall(C_Item.GetItemInfo, itemID)
        if ok then
            name = S.Str(n)
            link = S.Str(itemLink)
            quality = S.Num(q)
            sell = S.Num(vendorPrice)
        end
    elseif GetItemInfo then
        local ok, n, itemLink, q, _, _, _, _, _, _, _, vendorPrice = pcall(GetItemInfo, itemID)
        if ok then
            name = S.Str(n)
            link = S.Str(itemLink)
            quality = S.Num(q)
            sell = S.Num(vendorPrice)
        end
    end
    if name or sell then
        cache.names[itemID] = name
        cache.vendor[itemID] = sell or 0
        cache.quality[itemID] = quality
    elseif C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return name, sell, quality, link
end

function XiusCore:SetMarketPriceProvider(provider)
    if type(provider) == "function" then
        S.itemValue.provider = provider
    else
        S.itemValue.provider = nil
    end
end

function XiusCore:GetMarketPrice(itemIDOrLink)
    local provider = S.itemValue and S.itemValue.provider
    if type(provider) ~= "function" then
        return nil
    end
    local ok, price = pcall(provider, itemIDOrLink)
    price = ok and S.Num(price) or nil
    if price and price > 0 then
        return price
    end
    return nil
end

function XiusCore:ReadHitPercents()
    return S.ReadHitPercents()
end

function XiusCore:HitCapForRole(role)
    return S.HitCapForRole(role)
end

function XiusCore:HitRatingPerPercent(kind)
    return S.HitRatingPerPercent(kind)
end

function XiusCore:UsefulHitAmount(itemAmount, equippedAmount, livePct, capPct, ratingPerPct)
    return S.UsefulHitAmount(itemAmount, equippedAmount, livePct, capPct, ratingPerPct)
end

function XiusCore:GetVendorSellPrice(itemIDOrLink)
    local itemID = S.ResolveItemID(itemIDOrLink)
    if not itemID then
        return 0
    end
    local _, sell = S.ReadItemInfo(itemID)
    return S.Num(sell) or 0
end

function XiusCore:GetItemNameCached(itemIDOrLink)
    local itemID = S.ResolveItemID(itemIDOrLink)
    if not itemID then
        return nil
    end
    local name = S.ReadItemInfo(itemID)
    return name
end

function XiusCore:GetItemQualityCached(itemIDOrLink)
    local itemID = S.ResolveItemID(itemIDOrLink)
    if not itemID then
        return nil
    end
    local _, _, quality = S.ReadItemInfo(itemID)
    return quality
end

function XiusCore:FormatMoney(copper)
    copper = floor(S.Num(copper) or 0)
    local sign = ""
    if copper < 0 then
        sign = "-"
        copper = abs(copper)
    end
    if GetCoinTextureString then
        local ok, text = pcall(GetCoinTextureString, copper, 12)
        if ok then
            text = S.Str(text)
            if text then
                return sign .. text
            end
        end
    end
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        local ok, text = pcall(C_CurrencyInfo.GetCoinTextureString, copper, 12)
        if ok then
            text = S.Str(text)
            if text then
                return sign .. text
            end
        end
    end
    local g = floor(copper / 10000)
    local s = floor((copper % 10000) / 100)
    local c = copper % 100
    return format("%s%dg %ds %dc", sign, g, s, c)
end
