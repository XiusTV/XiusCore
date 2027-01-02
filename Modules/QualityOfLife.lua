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
local min = math.min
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

---@secret-guard value is-secret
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
    whisperInviteFriendsGuild = false,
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
    hideObjectives = false,
    muteMountEmotes = false,
    classNameBg = false,
    durability = true,
    questLogCollapse = true,
    saveChatHistory = true,
    chatCopyButton = true,
    chatHistoryArrows = true,
    fasterLoot = false,
    autoSellJunk = false,
    sellUnusedMats = false,
    sellOtherClassReagents = false,
    sellUnusableGear = false,
    sellOutleveledConsumables = false,
    sellOutleveledWhiteGear = false,
    keepUncollectedAppearances = true,
    sellValueThreshold = 10000,
    autoRepair = false,
    vendorSearchEnabled = true,
    trainAllButton = true,
    hideBlizzardPartyRaid = false,
    pvpAfkWarning = true,
    pvpAfkSound = false,
    squareMinimap = false,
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
        local src = _G.XiusXPRepTrackerDB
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
    -- Battle.net friends (character names + account names for BN whispers).
    if C_BattleNet and C_BattleNet.GetNumFriends and C_BattleNet.GetFriendAccountInfo then
        local okN, count = pcall(C_BattleNet.GetNumFriends)
        count = okN and tonumber(count) or 0
        for i = 1, count do
            local okI, account = pcall(C_BattleNet.GetFriendAccountInfo, i)
            if okI and type(account) == "table" then
                if account.accountName then
                    H.RememberPerson(account.accountName)
                end
                local game = account.gameAccountInfo
                if type(game) == "table" and game.characterName then
                    H.RememberPerson(game.characterName)
                end
            end
        end
    elseif BNGetNumFriends and BNGetFriendInfo then
        local okN, count = pcall(BNGetNumFriends)
        count = okN and tonumber(count) or 0
        for i = 1, count do
            local okI, _, accountName = pcall(BNGetFriendInfo, i)
            if okI then
                H.RememberPerson(accountName)
            end
            if BNGetNumFriendGameAccounts and BNGetFriendGameAccountInfo then
                local okG, games = pcall(BNGetNumFriendGameAccounts, i)
                games = okG and tonumber(games) or 0
                for g = 1, games do
                    local okC, _, characterName = pcall(BNGetFriendGameAccountInfo, i, g)
                    if okC then
                        H.RememberPerson(characterName)
                    end
                end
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

function H.FreeNormalBagSlots()
    if not (C_Container and C_Container.GetContainerNumFreeSlots) then
        return nil
    end
    local free = 0
    local lastBag = (H.BagSlotCount and H.BagSlotCount()) or 4
    for bag = 0, lastBag do
        local ok, n, bagType = pcall(C_Container.GetContainerNumFreeSlots, bag)
        if ok then
            local count = H.PlainNumber(n)
            local kind = H.PlainNumber(bagType) or 0
            if count and kind == 0 then
                free = free + count
            end
        end
    end
    return free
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
    local fixedRewards = 0
    if GetNumQuestRewards then
        local okR, rCount = pcall(GetNumQuestRewards)
        fixedRewards = okR and tonumber(rCount) or 0
    end
    local neededSlots = fixedRewards + (choices == 1 and 1 or 0)
    if neededSlots > 0 then
        local freeSlots = H.FreeNormalBagSlots()
        if freeSlots ~= nil and freeSlots < neededSlots then
            H.Note("Bags are full — free a slot to turn in this quest.")
            return
        end
    end
    if choices == 1 then
        pcall(GetQuestReward, 1)
    else
        pcall(GetQuestReward)
    end
end

function H.IsSafeFrame(frame)
    if H.Hidden(frame) or type(frame) ~= "table" then
        return false
    end
    if type(frame.IsForbidden) == "function" then
        local ok, forb = pcall(frame.IsForbidden, frame)
        if not ok or H.Hidden(forb) or forb then
            return false
        end
    end
    return true
end

function H.SelectModernQuest(kind, info)
    if not C_GossipInfo or H.Hidden(info) or type(info) ~= "table" then
        return false
    end
    local id = H.PlainNumber(info.questID or info.questId)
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
        options = (okO and not H.Hidden(options) and type(options) == "table") and options or {}
        available = (okA and not H.Hidden(available) and type(available) == "table") and available or {}
        active = (okC and not H.Hidden(active) and type(active) == "table") and active or {}
        if #options > 0 then
            return
        end
        if #available + #active ~= 1 then
            return
        end
        if #active == 1 then
            local q = active[1]
            if not H.Hidden(q) and type(q) == "table" and not H.Hidden(q.isComplete) and q.isComplete == false then
                return
            end
            H.SelectModernQuest("active", q)
        else
            H.SelectModernQuest("available", available[1])
        end
        return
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
    if H.On("whisperInviteFriendsGuild") and not H.IsFriendOrGuild(sender) then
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
    if questID and XiusCore and XiusCore.UseService then
        local qc = XiusCore:UseService("QuestCache")
        local cached = qc and qc.GetByID and qc:GetByID(questID)
        if cached and cached.level and cached.level > 0 then
            return cached.level
        end
    end
    if questID and C_QuestLog and C_QuestLog.GetQuestDifficultyLevel then
        local ok, level = pcall(C_QuestLog.GetQuestDifficultyLevel, questID)
        level = ok and H.PlainNumber(level) or nil
        if level and level > 0 then
            return level
        end
    end
    if index and C_QuestLog and C_QuestLog.GetInfo then
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        if ok and not H.Hidden(info) and type(info) == "table" and not H.Hidden(info.isHeader) and not info.isHeader then
            return H.PlainNumber(info.level or info.difficultyLevel)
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
    if frame.UnitFrame then
        frame = frame.UnitFrame
    end
    local content = frame.TargetFrameContent or frame.PlayerFrameContent
    local main = content and (content.TargetFrameContentMain or content.PlayerFrameContentMain)
    if main and main.HealthBar then
        return main.HealthBar
    end
    if main and main.HealthBarArea and main.HealthBarArea.HealthBar then
        return main.HealthBarArea.HealthBar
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
    if frame.UnitFrame then
        frame = frame.UnitFrame
    end
    local content = frame.TargetFrameContent or frame.PlayerFrameContent
    local main = content and (content.TargetFrameContentMain or content.PlayerFrameContentMain)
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

