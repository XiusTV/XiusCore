local addonName, ns = ...

--[[
    Quality of Life
    Vendor repair and selling, Train All, max-rank bars, and the other
    automation. Settings live in XiusCoreDB.qol.
]]

if type(XiusUI.modules.QoL) ~= "table" then
    XiusUI:RegisterModule("QoL", {})
end
XiusUI._installed.QoL = true
local QOL = XiusUI.modules.QoL
QOL.VERSION = "1.0.0"
QOL.TITLE = "Quality of Life"

local H = {}
local State = {}
local Data = {}
ns.QoLHelpers = H
ns.QoLState = State
ns.QoLData = Data

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local select = select
local pcall = pcall
local floor = math.floor
local max = math.max
local format = string.format
local lower = string.lower
local find = string.find
local match = string.match
local gmatch = string.gmatch
local gsub = string.gsub
local wipe = wipe or function(target)
    for key in pairs(target) do
        target[key] = nil
    end
end

function H.Secrets()
    if State.secrets == nil and XiusCore and XiusCore.UseService then
        State.secrets = XiusCore:UseService("SecretValue") or false
    end
    if State.secrets then
        return State.secrets
    end
end

function H.Hidden(value)
    local svc = H.Secrets()
    if svc then
        return svc:IsSecret(value)
    end
    return XiusUI.Hidden and XiusUI:Hidden(value)
end

function H.PlainNumber(v)
    local svc = H.Secrets()
    if svc then
        return svc:ReadableNumber(v)
    end
    if H.Hidden(v) then
        return nil
    end
    local ok, kind = pcall(type, v)
    if not ok or kind ~= "number" then
        return nil
    end
    return v
end

function H.PlainString(v)
    local svc = H.Secrets()
    local text
    if svc then
        text = svc:ReadableString(v, "")
    elseif H.Hidden(v) then
        text = ""
    else
        local ok, kind = pcall(type, v)
        text = (ok and kind == "string") and v or ""
    end
    if text == "" then
        return nil
    end
    return text
end

function H.FrameShown(frame)
    if not frame or not frame.IsShown then
        return false
    end
    local ok, shown = pcall(frame.IsShown, frame)
    if not ok or H.Hidden(shown) then
        return false
    end
    return shown and true or false
end

function H.ShopBlocked()
    return H.FrameShown(BankFrame) or H.FrameShown(GuildBankFrame) or H.FrameShown(MailFrame)
end

Data.GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t"
Data.SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t"
Data.COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"

function H.FormatCoinText(copper, allowZero)
    if H.Hidden(copper) then
        return allowZero and ("0 " .. Data.COPPER_ICON) or nil
    end
    copper = floor((tonumber(copper) or 0) + 0.5)
    if copper < 0 then
        copper = 0
    end
    if not allowZero and copper <= 0 then
        return nil
    end
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        local ok, text = pcall(C_CurrencyInfo.GetCoinTextureString, copper)
        text = ok and H.PlainString(text) or nil
        if text and find(text, "|T", 1, true) then
            return text
        end
    end
    if GetCoinTextureString then
        local ok, text = pcall(GetCoinTextureString, copper)
        text = ok and H.PlainString(text) or nil
        if text and find(text, "|T", 1, true) then
            return text
        end
    end
    local gold = floor(copper / 10000)
    local silver = floor((copper % 10000) / 100)
    local remain = copper % 100
    if gold > 0 then
        return format("%d %s %02d %s %02d %s", gold, Data.GOLD_ICON, silver, Data.SILVER_ICON, remain, Data.COPPER_ICON)
    elseif silver > 0 then
        return format("%d %s %02d %s", silver, Data.SILVER_ICON, remain, Data.COPPER_ICON)
    end
    return format("%d %s", remain, Data.COPPER_ICON)
end

