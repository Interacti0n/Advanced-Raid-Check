local ARC = assert(_G.ARC, "Core/ARC_Core.lua must load before UI/ARC_UI.lua")
local I = assert(ARC.Internal, "ARC internal API is unavailable")
local ClassColor = I.ClassColor
local DurabilityColor = I.DurabilityColor
local GetReadyCheckSecondsLeft = I.GetReadyCheckSecondsLeft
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

function ARC:GetDisplayRoster()
    if self.demoRoster and self.demoOrder then return self.demoRoster, self.demoOrder end
    return self.roster, self.order
end

function ARC:GetDisplayEntry(fullName)
    local roster = self:GetDisplayRoster()
    return roster and roster[fullName]
end
local function LocalizedList(values)
    local localized = {}
    for index, value in ipairs(values or {}) do localized[index] = D(value) end
    return table.concat(localized, ", ")
end

--=============================================================================
-- UI CONSTRUCTION
--=============================================================================

local ROW_HEIGHT, HEADER_HEIGHT, FOOTER_HEIGHT = 26, 24, 76
local FRAME_WIDTH, BANNER_Y = 872, 44
local CONTENT_WIDTH = FRAME_WIDTH - 36 -- scroll bar and both margins
local ICON_READY   = "Interface\\RaidFrame\\ReadyCheck-Ready"
local ICON_MISSING = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local ICON_UNKNOWN = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local BUFF_KEYS = { "sta", "stat", "crit", "mast" }
local Show = I.SetFrameShown

