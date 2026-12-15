-- One self-contained, readable chat format. No hyperlink, Lua, item links,
-- raw SavedVariables or unselected fields ever travel in a report.
local ARC = assert(_G.ARC)
local I = ARC.Internal
local CLOCK = I.SessionClock
if not CLOCK then return end -- cached TOC
ARC.REPORT_PREFIX = "ARCR1"

local LIMIT, MAX_ROWS, MAX_PARTS = 255, 200, 201
local CACHE_SIZE, ASSEMBLY_SECONDS = 24, 300
local PREFIX = "[ARC #"
local function L(key, ...)
    if ARC.Text then return ARC:Text(key, ...) end
    return select("#", ...) > 0 and string.format(key, ...) or key
end

local function Parts(value, boss, trash, other, split, format)
    if value == nil then return "-" end
    if not split or (value == 0 and boss == 0 and trash == 0 and other == 0) then return format(value) end
    return string.format("%s(%s/%s/%s)", format(value), format(boss), format(trash), format(other))
end

local COLUMNS = {
    {"deaths","Deaths",true,function(v, _, split) return Parts(v.deaths, v.boss, v.trash, v.other, split, tostring) end},
    {"dead","Time dead",true,function(v, _, split) return Parts(v.dead, v.deadBoss, v.deadTrash, v.deadOther, split, CLOCK) end},
    {"idle","Trash idle",true,function(v) return (v.inactivePct >= 0 or v.inactive > 0) and CLOCK(v.inactive) or "-" end},
    {"failed","RC fails",true,function(v, m) return v.failed >= 0 and (v.failed .. "/" .. m.readyAttempts) or "-" end},
    {"offline","Offline",true,function(v) return CLOCK(v.offline) end},
    {"missed","Missed",false,function(v, m) return v.missed >= 0 and (v.missed .. "/" .. m.trashPacks) or "-" end},
    {"attendance","Attendance",false,function(v) return v.attendance .. "%" end},
    {"pulls","Pulls",false,function(v) return tostring(v.pulls) end},
    {"first","First deaths",false,function(v) return tostring(v.first) end},
    {"idlePct","Trash idle %",false,function(v) return v.inactivePct >= 0 and (v.inactivePct .. "%") or "-" end},
    {"longest","Longest gap",false,function(v, m) return v.inactivePct >= 0 and CLOCK(m.trashLongestInactiveSeconds) or "-" end},
    {"split","Split deaths",true},
}
I.ReportColumns = COLUMNS

local aliases = {
    deaths="Deaths", dead="DeadTime", idle="TrashAFK", failed="RCfails", offline="Offline",
    missed="Missed", attendance="Att%", pulls="Pulls", first="First", idlePct="TrashAFK%", longest="Gap",
}
local byAlias = {}
for i, column in ipairs(I.ReportColumns) do
    local token = aliases[column[1]]
    if token then byAlias[token] = { key=column[1], label=column[2], position=i } end
end

local function Safe(s, limit)
    return type(s) == "string" and #s > 0 and #s <= limit and not s:find("[%c|]")
end

local function ClockValue(text)
    local h,m,s = text:match("^(%d+):([0-5]%d):([0-5]%d)$")
    if not h then h=0; m,s = text:match("^(%d+):([0-5]%d)$") end
    if m then return h*3600 + m*60 + s end
end

-- Validating the display syntax also gives the viewer numeric sort values.
local function CellValue(key, text, split)
    if text == "-" then return -1 end
    if #text > 48 then return end
    if key == "dead" or key == "deaths" then
        local read = key == "dead" and ClockValue or tonumber
        if not text:match("^[%d:/()]+$") then return end
        if split and text ~= (key == "dead" and "0:00" or "0") then
            local value,a,b,c = text:match("^([%d:]+)%(([%d:]+)/([%d:]+)/([%d:]+)%)$")
            if not value or not read(a) or not read(b) or not read(c) then return end
            return read(value)
        end
        return read(text)
    elseif key == "idle" or key == "offline" or key == "longest" then
        return ClockValue(text)
    elseif key == "failed" or key == "missed" then
        local n,total = text:match("^(%d+)/(%d+)$")
        if n and tonumber(total) > 0 and tonumber(n) <= tonumber(total) then return tonumber(n) end
    elseif key == "attendance" or key == "idlePct" then
        local n = tonumber(text:match("^(%d+)%%$") or "")
        if n and n <= 100 then return n end
    elseif text:match("^%d+$") then return tonumber(text) end
