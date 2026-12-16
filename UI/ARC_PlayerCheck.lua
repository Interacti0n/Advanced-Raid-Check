local ARC = assert(_G.ARC, "Core/ARC_Core.lua must load before UI/ARC_PlayerCheck.lua")
local I = assert(ARC.Internal, "ARC internal API is unavailable")
local function L(key, ...)
    if ARC.Text then return ARC:Text(key, ...) end
    if select("#", ...) > 0 then
        local ok, value = pcall(string.format, key, ...)
        if ok then return value end
    end
    return key
end
local function D(text)
    return ARC.LocalizeDiagnostic and ARC:LocalizeDiagnostic(text) or L(text)
end
local function LocalizedList(values)
    local localized = {}
    for index, value in ipairs(values or {}) do localized[index] = D(value) end
    return table.concat(localized, ", ")
end

-- This window owns a snapshot, never an ARC.roster entry. A recycled unit
-- token (for example 'target') must not silently change the displayed player.
local WIDTH, HEIGHT, CONTENT_WIDTH = 640, 620, 590
local UI = I.UI
local COLORS = {
    normal = { 0.9, 0.9, 0.9 }, good = { 0.3, 1, 0.45 },
    warn = { 1, 0.78, 0.2 }, bad = { 1, 0.35, 0.3 },
}
local ROLE_NAMES = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS", NONE = "Unknown" }

local function ResolveUnit(entry)
    if not entry then return nil end
    local units = { entry.unit, "target", "mouseover", "focus" }
    if InspectFrame and InspectFrame.unit then units[#units + 1] = InspectFrame.unit end
    for _, unit in ipairs(units) do
        if unit and UnitExists(unit) and UnitGUID(unit) == entry.guid then return unit end
    end
end

local function ElvSkin(frame)
    if not frame or frame.arcSkinned or not ElvUI or not ElvUI[1] then return end
    local E = ElvUI[1]
    if not E.media or not frame.SetTemplate then return end
    if not pcall(frame.SetTemplate, frame, "Transparent") then return end
    frame.arcSkinned = true
    local S
    if E.GetModule then
        local ok, skins = pcall(E.GetModule, E, "Skins")
        if ok then S = skins end
    end
    for _, button in ipairs(frame.buttons or {}) do
        if S and S.HandleButton then pcall(S.HandleButton, S, button) end
    end
    if frame.closeButton and S and S.HandleCloseButton then
        pcall(S.HandleCloseButton, S, frame.closeButton)
    end
    if frame.scroll and S and S.HandleScrollBar then
        local bar = _G[frame.scroll:GetName() .. "ScrollBar"]
        if bar then pcall(S.HandleScrollBar, S, bar) end
    end
    UI.SkinFonts(frame,E)
end

local function ElvSkinButton(button)
    if not button or button.arcElvSkinned or not ElvUI or not ElvUI[1] then return end
    local E = ElvUI[1]
    if not E.GetModule then return end
    local ok, S = pcall(E.GetModule, E, "Skins")
    if ok and S and S.HandleButton and pcall(S.HandleButton, S, button) then
        button.arcElvSkinned = true
    end
end

local function HideItemTooltip(icon)
    if icon and GameTooltip:IsOwned(icon) then GameTooltip:Hide() end
end

local function SetItemIcon(row, item)
    local link = item and not item.empty and item.link or nil
    local icon = row.itemIcon
    if icon and icon.itemLink ~= link then HideItemTooltip(icon) end
    if not link then
        if icon then icon.itemLink = nil; icon:Hide() end
        return false
    end
    if not icon then
        icon = CreateFrame("Frame", nil, row)
        icon:SetSize(28, 28)
        icon:SetPoint("TOPLEFT", 132, -4)
        icon:EnableMouse(true)
        icon:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        icon:SetBackdropColor(0, 0, 0, 1)
        icon:SetBackdropBorderColor(0.65, 0.2, 0.16, 1)
        icon.texture = icon:CreateTexture(nil, "ARTWORK")
        icon.texture:SetPoint("TOPLEFT", 1, -1)
        icon.texture:SetPoint("BOTTOMRIGHT", -1, 1)
        icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetScript("OnEnter", function(self)
            if not self.itemLink then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            -- The full captured link retains gems, enchant and upgrade data.
            -- Never read the current target/slot: this report is a snapshot.
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
            if not ok then
                GameTooltip:ClearLines()
                GameTooltip:AddLine(L("Item tooltip unavailable - refresh the check when item data is loaded."), 1, 0.78, 0.2, true)
            end
            GameTooltip:Show()
        end)
        icon:SetScript("OnLeave", HideItemTooltip)
        icon:SetScript("OnHide", HideItemTooltip)
        row:SetScript("OnHide", function(self) HideItemTooltip(self.itemIcon) end)
        row.itemIcon = icon
    end
    icon.itemLink = link
    icon.texture:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    icon:Show()
    return true
end

local function AddLine(frame, label, text, tone, item)
    local index = frame.lineCount + 1
    frame.lineCount = index
    local row = frame.lines[index]
    if not row then
        row = CreateFrame("Frame", nil, frame.content)
        row:SetWidth(CONTENT_WIDTH)
        row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.label:SetPoint("TOPLEFT", 9, -6)
        row.label:SetWidth(118)
        row.label:SetWordWrap(true)
        row.label:SetJustifyH("LEFT")
        row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.value:SetPoint("TOPLEFT", 132, -4)
        row.value:SetWidth(CONTENT_WIDTH - 140)
        row.value:SetJustifyH("LEFT")
        row.value:SetWordWrap(true)
        row.bg = UI.Band(row,1,1,1,1)
        row.bg:SetAllPoints()
        row.edge = row:CreateTexture(nil,"ARTWORK")
        row.edge:SetPoint("TOPLEFT",0,-1)
        row.edge:SetPoint("BOTTOMLEFT",0,1)
        row.edge:SetWidth(2)
        row.edge:SetTexture(1,1,1,1)
        UI.Font(frame,row.label,11)
        UI.Font(frame,row.value,12)
        frame.lines[index] = row
    end
    row.bg:SetVertexColor(1,1,1,index%2==0 and 0.045 or 0.015)
    row.edge:Hide()
    UI.Color(row.label,"muted")
    row.label:SetText(L(label))
    local hasIcon = SetItemIcon(row, item)
    row.value:ClearAllPoints()
    row.value:SetPoint("TOPLEFT", hasIcon and 168 or 132, -6)
    row.value:SetWidth(CONTENT_WIDTH - (hasIcon and 176 or 140))
    row.value:SetText(D(text or "Unknown"))
    if tone == "bad" or tone == "warn" then
        row.edge:SetVertexColor(unpack(COLORS[tone]))
        row.edge:Show()
    end
    UI.Color(row.value, tone)
    local height = math.max(row.label:GetStringHeight(), row.value:GetStringHeight(), hasIcon and 28 or 16) + 12
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -frame.lineOffset)
    row:SetHeight(height)
    row:Show()
    frame.lineOffset = frame.lineOffset + height
