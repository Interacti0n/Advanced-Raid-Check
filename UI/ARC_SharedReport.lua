-- A shared snapshot is read-only. It never becomes a local raid session.
local ARC = assert(_G.ARC)
local I = ARC.Internal
if not ARC.REPORT_PREFIX then return end
local PER_PAGE, NAME_WIDTH, STAT_WIDTH = 6, 166, 124

local function Label(parent, font, align)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetJustifyH(align or "LEFT")
    label:SetWordWrap(false)
    return label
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
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(1,1,1,index%2 == 1 and 0.08 or 0.025)
    for i=1,PER_PAGE+1 do
        local cell = Label(row, "GameFontHighlightSmall", i == 1 and "LEFT" or "CENTER")
        cell:SetPoint("TOPLEFT", i == 1 and 6 or NAME_WIDTH+(i-2)*STAT_WIDTH, 0)
        cell:SetWidth(i == 1 and NAME_WIDTH-8 or STAT_WIDTH)
        if i == 1 then cell:SetTextColor(0.65,0.93,1) end
        row.cells[i] = cell
    end
    frame.rows[index] = row
    return row
end

local function Render(frame)
    local report = frame.report
    local pages = math.ceil(#report.columns/PER_PAGE)
    local offset = (frame.page-1)*PER_PAGE
    local width = NAME_WIDTH + math.max(3,math.min(PER_PAGE,#report.columns))*STAT_WIDTH
    local height = report.split and 36 or 23
    frame:SetSize(width+54, 486)
    if GetScreenWidth and GetScreenHeight then
        frame:SetScale(math.min(1,GetScreenWidth()/(width+70),GetScreenHeight()/506))
    end
    frame.title:SetText("ARC - " .. report.title)
    frame.source:SetText(ARC:Text(report.channel=="WHISPER_INFORM" and "To %s" or "From %s", report.sender))
    local status = ARC:Text("%d/%d players · %d/%d messages", report.rowCount, report.count, report.received, report.total)
    if report.received < report.total then
        frame.status:SetText(ARC:Text("Incomplete report") .. " · " .. status)
        frame.status:SetTextColor(1,0.75,0.2)
    else
        frame.status:SetText(status)
        frame.status:SetTextColor(0.4,1,0.75)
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
            local arrow = frame.sort == index and (frame.descending and " v" or " ^") or ""
            button.label:SetText(ARC:Text(i == 1 and "Player" or column.label) .. arrow)
            button:Show()
        else button:Hide() end
    end
    local rows = OrderedRows(report, frame.sort, frame.descending)
    for index,data in ipairs(rows) do
        local row = Row(frame,index)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",0,-(index-1)*height)
        row:SetSize(width,height)
        for i,cell in ipairs(row.cells) do
            local value = data.cells[frame.headers[i].index] or ""
            cell:SetHeight(height)
            cell:SetText((value:gsub("%(", "\n(")))
        end
        row:Show()
    end
    for i=#rows+1,#frame.rows do frame.rows[i]:Hide() end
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
    frame:SetScript("OnHide",function(self) self.report = nil end)
    if UISpecialFrames then table.insert(UISpecialFrames,frame:GetName()) end
    if frame.SetBackdrop then
        frame:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",edgeSize=24,insets={left=8,right=8,top=8,bottom=8}})
        frame:SetBackdropColor(0,0,0,0.94)
    end
    frame.closeButton = CreateFrame("Button",nil,frame,"UIPanelCloseButton")
    frame.closeButton:SetPoint("TOPRIGHT",-4,-4)
    frame.title = Label(frame,"GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT",18,-16)
    frame.title:SetPoint("TOPRIGHT",-46,-16)
    frame.source = Label(frame)
    frame.source:SetPoint("TOPLEFT",18,-42)
    frame.status = Label(frame)
    frame.status:SetPoint("TOPLEFT",18,-60)
    frame.legend = Label(frame,"GameFontNormalSmall","RIGHT")
    frame.legend:SetPoint("TOPRIGHT",-34,-60)
    frame.pageText = Label(frame,"GameFontHighlight","CENTER")
    frame.pageText:SetPoint("TOPRIGHT",-68,-39)
    frame.pageText:SetWidth(54)
    local function Page(delta, x)
        local button = CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
        button:SetPoint("TOPRIGHT",x,-34)
        button:SetSize(32,22)
        button:SetText(delta < 0 and "<" or ">")
        button:SetScript("OnClick",function()
            frame.page = frame.page+delta
            Render(frame)
        end)
        return button
    end
    frame.prev,frame.next = Page(-1,-124),Page(1,-34)
    frame.buttons = {frame.prev,frame.next}
    frame.rows,frame.headers = {},{}
    for i=1,PER_PAGE+1 do
        local button = CreateFrame("Button",nil,frame)
        button:SetPoint("TOPLEFT",18+(i==1 and 0 or NAME_WIDTH+(i-2)*STAT_WIDTH),-80)
        button:SetSize(i==1 and NAME_WIDTH or STAT_WIDTH,24)
        button.label = Label(button,"GameFontNormalSmall",i==1 and "LEFT" or "CENTER")
        button.label:SetAllPoints()
        button:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
        button:SetScript("OnClick",function(self)
            if frame.sort == self.index then frame.descending = not frame.descending
            else frame.sort,frame.descending = self.index,self.index ~= 1 end
            frame.scroll:SetVerticalScroll(0)
            Render(frame)
        end)
        frame.headers[i] = button
    end
    local scroll = CreateFrame("ScrollFrame","ARCSharedReportScroll",frame,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",18,-106)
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
