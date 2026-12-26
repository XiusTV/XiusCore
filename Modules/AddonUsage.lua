local addonName, ns = ...

--[[
    Addon Usage
    Memory and CPU list for the Xius Core settings window.
    Nothing is measured until you open Addon Usage or type /xusage.
    The Game Menu "Top 15" option only adds lines after Blizzard draws its tooltip.
]]

ns.Usage = ns.Usage or {}
ns.Usage.INTERVAL = 1.5
ns.Usage.ROW_H = 18
ns.Usage.MENU_TOP = 15
ns.Usage.BLIZZARD_TOP = 3
ns.Usage.sortKey = "memory"
ns.Usage.sortDesc = true
ns.Usage.paused = false
ns.Usage.search = ""
ns.Usage.xiusOnly = false
ns.Usage.goldR = 1
ns.Usage.goldG = 209 / 255
ns.Usage.goldB = 0
ns.Usage.columns = {
    { key = "name", text = "AddOn / Module", width = 0.30, align = "LEFT" },
    { key = "memory", text = "Memory (KB)", width = 0.18, align = "RIGHT" },
    { key = "delta", text = "Delta (KB/s)", width = 0.17, align = "RIGHT" },
    { key = "avg", text = "CPU (ms)", width = 0.21, align = "RIGHT" },
    { key = "ram", text = "% RAM", width = 0.14, align = "RIGHT" },
}

function ns.Usage:Lib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

function ns.Usage:DB(create)
    local root
    if XiusUI and XiusUI.CoreDB then
        root = XiusUI:CoreDB()
    elseif type(XiusCoreDB) == "table" then
        root = XiusCoreDB
    elseif create then
        XiusCoreDB = {}
        root = XiusCoreDB
    end
    if type(root) ~= "table" then
        return nil
    end
    if type(root.usage) ~= "table" then
        if not create then
            return nil
        end
        root.usage = {}
    end
    return root.usage
end

function ns.Usage:MenuTop15()
    local db = self:DB(false)
    return db and db.menuTop15 and true or false
end

function ns.Usage:Num(value)
    local core = XiusCore or XiusUI
    if core and core.Hidden and core:Hidden(value) then
        return nil
    end
    return tonumber(value)
end

function ns.Usage:Plain(text)
    local core = XiusCore or XiusUI
    if core and core.Hidden and core:Hidden(text) then
        return ""
    end
    text = tostring(text or "")
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "|T.-|t", "")
    text = string.gsub(text, "|H.-|h", "")
    return text
end

function ns.Usage:ProfilerOn()
    local profiler = C_AddOnProfiler
    if type(profiler) ~= "table" or type(profiler.IsEnabled) ~= "function" then
        return false
    end
    local ok, enabled = pcall(profiler.IsEnabled)
    if not ok then
        ok, enabled = pcall(profiler.IsEnabled, profiler)
    end
    return ok and enabled and true or false
end

function ns.Usage:ScriptProfileOn()
    if not C_CVar or type(C_CVar.GetCVar) ~= "function" then
        return false
    end
    local ok, value = pcall(C_CVar.GetCVar, "scriptProfile")
    return ok and value == "1"
end

function ns.Usage:MetricEnum()
    local metric = Enum and Enum.AddOnProfilerMetric
    if type(metric) ~= "table" then
        return nil
    end
    if not metric.RecentAverageTime or not metric.SessionAverageTime or not metric.PeakTime then
        return nil
    end
    return metric
end

function ns.Usage:Metric(name, metric)
    if not metric or not name or type(C_AddOnProfiler) ~= "table" or type(C_AddOnProfiler.GetAddOnMetric) ~= "function" then
        return nil
    end
    local ok, value = pcall(C_AddOnProfiler.GetAddOnMetric, name, metric)
    if not ok then
        return nil
    end
    return self:Num(value)
end

function ns.Usage:Overall(metric)
    if not metric or type(C_AddOnProfiler) ~= "table" or type(C_AddOnProfiler.GetOverallMetric) ~= "function" then
        return nil
    end
    local ok, value = pcall(C_AddOnProfiler.GetOverallMetric, metric)
    if not ok then
        return nil
    end
    return self:Num(value)
end

function ns.Usage:Application(metric)
    if not metric or type(C_AddOnProfiler) ~= "table" or type(C_AddOnProfiler.GetApplicationMetric) ~= "function" then
        return nil
    end
    local ok, value = pcall(C_AddOnProfiler.GetApplicationMetric, metric)
    if not ok then
        return nil
    end
    return self:Num(value)
end

function ns.Usage:AddonPercent(name, metric)
    local app = self:Application(metric)
    local overall = self:Overall(metric)
    local addon = self:Metric(name, metric)
    if not app or not overall or not addon then
        return nil
    end
    local relative = app - overall + addon
    if relative <= 0 then
        return nil
    end
    return (addon / relative) * 100
end

function ns.Usage:FormatPct(pct)
    if not pct then
        return "—"
    end
    if pct >= 10 then
        return string.format("%.0f%%", pct)
    elseif pct >= 1 then
        return string.format("%.1f%%", pct)
    end
    return string.format("%.2f%%", pct)
end

function ns.Usage:FormatMS(ms)
    if not ms then
        return "—"
    end
    return string.format("%.2f ms", ms)
end

function ns.Usage:FormatCPU(ms, pct)
    if not ms then
        return "—"
    end
    if pct then
        return string.format("%.2f ms  %s", ms, self:FormatPct(pct))
    end
    return string.format("%.2f ms", ms)
end

function ns.Usage:Slot(index)
    local slots = self.slots
    if not slots then
        slots = {}
        self.slots = slots
    end
    local row = slots[index]
    if not row then
        row = {}
        slots[index] = row
    end
    return row
