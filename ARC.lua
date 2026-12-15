local ADDON_NAME = ...
local ARC = assert(_G.ARC, "Core/ARC_Core.lua must load before ARC.lua; fully restart WoW after updating ARC")
local I = assert(ARC.Internal, "ARC internal API is unavailable")
local ARC_InitDB = I.ARC_InitDB
local RefreshUnitPublicData = I.RefreshUnitPublicData
local HandleCommMessage = I.HandleCommMessage
local SetFrameShown = I.SetFrameShown
local function L(key, ...)
    if ARC.Text then return ARC:Text(key, ...) end
    if select("#", ...) > 0 then
        local ok, value = pcall(string.format, key, ...)
        if ok then return value end
    end
    return key
end

-- A MoP /reload can reuse the TOC cached at client startup. After an update
-- that adds a file, the old modules can reload without the new player check.
-- Keep the raid UI working, but make the unavailable feature explicit.
local playerCheckWarningShown = false
local function HasPlayerCheck(notify, repeatWarning)
    if type(ARC.AttachInspectCheckButton) == "function" and
        type(ARC.ShowPlayerCheck) == "function" and
        type(ARC.UpdatePlayerCheck) == "function" then
        return true
    end
    if notify and (repeatWarning or not playerCheckWarningShown) then
        playerCheckWarningShown = true
        print("|cffffcc00ARC:|r " .. L("Player check module is not loaded (UI/ARC_PlayerCheck.lua). Fully exit WoW and start it again; /reload is not enough after adding addon files. If this persists, reinstall the complete ARC update and check earlier Lua errors."))
    end
    return false
end

--=============================================================================
-- EVENT HANDLING
--=============================================================================

