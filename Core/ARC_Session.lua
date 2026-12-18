local ARC = assert(_G.ARC, "Core/ARC_Core.lua must load before Core/ARC_Session.lua")
local I = assert(ARC.Internal, "ARC internal API is unavailable")
local function L(key, ...)
    if ARC.Text then return ARC:Text(key, ...) end
    if select("#", ...) > 0 then
        local ok, value = pcall(string.format, key, ...)
        if ok then return value end
    end
    return key
end

local TRASH_IDLE_END_AFTER = 6
local TRASH_DEAD_END_AFTER = 1
local BOSS_RESET_MAX_DURATION = 60
local BOSS_RESET_MAX_DEATHS = 5
local SESSION_RETENTION = 14 * 24 * 60 * 60
local AUTO_EXIT_GRACE = 30
local AUTO_RETURN_GRACE = 120
local AUTO_RESUME_LIMIT = 15 * 60
local MAX_READY_CHECKS = 100
local MAX_PULLS = 200
local MAX_LOOT_RECORDS = 500
local LOOT_DUPLICATE_WINDOW = 1.5
local SESSION_VERSION = 3
local MSV_MAP, STONE_GUARD = 1008, 1395
local GUARDIANS = { [59915]=true, [60043]=true, [60047]=true, [60051]=true }
local GUARDIAN_COUNT = { [3]=3, [5]=3, [4]=4, [6]=4 }
local GUARDIAN_TIMEOUT = 12

local function WallTime()
    return time and time() or math.floor(GetTime())
end

local function FormatDuration(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then return string.format("%dh %02dm", hours, minutes) end
    if minutes > 0 then return string.format("%dm %02ds", minutes, secs) end
    return secs .. "s"
end

local function DisplayTime(value)
    if date and value then return date("%Y-%m-%d %H:%M", value) end
    return tostring(value or "?")
end

local function PlayerKey(name)
    if not name then return nil end
    local base, realm = name:match("^([^%-]+)%-(.+)$")
    if not base then return name end
    realm = realm:gsub("%s+", "")
    local ownRealm = GetRealmName and (GetRealmName() or ""):gsub("%s+", "") or ""
    return realm == ownRealm and (base .. "-" .. realm) or (base .. "-" .. realm)
end

local function CurrentLocation()
    if not GetInstanceInfo then return "Unknown", 0, nil, nil end
    local name, instanceType, difficulty, _, _, _, _, instanceID = GetInstanceInfo()
    instanceID = tonumber(instanceID)
    return name or "Unknown", tonumber(difficulty) or 0, instanceType, instanceID and instanceID > 0 and instanceID or nil
end

local function RaidInstanceState()
    local inInstance, instanceType
    if IsInInstance then inInstance, instanceType = IsInInstance() end
    local name, difficulty, infoType, instanceID = CurrentLocation()
    instanceType = instanceType or infoType
    if inInstance == nil then inInstance = instanceType == "raid" end
    local isRaid = inInstance and instanceType == "raid"
    local key = instanceID and tostring(instanceID) or (name .. ":" .. tostring(difficulty))
    return isRaid and true or false, key, name, difficulty, instanceID
end

-- During login the client can know it is in a raid before its map ID arrives.
-- Compare two IDs or two known names, never an ID against a fallback key.
local function DifferentRaid(session, name, instanceID)
    if session.instanceID and instanceID then return tonumber(session.instanceID) ~= instanceID end
    return name ~= "Unknown" and name ~= "" and session.instance and
        session.instance ~= "Unknown" and session.instance ~= "" and name ~= session.instance
end

local function EncounterRunning()
    if type(IsEncounterInProgress) ~= "function" then return nil end
    local ok, running = pcall(IsEncounterInProgress)
    if ok and (running == true or running == false or running == 1 or running == 0) then
        return running == true or running == 1
    end
end

local function MemberPetUnit(unit)
    if unit == "player" then return "pet" end
    local index = unit:match("^party(%d+)$")
    if index then return "partypet" .. index end
    index = unit:match("^raid(%d+)$")
    if index then return "raidpet" .. index end
end

function ARC:GetTrashSettings(session)
    return (session or self.activeSession or {}).trashSettings or ARC_DB.trashSettings or self.TRASH_DEFAULTS
end

-- Keep only a small, editable tail of the current uninterrupted interval.
-- A peer may fill in a missed action after the local tick has already counted
-- a gap. Recompute that tail from a fixed subtotal instead of adding it twice.
local SYNC_WINDOW = 4
-- Peer timestamps describe age at send time. Allow one short transit delay
-- plus half of a 100 ms encoding step only at a remotely observed gap end.
local REMOTE_MARGIN = 0.55
local function RecordAction(window, at, remote)
    local times = window.times
    local i = #times
    if remote then
        while i > 0 and times[i] > at do i = i - 1 end
        -- Different observers can timestamp the same action slightly apart.
        if (i > 0 and at - times[i] <= REMOTE_MARGIN) or
            (times[i+1] and times[i+1] - at <= REMOTE_MARGIN) then return false end
        window.remote = window.remote or {}
        window.remote[at] = true
    elseif times[i] == at then
        return false
    elseif i > 1 and at - times[i-1] < 0.25 and at <= ARC.trashLastEvidence and
        not (window.remote and window.remote[times[i]]) then
        -- Preserve the edges of a burst. Even the shortest allowed gap is 1s.
        times[i] = at
        return true
    end
    table.insert(times, i + 1, at)
    return true
end

-- Stage per-player counters until the pack has lasted the whole join grace.
-- This also preserves partial intervals when someone dies or disconnects
-- before the cutoff. Nothing transient is written to SavedVariables.
local function ConfirmPack(now)
    if not ARC.trashPending or now - ARC.trashCombatStartedAt < ARC:GetTrashSettings().joinGrace then return end
    for member, totals in pairs(ARC.trashPending) do
        member.trashEligibleSeconds = totals.trashEligibleSeconds
        member.trashInactiveSeconds = totals.trashInactiveSeconds
        member.trashLongestInactiveSeconds = totals.trashLongestInactiveSeconds
    end
    ARC.trashPending = nil
end

local function SettleTrashMember(fullName, member, state, now, action, remote)
    local last = ARC.sessionActivity[fullName]
    if not last or not member or not state or state.dead or not state.online then return end
    local confirmed = math.min(now, ARC.trashLastEvidence)
    local settings = ARC:GetTrashSettings()
    if ARC.trashPending then
        ConfirmPack(confirmed)
        if ARC.trashPending then
            local pending = ARC.trashPending
            pending[member] = pending[member] or {
                trashEligibleSeconds=member.trashEligibleSeconds or 0,
                trashInactiveSeconds=member.trashInactiveSeconds or 0,
                trashLongestInactiveSeconds=member.trashLongestInactiveSeconds or 0,
            }
            member = pending[member]
        end
    end
    local w = state.window
    if not w then
        local first = math.max(last, state.eligibleSince, ARC.sessionReviveUntil[fullName] or 0)
        w = { first=first, cursor=first, times={}, eligible=member.trashEligibleSeconds or 0,
            idle=member.trashInactiveSeconds or 0, longest=member.trashLongestInactiveSeconds or 0,
            threshold=ARC.sessionParticipated[fullName] and settings.activeGap or settings.joinGrace }
        state.window = w
    end
    if action then
        local at = remote or now
        if at < w.first then return end
        local pack = ARC.trashPack[fullName]
        if pack then
            if not pack[action] or at < pack[action] then pack[action] = at end
            if not remote then pack.observed[action] = now end
        end
        if not RecordAction(w, at, remote) then return end
        if remote then ARC.activeSession.sharedActivity = true end
        ARC.sessionActivity[fullName] = math.max(last, at)
        ARC.sessionParticipated[fullName] = true
        -- Nothing can become idle between two confirmed actions less than
        -- one second apart. Periodically fall through to prune the tail.
        if not remote and at == confirmed and w.confirmed == last and at - last < 1 and
            w.times[1] >= now - SYNC_WINDOW - 1 then
            member.trashEligibleSeconds = w.eligible + (confirmed - w.first)
            w.confirmed = confirmed
            return
        end
    end

    local cursor, threshold, idle, longest = w.cursor, w.threshold, w.idle, w.longest
    local folded = 0
    for i, at in ipairs(w.times) do
        if at > confirmed then break end
        local gap = at - cursor
        local fromPeer = w.remote and w.remote[at]
        if gap >= threshold and (not fromPeer or gap > threshold + REMOTE_MARGIN) then
            idle, longest = idle + gap, math.max(longest, gap)
        end
        cursor, threshold = at, settings.activeGap
        if at < now - SYNC_WINDOW then
            if fromPeer then w.remote[at] = nil end
            w.cursor, w.threshold, w.idle, w.longest = cursor, threshold, idle, longest
            folded = i
        end
    end
    if folded > 0 then
        for i=1,#w.times do w.times[i] = w.times[i+folded] end
    end
    local gap = confirmed - cursor
    if gap >= threshold then idle, longest = idle + gap, math.max(longest, gap) end
    member.trashEligibleSeconds = w.eligible + math.max(0, confirmed - w.first)
    member.trashInactiveSeconds, member.trashLongestInactiveSeconds = idle, longest
    w.confirmed = confirmed
end

local function SuspendTrashMember(fullName, state, now)
    if not ARC.trashCombatStartedAt or not state then return end
    SettleTrashMember(fullName, ARC.activeSession.members[fullName], state, now)
    ARC.sessionActivity[fullName] = nil
    state.window = nil
    local pack = ARC.trashPack[fullName]
    if pack then pack.excluded, pack.observed = true, {} end
end

-- Use the same wall clock as attendance so a reload can close open intervals
-- at the last observation. A ghost is still dead. Offline time is separate.
local DEAD_FIELDS = { boss="bossDeadSeconds", trash="trashDeadSeconds", other="otherDeadSeconds" }

local function CloseDeadTime(member, at)
    if not member.deadSince then return end
    local field = DEAD_FIELDS[member.deadKind] or DEAD_FIELDS.other
    member[field] = (member[field] or 0) + math.max(0, at - member.deadSince)
    member.deadSince, member.deadKind = nil, nil
end

local function ObserveStatus(member, state, online, dead, at)
    member.lastSeen = at
    if not online then
        CloseDeadTime(member, at)
        member.offlineSince = member.offlineSince or at
        return
    end
    if member.offlineSince then
        member.offlineSeconds = (member.offlineSeconds or 0) + math.max(0, at - member.offlineSince)
        member.offlineSince = nil
    end
    if dead then
        -- Seeing a corpse on login does not identify the fight that killed it.
        member.deadSince = member.deadSince or at
        member.deadKind = state.deathKind or member.deadKind or "other"
    else
        CloseDeadTime(member, at)
        member.deadKind, state.deathKind = nil, nil
    end
end

-- Some MoP servers send UNIT_DIED or a temporary dead flag during Feign
-- Death. Require positive evidence on this exact hunter, never just a cast,
-- a zero-second death or the class alone. UnitIsFeignDeath can miss self.
local function ConfirmedFeignDeath(member, unit)
    if not member or member.class ~= "HUNTER" or not unit or not member.guid or UnitGUID(unit) ~= member.guid then
        return false
    end
    if type(UnitIsGhost) == "function" then
        local ok, ghost = pcall(UnitIsGhost,unit)
        if ok and (ghost == true or ghost == 1) then return false end
    end
    if type(UnitIsFeignDeath) == "function" then
        local ok, feigning = pcall(UnitIsFeignDeath, unit)
        if ok and (feigning == true or feigning == 1) then return true end
    end
    if type(UnitBuff) == "function" then
        for i = 1, 40 do
            local ok, name, _, _, _, _, _, _, _, _, _, spell = pcall(UnitBuff, unit, i)
            if not ok or not name then break end
            if spell == 5384 then return true end
        end
    end
    return false
end

local function ObserveMember(unit, fullName, now)
    ARC.sessionMemberState = ARC.sessionMemberState or {}
    local states = ARC.sessionMemberState
    local state = states[fullName]
    local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) and true or false
    local online = I.IsOnline(unit)
    if dead and online and ConfirmedFeignDeath(ARC.activeSession.members[fullName], unit) then dead = false end
    if not state then state = { eligibleSince = now }; states[fullName] = state end
    if state.online and not state.dead and (dead or not online) then
        SuspendTrashMember(fullName, state, now)
    end
    if not online and state.dead then dead = true end
    if state.online ~= online or state.dead ~= dead then
        local member = ARC.activeSession.members[fullName]
        if member then ObserveStatus(member, state, online, dead, WallTime()) end
    end
    if state.dead and not dead and online then
        ARC.sessionRevivedAt = ARC.sessionRevivedAt or {}
        ARC.sessionRevivedAt[fullName] = now
        if ARC.trashCombatStartedAt then
            ARC.sessionReviveUntil[fullName] = now + ARC:GetTrashSettings().reviveGrace
            ARC.sessionActivity[fullName] = now
            ARC.sessionParticipated[fullName] = true
        end
    end
    if (state.dead or state.online == false) and not dead and online then state.eligibleSince = now end
    if state.online == false and online and not state.dead and ARC.trashCombatStartedAt then
        ARC.sessionActivity[fullName] = now
        ARC.sessionParticipated[fullName] = false
    end
    state.dead, state.online = dead, online
    return state
end

local function UpgradeSession(session)
    if type(session) ~= "table" then return end
    local version = tonumber(session.version) or 1
    if version < 2 then
        session.readyCheckCount = session.readyCheckCount or #(session.readyChecks or {})
        session.readyChecks = nil
        local firstDeaths = {}
        local bossDeaths = {}
        for _, pull in ipairs(session.pulls or {}) do
            for _, death in ipairs(pull.deaths or {}) do
                if death.name then bossDeaths[death.name] = (bossDeaths[death.name] or 0) + 1 end
            end
            if pull.firstDeath and pull.firstDeath.name then
                firstDeaths[pull.firstDeath.name] = (firstDeaths[pull.firstDeath.name] or 0) + 1
            end
        end
        for key, member in pairs(session.members or {}) do
            local shortName = member.name or key
            member.offlineSeconds = member.offlineSeconds or 0
            member.bossDeaths = member.bossDeaths or bossDeaths[shortName] or 0
            member.trashDeaths = member.trashDeaths or 0
            member.otherDeaths = member.otherDeaths or math.max(0, (member.deaths or 0) - member.bossDeaths)
            member.firstDeaths = member.firstDeaths or firstDeaths[shortName] or 0
            member.afkSeconds, member.afkSince = nil, nil
        end
        version = 2
    end
    if version < 3 then
        session.loot = type(session.loot) == "table" and session.loot or {}
        session.lootSerial = tonumber(session.lootSerial) or #session.loot
        version = 3
    end
    if type(session.loot) ~= "table" then session.loot = {} end
    if type(session.lootSerial) ~= "number" then session.lootSerial = #session.loot end
    -- Existing reports were recorded under the legacy ten-second policy.
    if type(session.trashSettings) ~= "table" then
        session.trashSettings = { joinGrace = 10, activeGap = 10, reviveGrace = 0 }
    end
    for key, default in pairs({ joinGrace = 10, activeGap = 10, reviveGrace = 0 }) do
        local value = tonumber(session.trashSettings[key])
        local minimum, maximum = key == "reviveGrace" and 0 or 1, key == "reviveGrace" and 120 or 60
        session.trashSettings[key] = value and value == value and
            math.max(minimum, math.min(maximum, math.floor(value))) or default
    end
    session.version = math.max(version, SESSION_VERSION)
end

local function Nonnegative(value)
    local n = tonumber(value)
    if n and n >= 0 and n < math.huge then return n end
end

local function NormalizeNumbers(row, fields)
    for _, key in ipairs(fields) do
        if row[key] ~= nil then row[key] = Nonnegative(row[key]) end
    end
end