end

function ns.Usage:ReadAddon(index)
    local name, title = C_AddOns.GetAddOnInfo(index)
    if type(name) ~= "string" or name == "" then
        name = "Addon " .. tostring(index)
    end
    local kb = 0
    if type(GetAddOnMemoryUsage) == "function" then
        kb = self:Num(GetAddOnMemoryUsage(index)) or 0
    end
    return name, self:Plain(title), kb
end

function ns.Usage:FormatKB(kb)
    kb = tonumber(kb) or 0
    if kb >= 1000 then
        local whole = math.floor(kb + 0.5)
        local s = tostring(whole)
        local rev = string.reverse(s):gsub("(%d%d%d)", "%1,"):gsub(",$", "")
        return string.reverse(rev) .. " KB"
    end
    return string.format("%.1f KB", kb)
end

function ns.Usage:FormatDelta(rate)
    if rate == nil then
        return "0.0 KB/s"
    end
    if math.abs(rate) < 0.05 then
        return "0.0 KB/s"
    end
    if rate > 0 then
        return string.format("+%.1f KB/s", rate)
    end
    return string.format("%.1f KB/s", rate)
end

function ns.Usage:ReadCPU(row, index, profiler, metrics, scriptOn, prevCPU, prevT, now)
    row.avg = 0
    row.peak = 0
    row.cpuTotal = nil
    row.session = nil
    if profiler and metrics then
        local recent = self:Metric(row.name, metrics.RecentAverageTime)
        local session = self:Metric(row.name, metrics.SessionAverageTime)
        local peak = self:Metric(row.name, metrics.PeakTime)
        local pct = self:AddonPercent(row.name, metrics.RecentAverageTime)
        row.avg = recent or 0
        row.peak = peak or 0
        row.session = session
        row.avgText = self:FormatCPU(recent, pct)
        row.peakText = self:FormatMS(peak)
        return
    end
    if scriptOn and type(GetAddOnCPUUsage) == "function" then
        local used = self:Num(GetAddOnCPUUsage(index)) or 0
        local rate
        if prevCPU and prevT and now and now > prevT and prevCPU[row.name] then
            rate = (used - prevCPU[row.name]) / (now - prevT)
            if not rate or rate < 0 then
                rate = 0
            end
        end
        if prevCPU then
            prevCPU[row.name] = used
        end
        local peak = self.peakRate and self.peakRate[row.name]
        if rate and (not peak or rate > peak) then
            peak = rate
            self.peakRate[row.name] = peak
        end
        row.cpuTotal = used
        row.avg = used
        row.peak = peak or 0
        if rate and rate > 0.005 then
            row.avgText = string.format("%.1f ms (%.2f/s)", used, rate)
        else
            row.avgText = string.format("%.1f ms", used)
        end
        if peak then
            row.peakText = string.format("%.2f ms/s", peak)
        else
            row.peakText = "—"
        end
        return
    end
    row.avgText = "Off"
    row.peakText = "—"
end

function ns.Usage:ReadTotals(profiler, metrics, scriptOn)
    if profiler and metrics then
        local overall = self:Overall(metrics.RecentAverageTime)
        local app = self:Application(metrics.RecentAverageTime)
        local pct
        if overall and app and app > 0 then
            pct = (overall / app) * 100
        end
        if overall and pct then
            self.cpuText = string.format("%s / %.2f ms", self:FormatPct(pct), overall)
        elseif overall then
            self.cpuText = string.format("%.2f ms", overall)
        else
            self.cpuText = "—"
        end
        self.cpuLabel = "Live profiler"
        return
    end
    if scriptOn then
        local sum = 0
        local any = false
        local count = self.count or 0
        local slots = self.slots
        for i = 1, count do
            local row = slots and slots[i]
            if row then
                if row.avgText and row.avgText ~= "—" then
                    any = true
                end
                sum = sum + (row.avg or 0)
            end
        end
        if any then
            self.cpuText = string.format("%.2f ms/s", sum)
        else
            self.cpuText = "—"
        end
        self.cpuLabel = "scriptProfile"
        return
    end
    self.cpuText = "—"
    self.cpuLabel = "Profiling is off"
end

