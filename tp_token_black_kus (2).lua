-- BLACK KUS: Strict Ticket ESP, Teleport Button and Auto Farm with a sky platform (Ultra-Filtered)
-- Detection (isValidTicket, getSpecificName, the Effects folder, the "Visual" name) is
-- unchanged from your tp_token.txt. Added: Auto Farm toggle with a down-and-up dip,
-- a ticket cache instead of rescanning Effects, and an Unload button.
-- Sky platform: when Auto Farm turns ON, a platform is built PlatformHeight studs above
-- where you stand and you wait on it. When a ticket appears you teleport to it, collect it,
-- and teleport back to the platform. Turning Auto Farm OFF puts you back where you started.
-- The platform is created on your client only, other players do not see it.
-- The Creeper ESP is kept, but the script no longer errors if Creeper is missing.

local hasCreeper = type(Creeper) == "table"
if hasCreeper then
    Creeper.Clear("tickets_esp")
end

if _G.TicketFarmStop then
    pcall(_G.TicketFarmStop)
end

local Players = game:GetService("Players")
local player = Players.LocalPlayer
while not player do
    task.wait()
    player = Players.LocalPlayer
end
local guiName = "CreeperTicketTP"

local Config = {
    Name = "BLACK KUS",
    ToggleKey = Enum.KeyCode.RightShift, -- PC only: opens and closes the window
    AntiIdle = true,     -- stops the idle (AFK) kick while you stay still
    HopAfterSeconds = 1200, -- Auto Hop: move to a new server after this long without touching the screen (20 min)
    MaxHopTries = 5,        -- give up Auto Hop after this many failed tries in a row
    -- Address of this script, used by Auto Re-Run to start it again in the new server.
    ScriptUrl = "https://raw.githubusercontent.com/BLACKKUS804/Black-kus-evade/refs/heads/main/tp_token_black_kus%20(1).lua",
    DebugTaps = true,       -- shows 'Tap: <button>' in the Last: line so you can see that a tap registered
    AntiKick = false,    -- starts OFF: the hook can close the game on some mobile executors. Use the Anti-Kick button to try it.
    LogoImage = "rbxassetid://74817313039532",     -- logo (launcher button, window title bar)
    MenuImage = "rbxassetid://79050991645884",     -- window background
    PlatformImage = "rbxassetid://74817313039532", -- picture on top of the sky platform
    FarmDelay = 0.1,     -- seconds between farm steps, UNCALIBRATED
    PlatformHeight = 500,            -- studs above where you start farming
    PlatformSize = Vector3.new(60, 2, 60),
    StayTime = 0.15,     -- seconds spent at the ticket before returning, UNCALIBRATED
    HoverHeight = 3,     -- studs above the ticket, same +3 as your teleport button
    DipDown = true,      -- go down onto the ticket and back up, to retrigger the touch
    MaxAttempts = 3,     -- tries on one ticket before leaving it alone
    SkipSeconds = 10,    -- how long a stubborn ticket is ignored
}

-- Event log -------------------------------------------------------------------
-- Shows the last event in the window and keeps the recent ones in BlackKus_log.txt
-- (when your executor has writefile), so you can see what happened before a problem.
local eventLog = {}
local lastEventText = "none yet"

local function logEvent(text)
    local line = os.date("%H:%M:%S") .. " " .. text
    lastEventText = line
    eventLog[#eventLog + 1] = line
    while #eventLog > 30 do
        table.remove(eventLog, 1)
    end
    print("[BLACK KUS] " .. line)
    if type(writefile) == "function" then
        pcall(writefile, "BlackKus_log.txt", table.concat(eventLog, "\n"))
    end
end

-- Protection ----------------------------------------------------------------
-- Anti-idle: answers Roblox's idle check so you are not kicked for standing still.
-- Anti-kick: blocks Player:Kick() when a game script on your client calls it.
-- Limits, so you know what this does NOT cover: a kick or ban that the SERVER decides
-- cannot be stopped from the client, and nothing here can prevent an account ban.
local protection = { idle = "Anti-idle: off", kick = "Anti-kick: off" }
local idleConnection = nil

local env = type(getgenv) == "function" and getgenv() or nil
local kickState = (env and env.BlackKusKickState) or { installed = false, active = false, blocked = 0 }
if env then
    env.BlackKusKickState = kickState
end

if Config.AntiIdle then
    local okVU, VirtualUser = pcall(game.GetService, game, "VirtualUser")
    if okVU and VirtualUser then
        idleConnection = player.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)
        protection.idle = "Anti-idle ON"
    else
        protection.idle = "Anti-idle unavailable"
    end
end

