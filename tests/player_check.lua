-- Run from the addon root with Lua 5.1+, or fengari tests/player_check.lua.
-- Strict WoW-widget/API stubs: this exercises Lua control flow, not rendering.
unpack = unpack or table.unpack
local now, notifyCount, clearCount = 100, 0, 0
local cold, linkPending, missing, noItems, specMissing = false, false, false, false, false
local gearOverrides, gemOverrides, gemCold = {}, {}, false
local defaultEnchants = { [3] = 0, [5] = 4419, [7] = 4825, [8] = 4429, [9] = 4414, [10] = 4433, [15] = 4423, [16] = 4442 }
local readyStatus, readyTimeLeft, responseCount, responseValue = "waiting", 30, 0, nil
local alice = { guid = "A", name = "Alice", online = true, visible = true }
local bob = { guid = "B", name = "Bob", online = true, visible = true }
local units = { player = { guid = "SELF", name = "Me", online = true, visible = true }, target = alice, other = bob }
local methods = {}
local function object(kind, name, parent)
    local obj = setmetatable({ kind = kind, widgetName = name, parent = parent, scripts = {}, shown = true }, { __index = methods })
    if name then _G[name] = obj end
    return obj
end
function methods:GetName() return self.widgetName end
function methods:SetParent(parent) self.parent = parent end
function methods:CreateTexture(name) return object("Texture", name, self) end
function methods:CreateFontString(name) return object("FontString", name, self) end
function methods:SetText(text) self.text = tostring(text or "") end
function methods:GetText() return self.text end
function methods:GetStringHeight() local _, count = (self.text or ""):gsub("\n", ""); return (count + 1) * 13 end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:SetTexture(...) self.texture = { ... } end
function methods:SetScript(event, fn) self.scripts[event] = fn end
function methods:HookScript(event, fn)
    local prior = self.scripts[event]
    self.scripts[event] = function(...) if prior then prior(...) end; fn(...) end
end
function methods:Hide()
    local shown = self.shown
    self.shown = false
    if shown and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:Show()
    local shown = self.shown
    self.shown = true
    if not shown and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:IsShown() return self.shown end
function methods:Disable() self.disabled = true end
function methods:Enable() self.disabled = false end
function methods:SetChecked(value) self.checked = value end
function methods:GetChecked() return self.checked end
function methods:SetValue(value) self.value = value end
function methods:GetFontString() self.fontString = self.fontString or object("FontString"); return self.fontString end
function methods:NumLines() return 0 end
function methods:SetVerticalScroll(value) self.scrollOffset = value end
function methods:GetVerticalScroll() return self.scrollOffset or 0 end
function methods:SetScrollChild(child) self.scrollChild = child end
for _, name in ipairs({ "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetFrameLevel", "SetClampedToScreen", "SetMovable", "EnableMouse", "RegisterForDrag", "RegisterForClicks", "StartMoving", "StopMovingOrSizing", "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetJustifyH", "SetTextColor", "SetVertexColor", "SetAlpha", "SetTexCoord", "SetDesaturated", "SetOwner", "ClearLines", "SetInventoryItem", "SetAllPoints", "SetHighlightTexture", "RegisterEvent", "SetMinMaxValues", "SetValueStep", "SetScale", "AddLine", "SetUnitBuff" }) do
    methods[name] = function() end