function ns.Usage:Collect()
    local addons = C_AddOns
    if not addons or type(addons.GetNumAddOns) ~= "function" or type(addons.GetAddOnInfo) ~= "function" or type(addons.IsAddOnLoaded) ~= "function" then
        self.count = 0
        self.totalKB = 0
        self.cpuText = "—"
        self.cpuLabel = "Addon API missing"
        return
    end
    if type(UpdateAddOnMemoryUsage) == "function" then
        UpdateAddOnMemoryUsage()
    end
    local metrics = self:MetricEnum()
    local profiler = self:ProfilerOn() and metrics and true or false
    local scriptOn = (not profiler) and self:ScriptProfileOn()
    if scriptOn and type(UpdateAddOnCPUUsage) == "function" then
        UpdateAddOnCPUUsage()
    end
    local now = 0
    if GetTime then
        now = GetTime()
    end
    local prevT = self.prevTime
    local prevKB = self.prevKB
    if not prevKB then
        prevKB = {}
        self.prevKB = prevKB
    end
    local prevCPU = self.prevCPU
    if scriptOn then
        if not prevCPU then
            prevCPU = {}
            self.prevCPU = prevCPU
        end
        if not self.peakRate then
            self.peakRate = {}
        end
    end
    local dt = (prevT and now and now > prevT) and (now - prevT) or nil
    local total = 0
    local xiusTotalKB = 0
    local xiusDelta = 0
    local count = 0
    local n = addons.GetNumAddOns() or 0
    for i = 1, n do
        local okLoaded, isLoaded = pcall(addons.IsAddOnLoaded, i)
        if okLoaded and isLoaded then
            local okRead, name, title, kb = pcall(self.ReadAddon, self, i)
            if okRead and type(name) == "string" then
                count = count + 1
                local row = self:Slot(count)
                row.name = name
                row.sortName = string.lower(name)
                row.isXius = string.sub(row.sortName, 1, 4) == "xius"
                row.title = title or ""
                row.kb = kb or 0
                row.memory = row.kb
                local lastKB = prevKB[name]
                if dt and lastKB ~= nil then
                    row.delta = (row.kb - lastKB) / dt
                else
                    row.delta = 0
                end
                prevKB[name] = row.kb
                row.deltaText = self:FormatDelta(row.delta)
                total = total + row.kb
                if row.isXius then
                    xiusTotalKB = xiusTotalKB + row.kb
                    xiusDelta = xiusDelta + (row.delta or 0)
                end
                self:ReadCPU(row, i, profiler, metrics, scriptOn, prevCPU, prevT, now)
            end
        end
    end
    self.count = count
    self.totalKB = total
    self.xiusTotalKB = xiusTotalKB
    self.xiusDelta = xiusDelta
    self.prevTime = now
    local slots = self.slots
    for i = 1, count do
        local row = slots[i]
        if total > 0 then
            row.ram = (row.kb / total) * 100
        else
            row.ram = 0
        end
        row.memoryText = self:FormatKB(row.kb or 0)
        row.ramText = string.format("%.1f%%", row.ram or 0)
    end
    self:ReadTotals(profiler, metrics, scriptOn)
end

function ns.Usage:Sample()
    local ok, err = pcall(self.Collect, self)
    if not ok then
        self.cpuText = "—"
        self.cpuLabel = "Refresh failed"
        self.sampleError = tostring(err)
    else
        self.sampleError = nil
    end
    self:Paint(false)
end

function ns.Usage:Passes(row)
    if self.xiusOnly then
        local name = row.sortName or string.lower(row.name or "")
        if string.sub(name, 1, 4) ~= "xius" then
            return false
        end
    end
    local query = self.search
    if query and query ~= "" then
        local hay = string.lower((row.name or "") .. " " .. (row.title or ""))
        if not string.find(hay, query, 1, true) then
            return false
        end
    end
    return true
end

function ns.Usage:SortList(list)
    local key = self.sortKey
    local desc = self.sortDesc
    table.sort(list, function(a, b)
        local av, bv
        if key == "name" then
            av = a.sortName or a.name or ""
            bv = b.sortName or b.name or ""
        else
            av = a[key] or 0
            bv = b[key] or 0
        end
        if av == bv then
            local an = a.sortName or a.name or ""
            local bn = b.sortName or b.name or ""
            if an == bn then
                return false
            end
            return an < bn
        end
        if desc then
            return av > bv
        end
        return av < bv
    end)
end

function ns.Usage:View()
    local view = self.view
    if not view then
        view = {}
        self.view = view
    end
    local n = 0
    local count = self.count or 0
    local slots = self.slots
    for i = 1, count do
        local row = slots and slots[i]
        if row and self:Passes(row) then
            n = n + 1
            view[n] = row
        end
    end
    for i = n + 1, #view do
        view[i] = nil
    end
    self:SortList(view)
    return view
end

function ns.Usage:PageVisible()
    local host = self.host
    if not host or not host.IsVisible then
        return false
    end
    return host:IsVisible() and true or false
end

local function OnUsageSampleTimer()
    ns.Usage.timerPending = false
    if ns.Usage.paused or not ns.Usage.live or not ns.Usage:PageVisible() then
        return
    end
    ns.Usage:Sample()
    ns.Usage:Schedule()
end

function ns.Usage:Schedule()
    if self.timerPending or self.paused or not self.live or not self:PageVisible() then
        return
    end
    if not C_Timer or not C_Timer.After then
        return
    end
    self.timerPending = true
    C_Timer.After(self.INTERVAL or 1.5, OnUsageSampleTimer)
end

function ns.Usage:Start()
    if self.paused or not self:PageVisible() then
        return
    end
    self.live = true
    self:Sample()
    self:Schedule()
    self:SyncPauseButton()
end

function ns.Usage:Stop()
    self.live = false
    self.timerPending = false
    self.prevTime = nil
    self:SyncPauseButton()
end

function ns.Usage:ToggleLive()
    self.paused = not self.paused
    if self.paused then
        self:Stop()
        self:PaintSummary()
    elseif self:PageVisible() then
        self:Start()
    else
        self:SyncPauseButton()
    end
end

function ns.Usage:RefreshNow()
    self:Sample()
end

function ns.Usage:RunGC()
    local beforeKB = self.totalKB or 0
    if collectgarbage then
        pcall(collectgarbage, "collect")
    end
    self.prevTime = nil
    self:Sample()
    local afterKB = self.totalKB or 0
    local freed = beforeKB - afterKB
    if freed > 0 then
        self.gcNote = string.format("GC freed %s", self:FormatKB(freed))
    else
        self.gcNote = "GC complete"
    end
    self:PaintSummary()
end

function ns.Usage:ToggleSortMode()
    if self.sortKey == "name" then
        self.sortKey = "memory"
        self.sortDesc = true
    else
        self.sortKey = "name"
        self.sortDesc = false
    end
    self:SyncSortButton()
    self:Paint(true)
end

function ns.Usage:SyncSortButton()
    local button = self.sortButton
    if not button then
        return
    end
    if self.sortKey == "name" then
        button:SetText("Sort: Name")
    else
        button:SetText("Sort: Memory")
    end
end

function ns.Usage:Solid(tex, r, g, b, a)
    if not tex then
        return
    end
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a or 1)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a or 1)
    end