local function installAntiKick()
    if kickState.installed then
        kickState.active = true
        return true
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        return false, "hookmetamethod/getnamecallmethod missing"
    end
    local wrap = type(newcclosure) == "function" and newcclosure or function(f)
        return f
    end
    local isOurs = type(checkcaller) == "function" and checkcaller or function()
        return false
    end
    local oldNamecall
    local ok, err = pcall(function()
        oldNamecall = hookmetamethod(game, "__namecall", wrap(function(self, ...)
            if kickState.active and getnamecallmethod() == "Kick"
                and rawequal(self, player) and not isOurs() then
                kickState.blocked = kickState.blocked + 1
                pcall(logEvent, "Kick blocked: " .. tostring((...)))
                return nil
            end
            return oldNamecall(self, ...)
        end))
    end)
    if not ok then
        return false, tostring(err)
    end
    -- Second path: someone calling the function directly instead of with a colon.
    if type(hookfunction) == "function" then
        pcall(function()
            local oldKick
            oldKick = hookfunction(player.Kick, wrap(function(self, ...)
                if kickState.active and rawequal(self, player) and not isOurs() then
                    kickState.blocked = kickState.blocked + 1
                    pcall(logEvent, "Kick blocked: " .. tostring((...)))
                    return nil
                end
                return oldKick(self, ...)
            end))
        end)
    end
    kickState.installed = true
    kickState.active = true
    return true
end

if Config.AntiKick then
    local ok, err = installAntiKick()
    protection.kick = ok and "Anti-kick ON" or "Anti-kick unavailable"
    if not ok then
        warn("Anti-kick not installed: " .. tostring(err))
    end
end

local pg = player:WaitForChild("PlayerGui")
if pg then
    local old = pg:FindFirstChild(guiName)
    if old then old:Destroy() end
end

local effects = workspace:WaitForChild("Effects", 5)
if not effects then
    warn("workspace.Effects was not found yet, waiting for it in the background.")
end