local eventFrame = CreateFrame("Frame", "ARCEventFrame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("READY_CHECK")
eventFrame:RegisterEvent("READY_CHECK_CONFIRM")
eventFrame:RegisterEvent("READY_CHECK_FINISHED")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("UNIT_AURA")
eventFrame:RegisterEvent("PLAYER_FLAGS_CHANGED")
eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
eventFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
eventFrame:RegisterEvent("PLAYER_TALENT_UPDATE")
eventFrame:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("UNIT_PET")
eventFrame:RegisterEvent("PET_BAR_UPDATE")
eventFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
eventFrame:RegisterEvent("BAG_UPDATE")
eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
eventFrame:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
eventFrame:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("PLAYER_ALIVE")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED") -- combat start = the pull
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:RegisterEvent("INSPECT_READY")

local elapsedAccum, fullRefreshAccum = 0, 0
local changedAuras, changedRows, pendingRender = {}, {}, false

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local addon = ...
        if addon == ADDON_NAME then
            ARC_InitDB()
            if ARC.InitializeLocalization then ARC:InitializeLocalization() end
            if ARC.InitSessionTracker then ARC:InitSessionTracker() end
            local register = RegisterAddonMessagePrefix or (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix)
            if register then
                register(ARC.COMM_PREFIX)
                if ARC.HandleTrashComm then pcall(register, ARC.TRASH_PREFIX) end
                if ARC.REPORT_PREFIX then pcall(register, ARC.REPORT_PREFIX) end
            end
            if ARC.InitReportLinks then ARC:InitReportLinks() end
            -- Build these directly so Lua errors reach the normal WoW error
            -- handler instead of silently removing the affected UI.
            ARC:CreateMinimapButton()
            ARC:CreateOptionsPanel()
            ARC:InitInspectHooks()
            if HasPlayerCheck(true) then
                ARC:AttachInspectCheckButton()
                if ARC.AttachCharacterCheckButton then ARC:AttachCharacterCheckButton() end
            end
            if ARC.InitPlayerCheckMenu then ARC:InitPlayerCheckMenu() end
        elseif addon == "Blizzard_InspectUI" then
            if HasPlayerCheck(true) then ARC:AttachInspectCheckButton() end
        elseif addon == "Blizzard_CharacterUI" then
            if HasPlayerCheck(true) and ARC.AttachCharacterCheckButton then ARC:AttachCharacterCheckButton() end
        elseif addon == "ElvUI" then
            -- Covers the case where ARC's frame already exists and ElvUI
            -- only finishes loading afterward.
            ARC:TrySkinElvUI()
            if ARC.TrySkinOptionsElvUI then ARC:TrySkinOptionsElvUI() end
            if ARC.TrySkinSessionUI then ARC:TrySkinSessionUI() end
            if ARC.TrySkinPlayerCheckUI then ARC:TrySkinPlayerCheckUI() end
        end

    elseif event == "PLAYER_ENTERING_WORLD" then
        ARC.selfDirty = true
        if ARC.InitReportLinks then ARC:InitReportLinks() end
        -- Second chance at ElvUI skinning: some ElvUI forks finish their
        -- own module setup slightly after ADDON_LOADED fires for them.
        ARC:TrySkinElvUI()
        if ARC.TrySkinOptionsElvUI then ARC:TrySkinOptionsElvUI() end
        if HasPlayerCheck(true) then
            ARC:AttachInspectCheckButton()
            if ARC.AttachCharacterCheckButton then ARC:AttachCharacterCheckButton() end
        end
        if ARC.InitPlayerCheckMenu then ARC:InitPlayerCheckMenu() end

    elseif event == "READY_CHECK" then
        if ARC.ClearDemoRoster then ARC:ClearDemoRoster() end
        local initiator, duration = ...
        ARC.readyCheckActive    = true
        ARC.readyCheckResponded = false
        duration = tonumber(duration)
        ARC.readyCheckExpiresAt = duration and duration > 0 and (GetTime() + duration) or nil
        ARC.readyCheckFinished  = false
        ARC.readyCheckInitiator = initiator
        -- Start every entry fresh so old X/check icons from a previous
        -- check don't linger for a tick before the first refresh.
        for _, e in pairs(ARC.roster) do
            e.ready = nil
        end
        if ARC_DB.manualMode then
            ARC:RefreshRoster()
            if ARC:IsVisible() then ARC:Render() end
        else
            ARC:Show()
        end
        if ARC.SessionReadyCheckStarted then ARC:SessionReadyCheckStarted(initiator) end

    elseif event == "READY_CHECK_CONFIRM" then
        local unit, reply = ...
        if unit and UnitIsUnit(unit, "player") then ARC.readyCheckResponded = true end
        if unit then RefreshUnitPublicData(unit) end
        if ARC.SessionReadyCheckConfirm then ARC:SessionReadyCheckConfirm(unit, reply) end
        ARC:Render()

    elseif event == "READY_CHECK_FINISHED" then
        if not ARC.readyCheckActive then return end
        -- Save the distinction between an unanswered and a declined check
        -- before converting both to the same red icon for the raid window.
        if ARC.SessionReadyCheckFinished then ARC:SessionReadyCheckFinished(...) end
        ARC.readyCheckActive   = false
        ARC.readyCheckFinished = true
        -- Freeze results: anyone who never answered (still "waiting"/nil)
        -- is locked in as "not ready" (X icon) so the outcome stays visible
        -- and legible until the raid pulls.
        for _, e in pairs(ARC.roster) do
            if e.ready == "waiting" or e.ready == nil then
                e.ready = "notready"
            end
        end
        if ARC:IsVisible() then ARC:Render() end

    elseif event == "GROUP_ROSTER_UPDATE" then
        if ARC:IsVisible() then
            ARC:RefreshRoster()
            fullRefreshAccum = 0
            ARC:Render()
        end
        ARC.selfDirty = true

    elseif event == "UNIT_AURA" then
        local unit = ...
        if unit and (unit == "player" or unit:match("^party%d+$") or unit:match("^raid%d+$")) then
            if ARC:IsVisible() and not ARC.demoRoster then
                changedAuras[unit], changedRows[unit] = true, true
                pendingRender = true
            end
            if unit == "player" then ARC.selfDirty = true end
        end

    elseif event == "PLAYER_FLAGS_CHANGED" then
        local unit = ...
        if unit and (unit == "player" or unit:match("^party%d") or unit:match("^raid%d")) and ARC:IsVisible() then
            ARC:RefreshRosterStatus()
            ARC:Render()
        end

    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_ALIVE" or event == "PLAYER_REGEN_ENABLED" then
        ARC.selfDirty = true
        if event == "PLAYER_EQUIPMENT_CHANGED" then ARC.forceSelfGearScan = true end

    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Entering combat = the pull. Hide immediately rather than waiting
        -- on a timer after the ready check finished.
        if ARC_DB.autoHide and ARC:IsVisible() then
            ARC:Hide()
        end

    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        local unit = ...
        if unit == "player" then ARC.selfDirty = true; ARC.forceSelfGearScan = true end
        if unit and UnitExists(unit) then
            local key = I.GetUnitIdentity(unit)
            local e = key and ARC.roster[key]
            if e then
                e.specID, e.specName, e.specIcon, e.specSource, e.specRole = nil, nil, nil, nil, nil
                e.gearChanged = true
                e.talents, e.gear, e.lastGearScan, e.sacrifice = nil, nil, nil, nil
            end
        end

    elseif event == "PLAYER_TALENT_UPDATE" or event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "PLAYER_LEVEL_UP" then
        ARC.selfDirty = true
        if event == "ACTIVE_TALENT_GROUP_CHANGED" then ARC.forceSelfGearScan = true end

    elseif event == "SKILL_LINES_CHANGED" then
        ARC.selfDirty = true
        ARC.forceSelfGearScan = true

    elseif event == "PET_BAR_UPDATE" or event == "BAG_UPDATE" or event == "UPDATE_SHAPESHIFT_FORM" then
        ARC.selfDirty = true

    elseif event == "UNIT_PET" then
        local unit = ...
        if unit and UnitIsUnit(unit, "player") then ARC.selfDirty = true end
        if ARC:IsVisible() and unit and UnitExists(unit) then
            RefreshUnitPublicData(unit)
            ARC:Render()
        end

    elseif event == "PARTY_LOOT_METHOD_CHANGED" or event == "PLAYER_DIFFICULTY_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" then
        if ARC:IsVisible() then ARC:Render() end

    elseif event == "CHAT_MSG_ADDON" then
        local prefix, msg, channel, sender = ...
        if prefix == ARC.REPORT_PREFIX and ARC.HandleReportPart then
            ARC:HandleReportPart(sender, msg, channel)
        elseif prefix == ARC.TRASH_PREFIX and ARC.HandleTrashComm then
            ARC:HandleTrashComm(sender, msg, channel)
        elseif prefix == ARC.COMM_PREFIX then
            local entry = HandleCommMessage(sender, msg)
            if entry and entry.unit and ARC:IsVisible() and not ARC.demoRoster then
                changedRows[entry.unit], pendingRender = true, true
            end
        end

    elseif event == "INSPECT_READY" then
        local guid = ...
        ARC.OnInspectReady(guid)
    end
end)