-- Check saved structures before migrations or arithmetic. One corrupt report
-- must not prevent the rest of the addon from loading.
local function PrepareSession(session, active)
    if type(session) ~= "table" then return false end
    local finish = Nonnegative(session.endedAt)
    local start = Nonnegative(session.startedAt) or finish
    if not start or (active and (session.endedAt ~= nil or type(session.members) ~= "table"))
        or (not active and not finish) then return false end
    if session.instance ~= nil and type(session.instance) ~= "string" then return false end
    session.startedAt, session.endedAt = start, finish
    NormalizeNumbers(session, {"lastUpdatedAt","lastInsideAt","readyCheckCount","trashCombats","trashCombatSeconds","lootSerial","metricsStartedAt"})
    session.trashCombats, session.trashCombatSeconds = session.trashCombats or 0, session.trashCombatSeconds or 0
    session.members, session.pulls, session.loot = session.members or {}, session.pulls or {}, session.loot or {}
    if type(session.members) ~= "table" or type(session.pulls) ~= "table" or type(session.loot) ~= "table" then return false end
    if type(session.readyChecks) ~= "table" then session.readyChecks = nil end
    for key, member in pairs(session.members) do
        if type(key) ~= "string" or type(member) ~= "table" then return false end
        member.name = type(member.name) == "string" and member.name or key
        NormalizeNumbers(member, {"totalPresent","presentSince","lastSeen","offlineSince","offlineSeconds","pulls",
            "deaths","bossDeaths","trashDeaths","otherDeaths","firstDeaths","trashInactiveSeconds","trashEligibleSeconds",
            "deadSince","bossDeadSeconds","trashDeadSeconds","otherDeadSeconds","readyAttempts","rcDeclined","rcNoReply","rcOffline",
            "trashLongestInactiveSeconds","trashPacks","trashDirect","trashPassive","trashMissed"})
        member.totalPresent = member.totalPresent or 0
    end
    for _, pull in ipairs(session.pulls) do
        if type(pull) ~= "table" or (pull.name and type(pull.name) ~= "string") then return false end
        NormalizeNumbers(pull, {"startedAt","endedAt","duration","encounterID","lastGuardianAt"})
        if type(pull.guardianDeaths) ~= "table" then pull.guardianDeaths = nil end
        if type(pull.startedUptime) ~= "number" then pull.startedUptime = nil end
        pull.deaths = pull.deaths or {}
        if type(pull.deaths) ~= "table" then return false end
        for _, death in ipairs(pull.deaths) do
            if type(death) ~= "table" or type(death.name) ~= "string" then return false end
        end
        if pull.firstDeath then
            if type(pull.firstDeath) ~= "table" or type(pull.firstDeath.name) ~= "string" then return false end
            pull.firstDeath.at = Nonnegative(pull.firstDeath.at) or 0
        end
    end
    for _, entry in ipairs(session.loot) do
        if type(entry) ~= "table" or type(entry.player) ~= "string" then return false end
        for _, key in ipairs({"itemLink","itemName","difficultyTag","forgedTag","bossName"}) do
            if entry[key] and type(entry[key]) ~= "string" then return false end
        end
        NormalizeNumbers(entry, {"at","id","quality","metadataRetryAt","variantAttempts","quantity"})
    end
    UpgradeSession(session)
    return true
end

local function PreserveInvalid(session)
    ARC_DB.sessionRecovery = ARC_DB.sessionRecovery or {}
    table.insert(ARC_DB.sessionRecovery, { at=WallTime(), data=session })
end

local function PruneSessions(validate)
    ARC_DB.sessions = type(ARC_DB.sessions) == "table" and ARC_DB.sessions or {}
    local cutoff = WallTime() - SESSION_RETENTION
    local recovery = ARC_DB.sessionRecovery
    if type(recovery) ~= "table" then ARC_DB.sessionRecovery = nil
    else
        for i = #recovery, 1, -1 do
            if type(recovery[i]) ~= "table" or (Nonnegative(recovery[i].at) or 0) < cutoff then
                table.remove(recovery, i)
            end
        end
    end
    for index = #ARC_DB.sessions, 1, -1 do
        local session = ARC_DB.sessions[index]
        if type(session) == "table" and (Nonnegative(session.endedAt) or math.huge) < cutoff then
            table.remove(ARC_DB.sessions, index)
        elseif (validate or type(session) ~= "table" or type(session.endedAt) ~= "number")
            and not PrepareSession(session, false) then
            PreserveInvalid(table.remove(ARC_DB.sessions, index))
        end
    end
    table.sort(ARC_DB.sessions, function(a, b)
        return (a.endedAt or a.startedAt or 0) < (b.endedAt or b.startedAt or 0)
    end)
end

local function EnsureMember(session, fullName, unit)
    local member = session.members[fullName]
    if not member then
        local _, shortName = I.GetUnitIdentity(unit)
        member = {
            name = shortName or fullName, fullName = fullName,
            class = unit and select(2, UnitClass(unit)) or nil, joinedAt = WallTime(),
            totalPresent = 0, offlineSeconds = 0, trashEligibleSeconds = 0,
            trashInactiveSeconds = 0, trashLongestInactiveSeconds = 0,
            pulls = 0, deaths = 0, bossDeaths = 0, trashDeaths = 0,
            otherDeaths = 0, firstDeaths = 0,
        }
        session.members[fullName] = member
    end
    return member
end

function ARC:InitSessionTracker()
    self.sessionReady = nil
    if not self.resumePending then PruneSessions(true) end
    self.resumePending = nil
    if ARC_DB.activeSession ~= nil then
        local owner = UnitGUID("player")
        if not owner and type(ARC_DB.activeSession) == "table" and ARC_DB.activeSession.ownerGUID then
            -- ADDON_LOADED can fire before the character identity is available.
            -- Leave the saved roster and observation time untouched until login.
            self.resumePending, self.activeSession = true, nil
            return
        end
        if not PrepareSession(ARC_DB.activeSession, true) then
            PreserveInvalid(ARC_DB.activeSession)
            ARC_DB.activeSession, self.activeSession, self.currentEncounter = nil, nil, nil
            return
        end
        self.activeSession = ARC_DB.activeSession
        self.currentEncounter, self.lastLootBoss = nil, nil
        self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil
        local inRaid, key, name, _, instanceID = RaidInstanceState()
        local running = EncounterRunning()
        local resumedAt = WallTime()
        local session = self.activeSession
        local last = math.max(session.startedAt, session.lastUpdatedAt or session.lastInsideAt or 0)
        local stale = (owner and session.ownerGUID and owner ~= session.ownerGUID) or
            (session.automatic and (resumedAt - last > AUTO_RESUME_LIMIT or
                (inRaid and DifferentRaid(session, name, instanceID))))
        for index, pull in ipairs(self.activeSession.pulls or {}) do
            if not pull.endedAt then
                local recent = resumedAt - (self.activeSession.lastUpdatedAt or pull.startedAt or 0) <= 30
                local guardiansLive = pull.guardianFallback and pull.encounterID == STONE_GUARD
                    and instanceID == MSV_MAP and pull.lastGuardianAt and resumedAt >= pull.lastGuardianAt
                    and resumedAt - pull.lastGuardianAt < GUARDIAN_TIMEOUT
                if not stale and index == #self.activeSession.pulls and inRaid
                    and (running == true or (running == nil and recent) or guardiansLive) then
                    self.currentEncounter = pull
                    self.restoredEncounter = pull
                    pull.startedUptime = GetTime() - math.max(0, resumedAt - (pull.startedAt or resumedAt))
                else
                    pull.endedAt = math.max(pull.startedAt or last, last)
                    pull.duration = math.max(0, pull.endedAt - (pull.startedAt or pull.endedAt))
                    pull.interrupted, pull.success = true, false
                end
            end
        end
        local lastIndex = #(self.activeSession.pulls or {})
        local latest = self.activeSession.pulls and self.activeSession.pulls[lastIndex]
        if latest and latest.success and not self.currentEncounter then
            self.lastLootBoss = { encounterID=latest.encounterID, name=latest.name,
                difficulty=latest.difficulty, pullIndex=lastIndex, at=latest.endedAt, afterTrash=true }
        end
        if not stale and inRaid and session.automatic then
            session.instanceKey = session.instanceKey or key
            session.instanceID = session.instanceID or instanceID
        end
        self.sessionActivity, self.sessionMemberState, self.sessionRevivedAt = {}, {}, {}
        -- Rebuild revival timers on this client's clock. Time spent loading
        -- consumes grace, but never counts towards attendance or trash idle.
        local grace, uptime = session.trashSettings.reviveGrace, GetTime()
        for key, member in pairs(session.members) do
            local remaining = (Nonnegative(member.recoveryUntil) or 0) - resumedAt
            member.recoveryUntil = nil
            if not stale and member.presentSince and remaining > 0 and remaining <= grace then
                self.sessionRevivedAt[key] = uptime - (grace - remaining)
            end
            local lastSeen = math.min(member.lastSeen or last, last)
            local kind = member.deadSince and member.deadKind
            CloseDeadTime(member, lastSeen)
            if not stale and kind and DEAD_FIELDS[kind] then member.deadKind = kind end
            if member.presentSince then
                member.totalPresent = (member.totalPresent or 0) + math.max(0, lastSeen - member.presentSince)
                member.presentSince = nil
            end
            if member.offlineSince then
                member.offlineSeconds = (member.offlineSeconds or 0) + math.max(0, lastSeen - member.offlineSince)
                member.offlineSince = nil
            end
        end
        if stale then
            self:EndRaidSession("automatic", last)
            return
        end
        session.ownerGUID = session.ownerGUID or owner
        session.metricsStartedAt = session.metricsStartedAt or resumedAt
        self:UpdateSessionRoster()
        print("|cff33ff99ARC:|r " .. L("Resumed the active raid session after reload."))
    end
end

function ARC:IsSessionActive()
    return self.activeSession ~= nil
end

function ARC:UpdateSessionRoster()
    local session = self.activeSession
    if not session then return end
    if session.automatic and self.autoOutsideSince then return end
    local now, present, petOwners, byGUID = WallTime(), {}, {}, {}
    for _, unit in ipairs(I.GetGroupUnits()) do
        if UnitExists(unit) then
            local fullName = I.GetUnitIdentity(unit)
            if fullName then
                present[fullName] = true
                local member = EnsureMember(session, fullName, unit)
                member.guid = UnitGUID(unit)
                if member.guid then byGUID[member.guid] = fullName end
                local petUnit = MemberPetUnit(unit)
                local petGUID = petUnit and UnitExists(petUnit) and UnitGUID(petUnit)
                if petGUID then petOwners[petGUID] = fullName end
                local state = ObserveMember(unit, fullName, GetTime())
                state.unit = unit
                member.lastSeen = now
                if not member.presentSince then member.presentSince = now end
                local online = state.online
                if self.trashCombatStartedAt and online and not state.dead and not self.sessionActivity[fullName] then
                    self.sessionActivity[fullName] = GetTime()
                    self.trashPack[fullName] = {observed={}, excluded=true}
                end
            end
        end
    end
    self.trashPetOwners, self.sessionByGUID = petOwners, byGUID
    self.trashRoster = nil
    for fullName, member in pairs(session.members) do
        if member.presentSince and not present[fullName] then
            SuspendTrashMember(fullName, self.sessionMemberState[fullName], GetTime())
            CloseDeadTime(member, now)
            if self.sessionReady then self.sessionReady[fullName] = nil end
            member.totalPresent = member.totalPresent + math.max(0, now - member.presentSince)
            member.presentSince = nil
            if self.sessionActivity then self.sessionActivity[fullName] = nil end
            if self.sessionParticipated then self.sessionParticipated[fullName] = nil end
            if self.sessionMemberState then self.sessionMemberState[fullName] = nil end
            if self.sessionReviveUntil then self.sessionReviveUntil[fullName] = nil end
            if self.sessionRevivedAt then self.sessionRevivedAt[fullName] = nil end
        end
        if member.offlineSince and not present[fullName] then
            member.offlineSeconds = (member.offlineSeconds or 0) + math.max(0, now - member.offlineSince)
            member.offlineSince = nil
        end
    end
end

function ARC:StartRaidSession(automatic)
    if self.resumePending then return false end
    if self.activeSession then
        print("|cff33ff99ARC:|r " .. L("A raid session is already active."))
        return false
    end
    if not IsInGroup() and not IsInRaid() then
        print("|cff33ff99ARC:|r " .. L("Join a group or raid before starting a session."))
        return false
    end
    local instance, difficulty, _, instanceID = CurrentLocation()
    local now = WallTime()
    local session = {
        version = SESSION_VERSION, startedAt = now, instance = instance, difficulty = difficulty,
        instanceID = instanceID, automatic = automatic and true or false,
        ownerGUID = UnitGUID("player"), lastUpdatedAt = now, skipShortPacks = true, metricsStartedAt = now,
        instanceKey = instanceID and tostring(instanceID) or (instance .. ":" .. tostring(difficulty)),
        members = {}, pulls = {}, readyCheckCount = 0,
        trashCombats = 0, trashCombatSeconds = 0, loot = {}, lootSerial = 0,
        trashSettings = { joinGrace = ARC_DB.trashSettings.joinGrace, activeGap = ARC_DB.trashSettings.activeGap,
            reviveGrace = ARC_DB.trashSettings.reviveGrace },
    }
    self.activeSession, self.sessionActivity = session, {}
    self.sessionMemberState, self.sessionRevivedAt = {}, {}
    self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil
    self.lastLootBoss, self.pendingBonusRoll = nil, nil
    ARC_DB.activeSession = session
    self:UpdateSessionRoster()
    print("|cff33ff99ARC:|r " .. L("Raid session started: %s.", instance))
    self:RefreshSessionReport(nil, true)
    return true
end

local function CloseOpenMemberTimes(session, now)
    for _, member in pairs(session.members) do
        CloseDeadTime(member, now)
        if member.presentSince then
            member.totalPresent = member.totalPresent + math.max(0, now - member.presentSince)
            member.presentSince = nil
        end
        if member.offlineSince then
            member.offlineSeconds = (member.offlineSeconds or 0) + math.max(0, now - member.offlineSince)
            member.offlineSince = nil
        end
    end
end