function QOL:ShowTooltip(owner, title, text)
    if not GameTooltip or not owner then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "", 1, 0.82, 0)
    if text and text ~= "" then
        GameTooltip:AddLine(text, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

function QOL:HideTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

Data.defaults = {
    repairMode = "personal",
    autoQuest = false,
    autoSummon = false,
    summonSound = true,
    autoRes = false,
    skipCinemaConfirm = false,
    whisperInvite = false,
    inviteWords = "inv,invite,stax",
    friendInvite = false,
    blockDuels = false,
    blockPetDuels = false,
    blockGuild = false,
    autoRelease = false,
    questLevels = false,
    standDismount = false,
    easyDestroy = false,
    hideErrors = false,
    hideTalkingHead = false,
    muteMountEmotes = false,
    classNameBg = false,
    durability = true,
    questLogCollapse = true,
    saveChatHistory = true,
    fasterLoot = false,
    autoSellJunk = false,
    autoRepair = false,
    trainAllButton = true,
    hideBlizzardPartyRaid = false,
}

State.groupFramesPending = false
State.groupFramesArmed = false
State.groupHiding = false
State.groupHooked = {}

-- Blizzard party and raid frames only. Player, Target, Focus, and Boss frames stay alone.
Data.GROUP_FRAMES = {
    "PartyFrame",
    "CompactPartyFrame",
    "CompactRaidFrameContainer",
    "CompactRaidFrameManager",
}

State.qolReady = false

function H.DB()
    if XiusUI.CoreDB then
        XiusUI:CoreDB()
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
        State.qolReady = false
    end
    local db = XiusCoreDB.qol
    if State.qolReady then
        QOL.db = db
        return db
    end
    if not db._migratedFromXPRep then
        local src = _G.ForeverBarTrackerDB
        if type(src) ~= "table" and type(XiusUIDB) == "table" and type(XiusUIDB.xprep) == "table" then
            src = XiusUIDB.xprep
        end
        if type(src) == 'table' then
            local moved = { 'fasterLoot', 'autoSellJunk', 'autoRepair', 'trainAllButton' }
            for i = 1, #moved do
                local key = moved[i]
                if src[key] ~= nil then
                    db[key] = src[key]
                end
            end
        end
        db._migratedFromXPRep = true
    end
    for key, value in pairs(Data.defaults) do
        if db[key] == nil then
            db[key] = value
        end
    end
    if not db._durabilityDefaultEnabled then
        db.durability = true
        db._durabilityDefaultEnabled = true
    end
    if db.repairMode ~= "guild" and db.repairMode ~= "personal" then
        db.repairMode = "personal"
    end
    if type(db.inviteWords) ~= "string" or db.inviteWords == "" then
        db.inviteWords = Data.defaults.inviteWords
    end
    State.qolReady = true
    QOL.db = db
    return db
end

function QOL:ResetDefaults()
    local db = H.DB()
    for key, value in pairs(Data.defaults) do
        db[key] = value
    end
    if self.SetDefaultGroupRole then
        self:SetDefaultGroupRole("NONE")
    end
    if self.Apply then
        self:Apply()
    end
end

function QOL:GetDB()
    return H.DB()
end

function H.On(key)
    return H.DB()[key] and true or false
end

-- Only an explicit true hides party and raid frames. Nil and false stay off.
function H.HidePartyRaid()
    return H.DB().hideBlizzardPartyRaid == true
end

function H.ShiftDown()
    return IsShiftKeyDown and IsShiftKeyDown()
end

function H.Combat()
    if State.combat == nil and XiusCore and XiusCore.UseService then
        State.combat = XiusCore:UseService("CombatGate") or false
    end
    if State.combat then
        return State.combat
    end
end

function H.InFight()
    local gate = H.Combat()
    if gate and gate.InCombat then
        return gate:InCombat()
    end
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or H.Hidden(locked) or locked == true then
            return true
        end
    end
    if UnitAffectingCombat then
        local ok, fighting = pcall(UnitAffectingCombat, "player")
        if not ok or H.Hidden(fighting) or fighting == true then
            return true
        end
    end
    return false
end

function H.Spec()
    if State.spec == nil and XiusCore and XiusCore.UseService then
        State.spec = XiusCore:UseService("SpecTracker") or false
        if State.spec and XiusCore.RegisterCallback and not State.specWatch then
            State.specWatch = true
            XiusCore:RegisterCallback("XIUS_SPEC_UPDATED", QOL, function()
                H.PaintName(_G.PlayerFrame, "player")
            end)
        end
    end
    if State.spec then
        return State.spec
    end
end

function H.Inventory()
    if State.inventory == nil and XiusCore and XiusCore.UseService then
        State.inventory = XiusCore:UseService("InventoryCache") or false
    end
    if State.inventory then
        return State.inventory
    end
end

function H.ShortName(name)
    name = H.PlainString(name)
    if not name then
        return nil
    end
    if Ambiguate then
        local ok, value = pcall(Ambiguate, name, "short")
        if ok then
            local short = H.PlainString(value)
            if short then
                return short
            end
        end
    end
    return match(name, "^[^%-]+") or name
end

function H.SamePerson(a, b)
    a, b = H.ShortName(a), H.ShortName(b)
    if not a or not b then
        return false
    end
    return a:lower() == b:lower()
end

State.knownAt = 0

function H.RememberPerson(person)
    local short = H.ShortName(person)
    if short then
        State.knownPeople[lower(short)] = true
    end
end

function H.RefreshKnownPeople()
    State.knownPeople = {}
    if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        local okN, count = pcall(C_FriendList.GetNumFriends)
        count = okN and tonumber(count) or 0
        for i = 1, count do
            local okI, info = pcall(C_FriendList.GetFriendInfoByIndex, i)
            if okI and type(info) == "table" then
                H.RememberPerson(info.name)
            end
        end
    elseif GetNumFriends and GetFriendInfo then
        local okN, count = pcall(GetNumFriends)
        count = okN and tonumber(count) or 0
        for i = 1, count do
            local okI, friend = pcall(GetFriendInfo, i)
            if okI then
                H.RememberPerson(friend)
            end
        end
    end
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        local okN, count = pcall(GetNumGuildMembers)
        count = okN and tonumber(count) or 0
        for i = 1, count do
            local okI, member = pcall(GetGuildRosterInfo, i)
            if okI then
                H.RememberPerson(member)
            end
        end
    end
    State.knownAt = GetTime and GetTime() or 0
end

function H.IsFriendOrGuild(name)
    local now = GetTime and GetTime() or 0
    if not State.knownPeople or (now - State.knownAt) > 20 then
        H.RefreshKnownPeople()
    end
    local short = H.ShortName(name)
    if not short then
        return false
    end
    return State.knownPeople[lower(short)] and true or false
end

function H.HidePopup(which)
    if StaticPopup_Hide then
        pcall(StaticPopup_Hide, which)
    end
end

function H.ForEachPopup(callback)
    if StaticPopup_ForEachShownDialog then
        pcall(StaticPopup_ForEachShownDialog, callback)
        return
    end
    for i = 1, 4 do
        local popup = _G["StaticPopup" .. i]
        if popup and popup:IsShown() then
            callback(popup)
        end
    end
end

Data.SKIP_POPUPS = {
    CINEMATIC_EXIT = true,
    CONFIRM_CINEMATIC_SKIP = true,
    CONFIRM_MOVIE_SKIP = true,
    MOVIE_SKIP = true,
}

function H.AcceptSkipPopup(which)
    local info = StaticPopupDialogs and StaticPopupDialogs[which]
    if info and info.OnAccept then
        pcall(info.OnAccept)
    end
    H.HidePopup(which)
end

function H.Note(text)
    if XiusUI.Print then
        XiusUI:Print(text)
    end
end

function H.QuestMoneyBlocked()
    if not GetQuestMoneyToGet then
        return false
    end
    local ok, cost = pcall(GetQuestMoneyToGet)
    cost = ok and tonumber(cost) or 0
    return cost > 0
end

function H.TryAcceptQuest()
    if not H.On("autoQuest") or H.ShiftDown() or H.ShopBlocked() or not AcceptQuest then
        return
    end
    pcall(AcceptQuest)
end

function H.TryProgressQuest()
    if not H.On("autoQuest") or H.ShiftDown() or H.ShopBlocked() or not CompleteQuest then
        return
    end
    if IsQuestCompletable then
        local ok, ready = pcall(IsQuestCompletable)
        if not ok or not ready then
            return
        end
    end
    if H.QuestMoneyBlocked() then
        return
    end
    pcall(CompleteQuest)
end

function H.TryCompleteQuest()
    if not H.On("autoQuest") or H.ShiftDown() or H.ShopBlocked() or not GetQuestReward then
        return
    end
    if H.QuestMoneyBlocked() then
        return
    end
    local choices = 0
    if GetNumQuestChoices then
        local ok, count = pcall(GetNumQuestChoices)
        choices = ok and tonumber(count) or 0
    end
    if choices > 1 then
        return
    end
    if choices == 1 then
        pcall(GetQuestReward, 1)
    else
        pcall(GetQuestReward)
    end
end

function H.SelectModernQuest(kind, info)
    if not (C_GossipInfo and info) then
        return false
    end
    local id = info.questID or info.questId
    if kind == "available" and C_GossipInfo.SelectAvailableQuest then
        if id then
            return pcall(C_GossipInfo.SelectAvailableQuest, id)
        end
        return pcall(C_GossipInfo.SelectAvailableQuest, 1)
    end
    if kind == "active" and C_GossipInfo.SelectActiveQuest then
        if id then
            return pcall(C_GossipInfo.SelectActiveQuest, id)
        end
        return pcall(C_GossipInfo.SelectActiveQuest, 1)
    end
    return false
end

function H.TryGossip()
    if not H.On("autoQuest") or H.ShiftDown() or H.ShopBlocked() then
        return
    end
    if C_GossipInfo and C_GossipInfo.GetOptions then
        local okO, options = pcall(C_GossipInfo.GetOptions)
        local okA, available = pcall(C_GossipInfo.GetAvailableQuests)
        local okC, active = pcall(C_GossipInfo.GetActiveQuests)
        options = (okO and type(options) == "table") and options or {}
        available = (okA and type(available) == "table") and available or {}
        active = (okC and type(active) == "table") and active or {}
        if #options > 0 then
            return
        end
        if #available + #active ~= 1 then
            return
        end
        if #active == 1 then
            H.SelectModernQuest("active", active[1])
        else
            H.SelectModernQuest("available", available[1])
        end
        return
    end
    local options, available, active = 0, 0, 0
    if GetNumGossipOptions then
        local ok, count = pcall(GetNumGossipOptions)
        options = ok and tonumber(count) or 0
    end
    if GetNumGossipAvailableQuests then
        local ok, count = pcall(GetNumGossipAvailableQuests)
        available = ok and tonumber(count) or 0
    end
    if GetNumGossipActiveQuests then
        local ok, count = pcall(GetNumGossipActiveQuests)
        active = ok and tonumber(count) or 0
    end
    if options > 0 or (available + active) ~= 1 then
        return
    end
    if active == 1 and SelectGossipActiveQuest then
        pcall(SelectGossipActiveQuest, 1)
    elseif available == 1 and SelectGossipAvailableQuest then
        pcall(SelectGossipAvailableQuest, 1)
    end
end

function H.TryGreeting()
    if not H.On("autoQuest") or H.ShiftDown() or H.ShopBlocked() then
        return
    end
    local available, active = 0, 0
    if GetNumAvailableQuests then
        local ok, count = pcall(GetNumAvailableQuests)
        available = ok and tonumber(count) or 0
    end
    if GetNumActiveQuests then
        local ok, count = pcall(GetNumActiveQuests)
        active = ok and tonumber(count) or 0
    end
    if available + active ~= 1 then
        return
    end
    if active == 1 and SelectActiveQuest then
        pcall(SelectActiveQuest, 1)
    elseif available == 1 and SelectAvailableQuest then
        pcall(SelectAvailableQuest, 1)
    end
end


function H.KeywordList()
    local text = lower(H.DB().inviteWords or "")
    if State.keywordCache and text == State.keywordSource then
        return State.keywordCache
    end
    State.keywordSource = text
    State.keywordCache = {}
    for word in string.gmatch(text, "[^,%s]+") do
        State.keywordCache[#State.keywordCache + 1] = word
    end
    return State.keywordCache
end

function H.WhisperMatches(message)
    message = H.PlainString(message)
    if not message then
        return false
    end
    local text = lower(message)
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    local words = H.KeywordList()
    for i = 1, #words do
        if text == words[i] then
            return true
        end
    end
    return false
end

function H.CanInvite()
    if IsInGroup and not IsInGroup() then
        return true
    end
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then
        return true
    end
    if UnitIsGroupAssistant and UnitIsGroupAssistant("player") then
        return true
    end
    return false
end

function H.MaybeConvertRaid()
    local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
    if not H.On("whisperInvite") or not H.CanInvite() or not convert then
        return
    end
    if IsInRaid and IsInRaid() then
        return
    end
    local count
    if GetNumGroupMembers then
        local ok, value = pcall(GetNumGroupMembers)
        if ok and not H.Hidden(value) and type(value) == "number" then
            count = value
        end
    end
    if (count or 0) > 5 then
        pcall(convert)
    end
end

function H.TryWhisperInvite(message, sender)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if not H.On("whisperInvite") or not H.CanInvite() or not invite then
        return
    end
    sender = H.PlainString(sender)
    if not sender or not H.WhisperMatches(message) then
        return
    end
    pcall(invite, sender)
    if C_Timer and C_Timer.After then
        C_Timer.After(0.4, H.MaybeConvertRaid)
    end
end

function H.TryAcceptInvite(sender)
    if not H.On("friendInvite") or not AcceptGroup then
        return
    end
    if not H.IsFriendOrGuild(sender) then
        return
    end
    pcall(AcceptGroup)
    H.HidePopup("PARTY_INVITE")
    H.HidePopup("PARTY_INVITE_XREALM")
end

function H.DeclineIfStranger(kind, sender)
    if H.IsFriendOrGuild(sender) then
        return
    end
    if kind == "duel" and H.On("blockDuels") and CancelDuel then
        pcall(CancelDuel)
        H.HidePopup("DUEL_REQUESTED")
    elseif kind == "pet" and H.On("blockPetDuels") and C_PetBattles and C_PetBattles.DeclinePVPDuel then
        pcall(C_PetBattles.DeclinePVPDuel)
    elseif kind == "guild" and H.On("blockGuild") and DeclineGuild then
        pcall(DeclineGuild)
        H.HidePopup("GUILD_INVITE")
    end
end

function H.TryRelease()
    if not H.On("autoRelease") or not RepopMe then
        return
    end
    local instanceType
    if IsInInstance then
        local ok, _, kind = pcall(IsInInstance)
        if ok then
            instanceType = H.PlainString(kind)
        end
    end
    if instanceType ~= "pvp" and instanceType ~= "arena" then
        return
    end
    pcall(RepopMe)
end

function H.TrySummon()
    if not H.On("autoSummon") or H.InFight() then
        return
    end
    local confirmed = false
    if C_SummonInfo and C_SummonInfo.ConfirmSummon then
        confirmed = pcall(C_SummonInfo.ConfirmSummon)
    elseif ConfirmSummon then
        confirmed = pcall(ConfirmSummon)
    end
    H.HidePopup("CONFIRM_SUMMON")
    if confirmed and H.On("summonSound") and PlaySound then
        local id = (SOUNDKIT and SOUNDKIT.READY_CHECK_READY) or 8960
        pcall(PlaySound, id, "Master")
    end
end

function H.TryResurrect()
    if not H.On("autoRes") or H.InFight() or not AcceptResurrect then
        return
    end
    pcall(AcceptResurrect)
    H.HidePopup("RESURRECT")
    H.HidePopup("RESURRECT_NO_TIMER")
    H.HidePopup("RESURRECT_NO_SICKNESS")
end

function H.OnUiError(message)
    if not H.On("standDismount") then
        return
    end
    message = H.PlainString(message)
    if not message then
        return
    end
    local text = lower(message)
    if find(text, "mount", 1, true) and Dismount and IsMounted and IsMounted() then
        pcall(Dismount)
    end
    if (find(text, "sit", 1, true) or find(text, "stand", 1, true)) and DoEmote then
        pcall(DoEmote, "STAND")
    end
end

function H.FillDeleteBox()
    if not H.On("easyDestroy") then
        return
    end
    H.ForEachPopup(function(popup)
        local which = popup.which
        if which == "DELETE_ITEM" or which == "DELETE_GOOD_ITEM" or which == "DELETE_QUEST_ITEM" then
            local box = popup.editBox or popup.EditBox
            if box and box.SetText then
                box:SetText("DELETE")
            end
        end
    end)
end

function H.HexColor(r, g, b)
    local function Byte(value)
        value = tonumber(value) or 1
        if value < 0 then
            value = 0
        elseif value > 1 then
            value = 1
        end
        return math.floor(value * 255 + 0.5)
    end
    return string.format("%02x%02x%02x", Byte(r), Byte(g), Byte(b))
end

function H.QuestLevel(questID, index)
    if questID and C_QuestLog and C_QuestLog.GetQuestDifficultyLevel then
        local ok, level = pcall(C_QuestLog.GetQuestDifficultyLevel, questID)
        if ok and tonumber(level) and tonumber(level) > 0 then
            return tonumber(level)
        end
    end
    if index and C_QuestLog and C_QuestLog.GetInfo then
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        if ok and type(info) == "table" and not info.isHeader then
            return tonumber(info.level or info.difficultyLevel)
        end
    end
    if index and GetQuestLogTitle then
        local ok, _, level, _, isHeader = pcall(GetQuestLogTitle, index)
        if ok and not isHeader then
            return tonumber(level)
        end
    end
end

function H.PrefixLevel(fontString, level)
    if not fontString or not fontString.GetText or not level or level <= 0 then
        return
    end
    local okText, rawText = pcall(fontString.GetText, fontString)
    local text = okText and H.PlainString(rawText) or nil
    if not text then
        return
    end
    local plain = gsub(gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")
    if match(plain, "^%[%d+%]") then
        return
    end
    local color = GetQuestDifficultyColor and GetQuestDifficultyColor(level)
    local r = color and color.r or 1
    local g = color and color.g or 1
    local b = color and color.b or 1
    fontString:SetText(string.format("|cff%s[%d]|r %s", H.HexColor(r, g, b), level, text))
end

function H.DecorateChildButtons(depth, ...)
    local count = select("#", ...)
    for i = 1, count do
        local child = select(i, ...)
        if child then
            local questID = child.questID or child.questId
            local fontString = child.Text or child.Title or child.title
            if questID and fontString then
                H.PrefixLevel(fontString, H.QuestLevel(questID))
            end
            if depth < 6 and child.GetChildren then
                H.DecorateChildButtons(depth + 1, child:GetChildren())
            end
        end
    end
end

function H.DecorateQuestButtons(root)
    if not H.On("questLevels") or not root or not root.GetChildren then
        return
    end
    H.DecorateChildButtons(1, root:GetChildren())
end

function H.DecorateClassicLog()
    if not H.On("questLevels") then
        return
    end
    local shown = QUESTS_DISPLAYED or 6
    for i = 1, shown do
        local title = _G["QuestLogTitle" .. i]
        if title and title:IsShown() and title.GetID then
            H.PrefixLevel(title, H.QuestLevel(nil, title:GetID()))
        end
    end
    if QuestMapFrame then
        H.DecorateQuestButtons(QuestMapFrame)
    end
end

State.namePlates = {}
State.nameDefaults = {}
State.nameStyled = {}
State.paintPending = false
State.presentationPending = false
State.nameNeedBlizzard = false

function H.NameHealth(frame, unit)
    if not frame then
        return nil
    end
    local main = frame.TargetFrameContent and frame.TargetFrameContent.TargetFrameContentMain
    if main and main.HealthBar then
        return main.HealthBar
    end
    if main and main.HealthBarsContainer and main.HealthBarsContainer.HealthBar then
        return main.HealthBarsContainer.HealthBar
    end
    if frame.healthBar then
        return frame.healthBar
    end
    if frame.HealthBar then
        return frame.HealthBar
    end
    if unit == "player" then
        return _G.PlayerFrameHealthBar
    end
    if unit == "target" then
        return _G.TargetFrameHealthBar
    end
    if unit == "focus" then
        return _G.FocusFrameHealthBar
    end
end

function H.NameFont(frame, unit)
    if not frame then
        return nil
    end
    local main = frame.TargetFrameContent and frame.TargetFrameContent.TargetFrameContentMain
    if main and main.Name then
        return main.Name
    end
    if frame.name then
        return frame.name
    end
    if frame.Name then
        return frame.Name
    end
    if unit == "player" then
        return _G.PlayerName
    end
    if unit == "target" then
        return (_G.TargetFrameTextureFrame and _G.TargetFrameTextureFrame.Name) or _G.TargetName
    end
    if unit == "focus" then
        return (_G.FocusFrameTextureFrame and _G.FocusFrameTextureFrame.Name) or _G.FocusName
    end
end

function H.StockNamePlate(frame, unit)
    if unit == "target" and _G.TargetFrameNameBackground then
        return _G.TargetFrameNameBackground
    end
    if unit == "focus" and _G.FocusFrameNameBackground then
        return _G.FocusFrameNameBackground
    end
    if frame and frame.NameBackground then
        return frame.NameBackground
    end
end

function H.DimStockNamePlate(frame, unit, hidden)
    local stock = H.StockNamePlate(frame, unit)
    if not stock or not stock.SetAlpha then
        return
    end
    pcall(stock.SetAlpha, stock, hidden and 0 or 1)
end

function H.EnsureNamePlate(frame, unit)
    local bg = State.namePlates[unit]
    if not bg and frame and frame.CreateTexture then
        bg = frame:CreateTexture(nil, "ARTWORK")
        State.namePlates[unit] = bg
    end
    if bg and bg.SetDrawLayer then
        bg:SetDrawLayer("ARTWORK", 1)
    end
    return bg
end

function H.AnchorNamePlate(bg, health, fontString, unit)
    bg:ClearAllPoints()
    -- Two literal anchors. Frame width and height are secret while tab-targeting,
    -- so this never reads or compares GetStringHeight, GetWidth, GetHeight, GetLeft, or GetRight.
    if health then
        bg:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 0, 0)
        bg:SetPoint("TOPRIGHT", health, "TOPRIGHT", 0, 12)
        return
    end
    local width = 119
    if unit == "player" then
        width = 118
    end
    bg:SetSize(width, 12)
    if fontString then
        bg:SetPoint("BOTTOM", fontString, "BOTTOM", 0, 0)
    end
end

function H.NamePlateColor(unit)
    local isPlayer = false
    if UnitIsPlayer then
        local ok, value = pcall(UnitIsPlayer, unit)
        if ok and not H.Hidden(value) and value then
            isPlayer = true
        end
    end
    if isPlayer then
        local class
        if unit == "player" then
            local spec = H.Spec()
            local snap = spec and spec.Get and spec:Get()
            class = snap and snap.class
        end
        if not class and UnitClass then
            local ok, _, classFile = pcall(UnitClass, unit)
            if ok then
                class = classFile
            end
        end
        class = H.PlainString(class)
        local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if color and not H.Hidden(color.r) and not H.Hidden(color.g) and not H.Hidden(color.b) then
            return color.r, color.g, color.b
        end
    end
    local reaction
    if UnitReaction then
        local ok, value = pcall(UnitReaction, unit, "player")
        if ok then
            reaction = H.PlainNumber(value)
        end
    end
    if reaction and reaction >= 5 then
        return 0.12, 0.50, 0.22
    end
    if reaction and reaction == 4 then
        return 0.90, 0.66, 0.12
    end
    return 0.74, 0.10, 0.13
end

function H.ApplyNameGradient(bg, r, g, b)
    bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    if bg.SetGradient and CreateColor then
        local ok = pcall(bg.SetGradient, bg, "VERTICAL",
            CreateColor(r * 0.28, g * 0.28, b * 0.28, 0.88),
            CreateColor(r * 0.72, g * 0.72, b * 0.72, 0.92))
        if ok then
            return
        end
    end
    if bg.SetColorTexture then
        bg:SetColorTexture(r * 0.5, g * 0.5, b * 0.5, 0.9)
    else
        bg:SetVertexColor(r * 0.5, g * 0.5, b * 0.5, 0.9)
    end
end

function H.RememberNameText(fontString)
    if not fontString or State.nameDefaults[fontString] then
        return
    end
    local row = { r = 1, g = 0.82, b = 0, a = 1, sr = 0, sg = 0, sb = 0, sa = 1, sx = 0, sy = 0 }
    if fontString.GetTextColor then
        local ok, red, green, blue, alpha = pcall(fontString.GetTextColor, fontString)
        if ok and not H.Hidden(red) and not H.Hidden(green) and not H.Hidden(blue) then
            row.r, row.g, row.b = red, green, blue
            if not H.Hidden(alpha) and type(alpha) == "number" then
                row.a = alpha
            end
        end
    end
    if fontString.GetShadowColor then
        local ok, red, green, blue, alpha = pcall(fontString.GetShadowColor, fontString)
        if ok and not H.Hidden(red) and not H.Hidden(green) and not H.Hidden(blue) then
            row.sr, row.sg, row.sb = red, green, blue
            if not H.Hidden(alpha) and type(alpha) == "number" then
                row.sa = alpha
            end
        end
    end
    if fontString.GetShadowOffset then
        local ok, x, y = pcall(fontString.GetShadowOffset, fontString)
        if ok and not H.Hidden(x) and not H.Hidden(y) and type(x) == "number" and type(y) == "number" then
            row.sx, row.sy = x, y
        end
    end
    State.nameDefaults[fontString] = row
end

function H.StyleNameText(fontString)
    if not fontString then
        return
    end
    H.RememberNameText(fontString)
    State.nameStyled[fontString] = true
    pcall(fontString.SetTextColor, fontString, 1, 1, 1, 1)
    pcall(fontString.SetShadowColor, fontString, 0, 0, 0, 1)
    pcall(fontString.SetShadowOffset, fontString, 1, -1)
end

function H.RestoreNameText(fontString)
    if not fontString or not State.nameStyled[fontString] then
        return
    end
    State.nameStyled[fontString] = nil
    State.nameNeedBlizzard = true
    local row = State.nameDefaults[fontString]
    if not row then
        return
    end
    pcall(fontString.SetTextColor, fontString, row.r, row.g, row.b, row.a or 1)
    pcall(fontString.SetShadowColor, fontString, row.sr, row.sg, row.sb, row.sa or 1)
    pcall(fontString.SetShadowOffset, fontString, row.sx or 0, row.sy or 0)
end

function H.RefreshBlizzardNames()
    -- Do not invoke Blizzard's global *_Update() directly from insecure context.
    -- DimStockNamePlate(false) and RestoreNameText already restore our visual changes.
end

function H.UnitIsShown(unit)
    if not unit or not UnitExists then
        return false
    end
    local ok, exists = pcall(UnitExists, unit)
    return ok and not H.Hidden(exists) and exists and true or false
end

function H.PaintName(frame, unit)
    if not frame then
        return
    end
    local featureOn = H.On("classNameBg")
    local existingBg = State.namePlates and State.namePlates[unit]
    if not featureOn and not existingBg then
        return
    end
    if H.InFight() then
        local gate = H.Combat()
        if gate and gate.Defer then
            gate:Defer("qol-paint-" .. tostring(unit), function()
                H.PaintName(frame, unit)
            end)
        else
            State.paintPending = true
        end
        return
    end
    local fontString = H.NameFont(frame, unit)
    local health = H.NameHealth(frame, unit)
    local enabled = featureOn and H.UnitIsShown(unit) and fontString and health
    if not enabled then
        if existingBg then
            existingBg:Hide()
        end
        H.DimStockNamePlate(frame, unit, false)
        H.RestoreNameText(fontString)
        return
    end
    local bg = H.EnsureNamePlate(frame, unit)
    if not bg then
        return
    end
    H.AnchorNamePlate(bg, health, fontString, unit)
    H.DimStockNamePlate(frame, unit, true)
    local red, green, blue = H.NamePlateColor(unit)
    H.ApplyNameGradient(bg, red, green, blue)
    bg:Show()
    H.StyleNameText(fontString)
end

Data.DURABILITY_TEXTURE = "Interface\\Durability\\UI-Durability-Icons"

Data.DURABILITY_SLOTS = {
    { id = 1, frame = "CharacterHeadSlot", name = "Head", side = "RIGHT", part = "head" },
    { id = 3, frame = "CharacterShoulderSlot", name = "Shoulder", side = "RIGHT", part = "shoulders" },
    { id = 5, frame = "CharacterChestSlot", name = "Chest", side = "RIGHT", part = "chest" },
    { id = 9, frame = "CharacterWristSlot", name = "Wrist", side = "RIGHT", part = "wrists" },
    { id = 10, frame = "CharacterHandsSlot", name = "Hands", side = "LEFT", part = "hands" },
    { id = 6, frame = "CharacterWaistSlot", name = "Waist", side = "LEFT", part = "waist" },
    { id = 7, frame = "CharacterLegsSlot", name = "Legs", side = "LEFT", part = "legs" },
    { id = 8, frame = "CharacterFeetSlot", name = "Feet", side = "LEFT", part = "feet" },
    { id = 16, frame = "CharacterMainHandSlot", name = "Main Hand", side = "TOP", part = "weapon" },
    { id = 17, frame = "CharacterSecondaryHandSlot", name = "Off Hand", side = "TOP" },
    { id = 18, frame = "CharacterRangedSlot", name = "Ranged", side = "TOP" },
}

Data.ARMOR_PARTS = {
    { key = "head", global = "DurabilityHead", field = "Head", w = 18, h = 22, point = "TOPRIGHT", rel = nil, relPoint = "TOPRIGHT", x = -15, y = -4, l = 0.46875, r = 0.609375, t = 0, b = 0.171875 },
    { key = "shoulders", global = "DurabilityShoulders", field = "Shoulders", w = 48, h = 22, point = "TOP", rel = "head", relPoint = "BOTTOM", x = 0, y = 16, l = 0.609375, r = 0.984375, t = 0, b = 0.171875 },
    { key = "chest", global = "DurabilityChest", field = "Chest", w = 20, h = 22, point = "TOP", rel = "shoulders", relPoint = "TOP", x = 0, y = -7, l = 0.46875, r = 0.625, t = 0.171875, b = 0.34375 },
    { key = "wrists", global = "DurabilityWrists", field = "Wrists", w = 44, h = 22, point = "TOP", rel = "shoulders", relPoint = "BOTTOM", x = 0, y = 7, l = 0.625, r = 0.96875, t = 0.171875, b = 0.34375 },
    { key = "hands", global = "DurabilityHands", field = "Hands", w = 42, h = 18, point = "TOP", rel = "wrists", relPoint = "BOTTOM", x = 0, y = 15, l = 0.46875, r = 0.796875, t = 0.34375, b = 0.484375 },
    { key = "waist", global = "DurabilityWaist", field = "Waist", w = 16, h = 5, point = "TOP", rel = "chest", relPoint = "BOTTOM", x = 0, y = 6, l = 0.46875, r = 0.59375, t = 0.484375, b = 0.5234375 },
    { key = "legs", global = "DurabilityLegs", field = "Legs", w = 29, h = 20, point = "TOP", rel = "waist", relPoint = "BOTTOM", x = 0, y = 2, l = 0.46875, r = 0.6953125, t = 0.53125, b = 0.6875 },
    { key = "feet", global = "DurabilityFeet", field = "Feet", w = 41, h = 32, point = "TOP", rel = "legs", relPoint = "BOTTOM", x = 0, y = 8, l = 0.46875, r = 0.7890625, t = 0.6875, b = 0.9375 },
    { key = "weapon", global = "DurabilityWeapon", field = "Weapon", w = 20, h = 45, point = "RIGHT", rel = "wrists", relPoint = "LEFT", x = 0, y = -6, l = 0, r = 0.140625, t = 0.5859375, b = 0.9375 },
}

function H.DurabilityColor(pct)
    local p = tonumber(pct) or 0
    if p >= 0.85 then
        return 46 / 255, 204 / 255, 113 / 255 -- #2ECC71 Bright Green
    elseif p >= 0.70 then
        return 163 / 255, 230 / 255, 53 / 255 -- #A3E635 Lime / Yellow-Green
    elseif p >= 0.50 then
        return 250 / 255, 204 / 255, 21 / 255 -- #FACC15 Gold / Yellow
    elseif p >= 0.30 then
        return 251 / 255, 146 / 255, 60 / 255 -- #FB923C Amber / Light Orange
    elseif p >= 0.15 then
        return 249 / 255, 115 / 255, 22 / 255 -- #F97316 Deep Orange / Coral
    end
    return 239 / 255, 68 / 255, 68 / 255 -- #EF4444 Crimson Red
end


function H.ApplyOutlinedFont(fs, size)
    if not fs then
        return
    end
    if not State.outlinedFaces then
        State.outlinedFaces = {
            "Fonts\\FRIZQT__.TTF",
            (XiusUI.Media and XiusUI.Media.font) or "Fonts\\FRIZQT__.TTF",
        }
        if type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT ~= "" then
            State.outlinedFaces[#State.outlinedFaces + 1] = STANDARD_TEXT_FONT
        end
    end
    local applied = false
    for i = 1, #State.outlinedFaces do
        local face = State.outlinedFaces[i]
        if face and pcall(fs.SetFont, fs, face, size, "OUTLINE") and fs:GetFont() then
            applied = true
            break
        end
    end
    if not applied and GameFontHighlightSmall and GameFontHighlightSmall.GetFont then
        local ok, face = pcall(GameFontHighlightSmall.GetFont, GameFontHighlightSmall)
        if ok and face then
            pcall(fs.SetFont, fs, face, size, "OUTLINE")
        end
    end
    pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.95)
    pcall(fs.SetShadowOffset, fs, 1, -1)
end

State.slotLabels = {}

function H.EstimateRepairCost(owner)
    if GetRepairAllCost and H.FrameShown(MerchantFrame) then
        local okCost, cost = pcall(GetRepairAllCost)
        cost = okCost and H.PlainNumber(cost) or nil
        if cost and cost > 0 then
            return cost
        end
    end
    if not State.scanTooltip then
        local ok, tip = pcall(CreateFrame, "GameTooltip", "XiusCoreDurabilityScanTooltip", nil, "GameTooltipTemplate")
        if ok and tip then
            State.scanTooltip = tip
        end
    end
    if not State.scanTooltip or not State.scanTooltip.SetInventoryItem then
        return 0
    end
    local slotCur = owner and owner.slotCur
    local slotMax = owner and owner.slotMax
    local total = 0
    for i = 1, #Data.DURABILITY_SLOTS do
        local slotId = Data.DURABILITY_SLOTS[i].id
        if not slotCur or not slotMax or ((slotCur[slotId] or 0) < (slotMax[slotId] or 0)) then
            pcall(State.scanTooltip.SetOwner, State.scanTooltip, WorldFrame, "ANCHOR_NONE")
            local ok, _, _, repairCost = pcall(State.scanTooltip.SetInventoryItem, State.scanTooltip, "player", slotId)
            local cost = ok and H.PlainNumber(repairCost) or 0
            if cost and cost > 0 then
                total = total + cost
            end
        end
    end
    pcall(State.scanTooltip.Hide, State.scanTooltip)
    return total
end

function H.ShowArmorTooltip(owner)
    if not GameTooltip or not owner then
        return
    end
    local totalCur = owner.totalCur or 0
    local totalMax = owner.totalMax or 0
    local overallPct = owner.overallPct or 1
    local pctInt = floor(overallPct * 100 + 0.5)
    local r, g, b = H.DurabilityColor(overallPct)

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText("Armor Durability", 1, 0.82, 0)
    if totalMax > 0 then
        GameTooltip:AddDoubleLine("Overall Condition", format("%d%% (%d / %d)", pctInt, totalCur, totalMax), 0.9, 0.9, 0.92, r, g, b)
        for i = 1, #Data.DURABILITY_SLOTS do
            local entry = Data.DURABILITY_SLOTS[i]
            local cur = owner.slotCur and owner.slotCur[entry.id]
            local maxD = owner.slotMax and owner.slotMax[entry.id]
            if cur and maxD and maxD > 0 then
                local sp = cur / maxD
                local sr, sg, sb = H.DurabilityColor(sp)
                GameTooltip:AddDoubleLine(entry.name, format("%d / %d (%d%%)", cur, maxD, floor(sp * 100 + 0.5)), 0.78, 0.80, 0.84, sr, sg, sb)
            end
        end
        if totalCur < totalMax then
            local repairCost = H.EstimateRepairCost(owner)
            local coinText = repairCost > 0 and H.FormatCoinText(repairCost, false) or nil
            GameTooltip:AddLine(" ")
            if coinText then
                GameTooltip:AddDoubleLine("Estimated Repair", coinText, 1, 0.82, 0, 1, 1, 1)
            else
                GameTooltip:AddDoubleLine("Damaged Durability", format("%d pts", totalMax - totalCur), 1, 0.82, 0, 1, 0.55, 0.2)
            end
        else
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("All equipped armor is at 100%.", 0.4, 1.0, 0.4)
        end
    else
        GameTooltip:AddLine("No durable gear equipped.", 0.65, 0.68, 0.72)
    end
    GameTooltip:Show()
end

function H.PlaceArmorWidget()
    if not State.armorWidget then
        return
    end
    local paper = _G.PaperDollFrame
    local wrist = _G.CharacterWristSlot
    if wrist then
        State.armorWidget:ClearAllPoints()
        State.armorWidget:SetPoint("TOP", wrist, "BOTTOM", -14, -12)
    elseif paper then
        State.armorWidget:ClearAllPoints()
        State.armorWidget:SetPoint("BOTTOMLEFT", paper, "BOTTOMLEFT", 10, 28)
    end
end

function H.EnsureDurabilityUI()
    if State.durabilityOverlay then
        return true
    end
    local paper = _G.PaperDollFrame
    if not paper then
        return false
    end
    if H.InFight() then
        State.presentationPending = true
        return false
    end

    State.durabilityOverlay = CreateFrame("Frame", nil, paper)
    State.durabilityOverlay:SetAllPoints(paper)
    State.durabilityOverlay:SetFrameStrata("HIGH")
    local baseLevel = paper:GetFrameLevel() or 1
    local modelFrame = _G.CharacterModelScene or _G.CharacterModelFrame
    if modelFrame and modelFrame.GetFrameLevel then
        local mLevel = modelFrame:GetFrameLevel() or baseLevel
        if mLevel > baseLevel then
            baseLevel = mLevel
        end
    end
    State.durabilityOverlay:SetFrameLevel(baseLevel + 15)

    for i = 1, #Data.DURABILITY_SLOTS do
        local info = Data.DURABILITY_SLOTS[i]
        local slotFrame = _G[info.frame]
        if slotFrame then
            local holder = CreateFrame("Frame", nil, State.durabilityOverlay)
            holder:SetFrameStrata("HIGH")
            local slotLevel = (slotFrame.GetFrameLevel and slotFrame:GetFrameLevel()) or baseLevel
            holder:SetFrameLevel(math.max(baseLevel + 16, slotLevel + 10))
            holder:SetSize(1, 1)

            local fs = holder:CreateFontString(nil, "OVERLAY")
            H.ApplyOutlinedFont(fs, 10)
            fs:SetWordWrap(false)
            if info.side == "RIGHT" then
                fs:SetPoint("LEFT", slotFrame, "RIGHT", 6, 0)
                fs:SetJustifyH("LEFT")
            elseif info.side == "LEFT" then
                fs:SetPoint("RIGHT", slotFrame, "LEFT", -6, 0)
                fs:SetJustifyH("RIGHT")
            else
                fs:SetPoint("BOTTOM", slotFrame, "TOP", 0, 4)
                fs:SetJustifyH("CENTER")
            end
            fs:Hide()
            State.slotLabels[info.id] = fs
        end
    end

    State.armorWidget = CreateFrame("Frame", nil, State.durabilityOverlay)
    State.armorWidget:SetFrameStrata("HIGH")
    local wrist = _G.CharacterWristSlot
    local wristLevel = (wrist and wrist.GetFrameLevel and wrist:GetFrameLevel()) or baseLevel
    State.armorWidget:SetFrameLevel(math.max(baseLevel + 16, wristLevel + 10))
    State.armorWidget:SetSize(32, 39)
    State.armorWidget:EnableMouse(true)
    State.armorWidget.slotCur = {}
    State.armorWidget.slotMax = {}

    local manCanvas = CreateFrame("Frame", nil, State.armorWidget)
    local canvasW, canvasH = 60, 75
    if _G.DurabilityFrame and _G.DurabilityFrame.GetSize then
        local okS, dw, dh = pcall(_G.DurabilityFrame.GetSize, _G.DurabilityFrame)
        if okS and not H.Hidden(dw) and not H.Hidden(dh) and tonumber(dw) and tonumber(dh) and dw > 10 and dh > 10 then
            canvasW, canvasH = dw, dh
        end
    end
    manCanvas:SetSize(canvasW, canvasH)
    manCanvas:SetScale(0.52)
    manCanvas:SetPoint("CENTER", State.armorWidget, "CENTER", 0, 0)
    State.armorWidget.manCanvas = manCanvas

    State.armorWidget.parts = {}
    local sourceMap = {}
    if _G.DurabilityFrame then
        sourceMap[_G.DurabilityFrame] = manCanvas
    end
    for i = 1, #Data.ARMOR_PARTS do
        local p = Data.ARMOR_PARTS[i]
        local tex = manCanvas:CreateTexture(nil, "ARTWORK")
        State.armorWidget.parts[p.key] = tex
        local src = _G[p.global] or (_G.DurabilityFrame and _G.DurabilityFrame[p.field])
        if src then
            sourceMap[src] = tex
        end
    end
    for i = 1, #Data.ARMOR_PARTS do
        local p = Data.ARMOR_PARTS[i]
        local tex = State.armorWidget.parts[p.key]
        local src = _G[p.global] or (_G.DurabilityFrame and _G.DurabilityFrame[p.field])
        local cloned = false
        if src and src.GetSize and src.GetTexCoord and src.GetPoint then
            local okSz, sw, sh = pcall(src.GetSize, src)
            local okTc, ulx, uly, llx, lly, urx, ury, lrx, lry = pcall(src.GetTexCoord, src)
            local okPt, pt, relTo, relPt, ox, oy = pcall(src.GetPoint, src, 1)
            local okTx, srcTex = pcall(src.GetTexture, src)
            if okSz and okTc and okPt and not H.Hidden(sw) and not H.Hidden(ulx) and not H.Hidden(pt) and tonumber(sw) and tonumber(sh) and sw > 0 and sh > 0 then
                local targetRel = (not H.Hidden(relTo) and relTo and sourceMap[relTo]) or (p.rel and State.armorWidget.parts[p.rel]) or manCanvas
                tex:SetSize(sw, sh)
                tex:ClearAllPoints()
                tex:SetPoint(pt, targetRel, (not H.Hidden(relPt) and relPt) or p.relPoint or pt, tonumber(ox) or p.x, tonumber(oy) or p.y)
                tex:SetTexture((okTx and not H.Hidden(srcTex) and srcTex) or Data.DURABILITY_TEXTURE)
                tex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
                cloned = true
            end
        end
        if not cloned then
            local targetRel = (p.rel and State.armorWidget.parts[p.rel]) or manCanvas
            tex:SetSize(p.w, p.h)
            tex:ClearAllPoints()
            tex:SetPoint(p.point, targetRel, p.relPoint or p.point, p.x, p.y)
            tex:SetTexture(Data.DURABILITY_TEXTURE)
            tex:SetTexCoord(p.l, p.r, p.t, p.b)
        end
        if tex.SetDesaturated then
            pcall(tex.SetDesaturated, tex, true)
        end
        tex:Show()
    end

    local pctText = State.armorWidget:CreateFontString(nil, "OVERLAY")
    H.ApplyOutlinedFont(pctText, 11)
    pctText:SetWordWrap(false)
    pctText:SetPoint("LEFT", State.armorWidget, "RIGHT", 8, 0)
    pctText:SetJustifyH("LEFT")
    State.armorWidget.pctText = pctText

    H.PlaceArmorWidget()

    State.armorWidget:SetScript("OnEnter", H.ShowArmorTooltip)
    State.armorWidget:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    return true
end

function H.HideDurabilityUI()
    if not State.durabilityOverlay then
        return
    end
    for _, fs in pairs(State.slotLabels) do
        fs:Hide()
    end
    if State.armorWidget then
        State.armorWidget:Hide()
    end
    State.durabilityOverlay:Hide()
end

function H.UpdateDurability()
    if H.InFight() then
        State.presentationPending = true
        return
    end
    if not H.On("durability") or not GetInventoryItemDurability then
        H.HideDurabilityUI()
        return
    end
    local paper = _G.PaperDollFrame
    if paper and paper.IsShown then
        local ok, shown = pcall(paper.IsShown, paper)
        if ok and not H.Hidden(shown) and not shown and State.durabilityOverlay then
            return
        end
    end
    if not H.EnsureDurabilityUI() then
        return
    end

    State.durabilityOverlay:Show()
    H.PlaceArmorWidget()
    local totalCur = 0
    local totalMax = 0

    for i = 1, #Data.DURABILITY_SLOTS do
        local info = Data.DURABILITY_SLOTS[i]
        local fs = State.slotLabels[info.id]
        local ok, current, maximum = pcall(GetInventoryItemDurability, info.id)
        current = ok and not H.Hidden(current) and tonumber(current) or nil
        maximum = ok and not H.Hidden(maximum) and tonumber(maximum) or nil

        if current and maximum and maximum > 0 then
            totalCur = totalCur + current
            totalMax = totalMax + maximum
            State.armorWidget.slotCur[info.id] = current
            State.armorWidget.slotMax[info.id] = maximum
            local pct = current / maximum
            local r, g, b = H.DurabilityColor(pct)
            if fs then
                fs:SetText(format("%d/%d", current, maximum))
                fs:SetTextColor(r, g, b, 1)
                fs:Show()
            end
        else
            State.armorWidget.slotCur[info.id] = nil
            State.armorWidget.slotMax[info.id] = nil
            if fs then
                fs:Hide()
            end
        end
    end

    local overallPct = (totalMax > 0) and (totalCur / totalMax) or 1
    local pctInt = floor(overallPct * 100 + 0.5)
    local r, g, b = H.DurabilityColor(overallPct)
    State.armorWidget.totalCur = totalCur
    State.armorWidget.totalMax = totalMax
    State.armorWidget.overallPct = overallPct

    if State.armorWidget.parts then
        for _, tex in pairs(State.armorWidget.parts) do
            if tex.SetDesaturated then
                pcall(tex.SetDesaturated, tex, true)
            end
            tex:SetVertexColor(r, g, b, 0.95)
            tex:Show()
        end
    end

    State.armorWidget.pctText:SetText(format("%d%%", pctInt))
    State.armorWidget.pctText:SetTextColor(r, g, b, 1)
    State.armorWidget:Show()
end

function H.ApplyPresentation()
    if H.InFight() then
        State.presentationPending = true
        return
    end
    State.presentationPending = false
    if UIErrorsFrame and H.On("hideErrors") then
        pcall(UIErrorsFrame.Hide, UIErrorsFrame)
    end
    if TalkingHeadFrame and H.On("hideTalkingHead") then
        pcall(TalkingHeadFrame.Hide, TalkingHeadFrame)
    end
    if C_TalkingHead and C_TalkingHead.SetConversationsDeferred then
        pcall(C_TalkingHead.SetConversationsDeferred, H.On("hideTalkingHead"))
    end
    State.nameNeedBlizzard = false
    H.PaintName(_G.PlayerFrame, "player")
    H.PaintName(_G.TargetFrame, "target")
    H.PaintName(_G.FocusFrame, "focus")
    if State.nameNeedBlizzard then
        State.nameNeedBlizzard = false
        H.RefreshBlizzardNames()
    end
    H.UpdateDurability()
end

function H.HookGroupFrame(frame)
    if not frame or State.groupHooked[frame] or not frame.HookScript then
        return
    end
    local ok = pcall(frame.HookScript, frame, "OnShow", function(self)
        if not H.HidePartyRaid() then
            return
        end
        if H.InFight() then
            pcall(self.SetAlpha, self, 0)
            State.groupFramesPending = true
            return
        end
        if State.groupHiding then
            return
        end
        State.groupHiding = true
        pcall(self.Hide, self)
        State.groupHiding = false
    end)
    if ok then
        State.groupHooked[frame] = true
    end
end

function H.FadeGroupFrames()
    if not H.HidePartyRaid() then
        return
    end
    for i = 1, #Data.GROUP_FRAMES do
        local frame = _G[Data.GROUP_FRAMES[i]]
        if frame and frame.IsShown then
            local shownOk, shown = pcall(frame.IsShown, frame)
            if shownOk and not H.Hidden(shown) and shown then
                pcall(frame.SetAlpha, frame, 0)
            end
        end
    end
end

function H.RestoreGroupFrames()
    local party = _G.PartyFrame
    if party and party.UpdatePartyFrames then
        pcall(party.UpdatePartyFrames, party)
    end
    if type(CompactRaidFrameManager_UpdateShown) == "function" then
        pcall(CompactRaidFrameManager_UpdateShown)
    end
end

function H.ApplyGroupFrames()
    local hide = H.HidePartyRaid()
    if not hide and not State.groupFramesPending and not State.groupFramesArmed then
        return
    end
    if H.InFight() then
        State.groupFramesPending = true
        if hide then
            H.FadeGroupFrames()
        end
        return
    end
    State.groupFramesPending = false
    for i = 1, #Data.GROUP_FRAMES do
        local frame = _G[Data.GROUP_FRAMES[i]]
        if frame then
            H.HookGroupFrame(frame)
            if hide then
                if RegisterStateDriver then
                    pcall(RegisterStateDriver, frame, "visibility", "hide")
                end
                pcall(frame.SetAlpha, frame, 0)
                if frame.EnableMouse then
                    pcall(frame.EnableMouse, frame, false)
                end
                if not State.groupHiding then
                    State.groupHiding = true
                    pcall(frame.Hide, frame)
                    State.groupHiding = false
                end
                State.groupFramesArmed = true
            else
                State.groupFramesArmed = false
                if UnregisterStateDriver then
                    pcall(UnregisterStateDriver, frame, "visibility")
                end
                pcall(frame.SetAlpha, frame, 1)
                if frame.EnableMouse then
                    pcall(frame.EnableMouse, frame, true)
                end
            end
        end
    end
    if not hide then
        H.RestoreGroupFrames()
    end
end

function QOL:Print(msg)
    msg = H.PlainString(msg)
    if not msg or H.Hidden(msg) or not DEFAULT_CHAT_FRAME or not DEFAULT_CHAT_FRAME.AddMessage then
        return
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cffE5A93CXius QoL:|r " .. msg)
end

function H.ChatArgSecret(...)
    for i = 1, select("#", ...) do
        if H.Hidden(select(i, ...)) then
            return true
        end
    end
    return false
end

function QOL:Apply()
    H.DB()
    H.ApplyPresentation()
    H.ApplyGroupFrames()
    if QOL.SyncEvents then
        QOL:SyncEvents()
    end
    if self.ApplyQuestLog then
        self:ApplyQuestLog()
    end
    if self.ApplyChatHistory then
        self:ApplyChatHistory()
    end
    if self.ApplyLootVendorSettings then
        self:ApplyLootVendorSettings()
    end
    if self.ApplyTrainAllSettings then
        self:ApplyTrainAllSettings()
    end
    if self.ApplyRoleSettings then
        self:ApplyRoleSettings()
    end
end

State.hooked = false

function H.InstallHooks()
    if State.hooked then
        return
    end
    State.hooked = true
    if type(StaticPopup_Show) == "function" then
        hooksecurefunc("StaticPopup_Show", function(which)
            which = H.PlainString(which)
            if not which then
                return
            end
            if H.On("skipCinemaConfirm") and Data.SKIP_POPUPS[which] then
                H.AcceptSkipPopup(which)
            end
            if which == "DELETE_ITEM" or which == "DELETE_GOOD_ITEM" or which == "DELETE_QUEST_ITEM" then
                if C_Timer and C_Timer.After then
                    C_Timer.After(0, H.FillDeleteBox)
                else
                    H.FillDeleteBox()
                end
            end
        end)
    end
    if UIErrorsFrame and UIErrorsFrame.HookScript then
        UIErrorsFrame:HookScript("OnShow", function(self)
            if H.On("hideErrors") then
                if H.InFight() then
                    State.presentationPending = true
                    return
                end
                pcall(self.Hide, self)
            end
        end)
    end
    if TalkingHeadFrame and TalkingHeadFrame.HookScript then
        TalkingHeadFrame:HookScript("OnShow", function(self)
            if H.On("hideTalkingHead") then
                if H.InFight() then
                    State.presentationPending = true
                    return
                end
                pcall(self.Hide, self)
            end
        end)
    end
    if type(QuestLogQuests_Update) == "function" then
        hooksecurefunc("QuestLogQuests_Update", H.DecorateClassicLog)
    end
    if type(QuestLog_Update) == "function" then
        hooksecurefunc("QuestLog_Update", H.DecorateClassicLog)
    end
    local paper = _G.PaperDollFrame
    if paper and paper.HookScript then
        paper:HookScript("OnShow", H.UpdateDurability)
    end
    if type(hooksecurefunc) == "function" then
        if type(PlayerFrame_Update) == "function" then
            hooksecurefunc("PlayerFrame_Update", function()
                H.PaintName(_G.PlayerFrame, "player")
            end)
        end
        if type(TargetFrame_Update) == "function" then
            hooksecurefunc("TargetFrame_Update", function()
                H.PaintName(_G.TargetFrame, "target")
            end)
        end
        if type(FocusFrame_Update) == "function" then
            hooksecurefunc("FocusFrame_Update", function()
                H.PaintName(_G.FocusFrame, "focus")
            end)
        end
    end
end

function H.FilterEmote(_, _, message, sender, language, channel, target, _, _, _, channelName, _, _, guid)
    -- A secret chat argument must not be rewritten or passed back into Blizzard's chat history.
    if H.ChatArgSecret(message, sender, language, channel, target, channelName, guid) then
        return false
    end
    if not H.On("muteMountEmotes") then
        return false
    end
    message = H.PlainString(message)
    sender = H.PlainString(sender)
    channel = H.PlainString(channel)
    guid = H.PlainString(guid)
    if not message or H.ChatArgSecret(message, sender, channel, guid) then
        return false
    end
    local text = lower(message)
    local rawName
    if UnitName then
        local ok, value = pcall(UnitName, "player")
        if ok then
            rawName = value
        end
    end
    local mine = H.ShortName(rawName)
    local aboutMe = (mine and (H.SamePerson(sender, mine) or find(text, lower(mine), 1, true)))
    if not aboutMe then
        return false
    end
    if find(text, "mount", 1, true) or find(text, "train", 1, true) or find(text, "rears", 1, true) then
        return true
    end
    return false
end

State.qolEventFrame = CreateFrame("Frame")
Data.OPTIONAL = {
    { "QUEST_DETAIL", "autoQuest" },
    { "QUEST_PROGRESS", "autoQuest" },
    { "QUEST_COMPLETE", "autoQuest" },
    { "GOSSIP_SHOW", "autoQuest" },
    { "QUEST_GREETING", "autoQuest" },
    { "CHAT_MSG_WHISPER", "whisperInvite" },
    { "CHAT_MSG_BN_WHISPER", "whisperInvite" },
    { "GROUP_ROSTER_UPDATE", "whisperInvite" },
    { "PARTY_INVITE_REQUEST", "friendInvite" },
    { "DUEL_REQUESTED", "blockDuels" },
    { "PET_BATTLE_PVP_DUEL_REQUESTED", "blockPetDuels" },
    { "GUILD_INVITE_REQUEST", "blockGuild" },
    { "PLAYER_DEAD", "autoRelease" },
    { "CONFIRM_SUMMON", "autoSummon" },
    { "RESURRECT_REQUEST", "autoRes" },
    { "UI_ERROR_MESSAGE", "standDismount" },
    { "QUEST_LOG_UPDATE", "questLevels" },
    { "PLAYER_TARGET_CHANGED", "classNameBg" },
    { "PLAYER_FOCUS_CHANGED", "classNameBg" },
    { "UNIT_FACTION", "classNameBg" },
    { "UPDATE_INVENTORY_DURABILITY", "durability" },
    { "PLAYER_EQUIPMENT_CHANGED", "durability" },
    { "UNIT_INVENTORY_CHANGED", "durability" },
}
State.optionalOn = {}


function QOL:SyncEvents()
    local roleActive = self.GetDefaultGroupRole and self:GetDefaultGroupRole() ~= "NONE"
    for i = 1, #Data.OPTIONAL do
        local event = Data.OPTIONAL[i][1]
        local want = H.On(Data.OPTIONAL[i][2])
        if event == "GROUP_ROSTER_UPDATE" and (roleActive or H.HidePartyRaid()) then
            want = true
        end
        if want and not State.optionalOn[event] then
            if pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, event) then
                State.optionalOn[event] = true
            end
        elseif (not want) and State.optionalOn[event] then
            pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, event)
            State.optionalOn[event] = nil
        end
    end