end

local function ReadRows(body, columns, split)
    local rows = {}
    if body == "" then return rows end
    local start = 1
    repeat
        local sep = body:find(", ", start, true)
        local text = body:sub(start, sep and sep-1 or #body)
        local cells, values = {}, {}
        for word in text:gmatch("%S+") do cells[#cells+1] = word end
        if #cells ~= #columns+1 or table.concat(cells, " ") ~= text or
            #cells[1] > 80 or not cells[1]:match("^[%w'%-\128-\255]+$") then return end
        values[1] = cells[1]
        for i,col in ipairs(columns) do
            local n = CellValue(col.key, cells[i+1], split)
            if not n then return end
            values[i+1] = n
        end
        rows[#rows+1] = { cells=cells, values=values }
        start = sep and sep+2
    until not start
    return rows
end

local function Chunk(id, index, total)
    return PREFIX .. id .. " " .. index .. "/" .. total .. "] "
end

local function Header(title, count, columns, split)
    local labels = {}
    for i, col in ipairs(columns) do labels[i] = aliases[col.key] end
    return title .. " (" .. count .. ") - " .. table.concat(labels," ") .. (split and " (B/T/O)" or "") .. ":"
end

-- A small checksum for matching fragments and detecting changed text.
-- The game supplies the sender and channel independently.
local function ReportTag(text)
    local hash = 17
    for i=1,#text do hash = (hash * 131 + text:byte(i)) % 16777216 end
    return string.format("%06X", hash)
end

-- Greedily pack whole rows, including all separators and the actual UTF-8
-- byte length. Repack only when the denominator needs another digit.
local function PackReport(instance, columns, records, split)
    if #records < 1 or #records > MAX_ROWS then return end
    local title = Safe(instance, 72) and not instance:find("%%") and instance or "Raid"
    local schema = {}
    for i, column in ipairs(columns) do schema[i] = byAlias[aliases[column[1]]] end
    local header = Header(title, #records, schema, split)
    for _, text in ipairs(records) do
        if not Safe(text, LIMIT) or text:find(",",1,true) then return end
        local decoded = ReadRows(text, schema, split)
        if not decoded or #decoded ~= 1 then return end
    end
    local all = header .. " " .. table.concat(records,", ")
    if #all + 6 <= LIMIT then return { "[ARC] " .. all } end
    local id = ReportTag(all)
    local total = 2
    while total <= MAX_PARTS do
        local lines, line, hasRow = {}, Chunk(id,1,total)..header, false
        for _, record in ipairs(records) do
            local separator = hasRow and ", " or " "
            if #line + #separator + #record > LIMIT then
                lines[#lines+1] = line
                line = Chunk(id,#lines+1,total) .. record
                if #line > LIMIT then return end
            else
                line = line .. separator .. record
            end
            hasRow = true
        end
        lines[#lines+1] = line
        if #lines == total then return lines end
        total = #lines
    end
end

function ARC:GetSessionChatLines(session, fields, sortKey, descending)
    if not session or not next(session.members or {}) then return nil, L("No players in this report.") end
    local columns = {}
    for _, column in ipairs(COLUMNS) do
        if fields[column[1]] and column[4] then
            columns[#columns+1] = column
        end
    end
    if #columns == 0 then return nil, L("Select at least one column.") end
    local split = fields.split and (fields.deaths or fields.dead)
    local rows = self:GetSessionPlayerRows(session, sortKey, descending)
    local names, records = {}, {}
    for _, row in ipairs(rows) do names[row.values.name] = (names[row.values.name] or 0) + 1 end
    for _, row in ipairs(rows) do
        local name = row.values.name
        local cells = { names[name] > 1 and row.key or name }
        for _, column in ipairs(columns) do cells[#cells+1] = column[4](row.values, row.member, split) end
        records[#records+1] = table.concat(cells, " ")
    end
    local lines = PackReport(session.instance, columns, records, split)
    if not lines then return nil, L("Invalid or oversized chat line. Select fewer columns.") end
    return lines
end

local function ReadHeader(body)
    local title, count, labels, text = body:match("^(.*) %((%d+)%) %- ([^:]+):(.*)$")
    count = tonumber(count)
    if not Safe(title,72) or title:find("%%") or not count or count < 1 or count > MAX_ROWS then return end
    local split
    labels, split = labels:gsub(" %(B/T/O%)$", "")
    local columns, last = {}, 0
    for word in labels:gmatch("%S+") do
        local col = byAlias[word]
        if not col or col.position <= last then return end
        columns[#columns+1], last = col, col.position
    end
    if #columns == 0 or (text ~= "" and text:sub(1,1) ~= " ") then return end
    if split==1 and columns[1].key~="deaths" and columns[1].key~="dead" then return end
    if Header(title,count,columns,split==1)..text ~= body then return end
    return { title=title, count=count, columns=columns, split=split==1 }, text:sub(2)
end

local routes = {
    CHAT_MSG_RAID="RAID", CHAT_MSG_RAID_LEADER="RAID",
    CHAT_MSG_PARTY="PARTY", CHAT_MSG_PARTY_LEADER="PARTY",
    CHAT_MSG_INSTANCE_CHAT="INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER="INSTANCE_CHAT",
    CHAT_MSG_GUILD="GUILD", CHAT_MSG_SAY="SAY",
    CHAT_MSG_WHISPER="WHISPER", CHAT_MSG_WHISPER_INFORM="WHISPER_INFORM",
}
local backup = { RAID=true, PARTY=true, INSTANCE_CHAT=true, GUILD=true, WHISPER=true }
local function SenderKey(channel, sender)
    if not Safe(sender, 100) then return end
    local who = sender:gsub("%s+", "")
    local base, realm = who:match("^([^%-]+)%-(.+)$")
    local own = GetRealmName and GetRealmName()
    if realm and own and realm == own:gsub("%s+", "") then who = base end
    return channel .. "\001" .. who .. "\001"
end

-- Link targets are local, bounded and never persisted. Remote content can
-- populate only a visible report for the matching sender and destination.
local byLink, byKey, recent = {}, {}, {}
local serial = 0
local run = tostring(time and time() or 0) .. "-" .. math.floor(GetTime()*1000)
local function Remember(report)
    serial = serial + 1
    report.link = "arcreport:" .. run .. "-" .. serial
    byLink[report.link], byKey[report.key] = report, report
    recent[#recent+1] = report
    if #recent > CACHE_SIZE then
        local old = table.remove(recent,1)
        byLink[old.link] = nil
        if byKey[old.key] == old then byKey[old.key] = nil end
    end
end

local function Receive(channel, sender, line, background)
    if not Safe(line,LIMIT) then return end
    local scope = SenderKey(channel, sender)
    if not scope then return end
    local id,index,total,body = line:match("^%[ARC #(%x%x%x%x%x%x) (%d+)/(%d+)%] (.+)$")
    if id then
        index,total = tonumber(index),tonumber(total)
        if total < 2 or total > MAX_PARTS or index < 1 or index > total then return end
        if Chunk(id,index,total)..body ~= line then return end
    else
        body = line:match("^%[ARC%] (.+)$")
        if not body then return end
        id,index,total = line,1,1
    end
    if background and index == 1 then return end
    local key = scope .. id
    local report = byKey[key]
    if report and GetTime()-report.at > ASSEMBLY_SECONDS then report = nil end
    if report and report.total ~= total then return end
    if report and report.lines[index] then
        if report.lines[index] == line then return report, index end
        return
    end
    if index == 1 then
        report, body = ReadHeader(body)
        if not report or total > report.count+1 then return end
        report.key, report.at, report.sender, report.channel = key, GetTime(), sender, channel
        report.parts, report.lines, report.frames = {}, {}, {}
        report.total, report.received, report.rowCount = total, 0, 0
    elseif not report then return end
    local rows = ReadRows(body, report.columns, report.split)
    if not rows or (#rows==0 and index~=1) then return end
    local count = report.rowCount + #rows
    local remaining = total - report.received - 1
    if count+remaining > report.count or (remaining == 0 and count ~= report.count) then return end
    if remaining==0 and total>1 then
        local records = {}
        for i=1,total do
            for _, row in ipairs(i==index and rows or report.parts[i]) do
                records[#records+1] = table.concat(row.cells," ")
            end
        end
        local header = Header(report.title,report.count,report.columns,report.split)
        if ReportTag(header.." "..table.concat(records,", ")) ~= id then return end
    end
    report.parts[index], report.lines[index] = rows, line
    report.received, report.rowCount = report.received+1, count
    if index == 1 then Remember(report)
    elseif ARC.RefreshSharedReport then ARC:RefreshSharedReport(report) end
    return report, index
end

-- The readable first chat message establishes the report. Send at most
-- one matching data fragment for each later chat message, after submission.
-- No broader fallback channel, no new traffic for SAY or one-message reports.
function ARC:ShareReportPart(line, channel, recipient)
    if not backup[channel] or not Safe(line,LIMIT) or line:sub(1,#PREFIX) ~= PREFIX then return end
    if channel == "WHISPER" and not recipient then return end
    local send = SendAddonMessage or (C_ChatInfo and C_ChatInfo.SendAddonMessage)
    if send then pcall(send, self.REPORT_PREFIX, line:sub(#PREFIX+1), channel, recipient) end
end

function ARC:HandleReportPart(sender, data, channel)
    if backup[channel] and Safe(data,LIMIT-#PREFIX) then
        Receive(channel, sender, PREFIX .. data, true)
    end
end

local function ChatFilter(frame, event, msg, sender, ...)
    if type(msg) ~= "string" or msg:sub(1,4) ~= "[ARC" then return end
    local channel = routes[event]
    if not channel or not frame then return end
    local report, index = Receive(channel, sender, msg, false)
    if not report then return end
    -- Filters run once per chat frame. A secondary window that missed
    -- the header must keep the original text instead of losing the rows.
    if index ~= 1 then
        if report.frames[frame] then return true end
        return
    end
    report.frames[frame] = true
    local label = ARC:Text("%s · View report (%d)",report.title,report.count)
    return false, "[ARC] |cff55ffbb|H"..report.link.."|h["..label.."]|h|r", sender, ...
end

function ARC:InitReportLinks()
    if self.reportLinksReady or not self.ShowSharedReport or not self.Text or
        not ChatFrame_AddMessageEventFilter or not ItemRefTooltip or not ItemRefTooltip.SetHyperlink then return end
    self.reportLinksReady = true
    -- Chain the same tooltip entry point used by MoP ElvUI, ExRT and WIM.
    -- Forward every unrelated hyperlink, including any optional arguments.
    local prior = ItemRefTooltip.SetHyperlink
    function ItemRefTooltip:SetHyperlink(link, ...)
        if type(link) == "string" and link:match("^arcreport:%d+%-%d+%-%d+$") then
            local report = byLink[link]
            if report then ARC:ShowSharedReport(report)
            else print("|cff33ff99ARC:|r " .. ARC:Text("This shared report has expired.")) end
            return
        end
        return prior(self, link, ...)
    end
    for event in pairs(routes) do pcall(ChatFrame_AddMessageEventFilter, event, ChatFilter) end
end
