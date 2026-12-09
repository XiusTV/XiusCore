local addonName, ns = ...

--[[
    Battleground inactivity tracker.
    Watches for the last 30 seconds of the 5-minute AFK kick and shows a
    centered countdown. The world-click hook only stores a timestamp so it
    does not call protected functions on the click path.
]]

local P = {}
ns.PvPAFK = P
P.ADDON = addonName
P.VERSION = "1.0.0"
P.TITLE = "PvP AFK Warning"
P.KICK = 300
P.WARN = 270
P.SOUND = 8959
P.LABEL = "PVP AFK WARNING: Kicked in %.1fs — Move or Act!"
P.colors = {
    bg = { 17 / 255, 19 / 255, 24 / 255, 0.98 },
    gold = { 229 / 255, 169 / 255, 60 / 255, 1 },
    crimson = { 196 / 255, 42 / 255, 58 / 255, 1 },
    text = { 1, 0.96, 0.90, 1 },
}
P.acc = 0
P.lastActivity = 0
P.fast = false
P.live = false
P.inBG = false
P.ready = false
P.testing = false
P.testEnds = 0
P.bannerShown = false
P.soundPlayed = false
P.pendingDismiss = false
P.clickHooked = false
P.filterUnit = false

local type = type
local pcall = pcall
local select = select
local format = string.format
local find = string.find
local lower = string.lower
local GetTime = GetTime
local CreateFrame = CreateFrame
local PlaySound = PlaySound
local IsInInstance = IsInInstance
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local InCombatLockdown = InCombatLockdown

function P.Normalize(db)
    if type(db) ~= "table" then
        return db
    end
    if db.pvpAfkWarning == nil then
        db.pvpAfkWarning = true
    end
    if db.pvpAfkSound == nil then
        db.pvpAfkSound = false
    end
    return db
end

function P.DB()
    local modules = XiusUI and XiusUI.modules
    local qol = modules and modules.QoL
    if qol and qol.GetDB then
        local ok, db = pcall(qol.GetDB, qol)
        if ok and type(db) == "table" then
            return P.Normalize(db)
        end
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    return P.Normalize(XiusCoreDB.qol)
end

function P.FeatureOn()
    local value = P.DB().pvpAfkWarning
    if value == nil then
        return true
    end
    return value and true or false
end

function P.FlagTrue(value)
    return value == true
end

function P.InstanceKind()
    return select(2, IsInInstance())
end

function P.InBattleground()
    local pvp = _G.C_PvP
    if type(pvp) == "table" and type(pvp.IsBattleground) == "function" then
        local ok, value = pcall(pvp.IsBattleground)
        if ok then
            local okTrue, isTrue = pcall(P.FlagTrue, value)
            if okTrue and isTrue then
                return true
            end
        end
    end
    if type(IsInInstance) == "function" then
        local ok, kind = pcall(P.InstanceKind)
        if ok and kind == "pvp" then
            return true
        end
    end
    return false
end

function P.IsDead()
    if type(UnitIsDeadOrGhost) ~= "function" then
        return false
    end
    local ok, dead = pcall(UnitIsDeadOrGhost, "player")
    if not ok then
        return false
    end
    local okTrue, isTrue = pcall(P.FlagTrue, dead)
    return okTrue and isTrue or false
end

function P.IsPlayerUnit(unit)
    if issecretvalue and issecretvalue(unit) then
        return false
    end
    return unit == "player"
end

function P.BlockedMessage(message)
    if XiusUI and XiusUI.Hidden and XiusUI:Hidden(message) then
        return true
    end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, message)
        if not ok or secret then
            return true
        end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, message)
        if not ok or not can then
            return true
        end
    end
    local ok, kind = pcall(type, message)
    if not ok or kind ~= "string" then
        return true
    end
    return false
end

function P.MatchesWarning(message)
    if P.BlockedMessage(message) or message == "" then
        return false
    end
    local text = lower(message)
    local idle = find(text, "inactiv", 1, true)
        or find(text, "idle", 1, true)
        or find(text, "away", 1, true)
        or find(text, "afk", 1, true)
    if not idle then
        return false
    end
    local bg = find(text, "battleground", 1, true) or find(text, "battle ground", 1, true)
    local boot = find(text, "remov", 1, true) or find(text, "kick", 1, true)
    return bg or boot
