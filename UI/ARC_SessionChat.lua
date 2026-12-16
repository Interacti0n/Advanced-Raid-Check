-- Optional on a client that still has the old TOC cached. Only the Send
-- button starts a queue. Stats, roster order and timing come from the report.
local ARC = assert(_G.ARC)
local I = ARC.Internal
local function L(key, ...)
    if ARC.Text then return ARC:Text(key, ...) end
    return select("#", ...) > 0 and string.format(key, ...) or key
end

local COLUMNS = I.ReportColumns
if not COLUMNS then return end
local LINE_DELAY = 1
local CHANNELS = {
    {"WHISPER","Whisper"}, {"RAID","Raid"}, {"PARTY","Party"},
    {"INSTANCE_CHAT","Instance"}, {"GUILD","Guild"}, {"SAY","Say"},
}
local LABEL = {}
for _, channel in ipairs(CHANNELS) do LABEL[channel[1]] = channel[2] end

local function ChannelAvailable(channel)
    if channel == "WHISPER" or channel == "SAY" then return true end
    if channel == "RAID" then return IsInRaid() end
    if channel == "PARTY" then return IsInGroup() end
    if channel == "GUILD" then return IsInGuild and IsInGuild() end
    if channel == "INSTANCE_CHAT" then return IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) end
end

local function Recipient(input)
    local name = (input:GetText() or ""):match("^%s*(.-)%s*$")
    if #name > 80 then return end
    -- Accept accented names and explicit Name-Realm without command text.
    if name:match("^[%a\128-\255]+$") or name:match("^[%a\128-\255]+%-[%w\128-\255'%-]+$") then return name end
end

local function ShowStatus(panel, text, problem)
    panel.status:SetText(text)
    panel.status:SetTextColor(1, problem and 0.4 or 0.85, problem and 0.35 or 0.5)
end

