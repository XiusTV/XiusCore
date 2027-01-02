local addonName, ns = ...

--[[
    Account Gold
    Remembers each character's gold in the account-wide XiusUIDB.accountGold.characters
    root table and shows the account breakdown when hovering bag coins.
    Keys are canonical "CharacterName-NormalizedRealm" (Forever keeps "First Surname").
    Purse reads follow the same rule TradeSkillMaster uses: GetMoney() per character,
    and a login 0 is retried for 30 seconds before it is saved.
]]

local AG = {}
AG.VERSION = "1.5.0"
-- Money is unreliable on ADDON_LOADED; only persist 0 after PLAYER_MONEY this session.
AG.moneySeen = false
AG.worldReady = false
-- Last readable purse this session. Logout and login 0-reads must not wipe it.
AG.lastGoodMoney = nil
-- TradeSkillMaster waits up to 30 one-second retries before recording GetMoney()==0.
AG.zeroTries = 0
AG.zeroRetriesDone = false
AG.zeroRetryQueued = false

-- Exact ## SavedVariables: name from XiusCore.toc / XiusCore_Forever.toc.
local SV_NAME = "XiusUIDB"

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local select = select
local pcall = pcall
local floor = math.floor
local format = string.format
local find = string.find
local match = string.match
local gsub = string.gsub
local lower = string.lower
local upper = string.upper
local sort = table.sort
local time = time
local wipe = wipe or function(target)
    for key in pairs(target) do
        target[key] = nil
    end
end

local GOLD_R, GOLD_G, GOLD_B = 1, 209 / 255, 0
local MUTED_R, MUTED_G, MUTED_B = 110 / 255, 115 / 255, 128 / 255

local hooked = {}
local tipBusy = false
local dirty = false
local waiting = false
local retryCount = 0
local retryQueued = false
local divider
local ClearAccountGoldTooltip

local SETTINGS_KEYS = {
    enabled = true,
    showAllRealms = true,
    showLastNames = true,
    hideZero = true,
    characters = true,
}

local function Hidden(value)
    return XiusUI.Hidden and XiusUI:Hidden(value)
end

local function ReadableString(value)
    local core = XiusCore or XiusUI
    local text
    if core and core.UseService then
        if AG.secrets == nil then
            AG.secrets = core:UseService("SecretValue") or false
        end
        if AG.secrets then
            text = AG.secrets:ReadableString(value, "")
        end
    end
    if text == nil and XiusUI and XiusUI.ReadableString then
        text = XiusUI:ReadableString(value, "")
    end
    if text == nil then
        if Hidden(value) then
            return nil
        end
        local ok, kind = pcall(type, value)
        if not ok or kind ~= "string" then
            return nil
        end
        text = value
    end
    local emptyOk, empty = pcall(function()
        return text == ""
    end)
    if not emptyOk or empty then
        return nil
    end
    return text
end

local function ReadableNumber(value)
    if Hidden(value) then
        return nil
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "number" then
        return nil
    end
    return value
end

local function IsCamwowShard(realm)
    realm = ReadableString(realm)
    if not realm then
        return false
    end
    return find(upper(realm), "^CAMWOW") ~= nil
end

local function IsForeverClient(realm)
    if IsCamwowShard(realm) then
        return true
    end
    if XiusCore and XiusCore.IsForeverClient and XiusCore:IsForeverClient() then
        return true
    end
    if GetRealmName then
        local ok, currentRealm = pcall(GetRealmName)
        if ok and IsCamwowShard(currentRealm) then
            return true
        end
    end
    return false
end

-- Strips WoW Forever shard suffixes (e.g. "CAMWOW US2 Realm 15 PvE", "Realm - 15", "#15")
-- and normalizes to a stable lowercase alphanumeric base realm identifier.
local function NormalizeBaseRealm(realm)
    realm = ReadableString(realm)
    if not realm then
        return ""
    end
    local s = lower(realm)
    s = gsub(s, "%s+realm%s*%d+", "")
    s = gsub(s, "%s*%-%s*%d+$", "")
    s = gsub(s, "%s*#%d+$", "")
    s = gsub(s, "[%s%-']", "")
    if s == "" then
        s = lower(gsub(realm, "[%s%-']", ""))
    end
    return s
end

local function IsValidCharName(name)
    name = ReadableString(name)
    return name ~= nil and name ~= "Unknown" and name ~= UNKNOWNOBJECT
end

local function SafeClassToken(raw)
    raw = ReadableString(raw)
    if not raw then
        return ""
    end
    return upper(raw)
end

local function SafeMoney(entry)
    local m = tonumber(entry.money)
    if m == nil then
        m = tonumber(entry.gold)
    end
    if m == nil then
        m = tonumber(entry.copper)
    end
    m = m or 0
    if m < 0 then
        m = 0
    end
    return floor(m + 0.5)
end

local function SafeUpdated(entry)
    return tonumber(entry.updated) or tonumber(entry.lastSeen) or tonumber(entry.lastUpdated) or 0
end

local function MakeCharKey(fullName, normBaseRealm)
    if normBaseRealm and normBaseRealm ~= "" then
        return fullName .. "-" .. normBaseRealm
    end
    return fullName
end

local function FirstWord(text)
    text = ReadableString(text)
    if not text then
        return ""
    end
    return match(text, "^(%S+)") or text
end

local function RestAfterFirstWord(text)
    text = ReadableString(text)
    if not text then
        return ""
    end
    return match(text, "^%S+%s+(.+)$") or ""
end

local function PrettySurname(value)
    value = ReadableString(value)
    if not value then
        return ""
    end
    -- Capitalize the first letter cleanly (war -> War) without lowercasing the rest.
    return upper(string.sub(value, 1, 1)) .. string.sub(value, 2)
end

-- Forever often stored the surname in entry.realm / the Name-Surname key (Xius-war).
-- Real realm labels usually contain spaces or tokens like camwow / realm / classic / beta.
local function LooksLikeForeverSurname(value)
    value = ReadableString(value)
    if not value then
        return false
    end
    local s = lower(value)
    if find(s, "camwow", 1, true) or find(s, "realm", 1, true)
        or find(s, "classic", 1, true) or find(s, "beta", 1, true)
        or find(s, "pv[ep]", 1) then
        return false
    end
    if find(value, " ", 1, true) or find(value, "-", 1, true) then
        return false
    end
    -- Single token surnames like War, Druid, Bloodfury.
    return match(value, "^[%a']+$") ~= nil
end

local function SurnameFromStoredFields(candidate, entryKey)
    if type(candidate) ~= "table" then
        return ""
    end
    local lastName = ReadableString(candidate.lastName) or ReadableString(candidate.surname) or ""
    if lastName ~= "" then
        return PrettySurname(lastName)
    end

    local realmField = ReadableString(candidate.realm) or ""
    if LooksLikeForeverSurname(realmField) then
        return PrettySurname(realmField)
    end

    local normField = ReadableString(candidate.normalizedRealm) or ""
    if LooksLikeForeverSurname(normField) then
        return PrettySurname(normField)
    end

    local keyText = ReadableString(entryKey)
    if keyText then
        local namePart, suffix = match(keyText, "^([^%-]+)%-(.+)$")
        if namePart and suffix and LooksLikeForeverSurname(suffix) then
            local first = ReadableString(candidate.firstName) or ReadableString(candidate.name)
            first = first and FirstWord(first) or nil
            if not first or lower(namePart) == lower(first) then
                return PrettySurname(suffix)
            end
        end
    end
    return ""
end

-- Resolve Forever "First Last" vs legacy rows that stuffed the surname into realm / key.
local function ResolveNameParts(candidate, entryKey)
    if type(candidate) ~= "table" then
        return nil
    end
    local fullName = ReadableString(candidate.fullName)
    local firstName = ReadableString(candidate.firstName)
    local lastName = ReadableString(candidate.lastName) or ReadableString(candidate.surname) or ""
    local name = ReadableString(candidate.name)

    if fullName and find(fullName, " ", 1, true) then
        if not firstName then
            firstName = FirstWord(fullName)
        end
        if lastName == "" then
            lastName = RestAfterFirstWord(fullName)
        end
    elseif name and find(name, " ", 1, true) then
        fullName = name
        if not firstName then
            firstName = FirstWord(name)
        end
        if lastName == "" then
            lastName = RestAfterFirstWord(name)
        end
    end

    if not firstName then
        firstName = name or fullName
    end
    if not IsValidCharName(firstName) then
        return nil
    end

    if lastName == "" then
        lastName = SurnameFromStoredFields(candidate, entryKey)
    else
        lastName = PrettySurname(lastName)
    end

    if lastName ~= "" then
        fullName = firstName .. " " .. lastName
    else
        fullName = fullName or firstName
    end
    return fullName, firstName, lastName
end

local function EntryDisplayName(entry, showLastNames, entryKey)
    if type(entry) ~= "table" then
        return "Unknown"
    end
    local fullName, firstName, lastName = ResolveNameParts(entry, entryKey)
    firstName = firstName or FirstWord(entry.name) or entry.name or "Unknown"
    if showLastNames ~= false then
        if lastName and lastName ~= "" then
            return firstName .. " " .. lastName
        end
        return fullName or firstName
    end
    return firstName
