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

local abs = math.abs

local db
local hooked = {}
local originalNameColor = setmetatable({}, { __mode = "k" })
local barToFrame = setmetatable({}, { __mode = "k" })
local unitFrames = setmetatable({}, { __mode = "v" })

local MEMBER_FRAME_KEYS = { "MemberFrame1", "MemberFrame2", "MemberFrame3", "MemberFrame4" }
local PARTY_MEMBER_FRAME_NAMES = { "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3", "PartyMemberFrame4" }
local memberFrames = {}

local function GetMemberFrames()
    local count = 0
    if PartyFrame then
        if PartyFrame.PartyMemberFramePool and PartyFrame.PartyMemberFramePool.EnumerateActive then
            for frame in PartyFrame.PartyMemberFramePool:EnumerateActive() do
                count = count + 1
                memberFrames[count] = frame
            end
        end
        if count == 0 then
            for i = 1, 4 do
                local f = PartyFrame[MEMBER_FRAME_KEYS[i]]
                if f then
                    count = count + 1
                    memberFrames[count] = f
                end
            end
        end
    end
    if count == 0 then
        for i = 1, 4 do
            local f = _G[PARTY_MEMBER_FRAME_NAMES[i]]
            if f then
                count = count + 1
                memberFrames[count] = f
            end
        end
    end
    for i = count + 1, #memberFrames do
        memberFrames[i] = nil
    end
    return memberFrames
end

local function GetHealthBar(frame)
    local bar = frame.healthbar
        or frame.HealthBar
        or (frame.HealthBarContainer and frame.HealthBarContainer.HealthBar)
    if bar then return bar end
    local n = frame.GetName and frame:GetName()
    return n and _G[n .. "HealthBar"] or nil
end

local function GetNameText(frame)
    local name = frame.name or frame.Name
    if name then return name end
    local n = frame.GetName and frame:GetName()
    return n and _G[n .. "Name"] or nil
end

local function GetUnit(frame)
    return frame.unit or (frame.GetAttribute and frame:GetAttribute("unit"))
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

local function ColorsMatch(r1, g1, b1, r2, g2, b2)
    if not r1 or not r2 or IsSecret(r1) or IsSecret(g1) or IsSecret(b1) then return false end
    return abs(r1 - r2) < 0.002 and abs(g1 - g2) < 0.002 and abs(b1 - b2) < 0.002
end

local function GetClassColor(unit)
    if not UnitIsPlayer(unit) then return end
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

local function SetBarColor(bar, st, r, g, b)
    local tex = bar:GetStatusBarTexture()
    if tex and tex.SetDesaturated then
        if tex.IsDesaturated then
            if not tex:IsDesaturated() then
                tex:SetDesaturated(true)
            end
        elseif not st.desaturated or st.desatTex ~= tex then
            tex:SetDesaturated(true)
        end
        st.desaturated = true
        st.desatTex = tex
    end
    local cr, cg, cb
    if bar.GetStatusBarColor then
        cr, cg, cb = bar:GetStatusBarColor()
    end
    if not ColorsMatch(cr, cg, cb, r, g, b) then
        bar:SetStatusBarColor(r, g, b)
    end
    st.r, st.g, st.b = r, g, b
    st.colored = true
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
    st.desaturated = nil
    st.desatTex = nil
    st.r, st.g, st.b = nil, nil, nil
    st.offline = nil
    st.unit = nil
end

local function ApplyToFrame(frame)
    if not frame or not db then return end
    local bar = GetHealthBar(frame)
    local unit = GetUnit(frame)
    if unit and hooked[frame] then
        unitFrames[unit] = frame
    end
    local exists = db.enabled and unit and UnitExists(unit)
    local r, g, b
    if exists then
        r, g, b = GetClassColor(unit)
    end
    local active = r ~= nil

    if bar then
        if hooked[frame] then
            barToFrame[bar] = frame
        end
        local st = GetState(bar)
        local offline = (exists and UnitIsConnected and not UnitIsConnected(unit)) and true or false
        if offline then
            SetBarColor(bar, st, 0.5, 0.5, 0.5)
            st.unit = unit
            st.offline = true
        elseif active then
            if db.flat then
                if not st.flat then
                    RememberOriginalTexture(bar, st)
                    bar:SetStatusBarTexture(FLAT_TEXTURE)
                    st.flat = true
                    st.desaturated = nil
                    st.desatTex = nil
                end
            elseif st.flat then
                RestoreBar(bar, st)
            end
            SetBarColor(bar, st, r, g, b)
            st.unit = unit
            st.offline = false
        elseif st.colored or st.flat then
            RestoreBar(bar, st)
        end
    end

    local name = GetNameText(frame)
    if name then
        if db.colorName and active then
            local nr, ng, nb
            if name.GetTextColor then
                nr, ng, nb = name:GetTextColor()
            end
            local o = originalNameColor[name]
            if not o then
                o = { nr, ng, nb }
                originalNameColor[name] = o
            end
            if not o.colored or not ColorsMatch(nr, ng, nb, r, g, b) then
                name:SetTextColor(r, g, b)
            end
            o.colored = true
        else
            local o = originalNameColor[name]
            if o and o.colored then
                name:SetTextColor(o[1], o[2], o[3])
                o.colored = false
            end
        end
    end