local function UpdateControls(panel, message, problem)
    local busy = panel.job ~= nil
    I.SetFrameShown(panel.track,busy)
    I.SetFrameShown(panel.fill,busy)
    if busy then panel.fill:SetWidth(1) end
    for key, button in pairs(panel.channels) do
        if busy or panel.channel == key then button:Disable() else button:Enable() end
        I.SetFrameShown(button.indicator, panel.channel == key)
    end
    for key, check in pairs(panel.checks) do
        local disabled = busy or (key == "split" and not panel.fields.deaths and not panel.fields.dead)
        if disabled then check:Disable() else check:Enable() end
        check.label:SetAlpha(disabled and 0.55 or 1)
    end
    local whisper = panel.channel == "WHISPER"
    I.SetFrameShown(panel.target, whisper)
    I.SetFrameShown(panel.recipient, whisper and not busy)
    I.SetFrameShown(panel.to, whisper and not busy)
    if busy then
        panel.target:Hide()
        panel.send:SetText(L("Stop"))
        panel.send:Enable()
        return
    end
    panel.send:SetText(L("Send"))
    local reason = panel.error
    if not reason and whisper and not Recipient(panel.recipient) then reason = L("Enter a player name or use your target.") end
    if not reason and not ChannelAvailable(panel.channel) then
        reason = panel.channel == "INSTANCE_CHAT" and L("Instance chat unavailable. Choose Raid or Party.") or L("Channel unavailable.")
    end
    if not reason and not SendChatMessage then reason = L("Chat unavailable.") end
    if reason then panel.send:Disable() else panel.send:Enable() end
    local destination = whisper and Recipient(panel.recipient) or L(LABEL[panel.channel])
    ShowStatus(panel, message or reason or L("Messages to %s: %d. ARC users see a report link.", destination, #(panel.lines or {})),
        problem or (not message and reason))
end

local function Stop(panel, message, problem)
    panel:SetScript("OnUpdate", nil)
    panel.job = nil
    UpdateControls(panel, message, problem)
end

local function SendNext(panel)
    local job = panel.job
    if not job then return end
    local frame = panel.report
    if not frame:IsShown() or frame.activeTab ~= "chat" or frame.selectedSession ~= job.session or
        not ChannelAvailable(job.channel) then
        Stop(panel, L("Stopped after %d messages.", job.sent), true)
        return
    end
    local line = job.lines[job.sent+1]
    local ok, result = pcall(SendChatMessage, line, job.channel, nil, job.recipient)
    if not ok or result == false then
        Stop(panel, L("Chat failed after %d messages.", job.sent), true)
        return
    end
    if job.sent > 0 and ARC.ShareReportPart then ARC:ShareReportPart(line, job.channel, job.recipient) end
    job.sent = job.sent + 1
    panel.fill:SetWidth(math.max(1,math.floor(566*job.sent/#job.lines)))
    if job.sent == #job.lines then
        Stop(panel, L("Sent to %s. Messages: %d.", job.destination, job.sent))
    else
        ShowStatus(panel, L("Sending to %s: %d/%d", job.destination, job.sent, #job.lines))
    end
end

local function ToggleSend(panel)
    if panel.job then Stop(panel, L("Stopped after %d messages.", panel.job.sent)); return end
    local frame = panel.report
    if not frame:IsShown() or frame.activeTab ~= "chat" or panel.session ~= frame.selectedSession or not panel.lines then return end
    local channel = panel.channel
    local target = channel == "WHISPER" and Recipient(panel.recipient) or nil
    if not ChannelAvailable(channel) or (channel == "WHISPER" and not target) or not SendChatMessage then
        UpdateControls(panel)
        return
    end
    panel.recipient:ClearFocus()
    panel.job = { channel=channel, recipient=target, destination=target or L(LABEL[channel]),
        session=panel.session, lines=panel.lines, sent=0, elapsed=0 }
    UpdateControls(panel)
    panel:SetScript("OnUpdate", function(self, elapsed)
        local job = self.job
        if not job then return end
        job.elapsed = job.elapsed + elapsed
        if job.elapsed < LINE_DELAY then return end
        job.elapsed = 0 -- a stall must never cause a burst of chat messages
        SendNext(self)
    end)
    SendNext(panel)
end

local function RefreshPreview(panel, session)
    panel.session = session
    local frame = panel.report
    panel.lines, panel.error = ARC:GetSessionChatLines(session, panel.fields, frame.playerSort, frame.playerSortDesc)
    panel.preview:SetText(panel.lines and table.concat(panel.lines, "\n") or "")
    panel.child:SetHeight(math.max(1, panel.preview:GetStringHeight() + 8))
    panel.scroll:SetVerticalScroll(0)
    local partial = session and session.metricsStartedAt and session.metricsStartedAt > session.startedAt
    panel.hint:SetText(partial and L("Time dead and RC fails cover only the part after the update.") or
        L("Preview without ARC. RCfails = failed ready checks. B/T/O = boss / trash / other."))
    UpdateControls(panel)
end

local function Label(parent, x, y, width, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", x, -y)
    label:SetWidth(width)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    return label
end

function ARC:CreateSessionChat(frame)
    local panel = CreateFrame("Frame", nil, frame)
    frame.chat, panel.report = panel, frame
    panel:SetPoint("TOPLEFT",18,-frame.tableTop)
    panel:SetPoint("BOTTOMRIGHT", -18, 52)
    panel.fields, panel.checks, panel.channels = {}, {}, {}
    panel.channel = "WHISPER"
    local function Button(x, y, width, click)
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetPoint("TOPLEFT", x, -y)
        button:SetSize(width, 22)
        button:SetScript("OnClick", click)
        frame.buttons[#frame.buttons+1] = button
        return button
    end
    for index, option in ipairs(CHANNELS) do
        local key = option[1]
        panel.channels[key] = Button((index-1)*127, 0, 121, function()
            if panel.job then return end
            panel.channel = key
            panel.recipient:ClearFocus()
            UpdateControls(panel)
        end)
        local button = panel.channels[key]
        button.indicator = I.UI.Indicator(button)
    end
    panel.track,panel.fill = I.UI.Progress(panel,566)
    panel.track:SetPoint("BOTTOMLEFT",4,1)
    panel.track:Hide()
    panel.fill:Hide()
    I.UI.Strip(panel,58,80,0)
    panel.to = Label(panel, 4, 36, 90)
    local input = CreateFrame("EditBox", "ARCSessionWhisper", panel, "InputBoxTemplate")
    panel.recipient = input
    input:SetPoint("TOPLEFT", 96, -29)
    input:SetSize(204, 22)
    input:SetAutoFocus(false)
    input:SetMaxLetters(80)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    input:SetScript("OnTextChanged", function() if not panel.job then UpdateControls(panel) end end)
    panel.target = Button(314, 29, 130, function()
        if panel.job then return end
        local full, name
        if UnitExists("target") and UnitIsPlayer("target") then full, name = I.GetUnitIdentity("target") end
        if not full then
            input:SetText("")
            UpdateControls(panel, L("Target a player first."), true)
            return
        end
        local realm = GetRealmName and GetRealmName()
        input:SetText(realm and full == name .. "-" .. realm:gsub("%s+", "") and name or full)
        input:ClearFocus()
        UpdateControls(panel)
    end)
    local saved = ARC_CharDB and ARC_CharDB.chatColumns
    for index, column in ipairs(COLUMNS) do
        local key = column[1]
        local x,y = 5+((index-1)%4)*188,60+math.floor((index-1)/4)*25
        local check = CreateFrame("CheckButton", "ARCSessionChatColumn" .. index, panel, "UICheckButtonTemplate")
        check:SetPoint("TOPLEFT", x, -y)
        check:SetSize(23, 23)
        if check.SetHitRectInsets then check:SetHitRectInsets(0,-158,0,0) end
        check.label = I.UI.Font(frame,Label(panel,x+24,y+5,161),11)
        panel.fields[key] = column[3]
        if type(saved) == "table" and type(saved[key]) == "boolean" then panel.fields[key] = saved[key] end
        check:SetChecked(panel.fields[key])
        panel.checks[key] = check
        check:SetScript("OnClick", function(self)
            if panel.job then return end
            panel.fields[key] = self:GetChecked() and true or false
            if ARC_CharDB then ARC_CharDB.chatColumns = panel.fields end
            RefreshPreview(panel, panel.session)
        end)
    end
    panel.hint = I.UI.Font(frame,Label(panel,4,146,750),11)
    I.UI.Color(panel.hint,"muted")
    local scroll = CreateFrame("ScrollFrame", "ARCSessionChatScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",8,-180)
    scroll:SetPoint("BOTTOMRIGHT", -26, 42)
    panel.scroll = scroll
    frame.scrolls[#frame.scrolls+1] = scroll
    panel.child = CreateFrame("Frame", nil, scroll)
    panel.child:SetSize(718,1)
    panel.preview = I.UI.Font(frame,Label(panel.child,0,0,718),11)
    scroll:SetScrollChild(panel.child)
    panel.status = I.UI.Label(frame,panel,11)
    panel.status:SetPoint("BOTTOMLEFT",4,6)
    panel.status:SetSize(577,34)
    panel.status:SetWordWrap(true)
    panel.send = Button(0,0,154,function() ToggleSend(panel) end)
    panel.send:ClearAllPoints()
    panel.send:SetPoint("BOTTOMRIGHT",-4,8)
    function panel:Refresh(session, automatic)
        if self.session ~= session and self.job then Stop(self) end
        if self.job or (automatic and self.session == session) then return end
        RefreshPreview(self, session)
    end
    local function Translate()
        for key, button in pairs(panel.channels) do button:SetText(L(LABEL[key])) end
        for _, column in ipairs(COLUMNS) do panel.checks[column[1]].label:SetText(L(column[2])) end
        panel.to:SetText(L("Recipient"))
        panel.target:SetText(L("Use target"))
        if not panel.job then panel.send:SetText(L("Send")) end
    end
    Translate()
    if self.RegisterLocaleRefresh then self:RegisterLocaleRefresh(panel, Translate) end
    panel:SetScript("OnHide", function(self)
        if self.job then Stop(self) end
        self.recipient:ClearFocus()
    end)
    panel:RegisterEvent("PLAYER_ENTERING_WORLD")
    panel:RegisterEvent("GROUP_ROSTER_UPDATE")
    panel:RegisterEvent("PLAYER_GUILD_UPDATE")
    panel:SetScript("OnEvent", function(self, event)
        if self.job and (event == "PLAYER_ENTERING_WORLD" or not ChannelAvailable(self.job.channel)) then
            Stop(self, L("Stopped after %d messages.", self.job.sent), true)
        elseif self:IsShown() and not self.job then UpdateControls(self) end
    end)
    panel:Hide()
end
