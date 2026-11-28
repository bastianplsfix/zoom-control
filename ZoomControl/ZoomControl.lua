-- Zoom Control
-- Adjusts the cameraDistanceMaxZoomFactor CVar with +/- buttons, a reset
-- button and a user-defined list of zoom steps. Values are shown as percent:
-- 100% = factor 1.0, 334% = factor 3.34.

local ADDON_NAME = ...

local CVAR = "cameraDistanceMaxZoomFactor"
local EPSILON = 0.5 -- percent; values closer than this count as equal

local GetCVarRaw = (C_CVar and C_CVar.GetCVar) or GetCVar
local SetCVarRaw = (C_CVar and C_CVar.SetCVar) or SetCVar

local DEFAULT_DB = {
    steps = { 100, 150, 200, 250, 300, 334 },
    resetPercent = 100,
    showWidget = true,
    locked = false,
    -- position = { point, relativePoint, x, y }  (set when the bar is moved)
    -- percent  = last value picked with this addon, re-applied at login
}

local db               -- ZoomControlDB
local widget           -- on-screen [-] 334% [+] [Reset] bar
local panel            -- options panel
local settingsCategory -- Settings API category, when available
local Refresh, RefreshPanel

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Zoom Control|r: " .. msg)
end

local function Round1(n)
    return math.floor(n * 10 + 0.5) / 10
end

local function FormatPercent(p)
    p = Round1(p)
    if p == math.floor(p) then
        return string.format("%d%%", p)
    end
    return string.format("%.1f%%", p)
end

-- "334", "334%" and "3.34" all mean 334%. Numbers of 10 or less are read as
-- a raw factor, so values copied from /console work as well.
local function ParsePercent(text)
    local s = tostring(text or ""):gsub("%%", "")
    local n = tonumber(s:match("^%s*(.-)%s*$"))
    if not n or n <= 0 then
        return nil
    end
    if n <= 10 then
        n = n * 100
    end
    return Round1(n)
end

-- Returns a sorted list of unique percents, or nil plus the bad token.
local function ParseSteps(text)
    local steps, seen = {}, {}
    for token in tostring(text or ""):gmatch("[^%s,;]+") do
        local p = ParsePercent(token)
        if not p then
            return nil, token
        end
        if not seen[p] then
            seen[p] = true
            steps[#steps + 1] = p
        end
    end
    if #steps == 0 then
        return nil, text
    end
    table.sort(steps)
    return steps
end

local function StepsToString(steps)
    local parts = {}
    for i, p in ipairs(steps) do
        parts[i] = (FormatPercent(p):gsub("%%", ""))
    end
    return table.concat(parts, ", ")
end

local function CopyList(list)
    local t = {}
    for i, v in ipairs(list) do
        t[i] = v
    end
    return t
end

---------------------------------------------------------------------------
-- Zoom logic
---------------------------------------------------------------------------

local function GetPercent()
    local ok, value = pcall(GetCVarRaw, CVAR)
    local n = ok and tonumber(value)
    return n and n * 100 or nil
end

local function ApplyPercent(p, quiet)
    p = Round1(p)
    SetCVarRaw(CVAR, tostring(p / 100))
    local actual = GetPercent()
    db.percent = actual and Round1(actual) or p
    if not quiet and actual and math.abs(actual - p) >= EPSILON then
        Print(string.format("The game capped %s at %s.", FormatPercent(p), FormatPercent(actual)))
    end
    Refresh()
end

-- Next step above (direction > 0) or below (direction < 0) the current value.
local function FindStep(direction, current)
    local steps = db.steps
    if direction > 0 then
        for i = 1, #steps do
            if steps[i] > current + EPSILON then
                return steps[i]
            end
        end
    else
        for i = #steps, 1, -1 do
            if steps[i] < current - EPSILON then
                return steps[i]
            end
        end
    end
end

local function Step(direction)
    local current = GetPercent()
    local target = current and FindStep(direction, current)
    if target then
        ApplyPercent(target)
    end
end

local function StepUp()
    Step(1)
end

local function StepDown()
    Step(-1)
end

local function Reset()
    ApplyPercent(db.resetPercent)
end

local function SetSteps(text)
    local steps, bad = ParseSteps(text)
    if not steps then
        Print("Could not read \"" .. tostring(bad) .. "\". Use numbers like: 100, 150, 200, 334")
        return false
    end
    db.steps = steps
    Print("Zoom steps: " .. StepsToString(steps))
    Refresh()
    return true
end

local function SetResetValue(text)
    local p = ParsePercent(text)
    if not p then
        Print("Could not read \"" .. tostring(text) .. "\". Use a number like 100 or 1.0")
        return false
    end
    db.resetPercent = p
    Print("Reset value: " .. FormatPercent(p))
    Refresh()
    return true
end

---------------------------------------------------------------------------
-- Settings window
---------------------------------------------------------------------------

local function OpenSettings()
    if settingsCategory and Settings and Settings.OpenToCategory then
        local id = settingsCategory.GetID and settingsCategory:GetID() or settingsCategory.ID
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- Called twice: the first call can land on the wrong page in old clients.
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

---------------------------------------------------------------------------
-- On-screen bar
---------------------------------------------------------------------------

local function SetTooltip(frame, title, lineFunc)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 1, 1)
        local line = lineFunc and lineFunc()
        if line then
            GameTooltip:AddLine(line, nil, nil, nil, true)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