end

pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "ADDON_LOADED")
pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "PLAYER_LOGIN")
pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "PLAYER_ENTERING_WORLD")
pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "PLAYER_REGEN_ENABLED")
State.qolEventFrame:SetScript("OnEvent", function(_, event, first, second, third, fourth)
    if State.onLootVendorEvent then
        State.onLootVendorEvent(event, first)
    end
    if State.onTrainerEvent then
        State.onTrainerEvent(event, first)
    end
    if State.onRoleEvent then
        State.onRoleEvent(event, first, second, third, fourth)
    end
    local loadedName = H.PlainString(first)
    if event == "ADDON_LOADED" and H.HidePartyRaid() then
        H.ApplyGroupFrames()
    end
    if event == "ADDON_LOADED" and loadedName == "XiusCore" then
        H.DB()
        H.InstallHooks()
        local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
        if addFilter then
            addFilter("CHAT_MSG_MONSTER_EMOTE", H.FilterEmote)
            addFilter("CHAT_MSG_EMOTE", H.FilterEmote)
        end
        QOL:Apply()
    elseif event == "PLAYER_LOGIN" then
        QOL:Apply()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if State.presentationPending or State.paintPending then
            H.ApplyPresentation()
        end
    elseif event == "QUEST_DETAIL" then
        H.TryAcceptQuest()
    elseif event == "QUEST_PROGRESS" then
        H.TryProgressQuest()
    elseif event == "QUEST_COMPLETE" then
        H.TryCompleteQuest()
    elseif event == "GOSSIP_SHOW" then
        if C_Timer and C_Timer.After then
            C_Timer.After(0, H.TryGossip)
        else
            H.TryGossip()
        end
    elseif event == "QUEST_GREETING" then
        H.TryGreeting()
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER" then
        H.TryWhisperInvite(first, second)
    elseif event == "PARTY_INVITE_REQUEST" then
        H.TryAcceptInvite(first)
    elseif event == "DUEL_REQUESTED" then
        H.DeclineIfStranger("duel", first)
    elseif event == "PET_BATTLE_PVP_DUEL_REQUESTED" then
        H.DeclineIfStranger("pet", first)
    elseif event == "GUILD_INVITE_REQUEST" then
        H.DeclineIfStranger("guild", first)
    elseif event == "PLAYER_DEAD" then
        H.TryRelease()
    elseif event == "CONFIRM_SUMMON" then
        H.TrySummon()
    elseif event == "RESURRECT_REQUEST" then
        H.TryResurrect()
    elseif event == "UI_ERROR_MESSAGE" then
        H.OnUiError(H.PlainString(second) or H.PlainString(first))
    elseif event == "GROUP_ROSTER_UPDATE" then
        H.MaybeConvertRaid()
        if H.HidePartyRaid() or State.groupFramesPending then
            H.ApplyGroupFrames()
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        H.PaintName(_G.TargetFrame, "target")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        H.PaintName(_G.FocusFrame, "focus")
    elseif event == "UNIT_FACTION" then
        local watched = H.PlainString(first)
        if watched == "target" then
            H.PaintName(_G.TargetFrame, "target")
        elseif watched == "focus" then
            H.PaintName(_G.FocusFrame, "focus")
        elseif watched == "player" then
            H.PaintName(_G.PlayerFrame, "player")
        end
    elseif event == "UPDATE_INVENTORY_DURABILITY" or event == "PLAYER_EQUIPMENT_CHANGED" then
        if H.FrameShown(_G.PaperDollFrame) then
            H.UpdateDurability()
        end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        local unit = H.PlainString(first)
        if (unit == "player" or (not H.Hidden(first) and first == nil)) and H.FrameShown(_G.PaperDollFrame) then
            H.UpdateDurability()
        end
    elseif event == "QUEST_LOG_UPDATE" then
        H.DecorateClassicLog()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if State.groupFramesPending then
            H.ApplyGroupFrames()
        end
        if State.presentationPending then
            H.ApplyPresentation()
        end
        if State.paintPending then
            State.paintPending = false
            H.PaintName(_G.PlayerFrame, "player")
            H.PaintName(_G.TargetFrame, "target")
            H.PaintName(_G.FocusFrame, "focus")
        end
    end
end)

