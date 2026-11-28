-- Zoom Control
-- Sets the max zoom distance (cameraDistanceMaxZoomFactor) and moves the
-- camera to that percentage using +/- buttons, a Reset button, keybinds, or /zoom.
-- Zoom levels are percent of the game's normal max distance:
--   0% = first person, 50% = 7.5 yards, 100% = 15 yards, 334% = 50 yards.

local ADDON_NAME = ...

BINDING_HEADER_ZOOMCONTROL = "Zoom Control"
BINDING_NAME_ZOOMCONTROL_STEP_UP = "Zoom out (next step)"
BINDING_NAME_ZOOMCONTROL_STEP_DOWN = "Zoom in (previous step)"
BINDING_NAME_ZOOMCONTROL_RESET = "Reset zoom"

local CVAR = "cameraDistanceMaxZoomFactor"
local BASE_DISTANCE = 15 -- yards at 100% (factor 1.0)
local EPSILON = 1        -- percent; levels closer than this count as equal
local TARGET_GRACE = 1   -- seconds to let MoveCameraTo finish before clamping
local POLL_INTERVAL = 0.1

local GetCVarRaw = (C_CVar and C_CVar.GetCVar) or GetCVar
local SetCVarRaw = (C_CVar and C_CVar.SetCVar) or SetCVar

local DEFAULT_DB = {
    steps = { 25, 50, 75, 100, 150, 200, 250, 300, 334 },
    resetPercent = 100,
    percent = 100,
    showWidget = true,
    locked = false,
    -- position = { point, relativePoint, x, y }  (set when the bar is moved)
}
local DB_VERSION = 3

local db               -- ZoomControlDB
local widget           -- on-screen [-] 100% [+] [Reset] bar
local panel            -- options panel
local settingsCategory -- Settings API category, when available
local applyingCVar = false
local enforceAfter = 0
local ready = false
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

-- "75%" and "75" mean 75%. Bare numbers under 10 are the game's factor, so
-- "3.34" (as typed in /console) means 334% and "0.5" means 50%.
local function ParsePercent(text)
    local s = tostring(text or "")
    local hasPercentSign = s:find("%", 1, true) ~= nil
    local n = tonumber((s:gsub("%%", "")):match("^%s*(.-)%s*$"))
    if not n or n < 0 then
        return nil
    end
    if n < 10 and not hasPercentSign then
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
        parts[i] = FormatPercent(p)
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
-- Camera and CVar
---------------------------------------------------------------------------

local function GetFactor()
    local ok, value = pcall(GetCVarRaw, CVAR)
    return ok and tonumber(value) or nil
end

local function MaxLevel()
    local factor = GetFactor()
    return factor and factor * 100 or nil
end

-- Current camera distance in yards, or nil if the game won't tell us.
local function ReadZoom()
    if not GetCameraZoom then
        return nil
    end
    local ok, z = pcall(GetCameraZoom)
    if not ok or (issecretvalue and issecretvalue(z)) or type(z) ~= "number" or z < 0 then
        return nil
    end
    return z
end

local function MoveCameraTo(level)
    if not (CameraZoomIn and CameraZoomOut) then
        return
    end
    local target = level / 100 * BASE_DISTANCE
    local function move()
        local current = ReadZoom()
        if not current then
            return
        end
        local delta = target - current
        if delta > 0.05 then
            pcall(CameraZoomOut, delta)
        elseif delta < -0.05 then
            pcall(CameraZoomIn, -delta)
        end
    end
    -- Wait a frame so a max-distance change made just before has taken effect.
    if C_Timer and C_Timer.After then
        C_Timer.After(0, move)
    else
        move()
    end
end

-- Set the zoom cap to level (preventing zooming out past it) and move the
-- camera to that exact level.
local function ApplyPercent(level, quiet)
    level = Round1(level)
    enforceAfter = GetTime() + TARGET_GRACE

    applyingCVar = true
    pcall(SetCVarRaw, CVAR, tostring(level / 100))
    applyingCVar = false

    local max = MaxLevel()
    if level >= 100 and max and max < level - EPSILON then
        if not quiet then
            Print(string.format("The game capped %s at %s.", FormatPercent(level), FormatPercent(max)))
        end
        level = Round1(max)
    end

    db.percent = level
    MoveCameraTo(level)
    Refresh()
