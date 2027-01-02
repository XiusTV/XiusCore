local _, ns = ...

--[[
    XiusCore What's Training (WoW Forever 1.60.1)
    - Lazy-loads only the player's class spell catalog (discards all other class loaders)
    - Anchors a side-rail button directly beneath Statistics on CharacterFrame
    - Shows a crisp green edge highlight whenever >= 1 spell/rank is trainable at current level
    - Opens a Xius flat-dark scrollable panel (Available Now / Coming Soon / Known) in
      CharacterFrame.RightPaneHost, auto-closing on tab switch or CharacterFrame hide
    - Strictly weak-keyed side tables (zero custom fields on Blizzard frames), combat-safe,
      secret-value safe, zero idle OnUpdate
]]

local pairs = pairs
local ipairs = ipairs
local type = type
local pcall = pcall
local tostring = tostring
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local sort = table.sort
local setmetatable = setmetatable

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local InCombatLockdown = InCombatLockdown
local UnitClass = UnitClass
local UnitFactionGroup = UnitFactionGroup
local UnitRace = UnitRace
local UnitLevel = UnitLevel
local C_Spell = C_Spell
local C_SpellBook = C_SpellBook
local C_Reputation = C_Reputation
local C_Timer = C_Timer
local hooksecurefunc = hooksecurefunc

local GOLD_R, GOLD_G, GOLD_B = 1.0, 209 / 255, 0.0
local GREEN_R, GREEN_G, GREEN_B = 0.18, 0.92, 0.34
local BG_R, BG_G, BG_B = 17 / 255, 19 / 255, 24 / 255
local BORDER_R, BORDER_G, BORDER_B = 74 / 255, 74 / 255, 80 / 255
local COMING_SOON_WINDOW = 6
local ROW_POOL_SIZE = 18
local ROW_HEIGHT = 22

ns.WhatsTraining = ns.WhatsTraining or {}
local WT = ns.WhatsTraining
XiusUI.WhatsTraining = WT
if XiusCore then
    XiusCore.WhatsTraining = WT
end

-- Weak-keyed side tables: never write custom fields onto Blizzard-owned frames.
local frameMeta = setmetatable({}, { __mode = "k" })
local tabHooked = setmetatable({}, { __mode = "k" })
local rowSpellMap = setmetatable({}, { __mode = "k" })

local state = {
    initialized = false,
    classFile = nil,
    faction = nil,
    raceID = nil,
    classSpells = nil,     -- flat list of filtered spell records for player's class
    overriddenBy = {},     -- [lowerSpellID] = { higherSpellID, ... }
    available = {},
    comingSoon = {},
    known = {},
    totalAvailableCost = 0,
    discountPct = 0,
    collapsed = {
        available = false,
        comingSoon = false,
        known = true,
    },
    flatRows = {},
    panelOpen = false,
    hiddenRightChildren = {},
    sideTab = nil,
    panel = nil,
    updatingScroll = false,
    refreshTimer = nil,
    characterHooked = false,
}

---------------------------------------------------------------------------
-- Secret-Value, Combat, and Formatting Helpers
---------------------------------------------------------------------------

local function InCombat()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(locked) then
        return true
    end
    return locked and true or false
end

local function SafeNum(val, fallback)
    if XiusUI and XiusUI.SafeNumber then
        return XiusUI:SafeNumber(val, fallback)
    end
    if type(val) == "number" then
        return val
    end
    return fallback
end

local function SafeStr(val, fallback)
    if XiusUI and XiusUI.SafeString then
        local s = XiusUI:SafeString(val, fallback)
        if s ~= "" then
            return s
        end
        return fallback
    end
    if type(val) == "string" and val ~= "" then
        return val
    end
    return fallback
end

local function SafeBool(val)
    if val == nil then return false end
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(val) then
        return false
    end
    return val and true or false
end

local function Paint(tex, r, g, b, a)
    if not tex then return end
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a or 1)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a or 1)
    end
end

local function FormatCoins(copper)
    local c = floor(max(0, SafeNum(copper, 0) or 0) + 0.5)
    if c == 0 then
        return "|cff888888Free|r"
    end
    local g = floor(c / 10000)
    local s = floor((c % 10000) / 100)
    local cp = c % 100
    if g > 0 then
        return format("|cffffd700%dg|r |cffc7c7cf%ds|r |cffeda55f%dc|r", g, s, cp)
    elseif s > 0 then
        return format("|cffc7c7cf%ds|r |cffeda55f%dc|r", s, cp)
    end
    return format("|cffeda55f%dc|r", cp)