-- Faster loot, gray selling, and repair.
do

Data.SELL_BATCH_LIMIT = 12
State.lootBusy = false
State.lastLootAt = 0
State.merchantQueued = false
State.sellingJunk = false
State.pendingCvarUpdate = false
State.seenSlots = {}

function H.OptionOn(key)
    local db = QOL:GetDB()
    return db and db[key] and true or false
end

function H.Blocked(v)
    if H.Hidden(v) then
        return true
    end
    return v and true or false
end

function H.CoinString(copper)
    return H.FormatCoinText(copper, true)
end

function H.BagSlotCount()
    local total = H.PlainNumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or H.PlainNumber(NUM_BAG_SLOTS)
    return total or 4
end

function H.ContainerSlots(bag)
    local count
    if C_Container and C_Container.GetContainerNumSlots then
        local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
        if ok then
            count = n
        end
    end
    return H.PlainNumber(count) or 0
end

function H.IsPoorQuality(quality)
    if H.Hidden(quality) or quality == nil then
        return false
    end
    if Enum and Enum.ItemQuality and Enum.ItemQuality.Poor then
        return quality == Enum.ItemQuality.Poor
    end
    return quality == 0
end

function H.ItemSellPrice(itemID, link, stackCount)
    itemID = H.PlainNumber(itemID)
    if not itemID and link then
        local plain = H.PlainString(link)
        if plain then
            itemID = tonumber(match(plain, "item:(%d+)"))
        end
    end
    if not itemID then
        return 0
    end
    local sell
    if C_Item and C_Item.GetItemInfo then
        local ok, _, _, _, _, _, _, _, _, _, _, vendorPrice = pcall(C_Item.GetItemInfo, itemID)
        if ok then
            sell = vendorPrice
        end
    end
    sell = H.PlainNumber(sell) or 0
    local count = H.PlainNumber(stackCount) or 1
    return sell * count