end

local function IsCurrentCharacterKey(entryKey, currentKeys)
    entryKey = ReadableString(entryKey)
    if not entryKey or type(currentKeys) ~= "table" then
        return false
    end
    return currentKeys[entryKey] == true or currentKeys[lower(entryKey)] == true
end

local function MergeCharEntry(chars, candidate, fallbackRealm, entryKey)
    if type(chars) ~= "table" or type(candidate) ~= "table" then
        return
    end
    local fullName, firstName, lastName = ResolveNameParts(candidate, entryKey)
    if not fullName then
        return
    end
    local realm = ReadableString(candidate.realm) or ReadableString(fallbackRealm) or ""
    local normRealm
    local key
    -- Legacy Forever rows keyed Name-Surname with the surname stuck in realm (Xius-war).
    -- Keep that key shape so existing SavedVariables and "You" matching stay stable.
    if lastName ~= "" and LooksLikeForeverSurname(realm) then
        normRealm = NormalizeBaseRealm(lastName)
        key = MakeCharKey(firstName, normRealm)
    else
        local storedNorm = ReadableString(candidate.normalizedRealm)
        local normSource = (storedNorm and not LooksLikeForeverSurname(storedNorm)) and storedNorm
            or realm
        if LooksLikeForeverSurname(normSource) then
            normSource = lastName
        end
        normRealm = NormalizeBaseRealm(normSource)
        key = MakeCharKey(fullName, normRealm)
    end
    local foreverRow = IsForeverClient(realm) or LooksLikeForeverSurname(realm)
    if foreverRow then
        -- Single-realm Forever: one key per character name ("Xius War"), not Name-Realm.
        key = fullName
        if realm == "" or LooksLikeForeverSurname(realm) then
            realm = "Forever"
        end
        normRealm = NormalizeBaseRealm(realm)
        if normRealm == "" then
            normRealm = "forever"
        end
    end
    local candUpdated = SafeUpdated(candidate)
    local candMoney = SafeMoney(candidate)
    local existing = chars[key]
    if type(existing) == "table" then
        local exMoney = SafeMoney(existing)
        local exUpdated = SafeUpdated(existing)
        -- Never let an unconfirmed 0c login stub replace a saved balance.
        if candMoney == 0 and candidate.confirmed ~= true and exMoney > 0 then
            if existing.confirmed ~= true then
                existing.confirmed = true
            end
            return
        end
        -- Legacy key migration: a row with real gold always beats a 0c row under the
        -- normalized key, so the balance and class are copied across, never zeroed.
        local candidateHasGold = candMoney > 0 and exMoney <= 0
        if not candidateHasGold then
            if exUpdated > candUpdated or (exUpdated == candUpdated and exMoney >= candMoney) then
                -- Existing row wins, but still inherit class/faction from the legacy row.
                if SafeClassToken(existing.class) == "" then
                    local legacyClass = SafeClassToken(candidate.class or candidate.classFile)
                    if legacyClass ~= "" then
                        existing.class = legacyClass
                    end
                end
                if (ReadableString(existing.faction) or "") == "" then
                    local legacyFaction = ReadableString(candidate.faction)
                    if legacyFaction then
                        existing.faction = legacyFaction
                    end
                end
                return
            end
        end
    end
    local cls = SafeClassToken(candidate.class or candidate.classFile)
    if cls == "" and type(existing) == "table" then
        cls = SafeClassToken(existing.class)
    end
    local faction = ReadableString(candidate.faction) or ""
    if faction == "" and type(existing) == "table" then
        faction = ReadableString(existing.faction) or ""
    end
    -- Store only plain Lua primitives so WoW SavedVariables serialization never fails.
    chars[key] = {
        name = ReadableString(fullName) or "",
        fullName = ReadableString(fullName) or "",
        firstName = ReadableString(firstName) or "",
        lastName = ReadableString(lastName) or "",
        realm = ReadableString(realm) or "",
        normalizedRealm = ReadableString(normRealm) or "",
        class = cls,
        faction = faction,
        copper = candMoney,
        money = candMoney,
        updated = candUpdated,
        confirmed = candMoney > 0 or candidate.confirmed == true or false,
    }
end

function AG:PruneZeroStubs(chars)
    if type(chars) ~= "table" then
        return
    end
    for entryKey, entry in pairs(chars) do
        if type(entry) == "table" and SafeMoney(entry) <= 0 and entry.confirmed ~= true then
            chars[entryKey] = nil
        end
    end
end

local function ExtractFromLegacyTable(chars, source)
    if type(source) ~= "table" then
        return
    end
    if type(source.characters) == "table" then
        for k, v in pairs(source.characters) do
            if type(v) == "table" then
                if IsValidCharName(v.name) then
                    MergeCharEntry(chars, v, nil, ReadableString(k))
                else
                    -- Nested realm -> charKey -> entry format
                    for innerKey, inner in pairs(v) do
                        if type(inner) == "table" and IsValidCharName(inner.name) then
                            MergeCharEntry(chars, inner, ReadableString(k), ReadableString(innerKey))
                        end
                    end
                end
            end
        end
    end
    for k, v in pairs(source) do
        if not SETTINGS_KEYS[k] and type(v) == "table" and IsValidCharName(v.name) then
            MergeCharEntry(chars, v, nil, ReadableString(k))
        end
    end
end

-- Collapse only true duplicates: same full name + same normalized realm base.
-- "Xius War" and "Xius Druid" stay as separate characters.
local function DeduplicateCharacters(chars)
    local normalized = {}
    local byIdentity = {}

    for existingKey, entry in pairs(chars) do
        if type(entry) == "table" then
            MergeCharEntry(normalized, entry, nil, existingKey)
        end
    end

    for key, entry in pairs(normalized) do
        local fullName = entry.fullName or entry.name
        local normRealm = ReadableString(entry.normalizedRealm) or NormalizeBaseRealm(entry.realm)
        local identity = lower(ReadableString(fullName) or "") .. "\0" .. (ReadableString(normRealm) or "")
        local prev = byIdentity[identity]
        if not prev then
            byIdentity[identity] = { key = key, entry = entry }
        else
            local takeNew = SafeUpdated(entry) > SafeUpdated(prev.entry)
                or (SafeUpdated(entry) == SafeUpdated(prev.entry) and SafeMoney(entry) > SafeMoney(prev.entry))
            if takeNew then
                normalized[prev.key] = nil
                byIdentity[identity] = { key = key, entry = entry }
            else
                normalized[key] = nil
            end
        end
    end

    wipe(chars)
    for key, entry in pairs(normalized) do
        -- Prefer the higher copper value; never keep a duplicate zero stub.
        local copper = SafeMoney(entry)
        entry.copper = copper
        entry.money = copper
        chars[key] = entry
    end
end

local migratedRoot

local function AccountGoldRoot()
    local root = _G[SV_NAME]
    if type(root) ~= "table" then
        root = {}
        _G[SV_NAME] = root
    end
    -- Keep the plain global alias in sync for other Core modules.
    XiusUIDB = root
    return root
end

function AG:GetDB()
    local root = AccountGoldRoot()
    -- Non-destructive defaults only — never replace an existing accountGold table.
    if type(root.accountGold) ~= "table" then
        root.accountGold = {}
    end
    local db = root.accountGold
    if type(db.characters) ~= "table" then
        db.characters = {}
    end

    if migratedRoot ~= db then
        migratedRoot = db
        local chars = db.characters

        -- Migrate any flat entries directly on accountGold into db.characters
        for k, v in pairs(db) do
            if not SETTINGS_KEYS[k] and type(v) == "table" and IsValidCharName(v.name) then
                MergeCharEntry(chars, v, nil, ReadableString(k))
                db[k] = nil
            end
        end

        -- Merge legacy XiusCoreDB.accountGold into XiusUIDB.accountGold.characters
        if type(XiusCoreDB) == "table" and type(XiusCoreDB.accountGold) == "table" and XiusCoreDB.accountGold ~= db then
            local old = XiusCoreDB.accountGold
            if db.enabled == nil and old.enabled ~= nil then
                db.enabled = old.enabled and true or false
            end
            if db.showAllRealms == nil and old.showAllRealms ~= nil then
                db.showAllRealms = old.showAllRealms and true or false
            end
            if db.hideZero == nil and old.hideZero ~= nil then
                db.hideZero = old.hideZero and true or false
            end
            if db.showLastNames == nil and old.showLastNames ~= nil then
                db.showLastNames = old.showLastNames and true or false
            end
            ExtractFromLegacyTable(chars, old)
            -- Clear legacy XiusCoreDB copy once migrated so removed/stale characters never resurrect on reload.
            XiusCoreDB.accountGold = nil
        end

        DeduplicateCharacters(chars)

        -- Backfill copper alongside legacy money fields (non-destructive).
        for _, entry in pairs(chars) do
            if type(entry) == "table" then
                local copper = SafeMoney(entry)
                entry.copper = copper
                entry.money = copper
                if copper > 0 then
                    entry.confirmed = true
                end
            end
        end
        -- Drop 0c placeholders created before gold had loaded. Real empty
        -- purses are marked confirmed when a settled money event saves them.
        AG:PruneZeroStubs(chars)
    end

    if db.enabled == nil then
        db.enabled = true
    end
    if db.showAllRealms == nil then
        db.showAllRealms = true
    end
    if db.showLastNames == nil then
        db.showLastNames = true
    end
    if db.hideZero == nil then
        db.hideZero = false
    end
    return db
