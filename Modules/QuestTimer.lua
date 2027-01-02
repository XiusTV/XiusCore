--[[
    Xius Core — Decoupled Persistent Quest Timer
    Displays active timed quests (title + live MM:SS countdown with urgency colors)
    in a lightweight standalone frame parented to UIParent, completely independent
    of Blizzard's Objectives tracker so timed quests stay visible even when
    Objectives is collapsed or hidden.
    - 3-theme aware via XiusCore:ApplyPanelBackdrop / ApplyHeaderFont / RegisterThemeCallback
    - Movable via XiusCore's Unlock Frames mover system (position saved in SavedVariables)
    - Zero idle ticker when no timed quests are active
    - Combat-safe (defers protected calls to PLAYER_REGEN_ENABLED) & secret-safe
]]

local _, ns = ...

local setmetatable = setmetatable
local type = type
local pairs = pairs
local pcall = pcall
local select = select
local tonumber = tonumber
local tostring = tostring
local floor = math.floor
local max = math.max
local format = string.format

local CreateFrame = CreateFrame
local C_Timer = C_Timer

local QT = {}
ns.QuestTimer = QT
if _G.XiusCore then
    _G.XiusCore.QuestTimer = QT
end

local FRAME_WIDTH = 244
local HEADER_H = 22
local ROW_H = 18
local PAD_X = 10
local PAD_Y = 6

local mainFrame = nil
local headerBg = nil
local headerRule = nil
local headerFS = nil
local rows = {}
local rowEntries = setmetatable({}, { __mode = "k" })
local activeTimers = {}
local ticker = nil
local pendingRefresh = false
local moverUnlocked = false
local themeRegistered = false
local moverRegistered = false

local qlState = {
    rowFS = setmetatable({}, { __mode = "k" }),
    detailFS = setmetatable({}, { __mode = "k" }),
    hookedFrames = setmetatable({}, { __mode = "k" }),
    hooksInstalled = {},
    byLogIndex = {},
    byQuestID = {},
    tickFrame = nil,
    tickActive = false,
    tickAccum = 0,
    pendingLogRefresh = false,
}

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
    local fn = _G.InCombatLockdown
    if type(fn) == "function" then
        local ok, locked = pcall(fn)
        if ok and not IsSecret(locked) and locked then
            return true
        end
    end
    return false
end

local function EnsureQoLDB()
    local xui = _G.XiusUI
    local qolMod = type(xui) == "table" and type(xui.modules) == "table" and xui.modules.QoL or nil
    if type(qolMod) == "table" and type(qolMod.GetDB) == "function" then
        local ok, db = pcall(qolMod.GetDB, qolMod)
        if ok and type(db) == "table" then
            return db
        end
    end
    local root = (type(_G.XiusCoreDB) == "table" and _G.XiusCoreDB)
        or (type(_G.XiusUIDB) == "table" and _G.XiusUIDB)
        or nil
    if type(root) ~= "table" then
        return nil
    end
    if type(root.qol) ~= "table" then
        root.qol = {}
    end
    return root.qol
end

function QT.FormatClock(sec)
    sec = max(0, floor((tonumber(sec) or 0) + 0.5))
    local m = floor(sec / 60)
    local s = sec % 60
    return format("%d:%02d", m, s)
end

function QT.GetUrgencyColor(sec)
    sec = tonumber(sec) or 0
    if sec < 60 then
        return 1.00, 0.25, 0.22 -- Red under 1:00
    end
    if sec < 300 then
        return 1.00, 0.72, 0.18 -- Amber under 5:00
    end
    local core = _G.XiusCore
    local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
    if tok then
        return tok.textR, tok.textG, tok.textB
    end
    return 0.90, 0.88, 0.83
end

local function ResolveQuestTitle(logIndex, questID)
    if logIndex and type(_G.GetQuestLogTitle) == "function" then
        local ok, title, _, _, _, _, _, _, qid = pcall(_G.GetQuestLogTitle, logIndex)
        if ok then
            local cleanTitle = SafeStr(title)
            local cleanQID = SafeNum(qid)
            if cleanTitle and cleanTitle ~= "" then
                return cleanTitle, cleanQID or questID
            end
        end
    end
    local ql = _G.C_QuestLog
    if type(ql) == "table" then
        if logIndex and type(ql.GetInfo) == "function" then
            local ok, info = pcall(ql.GetInfo, logIndex)
            if ok and type(info) == "table" and not IsSecret(info) then
                ---@type any
                local qi = info
                local t = SafeStr(qi.title)
                local q = SafeNum(qi.questID)
                if t and t ~= "" then
                    return t, q or questID
                end
            end
        end
        if questID and type(ql.GetTitleForQuestID) == "function" then
            local ok, t = pcall(ql.GetTitleForQuestID, questID)
            local clean = ok and SafeStr(t) or nil
            if clean and clean ~= "" then
                return clean, questID
            end
        end
    end
    return "Timed Quest", questID
