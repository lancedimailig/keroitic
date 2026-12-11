local Players = game:GetService("Players")
local player = assert(Players.LocalPlayer, "Bastion Hub runs in the Roblox client.")
local playerGui = player:WaitForChild("PlayerGui")
if playerGui:FindFirstChild("BastionHubPreview") then return end

local palette = {
    canvas = Color3.fromRGB(20, 24, 34),
    panel = Color3.fromRGB(31, 38, 53),
    edge = Color3.fromRGB(55, 65, 84),
    text = Color3.fromRGB(244, 245, 251),
    muted = Color3.fromRGB(177, 188, 209),
    accent = Color3.fromRGB(243, 200, 118),
    ink = Color3.fromRGB(32, 25, 14),
}

local function make(className, parent, properties)
    local object = Instance.new(className)
    for key, value in pairs(properties) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function round(object, pixels)
    make("UICorner", object, {CornerRadius = UDim.new(0, pixels)})
end

local function insertText(className, parent, text, height)
    return make(className, parent, {
        Size = UDim2.new(1, 0, 0, height), BackgroundTransparency = 1,
        Text = text, TextColor3 = palette.text, TextSize = 16, Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
end

local function button(parent, text, callback, primary)
    local object = insertText("TextButton", parent, text, 40)
    object.BackgroundTransparency = 0
    object.BackgroundColor3 = primary and palette.accent or palette.panel
    object.TextColor3 = primary and palette.ink or palette.text
    object.TextXAlignment = Enum.TextXAlignment.Center
    round(object, 8)
    object.Activated:Connect(callback)
    return object
end

local gui = make("ScreenGui", playerGui, {Name = "BastionHubPreview", ResetOnSpawn = false})
local frame = make("Frame", gui, {
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.92, 0.88), BackgroundColor3 = palette.canvas, BorderSizePixel = 0,
})
round(frame, 14)
make("UISizeConstraint", frame, {MaxSize = Vector2.new(670, 570)})
make("UIStroke", frame, {Color = palette.edge})

local brand = insertText("TextLabel", frame, "BASTION  /  TOWER DEFENSE", 30)
brand.Position = UDim2.fromOffset(17, 12)
brand.Size = UDim2.new(1, -34, 0, 30)
brand.Font = Enum.Font.GothamBold
brand.TextColor3 = palette.accent

local nav = make("Frame", frame, {
    Position = UDim2.fromOffset(16, 51), Size = UDim2.new(1, -32, 0, 40), BackgroundTransparency = 1,
})
make("UIListLayout", nav, {FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6)})
local pages = {}
local tabs = {}
local function showPage(name)
    for pageName, page in pairs(pages) do
        local current = pageName == name
        page.Visible = current
        tabs[pageName].BackgroundColor3 = current and palette.accent or palette.panel
        tabs[pageName].TextColor3 = current and palette.ink or palette.text
    end
end

for _, name in ipairs({"Lobby", "Match", "Macros"}) do
    tabs[name] = button(nav, name, function() showPage(name) end)
    tabs[name].Size = UDim2.new(1 / 3, -4, 1, 0)
    local page = make("ScrollingFrame", frame, {
        Position = UDim2.fromOffset(16, 105), Size = UDim2.new(1, -32, 1, -121),
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false,
    })
    make("UIListLayout", page, {Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder})
    pages[name] = page
end

local maps = {"Bridgehold", "Frostline"}
local mapIndex = 1
local activeMap = maps[mapIndex]
local unitIndex = 1
local cash = 1200
local targets = {"First", "Last", "Strongest", "Closest"}
local function practiceUnits()
    return {
        {name = "Ranger #1", level = 1, cost = 250, priority = 1},
        {name = "Cannon #1", level = 1, cost = 400},
    }
end
local units = practiceUnits()
local macros = {}
local macroIndex = 0
local recording = nil
local playing = false

local lobby, match, macroPage = pages.Lobby, pages.Match, pages.Macros
local nameInput = insertText("TextBox", macroPage, "", 40)
nameInput.PlaceholderText = "New macro name"
nameInput.PlaceholderColor3 = palette.muted
nameInput.TextXAlignment = Enum.TextXAlignment.Center
nameInput.ClearTextOnFocus = false
nameInput.BackgroundTransparency = 0
nameInput.BackgroundColor3 = palette.panel
round(nameInput, 8)
local macroPicker, recordButton, playButton
local stepLabel, macroStatus
local matchTitle, unitPicker, upgradeButton, targetButton, matchStatus