end

function AG:ResetSettings()
    local db = self:GetDB()
    db.enabled = true
    db.showAllRealms = true
    db.showLastNames = true
    db.hideZero = false
    if self.SyncEvents then
        self:SyncEvents()
    end
end

-- Forever: UnitName / UnitFullName return firstName, surname (NOT realm).
-- Realm must come from GetRealmName / GetNormalizedRealmName independently.
local function LooksLikeSameRealm(value, realm, normalizedRealm)
    value = ReadableString(value)
    if not value then
        return false
    end
    local valueNorm = NormalizeBaseRealm(value)
    if valueNorm ~= "" then
        if realm and valueNorm == NormalizeBaseRealm(realm) then
            return true
        end
        if normalizedRealm and valueNorm == NormalizeBaseRealm(normalizedRealm) then
            return true
        end
    end
    if realm and lower(value) == lower(realm) then
        return true
    end
    if normalizedRealm and lower(value) == lower(normalizedRealm) then
        return true
    end
    return false
end

local function PlayerIdentity()
    local realm, normalizedRealm
    if GetRealmName then
        local ok, r = pcall(GetRealmName)
        if ok then
            realm = ReadableString(r)
        end
    end
    if GetNormalizedRealmName then
        local ok, r = pcall(GetNormalizedRealmName)
        if ok then
            normalizedRealm = ReadableString(r)
        end
    end
    if not realm and normalizedRealm then
        realm = normalizedRealm
    end

    local forever = IsForeverClient(realm)
    local firstName, lastName

    -- Forever: GetUnitName returns the complete "First Surname" string.
    if GetUnitName then
        local ok, raw = pcall(GetUnitName, "player", false)
        if ok then
            local full = ReadableString(raw)
            if full then
                full = gsub(full, "%s*%(%*%)$", "")
                if find(full, " ", 1, true) then
                    firstName = FirstWord(full)
                    lastName = RestAfterFirstWord(full)
                else
                    firstName = full
                end
            end
        end
    end

    local function ApplyNamePair(n, second)
        n = ReadableString(n)
        second = ReadableString(second)
        if not n then
            return
        end
        if find(n, " ", 1, true) then
            if not firstName then
                firstName = FirstWord(n)
            end
            if not lastName or lastName == "" then
                lastName = RestAfterFirstWord(n)
            end
            return
        end
        if not firstName then
            firstName = n
        end
        if not second or second == "" then
            return
        end
        -- Forever: second return is surname. Retail: second return is usually the realm.
        if LooksLikeSameRealm(second, realm, normalizedRealm) then
            return
        end
        if forever then
            if not lastName or lastName == "" then
                lastName = second
            end
        elseif not realm then
            realm = second
        end
    end

    if UnitNameUnmodified then
        local ok, n, second = pcall(UnitNameUnmodified, "player")
        if ok then
            ApplyNamePair(n, second)
        end
    end
    if UnitName then
        local ok, n, second = pcall(UnitName, "player")
        if ok then
            ApplyNamePair(n, second)
        end
    end
    if UnitFullName then
        local ok, n, second = pcall(UnitFullName, "player")
        if ok then
            ApplyNamePair(n, second)
        end
    end

    -- Optional Forever presentation helper — does not change capture, only confirms surnames exist.
    if forever and (not lastName or lastName == "") and C_PlayerInfo and C_PlayerInfo.GetFullName then
        local ok, full = pcall(C_PlayerInfo.GetFullName)
        if ok then
            full = ReadableString(full)
            if full and find(full, " ", 1, true) then
                firstName = firstName or FirstWord(full)
                lastName = RestAfterFirstWord(full)
            end
        end
    end

    if not IsValidCharName(firstName) then
        return nil
    end

    -- Forever can resolve surname a moment after login. Keep first-name-only
    -- until the last name arrives — never bail just because surname is late.
    lastName = lastName or ""
    -- Guard against treating the realm string as a surname.
    if lastName ~= "" and LooksLikeSameRealm(lastName, realm, normalizedRealm) then
        lastName = ""
    end

    -- Realm can be empty for a tick on Forever; keep a stable fallback so gold
    -- still records before GetRealmName is ready.
    if (not realm or realm == "") and forever then
        realm = "Forever"
    end
    if not realm or realm == "" then
        return nil
    end
    local normBase = NormalizeBaseRealm(normalizedRealm or realm)
    if normBase == "" then
        normBase = forever and "forever" or ""
    end
    if normBase == "" then
        return nil
    end

    -- Preserve spaces in "FirstName Surname" (e.g. "Xius Mage").
    local fullName = firstName
    if lastName ~= "" then
        fullName = firstName .. " " .. lastName
    end
    -- On WoW Forever, alts can share a first name and surname can resolve a tick
    -- after login. Prefer UnitGUID("player") when available so shared-first-name
    -- alts never collide; keep fullName / Name-Realm in CurrentCharacterKeySet
    -- for seamless migration of existing entries.
    local guid
    if _G.UnitGUID then
        local okG, g = pcall(_G.UnitGUID, "player")
        guid = okG and ReadableString(g) or nil
    end
    local key
    if forever and guid and guid ~= "" then
        key = guid
    else
        key = forever and fullName or MakeCharKey(fullName, normBase)
    end
    return fullName, realm, normBase, key, forever, firstName, lastName
end

-- Build every plausible SavedVariables key for the logged-in character so "You"
-- still matches legacy Forever rows keyed as Name-Surname (Xius-war) or fullName.
local function CurrentCharacterKeySet()
    local fullName, realm, normBase, key, forever, firstName, lastName = PlayerIdentity()
    local keys = {}
    local function add(value)
        value = ReadableString(value)
        if not value then
            return
        end
        keys[value] = true
        keys[lower(value)] = true
    end
    add(key)
    add(fullName)
    if firstName and normBase then
        add(MakeCharKey(firstName, normBase))
    end
    if firstName and lastName and lastName ~= "" then
        local surnameNorm = NormalizeBaseRealm(lastName)
        add(MakeCharKey(firstName, surnameNorm))
        add(firstName .. "-" .. lastName)
        add(firstName .. "-" .. lower(lastName))
        add(firstName .. "-" .. PrettySurname(lastName))
        if fullName and normBase then
            add(MakeCharKey(fullName, normBase))
            add(MakeCharKey(fullName, surnameNorm))
        end
    end
    return keys, fullName, realm, normBase, key, forever, firstName, lastName
end

local function ClassToken()
    local classFile
    if UnitClass then
        local ok, _, value = pcall(UnitClass, "player")
        if ok then
            classFile = ReadableString(value)
        end
    end
    if not classFile and UnitClassBase then
        local ok, value = pcall(UnitClassBase, "player")
        if ok then
            classFile = ReadableString(value)
        end
    end
    return SafeClassToken(classFile)
end

local function PlayerFaction()
    if not UnitFactionGroup then
        return ""
    end
    local ok, faction = pcall(UnitFactionGroup, "player")
    if not ok then
        return ""
    end
    return ReadableString(faction) or ""
end

local function PlainCopper(value)
    local n = ReadableNumber(value)
    if n == nil then
        local text = ReadableString(value)
        if text then
            text = gsub(text, ",", "")
            n = tonumber(match(text, "%d+"))
        end
    end
    if n == nil then
        return nil
    end
    if n < 0 then
        n = 0
    end
    return floor(n + 0.5)
end

local function CoinButtonAmount(button)
    if not button then
        return nil, false
    end
    local text
    if button.GetText then
        local ok, value = pcall(button.GetText, button)
        if ok then
            text = value
        end
    end
    if (text == nil or text == "") and button.Text and button.Text.GetText then
        local ok, value = pcall(button.Text.GetText, button.Text)
        if ok then
            text = value
        end
    end
    local amount = PlainCopper(text)
    if amount ~= nil then
        return amount, true
    end
    if button.IsShown then
        local ok, shown = pcall(button.IsShown, button)
        if ok and not Hidden(shown) and not shown then
            return 0, true
        end
    end
    return nil, false
end

local function FrameIsVisible(frame)
    if not frame then
        return false
    end
    if frame.IsVisible then
        local ok, shown = pcall(frame.IsVisible, frame)
        return ok and not Hidden(shown) and shown and true or false
    end
    if frame.IsShown then
        local ok, shown = pcall(frame.IsShown, frame)
        return ok and not Hidden(shown) and shown and true or false
    end
    return false