end

local function OnHealthBarUpdate(bar)
    if not bar or not db then return end
    local frame = barToFrame[bar]
    if not frame then return end
    local st = barState[bar]
    if not db.enabled then
        if st and (st.colored or st.flat) then
            ApplyToFrame(frame)
        end
        return
    end
    local unit = GetUnit(frame)
    if not st or not st.colored or st.unit ~= unit or not st.r then
        ApplyToFrame(frame)
        return
    end
    local offline = (unit and UnitIsConnected and not UnitIsConnected(unit)) and true or false
    if offline ~= st.offline then
        ApplyToFrame(frame)
        return
    end
    SetBarColor(bar, st, st.r, st.g, st.b)
end

local MAX_DEBUFFS = 4
local MAX_BUFFS = 8
local AURA_SIZE = 15
local AURA_SPACING = 2
local AURA_GROUP_GAP = 6
local auraRows = setmetatable({}, { __mode = "k" })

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
    b._br, b._bg, b._bb = 0, 0, 0
    b._shown = true
    return b
end

local function SetupAuraButton(b, unit, aura, isBuff)
    local id = aura.auraInstanceID
    if IsSecret(id) then id = nil end
    b.unit = unit
    b.isBuff = isBuff
    b.auraInstanceID = id

    local icon = aura.icon
    if IsSecret(icon) then
        b.Icon:SetTexture(icon)
        b._icon = nil
    elseif b._icon ~= icon then
        b.Icon:SetTexture(icon)
        b._icon = icon
    end

    local apps = aura.applications
    if not IsSecret(apps) then
        local countText = (apps and apps > 1) and (apps >= 100 and "*" or apps) or ""
        if b._count ~= countText then
            b.Count:SetText(countText)
            b._count = countText
        end
    elseif id and C_UnitAuras.GetAuraApplicationDisplayCount then
        b.Count:SetText(C_UnitAuras.GetAuraApplicationDisplayCount(unit, id, 2, 99))
        b._count = nil
    elseif b._count ~= "" then
        b.Count:SetText("")
        b._count = ""
    end

    local expiration, duration = aura.expirationTime, aura.duration
    if not IsSecret(expiration) and not IsSecret(duration) then
        if expiration and duration and expiration > 0 and duration > 0 then
            if b._expiration ~= expiration or b._duration ~= duration then
                b.Cooldown:SetCooldown(expiration - duration, duration)
                b._expiration = expiration
                b._duration = duration
            end
        elseif b._expiration ~= 0 or b._duration ~= 0 then
            b.Cooldown:Clear()
            b._expiration = 0
            b._duration = 0
        end
    else
        local done = false
        if id and C_UnitAuras.GetAuraDuration and b.Cooldown.SetCooldownFromDurationObject then
            local ok, durationObject = pcall(C_UnitAuras.GetAuraDuration, unit, id)
            if ok and durationObject then
                done = pcall(b.Cooldown.SetCooldownFromDurationObject, b.Cooldown, durationObject)
            end
        end
        if done then
            b._expiration = false
            b._duration = false
        elseif b._expiration ~= 0 or b._duration ~= 0 then
            b.Cooldown:Clear()
            b._expiration = 0
            b._duration = 0
        end
    end

    local r, g, bl
    if isBuff then
        r, g, bl = 0, 0, 0
    else
        r, g, bl = GetDebuffColor(aura.dispelName)
    end
    if b._br ~= r or b._bg ~= g or b._bb ~= bl then
        b.Border:SetColorTexture(r, g, bl, 1)
        b._br, b._bg, b._bb = r, g, bl
    end

    if not b._shown then
        b:Show()
        b._shown = true
    end