end

-- Zero-allocation check: returns true, stackSellPrice if the slot holds unlocked sellable poor-quality junk.
function H.CheckJunkSlot(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if not ok or H.Hidden(info) or type(info) ~= "table" then
            return false, 0
        end
        if not H.IsPoorQuality(info.quality) or H.Blocked(info.isLocked) or H.Blocked(info.hasNoValue) then
            return false, 0
        end
        return true, H.ItemSellPrice(info.itemID, info.hyperlink, info.stackCount)
    end
    return false, 0
end

function H.UseBagItem(bag, slot)
    if C_Container and C_Container.UseContainerItem then
        C_Container.UseContainerItem(bag, slot)
    end
end

function H.MerchantIsOpen()
    return H.FrameShown(MerchantFrame)
end

function H.ShouldAutoLoot()
    if not H.OptionOn("fasterLoot") then
        return false
    end
    -- Shift opens the loot window for this corpse.
    if IsModifiedClick then
        local ok, held = pcall(IsModifiedClick, "AUTOLOOTTOGGLE")
        if ok and not H.Hidden(held) and held then
            return false
        end
    end
    return true
end

function H.FastLoot()
    if State.lootBusy or not H.ShouldAutoLoot() then
        return
    end
    local now = GetTime and GetTime() or 0
    if State.lastLootAt > 0 and (now - State.lastLootAt) < 0.15 then
        return
    end
    local n = 0
    if GetNumLootItems then
        local okCount, count = pcall(GetNumLootItems)
        n = (okCount and H.PlainNumber(count)) or 0
    end
    if n <= 0 then
        return
    end
    State.lootBusy = true
    local lootedAny = false
    for i = n, 1, -1 do
        local hasItem = true
        if LootSlotHasItem then
            local ok, has = pcall(LootSlotHasItem, i)
            if ok and not H.Hidden(has) then
                hasItem = has and true or false
            end
        end
        if hasItem and GetLootSlotInfo then
            local ok, _, _, _, _, _, locked = pcall(GetLootSlotInfo, i)
            if ok and H.Blocked(locked) then
                hasItem = false
            end
        end
        if hasItem then
            if pcall(LootSlot, i) then
                lootedAny = true
            else
                break
            end
        end
    end
    if lootedAny then
        State.lastLootAt = now
    end
    State.lootBusy = false
end

function H.AutoRepair()
    if not H.OptionOn("autoRepair") then
        return
    end
    if not H.MerchantIsOpen() then
        return
    end
    if not CanMerchantRepair then
        return
    end
    local repairOk, canRepairMerchant = pcall(CanMerchantRepair)
    if not repairOk or H.Hidden(canRepairMerchant) or not canRepairMerchant then
        return
    end
    if not GetRepairAllCost or not RepairAllItems then
        return
    end

    -- One return value is the copper cost. A missing second value still means repair is allowed.
    local costOk, cost, canRepair = pcall(GetRepairAllCost)
    if not costOk then
        return
    end
    if H.Hidden(canRepair) then
        canRepair = nil
    end
    cost = H.PlainNumber(cost)
    if not cost or canRepair == false or cost <= 0 then
        return
    end

    local money = H.PlainNumber(GetMoney and GetMoney())
    if not money then
        return
    end
    local mode = "personal"
    local qol = H.DB()
    if type(qol) == "table" and qol.repairMode == "guild" then
        mode = "guild"
    end
    local remaining = cost
    local paidGuild = false
    if mode == "guild" and CanGuildBankRepair then
        local guildOk, canGuild = pcall(CanGuildBankRepair)
        if guildOk and not H.Hidden(canGuild) and canGuild then
            if pcall(RepairAllItems, true) then
                paidGuild = true
                local againOk, again = pcall(GetRepairAllCost)
                remaining = (againOk and H.PlainNumber(again)) or 0
            end
        end
    end
    if remaining > 0 then
        money = H.PlainNumber(GetMoney and GetMoney()) or money
        if money < remaining then
            if paidGuild then
                QOL:Print("Guild repair covered part of the bill. Still need " .. H.CoinString(remaining) .. ".")
            else
                QOL:Print("Not enough gold to repair (" .. H.CoinString(remaining) .. ").")
            end
            return
        end
        if pcall(RepairAllItems) then
            if paidGuild then
                QOL:Print("Guild bank repaired what it could. Personal gold paid " .. H.CoinString(remaining) .. ".")
            else
                QOL:Print("Repaired for " .. H.CoinString(remaining) .. ".")
            end
        end
        return
    end
    if paidGuild then
        QOL:Print("Repaired from the guild bank for " .. H.CoinString(cost) .. ".")
    end
end

function H.SellJunkAndRepair()
    if State.sellingJunk or not H.MerchantIsOpen() then
        return
    end
    if not H.OptionOn("autoSellJunk") then
        H.AutoRepair()
        return
    end

    State.sellingJunk = true
    wipe(State.seenSlots)
    local totalSold = 0
    local totalValue = 0

    local function SellBatch(pass)
        if not H.MerchantIsOpen() or (H.InFight()) then
            State.sellingJunk = false
            if totalSold > 0 then
                QOL:Print(format("Sold %d junk item%s for %s.", totalSold, totalSold == 1 and "" or "s", H.CoinString(totalValue)))
            end
            return
        end

        local batchSold = 0
        local moreRemain = false
        local cache = H.Inventory()
        local snap = cache and cache.Refresh and cache:Refresh()
        local rows = snap and snap.bags
        if rows then
            for i = 1, #rows do
                local row = rows[i]
                local slotKey = (row.bag or 0) * 100 + (row.slot or 0)
                if not State.seenSlots[slotKey] and H.IsPoorQuality(row.quality) and not row.locked and not row.noValue then
                    if batchSold < Data.SELL_BATCH_LIMIT then
                        State.seenSlots[slotKey] = true
                        if pcall(H.UseBagItem, row.bag, row.slot) then
                            batchSold = batchSold + 1
                            totalSold = totalSold + 1
                            totalValue = totalValue + H.ItemSellPrice(row.itemID, row.link, row.count)
                        end
                    else
                        moreRemain = true
                        break
                    end
                end
            end
        else
            local lastBag = H.BagSlotCount()
            for bag = 0, lastBag do
                local slots = H.ContainerSlots(bag)
                for slot = 1, slots do
                    local slotKey = bag * 100 + slot
                    if not State.seenSlots[slotKey] then
                        local isJunk, price = H.CheckJunkSlot(bag, slot)
                        if isJunk then
                            if batchSold < Data.SELL_BATCH_LIMIT then
                                State.seenSlots[slotKey] = true
                                if pcall(H.UseBagItem, bag, slot) then
                                    batchSold = batchSold + 1
                                    totalSold = totalSold + 1
                                    totalValue = totalValue + price
                                end
                            else
                                moreRemain = true
                                break
                            end
                        end
                    end
                end
                if moreRemain then
                    break
                end
            end
        end

        if moreRemain and pass < 15 and C_Timer and C_Timer.After then
            C_Timer.After(0.18, function()
                SellBatch(pass + 1)
            end)
            return
        end

        State.sellingJunk = false
        if totalSold > 0 then
            QOL:Print(format("Sold %d junk item%s for %s.", totalSold, totalSold == 1 and "" or "s", H.CoinString(totalValue)))
            if C_Timer and C_Timer.After then
                C_Timer.After(0.15, H.AutoRepair)
            else
                H.AutoRepair()
            end
        else
            H.AutoRepair()
        end
    end

    SellBatch(1)
end

function H.HandleMerchantVisit()
    State.merchantQueued = false
    if IsShiftKeyDown and IsShiftKeyDown() then
        return
    end
    if H.ShopBlocked() then
        return
    end
    if H.InFight() then
        State.merchantQueued = true
        return
    end
    if not H.MerchantIsOpen() then
        return
    end
    -- Sell first so junk gold can help pay for repairs.
    H.SellJunkAndRepair()
end

State.merchantEvents = false
State.lootEvents = false

function H.SyncMerchantEvents()
    local want = H.OptionOn("autoRepair") or H.OptionOn("autoSellJunk")
    if want == State.merchantEvents then
        return
    end
    State.merchantEvents = want
    if want then
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_SHOW")
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
    else
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_SHOW")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
    end
end

function H.SyncLootEvents()
    local want = H.OptionOn("fasterLoot")
    if want == State.lootEvents then
        return
    end
    State.lootEvents = want
    if want then
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "LOOT_READY")
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "LOOT_OPENED")
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "LOOT_CLOSED")
    else
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "LOOT_READY")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "LOOT_OPENED")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "LOOT_CLOSED")
    end