end

local function FindPlayerMoneyFrame()
    local fallback
    local function consider(frame)
        if not frame then
            return nil
        end
        if FrameIsVisible(frame) then
            return frame
        end
        fallback = fallback or frame
        return nil
    end
    local visible = consider(ContainerFrameCombinedBags and ContainerFrameCombinedBags.MoneyFrame)
        or consider(ContainerFrame1MoneyFrame)
    if visible then
        return visible
    end
    for i = 1, 13 do
        visible = consider(_G["ContainerFrame" .. i .. "MoneyFrame"])
        if visible then
            return visible
        end
        local bag = _G["ContainerFrame" .. i]
        visible = consider(bag and bag.MoneyFrame)
        if visible then
            return visible
        end
    end
    return fallback
end

-- Bag coins are the same copper total the player sees. Use them when GetMoney()
-- is still 0, unreadable, or otherwise out of sync with the backpack display.
local function ReadMoneyFrameCopper()
    local frame = FindPlayerMoneyFrame()
    if not frame then
        return nil, false
    end
    local visible = FrameIsVisible(frame)
    local gold, goldOk = CoinButtonAmount(frame.GoldButton)
    local silver, silverOk = CoinButtonAmount(frame.SilverButton)
    local copper, copperOk = CoinButtonAmount(frame.CopperButton)
    if goldOk or silverOk or copperOk then
        local fromButtons = (gold or 0) * 10000 + (silver or 0) * 100 + (copper or 0)
        -- Prefer the coins the backpack is actually drawing over a stale 0 cache.
        if fromButtons > 0 or not visible then
            return fromButtons, visible
        end
        local storedZero = PlainCopper(frame.staticMoney) or PlainCopper(frame.lastArgMoney)
        if storedZero ~= nil and storedZero > 0 then
            return storedZero, visible
        end
        return fromButtons, visible
    end
    local stored = PlainCopper(frame.staticMoney) or PlainCopper(frame.lastArgMoney)
    if stored ~= nil then
        return stored, visible
    end
    return nil, visible
end

-- TradeSkillMaster reads the purse with a plain GetMoney() call and stores that
-- copper total on the current character. Do the same here.
local function ReadApiMoney()
    if type(GetMoney) ~= "function" then
        return nil
    end
    local ok, value = pcall(GetMoney)
    if not ok then
        return nil
    end
    local amount = ReadableNumber(value)
    if amount == nil then
        amount = PlainCopper(value)
    end
    if amount == nil then
        return nil
    end
    if amount < 0 then
        return 0
    end
    return floor(amount + 0.5)
end

-- preferApiZero: only after the 30-second login retry window may a 0 be treated
-- as a real empty purse. Until then, keep the last known amount.
local function Money(preferApiZero)
    local apiMoney = ReadApiMoney()
    if apiMoney ~= nil and apiMoney > 0 then
        AG.lastGoodMoney = apiMoney
        return apiMoney
    end

    -- GetMoney() is unreadable: use visible bag coins only when they show gold.
    if apiMoney == nil then
        local frameMoney, frameVisible = ReadMoneyFrameCopper()
        if frameVisible and frameMoney ~= nil and frameMoney > 0 then
            AG.lastGoodMoney = frameMoney
            return frameMoney
        end
    end

    if apiMoney == 0 then
        if preferApiZero and AG.zeroRetriesDone then
            AG.lastGoodMoney = 0
            return 0
        end
        if (AG.lastGoodMoney or 0) > 0 then
            return AG.lastGoodMoney
        end
        return 0
    end
    return AG.lastGoodMoney
end

local Record

local function StartPurseRetry()
    if AG.zeroRetryQueued or AG.zeroRetriesDone then
        return
    end
    if not (C_Timer and C_Timer.After) then
        return
    end
    AG.zeroRetryQueued = true
    C_Timer.After(1, function()
        AG.zeroRetryQueued = false
        if not AG.worldReady then
            return
        end
        local money = ReadApiMoney()
        if money ~= nil and money > 0 then
            AG.zeroTries = 0
            AG.zeroRetriesDone = true
            AG.settled = true
            AG.moneySeen = true
            AG.lastGoodMoney = money
            Record(true, "settled")
            return
        end
        AG.zeroTries = (AG.zeroTries or 0) + 1
        if AG.zeroTries < 30 then
            StartPurseRetry()
            return
        end
        AG.zeroRetriesDone = true
        AG.settled = true
        Record(true, "settled")
    end)
end

local function ScheduleIdentityRetry()
    if retryQueued or retryCount >= 12 then
        return
    end
    if not (C_Timer and C_Timer.After) then
        return
    end
    retryQueued = true
    retryCount = retryCount + 1
    local delay = retryCount <= 4 and 0.25 or 0.5
    C_Timer.After(delay, function()
        retryQueued = false
        Record(true, "retry")
    end)
end

-- GetMoney() often returns 0 for a while after login. TradeSkillMaster retries
-- for 30 seconds before recording that 0. Never overwrite a real balance early.
local function CanPersistCopper(copper, existingCopper, source)
    if copper == nil or not AG.worldReady then
        return false
    end
    if copper > 0 then
        return true
    end
    existingCopper = existingCopper or 0
    if not AG.zeroRetriesDone then
        return false
    end
    -- Logout 0-reads must not wipe a purse this session already saw as non-empty.
    if source == "logout" and (existingCopper > 0 or (AG.lastGoodMoney or 0) > 0) then
        return false
    end
    return true
end

Record = function(allowRetry, source)
    source = source or "sync"
    local db = AG:GetDB()
    if db.enabled == false then
        return false
    end
    -- GetMoney() is not recorded on PLAYER_LOGIN. Wait until PLAYER_ENTERING_WORLD.
    if not AG.worldReady then
        if allowRetry and source ~= "money" then
            ScheduleIdentityRetry()
        end
        return false
    end
    local fullName, realm, normRealm, key, forever, firstName, lastName = PlayerIdentity()
    local preferApiZero = (source == "money" or source == "trade" or source == "mail" or source == "merchant")
    local money = Money(preferApiZero)
    if not fullName or not realm or not normRealm or not key or money == nil then
        if allowRetry then
            ScheduleIdentityRetry()
        end
        return false
    end
    retryCount = 0
    local chars = db.characters
    local myClass = ClassToken()
    local currentKeys = {}
    do
        local function add(value)
            value = ReadableString(value)
            if not value then
                return
            end
            currentKeys[value] = true
            currentKeys[lower(value)] = true
        end
        -- Canonical Forever key is the character name. Also match older Name-Realm rows.
        add(key)
        if fullName and normRealm then
            add(MakeCharKey(fullName, normRealm))
        end
        if firstName and normRealm then
            add(MakeCharKey(firstName, normRealm))
        end
        if firstName and lastName and lastName ~= "" then
            local surnameNorm = NormalizeBaseRealm(lastName)
            add(MakeCharKey(firstName, surnameNorm))
            add(firstName .. "-" .. lastName)
            add(firstName .. "-" .. lower(lastName))
            add(firstName .. "-" .. PrettySurname(lastName))
            add(MakeCharKey(fullName, surnameNorm))
        end
    end

    -- Drop only alternate keys for THIS character (legacy Name-Surname / first-only),
    -- inheriting class/faction/copper from the best previous row when present.
    local prev
    do
        local fullLower = lower(fullName)
        local firstLower = lower(firstName or FirstWord(fullName))
        for existingKey, existing in pairs(chars) do
            if type(existing) == "table" then
                local existingKeyText = ReadableString(existingKey)
                local isSelf = existingKeyText ~= nil and (
                    existingKeyText == key
                    or currentKeys[existingKeyText] == true
                    or currentKeys[lower(existingKeyText)] == true
                )
                if not isSelf then
                    local existingFull, existingFirst = ResolveNameParts(existing, existingKey)
                    local existingFullLower = existingFull and lower(existingFull) or ""
                    if existingFullLower ~= "" and existingFullLower == fullLower then
                        -- Same character, including a Name-Realm duplicate of this name.
                        isSelf = true
                    elseif forever and lastName ~= "" and LooksLikeForeverSurname(existing.realm)
                        and lower(existingFirst or FirstWord(existing.name) or "") == firstLower
                        and lower(PrettySurname(existing.realm)) == lower(PrettySurname(lastName)) then
                        -- Legacy Forever row: name "Xius", realm "War".
                        isSelf = true
                    elseif forever and lastName ~= "" and existingKeyText then
                        local namePart, suffix = match(existingKeyText, "^([^%-]+)%-(.+)$")
                        if namePart and suffix and lower(namePart) == firstLower
                            and LooksLikeForeverSurname(suffix)
                            and lower(PrettySurname(suffix)) == lower(PrettySurname(lastName)) then
                            isSelf = true
                        end
                    end
                end
                if isSelf then
                    if not prev then
                        prev = existing
                    else
                        local prevCopper = SafeMoney(prev)
                        local existingCopper = SafeMoney(existing)
                        if existingCopper > prevCopper
                            or (existingCopper == prevCopper and SafeUpdated(existing) >= SafeUpdated(prev)) then
                            prev = existing
                        end
                    end
                    if existingKey ~= key then
                        chars[existingKey] = nil
                    end
                end
            end
        end
    end

    local existingCopper = 0
    if type(prev) == "table" then
        existingCopper = SafeMoney(prev)
    elseif type(chars[key]) == "table" then
        existingCopper = SafeMoney(chars[key])
        prev = chars[key]
    end

    local liveMoney = money
    if not CanPersistCopper(money, existingCopper, source) then
        if money == 0 and existingCopper > 0 then
            -- Keep the saved non-zero balance; refresh identity metadata only.
            money = existingCopper
        else
            -- Money still unloaded (or not confirmed) — never write a 0c stub.
            if allowRetry then
                ScheduleIdentityRetry()
            end
            if money == 0 then
                StartPurseRetry()
            end
            return false
        end
    elseif liveMoney > 0 then
        AG.settled = true
        AG.zeroRetriesDone = true
        AG.lastGoodMoney = liveMoney
    end

    local cls = myClass
    if cls == "" and type(prev) == "table" then
        cls = SafeClassToken(prev.class)
    end
    local faction = PlayerFaction()
    if faction == "" and type(prev) == "table" then
        faction = ReadableString(prev.faction) or ""
    end

    -- Plain primitives only for safe WoW SavedVariables serialization.
    -- Forever key is the character name ("Xius War"). A settled 0 is confirmed
    -- so a real empty purse is not pruned as a login placeholder.
    local confirmed = money > 0 or (type(prev) == "table" and prev.confirmed == true)
    if money == 0 and AG.settled and (source == "money" or source == "trade" or source == "mail" or source == "merchant" or source == "settled" or source == "logout") then
        confirmed = true
    end
    chars[key] = {
        name = fullName,
        fullName = fullName,
        firstName = firstName or FirstWord(fullName),
        lastName = lastName or "",
        realm = realm,
        normalizedRealm = normRealm,
        class = cls,
        faction = faction,
        copper = money,
        money = money,
        updated = time and time() or 0,
        confirmed = confirmed,
    }
    if AG.RefreshManager then
        AG:RefreshManager()
    end
    return true