function H.PushNameRegion(into, region)
    if not region or not region.SetAlpha then
        return
    end
    for i = 1, #into do
        if into[i] == region then
            return
        end
    end
    into[#into + 1] = region
end

function H.CollectStockNameBgs(frame, unit, into)
    wipe(into)
    if unit == "target" then
        H.PushNameRegion(into, _G.TargetFrameNameBackground)
    elseif unit == "focus" then
        H.PushNameRegion(into, _G.FocusFrameNameBackground)
    elseif unit == "player" then
        H.PushNameRegion(into, _G.PlayerFrameNameBackground)
    end
    if not frame then
        return
    end
    local unitFrame = frame.UnitFrame or frame
    H.PushNameRegion(into, unitFrame.ReputationColor)
    H.PushNameRegion(into, unitFrame.NameBackground)
    local content = unitFrame.TargetFrameContent or unitFrame.PlayerFrameContent
    local main = content and (content.TargetFrameContentMain or content.PlayerFrameContentMain)
    if main then
        H.PushNameRegion(into, main.ReputationColor)
        H.PushNameRegion(into, main.NameBackground)
        local nested = main.HealthBarsContainer
        if nested then
            H.PushNameRegion(into, nested.NameBackground)
            H.PushNameRegion(into, nested.ReputationColor)
        end
    end
    local bars = unitFrame.HealthBarsContainer
    if bars then
        H.PushNameRegion(into, bars.NameBackground)
        H.PushNameRegion(into, bars.ReputationColor)
    end
end

function H.DimStockNamePlate(frame, unit, hidden)
    local into = State.stockNameList
    if not into then
        into = {}
        State.stockNameList = into
    end
    H.CollectStockNameBgs(frame, unit, into)
    if not State.stockHidden then
        State.stockHidden = {}
    end
    for i = 1, #into do
        local region = into[i]
        if hidden then
            State.stockHidden[region] = true
            pcall(region.SetAlpha, region, 0)
            if region.Hide then
                pcall(region.Hide, region)
            end
        elseif State.stockHidden[region] then
            State.stockHidden[region] = nil
            pcall(region.SetAlpha, region, 1)
            if region.Show then
                pcall(region.Show, region)
            end
        end
    end
end

function H.MakeNameTexture(frame, subLayer)
    if not frame or not frame.CreateTexture then
        return nil
    end
    local tex
    local ok = pcall(function()
        tex = frame:CreateTexture(nil, "ARTWORK", nil, subLayer)
    end)
    if not ok or not tex then
        tex = frame:CreateTexture(nil, "ARTWORK")
    end
    if tex and tex.SetDrawLayer then
        pcall(tex.SetDrawLayer, tex, "ARTWORK", subLayer)
    end
    if tex and tex.SetBlendMode then
        pcall(tex.SetBlendMode, tex, "BLEND")
    end
    -- Snap to the pixel grid so the top edge cannot land between pixels.
    if tex and tex.SetSnapToPixelGrid then
        pcall(tex.SetSnapToPixelGrid, tex, true)
    end
    if tex and tex.SetTexelSnappingBias then
        pcall(tex.SetTexelSnappingBias, tex, 0)
    end
    H.FlushNameTex(tex)
    return tex
end

function H.FlushNameTex(tex)
    if not tex or not tex.SetTexCoord then
        return
    end
    -- Full texel. WHITE8X8 has no atlas padding, so 0,1 covers the solid white pixel.
    pcall(tex.SetTexCoord, tex, 0, 1, 0, 1)
end

function H.EnsureNamePlate(frame, unit)
    local plate = State.namePlates[unit]
    if plate and plate.GetObjectType then
        plate = { gradient = plate }
        State.namePlates[unit] = plate
    end
    if not plate then
        plate = {}
        State.namePlates[unit] = plate
    end
    local unitFrame = frame and (frame.UnitFrame or frame)
    local content = unitFrame and (unitFrame.TargetFrameContent or unitFrame.PlayerFrameContent)
    local main = content and (content.TargetFrameContentMain or content.PlayerFrameContentMain)
    local parent = (main and main.CreateTexture and main) or unitFrame
    if parent and parent.CreateTexture then
        if not plate.back then
            plate.back = H.MakeNameTexture(parent, 1)
        end
        if not plate.gradient then
            plate.gradient = H.MakeNameTexture(parent, 2)
        end
    end
    return plate
end

function H.AnchorOneNamePlate(bg, health, fontString, unit)
    if not bg then
        return
    end
    bg:ClearAllPoints()
    H.FlushNameTex(bg)
    -- Two literal anchors. Frame width and height are secret while tab-targeting,
    -- so this never reads or compares GetStringHeight, GetWidth, GetHeight, GetLeft, or GetRight.
    -- Top is 14px above the health bar (the old 12px box, plus 2px) so the color
    -- sits under the unit-frame border with no hairline at the top.
    local top = 14
    if health then
        bg:SetPoint("TOPLEFT", health, "TOPLEFT", 0, top)
        bg:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", 0, 0)
        return
    end
    local width = 119
    if unit == "player" then
        width = 118
    end
    bg:SetSize(width, top)
    if fontString then
        bg:SetPoint("BOTTOM", fontString, "BOTTOM", 0, 0)
    end
end

function H.AnchorNamePlate(plate, health, fontString, unit)
    if not plate or plate.GetObjectType then
        return
    end
    H.AnchorOneNamePlate(plate.back, health, fontString, unit)
    H.AnchorOneNamePlate(plate.gradient, health, fontString, unit)
end

function H.HideNamePlate(plate)
    if not plate then
        return
    end
    if plate.Hide then
        plate:Hide()
        return
    end
    if plate.back then
        plate.back:Hide()
    end
    if plate.gradient then
        plate.gradient:Hide()
    end
end

function H.ClassToken(unit)
    if unit == "player" then
        local spec = H.Spec()
        local snap = spec and spec.Get and spec:Get()
        local snapClass = snap and H.PlainString(snap.class)
        if snapClass then
            return string.upper(snapClass)
        end
    end
    if type(UnitClass) ~= "function" then
        return nil
    end
    local ok, _, classToken = pcall(UnitClass, unit)
    if not ok then
        return nil
    end
    if issecretvalue then
        local secretOk, secret = pcall(issecretvalue, classToken)
        if not secretOk or secret then
            return nil
        end
    end
    if H.Hidden(classToken) then
        return nil
    end
    local token = H.PlainString(classToken)
    if token then
        return string.upper(token)
    end
end

function H.ClassColor(classToken)
    if not classToken then
        return nil
    end
    local colors = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
    if type(colors) ~= "table" then
        return nil
    end
    local color = colors[classToken]
    if type(color) == "table" and not H.Hidden(color.r) and not H.Hidden(color.g) and not H.Hidden(color.b) then
        return color.r, color.g, color.b
    end
    if type(colors.GetClassColor) == "function" then
        local ok, red, green, blue = pcall(colors.GetClassColor, colors, classToken)
        if ok and type(red) == "number" and type(green) == "number" and type(blue) == "number" then
            return red, green, blue
        end
        if ok and type(red) == "table" and not H.Hidden(red.r) and not H.Hidden(red.g) and not H.Hidden(red.b) then
            return red.r, red.g, red.b
        end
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
        local red, green, blue = H.ClassColor(H.ClassToken(unit))
        if red then
            return red, green, blue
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

function H.PaintSolid(tex, r, g, b, a)
    if not tex then
        return
    end
    if tex.SetBlendMode then
        pcall(tex.SetBlendMode, tex, "BLEND")
    end
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    else
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetVertexColor(r, g, b, a)
    end
    if tex.SetBlendMode then
        pcall(tex.SetBlendMode, tex, "BLEND")
    end
end

function H.ApplyNameGradient(plate, r, g, b)
    local back = plate and plate.back
    local bg = plate and (plate.gradient or plate)
    if plate and plate.GetObjectType then
        bg = plate
        back = nil
    end
    H.PaintSolid(back, 0.08, 0.08, 0.10, 0.92)
    H.FlushNameTex(back)
    if back then
        back:Show()
    end
    if not bg then
        return
    end
    bg:SetTexture("Interface\\Buttons\\WHITE8X8")
    H.FlushNameTex(bg)
    if bg.SetBlendMode then
        pcall(bg.SetBlendMode, bg, "BLEND")
    end
    if bg.SetGradient and CreateColor then
        local c1 = State.gradC1
        local c2 = State.gradC2
        if not c1 then
            c1 = CreateColor(1, 1, 1, 1)
            c2 = CreateColor(1, 1, 1, 1)
            State.gradC1, State.gradC2 = c1, c2
        end
        c1:SetRGBA(r * 0.45, g * 0.45, b * 0.45, 1)
        c2:SetRGBA(r, g, b, 1)
        local ok = pcall(bg.SetGradient, bg, "HORIZONTAL", c1, c2)
        if ok then
            -- SetGradient can leave a transparent texel at the top. Pin coords again.
            H.FlushNameTex(bg)
            if bg.SetBlendMode then
                pcall(bg.SetBlendMode, bg, "BLEND")
            end
            bg:Show()
            return
        end
    end
    H.PaintSolid(bg, r, g, b, 1)
    H.FlushNameTex(bg)
    bg:Show()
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

function H.HasStockNameBg(frame, unit)
    local into = State.stockNameList
    if not into then
        into = {}
        State.stockNameList = into
    end
    H.CollectStockNameBgs(frame, unit, into)
    return #into > 0
end

function H.IsShapedNameBg(frame, region)
    if not frame or not region then
        return false
    end
    local unitFrame = frame.UnitFrame or frame
    if unitFrame.ReputationColor == region then
        return true
    end
    local content = unitFrame.TargetFrameContent or unitFrame.PlayerFrameContent
    local main = content and (content.TargetFrameContentMain or content.PlayerFrameContentMain)
    if main and main.ReputationColor == region then
        return true
    end
    local nested = main and main.HealthBarsContainer
    if nested and nested.ReputationColor == region then
        return true
    end
    local bars = unitFrame.HealthBarsContainer
    return bars and bars.ReputationColor == region or false
end

function H.RememberStockColor(region)
    if not region or not region.GetVertexColor then
        return
    end
    if not State.stockColor then
        State.stockColor = {}
    end
    if State.stockColor[region] then
        return
    end
    local ok, red, green, blue, alpha = pcall(region.GetVertexColor, region)
    if not ok or H.Hidden(red) or H.Hidden(green) or H.Hidden(blue) then
        return
    end
    local row = { r = red, g = green, b = blue, a = 1, desat = false }
    if not H.Hidden(alpha) and type(alpha) == "number" then
        row.a = alpha
    end
    if region.IsDesaturated then
        local desatOk, desat = pcall(region.IsDesaturated, region)
        if desatOk and not H.Hidden(desat) then
            row.desat = desat and true or false
        end
    end
    State.stockColor[region] = row
end

function H.NameBgInUse(region)
    if not region then
        return false
    end
    if State.stockHidden and State.stockHidden[region] then
        return true
    end
    if region.IsShown then
        local ok, shown = pcall(region.IsShown, region)
        if ok and not H.Hidden(shown) then
            return shown and true or false
        end
    end
    return true
end

function H.TintOneNameBg(region, red, green, blue)
    if not region or not region.SetVertexColor or red == nil or not H.NameBgInUse(region) then
        return
    end
    H.RememberStockColor(region)
    pcall(region.SetAlpha, region, 1)
    if region.Show then
        pcall(region.Show, region)
    end
    if region.SetBlendMode then
        pcall(region.SetBlendMode, region, "BLEND")
    end
    -- The atlas is white. Desaturate so a leftover reaction tint cannot muddy the class color.
    if region.SetDesaturated then
        pcall(region.SetDesaturated, region, true)
    end
    -- Muted class color. SetGradient replaces vertex color, so the same 0.72 tint is baked
    -- into both ends, with a slightly deeper shade on the right.
    local muted = 0.72
    local fade = 0.58
    pcall(region.SetVertexColor, region, red * muted, green * muted, blue * muted, 1)
    if region.SetGradient and CreateColor then
        local c1 = State.gradC1
        local c2 = State.gradC2
        if not c1 then
            c1 = CreateColor(1, 1, 1, 1)
            c2 = CreateColor(1, 1, 1, 1)
            State.gradC1, State.gradC2 = c1, c2
        end
        c1:SetRGBA(red * muted, green * muted, blue * muted, 1)
        c2:SetRGBA(red * fade, green * fade, blue * fade, 1)
        pcall(region.SetGradient, region, "HORIZONTAL", c1, c2)
    end
end

function H.RestoreOneNameBg(region)
    if not region then
        return
    end
    local row = State.stockColor and State.stockColor[region]
    if region.SetDesaturated then
        pcall(region.SetDesaturated, region, row and row.desat or false)
    end
    if row and region.SetVertexColor then
        pcall(region.SetVertexColor, region, row.r, row.g, row.b, row.a or 1)
    end
    pcall(region.SetAlpha, region, 1)
    if region.Show then
        pcall(region.Show, region)
    end
end

function H.TintStockName(frame, unit, red, green, blue)
    local into = State.stockNameList
    if not into then
        into = {}
        State.stockNameList = into
    end
    H.CollectStockNameBgs(frame, unit, into)
    if not State.stockTinted then
        State.stockTinted = {}
    end
    local use = into
    for i = 1, #into do
        if H.IsShapedNameBg(frame, into[i]) then
            if not State.shapedNameList then
                State.shapedNameList = {}
            end
            use = State.shapedNameList
            wipe(use)
            break
        end
    end
    if use ~= into then
        for i = 1, #into do
            if H.IsShapedNameBg(frame, into[i]) then
                use[#use + 1] = into[i]
            end
        end
    end
    local coloring = red ~= nil
    for i = 1, #use do
        if coloring then
            H.TintOneNameBg(use[i], red, green, blue)
        else
            H.RestoreOneNameBg(use[i])
        end
    end
    if coloring and use ~= into then
        if not State.stockHidden then
            State.stockHidden = {}
        end
        for i = 1, #into do
            local region = into[i]
            if not H.IsShapedNameBg(frame, region) then
                -- A plain name texture would stick out past the round frame and the portrait.
                State.stockHidden[region] = true
                pcall(region.SetAlpha, region, 0)
                if region.Hide then
                    pcall(region.Hide, region)
                end
            end
        end
    end
    -- Drop the class tint on every native name texture we may have colored earlier.
    if not coloring then
        for i = 1, #into do
            H.RestoreOneNameBg(into[i])
        end
    end
    State.stockTinted[unit] = coloring or nil
end

function H.PlayerMain()
    local frame = _G.PlayerFrame
    local content = frame and frame.PlayerFrameContent
    return content and content.PlayerFrameContentMain
end

function H.TargetMaskRegion()
    local frame = _G.TargetFrame
    local content = frame and frame.TargetFrameContent
    local main = content and content.TargetFrameContentMain
    if main and main.ReputationColor then
        return main.ReputationColor
    end
    frame = _G.FocusFrame
    content = frame and frame.TargetFrameContent
    main = content and content.TargetFrameContentMain
    return main and main.ReputationColor
end

-- PlayerFrame name fill sits on BACKGROUND/1 under PlayerFrameTexture (BORDER/ARTWORK)
-- and under PlayerName, so the gold border frames all four edges of the name box.
function H.PlayerNameLayer()
    return "BACKGROUND", 1
end

-- Same texture TargetFrameNameBackground uses. Prefer a live GetTexture() reading
-- (accepting either a file path string or a modern numeric FileDataID).
function H.PlayerNameTexturePath()
    local fallback = "Interface\\TargetingFrame\\UI-TargetingFrame-LevelBackground"
    local stock = _G.TargetFrameNameBackground
    if stock and stock.GetTexture then
        local ok, texPath = pcall(stock.GetTexture, stock)
        if ok and not H.Hidden(texPath) then
            local strPath = H.PlainString(texPath)
            if strPath then
                return strPath
            end
            local numID = H.PlainNumber(texPath)
            if numID and numID > 0 then
                return numID
            end
        end
    end
    return fallback
end

-- Match TargetFrameNameBackground's vertex alpha (Blizzard's standard 0.5 shading).
function H.PlayerNameAlpha()
    local alpha = 0.5
    local stock = _G.TargetFrameNameBackground
    if stock and stock.GetVertexColor then
        local ok, _, _, _, a = pcall(stock.GetVertexColor, stock)
        a = ok and H.PlainNumber(a) or nil
        if a and a > 0 and a < 1 then
            return a
        end
    end
    if stock and stock.GetAlpha then
        local ok, a = pcall(stock.GetAlpha, stock)
        a = ok and H.PlainNumber(a) or nil
        if a and a > 0 and a < 1 then
            return a
        end
    end
    return alpha
end

function H.EnsurePlayerNameBg()
    local parent = _G.PlayerFrame
    if not parent or not parent.CreateTexture then
        return nil
    end
    local tex = State.playerNameBg
    -- Recreate if an earlier version was parented somewhere else or on the wrong layer.
    if tex then
        local sameParent = tex.GetParent and tex:GetParent() == parent
        local layerOk = false
        if sameParent and tex.GetDrawLayer then
            local ok, layer, sub = pcall(tex.GetDrawLayer, tex)
            layer = ok and H.PlainString(layer) or nil
            sub = ok and H.PlainNumber(sub) or nil
            layerOk = layer == "BACKGROUND" and sub == 1
        end
        if sameParent and layerOk then
            return tex
        end
        if tex.Hide then
            pcall(tex.Hide, tex)
        end
        if tex.SetParent then
            pcall(tex.SetParent, tex, nil)
        end
        State.playerNameBg = nil
        tex = nil
    end
    local layer, sub = H.PlayerNameLayer()
    local ok = pcall(function()
        tex = parent:CreateTexture(nil, layer, nil, sub)
    end)
    if not ok or not tex then
        tex = parent:CreateTexture(nil, "BACKGROUND")
    end
    if tex.SetDrawLayer then
        pcall(tex.SetDrawLayer, tex, layer, sub)
    end
    if tex.SetBlendMode then
        pcall(tex.SetBlendMode, tex, "BLEND")
    end
    if tex.SetSnapToPixelGrid then
        pcall(tex.SetSnapToPixelGrid, tex, true)
    end
    if tex.SetTexelSnappingBias then
        pcall(tex.SetTexelSnappingBias, tex, 0)
    end
    State.playerNameBg = tex
    return tex
end

function H.AnchorPlayerNameBg(tex)
    if not tex then
        return
    end
    local layer, sub = H.PlayerNameLayer()
    if tex.SetDrawLayer then
        pcall(tex.SetDrawLayer, tex, layer, sub)
    end
    tex:ClearAllPoints()
    -- Exact TargetFrameNameBackground-style inner box above PlayerFrameHealthBar:
    -- bottom sits 2px above the health bar; top sits 19px above it (17px tall),
    -- so the fill stays strictly under the gold border of PlayerFrameTexture.
    local health = (_G.PlayerFrameHealthBar and H.FrameShown(_G.PlayerFrameHealthBar) and _G.PlayerFrameHealthBar)
        or H.NameHealth(_G.PlayerFrame, "player")
        or _G.PlayerFrameHealthBar
    if health then
        tex:SetPoint("BOTTOMLEFT", health, "TOPLEFT", 0, 2)
        tex:SetPoint("TOPRIGHT", health, "TOPRIGHT", 0, 19)
        return
    end
    local fontString = _G.PlayerName
    if fontString then
        tex:SetPoint("BOTTOMLEFT", fontString, "BOTTOMLEFT", -2, -2)
        tex:SetPoint("TOPRIGHT", fontString, "TOPRIGHT", 2, 2)
    end
end

function H.HidePlayerNameBg()
    if State.playerNameBg then
        State.playerNameBg:Hide()
    end
end

function H.PaintPlayerNameBg(red, green, blue)
    if red == nil then
        H.HidePlayerNameBg()
        return
    end
    local tex = H.EnsurePlayerNameBg()
    if not tex then
        return
    end
    -- Same LevelBackground texture and 0.5 alpha shading as TargetFrameNameBackground.
    if tex.SetTexture then
        tex:SetTexture(H.PlayerNameTexturePath())
    end
    H.FlushNameTex(tex)
    if tex.SetDesaturated then
        pcall(tex.SetDesaturated, tex, false)
    end
    if tex.SetBlendMode then
        pcall(tex.SetBlendMode, tex, "BLEND")
    end
    H.AnchorPlayerNameBg(tex)
    local alpha = H.PlayerNameAlpha()
    pcall(tex.SetVertexColor, tex, red, green, blue, alpha)
    pcall(tex.SetAlpha, tex, 1)
    tex:Show()
    if not State.stockTinted then
        State.stockTinted = {}
    end
    State.stockTinted.player = true
end

function H.NameplateFrame(unit)
    if not unit or not C_NamePlate or type(C_NamePlate.GetNamePlateForUnit) ~= "function" then
        return nil
    end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not H.IsSafeFrame(plate) then
        return nil
    end
    local uf = plate.UnitFrame
    return H.IsSafeFrame(uf) and uf or plate
end

function H.PaintActiveNameplates()
    if not C_NamePlate or type(C_NamePlate.GetNamePlates) ~= "function" then
        return
    end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or H.Hidden(plates) or type(plates) ~= "table" then
        return
    end
    for i = 1, #plates do
        local plate = plates[i]
        if H.IsSafeFrame(plate) then
            local uf = plate.UnitFrame
            local unitFrame = H.IsSafeFrame(uf) and uf or plate
            local unit = H.PlainString(unitFrame.unit or unitFrame.namePlateUnitToken)
            if unit then
                H.PaintName(unitFrame, unit)
            end
        end
    end
end

function H.QueueNameRepaint()
    if State.nameRepaintQueued or not (C_Timer and C_Timer.After) then
        return
    end
    State.nameRepaintQueued = true
    C_Timer.After(0, function()
        State.nameRepaintQueued = false
        H.PaintName(_G.PlayerFrame, "player")
        H.PaintName(_G.TargetFrame, "target")
        H.PaintName(_G.FocusFrame, "focus")
        H.PaintActiveNameplates()
    end)
end

function H.RepaintUnitFrame(frame)
    if not H.IsSafeFrame(frame) then
        return
    end
    local uf = frame.UnitFrame
    local unitFrame = H.IsSafeFrame(uf) and uf or frame
    local unit = H.PlainString(unitFrame.unit or frame.unit or unitFrame.namePlateUnitToken)
    if unitFrame == _G.PlayerFrame or frame == _G.PlayerFrame or unit == "player" then
        H.PaintName(_G.PlayerFrame or unitFrame, "player")
    elseif unitFrame == _G.TargetFrame or frame == _G.TargetFrame or unit == "target" then
        H.PaintName(_G.TargetFrame or unitFrame, "target")
    elseif unitFrame == _G.FocusFrame or frame == _G.FocusFrame or unit == "focus" then
        H.PaintName(_G.FocusFrame or unitFrame, "focus")
    elseif unit and find(unit, "nameplate", 1, true) == 1 then
        H.PaintName(unitFrame, unit)
    else
        return
    end
    H.QueueNameRepaint()
end

function H.PaintName(frame, unit)
    if not frame then
        return
    end
    local watched = unit == "player" or unit == "target" or unit == "focus"
    local plateUnit = type(unit) == "string" and find(unit, "nameplate", 1, true) == 1
    if not watched and not plateUnit then
        return
    end
    local featureOn = H.On("classNameBg")
    local existingBg = State.namePlates and State.namePlates[unit]
    local tinted = State.stockTinted and State.stockTinted[unit]
    if not featureOn and not existingBg and not tinted then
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
    local enabled = featureOn and H.UnitIsShown(unit)
    if enabled and plateUnit and not watched then
        enabled = H.HasStockNameBg(frame, unit)
    end
    -- The square overlay sits on top of the round frame. Never show it.
    H.HideNamePlate(existingBg)
    if not enabled then
        if unit == "player" then
            H.HidePlayerNameBg()
        end
        H.TintStockName(frame, unit, nil)
        H.DimStockNamePlate(frame, unit, false)
        H.RestoreNameText(fontString)
        return
    end
    local red, green, blue = H.NamePlateColor(unit)
    if unit == "player" then
        -- Hide any stock LevelBackground / dark name fill, then paint a solid class-color bar.
        H.DimStockNamePlate(frame, unit, true)
        H.PaintPlayerNameBg(red, green, blue)
    else
        -- Color Blizzard's own name texture. Its alpha already matches the frame and the portrait.
        H.TintStockName(frame, unit, red, green, blue)
    end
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
    if UIErrorsFrame then
        if H.On("hideErrors") then
            State.errorsHiddenByUs = true
            pcall(UIErrorsFrame.Hide, UIErrorsFrame)
        elseif State.errorsHiddenByUs then
            State.errorsHiddenByUs = false
            pcall(UIErrorsFrame.Show, UIErrorsFrame)
        end
    end
    if TalkingHeadFrame and H.On("hideTalkingHead") then
        pcall(TalkingHeadFrame.Hide, TalkingHeadFrame)
    end
    H.ApplyObjectives()
    if C_TalkingHead and C_TalkingHead.SetConversationsDeferred then
        pcall(C_TalkingHead.SetConversationsDeferred, H.On("hideTalkingHead"))
    end
    State.nameNeedBlizzard = false
    H.PaintName(_G.PlayerFrame, "player")
    H.PaintName(_G.TargetFrame, "target")
    H.PaintName(_G.FocusFrame, "focus")
    H.PaintActiveNameplates()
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
        pcall(self.SetAlpha, self, 0)
        if H.InFight() then
            State.groupFramesPending = true
        end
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

local OBJECTIVE_FRAMES = {
    "ObjectiveTrackerFrame",
    "WatchFrame",
    "QuestWatchFrame",
}

function H.ObjectiveFrameList()
    local list = State.objectiveFrames
    if not list then
        list = {}
        State.objectiveFrames = list
    end
    wipe(list)
    for i = 1, #OBJECTIVE_FRAMES do
        local frame = _G[OBJECTIVE_FRAMES[i]]
        if frame then
            list[#list + 1] = frame
        end
    end
    return list
end

function H.HookObjectiveFrame(frame)
    if not frame or not State.objectiveHooked then
        State.objectiveHooked = State.objectiveHooked or {}
    end
    if not frame or State.objectiveHooked[frame] or not frame.HookScript then
        return
    end
    local ok = pcall(frame.HookScript, frame, "OnShow", function(self)
        if not H.On("hideObjectives") then
            return
        end
        if H.InFight() then
            State.objectivesPending = true
            pcall(self.SetAlpha, self, 0)
            return
        end
        pcall(self.Hide, self)
    end)
    if ok then
        State.objectiveHooked[frame] = true
    end
end

function H.ApplyObjectives()
    local hide = H.On("hideObjectives")
    if not hide and not State.objectivesHiddenByUs and not State.objectivesPending then
        return
    end
    local frames = H.ObjectiveFrameList()
    if H.InFight() then
        State.objectivesPending = true
        if hide then
            for i = 1, #frames do
                H.HookObjectiveFrame(frames[i])
                pcall(frames[i].SetAlpha, frames[i], 0)
            end
        end
        return
    end
    State.objectivesPending = false
    for i = 1, #frames do
        local frame = frames[i]
        H.HookObjectiveFrame(frame)
        if hide then
            pcall(frame.SetAlpha, frame, 1)
            pcall(frame.Hide, frame)
            State.objectivesHiddenByUs = true
        elseif State.objectivesHiddenByUs then
            pcall(frame.SetAlpha, frame, 1)
            pcall(frame.Show, frame)
        end
    end
    if not hide then
        State.objectivesHiddenByUs = false
    end
    if _G.XiusCore and _G.XiusCore.QuestTimer and _G.XiusCore.QuestTimer.Refresh then
        pcall(_G.XiusCore.QuestTimer.Refresh)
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
                State.groupFramesArmed = true
            else
                State.groupFramesArmed = false
                if UnregisterStateDriver then
                    pcall(UnregisterStateDriver, frame, "visibility")
                end
                pcall(frame.SetAlpha, frame, 1)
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
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Core]|r " .. msg)
end

function H.ChatArgSecret(...)
    for i = 1, select("#", ...) do
        if H.Hidden(select(i, ...)) then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Chat tools: copy button (top right of each chat window) and Up/Down history.
-- Everything lives on H / State / Data so no new file-scope locals are needed.
-- ---------------------------------------------------------------------------
Data.CHAT_BG = { 17 / 255, 19 / 255, 24 / 255 }
Data.CHAT_GOLD = { 1, 0.82, 0 }
Data.CHAT_MAX_SENT = 50
State.chatCopyButtons = {}
State.chatBoxHooked = {}
State.chatArrowOwned = {}
State.chatSnap = {}
State.chatSent = {}
State.chatBrowse = nil
State.chatHooksInstalled = false

function H.ChatWindowCount()
    local total = tonumber(_G.NUM_CHAT_WINDOWS) or 10
    if total < 10 then
        total = 10
    end
    return total
end

-- Returns the string only when it is a plain, readable Lua string.
function H.SafeLine(line)
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, line)
        if not ok or secret then
            return nil, true
        end
    end
    local ok, kind = pcall(type, line)
    if not ok or kind ~= "string" then
        return nil, false
    end
    return line, false