function ARC:EndRaidSession(reason, endedAt)
    local session = self.activeSession
    if not session then
        print("|cff33ff99ARC:|r " .. L("No raid session is active."))
        return false
    end
    if self.trashCombatStartedAt then self:EndTrashCombat(nil, true) end
    if self.currentEncounter then
        self.currentEncounter.endedAt = WallTime()
        self.currentEncounter.duration = math.max(0, GetTime() - (self.currentEncounter.startedUptime or GetTime()))
        self.currentEncounter.success = false
        self.currentEncounter.interrupted = true
        self.currentEncounter = nil
    end
    local now = tonumber(endedAt) or WallTime()
    CloseOpenMemberTimes(session, now)
    if self.ResolveSessionLoot then self:ResolveSessionLoot(session, true) end
    session.endedAt = now
    ARC_DB.sessions[#ARC_DB.sessions + 1] = session
    PruneSessions()
    ARC_DB.activeSession = nil
    self.sessionReady = nil
    self.activeSession, self.sessionActivity, self.currentEncounter = nil, nil, nil
    self.sessionMemberState, self.sessionRevivedAt = nil, nil
    self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil
    self.lastLootBoss, self.pendingBonusRoll = nil, nil
    self.trashPetOwners, self.sessionByGUID, self.autoOutsideRaid, self.trashRoster = nil, nil, nil, nil
    if reason == nil or reason == "manual" then
        local inRaid, key = RaidInstanceState()
        if inRaid then ARC_DB.autoSessionSuppressedKey = key end
    end
    print("|cff33ff99ARC:|r " .. L("Raid session ended and saved."))
    self:RefreshSessionReport(nil, true)
    return true
end

function ARC:UpdateAutoSession()
    if not ARC_DB then return end
    if self.resumePending then
        if not UnitGUID("player") then return end
        self:InitSessionTracker()
    end
    local session, owner = self.activeSession, UnitGUID("player")
    if session and session.ownerGUID and owner and owner ~= session.ownerGUID then
        self:EndRaidSession("automatic", session.lastUpdatedAt or session.startedAt)
    elseif session and owner then
        session.ownerGUID = owner
    end
    local inRaid, key, name, difficulty, instanceID = RaidInstanceState()
    if not inRaid then ARC_DB.autoSessionSuppressedKey = nil end
    if not ARC_DB.autoSessions then return end
    local now = WallTime()
    if inRaid then
        self.autoOutsideSince = nil
        self.autoOutsideRaid = nil
        if ARC_DB.autoSessionSuppressedKey and ARC_DB.autoSessionSuppressedKey ~= key then
            ARC_DB.autoSessionSuppressedKey = nil
        end
        local session = self.activeSession
        if session then
            if session.automatic and DifferentRaid(session, name, instanceID) then
                self:EndRaidSession("automatic", session.lastInsideAt or session.lastUpdatedAt or now)
                session = nil
            else
                session.returningFromWipe = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") or nil
                session.lastInsideAt = now
                if session.automatic then
                    if instanceID then session.instanceID, session.instanceKey = instanceID, key end
                    if name ~= "Unknown" and name ~= "" then session.instance = name end
                    if difficulty > 0 and session.difficulty == 0 then session.difficulty = difficulty end
                end
            end
        end
        if not session and ARC_DB.autoSessionSuppressedKey ~= key and (IsInRaid() or IsInGroup()) then
            if self:StartRaidSession(true) then self.activeSession.lastInsideAt = now end
        end
    else
        local session = self.activeSession
        if session and session.automatic then
            self.autoOutsideRaid = true
            if self.trashCombatStartedAt then self:EndTrashCombat(nil, true) end
            local grouped = IsInRaid() or IsInGroup()
            if grouped and UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
                session.returningFromWipe = true
                self.autoOutsideSince = nil
                return -- A ghost running back after a wipe has not ended the raid.
            end
            if not self.autoOutsideSince then self.autoOutsideSince = GetTime() end
            local grace = grouped and session.returningFromWipe and AUTO_RETURN_GRACE or AUTO_EXIT_GRACE
            if GetTime() - self.autoOutsideSince >= grace then
                self:EndRaidSession("automatic", session.lastInsideAt or now)
                self.autoOutsideSince = nil
            end
        else
            self.autoOutsideSince = nil
        end
    end
end

function ARC:GetReportSession(offset)
    offset = math.max(0, tonumber(offset) or 0)
    if self.activeSession then
        if offset == 0 then return self.activeSession end
        return ARC_DB.sessions and ARC_DB.sessions[#ARC_DB.sessions - offset + 1]
    end
    return ARC_DB.sessions and ARC_DB.sessions[#ARC_DB.sessions - offset]
end

local function ReportPosition(session)
    local saved = ARC_DB.sessions or {}
    local total = #saved + (ARC.activeSession and 1 or 0)
    if not session then return 0, total end
    if session == ARC.activeSession then return 1, total end
    local position = ARC.activeSession and 2 or 1
    for index = #saved, 1, -1 do
        if saved[index] == session then return position, total end
        position = position + 1
    end
    return 0, total
end

function ARC:DeleteRaidSession(session)
    if type(session) ~= "table" or session == self.activeSession then return false end
    local sessions = ARC_DB.sessions or {}
    for index = #sessions, 1, -1 do
        if sessions[index] == session then
            table.remove(sessions, index)
            PruneSessions()
            local frame = self.sessionFrame
            if frame then
                while (frame.historyOffset or 0) > 0 and not self:GetReportSession(frame.historyOffset) do
                    frame.historyOffset = frame.historyOffset - 1
                end
                self:RefreshSessionReport()
            end
            print("|cff33ff99ARC:|r " .. L("Saved raid session deleted."))
            return true
        end
    end
    return false
end

function ARC:RequestDeleteRaidSession(session)
    if type(session) ~= "table" or session == self.activeSession then return false end
    if not StaticPopupDialogs or not StaticPopup_Show then return false end
    if not StaticPopupDialogs.ARC_DELETE_SESSION_REPORT then
        StaticPopupDialogs.ARC_DELETE_SESSION_REPORT = {
            text = L("Delete this saved ARC session report?\n\n%s"),
            button1 = DELETE or "Delete",
            button2 = CANCEL or "Cancel",
            OnAccept = function(_, data)
                local target = data or ARC.pendingDeleteSession
                if target and target == ARC.pendingDeleteSession and ARC.sessionFrame and
                    ARC.sessionFrame:IsShown() and ARC.sessionFrame.selectedSession == target then
                    ARC:DeleteRaidSession(target)
                end
                ARC.pendingDeleteSession = nil
            end,
            OnCancel = function() ARC.pendingDeleteSession = nil end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    self.pendingDeleteSession = session
    local label = string.format("%s - %s", session.instance or "Unknown", DisplayTime(session.startedAt))
    StaticPopup_Show("ARC_DELETE_SESSION_REPORT", label, nil, session)
    return true
end

function ARC:SessionEncounterStart(encounterID, encounterName, difficultyID, groupSize)
    local session = self.activeSession
    if not session then return end
    if self.currentEncounter then
        if self.currentEncounter.encounterID == tonumber(encounterID) then
            -- A delayed native start confirms the same pull. Keep its time,
            -- player participation and any deaths already observed.
            if self.currentEncounter.guardianFallback then
                self.currentEncounter.guardianFallback = nil
                self.currentEncounter.name = encounterName or self.currentEncounter.name
            end
            return
        end
        self:InterruptEncounter()
    end
    if self.trashCombatStartedAt then self:EndTrashCombat() end
    local pull = {
        encounterID = tonumber(encounterID) or 0, name = encounterName or "Unknown boss",
        difficulty = tonumber(difficultyID) or 0, groupSize = tonumber(groupSize) or 0,
        startedAt = WallTime(), startedUptime = GetTime(), deaths = {},
    }
    -- Still distinguish boss combat from trash once the history cap is reached.
    if #session.pulls < MAX_PULLS then session.pulls[#session.pulls + 1] = pull
    else pull.unrecorded = true end
    self.currentEncounter = pull
    self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil
    self.lastLootBoss = nil
    for _, unit in ipairs(I.GetGroupUnits()) do
        if UnitExists(unit) and I.IsOnline(unit) then
            local fullName = I.GetUnitIdentity(unit)
            local member = fullName and session.members[fullName]
            if member and member.presentSince and not pull.unrecorded then member.pulls = (member.pulls or 0) + 1 end
        end
    end
    self:RefreshSessionReport(nil, true)
end

function ARC:SessionEncounterEnd(encounterID, encounterName, difficultyID, groupSize, success)
    local pull = self.currentEncounter
    if not self.activeSession or not pull then return end
    if tonumber(encounterID) and pull.encounterID ~= tonumber(encounterID) then return end
    pull.endedAt = WallTime()
    pull.duration = math.max(0, GetTime() - (pull.startedUptime or GetTime()))
    pull.success = tonumber(success) == 1
    if not pull.success and pull.duration <= BOSS_RESET_MAX_DURATION then
        local deadPlayers = {}
        for _, death in ipairs(pull.deaths or {}) do
            if death.name then deadPlayers[death.name] = true end
        end
        local deathCount = 0
        for _ in pairs(deadPlayers) do deathCount = deathCount + 1 end
        pull.reset = deathCount <= BOSS_RESET_MAX_DEATHS
    end
    self.currentEncounter = nil
    self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil
    if pull.success then
        self.lastLootBoss = {
            encounterID = pull.encounterID, name = pull.name, difficulty = pull.difficulty,
            pullIndex = not pull.unrecorded and #self.activeSession.pulls or nil, at = WallTime(),
        }
    else
        self.lastLootBoss = nil
    end
    self:RefreshSessionReport(nil, true)
end

function ARC:InterruptEncounter()
    local pull = self.currentEncounter
    if not pull then return end
    local now = GetTime()
    local stopped = self.restoredEncounterEndedSince or now
    pull.endedAt = WallTime() - math.floor(now - stopped)
    pull.duration = math.max(0, stopped - (pull.startedUptime or stopped))
    pull.interrupted, pull.success = true, false
    self.currentEncounter, self.restoredEncounter, self.restoredEncounterEndedSince = nil, nil, nil
    self:RefreshSessionReport(nil, true)
end

function ARC:CheckRestoredEncounter()
    -- ENCOUNTER_END can go missing both during a reload and in normal play.
    local pull = self.currentEncounter
    if not pull then return end
    if pull.guardianFallback and pull.encounterID == STONE_GUARD and pull.lastGuardianAt then
        -- Without encounter events the API may report false for the entire
        -- fight. A silent fallback expires without manufacturing a kill/wipe.
        local gap = WallTime() - pull.lastGuardianAt
        if gap >= GUARDIAN_TIMEOUT and EncounterRunning() ~= true then
            self.restoredEncounterEndedSince = math.max(pull.startedUptime or 0, GetTime() - gap)
            self:InterruptEncounter()
        end
        return
    end
    if EncounterRunning() ~= false then
        self.restoredEncounterEndedSince = nil
        return
    end
    local now = GetTime()
    self.restoredEncounterEndedSince = self.restoredEncounterEndedSince or now
    if now - self.restoredEncounterEndedSince < 6 then return end
    self:InterruptEncounter()
end

function ARC:StartTrashCombat(enemyGUID)
    if not self.activeSession or self.currentEncounter or EncounterRunning() == true or self.trashCombatStartedAt then return end
    local now = GetTime()
    self.trashCombatStartedAt = now
    self.trashLastEvidence = now
    self.trashEnemies = {}
    if enemyGUID then self.trashEnemies[enemyGUID] = true end
    self.trashAllDeadAt = nil
    self.trashPetOwners = {}
    if self.lastLootBoss then self.lastLootBoss.afterTrash = true end
    self.sessionActivity = {}
    self.trashPack = {}
    self.trashPending = self.activeSession.skipShortPacks and {} or nil
    self.trashSync = { anchor=enemyGUID, sentAt=now, started=WallTime(), received={}, enemies={} }
    if enemyGUID then self.trashSync.enemies[enemyGUID] = true end
    self.sessionParticipated, self.sessionReviveUntil = {}, {}
    for _, unit in ipairs(I.GetGroupUnits()) do
        if UnitExists(unit) then
            local fullName = I.GetUnitIdentity(unit)
            if fullName then
                local state = ObserveMember(unit, fullName, now)
                state.unit, state.window = unit, nil
                self.sessionActivity[fullName] = state.online and not state.dead and now or nil
                local revived = self.sessionRevivedAt and self.sessionRevivedAt[fullName]
                if revived and now - revived < self:GetTrashSettings().reviveGrace then
                    self.sessionReviveUntil[fullName] = revived + self:GetTrashSettings().reviveGrace
                    self.sessionParticipated[fullName] = true
                end
                self.trashPack[fullName] = { observed={},
                    excluded=not self.sessionActivity[fullName] or self.sessionReviveUntil[fullName] ~= nil }
                local petUnit = MemberPetUnit(unit)
                local petGUID = petUnit and UnitExists(petUnit) and UnitGUID(petUnit)
                if petGUID then self.trashPetOwners[petGUID] = fullName end
            end
        end
    end
end

function ARC:EndTrashCombat(endedAt, interrupted)
    local session = self.activeSession
    if not session or not self.trashCombatStartedAt then return end
    endedAt = tonumber(endedAt) or self.trashLastEvidence or GetTime()
    endedAt = math.max(self.trashCombatStartedAt, math.min(endedAt, self.trashLastEvidence))
    self:AccumulateTrashInactivity(endedAt)
    if (not interrupted or self.trashAllDeadAt or GetTime() - endedAt >= TRASH_IDLE_END_AFTER)
        and endedAt - self.trashCombatStartedAt >= self:GetTrashSettings().joinGrace then
        for key, pack in pairs(self.trashPack) do
            local member, state = session.members[key], self.sessionMemberState[key]
            if member and state and not pack.excluded and member.presentSince and
                state.unit and UnitGUID(state.unit) == member.guid and member.guid then
                member.trashPacks = (member.trashPacks or 0) + 1
                if pack.direct and pack.direct <= endedAt then
                    member.trashDirect = (member.trashDirect or 0) + 1
                elseif pack.passive and pack.passive <= endedAt then
                    member.trashPassive = (member.trashPassive or 0) + 1
                else
                    member.trashMissed = (member.trashMissed or 0) + 1
                end
            end
        end
    end
    for _,state in pairs(self.sessionMemberState) do state.window = nil end
    session.trashCombats = session.trashCombats + 1
    session.trashCombatSeconds = session.trashCombatSeconds + (endedAt - self.trashCombatStartedAt)
    self.trashCombatStartedAt, self.trashLastEvidence = nil, nil
    self.trashEnemies, self.trashAllDeadAt = nil, nil
    self.trashPack, self.trashSync = nil, nil
    self.trashPending = nil
    self.sessionParticipated, self.sessionReviveUntil = nil, nil
end

function ARC:AccumulateTrashInactivity(now)
    local session = self.activeSession
    if not session or not self.trashCombatStartedAt or self.currentEncounter then return end
    now = math.min(now, self.trashLastEvidence or now)
    ConfirmPack(now)
    for _, unit in ipairs(I.GetGroupUnits()) do
        local fullName = UnitExists(unit) and I.GetUnitIdentity(unit)
        if fullName then
            local state = ObserveMember(unit, fullName, GetTime())
            SettleTrashMember(fullName, session.members[fullName], state, now)
        end
    end
end

local function ExpiredTrashEnd(self, now)
    if self.trashAllDeadAt and now - self.trashAllDeadAt >= TRASH_DEAD_END_AFTER then
        return self.trashAllDeadAt
    elseif self.trashLastEvidence and now - self.trashLastEvidence >= TRASH_IDLE_END_AFTER then
        return self.trashLastEvidence
    end
end

-- A packet contains a roster fingerprint and two ages per member in sorted
-- GUID order. A roster change or missing GUID costs a sample, never a guess.
local function TrashRoster(self)
    if self.trashRoster then return self.trashRoster end
    local guids, names, hash = {}, {}, 17
    for guid in pairs(self.sessionByGUID or {}) do guids[#guids+1] = guid end
    if #guids < 2 or #guids > 40 then return end
    table.sort(guids)
    for _,guid in ipairs(guids) do
        local key = self.sessionByGUID[guid]
        local short = self.activeSession.members[key].name
        names[key] = guid
        if short and short ~= key then
            if names[short] == nil then names[short] = guid else names[short] = false end
        end
        for i=1,#guid do hash = (hash * 131 + guid:byte(i)) % 2147483647 end
        hash = hash * 131 % 2147483647
    end
    self.trashRoster = { guids=guids, names=names, hash=tostring(hash) }
    return self.trashRoster
end

local function EncodeAge(observed, kind, now, confirmed)
    local at = observed and observed[kind]
    if not at or at > confirmed or now - at > SYNC_WINDOW then return "--" end
    observed[kind] = nil -- never forward received actions
    return string.format("%02d", math.floor((now - at) * 10 + 0.5))
end

local function ShareTrash(self, now)
    local sync = self.trashSync
    if not sync.anchor or now - sync.sentAt < 2 then return end
    sync.sentAt = now
    local roster = TrashRoster(self)
    if not roster then return end
    local samples, changed = {}, false
    for i,guid in ipairs(roster.guids) do
        local pack = self.trashPack[self.sessionByGUID[guid]]
        local seen = pack and pack.observed
        samples[i] = EncodeAge(seen, "direct", now, self.trashLastEvidence) ..
            EncodeAge(seen, "passive", now, self.trashLastEvidence)
        if samples[i] ~= "----" then changed = true end
    end
    if changed then
        self:SendAddonPayload(table.concat({WallTime(),sync.anchor,roster.hash,table.concat(samples)}, "^"),
            self.TRASH_PREFIX)
    end
end

function ARC:HandleTrashComm(sender, msg, channel)
    local sync, now = self.trashSync, GetTime()
    if not sync or self.currentEncounter or ExpiredTrashEnd(self, now) or
        type(sender) ~= "string" or type(msg) ~= "string" or #msg > self.COMM_MAX_BYTES or
        channel ~= (IsInRaid() and "RAID" or "PARTY") then return end
    local stamp, enemy, hash, samples = msg:match("^(%d+)%^([%w%-]+)%^(%d+)%^([%d%-]+)$")
    stamp = tonumber(stamp)
    if not stamp or stamp < sync.started or not sync.enemies[enemy] or
        math.abs(WallTime()-stamp) > SYNC_WINDOW then return end
    local roster = TrashRoster(self)
    if not roster or hash ~= roster.hash or #samples ~= 4 * #roster.guids then return end
    local from = roster.names[(sender:gsub("%s+", ""))]
    local own = UnitGUID("player")
    if not own or not from or from == own or (sync.received[from] or -1) >= stamp then return end
    local source = self.sessionMemberState[self.sessionByGUID[from]]
    if not source or not source.unit or UnitGUID(source.unit) ~= from or
        not I.IsOnline(source.unit) then return end
    -- Validate the complete packet before applying any of its observations.
    for pos=1,#samples,2 do
        local code = samples:sub(pos,pos+1)
        if code ~= "--" and (not code:match("^%d%d$") or tonumber(code)>SYNC_WINDOW*10) then return end
    end
    sync.received[from] = stamp
    for i,guid in ipairs(roster.guids) do
        local key = self.sessionByGUID[guid]
        local state = self.sessionMemberState[key]
        local pos = (i-1)*4+1
        if guid ~= own and state and state.unit and self.sessionActivity[key] and
            samples:sub(pos,pos+3) ~= "----" and UnitGUID(state.unit) == guid then
            ObserveMember(state.unit, key, now)
            for offset=0,2,2 do
                local age = tonumber(samples:sub(pos+offset,pos+offset+1))
                if age then
                    SettleTrashMember(key, self.activeSession.members[key], state, now,
                        offset == 0 and "direct" or "passive", now - age / 10)
                end
            end
        end
    end
end

function ARC:TickTrashInactivity()
    if not self.activeSession or not self.trashCombatStartedAt or self.currentEncounter then return end
    local now = GetTime()
    local endedAt = ExpiredTrashEnd(self, now)
    if endedAt then self:EndTrashCombat(endedAt)
    else
        self:AccumulateTrashInactivity(now)
        ShareTrash(self, now)
    end
end

--=============================================================================
-- SESSION LOOT
--=============================================================================

local function ExtractItemLink(text)
    if type(text) ~= "string" then return nil end
    local link = text:match("(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[.-%]|h|r)") or
        text:match("(|Hitem:[^|]+|h%[.-%]|h)")
    if not link or #link > 220 or link:find("^", 1, true) or link:find("[\r\n]") then return nil end
    return link
end

local function ItemIDFromLink(link)
    return type(link) == "string" and tonumber(link:match("|Hitem:(%-?%d+)")) or nil
end

-- Disenchant materials and legendary quest sigils can be epic or better.
-- Match IDs before cache lookup, without dropping non-equippable tier tokens.
local IGNORED_LOOT = {
    [74248] = true, -- Sha Crystal
    [87208] = true, -- Sigil of Power
    [87209] = true, -- Sigil of Wisdom
}

local function IgnoredLootEntry(entry)
    return IGNORED_LOOT[tonumber(entry.itemID) or ItemIDFromLink(entry.itemLink)]
end

local function ReportableLoot(entry)
    return not IgnoredLootEntry(entry) and (not entry.epicOnly or (entry.quality and entry.quality >= 4))
end

local function FormatToPattern(formatText)
    if type(formatText) ~= "string" or formatText == "" then return nil end
    local stringToken, numberToken = "\001", "\002"
    local text = formatText:gsub("%%%d+%$s", stringToken):gsub("%%%d+%$d", numberToken)
    text = text:gsub("%%s", stringToken):gsub("%%d", numberToken)
    text = text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    text = text:gsub(stringToken, "(.-)"):gsub(numberToken, "(%%d+)")
    return "^" .. text .. "$"
end

local function MatchLootFormat(message, formatText, own, multiple, bonus)
    local pattern = FormatToPattern(formatText)
    if not pattern then return nil end
    local a, b, c = message:match(pattern)
    if not a then return nil end
    if own then
        return { own=true, itemLink=ExtractItemLink(a), quantity=multiple and tonumber(b) or 1, bonus=bonus }
    end
    return { player=a, itemLink=ExtractItemLink(b), quantity=multiple and tonumber(c) or 1, bonus=bonus }
end

local function ParseLootMessage(message, eventSender)
    if type(message) ~= "string" then return nil end
    local formats = {
        { "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE", true, true, true },
        { "LOOT_ITEM_BONUS_ROLL_MULTIPLE", false, true, true },
        { "LOOT_ITEM_BONUS_ROLL_SELF", true, false, true },
        { "LOOT_ITEM_BONUS_ROLL", false, false, true },
        { "LOOT_ITEM_SELF_MULTIPLE", true, true, false },
        { "LOOT_ITEM_MULTIPLE", false, true, false },
        { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", true, true, false },
        { "LOOT_ITEM_PUSHED_MULTIPLE", false, true, false },
        { "LOOT_ITEM_SELF", true, false, false },
        { "LOOT_ITEM", false, false, false },
        { "LOOT_ITEM_PUSHED_SELF", true, false, false },
        { "LOOT_ITEM_PUSHED", false, false, false },
    }
    for _, candidate in ipairs(formats) do
        local result = MatchLootFormat(message, _G[candidate[1]], candidate[2], candidate[3], candidate[4])
        if result and result.itemLink then return result end
    end
    local link = ExtractItemLink(message)
    if link and type(eventSender) == "string" and eventSender ~= "" then
        return { player=eventSender, itemLink=link, quantity=1, bonus=false }
    end
end

local function CleanPlayerName(name)
    if type(name) ~= "string" then return nil end
    name = name:match("|Hplayer:([^:|]+)") or name:match("%[([^%]]+)%]") or name
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", "")
    return name ~= "" and name or nil
end

local function FindSessionMember(session, name, own)
    if own then name = I.GetUnitIdentity("player") end
    name = CleanPlayerName(name)
    if not name then return nil end
    local lowered, matched = name:lower(), nil
    for key, member in pairs(session.members or {}) do
        local full = tostring(key):gsub("%s+", ""):lower()
        local short = tostring(member.name or ""):gsub("%s+", ""):lower()
        if full == lowered then return key end
        if short == lowered or full:match("^" .. lowered:gsub("([^%w])", "%%%1") .. "%-") then
            if matched then return nil end
            matched = key
        end
    end
    return matched
end

local function BossContext(session, encounterID, pullIndex)
    encounterID, pullIndex = tonumber(encounterID), tonumber(pullIndex)
    local pull = pullIndex and session.pulls and session.pulls[pullIndex]
    if pull and pull.success and (not encounterID or encounterID == 0 or pull.encounterID == encounterID) then
        return { encounterID=pull.encounterID, name=pull.name, difficulty=pull.difficulty, pullIndex=pullIndex }
    end
    for index = #(session.pulls or {}), 1, -1 do
        pull = session.pulls[index]
        if pull.success and (not encounterID or encounterID == 0 or pull.encounterID == encounterID) then
            return { encounterID=pull.encounterID, name=pull.name, difficulty=pull.difficulty, pullIndex=index }
        end
    end
end

local lootScanTip
local function HasTooltipLabel(text, fallback, ...)
    if text:find(fallback:lower(), 1, true) then return true end
    for index = 1, select("#", ...) do
        local label = select(index, ...)
        if type(label) == "string" and label ~= "" and text:find(label:lower(), 1, true) then return true end
    end
    return false
end

local function TooltipVariant(link)
    if not CreateFrame then return nil, nil end
    if not lootScanTip then
        local ok, tip = pcall(CreateFrame, "GameTooltip", "ARCSessionLootScanTooltip", nil, "GameTooltipTemplate")
        if ok then lootScanTip = tip end
    end
    if not lootScanTip or not lootScanTip.SetHyperlink then return nil, nil end
    if lootScanTip.ClearLines then lootScanTip:ClearLines() end
    if lootScanTip.SetOwner then pcall(lootScanTip.SetOwner, lootScanTip, UIParent, "ANCHOR_NONE") end
    local ok = pcall(lootScanTip.SetHyperlink, lootScanTip, link)
    if not ok then
        if lootScanTip.Hide then pcall(lootScanTip.Hide, lootScanTip) end
        return nil, nil
    end
    local text = {}
    for index = 1, 20 do
        local line = _G["ARCSessionLootScanTooltipTextLeft" .. index]
        if line and line.GetText then
            local lineOK, value = pcall(line.GetText, line)
            if lineOK and value then text[#text + 1] = value:lower() end
        end
    end
    local joined = table.concat(text, " ")
    local heroic = HasTooltipLabel(joined, "heroic", _G.ITEM_HEROIC, _G.PLAYER_DIFFICULTY2) and true or nil
    local forged
    if HasTooltipLabel(joined, "warforged", _G.ITEM_WARFORGED, _G.WARFORGED) then forged = "Warforged"
    elseif HasTooltipLabel(joined, "thunderforged", _G.ITEM_THUNDERFORGED, _G.THUNDERFORGED) then forged = "Thunderforged" end
    if lootScanTip.Hide then pcall(lootScanTip.Hide, lootScanTip) end
    return heroic, forged, joined ~= ""
end

local function ResolveLootMetadata(entry)
    if not entry.itemLink then return true end
    if entry.metadataResolvedLink == entry.itemLink and not entry.metadataPending and not entry.variantPending then return true end
    if entry.metadataResolvedLink ~= entry.itemLink then
        if entry.metadataResolvedLink then
            entry.itemName, entry.quality, entry.itemLevel, entry.texture = nil, nil, nil, nil
            entry.difficultyTag, entry.forgedTag = nil, nil
        end
        entry.variantAttempts, entry.metadataRetryAt = nil, nil
    end
    local itemInfo = type(GetItemInfo) == "function" and { pcall(GetItemInfo, entry.itemLink) } or nil
    if itemInfo and itemInfo[1] and itemInfo[2] then
        entry.itemName = itemInfo[2]
        entry.quality = tonumber(itemInfo[4])
        entry.itemLevel = tonumber(itemInfo[5])
        entry.texture = itemInfo[11]
    end
    if not entry.texture and type(GetItemIcon) == "function" then
        local ok, texture = pcall(GetItemIcon, entry.itemID or entry.itemLink)
        if ok then entry.texture = texture end
    end
    local heroic, forged, variantLoaded = TooltipVariant(entry.itemLink)
    if heroic then entry.difficultyTag = "Heroic"
    elseif entry.sourceType == "boss" then
        if entry.difficulty == 5 or entry.difficulty == 6 then entry.difficultyTag = "Heroic"
        elseif entry.difficulty == 7 then entry.difficultyTag = "Raid Finder"
        elseif entry.difficulty == 14 then entry.difficultyTag = "Flexible"
        elseif entry.difficulty == 3 or entry.difficulty == 4 then entry.difficultyTag = "Normal" end
    end
    if forged then entry.forgedTag = forged end
    entry.metadataPending = not entry.itemName or not entry.quality
    entry.metadataResolvedLink = entry.itemLink
    entry.variantAttempts = (entry.variantAttempts or 0) + 1
    -- A cold/unsupported tooltip must not keep every resolved item hot forever.
    -- Allow a few delayed retries for variant labels, then keep best-effort tags.
    entry.variantPending = not variantLoaded and entry.variantAttempts < 3 or nil
    entry.metadataRetryAt = GetTime() + 5
    return not entry.metadataPending
end

local lootResolutionCursors = setmetatable({}, { __mode = "k" })
function ARC:ResolveSessionLoot(session, final)
    session = session or self.activeSession
    if not session or type(session.loot) ~= "table" then return end
    local reads, now, total = 0, GetTime(), #session.loot
    if total == 0 then return end
    local start = lootResolutionCursors[session] or total
    for step = 1, total do
        local index = ((start - step) % total) + 1
        local entry = session.loot[index]
        if type(entry) == "table" and entry.itemLink and not IgnoredLootEntry(entry) then
            local unresolved = entry.metadataResolvedLink ~= entry.itemLink or entry.metadataPending or entry.variantPending
            if unresolved and (final or not entry.metadataRetryAt or now >= entry.metadataRetryAt or entry.metadataRetryAt - now > 5) then
                ResolveLootMetadata(entry)
                if self.sessionFrame then self.sessionFrame.lootDirty = true end
                reads = reads + 1
            end
        end
        lootResolutionCursors[session] = index - 1
        if not final and reads >= 25 then break end
    end
    for index = #session.loot, 1, -1 do
        local entry = session.loot[index]
        if type(entry) ~= "table" or (not IgnoredLootEntry(entry) and entry.epicOnly and
            ((entry.quality and entry.quality < 4) or (final and not entry.quality))) then
            table.remove(session.loot, index)
        end
    end
end

function ARC:RecordSessionLoot(playerKey, itemLink, quantity, bonus, context, origin)
    local session = self.activeSession
    if not session or not session.members or not session.members[playerKey] then return nil end
    session.loot = type(session.loot) == "table" and session.loot or {}
    if #session.loot >= MAX_LOOT_RECORDS then return nil end
    local itemID = ItemIDFromLink(itemLink)
    if itemLink and (not ExtractItemLink(itemLink) or not itemID or IGNORED_LOOT[itemID]) then return nil end
    quantity = math.max(1, math.min(99, tonumber(quantity) or 1))
    local now, sourceType = WallTime(), context and "boss" or (bonus and "unknown" or "trash")
    local epicOnly = (not bonus) and (sourceType == "trash" or (context and context.afterTrash))

    -- One player can consume only one bonus roll for a recorded boss kill.
    -- Prefer an eventual item result over an earlier empty/partial result.
    if bonus and context and context.pullIndex then
        for index = #session.loot, 1, -1 do
            local prior = session.loot[index]
            if prior and prior.player == playerKey and prior.pullIndex == context.pullIndex and prior.bonusResult then
                if itemLink and not prior.itemLink then
                    prior.itemLink, prior.itemID, prior.quantity, prior.bonusResult =
                        itemLink, itemID, quantity, "item"
                    ResolveLootMetadata(prior)
                    self:RefreshSessionReport(nil, true, true)
                end
                return prior
            end
        end
    end

    for index = #session.loot, math.max(1, #session.loot - 20), -1 do
        local prior = session.loot[index]
        local sameReward = prior and ((itemLink and prior.itemLink == itemLink) or
            (not itemLink and not prior.itemLink and prior.bonusResult == bonus))
        -- Ordinary CHAT_MSG_LOOT events can be separate identical awards.
        -- Only confirmed bonus-roll reports can represent the same reward.
        if bonus and prior and prior.bonusResult and sameReward and prior.player == playerKey and math.abs(now - (prior.at or now)) <= LOOT_DUPLICATE_WINDOW then
            if bonus then prior.bonusResult = bonus end
            if context and prior.sourceType ~= "boss" then
                prior.sourceType, prior.bossName, prior.encounterID, prior.difficulty, prior.pullIndex =
                    "boss", context.name, context.encounterID, context.difficulty, context.pullIndex
            end
            return prior
        end
    end

    session.lootSerial = (tonumber(session.lootSerial) or 0) + 1
    local entry = {
        id=session.lootSerial, at=now, player=playerKey, itemLink=itemLink,
        itemID=itemID, quantity=quantity, bonusResult=bonus,
        sourceType=sourceType, origin=origin,
        epicOnly=epicOnly and true or nil,
        bossName=context and context.name or nil, encounterID=context and context.encounterID or nil,
        difficulty=context and context.difficulty or nil, pullIndex=context and context.pullIndex or nil,
    }
    ResolveLootMetadata(entry)
    if entry.epicOnly and entry.quality and entry.quality < 4 then return nil end
    session.loot[#session.loot + 1] = entry
    self:RefreshSessionReport(nil, true, true)
    return entry
end

function ARC:SessionChatLoot(message, eventSender)
    local session = self.activeSession
    if not session then return end
    local parsed = ParseLootMessage(message, eventSender)
    if not parsed then return end
    local playerKey = FindSessionMember(session, parsed.player, parsed.own)
    if not playerKey then return end
    local context = self.lastLootBoss
    self:RecordSessionLoot(playerKey, parsed.itemLink, parsed.quantity,
        parsed.bonus and "item" or nil, context, "chat")
end

local function OwnMemberKey(session)
    local own = I.GetUnitIdentity("player")
    return own and FindSessionMember(session, own, false) or nil
end

function ARC:SessionBonusRollStarted()
    if not self.activeSession then return end
    local context = self.lastLootBoss or BossContext(self.activeSession)
    self.pendingBonusRoll = { startedAt=GetTime(), context=context }
end

function ARC:SessionBonusRollFailed()
    self.pendingBonusRoll = nil
end

function ARC:SessionBonusRollResult(...)
    local session, pending = self.activeSession, self.pendingBonusRoll
    if not session or not pending then return end
    local args, itemLink, quantity = { ... }, nil, 1
    for index, value in ipairs(args) do
        local link = ExtractItemLink(value)
        if link then
            itemLink = link
            quantity = tonumber(args[index + 1]) or 1
            break
        end
    end
    local playerKey = OwnMemberKey(session)
    if playerKey then
        local result = itemLink and "item" or "none"
        local entry = self:RecordSessionLoot(playerKey, itemLink, quantity, result, pending.context, "bonus")
        if entry then
            local context = pending.context or {}
            local code = itemLink and "I" or "N"
            local payload = table.concat({ "L1", code, tostring(context.encounterID or 0),
                tostring(context.pullIndex or 0), tostring(quantity), itemLink or "-" }, "^")
            self:SendAddonPayload(payload)
        end
    end
    self.pendingBonusRoll = nil
end

function ARC:HandleSessionLootComm(sender, message)
    local session = self.activeSession
    if not session or type(message) ~= "string" then return end
    local protocol, code, encounterID, pullIndex, quantity, itemLink = strsplit("^", message)
    if protocol ~= "L1" or (code ~= "I" and code ~= "N") then return end
    local playerKey = FindSessionMember(session, sender, false)
    if not playerKey then return end
    local currentMember = false
    for _, unit in ipairs(I.GetGroupUnits()) do
        if UnitExists(unit) and I.GetUnitIdentity(unit) == playerKey then currentMember = true; break end
    end
    if not currentMember then return end
    local context = BossContext(session, encounterID, pullIndex)
    if not context then return end
    if code == "N" then itemLink = nil
    elseif not ExtractItemLink(itemLink) then return end
    self:RecordSessionLoot(playerKey, itemLink, quantity, code == "I" and "item" or "none", context, "comm")
end

local ACTIVE_EVENTS = {
    SWING_DAMAGE=true, RANGE_DAMAGE=true, SPELL_DAMAGE=true, SPELL_PERIODIC_DAMAGE=true,
    SWING_MISSED=true, RANGE_MISSED=true, SPELL_MISSED=true, SPELL_CAST_START=true,
    SPELL_HEAL=true, SPELL_PERIODIC_HEAL=true,
    SPELL_CAST_SUCCESS=true, SPELL_INTERRUPT=true, SPELL_DISPEL=true, SPELL_STOLEN=true,
}

-- These events may continue with no further input. They still reset the
-- normal idle timer, but cannot by themselves earn a direct-action pack.
local PASSIVE_EVENTS = {
    SWING_DAMAGE=true, SWING_MISSED=true, SPELL_PERIODIC_DAMAGE=true, SPELL_PERIODIC_HEAL=true,
}

local TRASH_EVIDENCE_EVENTS = {
    SWING_DAMAGE=true, RANGE_DAMAGE=true, SPELL_DAMAGE=true, SPELL_PERIODIC_DAMAGE=true,
    DAMAGE_SHIELD=true, SWING_MISSED=true, RANGE_MISSED=true, SPELL_MISSED=true,
    SPELL_INTERRUPT=true, SPELL_DISPEL=true, SPELL_STOLEN=true,
}

local function HasFlag(flags, mask)
    return math.floor(flags / mask) % 2 == 1
end

local function ResolveCombatMember(session, sourceGUID, sourceName, flags)
    if sourceGUID then
        local key = ARC.sessionByGUID and ARC.sessionByGUID[sourceGUID]
        local member = key and session.members[key]
        if member and member.presentSince and member.guid == sourceGUID then return key, member, false end
        local owner = ARC.trashPetOwners and ARC.trashPetOwners[sourceGUID]
        if owner and session.members[owner] then return owner, session.members[owner], true end
        return nil -- Never confuse a same-named pet/NPC with a raid player.
    end
    if type(flags) == "number" and (HasFlag(flags, COMBATLOG_OBJECT_TYPE_PET or 0x1000)
        or HasFlag(flags, COMBATLOG_OBJECT_TYPE_NPC or 0x800)
        or HasFlag(flags, COMBATLOG_OBJECT_TYPE_GUARDIAN or 0x2000)) then return nil end
    local fullName = PlayerKey(sourceName)
    local member = fullName and session.members[fullName]
    if member and member.presentSince then return fullName, member, false end
    local matchedKey, matchedMember
    for key, candidate in pairs(session.members) do
        if candidate.presentSince and (candidate.name == sourceName or key == sourceName) then
            if matchedKey then return nil end
            matchedKey, matchedMember = key, candidate
        end
    end
    if matchedKey then return matchedKey, matchedMember, false end
end

-- Some cores omit flags. Reject explicit friendly/group/player targets while
-- retaining neutral NPCs and the GUID-only fallback for those cores.
local function PossibleEnemy(guid, flags)
    if not guid or guid == "0x0000000000000000" then return false end
    if type(flags) ~= "number" or flags == 0 then return true end
    return flags % 8 == 0 -- no mine, party or raid affiliation
        and not HasFlag(flags, COMBATLOG_OBJECT_REACTION_FRIENDLY or 0x10)
        and not HasFlag(flags, COMBATLOG_OBJECT_CONTROL_PLAYER or 0x100)
        and not HasFlag(flags, COMBATLOG_OBJECT_TYPE_PLAYER or 0x400)
end

local function HasTrackedEnemy(enemies)
    for _ in pairs(enemies or {}) do return true end
    return false
end

-- MoP creature GUIDs encode the NPC ID in hex at positions 6 through 10.
-- Limit the workaround to the four guardians on the actual MSV map.
local function GuardianID(guid)
    if type(guid) ~= "string" or #guid ~= 18 or not guid:match("^0[xX][fF]13%x+$") then return end
    local id = tonumber(guid:sub(6,10),16)
    if GUARDIANS[id] then return id end
end

local function TrackGuardians(self, session, event, sourceGUID, sourceFlags, destGUID, destFlags)
    local pull = self.currentEncounter
    local required = GUARDIAN_COUNT[session.difficulty]
    if not required then return end
    if event == "UNIT_DIED" then
        local id = pull and GuardianID(destGUID)
        if not id then return end
        pull.guardianDeaths = pull.guardianDeaths or {}
        if pull.guardianDeaths[id] then return true end
        pull.guardianDeaths[id] = true
        pull.lastGuardianAt = WallTime()
        local count = 0
        for npc in pairs(GUARDIANS) do
            if pull.guardianDeaths[npc] then count = count + 1 end
        end
        if count >= required then
            self:SessionEncounterEnd(STONE_GUARD, pull.name, pull.difficulty, pull.groupSize, 1)
        end
        return true
    end
    if not TRASH_EVIDENCE_EVENTS[event] then return end
    local group, pets = self.sessionByGUID or {}, self.trashPetOwners or {}
    local enemy, flags
    if group[sourceGUID] or pets[sourceGUID] then
        enemy, flags = destGUID, destFlags
    elseif group[destGUID] or pets[destGUID] then
        enemy, flags = sourceGUID, sourceFlags
    end
    if not GuardianID(enemy) or not PossibleEnemy(enemy,flags) then return end
    if not pull then
        if self.lastLootBoss and self.lastLootBoss.encounterID == STONE_GUARD then return true end
        local name = "The Stone Guard"
        if type(EJ_GetEncounterInfo) == "function" then
            local ok, localized = pcall(EJ_GetEncounterInfo,679)
            if ok and type(localized) == "string" and localized ~= "" then name = localized end
        end
        self:SessionEncounterStart(STONE_GUARD, name, session.difficulty, required == 4 and 25 or 10)
        pull = self.currentEncounter
        pull.guardianFallback = true
    end
    pull.lastGuardianAt = WallTime()
    self.restoredEncounterEndedSince = nil
    return true
end

function ARC:SessionCombatLog(...)
    local session = self.activeSession
    if not session or (session.automatic and self.autoOutsideRaid) then return end
    local _, subevent, _, sourceGUID, sourceName, sourceFlags, _, destGUID, destName, destFlags = ...
    local death = subevent == "UNIT_DIED"
    local evidence = not self.currentEncounter and TRASH_EVIDENCE_EVENTS[subevent]
    local activity = not self.currentEncounter and ACTIVE_EVENTS[subevent]
    local watchGuardians = session.instanceID == MSV_MAP and
        (not self.currentEncounter or self.currentEncounter.encounterID == STONE_GUARD)
    if not death and not evidence and not (activity and self.trashCombatStartedAt)
        and not (watchGuardians and TRASH_EVIDENCE_EVENTS[subevent]) then return end
    if (subevent == "SWING_MISSED" and select(12, ...) == "EVADE") or
        ((subevent == "SPELL_MISSED" or subevent == "RANGE_MISSED") and select(15, ...) == "EVADE") then return end
    local now = GetTime()
    -- Check the deadline before a new event can extend a pack that already
    -- ended between periodic updates.
    if self.trashCombatStartedAt then
        local endedAt = ExpiredTrashEnd(self, now)
        if endedAt then self:EndTrashCombat(endedAt) end
    end
    if watchGuardians and TrackGuardians(self, session, subevent, sourceGUID, sourceFlags, destGUID, destFlags) then return end
    if self.currentEncounter and not death then return end
    local sourceFullName, sourceMember, sourceIsPet
    if not death then sourceFullName, sourceMember, sourceIsPet = ResolveCombatMember(session, sourceGUID, sourceName, sourceFlags) end
    local destFullName, destMember, destIsPet
    if death or evidence then destFullName, destMember, destIsPet = ResolveCombatMember(session, destGUID, destName, destFlags) end
    -- A cast alone can be a mount, food or a personal buff. Count targeted
    -- casts at enemies or other party members. Untargeted/self casts qualify
    -- through their actual damage, healing, interrupt or dispel events.
    if activity and (subevent == "SPELL_CAST_START" or subevent == "SPELL_CAST_SUCCESS") then
        if not destGUID or destGUID == sourceGUID or (sourceMember and sourceMember.guid == destGUID)
            or destGUID == "0x0000000000000000" then
            activity = false
        elseif not (self.sessionByGUID and self.sessionByGUID[destGUID]) and not PossibleEnemy(destGUID, destFlags) then
            activity = false
        end
    end

    -- A real exchange between a group member (or their pet) and an external
    -- unit opens/keeps the pack. Combat flags alone are deliberately ignored.
    if evidence then
        local enemyGUID
        if sourceMember then
            if not destMember and PossibleEnemy(destGUID, destFlags) then enemyGUID = destGUID
            elseif subevent ~= "SPELL_DISPEL" then activity = false end
        elseif destMember and PossibleEnemy(sourceGUID, sourceFlags) then enemyGUID = sourceGUID end
        if enemyGUID then
            if not self.trashCombatStartedAt then self:StartTrashCombat(enemyGUID) end
            if self.trashCombatStartedAt then
                self.trashEnemies = self.trashEnemies or {}
                self.trashEnemies[enemyGUID] = true
                self.trashSync.enemies[enemyGUID] = true
                self.trashSync.anchor = enemyGUID
                self.trashLastEvidence = now
                self.trashAllDeadAt = nil
            end
        end
    end

    -- Pet events may prove that the pack exists, but never credit the owner as
    -- active. Sending a pet while the player idles must still accrue inactivity.
    if activity and sourceMember and not sourceIsPet and self.trashCombatStartedAt then
        local state = self.sessionMemberState[sourceFullName]
        local unit = state and state.unit
        local matches = unit and (sourceGUID and UnitGUID(unit) == sourceGUID or
            not sourceGUID and I.GetUnitIdentity(unit) == sourceFullName)
        if unit and not matches then
            -- The raid may have been reordered before GROUP_ROSTER_UPDATE.
            self:UpdateSessionRoster()
            state = self.sessionMemberState[sourceFullName]
            unit = state and state.unit
            matches = unit and (not sourceGUID or UnitGUID(unit) == sourceGUID)
        end
        if matches then
            ObserveMember(unit, sourceFullName, now)
            local spellID = select(12, ...)
            local passive = PASSIVE_EVENTS[subevent] or spellID == 75 or spellID == 6603 -- Auto Shot / Attack
            SettleTrashMember(sourceFullName, sourceMember, state, now, passive and "passive" or "direct")
        end
    end

    if death and self.trashCombatStartedAt and destGUID and self.trashEnemies and self.trashEnemies[destGUID] then
        self.trashEnemies[destGUID] = nil
        self.trashLastEvidence = now
        if not HasTrackedEnemy(self.trashEnemies) then self.trashAllDeadAt = now end
    end

    if death and not destIsPet then
        local fullName, member = destFullName, destMember
        if member then
            local state = self.sessionMemberState[fullName]
            if not state or state.deathKind or ConfirmedFeignDeath(member, state.unit) then return end
            SuspendTrashMember(fullName, state, now)
            state.dead = true
            state.deathKind = self.currentEncounter and "boss" or (self.trashCombatStartedAt and "trash" or "other")
            ObserveStatus(member, state, state.online, true, WallTime())
            member.deaths = (member.deaths or 0) + 1
            if self.currentEncounter then
                member.bossDeaths = (member.bossDeaths or 0) + 1
                local pull = self.currentEncounter
                local death = { name = member.name, at = math.max(0, GetTime() - (pull.startedUptime or GetTime())) }
                pull.deaths[#pull.deaths + 1] = death
                if not pull.firstDeath then
                    pull.firstDeath = death
                    member.firstDeaths = (member.firstDeaths or 0) + 1
                end
            elseif state.deathKind == "trash" then
                member.trashDeaths = (member.trashDeaths or 0) + 1
            else
                member.otherDeaths = (member.otherDeaths or 0) + 1
            end
        end
    end
end

-- Keep only the original participants until the check finishes. Raid unit
-- tokens may be reused, and an offline member may not have a GUID.
function ARC:SessionReadyCheckStarted(initiator)
    local session = self.activeSession
    self.sessionReady = nil
    if not session or (session.readyCheckCount or 0) >= MAX_READY_CHECKS then return end
    self:UpdateSessionRoster()
    local cohort = {}
    self.sessionReady = cohort
    local starter = type(initiator) == "string" and initiator:gsub("%s+", "")
    for key, member in pairs(session.members) do
        if member.presentSince then
            local e = self.roster[key]
            cohort[key] = { guid=member.guid, status=e and e.ready, offline=member.offlineSince ~= nil,
                started=starter == key or starter == member.name }
        end
    end
end

function ARC:SessionReadyCheckConfirm(unit, reply)
    if not self.sessionReady or not unit or not UnitExists(unit) then return end
    local key = I.GetUnitIdentity(unit)
    local row = self.sessionReady[key]
    if not row or (row.guid and row.guid ~= UnitGUID(unit)) then return end
    if reply == true or reply == 1 then row.reply = "ready"
    elseif reply == false or reply == 0 then row.reply = "notready"
    elseif self.roster[key] then row.reply = self.roster[key].ready end
end

function ARC:SessionReadyCheckFinished(preempted)
    local session = self.activeSession
    local cohort = self.sessionReady
    self.sessionReady = nil
    if not session or preempted == true or preempted == 1 then return end
    local count = session.readyCheckCount or #(session.readyChecks or {})
    if count >= MAX_READY_CHECKS then return end
    session.readyCheckCount = count + 1
    if not cohort then return end
    for _, unit in ipairs(I.GetGroupUnits()) do
        local key = UnitExists(unit) and I.GetUnitIdentity(unit)
        local row, member = cohort[key], session.members[key]
        local guid = row and UnitGUID(unit)
        if row and member and member.presentSince and (not row.guid or not guid or row.guid == guid) then
            cohort[key] = nil
            local e = self.roster[key]
            local status = row.reply or (e and e.ready) or row.status
            member.readyAttempts = (member.readyAttempts or 0) + 1
            if not I.IsOnline(unit) or status == "offline" or (row.offline and status ~= "ready") then
                member.rcOffline = (member.rcOffline or 0) + 1
            elseif status == "notready" then
                member.rcDeclined = (member.rcDeclined or 0) + 1
            elseif status ~= "ready" and not row.started then
                member.rcNoReply = (member.rcNoReply or 0) + 1
            end
        end
    end
end

local function ReadyCheckCount(session)
    return session.readyCheckCount or #(session.readyChecks or {})
end

local function BossKey(pull, fallback)
    local encounterID = tonumber(pull.encounterID)
    if encounterID and encounterID > 0 then return tostring(encounterID) end
    return pull.name or tostring(fallback or "Unknown")
end

local function PullResult(pull, interruptedLabel)
    if not pull.endedAt then return "IN PROGRESS" end
    if pull.success then return "KILL" end
    if pull.interrupted then return interruptedLabel or "INTERRUPTED" end
    if pull.reset then return "RESET" end
    return "WIPE"
end

local function PullDuration(pull)
    if not pull.endedAt and pull.startedUptime then return math.max(0, GetTime() - pull.startedUptime) end
    return pull.duration or 0
end

local function TrashCombatSeconds(session)
    local seconds = session.trashCombatSeconds or 0
    if session == ARC.activeSession and ARC.trashCombatStartedAt then
        seconds = seconds + math.max(0, (ARC.trashLastEvidence or GetTime()) - ARC.trashCombatStartedAt)
    end
    return seconds
end

local function SessionStats(session)
    local kills, bossSeconds, killedBosses = 0, 0, {}
    for _, pull in ipairs(session.pulls or {}) do
        if pull.success then kills = kills + 1; killedBosses[BossKey(pull)] = true end
        bossSeconds = bossSeconds + PullDuration(pull)
    end
    local uniqueKills = 0
    for _ in pairs(killedBosses) do uniqueKills = uniqueKills + 1 end
    return kills, uniqueKills, bossSeconds
end

local function MemberMetrics(session, member, ended)
    local sessionLength = math.max(1, ended - (session.startedAt or ended))
    local present = (member.totalPresent or 0) + (member.presentSince and math.max(0, ended - member.presentSince) or 0)
    local offline = (member.offlineSeconds or 0) + (member.offlineSince and math.max(0, ended - member.offlineSince) or 0)
    local eligible = member.trashEligibleSeconds or 0
    local rawInactive = member.trashInactiveSeconds or 0
    local inactive = eligible > 0 and math.min(eligible, rawInactive) or rawInactive
    local inactivePct = eligible > 0 and math.floor((inactive / eligible) * 100 + 0.5) or nil
    local attendancePct = math.min(100, math.floor((present / sessionLength) * 100 + 0.5))
    return present, attendancePct, offline, inactive, inactivePct
end

local function DeathBreakdown(member)
    local total = member.deaths or 0
    local boss, trash = member.bossDeaths or 0, member.trashDeaths or 0
    local other = member.otherDeaths
    if other == nil then other = math.max(0, total - boss - trash) end
    return total, boss, trash, other, member.firstDeaths or 0
end

local function DeadTimes(session, member, ended)
    if not session.metricsStartedAt or (member.lastSeen and member.lastSeen < session.metricsStartedAt) then return end
    local boss, trash, other = member.bossDeadSeconds or 0, member.trashDeadSeconds or 0, member.otherDeadSeconds or 0
    if member.deadSince then
        local running = math.max(0, ended - member.deadSince)
        if member.deadKind == "boss" then boss = boss + running
        elseif member.deadKind == "trash" then trash = trash + running
        else other = other + running end
    end
    return boss + trash + other, boss, trash, other
end

local function FailedChecks(member)
    return (member.rcDeclined or 0) + (member.rcNoReply or 0) + (member.rcOffline or 0)
end

local function ReadyDetail(member)
    if (member.readyAttempts or 0) == 0 then return L("No ready checks observed for this player.") end
    return L("Failed checks: %d/%d (declined %d, no reply %d, offline %d)",
        FailedChecks(member), member.readyAttempts, member.rcDeclined or 0, member.rcNoReply or 0, member.rcOffline or 0)
end

local function DeadDetail(session, member, ended)
    local total, boss, trash, other = DeadTimes(session, member, ended)
    if not total then return L("Time dead: unavailable") end
    return L("Time dead: %s (boss %s, trash %s, other %s)",
        FormatDuration(total), FormatDuration(boss), FormatDuration(trash), FormatDuration(other))
end

local function Clock(seconds)
    if not seconds then return "-" end
    seconds = math.max(0, math.floor(seconds))
    if seconds >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
    end
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
I.SessionClock = Clock

local function LootSource(entry)
    if entry.sourceType == "boss" then return entry.bossName or L("Unknown boss") end
    if entry.sourceType == "trash" then return L("Trash") end
    return L("Unknown source")
end

local function LootTags(entry)
    local tags = {}
    if entry.difficultyTag then tags[#tags + 1] = entry.difficultyTag end
    if entry.forgedTag then tags[#tags + 1] = entry.forgedTag end
    if entry.bonusResult == "item" then tags[#tags + 1] = L("Bonus") end
    if entry.sourceType == "trash" then tags[#tags + 1] = L("Epic trash") end
    return table.concat(tags, " / ")
end

local function GroupLoot(session)
    local grouped = {}
    for _, entry in ipairs(session.loot or {}) do
        if ReportableLoot(entry) then
            grouped[entry.player] = grouped[entry.player] or {}
            grouped[entry.player][#grouped[entry.player] + 1] = entry
        end
    end
    return grouped
end

local function LootCounts(loot)
    local boss, bonusItems, bonusEmpty, trash = 0, 0, 0, 0
    for _, entry in ipairs(loot or {}) do
        if ReportableLoot(entry) then
            if entry.bonusResult == "none" then bonusEmpty = bonusEmpty + 1
            elseif entry.sourceType == "trash" then trash = trash + 1
            else boss = boss + 1 end
            if entry.bonusResult == "item" then bonusItems = bonusItems + 1 end
        end
    end
    return boss, bonusItems, bonusEmpty, trash
end

local function BuildReport(session)
    if not session then return L("No raid session recorded yet.") end
    ARC:ResolveSessionLoot(session)
    local ended = session.endedAt or WallTime()
    local _, uniqueKills, bossSeconds = SessionStats(session)
    local lines = {
        L("ARC RAID SESSION REPORT"),
        L("%s | difficulty %s | %s", session.instance or L("Unknown"), session.difficulty or "?", L(session.endedAt and "FINISHED" or "ACTIVE")),
        L("%s - %s | duration %s", DisplayTime(session.startedAt), session.endedAt and DisplayTime(session.endedAt) or L("ACTIVE"), FormatDuration(ended - (session.startedAt or ended))),
        L("Bosses killed: %d | pulls: %d | ready checks: %d", uniqueKills, #(session.pulls or {}), ReadyCheckCount(session)),
        L("Boss combat: %s | trash combat: %s", FormatDuration(bossSeconds), FormatDuration(TrashCombatSeconds(session))),
        "", L("PLAYERS"),
    }
    local members = {}
    for _, member in pairs(session.members or {}) do members[#members + 1] = member end
    table.sort(members, function(a, b) return (a.name or "") < (b.name or "") end)
    for _, member in ipairs(members) do
        local _, attendance, offline, inactive, inactivePct = MemberMetrics(session, member, ended)
        local deaths, bossDeaths, trashDeaths, otherDeaths, firstDeaths = DeathBreakdown(member)
        lines[#lines + 1] = L("%s | attendance %d%% | offline %s | trash idle %s%s | pulls %d | deaths %d (boss %d, trash %d, other %d, first %d)",
            member.name or member.fullName, attendance, FormatDuration(offline), FormatDuration(inactive), inactivePct and (" / " .. inactivePct .. "%") or " / -",
            member.pulls or 0, deaths, bossDeaths, trashDeaths, otherDeaths, firstDeaths)
        if session.metricsStartedAt then
            lines[#lines] = lines[#lines] .. " | " .. DeadDetail(session, member, ended) .. " | " .. ReadyDetail(member)
        end
        if (member.trashPacks or 0) > 0 then
            lines[#lines] = lines[#lines] .. " | " .. L("Missed packs: %d/%d", member.trashMissed or 0, member.trashPacks)
                .. " | " .. L("Direct: %d | Passive only: %d", member.trashDirect or 0, member.trashPassive or 0)
        end
        if (member.trashEligibleSeconds or 0) > 0 then
            lines[#lines] = lines[#lines] .. " | " .. L("Eligible trash time: %s", FormatDuration(member.trashEligibleSeconds))
            if member.trashLongestInactiveSeconds then
                lines[#lines] = lines[#lines] .. " | " .. L("Longest trash idle: %s", FormatDuration(member.trashLongestInactiveSeconds))
            end
        end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = L("BOSSES")
    if #(session.pulls or {}) == 0 then lines[#lines + 1] = L("No encounter events recorded.") end
    for index, pull in ipairs(session.pulls or {}) do
        local death = pull.firstDeath and L(" | first death %s @ %s", pull.firstDeath.name, FormatDuration(pull.firstDeath.at)) or ""
        local result = L(PullResult(pull))
        lines[#lines + 1] = string.format("%d. %s | %s | %s%s", index, pull.name or "Unknown", result, FormatDuration(PullDuration(pull)), death)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = L("LOOT")
    local bossLoot, bonusItems, bonusEmpty, trashLoot = LootCounts(session.loot)
    local grouped = GroupLoot(session)
    lines[#lines + 1] = L("Boss items: %d | bonus items: %d | empty bonus rolls: %d | trash epics: %d",
        bossLoot, bonusItems, bonusEmpty, trashLoot)
    local lootMembers = {}
    for key, member in pairs(session.members or {}) do lootMembers[#lootMembers + 1] = { key=key, member=member } end
    table.sort(lootMembers, function(a, b) return (a.member.name or a.key) < (b.member.name or b.key) end)
    for _, data in ipairs(lootMembers) do
        local key, member = data.key, data.member
        local playerLoot = grouped[key] or {}
        table.sort(playerLoot, function(a, b) return (a.at or 0) == (b.at or 0) and (a.id or 0) < (b.id or 0) or (a.at or 0) < (b.at or 0) end)
        if #playerLoot > 0 then
            lines[#lines + 1] = member.name or key
            for _, entry in ipairs(playerLoot) do
                local reward = entry.bonusResult == "none" and L("Bonus roll - no item") or
                    (entry.itemLink or entry.itemName or L("Item %s", tostring(entry.itemID or "?")))
                local tags = LootTags(entry)
                lines[#lines + 1] = string.format("  %s | %s | %s%s",
                    date and date("%H:%M", entry.at or 0) or tostring(entry.at or "?"), LootSource(entry), reward,
                    tags ~= "" and (" | " .. tags) or "")
            end
        end
    end
    lines[#lines + 1] = ""
    local settings = ARC:GetTrashSettings(session)
    if session.skipShortPacks then
        lines[#lines + 1] = L("Packs below %ds excluded from idle and missed counts.", settings.joinGrace)
        if session.sharedActivity then lines[#lines + 1] = L("Includes observations from other ARC clients.") end
    end
    if session.metricsStartedAt and session.metricsStartedAt > session.startedAt then
        lines[#lines + 1] = L("Death time and failed checks tracked since %s.", DisplayTime(session.metricsStartedAt))
    end
    lines[#lines + 1] = L("Trash idle: %ds to join, %ds between personal actions, %ds recovery after revival. Pet-only activity never credits its owner.",
        settings.joinGrace, settings.activeGap, settings.reviveGrace)
    return table.concat(lines, "\n")
end

function ARC:GetSessionReportText(session)
    return BuildReport(session or self:GetReportSession())
end

local REPORT_WIDTH, REPORT_HEIGHT = 796, 616
local TABLE_WIDTH, ROW_HEIGHT = REPORT_WIDTH - 52, 25
local TABLE_TOP, HEADING_HEIGHT = 166, 32

local function Columns(list)
    local x = 0
    for _,col in ipairs(list) do
        col.x = x
        x = x + col.width
    end
    return list
end

local PLAYER_COLUMNS = Columns({
    { key="name", label="Player", width=122 },
    { key="attendance", label="Attendance", width=96 },
    { key="offline", label="Offline", width=78 },
    { key="inactivePct", label="Trash idle", width=140 },
    { key="missed", label="Missed", width=75 },
    { key="pulls", label="Pulls", width=52 },
    { key="deaths", label="Deaths", width=99 },
    { key="failed", label="RC fails", width=82 },
})

local BOSS_COLUMNS = Columns({
    { label="Boss", width=242 }, { label="Attempts", width=88 },
    { label="Result", width=110 }, { label="Combat time", width=112 },
    { label="First deaths", width=192 },
})

local LOOT_COLUMNS = Columns({
    { label="Player", width=234 }, { label="Boss items", width=126 },
    { label="Of which bonus", width=138 }, { label="Empty rolls", width=120 },
    { label="Trash epics", width=126 },
})


local function SetCell(cell, text, r, g, b)
    cell:SetText(text or "")
    cell:SetTextColor(r or 0.9, g or 0.9, b or 0.9)
end

local function CreateCells(frame, row, columns)
    row.cells = {}
    row:SetSize(TABLE_WIDTH,ROW_HEIGHT)
    row.bg = I.UI.Band(row,1,1,1,1)
    row.bg:SetAllPoints()
    I.UI.HoverRow(row)
    for index, column in ipairs(columns) do
        local cell = I.UI.Label(frame,row,11,index==1 and "LEFT" or "CENTER")
        cell:SetPoint("LEFT",row,"LEFT",column.x+4,0)
        cell:SetWidth(column.width-8)
        row.cells[index] = cell
    end
end

local function PlaceRow(row, index, detail, expanded)
    if row.arcIndex ~= index then
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",0,-((index-1)*ROW_HEIGHT))
        row.arcIndex = index
    end
    if detail then row.bg:SetVertexColor(0.28,0.54,0.68,0.11)
    elseif expanded then row.bg:SetVertexColor(0.22,0.72,0.65,0.22)
    else row.bg:SetVertexColor(1,1,1,index%2==0 and 0.055 or 0.015) end
end

-- Headers are siblings of their scroll frames and stay visible on long raids.
local function EnsureHeader(frame, kind, columns)
    local key = kind .. "Header"
    local header = frame[key]
    if not header then
        header = CreateFrame("Frame", nil, frame)
        header:SetSize(TABLE_WIDTH,HEADING_HEIGHT)
        header:SetPoint("TOPLEFT",18,-TABLE_TOP)
        header.bg = I.UI.Band(header,0.18,0.27,0.32,0.66)
        header.bg:SetAllPoints()
        header.buttons = {}
        for index, column in ipairs(columns) do
            local button = CreateFrame("Button",nil,header)
            button:SetPoint("TOPLEFT",column.x,0)
            button:SetSize(column.width,HEADING_HEIGHT)
            local label = I.UI.Label(frame,button,11,index==1 and "LEFT" or "CENTER")
            label:SetPoint("TOPLEFT",4,0)
            label:SetPoint("BOTTOMRIGHT",-4,0)
            label:SetWordWrap(true)
            I.UI.Color(label,"muted")
            button.label = label
            if column.key then
                local sortKey = column.key
                button:SetScript("OnClick",function()
                    if frame.playerSort == sortKey then frame.playerSortDesc = not frame.playerSortDesc
                    else frame.playerSort,frame.playerSortDesc = sortKey,sortKey ~= "name" end
                    frame.playersScroll:SetVerticalScroll(0)
                    ARC:RefreshSessionReport()
                end)
            else button:EnableMouse(false) end
            header.buttons[index] = button
        end
        frame[key] = header
    end
    for index,button in ipairs(header.buttons) do
        local column = columns[index]
        if column.key then
            I.UI.SortHeader(button,L(column.label),column.key==(frame.playerSort or "name"),frame.playerSortDesc)
        else button.label:SetText(L(column.label)) end
    end
    header:Show()
end

local function CellHover(row, button, show)
    button:SetScript("OnEnter", function(self)
        row.highlight:Show()
        show(self)
    end)
    local function Leave(self)
        row.highlight:Hide()
        I.UI.HideTooltip(self)
    end
    button:SetScript("OnLeave",Leave)
    button:SetScript("OnHide",Leave)
end


local function EnsurePlayerRow(frame, index)
    frame.playerRows = frame.playerRows or {}
    local row = frame.playerRows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, frame.playersChild)
    CreateCells(frame,row,PLAYER_COLUMNS)
    PlaceRow(row,index)
    local idleHover = CreateFrame("Frame", nil, row)
    idleHover:SetPoint("TOPLEFT", row, "TOPLEFT", PLAYER_COLUMNS[4].x, 0)
    idleHover:SetSize(PLAYER_COLUMNS[4].width + PLAYER_COLUMNS[5].width, ROW_HEIGHT)
    idleHover:EnableMouse(true)
    CellHover(row,idleHover,function(self)
        local member = row.member
        if not member then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(member.name or member.fullName or L("Player"), 1, 1, 1)
        GameTooltip:AddLine(L("Eligible trash time: %s", FormatDuration(member.trashEligibleSeconds or 0)), 0.9, 0.9, 0.9)
        GameTooltip:AddLine(L("Longest trash idle: %s", FormatDuration(member.trashLongestInactiveSeconds or 0)), 0.8, 0.8, 0.8)
        if (member.trashPacks or 0) > 0 then
            GameTooltip:AddLine(L("Missed packs: %d/%d", member.trashMissed or 0, member.trashPacks), 1, 0.82, 0.25)
            GameTooltip:AddLine(L("Direct: %d | Passive only: %d", member.trashDirect or 0, member.trashPassive or 0), 0.9, 0.9, 0.9)
        else
            GameTooltip:AddLine(L("No eligible packs recorded."), 0.8, 0.8, 0.8)
        end
        GameTooltip:AddLine(L("Only full packs with at least %ds to participate.", row.joinGrace), 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    row.idleHover = idleHover
    local deathHover = CreateFrame("Frame", nil, row)
    deathHover:SetPoint("TOPLEFT", row, "TOPLEFT", PLAYER_COLUMNS[7].x, 0)
    deathHover:SetSize(PLAYER_COLUMNS[7].width, ROW_HEIGHT)
    deathHover:EnableMouse(true)
    CellHover(row,deathHover,function(self)
        local member = self.owner.member
        if not member then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        local deaths, bossDeaths, trashDeaths, otherDeaths, firstDeaths = DeathBreakdown(member)
        GameTooltip:AddLine(member.name or member.fullName or L("Player"), 1, 1, 1)
        GameTooltip:AddLine(L("Deaths: %d", deaths), 0.9, 0.9, 0.9)
        GameTooltip:AddLine(L("Boss: %d", bossDeaths), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(L("Trash: %d", trashDeaths), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(L("Other / unknown: %d", otherDeaths), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(L("First deaths: %d", firstDeaths), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(DeadDetail(row.session, member, row.session.endedAt or WallTime()), 0.9, 0.9, 0.9)
        GameTooltip:AddLine(L("Includes ghost time until revival. Offline time is separate."), 0.75, 0.75, 0.75)
        GameTooltip:Show()
    end)
    deathHover.owner = row
    row.deathHover = deathHover
    local readyHover = CreateFrame("Frame", nil, row)
    readyHover:SetPoint("TOPLEFT", row, "TOPLEFT", PLAYER_COLUMNS[8].x, 0)
    readyHover:SetSize(PLAYER_COLUMNS[8].width, ROW_HEIGHT)
    readyHover:EnableMouse(true)
    CellHover(row,readyHover,function(self)
        if not row.member then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(row.member.name or L("Player"), 1, 1, 1)
        GameTooltip:AddLine(ReadyDetail(row.member), 0.9, 0.9, 0.9)
        GameTooltip:Show()
    end)
    row.readyHover = readyHover
    frame.playerRows[index] = row
    return row
end

local function PlayerValues(session, member, ended)
    local _, attendance, offline, inactive, inactivePct = MemberMetrics(session, member, ended)
    local deaths, boss, trash, other, first = DeathBreakdown(member)
    local dead, deadBoss, deadTrash, deadOther = DeadTimes(session, member, ended)
    return {
        name = member.name or member.fullName or "?", attendance = attendance,
        offline = offline, inactive = inactive, inactivePct = inactivePct or -1,
        missed = (member.trashPacks or 0) > 0 and (member.trashMissed or 0) or -1,
        pulls = member.pulls or 0, deaths = deaths, boss = boss, trash = trash, other = other, first = first,
        dead = dead, deadBoss = deadBoss, deadTrash = deadTrash, deadOther = deadOther,
        failed = (member.readyAttempts or 0) > 0 and FailedChecks(member) or -1,
    }
end

-- The Players tab and chat preview share the same sort, snapshot and totals.
function ARC:GetSessionPlayerRows(session, sortKey, descending)
    sortKey = sortKey or "name"
    local ended = session.endedAt or WallTime()
    local rows = {}
    for key, member in pairs(session.members or {}) do
        rows[#rows + 1] = { key=key, member=member, values=PlayerValues(session, member, ended) }
    end
    table.sort(rows, function(a, b)
        local av, bv = a.values[sortKey], b.values[sortKey]
        if av == bv and a.values.name == b.values.name then return a.key < b.key end
        if av == bv then return a.values.name < b.values.name end
        if av == -1 or bv == -1 then return bv == -1 end
        if descending then return av > bv end
        return av < bv
    end)
    return rows
end

local function RenderPlayers(frame, session)
    EnsureHeader(frame,"players",PLAYER_COLUMNS)
    local rows = ARC:GetSessionPlayerRows(session,frame.playerSort,frame.playerSortDesc)
    for index, data in ipairs(rows) do
        local row = EnsurePlayerRow(frame, index)
        if row.member ~= data.member then
            I.UI.HideTooltip(row.idleHover)
            I.UI.HideTooltip(row.deathHover)
            I.UI.HideTooltip(row.readyHover)
        end
        row.member, row.session = data.member, session
        row.joinGrace = ARC:GetTrashSettings(session).joinGrace
        local v, classColor = data.values, data.member.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[data.member.class]
        SetCell(row.cells[1], v.name, classColor and classColor.r or 1, classColor and classColor.g or 1, classColor and classColor.b or 1)
        SetCell(row.cells[2], v.attendance .. "%")
        SetCell(row.cells[3], FormatDuration(v.offline))
        local idle = v.inactivePct >= 0 and (FormatDuration(v.inactive) .. "  " .. v.inactivePct .. "%")
            or v.inactive > 0 and (FormatDuration(v.inactive) .. "  -") or "-"
        row.cells[4]:SetText(idle)
        I.UI.Color(row.cells[4],I.UI.IdleTone(v.inactivePct))
        if v.missed < 0 then SetCell(row.cells[5], "-")
        else
            local highlight = data.member.trashPacks >= 3 and v.missed > 0
            SetCell(row.cells[5], v.missed .. "/" .. data.member.trashPacks, 1,
                highlight and 0.75 or 1, highlight and 0.25 or 1)
        end
        SetCell(row.cells[6], tostring(v.pulls))
        SetCell(row.cells[7], tostring(v.deaths) .. (v.dead and ("  " .. Clock(v.dead)) or ""))
        row.cells[8]:SetText(v.failed < 0 and "-" or (v.failed .. "/" .. data.member.readyAttempts))
        I.UI.Color(row.cells[8],v.failed < 0 and "muted" or v.failed > 0 and "warn" or "normal")
        row:Show()
    end
    for index = #rows + 1, #(frame.playerRows or {}) do frame.playerRows[index]:Hide() end
    frame.playersChild:SetHeight(math.max(1, #rows * ROW_HEIGHT))
end

local function AggregateBosses(session)
    local bosses, order = {}, {}
    for index, pull in ipairs(session.pulls or {}) do
        local key = BossKey(pull, index)
        local boss = bosses[key]
        if not boss then
            boss = { key=key, name=pull.name or "Unknown", pulls={}, attempts=0, kills=0, duration=0, firstDeaths={} }
            bosses[key], order[#order + 1] = boss, key
        end
        boss.attempts = boss.attempts + 1
        boss.duration = boss.duration + PullDuration(pull)
        if pull.success then boss.kills = boss.kills + 1 end
        if pull.firstDeath and pull.firstDeath.name then
            boss.firstDeaths[pull.firstDeath.name] = (boss.firstDeaths[pull.firstDeath.name] or 0) + 1
        end
        boss.pulls[#boss.pulls + 1] = pull
    end
    local result = {}
    for _, key in ipairs(order) do result[#result + 1] = bosses[key] end
    return result
end

local function FirstDeathSummary(counts)
    local values = {}
    for name, count in pairs(counts or {}) do values[#values + 1] = { name=name, count=count } end
    table.sort(values, function(a, b) return a.count == b.count and a.name < b.name or a.count > b.count end)
    local text = {}
    for index = 1, math.min(2, #values) do
        text[#text + 1] = values[index].name .. (values[index].count > 1 and (" x" .. values[index].count) or "")
    end
    return #text > 0 and table.concat(text, ", ") or "-"
end

local function EnsureBossRow(frame, index)
    frame.bossRows = frame.bossRows or {}
    local row = frame.bossRows[index]
    if row then return row end
    row = CreateFrame("Button", nil, frame.bossesChild)
    CreateCells(frame,row,BOSS_COLUMNS)
    row:SetScript("OnClick", function(self)
        if not self.bossKey then return end
        if frame.expandedBoss == self.bossKey then frame.expandedBoss = nil
        else frame.expandedBoss = self.bossKey end
        ARC:RefreshSessionReport()
    end)
    frame.bossRows[index] = row
    return row
end

local function RenderBosses(frame, session)
    EnsureHeader(frame, "bosses", BOSS_COLUMNS)
    local line = 0
    for _, boss in ipairs(AggregateBosses(session)) do
        line = line + 1
        local row = EnsureBossRow(frame, line)
        row.bossKey = boss.key
        PlaceRow(row,line,false,frame.expandedBoss==boss.key)
        SetCell(row.cells[1], (frame.expandedBoss == boss.key and "- " or "+ ") .. boss.name)
        SetCell(row.cells[2], tostring(boss.attempts))
        SetCell(row.cells[3], L(boss.kills > 0 and "KILL" or "PROGRESS"), boss.kills > 0 and 0.25 or 1, boss.kills > 0 and 1 or 0.82, boss.kills > 0 and 0.25 or 0.15)
        SetCell(row.cells[4], FormatDuration(boss.duration))
        SetCell(row.cells[5], FirstDeathSummary(boss.firstDeaths))
        row:Show()
        if frame.expandedBoss == boss.key then
            for attempt, pull in ipairs(boss.pulls) do
                line = line + 1
                local detail = EnsureBossRow(frame, line)
                detail.bossKey = nil
                PlaceRow(detail,line,true)
                SetCell(detail.cells[1], "    #" .. attempt)
                SetCell(detail.cells[2], "")
                local result = PullResult(pull,"STOPPED")
                SetCell(detail.cells[3], L(result))
                I.UI.Color(detail.cells[3],result=="KILL" and "good" or result=="WIPE" and "bad"
                    or result=="IN PROGRESS" and "warn" or "muted")
                SetCell(detail.cells[4], FormatDuration(PullDuration(pull)))
                local death = pull.firstDeath and (pull.firstDeath.name .. " @ " .. FormatDuration(pull.firstDeath.at)) or "-"
                SetCell(detail.cells[5], death)
                detail:Show()
            end
        end
    end
    for index = line + 1, #(frame.bossRows or {}) do frame.bossRows[index]:Hide() end
    frame.bossesChild:SetHeight(math.max(1, line * ROW_HEIGHT))
end

local function EnsureLootRow(frame, index)
    frame.lootRows = frame.lootRows or {}
    local row = frame.lootRows[index]
    if row then return row end
    row = CreateFrame("Button", nil, frame.lootChild)
    CreateCells(frame,row,LOOT_COLUMNS)

    row.detailSource = I.UI.Label(frame,row,11)
    row.detailSource:SetPoint("LEFT", row, "LEFT", 16, 0)
    row.detailSource:SetWidth(174)
    row.detailSource:SetJustifyH("LEFT")
    row.itemButton = CreateFrame("Button", nil, row)
    row.itemButton:SetPoint("LEFT", row, "LEFT", 194, 0)
    row.itemButton:SetSize(20, 20)
    row.itemButton:EnableMouse(true)
    row.itemTexture = row.itemButton:CreateTexture(nil, "ARTWORK")
    row.itemTexture:SetAllPoints()
    row.itemTexture:SetDrawLayer("ARTWORK", 7)
    row.itemTexture:SetAlpha(1)
    row.detailName = I.UI.Label(frame,row,11)
    row.detailName:SetPoint("LEFT", row, "LEFT", 220, 0)
    row.detailName:SetWidth(332)
    row.detailName:SetJustifyH("LEFT")
    row.detailTags = I.UI.Label(frame,row,11)
    row.detailTags:SetPoint("LEFT", row, "LEFT", 558, 0)
    row.detailTags:SetWidth(180)
    row.detailTags:SetJustifyH("LEFT")
    row.itemButton:SetScript("OnEnter", function(self)
        if not self.itemLink then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
        if not ok then GameTooltip:AddLine(L("Item tooltip unavailable."), 1, 0.78, 0.2) end
        GameTooltip:Show()
    end)
    row.itemButton:SetScript("OnLeave", I.UI.HideTooltip)
    row.itemButton:SetScript("OnHide", I.UI.HideTooltip)
    row.itemButton:SetScript("OnClick", function(self)
        if self.itemLink and IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink then
            pcall(ChatEdit_InsertLink, self.itemLink)
        end
    end)
    row:SetScript("OnClick", function(self)
        if not self.playerKey then return end
        if frame.expandedLootPlayer == self.playerKey then frame.expandedLootPlayer = nil
        else frame.expandedLootPlayer = self.playerKey end
        ARC:RefreshSessionReport()
    end)
    frame.lootRows[index] = row
    return row
end

local function SetLootRowMode(row, detail)
    for _, cell in ipairs(row.cells or {}) do I.SetFrameShown(cell, not detail) end
    I.SetFrameShown(row.detailSource, detail)
    I.SetFrameShown(row.itemButton, detail)
    I.SetFrameShown(row.detailName, detail)
    I.SetFrameShown(row.detailTags, detail)
    if not detail then
        row.itemButton.itemLink = nil
        if GameTooltip.IsOwned and GameTooltip:IsOwned(row.itemButton) then GameTooltip:Hide() end
    end
end

local function LootItemName(entry)
    return entry.itemName or (entry.itemLink and entry.itemLink:match("|h%[(.-)%]|h")) or
        (entry.itemID and ("Item " .. entry.itemID)) or L("Bonus roll - no item")
end

local function LootItemColor(entry)
    if type(GetItemQualityColor) == "function" and entry.quality then
        local ok, r, g, b = pcall(GetItemQualityColor, entry.quality)
        if ok and r then return r, g, b end
    end
    if entry.quality == 5 then return 1, 0.5, 0 end
    if entry.quality == 4 then return 0.64, 0.21, 0.93 end
    return 0.9, 0.9, 0.9
end

local function RenderLoot(frame, session)
    EnsureHeader(frame, "loot", LOOT_COLUMNS)
    local grouped = GroupLoot(session)
    local members = {}
    for key, member in pairs(session.members or {}) do members[#members + 1] = { key=key, member=member } end
    table.sort(members, function(a, b) return (a.member.name or a.key) < (b.member.name or b.key) end)
    local line = 0
    for _, data in ipairs(members) do
        local playerLoot = grouped[data.key] or {}
        table.sort(playerLoot, function(a, b)
            if (a.at or 0) == (b.at or 0) then return (a.id or 0) < (b.id or 0) end
            return (a.at or 0) < (b.at or 0)
        end)
        line = line + 1
        local row = EnsureLootRow(frame, line)
        SetLootRowMode(row, false)
        row.playerKey = #playerLoot > 0 and data.key or nil
        PlaceRow(row,line,false,frame.expandedLootPlayer==data.key)
        local classColor = data.member.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[data.member.class]
        SetCell(row.cells[1], (#playerLoot == 0 and "   " or frame.expandedLootPlayer == data.key and "- " or "+ ") ..
            (data.member.name or data.key), classColor and classColor.r or 1,
            classColor and classColor.g or 1, classColor and classColor.b or 1)
        local boss, bonusItems, bonusEmpty, trash = LootCounts(playerLoot)
        SetCell(row.cells[2], tostring(boss))
        SetCell(row.cells[3], tostring(bonusItems))
        SetCell(row.cells[4], tostring(bonusEmpty))
        SetCell(row.cells[5], tostring(trash))
        row:Show()

        if frame.expandedLootPlayer == data.key then
            for _, entry in ipairs(playerLoot) do
                line = line + 1
                local detail = EnsureLootRow(frame, line)
                SetLootRowMode(detail, true)
                detail.playerKey = nil
                PlaceRow(detail,line,true)
                local timeText = date and date("%H:%M", entry.at or 0) or "?"
                SetCell(detail.detailSource, timeText .. "  " .. LootSource(entry), 0.72, 0.82, 1)
                if detail.itemButton.itemLink ~= entry.itemLink then I.UI.HideTooltip(detail.itemButton) end
                detail.itemButton.itemLink = entry.itemLink
                detail.itemTexture:SetTexture(entry.texture or (entry.itemLink and
                    "Interface\\Icons\\INV_Misc_QuestionMark" or "Interface\\Icons\\INV_Misc_Coin_01"))
                local r, g, b = LootItemColor(entry)
                local name = LootItemName(entry) .. ((entry.quantity or 1) > 1 and (" x" .. entry.quantity) or "")
                SetCell(detail.detailName, name, r, g, b)
                local tags = LootTags(entry)
                if entry.metadataPending then tags = (tags ~= "" and tags .. " / " or "") .. L("Loading") end
                SetCell(detail.detailTags, tags, 1, 0.82, 0.2)
                detail:Show()
            end
        end
    end
    for index = line + 1, #(frame.lootRows or {}) do
        SetLootRowMode(frame.lootRows[index], false)
        frame.lootRows[index]:Hide()
    end
    frame.lootChild:SetHeight(math.max(1, line * ROW_HEIGHT))
end

local METRICS = {"Duration","Bosses killed","Pulls","Ready checks","Boss time","Trash time"}
local TAB_HINTS = {
    players="Click a column to sort. Hover trash, deaths or RC for details.",
    bosses="Click a boss to see each attempt.",
    loot="Expand a player. Hover an item or Shift-click its icon.",
    chat="Review the destination and preview before sending.",
}

local function BuildSessionFrame()
    local UI = I.UI
    local frame = CreateFrame("Frame", "ARCSessionReportFrame", UIParent)
    frame:SetSize(REPORT_WIDTH,REPORT_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames,frame:GetName()) end
    local title = UI.Title(frame)
    title:SetWidth(370)
    title:SetText(L("ARC - Raid Session Report"))
    frame.closeButton = CreateFrame("Button",nil,frame,"UIPanelCloseButton")
    frame.closeButton:SetPoint("TOPRIGHT",-4,-4)
    frame.closeButton:SetScript("OnClick",function() frame:Hide() end)

    frame.summary = UI.Label(frame,frame,13)
    frame.summary:SetPoint("TOPLEFT",18,-48)
    frame.summary:SetWidth(594)
    UI.Color(frame.summary,"normal")
    frame.dates = UI.Label(frame,frame,11)
    frame.dates:SetPoint("TOPLEFT",18,-68)
    frame.dates:SetWidth(594)
    UI.Color(frame.dates,"muted")
    frame.sessionState = UI.Label(frame,frame,12,"RIGHT")
    frame.sessionState:SetPoint("TOPRIGHT",-18,-53)
    frame.sessionState:SetWidth(157)
    frame.metrics = {}
    local strip = UI.Strip(frame,88,42)
    local slot = (REPORT_WIDTH-28)/#METRICS
    for i=1,#METRICS do
        local label = UI.Label(frame,frame,11,"CENTER")
        label:SetPoint("TOPLEFT",14+slot*(i-1),-92)
        label:SetWidth(slot)
        UI.Color(label,"muted")
        local value = UI.Label(frame,frame,13,"CENTER")
        value:SetPoint("TOPLEFT",14+slot*(i-1),-109)
        value:SetWidth(slot)
        UI.Color(value,i==2 and "good" or "normal")
        frame.metrics[i] = {label=label,value=value}
        if i>1 then
            local divider = UI.Band(frame,0.56,0.72,0.78,0.17)
            divider:SetPoint("TOPLEFT",strip,"TOPLEFT",2+slot*(i-1),-7)
            divider:SetSize(1,28)
        end
    end
    frame.empty = UI.Label(frame,frame,13,"CENTER")
    frame.empty:SetPoint("CENTER",0,-36)
    frame.empty:SetWidth(660)
    frame.empty:SetWordWrap(true)
    UI.Color(frame.empty,"muted")
    frame.hint = UI.Label(frame,frame,11,"CENTER")
    frame.hint:SetPoint("BOTTOM",0,6)
    frame.hint:SetSize(390,40)
    frame.hint:SetWordWrap(true)
    UI.Color(frame.hint,"muted")
    local rule = UI.Band(frame,0.36,0.49,0.53,0.42)
    rule:SetPoint("BOTTOMLEFT",14,48)
    rule:SetPoint("BOTTOMRIGHT",-14,48)
    rule:SetHeight(1)
    frame.tableTop = TABLE_TOP

    local function CreateTableScroll(name)
        local scroll = CreateFrame("ScrollFrame", name, frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT",18,-(TABLE_TOP+HEADING_HEIGHT+1))
        scroll:SetPoint("BOTTOMRIGHT", -34, 52)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(TABLE_WIDTH, 1)
        scroll:SetScrollChild(child)
        return scroll, child
    end
    frame.playersScroll, frame.playersChild = CreateTableScroll("ARCSessionPlayersScroll")
    frame.bossesScroll, frame.bossesChild = CreateTableScroll("ARCSessionBossesScroll")
    frame.lootScroll, frame.lootChild = CreateTableScroll("ARCSessionLootScroll")
    local scroll = CreateFrame("ScrollFrame", "ARCSessionExportScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -TABLE_TOP)
    scroll:SetPoint("BOTTOMRIGHT", -34, 52)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetWidth(TABLE_WIDTH)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    scroll:SetScrollChild(edit)
    frame.text = edit
    -- MoP 5.4.8 EditBox has no GetStringHeight method. Measure the report
    -- through a transparent FontString instead; it uses the same width/font
    -- and keeps the EditBox tall enough for the scroll frame.
    local measure = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    measure:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -TABLE_TOP)
    measure:SetWidth(TABLE_WIDTH)
    measure:SetJustifyH("LEFT")
    measure:SetWordWrap(true)
    measure:SetAlpha(0)
    frame.textMeasure = measure

    frame.activeTab = "players"
    frame.playerSort,frame.playerSortDesc = "name",false
    frame.tabs = {}
    local function AddTab(key, label, anchor, x)
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(106,25)
        button.indicator = UI.Indicator(button)
        if anchor then button:SetPoint("LEFT", anchor, "RIGHT", x or 6, 0)
        else button:SetPoint("TOPLEFT",18,-136) end
        button:SetText(L(label))
        button.localeLabel = label
        button:SetScript("OnClick",function()
            if frame.activeTab == key then return end
            edit:ClearFocus()
            frame.activeTab = key
            ARC:RefreshSessionReport()
        end)
        frame.tabs[key] = button
        return button
    end
    local playersTab = AddTab("players", "Players")
    local bossesTab = AddTab("bosses", "Bosses", playersTab, 6)
    local lootTab = AddTab("loot", "Loot", bossesTab, 6)
    local exportTab = AddTab("export", "Export", lootTab, 6)

    frame.toggle = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.toggle:SetSize(175,24)
    frame.toggle:SetPoint("BOTTOMLEFT",18,13)
    frame.toggle:SetScript("OnClick", function()
        if ARC:IsSessionActive() and frame.selectedSession ~= ARC.activeSession then
            ARC:RefreshSessionReport(ARC.activeSession)
            return
        end
        if ARC:IsSessionActive() then ARC:EndRaidSession() else ARC:StartRaidSession() end
        ARC:RefreshSessionReport(ARC:GetReportSession(0))
    end)
    frame.select = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.select:SetSize(232,24)
    frame.select:SetPoint("LEFT", frame.toggle, "RIGHT", 10, 0)
    frame.select:SetText(L("Select All for Copy"))
    frame.select:SetScript("OnClick", function() edit:SetFocus(); edit:HighlightText() end)
    frame.previous = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.previous:SetSize(128,24)
    frame.previous:SetPoint("TOPRIGHT",-250,-9)
    frame.previous:SetText(L("Previous"))
    frame.previous:SetScript("OnClick", function()
        local nextOffset = (frame.historyOffset or 0) + 1
        local older = ARC:GetReportSession(nextOffset)
        if older then ARC:RefreshSessionReport(older) end
    end)
    frame.next = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.next:SetSize(95,24)
    frame.next:SetPoint("LEFT", frame.previous, "RIGHT", 8, 0)
    frame.next:SetText(L("Next"))
    frame.next:SetScript("OnClick", function()
        ARC:RefreshSessionReport(ARC:GetReportSession(math.max(0, (frame.historyOffset or 0) - 1)))
    end)
    frame.refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.refresh:SetSize(94,24)
    frame.refresh:SetPoint("LEFT", frame.next, "RIGHT", 8, 0)
    frame.refresh:SetText(L("Refresh"))
    frame.refresh:SetScript("OnClick", function() ARC:RefreshSessionReport() end)
    frame.delete = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.delete:SetSize(155,24)
    frame.delete:SetPoint("BOTTOMRIGHT",-18,13)
    UI.Indicator(frame.delete,"bad")
    frame.delete:SetText(L("Delete Report"))
    frame.delete:SetScript("OnClick", function()
        ARC:RequestDeleteRaidSession(frame.selectedSession)
    end)
    frame.scroll = scroll
    frame.scrolls = { frame.playersScroll, frame.bossesScroll, frame.lootScroll, scroll }
    frame.buttons = { frame.toggle, frame.select, frame.previous, frame.next, frame.refresh, frame.delete,
        playersTab, bossesTab, lootTab, exportTab }
    if ARC.CreateSessionChat then
        local chatTab = AddTab("chat", "Chat", exportTab, 6)
        frame.buttons[#frame.buttons+1] = chatTab
        ARC:CreateSessionChat(frame)
    end
    for _,button in ipairs(frame.buttons) do
        UI.Font(frame,button:GetFontString(),11)
    end
    frame.historyOffset = 0
    frame:HookScript("OnHide", function()
        edit:ClearFocus()
        ARC.pendingDeleteSession = nil
        if frame.chat then frame.chat:Hide() end
        if StaticPopup_Hide then StaticPopup_Hide("ARC_DELETE_SESSION_REPORT") end
    end)
    if ARC.RegisterLocaleRefresh then ARC:RegisterLocaleRefresh(frame, function()
        title:SetText(L("ARC - Raid Session Report"))
        frame.select:SetText(L("Select All for Copy"))
        frame.previous:SetText(L("Previous"))
        frame.next:SetText(L("Next"))
        frame.refresh:SetText(L("Refresh"))
        frame.delete:SetText(L("Delete Report"))
        for _, button in pairs(frame.tabs) do button:SetText(L(button.localeLabel)) end
    end) end
    frame:Hide()
    return frame
end

local function SkinSessionFrame(frame)
    if not frame or frame.arcSkinned or not (IsAddOnLoaded and IsAddOnLoaded("ElvUI")) or not ElvUI or not ElvUI[1] then return end
    local E = ElvUI[1]
    if not frame.SetTemplate or not pcall(frame.SetTemplate, frame, "Transparent") then return end
    frame.arcSkinned = true
    I.UI.SkinFonts(frame,E)
    local S
    if E.GetModule then
        local ok, skins = pcall(E.GetModule, E, "Skins")
        if ok then S = skins end
    end
    for _, button in ipairs(frame.buttons or {}) do
        if S and S.HandleButton then pcall(S.HandleButton, S, button) end
    end
    if S and S.HandleCloseButton then pcall(S.HandleCloseButton, S, frame.closeButton) end
    if frame.chat and S then
        if S.HandleEditBox then pcall(S.HandleEditBox, S, frame.chat.recipient) end
        if S.HandleCheckBox then
            for _, check in pairs(frame.chat.checks) do pcall(S.HandleCheckBox, S, check) end
        end
    end
    if S and S.HandleScrollBar then
        for _, scroll in ipairs(frame.scrolls or {}) do
            local bar = scroll:GetName() and _G[scroll:GetName() .. "ScrollBar"]
            if bar then pcall(S.HandleScrollBar, S, bar) end
        end
    end
end

function ARC:TrySkinSessionUI()
    if self.sessionFrame then SkinSessionFrame(self.sessionFrame) end
    if self.sharedReportFrame then SkinSessionFrame(self.sharedReportFrame) end
end

local function RenderExport(frame, selected)
    local reportText = ARC:GetSessionReportText(selected)
    frame.text:SetText(reportText)
    frame.text:SetCursorPosition(0)
    local measuredHeight = 0
    if frame.textMeasure then
        frame.textMeasure:SetText(reportText)
        if frame.textMeasure.GetStringHeight then
            local ok, height = pcall(frame.textMeasure.GetStringHeight, frame.textMeasure)
            if ok and type(height) == "number" then measuredHeight = height end
        end
    end
    frame.text:SetHeight(math.max(450, measuredHeight + 20))
end

function ARC:RefreshSessionReport(session, automatic, lootChanged)
    local frame = self.sessionFrame
    if not frame or not frame:IsShown() then return end
    if lootChanged then
        frame.lootDirty = true
        return -- coalesce awards in the tracker tick
    end
    local tab = frame.activeTab or "players"
    local selected = session or frame.selectedSession
    local position, total = ReportPosition(selected)
    if position == 0 then
        selected = self:GetReportSession(frame.historyOffset) or self:GetReportSession(0)
        position, total = ReportPosition(selected)
    end
    frame.historyOffset = math.max(0, position - 1)
    local changed = frame.selectedSession ~= selected
    if changed then
        self.pendingDeleteSession = nil
        if StaticPopup_Hide then StaticPopup_Hide("ARC_DELETE_SESSION_REPORT") end
        frame.selectedSession, frame.expandedBoss, frame.expandedLootPlayer = selected, nil, nil
        for _, scroll in ipairs(frame.scrolls) do scroll:SetVerticalScroll(0) end
    end
    local justEnded = selected and selected.endedAt and frame.wasActive
    if tab == "export" and (changed or not automatic or
        (justEnded and not (frame.text.HasFocus and frame.text:HasFocus()))) then
        RenderExport(frame, selected)
    end
    frame.wasActive = selected and not selected.endedAt
    local values,empty
    if selected then
        local ended = selected.endedAt or WallTime()
        local _,uniqueKills,bossSeconds = SessionStats(selected)
        local difficulty = selected.difficulty
        local mode = difficulty and difficulty~=0 and ARC.RAID_DIFFICULTIES[difficulty]
        frame.summary:SetText(L("Session %d / %d",position,total).."  ·  "..(selected.instance or L("Unknown"))..
            (mode and ("  ·  "..L(mode)) or difficulty and difficulty~=0 and ("  ·  "..tostring(difficulty)) or ""))
        frame.dates:SetText(DisplayTime(selected.startedAt).."  -  "..(selected.endedAt and DisplayTime(selected.endedAt) or L("now")))
        frame.sessionState:SetText(L(selected.endedAt and "FINISHED" or "ACTIVE"))
        I.UI.Color(frame.sessionState,selected.endedAt and "muted" or "good")
        values = {FormatDuration(ended-(selected.startedAt or ended)),uniqueKills,#selected.pulls,
            ReadyCheckCount(selected),FormatDuration(bossSeconds),FormatDuration(TrashCombatSeconds(selected))}
        if tab=="players" then
            RenderPlayers(frame,selected)
            if not next(selected.members) then empty="No players in this report." end
        elseif tab=="bosses" then
            RenderBosses(frame,selected)
            if #selected.pulls==0 then empty="No encounter events recorded." end
        elseif tab=="loot" then
            if changed or not automatic or frame.lootDirty then
                if changed or not automatic then self:ResolveSessionLoot(selected) end
                RenderLoot(frame,selected)
                frame.lootDirty = nil
            end
            if not next(selected.members) then empty="No players in this report." end
        end
    else
        frame.summary:SetText(L("No raid session recorded yet."))
        frame.dates:SetText("")
        frame.sessionState:SetText("")
        empty="Join a raid instance or start a session in a group."
    end
    for i,metric in ipairs(frame.metrics) do
        metric.label:SetText(L(METRICS[i]))
        metric.value:SetText(values and tostring(values[i]) or "-")
    end
    frame.empty:SetText(empty and L(empty) or "")
    I.SetFrameShown(frame.empty,empty)
    for _,kind in ipairs({"players","bosses","loot"}) do
        local visible = selected and tab==kind
        I.SetFrameShown(frame[kind.."Scroll"],visible)
        local header = frame[kind.."Header"]
        if header then I.SetFrameShown(header,visible) end
    end
    I.SetFrameShown(frame.scroll, selected and tab=="export")
    I.SetFrameShown(frame.select, selected and tab=="export")
    if frame.chat then
        I.SetFrameShown(frame.chat,selected and tab=="chat")
        if tab=="chat" then frame.chat:Refresh(selected,automatic and not changed) end
    end
    I.SetFrameShown(frame.delete,selected and selected~=self.activeSession)
    frame.hint:SetText(not empty and TAB_HINTS[tab] and L(TAB_HINTS[tab]) or "")
    for key,button in pairs(frame.tabs) do
        I.SetFrameShown(button.indicator,key==tab)
        if key==tab or not selected then button:Disable() else button:Enable() end
    end
    local live = self.activeSession
    frame.toggle:SetText(L(not live and "Start Session" or live==selected and "End Session" or "View active session"))
    local offset = frame.historyOffset or 0
    if offset > 0 then frame.next:Enable() else frame.next:Disable() end
    if self:GetReportSession(offset + 1) then frame.previous:Enable() else frame.previous:Disable() end
end

function ARC:ShowSessionReport()
    if not self.sessionFrame then self.sessionFrame = BuildSessionFrame() end
    SkinSessionFrame(self.sessionFrame)
    I.UI.Fit(self.sessionFrame,REPORT_WIDTH,REPORT_HEIGHT)
    self.sessionFrame:Show()
    self:RefreshSessionReport(self:GetReportSession(self.sessionFrame.historyOffset))
end

local tracker = CreateFrame("Frame", "ARCSessionEventFrame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "PLAYER_FLAGS_CHANGED",
    "UNIT_HEALTH", "UNIT_FLAGS", "UNIT_PET", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_LOGOUT",
    "ENCOUNTER_START", "ENCOUNTER_END", "COMBAT_LOG_EVENT_UNFILTERED", "CHAT_MSG_LOOT" }) do
    tracker:RegisterEvent(event)
end
-- These are native MoP events, but a protected registration keeps unusual
-- private-server client forks from preventing the entire session module load.
for _, event in ipairs({ "BONUS_ROLL_STARTED", "BONUS_ROLL_RESULT", "BONUS_ROLL_FAILED", "UNIT_CONNECTION" }) do
    pcall(tracker.RegisterEvent, tracker, event)
end
tracker:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGOUT" then
        -- Mark the final observed second before /reload or logout. Do not
        -- extend attendance beyond an already observed instance departure.
        local session = ARC.activeSession
        if not session then return end
        local observing = not (session.automatic and ARC.autoOutsideSince)
        -- Pack state lives only in memory. Flush the last confirmed hit with
        -- the same interruption rules as a manual stop, leaving bosses open.
        if ARC.trashCombatStartedAt then ARC:EndTrashCombat(nil, true) end
        local now, uptime, grace = WallTime(), GetTime(), ARC:GetTrashSettings().reviveGrace
        if observing then session.lastUpdatedAt = now end
        for key, member in pairs(session.members) do
            if member.presentSince then
                if observing then member.lastSeen = now end
                -- A player can revive outside during a runback. Save only
                -- the outstanding deadline, independently of attendance.
                local revived = ARC.sessionRevivedAt[key]
                if revived and not member.deadSince and uptime - revived < grace then
                    member.recoveryUntil = now + (grace - (uptime - revived))
                end
            end
        end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        ARC:UpdateAutoSession()
        ARC:UpdateSessionRoster()
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_FLAGS_CHANGED" or event == "UNIT_PET" or event == "UNIT_CONNECTION" then
        ARC:UpdateSessionRoster()
        ARC:UpdateAutoSession()
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        if not ARC.activeSession then return end
        local unit = ...
        local guid = unit and UnitGUID(unit)
        local fullName = guid and ARC.sessionByGUID and ARC.sessionByGUID[guid]
        if fullName then ObserveMember(unit, fullName, GetTime()) end
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        ARC:UpdateSessionRoster()
        ARC:UpdateAutoSession()
    elseif event == "ENCOUNTER_START" then
        ARC:SessionEncounterStart(...)
    elseif event == "ENCOUNTER_END" then
        ARC:SessionEncounterEnd(...)
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        ARC:SessionCombatLog(...)
    elseif event == "CHAT_MSG_LOOT" then
        ARC:SessionChatLoot(...)
    elseif event == "BONUS_ROLL_STARTED" then
        ARC:SessionBonusRollStarted(...)
    elseif event == "BONUS_ROLL_RESULT" then
        ARC:SessionBonusRollResult(...)
    elseif event == "BONUS_ROLL_FAILED" then
        ARC:SessionBonusRollFailed(...)
    end
end)
tracker:SetScript("OnUpdate", function(_, elapsed)
    tracker.elapsed = (tracker.elapsed or 0) + elapsed
    tracker.rosterElapsed = (tracker.rosterElapsed or 0) + elapsed
    if tracker.elapsed >= 1 then
        tracker.elapsed = 0
        ARC:CheckRestoredEncounter()
        ARC:TickTrashInactivity()
        ARC:UpdateAutoSession()
        if ARC.activeSession then ARC.activeSession.lastUpdatedAt = WallTime() end
        ARC:ResolveSessionLoot()
        local frame = ARC.sessionFrame
        if frame and frame:IsShown() and frame.selectedSession and frame.selectedSession == ARC.activeSession then
            ARC:RefreshSessionReport(nil, true)
        end
    end
    if tracker.rosterElapsed >= 5 then
        tracker.rosterElapsed = 0
        ARC:UpdateSessionRoster()
    end
end)