local function refreshMacros(action)
    local macro = recording or macros[macroIndex]
    macroPicker.Text = macros[macroIndex] and ("Saved macro  /  " .. macros[macroIndex].name) or "Saved macro  /  None"
    recordButton.Text = recording and "Stop recording" or "Record"
    playButton.Text = playing and "Stop playback" or "Play macro"
    local step = action or (macro and macro.steps[#macro.steps])
    stepLabel.Text = step and step.text or "No actions recorded yet."
end

local function refreshMatch()
    local unit = units[unitIndex]
    matchTitle.Text = activeMap .. "  /  " .. cash .. " cash"
    unitPicker.Text = unit.name .. "  /  Level " .. unit.level
    upgradeButton.Text = "Upgrade  /  " .. unit.cost .. " cash"
    targetButton.Visible = unit.priority ~= nil
    targetButton.Text = unit.priority and ("Target priority  /  " .. targets[unit.priority]) or ""
end

local function applyAction(kind, index, priority)
    local unit = units[index]
    if kind == "upgrade" then
        if cash < unit.cost then return nil, "More cash is needed for " .. unit.name end
        cash -= unit.cost
        unit.level += 1
        return unit.name .. " upgraded to level " .. unit.level
    end
    if not unit.priority then return nil, "This unit has no target priority." end
    unit.priority = priority
    return unit.name .. " targets " .. targets[priority]
end

local function runUnitAction(kind, priority)
    if playing then return end
    local text, problem = applyAction(kind, unitIndex, priority)
    matchStatus.Text = text or problem
    if text and recording then
        table.insert(recording.steps, {kind = kind, unit = unitIndex, priority = priority, text = text})
        refreshMacros()
    end
    refreshMatch()
end

local mapPicker
mapPicker = button(lobby, "Map  /  " .. maps[mapIndex], function()
    if recording or playing then return end
    mapIndex = mapIndex % #maps + 1
    mapPicker.Text = "Map  /  " .. maps[mapIndex]
end)
button(lobby, "Enter practice match", function()
    if recording or playing then return end
    activeMap = maps[mapIndex]
    unitIndex, cash, units = 1, 1200, practiceUnits()
    matchStatus.Text = "Select a placed unit."
    refreshMatch()
    showPage("Match")
end, true)

matchTitle = insertText("TextLabel", match, "", 33)
unitPicker = button(match, "", function()
    if playing then return end
    unitIndex = unitIndex % #units + 1
    refreshMatch()
end)
upgradeButton = button(match, "", function() runUnitAction("upgrade") end, true)
targetButton = button(match, "", function()
    local priority = units[unitIndex].priority
    if priority then runUnitAction("target", priority % #targets + 1) end
end)
matchStatus = insertText("TextLabel", match, "Select a placed unit.", 32)
matchStatus.TextColor3 = palette.muted

macroPicker = button(macroPage, "", function()
    if recording or playing or #macros == 0 then return end
    macroIndex = macroIndex % #macros + 1
    macroStatus.Text = macros[macroIndex].map
    refreshMacros()
end)
recordButton = button(macroPage, "Record", function()
    if playing then return end
    if not recording then
        local name = nameInput.Text:match("^%s*(.-)%s*$")
        recording = {name = name ~= "" and name or ("Recording " .. (#macros + 1)), map = activeMap, steps = {}}
        macroStatus.Text = "Recording on " .. activeMap
        showPage("Match")
    else
        if #recording.steps > 0 then
            table.insert(macros, recording)
            macroIndex = #macros
            nameInput.Text = ""
            macroStatus.Text = "Saved " .. recording.name .. " for " .. recording.map
        else
            macroStatus.Text = "No actions recorded."
        end
        recording = nil
    end
    refreshMacros()
end, true)

local playbackRevision = 0
playButton = button(macroPage, "Play macro", function()
    if playing then
        playbackRevision += 1
        playing = false
        macroStatus.Text = "Playback stopped."
        refreshMacros()
        return
    end
    local macro = macros[macroIndex]
    if recording or not macro then return end
    if macro.map ~= activeMap then
        macroStatus.Text = "Enter " .. macro.map .. " in Lobby to play this macro."
        return
    end
    playing = true
    playbackRevision += 1
    local revision = playbackRevision
    for index, step in ipairs(macro.steps) do
        local text, problem = applyAction(step.kind, step.unit, step.priority)
        if not text then
            playing = false
            macroStatus.Text = ("Step %d · %s"):format(index, problem)
            refreshMacros()
            return
        end
        macroStatus.Text = ("Step %d of %d"):format(index, #macro.steps)
        refreshMatch()
        refreshMacros({text = text})
        task.wait(0.7)
        if revision ~= playbackRevision then return end
    end
    playing = false
    macroStatus.Text = "Playback complete."
    refreshMacros()
end)
stepLabel = insertText("TextLabel", macroPage, "", 30)
macroStatus = insertText("TextLabel", macroPage, "Record actions from the Match tab.", 32)
macroStatus.TextColor3 = palette.muted

refreshMatch()
refreshMacros()
showPage("Match")