end

function QOL:ApplyLootVendorSettings(key)
    if not self.db then
        return
    end
    H.SyncMerchantEvents()
    H.SyncLootEvents()
    local setCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    if (key == "fasterLoot" or (key == nil and self.db.fasterLoot)) and setCVar then
        if H.InFight() then
            State.pendingCvarUpdate = true
            return
        end
        State.pendingCvarUpdate = false
        local desired = self.db.fasterLoot and "1" or "0"
        local current
        if getCVar then
            local ok, val = pcall(getCVar, "autoLootDefault")
            if ok and not H.Hidden(val) then
                current = val
            end
        end
        if current ~= desired then
            pcall(setCVar, "autoLootDefault", desired)
        end
    end
end

State.onLootVendorEvent = function(event)
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        H.FastLoot()
    elseif event == "LOOT_CLOSED" then
        State.lastLootAt = 0
        State.lootBusy = false
    elseif event == "MERCHANT_SHOW" then
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, H.HandleMerchantVisit)
        else
            H.HandleMerchantVisit()
        end
    elseif event == "MERCHANT_CLOSED" then
        State.merchantQueued = false
        State.sellingJunk = false
    elseif event == "PLAYER_REGEN_ENABLED" then
        if State.pendingCvarUpdate and QOL.ApplyLootVendorSettings then
            QOL:ApplyLootVendorSettings("fasterLoot")
        end
        if State.merchantQueued then
            H.HandleMerchantVisit()
        end
    end