end

function ns.Usage:Bind(frame, script, fn)
    if not frame or type(fn) ~= "function" or not frame.SetScript then
        return false
    end
    if frame.HookScript and frame.GetScript and frame:GetScript(script) then
        local hooked = pcall(frame.HookScript, frame, script, fn)
        if hooked then
            return true
        end
    end
    return pcall(frame.SetScript, frame, script, fn) and true or false
end

function ns.Usage:Tip(owner, text)
    if not owner then
        return
    end
    self:Bind(owner, "OnEnter", function(frame)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(frame, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    self:Bind(owner, "OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

function ns.Usage:Button(parent, text, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    return button
end

function ns.Usage:SearchBox(parent)
    local box
    local ok = pcall(function()
        box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
    end)
    if not ok or not box then
        box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    end
    box:SetSize(168, 22)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    if box.SetFontObject and GameFontHighlightSmall then
        box:SetFontObject(GameFontHighlightSmall)
    end
    if box.Instructions then
        box.Instructions:SetText("Search")
        box.Instructions:Show()
    end
    local function onEscape(frame)
        frame:SetText("")
        frame:ClearFocus()
    end
    local function onEnter(frame)
        frame:ClearFocus()
    end
    local function onChanged(frame)
        local raw = frame.GetText and frame:GetText()
        local text = string.lower((XiusCore and XiusCore.SafeString and XiusCore:SafeString(raw, "")) or (type(raw) == "string" and raw or ""))
        if text == ns.Usage.search then
            return
        end
        ns.Usage.search = text
        ns.Usage:Paint(true)
    end
    self:Bind(box, "OnEscapePressed", onEscape)
    self:Bind(box, "OnEnterPressed", onEnter)
    self:Bind(box, "OnTextChanged", onChanged)
    return box
end

function ns.Usage:Check(parent, label, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    local text = check.Text
    if not text and check.GetNumRegions then
        local regions = check:GetNumRegions() or 0
        for i = 1, regions do
            local region = select(i, check:GetRegions())
            if region and region.GetObjectType and region:GetObjectType() == "FontString" then
                text = region
                break
            end
        end
    end
    if not text then
        text = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", check, "RIGHT", 2, 0)
    end
    text:SetText(label)
    text:SetTextColor(0.92, 0.92, 0.94)
    check.label = text
    local width = 0
    if text.GetStringWidth then
        width = XiusCore:SafeDimension(text:GetStringWidth(), 0) or 0
    end
    if width < 8 then
        width = string.len(label or "") * 6
    end
    if check.SetHitRectInsets then
        check:SetHitRectInsets(0, -(width + 8), 0, 0)
    end
    check:SetScript("OnClick", function(frame)
        onClick(frame:GetChecked() and true or false)
    end)
    return check
end

function ns.Usage:SyncPauseButton()
    local button = self.pauseButton
    if not button then
        return
    end
    if self.paused then
        button:SetText("Live")
    else
        button:SetText("Pause")
    end
end

function ns.Usage:PaintSummary()
    local fs = self.summaryText
    if not fs then
        return
    end
    local xiusKB = self.xiusTotalKB or 0
    local xiusDelta = self:FormatDelta(self.xiusDelta or 0)
    local totalKB = self.totalKB or 0
    local cpu = self.cpuText or "—"
    local text = string.format("|cffFFD100Xius Suite|r %s (%s)    Total %s    CPU %s", self:FormatKB(xiusKB), xiusDelta, self:FormatKB(totalKB), cpu)
    if self.paused then
        text = text .. "    Paused"
    elseif self.gcNote then
        text = text .. "    |cff66e07a" .. self.gcNote .. "|r"
    elseif self.cpuLabel and self.cpuLabel ~= "" then
        text = text .. "    " .. self.cpuLabel
    end
    if self.sampleError then
        text = text .. "    " .. self.sampleError
    end
    fs:SetText(text)
    self:SyncPauseButton()
    self:SyncSortButton()
end

function ns.Usage:HeaderText(col)
    local text = col.text
    if self.sortKey == col.key then
        if self.sortDesc then
            text = text .. " v"
        else
            text = text .. " ^"
        end
    end
    return text
end

function ns.Usage:PaintHeaders()
    local buttons = self.headerButtons
    local cols = self.columns
    if not buttons or not cols then
        return
    end
    for i = 1, #cols do
        local button = buttons[i]
        local col = cols[i]
        if button and button.label then
            button.label:SetText(self:HeaderText(col))
            button.label:SetJustifyH(col.align or "LEFT")
            if self.sortKey == col.key then
                button.label:SetTextColor(self.goldR, self.goldG, self.goldB)
            else
                button.label:SetTextColor(0.78, 0.75, 0.68)
            end
        end
    end
end

function ns.Usage:PlaceHeaders()
    local header = self.header
    local buttons = self.headerButtons
    local cols = self.columns
    if not header or not buttons or not cols then
        return
    end
    local width = XiusUI:SafeWidth(header, 480)
    if not width or width < 40 then
        width = 480
    end
    local x = 4
    local usable = width - 8
    local headerH = XiusUI:SafeHeight(header, 20) or 20
    for i = 1, #cols do
        local col = cols[i]
        local button = buttons[i]
        local colW = usable * col.width
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", header, "TOPLEFT", x, 0)
        button:SetSize(colW, headerH)
        if button.label then
            button.label:SetWidth(colW - 4)
        end
        x = x + colW
    end
    self:PaintHeaders()
end

function ns.Usage:PlaceColumns(owner, fonts)
    local cols = self.columns
    if not owner or not fonts or not cols then
        return
    end
    local width = XiusUI:SafeWidth(owner, 480)
    if not width or width < 40 then
        width = 480
    end
    local x = 4
    local usable = width - 8
    for i = 1, #cols do
        local col = cols[i]
        local fs = fonts[i]
        local colW = usable * col.width
        if fs then
            fs:ClearAllPoints()
            fs:SetWidth(colW - 6)
            if col.align == "RIGHT" then
                fs:SetPoint("RIGHT", owner, "LEFT", x + colW - 4, 0)
                fs:SetJustifyH("RIGHT")
            else
                fs:SetPoint("LEFT", owner, "LEFT", x + 2, 0)
                fs:SetJustifyH("LEFT")
            end
        end
        x = x + colW
    end
end

function ns.Usage:SyncContentWidth()
    local scroll = self.rowScroll
    local content = self.rowContent
    if not scroll or not content then
        return
    end
    local width = XiusUI:SafeWidth(scroll, 480)
    if not width or width < 40 then
        width = 480
    end
    content:SetWidth(width)
end

function ns.Usage:AcquireRow(index)
    local pool = self.pool
    if not pool then
        pool = {}
        self.pool = pool
    end
    local row = pool[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, self.rowContent)
    row:SetHeight(self.ROW_H or 18)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.fonts = {}
    local cols = self.columns
    for c = 1, #cols do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetWordWrap(false)
        fs:SetJustifyV("MIDDLE")
        row.fonts[c] = fs
    end
    row:SetScript("OnEnter", function(button)
        ns.Usage:HoverRow(button, true)
    end)
    row:SetScript("OnLeave", function(button)
        ns.Usage:HoverRow(button, false)
    end)
    pool[index] = row
    return row
end

function ns.Usage:HoverRow(button, over)
    if not button then
        return
    end
    if over then
        self:Solid(button.bg, 0.28, 0.22, 0.08, 0.95)
        self:ShowTip(button)
    else
        self:PaintRowStripe(button)
        if GameTooltip then
            GameTooltip:Hide()
        end
    end
end

function ns.Usage:PaintRowStripe(row)
    local index = row.index or 1
    if index % 2 == 0 then
        self:Solid(row.bg, 1, 1, 1, 0.045)
    else
        self:Solid(row.bg, 0, 0, 0, 0.28)
    end
end

function ns.Usage:ShowTip(button)
    local data = button and button.data
    if not data or not GameTooltip then
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText(data.name or "Addon", self.goldR, self.goldG, self.goldB)
    if data.title and data.title ~= "" and data.title ~= data.name then
        GameTooltip:AddLine(data.title, 1, 1, 1, true)
    end
    GameTooltip:AddLine(string.format("Memory: %s (%.2f MB)", self:FormatKB(data.kb or 0), (data.kb or 0) / 1024), 0.9, 0.9, 0.9)
    GameTooltip:AddLine("Delta: " .. (data.deltaText or "0.0 KB/s"), 0.9, 0.9, 0.9)
    GameTooltip:AddLine(string.format("Share of addon RAM: %.1f%%", data.ram or 0), 0.9, 0.9, 0.9)
    if data.session then
        GameTooltip:AddLine(string.format("Session average: %.2f ms", data.session), 0.9, 0.9, 0.9)
    end
    if data.avgText then
        GameTooltip:AddLine("CPU: " .. data.avgText, 0.9, 0.9, 0.9)
    end
    if data.peakText and data.peakText ~= "—" then
        GameTooltip:AddLine("Peak: " .. data.peakText, 0.9, 0.9, 0.9)
    end
    GameTooltip:Show()
end

function ns.Usage:PaintEmpty(count)
    local label = self.emptyLabel
    if not label then
        return
    end
    if count > 0 then
        label:Hide()
        return
    end
    if (self.count or 0) == 0 then
        label:SetText("No addons are loaded.")
    else
        label:SetText("No addons match.")
    end
    label:Show()
end

function ns.Usage:Paint(resetScroll)
    if not self.uiReady then
        return
    end
    local view = self:View()
    self:PaintSummary()
    self:PaintHeaders()
    self:SyncContentWidth()
    local content = self.rowContent
    local rowH = self.ROW_H or 18
    local count = #view
    for i = 1, count do
        local data = view[i]
        local row = self:AcquireRow(i)
        row.index = i
        row.data = data
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -((i - 1) * rowH))
        row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -((i - 1) * rowH))
        self:PaintRowStripe(row)
        local name = data.name or ""
        row.fonts[1]:SetText(name)
        if string.sub(data.sortName or string.lower(name), 1, 4) == "xius" then
            row.fonts[1]:SetTextColor(self.goldR, self.goldG, self.goldB)
        else
            row.fonts[1]:SetTextColor(0.93, 0.93, 0.95)
        end
        row.fonts[2]:SetText(data.memoryText or "0.0 KB")
        row.fonts[2]:SetTextColor(0.93, 0.93, 0.95)
        row.fonts[3]:SetText(data.deltaText or "0.0 KB/s")
        local d = data.delta or 0
        if d > 25 then
            row.fonts[3]:SetTextColor(0.95, 0.36, 0.36)
        elseif d > 2 then
            row.fonts[3]:SetTextColor(self.goldR, self.goldG, self.goldB)
        elseif d < -0.5 then
            row.fonts[3]:SetTextColor(0.42, 0.88, 0.52)
        else
            row.fonts[3]:SetTextColor(0.75, 0.77, 0.82)
        end
        row.fonts[4]:SetText(data.avgText or "Off")
        row.fonts[4]:SetTextColor(0.93, 0.93, 0.95)
        row.fonts[5]:SetText(data.ramText or "0.0%")
        row.fonts[5]:SetTextColor(0.82, 0.84, 0.88)
        self:PlaceColumns(row, row.fonts)
        row:Show()
    end
    local pool = self.pool
    if pool then
        for i = count + 1, #pool do
            pool[i]:Hide()
            pool[i].data = nil
        end
    end
    self.shownRows = count
    if content then
        content:SetHeight(math.max(rowH, count * rowH))
    end
    self:PaintEmpty(count)
    if resetScroll and self.rowScroll and self.rowScroll.SetVerticalScroll then
        self.rowScroll:SetVerticalScroll(0)
    end
end

function ns.Usage:ToggleSort(key)
    if self.sortKey == key then
        self.sortDesc = not self.sortDesc
    else
        self.sortKey = key
        self.sortDesc = key ~= "name"
    end
    self:SyncSortButton()
    self:Paint(true)
end

function ns.Usage:Fit()
    if self.fitting then
        return
    end
    self.fitting = true
    local lib = self:Lib()
    local scroll = lib and lib.scroll
    local host = self.host
    if host and scroll then
        local height = XiusUI:SafeHeight(scroll, 0) or 0
        if height < 80 then
            height = 400
            if not self.fitWait and C_Timer and C_Timer.After then
                self.fitWait = true
                C_Timer.After(0, function()
                    ns.Usage.fitWait = false
                    if not ns.Usage:PageVisible() then
                        return
                    end
                    local owner = ns.Usage:Lib()
                    local outer = owner and owner.scroll
                    local ready = XiusUI:SafeHeight(outer, 0) or 0
                    if ready >= 80 then
                        ns.Usage:Fit()
                    end
                end)
            end
        end
        host:SetHeight(height)
        if lib.child and lib.child.SetHeight then
            lib.child:SetHeight(height)
        end
        if scroll.SetVerticalScroll then
            scroll:SetVerticalScroll(0)
        end
    end
    self.fitting = false
    self:PlaceHeaders()
    self:SyncContentWidth()
    if self.uiReady and self.pool then
        local shown = self.shownRows or 0
        for i = 1, shown do
            local row = self.pool[i]
            if row and row:IsShown() then
                self:PlaceColumns(row, row.fonts)
            end
        end
    end
end

function ns.Usage:Build(host)
    if self.built and self.host == host then
        self:Start()
        return
    end
    self.host = host
    self.built = true
    host:SetScript("OnShow", function()
        ns.Usage:Start()
    end)
    host:SetScript("OnHide", function()
        ns.Usage:Stop()
    end)

    local bar = CreateFrame("Frame", nil, host)
    bar:SetPoint("TOPLEFT", host, "TOPLEFT", 8, -2)
    bar:SetPoint("TOPRIGHT", host, "TOPRIGHT", -8, -2)
    bar:SetHeight(76)
    self.bar = bar

    local summary = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    summary:SetPoint("TOPLEFT", bar, "TOPLEFT", 2, -2)
    summary:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -2, -2)
    summary:SetJustifyH("LEFT")
    summary:SetWordWrap(false)
    summary:SetTextColor(0.95, 0.93, 0.88)
    self.summaryText = summary

    local search = self:SearchBox(bar)
    search:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -24)
    self.searchBox = search

    local xius = self:Check(bar, "Xius Suite Only", function(on)
        ns.Usage.xiusOnly = on and true or false
        ns.Usage:Paint(true)
    end)
    xius:SetPoint("LEFT", search, "RIGHT", 10, 0)
    xius:SetChecked(self.xiusOnly)
    self.xiusCheck = xius
    self:Tip(xius, "Show only addons whose folder name starts with Xius.")

    local pause = self:Button(bar, "Pause", 62)
    pause:SetPoint("LEFT", xius.label, "RIGHT", 10, 0)
    pause:SetScript("OnClick", function()
        ns.Usage:ToggleLive()
    end)
    self.pauseButton = pause
    self:Tip(pause, "Pause or resume the 1.5 second live refresh.")

    local sortBtn = self:Button(bar, "Sort: Memory", 96)
    sortBtn:SetPoint("LEFT", pause, "RIGHT", 5, 0)
    sortBtn:SetScript("OnClick", function()
        ns.Usage:ToggleSortMode()
    end)
    self.sortButton = sortBtn
    self:Tip(sortBtn, "Toggle sorting between Memory (KB, highest first) and AddOn Name (A-Z).")

    local gc = self:Button(bar, "Collect Garbage", 108)
    gc:SetPoint("LEFT", sortBtn, "RIGHT", 5, 0)
    gc:SetScript("OnClick", function()
        ns.Usage:RunGC()
    end)
    self:Tip(gc, "Run Lua garbage collection and immediately refresh memory & delta readings.")

    local menu = self:Check(bar, "Game Menu tooltip: Top 15", function(on)
        ns.Usage:SetMenuTop15(on)
    end)
    menu:SetPoint("TOPLEFT", bar, "TOPLEFT", -2, -50)
    menu:SetChecked(self:MenuTop15())
    self.menuCheck = menu
    self:Tip(menu, "The Game Menu button tooltip lists 15 addons instead of 3. This does not start the usage poll.")

    local refresh = self:Button(bar, "Refresh", 72)
    refresh:SetPoint("LEFT", menu.label, "RIGHT", 14, 0)
    refresh:SetScript("OnClick", function()
        ns.Usage:RefreshNow()
    end)
    self:Tip(refresh, "Read memory, delta KB/s, and CPU right now.")

    -- Plain frame + texture chrome only. Opposing anchors + BackdropTemplate
    -- inherit parent size and can trip Backdrop.lua:226 under secret widths.
    local chrome = CreateFrame("Frame", nil, host)
    chrome:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -82)
    chrome:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -4, 0)
    self.chrome = chrome
    self:StyleChrome(chrome)

    local header = CreateFrame("Frame", nil, chrome)
    header:SetPoint("TOPLEFT", chrome, "TOPLEFT", 8, -6)
    header:SetPoint("TOPRIGHT", chrome, "TOPRIGHT", -26, -6)
    header:SetHeight(20)
    self.header = header
    local headerBg = header:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    self:Solid(headerBg, 0.16, 0.13, 0.08, 0.95)
    self.headerButtons = {}
    local cols = self.columns
    for i = 1, #cols do
        local col = cols[i]
        local button = CreateFrame("Button", nil, header)
        local fs = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", button, "TOPLEFT", 2, 0)
        fs:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 0)
        fs:SetJustifyV("MIDDLE")
        fs:SetWordWrap(false)
        button.label = fs
        button.colKey = col.key
        button:SetScript("OnClick", function(frame)
            ns.Usage:ToggleSort(frame.colKey)
        end)
        button:SetScript("OnEnter", function(frame)
            if frame.label then
                frame.label:SetTextColor(ns.Usage.goldR, ns.Usage.goldG, ns.Usage.goldB)
            end
        end)
        button:SetScript("OnLeave", function()
            ns.Usage:PaintHeaders()
        end)
        self.headerButtons[i] = button
    end
    header:SetScript("OnSizeChanged", function()
        ns.Usage:PlaceHeaders()
    end)

    local rowScroll = CreateFrame("ScrollFrame", nil, chrome, "UIPanelScrollFrameTemplate")
    rowScroll:SetPoint("TOPLEFT", chrome, "TOPLEFT", 8, -28)
    rowScroll:SetPoint("BOTTOMRIGHT", chrome, "BOTTOMRIGHT", -26, 8)
    if rowScroll.EnableMouseWheel then
        rowScroll:EnableMouseWheel(true)
    end
    local content = CreateFrame("Frame", nil, rowScroll)
    content:SetSize(480, 18)
    rowScroll:SetScrollChild(content)
    self.rowScroll = rowScroll
    self.rowContent = content
    local function onRowScrollSize()
        ns.Usage:SyncContentWidth()
        if ns.Usage.pool and ns.Usage.shownRows then
            for i = 1, ns.Usage.shownRows do
                local row = ns.Usage.pool[i]
                if row and row:IsShown() then
                    ns.Usage:PlaceColumns(row, row.fonts)
                end
            end
        end
    end
    self:Bind(rowScroll, "OnSizeChanged", onRowScrollSize)

    local empty = chrome:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOP", rowScroll, "TOP", 0, -28)
    empty:SetText("Open this page to measure addons.")
    self.emptyLabel = empty

    self.uiReady = true
    self:PlaceHeaders()
    self:PaintSummary()
    self:SyncPauseButton()
    self:WatchScroll()
    self:Start()