local function StepTooltip(direction)
    return function()
        local current = GetPercent()
        local target = current and FindStep(direction, current)
        return target and ("Go to " .. FormatPercent(target)) or nil
    end
end

local function RestorePosition(frame)
    frame:ClearAllPoints()
    local pos = db.position
    if type(pos) == "table" and pos[1] then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

local function CreateWidget()
    local f = CreateFrame("Frame", "ZoomControlFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(170, 32)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0, 0, 0, 0.75)
        f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    end

    f:SetScript("OnDragStart", function(self)
        if not db.locked then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self:SetUserPlaced(false) -- we store the position ourselves
        local point, _, relativePoint, x, y = self:GetPoint(1)
        db.position = { point, relativePoint, x, y }
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            OpenSettings()
        end
    end)
    SetTooltip(f, "Zoom Control", function()
        if db.locked then
            return "Right-click for settings."
        end
        return "Drag to move. Right-click for settings."
    end)

    f.minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.minus:SetSize(24, 22)
    f.minus:SetPoint("LEFT", f, "LEFT", 6, 0)
    f.minus:SetText("-")
    f.minus:SetScript("OnClick", StepDown)
    SetTooltip(f.minus, "Zoom step down", StepTooltip(-1))

    f.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.value:SetPoint("LEFT", f.minus, "RIGHT", 2, 0)
    f.value:SetWidth(50)
    f.value:SetJustifyH("CENTER")

    f.plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.plus:SetSize(24, 22)
    f.plus:SetPoint("LEFT", f.value, "RIGHT", 2, 0)
    f.plus:SetText("+")
    f.plus:SetScript("OnClick", StepUp)
    SetTooltip(f.plus, "Zoom step up", StepTooltip(1))

    f.reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.reset:SetSize(52, 22)
    f.reset:SetPoint("LEFT", f.plus, "RIGHT", 4, 0)
    f.reset:SetText(RESET or "Reset")
    f.reset:SetScript("OnClick", Reset)
    SetTooltip(f.reset, "Reset zoom", function()
        return "Set to " .. FormatPercent(db.resetPercent)
    end)

    RestorePosition(f)
    widget = f
end

---------------------------------------------------------------------------
-- Options panel (Esc > Options > AddOns > Zoom Control)
---------------------------------------------------------------------------

local function CreateCheckbox(parent, label, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    cb.label:SetText(label)
    cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return cb
end

-- An input box with a Save button next to it. Enter also saves.
local function CreateInput(parent, width, onSave)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)

    local save = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    save:SetSize(70, 22)
    save:SetPoint("LEFT", box, "RIGHT", 8, 0)
    save:SetText(SAVE or "Save")

    local function commit()
        onSave(box:GetText())
        box:ClearFocus()
        RefreshPanel()
    end
    box:SetScript("OnEnterPressed", commit)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        RefreshPanel()
    end)
    save:SetScript("OnClick", commit)
    return box