-- BLACK KUS window ------------------------------------------------------
-- A floating round button opens and closes the window with a fade and scale animation.
-- Drag the window by its title bar, or drag the round button to move it.
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local uiConnections = {}
local function uiTrack(connection)
    uiConnections[#uiConnections + 1] = connection
    return connection
end

local function tweenTo(obj, props, time, style, direction)
    local tween = TweenService:Create(obj,
        TweenInfo.new(time or 0.18, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
        props)
    tween:Play()
    return tween
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = guiName
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 100
screenGui.Parent = pg

local function addCorner(obj, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = radius
    corner.Parent = obj
    return corner
end

local function addStroke(obj, thickness, transparency)
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(255, 255, 255)
    stroke.Thickness = thickness
    stroke.Transparency = transparency or 0
    stroke.Parent = obj
    return stroke
end

-- Drag helper: moves `target` when `handle` is dragged. A tap on a button handle calls
-- onClick through the button's own Activated event, which is reliable on touch screens.
-- A gesture only counts as a drag after the finger moves DRAG_DISTANCE pixels, so a
-- normal tap with a little finger wobble still opens and closes the window.
local DRAG_DISTANCE = 16

local function makeDraggable(handle, target, onClick)
    local state = { moved = false }
    local dragging = false
    local startInput, dragStart, startPos
    uiTrack(handle.InputBegan:Connect(function(input)
        if dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            state.moved = false
            startInput = input
            dragStart = input.Position
            startPos = target.Position
        end
    end))
    uiTrack(UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        local isSame = input == startInput
            or (input.UserInputType == Enum.UserInputType.MouseMovement
                and startInput.UserInputType == Enum.UserInputType.MouseButton1)
        if not isSame then return end
        local delta = input.Position - dragStart
        if delta.Magnitude > DRAG_DISTANCE then
            state.moved = true
        end
        if state.moved then
            target.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    uiTrack(UserInputService.InputEnded:Connect(function(input)
        if dragging and input == startInput then
            dragging = false -- state.moved is kept until the next press, so Activated can read it
        end
    end))
    if onClick and handle:IsA("GuiButton") then
        uiTrack(handle.Activated:Connect(function()
            if not state.moved then
                onClick()
            end
        end))
    end
    return state
end

-- Main window (a CanvasGroup so the whole window fades as one piece)
local hasCanvasGroup, main = pcall(Instance.new, "CanvasGroup")
if not hasCanvasGroup then
    main = Instance.new("Frame") -- fallback: the window still opens and closes, only the fade is simpler
end
local fadeProp = hasCanvasGroup and "GroupTransparency" or "BackgroundTransparency"
main.Name = "BlackKusMain"
main.AnchorPoint = Vector2.new(0.5, 0.5)
main.Size = UDim2.fromOffset(300, 316)
main.Position = UDim2.new(0.5, 0, 0.5, 0)
main.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
main.BorderSizePixel = 0
main[fadeProp] = 1
main.Visible = false
main.Parent = screenGui
addCorner(main, UDim.new(0, 14))
addStroke(main, 2)

do
    local gradient = Instance.new("UIGradient")
    gradient.Rotation = 90
    gradient.Color = ColorSequence.new(Color3.fromRGB(28, 28, 38), Color3.fromRGB(10, 10, 14))
    gradient.Parent = main
end

-- Bigger screens get a bigger window, small phones a slightly smaller one.
local function computeDeviceScale()
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
    return math.clamp(math.min(viewport.X / 700, viewport.Y / 420), 0.75, 1.5)
end
local deviceScale = computeDeviceScale()

local mainScale = Instance.new("UIScale")
mainScale.Scale = 0.85 * deviceScale
mainScale.Parent = main

local menuBackground = Instance.new("ImageLabel")
menuBackground.Name = "MenuBackground"
menuBackground.Size = UDim2.fromScale(1, 1)
menuBackground.BackgroundTransparency = 1
menuBackground.Image = Config.MenuImage
menuBackground.ImageTransparency = 0.05
menuBackground.ScaleType = Enum.ScaleType.Crop
menuBackground.ZIndex = 0
menuBackground.Parent = main
addCorner(menuBackground, UDim.new(0, 14))

-- Dark tint so the white text stays readable on top of the picture.
local menuTint = Instance.new("Frame")
menuTint.Name = "MenuTint"
menuTint.Size = UDim2.fromScale(1, 1)
menuTint.BackgroundColor3 = Color3.fromRGB(12, 13, 20)
menuTint.BackgroundTransparency = 0.6
menuTint.BorderSizePixel = 0
menuTint.ZIndex = 0
menuTint.Parent = main
addCorner(menuTint, UDim.new(0, 14))

local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 42)
header.BackgroundTransparency = 1
header.Active = true
header.Parent = main

local headerLogo = Instance.new("ImageLabel")
headerLogo.Name = "HeaderLogo"
headerLogo.Size = UDim2.fromOffset(28, 28)
headerLogo.Position = UDim2.new(0, 10, 0, 7)
headerLogo.BackgroundColor3 = Color3.fromRGB(22, 24, 34)
headerLogo.Image = Config.LogoImage
headerLogo.ScaleType = Enum.ScaleType.Crop
headerLogo.Parent = header
addCorner(headerLogo, UDim.new(0, 8))
addStroke(headerLogo, 1.5)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -96, 1, 0)
title.Position = UDim2.new(0, 46, 0, 0)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBlack
title.Text = Config.Name
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.TextSize = 16
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = header

local divider = Instance.new("Frame")
divider.Size = UDim2.new(1, -20, 0, 1)
divider.Position = UDim2.new(0, 10, 0, 42)
divider.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
divider.BackgroundTransparency = 0.7
divider.BorderSizePixel = 0
divider.Parent = main

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(28, 28)
closeBtn.Position = UDim2.new(1, -38, 0, 7)
closeBtn.BackgroundColor3 = Color3.fromRGB(34, 34, 46)
closeBtn.AutoButtonColor = false
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.TextSize = 14
closeBtn.Parent = header
addCorner(closeBtn, UDim.new(0, 8))

local content = Instance.new("Frame")
content.Size = UDim2.new(1, -20, 1, -54)
content.Position = UDim2.new(0, 10, 0, 50)
content.BackgroundTransparency = 1
content.Parent = main

do
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = content
end

local buttonGrid = Instance.new("Frame")
buttonGrid.Name = "Buttons"
buttonGrid.LayoutOrder = 1
buttonGrid.Size = UDim2.new(1, 0, 0, 0)
buttonGrid.AutomaticSize = Enum.AutomaticSize.Y
buttonGrid.BackgroundTransparency = 1
buttonGrid.Parent = content
do
    local grid = Instance.new("UIGridLayout")
    grid.CellSize = UDim2.new(0.5, -4, 0, 34)
    grid.CellPadding = UDim2.fromOffset(8, 6)
    grid.SortOrder = Enum.SortOrder.LayoutOrder
    grid.Parent = buttonGrid
end

local buttonOrder = 0
local function makeButton(name, text, color)
    buttonOrder = buttonOrder + 1
    local b = Instance.new("TextButton")
    b.Name = name
    b.LayoutOrder = buttonOrder
    b.Size = UDim2.new(1, 0, 0, 36)
    b.BackgroundColor3 = color
    b.AutoButtonColor = false
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.TextSize = 12
    b.TextWrapped = true
    b.Font = Enum.Font.GothamBold
    b.Text = text
    b.Parent = buttonGrid
    addCorner(b, UDim.new(0, 10))
    addStroke(b, 1, 0.6)
    -- Smooth press feedback, independent of the button's own color.
    uiTrack(b.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            tweenTo(b, { BackgroundTransparency = 0.35 }, 0.08)
        end
    end))
    uiTrack(b.InputEnded:Connect(function()
        tweenTo(b, { BackgroundTransparency = 0 }, 0.15)
    end))
    uiTrack(b.Activated:Connect(function()
        if Config.DebugTaps then
            logEvent("Tap: " .. name)
        end
    end))
    return b
end

local btn = makeButton("TPButton", "TP to Nearest Ticket", Color3.fromRGB(34, 139, 34))
local farmBtn = makeButton("FarmButton", "Auto Farm: OFF", Color3.fromRGB(60, 60, 70))
local hopBtn = makeButton("HopButton",
    ("Auto Hop %dm: OFF"):format(math.floor(Config.HopAfterSeconds / 60)), Color3.fromRGB(60, 60, 70))
local rerunBtn = makeButton("RerunButton", "Auto Re-Run: OFF", Color3.fromRGB(60, 60, 70))
local antiKickBtn = makeButton("AntiKickButton",
    kickState.active and "Anti-Kick: ON" or "Anti-Kick: OFF", Color3.fromRGB(50, 50, 64))
local unloadBtn = makeButton("UnloadButton", "Unload", Color3.fromRGB(139, 34, 34))

-- Play time, AFK time and farm time
local timerLabel = Instance.new("TextLabel")
timerLabel.Name = "Timers"
timerLabel.LayoutOrder = 50
timerLabel.Size = UDim2.new(1, 0, 0, 96)
timerLabel.BackgroundTransparency = 1
timerLabel.Font = Enum.Font.GothamMedium
timerLabel.TextSize = 12
timerLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
timerLabel.TextWrapped = true
timerLabel.TextXAlignment = Enum.TextXAlignment.Left
timerLabel.TextYAlignment = Enum.TextYAlignment.Top
timerLabel.Text = ""
timerLabel.Parent = content

-- Round launcher button that opens and closes the window
local launcher = Instance.new("ImageButton")
launcher.Name = "BlackKusLauncher"
launcher.Size = UDim2.fromOffset(54, 54)
launcher.Position = UDim2.new(0.02, 0, 0.45, 0)
launcher.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
launcher.AutoButtonColor = false
launcher.Image = Config.LogoImage
launcher.ScaleType = Enum.ScaleType.Crop
launcher.Parent = screenGui
addCorner(launcher, UDim.new(1, 0))
local launcherStroke = addStroke(launcher, 2)
local launcherScale = Instance.new("UIScale")
launcherScale.Scale = math.clamp(deviceScale, 0.9, 1.3)
launcherScale.Parent = launcher

local menuOpen = false
local menuToken = 0

local function setMenuOpen(state)
    if state == menuOpen then return end
    menuOpen = state
    menuToken = menuToken + 1
    local token = menuToken
    if state then
        main.Visible = true
        tweenTo(main, { [fadeProp] = 0 }, 0.25)
        tweenTo(mainScale, { Scale = deviceScale }, 0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        tweenTo(launcherStroke, { Thickness = 3.5 }, 0.25)
    else
        tweenTo(main, { [fadeProp] = 1 }, 0.2)
        local shrink = tweenTo(mainScale, { Scale = 0.85 * deviceScale }, 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        tweenTo(launcherStroke, { Thickness = 2 }, 0.25)
        uiTrack(shrink.Completed:Connect(function()
            -- Only hide if nobody reopened the window while it was closing.
            if menuToken == token and not menuOpen then
                main.Visible = false
            end
        end))
    end
end

makeDraggable(header, main)
makeDraggable(launcher, launcher, function()
    if Config.DebugTaps then
        logEvent("Tap: logo button")
    end
    if menuOpen and not main.Visible then
        menuOpen = false -- state and screen disagreed: treat the window as closed
    end
    setMenuOpen(not menuOpen)
end)
uiTrack(closeBtn.Activated:Connect(function()
    setMenuOpen(false)
end))
task.defer(setMenuOpen, true)

uiTrack(UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Config.ToggleKey then
        setMenuOpen(not menuOpen)
    end
end))

uiTrack(antiKickBtn.Activated:Connect(function()
    if kickState.active then
        kickState.active = false
        protection.kick = "Anti-kick off"
        antiKickBtn.Text = "Anti-Kick: OFF"
        logEvent("Anti-kick turned off")
    else
        local ok, err = installAntiKick()
        if ok then
            protection.kick = "Anti-kick ON"
            antiKickBtn.Text = "Anti-Kick: ON"
            logEvent("Anti-kick turned on")
        else
            protection.kick = "Anti-kick unavailable"
            logEvent("Anti-kick failed: " .. tostring(err))
        end
    end
end))

-- If the game shows a kick or disconnect message, record it.
local GuiService = game:GetService("GuiService")
uiTrack(GuiService.ErrorMessageChanged:Connect(function()
    local ok, message = pcall(function()
        return GuiService:GetErrorMessage()
    end)
    if ok and message and message ~= "" then
        logEvent("Error screen: " .. message)
    end
end))

local function watchCharacter(character)
    local humanoid = character:WaitForChild("Humanoid", 5)
    if humanoid then
        uiTrack(humanoid.Died:Connect(function()
            logEvent("Your character died")
        end))
    end
end
if player.Character then
    task.spawn(watchCharacter, player.Character)
end
uiTrack(player.CharacterAdded:Connect(function(character)
    logEvent("Character respawned")
    task.spawn(watchCharacter, character)
end))

-- AFK time = time since your last touch, key or mouse movement.
local lastInput = os.clock()
local function markInput()
    lastInput = os.clock()
end
uiTrack(UserInputService.InputBegan:Connect(markInput))
uiTrack(UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
        markInput()
    end
end))

-- Re-fit the window and the launcher when the screen size changes.
task.spawn(function()
    local camera = workspace.CurrentCamera
    local lastViewport = camera and camera.ViewportSize
    while screenGui and screenGui.Parent do
        task.wait(1)
        camera = workspace.CurrentCamera
        local viewport = camera and camera.ViewportSize
        if viewport and viewport ~= lastViewport then
            lastViewport = viewport
            deviceScale = computeDeviceScale()
            mainScale.Scale = menuOpen and deviceScale or 0.85 * deviceScale
            launcherScale.Scale = math.clamp(deviceScale, 0.9, 1.3)
            main.Position = UDim2.new(0.5, 0, 0.5, 0)
            launcher.Position = UDim2.new(0.02, 0, 0.45, 0)
        end
    end
end)

local function getSpecificName(visual)
    for _, child in ipairs(visual:GetChildren()) do
        if child:IsA("Model") and child.Name ~= "AnimationController" and child.Name ~= "MAS_files" then
            local n = child.Name
            local lower = string.lower(n)
            if lower ~= "ticket" and not string.find(lower, "ticket") then
                return n
            end
        end
    end
    return nil
end

local function isValidTicket(obj)
    if obj.Name ~= "Visual" then return false end

    local curr = obj
    while curr and curr ~= game.Workspace do
        local lowerName = string.lower(curr.Name)
        if string.find(lowerName, "pad") then
            return false
        end
        curr = curr.Parent
    end

    local sName = getSpecificName(obj)
    if not sName then return false end

    local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart", true)
    if not part then return false end

    if part.Position.Y < -200 or (part.Position.X == 0 and part.Position.Z == 0) then
        return false
    end

    return true
end

local function getPart(obj)
    return obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart", true)
end

local function applyESP(obj)
    if hasCreeper and isValidTicket(obj) then
        local tName = getSpecificName(obj)
        Creeper.Highlight(obj, Creeper.Colors.Green, "tickets_esp")
        Creeper.Label(obj, tName, Creeper.Colors.Green, "tickets_esp")
    end
end

-- Cache of valid tickets, kept up to date by the two connections below.
local tickets = {}
local skipUntil = setmetatable({}, { __mode = "k" })
local attempts = setmetatable({}, { __mode = "k" })

local function trackTicket(obj)
    if obj.Name == "Visual" and isValidTicket(obj) then
        tickets[obj] = true
    end
end

local farming = false
local alive = true
local collected = 0
local lastTarget = nil

local function formatClock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%02d:%02d:%02d",
        math.floor(seconds / 3600), math.floor((seconds % 3600) / 60), seconds % 60)