end

function H.RGBToHex(r, g, b)
    r = tonumber(r) or 1
    g = tonumber(g) or 1
    b = tonumber(b) or 1
    if r <= 1 and g <= 1 and b <= 1 then
        r = floor(max(0, min(1, r)) * 255 + 0.5)
        g = floor(max(0, min(1, g)) * 255 + 0.5)
        b = floor(max(0, min(1, b)) * 255 + 0.5)
    else
        r = floor(max(0, min(255, r)) + 0.5)
        g = floor(max(0, min(255, g)) + 0.5)
        b = floor(max(0, min(255, b)) + 0.5)
    end
    return format("%02x%02x%02x", r, g, b)
end

function H.GetChatUrlColorCode()
    local db = H.DB()
    local c = db and db.chatUrlColor
    if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
        return "|cff" .. H.RGBToHex(c.r, c.g, c.b)
    end
    return "|cff00adff"
end

function H.GetChatCopyMaxLines()
    local db = H.DB()
    local n = db and tonumber(db.chatCopyMaxLines) or 500
    if n < 50 then
        n = 50
    elseif n > 1000 then
        n = 1000
    end
    return floor(n + 0.5)
end

-- Resolves Battle.net whisper escape tokens into [BattleTag]: so EditBox:Insert works.
function H.ResolveBnetWhisper(id, msg)
    id = tonumber(id)
    if not id or type(BNGetNumFriends) ~= "function" then
        return msg
    end
    local okN, total = pcall(BNGetNumFriends)
    total = okN and H.PlainNumber(total) or 0
    for idx = 1, total do
        local presenceID, tag
        if C_BattleNet and C_BattleNet.GetFriendAccountInfo then
            local okI, info = pcall(C_BattleNet.GetFriendAccountInfo, idx)
            if okI and type(info) == "table" and not H.Hidden(info) then
                presenceID = H.PlainNumber(info.bnetAccountID)
                tag = H.PlainString(info.battleTag)
            end
        elseif type(BNGetFriendInfo) == "function" then
            local okI, pID, _, bTag = pcall(BNGetFriendInfo, idx)
            if okI then
                presenceID = H.PlainNumber(pID)
                tag = H.PlainString(bTag)
            end
        end
        if tag and presenceID and id == presenceID then
            local shortTag = tag:match("^([^#]+)") or tag
            return (gsub(msg, "|HBNplayer:.-:BN_WHISPER:.-|h.-|h", "[" .. shortTag .. "]"))
        end
    end
    return msg