end

H.SyncMerchantEvents()
H.SyncLootEvents()

end

-- Train All button.
do

State.training = false

function H.TrainOptionOn()
    local db = QOL:GetDB()
    return db and db.trainAllButton and true or false
end

function H.TrainerParent()
    return _G.ClassTrainerFrame or _G.TradeSkillTrainerFrame
end

function H.TrainButtonAnchor()
    return _G.ClassTrainerTrainButton
        or (_G.ClassTrainerFrame and _G.ClassTrainerFrame.TrainButton)
        or (_G.TradeSkillTrainerFrame and _G.TradeSkillTrainerFrame.TrainButton)
end

function H.ServiceInfo(index)
    if not GetTrainerServiceInfo then
        return nil
    end
    local ok, name, rank, category, expanded = pcall(GetTrainerServiceInfo, index)
    if not ok then
        return nil
    end
    return name, rank, category, expanded
end

function H.ServiceCategory(...)
    local n = select("#", ...)
    for i = 1, n do
        local value = select(i, ...)
        if not H.Hidden(value) then
            if value == "available" or value == "unavailable" or value == "used" or value == "header" then
                return value
            end
        end
    end
    return nil
end

function H.ServiceCost(index)
    if not GetTrainerServiceCost then
        return nil
    end
    local ok, cost = pcall(GetTrainerServiceCost, index)
    if not ok then
        return nil
    end
    return H.PlainNumber(cost)
end

function H.ServiceLevelReq(index)
    if not GetTrainerServiceLevelReq then
        return nil
    end
    local ok, req = pcall(GetTrainerServiceLevelReq, index)
    if not ok then
        return nil
    end
    return H.PlainNumber(req)
end

function H.MeetsLevelReq(index)
    local req = H.ServiceLevelReq(index)
    if not req then
        return true
    end
    local level = H.PlainNumber(UnitLevel and UnitLevel("player"))
    if not level then
        return true
    end
    return level >= req
end

function H.MeetsSkillReq(index)
    if not GetTrainerServiceSkillReq then
        return true
    end
    local ok, skillName, _, hasReq = pcall(GetTrainerServiceSkillReq, index)
    if not ok or H.Hidden(skillName) or H.Hidden(hasReq) then
        return true
    end
    if not skillName then
        return true
    end
    if hasReq == false then
        return false
    end
    return true
end

function H.MeetsAbilityReq(index)
    if not GetTrainerServiceAbilityReq then
        return true
    end
    for reqIndex = 1, 8 do
        local ok, abilityName, hasReq = pcall(GetTrainerServiceAbilityReq, index, reqIndex)
        if not ok or H.Hidden(abilityName) or H.Hidden(hasReq) then
            break
        end
        if not abilityName then
            break
        end
        if hasReq == false then
            return false
        end
    end
    return true
end

function H.ServiceSpellID(index)
    if not GetTrainerServiceItemLink then
        return nil
    end
    local ok, link = pcall(GetTrainerServiceItemLink, index)
    local plain = ok and H.PlainString(link) or nil
    if not plain then
        return nil
    end
    return tonumber(match(plain, "spell:(%d+)"))
end

function H.AlreadyKnown(index)
    local spellID = H.ServiceSpellID(index)
    if not spellID then
        return false
    end
    if C_SpellBook and C_SpellBook.IsSpellInSpellBook then
        local ok, known = pcall(C_SpellBook.IsSpellInSpellBook, spellID)
        if ok and not H.Hidden(known) and known then
            return true
        end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and not H.Hidden(known) and known then
            return true
        end
    end
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and not H.Hidden(known) and known then
            return true
        end
    end
    if IsSpellKnown then
        local ok, known = pcall(IsSpellKnown, spellID)
        if ok and not H.Hidden(known) and known then
            return true
        end
    end
    return false
end

-- Only skills the trainer would actually let you buy (green / trainable).
-- Red rows are unavailable (level, missing form, missing previous rank, etc.).
function H.CanTrainService(index)
    local name, rank, category, expanded = H.ServiceInfo(index)
    name = H.PlainString(name)
    if not name then
        return false
    end
    category = H.ServiceCategory(name, rank, category, expanded)
    -- Red rows are "unavailable". Only the green trainable category counts.
    if category ~= "available" then
        return false
    end
    if H.AlreadyKnown(index) then
        return false
    end
    if not H.MeetsLevelReq(index) then
        return false
    end
    if not H.MeetsSkillReq(index) then
        return false
    end
    if not H.MeetsAbilityReq(index) then
        return false
    end
    return true
end

function H.ServiceKey(index)
    local name, rank = H.ServiceInfo(index)
    name = H.PlainString(name)
    if not name then
        return nil
    end
    local spellID = H.ServiceSpellID(index)
    if spellID then
        return "id:" .. tostring(spellID)
    end
    rank = H.PlainString(rank) or ""
    local req = H.ServiceLevelReq(index) or 0
    local cost = H.ServiceCost(index) or 0
    return format("%s|%s|%d|%d", name, rank, req, cost)
end

function H.NumTrainerServices()
    if not GetNumTrainerServices then
        return 0
    end
    local ok, n = pcall(GetNumTrainerServices)
    if not ok then
        return 0
    end
    return H.PlainNumber(n) or 0
end

function H.HasUnavailableServices()
    local n = H.NumTrainerServices()
    for i = 1, n do
        local name, rank, category, expanded = H.ServiceInfo(i)
        if H.PlainString(name) and H.ServiceCategory(name, rank, category, expanded) == "unavailable" then
            return true
        end
    end
    return false
end

function H.CountAvailable()
    local n = H.NumTrainerServices()
    local available = 0
    local affordable = 0
    local money = H.PlainNumber(GetMoney and GetMoney())
    for i = 1, n do
        if H.CanTrainService(i) then
            available = available + 1
            local cost = H.ServiceCost(i)
            if money and cost and cost <= money then
                affordable = affordable + 1
            end
        end
    end
    return available, affordable
end

function H.TrainAvailablePass(attempted)
    if not BuyTrainerService then
        return 0
    end
    local money = H.PlainNumber(GetMoney and GetMoney())
    if not money then
        return 0
    end
    local bought = 0
    local n = H.NumTrainerServices()
    for i = n, 1, -1 do
        if H.CanTrainService(i) then
            local key = H.ServiceKey(i)
            if not (key and attempted[key]) then
                local cost = H.ServiceCost(i)
                if cost and cost <= money then
                    if key then
                        attempted[key] = true
                    end
                    if pcall(BuyTrainerService, i) then
                        money = money - cost
                        bought = bought + 1
                    end
                end
            end
        end
    end
    return bought
end

function H.FinishTraining(total)
    State.training = false
    if total > 0 then
        QOL:Print(format("Trained %d skill%s.", total, total == 1 and "" or "s"))
    else
        local available = H.CountAvailable()
        if available > 0 then
            QOL:Print("Nothing you can afford right now.")
        else
            QOL:Print("Nothing available to train.")
        end
    end
    QOL:RefreshTrainAllButton()
end

function H.TrainAll()
    if State.training then
        return
    end
    if H.InFight() then
        QOL:Print("Cannot train during combat.")
        return
    end
    if not H.PlainNumber(GetMoney and GetMoney()) then
        QOL:Print("Cannot read your gold right now.")
        return
    end
    State.training = true
    QOL:RefreshTrainAllButton()
    local total = 0
    local attempted = {}
    local emptyPolls = 0

    local function Step(pass)
        local parent = H.TrainerParent()
        if not H.FrameShown(parent) or (H.InFight()) then
            H.FinishTraining(total)
            return
        end
        local bought = H.TrainAvailablePass(attempted)
        total = total + bought
        if bought > 0 then
            emptyPolls = 0
        else
            emptyPolls = emptyPolls + 1
        end
        -- Stop immediately if nothing was bought on the first pass, or if no locked
        -- rows exist that could unlock after server confirmation, or after waiting ~0.6s.
        if pass >= 30 or (total == 0 and bought == 0) or emptyPolls >= 4 or (bought == 0 and not H.HasUnavailableServices()) then
            H.FinishTraining(total)
            return
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                Step(pass + 1)
            end)
        else
            H.FinishTraining(total)
        end
    end
    Step(1)
end

State.trainPending = false
State.trainerParentHooked = {}

function H.PlaceButton(parent)
    if not State.trainBtn then
        return
    end
    if H.InFight() then
        State.trainPending = true
        return
    end
    State.trainBtn:SetParent(parent)
    State.trainBtn:ClearAllPoints()
    local anchor = H.TrainButtonAnchor()
    if anchor then
        State.trainBtn:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
    else
        State.trainBtn:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 14, 78)
    end
    State.trainBtn:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 10)
end

function H.EnsureButton()
    local parent = H.TrainerParent()
    if not parent then
        return
    end
    if not State.trainerParentHooked[parent] and parent.HookScript then
        State.trainerParentHooked[parent] = true
        parent:HookScript("OnShow", function()
            QOL:RefreshTrainAllButton()
        end)
    end
    if State.trainBtn then
        H.PlaceButton(parent)
        return
    end
    State.trainBtn = CreateFrame("Button", "XiusQoLTrainAllButton", parent, "UIPanelButtonTemplate")
    State.trainBtn:SetSize(88, 22)
    State.trainBtn:SetText("Train All")
    State.trainBtn:SetScript("OnClick", H.TrainAll)
    State.trainBtn:SetScript("OnEnter", function(self)
        if QOL.ShowTooltip then
            QOL:ShowTooltip(self, "Train All", "Learns every available class or profession skill you can afford.")
        end
    end)
    State.trainBtn:SetScript("OnLeave", function()
        if QOL.HideTooltip then
            QOL:HideTooltip()
        end
    end)
    H.PlaceButton(parent)