end

local function GetAuraRow(frame)
    local row = auraRows[frame]
    if row then return row end
    row = CreateFrame("Frame", nil, frame)
    row:SetSize(1, AURA_SIZE)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 48, -43)
    row:SetFrameLevel(frame:GetFrameLevel() + 10)
    row.buttons = {}
    row._shown = true
    auraRows[frame] = row
    return row
end

local function AurasRestricted()
    return C_Secrets ~= nil and C_Secrets.ShouldAurasBeSecret ~= nil and C_Secrets.ShouldAurasBeSecret()
end

local function SetBlizzardAurasVisible(frame, visible)
    local blizzardAuras = frame.AuraFrameContainer
    if blizzardAuras and blizzardAuras.SetAlpha then
        local alpha = visible and 1 or 0
        if not blizzardAuras.GetAlpha or blizzardAuras:GetAlpha() ~= alpha then
            blizzardAuras:SetAlpha(alpha)
        end
    end
end

local function FillAuras(row, unit, filter, max, isBuff, count, x, getAura, isIndexSecret)
    local shown = 0
    for i = 1, max do
        if isIndexSecret and isIndexSecret(unit, i, filter) then return nil, count, x end
        local ok, aura = pcall(getAura, unit, i, filter)
        if not ok then return nil, count, x end
        if not aura then break end
        count = count + 1
        shown = shown + 1
        local b = row.buttons[count]
        if not b then
            b = CreateAuraButton(row)
            row.buttons[count] = b
        end
        if b._x ~= x then
            b:ClearAllPoints()
            b:SetPoint("LEFT", row, "LEFT", x, 0)
            b._x = x
        end
        x = x + AURA_SIZE + AURA_SPACING
        SetupAuraButton(b, unit, aura, isBuff)
    end
    return shown, count, x
end

local function UpdateAuras(frame)
    if not frame or not db then return end
    local row = auraRows[frame]
    local getAura = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local unit = GetUnit(frame)
    local active = db.showAuras and getAura and not AurasRestricted() and unit and UnitExists(unit)
    if not active then
        if row and row._shown then
            row:Hide()
            row._shown = false
        end
        SetBlizzardAurasVisible(frame, true)
        return
    end
    row = row or GetAuraRow(frame)

    local isIndexSecret = C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
    local debuffs, count, x = FillAuras(row, unit, "HARMFUL", MAX_DEBUFFS, false, 0, 0, getAura, isIndexSecret)
    local buffs
    if debuffs then
        if debuffs > 0 then x = x + AURA_GROUP_GAP - AURA_SPACING end
        buffs, count, x = FillAuras(row, unit, "HELPFUL", MAX_BUFFS, true, count, x, getAura, isIndexSecret)
    end

    if not debuffs or not buffs then
        if row._shown then
            row:Hide()
            row._shown = false
        end
        SetBlizzardAurasVisible(frame, true)
        return
    end

    local buttons = row.buttons
    for i = count + 1, #buttons do
        local b = buttons[i]
        if b._shown then
            b:Hide()
            b._shown = false
        end
    end
    if not row._shown then
        row:Show()
        row._shown = true
    end
    SetBlizzardAurasVisible(frame, false)
end

local ART_RESET_METHODS = { "ToPlayerArt", "ToVehicleArt" }
local APPLY_METHODS = { "UpdateArt", "Setup" }

local function HookFrame(frame)
    if hooked[frame] then return end
    hooked[frame] = true

    local bar = GetHealthBar(frame)
    if bar then barToFrame[bar] = frame end
    local unit = GetUnit(frame)
    if unit then unitFrames[unit] = frame end

    local function onArtReset()
        local b = GetHealthBar(frame)
        if b and barState[b] then
            local st = barState[b]
            st.flat = nil
            st.desaturated = nil
            st.desatTex = nil
        end
        ApplyToFrame(frame)
    end
    local function onApply()
        ApplyToFrame(frame)
    end
    local function onFullUpdate()
        ApplyToFrame(frame)
        UpdateAuras(frame)
    end

    for _, method in ipairs(ART_RESET_METHODS) do
        if type(frame[method]) == "function" then
            hooksecurefunc(frame, method, onArtReset)
        end
    end
    for _, method in ipairs(APPLY_METHODS) do
        if type(frame[method]) == "function" then
            hooksecurefunc(frame, method, onApply)
        end
    end
    if type(frame.UpdateMember) == "function" then
        hooksecurefunc(frame, "UpdateMember", onFullUpdate)
    end

    frame:HookScript("OnShow", onFullUpdate)