end

-- Auto hop and auto re-run ---------------------------------------------------
-- Auto Hop: after HopAfterSeconds without any touch, key or mouse input, join a different
-- public server of this same game, and keep doing that every time.
-- Auto Re-Run: before hopping, queue this script to start again in the new server
-- (queue_on_teleport), with Auto Hop, Auto Re-Run and Auto Farm restored to their state.
-- UNVERIFIED: the server list comes from Roblox's public games API through your executor's
-- HttpGet; if that fails, the script falls back to a plain Teleport to the same game.
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local queueOnTeleport = queue_on_teleport or (syn and syn.queue_on_teleport) or queueonteleport

local visitedServers = (env and env.BlackKusVisited) or {}
if env then
    env.BlackKusVisited = visitedServers
end
if game.JobId ~= "" then
    visitedServers[game.JobId] = true
end

local autoHop, autoRerun = false, false
local hopping = false
local hopRetryAt = 0
local hopFailures = 0

local function fetchUrl(url)
    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    local req = (syn and syn.request) or (http and http.request) or http_request or request
    if req then
        local ok2, res = pcall(req, { Url = url, Method = "GET" })
        if ok2 and res and res.Body then
            return res.Body
        end
    end
    return nil
end

local function pickServer()
    local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&excludeFullGames=true")
        :format(game.PlaceId)
    local body = fetchUrl(url)
    if not body then
        return nil, "could not download the server list"
    end
    local ok, data = pcall(function()
        return HttpService:JSONDecode(body)
    end)
    if not ok or type(data) ~= "table" or type(data.data) ~= "table" then
        return nil, "the server list could not be read"
    end
    local function collect(skipVisited)
        local list = {}
        for _, server in ipairs(data.data) do
            if server.id ~= game.JobId
                and type(server.playing) == "number" and type(server.maxPlayers) == "number"
                and server.playing < server.maxPlayers - 1
                and not (skipVisited and visitedServers[server.id]) then
                list[#list + 1] = server
            end
        end
        return list
    end
    local candidates = collect(true)
    if #candidates == 0 then
        table.clear(visitedServers) -- seen them all: start over, but never pick this server again
        visitedServers[game.JobId] = true
        candidates = collect(true)
    end
    if #candidates == 0 then
        return nil, "no free server found"
    end
    return candidates[math.random(#candidates)]
end

local function buildQueuedScript()
    return ([[
if getgenv then
    local env = getgenv()
    if env.BlackKusQueuedRan == game.JobId then return end
    env.BlackKusQueuedRan = game.JobId
    env.BlackKusAutoStart = { hop = %s, rerun = %s, farm = %s }
end
if not game:IsLoaded() then game.Loaded:Wait() end
local url = %q
local body
local ok, res = pcall(function() return game:HttpGet(url) end)
if ok and type(res) == "string" and #res > 0 then body = res end
if not body then
    local req = (syn and syn.request) or (http and http.request) or http_request or request
    if req then
        local ok2, r = pcall(req, { Url = url, Method = "GET" })
        if ok2 and r and r.Body then body = r.Body end
    end
end
if body then
    local fn = loadstring(body)
    if fn then fn() end
end
]]):format(tostring(autoHop), tostring(autoRerun), tostring(farming), Config.ScriptUrl)
end

local function queueScript()
    if not autoRerun then
        logEvent("Auto Re-Run is OFF: the script will not start in the new server")
        return
    end
    if type(queueOnTeleport) ~= "function" then
        logEvent("queue_on_teleport is not available: the script will not start in the new server")
        return
    end
    local ok, err = pcall(queueOnTeleport, buildQueuedScript())
    if not ok then
        logEvent("Could not queue the script: " .. tostring(err))
    end
end

local setAutoHop

local function failHop(reason)
    hopping = false
    hopFailures = hopFailures + 1
    hopRetryAt = os.clock() + 10
    logEvent(("Hop failed (%d/%d): %s"):format(hopFailures, Config.MaxHopTries, tostring(reason)))
    if hopFailures >= Config.MaxHopTries then
        setAutoHop(false)
        logEvent("Auto Hop turned off after too many failures")
    end
end

local function doHop()
    if hopping then return end
    hopping = true
    logEvent("Hopping to a new server...")
    local server, reason = pickServer()
    queueScript()
    local ok, err
    if server then
        visitedServers[server.id] = true
        ok, err = pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, player)
        end)
    else
        logEvent("Server list: " .. tostring(reason) .. ". Using a plain teleport instead.")
        ok, err = pcall(function()
            TeleportService:Teleport(game.PlaceId, player)
        end)
    end
    if not ok then
        failHop(err)
        return
    end
    -- On success this client leaves the server. Still here after 25 seconds means it failed.
    task.delay(25, function()
        if hopping and alive then
            failHop("still in the same server after 25 seconds")
        end
    end)
end

uiTrack(TeleportService.TeleportInitFailed:Connect(function(plr, _, message)
    if plr == player and hopping then
        failHop(message)
    end
end))

local function buttonColor(button, active)
    tweenTo(button, { BackgroundColor3 = active and Color3.fromRGB(34, 139, 34) or Color3.fromRGB(60, 60, 70) }, 0.25)
end

setAutoHop = function(state)
    autoHop = state
    hopFailures = 0
    hopping = false
    hopBtn.Text = ("Auto Hop %dm: %s"):format(math.floor(Config.HopAfterSeconds / 60), state and "ON" or "OFF")
    buttonColor(hopBtn, state)
    logEvent("Auto Hop " .. (state and "ON" or "OFF"))
    if state and not autoRerun then
        logEvent("Tip: turn Auto Re-Run ON too, or the script will not start in the new server")
    end
end

local function setAutoRerun(state)
    autoRerun = state
    rerunBtn.Text = "Auto Re-Run: " .. (state and "ON" or "OFF")
    buttonColor(rerunBtn, state)
    logEvent("Auto Re-Run " .. (state and "ON" or "OFF"))
end

uiTrack(hopBtn.Activated:Connect(function()
    setAutoHop(not autoHop)
end))
uiTrack(rerunBtn.Activated:Connect(function()
    setAutoRerun(not autoRerun)
end))

local sessionStart = os.clock()
local farmSeconds = 0
task.spawn(function()
    local last = os.clock()
    while alive do
        task.wait(0.5)
        local now = os.clock()
        if farming then
            farmSeconds = farmSeconds + (now - last)
        end
        last = now
        local afk = now - lastInput
        if autoHop and not hopping and now >= hopRetryAt and afk >= Config.HopAfterSeconds then
            task.spawn(doHop)
        end
        local hopText = autoHop and ("Hop in " .. formatClock(Config.HopAfterSeconds - afk)) or "Hop off"
        timerLabel.Text = ("Play %s | AFK %s\nFarm %s | Collected %d\n%s | Re-Run %s\n%s | %s\nLast: %s"):format(
            formatClock(now - sessionStart), formatClock(afk),
            formatClock(farmSeconds), collected,
            hopText, autoRerun and "ON" or "OFF",
            protection.idle, protection.kick, lastEventText)
    end
end)

local function attachEffects(effectsFolder)
    if not alive then return end
    for _, obj in ipairs(effectsFolder:GetDescendants()) do
        applyESP(obj)
        trackTicket(obj)
    end

if _G.TicketConn then _G.TicketConn:Disconnect() end
_G.TicketConn = effectsFolder.DescendantAdded:Connect(function(obj)
    task.wait(0.2)
    applyESP(obj)
    trackTicket(obj)
end)

if _G.TicketConnRemoving then _G.TicketConnRemoving:Disconnect() end
_G.TicketConnRemoving = effectsFolder.DescendantRemoving:Connect(function(obj)
    if tickets[obj] then
        tickets[obj] = nil
        if obj == lastTarget then
            collected = collected + 1
            lastTarget = nil
            if farming then
                farmBtn.Text = "Auto Farm: ON (" .. collected .. ")"
            end
        end
    end
end)
end

if effects then
    attachEffects(effects)
else
    task.spawn(function()
        attachEffects(workspace:WaitForChild("Effects"))
    end)
end

local function getRoot()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hum and hum.Health > 0 and hrp then
        return hrp
    end
    return nil
end

-- Returns the nearest valid ticket's part, its Visual object and the distance.
local function findNearest(hrp, respectSkip)
    local nearest, nearestObj, minDist = nil, nil, math.huge
    local now = os.clock()
    for obj in pairs(tickets) do
        if obj.Parent and isValidTicket(obj) then
            if not respectSkip or (skipUntil[obj] or 0) <= now then
                local part = getPart(obj)
                if part then
                    local dist = (hrp.Position - part.Position).Magnitude
                    if dist < minDist then
                        minDist = dist
                        nearest = part
                        nearestObj = obj
                    end
                end
            end
        end
    end
    return nearest, nearestObj, minDist
end

-- Sky platform ------------------------------------------------------------
local platform = nil
local platformCenter = nil
local platformStandCFrame = nil -- where you stand on the platform
local groundCFrame = nil        -- where you were when farming started

local function ensurePlatform()
    if platform and platform.Parent then return end
    if not platformCenter then return end
    platform = Instance.new("Part")
    platform.Name = "TicketFarmPlatform"
    platform.Anchored = true
    platform.CanCollide = true
    platform.Size = Config.PlatformSize
    platform.Position = platformCenter
    platform.Material = Enum.Material.SmoothPlastic
    platform.Color = Color3.fromRGB(255, 255, 255)
    local logoDecal = Instance.new("Decal")
    logoDecal.Texture = Config.PlatformImage
    logoDecal.Face = Enum.NormalId.Top
    logoDecal.Parent = platform
    platform.Parent = workspace
end

local function buildPlatform(hrp)
    groundCFrame = hrp.CFrame
    platformCenter = hrp.Position + Vector3.new(0, Config.PlatformHeight, 0)
    platformStandCFrame = CFrame.new(platformCenter + Vector3.new(0, Config.PlatformSize.Y / 2 + 3, 0))
    ensurePlatform()
end

local function returnToPlatform(hrp)
    if not platformStandCFrame then return end
    ensurePlatform()
    hrp.CFrame = platformStandCFrame
    hrp.AssemblyLinearVelocity = Vector3.zero
end

local function removePlatform()
    if platform then
        platform:Destroy()
        platform = nil
    end
    platformCenter = nil
    platformStandCFrame = nil
end

local function collectAt(hrp, part)
    local base = part.CFrame
    local up = base + Vector3.new(0, Config.HoverHeight, 0)
    hrp.CFrame = up
    hrp.AssemblyLinearVelocity = Vector3.zero
    if Config.DipDown then
        task.wait(0.05)
        if not hrp.Parent then return end
        hrp.CFrame = base -- down onto the ticket
        hrp.AssemblyLinearVelocity = Vector3.zero
        task.wait(0.05)
        if not hrp.Parent then return end
        hrp.CFrame = up -- and back up
        hrp.AssemblyLinearVelocity = Vector3.zero
    end
end

local lastAwayLog = 0

local function farmStep()
    local hrp = getRoot()
    if not hrp then return end
    ensurePlatform()
    local part, obj = findNearest(hrp, true)
    if not part then
        -- No ticket on the map: wait on the platform (also after respawning).
        if platformStandCFrame then
            local away = (hrp.Position - platformStandCFrame.Position).Magnitude
            if away > 20 then
                if os.clock() - lastAwayLog > 5 then
                    lastAwayLog = os.clock()
                    logEvent(("Off the platform by %d studs, returning"):format(away))
                end
                returnToPlatform(hrp)
            end
        end
        return
    end
    attempts[obj] = (attempts[obj] or 0) + 1
    if attempts[obj] > Config.MaxAttempts then
        skipUntil[obj] = os.clock() + Config.SkipSeconds
        attempts[obj] = nil
        return
    end
    lastTarget = obj
    collectAt(hrp, part)
    task.wait(Config.StayTime)
    local current = getRoot()
    if current and farming then
        returnToPlatform(current)
    end
end

task.spawn(function()
    while alive do
        if farming then
            local ok, err = pcall(farmStep)
            if not ok then
                warn("Auto farm error: " .. tostring(err))
            end
        end
        task.wait(Config.FarmDelay)
    end
end)

local function setFarming(state)
    if state == farming then return end
    if state then
        local hrp = getRoot()
        if not hrp then
            print("No character yet.")
            return
        end
        buildPlatform(hrp)
        farming = true
        logEvent("Auto Farm ON, platform built")
        returnToPlatform(hrp)
        farmBtn.Text = "Auto Farm: ON (" .. collected .. ")"
        tweenTo(farmBtn, { BackgroundColor3 = Color3.fromRGB(34, 139, 34) }, 0.25)
    else
        farming = false
        local hrp = getRoot()
        if hrp and groundCFrame then
            hrp.CFrame = groundCFrame
            hrp.AssemblyLinearVelocity = Vector3.zero
        end
        removePlatform()
        logEvent("Auto Farm OFF")
        farmBtn.Text = "Auto Farm: OFF"
        tweenTo(farmBtn, { BackgroundColor3 = Color3.fromRGB(60, 60, 70) }, 0.25)
    end
end

farmBtn.MouseButton1Click:Connect(function()
    setFarming(not farming)
end)

btn.MouseButton1Click:Connect(function()
    local hrp = getRoot()
    if not hrp then return end

    local nearest, _, minDist = findNearest(hrp, false)
    if nearest then
        hrp.CFrame = nearest.CFrame + Vector3.new(0, 3, 0)
        print("Teleported! Distance:", math.floor(minDist))
    else
        print("No valid collectable tickets found!")
    end
end)

local function stop()
    kickState.active = false -- the hook stays installed but passes everything through
    if idleConnection then
        idleConnection:Disconnect()
        idleConnection = nil
    end
    pcall(setFarming, false) -- puts you back on the ground and removes the platform
    alive = false
    farming = false
    if _G.TicketConn then _G.TicketConn:Disconnect() _G.TicketConn = nil end
    if _G.TicketConnRemoving then _G.TicketConnRemoving:Disconnect() _G.TicketConnRemoving = nil end
    if hasCreeper then
        pcall(Creeper.Clear, "tickets_esp")
    end
    for _, connection in ipairs(uiConnections) do
        pcall(function() connection:Disconnect() end)
    end
    if screenGui then
        screenGui:Destroy()
    end
    _G.TicketFarmStop = nil
end
_G.TicketFarmStop = stop
unloadBtn.MouseButton1Click:Connect(stop)

local autoStart = env and env.BlackKusAutoStart
if autoStart then
    env.BlackKusAutoStart = nil
    task.defer(function()
        setAutoHop(autoStart.hop == true)
        setAutoRerun(autoStart.rerun == true)
        logEvent("Resumed after a server hop")
        if autoStart.farm then
            task.spawn(function()
                local waited = os.clock()
                while alive and not getRoot() and os.clock() - waited < 60 do
                    task.wait(1)
                end
                if alive and getRoot() then
                    task.wait(3)
                    setFarming(true)
                end
            end)
        end
    end)
end

print("Ticket ESP + Auto Farm loaded!")