end

function P.Paint(tex, color)
    local r, g, b, a = color[1], color[2], color[3], color[4] or 1
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a)
    end
end

function P.Edge(frame, which, color)
    local tex = frame:CreateTexture(nil, "BORDER")
    P.Paint(tex, color)
    if which == "top" then
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        tex:SetHeight(1)
    elseif which == "bottom" then
        tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        tex:SetHeight(1)
    elseif which == "left" then
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        tex:SetWidth(1)
    else
        tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        tex:SetWidth(1)
    end
end

function P.StyleText(fs)
    local media = XiusUI and XiusUI.Media
    local face = "Fonts\\FRIZQT__.TTF"
    if media and type(media.font) == "string" and media.font ~= "" then
        face = media.font
    end
    if media and media.Font then
        media:Font(fs, 16, P.colors.text, "OUTLINE")
    end
    local current = fs.GetFont and fs:GetFont()
    if type(current) == "string" and current ~= "" then
        face = current
    end
    pcall(fs.SetFont, fs, face, 16, "OUTLINE")
    local tint = P.colors.text
    pcall(fs.SetTextColor, fs, tint[1], tint[2], tint[3], tint[4] or 1)
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 1)
    pcall(fs.SetShadowOffset, fs, 1, -1)
    fs:SetJustifyH("CENTER")
    fs:SetJustifyV("MIDDLE")
    fs:SetWordWrap(false)
end

function P.EnsureBanner()
    if P.banner then
        return P.banner
    end
    local frame = CreateFrame("Frame", "XiusCorePvPAFKBanner", UIParent)
    frame:SetSize(560, 48)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(200)
    frame:EnableMouse(false)
    frame:Hide()
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    P.Paint(bg, P.colors.bg)
    P.Edge(frame, "top", P.colors.gold)
    P.Edge(frame, "bottom", P.colors.gold)
    P.Edge(frame, "left", P.colors.crimson)
    P.Edge(frame, "right", P.colors.crimson)
    local fs = frame:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("LEFT", frame, "LEFT", 18, 0)
    fs:SetPoint("RIGHT", frame, "RIGHT", -18, 0)
    P.StyleText(fs)
    frame.text = fs
    P.banner = frame
    return frame
end

function P.PlayAlert()
    if P.DB().pvpAfkSound ~= true or type(PlaySound) ~= "function" then
        return
    end
    if pcall(PlaySound, P.SOUND, "Master") then
        return
    end
    pcall(PlaySound, P.SOUND)
end

function P.HideBanner()
    P.bannerShown = false
    P.soundPlayed = false
    P.lastRemainTenths = nil
    if P.banner then
        P.banner:Hide()
    end
end

function P.Show(remain)
    local banner = P.EnsureBanner()
    if not P.bannerShown then
        P.bannerShown = true
        P.fast = true
        P.live = true
        P.lastRemainTenths = nil
        banner:Show()
        if not P.soundPlayed then
            P.soundPlayed = true
            P.PlayAlert()
        end
    end
    if type(remain) ~= "number" or remain < 0 then
        remain = 0
    end
    local tenths = math.floor(remain * 10 + 0.5)
    if banner.text and P.lastRemainTenths ~= tenths then
        P.lastRemainTenths = tenths
        banner.text:SetText(format(P.LABEL, tenths * 0.1))
    end
    P.SyncOnUpdate()
end

function P.SyncOnUpdate()
    if not P.events then
        return
    end
    if P.live or P.testing or P.pendingDismiss then
        if not P.onUpdateActive then
            P.onUpdateActive = true
            P.acc = 0
            P.events:SetScript("OnUpdate", P.OnUpdate)
        end
    else
        if P.onUpdateActive then
            P.onUpdateActive = false
            P.acc = 0
            P.events:SetScript("OnUpdate", nil)
        end
    end
end