end

local function CreateLabel(parent, text, font)
    local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontNormal")
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function CreatePanel()
    panel = CreateFrame("Frame")
    panel.name = "Zoom Control"
    panel:Hide()

    local title = CreateLabel(panel, "Zoom Control", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)

    local desc = CreateLabel(panel,
        "Sets the maximum camera distance (" .. CVAR .. "). 100% is a factor of 1.0 and 334% is 3.34.",
        "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    desc:SetPoint("RIGHT", panel, "RIGHT", -16, 0)

    panel.current = CreateLabel(panel, "")
    panel.current:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -16)

    local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    minus:SetSize(40, 22)
    minus:SetPoint("TOPLEFT", panel.current, "BOTTOMLEFT", 0, -10)
    minus:SetText("-")
    minus:SetScript("OnClick", StepDown)

    local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    plus:SetSize(40, 22)
    plus:SetPoint("LEFT", minus, "RIGHT", 6, 0)
    plus:SetText("+")
    plus:SetScript("OnClick", StepUp)

    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(80, 22)
    reset:SetPoint("LEFT", plus, "RIGHT", 6, 0)
    reset:SetText(RESET or "Reset")
    reset:SetScript("OnClick", Reset)

    -- Zoom steps
    local stepsLabel = CreateLabel(panel, "Zoom steps for the + and - buttons (%)")
    stepsLabel:SetPoint("TOPLEFT", minus, "BOTTOMLEFT", 0, -24)

    panel.stepsBox = CreateInput(panel, 320, SetSteps)
    panel.stepsBox:SetPoint("TOPLEFT", stepsLabel, "BOTTOMLEFT", 6, -8)

    local stepsHint = CreateLabel(panel,
        "Separate values with commas or spaces. 334 and 3.34 both mean 334%.",
        "GameFontHighlightSmall")
    stepsHint:SetPoint("TOPLEFT", panel.stepsBox, "BOTTOMLEFT", -6, -6)

    local defaults = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    defaults:SetSize(160, 22)
    defaults:SetPoint("TOPLEFT", stepsHint, "BOTTOMLEFT", 0, -8)
    defaults:SetText("Restore default steps")
    defaults:SetScript("OnClick", function()
        db.steps = CopyList(DEFAULT_DB.steps)
        Print("Zoom steps: " .. StepsToString(db.steps))
        Refresh()
        RefreshPanel()
    end)

    -- Reset value
    local resetLabel = CreateLabel(panel, "Value used by the Reset button (%)")
    resetLabel:SetPoint("TOPLEFT", defaults, "BOTTOMLEFT", 0, -24)

    panel.resetBox = CreateInput(panel, 80, SetResetValue)
    panel.resetBox:SetPoint("TOPLEFT", resetLabel, "BOTTOMLEFT", 6, -8)

    -- Bar options
    panel.showCheck = CreateCheckbox(panel, "Show the zoom bar", function(checked)
        db.showWidget = checked
        Refresh()
    end)
    panel.showCheck:SetPoint("TOPLEFT", panel.resetBox, "BOTTOMLEFT", -10, -20)

    panel.lockCheck = CreateCheckbox(panel, "Lock the zoom bar position", function(checked)
        db.locked = checked
    end)
    panel.lockCheck:SetPoint("TOPLEFT", panel.showCheck, "BOTTOMLEFT", 0, -4)

    local resetPos = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetPos:SetSize(160, 22)
    resetPos:SetPoint("TOPLEFT", panel.lockCheck, "BOTTOMLEFT", 4, -8)
    resetPos:SetText("Reset bar position")
    resetPos:SetScript("OnClick", function()
        db.position = nil
        RestorePosition(widget)
    end)

    local slashHint = CreateLabel(panel, "Type /zoom in chat for commands.", "GameFontHighlightSmall")
    slashHint:SetPoint("TOPLEFT", resetPos, "BOTTOMLEFT", 0, -16)

    panel:SetScript("OnShow", RefreshPanel)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(settingsCategory)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