local function Label(parent, font, align)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(align or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Band(parent, r,g,b,a)
    local tex = parent:CreateTexture(nil, "BACKGROUND")
    tex:SetTexture(1,1,1,1)
    tex:SetVertexColor(r,g,b,a)
    return tex
end

function ARC:GetRosterView()
    return type(ARC_CharDB) == "table" and ARC_CharDB.rosterView == "pull" and "pull" or "overview"
end

function ARC:SetRosterView(view)
    if view ~= "overview" and view ~= "pull" then return false end
    if type(ARC_CharDB) ~= "table" then ARC_CharDB = {} end
    ARC_CharDB.rosterView = view
    if self:IsVisible() then self:Render() end
    return true
end

-- Single source of truth for column layout. Both the header labels and the
-- row widgets are built from this table, so they can no longer drift out of
-- alignment with each other (that mismatch was the previous version's real
-- "overlapping rows" bug).
local COLS = {
    { key = "ready", label = "RC",    x = 4,   w = 17,  kind = "icon", iconSize = 15 },
    { key = "role",  label = "",      x = 22,  w = 18,  kind = "icon", iconSize = 18 },
    { key = "spec",  label = "",      x = 42,  w = 18,  kind = "icon", iconSize = 16 },
    { key = "name",  label = "Name",  x = 62,  w = 126, kind = "text", justify = "LEFT" },
    { key = "flask", label = "Flask", x = 190, w = 46,  kind = "icon", iconSize = 20 },
    { key = "food",  label = "Food",  x = 238, w = 46,  kind = "icon", iconSize = 20 },
    { key = "sta",   label = "Stam",  x = 286, w = 42,  kind = "icon", iconSize = 18 },
    { key = "stat",  label = "Stat",  x = 330, w = 42,  kind = "icon", iconSize = 18 },
    { key = "crit",  label = "Crit",  x = 374, w = 42,  kind = "icon", iconSize = 18 },
    { key = "mast",  label = "Mast",  x = 418, w = 42,  kind = "icon", iconSize = 18 },
    { key = "ilvl",  label = "iLvl",  x = 462, w = 52,  kind = "text", justify = "CENTER" },
    { key = "dur",   label = "Dur",   x = 516, w = 52,  kind = "text", justify = "CENTER" },
    { key = "gear",  label = "Gear",  x = 570, w = 52,  kind = "text", justify = "CENTER" },
    { key = "tal",   label = "Talents", x = 624, w = 60, kind = "text", justify = "CENTER" },
    { key = "selfBuff", label = "Self", x = 686, w = 50, kind = "text", justify = "CENTER" },
    { key = "hs",    label = "HS",    x = 738, w = 40,  kind = "text", justify = "CENTER" },
    { key = "arc",   label = "ARC",   x = 780, w = 50,  kind = "text", justify = "CENTER" },
    { key = "reason", label = "Pull readiness", x = 217, w = 394, kind = "text", justify = "LEFT" },
}

-- The two views share the same rows, click targets and scroll position.
local PULL_COLUMNS = {
    ready=true, role=true, spec=true, name=true, reason=true, arc=true,
    ilvl={x=620,w=76}, dur={x=698,w=80},
}
local COLUMN = {}
for _, col in ipairs(COLS) do COLUMN[col.key] = col end

local function PositionCell(widget, col, pull)
    local alt = PULL_COLUMNS[col.key]
    local visible = (pull and alt) or (not pull and col.key ~= "reason")
    Show(widget, visible)
    if not visible then return end
    local pos = pull and type(alt)=="table" and alt or col
    widget:ClearAllPoints()
    widget:SetPoint("LEFT", pos.x, 0)
    widget:SetWidth(pos.w)
end

--=============================================================================
-- PER-CATEGORY BUFF SOURCE LIST (column-header tooltips)
-- Hovering "Stam"/"Stat"/"Crit"/"Mast" in the header shows exactly which
-- raid members are covering that category and with which buff, instead of
-- just the per-player yes/no icon.
--=============================================================================

local CATEGORY_TITLES = {
    sta  = "Stamina Buff Sources",
    stat = "Stats Buff Sources",
    crit = "Crit Buff Sources",
    mast = "Mastery Buff Sources",
}
local CATEGORY_NAME_FIELD = {
    sta  = "staName",
    stat = "statName",
    crit = "critName",
    mast = "mastName",
}
local CATEGORY_SOURCE_FIELD = {
    sta  = "staSource",
    stat = "statSource",
    crit = "critSource",
    mast = "mastSource",
}

local function BuildCategorySourceLines(key)
    local nameField = CATEGORY_NAME_FIELD[key]
    local sourceField = CATEGORY_SOURCE_FIELD[key]
    local lines = {}
    local seen = {}
    local unknown = {}
    local roster, order = ARC:GetDisplayRoster()
    for _, fullName in ipairs(order) do
        local e = roster[fullName]
        local visible = e and e.online ~= false and e.auraDataAvailable
        local buffName = visible and e[nameField]
        local sourceName = visible and e[sourceField]
        local signature = sourceName and buffName and (sourceName .. "\031" .. buffName)
        if signature and not seen[signature] then
            seen[signature] = true
            local sourceEntry = roster[sourceName]
            local displayName = sourceEntry and sourceEntry.name or sourceName
            local r, g, b = ClassColor(sourceEntry and sourceEntry.class)
            lines[#lines + 1] = {
                text = string.format("%s - %s", displayName, buffName), r = r, g = g, b = b,
            }
        elseif buffName and not sourceName and not unknown[buffName] then
            unknown[buffName] = true
            lines[#lines + 1] = {
                text = L("Unknown source - %s", buffName), r = 0.6, g = 0.6, b = 0.6,
            }
        end
    end
    table.sort(lines, function(a, b) return a.text < b.text end)
    return lines
end

local function AttachCategoryTooltip(hit, key)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L(CATEGORY_TITLES[key]), 1, 1, 1)
        local lines = BuildCategorySourceLines(key)
        if #lines == 0 then
            GameTooltip:AddLine(L("No source in raid yet"), 0.6, 0.6, 0.6)
        end
        for _, line in ipairs(lines) do GameTooltip:AddLine(line.text, line.r, line.g, line.b) end
        local roster, order = ARC:GetDisplayRoster()
        local missing, unknown = {}, 0
        for _, name in ipairs(order) do
            local e = roster[name]
            if e.online == false or not e.auraDataAvailable then unknown = unknown + 1
            elseif not e[key] then missing[#missing+1] = e.name or name end
        end
        if #missing > 0 then GameTooltip:AddLine(L("Missing buff: %s",table.concat(missing,", ")),1,0.65,0.4,true) end
        if unknown > 0 then GameTooltip:AddLine(L("Unverified players: %d",unknown),0.8,0.8,0.8) end
        GameTooltip:Show()
    end)
    hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function CreateHeader(parent)
    local header = CreateFrame("Frame", nil, parent)
    header:SetSize(CONTENT_WIDTH, HEADER_HEIGHT)
    header.labels, header.hits = {}, {}
    local bg = Band(header,0.12,0.16,0.19,0.8)
    bg:SetAllPoints()
    for _, col in ipairs(COLS) do
        if col.label ~= "" then
            local fs = Label(header, "GameFontNormalSmall",col.justify or "CENTER")
            fs:SetText(L(col.label))
            fs.localeKey, fs.column = col.label, col
            header.labels[#header.labels + 1] = fs
        end
        if CATEGORY_TITLES[col.key] then
            local hit = CreateFrame("Frame", nil, header)
            hit:SetPoint("TOPLEFT", col.x, 0)
            hit:SetSize(col.w, HEADER_HEIGHT)
            AttachCategoryTooltip(hit, col.key)
            header.hits[col.key] = hit
        end
    end
    header.line = Band(header,0.5,0.8,0.9,0.32)
    header.line:SetPoint("BOTTOMLEFT")
    header.line:SetPoint("BOTTOMRIGHT")
    header.line:SetHeight(1)
    return header
end

local function SetRoleIcon(tex, role)
    tex:SetVertexColor(1, 1, 1, 1)
    tex:SetDesaturated(false)
    tex:SetAlpha(1)
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then
        -- This is the atlas used by Blizzard's MoP compact-unit frames. The
        -- old UI-LFG-ICON-ROLES texture has different geometry and appeared
        -- offset/cropped when combined with the small-circle coordinates.
        tex:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
        local ok = pcall(function()
            tex:SetTexCoord(GetTexCoordsForRoleSmallCircle(role))
        end)
        if not ok then
            tex:SetTexture(nil)
            tex:Hide()
            if tex.backdrop then tex.backdrop:Hide() end
            return
        end
        tex:Show()
        if tex.backdrop then tex.backdrop:Show() end
    else
        tex:SetTexture(nil)
        tex:Hide()
        if tex.backdrop then tex.backdrop:Hide() end
    end
end

local function SetReadyIcon(tex, status)
    tex:SetVertexColor(1, 1, 1, 1)
    tex:SetDesaturated(false)
    tex:SetAlpha(1)
    if status == "ready" then
        tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        tex:SetTexCoord(0, 1, 0, 1)
        tex:Show()
        if tex.backdrop then tex.backdrop:Show() end
    elseif status == "notready" then
        tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
        tex:SetTexCoord(0, 1, 0, 1)
        tex:Show()
        if tex.backdrop then tex.backdrop:Show() end
    elseif status == "waiting" then
        tex:SetTexture("Interface\\RaidFrame\\ReadyCheck-Waiting")
        tex:SetTexCoord(0, 1, 0, 1)
        tex:Show()
        if tex.backdrop then tex.backdrop:Show() end
    else
        tex:SetTexture(nil)
        tex:Hide()
        if tex.backdrop then tex.backdrop:Hide() end
    end
end

local function SetPresenceIcon(tex, present, icon)
    tex:SetVertexColor(1, 1, 1, 1)
    if tex.backdrop then tex.backdrop:Show() end
    if present then
        tex:SetTexture(icon or ICON_READY)
        if icon then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        else tex:SetTexCoord(0, 1, 0, 1) end
        tex:SetDesaturated(false)
        tex:SetAlpha(1)
    else
        tex:SetTexture(ICON_MISSING)
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetDesaturated(false)
        tex:SetAlpha(0.9)
    end
end

local function SetUnknownPresenceIcon(tex)
    tex:SetVertexColor(1, 1, 1, 1)
    if tex.backdrop then tex.backdrop:Show() end
    tex:SetTexture(ICON_UNKNOWN)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetDesaturated(false)
    tex:SetAlpha(0.9)
end

local function SetConsumableIcon(tex, entry, key, status)
    if status == "unknown" then
        SetUnknownPresenceIcon(tex)
    elseif status == "missing" then
        SetPresenceIcon(tex, false)
    else
        SetPresenceIcon(tex, true, entry[key .. "Icon"])
        if status == "expiring" then tex:SetVertexColor(1, 0.72, 0.12, 1) end
        if status == "wrong" then tex:SetVertexColor(1, 0.25, 0.25, 1) end
    end
end

local function FormatRemaining(seconds)
    seconds = math.max(0, math.floor((seconds or 0) + 0.5))
    if seconds >= 60 then return math.floor(seconds / 60) .. "m" end
    return seconds .. "s"
end

local function GetEntryVisualState(e)
    if e.online == false then return "offline" end
    if e.dead then return "dead" end
    if e.afk then return "afk" end
    if not e.auraDataAvailable or ((not e.gear or not e.gear.scanned) and e.inspectable == false) then
        return "range"
    end
    if not e.gear or not e.gear.scanned or e.gear.validationPending then return "waiting" end
    return "normal"
end

local function ApplyRowVisualState(row, e, index, result)
    local state = GetEntryVisualState(e)
    Show(row.stripe, result ~= "good")
    if result == "bad" then row.stripe:SetVertexColor(1,0.29,0.26,1)
    elseif state == "range" then row.stripe:SetVertexColor(0.7,0.75,0.8,1)
    else row.stripe:SetVertexColor(1,0.76,0.24,1) end
    row:SetAlpha(1)
    if state == "offline" then
        row.bg:SetVertexColor(0.35, 0.35, 0.35, 0.22)
        row:SetAlpha(0.32)
    elseif state == "dead" then
        row.bg:SetVertexColor(0.9, 0.08, 0.08, 0.22)
        row:SetAlpha(0.88)
    elseif state == "afk" then
        row.bg:SetVertexColor(1, 0.48, 0.05, 0.2)
        row:SetAlpha(0.9)
    elseif state == "range" then
        row.bg:SetVertexColor(0.55, 0.55, 0.55, 0.13)
        row:SetAlpha(0.68)
    elseif state == "waiting" then
        row.bg:SetVertexColor(1, 0.72, 0.08, 0.16)
        row:SetAlpha(0.92)
    elseif result == "bad" then
        row.bg:SetVertexColor(1, 0.28, 0.24, 0.065)
    elseif index % 2 == 0 then
        row.bg:SetVertexColor(1, 1, 1, 0.035)
    else
        row.bg:SetVertexColor(1, 1, 1, 0)
    end
end

--=============================================================================
-- TOOLTIP BUFF-TEXT SCANNING
-- Reads the EXACT tooltip text (e.g. "+300 Intellect and 300 Stamina") for a
-- unit's flask/food buff. Only ever called while a tooltip is being shown
-- (i.e. on hover), never during the once-a-second refresh, so it costs
-- nothing the rest of the time.
--=============================================================================

local ARCScanTip = CreateFrame("GameTooltip", "ARCScanTooltip", nil, "GameTooltipTemplate")

local function GetBuffTooltipDetailUnsafe(unit, matchName)
    if not unit or not matchName or not UnitExists(unit) then return nil end
    for i = 1, 40 do
        local name = UnitBuff(unit, i)
        if not name then break end
        if name == matchName then
            ARCScanTip:SetOwner(UIParent, "ANCHOR_NONE")
            ARCScanTip:ClearLines()
            ARCScanTip:SetUnitBuff(unit, i)
            local detail = nil
            for line = 2, ARCScanTip:NumLines() do
                local fs = _G["ARCScanTooltipTextLeft" .. line]
                local text = fs and fs:GetText()
                if text and text ~= "" then
                    detail = detail and (detail .. " " .. text) or text
                end
            end
            ARCScanTip:Hide()
            return detail
        end
    end
    return nil
end

--=============================================================================
-- RIGHT-CLICK CONTEXT MENU (Whisper / Inspect / Remind)
--=============================================================================

local function GetBuffTooltipDetail(unit, matchName)
    local ok, detail = pcall(GetBuffTooltipDetailUnsafe, unit, matchName)
    pcall(ARCScanTip.Hide, ARCScanTip)
    return ok and detail or nil
end

function ARC:GetConfirmedIssueTags(e)
    local tags = {}
    local flaskStatus, flaskLeft = self:GetConsumableStatus(e, "flask")
    local foodStatus, foodLeft = self:GetConsumableStatus(e, "food")
    if flaskStatus == "missing" then tags[#tags + 1] = "flask"
    elseif flaskStatus == "wrong" then tags[#tags + 1] = L("wrong main-stat flask")
    elseif flaskStatus == "expiring" then tags[#tags + 1] = "flask <" .. FormatRemaining(flaskLeft) end
    if foodStatus == "missing" then tags[#tags + 1] = "food"
    elseif foodStatus == "expiring" then tags[#tags + 1] = "food <" .. FormatRemaining(foodLeft) end
    if e.gear and e.gear.scanned and (e.gear.issueCount or 0) > 0 then
        tags[#tags + 1] = "gear (" .. e.gear.issueCount .. " issue" .. (e.gear.issueCount == 1 and "" or "s") .. ")"
    end
    if select(2, self:GetTalentStatus(e)) == "bad" then tags[#tags + 1] = "talents" end
    if select(2, self:GetSelfBuffStatus(e)) == "bad" then tags[#tags + 1] = "class readiness" end
    if select(2, self:GetHealthstoneStatus(e)) == "bad" then tags[#tags + 1] = "Healthstone" end
    return tags
end

-- Sends one private, concise list containing confirmed personal issues only.
function ARC:RemindPlayer(e)
    if not e or not e.name then return end
    if e.online == false then
        print("|cff33ff99ARC:|r " .. L("Cannot remind %s while they are offline.", e.name))
        return
    end
    local issues = self:GetConfirmedIssueTags(e)
    if #issues == 0 then
        print("|cff33ff99ARC:|r " .. L("No confirmed personal issues for %s.", e.name))
        return
    end
    local msg = L("ARC reminder: %s. Please fix before pull.", table.concat(issues, ", "))
    SendChatMessage(msg, "WHISPER", nil, e.fullName or e.name)
    print("|cff33ff99ARC:|r " .. L("Reminder sent to %s.", e.name))
end

local ARCRowDropDown = CreateFrame("Frame", "ARCRowDropDown", UIParent, "UIDropDownMenuTemplate")

local function BuildPlayerMenu(e)
    local isSelf = e.unit and UnitIsUnit(e.unit, "player")
    local menu = {
        { text = e.name, isTitle = true, notCheckable = true },
    }
    if not isSelf then
        menu[#menu + 1] = {
            text = L("Whisper"),
            notCheckable = true,
            func = function() ChatFrame_SendTell(e.fullName or e.name, DEFAULT_CHAT_FRAME) end,
        }
        menu[#menu + 1] = {
            text = L("Inspect"),
            notCheckable = true,
            func = function()
                if e.unit and UnitExists(e.unit) then InspectUnit(e.unit) end
            end,
        }
        menu[#menu + 1] = {
            text = L("Remind (confirmed issues)"),
            notCheckable = true,
            func = function() ARC:RemindPlayer(e) end,
        }
    end
    local checkItem = ARC.CreatePlayerCheckMenuItem and ARC:CreatePlayerCheckMenuItem(e.unit, e.fullName)
    if checkItem then menu[#menu + 1] = checkItem end
    menu[#menu + 1] = { text = L("Close menu"), notCheckable = true }
    return menu
end

local function AddGearTooltip(e)
    local gear = e.gear
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L("Gear check"), 1, 0.82, 0)
    if e.professionsKnown and type(e.professions) == "table" and
        (e.professionSource ~= "comm" or (e.professionAt and GetTime() - e.professionAt <= 120)) then
        local names, catalog = {}, ARC.GEAR_RULES and ARC.GEAR_RULES.professions or {}
        for id in pairs(e.professions) do names[#names + 1] = catalog[id] or tostring(id) end
        table.sort(names)
        GameTooltip:AddLine(L("Professions: %s", #names > 0 and table.concat(names, ", ") or L("none reported")), 0.7, 0.85, 1, true)
    end
    if not gear or not gear.scanned then
        GameTooltip:AddLine(L("Waiting for inspect data"), 0.6, 0.6, 0.6)
        return
    end

    local minLevel = (ARC_DB and ARC_DB.minItemLevel) or 450
    if gear.issueCount == 0 and gear.auditComplete then
        GameTooltip:AddLine(L("No issues found under ARC gear rules"), 0.2, 1, 0.2)
    end
    if (gear.missingGems or 0) > 0 then
        GameTooltip:AddLine(L("Missing gems: %d (%s)", gear.missingGems,
            LocalizedList(gear.missingGemSlots)), 1, 0.25, 0.25, true)
    end
    if #(gear.missingEnchants or {}) > 0 then
        GameTooltip:AddLine(L("Missing enchants: %s", LocalizedList(gear.missingEnchants)), 1, 0.25, 0.25, true)
    end
    for _, text in ipairs(gear.badGems or {}) do GameTooltip:AddLine(D(text), 1, 0.35, 0.2, true) end
    for _, text in ipairs(gear.badEnchants or {}) do GameTooltip:AddLine(D(text), 1, 0.35, 0.2, true) end
    for _, text in ipairs(gear.professionIssues or {}) do GameTooltip:AddLine(D(text), 1, 0.35, 0.2, true) end
    for _, text in ipairs(gear.unverified or {}) do GameTooltip:AddLine(L("Unverified: %s", D(text)), 1, 0.78, 0.2, true) end
    if #(gear.wrongPrimary or {}) > 0 then
        GameTooltip:AddLine(L("Wrong primary stat (expected %s):", gear.expectedPrimary or "?"), 1, 0.35, 0.2)
        for _, text in ipairs(gear.wrongPrimary) do
            GameTooltip:AddLine("  " .. D(text), 1, 0.5, 0.35, true)
        end
    end
    if #(gear.lowItems or {}) > 0 then
        GameTooltip:AddLine(L("Items below %d:", minLevel), 1, 0.35, 0.2)
        for _, item in ipairs(gear.lowItems) do
            GameTooltip:AddLine(string.format("  %s: %s (iLvl %d)", L(item.label), item.name, item.ilvl), 1, 0.5, 0.35, true)
        end
    end
    if #(gear.missingItems or {}) > 0 then
        GameTooltip:AddLine(L("Empty required slots: %s", LocalizedList(gear.missingItems)), 1, 0.25, 0.25, true)
    end
end

local function CreateRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(CONTENT_WIDTH, ROW_HEIGHT)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetTexture(1, 1, 1, 1)
    if index % 2 == 0 then
        row.bg:SetVertexColor(1, 1, 1, 0.03)
    else
        row.bg:SetVertexColor(1, 1, 1, 0)
    end

    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetTexture(1, 1, 1, 0.08)

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetPoint("BOTTOMLEFT", 0, 0)
    row.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    row.divider:SetHeight(1)
    row.divider:SetTexture(1, 1, 1, 0.05)

    row.stripe = Band(row,1,1,1,1)
    row.stripe:SetDrawLayer("BORDER",1)
    row.stripe:SetPoint("TOPLEFT",0,-2)
    row.stripe:SetPoint("BOTTOMLEFT",0,2)
    row.stripe:SetWidth(3)
    row.selection = Band(row,0.27,0.84,0.8,0.16)
    row.selection:SetDrawLayer("BORDER")
    row.selection:SetAllPoints()
    row.selection:Hide()
    row.separators = {}
    for _, x in ipairs({ 189, 285, 461, 623, 779 }) do
        local line = Band(row,0.68,0.78,0.85,0.12)
        line:SetPoint("TOPLEFT",x,0)
        line:SetSize(1,ROW_HEIGHT)
        row.separators[x] = line
    end
    row.icons = {}
    row.textFields = {}

    for _, col in ipairs(COLS) do
        if col.kind == "icon" then
            local size = col.iconSize or 16
            local tex = row:CreateTexture(nil, "ARTWORK")
            tex:SetSize(size, size)
            tex:SetPoint("LEFT", col.x + (col.w - size) / 2, 0)
            row[col.key] = tex
            row.icons[col.key] = tex
        else
            local fs = Label(row, col.key == "name" and "GameFontNormalSmall" or "GameFontHighlightSmall", col.justify)
            fs.column = col
            row[col.key] = fs
            row.textFields[#row.textFields + 1] = fs
        end
    end

    row.passes = {}
    for _, key in ipairs({"gear","tal","selfBuff","hs"}) do
        local mark = row:CreateTexture(nil,"OVERLAY")
        mark:SetPoint("CENTER",row[key],"CENTER")
        mark:SetSize(14,14)
        mark:SetTexture(ICON_READY)
        mark:SetAlpha(0.82)
        mark:Hide()
        row.passes[key],row[key].passMark = mark,mark
    end
    row.result = row:CreateTexture(nil,"OVERLAY")
    row.result:SetSize(15,15)
    row.result:SetPoint("LEFT",196,0)
    row.result:Hide()

    local healthHover = CreateFrame("Frame", nil, row)
    healthHover:SetPoint("TOPLEFT", row, "TOPLEFT", COLUMN.arc.x, 0)
    healthHover:SetSize(COLUMN.arc.w, ROW_HEIGHT)
    healthHover:EnableMouse(true)
    row.healthHover = healthHover
    healthHover:SetScript("OnEnter", function(self)
        local e = row.fullName and ARC:GetDisplayEntry(row.fullName)
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("ARC - " .. (e.name or row.fullName), 1, 1, 1)
        GameTooltip:AddLine(L("Version: %s", e.arcVersion or L("Not detected")), 0.8, 0.8, 0.8)
        local tone, data, age = ARC:GetConnectionHealth(e)
        local function metric(label, value, suffix)
            GameTooltip:AddLine(L("%s: %s", L(label), value and (value .. suffix) or L("Unavailable")), 0.8, 0.8, 0.8)
        end
        metric("Home latency", data and data.home, " ms")
        metric("World latency", data and data.world, " ms")
        metric("FPS (averaged)", data and data.fps, "")
        if age then GameTooltip:AddLine(L("Health report: %ds ago", math.floor(age)), 0.8, 0.8, 0.8) end
        if e.lastComm and e.hasARC then
            GameTooltip:AddLine(L("Last ARC message: %ds ago", math.floor(math.max(0, GetTime() - e.lastComm))), 0.8, 0.8, 0.8)
        end
        if age and age > 30 then
            GameTooltip:AddLine(L("Stale report; connection loss is not confirmed."), 1, 0.78, 0.2)
        elseif tone == "unknown" then
            GameTooltip:AddLine(L("Connection data unavailable."), 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    healthHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        if not self.fullName then return end
        local e = ARC:GetDisplayEntry(self.fullName)
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.name, 1, 1, 1)
        local visualState = GetEntryVisualState(e)
        if visualState == "offline" then
            GameTooltip:AddLine(L("Status: Offline"), 0.55, 0.55, 0.55)
        elseif visualState == "dead" then
            GameTooltip:AddLine(L("Status: Dead or ghost"), 1, 0.25, 0.25)
        elseif visualState == "afk" then
            GameTooltip:AddLine(L("Status: AFK"), 1, 0.58, 0.18)
        elseif visualState == "range" then
            GameTooltip:AddLine(L("Status: Aura/inspect data out of range"), 0.7, 0.7, 0.7)
        elseif visualState == "waiting" then
            GameTooltip:AddLine(L("Status: Waiting for inspect data"), 1, 0.78, 0.2)
        else
            GameTooltip:AddLine(L("Status: Data available"), 0.3, 1, 0.4)
        end
        if e.specName then GameTooltip:AddLine(e.specName, 0.8, 0.8, 1) end
        if e.specSource == "inspect" then
            GameTooltip:AddLine(L("(spec via inspect - may be stale)"), 0.6, 0.6, 0.6)
        elseif e.specSource == "comm" then
            GameTooltip:AddLine(L("(reported by their ARC)"), 0.6, 0.6, 0.6)
        end
        if e.hasARC then
            GameTooltip:AddLine(L("ARC installed%s", e.arcVersion and L(" - version %s", e.arcVersion) or ""), 0.2, 1, 0.7)
            local versionState = ARC:CompareVersions(e.arcVersion, ARC.VERSION)
            if versionState == -1 then
                if ARC.IS_TEST_BUILD then
                    GameTooltip:AddLine(L("Test build %s",ARC.VERSION),1,0.79,0.36)
                else
                    GameTooltip:AddLine(L("Outdated ARC: update to %s", ARC.VERSION), 1, 0.3, 0.2)
                end
            elseif versionState == 1 then
                GameTooltip:AddLine(L("Newer than this ARC client"), 0.3, 0.8, 1)
            elseif versionState == nil then
                GameTooltip:AddLine(L("Version could not be compared"), 1, 0.78, 0.2)
            end
        else
            GameTooltip:AddLine(L("ARC not detected"), 0.55, 0.55, 0.55)
        end

        if e.lastAuraScan then GameTooltip:AddLine(L("Aura scan: %ds ago", math.floor(math.max(0, GetTime() - e.lastAuraScan))), 0.7, 0.8, 0.9) end
        if e.gear and e.gear.scannedAt then GameTooltip:AddLine(L("Gear scan: %ds ago", math.floor(math.max(0, GetTime() - e.gear.scannedAt))), 0.7, 0.8, 0.9) end
        if e.lastComm and e.hasARC then GameTooltip:AddLine(L("Last ARC message: %ds ago", math.floor(math.max(0, GetTime() - e.lastComm))), 0.7, 0.8, 0.9) end

        if e.auraDataAvailable and e.flask then
            local flaskName = e.flaskName
            if flaskName then
                local detail = GetBuffTooltipDetail(e.unit, flaskName)
                GameTooltip:AddLine(flaskName .. (detail and (" - " .. detail) or ""), 0.6, 0.9, 1)
            end
            local status, remaining = ARC:GetConsumableStatus(e, "flask")
            if status == "wrong" then
                GameTooltip:AddLine(L("Wrong main-stat flask: %s; expected %s", e.flaskStat, ARC.SPEC_PRIMARY[e.specID]), 1, 0.25, 0.25)
            end
            if remaining then
                GameTooltip:AddLine(L("Flask remaining: %s", FormatRemaining(remaining)), status == "expiring" and 1 or 0.7,
                    status == "expiring" and 0.65 or 0.9, status == "expiring" and 0.15 or 0.7)
            end
        end
        if e.auraDataAvailable and e.food then
            local foodName = e.foodName
            local detail = foodName and GetBuffTooltipDetail(e.unit, foodName)
            GameTooltip:AddLine(L("Food: %s", detail or foodName or "Well Fed"), 1, 0.82, 0)
            local status, remaining = ARC:GetConsumableStatus(e, "food")
            if remaining then
                GameTooltip:AddLine(L("Food remaining: %s", FormatRemaining(remaining)), status == "expiring" and 1 or 0.7,
                    status == "expiring" and 0.65 or 0.9, status == "expiring" and 0.15 or 0.7)
            end
        end

        local raidBuffs = {}
        if e.staName then raidBuffs[#raidBuffs + 1] = e.staName end
        if e.statName then raidBuffs[#raidBuffs + 1] = e.statName end
        if e.critName then raidBuffs[#raidBuffs + 1] = e.critName end
        if e.mastName then raidBuffs[#raidBuffs + 1] = e.mastName end
        if e.auraDataAvailable and #raidBuffs > 0 then
            GameTooltip:AddLine(L("Raid buffs: %s", table.concat(raidBuffs, ", ")), 0.7, 0.9, 0.7)
        end

        if e.ilvlApprox then
            GameTooltip:AddLine(L("Item level is an estimate (no ARC on their end)"), 0.6, 0.6, 0.6)
        end
        if e.hasARC and e.durPct then
            GameTooltip:AddLine(L("Durability: %d%% average, %d%% lowest item",
                e.durPct, e.durWorst or e.durPct), 0.8, 0.8, 0.8)
        else
            GameTooltip:AddLine(L("Durability unavailable - the WoW API exposes no remote value or reliable estimate"), 0.6, 0.6, 0.6, true)
        end
        AddGearTooltip(e)
        if ARC.GetTalentStatus then
            local status, tone, details = ARC:GetTalentStatus(e)
            GameTooltip:AddLine(L("Talents: %s", status), 1, 0.82, 0)
            for _, detail in ipairs(details) do GameTooltip:AddLine(D(detail), 1, tone == "bad" and 0.25 or 0.78, 0.2, true) end
        end
        if ARC.GetSelfBuffStatus then
            local status, tone, details = ARC:GetSelfBuffStatus(e)
            GameTooltip:AddLine(L("Self / tank / pet readiness: %s", status), 1, 0.82, 0)
            for _, detail in ipairs(details) do GameTooltip:AddLine(D(detail), 1, tone == "bad" and 0.25 or 0.78, 0.2, true) end
        end
        if ARC.GetHealthstoneStatus then
            local _, tone, detail = ARC:GetHealthstoneStatus(e)
            GameTooltip:AddLine(D(detail), 1, tone == "bad" and 0.25 or 0.78, 0.2, true)
        end
        GameTooltip:AddLine(" ")
        if e.demo then
            GameTooltip:AddLine(L("Temporary demo data"), 0.3, 0.8, 1)
        else
            GameTooltip:AddLine(L("Right-click for options"), 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local function RowClick(_, button)
        local e = row.fullName and ARC:GetDisplayEntry(row.fullName)
        if not e then return end
        GameTooltip:Hide()
        if button == "LeftButton" then
            ARC:SelectRosterPlayer(row.fullName)
        elseif button == "RightButton" and not e.demo then
            EasyMenu(BuildPlayerMenu(e), ARCRowDropDown, "cursor", 0, 0, "MENU")
        end
    end
    row:SetScript("OnMouseUp",RowClick)
    healthHover:SetScript("OnMouseUp",RowClick)

    return row
end

local BACKDROP_INFO = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    tile = false, edgeSize = 1,
    insets = { left=1, right=1, top=1, bottom=1 },
}

function ARC:GetWindowOpacity()
    local value = tonumber(ARC_DB and ARC_DB.windowOpacity) or 0.7
    return math.max(0.2, math.min(1, value))
end

function ARC:ApplyWindowOpacity(value)
    local alpha = tonumber(value) or self:GetWindowOpacity()
    alpha = math.max(0.2, math.min(1, alpha))
    local f = self.frame
    if not f then return alpha end
    if f.SetBackdropColor then pcall(f.SetBackdropColor, f, 0, 0, 0, alpha) end
    if f.backdrop and f.backdrop ~= f and f.backdrop.SetBackdropColor then
        pcall(f.backdrop.SetBackdropColor, f.backdrop, 0, 0, 0, alpha)
    end
    return alpha
end

function ARC:SetWindowOpacity(value)
    value = tonumber(value)
    if not value then return false end
    value = math.max(0.2, math.min(1, value))
    ARC_DB.windowOpacity = value
    self:ApplyWindowOpacity(value)
    return true
end

local function ApplyDefaultSkin(f, opacity)
    if not f.SetBackdrop then return end
    f:SetBackdrop(BACKDROP_INFO)
    f:SetBackdropColor(0, 0, 0, opacity or ARC:GetWindowOpacity())
    f:SetBackdropBorderColor(0.23,0.29,0.32,1)
end

local ELVUI_BORDERED_ICONS = { "ready", "role", "spec", "flask", "food", "sta", "stat", "crit", "mast" }

local function ApplyElvUIFont(fontString, E, size)
    if not fontString or not fontString.FontTemplate then return end
    local font = E.media and E.media.normFont
    pcall(fontString.FontTemplate, fontString, font, size)
end

-- The report modules above this file in the MoP TOC build their windows
-- lazily, after all modules have loaded. Keep the shared widgets here so
-- a cached TOC can still display them after a reload.
local UI = { Band=Band, RoleIcon=SetRoleIcon }
I.UI = UI
local TONES = {
    good={0.38,0.90,0.80}, warn={1,0.79,0.36}, bad={1,0.52,0.47},
    muted={0.67,0.76,0.80}, normal={0.91,0.94,0.96},
}
function UI.Color(label, tone)
    label:SetTextColor(unpack(TONES[tone] or TONES.normal))
end

-- Keep the same thresholds and colors on both sides of a shared report.
function UI.IdleTone(percent)
    if not percent or percent < 0 then return "muted" end
    return percent <= 5 and "good" or percent <= 30 and "warn" or "bad"
end

function UI.Font(frame, label, size)
    if not label then return end
    frame.arcFonts = frame.arcFonts or {}
    frame.arcFonts[label] = size or 11
    if frame.arcFontEngine then ApplyElvUIFont(label,frame.arcFontEngine,size or 11) end
    return label
end

function UI.SkinFonts(frame, engine)
    if not engine or not engine.media or not engine.media.normFont then return end
    frame.arcFontEngine = engine
    for label,size in pairs(frame.arcFonts or {}) do ApplyElvUIFont(label,engine,size) end
end

function UI.Label(frame, parent, size, align)
    return UI.Font(frame,Label(parent, size and size >= 13 and "GameFontNormal" or nil,align),size)
end

function UI.Fit(frame, width, height)
    local w,h = GetScreenWidth and GetScreenWidth(), GetScreenHeight and GetScreenHeight()
    local scale = math.min(1, w and w/(width+20) or 1, h and h/(height+20) or 1)
    if scale ~= frame.arcScale then frame:SetScale(scale); frame.arcScale = scale end
end

function UI.Title(frame, embedded)
    if not embedded then ApplyDefaultSkin(frame,0.94) end
    local bar = Band(frame,0.07,0.10,0.13,0.86)
    bar:SetPoint("TOPLEFT",1,-1)
    bar:SetPoint("TOPRIGHT",-1,-1)
    bar:SetHeight(40)
    local title = UI.Label(frame,frame,13)
    title:SetPoint("TOPLEFT",14,-13)
    UI.Color(title,"good")
    frame.title = title
    return title
end

function UI.Strip(parent, y, height, inset)
    local bg = Band(parent,0.18,0.27,0.32,0.48)
    bg:SetPoint("TOPLEFT",inset or 12,-y)
    bg:SetPoint("TOPRIGHT",-(inset or 12),-y)
    bg:SetHeight(height)
    return bg
end

-- A small child frame keeps the active indicator above native button art
-- even when an ElvUI button handler strips its original textures.
function UI.Indicator(button, tone)
    local layer = CreateFrame("Frame",nil,button)
    layer:SetPoint("BOTTOMLEFT",4,0)
    layer:SetPoint("BOTTOMRIGHT",-4,0)
    layer:SetHeight(2)
    local line = layer:CreateTexture(nil,"OVERLAY")
    line:SetAllPoints()
    line:SetTexture(1,1,1,1)
    line:SetVertexColor(unpack(TONES[tone or "good"]))
    return line
end

function UI.SortHeader(button, label, selected, descending)
    button.label:SetText(label .. (selected and (descending and " v" or " ^") or ""))
    UI.Color(button.label, selected and "good" or "muted")
    if not button.indicator then
        button.indicator = UI.Indicator(button)
        button:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
    end
    Show(button.indicator,selected)
end

function UI.HoverRow(row)
    local highlight = row:CreateTexture(nil,"ARTWORK")
    highlight:SetAllPoints()
    highlight:SetTexture(0.30,0.86,0.81,0.10)
    highlight:Hide()
    row:EnableMouse(true)
    row:SetScript("OnEnter",function() highlight:Show() end)
    row:SetScript("OnLeave",function() highlight:Hide() end)
    row:HookScript("OnHide",function() highlight:Hide() end)
    row.highlight = highlight
end

function UI.HideTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

function UI.Progress(parent, width)
    local track = Band(parent,0.35,0.44,0.49,0.46)
    track:SetSize(width,4)
    local fill = parent:CreateTexture(nil,"ARTWORK")
    fill:SetPoint("LEFT",track,"LEFT")
    fill:SetHeight(4)
    fill:SetTexture(0.32,0.89,0.76,1)
    return track,fill
end

function ARC:SkinRowElvUI(row, E)
    if not row or row.elvuiSkinned then return end
    E = E or self.elvuiEngine
    if not E or not E.media then return end

    -- ElvUI 2.76 creates texture backdrops as child frames. At frame level 0
    -- those frames land on the same level as the row and can cover every icon.
    -- Raise the row first so the generated backdrop sits one level below its
    -- role/spec/buff textures instead of drawing over them.
    if row.GetFrameLevel and row.SetFrameLevel then
        local parent = row.GetParent and row:GetParent()
        local parentLevel = parent and parent.GetFrameLevel and parent:GetFrameLevel() or 0
        if row:GetFrameLevel() <= parentLevel then row:SetFrameLevel(parentLevel + 2) end
    end

    local blank = E.media.blankTex or "Interface\\Buttons\\WHITE8X8"
    local border = E.media.bordercolor or { 0, 0, 0 }
    local value = E.media.rgbvaluecolor or { 0.2, 0.8, 1 }

    row.bg:SetTexture(blank)
    row.highlight:SetTexture(blank)
    row.highlight:SetVertexColor(value[1] or 1, value[2] or 1, value[3] or 1, 0.10)
    row.divider:SetTexture(blank)
    row.divider:SetVertexColor(border[1] or 0, border[2] or 0, border[3] or 0, 0.45)

    for _, fontString in ipairs(row.textFields or {}) do
        ApplyElvUIFont(fontString, E, 11)
    end

    for _, key in ipairs(ELVUI_BORDERED_ICONS) do
        local texture = row.icons and row.icons[key]
        -- ElvUI 2.76 implements texture backdrops as child Frames. On this
        -- client those frames render above parent-owned texture regions and
        -- leave only empty black squares visible. Do not frame roster icons;
        -- also hide backdrops created by an earlier skin attempt this session.
        if texture and texture.backdrop then
            texture.backdrop:Hide()
            texture.backdrop = nil
        end
        if texture and texture.SetDrawLayer then texture:SetDrawLayer("OVERLAY", 1) end
    end

    row.elvuiSkinned = true
end

-- Attempts to skin the ARC window with ElvUI's own Skins module so it
-- matches the rest of the ElvUI-skinned UI. Completely optional and safe if
-- ElvUI isn't installed, or if its Skins API differs on a given fork/version.
--
-- Every optional ElvUI operation is isolated with pcall. A fork missing one
-- button/font helper must not undo a successfully applied main-frame template.
function ARC:TrySkinElvUI()
    local f = ARC.frame
    if not f then return end
    if f.elvuiSkinned then self:ApplyWindowOpacity(); return end
    if not (IsAddOnLoaded and IsAddOnLoaded("ElvUI")) then return end
    if not ElvUI then return end

    local E = ElvUI[1]
    if not E or not E.GetModule then return end

    local moduleOK, S = pcall(E.GetModule, E, "Skins")
    if not moduleOK then S = nil end

    -- ElvUI 2.76 exposes its frame templates directly through the widget
    -- toolkit. Some later forks additionally provide Skins:HandleFrame, so
    -- retain that as a fallback instead of requiring it.
    local frameOK = false
    if f.SetTemplate then
        frameOK = pcall(f.SetTemplate, f, "Transparent")
    elseif S and S.HandleFrame then
        frameOK = pcall(S.HandleFrame, S, f)
    end
    if not frameOK then
        -- Core skin failed - leave the default ~70%-opacity skin in place
        -- (it's already applied from BuildMainFrame) and try again next
        -- time ARC shows, in case ElvUI just wasn't fully ready yet.
        return
    end

    f.elvuiSkinned = true
    ARC.elvuiActive = true
    ARC.elvuiEngine = E

    if f.header and f.header.SetTemplate then
        pcall(f.header.SetTemplate, f.header, "Default", true)
    end

    local border = E.media and E.media.bordercolor or { 0, 0, 0 }
    local value = E.media and E.media.rgbvaluecolor or { 0.2, 0.8, 1 }
    local blank = E.media and E.media.blankTex or "Interface\\Buttons\\WHITE8X8"
    if f.header and f.header.line then
        f.header.line:SetTexture(blank)
        f.header.line:SetVertexColor(border[1] or 0, border[2] or 0, border[3] or 0, 0.8)
    end

    ApplyElvUIFont(f.title, E, 13)
    if f.title then
        f.title:SetTextColor(value[1] or 1, value[2] or 0.82, value[3] or 0)
    end
    for _, label in ipairs(f.smallLabels) do ApplyElvUIFont(label,E,11) end
    ApplyElvUIFont(f.raidBanner.label, E, 13)
    ApplyElvUIFont(f.detail.text, E, 12)
    if f.header then
        for _, fontString in ipairs(f.header.labels or {}) do
            ApplyElvUIFont(fontString, E, 11)
            fontString:SetTextColor(value[1] or 1, value[2] or 0.82, value[3] or 0)
        end
    end

    if f.closeButton and S and S.HandleCloseButton then
        pcall(S.HandleCloseButton, S, f.closeButton)
    end
    for _, button in ipairs({ f.announce, f.sessionButton, f.readyYes, f.readyNo, f.views.overview, f.views.pull }) do
        if S and S.HandleButton then pcall(S.HandleButton, S, button) end
        if button.GetFontString then ApplyElvUIFont(button:GetFontString(), E, 11) end
    end
    if f.rosterScroll and S and S.HandleScrollBar then
        local scrollName = f.rosterScroll:GetName()
        local bar = scrollName and _G[scrollName .. "ScrollBar"]
        if bar then pcall(S.HandleScrollBar, S, bar) end
    end

    for _, row in ipairs(f.rows or {}) do
        self:SkinRowElvUI(row, E)
    end
    self:ApplyWindowOpacity()
end

function ARC:CanRespondReadyCheck()
    if self.demoRoster or not self.readyCheckActive or self.readyCheckResponded or not ConfirmReadyCheck or not GetReadyCheckStatus then return false end
    if self.readyCheckExpiresAt and GetTime() >= self.readyCheckExpiresAt then return false end
    local seconds = GetReadyCheckSecondsLeft()
    if seconds ~= nil and seconds <= 0 then return false end
    return GetReadyCheckStatus("player") == "waiting"
end

function ARC:UpdateReadyButtons()
    local f = self.frame
    if not f or not f.readyYes then return end
    local canReply = self:CanRespondReadyCheck()
    for _, button in ipairs({ f.readyYes, f.readyNo }) do
        if canReply then button:Enable() else button:Disable() end
        Show(button.accent,canReply)
    end
end

function ARC:RespondReadyCheck(ready)
    if not self:CanRespondReadyCheck() then self:UpdateReadyButtons(); return end
    -- Legacy MoP API uses 1 for ready and nil for not ready (not numeric 0).
    -- Only this hardware-click callback sends a response; never auto-answer.
    self.readyCheckResponded = true
    local ok = pcall(ConfirmReadyCheck, ready and 1 or nil)
    if not ok then
        self.readyCheckResponded = false
        print("|cff33ff99ARC:|r " .. L("Could not respond; use the Blizzard ready-check dialog."))
    elseif ReadyCheckFrame then
        ReadyCheckFrame:Hide()
    end
    self:UpdateReadyButtons()
end

local DEMO_POOLS = {
    TANK = {
        {"Ironwall", "WARRIOR", 73, "Protection", "Interface\\Icons\\Ability_Warrior_DefensiveStance"},
        {"Sunshield", "PALADIN", 66, "Protection", "Interface\\Icons\\Spell_Holy_DevotionAura"},
        {"Graveguard", "DEATHKNIGHT", 250, "Blood", "Interface\\Icons\\Spell_Deathknight_BloodPresence"},
        {"Wildguard", "DRUID", 104, "Guardian", "Interface\\Icons\\Ability_Racial_BearForm"},
    },
    HEALER = {
        {"Dawnprayer", "PRIEST", 257, "Holy", "Interface\\Icons\\Spell_Holy_GuardianSpirit"},
        {"Mistbloom", "MONK", 270, "Mistweaver", "Interface\\Icons\\Spell_Monk_Mistweaver_Spec"},
        {"Tidecaller", "SHAMAN", 264, "Restoration", "Interface\\Icons\\Spell_Nature_MagicImmunity"},
        {"Moonmend", "DRUID", 105, "Restoration", "Interface\\Icons\\Spell_Nature_HealingTouch"},
    },
    DAMAGER = {
        {"Emberveil", "MAGE", 63, "Fire", "Interface\\Icons\\Spell_Fire_FireBolt02"},
        {"Nightstep", "ROGUE", 260, "Combat", "Interface\\Icons\\Ability_BackStab"},
        {"Soulbinder", "WARLOCK", 267, "Destruction", "Interface\\Icons\\Spell_Shadow_RainOfFire"},
        {"Arrowfall", "HUNTER", 254, "Marksmanship", "Interface\\Icons\\Ability_Hunter_FocusedAim"},
        {"Stormfury", "SHAMAN", 263, "Enhancement", "Interface\\Icons\\Spell_Shaman_ImprovedReincarnation"},
        {"Frostbane", "DEATHKNIGHT", 251, "Frost", "Interface\\Icons\\Spell_Deathknight_FrostPresence"},
        {"Lightblade", "PALADIN", 70, "Retribution", "Interface\\Icons\\Spell_Holy_AuraOfLight"},
        {"Starfire", "DRUID", 102, "Balance", "Interface\\Icons\\Spell_Nature_StarFall"},
        {"Mindflare", "PRIEST", 258, "Shadow", "Interface\\Icons\\Spell_Shadow_ShadowWordPain"},
        {"Bladestorm", "WARRIOR", 71, "Arms", "Interface\\Icons\\Ability_Warrior_SavageBlow"},
    },
}

local function PickDemoPlayers(pool, count)
    local copy, result = {}, {}
    for index, player in ipairs(pool) do copy[index] = player end
    for index = #copy, 2, -1 do
        local other = math.random(index)
        copy[index], copy[other] = copy[other], copy[index]
    end
    for index = 1, count do result[#result + 1] = copy[index] end
    return result
end

local function EmptyDemoGear(ilvl)
    return {
        scanned = true, auditComplete = true, validationPending = false, issueCount = 0,
        averageItemLevel = ilvl, missingGems = 0, missingGemSlots = {}, missingEnchants = {},
        badGems = {}, badEnchants = {}, professionIssues = {}, unverified = {},
        wrongPrimary = {}, lowItems = {}, missingItems = {},
    }
end

function ARC:CreateDemoRoster()
    local selected = {}
    for _, player in ipairs(PickDemoPlayers(DEMO_POOLS.TANK, 2)) do selected[#selected + 1] = {player, "TANK"} end
    for _, player in ipairs(PickDemoPlayers(DEMO_POOLS.HEALER, 2)) do selected[#selected + 1] = {player, "HEALER"} end
    for _, player in ipairs(PickDemoPlayers(DEMO_POOLS.DAMAGER, 6)) do selected[#selected + 1] = {player, "DAMAGER"} end

    local roster, order, now = {}, {}, GetTime()
    for index, choice in ipairs(selected) do
        local player, role = choice[1], choice[2]
        local key = player[1] .. "-Demo"
        local online, dead, afk = index ~= 10, index == 9, index == 8
        local hasARC = math.random(100) <= 75
        local ilvl = math.random(535, 580)
        local gear = EmptyDemoGear(ilvl)
        if math.random(100) <= 25 then
            gear.issueCount = 1
            gear.lowItems[1] = {label = "Demo slot", name = "Training Item", ilvl = math.random(430, 449)}
        end
        local talentIssue = math.random(100) <= 15
        local selfIssue = math.random(100) <= 15
        local flask, food = math.random(100) > 15, math.random(100) > 18
        local durability = hasARC and math.random(55, 100) or nil
        local ready
        if index ~= 10 then
            ready = math.random(100) <= 78 and "ready" or (math.random(2) == 1 and "notready" or "waiting")
        end
        local e = {
            demo = true, name = player[1], class = player[2], role = role, level = 90,
            guid = "ARC-DEMO-" .. index, online = online, dead = dead, afk = afk,
            auraDataAvailable = online, inspectable = online, ready = ready,
            specID = player[3], specName = player[4], specIcon = player[5], specSource = hasARC and "comm" or "inspect",
            flask = flask, flaskName = flask and "Flask of Demo Power" or nil,
            flaskIcon = "Interface\\Icons\\INV_Alchemy_EndlessFlask_06", flaskExpiresAt = flask and now + math.random(120, 3600) or nil,
            food = food, foodName = food and "Well Fed" or nil,
            foodIcon = "Interface\\Icons\\INV_Misc_Food_100_HardCheese", foodExpiresAt = food and now + math.random(120, 3600) or nil,
            sta = true, staName = "Power Word: Fortitude", staIcon = "Interface\\Icons\\Spell_Holy_WordFortitude",
            stat = true, statName = "Mark of the Wild", statIcon = "Interface\\Icons\\Spell_Nature_Regeneration",
            crit = true, critName = "Arcane Brilliance", critIcon = "Interface\\Icons\\Spell_Holy_MagicalSentry",
            mast = true, mastName = "Blessing of Might", mastIcon = "Interface\\Icons\\Spell_Holy_FistOfJustice",
            ilvl = ilvl, ilvlApprox = not hasARC, durPct = durability,
            durWorst = durability and math.random(35, durability) or nil, hasARC = hasARC,
            arcVersion = hasARC and self.VERSION or nil, lastComm = hasARC and now - math.random(0, 20) or nil,
            gear = gear,
            talents = {source = "self", checkedAt = now, required = 6, complete = true,
                missing = talentIssue and {"Demo tier"} or {}, unknown = {}},
            selfBuffs = {checked = 1, missing = selfIssue and {"Demo self buff"} or {}, problems = {}, unknown = {}},
        }
        if hasARC then
            e.connectionHealth = {at = now - math.random(0, 20), home = math.random(25, 230),
                world = math.random(35, 320), fps = math.random(18, 120)}
        end
        roster[key], order[#order + 1] = e, key
    end
    return roster, order
end

function ARC:LoadDemoRoster()
    self.demoRoster, self.demoOrder = self:CreateDemoRoster()
    self:Show()
    self:Render()
    if self.optionsPanel and self.optionsPanel.refresh then self.optionsPanel.refresh() end
    print("|cff33ff99ARC:|r " .. L("Loaded a temporary random 10-player demo roster."))
end

function ARC:ClearDemoRoster()
    if not self.demoRoster then return false end
    self.demoRoster, self.demoOrder = nil, nil
    if self.optionsPanel and self.optionsPanel.refresh then self.optionsPanel.refresh() end
    if self:IsVisible() then self:Render() end
    return true
end

local SIGNALS = {
    {"offline","Offline"}, {"dead","Dead"}, {"afk","AFK"},
    {"flask","Flask","Interface\\Icons\\INV_Alchemy_EndlessFlask_06"},
    {"food","Food","Interface\\Icons\\INV_Misc_Food_100_HardCheese"},
    {"soon","Soon",ICON_UNKNOWN}, {"gear","Gear","Interface\\Icons\\INV_Chest_Plate04"},
    {"tal","Talents"}, {"selfBuff","Self"}, {"hs","HS","Interface\\Icons\\INV_Stone_04"},
    {"range","Unavailable",ICON_UNKNOWN},
}

local function Small(f, parent, align)
    local fs = Label(parent, "GameFontHighlightSmall", align)
    f.smallLabels[#f.smallLabels+1] = fs
    return fs
end

local function SummaryItem(f, icon)
    local item = CreateFrame("Button",nil,f.summary)
    item:SetHeight(24)
    item:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
    item.icon = item:CreateTexture(nil,"OVERLAY")
    item.icon:SetSize(16,16)
    item.icon:SetPoint("LEFT",5,0)
    item.icon:SetTexture(icon or ICON_MISSING)
    item.label = Small(f,item)
    item.label:SetPoint("LEFT",item.icon,"RIGHT",5,0)
    item:Hide()
    return item
end

local function CreateSummary(f)
    f.summary = CreateFrame("Frame",nil,f)
    f.summary:SetWidth(FRAME_WIDTH-24)
    f.signals, f.buffCoverage = {}, {}
    for _, spec in ipairs(SIGNALS) do
        local item = SummaryItem(f,spec[3])
        item.names = {}
        f.signals[spec[1]] = item
        item:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(self.label:GetText(),1,1,1)
            for _, name in ipairs(self.names) do
                local e = ARC:GetDisplayEntry(name)
                if e then GameTooltip:AddLine(e.name or name, ClassColor(e.class)) end
            end
            GameTooltip:AddLine(L("Click to jump to the next player."),0.7,0.8,0.9)
            GameTooltip:Show()
        end)
        item:SetScript("OnLeave", function() GameTooltip:Hide() end)
        item:SetScript("OnClick", function(self)
            GameTooltip:Hide()
            local nextName = self.names[1]
            for i, name in ipairs(self.names) do
                if f.selectedName == name then nextName = self.names[i+1] or nextName; break end
            end
            if nextName then ARC:SelectRosterPlayer(nextName,true) end
        end)
    end
    for i, key in ipairs(BUFF_KEYS) do
        local item = SummaryItem(f)
        item:SetSize(132,24)
        item:SetPoint("TOPLEFT",(i-1)*136,0)
        AttachCategoryTooltip(item,key)
        item:SetScript("OnClick",function(self)
            if self.firstMissing then ARC:SelectRosterPlayer(self.firstMissing,true) end
        end)
        f.buffCoverage[key] = item
    end
    f.noIssues = Small(f,f.summary)
    f.noIssues:SetPoint("LEFT",5,0)
    f.noIssues:SetTextColor(0.65,0.77,0.79)
    f.answers = Small(f,f.summary,"RIGHT")
    f.answers:SetPoint("RIGHT",-4,0)
    f.answers:SetWidth(214)
    f.answers:SetTextColor(0.83,0.86,0.91)
end

local function CreateFooter(f)
    local detail = CreateFrame("Frame",nil,f)
    f.detail = detail
    detail:SetPoint("BOTTOMLEFT",9,39)
    detail:SetPoint("BOTTOMRIGHT",-9,39)
    detail:SetHeight(35)
    local bg = Band(detail,0.21,0.29,0.34,0.45)
    bg:SetAllPoints()
    detail.icon = detail:CreateTexture(nil,"OVERLAY")
    detail.icon:SetSize(17,17)
    detail.icon:SetPoint("LEFT",6,0)
    detail.text = Label(detail)
    detail.text:SetPoint("LEFT",30,0)
    detail.text:SetWidth(FRAME_WIDTH-64)
    detail.text:SetHeight(33)
    detail.text:SetWordWrap(true)
    detail:EnableMouse(true)
    detail.ShowNotes = function(self)
        if not self.lines then return end
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(self.name,1,1,1)
        for _, line in ipairs(self.lines) do GameTooltip:AddLine(line,0.9,0.92,0.95,true) end
        GameTooltip:Show()
    end
    detail:SetScript("OnEnter",detail.ShowNotes)
    detail:SetScript("OnLeave",function() GameTooltip:Hide() end)

    f.sessionLight = f.sessionButton:CreateTexture(nil,"OVERLAY")
    f.sessionLight:SetTexture(0.32,0.94,0.75,1)
    f.sessionLight:SetSize(5,5)
    f.sessionLight:SetPoint("RIGHT",-7,0)
    f.progress = Band(f,0.35,0.44,0.49,0.46)
    f.progress:SetPoint("LEFT",f.sessionButton,"RIGHT",12,0)
    f.progress:SetSize(74,5)
    f.fill = f:CreateTexture(nil,"ARTWORK")
    f.fill:SetTexture(0.32,0.89,0.76,1)
    f.fill:SetPoint("LEFT",f.progress,"LEFT")
    f.fill:SetHeight(5)
    f.hint = Small(f,f)
    f.hint:SetPoint("LEFT",f.progress,"RIGHT",7,0)
    f.hint:SetWidth(316)
    f.hint:SetWordWrap(true)
    f.clients = Small(f,f,"RIGHT")
    f.clients:SetPoint("RIGHT",f,"BOTTOMRIGHT",-12,20)
    f.clients:SetWidth(145)
    f.clients:SetTextColor(0.54,0.87,0.83)
end

local function BuildMainFrame()
    -- NOTE: no "BackdropTemplate" here on purpose - that mixin didn't exist
    -- until patch 8.0. On 5.4.8, SetBackdrop is a native Frame method, so a
    -- plain frame is all we need (and passing that template name here would
    -- throw a "Unknown template" error on this client).
    local f = CreateFrame("Frame", "ARCFrame", UIParent)
    f:SetSize(FRAME_WIDTH, 200)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not ARC_DB.locked then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ARC_DB.point = { point, "UIParent", relPoint, x, y }
    end)

    -- Always apply the default ~70%-opacity skin as a baseline. If ElvUI is
    -- loaded, ARC:TrySkinElvUI() (called right after this frame is created)
    -- will visually replace it - but the window is never left without a
    -- background, even for one frame or if ElvUI skinning fails.
    ApplyDefaultSkin(f)

    f.smallLabels = {}
    local bar = Band(f,0.07,0.1,0.13,0.68)
    bar:SetPoint("TOPLEFT",1,-1)
    bar:SetPoint("TOPRIGHT",-1,-1)
    bar:SetHeight(41)
    local title = Label(f,"GameFontNormal")
    title:SetPoint("TOPLEFT",13,-13)
    title:SetWidth(221)
    title:SetTextColor(0.4,0.92,0.82)
    f.title = title

    f.views = {}
    local function ViewButton(key,label,x,width)
        local button = CreateFrame("Button",nil,f,"UIPanelButtonTemplate")
        button:SetPoint("TOPLEFT",x,-9)
        button:SetSize(width,25)
        button.label = label
        button.selected = UI.Indicator(button)
        button:SetScript("OnClick",function() ARC:SetRosterView(key) end)
        f.views[key] = button
    end
    ViewButton("overview","Raid overview",237,124)
    ViewButton("pull","Before pull",366,103)
    f.response = Small(f,f,"RIGHT")
    f.response:SetPoint("TOPLEFT",475,-5)
    f.response:SetSize(173,32)
    f.response:SetWordWrap(true)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() ARC:Hide() end)
    f.closeButton = close

    f.readyNo = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.readyNo:SetSize(90, 22)
    f.readyNo:SetPoint("TOPRIGHT", -40, -11)
    f.readyNo:SetText(L("Not Ready"))
    f.readyNo:SetScript("OnClick", function() ARC:RespondReadyCheck(false) end)
    f.readyNo:Disable()
    f.readyYes = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.readyYes:SetSize(78, 22)
    f.readyYes:SetPoint("RIGHT", f.readyNo, "LEFT", -6, 0)
    f.readyYes:SetText(L("Ready"))
    f.readyYes:SetScript("OnClick", function() ARC:RespondReadyCheck(true) end)
    f.readyYes:Disable()
    for _, button in ipairs({f.readyYes,f.readyNo}) do
        local accent = button:CreateTexture(nil,"OVERLAY")
        accent:SetPoint("BOTTOMLEFT",3,0)
        accent:SetPoint("BOTTOMRIGHT",-3,0)
        accent:SetHeight(2)
        if button == f.readyYes then accent:SetTexture(0.35,0.93,0.76,1)
        else accent:SetTexture(1,0.46,0.4,1) end
        accent:Hide()
        button.accent = accent
    end

    local banner = CreateFrame("Button", nil, f)
    banner:SetPoint("TOPLEFT",10,-BANNER_Y)
    banner:SetPoint("TOPRIGHT",-10,-BANNER_Y)
    banner.bg = Band(banner,0,0,0,0)
    banner.bg:SetAllPoints()
    banner.stripe = banner:CreateTexture(nil,"ARTWORK")
    banner.stripe:SetTexture(1,1,1,1)
    banner.stripe:SetPoint("TOPLEFT")
    banner.stripe:SetPoint("BOTTOMLEFT")
    banner.stripe:SetWidth(3)
    banner.icon = banner:CreateTexture(nil,"OVERLAY")
    banner.icon:SetPoint("LEFT",10,0)
    banner.icon:SetSize(21,21)
    banner.label = Label(banner,"GameFontNormal")
    banner.label:SetPoint("LEFT",39,0)
    banner.label:SetWidth(434)
    banner.label:SetWordWrap(true)
    banner.setup = Small(f,banner,"RIGHT")
    banner.setup:SetPoint("RIGHT",-12,0)
    banner.setup:SetWidth(353)
    banner.setup:SetWordWrap(true)
    banner:SetScript("OnClick", function() ARC:OpenRaidOptions() end)
    banner:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine(L("Raid setup"),1,1,1)
        GameTooltip:AddLine(self.setupText or "",0.8,0.85,0.88,true)
        GameTooltip:Show()
    end)
    banner:SetScript("OnLeave",function() GameTooltip:Hide() end)
    f.raidBanner = banner
    CreateSummary(f)

    local scroll = CreateFrame("ScrollFrame", "ARCMainRosterScrollFrame", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -134)
    scroll:SetPoint("BOTTOMRIGHT", -28, FOOTER_HEIGHT)
    local rowsContainer = CreateFrame("Frame", nil, scroll)
    rowsContainer:SetSize(CONTENT_WIDTH, ROW_HEIGHT)
    scroll:SetScrollChild(rowsContainer)
    f.rosterScroll = scroll
    f.rowsContainer = rowsContainer

    f.header = CreateHeader(f)
    f.header:SetPoint("TOPLEFT", 8, -108)

    f.announce = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.announce:SetSize(148, 23)
    f.announce:SetPoint("BOTTOMLEFT", 10, 8)
    f.announce:SetText(L("Announce Missing"))
    f.announce:SetScript("OnClick", function() ARC:AnnounceMissing() end)

    f.sessionButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.sessionButton:SetSize(136, 23)
    f.sessionButton:SetPoint("LEFT", f.announce, "RIGHT", 8, 0)
    f.sessionButton:SetText(L("Session Report"))
    f.sessionButton:SetScript("OnClick", function()
        if ARC.ShowSessionReport then ARC:ShowSessionReport() end
    end)

    CreateFooter(f)

    f.rows = {}
    if ARC.RegisterLocaleRefresh then ARC:RegisterLocaleRefresh(f, function()
        f.readyNo:SetText(L("Not Ready"))
        f.readyYes:SetText(L("Ready"))
        f.announce:SetText(L("Announce Missing"))
        f.view = nil -- retranslate both view buttons and rebuild the visible header
        for _, label in ipairs(f.header.labels or {}) do label:SetText(L(label.localeKey)) end
    end) end
    f:HookScript("OnHide", function()
        -- A new ready check may reuse the same names in a different group.
        -- Only changing views within the open window keeps the selection.
        f.selectedName, f.checks = nil, nil
        f.detail.name, f.detail.lines = nil, nil
        f.rosterScroll:SetVerticalScroll(0)
        wipe(ARC.inspectQueue)
        if ARC.inspectRequest and ARC.inspectRequest.kind == "raid" and not ARC.inspectRequest.startedAt then
            ARC.inspectRequest = nil
        end
    end)
    f:Hide()
    return f
end

--=============================================================================
-- RENDERING
--=============================================================================

function ARC:EnsureRow(i)
    local f = self.frame
    local row = f.rows[i]
    if not row then
        row = CreateRow(f.rowsContainer, i)
        row:SetPoint("TOPLEFT", f.rowsContainer, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", f.rowsContainer, "TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT)
        f.rows[i] = row
        if self.elvuiActive then self:SkinRowElvUI(row) end
    end
    return row
end

local function FormatIlvl(e)
    if not e.ilvl or e.ilvl == 0 then return "-" end
    if e.ilvlApprox then return "~" .. e.ilvl end
    return tostring(e.ilvl)
end

local function FormatDur(e)
    if not e.hasARC or not e.durPct then return "N/A" end
    return (e.durWorst or e.durPct) .. "%"
end

local function FormatGear(e)
    if e.gearChanged and not e.gear then return "?" end
    if not e.gear or not e.gear.scanned then return "..." end
    if not e.gear.issueCount then return "?" end
    if e.gear.issueCount == 0 then return e.gear.auditComplete and "OK" or "?" end
    return "!" .. e.gear.issueCount
end

local function FormatPlayerName(e, fallbackName)
    local name = e.name or fallbackName
    if e.online == false then
        return name .. L(" (off)")
    elseif e.dead then
        return name .. L(" (dead)")
    elseif e.afk then
        return name .. L(" (afk)")
    end
    return name
end

local function UpdateTitleText(f, total, ready, declined, waiting)
    local title = "ARC - " .. ARC.NAME
    if ARC.demoRoster then
        title = "ARC" .. L(" (DEMO)")
    elseif IsInRaid() and GetInstanceInfo then
        local ok, instance, kind = pcall(GetInstanceInfo)
        if ok and kind=="raid" and type(instance)=="string" and instance~="" then title = "ARC  ·  " .. instance end
    end
    f.title:SetText(title)
    local answers = {}
    if declined > 0 then answers[#answers+1] = "|cffff9387"..L("Not ready: %d",declined).."|r" end
    if waiting > 0 then answers[#answers+1] = "|cffffce72"..L("Waiting: %d",waiting).."|r" end
    f.answers:SetText(table.concat(answers,"  ·  "))
    local text = L("Ready: %d/%d",ready,total)
    if not ARC.demoRoster then
        if ARC.readyCheckActive then
            local left = GetReadyCheckSecondsLeft()
            text = text .. "|cffffce72" .. (left and ("  ·  "..left.."s") or L(" (in progress)")) .. "|r"
        elseif ARC.readyCheckFinished then text = text .. L(" (Finished)")
        else text = L("Players: %d",total) end
    end
    f.response:SetText(text)
end

local function ReadinessCell(widget, text, tone)
    widget:SetText(text)
    Show(widget.passMark,text=="OK")
    Show(widget,text~="OK")
    if text == "-" or text == "..." then widget:SetTextColor(0.55, 0.55, 0.55)
    elseif tone == "bad" then widget:SetTextColor(1, 0.25, 0.25)
    elseif tone == "warn" then widget:SetTextColor(1, 0.78, 0.2)
    else widget:SetTextColor(0.53, 0.79, 0.72) end
end

local function ReviewEntry(e, group)
    local check = {}
    check.flask, check.flaskLeft, check.expected = ARC:GetConsumableStatus(e, "flask")
    check.food, check.foodLeft = ARC:GetConsumableStatus(e, "food")
    check.talent, check.talTone, check.talDetails = ARC:GetTalentStatus(e)
    check.buff, check.buffTone, check.buffDetails = ARC:GetSelfBuffStatus(e)
    check.stone, check.stoneTone, check.stoneDetail = ARC:GetHealthstoneStatus(e, group)
    return check
end

function ARC:GetPlayerReadinessState(e, check)
    if not e or e.online == false or e.dead or e.afk then return "bad" end
    if e.ready == "notready" then return "bad" end

    check = check or ReviewEntry(e)
    local flaskStatus, foodStatus = check.flask, check.food
    if flaskStatus == "missing" or flaskStatus == "expiring" or flaskStatus == "wrong" or
        foodStatus == "missing" or foodStatus == "expiring" then return "bad" end
    if e.gear and e.gear.scanned and (e.gear.issueCount or 0) > 0 then return "bad" end
    if check.talTone == "bad" or check.buffTone == "bad" or check.stoneTone == "bad" then return "bad" end

    if (self.readyCheckActive or e.demo) and (e.ready == nil or e.ready == "waiting") then return "warn" end
    if flaskStatus == "unknown" or foodStatus == "unknown" then return "warn" end
    if not e.gear or not e.gear.scanned or e.gear.validationPending or not e.gear.auditComplete then return "warn" end
    if check.talTone == "warn" or check.buffTone == "warn" or check.stoneTone == "warn" then return "warn" end
    return "good"
end

function ARC:GetRaidReadinessVerdict(checks, setupTone)
    local roster, order = self:GetDisplayRoster()
    if not setupTone and not self.demoRoster then setupTone = select(2, self:GetRaidSetupStatus()) end
    local group = not checks and self:HealthstoneGroup()
    local bad, unknown = 0, 0
    for _, name in ipairs(order) do
        local check = checks and checks[name] or ReviewEntry(roster[name], group)
        local state = check.state or self:GetPlayerReadinessState(roster[name],check)
        if state == "bad" then bad = bad + 1
        elseif state == "warn" then unknown = unknown + 1 end
    end
    if bad > 0 then
        local suffix = unknown > 0 and L("; %d unverified", unknown) or ""
        return L("NOT READY - %d players with confirmed issues%s", bad, suffix), "bad", bad, unknown
    end
    if setupTone == "bad" then return L("NOT READY - check raid settings"), "bad", bad, unknown end
    if unknown > 0 then
        return L("CHECK INCOMPLETE - %d players unverified", unknown), "warn", bad, unknown
    end
    if #order == 0 then return L("CHECK INCOMPLETE - roster unavailable"), "warn", 0, 0 end
    if setupTone == "warn" and (ARC_DB.raidSetup.difficulty ~= 0 or ARC_DB.raidSetup.loot ~= "any") then
        return L("CHECK INCOMPLETE - raid settings unverified"), "warn", 0, 0
    end
    return L("READY TO PULL - all verified checks passed"), "good", 0, 0
end

local function AppendGearNotes(notes, gear)
    local before = #notes
    if (gear.missingGems or 0) > 0 then
        notes[#notes+1] = L("Missing gems: %d (%s)",gear.missingGems,LocalizedList(gear.missingGemSlots))
    end
    if #(gear.missingEnchants or {}) > 0 then
        notes[#notes+1] = L("Missing enchants: %s",LocalizedList(gear.missingEnchants))
    end
    for _, key in ipairs({"badGems","badEnchants","professionIssues"}) do
        for _, text in ipairs(gear[key] or {}) do notes[#notes+1] = D(text) end
    end
    if #(gear.wrongPrimary or {}) > 0 then
        notes[#notes+1] = L("Wrong primary stat (expected %s):",gear.expectedPrimary or "?").." "..LocalizedList(gear.wrongPrimary)
    end
    for _, item in ipairs(gear.lowItems or {}) do
        notes[#notes+1] = L(item.label) .. " - " .. item.name .. " (iLvl " .. item.ilvl .. ")"
    end
    if #(gear.missingItems or {}) > 0 then
        notes[#notes+1] = L("Empty required slots: %s",LocalizedList(gear.missingItems))
    end
    if #notes == before then notes[#notes+1] = L("Gear issues: %d",gear.issueCount) end
end

-- Compact text and the selected player's detail both use this render's checks.
-- Always put confirmed findings ahead of missing information.
local function BuffTime(key, seconds)
    local left = math.max(0,math.ceil(seconds or 0))
    return L(key) .. string.format(" %d:%02d", math.floor(left/60),left%60)
end

local function PlayerNotes(e, check, detailed)
    if e.online == false then return {L("Offline")} end
    local notes = {}
    if e.dead then notes[#notes+1] = L("Dead or ghost") end
    if e.afk then notes[#notes+1] = "AFK" end
    if e.ready == "notready" then notes[#notes+1] = L("Not Ready") end
    if check.flask == "missing" then notes[#notes+1] = L("Missing flask")
    elseif check.flask == "wrong" then
        notes[#notes+1] = detailed and L("Wrong main-stat flask: %s; expected %s",e.flaskStat,check.expected) or L("Wrong flask")
    elseif check.flask == "expiring" then
        notes[#notes+1] = BuffTime("Flask",check.flaskLeft)
    end
    if check.food == "missing" then notes[#notes+1] = L("Missing food")
    elseif check.food == "expiring" then notes[#notes+1] = BuffTime("Food",check.foodLeft) end
    local gear = e.gear
    if gear and gear.scanned and (gear.issueCount or 0)>0 then
        if detailed then AppendGearNotes(notes,gear)
        else notes[#notes+1] = L("Gear issues: %d",gear.issueCount) end
    end
    if check.talTone=="bad" then
        notes[#notes+1] = detailed and LocalizedList(check.talDetails) or (L("Talents").." "..check.talent)
    end
    if check.buffTone=="bad" then
        notes[#notes+1] = detailed and LocalizedList(check.buffDetails) or (L("Self").." "..check.buff)
    end
    if check.stoneTone=="bad" then notes[#notes+1] = detailed and D(check.stoneDetail) or L("Missing Healthstone") end
    if detailed or #notes == 0 then
        if (ARC.readyCheckActive or e.demo) and (not e.ready or e.ready == "waiting") then
            notes[#notes+1] = L("Waiting for ready check")
        end
        local range = GetEntryVisualState(e)=="range" and e.inspectable==false
        if range then notes[#notes+1] = L("Out of range")
        elseif not e.auraDataAvailable then notes[#notes+1] = L("Buffs unverified") end
        if range and not detailed then return notes end
        if not range and (not gear or not gear.scanned or gear.validationPending) then
            notes[#notes+1] = L("Waiting for inspect data")
        elseif gear and gear.scanned and not gear.auditComplete then
            notes[#notes+1] = L("Gear unverified")
        end
        if check.talTone == "warn" then notes[#notes+1] = L("Talents") .. " ?" end
        if check.buffTone == "warn" then notes[#notes+1] = L("Self") .. " ?" end
        if check.stoneTone == "warn" then notes[#notes+1] = "HS ?" end
    end
    if #notes == 0 then
        if detailed and e.specName then notes[#notes+1] = e.specName end
        notes[#notes+1] = L("Checks passed")
    end
    return notes
end

local function FormatNotes(notes,maxNotes)
    if #notes <= maxNotes then return table.concat(notes,"  ·  ") end
    return table.concat(notes,"  ·  ",1,maxNotes) .. "  +" .. (#notes-maxNotes)
end

local function StateIcon(state)
    return state=="bad" and ICON_MISSING or state=="warn" and ICON_UNKNOWN or ICON_READY
end

local function UpdateDetail(f)
    local detail, name = f.detail, f.selectedName
    local hovered = GameTooltip.IsOwned and GameTooltip:IsOwned(detail) and GameTooltip:IsShown()
    local e = name and ARC:GetDisplayEntry(name)
    local check = name and f.checks and f.checks[name]
    if not e or not check then
        if hovered then GameTooltip:Hide() end
        f.selectedName,detail.name,detail.lines = nil,nil,nil
        detail.icon:Hide()
        detail.text:SetTextColor(0.75,0.8,0.84)
        detail.text:SetText(L("Click a player for details. Right-click for actions."))
        return
    end
    detail.icon:SetTexture(StateIcon(check.state))
    detail.icon:Show()
    detail.name, detail.lines = e.name or name, PlayerNotes(e,check,true)
    detail.text:SetTextColor(0.92,0.95,0.97)
    detail.text:SetText("|cff66e4ce"..detail.name.."|r  ·  "..FormatNotes(detail.lines,4))
    if hovered then detail:ShowNotes() end
end

function ARC:SelectRosterPlayer(name, jump)
    local f = self.frame
    if not self:IsVisible() or not f.checks or not f.checks[name] or not self:GetDisplayEntry(name) then return end
    if f.selectedName == name and not jump then f.selectedName = nil else f.selectedName = name end
    for i, row in ipairs(f.rows) do
        local selected = f.selectedName and row.fullName == f.selectedName
        Show(row.selection,selected)
        if selected and jump then
            local scroll = f.rosterScroll
            local offset = scroll.GetVerticalScroll and scroll:GetVerticalScroll() or 0
            local top = (i-1)*ROW_HEIGHT
            if top<offset or top+ROW_HEIGHT>offset+f.visibleRows*ROW_HEIGHT then
                scroll:SetVerticalScroll(math.min(top,(f.totalRows-f.visibleRows)*ROW_HEIGHT))
            end
        end
    end
    UpdateDetail(f)
end

local function SetRowView(row, pull)
    if row.pull == pull then return end
    row.pull = pull
    for _, fs in ipairs(row.textFields) do PositionCell(fs,fs.column,pull) end
    for key, icon in pairs(row.icons) do
        if not PULL_COLUMNS[key] then Show(icon,not pull) end
    end
    for _, mark in pairs(row.passes) do mark:Hide() end
    Show(row.result,pull)
    Show(row.separators[285],not pull)
    Show(row.separators[461],not pull)
    row.separators[623]:ClearAllPoints()
    row.separators[623]:SetPoint("TOPLEFT",pull and 616 or 623,0)
end

local function DrawRosterRow(row, name, e, i, check, versionState, pull)
    SetRowView(row,pull)
    row.fullName = name
    row:Show()
    SetReadyIcon(row.ready, e.ready)
    SetRoleIcon(row.role, e.role)

    if e.specIcon then
        row.spec:SetVertexColor(1, 1, 1, 1)
        row.spec:SetDesaturated(false)
        row.spec:SetAlpha(1)
        row.spec:SetTexture(e.specIcon)
        row.spec:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.spec:Show()
        if row.spec.backdrop then row.spec.backdrop:Show() end
    else
        row.spec:SetTexture(nil)
        row.spec:Hide()
        if row.spec.backdrop then row.spec.backdrop:Hide() end
    end

    local r, g, b = ClassColor(e.class)
    row.name:SetText(FormatPlayerName(e, name))
    row.name:SetTextColor(r, g, b)

    if pull then
        row.result:SetTexture(StateIcon(check.state))
        row.reason:SetText(FormatNotes(PlayerNotes(e,check,false),3))
        if check.state == "bad" then row.reason:SetTextColor(1,0.54,0.5)
        elseif check.state == "warn" then row.reason:SetTextColor(1,0.8,0.4)
        else row.reason:SetTextColor(0.62,0.76,0.77) end
    elseif e.online ~= false and e.auraDataAvailable then
        SetConsumableIcon(row.flask, e, "flask", check.flask)
        SetConsumableIcon(row.food, e, "food", check.food)
        for _, key in ipairs(BUFF_KEYS) do SetPresenceIcon(row[key], e[key], e[key.."Icon"]) end
    else
        SetUnknownPresenceIcon(row.flask)
        SetUnknownPresenceIcon(row.food)
        SetUnknownPresenceIcon(row.sta)
        SetUnknownPresenceIcon(row.stat)
        SetUnknownPresenceIcon(row.crit)
        SetUnknownPresenceIcon(row.mast)
    end

    row.ilvl:SetText(FormatIlvl(e))

    local durText = FormatDur(e)
    row.dur:SetText(durText)
    if e.hasARC and e.durPct then
        row.dur:SetTextColor(DurabilityColor(e.durWorst or e.durPct))
    else
        row.dur:SetTextColor(0.5, 0.5, 0.5)
    end

    if not e.hasARC then row.arc:SetText("-")
    elseif versionState == -1 then row.arc:SetText(L("Old"))
    elseif versionState == 1 then row.arc:SetText(L("New"))
    elseif versionState == nil then row.arc:SetText("?")
    else row.arc:SetText(L("Yes")) end
    if not pull then
        local gearText = FormatGear(e)
        local gearTone = gearText:sub(1,1) == "!" and "bad" or gearText == "?" and "warn" or "good"
        ReadinessCell(row.gear, gearText, gearTone)
        ReadinessCell(row.tal, check.talent, check.talTone)
        ReadinessCell(row.selfBuff, check.buff, check.buffTone)
        ReadinessCell(row.hs, check.stone, check.stoneTone)
    end
    local healthTone = ARC:GetConnectionHealth(e)
    if healthTone == "bad" then row.arc:SetTextColor(1, 0.25, 0.25)
    elseif healthTone == "warn" then row.arc:SetTextColor(1, 0.78, 0.2)
    elseif healthTone == "good" then row.arc:SetTextColor(0.2, 1, 0.7)
    else row.arc:SetTextColor(0.5, 0.5, 0.5) end
    ApplyRowVisualState(row, e, i, check.state)
    Show(row.selection,ARC.frame.selectedName==name)
end

local function SetView(f, view)
    f.view = view
    local pull = view=="pull"
    for key, button in pairs(f.views) do
        Show(button.selected,key==view)
        local text = L(button.label)
        button:SetText(key==view and ("|cff61e4cf"..text.."|r") or text)
    end
    for _, label in ipairs(f.header.labels) do PositionCell(label,label.column,pull) end
    for _, hit in pairs(f.header.hits) do Show(hit,not pull) end
    for _, item in pairs(f.buffCoverage) do Show(item,pull) end
    for _, item in pairs(f.signals) do item:Hide() end
    f.noIssues:Hide()
end

local function UpdateBanner(f,checks)
    local setupText, setupTone, setupShort
    if ARC.demoRoster then
        setupText, setupTone = L("DEMO ROSTER - temporary data, not saved"), "neutral"
    else
        setupText, setupTone, setupShort = ARC:GetRaidSetupStatus()
    end
    local verdict, tone = ARC:GetRaidReadinessVerdict(checks, setupTone)
    local banner = f.raidBanner
    banner.setupText = setupText
    banner.label:SetText(verdict)
    banner.setup:SetText(setupShort or setupText)
    if setupTone=="bad" then banner.setup:SetTextColor(1,0.65,0.59)
    elseif setupTone=="warn" then banner.setup:SetTextColor(1,0.8,0.45)
    else banner.setup:SetTextColor(0.75,0.84,0.87) end
    if setupTone=="bad" then tone = "bad"
    elseif setupTone=="warn" and tone=="good" then tone = "warn" end
    banner.icon:SetTexture(StateIcon(tone))
    local r,g,b = 0.39,0.91,0.8
    if tone=="bad" then
        banner.bg:SetVertexColor(0.8,0.12,0.12,0.20)
        r,g,b = 1,0.5,0.45
    elseif tone=="warn" then
        banner.bg:SetVertexColor(0.55,0.34,0.02,0.23)
        r,g,b = 1,0.8,0.38
    else
        banner.bg:SetVertexColor(0.08,0.38,0.29,0.25)
    end
    banner.stripe:SetVertexColor(r,g,b,1)
    banner.label:SetTextColor(r,g,b)
    local height = math.max(42,banner.label:GetStringHeight()+12,banner.setup:GetStringHeight()+12)
    if banner.currentHeight ~= height then
        banner:SetHeight(height)
        banner.currentHeight = height
    end
    return height
end

local function AddSignal(f,key,name,icon)
    local item = f.signals[key]
    item.names[#item.names+1] = name
    if not item.texture then item.texture = icon end
end

local function CollectIssues(f, name, e, c)
    if e.online==false then AddSignal(f,"offline",name); return end
    if e.dead then AddSignal(f,"dead",name) end
    if e.afk then AddSignal(f,"afk",name) end
    if c.flask=="missing" or c.flask=="wrong" then AddSignal(f,"flask",name,e.flaskIcon) end
    if c.food=="missing" then AddSignal(f,"food",name) end
    if c.flask=="expiring" or c.food=="expiring" then
        AddSignal(f,"soon",name,c.flask=="expiring" and e.flaskIcon or e.foodIcon)
    end
    if e.gear and e.gear.scanned and (e.gear.issueCount or 0)>0 then AddSignal(f,"gear",name) end
    if c.talTone=="bad" then AddSignal(f,"tal",name) end
    if c.buffTone=="bad" then AddSignal(f,"selfBuff",name) end
    if c.stoneTone=="bad" then AddSignal(f,"hs",name) end
    if GetEntryVisualState(e)=="range" then AddSignal(f,"range",name) end
end

local function UpdateSummary(f, pull, verified)
    if pull then
        for key, item in pairs(f.buffCoverage) do
            local value = verified>0 and (item.count.."/"..verified) or "?"
            item.label:SetText(L(COLUMN[key].label) .. "  " .. value)
            if verified==0 then item.label:SetTextColor(0.64,0.69,0.72)
            elseif item.count<verified then item.label:SetTextColor(1,0.76,0.32)
            else item.label:SetTextColor(0.75,0.86,0.85) end
            item.icon:SetTexture(item.texture or (verified==0 and ICON_UNKNOWN or (item.count>0 and ICON_READY or ICON_MISSING)))
        end
        return 24
    end
    local x,y = 0,0
    for _, spec in ipairs(SIGNALS) do
        local key = spec[1]
        local item = f.signals[key]
        local n = #item.names
        Show(item,n>0)
        if n>0 then
            local label = L(spec[2])..": "..n
            item.label:SetText(label)
            item.icon:SetTexture(item.texture or spec[3] or ICON_MISSING)
            if key=="soon" then item.label:SetTextColor(1,0.78,0.32)
            elseif key=="range" then item.label:SetTextColor(0.75,0.8,0.85)
            else item.label:SetTextColor(1,0.59,0.52) end
            local width = 36 + math.ceil(item.label.GetStringWidth and item.label:GetStringWidth() or #label*6)
            if x+width > 624 then x,y = 0,y+24 end
            if item.left~=x or item.top~=y or item.itemWidth~=width then
                item:ClearAllPoints()
                item:SetPoint("TOPLEFT",x,-y)
                item:SetWidth(width)
                item.left,item.top,item.itemWidth = x,y,width
            end
            x=x+width
        end
    end
    f.noIssues:SetText(L("No confirmed personal issues"))
    Show(f.noIssues,x==0)
    return y+24
end

local function LayoutRoster(f, bannerHeight, summaryHeight, count)
    local scale = ARC_DB.scale or 1
    local height = (GetScreenHeight and GetScreenHeight() or 768)/scale
    local total = math.max(1,count)
    if f.lastBanner==bannerHeight and f.lastSummary==summaryHeight and
        f.totalRows==total and f.lastHeight==height then return end
    f.lastBanner,f.lastSummary,f.lastHeight = bannerHeight,summaryHeight,height
    local top = BANNER_Y+bannerHeight+3
    f.summary:ClearAllPoints()
    f.summary:SetPoint("TOPLEFT",12,-top)
    f.summary:SetHeight(summaryHeight)
    top = top+summaryHeight+3
    f.header:ClearAllPoints()
    f.header:SetPoint("TOPLEFT",8,-top)
    top = top+HEADER_HEIGHT+1
    f.rosterScroll:ClearAllPoints()
    f.rosterScroll:SetPoint("TOPLEFT",8,-top)
    f.rosterScroll:SetPoint("BOTTOMRIGHT",-28,FOOTER_HEIGHT)
    local visible = math.min(total,25,math.max(1,math.floor((height-top-FOOTER_HEIGHT-40)/ROW_HEIGHT)))
    f.totalRows, f.visibleRows = total,visible
    f:SetHeight(top+FOOTER_HEIGHT+visible*ROW_HEIGHT)
    f.rowsContainer:SetHeight(total*ROW_HEIGHT)
    local scroll = f.rosterScroll
    if scroll.GetVerticalScroll then
        local limit = (total-visible)*ROW_HEIGHT
        if scroll:GetVerticalScroll()>limit then scroll:SetVerticalScroll(limit) end
    end
end

function ARC:Render(changedUnits)
    local f = self.frame
    if not f or not f:IsShown() then return end
    local view = self:GetRosterView()
    if f.view~=view then SetView(f,view); changedUnits = nil end
    local pull = view=="pull"
    self:UpdateReadyButtons()
    local sessionActive = self.IsSessionActive and self:IsSessionActive()
    Show(f.sessionLight,sessionActive)
    f.sessionButton:SetText(L(sessionActive and "Session: ACTIVE" or "Session Report"))
    if self.demoRoster then f.announce:Disable() else f.announce:Enable() end

    local roster,order = self:GetDisplayRoster()
    local checks,group = {},self:HealthstoneGroup()
    f.checks = checks
    local total,ready,declined,pending,verified = #order,0,0,0,0
    local arcUsers,oldArc,inspected,unavailable,incomplete = 0,0,0,0,0
    for _, item in pairs(f.signals) do wipe(item.names); item.texture = nil end
    for _, item in pairs(f.buffCoverage) do item.count,item.texture,item.firstMissing = 0,nil,nil end
    for i,name in ipairs(order) do
        local e = roster[name]
        local check = ReviewEntry(e,group)
        check.state = self:GetPlayerReadinessState(e,check)
        checks[name] = check
        if e.ready=="ready" then ready=ready+1
        elseif e.ready=="notready" then declined=declined+1
        elseif e.online~=false and (self.readyCheckActive or self.demoRoster) then pending=pending+1 end
        if not pull then
            CollectIssues(f,name,e,check)
        elseif e.online~=false and e.auraDataAvailable then
            verified=verified+1
            for key, item in pairs(f.buffCoverage) do
                if e[key] then
                    item.count=item.count+1
                    item.texture = item.texture or e[key.."Icon"]
                elseif not item.firstMissing then item.firstMissing=name
                end
            end
        end
        local gear = e.gear
        if gear and gear.scanned and not gear.validationPending and gear.auditComplete then inspected=inspected+1
        elseif e.online==false or e.inspectable==false then unavailable=unavailable+1
        elseif gear and gear.scanned and not gear.validationPending then incomplete=incomplete+1 end
        local version = e.hasARC and self:CompareVersions(e.arcVersion,self.VERSION)
        if e.hasARC then
            arcUsers=arcUsers+1
            if version==-1 then oldArc=oldArc+1 end
        end
        local row = self:EnsureRow(i)
        if not changedUnits or row.fullName~=name or row.pull~=pull or changedUnits[e.unit] then
            DrawRosterRow(row,name,e,i,check,version,pull)
        end
    end
    for i = total+1,#f.rows do
        f.rows[i].fullName = nil
        f.rows[i]:Hide()
    end
    UpdateTitleText(f,total,ready,declined,pending)
    local bannerHeight = UpdateBanner(f,checks)
    LayoutRoster(f,bannerHeight,UpdateSummary(f,pull,verified),total)
    UpdateDetail(f)

    local waiting = math.max(0,total-inspected-unavailable-incomplete)
    local suffix = (waiting>0 and L(" (waiting %d)",waiting) or "") ..
        (unavailable>0 and L(" (unavailable %d)",unavailable) or "") ..
        (incomplete>0 and L(" (unverified %d)",incomplete) or "")
    f.hint:SetText(self.demoRoster and L("Demo roster - no inspect requests") or L("Inspect: %d/%d%s",inspected,total,suffix))
    f.hint:SetTextColor(0.75,0.83,0.87)
    Show(f.progress,not self.demoRoster)
    Show(f.fill,not self.demoRoster and inspected>0)
    if inspected>0 then f.fill:SetWidth(74*inspected/total) end
    f.clients:SetText("ARC  "..arcUsers.."/"..total..(oldArc>0 and ("  |cffffc36e"..L("Old: %d",oldArc).."|r") or ""))
end

--=============================================================================
-- ANNOUNCE MISSING CONSUMABLES
--=============================================================================

function ARC:AnnounceMissing()
    if self.demoRoster then
        print("|cff33ff99ARC:|r " .. L("Demo data cannot be announced to the group."))
        return
    end
    local missing = {}
    local unavailable = 0
    for _, name in ipairs(self.order) do
        local e = self.roster[name]
        if e.online == false or not e.auraDataAvailable then
            unavailable = unavailable + 1
        else
            local tags = {}
            local flaskStatus, flaskLeft = self:GetConsumableStatus(e, "flask")
            local foodStatus, foodLeft = self:GetConsumableStatus(e, "food")
            if flaskStatus == "missing" then tags[#tags + 1] = "flask"
            elseif flaskStatus == "wrong" then tags[#tags + 1] = L("wrong main-stat flask")
            elseif flaskStatus == "expiring" then tags[#tags + 1] = "flask<" .. FormatRemaining(flaskLeft) end
            if foodStatus == "missing" then tags[#tags + 1] = "food"
            elseif foodStatus == "expiring" then tags[#tags + 1] = "food<" .. FormatRemaining(foodLeft) end
            if #tags > 0 then
                missing[#missing + 1] = string.format("%s (%s)", e.name, table.concat(tags, "/"))
            end
        end
    end

    if #missing == 0 then
        local suffix = unavailable > 0 and L(" (%d player(s) could not be verified.)", unavailable) or ""
        print("|cff33ff99ARC:|r " .. L("Everyone with available aura data has flask and food.") .. suffix)
        return
    end
    if unavailable > 0 then
        print("|cff33ff99ARC:|r " .. L("Skipped %d player(s) with unavailable aura data.", unavailable))
    end

    local chatType
    if IsInRaid() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        chatType = "RAID_WARNING"
    elseif IsInRaid() then
        chatType = "RAID"
    elseif IsInGroup() then
        chatType = "PARTY"
    else
        chatType = nil
    end

    -- Raid chat messages have a 255-byte limit. Split a long 25-player report
    -- on player boundaries so it is never truncated in a worst-case roster.
    local lines, prefix = {}, "Missing consumables - "
    local current = prefix
    for _, entry in ipairs(missing) do
        local separator = current == prefix and "" or ", "
        if #current + #separator + #entry > 240 and current ~= prefix then
            lines[#lines + 1] = current
            current = "Missing consumables (cont.) - " .. entry
        else
            current = current .. separator .. entry
        end
    end
    if current ~= prefix then lines[#lines + 1] = current end

    for _, text in ipairs(lines) do
        if chatType then
            SendChatMessage(text, chatType)
        else
            print("|cff33ff99ARC:|r " .. text)
        end
    end
end

--=============================================================================
-- SHOW / HIDE / TOGGLE
--=============================================================================

function ARC:Show()
    if not self.frame then
        self.frame = BuildMainFrame()
        self:TrySkinElvUI()
    end
    local f = self.frame
    f:ClearAllPoints()
    f:SetPoint(unpack(ARC_DB.point))
    f:SetScale(ARC_DB.scale or 1.0)
    f:Show()
    if self.demoRoster then
        self:Render()
        return -- Preview must not enqueue inspections or send a live report.
    end
    self:RefreshRoster()
    self:Render()
    self:BroadcastSelf(true)
    self.QueueInspectCandidates()
end

function ARC:Hide()
    if self.frame then self.frame:Hide() end
end

function ARC:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

function ARC:IsVisible()
    return self.frame and self.frame:IsShown()
end