function P.SyncEvents()
    if not P.events then
        return
    end
    local want = P.FeatureOn()
    if P.gameplayEventsActive == want then
        return
    end
    P.gameplayEventsActive = want
    if want then
        P.Register("PLAYER_STARTED_MOVING")
        P.Register("PLAYER_STOPPED_MOVING")
        P.Register("PLAYER_REGEN_DISABLED")
        P.Register("CHAT_MSG_SYSTEM")
        P.Register("PLAYER_DEAD")
        P.Register("PLAYER_ALIVE")
        P.Register("PLAYER_UNGHOST")
        if P.events.RegisterUnitEvent then
            local startOk = pcall(P.events.RegisterUnitEvent, P.events, "UNIT_SPELLCAST_START", "player")
            local successOk = pcall(P.events.RegisterUnitEvent, P.events, "UNIT_SPELLCAST_SUCCEEDED", "player")
            if not startOk or not successOk then
                P.filterUnit = true
                P.Register("UNIT_SPELLCAST_START")
                P.Register("UNIT_SPELLCAST_SUCCEEDED")
            else
                P.filterUnit = false
            end
        else
            P.filterUnit = true
            P.Register("UNIT_SPELLCAST_START")
            P.Register("UNIT_SPELLCAST_SUCCEEDED")
        end
    else
        P.Unregister("PLAYER_STARTED_MOVING")
        P.Unregister("PLAYER_STOPPED_MOVING")
        P.Unregister("PLAYER_REGEN_DISABLED")
        P.Unregister("CHAT_MSG_SYSTEM")
        P.Unregister("PLAYER_DEAD")
        P.Unregister("PLAYER_ALIVE")
        P.Unregister("PLAYER_UNGHOST")
        P.Unregister("UNIT_SPELLCAST_START")
        P.Unregister("UNIT_SPELLCAST_SUCCEEDED")
    end
end

function P.RefreshLive()
    P.SyncEvents()
    if P.testing then
        P.live = true
        P.fast = true
        P.SyncOnUpdate()
        return
    end
    if not P.FeatureOn() or P.IsDead() or not P.InBattleground() then
        P.inBG = false
        P.live = false
        P.fast = false
        P.SyncOnUpdate()
        return
    end
    P.inBG = true
    P.live = true
    P.fast = true
    P.SyncOnUpdate()
end

function P.DismissNow()
    P.testing = false
    P.testEnds = 0
    P.pendingDismiss = false
    P.HideBanner()
    P.RefreshLive()
end

function P.MarkActive()
    if not P.live and not P.testing then
        return
    end
    P.lastActivity = GetTime()
    P.DismissNow()
end

function P.OnWorldMouse()
    if not P.live then
        return
    end
    P.lastActivity = GetTime()
    if P.bannerShown or P.testing then
        P.pendingDismiss = true
    end
end

function P.InstallClickHook()
    if P.clickHooked then
        return
    end
    local world = _G.WorldFrame
    if not world or not world.HookScript then
        return
    end
    if pcall(world.HookScript, world, "OnMouseDown", P.OnWorldMouse) then
        P.clickHooked = true
    end
end

function P.OnSystem(event, message)
    if (issecretvalue and issecretvalue(message)) or (XiusUI and XiusUI.Hidden and XiusUI:Hidden(message)) then
        return false
    end
    if P.BlockedMessage(message) then
        return false
    end
    if P.testing or not P.FeatureOn() or P.IsDead() or not P.InBattleground() then
        return false
    end
    if not P.MatchesWarning(message) then
        return false
    end
    local now = GetTime()
    local remain = P.KICK - (now - (P.lastActivity or now))
    if remain > 30 then
        P.lastActivity = now - P.WARN
        remain = 30
    elseif remain < 0 then
        remain = 0
    end
    P.inBG = true
    P.fast = true
    P.live = true
    P.Show(remain)
end

function P.OnEnterWorld()
    P.ready = true
    P.testing = false
    P.testEnds = 0
    P.pendingDismiss = false
    P.lastActivity = GetTime()
    P.HideBanner()
    P.InstallClickHook()
    P.RefreshLive()
end

function P.EnsureReady()
    if P.ready then
        return true
    end
    if UnitExists and UnitExists("player") then
        P.ready = true
        if not P.lastActivity or P.lastActivity <= 0 then
            P.lastActivity = GetTime()
        end
        P.InstallClickHook()
    end
    return P.ready