end

function ns.Usage:StyleChrome(frame)
    if not frame then
        return
    end
    -- Texture fill + edges only (never SetBackdrop on opposing-anchored panels).
    if XiusUI and XiusUI.Media and XiusUI.Media.Paint then
        XiusUI.Media:Paint(frame)
        return
    end
    if not frame._xiusUsageBg then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        frame._xiusUsageBg = bg
    end
    frame._xiusUsageBg:SetVertexColor(0.06, 0.06, 0.08, 0.94)
end

function ns.Usage:WatchScroll()
    if self.scrollWatch then
        return
    end
    local lib = self:Lib()
    local scroll = lib and lib.scroll
    if not scroll then
        return
    end
    local bound = self:Bind(scroll, "OnSizeChanged", function()
        if ns.Usage.host and ns.Usage.host:IsVisible() then
            ns.Usage:Fit()
        end
    end)
    if bound then
        self.scrollWatch = true
    end
end

function ns.Usage:InstallMenuHook()
    if self.menuHooked then
        return true
    end
    if type(hooksecurefunc) ~= "function" then
        return false
    end
    if type(MainMenuBarPerformanceBarFrame_OnEnter) ~= "function" then
        return false
    end
    self.menuHooked = true
    hooksecurefunc("MainMenuBarPerformanceBarFrame_OnEnter", function()
        ns.Usage:ExtendMenuTooltip()
    end)
    return true