eventFrame:SetScript("OnUpdate", function(self, elapsed)
    elapsedAccum = elapsedAccum + elapsed
    -- Coalesce bursts into a single draw per frame, even when the regular
    -- one-second refresh is due. Ready check controls stay synchronous.
    if pendingRender then
        pendingRender = false
        if ARC:IsVisible() and not ARC.demoRoster then
            for unit in pairs(changedAuras) do RefreshUnitPublicData(unit) end
            if elapsedAccum < ARC.REFRESH_EVERY then ARC:Render(changedRows) end
        end
        wipe(changedAuras)
        wipe(changedRows)
    end
    if elapsedAccum < ARC.REFRESH_EVERY then return end
    elapsedAccum = 0

    ARC:SampleConnectionHealth()

    -- Weapon imbues do not reliably generate UNIT_AURA. Refresh our readiness
    -- report even with the window closed; expiry bounds remote imbue trust.
    local lastCommAttempt = math.max(ARC.lastSelfBroadcast or 0, ARC.lastSelfBroadcastAttempt or 0)
    if (IsInGroup() or IsInRaid()) and GetTime() - lastCommAttempt >= ARC.COMM_HEARTBEAT then ARC.selfDirty = true end
    if ARC.selfDirty and (IsInGroup() or IsInRaid()) then
        RefreshUnitPublicData("player")
        ARC:BroadcastSelf(false)
    elseif ARC.selfDirty and ARC:IsVisible() and not ARC.demoRoster then
        RefreshUnitPublicData("player")
        ARC.selfDirty = false
    end

    if ARC:IsVisible() then
        fullRefreshAccum = fullRefreshAccum + ARC.REFRESH_EVERY
        if fullRefreshAccum >= ARC.FULL_REFRESH_EVERY then
            ARC:RefreshRoster()
            fullRefreshAccum = 0
        else
            ARC:RefreshRosterStatus()
        end
        ARC:Render() -- also refreshes the title's countdown text every second
        if not ARC.demoRoster then ARC.QueueInspectCandidates() end
    end

    ARC.TryNextInspect()
    if HasPlayerCheck(false) then ARC:UpdatePlayerCheck(true) end
end)

--=============================================================================
-- SLASH COMMANDS
--=============================================================================

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