end

State.trainerHot = false
State.trainerMoneyHot = false
Data.TRAINER_HOT = { "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED" }

function H.SetTrainerMoneyWatch(want)
    if want == State.trainerMoneyHot then
        return
    end
    State.trainerMoneyHot = want
    if want then
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "PLAYER_MONEY")
    else
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "PLAYER_MONEY")
    end
end

function QOL:RefreshTrainAllButton()
    if H.InFight() then
        State.trainPending = true
        return
    end
    State.trainPending = false
    H.EnsureButton()
    if not State.trainBtn then
        return
    end
    if not H.TrainOptionOn() then
        State.trainBtn:Hide()
        H.SetTrainerMoneyWatch(false)
        return
    end
    local parent = H.TrainerParent()
    if not H.FrameShown(parent) then
        State.trainBtn:Hide()
        H.SetTrainerMoneyWatch(false)
        return
    end
    H.SetTrainerMoneyWatch(true)
    State.trainBtn:Show()
    if State.training then
        State.trainBtn:Disable()
        return
    end
    local _, affordable = H.CountAvailable()
    if affordable > 0 then
        State.trainBtn:Enable()
    else
        State.trainBtn:Disable()
    end
end

function H.SyncTrainerEvents()
    local want = H.TrainOptionOn()
    if want == State.trainerHot then
        return
    end
    State.trainerHot = want
    for i = 1, #Data.TRAINER_HOT do
        if want then
            pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, Data.TRAINER_HOT[i])
        else
            pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, Data.TRAINER_HOT[i])
        end
    end
    if not want then
        H.SetTrainerMoneyWatch(false)
    end
end

function QOL:ApplyTrainAllSettings()
    H.SyncTrainerEvents()
    self:RefreshTrainAllButton()
end

State.onTrainerEvent = function(event, name)
    if event == "ADDON_LOADED" then
        if H.PlainString(name) == "Blizzard_TrainerUI" then
            H.EnsureButton()
            QOL:RefreshTrainAllButton()
        end
    elseif event == "TRAINER_SHOW" then
        H.EnsureButton()
        QOL:RefreshTrainAllButton()
    elseif event == "TRAINER_UPDATE" or event == "PLAYER_MONEY" then
        if not State.training then
            QOL:RefreshTrainAllButton()
        end
    elseif event == "TRAINER_CLOSED" then
        State.training = false
        H.SetTrainerMoneyWatch(false)
        if H.InFight() then
            State.trainPending = true
        elseif State.trainBtn then
            State.trainBtn:Hide()
        end
    elseif event == "PLAYER_REGEN_ENABLED" and State.trainPending then
        QOL:RefreshTrainAllButton()
    end
end

H.SyncTrainerEvents()

end

-- Persistent Default Group Role.
do

Data.VALID_ROLES = {
    NONE = true,
    TANK = true,
    HEALER = true,
    DAMAGER = true,
}

Data.ROLE_EVENTS = {
    "GROUP_JOINED",
    "ROLE_CHANGED_INFORM",
    "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_SPECIALIZATION_CHANGED",
}

State.roleEventsOn = false
State.rolePending = false
State.roleTimerPending = false
State.applyingDefaultRole = false
State.manualOverride = false
State.wasInGroup = false
State.retryCount = 0
State.retryWindowAt = 0
State.roleHooked = false

function H.IsForeverRealm(realm)
    realm = H.PlainString(realm)
    if realm and find(realm, "^CAMWOW") ~= nil then
        return true
    end
    if WOW_PROJECT_ID == 16001 then
        return true
    end
    return false
end

function H.PlayerRoleKey()
    local name
    if UnitName then
        local ok, n = pcall(UnitName, "player")
        if ok then
            name = H.PlainString(n)
        end
    end
    if not name or name == "Unknown" then
        return nil
    end
    local realm
    if GetRealmName then
        local ok, r = pcall(GetRealmName)
        if ok then
            realm = H.PlainString(r)
        end
    end
    local guid
    if UnitGUID then
        local ok, g = pcall(UnitGUID, "player")
        if ok then
            guid = H.PlainString(g)
        end
    end
    if H.IsForeverRealm(realm) then
        return guid or name
    end
    if realm then
        return name .. "-" .. realm
    end
    return guid or name
end

function H.InGroupNow()
    if IsInGroup then
        local ok, grouped = pcall(IsInGroup)
        if ok and not H.Hidden(grouped) then
            return grouped and true or false
        end
    end
    if GetNumGroupMembers then
        local ok, count = pcall(GetNumGroupMembers)
        local n = ok and H.PlainNumber(count) or 0
        return n > 0
    end
    return false
end

function H.AssignedPlayerRole()
    if not UnitGroupRolesAssigned then
        return nil
    end
    local ok, assigned = pcall(UnitGroupRolesAssigned, "player")
    if not ok then
        return nil
    end
    return H.PlainString(assigned)
end

function QOL:GetDefaultGroupRole()
    if type(XiusUICharDB) == "table" and Data.VALID_ROLES[XiusUICharDB.defaultGroupRole] then
        return XiusUICharDB.defaultGroupRole
    end
    local key = H.PlayerRoleKey()
    if key then
        local core = XiusUI.CoreDB and XiusUI:CoreDB() or XiusCoreDB
        local saved = type(core) == "table" and type(core.charRoles) == "table" and core.charRoles[key] or nil
        if not Data.VALID_ROLES[saved] and type(XiusUIDB) == "table" and type(XiusUIDB.charRoles) == "table" then
            saved = XiusUIDB.charRoles[key]
        end
        if Data.VALID_ROLES[saved] then
            if type(XiusUICharDB) == "table" then
                XiusUICharDB.defaultGroupRole = saved
            end
            return saved
        end
    end
    return "NONE"
end

function H.InstallRoleHook()
    if State.roleHooked or type(UnitSetRole) ~= "function" or type(hooksecurefunc) ~= "function" then
        return
    end
    State.roleHooked = true
    hooksecurefunc("UnitSetRole", function(unit, newRole)
        if State.applyingDefaultRole then
            return
        end
        local unitText = H.PlainString(unit)
        local roleText = H.PlainString(newRole)
        if not unitText or not roleText then
            return
        end
        unit, newRole = unitText, roleText
        local isPlayer = (unit == "player")
        if not isPlayer and UnitIsUnit then
            local ok, same = pcall(UnitIsUnit, unit, "player")
            if ok and not H.Hidden(same) and same then
                isPlayer = true
            end
        end
        if not isPlayer then
            return
        end
        local configured = QOL:GetDefaultGroupRole()
        if configured ~= "NONE" and Data.VALID_ROLES[newRole] and newRole ~= configured then
            State.manualOverride = true
            State.rolePending = false
        end
    end)
end

function H.ApplyDefaultRole(force)
    local role = QOL:GetDefaultGroupRole()
    if role == "NONE" or type(UnitSetRole) ~= "function" then
        State.rolePending = false
        return
    end
    if State.manualOverride and not force then
        return
    end
    if not H.InGroupNow() then
        State.rolePending = false
        return
    end
    if H.InFight() then
        State.rolePending = true
        return
    end
    State.rolePending = false
    if H.AssignedPlayerRole() == role then
        State.retryCount = 0
        return
    end
    local now = GetTime and GetTime() or 0
    if (now - State.retryWindowAt) > 5 then
        State.retryWindowAt = now
        State.retryCount = 0
    end
    if not force and State.retryCount >= 3 then
        return
    end
    State.retryCount = State.retryCount + 1
    State.applyingDefaultRole = true
    pcall(UnitSetRole, "player", role)
    State.applyingDefaultRole = false
end

function H.QueueApplyRole(delay, force)
    if QOL:GetDefaultGroupRole() == "NONE" then
        return
    end
    if State.manualOverride and not force then
        return
    end
    if force then
        State.manualOverride = false
        State.retryCount = 0
    end
    if not (C_Timer and C_Timer.After) then
        H.ApplyDefaultRole(force)
        return
    end
    if State.roleTimerPending and not force then
        return
    end
    State.roleTimerPending = true
    C_Timer.After(delay or 0.2, function()
        State.roleTimerPending = false
        H.ApplyDefaultRole(force)
    end)
end

function H.SyncRoleEvents()
    local want = QOL:GetDefaultGroupRole() ~= "NONE"
    if want then
        H.InstallRoleHook()
    end
    if want ~= State.roleEventsOn then
        State.roleEventsOn = want
        for i = 1, #Data.ROLE_EVENTS do
            if want then
                pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, Data.ROLE_EVENTS[i])
            else
                pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, Data.ROLE_EVENTS[i])
            end
        end
    end
    if QOL.SyncEvents then
        QOL:SyncEvents()
    end
end

function QOL:SetDefaultGroupRole(role)
    if not Data.VALID_ROLES[role] then
        role = "NONE"
    end
    if type(XiusUICharDB) ~= "table" then
        XiusUICharDB = {}
    end
    XiusUICharDB.defaultGroupRole = role
    local key = H.PlayerRoleKey()
    if key then
        local core = XiusUI.CoreDB and XiusUI:CoreDB() or XiusCoreDB
        if type(core) == "table" then
            if type(core.charRoles) ~= "table" then
                core.charRoles = {}
            end
            core.charRoles[key] = role
        end
        if type(XiusUIDB) == "table" then
            if type(XiusUIDB.charRoles) ~= "table" then
                XiusUIDB.charRoles = {}
            end
            XiusUIDB.charRoles[key] = role
        end
    end
    State.manualOverride = false
    State.retryCount = 0
    H.SyncRoleEvents()
    if role ~= "NONE" then
        H.ApplyDefaultRole(true)
    else
        State.rolePending = false
    end
end

function QOL:ApplyRoleSettings()
    H.SyncRoleEvents()
    if self:GetDefaultGroupRole() ~= "NONE" then
        H.ApplyDefaultRole(false)
    end
end

State.onRoleEvent = function(event, first, _, _, fourth)
    if QOL:GetDefaultGroupRole() == "NONE" then
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        State.wasInGroup = H.InGroupNow()
        State.retryCount = 0
        if State.wasInGroup then
            H.QueueApplyRole(0.2, false)
        end
    elseif event == "GROUP_JOINED" then
        State.wasInGroup = true
        State.manualOverride = false
        State.retryCount = 0
        H.QueueApplyRole(0.2, false)
    elseif event == "GROUP_ROSTER_UPDATE" then
        local grouped = H.InGroupNow()
        if not grouped then
            State.wasInGroup = false
            State.manualOverride = false
            State.rolePending = false
            State.retryCount = 0
        elseif not State.wasInGroup then
            State.wasInGroup = true
            State.manualOverride = false
            State.retryCount = 0
            H.QueueApplyRole(0.2, false)
        elseif not State.manualOverride and H.AssignedPlayerRole() ~= QOL:GetDefaultGroupRole() then
            H.QueueApplyRole(0.2, false)
        end
    elseif event == "ROLE_CHANGED_INFORM" then
        if State.manualOverride then
            return
        end
        local playerName
        if UnitName then
            local ok, value = pcall(UnitName, "player")
            if ok then
                playerName = H.PlainString(value)
            end
        end
        if not playerName or H.Hidden(first) or not H.SamePerson(first, playerName) then
            return
        end
        local newRole = H.PlainString(fourth)
        local targetRole = QOL:GetDefaultGroupRole()
        if newRole ~= targetRole and (newRole == "DAMAGER" or newRole == "NONE" or newRole == nil) then
            H.QueueApplyRole(0.2, false)
        end
    elseif event == "ACTIVE_TALENT_GROUP_CHANGED" then
        H.QueueApplyRole(0.2, true)
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        if not H.Hidden(first) and (first == nil or H.PlainString(first) == "player") then
            H.QueueApplyRole(0.2, true)
        end
    elseif event == "PLAYER_REGEN_ENABLED" and State.rolePending then
        H.ApplyDefaultRole(false)
    end
end

H.SyncRoleEvents()

end