end

function ns.Usage:WatchMenuHook()
    if self.menuHooked or self.watchFrame then
        return
    end
    local frame = CreateFrame("Frame")
    self.watchFrame = frame
    frame:RegisterEvent("ADDON_LOADED")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:SetScript("OnEvent", function(watcher)
        if not ns.Usage:MenuTop15() then
            return
        end
        if ns.Usage:InstallMenuHook() then
            watcher:UnregisterAllEvents()
            watcher:SetScript("OnEvent", nil)
            ns.Usage.watchFrame = nil
        end
    end)
end

function ns.Usage:EnsureMenuHook()
    if self:InstallMenuHook() then
        return true
    end
    self:WatchMenuHook()
    return false
end

function ns.Usage:SetMenuTop15(on)
    local db = self:DB(true)
    if db then
        db.menuTop15 = on and true or false
    end
    if on then
        local hooked = self:EnsureMenuHook()
        if not hooked and XiusUI and XiusUI.Print then
            XiusUI:Print("Game Menu top 15 will turn on when the menu button is available.")
        end
    end
end

function ns.Usage:MenuMemorySlots()
    local slots = self.menuMem
    if slots then
        return slots
    end
    slots = {}
    for i = 1, self.MENU_TOP or 15 do
        slots[i] = { value = 0, name = "" }
    end
    self.menuMem = slots
    return slots
