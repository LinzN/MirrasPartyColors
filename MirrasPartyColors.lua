local ADDON = ...
local PREFIX = "|cff33ccffMPC|r: "

local L = {
    SUBTITLE      = "Class colors for the original party frames.",
    ENABLED       = "Class-colored health bars",
    ENABLED_DESC  = "Colors your party members' health bars in their class color.",
    NAME          = "Class-colored names",
    NAME_DESC     = "Also colors the name above each party frame.",
    FLAT          = "Flat bar texture",
    FLAT_DESC     = "Uses a plain texture instead of the desaturated Blizzard texture (stronger colors).",
    AURAS         = "Buffs and debuffs",
    AURAS_DESC    = "Shows each party member's debuffs and buffs below their party frame.",
    PREVIEW       = "Preview",
    PREVIEW_DESC  = "(dummy party – updates live with your settings)",
    SHUFFLE       = "Shuffle classes",
    RESET         = "Restore defaults",
    RESET_DONE    = "Settings restored to defaults.",
    HINT          = "Note: Only affects the original party frames. \"Use Raid-Style Party Frames\" must be disabled in the Blizzard options.\nQuick access: /mpc",
    ON            = "on",
    OFF           = "off",
    CHAT_ENABLED  = "Class colors",
    CHAT_NAME     = "Class-colored names",
    CHAT_FLAT     = "Flat texture",
    CHAT_AURAS    = "Buffs and debuffs",
}

local defaults = {
    enabled   = true,
    colorName = false,
    flat      = false,
    showAuras = true,
}

local FLAT_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local db
local hooked = {}
local originalNameColor = {}