Refresh = function()
    if not db then
        return
    end
    local current = GetPercent()
    if widget then
        widget:SetShown(db.showWidget)
        widget.value:SetText(current and FormatPercent(current) or "?")
        widget.minus:SetEnabled(current ~= nil and FindStep(-1, current) ~= nil)
        widget.plus:SetEnabled(current ~= nil and FindStep(1, current) ~= nil)
    end
    if panel and panel:IsShown() then
        if current then
            panel.current:SetText(string.format("Current: %s  (%s %s)",
                FormatPercent(current), CVAR, tostring(Round1(current) / 100)))
        else
            panel.current:SetText("Current: unknown")
        end
    end
end

RefreshPanel = function()
    if not panel or not db then
        return
    end
    panel.stepsBox:SetText(StepsToString(db.steps))
    panel.resetBox:SetText((FormatPercent(db.resetPercent):gsub("%%", "")))
    panel.showCheck:SetChecked(db.showWidget)
    panel.lockCheck:SetChecked(db.locked)
    Refresh()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function PrintHelp()
    local current = GetPercent()
    Print("Current zoom: " .. (current and FormatPercent(current) or "unknown")
        .. "   Steps: " .. StepsToString(db.steps))
    Print("/zoom +  or  /zoom -   step up / down")
    Print("/zoom reset   go to " .. FormatPercent(db.resetPercent))
    Print("/zoom 250  or  /zoom 2.5   set an exact value")
    Print("/zoom steps 100 150 200 260 334   set the steps")
    Print("/zoom resetvalue 100   set what Reset goes to")
    Print("/zoom show | hide | lock | unlock | config")
end

SLASH_ZOOMCONTROL1 = "/zoom"
SLASH_ZOOMCONTROL2 = "/zc"
SlashCmdList.ZOOMCONTROL = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" or cmd == "help" then
        PrintHelp()
    elseif cmd == "+" or cmd == "up" then
        StepUp()
    elseif cmd == "-" or cmd == "down" then
        StepDown()
    elseif cmd == "reset" then
        Reset()
    elseif cmd == "steps" then
        if rest == "" then
            Print("Zoom steps: " .. StepsToString(db.steps))
        else
            SetSteps(rest)
        end
    elseif cmd == "resetvalue" then
        if rest == "" then
            Print("Reset value: " .. FormatPercent(db.resetPercent))
        else
            SetResetValue(rest)
        end
    elseif cmd == "show" or cmd == "hide" then
        db.showWidget = (cmd == "show")
        Refresh()
    elseif cmd == "lock" or cmd == "unlock" then
        db.locked = (cmd == "lock")
        Print(db.locked and "Bar locked." or "Bar unlocked. Drag it to move.")
    elseif cmd == "config" or cmd == "options" or cmd == "settings" then
        OpenSettings()
    else
        local p = ParsePercent(cmd)
        if p then
            ApplyPercent(p)
        else
            Print("Unknown command \"" .. cmd .. "\". Type /zoom for help.")
        end
    end

    if panel and panel:IsShown() then
        RefreshPanel()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CVAR_UPDATE")
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then
            return
        end
        ZoomControlDB = ZoomControlDB or {}
        db = ZoomControlDB
        for key, value in pairs(DEFAULT_DB) do
            if db[key] == nil then
                db[key] = type(value) == "table" and CopyList(value) or value
            end
        end
        if type(db.steps) ~= "table" or #db.steps == 0 then
            db.steps = CopyList(DEFAULT_DB.steps)
        end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        CreateWidget()
        CreatePanel()
        Refresh()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The game does not always keep this CVar between sessions, so put
        -- back the last value picked with the addon.
        if db.percent then
            ApplyPercent(db.percent, true)
        end
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    elseif event == "CVAR_UPDATE" then
        -- Keeps the bar in sync with /console changes or other addons.
        Refresh()
    end
end)