end

function AG:Prune()
    local _, _, _, key = PlayerIdentity()
    if not key then
        return
    end
    local db = self:GetDB()
    local chars = db.characters
    for entryKey in pairs(chars) do
        if entryKey ~= key then
            chars[entryKey] = nil
        end
    end
    Record(false, "hover")
    if XiusUI.Print then
        XiusUI:Print("Removed saved gold for every character except this one.", true)
    end
    if self.RefreshManager then
        self:RefreshManager()
    end
    ClearAccountGoldTooltip()
end

function AG:RemoveCharacter(entryKey)
    entryKey = ReadableString(entryKey)
    if not entryKey then
        return false
    end
    local db = self:GetDB()
    local chars = db and db.characters
    if type(chars) ~= "table" then
        return false
    end
    local targetEntry = chars[entryKey]
    local removedKey = entryKey
    if type(targetEntry) ~= "table" then
        local wantedLower = lower(entryKey)
        for k, v in pairs(chars) do
            local kt = ReadableString(k)
            if kt and lower(kt) == wantedLower then
                targetEntry = v
                removedKey = k
                break
            end
        end
    end
    if type(targetEntry) ~= "table" then
        return false
    end
    local display = EntryDisplayName(targetEntry, db.showLastNames ~= false, removedKey)
    chars[removedKey] = nil
    if type(XiusCoreDB) == "table" and type(XiusCoreDB.accountGold) == "table" then
        local oldChars = XiusCoreDB.accountGold.characters
        if type(oldChars) == "table" then
            oldChars[removedKey] = nil
        end
    end
    if XiusUI.Print then
        XiusUI:Print(format("Removed %s from Account Gold.", display or removedKey), true)
    end
    if self.RefreshManager then
        self:RefreshManager()
    end
    ClearAccountGoldTooltip()
    return true
end