end

---------------------------------------------------------------------------
-- Forever Spell Known & Reputation Discount Logic
---------------------------------------------------------------------------

local HOME_FACTIONS = {
    Alliance = { 72, 47, 69, 54 },    -- Stormwind, Ironforge, Darnassus, Gnomeregan
    Horde    = { 76, 81, 68, 530 },   -- Orgrimmar, Thunder Bluff, Undercity, Darkspear
}

local function ComputeRepDiscountPct()
    local list = state.faction and HOME_FACTIONS[state.faction]
    if not list then
        return 0
    end
    for i = 1, #list do
        local fid = list[i]
        local reaction = 0
        if C_Reputation and C_Reputation.GetFactionDataByID then
            local ok, data = pcall(C_Reputation.GetFactionDataByID, fid)
            if ok and type(data) == "table" then
                reaction = SafeNum(data.reaction, 0) or 0
            end
        elseif _G.GetFactionInfoByID then
            local ok, _, _, standing = pcall(_G.GetFactionInfoByID, fid)
            if ok then
                reaction = SafeNum(standing, 0) or 0
            end
        end
        -- WoW Forever 1.60.1: Honored (6+) grants 10% trainer discount
        if reaction >= 6 then
            return 10
        end
    end
    return 0
end

local function ApplyDiscount(cost, pct)
    local base = SafeNum(cost, 0) or 0
    if base <= 0 or pct <= 0 then
        return base
    end
    return floor((base * (100 - pct) + 50) / 100)
end

local function IsRawSpellKnown(spellID)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local bank = _G.Enum and _G.Enum.SpellBookSpellBank and _G.Enum.SpellBookSpellBank.Player
        local ok, known
        if bank ~= nil then
            ok, known = pcall(C_SpellBook.IsSpellKnown, spellID, bank)
        else
            ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        end
        if ok and SafeBool(known) then
            return true
        end
    end
    if type(_G.IsPlayerSpell) == "function" then
        local ok, known = pcall(_G.IsPlayerSpell, spellID)
        if ok and SafeBool(known) then
            return true
        end
    end
    if type(_G.IsSpellKnown) == "function" then
        local ok, known = pcall(_G.IsSpellKnown, spellID)
        if ok and SafeBool(known) then
            return true
        end
    end
    return false
end

local function IsAbilityKnown(spellID)
    if IsRawSpellKnown(spellID) then
        return true
    end
    local higher = state.overriddenBy[spellID]
    if higher then
        for i = 1, #higher do
            if IsRawSpellKnown(higher[i]) then
                return true
            end
        end
    end
    return false
end

local function ResolveSpellMeta(spellID)
    local name = nil
    local subText = nil
    local icon = 134400
    if C_Spell then
        if C_Spell.GetSpellName then
            local ok, n = pcall(C_Spell.GetSpellName, spellID)
            name = ok and SafeStr(n, nil) or nil
        end
        if C_Spell.GetSpellSubtext then
            local ok, st = pcall(C_Spell.GetSpellSubtext, spellID)
            subText = ok and SafeStr(st, nil) or nil
        end
        if C_Spell.GetSpellTexture then
            local ok, ic = pcall(C_Spell.GetSpellTexture, spellID)
            local clean = ok and SafeNum(ic, nil) or nil
            if clean and clean > 0 then
                icon = clean
            end
        end
        if not name and C_Spell.RequestLoadSpellData then
            pcall(C_Spell.RequestLoadSpellData, spellID)
        end
    end
    return name or ("Spell #" .. tostring(spellID)), subText, icon
end

---------------------------------------------------------------------------
-- Lazy Per-Class Catalog Loader (Frees Unused Classes Immediately)
---------------------------------------------------------------------------