end

function QT.ScanTimers()
    for i = #activeTimers, 1, -1 do
        activeTimers[i] = nil
    end

    -- Primary Classic / WoW Forever API: GetQuestTimers() + GetQuestIndexForTimer(i)
    local getTimers = _G.GetQuestTimers
    if type(getTimers) == "function" then
        local raw = { pcall(getTimers) }
        if raw[1] then
            for i = 2, #raw do
                local rem = SafeNum(raw[i])
                if rem and rem > 0 then
                    local timerIndex = i - 1
                    local logIdx = nil
                    if type(_G.GetQuestIndexForTimer) == "function" then
                        local okI, idx = pcall(_G.GetQuestIndexForTimer, timerIndex)
                        logIdx = okI and SafeNum(idx) or nil
                    end
                    local title, qid = ResolveQuestTitle(logIdx, nil)
                    activeTimers[#activeTimers + 1] = {
                        title = title,
                        remaining = rem,
                        logIndex = logIdx,
                        questID = qid,
                    }
                end
            end
        end
    end

    -- Fallback: C_QuestLog.GetTimeAllowed(questID) if GetQuestTimers returned none
    if #activeTimers == 0 then
        local ql = _G.C_QuestLog
        if type(ql) == "table" and type(ql.GetNumQuestLogEntries) == "function"
            and type(ql.GetInfo) == "function" and type(ql.GetTimeAllowed) == "function" then
            local okN, num = pcall(ql.GetNumQuestLogEntries)
            num = okN and SafeNum(num) or 0
            for i = 1, num do
                local okI, info = pcall(ql.GetInfo, i)
                if okI and type(info) == "table" and not IsSecret(info) then
                    ---@type any
                    local qi = info
                    local qid = (not qi.isHeader) and SafeNum(qi.questID) or nil
                    if qid and qid > 0 then
                        local okT, total, elapsed = pcall(ql.GetTimeAllowed, qid)
                        total = okT and SafeNum(total) or nil
                        elapsed = okT and SafeNum(elapsed) or 0
                        if total and total > 0 then
                            local rem = total - (elapsed or 0)
                            if rem > 0 then
                                local title = SafeStr(qi.title) or "Timed Quest"
                                activeTimers[#activeTimers + 1] = {
                                    title = title,
                                    remaining = rem,
                                    logIndex = i,
                                    questID = qid,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    return activeTimers
end

local function RebuildTimerMaps()
    local byIdx = qlState.byLogIndex
    local byQID = qlState.byQuestID
    for k in pairs(byIdx) do
        byIdx[k] = nil
    end
    for k in pairs(byQID) do
        byQID[k] = nil
    end
    for i = 1, #activeTimers do
        local e = activeTimers[i]
        if e.logIndex then
            byIdx[e.logIndex] = e
        end
        if e.questID then
            byQID[e.questID] = e
        end
    end
end

function QT.GetTimerForQuest(questID, logIndex)
    local qid = SafeNum(questID)
    if qid and qlState.byQuestID[qid] then
        return qlState.byQuestID[qid]
    end
    local idx = SafeNum(logIndex)
    if idx and qlState.byLogIndex[idx] then
        return qlState.byLogIndex[idx]
    end
    return nil
end

local function OpenQuestInLog(entry)
    if not entry or InCombat() then
        return
    end
    if entry.questID and type(_G.QuestMapFrame_OpenToQuestDetails) == "function" then
        pcall(_G.QuestMapFrame_OpenToQuestDetails, entry.questID)
        return
    end
    if entry.logIndex and type(_G.SelectQuestLogEntry) == "function" then
        pcall(_G.SelectQuestLogEntry, entry.logIndex)
        if _G.QuestLogFrame and type(_G.ShowUIPanel) == "function" then
            pcall(_G.ShowUIPanel, _G.QuestLogFrame)
        elseif type(_G.ToggleQuestLog) == "function" then
            pcall(_G.ToggleQuestLog)
        end
    end
end

local function SavePosition()
    if not mainFrame or type(mainFrame.GetPoint) ~= "function" then
        return
    end
    local db = EnsureQoLDB()
    if not db then
        return
    end
    local ok, pt, _, relPt, x, y = pcall(mainFrame.GetPoint, mainFrame, 1)
    if ok and SafeStr(pt) and SafeNum(x) and SafeNum(y) then
        db.questTimerPos = {
            point = pt,
            relPoint = SafeStr(relPt) or pt,
            x = floor(x + 0.5),
            y = floor(y + 0.5),
        }
    end
end

local function RestorePosition()
    if not mainFrame or InCombat() then
        return
    end
    if type(mainFrame.ClearAllPoints) == "function" then
        pcall(mainFrame.ClearAllPoints, mainFrame)
    end
    local db = EnsureQoLDB()
    local pos = db and type(db.questTimerPos) == "table" and db.questTimerPos or nil
    if pos and SafeStr(pos.point) and SafeNum(pos.x) and SafeNum(pos.y) then
        pcall(mainFrame.SetPoint, mainFrame, pos.point, _G.UIParent, SafeStr(pos.relPoint) or pos.point, pos.x, pos.y)
    else
        pcall(mainFrame.SetPoint, mainFrame, "TOPRIGHT", _G.UIParent, "TOPRIGHT", -220, -210)
    end
end

function QT.ApplyTheme()
    local core = _G.XiusCore
    if mainFrame then
        if type(core) == "table" and type(core.ApplyPanelBackdrop) == "function" then
            core:ApplyPanelBackdrop(mainFrame, "window")
        end
        if type(core) == "table" and type(core.ApplyHeaderBar) == "function" then
            core:ApplyHeaderBar(headerBg, headerRule, headerFS, 12)
        elseif headerFS and type(core) == "table" and type(core.ApplyHeaderFont) == "function" then
            core:ApplyHeaderFont(headerFS, 12)
        end
        local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
        for i = 1, #rows do
            local r = rows[i]
            if r and r.nameFS and tok then
                pcall(r.nameFS.SetTextColor, r.nameFS, tok.textR, tok.textG, tok.textB, tok.textA)
            end
            local entry = r and r.btn and rowEntries[r.btn] or nil
            if r and r.timeFS and entry then
                local ur, ug, ub = QT.GetUrgencyColor(entry.remaining)
                pcall(r.timeFS.SetTextColor, r.timeFS, ur, ug, ub, 1)
            end
        end
    end
    if type(QT.UpdateQuestLogs) == "function" then
        QT.UpdateQuestLogs(false)
    end
    return true
end

local function EnsureRow(index)
    local r = rows[index]
    if r then
        return r
    end
    local btn = CreateFrame("Button", nil, mainFrame)
    pcall(btn.SetHeight, btn, ROW_H)
    local topOff = 4 + HEADER_H + PAD_Y + ((index - 1) * ROW_H)
    pcall(btn.SetPoint, btn, "TOPLEFT", mainFrame, "TOPLEFT", PAD_X, -topOff)
    pcall(btn.SetPoint, btn, "TOPRIGHT", mainFrame, "TOPRIGHT", -PAD_X, -topOff)

    local timeFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pcall(timeFS.SetPoint, timeFS, "RIGHT", btn, "RIGHT", 0, 0)
    pcall(timeFS.SetJustifyH, timeFS, "RIGHT")
    pcall(timeFS.SetWidth, timeFS, 46)

    local nameFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pcall(nameFS.SetPoint, nameFS, "LEFT", btn, "LEFT", 0, 0)
    pcall(nameFS.SetPoint, nameFS, "RIGHT", timeFS, "LEFT", -6, 0)
    pcall(nameFS.SetJustifyH, nameFS, "LEFT")
    if type(nameFS.SetWordWrap) == "function" then
        pcall(nameFS.SetWordWrap, nameFS, false)
    end

    btn:SetScript("OnClick", function(self)
        OpenQuestInLog(rowEntries[self])
    end)

    r = { btn = btn, nameFS = nameFS, timeFS = timeFS }
    rows[index] = r
    return r
end

local function EnsureFrame()
    if mainFrame then
        return mainFrame
    end
    if type(CreateFrame) ~= "function" then
        return nil
    end
    local tmpl = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusCoreQuestTimerFrame", _G.UIParent, tmpl)
    if not f then
        return nil
    end
    pcall(f.SetSize, f, FRAME_WIDTH, 4 + HEADER_H + (PAD_Y * 2) + ROW_H + 2)
    pcall(f.SetFrameStrata, f, "MEDIUM")
    pcall(f.SetClampedToScreen, f, true)
    pcall(f.SetMovable, f, true)
    pcall(f.EnableMouse, f, true)
    pcall(f.RegisterForDrag, f, "LeftButton")
    f:SetScript("OnDragStart", function(self)
        if moverUnlocked and not InCombat() and type(self.StartMoving) == "function" then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if type(self.StopMovingOrSizing) == "function" then
            self:StopMovingOrSizing()
        end
        SavePosition()
    end)

    if type(f.CreateTexture) == "function" then
        headerBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        if headerBg then
            pcall(headerBg.SetPoint, headerBg, "TOPLEFT", f, "TOPLEFT", 4, -4)
            pcall(headerBg.SetPoint, headerBg, "TOPRIGHT", f, "TOPRIGHT", -4, -4)
            pcall(headerBg.SetHeight, headerBg, HEADER_H)
        end
        headerRule = f:CreateTexture(nil, "BORDER", nil, 1)
        if headerRule then
            pcall(headerRule.SetPoint, headerRule, "BOTTOMLEFT", headerBg or f, "BOTTOMLEFT", 0, 0)
            pcall(headerRule.SetPoint, headerRule, "BOTTOMRIGHT", headerBg or f, "BOTTOMRIGHT", 0, 0)
            pcall(headerRule.SetHeight, headerRule, 1)
        end
    end

    headerFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pcall(headerFS.SetPoint, headerFS, "LEFT", headerBg or f, "LEFT", 8, 0)
    pcall(headerFS.SetPoint, headerFS, "RIGHT", headerBg or f, "RIGHT", -8, 0)
    pcall(headerFS.SetJustifyH, headerFS, "LEFT")
    pcall(headerFS.SetText, headerFS, "Quest Timer")

    mainFrame = f
    RestorePosition()
    QT.ApplyTheme()

    if not themeRegistered and _G.XiusCore and type(_G.XiusCore.RegisterThemeCallback) == "function" then
        themeRegistered = true
        _G.XiusCore:RegisterThemeCallback("XiusCore_QuestTimer", function()
            QT.ApplyTheme()
        end)
    end
    if not moverRegistered and _G.XiusUI and type(_G.XiusUI.RegisterMover) == "function" then
        moverRegistered = true
        pcall(_G.XiusUI.RegisterMover, _G.XiusUI, "XiusCore_QuestTimer", f, "Quest Timer",
            function(unlocked)
                moverUnlocked = unlocked and true or false
            end,
            function()
                local db = EnsureQoLDB()
                if db then db.questTimerPos = nil end
                RestorePosition()
            end,
            SavePosition
        )
    end
    pcall(f.Hide, f)
    return f
end

local function StopTicker()
    if ticker and ticker.Cancel then
        pcall(ticker.Cancel, ticker)
    end
    ticker = nil
end

local eventFrame = type(CreateFrame) == "function" and CreateFrame("Frame") or nil

local function QueueCombatFlush()
    pendingRefresh = true
    if eventFrame and type(eventFrame.RegisterEvent) == "function" then
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    end
end

local function QueueLogCombatFlush()
    qlState.pendingLogRefresh = true
    if eventFrame and type(eventFrame.RegisterEvent) == "function" then
        pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_REGEN_ENABLED")
    end
end

local function IsFrameVisible(frame)
    if not frame or IsSecret(frame) then
        return false
    end
    ---@type any
    local f = frame
    if type(f.IsVisible) == "function" then
        local ok, vis = pcall(f.IsVisible, f)
        if ok and not IsSecret(vis) then
            return vis and true or false
        end
    end
    if type(f.IsShown) == "function" then
        local ok, sh = pcall(f.IsShown, f)
        if ok and not IsSecret(sh) then
            return sh and true or false
        end
    end
    return false
end

local function GetDefaultQuestMapFrame()
    ---@type any
    local wm = _G.WorldMapFrame
    if type(wm) == "table" and wm.QuestLog then
        return wm.QuestLog
    end
    return _G.QuestMapFrame
end

local function GetSelectedQuestID()
    local ql = _G.C_QuestLog
    if type(ql) == "table" and type(ql.GetSelectedQuest) == "function" then
        local ok, qid = pcall(ql.GetSelectedQuest)
        if ok then
            return SafeNum(qid)
        end
    end
    return nil
end

local function GetSelectedLogIndex()
    if type(_G.GetQuestLogSelection) == "function" then
        local ok, idx = pcall(_G.GetQuestLogSelection)
        if ok then
            return SafeNum(idx)
        end
    end
    return nil
end

local function ResolveLogIndexQuestID(logIdx)
    if not logIdx or logIdx <= 0 then
        return nil
    end
    if type(_G.GetQuestLogTitle) == "function" then
        local ok, _, _, _, _, _, _, _, qid = pcall(_G.GetQuestLogTitle, logIdx)
        if ok then
            local clean = SafeNum(qid)
            if clean and clean > 0 then
                return clean
            end
        end
    end
    local ql = _G.C_QuestLog
    if type(ql) == "table" and type(ql.GetInfo) == "function" then
        local ok, info = pcall(ql.GetInfo, logIdx)
        if ok and type(info) == "table" and not IsSecret(info) then
            ---@type any
            local qi = info
            return SafeNum(qi.questID)
        end
    end
    return nil
end

local function HasNonEmptyText(fs)
    if not fs or IsSecret(fs) then
        return false
    end
    ---@type any
    local region = fs
    if type(region.IsShown) == "function" then
        local okS, sh = pcall(region.IsShown, region)
        if okS and not IsSecret(sh) and not sh then
            return false
        end
    end
    if type(region.GetText) == "function" then
        local okT, txt = pcall(region.GetText, region)
        local clean = okT and SafeStr(txt) or nil
        if clean and clean ~= "" then
            return true
        end
    end
    return false
end

local function SetRowTimerLabel(btn, entry, rightAnchor)
    if not btn or IsSecret(btn) then
        return
    end
    ---@type any
    local fs = qlState.rowFS[btn]
    if not entry then
        if fs then
            pcall(fs.SetText, fs, "")
            pcall(fs.Hide, fs)
        end
        return
    end
    if not fs then
        ---@type any
        local b = btn
        if type(b.CreateFontString) ~= "function" then
            return
        end
        fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if not fs then
            return
        end
        pcall(fs.SetJustifyH, fs, "RIGHT")
        if type(fs.SetWordWrap) == "function" then
            pcall(fs.SetWordWrap, fs, false)
        end
        qlState.rowFS[btn] = fs
    end
    if type(fs.ClearAllPoints) == "function" then
        pcall(fs.ClearAllPoints, fs)
    end
    if rightAnchor and HasNonEmptyText(rightAnchor) then
        pcall(fs.SetPoint, fs, "RIGHT", rightAnchor, "LEFT", -4, 0)
    else
        pcall(fs.SetPoint, fs, "RIGHT", btn, "RIGHT", -6, 0)
    end
    pcall(fs.SetText, fs, "[" .. QT.FormatClock(entry.remaining) .. "]")
    local ur, ug, ub = QT.GetUrgencyColor(entry.remaining)
    pcall(fs.SetTextColor, fs, ur, ug, ub, 1)
    pcall(fs.Show, fs)
end

local function SetDetailTimerLabel(ownerKey, parent, anchorTarget, pt, relPt, offX, offY, entry)
    if not ownerKey or not parent or IsSecret(parent) then
        return
    end
    ---@type any
    local fs = qlState.detailFS[ownerKey]
    if not entry then
        if fs then
            pcall(fs.SetText, fs, "")
            pcall(fs.Hide, fs)
        end
        return
    end
    if not fs then
        ---@type any
        local p = parent
        if type(p.CreateFontString) ~= "function" then
            return
        end
        fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if not fs then
            return
        end
        pcall(fs.SetJustifyH, fs, "LEFT")
        qlState.detailFS[ownerKey] = fs
    end
    if type(fs.ClearAllPoints) == "function" then
        pcall(fs.ClearAllPoints, fs)
    end
    pcall(fs.SetPoint, fs, pt, anchorTarget or parent, relPt, offX or 0, offY or 0)
    pcall(fs.SetText, fs, "Time Remaining: " .. QT.FormatClock(entry.remaining))
    local ur, ug, ub = QT.GetUrgencyColor(entry.remaining)
    pcall(fs.SetTextColor, fs, ur, ug, ub, 1)
    pcall(fs.Show, fs)
end

local function UpdateDefaultQuestMapLog()
    ---@type any
    local qmf = GetDefaultQuestMapFrame()
    if not IsFrameVisible(qmf) then
        return false
    end

    local qf = qmf.QuestsFrame
    if qf then
        if type(qf.titleFramePool) == "table" and type(qf.titleFramePool.EnumerateActive) == "function" then
            local okE, iter, state, init = pcall(qf.titleFramePool.EnumerateActive, qf.titleFramePool)
            if okE and type(iter) == "function" then
                for btn in iter, state, init do
                    if IsFrameVisible(btn) then
                        ---@type any
                        local b = btn
                        local qid = SafeNum(b.questID)
                        local idx = SafeNum(b.questLogIndex)
                        SetRowTimerLabel(btn, QT.GetTimerForQuest(qid, idx), nil)
                    end
                end
            end
        else
            local container = qf.Contents or qf
            if container and type(container.GetChildren) == "function" then
                local children = { pcall(container.GetChildren, container) }
                if children[1] then
                    for i = 2, #children do
                        local btn = children[i]
                        if IsFrameVisible(btn) then
                            ---@type any
                            local b = btn
                            local qid = SafeNum(b.questID)
                            local idx = SafeNum(b.questLogIndex)
                            if qid or idx then
                                SetRowTimerLabel(btn, QT.GetTimerForQuest(qid, idx), nil)
                            end
                        end
                    end
                end
            end
        end
    end

    local df = qmf.DetailsFrame
    if IsFrameVisible(df) then
        local qid = SafeNum(df.questID) or GetSelectedQuestID()
        local entry = QT.GetTimerForQuest(qid, nil)
        local scrollChild = (df.ScrollFrame and type(df.ScrollFrame.GetScrollChild) == "function")
            and select(2, pcall(df.ScrollFrame.GetScrollChild, df.ScrollFrame)) or nil
        local parent = scrollChild or df
        local header = _G.QuestInfoTitleHeader
        if header and IsFrameVisible(header) then
            SetDetailTimerLabel(df, parent, header, "TOPLEFT", "BOTTOMLEFT", 0, -2, entry)
        else
            SetDetailTimerLabel(df, parent, parent, "TOPLEFT", "TOPLEFT", 10, -8, entry)
        end
    elseif df and qlState.detailFS[df] then
        SetDetailTimerLabel(df, df, df, "TOPLEFT", "TOPLEFT", 10, -8, nil)
    end
    return true
end

local function UpdateClassicBlizzardQuestLog()
    local anyShown = false
    ---@type any
    local qlf = _G.QuestLogFrame
    if IsFrameVisible(qlf) then
        anyShown = true
        local offset = 0
        if type(_G.FauxScrollFrame_GetOffset) == "function" and _G.QuestLogListScrollFrame then
            local okO, off = pcall(_G.FauxScrollFrame_GetOffset, _G.QuestLogListScrollFrame)
            offset = okO and SafeNum(off) or 0
        end
        for i = 1, 30 do
            local btn = _G["QuestLogTitle" .. i]
            if not btn then
                break
            end
            if IsFrameVisible(btn) then
                ---@type any
                local b = btn
                local logIdx = nil
                if type(b.GetID) == "function" then
                    local okId, id = pcall(b.GetID, b)
                    id = okId and SafeNum(id) or nil
                    if id and id > 0 then
                        logIdx = id
                    end
                end
                if not logIdx then
                    logIdx = offset + i
                end
                local qid = SafeNum(b.questID) or ResolveLogIndexQuestID(logIdx)
                local tagFS = b.tag or _G["QuestLogTitle" .. i .. "Tag"]
                SetRowTimerLabel(btn, QT.GetTimerForQuest(qid, logIdx), tagFS)
            else
                SetRowTimerLabel(btn, nil, nil)
            end
        end

        local selIdx = GetSelectedLogIndex()
        local selQID = GetSelectedQuestID() or ResolveLogIndexQuestID(selIdx)
        local entry = QT.GetTimerForQuest(selQID, selIdx)
        local detailChild = _G.QuestLogDetailScrollChildFrame or qlf
        local titleFS = _G.QuestLogQuestTitle
        if titleFS and IsFrameVisible(titleFS) then
            SetDetailTimerLabel(qlf, detailChild, titleFS, "TOPLEFT", "BOTTOMLEFT", 0, -2, entry)
        else
            SetDetailTimerLabel(qlf, detailChild, detailChild, "TOPLEFT", "TOPLEFT", 10, -8, entry)
        end
    end

    ---@type any
    local qdf = _G.QuestLogDetailFrame
    if IsFrameVisible(qdf) then
        anyShown = true
        local selIdx = GetSelectedLogIndex()
        local selQID = GetSelectedQuestID() or ResolveLogIndexQuestID(selIdx)
        local entry = QT.GetTimerForQuest(selQID, selIdx)
        local detailChild = _G.QuestLogDetailScrollChildFrame or qdf
        local titleFS = _G.QuestLogQuestTitle
        if titleFS and IsFrameVisible(titleFS) then
            SetDetailTimerLabel(qdf, detailChild, titleFS, "TOPLEFT", "BOTTOMLEFT", 0, -2, entry)
        else
            SetDetailTimerLabel(qdf, detailChild, detailChild, "TOPLEFT", "TOPLEFT", 10, -8, entry)
        end
    end
    return anyShown
end

local function UpdateXiusMapsClassicQuestLog()
    ---@type any
    local cql = _G.XiusMapsClassicQuestLogFrame
    if not IsFrameVisible(cql) then
        return false
    end

    local listChild = cql.listChild
    if listChild and type(listChild.GetChildren) == "function" then
        local children = { pcall(listChild.GetChildren, listChild) }
        if children[1] then
            for i = 2, #children do
                local btn = children[i]
                if IsFrameVisible(btn) then
                    ---@type any
                    local b = btn
                    local e = b._entry
                    if type(e) == "table" and not IsSecret(e) and not e.isHeader then
                        local qid = SafeNum(e.questID)
                        SetRowTimerLabel(btn, QT.GetTimerForQuest(qid, nil), b.statusFS)
                    else
                        SetRowTimerLabel(btn, nil, nil)
                    end
                end
            end
        end
    end

    local selQID = GetSelectedQuestID()
    local entry = QT.GetTimerForQuest(selQID, nil)
    local detailParent = cql.detailChild or cql
    local titleFS = cql.detailTitle
    if titleFS then
        SetDetailTimerLabel(cql, detailParent, titleFS, "TOPRIGHT", "TOPRIGHT", 0, 0, entry)
    else
        SetDetailTimerLabel(cql, detailParent, detailParent, "TOPRIGHT", "TOPRIGHT", -8, -6, entry)
    end
    return true
end

local function AnyQuestLogVisible()
    if IsFrameVisible(GetDefaultQuestMapFrame()) then
        return true
    end
    if IsFrameVisible(_G.QuestLogFrame) or IsFrameVisible(_G.QuestLogDetailFrame) then
        return true
    end
    if IsFrameVisible(_G.XiusMapsClassicQuestLogFrame) then
        return true
    end
    return false
end

local function StopLogTicker()
    if qlState.tickFrame and qlState.tickActive then
        qlState.tickActive = false
        qlState.tickAccum = 0
        pcall(qlState.tickFrame.SetScript, qlState.tickFrame, "OnUpdate", nil)
    end
end

local function SyncLogTicker()
    if AnyQuestLogVisible() and #activeTimers > 0 then
        if not qlState.tickFrame and type(CreateFrame) == "function" then
            qlState.tickFrame = CreateFrame("Frame")
        end
        if qlState.tickFrame and not qlState.tickActive then
            qlState.tickActive = true
            qlState.tickAccum = 0
            pcall(qlState.tickFrame.SetScript, qlState.tickFrame, "OnUpdate", function(_, elapsed)
                qlState.tickAccum = qlState.tickAccum + (SafeNum(elapsed) or 0)
                if qlState.tickAccum >= 1.0 then
                    qlState.tickAccum = 0
                    QT.UpdateQuestLogs(true)
                end
            end)
        end
    else
        StopLogTicker()
    end
end

local function HookFrameShowHide(frame)
    if not frame or IsSecret(frame) or qlState.hookedFrames[frame] then
        return
    end
    ---@type any
    local f = frame
    if type(f.HookScript) ~= "function" then
        return
    end
    qlState.hookedFrames[frame] = true
    pcall(f.HookScript, f, "OnShow", function()
        QT.UpdateQuestLogs(true)
    end)
    pcall(f.HookScript, f, "OnHide", function()
        SyncLogTicker()
    end)
end

local function SafeHookGlobal(funcName)
    if qlState.hooksInstalled[funcName] then
        return
    end
    ---@type any
    local hsf = _G.hooksecurefunc
    if type(hsf) == "function" and type(_G[funcName]) == "function" then
        qlState.hooksInstalled[funcName] = true
        pcall(function()
            hsf(funcName, function()
                QT.UpdateQuestLogs(false)
            end)
        end)
    end
end

local function EnsureQuestLogHooks()
    if not themeRegistered and _G.XiusCore and type(_G.XiusCore.RegisterThemeCallback) == "function" then
        themeRegistered = true
        _G.XiusCore:RegisterThemeCallback("XiusCore_QuestTimer", function()
            QT.ApplyTheme()
        end)
    end

    SafeHookGlobal("QuestMapFrame_UpdateAll")
    SafeHookGlobal("QuestMapFrame_ShowQuestDetails")
    SafeHookGlobal("QuestLog_Update")
    SafeHookGlobal("QuestLog_UpdateQuestDetails")
    SafeHookGlobal("SelectQuestLogEntry")

    ---@type any
    local hsf = _G.hooksecurefunc
    if not qlState.hooksInstalled["C_QuestLog.SetSelectedQuest"]
        and type(hsf) == "function"
        and type(_G.C_QuestLog) == "table"
        and type(_G.C_QuestLog.SetSelectedQuest) == "function" then
        qlState.hooksInstalled["C_QuestLog.SetSelectedQuest"] = true
        pcall(function()
            hsf(_G.C_QuestLog, "SetSelectedQuest", function()
                QT.UpdateQuestLogs(false)
            end)
        end)
    end

    ---@type any
    local qmf = GetDefaultQuestMapFrame()
    if qmf then
        HookFrameShowHide(qmf)
        if qmf.DetailsFrame then
            HookFrameShowHide(qmf.DetailsFrame)
        end
    end
    HookFrameShowHide(_G.QuestLogFrame)
    HookFrameShowHide(_G.QuestLogDetailFrame)
    HookFrameShowHide(_G.XiusMapsClassicQuestLogFrame)
end

function QT.UpdateQuestLogs(rescan)
    if rescan ~= false then
        QT.ScanTimers()
    end
    RebuildTimerMaps()

    if InCombat() then
        QueueLogCombatFlush()
        return false
    end
    qlState.pendingLogRefresh = false

    EnsureQuestLogHooks()
    UpdateDefaultQuestMapLog()
    UpdateClassicBlizzardQuestLog()
    UpdateXiusMapsClassicQuestLog()
    SyncLogTicker()
    return true
end

function QT.GetQuestLogRowLabel(btn)
    return btn and qlState.rowFS[btn] or nil
end

function QT.GetQuestLogDetailLabel(owner)
    return owner and qlState.detailFS[owner] or nil
end

function QT.IsLogTickerActive()
    return qlState.tickActive and true or false
end

function QT.Refresh()
    local list = QT.ScanTimers()
    RebuildTimerMaps()
    local count = #list
    if count == 0 then
        StopTicker()
        if mainFrame then
            if InCombat() then
                QueueCombatFlush()
                return false
            end
            pendingRefresh = false
            pcall(mainFrame.Hide, mainFrame)
        end
        QT.UpdateQuestLogs(false)
        return true
    end

    if InCombat() then
        QueueCombatFlush()
        return false
    end
    pendingRefresh = false

    local f = EnsureFrame()
    if not f then
        QT.UpdateQuestLogs(false)
        return false
    end

    local h = 4 + HEADER_H + (PAD_Y * 2) + (count * ROW_H) + 2
    pcall(f.SetSize, f, FRAME_WIDTH, h)

    local core = _G.XiusCore
    local tok = (type(core) == "table" and type(core.GetThemeTokens) == "function") and core:GetThemeTokens() or nil
    for i = 1, count do
        local e = list[i]
        local r = EnsureRow(i)
        rowEntries[r.btn] = e
        pcall(r.nameFS.SetText, r.nameFS, e.title or "Timed Quest")
        if tok then
            pcall(r.nameFS.SetTextColor, r.nameFS, tok.textR, tok.textG, tok.textB, tok.textA)
        end
        pcall(r.timeFS.SetText, r.timeFS, QT.FormatClock(e.remaining))
        local ur, ug, ub = QT.GetUrgencyColor(e.remaining)
        pcall(r.timeFS.SetTextColor, r.timeFS, ur, ug, ub, 1)
        pcall(r.btn.Show, r.btn)
    end
    for i = count + 1, #rows do
        rowEntries[rows[i].btn] = nil
        pcall(rows[i].btn.Hide, rows[i].btn)
    end
    pcall(f.Show, f)

    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1.0, function()
            QT.Refresh()
        end)
    end
    QT.UpdateQuestLogs(false)
    return true
end

function QT.GetFrame()
    return mainFrame
end

function QT.GetRows()
    return rows
end

function QT.GetHeaderChrome()
    return headerBg, headerRule, headerFS
end

if eventFrame and type(eventFrame.RegisterEvent) == "function" and type(eventFrame.SetScript) == "function" then
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_ENTERING_WORLD")
    pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_LOG_UPDATE")
    pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_ACCEPTED")
    pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_REMOVED")
    pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_WATCH_UPDATE")
    eventFrame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" then
            pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED")
            if pendingRefresh then
                QT.Refresh()
            elseif qlState.pendingLogRefresh then
                QT.UpdateQuestLogs(true)
            end
        else
            QT.Refresh()
        end
    end)
end