end

-- Next step above (direction > 0) or below (direction < 0) a level.
local function FindStep(direction, level)
    local steps = db.steps
    if direction > 0 then
        for i = 1, #steps do
            if steps[i] > level + EPSILON then
                return steps[i]
            end
        end
    else
        for i = #steps, 1, -1 do
            if steps[i] < level - EPSILON then
                return steps[i]
            end
        end
    end
end

local function Step(direction)
    local current = db.percent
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
        Print("Could not read \"" .. tostring(bad) .. "\". Use numbers like: 50, 100, 150, 334")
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
        Print("Could not read \"" .. tostring(text) .. "\". Use a number like 100")
        return false
    end
    db.resetPercent = p
    Print("Reset goes to " .. FormatPercent(p))
    Refresh()
    return true
end

-- Keybinding entry points (referenced by Bindings.xml).
function ZoomControl_StepUp()
    if db then
        StepUp()
        if panel and panel:IsShown() then
            RefreshPanel()
        end
    end
end

function ZoomControl_StepDown()
    if db then
        StepDown()
        if panel and panel:IsShown() then
            RefreshPanel()
        end
    end
end

function ZoomControl_Reset()
    if db then
        Reset()
        if panel and panel:IsShown() then
            RefreshPanel()
        end
    end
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
        local current = db and db.percent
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
    SetTooltip(f.minus, "Zoom in", StepTooltip(-1))

    f.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.value:SetPoint("LEFT", f.minus, "RIGHT", 2, 0)
    f.value:SetWidth(50)
    f.value:SetJustifyH("CENTER")

    f.plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.plus:SetSize(24, 22)
    f.plus:SetPoint("LEFT", f.value, "RIGHT", 2, 0)
    f.plus:SetText("+")
    f.plus:SetScript("OnClick", StepUp)
    SetTooltip(f.plus, "Zoom out", StepTooltip(1))

    f.reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.reset:SetSize(52, 22)
    f.reset:SetPoint("LEFT", f.plus, "RIGHT", 4, 0)
    f.reset:SetText(RESET or "Reset")
    f.reset:SetScript("OnClick", Reset)
    SetTooltip(f.reset, "Reset zoom", function()
        return "Go to " .. FormatPercent(db.resetPercent)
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
        "100% is the game's normal max camera distance (15 yards). Lower zooms in, higher zooms out. "
        .. "You cannot zoom out further than the selected percentage, and changing it moves the camera there.",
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
    local stepsLabel = CreateLabel(panel, "Zoom steps for the + and - buttons")
    stepsLabel:SetPoint("TOPLEFT", minus, "BOTTOMLEFT", 0, -24)

    panel.stepsBox = CreateInput(panel, 360, SetSteps)
    panel.stepsBox:SetPoint("TOPLEFT", stepsLabel, "BOTTOMLEFT", 6, -8)

    local stepsHint = CreateLabel(panel,
        "Separate with commas or spaces. 0% is first person. 334 and 3.34 both mean 334%.",
        "GameFontHighlightSmall")
    stepsHint:SetPoint("TOPLEFT", panel.stepsBox, "BOTTOMLEFT", -6, -6)

    local defaults = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    defaults:SetSize(160, 22)
    defaults:SetPoint("TOPLEFT", stepsHint, "BOTTOMLEFT", 0, -8)
    defaults:SetText("Restore default steps")
    defaults:SetScript("OnClick", function()
        SetSteps(StepsToString(DEFAULT_DB.steps))
        RefreshPanel()
    end)

    -- Reset value
    local resetLabel = CreateLabel(panel, "Zoom level for the Reset button")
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

    local keybindHint = CreateLabel(panel,
        "Set keybinds in Esc > Options > Keybindings > AddOns > Zoom Control.\nType /zoom in chat for commands.",
        "GameFontHighlightSmall")
    keybindHint:SetPoint("TOPLEFT", resetPos, "BOTTOMLEFT", 0, -16)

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
    local current = db.percent
    local text = current and FormatPercent(current) or "?"
    if widget then
        widget:SetShown(db.showWidget)
        widget.value:SetText(text)
        widget.minus:SetEnabled(current ~= nil and FindStep(-1, current) ~= nil)
        widget.plus:SetEnabled(current ~= nil and FindStep(1, current) ~= nil)
    end
    if panel and panel:IsShown() then
        local z = ReadZoom()
        local factor = GetFactor()
        panel.current:SetText(string.format("Max zoom: %s   Current camera: %s\n%s %s",
            text,
            z and string.format("%.1f yards (%d%%)", z, math.floor(z / BASE_DISTANCE * 100 + 0.5)) or "?",
            CVAR,
            factor and tostring(Round1(factor * 100) / 100) or "?"))
    end
end

RefreshPanel = function()
    if not panel or not db then
        return
    end
    panel.stepsBox:SetText(StepsToString(db.steps))
    panel.resetBox:SetText(FormatPercent(db.resetPercent))
    panel.showCheck:SetChecked(db.showWidget)
    panel.lockCheck:SetChecked(db.locked)
    Refresh()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function PrintHelp()
    Print("Zoom: " .. (db.percent and FormatPercent(db.percent) or "unknown")
        .. "   Steps: " .. StepsToString(db.steps))
    Print("/zoom +  or  /zoom -   zoom out / in to the next step")
    Print("/zoom reset   zoom to " .. FormatPercent(db.resetPercent))
    Print("/zoom 75   set max zoom and move camera to 75%")
    Print("/zoom steps 25 50 75 100 150 200 334   set the steps")
    Print("/zoom resetvalue 100   set what Reset zooms to")
    Print("/zoom show | hide | lock | unlock | config")
end

SLASH_ZOOMCONTROL1 = "/zoom"
SLASH_ZOOMCONTROL2 = "/zc"
SlashCmdList.ZOOMCONTROL = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" or cmd == "help" then
        PrintHelp()
    elseif cmd == "+" or cmd == "out" or cmd == "up" then
        StepUp()
    elseif cmd == "-" or cmd == "in" or cmd == "down" then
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
            Print("Reset goes to " .. FormatPercent(db.resetPercent))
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

local function LoadDB()
    ZoomControlDB = ZoomControlDB or {}
    db = ZoomControlDB
    if (db.version or 1) < DB_VERSION then
        if db.version == 2 then
            -- 1.1.0 always raised the CVar to the highest step; reset to 100%.
            db.percent = nil
        end
        db.version = DB_VERSION
    end
    db.toggleA, db.toggleB, db.toggleSteps = nil, nil, nil
    for key, value in pairs(DEFAULT_DB) do
        if db[key] == nil then
            db[key] = type(value) == "table" and CopyList(value) or value
        end
    end
    if type(db.steps) ~= "table" or #db.steps == 0 then
        db.steps = CopyList(DEFAULT_DB.steps)
    end
end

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
        LoadDB()
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        CreateWidget()
        CreatePanel()
        Refresh()
        local elapsed = 0
        self:SetScript("OnUpdate", function(_, dt)
            -- Enforce caps below 100% when the client clamps the CVar at 1.0.
            local max = ready and MaxLevel()
            if db.percent and max and db.percent < max - EPSILON then
                local z = ReadZoom()
                if z then
                    local maxYards = db.percent / 100 * BASE_DISTANCE
                    if z <= maxYards + 0.05 then
                        enforceAfter = 0
                    elseif GetTime() >= enforceAfter then
                        if CameraZoomIn then
                            pcall(CameraZoomIn, z - maxYards)
                            enforceAfter = GetTime() + 0.25
                        end
                    end
                end
            end

            elapsed = elapsed + dt
            if elapsed >= POLL_INTERVAL then
                elapsed = 0
                if panel and panel:IsShown() then
                    Refresh()
                end
            end
        end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The game doesn't always keep the max distance between sessions.
        ready = true
        ApplyPercent(db.percent, true)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    elseif event == "CVAR_UPDATE" then
        -- Keep in sync if /console cameraDistanceMaxZoomFactor is changed externally.
        if not applyingCVar and arg1 == CVAR then
            local max = MaxLevel()
            if max and not (db.percent < 100 and math.abs(max - 100) < EPSILON) then
                db.percent = Round1(max)
                Refresh()
            end
        end
    end
end)