local function LoadPlayerClassCatalog()
    if state.initialized then
        return
    end
    state.initialized = true

    local _, cls = UnitClass("player")
    state.classFile = SafeStr(cls, nil)
    state.faction = SafeStr(UnitFactionGroup("player"), nil)
    local _, _, rID = UnitRace("player")
    state.raceID = SafeNum(rID, nil)

    local loaders = ns.WhatsTrainingLoaders
    if type(loaders) ~= "table" or not state.classFile then
        state.classSpells = {}
        return
    end

    local loader = loaders[state.classFile]
    -- Immediately release all class loaders to keep memory lean.
    ns.WhatsTrainingLoaders = nil

    if type(loader) ~= "function" then
        state.classSpells = {}
        return
    end

    local ok, raw = pcall(loader)
    if not ok or type(raw) ~= "table" then
        state.classSpells = {}
        return
    end

    -- Build overriddenBy lookup from rank chains
    local overridden = {}
    if type(raw.groups) == "table" then
        for i = 1, #raw.groups do
            local grp = raw.groups[i]
            for j = 1, #grp - 1 do
                local lowerID = grp[j]
                local list = overridden[lowerID]
                if not list then
                    list = {}
                    overridden[lowerID] = list
                end
                for k = j + 1, #grp do
                    list[#list + 1] = grp[k]
                end
            end
        end
    end
    state.overriddenBy = overridden

    -- Flatten and filter by player faction & race
    local flat = {}
    if type(raw.byLevel) == "table" then
        for lvl, entries in pairs(raw.byLevel) do
            if type(entries) == "table" then
                for i = 1, #entries do
                    local e = entries[i]
                    local spellID = e[1]
                    local baseCost = e[2] or 0
                    local reqIds = e[3]
                    local reqTalent = e[4]
                    local reqFaction = e[5]
                    local reqRaces = e[6]

                    local okFaction = (not reqFaction) or (reqFaction == state.faction)
                    local okRace = true
                    if type(reqRaces) == "table" and state.raceID then
                        okRace = false
                        for r = 1, #reqRaces do
                            if reqRaces[r] == state.raceID then
                                okRace = true
                                break
                            end
                        end
                    end

                    if spellID and okFaction and okRace then
                        flat[#flat + 1] = {
                            id = spellID,
                            level = lvl,
                            baseCost = baseCost,
                            reqIds = reqIds,
                            reqTalent = reqTalent,
                        }
                    end
                end
            end
        end
    end
    state.classSpells = flat
end

---------------------------------------------------------------------------
-- Categorization & Flat Display Row Builder
---------------------------------------------------------------------------

local function SortByLevelThenName(a, b)
    if a.level ~= b.level then
        return a.level < b.level
    end
    return a.name < b.name
end

local function SortByNameThenLevel(a, b)
    if a.name ~= b.name then
        return a.name < b.name
    end
    return a.level < b.level
end

local function RebuildRows()
    local rows = {}

    local availHeader = format("Available Now (%d)", #state.available)
    if #state.available > 0 then
        availHeader = availHeader .. "  -  " .. FormatCoins(state.totalAvailableCost)
    end
    rows[#rows + 1] = { kind = "header", section = "available", text = availHeader, count = #state.available }
    if not state.collapsed.available then
        for i = 1, #state.available do
            rows[#rows + 1] = state.available[i]
        end
    end

    rows[#rows + 1] = {
        kind = "header",
        section = "comingSoon",
        text = format("Coming Soon (%d)", #state.comingSoon),
        count = #state.comingSoon,
    }
    if not state.collapsed.comingSoon then
        for i = 1, #state.comingSoon do
            rows[#rows + 1] = state.comingSoon[i]
        end
    end

    rows[#rows + 1] = {
        kind = "header",
        section = "known",
        text = format("Known (%d)", #state.known),
        count = #state.known,
    }
    if not state.collapsed.known then
        for i = 1, #state.known do
            rows[#rows + 1] = state.known[i]
        end
    end

    state.flatRows = rows
end

local UpdateSideTabHighlight
local RenderPanelRows

function WT:RefreshData(overrideLevel)
    LoadPlayerClassCatalog()
    local spells = state.classSpells
    if type(spells) ~= "table" then
        return
    end

    local pLevel = SafeNum(overrideLevel, nil)
    if not pLevel then
        local okL, lv = pcall(UnitLevel, "player")
        pLevel = (okL and SafeNum(lv, 1)) or 1
    end

    local discount = ComputeRepDiscountPct()
    state.discountPct = discount

    local avail, soon, known = {}, {}, {}
    local totalCost = 0

    for i = 1, #spells do
        local s = spells[i]
        local spellID = s.id
        local name, subText, icon = ResolveSpellMeta(spellID)
        local cost = ApplyDiscount(s.baseCost, discount)
        local rec = {
            kind = "spell",
            id = spellID,
            level = s.level,
            cost = cost,
            baseCost = s.baseCost,
            name = name,
            subText = subText,
            icon = icon,
        }

        if IsAbilityKnown(spellID) then
            rec.status = "known"
            known[#known + 1] = rec
        elseif s.reqTalent and not IsAbilityKnown(s.reqTalent) then
            -- Talent-gated rank whose base talent isn't learned; skip from trainable now.
            if s.level > pLevel and s.level <= (pLevel + COMING_SOON_WINDOW) then
                rec.status = "soon"
                soon[#soon + 1] = rec
            end
        elseif s.level <= pLevel then
            rec.status = "available"
            avail[#avail + 1] = rec
            totalCost = totalCost + cost
        elseif s.level <= (pLevel + COMING_SOON_WINDOW) then
            rec.status = "soon"
            soon[#soon + 1] = rec
        end
    end

    sort(avail, SortByLevelThenName)
    sort(soon, SortByLevelThenName)
    sort(known, SortByNameThenLevel)

    state.available = avail
    state.comingSoon = soon
    state.known = known
    state.totalAvailableCost = totalCost

    RebuildRows()
    if UpdateSideTabHighlight then
        UpdateSideTabHighlight()
    end
    if RenderPanelRows and state.panel and state.panel:IsShown() then
        RenderPanelRows()
    end
end

function WT:GetAvailableCount()
    return #state.available
end

function WT:GetTotalAvailableCost()
    return state.totalAvailableCost or 0
end

---------------------------------------------------------------------------
-- Training Panel UI (Xius Flat Dark Styling inside CharacterFrame.RightPaneHost)
---------------------------------------------------------------------------

local function RestoreRightPaneChildren()
    for i = 1, #state.hiddenRightChildren do
        local child = state.hiddenRightChildren[i]
        if child and child.Show then
            pcall(child.Show, child)
        end
    end
    state.hiddenRightChildren = {}
end

local function CloseTrainingPanel(restoreChildren)
    if not state.panelOpen then
        return
    end
    state.panelOpen = false
    if state.panel then
        state.panel:Hide()
    end
    if restoreChildren and not InCombat() then
        RestoreRightPaneChildren()
    else
        state.hiddenRightChildren = {}
    end
    if UpdateSideTabHighlight then
        UpdateSideTabHighlight()
    end
end

RenderPanelRows = function()
    local panel = state.panel
    if not panel or not panel:IsShown() then
        return
    end

    local pLevel = SafeNum(UnitLevel("player"), 1) or 1
    local availCount = #state.available
    if availCount > 0 then
        local discNote = state.discountPct > 0 and format("  |cff40ff40(-%d%% Rep)|r", state.discountPct) or ""
        panel.summaryFS:SetText(format("Lv %d  |  %d trainable  |  Total: %s%s", pLevel, availCount, FormatCoins(state.totalAvailableCost), discNote))
    else
        panel.summaryFS:SetText(format("Lv %d  |  |cff40ff40All spells trained!|r", pLevel))
    end

    local rows = state.flatRows
    local total = #rows
    local viewH = SafeNum(panel.scrollHost:GetHeight(), 260) or 260
    local visibleCount = max(1, min(ROW_POOL_SIZE, floor(viewH / ROW_HEIGHT)))
    local maxOffset = max(0, total - visibleCount)

    state.updatingScroll = true
    panel.scrollBar:SetMinMaxValues(0, maxOffset)
    local offset = floor((panel.scrollBar:GetValue() or 0) + 0.5)
    if offset > maxOffset then
        offset = maxOffset
        panel.scrollBar:SetValue(offset)
    end
    state.updatingScroll = false

    for i = 1, ROW_POOL_SIZE do
        local row = panel.rows[i]
        local item = (i <= visibleCount) and rows[offset + i] or nil
        if item then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", panel.scrollHost, "TOPLEFT", 0, -((i - 1) * ROW_HEIGHT))
            row:SetPoint("TOPRIGHT", panel.scrollHost, "TOPRIGHT", 0, -((i - 1) * ROW_HEIGHT))
            row:SetHeight(ROW_HEIGHT)
            rowSpellMap[row] = item

            if item.kind == "header" then
                Paint(row.bg, 0.14, 0.15, 0.19, 0.90)
                row.icon:Hide()
                local arrow = state.collapsed[item.section] and "+ " or "- "
                row.nameFS:ClearAllPoints()
                row.nameFS:SetPoint("LEFT", row, "LEFT", 6, 0)
                row.nameFS:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                row.nameFS:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
                row.nameFS:SetText(arrow .. item.text)
                row.costFS:SetText("")
                row.costFS:Hide()
            else
                if ((offset + i) % 2) == 0 then
                    Paint(row.bg, 1, 1, 1, 0.03)
                else
                    Paint(row.bg, 0, 0, 0, 0)
                end
                row.icon:SetTexture(item.icon or 134400)
                row.icon:Show()

                row.nameFS:ClearAllPoints()
                row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
                row.nameFS:SetPoint("RIGHT", row.costFS, "LEFT", -6, 0)

                local rankPart = item.subText and (" |cff888888(" .. item.subText .. ")|r") or ""
                if item.status == "available" then
                    row.nameFS:SetTextColor(1, 1, 1)
                    row.nameFS:SetText(item.name .. rankPart)
                    row.costFS:SetText(FormatCoins(item.cost))
                elseif item.status == "soon" then
                    row.nameFS:SetTextColor(0.80, 0.84, 0.92)
                    row.nameFS:SetText(format("|cff99aacc[Lv %d]|r %s%s", item.level, item.name, rankPart))
                    row.costFS:SetText(FormatCoins(item.cost))
                else
                    row.nameFS:SetTextColor(0.62, 0.62, 0.66)
                    row.nameFS:SetText(item.name .. rankPart)
                    row.costFS:SetText("|cff40c850Known|r")
                end
                row.costFS:Show()
            end
            row:Show()
        else
            rowSpellMap[row] = nil
            row:Hide()
        end
    end
end

local function EnsureTrainingPanel(cf)
    if state.panel then
        return state.panel
    end
    local host = (cf and cf.RightPaneHost) or cf or _G.UIParent
    local p = CreateFrame("Frame", "XiusCoreWhatsTrainingPanel", host, "BackdropTemplate")
    p:SetFrameLevel(((host and host.GetFrameLevel and host:GetFrameLevel()) or 5) + 12)
    p:EnableMouse(true)
    if p.SetBackdrop then
        p:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        p:SetBackdropColor(BG_R, BG_G, BG_B, 0.96)
        p:SetBackdropBorderColor(BORDER_R, BORDER_G, BORDER_B, 0.95)
    end

    local titleFS = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFS:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    titleFS:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
    titleFS:SetText("What's Training")

    local closeBtn = CreateFrame("Button", nil, p, "UIPanelCloseButton")
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -3, -3)
    closeBtn:SetScript("OnClick", function()
        CloseTrainingPanel(true)
    end)

    local summaryFS = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summaryFS:SetPoint("TOPLEFT", titleFS, "BOTTOMLEFT", 0, -4)
    summaryFS:SetPoint("RIGHT", p, "RIGHT", -10, 0)
    summaryFS:SetJustifyH("LEFT")
    summaryFS:SetWordWrap(false)
    p.summaryFS = summaryFS

    local rule = p:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -42)
    rule:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -42)
    Paint(rule, GOLD_R, GOLD_G, GOLD_B, 0.45)

    local scrollHost = CreateFrame("Frame", nil, p)
    scrollHost:SetPoint("TOPLEFT", p, "TOPLEFT", 6, -46)
    scrollHost:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -24, 6)
    scrollHost:EnableMouseWheel(true)
    if scrollHost.SetClipsChildren then
        scrollHost:SetClipsChildren(true)
    end
    p.scrollHost = scrollHost

    local scrollBar = CreateFrame("Slider", nil, p, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", p, "TOPRIGHT", -5, -62)
    scrollBar:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -5, 22)
    scrollBar:SetScript("OnValueChanged", function()
        if not state.updatingScroll then
            RenderPanelRows()
        end
    end)
    scrollBar.scrollStep = 1
    if scrollBar.SetObeyStepOnDrag then
        scrollBar:SetObeyStepOnDrag(true)
    end
    state.updatingScroll = true
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    scrollBar:SetValue(0)
    state.updatingScroll = false
    p.scrollBar = scrollBar

    scrollHost:SetScript("OnMouseWheel", function(_, delta)
        local cur = scrollBar:GetValue() or 0
        local minV, maxV = scrollBar:GetMinMaxValues()
        scrollBar:SetValue(max(minV, min(maxV, cur - (delta * 3))))
    end)

    p.rows = {}
    for i = 1, ROW_POOL_SIZE do
        local row = CreateFrame("Button", nil, scrollHost)
        row:Hide()

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        row.bg = bg

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        Paint(hl, GOLD_R, GOLD_G, GOLD_B, 0.12)

        local ico = row:CreateTexture(nil, "ARTWORK")
        ico:SetSize(16, 16)
        ico:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon = ico

        local costFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        costFS:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        costFS:SetJustifyH("RIGHT")
        costFS:SetWordWrap(false)
        row.costFS = costFS

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameFS:SetPoint("LEFT", ico, "RIGHT", 5, 0)
        nameFS:SetPoint("RIGHT", costFS, "LEFT", -6, 0)
        nameFS:SetJustifyH("LEFT")
        nameFS:SetWordWrap(false)
        row.nameFS = nameFS

        row:SetScript("OnClick", function(self)
            local item = rowSpellMap[self]
            if not item then return end
            if item.kind == "header" then
                state.collapsed[item.section] = not state.collapsed[item.section]
                RebuildRows()
                RenderPanelRows()
            end
        end)

        row:SetScript("OnEnter", function(self)
            local item = rowSpellMap[self]
            if not item or item.kind ~= "spell" or not GameTooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if GameTooltip.SetSpellByID then
                pcall(GameTooltip.SetSpellByID, GameTooltip, item.id)
            else
                GameTooltip:AddLine(item.name, GOLD_R, GOLD_G, GOLD_B)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Required Level", tostring(item.level), 0.75, 0.75, 0.75, 1, 1, 1)
            GameTooltip:AddDoubleLine("Training Cost", FormatCoins(item.cost), 0.75, 0.75, 0.75, 1, 1, 1)
            GameTooltip:Show()
        end)

        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        p.rows[i] = row
    end

    p:SetScript("OnSizeChanged", function()
        if p:IsShown() then
            RenderPanelRows()
        end
    end)

    p:Hide()
    state.panel = p
    return p
end

local function OpenTrainingPanel(cf)
    if InCombat() or not cf then
        return
    end
    local panel = EnsureTrainingPanel(cf)
    local host = cf.RightPaneHost

    -- If Forever's right pane is collapsed, expand it out of combat so our panel fits cleanly.
    if host and cf.IsRightPaneCollapsed and cf:IsRightPaneCollapsed() and cf.SetRightPaneCollapsed then
        pcall(cf.SetRightPaneCollapsed, cf, false)
    end

    panel:ClearAllPoints()
    if host and host.GetObjectType then
        panel:SetParent(host)
        panel:SetPoint("TOPLEFT", host, "TOPLEFT", 6, -6)
        panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -6, 6)

        -- Hide current RightPaneHost children cleanly without touching Blizzard frame fields.
        state.hiddenRightChildren = {}
        local children = { host:GetChildren() }
        for i = 1, #children do
            local child = children[i]
            if child and child ~= panel and child.IsShown and child:IsShown() then
                state.hiddenRightChildren[#state.hiddenRightChildren + 1] = child
                pcall(child.Hide, child)
            end
        end
    else
        panel:SetParent(cf)
        panel:SetSize(296, max(360, (SafeNum(cf:GetHeight(), 420) or 420) - 24))
        panel:SetPoint("TOPLEFT", cf, "TOPRIGHT", 46, -10)
    end

    state.panelOpen = true
    WT:RefreshData()
    panel:Show()
    RenderPanelRows()
    if UpdateSideTabHighlight then
        UpdateSideTabHighlight()
    end
end

local function ToggleTrainingPanel()
    if InCombat() then
        if XiusUI and XiusUI.Print then
            XiusUI:Print("Cannot toggle What's Training during combat.", true)
        end
        return
    end
    local cf = _G.CharacterFrame
    if not cf then return end
    if state.panelOpen then
        CloseTrainingPanel(true)
    else
        OpenTrainingPanel(cf)
    end
end

---------------------------------------------------------------------------
-- CharacterFrame Right-Side Rail Button (Directly Below Statistics)
---------------------------------------------------------------------------

UpdateSideTabHighlight = function()
    local btn = state.sideTab
    if not btn then
        return
    end
    local avail = #state.available
    local isOpen = state.panelOpen and true or false

    if isOpen then
        -- Active gold edge matching native active Character tab outline
        for i = 1, 4 do
            Paint(btn.edges[i], GOLD_R, GOLD_G, GOLD_B, 0.98)
            btn.edges[i]:Show()
        end
        Paint(btn.innerGlow, GOLD_R, GOLD_G, GOLD_B, 0.14)
        btn.innerGlow:Show()
    elseif avail > 0 then
        -- Crisp green edge highlight when >= 1 trainable spell exists at current level
        for i = 1, 4 do
            Paint(btn.edges[i], GREEN_R, GREEN_G, GREEN_B, 0.95)
            btn.edges[i]:Show()
        end
        Paint(btn.innerGlow, GREEN_R, GREEN_G, GREEN_B, 0.16)
        btn.innerGlow:Show()
    else
        for i = 1, 4 do
            Paint(btn.edges[i], BORDER_R, BORDER_G, BORDER_B, 0.90)
            btn.edges[i]:Show()
        end
        btn.innerGlow:Hide()
    end

    if avail > 0 then
        btn.badgeFS:SetText(tostring(avail))
        btn.badgeFS:Show()
    else
        btn.badgeFS:Hide()
    end
end

local function FindLastSideRailTab(cf)
    local modeTabs = cf and cf.ModeTabs
    local tabs = modeTabs and modeTabs.Tabs
    if type(tabs) ~= "table" then
        return nil, nil, -4
    end
    local lastTab = nil
    local prevTab = nil
    for i = 1, #tabs do
        local t = tabs[i]
        if type(t) == "table" and t.IsShown and t:IsShown() then
            prevTab = lastTab
            lastTab = t
        end
    end
    local gap = -4
    if lastTab and prevTab and prevTab.GetBottom and lastTab.GetTop then
        local okP, pb = pcall(prevTab.GetBottom, prevTab)
        local okL, lt = pcall(lastTab.GetTop, lastTab)
        pb = okP and SafeNum(pb, nil) or nil
        lt = okL and SafeNum(lt, nil) or nil
        if pb and lt then
            local measured = floor((lt - pb) + 0.5)
            if measured <= 2 and measured >= -20 then
                gap = measured
            end
        end
    end
    return lastTab, tabs, gap
end

local function AnchorSideTab(cf)
    if InCombat() or not cf or not state.sideTab then
        return
    end
    local btn = state.sideTab
    local lastTab, tabs, gap = FindLastSideRailTab(cf)
    btn:ClearAllPoints()
    if lastTab then
        local w = SafeNum(lastTab:GetWidth(), 38) or 38
        local h = SafeNum(lastTab:GetHeight(), 38) or 38
        if w < 28 then w = 38 end
        if h < 28 then h = 38 end
        btn:SetSize(w, h)
        btn:SetPoint("TOPLEFT", lastTab, "BOTTOMLEFT", 0, gap)
        -- Hook every native rail tab so clicking one auto-closes What's Training.
        if type(tabs) == "table" then
            for i = 1, #tabs do
                local t = tabs[i]
                if type(t) == "table" and not tabHooked[t] and t.HookScript then
                    tabHooked[t] = true
                    pcall(t.HookScript, t, "OnClick", function()
                        if state.panelOpen then
                            CloseTrainingPanel(false)
                        end
                    end)
                end
            end
        end
    else
        btn:SetSize(38, 38)
        btn:SetPoint("TOPLEFT", cf, "TOPRIGHT", 3, -230)
    end
    btn:Show()
    UpdateSideTabHighlight()
end

local function EnsureSideTab(cf)
    if state.sideTab then
        return state.sideTab
    end
    local btn = CreateFrame("Button", "XiusCoreWhatsTrainingTab", cf, "BackdropTemplate")
    btn:SetSize(38, 38)
    btn:SetFrameLevel((cf:GetFrameLevel() or 5) + 8)
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        btn:SetBackdropColor(BG_R, BG_G, BG_B, 0.94)
        btn:SetBackdropBorderColor(BORDER_R, BORDER_G, BORDER_B, 0.90)
    end

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -4)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 4)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.icon = icon

    local innerGlow = btn:CreateTexture(nil, "OVERLAY")
    innerGlow:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    innerGlow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    innerGlow:Hide()
    btn.innerGlow = innerGlow

    -- Crisp 2px outer border matching active tab highlight shape (green when untrained, gold when active)
    local edges = {}
    for i = 1, 4 do
        edges[i] = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    end
    edges[1]:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    edges[1]:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    edges[1]:SetHeight(2)
    edges[2]:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    edges[2]:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    edges[2]:SetHeight(2)
    edges[3]:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    edges[3]:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    edges[3]:SetWidth(2)
    edges[4]:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    edges[4]:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    edges[4]:SetWidth(2)
    btn.edges = edges

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Paint(hl, 1, 1, 1, 0.12)

    local badgeFS = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    badgeFS:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    badgeFS:SetTextColor(GREEN_R, GREEN_G, GREEN_B)
    badgeFS:Hide()
    btn.badgeFS = badgeFS

    btn:SetScript("OnClick", ToggleTrainingPanel)
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("What's Training", GOLD_R, GOLD_G, GOLD_B)
        local avail = #state.available
        if avail > 0 then
            GameTooltip:AddLine(
                format("%d untrained %s available (%s)", avail, avail == 1 and "spell" or "spells", FormatCoins(state.totalAvailableCost)),
                GREEN_R, GREEN_G, GREEN_B
            )
        else
            GameTooltip:AddLine("All spells trained for your current level.", 0.78, 0.78, 0.82)
        end
        GameTooltip:AddLine("Click to toggle training panel.", 0.65, 0.65, 0.68)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    state.sideTab = btn
    frameMeta[cf] = frameMeta[cf] or {}
    frameMeta[cf].tab = btn
    return btn
end

local function AttachToCharacterFrame()
    local cf = _G.CharacterFrame
    if not cf or state.characterHooked then
        return
    end
    state.characterHooked = true
    EnsureSideTab(cf)

    if cf.UpdateTabLayout then
        hooksecurefunc(cf, "UpdateTabLayout", function(self)
            AnchorSideTab(self)
        end)
    end
    if cf.HookScript then
        pcall(cf.HookScript, cf, "OnShow", function(self)
            WT:RefreshData()
            AnchorSideTab(self)
        end)
        pcall(cf.HookScript, cf, "OnHide", function()
            CloseTrainingPanel(true)
        end)
    end
    if cf:IsShown() then
        AnchorSideTab(cf)
    end
end

---------------------------------------------------------------------------
-- Debounced Event Driver (Zero Idle OnUpdate)
---------------------------------------------------------------------------

local function ScheduleRefresh(overrideLevel)
    if state.refreshTimer and state.refreshTimer.Cancel then
        state.refreshTimer:Cancel()
        state.refreshTimer = nil
    end
    if C_Timer and C_Timer.NewTimer then
        state.refreshTimer = C_Timer.NewTimer(0.25, function()
            state.refreshTimer = nil
            WT:RefreshData(overrideLevel)
        end)
    else
        WT:RefreshData(overrideLevel)
    end
end

local ev = CreateFrame("Frame")
local EVENTS = {
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_LEVEL_UP",
    "LEARNED_SPELL_IN_TAB",
    "LEARNED_SPELL_IN_SKILL_LINE",
    "SPELLS_CHANGED",
    "SPELL_DATA_LOAD_RESULT",
    "PLAYER_REGEN_DISABLED",
}
for i = 1, #EVENTS do
    pcall(ev.RegisterEvent, ev, EVENTS[i])
end

ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        LoadPlayerClassCatalog()
        AttachToCharacterFrame()
        ScheduleRefresh()
    elseif event == "PLAYER_LEVEL_UP" then
        local newLevel = SafeNum(arg1, nil)
        ScheduleRefresh(newLevel)
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Never leave custom overlay open over Blizzard CharacterFrame during combat transitions.
        if state.panelOpen and not InCombat() then
            CloseTrainingPanel(true)
        end
    else
        if not state.characterHooked then
            AttachToCharacterFrame()
        end
        ScheduleRefresh()
    end
end)
