--[[
    Xius Core - Bundle-Safe Merchant Auto-Restock (WoW Forever 1.60.1)
    Opt-in per-character merchant restock helper using C_Item.GetItemCount and
    C_MerchantFrame APIs, polling BAG_UPDATE deltas with a stall counter so
    inconsistent bundle/stack returns on Forever 1.60.1 never over-buy.
    Disabled by default until enabled and configured by the user.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local floor = math.floor
local max = math.max
local min = math.min
local gmatch = string.gmatch
local match = string.match
local format = string.format
local concat = table.concat
local sort = table.sort

local CreateFrame = CreateFrame
local C_Item = C_Item
local C_Container = C_Container
local C_Timer = C_Timer

local MR = {}
ns.MerchantRestock = MR
if _G.XiusCore then
    _G.XiusCore.MerchantRestock = MR
end

local merchantOpen = false
local activeBuyFrame = nil

local function IsSecret(v)
    local fn = _G.issecretvalue
    if type(fn) == "function" then
        local ok, res = pcall(fn, v)
        if ok and res then
            return true
        end
    end
    return false
end

local function SafeStr(v)
    if type(v) ~= "string" or IsSecret(v) then
        return nil
    end
    return v
end

local function SafeNum(v)
    if type(v) ~= "number" or IsSecret(v) then
        return nil
    end
    return v
end

local function InCombat()
    if _G.InCombatLockdown then
        local ok, locked = pcall(_G.InCombatLockdown)
        if ok and locked then
            return true
        end
    end
    return false
end

local function CharKey()
    local core = _G.XiusCore
    if type(core) == "table" and type(core.GetCharacterKey) == "function" then
        local k = core:GetCharacterKey()
        if k and k ~= "" then
            return k
        end
    end
    if _G.UnitGUID then
        local ok, g = pcall(_G.UnitGUID, "player")
        local sg = ok and SafeStr(g) or nil
        if sg and sg ~= "" then
            return sg
        end
    end
    return "default"
end

local function EnsureDB()
    local root = _G.XiusUIDB
    if type(root) ~= "table" then
        return nil
    end
    if type(root.qol) ~= "table" then
        root.qol = {}
    end
    local qol = root.qol
    if qol.restockEnabled == nil then
        qol.restockEnabled = false
    end
    if type(qol.restockByChar) ~= "table" then
        qol.restockByChar = {}
    end
    local ck = CharKey()
    if type(qol.restockByChar[ck]) ~= "table" then
        qol.restockByChar[ck] = {}
    end
    return qol, qol.restockByChar[ck]
end

function MR.IsEnabled()
    local qol = EnsureDB()
    return (qol and qol.restockEnabled == true) and true or false
end

function MR.SetEnabled(val)
    local qol = EnsureDB()
    if qol then
        qol.restockEnabled = val and true or false
    end
end

function MR.GetList()
    local _, list = EnsureDB()
    return list or {}
end

function MR.FormatListText()
    local list = MR.GetList()
    local ids = {}
    for id, qty in pairs(list) do
        local nId = tonumber(id)
        local nQty = tonumber(qty)
        if nId and nQty and nQty > 0 then
            ids[#ids + 1] = nId
        end
    end
    sort(ids)
    local parts = {}
    for i = 1, #ids do
        parts[#parts + 1] = tostring(ids[i]) .. ":" .. tostring(list[ids[i]])
    end
    return concat(parts, ", ")
end

function MR.SetListFromText(text)
    local qol = EnsureDB()
    if not qol then
        return
    end
    local nextList = {}
    if type(text) == "string" then
        for idStr, qtyStr in gmatch(text, "(%d+)%s*:%s*(%d+)") do
            local id = tonumber(idStr)
            local qty = tonumber(qtyStr)
            if id and id > 0 and qty and qty > 0 then
                nextList[id] = qty
            end
        end
    end
    qol.restockByChar[CharKey()] = nextList
end

function MR.ClearList()
    local qol = EnsureDB()
    if qol then
        qol.restockByChar[CharKey()] = {}
    end
end

function MR.CountItem(itemID)
    if C_Item and type(C_Item.GetItemCount) == "function" then
        local ok, c = pcall(C_Item.GetItemCount, itemID, false)
        local n = ok and SafeNum(c) or nil
        if n then
            return n
        end
    end
    if type(_G.GetItemCount) == "function" then
        local ok, c = pcall(_G.GetItemCount, itemID, false)
        local n = ok and SafeNum(c) or nil
        if n then
            return n
        end
    end
    return 0
end

local function MerchantNumItems()
    local cm = _G.C_MerchantFrame
    if type(cm) == "table" and type(cm.GetNumItems) == "function" then
        local ok, n = pcall(cm.GetNumItems)
        local sn = ok and SafeNum(n) or nil
        if sn then
            return sn
        end
    end
    if type(_G.GetMerchantNumItems) == "function" then
        local ok, n = pcall(_G.GetMerchantNumItems)
        return (ok and SafeNum(n)) or 0
    end
    return 0
end

local function MerchantItemInfo(index)
    local cm = _G.C_MerchantFrame
    if type(cm) == "table" and type(cm.GetItemInfo) == "function" then
        local ok, t = pcall(cm.GetItemInfo, index)
        if ok and type(t) == "table" and not IsSecret(t) then
            ---@type any
            local info = t
            return SafeStr(info.name), SafeNum(info.price), SafeNum(info.stackCount),
                SafeNum(info.numAvailable), info.isPurchasable, info.hasExtendedCost
        end
    end
    if type(_G.GetMerchantItemInfo) == "function" then
        local ok, name, _, price, stackCount, numAvail, isPurchasable, _, hasExt = pcall(_G.GetMerchantItemInfo, index)
        if ok then
            return SafeStr(name), SafeNum(price), SafeNum(stackCount),
                SafeNum(numAvail), isPurchasable, hasExt
        end
    end
    return nil
end

local function MerchantItemID(index)
    if type(_G.GetMerchantItemID) == "function" then
        local ok, id = pcall(_G.GetMerchantItemID, index)
        local sid = ok and SafeNum(id) or nil
        if sid and sid > 0 then
            return sid
        end
    end
    if type(_G.GetMerchantItemLink) == "function" then
        local ok, link = pcall(_G.GetMerchantItemLink, index)
        local sl = ok and SafeStr(link) or nil
        if sl then
            return tonumber(match(sl, "item:(%d+)"))
        end
    end
    return nil
end

local function BuyMerchantSlot(index, qty)
    local cm = _G.C_MerchantFrame
    if type(_G.BuyMerchantItem) == "function" then
        return pcall(_G.BuyMerchantItem, index, qty)
    end
    if type(cm) == "table" and type(cm.BuyItem) == "function" then
        return pcall(cm.BuyItem, index, qty)
    end
    return false
end

local function ScanBagCountsByName()
    local byName = {}
    local numSlotsFn = C_Container and C_Container.GetContainerNumSlots
    local itemInfoFn = C_Container and C_Container.GetContainerItemInfo
    if type(numSlotsFn) ~= "function" or type(itemInfoFn) ~= "function" then
        return byName
    end
    for bag = 0, 4 do
        local okS, slots = pcall(numSlotsFn, bag)
        slots = okS and SafeNum(slots) or 0
        for slot = 1, slots do
            local okI, info = pcall(itemInfoFn, bag, slot)
            if okI and type(info) == "table" and not IsSecret(info) then
                local link = SafeStr(info.hyperlink)
                local count = SafeNum(info.stackCount) or 1
                if link then
                    local nm = match(link, "%[(.-)%]")
                    if nm then
                        byName[nm] = (byName[nm] or 0) + count
                    end
                end
            end
        end
    end
    return byName
end

-- Bundle-safe purchase loop: orders at most GetMerchantItemMaxStack(index) per batch,
-- waits for BAG_UPDATE deltas + stall counter so Forever 1.60.1 bundle quirks never over-buy.
function MR.BuyItems(index, itemID, wantCount, done)
    done = done or function() end
    if InCombat() or not merchantOpen or not itemID or (wantCount or 0) <= 0 then
        done(0)
        return
    end
    local cap = nil
    if type(_G.GetMerchantItemMaxStack) == "function" then
        local okC, c = pcall(_G.GetMerchantItemMaxStack, index)
        cap = okC and SafeNum(c) or nil
    end

    local startCount = MR.CountItem(itemID)
    local ordered, batches, fails, waited, atBuy = 0, 0, 0, false, -1

    local function got()
        return max(0, MR.CountItem(itemID) - startCount)
    end

    local step
    local function waitForDelta(target, cb)
        if got() >= target or not merchantOpen or InCombat() or not (C_Timer and C_Timer.NewTicker) then
            cb()
            return
        end
        local last = got()
        local still = 0
        local finished = false
        local ticker = nil

        if not activeBuyFrame then
            activeBuyFrame = CreateFrame("Frame")
        end

        local function finish()
            if finished then
                return
            end
            finished = true
            activeBuyFrame:UnregisterEvent("BAG_UPDATE")
            activeBuyFrame:SetScript("OnEvent", nil)
            if ticker and ticker.Cancel then
                pcall(ticker.Cancel, ticker)
            end
            cb()
        end

        activeBuyFrame:RegisterEvent("BAG_UPDATE")
        activeBuyFrame:SetScript("OnEvent", function()
            local g = got()
            if g ~= last then
                last = g
                still = 0
            end
            if g >= target or not merchantOpen or InCombat() then
                finish()
            end
        end)

        ticker = C_Timer.NewTicker(0.2, function()
            local g = got()
            if g ~= last then
                last = g
                still = 0
            else
                still = still + 1
            end
            if g >= target or still >= 10 or not merchantOpen or InCombat() then
                finish()
            end
        end, 40)
    end

    step = function()
        local g = got()
        if g > ordered then
            ordered = g
        end
        if g >= wantCount or not merchantOpen or InCombat() then
            done(g)
            return
        end
        if ordered > g then
            if not waited then
                waited = true
                waitForDelta(ordered, step)
                return
            end
            waited = false
            if g == atBuy then
                fails = fails + 1
            else
                fails = 0
            end
            ordered = g
            if fails > 2 then
                done(g)
                return
            end
        end
        atBuy = g
        if batches >= 10 then
            done(g)
            return
        end
        batches = batches + 1
        local qty = wantCount - ordered
        if cap and cap > 0 then
            qty = min(qty, cap)
        end
        if qty <= 0 then
            done(g)
            return
        end
        local okBuy = BuyMerchantSlot(index, qty)
        if not okBuy then
            done(g)
            return
        end
        ordered = ordered + qty
        waited = false
        waitForDelta(ordered, step)
    end

    step()
end

function MR.RunRestock(retry)
    if not MR.IsEnabled() or not merchantOpen or InCombat() then
        return
    end
    if type(_G.IsShiftKeyDown) == "function" then
        local okS, held = pcall(_G.IsShiftKeyDown)
        if okS and held then
            return
        end
    end
    local list = MR.GetList()
    if not next(list) then
        return
    end
    local num = MerchantNumItems()
    if num <= 0 then
        if not retry and C_Timer and C_Timer.After then
            C_Timer.After(0.5, function()
                if merchantOpen then
                    pcall(MR.RunRestock, true)
                end
            end)
        end
        return
    end

    local byName = {}
    for lid, targetQty in pairs(list) do
        local nId = tonumber(lid)
        local nQty = tonumber(targetQty)
        if nId and nQty and nQty > 0 then
            local nm
            if C_Item and type(C_Item.GetItemNameByID) == "function" then
                local okN, v = pcall(C_Item.GetItemNameByID, nId)
                nm = okN and SafeStr(v) or nil
            end
            if nm and nm ~= "" then
                byName[nm] = nQty
            end
        end
    end

    local inBagsByName = ScanBagCountsByName()
    local cash = 0
    if type(_G.GetMoney) == "function" then
        local okM, m = pcall(_G.GetMoney)
        cash = (okM and SafeNum(m)) or 0
    end

    local queue = {}
    for i = 1, num do
        local id = MerchantItemID(i)
        local name, price, stackCount, avail, isPurchasable, hasExt = MerchantItemInfo(i)
        local want = (id and list[id]) or (name and byName[name]) or nil
        if id and want and want > 0 and not hasExt and isPurchasable ~= false and price and price > 0 then
            local have = max(MR.CountItem(id), (name and inBagsByName[name]) or 0)
            local need = want - have
            local per = max(1, stackCount or 1)
            if need > 0 then
                local each = price / per
                local items = min(need, floor(cash / each))
                if avail and avail >= 0 then
                    items = min(items, avail * per)
                end
                if items > 0 then
                    cash = cash - (items * each)
                    queue[#queue + 1] = { index = i, id = id, items = items, name = name or ("Item #" .. id) }
                end
            end
        end
    end

    if #queue == 0 then
        return
    end

    local idx = 0
    local summary = {}
    local function nextEntry()
        idx = idx + 1
        local e = queue[idx]
        if e and merchantOpen and not InCombat() then
            MR.BuyItems(e.index, e.id, e.items, function(gotCount)
                gotCount = gotCount or 0
                if gotCount > 0 then
                    summary[#summary + 1] = format("%dx %s", gotCount, e.name)
                end
                nextEntry()
            end)
        elseif #summary > 0 and _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
            _G.DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100Xius Core:|r Restocked " .. concat(summary, ", ") .. ".")
        end
    end
    nextEntry()
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("MERCHANT_SHOW")
eventFrame:RegisterEvent("MERCHANT_CLOSED")
eventFrame:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        merchantOpen = true
        if C_Timer and C_Timer.After then
            C_Timer.After(0.25, function()
                if merchantOpen then
                    pcall(MR.RunRestock, false)
                end
            end)
        else
            pcall(MR.RunRestock, false)
        end
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen = false
    end
end)
