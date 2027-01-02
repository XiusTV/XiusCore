local addonName, ns = ...

--[[
    Quality of Life and General live in Xius Core.
    Both register with the shared settings window on every load.
]]

local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
if not Lib or not Lib.RegisterModule then
    return
end

local QOL = XiusUI.modules and XiusUI.modules.QoL
local minimapModifier = "none"

local function QoLDB()
    if QOL and QOL.GetDB then
        return QOL:GetDB()
    end
    if XiusUI.CoreDB then
        XiusUI:CoreDB()
    end
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    if type(XiusCoreDB.qol) ~= "table" then
        XiusCoreDB.qol = {}
    end
    return XiusCoreDB.qol
end

local function SetQoL(key, value)
    local db = QoLDB()
    db[key] = value
    if QOL and QOL.Apply then
        QOL:Apply()
    end
end

local function GeneralDB()
    local db = XiusUI.CoreDB and XiusUI:CoreDB() or {}
    if type(db.general) ~= "table" then
        db.general = {}
    end
    return db.general
end

Lib:RegisterModule({
    id = "QoL",
    title = "Quality of Life",
    menuTitle = "Quality of Life",
    group = "Utilities & System",
    order = 40,
    builtin = true,
    subTabs = {
        { id = "general", text = "General" },
        { id = "automation", text = "PvP & Automation" },
        { id = "social", text = "Social & Group" },
        { id = "interface", text = "Interface & Combat" },
        { id = "minimap", text = "Minimap Buttons" },
    },
    getDB = function()
        return QoLDB()
    end,
    onResetDefaults = function()
        if QOL and QOL.ResetDefaults then
            QOL:ResetDefaults()
        end
    end,
    buildContent = function(_, api, spec, subTab)
        local db = QoLDB()
        local activeTab = subTab or (spec and spec.activeSubTab) or "general"

        local function Flag(key, fallback)
            if db[key] == nil then
                return fallback and true or false
            end
            return db[key] and true or false
        end

        if activeTab == "general" then
            api:AddSection("Loot, vendors, and repair")
            api:AddCheckbox("Faster auto-loot", function()
                return Flag("fasterLoot", false)
            end, function(value)
                SetQoL("fasterLoot", value)
            end, "Loots a corpse as soon as it opens. Hold Shift to look through the window instead.")
            api:AddCheckbox("Sell gray items", function()
                return Flag("autoSellJunk", false)
            end, function(value)
                SetQoL("autoSellJunk", value)
            end, "Sells poor-quality items at vendors and prints the gold earned.")
            api:AddCheckbox("Sell unused monster and cooking mats", function()
                return Flag("sellUnusedMats", false)
            end, function(value)
                SetQoL("sellUnusedMats", value)
            end, "Sells cloth, leather, meat, and herbs only when you do not have the profession that uses them.")
            api:AddCheckbox("Sell other classes' reagents", function()
                return Flag("sellOtherClassReagents", false)
            end, function(value)
                SetQoL("sellOtherClassReagents", value)
            end, "Sells reagents your class cannot use.")
            api:AddCheckbox("Sell unusable armor and weapons", function()
                return Flag("sellUnusableGear", false)
            end, function(value)
                SetQoL("sellUnusableGear", value)
            end, "Sells gray and white armor or weapons your class cannot equip.")
            api:AddCheckbox("Sell outleveled food and potions", function()
                return Flag("sellOutleveledConsumables", false)
            end, function(value)
                SetQoL("sellOutleveledConsumables", value)
            end, "Sells consumables whose required level is at least 5 below yours.")
            api:AddCheckbox("Sell outleveled white gear", function()
                return Flag("sellOutleveledWhiteGear", false)
            end, function(value)
                SetQoL("sellOutleveledWhiteGear", value)
            end, "Sells white gear whose required level is at least 5 below yours.")
            api:AddCheckbox("Keep uncollected appearances", function()
                return Flag("keepUncollectedAppearances", true)
            end, function(value)
                SetQoL("keepUncollectedAppearances", value)
            end, "Never auto-sell armor or weapons whose Forever transmog appearance is not yet collected.")
            if api.AddSlider then
                api:AddSlider("Keep materials worth at least", 0, 100000, 1000, function()
                    local db = QoLDB()
                    return tonumber(db and db.sellValueThreshold) or 10000
                end, function(value)
                    SetQoL("sellValueThreshold", math.floor((tonumber(value) or 10000) + 0.5))
                end, "Trade goods at or above this vendor or auction value in copper are never auto-sold. Default 10000 (1 gold).")
            end
            api:AddCheckbox("Auto repair", function()
                return Flag("autoRepair", false)
            end, function(value)
                SetQoL("autoRepair", value)
            end, "Repairs at vendors and prints the cost.")
            api:AddCheckbox("Vendor Item Search", function()
                return Flag("vendorSearchEnabled", true)
            end, function(value)
                SetQoL("vendorSearchEnabled", value)
            end, "Shows a live search box on the Merchant window to filter items across all vendor pages (and caches visited vendor stock for XiusMaps).")
            api:AddDropdown("Repair with", {
                { value = "personal", text = "Personal gold" },
                { value = "guild", text = "Guild bank, then personal gold" },
            }, function()
                return db.repairMode == "guild" and "guild" or "personal"
            end, function(value)
                SetQoL("repairMode", value)
            end)
        elseif activeTab == "automation" then
            api:AddSection("PvP AFK")
            api:AddCheckbox("PvP AFK 30s Countdown Warning", function()
                return Flag("pvpAfkWarning", true)
            end, function(value)
                SetQoL("pvpAfkWarning", value)
            end, "Inside a battleground, shows a countdown for the last 30 seconds before the 5-minute AFK kick. Moving, casting, entering combat, or clicking the world hides it. On by default.")
            local soundRow = api:AddCheckbox("Play Warning Sound on PvP AFK Alert", function()
                return Flag("pvpAfkSound", false)
            end, function(value)
                SetQoL("pvpAfkSound", value)
            end, "Plays once when the banner appears. Off by default.")
            if soundRow then
                soundRow.controlWidth = 146
                if soundRow.Reflow then
                    soundRow:Reflow()
                end
                local testBtn
                local created
                local okBtn = pcall(function()
                    created = CreateFrame("Button", nil, soundRow, "UIPanelButtonTemplate")
                end)
                if okBtn and created then
                    testBtn = created
                else
                    testBtn = CreateFrame("Button", nil, soundRow)
                end
                testBtn:SetSize(112, 22)
                testBtn:SetText("Test Alert")
                if soundRow.checkButton then
                    testBtn:SetPoint("RIGHT", soundRow.checkButton, "LEFT", -8, 0)
                else
                    testBtn:SetPoint("RIGHT", soundRow, "RIGHT", -56, 0)
                end
                testBtn:SetFrameLevel((soundRow:GetFrameLevel() or 1) + 5)
                testBtn:SetScript("OnClick", function()
                    local afk = XiusUI.modules and XiusUI.modules.PvPAFK
                    if afk and afk.TestAlert then
                        afk:TestAlert()
                    end
                end)
                if soundRow.searchText then
                    soundRow.searchText = soundRow.searchText .. " test alert preview"
                end
            end
            api:AddSection("Training and automation")
            api:AddCheckbox("Train All button", function()
                return Flag("trainAllButton", true)
            end, function(value)
                SetQoL("trainAllButton", value)
            end, "Shows Train All at class and profession trainers.")
            api:AddCheckbox("Auto-accept and turn in quests", function()
                return Flag("autoQuest", false)
            end, function(value)
                SetQoL("autoQuest", value)
            end, "Accepts and completes normal quests. Hold Shift to stop it. It waits if the quest costs gold or offers a reward choice.")
            api:AddCheckbox("Auto-accept summons", function()
                return Flag("autoSummon", false)
            end, function(value)
                SetQoL("autoSummon", value)
            end, "Accepts a summon while you are out of combat.")
            api:AddCheckbox("Play a sound when summoned", function()
                return Flag("summonSound", true)
            end, function(value)
                SetQoL("summonSound", value)
            end)
            api:AddCheckbox("Auto-accept non-combat rez", function()
                return Flag("autoRes", false)
            end, function(value)
                SetQoL("autoRes", value)
            end, "Accepts a resurrection while you are out of combat.")
            api:AddCheckbox("Skip cinematic confirmation", function()
                return Flag("skipCinemaConfirm", false)
            end, function(value)
                SetQoL("skipCinemaConfirm", value)
            end, "Skip still closes the movie. The extra confirmation window closes for you.")
        elseif activeTab == "social" then
            api:AddSection("Raid, group, and social")
            api:AddDropdown("Default group role", {
                { value = "NONE", text = "Disabled (Game Default)" },
                { value = "TANK", text = "Tank" },
                { value = "HEALER", text = "Healer" },
                { value = "DAMAGER", text = "Damage" },
            }, function()
                if QOL and QOL.GetDefaultGroupRole then
                    return QOL:GetDefaultGroupRole()
                end
                return "NONE"
            end, function(value)
                if QOL and QOL.SetDefaultGroupRole then
                    QOL:SetDefaultGroupRole(value)
                end
            end, "Automatically sets your party or raid role for this character when you log in, reload, change spec, or join a group. Manual role changes during a group are respected until you join a new group.")
            api:AddCheckbox("Whisper keyword auto-invite", function()
                return Flag("whisperInvite", false)
            end, function(value)
                SetQoL("whisperInvite", value)
            end, "Invites a player who whispers one of your keywords while you can invite.")
            api:AddEditBox("Invite keywords", function()
                return db.inviteWords or "inv,invite,stax"
            end, function(value)
                if value == "" then
                    value = "inv,invite,stax"
                end
                SetQoL("inviteWords", value)
            end)
            api:AddCheckbox("Keyword invite: friends and guild only", function()
                return Flag("whisperInviteFriendsGuild", false)
            end, function(value)
                SetQoL("whisperInviteFriendsGuild", value)
            end, "When whisper keyword auto-invite is on, only friends (including Battle.net) and guild members are invited. Strangers who whisper a keyword are ignored.")
            api:AddCheckbox("Auto-accept friend and guild invites", function()
                return Flag("friendInvite", false)
            end, function(value)
                SetQoL("friendInvite", value)
            end, "Accepts group invites from friends and guild members.")
            api:AddCheckbox("Block stranger duels", function()
                return Flag("blockDuels", false)
            end, function(value)
                SetQoL("blockDuels", value)
            end, "Declines duel requests from players who are not friends or guild members.")
            api:AddCheckbox("Block stranger pet duels", function()
                return Flag("blockPetDuels", false)
            end, function(value)
                SetQoL("blockPetDuels", value)
            end)
            api:AddCheckbox("Block stranger guild invites", function()
                return Flag("blockGuild", false)
            end, function(value)
                SetQoL("blockGuild", value)
            end, "Declines guild invites from players who are not friends.")
            api:AddCheckbox("Auto-release in battlegrounds", function()
                return Flag("autoRelease", false)
            end, function(value)
                SetQoL("autoRelease", value)
            end, "Releases your spirit automatically in battlegrounds and arenas.")
        elseif activeTab == "interface" then
            api:AddSection("Interface, map, and combat")
            local partyRaidRow = api:AddCheckbox("Hide Default Party & Raid Frames", function()
                return QoLDB().hideBlizzardPartyRaid == true
            end, function(value)
                SetQoL("hideBlizzardPartyRaid", value == true)
            end, "Hides Blizzard's default party frames, raid frames, and raid manager drawer while leaving Player, Target, and Focus frames untouched.")
            local partyRaidCheck = partyRaidRow and partyRaidRow.checkButton
            if partyRaidCheck then
                local function SyncPartyRaidCheck(self)
                    self:SetChecked(QoLDB().hideBlizzardPartyRaid == true)
                end
                SyncPartyRaidCheck(partyRaidCheck)
                if partyRaidCheck.HookScript then
                    partyRaidCheck:HookScript("OnShow", SyncPartyRaidCheck)
                end
                if partyRaidRow.HookScript then
                    partyRaidRow:HookScript("OnShow", function()
                        SyncPartyRaidCheck(partyRaidCheck)
                    end)
                end
                function partyRaidRow:Refresh()
                    SyncPartyRaidCheck(partyRaidCheck)
                end
            end
            api:AddCheckbox("Quest log collapse arrow", function()
                return Flag("questLogCollapse", true)
            end, function(value)
                SetQoL("questLogCollapse", value)
            end, "Puts an arrow on the seam between the world map and the quest list. Built into Xius Core. Protected map changes wait until combat ends.")
            api:AddCheckbox("Show quest levels", function()
                return Flag("questLevels", false)
            end, function(value)
                SetQoL("questLevels", value)
            end, "Adds the quest level, colored by difficulty, in front of each quest name.")
            api:AddCheckbox("Auto-stand and dismount", function()
                return Flag("standDismount", false)
            end, function(value)
                SetQoL("standDismount", value)
            end, "Stands up or dismounts when an ability fails because you are sitting or mounted.")
            api:AddCheckbox("Easy item destroy", function()
                return Flag("easyDestroy", false)
            end, function(value)
                SetQoL("easyDestroy", value)
            end, "Fills DELETE in the destroy box so you only click Accept.")
            api:AddCheckbox("Hide red error text", function()
                return Flag("hideErrors", false)
            end, function(value)
                SetQoL("hideErrors", value)
            end, "Hides messages such as Ability is not ready yet.")
            api:AddCheckbox("Hide the talking head", function()
                return Flag("hideTalkingHead", false)
            end, function(value)
                SetQoL("hideTalkingHead", value)
            end)
            api:AddCheckbox("Hide Blizzard Quest Tracker", function()
                return Flag("hideObjectives", false)
            end, function(value)
                SetQoL("hideObjectives", value)
            end, "Hides Blizzard's default quest/objective tracker frame on the right side of the screen. Uncheck to show it again.")
            api:AddCheckbox("Mute mount and train emotes", function()
                return Flag("muteMountEmotes", false)
            end, function(value)
                SetQoL("muteMountEmotes", value)
            end, "Hides mount and training emotes that mention you.")
            local ft = _G.XiusCore and _G.XiusCore.ForeverTweaks
            if ft then
                api:AddSection("SoundFileID Muter")
                for i = 1, #ft.SOUND_GROUPS do
                    local grp = ft.SOUND_GROUPS[i]
                    api:AddCheckbox(grp.label, function()
                        return ft.GetSoundToggle(grp.key)
                    end, function(value)
                        ft.SetSoundToggle(grp.key, value)
                    end, grp.tip)
                end
                if api.AddInput then
                    api:AddInput("Custom muted SoundFileIDs", function()
                        return ft.GetCustomSoundIDs()
                    end, function(value)
                        ft.SetCustomSoundIDs(value)
                    end, "Comma- or space-separated WoW SoundFileIDs to mute via MuteSoundFile.")
                end
                api:AddSection("Forever Game Settings (Hidden CVars)")
                for i = 1, #ft.CVAR_DEFS do
                    local def = ft.CVAR_DEFS[i]
                    api:AddCheckbox(def.label, function()
                        return ft.GetCVarToggle(def.key)
                    end, function(value)
                        ft.SetCVarToggle(def.key, value)
                    end, def.tip)
                end
                if api.AddButton then
                    api:AddButton("Restore Original CVars", function()
                        ft.RestoreAllCVars()
                    end)
                end
            end
            local mr = _G.XiusCore and _G.XiusCore.MerchantRestock
            if mr then
                api:AddSection("Merchant Auto-Restock")
                api:AddCheckbox("Enable Merchant Auto-Restock", function()
                    return mr.IsEnabled()
                end, function(value)
                    mr.SetEnabled(value)
                end, "Automatically buys missing ammo, reagents, or food at merchants using bundle-safe BAG_UPDATE delta polling. Hold Shift at a merchant to skip.")
                if api.AddInput then
                    api:AddInput("Restock targets (itemID:qty)", function()
                        return mr.FormatListText()
                    end, function(value)
                        mr.SetListFromText(value)
                    end, "Comma-separated itemID:targetQty pairs for this character (e.g. 2512:2000, 1708:20).")
                end
                if api.AddButton then
                    api:AddButton("Clear Restock List", function()
                        mr.ClearList()
                    end)
                end
            end
            api:AddCheckbox("Class-colored name backgrounds", function()
                return Flag("classNameBg", false)
            end, function(value)
                SetQoL("classNameBg", value)
            end, "Paints a class gradient inside the player, target, and focus name plates and turns those names white. Hostile, neutral, and friendly creatures use crimson, amber, and green. Uncheck to restore the normal frames.")
            api:AddCheckbox("Character sheet durability display", function()
                return Flag("durability", true)
            end, function(value)
                SetQoL("durability", value)
            end, "Shows current/max durability outside each equipped gear slot and an armored-man total durability readout in the bottom-left corner of the character sheet.")
            api:AddSection("Chat")
            api:AddCheckbox("Save chat history across reloads", function()
                return Flag("saveChatHistory", true)
            end, function(value)
                SetQoL("saveChatHistory", value)
            end, "Keeps the last 200 lines per chat window (Combat Log excluded) in XiusUIDB so they come back after /reload or relog.")
            api:AddCheckbox("Chat copy button", function()
                return Flag("chatCopyButton", true)
            end, function(value)
                SetQoL("chatCopyButton", value)
            end, "Shows a copy icon in the bottom-right corner of each chat window when you hover over it. Click to open a color-preserved copy window where you can highlight and press Ctrl+C.")
            api:AddCheckbox("Clickable URL links in chat", function()
                return Flag("chatCopyUrl", true)
            end, function(value)
                SetQoL("chatCopyUrl", value)
            end, "Highlights web links in chat so clicking them opens a compact copy box with the URL pre-selected for Ctrl+C.")
            api:AddColorPicker("Chat URL link color", function()
                local c = QoLDB().chatUrlColor
                if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
                    return c.r, c.g, c.b
                end
                return 0, 0.678431, 1
            end, function(r, g, b)
                QoLDB().chatUrlColor = { r = r, g = g, b = b }
            end, "Color used to highlight clickable URL links in chat.")
            api:AddCheckbox("Disable chat fade", function()
                return Flag("chatDisableFade", false)
            end, function(value)
                SetQoL("chatDisableFade", value)
            end, "Prevents chat messages from fading out when you are not hovering over the chat window.")
            api:AddSlider("Max lines copied", 50, 1000, 25, function()
                local n = tonumber(QoLDB().chatCopyMaxLines) or 500
                return math.max(50, math.min(1000, n))
            end, function(value)
                QoLDB().chatCopyMaxLines = math.floor(value + 0.5)
            end, "Maximum number of recent lines loaded into the chat copy window.")
            api:AddCheckbox("Scroll chat history with Up/Down arrow keys", function()
                return Flag("chatHistoryArrows", true)
            end, function(value)
                SetQoL("chatHistoryArrows", value)
            end, "Lets Up and Down in the chat box scroll through the last 50 messages you sent this session, without holding Alt. Channel and whisper targets are restored with each message.")
            api:AddButtonRow("Clear saved chat", "Clear Saved Chat", function()
                local chat = XiusUI.modules and XiusUI.modules.ChatHistory
                if chat and chat.Clear then
                    chat:Clear()
                elseif QOL and QOL.ClearChatHistory then
                    QOL:ClearChatHistory()
                end
            end, "Wipes the stored chat history for every chat window. Live chat is not cleared.")
        elseif activeTab == "minimap" then
            local MB = XiusUI.modules and XiusUI.modules.MinimapButtons
            local function CollectorDB()
                if MB and MB.GetDB then
                    return MB:GetDB()
                end
                local root = QoLDB()
                if type(root.minimapButtons) ~= "table" then
                    root.minimapButtons = {}
                end
                return root.minimapButtons
            end
            local function ApplyCollector()
                if MB and MB.Apply then
                    MB:Apply()
                elseif QOL and QOL.Apply then
                    QOL:Apply()
                end
            end
            api:AddSection("Minimap button collector")
            api:AddNote(function()
                if MB and MB.StatusText then
                    return MB:StatusText()
                end
                return "Collects addon minimap buttons into one X button."
            end)
            api:AddCheckbox("Collect minimap buttons", function()
                return CollectorDB().enabled ~= false
            end, function(value)
                CollectorDB().enabled = value and true or false
                ApplyCollector()
            end, "Gathers addon minimap icons into one movable X button.")
            api:AddDropdown("Growth layout", {
                { value = "leftdown", text = "Left > Down" },
                { value = "leftup", text = "Left > Up" },
                { value = "downleft", text = "Down > Left" },
                { value = "downright", text = "Down > Right" },
                { value = "rightdown", text = "Right > Down" },
                { value = "rightup", text = "Right > Up" },
                { value = "upleft", text = "Up > Left" },
                { value = "upright", text = "Up > Right" },
            }, function()
                return CollectorDB().direction or "leftdown"
            end, function(value)
                CollectorDB().direction = value
                ApplyCollector()
            end, "Sets the direction the collected buttons attach to the X button.")
            api:AddSlider("Buttons per row", 1, 50, 1, function()
                return CollectorDB().buttonsPerRow or 5
            end, function(value)
                CollectorDB().buttonsPerRow = value
                ApplyCollector()
            end, "How many buttons sit in one row or column at most.")
            api:AddSlider("Scale of the main button", 1, 50, 1, function()
                return CollectorDB().scale or 10
            end, function(value)
                CollectorDB().scale = value
                ApplyCollector()
            end, "Scale of the X collector button. 10 is normal size.")
            api:AddSlider("Scale of the collected buttons", 1, 50, 1, function()
                return CollectorDB().buttonScale or 10
            end, function(value)
                CollectorDB().buttonScale = value
                ApplyCollector()
            end, "Scale of the buttons inside the tray. 10 is normal size.")
            api:AddCheckbox("Auto-close button container", function()
                return CollectorDB().autoClose and true or false
            end, function(value)
                CollectorDB().autoClose = value and true or false
                ApplyCollector()
            end, "Automatically closes the button tray when it is no longer being hovered.")
            if _G.AddonCompartmentFrame then
                api:AddCheckbox("Hide addon compartment frame", function()
                    return CollectorDB().hidecompartment and true or false
                end, function(value)
                    CollectorDB().hidecompartment = value and true or false
                    ApplyCollector()
                end, "Hides the Blizzard addon compartment button.")
            end
            api:AddCheckbox("Hide X icon on main button", function()
                return CollectorDB().hideLogo and true or false
            end, function(value)
                CollectorDB().hideLogo = value and true or false
                ApplyCollector()
            end, "Hides the X icon on the collector button.")
            api:AddButton("Reset position", function()
                if MB and MB.ResetPosition then
                    MB:ResetPosition()
                else
                    CollectorDB().position = nil
                    ApplyCollector()
                end
            end)
            api:AddSection("Include or ignore a button")
            api:AddEditBox("Button name", function()
                if MB and MB.GetDraftName then
                    return MB:GetDraftName()
                end
                return ""
            end, function(value)
                if MB and MB.SetDraftName then
                    MB:SetDraftName(value)
                end
            end, "Type a minimap button frame name, then Include or Ignore it.")
            api:AddButtonGroup({
                {
                    text = "Include",
                    width = 120,
                    onClick = function()
                        if MB and MB.IncludeButton then
                            MB:IncludeButton(MB.GetDraftName and MB:GetDraftName() or "")
                        end
                    end,
                },
                {
                    text = "Ignore",
                    width = 120,
                    onClick = function()
                        if MB and MB.IgnoreButton then
                            MB:IgnoreButton(MB.GetDraftName and MB:GetDraftName() or "")
                        end
                    end,
                },
            })
            api:AddButtonGroup({
                {
                    text = "Include all ignored",
                    width = 160,
                    onClick = function()
                        if MB and MB.IncludeAll then
                            MB:IncludeAll()
                        end
                    end,
                },
                {
                    text = "Clear manual includes",
                    width = 170,
                    onClick = function()
                        if MB and MB.IgnoreAllManual then
                            MB:IgnoreAllManual()
                        end
                    end,
                },
            })
            api:AddButtonRow("Collected buttons", "List in chat", function()
                if MB and MB.ListButtons then
                    MB:ListButtons()
                end
            end, "Prints collected, manually included, and ignored button names. Slash: /xius buttons help")
        end
    end,
})