end

function ns.Usage:AppendMenuCPU()
    local profiler = C_AddOnProfiler
    local metric = Enum and Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric.RecentAverageTime
    if type(profiler) ~= "table" or not metric or type(profiler.GetTopKAddOnsForMetric) ~= "function" then
        return false
    end
    if not self:ProfilerOn() then
        return false
    end
    local ok, top = pcall(profiler.GetTopKAddOnsForMetric, metric, self.MENU_TOP or 15)
    if not ok or type(top) ~= "table" then
        return false
    end
    local startAt = (self.BLIZZARD_TOP or 3) + 1
    if #top < startAt then
        return false
    end
    local formatString = ADDON_PERFORMANCE_MENU_TOOLTIP or "%s %s"
    local wrote = false
    for i = startAt, #top do
        local result = top[i]
        local name = result and (result.addOnName or result.name)
        if type(name) == "string" and name ~= "" then
            if not wrote then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("CPU 4-15", self.goldR, self.goldG, self.goldB)
                wrote = true
            end
            local text
            if AddonList and type(AddonList.GetAddonMetricPercent) == "function" then
                local okText, line = pcall(AddonList.GetAddonMetricPercent, AddonList, name, formatString, metric)
                if okText and type(line) == "string" and line ~= "" then
                    text = line
                end
            end
            if not text then
                local pct = self:AddonPercent(name, metric)
                local ms = self:Metric(name, metric)
                if pct and ms then
                    text = string.format("%s  %s  (%.2f ms)", name, self:FormatPct(pct), ms)
                else
                    text = name
                end
            end
            GameTooltip:AddLine(text, 1, 1, 1)
        end
    end
    return wrote
