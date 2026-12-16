-- A shared snapshot is read-only. It never becomes a local raid session.
local ARC = assert(_G.ARC)
local I = ARC.Internal
if not ARC.REPORT_PREFIX then return end
local PER_PAGE, NAME_WIDTH, STAT_WIDTH = 6, 166, 124

local function CellTone(column, value)
    if value == -1 then return "muted" end
    if column.key == "idlePct" then return I.UI.IdleTone(value) end
    if column.key == "failed" and value>0 then return "warn" end
    return "normal"
end

local function OrderedRows(report, sort, descending)
    local rows = {}
    for part=1,report.total do
        for _, row in ipairs(report.parts[part] or {}) do rows[#rows+1] = row end
    end
    if sort then
        table.sort(rows, function(a,b)
            local x,y = a.values[sort],b.values[sort]
            if x == y then return a.cells[1] < b.cells[1] end
            if x == -1 or y == -1 then return y == -1 end
            if descending then return x > y end
            return x < y
        end)
    end
    return rows
end

local function Row(frame, index)
    if frame.rows[index] then return frame.rows[index] end
    local row = CreateFrame("Frame", nil, frame.child)
    row.cells = {}
    local bg = I.UI.Band(row,1,1,1,index%2==0 and 0.055 or 0.015)
    bg:SetAllPoints()
    I.UI.HoverRow(row)
    for i=1,PER_PAGE+1 do
        local cell = I.UI.Label(frame,row,11,i==1 and "LEFT" or "CENTER")
        cell:SetPoint("TOPLEFT",i==1 and 6 or NAME_WIDTH+(i-2)*STAT_WIDTH,0)
        cell:SetWidth(i==1 and NAME_WIDTH-8 or STAT_WIDTH)
        if i==1 then cell:SetTextColor(0.65,0.93,1) end
        row.cells[i] = cell
    end
    -- A single row tooltip exposes long split values and the off-page
    -- columns without changing the report's sort or scroll position.
    row:HookScript("OnEnter",function(self)
        local data,report = self.data,frame.report
        if not data or not report then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(data.cells[1],1,1,1)
        if report.split then GameTooltip:AddLine(ARC:Text("(boss/trash/other)"),0.7,0.8,0.85) end
        for n,col in ipairs(report.columns) do
            GameTooltip:AddLine(ARC:Text(col.label).."  "..data.cells[n+1],0.88,0.93,0.96,true)
        end
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave",I.UI.HideTooltip)
    row:HookScript("OnHide",I.UI.HideTooltip)
    frame.rows[index] = row
    return row
end

local function Render(frame)
    local report = frame.report
    local pages = math.ceil(#report.columns/PER_PAGE)
    local offset = (frame.page-1)*PER_PAGE
    local width = NAME_WIDTH + math.max(3,math.min(PER_PAGE,#report.columns))*STAT_WIDTH
    local height = report.split and 39 or 25
    frame:SetSize(width+54,502)
    I.UI.Fit(frame,width+54,502)
    frame.title:SetText("ARC  ·  " .. report.title)
    frame.title:SetWidth(width-151)
    frame.status:SetWidth(width-116)
    frame.status:SetWordWrap(true)
    frame.source:SetWidth(width-150)
    frame.progressFill:SetWidth(math.max(1,math.floor(134*report.received/report.total)))
    frame.source:SetText(ARC:Text(report.channel=="WHISPER_INFORM" and "To %s" or "From %s", report.sender))
    local status = ARC:Text("%d/%d players · %d/%d messages", report.rowCount, report.count, report.received, report.total)
    if report.received < report.total then
        frame.status:SetText(ARC:Text("Incomplete report") .. " · " .. status)
        I.UI.Color(frame.status,"warn")
        frame.progressFill:SetVertexColor(1,0.79,0.36,1)
    else
        frame.status:SetText(status)
        I.UI.Color(frame.status,"good")
        frame.progressFill:SetVertexColor(0.38,0.90,0.80,1)
    end
    frame.legend:SetText(report.split and ARC:Text("(boss/trash/other)") or "")
    frame.pageText:SetText(frame.page .. "/" .. pages)
    I.SetFrameShown(frame.pageText,pages>1)
    I.SetFrameShown(frame.prev,pages>1)
    I.SetFrameShown(frame.next,pages>1)
    if frame.page > 1 then frame.prev:Enable() else frame.prev:Disable() end
    if frame.page < pages then frame.next:Enable() else frame.next:Disable() end
    for i, button in ipairs(frame.headers) do
        local index = i == 1 and 1 or offset+i
        local column = report.columns[index-1]
        button.index = (i == 1 or column) and index or nil
        if button.index then
            I.UI.SortHeader(button,ARC:Text(i==1 and "Player" or column.label),frame.sort==index,frame.descending)
            button:Show()
        else button:Hide() end
    end
    local rows = OrderedRows(report, frame.sort, frame.descending)
    for index,data in ipairs(rows) do
        local row = Row(frame,index)
        if row.data ~= data then I.UI.HideTooltip(row) end
        row.data = data
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",0,-(index-1)*height)
        row:SetSize(width,height)
        for i,cell in ipairs(row.cells) do
            local col = frame.headers[i].index
            local value = col and data.cells[col] or ""
            if col and col>1 then I.UI.Color(cell,CellTone(report.columns[col-1],data.values[col])) end
            I.SetFrameShown(cell,col~=nil)
            cell:SetHeight(height)
            cell:SetText((value:gsub("%(", "\n(")))
        end
        row:Show()
    end
    for i=#rows+1,#frame.rows do frame.rows[i].data=nil; frame.rows[i]:Hide() end
    frame.child:SetSize(width,math.max(1,#rows*height))
end

local function BuildViewer()
    local frame = CreateFrame("Frame","ARCSharedReportFrame",UIParent)
    frame:Hide()
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    frame:SetScript("OnHide",function(self)
        self.report = nil
        for _,row in ipairs(self.rows) do I.UI.HideTooltip(row); row.data=nil end
    end)
    if UISpecialFrames then table.insert(UISpecialFrames,frame:GetName()) end
    local UI = I.UI
    UI.Title(frame)
    frame.closeButton = CreateFrame("Button",nil,frame,"UIPanelCloseButton")
    frame.closeButton:SetPoint("TOPRIGHT",-4,-4)
    frame.closeButton:SetScript("OnClick",function() frame:Hide() end)
    UI.Strip(frame,46,54)
    frame.source = UI.Label(frame,frame,12)
    frame.source:SetPoint("TOPLEFT",18,-52)
    frame.status = UI.Label(frame,frame,11)
    frame.status:SetPoint("TOPLEFT",18,-71)
    frame.legend = UI.Label(frame,frame,11,"RIGHT")
    frame.legend:SetPoint("TOPRIGHT",-22,-53)
    frame.legend:SetWidth(154)
    UI.Color(frame.legend,"muted")
    frame.progress,frame.progressFill = UI.Progress(frame,134)
    frame.progress:SetPoint("TOPRIGHT",-22,-81)
    frame.progressFill:SetTexture(1,1,1,1)
    frame.pageText = UI.Label(frame,frame,12,"CENTER")
    frame.pageText:SetPoint("TOPRIGHT",-76,-13)
    frame.pageText:SetWidth(54)
    local function Page(delta, x)
        local button = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
        button:SetPoint("TOPRIGHT",x,-9)
        button:SetSize(32,22)
        button:SetText(delta < 0 and "<" or ">")
        button:SetScript("OnClick",function()
            frame.page = math.max(1, math.min(math.ceil(#frame.report.columns/PER_PAGE),frame.page+delta))
            Render(frame)
        end)
        return button
    end
    frame.prev,frame.next = Page(-1,-132),Page(1,-42)
    UI.Strip(frame,104,32,12)
    frame.buttons = {frame.prev,frame.next}
    frame.rows,frame.headers = {},{}
    for i=1,PER_PAGE+1 do
        local button = CreateFrame("Button",nil,frame)
        button:SetPoint("TOPLEFT",18+(i==1 and 0 or NAME_WIDTH+(i-2)*STAT_WIDTH),-104)
        button:SetSize(i==1 and NAME_WIDTH or STAT_WIDTH,32)
        button.label = UI.Label(frame,button,11,i==1 and "LEFT" or "CENTER")
        button.label:SetPoint("TOPLEFT",4,0)
        button.label:SetPoint("BOTTOMRIGHT",-4,0)
        button.label:SetWordWrap(true)
        button:SetScript("OnClick",function(self)
            if frame.sort == self.index then frame.descending = not frame.descending
            else frame.sort,frame.descending = self.index,self.index ~= 1 end
            frame.scroll:SetVerticalScroll(0)
            Render(frame)
        end)
        frame.headers[i] = button
    end
    local scroll = CreateFrame("ScrollFrame","ARCSharedReportScroll",frame,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",18,-138)
    scroll:SetPoint("BOTTOMRIGHT",-34,18)
    frame.scroll,frame.scrolls = scroll,{scroll}
    frame.child = CreateFrame("Frame",nil,scroll)
    frame.child:SetSize(1,1)
    scroll:SetScrollChild(frame.child)
    ARC:RegisterLocaleRefresh(frame,function() if frame.report then Render(frame) end end)
    return frame
end

function ARC:ShowSharedReport(report)
    if not self.sharedReportFrame then self.sharedReportFrame = BuildViewer() end
    local frame = self.sharedReportFrame
    frame.report,frame.page,frame.sort,frame.descending = report,1,nil,false
    self:TrySkinSessionUI()
    Render(frame)
    frame.scroll:SetVerticalScroll(0)
    frame:Show()
end

function ARC:RefreshSharedReport(report)
    local frame = self.sharedReportFrame
    if frame and frame.report == report and frame:IsShown() then Render(frame) end
end