local DM = XiusUI.modules and XiusUI.modules.DruidMana

local function DruidManaDB()
    if DM and DM.GetDB then
        return DM:GetDB()
    end
    local core = XiusUI.CoreDB and XiusUI:CoreDB() or {}
    if type(core.druidMana) ~= "table" then
        core.druidMana = {}
    end
    return core.druidMana
end

local function SetDruidMana(key, value)
    local db = DruidManaDB()
    db[key] = value
    if DM and DM.Apply then
        DM:Apply()
    end
end

Lib:RegisterModule({
    id = "ClassQoL",
    title = "Class QoL",
    menuTitle = "Class QoL",
    group = "Utilities & System",
    order = 47,
    builtin = true,
    hidePageTitle = true,
    getDB = function()
        return DruidManaDB()
    end,
    onResetDefaults = function()
        if DM and DM.ResetDefaults then
            DM:ResetDefaults()
        end
    end,
    buildContent = function(_, api)
        local db = DruidManaDB()
        local function Flag(key, fallback)
            if db[key] == nil then
                return fallback and true or false
            end
            return db[key] and true or false
        end

        api:AddSection("Druid")
        api:AddCheckbox("Enable Druid mana bar", function()
            return Flag("enabled", false)
        end, function(value)
            SetDruidMana("enabled", value)
        end, "Mana bar under the player frame while in Cat or Bear form (hidden in caster and other mana forms).")
        api:AddCheckbox("Always show text", function()
            return Flag("alwaysShowText", false)
        end, function(value)
            SetDruidMana("alwaysShowText", value)
        end, "Keep mana text visible when Status Text is None; otherwise follows that setting (mouseover still shows it).")

        local showFsr = true
        if DM and DM.HasFiveSecondRule then
            showFsr = DM:HasFiveSecondRule()
        end
        if showFsr then
            api:AddCheckbox("Show five second rule", function()
                return Flag("fiveSecondRule", true)
            end, function(value)
                SetDruidMana("fiveSecondRule", value)
            end, "Marker sweeps the mana bar for 5 seconds after a mana-cost spell.")
        end
    end,
})