end

local function AddSection(frame, title, summary, tone)
    if frame.lineCount > 0 then frame.lineOffset = frame.lineOffset + 8 end
    AddLine(frame, title, summary or "", tone)
    local row = frame.lines[frame.lineCount]
    row.bg:SetVertexColor(0.18,0.27,0.32,0.65)
    row.edge:SetVertexColor(unpack(COLORS[tone or "normal"]))
    row.edge:Show()
    UI.Color(row.label,"good")
end

local function RenderDetail(frame)
    local entry = frame.entry
    if not entry then return end
    frame.lineCount, frame.lineOffset = 0, 0
    frame.status:SetText(D(frame.message or "Waiting for inspect data..."))
    local gear = entry.gear
    local complete = gear and gear.scanned
    local name = (entry.fullName or L("Loading name...")) .. (entry.online == false and L(" (off)") or entry.dead and L(" (dead)") or "")
    frame.playerName:SetText(name)
    frame.playerName:SetTextColor(I.ClassColor(entry.class))
    local role = entry.specRole or entry.role
    UI.RoleIcon(frame.role,role)
    frame.spec:SetTexture(entry.specIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
    frame.profile:SetText(table.concat({entry.className or L("Unknown"), tostring(entry.level or "?"),
        entry.specName or L("Unavailable"), L(ROLE_NAMES[role] or "Unknown")}, "  ·  "))
    local threshold = gear and gear.minItemLevel or (ARC_DB and ARC_DB.minItemLevel) or 450
    local level = complete and gear.averageItemLevel
    frame.level:SetText(L("Equipped iLvl") .. "  " .. (level and ("~" .. level) or "?"))
    frame.minimum:SetText(L("Minimum per item: %d",threshold))
    UI.Color(frame.status, frame.busy and "warn" or (frame.capturedAt and "muted" or "bad"))
    if entry.guild then AddLine(frame, "Guild", entry.guild) end
    if entry.professionsKnown and type(entry.professions) == "table" then
        local names = {}
        local catalog = ARC.GEAR_RULES and ARC.GEAR_RULES.professions or {}
        for id in pairs(entry.professions) do names[#names + 1] = catalog[id] or tostring(id) end
        table.sort(names)
        AddLine(frame, "Professions", #names > 0 and table.concat(names, ", ") or L("None reported"))
    end
    local problemSlots = 0
    if gear then
        for _, item in ipairs(gear.slots or {}) do
            if not item.pending and (not item.empty or complete) and #item.issues > 0 then
                problemSlots = problemSlots + 1
            end
        end
    end
    local summary, tone
    if not complete then
        summary, tone = "Incomplete equipment data - no final verdict", "warn"
    elseif gear.issueCount > 0 then
        summary, tone = L("%d gear issue(s)", gear.issueCount), "bad"
        if problemSlots > 0 then summary = summary .. " " .. L("in %d slot(s)", problemSlots) end
        if not gear.auditComplete then summary = summary .. L("; some checks unverified") end
    elseif not gear.auditComplete then
        summary, tone = "No confirmed issues; some checks are unverified", "warn"
    else
        summary, tone = "No gear issues found under ARC PvE rules", "good"
    end
    frame.gearIcon:SetTexture("Interface\\RaidFrame\\ReadyCheck-" ..
        (tone=="good" and "Ready" or tone=="bad" and "NotReady" or "Waiting"))
    UI.Color(frame.gearStatus,tone)
    frame.gearStatus:SetText(tone=="bad" and L("Gear issues: %d",gear.issueCount)
        or L(tone=="good" and "Gear OK" or "Gear unverified"))
    AddSection(frame, L("GEAR CHECK"), L(summary), tone)

    if problemSlots > 0 then
        for _, item in ipairs(gear.slots) do
            if not item.pending and (not item.empty or complete) and #item.issues > 0 then
                local text = item.empty and "Empty required slot" or
                    ((item.name or "Item") .. " (iLvl " .. tostring(item.ilvl or "?") .. ")")
                if not item.empty then text = text .. "\n- " .. table.concat(item.issues, "\n- ") end
                AddLine(frame, item.label, text, "bad", item)
            end
        end
    end

    if gear and gear.professionIssues and #gear.professionIssues > 0 then
        AddSection(frame, L("PROFESSION BONUSES"), L("Confirmed professions with missing visible gear bonuses"), "bad")
        for _, message in ipairs(gear.professionIssues) do AddLine(frame, "Profession", message, "bad") end
    end

    if not complete or (gear.unverified and #gear.unverified > 0) then
        AddSection(frame, L("UNVERIFIED"), L("Not counted as a passed check"), "warn")
        if not complete then
            local pending = gear and #gear.pendingSlots > 0 and LocalizedList(gear.pendingSlots) or L("Equipment")
            AddLine(frame, "Item data", L("%s: waiting for complete inspect data. Empty-looking slots are not confirmed.", pending), "warn")
        end
        if gear then
            for _, message in ipairs(gear.unverified or {}) do AddLine(frame, "Check", message, "warn") end
        end
    end

    if ARC.GetTalentStatus then
        local status, talentTone, details = ARC:GetTalentStatus(entry)
        if status ~= "OK" and status ~= "-" then
            AddSection(frame, L("TALENTS"), L(talentTone == "bad" and "Empty available talent slots" or "Unverified talent data"), talentTone)
            for _, detail in ipairs(details) do AddLine(frame, "Talent", detail, talentTone) end
        end
    end
    if ARC.GetSelfBuffStatus then
        local status, buffTone, details = ARC:GetSelfBuffStatus(entry)
        if status ~= "OK" and status ~= "-" then
            AddSection(frame, L("SELF / TANK / PET"), L("Snapshot of class readiness"), buffTone)
            for _, detail in ipairs(details) do AddLine(frame, "Self buff", detail, buffTone) end
        end
    end

    for index = frame.lineCount + 1, #frame.lines do
        SetItemIcon(frame.lines[index], nil)
        frame.lines[index]:Hide()
    end
    frame.content:SetHeight(math.max(frame.lineOffset, 1))
    local height = math.min(HEIGHT,math.max(258,frame.lineOffset + 173))
    if frame.busy then height = HEIGHT end
    frame:SetHeight(height)
    UI.Fit(frame,WIDTH,height)
    local limit = math.max(0,frame.lineOffset-(height-167))
    if frame.scroll:GetVerticalScroll()>limit then frame.scroll:SetVerticalScroll(limit) end
end
local function BuildDetailFrame()
    local f = CreateFrame("Frame", "ARCPlayerCheckFrame", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    if InspectFrame and InspectFrame:IsShown() then
        f:SetPoint("TOPLEFT", InspectFrame, "TOPRIGHT", 12, 0)
    else
        f:SetPoint("CENTER")
    end
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local title = UI.Title(f)
    title:SetWidth(294)
    title:SetText(L("ARC - PvE gear check"))
    f.gearStatus = UI.Label(f,f,12,"RIGHT")
    f.gearStatus:SetPoint("TOPRIGHT",-66,-13)
    f.gearStatus:SetWidth(254)
    f.gearIcon = f:CreateTexture(nil,"OVERLAY")
    f.gearIcon:SetPoint("TOPRIGHT",-42,-10)
    f.gearIcon:SetSize(20,20)

    UI.Strip(f,46,58)
    f.spec = f:CreateTexture(nil,"OVERLAY")
    f.spec:SetPoint("TOPLEFT",22,-55)
    f.spec:SetSize(40,40)
    f.spec:SetTexCoord(0.08,0.92,0.08,0.92)
    f.playerName = UI.Label(f,f,14)
    f.playerName:SetPoint("TOPLEFT",73,-56)
    f.playerName:SetWidth(338)
    f.role = f:CreateTexture(nil,"OVERLAY")
    f.role:SetPoint("TOPLEFT",72,-77)
    f.role:SetSize(18,18)
    f.profile = UI.Label(f,f,11)
    f.profile:SetPoint("TOPLEFT",94,-80)
    f.profile:SetWidth(320)
    f.level = UI.Label(f,f,13,"RIGHT")
    f.level:SetPoint("TOPRIGHT",-22,-56)
    f.level:SetWidth(194)
    UI.Color(f.level,"good")
    f.minimum = UI.Label(f,f,11,"RIGHT")
    f.minimum:SetPoint("TOPRIGHT",-22,-80)
    f.minimum:SetWidth(194)
    UI.Color(f.minimum,"muted")

    f.status = UI.Label(f,f,11)
    f.status:SetPoint("BOTTOMLEFT",16,6)
    f.status:SetSize(478,44)
    f.status:SetWordWrap(true)
    f.scroll = CreateFrame("ScrollFrame", "ARCPlayerCheckScrollFrame", f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 14, -111)
    f.scroll:SetPoint("BOTTOMRIGHT", -34, 56)
    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetSize(CONTENT_WIDTH, 1)
    f.scroll:SetScrollChild(f.content)
    f.lines = {}
    f.closeButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.closeButton:SetPoint("TOPRIGHT", -3, -3)
    f.closeButton:SetScript("OnClick", function() f:Hide() end)
    f.refresh = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.refresh:SetSize(120, 22)
    f.refresh:SetPoint("BOTTOMRIGHT",-16,15)
    f.refresh:SetText(L("Refresh"))
    f.refresh:SetScript("OnClick", function()
        local unit = ResolveUnit(f.entry)
        if unit then
            ARC:ShowPlayerCheck(unit, f.entry.guid)
        else
            f.message = L("Select the same player again before refreshing. The displayed snapshot is unchanged.")
            RenderDetail(f)
        end
    end)
    if ARC.RegisterLocaleRefresh then ARC:RegisterLocaleRefresh(f, function()
        title:SetText(L("ARC - PvE gear check"))
        f.refresh:SetText(L("Refresh"))
        if f:IsShown() then RenderDetail(f) end
    end) end
    f.buttons = { f.refresh }
    UI.Font(f,f.refresh:GetFontString(),11)
    f:SetScript("OnHide", function(self)
        for _, row in ipairs(self.lines) do HideItemTooltip(row.itemIcon) end
        self.session, self.busy = nil, false
        ARC:CancelPlayerInspect()
    end)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "ARCPlayerCheckFrame" end
    ElvSkin(f)
    return f
end

function ARC:ShowPlayerCheck(unit, expectedGUID)
    if not unit or not UnitExists(unit) or (UnitIsPlayer and not UnitIsPlayer(unit)) then
        print("|cff33ff99ARC:|r " .. L("Select an inspectable player first."))
        return
    end
    local guid = UnitGUID(unit)
    if not guid or (expectedGUID and guid ~= expectedGUID) then
        print("|cff33ff99ARC:|r " .. L("The inspected player changed. Reopen their inspect window."))
        return
    end
    local isSelf = UnitIsUnit(unit, "player")
    local fullName, name = I.GetUnitIdentity(unit)
    local className, class = UnitClass(unit)
    local entry = { guid = guid, unit = unit, name = name, fullName = fullName, className = className, class = class,
        level = UnitLevel(unit), online = I.IsOnline(unit),
        dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit), guild = GetGuildInfo and GetGuildInfo(unit) }
    if entry.online and (not UnitIsVisible or UnitIsVisible(unit)) then entry.buffs = I.ScanUnitBuffs(unit) end
    if isSelf and self.RefreshRoster then self:RefreshRoster() end
    local peer = self.roster[fullName]
    if peer and ((isSelf and peer.unit and UnitGUID(peer.unit) == guid) or
        (peer.lastComm and GetTime() - peer.lastComm < 120 and peer.unit and UnitGUID(peer.unit) == guid)) then
        entry.hasARC, entry.arcVersion, entry.durPct, entry.durWorst = true, peer.arcVersion, peer.durPct, peer.durWorst
        entry.specID, entry.specName, entry.specIcon = peer.specID, peer.specName, peer.specIcon
        entry.role, entry.specRole = peer.role, peer.specRole
        entry.weaponBuffs, entry.weaponBuffAt = peer.weaponBuffs, peer.weaponBuffAt
        entry.preparation, entry.sacrifice = peer.preparation, peer.sacrifice
        entry.professions, entry.professionsKnown, entry.professionSource, entry.professionAt =
            peer.professions, peer.professionsKnown, peer.professionSource, peer.professionAt
    end
    local f = self.playerCheckFrame
    if not f then f = BuildDetailFrame(); self.playerCheckFrame = f end
    ElvSkin(f)
    f.session = {}
    local session = f.session
    f.entry, f.busy, f.capturedAt = entry, true, nil
    f.message = L("Waiting for inspect and item data...")
    f.refresh:Disable()
    f:Show()
    f.scroll:SetVerticalScroll(0)
    if isSelf then
        -- Blizzard inspect is for other players only. Local APIs expose a more
        -- complete local data without touching the shared inspect cache.
        if self.ScanTalents then self:ScanTalents("player", entry, false) end
        if self.ReadSelfWeaponBuffs then entry.weaponBuffs, entry.weaponBuffAt = self:ReadSelfWeaponBuffs(), GetTime() end
        if self.ReadSelfPreparation then entry.preparation = self:ReadSelfPreparation(entry) end
        self:AnalyzeUnitGear("player", entry)
        if self.ScanSelfBuffs then entry.selfBuffs = self:ScanSelfBuffs("player", entry) end
        f.busy, f.capturedAt = false, GetTime()
        f.refresh:Enable()
        f.message = entry.gear and entry.gear.validationPending and
            L("Local snapshot captured; some item data is still loading. Use Refresh to update.") or
            L("Local snapshot captured. Use Refresh after equipment changes.")
        RenderDetail(f)
        return
    end
    if self.ScanSelfBuffs then entry.selfBuffs = self:ScanSelfBuffs(unit, entry) end
    local ok, reason = self:RequestPlayerInspect(unit, entry, function(request, status, message)
        if f.session ~= session then return end
        f.busy = false
        f.refresh:Enable()
        f.message = message
        if status == "complete" then f.capturedAt = GetTime() end
        RenderDetail(f)
    end)
    if not ok then f.busy = false; f.refresh:Enable(); f.message = reason end
    RenderDetail(f)
end

function ARC:UpdatePlayerCheck(statusOnly)
    local f = self.playerCheckFrame
    if not f or not f:IsShown() or not f.entry then return end
    if not f.entry.fullName then
        local unit = ResolveUnit(f.entry)
        if unit then
            f.entry.fullName, f.entry.name = I.GetUnitIdentity(unit)
            if f.entry.fullName then statusOnly = false end
        end
    end
    if f.capturedAt then
        local unit = ResolveUnit(f.entry)
        local available = unit ~= nil
        if available and CanInspect and not UnitIsUnit(unit, "player") then
            local ok, result = pcall(CanInspect, unit)
            available = ok and result
        end
        local age = math.floor(GetTime() - f.capturedAt)
        f.message = L("%s (%ds old). Refresh to update.", L(available and "Snapshot" or "Player unavailable - saved snapshot"), age)
        if f.entry.gear and f.entry.gear.minItemLevel ~= ARC_DB.minItemLevel then
            f.message = L("Minimum iLvl changed - Refresh to apply it. %s", f.message)
        end
    elseif f.busy then
        local request = self.inspectRequest
        f.message = L(request and request.ready and "Inspect received; waiting for complete item data..." or "Waiting for inspect response...")
    end
    if statusOnly then f.status:SetText(D(f.message or "Waiting for inspect data..."))
    else RenderDetail(f) end
end

local function IsPlayerUnit(unit)
    return type(unit) == "string" and UnitExists(unit) and UnitIsPlayer and UnitIsPlayer(unit)
end

local function CanCheckMenuUnit(unit)
    if not IsPlayerUnit(unit) then return false end
    if UnitIsUnit(unit, "player") then return true end
    if UnitIsConnected and not UnitIsConnected(unit) then return false end
    if UnitIsVisible and not UnitIsVisible(unit) then return false end
    if CanInspect then
        local ok, canInspect = pcall(CanInspect, unit)
        if not ok or not canInspect then return false end
    end
    return true
end

local function MenuIdentity(name)
    return type(name) == "string" and name:gsub("%s+", ""):lower() or nil
end

-- Both the ARC row menu and Blizzard/ElvUI unit menus use this entry. Capture
-- values, not the mutable dropdown/roster table or whichever target is current.
function ARC:CreatePlayerCheckMenuItem(unit, expectedFullName)
    if not IsPlayerUnit(unit) then return nil end
    local fullName = I.GetUnitIdentity(unit)
    if expectedFullName and MenuIdentity(fullName) ~= MenuIdentity(expectedFullName) then return nil end
    local guid = UnitGUID(unit)
    if not guid then return nil end
    local selected = { unit = unit, guid = guid }
    return {
        text = L("ARC Check"), notCheckable = true,
        disabled = not CanCheckMenuUnit(unit), tooltipOnButton = true,
        tooltipTitle = L("ARC Check"),
        tooltipText = UnitIsUnit(unit, "player") and
            L("Local PvE gear and readiness check for your character.") or
            L("PvE gear check. Requires this player to be online and in inspect range."),
        func = function()
            if CloseDropDownMenus then CloseDropDownMenus() end
            local current = ResolveUnit(selected)
            if not current or not CanCheckMenuUnit(current) then
                print("|cff33ff99ARC:|r " .. L("That player changed or is outside inspect range. Reopen their menu nearby."))
                return
            end
            ARC:ShowPlayerCheck(current, guid)
        end,
    }
end

local PLAYER_POPUPS = {
    SELF = true, PLAYER = true, PARTY = true, RAID_PLAYER = true, RAID = true,
    TARGET = true, FOCUS = true, FRIEND = true, FRIEND_OFFLINE = true, CHAT_ROSTER = true,
}

local function ResolvePopupUnit(dropdown, unit, name)
    -- An explicit unit must never silently fall back to another named target.
    if unit ~= nil then return IsPlayerUnit(unit) and unit or nil end
    name = name or (dropdown and dropdown.name)
    if type(name) ~= "string" or name == "" then return nil end
    if not name:find("-", 1, true) then
        local realm = dropdown and dropdown.server
        if not realm or realm == "" then realm = GetRealmName and GetRealmName() end
        if not realm or realm == "" then return nil end
        name = name .. "-" .. realm
    end
    local wanted = MenuIdentity(name)
    local candidates = { "target", "focus", "mouseover" }
    for _, token in ipairs(I.GetGroupUnits()) do candidates[#candidates + 1] = token end
    local match, guid
    for _, token in ipairs(candidates) do
        if IsPlayerUnit(token) and MenuIdentity(I.GetUnitIdentity(token)) == wanted then
            local currentGUID = UnitGUID(token)
            if guid and currentGUID ~= guid then return nil end
            match, guid = token, currentGUID
        end
    end
    return match
end

function ARC:InitPlayerCheckMenu()
    if self.playerCheckMenuHooked or not hooksecurefunc or not UnitPopup_ShowMenu or not UIDropDownMenu_AddButton then return end
    -- Append only to the first level of player menus. Do not alter Blizzard's
    -- shared UnitPopupMenus/UnitPopupButtons or replace their secure functions.
    hooksecurefunc("UnitPopup_ShowMenu", function(dropdown, which, unit, name)
        if (UIDROPDOWNMENU_MENU_LEVEL or 1) ~= 1 or not PLAYER_POPUPS[which] then return end
        local resolved = ResolvePopupUnit(dropdown, unit, name)
        local item = resolved and ARC:CreatePlayerCheckMenuItem(resolved)
        if item then UIDropDownMenu_AddButton(item, 1) end
    end)
    self.playerCheckMenuHooked = true
end

function ARC:AttachInspectCheckButton()
    if not InspectFrame or InspectFrame.arcCheckButton then return end
    local frame = InspectFrame
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(74, 18)
    button:SetText(L("ARC Check"))
    frame.arcCheckButton = button
    local function LayoutHeader()
        -- Inside the title bar, leaving the rightmost 30px for Close and the
        -- leftmost 70px for Blizzard's portrait. ElvUI keeps these frame bounds.
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -5)
        local title = frame.TitleText or InspectFrameTitleText
        if title then
            title:ClearAllPoints()
            title:SetPoint("LEFT", frame, "TOPLEFT", 70, -14)
            title:SetPoint("RIGHT", button, "LEFT", -6, 0)
            title:SetJustifyH("LEFT")
            if title.SetWordWrap then title:SetWordWrap(false) end
        end
    end
    local function CapturePlayer()
        local unit = frame.unit
        frame.arcCheckGUID = unit and UnitGUID(unit) or nil
        LayoutHeader()
    end
    frame:HookScript("OnShow", CapturePlayer)
    if InspectFrame_Show and hooksecurefunc then
        hooksecurefunc("InspectFrame_Show", CapturePlayer)
    end
    if frame:IsShown() then CapturePlayer() end
    button:SetScript("OnClick", function()
        if not frame.arcCheckGUID then return end
        ARC:ShowPlayerCheck(frame.unit, frame.arcCheckGUID)
    end)
    ElvSkinButton(button)
    LayoutHeader()
end

function ARC:AttachCharacterCheckButton()
    if not CharacterFrame or CharacterFrame.arcCheckButton then return end
    local frame = CharacterFrame
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(74, 18)
    button:SetText(L("ARC Check"))
    frame.arcCheckButton = button
    local function LayoutHeader()
        -- Place the action immediately after the portrait and reserve the
        -- remaining title-bar width for the normal Character Info title.
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", 68, -5)
        local title = frame.TitleText or CharacterFrameTitleText
        if title then
            title:ClearAllPoints()
            title:SetPoint("LEFT", button, "RIGHT", 6, 0)
            title:SetPoint("RIGHT", frame, "TOPRIGHT", -34, -14)
            title:SetJustifyH("CENTER")
            if title.SetWordWrap then title:SetWordWrap(false) end
        end
    end
    frame:HookScript("OnShow", LayoutHeader)
    button:SetScript("OnClick", function() ARC:ShowPlayerCheck("player", UnitGUID("player")) end)
    ElvSkinButton(button)
    LayoutHeader()
end

function ARC:TrySkinPlayerCheckUI()
    ElvSkin(self.playerCheckFrame)
    ElvSkinButton(InspectFrame and InspectFrame.arcCheckButton)
    ElvSkinButton(CharacterFrame and CharacterFrame.arcCheckButton)
end
