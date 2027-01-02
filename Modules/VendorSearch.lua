local addonName, ns = ...

local frameFlags = {
    vendorSearchHooked = setmetatable({}, { __mode = "k" }),
}

--[[
    Vendor Item Search
    Optional Merchant window filter. Settings live in XiusCoreDB.qol.
]]

local QOL = XiusUI and XiusUI.modules and XiusUI.modules.QoL
local CreateFrame = CreateFrame
local pcall = pcall
local type = type
local tonumber = tonumber
local tostring = tostring
local pairs = pairs
local select = select
local string_lower = string.lower
local string_find = string.find
local math_ceil = math.ceil
local math_max = math.max
local wipe = wipe or function(target)
    for key in pairs(target) do
        target[key] = nil
    end
end

local State = {
    box = nil,
    events = nil,
    hooked = false,
    painting = false,
    query = "",
    page = 1,
    matches = {},
    stock = {},
}
ns.VendorSearch = State

local function Hidden(value)
    if XiusUI and XiusUI.Hidden then
        return XiusUI:Hidden(value)
    end
    return false
end

local function PlainString(value)
    if Hidden(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

local function PlainNumber(value)
    if Hidden(value) then
        return nil
    end
    return tonumber(value)
end

local function DB()
    if QOL and QOL.GetDB then
        return QOL:GetDB()
    end
    if type(XiusCoreDB) ~= "table" then
        return nil
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    return XiusCoreDB.qol
end

function State.Enabled()
    local db = DB()
    if type(db) ~= "table" then
        return true
    end
    local flag = db.vendorSearchEnabled
    if flag == nil then
        return true
    end
    return flag and true or false
end

local function MerchantOpen()
    local frame = _G.MerchantFrame
    if not frame or not frame.IsShown then
        return false
    end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and shown and true or false
end

local function OnBuybackTab()
    local frame = _G.MerchantFrame
    if not frame then
        return false
    end
    if type(_G.PanelTemplates_GetSelectedTab) == "function" then
        local ok, tab = pcall(_G.PanelTemplates_GetSelectedTab, frame)
        if ok and tab == 2 then
            return true
        end
    end
    local buyback = _G.MerchantBuyBackItem
    if buyback and buyback.IsShown then
        local ok, shown = pcall(buyback.IsShown, buyback)
        if ok and shown then
            return true
        end
    end
    return false
end

local function ItemsPerPage()
    local n = PlainNumber(_G.MERCHANT_ITEMS_PER_PAGE)
    if n and n > 0 then
        return n
    end
    return 10
end

local function ItemID(index)
    if type(_G.GetMerchantItemID) == "function" then
        local ok, id = pcall(_G.GetMerchantItemID, index)
        id = ok and PlainNumber(id) or nil
        if id then
            return id
        end
    end
    if type(_G.GetMerchantItemLink) == "function" then
        local ok, link = pcall(_G.GetMerchantItemLink, index)
        link = ok and PlainString(link) or nil
        if link then
            return tonumber(link:match("item:(%d+)"))
        end
    end
    return nil
end

local function ItemSubtype(itemID)
    if not itemID or not (C_Item and C_Item.GetItemInfoInstant) then
        return nil
    end
    local ok, _, _, subType = pcall(C_Item.GetItemInfoInstant, itemID)
    if not ok then
        return nil
    end
    return PlainString(subType)
end

local function ScanStock()
    wipe(State.stock)
    if type(_G.GetMerchantNumItems) ~= "function" or type(_G.GetMerchantItemInfo) ~= "function" then
        return
    end
    local okN, count = pcall(_G.GetMerchantNumItems)
    count = okN and PlainNumber(count) or 0
    for i = 1, count do
        local ok, name, texture, price, quantity, numAvailable, purchasable, usable, extendedCost = pcall(_G.GetMerchantItemInfo, i)
        local itemID = ItemID(i)
        State.stock[#State.stock + 1] = {
            index = i,
            name = (ok and PlainString(name)) or "",
            texture = ok and texture or nil,
            price = (ok and PlainNumber(price)) or 0,
            quantity = (ok and PlainNumber(quantity)) or 1,
            numAvailable = ok and PlainNumber(numAvailable) or nil,
            purchasable = ok and purchasable and true or false,
            usable = (not ok) or usable ~= false,
            extendedCost = ok and extendedCost and true or false,
            itemID = itemID,
            subtype = ItemSubtype(itemID),
        }
    end
end

local function QueryText()
    local box = State.box
    if not box or not box.GetText then
        return State.query or ""
    end
    local ok, text = pcall(box.GetText, box)
    if not ok then
        return State.query or ""
    end
    return PlainString(text) or ""
end

local function RebuildMatches()
    wipe(State.matches)
    local query = string_lower(QueryText())
    State.query = QueryText()
    local count = 0
    for i = 1, #State.stock do
        local row = State.stock[i]
        if row then
            count = count + 1
        end
    end
    if query == "" then
        return false
    end
    for i = 1, #State.stock do
        local row = State.stock[i]
        if row then
            local name = string_lower(row.name or "")
            local subtype = string_lower(row.subtype or "")
            if string_find(name, query, 1, true) or (subtype ~= "" and string_find(subtype, query, 1, true)) then
                State.matches[#State.matches + 1] = row.index
            end
        end
    end
    local pages = math_max(1, math_ceil(#State.matches / ItemsPerPage()))
    if State.page > pages then
        State.page = pages
    end
    if State.page < 1 then
        State.page = 1
    end
    return true
end

local function Slot(i)
    return _G["MerchantItem" .. i]
end

local function SlotButton(i)
    local item = Slot(i)
    if item and item.ItemButton then
        return item.ItemButton
    end
    return _G["MerchantItem" .. i .. "ItemButton"]
end

local function SetShown(frame, shown)
    if not frame then
        return
    end
    if shown then
        if frame.Show then
            pcall(frame.Show, frame)
        end
    elseif frame.Hide then
        pcall(frame.Hide, frame)
    end
end

local function PaintSlot(i, merchantIndex)
    local item = Slot(i)
    local button = SlotButton(i)
    if not item then
        return
    end
    if not merchantIndex then
        SetShown(item, false)
        SetShown(button, false)
        return
    end
    local row
    for i = 1, #State.stock do
        if State.stock[i].index == merchantIndex then
            row = State.stock[i]
            break
        end
    end
    if not row then
        SetShown(item, false)
        return
    end
    SetShown(item, true)
    SetShown(button, true)
    if item.SetID then
        pcall(item.SetID, item, merchantIndex)
    end
    if button and button.SetID then
        pcall(button.SetID, button, merchantIndex)
    end
    local icon = button and (button.icon or button.Icon or _G[(button.GetName and button:GetName() or "") .. "IconTexture"])
    if icon and icon.SetTexture and row.texture then
        pcall(icon.SetTexture, icon, row.texture)
    end
    if button and _G.SetItemButtonTexture and row.texture then
        pcall(_G.SetItemButtonTexture, button, row.texture)
    end
    if button and _G.SetItemButtonCount then
        pcall(_G.SetItemButtonCount, button, row.quantity or 1)
    end
    if button and _G.SetItemButtonStock and row.numAvailable then
        pcall(_G.SetItemButtonStock, button, row.numAvailable)
    end
    if button and _G.SetItemButtonDesaturated then
        pcall(_G.SetItemButtonDesaturated, button, not row.usable)
    end
    local nameText = item.Name or _G["MerchantItem" .. i .. "Name"]
    if nameText and nameText.SetText then
        pcall(nameText.SetText, nameText, row.name ~= "" and row.name or ("Item " .. merchantIndex))
    end
    local money = item.MoneyFrame or _G["MerchantItem" .. i .. "MoneyFrame"]
    local alt = item.AltCurrencyFrame or _G["MerchantItem" .. i .. "AltCurrencyFrame"]
    if row.extendedCost then
        SetShown(money, false)
        SetShown(alt, true)
    else
        SetShown(alt, false)
        SetShown(money, true)
        if money and _G.MoneyFrame_Update then
            pcall(_G.MoneyFrame_Update, money, row.price or 0)
        end
    end
end

local function UpdatePager(filtering)
    local perPage = ItemsPerPage()
    local total = filtering and #State.matches or 0
    local pages = filtering and math_max(1, math_ceil(total / perPage)) or 1
    local pageText = _G.MerchantPageText
    local prev = _G.MerchantPrevPageButton
    local nextBtn = _G.MerchantNextPageButton
    if not filtering then
        return
    end
    if pageText and pageText.SetText then
        local label = _G.MERCHANT_PAGE_NUMBER or "Page %d of %d"
        local ok = pcall(pageText.SetText, pageText, label:format(State.page, pages))
        if not ok then
            pcall(pageText.SetText, pageText, "Page " .. State.page .. " of " .. pages)
        end
    end
    if pages > 1 then
        SetShown(pageText, true)
        SetShown(prev, true)
        SetShown(nextBtn, true)
        if prev and prev.Enable and prev.Disable then
            if State.page <= 1 then
                pcall(prev.Disable, prev)
            else
                pcall(prev.Enable, prev)
            end
        end
        if nextBtn and nextBtn.Enable and nextBtn.Disable then
            if State.page >= pages then
                pcall(nextBtn.Disable, nextBtn)
            else
                pcall(nextBtn.Enable, nextBtn)
            end
        end
    else
        SetShown(prev, false)
        SetShown(nextBtn, false)
        SetShown(pageText, false)
    end
end

local function PaintFiltered()
    if State.painting or not State.Enabled() or not MerchantOpen() or OnBuybackTab() then
        return
    end
    ScanStock()
    local filtering = RebuildMatches()
    if not filtering then
        return
    end
    State.painting = true
    local perPage = ItemsPerPage()
    local startIndex = (State.page - 1) * perPage
    for i = 1, perPage do
        PaintSlot(i, State.matches[startIndex + i])
    end
    UpdatePager(true)
    State.painting = false
end

local function RefreshMerchant()
    if type(_G.MerchantFrame_Update) == "function" then
        pcall(_G.MerchantFrame_Update)
        return
    end
    if type(_G.MerchantFrame_UpdateMerchantInfo) == "function" then
        pcall(_G.MerchantFrame_UpdateMerchantInfo)
    end
end

local function FindSellSession()
    local frame = _G.MerchantFrame
    if not frame or not frame.GetChildren then
        return nil
    end
    local count = select("#", frame:GetChildren())
    for i = 1, count do
        local child = select(i, frame:GetChildren())
        if child and child.GetText and child.IsShown then
            local okText, text = pcall(child.GetText, child)
            local okShown, shown = pcall(child.IsShown, child)
            if okText and okShown and shown and text == "Sell Session" then
                return child
            end
        end
    end
    return nil
end

local function AnchorBox()
    local box = State.box
    local frame = _G.MerchantFrame
    if not box or not frame then
        return
    end
    box:SetParent(frame)
    box:ClearAllPoints()
    local sell = FindSellSession()
    if sell then
        box:SetPoint("RIGHT", sell, "LEFT", -4, 0)
    else
        box:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, -30)
    end
end

local function ClearSearch(silent)
    State.query = ""
    State.page = 1
    wipe(State.matches)
    local box = State.box
    if box and box.GetText and (box:GetText() or "") ~= "" then
        box:SetText("")
    end
    if not silent and MerchantOpen() then
        RefreshMerchant()
    end
end

local function EnsureBox()
    if State.box then
        return State.box
    end
    local frame = _G.MerchantFrame
    if not frame then
        return nil
    end
    local box
    local ok = pcall(function()
        box = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    end)
    if not ok or not box then
        box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    end
    box:SetSize(132, 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    if box.Instructions then
        box.Instructions:SetText("Search")
    end
    box:SetScript("OnTextChanged", function(self)
        if _G.SearchBoxTemplate_OnTextChanged then
            pcall(_G.SearchBoxTemplate_OnTextChanged, self)
        end
        if not State.Enabled() then
            return
        end
        State.page = 1
        State.query = QueryText()
        if MerchantOpen() and not OnBuybackTab() then
            if State.query == "" then
                RefreshMerchant()
            else
                PaintFiltered()
            end
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    box:Hide()
    State.box = box
    AnchorBox()
    return box
end

local function ShowBox()
    if not State.Enabled() or not MerchantOpen() or OnBuybackTab() then
        if State.box then
            State.box:Hide()
        end
        return
    end
    local box = EnsureBox()
    if not box then
        return
    end
    AnchorBox()
    box:Show()
end

local function HideBox()
    if State.box then
        State.box:Hide()
    end
end

local function OnMerchantUpdate()
    if not State.Enabled() then
        return
    end
    ShowBox()
    if QueryText() ~= "" then
        PaintFiltered()
    else
        ScanStock()
    end
end

local function HookPager(button, delta)
    if not button or frameFlags.vendorSearchHooked[button] then
        return
    end
    frameFlags.vendorSearchHooked[button] = true
    button:HookScript("OnClick", function()
        if not State.Enabled() or QueryText() == "" or OnBuybackTab() then
            return
        end
        State.page = State.page + delta
        if State.page < 1 then
            State.page = 1
        end
        PaintFiltered()
    end)
end

local function InstallHooks()
    if State.hooked or type(_G.hooksecurefunc) ~= "function" then
        return
    end
    State.hooked = true
    if type(_G.MerchantFrame_Update) == "function" then
        pcall(function()
            _G.hooksecurefunc("MerchantFrame_Update", function()
                if State.Enabled() and QueryText() ~= "" then
                    PaintFiltered()
                end
            end)
        end)
    end
    if type(_G.MerchantFrame_UpdateMerchantInfo) == "function" then
        pcall(function()
            _G.hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function()
                if State.Enabled() and QueryText() ~= "" then
                    PaintFiltered()
                end
            end)
        end)
    end
    HookPager(_G.MerchantPrevPageButton, -1)
    HookPager(_G.MerchantNextPageButton, 1)
end

local function SetMerchantLive(live)
    local frame = State.events
    if not frame then
        return
    end
    if live then
        pcall(frame.RegisterEvent, frame, "MERCHANT_UPDATE")
        pcall(frame.RegisterEvent, frame, "MERCHANT_CLOSED")
        pcall(frame.RegisterEvent, frame, "ITEM_DATA_LOAD_RESULT")
        pcall(frame.RegisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
        return
    end
    pcall(frame.UnregisterEvent, frame, "MERCHANT_UPDATE")
    pcall(frame.UnregisterEvent, frame, "MERCHANT_CLOSED")
    pcall(frame.UnregisterEvent, frame, "ITEM_DATA_LOAD_RESULT")
    pcall(frame.UnregisterEvent, frame, "GET_ITEM_INFO_RECEIVED")
end

local function SyncEvents(want)
    if not State.events then
        State.events = CreateFrame("Frame")
        State.events:SetScript("OnEvent", function(_, event)
            if event == "MERCHANT_CLOSED" then
                ClearSearch(true)
                HideBox()
                wipe(State.stock)
                SetMerchantLive(false)
                return
            end
            if event == "MERCHANT_SHOW" then
                SetMerchantLive(true)
                OnMerchantUpdate()
                return
            end
            if event == "MERCHANT_UPDATE" or event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
                OnMerchantUpdate()
            end
        end)
    end
    local frame = State.events
    if want then
        pcall(frame.RegisterEvent, frame, "MERCHANT_SHOW")
        if MerchantOpen() then
            SetMerchantLive(true)
        end
        return
    end
    pcall(frame.UnregisterEvent, frame, "MERCHANT_SHOW")
    SetMerchantLive(false)
end

function State.Apply()
    if State.Enabled() then
        InstallHooks()
        SyncEvents(true)
        if MerchantOpen() then
            ShowBox()
            if QueryText() ~= "" then
                PaintFiltered()
            end
        end
        return
    end
    SyncEvents(false)
    ClearSearch(true)
    HideBox()
    if MerchantOpen() then
        RefreshMerchant()
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    State.Apply()
end)