end
function methods:SetBackdropColor(r, g, b, a) self.backdropColor = { r, g, b, a } end
function methods:SetAlpha(value) self.alpha = value end
function methods:SetDrawLayer(layer, sublevel) self.drawLayer, self.drawSublevel = layer, sublevel end
for _, name in ipairs({ "SetMultiLine", "SetFontObject", "SetFocus", "HighlightText", "SetCursorPosition" }) do methods[name] = function() end end
for _, name in ipairs({ "SetAutoFocus", "SetNumeric", "SetMaxLetters", "ClearFocus" }) do methods[name] = function() end end
function methods:ClearAllPoints() self.points = {} end
function methods:SetPoint(...)
    self.points = self.points or {}
    self.points[#self.points + 1] = { ... }
end
function methods:SetWordWrap(value) self.wordWrap = value end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetVertexColor(...) self.vertexColor = { ... } end
function methods:SetOwner(owner, anchor) self.owner, self.anchor = owner, anchor end
function methods:IsOwned(owner) return self.owner == owner end
function methods:SetHyperlink(link) self.hyperlink = link; self.tooltipLines = {} end
function methods:ClearLines() self.tooltipLines = {} end
function methods:AddLine(text) self.tooltipLines = self.tooltipLines or {}; self.tooltipLines[#self.tooltipLines + 1] = text end
function CreateFrame(kind, name, parent, template)
    local frame = object(kind, name, parent)
    if template == "UIPanelScrollFrameTemplate" then object("Slider", name .. "ScrollBar", frame) end
    return frame
end
UIParent = CreateFrame("Frame", "UIParent")
Minimap = CreateFrame("Frame", "Minimap")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
UISpecialFrames, SlashCmdList = {}, {}
RAID_CLASS_COLORS = { MAGE = { r = 0.4, g = 0.8, b = 1 } }
function GetTime() return now end
function time() return 1700000000 + math.floor(now) end
function GetReadyCheckStatus() return readyStatus end
function GetReadyCheckTimeLeft() return readyTimeLeft end
function ConfirmReadyCheck(value)
    responseCount, responseValue = responseCount + 1, value
    readyStatus = value == 1 and "ready" or "notready"
end
function UnitExists(unit) return units[unit] ~= nil end
function UnitGUID(unit) return units[unit] and units[unit].guid end
function UnitFullName(unit) return units[unit] and units[unit].name, units[unit] and units[unit].realm or "Realm" end
UnitName = UnitFullName
function GetRealmName() return "Realm" end
local talentMissing, talentCold = {}, false
function UnitClass(unit) return "Mage", units[unit] and units[unit].class or "MAGE", 8 end
function UnitLevel(unit) return units[unit] and units[unit].level or 90 end
function GetTalentInfo(index, inspect, group, unit, classID)
    assert(index >= 1 and index <= 18 and (inspect == true or inspect == false), "Use legacy MoP talent signature")
    assert(group == nil and type(unit) == "string" and classID == 8)
    if talentCold then return nil end
    local tier, column = math.floor((index - 1) / 3) + 1, (index - 1) % 3 + 1
    return "Talent " .. index, "icon", tier, column, column == 1 and not talentMissing[tier], true
end
function UnitIsPlayer(unit) return UnitExists(unit) and units[unit].isPlayer ~= false end
function UnitIsConnected(unit) return units[unit] and units[unit].online end
function UnitIsVisible(unit) return units[unit] and units[unit].visible end
function UnitIsUnit(a, b) return UnitGUID(a) ~= nil and UnitGUID(a) == UnitGUID(b) end
function UnitIsDeadOrGhost(unit) return units[unit] and units[unit].dead or false end
function UnitIsAFK(unit) return units[unit] and units[unit].afk or false end
function UnitGroupRolesAssigned() return "DAMAGER" end
function UnitBuff(unit, index)
    if index == 1 then return "Flask of the Warm Sun", nil, "flask", 0, nil, 3600, 3700, unit, nil, nil, 105691 end
    if index == 2 then return "Well Fed", nil, "food", 0, nil, 3600, 3700, unit, nil, nil, 104264 end
    if index == 3 then return "Mage Armor", nil, "armor", 0, nil, 0, 0, unit, nil, nil, 6117 end
end
function CanInspect(unit) return UnitIsVisible(unit) and UnitIsConnected(unit) end
function GetInspectSpecialization() return specMissing and 0 or 62 end
function GetSpecialization() return 1 end
function GetSpecializationInfoByID(id) return id, "Arcane", nil, "spec", nil, "DAMAGER" end
function GetSpecializationInfo() return GetSpecializationInfoByID(62) end
function GetAverageItemLevel() return 500, 500 end
function GetInventoryItemDurability() return nil end
function GetTexCoordsForRoleSmallCircle() return 0, 1, 0, 1 end
function GetGuildInfo() return "Test Guild" end
function IsInRaid() return false end
function IsInGroup() return false end
function GetNumGroupMembers() return 1 end
function wipe(t) for k in pairs(t) do t[k] = nil end end
function strsplit(separator, text)
    local values, start = {}, 1
    while true do
        local pos = text:find(separator, start, true)
        values[#values + 1] = text:sub(start, pos and pos - 1 or #text)
        if not pos then break end
        start = pos + #separator
    end
    return unpack(values)
end
function GetInventoryItemLink(unit, slot)
    local item = gearOverrides[slot] or {}
    if noItems or (slot == 17 and not item.equipped) or (missing and slot == 11) or (linkPending and slot == 1) then return nil end
    local enchant = item.enchant
    if enchant == nil then enchant = defaultEnchants[slot] or 0 end
    local gems = item.gems or (slot == 1 and { 76694 } or slot == 6 and { 76694 } or {})
    local fields = { "item", 1000 + slot, enchant }
    -- Deliberately use enchantment-like fields, not gem item IDs.
    for index = 1, 4 do fields[#fields + 1] = gems[index] and gems[index] > 0 and (4600 + index) or 0 end
    return table.concat(fields, ":") .. ":0:0:0:0:0"
end
function GetInventoryItemTexture(unit, slot)
    if noItems or slot == 17 or (missing and slot == 11) then return nil end
    return "item-icon"
end
function GetItemInfo(link)
    local id = tonumber(link:match("item:(%d+)"))
    if id > 2000 then
        local gem = gemOverrides[id] or (ARC.GEAR_RULES and ARC.GEAR_RULES.gems[id])
        if not gem or gemCold then return nil end
        return gem.name, link, gem.quality, gem.level or 90, 1, "Gem", "Red", 1, ""
    end
    if cold and id == 1001 then return nil end
    local item = gearOverrides[id - 1000] or {}
    return "Item " .. id, link, item.quality or 4, item.level or (id == 1001 and 440 or 500), 90, "Armor", item.subType, 1,
        item.equipLoc or (id == 1016 and "INVTYPE_2HWEAPON" or "INVTYPE_HEAD")
end
function GetItemStats(link)
    local id = tonumber(link:match("item:(%d+)"))
    if id > 2000 then return (gemOverrides[id] or {}).liveStats end
    if cold and id == 1001 then return nil end
    return (gearOverrides[id - 1000] or {}).stats or { ITEM_MOD_INTELLECT_SHORT = 100, EMPTY_SOCKET_RED = id == 1001 and 2 or 0 }
end
function GetItemGem(link, index)
    if gemCold then return nil end
    local slot = tonumber(link:match("item:(%d+)")) - 1000
    local gems = (gearOverrides[slot] or {}).gems or (slot == 1 and { 76694 } or slot == 6 and { 76694 } or {})
    local id = gems[index]
    if id and id > 0 then
        local gem = gemOverrides[id] or ARC.GEAR_RULES.gems[id]
        return gem and gem.name, "item:" .. id
    end
end
function NotifyInspect() notifyCount = notifyCount + 1 end
function ClearInspectPlayer() clearCount = clearCount + 1 end
function hooksecurefunc(name, hook)
    local original = assert(_G[name], name)
    _G[name] = function(...) original(...); hook(...) end
end
function IsAddOnLoaded(name) return name == "ElvUI" and ElvUI ~= nil end

local popupItems, rowMenu, popupCloseCount = {}, nil, 0
UIDROPDOWNMENU_MENU_LEVEL = 1
function UIDropDownMenu_AddButton(info, level)
    assert(level == 1)
    popupItems[#popupItems + 1] = info
end
function UnitPopup_ShowMenu(dropdown, which, unit, name)
    popupItems = {}
    dropdown.which, dropdown.unit, dropdown.name = which, unit, name
    if UIDROPDOWNMENU_MENU_LEVEL == 1 then
        UIDropDownMenu_AddButton({ text = "Blizzard entry" }, 1)
    end
end
function CloseDropDownMenus() popupCloseCount = popupCloseCount + 1 end
function EasyMenu(menu) rowMenu = menu end

-- Use the shipping manifest so missing entries/order errors cannot be hidden
-- by a separate, hand-maintained list of modules in the test harness.
local staleTOC = arg and arg[1] == "--stale-toc"
local files, seen, tocVersion = {}, {}
local tocText
if io.open then
    local toc = assert(io.open("ARC.toc", "r"))
    tocText = toc:read("*a")
    toc:close()
else
    -- Fengari omits file I/O; its developer command supplies the same TOC.
    tocText = assert(os.getenv("ARC_TEST_TOC"), "Set ARC_TEST_TOC to the contents of ARC.toc when using Fengari")
end
for line in (tocText .. "\n"):gmatch("(.-)\n") do
    local file = line:match("^%s*(.-)%s*$")
    tocVersion = file:match("^## Version:%s*(.+)$") or tocVersion
    if file ~= "" and file:sub(1, 1) ~= "#" then
        assert(not file:find("/", 1, true), "MoP TOC paths must use backslashes: " .. file)
        file = file:gsub("\\", "/") -- Normalize only for the host's offline loader.
        assert(not seen[file], "Duplicate TOC entry: " .. file)
        files[#files + 1], seen[file] = file, true
    end
end
assert(files[1] == "Core/ARC_Core.lua" and files[#files] == "ARC.lua", "Invalid TOC load order")
assert(seen["UI/ARC_PlayerCheck.lua"], "Player check must be included in ARC.toc")
assert(seen["UI/ARC_SessionChat.lua"], "Chat preview must be included in ARC.toc")
assert(seen["Core/ARC_Report.lua"] and seen["UI/ARC_SharedReport.lua"], "Shared reports must be included in ARC.toc")
for _, file in ipairs(files) do
    if not staleTOC or (file ~= "Locales/ARC_Localization.lua" and file ~= "Locales/ARC_Locales_SK.lua" and
        file ~= "Locales/ARC_Locales_CZ.lua" and file ~= "UI/ARC_PlayerCheck.lua" and file ~= "Core/ARC_Session.lua"
        and file ~= "UI/ARC_SessionChat.lua" and file ~= "Core/ARC_Report.lua" and file ~= "UI/ARC_SharedReport.lua") then
        assert(loadfile(file))("ARC")
    end
end
assert(ARC.VERSION == tocVersion, "Core and TOC versions must agree")
assert(ARC.NAME == "Advanced Raid Check" and tocText:find(ARC.NAME, 1, true), "Core and TOC display names must agree")
assert(tocText:find("## SavedVariables: ARC_DB", 1, true) and ARC.COMM_PREFIX == "ARC1", "Rename must preserve saved settings and wire compatibility")
assert(tocText:find("## SavedVariablesPerCharacter: ARC_CharDB", 1, true), "Language preference must be stored per character")
local originalPrint, warnings = print, {}
if staleTOC then print = function(message) warnings[#warnings + 1] = message end end
ARCEventFrame.scripts.OnEvent(ARCEventFrame, "ADDON_LOADED", "ARC")
assert(ARC.inspectHooksReady)
assert(InspectFrame == nil, "Load-on-demand inspector must not be forced open")
if staleTOC then
    assert(not ARC.ShowPlayerCheck and not ARC.AttachInspectCheckButton and not ARC.UpdatePlayerCheck)
    assert(not ARC.ShowSessionReport and not ARC.StartRaidSession, "Cached TOC must safely omit the new session module")
    assert(#warnings == 1 and warnings[1]:find("Fully exit WoW", 1, true))
    assert(ARC.minimapButton and ARC.optionsPanel, "Missing detail module must not break initialization")
    InspectFrame = CreateFrame("Frame", "InspectFrame")
    for index = 1, 3 do
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "ADDON_LOADED", "Blizzard_InspectUI")
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_ENTERING_WORLD")
        ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
    end
    assert(#warnings == 1 and not InspectFrame.arcCheckButton, "Events/ticks must not spam or expose a broken button")
    SlashCmdList.ARC("check")
    assert(#warnings == 2 and not ARC.playerCheckFrame and not ARC.inspectRequest)
    assert(warnings[2]:find("ARC_PlayerCheck.lua", 1, true), "Explicit check must explain why it cannot open")
    SlashCmdList.ARC("session")
    assert(not ARC.sessionFrame, "Missing session module must leave its command harmless")
    SlashCmdList.ARC("")
    assert(ARC:IsVisible(), "Raid window must still work")
    ARC:Hide()
    ARC.minimapButton.scripts.OnClick(ARC.minimapButton, "LeftButton")
    assert(ARC:IsVisible(), "Minimap must still work")
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "READY_CHECK", "SomeoneElse", 30)
    ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
    assert(ARC.readyCheckActive and not ARC.frame.readyYes.disabled)
    ARC.frame.readyYes.scripts.OnClick(ARC.frame.readyYes)
    assert(responseCount == 1 and responseValue == 1, "Ready-check responses must still work")
    assert(#warnings == 2, "Background handling must not repeat the module warning")
    print = originalPrint
    print("Passed stale-TOC regression checks: startup, events, updates, slash, minimap and raid ready check")
    return
end
InspectFrame = CreateFrame("Frame", "InspectFrame")
InspectFrame:SetSize(338, 424)
InspectFrameTitleText = InspectFrame:CreateFontString("InspectFrameTitleText")
InspectFrameTitleText:SetText("A very long player name and realm")
InspectFrame:Hide()
function InspectFrame_Show(unit)
    InspectFrame:Hide()
    NotifyInspect(unit)
    InspectFrame.unit = unit
    InspectFrame:Show()
end
ARCEventFrame.scripts.OnEvent(ARCEventFrame, "ADDON_LOADED", "Blizzard_InspectUI")
local button = assert(InspectFrame.arcCheckButton)
ARC:AttachInspectCheckButton()
assert(InspectFrame.arcCheckButton == button, "Must not duplicate button")
CharacterFrame = CreateFrame("Frame", "CharacterFrame")
CharacterFrame:SetSize(338, 424)
CharacterFrameTitleText = CharacterFrame:CreateFontString("CharacterFrameTitleText")
CharacterFrameTitleText:SetText("Character Info")
CharacterFrame:Hide()
ARCEventFrame.scripts.OnEvent(ARCEventFrame, "ADDON_LOADED", "Blizzard_CharacterUI")
local characterButton = assert(CharacterFrame.arcCheckButton)
ARC:AttachCharacterCheckButton()
assert(CharacterFrame.arcCheckButton == characterButton, "Must not duplicate Character Info button")

local function step(seconds)
    now = now + (seconds or 3)
    ARC.TryNextInspect()
    ARC:UpdatePlayerCheck()
end
local function start()
    if ARC.playerCheckFrame then ARC.playerCheckFrame:Hide() end
    now = now + 20
    units.target = alice
    alice.online, alice.visible = true, true
    cold, linkPending, missing, noItems, specMissing = false, false, false, false, false
    gearOverrides, gemOverrides, gemCold = {}, {}, false
    talentMissing, talentCold = {}, false
    wipe(ARC.roster); wipe(ARC.inspectQueue)
    InspectFrame_Show("target")
    button.scripts.OnClick(button)
    return ARC.playerCheckFrame
end
local function contents(frame)
    local lines = {frame.playerName:GetText(), frame.profile:GetText(), frame.level:GetText(), frame.minimum:GetText()}
    for i = 1, frame.lineCount do lines[#lines + 1] = frame.lines[i].label.text .. ": " .. frame.lines[i].value.text end
    return table.concat(lines, "\n")
end
local passed = 0
local function test(name, fn)
    fn(); passed = passed + 1; print("PASS " .. name)
end

test("localization follows the client by default and persists a per-character override", function()
    assert(ARC_CharDB.language == "auto")
    local preference, effective = ARC:GetLanguage()
    assert(preference == "auto" and effective == "enGB")
    assert(ARC:Text("Language") == "Language")
    assert(ARC:SetLanguage("skSK") and ARC_CharDB.language == "skSK")
    assert(ARC:Text("Language") == "Jazyk" and ARCOptionsLanguage:GetText() == "Slovenčina")
    assert(ARC:Text("Window Opacity") == "Priehľadnosť okna")
    assert(InspectFrame.arcCheckButton:GetText() == "ARC kontrola")
    assert(ARC:LocalizeDiagnostic("Head: Missing enchant") == "Hlava: Chýbajúci enchant")
    assert(ARC:SetLanguage("csCZ") and ARC:Text("Players") == "Hráči")
    assert(ARC:Text("Load Random 10-player Demo") == "Načíst náhodné 10-player demo")
    assert(ARC:SetLanguage("enUS") and select(2, ARC:GetLanguage()) == "enGB")
    assert(not ARC:SetLanguage("invalid") and ARC_CharDB.language == "enUS")
    assert(ARC:SetLanguage("auto") and ARC_CharDB.language == "auto")
    assert(ARC:Text("Untranslated sentinel") == "Untranslated sentinel")
end)

test("inspect check is inside the header with space reserved for title and Close", function()
    start()
    local anchor = button.points[1]
    assert(button.parent == InspectFrame and button.width == 74 and button.height == 18)
    assert(#button.points == 1 and anchor[1] == "TOPRIGHT" and anchor[2] == InspectFrame)
    assert(anchor[3] == "TOPRIGHT" and anchor[4] == -30 and anchor[5] == -5)
    local title = InspectFrameTitleText
    assert(#title.points == 2 and title.points[1][4] == 70)
    assert(title.points[2][2] == button and title.points[2][3] == "LEFT" and title.points[2][4] == -6)
    assert(title.wordWrap == false and title:GetText() == "A very long player name and realm")
    -- The right edge of the title is 6px before the button; both stay above gear.
    assert(338 - 30 - button.width - 6 > 70 and 5 + button.height < 30)
    button:ClearAllPoints(); title:ClearAllPoints()
    InspectFrame_Show("other")
    assert(#button.points == 1 and #title.points == 2 and InspectFrame.arcCheckGUID == "B")
    ARC:AttachInspectCheckButton(); assert(InspectFrame.arcCheckButton == button)
end)

test("inspect header supports TitleText forks and a missing title widget", function()
    local title = InspectFrameTitleText
    InspectFrameTitleText = nil
    InspectFrame.TitleText = title
    start(); assert(title.points[2][2] == button)
    InspectFrame.TitleText = nil
    start(); assert(button.points[1][3] == "TOPRIGHT")
    InspectFrameTitleText = title
end)

test("Character Info button is in the header and opens a local self-check", function()
    local anchor = characterButton.points[1]
    assert(characterButton.parent == CharacterFrame and characterButton.width == 74 and characterButton.height == 18)
    assert(#characterButton.points == 1 and anchor[1] == "TOPLEFT" and anchor[2] == CharacterFrame)
    assert(anchor[3] == "TOPLEFT" and anchor[4] == 68 and anchor[5] == -5)
    assert(#CharacterFrameTitleText.points == 2 and CharacterFrameTitleText.points[1][2] == characterButton)
    local calls = notifyCount
    characterButton.scripts.OnClick(characterButton)
    assert(ARC.playerCheckFrame:IsShown() and ARC.playerCheckFrame.entry.guid == "SELF")
    assert(not ARC.playerCheckFrame.busy and notifyCount == calls)
    ARC.playerCheckFrame:Hide()
    CharacterFrame:Show()
    assert(#characterButton.points == 1 and #CharacterFrameTitleText.points == 2)
end)

test("non-group report shows ordered identity and only problem slots", function()
    local f = start()
    assert(f.busy and not f.entry.gear)
    step()
    ARC.OnInspectReady("wrong-guid")
    assert(f.busy and not f.entry.gear)
    ARC.OnInspectReady("A")
    assert(not f.busy and f.entry.gear.scanned and next(ARC.roster) == nil)
    assert(f.entry.gear.averageItemLevel == 496 and #f.entry.gear.slots == 16)
    assert(f.entry.gear.missingGems == 1 and #f.entry.gear.missingEnchants == 1)
    assert(f.entry.gear.issueCount == 3 and not f.entry.durPct)
    local text = contents(f)
    for _, value in ipairs({ "Alice-Realm", "GEAR CHECK", "Head:", "Shoulder:", "Below 450", "Missing enchant", "1 missing gem" }) do
        assert(text:find(value, 1, true), value)
    end
    for _, value in ipairs({ "Flask of the Warm Sun", "Well Fed", "Off hand:", "Chest:", "Missing gems:", "UNVERIFIED" }) do
        assert(not text:find(value, 1, true), "Healthy/unneeded detail leaked: " .. value)
    end
    assert(text:find("Alice%-Realm") < text:find("GEAR CHECK"))
    assert(f.playerName.parent == f and f.spec.texture[1] == "spec" and f.role:IsShown())
    assert(f.level:GetText():find("496") and f.gearStatus:GetText()=="Gear issues: 3")
    assert(f.scroll.scrollChild == f.content and f.entry.gear.auditComplete)
    assert(clearCount == 0)
end)
test("item cache retries without a second network request", function()
    local f = start(); cold = true; step()
    local calls = notifyCount
    ARC.OnInspectReady("A")
    assert(f.busy and not f.entry.gear.scanned and not f.entry.gear.averageItemLevel)
    cold = false; step(1)
    assert(not f.busy and f.entry.gear.scanned and notifyCount == calls)
end)
test("texture without link is pending, not an empty slot", function()
    local f = start(); linkPending = true; step(); ARC.OnInspectReady("A")
    assert(f.busy and not f.entry.gear.scanned and #f.entry.gear.missingItems == 0)
    linkPending = false; step(1); assert(f.entry.gear.scanned)
end)
test("true empty required slot is reported", function()
    local f = start(); missing = true; step(); ARC.OnInspectReady("A")
    assert(f.entry.gear.scanned and f.entry.gear.missingItems[1] == "Ring 1")
end)
test("completely unavailable equipment cannot pass", function()
    local f = start(); noItems = true; step(); ARC.OnInspectReady("A"); step(7)
    assert(not f.busy and not f.entry.gear.scanned)
    assert(contents(f):find("Empty-looking slots are not confirmed", 1, true))
end)
test("unknown spec is not presented as verified primary stats", function()
    local f = start(); specMissing = true; step(); ARC.OnInspectReady("A")
    assert(f.entry.gear.scanned and not f.entry.gear.expectedPrimary)
    assert(contents(f):find("not evaluated", 1, true))
end)
test("remote inspect spec API errors degrade to unverified", function()
    local f = start(); step()
    local oldInspectSpec, oldSpecInfo = GetInspectSpecialization, GetSpecializationInfoByID
    GetInspectSpecialization = function() error("broken private-server inspect spec") end
    GetSpecializationInfoByID = function() error("broken private-server spec catalog") end
    ARC.OnInspectReady("A")
    GetInspectSpecialization, GetSpecializationInfoByID = oldInspectSpec, oldSpecInfo
    assert(not f.busy and not f.entry.specID and f.entry.gear.scanned)
    assert(not f.entry.gear.auditComplete and contents(f):find("not evaluated", 1, true))
end)
test("inspect accepts specialization IDs returned as numeric strings", function()
    local f = start(); step()
    local original = GetInspectSpecialization
    GetInspectSpecialization = function() return "62" end
    ARC.OnInspectReady("A")
    GetInspectSpecialization = original
    assert(not f.busy and f.entry.specID == 62 and f.entry.gear.expectedPrimary == "INT")
end)
test("target change during request rejects old result", function()
    local f = start(); step(); units.target = bob; ARC.OnInspectReady("A")
    assert(not f.busy and not f.entry.gear and f.entry.guid == "A")
end)
test("target change before sending does not inspect a different player", function()
    local f = start(); local calls = notifyCount; units.target = bob; step()
    assert(not f.busy and notifyCount == calls and not f.entry.gear)
end)
test("completed snapshot never follows a new target", function()
    local f = start(); step(); ARC.OnInspectReady("A")
    local snapshot = f.entry.gear
    units.target = bob; step(1)
    assert(f.message:find("unavailable") and f.entry.gear == snapshot)
    local calls = notifyCount
    f.refresh.scripts.OnClick(f.refresh)
    assert(notifyCount == calls and f.entry.guid == "A")
    button.scripts.OnClick(button)
    assert(f.entry.guid == "A", "Stale inspector button must not check Bob")
end)
test("manual check interrupts raid but does not clear Blizzard cache", function()
    local f = start(); step(); ARC.OnInspectReady("A"); f:Hide(); InspectFrame:Hide()
    ARC.roster["Bob-Realm"] = { unit = "other" }
    ARC.inspectQueue = { "other" }; step()
    assert(ARC.inspectRequest.kind == "raid")
    ARC:ShowPlayerCheck("target")
    assert(ARC.inspectRequest.kind == "manual" and clearCount == 0)
end)
test("external addon inspect cancels active request safely", function()
    local f = start(); step(); NotifyInspect("other"); ARC.OnInspectReady("A")
    assert(not f.busy and not f.entry.gear and not ARC.inspectRequest)
end)
test("external addon replacing a queued manual check is respected", function()
    local f = start(); NotifyInspect("other"); local calls = notifyCount; step()
    assert(not f.busy and notifyCount == calls and not f.entry.gear)
end)
test("external cache clear cancels active request", function()
    local f = start(); step(); ClearInspectPlayer(); ARC.OnInspectReady("A")
    assert(not f.busy and not f.entry.gear)
end)
test("timeout is bounded and permits refresh", function()
    local f = start(); step(); step(7)
    assert(not f.busy and not f.refresh.disabled and f.message:find("timed out"))
end)
test("out-of-range request is not sent", function()
    local f = start(); f:Hide(); alice.visible = false
    local calls = notifyCount
    ARC:ShowPlayerCheck("target"); step()
    assert(not f.busy and notifyCount == calls and not f.entry.gear)
end)
test("offline player request is not sent", function()
    local f = start(); f:Hide(); alice.online = false
    local calls = notifyCount; ARC:ShowPlayerCheck("target"); step()
    assert(not f.busy and notifyCount == calls)
end)
test("late events before the retry is sent are ignored", function()
    local f = start(); step(); step(7)
    ARC:ShowPlayerCheck("target"); ARC.OnInspectReady("A")
    assert(f.busy and not f.entry.gear)
    step(); ARC.OnInspectReady("A"); assert(f.entry.gear.scanned)
end)
test("closing detail cancels its request and ignores late events", function()
    local f = start(); step(); local clears = clearCount
    f:Hide(); ARC.OnInspectReady("A")
    assert(not ARC.inspectRequest and not f.entry.gear and clearCount == clears)
end)
test("open Blizzard inspector pauses background queue", function()
    start(); ARC.playerCheckFrame:Hide()
    ARC.roster["Bob-Realm"] = { unit = "other" }
    ARC.inspectQueue = { "other" }; local calls = notifyCount; step()
    assert(notifyCount == calls and not ARC.inspectRequest)
end)
test("slash command and real event handlers work without an open inspector", function()
    local f = start(); f:Hide(); InspectFrame:Hide(); now = now + 3
    SlashCmdList.ARC("check")
    ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
    assert(ARC.inspectRequest and ARC.inspectRequest.startedAt)
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "INSPECT_READY", "A")
    assert(not f.busy and f.entry.gear.scanned)
end)
test("new inspect window replaces snapshot with the explicitly chosen player", function()
    local f = start(); step()
    InspectFrame_Show("other"); button.scripts.OnClick(button)
    assert(f.entry.guid == "B" and f.busy)
    step(); ARC.OnInspectReady("A"); assert(f.busy)
    ARC.OnInspectReady("B"); assert(not f.busy and f.entry.gear.scanned)
end)
test("the native roster switches views without ElvUI or a saved preference",function()
    ARC:Show()
    local f=ARC.frame
    assert(not f.elvuiSkinned and not ARC_CharDB.rosterView and f.view=="overview")
    assert(f.views.overview.selected:IsShown() and not f.views.pull.selected:IsShown())
    f.views.pull.scripts.OnClick()
    assert(f.rows[1].reason:IsShown() and f.rows[1].result:IsShown() and not f.rows[1].flask:IsShown())
    assert(ARC:GetRosterView()=="pull" and ARC_CharDB.rosterView=="pull")
    ARC:Hide(); ARC:Show()
    assert(f.view=="pull" and not ARC:SetRosterView("unknown") and f.view=="pull")
    local original=ARC_CharDB
    ARC_CharDB={language="skSK",rosterView="bad-data"}
    ARC:Render()
    assert(f.view=="overview" and f.rows[1].flask:IsShown() and not f.rows[1].result:IsShown())
    ARC_CharDB=original
    ARC:Render()
    assert(f.view=="pull")
    f.views.overview.scripts.OnClick()
    ARC:Hide()
end)

test("standalone and ElvUI widget branches both load", function()
    local f = start(); assert(not f.arcSkinned); f:Hide()
    methods.SetTemplate = function(self, template) self.appliedTemplate = template end
    methods.FontTemplate = function(self, font, size) self.appliedFont = font end
    methods.CreateBackdrop = function(self) self.backdrop = CreateFrame("Frame", nil, self.parent) end
    local S = {
        HandleButton = function(_, b) b.skinned = true end,
        HandleCheckBox = function(_, b) b.skinned = true end,
        HandleEditBox = function(_, b) b.skinned = true end,
        HandleSliderFrame = function(_, b) b.skinned = true end,
        HandleCloseButton = function() end,
        HandleScrollBar = function(_, b) b.skinned = true end,
    }
    ElvUI = { { media = { normFont = "ElvUIFont", blankTex = "blank", bordercolor = { 0, 0, 0 }, rgbvaluecolor = { 0, 1, 1 } }, GetModule = function() return S end } }
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "ADDON_LOADED", "ElvUI")
    assert(button.skinned and characterButton.skinned)
    f = start(); step(); ARC.OnInspectReady("A")
    assert(f.arcSkinned and f.appliedTemplate == "Transparent" and f.refresh.skinned)
    assert(f.lines[1].value.appliedFont == "ElvUIFont")
    ARC:Show()
    assert(ARC.frame.elvuiSkinned and ARC.frame.rows[1].elvuiSkinned)
    assert(ARC.frame.readyYes.skinned and ARC.frame.readyNo.skinned)
    assert(ARC.frame.views.overview.skinned and ARC.frame.views.pull.skinned)
    assert(ARC.frame.sessionButton.skinned)
    assert(ARCMainRosterScrollFrameScrollBar.skinned)
    assert(ARCOptionsLanguage.skinned and ARCOptionsMinIlvlApply.skinned and ARCOptionsDemoRoster.skinned)
    assert(ARCOptionsManual.skinned and ARCOptionsMinIlvl.skinned and ARCOptionsOpacity.skinned)
end)
test("window opacity saves immediately and remains applied through ElvUI", function()
    ARCOptionsOpacity.scripts.OnValueChanged(ARCOptionsOpacity, 55)
    assert(ARC_DB.windowOpacity == 0.55)
    assert(ARC.frame.backdropColor and ARC.frame.backdropColor[4] == 0.55)
    ARC:TrySkinElvUI()
    assert(ARC.frame.backdropColor[4] == 0.55)
end)
test("random demo roster is isolated from live data and cleared by a real ready check", function()
    local liveRoster = ARC.roster
    ARCOptionsDemoRoster.scripts.OnClick(ARCOptionsDemoRoster)
    local tanks, healers, damage, total = 0, 0, 0, 0
    for _, key in ipairs(ARC.demoOrder) do
        local entry = ARC.demoRoster[key]
        total = total + 1
        if entry.role == "TANK" then tanks = tanks + 1
        elseif entry.role == "HEALER" then healers = healers + 1
        elseif entry.role == "DAMAGER" then damage = damage + 1 end
    end
    assert(total == 10 and tanks == 2 and healers == 2 and damage == 6)
    assert(ARC.roster == liveRoster)
    for key in pairs(ARC.roster) do assert(not key:find("Demo", 1, true)) end
    assert(ARC.frame.title:GetText():find("DEMO", 1, true) and ARC.frame.announce.disabled)
    ARC.frame.views.pull.scripts.OnClick()
    local first=ARC.frame.rows[1]
    first.scripts.OnMouseUp(first,"LeftButton")
    assert(ARC.frame.selectedName==ARC.demoOrder[1] and first.reason:IsShown())
    assert(ARC.frame.announce.disabled and ARC.frame.readyYes.disabled and not ARC.frame.fill:IsShown())
    ARC.frame.views.overview.scripts.OnClick()
    assert(first.spec.texture[1]==ARC.demoRoster[first.fullName].specIcon and first.spec:IsShown())
    assert(ARCOptionsDemoRoster:GetText() == "Exit Demo Roster")
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "READY_CHECK", "SomeoneElse", 30)
    assert(not ARC.demoRoster and not ARC.demoOrder)
    assert(not ARC.frame.selectedName)
    assert(ARCOptionsDemoRoster:GetText() == "Load Random 10-player Demo")
end)
local function readyEvent(event, ...)
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, event, ...)
end
local function beginReady()
    readyStatus, readyTimeLeft = "waiting", 30
    readyEvent("READY_CHECK", "SomeoneElse", 30)
end
test("saved-variable schema upgrades legacy data without resets and preserves newer schemas", function()
    local original = ARC_DB
    local sessions = { { marker = "keep" } }
    ARC_DB = {
        manualMode = true, minItemLevel = 477, windowOpacity = 0.58, sessions = sessions,
        minimap = { hide = true, angle = 91 }, futureUnknownField = "keep",
    }
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.schemaVersion == ARC.DB_SCHEMA_VERSION)
    assert(ARC_DB.manualMode and ARC_DB.minItemLevel == 477 and ARC_DB.windowOpacity == 0.58)
    assert(ARC_DB.sessions == sessions and ARC_DB.futureUnknownField == "keep")
    assert(ARC_DB.minimap.hide and ARC_DB.minimap.angle == 91)

    local futureVersion = ARC.DB_SCHEMA_VERSION + 3
    ARC_DB = { schemaVersion = futureVersion, manualMode = true, futureUnknownField = "keep" }
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.schemaVersion == futureVersion and ARC_DB.futureUnknownField == "keep")
    assert(ARC_DB.manualMode and type(ARC_DB.raidSetup) == "table")

    ARC_DB = "corrupt"
    ARC.Internal.ARC_InitDB()
    assert(type(ARC_DB) == "table" and ARC_DB.schemaVersion == ARC.DB_SCHEMA_VERSION and ARC_DB.windowOpacity == 0.7)
    ARC_DB = original
end)
test("manual mode never opens a hidden window or auto-answers", function()
    ARC:Hide(); local calls = responseCount
    assert(ARC_DB.manualMode == false)
    SlashCmdList.ARC("manual on"); beginReady()
    assert(ARC_DB.manualMode and ARCOptionsManual:GetChecked())
    assert(not ARC:IsVisible() and ARC.readyCheckActive and responseCount == calls)
    SlashCmdList.ARC("")
    assert(ARC:IsVisible() and not ARC.frame.readyYes.disabled)
    beginReady(); assert(ARC:IsVisible(), "Manual mode must not close an already-open window")
end)
test("manual mode commands, options and saved setting agree", function()
    SlashCmdList.ARC("manual off"); assert(not ARC_DB.manualMode)
    SlashCmdList.ARC("manual"); assert(ARC_DB.manualMode)
    SlashCmdList.ARC("manual invalid"); assert(ARC_DB.manualMode)
    ARC.Internal.ARC_InitDB(); assert(ARC_DB.manualMode)
    ARCOptionsManual:SetChecked(false); ARCOptionsManual.scripts.OnClick(ARCOptionsManual)
    assert(not ARC_DB.manualMode)
    ARC:Hide(); beginReady(); assert(ARC:IsVisible())
end)
test("minimap still opens ARC in manual mode without sending a response", function()
    ARC:SetManualMode(true); ARC:Hide(); local calls = responseCount
    ARC.minimapButton.scripts.OnClick(ARC.minimapButton, "LeftButton")
    assert(ARC:IsVisible() and responseCount == calls)
    ARC:SetManualMode(false)
end)
test("Ready sends 1 exactly once and dismisses the stock dialog", function()
    ReadyCheckFrame = CreateFrame("Frame", "ReadyCheckFrame")
    beginReady(); local calls = responseCount
    ARC.frame.readyYes.scripts.OnClick(ARC.frame.readyYes)
    assert(responseCount == calls + 1 and responseValue == 1 and not ReadyCheckFrame:IsShown())
    assert(ARC.frame.readyYes.disabled and ARC.frame.readyNo.disabled)
    ARC.frame.readyNo.scripts.OnClick(ARC.frame.readyNo)
    assert(responseCount == calls + 1)
end)
test("Not Ready uses the legacy nil argument", function()
    beginReady(); local calls = responseCount
    ARC.frame.readyNo.scripts.OnClick(ARC.frame.readyNo)
    assert(responseCount == calls + 1 and responseValue == nil and readyStatus == "notready")
end)
test("finished, expired and already-answered checks disable responses", function()
    beginReady(); readyEvent("READY_CHECK_FINISHED"); local calls = responseCount
    ARC.frame.readyYes.scripts.OnClick(ARC.frame.readyYes); assert(responseCount == calls)
    beginReady(); readyTimeLeft = 0; ARC:Render(); assert(ARC.frame.readyYes.disabled)
    beginReady(); readyStatus = "ready"; ARC:Render(); assert(ARC.frame.readyYes.disabled)
    beginReady(); readyEvent("READY_CHECK_CONFIRM", "player"); assert(ARC.frame.readyYes.disabled)
end)
test("event deadline protects clients with no ready-check timer API", function()
    local timer = GetReadyCheckTimeLeft; GetReadyCheckTimeLeft = nil
    beginReady(); now = now + 31; ARC:Render(); assert(ARC.frame.readyYes.disabled)
    GetReadyCheckTimeLeft = timer
end)
test("failed response keeps the stock dialog available", function()
    local confirm = ConfirmReadyCheck
    ConfirmReadyCheck = function() error("API blocked") end
    beginReady(); ReadyCheckFrame:Show()
    ARC.frame.readyYes.scripts.OnClick(ARC.frame.readyYes)
    assert(not ARC.readyCheckResponded and ReadyCheckFrame:IsShown())
    ConfirmReadyCheck = confirm
end)
test("exact item-level entry applies only on Enter or Apply", function()
    ARC.optionsPanel.refresh()
    assert(ARCOptionsMinIlvl.kind == "EditBox")
    ARCOptionsMinIlvl:SetText("456")
    assert(ARC_DB.minItemLevel == 450)
    ARCOptionsMinIlvl.scripts.OnEnterPressed(ARCOptionsMinIlvl)
    assert(ARC_DB.minItemLevel == 456 and ARC.forceSelfGearScan)
    for _, e in pairs(ARC.roster) do assert(not e.lastGearScan and not e.gear) end
    ARCOptionsMinIlvl:SetText("457")
    ARCOptionsMinIlvlApply.scripts.OnClick(ARCOptionsMinIlvlApply)
    assert(ARC_DB.minItemLevel == 457)
end)
test("invalid input preserves the saved threshold and Escape cancels edits", function()
    for _, value in ipairs({ "", "abc", "399", "601", "450.5", "-1" }) do
        ARCOptionsMinIlvl:SetText(value)
        ARCOptionsMinIlvlApply.scripts.OnClick(ARCOptionsMinIlvlApply)
        assert(ARC_DB.minItemLevel == 457, value)
    end
    ARCOptionsMinIlvl:SetText("555")
    ARCOptionsMinIlvl.scripts.OnEscapePressed(ARCOptionsMinIlvl)
    assert(ARCOptionsMinIlvl:GetText() == "457" and ARC_DB.minItemLevel == 457)
    assert(ARC:SetMinimumItemLevel("400")); assert(ARC:SetMinimumItemLevel("600"))
    assert(ARC:SetMinimumItemLevel("450"))
end)
local function policyScan(overrides, specID, class, role, professions)
    gearOverrides = overrides or {}
    local primary = ARC.GEAR_RULES.specPrimary[specID or 62]
    if gearOverrides[6] == nil then
        gearOverrides[6] = { gems = { primary == "STR" and 76696 or primary == "AGI" and 76692 or 76694 } }
    end
    local entry = { specID = specID or 62, class = class or "MAGE", role = role or "DAMAGER",
        professions = professions, professionsKnown = professions ~= nil, professionSource = "test" }
    ARC:AnalyzeUnitGear("target", entry)
    return entry.gear
end
local function cleanGear()
    return { [1] = { level = 500, gems = { 76694, 76694 } }, [3] = { enchant = 4806 } }
end

test("a clean report hides all item rows and zero counters", function()
    local f = start(); gearOverrides = cleanGear(); step(); ARC.OnInspectReady("A")
    local text = contents(f)
    assert(f.entry.gear.auditComplete and f.entry.gear.issueCount == 0)
    assert(text:find("No gear issues found", 1, true))
    assert(not text:find("Head:", 1, true) and not text:find("UNVERIFIED", 1, true))
    assert(not text:find("READINESS", 1, true) and not text:find("Missing enchants:", 1, true))
    local visible = 0
    for _, row in ipairs(f.lines) do if row:IsShown() then visible = visible + 1 end end
    assert(visible == f.lineCount, "Rows reused from an older report must be hidden")
end)
test("class armor specialization rejects only recognized wrong armor", function()
    local gear = policyScan({ [1] = { subType = "Plate" } }, 62, "MAGE")
    assert(#gear.wrongArmor == 1 and gear.wrongArmor[1]:find("Head", 1, true))
    assert(gear.slots[1].issues[#gear.slots[1].issues]:find("expected cloth", 1, true))
    gear = policyScan({ [1] = { subType = "Cloth" } }, 62, "MAGE")
    assert(#gear.wrongArmor == 0)
    gear = policyScan({ [1] = { subType = "Server Custom Armor" } }, 62, "MAGE")
    assert(#gear.wrongArmor == 0, "Unknown localized/custom armor must not become a false failure")
end)
test("one-handed main weapons require a confirmed equipped off-hand", function()
    local gear = policyScan({ [16] = { equipLoc = "INVTYPE_WEAPON" } })
    assert(#gear.missingItems == 1 and gear.missingItems[1] == "Off hand")
    assert(gear.slots[#gear.slots].issues[1]:find("one%-handed main weapon"))
    gear = policyScan({ [16] = { equipLoc = "INVTYPE_WEAPONMAINHAND" },
        [17] = { equipped = true, equipLoc = "INVTYPE_HOLDABLE" } })
    assert(#gear.missingItems == 0)
    gear = policyScan({ [16] = { equipLoc = "INVTYPE_2HWEAPON" } })
    assert(#gear.missingItems == 0)
end)
test("broken remote item APIs become pending instead of false gear failures", function()
    local oldLink, oldInfo, oldStats, oldGem = GetInventoryItemLink, GetItemInfo, GetItemStats, GetItemGem
    local oldTooltip = ARCGearScanTooltip.SetInventoryItem
    GetInventoryItemLink = function() error("broken equipment API") end
    local gear = policyScan()
    GetInventoryItemLink = oldLink
    assert(not gear.scanned and #gear.pendingSlots == 16 and gear.issueCount == 0)
    assert(#gear.missingItems == 0 and #gear.unverified == 16)

    GetItemInfo = function() error("broken item info") end
    GetItemStats = function() error("broken item stats") end
    GetItemGem = function() error("broken item gem") end
    ARCGearScanTooltip.SetInventoryItem = function() error("broken item tooltip") end
    gear = policyScan()
    GetItemInfo, GetItemStats, GetItemGem = oldInfo, oldStats, oldGem
    ARCGearScanTooltip.SetInventoryItem = oldTooltip
    assert(not gear.scanned and #gear.pendingSlots > 0 and gear.issueCount == 0)
    assert(#gear.unverified > 0 and #gear.missingItems == 0 and #gear.wrongArmor == 0)
end)
test("rare, Perfect, profession and legendary MoP gems are accepted", function()
    start()
    for _, id in ipairs({ 76694, 76628, 83150, 89882, 76885, 95347, 77542, 76699 }) do
        local gear = policyScan({ [1] = { gems = { id, id } } })
        assert(#gear.badGems == 0 and #gear.unverified == 0, "Unexpected rejection: " .. id)
    end
end)
test("green quality and old expansion gems fail even with useful stats", function()
    start()
    gemOverrides[76564] = { name = "Brilliant Pandarian Garnet", quality = 2, level = 90 }
    gemOverrides[52207] = { name = "Brilliant Inferno Ruby", quality = 3, level = 85 }
    local gear = policyScan({ [1] = { gems = { 76564, 52207 } } })
    assert(#gear.badGems == 2 and gear.badGems[1]:find("below rare", 1, true))
    assert(gear.badGems[2]:find("older than", 1, true))
end)
test("wrong primary gems and hybrid PvP gems have distinct reasons", function()
    start()
    local gear = policyScan({ [1] = { gems = { 76696, 76685 } } })
    assert(#gear.badGems == 2)
    assert(gear.badGems[1]:find("expected INT", 1, true))
    assert(gear.badGems[2]:find("PvP bonus", 1, true))
end)
test("green PvP gems are not hidden by the quality failure", function()
    start()
    gemOverrides[76503] = { name = "Stormy Lapis Lazuli", quality = 2, level = 90,
        liveStats = { ITEM_MOD_PVP_POWER_SHORT = 120 } }
    local gear = policyScan({ [1] = { gems = { 76503 } } })
    assert(#gear.badGems == 1 and gear.badGems[1]:find("below rare", 1, true))
    assert(gear.badGems[1]:find("PvP bonus", 1, true))
end)
test("PvP meta effects and wrong legendary proc are rejected", function()
    start()
    for _, id in ipairs({ 76890, 76891, 76892, 76893, 76894, 95348 }) do
        local gear = policyScan({ [1] = { gems = { id } } })
        assert(#gear.badGems == 1 and gear.badGems[1]:find("PvP bonus", 1, true), id)
    end
    local gear = policyScan({ [1] = { gems = { 95346 } } })
    assert(gear.badGems[1]:find("physical spec", 1, true))
    gear = policyScan({ [1] = { gems = { 95345 } } })
    assert(gear.badGems[1]:find("requires role HEALER", 1, true))
end)
test("top PvE metas follow spec and allow DPS alternatives for tanks and healers", function()
    start()
    for _, id in ipairs({ 76879, 76885, 95347 }) do
        local gear = policyScan({ [1] = { gems = { id } } }, 62, "MAGE", "DAMAGER")
        assert(#gear.badGems == 0, "INT caster meta rejected: " .. id)
    end
    for _, id in ipairs({ 76888, 95345, 76885, 95347 }) do
        local gear = policyScan({ [1] = { gems = { id } } }, 257, "PRIEST", "HEALER")
        assert(#gear.badGems == 0, "healer meta rejected: " .. id)
    end
    for _, id in ipairs({ 76895, 76896, 76897, 95344, 76886, 95346 }) do
        local gear = policyScan({ [1] = { gems = { id } } }, 73, "WARRIOR", "TANK")
        assert(#gear.badGems == 0, "tank meta rejected: " .. id)
    end
    local gear = policyScan({ [1] = { gems = { 76887 } } })
    assert(#gear.badGems == 1 and gear.badGems[1]:find("not an approved", 1, true))
    gear = policyScan({ [1] = { gems = { 76895 } } })
    assert(#gear.badGems == 1 and gear.badGems[1]:find("role TANK", 1, true))
end)
test("raid belts require a filled buckle socket and audit its gem", function()
    start()
    local gear = policyScan({ [6] = { gems = {} } })
    local waist = gear.slots[5]
    assert(waist.label == "Waist" and gear.missingGems >= 1)
    assert(table.concat(waist.issues, " "):find("Living Steel Belt Buckle", 1, true))
    gear = policyScan({ [6] = { gems = { 76694 } } })
    assert(not table.concat(gear.slots[5].issues, " "):find("Belt Buckle", 1, true))
    gear = policyScan({ [6] = { gems = { 76685 } } })
    assert(#gear.badGems == 1 and gear.badGems[1]:find("PvP bonus", 1, true))
end)
test("gems in extra sockets are audited even when base sockets are absent", function()
    start()
    local gear = policyScan({ [6] = { gems = { 76685 }, enchant = 99999 } })
    assert(#gear.badGems == 1 and gear.badGems[1]:find("Waist:", 1, true))
    assert(#gear.unverified == 0 and #gear.badEnchants == 0, "Buckle is not a stat enchant")
end)
test("cold gem data retries locally without losing equipped item level", function()
    local f = start(); gemCold = true; step(); local calls = notifyCount; ARC.OnInspectReady("A")
    local gear = f.entry.gear
    assert(f.busy and gear.scanned and gear.averageItemLevel == 496 and gear.validationPending)
    assert(not gear.auditComplete and gear.missingGems == 1 and #gear.badGems == 0)
    assert(contents(f):find("UNVERIFIED", 1, true))
    gemCold = false; step(1)
    assert(not f.busy and f.entry.gear.auditComplete and notifyCount == calls)
end)
test("unavailable gem API yields an explicit unknown, not a pass", function()
    start(); local api = GetItemGem; GetItemGem = nil
    local gear = policyScan(cleanGear())
    GetItemGem = api
    assert(gear.scanned and not gear.validationPending and not gear.auditComplete)
    assert(gear.issueCount == 0 and #gear.unverified == 3)
end)
test("unknown custom gem or enchant cannot produce a green OK", function()
    local f = start()
    gemOverrides[99999] = { name = "Custom Gem", quality = 4, level = 90 }
    gearOverrides = cleanGear(); gearOverrides[1].gems = { 99999, 76694 }; gearOverrides[9] = { enchant = 9999 }
    step(); ARC.OnInspectReady("A")
    assert(not f.busy and not f.entry.gear.auditComplete and f.entry.gear.issueCount == 0)
    assert(#f.entry.gear.unverified == 2 and contents(f):find("UNVERIFIED", 1, true))
    assert(not contents(f):find("No gear issues found", 1, true))
    ARC:Show()
    local selfEntry = ARC.roster["Me-Realm"]
    assert(selfEntry and not selfEntry.gear.auditComplete)
    assert(ARC.frame.rows[1].gear:GetText() == "?")
end)
test("top tier, lower rank and wrong-stat enchants are distinguished", function()
    start()
    local gear = policyScan({ [3] = { enchant = 4806 }, [7] = { enchant = 4825 }, [16] = { enchant = 4442 } })
    assert(#gear.badEnchants == 0)
    gear = policyScan({ [3] = { enchant = 4909 }, [7] = { enchant = 5003 }, [16] = { enchant = 4441 } })
    assert(#gear.badEnchants == 3 and gear.badEnchants[1]:find("below the approved", 1, true))
    gear = policyScan({ [9] = { enchant = 4415 }, [16] = { enchant = 4444 } })
    assert(#gear.badEnchants == 2 and gear.badEnchants[1]:find("expected INT", 1, true))
end)
test("all-stat enchants and physical adaptive procs are not false positives", function()
    start()
    local gear = policyScan({ [5] = { enchant = 4419 } })
    assert(#gear.badEnchants == 0)
    gear = policyScan({ [16] = { enchant = 4444 } }, 103, "DRUID")
    for _, issue in ipairs(gear.badEnchants) do assert(not issue:find("Main hand:", 1, true)) end
end)
test("PvP enchants fail, but PvE-equivalent cosmetic variants pass", function()
    start()
    local gear = policyScan({ [5] = { enchant = 4417 }, [16] = { enchant = 5035 } })
    assert(#gear.badEnchants == 2 and gear.badEnchants[1]:find("PvP-oriented", 1, true))
    gear = policyScan({ [16] = { enchant = 5124 } })
    assert(#gear.badEnchants == 0)
end)
test("profession top enchants and ring enchants are supported", function()
    start()
    for _, pair in ipairs({ {3,4915}, {7,4895}, {9,4877}, {10,4898}, {15,4892}, {11,4360}, {12,4360} }) do
        local gear = policyScan({ [pair[1]] = { enchant = pair[2] } })
        assert(#gear.badEnchants == 0 and #gear.unverified == 0, pair[2])
    end
    local gear = policyScan({ [11] = { enchant = 0 }, [12] = { enchant = 0 } })
    assert(#gear.missingEnchants == 1, "Only default shoulder is missing; rings are optional")
end)
test("confirmed professions require only reliably visible gear bonuses", function()
    start()
    local gear = policyScan({ [11] = { enchant = 0 }, [12] = { enchant = 0 } }, 62, "MAGE", "DAMAGER", { [333]=true })
    assert(table.concat(gear.missingEnchants, " "):find("Ring 1", 1, true))
    assert(table.concat(gear.missingEnchants, " "):find("Ring 2", 1, true))

    gear = policyScan({}, 62, "MAGE", "DAMAGER", { [755]=true })
    assert(#gear.professionIssues == 1 and gear.professionIssues[1]:find("0/2", 1, true))
    gear = policyScan({ [1] = { gems = { 83150, 83150 } } }, 62, "MAGE", "DAMAGER", { [755]=true })
    assert(#gear.professionIssues == 0 and #gear.badGems == 0)

    gear = policyScan({ [9] = { gems = {} }, [10] = { gems = {} } }, 62, "MAGE", "DAMAGER", { [164]=true })
    assert(table.concat(gear.slots[8].issues, " "):find("Blacksmithing", 1, true))
    assert(table.concat(gear.slots[9].issues, " "):find("Blacksmithing", 1, true))

    gear = policyScan({ [1] = { gems = { 83150 } } }, 62, "MAGE", "DAMAGER", {})
    assert(#gear.badGems == 1 and gear.badGems[1]:find("requires Jewelcrafting", 1, true))
    gear = policyScan({ [1] = { gems = { 83150 } } })
    assert(#gear.badGems == 0, "Unknown remote professions must not create an ownership failure")
end)
test("runeforges stay valid for death knights, not for other classes", function()
    start()
    local gear = policyScan({ [16] = { enchant = 3368 } }, 251, "DEATHKNIGHT")
    for _, issue in ipairs(gear.badEnchants) do assert(not issue:find("Main hand:", 1, true)) end
    gear = policyScan({ [16] = { enchant = 3368 } })
    assert(#gear.badEnchants == 1 and gear.badEnchants[1]:find("requires DEATHKNIGHT", 1, true))
end)
test("hunter scopes, caster offhands and shields use their own rules", function()
    start()
    local gear = policyScan({ [16] = { enchant = 4699, equipLoc = "INVTYPE_RANGED" } }, 253, "HUNTER")
    assert(gear.averageItemLevel == 496, "Hunter ranged weapon must occupy two average-ilvl slots")
    for _, issue in ipairs(gear.badEnchants) do assert(not issue:find("Main hand:", 1, true)) end
    gear = policyScan({ [17] = { equipped = true, enchant = 4434, equipLoc = "INVTYPE_HOLDABLE" } })
    assert(#gear.badEnchants == 0)
    gear = policyScan({ [17] = { equipped = true, enchant = 4442, equipLoc = "INVTYPE_HOLDABLE" } })
    assert(#gear.badEnchants == 1 and gear.badEnchants[1]:find("different item type", 1, true))
end)
test("many findings stay scrollable without raid-readiness noise", function()
    local f = start()
    for _, slot in ipairs({ 1,2,3,5,6,7,8,9,10,11,12,13,14,15,16 }) do
        gearOverrides[slot] = { gems = { 76685, 76696 }, level = 440 }
    end
    f.entry.buffs.flask, f.entry.buffs.food = false, false
    step(); ARC.OnInspectReady("A")
    local text = contents(f)
    assert(f.content.height > 620 and text:find("GEAR CHECK", 1, true))
    assert(not text:find("READINESS", 1, true) and not text:find("Not active at check", 1, true))
end)
test("self specialization changes invalidate cached gem and enchant checks", function()
    start(); ARC.forceSelfGearScan = false; ARC.selfDirty = false
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_SPECIALIZATION_CHANGED", "player")
    assert(ARC.forceSelfGearScan and ARC.selfDirty)
end)

local function menuStart()
    local f = start()
    f:Hide(); InspectFrame:Hide()
    UIDROPDOWNMENU_MENU_LEVEL = 1
    units.focus, units.mouseover, units.party1 = nil, nil, nil
    return f
end
local function popup(which, unit, name, server)
    UnitPopup_ShowMenu({ server = server }, which, unit, name)
    for _, item in ipairs(popupItems) do
        if item.text == "ARC Check" then return item end
    end
end

test("player context menu appends a lazy check and completes the selected player", function()
    local f = menuStart()
    local calls, closes = notifyCount, popupCloseCount
    local item = assert(popup("PLAYER", "target"))
    assert(#popupItems == 2 and popupItems[1].text == "Blizzard entry")
    assert(not item.disabled and item.notCheckable and item.tooltipOnButton)
    assert(not f:IsShown() and notifyCount == calls, "Opening a menu must not inspect")
    item.func()
    assert(f:IsShown() and f.entry.guid == "A" and popupCloseCount == closes + 1)
    step(); ARC.OnInspectReady("A")
    assert(not f.busy and f.entry.gear.scanned)
end)

test("context menu installs once and supports party, raid, target and focus", function()
    menuStart()
    ARC:InitPlayerCheckMenu(); ARC:InitPlayerCheckMenu()
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_ENTERING_WORLD")
    units.party1 = alice
    for _, which in ipairs({ "PARTY", "RAID_PLAYER", "RAID", "TARGET", "FOCUS" }) do
        assert(popup(which, "party1") and #popupItems == 2, which)
    end
    units.party1 = nil
end)

test("self check uses local APIs without sending an inspect request", function()
    local f = menuStart()
    f:Hide()
    local calls = notifyCount
    local item = assert(popup("SELF", "player"))
    assert(not item.disabled and item.tooltipText:find("Local PvE", 1, true))
    item.func()
    assert(f:IsShown() and f.entry.guid == "SELF" and f.entry.gear.scanned)
    assert(f.entry.specID == 62 and f.entry.talents.source == "self")
    assert(not f.busy and f.capturedAt and notifyCount == calls, "Self-check must not call NotifyInspect")
    f:Hide()

    units.target = nil
    SlashCmdList.ARC("check")
    assert(f:IsShown() and f.entry.guid == "SELF" and notifyCount == calls)
    f:Hide()
    SlashCmdList.ARC("check self")
    assert(f:IsShown() and f.entry.guid == "SELF" and notifyCount == calls)
    units.target = alice
end)

test("submenus, pets, NPCs and missing units do not offer checks", function()
    menuStart()
    UIDROPDOWNMENU_MENU_LEVEL = 2
    assert(not popup("PLAYER", "target") and #popupItems == 0)
    UIDROPDOWNMENU_MENU_LEVEL = 1
    assert(not popup("PET", "target"))
    alice.isPlayer = false
    assert(not popup("TARGET", "target"))
    alice.isPlayer = nil
    assert(not popup("PLAYER", "missing", "Alice-Realm"), "No fallback from a missing explicit unit")
end)

test("offline and out-of-range players have disabled and revalidated menu checks", function()
    local f = menuStart()
    local calls = notifyCount
    for _, field in ipairs({ "online", "visible" }) do
        alice[field] = false
        local item = assert(popup("PLAYER", "target"))
        assert(item.disabled)
        item.func()
        assert(not f:IsShown() and notifyCount == calls)
        alice[field] = true
    end
    local api = CanInspect
    CanInspect = function() error("unavailable API") end
    assert(popup("PLAYER", "target").disabled)
    CanInspect = api
    local item = assert(popup("PLAYER", "target"))
    alice.visible = false
    item.func()
    assert(not f:IsShown() and notifyCount == calls)
    alice.visible = true
end)

test("menu clicks never inspect a replacement target or alter the saved report", function()
    local f = menuStart()
    local entry, calls = f.entry, notifyCount
    local item = assert(popup("PLAYER", "target"))
    units.target = bob
    item.func()
    assert(not f:IsShown() and f.entry == entry and notifyCount == calls)
    units.target = alice
end)

test("menu identity survives dropdown reuse when the original player is still known", function()
    local f = menuStart()
    local dropdown = {}
    UnitPopup_ShowMenu(dropdown, "PLAYER", "target")
    local item = popupItems[2]
    units.focus, units.target = alice, bob
    UnitPopup_ShowMenu(dropdown, "PLAYER", "target")
    item.func()
    assert(f:IsShown() and f.entry.guid == "A" and f.entry.unit == "focus")
    step(); ARC.OnInspectReady("A")
    assert(not f.busy and f.entry.gear.scanned)
    units.focus, units.target = nil, alice
end)

test("name-only menus require an exact known player and realm", function()
    menuStart()
    assert(popup("FRIEND", nil, "Alice-Realm"))
    assert(popup("FRIEND", nil, "Alice"))
    assert(popup("CHAT_ROSTER", nil, "Alice", "Realm"))
    assert(not popup("FRIEND", nil, "Unknown"))
    assert(not popup("FRIEND_OFFLINE", nil, "Offline-Realm"))
    assert(not popup("FRIEND", nil, "Alice-OtherRealm"))
    assert(not popup("BN_FRIEND", nil, "Alice-Realm"))
    alice.realm = "Other Realm"
    assert(not popup("FRIEND", nil, "Alice"), "Unqualified names are local-realm only")
    assert(popup("FRIEND", nil, "Alice", "OtherRealm"))
    assert(popup("CHAT_ROSTER", nil, "Alice-OtherRealm"))
    alice.realm = nil
end)

test("name-only menus can resolve party units but reject ambiguous identities", function()
    menuStart()
    local api = ARC.Internal.GetGroupUnits
    ARC.Internal.GetGroupUnits = function() return { "player", "party1" } end
    units.target, units.party1 = bob, alice
    assert(popup("FRIEND", nil, "Alice-Realm"))
    units.focus = { guid = "IMPOSTOR", name = "Alice", online = true, visible = true }
    assert(not popup("FRIEND", nil, "Alice-Realm"))
    units.focus, units.party1, units.target = nil, nil, alice
    ARC.Internal.GetGroupUnits = api
end)

test("ARC row menu keeps existing actions and pins ARC Check to the row player", function()
    local f = menuStart()
    ARC:Show()
    local row = ARC:EnsureRow(2)
    local entry = { unit = "target", name = "Alice", fullName = "Alice-Realm" }
    ARC.roster[entry.fullName], row.fullName = entry, entry.fullName
    row.scripts.OnMouseUp(row, "RightButton")
    local actions = {}
    for _, item in ipairs(rowMenu) do actions[item.text] = item end
    assert(actions.Whisper and actions.Inspect and actions["Remind (confirmed issues)"])
    local item = assert(actions["ARC Check"])
    entry.unit = "other"
    item.func()
    assert(f:IsShown() and f.entry.guid == "A")
    f:Hide()
    row.scripts.OnMouseUp(row, "RightButton")
    for _, action in ipairs(rowMenu) do assert(action.text ~= "ARC Check", "Reject recycled row unit") end
    ARC:Hide()
end)

test("missing optional player-check module leaves row menu usable", function()
    menuStart(); ARC:Show()
    local row = ARC:EnsureRow(2)
    row.fullName = "Alice-Realm"
    ARC.roster[row.fullName] = { unit = "target", name = "Alice", fullName = row.fullName }
    local builder = ARC.CreatePlayerCheckMenuItem
    ARC.CreatePlayerCheckMenuItem = nil
    row.scripts.OnMouseUp(row, "RightButton")
    assert(#rowMenu == 5 and rowMenu[2].text == "Whisper")
    ARC.CreatePlayerCheckMenuItem = builder
    ARC:Hide()
end)
local function withGlobals(replacements, fn)
    local old = {}
    for key, value in pairs(replacements) do old[key] = _G[key]; _G[key] = value end
    local ok, reason = pcall(fn)
    for key in pairs(replacements) do _G[key] = old[key] end
    assert(ok, reason)
end

test("empty talents are errors in the report and raid columns, not glyphs", function()
    local f = start()
    talentMissing = { [2] = true, [6] = true }
    step(); ARC.OnInspectReady("A")
    assert(f.entry.talents.code == "101110" and #f.entry.talents.missing == 2)
    assert(contents(f):find("Empty available talent slots", 1, true))
    assert(contents(f):find("Tier 6 (level 90)", 1, true))
    ARC:Show()
    local row = ARC.frame.rows[1]
    assert(row.tal:GetText() == "!2" and row.tal.textColor[2] == 0.25)
    assert(ARC.frame.signals.tal:IsShown() and ARC.frame.signals.tal.label:GetText()=="Talents: 1")
    ARC:Hide()
end)

test("talents only require unlocked tiers, including death knight unlock levels", function()
    start(); talentMissing = { [2] = true, [3] = true, [4] = true, [5] = true, [6] = true }
    units.player.level = 30
    local entry = {}
    ARC:ScanTalents("player", entry, false)
    assert(entry.talents.code == "10xxxx" and #entry.talents.missing == 1)
    units.player.class, units.player.level = "DEATHKNIGHT", 56
    ARC:ScanTalents("player", entry, false)
    assert(entry.talents.code == "1xxxxx" and entry.talents.required == 1)
    units.player.level = 55
    ARC:ScanTalents("player", entry, false)
    assert(ARC:GetTalentStatus(entry) == "-")
    units.player.class, units.player.level = nil, nil
end)

test("uncached, mismatched and unsupported talents cannot pass or report empty tiers", function()
    start()
    local entry = {}
    ARC:ScanTalents("target", entry, false)
    assert(not entry.talents.complete and #entry.talents.missing == 0)
    talentCold = true; ARC:ScanTalents("target", entry, true)
    assert(not entry.talents.complete and #entry.talents.missing == 0)
    talentCold, specMissing = false, true
    ARC:ScanTalents("target", entry, true)
    assert(not entry.talents.complete and #entry.talents.missing == 0)
    specMissing = false
    withGlobals({ GetTalentInfo = function() error("wrong API") end }, function()
        ARC:ScanTalents("target", entry, true)
        assert(ARC:GetTalentStatus(entry) == "?")
    end)
    withGlobals({ GetTalentInfo = function() return "Talent", "icon", 1, 1, true end }, function()
        ARC:ScanTalents("target", entry, true)
        assert(not entry.talents.complete and #entry.talents.missing == 0)
    end)
end)

test("all six empty talent tiers are detected only after a matched inspect", function()
    local f = start()
    for tier = 1, 6 do talentMissing[tier] = true end
    step(); ARC.OnInspectReady("B")
    assert(not f.entry.talents)
    ARC.OnInspectReady("A")
    assert(f.entry.talents.complete and #f.entry.talents.missing == 6)
end)

test("expired talent reports become unknown and respec events invalidate them", function()
    start()
    local entry = { talents = ARC:DecodeTalents("111111", "MAGE", 90, "comm") }
    assert(ARC:GetTalentStatus(entry) == "OK")
    now = now + 66
    assert(ARC:GetTalentStatus(entry) == "?")
    ARC.roster["Alice-Realm"] = { talents = entry.talents, specID = 62, lastGearScan = now }
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_SPECIALIZATION_CHANGED", "target")
    assert(not ARC.roster["Alice-Realm"].talents and not ARC.roster["Alice-Realm"].lastGearScan)
    ARC.selfDirty = false
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_TALENT_UPDATE")
    assert(ARC.selfDirty)
end)

local function buffEntry(class, ids, spec)
    if spec == nil then spec = ({ MAGE=62, PALADIN=70, WARRIOR=71, DRUID=102, DEATHKNIGHT=251, MONK=269 })[class] end
    local entry = { class = class, level = 90, specID = spec, online = true, hasARC = true, buffs = { auras = {}, auraNames = {} } }
    for _, id in ipairs(ids or {}) do entry.buffs.auras[id] = true end
    return entry
end

test("rogue, priest, mage and paladin alternatives satisfy self-buff presence", function()
    start()
    for class, ids in pairs({ ROGUE = {2823,8679}, PRIEST = {588,73413}, MAGE = {6117,7302,30482}, PALADIN = {20154,20165,31801,20164} }) do
        local entry = buffEntry(class)
        assert(#ARC:ScanSelfBuffs("target", entry).missing == 1, class)
        for _, id in ipairs(ids) do
            entry = buffEntry(class, { id })
            entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
            assert(ARC:GetSelfBuffStatus(entry) == "OK", class .. " " .. id)
        end
    end
end)

test("self buffs use visible auras and suppress failures on unavailable/dead units", function()
    start()
    for _, kind in ipairs({ "offline", "dead", "unavailable" }) do
        local entry = buffEntry("PRIEST")
        if kind == "offline" then entry.online = false
        elseif kind == "dead" then entry.dead = true
        else entry.buffs = nil end
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 0 and ARC:GetSelfBuffStatus(entry) == "?")
    end
    local entry = buffEntry("PRIEST"); entry.level = 30
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "-")
    entry = buffEntry("WARRIOR")
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "-", "Do not require combat stances or proc buffs")
end)

test("remote Self checks without ARC are skipped as pass", function()
    start()
    local entry = buffEntry("PALADIN")
    entry.hasARC = nil
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    local status, tone, details = ARC:GetSelfBuffStatus(entry)
    assert(status == "OK" and tone == "good" and entry.selfBuffs.skippedNoARC)
    assert(details[1]:find("does not report through ARC", 1, true))
end)

test("self buff localization and English fallback work when aura IDs differ", function()
    start()
    local entry = buffEntry("PRIEST")
    entry.buffs.auraNames["Inner Will"] = true
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
    entry.buffs.auraNames = { ["Localized armor"] = true }
    withGlobals({ GetSpellInfo = function(id) if id == 588 then return "Localized armor" end end }, function()
        assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
    end)
end)

test("shaman shields are spec-aware and imbues need a fresh self report", function()
    start()
    for spec, id in pairs({ [262]=324, [263]=324, [264]=52127 }) do
        local entry = buffEntry("SHAMAN", { id }, spec)
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 0 and #entry.selfBuffs.unknown == 1)
        entry.weaponBuffs, entry.weaponBuffAt = "1x", now
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(ARC:GetSelfBuffStatus(entry) == "OK")
        entry.weaponBuffs = "00"
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 2)
        entry.weaponBuffAt = now - 31
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 0 and #entry.selfBuffs.unknown == 1)
    end
    local entry = buffEntry("SHAMAN", { 324 }, 264)
    assert(ARC:ScanSelfBuffs("target", entry).missing[1] == "Water Shield")
    entry.specID = nil
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
end)

test("legacy weapon enchant tuple reads off-hand at position four, not five", function()
    start(); units.player.class = "SHAMAN"
    gearOverrides[17] = { equipped = true, equipLoc = "INVTYPE_WEAPONOFFHAND" }
    withGlobals({ GetWeaponEnchantInfo = function() return nil, 0, 0, true, 60000, 0 end }, function()
        assert(ARC:ReadSelfWeaponBuffs() == "01")
    end)
    withGlobals({ GetWeaponEnchantInfo = function() return true, 60000, 0, nil, 0, 0 end }, function()
        assert(ARC:ReadSelfWeaponBuffs() == "10")
        gearOverrides[17].equipLoc = "INVTYPE_SHIELD"
        assert(ARC:ReadSelfWeaponBuffs() == "1x", "Shields do not require an imbue")
    end)
    withGlobals({ GetWeaponEnchantInfo = function() error("unavailable") end }, function()
        assert(ARC:ReadSelfWeaponBuffs() == "??")
    end)
    units.player.class = nil
    assert(ARC:ReadSelfWeaponBuffs() == "xx")
end)

test("Symbiosis is required only with an online non-druid in the same group", function()
    start()
    local entry = buffEntry("DRUID")
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0, "Unknown solo city player")
    units.party1, alice.class = alice, "DRUID"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        assert(ARC:ScanSelfBuffs("party1", entry).missing[1] == "Symbiosis")
        entry.buffs.auras[110309] = true
        assert(#ARC:ScanSelfBuffs("party1", entry).missing == 0)
        entry.buffs.auras[110309] = nil
        units.player.class = "DRUID"
        assert(#ARC:ScanSelfBuffs("party1", entry).missing == 0)
        units.player.class, units.player.online = nil, false
        assert(#ARC:ScanSelfBuffs("party1", entry).missing == 0)
        units.player.online = true
    end)
    units.party1, alice.class = nil, nil
end)

test("talent and weapon reports are sender-bound, bounded and backwards compatible", function()
    start(); units.party1, alice.class = alice, "SHAMAN"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.5.0^ForgedName-Realm^262^500^100^100^R1^101111^01")
        local entry = assert(ARC.roster["Alice-Realm"])
        assert(not ARC.roster["ForgedName-Realm"] and entry.talents.code == "101111" and entry.weaponBuffs == "01")
        assert(#entry.talents.missing == 1 and entry.weaponBuffAt == now)
        ARC.Internal.HandleCommMessage("Bob-Realm", "1.5.0^Alice-Realm^262^500^100^100^R1^000000^00")
        assert(entry.talents.code == "101111", "Non-member reports ignored")
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.5.0^Alice-Realm^262^500^100^100^R1^broken^999")
        assert(not entry.weaponBuffs and entry.talents.code == "101111")
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.4.0^Alice-Realm^262^500^100^100")
        assert(entry.ilvl == 500 and not entry.weaponBuffs)
        local time = entry.lastComm
        ARC.Internal.HandleCommMessage("Alice-Realm", string.rep("x", 256))
        assert(entry.lastComm == time)
    end)
    units.party1, alice.class = nil, nil
end)

test("closed ARC deduplicates reports while preserving throttle and heartbeat", function()
    menuStart(); ARC:Hide()
    local messages = {}
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 1 end,
        SendAddonMessage = function(prefix, message, channel)
            assert(prefix == "ARC1" and channel == "PARTY" and #message <= 255)
            messages[#messages + 1] = message
        end }, function()
        ARC.selfDirty, ARC.lastSelfBroadcast, ARC.lastSelfBroadcastAttempt, ARC.lastSelfPayload = false, now, now, nil
        now = now + 15
        ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
        assert(#messages == 1 and messages[1]:find("^R1^111111^xx", 1, true))
        ARC.selfDirty = true
        ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
        assert(#messages == 1 and ARC.selfDirty)
        now = now + 2
        ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
        assert(#messages == 1 and not ARC.selfDirty, "Identical event reports must be suppressed")
        now = now + 13
        ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
        assert(#messages == 2 and messages[1] == messages[2] and not ARC:IsVisible())
    end)
end)

test("outgoing reports reject oversize data and survive server API errors", function()
    menuStart(); ARC:Hide()
    local calls, fail = 0, false
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 1 end,
        SendAddonMessage = function()
            calls = calls + 1
            if fail then error("private-server channel failure") end
        end }, function()
        ARC.lastSelfPayload, ARC.lastSelfBroadcast, ARC.lastSelfBroadcastAttempt = nil, now - 20, now - 20
        local originalName = units.player.name
        units.player.name = string.rep("X", 260)
        assert(ARC:BroadcastSelf(true) == false and calls == 0)
        units.player.name = originalName

        fail, ARC.selfDirty = true, true
        now = now + ARC.BROADCAST_MIN_GAP
        assert(pcall(function() ARC:BroadcastSelf(false) end) and calls == 1 and ARC.selfDirty)
        fail = false
        now = now + ARC.BROADCAST_MIN_GAP
        assert(ARC:BroadcastSelf(false) and calls == 2 and not ARC.selfDirty)
    end)
end)

test("raid setup starts unconfigured, persists choices and never changes game settings", function()
    start()
    ARC_DB.raidSetup = { enabled = true, difficulty = 0, loot = "any" }
    withGlobals({ IsInRaid = function() return true end,
        GetInstanceInfo = function() return "City", "none", 0 end,
        GetRaidDifficultyID = function() return 3 end, GetLootMethod = function() return "group" end }, function()
        local text, tone = ARC:GetRaidSetupStatus()
        assert(tone == "warn" and text:find("NOT CONFIGURED", 1, true))
        ARC_DB.raidSetup.difficulty = 3
        text, tone = ARC:GetRaidSetupStatus()
        assert(tone == "good" and text:find("selected checks only", 1, true))
        ARC_DB.raidSetup.difficulty, ARC_DB.raidSetup.loot = 0, "group"
        text, tone = ARC:GetRaidSetupStatus()
        assert(tone == "good" and text:find("selected checks only", 1, true))
    end)
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.raidSetup.loot == "group")
    ARC_DB.raidSetup = { enabled = true, difficulty = 999, loot = "invalid" }
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.raidSetup.difficulty == 0 and ARC_DB.raidSetup.loot == "any")
end)

test("raid mismatch checks mode/size and loot, not invited player count", function()
    start(); ARC_DB.raidSetup = { enabled = true, difficulty = 5, loot = "master" }
    withGlobals({ IsInRaid = function() return true end, GetNumGroupMembers = function() return 12 end,
        GetInstanceInfo = function() return "City", "none", 0 end,
        GetRaidDifficultyID = function() return 4 end, GetLootMethod = function() return "group" end }, function()
        local text, tone = ARC:GetRaidSetupStatus()
        assert(tone == "bad" and text:find("25 Normal -> expected 10 Heroic", 1, true))
        assert(text:find("Group Loot -> expected Master Loot", 1, true))
        ARC_DB.raidSetup.difficulty, ARC_DB.raidSetup.loot = 4, "group"
        assert(select(2, ARC:GetRaidSetupStatus()) == "good")
    end)
end)

test("inside raids the instance difficulty overrides selected mode; missing data is unknown", function()
    start(); ARC_DB.raidSetup = { enabled = true, difficulty = 5, loot = "master" }
    local actual = 3
    withGlobals({ IsInRaid = function() return true end,
        GetInstanceInfo = function() return "Raid", "raid", actual end,
        GetRaidDifficultyID = function() return 5 end, GetLootMethod = function() return "master" end }, function()
        assert(select(2, ARC:GetRaidSetupStatus()) == "bad")
        actual = nil
        assert(select(2, ARC:GetRaidSetupStatus()) == "warn", "Do not fall back to selected difficulty in an unloaded instance")
        actual = 5
        assert(select(2, ARC:GetRaidSetupStatus()) == "good")
    end)
end)

test("unavailable or unknown loot is unverified, not a false match or mismatch", function()
    start(); ARC_DB.raidSetup = { enabled = true, difficulty = 5, loot = "master" }
    local loot
    withGlobals({ IsInRaid = function() return true end,
        GetInstanceInfo = function() return "Raid", "raid", 5 end,
        GetLootMethod = function() return loot end }, function()
        assert(select(2, ARC:GetRaidSetupStatus()) == "warn")
        loot = "unsupported"
        assert(select(2, ARC:GetRaidSetupStatus()) == "warn")
        ARC_DB.raidSetup.difficulty = 6
        local text, tone = ARC:GetRaidSetupStatus()
        assert(tone == "bad" and text:find("loot mode unavailable", 1, true))
    end)
end)

test("raid setup is neutral when disabled, solo or in a PvP instance", function()
    start(); ARC_DB.raidSetup = { enabled = true, difficulty = 5, loot = "master" }
    assert(select(2, ARC:GetRaidSetupStatus()) == "neutral")
    withGlobals({ IsInRaid = function() return true end, GetInstanceInfo = function() return "BG", "pvp", 0 end }, function()
        assert(select(2, ARC:GetRaidSetupStatus()) == "neutral")
        ARC_DB.raidSetup.enabled = false
        assert(ARC:GetRaidSetupStatus():find("OFF", 1, true))
    end)
end)

test("raid options and slash command update saved expectations and labels", function()
    start(); ARC_DB.raidSetup = { enabled = true, difficulty = 0, loot = "any" }
    SlashCmdList.ARC("raid")
    local panel = assert(ARC.raidOptionsPanel)
    assert(panel.parent == "ARC")
    panel.mode.scripts.OnClick(panel.mode)
    for _, item in ipairs(rowMenu) do if item.text == "25 Heroic" then item.func() end end
    assert(ARC_DB.raidSetup.difficulty == 6 and panel.mode:GetText():find("25 Heroic", 1, true))
    panel.loot.scripts.OnClick(panel.loot)
    for _, item in ipairs(rowMenu) do if item.text == "Master Loot" then item.func() end end
    assert(ARC_DB.raidSetup.loot == "master")
    ARCRaidSetupEnabled:SetChecked(false)
    ARCRaidSetupEnabled.scripts.OnClick(ARCRaidSetupEnabled)
    assert(not ARC_DB.raidSetup.enabled)
    assert(panel.setupStatus:GetText()==ARC:Text("Setup checks disabled"))
    assert(ARC:CreateRaidOptions() == panel)
end)

test("raid setup feedback follows the current difficulty and loot while options are visible",function()
    start()
    ARC_DB.raidSetup={enabled=true,difficulty=5,loot="master"}
    local panel=ARC.raidOptionsPanel
    local loot="group"
    withGlobals({IsInRaid=function() return true end,GetLootMethod=function() return loot end,
        GetInstanceInfo=function() return "Raid","raid",5 end},function()
        panel:Show()
        panel.refresh()
        assert(panel.setupStatus:GetText():find("RAID SETUP MISMATCH",1,true))
        loot="master"
        panel.scripts.OnEvent(panel,"PARTY_LOOT_METHOD_CHANGED")
        local text=panel.setupStatus:GetText()
        assert(text:find("Raid setup OK",1,true) and not text:find("Click to configure",1,true))
        loot=nil
        panel.scripts.OnEvent(panel,"GROUP_ROSTER_UPDATE")
        assert(panel.setupStatus:GetText():find("RAID SETUP UNVERIFIED",1,true))
        panel:Hide()
    end)
end)

test("raid setup banner is red on mismatch, updates on events and opens options", function()
    start(); ARC:Show()
    ARC_DB.raidSetup = { enabled = true, difficulty = 5, loot = "master" }
    local loot = "group"
    withGlobals({ IsInRaid = function() return true end, GetInstanceInfo = function() return "Raid", "raid", 5 end,
        GetLootMethod = function() return loot end }, function()
        ARC:Render()
        local banner = ARC.frame.raidBanner
        assert(banner.bg.vertexColor[1] == 0.8 and banner.setup:GetText():find("MISMATCH", 1, true))
        assert(banner.points[1][3] == -44 and banner.height >= 42 and ARC.frame.width == 872)
        loot = "master"
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PARTY_LOOT_METHOD_CHANGED")
        assert(banner.setup:GetText():find("Raid setup OK", 1, true), "Setup stays visible next to readiness")
        local opened = false
        withGlobals({ InterfaceOptionsFrame_OpenToCategory = function(panel) opened = panel == ARC.raidOptionsPanel end }, function()
            banner.scripts.OnClick(banner)
            assert(opened)
        end)
    end)
    ARC:Hide()
end)

test("self-buff findings render directly in the standalone report and raid summary", function()
    local f = start(); alice.class = "PRIEST"
    ARC.roster["Alice-Realm"] = { unit="target", lastComm=now, arcVersion=ARC.VERSION }
    ARC:ShowPlayerCheck("target", "A")
    step(); ARC.OnInspectReady("A")
    assert(contents(f):find("Missing self buff: Inner Fire / Inner Will", 1, true))
    units.player.class = "PRIEST"
    ARC:Show()
    assert(ARC.frame.rows[1].selfBuff:GetText() == "!1")
    assert(ARC.frame.signals.selfBuff:IsShown() and ARC.frame.signals.selfBuff.label:GetText()=="Self: 1")
    units.player.class, alice.class = nil, nil
    ARC:Hide()
end)
test("Protection paladins require RF and non-Protection paladins must remove it", function()
    start()
    local entry = buffEntry("PALADIN", {20165}, 66)
    assert(ARC:ScanSelfBuffs("target", entry).missing[1] == "Righteous Fury")
    entry.buffs.auras[25780] = true
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "OK")
    for _, spec in ipairs({65,70}) do
        entry.specID, entry.role = spec, "TANK" -- actual spec, not a manually assigned role
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.problems == 1 and select(2, ARC:GetSelfBuffStatus(entry)) == "bad")
    end
    entry.specID = nil
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(#entry.selfBuffs.problems == 0 and #entry.selfBuffs.unknown > 0)
end)

test("all tank form profiles accept visible positives and owner-confirmed negatives", function()
    start()
    for _, profile in ipairs({ {"DEATHKNIGHT",250,48263}, {"WARRIOR",73,71}, {"DRUID",104,5487}, {"MONK",268,115069} }) do
        local entry = buffEntry(profile[1], {}, profile[2])
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 0 and #entry.selfBuffs.unknown > 0, "Hidden form aura is not negative proof")
        entry.preparation = { form = "0", specID = profile[2], checkedAt = now }
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(#entry.selfBuffs.missing == 1 and select(2, ARC:GetSelfBuffStatus(entry)) == "bad")
        entry.preparation.form = "1"
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(ARC:GetSelfBuffStatus(entry) == "OK")
        entry.preparation = nil; entry.buffs.auras[profile[3]] = true
        entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
        assert(ARC:GetSelfBuffStatus(entry) == "OK", "Visible correct aura also works without ARC")
    end
end)

test("native MoP stance API, expiry and changed-spec form reports remain safe", function()
    start()
    local entry = buffEntry("WARRIOR", {}, 73)
    local active = false
    withGlobals({ GetNumShapeshiftForms = function() return 2 end,
        GetShapeshiftFormInfo = function(index) return "icon", index == 1 and "Battle Stance" or "Defensive Stance", active, true end }, function()
        assert(ARC:ReadTankForm(entry) == "0")
        active = true; assert(ARC:ReadTankForm(entry) == "1")
    end)
    assert(ARC:ReadTankForm(entry) == "?")
    entry.preparation = { checkedAt = now - 31, form = "0", specID = 73 }
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
    entry.preparation.checkedAt, entry.preparation.specID = now, 250
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
    entry.preparation.specID, entry.dead = 73, true
    assert(#ARC:ScanSelfBuffs("target", entry).missing == 0)
end)

test("remote missing pets stay unknown without owner reports; visible dead pets fail", function()
    start()
    local entry = buffEntry("HUNTER", {}, 253)
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(#entry.selfBuffs.problems == 0 and #entry.selfBuffs.unknown > 0)
    entry.preparation = { pet="0", checkedAt=now }
    assert(ARC:ScanSelfBuffs("target", entry).problems[1]:find("missing", 1, true))
    units.targetpet = { guid="PET-A", visible=true, dead=true }
    assert(ARC:ScanSelfBuffs("target", entry).problems[1]:find("dead", 1, true))
    units.targetpet.dead = false
    assert(#ARC:ScanSelfBuffs("target", entry).problems == 0, "Live pet overrides old absence report")
    units.targetpet = nil
    entry.preparation.checkedAt = now - 31
    assert(#ARC:ScanSelfBuffs("target", entry).problems == 0)
end)

test("own pets and party/raid tokens are resolved without confusing owner or vehicle", function()
    start()
    local entry = buffEntry("HUNTER", {}, 253)
    assert(ARC:GetPetState("player", entry) == "0")
    withGlobals({ IsMounted = function() return true end }, function()
        assert(ARC:GetPetState("player", entry) == "?")
    end)
    units.party1, units.raid1 = alice, alice
    units.partypet1 = { guid="PARTY-PET", visible=true }
    units.raidpet1 = { guid="RAID-PET", visible=true }
    assert(select(2, ARC:GetPetState("party1", entry)) == "PARTY-PET")
    assert(select(2, ARC:GetPetState("raid1", entry)) == "RAID-PET")
    withGlobals({ UnitHasVehicleUI = function() return true end }, function()
        assert(ARC:GetPetState("raid1", entry) == "?")
    end)
    units.party1, units.raid1, units.partypet1, units.raidpet1 = nil, nil, nil, nil
end)

test("Frost mage and Unholy DK need permanent pets, other specs do not", function()
    start()
    for _, data in ipairs({ {"MAGE",64,63,{6117}}, {"DEATHKNIGHT",252,251,{}} }) do
        local entry = buffEntry(data[1], data[4], data[2])
        entry.preparation = { pet="0", checkedAt=now }
        assert(#ARC:ScanSelfBuffs("target", entry).problems == 1)
        entry.specID = data[3]
        assert(#ARC:ScanSelfBuffs("target", entry).problems == 0)
    end
end)

test("Growl autocast is found in the pet spellbook even off the action bar", function()
    start(); units.pet = { guid="PET-A", visible=true }
    local enabled = true
    withGlobals({ HasPetSpells = function() return 3 end,
        GetSpellBookItemInfo = function(index, book) assert(book == "pet"); return "SPELL", index == 2 and 2649 or 100 end,
        GetSpellAutocast = function(index, book) assert(index == 2 and book == "pet"); return true, enabled end }, function()
        assert(ARC:ReadHunterGrowl() == "1")
        enabled = nil; assert(ARC:ReadHunterGrowl() == "0")
        enabled = false; assert(ARC:ReadHunterGrowl() == "0")
        enabled = 0; assert(ARC:ReadHunterGrowl() == "0")
    end)
    units.pet = nil
end)

test("Growl action-bar fallback is conservative for missing or broken APIs", function()
    start(); units.pet = { guid="PET-A", visible=true }
    withGlobals({ GetPetActionInfo = function(index)
        if index == 7 then return "Growl", nil, "icon", false, false, true, true end
    end }, function() assert(ARC:ReadHunterGrowl() == "1") end)
    withGlobals({ GetPetActionInfo = function() return "Attack", nil, "icon", true, true, nil, nil end }, function()
        assert(ARC:ReadHunterGrowl() == "?", "No Growl on bar is not autocast OFF")
    end)
    withGlobals({ HasPetSpells = function() error("API unavailable") end }, function()
        assert(ARC:ReadHunterGrowl() == "?")
    end)
    units.pet = nil
end)

test("hunter warnings require fresh Growl state for the same pet GUID", function()
    start()
    local entry = buffEntry("HUNTER", {}, 253)
    units.targetpet = { guid="PET-NEW", visible=true }
    entry.preparation = { pet="1", petGUID="PET-OLD", growl="1", checkedAt=now }
    local result = ARC:ScanSelfBuffs("target", entry)
    assert(#result.problems == 0 and #result.unknown == 1)
    entry.preparation.petGUID = "PET-NEW"
    result = ARC:ScanSelfBuffs("target", entry)
    assert(result.problems[1]:find("Growl autocast is ON", 1, true))
    entry.preparation.growl = "0"
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "OK")
    units.targetpet = nil
end)

test("warlock Sacrifice needs the selected talent AND active buff; other builds need pets", function()
    start()
    local entry = buffEntry("WARLOCK", {}, 267)
    entry.sacrifice = { state="1", checkedAt=now, specID=267 }
    entry.preparation = { pet="0", checkedAt=now }
    local result = ARC:ScanSelfBuffs("target", entry)
    assert(result.missing[1] == "Grimoire of Sacrifice buff" and #result.problems == 0)
    entry.buffs.auras[108503] = true
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "OK")
    entry.sacrifice.state = "0"
    result = ARC:ScanSelfBuffs("target", entry)
    assert(#result.problems == 1, "A leftover buff cannot exempt a non-Sacrifice build")
    entry.preparation.pet = "1"
    entry.selfBuffs = ARC:ScanSelfBuffs("target", entry)
    assert(ARC:GetSelfBuffStatus(entry) == "OK")
    entry.sacrifice.checkedAt = now - 66
    result = ARC:ScanSelfBuffs("target", entry)
    assert(#result.unknown == 1 and #result.problems == 0)
    entry.sacrifice.checkedAt, entry.sacrifice.specID = now, 265
    assert(#ARC:ScanSelfBuffs("target", entry).unknown == 1)
end)

test("legacy warlock talent index 15 is captured only from complete tier-five data", function()
    start(); alice.class = "WARLOCK"
    local entry = buffEntry("WARLOCK", {}, 267)
    withGlobals({ GetTalentInfo = function(index)
        local tier, column = math.floor((index-1)/3)+1, (index-1)%3+1
        return "Talent", "icon", tier, column, (tier == 5 and column == 3) or (tier ~= 5 and column == 1), true
    end }, function()
        ARC:ScanTalents("target", entry, true)
        assert(entry.sacrifice.state == "1" and ARC:GetSacrificeState(entry) == "1")
    end)
    ARC:ScanTalents("target", entry, true)
    assert(entry.sacrifice.state == "0")
    talentCold = true; ARC:ScanTalents("target", entry, true)
    assert(entry.sacrifice.state == "?")
    alice.class = nil
end)

test("Healthstone count excludes bank and uses charges instead of item count", function()
    start()
    local count, charges = 1, 3
    withGlobals({ GetItemCount = function(id, bank, useCharges)
        assert(id == 5512 and bank == false)
        if useCharges then return charges end
        return count
    end }, function()
        assert(ARC:ReadHealthstone() == "3")
        charges = 1; assert(ARC:ReadHealthstone() == "1")
        charges = 0; assert(ARC:ReadHealthstone() == "0")
        charges = nil; assert(ARC:ReadHealthstone() == "p")
        count = 0; assert(ARC:ReadHealthstone() == "0")
    end)
    assert(ARC:ReadHealthstone() == "?")
end)

test("Healthstones require a group supplier; unavailable ARC data passes", function()
    start()
    local entry = { unit="target", guid="A", online=true, hasARC=true, preparation={ healthstone="0", checkedAt=now } }
    assert(ARC:GetHealthstoneStatus(entry) == "-")
    units.party1, units.player.class = alice, "WARLOCK"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        assert(ARC:GetHealthstoneStatus(entry) == "!0")
        entry.preparation.healthstone = "3"
        assert(ARC:GetHealthstoneStatus(entry) == "3")
        entry.preparation.healthstone = "p"
        assert(ARC:GetHealthstoneStatus(entry) == "OK")
        entry.preparation.checkedAt = now - 31
        assert(ARC:GetHealthstoneStatus(entry) == "OK")
        entry.preparation = nil
        assert(ARC:GetHealthstoneStatus(entry) == "OK")
        entry.hasARC = nil
        assert(ARC:GetHealthstoneStatus(entry) == "OK")
        units.player.class = nil
        assert(ARC:GetHealthstoneStatus(entry) == "-")
    end)
    units.party1, units.player.class = nil, nil
end)

test("P1 preparation extension is validated and older R1 peers retain compatibility", function()
    start(); units.party1, alice.class = alice, "WARLOCK"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        local message = "1.5.0^Alice-Realm^267^500^100^100^R1^111111^xx^P1^0^?^1^3^-^?"
        ARC.Internal.HandleCommMessage("Alice-Realm", message)
        local entry = ARC.roster["Alice-Realm"]
        assert(entry.preparation.healthstone == "3" and ARC:GetSacrificeState(entry) == "1")
        assert(entry.talents.code == "111111")
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.5.0^Alice-Realm^267^500^100^100^R1^111111^xx")
        assert(not entry.preparation and entry.talents.complete and entry.weaponBuffs == "xx")
        assert(not ARC:DecodePreparation("1", "0", "3", "-", "?", 253), "Present pets need a GUID")
        assert(not ARC:DecodePreparation("0", "0", "9", "-", "?", 253))
        assert(not ARC:DecodePreparation("1", "0", "3", "|Hbad", "?", 253))
        assert(not ARC:DecodePreparation("1", "0", "3", "PET", "invalid", 253))
        local prep = ARC:DecodePreparation("1", "0", "3", "PET", "0", 73)
        assert(prep.petGUID == "PET" and prep.form == "0" and prep.specID == 73)
    end)
    units.party1, alice.class = nil, nil
end)

test("profession reports are compact, sender-bound and backwards compatible", function()
    withGlobals({ GetProfessions = function() return 10, 20 end,
        GetProfessionInfo = function(index)
            return index == 10 and "Enchanting" or "Blacksmithing", "icon", 600, 600, 0, 0,
                index == 10 and 333 or 164
        end }, function()
        local own, ownKnown, code = ARC:ReadSelfProfessions()
        assert(ownKnown and own[164] and own[333] and code == "164,333")
    end)
    withGlobals({ GetProfessions = function() error("broken profession API") end,
        GetProfessionInfo = function() end }, function()
        local _, ownKnown, code = ARC:ReadSelfProfessions()
        assert(not ownKnown and code == "?")
    end)
    local decoded, known = ARC:DecodeProfessions("164,333")
    assert(known and decoded[164] and decoded[333])
    assert(select(2, ARC:DecodeProfessions("-")))
    for _, bad in ipairs({ "?", "164,164", "164,999", "164,333,755", "164;333" }) do
        assert(not select(2, ARC:DecodeProfessions(bad)), bad)
    end

    units.party1 = alice
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        ARC.Internal.HandleCommMessage("Alice-Realm",
            "1.8.0^Forged-Realm^62^500^100^100^R1^111111^??^P1^?^?^?^?^-^?^F1^164,333")
        local entry = assert(ARC.roster["Alice-Realm"])
        assert(entry.professionsKnown and entry.professions[164] and entry.professions[333])
        assert(entry.professionSource == "comm" and entry.professionAt == now)
        ARC.Internal.HandleCommMessage("Alice-Realm",
            "1.7.0^Alice-Realm^62^500^100^100^R1^111111^??")
        assert(not entry.professionsKnown and entry.professions == nil)
    end)
    units.party1 = nil
end)

test("pet, bag and stance events mark self reports dirty without automatic game actions", function()
    menuStart(); ARC:Hide()
    for _, event in ipairs({ "PET_BAR_UPDATE", "BAG_UPDATE", "UPDATE_SHAPESHIFT_FORM", "UNIT_PET", "SKILL_LINES_CHANGED" }) do
        ARC.selfDirty = false
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, event, "player")
        assert(ARC.selfDirty and not ARC:IsVisible())
    end
end)

test("Healthstone stays in the raid column but not standalone gear check", function()
    start(); ARC:Show()
    units.party1, units.player.class = alice, "WARLOCK"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end,
        GetItemCount = function() return 0 end }, function()
        ARC:RefreshRoster()
        local entry = ARC.roster["Alice-Realm"]
        entry.hasARC = true
        entry.preparation = { pet="0", healthstone="0", checkedAt=now }
        entry.lastComm = now
        ARC:Render()
        assert(ARC.frame.signals.hs:IsShown() and ARC.frame.signals.hs.label:GetText()=="HS: 2")
        local row
        for _, candidate in ipairs(ARC.frame.rows) do if candidate.fullName == "Alice-Realm" then row = candidate end end
        assert(row.hs:GetText() == "!0" and row.hs.textColor[2] == 0.25)
        ARC:ShowPlayerCheck("target", "A")
        assert(not contents(ARC.playerCheckFrame):find("Healthstone missing", 1, true))
    end)
    units.party1, units.player.class = nil, nil
    ARC:Hide()
end)
test("outgoing P1 reports round-trip real pet, Sacrifice, charge and form fields", function()
    menuStart(); ARC:Hide()
    for _, profile in ipairs({ {"HUNTER",253}, {"WARLOCK",267}, {"WARRIOR",73} }) do
        units.player.class = profile[1]
        units.pet = profile[1] == "HUNTER" and { guid="PET-SELF", visible=true } or nil
        local message
        withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 1 end,
            GetSpecializationInfo = function() return profile[2], "Spec", nil, "icon", nil, "DAMAGER" end,
            GetItemCount = function(_, bank, charges) assert(bank == false); return charges and 3 or 1 end,
            GetTalentInfo = function(index)
                local tier, column = math.floor((index-1)/3)+1, (index-1)%3+1
                return "Talent", "icon", tier, column, column == (tier == 5 and 3 or 1), true
            end,
            HasPetSpells = function() return 1 end,
            GetSpellBookItemInfo = function() return "SPELL", 2649 end,
            GetSpellAutocast = function() return true, true end,
            GetNumShapeshiftForms = function() return 1 end,
            GetShapeshiftFormInfo = function() return "icon", "Defensive Stance", false, true end,
            SendAddonMessage = function(_, payload) message = payload end }, function()
            ARC.selfDirty, ARC.lastSelfBroadcast, ARC.lastSelfBroadcastAttempt, ARC.lastSelfPayload =
                true, now - 3, now - 3, nil
            ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1)
            assert(message and #message <= 255)
            local fields = { strsplit("^", message) }
            assert(#fields == 22 and fields[19] == "H1" and fields[7] == "R1" and fields[10] == "P1" and fields[14] == "3")
            assert(fields[17] == "F1" and fields[18] == "?")
            local entry = assert(ARC.roster["Me-Realm"])
            entry.preparation, entry.sacrifice = nil, nil
            ARC.Internal.HandleCommMessage("Me-Realm", message)
            local prep = assert(entry.preparation)
            assert(prep.healthstone == "3" and prep.specID == profile[2])
            if profile[1] == "HUNTER" then
                assert(prep.pet == "1" and prep.petGUID == "PET-SELF" and prep.growl == "1")
            elseif profile[1] == "WARLOCK" then
                assert(prep.pet == "0" and ARC:GetSacrificeState(entry) == "1")
            else assert(prep.form == "0") end
        end)
    end
    units.pet, units.player.class = nil, nil
end)

test("malformed P1 cannot install Sacrifice evidence and Healthstone snapshots stay GUID-bound", function()
    start(); units.party1, alice.class = alice, "WARLOCK"
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.5.0^Alice-Realm^267^500^100^100^R1^111111^xx^P1^0^?^1^9^-^?")
        local entry = ARC.roster["Alice-Realm"]
        assert(not entry.preparation and not entry.sacrifice)
        local snapshot = { unit="target", guid="A", online=true, hasARC=true, preparation={ healthstone="0", checkedAt=now } }
        assert(ARC:GetHealthstoneStatus(snapshot) == "!0")
        units.target = bob
        assert(ARC:GetHealthstoneStatus(snapshot) == "-", "Changed target cannot reuse a group member's bags")
        units.target = alice
        snapshot.preparation.healthstone = nil
        assert(ARC:GetHealthstoneStatus(snapshot) == "OK")
    end)
    units.party1, alice.class = nil, nil
end)
local function firstItemRow(frame)
    for index = 1, frame.lineCount do
        local row = frame.lines[index]
        if row.itemIcon and row.itemIcon:IsShown() and row.itemIcon.itemLink then return row end
    end
    error("Expected an item icon in the problem report")
end

test("problem item icons use captured textures and full links, never the current target", function()
    local frame = start(); step(); ARC.OnInspectReady("A")
    local row = firstItemRow(frame)
    local icon, link = row.itemIcon, row.itemIcon.itemLink
    assert(icon.texture.texture[1] == "item-icon")
    assert(row.value.points[1][2] == 168 and row.value.width == 414 and row.height >= 40)
    assert(icon.points[1][2] == 132 and icon.width == 28 and icon.height == 28)
    local requests = notifyCount
    units.target = bob
    icon.scripts.OnEnter(icon)
    assert(GameTooltip:IsShown() and GameTooltip:IsOwned(icon) and GameTooltip.hyperlink == link)
    assert(notifyCount == requests, "Hover must not send inspect requests")
    ARC:UpdatePlayerCheck()
    assert(GameTooltip:IsShown(), "Unchanged snapshot refresh should not flicker the tooltip")
    icon.scripts.OnLeave(icon)
    assert(not GameTooltip:IsShown())
    units.target = alice
    -- Preserve all item-instance fields, not only the base item ID.
    for _, item in ipairs(frame.entry.gear.slots) do
        if item.link == link then item.link = link .. ":4"; item.icon = "captured-instance-icon"; break end
    end
    ARC:UpdatePlayerCheck()
    icon.scripts.OnEnter(icon)
    assert(GameTooltip.hyperlink == link .. ":4" and icon.texture.texture[1] == "captured-instance-icon")
    frame:Hide()
    assert(not GameTooltip:IsShown(), "Closing the report must dismiss its tooltip")
end)

test("reused, empty and hidden report rows remove stale item icons and tooltip ownership", function()
    local frame = start(); step(); ARC.OnInspectReady("A")
    local row = firstItemRow(frame)
    local icon = row.itemIcon
    icon.scripts.OnEnter(icon)
    for _, item in ipairs(frame.entry.gear.slots) do
        if item.link == icon.itemLink then item.empty = true; item.issues = { "Empty required slot" }; break end
    end
    ARC:UpdatePlayerCheck()
    assert(not icon:IsShown() and not icon.itemLink and not GameTooltip:IsShown())
    assert(row.value.points[1][2] == 132 and row.value.width == 450)
    for _, item in ipairs(frame.entry.gear.slots) do item.issues = {} end
    frame.entry.gear.issueCount = 0
    ARC:UpdatePlayerCheck()
    for _, old in ipairs(frame.lines) do
        assert(not old.itemIcon or (not old.itemIcon:IsShown() and not old.itemIcon.itemLink))
    end
    -- An unrelated tooltip must not be hidden when the report closes.
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT"); GameTooltip:Show()
    frame:Hide()
    assert(GameTooltip:IsShown())
    GameTooltip:Hide()
end)

test("item tooltip failures and missing icons degrade safely", function()
    local frame = start(); step(); ARC.OnInspectReady("A")
    local row = firstItemRow(frame)
    for _, item in ipairs(frame.entry.gear.slots) do if item.link == row.itemIcon.itemLink then item.icon = nil end end
    ARC:UpdatePlayerCheck()
    assert(row.itemIcon.texture.texture[1] == "Interface\\Icons\\INV_Misc_QuestionMark")
    local old = GameTooltip.SetHyperlink
    GameTooltip.SetHyperlink = function() error("Item data not available") end
    row.itemIcon.scripts.OnEnter(row.itemIcon)
    GameTooltip.SetHyperlink = old
    assert(GameTooltip:IsShown() and GameTooltip.tooltipLines[1]:find("unavailable", 1, true))
    row.itemIcon.scripts.OnLeave(row.itemIcon)
    assert(not GameTooltip:IsShown())
end)

test("Talents label and row tooltip omit the old glyph parenthesis", function()
    start(); ARC:Show()
    local row = ARC.frame.rows[1]
    GameTooltip:ClearLines()
    row.scripts.OnEnter(row)
    local text = table.concat(GameTooltip.tooltipLines, "\n")
    assert(text:find("Talents:", 1, true) and not text:find("available tiers only", 1, true) and not text:find("no glyph check", 1, true))
    assert(not ARC.frame.signals.tal:IsShown(), "A zero count should not appear as a problem")
    assert(row.tal.width == 60 and row.selfBuff.points[1][2] == 686)
    local foundHeader = false
    for _, label in ipairs(ARC.frame.header.labels) do
        assert(label:GetText() ~= "Tal")
        if label:GetText() == "Talents" then foundHeader = true; assert(label.width == 60) end
    end
    assert(foundHeader)
    ARC:Hide(); GameTooltip:Hide()
end)
test("raid branding preserves slash commands, minimap actions, settings and countdown", function()
    start()
    local db = ARC_DB
    ARC.readyCheckActive, ARC.readyCheckFinished = false, false
    ARC:Show()
    assert(ARC.frame.title:GetText() == "ARC - Advanced Raid Check")
    assert(SLASH_ARC1 == "/arc" and ARC_DB == db)
    GameTooltip:ClearLines()
    ARC.minimapButton.scripts.OnEnter(ARC.minimapButton)
    assert(GameTooltip.tooltipLines[1] == "ARC - Advanced Raid Check")
    ARC.readyCheckActive, ARC.readyCheckExpiresAt, readyTimeLeft = true, now + 13, 13
    ARC:Render()
    assert(ARC.frame.title:GetText() == "ARC - Advanced Raid Check" and ARC.frame.response:GetText():find("13s",1,true))
    ARC.readyCheckActive, ARC.readyCheckFinished = false, true
    ARC:Render()
    assert(ARC.frame.response:GetText():find("(Finished)",1,true))
    ARC.readyCheckFinished, readyTimeLeft = false, 30
    ARC:Hide(); GameTooltip:Hide()
end)

test("25-player roster is scrollable and capped to the screen height", function()
    local saved = {}
    for i = 1, 25 do
        local key = "raid" .. i
        saved[key] = units[key]
        units[key] = { guid = "R" .. i, name = "Raider" .. i, online = true, visible = true }
    end
    ARC:Hide(); wipe(ARC.roster)
    withGlobals({ IsInRaid = function() return true end, IsInGroup = function() return true end,
        GetNumGroupMembers = function() return 25 end, GetScreenHeight = function() return 768 end }, function()
        ARC:Show()
        assert(ARC.frame.rosterScroll.scrollChild == ARC.frame.rowsContainer)
        assert(ARC.frame.rowsContainer.height == 25 * 26)
        assert(ARC.frame.height <= 728 and ARC.frame.height < 162 + 34 + 25 * 26)
        assert(ARC.frame.hint:GetText():find("Inspect:", 1, true))
    end)
    ARC:Hide(); wipe(ARC.roster)
    for i = 1, 25 do units["raid" .. i] = saved["raid" .. i] end
end)

test("unknown roster icons remain visible with the ElvUI skin", function()
    menuStart(); ARC:Show()
    local entry = ARC.roster["Me-Realm"]
    entry.auraDataAvailable = false
    ARC:Render()
    local row
    for _, candidate in ipairs(ARC.frame.rows) do if candidate.fullName == "Me-Realm" then row = candidate end end
    assert(row)
    assert(row.flask.texture[1] == "Interface\\RaidFrame\\ReadyCheck-Waiting")
    assert(row.flask.alpha == 0.9 and row.flask.drawLayer == "OVERLAY")
    ARC:Hide()
end)

test("mage brilliance and hunter pet howl variants count as crit buffs", function()
    for _, aura in ipairs({
        { "Arcane Brilliance", 1459 },
        { "Dalaran Brilliance", 61316 },
        { "Furious Howl", 24604 },
        { "Furious Growl", 0 },
    }) do
        withGlobals({ UnitBuff = function(_, index)
            if index == 1 then return aura[1], nil, "crit", 0, nil, 0, 0, "player", nil, nil, aura[2] end
        end }, function()
            local buffs = ARC.Internal.ScanUnitBuffs("player")
            assert(buffs.crit and buffs.critName == aura[1] and buffs.critIcon == "crit")
        end)
    end
end)

test("Dark Intent covers Stamina through spell ID or server name fallback", function()
    for _, aura in ipairs({ { "Dunkle Absichten", 109773 }, { "Dark Intent", 0 } }) do
        withGlobals({ UnitBuff = function(_, index)
            if index == 1 then return aura[1], nil, "dark-intent", 0, nil, 0, 0, "player", nil, nil, aura[2] end
        end }, function()
            local buffs = ARC.Internal.ScanUnitBuffs("player")
            assert(buffs.sta and buffs.staName == aura[1] and buffs.staIcon == "dark-intent")
            assert(buffs.staSource == "Me-Realm" and not buffs.crit)
        end)
    end
    withGlobals({ UnitBuff = function(_, index)
        if index == 1 then return "Dark Intent", nil, "dark-intent", 0, nil, 0, 0, "unavailable-caster", nil, nil, 109773 end
    end, UnitFullName = function() error("caster identity unavailable") end }, function()
        local buffs = ARC.Internal.ScanUnitBuffs("player")
        assert(buffs.sta and not buffs.staSource)
    end)
end)

test("returning into range requires a fresh aura scan", function()
    menuStart(); units.party1 = alice
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        ARC:RefreshRoster()
        local entry = assert(ARC.roster["Alice-Realm"])
        assert(entry.auraDataAvailable and entry.flask)
        alice.visible = false
        ARC:RefreshRosterStatus()
        assert(not entry.auraDataAvailable and not entry.buffs)
        alice.visible = true
        ARC:RefreshRosterStatus()
        assert(ARC:GetConsumableStatus(entry, "flask") == "unknown")
        ARC:RefreshRoster()
        assert(entry.auraDataAvailable and entry.flask)
    end)
    units.party1 = nil
end)

test("food accepts MoP Well Fed IDs without classifying unrelated auras", function()
    for _, spellID in ipairs({ 104264, 104283, 146804, 146808 }) do
        withGlobals({ UnitBuff = function(_, index)
            if index == 1 then return "Localized Food " .. spellID, nil, "food", 0, nil, 3600, 3700, "player", nil, nil, spellID end
        end }, function()
            local buffs = ARC.Internal.ScanUnitBuffs("player")
            assert(buffs.food and buffs.foodIcon == "food")
        end)
    end
    for _, aura in ipairs({
        { "Ancestral Vigor", 105284 },
        { "Ice Lance", 105285 },
        { "Unrelated Aura", 125106 },
        { "Unrelated Aura", 126533 },
    }) do
        withGlobals({ UnitBuff = function(_, index)
            if index == 1 then return aura[1], nil, "other", 0, nil, 30, 130, "player", nil, nil, aura[2] end
        end }, function()
            assert(not ARC.Internal.ScanUnitBuffs("player").food)
        end)
    end
    withGlobals({ UnitBuff = function(_, index)
        if index == 1 then return "Well Fed", nil, "food", 0, nil, 3600, 3700, "player", nil, nil, 999999 end
    end }, function()
        assert(ARC.Internal.ScanUnitBuffs("player").food, "Well Fed name fallback must support custom server IDs")
    end)
end)

test("broken remote aura API remains unknown across status refreshes", function()
    menuStart(); ARC:Hide()
    local oldBuff = UnitBuff
    UnitBuff = function() error("broken private-server aura API") end
    assert(ARC.Internal.ScanUnitBuffs("player") == nil)
    ARC:RefreshRoster()
    local entry = assert(ARC.roster["Me-Realm"])
    assert(not entry.auraDataAvailable and entry.buffs == nil)
    assert(ARC:GetConsumableStatus(entry, "flask") == "unknown")
    ARC:RefreshRosterStatus()
    assert(not entry.auraDataAvailable, "A lightweight refresh must not turn a failed aura scan into missing buffs")
    UnitBuff = oldBuff
    ARC:RefreshRoster()
end)

test("one-second updates use status refresh with a five-second full-scan fallback", function()
    menuStart(); ARC:Show()
    local scans, original = 0, UnitBuff
    ARC.selfDirty, ARC.lastSelfBroadcast = false, now
    withGlobals({ UnitBuff = function(...) scans = scans + 1; return original(...) end }, function()
        for _ = 1, 4 do ARCEventFrame.scripts.OnUpdate(ARCEventFrame, 1.1) end
    end)
    assert(scans <= 4, "Four ticks must perform at most one full aura scan, not four")
    ARC:Hide()
end)

test("expiring consumables are yellow, counted and included in confirmed reminders", function()
    menuStart(); ARC:Show()
    local entry = ARC.roster["Me-Realm"]
    entry.flask, entry.flaskIcon, entry.flaskExpiresAt = true, "flask", now + 240
    entry.food, entry.foodIcon, entry.foodExpiresAt = true, "food", now + 3600
    entry.auraDataAvailable, entry.online = true, true
    entry.gear = { scanned = true, auditComplete = true, issueCount = 2 }
    ARC:Render()
    local row = ARC.frame.rows[1]
    assert(row.flask.vertexColor[1] == 1 and row.flask.vertexColor[2] == 0.72)
    assert(ARC.frame.signals.soon:IsShown() and ARC.frame.signals.soon.label:GetText()=="Soon: 1")
    local whisper
    withGlobals({ SendChatMessage = function(message, channel, _, target)
        whisper = { message, channel, target }
    end }, function() ARC:RemindPlayer(entry) end)
    assert(whisper and whisper[1]:find("flask <4m", 1, true) and whisper[1]:find("gear (2 issues)", 1, true))
    assert(whisper[2] == "WHISPER" and whisper[3] == "Me-Realm")
    ARC:Hide()
end)

test("ARC versions compare numerically and outdated peers are visible", function()
    assert(ARC:CompareVersions("1.5.9", "1.6.0") == -1)
    assert(ARC:CompareVersions("1.6.0", "1.6.0") == 0)
    assert(ARC:CompareVersions("1.10.0", "1.6.0") == 1)
    assert(ARC:CompareVersions("1.11.0-rc.1","1.10.1")==1)
    assert(ARC:CompareVersions("1.11.0-rc.1","1.11.0")==-1)
    assert(ARC:CompareVersions("1.11.0","1.11.0-rc.2")==1)
    assert(ARC:CompareVersions("1.11.0-rc.10","1.11.0-rc.2")==1)
    assert(ARC:CompareVersions("1.11.0-rc.0","1.11.0")==nil)
    assert(ARC:CompareVersions(ARC.VERSION,ARC.VERSION)==0)
    assert(ARC:CompareVersions("custom", "1.6.0") == nil)
    menuStart(); ARC:Show()
    local entry = ARC.roster["Me-Realm"]
    entry.arcVersion = "1.5.0"
    ARC:Render()
    assert(ARC.frame.rows[1].arc:GetText() == "Old")
    assert(ARC.frame.clients:GetText():find("Old: 1", 1, true))
    ARC:Hide()
end)

test("AFK state updates immediately and is a confirmed raid blocker", function()
    menuStart(); ARC:Show()
    units.player.afk = true
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_FLAGS_CHANGED", "player")
    local row = ARC.frame.rows[1]
    assert(row.name:GetText():find("(afk)", 1, true))
    assert(row.bg.vertexColor[1] == 1 and row.bg.vertexColor[2] == 0.48)
    assert(ARC.frame.raidBanner.label:GetText():find("NOT READY", 1, true))
    units.player.afk = false
    ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_FLAGS_CHANGED", "player")
    assert(not row.name:GetText():find("(afk)", 1, true))
    ARC:Hide()
end)

test("raid verdict separates confirmed failures from unverified data", function()
    menuStart(); ARC:Show()
    local entry = ARC.roster["Me-Realm"]
    entry.online, entry.dead, entry.afk = true, false, false
    entry.gear = { scanned = true, auditComplete = true, issueCount = 0 }
    entry.auraDataAvailable = false
    local text, tone = ARC:GetRaidReadinessVerdict()
    assert(tone == "warn" and text:find("CHECK INCOMPLETE", 1, true))
    entry.online = false
    text, tone = ARC:GetRaidReadinessVerdict()
    assert(tone == "bad" and text:find("confirmed issues", 1, true))
    ARC:Hide()
end)

test("raid sessions track attendance, tables, strict trash inactivity and boss pulls", function()
    menuStart(); ARC:Hide()
    local shownPopup
    ARC.activeSession, ARC_DB.activeSession, ARC.sessionActivity = nil, nil, nil
    ARC.trashCombatStartedAt, ARC.trashLastEvidence, ARC.trashEnemies = nil, nil, nil
    ARC_DB.sessions = {}
    units.party1 = alice
    alice.afk, alice.dead, alice.online, alice.visible = false, false, true, true
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end,
        StaticPopupDialogs = {}, StaticPopup_Show = function(which, text1, text2, data)
            shownPopup = { which=which, text1=text1, data=data }
        end,
        GetInstanceInfo = function() return "Siege of Orgrimmar", "raid", 5 end }, function()
        assert(ARC:StartRaidSession())
        local session = ARC.activeSession
        local member = assert(session.members["Alice-Realm"])

        alice.afk = true
        ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame, "PLAYER_FLAGS_CHANGED", "party1")
        now = now + 7
        alice.afk = false
        ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame, "PLAYER_FLAGS_CHANGED", "party1")
        assert(member.afkSeconds == nil, "Blizzard AFK flags are not stored in session history")

        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_REGEN_DISABLED")
        assert(not ARC.trashCombatStartedAt, "A local combat flag alone must not create a trash pack")
        ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "A", "Alice", 0, 0, "NPC1", "Trash Mob")
        assert(ARC.trashCombatStartedAt, "Real group combat must create a trash pack")
        local function KeepTrashActive(seconds, enemyGUID)
            for _ = 1, seconds do
                now = now + 1
                ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "SELF", "Me", 0, 0, enemyGUID, "Trash Mob")
                ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame, 1.1)
            end
        end
        KeepTrashActive(12, "NPC1")
        assert(member.trashInactiveSeconds == 12, "Crossing the join grace must credit the full interval")
        ARC:SessionCombatLog(now, "SPELL_CAST_SUCCESS", false, "A", "Alice", 0, 0, "NPC1", "Trash Mob")
        KeepTrashActive(4, "NPC1")
        assert(member.trashInactiveSeconds == 12, "Activity resets the inactivity timer")
        KeepTrashActive(2, "NPC1")
        assert(member.trashInactiveSeconds == 12, "Six seconds must stay below the seven-second threshold")
        KeepTrashActive(5, "NPC1")
        assert(member.trashInactiveSeconds == 23)
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_REGEN_ENABLED")
        assert(ARC.trashCombatStartedAt, "A local combat flag ending must not close an active raid pack")
        ARC:SessionCombatLog(now, "UNIT_DIED", false, nil, nil, 0, 0, "NPC1", "Trash Mob")
        now = now + 1
        ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame, 1.1)
        assert(not ARC.trashCombatStartedAt, "The last tracked enemy death must close the pack")

        units.partypet1 = { guid = "PET-A", name = "Wolf", online = true, visible = true, isPlayer = false }
        ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "A", "Alice", 0, 0, "NPC2", "Trash Mob")
        local lastPlayerActivity = ARC.sessionActivity["Alice-Realm"]
        for _ = 1, 10 do
            now = now + 1
            ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "PET-A", "Wolf", 0, 0, "NPC2", "Trash Mob")
            ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame, 1.1)
        end
        assert(member.trashInactiveSeconds == 33, "Pet-only fighting must not hide owner inactivity")
        assert(ARC.sessionActivity["Alice-Realm"] == lastPlayerActivity, "Pet events must not count as owner activity")
        ARC:SessionCombatLog(now, "UNIT_DIED", false, nil, nil, 0, 0, "NPC2", "Trash Mob")
        now = now + 1
        ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame, 1.1)

        ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "A", "Alice", 0, 0, "NPC3", "Evaded Mob")
        now = now + 7
        ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame, 1.1)
        assert(not ARC.trashCombatStartedAt, "Six seconds without combat evidence must clear stuck combat")

        ARC:SessionEncounterStart(715, "Sha of Pride", 5, 10)
        now = now + 25
        ARC:SessionCombatLog(now, "UNIT_DIED", false, nil, nil, 0, 0, "A", "Alice")
        ARC:SessionEncounterEnd(715, "Sha of Pride", 5, 10, 1)
        assert(session.pulls[1].success and session.pulls[1].firstDeath.name == "Alice" and member.deaths == 1)

        ARC:RefreshRoster()
        ARC.roster["Alice-Realm"].ready = "notready"
        ARC:SessionReadyCheckFinished()
        assert(session.readyCheckCount == 1 and session.readyChecks == nil)
        assert(ARC:EndRaidSession() and #ARC_DB.sessions == 1)
        local report = ARC:GetSessionReportText()
        assert(report:find("Siege of Orgrimmar", 1, true) and report:find("Sha of Pride | KILL", 1, true))
        assert(not report:find("AFK flag", 1, true) and report:find("trash idle 33s / 100%", 1, true))
        assert(report:find("5s to join, 7s between personal actions, 30s recovery", 1, true))
        ARC:ShowSessionReport()
        assert(ARC.sessionFrame:IsShown() and not ARC.sessionFrame.text:GetText(), "Export should be lazy")
        assert(ARC.sessionFrame.summary:GetText():find("Session 1 / 1", 1, true))
        assert(ARC.sessionFrame.delete:IsShown(), "A completed report must be deletable")
        assert(ARC.sessionFrame.playersScroll:IsShown() and ARC.sessionFrame.playerRows[1])
        local aliceRow
        for _, row in ipairs(ARC.sessionFrame.playerRows) do
            if row.member == member then aliceRow = row; break end
        end
        assert(aliceRow and aliceRow.cells[4]:GetText():find("100%%") and aliceRow.cells[4].textColor[1] == 1)
        aliceRow.idleHover.scripts.OnEnter(aliceRow.idleHover)
        local idleTooltip = table.concat(GameTooltip.tooltipLines or {}, " ")
        assert(idleTooltip:find("Eligible trash time: 33s", 1, true) and idleTooltip:find("Longest trash idle: 12s", 1, true))
        aliceRow.idleHover.scripts.OnLeave(aliceRow.idleHover)
        aliceRow.deathHover.scripts.OnEnter(aliceRow.deathHover)
        local deathTooltip = table.concat(GameTooltip.tooltipLines or {}, " ")
        assert(deathTooltip:find("Boss: 1", 1, true) and deathTooltip:find("First deaths: 1", 1, true))
        ARC.sessionFrame.tabs.bosses.scripts.OnClick()
        assert(ARC.sessionFrame.bossesScroll:IsShown() and not ARC.sessionFrame.playersScroll:IsShown())
        assert(ARC.sessionFrame.bossRows[1].cells[1]:GetText():find("Sha of Pride", 1, true))
        ARC.sessionFrame.bossRows[1].scripts.OnClick(ARC.sessionFrame.bossRows[1])
        assert(ARC.sessionFrame.bossRows[2]:IsShown() and ARC.sessionFrame.bossRows[2].cells[1]:GetText():find("#1", 1, true))
        ARC.sessionFrame.tabs.export.scripts.OnClick()
        assert(ARC.sessionFrame.text:GetText():find("ARC RAID SESSION REPORT", 1, true))
        assert(ARC.sessionFrame.scroll:IsShown() and ARC.sessionFrame.select:IsShown())
        ARC.sessionFrame.delete.scripts.OnClick()
        assert(shownPopup and shownPopup.which == "ARC_DELETE_SESSION_REPORT" and shownPopup.data == session)
        StaticPopupDialogs.ARC_DELETE_SESSION_REPORT.OnAccept(nil, shownPopup.data)
        assert(#ARC_DB.sessions == 0 and ARC.sessionFrame.text:GetText() == "No raid session recorded yet.")
        assert(not ARC.sessionFrame.delete:IsShown(), "Delete must be hidden without a completed report")
        ARC.sessionFrame:Hide()
        ARC.sessionFrame.text.GetStringHeight = false
        ARC_DB.sessions = {}
        ARC:ShowSessionReport()
        assert(ARC.sessionFrame.text:GetText() == "No raid session recorded yet.")
        assert(ARC.sessionFrame.text.height == 450)
        ARC.sessionFrame:Hide()
    end)
    units.party1, units.partypet1, alice.afk = nil, nil, nil
    ARC_DB.sessions = {}
end)

test("short low-death boss failures are labelled resets instead of wipes", function()
    menuStart(); ARC:Hide()
    ARC.activeSession, ARC_DB.activeSession, ARC.sessionActivity = nil, nil, nil
    ARC.currentEncounter, ARC.trashCombatStartedAt = nil, nil
    ARC_DB.sessions = {}
    units.party1 = alice
    alice.dead, alice.online, alice.visible = false, true, true
    withGlobals({
        IsInGroup = function() return true end,
        GetNumGroupMembers = function() return 2 end,
        GetInstanceInfo = function() return "Siege of Orgrimmar", "raid", 5 end,
    }, function()
        assert(ARC:StartRaidSession())

        ARC:SessionEncounterStart(715, "Sha of Pride", 5, 10)
        now = now + 60
        ARC.currentEncounter.deaths = {
            { name="A" }, { name="B" }, { name="C" }, { name="D" }, { name="E" },
            { name="A" },
        }
        ARC:SessionEncounterEnd(715, "Sha of Pride", 5, 10, 0)
        assert(ARC.activeSession.pulls[1].reset, "A <=60s pull with <=5 distinct deaths must be a reset")

        ARC:SessionEncounterStart(715, "Sha of Pride", 5, 10)
        now = now + 61
        ARC:SessionEncounterEnd(715, "Sha of Pride", 5, 10, 0)
        assert(not ARC.activeSession.pulls[2].reset, "A pull over 60s must remain a wipe")

        ARC:SessionEncounterStart(715, "Sha of Pride", 5, 10)
        now = now + 30
        ARC.currentEncounter.deaths = {
            { name="A" }, { name="B" }, { name="C" }, { name="D" }, { name="E" }, { name="F" },
        }
        ARC:SessionEncounterEnd(715, "Sha of Pride", 5, 10, 0)
        assert(not ARC.activeSession.pulls[3].reset, "Six distinct deaths must remain a wipe")

        local report = ARC:GetSessionReportText(ARC.activeSession)
        assert(report:find("Sha of Pride | RESET | 1m 00s", 1, true))
        assert(report:find("Sha of Pride | WIPE | 1m 01s", 1, true))

        ARC:ShowSessionReport()
        ARC.sessionFrame.historyOffset = 0
        ARC.sessionFrame.tabs.bosses.scripts.OnClick()
        ARC.sessionFrame.bossRows[1].scripts.OnClick(ARC.sessionFrame.bossRows[1])
        assert(ARC.sessionFrame.bossRows[2].cells[3]:GetText() == "RESET")
        assert(ARC.sessionFrame.bossRows[3].cells[3]:GetText() == "WIPE")
        assert(ARC.sessionFrame.bossRows[4].cells[3]:GetText() == "WIPE")
        ARC.sessionFrame:Hide()
    end)
    ARC.activeSession, ARC_DB.activeSession, ARC.currentEncounter = nil, nil, nil
    ARC_DB.sessions, units.party1 = {}, nil
end)

test("session loot groups boss rewards, bonus rolls and epic trash with exact tooltips", function()
    menuStart(); ARC:Hide()
    ARC.activeSession, ARC_DB.activeSession, ARC.sessionActivity = nil, nil, nil
    ARC.trashCombatStartedAt, ARC.lastLootBoss, ARC.pendingBonusRoll = nil, nil, nil
    ARC_DB.sessions = {}
    units.party1 = alice
    alice.online, alice.visible = true, true
    local sent = {}
    local tooltipLine = object("FontString")
    tooltipLine:SetText("Heroic Warforged")
    withGlobals({
        IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end,
        GetInstanceInfo = function() return "Siege of Orgrimmar", "raid", 5 end,
        LOOT_ITEM = "%s receives loot: %s.", LOOT_ITEM_SELF = "You receive loot: %s.",
        LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d.",
        LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
        ARCSessionLootScanTooltipTextLeft1 = tooltipLine,
        SendAddonMessage = function(prefix, payload, channel)
            assert(prefix == "ARC1" and channel == "PARTY" and #payload <= 255)
            sent[#sent + 1] = payload
        end,
    }, function()
        assert(ARC:StartRaidSession())
        local session = ARC.activeSession
        assert(session.version == 3 and type(session.loot) == "table")
        ARC:SessionEncounterStart(715, "Sha of Pride", 5, 10)
        now = now + 30
        ARC:SessionEncounterEnd(715, "Sha of Pride", 5, 10, 1)

        local bossLink = "|cffa335ee|Hitem:1020:0:0:0:0:0:0:0:90:0:0:0|h[Boss Token]|h|r"
        local bossMessage = "Alice receives loot: " .. bossLink .. "."
        ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame, "CHAT_MSG_LOOT", bossMessage, "Alice")
        assert(#session.loot == 1 and session.loot[1].bossName == "Sha of Pride")
        assert(session.loot[1].difficultyTag == "Heroic" and session.loot[1].forgedTag == "Warforged")

        local bonusLink = "|cffa335ee|Hitem:1022:0:0:0:0:0:0:0:90:0:0:0|h[Bonus Item]|h|r"
        ARC:SessionBonusRollStarted()
        ARC:SessionBonusRollResult("item", bonusLink, 1)
        assert(#sent == 1 and sent[1]:find("L1^I^715^1^1^", 1, true) == 1)
        ARC.Internal.HandleCommMessage("Me-Realm", sent[1])
        assert(#session.loot == 2 and session.loot[2].bonusResult == "item", "Channel echo must enrich, not duplicate")

        ARC.Internal.HandleCommMessage("Alice-Realm", "L1^N^715^1^1^-")
        assert(#session.loot == 3 and session.loot[3].bonusResult == "none")
        ARC.Internal.HandleCommMessage("Alice-Realm", "L1^N^9999^99^1^-")
        ARC.Internal.HandleCommMessage("Mallory-Realm", "L1^N^715^1^1^-")
        assert(#session.loot == 3, "Unknown bosses and non-members must not inject bonus loot")

        ARC:StartTrashCombat("NPC-LOOT")
        gearOverrides[21] = { quality=3 }
        local rareLink = "|cff0070dd|Hitem:1021:0:0:0:0:0:0:0:90:0:0:0|h[Rare Trash]|h|r"
        local epicLink = "|cffa335ee|Hitem:1023:0:0:0:0:0:0:0:90:0:0:0|h[Epic Trash]|h|r"
        ARC:SessionChatLoot("Alice receives loot: " .. rareLink .. ".", "Alice")
        ARC:SessionChatLoot("Alice receives loot: " .. epicLink .. ".", "Alice")
        assert(#session.loot == 4
            and session.loot[4].sourceType == "boss"
            and session.loot[4].bossName == "Sha of Pride"
            and session.loot[4].epicOnly
            and session.loot[4].quality == 4,
            "Epic trash after a kill should prefer the previous boss context")
        local pendingLink = "|cffa335ee|Hitem:1001:0:0:0:0:0:0:0:90:0:0:0|h[Uncached Trash]|h|r"
        cold = true
        ARC:SessionChatLoot("Alice receives loot: " .. pendingLink .. ".", "Alice")
        assert(#session.loot == 5 and session.loot[5].metadataPending)

        ARC:ShowSessionReport()
        ARC.sessionFrame.historyOffset = 0
        ARC.sessionFrame.tabs.loot.scripts.OnClick()
        assert(ARC.sessionFrame.lootScroll:IsShown() and not ARC.sessionFrame.playersScroll:IsShown())
        assert(ARC.sessionFrame.tabs.loot.skinned and ARCSessionLootScrollScrollBar.skinned)
        local aliceRow
        for _, row in ipairs(ARC.sessionFrame.lootRows) do
            if row.playerKey == "Alice-Realm" then aliceRow = row; break end
        end
        assert(aliceRow
            and aliceRow.cells[2]:GetText() == "2"
            and aliceRow.cells[4]:GetText() == "1"
            and aliceRow.cells[5]:GetText() == "0")
        aliceRow.scripts.OnClick(aliceRow)
        local bossDetail
        for _, row in ipairs(ARC.sessionFrame.lootRows) do
            if row.itemButton and row.itemButton.itemLink == bossLink then bossDetail = row; break end
        end
        assert(bossDetail and bossDetail.detailTags:GetText():find("Heroic", 1, true))
        bossDetail.itemButton.scripts.OnEnter(bossDetail.itemButton)
        assert(GameTooltip.hyperlink == bossLink)
        bossDetail.itemButton.scripts.OnLeave(bossDetail.itemButton)
        local report = ARC:GetSessionReportText(session)
        assert(report:find("LOOT", 1, true) and report:find("Bonus roll - no item", 1, true))
        assert(report:find(bossLink, 1, true) and not report:find("Rare Trash", 1, true))
        assert(not report:find("Uncached Trash", 1, true), "Unconfirmed trash quality must stay hidden")
        assert(ARC:EndRaidSession())
        assert(#ARC_DB.sessions[1].loot == 4, "Unresolved trash must be discarded when the session ends")
        cold = false
        ARC.sessionFrame:Hide()
    end)
    units.party1 = nil
    gearOverrides[21] = nil
    ARC_DB.sessions = {}
end)

test("automatic raid sessions survive wipes, stop after leaving and retain only fourteen days", function()
    local inside = false
    withGlobals({
        IsInInstance = function() return inside, inside and "raid" or "none" end,
        IsInRaid = function() return inside end,
        IsInGroup = function() return inside end,
        GetNumGroupMembers = function() return 1 end,
        GetInstanceInfo = function() return inside and "Throne of Thunder" or "Stormwind", inside and "raid" or "none", inside and 5 or 0, nil, nil, nil, nil, inside and 1098 or 0 end,
    }, function()
        ARC.activeSession, ARC_DB.activeSession, ARC.autoOutsideSince = nil, nil, nil
        ARC_DB.sessions, ARC_DB.autoSessions, ARC_DB.autoSessionSuppressedKey = {}, true, nil
        inside = true
        ARC:UpdateAutoSession()
        local automatic = assert(ARC.activeSession)
        assert(automatic.automatic and automatic.instanceKey == "1098")
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_REGEN_DISABLED")
        ARCEventFrame.scripts.OnEvent(ARCEventFrame, "PLAYER_REGEN_ENABLED")
        assert(ARC.activeSession == automatic, "Wipes and combat changes must not split an automatic session")
        inside = false
        ARC:UpdateAutoSession()
        now = now + 29; ARC:UpdateAutoSession()
        assert(ARC.activeSession == automatic)
        now = now + 1; ARC:UpdateAutoSession()
        assert(not ARC.activeSession and #ARC_DB.sessions == 1, "Leaving for thirty seconds must save the session")

        inside = true
        ARC:UpdateAutoSession()
        assert(ARC.activeSession and ARC.activeSession.automatic)
        ARC:EndRaidSession()
        ARC:UpdateAutoSession()
        assert(not ARC.activeSession, "Manual stop inside a raid must suppress restart until re-entry")
        inside = false; ARC:UpdateAutoSession()

        inside = true; ARC:UpdateAutoSession()
        assert(ARC.activeSession and ARC.activeSession.automatic)
        ARCOptionsAutoSessions:SetChecked(false)
        ARCOptionsAutoSessions.scripts.OnClick(ARCOptionsAutoSessions)
        assert(not ARC.activeSession and not ARC_DB.autoSessions, "Disabling automatic sessions must save the active automatic session")
        inside = false
        ARCOptionsAutoSessions:SetChecked(true)
        ARCOptionsAutoSessions.scripts.OnClick(ARCOptionsAutoSessions)

        local currentWall = time()
        ARC_DB.sessions = { { endedAt=currentWall - 15*24*60*60 } }
        for index = 1, 7 do ARC_DB.sessions[#ARC_DB.sessions + 1] = { endedAt=currentWall - index } end
        ARC:InitSessionTracker()
        assert(#ARC_DB.sessions == 7, "Every session within fourteen days must be retained")
        for _, saved in ipairs(ARC_DB.sessions) do
            assert(saved.endedAt > currentWall - 14*24*60*60)
            assert(saved.version == 3 and type(saved.loot) == "table", "Old sessions must migrate to loot schema v3")
        end
    end)
    ARC.activeSession, ARC_DB.activeSession, ARC.autoOutsideSince = nil, nil, nil
    ARC_DB.sessions, ARC_DB.autoSessionSuppressedKey = {}, nil
end)
test("connection sampling averages FPS and tolerates broken APIs", function()
    local savedHealth, savedSamples = ARC.connectionHealth, ARC.healthSamples
    ARC.connectionHealth, ARC.healthSamples = nil, nil
    local fps = 60
    withGlobals({ GetNetStats=function() return 0, 0, 100, 120 end,
        GetFramerate=function() return fps end }, function()
        ARC:SampleConnectionHealth()
        assert(ARC.connectionHealth.fps == 60 and ARC.connectionHealth.world == 120)
        fps = 10
        now = now + 1; ARC:SampleConnectionHealth()
        fps = 50
        now = now + 14; ARC:SampleConnectionHealth()
        assert(ARC.connectionHealth.fps == 30)
    end)
    ARC.connectionHealth, ARC.healthSamples = nil, nil
    withGlobals({ GetNetStats=function() error("unsupported") end,
        GetFramerate=function() return 0/0 end }, function()
        ARC:SampleConnectionHealth()
        assert(not ARC.connectionHealth.fps and not ARC.connectionHealth.home)
    end)
    ARC.connectionHealth, ARC.healthSamples = savedHealth, savedSamples
end)

test("connection health thresholds and stale or unavailable data", function()
    local e = { hasARC=true, online=true, connectionHealth={home=150,world=150,fps=30,at=now} }
    assert(ARC:GetConnectionHealth(e) == "good")
    e.connectionHealth.world = 151
    assert(ARC:GetConnectionHealth(e) == "warn")
    e.connectionHealth.world = 301
    assert(ARC:GetConnectionHealth(e) == "bad")
    e.connectionHealth.world, e.connectionHealth.fps = 100, 14
    assert(ARC:GetConnectionHealth(e) == "bad")
    e.connectionHealth.fps, e.connectionHealth.at = 60, now - 31
    assert(ARC:GetConnectionHealth(e) == "warn")
    e.connectionHealth.at = now - 46
    assert(ARC:GetConnectionHealth(e) == "bad")
    e.online = false
    assert(ARC:GetConnectionHealth(e) == "unknown")
end)

test("connection reports stay sender-bound and old peers remain neutral", function()
    menuStart(); units.party1 = alice
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end }, function()
    local base = "1.9.0^Forged-Realm^262^500^100^100^R1^111111^xx^P1^?^?^?^?^-^?^F1^-"
    ARC.Internal.HandleCommMessage("Alice-Realm", base .. "^H1^100^120^60")
    local entry = ARC.roster["Alice-Realm"]
    assert(entry.connectionHealth.world == 120 and ARC:GetConnectionHealth(entry) == "good")
    ARC.Internal.HandleCommMessage("Mallory-Realm", base .. "^H1^999^999^1")
    assert(entry.connectionHealth.world == 120)
    ARC.Internal.HandleCommMessage("Alice-Realm", base .. "^H1^nan^999999^oops")
    assert(ARC:GetConnectionHealth(entry) == "unknown")
    ARC.Internal.HandleCommMessage("Alice-Realm", base)
    assert(not entry.connectionHealth)
    end)
    units.party1 = nil
end)
test("expired peer data gives way to inspect and fresh reports recover", function()
    local f = start()
    f.entry.specSource, f.entry.specID = "comm", 71
    f.entry.lastComm, f.entry.hasARC = now - 121, true
    f.entry.durPct, f.entry.durWorst, f.entry.ilvl = 100, 100, 999
    step(); ARC.OnInspectReady("A")
    assert(f.entry.commExpired and not f.entry.durPct and not f.entry.durWorst)
    assert(f.entry.specSource == "inspect" and f.entry.specID ~= 71)
    assert(f.entry.ilvl and f.entry.ilvl ~= 999)
    ARC:ExpirePeerReport(f.entry)
    assert(f.entry.specSource == "inspect", "Repeated expiry must preserve new inspect data")
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end }, function()
        units.party1 = alice
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.9.0^Alice-Realm^62^510^90^80")
        local e = ARC.roster["Alice-Realm"]
        e.lastComm = now - 121; ARC:ExpirePeerReport(e)
        assert(e.commExpired and not e.ilvl)
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.9.0^Alice-Realm^62^510^90^80")
        assert(not e.commExpired and e.ilvl == 510 and e.durPct == 90)
        units.party1 = nil
    end)
end)

test("unavailable peer fields clear stale values and allow inspect fallback", function()
    menuStart(); units.party1 = alice
    withGlobals({ IsInGroup = function() return true end, GetNumGroupMembers = function() return 2 end }, function()
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.10.1^Alice-Realm^62^510^90^80")
        local entry = assert(ARC.roster["Alice-Realm"])
        assert(entry.ilvl == 510 and entry.durPct == 90 and entry.specSource == "comm")
        entry.gear, entry.lastGearScan = { scanned = true }, now
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.10.1^Alice-Realm^0^0^-1^-1")
        assert(not entry.ilvl and not entry.durPct and not entry.durWorst)
        assert(not entry.specID and not entry.gear and not entry.lastGearScan)
        ARC.QueueInspectCandidates(); step(); ARC.OnInspectReady("A")
        assert(entry.ilvl and entry.ilvlApprox and entry.specSource == "inspect")
        local approximation = entry.ilvl
        ARC.Internal.HandleCommMessage("Alice-Realm", "1.10.1^Alice-Realm^0^0^-1^-1")
        entry.lastComm = now - 121; ARC:ExpirePeerReport(entry)
        assert(entry.ilvl == approximation and entry.specSource == "inspect")
    end)
    units.party1 = nil
end)

test("uncached profession gems do not become missing Jewelcrafting bonuses", function()
    start(); gemCold = true
    local overrides = { [1] = { gems = { 83150, 83150 } } }
    local gear = policyScan(overrides, 62, "MAGE", "DAMAGER", { [755]=true })
    assert(gear.validationPending and #gear.professionIssues == 0 and not gear.auditComplete)
    gemCold = false
    gear = policyScan(overrides, 62, "MAGE", "DAMAGER", { [755]=true })
    assert(gear.jewelcraftingGems == 2 and #gear.professionIssues == 0)
end)

test("buff hover survives aura and tooltip API failures", function()
    menuStart(); ARC:Show()
    local row = ARC.frame.rows[1]
    local e = ARC.roster[row.fullName]
    e.flask, e.flaskName = true, "Test Flask"
    withGlobals({ UnitBuff=function() error("aura failure") end }, function()
        assert(pcall(row.scripts.OnEnter, row))
    end)
    local original = ARCScanTooltip.SetUnitBuff
    ARCScanTooltip.SetUnitBuff = function() error("tooltip failure") end
    withGlobals({ UnitBuff=function() return "Test Flask" end }, function()
        assert(pcall(row.scripts.OnEnter, row))
        assert(not ARCScanTooltip:IsShown())
    end)
    ARCScanTooltip.SetUnitBuff = original
    ARC:Hide()
end)

test("identical ordinary awards stay separate from bonus-roll reports", function()
    local saved, refresh = ARC.activeSession, ARC.RefreshSessionReport
    ARC.activeSession = { members={Alice={}}, loot={} }
    local updates = 0
    ARC.RefreshSessionReport = function() updates = updates + 1 end
    local link = "|cffa335ee|Hitem:1020:0:0:0:0:0:0:0:90:0:0:0|h[Token]|h|r"
    local context = { name="Boss", encounterID=715, pullIndex=1 }
    ARC:RecordSessionLoot("Alice", link, 1, nil, context, "chat")
    ARC:RecordSessionLoot("Alice", link, 1, nil, context, "chat")
    assert(#ARC.activeSession.loot == 2)
    ARC:RecordSessionLoot("Alice", nil, 1, "none", context, "comm")
    local before = updates
    ARC:RecordSessionLoot("Alice", link, 1, "item", context, "bonus")
    assert(#ARC.activeSession.loot == 3 and updates > before)
    ARC:RecordSessionLoot("Alice", link, 1, "item", context, "comm")
    assert(#ARC.activeSession.loot == 3 and ARC.activeSession.loot[3].itemLink == link)
    ARC.activeSession, ARC.RefreshSessionReport = saved, refresh
end)
test("trash intervals close on activity and pack end without double counting", function()
    menuStart(); ARC:Hide(); units.party1 = alice
    ARC.activeSession, ARC_DB.activeSession, ARC.currentEncounter = nil, nil, nil
    ARC.trashCombatStartedAt = nil
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end }, function()
        assert(ARC:StartRaidSession())
        local member = ARC.activeSession.members["Alice-Realm"]
        -- Also retain coverage of the original ten-second idempotent policy.
        ARC.activeSession.trashSettings = { joinGrace=10, activeGap=10, reviveGrace=0 }
        local function damage(name)
            ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, name == "Alice" and "A" or "SELF", name, 0, 0, "NPC-TEST", "Trash")
        end
        local function advance(seconds)
            while seconds > 5 do now = now + 5; damage("Me"); seconds = seconds - 5 end
            now = now + seconds
        end
        local function near(actual, expected) assert(math.abs(actual - expected) < 0.0001, tostring(actual) .. " ~= " .. expected) end
        damage("Alice")
        advance(9.8); damage("Me"); ARC:TickTrashInactivity()
        near(member.trashInactiveSeconds, 0)
        now = now + 0.5; damage("Alice")
        near(member.trashInactiveSeconds, 10.3)
        ARC:TickTrashInactivity(); ARC:TickTrashInactivity()
        near(member.trashInactiveSeconds, 10.3)
        advance(10.1); damage("Me"); ARC:TickTrashInactivity()
        near(member.trashInactiveSeconds, 20.4)
        now = now + 0.5; damage("Alice"); ARC:TickTrashInactivity()
        near(member.trashInactiveSeconds, 20.9)
        advance(10.2); damage("Me")
        ARC:EndTrashCombat(now)
        near(member.trashInactiveSeconds, 31.1)
        near(member.trashEligibleSeconds, 31.1)
        ARC:TickTrashInactivity(); near(member.trashInactiveSeconds, 31.1)
        damage("Alice")
        advance(9); damage("Me"); ARC:EndTrashCombat(now)
        near(member.trashInactiveSeconds, 31.1)
        damage("Alice")
        now = now + 7; ARC:TickTrashInactivity()
        assert(not ARC.trashCombatStartedAt)
        near(member.trashInactiveSeconds, 31.1)
        ARC:EndRaidSession()
    end)
    units.party1 = nil
end)

test("new combat cannot extend a trash pack past its evidence or death deadline", function()
    menuStart(); ARC:Hide()
    withGlobals({ IsInGroup = function() return true end }, function()
        assert(ARC:StartRaidSession())
        local session = ARC.activeSession
        local function hit(guid)
            ARC:SessionCombatLog(now, "SPELL_DAMAGE", false, "SELF", "Me", 0, 0, guid, "Trash")
        end
        hit("PACK-1")
        now = now + 2; hit("PACK-1")
        now = now + 7; hit("PACK-2")
        assert(session.trashCombats == 1 and session.trashCombatSeconds == 2)
        assert(ARC.trashCombatStartedAt == now and not ARC.trashEnemies["PACK-1"])
        now = now + 2
        ARC:SessionCombatLog(now, "UNIT_DIED", false, nil, nil, 0, 0, "PACK-2", "Trash")
        now = now + 1.5; hit("PACK-3")
        assert(session.trashCombats == 2 and session.trashCombatSeconds == 4)
        assert(ARC.trashCombatStartedAt == now)
        ARC:EndRaidSession(); ARC_DB.sessions = {}
    end)
end)
test("raid setup retains its independent red and amber banner tones", function()
    menuStart(); ARC:Show()
    local verdict, setup = ARC.GetRaidReadinessVerdict, ARC.GetRaidSetupStatus
    ARC.GetRaidReadinessVerdict = function() return "READY", "good" end
    ARC.GetRaidSetupStatus = function() return "MISMATCH", "bad" end
    ARC:Render(); assert(ARC.frame.raidBanner.bg.vertexColor[1] == 0.8)
    ARC.GetRaidSetupStatus = function() return "UNVERIFIED", "warn" end
    ARC:Render(); assert(ARC.frame.raidBanner.bg.vertexColor[1] == 0.55)
    ARC.GetRaidReadinessVerdict, ARC.GetRaidSetupStatus = verdict, setup
    ARC:Hide()
end)

test("preview never sends a live report or schedules background inspection", function()
    local refresh, broadcast, queue = ARC.RefreshRoster, ARC.BroadcastSelf, ARC.QueueInspectCandidates
    ARC.RefreshRoster = function() error("Demo requested a live refresh") end
    ARC.BroadcastSelf = function() error("Demo sent a live report") end
    ARC.QueueInspectCandidates = function() error("Demo enqueued inspections") end
    ARC:LoadDemoRoster()
    ARC.inspectQueue = { "target" }
    local before = notifyCount
    ARC.TryNextInspect()
    assert(notifyCount == before)
    ARC:ClearDemoRoster(); ARC:Hide()
    ARC.RefreshRoster, ARC.BroadcastSelf, ARC.QueueInspectCandidates = refresh, broadcast, queue
    wipe(ARC.inspectQueue)
end)

test("missing specialization leaves valid metas unverified but still rejects PvP metas", function()
    start()
    for _, id in ipairs({76885,76884,76886,95347,95346}) do
        local gear = policyScan({ [1]={gems={id}} }, 0, "MAGE", "DAMAGER")
        assert(#gear.badGems == 0 and not gear.auditComplete, "Unknown spec cannot condemn meta " .. id)
    end
    local gear = policyScan({[1]={gems={95348}}}, 0, "MAGE", "DAMAGER")
    assert(#gear.badGems == 1 and gear.badGems[1]:find("PvP", 1, true))
end)

test("main-stat flasks use spell IDs and do not guess unknown or secondary choices", function()
    menuStart(); ARC:Show()
    local e = ARC.roster["Me-Realm"]
    e.specID, e.flaskStat = 253, "INT"
    assert(ARC:GetConsumableStatus(e, "flask") == "wrong")
    assert(ARC:GetPlayerReadinessState(e) == "bad")
    ARC:Render(); assert(ARC.frame.rows[1].flask.vertexColor[2] == 0.25)
    assert(table.concat(ARC:GetConfirmedIssueTags(e), ","):find("wrong main-stat flask", 1, true))
    e.specID = nil; assert(ARC:GetConsumableStatus(e, "flask") ~= "wrong")
    e.specID, e.flaskStat = 253, nil
    assert(ARC:GetConsumableStatus(e, "flask") ~= "wrong")
    ARC:RefreshRoster(); ARC:Hide()
end)

test("ghost runback preserves automatic sessions but a real departure still closes them", function()
    local inside, dead, grouped = true, false, true
    withGlobals({IsInInstance=function() return inside, inside and "raid" or "none" end,
        IsInGroup=function() return grouped end, IsInRaid=function() return false end,
        UnitIsDeadOrGhost=function() return dead end,
        GetInstanceInfo=function() return "Test raid", inside and "raid" or "none",3,nil,nil,nil,nil,123 end}, function()
        ARC_DB.autoSessions, ARC_DB.sessions, ARC_DB.autoSessionSuppressedKey = true, {}, nil
        ARC.activeSession, ARC_DB.activeSession, ARC.autoOutsideSince = nil, nil, nil
        ARC:UpdateAutoSession(); local session = assert(ARC.activeSession)
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        hit(); assert(ARC.trashCombatStartedAt)
        dead, inside = true, false
        ARC:UpdateAutoSession(); now=now+90; ARC:UpdateAutoSession()
        hit(); assert(not ARC.trashCombatStartedAt)
        assert(ARC.activeSession == session)
        dead=false; ARC:UpdateAutoSession(); now=now+31; ARC:UpdateAutoSession()
        hit(); assert(not ARC.trashCombatStartedAt)
        assert(ARC.activeSession == session, "A recently revived player gets extra return time")
        inside=true; ARC:UpdateAutoSession(); assert(not session.returningFromWipe)
        hit(); assert(ARC.trashCombatStartedAt)
        inside, grouped=false,false; ARC:UpdateAutoSession(); now=now+30; ARC:UpdateAutoSession()
        assert(not ARC.activeSession and #ARC_DB.sessions == 1)
    end)
    ARC.autoOutsideSince, ARC_DB.sessions = nil, {}
end)

test("reload restores live encounters, rejects mismatched ends and interrupts stale pulls", function()
    local running=true
    withGlobals({IsInGroup=function() return true end, IsInRaid=function() return false end,
        IsInInstance=function() return true,"raid" end,
        IsEncounterInProgress=function() return running end,
        GetInstanceInfo=function() return "Test raid","raid",3,nil,nil,nil,nil,123 end}, function()
        ARC:StartRaidSession(); ARC:SessionEncounterStart(715,"Boss",3,10)
        local session, pull=ARC.activeSession, ARC.currentEncounter
        session.lastUpdatedAt=time()
        now=now+20; ARC.currentEncounter=nil; ARC:InitSessionTracker()
        assert(ARC.currentEncounter == pull)
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC-BOSS","Boss")
        assert(not ARC.trashCombatStartedAt)
        ARC:SessionEncounterEnd(999,"Different boss",3,10,1); assert(not pull.endedAt)
        now=now+10; ARC:SessionEncounterEnd(715,"Boss",3,10,1)
        assert(pull.success and pull.duration == 30)
        ARC:SessionEncounterStart(716,"Next boss",3,10)
        local stale=ARC.currentEncounter
        session.lastUpdatedAt=time(); now=now+120; running=false
        ARC.currentEncounter=nil; ARC:InitSessionTracker()
        assert(not ARC.currentEncounter and stale.interrupted and not stale.success)
        ARC:EndRaidSession()
    end)
    ARC_DB.sessions, ARC.autoOutsideSince = {}, nil
end)

test("loot metadata is cached with bounded fair retries for cold records", function()
    local calls=0
    local line=object("FontString"); line:SetText("Heroic Warforged")
    withGlobals({GetItemInfo=function(link) calls=calls+1; return "Loot",link,4,566,90,"Armor","Cloth",1,"INVTYPE_HEAD","icon" end,
        ARCSessionLootScanTooltipTextLeft1=line}, function()
        local session={loot={}}
        for i=1,100 do session.loot[i]={itemLink="|cffa335ee|Hitem:1001:0|h[Loot]|h|r"} end
        for _=1,4 do ARC:ResolveSessionLoot(session) end
        assert(calls == 100)
        for _=1,10 do now=now+1; ARC:ResolveSessionLoot(session) end
        assert(calls == 100, "Resolved metadata must not be scanned every tick")
    end)
    calls=0
    withGlobals({GetItemInfo=function() calls=calls+1; return nil end}, function()
        local session={loot={}}
        for i=1,100 do session.loot[i]={itemLink="|cffa335ee|Hitem:1001:0|h[Cold loot]|h|r"} end
        ARC:ResolveSessionLoot(session); assert(calls == 25)
        for _=1,3 do ARC:ResolveSessionLoot(session) end
        for _,entry in ipairs(session.loot) do assert(entry.metadataPending) end
        assert(calls == 100, "Retry budgeting must not starve older records")
    end)
end)

test("trash join, active and revival windows exclude dead time without double counting", function()
    menuStart(); units.party1=alice; alice.dead=false
    withGlobals({IsInGroup=function() return true end,GetNumGroupMembers=function() return 2 end}, function()
        ARC:StartRaidSession()
        local member=ARC.activeSession.members["Alice-Realm"]
        local function hit(name)
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,name == "Alice" and "A" or "SELF",name,0,0,"NPC-TOLERANCE","Trash")
        end
        local function wait(seconds)
            while seconds > 5 do now=now+5; hit("Me"); seconds=seconds-5 end
            now=now+seconds; hit("Me"); ARC:TickTrashInactivity()
        end
        local function near(value,expected) assert(math.abs(value-expected)<0.001,tostring(value).." ~= "..expected) end
        hit("Me"); wait(4.9); near(member.trashInactiveSeconds,0)
        wait(0.2); near(member.trashInactiveSeconds,5.1)
        hit("Alice"); wait(6.9); near(member.trashInactiveSeconds,5.1)
        wait(0.2); near(member.trashInactiveSeconds,12.2)
        ARC:TickTrashInactivity(); near(member.trashInactiveSeconds,12.2)
        alice.dead=true
        ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
        wait(10); near(member.trashInactiveSeconds,12.2)
        alice.dead=false; wait(1)
        wait(29.9); near(member.trashInactiveSeconds,12.2)
        wait(0.2); near(member.trashInactiveSeconds,12.2)
        wait(7); near(member.trashInactiveSeconds,19.3)
        ARC:EndTrashCombat(now); near(member.trashInactiveSeconds,19.3)
        near(member.trashEligibleSeconds,19.3)
        ARC:EndRaidSession()
    end)
    units.party1=nil; alice.dead=false; ARC_DB.sessions={}
end)

test("healer gaps need later hostile evidence and cannot include the pack timeout", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end}, function()
        assert(ARC:StartRaidSession())
        local member=ARC.activeSession.members["Alice-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        local function heal() ARC:SessionCombatLog(now,"SPELL_HEAL",false,"A","Alice",0,0,"SELF","Me") end
        hit(); heal()
        now=now+5; hit()
        now=now+2; heal(); ARC:TickTrashInactivity()
        assert(member.trashInactiveSeconds==0 and member.trashEligibleSeconds==5)
        now=now+1; hit(); ARC:TickTrashInactivity(); ARC:TickTrashInactivity()
        assert(member.trashInactiveSeconds==7 and member.trashEligibleSeconds==8)
        now=now+5; hit()
        now=now+1; heal()
        now=now+5; ARC:TickTrashInactivity()
        assert(not ARC.trashCombatStartedAt)
        assert(member.trashInactiveSeconds==7 and member.trashEligibleSeconds==13)
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("friendly events, hostile players and evades cannot sustain a pack or mask inactivity", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end}, function()
        assert(ARC:StartRaidSession())
        local function ignored()
            ARC:SessionCombatLog(now,"SPELL_DISPEL",false,"A","Alice",0,0,"ALLY","Friend",0x518,0)
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"A","Alice",0,0,"PVP","Player",0x548,0)
            ARC:SessionCombatLog(now,"SWING_DAMAGE",false,"PVP","Player",0x548,0,"SELF","Me",0,0)
            ARC:SessionCombatLog(now,"SWING_MISSED",false,"A","Alice",0,0,"NPC","Mob",0xa48,0,"EVADE")
            ARC:SessionCombatLog(now,"SPELL_MISSED",false,"A","Alice",0,0,"NPC","Mob",0xa48,0,123,"Hit",1,"EVADE")
        end
        ignored(); assert(not ARC.trashCombatStartedAt)
        for i=0,3 do
            ARC:SessionCombatLog(now,"DAMAGE_SHIELD",false,"A","Alice",0,0,"NPC","Mob",0xa48,0)
            assert(ARC.trashCombatStartedAt)
            if i<3 then now=now+5 end
        end
        ARC:TickTrashInactivity()
        assert(ARC.activeSession.members["Alice-Realm"].trashInactiveSeconds==15)
        now=now+4; ignored()
        now=now+2; ARC:TickTrashInactivity()
        assert(not ARC.trashCombatStartedAt and ARC.activeSession.trashCombatSeconds==15)
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("trash death and disconnect settle the last partial tick exactly once", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end}, function()
        assert(ARC:StartRaidSession())
        local member=ARC.activeSession.members["Alice-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        ARC:SessionCombatLog(now,"SWING_DAMAGE",false,"A","Alice",0,0,"NPC","Trash")
        now=now+4; hit(); now=now+4; hit()
        alice.dead=true
        ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
        ARC:TickTrashInactivity()
        assert(member.trashInactiveSeconds==8 and member.trashEligibleSeconds==8)
        now=now+2; hit(); alice.dead=false; ARC:UpdateSessionRoster()
        for i=1,7 do now=now+5; hit(); ARC:TickTrashInactivity() end
        now=now+2; hit(); alice.online=nil; ARC:UpdateSessionRoster()
        assert(member.trashInactiveSeconds==15 and member.trashEligibleSeconds==15)
        now=now+3; hit(); ARC:EndRaidSession()
        assert(member.trashInactiveSeconds==15 and member.trashEligibleSeconds==15)
    end)
    units.party1=nil; alice.online=true; ARC_DB.sessions={}
end)

test("25-player trash activity survives a roster swap without scanning names per hit", function()
    menuStart()
    local lookups, originalName = 0, UnitFullName
    for i=1,25 do units["raid"..i]={guid="GUID-"..i, name="Test"..i, online=true, visible=true} end
    withGlobals({IsInRaid=function() return true end, IsInGroup=function() return true end,
        GetNumGroupMembers=function() return 25 end,
        UnitFullName=function(unit) lookups=lookups+1; return originalName(unit) end},function()
        assert(ARC:StartRaidSession())
        local function hit(i)
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"GUID-"..i,"Test"..i,0,0,"NPC","Trash")
        end
        hit(1)
        lookups=0
        for i=1,1000 do hit((i-1)%24+1) end
        assert(lookups==0, "Combat events with GUIDs should not rescan roster names")
        units.raid1,units.raid25=units.raid25,units.raid1
        now=now+4; hit(1)
        assert(ARC.sessionMemberState["Test1-Realm"].unit=="raid25")
        for i=1,3 do now=now+4; hit(1) end
        ARC:EndTrashCombat()
        local members=ARC.activeSession.members
        assert(members["Test1-Realm"].trashInactiveSeconds==0)
        assert(members["Test25-Realm"].trashInactiveSeconds==16)
        ARC:EndRaidSession()
    end)
    for i=1,25 do units["raid"..i]=nil end
    ARC_DB.sessions={}
end)

test("tabbed localized options validate trash limits atomically and preserve active policy", function()
    local panel=ARC.optionsPanel
    panel.refresh()
    assert(panel.version:GetText()==(ARC.IS_TEST_BUILD and ARC:Text("Test build %s",ARC.VERSION) or ARC.VERSION))
    assert(panel.scroll.scrollChild==ARCOptionsContent and panel.pages.window.parent==ARCOptionsContent)
    assert(ARCOptionsManual.parent==panel.pages.window and ARCOptionsTrashApply.skinned)
    assert(panel.pages.window:IsShown() and panel.tabs.window.indicator:IsShown() and not panel.pages.raid:IsShown())
    panel.scroll:SetVerticalScroll(85)
    panel.tabs.raid.scripts.OnClick()
    assert(panel.scroll:GetVerticalScroll()==0 and panel.pages.raid:IsShown() and not panel.pages.window:IsShown())
    assert(ARCOptionsTrashApply.parent==panel.pages.raid and panel.tabs.raid.skinned and panel.tabs.raid.indicator:IsShown())
    assert(ARCOptionsMinIlvl.parent==panel.pages.raid and ARCOptionsMinIlvlApply.parent==panel.pages.raid)
    assert(ARCOptionsAutoSessions.parent==panel.pages.raid and ARCOptionsDemoRoster.parent==panel)
    assert(ARCOptionsScale.parent==panel.pages.window and ARCOptionsOpacity.parent==panel.pages.window)
    assert(ARCOptionsContent.height==panel.pages.raid.pageHeight)
    local original=ARC_DB.trashSettings
    ARC_DB.trashSettings={joinGrace=15,activeGap=7,reviveGrace=30}
    ARC.optionsPanel.refresh()
    ARCOptionsTrashjoinGrace:SetText("20"); ARCOptionsTrashactiveGap:SetText("0")
    ARCOptionsTrashApply.scripts.OnClick()
    assert(ARC_DB.trashSettings.joinGrace == 15 and ARC_DB.trashSettings.activeGap == 7)
    ARCOptionsTrashactiveGap.scripts.OnEscapePressed()
    assert(ARCOptionsTrashactiveGap:GetText()=="7" and not panel.trashMessage:GetText():find("No changes saved",1,true))
    ARCOptionsTrashjoinGrace:SetText("20")
    ARCOptionsTrashactiveGap:SetText("9"); ARCOptionsTrashreviveGrace:SetText("45")
    ARCOptionsTrashApply.scripts.OnClick()
    assert(ARC_DB.trashSettings.joinGrace == 20 and ARC_DB.trashSettings.reviveGrace == 45)
    assert(ARC:SetLanguage("skSK") and ARC:Text("Appearance") == "Vzhľad")
    ARC:SetLanguage("enGB")
    panel.tabs.window.scripts.OnClick()
    ARC_DB.trashSettings=original; ARC.optionsPanel.refresh()
end)

test("schema two repairs unsafe presentation settings without losing history", function()
    local saved=ARC_DB
    local history={{startedAt=123, endedAt=456}}
    ARC_DB={schemaVersion=1, sessions=history, custom="keep", point={"INVALID","UIParent","CENTER",0,0},
        scale=0/0, windowOpacity=0/0, minimap={hide="false",angle=math.huge},
        manualMode="false", trashSettings={joinGrace="22",activeGap=-5,reviveGrace="bad"}}
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.schemaVersion == 3 and ARC_DB.sessions == history and ARC_DB.custom == "keep")
    assert(ARC_DB.point[1] == "CENTER" and ARC_DB.scale == 1 and ARC_DB.windowOpacity == 0.7)
    assert(not ARC_DB.manualMode and not ARC_DB.minimap.hide and ARC_DB.minimap.angle == 200)
    assert(ARC_DB.trashSettings.joinGrace == 22 and ARC_DB.trashSettings.activeGap == 1 and ARC_DB.trashSettings.reviveGrace == 30)
    ARC_DB=saved
end)

test("legacy and partial saved session timing remains safe and preserves totals", function()
    menuStart()
    local saved=ARC_DB.sessions
    local old={version=3,startedAt=time()-100,endedAt=time()-10,members={},pulls={},loot={}}
    local partial={version=3,startedAt=time()-100,endedAt=time()-10,members={},pulls={},loot={},
        trashSettings={joinGrace=20,activeGap=0/0,reviveGrace="bad"},trashCombatSeconds=42}
    ARC_DB.sessions={old,partial}; ARC:InitSessionTracker()
    assert(old.trashSettings.joinGrace == 10 and old.trashSettings.activeGap == 10 and old.trashSettings.reviveGrace == 0)
    assert(partial.trashSettings.joinGrace == 20 and partial.trashSettings.activeGap == 10 and partial.trashSettings.reviveGrace == 0)
    assert(partial.trashCombatSeconds == 42)
    ARC_DB.sessions=saved
end)

test("same-named pets neither credit player activity nor count as player deaths", function()
    menuStart(); units.party1=alice
    units.partypet1={guid="PET-ALICE",name="Alice",online=true,visible=true}
    withGlobals({IsInGroup=function() return true end,GetNumGroupMembers=function() return 2 end}, function()
        assert(ARC:StartRaidSession())
        local member=ARC.activeSession.members["Alice-Realm"]
        -- A pet-only pull proves combat, but must not prove owner activity.
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"PET-ALICE","Alice",0,0,"NPC-PET-TEST","Trash")
        assert(ARC.trashCombatStartedAt)
        for _ = 1, 4 do
            now = now + 4
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"PET-ALICE","Alice",0,0,"NPC-PET-TEST","Trash")
        end
        ARC:TickTrashInactivity()
        assert(member.trashInactiveSeconds == 16 and not ARC.sessionParticipated["Alice-Realm"])
        ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"PET-ALICE","Alice")
        assert(member.deaths == 0)
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"NPC-SAME-NAME","Alice",0,0,"NPC-PET-TEST","Trash")
        assert(not ARC.sessionParticipated["Alice-Realm"])
        ARC:EndRaidSession()
    end)
    units.party1,units.partypet1=nil,nil; ARC_DB.sessions={}
end)

test("rejoining and reconnecting never turn absent time into trash inactivity", function()
    menuStart(); units.party1=alice; alice.online=true
    withGlobals({IsInGroup=function() return true end,GetNumGroupMembers=function() return 2 end}, function()
        assert(ARC:StartRaidSession())
        local member=ARC.activeSession.members["Alice-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC-OFFLINE","Trash") end
        local function advance(seconds)
            while seconds > 5 do now=now+5; hit(); seconds=seconds-5 end
            now=now+seconds; hit(); ARC:TickTrashInactivity()
        end
        hit(); advance(4)
        alice.online=false; ARC:UpdateSessionRoster()
        advance(20)
        alice.online=true; ARC:UpdateSessionRoster()
        advance(4)
        assert(member.trashInactiveSeconds == 0)
        advance(1); assert(member.trashInactiveSeconds == 5)
        units.party1=nil; ARC:UpdateSessionRoster()
        advance(20)
        units.party1=alice; ARC:UpdateSessionRoster()
        advance(4); assert(member.trashInactiveSeconds == 5)
        advance(1); assert(member.trashInactiveSeconds == 10)
        assert(member.trashEligibleSeconds == 14)
        ARC:EndRaidSession()
    end)
    units.party1=nil; alice.online=true; ARC_DB.sessions={}
end)

test("restored encounters recover from a missed end without inventing a kill", function()
    menuStart()
    local running=true
    withGlobals({IsInGroup=function() return true end,IsInInstance=function() return true,"raid" end,
        IsEncounterInProgress=function() return running end,
        GetInstanceInfo=function() return "Test raid","raid",3,nil,nil,nil,nil,123 end}, function()
        ARC:StartRaidSession(); ARC:SessionEncounterStart(715,"Boss",3,10)
        local pull=ARC.currentEncounter
        ARC.activeSession.lastUpdatedAt=time(); ARC:InitSessionTracker()
        running=false; ARC:CheckRestoredEncounter(); now=now+5.9; ARC:CheckRestoredEncounter()
        assert(ARC.currentEncounter == pull)
        now=now+0.2; ARC:CheckRestoredEncounter()
        assert(not ARC.currentEncounter and pull.interrupted and not pull.success and not pull.reset)
        ARC:StartTrashCombat("NPC-AFTER-RELOAD"); assert(ARC.trashCombatStartedAt)
        ARC:EndRaidSession()
    end)
    ARC_DB.sessions={}
end)

test("boss history cap cannot make a boss fight become trash", function()
    menuStart()
    withGlobals({IsInGroup=function() return true end}, function()
        ARC:StartRaidSession()
        for i=1,200 do ARC.activeSession.pulls[i]={encounterID=i,endedAt=time(),startedAt=time(),deaths={}} end
        ARC:SessionEncounterStart(900,"Extra pull",3,10)
        assert(#ARC.activeSession.pulls == 200 and ARC.currentEncounter.unrecorded)
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC-CAP","Boss")
        assert(not ARC.trashCombatStartedAt)
        ARC:SessionEncounterEnd(900,"Extra pull",3,10,0)
        assert(not ARC.currentEncounter and #ARC.activeSession.pulls == 200)
        ARC:EndRaidSession()
    end)
    ARC_DB.sessions={}
end)

test("loot retries delayed variant data then caches the resolved tooltip", function()
    local calls=0
    local line=object("FontString"); line:SetText("")
    withGlobals({GetItemInfo=function(link) calls=calls+1; return "Loot",link,4,566,90,"Armor","Cloth",1,"INVTYPE_HEAD","icon" end,
        ARCSessionLootScanTooltipTextLeft1=line}, function()
        local entry={itemLink="|cffa335ee|Hitem:1001:0|h[Loot]|h|r"}
        local session={loot={entry}}
        ARC:ResolveSessionLoot(session); assert(calls == 1 and entry.variantPending)
        now=now+4.9; ARC:ResolveSessionLoot(session); assert(calls == 1)
        line:SetText("Heroic Warforged"); now=now+0.2; ARC:ResolveSessionLoot(session)
        assert(calls == 2 and entry.forgedTag == "Warforged" and not entry.variantPending)
        now=now+20; ARC:ResolveSessionLoot(session); assert(calls == 2)
        entry.itemLink="|cffa335ee|Hitem:1002:0|h[Other loot]|h|r"
        line:SetText("Normal")
        ARC:ResolveSessionLoot(session)
        assert(calls == 3 and not entry.forgedTag and not entry.difficultyTag)
    end)
end)

test("multiline banner and summary reserve space above roster columns", function()
    menuStart(); ARC:Show()
    local verdict,setup=ARC.GetRaidReadinessVerdict,ARC.GetRaidSetupStatus
    ARC.GetRaidReadinessVerdict=function() return "READY\nSECOND\nTHIRD\nFOURTH", "good" end
    ARC.GetRaidSetupStatus=function() return "OK\nLINE", "good" end
    local f=ARC.frame
    local entry=ARC:GetDisplayEntry(f.rows[1].fullName)
    entry.auraDataAvailable=true; entry.food,entry.flask=false,false
    f.signals.food.label.GetStringWidth=function() return 500 end
    f.signals.flask.label.GetStringWidth=function() return 500 end
    ARC:Render()
    assert(f.raidBanner.height>48 and f.summary.height>=48)
    local headerY=-f.header.points[1][3]
    assert(headerY>44+f.raidBanner.height+f.summary.height)
    ARC.GetRaidReadinessVerdict,ARC.GetRaidSetupStatus=verdict,setup
    f.signals.food.label.GetStringWidth=nil
    f.signals.flask.label.GetStringWidth=nil
    ARC:Render(); ARC:Hide()
end)

test("full packs split into direct, passive-only and missed in table, tooltip and export", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        assert(ARC:StartRaidSession())
        local session=ARC.activeSession
        local member=session.members["Alice-Realm"]
        local function event(kind, guid, id)
            ARC:SessionCombatLog(now,kind,false,guid,guid,0,0,"NPC","Trash",0,0,id)
        end
        local function pack(kind, alsoDirect)
            event("SPELL_DAMAGE","SELF")
            for i=1,3 do
                now=now+5; event("SPELL_DAMAGE","SELF")
                if kind then event(kind,"A",kind=="RANGE_DAMAGE" and 75 or 123) end
                if alsoDirect then event("SPELL_INTERRUPT","A") end
            end
            ARC:EndTrashCombat(); ARC:EndTrashCombat()
        end
        pack(nil); pack("SWING_DAMAGE"); pack("SPELL_PERIODIC_DAMAGE")
        pack("SPELL_PERIODIC_HEAL"); pack("RANGE_DAMAGE"); pack("SWING_DAMAGE",true)
        pack("SPELL_CAST_SUCCESS"); pack("SPELL_HEAL")
        assert(member.trashPacks==8 and member.trashDirect==3 and member.trashPassive==4 and member.trashMissed==1)
        assert(ARC:EndRaidSession())
        local report=ARC:GetSessionReportText(session)
        assert(report:find("Missed packs: 1/8 | Direct: 3 | Passive only: 4",1,true))
        assert(report:find("Eligible trash time: 2m 00s | Longest trash idle: 15s",1,true))
        ARC:ShowSessionReport()
        local frame=ARC.sessionFrame
        frame.tabs.players.scripts.OnClick()
        frame.playersHeader.buttons[5].scripts.OnClick()
        local row=frame.playerRows[1]
        assert(row.member==member and row.cells[5]:GetText()=="1/8")
        assert(row.cells[5].textColor[3]==0.25)
        member.trashPacks=2; ARC:RefreshSessionReport()
        assert(row.cells[5]:GetText()=="1/2" and row.cells[5].textColor[3]==1)
        member.trashPacks=8; ARC:RefreshSessionReport()
        row.idleHover.scripts.OnEnter(row.idleHover)
        assert(table.concat(GameTooltip.tooltipLines," "):find("Direct: 3 | Passive only: 4",1,true))
        for _,language in ipairs({"skSK","csCZ","enGB"}) do
            assert(ARC:SetLanguage(language))
            assert(ARC:GetSessionReportText(session):find(ARC:Text("Missed packs: %d/%d",1,8),1,true))
        end
        member.trashPacks=nil
        ARC:RefreshSessionReport()
        assert(row.cells[5]:GetText()=="-" or frame.playerRows[2].cells[5]:GetText()=="-")
        frame:Hide()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("missed packs exclude partial attendance, short fights, deaths and recovery", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        assert(ARC:StartRaidSession())
        local m=ARC.activeSession.members["Alice-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        local function fight(n)
            for i=1,n do now=now+5; hit(); ARC:TickTrashInactivity() end
            ARC:EndTrashCombat()
        end
        hit(); now=now+4; hit(); ARC:EndTrashCombat()
        hit(); alice.online=false; ARC:UpdateSessionRoster()
        alice.online=true; ARC:UpdateSessionRoster(); fight(4)
        units.party1=nil; ARC:UpdateSessionRoster(); hit()
        units.party1=alice; ARC:UpdateSessionRoster(); fight(4)
        hit(); alice.dead=true; ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
        fight(3)
        alice.dead=false; ARC:UpdateSessionRoster(); hit(); fight(10)
        assert(not m.trashPacks and not m.trashMissed)
        hit(); fight(3); assert(m.trashPacks==1 and m.trashMissed==1)
        hit()
        for i=1,4 do now=now+5; hit() end
        ARC:EndRaidSession()
        assert(m.trashPacks==1, "Stopping a session mid-fight cannot create a missed pack")
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("two ARC views reconcile delayed witness activity without relaying or reviving expired packs", function()
    menuStart()
    local sent, original, start = {}, units.player, now
    units.raid1,units.raid2,units.raid3=original,alice,bob
    withGlobals({IsInRaid=function() return true end,IsInGroup=function() return true end,
        GetNumGroupMembers=function() return 3 end, SendAddonMessage=function(prefix,msg,channel)
            assert(prefix=="ARCT1" and channel=="RAID" and #msg<=255)
            sent[#sent+1]=msg
        end},function()
        local function hit(id)
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,id,id,0,0,"NPC","Trash")
        end
        local function receive(msg,sender,channel)
            ARCEventFrame.scripts.OnEvent(ARCEventFrame,"CHAT_MSG_ADDON","ARCT1",msg,channel or "RAID",sender or "Bob-Realm")
        end
        -- Bob can see Alice's action at 14s. The other recorder cannot.
        units.player=bob
        assert(ARC:StartRaidSession())
        ARC.activeSession.trashSettings.joinGrace=15 -- supported user preference
        hit("SELF")
        for i=1,3 do now=start+i*4; hit("SELF") end
        now=start+14; hit("A")
        now=start+16; hit("SELF"); ARC:TickTrashInactivity()
        assert(#sent==1)
        local packet=sent[1]
        ARC:EndRaidSession()
        units.player=original; units.raid1,units.raid3=bob,original
        now=start; assert(ARC:StartRaidSession())
        ARC.activeSession.trashSettings.joinGrace=15
        hit("SELF")
        for i=1,4 do now=start+i*4; hit("SELF") end
        ARC:TickTrashInactivity()
        local m=ARC.activeSession.members["Alice-Realm"]
        assert(m.trashInactiveSeconds==16)
        receive(packet,"Stranger"); receive(packet,"Bob","GUILD"); receive(packet,"Me")
        receive((packet:gsub("NPC","OTHER"))); receive(packet:sub(1,-2).."x")
        receive(packet:sub(1,-3).."99"); receive(packet..string.rep("0",256))
        receive((packet:gsub("^%d+",tostring(time()-6))))
        receive((packet:gsub("NPC%^%d+","NPC^999999")))
        assert(m.trashInactiveSeconds==16 and not ARC.sessionParticipated["Alice-Realm"])
        receive(packet)
        assert(m.trashInactiveSeconds==0 and m.trashLongestInactiveSeconds==0 and m.trashEligibleSeconds==16)
        now=start+18; receive(packet,"Bob"); ARC:TickTrashInactivity()
        assert(ARC.sessionActivity["Alice-Realm"]==start+14 and #sent==2)
        assert(ARC.trashLastEvidence==start+16)
        now=start+21; hit("SELF"); ARC:TickTrashInactivity()
        assert(m.trashInactiveSeconds==7 and m.trashEligibleSeconds==21)
        now=start+27; receive((packet:gsub("^%d+",tostring(time())))); ARC:TickTrashInactivity()
        assert(not ARC.trashCombatStartedAt and m.trashDirect==1 and m.trashPacks==1)
        receive(packet); assert(not ARC.trashCombatStartedAt)
        ARC:EndRaidSession()
    end)
    units.raid1,units.raid2,units.raid3=nil,nil,nil; ARC_DB.sessions={}
end)

test("full roster sends at most one bounded snapshot every two seconds and skips unchanged samples", function()
    menuStart()
    local sent={}
    for i=1,40 do
        units["raid"..i]={guid=string.format("0x%016x",i),name="Member"..i,online=true,visible=true}
    end
    withGlobals({IsInRaid=function() return true end,IsInGroup=function() return true end,
        GetNumGroupMembers=function() return 40 end, SendAddonMessage=function(prefix,msg,channel)
            assert(prefix=="ARCT1" and channel=="RAID" and #msg<=255)
            sent[#sent+1]=msg
        end},function()
        assert(ARC:StartRaidSession())
        local function burst()
            for i=1,40 do
                local u=units["raid"..i]
                ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,u.guid,u.name,0,0,"0xF123456789012345","Mob")
            end
        end
        burst(); now=now+1; burst(); ARC:TickTrashInactivity(); assert(#sent==0)
        now=now+1; burst(); ARC:TickTrashInactivity(); ARC:TickTrashInactivity()
        assert(#sent==1 and sent[1]:sub(-160)==string.rep("00--",40))
        now=now+2; ARC:TickTrashInactivity(); assert(#sent==1)
        now=now+1; burst(); ARC:TickTrashInactivity(); assert(#sent==1)
        now=now+1; ARC:TickTrashInactivity(); assert(#sent==2)
        ARC:EndRaidSession()
    end)
    for i=1,40 do units["raid"..i]=nil end
    ARC_DB.sessions={}
end)

test("random pack timing matches an independent gap calculation", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        assert(ARC:StartRaidSession())
        local m=ARC.activeSession.members["Alice-Realm"]
        local expected,total,longest,seed=0,0,0,54321
        local function roll(n)
            seed=(seed*16807.0)%2147483647
            return math.floor(seed/2147483647*n)+1
        end
        for n=1,1000 do
            local span,start=roll(180),now
            local last,nextHit,limit=0,0,5
            local function gap(t)
                local d=t-last
                if d>=limit then expected=expected+d; longest=math.max(longest,d) end
                last,limit=t,7
            end
            for t=0,span do
                now=start+t
                if t==nextHit or t==span then
                    ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash")
                    nextHit=t+roll(5)
                end
                if roll(9)==1 then ARC:SessionCombatLog(now,"SPELL_HEAL",false,"A","Alice",0,0,"SELF","Me"); gap(t) end
                if roll(4)==1 then ARC:TickTrashInactivity() end
            end
            gap(span); if span>=5 then total=total+span end
            now=now+7; ARC:TickTrashInactivity()
            assert(math.abs(m.trashInactiveSeconds-expected)<0.001,"idle mismatch at pack "..n)
            assert(math.abs(m.trashEligibleSeconds-total)<0.001)
            assert(math.abs(m.trashLongestInactiveSeconds-longest)<0.001)
        end
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("schema 3 migrates only the old join default once and preserves saved policies", function()
    local saved = ARC_DB
    local active = { trashSettings={joinGrace=15,activeGap=7,reviveGrace=30} }
    ARC_DB = { schemaVersion=2, trashSettings={joinGrace="15",activeGap=9,reviveGrace=45}, activeSession=active }
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.schemaVersion==3 and ARC_DB.trashSettings.joinGrace==5)
    assert(ARC_DB.trashSettings.activeGap==9 and ARC_DB.trashSettings.reviveGrace==45)
    assert(active.trashSettings.joinGrace==15)
    ARC_DB.trashSettings.joinGrace=15
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.trashSettings.joinGrace==15, "A new preference for 15 must survive reload")
    ARC_DB={schemaVersion=2,trashSettings={joinGrace=8}}
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.trashSettings.joinGrace==8)
    ARC_DB={}
    ARC.Internal.ARC_InitDB()
    assert(ARC_DB.trashSettings.joinGrace==5 and ARC_DB.trashSettings.activeGap==7 and ARC_DB.trashSettings.reviveGrace==30)
    ARC_DB=saved
end)

test("five seconds qualifies a whole pack and shorter fights add no personal time", function()
    menuStart(); units.party1=alice
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end },function()
        assert(ARC:StartRaidSession())
        local s=ARC.activeSession
        local m, leader=s.members["Alice-Realm"],s.members["Me-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        local function close()
            ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"NPC","Trash")
            now=now+1.1; ARC:TickTrashInactivity()
        end
        hit(); now=now+4.999; hit(); ARC:TickTrashInactivity()
        assert(m.trashEligibleSeconds==0 and leader.trashEligibleSeconds==0)
        close()
        assert(not m.trashPacks and m.trashInactiveSeconds==0 and leader.trashEligibleSeconds==0)
        hit(); now=now+5; hit(); ARC:TickTrashInactivity()
        assert(m.trashEligibleSeconds==5 and m.trashInactiveSeconds==5)
        close()
        assert(m.trashPacks==1 and m.trashMissed==1 and m.trashLongestInactiveSeconds==5)
        assert(leader.trashPacks==1 and leader.trashDirect==1 and leader.trashInactiveSeconds==0)
        hit(); now=now+4; hit(); now=now+7; ARC:TickTrashInactivity()
        assert(not ARC.trashCombatStartedAt and m.trashEligibleSeconds==5 and m.trashInactiveSeconds==5)
        assert(m.trashPacks==1 and m.trashLongestInactiveSeconds==5)
        -- A custom short active gap must not penalize the player who hit a short pack.
        s.trashSettings.activeGap=1
        hit(); now=now+3; hit(); close()
        assert(leader.trashInactiveSeconds==0 and leader.trashEligibleSeconds==5)
        assert(m.trashInactiveSeconds==5 and m.trashEligibleSeconds==5)
        assert(s.trashCombats==4, "Total hostile contact is separate from inactivity eligibility")
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("a death inside the join grace retains only the living interval on a qualifying pack",function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function()return true end, GetNumGroupMembers=function()return 2 end},function()
        assert(ARC:StartRaidSession())
        local m=ARC.activeSession.members["Alice-Realm"]
        local function hit(id) ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,id,id,0,0,"NPC","Trash") end
        hit("SELF"); now=now+3; hit("SELF"); alice.dead=true
        ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
        assert(m.trashEligibleSeconds==0)
        now=now+2; hit("SELF"); ARC:EndTrashCombat()
        assert(m.trashEligibleSeconds==3 and m.trashInactiveSeconds==0 and not m.trashPacks)
        ARC:EndRaidSession()
    end)
    alice.dead=false; units.party1=nil; ARC_DB.sessions={}
end)

test("self casts and same-name pets without GUID cannot hide a missed pack", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function()return true end, GetNumGroupMembers=function()return 2 end},function()
        ARC:StartRaidSession()
        local m=ARC.activeSession.members["Alice-Realm"]
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        hit()
        ARC:SessionCombatLog(now,"SPELL_CAST_SUCCESS",false,"A","Alice",0,0,"A","Alice",0,0,123,"Buff")
        ARC:SessionCombatLog(now,"SPELL_CAST_SUCCESS",false,nil,"Alice",0,0,"A","Alice",0,0,123,"Buff")
        ARC:SessionCombatLog(now,"SPELL_CAST_START",false,"A","Alice",0,0,nil,nil)
        ARC:SessionCombatLog(now,"SWING_DAMAGE",false,nil,"Alice",0x1112,0,"NPC","Trash")
        ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,nil,"Alice",0x811)
        now=now+5; hit(); ARC:EndTrashCombat()
        assert(m.deaths==0 and m.trashMissed==1 and m.trashInactiveSeconds==5)
        hit(); ARC:SessionCombatLog(now,"SPELL_CAST_SUCCESS",false,"A","Alice",0,0,"SELF","Me",0x514)
        now=now+5; hit(); ARC:EndTrashCombat()
        assert(m.trashDirect==1 and m.trashInactiveSeconds==5)
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("a delayed peer gets boundary tolerance while local gaps stay exact",function()
    menuStart(); units.party1=alice; units.party2=bob
    withGlobals({IsInGroup=function()return true end, GetNumGroupMembers=function()return 3 end,
        SendAddonMessage=function() end},function()
        assert(ARC:StartRaidSession())
        local m=ARC.activeSession.members["Alice-Realm"]
        local function hit(id) ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,id,id,0,0,"NPC","Trash") end
        local function run(gap,peer)
            hit("A"); now=now+4; hit("SELF"); ARC:TickTrashInactivity()
            now=now+gap-4; hit("SELF")
            if peer then
                local msg=table.concat({time(),"NPC",ARC.trashRoster.hash,"00----------"},"^")
                ARC:HandleTrashComm("Bob-Realm",msg,"PARTY")
                ARC:HandleTrashComm("Bob-Realm",msg,"PARTY")
            else hit("A") end
            now=now+2; hit("SELF"); ARC:EndTrashCombat()
        end
        run(7.25,true)
        assert(m.trashInactiveSeconds==0 and ARC.activeSession.sharedActivity)
        run(8,true); assert(m.trashInactiveSeconds==8)
        run(7,false); assert(m.trashInactiveSeconds==15 and m.trashLongestInactiveSeconds==8)
        ARC:EndRaidSession()
    end)
    units.party1, units.party2=nil,nil; ARC_DB.sessions={}
end)

test("ending a session while reading history preserves selection and cancels outdated confirmations", function()
    menuStart()
    local inside, popup=true
    withGlobals({ IsInGroup=function() return true end, IsInInstance=function() return inside,inside and "raid" or "none" end,
        GetInstanceInfo=function() return "Today",inside and "raid" or "none",5,nil,nil,nil,nil,123 end,
        StaticPopupDialogs={},StaticPopup_Show=function(_,label,_,target) popup=target end },function()
        local older={version=3,instance="Yesterday",startedAt=time()-1000,endedAt=time()-500,members={},pulls={},loot={}}
        ARC_DB.sessions={older}
        ARC_DB.autoSessions,ARC_DB.autoSessionSuppressedKey=true,nil
        ARC:UpdateAutoSession(); local today=assert(ARC.activeSession)
        local f=ARC.sessionFrame
        f.historyOffset=0; f.activeTab="players"
        ARC:ShowSessionReport(); f.previous.scripts.OnClick()
        assert(f.selectedSession==older)
        inside=false; ARC:UpdateAutoSession(); now=now+31; ARC:UpdateAutoSession()
        assert(not ARC.activeSession and f.selectedSession==older and f.summary:GetText():find("Yesterday",1,true))
        f.delete.scripts.OnClick()
        assert(popup==older and f.historyOffset==1)
        f.next.scripts.OnClick()
        assert(f.selectedSession==today and f.summary:GetText():find("Today",1,true))
        StaticPopupDialogs.ARC_DELETE_SESSION_REPORT.OnAccept(nil,popup)
        assert(#ARC_DB.sessions==2 and not ARC.pendingDeleteSession)
        f.delete.scripts.OnClick(); assert(popup==today)
        f:Hide(); StaticPopupDialogs.ARC_DELETE_SESSION_REPORT.OnAccept(nil,popup)
        assert(#ARC_DB.sessions==2)
    end)
    ARC_DB.sessions={}
end)

test("ordinary encounters survive brief API gaps and recover when a confirmed end event is lost", function()
    menuStart()
    local running=true
    withGlobals({IsInGroup=function() return true end,IsEncounterInProgress=function() return running end},function()
        ARC:StartRaidSession()
        local s=ARC.activeSession
        ARC:SessionEncounterStart(715,"Boss",5,10)
        local first=ARC.currentEncounter
        now=now+80
        assert(ARC:GetSessionReportText():find("Boss | IN PROGRESS | 1m 20s",1,true))
        running=false; ARC:CheckRestoredEncounter(); now=now+5
        running=nil; ARC:CheckRestoredEncounter(); now=now+9; ARC:CheckRestoredEncounter()
        assert(ARC.currentEncounter==first)
        running=false; ARC:CheckRestoredEncounter()
        now=now+6; ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame,1)
        assert(not ARC.currentEncounter and first.interrupted and not first.success and not first.reset)
        assert(first.duration==94)
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash")
        assert(ARC.trashCombatStartedAt)
        running=true; ARC:SessionEncounterStart(715,"Boss",5,10)
        now=now+30; ARC:SessionEncounterEnd(715,"Boss",5,10,1)
        assert(#s.pulls==2 and s.pulls[2].duration==30 and s.pulls[2].success)
        ARC:EndRaidSession()
    end)
    ARC_DB.sessions={}
end)

test("a short reconnect resumes, stale or different-character reports end at the last observation", function()
    menuStart()
    withGlobals({ IsInGroup=function() return true end, IsInInstance=function() return true,"raid" end,
        GetInstanceInfo=function() return "Raid","raid",5,nil,nil,nil,nil,123 end },function()
        ARC_DB.autoSessions,ARC_DB.autoSessionSuppressedKey=true,nil
        ARC:UpdateAutoSession()
        local s=assert(ARC.activeSession)
        local last=time()+60
        now=now+60; s.lastUpdatedAt=last; ARC:UpdateSessionRoster()
        now=now+90; ARC:InitSessionTracker()
        assert(ARC.activeSession==s)
        now=now+5; s.lastUpdatedAt=time(); ARC:UpdateSessionRoster()
        now=now+7*86400; ARC:InitSessionTracker()
        assert(not ARC.activeSession and s.endedAt==last+95 and ARC_DB.sessions[1]==s)
        assert(s.members["Me-Realm"].totalPresent==65)
        ARC:UpdateAutoSession(); local fresh=assert(ARC.activeSession)
        assert(fresh~=s and fresh.startedAt==time())
        fresh.ownerGUID="OtherCharacter"; now=now+5
        ARC:InitSessionTracker(); assert(not ARC.activeSession and fresh.endedAt==fresh.startedAt)
    end)
    ARC_DB.sessions={}
end)

test("damaged reports cannot prevent startup, overwrite valid history or evade expiry",function()
    menuStart()
    local saved=ARC_DB
    local healthy={startedAt=time()-30,endedAt=tostring(time()-2),members={},pulls={}}
    ARC_DB={sessions={{endedAt="2026"},{endedAt=time(),members="broken"},healthy},activeSession={version=3,startedAt=time()}}
    ARC.Internal.ARC_InitDB(); ARC:InitSessionTracker()
    assert(not ARC.activeSession and not ARC_DB.activeSession)
    assert(#ARC_DB.sessions==1 and ARC_DB.sessions[1]==healthy and healthy.endedAt==time()-2)
    assert(#ARC_DB.sessionRecovery==2)
    ARC:ShowSessionReport(); ARC.sessionFrame:Hide()
    now=now+15*86400; ARC:InitSessionTracker()
    assert(#ARC_DB.sessions==0 and #ARC_DB.sessionRecovery==0)
    ARC_DB=saved
end)

test("boss and loot rows collapse and only a visible requested export builds text", function()
    menuStart()
    withGlobals({IsInGroup=function() return true end},function()
        ARC:StartRaidSession()
        ARC:SessionEncounterStart(715,"Boss",5,10)
        local frame=ARC.sessionFrame
        frame.activeTab="bosses"; frame.historyOffset=0
        ARC:ShowSessionReport()
        local root=frame.bossRows[1]
        root.scripts.OnClick(root); assert(frame.bossRows[2].cells[3]:GetText()=="IN PROGRESS")
        now=now+12; ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame,1)
        assert(frame.bossRows[2].cells[4]:GetText()=="12s")
        root.scripts.OnClick(root); assert(not frame.expandedBoss and not frame.bossRows[2]:IsShown())
        ARC:SessionEncounterEnd(715,"Boss",5,10,1)
        local original,count=ARC.GetSessionReportText,0
        ARC.GetSessionReportText=function(...) count=count+1; return original(...) end
        local function loot()
            ARC:RecordSessionLoot("Me-Realm","|cffa335ee|Hitem:1012:0:0|h[Test]|h|r",1,nil,ARC.lastLootBoss,"chat")
        end
        frame:Hide()
        for i=1,12 do loot() end
        assert(count==0)
        ARC:ShowSessionReport(); frame.tabs.loot.scripts.OnClick()
        local player=frame.lootRows[1]; player.scripts.OnClick(player)
        assert(frame.lootRows[2]:IsShown() and frame.expandedLootPlayer=="Me-Realm")
        player.scripts.OnClick(player); assert(not frame.expandedLootPlayer and not frame.lootRows[2]:IsShown())
        assert(count==0)
        frame.tabs.export.scripts.OnClick(); assert(count==1)
        local copy=frame.text:GetText()
        loot(); now=now+2; ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame,1)
        assert(count==1 and frame.text:GetText()==copy)
        frame.refresh.scripts.OnClick(); assert(count==2 and frame.text:GetText()~=copy)
        ARC.GetSessionReportText=original
        frame:Hide(); frame.activeTab="players"; ARC:EndRaidSession()
    end)
    ARC_DB.sessions={}
end)

test("a missing inspect name is retried by GUID and self snapshots never use remote range", function()
    menuStart()
    local available=false
    local oldName=UnitFullName
    local function read(unit) if unit~="target" or available then return oldName(unit) end end
    withGlobals({ UnitFullName=read, UnitName=read },function()
        ARC:ShowPlayerCheck("target")
        local f=ARC.playerCheckFrame
        assert(not f.entry.fullName and contents(f):find("Loading name",1,true))
        units.target=bob; available=true; ARC:UpdatePlayerCheck(true)
        assert(not f.entry.fullName)
        units.target=alice; ARC:UpdatePlayerCheck(true)
        assert(f.entry.fullName=="Alice-Realm" and contents(f):find("Alice-Realm",1,true))
        f:Hide()
    end)
    withGlobals({CanInspect=function(unit) return unit~="player" end},function()
        ARC:ShowPlayerCheck("player"); now=now+1; ARC:UpdatePlayerCheck(true)
        assert(not ARC.playerCheckFrame.message:find("unavailable",1,true))
        ARC.playerCheckFrame:Hide()
    end)
end)

test("spec role validates meta gems independently of the chosen group role",function()
    menuStart()
    local class=units.player.class
    units.player.class="PRIEST"
    gearOverrides=cleanGear(); gearOverrides[1].gems={95345,76694}
    withGlobals({GetSpecializationInfo=function() return 257,"Holy",nil,"icon",nil,"HEALER" end,
        UnitGroupRolesAssigned=function() return "DAMAGER" end},function()
        ARC:ShowPlayerCheck("player")
        local e=ARC.playerCheckFrame.entry
        assert(e.specRole=="HEALER" and e.role=="DAMAGER" and #e.gear.badGems==0)
        ARC.playerCheckFrame:Hide()
    end)
    units.player.class=class; gearOverrides={}
end)

test("incomplete or string-valued quality cannot silently bypass enchant and buckle checks",function()
    menuStart()
    local orig=GetItemInfo
    local function scan()
        local x=cleanGear(); x[3].enchant=0; x[6]={gems={}}
        return policyScan(x)
    end
    local numeric=true
    withGlobals({GetItemInfo=function(link)
        local n,l,q,lv,r,t,st,max,eq=orig(link)
        return n,l,numeric and tostring(q) or nil,lv,r,t,st,max,eq
    end},function()
        local result=scan()
        assert(result.auditComplete and #result.missingEnchants==1 and result.missingGems==1)
        numeric=false
        result=scan()
        assert(not result.scanned and not result.auditComplete and result.validationPending)
    end)
    withGlobals({GetItemStats=function() return {} end},function()
        local result=policyScan(cleanGear())
        assert(not result.auditComplete and result.validationPending)
    end)
end)

test("second profession is read across an empty first slot and gear changes invalidate old verdicts",function()
    menuStart(); now=500 -- this fixture's consumables expire at 3700
    units.party1=bob; units.party2=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 3 end,
        GetProfessions=function() return nil,20 end,
        GetProfessionInfo=function() return "Enchanting","icon",600,600,0,0,333 end},function()
        local found,known,code=ARC:ReadSelfProfessions()
        assert(known and code=="333" and found[333])
        gearOverrides=cleanGear()
        ARC:RefreshRoster()
        local e=ARC.roster["Alice-Realm"]
        local function msg(ilvl,prof)
            ARC.Internal.HandleCommMessage("Alice-Realm","1.11.0^Alice-Realm^62^"..ilvl.."^100^100^R1^111111^xx^P1^0^?^?^p^-^?^F1^"..prof)
        end
        msg("500","-"); ARC:AnalyzeUnitGear("party2",e)
        local verified=e.gear
        msg("500","-"); assert(e.gear==verified and ARC:GetPlayerReadinessState(e)=="good")
        msg("437","-")
        assert(e.ilvl==437 and not e.gear and not e.lastGearScan and ARC:GetPlayerReadinessState(e)=="warn")
        ARC.QueueInspectCandidates(); assert(ARC.inspectQueue[1]=="party2")
        msg("500","-"); ARC:AnalyzeUnitGear("party2",e); assert(e.gear and not e.gearChanged)
        msg("500","333,755"); assert(not e.gear and ARC:GetPlayerReadinessState(e)=="warn")
        ARC:AnalyzeUnitGear("party2",e); assert(ARC:GetPlayerReadinessState(e)=="bad")
    end)
    units.party1,units.party2=nil,nil; wipe(ARC.inspectQueue)
end)

test("setup mismatch overrides a clean raid and nil connection matches offline",function()
    menuStart(); units.raid1=units.player; units.raid2=alice
    local saved=ARC_DB.raidSetup
    withGlobals({IsInRaid=function()return true end,IsInGroup=function()return true end,
        GetInstanceInfo=function()return "Test", "raid",3 end, GetNumGroupMembers=function()return 2 end},function()
        ARC_DB.raidSetup={enabled=true,difficulty=5,loot="any"}
        ARC:Show(); ARC.readyCheckActive=false
        for _,e in pairs(ARC.roster) do
            e.gear={scanned=true,issueCount=0,auditComplete=true}
            e.selfBuffs={checked=1,missing={},unknown={}}
            e.talents=ARC:DecodeTalents("111111","MAGE",90,"comm")
            e.food,e.flask,e.auraDataAvailable,e.ready=true,true,true,"ready"
        end
        ARC:Render(); local banner=ARC.frame.raidBanner.setup:GetText()..ARC.frame.raidBanner.label:GetText()
        assert(banner:find("MISMATCH",1,true) and not banner:find("READY TO PULL",1,true))
        assert(select(2,ARC:GetRaidReadinessVerdict())=="bad")
        ARC_DB.raidSetup.difficulty=3; assert(select(2,ARC:GetRaidReadinessVerdict())=="good")
        alice.online=nil; ARC:RefreshRosterStatus(); ARC:Render()
        assert(ARC.roster["Alice-Realm"].online==false and ARC.frame.rows[1].name:GetText():find("(off)",1,true))
        alice.online=true; ARC:Hide()
    end)
    ARC_DB.raidSetup=saved; units.raid1,units.raid2=nil,nil
end)

test("SK and CZ render full diagnostics, summary, progress and current aura information", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function()return true end,GetNumGroupMembers=function()return 2 end},function()
        ARC:Show()
        alice.visible=false; ARC:RefreshRosterStatus()
        for _,lang in ipairs({"skSK","csCZ"}) do
            ARC:SetLanguage(lang)
            assert(ARC.frame.views.overview:GetText():find(lang=="skSK" and "Prehľad raidu" or "Přehled raidu",1,true))
            assert(ARC.frame.hint:GetText():find("nedostupné",1,true))
            local hs=ARC:LocalizeDiagnostic("Healthstone: 3 remaining use(s), reported by ARC; cooldown not checked")
            assert(hs:find("3",1,true) and not hs:find("remaining",1,true))
            local armor=ARC:LocalizeDiagnostic("Wrong armor type (leather; expected cloth)")
            assert(not armor:find("expected",1,true) and armor:find("kožen",1,true))
            assert(ARC:Text("IN PROGRESS")~="IN PROGRESS")
        end
        ARC:SetLanguage("enGB"); local row=ARC.frame.rows[1]
        row.scripts.OnEnter(row)
        local tooltip=table.concat(GameTooltip.tooltipLines or {}, " ")
        assert(not tooltip:find("Well Fed",1,true) and not tooltip:find("Flask of the Warm Sun",1,true))
        row.scripts.OnLeave(row); alice.visible=true; ARC:Hide()
    end)
    units.party1=nil
end)

test("25-player aura bursts draw once, update peer rows and drop hidden background inspects", function()
    menuStart(); ARC:Hide()
    for i=1,25 do units["raid"..i]={name="Test"..i,guid="GUID-"..i,online=true,visible=true} end
    units.raid1=units.player
    local renders,classes,hs,auras=0,0,0,0
    local originalRender,originalStone,originalClass,originalAura=ARC.Render,ARC.GetHealthstoneStatus,UnitClass,UnitBuff
    ARC.Render=function(...) renders=renders+1; return originalRender(...) end
    ARC.GetHealthstoneStatus=function(...) hs=hs+1; return originalStone(...) end
    withGlobals({ IsInRaid=function()return true end,IsInGroup=function()return true end,
        GetNumGroupMembers=function()return 25 end,
        UnitClass=function(...)classes=classes+1; return originalClass(...) end,
        UnitBuff=function(...)auras=auras+1; return originalAura(...) end },function()
        ARC:Show()
        for _,e in pairs(ARC.roster) do
            e.gear={scanned=true,issueCount=0,auditComplete=true}
            e.selfBuffs={checked=1,missing={},unknown={}}
            e.talents=ARC:DecodeTalents("111111","MAGE",90,"comm")
            e.food,e.flask,e.auraDataAvailable,e.ready=true,true,true,"ready"
        end
        renders,classes,hs,auras=0,0,0,0
        ARC:Render(); assert(classes<=25 and renders==1 and hs==25)
        renders,classes,hs,auras=0,0,0,0
        local frame=ARCEventFrame
        for i=1,25 do
            frame.scripts.OnEvent(frame,"UNIT_AURA","raid"..i)
            frame.scripts.OnEvent(frame,"UNIT_AURA","raid"..i)
        end
        assert(renders==0 and auras==0)
        frame.scripts.OnUpdate(frame,0.016)
        assert(renders==1 and classes<=60 and hs==25 and auras==100)
        frame.scripts.OnEvent(frame,"CHAT_MSG_ADDON","ARC1","1.11.0^Test2-Realm^62^510^80^42","RAID","Test2-Realm")
        frame.scripts.OnUpdate(frame,0.016)
        local found=false
        for _,row in ipairs(ARC.frame.rows) do
            if row.fullName=="Test2-Realm" then found=true; assert(row.dur:GetText()=="42%") end
        end
        assert(found and renders==2)
        local before=notifyCount
        ARC:Hide(); assert(#ARC.inspectQueue==0)
        for i=1,20 do now=now+1; frame.scripts.OnUpdate(frame,1) end
        assert(notifyCount==before)
        ARC:ShowPlayerCheck("target"); step(); assert(notifyCount==before+1)
        ARC.playerCheckFrame:Hide()
    end)
    ARC.Render,ARC.GetHealthstoneStatus=originalRender,originalStone
    for i=1,25 do units["raid"..i]=nil end
end)

test("healthstone snapshots track a warlock leaving and reconnecting",function()
    menuStart(); units.party1=alice; alice.class="WARLOCK"
    withGlobals({IsInGroup=function()return true end,GetNumGroupMembers=function()return 2 end},function()
        local e={unit="player",online=true,hasARC=true,preparation={healthstone="0",checkedAt=now}}
        assert(ARC:GetHealthstoneStatus(e,ARC:HealthstoneGroup())=="!0")
        alice.online=false; assert(ARC:GetHealthstoneStatus(e,ARC:HealthstoneGroup())=="-")
        alice.online=true; assert(ARC:GetHealthstoneStatus(e,ARC:HealthstoneGroup())=="!0")
        units.party1=nil; assert(ARC:GetHealthstoneStatus(e,ARC:HealthstoneGroup())=="-")
    end)
    alice.class=nil
end)

test("hidden solo trackers do no repeated aura, talent or durability scans",function()
    menuStart(); ARC:Hide(); ARC.selfDirty=true
    local count=0
    local function read() count=count+1 end
    withGlobals({UnitBuff=read,GetTalentInfo=read,GetInventoryItemDurability=read},function()
        for i=1,60 do now=now+1; ARCEventFrame.scripts.OnUpdate(ARCEventFrame,1) end
        assert(count==0)
    end)
end)

test("session restore waits for the character GUID before touching saved attendance",function()
    menuStart()
    local original=UnitGUID
    local ready=false
    withGlobals({ IsInGroup=function() return true end, IsInInstance=function() return true,"raid" end,
        UnitGUID=function(unit) if unit=="player" and not ready then return nil end return original(unit) end,
        GetInstanceInfo=function() return "Raid","raid",5,nil,nil,nil,nil,123 end },function()
        local old={startedAt=time()-100,lastUpdatedAt=time()-20,ownerGUID="Other",automatic=true,
            members={Other={name="Other",presentSince=time()-100,lastSeen=time()-20}},instanceID=123}
        ARC_DB.autoSessions,ARC_DB.sessions,ARC_DB.activeSession,ARC_DB.autoSessionSuppressedKey=true,{},old,nil
        ARC:InitSessionTracker()
        assert(ARC.resumePending and not ARC.activeSession and not ARC:StartRaidSession())
        now=now+3; ARC:UpdateAutoSession(); ARC:UpdateSessionRoster()
        assert(ARC_DB.activeSession==old and old.members.Other.presentSince and not old.members["Me-Realm"])
        ready=true; ARC:UpdateAutoSession()
        assert(not ARC.resumePending and ARC.activeSession~=old and ARC.activeSession.ownerGUID=="SELF")
        assert(ARC_DB.sessions[1]==old and old.endedAt==old.lastUpdatedAt)
        assert(old.members.Other.totalPresent==80 and not old.members["Me-Realm"])
        ARC:EndRaidSession("automatic")
    end)
    ARC_DB.sessions={}
end)

test("a missing raid ID does not split a session and a confirmed change does",function()
    menuStart()
    local map,name=123,"Raid"
    withGlobals({ IsInGroup=function() return true end, IsInInstance=function() return true,"raid" end,
        GetInstanceInfo=function() return name,"raid",5,nil,nil,nil,nil,map end },function()
        ARC_DB.autoSessions,ARC_DB.sessions,ARC_DB.autoSessionSuppressedKey=true,{},nil
        ARC:UpdateAutoSession()
        local old=assert(ARC.activeSession)
        map,name=nil,nil
        now=now+1; ARC:InitSessionTracker(); ARC:UpdateAutoSession()
        assert(ARC.activeSession==old and old.instanceID==123)
        map,name=0,"Raid"; ARC:UpdateAutoSession()
        assert(ARC.activeSession==old and old.instance=="Raid")
        map,name=124,"Another raid"
        now=now+1; ARC:UpdateAutoSession()
        assert(ARC.activeSession~=old and ARC.activeSession.instanceID==124 and ARC_DB.sessions[1]==old)
        ARC:EndRaidSession("automatic")
    end)
    ARC_DB.sessions={}
end)

test("settings show active and future timing independently after edits",function()
    menuStart()
    local original=ARC_DB.trashSettings
    ARC_DB.trashSettings={joinGrace=5,activeGap=7,reviveGrace=30}
    withGlobals({IsInGroup=function() return true end},function()
        assert(ARC:StartRaidSession())
        ARC.optionsPanel.refresh()
        ARCOptionsTrashjoinGrace:SetText("17")
        ARCOptionsTrashApply.scripts.OnClick()
        assert(ARC.optionsPanel.trashMessage:GetText():find("Current session: 5s / 7s / 30s. Next session: 17s / 7s / 30s.",1,true))
        for _,language in ipairs({"skSK","csCZ"}) do
            ARC:SetLanguage(language); ARC.optionsPanel.refresh()
            local message=ARC.optionsPanel.trashMessage:GetText()
            assert(message:find("5 s / 7 s / 30 s",1,true) and message:find("17 s / 7 s / 30 s",1,true))
        end
        ARC:SetLanguage("enGB"); ARC:EndRaidSession()
        assert(ARC:StartRaidSession() and ARC:GetTrashSettings().joinGrace==17)
        ARC:EndRaidSession()
    end)
    ARC_DB.trashSettings=original; ARC_DB.sessions={}; ARC.optionsPanel.refresh()
end)

test("late raid inspect cannot restore a verdict invalidated by a new peer report", function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        gearOverrides=cleanGear()
        ARC:RefreshRoster()
        local e=ARC.roster["Alice-Realm"]
        local function msg(level)
            ARC.Internal.HandleCommMessage("Alice-Realm","1.11.0^Alice-Realm^62^"..level.."^100^100")
        end
        msg("500")
        ARC.inspectNextAt, e.lastInspectAttempt, e.lastGearScan, e.gear=nil,nil,nil,nil
        ARC.QueueInspectCandidates(); ARC.TryNextInspect()
        assert(ARC.inspectRequest and ARC.inspectRequest.startedAt)
        msg("437"); ARC.OnInspectReady("A")
        assert(e.gearChanged and not e.gear and e.ilvl==437 and not ARC.inspectRequest)
        ARC.QueueInspectCandidates(); assert(#ARC.inspectQueue==0)
        now=now+13; msg("500"); ARC.QueueInspectCandidates(); ARC.TryNextInspect()
        msg("500"); ARC.OnInspectReady("A")
        assert(e.gear and e.gear.scanned and not e.gearChanged)
    end)
    units.party1=nil; ARC_DB.sessions={}; wipe(ARC.inspectQueue)
end)

test("two witnesses deduplicate one action and merge independently delayed samples in time order",function()
    menuStart()
    units.party1,units.party2,units.party3=alice,bob,{name="Carol",guid="C",online=true,visible=true}
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 4 end,
        SendAddonMessage=function() end},function()
        assert(ARC:StartRaidSession())
        local start=now
        local m=ARC.activeSession.members["Alice-Realm"]
        local function hit(t)
            now=start+t
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash")
            ARC:TickTrashInactivity()
        end
        local function receive(sender,age,stamp)
            local payload=string.format("%02d",age)..string.rep("-",14)
            local msg=table.concat({stamp or time(),"NPC",ARC.trashRoster.hash,payload},"^")
            ARC:HandleTrashComm(sender.."-Realm",msg,"PARTY")
        end
        hit(0); hit(5)
        assert(m.trashInactiveSeconds==5)
        hit(6); receive("Bob",13); receive("Carol",11)
        local w=ARC.sessionMemberState["Alice-Realm"].window
        assert(#w.times==1 and math.abs(w.times[1]-start-4.7)<0.001)
        assert(m.trashInactiveSeconds==0 and m.trashLongestInactiveSeconds==0)
        hit(8); receive("Bob",0); receive("Carol",15)
        assert(#w.times==3 and w.times[2]==start+6.5 and w.times[3]==start+8)
        hit(10); receive("Bob",0,time()-3)
        assert(ARC.sessionActivity["Alice-Realm"]==start+8)
        hit(15); ARC:EndTrashCombat()
        assert(m.trashPacks==1 and m.trashDirect==1 and not m.trashMissed)
        assert(m.trashInactiveSeconds==7 and m.trashEligibleSeconds==15 and m.trashLongestInactiveSeconds==7)
        ARC:EndRaidSession()
    end)
    units.party1,units.party2,units.party3=nil,nil,nil; ARC_DB.sessions={}
end)

test("boss death and ghost time survive a wipe without charging offline or recovery twice",function()
    menuStart(); units.party1=alice
    local ghost=false
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end,
        UnitIsDeadOrGhost=function(u) return units[u] and (units[u].dead or (u=="party1" and ghost)) end },function()
        alice.online,alice.dead=true,false
        assert(ARC:StartRaidSession())
        local session=ARC.activeSession
        local m=session.members["Alice-Realm"]
        local function event(which) ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,which,"party1") end
        local function die()
            alice.dead=true
            event("UNIT_HEALTH") -- some clients set flags before the combat log
            ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
            ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"A","Alice")
        end
        ARC:SessionEncounterStart(715,"Test Boss",5,10)
        die()
        now=now+4; ARC:SessionEncounterEnd(715,"Test Boss",5,10,0)
        alice.dead,ghost=false,true
        event("UNIT_FLAGS")
        now=now+11
        local row=ARC:GetSessionPlayerRows(session)[1]
        assert(row.member==m and row.values.dead==15 and row.values.deadBoss==15 and m.deaths==1)
        alice.online=false; event("UNIT_CONNECTION")
        now=now+8; alice.online=true; event("UNIT_CONNECTION")
        now=now+5; ghost=false; event("UNIT_HEALTH")
        assert(m.bossDeadSeconds==20 and m.offlineSeconds==8 and not m.deadSince)
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash")
        die()
        now=now+2; ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"NPC","Trash")
        now=now+6; ARC:TickTrashInactivity()
        alice.dead=false; event("UNIT_FLAGS")
        assert(m.trashDeadSeconds==8 and m.trashInactiveSeconds==0 and m.trashEligibleSeconds==0)
        die(); now=now+7; alice.dead=false; event("UNIT_FLAGS")
        assert(m.otherDeadSeconds==7 and m.deaths==3 and m.bossDeaths==1 and m.trashDeaths==1 and m.otherDeaths==1)
        ARC:EndRaidSession()
        local report=ARC:GetSessionReportText(session)
        assert(report:find("Time dead: 35s (boss 20s, trash 8s, other 7s)",1,true))
        ARC:ShowSessionReport()
        local f=ARC.sessionFrame
        f.playerSort="name"; f.playerSortDesc=false; f.tabs.players.scripts.OnClick()
        local r=f.playerRows[1]
        assert(r.cells[7]:GetText()=="3  0:35")
        r.deathHover.scripts.OnEnter(r.deathHover)
        assert(table.concat(GameTooltip.tooltipLines," "):find("Time dead: 35s",1,true))
        f:Hide()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("dead time excludes logout gaps and absence, never guesses a death on joining as a ghost",function()
    menuStart(); units.party1=alice; alice.dead=true
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        assert(ARC:StartRaidSession())
        local session=ARC.activeSession
        local m=session.members["Alice-Realm"]
        now=now+8; ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_LOGOUT")
        now=now+42; ARC:InitSessionTracker()
        assert(ARC.activeSession==session and m.otherDeadSeconds==8 and m.deaths==0)
        now=now+5; units.party1=nil; ARC:UpdateSessionRoster()
        assert(not m.deadSince and m.otherDeadSeconds==13)
        now=now+12; units.party1=alice; ARC:UpdateSessionRoster()
        now=now+3; ARC:EndRaidSession()
        assert(m.otherDeadSeconds==16 and m.deaths==0 and not m.deadSince)
        now=now+50
        assert(ARC:GetSessionPlayerRows(session)[1].values.dead==16)
    end)
    alice.dead=false; units.party1=nil; ARC_DB.sessions={}
end)

test("logout settles only confirmed trash time and never marks an interrupted pack as missed",function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        local function logout() ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_LOGOUT") end
        assert(ARC:StartRaidSession())
        local s=ARC.activeSession
        local m=s.members["Alice-Realm"]
        hit(); now=now+3; hit(); now=now+3; hit(); ARC:TickTrashInactivity()
        now=now+2; hit(); now=now+1; logout(); logout()
        assert(not ARC.trashCombatStartedAt and s.trashCombats==1 and s.trashCombatSeconds==8)
        assert(m.trashEligibleSeconds==8 and m.trashInactiveSeconds==8 and not m.trashPacks)
        now=now+4; ARC:InitSessionTracker()
        hit(); now=now+4; hit(); logout()
        assert(s.trashCombatSeconds==12 and m.trashEligibleSeconds==8 and not m.trashPacks)
        now=now+3; ARC:InitSessionTracker()
        hit(); now=now+5; ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,"NPC","Trash")
        logout() -- enemy died, but the normal end-of-pack tick has not run yet
        assert(s.trashCombats==3 and s.trashCombatSeconds==17)
        assert(m.trashEligibleSeconds==13 and m.trashInactiveSeconds==13 and m.trashMissed==1 and m.trashPacks==1)
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("repeated reloads preserve only the unexpired part of revival grace",function()
    menuStart(); units.party1=alice
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end},function()
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"NPC","Trash") end
        local function reload(delay)
            ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_LOGOUT")
            now=now+delay; ARC:InitSessionTracker()
        end
        local function revive()
            alice.dead=true; ARC:UpdateSessionRoster()
            now=now+2; alice.dead=false; ARC:UpdateSessionRoster()
        end
        assert(ARC:StartRaidSession())
        local m=ARC.activeSession.members["Alice-Realm"]
        revive(); now=now+3; reload(4)
        hit(); now=now+4; hit(); now=now+4; hit(); ARC:EndTrashCombat()
        assert(m.trashEligibleSeconds==0 and m.trashInactiveSeconds==0 and not m.trashPacks)
        now=now+2; reload(3) -- 20 seconds since revival, 10 seconds remaining
        hit(); for i=1,3 do now=now+4; hit() end
        now=now+5; hit(); ARC:EndTrashCombat()
        assert(m.trashEligibleSeconds==7 and m.trashInactiveSeconds==7 and not m.trashPacks)
        revive(); now=now+1; reload(31)
        hit(); now=now+5; hit(); ARC:EndTrashCombat()
        assert(m.trashEligibleSeconds==12 and m.trashInactiveSeconds==12 and m.trashMissed==1)
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("reloading during a runback retains recovery without extending attendance outside the raid",function()
    menuStart(); units.party1=alice
    local inside=true
    withGlobals({IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end,
        IsInInstance=function() return inside,inside and "raid" or "none" end,
        GetInstanceInfo=function() return "Raid",inside and "raid" or "none",5,nil,nil,nil,nil,123 end},function()
        ARC_DB.autoSessions,ARC_DB.autoSessionSuppressedKey=true,nil
        ARC:UpdateAutoSession()
        local session=assert(ARC.activeSession)
        local m=session.members["Me-Realm"]
        now=now+5; units.player.dead=true; inside=false
        ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_ENTERING_WORLD")
        now=now+8; units.player.dead=false
        ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_UNGHOST")
        ARCSessionEventFrame.scripts.OnUpdate(ARCSessionEventFrame,1)
        local observed=m.lastSeen
        assert(ARC.autoOutsideSince and m.otherDeadSeconds==8)
        now=now+3; ARCSessionEventFrame.scripts.OnEvent(ARCSessionEventFrame,"PLAYER_LOGOUT")
        assert(m.lastSeen==observed)
        now=now+6; inside=true; ARC.autoOutsideSince,ARC.autoOutsideRaid=nil,nil
        ARC:InitSessionTracker(); ARC:UpdateAutoSession()
        assert(ARC.activeSession==session and m.totalPresent==13)
        local function hit() ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"A","Alice",0,0,"NPC","Trash") end
        hit(); now=now+5; hit(); ARC:EndTrashCombat()
        assert(m.trashEligibleSeconds==0 and not m.trashPacks)
        ARC:EndRaidSession("automatic")
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

test("ready results count one failure per player, handle offline, no answer, swaps and cancelled checks",function()
    menuStart(); units.party1=alice; units.party2=bob
    local manual=ARC_DB.manualMode
    ARC_DB.manualMode=true; ARC:Hide()
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 3 end,
        GetReadyCheckStatus=function() return "waiting" end },function()
        assert(ARC:StartRaidSession())
        local s=ARC.activeSession
        local a,b,me=s.members["Alice-Realm"],s.members["Bob-Realm"],s.members["Me-Realm"]
        readyEvent("READY_CHECK","Me",30)
        readyEvent("READY_CHECK_CONFIRM","party1",false)
        readyEvent("READY_CHECK_CONFIRM","party1",false)
        readyEvent("READY_CHECK_CONFIRM","party2",true)
        readyEvent("READY_CHECK_FINISHED")
        readyEvent("READY_CHECK_FINISHED")
        assert(a.rcDeclined==1 and a.readyAttempts==1 and b.readyAttempts==1 and not b.rcNoReply and not me.rcNoReply)
        readyEvent("READY_CHECK","Me-Realm",30)
        readyEvent("READY_CHECK_FINISHED",true)
        assert(a.readyAttempts==1 and s.readyCheckCount==1)
        bob.online=false
        readyEvent("READY_CHECK","Me",30)
        readyEvent("READY_CHECK_CONFIRM","party2",false)
        readyEvent("READY_CHECK_FINISHED")
        assert(a.rcNoReply==1 and b.rcOffline==1 and not b.rcDeclined)
        alice.online=false; bob.online=true
        units.party1,units.party2=bob,alice
        readyEvent("READY_CHECK","Me",30)
        readyEvent("READY_CHECK_CONFIRM","party1",true)
        readyEvent("READY_CHECK_FINISHED")
        assert(a.rcOffline==1 and a.readyAttempts==3 and s.readyCheckCount==3)
        alice.online=true
        readyEvent("READY_CHECK","Me",30)
        units.party2=nil; ARC:UpdateSessionRoster()
        units.party2=alice; ARC:UpdateSessionRoster()
        readyEvent("READY_CHECK_FINISHED")
        assert(a.readyAttempts==3 and b.readyAttempts==4 and b.rcNoReply==1)
        assert(ARC:GetSessionReportText(s):find("Failed checks: 3/3 (declined 1, no reply 1, offline 1)",1,true))
        ARC:ShowSessionReport(); local f=ARC.sessionFrame; f.tabs.players.scripts.OnClick()
        local r=f.playerRows[1]
        assert(r.cells[8]:GetText()=="3/3")
        r.readyHover.scripts.OnEnter(r.readyHover)
        assert(table.concat(GameTooltip.tooltipLines," "):find("declined 1, no reply 1, offline 1",1,true))
        f:Hide(); ARC:EndRaidSession()
    end)
    ARC_DB.manualMode=manual; units.party1,units.party2=nil,nil; ARC_DB.sessions={}
end)

local function chatFixture()
    return { startedAt=time()-600, endedAt=time(), metricsStartedAt=time()-600,
        instance="Test Raid", pulls={}, loot={}, readyCheckCount=5, members={
            ["Alice-Realm"]={ name="Alice", deaths=3,bossDeaths=2,trashDeaths=1,otherDeaths=0,firstDeaths=1,
                bossDeadSeconds=25,trashDeadSeconds=70,offlineSeconds=3661,readyAttempts=5,rcOffline=1,rcDeclined=1,
                trashEligibleSeconds=100,trashInactiveSeconds=10,trashLongestInactiveSeconds=10,trashPacks=4,trashMissed=1,
                totalPresent=540,pulls=4 },
            ["Bob-Realm"]={name="Bob",totalPresent=600,readyAttempts=3}
        }}
end

local function largeChatFixture(n)
    local s=chatFixture()
    for i=1,n or 34 do
        local name=string.format("Raider%02d",i)
        s.members[name.."-Realm"]={name=name,offlineSeconds=i,totalPresent=60,readyAttempts=1}
    end
    return s
end

test("compact chat columns are selective, ordered, bounded and honest about historical data",function()
    local session=chatFixture()
    local fields={failed=true,idle=true}
    local lines=assert(ARC:GetSessionChatLines(session,fields))
    assert(#lines==1 and lines[1]=="[ARC] Test Raid (2) - TrashAFK RCfails: Alice 0:10 2/5, Bob - 0/3")
    lines=assert(ARC:GetSessionChatLines(session,{dead=true,deaths=true,split=true,offline=true},"name",true))
    assert(#lines==1 and lines[1]=="[ARC] Test Raid (2) - Deaths DeadTime Offline (B/T/O): " ..
        "Bob 0 0:00 0:00, Alice 3(2/1/0) 1:35(0:25/1:10/0:00) 1:01:01")
    assert(not ARC:GetSessionChatLines(session,{split=true}))
    assert(not ARC:GetSessionChatLines(nil,fields))
    local all={failed=true,idle=true,dead=true,offline=true,first=true,deaths=true,split=true,
        missed=true,idlePct=true,attendance=true,pulls=true,longest=true}
    for _,lang in ipairs({"skSK","csCZ","enGB"}) do
        assert(ARC:SetLanguage(lang))
        lines=assert(ARC:GetSessionChatLines(session,all))
        assert(lines[1]:find("Deaths DeadTime TrashAFK RCfails Offline Missed Att% Pulls First TrashAFK% Gap (B/T/O)",1,true))
        for _, line in ipairs(lines) do assert(#line<=255 and not line:find("[%c|]")) end
        assert(table.concat(lines):find("1/4 90% 4 1 10% 0:10",1,true))
    end
    session.metricsStartedAt=nil
    session.members["Alice-Other"]={name="Alice"}
    lines=assert(ARC:GetSessionChatLines(session,{dead=true,failed=true}))
    assert(lines[1]:find("Alice-Other - -, Alice-Realm - 2/5",1,true))
    for _,bad in ipairs({"Alice\nFake","|cffffffffHi",string.rep("č",130)}) do
        session.members["Alice-Realm"].name=bad
        assert(not ARC:GetSessionChatLines(session,fields))
    end
end)

test("manual chat sends exactly the preview, honors channel and recipient, never bursts after a stall",function()
    menuStart()
    local messages,backups={},{}
    withGlobals({ IsInGroup=function() return true end, IsInRaid=function() return true end, IsInGuild=function() return true end,
        SendAddonMessage=function(prefix,data,channel,name)
            backups[#backups+1]={prefix=prefix,data=data,channel=channel,recipient=name}
        end,
        SendChatMessage=function(line,channel,lang,name)
            messages[#messages+1]={line=line,channel=channel,recipient=name}
        end },function()
        local session=largeChatFixture()
        ARC_DB.sessions={session}
        ARC:ShowSessionReport(); local f=ARC.sessionFrame
        f.playerSort,f.playerSortDesc="name",false
        f.tabs.chat.scripts.OnClick()
        local p=f.chat
        assert(p:IsShown() and p.send.disabled and p.channel=="WHISPER" and #messages==0)
        assert(f.tabs.chat.skinned and p.recipient.skinned and p.send.skinned and p.checks.dead.skinned and ARCSessionChatScrollScrollBar.skinned)
        local function setField(key,checked)
            local cb=p.checks[key]; cb:SetChecked(checked); cb.scripts.OnClick(cb)
        end
        for key in pairs(p.checks) do setField(key,false) end
        assert(not p.lines and p.send.disabled)
        setField("offline",true)
        assert(ARC_CharDB.chatColumns.offline and not ARC_CharDB.chatColumns.dead)
        assert(#p.lines>=3 and p.preview:GetText()==table.concat(p.lines,"\n"))
        assert(p.lines[1]:find("Offline: Alice 1:01:01, Bob 0:00",1,true))
        p.recipient:SetText("Bad\nname"); p.recipient.scripts.OnTextChanged()
        p.send.scripts.OnClick()
        assert(not p.job and #messages==0)
        p.target.scripts.OnClick(); assert(p.recipient:GetText()=="Alice" and not p.send.disabled)
        p.recipient:SetText("Žaneta-Realm"); p.recipient.scripts.OnTextChanged()
        p.recipient.scripts.OnEnterPressed(p.recipient)
        assert(#messages==0)
        for _,channel in ipairs({"WHISPER","RAID","PARTY","INSTANCE_CHAT","GUILD","SAY"}) do
            local before,other=#messages,#backups
            p.channels[channel].scripts.OnClick()
            local lines=p.lines
            assert(#messages==before and not p.job)
            p.send.scripts.OnClick(); assert(#messages==before+1 and p.job)
            assert(p.track:IsShown() and p.fill:IsShown() and p.fill.width==math.floor(566/#lines))
            assert(p.checks.dead.disabled and p.channels.SAY.disabled)
            p.channels["GUILD"].scripts.OnClick()
            session.members["Alice-Realm"].offlineSeconds=1234
            ARC:RefreshSessionReport(nil,true)
            p.scripts.OnUpdate(p,0.5); assert(#messages==before+1)
            p.scripts.OnUpdate(p,5); assert(#messages==before+2)
            for i=3,#lines do p.scripts.OnUpdate(p,1) end
            assert(#messages==before+#lines and not p.job and not p.scripts.OnUpdate)
            assert(not p.track:IsShown() and not p.fill:IsShown())
            assert(#backups-other==(channel=="SAY" and 0 or #lines-1))
            for i=1,#lines do
                local message=messages[before+i]
                assert(message.line==lines[i] and message.channel==channel)
                assert(message.recipient==(channel=="WHISPER" and "Žaneta-Realm" or nil))
                if i>1 and channel~="SAY" then
                    local backup=backups[other+i-1]
                    assert(backup.prefix=="ARCR1" and backup.channel==channel and backup.recipient==message.recipient)
                    assert(#backup.data<=249 and backup.data==lines[i]:sub(7))
                end
            end
        end
        f.refresh.scripts.OnClick()
        assert(p.preview:GetText():find("Alice 20:34",1,true))
        f:Hide(); ARC_DB.sessions={}
    end)
end)

test("chat stops on cancellation, channel loss, API failure, navigation, empty history and close",function()
    menuStart()
    local n,grouped,guild=0,false,false
    withGlobals({
        IsInGroup=function(category) return not category and grouped end,
        IsInGuild=function() return guild end,
        SendChatMessage=function() n=n+1 end },function()
        ARC_DB.sessions={largeChatFixture(),largeChatFixture()}
        ARC:ShowSessionReport()
        local f=ARC.sessionFrame
        f.historyOffset=0; ARC:RefreshSessionReport(ARC:GetReportSession(0))
        f.tabs.chat.scripts.OnClick()
        local p=f.chat
        grouped=true
        p.channels.INSTANCE_CHAT.scripts.OnClick()
        p.send.scripts.OnClick()
        assert(p.send.disabled and not p.job and n==0)
        p.channels.GUILD.scripts.OnClick(); p.send.scripts.OnClick()
        assert(p.send.disabled and n==0)
        guild=true; p.scripts.OnEvent(p,"PLAYER_GUILD_UPDATE")
        p.send.scripts.OnClick(); assert(p.job and n==1)
        guild=false; p.scripts.OnUpdate(p,1); assert(not p.job and n==1)
        p.channels.PARTY.scripts.OnClick()
        p.send.scripts.OnClick(); p.send.scripts.OnClick()
        assert(not p.job and n==2)
        p.send.scripts.OnClick(); f.previous.scripts.OnClick()
        assert(n==3 and not p.job and p.session==ARC_DB.sessions[1])
        p.send.scripts.OnClick(); f.tabs.players.scripts.OnClick()
        assert(n==4 and not p.job)
        f.tabs.chat.scripts.OnClick()
        p.send.scripts.OnClick(); f:Hide(); assert(n==5 and not p.job)
        ARC:ShowSessionReport(); f.tabs.chat.scripts.OnClick()
        p.channels.SAY.scripts.OnClick()
        withGlobals({SendChatMessage=function() error("chat blocked") end},function()
            p.send.scripts.OnClick()
            assert(not p.job and p.status:GetText():find("Chat failed",1,true))
        end)
        ARC_DB.sessions={}; ARC:RefreshSessionReport()
        assert(not p.lines and p.send.disabled)
        p.send.scripts.OnClick(); assert(n==5)
        f:Hide()
    end)
end)

test("session chat handles a 25-member snapshot, saved choices and an in-flight zone change",function()
    menuStart()
    local session=chatFixture()
    session.members={}
    for i=1,25 do
        local name=string.format("Raider%02d",i)
        session.members[name.."-Realm"]={name=name,offlineSeconds=i,totalPresent=60,readyAttempts=1}
    end
    ARC_DB.sessions={session}
    local messages={}
    withGlobals({ IsInRaid=function()return true end,SendChatMessage=function(line,channel)
        assert(channel=="RAID"); messages[#messages+1]=line
    end },function()
        ARC:ShowSessionReport()
        local f=ARC.sessionFrame
        f.playerSort="name"; f.playerSortDesc=false
        f.tabs.chat.scripts.OnClick()
        local chat=f.chat
        chat.channels.RAID.scripts.OnClick()
        assert(chat.fields.offline and not chat.fields.dead and chat.checks.split.disabled)
        assert(chat.channels.RAID.indicator:IsShown() and not chat.channels.SAY.indicator:IsShown())
        assert(#chat.lines==2 and #messages==0)
        chat.send.scripts.OnClick()
        chat.scripts.OnUpdate(chat,1)
        assert(#messages==2 and messages[1]:find(" 1/2] ",1,true) and messages[2]:find(" 2/2] ",1,true))
        assert(messages[2]:find("Raider25 0:25",1,true) and not chat.job)
        chat.send.scripts.OnClick()
        chat.scripts.OnEvent(chat,"PLAYER_ENTERING_WORLD")
        assert(not chat.job and #messages==3)
        f:Hide()
    end)
    ARC_DB.sessions={}
end)

test("legacy session metrics stay unknown before upgrade and resume only at the first new observation",function()
    menuStart(); units.party1=alice
    withGlobals({ IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end },function()
        local start=time()-300
        local s={startedAt=start, lastUpdatedAt=time()-10, readyCheckCount=5, members={
            ["Past-Realm"]={name="Past",lastSeen=start,totalPresent=25,deaths=1,trashDeaths=1}
        }}
        ARC_DB.activeSession=s; ARC:InitSessionTracker()
        assert(s.metricsStartedAt==time())
        assert(ARC:GetSessionReportText(s):find("Death time and failed checks tracked since",1,true))
        local lines=ARC:GetSessionChatLines(s,{deaths=true,dead=true,failed=true})
        assert(lines[1]:find("Alice 0 0:00 -",1,true) and lines[1]:find("Past 1 - -",1,true))
        ARC:EndRaidSession()
    end)
    units.party1=nil; ARC_DB.sessions={}
end)

do
local function withReportFilters(fn)
    local registered,forwarded={},{}
    local function register(event,callback)
        registered[event]=registered[event] or {}
        table.insert(registered[event],callback)
    end
    local function dispatch(frame,event,msg,sender,...)
        local filter=assert(registered["CHAT_MSG_"..event])
        assert(#filter==1)
        return filter[1](frame,"CHAT_MSG_"..event,msg,sender,...)
    end
    withGlobals({
        ItemRefTooltip={SetHyperlink=function(self,link,...) forwarded[#forwarded+1]={self,link,...}; return "forwarded" end},
        ChatFrame_AddMessageEventFilter=register
    },function()
        ARC.reportLinksReady=nil
        ARC:InitReportLinks()
        ARC:InitReportLinks()
        fn(dispatch,forwarded)
        if ARC.sharedReportFrame then ARC.sharedReportFrame:Hide() end
        ARC.reportLinksReady=nil
    end)
end

local function reportLink(text)
    return assert(text:match("|H(arcreport:%d+%-%d+%-%d+)|h"))
end

test("one ordinary chat message becomes one clickable localized table on all supported routes",function()
    local lines=assert(ARC:GetSessionChatLines(chatFixture(),{idle=true,failed=true}))
    assert(#lines==1 and not lines[1]:find("|",1,true))
    local current=ARC_DB.sessions
    withReportFilters(function(filter,forwarded)
        assert(ItemRefTooltip:SetHyperlink("item:987",42)=="forwarded")
        assert(#forwarded==1 and forwarded[1][1]==ItemRefTooltip and forwarded[1][2]=="item:987" and forwarded[1][3]==42)
        assert(ARC:SetLanguage("skSK"))
        for _,event in ipairs({"RAID","RAID_LEADER","PARTY","PARTY_LEADER","GUILD","INSTANCE_CHAT",
                "INSTANCE_CHAT_LEADER","SAY","WHISPER","WHISPER_INFORM"}) do
            local skip,msg,author,language,unused,id=filter({},event,lines[1],"Raidlead","Common",nil,123)
            assert(skip==false and author=="Raidlead" and language=="Common" and unused==nil and id==123)
            assert(msg:find("Test Raid · Zobraziť report (2)",1,true) and not msg:find("Alice",1,true))
            assert(not ARC.sharedReportFrame or not ARC.sharedReportFrame:IsShown())
            ItemRefTooltip:SetHyperlink(reportLink(msg))
            local f=ARC.sharedReportFrame
            assert(f:IsShown() and f.arcSkinned and f.prev.skinned and ARCSharedReportScrollScrollBar.skinned)
            assert(f.report.rowCount==2 and f.report.total==1 and f.report.received==1)
            assert(f.headers[1].label:GetText()=="Hráč" and f.headers[2].label:GetText()==ARC:Text("Trash idle"))
            assert(f.headers[3].label:GetText()==ARC:Text("RC fails") and not f.headers[4]:IsShown() and not f.next:IsShown())
            assert(f.source:GetText()==(event=="WHISPER_INFORM" and "Pre hráča Raidlead" or "Od hráča Raidlead"))
            assert(f.rows[1].cells[1]:GetText()=="Alice" and f.rows[1].cells[3]:GetText()=="2/5")
            assert(f.rows[2].cells[2]:GetText()=="-")
            local sort=f.headers[2]
            sort.scripts.OnClick(sort); sort.scripts.OnClick(sort)
            assert(f.rows[2].cells[2]:GetText()=="-")
            assert(ARC_DB.sessions==current and #forwarded==1)
            f:Hide()
        end
        assert(ARC:SetLanguage("enGB"))
    end)
end)

test("parts match the visible sender and channel, tolerate reordering and refresh only the open snapshot",function()
    withReportFilters(function(filter)
        local lines=assert(ARC:GetSessionChatLines(largeChatFixture(),{offline=true}))
        local first,other,missed={},{},{}
        assert(#lines==3)
        local function incoming(sender,line,channel)
            ARCEventFrame.scripts.OnEvent(ARCEventFrame,"CHAT_MSG_ADDON","ARCR1",line:sub(7),channel,sender)
        end
        incoming("Alice",lines[2],"RAID")
        assert(filter(first,"RAID",lines[2],"Alice")==nil)
        local _,msg=filter(first,"RAID_LEADER",lines[1],"Alice-Realm")
        local _,again=filter(other,"RAID_LEADER",lines[1],"Alice-Realm")
        assert(reportLink(again)==reportLink(msg))
        ItemRefTooltip:SetHyperlink(reportLink(msg))
        local f=ARC.sharedReportFrame
        local report=f.report
        assert(f.status:GetText():find("Incomplete report",1,true) and report.received==1)
        assert(f.progressFill.width==math.floor(134/3))
        incoming("Alice-Other",lines[2],"RAID")
        incoming("Alice",lines[2],"GUILD")
        incoming("Alice",lines[2].."|Hbad", "RAID")
        incoming("Alice",lines[2]:gsub("Raider","Bad Name"), "RAID")
        incoming("Alice",lines[2]:gsub("2/3","2/4"), "RAID")
        assert(report.received==1)
        incoming("Alice",lines[3],"RAID")
        incoming("Alice",lines[3],"RAID")
        assert(report.received==2 and f.rows[report.rowCount].cells[1]:GetText()=="Raider34")
        assert(filter(first,"RAID",lines[3],"Alice")==true)
        assert(filter(other,"RAID",lines[3],"Alice")==true)
        assert(filter(missed,"RAID",lines[3],"Alice")==nil)
        assert(filter(first,"RAID",lines[3]:gsub("Raider34","Wrong"),"Alice")==nil)
        local changed=lines[2]:gsub("Raider","Changed")
        assert(filter(first,"RAID",changed,"Alice")==nil and report.received==2)
        assert(filter(first,"RAID",lines[2],"Alice")==true)
        assert(report.received==3 and report.rowCount==36 and f.status:GetText()=="36/36 players · 3/3 messages")
        assert(f.progressFill.width==134)
        assert(f.rows[3].cells[1]:GetText()=="Raider01" and f.rows[36].cells[1]:GetText()=="Raider34")
        local sort=f.headers[2]
        sort.scripts.OnClick(sort)
        assert(f.rows[1].cells[1]:GetText()=="Alice" and f.rows[2].cells[1]:GetText()=="Raider34")
        sort.scripts.OnClick(sort)
        assert(f.rows[1].cells[1]:GetText()=="Bob")
        local _,new=filter(first,"SAY",lines[1],"Alice")
        incoming("Alice",lines[2],"SAY")
        assert(f.report==report)
        ItemRefTooltip:SetHyperlink(reportLink(new))
        assert(f.report.received==1 and f.report~=report)
        for i=2,#lines do assert(filter(first,"SAY",lines[i],"Alice")) end
        assert(f.report.rowCount==36 and f.report.received==3)
    end)
end)

test("UTF-8 reports fit exactly 255 bytes and roll over without splitting player names",function()
    withReportFilters(function(filter)
        local s=largeChatFixture(12)
        s.members["Alice-Realm"].name="Žaneta"
        local fields={offline=true}
        local lines=assert(ARC:GetSessionChatLines(s,fields))
        assert(#lines==1 and #lines[1]<255)
        s.instance=s.instance..string.rep("x",255-#lines[1])
        lines=assert(ARC:GetSessionChatLines(s,fields))
        assert(#lines==1 and #lines[1]==255)
        local frame={}
        local _,single=filter(frame,"GUILD",lines[1],"Žaneta")
        ItemRefTooltip:SetHyperlink(reportLink(single))
        assert(ARC.sharedReportFrame.report.rowCount==14)
        s.instance=s.instance.."x"
        lines=assert(ARC:GetSessionChatLines(s,fields))
        assert(#lines==2 and #lines[1]<=255 and #lines[2]<=255 and lines[2]:find("Žaneta 1:01:01",1,true))
        local _,msg=filter(frame,"GUILD",lines[1],"Žaneta")
        assert(filter(frame,"GUILD",lines[2],"Žaneta"))
        ItemRefTooltip:SetHyperlink(reportLink(msg))
        assert(ARC.sharedReportFrame.rows[14].cells[1]:GetText()=="Žaneta")
    end)
end)

test("a short report uses only ordinary chat and a failed backup never interrupts the original destination",function()
    local sent,attempts={},0
    withGlobals({
        IsInGuild=function() return true end,
        SendChatMessage=function(line,route) sent[#sent+1]={line,route} end,
        SendAddonMessage=function() attempts=attempts+1; error("unsupported addon channel") end,
    },function()
        ARC_DB.sessions={chatFixture()}
        ARC:ShowSessionReport()
        local f=ARC.sessionFrame
        f.tabs.chat.scripts.OnClick()
        local p=f.chat
        p.channels.GUILD.scripts.OnClick()
        p.send.scripts.OnClick()
        assert(#sent==1 and sent[1][1]==p.lines[1] and attempts==0 and not p.job)
        ARC_DB.sessions={largeChatFixture()}
        ARC:RefreshSessionReport(ARC_DB.sessions[1])
        local lines=p.lines
        p.send.scripts.OnClick()
        for i=2,#lines do p.scripts.OnUpdate(p,1) end
        assert(attempts==#lines-1 and #sent==#lines+1 and not p.job)
        for i,line in ipairs(lines) do assert(sent[i+1][1]==line and sent[i+1][2]=="GUILD") end
        f:Hide()
        ARC_DB.sessions={}
    end)
end)

test("full shared reports page across columns, keep the player and translate without mutating data",function()
    withReportFilters(function(filter)
        local all={}
        for _,col in ipairs(ARC.Internal.ReportColumns) do all[col[1]]=true end
        local session=largeChatFixture(38)
        session.instance="Siege of Orgrimmar"
        for _,m in pairs(session.members) do
            if m.name:find("Raider") then m.deaths,m.bossDeaths,m.bossDeadSeconds=1,1,25 end
        end
        local lines=assert(ARC:GetSessionChatLines(session,all))
        assert(#lines>=10)
        local frame={}
        local _,msg=filter(frame,"WHISPER",lines[1],"Tester")
        ItemRefTooltip:SetHyperlink(reportLink(msg))
        local f=ARC.sharedReportFrame
        assert(f.page==1 and f.prev.disabled and f.next:IsShown())
        f.next.scripts.OnClick()
        f.scroll:SetVerticalScroll(7)
        for i=2,#lines do
            assert(#lines[i]<=255 and lines[i]:find(" "..i.."/"..#lines.."] ",1,true))
            assert(filter(frame,"WHISPER",lines[i],"Tester"))
        end
        assert(f.page==2 and f.next.disabled and not f.prev.disabled and f.scroll.scrollOffset==7)
        local row=f.rows[1]
        row.scripts.OnEnter(row)
        assert(row.highlight:IsShown() and GameTooltip:IsOwned(row) and #GameTooltip.tooltipLines==#f.report.columns+2)
        row.scripts.OnLeave(row)
        assert(not GameTooltip:IsShown() and not row.highlight:IsShown())
        assert(f.report.rowCount==40 and f.rows[1].cells[1]:GetText()=="Alice")
        assert(f.rows[1].cells[2]:GetText()=="90%" and f.rows[1].cells[6]:GetText()=="0:10")
        assert(not f.headers[7]:IsShown() and f.rows[1].cells[7]:GetText()=="")
        f.prev.scripts.OnClick()
        assert(f.rows[1].cells[2]:GetText()=="3\n(2/1/0)" and f.rows[1].cells[3]:GetText()=="1:35\n(0:25/1:10/0:00)")
        assert(ARC:SetLanguage("csCZ"))
        assert(f.legend:GetText()=="(boss/trash/jiné)" and f.headers[3].label:GetText()=="Čas po smrti")
        assert(ARC:SetLanguage("enGB"))
        assert(f.headers[3].label:GetText()=="Time dead" and f.report.parts[1][1].cells[2]=="3(2/1/0)")
    end)
end)

test("unknown and malformed chat stays readable and stale links never open a different report",function()
    withReportFilters(function(filter)
        local frame={}
        for _,text in ipairs({"hello", "[ARC] hello", "[ARC] X (2) - Deaths: Alice 1",
                "[ARC] X (1) - Bad: Alice 1","[ARC] X (1) - Offline: Alice 0:80",
                "[ARC] X (1) - RCfails: Alice 5/1","[ARC] X (1) - Offline: |Hbad 0:00",
                "[ARC #123ABC 2/4] Fake 1","[ARC #123ABC 0/1] X (1) - Deaths: Alice 1",
                "[ARC] X (1) - Deaths: Eve 1\n","[ARC] "..string.rep("x",250)}) do
            assert(filter(frame,"GUILD",text,"Test")==nil)
        end
        local first
        for i=1,25 do
            local _,msg=filter(frame,"GUILD","[ARC] X (1) - Deaths: Eve "..i,"Test")
            first=first or reportLink(msg)
        end
        local warning
        withGlobals({print=function(msg) warning=msg end},function() ItemRefTooltip:SetHyperlink(first) end)
        assert(warning:find("expired",1,true) and not ARC.sharedReportFrame:IsShown())
        local lines=ARC:GetSessionChatLines(largeChatFixture(),{offline=true})
        local _,text=filter(frame,"PARTY",lines[1],"Old")
        local prev=now
        now=now+301
        assert(filter(frame,"PARTY",lines[2],"Old")==nil)
        ItemRefTooltip:SetHyperlink(reportLink(text))
        assert(ARC.sharedReportFrame.report.received==1)
        now=prev
    end)
end)
end

do
local function rosterPreview(n,run)
    menuStart()
    ARC:Hide()
    local saved={}
    for i=1,n do
        local unit="raid"..i
        saved[unit]=units[unit]
        units[unit]={name=string.format("Preview%02d",i),guid="VIEW"..i,online=true,visible=true}
    end
    local oldActive,oldFinished=ARC.readyCheckActive,ARC.readyCheckFinished
    ARC.readyCheckActive,ARC.readyCheckFinished=false,false
    withGlobals({
        IsInRaid=function()return true end,IsInGroup=function()return true end,
        GetNumGroupMembers=function()return n end,GetScreenHeight=function()return 768 end,
        GetInstanceInfo=function()return "Siege of Orgrimmar","raid",5 end,
    },function()
        ARC:SetRosterView("overview")
        ARC:Show()
        local members={}
        for i,name in ipairs(ARC.order) do
            local e=ARC.roster[name]
            e.gear={scanned=true,issueCount=0,auditComplete=true}
            e.talents=ARC:DecodeTalents("111111","MAGE",90,"comm")
            e.selfBuffs={checked=1,missing={},unknown={}}
            e.online,e.auraDataAvailable,e.inspectable,e.ready=true,true,true,"ready"
            e.flask,e.food,e.flaskExpiresAt,e.foodExpiresAt=true,true,now+600,now+600
            e.specIcon="Interface\\Icons\\Spell_Fire_FireBolt02"
            e.crit,e.critName,e.critIcon=true,"Arcane Brilliance","Interface\\Icons\\Spell_Holy_MagicalSentry"
            e.critSource=ARC.order[1]
            members[i]=e
        end
        ARC:Render()
        run(ARC.frame,members)
        ARC:SetRosterView("overview")
        ARC:Hide()
        assert(not ARC.frame.selectedName and not ARC.frame.checks and ARC.frame.rosterScroll:GetVerticalScroll()==0)
    end)
    for i=1,n do units["raid"..i]=saved["raid"..i] end
    ARC.readyCheckActive,ARC.readyCheckFinished=oldActive,oldFinished
    wipe(ARC.roster)
end

test("view switch keeps the same WoW artwork, player selection, scroll and ready-check state without network work",function()
    rosterPreview(25,function(f,m)
        local entry=m[12]
        entry.flask=false
        entry.foodExpiresAt=now+134
        entry.foodIcon="Interface\\Icons\\INV_Misc_Food_100_HardCheese"
        ARC.readyCheckActive=true
        m[3].ready="waiting"
        m[7].ready="notready"
        ARC:Render()
        assert(f.title:GetText():find("Siege of Orgrimmar",1,true))
        assert(f.response:GetText():find("23/25") and f.answers:GetText():find("Waiting: 1",1,true))
        assert(f.checks[entry.fullName].state=="bad" and entry.ready=="ready")
        local row=f.rows[12]
        assert(row.passes.gear:IsShown() and not row.gear:IsShown())
        assert(row.passes.tal:IsShown() and row.stripe:IsShown())
        assert(row.flask.texture[1]=="Interface\\RaidFrame\\ReadyCheck-NotReady" and row.food.texture[1]==entry.foodIcon)
        row.scripts.OnMouseUp(row,"LeftButton")
        assert(f.selectedName==entry.fullName and row.selection:IsShown())
        assert(f.detail.text:GetText():find("Missing flask",1,true) and f.detail.text:GetText():find("2:14",1,true))
        f.rosterScroll:SetVerticalScroll(52)
        local calls,original,oldQueue=0,responseCount,#ARC.inspectQueue
        local function unexpected() calls=calls+1 end
        withGlobals({NotifyInspect=unexpected,SendChatMessage=unexpected,SendAddonMessage=unexpected,
            ConfirmReadyCheck=unexpected,UnitBuff=unexpected,GetInventoryItemLink=unexpected},function()
            for i=1,4 do
                f.views.pull.scripts.OnClick()
                assert(f.rows[12]==row and row.reason:IsShown() and not row.food:IsShown() and not row.passes.gear:IsShown())
                assert(row.reason:GetText():find("Missing flask") and row.reason:GetText():find("Food 2:14",1,true))
                assert(row.ready.texture[1]=="Interface\\RaidFrame\\ReadyCheck-Ready")
                assert(row.result.texture[1]=="Interface\\RaidFrame\\ReadyCheck-NotReady")
                assert(row.role:IsShown() and row.spec.texture[1]==entry.specIcon and row.spec:IsShown())
                assert(row.ilvl.points[1][2]==620 and not f.header.hits.crit:IsShown())
                assert(not f.signals.flask:IsShown() and f.buffCoverage.crit:IsShown())
                assert(f.rows[3].reason:GetText():find("Waiting for ready check",1,true))
                assert(f.rows[7].reason:GetText():find("Not Ready",1,true))
                f.views.overview.scripts.OnClick()
                assert(f.selectedName==entry.fullName and row.selection:IsShown() and f.rosterScroll:GetVerticalScroll()==52)
                assert(row.food:IsShown() and not row.reason:IsShown() and not row.result:IsShown())
                assert(row.ilvl.points[1][2]==462 and row.crit.texture[1]==entry.critIcon and f.header.hits.crit:IsShown())
                assert(row.crit.drawLayer=="OVERLAY" and not row.crit.backdrop and row.passes.gear:IsShown())
            end
        end)
        assert(calls==0 and responseCount==original and #ARC.inspectQueue==oldQueue)
        assert(f.fill:IsShown() and f.fill.width==74)
    end)
end)

test("issue shortcuts count people, cycle, scroll and follow identity rather than a recycled row",function()
    rosterPreview(25,function(f,m)
        assert(f.noIssues:IsShown() and not f.signals.flask:IsShown())
        m[2].flask,m[24].flask=false,false
        m[3].foodExpiresAt,m[3].flaskExpiresAt=now+22,now+84
        ARC:Render()
        local item=f.signals.flask
        assert(item.label:GetText()=="Flask: 2" and #f.signals.soon.names==1)
        item.scripts.OnClick(item)
        assert(f.rows[2].selection:IsShown() and f.selectedName==m[2].fullName)
        item.scripts.OnClick(item)
        assert(f.selectedName==m[24].fullName and not f.rows[2].selection:IsShown())
        assert(f.rosterScroll:GetVerticalScroll()==(25-f.visibleRows)*26)
        ARC.order[1],ARC.order[24]=ARC.order[24],ARC.order[1]
        ARC:Render({raid1=true})
        assert(f.rows[1].selection:IsShown() and f.detail.name==m[24].name and not f.rows[24].selection:IsShown())
        m[2].flask,m[24].flask=true,true
        ARC:Render({raid2=true,raid24=true})
        assert(not item:IsShown() and f.detail.text:GetText():find("Checks passed"))
        ARC.roster[table.remove(ARC.order,1)]=nil
        ARC:Render()
        assert(not f.selectedName and not f.detail.lines and not f.rows[1].selection:IsShown())
        assert(not f.rows[25]:IsShown() and not f.rows[25].fullName)
    end)
end)

test("compact buff coverage uses verified auras and native textures, unknown players never appear as missing",function()
    rosterPreview(4,function(f,m)
        m[2].crit,m[2].critName,m[2].critSource=false,nil,nil
        m[3].auraDataAvailable,m[3].inspectable,m[3].gear=false,false,nil
        m[4].online=false
        ARC:SetRosterView("pull")
        local crit=f.buffCoverage.crit
        assert(crit.label:GetText()=="Crit  1/2" and crit.icon.texture[1]==m[1].critIcon)
        crit.scripts.OnEnter(crit)
        local text=table.concat(GameTooltip.tooltipLines," ")
        assert(text:find("Preview01 - Arcane Brilliance",1,true) and text:find("Missing buff: Preview02",1,true))
        assert(text:find("Unverified players: 2",1,true))
        crit.scripts.OnLeave(crit)
        crit.scripts.OnClick(crit)
        assert(f.selectedName==m[2].fullName)
        assert(f.rows[3].reason:GetText()=="Out of range" and f.checks[m[3].fullName].state=="warn")
        assert(f.rows[4].reason:GetText()=="Offline" and f.checks[m[4].fullName].state=="bad")
        assert(f.fill.width==74*3/4)
        m[1].auraDataAvailable,m[2].auraDataAvailable=false,false
        ARC:Render()
        assert(crit.label:GetText()=="Crit  ?" and crit.icon.texture[1]=="Interface\\RaidFrame\\ReadyCheck-Waiting")
        ARC:SetRosterView("overview")
        assert(not f.signals.food:IsShown() and not f.signals.flask:IsShown())
        assert(f.signals.offline:IsShown() and f.signals.range:IsShown())
    end)
end)

test("selected equipment details stay current, translated and readable in either mode",function()
    rosterPreview(2,function(f,m)
        local row=f.rows[2]
        m[2].gear={scanned=true,auditComplete=true,issueCount=2,missingGems=1,missingGemSlots={"Belt"},missingEnchants={"Back"}}
        ARC:Render()
        assert(row.gear:IsShown() and row.gear:GetText()=="!2" and not row.passes.gear:IsShown())
        row.healthHover.scripts.OnMouseUp(row.healthHover,"LeftButton")
        assert(f.detail.text:GetText():find("Missing gems",1,true) and f.detail.text:GetText():find("Missing enchants",1,true))
        f.detail.scripts.OnEnter(f.detail)
        assert(GameTooltip:IsShown() and #GameTooltip.tooltipLines==3)
        f.detail.scripts.OnLeave(f.detail)
        ARC:SetRosterView("pull")
        for _,language in ipairs({"skSK","csCZ","enGB"}) do
            ARC:SetLanguage(language)
            assert(f.views.pull:GetText():find(ARC:Text("Before pull"),1,true))
            assert(row.reason:GetText()==ARC:Text("Gear issues: %d",2))
            assert(f.detail.text:GetText():find(ARC:Text("Missing enchants: %s",ARC:Text("Back")),1,true))
        end
        row.scripts.OnMouseUp(row,"LeftButton")
        assert(not f.selectedName and not f.detail.icon:IsShown())
    end)
end)
end

test("local and received reports share inclusive trash thresholds and leave missing observations neutral",function()
    local tone=ARC.Internal.UI.IdleTone
    assert(tone(nil)=="muted" and tone(-1)=="muted")
    assert(tone(0)=="good" and tone(5)=="good")
    assert(tone(6)=="warn" and tone(30)=="warn" and tone(31)=="bad")
end)

test("compact session window keeps headings visible and returns from history without stopping recording",function()
    menuStart()
    ARC_DB.sessions={}
    withGlobals({IsInGroup=function() return true end, GetScreenWidth=function() return 720 end,
        GetScreenHeight=function() return 540 end},function()
        local f=ARC.sessionFrame
        f.activeTab,f.historyOffset="players",0
        ARC:ShowSessionReport()
        assert(f.empty:IsShown() and not f.playersScroll:IsShown() and f.tabs.bosses.disabled)
        assert(f.arcScale>0 and f.arcScale<1 and #f.metrics==6 and f.metrics[1].value:GetText()=="-")
        local earlier={instance="Earlier",startedAt=time()-300,endedAt=time()-200,difficulty=5,members={},pulls={},loot={}}
        ARC_DB.sessions={earlier}
        assert(ARC:StartRaidSession())
        local live=ARC.activeSession
        ARC:RefreshSessionReport(live)
        assert(f.playersHeader.parent==f and f.playersHeader:IsShown() and f.tabs.players.indicator:IsShown())
        f.playersScroll:SetVerticalScroll(60)
        f.playerSort="name"
        local button=f.playersHeader.buttons[4]
        button.scripts.OnClick(button)
        assert(f.playerSort=="inactivePct" and f.playerSortDesc and button.indicator:IsShown())
        assert(f.playersScroll:GetVerticalScroll()==0 and not f.playersHeader.buttons[1].indicator:IsShown())
        f.previous.scripts.OnClick()
        assert(f.selectedSession==earlier and f.toggle:GetText()==ARC:Text("View active session") and f.delete:IsShown())
        f.toggle.scripts.OnClick()
        assert(ARC.activeSession==live and f.selectedSession==live and not f.delete:IsShown() and not live.endedAt)
        assert(f.toggle:GetText()==ARC:Text("End Session"))
        f.tabs.bosses.scripts.OnClick()
        assert(f.bossesHeader:IsShown() and not f.playersHeader:IsShown() and f.empty:IsShown())
        assert(f.tabs.bosses.indicator:IsShown() and not f.tabs.players.indicator:IsShown())
        f:Hide()
        ARC:EndRaidSession("automatic")
        ARC_DB.sessions={}
    end)
end)

do
local function raidFixture(map, difficulty, fn)
    menuStart()
    local originalClass = alice.class
    alice.class, alice.dead, units.party1 = "HUNTER", false, alice
    withGlobals({
        IsInGroup=function() return true end, GetNumGroupMembers=function() return 2 end,
        GetInstanceInfo=function() return "Test raid", "raid", difficulty, nil, nil, nil, nil, map end,
        IsEncounterInProgress=function() return false end,
        EJ_GetEncounterInfo=function(id) assert(id==679); return "The Stone Guard" end,
    }, function()
        assert(ARC:StartRaidSession())
        local session=ARC.activeSession
        fn(session, session.members["Alice-Realm"])
        ARC:EndRaidSession()
    end)
    units.party1,alice.class,alice.dead=nil,originalClass,false
    ARC_DB.sessions={}
end
local function link(id)
    return "|cffa335ee|Hitem:"..id..":0:0:0:0:0:0:0:90:0:0|h[Reward "..id.."]|h|r"
end

test("materials and sigils cannot enter chat, trash, local or peer bonus loot",function()
    raidFixture(1008,3,function(s)
        ARC:SessionEncounterStart(1395,"Boss",3,10)
        ARC:SessionEncounterEnd(1395,"Boss",3,10,1)
        local boss=ARC.lastLootBoss
        withGlobals({GetItemInfo=function() error("Item cache is unavailable") end},function()
            for _,id in ipairs({74248,87208,87209}) do
                assert(not ARC:RecordSessionLoot("Alice-Realm",link(id),1,nil,boss,"chat"))
                assert(not ARC:RecordSessionLoot("Alice-Realm",link(id),1,nil,nil,"chat"))
                ARC:HandleSessionLootComm("Alice-Realm","L1^I^1395^1^1^"..link(id))
                ARC:SessionBonusRollStarted()
                ARC:SessionBonusRollResult("item",link(id),1)
            end
        end)
        assert(#s.loot==0 and s.lootSerial==0 and not ARC.pendingBonusRoll)
        assert(ARC:RecordSessionLoot("Alice-Realm",link(1020),1,nil,boss,"chat"))
        assert(ARC:RecordSessionLoot("Alice-Realm",nil,1,"none",boss,"comm"))
        assert(#s.loot==2 and s.loot[2].bonusResult=="none")
    end)
end)

test("older reports hide materials in totals, loot rows and export without deleting saved entries",function()
    raidFixture(1008,3,function(s)
        s.loot={
            {player="Alice-Realm",itemID=74248,sourceType="boss",itemName="Shard"},
            {player="Alice-Realm",itemLink=link(87208),sourceType="trash",quality=5,epicOnly=true},
            {player="Alice-Realm",itemID=87209,sourceType="boss",bonusResult="item"},
            {player="Alice-Realm",itemID=1020,sourceType="boss",itemName="Tier token"}
        }
        ARC:ResolveSessionLoot(s,true)
        local export=ARC:GetSessionReportText(s)
        assert(export:find("Boss items: 1 | bonus items: 0 | empty bonus rolls: 0 | trash epics: 0",1,true))
        assert(export:find("Tier token",1,true) and not export:find("Shard",1,true) and not export:find("87208",1,true))
        ARC:ShowSessionReport()
        local f=ARC.sessionFrame
        ARC:RefreshSessionReport(s)
        f.tabs.loot.scripts.OnClick()
        assert(f.lootRows[1].cells[2]:GetText()=="1" and f.lootRows[1].cells[5]:GetText()=="0")
        f:Hide()
        assert(#s.loot==4 and not s.loot[2].metadataResolvedLink)
    end)
end)

local function guardian(id)
    return string.format("0xF13%05X00000001",id)
end
local function hitGuard(id)
    ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,guardian(id),"Guardian",0,0,100)
end
local function die(guid)
    ARC:SessionCombatLog(now,"UNIT_DIED",false,nil,nil,0,0,guid,"Unit",0,0)
end

test("Stone Guard fallback recognizes the real fight without encounter events on 10 and 25",function()
    for _,diff in ipairs({3,4,5,6}) do
        raidFixture(1008,diff,function(s,m)
            hitGuard(60043)
            local pull=assert(ARC.currentEncounter)
            assert(pull.guardianFallback and pull.encounterID==1395 and #s.pulls==1 and not ARC.trashCombatStartedAt)
            for i=1,3 do
                now=now+5
                ARC:CheckRestoredEncounter()
                assert(ARC.currentEncounter==pull)
                hitGuard(59915)
            end
            die(guardian(60043)); die(guardian(60043)); die(guardian(60047))
            assert(not pull.endedAt and m.pulls==1)
            die(guardian(59915))
            if diff==4 or diff==6 then
                assert(not pull.endedAt and pull.groupSize==25)
                die(guardian(60051))
            else assert(pull.groupSize==10) end
            assert(pull.success and pull.duration==15 and not ARC.currentEncounter)
            assert(ARC.lastLootBoss.encounterID==1395 and ARC.lastLootBoss.pullIndex==1)
            hitGuard(59915)
            ARC:SessionEncounterEnd(1395,"The Stone Guard",diff,pull.groupSize,1)
            assert(#s.pulls==1 and m.pulls==1 and s.trashCombats==0)
        end)
    end
end)

test("Stone Guard late native start and matching end never duplicate or overwrite a pull",function()
    raidFixture(1008,3,function(s,m)
        ARC:SessionCombatLog(now,"SWING_DAMAGE",false,guardian(60051),"Guardian",0,0,"A","Alice",0,0,200)
        now=now+7
        ARC:SessionEncounterStart(1395,"Guardians",3,10)
        local pull=ARC.currentEncounter
        assert(not pull.guardianFallback and pull.name=="Guardians" and m.pulls==1)
        ARC:SessionEncounterEnd(1395,"Guardians",3,10,0)
        assert(pull.reset and not pull.success and pull.duration==7)
        hitGuard(60047)
        ARC:SessionEncounterEnd(1395,"Guardians",3,10,1)
        assert(s.pulls[2].success and #s.pulls==2 and m.pulls==2)
    end)
end)

test("Stone Guard fallback survives a short reload with partial guardian deaths and a false API",function()
    raidFixture(1008,5,function(s)
        withGlobals({IsInInstance=function() return true,"raid" end},function()
            hitGuard(60043)
            now=now+7; die(guardian(60043))
            s.lastUpdatedAt=time()
            now=now+3; ARC:InitSessionTracker()
            assert(ARC.currentEncounter==s.pulls[1])
            die(guardian(60043)); die(guardian(60047))
            assert(ARC.currentEncounter)
            die(guardian(59915))
            assert(s.pulls[1].success and #s.pulls==1 and not ARC.currentEncounter)
        end)
    end)
end)

test("Stone Guard never guesses from loot, unrelated deaths, an evade, another map or silence",function()
    raidFixture(1008,3,function(s)
        ARC:RecordSessionLoot("Alice-Realm",link(87208),1,nil,nil,"chat")
        die(guardian(60043)); die(guardian(60051)); die(guardian(60047))
        ARC:SessionCombatLog(now,"SWING_MISSED",false,"A","Alice",0,0,guardian(60043),"Guardian",0,0,"EVADE")
        ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"STRANGER","Guest",0,0,guardian(60043),"Guardian",0,0,200)
        assert(#s.pulls==0 and not ARC.currentEncounter)
        hitGuard(59915)
        now=now+3; die(guardian(59915))
        now=now+13; ARC:CheckRestoredEncounter()
        assert(not ARC.currentEncounter and s.pulls[1].interrupted and not s.pulls[1].success and not ARC.lastLootBoss)
        ARC:SessionEncounterStart(1390,"Other boss",3,10)
        hitGuard(60043)
        assert(ARC.currentEncounter.name=="Other boss" and #s.pulls==2)
    end)
    raidFixture(1009,3,function(s)
        hitGuard(60043)
        assert(not ARC.currentEncounter and #s.pulls==0 and ARC.trashCombatStartedAt)
    end)
end)

test("confirmed Feign Death grants neither a death nor revival grace and real deaths still count",function()
    raidFixture(1008,3,function(s,m)
        local feign=true
        withGlobals({UnitIsFeignDeath=function(unit) return unit=="party1" and feign end},function()
            ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"TRASH","Trash",0,0,100)
            alice.dead=true
            ARC:UpdateSessionRoster()
            die("A")
            assert(m.deaths==0 and not m.deadSince and not ARC.trashPack["Alice-Realm"].excluded)
            alice.dead,feign=false,false
            ARC:UpdateSessionRoster()
            assert(not ARC.sessionRevivedAt["Alice-Realm"] and not ARC.sessionReviveUntil["Alice-Realm"])
            for i=1,3 do
                now=now+3
                ARC:SessionCombatLog(now,"SPELL_DAMAGE",false,"SELF","Me",0,0,"TRASH","Trash",0,0,100)
            end
            die("TRASH"); ARC:EndTrashCombat()
            assert(m.trashMissed==1 and m.trashInactiveSeconds==9)
            ARC:SessionEncounterStart(1395,"Boss",3,10)
            feign=true; die("A")
            assert(not ARC.currentEncounter.firstDeath and m.deaths==0)
            feign=false; alice.dead=true; die("A")
            assert(ARC.currentEncounter.firstDeath and m.bossDeaths==1 and m.deaths==1)
            now=now+4; alice.dead=false; ARC:UpdateSessionRoster()
            assert(m.bossDeadSeconds==4 and ARC.sessionRevivedAt["Alice-Realm"]==now)
        end)
    end)
end)

test("Feign Death aura works with a broken unit API and never suppresses a ghost or an unverified death",function()
    raidFixture(1008,3,function(s,m)
        local aura,ghost=true,false
        withGlobals({UnitIsFeignDeath=function() error("unavailable") end,
            UnitIsGhost=function() return ghost end,
            UnitBuff=function(unit,index)
                if unit=="party1" and index==1 and aura then return "Localized",nil,nil,0,nil,nil,nil,nil,nil,nil,5384 end
            end},function()
            die("A")
            assert(m.deaths==0 and not m.deadSince)
            ghost=true; alice.dead=true; die("A")
            assert(m.deaths==1)
            ghost=false; alice.dead=false; aura=false; ARC:UpdateSessionRoster()
            die("A"); ARC:UpdateSessionRoster()
            assert(m.deaths==2 and m.otherDeadSeconds==0)
        end)
    end)
end)

test("a previous hunter cast or a reused unit token cannot hide a real death",function()
    raidFixture(1008,3,function(s,m)
        ARC:SessionCombatLog(now,"SPELL_CAST_SUCCESS",false,"A","Alice",0,0,"A","Alice",0,0,5384)
        assert(m.deaths==0)
        withGlobals({UnitIsFeignDeath=function() return true end},function()
            units.party1=bob
            die("A")
            units.party1=alice
        end)
        assert(m.deaths==1 and m.deadSince)
    end)
end)
end

test("every Slovak and Czech translation preserves format arguments", function()
    local function formats(text)
        local tokens={}
        text=text:gsub("%%%%", "")
        for token in text:gmatch("%%[-+ #0]*%d*%.?%d*[a-zA-Z]") do tokens[#tokens+1]=token end
        return table.concat(tokens,"|")
    end
    for _,locale in ipairs({"skSK","csCZ"}) do
        for key,value in pairs(ARC.Locales[locale]) do
            assert(formats(key) == formats(value), locale .. " changes format arguments: " .. key)
        end
    end
end)

print("Passed " .. passed .. " ARC regression tests")
