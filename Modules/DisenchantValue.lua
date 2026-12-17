local addonName, ns = ...

--[[
    Disenchant Value
    Displays expected auction house disenchant value (and optional Shift
    material breakdown) on eligible equipment tooltips when enabled in QoL.
]]

ns.DisenchantValue = ns.DisenchantValue or {}
local DE = ns.DisenchantValue

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local floor = math.floor
local format = string.format

local IsShiftKeyDown = IsShiftKeyDown
local GetCoinTextureString = GetCoinTextureString

local FALLBACK_ICON = "Interface\\Icons\\INV_Enchant_Disenchant"
local HEADER_LABEL = "Disenchant Value:"

DE.State = DE.State or {
    initialized = false,
    secrets = nil,
    hookedCompare = false,
    hookedFallback = false,
    yieldScratch = { {}, {}, {} },
}

DE.EXCLUDED_EQUIP_LOCS = {
    INVTYPE_TABARD = true,
    INVTYPE_BODY = true,
    INVTYPE_BAG = true,
    INVTYPE_QUIVER = true,
    INVTYPE_AMMO = true,
    INVTYPE_NON_EQUIP = true,
    INVTYPE_NON_EQUIP_IGNORE = true,
}

DE.MATERIAL_NAMES = {
    [10938] = "Lesser Magic Essence",
    [10939] = "Greater Magic Essence",
    [10940] = "Strange Dust",
    [10978] = "Small Glimmering Shard",
    [10998] = "Lesser Astral Essence",
    [11082] = "Greater Astral Essence",
    [11083] = "Soul Dust",
    [11084] = "Large Glimmering Shard",
    [11134] = "Lesser Mystic Essence",
    [11135] = "Greater Mystic Essence",
    [11137] = "Vision Dust",
    [11138] = "Small Glowing Shard",
    [11139] = "Large Glowing Shard",
    [11174] = "Lesser Nether Essence",
    [11175] = "Greater Nether Essence",
    [11176] = "Dream Dust",
    [11177] = "Small Radiant Shard",
    [11178] = "Large Radiant Shard",
    [14343] = "Small Brilliant Shard",
    [14344] = "Large Brilliant Shard",
    [16202] = "Lesser Eternal Essence",
    [16203] = "Greater Eternal Essence",
    [16204] = "Illusion Dust",
    [20725] = "Nexus Crystal",
    [22445] = "Arcane Dust",
    [22446] = "Greater Planar Essence",
    [22447] = "Lesser Planar Essence",
    [22448] = "Small Prismatic Shard",
    [22449] = "Large Prismatic Shard",
    [22450] = "Void Crystal",
}

DE.UNCOMMON_BRACKETS = {
    { minLevel = 1,   maxLevel = 15,  dust = 10940, dustMin = 1, dustMax = 2, essence = 10938, essMin = 1, essMax = 2 },
    { minLevel = 16,  maxLevel = 20,  dust = 10940, dustMin = 2, dustMax = 3, essence = 10939, essMin = 1, essMax = 2, shard = 10978 },
    { minLevel = 21,  maxLevel = 25,  dust = 10940, dustMin = 4, dustMax = 6, essence = 10998, essMin = 1, essMax = 2, shard = 10978 },
    { minLevel = 26,  maxLevel = 30,  dust = 11083, dustMin = 1, dustMax = 2, essence = 11082, essMin = 1, essMax = 2, shard = 11084 },
    { minLevel = 31,  maxLevel = 35,  dust = 11083, dustMin = 2, dustMax = 5, essence = 11134, essMin = 1, essMax = 2, shard = 11138 },
    { minLevel = 36,  maxLevel = 40,  dust = 11137, dustMin = 1, dustMax = 2, essence = 11135, essMin = 1, essMax = 2, shard = 11139 },
    { minLevel = 41,  maxLevel = 45,  dust = 11137, dustMin = 2, dustMax = 5, essence = 11174, essMin = 1, essMax = 2, shard = 11177 },
    { minLevel = 46,  maxLevel = 50,  dust = 11176, dustMin = 1, dustMax = 2, essence = 11175, essMin = 1, essMax = 2, shard = 11178 },
    { minLevel = 51,  maxLevel = 55,  dust = 11176, dustMin = 2, dustMax = 5, essence = 16202, essMin = 1, essMax = 2, shard = 14343 },
    { minLevel = 56,  maxLevel = 60,  dust = 16204, dustMin = 1, dustMax = 2, essence = 16203, essMin = 1, essMax = 2, shard = 14344 },
    { minLevel = 61,  maxLevel = 65,  dust = 16204, dustMin = 2, dustMax = 5, essence = 16203, essMin = 2, essMax = 3, shard = 14344 },
    { minLevel = 66,  maxLevel = 79,  dust = 22445, dustMin = 1, dustMax = 3, essence = 22447, essMin = 1, essMax = 3, shard = 22448 },
    { minLevel = 80,  maxLevel = 99,  dust = 22445, dustMin = 2, dustMax = 5, essence = 22446, essMin = 1, essMax = 2, shard = 22448 },
    { minLevel = 100, maxLevel = 120, dust = 22445, dustMin = 2, dustMax = 5, essence = 22446, essMin = 1, essMax = 2, shard = 22449 },
}