end

function ns.Usage:AppendMenuMemory()
    -- Blizzard already called UpdateAddOnMemoryUsage in this same tooltip.
    -- This list only reads those values. It never starts the usage poll.
    if type(GetAddOnMemoryUsage) ~= "function" or type(C_AddOns) ~= "table" or type(C_AddOns.GetNumAddOns) ~= "function" then
        return false
    end
    local limit = self.MENU_TOP or 15
    local slots = self:MenuMemorySlots()
    for i = 1, limit do
        slots[i].value = 0
        slots[i].name = ""
    end
    local count = C_AddOns.GetNumAddOns() or 0
    for i = 1, count do
        local okMem, mem = pcall(GetAddOnMemoryUsage, i)
        mem = okMem and self:Num(mem) or 0
        if mem and mem > 0 then
            for j = 1, limit do
                if mem > slots[j].value then
                    for k = limit, j + 1, -1 do
                        slots[k].value = slots[k - 1].value
                        slots[k].name = slots[k - 1].name
                    end
                    slots[j].value = mem
                    local okName, name = pcall(C_AddOns.GetAddOnInfo, i)
                    if okName and type(name) == "string" then
                        slots[j].name = name
                    else
                        slots[j].name = "Addon " .. tostring(i)
                    end
                    break
                end
            end
        end
    end
    local startAt = (self.BLIZZARD_TOP or 3) + 1
    if slots[startAt].value <= 0 then
        return false
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Memory 4-15", self.goldR, self.goldG, self.goldB)
    for i = startAt, limit do
        if slots[i].value <= 0 then
            break
        end
        local size = slots[i].value
        local line
        if size > 1024 and ADDON_MEM_MB_ABBR then
            line = string.format(ADDON_MEM_MB_ABBR, size / 1024, slots[i].name)
        elseif ADDON_MEM_KB_ABBR then
            line = string.format(ADDON_MEM_KB_ABBR, size, slots[i].name)
        elseif size > 1024 then
            line = string.format("%.2f MB  %s", size / 1024, slots[i].name)
        else
            line = string.format("%.0f KB  %s", size, slots[i].name)
        end
        GameTooltip:AddLine(line, 1, 1, 1)
    end
    return true
end

function ns.Usage:ExtendMenuTooltip()
    if not self:MenuTop15() then
        return
    end
    if not GameTooltip or not GameTooltip.IsShown or not GameTooltip:IsShown() then
        return
    end
    -- Never append to (and re-show) a Blizzard tip whose size is secret.
    if XiusCore and XiusCore.TooltipHasSecrets and XiusCore:TooltipHasSecrets(GameTooltip) then
        return
    end
    self:AppendMenuCPU()
    self:AppendMenuMemory()
    GameTooltip:Show()
end

function ns.Usage:Open()
    local lib = self:Lib()
    if lib and lib.Open then
        lib:Open("Usage")
        return
    end
    if XiusUI and XiusUI.OpenOptions then
        XiusUI:OpenOptions("Usage")
    end
end

function ns.Usage:RegisterPage()
    if self.registered then
        return
    end
    local lib = self:Lib()
    if not lib or type(lib.RegisterModule) ~= "function" then
        return
    end
    self.registered = true
    if not self.fitHooked and type(hooksecurefunc) == "function" and type(lib.ApplySearch) == "function" then
        self.fitHooked = true
        hooksecurefunc(lib, "ApplySearch", function(owner)
            if owner and owner.page == "Usage" then
                ns.Usage:Fit()
            end
        end)
    end
    self:WatchScroll()
    lib:RegisterModule({
        id = "Usage",
        title = "Addon Usage",
        menuTitle = "Addon Usage",
        group = "Core",
        order = 2,
        builtin = true,
        slashCommands = { "/xusage" },
        buildContent = function(host)
            ns.Usage:Build(host)
        end,
    })
end

function ns.Usage:Boot()
    self:RegisterPage()
    if self:MenuTop15() then
        self:EnsureMenuHook()
    end
end

ns.Usage.bootOk, ns.Usage.bootErr = pcall(ns.Usage.Boot, ns.Usage)
if not ns.Usage.bootOk and XiusUI and XiusUI.Print then
    XiusUI:Print("Addon Usage failed to start: " .. tostring(ns.Usage.bootErr), true)
end