function AG:PromptPrune()
    if not StaticPopupDialogs or not StaticPopup_Show then
        self:Prune()
        return
    end
    if not StaticPopupDialogs.XIUSCORE_ACCOUNT_GOLD_PRUNE then
        StaticPopupDialogs.XIUSCORE_ACCOUNT_GOLD_PRUNE = {
            text = "Remove saved gold for every character except the one you are playing?",
            button1 = "Prune",
            button2 = "Cancel",
            OnAccept = function()
                local gold = XiusUI.modules and XiusUI.modules.AccountGold
                if gold and gold.Prune then
                    gold:Prune()
                end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("XIUSCORE_ACCOUNT_GOLD_PRUNE")
end

local function ClassColor(classToken)
    local color = RAID_CLASS_COLORS and classToken and RAID_CLASS_COLORS[classToken]
    local r = color and color.r or 1
    local g = color and color.g or 1
    local b = color and color.b or 1
    return format("|cff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"

local function CommaNumber(value)
    if BreakUpLargeNumbers then
        return BreakUpLargeNumbers(value)
    end
    local text = tostring(value)
    while true do
        local replaced, count = gsub(text, "^(-?%d+)(%d%d%d)", "%1,%2")
        text = replaced
        if count == 0 then
            return text
        end
    end
end

local function FormatCoins(copper)
    if Hidden(copper) then
        return "0 " .. GOLD_ICON .. " 00 " .. SILVER_ICON .. " 00 " .. COPPER_ICON
    end
    copper = floor((tonumber(copper) or 0) + 0.5)
    if copper < 0 then
        copper = 0
    end

    local gold = floor(copper / 10000)
    local silver = floor((copper % 10000) / 100)
    local remain = copper % 100
    -- Always show gold, silver, and copper so a 19g 0s 73c purse is not mistaken for 19s 73c.
    return CommaNumber(gold) .. " " .. GOLD_ICON .. " " .. format("%02d", silver) .. " " .. SILVER_ICON .. " " .. format("%02d", remain) .. " " .. COPPER_ICON
end

function AG:PrintDiagnostics()
    Record(false, "hover")
    local root = _G[SV_NAME]
    local chars = root and root.accountGold and root.accountGold.characters
    if type(chars) ~= "table" then
        XiusUI:Print(format("Account Gold (_G[%q].accountGold.characters): missing table", SV_NAME), true)
        return
    end
    local keys = {}
    local total = 0
    for key, entry in pairs(chars) do
        keys[#keys + 1] = ReadableString(key) or ""
        if type(entry) == "table" and IsValidCharName(entry.name) then
            total = total + SafeMoney(entry)
        end
    end
    sort(keys, function(a, b)
        local ea = chars[a]
        local eb = chars[b]
        local ma = type(ea) == "table" and SafeMoney(ea) or -1
        local mb = type(eb) == "table" and SafeMoney(eb) or -1
        if ma ~= mb then
            return ma > mb
        end
        return lower(a) < lower(b)
    end)
    XiusUI:Print(format("Account Gold (_G[%q].accountGold.characters): %d keys, total %s", SV_NAME, #keys, FormatCoins(total)), true)
    if #keys == 0 then
        XiusUI:Print("  (no characters recorded yet)", true)
        return
    end
    for i = 1, #keys do
        local key = keys[i]
        local entry = chars[key]
        if type(entry) == "table" and ResolveNameParts(entry, key) then
            local realmText = ReadableString(entry.realm) or "(no realm)"
            local factionText = ReadableString(entry.faction) or "-"
            local display = EntryDisplayName(entry, true, key)
            local firstOnly = EntryDisplayName(entry, false, key)
            XiusUI:Print(format("  %s => %s (first: %s) [%s] [%s] — %s", key, display, firstOnly, realmText, factionText, FormatCoins(SafeMoney(entry))), true)
        else
            XiusUI:Print(format("  %s (raw/non-entry)", key), true)
        end
    end
end

local function HideDivider()
    if divider then
        divider:Hide()
    end
end

local function ShowDivider(lineIndex)
    local left = _G["GameTooltipTextLeft" .. lineIndex]
    if not left then
        return
    end
    if not divider then
        divider = GameTooltip:CreateTexture(nil, "ARTWORK")
        if divider.SetColorTexture then
            divider:SetColorTexture(GOLD_R, GOLD_G, GOLD_B, 0.55)
        else
            divider:SetTexture("Interface\\Buttons\\WHITE8X8")
            divider:SetVertexColor(GOLD_R, GOLD_G, GOLD_B, 0.55)
        end
        divider:SetHeight(1)
    end
    divider:SetParent(GameTooltip)
    divider:ClearAllPoints()
    divider:SetPoint("LEFT", left, "LEFT", 0, 0)
    -- Explicit width only — never opposing RIGHT->GameTooltip (secret width / Backdrop taint).
    local width = 196
    if left.GetStringWidth then
        local okW, sw = pcall(left.GetStringWidth, left)
        if okW and type(sw) == "number" and (not issecretvalue or not issecretvalue(sw)) and sw > 40 then
            width = sw + 24
        end
    end
    divider:SetWidth(width)
    divider:Show()
end

local rows = {}
local rowPool = {}

local function CollectRows(db, currentKeys, playerNormRealm, forever, liveMoney, liveKey)
    wipe(rows)
    local chars = db.characters
    if type(chars) ~= "table" then
        return rows
    end
    -- Always render every saved character. No realm / faction / alliance filter.
    local hideZero = db.hideZero and true or false
    local showLastNames = db.showLastNames ~= false
    local sawCurrent = false
    for entryKey, entry in pairs(chars) do
        local resolvedFull, _, surname = ResolveNameParts(entry, entryKey)
        if type(entry) == "table" and resolvedFull then
            local entryRealm = ReadableString(entry.realm) or ""
            local realmIsSurname = (surname and surname ~= "") and LooksLikeForeverSurname(entryRealm)
            local storedNorm = ReadableString(entry.normalizedRealm)
            local entryNormRealm = NormalizeBaseRealm(
                (storedNorm and not LooksLikeForeverSurname(storedNorm)) and storedNorm
                    or (realmIsSurname and "" or entryRealm)
            )
            local sameNorm = playerNormRealm ~= nil and playerNormRealm ~= "" and entryNormRealm ~= "" and entryNormRealm == playerNormRealm
            local entryKeyText = ReadableString(entryKey)
            local liveKeyText = ReadableString(liveKey)
            local isCurrent = IsCurrentCharacterKey(entryKey, currentKeys)
                or (entryKeyText ~= nil and liveKeyText ~= nil and lower(entryKeyText) == lower(liveKeyText))
            local copper = SafeMoney(entry)
            -- Active character always uses live GetMoney() so the tip matches the bag coins.
            if isCurrent and liveMoney ~= nil then
                copper = liveMoney
            end
            -- 0c rows are hidden only when the character never logged a real balance
            -- (unconfirmed). A confirmed empty purse shows its last saved balance.
            local neverLogged = copper <= 0 and type(entry) == "table" and entry.confirmed ~= true
            if isCurrent or (not neverLogged and (not hideZero or copper > 0)) then
                local row = rowPool[#rows + 1]
                if not row then
                    row = {}
                    rowPool[#rows + 1] = row
                end
                row.key = entryKey
                row.name = EntryDisplayName(entry, showLastNames, entryKey)
                row.realm = entryRealm
                row.realmIsSurname = realmIsSurname
                row.classFile = SafeClassToken(entry.class)
                row.copper = copper
                row.other = (not forever) and (not sameNorm) and (not realmIsSurname)
                    and entryNormRealm ~= "" and playerNormRealm ~= nil and playerNormRealm ~= ""
                row.current = isCurrent
                if isCurrent then
                    sawCurrent = true
                end
                rows[#rows + 1] = row
            end
        end
    end
    -- If the live player is not in SavedVariables yet, inject them so Total stays correct.
    if not sawCurrent and liveKey and liveMoney ~= nil and (not hideZero or liveMoney > 0) then
        local fullName, _, _, _, _, firstName, lastName = PlayerIdentity()
        local display = fullName or firstName or "You"
        if showLastNames == false and firstName then
            display = firstName
        elseif showLastNames ~= false and firstName and lastName and lastName ~= "" then
            display = firstName .. " " .. PrettySurname(lastName)
        end
        local row = rowPool[#rows + 1]
        if not row then
            row = {}
            rowPool[#rows + 1] = row
        end
        row.key = liveKey
        row.name = display
        row.realm = ""
        row.realmIsSurname = false
        row.classFile = ClassToken()
        row.copper = liveMoney
        row.other = false
        row.current = true
        rows[#rows + 1] = row
    end
    sort(rows, function(a, b)
        if a.copper ~= b.copper then
            return a.copper > b.copper
        end
        return lower(a.name) < lower(b.name)
    end)
    return rows
end

local function PopulateTooltipLines(db)
    -- Live fallback: refresh the active character before drawing (never zero-clobber).
    Record(true, "hover")
    local liveMoney = Money(false)
    local currentKeys, fullName, liveRealm, playerNormRealm, liveKey, forever, liveFirst, liveLast = CurrentCharacterKeySet()
    if liveKey and liveMoney ~= nil and liveMoney > 0 and db.enabled ~= false then
        local chars = db.characters
        local entry = chars[liveKey]
        if type(entry) ~= "table" then
            entry = {
                name = fullName or liveKey,
                fullName = fullName or liveKey,
                firstName = liveFirst or FirstWord(fullName or liveKey),
                lastName = liveLast or "",
                realm = liveRealm or "",
                normalizedRealm = playerNormRealm or "",
                copper = liveMoney,
                money = liveMoney,
                class = ClassToken(),
                faction = PlayerFaction(),
                confirmed = true,
                updated = time and time() or 0,
            }
            chars[liveKey] = entry
        else
            entry.copper = liveMoney
            entry.money = liveMoney
            entry.confirmed = true
            entry.updated = time and time() or 0
            if ClassToken() ~= "" then
                entry.class = ClassToken()
            end
        end
    end
    local list = CollectRows(db, currentKeys, playerNormRealm, forever, liveMoney, liveKey)
    local total = 0
    local currentTagged = false
    for i = 1, #list do
        total = total + list[i].copper
        if list[i].current then
            currentTagged = true
        end
    end
    -- Guarantee only one "You" tag even if multiple legacy keys briefly matched.
    if currentTagged then
        local seen = false
        for i = 1, #list do
            if list[i].current then
                if seen then
                    list[i].current = false
                else
                    seen = true
                end
            end
        end
    end

    for i = 1, #list do
        local row = list[i]
        local shownName = ReadableString(row.name) or ""
        local shownRealm = ReadableString(row.realm) or ""
        local name = ClassColor(ReadableString(row.classFile) or "") .. shownName .. "|r"
        if row.current then
            name = name .. " |cffFFD100(You)|r"
        elseif row.other and shownRealm ~= "" and not row.realmIsSurname then
            name = name .. " |cff6E7380" .. shownRealm .. "|r"
        end
        GameTooltip:AddDoubleLine(name, FormatCoins(row.copper), 1, 1, 1, 1, 1, 1)
    end
    if #list == 0 then
        GameTooltip:AddLine("No gold recorded yet.", MUTED_R, MUTED_G, MUTED_B)
    end

    GameTooltip:AddLine(" ")
    local dividerLine = GameTooltip:NumLines()
    GameTooltip:AddDoubleLine("Account Total", FormatCoins(total), GOLD_R, GOLD_G, GOLD_B, 1, 1, 1)
    GameTooltip:AddLine("Shift+Right-Click to remove stale characters", MUTED_R, MUTED_G, MUTED_B)
    return dividerLine
end

function AG:RefreshManager()
    local f = self.manageFrame
    if not f or not f:IsShown() then
        return
    end
    local db = self:GetDB()
    local liveMoney = Money(false)
    local currentKeys, _, _, playerNormRealm, liveKey, forever = CurrentCharacterKeySet()
    local list = CollectRows(db, currentKeys, playerNormRealm, forever, liveMoney, liveKey)
    local count = #list
    local rowH = 24
    local maxShown = 14
    local shown = count < maxShown and count or maxShown

    f.emptyText:SetShown(count == 0)
    for i = 1, shown do
        local item = list[i]
        local row = f.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, f)
            row:SetHeight(rowH)
            row:SetPoint("LEFT", f, "LEFT", 12, 0)
            row:SetPoint("RIGHT", f, "RIGHT", -12, 0)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetTexture("Interface\\Buttons\\WHITE8X8")
            bg:SetVertexColor(1, 1, 1, (i % 2 == 0) and 0.04 or 0.015)

            local btn = CreateFrame("Button", nil, row)
            btn:SetSize(56, 18)
            btn:SetPoint("RIGHT", row, "RIGHT", -2, 0)
            local btnBg = btn:CreateTexture(nil, "BACKGROUND")
            btnBg:SetAllPoints()
            btnBg:SetTexture("Interface\\Buttons\\WHITE8X8")
            btnBg:SetVertexColor(0.28, 0.08, 0.08, 0.92)
            local btnHl = btn:CreateTexture(nil, "HIGHLIGHT")
            btnHl:SetAllPoints()
            btnHl:SetTexture("Interface\\Buttons\\WHITE8X8")
            btnHl:SetVertexColor(0.85, 0.25, 0.25, 0.35)
            local btnTxt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            btnTxt:SetPoint("CENTER", btn, "CENTER", 0, 0)
            btnTxt:SetTextColor(1, 0.85, 0.85)
            btnTxt:SetText("Remove")
            btn.bg = btnBg
            btn.txt = btnTxt
            btn:SetScript("OnClick", function(selfBtn)
                if selfBtn.entryKey and not selfBtn.isCurrent then
                    AG:RemoveCharacter(selfBtn.entryKey)
                end
            end)

            local coins = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            coins:SetPoint("RIGHT", btn, "LEFT", -8, 0)
            coins:SetJustifyH("RIGHT")

            local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            name:SetPoint("LEFT", row, "LEFT", 4, 0)
            name:SetPoint("RIGHT", coins, "LEFT", -6, 0)
            name:SetJustifyH("LEFT")
            name:SetWordWrap(false)

            row.btn = btn
            row.coins = coins
            row.name = name
            f.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -38 - (i - 1) * rowH)
        row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -38 - (i - 1) * rowH)
        local label = ClassColor(ReadableString(item.classFile) or "") .. (ReadableString(item.name) or "") .. "|r"
        if item.current then
            label = label .. " |cffFFD100(You)|r"
        end
        row.name:SetText(label)
        row.coins:SetText(FormatCoins(item.copper))
        row.btn.entryKey = item.key
        row.btn.isCurrent = item.current and true or false
        if item.current then
            row.btn:Disable()
            row.btn.bg:SetVertexColor(0.14, 0.15, 0.18, 0.75)
            row.btn.txt:SetTextColor(0.55, 0.58, 0.65)
            row.btn.txt:SetText("Active")
        else
            row.btn:Enable()
            row.btn.bg:SetVertexColor(0.32, 0.09, 0.09, 0.92)
            row.btn.txt:SetTextColor(1, 0.86, 0.86)
            row.btn.txt:SetText("Remove")
        end
        row:Show()
    end
    for i = shown + 1, #f.rows do
        f.rows[i]:Hide()
    end

    local totalCopper = 0
    for i = 1, count do
        totalCopper = totalCopper + (list[i].copper or 0)
    end
    if f.totalValue then
        f.totalValue:SetText(FormatCoins(totalCopper))
    end

    local bodyH = (shown > 0) and (shown * rowH) or 28
    f:SetHeight(bodyH + 106)
end

function AG:OpenManager(anchorFrame)
    if InCombatLockdown and InCombatLockdown() then
        if XiusUI.Print then
            XiusUI:Print("Account Gold manager opens after combat.", true)
        end
        local gate = XiusCore and XiusCore.UseService and XiusCore:UseService("CombatGate")
        if gate and gate.Defer then
            gate:Defer("ag-open-manager", function()
                AG:OpenManager(anchorFrame)
            end)
            return
        end
        if not AG._managerRegen then
            local regen = CreateFrame("Frame")
            regen:RegisterEvent("PLAYER_REGEN_ENABLED")
            regen:SetScript("OnEvent", function(self)
                if AG._managerPending then
                    AG._managerPending = nil
                    AG:OpenManager(AG._managerAnchor)
                end
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            end)
            AG._managerRegen = regen
        end
        AG._managerPending = true
        AG._managerAnchor = anchorFrame
        AG._managerRegen:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    local f = self.manageFrame
    if not f then
        f = CreateFrame("Frame", "XiusCoreAccountGoldManager", UIParent)
        f:SetSize(330, 140)
        f:SetFrameStrata("DIALOG")
        f:SetFrameLevel(40)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)

        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        bg:SetVertexColor(0.067, 0.075, 0.094, 0.96)

        local function edge(p1, p2, w, h)
            local e = f:CreateTexture(nil, "BORDER")
            e:SetTexture("Interface\\Buttons\\WHITE8X8")
            e:SetVertexColor(GOLD_R, GOLD_G, GOLD_B, 0.92)
            e:SetPoint(p1, f, p1, 0, 0)
            e:SetPoint(p2, f, p2, 0, 0)
            if w then e:SetWidth(w) end
            if h then e:SetHeight(h) end
        end
        edge("TOPLEFT", "TOPRIGHT", nil, 1)
        edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
        edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
        edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)

        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -11)
        title:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
        title:SetText("Account Gold — Manage Characters")

        local closeX = CreateFrame("Button", nil, f)
        closeX:SetSize(20, 20)
        closeX:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
        local cxTxt = closeX:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        cxTxt:SetPoint("CENTER")
        cxTxt:SetTextColor(0.82, 0.84, 0.88)
        cxTxt:SetText("x")
        closeX:SetScript("OnClick", function()
            f:Hide()
        end)

        local sep = f:CreateTexture(nil, "ARTWORK")
        sep:SetTexture("Interface\\Buttons\\WHITE8X8")
        sep:SetVertexColor(GOLD_R, GOLD_G, GOLD_B, 0.45)
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -30)
        sep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -30)

        local emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        emptyText:SetPoint("TOP", f, "TOP", 0, -44)
        emptyText:SetTextColor(MUTED_R, MUTED_G, MUTED_B)
        emptyText:SetText("No saved characters.")
        emptyText:Hide()

        local totalSep = f:CreateTexture(nil, "ARTWORK")
        totalSep:SetTexture("Interface\\Buttons\\WHITE8X8")
        totalSep:SetVertexColor(GOLD_R, GOLD_G, GOLD_B, 0.35)
        totalSep:SetHeight(1)
        totalSep:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 56)
        totalSep:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 56)

        local totalLbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        totalLbl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 39)
        totalLbl:SetTextColor(GOLD_R, GOLD_G, GOLD_B)
        totalLbl:SetText("Account Total")

        local totalVal = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        totalVal:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 39)
        totalVal:SetJustifyH("RIGHT")
        totalVal:SetText(FormatCoins(0))

        local pruneBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        pruneBtn:SetSize(150, 22)
        pruneBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
        pruneBtn:SetText("Prune All Except You")
        pruneBtn:SetScript("OnClick", function()
            AG:PromptPrune()
        end)

        local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        closeBtn:SetSize(74, 22)
        closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
        closeBtn:SetText("Close")
        closeBtn:SetScript("OnClick", function()
            f:Hide()
        end)

        f.emptyText = emptyText
        f.totalValue = totalVal
        f.rows = {}
        if UISpecialFrames then
            UISpecialFrames[#UISpecialFrames + 1] = "XiusCoreAccountGoldManager"
        end
        self.manageFrame = f
    end

    f:ClearAllPoints()
    if anchorFrame and anchorFrame.IsShown and anchorFrame:IsShown() then
        pcall(f.SetPoint, f, "BOTTOMRIGHT", anchorFrame, "TOPRIGHT", 0, 10)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    ClearAccountGoldTooltip()
    f:Show()
    self:RefreshManager()
end

ClearAccountGoldTooltip = function()
    HideDivider()
    if not GameTooltip or not GameTooltip:IsShown() then
        return
    end
    local left = _G.GameTooltipTextLeft1
    local title
    if left and left.GetText then
        local ok, text = pcall(left.GetText, left)
        if ok then
            title = ReadableString(text)
        end
    end
    if title == "Account Gold" then
        GameTooltip:Hide()
    end
end

local function ShowTip(moneyFrame, append)
    if tipBusy or not moneyFrame or not GameTooltip then
        return
    end
    tipBusy = true
    local db = AG:GetDB()
    -- Tracking off: do not touch GameTooltip so Blizzard's default money tip stays.
    if db.enabled == false then
        ClearAccountGoldTooltip()
        tipBusy = false
        return
    end
    -- Hover is the live fallback: push current GetMoney() before drawing (guarded).
    Record(true, "hover")

    local tipSecret = XiusCore and XiusCore.TooltipHasSecrets and XiusCore:TooltipHasSecrets(GameTooltip)
    if append and GameTooltip:IsShown() and (GameTooltip:GetOwner() == moneyFrame or (GameTooltip.IsOwned and GameTooltip:IsOwned(moneyFrame))) then
        -- Never append to (and re-show) a Blizzard tip whose size is secret.
        if tipSecret then
            tipBusy = false
            return
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Account Gold", GOLD_R, GOLD_G, GOLD_B)
    else
        GameTooltip:SetOwner(moneyFrame, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("Account Gold", GOLD_R, GOLD_G, GOLD_B)
    end
    local dividerLine = PopulateTooltipLines(db)
    if XiusCore and XiusCore.TooltipHasSecrets and XiusCore:TooltipHasSecrets(GameTooltip) then
        tipBusy = false
        return
    end
    -- Avoid SetMinimumWidth: forces Backdrop size math on GameTooltip under addon taint.
    if XiusCore and XiusCore.SafeTooltipShow then
        XiusCore:SafeTooltipShow(GameTooltip)
    else
        pcall(GameTooltip.Show, GameTooltip)
    end
    ShowDivider(dividerLine)
    tipBusy = false
end

local function MouseFocus()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        return foci and foci[1]
    end
    if GetMouseFocus then
        return GetMouseFocus()
    end
end

local function StillOver(moneyFrame)
    local focus = MouseFocus()
    while focus do
        if Hidden(focus) then
            return false
        end
        if focus == moneyFrame then
            return true
        end
        if not focus.GetParent then
            return false
        end
        local ok, parent = pcall(focus.GetParent, focus)
        if not ok then
            return false
        end
        focus = parent
    end
    return false
end

local function HideTip(moneyFrame)
    if StillOver(moneyFrame) then
        return
    end
    HideDivider()
    if GameTooltip and (GameTooltip:GetOwner() == moneyFrame or (GameTooltip.IsOwned and GameTooltip:IsOwned(moneyFrame))) then
        GameTooltip:Hide()
    end
end

local function HookOne(widget, moneyFrame, append)
    if not widget or not widget.HookScript or hooked[widget] then
        return
    end
    hooked[widget] = true
    widget:HookScript("OnEnter", function()
        ShowTip(moneyFrame, append)
    end)
    if not append then
        widget:HookScript("OnLeave", function()
            HideTip(moneyFrame)
        end)
    end
    widget:HookScript("OnMouseUp", function(_, button)
        if button == "RightButton" and IsShiftKeyDown and IsShiftKeyDown() then
            if AG:GetDB().enabled ~= false then
                AG:OpenManager(moneyFrame)
            end
        end
    end)
end

local function HookChildren(...)
    local moneyFrame = select(1, ...)
    local count = select("#", ...)
    for i = 2, count do
        local child = select(i, ...)
        local name = ""
        if child and child.GetName then
            local ok, rawName = pcall(child.GetName, child)
            name = ok and ReadableString(rawName) or ""
        end
        if find(name, "GoldButton", 1, true) or find(name, "SilverButton", 1, true) or find(name, "CopperButton", 1, true) then
            HookOne(child, moneyFrame, false)
        end
    end
end

local function HookMoneyFrame(frame)
    if not frame or not frame.HookScript then
        return
    end
    HookOne(frame, frame, false)
    HookOne(frame.GoldButton, frame, false)
    HookOne(frame.SilverButton, frame, false)
    HookOne(frame.CopperButton, frame, false)
    local frameName
    if frame.GetName then
        local okName, rawName = pcall(frame.GetName, frame)
        if okName then
            frameName = ReadableString(rawName)
        end
    end
    if frameName then
        HookOne(_G[frameName .. "GoldButton"], frame, false)
        HookOne(_G[frameName .. "SilverButton"], frame, false)
        HookOne(_G[frameName .. "CopperButton"], frame, false)
    end
    if frame.GetChildren then
        HookChildren(frame, frame:GetChildren())
    end
end

local watchedShow = {}
local TryHook

local function WatchShow(frame)
    if not frame or watchedShow[frame] or not frame.HookScript then
        return
    end
    watchedShow[frame] = true
    frame:HookScript("OnShow", function()
        TryHook()
    end)
end

TryHook = function()
    if ContainerFrameCombinedBags then
        WatchShow(ContainerFrameCombinedBags)
        if ContainerFrameCombinedBags.MoneyFrame then
            HookMoneyFrame(ContainerFrameCombinedBags.MoneyFrame)
        end
    end
    if BackpackTokenFrame then
        WatchShow(BackpackTokenFrame)
        HookOne(BackpackTokenFrame, BackpackTokenFrame, false)
        if BackpackTokenFrame.MoneyFrame then
            HookMoneyFrame(BackpackTokenFrame.MoneyFrame)
        end
    end
    if MainMenuBarBackpackButton then
        HookOne(MainMenuBarBackpackButton, MainMenuBarBackpackButton, true)
    end
    if ContainerFrame1 then
        WatchShow(ContainerFrame1)
    end
    if ContainerFrame1MoneyFrame then
        HookMoneyFrame(ContainerFrame1MoneyFrame)
    end
    for i = 1, 13 do
        local bag = _G["ContainerFrame" .. i]
        if bag then
            WatchShow(bag)
            if bag.MoneyFrame then
                HookMoneyFrame(bag.MoneyFrame)
            end
        end
        local named = _G["ContainerFrame" .. i .. "MoneyFrame"]
        if named then
            HookMoneyFrame(named)
        end
    end
end

if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnHide", HideDivider)
end

local function OnLiveMoney(source)
    if not AG.worldReady then
        return
    end
    local money = ReadApiMoney()
    if money == nil then
        money = Money(false)
    end
    if money == nil then
        return
    end
    -- TradeSkillMaster keeps retrying a 0 purse for 30 seconds instead of saving it.
    if money == 0 and not AG.zeroRetriesDone then
        StartPurseRetry()
        return
    end
    AG.moneySeen = true
    if money > 0 then
        AG.settled = true
        AG.zeroRetriesDone = true
        AG.lastGoodMoney = money
    elseif AG.zeroRetriesDone then
        AG.settled = true
    end
    dirty = false
    waiting = false
    Record(true, source or "money")
end

local function OnMoney()
    OnLiveMoney("money")
end

local moneyWatch = false

function AG._OnTradeMoney()
    OnLiveMoney("trade")
end

function AG._OnMailMoney()
    OnLiveMoney("mail")
end

function AG._OnMerchantMoney()
    OnLiveMoney("merchant")
end

function AG._OnBagMoney()
    if not AG.worldReady then
        return
    end
    if InCombatLockdown then
        local ok, locked = pcall(InCombatLockdown)
        if ok and locked then
            AG._combatGoldDirty = true
            return
        end
    end
    Record(true, "hover")
end

function AG._OnGoldRegen()
    if AG._combatGoldDirty and AG.worldReady then
        AG._combatGoldDirty = nil
        Record(true, "hover")
    end
end

function AG:SyncEvents()
    local want = self:GetDB().enabled ~= false
    if want then
        if not moneyWatch then
            moneyWatch = true
            XiusUI:RegisterEvent("PLAYER_MONEY", OnMoney)
            XiusUI:RegisterEvent("PLAYER_TRADE_MONEY", AG._OnTradeMoney)
            XiusUI:RegisterEvent("MAIL_SHOW", AG._OnMailMoney)
            XiusUI:RegisterEvent("MAIL_CLOSED", AG._OnMailMoney)
            XiusUI:RegisterEvent("MERCHANT_CLOSED", AG._OnMerchantMoney)
            XiusUI:RegisterEvent("BAG_UPDATE_DELAYED", AG._OnBagMoney)
            XiusUI:RegisterEvent("PLAYER_REGEN_ENABLED", AG._OnGoldRegen)
        end
        -- Never record from ADDON_LOADED or PLAYER_LOGIN. Gold is saved after
        -- PLAYER_ENTERING_WORLD, once the purse read is no longer the login 0.
        if AG.worldReady and AG.settled then
            Record(true, "pew")
        end
        return
    end
    if moneyWatch then
        moneyWatch = false
        XiusUI:UnregisterEvent("PLAYER_MONEY", OnMoney)
        XiusUI:UnregisterEvent("PLAYER_TRADE_MONEY", AG._OnTradeMoney)
        XiusUI:UnregisterEvent("MAIL_SHOW", AG._OnMailMoney)
        XiusUI:UnregisterEvent("MAIL_CLOSED", AG._OnMailMoney)
        XiusUI:UnregisterEvent("MERCHANT_CLOSED", AG._OnMerchantMoney)
        XiusUI:UnregisterEvent("BAG_UPDATE_DELAYED", AG._OnBagMoney)
        XiusUI:UnregisterEvent("PLAYER_REGEN_ENABLED", AG._OnGoldRegen)
    end
    -- Stop recording and drop any Account Gold tip so Blizzard's default returns.
    dirty = false
    waiting = false
    ClearAccountGoldTooltip()
end

local hookQueued = false

local function QueueHook()
    if hookQueued then
        return
    end
    hookQueued = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            hookQueued = false
            TryHook()
        end)
    else
        hookQueued = false
        TryHook()
    end
end

XiusUI:RegisterEvent("ADDON_LOADED", function(_, name)
    -- Live folder name is XiusCore. Keep XiusUI as a compatibility alias.
    if name == "XiusCore" or name == "XiusUI" then
        -- Install PLAYER_MONEY watcher only; do not write gold yet.
        AG:SyncEvents()
    end
    QueueHook()
end)

XiusUI:RegisterEvent("PLAYER_LOGIN", function()
    -- Do not call GetMoney() here. It is often 0 and used to wipe saved alt gold.
    TryHook()
end)

XiusUI:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    AG.worldReady = true
    dirty = false
    waiting = false
    local money = ReadApiMoney()
    if money ~= nil and money > 0 then
        AG.settled = true
        AG.moneySeen = true
        AG.zeroRetriesDone = true
        AG.zeroTries = 0
        AG.lastGoodMoney = money
        Record(true, "pew")
    else
        -- Same login rule as TradeSkillMaster: GetMoney() can stay 0 for a while.
        AG.settled = false
        StartPurseRetry()
        Record(true, "pew")
    end
    TryHook()
end)

XiusUI:RegisterEvent("PLAYER_LEAVING_WORLD", function()
    dirty = false
    waiting = false
    Record(false, "logout")
end)

XiusUI:RegisterEvent("PLAYER_LOGOUT", function()
    dirty = false
    waiting = false
    Record(false, "logout")
end)

TryHook()

ns.AccountGold = AG
XiusUI:RegisterModule("AccountGold", AG)