local function GetMemberFrames()
    local frames = {}
    if PartyFrame then
        if PartyFrame.PartyMemberFramePool and PartyFrame.PartyMemberFramePool.EnumerateActive then
            for frame in PartyFrame.PartyMemberFramePool:EnumerateActive() do
                frames[#frames + 1] = frame
            end
        end
        if #frames == 0 then
            for i = 1, 4 do
                local f = PartyFrame["MemberFrame" .. i]
                if f then frames[#frames + 1] = f end
            end
        end
    end
    if #frames == 0 then
        for i = 1, 4 do
            local f = _G["PartyMemberFrame" .. i]
            if f then frames[#frames + 1] = f end
        end
    end
    return frames
end

local function GetHealthBar(frame)
    return frame.healthbar
        or frame.HealthBar
        or (frame.HealthBarContainer and frame.HealthBarContainer.HealthBar)
        or (frame.GetName and frame:GetName() and _G[frame:GetName() .. "HealthBar"])
end

local function GetNameText(frame)
    return frame.name or frame.Name
        or (frame.GetName and frame:GetName() and _G[frame:GetName() .. "Name"])
end

local function GetUnit(frame)
    return frame.unit or (frame.GetAttribute and frame:GetAttribute("unit"))
end

local function GetClassColor(unit)
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    local _, class = UnitClass(unit)
    if not class then return end
    local c = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
end

local barState = setmetatable({}, { __mode = "k" })

local function GetState(bar)
    local st = barState[bar]
    if not st then
        st = {}
        barState[bar] = st
    end
    return st
end

local function RememberOriginalTexture(bar, st)
    local tex = bar:GetStatusBarTexture()
    if not tex then return end
    st.origAtlas = tex.GetAtlas and tex:GetAtlas() or nil
    st.origTexture = (not st.origAtlas) and tex:GetTexture() or nil
end

local function RestoreBar(bar, st)
    if st.flat then
        if st.origAtlas then
            local tex = bar:GetStatusBarTexture()
            if tex and tex.SetAtlas then tex:SetAtlas(st.origAtlas, true) end
        elseif st.origTexture then
            bar:SetStatusBarTexture(st.origTexture)
        end
        st.flat = nil
    end
    local tex = bar:GetStatusBarTexture()
    if tex and tex.SetDesaturated then tex:SetDesaturated(false) end
    bar:SetStatusBarColor(1, 1, 1)
    st.colored = nil
end

local function ApplyToFrame(frame)
    if not frame or not db then return end
    local bar = GetHealthBar(frame)
    local unit = GetUnit(frame)
    local r, g, b = GetClassColor(unit)
    local active = db.enabled and r ~= nil

    if bar then
        local st = GetState(bar)
        local offline = db.enabled and unit and UnitExists(unit) and UnitIsConnected and not UnitIsConnected(unit)
        if offline then
            local tex = bar:GetStatusBarTexture()
            if tex and tex.SetDesaturated then tex:SetDesaturated(true) end
            bar:SetStatusBarColor(0.5, 0.5, 0.5)
            st.colored = true
        elseif active then
            if db.flat then
                if not st.flat then
                    RememberOriginalTexture(bar, st)
                    bar:SetStatusBarTexture(FLAT_TEXTURE)
                    st.flat = true
                end
            elseif st.flat then
                RestoreBar(bar, st)
            end
            local tex = bar:GetStatusBarTexture()
            if tex and tex.SetDesaturated then tex:SetDesaturated(true) end
            bar:SetStatusBarColor(r, g, b)
            st.colored = true
        elseif st.colored or st.flat then
            RestoreBar(bar, st)
        end
    end

    local name = GetNameText(frame)
    if name then
        if not originalNameColor[name] then
            originalNameColor[name] = { name:GetTextColor() }
        end
        if db.colorName and active then
            name:SetTextColor(r, g, b)
        else
            local o = originalNameColor[name]
            name:SetTextColor(o[1], o[2], o[3])
        end
    end
end

local MAX_DEBUFFS = 4
local MAX_BUFFS = 8
local AURA_SIZE = 15
local AURA_SPACING = 2
local AURA_GROUP_GAP = 6
local auraRows = setmetatable({}, { __mode = "k" })

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

local function GetDebuffColor(dispelName)
    local colors = DebuffTypeColor
    local c
    if colors and not IsSecret(dispelName) then
        c = colors[dispelName or "none"]
    end
    c = c or (colors and colors.none)
    if c then return c.r, c.g, c.b end
    return 0.8, 0, 0
end

local function AuraButton_OnEnter(self)
    if not self.unit or not self.auraInstanceID then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    local method = self.isBuff and GameTooltip.SetUnitBuffByAuraInstanceID or GameTooltip.SetUnitDebuffByAuraInstanceID
    if method and pcall(method, GameTooltip, self.unit, self.auraInstanceID) then
        GameTooltip:Show()
    else
        GameTooltip:Hide()
    end
end

local function AuraButton_OnLeave(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function CreateAuraButton(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(AURA_SIZE, AURA_SIZE)
    b:EnableMouse(true)
    if b.SetMouseClickEnabled then b:SetMouseClickEnabled(false) end

    b.Border = b:CreateTexture(nil, "BACKGROUND")
    b.Border:SetPoint("TOPLEFT", -1, 1)
    b.Border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.Border:SetColorTexture(0, 0, 0, 1)

    b.Icon = b:CreateTexture(nil, "ARTWORK")
    b.Icon:SetAllPoints()
    b.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    b.Cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.Cooldown:SetAllPoints()
    b.Cooldown:SetReverse(true)
    b.Cooldown:SetDrawEdge(false)
    if b.Cooldown.SetHideCountdownNumbers then b.Cooldown:SetHideCountdownNumbers(true) end

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(b.Cooldown:GetFrameLevel() + 1)
    b.Count = overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.Count:SetPoint("BOTTOMRIGHT", 3, -2)

    b:SetScript("OnEnter", AuraButton_OnEnter)
    b:SetScript("OnLeave", AuraButton_OnLeave)
    return b
end

local function SetupAuraButton(b, unit, aura, isBuff)
    local id = aura.auraInstanceID
    if IsSecret(id) then id = nil end
    b.unit = unit
    b.isBuff = isBuff
    b.auraInstanceID = id

    b.Icon:SetTexture(aura.icon)

    local apps = aura.applications
    if not IsSecret(apps) then
        if apps and apps > 1 then
            b.Count:SetText(apps >= 100 and "*" or apps)
        else
            b.Count:SetText("")
        end
    elseif id and C_UnitAuras.GetAuraApplicationDisplayCount then
        b.Count:SetText(C_UnitAuras.GetAuraApplicationDisplayCount(unit, id, 2, 99))
    else
        b.Count:SetText("")
    end

    local expiration, duration = aura.expirationTime, aura.duration
    if not IsSecret(expiration) and not IsSecret(duration) then
        if expiration and duration and expiration > 0 and duration > 0 then
            b.Cooldown:SetCooldown(expiration - duration, duration)
        else
            b.Cooldown:Clear()
        end
    else
        local done = false
        if id and C_UnitAuras.GetAuraDuration and b.Cooldown.SetCooldownFromDurationObject then
            local ok, durationObject = pcall(C_UnitAuras.GetAuraDuration, unit, id)
            if ok and durationObject then
                done = pcall(b.Cooldown.SetCooldownFromDurationObject, b.Cooldown, durationObject)
            end
        end
        if not done then b.Cooldown:Clear() end
    end

    if isBuff then
        b.Border:SetColorTexture(0, 0, 0, 1)
    else
        local r, g, bl = GetDebuffColor(aura.dispelName)
        b.Border:SetColorTexture(r, g, bl, 1)
    end
    b:Show()
end

local function GetAuraRow(frame)
    local row = auraRows[frame]
    if row then return row end
    row = CreateFrame("Frame", nil, frame)
    row:SetSize(1, AURA_SIZE)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 48, -43)
    row:SetFrameLevel(frame:GetFrameLevel() + 10)
    row.buttons = {}
    auraRows[frame] = row
    return row
end

local function AurasRestricted()
    return C_Secrets ~= nil and C_Secrets.ShouldAurasBeSecret ~= nil and C_Secrets.ShouldAurasBeSecret()
end

local function IsAuraIndexSecret(unit, index, filter)
    return C_Secrets ~= nil and C_Secrets.ShouldUnitAuraIndexBeSecret ~= nil
        and C_Secrets.ShouldUnitAuraIndexBeSecret(unit, index, filter)
end

local function SetBlizzardAurasVisible(frame, visible)
    local blizzardAuras = frame.AuraFrameContainer
    if blizzardAuras and blizzardAuras.SetAlpha then
        blizzardAuras:SetAlpha(visible and 1 or 0)
    end
end

local function UpdateAuras(frame)
    if not frame or not db then return end
    local row = auraRows[frame]
    local unit = GetUnit(frame)
    local active = db.showAuras and unit and UnitExists(unit)
        and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
        and not AurasRestricted()
    if not active then
        if row then row:Hide() end
        SetBlizzardAurasVisible(frame, true)
        return
    end
    row = row or GetAuraRow(frame)

    local count, x = 0, 0
    local function Fill(filter, max, isBuff)
        local shown = 0
        for i = 1, 40 do
            if shown >= max then break end
            if IsAuraIndexSecret(unit, i, filter) then return nil end
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            if not ok then return nil end
            if not aura then break end
            count = count + 1
            shown = shown + 1
            local b = row.buttons[count]
            if not b then
                b = CreateAuraButton(row)
                row.buttons[count] = b
            end
            b:ClearAllPoints()
            b:SetPoint("LEFT", row, "LEFT", x, 0)
            x = x + AURA_SIZE + AURA_SPACING
            SetupAuraButton(b, unit, aura, isBuff)
        end
        return shown
    end

    local debuffs = Fill("HARMFUL", MAX_DEBUFFS, false)
    local buffs
    if debuffs then
        if debuffs > 0 then x = x + AURA_GROUP_GAP - AURA_SPACING end
        buffs = Fill("HELPFUL", MAX_BUFFS, true)
    end

    if not debuffs or not buffs then
        row:Hide()
        SetBlizzardAurasVisible(frame, true)
        return
    end

    for i = count + 1, #row.buttons do
        row.buttons[i]:Hide()
    end
    row:Show()
    SetBlizzardAurasVisible(frame, false)
end

local function HookFrame(frame)
    if hooked[frame] then return end
    hooked[frame] = true

    local function onArtReset()
        local bar = GetHealthBar(frame)
        if bar and barState[bar] then barState[bar].flat = nil end
        ApplyToFrame(frame)
    end
    for _, method in ipairs({ "ToPlayerArt", "ToVehicleArt" }) do
        if type(frame[method]) == "function" then
            hooksecurefunc(frame, method, onArtReset)
        end
    end
    for _, method in ipairs({ "UpdateMember", "UpdateArt", "Setup" }) do
        if type(frame[method]) == "function" then
            hooksecurefunc(frame, method, function() ApplyToFrame(frame) end)
        end
    end
    if type(frame.UpdateMember) == "function" then
        hooksecurefunc(frame, "UpdateMember", function() UpdateAuras(frame) end)
    end

    frame:HookScript("OnShow", function()
        ApplyToFrame(frame)
        UpdateAuras(frame)
    end)
end

local function UpdateAll()
    for _, frame in ipairs(GetMemberFrames()) do
        HookFrame(frame)
        ApplyToFrame(frame)
        UpdateAuras(frame)
    end
end

local CreateOptionsPanel

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("UNIT_NAME_UPDATE")
f:RegisterEvent("UNIT_ENTERED_VEHICLE")
f:RegisterEvent("UNIT_EXITED_VEHICLE")
f:RegisterEvent("UNIT_CONNECTION")
f:RegisterEvent("UNIT_AURA")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")

f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        MPC_DB = MPC_DB or {}
        for k, v in pairs(defaults) do
            if MPC_DB[k] == nil then MPC_DB[k] = v end
        end
        db = MPC_DB

        if PartyFrame and type(PartyFrame.UpdatePartyFrames) == "function" then
            hooksecurefunc(PartyFrame, "UpdatePartyFrames", UpdateAll)
        end
        if type(UnitFrameHealthBar_Update) == "function" then
            hooksecurefunc("UnitFrameHealthBar_Update", function(bar)
                if not bar then return end
                local parent = bar.unitFrame or bar.partyFrame
                if not parent and bar.GetParent then
                    parent = bar:GetParent()
                    if parent and not hooked[parent] and parent.GetParent then parent = parent:GetParent() end
                end
                if parent and hooked[parent] then ApplyToFrame(parent) end
            end)
        end
        CreateOptionsPanel()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if not db then return end
    if event == "UNIT_AURA" then
        if not db.showAuras then return end
        for frame in pairs(hooked) do
            if GetUnit(frame) == arg1 then UpdateAuras(frame) end
        end
        return
    end
    C_Timer.After(0, UpdateAll)
end)

local PANEL_NAME = "Mirra's Party Colors"
local settingsCategory
local panel
local checkboxes = {}

local function OpenSettings()
    if Settings and Settings.OpenToCategory and settingsCategory then
        Settings.OpenToCategory(settingsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory and panel then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

local function CreateCheckbox(parent, key, label, desc, anchor, yOffset)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == parent.title and -2 or 0, yOffset)

    local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    text:SetText(label)

    local sub = cb:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -3)
    sub:SetWidth(520)
    sub:SetJustifyH("LEFT")
    sub:SetText(desc)

    cb:SetScript("OnClick", function(self)
        db[key] = self:GetChecked() and true or false
        if PlaySound and SOUNDKIT then
            PlaySound(db[key] and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        end
        UpdateAll()
        parent:Refresh()
    end)

    cb.key = key
    cb.label = text
    cb.desc = sub
    checkboxes[#checkboxes + 1] = cb
    return cb
end

CreateOptionsPanel = function()
    panel = CreateFrame("Frame")
    panel:Hide()
    panel.name = PANEL_NAME

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(PANEL_NAME)
    panel.title = title

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText(L.SUBTITLE)

    local anchorForFirst = CreateFrame("Frame", nil, panel)
    anchorForFirst:SetSize(1, 1)
    anchorForFirst:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", -2, -10)

    local cbEnabled = CreateCheckbox(panel, "enabled",
        L.ENABLED, L.ENABLED_DESC,
        anchorForFirst, -4)

    local cbName = CreateCheckbox(panel, "colorName",
        L.NAME, L.NAME_DESC,
        cbEnabled, -22)

    local cbFlat = CreateCheckbox(panel, "flat",
        L.FLAT, L.FLAT_DESC,
        cbName, -22)
    local cbAuras = CreateCheckbox(panel, "showAuras",
        L.AURAS, L.AURAS_DESC,
        cbFlat, -22)
    cbName.dependsOnEnabled = true
    cbFlat.dependsOnEnabled = true

    local previewTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    previewTitle:SetPoint("TOPLEFT", cbAuras, "BOTTOMLEFT", 2, -34)
    previewTitle:SetText(L.PREVIEW)

    local previewSub = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    previewSub:SetPoint("LEFT", previewTitle, "RIGHT", 8, 0)
    previewSub:SetText(L.PREVIEW_DESC)

    local dummyNames = { "Thandrel", "Lyssia", "Brukk", "Venna" }
    local dummyFill  = { 0.92, 0.64, 0.81, 0.47 }
    local dummyHP    = { "41.2k", "22.8k", "33.5k", "17.1k" }
    local dummyClass = { "PALADIN", "MAGE", "DRUID", "HUNTER" }
    local dummyAuras = {
        { { "Spell_Shadow_ShadowWordPain", "Magic" }, { "Spell_Holy_WordFortitude" }, { "Spell_Nature_Regeneration" } },
        { { "Spell_Holy_WordFortitude" }, { "Spell_Holy_MagicalSentry" }, { "Spell_Nature_Rejuvenation" } },
        { { "Spell_Nature_CorrosiveBreath", "Poison" }, { "Spell_Holy_WordFortitude" }, { "Spell_Holy_Renew" } },
        { { "Spell_Shadow_CurseOfSargeras", "Curse" }, { "Spell_Nature_NullifyDisease", "Disease" }, { "Spell_Holy_WordFortitude" } },
    }
    local DUMMY_AURA_SIZE = 12
    local dummies = {}

    local function SetClassIcon(tex, class)
        if CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
            tex:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            tex:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
        else
            tex:SetTexCoord(0, 1, 0, 1)
            tex:SetAtlas("classicon-" .. class:lower())
        end
    end

    for i = 1, 4 do
        local d = CreateFrame("Frame", nil, panel)
        d:SetSize(260, 50)
        d:SetPoint("TOPLEFT", previewTitle, "BOTTOMLEFT", 0, -10 - (i - 1) * 54)

        local ring = d:CreateTexture(nil, "BACKGROUND")
        ring:SetSize(44, 44)
        ring:SetPoint("TOPLEFT", 0, 0)
        ring:SetColorTexture(0, 0, 0, 0)
        local portrait = d:CreateTexture(nil, "ARTWORK")
        portrait:SetSize(40, 40)
        portrait:SetPoint("CENTER", ring, "CENTER")

        local name = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 6, -2)
        name:SetText(dummyNames[i])

        local hp = CreateFrame("StatusBar", nil, d)
        hp:SetSize(190, 14)
        hp:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
        hp:SetMinMaxValues(0, 1)
        hp:SetValue(dummyFill[i])
        local hpBg = hp:CreateTexture(nil, "BACKGROUND")
        hpBg:SetAllPoints()
        hpBg:SetColorTexture(0, 0, 0, 0.7)
        local hpText = hp:CreateFontString(nil, "OVERLAY", "TextStatusBarText")
        hpText:SetPoint("CENTER")
        hpText:SetText(dummyHP[i])

        local mp = CreateFrame("StatusBar", nil, d)
        mp:SetSize(190, 6)
        mp:SetPoint("TOPLEFT", hp, "BOTTOMLEFT", 0, -2)
        mp:SetStatusBarTexture(FLAT_TEXTURE)
        mp:SetStatusBarColor(0, 0.45, 1)
        mp:SetMinMaxValues(0, 1)
        mp:SetValue(0.85)
        local mpBg = mp:CreateTexture(nil, "BACKGROUND")
        mpBg:SetAllPoints()
        mpBg:SetColorTexture(0, 0, 0, 0.7)

        local auraRow = CreateFrame("Frame", nil, d)
        auraRow:SetSize(1, DUMMY_AURA_SIZE)
        auraRow:SetPoint("TOPLEFT", mp, "BOTTOMLEFT", 1, -4)
        local x = 0
        local lastWasDebuff = false
        for _, a in ipairs(dummyAuras[i]) do
            local isDebuff = a[2] ~= nil
            if lastWasDebuff and not isDebuff then x = x + AURA_GROUP_GAP - AURA_SPACING end
            local border = auraRow:CreateTexture(nil, "BACKGROUND")
            border:SetSize(DUMMY_AURA_SIZE + 2, DUMMY_AURA_SIZE + 2)
            border:SetPoint("TOPLEFT", auraRow, "TOPLEFT", x - 1, 1)
            if isDebuff then
                local r, g, b = GetDebuffColor(a[2])
                border:SetColorTexture(r, g, b, 1)
            else
                border:SetColorTexture(0, 0, 0, 1)
            end
            local icon = auraRow:CreateTexture(nil, "ARTWORK")
            icon:SetSize(DUMMY_AURA_SIZE, DUMMY_AURA_SIZE)
            icon:SetPoint("TOPLEFT", auraRow, "TOPLEFT", x, 0)
            icon:SetTexture("Interface\\Icons\\" .. a[1])
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            x = x + DUMMY_AURA_SIZE + AURA_SPACING
            lastWasDebuff = isDebuff
        end

        d.portrait, d.name, d.hp, d.auras = portrait, name, hp, auraRow
        dummies[i] = d
    end

    local shuffleBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    shuffleBtn:SetSize(140, 22)
    shuffleBtn:SetPoint("LEFT", dummies[1], "RIGHT", 16, 0)
    shuffleBtn:SetText(L.SHUFFLE)
    shuffleBtn:SetScript("OnClick", function()
        local pool = {}
        for _, class in ipairs(CLASS_SORT_ORDER or dummyClass) do
            if RAID_CLASS_COLORS[class] then pool[#pool + 1] = class end
        end
        for i = 1, 4 do
            if #pool == 0 then break end
            dummyClass[i] = table.remove(pool, math.random(#pool))
        end
        panel:Refresh()
    end)

    local blizzBarAtlas
    local function GetBlizzardBarAtlas()
        if blizzBarAtlas then return blizzBarAtlas end
        for _, frame in ipairs(GetMemberFrames()) do
            local bar = GetHealthBar(frame)
            if bar then
                local st = barState[bar]
                local atlas = st and st.origAtlas
                if not atlas and not (st and st.flat) then
                    local tex = bar:GetStatusBarTexture()
                    atlas = tex and tex.GetAtlas and tex:GetAtlas()
                end
                if atlas then blizzBarAtlas = atlas; return atlas end
            end
        end
        local guess = "UI-HUD-UnitFrame-Party-PortraitOn-Bar-Health"
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(guess) then
            blizzBarAtlas = guess
        end
        return blizzBarAtlas
    end

    local function RefreshDummies()
        local atlas = GetBlizzardBarAtlas()
        for i, d in ipairs(dummies) do
            local class = dummyClass[i]
            local c = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or RAID_CLASS_COLORS[class]
            SetClassIcon(d.portrait, class)

            local hp = d.hp
            if db.enabled and db.flat then
                hp:SetStatusBarTexture(FLAT_TEXTURE)
            elseif atlas then
                hp:SetStatusBarTexture(FLAT_TEXTURE)
                hp:GetStatusBarTexture():SetAtlas(atlas)
            else
                hp:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
            end
            local tex = hp:GetStatusBarTexture()

            if db.enabled and c then
                if tex and tex.SetDesaturated then tex:SetDesaturated(true) end
                hp:SetStatusBarColor(c.r, c.g, c.b)
            else
                if tex and tex.SetDesaturated then tex:SetDesaturated(false) end
                if atlas and not db.flat then
                    hp:SetStatusBarColor(1, 1, 1)
                else
                    hp:SetStatusBarColor(0, 1, 0)
                end
            end

            if db.enabled and db.colorName and c then
                d.name:SetTextColor(c.r, c.g, c.b)
            else
                d.name:SetTextColor(1, 0.82, 0)
            end
            d.auras:SetShown(db.showAuras)
        end
    end

    local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetBtn:SetSize(140, 22)
    resetBtn:SetPoint("TOPLEFT", shuffleBtn, "BOTTOMLEFT", 0, -8)
    resetBtn:SetText(L.RESET)
    resetBtn:SetScript("OnClick", function()
        for k, v in pairs(defaults) do db[k] = v end
        UpdateAll()
        panel:Refresh()
        print(PREFIX .. L.RESET_DONE)
    end)

    local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", dummies[4], "BOTTOMLEFT", 2, -10)
    hint:SetWidth(520)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.HINT)

    function panel:Refresh()
        for _, cb in ipairs(checkboxes) do
            cb:SetChecked(db[cb.key])
            local enabled = not cb.dependsOnEnabled or db.enabled
            if enabled then
                cb:Enable()
                cb.label:SetFontObject("GameFontHighlight")
            else
                cb:Disable()
                cb.label:SetFontObject("GameFontDisable")
            end
        end
        RefreshDummies()
    end
    panel:SetScript("OnShow", panel.Refresh)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, PANEL_NAME)
        Settings.RegisterAddOnCategory(settingsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

local function OnOff(v) return v and ("|cff00ff00" .. L.ON .. "|r") or ("|cffff0000" .. L.OFF .. "|r") end

SLASH_MPC1 = "/mpc"
SlashCmdList.MPC = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "toggle" then
        db.enabled = not db.enabled
        print(PREFIX .. L.CHAT_ENABLED .. " " .. OnOff(db.enabled))
    elseif msg == "name" then
        db.colorName = not db.colorName
        print(PREFIX .. L.CHAT_NAME .. " " .. OnOff(db.colorName))
    elseif msg == "flat" then
        db.flat = not db.flat
        print(PREFIX .. L.CHAT_FLAT .. " " .. OnOff(db.flat))
    elseif msg == "auras" then
        db.showAuras = not db.showAuras
        print(PREFIX .. L.CHAT_AURAS .. " " .. OnOff(db.showAuras))
    else
        OpenSettings()
        return
    end
    UpdateAll()
    if panel and panel:IsShown() then panel:Refresh() end
end