DE.RARE_BRACKETS = {
    { minLevel = 1,   maxLevel = 25,  entries = { { id = 10978, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 26,  maxLevel = 30,  entries = { { id = 11084, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 31,  maxLevel = 35,  entries = { { id = 11138, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 36,  maxLevel = 40,  entries = { { id = 11139, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 41,  maxLevel = 45,  entries = { { id = 11177, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 46,  maxLevel = 50,  entries = { { id = 11178, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 51,  maxLevel = 55,  entries = { { id = 14343, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 56,  maxLevel = 65,  entries = { { id = 14344, prob = 0.995, minQ = 1, maxQ = 1 }, { id = 20725, prob = 0.005, minQ = 1, maxQ = 1 } } },
    { minLevel = 66,  maxLevel = 99,  entries = { { id = 22448, prob = 1.000, minQ = 1, maxQ = 1 } } },
    { minLevel = 100, maxLevel = 120, entries = { { id = 22449, prob = 0.995, minQ = 1, maxQ = 1 }, { id = 22450, prob = 0.005, minQ = 1, maxQ = 1 } } },
}

DE.EPIC_BRACKETS = {
    { minLevel = 40, maxLevel = 45,  id = 11177, minQ = 2, maxQ = 4 },
    { minLevel = 46, maxLevel = 50,  id = 11178, minQ = 2, maxQ = 4 },
    { minLevel = 51, maxLevel = 55,  id = 14343, minQ = 2, maxQ = 4 },
    { minLevel = 56, maxLevel = 80,  id = 20725, minQ = 1, maxQ = 2 },
    { minLevel = 95, maxLevel = 164, id = 22450, minQ = 1, maxQ = 2 },
}

function DE.GetSecretSvc()
    local st = DE.State
    local core = _G.XiusCore
    if st.secrets == nil and core and core.UseService then
        st.secrets = core:UseService("SecretValue") or false
    end
    if st.secrets then
        return st.secrets
    end
    return nil
end

function DE.IsSecret(value)
    if value == nil then
        return false
    end
    local svc = DE.GetSecretSvc()
    if svc then
        return svc:IsSecret(value)
    end
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, value)
        if not ok or sec == true then
            return true
        end
    end
    return false
end

function DE.IsSecretTable(tbl)
    if type(tbl) ~= "table" then
        return true
    end
    local svc = DE.GetSecretSvc()
    if svc then
        return svc:IsSecretTable(tbl)
    end
    if issecrettable then
        local ok, sec = pcall(issecrettable, tbl)
        if not ok or sec == true then
            return true
        end
    end
    return false
end

function DE.SafeString(value)
    local svc = DE.GetSecretSvc()
    if svc then
        return svc:SafeString(value)
    end
    if value == nil or DE.IsSecret(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

function DE.SafeNumber(value)
    local svc = DE.GetSecretSvc()
    if svc then
        return svc:ReadableNumber(value)
    end
    if value == nil or DE.IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    if value ~= value or value > 1e300 or value < -1e300 then
        return nil
    end
    return value
end

function DE.SafeBool(value)
    local svc = DE.GetSecretSvc()
    if svc and svc.ReadableBool then
        return svc:ReadableBool(value, false)
    end
    if value == nil or DE.IsSecret(value) then
        return false
    end
    return value == true
end

function DE.IsEnabled()
    local qol = XiusUI and XiusUI.modules and XiusUI.modules.QoL
    local db = qol and qol.GetDB and qol:GetDB()
    if type(db) == "table" and not DE.IsSecretTable(db) then
        return db.disenchantValue ~= false
    end
    local coreDB = XiusCoreDB
    if type(coreDB) == "table" and not DE.IsSecretTable(coreDB) and type(coreDB.qol) == "table" and not DE.IsSecretTable(coreDB.qol) then
        return coreDB.qol.disenchantValue ~= false
    end
    return true
end

local function GetInstantInfo(itemRef)
    local cItem = _G.C_Item
    if type(cItem) ~= "table" or type(cItem.GetItemInfoInstant) ~= "function" then
        return nil, nil, nil, nil
    end
    local ok, itemID, _, _, equipLoc, icon, classID = pcall(cItem.GetItemInfoInstant, itemRef)
    if not ok then
        return nil, nil, nil, nil
    end
    return DE.SafeNumber(itemID), DE.SafeString(equipLoc), DE.SafeNumber(classID), DE.SafeNumber(icon) or DE.SafeString(icon)
end

local function GetFullItemInfo(itemRef)
    local cItem = _G.C_Item
    if type(cItem) ~= "table" or type(cItem.GetItemInfo) ~= "function" then
        return nil
    end
    local ok, name, link, quality, itemLevel, _, _, _, _, equipLoc, icon, sellPrice, classID, _, bindType = pcall(cItem.GetItemInfo, itemRef)
    if not ok then
        return nil
    end
    return {
        name = DE.SafeString(name),
        link = DE.SafeString(link),
        quality = DE.SafeNumber(quality),
        itemLevel = DE.SafeNumber(itemLevel),
        equipLoc = DE.SafeString(equipLoc),
        icon = DE.SafeNumber(icon) or DE.SafeString(icon),
        sellPrice = DE.SafeNumber(sellPrice),
        classID = DE.SafeNumber(classID),
        bindType = DE.SafeNumber(bindType),
    }
end

local function SetYieldRow(out, idx, itemID, prob, minQ, maxQ)
    local row = out[idx]
    if not row then
        row = {}
        out[idx] = row
    end
    row.itemID = itemID
    row.prob = prob
    row.minQ = minQ
    row.maxQ = maxQ
    row.unitPrice = nil
    return idx
end

function DE.GetItemYields(itemRef)
    if itemRef == nil or DE.IsSecret(itemRef) then
        return nil
    end
    local instantID, instantEquip, instantClass = GetInstantInfo(itemRef)
    local info = GetFullItemInfo(itemRef)
    if not info then
        return nil
    end

    local classID = info.classID or instantClass
    if classID ~= 2 and classID ~= 4 then
        return nil
    end

    local quality = info.quality
    if quality ~= 2 and quality ~= 3 and quality ~= 4 then
        return nil
    end

    local equipLoc = info.equipLoc or instantEquip
    if not equipLoc or equipLoc == "" or DE.EXCLUDED_EQUIP_LOCS[equipLoc] then
        return nil
    end

    if info.bindType == 4 then
        return nil
    end

    if not info.sellPrice or info.sellPrice <= 0 then
        return nil
    end

    local iLvl = info.itemLevel
    if not iLvl or iLvl <= 0 then
        return nil
    end

    local out = DE.State.yieldScratch
    local count = 0

    if quality == 2 then
        local b
        for i = 1, #DE.UNCOMMON_BRACKETS do
            local row = DE.UNCOMMON_BRACKETS[i]
            if iLvl >= row.minLevel and iLvl <= row.maxLevel then
                b = row
                break
            end
        end
        if not b then
            return nil
        end
        local isWeapon = (classID == 2)
        local majorProb = b.shard and 0.75 or 0.80
        local minorProb = 0.20
        if isWeapon then
            count = SetYieldRow(out, count + 1, b.essence, majorProb, b.essMin, b.essMax)
            count = SetYieldRow(out, count + 1, b.dust, minorProb, b.dustMin, b.dustMax)
        else
            count = SetYieldRow(out, count + 1, b.dust, majorProb, b.dustMin, b.dustMax)
            count = SetYieldRow(out, count + 1, b.essence, minorProb, b.essMin, b.essMax)
        end
        if b.shard then
            count = SetYieldRow(out, count + 1, b.shard, 0.05, 1, 1)
        end
    elseif quality == 3 then
        local entries
        for i = 1, #DE.RARE_BRACKETS do
            local row = DE.RARE_BRACKETS[i]
            if iLvl >= row.minLevel and iLvl <= row.maxLevel then
                entries = row.entries
                break
            end
        end
        if not entries then
            return nil
        end
        for i = 1, #entries do
            local e = entries[i]
            count = SetYieldRow(out, count + 1, e.id, e.prob, e.minQ, e.maxQ)
        end
    elseif quality == 4 then
        local b
        for i = 1, #DE.EPIC_BRACKETS do
            local row = DE.EPIC_BRACKETS[i]
            if iLvl >= row.minLevel and iLvl <= row.maxLevel then
                b = row
                break
            end
        end
        if not b then
            return nil
        end
        count = SetYieldRow(out, count + 1, b.id, 1.00, b.minQ, b.maxQ)
    end

    if count == 0 then
        return nil
    end
    return out, count, instantID
end

local function ValidPrice(raw)
    local n = DE.SafeNumber(raw)
    if n and n > 0 then
        return floor(n + 0.5)
    end
    return nil
end

function DE.GetAuctionPrice(itemID)
    itemID = DE.SafeNumber(itemID)
    if not itemID or itemID <= 0 then
        return nil
    end

    -- 1. Primary auction scanner API v1
    local at = _G.Auctionator
    if type(at) == "table" and not DE.IsSecretTable(at) then
        local api = at.API
        local v1 = type(api) == "table" and not DE.IsSecretTable(api) and api.v1
        if type(v1) == "table" and not DE.IsSecretTable(v1) and type(v1.GetAuctionPriceByItemID) == "function" then
            local ok, raw = pcall(v1.GetAuctionPriceByItemID, "XiusCore", itemID)
            local price = ok and ValidPrice(raw)
            if price then
                return price
            end
        end
    end

    -- 2. Custom market source API
    local tsm = _G.TSM_API
    if type(tsm) == "table" and not DE.IsSecretTable(tsm) and type(tsm.GetCustomPriceValue) == "function" then
        local key = "i:" .. itemID
        local okMin, rawMin = pcall(tsm.GetCustomPriceValue, "dbminbuyout", key)
        local price = okMin and ValidPrice(rawMin)
        if price then
            return price
        end
        local okMkt, rawMkt = pcall(tsm.GetCustomPriceValue, "dbmarket", key)
        price = okMkt and ValidPrice(rawMkt)
        if price then
            return price
        end
    end

    -- 3. Market value scanner API
    local auc = _G.AucAdvanced
    if type(auc) == "table" and not DE.IsSecretTable(auc) then
        local api = auc.API
        if type(api) == "table" and not DE.IsSecretTable(api) and type(api.GetMarketValue) == "function" then
            local matInfo = GetFullItemInfo(itemID)
            local itemArg = (matInfo and matInfo.link) or ("item:" .. itemID)
            local ok, raw = pcall(api.GetMarketValue, itemArg)
            local price = ok and ValidPrice(raw)
            if price then
                return price
            end
        end
    end

    -- 4. History cache lookup
    local aux = _G.aux
    if type(aux) == "table" and not DE.IsSecretTable(aux) then
        local hist = aux.history
        if type(hist) == "table" and not DE.IsSecretTable(hist) and type(hist.value) == "function" then
            local ok, raw = pcall(hist.value, itemID .. ":0")
            local price = ok and ValidPrice(raw)
            if price then
                return price
            end
        end
    end
    local auxFrame = _G.aux_frame
    if type(auxFrame) == "table" and not DE.IsSecretTable(auxFrame) and type(auxFrame.GetPrice) == "function" then
        local ok, raw = pcall(auxFrame.GetPrice, auxFrame, itemID)
        local price = ok and ValidPrice(raw)
        if price then
            return price
        end
    end

    return nil
end

local function FormatCoins(copper)
    copper = DE.SafeNumber(copper)
    if not copper or copper <= 0 then
        return nil
    end
    local rounded = floor(copper + 0.5)
    if type(GetCoinTextureString) == "function" then
        local ok, text = pcall(GetCoinTextureString, rounded)
        local safe = ok and DE.SafeString(text)
        if safe and safe ~= "" then
            return safe
        end
    end
    local qolH = ns.QoLHelpers
    if type(qolH) == "table" and type(qolH.FormatCoinText) == "function" then
        return qolH.FormatCoinText(rounded, true)
    end
    return tostring(rounded) .. "c"
end

local function FormatProb(prob)
    local pct = prob * 100
    if floor(pct + 0.0001) == pct then
        return format("%d%%", pct)
    end
    return format("%.1f%%", pct)
end

local function FormatQty(minQ, maxQ)
    if minQ == maxQ then
        return format("(%d)", minQ)
    end
    return format("(%d-%d)", minQ, maxQ)
end

local function TooltipHasDisenchantLine(tooltip)
    if type(tooltip.GetName) ~= "function" or type(tooltip.NumLines) ~= "function" then
        return false
    end
    local okName, rawName = pcall(tooltip.GetName, tooltip)
    local tipName = okName and DE.SafeString(rawName)
    if not tipName or tipName == "" then
        return false
    end
    local okNum, rawNum = pcall(tooltip.NumLines, tooltip)
    local numLines = okNum and DE.SafeNumber(rawNum)
    if not numLines or numLines <= 0 then
        return false
    end
    for i = 1, numLines do
        local left = _G[tipName .. "TextLeft" .. i]
        if type(left) == "table" and not DE.IsSecretTable(left) and type(left.GetText) == "function" then
            local okText, rawText = pcall(left.GetText, left)
            local text = okText and DE.SafeString(rawText)
            if text == HEADER_LABEL then
                return true
            end
        end
    end
    return false
end

local function ResolveTooltipItemRef(tooltip, data)
    if type(data) == "table" and not DE.IsSecretTable(data) then
        local link = DE.SafeString(data.hyperlink)
        if link and link ~= "" then
            return link
        end
        local id = DE.SafeNumber(data.id)
        if id and id > 0 then
            return id
        end
    end
    if type(tooltip.GetItem) == "function" then
        local ok, _, link, id = pcall(tooltip.GetItem, tooltip)
        if ok then
            local safeLink = DE.SafeString(link)
            if safeLink and safeLink ~= "" then
                return safeLink
            end
            local safeID = DE.SafeNumber(id)
            if safeID and safeID > 0 then
                return safeID
            end
        end
    end
    return nil
end

local function GetMaterialDisplay(itemID)
    local matInfo = GetFullItemInfo(itemID)
    local name = (matInfo and matInfo.name) or DE.MATERIAL_NAMES[itemID] or ("Item #" .. itemID)
    local icon = matInfo and matInfo.icon
    if not icon then
        local _, _, _, instantIcon = GetInstantInfo(itemID)
        icon = instantIcon or FALLBACK_ICON
    end
    return name, icon
end

local function SafeIsShiftDown()
    if type(IsShiftKeyDown) ~= "function" then
        return false
    end
    local ok, down = pcall(IsShiftKeyDown)
    if not ok then
        return false
    end
    return DE.SafeBool(down)
end

local function RenderDisenchantLines(tooltip, data)
    if not DE.IsEnabled() then
        return
    end
    if type(tooltip) ~= "table" or DE.IsSecretTable(tooltip) then
        return
    end
    if type(tooltip.AddDoubleLine) ~= "function" then
        return
    end
    if tooltip.IsForbidden then
        local okF, forbidden = pcall(tooltip.IsForbidden, tooltip)
        if not okF or DE.IsSecret(forbidden) or forbidden then
            return
        end
    end
    if TooltipHasDisenchantLine(tooltip) then
        return
    end

    local itemRef = ResolveTooltipItemRef(tooltip, data)
    if not itemRef then
        return
    end
    local yields, yieldCount = DE.GetItemYields(itemRef)
    if not yields or not yieldCount or yieldCount <= 0 then
        return
    end

    local ev = 0
    local hasAnyPrice = false
    for i = 1, yieldCount do
        local entry = yields[i]
        local price = DE.GetAuctionPrice(entry.itemID)
        entry.unitPrice = price
        if price then
            hasAnyPrice = true
            local avgQty = (entry.minQ + entry.maxQ) * 0.5
            ev = ev + (entry.prob * avgQty * price)
        end
    end

    local rightText = hasAnyPrice and FormatCoins(ev) or nil
    if rightText then
        tooltip:AddDoubleLine(HEADER_LABEL, rightText, 1.0, 0.82, 0.0, 1.0, 1.0, 1.0)
    else
        tooltip:AddDoubleLine(HEADER_LABEL, "No AH scan data", 1.0, 0.82, 0.0, 0.65, 0.65, 0.65)
    end

    if SafeIsShiftDown() then
        for i = 1, yieldCount do
            local entry = yields[i]
            local matName, matIcon = GetMaterialDisplay(entry.itemID)
            local iconTag = "|T" .. tostring(matIcon) .. ":14:14:0:0|t "
            local leftLine = "  " .. iconTag .. FormatProb(entry.prob) .. " " .. matName .. " " .. FormatQty(entry.minQ, entry.maxQ)
            local unitCoin = entry.unitPrice and FormatCoins(entry.unitPrice)
            if unitCoin then
                tooltip:AddDoubleLine(leftLine, unitCoin .. " ea", 0.85, 0.85, 0.85, 0.78, 0.78, 0.78)
            else
                tooltip:AddLine(leftLine, 0.85, 0.85, 0.85)
            end
        end
    end
end

local function OnCompareItemTooltip(tooltip, data)
    if type(tooltip) ~= "table" or DE.IsSecretTable(tooltip) then
        return
    end
    local s1, s2 = _G.ShoppingTooltip1, _G.ShoppingTooltip2
    if tooltip ~= s1 and tooltip ~= s2 then
        return
    end
    RenderDisenchantLines(tooltip, data)
end

local function HookFallbackScript(tipName)
    local tip = _G[tipName]
    if type(tip) ~= "table" or DE.IsSecretTable(tip) then
        return
    end
    if type(tip.HasScript) == "function" and tip:HasScript("OnTooltipSetItem") and type(tip.HookScript) == "function" then
        pcall(tip.HookScript, tip, "OnTooltipSetItem", function(self)
            RenderDisenchantLines(self, nil)
        end)
    end
end

function DE.Init()
    local st = DE.State
    if st.initialized then
        return
    end
    st.initialized = true

    local coreRegistered = false
    local core = _G.XiusCore
    if core and type(core.AddItemTooltipHandler) == "function" then
        coreRegistered = core:AddItemTooltipHandler("DisenchantValue", 50, RenderDisenchantLines) and true or false
    end

    local tdp = _G.TooltipDataProcessor
    local types = _G.Enum and _G.Enum.TooltipDataType
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and type(types) == "table" and types.Item ~= nil then
        if not coreRegistered then
            pcall(tdp.AddTooltipPostCall, types.Item, RenderDisenchantLines)
        end
        if not st.hookedCompare then
            st.hookedCompare = true
            pcall(tdp.AddTooltipPostCall, types.Item, OnCompareItemTooltip)
        end
    elseif not st.hookedFallback then
        st.hookedFallback = true
        if not coreRegistered then
            HookFallbackScript("GameTooltip")
            HookFallbackScript("ItemRefTooltip")
        end
        HookFallbackScript("ShoppingTooltip1")
        HookFallbackScript("ShoppingTooltip2")
    end
end

DE.Init()