end

local SyncAuraEventRegistration

local function UpdateAll()
    SyncAuraEventRegistration()
    for _, frame in ipairs(GetMemberFrames()) do
        HookFrame(frame)
        ApplyToFrame(frame)
        UpdateAuras(frame)
    end
end

local updatePending = false
local function RunQueuedUpdate()
    updatePending = false
    UpdateAll()
end

local function QueueUpdateAll()
    if updatePending then return end
    updatePending = true
    C_Timer.After(0, RunQueuedUpdate)
end

local PARTY_UNITS = {
    party1 = true,
    party2 = true,
    party3 = true,
    party4 = true,
}

local function OnPartyUnitEvent(self, event, arg1)
    if not db or not PARTY_UNITS[arg1] then return end
    if event == "UNIT_AURA" then
        if not db.showAuras then return end
        local frame = unitFrames[arg1]
        if frame and GetUnit(frame) == arg1 then
            UpdateAuras(frame)
            return
        end
        for hookedFrame in pairs(hooked) do
            local u = GetUnit(hookedFrame)
            if u then unitFrames[u] = hookedFrame end
            if u == arg1 then UpdateAuras(hookedFrame) end
        end
        return
    end
    QueueUpdateAll()
end

local partyUnitFrames = {}
local auraEventRegistered = false

local function CreatePartyUnitFrame(u1, u2)
    local uf = CreateFrame("Frame")
    uf.u1, uf.u2 = u1, u2
    uf:SetScript("OnEvent", OnPartyUnitEvent)
    if uf.RegisterUnitEvent then
        uf:RegisterUnitEvent("UNIT_NAME_UPDATE", u1, u2)
        uf:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", u1, u2)
        uf:RegisterUnitEvent("UNIT_EXITED_VEHICLE", u1, u2)
        uf:RegisterUnitEvent("UNIT_CONNECTION", u1, u2)
    else
        uf:RegisterEvent("UNIT_NAME_UPDATE")
        uf:RegisterEvent("UNIT_ENTERED_VEHICLE")
        uf:RegisterEvent("UNIT_EXITED_VEHICLE")
        uf:RegisterEvent("UNIT_CONNECTION")
    end
    partyUnitFrames[#partyUnitFrames + 1] = uf
    return uf
end

local uf1 = CreatePartyUnitFrame("party1", "party2")
if uf1.RegisterUnitEvent then
    CreatePartyUnitFrame("party3", "party4")
end

SyncAuraEventRegistration = function()
    local want = (db and db.showAuras) and true or false
    if want == auraEventRegistered then return end
    auraEventRegistered = want
    for i = 1, #partyUnitFrames do
        local uf = partyUnitFrames[i]
        if want then
            if uf.RegisterUnitEvent then
                uf:RegisterUnitEvent("UNIT_AURA", uf.u1, uf.u2)
            else
                uf:RegisterEvent("UNIT_AURA")
            end
        else
            uf:UnregisterEvent("UNIT_AURA")
        end
    end
end

local CreateOptionsPanel

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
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
        SyncAuraEventRegistration()

        if PartyFrame and type(PartyFrame.UpdatePartyFrames) == "function" then
            hooksecurefunc(PartyFrame, "UpdatePartyFrames", UpdateAll)
        end
        if type(UnitFrameHealthBar_Update) == "function" then
            hooksecurefunc("UnitFrameHealthBar_Update", OnHealthBarUpdate)
        end
        CreateOptionsPanel()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if not db then return end
    QueueUpdateAll()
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

local function BuildOptionsPanel()
    if panel.built then return end
    panel.built = true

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
end

CreateOptionsPanel = function()
    panel = CreateFrame("Frame")
    panel:Hide()
    panel.name = PANEL_NAME
    panel:SetScript("OnShow", function(self)
        BuildOptionsPanel()
        self:Refresh()
    end)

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
    if panel and panel:IsShown() and panel.Refresh then panel:Refresh() end
end