end

-- Cleans escape sequences that break EditBox selection alignment while keeping chat colors.
function H.CleanChatLineForCopy(text)
    if type(text) ~= "string" then
        return ""
    end
    text = gsub(text, "(%d+) |4([^:;]+):([^;]+);", function(num, singular, plural)
        if tonumber(num) == 1 then
            return num .. " " .. singular
        end
        return num .. " " .. plural
    end)
    text = gsub(text, "|T.-|t", "")
    text = gsub(text, "|A.-|a", "")
    if text:find("k:%d+:%d+:BN_WHISPER:") then
        local presenceID = text:match("k:(%d+):%d+:BN_WHISPER:")
        if presenceID then
            text = H.ResolveBnetWhisper(presenceID, text)
        end
    end
    text = gsub(text, "|n", "\n")
    return text
end

function H.StripChatEscapes(text)
    text = gsub(text, "|cn[^:|]+:", "")
    text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = gsub(text, "|r", "")
    text = gsub(text, "|H[^|]*|h(.-)|h", "%1")
    text = gsub(text, "|T.-|t", "")
    text = gsub(text, "|A.-|a", "")
    text = gsub(text, "|K.-|k", "?")
    text = gsub(text, "|n", "\n")
    text = gsub(text, "||", "|")
    return text
end