SLASH_ARC1 = "/arc"
SlashCmdList["ARC"] = function(rawMsg)
    local msg = Trim((rawMsg or ""):lower())

    if msg == "" then
        ARC:Toggle()
    elseif msg == "raid" then
        ARC:OpenRaidOptions()
    elseif msg == "lock" then
        ARC_DB.locked = true
        print("|cff33ff99ARC:|r " .. L("Window locked."))
    elseif msg == "unlock" then
        ARC_DB.locked = false
        print("|cff33ff99ARC:|r " .. L("Window unlocked."))
    elseif msg == "reset" then
        ARC_DB.point = { "CENTER", "UIParent", "CENTER", 0, 150 }
        if ARC.frame then
            ARC.frame:ClearAllPoints()
            ARC.frame:SetPoint(unpack(ARC_DB.point))
        end
        print("|cff33ff99ARC:|r " .. L("Position reset."))
    elseif msg == "autohide" then
        ARC_DB.autoHide = not ARC_DB.autoHide
        print("|cff33ff99ARC:|r " .. L("Auto-hide on pull is now %s.", L(ARC_DB.autoHide and "ON" or "OFF")))
    elseif msg == "manual" or msg:match("^manual%s") then
        local value = msg:match("^manual%s+(.+)$")
        if value and value ~= "on" and value ~= "off" then
            print("|cff33ff99ARC:|r " .. L("Usage: /arc manual [on|off]"))
            return
        end
        local enabled = not ARC_DB.manualMode
        if value then enabled = value == "on" end
        ARC:SetManualMode(enabled)
        print("|cff33ff99ARC:|r " .. L("Manual opening mode is %s.", L(enabled and "ON" or "OFF")))
    elseif msg == "minimap" then
        ARC_DB.minimap.hide = not ARC_DB.minimap.hide
        if ARC.minimapButton then
            SetFrameShown(ARC.minimapButton, not ARC_DB.minimap.hide)
        end
        print("|cff33ff99ARC:|r " .. L("Minimap button is now %s.", L(ARC_DB.minimap.hide and "OFF" or "ON")))
    elseif msg == "options" or msg == "config" then
        ARC:OpenOptions()
    elseif msg == "check" or msg == "check self" then
        if HasPlayerCheck(true, true) then
            local unit = msg == "check self" and "player" or
                (UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") and "target" or "player")
            ARC:ShowPlayerCheck(unit)
        end
    elseif msg == "session" or msg == "report" then
        if ARC.ShowSessionReport then ARC:ShowSessionReport() end
    elseif msg == "session start" then
        if ARC.StartRaidSession then ARC:StartRaidSession() end
    elseif msg == "session end" then
        if ARC.EndRaidSession then ARC:EndRaidSession() end
    elseif msg == "help" then
        print("|cff33ff99" .. L("ARC commands:") .. "|r")
        for _, line in ipairs({
            "  /arc            - show/hide the window",
            "  /arc lock       - lock window position",
            "  /arc unlock     - unlock window position",
            "  /arc reset      - reset window position",
            "  /arc autohide   - toggle auto-hide when you enter combat (pull)",
            "  /arc manual [on|off] - toggle or set manual-only window opening",
            "  /arc minimap    - toggle the minimap button",
            "  /arc options    - open the options panel",
            "  /arc check [self] - target player overview, or your own local PvE check",
            "  /arc session [start|end] - raid attendance, pulls, deaths and estimated trash inactivity",
            "  Session Report > Chat - choose columns and a recipient, preview and send.",
            "  Raid overview / Before pull - switch views at the top. Click a player for details.",
            "  Right-click a player portrait or ARC row for ARC Check.",
            "  /arc raid - expected raid mode/size and loot method; also click the setup banner.",
            "  Talents = empty available talents; Self = missing class buffs. ? means unverified.",
            "  Self also checks tank stances/RF and pets/Sacrifice/Growl. HS = reported Healthstone uses; ? = unknown.",
            "  ARC rows also offer Whisper / Inspect / Remind.",
            "  Ready / Not Ready at the top answer your active ready check.",
            "  Minimum item level: type 400-600 in Options; save with Enter or Apply.",
            "  Gear checks: MoP rare+ gems, enchant tier, primary stats and PvP bonuses.",
            "  Yellow Unverified / ? means unknown data, not a passed gear check.",
        }) do print(L(line)) end
    else
        print("|cff33ff99ARC:|r " .. L("Unknown command. Try /arc help"))
    end
end