end

function P.Tick()
    if not P.EnsureReady() then
        return
    end
    if P.testing then
        local remain = (P.testEnds or 0) - GetTime()
        if remain <= 0 then
            P.DismissNow()
            return
        end
        P.Show(remain)
        return
    end
    if not P.FeatureOn() then
        P.live = false
        P.fast = false
        P.inBG = false
        if P.bannerShown then
            P.HideBanner()
        end
        P.SyncOnUpdate()
        return
    end
    local dead = P.IsDead()
    local inside = (not dead) and P.InBattleground()
    if inside and not P.inBG then
        P.lastActivity = GetTime()
    end
    P.inBG = inside
    if not inside then
        P.live = false
        P.fast = false
        if dead then
            P.lastActivity = GetTime()
        end
        if P.bannerShown then
            P.HideBanner()
        end
        P.SyncOnUpdate()
        return
    end
    P.live = true
    P.fast = true
    local now = GetTime()
    if not P.lastActivity or P.lastActivity <= 0 then
        P.lastActivity = now
    end
    local idle = now - P.lastActivity
    if idle >= P.WARN then
        local remain = P.KICK - idle
        if remain < 0 then
            remain = 0
        end
        P.Show(remain)
    elseif P.bannerShown then
        P.HideBanner()
    end
end

function P.OnUpdate(_, elapsed)
    if not P.ready and not P.testing then
        return
    end
    if P.pendingDismiss then
        P.pendingDismiss = false
        P.DismissNow()
    end
    P.acc = P.acc + (elapsed or 0)
    if P.acc < (P.fast and 0.1 or 0.5) then
        return
    end
    P.acc = 0
    P.Tick()
end

function P.OnEvent(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        P.ready = true
        P.lastActivity = GetTime()
        P.InstallClickHook()
        P.RefreshLive()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        P.OnEnterWorld()
        return
    end
    if event == "CHAT_MSG_SYSTEM" then
        P.OnSystem(event, arg1)
        return
    end
    if event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        P.lastActivity = GetTime()
        if P.testing then
            return
        end
        if P.bannerShown then
            P.HideBanner()
        end
        P.RefreshLive()
        return
    end
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then
        if P.filterUnit then
            local ok, match = pcall(P.IsPlayerUnit, arg1)
            if not ok or not match then
                return
            end
        end
        P.MarkActive()
        return
    end
    P.MarkActive()
end

function P:Apply()
    P.InstallClickHook()
    P.SyncEvents()
    if P.testing then
        P.SyncOnUpdate()
        return
    end
    if not P.FeatureOn() then
        P.live = false
        P.fast = false
        P.inBG = false
        P.HideBanner()
        P.SyncOnUpdate()
        return
    end
    P.RefreshLive()
end

function P:TestAlert()
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if ok and locked == true then
            if XiusUI and XiusUI.Print then
                XiusUI:Print("Leave combat to preview the PvP AFK warning.", true)
            end
            return
        end
    end
    P.ready = true
    P.InstallClickHook()
    P.EnsureBanner()
    P.testing = true
    P.testEnds = GetTime() + 30
    P.fast = true
    P.live = true
    P.soundPlayed = false
    P.bannerShown = false
    P.pendingDismiss = false
    if P.banner then
        P.banner:Hide()
    end
    P.Show(30)
end

P.events = CreateFrame("Frame", "XiusCorePvPAFKDriver", UIParent)
P.events:SetSize(1, 1)
P.events:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
P.events:EnableMouse(false)
P.events:Show()
P.events:SetScript("OnEvent", P.OnEvent)
P.onUpdateActive = false
P.gameplayEventsActive = nil

function P.Register(event)
    pcall(P.events.RegisterEvent, P.events, event)
end

function P.Unregister(event)
    pcall(P.events.UnregisterEvent, P.events, event)
end

P.Register("PLAYER_LOGIN")
P.Register("PLAYER_ENTERING_WORLD")
P.Register("ZONE_CHANGED_NEW_AREA")
P.SyncEvents()
P.SyncOnUpdate()

P.InstallClickHook()

if XiusUI and XiusUI.RegisterModule then
    XiusUI:RegisterModule("PvPAFK", P)
end