Lib:RegisterModule({
    id = "General",
    title = "General",
    menuTitle = "General",
    group = "Core",
    order = 1,
    builtin = true,
    hidePageTitle = true,
    activeSubTab = "general",
    subTabs = {
        { id = "general", text = "General", width = 96 },
        { id = "movers", text = "Movers", width = 96 },
        { id = "debug", text = "Debug", width = 96 },
    },
    getDB = function()
        return GeneralDB()
    end,
    onResetDefaults = function(spec)
        if spec and spec.activeSubTab == "debug" then
            local dbg = XiusUI.modules and XiusUI.modules.Debug
            if dbg and dbg.ResetDefaults then
                dbg.ResetDefaults()
            end
            return
        end
        local general = GeneralDB()
        general.showMinimap = true
        general.minimapClickActions = nil
        general.chat = true
        general.moverGrid = true
        general.moverSnap = true
        general.uiTheme = "blizzard_modern"
        general.accent = { r = 0.898039, g = 0.662745, b = 0.235294 }
        if Lib.SetTheme then
            Lib:SetTheme("blizzard_modern")
        end
        if XiusUI.Media and XiusUI.Media.ApplyAccent then
            XiusUI.Media:ApplyAccent(general.accent.r, general.accent.g, general.accent.b)
        end
        if XiusUI.Movers then
            if XiusUI.Movers.SetGridEnabled then
                XiusUI.Movers:SetGridEnabled(true)
            end
            if XiusUI.Movers.SetSnapEnabled then
                XiusUI.Movers:SetSnapEnabled(true)
            end
        end
        if XiusUI.RefreshMinimapButton then
            XiusUI:RefreshMinimapButton()
        end
        if Lib.ResetWindow then
            Lib:ResetWindow()
        end
        local gold = XiusUI.modules and XiusUI.modules.AccountGold
        if gold and gold.ResetSettings then
            gold:ResetSettings()
        end
        if Lib.RefreshPage then
            Lib:RefreshPage()
        end
    end,
    buildContent = function(_, api, spec)
        local subTab = (spec and spec.activeSubTab) or "general"
        local general = GeneralDB()

        if subTab == "debug" then
            local dbg = XiusUI.modules and XiusUI.modules.Debug
            if dbg and dbg.BuildOptionsContent then
                dbg.BuildOptionsContent(api)
            else
                api:AddNote("Debug module is still loading. Close this window and open it again.")
            end
            return
        end

        if subTab == "movers" then
            api:AddSection("Frame Movers")
            api:AddCheckbox("Show alignment grid when frames are unlocked", function()
                return general.moverGrid ~= false
            end, function(value)
                if XiusUI and XiusUI.Movers and XiusUI.Movers.SetGridEnabled then
                    XiusUI.Movers:SetGridEnabled(value)
                else
                    general.moverGrid = value and true or false
                end
            end, "Shows an alignment grid and center crosshair while frames are unlocked.")
            api:AddCheckbox("Snap dragged frames (6px)", function()
                return general.moverSnap ~= false
            end, function(value)
                if XiusUI and XiusUI.Movers and XiusUI.Movers.SetSnapEnabled then
                    XiusUI.Movers:SetSnapEnabled(value)
                else
                    general.moverSnap = value and true or false
                end
            end, "Snaps dragged frames to screen center or nearby Xius frames within 6px.")
            api:AddCheckbox("Enable Blizzard default frame movers (opt-in)", function()
                return XiusUI and XiusUI.Mover and XiusUI.Mover.IsBlizzardEnabled and XiusUI.Mover:IsBlizzardEnabled() or false
            end, function(value)
                if XiusUI and XiusUI.Mover and XiusUI.Mover.SetBlizzardEnabled then
                    XiusUI.Mover:SetBlizzardEnabled(value)
                end
            end, "Opt-in MoveAny-style overlays for common Blizzard frames (Minimap, Player/Target, Buffs/Debuffs, Quest Tracker, Chat, Tooltip Anchor, Top Widgets, Group Loot, Error Frame). Auto-locks on combat.")
            api:AddButtonGroup({
                {
                    text = "Toggle Frame Lock (/xmove)",
                    width = 185,
                    onClick = function()
                        if XiusUI and XiusUI.Mover and XiusUI.Mover.ToggleUnlock then
                            XiusUI.Mover:ToggleUnlock()
                        elseif Lib.ToggleFramesUnlocked then
                            Lib:ToggleFramesUnlocked()
                        end
                    end,
                },
                {
                    text = "Reset All Movers",
                    width = 140,
                    onClick = function()
                        if XiusUI and XiusUI.Mover and XiusUI.Mover.ResetAll then
                            XiusUI.Mover:ResetAll()
                        end
                    end,
                },
            })
            if XiusUI and XiusUI.Mover and XiusUI.Mover.GetBlizzardCatalog then
                local catalog = XiusUI.Mover:GetBlizzardCatalog()
                if type(catalog) == "table" and #catalog > 0 then
                    api:AddSection("Non-Xius / Blizzard Frames")
                    for i = 1, #catalog do
                        local item = catalog[i]
                        local key = item.key
                        local label = item.label
                        local _, row = api:AddCheckbox(label, function()
                            return XiusUI and XiusUI.Mover and XiusUI.Mover.IsBlizzardFrameEnabled
                                and XiusUI.Mover:IsBlizzardFrameEnabled(key) or false
                        end, function(value)
                            if XiusUI and XiusUI.Mover and XiusUI.Mover.SetBlizzardFrameEnabled then
                                XiusUI.Mover:SetBlizzardFrameEnabled(key, value)
                            end
                        end, "Enable overlay-driven moving for " .. label .. " during Unlock Frames (/xmove). Zero taint; auto-locks in combat.")
                        if row and type(CreateFrame) == "function" then
                            local resetBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                            if resetBtn then
                                resetBtn:SetSize(48, 18)
                                resetBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                                resetBtn:SetText("Reset")
                                if _G.XiusCore and type(_G.XiusCore.ApplyButtonStyle) == "function" then
                                    _G.XiusCore:ApplyButtonStyle(resetBtn, "chrome")
                                end
                                resetBtn:SetScript("OnClick", function()
                                    if XiusUI and XiusUI.Mover and XiusUI.Mover.Reset then
                                        XiusUI.Mover:Reset(key)
                                    end
                                end)
                            end
                        end
                    end
                end
            end
            return
        end

        api:AddSection("Minimap & Window")
        api:AddDropdown("UI Style", Lib.THEMES or {
            { value = "blizzard_modern", text = "Blizzard Modern" },
            { value = "classic_2005", text = "Classic 2005" },
            { value = "modern_dark", text = "Modern Dark" },
        }, function()
            if _G.XiusCore and _G.XiusCore.GetActiveStyle then
                return _G.XiusCore:GetActiveStyle()
            end
            return Lib.GetTheme and Lib:GetTheme() or "blizzard_modern"
        end, function(value)
            if Lib.SetTheme then
                Lib:SetTheme(value)
            elseif _G.XiusCore and _G.XiusCore.SetActiveStyle then
                _G.XiusCore:SetActiveStyle(value)
            else
                general.uiTheme = value
            end
        end, "Global UI theme applied live across all Xius windows, borders, and HUD frames.")
        api:AddCheckbox("Show Minimap Button", function()
            return general.showMinimap ~= false
        end, function(value)
            general.showMinimap = value and true or false
            if XiusUI.RefreshMinimapButton then
                XiusUI:RefreshMinimapButton()
            end
        end, "Shows the Xius Core minimap button. Drag it to move it around the minimap.")
        api:AddCheckbox("Shell chat notices", function()
            return general.chat ~= false
        end, function(value)
            general.chat = value and true or false
        end, "Shows short Xius Core load messages.")
        local actions = ns.MinimapActions
        local buttonRows = {}
        api:AddDropdown("Editing Modifier", actions.modifiers, function()
            return minimapModifier
        end, function(value)
            minimapModifier = value
            for _, row in ipairs(buttonRows) do row:Refresh() end
        end, "Choose which five minimap bindings to edit. Clicks with multiple modifiers held are ignored.")
        for index, binding in ipairs(actions.bindings) do
            buttonRows[index] = api:AddDropdown(binding.text, actions.choices, function()
                return actions.Get(minimapModifier, binding)
            end, function(value)
                actions.Set(minimapModifier, binding, value)
            end, "Choose what this click does on the Xius Core minimap button. Select None to leave it unbound.",
                { maxVisible = 12 })
        end
        api:AddButton("Reset Window", function()
            if Lib.ResetWindow then
                Lib:ResetWindow()
            end
        end)

        local gold = XiusUI.modules and XiusUI.modules.AccountGold
        if gold and gold.GetDB then
            local function GoldDB()
                return gold:GetDB()
            end
            api:AddSection("Account Gold")
            api:AddCheckbox("Enable Account Gold Tracking", function()
                return GoldDB().enabled ~= false
            end, function(value)
                GoldDB().enabled = value and true or false
                if gold.SyncEvents then
                    gold:SyncEvents()
                end
            end, "Records each character's gold and shows the account list on bag-coin hover. /xius gold prints the raw list.")
            api:AddCheckbox("Show Character Last Names", function()
                return GoldDB().showLastNames ~= false
            end, function(value)
                GoldDB().showLastNames = value and true or false
            end, "Shows First Last on Forever instead of first name only.")
            api:AddCheckbox("Hide characters with 0 copper", function()
                return GoldDB().hideZero and true or false
            end, function(value)
                GoldDB().hideZero = value and true or false
            end, "Hides characters with no saved gold.")
            api:AddButtonGroup({
                {
                    text = "Manage Characters...",
                    width = 165,
                    onClick = function()
                        if gold.OpenManager then
                            gold:OpenManager()
                        end
                    end,
                },
                {
                    text = "Prune All Except You",
                    width = 165,
                    onClick = function()
                        if gold.PromptPrune then
                            gold:PromptPrune()
                        end
                    end,
                },
            })
        end
    end,
})