-- Reads the last N readable lines from a chat frame with channel colors preserved.
function H.ReadChatLines(frame, maxLines)
    local lines = {}
    local skipped = 0
    if not frame then
        return lines, skipped
    end
    local cap = maxLines or H.GetChatCopyMaxLines()
    local count
    if frame.GetNumMessages then
        local ok, n = pcall(frame.GetNumMessages, frame)
        if ok then
            count = H.PlainNumber(n)
        end
    end
    if count and count > 0 and frame.GetMessageInfo then
        local startLine = count - cap + 1
        if startLine < 1 then
            startLine = 1
        end
        for i = startLine, count do
            local ok, text, r, g, b, chatTypeID = pcall(frame.GetMessageInfo, frame, i)
            if ok then
                local line, secret = H.SafeLine(text)
                if line and line ~= "" then
                    line = H.CleanChatLineForCopy(line)
                    local pr = H.PlainNumber(r)
                    local pg = H.PlainNumber(g)
                    local pb = H.PlainNumber(b)
                    local pt = H.PlainNumber(chatTypeID)
                    if pr and pg and pb and pt then
                        local colorCode = "|cff" .. H.RGBToHex(pr, pg, pb)
                        line = colorCode .. gsub(line, "|r", "|r" .. colorCode) .. "|r"
                    elseif line:find("Guild Message of the Day: ", 1, true) and _G.ChatTypeInfo and _G.ChatTypeInfo.GUILD then
                        local gi = _G.ChatTypeInfo.GUILD
                        if type(gi.r) == "number" and type(gi.g) == "number" and type(gi.b) == "number" then
                            line = "|cff" .. H.RGBToHex(gi.r, gi.g, gi.b) .. line .. "|r"
                        end
                    end
                    lines[#lines + 1] = line
                elseif secret then
                    skipped = skipped + 1
                end
            end
        end
    end
    if #lines == 0 and type(frame.visibleLines) == "table" then
        local total = #frame.visibleLines
        for i = 1, total do
            local region = frame.visibleLines[i]
            local info = type(region) == "table" and region.messageInfo
            local text = type(info) == "table" and info.message or nil
            local line, secret = H.SafeLine(text)
            if line and line ~= "" then
                lines[#lines + 1] = H.CleanChatLineForCopy(line)
            elseif secret then
                skipped = skipped + 1
            end
        end
    end
    return lines, skipped
end

function H.AddBorder(frame, color, alpha, thickness, layer)
    local t = thickness or 1
    local edges = {}
    local function make()
        local tex = frame:CreateTexture(nil, layer or "BORDER")
        tex:SetColorTexture(color[1], color[2], color[3], alpha or 1)
        edges[#edges + 1] = tex
        return tex
    end
    local top = make()
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    top:SetHeight(t)
    local bottom = make()
    bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(t)
    local left = make()
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    left:SetWidth(t)
    local right = make()
    right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(t)
    return edges
end

-- Two stacked document pages drawn from flat textures: a crisp copy icon.
function H.BuildCopyIcon(btn)
    local gold = Data.CHAT_GOLD
    local bg = Data.CHAT_BG
    local back = CreateFrame("Frame", nil, btn)
    back:SetSize(8, 10)
    back:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -3)
    back:EnableMouse(false)
    H.AddBorder(back, gold, 1, 1)

    local front = CreateFrame("Frame", nil, btn)
    front:SetSize(8, 10)
    front:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 3)
    front:SetFrameLevel(back:GetFrameLevel() + 1)
    front:EnableMouse(false)
    local fill = front:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints(front)
    fill:SetColorTexture(bg[1], bg[2], bg[3], 1)
    H.AddBorder(front, gold, 1, 1)
    for i = 1, 3 do
        local line = front:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(gold[1], gold[2], gold[3], 0.9)
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", front, "TOPLEFT", 2, -2 - (i - 1) * 3)
        line:SetPoint("TOPRIGHT", front, "TOPRIGHT", -2, -2 - (i - 1) * 3)
    end
end

function H.MakeCopyButton(chatFrame)
    local gold = Data.CHAT_GOLD
    local bg = Data.CHAT_BG
    local btn = CreateFrame("Button", nil, chatFrame)
    btn:SetSize(18, 18)
    btn:SetPoint("BOTTOMRIGHT", chatFrame, "BOTTOMRIGHT", -2, -3)
    btn:SetFrameLevel((chatFrame:GetFrameLevel() or 1) + 8)
    btn:RegisterForClicks("LeftButtonUp")
    local back = btn:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(btn)
    back:SetColorTexture(bg[1], bg[2], bg[3], 0.92)
    H.AddBorder(btn, gold, 0.9, 1)
    H.BuildCopyIcon(btn)
    local glow = btn:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints(btn)
    glow:SetColorTexture(gold[1], gold[2], gold[3], 0.2)
    btn:Hide()

    local function ShowBtn()
        if H.On("chatCopyButton") then
            btn:Show()
        end
    end
    local function HideBtn()
        if not btn:IsMouseOver() and not chatFrame:IsMouseOver() then
            btn:Hide()
        end
    end
    if chatFrame.HookScript then
        chatFrame:HookScript("OnEnter", ShowBtn)
        chatFrame:HookScript("OnLeave", HideBtn)
    end
    if chatFrame.ScrollToBottomButton and chatFrame.ScrollToBottomButton.HookScript then
        chatFrame.ScrollToBottomButton:HookScript("OnEnter", ShowBtn)
        chatFrame.ScrollToBottomButton:HookScript("OnLeave", HideBtn)
    end

    btn:SetScript("OnEnter", function(self)
        if H.On("chatCopyButton") then
            self:Show()
        end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Copy Chat", gold[1], gold[2], gold[3])
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:GetOwner() == self then
            GameTooltip:Hide()
        end
        HideBtn()
    end)
    btn:SetScript("OnClick", function()
        if State.chatCopy and State.chatCopy:IsShown() and State.chatCopy._sourceFrame == chatFrame then
            State.chatCopy:Hide()
        else
            H.OpenChatCopy(chatFrame)
        end
    end)
    return btn
end

function H.ApplyCopyFont(editBox, chatFrame)
    if not editBox or not editBox.SetFont then
        return
    end
    local fontPath, fontSize, fontFlags
    local src = chatFrame or _G.DEFAULT_CHAT_FRAME or _G.ChatFrame1
    if src and src.GetFont then
        local ok, p, s, fl = pcall(src.GetFont, src)
        if ok and type(p) == "string" and p ~= "" and type(s) == "number" and s > 0 then
            fontPath, fontSize, fontFlags = p, s, (type(fl) == "string" and fl or "")
        end
    end
    if not fontPath and _G.ChatFontNormal and _G.ChatFontNormal.GetFont then
        local ok, p, s, fl = pcall(_G.ChatFontNormal.GetFont, _G.ChatFontNormal)
        if ok and type(p) == "string" and p ~= "" and type(s) == "number" and s > 0 then
            fontPath, fontSize, fontFlags = p, s, (type(fl) == "string" and fl or "")
        end
    end
    fontPath = fontPath or "Fonts\\FRIZQT__.TTF"
    fontSize = max(13, floor((fontSize or 14) + 0.5))
    fontFlags = fontFlags or ""
    -- Toggle size by 1pt so the EditBox recalculates line metrics cleanly.
    pcall(editBox.SetFont, editBox, fontPath, max(10, fontSize - 1), fontFlags)
    pcall(editBox.SetFont, editBox, fontPath, fontSize, fontFlags)
    if editBox.SetShadowOffset then
        editBox:SetShadowOffset(1, -1)
    end
    if editBox.SetShadowColor then
        editBox:SetShadowColor(0, 0, 0, 1)
    end
end

function H.EnsureChatCopyFrame()
    if State.chatCopy then
        return State.chatCopy
    end
    local f
    local nativeOk = pcall(function()
        f = CreateFrame("Frame", "XiusCoreChatCopyFrame", UIParent, "BasicFrameTemplateWithInset")
    end)
    if not nativeOk or not f then
        f = CreateFrame("Frame", "XiusCoreChatCopyFrame", UIParent)
        local bg = Data.CHAT_BG
        local gold = Data.CHAT_GOLD
        local back = f:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints(f)
        back:SetColorTexture(bg[1], bg[2], bg[3], 0.96)
        H.AddBorder(f, gold, 1, 1)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
        f.CloseButton = close
    end
    f:SetSize(640, 400)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetResizable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    if f.SetResizeBounds then
        pcall(f.SetResizeBounds, f, 380, 108, 1600, 1100)
    elseif f.SetMinResize then
        pcall(f.SetMinResize, f, 380, 108)
    end

    local title = f.TitleText
    if not title then
        title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        title:SetPoint("TOP", f, "TOP", 0, -5)
    end
    title:SetText("Chat Copy")
    f.title = title

    if f.Inset then
        f.Inset:ClearAllPoints()
        f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -28)
        f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 32)
        local well = f.Inset:CreateTexture(nil, "BACKGROUND", nil, 1)
        well:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 3, -3)
        well:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -3, 3)
        well:SetColorTexture(0.03, 0.035, 0.045, 0.85)
    else
        local well = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        well:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -28)
        well:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 32)
        well:SetColorTexture(0.03, 0.035, 0.045, 0.9)
    end

    local scrollParent = f.Inset or f
    local scroll
    local scrollOk = pcall(function()
        scroll = CreateFrame("ScrollFrame", "XiusCoreChatCopyScroll", scrollParent, "UIPanelScrollFrameTemplate")
    end)
    if not scrollOk or not scroll then
        scroll = CreateFrame("ScrollFrame", nil, scrollParent)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local range = self:GetVerticalScrollRange()
            local pos = self:GetVerticalScroll() - delta * 40
            if pos < 0 then
                pos = 0
            elseif pos > range then
                pos = range
            end
            self:SetVerticalScroll(pos)
        end)
    end
    if f.Inset then
        scroll:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 8, -6)
        scroll:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -28, 6)
    else
        scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
        scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -30, 36)
    end

    local eb = CreateFrame("EditBox", nil, scroll)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(_G.ChatFontNormal or _G.GameFontHighlight)
    eb:SetTextInsets(4, 4, 4, 4)
    eb:SetWidth(580)
    scroll:SetScrollChild(eb)
    scroll:SetScript("OnSizeChanged", function(_, width)
        if type(width) == "number" then
            eb:SetWidth(max(60, width - 6))
        end
    end)
    eb:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        f:Hide()
    end)
    eb:SetScript("OnCursorChanged", function(self, _, y, _, h)
        local parent = self:GetParent()
        if not parent or type(y) ~= "number" or type(h) ~= "number" then
            return
        end
        local top = XiusCore:SafeDimension(parent:GetVerticalScroll(), nil)
        local view = XiusCore:SafeHeight(parent, nil)
        if not top or not view then
            return
        end
        local pos = -y
        if pos < top then
            parent:SetVerticalScroll(pos)
        elseif pos + h > top + view then
            parent:SetVerticalScroll(pos + h - view)
        end
    end)

    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    f.hint:SetText("Highlight text and press Ctrl+C to copy. Esc to close.")

    local selectAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    selectAll:SetSize(78, 22)
    selectAll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -104, 5)
    selectAll:SetText("Select All")
    selectAll:SetScript("OnClick", function()
        eb:SetFocus()
        eb:HighlightText()
    end)
    f.selectAllBtn = selectAll

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    closeBtn:SetSize(72, 22)
    closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -26, 5)
    closeBtn:SetText("Close")
    closeBtn:SetScript("OnClick", function()
        f:Hide()
    end)
    f.closeBottomBtn = closeBtn

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(f:GetFrameLevel() + 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
    end)
    f.grip = grip

    f:SetScript("OnHide", function()
        eb:ClearFocus()
        f._sourceFrame = nil
    end)
    f.scroll = scroll
    f.edit = eb
    f:Hide()
    if _G.UISpecialFrames then
        local present = false
        for i = 1, #_G.UISpecialFrames do
            if _G.UISpecialFrames[i] == "XiusCoreChatCopyFrame" then
                present = true
                break
            end
        end
        if not present then
            _G.UISpecialFrames[#_G.UISpecialFrames + 1] = "XiusCoreChatCopyFrame"
        end
    end
    State.chatCopy = f
    return f
end

function H.OpenUrlCopy(url)
    url = H.PlainString(url)
    if not url or url == "" then
        return
    end
    local f = H.EnsureChatCopyFrame()
    f._sourceFrame = nil
    f:SetSize(460, 114)
    f.title:SetText("Copy URL")
    f.hint:SetText("Press Ctrl+C to copy. Esc to close.")
    if f.selectAllBtn then
        f.selectAllBtn:Hide()
    end
    f:Show()
    f:Raise()
    H.ApplyCopyFont(f.edit, _G.DEFAULT_CHAT_FRAME)
    f.edit:SetWidth(max(120, (f:GetWidth() or 460) - 56))
    f.edit:SetText(url)
    f.edit:HighlightText()
    f.edit:SetFocus()
end

function H.OpenChatCopy(chatFrame)
    if not chatFrame then
        return
    end
    local f = H.EnsureChatCopyFrame()
    f._sourceFrame = chatFrame
    if (f:GetHeight() or 0) < 220 then
        f:SetSize(640, 400)
    end
    local lines, skipped = H.ReadChatLines(chatFrame, H.GetChatCopyMaxLines())
    local label = "Chat"
    if GetChatWindowInfo and chatFrame.GetID then
        local ok, name = pcall(GetChatWindowInfo, chatFrame:GetID())
        name = ok and H.PlainString(name) or nil
        if name then
            label = name
        end
    end
    f.title:SetText("Chat Copy - " .. label)
    if skipped > 0 then
        f.hint:SetText(format("Highlight text + Ctrl+C. %d protected line(s) skipped.", skipped))
    else
        f.hint:SetText("Highlight text and press Ctrl+C to copy. Esc to close.")
    end
    if f.selectAllBtn then
        f.selectAllBtn:Show()
    end
    f:Show()
    f:Raise()
    H.ApplyCopyFont(f.edit, chatFrame)
    f.edit:SetWidth(max(120, (f:GetWidth() or 640) - 56))
    f.edit:SetText("")
    if #lines == 0 then
        f.edit:Insert("(No readable chat lines in this window.)")
    else
        f.edit:Insert(table.concat(lines, "\n"))
    end
    f.edit:SetCursorPosition(#f.edit:GetText())
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, function()
            if f:IsShown() then
                local range = f.scroll:GetVerticalScrollRange()
                if type(range) == "number" then
                    f.scroll:SetVerticalScroll(range)
                end
            end
        end)
    end
end

function H.EnsureChatButtonForFrame(frame)
    if not frame or not frame.CreateTexture or not frame.GetID then
        return
    end
    local id = H.PlainNumber(frame:GetID())
    if not id or id < 1 then
        return
    end
    local want = H.On("chatCopyButton")
    local btn = State.chatCopyButtons[id]
    if want and not btn then
        btn = H.MakeCopyButton(frame)
        State.chatCopyButtons[id] = btn
    end
    if btn and not want then
        btn:Hide()
    end
end

function H.SyncChatCopyButtons()
    local want = H.On("chatCopyButton")
    for i = 1, H.ChatWindowCount() do
        local frame = _G["ChatFrame" .. i]
        if frame then
            H.EnsureChatButtonForFrame(frame)
        end
    end
    if type(_G.CHAT_FRAMES) == "table" then
        for _, frameName in pairs(_G.CHAT_FRAMES) do
            local frame = _G[frameName]
            if frame then
                H.EnsureChatButtonForFrame(frame)
            end
        end
    end
    if not want then
        for _, btn in pairs(State.chatCopyButtons) do
            if btn and btn.Hide then
                btn:Hide()
            end
        end
        if State.chatCopy then
            State.chatCopy:Hide()
        end
    end
end

function H.SyncChatFade()
    local disableFade = H.On("chatDisableFade")
    local fading = not disableFade
    for i = 1, H.ChatWindowCount() do
        local frame = _G["ChatFrame" .. i]
        if frame and frame.SetFading then
            pcall(frame.SetFading, frame, fading)
        end
    end
    if type(_G.CHAT_FRAMES) == "table" then
        for _, frameName in pairs(_G.CHAT_FRAMES) do
            local frame = _G[frameName]
            if frame and frame.SetFading then
                pcall(frame.SetFading, frame, fading)
            end
        end
    end
end

local CHAT_URL_PATTERN = "[%w_.~!*:@&+$/?%%#-]-%w[-.%w]*%w%.%a%a+:?%d*/?[%w_.~!*:@&+$/?%%#=-]*"
local CHAT_URL_EVENTS = {
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_WHISPER_INFORM",
    "CHAT_MSG_BATTLEGROUND",
    "CHAT_MSG_BATTLEGROUND_LEADER",
    "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_BN_WHISPER_INFORM",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING",
}

function H.WordHasEscapes(word)
    if not word then
        return true
    end
    if word:find("|T.-|t") or word:find("|A.-|a") or word:find("|H.-|h") then
        return true
    end
    return false
end

function H.ChatUrlFilter(_, _, msg, author, ...)
    if not H.On("chatCopyUrl") then
        return
    end
    if H.Hidden(msg) or type(msg) ~= "string" then
        return
    end
    if msg:find("%[MDT_v2:") or msg:find("%[WeakAuras:") or not msg:find(CHAT_URL_PATTERN) then
        return
    end
    local colorCode = H.GetChatUrlColorCode()
    local seen = {}
    local changed = false
    for word in msg:gmatch("%S+") do
        if not H.WordHasEscapes(word) then
            local lead, core, trail = word:match("^([%(%[<%{\"']*)(.-)([,%.;:!%?%)%]%>\"']*)$")
            if core and core ~= "" and not seen[core] and core:match(CHAT_URL_PATTERN) then
                local escaped = gsub(word, "([%(%)%.%%%+%-%*%?%[%^%$])", "%%%1")
                local replacement = (lead or "") .. colorCode .. "(|HxiusUrl:" .. core .. "|h" .. core .. "|h)|r" .. (trail or "")
                msg = gsub(msg, escaped, replacement)
                seen[core] = true
                changed = true
            end
        end
    end
    if changed then
        return false, msg, author, ...
    end
end

function H.InstallChatUrlHooks()
    if State.chatUrlHooksInstalled then
        return
    end
    State.chatUrlHooksInstalled = true
    local addFilter = (_G.ChatFrameUtil and _G.ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if type(addFilter) == "function" then
        for i = 1, #CHAT_URL_EVENTS do
            pcall(addFilter, CHAT_URL_EVENTS[i], H.ChatUrlFilter)
        end
    end
    local function HandleLink(link, text)
        if type(link) == "string" and link:sub(1, 8) == "xiusUrl:" then
            local url = link:sub(9)
            if url == "" and type(text) == "string" then
                url = text:match("|h(.-)|h") or text
            end
            H.OpenUrlCopy(url)
        end
    end
    if type(_G.ChatFrame_OnHyperlinkShow) == "function" then
        hooksecurefunc("ChatFrame_OnHyperlinkShow", function(_, link, text)
            HandleLink(link, text)
        end)
    elseif type(_G.SetItemRef) == "function" then
        hooksecurefunc("SetItemRef", function(link, text)
            HandleLink(link, text)
        end)
    end
    if _G.ItemRefTooltip and type(_G.ItemRefTooltip.SetHyperlink) == "function" then
        hooksecurefunc(_G.ItemRefTooltip, "SetHyperlink", function(self, link)
            if type(link) == "string" and not H.Hidden(link) and link:sub(1, 8) == "xiusUrl:" then
                pcall(self.Hide, self)
            end
        end)
    end
end

-- Chat edit box attributes: channel / whisper details that go with a sent line.
function H.PlainAttr(value)
    if H.Hidden(value) then
        return nil
    end
    local kind = type(value)
    if kind == "string" or kind == "number" then
        return value
    end
    return nil
end

function H.ChatAttrs(editBox)
    local attrs = {}
    if not editBox or not editBox.GetAttribute then
        return attrs
    end
    local ok, kind = pcall(editBox.GetAttribute, editBox, "chatType")
    attrs.chatType = ok and H.PlainAttr(kind) or nil
    local ok2, tell = pcall(editBox.GetAttribute, editBox, "tellTarget")
    attrs.tellTarget = ok2 and H.PlainAttr(tell) or nil
    local ok3, channel = pcall(editBox.GetAttribute, editBox, "channelTarget")
    attrs.channelTarget = ok3 and H.PlainAttr(channel) or nil
    return attrs
end

function H.ChatBoxText(editBox)
    if not editBox or not editBox.GetText then
        return nil
    end
    local ok, text = pcall(editBox.GetText, editBox)
    if not ok then
        return nil
    end
    local line = H.SafeLine(text)
    return line
end

-- Runs after Blizzard's own text handling, so slash commands are already parsed.
function H.OnChatEditChanged(editBox, userInput)
    if not H.On("chatHistoryArrows") then
        return
    end
    local isUser = (not H.Hidden(userInput)) and userInput == true
    if isUser and State.chatBrowse and State.chatBrowse.box == editBox then
        State.chatBrowse = nil
    end
    local text = H.ChatBoxText(editBox)
    if text == nil then
        return
    end
    if text == "" then
        -- The player erased it by hand: nothing is waiting to be sent.
        -- A clear done by the game (after Enter) keeps the snapshot for the send hook.
        if isUser then
            State.chatSnap[editBox] = nil
        end
        return
    end
    State.chatSnap[editBox] = { text = text, attrs = H.ChatAttrs(editBox) }
end

-- Post-hook on ChatEdit_SendText / ChatFrameUtil.SendText. The snapshot holds the line as it
-- looked before Blizzard sent and cleared the box.
function H.OnChatSend(editBox)
    if not H.On("chatHistoryArrows") then
        return
    end
    if type(editBox) ~= "table" or not editBox.GetText then
        return
    end
    local snap = State.chatSnap[editBox]
    State.chatSnap[editBox] = nil
    local text, attrs
    if snap and snap.text and snap.text ~= "" then
        text = snap.text
        if find(text, "^%s*/") then
            attrs = snap.attrs
        else
            attrs = H.ChatAttrs(editBox)
        end
    else
        text = H.ChatBoxText(editBox)
        attrs = H.ChatAttrs(editBox)
    end
    if not text then
        return
    end
    text = match(text, "^%s*(.-)%s*$") or text
    if text == "" then
        return
    end
    attrs = attrs or {}
    local entry = {
        text = text,
        chatType = attrs.chatType or "SAY",
        tellTarget = attrs.tellTarget,
        channelTarget = attrs.channelTarget,
    }
    local list = State.chatSent
    local last = list[#list]
    State.chatBrowse = nil
    if last and last.text == entry.text and last.chatType == entry.chatType
        and last.tellTarget == entry.tellTarget and last.channelTarget == entry.channelTarget then
        return
    end
    list[#list + 1] = entry
    while #list > Data.CHAT_MAX_SENT do
        table.remove(list, 1)
    end
end

function H.RefreshChatHeader(editBox)
    local update = _G.ChatEdit_UpdateHeader
    if type(update) ~= "function" and type(_G.ChatFrameUtil) == "table" then
        update = _G.ChatFrameUtil.UpdateHeader
    end
    if type(update) == "function" then
        pcall(update, editBox)
    end
end

function H.RecallChat(editBox, entry)
    if not editBox or not entry then
        return
    end
    local text = entry.text or ""
    if editBox.SetAttribute then
        if entry.chatType then
            pcall(editBox.SetAttribute, editBox, "chatType", entry.chatType)
        end
        pcall(editBox.SetAttribute, editBox, "tellTarget", entry.tellTarget)
        pcall(editBox.SetAttribute, editBox, "channelTarget", entry.channelTarget)
    end
    editBox:SetText(text)
    H.RefreshChatHeader(editBox)
    local length = strlenutf8 and strlenutf8(text) or #text
    pcall(editBox.SetCursorPosition, editBox, length)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if H.ChatBoxText(editBox) == text then
                pcall(editBox.SetCursorPosition, editBox, length)
            end
        end)
    end
end

function H.CaptureDraft(editBox)
    local attrs = H.ChatAttrs(editBox)
    return {
        text = H.ChatBoxText(editBox) or "",
        chatType = attrs.chatType,
        tellTarget = attrs.tellTarget,
        channelTarget = attrs.channelTarget,
    }
end

function H.OnChatArrow(editBox, key)
    if not H.On("chatHistoryArrows") then
        return
    end
    key = H.PlainString(key)
    if key ~= "UP" and key ~= "DOWN" then
        return
    end
    local list = State.chatSent
    local browse = State.chatBrowse
    if browse and browse.box ~= editBox then
        browse = nil
        State.chatBrowse = nil
    end
    if key == "UP" then
        if #list == 0 then
            return
        end
        if not browse then
            browse = { box = editBox, pos = #list + 1, draft = H.CaptureDraft(editBox) }
            State.chatBrowse = browse
        end
        if browse.pos > 1 then
            browse.pos = browse.pos - 1
        end
        H.RecallChat(editBox, list[browse.pos])
    else
        if not browse then
            return
        end
        if browse.pos < #list then
            browse.pos = browse.pos + 1
            H.RecallChat(editBox, list[browse.pos])
        else
            H.RecallChat(editBox, browse.draft)
            State.chatBrowse = nil
        end
    end
end

-- Opening or closing chat always starts browse at the bottom of the session log.
function H.ResetChatBrowse(editBox)
    State.chatBrowse = nil
    if editBox and State.chatSnap then
        State.chatSnap[editBox] = nil
    end
end

-- Snapshot the readable line before Blizzard clears it on Enter.
function H.OnChatEnterPressed(editBox)
    if not H.On("chatHistoryArrows") then
        return
    end
    local text = H.ChatBoxText(editBox)
    if not text or text == "" then
        return
    end
    State.chatSnap[editBox] = { text = text, attrs = H.ChatAttrs(editBox) }
end

function H.OnChatActivate(editBox)
    H.ResetChatBrowse(editBox)
    H.PrepareChatEditBox(editBox)
end

function H.OnChatDeactivate(editBox)
    H.ResetChatBrowse(editBox)
end

function H.PrepareChatEditBox(editBox)
    if type(editBox) ~= "table" or not editBox.HookScript or not editBox.GetObjectType then
        return
    end
    local want = H.On("chatHistoryArrows")
    if not State.chatBoxHooked[editBox] then
        State.chatBoxHooked[editBox] = true
        pcall(editBox.HookScript, editBox, "OnTextChanged", H.OnChatEditChanged)
        pcall(editBox.HookScript, editBox, "OnArrowPressed", H.OnChatArrow)
        pcall(editBox.HookScript, editBox, "OnEnterPressed", H.OnChatEnterPressed)
        pcall(editBox.HookScript, editBox, "OnEditFocusGained", function(self)
            H.ResetChatBrowse(self)
            if self.SetAltArrowKeyMode and H.On("chatHistoryArrows") then
                State.chatArrowOwned[self] = true
                pcall(self.SetAltArrowKeyMode, self, false)
            end
        end)
        pcall(editBox.HookScript, editBox, "OnEscapePressed", function(self)
            H.ResetChatBrowse(self)
        end)
    end
    if editBox.SetAltArrowKeyMode then
        if want then
            State.chatArrowOwned[editBox] = true
            pcall(editBox.SetAltArrowKeyMode, editBox, false)
        elseif State.chatArrowOwned[editBox] then
            State.chatArrowOwned[editBox] = nil
            pcall(editBox.SetAltArrowKeyMode, editBox, true)
        end
    end
end

function H.SyncChatHistoryBoxes()
    for i = 1, H.ChatWindowCount() do
        local box = _G["ChatFrame" .. i .. "EditBox"]
        if box then
            H.PrepareChatEditBox(box)
        end
    end
    if not H.On("chatHistoryArrows") then
        State.chatBrowse = nil
    end
end

function H.SyncChatTools()
    H.SyncChatCopyButtons()
    H.SyncChatFade()
    H.SyncChatHistoryBoxes()
end

function H.InstallChatHooks()
    H.InstallChatUrlHooks()
    if State.chatHooksInstalled or type(hooksecurefunc) ~= "function" then
        return
    end
    State.chatHooksInstalled = true
    local function hookGlobal(name, fn)
        if type(_G[name]) == "function" then
            pcall(hooksecurefunc, name, fn)
        end
    end
    local function hookUtil(name, fn)
        local util = _G.ChatFrameUtil
        if type(util) == "table" and type(util[name]) == "function" then
            pcall(hooksecurefunc, util, name, fn)
        end
    end
    -- Newly popped-out whisper or chat tabs get the button and the history hooks.
    hookGlobal("FCF_OpenTemporaryWindow", H.SyncChatTools)
    hookGlobal("FCF_SetTemporaryWindowType", H.SyncChatTools)
    hookGlobal("FCF_OpenNewWindow", H.SyncChatTools)
    hookGlobal("ChatFrame_OnLoad", H.SyncChatTools)
    hookUtil("OpenTemporaryWindow", H.SyncChatTools)
    hookUtil("OpenNewWindow", H.SyncChatTools)
    hookUtil("OnLoad", H.SyncChatTools)
    hookGlobal("ChatEdit_SendText", H.OnChatSend)
    hookUtil("SendText", H.OnChatSend)
    -- Activate re-applies SetAltArrowKeyMode(false). Deactivate resets the browse index.
    hookGlobal("ChatEdit_ActivateChat", H.OnChatActivate)
    hookUtil("ActivateChat", H.OnChatActivate)
    hookGlobal("ChatEdit_DeactivateChat", H.OnChatDeactivate)
    hookUtil("DeactivateChat", H.OnChatDeactivate)
end

function QOL:ApplyChatTools()
    H.InstallChatHooks()
    H.SyncChatTools()
end

function QOL:Apply()
    H.DB()
    H.ApplyPresentation()
    H.ApplyObjectives()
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
    if _G.XiusCore and _G.XiusCore.SquareMinimap and _G.XiusCore.SquareMinimap.Apply then
        pcall(_G.XiusCore.SquareMinimap.Apply)
    end
    if self.ApplyChatTools then
        self:ApplyChatTools()
    end
    if self.ApplyLootVendorSettings then
        self:ApplyLootVendorSettings()
    end
    if ns.VendorSearch and ns.VendorSearch.Apply then
        ns.VendorSearch.Apply()
    end
    if self.ApplyTrainAllSettings then
        self:ApplyTrainAllSettings()
    end
    if self.ApplyRoleSettings then
        self:ApplyRoleSettings()
    end
    local afk = XiusUI.modules and XiusUI.modules.PvPAFK
    if afk and afk.Apply then
        afk:Apply()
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
    H.ApplyObjectives()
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
                H.QueueNameRepaint()
            end)
        end
        if type(TargetFrame_Update) == "function" then
            hooksecurefunc("TargetFrame_Update", function()
                H.PaintName(_G.TargetFrame, "target")
                H.QueueNameRepaint()
            end)
        end
        if type(FocusFrame_Update) == "function" then
            hooksecurefunc("FocusFrame_Update", function()
                H.PaintName(_G.FocusFrame, "focus")
                H.QueueNameRepaint()
            end)
        end
        local function HookRepaint(name)
            if type(_G[name]) == "function" then
                hooksecurefunc(name, function(frame)
                    H.RepaintUnitFrame(frame)
                end)
            end
        end
        HookRepaint("TargetFrame_CheckClassification")
        HookRepaint("TargetFrame_CheckFaction")
        HookRepaint("UnitFrame_Update")
        if type(TargetFrameMixin) == "table" and type(TargetFrameMixin.CheckClassification) == "function" then
            hooksecurefunc(TargetFrameMixin, "CheckClassification", function(frame)
                H.RepaintUnitFrame(frame)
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
    { "GROUP_ROSTER_UPDATE", "classNameBg" },
    { "PLAYER_TARGET_CHANGED", "classNameBg" },
    { "PLAYER_FOCUS_CHANGED", "classNameBg" },
    { "UNIT_FACTION", "classNameBg" },
    { "UNIT_NAME_UPDATE", "classNameBg" },
    { "NAME_PLATE_UNIT_ADDED", "classNameBg" },
    { "NAME_PLATE_UNIT_REMOVED", "classNameBg" },
    { "UPDATE_INVENTORY_DURABILITY", "durability" },
    { "PLAYER_EQUIPMENT_CHANGED", "durability" },
    { "UNIT_INVENTORY_CHANGED", "durability" },
}
State.optionalOn = {}


function QOL:SyncEvents()
    local roleActive = self.GetDefaultGroupRole and self:GetDefaultGroupRole() ~= "NONE"
    -- An event can be listed for several options. It stays on while any of them needs it.
    local wanted = State.wantedEvents
    if not wanted then
        wanted = {}
        State.wantedEvents = wanted
    end
    wipe(wanted)
    for i = 1, #Data.OPTIONAL do
        local event = Data.OPTIONAL[i][1]
        if H.On(Data.OPTIONAL[i][2]) then
            wanted[event] = true
        end
        if event == "GROUP_ROSTER_UPDATE" and (roleActive or H.HidePartyRaid()) then
            wanted[event] = true
        end
    end
    for i = 1, #Data.OPTIONAL do
        local event = Data.OPTIONAL[i][1]
        local want = wanted[event] == true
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
    if event == "ADDON_LOADED" and (loadedName == "Blizzard_ObjectiveTracker" or H.On("hideObjectives")) then
        H.ApplyObjectives()
    end
    if event == "ADDON_LOADED" and loadedName == "XiusCore" then
        H.DB()
        H.InstallHooks()
        if not State.emoteFilters then
            State.emoteFilters = true
            local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
            if addFilter then
                addFilter("CHAT_MSG_MONSTER_EMOTE", H.FilterEmote)
                addFilter("CHAT_MSG_EMOTE", H.FilterEmote)
            end
        end
        QOL:Apply()
    elseif event == "PLAYER_LOGIN" then
        QOL:Apply()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if H.On("hideObjectives") or State.objectivesPending then
            H.ApplyObjectives()
        end
        if State.presentationPending or State.paintPending then
            H.ApplyPresentation()
        elseif H.On("classNameBg") then
            H.PaintName(_G.PlayerFrame, "player")
            H.PaintName(_G.TargetFrame, "target")
            H.PaintName(_G.FocusFrame, "focus")
        end
        if H.On("classNameBg") then
            H.QueueNameRepaint()
        end
        -- Blizzard can reset Alt-arrow mode on zoning. Put Up/Down history back on.
        if H.SyncChatHistoryBoxes then
            H.SyncChatHistoryBoxes()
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
        if H.On("classNameBg") then
            H.PaintName(_G.PlayerFrame, "player")
            H.QueueNameRepaint()
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        H.PaintName(_G.TargetFrame, "target")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        H.PaintName(_G.FocusFrame, "focus")
    elseif event == "UNIT_FACTION" or event == "UNIT_NAME_UPDATE" then
        local watched = H.PlainString(first)
        if watched == "target" then
            H.PaintName(_G.TargetFrame, "target")
        elseif watched == "focus" then
            H.PaintName(_G.FocusFrame, "focus")
        elseif watched == "player" then
            H.PaintName(_G.PlayerFrame, "player")
        elseif watched and find(watched, "nameplate", 1, true) == 1 then
            local unitFrame = H.NameplateFrame(watched)
            if unitFrame then
                H.PaintName(unitFrame, watched)
            end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = H.PlainString(first)
        local unitFrame = unit and H.NameplateFrame(unit)
        if unitFrame then
            H.PaintName(unitFrame, unit)
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local unit = H.PlainString(first)
        if unit and State.namePlates[unit] then
            H.HideNamePlate(State.namePlates[unit])
            State.namePlates[unit] = nil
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
        if State.objectivesPending then
            H.ApplyObjectives()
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

H.TOOL_NAMES = {
    "mining pick", "skinning knife", "blacksmith hammer", "arclight spanner",
    "gyromatic micro-adjustor", "jeweler's kit", "runed copper rod", "runed silver rod",
    "runed golden rod", "runed truesilver rod", "runed arcanite rod", "fishing pole",
}

H.CLASS_WEAPONS = {
    WARRIOR = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [10] = true, [13] = true, [15] = true, [16] = true, [18] = true },
    PALADIN = { [0] = true, [1] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true },
    HUNTER = { [0] = true, [1] = true, [2] = true, [3] = true, [6] = true, [7] = true, [8] = true, [10] = true, [13] = true, [15] = true, [16] = true, [18] = true },
    ROGUE = { [0] = true, [2] = true, [3] = true, [4] = true, [7] = true, [13] = true, [15] = true, [16] = true, [18] = true },
    PRIEST = { [4] = true, [10] = true, [15] = true, [19] = true },
    SHAMAN = { [0] = true, [1] = true, [4] = true, [5] = true, [10] = true, [13] = true, [15] = true },
    MAGE = { [7] = true, [10] = true, [15] = true, [19] = true },
    WARLOCK = { [7] = true, [10] = true, [15] = true, [19] = true },
    DRUID = { [4] = true, [5] = true, [6] = true, [10] = true, [13] = true, [15] = true },
}

H.CLASS_ARMOR = {
    WARRIOR = { [1] = true, [2] = true, [3] = true, [4] = true, [6] = true },
    PALADIN = { [1] = true, [2] = true, [3] = true, [4] = true, [6] = true },
    HUNTER = { [1] = true, [2] = true, [3] = true },
    SHAMAN = { [1] = true, [2] = true, [3] = true, [6] = true },
    ROGUE = { [1] = true, [2] = true },
    DRUID = { [1] = true, [2] = true },
    PRIEST = { [1] = true },
    MAGE = { [1] = true },
    WARLOCK = { [1] = true },
}

function H.PlayerClass()
    if not UnitClass then
        return nil
    end
    local ok, _, eng = pcall(UnitClass, "player")
    if ok and not H.Hidden(eng) and type(eng) == "string" then
        return eng
    end
    return nil
end

function H.PlayerLevel()
    if not UnitLevel then
        return 1
    end
    local ok, lvl = pcall(UnitLevel, "player")
    return (ok and H.PlainNumber(lvl)) or 1
end

function H.ItemFacts(itemID, link)
    local name, quality, reqLevel, equipLoc, price, classID, subClassID
    local query = link or itemID
    if C_Item and C_Item.GetItemInfo then
        local ok, n, _, q, _, req, _, _, _, eq, _, vendor, cid, sid = pcall(C_Item.GetItemInfo, query)
        if ok then
            name, quality, reqLevel, equipLoc, price, classID, subClassID = n, q, req, eq, vendor, cid, sid
        end
    end
    if H.Hidden(name) then
        return nil
    end
    equipLoc = H.PlainString(equipLoc)
    classID = H.PlainNumber(classID)
    subClassID = H.PlainNumber(subClassID)
    if not classID and C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, eq, _, cid, sid = pcall(C_Item.GetItemInfoInstant, query)
        if ok then
            equipLoc = equipLoc or H.PlainString(eq)
            classID = H.PlainNumber(cid)
            subClassID = subClassID or H.PlainNumber(sid)
        end
    end
    return name, H.PlainNumber(quality), H.PlainNumber(reqLevel) or 0,
        equipLoc, H.PlainNumber(price) or 0, classID, subClassID
end

function H.QuestNeedsItem(itemID, name)
    local cache = XiusUI and XiusUI.UseService and XiusUI:UseService("QuestCache")
    local shared = cache and cache.FindItemObjective and not (cache.IsPending and cache:IsPending())
    if shared and cache:FindItemObjective(itemID, name) then return true end
    local guide = _G.XiusGuide
    if not shared and type(guide) == "table" and type(guide.ItemNeeded) == "function" then
        local ok, needed = pcall(guide.ItemNeeded, itemID, name)
        if ok and needed then
            return true
        end
    end
    local rxp = _G.RXPGuides
    if type(rxp) == "table" and type(rxp.activeItems) == "table" and itemID and rxp.activeItems[itemID] then
        return true
    end
    if shared then return false end
    if name and C_QuestLog and C_QuestLog.GetQuestObjectives and C_QuestLog.GetNumQuestLogEntries then
        local okN, entries = pcall(C_QuestLog.GetNumQuestLogEntries)
        entries = okN and H.PlainNumber(entries) or 0
        local needle = lower(name)
        for i = 1, entries do
            local qid
            if C_QuestLog.GetQuestIDForLogIndex then
                local okQ, id = pcall(C_QuestLog.GetQuestIDForLogIndex, i)
                qid = okQ and H.PlainNumber(id) or nil
            end
            if qid then
                local okO, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
                if okO and type(objs) == "table" and not H.Hidden(objs) then
                    for j = 1, #objs do
                        local obj = objs[j]
                        local text = type(obj) == "table" and obj.text or nil
                        if type(text) == "string" and not H.Hidden(text) and find(lower(text), needle, 1, true) then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

function H.InGearSet(itemID)
    local gear = _G.XiusGearSet
    if type(gear) == "table" and type(gear.SetsContainingItem) == "function" then
        local ok, text = pcall(gear.SetsContainingItem, itemID)
        if ok and text then
            return true
        end
    end
    local core = XiusUI
    if core and core.UseService then
        -- Gear set membership is also exposed on the addon global when loaded.
    end
    if itemID and _G.XiusGearSetDB then
        -- Saved sets are checked through the live addon when it is loaded.
    end
    return false
end

function H.IsProfessionTool(name, classID, subClassID)
    if classID == 2 and subClassID == 20 then
        return true
    end
    if type(name) ~= "string" then
        return false
    end
    local n = lower(name)
    for i = 1, #H.TOOL_NAMES do
        if find(n, H.TOOL_NAMES[i], 1, true) then
            return true
        end
    end
    return false
end

function H.IsUncollectedAppearance(itemID, link)
    local api = C_TransmogCollection
    local target = link or itemID
    if type(api) ~= "table" or not target then
        return false
    end
    if api.PlayerHasTransmogByItemInfo then
        local ok, has = pcall(api.PlayerHasTransmogByItemInfo, target)
        if ok and not H.Hidden(has) and type(has) == "boolean" then
            return not has
        end
    end
    if api.GetItemInfo then
        local ok, _, sourceID = pcall(api.GetItemInfo, target)
        sourceID = ok and H.PlainNumber(sourceID) or nil
        if sourceID and api.GetSourceInfo then
            local found, source = pcall(api.GetSourceInfo, sourceID)
            if found and not H.Hidden(source) and type(source) == "table"
                and not H.Hidden(source.isCollected) and type(source.isCollected) == "boolean" then
                return not source.isCollected
            end
        end
        if sourceID and api.PlayerHasTransmogItemModifiedAppearance then
            local found, has = pcall(api.PlayerHasTransmogItemModifiedAppearance, sourceID)
            return found and not H.Hidden(has) and has == false
        end
    end
    return false
end

function H.MarketCopper(itemID, link, count, unitPrice)
    count = H.PlainNumber(count) or 1
    local vendor = unitPrice and unitPrice > 0 and unitPrice * count or H.ItemSellPrice(itemID, link, count)
    if XiusUI and XiusUI.GetMarketPrice then
        local ok, price = pcall(XiusUI.GetMarketPrice, XiusUI, link or itemID)
        price = ok and H.PlainNumber(price) or nil
        if price then
            return max(vendor, price * count), vendor
        end
    end
    return vendor, vendor
end

function H.MustKeep(bag, slot, info, name, classID, subClassID, unitPrice)
    local itemID = info.itemID
    if info.hasLoot then
        return "Openable container"
    end
    if classID == 12 then
        return "Quest item"
    end
    if C_Container and C_Container.GetContainerItemQuestInfo then
        local ok, quest = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
        if ok and type(quest) == "table" and not H.Hidden(quest) and (not H.Hidden(quest.isQuestItem) and quest.isQuestItem or H.PlainNumber(quest.questID)) then
            return "Quest item"
        end
    end
    if H.QuestNeedsItem(itemID, name) then
        return "Needed by a quest or guide"
    end
    if H.InGearSet(itemID) then
        return "In a gear set"
    end
    if H.IsProfessionTool(name, classID, subClassID) then
        return "Profession tool"
    end
    local db = QOL:GetDB()
    if db and db.keepUncollectedAppearances ~= false and (classID == 2 or classID == 4)
        and H.IsUncollectedAppearance(itemID, info.hyperlink) then
        return "Uncollected appearance"
    end
    if classID == 7 then
        local threshold = db and H.PlainNumber(db.sellValueThreshold) or 10000
        if H.MarketCopper(itemID, info.hyperlink, info.stackCount, unitPrice) >= threshold then
            return "Above value threshold"
        end
    end
    return nil
end

function H.ClutterKind(info, name, quality, reqLevel, equipLoc, classID, subClassID)
    local db = QOL:GetDB()
    if not db then
        return nil
    end
    local class = H.PlayerClass()
    local level = H.PlayerLevel()
    if db.sellUnusedMats and classID == 7 and (subClassID == 5 or subClassID == 6 or subClassID == 8 or subClassID == 9) then
        local prof = nil
        if XiusUI and XiusUI.UseService then
            local ok, cache = pcall(XiusUI.UseService, XiusUI, "ProfessionCache")
            if ok then
                prof = cache
            end
        end
        if type(prof) == "table" and prof.GetRank then
            local keep = false
            if subClassID == 8 then
                keep = (prof:GetRank(nil, "Cooking") or 0) > 0
            elseif subClassID == 6 then
                keep = (prof:GetRank(nil, "Skinning") or 0) > 0 or (prof:GetRank(nil, "Leatherworking") or 0) > 0
            elseif subClassID == 5 then
                keep = (prof:GetRank(nil, "Tailoring") or 0) > 0
            elseif subClassID == 9 then
                keep = (prof:GetRank(nil, "Herbalism") or 0) > 0 or (prof:GetRank(nil, "Alchemy") or 0) > 0
            end
            if not keep then
                return "unused material"
            end
        end
    end
    if db.sellOtherClassReagents and classID == 5 and IsUsableItem then
        local ok, usable = pcall(IsUsableItem, info.hyperlink or info.itemID)
        if ok and usable == false then
            return "other class reagent"
        end
    end
    if db.sellUnusableGear and (classID == 2 or classID == 4) and quality and quality <= 1 then
        local armorSet = class and H.CLASS_ARMOR[class]
        if classID == 4 and armorSet and subClassID and subClassID > 0 and not armorSet[subClassID] then
            if equipLoc ~= "INVTYPE_CLOAK" and equipLoc ~= "INVTYPE_BODY" and equipLoc ~= "INVTYPE_TABARD" then
                return "unusable armor"
            end
        end
        local weaponSet = class and H.CLASS_WEAPONS[class]
        if classID == 2 and weaponSet and subClassID and not weaponSet[subClassID] then
            return "unusable weapon"
        end
    end
    if db.sellOutleveledConsumables and classID == 0 and reqLevel > 0 and reqLevel + 5 <= level then
        return "outleveled consumable"
    end
    if db.sellOutleveledWhiteGear and (classID == 2 or classID == 4) and quality == 1 and reqLevel > 0 and reqLevel + 5 <= level then
        return "outleveled white gear"
    end
    return nil
end

-- Returns true, stackSellPrice if the slot should be auto-sold.
function H.CheckJunkSlot(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if not ok or H.Hidden(info) or type(info) ~= "table" then
            return false, 0
        end
        if H.Blocked(info.isLocked) or H.Blocked(info.hasNoValue) or H.Hidden(info.itemID)
            or H.Hidden(info.hyperlink) or H.Hidden(info.stackCount) or H.Hidden(info.quality) or H.Hidden(info.hasLoot) then
            return false, 0
        end
        local name, quality, reqLevel, equipLoc, unitPrice, classID, subClassID = H.ItemFacts(info.itemID, info.hyperlink)
        if not name or not classID or H.MustKeep(bag, slot, info, name, classID, subClassID, unitPrice) then
            return false, 0
        end
        local db = QOL:GetDB()
        local grey = db and db.autoSellJunk and H.IsPoorQuality(info.quality or quality)
        local clutter = H.ClutterKind(info, name, quality or info.quality, reqLevel, equipLoc, classID, subClassID)
        if not grey and not clutter then
            return false, 0
        end
        return true, H.ItemSellPrice(info.itemID, info.hyperlink, info.stackCount)
    end
    return false, 0
end

function H.AutoSellPreview()
    local lines = {}
    local lastBag = H.BagSlotCount and H.BagSlotCount() or 4
    for bag = 0, lastBag do
        local slots = H.ContainerSlots and H.ContainerSlots(bag) or 0
        for slot = 1, slots do
            local sell, price = H.CheckJunkSlot(bag, slot)
            if sell then
                local link = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)
                lines[#lines + 1] = format("%s  %s", tostring(link or ("bag " .. bag .. " slot " .. slot)), H.CoinString(price or 0))
            end
        end
    end
    return lines
end

function H.UseBagItem(bag, slot)
    if C_Container and C_Container.UseContainerItem then
        C_Container.UseContainerItem(bag, slot)
    end
end

function H.MerchantIsOpen()
    return H.FrameShown(MerchantFrame)
end

local function LootSettingsDB()
    local loot = _G.XiusLoot
    if type(loot) == "table" and type(loot.IsPerCharacterProfile) == "function" then
        local ok, perChar = pcall(loot.IsPerCharacterProfile, loot)
        if ok and perChar and type(_G.XiusLootCharDB) == "table" then
            return _G.XiusLootCharDB
        end
    end
    local core = XiusUI
    if core and type(core.ProfileMode) == "function" then
        local ok, mode = pcall(core.ProfileMode, core)
        if ok and mode == "character" and type(_G.XiusLootCharDB) == "table" then
            return _G.XiusLootCharDB
        end
    end
    return _G.XiusLootDB
end

local function ShouldYieldToMasterLooter()
    local ldb = LootSettingsDB()
    local mods = type(ldb) == "table" and ldb.modules
    if type(mods) ~= "table" or not mods.autoLoot then
        return false
    end
    local method, mlParty, mlRaid
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local ok, m, p, r = pcall(C_PartyInfo.GetLootMethod)
        if ok then method, mlParty, mlRaid = m, p, r end
    elseif _G.GetLootMethod then
        local ok, m, p, r = pcall(_G.GetLootMethod)
        if ok then method, mlParty, mlRaid = m, p, r end
    end
    if H.Hidden(method) then
        return false
    end
    local isMaster = (method == "master") or (method == 2)
    if not isMaster then
        return false
    end
    if not H.Hidden(mlParty) and mlParty == 0 then
        return true
    end
    if not H.Hidden(mlRaid) and type(mlRaid) == "number" and mlRaid > 0 and UnitIsUnit then
        local ok, isMe = pcall(UnitIsUnit, "raid" .. mlRaid, "player")
        if ok and not H.Hidden(isMe) and isMe then
            return true
        end
    end
    return false
end

local function XiusLootFastLootOn()
    local loot = _G.XiusLoot
    if type(loot) == "table" and type(loot.IsModuleEnabled) == "function" then
        local ok, on = pcall(loot.IsModuleEnabled, "fastLoot")
        if ok and on then
            return true
        end
    end
    local ldb = LootSettingsDB()
    local mods = type(ldb) == "table" and ldb.modules
    return type(mods) == "table" and mods.fastLoot == true
end

function H.ShouldAutoLoot()
    if not H.OptionOn("fasterLoot") then
        return false
    end
    -- Xius Loot owns gathering-safe fast loot when that module is on.
    if XiusLootFastLootOn() then
        return false
    end
    -- Yield to XiusLoot Master Looter rules so LootSlot() never races GiveMasterLoot().
    if ShouldYieldToMasterLooter() then
        return false
    end
    -- Holding Shift (or the configured AUTOLOOTTOGGLE key) keeps the loot window open.
    if H.ShiftDown() then
        return false
    end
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
    -- Wait one frame so gathering trackers can read the open loot window.
    if not State.lootDeferred and C_Timer and C_Timer.After then
        State.lootDeferred = true
        C_Timer.After(0, function()
            State.lootDeferred = false
            H.FastLoot()
        end)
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
    if H.ShiftDown() then
        return
    end
    if H.InFight() then
        State.merchantQueued = true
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
    if mode == "guild" and CanGuildBankRepair then
        local guildOk, canGuild = pcall(CanGuildBankRepair)
        if guildOk and not H.Hidden(canGuild) and canGuild then
            -- Verify guild withdrawal limit and bank balance before issuing a guild repair
            -- (RepairAllItems is asynchronous; GetRepairAllCost won't reflect it same-frame).
            local withdrawLimit
            if GetGuildBankWithdrawMoney then
                local wOk, wVal = pcall(GetGuildBankWithdrawMoney)
                if wOk then
                    withdrawLimit = H.PlainNumber(wVal)
                end
            end
            local guildMoney
            if GetGuildBankMoney then
                local gOk, gVal = pcall(GetGuildBankMoney)
                if gOk then
                    guildMoney = H.PlainNumber(gVal)
                end
            end
            local available = cost
            if withdrawLimit ~= nil and withdrawLimit >= 0 then
                available = withdrawLimit
            end
            if guildMoney ~= nil and guildMoney < available then
                available = guildMoney
            end
            if available >= cost then
                if pcall(RepairAllItems, true) then
                    QOL:Print("Repaired from the guild bank for " .. H.CoinString(cost) .. ".")
                    return
                end
            end
        end
    end

    money = H.PlainNumber(GetMoney and GetMoney()) or money
    if money < cost then
        QOL:Print("Not enough gold to repair (" .. H.CoinString(cost) .. ").")
        return
    end
    if pcall(RepairAllItems) then
        if mode == "guild" then
            QOL:Print("Guild bank repair unavailable. Repaired with personal gold for " .. H.CoinString(cost) .. ".")
        else
            QOL:Print("Repaired for " .. H.CoinString(cost) .. ".")
        end
    end
end

function H.SellJunkAndRepair()
    if State.sellingJunk or not H.MerchantIsOpen() then
        return
    end
    if not (H.OptionOn("autoSellJunk") or H.OptionOn("sellUnusedMats") or H.OptionOn("sellOtherClassReagents")
        or H.OptionOn("sellUnusableGear") or H.OptionOn("sellOutleveledConsumables") or H.OptionOn("sellOutleveledWhiteGear")) then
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
                local sell, price = H.CheckJunkSlot(row.bag, row.slot)
                if not State.seenSlots[slotKey] and sell then
                    if batchSold < Data.SELL_BATCH_LIMIT then
                        State.seenSlots[slotKey] = true
                        if pcall(H.UseBagItem, row.bag, row.slot) then
                            batchSold = batchSold + 1
                            totalSold = totalSold + 1
                            totalValue = totalValue + (price or 0)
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
    local want = H.OptionOn("autoRepair") or H.OptionOn("autoSellJunk") or H.OptionOn("sellUnusedMats")
        or H.OptionOn("sellOtherClassReagents") or H.OptionOn("sellUnusableGear")
        or H.OptionOn("sellOutleveledConsumables") or H.OptionOn("sellOutleveledWhiteGear")
    if want == State.merchantEvents then
        return
    end
    State.merchantEvents = want
    if want then
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_SHOW")
        if _G.MerchantFrame and _G.MerchantFrame:IsShown() then
            pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
        end
    else
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_SHOW")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_UPDATE")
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
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "LOOT_CLOSED")
        H.FastLoot()
    elseif event == "LOOT_CLOSED" then
        State.lastLootAt = 0
        State.lootBusy = false
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "LOOT_CLOSED")
    elseif event == "MERCHANT_SHOW" then
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
        pcall(State.qolEventFrame.RegisterEvent, State.qolEventFrame, "MERCHANT_UPDATE")
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, H.HandleMerchantVisit)
        else
            H.HandleMerchantVisit()
        end
    elseif event == "MERCHANT_CLOSED" then
        State.merchantQueued = false
        State.sellingJunk = false
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_CLOSED")
        pcall(State.qolEventFrame.UnregisterEvent, State.qolEventFrame, "MERCHANT_UPDATE")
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

if XiusUI and XiusUI.AddItemTooltipHandler then
    XiusUI:AddItemTooltipHandler("XiusAutoSell", 40, function(tooltip, data)
        if H.Hidden(tooltip) or not tooltip or H.Hidden(data) or type(data) ~= "table" then
            return
        end
        if not (H.OptionOn("autoSellJunk") or H.OptionOn("sellUnusedMats") or H.OptionOn("sellOtherClassReagents")
        or H.OptionOn("sellUnusableGear") or H.OptionOn("sellOutleveledConsumables") or H.OptionOn("sellOutleveledWhiteGear")) then return end
        local link = data.hyperlink
        if type(link) ~= "string" or H.Hidden(link) then
            return
        end
        local bag, slot = data.bag, data.slot
        if H.Hidden(bag) or H.Hidden(slot) then return end
        if type(bag) ~= "number" or type(slot) ~= "number" then
            local id = tonumber(link:match("item:(%d+)") or "")
            if not id then return end
            local inv = XiusUI.UseService and XiusUI:UseService("InventoryCache")
            if inv and inv.Find then
                local rows = inv:Find(id)
                if not rows then return end
                for i = 1, #rows do
                    local row = rows[i]
                    if row.where == "bag" and row.link == link then
                        bag, slot = row.bag, row.slot
                        break
                    end
                end
                if not bag then return end
            else
                local lastBag = H.BagSlotCount()
                for b = 0, lastBag do
                    local slots = H.ContainerSlots(b)
                    for s = 1, slots do
                        local bagLink = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(b, s)
                        if not H.Hidden(bagLink) and bagLink == link then
                            bag, slot = b, s
                            break
                        end
                    end
                    if type(bag) == "number" and type(slot) == "number" then
                        break
                    end
                end
            end
        end
        if type(bag) == "number" and type(slot) == "number" then
            local current = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)
            if H.Hidden(current) or current ~= link then return end
            local sell = H.CheckJunkSlot(bag, slot)
            if sell then
                tooltip:AddLine("Auto-sell: flagged for the next vendor visit", 0.85, 0.72, 0.35)
            end
        end
    end)
end

if type(SlashCmdList) == "table" and not SlashCmdList.XIUSSELL then
    local taken = false
    for name in pairs(SlashCmdList) do
        local index = 1
        while true do
            local bound = _G["SLASH_" .. name .. index]
            if type(bound) ~= "string" then
                break
            end
            if bound == "/xsell" then
                taken = true
            end
            index = index + 1
        end
    end
    if not taken then
        _G.SLASH_XIUSSELL1 = "/xsell"
        SlashCmdList.XIUSSELL = function(msg)
            msg = lower(tostring(msg or ""))
            if msg ~= "" and msg ~= "list" then
                QOL:Print("Usage: /xsell list")
                return
            end
            local lines = H.AutoSellPreview()
            if #lines == 0 then
                QOL:Print("Nothing is flagged for auto-sell.")
                return
            end
            QOL:Print("Auto-sell preview:")
            for i = 1, #lines do
                QOL:Print(lines[i])
            end
        end
    end
end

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
    if XiusCore and XiusCore.IsForeverClient and XiusCore:IsForeverClient() then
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
