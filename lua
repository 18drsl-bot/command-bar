--!nocheck
-- LocalScript: put in StarterPlayer > StarterPlayerScripts
local exec = getfenv() -- where your executor keeps its own functions (writefile, setclipboard...); they are nil without one
-- Auto execute runs this before the game is ready, so wait for everything it needs first
if not game:IsLoaded() then game.Loaded:Wait() end
local Players = game:GetService("Players")
while not (Players.LocalPlayer and workspace.CurrentCamera) do task.wait() end

local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local BLACK, WHITE, GRAY = Color3.new(0,0,0), Color3.new(1,1,1), Color3.fromRGB(130,130,130)

local K = Enum.KeyCode
local NONE = K.Unknown
local defaults = {Open=K.Semicolon, Fly=NONE, Noclip=NONE, Sprint=NONE, ClickTP=NONE, Settings=NONE, Reset=NONE, FTP=K.F, Unsit=K.Z, SFly=NONE, ["Fly boost"]=NONE, ShiftLock=K.LeftShift, Freecam=NONE, Sit=NONE, ["Auto clicker"]=K.F6, ["Stare at"]=K.E}
local actions = {"Open","Fly","Noclip","Sprint","ClickTP","Settings","Reset","FTP","Unsit","SFly","Fly boost","ShiftLock","Freecam","Sit","Auto clicker","Stare at"}
local keys = table.clone(defaults)
local notifications, fg, bg, currentTab = true, WHITE, BLACK, "keys"
local rebinding
local flying, flySpeed, noclip, spinner, following, clickTp, savedPos = false, 50, false, nil, nil, false, nil
local clipped = {}
local cfSpeed = 0 -- extra studs/second (0 = off)

---------------- Unload the previous copy ----------------
local playerGui = player:WaitForChild("PlayerGui")
local coreGui = game:GetService("CoreGui")
-- Your executor's hidden folder inside CoreGui, if it has one (the safest place for windows)
local hiddenUi = nil
pcall(function()
	if type(exec.gethui) == "function" then
		local folder = exec.gethui()
		if typeof(folder) == "Instance" then hiddenUi = folder end
	end
end)
local oldHomes = {coreGui, playerGui}
if hiddenUi then table.insert(oldHomes, 1, hiddenUi) end
for _, place in ipairs(oldHomes) do
	pcall(function() -- only an executor may look inside CoreGui
		for _, old in ipairs(place:GetChildren()) do
			if old:IsA("ScreenGui") and old.Name == "CommandBar" then old:Destroy() end -- triggers its unload (see bottom)
		end
	end)
end
local connections = {}
local function track(connection) table.insert(connections, connection) end
-- ;lagcheck: how long each of the bar's per-frame jobs takes. Only measured while a lag check runs; otherwise
-- this is one extra function call.
local lagTimes -- nil when not measuring, else [job] = {seconds, times run}
local function timed(name, fn)
	return function(...)
		if not lagTimes then return fn(...) end
		local t = os.clock()
		local a, b, c = fn(...)
		local e = lagTimes[name]
		if not e then e = {0, 0}; lagTimes[name] = e end
		e[1], e[2] = e[1] + os.clock() - t, e[2] + 1
		return a, b, c
	end
end
track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function() -- the game can swap the camera while loading
	camera = workspace.CurrentCamera or camera
end))

---------------- UI ----------------
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder = "CommandBar", false, 1000
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
-- Puts a window in CoreGui: your executor's hidden folder first, then CoreGui itself, PlayerGui only if both are blocked
local function placeGui(screen)
	if hiddenUi and pcall(function() screen.Parent = hiddenUi end) and screen.Parent == hiddenUi then return "CoreGui" end
	if pcall(function() screen.Parent = coreGui end) and screen.Parent == coreGui then return "CoreGui" end
	screen.Parent = playerGui
	return "PlayerGui"
end
local guiHome = placeGui(gui)
local typing -- the text box you are typing in; Roblox doesn't always report the ones in CoreGui
gui.DescendantAdded:Connect(function(o)
	if not o:IsA("TextBox") then return end
	o.Focused:Connect(function() typing = o end)
	o.FocusLost:Connect(function() if typing == o then typing = nil end end)
end)
-- true while you are typing. A box that is gone or no longer focused is forgotten here, so keys and chat never stay blocked
local function isTyping()
	if typing and not (typing.Parent and typing:IsFocused()) then typing = nil end
	return typing ~= nil or UIS:GetFocusedTextBox() ~= nil
end

local function make(class, props, parent)
	local o: any = Instance.new(class)
	if o:IsA("GuiObject") then
		o.BackgroundColor3, o.BorderColor3, o.BorderSizePixel = BLACK, WHITE, 1
	end
	if class:match("^Text") then
		o.TextColor3, o.Font, o.TextSize = WHITE, Enum.Font.Code, 16
	end
	for k, v in pairs(props) do o[k] = v end
	if o:IsA("GuiObject") then
		o.BorderSizePixel = 0 -- UIStroke draws rounded borders instead
		local corner = Instance.new("UICorner")
		corner.CornerRadius, corner.Parent = UDim.new(0,8), o
		if props.BorderSizePixel ~= 0 then
			local stroke = Instance.new("UIStroke")
			stroke.Color, stroke.ApplyStrokeMode, stroke.Parent = WHITE, Enum.ApplyStrokeMode.Border, o
		end
	end
	o.Parent = parent
	return o
end

local bar = make("Frame", {Size=UDim2.new(0,420,0,40), Position=UDim2.new(0.5,-210,0.75,0), Visible=false}, gui)
local input = make("TextBox", {Size=UDim2.new(1,-50,1,0), Position=UDim2.new(0,10,0,0), BorderSizePixel=0,
	Text="", PlaceholderText="Type ;help to open settings", PlaceholderColor3=GRAY,
	ClearTextOnFocus=false, TextXAlignment=Enum.TextXAlignment.Left}, bar)
local gear = make("TextButton", {Size=UDim2.new(0,40,1,0), Position=UDim2.new(1,-40,0,0), Text="⚙", TextSize=24}, bar)
local status = make("TextLabel", {Size=UDim2.new(0,420,0,24), Position=UDim2.new(0.5,-210,0.75,-30), Visible=false, TextSize=14}, gui)
bar.ZIndex, status.ZIndex = 11, 10 -- always above the settings window, so you can click and type in it

local settings = make("Frame", {Size=UDim2.new(0,460,0,400), Position=UDim2.new(0.5,-230,0.5,-200), Visible=false, Active=true}, gui)
local titleBar = make("TextLabel", {Size=UDim2.new(1,-30,0,30), Text="Settings", Active=true}, settings)
;(function() -- drag the title bar to move the window
	local T = Enum.UserInputType
	local dragInput, dragStart, startPos
	titleBar.InputBegan:Connect(function(i)
		if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
			dragInput, dragStart, startPos = i, i.Position, settings.Position
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if not dragInput then return end
		if i == dragInput or (dragInput.UserInputType == T.MouseButton1 and i.UserInputType == T.MouseMovement) then
			local delta, screen, size = i.Position - dragStart, gui.AbsoluteSize, settings.AbsoluteSize
			local x = startPos.X.Scale * screen.X + startPos.X.Offset + delta.X
			local y = startPos.Y.Scale * screen.Y + startPos.Y.Offset + delta.Y
			settings.Position = UDim2.fromOffset(
				math.clamp(x, 0, math.max(0, screen.X - size.X)),
				math.clamp(y, 0, math.max(0, screen.Y - size.Y)))
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if dragInput and (i == dragInput or i.UserInputType == dragInput.UserInputType) then dragInput = nil end
	end))
end)()
local close = make("TextButton", {Size=UDim2.new(0,30,0,30), Position=UDim2.new(1,-30,0,0), Text="X"}, settings)
local keyTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(0,0,0,30), Text="Keybinds", TextSize=11}, settings)
local cmdTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(1/7,0,0,30), Text="Commands", TextSize=11}, settings)
local optTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(2/7,0,0,30), Text="Options", TextSize=11}, settings)
local customTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(3/7,0,0,30), Text="Customize", TextSize=11}, settings)
local terrainTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(4/7,0,0,30), Text="Baseplate", TextSize=11}, settings)
local autoTab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(5/7,0,0,30), Text="Auto exec", TextSize=11}, settings)
local mm2Tab = make("TextButton", {Size=UDim2.new(1/7,0,0,30), Position=UDim2.new(6/7,0,0,30), Text="MM2", TextSize=11}, settings)
local function page()
	return make("ScrollingFrame", {Size=UDim2.new(1,0,1,-80), Position=UDim2.new(0,0,0,60), -- room at the bottom for the resize corner
		AutomaticCanvasSize=Enum.AutomaticSize.Y, CanvasSize=UDim2.new(), ScrollBarThickness=8, ScrollBarImageTransparency=0, ScrollBarImageColor3=fg,
		ScrollingDirection=Enum.ScrollingDirection.Y}, settings) -- the bar takes your menu colors (see paintMenu)
end
local keyPage, cmdPage, optPage, customPage, terrainPage, autoPage, mm2Page, side = page(), page(), page(), page(), page(), page(), page(), page()
local openTerrain -- builds the Baseplate tab the first time you open it
local terrainTool, terrainSaved, terrainLoading
side.Size = UDim2.new(0,130,1,-80)
cmdPage.Size, cmdPage.Position = UDim2.new(1,-130,1,-80), UDim2.new(0,130,0,60)
make("UIListLayout", {Padding=UDim.new(0,2), SortOrder=Enum.SortOrder.LayoutOrder}, side)
local section, pick = "Menus and players", nil
make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder}, cmdPage)

local refreshKeys
local function paintTabs()
	for id, t in pairs({keys={keyTab,keyPage}, cmds={cmdTab,cmdPage}, opts={optTab,optPage}, custom={customTab,customPage}, terrain={terrainTab,terrainPage}, auto={autoTab,autoPage}, mm2={mm2Tab,mm2Page}}) do
		local on = id == currentTab
		t[2].Visible = on
		t[1].BackgroundColor3, t[1].TextColor3 = on and fg or bg, on and bg or fg
	end
	side.Visible = currentTab == "cmds"
	if side.Visible and pick then pick(section) end
end
local function showTab(name)
	rebinding, currentTab = nil, name
	refreshKeys()
	settings.Visible, bar.Visible = true, true -- opening settings or switching tabs brings the bar back
	paintTabs()
	if name == "terrain" then openTerrain() end
end
settings:GetPropertyChangedSignal("Visible"):Connect(function()
	if settings.Visible then return end
	rebinding = nil
	refreshKeys()
	if not input:IsFocused() then bar.Visible = false end
end)
input.Focused:Connect(function() rebinding = nil; refreshKeys() end) -- typing never counts as a keybind
keyTab.Activated:Connect(function() showTab("keys") end)
cmdTab.Activated:Connect(function() showTab("cmds") end)
optTab.Activated:Connect(function() showTab("opts") end)
customTab.Activated:Connect(function() showTab("custom") end)
terrainTab.Activated:Connect(function() showTab("terrain") end)
autoTab.Activated:Connect(function() showTab("auto") end)
mm2Tab.Activated:Connect(function() showTab("mm2") end)
close.Activated:Connect(function() settings.Visible = false end)
gear.Activated:Connect(function()
	if settings.Visible then settings.Visible = false else showTab("keys") end
end)

local keyButtons = {}
local function row(parent, i, text)
	return make("TextButton", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10+(i-1)*42), Text=text}, parent)
end
-- A Reset button to the right of a control, which gets narrower to make room for it
local function addReset(control, reset)
	local size = control.Size - UDim2.fromOffset(62, 0)
	control.Size = size
	local b = make("TextButton", {Size=UDim2.new(0,56,0,size.Y.Offset), Position=control.Position + UDim2.new(size.X.Scale,size.X.Offset+6,0,0),
		Text="Reset", TextSize=13}, control.Parent)
	b.Activated:Connect(reset)
	return b
end
refreshKeys = function()
	for action, b in pairs(keyButtons) do b.Text = action.." key: "..(keys[action] == NONE and "None" or keys[action].Name) end
end
for i, action in ipairs(actions) do
	local b = row(keyPage, i, "")
	keyButtons[action] = b
	b.Activated:Connect(function()
		local cancel = rebinding == action -- clicking the same keybind again cancels and removes its key
		rebinding = nil
		if cancel and action ~= "Open" then keys[action] = NONE end -- Open always keeps a key, or you couldn't open the bar
		refreshKeys()
		if not cancel then
			rebinding = action
			b.Text = "Press a key... (click again to "..(action == "Open" and "cancel)" or "remove)")
		end
	end)
end
row(keyPage, #actions + 1, "Reset all keybinds").Activated:Connect(function()
	keys, rebinding = table.clone(defaults), nil
	refreshKeys()
end)
refreshKeys()

local quietNotify = false -- true while auto exec turns things on
local function notify(msg)
	if not notifications or quietNotify then return end
	status.Text, status.Visible = msg, true
	task.delay(3, function() if status.Text == msg then status.Visible = false end end)
end

for _, action in ipairs(actions) do -- one keybind back to its default
	addReset(keyButtons[action], function()
		local key, old = defaults[action], keys[action]
		rebinding = nil
		if key ~= NONE and key ~= old then
			if keys.Open == key and old == NONE then -- never leave Open unbound
				refreshKeys()
				return notify(key.Name.." opens the bar - change the Open key first")
			end
			for other, k in pairs(keys) do -- swap if already used
				if k == key then keys[other] = old end
			end
		end
		keys[action] = key
		refreshKeys()
		return nil
	end)
end

---------------- Options ----------------
-- Click a row to step through its choices. The first choice is the default.
local options = {} -- every choice row by label, for auto-save

---------------- Resizing ----------------
-- Every window has a small // corner at its bottom right: drag it to change the size. Sizes are saved.
local Size: any = {windows = {}, live = {}} -- windows[id] = a scale, or {width, height} for the executor; live[id] = applies it to the open window
;(function()
	local T = Enum.UserInputType
	local pull -- {input, start, move}
	-- begin() runs when the corner is pressed and returns move(dx, dy), which gets how far you dragged since then
	Size.grip = function(frame, begin, props)
		local p = {Size=UDim2.fromOffset(20,16), Position=UDim2.new(1,-22,1,-18), Text="//", TextSize=10, AutoButtonColor=false, ZIndex=5}
		for k, v in pairs(props or {}) do p[k] = v end
		local grip = make("TextButton", p, frame)
		grip.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				pull = {input = i, start = i.Position, move = begin()}
			end
		end)
		return grip
	end
	track(UIS.InputChanged:Connect(function(i)
		if pull and (i == pull.input or (pull.input.UserInputType == T.MouseButton1 and i.UserInputType == T.MouseMovement)) then
			local delta = i.Position - pull.start
			pull.move(delta.X, delta.Y)
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if pull and (i == pull.input or i.UserInputType == pull.input.UserInputType) then pull = nil end
	end))
	local function room(frame) -- how big it can get before it leaves the screen
		local screen, pos = gui.AbsoluteSize, frame.AbsolutePosition
		return screen.X - pos.X, screen.Y - pos.Y
	end

	-- A command window: everything in it grows and shrinks together
	local MIN, MAX = 0.6, 3
	Size.window = function(id, frame, w, h)
		local scale = Instance.new("UIScale")
		scale.Parent = frame
		local function apply()
			local v = Size.windows[id]
			scale.Scale = type(v) == "number" and math.clamp(v, MIN, MAX) or 1
		end
		apply()
		if scale.Scale ~= 1 and frame.Position.X.Scale == 1 then -- opens against the right edge
			frame.Position = UDim2.new(1, -w * scale.Scale - 12, 0, frame.Position.Y.Offset)
		end
		Size.live[id] = apply
		Size.grip(frame, function()
			local from = scale.Scale
			local maxW, maxH = room(frame)
			local most = math.max(MIN, math.min(MAX, maxW / w, maxH / h))
			return function(dx, dy)
				Size.windows[id] = math.clamp(from + (dx / w + dy / h) / 2, MIN, most)
				apply()
			end
		end)
	end
	-- The executor: more room for text instead of bigger text
	Size.free = function(id, frame, w, h, minW, minH)
		local function apply()
			local v = Size.windows[id]
			local ok = type(v) == "table"
			frame.Size = UDim2.fromOffset(ok and math.max(v[1], minW) or w, ok and math.max(v[2], minH) or h)
		end
		apply()
		Size.live[id] = apply
		return Size.grip(frame, function()
			local from, maxW, maxH = frame.AbsoluteSize, room(frame)
			return function(dx, dy)
				Size.windows[id] = {math.floor(math.clamp(from.X + dx, minW, math.max(minW, maxW))), math.floor(math.clamp(from.Y + dy, minH, math.max(minH, maxH)))}
				apply()
			end
		end)
	end
	options["Window sizes"] = {
		get = function() return next(Size.windows) and Size.windows or nil end,
		set = function(v)
			Size.windows = {}
			for id, x in pairs(type(v) == "table" and v or {}) do
				if type(x) == "number" or (type(x) == "table" and tonumber(x[1]) and tonumber(x[2])) then Size.windows[id] = x end
			end
			for _, apply in pairs(Size.live) do apply() end
		end,
	}

	-- The settings window: bigger shows more; narrower than usual shrinks everything so it still fits
	local W, H, custom, center = 460, 400, nil, false -- custom: {width, height} once you change it; center: put it in the middle
	local scale = Instance.new("UIScale")
	scale.Parent = settings
	local function fit()
		local screen = gui.AbsoluteSize
		if screen.X < 100 or screen.Y < 100 then return end -- not measured yet
		if not custom then -- shrinks the whole window on a small screen (a phone) so all of it fits
			scale.Scale, settings.Size = math.min(1, (screen.X - 20) / W, (screen.Y - 20) / H), UDim2.fromOffset(W, H)
			if center then settings.Position, center = UDim2.new(0.5, -W * scale.Scale / 2, 0.5, -H * scale.Scale / 2), false end
			return
		end
		local w, h = math.min(custom[1], screen.X - 20), math.min(custom[2], screen.Y - 20)
		local s = math.min(1, w / W)
		scale.Scale, settings.Size = s, UDim2.fromOffset(w / s, h / s)
		if center then settings.Position, center = UDim2.new(0.5, -w / 2, 0.5, -h / 2), false end
	end
	fit()
	track(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
	Size.grip(settings, function()
		local from, maxW, maxH = settings.AbsoluteSize, room(settings)
		return function(dx, dy)
			custom = {math.floor(math.clamp(from.X + dx, 280, math.max(280, maxW))), math.floor(math.clamp(from.Y + dy, 200, math.max(200, maxH)))}
			fit()
		end
	end)
	options["Settings size"] = {
		get = function() return custom end,
		set = function(v)
			local w, h = type(v) == "table" and tonumber(v[1]), type(v) == "table" and tonumber(v[2])
			custom = w and h and {math.max(w, 280), math.max(h, 200)} or nil
			center = true -- so all of it is on the screen
			fit()
		end,
	}
end)()

local function option(parent, i, label, choices, apply)
	local n = 1
	local b = row(parent, i, label..": "..tostring(choices[1]))
	local function set(value)
		n = value ~= nil and table.find(choices, value) or 1
		b.Text = label..": "..tostring(choices[n])
		apply(choices[n])
	end
	b.Activated:Connect(function() set(choices[n % #choices + 1]) end)
	addReset(b, function() set(nil) end)
	options[label] = {get = function() return choices[n] end, set = set}
	return set
end

local look = {bg=BLACK, bg2=BLACK, text=WHITE, accent=WHITE, effect="None", shine=true, shineAll=true} -- command bar colors
local swatches = make("Frame", {Size=UDim2.new(1,-20,0,138), Position=UDim2.new(0,10,0,52), -- under Disable notifications

	BackgroundTransparency=1, BorderSizePixel=0}, customPage)
local function isMenu(o) -- the bar, its message box, the theme buttons and the Baseplate tab have their own colors
	return not (o == bar or o:IsDescendantOf(bar) or o == status or o:IsDescendantOf(status) or o:IsDescendantOf(swatches)
		or o:IsDescendantOf(terrainPage) or o.Name == "Shine" or (o.Parent and o.Parent.Name == "Shine"))
end
local menuTheme = "Match bar"
local function paintMenu()
	fg, bg = WHITE, BLACK
	if menuTheme == "White" then fg, bg = BLACK, WHITE end
	if menuTheme == "Match bar" then fg, bg = look.text, look.bg end
	for _, o in ipairs(gui:GetDescendants()) do
		if isMenu(o) then
			if o:IsA("GuiObject") then
				o.BackgroundColor3, o.BorderColor3 = bg, fg
				if not o:IsA("Frame") and not o:IsA("ScrollingFrame") and not o:IsA("ImageLabel") then o.TextColor3 = fg end
				if o:IsA("ScrollingFrame") then o.ScrollBarImageColor3 = fg end -- so you can see there's more
			elseif o:IsA("UIStroke") then
				o.Color = fg
			end
		end
	end
	paintTabs()
	local auto = options["Auto exec"]
	if auto then auto.paint() end
	if look.paintAll then look.paintAll() end -- the moving background, see Customize
end
option(optPage, 1, "Menu theme", {"Match bar","Black","White"}, function(v) menuTheme = v; paintMenu() end)
option(optPage, 2, "Fly speed", {50,100,200,25}, function(v) flySpeed = v end)
option(optPage, 3, "Notifications", {"On","Off"}, function(v)
	notifications = v == "On"
	if options.Notifications.changed then options.Notifications.changed() end -- the same switch in Customize
end)
option(optPage, 4, "Menu corners", {8,12,16,20,0,4}, function(v)
	for _, o in ipairs(gui:GetDescendants()) do
		if o:IsA("UICorner") and isMenu(o) then o.CornerRadius = UDim.new(0,v) end
	end
end)

---------------- Customize ----------------
local setTheme, openBar, loadSettings, autoSaveLoop
;(function()
	local barY, barW, barH, openStyle, tween = 0.02, 420, 40, "None", nil
	local sizedW, sizedH, barGrip -- the size you dragged the bar to (nil: what Bar width / Bar height say)
	local hint = input.PlaceholderText
	local barStroke, gearStroke = bar:FindFirstChildOfClass("UIStroke"), gear:FindFirstChildOfClass("UIStroke")
	local statusStroke = status:FindFirstChildOfClass("UIStroke")
	local gradient = make("UIGradient", {}, bar)
	input.BackgroundTransparency, gear.BackgroundTransparency = 1, 1 -- let the bar's background show through

	local function place()
		if tween then tween:Cancel(); tween = nil end
		bar.Size = UDim2.new(0,barW,0,barH)
		bar.Position = UDim2.new(0.5,-barW/2,barY,0)
		status.Size = UDim2.new(0,barW,0,24)
		status.Position = UDim2.new(0.5,-barW/2,barY,barH+8) -- below the bar
	end
	openBar = function()
		if bar.Visible then return end
		place()
		local goal = {Size=bar.Size, Position=bar.Position}
		if openStyle == "Slide" then
			bar.Position = UDim2.new(0.5,-barW/2,barY,-80)
		elseif openStyle == "Grow" then
			bar.Size, bar.Position = UDim2.new(0,60,0,barH), UDim2.new(0.5,-30,barY,0)
		end
		bar.Visible = true
		if openStyle ~= "None" then
			tween = TweenService:Create(bar, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
			tween:Play()
		end
	end

	-- The shine is two colors turning around on the bar, so it only shows when they are different enough. A theme whose
	-- colors are too close gets a brighter second one, but never so bright that the text gets hard to read.
	local function light(c) -- how bright a color looks, 0 to 1
		local function part(v) return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
		return 0.2126 * part(c.R) + 0.7152 * part(c.G) + 0.0722 * part(c.B)
	end
	local function readable(text, back)
		local a, b = light(text), light(back)
		return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05) >= 4.5
	end
	local function shiny(first, second, text, accent) -- the second color to use
		local best = second
		for _, toward in ipairs({accent, text}) do
			local from = best
			for i = 0, 20 do
				local c = from:Lerp(toward, i * 0.05)
				if i > 0 and not readable(text, c) then break end
				best = c
				if Vector3.new(c.R - first.R, c.G - first.G, c.B - first.B).Magnitude >= 0.4 then return best end -- like Galaxy
			end
		end
		return best
	end

	-- The same moving background behind every window. The window itself gets the moving colors, and everything in it that has
	-- the plain menu color turns see-through (buttons and boxes a little less, so they still look like buttons). Whatever has
	-- a color of its own, like the picked tab, players or gold rows, stays as it is.
	local panels: any = {} -- [window] = {gradient, uses the bar's colors instead of the menu's}
	local plain: any = {} -- [object] = true: everything in the windows that can turn see-through
	local backs: any = {} -- things that are text themselves (a gradient would color the text too) get a moving frame behind them
	local menuColors, barColors
	local function near(a, b) return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.002 end
	local function paintPanel(o)
		local p = panels[o]
		if not p then return end
		p[1].Enabled = look.shineAll
		p[1].Color = p[2] and barColors or menuColors
		o.BackgroundColor3 = look.shineAll and WHITE or p[2] and look.bg or bg -- white: the gradient supplies the real color
	end
	local function paintPlain(o)
		local p = o.Parent
		while p and not panels[p] do p = p.Parent end
		if not p then return end
		local clear = look.shineAll and near(o.BackgroundColor3, panels[p][2] and look.bg or bg)
			and not (o:IsA("TextLabel") and o.ZIndex > 1) -- a title on top of an outline has to cover it
		o.BackgroundTransparency = not clear and 0 or (o:IsA("TextButton") or o:IsA("TextBox")) and 0.6 or 1
	end
	look.paintAll = function()
		menuColors = ColorSequence.new(bg, menuTheme == "Match bar" and shiny(look.bg, look.bg2, look.text, look.accent) or shiny(bg, bg, fg, fg))
		barColors = ColorSequence.new(look.bg, shiny(look.bg, look.bg2, look.text, look.accent))
		for o in pairs(panels) do paintPanel(o) end
		for o in pairs(plain) do paintPlain(o) end
		for _, sync in ipairs(backs) do sync() end
	end
	look.addPanel = function(o, likeBar)
		if panels[o] then return end
		panels[o], plain[o] = {make("UIGradient", {}, o), likeBar}, nil
		o:GetPropertyChangedSignal("BackgroundColor3"):Connect(function() paintPanel(o) end)
		o.Destroying:Connect(function() panels[o] = nil end)
		paintPanel(o)
	end
	local function added(o)
		if not o:IsA("GuiObject") or panels[o] or plain[o] or o.Name == "Shine" then return end
		if o.Parent == gui and o:IsA("Frame") and o ~= bar and o.Name ~= "CommandBarStart" then return look.addPanel(o) end
		if o.Parent == gui or o.BackgroundTransparency ~= 0 or o:IsDescendantOf(swatches) then return end
		if o:IsDescendantOf(terrainPage) and not (o.Parent == terrainPage and o.Name == "Content") then return end -- its own colors
		plain[o] = true
		o:GetPropertyChangedSignal("BackgroundColor3"):Connect(function() paintPlain(o) end)
		o.Destroying:Connect(function() plain[o] = nil end)
		paintPlain(o)
		return nil
	end
	look.watch = function(screen)
		screen.DescendantAdded:Connect(added)
		for _, o in ipairs(screen:GetDescendants()) do added(o) end
	end
	look.addBack = function(o, likeBar)
		local back = make("Frame", {Name="Shine", BorderSizePixel=0, ZIndex=o.ZIndex - 1}, gui)
		local corner, mine = o:FindFirstChildOfClass("UICorner"), back:FindFirstChildOfClass("UICorner")
		local function sync()
			back.Visible = look.shineAll and o.Visible
			back.Size, back.Position, mine.CornerRadius = o.Size, o.Position, corner.CornerRadius
			o.BackgroundTransparency = look.shineAll and 1 or 0
		end
		for _, prop in ipairs({"Visible","Size","Position"}) do o:GetPropertyChangedSignal(prop):Connect(sync) end
		corner:GetPropertyChangedSignal("CornerRadius"):Connect(sync)
		table.insert(backs, sync)
		look.addPanel(back, likeBar)
		sync()
	end

	local boxes = {}
	local function paintBar()
		local bg2 = look.shine and shiny(look.bg, look.bg2, look.text, look.accent) or look.bg2
		bar.BackgroundColor3 = WHITE -- the gradient supplies the real color
		gradient.Color, gradient.Rotation = ColorSequence.new(look.bg, bg2), 0
		input.TextColor3, input.PlaceholderColor3 = look.text, look.text:Lerp(look.bg, 0.45)
		gear.TextColor3 = look.text
		if barGrip then barGrip.TextColor3 = look.text end
		barStroke.Color, gearStroke.Color, statusStroke.Color = look.accent, look.accent, look.accent
		barStroke.Transparency = 0
		status.BackgroundColor3, status.TextColor3 = look.bg, look.text
		for key, box in pairs(boxes) do box.Text = "#"..look[key]:ToHex():upper() end
		if menuTheme == "Match bar" then paintMenu() else look.paintAll() end
		if terrainTool then terrainTool.repaint() end
	end

	-- name, background, second background, text, outline, effect
	local themes = {
		{"Classic","000000","000000","FFFFFF","FFFFFF"}, {"Paper","FFFFFF","FFFFFF","000000","000000"},
		{"Stealth","1B1D21","101114","C9CDD3","3A3E45"}, {"Midnight","0B1030","1C2A66","DCE4FF","5B7CFF"},
		{"Ocean","00344D","006E8A","E0FBFF","35D6ED"}, {"Forest","10291A","23502F","E6F5E1","7CC36A"},
		{"Sunset","5A1846","B8432F","FFF0DC","FFB347"}, {"Candy","FFC2E2","8FC4FF","5A2450","FF5FB0"},
		{"Ice","E6F7FF","B5DFF5","12384D","5BB8E8"}, {"Gold","1A1405","4A3A0C","FFE9A8","D4AF37"},
		{"Crimson","240207","5E0A18","FFE1E4","FF2E4C"}, {"Hacker","000000","001A06","39FF6A","1FBF48"},
		{"Neon","0A0014","1A0033","7DFBFF","FF2BD6","Pulse"}, {"Galaxy","0D0626","4B1D7A","F0E4FF","A66BFF"},
		{"Lava","2B0500","A32A00","FFF0D6","FF7A1A"}, {"Rainbow","0E0E12","0E0E12","FFFFFF","FFFFFF","Rainbow outline"},
	}
	local setEffect
	local function useColors(bg1, bg2, text, accent, effect)
		look.bg, look.bg2, look.text, look.accent = bg1, bg2, text, accent
		setEffect(effect or "None") -- also repaints the bar
	end
	local function useTheme(t)
		useColors(Color3.fromHex(t[2]), Color3.fromHex(t[3]), Color3.fromHex(t[4]), Color3.fromHex(t[5]), t[6])
	end
	setTheme = function(name) -- used by ;theme
		for _, t in ipairs(themes) do
			if t[1]:lower() == (name or ""):lower() then useTheme(t); return true end
		end
		return nil
	end

	make("UIGridLayout", {CellSize=UDim2.new(0.25,-6,0,30), CellPadding=UDim2.new(0,6,0,6),
		SortOrder=Enum.SortOrder.LayoutOrder}, swatches)
	for i, t in ipairs(themes) do
		local b = make("TextButton", {Text=t[1], TextSize=14, LayoutOrder=i, AutoButtonColor=false,
			BackgroundColor3=WHITE, TextColor3=Color3.fromHex(t[4])}, swatches)
		b:FindFirstChildOfClass("UIStroke").Color = Color3.fromHex(t[5])
		-- a gradient on a button would tint its text too, so use the plain background color
		b.BackgroundColor3 = Color3.fromHex(t[2]):Lerp(Color3.fromHex(t[3]), 0.5)
		b.Activated:Connect(function() useTheme(t) end)
	end

	local line = 4.5 -- rows start under the theme buttons
	local function nextLine() line = line + 1; return line end
	local function textRow(label, text, done, reset)
		local y = 10 + (nextLine()-1)*42
		make("TextLabel", {Size=UDim2.new(0.35,-14,0,34), Position=UDim2.new(0,10,0,y), Text=label}, customPage)
		local box = make("TextBox", {Size=UDim2.new(0.65,-14,0,34), Position=UDim2.new(0.35,4,0,y), Text=text,
			ClearTextOnFocus=false, ClipsDescendants=true}, customPage)
		box.FocusLost:Connect(function() done(box.Text) end)
		addReset(box, function() reset(box) end)
		return box
	end
	local resets = {}
	local function choice(label, choices, apply)
		local set = option(customPage, nextLine(), label, choices, apply)
		table.insert(resets, set)
		return set
	end

	row(customPage, nextLine(), "Random colors").Activated:Connect(function()
		local h = math.random()
		useColors(Color3.fromHSV(h,0.8,0.15), Color3.fromHSV((h+0.12)%1,0.8,0.4),
			Color3.fromHSV(h,0.12,1), Color3.fromHSV((h+0.5)%1,0.7,1), look.effect)
	end)
	for _, c in ipairs({{"bg","Background"},{"bg2","Background 2"},{"text","Text color"},{"accent","Outline color"}}) do
		local key = c[1]
		local default = look[key]
		boxes[key] = textRow(c[2], "", function(text)
			local ok, color = pcall(Color3.fromHex, (text:gsub("%s", "")))
			if ok and color then look[key] = color else notify("Use a hex color like #FF8800") end
			paintBar()
		end, function()
			look[key] = default
			paintBar()
		end)
	end
	setEffect = choice("Effect", {"None","Rainbow outline","Rainbow text","Pulse"}, function(v)
		look.effect = v
		paintBar()
	end)
	local SHINE = {"Bar and menus","Bar only","Off"}
	choice("Shine", SHINE, function(v) -- works with every theme and effect
		look.shine, look.shineAll = v ~= "Off", v == SHINE[1]
		paintBar()
	end)
	choice("Font", {"Code","Gotham","GothamBold","Arcade","SciFi","Fantasy","Cartoon","Bangers","FredokaOne","Michroma"}, function(v)
		input.Font, status.Font = Enum.Font[v], Enum.Font[v]
	end)
	choice("Text size", {16,20,24,12}, function(v) input.TextSize = v end)
	choice("Text align", {"Left","Center","Right"}, function(v) input.TextXAlignment = Enum.TextXAlignment[v] end)
	choice("See-through", {"0%","25%","50%","75%","100%"}, function(v)
		bar.BackgroundTransparency = (tonumber(v:match("%d+")) or 0) / 100
	end)
	choice("Outline size", {1,2,3,4,0}, function(v)
		barStroke.Enabled, gearStroke.Enabled = v > 0, v > 0
		barStroke.Thickness = math.max(v, 1)
	end)
	choice("Bar corners", {8,14,30,0,4}, function(v)
		for _, o in ipairs({bar, gear, status}) do o:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0,v) end
	end)
	choice("Bar position", {"Top","Middle","Bottom"}, function(v)
		barY = ({Bottom=0.75, Middle=0.45, Top=0.02})[v]; place()
	end)
	choice("Bar width", {420,560,300}, function(v) barW, sizedW = v, nil; place() end)
	choice("Bar height", {40,50,60,32}, function(v) barH, sizedH = v, nil; place() end)
	choice("Open animation", {"None","Slide","Grow"}, function(v) openStyle = v end)
	local hintBox = textRow("Hint text", hint, function(text) input.PlaceholderText = text end,
		function(box) input.PlaceholderText, box.Text = hint, hint end)
	do -- the same switch as Notifications in Options, so they always agree
		local mute = row(customPage, 1, "") -- at the very top
		local both = options.Notifications
		both.changed = function() mute.Text = "Disable notifications: "..(notifications and "Off" or "On") end
		both.changed()
		mute.Activated:Connect(function() both.set(notifications and "Off" or "On") end)
		addReset(mute, function() both.set(nil) end)
		table.insert(resets, both.set)
	end
	row(customPage, nextLine(), "Reset customization").Activated:Connect(function()
		for _, set in ipairs(resets) do set(nil) end
		input.PlaceholderText, hintBox.Text = hint, hint
		setTheme("Classic")
	end)
	place()
	look.paintAll()
	look.watch(gui)
	look.addBack(status, true)
	paintBar()

	-- Hide the bar when nothing has been typed for a while
	local hideAfter, lastActive = 5, os.clock()
	local function active() lastActive = os.clock() end
	option(optPage, 5, "Auto-hide bar", {"5 seconds","10 seconds","3 seconds","Off"}, function(v)
		hideAfter = tonumber(v:match("%d+")) -- nil when Off
		active()
	end)
	barGrip = Size.grip(bar, function() -- drag the corner of the bar itself; it stays centered, so it grows on both sides
		local w, h, screen = barW, barH, gui.AbsoluteSize
		return function(dx, dy)
			barW = math.floor(math.clamp(w + dx * 2, 200, math.max(200, screen.X - 20)))
			barH = math.floor(math.clamp(h + dy, 28, 120))
			sizedW, sizedH = barW, barH
			place()
			active()
		end
	end, {Name="BarGrip", Text="", Size=UDim2.fromOffset(12,12), Position=UDim2.new(1,-12,1,-12), BackgroundTransparency=1, BorderSizePixel=0}) -- invisible
	options["Bar size"] = {
		get = function() return (sizedW or sizedH) and {sizedW or barW, sizedH or barH} or nil end,
		set = function(v)
			if type(v) == "table" and tonumber(v[1]) and tonumber(v[2]) then
				local screen = gui.AbsoluteSize.X
				local most = screen > 100 and math.max(200, screen - 20) or math.huge -- the screen may not be measured yet
				barW, barH = math.clamp(tonumber(v[1]) or 420, 200, most), math.clamp(tonumber(v[2]) or 40, 28, 120)
				sizedW, sizedH = barW, barH
				place()
			else
				for _, label in ipairs({"Bar width","Bar height"}) do options[label].set(options[label].get()) end
			end
		end,
	}
	row(optPage, 15, "Reset all sizes").Activated:Connect(function()
		for _, label in ipairs({"Window sizes","Settings size","Bar size"}) do options[label].set(nil) end
		notify("Sizes reset")
	end)
	row(optPage, 14, "Reset options").Activated:Connect(function()
		for _, label in ipairs({"Menu theme","Fly speed","Notifications","Menu corners","Auto-hide bar","Anti-fling","ESP chams","ESP outline","ESP names","ESP health","ESP transparent","ESP team colors","Command windows"}) do options[label].set(nil) end
		notify("Options reset")
	end)
	bar:GetPropertyChangedSignal("Visible"):Connect(active)
	input:GetPropertyChangedSignal("Text"):Connect(active)
	input.Focused:Connect(active)

	---------------- Auto-save ----------------
	-- Everything you change is kept in one StringValue, Workspace > CommandBarSettings.
	-- Roblox clears that when you leave, so CommandBarServer also stores it for next time.
	local SAVE_NAME = "CommandBarSettings"
	local remote -- set once your saved settings were loaded; nothing is sent before that
	local function problem(msg, detail)
		warn("[CommandBar] "..msg..(detail and " ("..tostring(detail)..")" or ""))
		notify(msg)
	end
	local function snapshot()
		local data = {options={}, colors={}, keys={}, hint=input.PlaceholderText}
		for label, o in pairs(options) do data.options[label] = o.get() end
		for key in pairs(boxes) do data.colors[key] = look[key]:ToHex() end
		for action, key in pairs(keys) do data.keys[action] = key.Name end
		return HttpService:JSONEncode(data)
	end
	local function applySettings(json)
		local ok, data = pcall(function() return HttpService:JSONDecode(json) end)
		if not ok or type(data) ~= "table" then return end
		for key in pairs(boxes) do
			local good, color = pcall(function() return Color3.fromHex(data.colors[key]) end)
			if good and color then look[key] = color end
		end
		-- Saved before the menus had the moving background: Black was simply the usual menu theme then, now it is Match bar
		if type(data.options) == "table" and data.options["Menu theme"] == "Black" and not table.find(SHINE, data.options.Shine) then
			data.options["Menu theme"] = nil
		end
		for label, o in pairs(options) do
			local value = data.options and data.options[label]
			if value ~= nil then o.set(value) end
		end
		local barSize = data.options and data.options["Bar size"]
		if barSize then options["Bar size"].set(barSize) end -- last, because Bar width and Bar height undo it
		if type(data.hint) == "string" then input.PlaceholderText, hintBox.Text = data.hint, data.hint end
		for _, action in ipairs(actions) do
			local good, key = pcall(function() return K[data.keys[action]] end)
			if good and key and not (action == "Open" and key == NONE) then keys[action] = key end
		end
		refreshKeys()
		paintBar()
	end
	loadSettings = function()
		local saved = workspace:FindFirstChild(SAVE_NAME) -- only there if the script already ran this visit
		if saved then applySettings(saved.Value) end
		task.spawn(function() -- the server can take a moment, so don't hold up everything else
			local found = ReplicatedStorage:WaitForChild("CommandBarSave", 10)
			if not found then return problem("Not saving: CommandBarServer is missing") end
			local sent, ok, result = pcall(function() return found:InvokeServer("load") end)
			if not (sent and ok) then return problem("Not saving: see Output (F9)", sent and result or ok) end
			if not saved and result then applySettings(result) end
			remote = found
			return nil
		end)
	end
	autoSaveLoop = function() -- checks once a second and only writes when something changed
		local last, lastSent
		while gui.Parent do
			local saved, json = workspace:FindFirstChild(SAVE_NAME), snapshot()
			if not saved then
				saved = Instance.new("StringValue")
				saved.Name, saved.Value, saved.Parent = SAVE_NAME, json, workspace
			elseif json ~= last then
				saved.Value = json
			end
			last = json
			if remote and json ~= lastSent then
				local sent, ok = pcall(function() return remote:InvokeServer("save", json) end)
				if sent and ok then lastSent = json end -- otherwise it tries again next second
			end
			task.wait(1)
		end
	end

	-- Executor auto-save: CommandBarSettings.json in the executor's workspace folder
	if type(exec.writefile) == "function" and type(exec.readfile) == "function" then
		local SAVE_FILE = "CommandBarSettings.json"
		loadSettings = function()
			local ok, json = pcall(exec.readfile, SAVE_FILE) -- fails the first time, no file yet
			if ok and type(json) == "string" then applySettings(json) end
		end
		autoSaveLoop = function()
			local last, warned
			while gui.Parent do
				local json = snapshot()
				if json ~= last then
					local ok, err = pcall(exec.writefile, SAVE_FILE, json)
					if ok then
						last, warned = json, false
					elseif not warned then
						warned = true
						problem("Not saving: can't write the file", err)
					end
				end
				task.wait(1)
			end
		end
	end

	track(RunService.RenderStepped:Connect(timed("Bar effects", function()
		local t = os.clock()
		if look.shineAll then
			for o, p in pairs(panels) do
				if o.Visible then p[1].Rotation = t*60%360 end
			end
		end
		if not bar.Visible then return end
		if hideAfter and t - lastActive >= hideAfter then
			input:ReleaseFocus()
			input.Text, bar.Visible = "", false
			return
		end
		if look.effect == "Rainbow outline" then
			local c = Color3.fromHSV(t*0.2%1, 0.8, 1)
			barStroke.Color, gearStroke.Color = c, c
		elseif look.effect == "Rainbow text" then
			input.TextColor3 = Color3.fromHSV(t*0.2%1, 0.7, 1)
		elseif look.effect == "Pulse" then
			barStroke.Transparency = 0.4 + 0.4*math.sin(t*4)
		end
		if look.shine then gradient.Rotation = t*60%360 end
	end)))
end)()

---------------- Helpers ----------------
local function char() return player.Character end
local function hum() return char() and char():FindFirstChildOfClass("Humanoid") end
local function root() return char() and char():FindFirstChild("HumanoidRootPart") end

-- Everyone else whose display name or username matches, best match first (empty: everyone)
local function matchPlayers(text)
	text = (text or ""):lower():gsub("^@", "")
	local list, rank = {}, {}
	for _, p in ipairs(Players:GetPlayers()) do
		local user, display = p.Name:lower(), p.DisplayName:lower()
		local at = math.min(user:find(text, 1, true) or math.huge, display:find(text, 1, true) or math.huge)
		if p ~= player and at < math.huge then
			rank[p] = user == text and 1 or display == text and 2 or at == 1 and 3 or 4
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		if rank[a] ~= rank[b] then return rank[a] < rank[b] end
		if a.DisplayName:lower() ~= b.DisplayName:lower() then return a.DisplayName:lower() < b.DisplayName:lower() end
		return a.Name:lower() < b.Name:lower()
	end)
	return list
end
local function find(name)
	if not name or name == "" then return end
	return matchPlayers(name)[1]
end

local function tpTo(p)
	local target = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if target and root() then
		char():PivotTo(target.CFrame * CFrame.new(0,0,3))
		return true
	end
	return nil
end

local flyNoclip = false -- noclip was turned on by ;sfly, so it goes off with it
local function setNoclip(on)
	noclip, flyNoclip = on, false
	if not on then
		for part in pairs(clipped) do part.CanCollide = true end
		clipped = {}
	end
end

-- ;fly keeps you upright; ;sfly ("superman") lies flat, passes through walls and boosts while you hold left click.
-- Holding the Fly boost key boosts either one.
local fly = {style = "normal", boost = 1.5} -- plus the parts of the current flight; boost: how much faster a boost flies
local freecam = {on = false, speed = 60} -- ;freecam (set() is filled in further down)
local function endFlight() -- removes everything a flight added
	for _, name in ipairs({"gyro","push","animation"}) do
		if fly[name] then fly[name]:Destroy() end
		fly[name] = nil
	end
	if fly.track then fly.track:Stop(0.1); fly.track = nil end
	if fly.animate and fly.animate.Parent then fly.animate.Disabled = fly.animateWas end
	fly.animate, fly.pose = nil, nil
	if flyNoclip then setNoclip(false) end
end
local function setFly(on, style)
	local was, h, r = flying, hum(), root()
	endFlight()
	flying = on and h ~= nil and r ~= nil and h.Health > 0
	if flying then
		fly.style = style or fly.style
		if h.SeatPart then h.Sit = false end -- don't take the seat along
		h.PlatformStand, h.AutoRotate = true, false
		fly.speed, fly.facing = Vector3.zero, r.CFrame
		fly.gyro = make("BodyGyro", {Name="CommandBarGyro", P=90000, MaxTorque=Vector3.new(9e9,9e9,9e9), CFrame=r.CFrame}, r)
		fly.push = make("BodyVelocity", {Name="CommandBarFly", MaxForce=Vector3.new(9e9,9e9,9e9), Velocity=Vector3.zero}, r)
		if fly.style == "superman" then
			local animate = char():FindFirstChild("Animate")
			if animate then
				fly.animate, fly.animateWas = animate, animate.Disabled
				animate.Disabled = true
			end
			local animator = h:FindFirstChildOfClass("Animator")
			for _, track in ipairs(animator and animator:GetPlayingAnimationTracks() or {}) do track:Stop() end
			if not noclip then setNoclip(true); flyNoclip = true end
		end
	elseif h then
		h.PlatformStand = false
		if was then
			h.AutoRotate = true
			if h.Health > 0 then h:ChangeState(Enum.HumanoidStateType.GettingUp) end
			if r then r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero end
		end
	end
end
local function supermanPose(forward)
	if fly.pose == forward then return end
	fly.pose = forward
	if fly.track then fly.track:Stop(0.1); fly.track = nil end
	if fly.animation then fly.animation:Destroy() end
	fly.animation = Instance.new("Animation")
	fly.animation.AnimationId = forward and "rbxassetid://10714177846" or "rbxassetid://10714347256"
	local ok, track = pcall(function()
		local animator = hum():FindFirstChildOfClass("Animator") or make("Animator", {}, hum())
		return animator:LoadAnimation(fly.animation)
	end)
	if ok and track then -- one frozen frame of the animation is the pose
		fly.track = track
		track:Play(0.1, 1, 0)
		track.TimePosition = forward and 4.65 or 4
	end
end
local function flyStep(dt)
	local h, r = hum(), root()
	if not (h and r and fly.push and fly.push.Parent == r) or h.Health <= 0 then return setFly(false) end
	h.PlatformStand = true
	local superman, cf = fly.style == "superman", camera.CFrame
	local forward, side, up = 0, 0, 0
	if not isTyping() then
		local function down(k) return UIS:IsKeyDown(K[k]) and 1 or 0 end
		forward, side = down("W") - down("S"), down("D") - down("A")
		up = down("Space") - down("LeftControl")
		if forward == 0 and side == 0 and h.MoveDirection.Magnitude > 0.1 then -- phone joystick or controller
			local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
			if flat.Magnitude > 0.01 then forward = h.MoveDirection:Dot(flat.Unit) end
			side = h.MoveDirection:Dot(cf.RightVector)
		end
	end
	local dir = cf.LookVector * forward + cf.RightVector * side + Vector3.yAxis * up
	if superman then dir += Vector3.yAxis * (0.2 * forward) end
	local want = Vector3.zero
	if dir.Magnitude > 0.05 then
		local boostKey = keys["Fly boost"]
		fly.boosting = (superman and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1))
			or (boostKey ~= NONE and fly.windowOpen and not isTyping() and UIS:IsKeyDown(boostKey)) -- the key only boosts while the fly window is open
		want = dir.Unit * math.min(dir.Magnitude, 1) * flySpeed * (fly.boosting and fly.boost or 1)
	else
		fly.boosting = false -- a boost only counts while you move
		if superman then want = Vector3.yAxis * (math.sin(os.clock()) * 0.5) end -- hovers gently
	end
	local smooth = 1 - (superman and 0.9 or 0.75) ^ (dt * 60)
	fly.speed = fly.speed:Lerp(want, smooth)
	fly.push.Velocity = fly.speed
	if superman then
		local pitch = forward > 0.1 and -90 or -45 * math.min(forward, 0)
		fly.facing = fly.facing:Lerp(cf * CFrame.Angles(math.rad(pitch), 0, 0), smooth)
		supermanPose(forward > 0.1)
	else
		local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
		if flat.Magnitude > 0.01 then fly.facing = CFrame.lookAt(Vector3.zero, flat) end
	end
	fly.gyro.CFrame = fly.facing
	return nil
end

local function unspin()
	if spinner then spinner:Destroy(); spinner = nil end
end

---------------- Character parts ----------------
-- The parts of a character, reused for half a second instead of searched for again every frame
-- (searching every character every frame made a lot of garbage and lag).
local partCache, nextPrune = {}, 0 -- [model] = {when it was made, its BaseParts}
local function bodyParts(model)
	local now = os.clock()
	local c = partCache[model]
	if c and now - c[1] < 0.5 then return c[2] end
	local parts = {}
	for _, o in ipairs(model:GetDescendants()) do
		if o:IsA("BasePart") then parts[#parts + 1] = o end
	end
	partCache[model] = {now, parts}
	if now >= nextPrune then -- forget characters that are gone
		nextPrune = now + 5
		for m in pairs(partCache) do
			if not m.Parent then partCache[m] = nil end
		end
	end
	return parts
end

---------------- Anti-fling ----------------
-- Other players can't push you, and if something still launches you it puts you back
local antiFling, ghosted, safeSpot, nextTidy, fakeFlingUntil = false, {}, nil, 0, 0 -- ghosted: their parts that had collision on; fakeFlingUntil: ;fakefling is throwing you
local function setAntiFling(on)
	antiFling, safeSpot = on, nil
	if not on then
		for part in pairs(ghosted) do part.CanCollide = true end
		ghosted = {}
	end
end
option(optPage, 6, "Anti-fling", {"Off","On"}, function(v) setAntiFling(v == "On") end)

local function antiFlingStep(ignoreSpeed)
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and p.Character then
			for _, part in ipairs(bodyParts(p.Character)) do
				if part.CanCollide then
					ghosted[part] = true
					part.CanCollide = false
				end
			end
		end
	end
	if os.clock() >= nextTidy then -- forget parts of characters that are gone
		nextTidy = os.clock() + 10
		for part in pairs(ghosted) do
			if not part.Parent then ghosted[part] = nil end
		end
	end
	local h, r = hum(), root()
	if ignoreSpeed or not (h and r) or h.Health <= 0 or h.Sit or r.Anchored then safeSpot = nil; return end
	local v = r.AssemblyLinearVelocity
	local sideways = Vector3.new(v.X, 0, v.Z).Magnitude
	-- far above anything your own speed and jump can do; falling down fast is normal, so that is left alone
	local flung = sideways > math.max(300, h.WalkSpeed * 2) or v.Y > math.max(300, h.JumpPower * 2)
		or (not spinner and r.AssemblyAngularVelocity.Magnitude > 100)
	if not flung then
		safeSpot = r.CFrame
	else
		r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		if safeSpot then r.CFrame = safeSpot end
	end
end

antiFlingStep = timed("Anti-fling", antiFlingStep)

---------------- Endless floor ----------------
-- 5x5 huge tiles around you. Walking onto another tile moves the far ones ahead of you, never the ones near you.
local TILE, ACROSS = 2048, 5
local floorTiles, floorTop, floorX, floorZ = {}, 0, nil, nil
local floorGone = -math.huge -- when the last floor was removed
local function clearFloor()
	if #floorTiles > 0 then floorGone = os.clock() end
	for _, tile in ipairs(floorTiles) do tile:Destroy() end
	floorTiles, floorX, floorZ = {}, nil, nil
end
local function moveFloor()
	if #floorTiles == 0 or not root() then return end
	local pos = root().CFrame.Position
	local x, z = math.floor(pos.X / TILE + 0.5), math.floor(pos.Z / TILE + 0.5)
	if x == floorX and z == floorZ then return end
	floorX, floorZ = x, z
	for i, tile in ipairs(floorTiles) do
		local col, line = (i-1) % ACROSS, math.floor((i-1) / ACROSS)
		local left, back = x - ACROSS // 2, z - ACROSS // 2
		-- the one spot around you that this tile can take (its column and line never change)
		local tx, tz = left + (col - left) % ACROSS, back + (line - back) % ACROSS
		tile.CFrame = CFrame.new(tx * TILE, floorTop - 8, tz * TILE)
	end
end
local floorColor = Color3.fromRGB(86,140,60)
local function grassFloor(higher) -- higher: studs above your feet
	clearFloor()
	local r, leg = root(), char():FindFirstChild("Left Leg")
	local feet = r.CFrame.Position.Y - r.Size.Y/2 - hum().HipHeight - (leg and leg.Size.Y or 0)
	-- Just above the ground you stand on, so it covers the map's own baseplate.
	-- Standing on the floor being replaced: same height again, or it would climb every time.
	if not (os.clock() - floorGone < 0.5 and math.abs(feet - floorTop) < 0.15) then
		floorTop = feet + 0.2 + (higher or 0)
	end
	for i = 1, ACROSS * ACROSS do
		floorTiles[i] = make("Part", {Name="CommandBarFloor", Anchored=true, Size=Vector3.new(TILE,16,TILE),
			Color=floorColor, Material=Enum.Material.Grass})
	end
	moveFloor()
	for _, tile in ipairs(floorTiles) do tile.Parent = workspace end
end
-- What the Baseplate tab uses, so its Grass and ;infbaseplate are the same floor
local floorControl = {
	isOn = function() return #floorTiles > 0 end,
	on = function(higher)
		if not (hum() and root()) then return false end
		grassFloor(higher)
		return true
	end,
	off = clearFloor,
	top = function() return floorTop end,
		-- moves the floor to a height (drop uses it); the floor keeps following you from there
		setTop = function(top)
			if #floorTiles == 0 then return end
			floorTop = top
			floorX, floorZ = nil, nil -- so moveFloor places the tiles again
			moveFloor()
		end,
	color = function(color)
		floorColor = color
		for _, tile in ipairs(floorTiles) do tile.Color = color end
	end,
}

---------------- Baseplate tab ----------------
-- The Terrain Converter script, inside the settings window instead of its own.
-- A function of its own, because Luau allows only 200 locals in one.
local function loadTerrain(page, saved, floor, onUnload)
	local terrain = workspace:WaitForChild("Terrain")
	local isTouch = UIS.TouchEnabled

	local env = _G
	if type(env.TerrainGUIUnload) == "function" then env.TerrainGUIUnload() end

	-- ============================================================
	-- CLEAN UP A PREVIOUS RUN
	-- ============================================================

	if env.TerrainGUIConns then
		for _, c in ipairs(env.TerrainGUIConns) do
			pcall(function() c:Disconnect() end)
		end
	end
	env.TerrainGUIConns = {}
	if env.TerrainAutoConverter then
		pcall(function() env.TerrainAutoConverter:Disconnect() end)
		env.TerrainAutoConverter = nil
	end
	local function track(conn)
		table.insert(env.TerrainGUIConns, conn)
		return conn
	end

	-- All spawned grass pieces live in this folder
	local oldGrass = workspace:FindFirstChild("TerrainGrassBlades")
	if oldGrass then oldGrass:Destroy() end
	local grassFolder = Instance.new("Folder")
	grassFolder.Name = "TerrainGrassBlades"
	grassFolder.Parent = workspace

	-- Remembers local baseplate visibility for exact restoration
	env.TerrainOrigTrans = {} -- not a weak table: Roblox can drop parts from those while they still exist
	local origTrans = env.TerrainOrigTrans

	-- ============================================================
	-- SETTINGS
	-- ============================================================

	local CHUNK         = 128                       -- ground is generated in squares this wide
	local FILL_DEPTH    = 8                         -- ground layer thickness
	local AMP_MAX       = 8                         -- deepest bump any Chop setting can make
	local BUDGET        = 0.004                     -- max seconds of terrain work per frame

	-- Optional small grass pieces; native grass texture is the default
	local GRASS_SIZE      = Vector3.new(0.08, 0.24, 0.08)           -- size of each grass piece
	local GRASS_COLOR     = Color3.fromRGB(86, 140, 60)        -- same green as ;infbaseplate
	local PLATE_COLOR     = Color3.fromRGB(99, 95, 98)         -- #635F62
	local GRASS_PER_CHUNK = isTouch and 45 or 80               -- pieces per 128x128 square
	local GRASS_RADIUS    = isTouch and 100 or 160             -- grass pieces only exist this close to you

	-- Drop = how far the actual baseplates and generated terrain move down from their original height
	local MAX_DROP = 1000 -- maximum custom drop in studs
	-- Chop = how bumpy grass is. Bumps only dip DOWN from the level top, so nothing pokes above the floor.
	local CHOPS = {
		{ name = "Off",  amp = 0, scale = 48, cell = 16 },
		{ name = "Low",  amp = 2, scale = 48, cell = 16 },
		{ name = "Med",  amp = 4, scale = 32, cell = 16 },
		{ name = "High", amp = 7, scale = 22, cell = 8  },
	}
	local UNLOAD_MARGIN = 768                       -- ground this far past your range gets removed
	local RMIN          = 256
	local RMAX          = isTouch and 2000 or 4000  -- slider limits (studs)
	local DEFAULT_RANGE = isTouch and 800 or 1500
	local DEFAULT_DROP  = 2.2

	-- ============================================================
	-- MATERIALS (all are real terrain materials, so FillBlock works)
	-- ============================================================

	local MATS = {
		{ label = "Grass",          mat = Enum.Material.Grass,    color = GRASS_COLOR   },
		{ label = "Smooth Plastic", partMat = Enum.Material.SmoothPlastic, mat = Enum.Material.Concrete, color = Color3.fromRGB(185, 183, 180) },
		{ label = "Plastic",        partMat = Enum.Material.Plastic, mat = Enum.Material.Pavement, color = Color3.fromRGB(170, 168, 165) },
		{ label = "Sand",           mat = Enum.Material.Sand,     color = Color3.fromRGB(198, 172, 120) },
		{ label = "Clear",          mat = nil,                    color = Color3.fromRGB(100, 180, 220) },
		{ label = "Diamond", partMat = Enum.Material.DiamondPlate, mat = Enum.Material.Glacier, color = Color3.fromRGB(200, 225, 240) },
	    { label = "Wood Planks", mat = Enum.Material.WoodPlanks, color = Color3.fromRGB(172,148,108) },
	    { label = "Brick", mat = Enum.Material.Brick, color = Color3.fromRGB(138,97,73) },
	    { label = "Cobblestone", mat = Enum.Material.Cobblestone, color = Color3.fromRGB(134,134,118) },
	    { label = "Rock", mat = Enum.Material.Rock, color = Color3.fromRGB(99,100,102) },
	    { label = "Snow", mat = Enum.Material.Snow, color = Color3.fromRGB(235,253,255) },
	    { label = "Asphalt", mat = Enum.Material.Asphalt, color = Color3.fromRGB(80,84,84) },
	    { label = "Ice", mat = Enum.Material.Ice, color = Color3.fromRGB(204,210,223) },
	    { label = "Mud", mat = Enum.Material.Mud, color = Color3.fromRGB(121,112,98) },
	}

	-- ============================================================
	-- STATE
	-- ============================================================

	local unloaded = false
	local state: any = {
		material = Enum.Material.Grass,
		label = "Grass",
		range = DEFAULT_RANGE,
		active = false,        -- true while ground is being generated
		cleared = false,       -- true after switching OFF
		decor = false,          -- optional fine grass pieces (off by default)
		drop = DEFAULT_DROP,   -- default drop in studs; editable in GUI
		chopIdx = 1,           -- CHOPS[1] = flat ground
		floorY = 0,            -- height of the floor you stand on
		topY = 0,              -- height of the level ground top (bumps dip below this)
		hadPlate = false,
		needHide = true,
	}
	local grassColor, displayColor = GRASS_COLOR, GRASS_COLOR
	local baseplateColor = PLATE_COLOR
	local manualBaseplateColor = PLATE_COLOR
	local useOriginalPlateColors = false
	local originalPlateMaterials = {}
	local colorTarget = "Baseplates"
	local function target() return state.material == Enum.Material.Grass and "Grass" or colorTarget end
	-- Grass without bumps is the command bar's endless floor; everything else is terrain
	local function usesFloor() return state.material == Enum.Material.Grass and CHOPS[state.chopIdx].amp == 0 end
	local syncPicker -- shows the right color in the picker after the material changed
	local originalPlateColors = {}
	local rainbow = false

	-- Your saved choices from last time
	local startIdx = 1
	saved = type(saved) == "table" and saved or {}
	for i, m in ipairs(MATS) do
		if m.label == saved.material then startIdx, state.material, state.label = i, m.mat, m.label end
	end
	if type(saved.range) == "number" then state.range = math.clamp(saved.range, RMIN, RMAX) end
	if type(saved.drop) == "number" then state.drop = math.clamp(saved.drop, 0, MAX_DROP) end
	if CHOPS[saved.chop] then state.chopIdx = saved.chop end
	state.decor = saved.blades == true
	do
		local ok, color = pcall(Color3.fromHex, saved.plateColor)
		if ok and color then baseplateColor, manualBaseplateColor = color, color end
		ok, color = pcall(Color3.fromHex, saved.grassColor)
		if ok and color then grassColor, displayColor = color, color end
	end

	local originalColors = {}
	for _, m in ipairs(MATS) do
	 if m.mat then originalColors[m.mat] = terrain:GetMaterialColor(m.mat) end
	end
	local plates = {}          -- set of baseplate parts: part -> true
	local originalPlateCFrames = {}
	local built = {}           -- chunk key -> { x, y, z, mat }
	local builtCount = 0
	local grass = {}           -- chunk key -> { folder, x, z, amp, top, chop }
	local queue, qi = {}, 1    -- pending work, nearest chunks first
	local dirty, announce = false, false
	local lastFocus = nil
	local planTimer, statusTimer = 0, 0

	-- ============================================================
	-- GUI
	-- ============================================================

	-- Colors, made from the command bar's theme. Every one is nudged by an invisible amount,
	-- so repaint() can tell which of them an object is using (and never touches picked colors).
	local C = {}
	local C_NAMES = {"bg","title","border","btn","btnSel","btnText","text","sub","track","fill","knob","accent","good","warn","bad"}
	local function brightness(c) return c.R * 0.299 + c.G * 0.587 + c.B * 0.114 end
	local function readTheme()
		local base, text, accent = look.bg, look.text, look.accent
		local light = brightness(base) > 0.5
		C.bg, C.text, C.knob = base, text, text
		C.title = base:Lerp(look.bg2, 0.5):Lerp(text, 0.05)
		C.btn = base:Lerp(text, 0.1)
		C.btnText, C.sub, C.track = base:Lerp(text, 0.8), base:Lerp(text, 0.7), base:Lerp(text, 0.2)
		C.border = base:Lerp(accent, 0.7)
		C.fill = accent:Lerp(text, 0.3)
		C.btnSel = base:Lerp(accent, 0.3)
		for _ = 1, 10 do -- themes with a faint outline color: make sure the selected button stands out
			if math.abs(brightness(C.btnSel) - brightness(C.btn)) >= 0.14 then break end
			C.btnSel = C.btnSel:Lerp(text, 0.06)
		end
		C.accent = C.btnSel
		C.good = light and Color3.fromRGB(20,120,60) or Color3.fromRGB(60,200,120)
		C.warn = light and Color3.fromRGB(150,90,0) or Color3.fromRGB(240,190,70)
		C.bad = light and Color3.fromRGB(190,35,35) or Color3.fromRGB(240,100,100)
		for i, name in ipairs(C_NAMES) do
			local c, nudge = C[name], i * 0.00005
			C[name] = Color3.new(c.R, c.G, c.B > 0.5 and c.B - nudge or c.B + nudge)
		end
	end
	readTheme()

	local function make(class, props, parent)
		local o: any = Instance.new(class)
		for k, v in pairs(props) do o[k] = v end
		o.Parent = parent
		return o
	end
	local function round(parent, r)
		return make("UICorner", { CornerRadius = UDim.new(0, r) }, parent)
	end
	local function outline(parent, color)
		return make("UIStroke", { Color = color, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
	end

	-- Sizes; the page is as wide as the settings window and scrolls
	local P   = 10
	local HIT = isTouch and 34 or 22
	local KS  = isTouch and 24 or 16
	local BH  = isTouch and 38 or 28
	local GAP = isTouch and 6 or 5
	local AH  = isTouch and 40 or 32
	local FS  = isTouch and 12 or 11

	-- Top to bottom: ON/OFF and status, range, the Terrain / Color buttons, then the chosen page
	local rangeY = 46
	local hitY = rangeY + 16
	local tabsY = hitY + HIT + 6
	local tabH = tabsY + 36
	local matLabelY = tabH + 5
	local BY = matLabelY + 18
	local applyY = BY + math.ceil(#MATS / 2) * (BH + GAP) + 4
	local row2Y = applyY + AH + GAP
	local terrainHeight = row2Y + AH + 12
	local colorHeight = tabH + 542

	local content = make("Frame", {
		Name = "Content",
		Size = UDim2.new(1, 0, 0, terrainHeight),
		BackgroundColor3 = C.bg,
		BorderSizePixel = 0,
	}, page)

	local function repaint() -- the command bar's theme changed
		local old = table.clone(C)
		readTheme()
		local function swap(o, prop)
			local c = o[prop]
			for _, name in ipairs(C_NAMES) do
				local was = old[name]
				if math.abs(c.R - was.R) + math.abs(c.G - was.G) + math.abs(c.B - was.B) < 0.00001 then
					o[prop] = C[name]
					return
				end
			end
		end
		swap(content, "BackgroundColor3")
		for _, o in ipairs(content:GetDescendants()) do
			if o:IsA("GuiObject") then
				swap(o, "BackgroundColor3")
				if not o:IsA("Frame") then swap(o, "TextColor3") end
			elseif o:IsA("UIStroke") then
				swap(o, "Color")
			end
		end
	end

	local powerBtn = make("TextButton", {
		Size = UDim2.fromOffset(80, 32), Position = UDim2.fromOffset(P, 8),
		BackgroundColor3 = C.bad, Text = "OFF", TextColor3 = C.bg,
		Font = Enum.Font.GothamBold, TextSize = 14, BorderSizePixel = 0,
	}, content)
	round(powerBtn, 6)

	make("TextLabel", {
		Size = UDim2.new(1, -P * 2, 0, 14),
		Position = UDim2.new(0, P, 0, rangeY),
		BackgroundTransparency = 1,
		Text = "RANGE (STUDS)",
		TextColor3 = C.sub,
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, content)

	local rangeVal = make("TextLabel", {
		Size = UDim2.new(0, 60, 0, 14),
		Position = UDim2.new(1, -P - 60, 0, rangeY),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = C.text,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, content)

	local function resetButton(parent, position, size) -- a small Reset next to a control
		local b = make("TextButton", {
			Size = size, Position = position, BackgroundColor3 = C.btn, BorderSizePixel = 0,
			Text = "Reset", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 11,
		}, parent)
		round(b, 5)
		outline(b, C.border)
		return b
	end
	local rangeReset = resetButton(content, UDim2.new(1, -P - 112, 0, rangeY - 3), UDim2.fromOffset(46, 18))

	-- Tall invisible hit area so a finger can grab the slider easily
	local sliderHit = make("Frame", {
		Size = UDim2.new(1, -P * 2, 0, HIT),
		Position = UDim2.new(0, P, 0, hitY),
		BackgroundTransparency = 1,
		Active = true,
	}, content)

	local sliderTrack = make("Frame", {
		Size = UDim2.new(1, 0, 0, 8),
		Position = UDim2.new(0, 0, 0.5, -4),
		BackgroundColor3 = C.track,
		BorderSizePixel = 0,
	}, sliderHit)
	round(sliderTrack, 4)

	local sliderFill = make("Frame", {
		Size = UDim2.new(0.3, 0, 1, 0),
		BackgroundColor3 = C.fill,
		BorderSizePixel = 0,
	}, sliderTrack)
	round(sliderFill, 4)

	local knob = make("TextButton", {
		Size = UDim2.new(0, KS, 0, KS),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.3, 0, 0.5, 0),
		BackgroundColor3 = C.knob,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 5,
	}, sliderTrack)
	round(knob, KS / 2)

	local terrainPage = make("Frame", {
	 Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
	}, content)
	local colorPage = make("Frame", {
	 Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, Visible = false,
	}, content)
	local function tab(text, x)
	 local b = make("TextButton", {
	  Size = UDim2.new(0.5, -P - 3, 0, 30), Position = UDim2.new(x, x == 0 and P or 3, 0, tabsY),
	  BackgroundColor3 = C.btn, TextColor3 = C.text, Text = text,
	  Font = Enum.Font.GothamBold, TextSize = 13, BorderSizePixel = 0,
	 }, content)
	 round(b, 7)
	 return b
	end
	local terrainTab, colorTab = tab("Baseplate", 0), tab("Color", 0.5)
	local function showTab(color)
	 terrainPage.Visible = not color
	 colorPage.Visible = color
	 content.Size = UDim2.new(1, 0, 0, color and colorHeight or terrainHeight)
	 terrainTab.BackgroundColor3 = color and C.btn or C.btnSel
	 colorTab.BackgroundColor3 = color and C.btnSel or C.btn
	end
	track(terrainTab.Activated:Connect(function() showTab(false) end))
	track(colorTab.Activated:Connect(function() showTab(true) end))
	showTab(false)

	make("TextLabel", {
		Size = UDim2.new(1, -P * 2, 0, 14),
		Position = UDim2.new(0, P, 0, matLabelY),
		BackgroundTransparency = 1,
		Text = "MATERIAL",
		TextColor3 = C.sub,
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, terrainPage)

	local matReset = resetButton(terrainPage, UDim2.new(1, -P - 46, 0, matLabelY - 3), UDim2.fromOffset(46, 18))

	local RW = 46 -- width of the Reset buttons beside Blades, Drop and Chop
	local matBtns = {}
	for i, m in ipairs(MATS) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local b = make("TextButton", {
			Size = UDim2.new(0.5, -P - 3, 0, BH),
			Position = UDim2.new(col * 0.5, col == 0 and P or 3, 0, BY + row * (BH + GAP)),
			BackgroundColor3 = C.btn,
			BorderSizePixel = 0,
			Text = m.label,
			TextColor3 = C.btnText,
			Font = Enum.Font.Gotham,
			TextSize = FS,
		}, terrainPage)
		round(b, 6)
		outline(b, C.border)
		matBtns[i] = b
	end

	local refreshBtn = make("TextButton", {
		Size = UDim2.new(0.5, -P - 3, 0, AH),
		Position = UDim2.new(0, P, 0, applyY),
		BackgroundColor3 = C.accent,
		BorderSizePixel = 0,
		Text = "Refresh",
		TextColor3 = C.text,
		Font = Enum.Font.GothamBold,
		TextSize = FS + 1,
	}, terrainPage)
	round(refreshBtn, 7)

	local decorBtn = make("TextButton", {
		Size = UDim2.new(0.5, -P - 9 - RW, 0, AH),
		Position = UDim2.new(0.5, 3, 0, applyY),
		BackgroundColor3 = C.btn,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = C.text,
		Font = Enum.Font.Gotham,
		TextSize = FS,
	}, terrainPage)
	round(decorBtn, 7)
	outline(decorBtn, C.border)
	local decorReset = resetButton(terrainPage, UDim2.new(1, -P - RW, 0, applyY), UDim2.fromOffset(RW, AH))

	-- Drop label stays outside the numeric input box.
	local dropPanel = make("Frame", {
	    Size = UDim2.new(0.5, -P - 3, 0, AH),
	    Position = UDim2.new(0, P, 0, row2Y),
	    BackgroundColor3 = C.btn, BorderSizePixel = 0,
	}, terrainPage)
	round(dropPanel, 7)
	outline(dropPanel, C.border)
	make("TextLabel", {
	    Size = UDim2.new(0.25, -4, 1, 0),
	    Position = UDim2.fromOffset(6, 0),
	    BackgroundTransparency = 1,
	    Text = "Drop", TextColor3 = C.text,
	    Font = Enum.Font.Gotham, TextSize = FS,
	    TextXAlignment = Enum.TextXAlignment.Left,
	}, dropPanel)
	local dropBox = make("TextBox", {
	    Size = UDim2.new(0.75, -RW - 12, 1, -8),
	    Position = UDim2.new(0.25, 2, 0, 4),
	    BackgroundColor3 = C.track, BorderSizePixel = 0,
	    Text = tostring(state.drop), TextColor3 = C.text,
	    Font = Enum.Font.GothamBold, TextSize = FS + 1,
	    ClearTextOnFocus = false, MultiLine = false,
	    TextEditable = true, TextXAlignment = Enum.TextXAlignment.Left,
	}, dropPanel)
	round(dropBox, 5)
	local dropReset = resetButton(dropPanel, UDim2.new(1, -RW - 4, 0, 4), UDim2.new(0, RW, 1, -8))

	local chopBtn = make("TextButton", {
		Size = UDim2.new(0.5, -P - 9 - RW, 0, AH),
		Position = UDim2.new(0.5, 3, 0, row2Y),
		BackgroundColor3 = C.btn,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = C.text,
		Font = Enum.Font.Gotham,
		TextSize = FS,
	}, terrainPage)
	round(chopBtn, 7)
	outline(chopBtn, C.border)
	local chopReset = resetButton(terrainPage, UDim2.new(1, -P - RW, 0, row2Y), UDim2.fromOffset(RW, AH))

	local statusLbl = make("TextLabel", {
		Size = UDim2.new(1, -P * 2 - 90, 0, 32),
		Position = UDim2.new(0, P + 90, 0, 8),
		BackgroundTransparency = 1,
		Text = "Starting...",
		TextColor3 = C.good,
		Font = Enum.Font.Gotham,
		TextSize = isTouch and 11 or 10,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, content)

	local function setStatus(text, color)
		statusLbl.Text = text
		statusLbl.TextColor3 = color or C.good
	end

	-- HSV picker: no external images or libraries.
	local function restorePlateColors()
	 for p, color in pairs(originalPlateColors) do
	  if p.Parent then p.Color = color end
	 end
	 for p, material in pairs(originalPlateMaterials) do
	  if p.Parent then p.Material = material end
	  originalPlateMaterials[p] = nil
	 end
	end

	local function showAndColorPlate(p, color)
	 if not p.Parent then return end
	 if origTrans[p] == nil then origTrans[p] = p.LocalTransparencyModifier end
	 p.LocalTransparencyModifier = 0
	 if originalPlateColors[p] == nil then originalPlateColors[p] = p.Color end
	 if originalPlateMaterials[p] == nil then originalPlateMaterials[p] = p.Material end
	 for _, m in ipairs(MATS) do
	  if m.mat == state.material then
	   local material = m.partMat or m.mat
	   if p.Material ~= material then p.Material = material end
	   break
	  end
	 end
	 p.Color = useOriginalPlateColors and originalPlateColors[p] or color
	end

	local function applyPickerColor(color)
	 if target() == "Baseplates" then
	  baseplateColor = color
	  if not state.active or state.material == nil then return end
	  for p in pairs(plates) do showAndColorPlate(p, color) end
	  -- Match the generated surface, which can otherwise cover the colored plate.
	  terrain:SetMaterialColor(state.material, color)
	  for _, g in pairs(grass) do
	   for _, blade in ipairs(g.folder:GetChildren()) do blade.Color = color end
	  end
	 else
	  displayColor = color
	  if not state.active or state.material ~= Enum.Material.Grass then return end
	  floor.color(color)
	  if not usesFloor() then terrain:SetMaterialColor(Enum.Material.Grass, color) end
	  for _, g in pairs(grass) do
	   for _, blade in ipairs(g.folder:GetChildren()) do blade.Color = color end
	  end
	 end
	end

	local function selectedColor()
	 return target() == "Baseplates" and baseplateColor or displayColor
	end

	local function createPicker()
	 -- The settings page itself scrolls
	 local colorScroll = make("Frame", {
	  Name = "ColorTools", Position = UDim2.fromOffset(0, tabH),
	  Size = UDim2.new(1, 0, 0, 542), BackgroundTransparency = 1, BorderSizePixel = 0,
	 }, colorPage)
	 local card = make("Frame", {
	  Position = UDim2.fromOffset(P, 4), Size = UDim2.new(1, -2 * P, 0, 199),
	  BackgroundColor3 = C.title, BorderSizePixel = 0,
	 }, colorScroll)
	 round(card, 12)
	 outline(card, C.border)
	 make("TextLabel", {
	  Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -90, 0, 20),
	  BackgroundTransparency = 1, Text = "COLOR PICKER", TextColor3 = C.text,
	  Font = Enum.Font.GothamBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
	 }, card)
	 local sv = make("Frame", {
	  Position = UDim2.fromOffset(10, 29), Size = UDim2.new(1, -52, 0, 126),
	  BackgroundColor3 = Color3.fromHSV(0, 1, 1), BorderSizePixel = 0, Active = true, ClipsDescendants = true,
	 }, card)
	 round(sv, 8)
	 outline(sv, C.border)
	 local function gradient(parent, color, rotation)
	  local f = make("Frame", {Size = UDim2.fromScale(1,1), BackgroundColor3 = color, BorderSizePixel = 0}, parent)
	  round(f, 8)
	  make("UIGradient", {Rotation = rotation, Transparency = NumberSequence.new(0,1)}, f)
	 end
	 gradient(sv, Color3.new(1,1,1), 0)
	 gradient(sv, Color3.new(0,0,0), -90)
	 local dot = make("Frame", {AnchorPoint=Vector2.new(.5,.5), Size=UDim2.fromOffset(13,13), BackgroundColor3=Color3.new(1,1,1), BorderSizePixel=0, ZIndex=4}, sv)
	 round(dot, 8); outline(dot, Color3.new(0,0,0))
	 local hue = make("Frame", {Position=UDim2.new(1,-33,0,29), Size=UDim2.fromOffset(23,126), BackgroundColor3=Color3.new(1,1,1), BorderSizePixel=0, Active=true}, card)
	 round(hue, 9)
	 outline(hue, C.border)
	 local keys = {}
	 for i=0,6 do keys[#keys+1]=ColorSequenceKeypoint.new(i/6,Color3.fromHSV(i/6,1,1)) end
	 make("UIGradient", {Rotation=90, Color=ColorSequence.new(keys)}, hue)
	 local marker = make("Frame", {AnchorPoint=Vector2.new(.5,.5), Size=UDim2.new(1,4,0,5), BackgroundColor3=Color3.new(1,1,1), BorderSizePixel=0, ZIndex=4}, hue)
	 round(marker, 3); outline(marker, Color3.new(0,0,0))
	 local fields = {}
	 for i=1,4 do
	  local x = i==4 and .59 or (i-1)*.19
	  local w = i==4 and .41 or .19
	  local f = make("TextBox", {Position=UDim2.new(x,10,0,164), Size=UDim2.new(w,-(i==4 and 20 or 14),0,27), BackgroundColor3=C.btn, TextColor3=C.text, TextSize=12, Font=Enum.Font.GothamBold, ClearTextOnFocus=false, BorderSizePixel=0}, card)
	  round(f,6); outline(f, C.border); fields[i]=f
	 end
	 local rb = make("TextButton", {Position=UDim2.fromOffset(P,211), Size=UDim2.new(.5,-P-3,0,35), BackgroundColor3=C.btn, TextColor3=C.text, Text="Rainbow: OFF", Font=Enum.Font.GothamBold, TextSize=13, BorderSizePixel=0}, colorScroll)
	 round(rb, 8)
	 outline(rb, C.border)
	 local targetBtn = make("TextButton", {
	  Position=UDim2.new(.5,3,0,211), Size=UDim2.new(.5,-P-3,0,35),
	  BackgroundColor3=C.btnSel, TextColor3=C.text, Text="Baseplates",
	  Font=Enum.Font.GothamBold, TextSize=12, BorderSizePixel=0,
	 }, colorScroll)
	 round(targetBtn,8)
	 outline(targetBtn, C.border)
	 -- New tools, styled using the same blue palette.
	 local function panel(y, height)
	  local f = make("Frame", {
	   Position = UDim2.fromOffset(P, y), Size = UDim2.new(1, -2*P, 0, height),
	   BackgroundColor3 = C.title, BorderSizePixel = 0,
	  }, colorScroll)
	  round(f, 9); outline(f, C.border)
	  return f
	 end
	 local function caption(parent, text, x, y, width)
	  return make("TextLabel", {
	   Position = UDim2.fromOffset(x,y), Size = UDim2.new(1,width,0,18),
	   BackgroundTransparency = 1, Text = text, TextColor3 = C.text,
	   Font = Enum.Font.GothamBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
	  }, parent)
	 end
	 local function tool(parent, text, pos, size)
	  local btn = make("TextButton", {
	   Position = pos, Size = size, BackgroundColor3 = C.btn,
	   TextColor3 = C.text, Text = text, Font = Enum.Font.GothamBold,
	   TextSize = 11, BorderSizePixel = 0,
	  }, parent)
	  round(btn, 6); outline(btn, C.border)
	  return btn
	 end
	 local previewPanel = panel(254, 42)
	 local preview = make("Frame", {
	  Position = UDim2.fromOffset(8,8), Size = UDim2.fromOffset(36,26),
	  BackgroundColor3 = selectedColor(), BorderSizePixel = 0,
	 }, previewPanel)
	 round(preview,6); outline(preview,C.border)
	 local previewText = caption(previewPanel, "", 52, 12, -60)

	 local presetPanel = panel(304, 76)
	 caption(presetPanel, "PRESET COLORS", 8, 2, -16)
	 local presets = {
	  Color3.fromRGB(255,255,255), Color3.fromRGB(99,95,98), Color3.fromRGB(15,15,15),
	  Color3.fromRGB(239,68,68), Color3.fromRGB(249,115,22), Color3.fromRGB(250,204,21),
	  Color3.fromRGB(34,197,94), Color3.fromRGB(20,184,166), Color3.fromRGB(56,189,248),
	  Color3.fromRGB(59,130,246), Color3.fromRGB(168,85,247), Color3.fromRGB(236,72,153),
	 }
	 local presetBtns = {}
	 for i,color in ipairs(presets) do
	  local col,row = (i-1)%6,math.floor((i-1)/6)
	  local b = tool(presetPanel,"",UDim2.new(col/6,5,0,23+row*24),UDim2.new(1/6,-10,0,20))
	  b.BackgroundColor3 = color; presetBtns[i] = b
	 end

	 local savedPanel = panel(388, 70)
	 caption(savedPanel, "SAVED COLORS (SESSION)", 8, 2, -16)
	 local slotColors, slots, nextSlot = {}, {}, 1
	 for i=1,4 do
	  slots[i] = tool(savedPanel,tostring(i),UDim2.new((i-1)/4,5,0,23),UDim2.new(1/4,-10,0,34))
	 end
	 local saveBtn = tool(colorScroll,"Save to slot 1",UDim2.fromOffset(P,466),UDim2.new(1,-2*P,0,30))
	 local resetBtn = tool(card,"Reset",UDim2.new(1,-76,0,4),UDim2.fromOffset(66,21))
	 local randomBtn = tool(colorScroll,"Random Color",UDim2.fromOffset(P,504),UDim2.new(.5,-P-3,0,30))
	 local speedBtn = tool(colorScroll,"Rainbow: 8s/cycle",UDim2.new(.5,3,0,504),UDim2.new(.5,-P-3-52,0,30))
	 local speedReset = resetButton(colorScroll,UDim2.new(1,-P-46,0,504),UDim2.fromOffset(46,30))
	 local slotsReset = resetButton(savedPanel,UDim2.new(1,-51,0,3),UDim2.fromOffset(46,17))
	 local speeds, speedIndex = {2,4,8,16,32}, 3
	 local phase = 0
	 local random = Random.new()
	 local h,s,v = selectedColor():ToHSV()
	 local function sync(color, preserveHSV)
	  if not preserveHSV then h,s,v = color:ToHSV() end
	  sv.BackgroundColor3 = Color3.fromHSV(h,1,1)
	  dot.Position=UDim2.fromScale(s,1-v)
	  marker.Position=UDim2.fromScale(.5,h)
	  local vals={math.round(color.R*255),math.round(color.G*255),math.round(color.B*255),string.format("%02X%02X%02X",math.round(color.R*255),math.round(color.G*255),math.round(color.B*255))}
	  for i,f in ipairs(fields) do if not f:IsFocused() then f.Text=tostring(vals[i]) end end
	  preview.BackgroundColor3 = color
	  targetBtn.Text = target()
	  previewText.Text = "#" .. vals[4] .. "  |  " .. vals[1] .. ", " .. vals[2] .. ", " .. vals[3]
	 end
	 local function manual(color, preserveHSV)
	  rainbow=false; rb.Text="Rainbow: OFF"; rb.BackgroundColor3=C.btn
	  if target() == "Baseplates" then useOriginalPlateColors = false; manualBaseplateColor = color else grassColor = color end
	  applyPickerColor(color); sync(color, preserveHSV)
	 end
	 for i,b in ipairs(presetBtns) do
	  local color = presets[i]
	  track(b.Activated:Connect(function() manual(color) end))
	 end
	 for i,b in ipairs(slots) do
	  local slot = i
	  track(b.Activated:Connect(function()
	   if slotColors[slot] then manual(slotColors[slot]) end
	  end))
	 end
	 track(saveBtn.Activated:Connect(function()
	  local color = selectedColor()
	  slotColors[nextSlot] = color
	  slots[nextSlot].BackgroundColor3 = color
	  slots[nextSlot].TextColor3 = (color.R*.299+color.G*.587+color.B*.114 > .5) and Color3.new(0,0,0) or Color3.new(1,1,1)
	  nextSlot = nextSlot%#slots+1
	  saveBtn.Text = "Save to slot " .. nextSlot
	 end))
	 track(resetBtn.Activated:Connect(function()
	  if target() == "Grass" then
	   rainbow = false; rb.Text = "Rainbow: OFF"; rb.BackgroundColor3 = C.btn
	   grassColor = GRASS_COLOR
	   applyPickerColor(grassColor)
	   sync(grassColor)
	   return
	  end
	  local best, bestArea = nil, -1
	  for p in pairs(plates) do
	   if p.Parent then
	    local area = p.Size.X * p.Size.Z
	    if area > bestArea then best, bestArea = p, area end
	   end
	  end
	  local color = best and (originalPlateColors[best] or best.Color) or PLATE_COLOR
	  rainbow = false; rb.Text = "Rainbow: OFF"; rb.BackgroundColor3 = C.btn
	  useOriginalPlateColors = true
	  manualBaseplateColor = color
	  applyPickerColor(color)
	  sync(color)
	 end))
	 track(randomBtn.Activated:Connect(function()
	  manual(Color3.fromHSV(random:NextNumber(),random:NextNumber(.45,1),random:NextNumber(.55,1)))
	 end))
	 track(speedBtn.Activated:Connect(function()
	  speedIndex = speedIndex%#speeds+1
	  speedBtn.Text = "Rainbow: " .. speeds[speedIndex] .. "s/cycle"
	 end))
	 track(speedReset.Activated:Connect(function()
	  speedIndex = 3
	  speedBtn.Text = "Rainbow: " .. speeds[speedIndex] .. "s/cycle"
	 end))
	 track(slotsReset.Activated:Connect(function()
	  table.clear(slotColors)
	  nextSlot = 1
	  saveBtn.Text = "Save to slot 1"
	  for _,b in ipairs(slots) do b.BackgroundColor3, b.TextColor3 = C.btn, C.text end
	 end))
	 local drag, touch
	 local function update(input)
	  local box=drag
	  if not box or box.AbsoluteSize.Y==0 or box.AbsoluteSize.X==0 then return end
	  local p=Vector2.new(input.Position.X,input.Position.Y)-box.AbsolutePosition
	  local y=math.clamp(p.Y/box.AbsoluteSize.Y,0,1)
	  if box==sv then s=math.clamp(p.X/box.AbsoluteSize.X,0,1); v=1-y else h=y end
	  manual(Color3.fromHSV(h,s,v), true)
	 end
	 for _,box in ipairs({sv,hue}) do
	  -- A transparent topmost hit target receives input above the gradients.
	  local hit = make("TextButton", {
	   Size = UDim2.fromScale(1,1), BackgroundTransparency=1, Text="",
	   AutoButtonColor=false, BorderSizePixel=0, ZIndex=10, Active=true,
	  }, box)
	  track(hit.InputBegan:Connect(function(i)
	   if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
	    drag=box; touch=i.UserInputType==Enum.UserInputType.Touch and i or nil; page.ScrollingEnabled=false; update(i)
	   end
	  end))
	 end
	 track(UIS.InputChanged:Connect(function(i)
	  if drag and (touch and i==touch or not touch and i.UserInputType==Enum.UserInputType.MouseMovement) then update(i) end
	 end))
	 track(UIS.InputEnded:Connect(function(i)
	  if drag and (touch and i==touch or not touch and i.UserInputType==Enum.UserInputType.MouseButton1) then drag=nil; touch=nil; page.ScrollingEnabled=true end
	 end))
	 track(UIS.WindowFocusReleased:Connect(function()
	  drag=nil; touch=nil; page.ScrollingEnabled=true
	 end))
	 for j,f in ipairs(fields) do
	  track(f.FocusLost:Connect(function()
	   local color
	   if j==4 then
	    local hex=f.Text:gsub("#", "")
	    if #hex==6 and hex:match("^%x+$") then color=Color3.fromRGB(tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16)) end
	   else
	    local r,g,b=tonumber(fields[1].Text),tonumber(fields[2].Text),tonumber(fields[3].Text)
	    if r and g and b then color=Color3.fromRGB(math.clamp(r,0,255),math.clamp(g,0,255),math.clamp(b,0,255)) end
	   end
	   if color then manual(color) else sync(selectedColor()) end
	  end))
	 end
	 track(rb.Activated:Connect(function()
	  rainbow=not rainbow; if rainbow then if target() == "Baseplates" then useOriginalPlateColors = false end; phase=select(1,selectedColor():ToHSV()) end; rb.Text=rainbow and "Rainbow: ON" or "Rainbow: OFF"
	  rb.BackgroundColor3=rainbow and C.btnSel or C.btn
	  if not rainbow then
	   local color = target() == "Baseplates" and manualBaseplateColor or grassColor
	   applyPickerColor(color); sync(color)
	  end
	 end))
	 track(targetBtn.Activated:Connect(function()
	  rainbow=false; rb.Text="Rainbow: OFF"; rb.BackgroundColor3=C.btn
	  if state.material == Enum.Material.Grass then setStatus("Grass always uses its own color", C.sub); return end
	  colorTarget = colorTarget == "Baseplates" and "Grass" or "Baseplates"
	  if target() == "Grass" then
	   restorePlateColors()
	   if state.active and state.material ~= nil then
	    for p in pairs(plates) do
	     if p.Parent then
	      if origTrans[p] == nil then origTrans[p] = p.LocalTransparencyModifier end
	      p.LocalTransparencyModifier = 1
	     end
	    end
	   end
	  else
	   if state.active then
	    for mat,color in pairs(originalColors) do terrain:SetMaterialColor(mat,color) end
	   end
	  end
	  local color = target() == "Baseplates" and manualBaseplateColor or grassColor
	  applyPickerColor(color); sync(color)
	 end))
	 local elapsed=0
	 track(RunService.Heartbeat:Connect(timed("Baseplate tab (rainbow)", function(dt)
	  if not rainbow or not state.active or state.material == nil or (target()=="Grass" and state.material~=Enum.Material.Grass) then return end
	  phase=(phase+dt/speeds[speedIndex])%1
	  elapsed=elapsed+dt
	  if elapsed<0.25 then return end -- every grass blade and plate gets recoloured on each step, so 4 times a second, not 10
	  elapsed=0
	  local color=Color3.fromHSV(phase,0.85,1)
	  applyPickerColor(color)
	  if colorPage.Visible then sync(color) end
	 end)))
	 sync(selectedColor())
	 syncPicker = function() sync(selectedColor()) end
	end
	createPicker()

	-- ============================================================
	-- BASEPLATES (found only to match the ground height and hide them)
	-- ============================================================

	local function nameLooksLikeFloor(name)
		local n = string.lower(name)
		return string.find(n, "baseplate", 1, true) ~= nil
			or string.find(n, "floor", 1, true) ~= nil
			or string.find(n, "ground", 1, true) ~= nil
	end

	local function isBaseplate(p)
		if p.Name == "CommandBarFloor" then return false end -- ;infbaseplate stays as it is
		if not p:IsA("BasePart") or p:IsA("Terrain") or p:IsDescendantOf(grassFolder) then return false end
		if not p.Anchored or not p.CanCollide then return false end
		local s = p.Size
		if s.Y > 50 then return false end
		if math.abs(p.CFrame.UpVector.Y) < 0.9 then return false end
		if (s.X > 100 and s.Z > 100) or nameLooksLikeFloor(p.Name) then return true end
		-- a smaller piece counts too when its top is at the baseplate's height, so the whole baseplate drops together
		local g = state.groundTop0
		if not g or s.X < 16 or s.Z < 16 then return false end
		local cf = originalPlateCFrames[p] or p.CFrame
		local half = (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z) / 2
		return math.abs(cf.Position.Y + half - g) <= 0.25
	end

	-- Always move from the saved original transform, never from the last drop.
	local function applyPlateDrop(p)
	    if not p.Parent or not p.Anchored then return end
	    if originalPlateCFrames[p] == nil then
	        originalPlateCFrames[p] = p.CFrame
	    end
	    -- With the grass floor on, the plate sits 0.2 lower, under the grass, so the two tops never share a height (no flicker)
	    local target = originalPlateCFrames[p] - Vector3.new(0, state.drop + (usesFloor() and 0.2 or 0), 0)
	    if p.CFrame ~= target then p.CFrame = target end
	end

	local function applyAllPlateDrops()
	    for p in pairs(plates) do
	        applyPlateDrop(p)
	    end
	end

	local function restorePlatePositions()
	    for p, original in pairs(originalPlateCFrames) do
	        if p.Parent then p.CFrame = original end
	        originalPlateCFrames[p] = nil
	    end
	end

	-- Hide baseplate locally without changing its collision settings
	local function hide(p)
	 applyPlateDrop(p)
	 -- Clear always hides the plate, regardless of the color-picker target.
	 if state.material ~= nil and target() == "Baseplates" then
	  showAndColorPlate(p, baseplateColor)
	  return
	 end
		if origTrans[p] == nil then origTrans[p] = p.LocalTransparencyModifier end
		p.LocalTransparencyModifier = 1
	end

	local function hideAll()
		for p in pairs(plates) do
			if p.Parent then
				pcall(hide, p)
			else
				plates[p] = nil
			end
		end
	end

	-- Makes every baseplate visible again. Returns how many it restored.
	local function restorePlates()
	 restorePlatePositions()
	 restorePlateColors()
		local n = 0
		for p in pairs(plates) do
			if p.Parent then
				local o = origTrans[p]
				if o ~= nil then p.LocalTransparencyModifier = o end
				origTrans[p] = nil
				n = n + 1
			else
				plates[p] = nil
			end
		end
		return n
	end

	local function scanPlates() -- one pass over the map: every piece that counts as baseplate
		for _, d in ipairs(workspace:GetDescendants()) do
			if isBaseplate(d) then
	            plates[d] = true
	            if originalPlateColors[d] == nil then originalPlateColors[d] = d.Color end
	        end
		end
	end

	-- The biggest baseplate sets the height; then every smaller piece at that same height counts too
	local function scan()
		state.groundTop0 = nil
		scanPlates()
		local best, bestArea = nil, -1
		for p in pairs(plates) do
			if p.Parent and p.Size.X * p.Size.Z > bestArea then best, bestArea = p, p.Size.X * p.Size.Z end
		end
		if best then
			local cf = originalPlateCFrames[best] or best.CFrame
			local s = best.Size
			state.groundTop0 = cf.Position.Y + (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z) / 2
			scanPlates()
		end
	end

	-- Ground height = top of the biggest baseplate (or 0 if the game has none)
	local function computeGround()
		local best, bestArea = nil, -1
		for p in pairs(plates) do
			if p.Parent then
				local s = p.Size
				if s.X * s.Z > bestArea then
					bestArea = s.X * s.Z
					best = p
				end
			else
				plates[p] = nil
			end
		end
		state.hadPlate = best ~= nil
		if best then
	        -- Use the original transform so repeated edits cannot accumulate.
	        local original = originalPlateCFrames[best] or best.CFrame
	        local size = best.Size
	        local halfHeight = (math.abs(original.RightVector.Y) * size.X
	            + math.abs(original.UpVector.Y) * size.Y
	            + math.abs(original.LookVector.Y) * size.Z) / 2
	        state.groundTop0 = original.Position.Y + halfHeight -- the baseplate's own top, before any drop
	        state.floorY = original.Position.Y + halfHeight - state.drop
	        state.topY = state.floorY
		else
			state.floorY = -state.drop
			state.groundTop0 = nil
			state.topY = state.floorY
		end
	end

	-- ============================================================
	-- ENDLESS GROUND
	-- ============================================================

	local function focusPoint()
		local ch = player.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp then return hrp.Position end
		local cam = workspace.CurrentCamera
		if cam then return cam.CFrame.Position end
		return Vector3.new(0, 0, 0)
	end

	local function flatDist(a, b)
		local dx, dz = a.X - b.X, a.Z - b.Z
		return math.sqrt(dx * dx + dz * dz)
	end

	local function keyOf(cx, cz)
		return (cx + 20000) * 40001 + (cz + 20000)
	end

	-- Bump strength for the current material (only grass is choppy)
	local function currentAmp()
		if state.material == Enum.Material.Grass then
			return CHOPS[state.chopIdx].amp
		end
		return 0
	end

	-- How far the grass dips below the level top at this spot (same formula the ground uses)
	local function bumpDepth(wx, wz, amp, scale)
		local v = math.noise(wx / scale, wz / scale, 0.37) * 1.2
			+ math.noise(wx / (scale * 0.4), wz / (scale * 0.4), 5.11) * 0.6
		return amp * math.clamp(v + 0.5, 0, 1)
	end

	local function clearGrass()
		for k, g in pairs(grass) do
			pcall(function() g.folder:Destroy() end)
			grass[k] = nil
		end
	end

	-- Scatters grass pieces over one chunk (same random layout every time for the same chunk)
	local function spawnGrass(key, cx, cz)
		local amp = currentAmp()
		local rng = Random.new(key)
		local folder = Instance.new("Folder")
		folder.Name = "G" .. key
		for _ = 1, GRASS_PER_CHUNK do
			local x = cx + (rng:NextNumber() - 0.5) * CHUNK
			local z = cz + (rng:NextNumber() - 0.5) * CHUNK
			-- Place optional short blades on the generated grass surface
			local y = state.topY - bumpDepth(x,z,amp,CHOPS[state.chopIdx].scale) + GRASS_SIZE.Y / 2
			local p = Instance.new("Part")
			p.Name = "Grass"
			p.Size = GRASS_SIZE
			p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, rng:NextNumber() * math.pi * 2, 0)
			p.Anchored = true
			p.CanCollide = false   -- so you walk through it instead of tripping
			p.CanQuery = false
			p.CanTouch = false
			p.Material = Enum.Material.Grass
			p.Color = target() == "Baseplates" and baseplateColor or displayColor
			p.CastShadow = false
			p.Parent = folder
		end
		folder.Parent = grassFolder
		grass[key] = { folder = folder, x = cx, z = cz, amp = amp, top = state.topY, chop = state.chopIdx }
	end

	-- Works out which chunks to add (nearest first) and which far ones to remove
	local function plan(f)
		lastFocus = f
		queue, qi = {}, 1
		local R = state.range
		local mat, amp = state.material, currentAmp()
		local span = math.ceil(R / CHUNK) + 1
		local fcx, fcz = math.floor(f.X / CHUNK), math.floor(f.Z / CHUNK)
		for cx = fcx - span, fcx + span do
			for cz = fcz - span, fcz + span do
				local x, z = cx * CHUNK + CHUNK / 2, cz * CHUNK + CHUNK / 2
				local dx, dz = x - f.X, z - f.Z
				local d = math.sqrt(dx * dx + dz * dz)
				if d <= R and not usesFloor() then
					local k = keyOf(cx, cz)
					local c = built[k]
					if not c or c.mat ~= mat or c.amp ~= amp then
						queue[#queue + 1] = { key = k, x = x, z = z, d = d }
					end
				end
			end
		end
		table.sort(queue, function(a, b) return a.d < b.d end)
		local ur = R + UNLOAD_MARGIN
		for k, c in pairs(built) do
			local dx, dz = c.x - f.X, c.z - f.Z
			if math.sqrt(dx * dx + dz * dz) > ur then
				queue[#queue + 1] = { key = k, unload = true }
			end
		end

		-- grass pieces: only near you, and only on grass ground
		local wantGrass = state.decor and mat == Enum.Material.Grass
		if wantGrass then
			local near = {}
			local gspan = math.ceil(GRASS_RADIUS / CHUNK) + 1
			for cx = fcx - gspan, fcx + gspan do
				for cz = fcz - gspan, fcz + gspan do
					local x, z = cx * CHUNK + CHUNK / 2, cz * CHUNK + CHUNK / 2
					local dx, dz = x - f.X, z - f.Z
					local d = math.sqrt(dx * dx + dz * dz)
					if d <= GRASS_RADIUS then
						local k = keyOf(cx, cz)
						local g = grass[k]
						if not g or g.amp ~= amp or g.top ~= state.topY or g.chop ~= state.chopIdx then
							near[#near + 1] = { key = k, x = x, z = z, d = d, grass = true }
						end
					end
				end
			end
			table.sort(near, function(a, b) return a.d < b.d end)
			for _, it in ipairs(near) do queue[#queue + 1] = it end
		end
		for k, g in pairs(grass) do
			local dx, dz = g.x - f.X, g.z - f.Z
			if not wantGrass or math.sqrt(dx * dx + dz * dz) > GRASS_RADIUS + 64 then
				queue[#queue + 1] = { key = k, ungrass = true }
			end
		end
	end

	-- Builds one chunk. Flat ground is a single block; choppy grass is a grid of columns.
	-- Every column starts from the same level top and only dips down by its bump depth.
	-- (FillBlock only, so it works anywhere FillBlock works.)
	local function writeChunk(item, mat, amp, rebuild)
		local top = state.topY
		local yMin = top - FILL_DEPTH - AMP_MAX - 4
		local yMax = top + 4
		local x0, z0 = item.x - CHUNK / 2, item.z - CHUNK / 2

		if amp <= 0 then
			terrain:FillBlock(
				CFrame.new(item.x, top - FILL_DEPTH / 2, item.z),
				Vector3.new(CHUNK, FILL_DEPTH, CHUNK),
				mat
			)
			return yMin, yMax
		end

		if rebuild then
			-- clear everything above the lowest possible bump so older, higher ground doesn't stay behind
			local lo = top - AMP_MAX
			terrain:FillBlock(
				CFrame.new(item.x, (lo + yMax) / 2, item.z),
				Vector3.new(CHUNK, yMax - lo, CHUNK),
				Enum.Material.Air
			)
		end

		local cfg = CHOPS[state.chopIdx]
		local cell, scale = cfg.cell, cfg.scale
		local n = CHUNK / cell
		local bottom = top - amp - FILL_DEPTH
		for ix = 1, n do
			local wx = x0 + (ix - 0.5) * cell
			for iz = 1, n do
				local wz = z0 + (iz - 0.5) * cell
				local depth = bumpDepth(wx, wz, amp, scale)
				local h = (top - depth) - bottom
				terrain:FillBlock(CFrame.new(wx, bottom + h / 2, wz), Vector3.new(cell, h, cell), mat)
			end
		end
		return yMin, yMax
	end

	local function snapshot(item)
	 local top=state.topY
	 local corner=Vector3int16.new((item.x-CHUNK/2)/4,math.floor((top-32)/4),(item.z-CHUNK/2)/4)
	 local last=Vector3int16.new(corner.X+CHUNK/4-1,math.ceil((top+8)/4)-1,corner.Z+CHUNK/4-1)
	 return {region=terrain:CopyRegion(Region3int16.new(corner,last)), corner=corner}
	end
	local function restoreChunk(c)
	 terrain:PasteRegion(c.backup.region,c.backup.corner,true)
	end
	local function restoreBuilt()
	 local success=true
	 for k,c in pairs(built) do
	  local ok,err=pcall(restoreChunk,c)
	  if ok then built[k]=nil; builtCount=builtCount-1 else success=false; warn(err) end
	 end
	 return success
	end

	local function processItem(item)
		if item.ungrass then
			local g = grass[item.key]
			if g then
				pcall(function() g.folder:Destroy() end)
				grass[item.key] = nil
			end
			return
		end
		if item.grass then
			if not state.decor or state.material ~= Enum.Material.Grass then return end
			local g = grass[item.key]
			if g then
				pcall(function() g.folder:Destroy() end)
				grass[item.key] = nil
			end
			local okG, eG = pcall(spawnGrass, item.key, item.x, item.z)
			if not okG then
				state.decor = false
				setStatus("Grass pieces off: " .. tostring(eG), C.bad)
				warn("[TerrainGUI] " .. tostring(eG))
			end
			return
		end
		if item.unload then
			local c = built[item.key]
			if c then
				local ok,err=pcall(restoreChunk,c)
				if ok then built[item.key]=nil; builtCount=builtCount-1 else warn(err) end
			end
			return
		end
		local mat, amp = state.material, currentAmp()
		local old = built[item.key]
		if old and old.mat == mat and old.amp == amp then return end
		local backup
	 local ok,a,b=pcall(function()
	  if old then restoreChunk(old); backup=old.backup else backup=snapshot(item) end
	  return writeChunk(item,mat,amp,false)
	 end)
		if ok then
			if not old then builtCount = builtCount + 1 end
			built[item.key] = { x = item.x, z = item.z, yMin = a, yMax = b, mat = mat, amp = amp, backup = backup }
			if state.needHide then
				state.needHide = false
				hideAll()
			end
		else
			-- Restore a partially written chunk if generation fails.
	  if backup then pcall(restoreChunk,{backup=backup}) end
	  -- stop instead of repeating the same error every frame
	        restorePlates()
			state.active = false
			powerBtn.Text = "OFF"; powerBtn.BackgroundColor3 = C.bad
			announce = false
			queue, qi = {}, 1
			setStatus("Error: " .. tostring(a), C.bad)
			warn("[TerrainGUI] " .. tostring(a))
		end
	end

	-- Terrain snaps to a 4-stud grid, so the other materials do not come out exactly at the height that was asked for.
	-- This builds a small test piece of terrain far away, measures its real height, then restores what was there.
	local surfaceOffsets, probes, levelRevision = {}, 0, 0
	local function measureSurface(top)
		probes += 1
		local x, z = 20032 + (probes % 8) * 256, 20032 -- on the same grid as the chunks
		local backup, height
		local ok, err = pcall(function()
			backup = snapshot({ x = x, z = z })
			terrain:FillBlock(CFrame.new(x, top - FILL_DEPTH / 2, z), Vector3.new(CHUNK, FILL_DEPTH, CHUNK), Enum.Material.Concrete)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Include
			params.FilterDescendantsInstances = { terrain }
			params.IgnoreWater = true
			for _ = 1, 20 do
				local hit = workspace:Raycast(Vector3.new(x + 2, top + 7, z + 2), Vector3.new(0, -20, 0), params)
				if hit then
					height = hit.Position.Y
					break
				end
				RunService.Heartbeat:Wait()
			end
		end)
		if backup then pcall(restoreChunk, { backup = backup }) end
		if not ok then warn("[TerrainGUI] " .. tostring(err)) end
		return height and height - top
	end

	-- Puts the grass floor level with the other materials. Call it right after computeGround().
	local function levelGrass()
		applyAllPlateDrops()
		levelRevision += 1
		local revision, top = levelRevision, state.topY
		local function place(offset)
			if state.hadPlate then offset = math.max(offset, 0) end -- never below the baseplate
			floor.setTop(top + offset)
			state.topY = floor.top()
			dirty, planTimer = true, 1 -- the grass blades move with the floor
		end
		local key = math.floor(top % 4 * 100 + 0.5) -- the grid repeats every 4 studs, so each height is measured once
		place(surfaceOffsets[key] or 0)
		if surfaceOffsets[key] then return end
		task.spawn(function()
			local offset = measureSurface(top)
			if not offset then return end
			surfaceOffsets[key] = offset
			if unloaded or revision ~= levelRevision or not (state.active and usesFloor() and floor.isOn()) then return end
			place(offset)
		end)
	end

	local dropPending = false
	local function beginBuild(label, wipe)
	    dropPending = false
		state.cleared = false
		state.active = true
		state.label = label
		powerBtn.Text = "ON"
		powerBtn.BackgroundColor3 = C.good
		if not rainbow then displayColor, baseplateColor = grassColor, manualBaseplateColor end
		syncPicker()
		if usesFloor() then
			queue, qi = {}, 1
			announce = false
			clearGrass()
			-- the ground comes back up by the drop, so the floor has to as well
			local higher = next(originalPlateCFrames) and state.drop or 0
			restorePlates()
			local ok = restoreBuilt()
			for mat, color in pairs(originalColors) do terrain:SetMaterialColor(mat, color) end
			floor.color(displayColor)
			if not floor.isOn() and not floor.on(higher) then
				state.active = false
				powerBtn.Text = "OFF"
				powerBtn.BackgroundColor3 = C.bad
				setStatus("Character not ready", C.bad)
				return
			end
			-- the floor sits at the same height as the other materials, also in a map without a baseplate
			pcall(scan) -- ;infbaseplate turns this on without scanning first, so find the baseplates now
			computeGround()
			levelGrass()
			setStatus(ok and "Grass: infinite baseplate on" or "Could not restore the ground", ok and C.good or C.bad)
			return
		end
		floor.off()
	    -- Clear is a transparent floor mode, not the OFF button.
	    if state.material == nil then
	        queue, qi = {}, 1
	        announce, dirty = false, false
	        clearGrass()
	        if not restoreBuilt() then
	            restorePlates()
	            state.active = false
	            powerBtn.Text = "OFF"
	            powerBtn.BackgroundColor3 = C.bad
	            setStatus("Could not restore the ground", C.bad)
	            return
	        end
	        for mat, color in pairs(originalColors) do
	            terrain:SetMaterialColor(mat, color)
	        end
	        restorePlateColors()
	        hideAll()
	        state.needHide = false
	        setStatus("Clear: baseplates invisible, collision unchanged", C.good)
	        return
	    end
	    for mat, color in pairs(originalColors) do
	        if mat ~= state.material then terrain:SetMaterialColor(mat, color) end
	    end
		for _,m in ipairs(MATS) do
	  if m.mat==state.material and target()=="Grass" then
	   terrain:SetMaterialColor(m.mat,m.mat==Enum.Material.Grass and displayColor or m.color)
	  end
	 end
		state.needHide = true
		announce = true
		if wipe then
			if not restoreBuilt() then restorePlates(); state.active=false; powerBtn.Text="OFF"; powerBtn.BackgroundColor3=C.bad; setStatus("Could not restore the ground",C.bad); return end
			clearGrass()
		end
		applyAllPlateDrops()
		if target() == "Baseplates" then applyPickerColor(baseplateColor) end
		dirty = true
		planTimer = 1   -- plan on the very next frame
		setStatus(label .. ": starting...", C.warn)
	end

	local function refreshAll(label)
		floor.off() -- Refresh builds the grass floor again
		pcall(scan)
		computeGround()
		beginBuild(label, true)
	end

	-- Stop generation and restore only regions touched by this script.
	local function clearAll()
	 state.active=false; state.cleared=true; announce=false; queue,qi={},1
	 powerBtn.Text="OFF"; powerBtn.BackgroundColor3=C.bad
	 clearGrass()
	 floor.off()
	 local shown=restorePlates()
	 local restored=restoreBuilt()
	 for mat,color in pairs(originalColors) do terrain:SetMaterialColor(mat,color) end
	 return shown,restored
	end
	track(RunService.Heartbeat:Connect(timed("Baseplate tab", function(dt)
		if not state.active or state.material == nil or dropPending then return end

		planTimer = planTimer + dt
		if planTimer >= 0.25 then
			planTimer = 0
			local f = focusPoint()
			if dirty or not lastFocus or flatDist(f, lastFocus) > 32 then
				dirty = false
				plan(f)
			end
		end

		if qi > #queue then
			if announce then
				announce = false
				setStatus(state.label .. ": ready - ground grows as you move (" .. builtCount .. " chunks)", C.good)
			end
			return
		end

		local t0 = os.clock()
		while qi <= #queue and os.clock() - t0 < BUDGET do
			local item = queue[qi]
			qi = qi + 1
			processItem(item)
			if not state.active then return end
		end

		if announce and qi <= #queue then
			statusTimer = statusTimer + dt
			if statusTimer > 0.2 then
				statusTimer = 0
				setStatus(state.label .. ": building (" .. (#queue - qi + 1) .. " left)", C.warn)
			end
		end
	end)))

	-- ============================================================
	-- BUTTONS
	-- ============================================================

	local selectedIdx = startIdx
	local function highlight(i)
		matBtns[selectedIdx].BackgroundColor3 = C.btn
		matBtns[selectedIdx].TextColor3 = C.btnText
		selectedIdx = i
		matBtns[i].BackgroundColor3 = C.btnSel
		matBtns[i].TextColor3 = C.text
	end

	track(powerBtn.Activated:Connect(function()
	 if state.active then
	  local _,ok=clearAll()
	  setStatus(ok and "OFF - original ground restored" or "OFF - restoration incomplete",ok and C.sub or C.bad)
	 else
	  for i,m in ipairs(MATS) do if m.mat==state.material then highlight(i); break end end
	  refreshAll(state.label)
	 end
	end))

	local function pick(i)
		highlight(i)
		local m = MATS[i]
	    local wasClear, wasFloor = state.material == nil, usesFloor()
	    state.material = m.mat
	    state.label = m.label
	    if state.active then
	        if wasFloor and not usesFloor() then refreshAll(m.label) else beginBuild(m.label, wasClear) end
	    else
	        syncPicker()
	        setStatus(m.label .. " selected - press ON", C.sub)
	    end
	end

	for i = 1, #MATS do
		track(matBtns[i].Activated:Connect(function() pick(i) end))
	end
	track(matReset.Activated:Connect(function() if selectedIdx ~= 1 then pick(1) end end))

	track(refreshBtn.Activated:Connect(function()
		if not state.active then
			pcall(scan)
			computeGround()
			setStatus("Rescanned - press ON to build", C.warn)
		else
			refreshAll(MATS[selectedIdx].label)
		end
	end))

	local function refreshDecorText()
		decorBtn.Text = "Blades: " .. (state.decor and "On" or "Off")
	end
	refreshDecorText()
	local function setDecor(on)
		if on == state.decor then return end
		state.decor = on
		refreshDecorText()
		if state.active then
			dirty = true
			planTimer = 1   -- add or remove the grass pieces right away
		end
	end
	track(decorBtn.Activated:Connect(function() setDecor(not state.decor) end))
	track(decorReset.Activated:Connect(function() setDecor(false) end))

	-- Drop: move the floor immediately; rebuild terrain after typing settles.
	local filteringDrop = false
	local dropRevision = 0
	local function updateDrop(value)
	    value = math.clamp(value, 0, MAX_DROP)
	    if value == state.drop then return end
	    state.drop = value
	    if usesFloor() then
	        -- the grass floor drops with the baseplate, like the other materials, and keeps following you
	        pcall(scan) -- pick up every baseplate piece in the map, so all of them drop by the same amount
	        computeGround()
	        if state.active and floor.isOn() then levelGrass() end
	        return
	    end
	    computeGround()
	    dropRevision += 1
	    local revision = dropRevision
	    if not state.active then return end
	    applyAllPlateDrops()
	    dropPending = true
	    -- Stop old-height generation while the input is being edited.
	    queue, qi = {}, 1
	    dirty, announce = false, false
	    task.delay(0.2, function()
	        if unloaded or not state.active or revision ~= dropRevision then return end
	        computeGround()
	        beginBuild(state.label, true)
	    end)
	end
	-- Never rewrite the text while typing: preserve trailing dots and cursor.
	local function parseDrop(text)
	    text = text:gsub(",", ".")
	    if not text:match("^%d*%.?%d*$") then return nil end
	    return tonumber(text)
	end
	local lastValidDropText = tostring(state.drop)
	track(dropBox:GetPropertyChangedSignal("Text"):Connect(function()
	    if filteringDrop then return end
	    local value = parseDrop(dropBox.Text)
	    if value then
	        lastValidDropText = dropBox.Text:gsub(",", ".")
	        updateDrop(value)
	    end
	end))
	track(dropBox.FocusLost:Connect(function()
	    local value = parseDrop(dropBox.Text)
	    local text = dropBox.Text:gsub(",", ".")
	    if not value then
	        text = lastValidDropText
	        value = parseDrop(text) or state.drop
	    end
	    if value > MAX_DROP then text = tostring(MAX_DROP) end
	    filteringDrop = true
	    dropBox.Text = text
	    filteringDrop = false
	    lastValidDropText = text
	    updateDrop(value)
	end))
	track(dropReset.Activated:Connect(function() dropBox.Text = tostring(DEFAULT_DROP) end)) -- the change above applies it

	-- Chop: how bumpy the grass is
	local function refreshChopText()
		chopBtn.Text = "Chop: " .. CHOPS[state.chopIdx].name
	end
	refreshChopText()
	local function setChop(idx)
		if idx == state.chopIdx then return end
		local wasFloor = usesFloor()
		state.chopIdx = idx
		refreshChopText()
		if state.active and wasFloor ~= usesFloor() then -- between the flat floor and bumpy terrain
			if wasFloor then refreshAll(state.label) else beginBuild(state.label, true) end
			return
		end
		if state.active and state.material ~= nil then
			announce = true
			dirty = true
			planTimer = 1
			setStatus(state.label .. ": reshaping...", C.warn)
		end
	end
	track(chopBtn.Activated:Connect(function() setChop(state.chopIdx % #CHOPS + 1) end))
	track(chopReset.Activated:Connect(function() setChop(1) end))

	-- ============================================================
	-- SLIDER + WINDOW DRAG + COLLAPSE (mouse and touch)
	-- ============================================================

	local function setSlider(n)
		n = math.clamp(n, 0, 1)
		sliderFill.Size = UDim2.new(n, 0, 1, 0)
		knob.Position = UDim2.new(n, 0, 0.5, 0)
		local r = RMIN + n * (RMAX - RMIN)
		state.range = math.clamp(math.floor(r / 64 + 0.5) * 64, RMIN, RMAX)
		rangeVal.Text = tostring(state.range)
		dirty = true
	end
	setSlider((state.range - RMIN) / (RMAX - RMIN))
	track(rangeReset.Activated:Connect(function() setSlider((DEFAULT_RANGE - RMIN) / (RMAX - RMIN)) end))

	local function isPress(i)
		return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
	end
	local function isMove(i)
		return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch
	end

	local sliding = false
	local function slideTo(x)
		local ap, as = sliderTrack.AbsolutePosition, sliderTrack.AbsoluteSize
		if as.X > 0 then
			setSlider((x - ap.X) / as.X)
		end
	end
	local function startSlide(i)
		if isPress(i) then
			sliding = true
			page.ScrollingEnabled = false
			slideTo(i.Position.X)
		end
	end
	track(sliderHit.InputBegan:Connect(startSlide))
	track(knob.InputBegan:Connect(startSlide))
	track(UIS.InputChanged:Connect(function(i)
		if sliding and isMove(i) then slideTo(i.Position.X) end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if sliding and isPress(i) then
			sliding = false
			page.ScrollingEnabled = true
		end
	end))

	env.TerrainGUIUnload = function()
	 unloaded=true
	 local _,restored=clearAll()
	 if not restored then warn("[TerrainGUI] Some terrain could not be restored") end
	 for _,c in ipairs(env.TerrainGUIConns or {}) do c:Disconnect() end
	 env.TerrainGUIConns=nil; env.TerrainOrigTrans=nil; env.TerrainGUIUnload=nil
	 grassFolder:Destroy(); content:Destroy()
	 onUnload()
	end

	-- ============================================================
	-- NEW BASEPLATES (streaming / respawned maps)
	-- ============================================================

	track(workspace.DescendantAdded:Connect(timed("Baseplate tab (watching for floors)", function(d)
		-- Off: remember nothing. A streaming map adds thousands of parts, and every big one would otherwise stay in memory for good.
		if not state.active or not d:IsA("BasePart") then return end
		local s = d.Size
		if not (s.X >= 16 and s.Z >= 16 or s.X > 100 or s.Z > 100 or nameLooksLikeFloor(d.Name)) then return end
		task.delay(0.3, function()
			if unloaded or not state.active or plates[d] or not d.Parent then return end
			if not isBaseplate(d) then return end
			plates[d] = true
	        if originalPlateColors[d] == nil then originalPlateColors[d] = d.Color end
			if state.cleared or not state.active then return end
			if usesFloor() then -- grass floor: a baseplate that loads later drops with the rest, so it matches the grass
				if not state.hadPlate then -- the game's real baseplate just loaded, so move the grass to its height
					pcall(scan)
					computeGround()
					levelGrass()
				else
					applyPlateDrop(d)
				end
				return
			end
			if not state.hadPlate then
				-- the game's real baseplate just loaded, so rebuild at its height
				computeGround()
				beginBuild(state.label, true)
	        else
	            applyPlateDrop(d)
	            if state.material == nil or target() == "Baseplates" or not state.needHide then
	                pcall(hide, d)
	            end
	        end
		end)
	end)))

	-- Starts OFF: nothing in the game changes until you press ON
	highlight(selectedIdx)
	syncPicker()
	setStatus("OFF - pick a material and press ON", C.sub)
	local function grassOn() -- ;infbaseplate is on: show that here
		state.chopIdx = 1
		refreshChopText()
		highlight(1)
		state.material, state.label = MATS[1].mat, MATS[1].label
		beginBuild(state.label, true)
	end
	if floor.isOn() then grassOn() end

	return {
		unload = env.TerrainGUIUnload,
		repaint = repaint,
		grassOn = grassOn,
		off = function()
			if not state.active then return false end
			local _, ok = clearAll()
			setStatus(ok and "OFF - original ground restored" or "OFF - restoration incomplete", ok and C.sub or C.bad)
			return true
		end,
		get = function() -- for auto-save
			return {material = MATS[selectedIdx].label, range = state.range, drop = state.drop, chop = state.chopIdx,
				blades = state.decor, plateColor = manualBaseplateColor:ToHex(), grassColor = grassColor:ToHex()}
		end,
	}
end

openTerrain = function()
	if terrainTool or terrainLoading then return end
	terrainLoading = true
	local ok, result = pcall(loadTerrain, terrainPage, terrainSaved, floorControl, function()
		if terrainTool then terrainSaved = terrainTool.get() end
		terrainTool = nil
	end)
	terrainLoading = false
	if ok then
		terrainTool = result
	else
		warn("[CommandBar] Baseplate tab: "..tostring(result))
		notify("Baseplate tab failed to load - see F9")
	end
end
options["Terrain"] = { -- old name kept so earlier saves still load
	-- auto-saved with the options; ON/OFF is not saved
	get = function() return terrainTool and terrainTool.get() or terrainSaved end,
	set = function(value)
		if type(value) ~= "table" then return end
		terrainSaved = value
		if value.grassColor == "635f62" then value.grassColor = nil end -- the old gray default
		local ok, color = pcall(Color3.fromHex, value.grassColor)
		if ok and color then floorControl.color(color) end
	end,
}

---------------- Changing and undoing values ----------------
-- change() remembers what a value was before the first change, undo() puts that back.
-- Kept in _G so running the script again doesn't mistake your changes for the game's values.
local before = _G.CommandBarBefore or {}
_G.CommandBarBefore = before
local function change(obj, prop, value)
	before[obj] = before[obj] or {}
	if before[obj][prop] == nil then before[obj][prop] = obj[prop] end
	obj[prop] = value
end
local function undo(obj, ...)
	local old = obj and before[obj]
	if not old then return end
	for _, prop in ipairs({...}) do
		if old[prop] ~= nil then obj[prop], old[prop] = old[prop], nil end
	end
	if not next(old) then before[obj] = nil end
end

---------------- FTP ----------------
-- While ;ftp is on, the FTP key (F by default) teleports you to your mouse, as many times as you like
local ftp, unsit, ftpGo = false, nil, nil
;(function() -- a function so its helpers don't count against the 200 locals the main script may have
	local warned = 0 -- when "point at something" was last said (so holding the key doesn't spam it)
	local function solid(part) return part.CanCollide and part.Transparency < 0.95 end

	local function spot() -- where the mouse points: the first thing you can see and stand on
		local mouse = player:GetMouse()
		local part = mouse.Target
		if not part then return nil end -- the sky
		local hitPos = mouse.Hit.Position
		if solid(part) then return hitPos end
		-- An invisible wall, a zone or an effect is in the way: look past it along the same line, up to 20 of them deep
		local cam = workspace.CurrentCamera
		if not cam then return nil end
		local from = cam.CFrame.Position
		local direction = (hitPos - from).Unit * 5000
		local skip = {part, char()}
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		for _ = 1, 20 do
			params.FilterDescendantsInstances = skip
			local hit = workspace:Raycast(from, direction, params)
			if not hit then return nil end
			if solid(hit.Instance) then return hit.Position end
			table.insert(skip, hit.Instance)
		end
		return nil
	end

	ftpGo = function()
		local h, r = hum(), root()
		if not (h and r) or h.Health <= 0 then return end
		local pos = spot()
		local void = tonumber(workspace.FallenPartsDestroyHeight) or -500
		if pos and void == void and pos.Y < void + 10 then pos = nil end -- would land you in the void (fine with ;infvoid)
		if not pos then
			if os.clock() >= warned then
				warned = os.clock() + 2
				notify("FTP: point your mouse at something to stand on")
			end
			return
		end
		unsit() -- off someone's head
		if h.SeatPart then -- out of a car or chair first, or it comes along
			h.Sit = false
			task.wait()
			r = root()
			if not r then return end
		end
		r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero -- no falling speed carried over
		local target = pos + Vector3.new(0, 3, 0)
		local look = r.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		char():PivotTo(flat.Magnitude > 0.01 and CFrame.lookAt(target, target + flat) or CFrame.new(target)) -- keeps facing the same way
	end
end)()

---------------- Head sit ----------------
-- This is the HeadSit script itself, without its window
local HeadSit: any, sitState: any = {}, nil
function HeadSit.setStatus(msg) notify(msg) end
;(function()
	local function getGlobal(name)
		local ok, val = pcall(function() return rawget(getfenv(), name) end)
		if ok and val ~= nil then return val end
		ok, val = pcall(function() return rawget(_G, name) end)
		if ok and val ~= nil then return val end
		return nil
	end

	local sethiddenproperty =
		   getGlobal("sethiddenproperty")
		or getGlobal("set_hidden_property")
		or getGlobal("set_hidden_prop")

	local function getRoot(character)
		if not character then return nil end
		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum and hum.RootPart then return hum.RootPart end
		return character:FindFirstChild("HumanoidRootPart")
			or character:FindFirstChild("Torso")
			or character:FindFirstChild("UpperTorso")
	end

	local function getHead(character)
		return character and character:FindFirstChild("Head")
	end

	-- Center of the head to the top of it
	local function headTop(head)
		local mesh = head:FindFirstChildOfClass("SpecialMesh") -- classic heads are drawn bigger than the part
		local scale = mesh and mesh.MeshType == Enum.MeshType.Head and mesh.Scale.Y or 1
		return head.Size.Y * scale / 2
	end

	-- Your root part down to the underside of your legs when sitting
	local function seatHeight(character, root)
		local lower, leg = character:FindFirstChild("LowerTorso"), character:FindFirstChild("LeftUpperLeg")
		if lower and leg then -- R15: follow the joints, so any body scale works
			local a, b = root:FindFirstChild("RootRigAttachment"), lower:FindFirstChild("RootRigAttachment")
			local hip = lower:FindFirstChild("LeftHipRigAttachment")
			if a and b and hip then
				return b.Position.Y - a.Position.Y - hip.Position.Y + leg.Size.Z / 2
			end
		end
		local torso, leg6 = character:FindFirstChild("Torso"), character:FindFirstChild("Left Leg")
		if torso and leg6 then return torso.Size.Y / 2 + leg6.Size.Z / 2 end -- R6
		return root.Size.Y / 2 + 0.5
	end

	-- Where your root part goes, measured from their head: on top of it, plus your X, Y, Z
	function HeadSit.place(head)
		local root = getRoot(player.Character)
		local up = root and headTop(head) + seatHeight(player.Character, root) or 2
		return CFrame.new(0, up, 0) * sitState.offset
	end

	function HeadSit.resolve(query)
		if not query or query == "" or tostring(query):lower() == "me" then
			return player
		end
		local lower = tostring(query):lower()

		if lower == "nearest" then
			local myRoot = getRoot(player.Character)
			if not myRoot then return nil end
			local best, bestDist = nil, math.huge
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= player and p.Character then
					local r = getRoot(p.Character)
					if r then
						local d = (r.Position - myRoot.Position).Magnitude
						if d < bestDist then best, bestDist = p, d end
					end
				end
			end
			return best
		end

		if lower == "random" then
			local list = {}
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= player and p.Character and getRoot(p.Character) then
					list[#list+1] = p
				end
			end
			if #list == 0 then return nil end
			return list[math.random(1, #list)]
		end

		if lower == player.Name:lower() then return player end
		local match = matchPlayers(lower)[1] -- same order as the list under the command bar
		if match then return match end
		return nil
	end

	sitState = {
		active    = false,
		target    = nil,
		conn      = nil,
		attach    = nil,
		charConn  = nil,
		stateConn = nil,
		moveConn  = nil,
		offset    = CFrame.new(0, 0, 0), -- your X, Y, Z on top of the automatic spot
		respawning = false,
		teleport  = true,
		autoStop  = {
			jump = true,
			move = true,
			fall = false,
		},
	}


	local function detachPhysics()
		if sitState.attach then
			for _, obj in ipairs(sitState.attach) do
				pcall(function() obj:Destroy() end)
			end
			sitState.attach = nil
		end
	end

	local function restoreHumanoid()
		local char = player.Character
		if not char then return end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		pcall(function()
			hum.PlatformStand = false
			hum.AutoRotate = true
			hum.Sit = false
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end)
		local root = getRoot(char)
		if root then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
	end

	local function attachFallback(myRoot, targetHead)
		detachPhysics()
		local list = {}

		local att0 = Instance.new("Attachment"); att0.Name = "NS_Att0"; att0.Parent = myRoot
		local att1 = Instance.new("Attachment"); att1.Name = "NS_Att1"; att1.Parent = targetHead

		local alignPos = Instance.new("AlignPosition")
		alignPos.Name            = "NS_AlignPos"
		alignPos.Attachment0     = att0
		alignPos.Attachment1     = att1
		alignPos.RigidityEnabled = true
		alignPos.MaxForce        = 1e9
		alignPos.Responsiveness  = 200
		alignPos.Parent          = myRoot

		local alignOri = Instance.new("AlignOrientation")
		alignOri.Name            = "NS_AlignOri"
		alignOri.Attachment0     = att0
		alignOri.Attachment1     = att1
		alignOri.RigidityEnabled = true
		alignOri.MaxTorque       = 1e9
		alignOri.Responsiveness  = 200
		alignOri.Parent          = myRoot

		list[#list+1] = att0
		list[#list+1] = att1
		list[#list+1] = alignPos
		list[#list+1] = alignOri
		sitState.attach = list

		att0.CFrame = HeadSit.place(targetHead):Inverse()
	end

	-- Reliable teleport

	local function teleportToTarget(target, frames)
		frames = frames or 6
		if not target or not target.Character then return false end

		local char = player.Character
		if not char then return false end

		local head0 = getHead(target.Character)
		if not head0 then return false end

		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			pcall(function()
				hum.Sit = false
				hum.PlatformStand = false
				hum.AutoRotate = true
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end)
		end

		local root = getRoot(char)
		if root then
			pcall(function()
				root.AssemblyLinearVelocity  = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end)
		end

		local dest = head0.CFrame * HeadSit.place(head0)
		pcall(function() char:PivotTo(dest) end)

		for i = 1, frames do
			RunService.Heartbeat:Wait()
			local c = player.Character
			if not c or c ~= char then break end
			local h = getHead(target.Character)
			if not h then break end
			local r = getRoot(c)
			if not r then break end
			local d = h.CFrame * HeadSit.place(h)
			pcall(function() c:PivotTo(d) end)
			pcall(function()
				r.CFrame = d
				r.AssemblyLinearVelocity  = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
			end)
		end

		return true
	end

	-- Auto-stop watchers

	local function watchHumanoid(hum)
		if sitState.stateConn then pcall(function() sitState.stateConn:Disconnect() end) end
		if sitState.moveConn  then pcall(function() sitState.moveConn:Disconnect()  end) end
		sitState.stateConn, sitState.moveConn = nil, nil

		if not hum then return end

		sitState.stateConn = hum.StateChanged:Connect(function(_, new)
			if not sitState.active then return end

			if sitState.autoStop.jump
			and new == Enum.HumanoidStateType.Jumping then
				HeadSit.setStatus("Auto-stop: jumped.")
				HeadSit.stop()
				return
			end

			local targetAlive = sitState.target and getHead(sitState.target.Character)
			if sitState.autoStop.fall and targetAlive
			and new == Enum.HumanoidStateType.Freefall then
				HeadSit.setStatus("Auto-stop: falling.")
				HeadSit.stop()
				return
			end
		end)

		sitState.moveConn = RunService.Heartbeat:Connect(timed("Head sit (auto stop)", function()
			if not sitState.active then return end
			if not sitState.autoStop.move then return end
			if not hum.Parent then return end
			if hum.MoveDirection.Magnitude > 0.1 then
				HeadSit.setStatus("Auto-stop: moved.")
				HeadSit.stop()
			end
		end))
	end

	-- Start / Stop

	-- What HE sees: your position is worked out from where he was a moment ago, and then takes time to reach him, so you
	-- trail behind. So you are placed ahead of him, where he will be by the time it arrives.
	-- HeadSit.lead (;hslead): nil = automatic, a number = that many seconds, "sync" = the hidden property below instead
	local function setSync(myRoot, part) -- sends your position relative to his body. Roblox can accept this and still ignore it,
		-- and nothing here can tell, so it is only used when asked for (;hslead sync)
		if not sethiddenproperty then return false end
		local old = pcall(sethiddenproperty, myRoot, "PhysicsRepRootPart", part)
		local new = pcall(sethiddenproperty, myRoot, "PhysicsRepRootRef", part) -- added by Roblox in September 2026
		return old or new
	end
	HeadSit.leadTime = function()
		if type(HeadSit.lead) == "number" then return HeadSit.lead end
		-- kept small on purpose: too much throws you out in front of him, which looks worse than trailing a little
		return math.clamp(player:GetNetworkPing() * 2 + 0.03, 0.05, 0.2)
	end
	-- The lead is only for the others: on your own screen you always sit right on his head.
	--   just before the picture is drawn: on his head
	--   before and after physics (Roblox sends your position after that): on his head plus the lead
	local function startFollowing(target)
		if not getRoot(player.Character) or not getHead(target.Character) then return false end
		local ahead = Vector3.zero -- how far in front of him, smoothed so it doesn't shake
		local lastPos, speed = nil, 0 -- how fast he really gets around
		local function put(offset)
			if not sitState.active or sitState.respawning then return end
			local mr, th = getRoot(player.Character), getHead(target.Character)
			if not (mr and th) then return end -- target respawning; we re-sit when they're back
			mr.CFrame = th.CFrame * HeadSit.place(th) + offset
			mr.AssemblyLinearVelocity = Vector3.zero -- a speed of your own would carry you even further forward
			mr.AssemblyAngularVelocity = Vector3.zero
		end
		sitState.conn = RunService.PreSimulation:Connect(timed("Head sit (keeping you on)", function(dt)
			if not sitState.active or sitState.respawning then return end
			local mr = getRoot(player.Character)
			local th = getHead(target.Character)
			if not mr then
				HeadSit.stop()
				return
			end
			if not th then return end
			dt = math.max(dt or 1 / 60, 0.001)

			local synced = false
			if HeadSit.lead == "sync" then
				synced = setSync(mr, getRoot(target.Character) or th)
			elseif sitState.synced then
				setSync(mr, nil)
			end
			sitState.synced = synced

			local pos = th.CFrame.Position
			if lastPos then
				local moved = Vector3.new(pos.X - lastPos.X, 0, pos.Z - lastPos.Z).Magnitude / dt
				speed = speed + (math.min(moved, 200) - speed) * (1 - math.exp(-dt * 15))
			end
			lastPos = pos
			local velocity = Vector3.zero
			if not synced and speed > 1 then -- standing still: no lead at all, whatever his velocity claims
				local v = th.AssemblyLinearVelocity
				velocity = Vector3.new(v.X, 0, v.Z) -- not up and down, or jumps would throw you around
				local most = speed * 1.5
				if velocity.Magnitude > most then velocity = velocity.Unit * most end
			end
			local want = velocity * HeadSit.leadTime()
			local most = HeadSit.lead and 8 or 3 -- studs; never far in front, however fast he goes
			if want.Magnitude > most then want = want.Unit * most end
			ahead = ahead:Lerp(want, 1 - math.exp(-dt * 20))
			put(ahead)

			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum then
				if hum.Sit ~= true then hum.Sit = true end
				if hum.AutoRotate ~= false then hum.AutoRotate = false end
				if hum.PlatformStand ~= false then hum.PlatformStand = false end
			end
		end))
		sitState.sendConn = RunService.Heartbeat:Connect(timed("Head sit (what others see)", function() put(ahead) end))
		RunService:BindToRenderStep("CommandBarHeadSit", Enum.RenderPriority.Camera.Value - 1, timed("Head sit (what you see)", function()
			put(Vector3.zero)
		end))
		sitState.synced = HeadSit.lead == "sync" and setSync(getRoot(player.Character), getRoot(target.Character) or getHead(target.Character))
		return true
	end

	function HeadSit.start(query)
		if sitState.respawning then return false end

		if sitState.active then
			HeadSit.stop()
			task.wait(0.05)
		end

		local target = HeadSit.resolve(query)
		if not target then
			HeadSit.setStatus("Player not found: " .. tostring(query))
			return false
		end
		if target == player then
			HeadSit.setStatus("Cannot sit on yourself.")
			return false
		end
		if not target.Character or not getHead(target.Character) then
			HeadSit.setStatus("Target has no character/head yet.")
			return false
		end

		local char = player.Character
		if not char then
			HeadSit.setStatus("You have no character.")
			return false
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		local myRoot = getRoot(char)
		if not hum or not myRoot then
			HeadSit.setStatus("You have no Humanoid/RootPart.")
			return false
		end

		if sitState.teleport then
			HeadSit.setStatus("Teleporting to " .. target.Name .. "…",
				Color3.fromRGB(0, 255, 240))
			local tpOk = teleportToTarget(target, 6)
			if not tpOk then
				HeadSit.setStatus("Teleport failed, sitting in place.")
			else
				task.wait(0.1)
			end
		end

		if not gui.Parent then return false end -- a newer copy of the command bar took over
		sitState.active = true
		sitState.target = target

		hum.PlatformStand = false
		hum.AutoRotate = false
		hum.Sit = true

		if sitState.charConn then
			pcall(function() sitState.charConn:Disconnect() end)
			sitState.charConn = nil
		end
		sitState.charConn = player.CharacterAdded:Connect(function()
			if not sitState.active then return end
			sitState.respawning = true
			HeadSit.stop()
			task.wait(0.7)
			sitState.respawning = false
			if sitState.target then
				HeadSit.start(sitState.target.Name)
			end
		end)

		watchHumanoid(hum)

		-- follow the target through resets
		if sitState.targetConn then pcall(function() sitState.targetConn:Disconnect() end) end
		sitState.targetConn = target.CharacterAdded:Connect(function(newChar)
			if not sitState.active or sitState.target ~= target then return end
			HeadSit.setStatus("Target respawned, sitting again...")
			newChar:WaitForChild("Head", 10)
			task.wait(0.3)
			if sitState.active and sitState.target == target and target.Parent then
				HeadSit.start(target.Name)
			end
		end)
		if sitState.spectating then HeadSit.spectate(true) end

		local followed = startFollowing(target)
		if not followed then
			attachFallback(myRoot, getHead(target.Character))
		end

		HeadSit.setStatus(
			"Sitting on " .. target.Name .. (not followed and "  [align]" or sitState.synced and "  [sync]" or "  [lead]"),
			Color3.fromRGB(0, 255, 180)
		)
		return true
	end

	function HeadSit.stop()
		if not sitState.active then return end
		sitState.active = false

		if sitState.conn      then pcall(function() sitState.conn:Disconnect()      end); sitState.conn = nil      end
		if sitState.sendConn  then pcall(function() sitState.sendConn:Disconnect()  end); sitState.sendConn = nil  end
		pcall(function() RunService:UnbindFromRenderStep("CommandBarHeadSit") end)
		if sitState.charConn  then pcall(function() sitState.charConn:Disconnect()  end); sitState.charConn = nil  end
		if sitState.stateConn then pcall(function() sitState.stateConn:Disconnect() end); sitState.stateConn = nil end
		if sitState.moveConn  then pcall(function() sitState.moveConn:Disconnect()  end); sitState.moveConn = nil  end
		if sitState.targetConn then pcall(function() sitState.targetConn:Disconnect() end); sitState.targetConn = nil end

		detachPhysics()

		if sethiddenproperty then
			local root = getRoot(player.Character)
			if root then
				pcall(sethiddenproperty, root, "PhysicsRepRootPart", nil)
				pcall(sethiddenproperty, root, "PhysicsRepRootRef", nil)
			end
		end

		restoreHumanoid()
		-- camera back on you (Spectate stays switched on for your next sit)
		if sitState.spectating then
			local cam = workspace.CurrentCamera
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if cam and hum then cam.CameraSubject = hum end
		end
		HeadSit.setStatus("Stopped.")
	end

	function HeadSit.reapply()
		if sitState.active and sitState.target then
			if sitState.teleport then
				teleportToTarget(sitState.target, 6)
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if hum and sitState.active then hum.AutoRotate, hum.Sit = false, true end -- the teleport stands you up
			end
			HeadSit.setStatus("Re-applied to " .. sitState.target.Name,
				Color3.fromRGB(0, 255, 180))
		else
			HeadSit.setStatus("Not sitting on anyone.")
		end
	end

	-- Watch the target (or a given player) through the camera; false puts it back on you
	function HeadSit.spectate(on, who)
		HeadSit.unwatch() -- the spectate window lets go of the camera
		sitState.spectating = on and true or false
		local cam = workspace.CurrentCamera
		local whom = on and (who or sitState.target) or player
		local hum = whom and whom.Character and whom.Character:FindFirstChildOfClass("Humanoid")
		if cam and hum then cam.CameraSubject = hum end
	end

	-- Players other than you, alphabetical (used by Prev / Next)
	local function otherPlayers()
		local list = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= player and p.Character and getHead(p.Character) then list[#list+1] = p end
		end
		table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)
		return list
	end

	function HeadSit.cycle(step)
		local list = otherPlayers()
		if #list == 0 then HeadSit.setStatus("No other players."); return end
		local idx = 0
		for i, p in ipairs(list) do if p == sitState.target then idx = i; break end end
		local nextIdx = ((idx - 1 + step) % #list) + 1
		if idx == 0 then nextIdx = step > 0 and 1 or #list end
		HeadSit.start(list[nextIdx].Name)
	end
end)()

unsit = function(msg)
	if not sitState.active then return end
	HeadSit.stop()
	if msg then notify(msg) end
end
local function sitOn(query)
	if not query then -- no name: your last target
		if not (sitState.target and sitState.target.Parent) then return notify("Type a player's name") end
		query = sitState.target.Name
	end
	local p = HeadSit.resolve(query)
	if p and p ~= player then
		if flying then setFly(false) end
		if following then
			following = nil
			hum():MoveTo(root().Position) -- cancel the walk, or it would count as you moving
		end
		unspin()
		query = p.Name
	end
	HeadSit.start(query)
	return nil
end
track(RunService.Stepped:Connect(timed("Head sit", function()
	if not sitState.active then return end
	if sitState.target.Parent ~= Players then
		unsit(sitState.target.Name.." left")
	elseif flying or following then
		unsit()
		if flying then setFly(true) end -- getting off stands you up, which would cancel the fly
	elseif sitState.attach then -- keep the spot right if either of you changes size, or you change X, Y, Z
		local head = sitState.target.Character and sitState.target.Character:FindFirstChild("Head")
		if head and root() then sitState.attach[1].CFrame = HeadSit.place(head):Inverse() end
	end
end)))

local sitXYZ -- your adjustment as plain numbers; 0, 0, 0 is right on top of the head
local sitBoxes, sitRows = {}, {} -- the X, Y, Z boxes in the Head sit tab
local function setSitOffset(xyz) -- nil: back to the default
	local new = {0, 0, 0}
	for i = 1, 3 do
		local n = type(xyz) == "table" and tonumber(xyz[i])
		if n and math.abs(n) < 10000 then new[i] = n end
	end
	sitXYZ, sitState.offset = new, CFrame.new(new[1], new[2], new[3])
	for i, box in ipairs(sitBoxes) do box.Text = string.format("%g", new[i]) end
end
;(function()
	sitRows[1] = make("TextLabel", {Size=UDim2.new(1,-8,0,24), LayoutOrder=-2, BorderSizePixel=0, TextSize=14,
		TextXAlignment=Enum.TextXAlignment.Left, Text="  Adjust X, Y, Z (0 = auto, on top)"}, cmdPage)
	sitRows[2] = make("Frame", {Size=UDim2.new(1,-8,0,36), LayoutOrder=-1, BorderSizePixel=0}, cmdPage)
	for i, axis in ipairs({"X","Y","Z"}) do
		local left = (i-1) * 86
		make("TextLabel", {Size=UDim2.new(0,20,0,28), Position=UDim2.new(0,left+4,0,4), BorderSizePixel=0, TextSize=14, Text=axis}, sitRows[2])
		local box = make("TextBox", {Size=UDim2.new(0,56,0,28), Position=UDim2.new(0,left+26,0,4), TextSize=14, Text="",
			ClearTextOnFocus=false, ClipsDescendants=true}, sitRows[2])
		sitBoxes[i] = box
		box.FocusLost:Connect(function() -- applies right away, even while sitting; not a number: keep the old one
			local xyz = table.clone(sitXYZ)
			xyz[i] = tonumber(box.Text) or xyz[i]
			setSitOffset(xyz)
		end)
	end
	make("TextButton", {Size=UDim2.new(0,50,0,28), Position=UDim2.new(0,264,0,4), TextSize=14, Text="Reset"}, sitRows[2])
		.Activated:Connect(function() setSitOffset() end)
	setSitOffset()
	-- listed with the options so it auto-saves; nothing is stored while it is the default
	local default = table.concat(sitXYZ, ",")
	options["Head adjust"] = {
		get = function() return table.concat(sitXYZ, ",") ~= default and sitXYZ or nil end,
		set = setSitOffset,
	}
end)()

---------------- Hide players ----------------
-- Makes people vanish from your screen only: body, name, effects and sounds, and you walk through them
local Esp, Hide, LowGfx, Mute = {on = false}, {}, {on = false}, {}
;(function()
	local hidden = {} -- [UserId] = true, from ;hide
	local perm = {} -- [UserId] = their name, from ;permhide. Saved, so they stay hidden in every server.
	local function isOn(id) return hidden[id] ~= nil or perm[id] ~= nil end
	-- [object] = {property = value before}. Not a weak table: Roblox can drop parts from those
	-- while they still exist, and then they couldn't be put back.
	local saved = {}
	local function set(o, props)
		local old = saved[o] or {}
		for k, v in pairs(props) do
			pcall(function()
				if old[k] == nil then old[k] = o[k] end
				o[k] = v
			end)
		end
		saved[o] = old
	end
	local OFF = {Enabled = false}
	local function hideObject(o)
		if o:IsA("BasePart") then
			set(o, {LocalTransparencyModifier = 1, CanCollide = false})
		elseif o:IsA("Decal") then -- faces and textures
			set(o, {LocalTransparencyModifier = 1})
		elseif o:IsA("Humanoid") then -- name and health bar over their head
			set(o, {DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None})
		elseif o:IsA("Sound") then
			set(o, {Volume = 0})
		elseif o:IsA("LayerCollector") or o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam") or o:IsA("Fire")
			or o:IsA("Smoke") or o:IsA("Sparkles") or o:IsA("Light") or o:IsA("Highlight") then
			set(o, OFF)
		end
	end
	local function show(character)
		for _, o in ipairs(character:GetDescendants()) do
			local old = saved[o]
			if old then
				for k, v in pairs(old) do pcall(function() o[k] = v end) end
				saved[o] = nil
			end
			-- other players' parts are always fully shown normally, so never leave one invisible
			if o:IsA("BasePart") or o:IsA("Decal") then pcall(function() o.LocalTransparencyModifier = 0 end) end
		end
		for o in pairs(saved) do -- forget parts of old characters that are gone
			if not o.Parent then saved[o] = nil end
		end
	end
	Hide.owner = function(o) -- the player whose character this is part of
		while o and o ~= workspace do
			local p = Players:GetPlayerFromCharacter(o)
			if p then return p end
			o = o.Parent
		end
		return nil
	end
	local tagLeaderboard -- the HIDDEN tag in the leaderboard, below
	Hide.isHidden = function(p) return isOn(p.UserId) end
	Hide.isPerm = function(id) return perm[id] ~= nil end
	Hide.set = function(p, on)
		hidden[p.UserId] = on or nil
		if not isOn(p.UserId) and p.Character then show(p.Character) end -- hiding happens in the loop below
		pcall(tagLeaderboard)
	end
	Hide.setPerm = function(id, name, on)
		perm[id] = on and name or nil
		local p = Players:GetPlayerByUserId(id)
		if p and not isOn(id) and p.Character then show(p.Character) end
		pcall(tagLeaderboard)
	end
	Hide.permList = function() return perm end
	-- ;unpermmute on someone still hidden: what their sound goes back to when they are shown
	Hide.handOff = function(o, k, v)
		if saved[o] and saved[o][k] ~= nil then saved[o][k] = v; return true end
		return nil
	end
	-- A red HIDDEN tag next to their name in Roblox's leaderboard (top right). Only you see it.
	-- Roblox redraws the leaderboard often, so this checks twice a second and puts it back.
	local TAG = "CommandBarHiddenTag"
	local tags, found = {}, {} -- tags: [player] = the tag we made; found: [player] = their name label
	local function leaderboardName(p) -- their name in the leaderboard, if it can be reached
		local f = found[p]
		if f and f.Parent and f:IsDescendantOf(coreGui) then return f end -- still the same one, no searching
		local list = coreGui:FindFirstChild("PlayerList")
		local entry = list and list:FindFirstChild("p_"..p.UserId, true)
		local label
		if entry then
			for _, o in ipairs(entry:GetDescendants()) do
				if o:IsA("TextLabel") and o.Name ~= TAG and (o.Text == p.DisplayName or o.Text == p.Name or o.Text == "@"..p.Name) then
					label = o
					break
				end
			end
		end
		found[p] = label
		return label
	end
	tagLeaderboard = function()
		for p, tag in pairs(tags) do -- people who left
			if p.Parent ~= Players then tag:Destroy(); tags[p] = nil end
		end
		for p in pairs(found) do
			if p.Parent ~= Players then found[p] = nil end
		end
		for _, p in ipairs(Players:GetPlayers()) do
			local words = {}
			if isOn(p.UserId) then table.insert(words, "HIDDEN") end
			if Mute.isMuted and Mute.isMuted(p.UserId) then table.insert(words, "MUTED") end
			if #words > 0 or tags[p] then -- only the people who have (or need) a tag
			pcall(function() -- the leaderboard may not be reachable, or may be built differently
				local label = leaderboardName(p)
				local tag = label and label:FindFirstChild(TAG)
				if tags[p] and tags[p] ~= tag then tags[p]:Destroy(); tags[p] = nil end -- Roblox redrew their row
				if not label then return end
				if #words == 0 then
					if tag then tag:Destroy() end
					tags[p] = nil
					return
				end
				if not tag then
					tag = Instance.new("TextLabel")
					tag.Name, tag.BackgroundTransparency = TAG, 1
					tag.Font, tag.TextColor3 = Enum.Font.GothamBold, Color3.fromRGB(255, 90, 90)
					tag.TextXAlignment, tag.AutomaticSize = Enum.TextXAlignment.Left, Enum.AutomaticSize.X
					tag.AnchorPoint, tag.Size = Vector2.new(0, 0.5), UDim2.new(0, 0, 1, 0)
					tag.Parent = label
				end
				tags[p] = tag
				tag.Text = table.concat(words, " ")
				tag.TextSize, tag.ZIndex = math.max(label.TextSize - 3, 9), label.ZIndex + 1
				-- right after their name
				local x = label.TextXAlignment == Enum.TextXAlignment.Left and label.TextBounds.X + 6 or label.AbsoluteSize.X + 6
				tag.Position = UDim2.new(0, x, 0.5, 0)
			end)
			end
		end
	end
	task.spawn(function()
		while gui.Parent do
			-- nothing to do (and nothing searched) unless someone is hidden or muted, or a tag is still up
			if next(hidden) or next(perm) or (Mute.any and Mute.any()) or next(tags) then timed("Leaderboard tags", pcall)(tagLeaderboard) end
			task.wait(0.5)
		end
	end)
	Hide.tags = function() pcall(tagLeaderboard) end
	Hide.clear = function(everything) -- ;unhide all keeps ;permhide people hidden; unloading shows everyone
		if everything then perm = {} end
		for _, p in ipairs(Players:GetPlayers()) do
			if hidden[p.UserId] then Hide.set(p, false) end
			if everything and p ~= player and p.Character then show(p.Character) end
		end
		hidden = {}
		pcall(tagLeaderboard) -- takes the tags off
	end
	-- A hidden character is gone through once, then anything added to it (respawns, tools, hats) is hidden the
	-- moment it appears. Collision is checked every frame, on a list of its parts that is reused, so the game can't
	-- turn it back on.
	local watching = {} -- [character] = {p = player, conn = connection}
	track(RunService.Stepped:Connect(timed("Hide", function()
		for c, w in pairs(watching) do
			if not (w.p.Character == c and w.p.Parent == Players and isOn(w.p.UserId)) then w.conn:Disconnect(); watching[c] = nil end
		end
		if not (next(hidden) or next(perm)) then return end
		for _, p in ipairs(Players:GetPlayers()) do
			local c = p.Character
			if c and p ~= player and isOn(p.UserId) then
				if not watching[c] then
					watching[c] = {p = p, conn = c.DescendantAdded:Connect(function(o)
						if not saved[o] then pcall(hideObject, o) end
					end)}
					for _, o in ipairs(c:GetDescendants()) do
						if not saved[o] then hideObject(o) end
					end
				end
				for _, part in ipairs(bodyParts(c)) do
					if part.CanCollide then part.CanCollide = false end
				end
			end
		end
	end)))
	gui.Destroying:Connect(function()
		for _, w in pairs(watching) do w.conn:Disconnect() end
		watching = {}
	end)
end)()

---------------- Perm mute ----------------
-- ;permmute: their voice chat, the sounds from their character (boombox, tools, emotes) and their chat
-- messages and bubbles, for you only. Saved, so it follows them into every server.
-- Roblox has no official way for a script to do this, so each part is tried separately and skipped if the game blocks it.
;(function()
	local TextChatService = game:GetService("TextChatService")
	local muted = {} -- [UserId] = their name
	local sounds, devices, paused = {}, {}, {} -- what was changed, to put back: [Sound] = volume, [AudioDeviceInput] = Muted, [UserId] = true
	local hooked, original = false, nil
	Mute.isMuted = function(id) return muted[id] ~= nil end
	Mute.any = function() return next(muted) ~= nil end
	Mute.list = function() return muted end
	local function pause(id, on) -- voice chat, the way Roblox's own player list mutes someone
		if (paused[id] == true) == on then return end
		local ok = pcall(function()
			local voice: any = game:GetService("VoiceChatInternal")
			voice:SubscribePause(id, on)
		end)
		paused[id] = (ok and on) or nil
	end
	local function hookChat() -- blanks their messages before your chat shows them (only if the game's own handler can be kept)
		if hooked or type(exec.getcallbackvalue) ~= "function" then return end
		local ok, old = pcall(exec.getcallbackvalue, TextChatService, "OnIncomingMessage")
		if not ok then return end
		hooked, original = true, old
		pcall(function()
			TextChatService.OnIncomingMessage = function(message)
				local source = message.TextSource
				if source and muted[source.UserId] then
					local blank = Instance.new("TextChatMessageProperties")
					blank.Text, blank.PrefixText = "", ""
					return blank
				end
				if original then return original(message) end
				return nil
			end
		end)
	end
	local function unhookChat()
		if not hooked then return end
		hooked = false
		pcall(function() TextChatService.OnIncomingMessage = original end)
	end
	local function unmute(id)
		pause(id, false)
		for sound, volume in pairs(sounds) do
			local owner = Hide.owner(sound)
			if not sound.Parent or not owner or owner.UserId == id then
				-- still hidden: hide puts this volume back when they are shown, not now
				if not (owner and Hide.isHidden(owner) and Hide.handOff(sound, "Volume", volume)) then
					pcall(function() sound.Volume = volume end)
				end
				sounds[sound] = nil
			end
		end
		for device, was in pairs(devices) do
			local ok, owner = pcall(function() return device.Parent.UserId end)
			if not ok or owner == id then
				pcall(function() device.Muted = was end)
				devices[device] = nil
			end
		end
	end
	Mute.set = function(id, name, on)
		muted[id] = on and name or nil
		if on then
			hookChat()
			if Players:GetPlayerByUserId(id) then pause(id, true) end
		else
			unmute(id)
			if not next(muted) then unhookChat() end
		end
		Hide.tags()
	end
	Mute.clear = function() -- unloading: everything back, nothing forgotten in your saved settings
		for id in pairs(muted) do unmute(id) end
		muted = {}
		unhookChat()
		Hide.tags()
	end
	track(Players.PlayerAdded:Connect(function(p)
		if muted[p.UserId] then pause(p.UserId, true) end
	end))
	-- 10 times a second, so new sounds and a voice that starts later are caught too, and the game can't turn them back up
	local muteWait = 0
	track(RunService.Stepped:Connect(timed("Perm mute", function(_, dt)
		if not next(muted) then return end
		muteWait = muteWait - (dt or 0)
		if muteWait > 0 then return end
		muteWait = 0.1 -- 10 times a second is plenty for sounds, and much lighter than every frame
		for _, p in ipairs(Players:GetPlayers()) do
			if muted[p.UserId] and p ~= player then
				for _, device in ipairs(p:GetChildren()) do
					if device.ClassName == "AudioDeviceInput" then
						pcall(function()
							if devices[device] == nil then devices[device] = device.Muted end
							if not device.Muted then device.Muted = true end
						end)
					end
				end
				if p.Character and not Hide.isHidden(p) then -- hidden people are already silent
					for _, o in ipairs(p.Character:GetDescendants()) do
						if o:IsA("Sound") then
							if sounds[o] == nil then sounds[o] = o.Volume end
							if o.Volume ~= 0 then o.Volume = 0 end
						end
					end
				end
			end
		end
	end)))
	-- Takes their lines out of the chat window and their bubbles, found by the message's id
	track(TextChatService.MessageReceived:Connect(function(message)
		local source = message.TextSource
		if not (source and muted[source.UserId]) then return end
		local id = message.MessageId
		task.spawn(function()
			for _ = 1, 10 do
				pcall(function()
					local chat = coreGui:FindFirstChild("ExperienceChat")
					if not chat or id == "" then return end
					for _, o in ipairs(chat:GetDescendants()) do
						if o.Name:find(id, 1, true) then
							if o:IsA("GuiObject") then o.Visible = false
							elseif o:IsA("LayerCollector") then o.Enabled = false end
						end
					end
				end)
				task.wait(0.1)
			end
		end)
	end))
	-- Both lists are saved with your settings
	local function pack(t)
		local list = {}
		for id, name in pairs(t) do table.insert(list, {id = id, name = name}) end
		table.sort(list, function(a, b) return a.id < b.id end)
		return list
	end
	options["Perm lists"] = {
		get = function()
			local h, m = pack(Hide.permList()), pack(muted)
			if #h == 0 and #m == 0 then return nil end
			return {hide = h, mute = m}
		end,
		set = function(v)
			v = type(v) == "table" and v or {}
			for id, name in pairs(Hide.permList()) do Hide.setPerm(id, name, false) end
			for id in pairs(muted) do Mute.set(id, nil, false) end
			for _, e in ipairs(type(v.hide) == "table" and v.hide or {}) do
				if type(e) == "table" and tonumber(e.id) then Hide.setPerm(tonumber(e.id), tostring(e.name or e.id), true) end
			end
			for _, e in ipairs(type(v.mute) == "table" and v.mute or {}) do
				if type(e) == "table" and tonumber(e.id) then Mute.set(tonumber(e.id), tostring(e.name or e.id), true) end
			end
		end,
	}
end)()

---------------- ESP ----------------
-- Everyone else, through walls: chams (color), outline, name and distance, health. Only you see it.
;(function()
	local look = {chams = true, outline = true, names = true, health = true, transparent = false, team = true}
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.ResetOnSpawn = "CommandBarESP", false
	placeGui(screen)
	gui.Destroying:Connect(function() screen:Destroy() end)
	local marks = {} -- [player] = what was made for them
	local RED, GREEN = Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 220, 90)
	local TEAM_BLUE = Color3.fromRGB(60, 140, 255)
	local function remove(p)
		local m = marks[p]
		if m then
			m.highlight:Destroy()
			m.tag:Destroy()
			marks[p] = nil
		end
	end
	local function build(p, character)
		remove(p)
		local m = {character = character}
		m.highlight = Instance.new("Highlight")
		m.highlight.Name, m.highlight.Adornee = p.Name, character
		m.highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		m.highlight.Parent = screen
		m.tag = Instance.new("BillboardGui")
		m.tag.Name, m.tag.AlwaysOnTop, m.tag.LightInfluence = p.Name, true, 0
		m.tag.Size, m.tag.StudsOffset = UDim2.fromOffset(220, 44), Vector3.new(0, 2.5, 0)
		m.tag.Parent = screen
		local function label(y, height, size)
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency, l.Size, l.Position = 1, UDim2.new(1, 0, 0, height), UDim2.fromOffset(0, y)
			l.Font, l.TextSize, l.TextColor3 = Enum.Font.GothamBold, size, WHITE
			l.TextStrokeTransparency, l.TextStrokeColor3 = 0, BLACK
			l.Parent = m.tag
			return l
		end
		m.name, m.info = label(0, 16, 14), label(16, 14, 12)
		m.bar = Instance.new("Frame")
		m.bar.AnchorPoint, m.bar.Position, m.bar.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 34), UDim2.fromOffset(80, 5)
		m.bar.BackgroundColor3, m.bar.BorderSizePixel = BLACK, 0
		m.bar.Parent = m.tag
		m.fill = Instance.new("Frame")
		m.fill.BorderSizePixel = 0
		m.fill.Parent = m.bar
		marks[p] = m
		return m
	end
	local function update()
		for p in pairs(marks) do
			if p.Parent ~= Players or not Esp.on or Hide.isHidden(p) or (Esp.isLocated and Esp.isLocated(p)) or Esp.mm2 then remove(p) end
		end
		if not Esp.on then return end
		local me = root()
		for _, p in ipairs(Players:GetPlayers()) do
			local character = p.Character
			local h = character and character:FindFirstChildOfClass("Humanoid")
			local part = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
			if p == player or not (h and part) or Hide.isHidden(p) or (Esp.isLocated and Esp.isLocated(p)) or Esp.mm2 then
				remove(p) -- a located player gets ;locate's yellow highlight instead (two on one character hide each other)
			else
				local m = marks[p]
				if not m or m.character ~= character then m = build(p, character) end
				local color = look.team and p.Team and p.TeamColor.Color or RED
				if Esp.teamBlue then color = (p.Team ~= nil and p.Team == player.Team) and TEAM_BLUE or RED end -- ;espteam: teammates blue, everyone else red
				local hl = m.highlight
				hl.FillColor, hl.OutlineColor = color, WHITE
				hl.FillTransparency = look.chams and (look.transparent and 0.8 or 0.35) or 1
				hl.OutlineTransparency = look.outline and 0 or 1
				hl.Enabled = look.chams or look.outline
				m.tag.Adornee, m.tag.Enabled = part, look.names or look.health
				m.name.Visible, m.name.TextColor3 = look.names, color
				m.name.Text = p.DisplayName.." (@"..p.Name..")"
				local hp, max = math.max(h.Health, 0), math.max(h.MaxHealth, 1)
				local text = {}
				if look.names and me then table.insert(text, math.floor((part.Position - me.Position).Magnitude + 0.5).." studs") end
				if look.health then table.insert(text, math.floor(hp + 0.5).." HP") end
				m.info.Text = table.concat(text, "  |  ")
				m.bar.Visible = look.health
				m.fill.Size = UDim2.fromScale(math.clamp(hp / max, 0, 1), 1)
				m.fill.BackgroundColor3 = RED:Lerp(GREEN, math.clamp(hp / max, 0, 1))
			end
		end
	end
	local elapsed = 0
	track(RunService.Heartbeat:Connect(timed("ESP", function(dt)
		elapsed = elapsed + dt
		if elapsed < 0.1 then return end
		elapsed = 0
		update()
	end)))
	Esp.set = function(on)
		Esp.on = on
		update()
	end
	-- What it shows, in Options (saved); the first choice is the default
	for i, o in ipairs({{"ESP chams","chams"}, {"ESP outline","outline"}, {"ESP names","names"}, {"ESP health","health"},
		{"ESP transparent","transparent",true}, {"ESP team colors","team"}}) do
		local key = o[2]
		option(optPage, 6 + i, o[1], o[3] and {"Off","On"} or {"On","Off"}, function(v)
			look[key] = v == "On"
			update()
		end)
	end
end)()

---------------- Low graphics ----------------
-- Plain materials, no shadows, textures or effects, for more FPS. Everything goes back with ;unlowgfx.
;(function()
	local saved = {} -- not a weak table, for the same reason as Hide's
	local function set(o, props)
		local old = saved[o] or {}
		for k, v in pairs(props) do
			pcall(function()
				if old[k] == nil then old[k] = o[k] end
				o[k] = v
			end)
		end
		saved[o] = old
	end
	local function lower(o)
		if o:IsA("Terrain") or Hide.owner(o) then return end -- characters keep their look
		if o:IsA("BasePart") then
			if o.Name == "CommandBarFloor" or o:FindFirstAncestor("TerrainGrassBlades") then return end
			set(o, {Material = Enum.Material.SmoothPlastic, Reflectance = 0, CastShadow = false})
		elseif o:IsA("Decal") then -- includes textures
			set(o, {Transparency = 1})
		elseif o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam") or o:IsA("Fire") or o:IsA("Smoke")
			or o:IsA("Sparkles") or o:IsA("PostEffect") or o:IsA("Clouds") then
			set(o, {Enabled = false})
		elseif o:IsA("Atmosphere") then
			set(o, {Density = 0, Haze = 0, Glare = 0})
		end
	end
	local conns = {}
	LowGfx.set = function(on)
		if on == LowGfx.on then return end
		LowGfx.on = on
		for _, c in ipairs(conns) do c:Disconnect() end
		conns = {}
		if not on then
			for o, old in pairs(saved) do
				for k, v in pairs(old) do pcall(function() o[k] = v end) end
			end
			saved = {}
			return
		end
		set(Lighting, {GlobalShadows = false})
		set(workspace.Terrain, {Decoration = false, WaterWaveSize = 0, WaterWaveSpeed = 0, WaterReflectance = 0})
			local lowAdds = 0 -- counts new parts while on, for the cleanup below
		for _, place in ipairs({workspace, Lighting}) do
			table.insert(conns, place.DescendantAdded:Connect(timed("Low graphics", function(o)
					if not LowGfx.on then return end
					lower(o)
					lowAdds = lowAdds + 1
					if lowAdds % 500 == 0 then -- forget parts that were destroyed, so a long session doesn't keep every one of them
						for part in pairs(saved) do
							if not part.Parent then saved[part] = nil end
						end
					end
				end)))
		end
		task.spawn(function() -- a little at a time, so big maps don't freeze
			for _, place in ipairs({workspace, Lighting}) do
				for i, o in ipairs(place:GetDescendants()) do
					if not LowGfx.on then return end
					lower(o)
					if i % 2000 == 0 then task.wait() end
				end
			end
		end)
	end
end)()

local lock = (function()
---------------- Ctrl lock and shift lock (Infinite Yield's way) ----------------
-- Roblox has its own shift lock: the mouse stays in the middle and you turn with the camera. The key that switches it
-- is kept in the mouse lock controller. ;ctrllock moves that key to Left Control, ;unctrllock moves it back to Shift,
-- and ;enableshiftlock (also ;enablesl) turns Roblox's shift lock on and keeps it on.
local boundKeys = nil -- the BoundKeys value we changed, so reset can put back what was there
local function mouseLockController()
	local scripts = player:WaitForChild("PlayerScripts", 5)
	local playerModule = scripts and scripts:WaitForChild("PlayerModule", 5)
	local cameraModule = playerModule and playerModule:WaitForChild("CameraModule", 5)
	return cameraModule and cameraModule:WaitForChild("MouseLockController", 5)
end
local function setBoundKey(key)
	local controller = mouseLockController()
	if not controller then notify("This game has no shift lock to switch"); return false end
	boundKeys = controller:FindFirstChild("BoundKeys")
	if not boundKeys then boundKeys = make("StringValue", {Name = "BoundKeys", Value = "LeftShift"}, controller) end -- Roblox's default key
	pcall(change, boundKeys, "Value", key)
	return true
end
local function resetBoundKey()
	if boundKeys then undo(boundKeys, "Value"); boundKeys = nil end
end
local shiftLockWatch = nil -- keeps Roblox's shift lock on, even when the game turns it off
local function setShiftLock(on)
	if shiftLockWatch then shiftLockWatch:Disconnect(); shiftLockWatch = nil end
	if not on then pcall(undo, player, "DevEnableMouseLock"); return true end
	local ok, err = pcall(change, player, "DevEnableMouseLock", true)
	if not ok or player.DevEnableMouseLock ~= true then -- Roblox can refuse this from the client, so say so instead of failing silently
		notify("Roblox didn't allow the shift lock to change" .. (ok and "" or ": " .. tostring(err)))
		return false
	end
	shiftLockWatch = player:GetPropertyChangedSignal("DevEnableMouseLock"):Connect(function()
		if not player.DevEnableMouseLock then pcall(function() player.DevEnableMouseLock = true end) end
	end)
	return true
end

---------------- Centre lock (;shiftlock) ----------------
-- ;shiftlock: the mouse stays in the middle, you face where the camera looks,
-- and the camera sits over your right shoulder
local CTRL_OFFSET, CTRL_ICON = Vector3.new(1.75, 0, 0), "rbxasset://textures/MouseLockedCursor.png"
local ctrlLock, ctrlSaved = false, nil -- ctrlSaved: what was there before, to put back
local lockKey = nil -- "ShiftLock" once ;shiftlock is on; none until then
local function useLockKey(which)
	lockKey = which
	-- Roblox's own shift lock also uses Shift, so it waits while this one is on
	if which == "ShiftLock" then
		pcall(change, player, "DevEnableMouseLock", false)
	else
		pcall(undo, player, "DevEnableMouseLock")
	end
end
local function lockPressed(key)
	local k = lockKey and keys[lockKey]
	if not k or k == NONE then return false end
	return key == k or (k == K.LeftShift and key == K.RightShift) -- either Shift, like Roblox's
end
local function ctrlStep()
	-- the mouse is free while you use the command bar or settings
	local free = settings.Visible or bar.Visible or isTyping()
	UIS.MouseBehavior = free and Enum.MouseBehavior.Default or Enum.MouseBehavior.LockCenter
	UIS.MouseIcon = free and ctrlSaved.icon or CTRL_ICON
	local h, r = hum(), root()
	if not (h and r) then return end
	if ctrlSaved.hum ~= h then ctrlSaved.hum, ctrlSaved.offset = h, h.CameraOffset end -- new character
	h.CameraOffset = CTRL_OFFSET
	-- flying and head sit already turn you; seats and freeze hold you
	if flying or sitState.active or h.SeatPart or r.Anchored or h.Health <= 0 then return end
	h.AutoRotate = false
	local look, pos = camera.CFrame.LookVector, r.CFrame.Position
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude > 0.01 then r.CFrame = CFrame.lookAt(pos, pos + flat) end
end
local function setCtrlLock(on)
	if on == ctrlLock then return end
	ctrlLock = on
	if on then
		ctrlSaved = {icon = UIS.MouseIcon}
		RunService:BindToRenderStep("CommandBarCtrlLock", Enum.RenderPriority.Camera.Value + 1, timed("Ctrl / shift lock", ctrlStep)) -- right after the camera moves
		return
	end
	pcall(function() RunService:UnbindFromRenderStep("CommandBarCtrlLock") end)
	UIS.MouseBehavior, UIS.MouseIcon = Enum.MouseBehavior.Default, ctrlSaved.icon
	local h = ctrlSaved.hum
	if h and h.Parent then
		h.CameraOffset = ctrlSaved.offset
		if not flying and not sitState.active then h.AutoRotate = true end
	end
	ctrlSaved = nil
end

local function lockOn(which, label)
	useLockKey(which)
	setCtrlLock(true)
	notify(label.." on - press "..(keys[which] == NONE and "(no key set)" or keys[which].Name).." to switch")
end
local function lockOff(label)
	useLockKey(nil) -- the key does nothing until you turn it on again
	setCtrlLock(false)
	notify(label.." off")
end
	return {setCtrlLock = setCtrlLock, useLockKey = useLockKey, lockPressed = lockPressed, lockOn = lockOn, lockOff = lockOff,
		setShiftLock = setShiftLock, resetBoundKey = resetBoundKey, setBoundKey = setBoundKey,
		toggleCtrlLock = function() setCtrlLock(not ctrlLock) end}
end)()

---------------- Commands ----------------
local commands, labels, group = {}, {}, nil
local function add(name, usage, fn)
	commands[name] = fn
	labels[name] = {group = group, usage = usage, label = make("TextLabel", {Size=UDim2.new(1,-8,0,22), BorderSizePixel=0, TextSize=14,
		TextXAlignment=Enum.TextXAlignment.Left, Text="  ;"..usage}, cmdPage)}
end
local function num(a, default) return tonumber(a) or default end

add("help", "help - open command list", function() showTab("cmds") end)
add("settings", "settings - open keybinds", function() showTab("keys") end)
add("customize", "customize - style the command bar", function() showTab("custom") end)
add("theme", "theme <name> - command bar theme", function(a)
	if not setTheme(a) then notify("Unknown theme - see ;customize") end
end)
add("tp", "tp <player> - teleport to player", function(a)
	local p = find(a)
	notify(tpTo(p) and "Teleported to "..p.Name or "Player not found")
end)
add("speed", "speed <n> - walk speed", function(a) change(hum(), "WalkSpeed", num(a,16)) end)
-- Only on once you type it (re-running the script starts with it off), then it stays on when you die until ;uncfspeed
add("cfspeed", "cfspeed <n> - CFrame speed", function(a)
	cfSpeed = math.max(num(a,5), 0)
	notify(cfSpeed > 0 and "CFrame speed: "..cfSpeed or "CFrame speed off")
end)
add("uncfspeed", "uncfspeed - stop CFrame speed", function()
	cfSpeed = 0
	notify("CFrame speed off")
end)
local function setJump(v) change(hum(), "UseJumpPower", true); change(hum(), "JumpPower", v) end
add("jump", "jump <n> - jump power", function(a) setJump(num(a,50)) end)
add("hipheight", "hipheight <n> - float height", function(a) change(hum(), "HipHeight", num(a,2)) end)
add("gravity", "gravity <n> - default 196.2", function(a) change(workspace, "Gravity", num(a,196.2)) end)
local function startFly(style, label, speed)
	flySpeed = math.max(num(speed, flySpeed), 0)
	setFly(true, style)
	notify(label.." on - speed "..flySpeed)
end
add("fly", "fly <speed> - start flying", function(a) startFly("normal", "Fly", a) end)
add("sfly", "sfly <speed> - superman fly", function(a) startFly("superman", "Superman fly", a) end)
add("unfly", "unfly - stop flying", function() setFly(false) end)
add("unsfly", "unsfly - stop flying", function() setFly(false) end)
add("noclip", "noclip - walk through walls", function() setNoclip(true) end)
add("clip", "clip - collide again", function() setNoclip(false) end)
add("antifling", "antifling - can't be flung", function()
	options["Anti-fling"].set("On")
	notify("Anti-fling on")
end)
add("unantifling", "unantifling - turn it off", function()
	options["Anti-fling"].set("Off")
	notify("Anti-fling off")
end)
add("sit", "sit - sit down", function() hum().Sit = true end)
add("leap", "leap - jump once", function() hum():ChangeState(Enum.HumanoidStateType.Jumping) end)
add("freeze", "freeze - lock in place", function() root().Anchored = true end)
add("unfreeze", "unfreeze - unlock", function() root().Anchored = false end)
add("spin", "spin <n> - spin around", function(a)
	unspin()
	spinner = make("BodyAngularVelocity", {MaxTorque=Vector3.new(0,1e9,0), AngularVelocity=Vector3.new(0,num(a,10),0)}, root())
end)
add("unspin", "unspin - stop spinning", unspin)
add("reset", "reset - respawn", function() hum().Health = 0 end)
add("view", "view <player> - spectate", function(a)
	local p = find(a)
	if p then HeadSit.watch(p) else notify("Player not found") end
end)
add("unview", "unview - camera back to you", function() HeadSit.unwatch(); camera.CameraSubject = hum() end)
add("follow", "follow <player> - walk after them", function(a)
	following = find(a)
	if not following then notify("Player not found") end
end)
add("unfollow", "unfollow - stop following", function() following = nil end)
add("clicktp", "clicktp - click to teleport", function() clickTp = true end)
add("unclicktp", "unclicktp - disable click tp", function() clickTp = false end)
add("savepos", "savepos - save position", function() savedPos = root().CFrame; notify("Saved") end)
add("loadpos", "loadpos - return to saved", function()
	if savedPos then char():PivotTo(savedPos) else notify("Nothing saved") end
end)
add("ftp", "ftp - press F to teleport to your mouse", function()
	ftp = true
	notify("FTP on - press "..(keys.FTP == NONE and "(no key set)" or keys.FTP.Name))
end)
add("unftp", "unftp - turn FTP off", function() ftp = false; notify("FTP off") end)
for _, name in ipairs({"headsit","hs"}) do
	add(name, name.." <player/nearest/random> - sit on head", sitOn)
end
for _, name in ipairs({"unheadsit","uhs"}) do
	add(name, name.." - get off", function() unsit("Stopped sitting") end)
end
add("rehs", "rehs - put you back on their head", HeadSit.reapply)
local function sitCycle(step)
	if flying then setFly(false) end
	following = nil
	HeadSit.cycle(step)
end
add("hsnext", "hsnext - sit on the next player", function() sitCycle(1) end)
add("hsprev", "hsprev - sit on the previous player", function() sitCycle(-1) end)
add("hsview", "hsview - watch who you sit on (again = off)", function()
	if not (sitState.active or sitState.spectating) then return notify("Not sitting on anyone") end
	HeadSit.spectate(not sitState.spectating)
	return nil
end)
add("hsauto", "hsauto - stop on jump/move (on/off)", function()
	local on = not sitState.autoStop.move
	sitState.autoStop.move, sitState.autoStop.jump = on, on
	notify(on and "Jumping or moving stops sitting" or "Only ;uhs or the Unsit key stops sitting")
end)
add("hslead", "hslead <+/-/ms/auto/off/sync> - behind on their screen: +   in front: -", function(a)
	local n = tonumber(a)
	if a == "+" or a == "-" then HeadSit.lead = math.clamp(HeadSit.leadTime() + (a == "+" and 0.05 or -0.05), 0, 1)
	elseif n then HeadSit.lead = math.clamp(n, 0, 1000) / 1000
	elseif a == "off" then HeadSit.lead = 0
	elseif a == "sync" then
		HeadSit.lead = "sync"
		return notify("Head sit: sync - if you're still behind, type ;hslead auto")
	elseif a == "auto" then HeadSit.lead = nil
	elseif a then return notify("Use +, -, a number like 300, auto, off or sync") end
	if HeadSit.lead == "sync" then return notify("Head sit: sync") end
	notify("Head sit lead: "..math.floor(HeadSit.leadTime() * 1000 + 0.5).." ms"..(HeadSit.lead and "" or " (auto)"))
	return nil
end)
options["Head sit lead ms"] = { -- saved unless it is automatic (a new name, so numbers tuned for the old, stronger lead are forgotten)
	get = function() return HeadSit.lead end,
	set = function(v) HeadSit.lead = v == "sync" and v or type(v) == "number" and math.clamp(v, 0, 1) or nil end,
}
add("hsoffset", "hsoffset <x> <y> <z> - adjust the spot", function(x, y, z)
	if not x then setSitOffset(); return notify("Offset reset") end
	setSitOffset({num(x,0), num(y,0), num(z,0)})
	notify("Offset: "..table.concat(sitXYZ, ", "))
	return nil
end)
add("coords", "coords - show position", function() notify(tostring(root().Position)) end)
add("ctrllock", "ctrllock - Ctrl switches Roblox's shift lock", function()
	if lock.setBoundKey("LeftControl") then notify("Ctrl switches the shift lock now") end
end)
add("unctrllock", "unctrllock - the shift lock goes back to Shift", function()
	if lock.setBoundKey("LeftShift") then notify("Shift switches the shift lock now") end
end)
local function enableShiftLock()
	lock.useLockKey(nil)
	lock.setCtrlLock(false) -- the centre lock goes off, so the two don't fight
	if lock.setShiftLock(true) then notify("Shift lock is available now - press Shift to turn it on, or switch it on in settings") end
end
add("enableshiftlock", "enableshiftlock - Roblox's shift lock on, for good (also ;enablesl)", enableShiftLock)
commands.enablesl = enableShiftLock
add("shiftlock", "shiftlock - turn on, then Shift switches it", function()
	lock.setShiftLock(false)
	lock.lockOn("ShiftLock", "Shift lock")
end)
add("unshiftlock", "unshiftlock - off, Shift does nothing", function() lock.lockOff("Shift lock") end)
add("esp", "esp - see everyone through walls", function() Esp.set(true); notify("ESP on") end)
add("unesp", "unesp - turn ESP off", function() Esp.set(false); notify("ESP off") end)
add("espteam", "espteam - teammates show blue, everyone else red", function() Esp.teamBlue = true; Esp.set(true); notify("ESP team: teammates blue") end)
add("unespteam", "unespteam - back to the normal ESP colors", function() Esp.teamBlue = false; notify("ESP team off") end)
for _, o in ipairs({{"chams","ESP chams","colored bodies"}, {"espnames","ESP names","name and distance"},
	{"esphealth","ESP health","health bar"}, {"esptransparent","ESP transparent","see-through chams"},
	{"espoutline","ESP outline","outline"}}) do
	local name, label, what = o[1], o[2], o[3]
	add(name, name.." - ESP "..what, function()
		options[label].set("On")
		Esp.set(true)
		notify(label.." on")
	end)
	add("un"..name, "un"..name.." - no "..what, function()
		options[label].set("Off")
		notify(label.." off")
	end)
end
local function hideCommand(on)
	return function(...)
		local name = table.concat({...}, " ")
		if name:lower() == "all" then
			if on then
				for _, p in ipairs(Players:GetPlayers()) do if p ~= player then Hide.set(p, true) end end
			else
				Hide.clear()
			end
			return notify(on and "Everyone hidden" or "Everyone shown")
		end
		local p = find(name)
		if not p then return notify("Player not found") end
		Hide.set(p, on)
		if not on and Hide.isPerm(p.UserId) then return notify(p.Name.." is perm hidden - use ;unpermhide") end
		notify((on and "Hidden: " or "Shown: ")..p.Name)
		return nil
	end
end
add("hide", "hide <player/all> - make them vanish (you only)", hideCommand(true))
add("unhide", "unhide <player/all> - show them again", hideCommand(false))
-- Permanent versions: saved, so they apply to that person in every server until you undo them
local function permTargets(name, list) -- people in this server, or anyone already on the list (they may have left)
	if name:lower() == "all" then
		local found = {}
		if list then
			for id, n in pairs(list) do table.insert(found, {id, n}) end
		else
			for _, p in ipairs(Players:GetPlayers()) do if p ~= player then table.insert(found, {p.UserId, p.Name}) end end
		end
		return found, "everyone"
	end
	local p = find(name)
	if p then return {{p.UserId, p.Name}}, p.Name end
	if list and name ~= "" then
		local lower = name:lower()
		for id, n in pairs(list) do
			if n:lower():sub(1, #lower) == lower or tostring(id) == name then return {{id, n}}, n end
		end
	end
	return nil
end
local function permCommand(setter, list, on, done, already)
	return function(...)
		local name = table.concat({...}, " ")
		local targets, who = permTargets(name, not on and list() or nil)
		if not targets then return notify("Player not found") end
		if #targets == 0 then return notify(on and "Nobody else here" or "Nobody on that list") end
		for _, t in ipairs(targets) do
			if t[1] ~= player.UserId then setter(t[1], t[2], on) end
		end
		notify(done..who)
		return nil
	end
end
add("permhide", "permhide <player/all> - hide them in every server (saved)", permCommand(Hide.setPerm, Hide.permList, true, "Perm hidden: "))
add("unpermhide", "unpermhide <player/all> - take them off the perm hide list", permCommand(Hide.setPerm, Hide.permList, false, "Not perm hidden: "))
add("permmute", "permmute <player/all> - mute their voice, sounds and chat in every server (saved)", permCommand(Mute.set, Mute.list, true, "Perm muted: "))
add("unpermmute", "unpermmute <player/all> - take them off the perm mute list", permCommand(Mute.set, Mute.list, false, "Not perm muted: "))
add("permlist", "permlist - who is perm hidden or muted (full list in F9)", function()
	local function names(t)
		local list = {}
		for id, n in pairs(t) do table.insert(list, n) end
		table.sort(list)
		return #list > 0 and table.concat(list, ", ") or "nobody"
	end
	local text = "Perm hidden: "..names(Hide.permList()).." | Perm muted: "..names(Mute.list())
	print("[CommandBar] "..text)
	notify(text)
end)
add("lowgfx", "lowgfx - low graphics, more FPS", function() LowGfx.set(true); notify("Low graphics on") end)
add("unlowgfx", "unlowgfx - normal graphics", function() LowGfx.set(false); notify("Low graphics off") end)
add("autoexec", "autoexec - open the Auto exec tab", function() showTab("auto") end)
add("fov", "fov <n> - field of view", function(a) change(camera, "FieldOfView", math.clamp(num(a,70),1,120)) end)
add("zoom", "zoom <n> - max camera zoom", function(a) change(player, "CameraMaxZoomDistance", num(a,128)) end)
add("time", "time <0-24> - set time (you only)", function(a) change(Lighting, "ClockTime", num(a,14)) end)
add("day", "day - daytime", function() change(Lighting, "ClockTime", 14) end)
add("night", "night - nighttime", function() change(Lighting, "ClockTime", 0) end)
add("bright", "bright - brighter lighting", function() change(Lighting, "Brightness", 3); change(Lighting, "GlobalShadows", false) end)
add("players", "players - list players", function()
	local t = {}
	for _, p in ipairs(Players:GetPlayers()) do table.insert(t, p.Name) end
	notify(table.concat(t, ", "))
end)
add("rejoin", "rejoin - rejoin the game", function() TeleportService:Teleport(game.PlaceId, player) end)
local function serverHop() -- another public server with room, or any server if the list can't be read
	local function get(url)
		local ok, body = pcall(function() return game:HttpGet(url) end)
		if ok and type(body) == "string" then return body end
		local send = exec.request or exec.http_request or (exec.syn and exec.syn.request) -- whichever your executor has
		if send then
			ok, body = pcall(function() return send({Url = url, Method = "GET"}).Body end)
			if ok and type(body) == "string" then return body end
		end
		return nil
	end
	local servers, cursor = {}, nil
	for _ = 1, 3 do
		local body = get("https://games.roblox.com/v1/games/"..game.PlaceId.."/servers/Public?sortOrder=Desc&limit=100"
			..(cursor and "&cursor="..cursor or ""))
		local ok, data = pcall(function() return HttpService:JSONDecode(body) end)
		if not (ok and type(data) == "table" and type(data.data) == "table") then break end
		for _, server in ipairs(data.data) do
			local playing, max = tonumber(server.playing), tonumber(server.maxPlayers)
			if server.id ~= game.JobId and playing and max and playing < max then table.insert(servers, server.id) end
		end
		cursor = data.nextPageCursor
		if #servers > 0 or type(cursor) ~= "string" then break end
	end
	if #servers > 0 then
		notify("Server hopping... the bar closes on the new server, so put it in your executor's auto execute folder to get it back")
		TeleportService:TeleportToPlaceInstance(game.PlaceId, servers[math.random(#servers)], player)
	else
		notify("Couldn't get the server list - joining any server")
		TeleportService:Teleport(game.PlaceId, player)
	end
end
add("serverhop", "serverhop - join a different server", serverHop)
add("hop", "hop - same as serverhop", serverHop)

-- More commands
local StarterGui = game:GetService("StarterGui")
add("sprint", "sprint - speed 32", function() change(hum(), "WalkSpeed", 32) end)
add("walk", "walk - speed 16", function() change(hum(), "WalkSpeed", 16) end)
add("moon", "moon - low gravity", function() change(workspace, "Gravity", 30) end)
add("normal", "normal - reset movement and camera", function()
	change(hum(), "WalkSpeed", 16); setJump(50)
	change(workspace, "Gravity", 196.2); change(camera, "FieldOfView", 70)
	HeadSit.unwatch()
	camera.CameraSubject = hum()
	following = nil -- cfspeed stays on: only ;uncfspeed or a reset button turns it off
	unsit()
	setFly(false); setNoclip(false); unspin()
end)
add("stun", "stun - ragdoll-like stun", function() hum().PlatformStand = true end)
add("unstun", "unstun - stand again", function() hum().PlatformStand = false end)

local effects = {} -- {tab, object}
local function addFx(tab, class, props) table.insert(effects, {tab, make(class, props, root())}) end
local function clearFx(tab) -- no tab: all of them
	for i = #effects, 1, -1 do
		if not tab or effects[i][1] == tab then effects[i][2]:Destroy(); table.remove(effects, i) end
	end
end
local function effect(name)
	add(name:lower(), name:lower().." - "..name.." effect", function()
		addFx("Effects", name, {})
	end)
end
effect("Fire"); effect("Smoke"); effect("Sparkles"); effect("PointLight")
add("unfx", "unfx - remove effects", function() clearFx() end)

local function visibility(value)
	for _, part in ipairs(char():GetDescendants()) do
		if part:IsA("BasePart") then part.LocalTransparencyModifier = value end
	end
end
add("ghost", "ghost - see-through (you only)", function() visibility(0.7) end)
add("unghost", "unghost - solid again", function() visibility(0) end)

add("fog", "fog <distance> - add fog", function(a) change(Lighting, "FogEnd", num(a,200)) end)
add("nofog", "nofog - clear fog", function() change(Lighting, "FogEnd", 100000) end)
-- One ground at a time: these and the Baseplate tab's ON/OFF always agree
local function infBaseplate()
	if terrainTool then
		clearFloor()
		terrainTool.grassOn() -- lays the floor too
	else
		grassFloor()
	end
	notify("Infinite baseplate on")
end
local function groundOff()
	local on = floorControl.isOn()
	clearFloor()
	if terrainTool and terrainTool.off() then on = true end
	notify(on and "Baseplate off" or "Baseplate is not on")
end
add("infbaseplate", "infbaseplate - endless grass baseplate", infBaseplate)
add("simplegrass", "simplegrass - same as infbaseplate", infBaseplate)
add("baseplate", "baseplate - open the Baseplate tab", function() showTab("terrain") end)
for _, name in ipairs({"uninfbaseplate","unsimplegrass","unbaseplate"}) do
	add(name, name.." - original ground back", groundOff)
end
add("dark", "dark - dim lighting", function() change(Lighting, "Brightness", 0) end)
add("firstperson", "firstperson - lock first person", function() change(player, "CameraMode", Enum.CameraMode.LockFirstPerson) end)
add("thirdperson", "thirdperson - normal camera", function() change(player, "CameraMode", Enum.CameraMode.Classic) end)
for _, name in ipairs({"fixcam","restorecam"}) do
	add(name, name.." - camera stuck or weird? puts it back on you, back to normal", function()
		if freecam.on then freecam.set(false, true) end
		sitState.spectating = false
		HeadSit.unwatch() -- ;spectate and ;view
		lock.setCtrlLock(false) -- the centre lock moves the camera to the side
		undo(camera, "FieldOfView")
		undo(player, "CameraMaxZoomDistance", "CameraMode") -- what the game had
		local cam, h = workspace.CurrentCamera, hum()
		cam.CameraType = Enum.CameraType.Custom -- a cutscene or menu can leave it frozen
		cam.CameraSubject = h
		if cam.FieldOfView < 50 or cam.FieldOfView > 100 then cam.FieldOfView = 70 end
		h.CameraOffset = Vector3.zero
		UIS.MouseBehavior, UIS.MouseIconEnabled = Enum.MouseBehavior.Default, true
		notify("Camera fixed")
	end)
end
local uiHidden = false
add("hideui", "hideui - hide Roblox UI", function() uiHidden = true; StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false) end)
add("showui", "showui - show Roblox UI", function() uiHidden = false; StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true) end)

local function playerInfo(name, usage, get)
	add(name, usage, function(a)
		local p = find(a)
		notify(p and get(p) or "Player not found")
	end)
end
playerInfo("age", "age <player> - account age", function(p) return p.Name..": "..p.AccountAge.." days" end)
playerInfo("id", "id <player> - user id", function(p) return p.Name..": "..p.UserId end)
playerInfo("dist", "dist <player> - distance away", function(p)
	local t = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return t and math.floor((t.Position - root().Position).Magnitude).." studs"
end)
add("ping", "ping - your ping", function() notify(math.floor(player:GetNetworkPing()*1000).." ms") end)
add("count", "count - players in server", function() notify(#Players:GetPlayers().." players") end)

-- Bulk commands
local function style(prop, value)
	for _, part in ipairs(char():GetDescendants()) do
		if part:IsA("BasePart") and part ~= root() then
			change(part, prop, value)
		end
	end
end
local function unstyle(...)
	for _, part in ipairs(char() and char():GetDescendants() or {}) do undo(part, ...) end
end
add("restore", "restore - original colors/materials", function() unstyle("Color", "Material") end)

group = "Colors"
local colors = {
	red={255,0,0}, orange={255,140,0}, yellow={255,230,0}, lime={120,255,0},
	green={0,150,60}, cyan={0,255,255}, blue={0,90,255}, navy={20,30,100},
	purple={140,0,220}, magenta={255,0,255}, pink={255,130,190}, brown={120,75,40},
	gold={212,175,55}, black={0,0,0}, white={255,255,255}, gray={128,128,128},
}
for name, rgb in pairs(colors) do
	local c = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	add(name, name.." - paint yourself", function() style("Color", c) end)
	add("amb"..name, "amb"..name.." - world tint", function() change(Lighting, "Ambient", c); change(Lighting, "OutdoorAmbient", c) end)
	add("glow"..name, "glow"..name.." - colored light", function()
		addFx("Colors", "PointLight", {Color=c, Range=20, Brightness=2})
	end)
	add("spark"..name, "spark"..name.." - colored sparkles", function()
		addFx("Colors", "Sparkles", {SparkleColor=c})
	end)
end

group = "Materials"
for _, m in ipairs({"Neon","Glass","Ice","Wood","Metal","Foil","Grass","Sand","Brick","Marble",
	"Granite","Slate","Concrete","ForceField","Fabric","Cobblestone","Pebble","Plastic","SmoothPlastic","DiamondPlate"}) do
	add(m:lower(), m:lower().." - "..m.." body", function() style("Material", Enum.Material[m]) end)
end

group = "Quick values"
local function quick(list, label, apply)
	for name, value in pairs(list) do
		add(name, name.." - "..label.." "..value, function() apply(value) end)
	end
end
quick({crawl=4, slow=8, fast=50, turbo=100, flash=200}, "speed", function(v) change(hum(), "WalkSpeed", v) end)
quick({nojump=0, bigjump=100, superjump=200}, "jump", setJump)
quick({zerog=5, mars=75, heavy=400}, "gravity", function(v) change(workspace, "Gravity", v) end)
quick({dawn=6, morning=9, noon=12, sunset=17.8, evening=19, midnight=0}, "time", function(v) change(Lighting, "ClockTime", v) end)
quick({telescope=10, narrow=40, wide=100, quake=120}, "fov", function(v) change(camera, "FieldOfView", v) end)

group = "Emotes"
for _, e in ipairs({"wave","point","dance","dance2","dance3","laugh","cheer"}) do
	add(e, e.." - emote (R15)", function()
		local ok, played = pcall(function() return hum():PlayEmoteAsync(e) end)
		if not (ok and played) then notify("Emote needs an R15 avatar") end
	end)
end

---------------- Resets ----------------
-- One per tab on the left. Each puts back what that tab's commands can change.
local function cameraBack()
	sitState.spectating = false
	HeadSit.unwatch()
	if hum() then camera.CameraSubject = hum() end
end
local tabResets = {
	["Menus and players"] = function()
		if following and hum() and root() then hum():MoveTo(root().Position) end
		following = nil
		cameraBack()
	end,
	["Movement"] = function()
		cfSpeed, flySpeed = 0, options["Fly speed"].get()
		setFly(false); setNoclip(false); unspin()
		undo(workspace, "Gravity")
		undo(hum(), "WalkSpeed", "JumpPower", "UseJumpPower", "HipHeight")
		if root() then root().Anchored = false end
		if hum() and not sitState.active then hum().Sit = false end
	end,
	["Teleport"] = function() clickTp, ftp, savedPos = false, false, nil end,
	["Head sit"] = function() 
		unsit()
		sitState.autoStop.move, sitState.autoStop.jump = true, true
		setSitOffset()
		HeadSit.lead = nil
	end,
	["Camera and screen"] = function()
		lock.setShiftLock(false)
		lock.resetBoundKey()
		lock.useLockKey(nil)
		lock.setCtrlLock(false)
		undo(camera, "FieldOfView")
		undo(player, "CameraMaxZoomDistance", "CameraMode")
		cameraBack()
		if uiHidden then commands.showui() end
	end,
	["ESP"] = function() Esp.set(false); Hide.clear() end,
	["World"] = function() clearFloor(); LowGfx.set(false); if terrainTool then terrainTool.off() end; undo(Lighting, "ClockTime", "Brightness", "GlobalShadows", "FogEnd") end,
	["Effects"] = function()
		clearFx("Effects")
		if char() then visibility(0) end
	end,
	["Colors"] = function()
		clearFx("Colors")
		unstyle("Color")
		undo(Lighting, "Ambient", "OutdoorAmbient")
	end,
	["Materials"] = function() unstyle("Material") end,
	["Quick values"] = function()
		undo(hum(), "WalkSpeed", "JumpPower", "UseJumpPower")
		undo(workspace, "Gravity"); undo(Lighting, "ClockTime"); undo(camera, "FieldOfView")
	end,
}
local function resetAll()
	for _, reset in pairs(tabResets) do reset() end
	notify("Everything reset")
end
---------------- AntiVCB ----------------
-- Your antivcb script, kept exactly as you gave it. It is obfuscated, so the bar can only start it, not change or stop it.
do
	local ANTIVCB_SOURCE = [====[
-- This file was protected using Luraph Obfuscator v14.9 [https://lura.ph/]

return({z=string.sub,AY=function(V,V,M,Y)(Y)[0Xb]=V[0B110__111]();M=(0B111110);return M;end,Jx=function(V,M,Y,n)(M[0X1d])[0X19]=V.u.lshift;M[0X1D][0X1B]=V.u.bnot;if not n[10469]then Y=(-0x71f_fFfB4+(V.wx((n[31797]<n[0X7fe3]and n[0x53c2]or n[16414])+n[0X146c]<n[6583]and n[9929]or n[10765],(n[9996]))));n[10469]=(Y);else Y=V:hx(Y,n);end;return Y;end,Y=bit32.band,RY=function(V,M,Y,n)local t,o=5;while true do if t==0X20 then break;else if t~=0B101 then else t=0X20;if not(n<=23)then local t=(0b1__1010);while true do M,o,t=V:OY(Y,n,M,t);if o~=0X3094 then else break;end;end;else M=V:DY(Y,M);end;continue;end;end;end;return M;end,Nx=function(V,M,Y,n)local t,o=M[0X2f]()~=0;if M[0x1b_]==M[0X39]then else M[0X26]=(t);for R=0B1,n do local d,G,g;G,g,d=V:QY(d,g,G);repeat if not(g>0X1_8)then if g~=0X18 then if not(t)then(M[0B0101000])[R]=d;else(M[0b10100__0])[R]={d,(M[4](d))};end;break;else g=(0x17);end;else if g~=93 then G=M[0b101111]();g=(0X5D);else g=0X1_8;if not(G<=0B100__01010)then n,d=V:Bx(G,M,n,d);else for R=0X0026,219,0X52 do o,d=V:XY(R,d,G,M);if o==0X6f9a then continue;else if o==0Xe_167 then break;end;end;end;end;continue;end;end;until false;end;end;local R=(M[0X37]()-0xB2B1);local d=M[0B1__11__](R);(M)[0B101101]=M[0B111](R*0X3);local G;Y=0X1D;while true do o,Y,G=V:Zx(Y,R,G,d,M,t);if o==0X00Bfe2 then continue;else if o==0X68cf then break;end;end;end;(M)[45]=V.F;(M)[0B1010]=V.F;return n,Y,G;end,wY=function(V,V,M,Y)(V)[M]=Y-Y%0B1;end,m=table.create,Nm=function(V,M,Y,n)if not(n>0X43)then M[0X30]=function()local t;for o=0x23,0X6A,6 do if o>0x23__ then M[0X22]=M[34]+0X02;return t;else t=M[0x10](M[44],M[0x22]);continue;end;end;end;if not Y[0x4408]then n=V:Wm(Y,n);V:Zm(Y,n);else n=(Y[0X4408]);end;return 17921,n;else if n==116 then n=V:Bm(n,Y,M);else(M)[49]=(function()local V=M[0XF](M[0x2c],M[34]);M[0X0022]=(M[0X2_2]+0B10_);return V;end);return 0X46Aa,n;end;end;return nil,n;end,PY=function(V,V,M,Y,n)(V)[n]=(M[0B0__0_1010][Y]);end,sm=function(V,M,Y,n)local t;Y=(116);repeat t,Y=V:Nm(n,M,Y);if t==0X46__01 then continue;else if t==18090 then break;end;end;until false;n[50]=function()local M,t,o,R=(0b1011);repeat t,R,M,o=V:am(M,R,n);if t==-0x2 then return o;end;until false;end;(n)[0B11__0011]=(setfenv);return Y;end,nx=function(V,M,Y,n,t)Y=(0x60);if t~=0B11110110 then n=M[0X35]();else local t=0X7e;while true do if t==0X7e then t=(0x45);if M[0X2F]~=M[0X1]then else while M[0B111101]>0X79_ do V:Yx(M);end;end;continue;else n=V:yx(M,n);break;end;end;end;return Y,n;end,F=nil,q=string.unpack,Im=function(V,V,M,Y)V[0X23]=(function(n,t,o)n=n or 0x1;o=o or#t;if not((o-n+0b1)>0X1f3D)then return V[0XB](t,n,o);else return V[0B1000_01](o,t,n);end;end);V[0X24]=(Y.readstring);(V)[37]=(select);V[0b100__110]=nil;(V)[0B100111]=(nil);V[0B101__000]=nil;M=39;return M;end,Cx=bit32.countlz,t=function(V,M,Y,n)(Y)[0B111]=V.m;if not M[13359]then n=V:K(M,n);else n=M[13359];end;return n;end,Lm=function(V,V,M)M=V[56]();return M;end,Ix=function(V,M,Y,n,t)local o,R=0X21;while true do R,t,o,n=V:cx(o,Y,t,n,M);if R==0x01d97 then continue;else if R==48408 then break;end;end;end;return n,t;end,Yx=function(V,V)V[0B11101]=(155);end,Wx=function(V,V,M,Y)V[Y]=M[64]();end,TY=function(V,M,Y,n)if not(n>0X33)then M=V:RY(M,Y,n);else local t=0b1000011;while true do if t<0X46 then M,t=V:vY(t,M,n,Y);else break;end;end;end;return M;end,tx=string.char,Fm=function(V,V,M)M[0x7fe3]=(V);end,Kx=bit32.band,fx=bit32.lrotate,UY=function(V)end,IY=function(V,V,M,Y,n)V=((M-Y)/0b1_00_0);n=83;return V,n;end,XY=function(V,M,Y,n,t)if M~=0B100110 then V:UY();return 0XE167,Y;else Y=V:TY(Y,t,n);return 28570,Y;end;return nil,Y;end,xx=function(V,M,Y,n)M[0X1d][0X8]=(M[0X1C]);if not(not n[29791])then Y=n[29791];else(n)[13874]=-1376750813+((V.Cx((V.ux(n[24592],V.I[0B1__000]))))+V.I[1]>V.I[1]and n[0X29B6]or V.I[0X5_]);n[0X1fE9]=-0X5+((n[0X6701]+n[9392]-n[14579]<n[0X0059d7]and n[0X7C35]or n[0X3159])==n[6744]and n[0X26C9]or n[0X29b6]);Y=-0x6b7c1c8__e+(V.Ax((V.ux((V.fx(n[15393]>=V.I[0B110]and V.I[2]or V.I[0X5],(n[0X404e]))),n[0X5bEB],n[0x3C21]))));(n)[29791]=(Y);end;return Y;end,sY=function(V,V,M,Y)(V)[Y+0B1]=M;end,fY=function(V,M,Y,n,t,o,R,d,G,g,O,C,U,T,E)local H,u;if o~=n[61]then else while n[55]do return U,E,-0b10__,g,(V:Om(n));end;end;if n[0B111111]~=Y then V:Xm(T,M,d,t);(T)[0X1]=O;end;U=nil;for Y=0X49,0X1a__A,0B1001010 do H,U,u=V:VY(Y,C,U,n,O,M,t,d,T,G,o,R);if H==30684 then break;else if H==0xEC31 then continue;else if H~=-2 then else return U,E,-0b10_,g,u;end;end;end;end;g=n[0B111](U);E=1;T[0X9]=(g);return U,E,nil,g;end,ix=bit32.bor,W=bit32.rshift,ym=function(V,M,Y)M=-0x62__2C0D9_E+(((V.wx(V.I[7]-V.I[6],(Y[0x4DB])))<Y[24592]and Y[0X5216_]or V.I[0X9])-Y[19155]);Y[146]=(M);return M;end,bY=function(V,M,Y,n,t,o,R,d)local G;if M>0X34 then G=V:hY(o,t,M,n);if G==15891 then return 5279;end;else if d[0X37]==R then else V:JY(t,n,Y);end;end;return nil;end,a="\z  r\x65\97d\10532",am=function(V,V,M,Y)if not(V<=0b1011)then if V>110 then return-0X2,M,V,M;else V=(0x75);Y[0x0022]=Y[34]+0B100;end;else M=Y[0X12](Y[0X2c],Y[0X22]);V=0B1101110;end;return nil,M,V;end,jY=function(V,M,Y,n,t,o,R,d,G,g,O,C,U,T,E,H,u,k,b,s)local F;repeat if H==0X44 then R,H=V:IY(R,C,n,H);continue;else s=((g-U)/8);break;end;until false;g=(E%0X8);C=nil;H=0X39;while true do if H<=0b111001 then if H==0X016 then u[k]=(C);break;else d[k]=(s);H=68;end;elseif H>0x44 then H=(0x16);M[k]=(O);else C=((E-g)/0B1000);H=0x53;continue;end;end;b[k]=R;if n==7 then V:yY(k,b,R);else if n==0X5 then b[k]=R;elseif n==0x06 then if not(o[0X026])then local r=(73);while true do if r==0b10100 then V:dY(t,k,R,o);break;else if r==73 then if o[0X2B]~=n then else return-0x2,s,H,R,(V:FY(o));end;r=(20);continue;end;end;end;else E=o[0B101000][R];M=(nil);O=(0X42);repeat F,O,M=V:mY(M,O,E,k,T);if F==0Xa7C9 then break;else if F~=0X4592 then else continue;end;end;until false;end;elseif n==0 then local O,E=0x5D;repeat E,F,O=V:BY(k,O,o,t,R,E);if F==0X3C54 then break;else if F~=23689 then else continue;end;end;until false;else if n==0b10 then(b)[k]=k-R;end;end;end;H=(75);while true do if H==75 then if g==0X0 then V:NY(k,o,G,C);elseif g==7 then if o[62]==o[57]then else u[k]=k+C;end;elseif g==0B110_ then V:eY(o,k,G,T,C);elseif g==0x5 then(u)[k]=C;else if g==2 then(u)[k]=k-C;end;end;H=46;else if H~=0X2e then else if U==0X5 then d[k]=s;elseif U==0X0 then n=nil;M=(0B1000001);repeat if M==0X04_1 then n=#o[0X2D];M=(0X2c);continue;else V:_Y(Y,o,n,k,s);break;end;until false;elseif U==0B10 then(d)[k]=(k-s);else if U==0X6 then if not(o[0B100110])then(Y)[k]=(o[0B101000][s]);else V:xY(k,s,T,R,o);end;else if U~=7 then else V:MY(s,d,k);end;end;end;break;end;end;end;return nil,s,H,R;end,lm=function(V,V,M,Y)V=(nil);Y=nil;M=nil;return Y,M,V;end,bm=function(V,M,Y,n)Y[0X34]=(nil);(Y)[0X35_]=(nil);Y[0X36]=(nil);M=0XC;while true do if M<0b11110 then Y[0B11010__0]=V.V;if not(not n[24465])then M=(n[24465]);else(n)[5052]=-4185915348+(V.wx(n[0X11c5]+n[0X41b8]-n[0x5860]-n[0X2__baA],(n[0x4DB])));(n)[0X5b_Eb]=(-536870942+((V.fx((V.kx(n[0x2c44],(M)))-n[0x2c44],(n[0X627D])))+n[0x92]));M=13+((V.Cx((V.Ax(n[5228]))))+n[0X5860]+n[1243]);(n)[0X5F91]=(M);end;continue;elseif M>0X1e then M=V:Gm(Y,n,M);continue;else if M>0xc and M<0b1111011 then(Y)[0x36]=function()local n,t,o,R,d=0x5f;while true do n,t,R,d,o=V:Jm(R,n,d,Y);if t==45880 then continue;else if t==-0x2__ then return o;end;end;end;end;break;end;end;end;Y[55]=(nil);return M;end,Wm=function(V,M,Y)M[0X17c7]=-0X1F1aFe9F+(V.ux((V.fx((V.ix((V.ix(M[6583],V.I[0x5],M[19155])))),(M[1243]))),M[21442]));(M)[29306]=-0X07_Fffd4+(V.kx(M[5228]-M[0X2c44]+M[0X3__03f]-M[24592],(M[21014])));Y=-0Xc+((V.Cx(M[0x26C9]))-M[12351]-V.I[0X5]<V.I[3]and M[5228]or M[0X2a0d]);return Y;end,Um=function(V,V,M,Y,n)V=Y[0X7](n);M=Y[0B111__](n);return V,M;end,xY=function(V,M,Y,n,t,o)local R,d=o[0B101000][Y];Y=(#R);for G=0X34,0X46,0X9 do d=V:bY(G,n,R,Y,M,t,o);if d==0x149f then continue;end;end;end,dY=function(V,V,M,Y,n)V[M]=(n[0X28][Y]);end,mY=function(V,M,Y,n,t,o)if Y==0X44 then Y=V:YY(M,t,Y,n);return 17810,Y,M;elseif Y==57 then Y=(0X44);n[M+0X1]=o;else if Y==0x53 then n[M+0B11]=(5);return 42953,Y,M;else if Y~=0X42 then else Y,M=V:nY(Y,n,M);return 0X4592,Y,M;end;end;end;return nil,Y,M;end,o=bit32.countrz,Om=function(V,V)return V[0X2f];end,O=function(V,M,Y,n,t)while true do if M>0X1D_ then V:Q(t);break;else if M<0b1011000 then t[10]=V.F;if not n[0X53c2]then n[57]=89+(V.ix((V.Cx((V.I[0X1]<V.I[0B100__]and V.I[7]or n[13359])+n[31797]))));M=1278064084+((V.Px((V.fx(V.I[0B10],(M))),(M)))+V.I[0X4]-V.I[0X6]);(n)[21442]=M;else M=V:U(M,n);end;end;end;end;(t)[12]=(Y.create);(t)[0B1101]=(nil);t[0Xe]=(nil);t[0x0F]=(nil);M=0X3D;repeat if not(M<=61)then if M~=0X77 then t[0xE]=(Y.readu8);if not n[0X4Ad3]then M=V:H(n,M);else M=(n[0x004AD3]);end;continue;else t[0b1111]=(Y[V.Z]);break;end;else M=V:D(n,M,t);end;until false;(t)[0X1__0]=(Y[V.N]);return M;end,rm=function(V,V,M)M=V[0x2_F]();return M;end,jm=function(V,M,Y,n)if not(Y>0X68)then(M)[0X39]=({});if not(not n[0X3159])then Y=n[0X003159];else(n)[27364]=-1191171781+((V.fx((V.wx(n[28751],(n[0X4b55])))-n[9392],(n[6583])))-V.I[0X7]);Y=-143+((V.Cx(n[0X14__6c]+V.I[1]))+n[0x5__f91]+n[0X0013BC]);n[0X31_59]=(Y);end;return 48344,Y;else M[0X38]=(function()local t;for o=0X7d__,337,0X3e do if o==249 then return t;elseif o==0X00bB then if t>=M[0B1]then return(V:Mm(M,t));end;continue;else if o~=0B1111101 then else t=M[55]();continue;end;end;end;end);if not(not n[8546])then Y=(n[0X2162]);else Y=0X65+(V.ox((V.ux(V.I[0X2]-n[24465]))~=n[0X2baA]and n[0X6701]or V.I[8]));n[0X2162]=Y;end;return 0XBcd8,Y;end;return nil,Y;end,DY=function(V,V,M)M=V[0b110110]();return M;end,Am=function(V,V,M,Y,n)if not(Y>=0x1a2)then(V)[34]=V[0X22]+M;else return-2,n;end;return nil;end,JY=function(V,V,M,Y)M[V+0X1]=Y;end,km=function(V,M,Y,n)if Y==0X5e then return-0X2,n,(V:wm(n));else if Y~=0B10__1111 then else n=M[0x17](M[0x2c],M[34]);(M)[0X22__]=(M[0X22]+8);end;end;return nil,n;end,Xm=function(V,M,Y,n,t)local o,R=(8);repeat R,o=V:Tm(n,Y,M,o);if R==0Xb86A then break;else if R==26999 then continue;end;end;until false;M[0B10]=(t);end,vY=function(V,V,M,Y,n)if Y>0b10__0110_0 then local t=(0X2_2);repeat if t>0x19 then if Y>0X61 then M=n[0X3a]();else M=n[0x3b]();end;t=(0B11001);else if not(t<0X22)then else break;end;end;until false;else if n[0X2f]~=n[0X001D]then M=n[60]();end;end;V=(0b1000110);return M,V;end,i=unpack,Gx=function(V,M,Y,n)M[29][0x16]=V.W;if not(not Y[0X401_e])then n=Y[0X40_1E];else n=0B00100111+((V.ox(Y[11332]-Y[31797]))-Y[22624]+Y[0x5f9_1]);(Y)[16414]=n;end;return n;end,GY=function(V,M,Y,n,t)local o=0B1100111;repeat if o<=0B11010 then V:zY(M,Y,n);break;else o=26;(M[0X2D])[Y+0b1]=t;end;until false;end,qx=string.unpack,mx=function(V,M,Y,n)if n>0B10100010 then local t=69;repeat if t<0X60 then t,Y=V:nx(M,t,Y,n);continue;else if t>0B1000101_ then break;end;end;until false;else Y=V.f;end;return Y;end,yY=function(V,V,M,Y)(M)[V]=V+Y;end,iY=function(V,V,M,Y,n)local t=Y/0X4;local o={[0x2]=t-t%0x1,[0X3]=Y%4};(n[0B1_0__10])[Y]=(o);V[M]=o;end,zm=function(V,V,M)V=(M[0X4_04E]);return V;end,OY=function(V,M,Y,n,t)if t==0B110001 then V:HY();return n,0X3_094,t;else t=0X31;if Y~=0X24 then n=M[0X3_0]();else n=-M[0x2F]();end;end;return n,nil,t;end,Px=bit32.lshift,qY=function(V,V,M,Y,n)V=n[0X32]();Y=nil;M=0X008;return Y,M,V;end,cx=function(V,M,Y,n,t,o)if M<=0b1100 then if o>0X8F__ then local R=0B100100;while true do if R<51 then R,t=V:LY(R,t,o,Y);else if R>36 then break;end;end;end;else t=(true);end;return 0XBd18_,n,M,t;else M=(0B1100);if Y[6]~=Y[0X3E]then else for o=0X5__b,196,0x69 do if o==0X5B then(Y)[0X1b]=Y[0X2F];continue;else if o~=0B0011000100 then else n=V:px(n,Y);end;end;end;end;return 7575,n,M,t;end;return nil,n,M,t;end,uY=function(V,V,M,Y,n,t,o,R)if M<0X4__7 then R=o[0B110010_]();M=0X47_;return 3662,R,M;else if not(M>0B1000)then else for d=n-n%0B1,t,0B1 do if o[0X3a]==V then return-0X2,R,M,0x55;end;(Y)[d]=R;end;return 0Xa2B0,R,M;end;end;return nil,R,M;end,r=string.byte,um=function(V,M,Y,n)if M>0X65 then return-0X2,(V:qm(n));else if M<0Xa1 then Y[0X22]=Y[34]+4;end;end;return nil;end,Vx=function(V,M,Y,n)if not(M<72)then(n[0B11101])[0B11]=(n[0b111011]);if not(not Y[0X7603])then M=(Y[0X07603]);else M=V:gx(M,Y);end;return 4531,M;else V:rx(n);return 0X36a4,M;end;return nil,M;end,wm=function(V,V)return V;end,H=function(V,M,Y)Y=-4294967175+(V.ix((V.Ax((V.Cx(V.I[0B110]+M[0X342F]))))));(M)[19155]=Y;return Y;end,vm=function(V,V,M,Y,n)V=n[0x7](M);Y=n[0B111](M);return Y,V;end,WY=function(V,V,M,Y)M[0X2__d][Y+2]=V;end,aY=function(V,V,M,Y,n)Y=V[0X28][n];M=0X0011;return Y,M;end,LY=function(V,M,Y,n,t)if n~=0x98 then Y=V:lY(t,Y);else Y=t[0x32]();end;M=0B110011;return M,Y;end,Z='\u{072}\z ead\z  i\z\049\u{036}',_m=function(V,V)V=(0X0069);return V;end,Em=function(V,V,M,Y)Y=0X32;V=M[0B10001](M[0x2c],M[34]);return Y,V;end,eY=function(V,M,Y,n,t,o)local R;if M[0B100110]then local d,G,g=(0B001111010);repeat G,R,g,d=V:EY(o,d,G,M,g,t);if R==0x42B7 then break;else if R==20152 then continue;end;end;until false;(G)[g+0X2]=(Y);G[g+3]=0B1010;else n[Y]=M[0X28][o];end;end,yx=function(V,V,M)M=V[0X31]();return M;end,tm=function(V,M,Y,n)local t;repeat if M>70 then t,M=V:jm(Y,M,n);if t==0Xbcd__8 then continue;end;else t,M=V:im(M,n,Y);if t==59654 then break;end;end;until false;(Y)[0X3c]=nil;(Y)[0B11__1101]=nil;Y[62]=(nil);M=0B1101101;while true do if M==0B110__1101 then Y[0X3c]=(function()local t,o,R,d;for G=0x4F,0X21__4,113 do t,R,d,o=V:Cm(Y,d,R,G);if t==0XCf70 then continue;else if t~=-0X2 then else return o;end;end;end;end);(Y)[0B111101]=(function()local t,o,R=30;while true do if t==0X65 then t,R=V:Km(R,t,o,Y);continue;else if t==0X1e then o=Y[0x37]();t=(0x65);else if t==0X0 then if Y[0B11__1011]==Y[0X5]then else local t=(26);repeat if t==0x31 then Y[0b100010]=(Y[0b100010]+o);return R;else if t==26 then t=(49);Y[30](R,0,Y[0X2c],Y[34],o);end;end;until false;end;break;end;end;end;end;end);if not n[14579]then M=(-36+(((V.Ax(n[26369]))+V.I[2]<n[0X704F]and n[0X41b8_]or n[0X5860])+n[12633]));(n)[0X38F3]=(M);else M=n[0X38F3];end;continue;else if M==0x68 then(Y)[0X3_E]=(function(...)local V=Y[0X25]("\z \35",...);if V==0b0 then return V,Y[0B011100_1];end;return V,{...};end);break;end;end;end;Y[63]=(nil);return M;end,Qm=function(V,M,Y,n,t,o,R)local d;M=nil;n=(nil);o=nil;t=nil;for G=0B1110,370,103 do o,d,n,t,M=V:Sm(t,G,n,o,Y,M);if d==0X2c5B then break;else if d~=31212 then else continue;end;end;end;R=nil;return o,M,n,R,t;end,sx=function(V,M,Y,n,t,o,R)R[0B1000000]=(nil);t=(nil);M=(nil);n=(0X9);repeat if n>38 then R[0B1000000]=(function()local d;d=nil;local G,g,O,C,U,T;C,g,O,T,U=V:Qm(g,R,O,U,C,T);local E,H,u,k,b;T,H,b,k,u,E=V:Hm(u,R,T,b,H,k,E,g);local s,F,r;s,r,d,F,G=V:fY(U,k,R,E,g,C,T,b,F,u,H,s,O,r);if d~=-0B1_0 then else return G;end;d,r,G=V:KY(R,r,s,O,F,k);if d==-0X002 then return G;end;end);if not(not o[6744])then n=V:tY(o,n);else(o)[22999]=-0X53FffDe+(V.fx(o[0X30_3f__]+o[0X2A0D]-o[12633]==o[17416]and o[28751]or n,(o[19285])));n=(-21990+((V.fx((V.ux(o[24592]))>=o[0x00627D__]and o[0X13B__C]or o[0X9_2],(o[1243])))+o[0X4D__B]));o[0x1A_58_]=(n);end;else if n>0b10001_1 and n<0X5_4 then M=function(...)return(...)();end;break;else if n<0X23 then(R)[0b111111]=function(d,G)local g=d[8];local O,C,U,T,E,H,u,k,b=d[0x7],d[0x4__],d[0x3],d[0Xa],d[0x5],d[0x6],d[0X1],(d[0B10]);b=function(...)local s,F=R[0X07](g),0X0__;local g,r=R[0X3e](...);local m,q,Q,P,W,j,c,A,N=0X1,(R[0X16]()),1,(0b1);local l,B,y,h=R[0X19](function()local L,x,z,f,I,J,w,p,S;repeat local v=k[P];if not(v>=0x62)then if v<0X31 then if v>=24 then if not(v>=0x24)then if v<0X1e then if not(v>=0B11011_)then if v>=0b11001 then if v~=0B110__10 then if not(c)then else for Z,D in c do if Z>=1 then(D)[0X3]=D;D[0x1]=(s[Z]);D[0B10]=0x1;(c)[Z]=(nil);end;end;end;I=H[P];return false,I,I;else L=u[P];end;else(s)[u[P]]=(s[H[P]]%C[P]);end;else if not(v>=28)then else if v~=0x1d then I=G[u[P]];(I[0x3][I[0X002]])[s[H[P]]]=s[U[P]];else I=(s);p=H[P];end;end;end;else if not(v>=0X21)then if not(v>=0X1F)then I=s;p=U[P];z=(G);else if v~=0B100__000 then I=(I[p]);p=(E[P]);z=s;else(s)[U[P]]=(R[39](s[H[P]],E[P]));end;end;else if v>=0x22 then if v==0b100011 then I=(s);p=u[P];z=(s);else I=G;p=(H[P]);end;else I=G[U[P]];(s)[u[P]]=I[0b11][I[0B10]][s[H[P]]];end;end;end;else if v<0x2a then if v<39 then if v<0X25 then I=s;p=(U[P]);z=(T[P]);else if v~=0B1001__10 then z=z[L];(I)[p]=z;else(s[U[P]])[E[P]]=(s[H[P]]);end;end;else if not(v<40)then if v==0x29 then I=u[P];(s[I])(s[I+0B1]);m=I-1;else I=nil;p=(nil);z=nil;L=3;while true do if L==0b10110_1 then p*=z;L=(-0X7FFFd7+(R[0X1d][0X16]((R[0X001d][0X17]((R[0X1d][0X18](L,v,L))))-L,(0B1001))));continue;elseif L==0X6 then p=(0);z=(4503599627370495);L=(5+((R[0X1d][0X19](L,(L)))-L+v<=v and L or v));continue;elseif L==0B101000 then z=R[0X1d];break;elseif L==0x3 then I=19;L=0b1+(R[0X1d][0b10110]((R[29][23](v))+L<=L and v or v,(L)));continue;end;end;f=(19);z=(z[f]);J=nil;L=(0b1011110);while true do if not(L<94)then f=(R[0B11101]);L=-384987+(R[0B1110__1][0b11010__]((L+v==L and v or L)+L,(0b1011)));continue;else J=20;break;end;end;f=(f[J]);S=nil;w=(nil);L=(0X1B);while true do if L==0X5 then J=(J[S]);L=(-0B1__101+(R[29][0X18]((R[29][0b10011](v))-v+v,L,v)));elseif L==0X20 then S=R[0X1d];w=0B10101;S=(S[w]);break;elseif L==0B110_11 then J=(R[0B11101]);L=-4294967246+((R[0X1D][0x1B](L-L+L))+v);elseif L==0B111110 then S=(0B10100_);L=(0x4+(R[29][0x17]((R[0X1d][0X15]((R[0X01D][0b11__001](L,(24)))+v,L,v)))));end;end;w=(v);x=(v);L=0B101100;while true do if L==0x3e then S+=w;break;elseif L==44 then S=S(w,x);L=-0XD+((L+v>=v and v or L)-L+L);continue;elseif L~=0X1__b then else w=(v);L=(0X23+((R[0X1d][0B10_101]((R[0b11101__][0X16](v,(L)))+L))~=v and L or v));end;end;J=J(S);S=k[P];L=0X0068;while true do if L==0X68 then J-=S;f=f(J);L=-491481+(R[0x1D][0X1a]((R[29][0X14]((R[0X1d][0x17](L==v and L or v)))),(0Xe_)));else J=k[P];break;end;end;z=z(f,J);L=(0x1);while true do if L>0X1 then f=v;break;elseif not(L<0x6C)then else f=(k[P]);z-=f;L=37+((R[0X1D][0X14__]((R[0X1D][0x19](L,(L)))-L))+v);continue;end;end;z+=f;L=116;while true do if L>0b1__000011 then p+=z;L=(0B110_1__1+((R[29][0B10110](L-L+L,(R[0x1__d][28]("<i\u{38}",'\n\0\0\0\0\0\0\0'))))+v));continue;elseif L<0x74 then I+=p;break;end;end;k[P]=(I);L=0x52;while true do if L>0B1001 then I=s;p=(U[P]);L=(-0X49+((R[0x01d][0x15]((R[0X1__d][26](v-v,(0B11011))),v,v))+L));elseif not(L<0B101__0__010)then else z=s;break;end;end;L=(0x29);while true do if L>0x46 then z=(z[f]);L=-0x31+((R[0x1d][0x13](v>=L and L or L))+L-L);elseif L<116 and L>0b1000011 then(I)[p]=z;break;elseif L<0B1000011 then f=(u[P]);L=0X74+(R[0B11101][0x1a](v-v-v+v,(0X1__E)));continue;elseif L>0B101001 and L<0b1000110 then z=(not z);L=(0X86+((R[29][0b10011]((R[29][0B11000](v,L,v))+v,L))-L));continue;end;end;end;else if s[H[P]]==E[P]then P=(U[P]);end;end;end;else if v<0x2d then if not(v<0x2b)then if v==44 then I=G[U[P]];(I[3])[I[0x2]]=(T[P]);else I=U[P];end;else L=(T[P]);z+=L;(I)[p]=z;end;else if v>=0B101111 then if v==48 then(s)[H[P]]=(s[U[P]]>=s[u[P]]);else(s)[u[P]]=s[H[P]]%s[U[P]];end;else if v~=46 then(s)[u[P]]=(q[C[P]]);else p=(H[P]);for Z=I,p do z=s;L=(Z);Z=nil;z[L]=Z;end;end;end;end;end;end;else if not(v>=0XC)then if v>=6 then if not(v>=0X9)then if not(v>=0B111)then I=(E[P]);p=I[0B1001];I=#p;z=I>0X0 and{};if z then for Z=0X1_,I do L=(p[Z]);f=L[3];J=L[2];if f==0B0 then(z)[Z-0X1]=(G[J]);else if f==0B10 then if not c then c={};end;L=c[J];if not(not L)then else L=({[2]=J,[0B11]=s});(c)[J]=L;end;(z)[Z-1]=L;else if f~=0B1 then else(z)[Z-0B1]=(s[J]);end;end;end;end;end;p=V[T[P]](z);(R[51])(p,q);s[U[P]]=p;else if v==8 then I=(0b10);else(s)[U[P]]=R[0X07](u[P]);end;end;else if v>=0B1010 then if v~=0B1011 then s[H[P]][s[u[P]]]=(s[U[P]]);else local Z=u[P];if not(c)then else for D,e in c do if not(D>=Z)then else(e)[0X3__]=(e);e[0X1]=(s[D]);(e)[0B10__]=(0b1);(c)[D]=(nil);end;end;end;end;else p=p[z];z=I;I=0X2;end;end;else if v>=0B11 then if v>=4 then if v~=5 then(s)[H[P]]=(U);else(s[u[P]])[s[U[P]]]=(T[P]);end;else L=L[f];z^=L;I[p]=z;end;else if v>=1 then if v~=0B10 then I=(H[P]);(s)[I]=s[I](s[I+0b01],s[I+0B10]);m=(I);else s[U[P]]=R[34];end;else I=u[P];m=(I+U[P]-0B1);s[I]=s[I](R[35](I+1,s,m));m=(I);end;end;end;else if not(v<0X12_)then if v>=0B10101 then if not(v<22)then if v~=23 then(s)[U[P]]=s[u[P]]/s[H[P]];else I=(H[P]);p,z,L=N();if p then s[I+0x1__]=(z);(s)[I+2]=L;P=(u[P]);end;end;else I=(G[u[P]]);s[U[P]]=(I[3][I[0X2]][T[P]]);end;else if not(v>=0X13)then z=s;L=u[P];else if v~=0X14 then s[U[P]]=not s[u[P]];else if not(not(C[P]<s[H[P]]))then else P=u[P];end;end;end;end;else if not(v>=0B001111)then if not(v<0xd)then if v==0XE then else I=u[P];s[I](R[0x23](I+0x01,s,m));m=I-0x1;end;else(s)[u[P]]=s[U[P]]+T[P];end;else if not(v>=0B10000)then f=3;L=(L[f]);else if v==0B10001 then I-=p;m=I;else L=(u[P]);z=z[L];L=(s);end;end;end;end;end;end;else if v<0x49 then if not(v<61)then if v<67 then if not(v>=64)then if v<62 then(I)();I=(m);p=(0X1);elseif v~=0B111111 then z=E[P];(I)[p]=z;else if not(c)then else for Z,D in c do if Z>=1 then(D)[0B11]=(D);D[0B1]=(s[Z]);(D)[0x2]=(0x1);(c)[Z]=nil;end;end;end;return;end;else if not(v>=0B1000001)then I=(s);p=u[P];else if v~=0B1000010 then p=H[P];else I=(false);N+=A;if not(A<=0b0)then I=N<=W;else I=N>=W;end;if not(I)then else s[u[P]+0B11]=N;P=H[P];end;end;end;end;else if v<0X46 then if not(v>=0X44)then if not(c)then else for Z,D in c do if Z>=0x1 then D[3]=D;(D)[0x1]=(s[Z]);(D)[0x2]=(0X1);(c)[Z]=(nil);end;end;end;return true,u[P],0x0__;else if v==0B1000101 then s[H[P]]=(R[0X2](s[U[P]],E[P]));else L=U[P];end;end;else if v<0X47 then(s)[H[P]]=nil;else if v~=0B1001000 then I=u[P];(s)[I]=s[I](s[I+0x1]);m=(I);else I=(U[P]);m=I;end;end;end;end;else if v<0b110111 then if not(v>=52)then if not(v>=0B110010__)then if s[U[P]]==s[u[P]]then P=H[P];end;else if v==0X33 then z=(3);elseif not(s[H[P]]<=C[P])then P=(u[P]);end;end;else if v>=0B110101 then if v==54 then L=(H[P]);z=z[L];else(s)[u[P]]=s;end;else I=(U[P]);m=I+H[P]-0x0__1;(s[I])(R[0X2__3](I+0x1,s,m));m=(I-1);end;end;else if not(v<0X3A)then if not(v<59)then if v==60 then if not(s[H[P]]<=s[u[P]])then P=(U[P]);end;else p=(U[P]);end;else I=(u[P]);p=U[P];m=I+p-1;if c then for Z,D in c do if Z>=0B1 then(D)[0X003]=(D);(D)[0x1]=(s[Z]);(D)[0B10]=(0X1);(c)[Z]=nil;end;end;end;return true,I,p;end;else if not(v<0X38)then if v==0x39 then s[u[P]]=(k);else s[u[P]]=s[U[P]]-T[P];end;else(s)[H[P]]=s[u[P]][C[P]];end;end;end;end;else if not(v<0X55)then if v>=91 then if not(v>=0b1011110)then if not(v>=0X5c)then s[U[P]]=(G[H[P]][s[u[P]]]);else if v==0X5D then(s)[u[P]]=(s[U[P]]==s[H[P]]);else z=(z[I]);I=(s);L=(U[P]);end;end;else if not(v<0X60)then if v~=0x61 then I=(u[P]);s[I](s[I+1],s[I+0X2]);m=(I-1);else I=(s);end;else if v~=0B101111_1 then if c then for Z,D in c do if not(Z>=0X1)then else(D)[3]=D;D[0B1]=s[Z];D[2]=0x1_;(c)[Z]=nil;end;end;end;I=(U[P]);return false,I,I+H[P]-0B10;else(s)[U[P]]=(d);end;end;end;else if not(v<88)then if v<0X5_9 then(s)[U[P]]=G[u[P]][T[P]];else if v~=0x5a then s[H[P]][E[P]]=(C[P]);else I=(s);L=U[P];end;end;elseif not(v>=0X5_6)then s[u[P]]=H;else if v==0b1__010111 then s[U[P]]=(T[P]^s[u[P]]);else s[U[P]]=s[u[P]]*T[P];end;end;end;else if not(v<79)then if v>=0x52 then if not(v>=0B101001_1)then I=(u[P]);p=U[P];z=s[I];(R[0B100000])(s,I+0X1,m,p+0x1,z);else if v~=0X54 then z=s;L=U[P];else s[U[P]]=(s[H[P]]..s[u[P]]);end;end;else if v<0x50 then p=u[P];z=q;L=C[P];else if v==0B1010001_ then I=(I[p]);p=(I);else L=(T[P]);z-=L;I[p]=z;end;end;end;else if v<0B1001100 then if not(v>=0X4A)then L=s;f=(u[P]);else if v==0b1001011 then j={[4]=W,[1]=A,[0X5]=N,[2]=j};I=u[P];A=(s[I+0X02]+0X0__);W=s[I+0B1]+0X0;N=(s[I]-A);P=(H[P]);else z=(s);end;end;else if v>=77 then if v~=0B1001110 then s[U[P]]=s[u[P]]==T[P];else z=I;I=(0X2);end;else L=L[f];p[z]=L;end;end;end;end;end;end;else if not(v<0X9_3)then if v<0Xab then if not(v<0X009F)then if v<0B0010100101 then if v<0Xa2 then if not(v>=160)then z=(z[L]);I[p]=(z);else if v==0Xa1 then I=s;p=(H[P]);else I=(U[P]);s[I]=s[I](R[0B100011](I+1,s,m));m=I;end;end;else if v>=0Xa3 then if v~=164 then z=(nil);I[p]=z;else for d=U[P],H[P]do s[d]=(nil);end;end;else z=(E[P]);end;end;else if not(v>=168)then if not(v>=166)then(s)[U[P]]=(E[P]+s[H[P]]);else if v~=0XA7 then if not(C[P]<=s[H[P]])then P=u[P];end;else I=G;end;end;else if v<0XA9 then I=(U[P]);p=g-F-0X1;if p<0X0_ then p=-0B1;end;z=0X0;for d=I,I+p do(s)[d]=r[Q+z];z+=0b01;end;m=(I+p);else if v~=170 then(s)[H[P]]=(s[u[P]]+s[U[P]]);else p=(p[z]);end;end;end;end;else if not(v<153)then if v<0X9c then if v<0x9A then(s)[H[P]]=s[U[P]];else if v==155 then z=(z[I]);else z=z[L];end;end;else if not(v>=0X9d)then I=nil;p=(nil);z=nil;L=(0X61);repeat if L<=59 then z=(4503599627370495);break;else if L<0x61 then p=(0);L=-17+((v+L<=v and L or L)-L+L);continue;else I=-0X128;L=(-58+((R[0X1d][0X1B](v-L-L))+L));end;end;until false;p*=z;f=nil;L=93;while true do if L==0X18_ then f=(0X1b);break;else if L==0B1011101 then z=(R[0B11101]);L=-0X03fD17+((R[0X1d][0B11010]((R[29][25]((R[29][0X1b](v)),(0X10))),(0X12__)))-L);end;end;end;z=z[f];f=(R[29]);J=(23);f=(f[J]);S=nil;w=nil;L=0X6a;while true do if L==0X00_3E then w=(0X1D);break;elseif L==0x41 then S=0X16;L=0b10101+(R[0X1d][0B10100](((R[0x1D][0X1A](v,(0X12)))>L and v or L)+v));continue;elseif L==0X2c then J=J[S];L=(-4068+(R[29][22]((R[0x1D][0X19]((R[29][0X13](L,v)),(0B11110)))-L,(0X14))));else if L==0X1B then S=R[0x1d__];L=(-0B10010100+(((R[0X1d][0X18](v,v,v))<v and v or L)+L+v));else if L~=106 then else J=R[29];L=(-0X5B+((R[29][0X0019]((R[0B11_101][0X1_b](v)),(0)))+L~=v and v or v));end;end;end;end;L=0X14;while true do if L<0B1100011 then S=(S[w]);L=-0X13F9D+(R[0B11101][0X1d]((R[0X1d][24](v-L))<v and L or L,(L)));continue;else if L>20 then w=v;break;end;end;end;x=(0X1D);S=S(w,x);L=61;repeat if L==0X78 then S-=w;L=215+((R[29][0B10100](v+v-L))-L);continue;elseif L==0X77 then w=(v);S+=w;break;else if L==0X3D then w=v;L=(-0xc0+((v-v+v>v and L or v)+v));end;end;until false;w=(0X2);J=J(S,w);L=0X1f;repeat if L==31 then f=f(J);J=k[P];L=(-0b101100+((R[29][0X1__7](v))+v-L+L));continue;elseif L==0X29 then z=z(f);f=k[P];break;else if L==0B1110010 then f-=J;L=-4294967254+((R[29][0b11011](L))+L+v-v);end;end;until false;L=111;repeat if L==111 then z+=f;L=-154+((R[0X1D][0b10101](L+v+L,L,L))>L and v or v);else if L==2 then p+=z;break;end;end;until false;I+=p;L=(0X35);while true do if L>0X10 then if L>=53 then k[P]=(I);L=-0x37fFFff1+(R[0X1__d][29]((R[0X1d][0B011101](v-v+v,(23))),(0X10)));else p=(u[P]);break;end;else I=(s);L=-4294967216+((R[29][0B11011]((L>=L and v or L)~=v and L or L))-L);continue;end;end;z=s;f=(U[P]);z=(z[f]);f=(T[P]);L=0x43;repeat if L>0X43 then(I)[p]=(z);break;else z+=f;L=(-34234+(R[0X1D][0B1_1001]((L-L>=L and L or v)<=v and L or v,(0x9))));end;until false;else if v==0X9E then for d=0X1,u[P]do(s)[d]=r[d];end;else I=I[p];p=(E[P]);z=C[P];end;end;end;else if v>=150 then if not(v>=0x97)then I=(U[P]);p=(s[u[P]]);(s)[I+1]=p;(s)[I]=(p[T[P]]);elseif v==0B1001_10__00 then s[H[P]]=(u);else(s)[u[P]]=(#s[U[P]]);end;else if v<0x9_4 then(s)[u[P]]={};else if v~=0b1001_0101 then if s[U[P]]==T[P]then else P=(u[P]);end;else z=z[L];z=not z;(I)[p]=z;end;end;end;end;end;else if v<0XB7__ then if v<0Xb__1 then if not(v>=0B101011__10)then if not(v<0xac)then if v~=173 then I[p]=z;else I=(I[p]);p=(E[P]);z=(C[P]);end;else f=I;I=(0B10);f=(f[I]);end;else if not(v>=0XaF)then(s)[u[P]]=R[0x2c];else if v~=0X0b0__ then s[H[P]]=C[P]*s[u[P]];else z=q;L=C[P];z=z[L];end;end;end;else if v<0b101_10__100 then if v>=0xB2_ then if v==0xb3 then I=s;p=m;else if not(not(s[U[P]]<s[u[P]]))then else P=H[P];end;end;else L=(u[P]);z=z[L];L=(C[P]);end;else if v<0B10110101 then z=z();(I)[p]=(z);else if v~=0Xb6 then L=u[P];z=z[L];L=C[P];else if s[u[P]]==s[U[P]]then else P=H[P];end;end;end;end;end;else if not(v>=0XbD)then if v<0XbA__ then if not(v>=184)then I=(G[U[P]]);s[u[P]]=I[0B11][I[2]];else if v==185 then s[U[P]]=G[u[P]];else I=(s);p=(H[P]);z=(s);end;end;else if not(v>=0XBB)then L=u[P];else if v==0b1011_1100 then L=C[P];z%=L;I[p]=z;else m=(u[P]);(s)[m]=s[m]();end;end;end;else if v<0XC0 then if not(v<0X00be)then if v==0B1011_1111 then(s)[u[P]]=(s[H[P]]/C[P]);else m=(U[P]);s[m]();m-=1;end;else(s)[U[P]]=s[u[P]][s[H[P]]];end;else if not(v>=0Xc2)then if v~=0B1100_0001 then I=u[P];p=(U[P]);z=H[P];if p==0X0 then else m=I+p-1;end;L,f=(nil);if p==0X1 then L,f=R[0B111110](s[I]());else L,f=R[0x3e](s[I](R[0X23](I+0X1,s,m)));end;if z==1 then m=(I-1);else if z~=0 then L=I+z-0B10;m=(L+0B1);else L=L+I-0x1;m=L;end;p=(0X0);for d=I,L do p+=1;(s)[d]=f[p];end;end;else m=I;end;else if v==0x00c3_ then I=s;p=m;I=(I[p]);else s[u[P]]=(R[0X27](s[H[P]],s[U[P]]));end;end;end;end;end;end;else if v<0B11110__10 then if not(v>=0B110111__0)then if v<0X68 then if not(v>=0X65)then if v>=0B110_001__1 then if v~=0x64 then I=I[L];p[z]=I;else z=0b11;end;else z=(z[I]);end;else if not(v<102)then if v~=0x67 then p=H[P];z=s;else s[U[P]]=(-s[H[P]]);end;else(s)[H[P]]=E[P];end;end;else if v>=0X6B then if not(v<108)then if v==0X6d then(s)[H[P]]=(s[u[P]]~=C[P]);else p=U[P];end;else N=(j[0X5]);W=j[0B100];A=j[0X1];j=(j[2]);end;else if v<105 then I=(G);p=H[P];I=I[p];else if v~=0B1101010 then I=I[L];(p)[z]=I;else z=nil;(I)[p]=(z);end;end;end;end;else if v<0x74 then if not(v<0b111000_1)then if v>=0X72 then if v==0B1110011 then R[0x1d][H[P]]=(s[U[P]]);else I=(u[P]);end;else z=(I);end;else if v<0x6F then I=(T[P]);p[z]=I;else if v~=0X70 then j={[0x4]=W,[0B1]=A,[0X5]=N,[0x2]=j};m=H[P];I=R[31](function(...)(R[0x8])();for d,g in...do(R[0B1000])(true,d,g);end;end);(I)(s[m],s[m+0X1_],s[m+2]);N=(I);P=U[P];else I=s;p=U[P];end;end;end;else if v>=0B1110111 then if not(v<0X78)then if v~=121 then F=(U[P]);for d=0X1,F do s[d]=r[d];end;Q=(F+0X1);else s[H[P]]=R[0B11101][U[P]];end;else P=(U[P]);end;else if v<117 then s[H[P]]=s[U[P]]<s[u[P]];else if v~=0B11__10110 then p=(U[P]);z=(G);else I=(G[H[P]]);I[0X3][I[0X2]]=(s[U[P]]);end;end;end;end;end;else if v>=134 then if not(v<0X8C)then if v>=143 then if not(v<0B10010001__)then if v~=0B10010010 then z=s;L=m;z=(z[L]);else s[u[P]]=(T[P]-s[U[P]]);end;else if v==0X90 then z=(u[P]);L=(I);else s[U[P]]=(s[H[P]]-s[u[P]]);end;end;else if not(v>=141)then z=(R[0X1d]);L=U[P];elseif v==0B100__01110 then if not s[H[P]]then P=(u[P]);end;else s[U[P]]=s[H[P]]*s[u[P]];end;end;else if v<137 then if not(v>=0x87)then I=T[P];p=I[9];z=#p;L=(z>0X0 and{});f=R[0X3F](I,L);(R[0X33])(f,q);(s)[U[P]]=f;if not(L)then else for d=0x1,z do f=(p[d]);I=f[0X3];J=(f[0X2]);if I==1 then L[d-0B1]=(s[J]);else if I==0X0 then(L)[d-1]=(G[J]);else if I==0X2 then if not(not c)then else c={};end;S=c[J];if not S then S=({[0X3]=s,[0B10]=J});(c)[J]=(S);end;(L)[d-0X1]=(S);end;end;end;end;end;else if v~=0b100_0100_0 then if s[H[P]]then P=U[P];end;else f=U[P];L=L[f];z+=L;end;end;else if v<0B0010001010_ then p=u[P];z={};(I)[p]=(z);else if v~=0B001000__1011 then I=(I[p]);p=s;else I=I[p];p=(E[P]);z=s;end;end;end;end;else if v<0B1__000000__0 then if v<125 then if not(v<0B1111011)then if v~=0X7c then I=(s);p=(u[P]);else L=H[P];z=(z[L]);end;else I[p]=(z);end;else if v<0b1111110 then p=I;else if v==0b1111111 then I=(-4294966992);p=(nil);z=(nil);L=(0X2a);repeat if L>0X1 then p=0X0;L=-0x2+(v+L+U[P]+U[P]>L and u[P]or L);else z=(4503599627370495);p*=z;z=R[29];break;end;until false;f=0X1b;J=nil;L=(0x5B);while true do if L<0X7E and L>0X45 then z=(z[f]);f=R[0X1d];J=0X17;L=0b100000__11+(((R[0X1d][23](L))>u[P]and L or u[P])-u[P]-U[P]);else if L<0B01011_011 then J=(k[P]);break;else if not(L>0B1011011)then else f=(f[J]);L=(-4294967348+((R[0X1D][0x1B](U[P]-u[P]+u[P]))+v));end;end;end;end;S=(nil);L=(0X53);repeat if L>22 then S=U[P];L=0X16+((((L==L and v or L)==L and u[P]or U[P])==v and L or L)-L);else if not(L<0B10_10011)then else J-=S;break;end;end;until false;f=f(J);L=0X4;repeat if L==0X13__ then f+=J;J=(U[P]);f+=J;break;else if L==4 then J=k[P];L=(-0b1110011+(R[0x1d][0X15]((R[0X1d][0X15]((L<L and v or u[P])+v,L)),L,L)));continue;end;end;until false;J=(u[P]);f=f<=J;if f then f=U[P];end;L=0B10001;repeat if L==60 then J=(U[P]);break;else if not f then f=(k[P]);end;L=0X3C+(R[29][0X13]((R[29][0X1B]((R[0X1d][0x16](L,U[P]))+L)),L,L));end;until false;f=f~=J;L=(0X5d);repeat if L<=0x17 then z=z(f);break;else if L<0X5d then if not f then f=k[P];end;L=(-4294967112+(R[0B11101][27]((R[0X1D][0X19](L-v>=u[P]and v or U[P],U[P])))));else if f then f=v;end;L=(R[0X1D][0X19](L-v-L==U[P]and U[P]or u[P],u[P]));end;end;until false;L=0B1011010;repeat if L>28 and L<113 then f=k[P];L=-4294966166+(R[29][0X01_B]((R[29][25](v+L-L,u[P]))));continue;elseif L>90 then z-=f;L=0x1C+(R[29][22]((R[29][23]((R[29][0X1d](L,U[P]))-U[P])),U[P]));else if L<90 then p+=z;break;end;end;until false;L=(0x4d);while true do if L<0b1001000 then I=s;break;else if L>72 then I+=p;L=0X43+((R[0X1D][0B1100__0](L,L))-U[P]+L>L and U[P]or u[P]);continue;else if not(L<77 and L>7)then else(k)[P]=I;L=0X5+(R[0B11101][20]((R[0X001d][0X18]((R[0X1d][0B11101](v+L,U[P])),U[P]))));end;end;end;end;p=U[P];L=(0X7);while true do if L>0B101000__1 then p=p[z];break;elseif L<0x3A then I=I[p];L=51+(((R[29][0x1A](L,U[P]))~=v and L or L)-L+L);else if L<0X7C and L>58 then z=u[P];L=(-90+((R[29][0x18]((R[0X1d][0B101_01](u[P]+u[P],L))))+v));continue;else if not(L>0X7 and L<0B1010001)then else p=(s);L=(0x2e+((R[0X1d][0X17]((R[0X1d][0x17](L-v))))+u[P]));continue;end;end;end;end;L=(104);repeat if L>0x27 then I=I==p;L=-0X56+(R[0X001d][0X13]((R[0B11101][24]((R[0x1D][0X14](L<=L and L or u[P])),U[P],L))));else if L<0X68 then if not(I)then else I=(H[P]);P=I;end;break;end;end;until false;else z=(0X3);p=(p[z]);end;end;end;else if v<131 then if not(v<129)then if v~=0X82 then(s)[u[P]]=(R[13](s[H[P]],C[P]));else I=nil;p=nil;z=(nil);L=nil;f=0X2d;while true do if f>0X2__8 then if f>=0X67 then z=(R[0B11_101]);f=-0X68+((R[0X1D][0X15]((R[0x1__D][0B11000]((R[0X1D][0X15](f)))),f,f))<v and v or v);continue;else I=(0X96);p=0x0;f=-0X2d+(R[29][24](v+f-f-f));continue;end;else if not(f<=0x1a)then z=4503599627370495;p*=z;f=(0x3F+(R[0x1d__][0X15__]((R[0X1D][0B101__10](f+v+v,(0x1_5))),f)));else L=23;break;end;end;end;z=z[L];J=(nil);f=(90);while true do if f~=0X71 then L=R[0X1d];f=0X6d+(R[29][0X14]((R[0X1d][0X1a]((R[29][24](v)),(R[0X1D_][0x1C_]("\z  >i\56",'\0\0\u{0}\0\u{00}\0\x00\27'))))-v));else J=(0b11011);break;end;end;L=(L[J]);S=nil;f=(0x42);while true do if f<=0B111001 then S=(0B10_100);f=-1073741772+(R[0x001D][0B11101]((v+f==v and v or v)+v,(0X4)));continue;else if f==68 then J=(J[S]);break;else J=(R[29]);f=0X7b+(v+f-v-f-f);continue;end;end;end;S=(R[29]);w=nil;f=0x6c;while true do if f==91 then S=(S[w]);f=0Xd9+((R[0x1d][0x1D]((R[0X1d][0X13]((R[29][0X1d](v,(0B1011))),v,f)),(28)))-f);elseif f==126 then w=(v);break;elseif f~=108 then else w=0B110_00;f=(0x044+(R[0X1d][0b10__100]((R[0X1D][0x1__3]((R[0X1d][0B11101]((R[0X1D][0X13_](v)),(0X1F))))))));continue;end;end;S=S(w);f=0x1D;while true do if f==88 then S+=w;w=(k[P]);break;elseif f~=29 then else w=k[P];f=-0B101010+(((R[0X1D][20](f==f and f or v))==v and f or f)==v and f or v);continue;end;end;S+=w;f=0x55;while true do if f<0X55 then S=(v);J+=S;break;elseif not(f>48)then else J=J(S);f=(0X65+((R[0X1D][0X17]((R[0X1D][21]((R[0X1D][22](v,(R[29][0X1c]("\62\z\1058","\0\0\0\0\z \u{0}\z \x00\z \0\x1F"))))))))-f));end;end;L=L(J);f=(0x5_5);while true do if f==0b1100100 then k[P]=I;f=-0B1111+((R[0B11101][20]((R[0X1D][22](v+f,(0B100)))))<f and v or f);elseif f==89 then I+=p;f=-0X1B59c+(R[29][0X15]((R[0X1D][25]((v~=v and v or v)+f,(R[0b11101][0X1C]('<\i\z 8',"\9\0\0\0\0\0\0\0"))))));elseif f==48 then L-=J;f=-0B1110100+(R[29][0X1b]((R[0X1D][0B11000](f-v-v,f))));continue;elseif f==0X62 then p+=z;f=(-0X4D+((R[0x0__01D][0x1__5](f+f,f))-v+v));elseif f==0X55 then J=(v);f=-992+(R[0x1D][0x1a]((R[0X01d][24]((R[0b11101][19](f,v)),f,f))<v and v or f,(0x3)));continue;elseif f==0B1001111 then z=z(L);f=-4294967195+(R[0B1_1101][0X1b]((R[29][0X13](f-f-v,v))));continue;elseif f~=0X73 then else I=s;p=(H[P]);z=u;break;end;end;I[p]=(z);end;else I=s;end;else if v>=0X84 then if v==0X085 then(G[u[P]])[T[P]]=(s[U[P]]);else if c then for d,G in c do if d>=0B01 then G[0X3]=(G);(G)[1]=s[d];(G)[0X2]=0x1;(c)[d]=nil;end;end;end;return false,u[P],m;end;else if not(s[H[P]]<C[P])then P=(u[P]);end;end;end;end;end;end;end;end;P+=0x1;until false;end);if l then if B then if h==0X1 then return s[y]();else return s[y](R[0X23](y+0B1,s,m));end;else if not(y)then else return R[35](y,s,h);end;end;else if c then for d,G in c do if d>=1 then G[3]=(G);(G)[1]=(s[d]);(G)[0X2]=(0X1);c[d]=(nil);end;end;end;if R[0X4](B)=='s\116r\ing'then if not(R[0B110100_](B,"\z:(\%d\z  +)\91\58\x0D\10\u{05D}"))then(R[0X2e])(B,0B0);else(R[46])('\z \76u\114\z  a\112h S\99\114\105p\116\u{3A}'..(O[P]or"\u{0028}\105\x6Ete\x72\u{006E}a\z l\z  )").."\z\: "..R[19](B),0X0);end;else R[0X2e](B,0b0);end;end;end;return b;end;if not(not o[10678])then n=(o[10678]);else o[0X159D]=0XD+(V.kx((V.Kx((n>o[28751]and o[14579]or o[29306])-o[0X0__05CAe],V.I[0X5])),(o[0x627D])));n=-4294966944+((V.ux(o[16462]-o[0X38F3],o[404],o[21442]))-o[8546]-o[0X53C2]);o[10678]=n;end;else if n<0B100110 and n>0X9 then n,t=V:ax(R,n,t,o);end;end;end;end;until false;Y=t();return t,M,Y,n;end,ux=bit32.bxor,Ax=bit32.bnot,Cm=function(V,M,Y,n,t)local o,R;if not(t<=0xc0)then o,R=V:Am(M,n,t,Y);if o~=-0X2 then else return-0X2,n,Y,R;end;else if t==0b11__000000 then Y=M[0X24__](M[0B10110_0],M[0x22],n);return 53104,n,Y;else n=M[0X37]();end;end;return nil,n,Y;end,K=function(V,M,Y)Y=(-4545298971+((V.Px(V.I[1],(0X16_)))+V.I[0B1_001]-V.I[0B1]+V.I[0X7]));M[13359]=Y;return Y;end,X=function(V,M,Y,n,t)if n>0b010_0_1 then n=V:T(t,Y,M,n);return 0xa9_95__,n;else if not(n<82)then else M[0X12]=(t[V.s]);return 0xEdf0,n;end;end;return nil,n;end,e='\x72eadf\0512',k=bit32.countlz,gY=function(V,V,M)(V)[0b00100]=M;end,Zm=function(V,V,M)V[0X4408]=M;end,NY=function(V,M,Y,n,t)local o,R=(#Y[0x2D]);Y[0b010110_1_][o+0B1]=(n);for n=0XF,0x88,0x9 do R=V:ZY(o,M,t,n,Y);if R~=3514 then else break;end;end;end,J=string.gsub,SY=function(V,V,M,Y)M=(nil);Y=124;while true do if Y==0X2b then M=V[0B110111]()-0x16933;break;else if Y~=0X7C then else(V)[0XA]=({});Y=0X2B;end;end;end;V[40]=V[0x7](M);return M,Y;end,N='rea\d\1171\54',gm=function(V)end,hm=function(V,V,M,Y,n)Y,V=n[0x32](),n[0X32]();if V==0X0 then return-0X2,V,M,Y,Y;else if V>=n[42]then if n[0X30]~=n[5]then V-=n[5];end;end;end;M=(50);return 25133,V,M,Y;end,px=function(V,V,M)V=M[0x3e]/0Xb1;return V;end,B=unpack,Bm=function(V,M,Y,n)(n)[0B1_01111]=function()local t;for o=0b110100,0X36,0X2 do if not(o>=54)then t=n[0B1110](n[0B101100],n[0B100010]);continue;else n[0x22]=(n[0X22]+0B1);break;end;end;return t;end;if not(not Y[0X7F_E3])then M=(Y[32739]);else M=V:dm(M,Y);V:Fm(M,Y);end;return M;end,Km=function(V,V,M,Y,n)V=n[12](Y);M=(0b0);return M,V;end,nm=function(V,M,Y,n)repeat if Y>0X27 and Y<113 then M[0X27__]=V.j;if not n[0x26c9]then Y=53+((V.ox((V.I[2]~=n[0X303f]and V.I[8]or V.I[3])<=Y and V.I[0X3]or n[0X31Cb]))+n[31797]);n[0x26C9]=Y;else Y=(n[0X26c9]);end;elseif Y<0X5a then M[0X26]=(nil);if not(not n[0X92_])then Y=(n[0X92_]);else Y=V:ym(Y,n);end;else if Y>0X5A then(M)[0X028_]=V.F;break;end;end;until false;(M)[41]=V.r;M[0X2a]=(2147483648);for t=0x000__,0X0F__F do(M[6])[t]=M[0X1__b](t);end;(M)[0X2b__]=nil;(M)[0X2C]=(nil);M[0B101101_]=(nil);Y=(0X27);repeat if Y==39 then(M)[43]=function(t)local o,R=0X0,({});t=M[0X1a](t,"z",'!\u{0021}\!!\33');local d=(#t-0B100);local G=M[0xc]((d/0X5)*4);for g=0x5,d,5 do local d=M[21](t,g,g+0B1__00);g=(R[d]);if not(not g)then else local t,O,C,U,T=M[0B101001_](d,0X1,5);local E=(T-0X21)+(U-0X21)*85+(C-0X21)*0X1c39+(O-33)*0x95EeD+(t-0B10000__1)*0X31C84B1;g=(E);R[d]=g;end;M[0X18](G,o,g);o+=0B1_00;end;return G;end;if not(not n[0X194])then Y=V:Ym(Y,n);else Y=-0x520f8DbE_+(n[0X26c9]+n[16824]-n[0X7C35]+V.I[0x5]+n[31797]);(n)[404]=Y;end;continue;else if Y~=0B1011010 then else(M)[0B101__10__0]=M[0X2b]([=[LPH&!!V&.GaU.O5ad(h)OVb:!LZ3@=d^V)!@1%##akpc>FAHY179AT#+7?:DKQ.WCL^dl"IU3s$COe[7[\1_.@DZREL?rtEg[T/2jkAJ;41p^C7.8R?^WR8+.6/tFI=GC9pojd?C>i%Cme@m<gcpT>a\!JAsk$7Bjq6>9JSDG@UX?^4dfkt,FSS"FE7X[B5VF(9pome!8RXC1B@IU"doCt'q#JuGF:shR/m:DR44OGR1Yi>R/r^JR66mNR0T,cR3n>0R7N_IR<Y,UR8]LfR1bo!R7<SHR;A9]R15PaR;84:R<b2?R1#EUR;J?sR:hp)R2;95R:DXGR7Wf0R1>W>R0f9XR895$R3J&)R0&dYh.2oU+7#0'h6Pi0%SY;DF.[m:MIDo1=b$JP1BT<eVO7WTh$<s9!:W&bR0'WLEX#3LAnbq"AcYSI^$]"YfQZ-i-C?>o1Q\^r!_`\P9f$qGh--3K"X0R4B$UJ5@'AB*O#%P51Rsj:2OOT0h#Y;I!!*'"h8oQg'CSQB$VV\2ASu3uBkCpe9Oq^P/M/)jF!Y$pEZeXnEclJ8ATJu3DImF%F_3%FBlmj&/gtUU+=SoqF`_28,p7)G/hSPnAKWES+=q&@D00?1FCB9&ASbga>9J8@,',%S+?^iQ+>,9!HQXkfBjY3iG\(E'B-9>[AS-$q-n'7V.5!5*.=E<f?S`fRh.N,V57`lm<Dm/ZAHbaPEc5u=_uA6C=hlg>*LR\2%IL%K9R3$BEck%[h.Ub9()P#*I$jt.7?X7uD$3Nph.C29!"1F@DdirF@:a7nAr,8\NAE#B:]`EWAS_HBS:fX8K&$D4h'eB?%[4Ja_;MNQh8,Ki#Z^`+1BAaW#+5Y5$5/+f#mgnE,sX(*/1N;$/hSb/+>,9!+<VdL/hSb!0.JM(-7'lb$8+S/+:/>\+<W-^-nd+o-7'r_5X7R]-m^3*0/"t,-n$Js,:+QZ-n$;b/1N,&+<W9f/0H&X-7CN##mgqk0-DA[,q^;i5X7S"5X7S"+<W3]5UIm3-71uC-71&d5X7S",:5Z@/hAJ#/hSb/.P<>+5X7R\+<W9b$8*PS.Nf$(-8$Do5X7S".R66a,q'lY+<VdX-71,j5X7S"-m^3*+>,2p+<VdL+<VdL+<VdL-n6c#.OZSf.OIDG/1Mbb,7+Y`5VF625X7S".Ng3+/0H>f/h\Ou,pP&o5X6YC-7C3+5X7S"5X7S"5X7S"/hAIs/hSb/5UJ-85X7S"-pU$_$7.;I+<Vd5,9S*R5X7S"5VFTP,;()b-nd2!0.\_,0/"k+/1rJ'5Un085X7S"5X7S",sX^\5X7S"5X7S",;(3+5X7S"/g`hK#mqt$+>4i[5X6Y=5X7S",q)#D.Nfs$-7U>h5X7S"5UJ-/00hcf/1r4p5X7R\5X7S"5X6tK+=nof/1`=p+>,9!5U@m&+<s-:,7+],-8$D`5X7S"5X7S"/3lHc5U@g,5X7S"+<W9]-7g8^5U/NZ+=\^'5X6YK-9sg]5U.m400hcf,sX^B5X7R_/2&Cu+=nif+:9YQ+<W<c-9rt%-7'uc-9sg]/0HJs5U[jB/3lHc+<VdL+<VdL00hcI-9rn/5X6tF/3lHc5U@X$5X7S"+<VdT5Umm!5X7S",pb)h$8*GR,9S*^5U.g5,:5Z@,;1\u00hcf5X6V<5X6Y]+>,'-/0H&X-pU$E.PE8(5U@Nq+<W.!5X6V<5X7S"+<VdQ+<VdL-9sgE/hSV%/g_ks0/"FT-9sgL-m0W`,="L@+<VdX+>5u55UIs3,="LZ,sX^B-n$Ad.OID,5X6tF5X7S",9STc,="LZ5X7R]5U@^'5X7S"0.\G800h!8,p`mC,=!S.5UJ*++<s-:5X7Rf5UIdB0.&qL+<VdZ-n$`"+=nuq-8-to5X7S"5X7S".P*hM0.nY",="L?5X6YG-mL-*/hSb/.O-8k5RK/0-71>k5UJ*+.OIDG+<VdL5X6YL5X7S"5X7S"5X7S"5UJ`]-ncf15X7R\5X7S"-9sg]-m0W`5X7S"5X7S"5X7S"5X6kR,="LZ$7[AT,qLAi-8$De+<VdV5X6tF+>,'-5U\0+5X7S"0.8J#,;1]'-8-Ji5X7S"5X7S"5X7S"-pU$_-7g8^5X7S"5X7S"-m1&f.OIDG0.9(=.O?\S+=KK"5X7Rf.Ng-)5X7S"+>5uF+<VdL5X6VF5X7S"/1r87/0H9)/g)\i5X7R],="LZ.O-Pg/2&=r5X7RZ+<W.!5X6eA-7UYq/g(KN,;(Vr5X7S"/3lHc.NfiV,sX^B5UJ$7/1;i1+<VdL5U@g05X6YB5X7S"-pU$_+=nup5X6tF5X7S"-9sg]+<VdX,p4<Q5X7S"5RK+r,q^;i5X7S"5X7S"+<VdT+<VdL+<VdZ5X7R_5X7S"+<W't+<VdL-n6hl5X6YB5X7S"5X7S"-mh2E/g)8f5UnB>+<VdQ,sX^K$84"S.R5+!5UJ*+5X7S"+>,!++<VdL+<VdL+<VdL5UJ-:/h0+O5X7R]5X7S"/0HJj/hAJ%+<VdL-n6c#,q^Sm+<s-:+=]W&5X6kC,:jr`/1(Z15X6tF5X7S"+<VdV+<VdL+<VdL+<VdL+<VdL5U.m(5X7S".R66a5X6VJ-pU$_5X7Rc-9sg]-m^De+<VdZ/g)8Z+=09"#mqn.+>4i[5X7Ra+<s-:+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL5U@Nq,:kGo+<Ust/g)Pj5X7R]+<W.!+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL/g`h.#mqn./g)8Z/0HPl5X7R]+<VdX+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL5U[`t,:kGo+:/>]+>+l]5X6VJ5VF60+<W=&+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL-9s4,$7IGX/dVgj,9S*^+>+s*/1*V.+=n`g+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL5X6tF$84"_+:/>\+=J]^,sW[t+>+ch5X7R_0-rkK+<VdX+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL5X6tF$7[YZ#mgnE+<W<j/1*V.5X6eA5X7S"+=KK?0-rk3+<VdZ+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL+<VdL5U.Bo-m1'+#mgnF,9S*8-8$Dj/gEVH5X6_?/g`hK5X7Ra5X7S"+>+s*+>,;s+<VdL+<VdL+<VdL+<VdL/hSUr-8$bo+=ocC#mgql5R@`',q^;i,sX^\0.\4s5X6qE5X7S"5X7S"5UA$65X7S"-8$De.R66a-9rdu5UJ*9+=\ol-9sgB$7[/N#mgnE+<Vd5.Nfie5X7R]+=ng(-n6>^5X7R]+>,!+5X7RZ+=]WA5X7RZ5U[a$/0HE-+<VdZ5X7Rf-m1!)#mgnF+:/>\+>+m(5X6PH5X7S"/hACt+<VdL+<VdL+<VdL+<VdL+<VdL/1r%f-7(&i5X7S"/hSJ9#mgqe#mgnE-mg&C+<VdZ5UA'95X7S"5X7S"5X7S"5X7S"5X7S"5X7S"5X7S"5X7S"+>,'-#mr(/#mgnE+:/>\0-`"j+<W9d+<VdL/1rOt/1`>'/hAP)+>,9!+<VdL+<VdL,;1SjA=3c3LWK&BAd(j/Ec5l4Ql*=hPsOri#agpGh8SFW!2e+/Z1Zo.&rtcp1c#_aBa.69Eb0<0dc-X9##(M.ATMp$C700aelOlf!mWSS""BAgC'@92=&rLLcJ:LK1Hk^l"\]/fCh7=+R4+J6h<C?h't#ck!!!#TH*c<-OdRZ7H#s6aAoD7"h$06&*fJQCDfc7Y@Vp7*C>EoAR4/VlR1#F:@g5U;FCAa$26G\G##%!$F*D&5(JJp^DfTl0DJ:56EcP_6BHV>6Ch.ElR:gDO+aMmDZe[,aR0sSC?*H,'ctWL8QknKe%G_L1h)<g15.4Odh#ZOl.D/KN!!!lQs8W*!!pAD>%[f!Q4IK-9Ed%a^F_,Z/WtX;KG*t7=h#p#".BsOA1BD,E%5S4'4nmc6gtaC\1FN51#>>AFEa`p)9QP&ZEc5Chl^8f^1ULihGF8PV=hK(:C_'2BCij`,A7]XmDJ<]oWSM)rR:6PI,DY))Okjfo9FNVNATK4TDImF%@j!.BDf0H$BO`0,AS5mhG&Ck6DJsQ0FDbZ,+D,O7AThd#@W*B,FCSls,r:sWG6CS@h/HeC%3]ff->RVWg)o,epY>fOh&TKc2gNL"'q)_&;h7'erXdmEe_M:U1Gu2Z%%..X@rMTFh/$n9,cB]<R07@_h&;\R#2tK>'&?]Y1Gf4"0:;qBBQjSQl.pGih(s"q+Z3U*Wai!`ZJOCo0UW$kd2U`o-PbGL`gHh+hYN)b"uY3Y_qb;i9HKNfAp%Pep2X_VYVYg)ngN<!i8"J1h)D"a!"'o[179\]F`I^\DJ=!+!?s=4Bk@KA!8V1'R4:PDR@os#U,Up%'UTV+h4"#,2un%TG+q^e"332Lnsnd.?O'9JA8Z*gN1"p%miN(r49J7WoU%UPh93h4!.%28%@Ou!D.a&HBOc-m2aM-5R@KZ^#!=\+h$62$)o=p\a/T[+TX*B)YMB_Qh%ZDB!)_2cBN.`#ARlop+D5h+Eaia!+F/!9EZfF;Bm"E,+Co&(9H\4k+E_+8FCB!)D/sQ,:`qB3F(&WrE,Qk1@3BH!E-64EFE2;=@qg$-/p(Z?MdLJ[h&r+?'"BaE1Bs!u&2OHFR5(*3[4C'HHC4a?5Vkis:s7Z!:RO4TH%6%RNN1fM,2EKIh/S\o*j!#.PMILPR1a_\@g#JPh/Zq;%asP;21jfCej\C/,aeW<RPRX*%?'$FLYW9:1C^fk!DENsS]-s`in]/*h&dlk3"c(31B@J3310rXh$3s:&?2e@2jBce<BAqLUR;bZZJEKfR4iQ^R4+I6D?`d%AR]M!!?a1=f9>FSh)Lf/-+D]+I813<EsYP.FE2;5@rcWt(BT"@0)r)3s8W-!?Sc&W:)Gbf]raKS"%Y4*(u8bkR4nqP#B)D4R0U_fh+jA(.rE/Egh&S&Es#)O'f0<AcR@TM2r+Hc1Gjgu(Yo2d1DB`,#>>BfDKTl-1O=(`-f"g41H]u.-(+g^1BF[8Yh]H^h)M*;-ZV)=LD&J"h6*/*!:Nj4$8XQ-Egb`%!8T,J1B7FUNSOYU1DC5L!DEN7#Pg.uH"$nMj5"9gh#m#-41SYBKe^g-SG:nJ"AC$PBQR["'The>h,g!u3SQsK@K]Ac9QY2jDIHuWR73NS!!%lm1mq-iR0-,=h346g/S.F`JPK%t#Nmm!9E@",!!"MTzEsGA=AS-$qjdC:0W82$Qh(TC_06+B^Z/'Dfh'>_4&92`Z$@,e1W`\(8SX:LCh9.S##13.+0tbrj1SU9Z4l$0Ah(eJi1fE@&@;l?C+#@\BD?NW6h/mmQ,h07`bs("?!AZG4-oq`0.4\pT$4T%#l?1og$Jdi?h(a#%%UCXE%[$SC"n=AKCh!WBh.:YG/6Pp"3?ZAuhtl.P#FHN!1S`[G`gHr8%VO&B-%"GJ*17a"h#gP2!1o^jF(l"UCh7=+Cgpg`h4C$G!!Ij7R0TWG1JjJk`L-a&DcqE\9H\@uAKYE(EbT]7ASl='A0>u3+EM+4+EVO>E,]r@+EVXBA79Cm+EDBCA79CmBl\<:+=q/CEb/p+Ec5Q$Dg<I:Ea^)5DKR(5ASbga+E)?E+D#V:@<-KaF!kX?:eW5Z:JP7f<_ue'79*#ID'13)DfT>r;23mZCRGo+8)6q.1Co/FG;BEI9[9%-DKTOsDeX<'!@fmC3#hqSBYiLORb\C:9FQuXFCf(n@<?'tCgpgp"Z%rG3(6TuLRXY5YVWtuh5?YF4=reVh#mL0*9O6D='VoakH3PJn_Ff69J9:[Eckk"FDbZ1ASu3uh$,#Y0F:nBAT@lH>6@Q<)r4de1H=:#"\\sXF^eom1GbG3^6o!=]cJi_"-bSlcF6U*EX#2oF_"olMYZ'f(Yplp1Ba97JDC@'h%Ft"'=733EAOS^D$<T8BOc-m]A9'Hh$Is5.DE$5Bpfj,1C#3^"doE;Ec_U]@V'%Xh.pM/0/h$c><N*_:\J']W^kn<oA(EsR4D)T"j&POjk\:OR31;X2fIN/#>>RMAoqTsh0*[I)&Wf0MGY&C!UhfHcAE"cSaG5IB&*GaR5;]jG6gn3ATVX,(H+!j,lK?9s8W-!h#dC.'K_;$1d>$sRD>4IZ)HL'IGGV[R3;+*h&_t]!"T_.p=,,Y@f]7PDeobSFE:u$B5VF(9E^J6!!")HzaV<P2a>6%`RC/FaZ0'k$6CAD'H#s0_,McpMh&DK/0SW@/1BH/b%,D,5R0ABGNSrWA'\spXh)4V<1[`SVh#uOi0L?$ZJQEoKBVO<;<S\GG1IbkiadH`<W)m;m=52QW$(3K9#Qa2GojQYhk1q9\h)Gd=",]u8>FAcb5Ck3<=r#j6M;8mJh$Rjo*ttClEd%d_F_,Z/%Pojrh/Jbd$9!6I1W>[9h9hW,.q"du*\:(Bh+="O#0Ur+"r?1RZDu^g$qr*jD00?1FCB9&ASbgam.3a'!GO=km@dRJ1Q@g&LYW.\h#IOeY5bY^&\/'=h;Mi=87iYlGV[q-"b\ZS@<)QGFCf*/R0#&uEX#2bD09o2actUma5%X$1D@X)'JfbS!V%rH%MTT4WuKjp=#2NKh%?%Y!;%P`!!!#T6@R_r+#>6,I*LIJLm]Jg"ABGrH#R\3/Kd".!AcMGDe92IFCB$,]"?AGRG!uN%P9IUh$.pV$56F++sSD$h5-Nm(Rho69EmsB@:aHa1,F&`!!/;>a7A$e$CN[='30;5Es><!@rc^1"7%aS/IXr$h*dYm$bU3a_DeCKC*27k]%mCYh&Boa",]srh#^J1+b1?+1BcPj3Sakf1C$,<#YY7mFE;ABB5VF(?Bk';p,eZT6(+/`Gr&Qj`)>Co%Pn5jB*V*3DJ=3(-o5dRMsT7%)r2hm1C#+D5+)R$p*GXQ1NSs9L7&&NR/q[kh'/81%d&F;>VSY&f?2ng^"k)TR3M8"[E./S@@7n)VnS5JR9l9_!_P8Mh$=!:(&rTDF<Sf_!Qm2'3&>$3Es>;>F`_&6B*:nLR::;[C^*QKAnbq"Es><[@qBIf!<t?%@;Z?EBQn$)/_tMWR1R9u:;u$mE1%.1DJ95I38JLb9FmC;Ec5FoBlnK9.c"ZRp&\._iA7u7)]@H7Z^CgMLEm&Z\FnZ6#YY4Z@<Q^+B6%F$;Cn^$1`nL[>Nj/a@g5UQ@:O1nh)(OA0F;'"R0VA#I(\9V8=;BT^3;]qDq*T#"Z%:YBl`#3!_aR7e!XohR0*":GQpk:CgggmR7s#bh0#+s,-INWiT?<ZZJD7#h(&qj*6nfj$f)Jah#N4[",^2h6T!KPh0bV)!!:-7]JF#bB[Y];.5O$CDcGNq6Sf1uYp%pI(mu_P;T`S,IkBJ*J)(b!1EXfF"\\tr@;]n&@09289:9j1lmFjM_ogd\jl._!"S)9hT*'9>L1MS6ALdihXog!,1BU__hZJ')")@uB"*XhL"g/#qK6m]&#Gu&5AH@\kP63>,!tJlCK1c9l!TO7_!s\I1!Rj[hAHAP.!s8kl;\oO[ScP`E"*Xhn#H%U+!s-k;<s*XK[fM+#""Vq*#IaeZ!s<<@K)qZ-dg#+E/>bT?!Oi/@-USP7#0.dnrr[HI4$mZb"*XhL")A!*"*XhLN<-(3_Z?M5N<-?do)YTeN<-'\qZ4;0W<(0CqZ69h"*XhJ-W:&2!fmZ]-NePp%frP+G69._)[+1`!uSa`H38?n_Z?H8M[\VRb=4Z*!LEm!ASX)3!m^s<rW?@tLB3VY)Zf7*rW0&:"*XhR0<P>@".oUYG67m3Ig)_P!s+$@/H^2!Wr\8#o)\F`ZN7fA!t"r-!L3b2"'>`0"g.mD!QtRI!MKPC!TOXD`]apNgBiK8-]Va="*XhL@gBVW"g];'!L,:(!UBcOLBD`&!Q#cVG6<12RfS*CrrI`Q"#%(`!lkCe$cX;.!uY<I7V-WCAn?;k!Ped>;?J.RR54qL"'Yj.!TaE-$NZh$mU[%6"g.qZ!uh>ErXAsR!R"LM!V6?`!V6>k!V6?0*QB$8o`KC?'EO[(.HU]#Z3,:Q>=(IR"*XhL"g.mp!M]a!"'>`0"g.m,!ODl1"'>`0G67lX3s)\i!se7*.dgk8en%JV!TaCe!s:VX!O;fO2\Z:^G69M,`W;n<K`RD@!s.]ircJ<eSH4rn!s.]i"/5mA(B\j`!J:EB)3+g$\c[-Y"$[.o!PNOVG6<1J!s>Y-"'YeiZXEq4K*RSG@fpia!P/QkUC4+1%-&W;R;2lI!t,23!r<"C!s<<@jTB]/`apY$0%L+@'-e_]%EedG&*j;/lPQ3W/0jij(=Np!)RBHp(#oAU!Q+r'"NpnZlNaaF"*Xhc-GBM\NZ/'O,6KJJ4#eS\"*Xi/PRl&SlN-h_"*XhJ!P8De$0qVc%\"!XP6BH#"*XhQ/H,[8!M^T7)]/UNG68l*"U-I[\g@N5!!#1`!$M=B!sJ.g""sb#"%NH;!t-Ud!m^sm!JY.n"*XhL0(oA(c3"/"$Nhpm".j'3"*XhL!MBM/'*A8i'1`=[_ZuYElN`%C4V*GO"bR!Mq[j7cit%=^M\?R$!MgY<G67pL]aHIq!s8W+!t,-n"%Hi8)Zc9-"*XhLUb`&G!uh=C$NgK<!sQDM8cs8>6WaMp@12rG#.jno#jXc$!J:KL#_N/QBG1R@"bR,fo6gnN]*>SC$Hk45"k*^/",d2[&%`(I@goD5!LjFK!QtTB"g_AGBafV-$B#&Q,6N*.,6N*6,6N*>,6N*F,6N*N,m/>n!u"!9-NePprXT\N"*XhqK*q^c#*p/.%0LeV#6T/P$3PJS"%HiH!u"=*qb[k#$lQ)K!VQQb!QkG'H4Bti!P/GP!!#20!!WE'!sJ/>"oe[K!s:b,'*ECk!s:b$Sf8Lco4Sd?lOL6&X&FEV1B[L\"4IV#K)quNZNC"1&"?;s&*!uV%atHJ#f?tT)[P2%]4hDS!s=G_',pt]56H*3'+?#7,7+/['+U3>Rgtp8!PEah"J-.I'*ECk'*5QE"*Xh\!O!GTXqC@H)]K2$Sf8Lc"*P=\"*Xhd!O!.GXsV^5',(ch'-dm;HkQRF"HrkM!PAfp"J-!R'*ECkrr[HI!O!.<jtluM',(d#'-dk=HkR!J$*t&`!PAoS"J,YCpB,UA!P&:5^&o#V!ttb;',(DU'*59M'@%En!tu=V!p9Z07g!r;'*5QE)[o1T'.F"k"*XhL(_Zt+'*Om?!ttc[',(DUh#hj'!P&:5$hG#VgBs-QFTq@FP8aW$$N[gG$d/gNirm7GL'#F+"![mK!RCjl)ZdDM!O!FUefaB")]K2?,m/>n'*5QE!O!.ML(1j1',(cnRKIa9"*P=Y!Oi.EY7hQ_'V5s='+><;',VArG67u>!VdB3)Zp+q!s+f7!PSXTG69&l$]B$-%Dr45[f[V>',)#[!s8WC!tt^E',*>p!O`$'G68Kd'*?;Y'*A=;C'+KliWFB,',VA`FqY"M[f[9G',)#[jq@d!"*XhT"*XiqSc]&5!s8o3!tt^E!O`(.G68KddKM*&`WOlrN<A/A!!!!#Z2b(/G68!<!sGM()Zq$e"#B"MWr\n=irdI3(sY;JG68?@AKt7YgB/kD])eZGb8gBu%?!4b&`X:p%,1f`G67lXlN,$.RfSci'->=8!RCeDG67u.AJ97i!s8_H"!Rhk1FiL8../H5"*Xi+[fZ^#"$8"61ID2R!s+fO"%GWc"*XhLk%,KE[fZ^Pr_"aB.k;#`VZV,F!Oi.3'*A=U.0Ce&[fZ^O,7>Fk!s@Ck.fm*]"*Xh\577Md1a<))G69>t[f[NN!ui0[,9m5ulX:(j.g+6&qZF`%8ctOl$DR[gRm[[;!L!ltM[>:f,=_hH=9Yi0G69?GG"W8H[f\,_p+n3".k<Rs#6T/P.g'rN.fm*]3#Ir[BN$E3#bqmA$^6!;!il\*P6%^?WW](-,7Th;qb@[nWrpNNlN*I\3t/_/q^["s#,>lAG689>G69])1BF$K$NgEt""QkD!ukVMFTZgi$NZh$rac`FG67pK^'eKSXodkincJ4[!P/F9!J(:>!!"?0!!rW*!sJ.S!S7Etf)^mNG67pJ6NW#F!tP<A"#F<e!uhUMY6/tN!JX,G%\"C>RgdJKFUbARlQZN'.fm3k,qB)p#_N>6!s+f?!LY_OVumt@)`n-&"![i^1BFre,81/@"*Xi/1FWD2!Oi.5#K&nbRg[,BRmB+?UB15n!fKYS%Z:IJ.h2)<b9[G#!t=c'"!%Jf$Prnhir]BJP6&97!s+#r!t,3U!uh9M!s+f7)b0u<"*XhL"*XhV!TFDK!U^$W!pTmQ"7?5M"-s#"znX0@`"*XhM!AacN\17X`.gVUF.hDg[L^8WC1Bsl\!NZ?d%+>]M!s9Dk1KFh]!N@S*\H=W<4#7NN'*A9'1S//F!s(1[<WptUW@Kb\"#DG.UCRHN%eG&c\H<\,K/4/A$A2ar5s#+J$+g99dn0iA_[kc.$%kVT,mL[`#*TIb"*S6C%0LeV!s+fG5%Qf#!s'nS<Xt,l\H=?4"#CSk!tPKX4'r)6)Zp,/$C56j!s(1["*XhL^1ANP^afKflQZc<!R"mWgN@Q>"4Jb2itDI),m11L%JpOfOoon1!P&:5\H<3A)\WS[!s;#("'PeN!#6(L#ljr*"S',)k6#o1!Oi.4)r<A$1Fjsa]+!G-I0.:f"ksRJX"t*hUBAsUo)YilWrgHS%eEF*",dGc"1&#t$f_9B.gZ#UZY9Nr!tMXB$S)7e.h!uK"*Xht!Oi.IG69'?$Nm"',:`k>"!RYT.fm*]3$%u#G69?G!K.HjM_bC&"*ObO/2Xdc[f\\ohErdo.k<S6%eF@$#29Hb_Z]:RZSPenisq7Wo)YilK*(oW$/82W"/?(\#K$S3%_E+l.h/7WZY9^*!sn2r9.L%P.gu`U"*R<f+p#;+%YG+hP@GDmZN^4E*U=1T!Lj.SRhjIpNZGG?K*-`,?5M&uo+fFfo)Xse57:s(Sc]&s`WI.\!s:)1%/+6W!Oi.5[f[!g!s:=[!tPKX!KR>,.l/mj)?Y0c.fm*]$l%PKBIbS`%uUdagO042$0)s1M[6(6WWgQK_ZK]9:'KA\!o!qV!LjA$K0':L!omGgBa'DF#eLV*%0LeV.fm*]"*Xh\!J`1DG6;I[[f[fV!u!0c)`%N(K)rJ4MZn_Aq^W3_L]Oge1BI(J!NZLs"LA-(1BFre"*Xhl1NY,P!KJZ\G67qVV(6Zj.gVFA!s9Dk%Lc)>/ef'J!"&oC#QOi)"S.EM7g!r;!s+fo@0uNU$f_HG$0+<]"ksI_o*kLg6k"\S9/?_*lOW#%!L[^/G69o/!scRC!s\pP!tt^,"'>`0=9YiHG69&l.gE`j)Zp,/!s+fG"%G?s"*XhL'MAPK*KC/uf)p4!-NT,0!s7p,!f$l%"G[[aG68K7[f\Af!t-%K#N#W-!Kmra'>"kJ'*5WG"*XiW"g.s:Y%%Q9CBIZB"'>`0"*Xig!J:Kp!sSC0F%ZV%PT7C>P6'hI"*XhJ#gNV:#+kp\G67l0R3Q>H9+(h&!sJU7U'#TA!MN-e$M+V:Q9GD_!sFek#6+dL#OZ.r"*XhL'&EYs96C9"QNMF6")@u@"$[.q!L[^*G6;%O!s/,u!QP:dCB:mH"*Xi'"g.mpF)(k[!s?h[-E^p,"*XhL0:i3u!Q"l%G67l0Q36j`iW58o!s+SdY%Ii\.KPbbG67l0P6/c,!s+ej!PSYO!s+Sf"8;nA!s+f?!LY__7QVgs,JF6^!NuNg"*XiGAP3)V!s8\7!OW#R"'>`0"*Xi_hIT>5R8X2(>:TdV1BRZG!s+g""*Xi/!O;jK!s<m:!j;]MF$]o("*XhL1.q]3'#"FiU'#TA[Ujde!J:J0"j6q?#b(n]b;>5CAH@\u=p"rR!s<mC)d<?P>7;;0"*PVf!Oi/8G69'oXocWG.g&lWlX:*`1Bc/8lNE\CUC56IWrqA_"%G?W/nIZX"*XhL@=&$_%%@a5Rm@(EWsbs5%Dtd?#ce;j@g:CM]-Rf:UBZVc!s+ejRn!QrR:?="!Lj/lJcg3!")@u?"*XhL"g.m6Xt'TV1BU__"'>`0raeGYG67q(!s7il!s8X@!Ug,7!s+g2"*Xh\-VFNp"#hjH!Q>.bmfRK4@g[8X"*Xi_")A!2"*XhL[fZZW9+)[>%&3is"/?7)3s1d4[0(UTPVTZJP68As"*XhJ,`Vo],?nA3hHL)*.g%=D)#e)6en%b^)iFeBdg<VnEug/L&??_UZOmi1lN)VI#5`lQG68nUR3Oou;\K66"!bNk"SQD""*XhLm2&\CG67pJ;Zaf<9,[nN/&i#RXTNbL`>;_]G67pL#6TqfW<%k[4or4s!!2@3'`\46"S&&`QNMF6'4:nE!Oi.5[fZ^G!t-%KM[oo6lN*pi!s\?)'-dOeP6%@-4p(ll&%`"B,6>R^'+G$W!Oi.5[fZ^G"$7G&!s\pP'-dOeZN6aM_[P9,K6BE\!Ped=%0I7gVum,8!ttb;!tt]g)ZdDM^1AN&7frhoG67pd!s,S-!s8WE!tt^E)ZdDM!Oi.=G68L'[f\hs,82!s!sS[8!uj`4)ZdJO'4:ne!Oi.5G69''.fk5(!sQDM,6>R^'+G$W!Oi.5G67p\AKtXd!s9h"!s9K4,;TA2%0LeV.fm0_'4:ne!Oi.5[f[ig!tuUS"%iZ>!R1^j$jZtA'Eo$W!!!!9VuR#%G68!=!s=Sd$E!uM1G`;eNrsS.!KJr=!s8Xd$C:j="4%[&G68BD,6FbF$E!ob"*XhL'RKqc"I9>6'a&X^j'`&5HO.e)UC-$I8cmHM%\!K_b<uMd-$qET"j7=4!LWt@!K/H19*53_!LWtPG6:bGANLt96N[L`"!"a\f)p4!"#M5/!Oi/XG68d?QNI0h"+*?8`rgMfPQI-UErtM*AHR,Y!J:E*1qj$XcNA@nen&V$!l"gB.g'!K"#D`=!T+!'"%HiP,?P,P!MN^r$/5RB[QXu7@g1Tl!u0m/"ib+h9*(pmK6%-!joM(T"*XhiV?)l,-^H+\`rgMf!LY/<G68cdG6:891BY)g$NgEtdK=[q>8cH%&q^Y2!s+fGSn36fG67pO!iAs"!UToP"*XigCBFa<WA=VY)_3]F"#C%&#584DpB,UA637)jG67qO!J;0j^&e0H"*Xhf"*XhhN\^^.!s::Z#4DY<L1LC<R54pM!ttb;!W<+E>=&@R"*XhL'QX;4!s7%2"h+SX"NG"7@0>ft%,1ii"7nfO8kT2;!p]s+%%BX0P9hFu;[LnV1BRZG!s+fo!s)%F"*XhLCBFd-[fZ^7"%+jF.n]oR!g[D%rafRAG67pJFomX*"ePg["*Xi/K6%+WecDcO"*XhKTdp28RfeiT4q"Co%?gt0!mYA("*XhL!LZkd^&oS^"&f:&"O@0o)ZcN4/.n0M\H;p9.jGE&'*A9'!s+fG"*XhT[fZZ59+rNN!ug$-hZJ')"*QI$[fZYh!s+;\M`<2h!s+;\]*!\!I0.Rp#.k/ilSAd8$em0?#f?\C"eu0hq[%mMRgRUQK*m53=p`pg!K.EaF(l&8[f[/!3rt6?M`<#K3rt6?!K.&''!>e5^]q+IZPAZ)@L1^+"oAI]!M]k2#b)7?K6d^]K+#"*qZ3u<P7#bNK)qkQM\Ld^)"U`/'T3QUP99B?"*Xh`R3Mig"#C#["GHr%q?(pD!J=#I"!Ofh!m1Uh"%HiPh#hj'.MPMXG69"sHNKoDL/e8,"*XhcCBF[-G67pL!sF;[!K-uf$n8>0!K-u:#(pS>"+q,BP6J"81CBTS%^Q<(!NH:W#P/.Pj%^'<MZKj[Wr\[tM[[3*%EhoW%a+m2CBghRMZL9h)QkjsMZJ_E"*XhJR8X3N"![mK"S)Y=#.A)9"*XhLTmHgoircmo4q@H"%-%VJrac+_!K.$h!s5W:HV4Cq"$[.qQ=V9C[fZ^81E/sf)Zp,/XTNbLPQm-L3sDVbK`cN$AH@Dc!s8bq!K-uf-NT,-!eN&Mr<%6G!LY/5G69W',6FkI9*53_%fq\8"*XhL"*XhV",[Fp!U9a:4p:tAM?1:8!!8\m'EA+5"S&;gcNA@n"*XhK[fZZ?jo[C?1G_!21BVe&1BFre3$sY1FsAe!G69W'[fZj;hCCA_1G_!?#d\1p$H!%ZWt!O+1B`mG"7$$[!NHF[%C6Jlqb@<YgBa8VUB-hmK*ARk%?jrtB`l7/"hP';1BFre$l+dYFu(p11&`s2"$6T9`]"!D1CI:gjteqP!Oi.bG68L?1BG5m0!55O!uWmN[Ugrk%#tE+mR%(-,9mUJq`5Pjq\QRD&<giC%FYBR#4hkf#eM/,%,1fB)Y4Koq\.]tD%iZX#b)j0X!7o1irlD'(R'%a578.2G67pL[f[u['a$5m"!]TV]+"jd#,>Z8Sc]S2,6Jkc"!X%B(8bXn"*XhLL1N_=!Aaf][fZ^71E/CV",d2i%+>N8#Knn7!JglrX#gC;UB.Fu!tWQa!TaE-('"mP"tg6,!!!W?!!rW*!sJ2,Q<+043s.#^""Y^p/.q:X*8Uc""%*/A"m5u3#EEA2Q=VQKR6q&Z1E-Ds!s;#(!m^sm)ZcN4/0s?['=IuF,7=T)!u0$l'3GF@"*Xht'OqI<0"q_>mfRb9"*Q0t"*Xi7R555[6PBP&$NgEt_Z?H(b6ZPu#JNA2G688CL',a(0*.:A"*Xi_PQAKj3sG'RLBD`&PS3ZsUBmau"*XhJWC$pZCGS<Y!s.7i8cs8>'3GF@=9YjKTkeugdg>mPhEFj@!t<'W1D^.;"%,F]CH;QAV?u,o"*XhbASVV8!s8_X#M0'%Q=U)L!K.$^!un[[en"lGG67pJ!stS%$NgKHCBFZ'2$Kj)EW^LfK0fb1G67pJdf[nu$F=.O6$!7:"QMi_P77%T6j^I8Rk##E"2cDq^&nYQ"*4PF#j2;6"O:Ro!Oi.5G69'?Rg->(+Kd'mG68#P.g*fo)Zp,/Y6/tN6X;JR"*Xi7\H;kq"#EjV!p9Z0LBD`&")@uE7V+@X?=dmS"*XhLK4=r4^&a2o"*Xi"[fZf;""Q_>!hTR="28>Fp17G1#Hn41.g&F;6N[@WLBD`&;A<UB"*Xir!J:TC!sH&D!s+fW"*XhTTecl@%)YF5^-2tk!tXDq!n%0pf)^m^G67pO!s7on!M]\)3#\YM!M][j$JT5M$bH\&_ZQZ^1CB<V&#0NM!NHF3$-Ngj]1r]kK*(':ZN6O*$OaQQUB]IVBb-[6!kSrSNrsS."*XhJK4>)RIK@"\rr[HIK1dj#CBFY>G67pL\H=Je4"D6N!s/+,-NePpK0fX;G67pJCBEc'!sdt"eH:!tPQo,/3s"FD8cs8>!s+fW"*Xhd/`m/C]-AO/%$PuU"LB*6qZNZZ!Ya<!(rIBc!OE?L%FYjB!N-t(*U<up!OrTF%.b.]!MC3l%Jppa[0(UTT`Lnj"k+[s<^$]YG68!.!s/&s91&`hk%+RG!K.$]!s5?2hIQ_OG67pKCB=86!s<FP"/Q*D!LWu#1a@>L!s,/!!V->:PnX7g"!F`L"2=q^/nG'9"*XhL[fZ\u1BF6OVC)D>G68:0Rfi3`".q=LG68f0UBJO<#_lmk!LZ:WG68K\!s/&s.k<+`"0)B^"*XhLR4A@#"%*.k"/5mAWWRGIN>,k)"!NC"CI/,I"8ru_`<1;d!KKML!s8Vt!O;fO633*6"*XhL"g.p<4#7OP!t,$=\c[-Y]6kP"UDB%+!s+ej@1RuX$*+9"j$<^HqZiT#&)0\W6j]?(ZSMZ`#+HnL!OE!bEruH2aochi-NSi$"gnuWeH:!t!J=kc#2TL]V#toD"*XhMR;2i*F"7=n6N[@W!s+g:!s*0n!LYG?G6;U_[05"^!J=#I!J>.i0>7M<ncO(<!Oi.3R<pH*""OHS"H!;*90rgQ"*XhL!Lj1VL'!Mn"*Xhg!Lj5"[K5q5"*XhLrX/mh"Ts>X!U9a:\ip.L!fA<*!!!(k!#P\9!sJ.W"!7Vh.k_!K!J^]9"*XhLSc]%T)Zq#[!N,sY"*XhL,</.%,R(mqX!8.uRj1K.!t;dB#h'-M,7>83)_3m;56H*3.jH\l7Oo<#.fk\U!uWU>!uWTk!J`0-G68H[7KJPP.ha]u.l.3e.k;#t.oung"*Xht,<//%,R(mqM^&Vqj!.+r!tN3U$H!%J,6=bo.k_8T,;:Vu"*Xht7V+(b"*XhL=;(^m$%j8q+p3#k"I<UL"*XhL!!!%b#QOi)"S0_9NrsS.!LY_FANLP-!s8X[$eGK)#cBFnG68EE.g)sW"!*tE(li/h"*XhL#eg?.,@b4CisND3I0R:e$I]O?X"t1UisFHGP6%ZkWsb[)"4L!J%tan@%D)Y1%eC*u@h6I\o4\:'L'd/U91q5[k6#o1!Oi.<ANLPE!s:4MX+(4q$MthEAQ&YoXoei^9*89"QNMF6")@u@"*XhLR556.!t,23!lkCef)p4!!J=kb"l9CFLBD`&"*XhMPTC*kHOAp:NrsS."*XhT0STl-$L\"["*Xi/G68,;;ZaE1)Zp,/#6&0q"*XhLK0'C+mK'3d"*XhKR4AE$!s8W+!P\_\.+Vs&=9Yi0ANNfm!s8Z!!NuTLrr[HIPQeJt3rtrSVZV,FhIUa496UI>*Spm.!KR8G"*Xi/@0PCH$I]C#$)9dB"/?C=UBQiR6jg7/ZO73=!p_-7G680+!ske,)[c\W0A^8E!MO!*"7l\s/j9^(ASVXJG67pgk5g/:"(OXuM?A&)PQ?dG3ru>^T*'9>PR+Du3s1NE2$8%)&[!K[G67lbCBJJW[fZ^7!uk_N,AR=hY6/tN=9[gjR7eJ$9,ds6XoebD9*89"-I-1$VI`s6ARbfWf)l8t"&hhs[f^gV)dQ)="*Xi'R:?E`@iGLN3s,R&"PsS%bl`.l"'@/W"*Xhd!mUkf"ePg["*Xio!KJ+3!s8dh")7p^!s8X@!Ug,7/uE2A!LY_GG683T@fj%?ScSR""*Xi'ANL"o1BR[G)]Jgkk6#o11C>'("*XhtR7dVHb8UNa"5@5h5uS-V_ZfX9P@I2n6j07mP;<[>%a-.*7fs.RR2Z6$"%r^sNY_eA[/lLDG69o.3ru/[!s=Qp[0(UT"*XhK7OnP7"g.q04#6t@!s-\Y#bGTp"*XhLANKt$!s8Ve!jr,S"'>`0)dQ*0"*Xi'!eg]M!s;1_!Smj%"%u,d!s+f/!KJ*l!s8VN!j)QK)ZdDM@0l`D%&43*#/`__%Ef9GUC)oO6jB\$#0RZIEsI=D!s+f_!LZk*G69W'$I`_lis(-ElTm<6M[[3"!W,J"#a5IF$Np8oo-FOG)\1=#""Q/7)[c\W!o@KM"*XhLSc]#FXof=<)Zs1G%ut3G"*XhL!VZZ$CL[CNaochi!KJ*#!s8V!"gnGV!L,C+"$6V0!W<+EqdBN+6#0C%%tb2[P=c)?irZh$#bsco,mE$B%,1fX!s9EV!s+fG=9Yi@AQ)5(!s8Sd"RQ;8SH4s-G6<0n)Zf=.!WN1\"*XhL\H<#+!uhUK",-i$!p)1!G68!1c3At).g%=I#b,U>)nQp`_[l?SX:Kpnb6=@9"$[/$;aMc4"*XhL.[C876R*fa"2b/5%dOA#j!)K,3"jdF[f]i=L)XV'@q,oZ@fpln@fa%@"*Xhl!L+p*"+(0a!qcY>!L+PK"$6Rq#.4PW)?H'd"*Xi/R2Z1T"&f:&"MFn]""%S@[0(UTmU]#mAQ&[7>6>\u!s/+,91oGO^1C4FANKuMG67qB"pE0Q!hq+I!P0UAzs+p^f"*XhM!Ll@KN[<!c"*XhO#dY&FgB.JER0^D,_\3+Q/djTDZN7i\#_O'%ZNC5rR0\]V#eL0>NrsS.2Z]ZpUB8.;3s!"qAHA9A!s8Xs,hE-B$TA*]!M]hDCGQ")L1LCTG67pNRm"4_616Q0G68l"Rl.AO)ik[6G68&0P9YhbhZ8`CG67qB[R0urcN07]!sl4JAB+dr!LX1V#FfK2"jRK7#E)sl"*XhL#bs8\])r)%R0]i!#f?`F!KIG<!s8bR#i>`.k6#o1AHA8'G67qbK*9d.NXIcLT`LW/_ZnQj4pKI?!S[_=T*'9>2Z_*-b6<n61BG/i!Lj,%!s?8KY6/tNR0^,p"4I>Q!s-+<G68,Wb6=L?Xp[/o"*7ZM#h'(&b6%d@R0_OQ"5<nYcNA@n'F9=<!fe`(f)p4!!L!UbqZ@&o$EISB#3,mQgBXcF8dN<;"mZ]JUI56ko*4dg$+hJcP61p9!s\>t$TA:e"_Il1#5\Vr$TA:eo*&_a!s\W,7-=Yr!L,=1#ceoB*<UKfmUZEg"8`0$ir]=X"*XhL#eMD7gB.JEEXecE$-NUd!Pno^#eLAc!ODp0%YG.Y!KdkU$c<:?!ON'+$el)BP7@noWt*#L!s+eq#eLAS".flZf)p4!2ZoNc!LjQ,!s7=j^B8Z^1'*jl2"iNqcNA@n-4#M`#fAFKSgF`$WsHTc)<N7OG68,gRg&fo:?OA5G68lBUGdl0*0t.@AHA8&!s9+#1:I@0K)q/<"H*?bP:d5%jpO*N"*XhN!LlCT(RG/TG698e+CKs,])r(g"*XhO&,lrl&H;cqG67l8"(q904nf&&UGi:en0Him!s+,X!Lj2/!s;k@@E/IoVC)D6"'Vl3RlUXq0E3d.G68BDRo8DOcN/Y!"#T^T$h"1A^1@S.2$3p`!s8g]'pf#HX#C<RUBQAW#HKch#b)!P#bqE]#bqZpV?a.\"*XhJ"3V;V"g/4l$TA1:"5=!^"g/4liWFB,PS_UIRleXk"*XhJCBHTk!Lj/n!sJ=/!O;dYG6:KbUF-!C!s;!p-=m4I"*XhL#eM@K"g/4lL1LY.#g3;Q""`;?pB,UA63N'7!s8hH0:)cb!LX4OP6K\C#KC<\!LElj#HJ-"$TA?d1a<1dK*[A;",:@m"*XhLG69)YRqBD;L'opC]`af8"H+c2Y%7X'G67pOlVjDX!s+eq#kJ,Pir]=MlUM$_#kJ-((<-_@pB,UAR0U&a#4hot!LX2)_ZbYpXp[/n2[@M0,6d3;#I=LhfEN\b]*GYC!s;!t$TA=.!Lj7q!tEOepB,UAPRF'YZSU26"*XhQ#eLG)dfTW=!PSX<!slL@!jVoP.GeW/AHMH*HNP^O!upZ>!Or<f&"=&m_dFLK@i)`n%"eSP)uB`<ZQ%p\Glm:Q')N9qX(r(>!t+?88bW=2eg:Z\M[73/(VV4%#`Au+_[VnY-4#M8#fAI,hZJ')R0\EZ"ks+[!LX4O!seE"#`A_qR0\uY#NGme$TA?\1a<1d!sjM]2n&m5!LX1NP6UU\!s+ep#FbdY$180[#E)sl"*XhL!LlfM!s/C4LBD`&(C82l!s9:1@YY&0!L*_A#hqB&LBD`&MdQW##E&Zho)f#]R0So[RpuO$NXIcNMdQVlG67pPo2)%]Xp[/i]`Rd.!n/q+?=a/,"*XhL!R!p(!O`@p!PJNWdfIWJQ4#VP]`HR_!Rj+2VZV,FR0W='#MT=]!LX2i.0C4c!s8f"#IaeZ_Z>r'#ce%5_^N5G-4#M8#f@CkNrsS.-O?1W%AsEMQNMF62[&_HqZX,1Xp[/k2[+g;MZp6kXp[/lAHA8(UB:l&!s,2$G68#4"&RkW-_CKb^B8Z^ZX<k<!Lj/r!uHu/^B8Z^AHA90!s9FD9E,*<$TA?D#`Akh"g/4lSn/1k#b(oN!t9oqc=I9VG67pJRg6D)#QA98"*XhL#dZ.E#dXQ2$q:NO#bq[#T+hR+!u.mE%aP6$h#hj''F="/"*Q]&9\0AjMaCG$G67pQ!t*of#)*/'!LX7X!sldH!ssTfhZJ')-j,Yj#La*>!N6pS(qU7CK/aF+is)Oh%Z:Ss!Lj4M;We(5G695T"&d/A!sd:F!MKbQ!i$:$7Qq?`?ipkE!s8eO7*bsZ!s+,^#29@2ir]BQXp[/m2[8RORg#r&"m0@s"*XhL"M5hT>6=noSn/&B7friI_ZL%RXp[/k2[%;-Rg#r&"#a]kf)p4!!=5`4#b(nuUB:T!#HKch"*XibL)<1j#K$WE[UfK/G67q!fLPB4!s+,XG68-2M^ZmRm/`4QG67pK!sA)r0&HbTo`KC?R0U&(#4hot!LX2)_ZA3gQ4#VVZX<k9G67pPWu%B1!s+eq!PSXT!skq0*8^jB!LX5"_ZJQp#4#\'5mY)4#NH-^_b(B-P6Rci$Bmje$ekrF]*djMZUY*,G67pQZRj-!#I\1LR0_OL"k*PS!LX5RlNkZ9!s+eq#kJ>N"m-1OgB08W"*XhQ#I>lJo)f#]R0U>.!L!Td$TA=.?ipRe!s8e7(U!pbc=I9f#hoFd])r)%R0_gY#ce%.#hqiO"*XhLCBFXaG67pLRhu),@fpuX`ao1?G67pNK2TGdT)jQM!s7mB8uDc8en"lOG67pNX!Y:X!s+elZRl7m]-EmL^'ck%"*XhO#I=fQo)f#]R0U>.!Q,!?$TA=.G67m6!tp@k!s8X@(A@oT!LX2QlNc/H!s+ep#P/#W!t'co#NK1oR0VaS#MT=]!LX2Yo)jUI'E2PJ"*XhL#Fdj-'>=i5#E)slAHA8&!s8bi&si]E!L,6l#dYJ:T*'9>9*_ps!s8gm#h&g@#h'(&!WN1QG68$*XpMcD`;u2H!s+kq/@P_*P61jg"*XhQ#h)JngB.JER0_OQ"ks+[!LX5R!sldH;P+&8!LX/hK*LoL!s+ep#E&Y9""K%:#5_d1AHA8&!s8f%,MrTI!LX/hK*LoL!s+ep#E&Vh!TjbK#5_d1"*XhL#a6A!#a5:g#b)*h$BkM#$*+BE#HIm1!J:EMRh"1!W<e[qRg>2YV$N7jP9u"b"*XhQ#_On9MZX&NXp[/o2[GTN!sPh8+O:.6h\QR9G67qHK2DRM!mY?_R0\]Q"S2]r!LX4W!sbk/:;6mT!KRMU#b)*p#a7a\2[GlT"bm8_WWRGIGmE@1!m;5Z]3>A_Xp[/o2[I;)Rg#r&17i%X"*XhL#cf3-D?m4$!KRM]#bq[+$TA?lG68)qb6Y9R!s+eqG68-*"!cD"!se]PhIQ_WG67pKK1V[;!s+eq#`ArBK*).BK.-m'!Lj/s!sYW6VZV,F"*Xi.#(mrRlN70`"*XhN(@F-M<PJR!G67l8Rj+I,Nrc*Y"!!=224"Dh!J:EB09uX*LBD`&^BfH1^'Ko'AI,%7K*)7BWr]s@!s-+A1Y2_Q!J:EB%IQHa[0(UTR0Va\Rf``n"86:,"*XhL!Llm25fWnXG68&0#h)9Gao_[""*XhU#`D6_#H\$(G68JD]0"mPMZLKs!sl48!qHG;h\6*\!t;U]#.4PW[UfSo!Lj0>!sHVTk6#o12[GU3")\@E9tpdSY;-C\!sbD$'W2%WV\B0$""<jI&>oVS!LX2Yo*="P!s+ep.0B[ARf`o]"/]W1"*XhL!LliF!s-DQrr[HIZRl8R!tP#+*rc=d!L+Ub!Lkg1Y6/tNAHA8+!s8V='o)m8!LX5bqZN)b!s+eq$%iMY#a5:g#hoX6$&\i$G68-2SN*ML#a7RX"*XhLG68,A"&$rB4eDh#!LX2aqZkjX!s+ep.0BX8o)f6hXp[/nAHA8(G67poRmc]I!S1f_"*XhL*h,6H"T&4U#-J]iX)\6*"*XhQG695U"!aE?#a5;$2[GlT,6d3;#_N49`rgMf4:$Q[8]M+C^B8Z^NX1gT!sakfcNA@nR0TcN#4hot!LX2!]*A-7p'WeaX'c#7G67pPRlKR5#0pc\"*XhL#`AqY_[Y0D-4#M8#f@.ljsC@l!sldc#1!Bqq[*Q!qZh`Xc3lQ82[=s:#4kRtK*M2[R0Ms^#4hot!JUW:Rg/Hd#JOaM"*XhL#(nps)7'@2!<]BL"/>r#WriBj2Zp)_Wtk=9UB/%1!s>S+'#t)u!LX2!]*@j/!s+ep2[@6A!s61E!sc/?NrsS.2[JG>!R:u*gG]E(o)u3%#hq9D#l=YrV?kp8-4'JL#ic&RcNA@n"*XhY#_O#XMZX!Jq^DUOG67pPq[fA%h\IRF"*Xi80]"4]&>oPnG67l8X#S]51BG/p#dXf;"ni<_$TA@'G67s0mL\pkh#W`N!sl4?51]m\!L*`D!Ll'HNrsS.K)qGlN^*OE"*XhOG68BURg[XHhZ8?1!sb,8.G"ZG!J:EB0=D(]rr[HI"*l+N$TBS'2_tZ8!s7<e5fWtN$TA.I!p^#m"g/4lL1LCTG67pLRkD_`L'opC]`afA"Ht>:pB,UA-4#MW#f@I]Q6llqP6f&4.aB@HG68,grrKS2#eNDW"*XhL#hq_m!sFp$mUZ[a#jVQp^B6r:#hquu!PM\>2e-&BCB^jK"g/4lXp[10"*XhNG695-Ri)/-`rUenG68TrRnL3mk5g29""V@o/'e<A7V)jp9/4`pRf`qSVZDDN!sY&C%aP6$#_OQ."*XhL#a5Xj_^Y"#-4#M8#f@7OjsC@lM[73/'TOLGG68,gK-uufirPtpP6KDD!s+ep#FbqhlN70U2[?)Z!s4br!sb#trac,"G67pMo-3W*--g''2ZijYK*ACcXp[/j"*XhN#bs2:'9*$Q"*XhL!fe7e1tMbmG67l8M^-7E)Wi@P#eLA[_ZKq-AI+b2_ZL(^!s+eqG67p,K-&>@!s+ep#E&fXZNC5r2[>NJ!sF>d!saHdmUZEgG67pOgB!QAc3lQ5"*XhJ?iqS0Rf`o%"R]h%"*XhL#5\Xro)f#]R0S?K"lf[c$TA<K?ir!h!s8c)$+^4_%$P*%#Q"qAlN?058dg7\]*6Y.!jb9'"G6s6b6sL[R0\EN!QtQG$TA?LG68#ORgu=uk5g29!s802/(XlI!N#me"+CE_%B9MS!LX52!s@!S_ZKqR"*XhQ"+WW)dfTW*AHA8*!s8Rq6N7.3!LX5RlNMnC!s+eq#kJ)/!t(o:QNMF6K)qGQL)/AA"*XhOGlcZ4!TQ6D"g/4l$TA+PG68#ORm#("6LPThG68BTZN@T<!s+ep#J133K*).B2[@5$!sd*Z!sc/?g&lO$"*XhU!Lj=Rjq[%n"*XhM#b*r;!s8I5Q=U?.G67pMK0/5u!s+ep#E&fXqZ?ke2[>NI!sHUO!saHdc=I$GG67pJ!s+Yh)YX>Xf+\7T!sQCk,``%O!LX2QMZi&B#O<31"cF@t#O;DO#O;W\#O;E*G68h^ZQY)+!s+ep#J133WriBj2[@5$!s.6d!sc/?Jcg3!2Z]Z^Ws,X6Xp[/hAHA8(!s:0Q"l09)QN<=7!s+lV"dK16Q=U)dG67pYRgGekY5s7V!uH\W/,'-i!J:EB#2UX*bl`.l'F9<m"QgH6`<1;dL'#^:"N(<BY%7X'G67pPdmLSH#kJl=o*e*3o*FpnK)rXk!smom&%Vje!LX2iK*U-5!s+eq.0BdLqZ@*#!s+ep#_NB:dfTW=q^DUK!Lj/r!sd[oaochi2Zg#eZN[K>Xp[/iAHA8(G67qBRlRq[2ZFHlG68u-RhLqe')*(@G68)AlPeX_!s+ep#P/2TZNC5rlR;o:!Lj/r!schWmfRb9!L!UJdfTm!edFDBL'#-q#hoF^f)p4!"*XhY#Q#j/gB.JER0\EM"%*.k!se]P!LX2iK*U-5!s+eq"*XiW!L"7U"g/4lSn.qlG67pK!tN?R&X!6?!LX1^UBZVY*7e[+P@+IpG67pP]b'W7#`D"_"*XhL!RMUYo)f#JAHA8'!s8UZ0:)cbL*-cFK*_?1!s+er$&\i-b6%d5K1?"L!i#i(K*_>]"*XhR!fIeS!sFp$!Or2p"k*n7!O2]i_Zd1N$BlbA!h0Ir"g/4l$TA-^G68#OqZDu`"TDs<R0eKJ!eURU!LX7P!sn2p&Cgl,!OrGg!eUaTgB"Q`gBE<;&#1EX$%iB@lNEM#AI//=!s8_X']K4=cNA@nL'!_X#-.h,L1LCTG67pQVB"b$`;u2;!sl46X"jd$!s+eq#dX]h#_i^G!LX5*UB90PWr]m>!sldL#eL,QWso.EG67pQRj?Sf"jUZ["*XhL#l>.,!s@[sl2u54PRmI&Rh2k+"*XhJ!Ll6m#J'qgG68o#Rhk`#0"*,.G6823K-AhKXp[/oAI+1t!s8e:(Q&<=f+\7T!u\Ni,ejG*!LX2iK*U-5!s+eq.0BV:qZ@*#!s+ep#_NB:WriBjq^DUKG67pPZRjE)Xp[/j\-'>HZNS_XYm:.5"g/46RjA?H_[*jX!s;!pm/qP7L&pcK"k*PS!s+-a!Lj8I!s>-+[f^gV2[A(YRg#r&$+=CG"*XhL"d:n.,8[+K!KIDS$KDcrmfRb9!L,b`!Lk_1NrsS.2[Glr"Ki!1!N??g#b)*`X#C<RP6_'lP6%WgRg>Jh#HKch#a5MmP6dY""*XhQ!iQ.-ZNC5_AHA8)!s:<e)34lD$TA=N#O;Pro)f(aXp[/nAI&)9!s8eB,khCben#*`#NGme"!cr>[Uf^0G67pZRk^63cN0mD"!,)i$aKkYSn.qlG67pNZQA!+!k)YGR0^D,"5<nY!LX52G69&l[L_g/Y5sk:!s+lK(Y&V3$TA<K!Lj7q!s=j#U'#TA2Z`4^!s,P\+f>Ed#Q%m2"*XhL"M4d$"eH)\!PJWJ!sGq\&bQ6M!MKaN"60XP!K7&s!L!kcP9gR2Rg=oU"#a]kY6/tN")@u`R0^\4#eL0>!LX5:!sjee29,fC!L+h+!Lk^6m/qP7R0NNl#4hot!LX1FMZ]FNSdRI^qd9L0#5\K,"g/4l^B8Z^'F4Lj+bh2=K`cN$")@uPAI+1r#a5?[#K@-1$TA?\#b)";jp7G82[H04#Q=t/X#C<bUBR4oWr\7eWsGI+#HKch#bqQp#cdueG68,GM]/u*!s+ep#EoA`ir]=M2[>fR!sJ<*(p=$c$TA?\#bqR+"g/4l$TA?l#dX];"!rt=q?(pDAI//<K*)ObXp[/p2[PBE!s>\6.gYG@$TA@_#l=k0"g/4lgB#)/#hpj8''0.S"*XhL#h&t*Y6L"7"*XhZ#eLk(!sFp$#fAVk#g3L3!s;#(/C+EBM[BT>ZNQHp!s+el!Lj4E!s\a9WWRGI"*85i!OrEqgB.J2!P8F>$Ng[h#hoH&!LX5J!s6@B)ug"a$TA*m]`GHW!M_^WNb&6\G67pL!sRK_*j5Zi!J:EB!nJ!VK`cN$R0W<n#MT=]!LX2i!s73Z!seEH_?4uaR0W$d#MT=]!LX2a!s5e2!se-@^B8Z^PS(&!!Lm'iFTZgi$TA.A!Lj/!!s.7imfRb92ZgT+_[$/KXp[/i2Zh/+dfll^Xp[/i2Zh_;!sPh8)6*d_#NH0oAHA8&!s8\o0:r>j!L*eC!Ljk1cNA@n2[%;3gB#;%!s,2#!h]\Fir]=:2[&FL!sPh8%b1Z*V_S:B!t;%W.c1>P$TA=V!Lj7q!s>];U'#TAPV;/#ZN7fA"*XhQ!LjdgXtQD&"*XhZ!Lj,\&@V[mG688^K+-01!UaM)AI+1r#a5?[!schWRKIa9"*Xhb#E'(go)f#]R0So[RmR8Y?4/[sN<=A,R0Tc%#4hot!LX2!])o#8L'opF"*XhP#Q$!cgB.JER0\EM!p]ph#Q#qPR0WTk#MT=]Z3,:QPU=BjZQ.s*"*XhQ#g4=IgBc78R0^\9#g3;N%V5[1"*XhL?iq"%Rf`o%)V/I#"*XhL!g=(N!j2nirac,"G67pK]-jcarX1Xj0aO<Q#dXfK^B8Z^K)qGqp(PII"*XhKG68;KRg6\1^B(24!tYAM$,Qdg!LX1^UB^;l!s+ep#HJ'("/ZGb#Ff*'2[>fSUBRe.Xp[/nAHA8(!s9Bp$).NGhIQkKG67q'K*._J!s+eq!QYM8MZX!7K1?"L#P/$'K*).B"*XhQ#HJ72o)f#]R0U&&!kSO8$TA=&?ipk`WriU-jpO*Q]a(ST#FddUc=I$GG67pNi!PnT!s+,X!LjA,!s,91g&lO$K*[)4NWZBa"*XhK"I:,%$&&DEG68,'p*f)+Y5sk9!s+l5)mTQip'WfhAHA8$!s8Sd"R6)5#D6Cd"*XhL#id>bdfTW=!PSX<!smoh'9**<!L,#+!Lj\YT*'9>R0\Eb"ks+[!LX4OP6^CU!s+eqG68*A"!?>$",-i$!LX2aqZkjX!s+ep.0B^r!s8f"#P.t[=U4O##Q=btY6/tN2[GTS"Ki!1cNA@nGmF3S#_O?(gB.JER0\]U!Rh,OiWFB,'EO[E!qmPlV#toD!JYP)ZN[B39*9GC!Mfn:L]tBm!s+,XG68#ldg!8`"I<U)"*XhL",d_E-a!h9"*k!42ZoOr!sPh8#e^=aZ3,:Q2Z\O8MZKCW[Q?DKAHA87!s8RY#J("]!J:EB$FUW*LBD`&Y6b"9c3VSoW<iAMK*_>T(^U!A"P*k%Y6/tN!P8F:dfTln!s,2'#f?qk)79QbhBrU+"")&$'q,5KQ=U@!G67pL/D_QQ#k\4_G68-*)^XqT#eL,Q@0Mi.%BB^1lTkf?lO;e]"M78,#eL;)]+"!n,lt%P%^QCm!LX4_!sldH,0p@8!J^r5!s7il'(l?N!J:EB(PVse`<1;d2[?)a!s,h<!sb#t!LX1V!s\?!([;*H!LX1NP6UU\!s+ep#FbeL!lbU,#E)sl"*XhL"G7HXP6?dN2[#$AP6L(V/djT@U'#TA!M0B&2\Q9$)[GL5!J:K"o`KC?R0^DL"5<nY!LX52)[3PM#eL,Q"*Xh\#5]<o!p0kL$TA<C#4jUAK*M2[2[9-aQ33-T#4i!$G68'Hj!FF%Q4#VQAHA8&!s8bi$+C"\XV:f*!s7$T+--MJ!J:[D("Nqu`rgMf"*Xhc#_O1`!sY?.M?A&)2["a<MZp6kXp[/k2[#<JRg#r&"eK9+"*XhL#NHHSir]=M(^5g#(tJrX!KRDB#O;W\!P\m*(tJrX#NI68"*XhL)N"sZ!smXJk6#o12[IS3dfll^"NG!Y"*XhL!lGS4Rr\[W!UaM""*XhLG68*5K-mc(!s+ep#E&fXRf`\ZAI"D%!s:?>#a,:67V)jp9,jT-!s8ge"N:Ie"%EIC2[.q<iruRn!s;!rL1LCTG67pNar@Gb#kKb^G68-:itCGUjT1AIG67p[dg>+<#-MMCV$)DQgC)R5(^Sk%"P*k%dK=[q2[#T^UBALDh?u7F2[$0"ZN[K>Xp[/k"*XhN#ce5tRf`\Z!PSX;!skq0$Jtr0,5,Sp2Z\O5MZp6kXp[/h"*XhN.0CTrRf`oU#/4XL"*XhL!rF(S!K.&*$TA0?!Lj;%!s5?2eH:!t-4#MS#fA-`MdZnWo+('n#-2PC!i$%='_VQc#`B#LlODTrX:;cFK*9?u-4$XR#f@UASgF`D!sldg"hb"^$TA.Y!qQJZlSART"*XhK!LkG7eetq2"*XhK#Q#^Yq^)\0.fm<g!Lj>c!s=9h[f^gV=U4O5"bm/_c<1DDlN*j`!s+ep!Lj>c!s@[sq?(pD'EO[9')!=<h#hj'PQeK7Rh)+l"*XhJ#E')_(QJk^!LX1VRg/Hd!s+epG67lhRg8clLB3#."#P`7#IaeZ"%ER&2[I"tRg#r&"&<D5QNMF6K)qGXSdN45"*XhX!P8iFb7N->LBs(H)UAKdSHF'<R0SWj"JZ&"$TA<S?ipc(K*)@2!s+ep#E&fXgB.JE2[>NK!uR%+!saHd$TA<CG68#O-kE]fgB.J2"*XhP#`BJ+P649c[L5#"2[GlX#PJD'rr[HIK)qGXNYLIR"*XhJG68l1RhMe(-MeDW"*Xij#5]#,#1a/@$TA<C#4i#\K*M2["*XhP#h'[K!s5'*_b1:.#b(o%K*).B2[H/a!sPh8!sk)uWWRGI'EO[/(@EK+hZJ')MdQVq#E&Zho)f#]R0So["+p[Vo`KC?")@uS"*XhL!LjVmV?;tq"*Xh`!Lk%6Op74""*XhV!q$5iRm-q<"*XhJ#a5O\P61mfrW/i$Rg>2q"%Hi-Mb=2^!Lj/s7OA!ImfRb9PQLOjRhb2h"*XhJ?ipS4])r;u"l!Gl#NH9ZMZSMs8d(Ul%>,"ogI)0sis4<L"lgm4#O;E^ir]=Mj!b'6#NGmkgB.JER0W$_!eURU#NI682[A@F!sPh8*VBMYjTB]/K)qGV[MQCR"*Xhb!NQdV0[;a=$TA*m!P8L&"g/4l$TA+(!Lj7q!sbu?iWFB,AHA8%!s8]"'S6F2Z3,:Q"*Xhd#I=l6o)f#]R0U>."02M)$TA=.G68TR^'Ws)VZE#&!s+kr+IrUYpCmXt""VA#,J=2'<b2<$U^#!E#/^NDiWFB,2[J.BiruRnXp[/oAI.T*!s8b)&?Q%Y!LX29dfe\5!s+ep.0Ba3b6&!mXp[/n2[@e8!sPh8+j'n2M?A&)R0Un_!M]_t!LX2AgB!K?!s+epG68)fit7ga!s+eq^&nJd#ic!fSHF'<"#M5MG68-Bj!=!oh?u7CAHA8*!s:6k"O[Br^*`rN"!"U"$gIh<!L*`L!Lj57VZV,F67%d3!s8ge'qGGNMa@dIG67pQis"lR!s+eq#jVbsqZ?kegH#EA!Lk#6':JrSG67p7""9E:#FYa=4#[2(G68?;&1c`BdfTW*AHA8&!s8bi.[:*[!LX4WRg-J,!s+eq.0Bj.P62)S!s+eqG67o!o*4af)Zt?d$TA+`!eUWa!S.W;Jcg3!2[G$aMZp6kXp[/o2[GTN!sPh8(!cu+!LX1nZNg"'!s+ep#J1#s#3H:P#HM572[?AcRg#r&".j')"*XhL!LjpmmMq3#"*XhV!Lk9b!s.7iV#toDL&o(=#bqJ&UB.t/#_N3bUB:ObAHA8+!s8\?#E8h0$TA0G!Lj7q!s4d"eH:!t'EO[J"!ND;,L$=7!L*\p!Lj_H^B8Z^AHA87!s8^m"f_ZK!s+-Q#,;Bl"muaW!Mfq+]*>;<Xp[/m"*XhNG68#cq[L4@Z2oR_!tUtI%ug[8!J:EB+bhN/[0(UT'EO[?''95[dK=[q"*Xh^"Qfg"-Fs5BG67l8RiIk!$N=TBAI*njMZY<'!s+eqG68,'[LU7Yg&[EU!s+ko+//j]rac@f#`AchP649cp'Web"*XhO1<'R<$c`:4G67l8WstBtVCOS.AHA8L!s8^m)qkC<!L,7G!Lk@?k6#o1'EO[(,Gk[AjTB]/'EO[O"*O^A(!6W&Sn/2n#kJ-%b6%d5R0`Zl#bqJ&!N?BX#h''CVZV,FR0^tJ!m:ZH!Mg"Ub6ZQ!m/q84"*XhU#E&kSo)f#]R0So[!P8F7$TA<[?ipRmMZX3B!s+epG68'@RfV%A#52U/"*XhL!Lj/ErXAm\"*XhX#dYD6!s5W:Jcg3!"*Xhi"HFnD!g3SKG67l8Wth`=!s+ep#I=X+dfTW=2[?qr!sGb7!sbl7hIQ_WG67pPb9k@6mL(rS]`H:W!Q-u"h#hj'ZX<kE#I=L;o)f#]R0U>."1nX9$TA=.G69Ml]-!ID!s+eq#f?c!K*).B!PfWZ!ttsP!VHP=LBD`&'EO[.1Y)l)h#hj'"*Xi"!Lk7$istB`5mOFnM^&7\%#[^d$*s[0o*:II,nGV4$bHi-!LX2!])h4"c3lQ9X'c#7!Lj/r!s\1)RKIa92[50gM[JSS1BG/n#*T7L!s8Wp#(cr$!LX2iK*U-5!s+eq.0BeOqZ@*#!s+ep#_NB:ir]=Mq^DUJ#Q"T."g/4lSHF'<R0\EH#MT=]!LX4O!s+Sf!sjN.!LX4GM[.u=!s+eq.0BUORf`qK#EE?r"*XhL!Lj.Ued%`["*Xh]#hp,KdfTW=R0_gV#h&kV!LX5Zo*E59jpO*R"#M5+#J18r_ZKq-"*XhQ#5\YZ,eaXF!LX1FM[&bT!s+ep#Eo;6)6O?+pB,UARn!Pc#bqJ-"m-1OMZYd\"*XhQ#_O5L])r)%R0\]V#f?`F[Uf`NG67pJpb;7@!s+,X!Lj5h!s>];dK=[q"*XhL!Lj>7("Ng.\c[-YV?iXpNZ\3#"*XhM#HK-(Rk"Sd!JY.d"*XhL#I=m>o)f#]R0U>.!K.$\$TA=.G67r]NXqZ_XT=Xf!s+l9%#4q/bl`.l!NlMVWriX&Xp[/o2[H_nRg#r&#NfRu"*XhL2`hJS!s?gV%]2TF)4kD4!L!Tf2d6A_!sODe-(P-^l2u541'*jd*O[-Qbl`.l2[/4U!tO/q"QBN-$TA?T#b(t2gB.JER0]Ph#HIq-ncO(<GmDLo!Lm!i!s[%^NrsS.")@uDU^2k\#_N3[$TA?T!Lj7q!sc8G"%EQc"*XhLG69>nX"Ua\!s+eq^&nH6#ce%.]`WH\R0WU##MT=]!LX4G!sYM&!se]Po`KC?PVg**Rg=uS"*XhJ#dY\;"#KX^!LX5Jis<7!!s+eq7fs$d!s8h`)V"q6PnXLn!sQ+`"4@9q$TA3@"G6`Pb:<V,AHA8&!s8S\.[:*[gG]FkK*VA]"I:A@#l=o!!sHn\XTNbL"*Xhf,jc#_!slM3iY2E_!sbDJ--ZO9!L*bb!LjqkK`cN$AHA8A!s8eZ(!6W&$TA?\?ipSpMZX6C!s+eqG68$'!s=\g.[:*[!s<<@[UfK/G67pmkRkB.!s+,X!Lj5X!s/+,Ooon11'*jN"o^0?\c[-YPV^l;RkVMV"*XhJ#bqS"L'Ob<W<essUBm=iP=G]\G67pQRl#^!%#P`"G68ueRi^Pk#-MM<"*XhLP62M^!s6(8!LX"aWrfm8Shi;,AHA8BG67qb!s4&V19CY&#HM57AHA8&!s8d_1$Sjb!LX5Zo*EMAjpO*R"#M5+G68-*""]<3!s8X@"2Y.a#D6CdAHA8&!s8d_!L3b2!Mp'c#a6aP7V)jp9+\c=K*)C;!s+eq#`ArBWriBjK.-m)G67pQRl%ta0qMqW"*XhL!Lj=R!sd[oPll442[9-[Ah^q,qZcWq2[9-`K*)#[Q4#VV"*XhNG68u\Ri00I-]/T=G68&(RhUGV.CCo3G67l+K,X:_!s+ep#E&fX'*A9'$TA<S?ipFaK*)@2!s+epG68'@UE#^)!s+eq])r-3!skY&VB?/>!sjf5!Q"q_!JUW2!slL@#k\:DbnL2J"!!=R"g%lN!L*`D!LkY%iWFB,R0eK_!eURU!LX7PP6ga^!s+er?ip\P!s8j^%.+.@!J:EB("O2trr[HI2[IS-'*YNH#g3<k[UfK/G67pORg-h6.bYR;G694a!umC*!sle7$TA@7#h&s["g/4lncO(<R0_7P"fh_+$TA@G#ic'egB.JER0`*[#g3;N#ieDW!=7-V#h&kX)79L*"*XhL#kJk7gB.NY!s+eqG68-BRh2\(#PM^7"*XhLCBG'c!Lj/n!sP!%`<1;d"*XhO#5]7k,dn(>$TA<C#4i&eK*M2["*XhP#_O/ogB.JER0\]U"bQmX#_OQ.AHA8&!s8\G)PR=X$TA.1!Lj7q!s\a9M?A&)R0_7^#1EYT!LX5J!sm'P!sm@G!PJcf#h''k`<1;dR0WU/#MT=]!LX4G!s-"9!se]P!LX2iK*U-5!s+eqq^DV_!Lj/r!s.h$dK=[q!JWiJRg.UL$Kbn#"*XhL'';!8)nc9:G67l8""gn_/W'XS*b>AA"*XhL"*XiC)"Rgr!eUNU$]>:k&uu%d%Z;F(gC3C4R0eKf!eURU!LX7PP6g1N!s+er?ip\P!s8j^/):;Ol4a8g""=-W&WHm:z!!/8`!sJ/#!m^sm"%HiX"l<fP,6.fJ"*Xhl\H;oR4#76F'*A9'$C56j"*XhL"I9,H4$+Z]!KR8A"*XhL'8?Rl^+29)4%gh&4%TV)"$6UK$_%6f3rt<s!P]j@6O:+f6Q6'*6NN0."*Xi/!P8G`AK(^b\H;q'.jGE&'*A9'%0LeV1KFXE!uX0^!J``=G6:>;1BPT!'*A9'b5n:ub7!V:&sb]dAO?R3!s8\_"!];r4"UPY3s,R&.g#kk)ZrQ@#(lrM"e,gVK*7K("*XhV"*XiY"I9(D,;K:aRKIa9<ZT0\W?WW4!t-=S.glBgRKIa91KHsG!P^]X!sFoO!Q"q_!s8Q[1G`*%1BV8G!L*_QG69?+#hE>b.qJaG9`oSA!s,q7EWabugB!cOirQt$lO8CIgB"Vd]*H4]UB-Jc!n1ok"4I:X#h'+GK+$ED!P&:=G68K\!s,M+!R_'oHNB3q"I9\L4$,6!Q9,,^"*XhM*<H;:!!!!:p](X$G68!=LI2j["1J@5NrsS.!M0B$"g.q8XqLn>)Zs1G"'>`0=9YiPAMYh=3s,N_!uZi)7g!r;!JUWB,6=hI!L!UB!s+/jG68'4f)itp!K08I"*XhL!n.CP(WuiFG685J1Bc;3ecjqF"*Xh]TecrBMZq!!4p9mJ#MTI6M[T`S[f\tuCB9V"!LWtX!M^;1)Zp,/VZV,F!Oi.:ZXX$""1)D@!Lj;JWskI`8cu+&K++Mj$.D9KlQpUVUC$f.!s+ejP@+K>AMXDhG67q"!t*?V!L!Pn!PSXT!s+Sf"cib0!Ug_<G688N3s!A(!t^K(.->)N!Oi.5L0F\B!L!p+G67l09+.?o[fZYd"*XhP"I9J*"&j7L"+:8q)aaY8!s-+<"*Xi7G68/4;ZW$`B*/0iQNMF6!Oi.7Rqi%g!s+ej!M][REruH2f)p4!!s(an!P8F9R2Z5q"%*.k#Nl25Y6/tN=9Yi0G6:J??O5Nk!s<U2!NuTLk5g3N!sl%7!lkCeLBD`&c=Jd:[fZ^:9-Ze)$NgEt"'>VZ"*XiGVDA71h@%X1"*Xh[!K.)Q$a0S`G68bD!sbG#!s+TnVZV,F!Oi.3Rqi%g!s+ejR/s'M"&f:&"#9t&!M'=:aqOlO"!aZE"O@0of)p4!!P&:7K)q0'$c?B\!LjA<b6t(28dD[,$G-YG"QMmK,nAZ;%-%KN"'>VZG67l@7Vc93ATIqUHNODr!t)2BY6/tN!Oi.5RpuJ_!s+ejR/s']"%r^s!s+Tn"TDsg"*XhL-SkgU!jWrgq?(pD!P&:6R<s!*7LK;!,6<E*!K/p,ErZ:m"*XhlG68*E,6c*ihZEn7"*XhKLDp8t!t>>5"KqoO!s+g"CCEZ?F#ZW6!PedfTE?ECY#>E'>6@t2RfT3m_Zf'*+ML#L"*Xi_CBFWi"g.q0!K.%^"28>&"*XhL"*Xi["I9.i!ulRq"+:8q!L!Pn!PSXT!s+Sf"K_cM6NOXu!PSXTG6:271BEgE!TsK\G68o#!sYA"!TaE-!L+)F"#C">#2]N,!s<<@"'>`0=9YjK"g31S!J:JV!MKOP!M^&"c9;K^!sZ(8"IB47rac+_"K_b1!s<U;!s+TnC'/Y^!J:E2&G?7/Pll44"*XhJ!M]_ra!$`r"*XhLG67m2!sG_.!s+TnP6&,p!Lmj*EruH2!LWt`!s+#V!s+Tn!LWtP!L$^i1BR^s!sJ%'6NOXu!LZRo!eq'b"&f;(!ga"5P6&,p^&o;T!L!Td`<1;dPQotH1BO!GXTNbL"*XhJ[fZZ%;ZW'_RfTu#!o6KM!Lj+qG67l0!s>P*!M'=:>7:Y#"*Xh\[fZc8)Zc-'!s-+<G67l0!mM/V!s;Ig"Sr4ELD0cI!tgOr",-i$"'>`0=9YipTi4SdlNkZ74q%5u"OdCK1\PBaL1Ois93MDuG67qG!sJQ)!s8X@;_nHb3ruko"*XiOLFWPF")7o="/Q*D6NOtA@1'=[!rE"V#MVNh"QK`^RgT$b6k>aiZU5(p%D*ngR4AE0"%r^s"jI-nK+%mKG6:J=P6KYB+m*>:AHA8&I00_O!s+<QP65u4!Oi.3`_->r!L#JJBM/Ai#Fbq`"7(A^$M+@PUBdhUWXHEAWsXI[:(G_V"lfd8!Lj8Q%,1pVP?JErMZK"E"KQ5=1sQ38ZVprW$*-?2#Fc^NRh(ttM[\nbitRCP9aJ'=#.kY7_d+(r!sd!Y#0d6o!s+fW"*XigG67r9[f[]S)Zc-'!s-+<G67l0!sPD$$UXs(!s+f_=9=3b!CKcfR1fZ)1ID6F!sZJNaochi!Oi.6RpuJ_!s+ejR/s'%"%*.k!s+Tnbl`.l'EO*p&G?=6dK=[q!Oi.6Rqi%g!s+ejR/s(0!K.$\!L$mn"*XhL"V(Xbl2e=O!M(tHOTU;K!P1Gsl2pB#!!!!#O8p$rG68!=!LlR]$NgEt!L$"UK4"c`G67pJ'*k]C"#g7@-NePp!s+/rG67lL!sOG^#PS=EY6/tN"*XhLG67o=$Neo^Xoebj9++i*$WmS8=9Yj+ARepP!s8V5"5a3)K)rbLR55c_!J:IT!s+fOR6q"5!L!Td!s+f_R8X-U!M]_t!s+foG67lH!sJ&p!s+$^AHR,Y1[\g1L1NFK[fZ^["&hPf!hTR=D$+ta6OXp"UM*Rn"HroiM[c_81C'ra#f?\<!NHF3ZNo5p#b+Qp"hP&p!ODfr>&+8iZU55W%?"p&[f[#=`a_@:6UNgP6N_LAT*'9>!Oi.6MaIMt%D-$V!K.5Y]*56$8dP"h%AO/lP=,QN"j7P`]*#YkR/rKQ"%*.k!Smj%!s<<@iWFB,!N(2E*R4`</H^2!"(P^@)6RO\Nb)u.ATIqWk5tjq"(Ot+$WmS8=9Yi`"g0op"%*Gup2pI]k5gekG6:28!sS],!J:E^=;Jn4!s+;f!L!Pn"*Xi/!LZ"Y7fs,$N\^bn!s:[eCK1I\"#BR]MZKMmgB[$P#_kMP!lkW=!s<%+!J:E^=;oa(!s+;f!L!PnR/rcr!t,23!M]\)"#MMQG67ku!s@uo9/?UX&#2[*_[62rgBaPTb<64<P6]88"2b]Z!qQKRK)t!B"*XhN!L!QO$NgEt!J=b^"*XhL#+GY>)]n$FK)rF`!K0;G9*53_Q=U)\G67pM!s,k5!s8X@1LgHp$WmW$ZXIWbEsp/%o*iN&8d!NQ%#Y@CP=,V=#.$)jP66^h@pfBE"*XhLANKqM])rP/&F1P\#h&pWRidi$TGWRplN2\>IhLKC*P2oaqg/\A_\7Y2lN*Ug"!%1?T5=[S"(OY!U'#TA63GI5G67qW!s?4=!s+$^K)rF`"m.TA!K.=fpB,UA`ap@qTecc^]*HdcQ9J4L!s73f;aUSpPll44"*XhKSc])#,6Jkc"#&5:090To!Oi.5G67q'!sG%p6Xp/+!s+g*An?$F"*XhL1>W,h""Pl1>=/G#6OYZ/"*Rm9"*Xi7\H;l,!J;m'_dO%MM[kpP$*->m%[.@.P7=ij6jTOn"60c!lOW;-AH@tu!s:CB!M'=:[/m.O"!7FE!QkLg!LWtP?is=0!s8RV!J:E^R/r45"'Yj."KDQJN<=A,!TFOi_?651eH<)XXodkhl2pAS!P1Gq!!!!GQ2h^$Sc],c'*AUC""D6$'o$9=/2=j@G67pL,,Q^i"!]$!1FiL8.h"29"*XhtAKq5J!s:'6$S)7e.iU2RhZJ')//"NT[f[!?p)>L_.k;#M$/9,4!RhRc6OoT6P;<NOlNi[]MZKgblO8CT"S5@t$_%I7$&\hR%\jKN.g>fR]4heNmLJgr!s:(j""Z(m/1&:\G69>tFu(]P(&f]c',qlM!Q+r3"k*MDo-'tp]G&`rdhh<N,oV[U%f7$2P;3s7ito<<(#'38(!@>u#)`M@&rRWs]*kZ(5T95-)=%RW*s6]h$NkPc%g."XMbaVJ$P]oQ#6P&m*[W-j!&?)R#QOi)"S%ENcNA@n!uh=C5R*\[P6mE\dfHZZZNL10K)r%V$NeK]*7bKVrY$jc'/pR,R3NpT!ttb;K1?#f)oEg,!i$4ZUB8&9o0H:a$+g9JlOEGX6jnVUgIheC#3.!9^&nkg"&f:&.jkFC"!#<l"*S63!s8QK2Zn7+!s+fg!P8G,N`-$Y!s9>?"'l"Q$Om2^\,ugt!s+,X!JY8<L+kCcJ3*i6!s+,WL'"SH"%r^s!+H%Szo"tG8"*XhM-6!#Qq\(99"J]B,5na[5"5=6b!NcaA,aJVZ!NZ=F$A/Q+"g00S[TO7W'-`/_^'KHr"*Xhb=VD(5K+$O:#lA$45naFN&!I-c!Ncaa/Y3$hWr]:p!t(4t"9'5khA\Bmp*L^n/HZXe)\_oa'*b<\L*g%:mTC2S'+3"lc2r`'p/r%N"!l_V+0HP7f)p4!hBj0C=VDGe"5X0p)Qm3V/HZF$)["Y1*Ng>?!i@:`)_D.*-6"b$!ttdV$24OG`rgMfmTC2("!`O)-,(<M"-t8QN`d#/'.f^Y$D'.Y17hV^=VDX\-aj)rhZJ')VHFQ<'.*V_VA8f-N`d#M',B@/Sd2u4"*Xhj/HZ.U)\0S$'*R_M#Hh2C=VD0t/sZ[4k6#o1B-5k3)8cf6(ku0,=VD@$':&^^Q5_CX[O)q7G68K_)Zs(BP61mh'*AmKQ3[+d"*Xi&=VD";)YOWcL)V]HhBj0cG68Kg)ZkTn'*><`]3u&!'*4"#]*4*YXU2<7NX"VHX9+RpgC1t#)_D.&2]DkM)\D-N'*lN(".iX//H[it)["q916rk<rr[HIeg;==$e#ai%%A2$!O)U*"5XNG!NZe.%*JbMNZ0nrhBj0NG68K`'*bWB.fO<g)!4s7=VDD($a(i%(<0Jj=VDt8*M*Gsef-1C)`J]<-6!u&',(TD`Ya_="*Xh[/HZ*,)["Y1#kf2r#0nP7L050''+X^=mNf5DmTC2@'+O()c2ld))_D.G-6!s(!u!&b"4eDCXrB;="*Xhd=VCu%+Pm16!hNO./H[cr)\U.0'*6B*g&lO$)`J]:-6"Yi!ttk+"9'5kp)>q0r[&R&=VDGR,3B"$T*'9>k#i?"'-,R1%]3Q8)6R*U=VE:I.`Me'"bp.n/HZLF""*FT'+G%f`WDH/)_D.+-6!Dc!ttq%!P/AW#/44R=VDRZ/G9U//uDbb/H[W^"#0-^)[?Ih'*P`j!rc=9=VELg"#IYD"2+e\#DQ@p#+cp.',(D4!u"0,!s,>&'12j@^0)*O!u/0G"9'5k!o>7Cp/r%B!u86J"0r#Q!QHH*@1E)I$JP[#"fjp&$^2%3"-*Da#dY*!$2Xb)=VCnd0^](`c5S>;"*XhS-6!!9',)Y*rWD:cr`Km]'*J4:p'0)N"*Xi%=VCpl%A!TTb@(S7'+;tllNQ<7XUV$7ecVcMX:9e9dgM'7c<1e`!s,P0"9'5kdK=[q)_D-o-6!'<!ttjX0t&#QVZV,F%ON+r5QpZl!NTuT&).,h#g37O92bkm!M1VW)_D.*G69=L'*X'lecDXNmTC2J'-F@`V?cNl)_D-uG69I`=VG6H+8u;,hA\$KN[>\I=VDGb-,'NU_?4uael`Xh',@)DShRl]el`Xu'+r5&Q4pu8:0A5O=VE(K%E8LQ"Kkl@G69&g)Zo+''*krm!s+.$@0Gm8"M4fsX)&*s!Rh\`#+bjRHlEC`!i$4*!NZWt!s-kL-ajsG!k'Ep[TO7W!uL)#"bHi#"3r54Q<=k7'+:*0^&dA!)_D.%G69>W!!JGeznYuQm"*XhM2225-c;Ofr>6?D_,<-gkGnIY5%FZDW!KRJt&X*OU!Nup\(R#E"dhVtj]*4*1!kU]-(?6J-_[>^T\HSH(WscfG!J*$K%]^B"!s:aq')lGe!Oi.5[f[9omi+%`1BFc^"*Xht=9>@<[f\-*""Q/.1HPWH!s8QS1BFre!KS`mV(4&P.kJC8!s9Dk'*4[,//Qk>.#nB3)[ca!!st!!D$+taEW^LfbAe$`)\J8K[OVH'$Nhpj.fm*]3$cdBBM0j+#J1A]RsbM$K*[YC!jaZ`WXOeAWt)H::(NNs#O;i2!LjDM$A/A3]35Qr%D+,$_[#LA"*XhK//Ffd/VZUp)\W<)"ks'O!M^1[isNdi!Oi.@)"%JV""Pl]_Zd)SI1P'Ao*^IL%uW4P!rE#A%>t7e"OdUVM['&RRg[+?o+'LU=prLSj!tOj%bk\"[fZd1c5S87.k;#JncO(<"*XhJ4q%JB!"93$&e6fH!!X,i#QOi)"S0h<QNMF6@0+OPULOeO$faMR$f_?LK*IN36k7rSdpiWhdh=#3)$-K=V/l_@6SaAs$Jo>e"*XhL#5/7VK6m]&'"2?PHUe/?9dH;4G6<2=Et&'N&#KB("*Xi'AU=U,!s8ST"+LDs!q-58/='jg"*XhL!Msj#"$7(."d]=8mfRb9!Msi<[OVd3Es#ML"'>fJT`KdmWr]7%4q!8S#K$h%en"l?!IFnl7frhqG67qgV0dUmCFH=dNrsS.hIV$9G67pUXoY^..g&lW"'>`0=9Yi`"g0ohY!W:n9*89"/[f4hk%.a!G67pt!sjYa"1JAV"'>omF'B#n=:)EW!J>_$!seO2[f^gVmhBgD!sb+p!t>?VK*)3k!s,1uL&nN*!K.$\XsO1-G6;=XHNgSTdK9N*"*XhJ!Lj+L!s8Wp"HNY/#G2]OG68#WAIDK?'*B;Y!sutY"'>`0mU[U^G67pn;Z_OQT*#+L"*XhL'PduH.]*9>QNMF6=9Yi6!s+;^F!G`+)ZBc6F)>u>NcQoJ!s;U*$&8V,f)p4!!JX\YUB.+l"eI%Ac=M',G67pLL]ZH9!s+,YL*h7oAU@nj!s8d_#_rM+!s+0u"*Xi1!e:<JRf`\G-39S:"(MT0#c@cK!s+-9!M][j"(Q3q!WN7G!J<lE!s*HF!Msi>!ui/EVCr$qEs#MGlN*]+M[etU(%+6k7frq,G67qgRK9eu"&hMfQNMF6[O5hp!s6LF!V->:NralS!sn;q!VunB!JUX5RfSu\#Q?%N"*XiW!U'afRf`\G@1(0Y%)WV)K5:mQ%>/-s!VQPP!Lj,-Ws=Q1X:2]H_[WpQ"*XhWV,IT=;`(WX(;=?a=9Yi0"g2>;F)(k[!s;;0"8r=GV#c3i!sb+o"4%'nhAR)L"*XhN-I)Xt!J:JVK-:8J!hL&+!K.%^M]i+ZG68KZh?(Or[fM]o!s+Se!SRX"',:qq=9>(8+a\P<7fsEOG67qgP6&o1!s,1u!g!G@Rf`\G-39S:F(56J!s4d"m/qP7=9>?%#53*?K6m]&"86:,HUe/?"*XhL#L3@U$W@.0p/=mo>6@t2UB.&uP6I-S*f`Dg!E00VG67pLV?F:/,9mU>""Z%,/2,9n&@NM[>71fu!t_>@,.;%r_A0rjdi!c=Nsr&oM[tF@S/R:qRgH+r@MJ,>&+]hN!P0>YirdIt(qUk%G68>=@g.Gd!sb]7;bI8!PV]0=P66jH"*XhJ(V9eG)#F?7P62NjqZD0G&$o[K6":8.$0quBUIkR9_ZQA7$c>@5,mLDs!o"*8!rcbP"*XhL[fZa2)Zc]7!L+f%!s,/-"().S!M]\)$jj'e!M][j%[1QV$&\t>Rgnt;1C)qF&(:rF!NH=H%>+i=dnU@9Ws4Ie_Z?55K*1EA!L$[k$F9c.MZoSa"*XhJATIpi!s8V%"n_tAMZKMM]*3fm-dFm[G68#l!sPD$<W`G>$W@.0mSd%g>6@t4"&h\l!Ko'qD,XA3;\%)O"LS8j"*XhL#DN?G"Sr.`G67l0K*C'51T"^aAH@\k2Zj-$CBJoVr?%ma"*XhKNdCj#!s@?[V#toDp18:HG67q#@Kk!Y!s<m:!Q>.b`Yepa!P1Gq!!!!GblAO[G68!<p'-Q[!s:(p3ruem$kT!lBKJ:;&$l_Ol[9;MP7<EW#K&>($C_=E"3U_F!LjRg]*Qk\!Lj/s"d9:_K3AYh#O=G\gC(o5/.^;:AKt+USc^F-1G]Fr/+-sV!Oi.5G6;&2!s?:?!TsQ/'^fNW=9Yi0AMYhE3s,bC"#0F[NrsS.!LXT(R2]',"'Yj.!RCjl"K)r,G688^qZ5"F(R&tOCBG1/TeccQP7"&c4q3ti"lgHn3ruem"*Xi/!L!Ue\H;pq"%,EV91o;p!s+fg91K(77V,L#An>0K!Ped>;?J.2)*7p^)4gp43t24T@KUfV;ZX?0!P&:W[f]hb)`(t))cHdQ`<1;d635L8G67q'ZN7oF"I!7!!P8E^;ZWA1!P/d<ZN6g7%[/1ITj%uDUB?td4p.hk!s\(7.g&^?;Zd&g;ZX?0!L[.2ARd4mCBF^*'*A9';Zej$;ZX?0!L[.2ARd4mCBFUO)Zp,/;Zej$o`KC?$ngZCBNmP[$H!+DgO0+gRh)h4"R@iL&+^%,$DRX%#f?c9it&asRgAm#P6\,h=q1'/!lI)uP6K-D6kGOk)S6iuX%<lGdi"VhirP&Jq\Okd'"_s!$(DV*iu?Gc%2InB'[%5d!s:aq!JY/Q9*2[,AIASrNWUH=!s:)!$WmS8=9Yi@G68cl9*(Rc!pTf=G68T*!s+Yh$pk&?/Hl9;!k&/r!JUZHRKJ6j!P1GrznX]^j"*XhM[fZZo!s:=['0?6("#DA.k6#o1!Oi.4+jM;O,9%R]Wst8+I0b`8"7lkpP;<]$]*J3DZN7'-Rf\c^#1H<V!L!o7PC!>"=pMADgD^O,%.e0>G688;qZ6-flN+O#ru/cl!u"<.""Z1h1EDr((5!"Lj$"9clP&Rib5nRIUE8G/*4&!5G67l0!s.9]'*A>P!p]l\!RhO2].*_C!Oi.8G68d'AIE\a'*Bf2!s+^!%F/N(DIk$p"*XhL[fZYj!s:=[$TeBu"#DA.?NYKSXpm-:"*Xh]"*Xi&G67l'G6:VC--d,*)_D)T)?Y0c)tmhN$kUtl0CBJe""OI)!L3b2!u""1=p&sN!s:aq"7fn*!P/C,!!"?0!!iQ)!sJ/i"IB47#4E7)G68)A9*3]ISceEq"*Xhn$/PrC#KHk0"*XiW[fZl%ecRu74$*iW#hs"p%J'dnqZG#i1BkAq"8`Lb!NHU@&*jVXK2)N\]*tG;o)Y<^dfI&_"libkBb0Mk"R?9`""X_T"*Xi7#1j"0P64HN*LhK^+k@'k@h/U)`rgMfPQJQ$"(NDR#H%ZJ!s<<@T*'9>PShsR@g'7AY6/tN!Oi.8%CS>[4$,M`Ws5nDI1Cl7$H!AFq_JWGM[?EeUB.A#RgelhP9Wg5RgP>bRfr$X=okZ0$i<"!P7!4^"*XhR!N@;,Ft5'fG69&l*<i&;!s:>GUH\j)"e/p,6!FGt$f_Pgqaq-pM[u9[%dQLj,mDaB^&nI9"'Yj."7H>9!s<<@)X_/mSgQ;r!s-gu!RCjlqdBT].g*Zndgs&V8d=#W!m:f&]0lq:!m:rZUC?`?"*XhJ[fZZ";\LAV!sR7e%0LeV0*-\uG695T!s=;\!tt^,""Y;/Y%8OSG67pm9*C"PV?,io"*Xh]R8X1]>9a4N.g#g?"&h\l!s+f7"*XiGG67o8!s/E(.jG)(mfRb9!KJB+G67pkAP74L;Zd*8$'PC`#J18*iuc9)Q=X8-G67pJ!s+qp,9m5u3ruem!P&:_"g0@3"%*Gu`_ln_)]K213ruem3%M^9G69ogG69K#+3%1\@k@_G`<1;d!J=#H'YXY)f)p4!"*R<<3"=_+*4%FWlQ(mt6QbUs(n2DDUC/$ARg]*6#4"el'$D&[o,I9/"*XhS"$[.u!J=;QG68Ti,6OA:'*A9'V#toD!Oi.5G68d/;ZbbW!s@[s%0LeVU&fm>"!sN>"2t@d!s+g*!L\!RR<pFdK0'/9!s+ej"#M5i6343(G67q?9**9>joX?Q"*XhpTdp5fRh"`b4or8%G69WjN[$Re!s,D&Ooon1=9Yi."g0'X1Fii8"!rt=+m*>t`aqL>!o3qZ6N],;!s;#(!K$u'"TlgR!ho_\!JUZ5\g@KL!!#1`!"f22$O#tbs8W-!#QOi(`W6/L!!!!#RfEHhG68!<#P0kV#l=XsG68JQ1BILX!uLZB/%0"N!Oi.5G67q7!s4ek!iH-E""YP&/0(6+'(,i(egghR4$,DJ#6T/P6NOXu$lc'"BJW"C%I4AEK7+9:K+HuC$gTSQ#b)7o%`8=I"5='5K*L@2RfpV:$C_+u_cd24#3/&\!TOQ%""Yn8!ML`""60ouL-?"*XpqEA.k;#J'?4T>/.:kJ*fCC.*/aia"7m#?ZP9`J'aN2!(5is/UGWXY577Pr[fZ^7!u"$&'2&A86NO/R!Oi/(O$ajZ6UOKI,k_88!uXHn!Oi.50guICG6:3*Sc]]0,6Jkc$`a<%!qQT%lR@iX[UgrpG67pW$4%XS&fMr&!"^ae$NL/,"S&Aif)p4!"*XhJ#L`^Ob7L.i!Oi.K-S#9L!tR3M,7Oa!"#6ri.fm*]$mEUmBEKb8o*YokgM;3I1BEsG"2b02!NHTulOUlP#0TaE&(:U7$/5KM&$#`3.h2)RX(`(0!t!-Y)_1ru:BPeC""QkDh>sH')(R3J#5/-$[OV_f1CI:i3ruem1IhN\"*XhL"*Xi6%^#j$)_3Eu'*@c=qgA_(isUJJX'7@eWWJ(g"HuabK2)W7&*#_S$f_8W$KD3Z.gu5XRqWCc!sQjM,:`f(.l\Heo4T@!$EIA<gC*n,1Bl5/&%`)<!NHKj%dODtZVCpuq[%lcMZK:Udfo=G.mmJGo4\NCScRRI.g%=A""Y\RL1M;[0WkKuK0'/dMZK.a_\/F@])tVB#7d4**1Ik9gF3HHdgXD)o)ZH/$P'cg!s8Wi!tt^,,0ja=k%,b>G67ph&-s9Y&hY@.!!Wc=#QOi)"S/Jkk6#o1!KK5I!s8\@"kNj#4$-_(%0LeV!s+fo"*Xht0BNV>"9/Cd"*XiO[fZj/@gccIY7ob?"*XhOAQo2%!s8V-#_rM+hZ8@>!sI`j#c@cK"0Q36!NA-_G69W_9*'eM!u[D91:Cam9*=&R-[Pq_"O@:,mfRb9!MN^$$bHquc9;ZK3s;Sh)Zp,/hZJ')QSNmh"!b5[.ma>^3s,MOcNA@n!LZ"NAQoNE!s:@Q#2]N,!L,Ck"&fL*!JLW")ZcN4/.oSuAKq9Z!s9m9"lBE+#F6`9G68-6mK\dT4TUcX"*XiO")@uZ"*XhL!PSWU;ec>tLBD`&3$+XpBFA<[#Q"^`dsV>YWseM"!L#;?&%_q%%)W+G!n.:aWsSAmRg+cTP7<-FgKHrS#)csp6O2@[,Q;7!//4BP-`/s-6ULr,!tj[,!J(EDK+mhao)Yg/Ws/(u)oFB8'\aXllPka:Zjlm7is_sh+qLFM#FbkN!OWH5!qR#iiu83W!uCbKSehKQl2d+WG6;%MXoZKD>8pZJMZKM]_[V5-!T$!FVIaO!ATIr(k5tn="(Ot-"G[[iG68$*7fpO0!s:nW"SW"B@lObV"*QJ1!Oi/@G684_.g!!Y)Zp,/Nrb7kG67pL>6V240>9Y+NrsS.9*+JbR6(LD.h`!c3s,MO\c[-Y!Oi.3G6:c*3s<k3$NgEtmfRb9"*XhL"02Nrb5p@+lTo:o9*'YTUBT[M6jS\[].43B#D4<3^&n`&")@u>!pp)6pAp:9G67pJFt7,+G69o/!s.!U"(MA@@lP^!"*OcV!Oi/@G69X2!s4Vf1J7bZVZV,F^1B)&AQo6?!s8e:".B=990r[:"*XhLCBFY*[fZ^7;_'p1&(:QQ$f_H/P6(A@"*XhUAMXCYAQ&\#!s8UZ!hBF;""Yaq!P&:?"g0?hXtq#!3u_9*#NfSb"*XhL577L_AQo6=!s:@Q"L8,RXTNbL!N''&$_@ER9`oSA!iBO-!MM:O%-%f?7Qq:9G67u#!sGV+,:`f(iWFB,FVJ<dG69>g9*:Ub!s?PS#OZ/%p17G1G67pP;Zq[S!s4d"!s+fO"*Xhd-[Q!p!QQ%[/H^2!!s<<@dfH.0P7?7S';dr(R7d_D;_%qN3s,MO!s+fo!s)%N!LYG?N[ma)!sP+o\c[-Y6360NG67qW1BWL:'*A9'N<=A,7V+(R!Oi.5AQ(*P!s8e*"T8FH!L*Z:"&f:""M+\Z!J:NM#_N>N4$-_(iWFB,R/qpCM`V"A!s+ejR/rL-RnEha!s+ej"#M6,G67ku$NuUp!r;ull3.7N\cINdSL-N$!!8#Z'EA+5"S%QRDZb1c$N[F=*/5rOUC.G<isR(8K7"%5]*4B*RfU/1!sG2#$O[&[$NgJq[L3,>$nKUG(^g]Z!sG2'!t,3S!NuTL!La+[%.at`IfjlsSdQACdqAgdb6.VC"8dKM%I44fK*K4LWWCQYb7;u%:'&NB$c<=p!Lj+r"bR)mX',qt$M+W5ZNJrr!Oi.6G67pT(^ib7!sG2'!t,3S!t,.=%0LeV$N[^=!Nuk5mOPFJ$O[@tI04Zq$N[^=!Nuk5jra"!$O[@V@KUfV!!!9*!!E9%!sJ.^"*Xik!tt^,/EUL_VI^tSG67paEri0@UD^ZJ/0L5h(S2QJ)^>G9%#Y.[&'GBNb6X+l3#^'M+nd-*""OI)1FiL8.l\a@"*Xht"*Xi[=9d%[[f\,_3t!hF%*J[F!J:gPMZni!!s'nY!Oi.5W@JW<.l/[V&H2^,!uWU>PUtr!!uj)u!M9I<.g'rN""YPN!Oi.m+SJ/Q6RsZHRgmh[I0dFe_ZL:qMfUZXWWC9EdgEtn:''qs&%`>C!LjCbqdTp/%eEj3Ba3<B%ata-!L!nd&"<`\gD(1`gBEKD'!i>i$aU)E.i@;;ULkIWWufG&lN)SD$PDtO!s8Wi!JLW"(,c.!&hXA&!!!?7!!iQ)!sJ/<"ePm@"nr^0G68H&1u;jI,?n@\Es720bC'GMK*nXd#Knn-#E'#>%YFe^%uUmd_[kd&!LjH&&$#`kMcp17&$&n;_[P:6!Oi.=%>G6p"'\th"Q'<*)]KFm!s+fo!uY;^!Oi.5[f[RRpEO/K>@TAh[f^gV")@u>"$[.q@1Inl#*TD3&*lM3#ceHq>76WegI)>E%"f3'M[nJf"*XhKR54lq!t,23!QP:d!s+fo@0E&=!S[b;#Q$es%f69jUBuQF6k#h#K/3c($H"/!R;3,0""OHS!LEn4"n#qp4%jc"D\Q+PG69.o;Za-))SQXp7g!r;1mV\t=9Yi0"g0?h4#7OP"!kTl,HbTF"*XhL!J=<[&^CI(k6#o1!J=;O"!t)Z!Q>.b4$it5"*XhL!F#T4R2Z51"'Yj.lRE!\':V,sSc]hQp&bs/!s:)%""YM]=9Yi8G68ctc2jpI)ZqW/""Z0m!Oi.eG69'oFor`eAKtC]o)fro'oOLW&<d=a"KO<fK6msc6P%WJ)=%=*$hFPFb7sOkNXVB[b6Ek*N!S/B]*YM="*XhfG67lg;Z_XT#0(!ao`KC?"*XhJ%\j'9UB17#FUn!FUDj?*.fm3c%]]]d1Chk[Ooon1"*P%R!Oi/8&_7%g"'\th!P/AW\cIF^"!iU&!n@Bsl2cN9!sZaH#AO?b!oa:<-3:[]!'UJ7%KHJ/"S&JlQNMF6!Oi.4G69oo!s@E_4$s%X#6T/P9*)L(!Oi.e!!>SeV)on`4#+_U!s9E&3t)\'"*PVF/1L9S-gjn81CF:9"#J56""Z%T"*Xh\/.2(UTds=Lo*r;44p'aQ"7%;B""Y@^M@n<IlQ5p(?NRhF*lAH1!M^75&&Sa,qe.&*ZOHF-$%iQj578Oe16)G=1CF:9""2*"3ruem"*Xh\!Oi.90fL%=G69ooo)Y0[b5mb<"!@+;"![i<""Y+g^1AesG67pR[f^(A[S&[_4$*j)",ghc&*jCo#/a)^dk_>hM[&2KdfHHXWsn;#"kucZ"7$*=%]]W"#+H.h3sWZ,lY-e!h@,;H!s:(u3ruem"*Xhd=9Z]E\2ubsK+,p(Ymo^q*NhI)UEpAm!sXqq6Rr2J9*)L(96<NW"*Xi7!KKMPG67pXLI2LQ""aTU%35Op&2$RE-5n<5"q2+S!!!!+PlM0lG68!=9*+bh!t1u;""YV`\ek6*UD9g1KG]m]]*>#2D]5qe++kX3PB@T2"!5?%"K)?G"%HiH"'>`0p17/qAQo6A@fmS1!sSC0rr[HI!L\9;!J<H9.g#g?!LWtHG6:J?ecb.<6UM8&""YO[!Oi.e#OXrX6W6nlisk<fI0T!C#E&V@UGE=bZOaAHP6%ZgK*h,Pj!.;%Rg?V,P6upC=pFR'qbmph#MWr#"*Xig!M0B&"g.qHXs4$N.g&lW"&<D`rr[HI!Oi.8@4NQa#D391&">j`"02HTUC4t36j]n!$R5nW!Q,!c.fm0_Y%:ffG67pcecbFD566uP"*XiW!J<1X"HE\Y^B8Z^p16l!AQ&[8>6>&[!sJ=/91oABPQpg`@flZ2<s*XK!hV5`G68$*.g)sW"$8SM!LEn4"SQC_!KJB,!s8W!CMErq,6It7!s-+<"*Xi_[fZ]0!tum[!ga"5!s+fO!LZ:_R7eb,"$6Sc"cib01tH52!Oi.5[f\EbPri1N>62#1"*XiG577ML!P/@8!s;Ig",?u&T)jRC!sY%p"fDHHqdBlu,7&o/isO7$8cdZO#kJ)/lU1f,&"=L@lN5fe!KJB4!s8RU4%06q)Zp,/".j(&"*XhL!J>/s):ehdU'#TA9*'nO!L!Ua;Zd&gHNQ)LmfRb9!MM"F&$lJX^-2qr;\+ci!s+-fZ3,:Q63?NTG67q?!s.im!TF3*!rcae!P&:7G69&t!s6LF!VZ\?`rUg6G68T^CB<#h"hmbf(B\j`9*)L("*Xhd#-.g*UBI?#lTmTCWt1s4"d;Ob!L!Y])[*30b9[YA!sO;_!nma#"%HiPl2u54en&=mASVAONroH<"'\D!V#cT<G67pK!s+Gb3s,S#!m1P(!LZ"OR3N(A"$6Sc!i6!C!s<<@g&lO$!LYG=G68K\!sG.sgN<UB"k,sZ'Jg<L""VA%"5O'')?GIHG68Y9RKMgW"'\(n^B8Z^!LZ"MR3N@I"$6Sc!i6!C!rWfhG68#W[f^pY.iUPN!s;#(;c3^A.g#g?!s8QkUL=4n,6H$po*"YN8caPF"5=!cUI5O&!eWiJWs+\5,81.dL1N^sAMXEC!s8b1!QkLg"T9$5G698m.g2RK"$8SM!n%0p!s<<@3ru<B"*PV6"*Xi/"UP=F!U9aJ!f@#54sg?%!!!&2!##>4!sJ.t"!7Vh"-3P.1o;WFG67r6!s@uo!t,.$%/sfO/.0r1);YGt)[ca!!sSC0&$BIg"*XhL[fZ]Pdk`KT%D-$O#Q"t:1Cga6!P/HpRf^2`!o#"&[fZiX$PPT&"P,pW.g%UQ#Gu&O"*XhL!Oi.?$dKtI,:b8QhCA\O,9mU4$]\d3"*XhL"$[/0"*XhL/0BmX[f\,_SdR%L.k<Rf#a8p0%EepEb6tA!1C3RT"PX9Q!NH@i$M+A+RnaBE!kWd[#a5:Y$el!b.g2VNo4\9dlOMAH$c>XK!kT6>%>+\V+4C_K''fRg=^)cE*qKDj!O*0r*SV(Y!LFDQ"PX3O!O*EA!NQ7MWWRGI!J;<l""E@K!O;fO!JCjH&,R""rZW$q"*Xht/0<(O[fZ^7c5S87.k<S6!L%19I2`6_%I4JHRkk*BUBT*NMZKg[K*UEC%b"/S"S3)'"lfWQ%#YUb.h;/SUM114!t!uk!NcHJ.fm*].h"l\"*P>."*XhtWX&X]L'"LZ4or4qSH=Zq!!!!#g&MEZG68!<!s@uo)fGh&isD2`dm52gWt"A"#E)1a$^1[N'*EkTZR#b'3t-`H!s>E3(B\j`.fm*]"*Xi/'KZ?)!KI6U'3GF@p16<9G67pLUf/H>>>#&!!s>E3$EdrMSn2[>95anfCBFZC"mZ6m]+4F@UHqN\_[Gc="OfsO%Ef9o$O*:nUEpH*>6go5.g#g?!s+g"!L[^r?is=0577Qt'QX?Y-2%A[cNA@n>=(g_"*XhLD[tfR'?^NR'3GF@=9YiP"g0?h4#7OP!schW1<sGu"*XhL@MElhG69AhEs.7#Q=9lI!LZjpR<p.\K.@$)!s+ejHRT%i"*XhL[fZYg!uj#s$VLN0!L+mb"%rZu3t2:9.*aI[1';_&Y5s8s!tpUr4*LdNILcI31';_&>lfR>G67l+GQSZ_'`JaJL'%N/$Nhq+ncO(<@03J1%+>:<"Ih\M$Mt;(]+9Nd6k-0u__VCi"m[HBG68*!Erq='IKH\e63DE6.Fr&t/1QY^-CuFa""OI)$VLN09/m3sUM($.RfUD0%_I-!$F9i(_[F@<WXP@)o*'aI:'oY\%-%_b!LjIT%[.@flWO\&#P1S!M[?_(//.FP.@pVDb;05O$'Pl)!NQlt]+!^TA-r,I#5\bf>m#9QZXF=/HOdpp.gDb7K1Z1A9*q'u1C:re_^,c(K*LoR!s+ej!N6)F)Zbj!"+('a!s+fG!LY0Z!s+#V!f[;+!f[n8G68J<!s7Qd6Rr2HV#toD!J>Fo-2%B<9`oSA3WXkSG69Ah#m$Is"/Z0p-3<N<^&bf/!!;Ee&c_n3"S.'CpB,UA!P8F8AO?P]#+#E]mfP@="&hhr"I<UtmU]T)ARbfEG67q:])s>]!s<lNK*).b!Ped<!t,-^EruH9HOC&\^B8Z^")@uA"*XhL\H;ut"(ME6"(MAD!s,q7"*Xi_LO02s#1!AP^B8Z^")@u>!MM:O%tauU7Qppt!P&;"G69o/\H<9C")@u>$YodY!s,%s;[P$Z"*XiO\H;u,"*4PF"*4LTk6#o1!Ped<TE>R3X&B*$%te9t$0qhK>7I?M!P/g%P761R&"=jG\H<<,"(ME6"(MADM?A&)3s!e2)4M]=DZb1c"%Hi0!s,q7!P8FIAK(^bG67q:.ftJ.j*PhS"1)D@%JpI$Et4+N!P/WM_[N:Z#kK>L\H<7u"+([^"&/lA"+LDsHOBkb'*5WG])r(d!s+#ThZJ')!P&:7&%d0%".OXX!Po/M!o"!E!OE'4%Jp<e!KdMS#Fbb+!ON<J%H@fECCUW>]mBj6"+)O!!NcHJ)Zd_V$UY"(")@u@@0Glu%AO2ebB48P#ic9uK*q^k,n@fn#4i/='*5WG!P8FI\H;pI!uh=Chc^,+!t.a&]`WH\!P&:5!s+#f!J:Eb!P&:7!s+;^!K-uoHVsqREsaE""*Xio!L!U=AMXE=3s,VO!s@t&"%Hih"#ERd;aLQK"*XhL6>lq/G67q'/HL_2!s:>G"+:8q$YodY!s,%s;[P$Z@0rE-$L7kZ)g)Cd\d7%h#b)2&X!J:W!sbS+!T+!'$UOlg"*XhL\H;rF"&fR.>6=o:>62><"*XhL!P&:;^]S'K!t/T>;Zd&n$N[d?"*XiO\H;kl!K.TlMZLTqTE>Q&"+(+N.gH0#bBn:;!o%,l%atX"Es.,<!P/U7_[Dq9%$Mt>])rPD!s<TFHP6FjHNC_\!KML/!s8Y%"'5SK!s8X@!ic?H!s,q7!P8G<\H;q<"(ME6!i6!C'*5WG!P8GTNcP;D!sF;YN<=A,!P&:6]*!Bn!s<lN"/Q*D+Vc"#!!!!:R/dj"G68!<3s"dP^(UO^<X$2@G68d'b6"jL#3,duR0s,O!ttb;!iH-E,6=bg"*Xhd"*Xh`G67ld$Nc(c1FiKe$N\!u"hk/S!ui1[$Ru7&"hlK(^,$T>1GMB'"*XhtZ2q]V!t,bC,:s"A%)W+U&.\RV_[c8_MZJV7X:lN^_[,9'"*XhU!KRTn^H4M-"hk?F1BEOM"*Xi/!M0B&AK(^bAKq:H!s8[l'0cSCQ2uRO"*XhM,71u1$Ol&GUBeti]FF`G^':&->nedmG67u6'FR&+"I9(Z9`oSAQ4FZ;"*XhM!LYH1)(Qp6!!!*'#ljr*"S&l"f)p4!!Oi.5^&p/Q$TeFkb6%i2b5mM@6OCpB!s8WC!hTR=k5gfBG6;%N*s1m54$s%S7g!r;pAp:)G67pLc3(f`.g%=<,<,_D!MM:o#K$bHhED;,)[sn;"!%#G-NePp8cs8>'3GF@)]UA<"*XiW[fZ["L''L<4$,DM%J+68#1F"XgC3+j1BOT`)g_gj"d8te%>t_.dgW!HRg5,_P7>tA=p1#lUH8RA#IA+K+2.p%_[?Pto)YKpZPUdiUJ#>)9bNp)+3PYq!PoS1"eug%UK8IoK+$]Z(8G1H&'G<lqZ>5J"*Xhc")@uJ!Oi.5$Mu&8'+"2<#Fe"P8db/O#`AiWj$X0b&">WeK)tiq6R`*?!PK-KG6:2?674>eG67q7+Y,DPG68dGG69#k%KWC.><N"O)?Y0c'*4[,hIRW.AKq:-.g$oK"I9ES.fm<sen$Wf[fZ^S!s:Uc$UXs(9`oSA'3GF@!MMkB%D*(m:-K3KAP3-+AQ&[@!O;fF!s:n`#7UcZ"XX8]"J,_d!!2@K%fcS0"S%$CDZb1cSdQACX(VS<M[eDK!RlH%$B#;ho*gO5WXZiLb6,W_:'HOd"S3.^!LjMH$C_:<Mcp/Y#a5VtRg6Q>!Oi.;Y6tF?$apED$Odci"*XhT"*Xh`L_%r^b6l]!$Q'6\Foql=577i$[fZ^7$Ngb;rX/b1$jb]*G683\#QYA:znXTX_"*XhMSc]&/!s8o3!tt^E*l_b1=9Yi0ALeu5AMXEH`WJ$"QN<<lG68ccjoW!o^B'Q3G69>s]d"<q!tu=KK3&/!!K1@r5pHct#29NL_b('4lNle\#hq`W,n-g^$F9qp#HhVg"*XhL'*A9mALeuM!s8Y>!QP:d',)#].q&g<5s#=X!S[a`P=c4hRgP>_$0steK-bjX3s^`P1BR^s""h5u3ruem3$F;,FsB(1"G8c<+8Z)E(t05Sq\u"[Kc-p1P6C1PI1`e!!rE@XM^o4Z!uT2e!K$u'%0LeV!MTbP*LdW;""YsW!MLGG!h0_Teij5#mK\Y")ZqW3M?A&)PQotF""R(HmTfp=)?H'<"*Xhtg'%MR\g@R]!!#1`!"&]+!sJ.b!oF*('*5QE3%_!`BJU;8"Hs;lRsb<ilNkrE$'R.Q"IfMZ"eu*u%GM#Lo*)0iRg5DlP7$m^=p4.!WtP`E$DV;B/]Ih7!t,2^!tt^E'+?(FK4k?#WsSY4$-R`*1LgdH!eUX9!NHTe#(m$Lb>&MYlO)Y_P6%-]%FZO3'+'k+_eBX6q[L.CirQh(ZQ7KqZN5dhqZb4I&">?s%FZ'0b8%&^SK-r&Ri$bY]Et>;gD?mkGm2@m+3PDB56H*3%g."X@t,;IG68J9*nD\@[K?U_$Nhq+'*5WG"*XhT"$[/`Sn/93$GHTU""OI),81*e'+?,*"*Pn&"*Xh\"*XhV=9lQL.0C5&AIASJ!s9V<,81*e)R_","*XiVV?[.%OT_Ze-9_S7!!!&2!!N?&!sJ1S"Q'<*7QWOBY6/tN!P&:9&&VlZgB5W-X$LM2UBB6Y!m=1<#4ho6'*=Xk_^,]6Et-k/>6=no!s8R6k6#o1>9QoM!PM\^$<p_%G67q?Q3=)f[fM]rG68K\!sc"3.iSN"b@(gC1C`(LUBTsL8da;V&$$,NgI)J9&$loT)ZeD6"hnP0!s'nS"*XhL"02Qs+8Z(hY;6N<.F'FE3ruem!Oson!n.=*1CsWb"k*gb!NQ6WX:!uLRfSuZ"*XhK\H;ng.jG,s'*A9'"%HiX"%Hi`,9m0jQ6U5k!KJB-!s8Rh"-3P.7L^&!f)p4!PSq1<)ZnUlK`cN$!PLPq$q<Sl]h:F[^.Sh74&ZOk$N[q>!PME1$<p_%G68LOG6;CY!sZ4:!tu=]!VZ\?6V@O57V,L#9*4Pa3(=!;G6:K*3ru&X7Uo'u^.V*-;c=).7g!r;eghRn!LElkVDAlAL',Hs"*XhhB+kH8G68K\4B$_3G6;J^!s,+u!u_8c!t,.$7LM-g^'ck=PRG2/)[*nVaochi")@u>!LEljG69ooZ3&/N"!^,6[f^gV[K4eX"%,uf,A.+&!sS[8.fkt=radknG67pNG68?X;?M[V'*BIP.g#g?63DE6@lOY+!P&;:R<*-G!ttb;;b$q6@lj_)@nR.j91o[_g&lO$.i;atG68!!6<XTrG67q7HNDh&>6=no!s8R>CB;:fCE[ID@gY:2!O$!K""DMG$YodP@f`Q="*Xi_6UDf."*XhL!MN/)%>t[Z7Qq=ZAQ&ec3(=!>G6:3:!s=to$NgKH3s,RL!t1E+])eTm9*0_OMZs)D!LZRiAQ(AeG67q:!s@'U'*A>P3s,MOq?(pD"*XhK_IE\"@k2$i3tl*I@ln1"c78q!"*Xhr!P&:kR56>q3th\s!sQDM"hnP8.f]YR"*Xhl[fZZm@gd&QCL[CEeghSI"*XhM"9&@b!pp#Q"*XhdP61lW6N]CN%FY?O%#YCt_Zg$'!LEltG68LO;ZkhX@lj_);ele23s!$1CK+eZ"*XiWK`qSWOog4;p&U]b!!!!$df9pZG68!=P76%F4'O?=en"l?G67pOO)$r^!L$F_!L"9\<WpupP6$kWEri6@G67l0M[[&s"3+mQ"*XhL!K.)Ieca;5"*XhW*ki'_#Ia_uG67l(CC7fYCHGHJP>_LCP864\!K2""%a+mH#kJ+mo)l]j"*XhKraeGp7S<gk"g.q0"&fk8#)<;)!MKOP#I=Gpr]UAKV?=.*CL^BJLBD`&K)pl4p'BOV"*Xi(!K.&X!t,$=!J(9(1S+W2mR7/?;ZW'aP@FX1"*XhJ-ftWJ$]b=QG67l(!s/,u".'+6'*4[,/.;.R%B]d83su-A!s8Wp!NcHJHU8"A"*XhLANL7.!s9R`"IB47(7&N!/0t2s(6/b)L+<?W,6KJLP6&,p,/,i6P6$k,gLrADlO'Bq$CcGJ1G]N)ZN86*RfTMp_["os"-ZIh%^QYO#,;3g$ekd4P7<.JBa"#.$'PJ'""XuF.h\<R#HJi.!O*??"JZ7GK4kAQM\3i:)s_SKG68\WecXM+P@IVrW<&1`!L%R*>?1m(!L!PR!L!P`G67l8!Ll:U;Zd&g!LWt`?5m)N!s+kn"nr+C!L,)-!s+<s#6+dL_c[M6P7Hmf4'O?=Nb&6LG67p`M[5pW"g8U@G68Q1!K2.(hH^/7"*XhOAP3<\!s8[l!RCjlRfTu#!M_^W$NgEt!LWth!Ll^a!s8W+"m5u391o[_rr[HI$j"'D4F9_J!s8K9"nr+C@o```!L!PJ$hFD/#0RA.!L%R9!Jgc_!L!k[!NZ^9$Mt<c>?1m(G67l8CBg+-Ro9?KRhe'd!Ln-2"hOf/4p6L""T&8_pB,UA")@u>!Mjc=G6;=WY5sdg"(OY%.KaksY6/tNPQAK"MZL!^"*XhJAH@^;!s8k<XtKm$>8(*B")_[[)9-6'en&n)94@u(!J:Ja!L!P870/Tq!L!WR@faGFG67l0MZ]s]m/_h?"!!=%!VZ\?!L,=!!K.&sbl`.l<Wo9#!K1`'!s/+,(B\j`9+1j8"*Xi?#0$_u"SVq]G67l(!Ll+Pc2tHh"*Xhd!p'NA9+q?3[0(UTmU^_H!J:IY!tLo6^1@>'!p'LhCBJoVP>_LCP864\!K2""!rE"l#J1MA"#Cu^"6Tc1-=m4I<WptUUB.-"gB"eblO's$PB.9AL^hf>UCY6CX9sjd_ZoE-<Wo9/!s,H,"K)?GSn.q\O)"gu!L$F_!L"9\"*XigAQ&Z)>6?G-!u7,5dK=[q'EO*o*0(*;jTB]/AH@\lP61sU"7ASY_G^Jf!L%!o#6T/P@o``0;_Mp%"*Xi/!L!V;!ho^mG68WSRfpt<_?#8iG6:#1CBTe&"$9F7HR/c<"har6G68<J;ZWTpRpuK9<Wo9#05G?5G69p*!sPD$!L!PnPU4U"P66L>"*XhJ[fZc])ZbQlP@4rZMZp]n#l?mg$i:1(UC$Na6k%fT_[?S,$JQj0!L!uI9*53_!s&FTAH@\k!s8bQ"Nggj]`WH\W<&1aRfS]R0*.7;G69p2"K"lq!Lm:o!N?*`!Lj+R>;$#@AH@]N!s8f%"Nggj!s<<@!s:aq!L+V5!K.#Uq?(pDob;`U!sPP'!g3Y0!L*c%!K./fr<%6G<WptSP6$kWEri6@"Ju3`!Lm:o!N?*`!Lj+R%0LeV!J(9(1qj!S@faGF"Ju3`CMRE\"$9F7"c<D+!N?*p!NQ6r>;$#P"*Xi/c3OU5"Tm*R!P/>e!TlQmznZ2^,"*XhM'MAJI!nID@T*'9>,81.["*Xhl63=n,G67q'!s+/Z!ri@H1BVe&.l\?2!Oi.])qHMq"#D_A!que@!s:aq$NZh$//"f^Tb@M1]*b#.4q,m@$f`n[""XrM!Oi.=R3N@a!t,23!Ug,7*s6]h!s<<@@KUfV@KUfV!s+fg!uY#V4#&)b"*Xi'>T1LC):K5a)ZdVs"*Xhd!Oi._1A2)3$SsRIgC;nNI12k\P62>j!i%OZ"hP0&!h04j&$#fERg]*g!Ln-7%tb7BlWOUI#-0NalNi\g$nfO,G68Kl1.rDc!u$\(rZ))b,6KJ/1BFre$o#['G69WWALg1O!s9qM"#Bte3ruem"*XhdAMXA@3s,Q("#8YD"3+n>1J9;%"*Q0s/2-uY)5A,QWsZaB4UUKV(:+\'!M9S&#5\nBqgB3K!uSW\#&OHd!WE,r\g@I3!!#1`!"8i-!sJ/b>=Sd>"SVqLG67rU!s7Wf,BEmp"O:Ro!Oi.5G69@B,6uNs'*A9'f)p4!!M0AqAK(^bXof;k,6M$Ok6#o1!J=S\0;\uh(B\j`"I<V/"*XhLT+kKM!s>t:"c!2(&&)U*!Oi.5/bUuI1OFHWb6#"`I15]W$^1ahq_JJ`_[i4HZN7'8"4LHaWsn#`RfgP:UCYfS=p*doPC!S9"7'Y%-e8C3XrA<>4$*i\""YkW!Oi.]0)dqZ4*u;_Z[2dt#hpIA$%iVL#0R%?'@RK@gB5V."*XhfR:??fCEio^1BRZG"(Oh'!s+f7"*XiW&WQn$!M9CW"*Xi_"eu+e_ZYU#X$JNNirR%.%bjS`$.B*r$N[k-b9[4Z!tOo5"*Xik"4%'n7fe6XG68G;HNER;,6It7!LWt@!K/`9EruH2Y6/tN!Oi.5G6:2WG69K#'Pf&u!tgPXVIp!TWWA=nG6;U]2["m<!s:nW!J1DtD#o8nG68n`CB=86ScOug!J>.m!u:p+>C?TtV?2em"*Xhg"*Xi+ASV=H!s8\O1D9f"M?A&)D%p1TG67l+K3N'mXoZiL"*Xhk"*Xi1[fZ]KCE"K!%ANrt!Rh=lo**]/"*XhRK3JB)NWH]l"*XhJ[fZ[-ZO7uY%?k3+6":&h$hFRTMb4)0dgGCE!R!k8,m9DV"60H@!s-+<"*XiWN["V*!s5b/;?M+F"%HiX,6=bg"*PnF"*Xhl@NX&P';H+k*s%BH"*XhLl4dH(!sQC>!t>?V!s\pP$NgKHP61nO!s+ej"#M64!MO:U$F9or^-2n!!tW9N!KR>,!s;#&"6O01"*XhLALdl2XofWW1BU__*:@B"p16SnAP3+1;Zd]al2rYM"%,]`K)rF`!M)"IHNAaRq?(pD!Oi.4G69'7>69BYV?6#s"*Xi#G67m2#m0JrSH8!ZL'!56-3:[Y!!2(C'*&"4"Ru'a2Zn7+!s+f7!MM"W"N(E'r]UhP)[*2I)Zp0CK*)2n+-T%tSc]RWrW<N/$PNpP!s,q7"*Xhd!S%2[znY#pe"*XhMG67l,!s64>$TeBu3t*A%)e]U@%-n.nWsn<B1BQ;>"/?-s!NHI<&).E^lV7\SK*Kd4dfGpAlO's$$enheBb$Uo#(m#Q?NYKSScPZL)*9o7[fZ^7'amA06TY=S%0LeV#6T/P'*4[,!MLG7$ekcI`]a^H,7)IL!t`ahDZb1c1H6]3!ML_o#5\^r/XARn+H?Z$c3"/".g%=S.l\fo"*Xht/01#][f\DghE*e"4$,D=3s0Xf""YeU"*Xi7Sn0EbAMXE@!s8tG"$6OmI04Zq'3GFX4#]5_[fZp0!ujT.,>/'H9*()@Sn1P^!BUAeG67pLAK,IgRfa"XMZL4"iu#Z<qZ2EXo,k"GlN+a.$QbKHb6%i2qZ3]'#nN48)?:*Q&dAm_!!!!O'`\UA4ce9853i(h5<^sc5+aSY5)1!M56d<a43D:<5)W."L"IR%$HTk,s6eRSC69,olfP.X(T0!AK%knXmj4W\N>Xhnac$rOD!icGA,cLPU0?SH!:rt)K=uTs!#SHDK91E'goDbG)\qO;!/"#Qc\N4+@F)(o@Oe+C!4#?)K<'=t?)o<Pa?E=c`h=`1j:cQC@dNDiK<9DrBV/$oHG#R(OSi3ZhFSuX%dj!s8OT5&K]u6.KD'VO!67i*K8FoJBGjPq`jG$s3K)^'9K05bS,Q?+KA(X(!;]G+K<fgS\Ypi''#'I'/W"5K)5^?i@>P$qmA;DkH\i@FbP,)I_9FSuK7gLD!:*BRlfWSgQ\,5h)!]![,2pBK1r+Q=5)Ib+-DknB,Dg+EMl&l!0&^XWh^6e=^hn8',c4YT98W-JL8IW$;OD<5_Ks[2#HK1Ni$AaF(ni8b1/Bf.pN(/WK1DBc!38jfK/Iu#,d$";j/1f4?&:HLi24iX-fH'U"kI6]Bo,RpoVQ<Z[>EZKXemN(XGK%L\Y^t9rbc1WDNcr1D2Fr6@A$Z1o9Pm5X/<U;.Z#;YK+6#]!4>QkK:mO@!7"=qn:VGGF[(>M>D3]jE>iD`R\mBc:"sJrQa87*[Y[E_jJE^M.H+,6:@0;(m9i#t2U0H!!!l=H]7ps>!1QR-Xb@Dfo0X"U'rF#/e.A\TGs[,dEJ_:mXPiq%n--;hcl98678jcQPd,)HRpK58l[0NYK-)!Vni-o\hhfKe4*5Dui<$L?XNmWk.;6kB&@lG5d`Yl/'m-+:Ehk&1>NcS-hLMG]Xb'l!hh@TaE2M%?]rXpGK;-Dt!1-HK=coY_BN2OtVN_/\]t=4H+o6hG,2oiCpFY&QP&RO+H:SbQbQ%Ipg86$&/E&2k@uX'^.'t/IlZrgGbWoMYn0fZ:nOYN&k36'YDHf=k4r?Kg]eo>eB4'Uq]i(;c)6nh^'3h,amY)8X1`6/'eY^`<3oNjEnXK1'IrX<Emg*>$25Q3gZ/@,G#mQo[Nb21Z6u_2t;,"Mn/`E$0jH-M\jM;1];'1+R3H1;5lZdcenkAF3q("c83E9Cm2mR@V"K!LP;C]FReb2!r(giCt!.%%IiMD1U5?i[(.!gLL2W9AgJOD4LC0\XG21@6UaB)U-6?KlK!2Cmg/GI+W+tLRe+Iqq,fbp<fH@L,Jd4d?Q_q,\OfSZ3_fV[B[15S:,2D&1CZaSQ]Q%otj.S5$t\mJTL]iR[OVRgVD*$;?X`C>J9cSUctT[$`u?=Y>U4sV$#e-*6MJ>T#2/fflE=m)_3T5YmYl[50^e%S<rHd$?&g'sRT<aWo)dWm:t4<('gnQRZQ=jj5Pq,$P8EItA`dSNou[EbW:;M,&cJgc-+hlI8+"qfh>8VrT2;1*a#)dAZu>GS1tUJlMO@E9E\TN^roq=1@m!+03;?)OW)KB-KR>o>k!n8QU)5%Wsgak+#2O`[&+-2LclG$h3*dUr<,cZGocBF+4XOO9?lBJL7/cRU%.s4eH]n37qbp-fH'&i$O9q.EIsIO\L60&aq_r[%L8IEB9;[E`K"l8_(*2Qp)aB+6n9PH<u8=GatD7k7UefnGs4gns)g&M7ajK-&&mr!^&nCE("#Kmg`1H=hIXcjC3T0kFFq^U;(p50W5%:"HenVP^TKg>re<7OE`h[Tf1ofl)KDd57$d;1*?mM2AOW=Wg_R.R[@34LJ[p:L(@@%<RAU!(Tf8^k`U1JSIV?a5&*Oq6'>5=&4-:o:fi/N%<I#nY3YaJfA;cq5bMQE!sZ,#@hR^_5/dqBN&*i&3ksF]i2]$Vh3F-oSM(t!r,[&7l#Jf(H8=$2fQl";,FHj6Hk\2_;mSH!"t5a)5)UMUGSI:;0^=p0B&.YdlG924`=\rK<fBOh.E1:T?Iin!:WbEK/7h:Stic.QDUN0dp&RWl-+b\.H.YDGJ@;82SUr`ieq*NBJWE>##Tj>^9,-[K2XM3q<Ul0=Ao7*dtnA@^N;2>];-e']GN:#C@%S]K7e9e8%c<kXNn;T5=GQ$WW>)+!:#:<Q5"sO;fK+qK6<AmfeAqP_kpYq%9pITla+V8#cdJ>YgTWt-`I\4%:>^a!+CmAW`au,Mi",f;1(qE1c1FU0VXFOg>AF:L_^sWg7=bZo,F7Xq,J9eBhm$tNPO9B;&dP'X>H-B-st6VBP-\@0\:j?(SEPV#1WoN#rsYNY0J--kqZ(p;u_-.dPXdk$)X@_lu:GaH;f9&fM:^49g16X/s$J%Re$D.k)%X(;1CtC`c.5f;10.@2;se*7mJTWK'Q*!_aQJ^C\kbf>%FS#R;`D;K4.RpdLK"hdpJaf!*p#TK6DRs,-*&d;O+N8q6<]C7i"ZR]hh_aF)?P!N\mUUWQn+Fe1;+9);/Yh>'Cm3+^b);dW`1V[*GFBjbHt+;a>Oko,,RM>46a&dYG/o,,V+AdShOKfqtEgSfb32K2$Y:9Q.DfNZ3UfasmnqH@^Atc*hnDC]@JFBlMP>H3ds8e>bZiV.YB,d_#,?]O.RUdT`X+Xj3U5YT<$_nW3fF,N8=oi]GiadP\LVE*oA@!*2aZJr1164q$ON;4cuOl!(II>$Ip0/o[2a;+gN2.cH_.13L6S[5N]>2qnEbp03P$=gP%2/'M@4mHBg\5@/H6E2QM][TE3uPOkM_/HfCl;&^iULU,O>cP`/S"2%C7;'g0Oc)8^I;$TZc3&HuAmY]17BO/*lT[&tLmR$G.lVNo#*MMsL`#_JUXu3mmIEmHa,[69o4t1d]]j4A:%&/@rT8A\Dp`!sW@BaZ^HHq=N_SE`_*H^Z*fb0h,7k(&WK;L!3-Uo7Z`cGsa1gc?[q+h!uJ*C1Kjb`pG/\lrbn\$:IXGJcjHDl<d'X+SHBS"N;RJV7-d[XW;%Aod`,8+R"qfIA(,1]F5Dgi>u!$G#u=VRf3!)pVeKCaDgB_bCdIs\s*q,%4K9KUTI?jhDW1li7W6QJZgW)7%l[$O*R7pj!fq*HXg=8Hf$!)q.t;MYrP&K^#Gs!#C)g^pqCV[/]hBP`taeTR2Uq84<96FB.!%WM(NH:!DWq9Sf7K7AghTYe0Ka/6#L+Q:EP<&Sj_!)^SfVh3Fe2-[-<`.Sa,\LLr!&eBUf+lStAo^$6>O.do+omMI>4QUl3lZEp$X!ST2'6d-Z$^p-0L5ecBF^a=Noc@uL7l907@FDP1g0'rbl[5rH/+CP='=*KN/<HrrC3-Y<BiB[#f5re*`ZqtAX3S;7rL?uJF[/;JjV>T8s#X^;dO.fR[a(a0c*DM90D=DV56Ba-0QZE)9Wtp"WQp\7(;>/ePDW7JEd.NVXNl7YgjG"j(?+EC]tTLa5&5Ja/\WP[<t4VX&IK4FfFrBIT*(UZ]$BEu_IP>PX:?+s4SOO.n(M]e@6VadrEXCfGe2G>;'!]Vlu82U5&lPIh,9b!KU"eL!8UECeW(8uPiET#GLU0Xd_M?/-)RS[!)VM,#1.ui*F"tRYlTI\GVl8uK7*"pBQR"`AQ7aUnR`oe.a@,nIRCV(GB?:;BWk1_+)CB;59.VmK>GT7<7\Ob/#IkSH!;'p;4,B*G&W\AH<Q._qZ5MS7k37?!2<6<K55c[fININPd,(opRYM*K=lLuFh+t>@!%nhh;XsVK7Bs3RA2*?Ou!./:`"+"(,*COq/K.QA+(g^:`=Xl6u`qZ`H\8-YS7LW+uFrF0\B42im]TB'4UTD;:q&CNHF4<BO(/\(aU!`Mdb[Q(->#VT>ejs9lsUlhADd7;1Im@.,gJc/p47.WsOlsE9f:ifLB^i.%H+d!93Tm?=g(E6#]K'5&SV*g<uMWd/@%TM<RE:;-5f@^PS21;1G)F]j$][;42_6*9!,?IF#]Jl`JR03"L*]kTe;fC>XH6iOb/\DG!B<kV^TrEjBM:dB^*A(h![VgBtJM+6j'&c[`7=^4keu!,54$=imVs'jtK_8H4%,/`E&paa0^]F7$PA;/giMJQnA5&WRJ.0Vo+Ir0L]Ud]g+YP[C*Z]mjf?;5hP#/E)g&"aod6=o&3H//t9lm5oZ,0GfAKkRm:6\1drE]c_"E4cL(;2*Dj2ZM^CF274Ph[Ec:U%Z[6@m@-SOWj%H<@Z0*:a`&iN5''=aNiBL#Ui`JkW4aP-ChID&5BWn)bX_&*q*u>,;$/jKTJUof@FKi_TNd#]lRmJ`V:H\J!]EJEPTp&<>`;^_o=`hdH@N=3`X;V&nf)H'@GrpNj)A&of;&(XnA*r7aW]uLd;I`%JtCpi39B2C.N+Pq-YhsPHGJ6&0'`8L+q'.L.bj5o/$R+('aMaY*B9lL8reNU-k!NJO'e;EBRY;Wahn,MkHkbK9QGdDs,!#/q0>lI=oJ@?>8HWYUbqeTDU2Ut[A,&L>Wp5X3su2"dj'#%q'8_AICquTdKX5o9'BO97g+1p\7ol*HX"2o=kBSW+%"HN>m7/B]i3G9=\Pb0Tl?1$;-I8u#W.l"Q:gKj7]Rm%J-CF0/nqd:bbg&;/OAUp`ZBFU(S4bI(h%:&BMaN?e^a'YD(89^=tZbN)N!ejolq2u]Eu'rc_d(`+=C]3,93C[POo[1.tODnEGo?!O3*bsddQ<#(LNiF!(^Z%(6]@fUR>$FnLb6E+ctu,Ail*/`,MF\5(Art2=@qYa^9fYq+g#V=53Z)GeIX">53$Ab+"$K;K`?`q+uk%7P75,3So-q>8GgQ%4D<Ss"nU-[i^pB90_Y7BN<"+Om@hs[[C,rXQj9mbZdcZS;@j[+lS<"Y)3GQ52hJtF1k`05,/G&qLD8)W3Lrj@ZT)m0;]l`MKDj_g=`"G=jc4UdOJ#^h57')i&&7[aek0W\b]]Gb->oYS>)V/*cuqi!*E"G9'(]O;-TH"H;Jnf_B1?5b!.=%fqTnQer?;+)^&0"?\LE8hc60cd]RX<DRq1UfjiU<ZUbF:7r<?3Bg[JB2JS+".H0H(;i#^K(nNB;_3SnLq,^<B:+0qFS8e<7lY>kqe^t$dk_C>ojNRjsnPqf@hmt.DeX0c!e(87gh[3^6b=?3B^kb=N'3fo1>/$p=8hptPOZe=Brc!opH9uZ*p<83;XNp3B[B.XjVs6t2dL]13-l]#_!)ooQK/7hjgk;1KVB+\DfjgQ%I=Spo;m(#mUk@@q+C]%jV>ss_-"^j?Uk)hO-`ku7@G>-KkHDfQJeSId-#RCL$&$["IB;*MCk9BU-VH6GVEnK>MQVnZre$d;-3HtqC"luKs/WLhTlG5O-"^qDV!1%m0C!7WUk)gi,q<V7/@Ahe^TRJb4G3D)Jum'EVAW:q,rTPD/:kmuIB<5pV!MFl-8K:@n:<%`e#j]?Mj_Z]g88\kXDr:G#_\F&XpJBA->jhQd",IJ\$*1gTem#N,n=bHe:Ct6DQY!/Z@OJ"-a%?4Uq(.50<Pt.;;#ZVZH*=Yd-4ifJ$*8QUl3LoJ"^P?.AR-?IK!(mV,UP+-`kTZV"J$7'<K;'U_I0\,m8"gVBK;S^S+!\4G1WL-Tb!PV@d0[)Q]0EOF\kU,nFh.XEdQK,q_D2UP$hd,pm=TUk)luMTBS<d",Ku;m'sdVEm'6-a%6`VD2`Y+KV7cVD2BOqQHE1re$dA-[TO^6/,a#a0*o?XW_i_-"^qDFFfG%-e`8d.u@Uc-ah/KUk?DVZ@J`2UleCJF09;neU]1ENijBO'Y@ZI-"^jA'S0Qi+u;#*VD2:dlDXW%re$Ks-@9F5>cCV?n#X>MTQ+rI;m'R)Ne&bV6,%%nUk)H=0=GYeVA;N>;m(+B>_B*P+ANq'W=3-_f8aPL'Tj^3GH$EIA<B_Kf<"Ho@?%u!.kX'l3e:O4&$#.M]_PM,02>um]S;]M,r]PKTFkBVQi0;4N/`PaLTf)2p43,8+=:ac*;iVUYGLb@X;N\\.pd&6>_q5-hsiuWW<l#fa/IBWC$/Ll3aQMHU3U*]2ATf=*0\XK^UiAHI#!^Xp\Q[&Uk@Ld,q*J5TqH&s.@W^*Uk2qM&ZodtVh/7PjK3/HaF[aq@]aApVh/7P>-2Nhfn*Q->-2Nh14ij0GHGU0Vh/7P>-2Nh%"_g_:T\@]Vh/7P2Q^^DFb3rs-EV#4.tV+)5-8QLUN<R7Mln'LV"J$i*Nj44I">WY-`lM^UP$8T-$EuOV(=<pWq:)c7"k(.$=bkBU+'2=kGPQcM1`M<+\lp;+Fu!:-^%mjre'n=+_,H?VC#Y8-`l8UUEs3)qlUqgOFuZo-7`k_VCQ"E,o19a'TQ-mQ`SjjV$)&>,mJ.9&VoSE-e`8fV"J#X+KUDOVHI4"-a%6`);AL@a/lX$\TA)Q,u/7JA:\)p-e`8bnY2EE;SGEtEN*;!5H[HXUomHmlH!B?d",K[;m$oc*/!#@,n=32VD29a,p$iSNauK^Q`SjeJV3@d,n=kK&_gYh-`b0=Ups]h-`j!TUkW4nIB9+k7"k'S+_rkaVI<gX-3J@2ESFh;kHC[6W+gDD,u/7?CkSq@-e`8_d",J%;m(U!&:juZ.kX+<N7C7#a,aX0"GMj-,Bc-kUG5qK^SCU(eq`)[+_G?V*/[\qs/rmWU`fg=8#Y)AW!Q<d2%pK,X?g)V8(MI84LnHG,n>2NW)6oA032k>'WGGT/$-!/VFaki,mIb61tc)0-?^^ed","iLTH7[Uk?\`+KWC.VD2BO-a1Ha3e8aT,nt&AMG.%F+b"4>XK,Xrd`>iG_NA-tLTYphZXc/s-e`8`d",O1-a*+kN2^/X^S+DUdA_9\g4jON/<Nif*4+EE>a\D:3[Sl!Yut$3c_7m>e:HH8.jencVD^k6Vk/D&X8tH[3!O]fA;JLU;k]$rSq.!Js/p.rUk?\`+KUDKVFb(g]!p11re#q"-51+SC"lu3a/FqFUkAO?;m'p#d"*A86&m':KRlX)M7eKNV"J$g,u/76I">T'-`lkhFOsgn-$EuQd>G`6de%>FFF`lV-<i8VVHI/(nuS@&re%oZhgh4ZU3UnQ,u/7?gkXG1X0*HlUkV&/GPGl$V#*%EUnc<\*/N/Af?41@,_s)(:TWG*W<li>0.(JB](&X:?`n7iUkd<gd`?4'Vh&.RU5j'cbir$]/PAc'3SQ]qVlST$UkAO?-e`9Kd",J7;m&&.*/;u<a/neRTpaI,,)8Q"Vj2YS,ctf2Vh\UU,c5<+Vts`s,d_;9Vj(Nb,ctf2Vla;&,d;#5Vts`s,`lajVm0S*,ctf2VfH,@,fXRKVo`9B,ctf2VfH,@,[G.7VfH,@,Vj*aVqPJS,ctf2Vj(Nb,h$KXVrV1],Sb&DVat.k,dhA:Vh/7P,]%3FVs7Uc,h6WZVbpdt,hm&`Vh/7P,XQ5qVZ^?',h6WZVh/7P,ctf2Vk7;m-`NKUX#41A_lb"/V"J$l,u/@VUk)l_-`Lmtre%oZ-[Tfk;;5Fhc`-7WUkAO?;m'opXG)N+kH8M6VC?6U,o0++VE&!]5"f\U*/!AI!j'd"VC?sode%=CUmpTD+BiJbUkW5I]WApu*._Dl-3Fc/V"J$g;m($:S;HM*2`kFgVB11<-3I*WS@N!>X0*HlVKQ88+PnIp5NuJK?`n)n,`,fYqUSq*\qAi(-Pg3kVBB([/1,H)9__HrYGSi\ZSXc?-`dn/X0UCQ!nIr\eEKP9R\K.i",#.a-iRg1Y#SbdqlUrbXL3KNJrY,hV(>L?JZ^"BV"J$iENWuG9S$On-a%>;VA`eY-$EuO;1mf$IB88WV(>^Pg@T0sFF^=X-3caaVJ0Bk\"^,1V"J$f,u/.8Uk)l_-`Lmtre%oZ-3J)N=kd9pO,gS#D"2ZG$ESe/Y#/7K_lb"/_L\i[T<<54V@c)k5-D^.A:Vqgf<"WuUke(+-]Vu)1$;G:;m'gY9SfD;-a%>;VA`eY,u//'$(';=IB7uJVDLS=,meA'Uk=s--@0B3@G>-[kHCBYUkAO?;m'oH9S`H=-a%>;6/,`Xc`XW-Uf7Tq,t;_;Ck5r#-e`8bd",A2c`F#nUk)_G-$DL%re#q"-[SXb@G>-3,t8k+3IoJNJ?4;RVFb(icE80:$0Q1%-`>'1KXkG`,rTqbUq'NB-dQL4Ut8n2ZEK)iA@4l(kHE)UV(=_%VqPi6Ul+F7-`jilUkW4f]W?r=7"JY?-?CsnVGUVN\usP(re%WX-"BQ;>cCq8c`EfnX:]FJ;m'nuUk?nd+pr$i=Fhpr'<J/^ZQrmc,m8"GVEnQST:oo1*/!AL0FLQ)VD2FcP-=M!V"J$`*00)-&Xcio&$AAFPe'.D-e`8PSq1,lQ`b,/Uk)_GMTBRqd",Ku;m'a^VEk7Xb,j8:%YNlkkH*&]X,lcH,o19Y8Yf]YQ`SjBV&Ta:;m(E<_RWV?-a%9]N/sh4,q*Jtd"+XT-a/R[Uc2S<-%8cAUP#uL-%9PWBr@&eIB7uWKN(oF,meA'Uk=s-kF-*jVC?6U,o1CbVE&!]%l8"c*/!AI!j'd"VC>\3de%=CUk#uN-Qd&.U0/r?.W]KuWc;VE/f$taWsN$MQ`m*0fn$:%/UhW;4S)W6-4V1CXANR#n*srIUHrJfn#=]+VDVZS/n7`jS@N4K-^JIOUJ5$QafZX5V"J$h6&'9U!J+)O(Tp44S:g)$-e`8@I+MZl,t;T!I">T'+sSloVJ1?&RY-Q?","#V-"^jAEe,\7]W?r?Uk)hJ-`jS&UkW4fIB9\&TQEt(K(NjK7"Fdh3=@VnVJ0<f\qA4JN.o7N-"^cZI&pZd-`W"SVCu56(S3rBJ8BJO-e`8@TLiKN&$3#cXFo8u5CdH&OI96g-a1`KV'TE+MY(\PA>+P5-`kTDd",P;&$E,c!KN/`.'edb$)q!6&$5IQ$0Q0P;m'g_Ukap(0<T)SXFm,&,pQhAUk)bl,m%ddUkW4fs7g:WVHI4$-3Fs'3SRmPc_cpZUkAO?;m'opUk"s0-?j00UkW4f]W?r=7"JY?"(O,;re%V<,("R!VC#X]-`j!jTk@Yia-UN)KTb0j-Z<drV"J$g33I2HW%;fD(S5ETUp1g4k,o^RV"J$h'=Me>]SH:OMQ`()V"J$h+Z=#sUk%s+kIu-@"cN'KT<%$'h2:%f/f&9nV(=^L-e`8`V"J#`4_&9kCr'E/pT3j37"sIXho9[_Kq@\m.gC@j"G>b(4=2L3Ckho$@BY51Y&RZJ,p[r=Zk6OC+>t5hV"J$%;m(!+Uk@Fs/[/qpVE8-7,*6T$Kret8,ctfRVh/7P,ctk-Vh/7P,ctf+Vh/7G,ctf6Vh/7P,ctfEVh/7D,cth"Vh/8!,ctkUVh/8',ctkUVh/8',ctf2Vh/7!,cte_Vh/4i,ctkOVh/8!,ctkOVh/8!,ctf2Vh/6P,ctf$Vh/4i,ctfMVh/6p,cth6Vh/7P,ctk'Vh/7n,ctk'Vh/7n,ctg`Vh/6[,ctf2Vh/8',ctkUVh/8',ctgjVh/6O,ctf2Vh/5C,ctfQVh/4i,cthAVh/6A,ctf2Vh/8',ctkUVh/5#,ctffVh/4],ctf2Vh/7P,ctf2Vh/7P,cth7Vh/6",cth6Vh/7H,ctkSVh/8%,ctkSVh/:@,ctgWVh/4],cti>Vh/5n,cth"Vh/7t,ctheVh/5Y,ctf2Vh/8',ctj!Vh/5[,ctf2Vh/9U,ctgPVh/4i,ctk+Vh/7r,ctk+Vh/8',ctkUVh/8%,ctkSVh/8%,ctk-Vh/7t,ctk-Vh/9',cthKVh/4i,ctkQVh/8#,ctjsVh/5),cth%Vh/8^,cthPVh/4i,ctfBVh/7t,ctk-Vh/7r,ctk+Vh/7r,ctk+Vh/7P,ctkOVh/8!,ctkOVh/8%,ctf*Vh/7H,ctf*Vh/8%,ctkSVh/8',ctf2Vh/7P,ctg!Vh/6),ctf:Vh/5T,ctgWVh/6A,ctf2Vh/7t,ctkU<<6Ff-e`8eU[_JTENX")hYCHE.=P\SX(bpf6Ip%JY6e6;,oC71,_;nEs/bl?,`fq;,>/Ot_LpD6kH8a!UNATi,d(P>]**P4?e,f9`/_@`+Y,?OV@cd%pTA:lV"J$f;m'j%NI510(R@oFXLVVra+a.]VDVZN5%A"5S@N!>+0HS,+Fu!:+KUtanpt*Af</o2VGmfs,u/-,R=g<i1A#A8VK#fT-$*%,VC#XU-`jj-Cl_k\f<!C\*/VZ*-;--FVFa`]^TM@4V"J$i,o1<fUk)hO-`kE'$0PYT;m'g_d",?p0<D!!Uk)gi-:2EP0S(\J'<IlYV$(.-,m8#JVFb,SkFlJ*A:pHL-7_b?VE&!cqQ?o@V"J$[a7s@nVJ0?4-a%6jVHIR,+KUt[VI<d*MQ!=lre%?K-Za6cH.u[Ks0(K1UeD$i-$F"0Ob\I]b4KJc<.OJl,qCc%VK#j@P)8gPN/Y17-%97L%'3eA-`F!eUg78bm]IQZOFrhp4WA1!VCQ"5-"^rWA<')ikH(X5^,1*2,o19Y=b2s7-e`8cd",GIf<<4DUk)_G-$E39re#q".LURP6/,`PYGgeEW+gDD-!kB_*/C*8-e`8fd",Fa,AnnYN4E:h,r&T9dA^]m4tBJZ&WpAN#HYp+VDVZ3-_o?,V-dMe-$E397+Y`>-!k:9<.S?T+>Yf(VI<_0\u_uSre#q#-SoQ)8_[SX.L&j$FGuL3$ETXGY?=qGZ*#)rOFrhp3brMfVCQ"5-"^rWA<'kgkH(X5\O:]=,o19Q.=mk\-e`8_VKlE)21',C!.h9Ic_U@eS;5)Xa0oT2TQ(M5/N.3t/<8ha/ZS=kY%_-Cs3GSn+b\,?mtLrNl^P$G-8'J`V?p-[.n4C/V?0Oq04o?X%"q:cpU9TS[OE<t.is#qVKlNZ;m'uJUk"Bu,p6o-KS/I_-^6%lS?#r:-e`8`_MMPAQ``W=M/59GlH!roKRqtX-b"aKXuSkr+pMr4"GMht,uSG#kCoSMQ`b,*PcJ*\<3!JXI'H^Ss0d/(15Yu%f;kSqV?Li+-b<uJV.X(m\ZQr%V@Ho,-Vn._9T`[R-e`8bMLf%>NKth%V@7&4-`kfHV"J$/'<Il=VK?01,m8#JVFb,SkFm7`A:pHL-!O%nVE&!Kb-%geV"J$l)6.B5DM2u^%Yn:>Uk2qM"g)MhVh/7PKWSu=i.>;4#d%hkVh/7PJ?<Q9qLW&MDQRY'Vh/7PZ`Rslon$NInZ?OU!.nPS<NU!cVh/7PriKob$%cL\J?<Q9?\2V]lE+eNs+4SS,ctf2Vh/7PNid%G%>%p_Nid%H%>%p_,ctf3Vh/7P^9)-"Vh/7O,ctf2Vh/7P\?0Kq3J(T6\?0Kr"bL(WL952@"bL(WJ?<Q:"+jkU,ctf3Vh/7P,ctf2Vh/7PJurc;!J4YSJurc<!J4YS%BX@q5D!5<,ctf2\:S&a+CFsppjjmh-`Ln'-%gpH-a%/6Uk=rLqXeRn7"Fdt/TW]uVFarKqPp?4re$L9a,=,SUc\nY&#R/O7"_&O-4WEod",C$-a/LYTiGBW6`qFYP^t70#X^udpQq`OO1V)gZ#P0_4"bE%[96j@2`>7;Tda>H-9bqUI%?g`-e`8lV"J$c]q0%oPaPhR-`i.\WduVoLRN"@'WZc\Q`S(T+bSnQ,p$YWVD2FKLP3#Cre'n?,&;"Zb(2#:,H`%9Uk)^2-iR$nXFVaT,qWosWDQV;-:SDHUBt'OqVH"[3/ERZQ_Wdq@HSs-,q`mfUmC59-a%5fe;dTfU5Kmlrojme+B*0:VC#Yp;m%8m$&/3M(Tcg)V"B)V.&E^WUkrB%-_>+E:k:(jIB:76UO5<9,me@LUk@4mWetLrP_51cf@tQgUlFL9-am.qUubm@+^/ScVFbFq+KUDKVFb(g-Sp-k1#$%PkH!)oVC?Za,u/7?oT&=h;6CogWWZ&CK#i3dUk=BU#G,_D=FiR/-e`8be>9sV;RT^G&:n]nMM>7aPd+ieS$!b\OFuZo-@9O=VCQ"E,o19a'TPj%Q`SjjV,V^9,mJ.qEJC-\-e`8eUP$7u*Nj**Ck5qI-;--Fre%o?+u=&B<2j(%a/l6mX(cPL;m'p+Uk?nd-5(#u\pQU/-"M9M]R`ClVluLIc%2G\/lllKXT:fA,$&KALcf$I+a.e/A;Z@t_T5"gUlLH.,p$im.A!d=(U*TaOF\kU'<W?)4LnAj-b>-oU+p#'U<RQ)Uq'e--a$SSVE\@F%^$g$UkW4nIB88SUJ,#hlL\l67"EAS-`kTDd",O`nuhF1%'`^[-ei>aVDVZ#;m(B`Uk=m+-`m+WV>st*,mJ'4'S0Qi-3Fc/V"J$g+KWCLSq12BQ`b,7V(=_)-e`8`VC>bInupPa",#^j,pm=V,(V3<'<KS0TKHRp,m8"OVE&!S,p$Y4VD2FK\#Rpdre'n?">arF<IlUo+KUDJVHI4"-a%6`VFbFqIB9+kUKh#?.eIN8VI<bAMQZ#]re#q#+Cf,mq:f6n,u/-,;2'Op&#/S@VEn<<?\<.9V"J$7,o19gBnO[SNNCes*/!YT.&G]LVD2FKlAKGG%"lgn+qla_d",PP-$BMBUk)lu-`Ln'CqF!J-$EuQBnMeIIB9+pV$p]ode%>F7"Fe*,;V,+VI<X3kH8T\V"J$i;m($%Uk?>T-U;BONUU'K2ih2HUk2qM1p(LBVh/7P*j'0,9nH^KaK92,%t\-bp8r'ZVh/7P,ctf2$%cL\MQLVCP(I$;HECp3Vh/7P^9)-"4b@#;kH/JKc[oL#,ctf2gO`c/\?0Kq3J(T7\?0KqI"G]%JZWZ:Vh/7P3N[$GUN$81UTPUdOFuZc-S&uCVCQ"E,o19a'TRQPQ`SjjU]br=,mJ.q&VZ=@-e`8f^DpNiLV@I,I"V7jYH!F.U/>LnY,p#*"GMj3,s>BZClIK..X#AOTlF-V-=1J=Y";S(\$!PZWf#a,#.@)0XBAd>kPSrN,_Z-r.<ZCSUL@+m^SUI)YE-s%,"?L-,i2N\-tZ%&4H5>f-e`8e]b+I"4&0RYd"+M##Hib0KRmFB(Y3:VW'O^Kmu`"V*0GsB0a8IP#a%X`s.o08151GYO14X0mXrLR/-]t5,hl!h\#=j@Uk)tHU@`5P*.`Y9-`kTDd",PC+O4%;hW\>@/p:YPeAO5ga.qlX"bZdPhlj+3h14V`//E0'XpIIG-:VU0Y6838.4/uLFH51.6*0<"Uk)VgJrTj]bir$S/UL/W=kc*,VmYS:UkAUA-e`9KOKi"H_Q)Yt."f\&;m'7RUkbrE+VJKpV@dJ9VQ@lg%"V^\-a%>;$0PYd;m'g_W^/Z?&$B]SUk)%W]<3/'OFuZi+<t[4VCQ"E,o19aVD1u6,p$ii1ksB5IB:78U.ec[40BSQ3.WORZat-,d",L$;m('gVE%fSWiX;_%YO0KT<-]rX,u!1,p$ii.AU<AO0$GUU-&\W;m(!(VC?'NWi3:G",#^q,pm=V@"Bd%-e`8fVI<\N-a%/9Uk=rL1A#A@VI<S,U9<!e",";e-#REI&:l;*+KUDJVI<d*MMV1Ore%o[.LTq6VC#Xe-`j9rUci"BRB@PZX-Uj&/4Lch&YWKi2ng@n>_D;9.9:.+UNq9<kPf&_W_%X=+\lgWpS<Vl0/dXgUk@e(,oUJ(Z5e#>#EET.Y'DGB,oUJ(WH<"0#EET.6@gT\*5.jmQUF:#0;`NnKS/Oa-e`8@VI<b5s/p&gUk@J!p\8GOSq12Ds/p.rVAoj;,u/=4TQC1.o(6_VFGIC)-SmP/VI<U:d]SOMre$4.-$+!p@G>-+a/bFVUkAO?;m'p#Uk%7q5H\]dFGAW6L8'MP/=D=j?E;a28Wd+o[]KHmd"+pda/nAOUk)_G-%8'-re$4*+Cfns.GJ2H-?`WLA;B!f$ET(7Y;okoRB@PZV"J$g;m'j/VE#7`ZE2.g%YO0KT<-]rX.YjV,p$ii0r//IO0$GUTM,Ue;m'p.Uk+I!+=Lr0W$qrG;m'p!I"R@P-`lM^FOsgn*Nj*,7"J]!-a%>;C"luKn#te2U-o7_-%:@))1e0LIB9\%V(>%]qXeRF7"Fdb'H8hYVI<_0R]>.a",";`-#REI'nIh/VQ@ll%"V^\-a%>;V@dJ96*/`gUk)cN-[9?2%=ou'd`>iFYuG#ZQ`GrI8`rhD-`59U@@:JK,nt&>@?:BV#H[h,VF"S@jGnKl]R`NJ+F%ThTuT"f#(p.\Vh/72,ctf1Vh/78,ctf2Vh/6i,ctg#Vh/6I,ctfVVh/7P,cth<Vh/6-,ctftVh/7J,cth<Vh/6e,ctfkVh/7!,ctf2Vh/6Q,ctg)Vh/6Q,ctfeVh/6e,ctf2Vh/6O,ctg'Vh/6&,ctfkVh/7P,ctg#Vh/6K,ctg#Vh/5_,ctg0Vh/7P,ctgNVh/6C,ctedVh/5;,ctg\Vh/7P,ctg#Vh/:F,ctgVVh/7P,ctiHVh/5j,cteaVh/:.,ctgeVh/7P,ctg)Vh/6K,cti&Vh/5U,ctf2Vh/6Q,ctf2Vh/7P,ctf2Vh/9I,ctgOVh/7+eeDjXV"J$n)l@&7d",Ktd\a,qUk*RK-\6O7XKPp>r2sVt@?F:\2luo\VF"SPjGnLGXFXCJ,r01'VEkUb+KW+&Sq12BT<;sl]d*jZ-#RY.$),G7IB9CrV&WAZU@`6s*.[PY-UT[?VGU\H_R\`KN/?*U,p$oSA?9,d-_nL)UfC]Z-\6Zp:oo3*ikB[gXFYEd09o2sMlr02B!+]S.tM!a+qeT?+Fu!:'<K#%T`e_1,m8"?VC>kSLS8eE"G?[L+tH>;VAW`Kiig"9V"J$@,%bW@*/O:0IB;s&Y%1-6,me@<d"*M<d]/!M]S";[K#h($XeB%JUQ0%;YB=.IK<?4DV@7nL-a%6XV?L7aZ`Y;tUP"R%*Nj***._H^1G^g;VGUV6nq#kC"+uU/,p$bNd"*Y@,o0E.UP"R$-"^j?Uk)l_ZLhppCkfI[,o\WjVGUSub,VOaN/,sF,p$[oe?!"*;m(&T]ReK*qP09rV"J$i;m'ond"+=S-`E"RVLMm15G:a2V">,S,@4u]WB"<j+0OR:FK&>$\#eL=XFR_WGID:u*0"#BT;9"HI"V+]=/>@4`/Bni,r'GYdA]Rm;m(*hXG,'s-a0F2G_%==T9O%BVGUXqT<;l\UaucI-%9d>.@-'i&$1=GVD2@qc\$$/UkXTn+@9dJVA+Ig6(UY&KRlH1-a%/6V0?4(j/sCOUP$P\,n=W<Uk%s+eug#BjL\^o-`JgLV#*=MUo:79V%J.P+;PAWXr1SclHX1;3031pn#PCt60C-#.o'eCUo(Af-a%5V`/\,'qMPYOrn/=e-[Td=UkAN"-e`8H0qtW/(QNJc"J,=ZYH1;G.A:&ALT.C+V"J$g-e`9!VGU\TpTA3_H1V@<IB9t0U1A[X,meA_UkA(0-_G*YUk@L?-`Lmd_Lqg^-a%-9UhF%mS$!b\b`B1-6)J?FTJ:b0o#P^2>(Ku9-\lCdU^pai5HNZi97u9_/lm6J,(V3<'<K#!V-IA8,m8"?VC>kSLS8pF"G?[L-?Dj2VAW`KK!2h.V"J$Q-%9`mUk)hO-`j:s1#$%`kH;HNU(dk/-%9N\X@t=BVhT)?FG&uZ/65.hV"J$gkP/a3VGUXqkH8MON)U&Y-%9Zp)1\Z[J?6:3VD2BQriR7jV"J$g;m'i]Uk>cD-4afr,dguULTBJd"G?IFg8r+@VBJk-,n=^I,_XP#IB;rhQS_Z1\ZQr%V"J$n,r01YSq0i8pTA:oUk)_Gg@T1V*.`qF+]C0IVE%7+MQ<7gre$4/4&]kS%&mHEpT3$mX&3j4;m'f=%"le!,q`IRVBK4c,n=^CKe-S-LTJTEJV3pt,q`oU);AM+-]ZCnUE<d#Y-&core&2i#U=Z^VC#YH;m$]]]Rf_MqR?BDV"J$i"C#[!KUH1R2@C$5Uk=*j,q;J8Uk[Y!+a@^,V>s=2-rsJ"UL@M7-4XP=S;k4tYP_f(m#RG(VkiiXY)A#+kIti-XD'fk3GW3ZXG?2.ca79"*/fO7kH*H$A<V`F.RnYDUM3I7s0oO8V"J$T,s,Q`VA!<F%\#ulVh/U\,ctf2Vh/7P,ck`1Vh/7P,ctf2Vh.kE,cuJEVh-)h,ct9#Vh.22,ctf2Vh/@S,csilVh-)h,crmQVh1T=,d!:\Vh1T=,cs9\Vh/mb,d$>]Vh81M,ckl5Vh.)/,ct?%Vh/7P,cr"8Vh,ue,d$>]Vh8+K,ckf3Vh8=Q,ctf2Vh1T=,d$5ZVh,HV,ctf2Vh1T=,d!:\Vh4[?,craMVh/7P,ckl5Vh81M,ckl5Vh81M,ctf2Vh1T=,d!:\Vh1T=,d"0uVh-T!,ctf2Vh2PX,cr%9Vh3e&,cubMVh3h',ctf2Vh1T=,cki4Vh3Ot,ctf2Vh7Y>,d%"pVh-)h,ck3"Vh2h`,ctf2Vh1T=,d!:\Vh6)g,d#9?Vh/7P,d!:\Vh5NW,d#HDVh/7P,ckZ/Vh8=Q,che3Vh1H9,d$8[Vh<\",d!^hVh/7P,crIEVh/mb,cr=AVh3Lsa/s>2d",@-0<>%#Uk)gi+=_)2Uq(.5-a%?4XFVal,qWoSUB+J),sD`WX"dR]de7IK3/[+u^SC$D_M#&j:TeQYFGJ57d`<:XVh&.R/h9M5r7M8J+0#/HVAoi>JDP(KUp45%n$m(;Uk?\`+KW+&VGUXonu/X2re$4*n#j;CQRiC<-%9O7EIlc:&#>mOVD2+j[tAJlUk@4h-":RoVE&;a]W@eUFFd`o-a%>;=kd:Kn#20g$2b&)IB:gECntED,muLZVGUVNb-(AXN/,[O,p$IICogtl-`E.OKS<]j5H\dS7'9N9K=4&p/;_@B+03d6/?r#r-[n-#Y8LJVO/IP(Y);'//j<s*CuA8@nu0)OY'D_YPHJQO&V3CIO0%V#d"+X[-a*Cs*04Ba/j=)6d=FggMP6Fe4FqPG#_;7eYS:[D2k\8*Uom@-(pfWEWW?04,mf%RUe+2r/05%1d",IN;Pn(U["\JR-\eEm]S#JD_MW=fd"*A+-`lM\Uk@dG-`LnWre'>--Sp4)\_CI>-%9O73J!!\J?6:3VD2BQbH;j7V"J$i'<K#%VG(?),m8"?VC>kSLS7#0"G?[L-"BV!VAW`K_Q2I5V"J$T-e`8GOG!4j-<k8ZVCQ"U,mJ.A"HIY*LTJTJV0$tY,rTP40nebb-e`8eX.ZtZPHJ=;W!Poh5Ls_/W_$&Y5H)DDVANK=/nSdJ7&YSuQ`Ql(Lk.#N-`Lmd/D"2&,n=W>Uk%s+m]IQZV"J$i-e`9?d",OF-`m%k.A'n)-a#oB8V=G?,@5'h1m)A2cb=?F3/F.)2lEo2VA)m-A$1);N.G9u^TQKD\RYsA,mJ/?gjrg>p9#DbACk,`-%9PYA:\%d-$qEuVGUGqMQ=[:re$4+pTEk)UkAO?;m'o(Y(O[f+K]0:Xb9UD,ctK7Vh/4O,ctB&Vh/7P,cs$UVh-`%,cslmVh/7P,d#KEVh/1N,cs`iVh/7P,cpVfVh3h',cq.uVh/7P,d"g2Vh-Z#,d!mmVh2\\,cq\/Vh/7Pm]CIYd",@1a,f%*Uk?_a;m'f5UncW<DhWiQVKm7X-8'GZUoUGc-!!A^R"M71;m'g`>c5^=+9ODJMLec-+<,$o,dgNHVl#+rU]G3)-SB_P>`#]@VgrJ0,_;W`-SA[RU^::3-b5I;=Fhpr]s"\$VBK7A@BLV"UD[_>+K=$CUH)WT-a1Ha8:`5b-e`8lUHqF=R]4+D%Yj*.kGciZX0UCX+;SjW)5LG$Q`7eZLGT89;m&iRUl*"`-8'(rV"J$g-73efUk)gbg9:;W+bSYL-8oQgV%IqH[t&0AV%F:7Wiu4=_LTW%-a%-iUk$_<,me7iUk$_b-]2VDV,:Sbs+"f4I#+0cZ`N49d",Ku-]J!Q^-u=dqT*H/V@d+f^TM9$)<#<+-e`8>UHD*n,pmE?VAW`[-arA;Uk<#n[t&0A)27k^\#fK[Uk?qg-i[mdUk#kcWqU2C,d#/c!CJXpDLknI.Um*B#_=H"6*/HrFFe^+-a#!NUk@=C#TIRLV?pUH;m'oXUkJR=-`OWiUkW%aIAsb+Xt3d7de%Fn9W.[b-`kTGd",@Sca/lcUk)_L+F[6<re?F--$+;.ESFY.c_9DFUkAOD;m(#sI%0[$-`l\`d",7thm]F29S8Z-hlMqj#_Ut0-`c;[W*N\f[]UW",d1MM-8$Pl.=g6u6*K5tUk)\a1-0,T<4,s:f7a&MV/^5F-=1-I9WQ7j!jAjWV.j%;]<3/'OF[;p,pR)[H08F/R'(-RUk&F?,rB:lUk=Br-4XgR"+]e6-3e07V@6^3-a%O8^BIo%/8dg(UqKe'-e`8`npsjfc`V0UUk)_L,qj/XUKLmtMS$6:reA,^,6LH[+kp03cb#,sUkAOD;m(#s'U@YP"q*4>UHro`\#sM,V"J$n-SBl8V(>t$6*B/q1kAGN-3Fc-V"J$g;m(Q9V?oWb-]d%YUk)m',q_\:UHD[b,q`uGV@d0[-\^VWUk<$!YCL=9UkSU?-O=ElUk)m?4\H;Oe?<0Q+;8UNeF?m_]#\Zdd",KskG7JoUD[eG+;RbKUH)[Z/d$"U*/<SL!iaR"UD\E$MY(eSUnjsa-":RoUr6PHU9+2?U`j%?\!h#^UltNL5$DZ+UkW.lp\8GOUhO-0s/'L//;)gQc`EfeX^O3aOd9G';1Z.O];2td"Gshg6*?V">_-#u+X7LH_M6nA-a%@BKRpQ.c_3b>9S'VH+p1LfUg[OWMM]i(",>@[-Z3WKE.KJ5-e`8cV--J3YHDZIV"J$i-!kJcUkFi$_lb"/V"J$\-!kMDUpA@=WlSu'PG):\a/k+HUk?_aT<;u"Uk?AWqlUqgViQQ,hhGglUbm>l$*IspZ92@lK<?4DV"J$b-%:@B"I\*BbcK2<V%I#0WNI6jCqF!K-VeA)9S$LL0<Ps;V?0[=c_Jl:U/<oF/T,%FUhO12.1TOGXEe/`-XLG:Uo*pYP/q@bUB+ZN-`W,$60DEj,d(i*$)q2A-Uq]"UhO*Gn%45]rdhcX.jK&`VC#Jc-a'Et[QRoTj/sCO#`.U8\%C<D+G7B$+W>&F21[4OpQTAFUM4$6pTA3_VE>+`IAqcsV0$j.,meJ*UkY00+])lYUD[_>L\PR4UG6'ST<;l\V(=_.-e`8`6%N8Ab-1%[OFZ0b-OXUe,_P4R-8'!\VJ0CZ-8&u2d>.&VgTDPGV?I_6-bZo:Y;KUE$pugZ]%L:f+sq!&VBA_I.5"'EI/$o:-`>WMTHl\O,s-"/_XTdV-a%g_TcdX",q<Tud"*/2-`m=sVC,Z.,t:BRVJ00JJujMDVE%rW-a%7$Yr,gG,rB;GUk>N=-9c4-.=f\<-_mLg3.WOR-e`8`_U2Hg:Te`fUn>Go,r'$0_MK;CJ$)&lUm9;uYLdQh*/)T+LTL&#*08)61H&hiU`i*=4]X:b1p9[d-bo17X;,$"LRN,F*/23.T<,p_+blQf+;SQ!UH)LCLT9tTreBh?+]E*.7=co_UTBk:U,QBSdB4K=FLtiR+@^&tFFd`t,uZTPUM4"NqQ-c>N/m;r+D,Ne,ck/\-_SR.UfUi\MTBLgVh&.LVhSobUbm>k$*IshTG1[VVj_>!/:dNj-3Fc-_L]u,^TM7'V(=_'-e`8`MLei./o,.jI"UPU;m'g_e;)fR-a%05THki7,s-"/d"*KnYH#>dVHc4X6*C#44Fpa;-$'SGV"J$gU4mN^VKlJD-8%e;V#a^6K!4DZV"J$g-9c4s!1rE0-e`8Xd",%nc`*`i\JtkM-:Vp,.A">Lf77QZUk\+/+a@^,UkA$,+K9o@npt*As/p80LKk)a+@]*'8ZnGTJ>n)EUIebfqlUqg"Ku,#9WF=*%"Vc6LP0@id",Kuhl2tlV0QeN-SB(kUkZ+Fb/e:jV0QAH-a%/6Y=MrXo<')_"P6rP+<G5L%"V^a-`lMa_M71I-a%-9Y'=62Sus(_V"J$k,suOZV-./B-=1B-Uoh_0-`h"'.=f,,c_[0_V"J$f!`OEAUa]YfU:"]dUcD`W-O'o,iIU[s$*Itk'[0iR-QZPBV@%Q:T<;t2V"J$g;m'r'UkYuG-a)]NU^;,;-RNo!!J/eF6*C#34Fp4,-3Fc-VLd:m-RNOV,cKYW!j@_8U]FS'g@T(+Ul`[E/g>"84LJ?PT=1OJ*/""cii/n0UH)6)+;SjW4IM;eIAtmP\Q!fjK<?4Dm&s^aT<;\:Uk'9W/8o6.)9Hsp-e`8Ad",56Q`$)tMZa:b+Du&g1kB"@-e`8eUHqj[JuS8\%Yj*$kGciZX-<>Y+;SjW!MimaQ`9K`JJ8@h;m'Q9UknR9-Wb"f14^nLf77Q[<.U_<-=0t+V0Q<O-aAV+V/[CJ-e`8`d",OLhl+RETN$13$*IspTG1W2hjS6+Uk&79,p-i,@EETcGCXB.i.4sH;m'hCUl+F3/Q-:gC"lf^kG5HjUkAOD;m(#K9SAW)-a%>>UJY\!IAsb+VHcW._Xq`^9X9KA-`kTGd",@S-`='q=b*@"'<dNIV'JqUK#hZ*i.51]hl^Y?TF;)$$*Ha^TG1[VVj_>!Uk&78,9LW*.GJ)5-bkTl0n?+O'<dNMV'K:GMTBM2d",Kuc`=`.Uk)_L,qj/XUL@I'iif/!re@i[2cFqmVC#IX-`NdgU*s<+,s+Wp'SH@O#nmh"VM"jB/j!brVBK;`%BaK'/V.82J#q9GV"J#T*Nj,,9S$@q-a%>>&_gJ;c`cCS3Lg?SJ>n)^UIebfL9;OG_L_[Z.5#:eU]Ffs!j:bg>_&ZA,m,qOd",OM;m%Js9SSK#-a%>>UJY\!IAsb+9T8bs#YQs+UM4'Un#gGdV"J$n$*I]tTPRkPYF9-uUk/=:-73Mj."KkCYHR1@,_4G@b-0tYV"J$m;m'`ZUl3atC9P_a"LVK:O0%CjV&VSm-e`8`JUCKT-T5bQ+ei7M-O+98U_uAk]rplSU_-o/MTBLgNe(L8-a%0gYBO92-`M""FLtiR+F\#W.?<VdIAqcGKPXn1f7mu/9SSi1-sf:od",1fkH!\nUEO@O+;T-bUH)[Z.6DG3*/<SL!iaR"UEMrmP4WX[UkG]$/i[QNV.k#G-:V_!!J%T%6*H\)Uk*o1/Ji,,V&=@L'<gq:V@6^;b/e7QNe(L9-a%-fV*J=FMTBSdMLf(4,?&9TUk@=k%BaB<Uk)cqOfiJnOFtOO-\0]<UbH)5,q<]8Ukc5M+`_:&+Fu!:-e`8fU^:.#-`c<($0PT--T5ZeUkI*ddB4K=,cb5@/KSUSI">X6,o12FUk)cq^S#:HXrKOuhlUTAV0R4Z-=.)h$/8\j-`j[*U30b#K'#QPm'RT+/iu=om)`UO-g!cF?%FI"-e`8dV/]IHhlFs0iITPT,rKBc1kB"^'<^jSN^R+XVQLpgV"J$n->mZ"*._I(,qD#)FF]YO-`lnfd",FUlE@ZGm)]q*_5u^+d",Kr-_fcQ=b,Vb,qDkFUk#$2-a1o"rIHEm-`M""FLtiR+F\#W3JY,=IAqcHJ:(EM,meJ*UkY00/U(o7V?L44-t$PI<IlUo-e`8ZUM3^Oc`Ut7NGJk"+@^$tH):;1J>n)JUIebfM67jJJ:PoB+?*o^)M'@4ZDG2\9RshQc\-!\d",Ku-`O=!UkXlG-`M""re?F-ca.`cJTM.s+@^X`Ck5r#-e`8ed",%;-`5cMXFX[8-aA>#\n!n4Dh)ONd",>*4*tfnm)`UO-g!!0Uk@@);m'Q5%"XB4iN2)jd",KqGJ/e]UoX!Vb2uuLV@3XW-a%+>VFOpN,mHjgd"-Fa-a&dbU]=\Z-!!MbUa]F]/hUq>VKl/qO/n+2&rtfIJuk(b3/kQGhk\(=VE%r[-a%74U).*op9#DbV"J$`;m(J&&W#fK^T@>;'SHA\3C=<-rIb(D$*ItkJm;YZ,q<\]Uk,<9,r]OD9n=bgLXTrcUOc_H,?&94Uk@=c%BaAq*._?skH*qk/;C#!-4V=H4cd:akGc9Jh2V+!+=:KiUk=[%;m(JW<0NjI3X[_lV/]B:T<%383eZnrMRJHoh2@j'/iI7^=kd0ecaJK-Td4mY;m'fe9TR]u-a%>>);A=+c`b7iV)/GW+@\o_Ck5r#-e`8e4G$?@,ctf3+bF%t:p"I^.=tn'[&n'm2hGB5[&n'm21f03'!5muf7I?*<ip*eeUh-(<ip*eeUh-(;QX[ad=P^$;QX[ad=P^$&?T[tPCd-;aK92-97gLIaK92,97gLI!3KucP(I$;40<6ISq:;GS?6NU++dhr,ctf2CP#milE+eNCP#mip8r'ZFb3rsp8r'ZFb3rs,ctf2Vh/7P'Wl+"PCd-;&?T[tPCd-;nuZXWPCd-<&?T[sT7UDH*3Es*Q%E?>(9M=$Q%E?>&?T[sPCd-<&?T[skCR%;B!#euj+:V6@'+/ohh#22BWZ#!Vh/7PI][?7c%9:!:9A7\/:q4*DQRY'SUt2FZ`RslpOZ`K3N[$GPCd-<&?T[tdt1p&:p"I^dt1p':p"I^,D'8!TWMrY,D'8!TWMrYm=J[ADQRY(m=J[@BWZ#"l[iI>d]I77;1`-Od]I76?\2V]goY<@Vh/7PhQ:NB?%QD[b,oD.8V1:FA?BSsE.VEm<ip*dUOlhLaK92,97gLIaK92,s+4SSI'%-6s+4SRI'%-6.tV+($E\%mM1T(2'Wl+"Q\&Q@'Wl+"Q\&Q@(9M=$Q%E?>%]sIqVh/7P#d%hkMh5:4#d%hkMh5:42m$gE.=tn&KWSu=Vh/7PP-&IKEIqNnnuZXWJ:_,(L952@&qXHe<ip*dPCd-<&?T[teUh-(<ip*dkCR%;:9A7]c%9:!:9A7\ab!jr9!)hXab!jrE33k)o7C<FEij(,nUb*DEij(,X+F[SjK3/HAV+7c9<DqY@"M_])6IX'B7aIe19G:@.tV+)W3'ea5([,<orVsZgk&l0JZWZ:EIqNnKWSu=#_HC[poS9]Rt=uD#-DViKn<Y.!j-2eVh/7P,ctf2Vh/7P%]sIqNIkL6%]sIqNIkL6&?T[sPCd-;aK92-f7I?+<39mbf7I?+<39mb)hMDnR&t*Q)1l2lR]U<SKn<Y._l[Z':kE$M,ctf26%WG?Sul`W.=tn'cE1h2++dhr*j'0,>(U)X-`q,6#D-:Y>ch`jhh#23.BR>7X+F[RKWSu>c%9:!:9A7]c%99u"g)MiZ@ZEYP-&ILPCd-<&?T[tPCd-;#d%hlM1T(2$E\%mM1T(2:9A7\c%99u:9A7]c%99u^9)-#++dhrS?6NU++dhrR]U<S)1l2lnuZXViIYD5CoqG&m=J[@DQRY(K7[G+J$!H8Q%E?<B!#euItD#(riKobItD#(r2j]`aF[aq+0B9+%"_g^>ch`jgk&l0AZ]\qSq:;Fd]I76kCR%;'!5n!Ob-p9'!5n!T7UDG*3Es+EIqNnr2j]aEIqNn,ctf38V1:Gb,oD/=+XcTe?*I9dt1p&;QX[`hh#22>ch`kXb'mU>ch`jhh#22>ch`kh1Au0=KQ<ggO`c.SZQWW`e%Om;QX[a@Y.q`6EOuN[Xqi^I'%-5eUh-(<ip*deUh-)o;uaWf7I?);QX[aEIqNo:9A7\5_<>=;lsd_%t\-a:p"I^nUb*EI'%-6s+4SRI'%-6Kn<Y-#-DViKn<Y.#-DViK7[G,A?BSrkCR%:A?BSsXFadTY,uFfVh/7O6EOuP_1H"i6EOuQ_1H"i9W`%[c%99u:9A7]c%99uG-,L0o7C<FE33k*o7C<FE33k*Q@`H>\ZKTq9S-UI)6IX'"bL(U3j!-IVh/7P,ctf2m"/R@Nid%FRt=uC8?HVVbCX's8?HVWab!jq9!)hYSUt2E8$-MU&V=?a7'12SaF[aqR&t*PqLW&MTWMrY97gLIaK92,97gLIaK92,5D!5=^9)-#5D!5<Pc\[N(P5uiPc\[N(P5ui\#jBqBS'Rc:T\@^#(g1YnZ?OTSq:;FA?BSrkCR%:A?BSskCR%:iiQrG@=hh_iiQrF@=hh_Sul`Wh1Au1=KQ<ffn*Q-=KQ<fgO`c/)Qda(Vh/7P*j'0,SUt2FhQ:NBVh/7P/?NY:o7C<G/?NY;YC^*XTWMrY+bF%tU9//[+bF%tI'%-5s+4SRI'%-6rISAPI][?88:k1EhlUWBW.J@P&?T[sfn*Q,,ctf3,D'8!]WGp!5D!5</?NY;Vh/7P0Wf(>Q\&Q?'Wl+#Kn<Y-#-DViKn<Y.fWAm<=b9uWfWAm<>Cp2Y3N[$G[";WaO0*.Fdt1p':p"I^97gLI$a".n]RjJiLokD?)1l2lR]U<SSUt2F*j'0-SUt2EB<>o!JV%5.2Q^^Bh1Au1-EV#4Vh/7P,ctf2n:G!D'Wl+&W.J@OnuZXVEIqNo,ctf2K7[G,!3KucK7[G,@'+/nj+:V7hQ:NBdXkg&A?BT!SUt2DnuZXVPCd-;*j'0-japh9B!#etjaph9@'+/nj+:V7@'+/nT7UDHaK92-8V1:Ge?*I88V1:G]<,ftoR^EL?`e&keUh-)Gcb^1q1;rLHECp4q1;rL7'12S`I_Fm7]gDUOb-p9'!5n!Ob-p9'!5n!l%37<+CEqS!.cToLQlKtVE%rY-a%/9UkA?CMTBStd",Kun#42SVBK[MNNB+$CkJ;T.#-M-VEnQKHAcS'VE&!cU8k#1V"J$i;m'fiUkmFn0+)E!UkW4^s-.4HVHI4$_Psn`re%?P+sV3*VC#XU-`jj-XOUU8Z\6O3V"J$l+KUuUVJ0?2-a%6jVI9l-IB7uKTQEa/g@T1&<.OK)3\*!:VK"kLpTA:lV"J$i4GI_7&:o9)K"af,>bP'f-einsVDVZ3!<[$BUnN4S-]VnGU(psmX0*HlMi>1B.TTt,S=s:`#M*>RV)_X3#HY1UVANSe-m!4#>gc#_O0#$(X@Xi5,qra6Uk*Y7&(YNeKXuA%-e`8@VFaesR]O=G%YL>>n#WK=X,hf--#RM_)5LV!T<,jkUO3=C;m'T:]R[in+[Tt?V"J$g;m'nsd"-!-f<5'$Uk)_G,rKJSnpt*A-a%7,Uk=B<ZLhqK9SKG@MYf1[re%o[a0)ds$2b&)IB9\%U`<N;Re1CKA>6m"/65%fVK#rkO._mDV"J$nIB:g"ZQr-P,meAGUk?Y],pI&/VAiKJ4cXM2d",Kt-!k459S$LL-`lkhre%WR-3J.u6/,`Pf;bW!UkAO?;m'p3*.s4F!>@7>VFa]$^TM@4V"J$i:TeB]iLsQP#HhHcUk)h2+A-?RVA;[8.P?,%Uk)^2-iR$nXFVaT?`^81Xsn6W-]-&CVDDS(YHC9`6%dM[,sH#pI"R.8L8Vj4Cl5b!a4DalUk+O!,;pDheF?G=GJd*WV/-Bu,#2dhm",,^Vh8cqUk\jB+Ymb;*3O8b6)J?D!J*f_0<RbPTReQeg:g'+V?@,$jL0%W[#n)Z-7Wf,V"J$g;m'f+&:lY4ViF>!/>4B_GG;&e,b\6]n#Z"%.=dEW/LE^md@jENPHIJ+Up5@E-N\!f%(0FrkH*/`A:sXQiiJh(VEn,R-#RM_%"mKoIB:gHTc@2mnZEl]V"J$g-e`8\VJ0C2-a%6jUkW4^IB7uKV(>t2de%>./;'nP+]^l^VK#rk\"L87V"J$h1QH12d",Kp':(=$3JGi$#-@e-VAj*^4dK5"d",Kt-`PHAVDhe>hgf7:UlCc3&%68;VA+#5jK:cLKTUER-]W!-eU]I-$a(L!UkW4^IB8hcTQF@Cg@T16<0+9_-`kTDd",OPT<HiqUk)_G,mHR_"M7t7-#REIUk%s+nZEl]OFrhn+a\!]VCQ"5-"^rWA<';_kH(X5U/ZC6,o19Q!J[8A-e`8bVK#gK-a%/9Uk?@`Re1C;</%:M-5/0cVu_-#-%7QL"KYr9-`,KAUM!kk#M)D8V"/BT>dF/3ZOp1;T>Y]2WG-eE1a["!Y=V_jYHXuEA:Z>na01%=I"UJYYHZt=7"b=7T;&k[X"cs#+tdH[V,1HV;6Cog6@gT\s-.4HVK#o<c`Ut7Uk?\`IB9\&U`<J?lL\lFVHG>C&uhsR@G>-#f;mCRTf`SV/1+fdFG%ib$ETXGWX2r2VQLpgVArY3@=r?OOe?gp,ctebVh/7M,ctf.Vh/7P,cti?Vh/7;,ctfDVh/7P,ctebVh/7:,ctgmVh/6n,cteiVh/7P,cti9Vh/6T,cteoVh/7P,cti9Vh/:7,ctfeVh/6a,ctf2Vh/:=,cti?Vh/5c,ctg%Vh/7P,cthhVh/:',cth^Vh/7P,cth,Vh/5E,ctf`Vh/7P,ctiGVh/:C,ctiGVh/:7,cti9Vh/4^,ctg_Vh/7P,cthhVh/7P,ctiBVh/5i,ctgmVh/:/,cthfVh/:5,cthlVh/7P,cthcVh/5e,ctgmVh/9q,ctg7Vh/7P,ctj)Vh/5M,ctgWVh/7P,ctf2Vh/6O,cth:Vh/4U,ctegVh/72,ctf<Vh/7D,ctgMVh/9%,cthDVh/7PefJQ`V"J$n6)J,QV.iR3g8q24W*ru`-bPC6VBo@^/e2f^/@ehI/q.L[TIF5f-XL;^A>*@G/#C'1UH)Oda/m)pCkSq_,p"Bcd",8Cn#l%,A:qeY_R-irKS,'-,rTHD&:o9)/2g'MKXt#l-ehc160C\h4>pmW>bCu(6*B/iZ>j4WLT>UGXG+(X3`^$JWBimjpS+@(*J*nZ^T,C+080#eLS_7+3M)f6VkEi9UqKdtkEK[0VHI4$s/p&gUeD$i-#RCL3J!9dIB9\&U-sKJ,meAWUk@e(,r01?E.KJ5kEK[5VHI4$kH8MOV.9i--$F46EJ2-%J?6"/VE%rY_lb"/5D+ses/p&dUk)_GMY(][I"eNi,;V,+VHHGIT<;siV"J$i'<KkPTKHRp,m8"7VD2FSO.f8>%"n6L,83a$VBK;[qLd"5V"J$n;m'i"I"oc<-a%>;=kd:+s/MSHL27+k-$Fam*._I(-e`8bd",;8Q`T[*VAX+E,mJ;[VC>kM3?)b%%"n6I!j'3gVAWSaqXeQ[Un"sj-R*81(kF.2,lgLfKVR2P_N&DiKXH6g-7269TQOP!JZ^"BUlA[U;m's0UkS(.-`j9\UkW5!IB9CsI'd1%,o\WjU`!MKT<+^eM1^NY-"_"nOF\kU\!h*#%'AaiO0$5L&VKKI,mIrkVC>kK[t<BDre(1G-?Ekm5_1BZ#F\47W'Pi[+BE9X_4a\E-Q[0YVDh=:ca)mD,_Nr+#HYHbJ7O)-/hS.nV-RFO2m;HbAUu<*kEK[2VHI4$kH8MOK3SZX-#RYFJV;sU1A#APVHI([R],RoN.]s^s/aTKTb28?;m'g0VBIbjd];/E",$";,q`m^OF\kUTroCbUP&O?,rTHdUk)l_,sFOB_LqOV-a%-9UlAZ=->.$uAUu<*IB:O>V0#p9,me@TUk@Lu-"gptAUu<*,rI\5UY/rJ?-[.5YAmS;/7r[t_;S7)/1tA)VDhL']=ogf'SbH?,rPcJX(bg%/1V6660BQh,d(i4O!K.@8'VDfoV1j2ns_FTVC!Vg;m&tHUk[Co-P0ut6@gT\\@SIdXH?6R-`,$_KS/Oa.&"jF7%m^R#Hf$s>cpk6PHJmYUnN55-i[mdUk>5T-`LnO5D+sjpTA3\V/ut=-#RCLI'c_E4?G>LVEn>od^B!ore#q$!F'L?<2iaqs/aU"UhOfE;m'`3.>+>hhi;:lCnQ4T\"UndX^Mb5/Il]m*.d4*<MRAU/<%i(,pm(JqhL0([uOjYFJ1kk,oUJGZugHC#EET.KRkPu#HZ`1V"J$gENX#[I">WY-a%>;VEnkiIB9CsU`<Ylde%>6I"@+O-8RG.VHI/(qPVhaN.mi!,o0n11ot%,-`)A:UlSf?-9#XE3e8aT'<Kk>V,Uf@,m8"7VD2FSO.f%u%"n6L-@8E:VBK;cie,HrV"J$i'I.Op*/S$N#F\49OJ-Q7-\]2>UK:`[-`Lm<1tQ%.*Nj*,%"Vc)-3Fc/V"J$g'97"hKW]jX$St?pUk)%g,,&Ht^Of)D,ctekVh/7M,ctf.Vh/7P,ctfFVh/7;,ctfAVh/7P,ctfLVh/7$,cth4Vh/7:,ctg]Vh/6s,ctg]Vh/7T,ctepVh/6u,ctf2Vh/6B,ctf$Vh/5o,ctfMVh/6i,ctf2Vh/:C,ctiEVh/:C,ctiEVh/7P,ctf2Vh/5k,ctg+Vh/5o,ctg@Vh/6M,ctf2Vh/5G,ctg(Vh/5o,cthIVh/6;,ctf2Vh/:C,ctiEVh/:C,ctiEVh/5#,ctfaVh/7P,ctiEVh/4d,ctglVh/7P,cthaVh/5d,ctgTVh/9o,ctgRVh/7P,ctiEVh/7P,ctidVh/52,ctgT<DQra-e`8eOGQp^s+fA1I"U;L(Take>_i!COeUeXUF^9Y,r080Tik5P(Tn`<+Fu!:;l&A&UkY$,:Tc\ke:Cp*s/'L/'SG9==/j:eTLflh,oCESFHk..n#Z16gjm*4-]4Ei+m2].-/N>lX-?ob!o=etbgC]9P,R_g",#G.-g#+nU`Ea"Z`Y;t_Mct9#HgLK\6NBP,pR[aUk)YO,!'FD!.cTon!%N=VI<d,n#g@WVITr.,u/BcM3<C`,meA/Uk>65/L"n7^k!s0-`Ln'FOsgn-%9PYEIm&BIB88S7"hMh-`kTDd",O`-`m(lUk=rL-`Ln're$L2+YuCUH.u[Ca/kL-UkAO?;m'p#d")5m-`#QIUqg8p,o:9$#_=H"-e`8YVE%mdnuTqR%YO0ET<-]rX/!K,,p$iiEMQr4O0$GOK4G5`;m'o;XGGR)a.@!M>_DkJT;]RKTikt!Febo:e?MsaO/1H(Y(ZcL+r4UL/Ds`W4'O]rFH;]P,oUJG$*dSd,6ha:V"J$7PHJE'Bpii7+.c@cP^t7@gTDPG!U!JYnZHR18V'V42lup-$0Qa#6&'(YUk)`M-]WI%TbUjl-"^r2XMJc#(Tp#nUk)hJ-3@meUkW5QVQ@lg'S0Qd-3Fc/V"J$g,u.p_Uk)hO-`jk.ESFhKpSjrAV)/GR,u/-,+buGZ&#T.SVEn*>hh,^dUkAX8-g58MUk=Z0-`Ln're$4*+Cf)l.GJ2Ha/lX!UkAO?;m'p#VHHjm-a%6`VGR`rn!%N8VI<d,pTA3_]6jk[-"^hD$'qNaIB9\)UJ+8hg@T1N7"Fdf1fH1\VI<P+kH8T\V"J$i;m'o\P_&H$,;s7@XL^i+ilH*_d",K[-`G!5UsE>*+aRj.4b5'W-e`8bVC>j^iiL@F",#_6,pm=V&:l;*-e`8bVE%mfWiX;_%YO0DT<-]rX,P^-,p$ii.AU<AO0$GPK4G5`;m($17#1%%-a%>;VFbFqIB9+kU`;W'lL\lN7#&5N+`fFiVI;_QkH8T\V"J$i,pP]-Uk)l:,u85\Fb)":-e`8`N.P?/,oUJ(J?`+q+:pfN(kF.2ZE/^.TNP"c00XRlWHhSo#]jd;Wd.bba/&6%VJ.(N-a%B@UaKH,-a$GmP_85q8[b,qKX"As(THq0VBo8.T:hl\W**^.Y,V4?7#mQ/[&:G\/?s'ghpu?l%#F$@f;.@U,gI_0s/=<h9X,o5GGLWW/?rPa\#f'A&W"^-f=jL)d#X1[-a*IuUqL&m,r01?1pp[UQ`9$r'SH/VlE&A`VD1ut,p$ii1ksB5IB:78[p3m#p9#DbUtT,L;m'iD<.OT8iN2)dd",L!,mFW(6*9@FJ?7-!V?pQ)eug#BUP$8V,u//'BnX9rIB88XU0LkRkD!^(7"_'#/0720d",IFa01RRUk)_G-%8'-CqF!J-%9PYCm8>%+VQX^VI<XSb.mRi",";_-#REI-%RN?\!1S[VC>gIQ`b$TV(=_)-e`8`d",D0\u`k"S:P_A#F.`ZTn'i/.oq&NV?9<g/LG)?I"5:3kI9\>^H"=5CT_IC*.a@L,mIX*VD26p,p$iSMf`;kQ`SjeJV3@d,mJ82+kp@#-bo9VTa4q_1Th`II$%Mr-`lPmUc2S<-`Ln're%oZ+Cf*W3SRmXa/n%rUkAO?;m'p#UkGiE+ZF+@WK^TX,,'6*Vh,QO,ctf2Vh/.M,ctN*Vh,BT,d#?AVh.S=,cu&9Vh/7P,d#3=Vh4pF,d#9?Vh/@S,csfkVh,?S,d#3=Vh,TZ,ct9#Vh/7P,d#-;Vh/7P,d#?AVh4jD,d#?AVh-Z#,crCCVh/7P,d$SdVh,?S,cr@BVh4dB,d#?AVh4dB,d#?AVh/7P,ctf2Vh/7P,ctf2Vh411,cq>%Vh,?S,d"0uVh-i(,cs'VVh0p*,cqq6Vh/7P,d#?AVh2>R,cq_0Vh/7P,d#-;Vh/7P,d#?AVh4jD,d#-;Vh4jD,d#3=Vh8:P,d$D_Vh/7P,ckQ,Vh3=n,cs$UVh/7P,d#?AVh4jD,ctf2Vh/7P,ctf2Vh9'f,d$SdVh,HV,d#3=Vh8RX,d"m4Vh/7P,d#?AVh/7P,cipSVh4=5,cs-XVh4dB,ctf2Vh4dB,d#?AVh/7P,ctf2Vh/7P,ci"9Vh1N;,cs-XVh<h&,d!djVh/7P,d#-;Vh4jD,d#-;Vh4jD,ctf2Vh/7P,ctf2Vh0g',d!XfVh/1N,d"^/Vh/7P,cng3Vh0U!,cs-XVh/7P,d$hkVh=+.,cukPVh/7PKroPKd",@,-`#QITLE.F-`Ln7-%iW#f</g<]Nb^<,t;aQ$(6=<IB8hbTc@,S,meA?Uk=[%+=_)2=kd:Kmu"b@UkAO?;m'o@UkAL<,mn?ln:<%`T:0QSA;>^3kH)QO)2"4N-#R<?VEnQKT;]+*re'>/-6$j0TReQeS$!b\b^fB^;m'g`Uk-qg/1P@>VHIR,a7s?tVK#o<a0',/JP6=F-$EsT+bPlNIB8hn</apJ-`kTDd",OP-a'!hCsZIH,o0c:VEnET-#RLN^2..1kH(X0JV0Ni,o1E`);AL`-b7_T*9UUd+EhHOnpsFVT<;s\Uk)_GMTBStd",Ku;m$W[TbV\E-a%H&;3,"A5IP/KU^;G<-mibu4GSor>-+DBUbQ%dVqbb/`/Mt;pT*O&I,9;C8$6h\XsmCJ^O]"q&:o!!MOnf<]S")W-ehcYV"J$O-"_#-&VL&+NNB*2CkJ;TkFk!gA:pHL,9'<,VE&!cR]5q#V"J$l-"^qR)2%V+NNB)iCkJ;T.#5_kVEnQKRYttG*/!q@-5/0cd"+Fc)l=,pJi$d.]"WG&KRn0l,oU77ZWpeo/k0gn]R_L+,oUX:d",3T;m(Ntd"+jb-`Q2VV$1.`5NZX@re'>-n"XQlUkAO?;m'o@d"+"J5H1J.Uk+&f0919+U_uPH0+MWWVHdJ2/RDi44GT2Q-e`8YMj!"l.h68BXT;d6.4/r3XGm+n^\hoY9Sg+V.5hYeXVk7QT;/Y9`JO9X-8o9-/F5Ys-`lh\TFkNt`1b*mUle+B2s+Oc7#enBL84PsUnFsgs4:]D&qNdM-`ZD],dUha-`F!lU^^Ug-`LmD"M7t7-#REIUk%s+JZ^"B-%iW%f</g<Uk)_G!q^9EVK#j@MQ!=lN/#UT-%9[@I&pZ\-`WRbV12d0-`Ln77+Y`>,u//)$'(sYIB8hbUE!NM,meA?Uk=[%,lhXbUtKDU-a%>iXFVaL,qWNpWF8tT+>sX*WGu*ddai3+3.mds+XSoo60DU",pm=XUkd<gd`?47Uk%;$Wf@Z@h"ak5-=]_H!S]3!,sGilXa+8\-e`9[)R3R&,n=?6V/JQ5-e`8`)R3I[d[";lS:eoL+,">?V"J$g;m'fS9RrB&-`lM^UP#]D,t;StH)&HTIB8hHV(@*2MY(]#<.OK/,',OjVK#skpTA:lV"J$i;m'f49SSf,-`lM^UP#]D*Nj**9S$On,r7>-VJ0:HntPJlre#q"+EM+q!S^rmf<=fLM'N?&-!k<`$'t(TIB8hbUhjBILPB3I<.g2&/q-2=d",7`_QT"LS:P_:T7MET9SWN92)]\@]P1V!YIi1(e!YpQ4]Z%6*0Eo+\$ih,FG'/Ia04GU\1&is;m'WpY(iG@,pR2uNJ(fE"-6[iVh/7PpoS9\TRpMI0s,1?Vh/7PpoS9\Lk8t1"0H;fVh/7P%]sIqoR^EH$*@qlVh/7PpoS9\H\,T$7BL;Sp4?WJ,ctf2H%KB",ctf2H\,T$,ctf2Vh/7P,ctf2Vh/7PQ`Y!Pq1;rM9!)hX(kQ)k6EOuPVh/7PriKobI=bf&riKobEe7Wp?EIrlVh/7Pe#d@7-\>\%9!)hXUk2qM[&n'nVh/7PqQ4K^H%KB"qQ4K^7tP(E`3!c(7tP(E`3!c(Q@`H?Pc\[NVh/7PI'%-5Kn<Y.Sul`Wc%9:!A?BSro7C<G40<6IUN"?Pe#j]?V"J$b$*J-aOI6[<-`lA`]RaEYZ`Y;tV"J$`03`8KUo@YO(Ue+MVB/Q.;m(*pUk,N?,&1gt/@Ah]LTK8]"G?IFiiKsHVBJk*,n=^I/;*0BIB;rhUsr9W-#..",dguULTBbl"G?IFiiKsHVBJk(,n=^I,_Xh+IB;rhTe'(VZ`Y;tUP$P^*Nj**"G'p)-3Fc/V"J$g-e`9'VGUP;-a%/9Uk@dG-#Ppr5D,6rT<;lYVG%6k-"^hDEJ'@IIB9CuTfcUtZLhr.*.[PR-Ta+7VGUW1+r`XcVC#Xu-`kuMV%m9pqlUqgV"J$g58.hI9VGgB-gtaqV"J$],rTP3;1QHVJ?6R8V"n<m-<b+hNI`PR^RAqh"G*fRLTJBD;1nQ<,n=NHVBK;K^TN4ure&2d,BISch17$M-`LnWACk,^*Nj*,FFdda+Yto)VE%p6d\r+Gre$4,-[TdU+kp?`pTMLgV-F9%+;SkU'T:eo$EUcgW\IR_&[!-'J4)Kg#daFX_NA.!-a$7PTRgHQ-\4d`V"J$_;m(&hFFf;D3*leCUX<-c]]NoWr.//Mhkk*d"G>S2J"Y1B9RtriOfYf7]lXGS,r/rOTcm\Y.8G(Y"lW]_5ED$Z,ktP&:T!Y0Cl\JVL7n&fCm<$;?D70@Y$k<iWfh)dUl=-h,rTQ*X,Puh!qn?goZ;P^d]CZ6VC!nj;m'7P&:mdT0;O.LKIhE,-e`8Ns+L0EWjZn%UkY<6WNI6jOG!6$-6m<*VCQ"U,mJ.A"HHY;LTJTJV$qVF,rTP<!J-W4-e`8bdBQq7?*8/rNFZVY5IP@9]R_KH,H`%9Uom0e#dM#cXGF:Z"\WX\d#Reo-`i:VUdn^L,p%&j8VbjKQaUK,]UD:Y-4Y(gU_R0o-`LnW*4oMO,o12F3JY\MIB9t4TL<'+,meA_UkA(0-VnG^UkW5aYP;f\Sq12DLTYElV(=_)-e`8`VGUSN-a%/9Uk@dGP4WPc*/3&C,9&EhVGUV6MPg#ere'>.+EM+qH.u[SpTO3BV.9i-.S`;-'T@am$EUcgXEe%^L9;OGV"J$h.hc^EVC>6W,pIc-%#!1+GHB%@Y'F%JDkZ,%V?g*k.o']EV@m*(kGtjBW*rR!05bFuV.j:5-m!!rClQ]K?`Jr2FGAW0/Uf]34bh5>\##3;pSEE2.W/t:]R_K8-\6I%d#IFk3C\D,']`&7c`u.NWYo(*0lD?#'S*lN<P#FkZS=^10s2NG);AM+O.h4/UkAO?-e`93&:n(55JD+fUm5;0m]IQZV"J$n)l@E>l%r^@!Os7sYF8AB,_fD8Vh/7P,ctf2V)2NU-6$\LV)2NU-6HtPVi>$[,dhA:Vh/7P-5gPJV)DZW-5gPJV)DZW,aN0pVlO/$,ctf2V)DZW,ctf2V)DZW,kbt&Vm'M),ctf2Vr_7^,aE*oVV#5P,i38cVoW3A,ctf2Vmp(1,W'6cVr1nY,ctf2V(c6Q-6HtPV(c6Q,[b@:Vs.Ob-22.(Vd!L),hQi]Vh/7P-5gPJV)DZW-5gPJV)DZW,Zne2V]B+@,ctf2Vt=<m,k5V!VcmF(,\_!CVat.k,ctf2V)DZW-5gPJV)DZW-6HtPV(c6Q-6HtPV)DZW,dqG;UkYsb/.-)sUkW5Y\+jYdVC>gI-a1Ha0S(\JLYHekTP8iL+[0\$SC(SdkE]Z#FG&*Bc_Jl2KS.SM.RmjGCl[?DO//0h9S^mhBWJZjX>sNn#GG_QXD(OV-]VnGTNti^-gjn^Uk)^B0<Ps[CkMAI3Q<TqU]FRO,nFPVX'o6rf@OPi7#1I+/1V5X`1J@N0.pY[Tk%M5,&V%U,`_hS8$-JUX-]L3!mV*Dr5!euU5XbHVC!Vc;m&tH'S2tQ,n=32VC>k8,mJ.;QQ0@'O0$/EJV3Xl,n=_W$/8fh-`ckgY6A3j.o'5=VHI/C-a%/9Uk=r8,rKK6VHI4"d]:l=re$4.-3J/HH.u[[s/r^=VE>+[-$DQ?*._I(-e`8bR#,$0-$EuOFFd`t-`lkhCtDtf*Nj*,I">Wa.!%0pVGUJ*;PCI=);ALXs/q#.U-&\W-"^htH(r*KIB9t0I.UTj0iKkYV*SI:,o/391ot%,-_f9=UBOq^]<3/'V"J$m'<Kk=[M3(f,m8"7VD2FSO.gXe%"n6L2*4J^VBK;cU:JcpV"J$l-e`8GVBK;'lAFYD",$":,q`m^8:`5bLS:LlWtAY6MTBYV\rg:_,:73BVBA\P.9:T('_kU?d\NQ]KRn0m-\695VDVZ+;m'70VGT2F-a%6jVEnkin+^TGVHI4$n#g@WTj.j!-#RO`OeRr3lL\lfI"_"D$7dn_VHI.]T<;siV"J$i-e`9Gd",FQ-a'j+V+4gM-`LnOCtDtf-"^jABpXpUIB9\+Z@#bc,meAWUk@e(-[KK4Uk@k*Z@eAbXoVQ!0<EVOa+7M50<Xgg7"NnNL8OJe`3PL$Vq5Fh[#W-(s/D\N"bh[&O+HpRh2VC..8FTNV"IW),p$j3.>,U`NNBr['SH)T.([&AVC>kKWf(YD"G=\^0G?5md"-4[-a'BsV'oW.\!h*#%#!:0O0$5L8V?F,,mIriVC>kK\#\j(re(1G+:Dn:(kF.2ilH*fr.//@PHK0;]Sjc*LR`)BUkPB>,oUK',(V3<IB:OCV?C'c,me@TUk@Lu-#..",(V3<-e`8b_O4\Qhl_4R,_P(9Vn1P@FG$.J4"_sB%$n#M]t0m[*06*U,-R[d\cG+t,q<Bg[n/nO,oV$EXsm"7WNI6jUP"9q-$EuO$&",/IB9\%Uf;IgWq:)sI"p#9-`kTDd",Oh;m'sdd",-jLTZ.VUk)_G,plP>5D-rMO031IV(=_)-e`8`d",ADMQZt.KV<#)-eiP7VDVZ3/L,6AKV;a.,>K7.V"J$E+Jic(Xc-Tc#/+UmVh/7PU9//[+bF%sU9//\+bF%s.BR>8L4Wb/,ctf2idtM6"0H;fA:e.baK92,oR^EHA?BSrVh/7PU9//[,(a.tD67P&Vh/7PU9//[+bF%sU9//\4G$o9ENNt*Vh/7PM61MBpjuiLkH/JKAqF@d9W`%ZVh/7PU9//[+bF%sU9//\+bF%ss/g#dhL])2,ctf2;M&6PUoeA]A:e.b-`q,5.tV+(,ctf2nUb*EiiQrFon$NIKWSu=qgr/O#d%hkZ%?<Z,ctf2N.PC5^TD6$A:e.b*Na'+!.nPR,ctf2]7OAd+C'gS:k:(j-!kjFUk)KN2n!MqVD)+W;m'O`Uk>B9,:[D50S(\J-e`8_npsn"+T?(hhUu30/N.#dTLiL;6M>3:W+f-X,oCRj"IQ-\s/bl@,`]"tg8scr_Wb@Z=0?q`Umo`&#PMm]r/OW+dYfi"rm;bb=5.i8P_!1K$*G9tET^/C+]`:[W@;1Z,mIo%Ul):ihu%)c"Gkn*+asnEX!q=f/oDOOTF!a-.5PXoS;G4MVl!EB0qt?1hkB9b[&[L*-e`8`d"^*E0</Q>4FpeV,:bQ#VC>Un?`n1)+Fu!:'<K#!X<_.d,m8"?VC>kSLS8q)"G?[L0+1H(VAW`SR]a#=V"J$i-e`8VdA^Am,Be&UWaT7>-3e@=UktYXs86]L,`CLO+[-AaY<c908#Vh#"Q3O(nuLFoXB@72%V'($Ules7-7W_8VA`Ae,t<=IVE&;aVQ?I?FFd`o-a%>;ESFhcpSkMKUEg*@,o11$BnlDWIB:gRU`<WNb4KKFCke&","".:VGUT0\uUL*re'>.-SoYiC"luCQ`IJDX@[R--%9Wt/;KM@-e`8]VFb,Y-a%6`UkW5)IB9+kV(>Jl](Be6,_:LF0.oOCVGU\kn#F2,V"J$ekP/a-Sq12DpTA:oUk)_G1A#@EVEnL!+p3461#$%`pQ(gmUkAO?;m'o(Uk@Y$-!+edUom?BH_tGT7"KH.04&EVVGTiK5:10KX$Kl*T=an6jdDt(-T67D9Su\d-`>'FV(Z,5YF96X"GupMLTJBD@>"7L,n=N3VBK;KYGTMPre&2d4UYurP(>(W-\4mkI%O-k^S-3/H%Z%e,>KC94GNN[#bn[PUnM(%&%68E]Xi.f-e`8hd",JO,sEt2Uk)lu,pki*UP$P\,n=W<Uk%s+&[!-'9n=bg,qEg\Tr;qI,bnTMVh&1O,`QOgVh/7P,\(R=VbCFo,\(R=VbCFo,j&hkVmp(1,ctf2V[?c-,h-QYVqtbW,ctf2V\EJ7,Yr/)VdNj.,TgbNVcI.$,\UpBVt=<m,ctf2VjUlg-`NX4U'4h]gAXSkoX,/'62"uNUk)6/-u*I%=m:#&:RV;5_XUl:-a#^nUk(D9061c4I'm<(s,N$gI"S["-`==%KS,im]<3/'m)<8eGCXBVOO6<^-a1a>K10(),q`p]JV2e2-f.Oe&VJoj'<LFNXCP[_PHGoTMi$*Q$*Itk)27kT0<G((1$;!p-)PA]d",Kt-`)eO0n\$-'<L.DV0lWhqT*H_VAW\;-`i8&C$/i*,d(i</>6Ei!ZOf`MLf,Z+<,*i/@Ai(YGR7/V?pu5,pl7.,`0%eYCL=;/;EBb,plnJd"-O,s.oTBVHc4Z6*,nl9S#_D-3Fc/_Lnuc-a%0Z\nt`3,m,q@rioE;-3HojTd4m0++S&Cd",I+-a^91go2Us=0C<e]gOr4-e`8`Sq1-o^TM:MUk)_EP4WIf4FlqR"?SCgU`"S<hl^aTV"J$h,rU)"Uk+o)VlZmIB7YL--a"=;Uk&]KGHNrCm%/a`+q%'VV"J#t]#Ya:_YIKp,d(j'J`2$E8+q9,UlXH*,m,rCrn0b8-3HojTd4m(-e`9SY=Vf+-:VdNd",&=-`koKWC:*O,mHjgOG!56!Y]@#Uk@<X%BaK70nE\.0<G'sd",P#-]=NE&VJoj'<LFNY'aT$Vj_D#Umn%R"&`i=FL>?Zc_Z:C9S<*8iieauV.ij#-:V[bFGd<YIBSJULD3p?gTDPG5Cq)U^TM9$Uk)_EWq:#9U_u_tP.L"$"+eGH-<=h2G_%==#I)<5Wd.qoqT*H/V@d,1pTA3\U*2/h,(==$'SVA('!1mTWA.[\+s%:uMLee^,<K\O1pp\(-a1`EY[q+!ZBe!0-]=Po0<3t]XT:Ds-RNZO=h.m7,r.J/V#aFA+[ZcS)<Vb062kRLUk)WJ+-'2JP`gjYo<')__LpD%\#t.<V(=_)6*0T*Uk*tP-NIjd'nIh/-`e16EMP2]$*F:\UkQmG.M?H$=n-S.Uo`N(FH)R^B?M/@YAmB8K&1:83/QbmLSUn"!Ttd-;m'go`/aB_-h[rWTG0Q?ZHc`I1$:Fj;m'g_Un697-a2bJUkW,^?*D@!V'/k6d]^b5_LV=SQ`b2LU's-Z6*JZbUk)\Y#Hu6!"HGtuLTefJNtcj7-8oP:.?^p0J?R?&VKlJDbH;j7rd_]M-9Ff+VC#OR-a0KuU^(1a%grnFVDVZSlE4or/;(h4-`l8W[N/Y4T9=Ys*/jL^c`F',Ul0ru-W<;9!NBe[ZH-/si.51eI>2G:O(;C93\rPmd",D$:Ts^GH%YU\MY$p"UnHZG+<)1'8b$MN-e`8XV."g8U;#]0"+[N#->mNJE.KJ5++S&LOL\X#B<TMkUoa'W-^H>5@"Bd%'<L.H]L6+GieqTG,_Oq03X[_od"-[8-bK%#L-8h$,s,T6UkA']-`ku'Uk)tDRbgO`-\8u!O.t#P9]Rf"n#D3pe:[)d/RE+LTM]',6.TV@,_9,6+@?YiV"J$gA$0_EMLf'3J$[XEV'H5gZHbrhV"J$lI>2U(ThKeJ3&<>kMLe_9-`=$`Y8(?%qT*IBVI<d,-_8IW$0PY,;m'g_UmJpm,<Ja-0tD#6lGtD)d",Kd-_TiUN.]CPP)F+d/;)LJ"]I3-MLf#4,!0SN0S(\J-e`8]Vh%WcpP*JZCufj;O0*+HZikOJ,mJ.tNe(P6ZE@toXFnUe,o19I/:h/;kC@7sA;[&V-#R!=VFb#u-a"Fb&VH(o-e`8eVE%U4-a3GDUk)m?-Q>`N`33I>'@(F,b^c@R-a)N+G_%==IB;BhJcoF\+q%'^Y;'C'g8t)TOGM0V-4=V"=m'.",n=WQ/:h/;-*6nmMLf(.4VMV94LJO(LTeoPVHc4Z-e`8`_XU`%?`n7IUkc1GP/qF<B7X@a-]S3Xr./3Z3-.c5);>V!(QG4FoS!"qg@e#cV"J$g-;J?9I">T'-`lke_LT&h-a%-9XE@g-l`M6We?pn,6.T_.Uk)l!ZE39qOFuBf-<"]Z.Hb&W,sH#oUk>>3frc>EJV25B-`l9#0n[a%'<M!]V'KD]qT*HWVBK7A-aBaK$0PYl,p$bKUk$7P[]UW"r3Z_.6-a/&Uk)Gr-a#1@TG0Q?K<?4D,eI@I-8oQd"G'kY0<Ps:"LVK:O1_hJ^-k'Y6*Jrj"G'0>-a%55"HI^iLTefJLg53#-8oP:0sABeJ?R?RVKlJDRB@PZVEJMjB<TMkUk=2h-3FceUk<7Rnr$?oMLfXB+0,5NV'KWr-$'T2!Tt3m;m'gQ4GL-9-a%>9U^7G(IBMNXV(?UllL\eq4I>jB-`kTBd",F%-`OU)ZUJ/Y,s-CRVC>kK,mH^c%'Nt3,mGVF.>.<;6*/`id",J^-_[ps[p<9ug<Ntq;<Kh46/H<&gjrH/-`c<(0S(\J6*-J<Uk)fo&$3;k_5(Ed;m'opUkSX>2Blj@V"#>t,m,r+MLf+\?`O$$VA(?#X0*HlV@7>6-a%7XV/9LsMY(\`Uk=3o1+I!DUkW/_Vj(mEU]Fcr&r-=*$/8`n^UM-8UkAO=;m'f]4GV>Z-a%>9U^7G(IBMNXTfc"3U@`0)4J1!P-`kTBd",F%O/f--V(=_)-*6VcVAW\7[tiHA_Lp,0LTYQKUkAO?;m'o@e;(s:0In"]UMN#B6*0<"e:Cd<=0?6fV!0kp2e$K,Uk@@A;m'iRUk.e*#M*\UUkA[A=+G!Nd"-0o-``mhUk%!u-`LdahLPS"-4XH5iILmNilGeaV(l9O-`-0*60DK<,d(i4EM6W>-4XWIV'0)GYID.Qrd_u`0agXEVC#P5-`iFZU).*oWNI6j$0Mcl62#"@Uk)fo+,3WBUp2o80/mTN3e8aTkH/GL1kC)O-`j!lVGVF0-%9^D!J?BU-e`8_V/]`eqQG_r%Y1t<f<9`UX.$!_-:V[bH)+[Va01=)].=3_;m&j-FFiuW-%9,MVGTr#R]+=KVLtGgUs<['9T76mXfL,%"G<!9pOHs*FG7g4-%9,MVHI/0-a1Ha$0PY4,t;SsUk%s+]#\[?d",Ku\"o9<V@dP=,rTGdUk=c#lH!atVC>g4-a/2!V@d/0!j)2(V?p!L`i^=2VE8)S;m'7H_T@)u+0KIFS:OuB(TuO%3e8aT-e`8dJ[&EF-\cGrUjR%1Jt?6cET^p/A$0MnMLf'S-b.Y<Y=MrXYHAioVDVZUd[k6JV?pkg;P%Ztgk4/PO0Z$'hM0#E1_scHV@lLG1k'>A,j@a2LS:,"1kYAuT<=;"']DLQWh>1mI%/[_-e`8lUk)B:U5!H7%"lXb-`kuOUkA'_O.'jP0pdFeQ`U*-UkA(2-`ku'C$/i:;m'gcUlNXn-VnG^!.cToO.&osjFI$u-b5I;Uk?^l-'iDQMLf(.B=-0&V'I)*Z`Y;t["VfV2h5U^OPt1::Tqu6Uk%s+e#j]?/:q0u,pko.,_>18YCL=;/;EBb,plnJV?p<-g8s6RJV2M4,q`]WC"m!>-a2#\VJfb!pR5ls,bhgB02"th!S]2^(T4o&e:dVQ,q_\:V?'s+Jun2W_LpD7-a%]QUk@L9YH6P/X;,%;,pmDpV"J#D,rT.mUk%s+R`K9$VC>gL-`j[N60DTG,d(hlUo@^7.7\)XU^7G(]WV&Z4Fpf7-a%>98_[NaYHQG$X^h\3-T5XkEKfU\J?JDuV0QACK<?4DVI1G=B=`b1KR=fab)9osMLf@*B<1rEV'I)*-$'T*H05Y362#"CUk)l!B9"DjS=Y8e5#Vu+!MjT-$*I,Vm"(h6-4:t;ZogFK-e`8`V"J#R,rT5'Um:_HMTBRiVC>gH-a$EEUbH)5eug#B%'*\,.Q_>p%#J>.]r]U3Up45%g8q7YOFs+q-4=VR8`sG7$*ItCUGQ=+pR5mnFI'0--%9,MMLecE+<,+d7=co_YCL=6/;;1A,plnJV@d0P-`YZl&a*M/,pm=ZUk)hJ/m;spTd4m(K<B!h=bG9$'<L.AV'KDeo#PUWi.52--a%6Y)2$2b'<M!oV'KD]MTBS<d",Ku-`b!2Ueb9Ts-dWS9U+3*c`G#4H%<$m-:VSKV.j0Gs1@V+rd_]X-\H<<Y8:K'-`Le$FOsgn-?a)OUk)l_MTBJId",Ku8#?57VA)2;+p/?A$0No8--g3Ud",Ktf;5)gV-.O.-:W6UV.j:73BLp-9RsPF!j@/'V--K7MY(T(Ulq,.,9LW*VGU[p!j&p5VFb&f,mJ*5V"J$?;m'uq,a,e7,81S<\qAQ..V<CWVBAhT,@52N'_kd<?`9AFgjrc--f,7?TG/^'K%=4)_Lp\?-a%7WTQa\#[]UW"V"J$c-T5GA4Fpf<!E1d'U`!E;d]r^k"+eG<-<=h27=co_-e`8`Sq16Z^TM:MUk)_EZLhk14FkfN0,$,jU_uR3hl^aTV"J$h\#sYRUk=s/-ltl-U3TmYJulL'V"J$hI?nN<Y=(oU"sYo9MLeK%-`Pm8[6S#V-3Fce)<VJ(-15IuJ\bXe-^I#^X@HQT,rKDIU`!J5\#sEtO#.+:-T5do!NOeHJ?JE)V0QACcE80:,eI@Q-T5Zf,_98$+p0VMrdi&5+[\u*VC#SV-a/X]Ut8n2,!-YI=n-3^WlPc#V?(!$-`iP.@HV!:jK<2GUnKC:8$6WbC$B^6:RV:f_XUl:-a%@*TbJg(g=BP,_Lp\?YHD[%\P,*]6*0l2Uk)bc2%OD,UkW/_YP;f\U^:?%U9U50rdi&d-kenJVC#SV-a/X]UHMnA#L7'51$NcS:RV;8d",F*^V0XrUk)_F,rKAHV'0.>LSecaV'0RK-3e,DUmJT_b/e7aV'0.%P-/LLV'/b4-4X^G1ln<cIBW/h[PUB`,me7IUk>N=.L9`oVB/3TPHG3`["Hp*,r&r;V?pUKYHAj*Mho1F$U\n_;5%:IB<:egMkGm9;m&D8Uklq`P,tnnOFr8e#>8k&I'm<(-_TNN[Wl):ZJJ)#e?pn+6.Tha,_9&4,!ukkUk:8oP)C2,d"+(L:T!S01kAs/RbgO\e?pmf6.T_.,_93#+p/?+Uk:8oRYr%4d"+(%;m&V>e:a@e3>38NXDE-;Jr;?Ld"+(Q-`,ED=cU2H:RV;5%e3e0-b5HlUk?^<-e`9Sd",P<T<!bsUk?_aUoE;j*/2r>CSpnVYC'\:,r]>%Xr1D^J(J8*VEn08Jukpl_Ln-L-a%am&VH(o'<J_sZYWtspR5mnUl!1h->.$u_5(FW$*J'CTG1aPYF97#1k>At-$'SId",:I-`l5TXrgr.nZEl]PcnB\T<;SgUk*CZ12gl4=eoDL3SkVuXsm?f,qri>Tfc(-Qe,gEUlCr?ZE39qOFuBf-<"]Z60DTo,sH#qUo_(tlH!bGd",Ka,HUnoM8rsT,)9D/Vh/8l,ctf2Vh/0i,ct_kVh/0i,ct_kVh/7K,ctf(Vh/:&,ctb<Vh//.,ctb<Vh//.,ct_]Vh/1$,ct_[Vh/1$,ct`dVh/07,ct`bVh/05,ct`bVh/7P,ctf!Vh/7;,cth0Vh/6p,ctekVh/9i,ctaWVh//t,ctaWVh//t,ctaUVh//r,ctaUVh/6L,ctf"Vh/9E,ct`@Vh/1<,ct`DVh/1@,ct`BVh/0=,ct`JVh/7P,ctf2Vh/68,cterVh/9H,ct_uVh/0s,ct_uVh/1$,ct_[Vh/1$,ct`$Vh/1",ct`lVh/0_,ct`lVh/0_,ctf2Vh/0],cta+Vh/0Q,cta)Vh/4W,ctf2Vh//\,ctaKVh//H,ctaIVh//H,ctbFVh//8,ct``Vh/03,ct``Vh/03,ctgJVh/6B,ctiRVh/51,ctfKVh/9k,cth,Vh/5+,ctfbVh/9a,ctagVh//d,ctagVh/4f,ctf\Vh/:R,ct`JVh/0=,ct`JVh/0=,ctbHVh/0K,cta#Vh/0I,cta!Vh/:@,ctgWVh/:%,ct`hVh/0Y,ct`fVh/0Y,ct`fVh/:(,ctg=Vh/:@,ct`@Vh/1>,ct`@Vh/7P,ctf2Vh/7P,ctf2Vh/5L,ctgEVh/7b,ctk;Vh/7b,ctk;Vh/7X,ctk/Vh/7V,cta%Vh/0C,ct`NVh/0A,ct`NVh//:,ctbHVh//:,ctibVh/5E,cti-Vh//r,ctaUVh//h,ctakVh/1N,ctbZVh//,,ctf2Vh/9!,cthEVh/:-,ct_kVh/0o,ct_qVh/0o,ct_qVh/7\,ctk3Vh/1N,ct`0Vh//4,ctbBVh//4,ctbBVh/1J,ct`,Vh/1J,ct`,Vh//b,ctaeVh//X,cta9Vh//V,cta/Vh//6,ctbDVh//8,ctbDVh//6,ctbJVh//<,ctbJVh//<,ctk7Vh//<,ctbJVh/0Y,ct`fVh/0Y,ct`lVh/0_,ct`lVh/0_,cta?Vh//Z,ctk>Vh/:O,ctj2Vh/1O,cti+Vh/:;,ct_oVh/0c,ct`rVh/0e,ct`@Vh/1>,ct`@Vh/1>,cta?Vh/11,cti;Vh/:9,ctagVh/1!,cthhVh/9_,ct`rVh/0e,ct`rVh/0[,ct`hVh/0^,cti$Vh/:3,ct`UVh/:#,cti7Vh/0<,cthoVh/:T,ct`YVh/9e,ctj,Vh/1,,ctbHVh//:,ctb>Vh//0,ctk7Vh/7^,ctf2Vh//k,ctimVh/:;,ctbBVh//4,ctbBVh//4,ctb<Vh/0;,ct`FVh/0?,ct`LVh/0?,ct`0Vh/1N,cta[Vh/7P,ctaBVh/9D,cti3Vh//9,ctiKVh/:4,cta3Vh//P,cta3Vh//R,ctf2Vh/7P,ctbQVh/9:,ctheVh/1N,ct`0Vh/1(,ct__Vh/0s,ct_uVh/.^,ctjaVh/9T,ct`0Vh/4<,ctj[Vh/:T,ct`bVh//8,ctbDVh//6,ctbDVh//6,ctb_Vh/8b,cti+Vh//<,ctbJVh//<,ctbmVh/8^,ctiRVh/3_,ctj:Vh/9U,ct`0Vh/1N,ct`,Vh/1J,ct`,Vh/1J,ct`0Vh/1N,ct`2Vh/1P,ct`2Vh/1P,ct`(Vh/1F,ctf2Vh/7P,ctf2Vh/7P,ctgEVh/4g,cthBVh/7:,ctfhVh/7N,ctg/Vh/7P,ctb<Vh//2,ctb@Vh//(,ctbVVh//(,ctbTVh//&,ct`@Vh//:,ctd;Vh/8,,cti*Vh/1$,ct_aVh/1*,ct_aVh/1*,cta_Vh/0',cta]Vh/0%,cta]Vh/0%,ctaSVh//p,ct`bVh/05,ct`XVh/0),ct`ZVh/0-,ct`ZVh/0-,ctf2Vh/7P,ctf2Vh/1m,ctk>Vh/9`,cte$Vh/7[,cth^Vh/1,,ct_cVh/1,,ctr5Vh/1O,ctiAVh/7P,ct_gVh/1&,ct_]Vh/1&,ct_]Vh//6,cta_Vh/0',cta_Vh/0',ct`lVh//0,ctqbVh/18,ctiXVh/*j,ct_iVh/9e,ctaiVh//`,ctacVh//`,ctacVh//^,ctaaVh//^,ctaaVh//4,cts,Vh/0j,ctiRVh/*4,ct_oVh/:5,ctraVh/0g,cti+Vh//:,ctbHVh//<,ctbJVh/1>,ctt!Vh/0\,cti%Vh/0=,ct`JVh/0=,ct`JVh/0Y,ctf2Vh/)Q,cta!Vh/9e,ct_[Vh/)=,ct`QVh/9d,ctbBVh//4,ctbBVh//4,ct`:Vh/1.,ct_cVh/1,,cttaVh/0=,cti*Vh/(t,ct`dVh/:D,ctt#Vh/0),ctiXVh/(\,cta\Vh/:C,ctu<Vh//n,ctiFVh/.>,ctakVh/:@,ct_qVh/0o,ct_qVh/0o,cttcVh//X,ctiTVh/-_,cta4Vh/7P,ctbFVh//8,ctbFVh//8,cu!/Vh//L,cthbVh/-7,ctaGVh/:',ctaYVh/0A,ct`NVh/0G,ct`TVh/-%,ctbHVh/:',cta_Vh/,f,ctbTVh/9F,ctaYVh/0',cta_Vh/0',cta_Vh/1,,ctf2Vh/1N,ct`0Vh/1N,ct``Vh/01,ct`^Vh/01,cu"LVh/.p,cthn<BX[7-e`8eVD2(eP-<Y^",!0?,sH#nLk.#M,rS[NUP%t/,o12DUk%s+gTDPGV"J$aZE/]iS>gr5[t1n^VD'%b-a%B@UN(GRK<?4D['b&O,u.+/Wd.ru6ABE`W^0l4&$4XpTj_/2,CXF9Z`-b\,n"UU\:H+(U@`5hA:^ub-`kTDd",P;-`kQAXD)$85LO*lV"J$?,7\PgCoLc8.#[^C[#3D\&#@TXVBo/[-XLZC9Y"(-FoHA3UiB4%\&i'p7#&DQ/08:RX>*d1-`6E)4R>['-_o'?U2=1p^RAs&*/*hXT<,p\=bE:A,o1(oVE&!K^T59]re'V7#^^9=G_%==-egp=X/s[phlMYXN.^Bb?`V!\*.rsl,q_2)4c%)(pT*g7NJlHg032K.FFbj]+ee-C\5>sk,n4bfZiOAb,m%KE[!>8Op[EM!>_K6G0QpY\UHqK`2h#P8UBt''-oPk9YmFZKc`<`j/G3<-Q`Q`,Uk)_G,n<-g_LptF-a%-9UhsCrqlUqgV@7VB;m'hAUk.4os4V0m*.uQ.c`FZ6Uk)_GRe1C39SKG@4ps.sVJ01]n#gGdV"J$i-e`9QVI<aM-a%6jUkW4fIB88S9_;Er.iU8pVJ09]n#gGdV"J$i;m'fAUkI.j-Rrh9UkW4f]W?r=7"JY?'H8hYVJ03kK!2P&N.mhk-"^bo%'3eI-`cbjN0R\-#Hhj&KRj-]X0*Hl.Ha_1/6cfqUk)h'hkk1QV"J$l4=b3/]SuO$,mnA6I##tN-VdM^p4](4-#R4L%-CY_\$"C3X"d]N+qA&W/;:3o9"`(kX!(:^&$4S94,`md#DPMpUo@XZ%u+kjVB/$G;m&CeUk?ea-baAYWt[YR,pR[aUk)l5-OOQn/V,AG-EMkK]!6\I-XLE\VBAnf.S`KeAGB;86'_NpUk)`M#EDA*V"\5=m]IQZV"J$g;m'o<>_%\+WeOe*%(0[#5DQlpP_A_+afZX5V"J$g;m'nqN.If""XA:5EKOtV-hD<XFLti*,t;T!FFd`t+\OUAVJ03SdYjoB","#7-"^jA<IlUo]W?r?Uk)hJ-`jS&UkW4fIB88SI.U]%,qCc%VI<XcMN7UUre%WS-qeNDA>r[5c`EflX=8,b;m'fm7"^a!-`lkhUP#uL,t;StVHaD$g@T1&7"L0m,;V,+VJ0:8R\@*0","#X-"^jA<IlUo-e`8`VEnB,lE&YZ%YNlnkH*&]X-1R#,o19YBr#*$Q`SjCX(2J3;m(#FUk"^)-5^H&m=?_]LRN#C*/3nYT<,p\!J?s>,o1)?VE&!KLT89$re'V7.iW*E/V,AG&"6WMOKj:X+U_e:!V]4--e`8bd",AD+N>ENhXOnH2;VajgjuD[VlG\O\qAi<04na_VBA`L.V<Up/GN41YG]JbUNATo=060cX.Itr!o=etbir:o.]B.aVC#Yh;m%8mUkc#G-`jilVA`eYENX")9S$On-a%>;1#$%Xc`b7tJeSId,t;RT$).-gIB7uJ7.ab*+sSloVGUSu&ui6Z6/,`Xca/Q\UkAO?;m'opA;AA',p$>BVE&!8,o19KXup&NT<-EeJV3(\,p$k"$/8fX-`j[(V/T_!8Z\^>Ob@]$,crL$Vh/7P,ctu7Vh.bB,d"I(Vh.53,cuPGVh2MW,csQdVh00j,ctf2Vh,NX,csNcVh0Ks,crdNVh/[\,ctf2Vh4^@,d"j3Vh2)K,csB_Vh4.0,d!.XVh-Dq,ct)sVh-5l,crRHVh/7P,cn!qVh:T<,cn!qVh="+,d#uSVh3=n,cr4>Vh0Ks,cocNVh2nb,cs$UVh0Qu,ctf2Vh="+,d"m4Vh,*L,cuqRVh:$,,cnR,Vh:T<,ctf2Vh/7P,cocNVh=41,d"0uVh-Pu,ctf2Vh=41,ctf2Vh=./,coEDVh:T<,cuhOVh-5l,d"O*Vh="+,coQHVh:N:,ctf2Vh:N:,cmpoVh:N:,ctf2Vh/7P,coKFVh:62,cmXgVh:62,cl8@Vh3:m,d"=$Vh7;4,d$VeVh2\\,ck,uVh4pF,ctf2Vh=(-,ciXKVh4aA,ctf2Vh<q),coEDVh5BS,d#$8Vh/7P,cn!qVh:T<,cn!qVh:T<,ch(tVh1'.,ctf2Vh>$H,d"d1Vh0KsSum)ad",@,-`?nlTljY"Z`Y;tV"J$a-%9aVUk)l_-`LnOCtDtf-%9PY$&#7OIB9+jV(>^X](Be.I":/>-`kTDd",Oh;m'[\@=[V;%u*t;Ta?,!/3[b+"Gl0>>,Tb$W=`;^TA4,UP_6sIn#tt"qi1:>mtP\AW*):Z3OW>+YA%6D,nFYYWG-cLpX`gK/:jqu,p"'Z$0Q`.;m'gXUkag%+,4R%VB1$m;O0TL&:o!!-]UJCXaOK6-`LnOA@l.B-#REI3J3EfIB9\&VAr5d,meAWUk@e(+<kN*"LVT-O/SR!%"n<Nb,j8HVC>F,,mJ.9"G`r3IB:O@[2aBZgTDPGOFuru#YSs,VCQ"M,p$iQ%$"!rO0$/JMe%)/,n=^a=bF5Y-e`8ld",5>s/Y61Uk)_G-"]@j5D+sj-a%/6Uk>5Tde%>>FGIC&-!N/UVHI/(U9B5kre$L6-8T,<3SRm`s0'?bV*#"Z-$F46*._I(-e`8bVHI1e-a%/9Uk=r8qXeR^I"eNs+\OUAW?GPYT:tKMM1^NY+EhXZ=Fhpr,rA1D.A9c:-a/4SC4Ri/]WAXoI">T"-a%>;3SRmhs0'?DV-F9%/7*5,*/F46$EUK_X[uGVgTDPGXK#S&b)8Odd"-W#0<=1`Uk)l3R`KB'UkFH_pP*IST9nd55HM*jN.e%Oe#j]?V@#ck-a%'_TR;1=-`lZ4KWAD*-e`8`VHI7d-a%/9Uk>5Tg@T1FVHH1GlDqR=N.Cm+s/aUFTh05";m'T'KS.MD.B[Hg14^nL,r96a_NA-nU97n"Uk*R7[]UW"V"J$iIB:OmV*%IH,me@TUk@Lu-UMNQ+Fu!:+KW[<Sq12BO038lV(=_)-e`8`d",I*-a/=TUc;Y=bH;j7MjD0SO0>N31kYVr-WV*1[#(p#Q`T*O>_S1,&$5UZUFBCiQ`oX"VC?BR.gBMZ1sT5hnuM:2N2^FY&$?m4<IlUo+KW[5VC>gG-a1Ha&:l;*'<Kk8ZW(:6,m8"7VD2FSO.grS%"n6L0RHJDVBK;Kb,gPCV"J$g+9Q<EKW/=-T<i(-X%@a2a3IgAI"T9)-`59:X<Cq9,oUJH4HH&[(TaqqZ\*nG;m&D(Uk>cD,pI&/VEnki+KVgsnpt*An#gHbTJQoM-#RCLH%kIVIB9\+V&W\cqXeRfI%QMe-[RX"VHJCcT<;siV"J$i,n=^H0n@'6J?7EVV?(!!eug#B^R_4s3DO[Y,(V3<WhS/pUk']cs0-3CUk)_Go(6_fI":_c,&8tb"+u<X,o12Fn:<%`Off]RV"J$h'<KjtV$(.-,m8"7VD2FSO.f,:%"n6L-7_b?VBK;Knq>M6V"J$l-e`9Jd",F&#H>3^*2)5]-e`8]Mja)./5Bn.'U$_3J"iW"]P0fRkG2qaXD'i\2AU(oZWTnFT==&tYEl$FkJhJ/jFcgd-e`9C5M97<8$6PVb^j("pSMY'<.j&t:Th5\9S!)4Of![RKQK*J,r0.jXq=`3ZE2te_YIKh-RN<pUk)m7:SE2q&Yq:GIEjPNL(o"E^T>^Xd"*55;m(U!Y(j%Q%ZkJmVE]%Q,+EA/Vh/6j,ctf2Vh/8q,ctjTVh/8u,ctf)Vh/77,ctf2Vh/6S,ctg+Vh/6l,ctegVh/7P,ctfqVh/72,ctf3Vh/6^,ctecVh/7P,ctg$Vh/6r,cthMVh/6<,cterVh/7P,ctg^Vh/6U,cthMVh/8k,ctjnVh/8k,ctg6Vh/6K,ctf2Vh/9*,ctj`Vh/9*,ctjbVh/5C,ctfWVh/7P,ctjTVh/8q,ctf0Vh/5',ctfMVh/7P,cth)Vh/67,cthMVh/4h,ctgbVh/7P,cti0Vh/6!,cthMVh/9",ctjZVh/9",ctjZVh/7P,ctf2Vh/7P,ctf2Vh/6Y,ctheVh/5X,cthMVh/5P,ctf0Vh/8u,ctjXVh/9_,ctg4Vh/7&,ctj'Vh/5G,ctf2Vh/8q,ctf2Vh/6Y,ctg1Vh/7P,ctfRVh/5:,ctg_Vh/7&,ctg9Vh/6W,ctf$Vh/7P,ctj]Vh/53,cthM!/k1H]=]);(M)[45]=V.F;break;end;end;until false;return Y;end,zx=function(V,V,M)V=M[0X36fb];return V;end,YY=function(V,V,M,Y,n)(n)[V+0b10]=(M);Y=(0x53);return Y;end,oY=function(V,V,M,Y)Y=(nil);V=(nil);M=(0x6f);return V,M,Y;end,CY=function(V,M,Y,n)if M>27 then return-0X2,M,n;else if not(M<0X3e)then else M=V:AY(Y,M,n);end;end;return nil,M;end,xm=function(V,V,M)(M)[0X38]=(nil);M[57]=nil;M[58]=nil;(M)[0X3_b]=(nil);V=(70);return V;end,L=function(V,V,M)M=V[0X4Db_];return M;end,KY=function(V,M,Y,n,t,o,R)local d;d=(nil);d=(nil);local G,g=0b00101_001;while true do if G>41 then for O=0B1,M[0B110010]()do local O,C,U;C,U,O=V:oY(C,U,O);repeat if U>=0B1101111 then O=M[0b11__0010]();C=O/0X2;if O%0X2~=0X0 then local O,T;O,T,Y=V:qY(Y,T,O,M);while true do d,O,T,g=V:uY(t,T,R,C,Y,M,O);if d==0XA2B0 then break;else if d==0Xe4E then continue;else if d~=-2 then else return-0X2,Y,g;end;end;end;end;else V:wY(R,Y,C);end;U=(0x2);else Y+=1;break;end;until false;end;t[0x8]=M[55]();break;else if G<0X74__ then for O=1,n do local n=M[0B110111]();if not(M[10][n])then V:iY(o,O,n,M);else local C=46;while true do if C<=0b101__110 then d,C,g=V:kY(M,C);if d==-2 then return-0X002,Y,g;end;else V:PY(o,M,n,O);break;end;end;end;end;G=(0X74);t[0X7]=R;continue;end;end;end;G=(0b110__11_);while true do d,G,g=V:CY(G,M,t);if d~=-0X2 then else return-2,Y,g;end;end;return nil,Y;end,qm=function(V,V)return V;end,Tm=function(V,M,Y,n,t)if t<0X47 then t=V:Rm(n,t,Y);return 0X6977,t;else if not(t>0x8)then else n[0b101]=M;return 47210,t;end;end;return nil,t;end,Bx=function(V,M,Y,n,t)local o=0X43;repeat if o==0x46__ then break;else o,n,t=V:Fx(Y,n,t,M,o);continue;end;until false;return n,t;end,y=function(...)(...)[...]=nil;end,kY=function(V,V,M)if V[55]==V[0X1]then while-V[0B101111]do return-0X2,M,V[0X3c__];end;end;M=(53);return nil,M;end,rx=function(V,V)V[29][16]=(V[0X3A__]);V[0b11101][0B1110]=(V[0X3F]);end,tY=function(V,V,M)M=(V[0X1a58]);return M;end,hY=function(V,V,M,Y,n)if Y==0x3D then(n)[M+0B0010]=V;return 15891;else n[M+0X3_]=4;end;return nil;end,om=function(V,M)local Y,n;for t=0X1__c,0xa__1__,31 do if t~=0B11100 then if M[48]==M[6]then else n,Y=V:fm(Y,M,n);end;break;else Y=(0X0);n=(0X1);end;end;return Y;end,_Y=function(V,M,Y,n,t,o)if Y[0x1C]==Y[0X1D]then else V:GY(Y,n,t,M);end;Y[0X02D][n+0X3]=(o);end,Pm=function(V,M)local Y,n,t;for o=47,0x65,0X2f do Y,t,n=V:km(M,o,t);if Y==-2 then return-0B10,n;end;end;return nil;end,j=bit32.bxor,D=function(V,M,Y,n)(n)[0Xd]=V.W;if not(not M[11332])then Y=V:v(Y,M);else Y=0X76+(V.ox(V.I[0X8]+M[0b1_11001]+V.I[0B111]>=V.I[0x7]and M[13359]or M[24592]));M[11332]=(Y);end;return Y;end,w=bit32.bor,U=function(V,V,M)V=(M[0X53c2]);return V;end,EY=function(V,M,Y,n,t,o,R)if Y==122 then n,Y=V:aY(t,Y,n,M);return n,0X4eB8,o,Y;else if Y==60 then V:sY(n,R,o);return n,17079,o,Y;else if Y==0X11 then Y=(0b111100);o=#n;return n,20152,o,Y;end;end;end;return n,nil,o,Y;end,Fx=function(V,M,Y,n,t,o)if M[0X1D]~=M[0X1C]then Y,n=V:dx(M,t,n,Y);end;o=(0b10_00110);return o,Y,n;end,Ym=function(V,V,M)V=(M[404]);return V;end,Mx=function(V,M,Y,n,t)if n==29 then(Y[0X1D])[7]=t;if not M[26676]then n=(-0b100000+((V.Kx(M[0X7C35]-M[404]+M[19285],M[0X3632]))+M[9996]));(M)[0x6834]=n;else n=(M[26676]);end;elseif n==0B1110011 then Y[29][0xC]=Y[0X2f];if not M[17664]then n=-0XbFcA+(V.Ax((V.Ax((V.wx((V.ux(M[12633],M[0X13bc])),(M[19285])))))));(M)[0X4500]=(n);else n=V:bx(M,n);end;else if n==0X58 then Y[29][0X4]=Y[0x9];return 12606,n;else if n==0X36 then n=V:xx(Y,n,M);return 10117,n;end;end;end;return nil,n;end,_='\x72\101\u{61}\100\z  f\u{0036}\u{0034}',ex=function(V,V)return V[0B11_1101];end,I={40303,4072348879,2398928358,22242456,1376750934,1837177364,1358975359,2382809448,1647054447},Rm=function(V,V,M,Y)M=0X47;V[0B1010]=Y;return M;end,d=coroutine.yield,VY=function(V,M,Y,n,t,o,R,d,G,g,O,C,U)local T,E;if M==295 then for H=0X001,C,0X1 do local C,u,k;u,k,C=V:lm(C,k,u);local b,s,F;F,k,b,u,s,C=V:pY(u,t,k,b,C,s,F);local r,m,q;m,q,r=V:cY(m,q,r);T,m,q,r,E=V:jY(d,Y,F,G,t,r,O,R,b,u,k,s,g,C,q,U,H,o,m);if T==-0x2 then return-2,n,E;end;end;return 60465,n;else if M==0xdd then V:rY(g,U);elseif M==0b0010010011 then V:gY(g,Y);else if M==0X171 then n=t[0b11011_1]();return 0X77dC,n;else if M~=73 then else g[0X3]=O;return 0Xec31,n;end;end;end;end;return nil,n;end,b="c\u{06F}py",u=bit32,Zx=function(V,M,Y,n,t,o,R)if M<0x57 and M>29 then n=(t[o[0x37]()]);(o)[0B101000]=nil;return 26831,M,n;elseif M<74 then for d=0b1,Y,0X1 do V:Wx(t,o,d);end;M=0B1_01100_0;else if M<0B101_1000 and M>74 then M=(0X4A);if R then(o[0X1D])[0X2]=o[0X2_8];o[0X1d][11]=(t);end;return 0XB__Fe2,M,n;else if M>0x57 then for V=0B1,#o[45],0X3 do for Y=0X73,0X13e,0b110011__1 do if Y>=0XdA then(o[45][V])[o[0B1__0__1101][V+0X1]]=t[o[45][V+2]];break;else if o[0x2A]==o[0X37]then(o)[9]=o[0b00111101];end;end;end;end;M=(0B1010111);return 0Xbfe2,M,n;end;end;end;return nil,M,n;end,BY=function(V,V,M,Y,n,t,o)if not(M>23)then(Y[0X2D__])[o+0b11_]=t;return o,15444,M;else if not(M>0x18)then M=(23);(Y[45])[o+0X2]=V;else o=#Y[0x2D];M=(0x18);Y[45][o+0B1]=n;return o,0X5C89,M;end;end;return o,nil,M;end,pY=function(V,M,Y,n,t,o,R,d)t=(nil);R=(nil);for G=0B1_10111,0X21F,0B1111010 do if G<0x1__2b and G>55 then M=Y[0X3__8]();continue;elseif G>177 and G<421 then n=Y[56]();continue;else if G>421 then R=(t%0B1000);else if G<543 and G>299 then t=Y[0X38]();else if G<177 then o=V:Lm(Y,o);end;end;end;end;end;d=n%8;return d,n,t,M,R,o;end,Vm=function(V,M,Y,n,t)t=nil;for o=0XB,0B1111011,0X3__8 do if o<0X43 then else if o>0X43 then t=V:rm(n,t);else if o>0B0101__1__ and o<0X07b then V:gm();end;end;end;end;M+=((t>0B1111111 and t-0B10000000 or t)*Y);Y*=0X80;return Y,M,t;end,Mm=function(V,V,M)return M-V[3];end,v=function(V,V,M)V=M[11332];return V;end,dm=function(V,M,Y)Y[0x63E6]=(-0x510050ff+(V.ix((V.ux(Y[0X4d_b],Y[5228],V.I[0X7]))+Y[22624]-Y[0X00627d])));Y[10765]=-0B10_0100+((V.ox(Y[0X5860]-Y[11332]))+Y[0X7c35]+Y[0X194]);M=-0X153638_c+(((V.Px(M,(Y[0X627d])))>=Y[0X19b7]and V.I[0X4]or V.I[0X4])-Y[0X146C]-Y[19155]);return M;end,pm=function(V,M,Y)Y=(-0X38227__7e+(V.Ax((V.ix(V.I[0X6]+M[0X53C2__]))+V.I[0X3])));(M)[0X747E]=Y;return Y;end,cm=function(V,M,Y,n,t)Y=(0X2C);repeat if Y~=0B101100 then t[22]=V.G;break;else t[0X14]=(M[V.e]);t[21]=V.z;if not(not n[6583])then Y=n[0x19B7];else(n)[0X2BAa]=(-4294967145+(V.Ax((V.ix((V.Kx((V.wx(n[0X6010],(n[25213]))),n[25213])),n[0X39])))));n[0X6701]=-10681736+(V.Px((V.fx(V.I[0B11]+V.I[6],(n[0X5216])))~=n[23726]and V.I[0X7]or n[0x2c4__4],(n[0X005216])));Y=(-0B11111_00+((V.ox((V.Px((V.kx(n[0x39],(n[0X5216]))),(n[25213])))))+n[0X4ad_3]));(n)[0X19B7]=(Y);end;continue;end;until false;t[0X17]=(M[V._]);t[0x18]=M[V.h];(t)[0X19]=(nil);t[0B1101_0]=(nil);(t)[0X1B]=(nil);t[0X001C]=(nil);Y=(0B1000__00_);while true do if not(Y>0X09)then(t)[0B11_011]=V.tx;(t)[0X1C]=function(...)return(...)[...];end;break;else if Y~=0B1010010 then(t)[0X19]=(pcall);if not(not n[0X1_46C])then Y=(n[0X146C]);else Y=-0X286a05+((V.kx(n[11178]+V.I[0x5]-n[0X31cb],(n[21014])))-V.I[0X1]);(n)[0X146c]=(Y);end;else(t)[26]=V.J;if not(not n[1243])then Y=V:L(n,Y);else Y=(-3783812509+((V.fx(V.I[0X7]+n[0X5216]-V.I[0X5],(n[21014])))-n[0X3__1Cb]));(n)[1243]=Y;end;continue;end;end;end;t[0X1d]=({});t[0x1E]=nil;t[0B111_11]=nil;(t)[0X20]=(nil);(t)[33]=(nil);Y=0X10;while true do if Y==16 then(t)[0B11110]=M[V.b];if not(not n[29822])then Y=n[0X747E];else Y=V:pm(n,Y);end;continue;elseif Y==66 then t[0X21__]=function(M,o,R)if not(R>M)then else return;end;local d=(M-R+1);if d>=0X8 then return o[R],o[R+1],o[R+0x2],o[R+0X3],o[R+0X4],o[R+5],o[R+0x6],o[R+7],t[0X21](M,o,R+0X8);elseif d>=7 then return o[R],o[R+1],o[R+0x2],o[R+0X03],o[R+0b100],o[R+5],o[R+6],t[0X21](M,o,R+0B111);elseif d>=6 then return o[R],o[R+0X1],o[R+2],o[R+0X3],o[R+0x4],o[R+0b101],t[0X21](M,o,R+0b0110);elseif d>=0X5 then return o[R],o[R+1],o[R+0X2],o[R+0x3],o[R+0x4],t[33](M,o,R+0X5);elseif d>=0x4 then return o[R],o[R+0B1],o[R+0B10],o[R+0B11],t[0X21](M,o,R+0X4);else if d>=0b11 then return o[R],o[R+1],o[R+0X2_],t[0X21](M,o,R+0b11);else if not(d>=0B10)then return o[R],t[33](M,o,R+0X1);else return o[R],o[R+0X1],t[33](M,o,R+0X2);end;end;end;end;break;else if Y==47 then(t)[0B11111]=V.x;t[32]=V.M;if not n[0X11C5]then n[22624]=(0X6__22C0eF5+((V.Cx(n[6583]))-n[0X2c44_]+n[0X2bAa]-V.I[9]));(n)[12351]=0X1E+(V.Cx((V.ix(n[0B00111001]-n[0b111001],n[0x342f]))+n[1243]));Y=(0X1536483+((V.ix((V.ux(n[21442],n[0X4aD3]))<n[0B111001]and n[12747]or n[0x2C44]))-V.I[0X4]));n[0X11C5]=(Y);else Y=n[0X11c5];end;end;end;end;t[0B00100010]=0B0;return Y;end,M=table.move,g=error,C=function(V,M,Y,n,t)n=({});(Y)[0X1]=4503599627370496;Y[0X2]=V.Y;(Y)[0B11]=nil;(Y)[4]=(nil);t=(nil);(Y)[0X5]=(nil);(Y)[0B110]=nil;M=(0X58);while true do if M==0x58 then Y[0B11__]=(9007199254740992);(Y)[4]=V.n;if not(not n[0X31cb])then M=n[12747];else M=(40388+((V.ox((V.kx(V.I[0X4],(0X14)))+V.I[0x7]))-V.I[1]));(n)[12747]=(M);end;elseif M==0B100101_0__ then(Y)[0X05]=(4294967296);(Y)[6]=({});break;else if M~=0b1010__111 then else M,t=V:A(M,t,n);end;end;end;(Y)[0B111]=(nil);return M,n,t;end,wx=bit32.rrotate,gx=function(V,M,Y)M=(0X7+(V.ux((V.ux((V.Kx(V.I[1]-Y[0x1Fe9],Y[0X194],Y[6744])))))));Y[0X7603]=M;return M;end,Q=function(V,M)M[0B1011]=V.B;end,_x=function(V,M,Y,n)n=0B11_01;repeat if n==0XD then n=V:Ex(Y,n,M);else if n~=0x8 then else if M[0X3__f]==M[42]then repeat return-0x2,n,(V:ex(M));until false;end;break;end;end;until false;(M[29])[0b10__111]=V.o;(M[0x1D])[28]=V.q;M[0B11101][0X13]=(V.u.band);M[0X1D_][0B11000]=V.w;n=0B1000101;repeat if n==0X3F then M[0B1_11__01][0X15]=V.j;(M[29])[0X1d]=V.P;break;else if n==0X45 then(M[29])[0X14]=V.k;if not Y[0x36Fb]then n=-1376750868+(Y[0X0017C7_]+Y[57]-Y[4549]+V.I[0B101_]-Y[12747]);Y[0X36Fb]=(n);else n=V:zx(n,Y);end;else if n~=0b1100000 then else n=V:Gx(M,Y,n);end;end;end;until false;return nil,n;end,S=function(V,M,Y,n)(Y)[8]=nil;M=0X59;repeat if not(M>=0B1100100_)then M=V:t(n,Y,M);continue;else Y[0x8]=V.d;break;end;until false;Y[0X9]={};Y[0B1010__]=(nil);(Y)[0xB]=nil;M=0X1D;return M;end,HY=function(V)end,P=bit32.rrotate,c=function(V)local M=V[0];return function()local V=903321;local Y=M[3][M[2]];V=V*Y;Y=16718092;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=939661;Y=M[3][M[2]];V=V*Y;Y=12817037;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=572387;Y=M[3][M[2]];V=V*Y;Y=3535974;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=248305;Y=M[3][M[2]];V=V*Y;Y=9841336;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=737565;Y=M[3][M[2]];V=V*Y;Y=13043753;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=723567;Y=M[3][M[2]];V=V*Y;Y=8395073;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=495853;Y=M[3][M[2]];V=V*Y;Y=292515;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=56695;Y=M[3][M[2]];V=V*Y;Y=16388856;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=659373;Y=M[3][M[2]];V=V*Y;Y=5777207;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=968391;Y=M[3][M[2]];V=V*Y;Y=9878574;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=570125;Y=M[3][M[2]];V=V*Y;Y=10404182;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=133439;Y=M[3][M[2]];V=V*Y;Y=8379587;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=1047993;Y=M[3][M[2]];V=V*Y;Y=14856892;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=519425;Y=M[3][M[2]];V=V*Y;Y=5862096;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=679125;Y=M[3][M[2]];V=V*Y;Y=11521713;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=789315;Y=M[3][M[2]];V=V*Y;Y=3651333;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=775889;Y=M[3][M[2]];V=V*Y;Y=15492677;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=637739;Y=M[3][M[2]];V=V*Y;Y=5000466;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=578321;Y=M[3][M[2]];V=V*Y;Y=7371193;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=174753;Y=M[3][M[2]];V=V*Y;Y=3065788;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=6117;Y=M[3][M[2]];V=V*Y;Y=15425938;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=471673;Y=M[3][M[2]];V=V*Y;Y=14101349;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=594711;Y=M[3][M[2]];V=V*Y;Y=6035986;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=54937;Y=M[3][M[2]];V=V*Y;Y=6390579;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=101677;Y=M[3][M[2]];V=V*Y;Y=12568064;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=177091;Y=M[3][M[2]];V=V*Y;Y=48156;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=197539;Y=M[3][M[2]];V=V*Y;Y=16258573;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=793231;Y=M[3][M[2]];V=V*Y;Y=2039421;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=858721;Y=M[3][M[2]];V=V*Y;Y=8558647;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=861667;Y=M[3][M[2]];V=V*Y;Y=3389962;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=546209;Y=M[3][M[2]];V=V*Y;Y=5281524;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=16469;Y=M[3][M[2]];V=V*Y;Y=3619125;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=904889;Y=M[3][M[2]];V=V*Y;Y=1749525;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=928527;Y=M[3][M[2]];V=V*Y;Y=16689247;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=169937;Y=M[3][M[2]];V=V*Y;Y=16042901;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=541771;Y=M[3][M[2]];V=V*Y;Y=12589684;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=44311;Y=M[3][M[2]];V=V*Y;Y=15651034;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=721551;Y=M[3][M[2]];V=V*Y;Y=9013183;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;V=635161;Y=M[3][M[2]];V=V*Y;Y=15820045;V=V+Y;Y=16777216;V=V%Y;M[3][M[2]]=V;end;end,dx=function(V,M,Y,n,t)if Y<=153 then n,t=V:Ix(Y,M,n,t);else n=V:mx(M,n,Y);end;return t,n;end,mm=function(V,M)M[46]=V.g;M[0b101111]=(nil);M[0X30]=nil;M[0x31]=(nil);end,R=function(V,M,Y)Y[0X6__27d]=(1647054475+((V.Cx((V.Cx(V.I[0B1000]))>=M and V.I[0X1]or V.I[0X7]))-V.I[0X9]));(Y)[0x41B8]=-0X4BC8A19+(V.wx((V.ix(Y[12747],V.I[7]))-V.I[0B10]+M,(0X7)));M=(-2457830271+(V.Ax((V.ux(V.I[0X06]-Y[13359]-V.I[0B01],Y[0X3__42F],M)))));(Y)[21014]=(M);return M;end,cY=function(V,V,M,Y)Y=nil;V=(nil);M=(68);return V,M,Y;end,em=function(V,M)local Y,n=95;repeat if Y==0X5f then Y,n=V:Em(n,M,Y);continue;elseif Y==0b1101001_ then return-0x2,n;else if Y~=0X0032 then else Y=(0X69);(M)[0X22]=M[34]+0B10_0;continue;end;end;until false;return nil;end,Gm=function(V,M,Y,n)M[0B110101]=function()local t,o;t,o=V:em(M);if t~=-0X2 then else return o;end;end;if not(not Y[16462])then n=V:zm(n,Y);else(Y)[19285]=-0x074+(((V.Cx((V.ux(Y[0X67_01]))))<=Y[31797]and Y[0X1_7c7]or Y[25574])+Y[5052]);n=(-22242498+((V.ix((V.Kx(V.I[0x8]-V.I[0X2],Y[11332])),V.I[4],Y[0X627D]))+Y[32739]));Y[16462]=n;end;return n;end,QY=function(V,M,Y,n)M=V.F;n=(nil);Y=(0B1110_110);return n,Y,M;end,rY=function(V,V,M)V[0X6]=(M);end,hx=function(V,V,M)V=(M[0x2_8e5]);return V;end,FY=function(V,V)return-V[0X003e];end,im=function(V,M,Y,n)if M>0X27 then n[55]=(function()return(V:om(n));end);if not(not Y[9392])then M=Y[0x24b0];else Y[28751]=(-30+(V.ix((V.Kx((V.Ax(Y[23726]+V.I[2])),Y[25213])),Y[29306],Y[4549])));M=(311+((V.ox((V.ox(Y[0X2A0D]))))-Y[6087]-Y[0x063__E6]));(Y)[9392]=(M);end;else(n)[0x3__A]=(function()local Y,t,o=(n[0X14](n[44],n[34]));for R=0B11001_01,197,0x3c do t,o=V:um(R,n,Y);if t==-0B10 then return o;end;end;end);n[0X3b]=(function()local Y,t;Y,t=V:Pm(n);if Y~=-2 then else return t;end;end);return 0XE906,M;end;return nil,M;end,Sm=function(V,M,Y,n,t,o,R)if Y>14 and Y<0xdc then n={V.F,V.F,nil,V.F,V.F,V.F,nil,V.F,nil,V.F,nil};return t,31212,n,M,R;else if Y<0X75__ then R=(o[0X37]()-79978);else if Y>0X75 and Y<0X143 then t=o[0X7](R);else if Y>0Xdc then M=o[7](R);return t,11355,n,M,R;end;end;end;end;return t,nil,n,M,R;end,fm=function(V,M,Y,n)repeat local t;n,M,t=V:Vm(M,n,Y,t);until t<0B10_000000__;return n,M;end,bx=function(V,V,M)M=V[17664];return M;end,G=getfenv,n=type,A=function(V,M,Y,n)Y=buffer;if not n[23726]then n[31797]=-3969023570+((V.fx((V.ox(M))-V.I[0X6],(V.qx("\60\z\1058",'\z  \24\z\0\0\0\0\0\0\0'))))-n[12747]);n[0X6010]=(-22+((V.ux(V.I[0B111]-V.I[0x9]))+V.I[0X4]>=V.I[0X9]and n[0X31Cb]or V.I[1]));M=0B10100001+((V.wx((V.kx((V.kx(V.I[0B110],(0X11))),(17))),(1)))-n[12747]);n[23726]=(M);else M=(n[0X5CAE]);end;return M,Y;end,nY=function(V,V,M,Y)Y=#M;V=57;return V,Y;end,h='\u{077}r\105t\x65u\0512',V=string.match,ZY=function(V,M,Y,n,t,o)if t>0XF then o[0B101101][M+0B11]=(n);return 3514;else if not(t<0B11000)then else V:WY(Y,o,M);end;end;return nil;end,zY=function(V,V,M,Y)V[45][M+0X2]=(Y);end,T=function(V,M,Y,n,t)n[0b10001]=M[V.a];if not(not Y[21014])then t=(Y[0X5216]);else t=V:R(t,Y);end;return t;end,MY=function(V,V,M,Y)M[Y]=Y+V;end,ox=bit32.countrz,jx=function(V,M,Y,n,t)local o;Y=(0X6__1);repeat if Y<97 then n[0X1D][26]=V.fx;break;else if not(Y>0X4c)then else Y=V:Jx(n,Y,M);continue;end;end;until false;n[0X1D][0XA]=V;Y=(0B111_0011);while true do o,Y=V:Mx(M,n,Y,t);if o==10117 then continue;else if o~=0X313_E then else break;end;end;end;(n[0B11101])[0x9]=V.y;Y=(0B1001000);return Y;end,ax=function(V,M,Y,n,t)n=function()local o,R,d;R,d=V:SY(M,R,d);d,R,o=V:Nx(M,d,R);return o;end;if not t[0X02D4__a]then(t)[0X3C_21]=-0X2B+((V.ux((V.Px((V.kx(t[0X3159],(t[25213]))),(t[0X404E])))))~=t[0x2a0d]and t[12747]or V.I[0x4]);Y=0X17+(((t[25574]>=t[0X19B7]and t[5228]or t[0X5860])<=V.I[0X1]and t[0X747e]or t[6744])-t[0X6aE4]~=t[0B111001]and t[5533]or t[12633]);(t)[0X2D4a]=Y;else Y=(t[0X2d4a]);end;return Y,n;end,Dm=function(V,M,Y,n,t,o,R,d,G,g)if d<0X126__ and d>0B10011100 then M=({});return Y,M,R,G,g,47259,n;else if d<225 and d>0X57 then G,Y=V:Um(G,Y,o,t);return Y,M,R,G,g,47259,n;else if d>0Xe1 then g=o[0X7](t);else if d<0X9C then R,n=V:vm(n,t,R,o);return Y,M,R,G,g,0XB89B,n;end;end;end;end;return Y,M,R,G,g,nil,n;end,l=function(V,M,Y,n,t)local o;n[0X11]=(nil);n[18]=nil;Y=0B1010010_;repeat o,Y=V:X(n,t,Y,M);if o==0XeDf0 then break;else if o==0XA995 then continue;end;end;until false;(n)[0B10011]=V.E;n[0B010100]=(nil);(n)[0x15]=(nil);n[0B10110]=(nil);return Y;end,Hm=function(V,M,Y,n,t,o,R,d,G)local g;d=nil;o=nil;M=(nil);R=(nil);t=nil;for O=0X57,0X126,0x45 do M,R,d,o,t,g,n=V:Dm(R,M,n,G,Y,d,O,o,t);if g~=0Xb89b then else continue;end;end;return n,o,t,R,M,d;end,Jm=function(V,M,Y,n,t)local o,R;if not(Y<=0B11010_0)then if Y==0x069 then Y=(0X34);if t[0b101011]==t[0X1]then while t[0X3]do(t)[53]=(t[0B110101]);end;end;else o,n,Y,M,R=V:hm(n,Y,M,t);if o==0X00622d then return Y,0Xb338,M,n;else if o~=-0B10 then else return Y,-0X2,M,n,R;end;end;end;else if Y~=0X34 then Y=V:_m(Y);return Y,45880,M,n;else return Y,-0x2_,M,n,n*t[0X5]+M;end;end;return Y,nil,M,n;end,kx=bit32.rshift,Ex=function(V,M,Y,n)if n[0B11_011]==n[9]then while n[0X3a_]do n[0B110111],n[1]=n[47],(-89);end;end;if not(not M[0X0__0_270C])then Y=M[9996];else Y=0X13+((V.Kx((V.Ax(M[31797])),M[0x038F3]))-M[10678]+M[0X4dB]);(M)[0X270C]=Y;end;return Y;end,f=false,x=coroutine.wrap,E=tostring,p=function(V)local M,Y,n,t,o,R=({});R,t,o=V:C(R,M,t,o);R=V:S(R,M,t);R=V:O(R,o,t,M);R=V:l(o,R,M,t);R=V:cm(o,R,t,M);R=V:Im(M,R,o);R=V:nm(M,R,t);V:mm(M);R=V:sm(t,R,M);R=V:bm(R,M,t);R=V:xm(R,M);R=V:tm(R,M,t);local o,d,G;o,d,G,R=V:sx(d,G,R,o,t,M);Y,R,n=V:_x(M,t,R);if Y==-0X2 then return n;end;R=V:jx(t,R,M,o);repeat if not(R>0B0111)then M[0X1D][0x12]=d;M[0X1D][15]=(M[49]);if not(not t[0X2386])then R=(t[9094]);else t[0X252__d]=-2684354501+((V.fx(t[0X41B8]+t[0X2__9b6]-t[27364],(t[29791])))-t[17664]);R=1837177297+((V.ix(t[0X3632]+t[0X401e]-t[0X7__fE3],t[0X6834],t[26676]))-V.I[0X6]);(t)[0x2386]=R;end;continue;else Y,R=V:Vx(R,t,M);if Y==4531 then continue;else if Y==13988 then break;end;end;end;until false;(M[0X1D_])[0x0011]=(M[0B110101]);M[0X1D][5]=V.I;return M[63](G,M[9]);end,lY=function(V,V,M)M=V[47]();return M;end,s='r\101adu3\50'}):p()(...);]====]
	group = "Menus and players"
	add("antivcb", "antivcb - run your AntiVCB script (stays on until you leave)", function()
		if _G.CommandBarAntiVCB then return notify("AntiVCB is already on") end
		local compile = loadstring or exec.load
		if type(compile) ~= "function" then return notify("AntiVCB: your executor has no loadstring") end
		local fn, err = compile(ANTIVCB_SOURCE, "=AntiVCB")
		if not fn then
			warn("[CommandBar] AntiVCB didn't load: "..tostring(err))
			return notify("AntiVCB didn't load - see F9")
		end
		_G.CommandBarAntiVCB = true -- shared by every copy of the bar, so re-running the bar doesn't start it twice
		notify("AntiVCB on") -- before it starts, so an error right away isn't hidden by this message
		task.spawn(function()
			local ok, e = pcall(fn)
			if not ok then
				_G.CommandBarAntiVCB = nil
				warn("[CommandBar] AntiVCB error: "..tostring(e))
				notify("AntiVCB error - see F9")
			end
		end)
		return nil
	end)
end

group = "Menus and players"
add("resetall", "resetall - undo every tab on the left", resetAll)

---------------- Locate ----------------
-- ;locate <player>: a bright yellow highlight you can see through walls, a marker with their name and distance,
-- and which way they are from you. It follows them through respawns until ;unlocate. Only you see it.
-- A function rather than a do block: its locals don't count against the 200 the main script may have.
;(function()
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.ResetOnSpawn = "CommandBarLocate", false
	placeGui(screen)
	gui.Destroying:Connect(function() screen:Destroy() end)
	local YELLOW = Color3.fromRGB(255, 220, 40)
	local located = {} -- [player] = {highlight, tag, name, info, character}
	Esp.isLocated = function(p) return located[p] ~= nil end
	local function partOf(p)
		local c = p.Character
		return c and (c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Head"))
	end
	-- "240 studs, ahead on your right, 30 up" (which way is from where your camera faces)
	local function where(p)
		local me, them = root(), partOf(p)
		if not (me and them) then return "can't see them right now (no character)" end
		local offset = them.Position - me.Position
		local dist = math.floor(offset.Magnitude + 0.5)
		if dist < 4 then return "right next to you" end
		local text = dist.." studs"
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local look = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
		if flat.Magnitude > 2 and look.Magnitude > 0.01 then
			flat, look = flat.Unit, look.Unit
			local right = Vector3.new(-look.Z, 0, look.X) -- your right, flat on the ground
			local angle = math.deg(math.atan2(flat:Dot(right), flat:Dot(look))) -- 0 ahead, 90 right, -90 left
			local side = angle > 0 and "right" or "left"
			local a = math.abs(angle)
			if a <= 22.5 then text = text .. ", ahead"
			elseif a <= 67.5 then text = text .. ", ahead on your "..side
			elseif a <= 112.5 then text = text .. ", on your "..side
			elseif a <= 157.5 then text = text .. ", behind you on the "..side
			else text = text .. ", behind you" end
		end
		local up = math.floor(offset.Y + 0.5)
		if math.abs(up) >= 10 then text = text .. ", "..math.abs(up)..(up > 0 and " up" or " down") end
		return text
	end
	local function stop(p)
		local m = located[p]
		located[p] = nil
		if m then m.highlight:Destroy(); m.tag:Destroy() end
	end
	local function start(p)
		stop(p)
		local m = {}
		m.highlight = Instance.new("Highlight")
		m.highlight.Name, m.highlight.DepthMode = p.Name, Enum.HighlightDepthMode.AlwaysOnTop
		m.highlight.FillColor, m.highlight.OutlineColor = YELLOW, YELLOW
		m.highlight.FillTransparency, m.highlight.OutlineTransparency = 0.45, 0
		m.highlight.Parent = screen
		m.tag = Instance.new("BillboardGui")
		m.tag.Name, m.tag.AlwaysOnTop, m.tag.LightInfluence = p.Name, true, 0
		m.tag.Size, m.tag.StudsOffset = UDim2.fromOffset(240, 36), Vector3.new(0, 3.5, 0)
		m.tag.MaxDistance = math.huge
		m.tag.Parent = screen
		local function label(y, height, size)
			local l = Instance.new("TextLabel")
			l.BackgroundTransparency, l.Size, l.Position = 1, UDim2.new(1, 0, 0, height), UDim2.fromOffset(0, y)
			l.Font, l.TextSize, l.TextColor3 = Enum.Font.GothamBold, size, YELLOW
			l.TextStrokeTransparency, l.TextStrokeColor3 = 0, BLACK
			l.Parent = m.tag
			return l
		end
		m.name, m.info = label(0, 18, 15), label(18, 16, 13)
		m.name.Text = "LOCATED: "..p.DisplayName.." (@"..p.Name..")"
		located[p] = m
	end
	track(RunService.RenderStepped:Connect(timed("Locate", function()
		if not next(located) then return end
		local me = root()
		for p, m in pairs(located) do
			if p.Parent ~= Players then
				stop(p)
				notify(p.Name.." left - stopped locating them")
			else
				local part = partOf(p)
				m.highlight.Adornee, m.highlight.Enabled = p.Character, part ~= nil
				m.tag.Adornee, m.tag.Enabled = part, part ~= nil
				if part and me then m.info.Text = math.floor((part.Position - me.Position).Magnitude + 0.5).." studs" end
			end
		end
	end)))
	gui.Destroying:Connect(function() located = {} end)

	group = "ESP"
	add("locate", "locate <player/all> - highlight them through walls and say where they are", function(...)
		local name = table.concat({...}, " ")
		if name:lower() == "all" then
			local n = 0
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= player then start(p); n += 1 end
			end
			return notify(n == 0 and "Nobody else here" or "Locating "..n.." players")
		end
		local p = find(name)
		if not p then return notify("Player not found") end
		if p == player then return notify("That's you") end
		start(p)
		notify("Located "..p.Name..": "..where(p)..(Hide.isHidden(p) and " (they're hidden)" or ""))
		return nil
	end)
	add("unlocate", "unlocate <player/all> - stop locating them (nothing = everyone)", function(...)
		local name = table.concat({...}, " ")
		if name == "" or name:lower() == "all" then
			for p in pairs(located) do stop(p) end
			return notify("Stopped locating everyone")
		end
		local p = find(name)
		if not (p and located[p]) then return notify("Not locating that player") end
		stop(p)
		notify("Stopped locating "..p.Name)
		return nil
	end)
end)()

---------------- Void, anti-AFK, free cam, jumps, fake fling, sit, MM2 ----------------
-- A function rather than a do block: its locals don't count against the 200 the main script may have.
;(function()
	---- The void: Roblox deletes anything that falls below workspace.FallenPartsDestroyHeight
	local voidWas -- the game's own void height, put back by ;uninfvoid and when the bar unloads
	local infVoid, antiVoid, lastSafe, nextCatchMsg = false, false, nil, 0
	local function voidY() -- nil when there is no void (infinite void)
		local y = tonumber(workspace.FallenPartsDestroyHeight) or -500
		if y ~= y then return nil end
		return y
	end
	local setAntiVoid
	local fakeoutQuiet = 0 -- the pause ;fakeout itself set in fakeFlingUntil
	local endFakeout -- set while ;fakeout has you under the map: brings you back
	local function setInfVoid(on, quiet)
		if endFakeout then endFakeout() end
		if on then
			if antiVoid then setAntiVoid(false, true) end
			if voidWas == nil then voidWas = workspace.FallenPartsDestroyHeight end
			-- "not a number": nothing is ever below it, so you can fall forever
			if not pcall(function() workspace.FallenPartsDestroyHeight = 0 / 0 end) then
				infVoid = false
				return notify("Your executor can't change the void height")
			end
			infVoid = true
			if not quiet then notify("Infinite void on - fall as far as you like") end
		else
			infVoid = false
			if voidWas ~= nil then pcall(function() workspace.FallenPartsDestroyHeight = voidWas end) end
			if not quiet then notify("Infinite void off") end
		end
		return nil
	end
	setAntiVoid = function(on, quiet)
		if on and infVoid then setInfVoid(false, true) end
		antiVoid, lastSafe = on, nil
		if not quiet then notify(on and "Anti void on - falling into the void puts you back" or "Anti void off") end
	end
	local function backUp(r)
		if lastSafe then return lastSafe end
		local spawnPad = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
		if spawnPad then return spawnPad.CFrame + Vector3.new(0, 4, 0) end
		return CFrame.new(r.Position.X, (voidY() or 0) + 300, r.Position.Z)
	end
	track(RunService.Heartbeat:Connect(timed("Anti void", function()
		if not antiVoid or endFakeout then return end
		local h, r = hum(), root()
		local y = voidY()
		if not (h and r and y) or h.Health <= 0 then return end
		local pos = r.Position
		-- where you last stood on something, well above the void
		if pos.Y > y + 60 and h.FloorMaterial ~= Enum.Material.Air and os.clock() >= fakeFlingUntil then lastSafe = r.CFrame end
		if pos.Y < y + 40 then
			r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
			char():PivotTo(backUp(r) + Vector3.new(0, 3, 0))
			if os.clock() >= nextCatchMsg then
				nextCatchMsg = os.clock() + 3
				notify("Anti void caught you")
			end
		end
	end)))

	---- Fakeout: drop into the void so it looks like you died, then come back to where you were
	local function fakeout(seconds)
		if endFakeout then return end
		local h, r = hum(), root()
		if not (h and r) or h.Health <= 0 then return notify("You need to be alive for that") end
		if os.clock() < fakeFlingUntil and fakeFlingUntil ~= fakeoutQuiet then return notify("Wait until the fake fling is over") end
		seconds = math.clamp(tonumber(seconds) or 1, 0.3, 10)
		unsit() -- off someone's head
		if h.SeatPart then -- out of a car or chair first, or it comes along
			h.Sit = false
			task.wait()
			if endFakeout or root() ~= r then return end
		end
		if voidWas == nil then voidWas = workspace.FallenPartsDestroyHeight end
		-- no void while you're down there, or you would really die
		if not pcall(function() workspace.FallenPartsDestroyHeight = 0 / 0 end) then
			return notify("Your executor can't change the void height")
		end
		local back, me = r.CFrame, char()
		local under = CFrame.new(back.Position.X, (tonumber(voidWas) or -500) - 25, back.Position.Z) * back.Rotation
		local untilTime = os.clock() + seconds
		fakeoutQuiet = untilTime + 0.5
		fakeFlingUntil = fakeoutQuiet -- anti-fling and anti void leave you alone
		local conn
		local function put(cf)
			r.CFrame = cf
			r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		end
		local function done()
			if not endFakeout then return end
			endFakeout = nil
			fakeoutQuiet = os.clock() + 0.5
			fakeFlingUntil = fakeoutQuiet
			conn:Disconnect()
			if char() == me and r.Parent and h.Health > 0 then put(back) end -- not if you respawned meanwhile
			if not infVoid then pcall(function() workspace.FallenPartsDestroyHeight = voidWas end) end
		end
		endFakeout = done
		conn = RunService.Heartbeat:Connect(function()
			if os.clock() >= untilTime or char() ~= me or not r.Parent or h.Health <= 0 then return done() end
			put(under)
			return nil
		end)
		put(under)
		return nil
	end

	---- Anti-AFK: Roblox kicks you after 20 idle minutes. When it notices you're idle (after about 2 minutes, then every
	-- half minute) this sends some input, a bit different each time. It does nothing while you're playing yourself.
	-- Roblox says how long you've been idle: if that keeps growing, the input didn't count, and the other way is tried.
	-- The developer console (F9) says every 5 minutes how it's going.
	local afkConn
	local function setAntiAfk(on)
		if afkConn then afkConn:Disconnect(); afkConn = nil end
		if not on then return end
		local mine
		local lastIdle, lastKind, misses, sent, warned = nil, nil, 0, 0, false
		local function running() return afkConn == mine end

		local function click() -- a right click somewhere along the top edge, where it hits nothing
			local vu = game:GetService("VirtualUser")
			local at = Vector2.new(math.random(0, math.max(1, math.floor(camera.ViewportSize.X))), math.random(0, 4))
			vu:CaptureController()
			vu:Button2Down(at, camera.CFrame)
			task.wait(math.random(5, 25) / 100)
			vu:Button2Up(at, camera.CFrame)
		end
		local function key() -- F15: a key that games don't use
			local vim = game:GetService("VirtualInputManager")
			vim:SendKeyEvent(true, Enum.KeyCode.F15, false, game)
			task.wait(math.random(5, 25) / 100)
			vim:SendKeyEvent(false, Enum.KeyCode.F15, false, game)
		end

		-- Something games can see too, for the ones with their own AFK check. Never the same one twice in a row.
		local extras = {
			jump = function(h) h.Jump = true end,
			look = function() -- look aside for a moment, and back
				local angle = math.rad(math.random(8, 20)) * (math.random(2) == 1 and 1 or -1)
				local function turn(by)
					local around = camera.Focus.Position
					camera.CFrame = CFrame.new(around) * CFrame.Angles(0, by, 0) * CFrame.new(-around) * camera.CFrame
				end
				turn(angle)
				task.wait(math.random(4, 12) / 10)
				turn(-angle)
			end,
			turn = function(_, r) r.CFrame = r.CFrame * CFrame.Angles(0, math.rad(math.random(-60, 60)), 0) end,
			nothing = function() end,
		}
		local function extra()
			local h, r = hum(), root()
			if not (h and r) or h.Health <= 0 or h.Sit or r.Anchored then return end
			if flying or freecam.on or sitState.active or endFakeout or UIS:GetFocusedTextBox() then return end
			local kinds = {}
			for kind in pairs(extras) do
				if kind ~= lastKind then table.insert(kinds, kind) end
			end
			lastKind = kinds[math.random(#kinds)]
			extras[lastKind](h, r)
		end

		mine = player.Idled:Connect(function(idle)
			idle = tonumber(idle) or 0
			if sent > 0 and lastIdle and idle > lastIdle + 10 then misses += 1 else misses = 0 end -- still counting: it didn't notice
			lastIdle = idle
			if misses >= 4 and not warned then
				warned = true
				warn("[CommandBar] Anti-AFK: Roblox still counts you as idle ("..math.floor(idle / 60).." min)")
				notify("Anti-AFK isn't working - you may get kicked")
			elseif misses == 0 then
				warned = false
			end
			task.wait(math.random(0, 80) / 10) -- not at the exact same moment each time
			if not running() then return end
			local first, second = click, key
			if misses % 2 == 1 then first, second = key, click end
			if not pcall(first) then pcall(second) end
			sent += 1
			if misses >= 2 then pcall(second) end
			pcall(extra)
		end)
		afkConn = mine
		task.spawn(function()
			local minutes = 0
			print("[CommandBar] Anti-AFK is on")
			while true do
				task.wait(300)
				if not running() then return end -- switched off or started again
				minutes += 5
				print("[CommandBar] Anti-AFK "..(misses >= 4 and "is NOT getting through" or "is still working").." ("..minutes.." min)")
				if _G.CommandBarAntiVCB then print("[CommandBar] AntiVCB is working") end -- started, and no error since
			end
		end)
	end

	---- Infinite jump: jump again in mid air
	local infJump = false
	track(UIS.JumpRequest:Connect(function()
		if not infJump or flying then return end
		local h = hum()
		if h and h.Health > 0 then h:ChangeState(Enum.HumanoidStateType.Jumping) end
	end))

	---- Free cam: the camera flies on its own, your character stays put
	-- WASD move, E / Space up, Q down, hold right click to look around, Shift fast, Ctrl slow, mouse wheel = speed
	local CAS = game:GetService("ContextActionService")
	local KC = Enum.KeyCode
	local SINK = {KC.W, KC.A, KC.S, KC.D, KC.Q, KC.E, KC.Space, KC.Up, KC.Down, KC.Left, KC.Right}
	local cam = {yaw = 0, pitch = 0, pos = Vector3.zero, vel = Vector3.zero, held = nil, saved = nil, flyWas = nil, wheel = nil}
	local function hold(h) -- keeps your character still (gives back its speed and jump when free cam ends or you respawn)
		if cam.held and cam.held.hum == h then
			if h then h.WalkSpeed, h.JumpPower = 0, 0 end
			return
		end
		local old = cam.held
		if old and old.hum.Parent then old.hum.WalkSpeed, old.hum.JumpPower = old.ws, old.jp end
		cam.held = h and {hum = h, ws = h.WalkSpeed, jp = h.JumpPower} or nil
		if h then h.WalkSpeed, h.JumpPower = 0, 0 end
	end
	local function look() -- which way the camera faces
		local cp = math.cos(cam.pitch)
		return Vector3.new(-math.sin(cam.yaw) * cp, math.sin(cam.pitch), -math.cos(cam.yaw) * cp)
	end
	local function camStep(dt)
		local c = workspace.CurrentCamera
		if not (c and freecam.on) then return end
		c.CameraType = Enum.CameraType.Scriptable
		hold(hum())
		if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
			UIS.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			local d = UIS:GetMouseDelta()
			cam.yaw = cam.yaw - d.X * 0.0035
			cam.pitch = math.clamp(cam.pitch - d.Y * 0.0035, -1.5, 1.5)
		elseif UIS.MouseBehavior == Enum.MouseBehavior.LockCurrentPosition then
			UIS.MouseBehavior = Enum.MouseBehavior.Default
		end
		local forward, right = look(), Vector3.new(math.cos(cam.yaw), 0, -math.sin(cam.yaw))
		local f, s, up = 0, 0, 0
		if not isTyping() then
			local function down(k) return UIS:IsKeyDown(k) and 1 or 0 end
			f = math.max(down(KC.W), down(KC.Up)) - math.max(down(KC.S), down(KC.Down))
			s = math.max(down(KC.D), down(KC.Right)) - math.max(down(KC.A), down(KC.Left))
			up = math.max(down(KC.E), down(KC.Space)) - down(KC.Q)
		end
		local h = hum()
		if f == 0 and s == 0 and up == 0 and h then -- phone joystick and jump button
			local md = h.MoveDirection
			if md.Magnitude > 0.1 then
				local flatLook = Vector3.new(forward.X, 0, forward.Z)
				if flatLook.Magnitude > 0.01 then f, s = md:Dot(flatLook.Unit), md:Dot(right) end
			end
			if h.Jump then up = 1 end
		end
		local boost = UIS:IsKeyDown(KC.LeftShift) and 3 or UIS:IsKeyDown(KC.LeftControl) and 0.25 or 1
		local dir = forward * f + right * s + Vector3.new(0, up, 0)
		local want = dir.Magnitude > 0 and dir.Unit * freecam.speed * boost or Vector3.zero
		cam.vel = cam.vel + (want - cam.vel) * (1 - math.exp(-dt * 10))
		cam.pos = cam.pos + cam.vel * dt
		c.CFrame = CFrame.lookAt(cam.pos, cam.pos + forward)
	end
	freecam.set = function(on, quiet)
		local c = workspace.CurrentCamera
		if on == freecam.on then return end
		if on then
			if not c then return notify("No camera right now") end
			cam.saved = {type = c.CameraType, subject = c.CameraSubject, fov = c.FieldOfView}
			local lv = c.CFrame.LookVector
			cam.pitch, cam.yaw = math.asin(math.clamp(lv.Y, -1, 1)), math.atan2(-lv.X, -lv.Z)
			cam.pos, cam.vel = c.CFrame.Position, Vector3.zero
			cam.flyWas = flying and fly.style or nil -- flying would move you too, so it waits until free cam ends
			if flying then setFly(false) end
			freecam.on = true
			hold(hum())
			pcall(function() -- your character doesn't walk while the keys fly the camera
				CAS:BindActionAtPriority("CommandBarFreecam", function() return Enum.ContextActionResult.Sink end,
					false, Enum.ContextActionPriority.High.Value + 10, table.unpack(SINK))
			end)
			RunService:BindToRenderStep("CommandBarFreecam", Enum.RenderPriority.Camera.Value + 2, timed("Free cam", camStep))
			cam.wheel = UIS.InputChanged:Connect(function(i, gp)
				if gp or not freecam.on then return end
				if i.UserInputType == Enum.UserInputType.MouseWheel then
					freecam.speed = math.clamp(freecam.speed * (1.15 ^ i.Position.Z), 5, 500)
				elseif i.UserInputType == Enum.UserInputType.Touch then
					cam.yaw = cam.yaw - i.Delta.X * 0.005
					cam.pitch = math.clamp(cam.pitch - i.Delta.Y * 0.005, -1.5, 1.5)
				end
			end)
			if not quiet then notify("Free cam on - WASD, Q/E down/up, right click to look, Shift fast, wheel = speed") end
		else
			freecam.on = false
			pcall(function() RunService:UnbindFromRenderStep("CommandBarFreecam") end)
			pcall(function() CAS:UnbindAction("CommandBarFreecam") end)
			if cam.wheel then cam.wheel:Disconnect(); cam.wheel = nil end
			if UIS.MouseBehavior == Enum.MouseBehavior.LockCurrentPosition then UIS.MouseBehavior = Enum.MouseBehavior.Default end
			hold(nil)
			local sv = cam.saved
			if c and sv then
				c.CameraType = sv.type == Enum.CameraType.Scriptable and Enum.CameraType.Custom or sv.type
				local subject = sv.subject
				if not (subject and subject.Parent) then subject = hum() end
				if subject then c.CameraSubject = subject end
				c.FieldOfView = sv.fov
			end
			if cam.flyWas then setFly(true, cam.flyWas) end
			cam.flyWas = nil
			if not quiet then notify("Free cam off") end
		end
		return nil
	end

	---- Fake fling: you get thrown spinning into the air like someone flung you, then you're put back
	local faking = false
	local function fakeFling()
		if endFakeout then endFakeout() end -- back up first
		local h, r = hum(), root()
		if faking then return notify("Already being fake flung") end
		if not (h and r) or h.Health <= 0 then return notify("No character right now") end
		faking = true
		local home, flyWas = r.CFrame, flying and fly.style or nil
		if flying then setFly(false) end
		h.Sit = false
		fakeFlingUntil = os.clock() + 3 -- Anti-fling and anti void leave you alone meanwhile
		h.PlatformStand = true -- limp, like a real fling
		local angle = math.random() * math.pi * 2
		r.AssemblyLinearVelocity = Vector3.new(math.cos(angle) * 90, 160, math.sin(angle) * 90)
		r.AssemblyAngularVelocity = Vector3.new(math.random(-40, 40), 60, math.random(-40, 40))
		notify("Fake fling!")
		task.delay(2, function()
			local h2, r2 = hum(), root()
			if h2 then h2.PlatformStand = false end
			if r2 and r2.Parent then
				r2.AssemblyLinearVelocity, r2.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
				char():PivotTo(home)
			end
			if h2 then pcall(function() h2:ChangeState(Enum.HumanoidStateType.GettingUp) end) end
			fakeFlingUntil, faking = 0, false
			if flyWas then setFly(true, flyWas) end
		end)
		return nil
	end

	---- Murder Mystery 2: murderer red, sheriff blue, innocents green, and the gun the sheriff drops
	local mm2 = {esp = false, gun = false, marks = {}, gunMark = nil, wait = 0, paint = nil}
	local COLORS = {Murderer = Color3.fromRGB(255, 60, 60), Sheriff = Color3.fromRGB(70, 140, 255),
		Innocent = Color3.fromRGB(80, 220, 100), Gun = Color3.fromRGB(255, 150, 30)}
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.ResetOnSpawn = "CommandBarMM2", false
	placeGui(screen)
	gui.Destroying:Connect(function() screen:Destroy() end)
	local function holding(container, name) return container ~= nil and container:FindFirstChild(name) ~= nil end
	local function role(p) -- a tool counts whether it is held or in the backpack
		local bag, c = p:FindFirstChildOfClass("Backpack"), p.Character
		if holding(bag, "Knife") or holding(c, "Knife") then return "Murderer" end
		if holding(bag, "Gun") or holding(c, "Gun") then return "Sheriff" end
		return "Innocent"
	end
	local function mark(name, adornee, label, color, height)
		local m = {}
		m.hl = Instance.new("Highlight")
		m.hl.Name, m.hl.DepthMode = name, Enum.HighlightDepthMode.AlwaysOnTop
		m.hl.FillTransparency, m.hl.OutlineTransparency = 0.55, 0
		m.hl.Parent = screen
		m.tag = Instance.new("BillboardGui")
		m.tag.Name, m.tag.AlwaysOnTop, m.tag.LightInfluence = name, true, 0
		m.tag.Size, m.tag.StudsOffset, m.tag.MaxDistance = UDim2.fromOffset(200, 34), Vector3.new(0, height, 0), math.huge
		m.tag.Parent = screen
		m.text = Instance.new("TextLabel")
		m.text.BackgroundTransparency, m.text.Size, m.text.Font, m.text.TextSize = 1, UDim2.fromScale(1, 1), Enum.Font.GothamBold, 13
		m.text.TextStrokeTransparency, m.text.TextStrokeColor3 = 0, BLACK
		m.text.Parent = m.tag
		m.set = function(a, text, col)
			m.hl.Adornee, m.tag.Adornee = a, (a and a:IsA("Model")) and (a:FindFirstChild("HumanoidRootPart") or a:FindFirstChild("Head")) or a
			m.hl.FillColor, m.hl.OutlineColor, m.text.TextColor3, m.text.Text = col, col, col, text
		end
		m.set(adornee, label, color)
		m.remove = function() m.hl:Destroy(); m.tag:Destroy() end
		return m
	end
	local function clearPlayers()
		for p, m in pairs(mm2.marks) do m.remove(); mm2.marks[p] = nil end
	end
	local function clearGun()
		if mm2.gunMark then mm2.gunMark.remove(); mm2.gunMark = nil end
	end
	local function update()
		if mm2.esp then
			for _, p in ipairs(Players:GetPlayers()) do
				local c = p.Character
				if p ~= player and c and not Hide.isHidden(p) and not (Esp.isLocated and Esp.isLocated(p)) then
					local r = role(p)
					local text = p.DisplayName.."\n"..r
					if mm2.marks[p] then mm2.marks[p].set(c, text, COLORS[r]) else mm2.marks[p] = mark(p.Name, c, text, COLORS[r], 3.4) end
				elseif mm2.marks[p] then
					mm2.marks[p].remove(); mm2.marks[p] = nil
				end
			end
			for p, m in pairs(mm2.marks) do
				if p.Parent ~= Players then m.remove(); mm2.marks[p] = nil end
			end
		end
		if mm2.gun then
			local g = mm2.gunPart -- what MM2 calls the gun a dead sheriff drops (watched for, see setMm2Gun)
			if g and not g:IsDescendantOf(workspace) then g, mm2.gunPart = nil, nil end
			if g then
				if mm2.gunMark then mm2.gunMark.set(g, "GUN", COLORS.Gun) else mm2.gunMark = mark("GunDrop", g, "GUN", COLORS.Gun, 2) end
			else
				clearGun()
			end
		end
	end
	track(RunService.Heartbeat:Connect(timed("MM2 ESP", function(dt)
		if not (mm2.esp or mm2.gun) then return end
		mm2.wait = mm2.wait - dt
		if mm2.wait > 0 then return end
		mm2.wait = 0.3
		pcall(update)
	end)))
	local function setMm2Esp(on, quiet)
		mm2.esp, Esp.mm2 = on, on -- normal ESP leaves everyone to MM2 ESP while it is on
		if on then mm2.wait = 0 else clearPlayers() end
		if mm2.paint then mm2.paint() end
		if not quiet then notify(on and "MM2 ESP on - red murderer, blue sheriff, green innocent" or "MM2 ESP off") end
	end
	local function setMm2Gun(on, quiet)
		mm2.gun = on
		if mm2.gunWatch then mm2.gunWatch:Disconnect(); mm2.gunWatch = nil end
		if on then
			mm2.wait = 0
			-- one search now, then the game tells us when a gun is dropped (no searching the whole map over and over)
			mm2.gunPart = workspace:FindFirstChild("GunDrop", true)
			mm2.gunWatch = workspace.DescendantAdded:Connect(timed("MM2 gun ESP (watching for guns)", function(o)
				if o.Name == "GunDrop" then mm2.gunPart, mm2.wait = o, 0 end
			end))
		else
			mm2.gunPart = nil
			clearGun()
		end
		if mm2.paint then mm2.paint() end
		if not quiet then notify(on and "MM2 gun ESP on - the dropped gun shows through walls" or "MM2 gun ESP off") end
	end
	local function whoIsWho()
		local murderer, sheriff = {}, {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= player then
				local r = role(p)
				if r == "Murderer" then table.insert(murderer, p.DisplayName) elseif r == "Sheriff" then table.insert(sheriff, p.DisplayName) end
			end
		end
		local mine = role(player)
		notify("Murderer: "..(#murderer > 0 and table.concat(murderer, ", ") or "unknown")
			.." | Sheriff: "..(#sheriff > 0 and table.concat(sheriff, ", ") or "unknown")
			..(mine ~= "Innocent" and " | You: "..mine or ""))
	end
	-- the MM2 tab
	;(function()
		make("TextLabel", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10), BorderSizePixel=0, TextSize=13,
			TextWrapped=true, Text="Murder Mystery 2. Roles come from who carries the Knife or the Gun."}, mm2Page)
		local espRow, gunRow = row(mm2Page, 2, ""), row(mm2Page, 3, "")
		local whoRow = row(mm2Page, 4, "Who is the murderer and sheriff?")
		make("TextLabel", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10 + 4 * 42), BorderSizePixel=0, TextSize=13,
			TextWrapped=true, Text="Red = murderer   Blue = sheriff   Green = innocent   Orange = dropped gun"}, mm2Page)
		mm2.paint = function()
			espRow.Text = "MM2 ESP: "..(mm2.esp and "On" or "Off")
			gunRow.Text = "Gun drop ESP: "..(mm2.gun and "On" or "Off")
		end
		mm2.paint()
		addReset(espRow, function() setMm2Esp(false) end)
		addReset(gunRow, function() setMm2Gun(false) end)
		espRow.Activated:Connect(function() setMm2Esp(not mm2.esp) end)
		gunRow.Activated:Connect(function() setMm2Gun(not mm2.gun) end)
		whoRow.Activated:Connect(whoIsWho)
	end)()

	-- the bar unloading puts everything back
	gui.Destroying:Connect(function()
		if endFakeout then endFakeout() end
		if infVoid then setInfVoid(false, true) end
		antiVoid = false
		setAntiAfk(false)
		freecam.set(false, true)
		infJump = false
		if mm2.gunWatch then mm2.gunWatch:Disconnect(); mm2.gunWatch = nil end
		clearPlayers(); clearGun()
	end)

	-- the Reset buttons in the Commands tab switch these off too
	local function alsoReset(title, fn)
		local old = tabResets[title]
		tabResets[title] = function() old(); fn() end
	end
	alsoReset("World", function() if infVoid then setInfVoid(false, true) end; setAntiVoid(false, true) end)
	alsoReset("Movement", function() infJump = false end)
	alsoReset("Camera and screen", function() freecam.set(false, true) end)
	alsoReset("ESP", function() setMm2Esp(false, true); setMm2Gun(false, true) end)
	alsoReset("Menus and players", function() setAntiAfk(false) end)

	---- Commands
	group = "World"
	add("infvoid", "infvoid - fall forever, the void never deletes you", function() setInfVoid(true) end)
	add("uninfvoid", "uninfvoid - the void is back", function() setInfVoid(false) end)
	add("antivoid", "antivoid - falling into the void puts you back where you stood", function() setAntiVoid(true) end)
	add("unantivoid", "unantivoid - stop anti void", function() setAntiVoid(false) end)
	group = "Menus and players"
	add("antiafk", "antiafk - Roblox won't kick you for being idle", function() setAntiAfk(true); notify("Anti-AFK on") end)
	add("unantiafk", "unantiafk - stop anti-AFK", function() setAntiAfk(false); notify("Anti-AFK off") end)
	group = "Camera and screen"
	add("freecam", "freecam <speed> - fly the camera around, your character stays put", function(a)
		if tonumber(a) then freecam.speed = math.clamp(tonumber(a), 5, 500) end
		if freecam.on then return notify("Free cam speed "..math.floor(freecam.speed)) end
		freecam.set(true)
		return nil
	end)
	add("unfreecam", "unfreecam - camera back on you", function() freecam.set(false) end)
	add("fc", "fc - same as freecam", function(...) commands.freecam(...) end)
	add("unfc", "unfc - same as unfreecam", function() commands.unfreecam() end)
	group = "Movement"
	add("infjump", "infjump - jump again in mid air", function() infJump = true; notify("Infinite jump on") end)
	add("uninfjump", "uninfjump - stop infinite jump", function() infJump = false; notify("Infinite jump off") end)
	add("fakeout", "fakeout <seconds> - drop into the void like you died, then come back (1 second if you don't say)", fakeout)
	add("fakefling", "fakefling - get thrown spinning like you were flung, then put back", fakeFling)
	add("unsit", "unsit - stand up", function()
		local h = hum()
		if not h then return end
		h.Sit = false
		h.Jump = true -- also gets you off a seat
	end)
	group = "ESP"
	add("mm2", "mm2 - open the MM2 tab", function() showTab("mm2") end)
	add("mm2esp", "mm2esp - MM2: murderer red, sheriff blue, innocents green", function() setMm2Esp(true) end)
	add("unmm2esp", "unmm2esp - stop MM2 ESP", function() setMm2Esp(false) end)
	add("mm2gun", "mm2gun - MM2: show the dropped gun through walls", function() setMm2Gun(true) end)
	add("unmm2gun", "unmm2gun - stop MM2 gun ESP", function() setMm2Gun(false) end)
	add("mm2roles", "mm2roles - say who is the murderer and sheriff", whoIsWho)
end)()

---------------- Xray and stare ----------------
-- ;xray: the map goes see-through on your screen only (players stay solid). ;stareat: you keep facing someone.
-- A function rather than a do block: its locals don't count against the 200 the main script may have.
;(function()
	local xray = {on = false, amount = 0.7, saved = {}, added = nil, gen = 0} -- saved: [part] = its own transparency
	local function onCharacter(part) -- part of a player or NPC (anything with a Humanoid)
		local p = part.Parent
		while p and p ~= workspace do
			if p:FindFirstChildOfClass("Humanoid") then return true end
			p = p.Parent
		end
		return false
	end
	local function seeThrough(o)
		if xray.saved[o] ~= nil or not o:IsA("BasePart") or o:IsA("Terrain") or onCharacter(o) then return end
		if o.Transparency >= xray.amount then return end -- already see-through enough
		xray.saved[o] = o.Transparency
		o.Transparency = xray.amount
	end
	local function setXray(on, amount)
		if amount then xray.amount = math.clamp(amount, 0, 1) end
		if xray.added then xray.added:Disconnect(); xray.added = nil end
		for part, was in pairs(xray.saved) do pcall(function() part.Transparency = was end) end
		xray.saved, xray.on, xray.gen = {}, on, xray.gen + 1
		if not on then return end
		-- the map is done a few thousand parts per frame, so a big map doesn't freeze the game
		local gen, all = xray.gen, workspace:GetDescendants()
		task.spawn(function()
			for i, o in ipairs(all) do
				if xray.gen ~= gen then return end -- switched off or changed meanwhile
				if o:IsA("BasePart") then pcall(seeThrough, o) end
				if i % 3000 == 0 then task.wait() end
			end
		end)
		-- parts the game adds later (they may not have their Humanoid yet, so a moment later)
		xray.added = workspace.DescendantAdded:Connect(timed("Xray (new parts)", function(o)
			if not o:IsA("BasePart") then return end
			task.defer(function() if xray.on and o.Parent then pcall(seeThrough, o) end end)
		end))
	end

	local stare = {target = nil, hum = nil, autoWas = nil}
	local function stopStare()
		if stare.hum and stare.hum.Parent and stare.autoWas ~= nil then stare.hum.AutoRotate = stare.autoWas end
		stare.target, stare.hum, stare.autoWas = nil, nil, nil
	end
	fly.stopStare = stopStare -- for the stare window
	fly.staring = function() return stare.target end
	fly.stareAt = function(p)
		stopStare()
		stare.target = p
	end
	track(RunService.RenderStepped:Connect(timed("Stare", function()
		local p = stare.target
		if not p then return end
		if p.Parent ~= Players then
			stopStare()
			return notify(p.Name.." left - stopped staring")
		end
		local h, r = hum(), root()
		local c = p.Character
		local them = c and (c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Head"))
		if not (h and r and them) or flying or h.Sit then return end
		if stare.hum ~= h then -- first frame, or you respawned: remember this body's own turning
			stare.hum, stare.autoWas = h, h.AutoRotate
		end
		h.AutoRotate = false -- or walking would turn you away again
		local flat = Vector3.new(them.Position.X, r.Position.Y, them.Position.Z) -- face them, stay upright
		if (flat - r.Position).Magnitude > 0.1 then r.CFrame = CFrame.lookAt(r.Position, flat) end
		return nil
	end)))

	tabResets["World"] = (function(old) return function() old(); setXray(false) end end)(tabResets["World"])
	tabResets["Movement"] = (function(old) return function() old(); stopStare() end end)(tabResets["Movement"])
	gui.Destroying:Connect(function() setXray(false); stopStare() end)

	group = "World"
	add("xray", "xray <amount> - see through the map (0-1 or %, players stay solid)", function(a)
		local n = tonumber(a)
		if n and n > 1 then n = n / 100 end
		setXray(true, n)
		notify("Xray on ("..math.floor(xray.amount * 100 + 0.5).."%)")
	end)
	add("unxray", "unxray - the map back to normal", function() setXray(false); notify("Xray off") end)
end)()

---------------- Command windows ----------------
-- Small windows that open when you type a command in the bar (;fps, ;fly, ;esp, ...).
-- Drag the title to move one (where you leave it is saved), X closes it. Options > Command windows turns them off.
-- A function rather than a do block: its locals don't count against the 200 the main script may have.
;(function()
	local W, ROW, TOP = 270, 30, 26
	local windowsOn, spots, open = true, {}, {} -- open[id] = {frame = the window, refresh = {functions}}
	local fps, frameCount, frameTime, sinceRefresh = 0, 0, 0, 0
	local lastCf = 5 -- the speed cfspeed goes back to when you switch it on in its window
	local function show(v) return v and "On" or "Off" end
	local function fmt(v)
		v = tonumber(v) or 0
		if v == math.floor(v) then return tostring(math.floor(v)) end
		return (string.format("%.2f", v):gsub("0+$", ""))
	end
	local function hasBody() return hum() ~= nil and root() ~= nil end

	-- each row is {"text", label()}, {"button", label(), click(), reset()} or {"number", name, get(), set(value), step, reset()}
	-- (no reset: no Reset button). Walk speed, gravity and so on go back to what the game had.
	local defs = {
		fps = {"FPS", {
			{"text", function() return "FPS: "..math.floor(fps + 0.5) end},
			{"text", function() return "Ping: "..math.floor(player:GetNetworkPing() * 1000).." ms" end},
			{"text", function() return "Players: "..#Players:GetPlayers() end},
		}},
		fly = {"Fly", {
			{"button", function() return "Fly: "..show(flying) end, function()
				if flying then setFly(false) else setFly(true, fly.style) end
			end, function() setFly(false) end},
			{"button", function() return "Style: "..(fly.style == "superman" and "Superman" or "Normal") end, function()
				local style = fly.style == "superman" and "normal" or "superman"
				if flying then setFly(true, style) else fly.style = style end
			end, function()
				if flying and fly.style ~= "normal" then setFly(true, "normal") else fly.style = "normal" end
			end},
			{"number", "Speed", function() return flySpeed end, function(v) flySpeed = math.max(v, 0) end, 10,
				function() flySpeed = options["Fly speed"].get() end},
			{"text", function() -- how fast you are really going, boost included
				local now = flying and fly.speed and math.floor(fly.speed.Magnitude + 0.5) or 0
				return "Now: "..now..(flying and fly.boosting and "  BOOST x"..fmt(fly.boost) or "")
			end},
			{"number", "Boost x", function() return fly.boost end, function(v) fly.boost = math.clamp(v, 1, 10) end, 0.25,
				function() fly.boost = 1.5 end},
			{"button", function()
				local k = keys["Fly boost"]
				return "Boost key: "..(k == NONE and "None" or k.Name) -- sfly also boosts with left click
			end, function() showTab("keys") end, function() keys["Fly boost"] = defaults["Fly boost"]; refreshKeys() end},
		}},
		movement = {"Movement", {
			{"number", "Walk speed", function() return hum().WalkSpeed end, function(v) if hasBody() then change(hum(), "WalkSpeed", math.max(v, 0)) end end, 2,
				function() undo(hum(), "WalkSpeed") end},
			{"number", "Jump power", function() return hum().JumpPower end, function(v) if hasBody() then setJump(math.max(v, 0)) end end, 5,
				function() undo(hum(), "JumpPower", "UseJumpPower") end},
			{"number", "Gravity", function() return workspace.Gravity end, function(v) change(workspace, "Gravity", math.max(v, 0)) end, 10,
				function() undo(workspace, "Gravity") end},
			{"button", function() return "Noclip: "..show(noclip) end, function() setNoclip(not noclip) end, function() setNoclip(false) end},
			{"button", function() return "Anti-fling: "..options["Anti-fling"].get() end, function()
				local o = options["Anti-fling"]
				o.set(o.get() == "On" and "Off" or "On")
			end, function() options["Anti-fling"].set(nil) end},
		}},
		camera = {"Camera", {
			{"number", "FOV", function() return camera.FieldOfView end, function(v) change(camera, "FieldOfView", math.clamp(v, 1, 120)) end, 5,
				function() undo(camera, "FieldOfView") end},
			{"number", "Max zoom", function() return player.CameraMaxZoomDistance end, function(v) change(player, "CameraMaxZoomDistance", math.max(v, 0.5)) end, 10,
				function() undo(player, "CameraMaxZoomDistance") end},
		}},
		coords = {"Position", {
			{"text", function()
				local p = root().Position
				return string.format("X %d  Y %d  Z %d", math.floor(p.X + 0.5), math.floor(p.Y + 0.5), math.floor(p.Z + 0.5))
			end},
			{"button", function() return "Copy position" end, function()
				if type(exec.setclipboard) ~= "function" then return notify("Your executor can't copy") end
				local p = root().Position
				exec.setclipboard(string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z))
				notify("Position copied")
				return nil
			end},
			{"button", function() return "Save position" end, function() commands.savepos() end},
			{"button", function() return "Go to saved position" end, function() commands.loadpos() end},
		}},
		freecam = {"Free cam", {
			{"button", function() return "Free cam: "..show(freecam.on) end, function() freecam.set(not freecam.on) end, function() freecam.set(false) end},
			{"number", "Speed", function() return freecam.speed end, function(v) freecam.speed = math.clamp(v, 5, 500) end, 10,
				function() freecam.speed = 60 end},
		}},
		esp = {"ESP", {
			{"button", function() return "ESP: "..show(Esp.on) end, function() Esp.set(not Esp.on) end, function() Esp.set(false) end},
		}},
	}
	for _, label in ipairs({"ESP chams", "ESP outline", "ESP names", "ESP health", "ESP transparent", "ESP team colors"}) do
		table.insert(defs.esp[2], {"button", function() return label:sub(5, 5):upper()..label:sub(6)..": "..options[label].get() end, function()
			local o = options[label]
			o.set(o.get() == "On" and "Off" or "On")
			if o.get() == "On" and not Esp.on then Esp.set(true) end -- turning a part on shows ESP
		end, function() options[label].set(nil) end})
	end
	-- which window each command opens
	local opens = {fps="fps", ping="fps", count="fps", fly="fly", sfly="fly", -- (cfspeed opens nothing: ;guicfspeed does)
		
		speed="movement", jump="movement", gravity="movement", noclip="movement", fov="camera", zoom="camera",
		coords="coords", freecam="freecam", fc="freecam", esp="esp", chams="esp", espoutline="esp", espnames="esp", esphealth="esp", esptransparent="esp"}

	-- one drag for every window
	local T = Enum.UserInputType
	local drag -- {id, frame, input, start, from}
	local function fit(frame, x, y)
		local screen, size = gui.AbsoluteSize, frame.AbsoluteSize
		return math.clamp(x, 0, math.max(0, screen.X - size.X)), math.clamp(y, 0, math.max(0, screen.Y - size.Y))
	end
	track(UIS.InputChanged:Connect(function(i)
		if not drag then return end
		if i == drag.input or (drag.input.UserInputType == T.MouseButton1 and i.UserInputType == T.MouseMovement) then
			local delta = i.Position - drag.start
			local x, y = fit(drag.frame, drag.from.X + delta.X, drag.from.Y + delta.Y)
			drag.frame.Position = UDim2.fromOffset(x, y)
			spots[drag.id] = {math.floor(x), math.floor(y)}
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if drag and (i == drag.input or i.UserInputType == drag.input.UserInputType) then drag = nil end
	end))

	local function refresh(win)
		for _, f in ipairs(win.refresh) do pcall(f) end -- a value can be missing for a moment, e.g. while you respawn
	end
	local function close(id)
		local win = open[id]
		open[id], Size.live[id] = nil, nil
		if id == "fly" then fly.windowOpen = false end
		if win and win.closed then win.closed() end
		if win then win.frame:Destroy() end
	end
	local function build(id)
		local title, rows = defs[id][1], defs[id][2]
		local count = 0
		for _ in pairs(open) do count += 1 end
		local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(W, TOP + #rows * (ROW + 4) + 22),
			Position=UDim2.new(1, -W - 12, 0, 70 + count * 36), Active=true}, gui)
		local head = make("TextLabel", {Size=UDim2.new(1, id == "movement" and 0 or -TOP, 0, TOP), Text="  "..title, TextSize=14,
			TextXAlignment=Enum.TextXAlignment.Left, Active=true}, frame)
		if id ~= "movement" then -- the speed window has no X: only ;unspeed closes it
			make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
				.Activated:Connect(function() close(id) end)
		end
		head.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				drag = {id = id, frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
			end
		end)
		local win = {frame = frame, refresh = {}}
		local function resetFor(y, reset)
			make("TextButton", {Size=UDim2.fromOffset(46,ROW), Position=UDim2.new(1,-52,0,y), Text="Reset", TextSize=12}, frame)
				.Activated:Connect(function()
					local ok, err = pcall(reset)
					if not ok then warn("[CommandBar] "..title..": "..tostring(err)) end
					refresh(win)
				end)
		end
		for n, r in ipairs(rows) do
			local y = TOP + 4 + (n - 1) * (ROW + 4)
			if r[1] == "text" then
				local l = make("TextLabel", {Size=UDim2.new(1,-12,0,ROW), Position=UDim2.fromOffset(6,y), BorderSizePixel=0,
					TextSize=14, TextXAlignment=Enum.TextXAlignment.Left, Text=""}, frame)
				table.insert(win.refresh, function() l.Text = " "..r[2]() end)
			elseif r[1] == "button" then
				local b = make("TextButton", {Size=UDim2.new(1,r[4] and -62 or -12,0,ROW), Position=UDim2.fromOffset(6,y), TextSize=14, Text=""}, frame)
				if r[4] then resetFor(y, r[4]) end
				local function paint() b.Text = r[2]() end
				b.Activated:Connect(function()
					local ok, err = pcall(r[3])
					if not ok then warn("[CommandBar] "..title..": "..tostring(err)) end
					refresh(win)
				end)
				table.insert(win.refresh, paint)
			else -- number: name, minus, box, plus, reset
				make("TextLabel", {Size=UDim2.new(1,-180,0,ROW), Position=UDim2.fromOffset(6,y), BorderSizePixel=0, TextSize=13,
					TextXAlignment=Enum.TextXAlignment.Left, Text=" "..r[2]}, frame)
				local minus = make("TextButton", {Size=UDim2.fromOffset(26,ROW), Position=UDim2.new(1,-170,0,y), Text="-", TextSize=16}, frame)
				local box = make("TextBox", {Size=UDim2.fromOffset(54,ROW), Position=UDim2.new(1,-140,0,y), Text="", TextSize=14,
					ClearTextOnFocus=false}, frame)
				local plus = make("TextButton", {Size=UDim2.fromOffset(26,ROW), Position=UDim2.new(1,-82,0,y), Text="+", TextSize=16}, frame)
				resetFor(y, r[6])
				local function set(v)
					local ok, err = pcall(r[4], v)
					if not ok then warn("[CommandBar] "..title..": "..tostring(err)) end
					refresh(win)
				end
				local function current() local ok, v = pcall(r[3]); return ok and tonumber(v) or 0 end
				minus.Activated:Connect(function() set(current() - r[5]) end)
				plus.Activated:Connect(function() set(current() + r[5]) end)
				box.FocusLost:Connect(function()
					local v = tonumber(box.Text)
					if v then set(v) else refresh(win) end
				end)
				table.insert(win.refresh, function() if not box:IsFocused() then box.Text = fmt(r[3]()) end end)
			end
		end
		open[id] = win
		if id == "fly" then fly.windowOpen = true end
		Size.window(id, frame, W, TOP + #rows * (ROW + 4) + 22)
		paintMenu() -- your menu theme
		options["Menu corners"].set(options["Menu corners"].get())
		if spots[id] then
			local x, y = fit(frame, spots[id][1], spots[id][2])
			frame.Position = UDim2.fromOffset(x, y)
		end
		refresh(win)
	end
	-- The executor: a bigger window with a box for Lua and a Run button (what you typed is saved)
	local execText = ""
	local function runCode(code, say)
		if code:match("^%s*$") then return say("Nothing to run") end
		local compile = loadstring or exec.load
		if type(compile) ~= "function" then return say("Your executor has no loadstring") end
		local fn, err = compile(code, "=Executor")
		if not fn then
			warn("[CommandBar] Executor: "..tostring(err))
			return say("Error: "..tostring(err))
		end
		say("Running...")
		task.spawn(function()
			local ok, e = pcall(fn)
			if ok then say("Ran OK") else
				warn("[CommandBar] Executor: "..tostring(e))
				say("Error: "..tostring(e))
			end
		end)
		return nil
	end
	local function buildExecutor()
		local EW, EH = 420, 280
		local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(EW, EH), Position=UDim2.new(0.5, -EW/2, 0.5, -EH/2),
			Active=true}, gui)
		local head = make("TextLabel", {Size=UDim2.new(1,-TOP,0,TOP), Text="  Executor", TextSize=14,
			TextXAlignment=Enum.TextXAlignment.Left, Active=true}, frame)
		make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
			.Activated:Connect(function() close("executor") end)
		head.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				drag = {id = "executor", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
			end
		end)
		local box = make("TextBox", {Size=UDim2.new(1,-12,1,-TOP-52), Position=UDim2.fromOffset(6,TOP+6), Text=execText,
			PlaceholderText="-- paste or write Lua here, then press Run", MultiLine=true, ClearTextOnFocus=false,
			TextWrapped=true, TextXAlignment=Enum.TextXAlignment.Left, TextYAlignment=Enum.TextYAlignment.Top,
			TextSize=13, ClipsDescendants=true}, frame)
		box:GetPropertyChangedSignal("Text"):Connect(function() execText = box.Text end)
		local run = make("TextButton", {Size=UDim2.new(0,90,0,32), Position=UDim2.new(0,6,1,-40), Text="Run"}, frame)
		local clear = make("TextButton", {Size=UDim2.new(0,90,0,32), Position=UDim2.new(0,102,1,-40), Text="Clear"}, frame)
		local result = make("TextLabel", {Size=UDim2.new(1,-230,0,32), Position=UDim2.new(0,202,1,-40), BorderSizePixel=0,
			TextSize=12, TextXAlignment=Enum.TextXAlignment.Left, TextTruncate=Enum.TextTruncate.AtEnd, Text=""}, frame)
		local function say(text) if result.Parent then result.Text = text end end
		run.Activated:Connect(function() runCode(box.Text, say) end)
		clear.Activated:Connect(function() box.Text = ""; say("") end)
		open.executor = {frame = frame, refresh = {}, box = box}
		Size.free("executor", frame, EW, EH, 320, 180)
		paintMenu()
		options["Menu corners"].set(options["Menu corners"].get())
		if spots.executor then
			local x, y = fit(frame, spots.executor[1], spots.executor[2])
			frame.Position = UDim2.fromOffset(x, y)
		end
	end
	-- The CFrame speed window: drawn like the settings, in your menu theme.
	-- Picking a speed turns CFrame speed on; clicking the "Speed" line switches it off and on; Reset is 5 and off.
	local CF_START, CF_MAX = 5, 50 -- the starting speed, and where the slider ends (the box takes any number)
	local cfSliding -- the press that is moving the slider
	local function buildCfSpeed()
		local CW, CH = 300, 236
		local count = 0
		for _ in pairs(open) do count += 1 end
		local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(CW, CH), Position=UDim2.new(1, -CW - 12, 0, 70 + count * 36),
			Active=true}, gui)
		local function put(class, parent, x, y, w, h, text, size, props)
			local p = {Position=UDim2.fromOffset(x, y), Size=UDim2.fromOffset(w, h), Text=text, TextSize=size}
			for k, v in pairs(props or {}) do p[k] = v end
			return make(class, p, parent)
		end
		local head = put("TextLabel", frame, 0, 0, CW, TOP, "  CFrame speed", 14, {TextXAlignment=Enum.TextXAlignment.Left, Active=true})
		put("TextLabel", head, CW - 158, 0, 150, TOP, ";guicfspeed to close", 12, {BackgroundTransparency=1, BorderSizePixel=0,
			TextXAlignment=Enum.TextXAlignment.Right})
		local body = make("Frame", {Position=UDim2.fromOffset(0, TOP), Size=UDim2.fromOffset(CW, CH - TOP), BackgroundTransparency=1,
			BorderSizePixel=0}, frame)
		local box = put("TextBox", body, 40, 10, 220, 34, "", 16, {ClearTextOnFocus=false})
		local track1 = make("Frame", {Position=UDim2.fromOffset(40, 62), Size=UDim2.fromOffset(220, 10)}, body)
		local knob = make("Frame", {AnchorPoint=Vector2.new(0.5, 0.5), Size=UDim2.fromOffset(20, 20), BorderSizePixel=0}, track1)
		local slider = put("TextButton", body, 30, 52, 240, 30, "", 14, {BackgroundTransparency=1, BorderSizePixel=0, AutoButtonColor=false, ZIndex=3}) -- easy to grab
		local line = put("TextButton", body, 40, 88, 220, 24, "", 14, {BackgroundTransparency=1, BorderSizePixel=0})

		local win = {frame = frame, refresh = {}}
		local function current() return cfSpeed > 0 and cfSpeed or lastCf end
		local function set(v) -- 0 or less: off, and the last speed is remembered
			if v > 0 then lastCf, cfSpeed = v, v else lastCf, cfSpeed = current(), 0 end
			refresh(win)
		end
		table.insert(win.refresh, function()
			local v = current()
			if not box:IsFocused() then box.Text = fmt(v) end
			line.Text = "Speed: "..fmt(v)..(cfSpeed > 0 and "" or " (Off)")
			knob.Position = UDim2.fromScale(math.clamp((v - 1) / (CF_MAX - 1), 0, 1), 0.5)
			knob.BackgroundColor3 = fg -- filled, so it stands out on the outlined slider
			knob:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
		end)
		local function slide(i)
			local x = (i.Position.X - track1.AbsolutePosition.X) / math.max(track1.AbsoluteSize.X, 1)
			set(math.floor(1 + math.clamp(x, 0, 1) * (CF_MAX - 1) + 0.5))
		end
		slider.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				cfSliding = {input = i, move = slide}
				slide(i)
			end
		end)
		box.FocusLost:Connect(function()
			local v = tonumber(box.Text)
			if v then set(v) else refresh(win) end
		end)
		line.Activated:Connect(function() set(cfSpeed > 0 and 0 or lastCf) end)
		for n, v in ipairs({5, 10, 15, 20}) do
			put("TextButton", body, 32 + (n - 1) * 61, 118, 55, 34, tostring(v), 14).Activated:Connect(function() set(v) end)
		end
		put("TextButton", body, 32, 160, 55, 34, "-", 16).Activated:Connect(function() set(math.max(current() - 1, 1)) end)
		put("TextButton", body, 93, 160, 116, 34, "Reset", 14).Activated:Connect(function()
			lastCf, cfSpeed = CF_START, 0
			refresh(win)
		end)
		put("TextButton", body, 215, 160, 55, 34, "+", 16).Activated:Connect(function() set(current() + 1) end)

		head.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				drag = {id = "cfspeed", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
			end
		end)
		open.cfspeed = win
		Size.window("cfspeed", frame, CW, CH)
		paintMenu() -- your menu theme
		options["Menu corners"].set(options["Menu corners"].get())
		if spots.cfspeed then
			local x, y = fit(frame, spots.cfspeed[1], spots.cfspeed[2])
			frame.Position = UDim2.fromOffset(x, y)
		end
		refresh(win)
	end
	track(UIS.InputChanged:Connect(function(i)
		if cfSliding and (i == cfSliding.input or (cfSliding.input.UserInputType == T.MouseButton1 and i.UserInputType == T.MouseMovement)) then
			cfSliding.move(i)
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
		if cfSliding and (i == cfSliding.input or i.UserInputType == cfSliding.input.UserInputType) then cfSliding = nil end
	end))
	-- The Mic Up window: teleports for the game Mic Up (the coordinates only fit that game), plus an Extra tab
	local PLACES = {
		{"Center", 2.4, 3.8, -483.8}, {"Sky Parkour", -115.2, 985.8, -339.9}, {"Donut Shop", -274.6, 5.8, -191.0},
		{"Restaurant", -280.6, 5.8, -273.7}, {"House", -216.0, 8.9, -740.2}, {"Hall of Bots", 216.3, 3.8, 8266.0},
		{"Concert Stage", -9.2, 13.9, -729.6}, {"Rating Hangout Room", 115.2, 24.6, -762.1}, {"School Office", 233.9, 6.1, -759.1},
		{"Party Room", 286.0, 6.1, -598.8}, {"Fashion Runway", 5.5, 4.8, -177.2}, {"Campfire", 151.2, 4.4, -250.4},
		{"Color Game", 288.0, 3.8, -218.1}, {"Minigames", 191.9, 4.8, -476.4}, {"Secret Area", -222.2, 3.8, 72184.2},
	}
	local EXTRAS = { -- name, what it does, is it on, switch
		{"FTP", "Press the FTP key to teleport to your mouse", function() return ftp end,
			function(on) if on then commands.ftp() else commands.unftp() end end},
		{"Infinite baseplate", "Endless grass ground", function() return floorControl.isOn() end,
			function(on) if on then commands.infbaseplate() else commands.uninfbaseplate() end end},
		{"AntiVCB", "Stays on until you leave the game", function() return _G.CommandBarAntiVCB and true or false end,
			function(on) if on then commands.antivcb() else notify("AntiVCB stays on until you leave the game") end end},
	}
	local trip = 0 -- goes up with every teleport, so only the newest one counts
	local function visit(place)
		if not hasBody() then return notify("Character not ready") end
		trip += 1
		local mine, pos = trip, Vector3.new(place[2], place[3], place[4])
		task.spawn(function()
			pcall(function() player:RequestStreamAroundAsync(pos, 3) end) -- loads the place first, or you could fall through it
			if trip ~= mine or not gui.Parent or not hasBody() then return end
			commands.topos(place[2], place[3], place[4])
			notify("Teleported to "..place[1])
		end)
		return nil
	end
	local micTab = "Places"
	local function buildMicUp()
		local MW, MH = 330, 380
		local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(MW, MH), Position=UDim2.new(0.5, -MW/2, 0.5, -MH/2),
			Active=true}, gui)
		local head = make("TextLabel", {Size=UDim2.new(1,-TOP,0,TOP), Text="  Mic Up", TextSize=14,
			TextXAlignment=Enum.TextXAlignment.Left, Active=true}, frame)
		make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
			.Activated:Connect(function() close("micup") end)
		head.InputBegan:Connect(function(i)
			if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
				drag = {id = "micup", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
			end
		end)
		local search = make("TextBox", {Size=UDim2.new(1,-12,0,30), Position=UDim2.fromOffset(6,TOP+6), Text="", PlaceholderText="Search",
			PlaceholderColor3=GRAY, ClearTextOnFocus=false, TextSize=14}, frame)
		local tabs = {}
		local list = make("ScrollingFrame", {Size=UDim2.new(1,-12,1,-TOP-98), Position=UDim2.fromOffset(6,TOP+76), BorderSizePixel=0,
			CanvasSize=UDim2.new(), AutomaticCanvasSize=Enum.AutomaticSize.Y, ScrollBarThickness=6}, frame)
		make("UIListLayout", {Padding=UDim.new(0,6), SortOrder=Enum.SortOrder.LayoutOrder}, list)
		make("UIPadding", {PaddingTop=UDim.new(0,2), PaddingBottom=UDim.new(0,2), PaddingLeft=UDim.new(0,2), PaddingRight=UDim.new(0,10)}, list)
		local none = make("TextLabel", {Size=UDim2.new(1,0,0,30), LayoutOrder=1000, BorderSizePixel=0, Text="Nothing found", TextSize=14}, list)

		local win = {frame = frame, refresh = {}}
		local rows = {} -- {tab, name to search, frame}
		local function row(tab, name, under, label) -- under: a smaller line below the name, or nil
			local h = under and 46 or 38
			local r = make("Frame", {Size=UDim2.new(1,0,0,h), LayoutOrder=#rows}, list)
			make("TextLabel", {Size=UDim2.new(1,-104,0,under and 20 or h), Position=UDim2.fromOffset(8,under and 4 or 0), BorderSizePixel=0, BackgroundTransparency=1, Text=name,
				TextSize=15, TextXAlignment=Enum.TextXAlignment.Left, TextTruncate=Enum.TextTruncate.AtEnd}, r)
			if under then
				make("TextLabel", {Size=UDim2.new(1,-104,0,16), Position=UDim2.fromOffset(8,25), BorderSizePixel=0, BackgroundTransparency=1, Text=under,
					TextSize=11, TextTransparency=0.35, TextXAlignment=Enum.TextXAlignment.Left, TextTruncate=Enum.TextTruncate.AtEnd}, r)
			end
			table.insert(rows, {tab, name:lower(), r})
			return make("TextButton", {Size=UDim2.new(0,84,0,30), Position=UDim2.new(1,-90,0,(h-30)/2), Text=label, TextSize=13}, r)
		end
		for _, place in ipairs(PLACES) do
			row("Places", place[1], nil, "Teleport")
				.Activated:Connect(function() visit(place) end)
		end
		for _, e in ipairs(EXTRAS) do
			local b = row("Extra", e[1], e[2], "")
			b.Activated:Connect(function() e[4](not e[3]()); refresh(win) end)
			table.insert(win.refresh, function() b.Text = show(e[3]()) end)
		end
		local function filter()
			local text, found = search.Text:lower():match("^%s*(.-)%s*$"), 0
			for _, r in ipairs(rows) do
				r[3].Visible = r[1] == micTab and r[2]:find(text, 1, true) ~= nil
				if r[3].Visible then found += 1 end
			end
			none.Visible = found == 0
			list.CanvasPosition = Vector2.zero
			refresh(win)
		end
		table.insert(win.refresh, function() -- the chosen tab is filled in, also after you change the menu theme
			for name, b in pairs(tabs) do
				b.BackgroundColor3, b.TextColor3 = name == micTab and fg or bg, name == micTab and bg or fg
			end
		end)
		for n, name in ipairs({"Places","Extra"}) do
			tabs[name] = make("TextButton", {Size=UDim2.new(0.5,-9,0,28), Position=UDim2.new((n-1)*0.5, n == 1 and 6 or 3, 0, TOP+42), Text=name, TextSize=14}, frame)
			tabs[name].Activated:Connect(function() micTab = name; filter() end)
		end
		search:GetPropertyChangedSignal("Text"):Connect(filter)
		open.micup = win
		Size.free("micup", frame, MW, MH, 260, 220)
		paintMenu()
		options["Menu corners"].set(options["Menu corners"].get())
		filter()
		if spots.micup then
			local x, y = fit(frame, spots.micup[1], spots.micup[2])
			frame.Position = UDim2.fromOffset(x, y)
		end
	end
	-- The auto clicker (;autoclicker). The Auto clicker key (F6 by default) starts and stops it while its window is open;
	-- closing the window stops it too. It never clicks on the bar's own windows, so you can always press Stop.
	local Clicker = {}
	;(function()
		local usual = {h=0, m=0, s=0, ms=100, button="Left", kind="Single", forever=true, times=1, picked=false, x=0, y=0}
		local cfg: any = table.clone(usual)
		local BUTTONS = {Left=0, Right=1, Middle=2}
		local mode, job, count, note = nil, 0, 0, "" -- mode: nil, "click", "record" or "play"; job goes up on every start and stop
		local picking = false
		local tape, tapeLength, tapeStart, down, lastMove, loop, more = {}, 0, 0, {}, 0, false, false -- the recording
		local update -- redraws the window, if it is open
		local vim, guiService = nil, game:GetService("GuiService")
		pcall(function() vim = game:GetService("VirtualInputManager") end)

		local function overBar(x, y) -- is this point on the command bar or one of its windows?
			local inset = gui.IgnoreGuiInset and Vector2.zero or guiService:GetGuiInset()
			x, y = x - inset.X, y - inset.Y
			for _, o in ipairs(gui:GetChildren()) do
				if o:IsA("GuiObject") and o.Visible and o ~= status and o.Name ~= "Shine" then
					local p, z = o.AbsolutePosition, o.AbsoluteSize
					if x >= p.X and y >= p.Y and x <= p.X + z.X and y <= p.Y + z.Y then return true end
				end
			end
			return false
		end
		local function send(button, isDown, x, y) -- errors if your executor has no way to click
			if vim and pcall(function() vim:SendMouseButtonEvent(x, y, button, isDown, game, 0) end) then return end
			local fns = button == 0 and {exec.mouse1press, exec.mouse1release} or button == 1 and {exec.mouse2press, exec.mouse2release} or {}
			local fn = fns[isDown and 1 or 2] -- from your executor
			if type(fn) ~= "function" then error("no way to click", 0) end
			local at = UIS:GetMouseLocation()
			if (math.abs(at.X - x) > 1 or math.abs(at.Y - y) > 1) and type(exec.mousemoveabs) == "function" then exec.mousemoveabs(x, y) end
			fn()
		end
		local function sendKey(key, isDown) if vim then pcall(function() vim:SendKeyEvent(isDown, key, false, game) end) end end

		local function stop(why)
			local was = mode
			mode, job, picking = nil, job + 1, false
			if was == "record" then
				tapeLength = os.clock() - tapeStart
				for id, e in pairs(down) do -- let go of whatever was still held down
					table.insert(tape, e.key and {t=tapeLength, key=e.key, down=false} or {t=tapeLength, button=e.button, down=false, x=e.x, y=e.y})
				end
				down = {}
			end
			note = why or ""
			if update then update() end
		end
		local function begin(what)
			stop()
			mode, count = what, 0
			if update then update() end
			return job
		end

		local function interval() return math.max(cfg.h * 3600 + cfg.m * 60 + cfg.s + cfg.ms / 1000, 0.001) end
		local function start()
			local mine = begin("click")
			task.spawn(function()
				local nextAt, burst = os.clock(), 0
				while job == mine do
					local x, y = cfg.x, cfg.y
					if not cfg.picked then
						local at = UIS:GetMouseLocation()
						x, y = at.X, at.Y
					end
					local blocked = overBar(x, y)
					note = blocked and "waiting, mouse is on the menu" or ""
					if blocked or os.clock() < nextAt or burst >= 10 then -- at most 10 clicks a frame
						if blocked then nextAt = os.clock() end
						burst = 0
						RunService.Heartbeat:Wait()
					else
						local every, which, double = interval(), cfg.button, cfg.kind == "Double" -- these can change while the button is held
						local ok = pcall(function()
							for _ = 1, double and 2 or 1 do
								send(BUTTONS[which], true, x, y)
								if every >= 0.05 and not double then RunService.Heartbeat:Wait() end -- held for a frame, like a real click
								send(BUTTONS[which], false, x, y)
							end
						end)
						if not ok then
							if job == mine then stop() end
							return notify("Your executor can't do "..which:lower().." clicks")
						end
						if job ~= mine then return end -- stopped while the button was held: it is let go now, and that's all
						count, burst = count + 1, burst + 1
						if not cfg.forever and count >= cfg.times then return stop("done, "..count.." clicks") end
						nextAt = math.max(nextAt + every, os.clock() - 0.1) -- catches up a little after a lag spike, not all of it
					end
				end
				return nil
			end)
		end

		---- Record & Playback: clicks, mouse movement and keys (not while typing), kept until you leave
		local function record()
			begin("record")
			tape, tapeLength, tapeStart, down, lastMove = {}, 0, os.clock(), {}, 0
		end
		local function play()
			if #tape == 0 then return notify("Nothing recorded yet") end
			local mine = begin("play")
			task.spawn(function()
				local held = {}
				repeat
					local from = os.clock()
					for _, e in ipairs(tape) do
						while job == mine and os.clock() - from < e.t do RunService.Heartbeat:Wait() end
						if job ~= mine then break end
						if e.key then
							sendKey(e.key, e.down)
							held[e.key] = e.down and e or nil
						elseif e.button then
							if not overBar(e.x, e.y) or not e.down then
								if not pcall(send, e.button, e.down, e.x, e.y) then
									if job == mine then stop() end
									notify("Your executor can't play back clicks")
									break
								end
								held[e.button] = e.down and e or nil
							end
						elseif vim then
							pcall(function() vim:SendMouseMoveEvent(e.x, e.y, game) end)
						end
					end
					while job == mine and os.clock() - from < tapeLength do RunService.Heartbeat:Wait() end
					if job == mine then count += 1; RunService.Heartbeat:Wait() end
				until job ~= mine or not loop
				for _, e in pairs(held) do -- stopped halfway: let go of everything
					if e.key then sendKey(e.key, false) else pcall(send, e.button, false, e.x, e.y) end
				end
				if job == mine then stop("playback done") end
			end)
			return nil
		end
		local mouseButton = {[T.MouseButton1]=0, [T.MouseButton2]=1, [T.MouseButton3]=2}
		track(UIS.InputBegan:Connect(function(i)
			if not picking and mode ~= "record" then return end
			local at = UIS:GetMouseLocation()
			if picking and (i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch) then
				if overBar(at.X, at.Y) then return end
				picking = false
				cfg.picked, cfg.x, cfg.y = true, math.floor(at.X), math.floor(at.Y)
				if update then update() end
				return
			end
			if mode ~= "record" or #tape > 20000 then return end
			local t, button = os.clock() - tapeStart, mouseButton[i.UserInputType]
			if button then
				if overBar(at.X, at.Y) then return end
				down[i.UserInputType] = {button=button, x=at.X, y=at.Y}
				table.insert(tape, {t=t, button=button, down=true, x=at.X, y=at.Y})
			elseif i.UserInputType == T.Keyboard and i.KeyCode ~= NONE and i.KeyCode ~= keys.Open and i.KeyCode ~= keys["Auto clicker"] and not isTyping() then
				down[i.KeyCode] = {key=i.KeyCode}
				table.insert(tape, {t=t, key=i.KeyCode, down=true})
			end
		end))
		track(UIS.InputEnded:Connect(function(i)
			if mode ~= "record" then return end
			local id = mouseButton[i.UserInputType] and i.UserInputType or i.KeyCode
			local e = down[id]
			if not e then return end
			down[id] = nil
			local at = UIS:GetMouseLocation()
			table.insert(tape, e.key and {t=os.clock() - tapeStart, key=e.key, down=false}
				or {t=os.clock() - tapeStart, button=e.button, down=false, x=at.X, y=at.Y})
		end))
		track(UIS.InputChanged:Connect(function(i)
			if mode ~= "record" or i.UserInputType ~= T.MouseMovement or #tape > 20000 then return end
			local t = os.clock() - tapeStart
			if t - lastMove < 1 / 30 then return end
			lastMove = t
			local at = UIS:GetMouseLocation()
			if not overBar(at.X, at.Y) then table.insert(tape, {t=t, x=at.X, y=at.Y}) end
		end))

		Clicker.stop = stop
		fly.clickerKey = function(typingNow) -- the Auto clicker key; true if it did something
			if mode then stop(); return true end
			if not open.clicker or typingNow then return false end
			start()
			return true
		end
		options["Auto clicker"] = { -- your settings, saved when they aren't the usual ones
			get = function()
				for k, v in pairs(usual) do if cfg[k] ~= v then return cfg end end
				return nil
			end,
			set = function(v)
				cfg = table.clone(usual)
				if type(v) == "table" then
					for k, d in pairs(usual) do if type(v[k]) == type(d) then cfg[k] = v[k] end end
					if not BUTTONS[cfg.button] then cfg.button = "Left" end
					if cfg.kind ~= "Double" then cfg.kind = "Single" end
				end
				if update then update() end
			end,
		}

		Clicker.build = function()
			local AW, SMALL, TALL = 440, 366, 446 -- TALL: with Record & Playback open
			local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(AW, more and TALL or SMALL),
				Position=UDim2.new(0.5, -AW/2, 0.5, -SMALL/2), Active=true}, gui)
			local LEFT = Enum.TextXAlignment.Left
			local head = make("TextLabel", {Size=UDim2.new(1,-TOP,0,TOP), Text="", TextSize=14, TextXAlignment=LEFT, Active=true}, frame)
			make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
				.Activated:Connect(function() close("clicker") end)
			head.InputBegan:Connect(function(i)
				if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
					drag = {id = "clicker", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
				end
			end)
			local function put(class, parent, x, y, w, h, text, props)
				local p = {Position=UDim2.fromOffset(x, y), Size=UDim2.fromOffset(w, h), Text=text, TextSize=12}
				for k, v in pairs(props or {}) do p[k] = v end
				return make(class, p, parent)
			end
			local function label(parent, x, y, w, text)
				return put("TextLabel", parent, x, y, w, 24, text, {BackgroundTransparency=1, BorderSizePixel=0, TextXAlignment=LEFT})
			end
			local function button(parent, x, y, w, h, text, fn, props)
				local b = put("TextButton", parent, x, y, w, h, text, props)
				b.Activated:Connect(function() fn(); update() end)
				return b
			end
			local function groupBox(x, y, w, h, title) -- a box with its title in the border
				local box = make("Frame", {Position=UDim2.fromOffset(x, y), Size=UDim2.fromOffset(w, h)}, frame)
				put("TextLabel", box, 10, -8, #title * 7 + 8, 16, title, {BorderSizePixel=0, ZIndex=2})
				return box
			end
			local draw = {} -- functions that show the current settings
			local function numberBox(parent, x, y, w, key, max, after)
				local b = put("TextBox", parent, x, y, w, 24, "", {ClearTextOnFocus=false, TextSize=13})
				b.FocusLost:Connect(function()
					local v = tonumber(b.Text)
					if v and v == v then
						cfg[key] = math.clamp(math.floor(v + 0.5), key == "times" and 1 or 0, max)
						if after then after() end
					end
					update()
				end)
				table.insert(draw, function() if not b:IsFocused() then b.Text = tostring(cfg[key]) end end)
			end
			local function radio(parent, x, y, w, text, key, value) -- a round button, and its text (which works too)
				local dot = button(parent, x, y + 5, 14, 14, "", function() cfg[key] = value end, {AutoButtonColor=false})
				if text then
					button(parent, x + 20, y, w, 24, text, function() cfg[key] = value end,
						{BackgroundTransparency=1, BorderSizePixel=0, TextXAlignment=LEFT})
				end
				table.insert(draw, function()
					dot.BackgroundColor3 = cfg[key] == value and fg or bg
					dot:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
				end)
			end
			local function choice(parent, x, y, w, key, list) -- click for the next one
				local b = button(parent, x, y, w, 24, "", function() cfg[key] = list[(table.find(list, cfg[key]) or 0) % #list + 1] end)
				table.insert(draw, function() b.Text = cfg[key].."  v" end)
			end

			local every = groupBox(8, TOP + 14, 424, 46, "Click interval")
			local x = 10
			for _, f in ipairs({{"h","hours",44,38,999}, {"m","mins",44,32,9999}, {"s","secs",44,32,99999}, {"ms","milliseconds",50,84,9999999}}) do
				numberBox(every, x, 13, f[3], f[1], f[5])
				label(every, x + f[3] + 5, 13, f[4], f[2])
				x = x + f[3] + f[4] + 9
			end

			local how = groupBox(8, TOP + 76, 200, 78, "Click options")
			label(how, 10, 13, 90, "Mouse button:")
			choice(how, 102, 13, 88, "button", {"Left","Right","Middle"})
			label(how, 10, 45, 90, "Click type:")
			choice(how, 102, 45, 88, "kind", {"Single","Double"})

			local again = groupBox(216, TOP + 76, 216, 78, "Click repeat")
			radio(again, 10, 13, 42, "Repeat", "forever", false)
			numberBox(again, 76, 13, 46, "times", 9999999, function() cfg.forever = false end)
			button(again, 126, 13, 20, 24, "-", function() cfg.times, cfg.forever = math.max(cfg.times - 1, 1), false end, {TextSize=14})
			button(again, 150, 13, 20, 24, "+", function() cfg.times, cfg.forever = cfg.times + 1, false end, {TextSize=14})
			label(again, 175, 13, 38, "times")
			radio(again, 10, 45, 150, "Repeat until stopped", "forever", true)

			local where = groupBox(8, TOP + 170, 424, 46, "Cursor position")
			radio(where, 10, 11, 112, "Current location", "picked", false)
			radio(where, 148, 11, 0, nil, "picked", true)
			local pickButton = button(where, 170, 11, 108, 24, "", function() local now = not picking; stop(); picking = now end)
			label(where, 290, 11, 10, "X")
			numberBox(where, 304, 11, 46, "x", 99999, function() cfg.picked = true end)
			label(where, 358, 11, 10, "Y")
			numberBox(where, 372, 11, 46, "y", 99999, function() cfg.picked = true end)

			local startButton = button(frame, 8, TOP + 230, 208, 36, "", function() if not mode then start() end end, {TextSize=14})
			local stopButton = button(frame, 224, TOP + 230, 208, 36, "", function() if mode then stop() end end, {TextSize=14})
			local hotkey = button(frame, 8, TOP + 274, 208, 36, "", function()
				rebinding = rebinding ~= "Auto clicker" and "Auto clicker" or nil -- clicking again cancels
				refreshKeys()
			end, {TextSize=14})
			local moreButton = button(frame, 224, TOP + 274, 208, 36, "", function()
				more = not more
				frame.Size = UDim2.fromOffset(AW, more and TALL or SMALL)
			end, {TextSize=14})

			local tapeBox = groupBox(8, TOP + 326, 424, 74, "Record & Playback")
			local recordButton = button(tapeBox, 10, 12, 95, 28, "", function() if mode == "record" then stop() else record() end end)
			local playButton = button(tapeBox, 113, 12, 95, 28, "", function() if mode == "play" then stop() else play() end end)
			local loopButton = button(tapeBox, 216, 12, 95, 28, "", function() loop = not loop end)
			button(tapeBox, 319, 12, 95, 28, "Clear", function()
				if mode == "record" or mode == "play" then stop() end
				tape, tapeLength = {}, 0
			end)
			local tapeInfo = label(tapeBox, 10, 45, 404, "")

			local win = {frame = frame, refresh = {}, closed = function() update = nil; stop() end}
			table.insert(win.refresh, function()
				for _, f in ipairs(draw) do f() end
				local key = keys["Auto clicker"]
				local hint = key ~= NONE and " ("..key.Name..")" or ""
				local doing = mode == "click" and (note ~= "" and note or "clicking, "..count) or mode == "record" and "recording"
					or mode == "play" and "playing" or picking and "click a spot" or note
				head.Text = "  Auto Clicker"..(doing ~= "" and " - "..doing or "")
				startButton.Text, stopButton.Text = "Start"..hint, "Stop"..hint
				startButton.TextTransparency, stopButton.TextTransparency = mode and 0.6 or 0, mode and 0 or 0.6 -- the one you can't use is dimmed
				hotkey.Text = rebinding == "Auto clicker" and "Press a key..." or "Hotkey setting"
				pickButton.Text = picking and "Click a spot" or "Pick location"
				moreButton.Text = more and "Hide recording" or "Record & Playback"
				tapeBox.Visible = more
				recordButton.Text = mode == "record" and "Stop" or "Record"
				playButton.Text = mode == "play" and "Stop" or "Play"
				loopButton.Text = "Loop: "..show(loop)
				tapeInfo.Text = mode == "record" and string.format("Recording... %.1f s", os.clock() - tapeStart)
					or #tape == 0 and "Nothing recorded yet" or string.format("Recorded %.1f s, %d actions", tapeLength, #tape)
			end)
			update = function() refresh(win) end
			open.clicker = win
			Size.window("clicker", frame, AW, SMALL)
			paintMenu()
			options["Menu corners"].set(options["Menu corners"].get())
			if spots.clicker then
				local sx, sy = fit(frame, spots.clicker[1], spots.clicker[2])
				frame.Position = UDim2.fromOffset(sx, sy)
			end
			update()
		end
		gui.Destroying:Connect(function() update = nil; stop() end)
	end)()
	-- Lists of players are blue, so you can tell them from the buttons around them. The picked ones are bright blue.
	local PLAYER_BLUE = Color3.fromRGB(60, 125, 255)
	local function paintPlayers(list, rows, isPicked)
		list.BackgroundColor3 = bg:Lerp(PLAYER_BLUE, 0.15)
		list:FindFirstChildOfClass("UIStroke").Color = PLAYER_BLUE
		for p, b in pairs(rows) do
			local picked = isPicked(p)
			local back, front = picked and PLAYER_BLUE or bg:Lerp(PLAYER_BLUE, 0.35), picked and WHITE or fg
			if b.BackgroundColor3 ~= back or b.TextColor3 ~= front then -- also after the menu theme repainted it
				b.BackgroundColor3, b.TextColor3 = back, front
				for _, o in ipairs(b:GetDescendants()) do
					if o:IsA("TextLabel") then o.TextColor3, o.BackgroundColor3 = front, back
					elseif o:IsA("ImageLabel") then o.BackgroundColor3 = back
					elseif o:IsA("UIStroke") then o.Color, o.Thickness = picked and WHITE or PLAYER_BLUE, picked and 2 or 1 end
				end
			end
		end
	end

	-- Spectating (;spectate, ;view): the camera stays on someone, also after they or you respawn, until you stop or they leave
	local Watch = {}
	;(function()
		local target: any, update: any -- update redraws the window, if it is open
		local friends: any = {} -- [UserId] = true or false, once Roblox has answered
		local tab = "All"
		local function subject(h)
			local cam = workspace.CurrentCamera
			if cam and h and cam.CameraSubject ~= h then cam.CameraSubject = h end
		end
		local function theirs() return target and target.Character and target.Character:FindFirstChildOfClass("Humanoid") end
		local function stop()
			if not target then return end
			target = nil
			subject(hum())
			if update then update() end
		end
		local function start(p)
			if p == player then return stop() end
			if freecam.on then freecam.set(false) end -- it holds the camera itself
			sitState.spectating = false
			target = p
			subject(theirs())
			if update then update() end
			return nil
		end
		HeadSit.unwatch = stop -- for everything else that moves the camera
		HeadSit.watch = start
		local wait = 0
		track(RunService.Heartbeat:Connect(timed("Spectate", function(dt)
			wait = wait + (dt or 0)
			if not target or wait < 0.15 then return end
			wait = 0
			if freecam.on then return end
			subject(theirs()) -- someone respawned: the game put the camera back
		end)))
		track(Players.PlayerRemoving:Connect(function(p)
			if p == target then
				stop()
				notify(p.DisplayName.." left - stopped spectating")
			end
		end))
		gui.Destroying:Connect(function() update = nil; stop() end)

		Watch.start, Watch.stop = start, stop
		Watch.build = function()
			local VW, VH = 290, 440
			local LEFT = Enum.TextXAlignment.Left
			local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(VW, VH), Position=UDim2.new(0, 12, 0.5, -VH/2), Active=true}, gui)
			local head = make("TextLabel", {Size=UDim2.new(1,-TOP*2,0,TOP), Text="  Spectate", TextSize=14, TextXAlignment=LEFT, Active=true}, frame)
			local fold = make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP*2,0,0), Text="-", TextSize=14}, frame)
			make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
				.Activated:Connect(function() close("spectate") end)
			head.InputBegan:Connect(function(i)
				if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
					drag = {id = "spectate", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
				end
			end)
			local body = make("Frame", {Size=UDim2.new(1,0,1,-TOP), Position=UDim2.fromOffset(0,TOP), BackgroundTransparency=1, BorderSizePixel=0}, frame)
			local function text(parent, position, size, words, textSize, props)
				local p = {Position=position, Size=size, Text=words, TextSize=textSize, BackgroundTransparency=1, BorderSizePixel=0,
					TextXAlignment=LEFT, TextTruncate=Enum.TextTruncate.AtEnd}
				for k, v in pairs(props or {}) do p[k] = v end
				return make("TextLabel", p, parent)
			end
			local function picture(parent, x, y, size)
				return make("ImageLabel", {Position=UDim2.fromOffset(x,y), Size=UDim2.fromOffset(size,size), Image=""}, parent)
			end
			local function face(p) return "rbxthumb://type=AvatarHeadShot&id="..p.UserId.."&w=48&h=48" end

			text(body, UDim2.fromOffset(8,5), UDim2.new(1,-16,0,16), "NOW SPECTATING", 11, {TextTransparency=0.35})
			local card = make("Frame", {Position=UDim2.fromOffset(8,24), Size=UDim2.new(1,-16,0,50)}, body)
			local nowFace = picture(card, 7, 7, 36)
			local nowName = text(card, UDim2.fromOffset(52,6), UDim2.new(1,-124,0,20), "", 15)
			local nowUnder = text(card, UDim2.fromOffset(52,27), UDim2.new(1,-124,0,16), "", 11, {TextTransparency=0.35})
			local before = make("TextButton", {Position=UDim2.new(1,-66,0,10), Size=UDim2.fromOffset(28,30), Text="<", TextSize=14}, card)
			local after = make("TextButton", {Position=UDim2.new(1,-34,0,10), Size=UDim2.fromOffset(28,30), Text=">", TextSize=14}, card)

			text(body, UDim2.fromOffset(8,80), UDim2.new(0.5,-8,0,16), "PLAYERS", 11, {TextTransparency=0.35})
			local online = text(body, UDim2.new(0.5,0,0,80), UDim2.new(0.5,-8,0,16), "", 11, {TextTransparency=0.35, TextXAlignment=Enum.TextXAlignment.Right})
			local search = make("TextBox", {Position=UDim2.fromOffset(8,100), Size=UDim2.new(1,-16,0,30), Text="", PlaceholderText="Search name or display name",
				PlaceholderColor3=GRAY, ClearTextOnFocus=false, TextSize=12}, body)
			local tabs: any = {}
			for n, name in ipairs({"All","Friends"}) do
				tabs[name] = make("TextButton", {Size=UDim2.new(0.5,-11,0,26), Position=UDim2.new((n-1)*0.5, n == 1 and 8 or 3, 0, 136), Text=name, TextSize=13}, body)
			end
			local list = make("ScrollingFrame", {Position=UDim2.fromOffset(8,168), Size=UDim2.new(1,-16,1,-232),
				CanvasSize=UDim2.new(), AutomaticCanvasSize=Enum.AutomaticSize.Y, ScrollBarThickness=6}, body)
			make("UIListLayout", {Padding=UDim.new(0,5), SortOrder=Enum.SortOrder.LayoutOrder}, list)
			make("UIPadding", {PaddingTop=UDim.new(0,6), PaddingBottom=UDim.new(0,6), PaddingLeft=UDim.new(0,6), PaddingRight=UDim.new(0,12)}, list)
			local none = make("TextLabel", {Size=UDim2.new(1,0,0,30), LayoutOrder=1000000, BorderSizePixel=0, Text="", TextSize=13}, list)
			local stopButton = make("TextButton", {Position=UDim2.new(0,8,1,-58), Size=UDim2.new(1,-16,0,34), Text="Stop Spectating", TextSize=14}, body)

			local win = {frame = frame, refresh = {}}
			local rows: any, order: any = {}, {} -- rows[player] = its button; order = everyone but you, by name
			local alive = true
			local function filter() -- shows the rows that fit the tab and the search
				local words = search.Text:lower():match("^%s*(.-)%s*$")
				local found, mine = 0, 0
				for _, p in ipairs(order) do
					local friend = friends[p.UserId] == true
					if friend then mine += 1 end
					local fits = (tab == "All" or friend) and (p.Name:lower():find(words, 1, true) or p.DisplayName:lower():find(words, 1, true)) ~= nil
					rows[p].Visible = fits
					if fits then found += 1 end
				end
				none.Visible = found == 0
				none.Text = words ~= "" and "Nobody found" or tab == "Friends" and "No friends here" or "Nobody else is here"
				tabs.All.Text, tabs.Friends.Text = "All ("..#order..")", "Friends ("..mine..")"
				online.Text = (#order + 1).." online"
			end
			local function sync(leaving) -- rows for everyone in the server
				if not alive then return end
				order = {}
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= player and p ~= leaving then table.insert(order, p) end
				end
				table.sort(order, function(a, b)
					local x, y = a.DisplayName:lower(), b.DisplayName:lower()
					if x == y then return a.UserId < b.UserId end
					return x < y
				end)
				local here = {}
				for n, p in ipairs(order) do
					here[p] = true
					local b = rows[p]
					if not b then
						b = make("TextButton", {Size=UDim2.new(1,0,0,42), Text="", AutoButtonColor=false}, list)
						picture(b, 6, 5, 32).Image = face(p)
						text(b, UDim2.fromOffset(46,4), UDim2.new(1,-70,0,18), p.DisplayName, 14)
						text(b, UDim2.fromOffset(46,22), UDim2.new(1,-70,0,15), "@"..p.Name, 11, {TextTransparency=0.35})
						text(b, UDim2.new(1,-22,0,0), UDim2.new(0,16,1,0), ">", 14)
						b.Activated:Connect(function() if target == p then stop() else start(p) end end)
						rows[p] = b
					end
					b.LayoutOrder = n
				end
				for p, b in pairs(rows) do
					if not here[p] then b:Destroy(); rows[p] = nil end
				end
				filter()
			end
			local function askFriends() -- one at a time: Roblox takes a moment for each
				for _, p in ipairs(Players:GetPlayers()) do
					if not alive then return end
					if p ~= player and friends[p.UserId] == nil then
						local ok, yes = pcall(function() return player:IsFriendsWithAsync(p.UserId) end)
						if ok then friends[p.UserId] = yes == true end
						if yes == true and ok and alive then filter() end
					end
				end
			end
			local function step(by) -- the next or previous one in the list you see
				local shown = {}
				for _, p in ipairs(order) do if rows[p].Visible then table.insert(shown, p) end end
				if #shown == 0 then return end
				local at = target and table.find(shown, target)
				start(shown[at and (at - 1 + by) % #shown + 1 or by > 0 and 1 or #shown])
			end
			before.Activated:Connect(function() step(-1) end)
			after.Activated:Connect(function() step(1) end)
			stopButton.Activated:Connect(stop)
			for name, b in pairs(tabs) do
				b.Activated:Connect(function() tab = name; list.CanvasPosition = Vector2.zero; filter(); refresh(win) end)
			end
			search:GetPropertyChangedSignal("Text"):Connect(function() list.CanvasPosition = Vector2.zero; filter() end)

			local round = UDim.new(1, 0)
			table.insert(win.refresh, function()
				nowName.Text = target and target.DisplayName or "Nobody"
				nowUnder.Text = not target and "Pick a player below" or theirs() and "@"..target.Name or "Respawning or too far away"
				nowFace.Image = target and face(target) or ""
				stopButton.TextTransparency = target and 0 or 0.6
				for name, b in pairs(tabs) do
					b.BackgroundColor3, b.TextColor3 = name == tab and fg or bg, name == tab and bg or fg
				end
				nowFace:FindFirstChildOfClass("UICorner").CornerRadius = round
				for p, b in pairs(rows) do
					b:FindFirstChildOfClass("ImageLabel"):FindFirstChildOfClass("UICorner").CornerRadius = round
				end
				paintPlayers(list, rows, function(p) return p == target end)
			end)
			local joined = Players.PlayerAdded:Connect(function() sync(); askFriends() end)
			local left = Players.PlayerRemoving:Connect(function(p) sync(p) end)
			win.closed = function()
				alive, update = false, nil
				joined:Disconnect(); left:Disconnect()
				stop()
			end
			update = function() refresh(win) end
			open.spectate = win
			local grip = Size.free("spectate", frame, VW, VH, 240, 340)
			local resize = Size.live.spectate
			local function setFold(on) -- folded: only the title
				body.Visible, grip.Visible = not on, not on
				fold.Text = on and "+" or "-"
				if on then frame.Size = UDim2.fromOffset(frame.Size.X.Offset, TOP) else resize() end
			end
			Size.live.spectate = function() setFold(false) end
			fold.Activated:Connect(function() setFold(body.Visible) end)
			sync()
			paintMenu()
			options["Menu corners"].set(options["Menu corners"].get())
			if spots.spectate then
				local x, y = fit(frame, spots.spectate[1], spots.spectate[2])
				frame.Position = UDim2.fromOffset(x, y)
			end
			update()
			task.spawn(askFriends)
		end
	end)()
	-- The stare window (;stareat). The Stare at key (E by default) faces the people highlighted in the list (the closest of
	-- them, switching as they move), or whoever is nearest when nobody is highlighted. Clicking a name, Set typed target and
	-- ;stareat <player> highlight people.
	-- The key only works while the window is open, or to stop. Closing the window keeps you staring; ;unstare stops.
	local Stare: any = {}
	;(function()
		-- Camera stare No: faces the closest highlighted person, or the nearest player.
		--   Click Stare: the key switches it on and off. Hold Stare: on only while the key is down.
		-- Camera stare Yes: faces whoever your camera points at, and only ever while the key is down, whatever the Mode is.
		--   The star only matters when people are highlighted and you look at somebody else:
		--   star on Mode: the closest highlighted person. Star on Camera stare: whoever you look at, highlighted or not.
		--   No star: whoever you look at out of the highlighted people.
		-- Everything below only changes the settings here; pickTarget() and apply() are the only place that starts or stops staring.
		local MODES = {"Click Stare", "Hold Stare"}
		local mode, byLook = MODES[1], false
		local star: any -- "Mode", "Camera" or nil
		local on, held = false, false -- switched on; and by a key that is still down
		local chosen: any = {} -- [player] = true: the highlighted people
		local found: any -- who the key found when nobody was highlighted
		local pinned = false -- started by ;stareat <player>: goes on wherever you look
		local update: any -- redraws the window, if it is open
		local function redraw() if update then update() end end
		local function distance(p)
			local r, them = root(), p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			return r and them and (them.Position - r.Position).Magnitude or math.huge
		end
		local function closest() -- of the highlighted people; someone without a body only when there's nobody else
			local best, least = nil, math.huge
			for p in pairs(chosen) do
				local far = distance(p)
				if not best or far < least then best, least = p, far end
			end
			return best, least
		end
		local function nearest() -- of everyone who is alive
			local best, least = nil, math.huge
			for _, p in ipairs(Players:GetPlayers()) do
				local h = p ~= player and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				local far = h and h.Health > 0 and distance(p) or math.huge
				if far < least then best, least = p, far end
			end
			return best
		end
		local function seen(anyone) -- the player closest to the middle of your screen (only highlighted ones, if there are any), or nil
			local cam, now = workspace.CurrentCamera, fly.staring()
			if not cam or freecam.on then return nil end
			local subject = cam.CameraSubject
			if subject and subject ~= hum() then -- spectating someone? (some games use their own subject, that's fine)
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= player and p.Character and (subject == p.Character or subject:IsDescendantOf(p.Character)) then return nil end
				end
			end
			local eye, look = cam.CFrame.Position, cam.CFrame.LookVector
			local picky = not anyone and next(chosen) ~= nil
			local best, least = nil, math.huge
			for _, p in ipairs(Players:GetPlayers()) do
				local h = p ~= player and (chosen[p] or not picky) and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				local them = h and h.Health > 0 and p.Character:FindFirstChild("HumanoidRootPart")
				local gap = them and them.Position - eye
				if gap and gap.Magnitude > 0.1 then
					local off = math.deg(math.acos(math.clamp(look:Dot(gap.Unit), -1, 1))) -- degrees from the middle
					if p == now then off = off - 5 end -- a little sticky, or it would flicker between two people
					if off < 60 then -- about what fits on your screen
						off = off + math.min(gap.Magnitude / 50, 10) -- about as close to the middle: the nearer one
						if off < least then best, least = p, off end
					end
				end
			end
			return best
		end
		local function looking() return byLook and open.stare ~= nil and not pinned end -- your camera says who
		local function holds() return byLook or mode == MODES[2] end -- the key has to stay down
		local function byKey() -- the closest highlighted person, or who the key found
			local now = fly.staring()
			if next(chosen) then
				local best, far = closest()
				if chosen[now] and far > distance(now) - 2 then return now end -- 2 studs closer, or it would flicker between two
				return best
			end
			return found
		end
		local function pickTarget()
			if not on then return nil end
			if looking() and not (star == "Mode" and next(chosen)) then
				local now, anyone = fly.staring(), star == "Camera" or not next(chosen)
				local p = seen(anyone)
				if p then return p end
				if now and (anyone or chosen[now]) then return now end -- keep them until you look at someone else
				return closest() or nearest()
			end
			return byKey()
		end
		local function apply()
			local p = pickTarget()
			if p ~= fly.staring() then
				if p then fly.stareAt(p) else fly.stopStare() end
			end
			redraw()
		end
		local function switch(value) -- on or off, from scratch
			on, held, pinned, found = value, false, false, nil
			apply()
		end
		local function choose(p, add) -- highlights someone, or takes the highlight away
			chosen[p] = add or nil
			if not looking() then
				if not next(chosen) then return switch(false) end
				if add and mode == MODES[1] then on, found = true, nil end -- in Hold Stare the key starts it
			end
			apply()
			return nil
		end
		local wait = 0
		track(RunService.Heartbeat:Connect(timed("Stare (who to stare at)", function(dt)
			wait = wait + (dt or 0)
			if wait < 0.1 or not on then return end
			wait = 0
			if held and not UIS:IsKeyDown(keys["Stare at"]) then return switch(false) end -- let go while Roblox wasn't looking (alt-tab, a menu)
			local before = fly.staring()
			if pickTarget() ~= before then apply() end
			return nil
		end)))
		track(Players.PlayerRemoving:Connect(function(p)
			local was = chosen[p] or p == found
			chosen[p] = nil
			if not was then return end
			if not next(chosen) and not looking() then return switch(false) end
			apply()
			return nil
		end))
		fly.stareKey = function() -- the Stare at key went down
			if freecam.on then return end -- E flies the free cam up
			if not (open.stare or next(chosen) or on) then return end
			if on and not holds() then return switch(false) end
			on, held, pinned = true, holds(), false
			found = not next(chosen) and nearest() or nil
			if not looking() and not next(chosen) and not found then
				switch(false)
				return notify("Nobody to stare at")
			end
			apply()
			return nil
		end
		track(UIS.InputEnded:Connect(function(i)
			if held and i.UserInputType == T.Keyboard and i.KeyCode == keys["Stare at"] then switch(false) end
		end))
		track(UIS.WindowFocusReleased:Connect(function() if held then switch(false) end end))
		tabResets["Movement"] = (function(old) return function() switch(false); old() end end)(tabResets["Movement"])
		options["Stare mode"] = { -- saved unless it is the usual one
			get = function() return mode ~= MODES[1] and mode or nil end,
			set = function(v)
				mode = v == MODES[2] and v or MODES[1]
				switch(false)
			end,
		}
		options["Camera stare"] = { -- saved unless it is No
			get = function() return byLook or nil end,
			set = function(v)
				byLook = v == true
				switch(false)
			end,
		}

		options["Stare star"] = {
			get = function() return star end,
			set = function(v)
				star = (v == "Mode" or v == "Camera") and v or nil
				switch(false)
			end,
		}

		Stare.stop = function()
			chosen = {}
			switch(false)
		end
		Stare.at = function(people) -- ;stareat: exactly these, right away with every setting
			chosen = {}
			for _, p in ipairs(people) do chosen[p] = true end
			on, held, pinned, found = true, false, true, nil
			apply()
		end
		Stare.build = function()
			local SW, SH = 290, 448
			local frame = make("Frame", {Name="CommandWindow", Size=UDim2.fromOffset(SW, SH), Position=UDim2.new(0, 12, 0.5, -SH/2), Active=true}, gui)
			local head = make("TextLabel", {Size=UDim2.new(1,-TOP,0,TOP), Text="  Stare at - drag here", TextSize=14,
				TextXAlignment=Enum.TextXAlignment.Left, Active=true}, frame)
			make("TextButton", {Size=UDim2.fromOffset(TOP,TOP), Position=UDim2.new(1,-TOP,0,0), Text="X", TextSize=14}, frame)
				.Activated:Connect(function() close("stare") end)
			head.InputBegan:Connect(function(i)
				if i.UserInputType == T.MouseButton1 or i.UserInputType == T.Touch then
					drag = {id = "stare", frame = frame, input = i, start = i.Position, from = frame.AbsolutePosition}
				end
			end)
			local search = make("TextBox", {Position=UDim2.fromOffset(8,TOP+8), Size=UDim2.new(1,-16,0,32), Text="", PlaceholderText="Search players...",
				PlaceholderColor3=GRAY, ClearTextOnFocus=false, TextSize=13}, frame)
			local list = make("ScrollingFrame", {Position=UDim2.fromOffset(8,TOP+48), Size=UDim2.new(1,-16,1,-TOP-260),
				CanvasSize=UDim2.new(), AutomaticCanvasSize=Enum.AutomaticSize.Y, ScrollBarThickness=6}, frame)
			make("UIListLayout", {Padding=UDim.new(0,5), SortOrder=Enum.SortOrder.LayoutOrder}, list)
			make("UIPadding", {PaddingTop=UDim.new(0,6), PaddingBottom=UDim.new(0,6), PaddingLeft=UDim.new(0,6), PaddingRight=UDim.new(0,12)}, list)
			local none = make("TextLabel", {Size=UDim2.new(1,0,0,30), LayoutOrder=1000000, BorderSizePixel=0, Text="Nobody found", TextSize=13}, list)
			local function bottomButton(up, text, fn)
				local b = make("TextButton", {Position=UDim2.new(0,8,1,-up), Size=UDim2.new(1,-16,0,32), Text=text, TextSize=14}, frame)
				b.Activated:Connect(function() fn(); redraw() end)
				return b
			end

			local rows: any, order: any = {}, {} -- rows[player] = its button; order = everyone but you, by name
			local function filter()
				local words = search.Text:lower():match("^%s*(.-)%s*$")
				local found = 0
				for _, p in ipairs(order) do
					local fits = p.Name:lower():find(words, 1, true) ~= nil or p.DisplayName:lower():find(words, 1, true) ~= nil
					rows[p].Visible = fits
					if fits then found += 1 end
				end
				none.Visible = found == 0
			end
			local function sync(leaving) -- rows for everyone in the server
				order = {}
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= player and p ~= leaving then table.insert(order, p) end
				end
				table.sort(order, function(a, b)
					local x, y = a.DisplayName:lower(), b.DisplayName:lower()
					if x == y then return a.UserId < b.UserId end
					return x < y
				end)
				local here = {}
				for n, p in ipairs(order) do
					here[p] = true
					if not rows[p] then
						local b = make("TextButton", {Size=UDim2.new(1,0,0,32), Text=p.DisplayName.."  (@"..p.Name..")", TextSize=13,
							TextTruncate=Enum.TextTruncate.AtEnd, BackgroundColor3=bg, TextColor3=fg}, list)
						b.Activated:Connect(function() choose(p, not chosen[p]) end)
						rows[p] = b
					end
					rows[p].LayoutOrder = n
				end
				for p, b in pairs(rows) do
					if not here[p] then b:Destroy(); rows[p] = nil end
				end
				filter()
			end
			local function typed() -- stares at who you typed: the first one in the list that fits
				if not search.Text:find("%S") then return notify("Type a name in the search first") end
				for _, p in ipairs(order) do
					if rows[p].Visible then return choose(p, true) end
				end
				return notify("Player not found")
			end
			search:GetPropertyChangedSignal("Text"):Connect(function() list.CanvasPosition = Vector2.zero; filter() end)
			search.FocusLost:Connect(function(enter) if enter then typed() end end)
			bottomButton(204, "Set typed target", typed)
			local keyButton = bottomButton(166, "", function()
				rebinding = rebinding ~= "Stare at" and "Stare at" or nil -- clicking again cancels
				refreshKeys()
			end)
			local modeButton = bottomButton(128, "", function()
				mode = mode == MODES[1] and MODES[2] or MODES[1]
				switch(false)
			end)
			local cameraButton = bottomButton(90, "", function()
				byLook = not byLook
				switch(false)
			end)
			local stars: any = {}
			for name, b in pairs({Mode = modeButton, Camera = cameraButton}) do -- which of the two goes first
				stars[name] = make("TextButton", {Position=b.Position, Size=UDim2.fromOffset(32,32), Text="☆", TextSize=18}, frame)
				stars[name].Activated:Connect(function()
					star = star ~= name and name or nil
					switch(false)
				end)
				b.Position += UDim2.fromOffset(38, 0)
				b.Size -= UDim2.fromOffset(38, 0)
			end
			local hint = make("TextLabel", {Position=UDim2.new(0,8,1,-54), Size=UDim2.new(1,-16,0,34), Text="", TextSize=12, TextWrapped=true,
				BackgroundTransparency=1, BorderSizePixel=0, TextTransparency=0.35, TextXAlignment=Enum.TextXAlignment.Left}, frame)

			local win = {frame = frame, refresh = {}}
			table.insert(win.refresh, function()
				local now, key = fly.staring(), keys["Stare at"]
				local name = key ~= NONE and key.Name or nil
				keyButton.Text = rebinding == "Stare at" and "Press a key..." or "Keybind: "..(name or "None")
				modeButton.Text = "Mode: "..mode
				cameraButton.Text = "Camera stare: "..(byLook and "Yes" or "No")
				local count, one = 0, nil
				for p in pairs(chosen) do count, one = count + 1, p end
				local who = count == 0 and "the nearest player" or count == 1 and one.DisplayName or "the closest of the "..count.." you picked"
				local whom = count == 0 and "someone" or count == 1 and one.DisplayName or "someone you picked"
				local hold = holds()
				for which, b in pairs(stars) do
					b.Text, b.TextColor3 = star == which and "★" or "☆", star == which and Color3.fromRGB(255, 200, 50) or fg
				end
				if now then
					hint.Text = "Staring at "..now.DisplayName.."."..(held and " Let go of "..(name or "the key").." to stop." or name and " Press "..name.." to stop." or "")
				elseif not name then
					hint.Text = hold and "Set a keybind to use "..(byLook and "Camera stare." or "Hold Stare.") or "Choose someone to stare at."
				elseif looking() and not (star == "Mode" and count > 0) then
					hint.Text = "Hold "..name.." and look at "..(star == "Camera" and "someone" or whom).." to stare."
				else
					hint.Text = (hold and "Hold " or "Press ")..name.." to face "..who..(count > 0 and "." or ", or choose some.")
				end
				paintPlayers(list, rows, function(p) return chosen[p] == true end)
			end)
			local joined = Players.PlayerAdded:Connect(function() sync(); redraw() end)
			local left = Players.PlayerRemoving:Connect(function(p) sync(p); redraw() end)
			win.closed = function()
				update = nil
				joined:Disconnect(); left:Disconnect()
				if held or byLook and not pinned then switch(false) end
				if rebinding == "Stare at" then rebinding = nil; refreshKeys() end
			end
			update = function() refresh(win) end
			open.stare = win
			Size.free("stare", frame, SW, SH, 240, 358)
			sync()
			paintMenu()
			options["Menu corners"].set(options["Menu corners"].get())
			if spots.stare then
				local x, y = fit(frame, spots.stare[1], spots.stare[2])
				frame.Position = UDim2.fromOffset(x, y)
			end
			apply()
		end
		gui.Destroying:Connect(function() update = nil end)
	end)()
	local function openWindow(id)
		if open[id] and open[id].frame.Parent then
			return refresh(open[id])
		end
		open[id] = nil
		if id == "fly" then fly.windowOpen = false end
		if id == "executor" then buildExecutor() elseif id == "cfspeed" then buildCfSpeed() elseif id == "micup" then buildMicUp() elseif id == "clicker" then Clicker.build() elseif id == "spectate" then Watch.build() elseif id == "stare" then Stare.build() else build(id) end
		return nil
	end

	track(RunService.RenderStepped:Connect(timed("FPS counter", function(dt)
		frameCount, frameTime = frameCount + 1, frameTime + dt
		if frameTime >= 0.5 then fps, frameCount, frameTime = frameCount / frameTime, 0, 0 end
	end)))
	track(RunService.Heartbeat:Connect(timed("Command windows", function(dt)
		sinceRefresh += dt
		if sinceRefresh < 0.25 then return end
		sinceRefresh = 0
		for _, win in pairs(open) do refresh(win) end
	end)))

	group = "Menus and players"
	add("fps", "fps - live FPS, ping and players window", function() openWindow("fps") end)
	group = "Movement"
	add("guicfspeed", "guicfspeed <n> - open or close the CFrame speed window (a number also turns cfspeed on)", function(a)
		if tonumber(a) then
			commands.cfspeed(a)
		elseif open.cfspeed then -- typed again: closes it (your speed stays as it is)
			return close("cfspeed")
		end
		openWindow("cfspeed")
		return nil
	end)
	add("unguicfspeed", "unguicfspeed - close the CFrame speed window", function() close("cfspeed") end)
	group = "Teleport"
	add("micup", "micup <place> - Mic Up teleports window (with a place: goes straight there)", function(...)
		local text = table.concat({...}, " "):lower()
		if text == "" then return openWindow("micup") end
		for pass = 1, 2 do -- names that start with it first, then names that contain it
			for _, place in ipairs(PLACES) do
				local at = place[1]:lower():find(text, 1, true)
				if at and (at == 1 or pass == 2) then return visit(place) end
			end
		end
		notify("No place called that - see ;micup")
		return nil
	end)
	add("unmicup", "unmicup - close the Mic Up window", function() close("micup") end)
	group = "Movement"
	add("stareat", "stareat <player> - keep facing them, or a few: bob, amy (without a name: opens the stare window)", function(...)
		local name = table.concat({...}, " ")
		if name == "" then return openWindow("stare") end
		local people, names = {}, {}
		for part in name:gmatch("[^,]+") do -- more than one: ;stareat bob, amy
			local p = find((part:gsub("^%s+", ""):gsub("%s+$", "")))
			if not p then return notify("Player not found: "..part) end
			if not table.find(people, p) then
				table.insert(people, p)
				table.insert(names, p.Name)
			end
		end
		if #people == 0 then return notify("Player not found") end
		Stare.at(people)
		notify("Staring at "..table.concat(names, ", ")..(#people > 1 and " (whoever is closest)" or ""))
		return nil
	end)
	add("unstare", "unstare - stop staring, and close the stare window", function()
		notify(fly.staring() and "Stopped staring" or "Not staring at anyone")
		Stare.stop()
		close("stare")
	end)
	group = "Menus and players"
	add("unfps", "unfps - close the FPS window", function() close("fps") end)
	add("unspeed", "unspeed - close the speed window", function() close("movement") end)
	add("executor", "executor - a window to run your own Lua", function() openWindow("executor") end)
	add("exec", "exec - same as executor", function() openWindow("executor") end)
	add("spectate", "spectate <player> - spectate window (with a name: watches them right away)", function(...)
		local name = table.concat({...}, " ")
		if name ~= "" then
			local p = find(name)
			if not p then return notify("Player not found") end
			Watch.start(p)
		end
		openWindow("spectate")
		return nil
	end)
	add("unspectate", "unspectate - camera back to you, and close the window", function() Watch.stop(); close("spectate") end)
	add("autoclicker", "autoclicker - auto clicker window (F6 starts and stops it)", function() openWindow("clicker") end)
	add("unautoclicker", "unautoclicker - stop the auto clicker and close it", function() Clicker.stop(); close("clicker") end)
	add("closewindows", "closewindows - close every command window", function()
		for id in pairs(open) do if id ~= "movement" then close(id) end end -- the speed window stays until ;unspeed
	end)
	-- typing one of these opens its window too (not from auto exec, and not with Command windows off)
	for name, id in pairs(opens) do
		local fn = commands[name]
		if name ~= "fps" then
			commands[name] = function(...)
				fn(...)
				if windowsOn and not quietNotify then openWindow(id) end
			end
		end
	end

	option(optPage, 13, "Command windows", {"On","Off"}, function(v)
		windowsOn = v == "On"
		if not windowsOn then for id in pairs(open) do if id ~= "fps" and id ~= "executor" and id ~= "movement" and id ~= "micup" and id ~= "clicker" and id ~= "spectate" and id ~= "stare" then close(id) end end end
	end)
	options["Fly boost"] = { -- saved when it isn't the usual 1.5
		get = function() return fly.boost ~= 1.5 and fly.boost or nil end,
		set = function(v) fly.boost = (type(v) == "number" and v >= 1) and math.min(v, 10) or 1.5 end,
	}
	options["Executor text"] = { -- what is in the executor box
		get = function() return execText ~= "" and execText or nil end,
		set = function(v)
			execText = type(v) == "string" and v or ""
			if open.executor and open.executor.box then open.executor.box.Text = execText end
		end,
	}
	options["Window spots"] = { -- where you dragged each window
		get = function() return next(spots) and spots or nil end,
		set = function(v)
			spots = {}
			if type(v) ~= "table" then return end
			for id, xy in pairs(v) do
				if (defs[id] or id == "executor" or id == "cfspeed" or id == "micup" or id == "clicker" or id == "spectate" or id == "stare") and type(xy) == "table" and tonumber(xy[1]) and tonumber(xy[2]) then spots[id] = {tonumber(xy[1]), tonumber(xy[2])} end
			end
		end,
	}
end)()

---------------- Lag check ----------------
-- ;lagcheck times every per-frame job of the bar for 5 seconds (see timed() at the top) and says what costs most.
-- It also counts the bar's highlights: those cost graphics-card time, which a timer here can't see.
;(function()
	local running, panel = false, nil
	local function showResult(lines) -- a window with the result; stays until you close it
		if panel then panel:Destroy() end
		local W, LINE = 460, 20
		panel = make("Frame", {Name="LagCheck", Size=UDim2.fromOffset(W, 34 + #lines * LINE + 22),
			Position=UDim2.new(0.5, -W/2, 0, 70), Active=true}, gui)
		make("TextLabel", {Size=UDim2.new(1,-26,0,26), Text="  Lag check", TextSize=14,
			TextXAlignment=Enum.TextXAlignment.Left}, panel)
		make("TextButton", {Size=UDim2.fromOffset(26,26), Position=UDim2.new(1,-26,0,0), Text="X", TextSize=14}, panel)
			.Activated:Connect(function() panel:Destroy(); panel, Size.live.lagcheck = nil, nil end)
		for i, text in ipairs(lines) do
			make("TextLabel", {Size=UDim2.new(1,-16,0,LINE), Position=UDim2.fromOffset(8, 30 + (i - 1) * LINE), BorderSizePixel=0,
				TextSize=13, TextXAlignment=Enum.TextXAlignment.Left, TextTruncate=Enum.TextTruncate.AtEnd, Text=text}, panel)
		end
		Size.window("lagcheck", panel, W, 34 + #lines * LINE + 22)
		paintMenu() -- your menu theme
		options["Menu corners"].set(options["Menu corners"].get())
	end
	gui.Destroying:Connect(function() panel = nil end)
	local function countMarks()
		local highlights, tags = 0, 0
		for _, name in ipairs({"CommandBarESP", "CommandBarMM2", "CommandBarLocate"}) do
			for _, home in ipairs({hiddenUi or false, coreGui, playerGui}) do
				local found = false
				pcall(function()
					local screen = home and home:FindFirstChild(name)
					if not screen then return end
					found = true
					for _, o in ipairs(screen:GetChildren()) do
						if o:IsA("Highlight") and o.Enabled then highlights = highlights + 1
						elseif o:IsA("BillboardGui") and o.Enabled then tags = tags + 1 end
					end
				end)
				if found then break end
			end
		end
		return highlights, tags
	end
	group = "Menus and players"
	add("lagcheck", "lagcheck - find out what in the bar costs FPS (takes 5 seconds)", function()
		if running then return notify("Lag check is already running") end
		running = true
		lagTimes = {}
		local frames, frameTime = 0, 0
		local counter = RunService.RenderStepped:Connect(function(dt) frames, frameTime = frames + 1, frameTime + dt end)
		notify("Lag check: measuring for 5 seconds - play like normal")
		task.delay(5, function()
			counter:Disconnect()
			local times = lagTimes
			lagTimes, running = nil, false
			if frames == 0 then return notify("Lag check: no frames were measured") end
			local frameMs = frameTime / frames * 1000
			local list, total = {}, 0
			for name, e in pairs(times) do
				local ms = e[1] / frames * 1000
				table.insert(list, {name, ms})
				if name ~= "Anti-fling" then total = total + ms end -- (it runs inside the movement loop, already counted)
			end
			table.sort(list, function(a, b) return a[2] > b[2] end)
			local highlights, tags = countMarks()
			local fps = math.floor(frames / frameTime + 0.5)
			print("[CommandBar] Lag check: "..fps.." FPS, "..string.format("%.2f", frameMs).." ms per frame")
			print(string.format("[CommandBar]   the bar: %.3f ms per frame (%.1f%% of each frame)", total, total / frameMs * 100))
			for _, item in ipairs(list) do print(string.format("[CommandBar]   %-52s %.3f ms", item[1], item[2])) end
			print("[CommandBar]   highlights showing: "..highlights..", name tags: "..tags
				.." (highlights cost graphics-card time, not counted above)")
			local share = math.floor(total / frameMs * 100 + 0.5)
			local lines = {
				fps.." FPS ("..string.format("%.1f", frameMs).." ms per frame)",
				"The bar: "..string.format("%.2f", total).." ms of each frame ("..share.."%)",
			}
			for i = 1, math.min(6, #list) do
				if list[i][2] >= 0.005 then table.insert(lines, "   "..list[i][1]..": "..string.format("%.2f", tonumber(list[i][2]) or 0).." ms") end
			end
			table.insert(lines, "Highlights showing: "..highlights.."   Name tags: "..tags)
			if highlights >= 8 then
				table.insert(lines, "Highlights cost a lot of FPS in full servers.")
				table.insert(lines, "Try ;unesp, ;unmm2esp or ;unlocate all and check again.")
			elseif share < 5 then
				table.insert(lines, "The bar isn't what's slowing you down.")
				table.insert(lines, "It's the game itself, or something else you run.")
			else
				table.insert(lines, "Turn off the top one and run ;lagcheck again.")
			end
			showResult(lines)
			notify("Lag check done - "..fps.." FPS, the bar uses "..share.."% (full list in F9)")
			return nil
		end)
		return nil
	end)
end)()

---------------- More commands: going back, waypoints, air walk, joins, timer ----------------
;(function() -- a function so its locals don't count against the 200 the main script may have
	local function alive() -- your humanoid and root, or nothing
		local h, r = hum(), root()
		if h and r and h.Health > 0 then return h, r end
		return nil
	end
	local function goTo(cf) -- true if you were moved
		local h, r = alive()
		if not h then return notify("You need to be alive for that") end
		unsit() -- off someone's head
		if h.SeatPart then -- out of a car or chair first, or it comes along
			h.Sit = false
			task.wait()
			if root() ~= r then return end
		end
		r.AssemblyLinearVelocity, r.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		char():PivotTo(cf)
		return true
	end

	---- ;back: remembers where you were before the last teleport (yours or the game's) or death
	local backTo, last, ground, body, settled, sat = nil, nil, nil, nil, 0, false
	track(RunService.Heartbeat:Connect(timed("Back (where you were)", function(dt)
		local h, r = alive()
		if not h then return end
		if r ~= body then -- a new body: you died or were respawned
			if body then backTo = ground or backTo end
			body, last, ground, settled = r, nil, nil, os.clock() + 2 -- the game still moves you to the spawn now
		end
		if os.clock() < fakeFlingUntil then last = nil; return end -- ;fakeout and ;fakefling bring you back themselves
		local cf = r.CFrame
		local sitting = sitState.active and sat -- riding someone's head: every move is theirs
		sat = sitState.active
		if last and not sitting and os.clock() > settled
			and (cf.Position - last.Position).Magnitude > math.max(25, 600 * (dt or 0)) then backTo = last end
		last = cf
		if h.FloorMaterial ~= Enum.Material.Air then ground = cf end
	end)))

	---- ;glide: slides over to someone instead of teleporting
	local gliding
	local function stopGlide() if gliding then gliding:Disconnect(); gliding = nil end end
	local function glide(p)
		stopGlide()
		unsit()
		local _, mine = alive()
		local giveUp = os.clock() + 60
		local conn
		conn = RunService.Heartbeat:Connect(function(dt)
			local _, r = alive()
			local them = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if not r or r ~= mine or not them or os.clock() > giveUp then return stopGlide() end
			local gap = them.Position - r.Position
			r.AssemblyLinearVelocity = Vector3.zero
			if gap.Magnitude < 5 then return stopGlide() end
			r.CFrame = r.CFrame + gap.Unit * math.min(80 * dt, gap.Magnitude - 4)
			return nil
		end)
		gliding = conn
	end

	---- ;airwalk: an invisible floor under your feet. It only ever goes up with you; hold Q to sink.
	local AIR_FLOOR = Enum.Material.ForceField -- so your own floor can be told from a real one
	local air -- {part, conn, level}
	local function stopAir()
		if not air then return end
		air.conn:Disconnect()
		air.part:Destroy()
		air = nil
	end
	local function feet(h, r)
		return r.Position.Y - r.Size.Y / 2 - (h.RigType == Enum.HumanoidRigType.R6 and 2 or h.HipHeight)
	end
	local function startAir()
		stopAir()
		local h, r = alive()
		if not h then return notify("You need to be alive for that") end
		local part = Instance.new("Part")
		part.Name, part.Anchored, part.Transparency, part.Material = "CommandBarAirWalk", true, 1, AIR_FLOOR
		part.Size, part.CastShadow, part.CanTouch = Vector3.new(8, 1, 8), false, false
		air = {part = part, level = feet(h, r)}
		local rising = false
		local function step(dt)
			local h, r = alive()
			if not h then return end
			local y, up = feet(h, r), r.AssemblyLinearVelocity.Y
			if h.FloorMaterial ~= Enum.Material.Air and h.FloorMaterial ~= AIR_FLOOR then
				air.level = math.max(air.level, y) -- walking up a real hill
			elseif rising and up <= 0 and y > air.level then
				air.level = y -- the top of a jump: stand here
			end
			rising = up > 1
			if UIS:IsKeyDown(Enum.KeyCode.Q) and not UIS:GetFocusedTextBox() then air.level = air.level - 25 * dt end
			part.CFrame = CFrame.new(r.Position.X, air.level - 0.5, r.Position.Z)
		end
		air.conn = RunService.PreSimulation:Connect(timed("Air walk", step))
		step(0)
		part.Parent = workspace
		return nil
	end

	---- ;autojump: jumps by itself while you walk
	local autoJump = false
	track(RunService.Heartbeat:Connect(timed("Auto jump", function()
		if not autoJump or flying then return end
		local h = alive()
		if h and h.MoveDirection.Magnitude > 0 and h.FloorMaterial ~= Enum.Material.Air then h.Jump = true end
	end)))

	---- ;joins: says who joins and leaves
	local joins = {}
	local function stopJoins()
		for _, c in ipairs(joins) do c:Disconnect() end
		joins = {}
	end
	local function both(p) return p.DisplayName == p.Name and p.Name or p.DisplayName.." (@"..p.Name..")" end

	local timer = 0 -- goes up when a timer is replaced, so the old one stays quiet
	tabResets["Movement"] = (function(old) return function() old(); stopAir(); autoJump = false; stopGlide() end end)(tabResets["Movement"])
	gui.Destroying:Connect(function()
		stopAir(); stopGlide(); stopJoins()
		autoJump, timer = false, timer + 1
	end)

	group = "Teleport"
	add("back", "back - where you were before you last teleported or died", function()
		if not backTo then return notify("Nowhere to go back to yet") end
		if goTo(backTo) then notify("Back - type it again to return") end
		return nil
	end)
	add("up", "up <n> - teleport up that many studs (50 if you don't say)", function(a)
		local r = root()
		goTo(r.CFrame + Vector3.new(0, num(a, 50), 0))
	end)
	add("spawn", "spawn - teleport to the spawn", function()
		local pad = player.RespawnLocation or workspace:FindFirstChildWhichIsA("SpawnLocation", true)
		if not pad then return notify("This game has no normal spawn") end
		goTo(pad.CFrame + Vector3.new(0, 4, 0))
		return nil
	end)
	add("topos", "topos <x> <y> <z> - teleport to coordinates", function(...)
		local n = {}
		for v in table.concat({...}, " "):gmatch("%-?%d+%.?%d*") do table.insert(n, tonumber(v)) end
		if #n < 3 then return notify("Like this: ;topos 10 50 -20") end
		goTo(CFrame.new(n[1], n[2], n[3]))
		return nil
	end)
	add("glide", "glide <player> - slide over to them", function(...)
		local p = find(table.concat({...}, " "))
		if not p then return notify("Player not found") end
		glide(p)
		notify("Gliding to "..p.DisplayName)
		return nil
	end)
	add("unglide", "unglide - stop gliding", stopGlide)

	local points = _G.CommandBarPoints or {} -- kept when you run the script again, gone when you leave
	_G.CommandBarPoints = points
	add("setwp", "setwp <name> - save this spot under a name", function(...)
		local name = table.concat({...}, " "):lower()
		if name == "" then return notify("Give it a name, like ;setwp base") end
		points[name] = root().CFrame
		notify("Saved waypoint "..name)
		return nil
	end)
	add("wp", "wp <name> - teleport to a saved spot", function(...)
		local name = table.concat({...}, " "):lower()
		if not points[name] then return notify("No waypoint called that - see ;wps") end
		goTo(points[name])
		return nil
	end)
	add("wps", "wps - list your saved spots", function()
		local names = {}
		for name in pairs(points) do table.insert(names, name) end
		table.sort(names)
		notify(#names > 0 and table.concat(names, ", ") or "No waypoints yet - save one with ;setwp")
	end)
	add("delwp", "delwp <name> - delete a saved spot", function(...)
		local name = table.concat({...}, " "):lower()
		notify(points[name] and "Deleted "..name or "No waypoint called that")
		points[name] = nil
	end)

	group = "Movement"
	add("airwalk", "airwalk - walk on air (jump to go higher, hold Q to go down)", function()
		startAir()
		if air then notify("Air walk on - jump to go higher, hold Q to go down") end
	end)
	add("unairwalk", "unairwalk - stop walking on air", function() stopAir(); notify("Air walk off") end)
	add("autojump", "autojump - jump by itself while you walk", function() autoJump = true; notify("Auto jump on") end)
	add("unautojump", "unautojump - stop auto jump", function() autoJump = false; notify("Auto jump off") end)
	add("refresh", "refresh - respawn and come back to this spot", function()
		local h, r = alive()
		if not h then return notify("You need to be alive for that") end
		unsit()
		local spot, conn = r.CFrame, nil
		conn = player.CharacterAdded:Connect(function(new)
			conn:Disconnect()
			if not new:WaitForChild("HumanoidRootPart", 10) then return end
			task.wait(0.4) -- the game puts you on the spawn first
			if gui.Parent and char() == new then new:PivotTo(spot) end
		end)
		h.Health = 0
		return nil
	end)

	group = "Menus and players"
	add("joins", "joins - says who joins and leaves", function()
		stopJoins()
		joins = {
			Players.PlayerAdded:Connect(function(p) notify(both(p).." joined") end),
			Players.PlayerRemoving:Connect(function(p) notify(both(p).." left") end),
		}
		notify("Join messages on")
	end)
	add("unjoins", "unjoins - stop the join messages", function() stopJoins(); notify("Join messages off") end)
	add("friends", "friends - your friends in this server", function()
		local names = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= player then
				local ok, yes = pcall(function() return player:IsFriendsWithAsync(p.UserId) end)
				if ok and yes then table.insert(names, p.DisplayName) end
			end
		end
		notify(#names > 0 and "Friends here: "..table.concat(names, ", ") or "No friends in this server")
	end)
	add("uptime", "uptime - how long you've been in this server", function()
		local m = math.floor(workspace.DistributedGameTime / 60)
		notify("Here for "..(m >= 60 and math.floor(m / 60).." h " or "")..(m % 60).." min")
	end)
	add("timer", "timer <minutes> - reminds you when it's over (0 cancels)", function(a)
		local n = tonumber(a)
		if not n then return notify("Like this: ;timer 10") end
		timer = timer + 1
		if n <= 0 then return notify("Timer cancelled") end
		local mine = timer
		notify("Timer set: "..n.." min")
		task.delay(n * 60, function()
			if timer ~= mine then return end
			print("[CommandBar] Timer: "..n.." min are over")
			for _ = 1, 4 do -- a message only stays 3 seconds
				if timer ~= mine then return end
				notify("Timer: "..n.." min are over!")
				task.wait(2.5)
			end
		end)
		return nil
	end)
	add("volume", "volume <0-10> - Roblox's volume", function(a)
		local n = tonumber(a)
		if not n then return notify("Like this: ;volume 5") end
		n = math.clamp(n, 0, 10)
		local ok = pcall(function() UserSettings():GetService("UserGameSettings").MasterVolume = n / 10 end)
		notify(ok and "Volume: "..n or "Your executor can't change the volume")
		return nil
	end)
	add("fpscap", "fpscap <n> - highest FPS (0 = no limit)", function(a)
		local n = tonumber(a)
		if not n then return notify("Like this: ;fpscap 120") end
		if type(exec.setfpscap) ~= "function" then return notify("Your executor can't change the FPS cap") end
		n = n <= 0 and 0 or math.max(n, 15)
		exec.setfpscap(n)
		notify(n == 0 and "FPS cap off" or "FPS cap: "..n)
		return nil
	end)
end)()

---------------- Opening screen: Mobile or PC ----------------
-- Shown until you pick one; the pick is saved. ;device (or Options) brings it back.
--   Mobile: a small ; icon you can drag around, tap it to open and close the bar
--   PC: a message that says which key opens the bar
local Device: any = {}
;(function()
	local T = Enum.UserInputType
	local ICON = 46
	local picked: any, cover: any, iconSpot: any = nil, nil, nil -- "Mobile" or "PC"; the opening screen; where you left the icon
	local function openKey() return keys.Open == K.Semicolon and ";" or keys.Open.Name end

	local icon = make("TextButton", {Name="CommandBarIcon", Size=UDim2.fromOffset(ICON,ICON), Position=UDim2.new(0,14,0.35,0), Text=";", TextSize=28,
		Visible=false, AutoButtonColor=false, Active=true, ZIndex=20}, gui)
	look.addBack(icon)
	local function placeIcon(x, y) -- keeps all of it on the screen
		local screen = gui.AbsoluteSize
		if screen.X > 100 then x, y = math.clamp(x, 0, screen.X - ICON), math.clamp(y, 0, screen.Y - ICON) end
		icon.Position = UDim2.fromOffset(x, y)
	end
	local press: any -- {input, start, from, moved}: a finger on the icon
	icon.InputBegan:Connect(function(i)
		if i.UserInputType == T.Touch or i.UserInputType == T.MouseButton1 then
			press = {input = i, start = i.Position, from = icon.AbsolutePosition, moved = false}
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if not press or not (i == press.input or (press.input.UserInputType == T.MouseButton1 and i.UserInputType == T.MouseMovement)) then return end
		local by = i.Position - press.start
		if not press.moved and math.abs(by.X) + math.abs(by.Y) < 10 then return end -- still a tap
		press.moved = true
		placeIcon(press.from.X + by.X, press.from.Y + by.Y)
	end))
	track(UIS.InputEnded:Connect(function(i)
		if not press or not (i == press.input or i.UserInputType == press.input.UserInputType) then return end
		local moved = press.moved
		press = nil
		if moved then
			iconSpot = {icon.Position.X.Offset, icon.Position.Y.Offset}
		elseif bar.Visible then
			input:ReleaseFocus()
			input.Text, bar.Visible = "", false
		else
			openBar()
			input:CaptureFocus() -- brings up the keyboard
		end
	end))
	track(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() -- the phone was turned
		if iconSpot then placeIcon(iconSpot[1], iconSpot[2]) end
	end))

	local function closeCover()
		if cover then cover:Destroy(); cover = nil end
	end
	local function use(device) -- without opening anything
		picked = device
		icon.Visible = device == "Mobile"
		closeCover()
	end
	local function sayKey()
		local text = 'Press "'..openKey()..'" to open the command bar'
		notify(text)
		task.delay(3, function() if gui.Parent and picked == "PC" and not bar.Visible then notify(text) end end) -- a message only stays 3 seconds
	end
	local function pick(device)
		use(device)
		if device == "Mobile" then openBar() else sayKey() end
	end

	Device.ask = function()
		closeCover()
		settings.Visible, bar.Visible = false, false
		cover = make("Frame", {Name="CommandBarStart", Size=UDim2.new(1,0,1,200), Position=UDim2.fromOffset(0,-100), BackgroundTransparency=0.35,
			BorderSizePixel=0, Active=true, ZIndex=50}, gui)
		local box = make("Frame", {Size=UDim2.fromOffset(320,206), Position=UDim2.new(0.5,-160,0.5,-103)}, cover)
		look.addPanel(box)
		make("TextLabel", {Size=UDim2.new(1,0,0,32), Text="Command Bar", TextSize=16}, box)
		make("TextLabel", {Size=UDim2.new(1,-20,0,24), Position=UDim2.fromOffset(10,38), Text="What are you playing on?", TextSize=14,
			BackgroundTransparency=1, BorderSizePixel=0}, box)
		local function choice(x, name)
			local b = make("TextButton", {Size=UDim2.fromOffset(140,124), Position=UDim2.fromOffset(x,70), Text="", AutoButtonColor=false}, box)
			make("TextLabel", {Size=UDim2.new(1,0,0,28), Position=UDim2.new(0,0,1,-34), Text=name, TextSize=16, BackgroundTransparency=1, BorderSizePixel=0}, b)
			b.Activated:Connect(function() pick(name) end)
			return b
		end
		local phone, pc = choice(14, "Mobile"), choice(166, "PC")
		-- the pictures, drawn with outlines
		make("Frame", {Size=UDim2.fromOffset(36,64), Position=UDim2.fromOffset(52,16)}, phone)
		make("Frame", {Size=UDim2.fromOffset(28,46), Position=UDim2.fromOffset(56,22)}, phone)
		make("Frame", {Size=UDim2.fromOffset(10,2), Position=UDim2.fromOffset(65,74)}, phone)
		make("Frame", {Size=UDim2.fromOffset(82,50), Position=UDim2.fromOffset(29,16)}, pc)
		make("Frame", {Size=UDim2.fromOffset(10,8), Position=UDim2.fromOffset(65,68)}, pc)
		make("Frame", {Size=UDim2.fromOffset(40,3), Position=UDim2.fromOffset(50,78)}, pc)
		paintMenu()
		options["Menu corners"].set(options["Menu corners"].get())
	end
	Device.start = function() -- when the script starts, after your settings are loaded
		if not picked then Device.ask() elseif picked == "PC" then sayKey() end
	end
	track(bar:GetPropertyChangedSignal("Visible"):Connect(function()
		if cover and bar.Visible then use("PC") end -- opened it with the key: that answers the question
	end))

	---- The same choice inside Roblox's own menu (Esc), at the bottom left. It has its own screen so it can sit on top of that menu,
	---- which only works when the bar is in CoreGui: Roblox draws its menu over everything in PlayerGui.
	local guiService = game:GetService("GuiService")
	local menuScreen: any = Instance.new("ScreenGui")
	menuScreen.Name, menuScreen.ResetOnSpawn, menuScreen.DisplayOrder, menuScreen.Enabled = "CommandBarMenu", false, 2000000000, false
	menuScreen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	placeGui(menuScreen)
	gui.Destroying:Connect(function() menuScreen:Destroy() end)
	local panel = make("Frame", {Size=UDim2.fromOffset(204,72), Position=UDim2.new(0,14,1,-86), Active=true}, menuScreen)
	look.addPanel(panel)
	look.watch(menuScreen)
	make("TextLabel", {Size=UDim2.new(1,0,0,28), Text="Command Bar", TextSize=13, BackgroundTransparency=1, BorderSizePixel=0}, panel)
	local choices: any = {}
	local later: any -- picked in the menu: the bar or the message waits until the menu is closed
	local function paintPanel()
		for _, o in ipairs(menuScreen:GetDescendants()) do
			if o:IsA("UIStroke") then o.Color = fg
			elseif o:IsA("GuiObject") then
				local on = choices[picked] == o -- the current one is filled in
				o.BackgroundColor3 = on and fg or bg
				if not o:IsA("Frame") then o.TextColor3 = on and bg or fg end
			end
		end
		look.paintAll()
	end
	for n, name in ipairs({"PC","Mobile"}) do
		choices[name] = make("TextButton", {Size=UDim2.fromOffset(90,32), Position=UDim2.fromOffset(8 + (n-1) * 98,32), Text=name, TextSize=14,
			AutoButtonColor=false}, panel)
		choices[name].Activated:Connect(function()
			if name ~= picked then later = name end
			use(name)
			paintPanel()
		end)
	end
	local function menuOpened()
		paintPanel()
		menuScreen.Enabled = true
	end
	track(guiService.MenuOpened:Connect(menuOpened))
	track(guiService.MenuClosed:Connect(function()
		menuScreen.Enabled = false
		local device = later
		later = nil
		if device then pick(device) end
	end))
	if guiService.MenuIsOpen then menuOpened() end

	options["Device"] = {
		get = function() return picked end,
		set = function(v) if v == "Mobile" or v == "PC" then use(v) end end,
	}
	options["Icon spot"] = {
		get = function() return iconSpot end,
		set = function(v)
			if type(v) == "table" and tonumber(v[1]) and tonumber(v[2]) then
				iconSpot = {tonumber(v[1]), tonumber(v[2])}
				placeIcon(iconSpot[1], iconSpot[2])
			end
		end,
	}
	row(optPage, 16, "Choose Mobile or PC again").Activated:Connect(Device.ask)
	group = "Menus and players"
	add("device", "device - choose Mobile or PC again", Device.ask)
end)()

---------------- Sections ----------------
for title, names in pairs({
	["Menus and players"] = "help settings customize theme tp view unview spectate unspectate follow unfollow age id dist players count ping coords rejoin serverhop hop autoexec antivcb fps unfps closewindows antiafk unantiafk executor exec lagcheck joins unjoins friends uptime timer volume fpscap autoclicker unautoclicker device",
	["ESP"] = "esp unesp espteam unespteam chams unchams espoutline unespoutline espnames unespnames esphealth unesphealth esptransparent unesptransparent hide unhide permhide unpermhide permmute unpermmute permlist locate unlocate mm2 mm2esp unmm2esp mm2gun unmm2gun mm2roles",
	["Movement"] = "speed unspeed cfspeed uncfspeed guicfspeed unguicfspeed jump hipheight gravity fly unfly sfly unsfly noclip clip antifling unantifling sit unsit infjump uninfjump fakefling fakeout airwalk unairwalk autojump unautojump refresh stareat unstare leap freeze unfreeze spin unspin stun unstun sprint walk moon normal reset",
	["Teleport"] = "savepos loadpos clicktp unclicktp ftp unftp back up spawn topos glide unglide setwp wp wps delwp micup unmicup",
	["Head sit"] = "headsit hs unheadsit uhs rehs hsnext hsprev hsview hsauto hsoffset hslead",
	["Camera and screen"] = "ctrllock unctrllock shiftlock unshiftlock enableshiftlock fov zoom firstperson thirdperson hideui showui freecam unfreecam fc unfc fixcam restorecam",
	["World"] = "infbaseplate uninfbaseplate simplegrass unsimplegrass baseplate unbaseplate lowgfx unlowgfx time day night bright dark fog nofog infvoid uninfvoid antivoid unantivoid xray unxray",
	["Effects"] = "fire smoke sparkles pointlight unfx ghost unghost restore",
}) do
	for name in names:gmatch("%S+") do
		if labels[name] then labels[name].group = title end
	end
end
-- tp also belongs under Teleport
local sectionButtons = {}
local tabReset = make("TextButton", {Size=UDim2.new(1,-8,0,30), LayoutOrder=-3, TextSize=14, Text=""}, cmdPage) -- top of the list
tabReset.Activated:Connect(function()
	tabResets[section]()
	notify(section.." reset")
end)
pick = function(title)
	section = title
	tabReset.Text, tabReset.Visible = "Reset "..title, tabResets[title] ~= nil
	for _, item in ipairs(sitRows) do item.Visible = title == "Head sit" end
	for name, item in pairs(labels) do
		item.label.Visible = item.group == title or (title == "Teleport" and name == "tp")
	end
	for t, b in pairs(sectionButtons) do
		b.BackgroundColor3, b.TextColor3 = t == title and fg or bg, t == title and bg or fg
	end
	cmdPage.CanvasPosition = Vector2.zero
end
for _, title in ipairs({"Menus and players","Movement","Teleport","Head sit","ESP","Camera and screen","World",
	"Effects","Colors","Materials","Quick values","Emotes"}) do
	local b = make("TextButton", {Size=UDim2.new(1,-10,0,24), Text=title, TextSize=12, TextWrapped=true}, side)
	sectionButtons[title] = b
	b.Activated:Connect(function() pick(title) end)
end
make("TextButton", {Size=UDim2.new(1,-10,0,24), LayoutOrder=1, Text="Reset everything", TextSize=12, TextWrapped=true}, side)
	.Activated:Connect(resetAll)
side.Visible = false
pick(section)

---------------- Suggestions ----------------
-- A list under the bar with the commands, then the players, that match what you are typing
local suggestKey -- handles Tab and the arrow keys while typing
local finishText -- on Enter: swaps what you typed for the highlighted command or player
;(function()
	local MAX, HEIGHT, GAP = 6, 24, 6
	local names = {}
	for name in pairs(commands) do if labels[name] then table.insert(names, name) end end -- aliases have no label, so they are not offered
	table.sort(names)
	local list = make("Frame", {Visible=false}, bar) -- inside the bar, so it moves and hides with it
	look.addPanel(list, true)
	local listStroke = list:FindFirstChildOfClass("UIStroke")
	local chosen = false -- you moved through the list with the arrow keys
	local buttons, matches, selected = {}, {}, 1 -- each match: text = what is shown, fill = what picking it types
	local shownFor

	local BLUE = Color3.fromRGB(60, 125, 255)
	local function paint()
		list.BackgroundColor3, listStroke.Color = look.bg, look.accent
		for i, b in ipairs(buttons) do
			local match, on = matches[i], i == selected
			b.Visible = match ~= nil
			if match then
				b.Text = "  "..match.text
				if match.player then -- players are blue here too, like in the windows
					b.BackgroundColor3, b.TextColor3 = on and BLUE or look.bg:Lerp(BLUE, 0.35), on and WHITE or look.text
				else
					b.BackgroundColor3, b.TextColor3 = on and look.text or look.bg, on and look.bg or look.text
				end
			end
		end
	end
	local function addPlayers(word, typed)
		local quick, last = {}, {}
		if labels[word].usage:find("nearest", 1, true) then
			for _, name in ipairs({"nearest","random"}) do
				if name:sub(1, #typed) == typed then table.insert(quick, {text=name, fill=word.." "..name}) end
			end
		end
		if labels[word].usage:find("/all>", 1, true) and ("all"):sub(1, #typed) == typed then
			table.insert(typed == "all" and quick or last, {text="all", fill=word.." all"})
		end
		local quickFirst = typed == "" or typed == "nearest" or typed == "random" or typed == "all"
		if quickFirst and #quick > 0 then matches = quick end
		for _, p in ipairs(matchPlayers(typed)) do
			if #matches >= MAX then break end
			table.insert(matches, {text=p.DisplayName.." (@"..p.Name..")", fill=word.." "..p.Name, player=true})
		end
		if not (quickFirst and #quick > 0) then
			for _, match in ipairs(quick) do
				if #matches < MAX then table.insert(matches, match) end
			end
		end
		for _, match in ipairs(last) do
			if #matches < MAX then table.insert(matches, match) end
		end
		if #matches == 0 then matches[1] = {text="No player found"} end
	end
	---- Similar commands, for a typo or a word from the description. These have guess = true: Enter fills them in and waits.
	local about = {} -- name -> its description as " word word word"
	for _, name in ipairs(names) do
		about[name] = " "..(labels[name].usage:match(" %- (.*)$") or ""):lower():gsub("[^%w]+", " ")
	end
	local COMMON = {the=true, you=true, your=true, ["and"]=true, ["for"]=true, off=true, with=true, that=true, them=true, are=true, its=true, say=true}
	local OTHER_WORDS = { -- what people call it -> commands (any that don't exist are skipped)
		watch="spectate view", teleport="tp goto spawn topos", ["goto"]="tp", bring="tp", invisible="ghost", wallhack="esp xray", wall="noclip xray",
		respawn="reset refresh", die="reset", kill="reset", leave="rejoin serverhop", server="serverhop rejoin", afk="antiafk", friend="friends",
		location="coords savepos setwp", position="coords savepos setwp", save="savepos setwp", waypoint="setwp wp wps", clicker="autoclicker",
		walkspeed="speed", jumppower="jump", superman="sfly", camera="fixcam freecam view", stuck="fixcam", unstuck="fixcam", bright="fullbright", undo="normal back", reset="normal reset",
		void="fakeout infvoid antivoid", script="executor", chair="sit unsit", stop="normal", spin="spin", lag="lagcheck fps", mic="micup",
	}
	local function distance(a: string, b: string) -- typos between a and b (swapped letters are one), and between a and the start of b
		local before, row, last = nil, {}, #b
		for j = 0, last do row[j] = j end
		for i = 1, #a do
			local new = {[0] = i}
			for j = 1, last do
				local same = a:byte(i) == b:byte(j)
				local d = math.min(row[j] + 1, new[j-1] + 1, row[j-1] + (same and 0 or 1))
				if before and i > 1 and j > 1 and a:byte(i) == b:byte(j-1) and a:byte(i-1) == b:byte(j) then d = math.min(d, before[j-2] + 1) end
				new[j] = d
			end
			before, row = row, new
		end
		local start = row[last]
		for j = math.max(#a - 1, 1), last do start = math.min(start, row[j]) end
		return row[last], start
	end
	local function similar(word, typosOnly) -- names, the best first
		if #word < 3 then return {} end
		local most = #word <= 4 and 1 or #word <= 7 and 2 or 3
		local score = {}
		for _, name in ipairs(names) do
			local long = #name > #word + most -- too long to be the whole word: only its start can match
			local whole, start = 99, 99
			if #name >= #word - most then whole, start = distance(word, long and name:sub(1, #word + most) or name) end
			if long then whole = 99 end
			local typos = math.min(whole, start + 0.5)
			if math.min(whole, start) <= most and (#word > 4 or name:sub(1, 1) == word:sub(1, 1)) then score[name] = typos end
		end
		if not typosOnly then
			for other, list in pairs(OTHER_WORDS) do
				if other:sub(1, #word) == word then
					local n = 0
					for name in list:gmatch("%S+") do
						n += 1
						if labels[name] then score[name] = math.min(score[name] or 9, 0.4 + n / 100) end
					end
				end
			end
			if not COMMON[word] then
				for name, words in pairs(about) do
					if words:find(" "..word, 1, true) then score[name] = math.min(score[name] or 9, 1.6) end
				end
			end
		end
		local found = {}
		for name in pairs(score) do
			if name:sub(1, 2) == "un" and word:sub(1, 2) ~= "un" then score[name] += 0.3 end -- the "turn it off" ones after the rest
			table.insert(found, name)
		end
		table.sort(found, function(a, b)
			if score[a] == score[b] then return a < b end
			return score[a] < score[b]
		end)
		return found
	end
	local function refresh()
		local text = input.Text
		chosen = false
		if text:find("\t") then -- Tab picks a suggestion, so never leave it in the text
			input.Text = (text:gsub("\t", ""))
			return
		end
		local word, rest = text:lower():match("^%s*[;/]?(%S*)(.*)$")
		matches, selected, shownFor = {}, 1, text
		if rest ~= "" then
			if commands[word] and labels[word].usage:find("<player", 1, true) then
				addPlayers(word, rest:match("^%s*(.-)%s*$"))
			elseif commands[word] then -- past the name: keep showing how that command is used
				matches[1] = {text=";"..labels[word].usage}
			elseif rest:find("%S") then -- a typo in the name, with more behind it: keep what's behind it
				local behind = text:match("^%s*[;/]?%S*(.*)$")
				for _, name in ipairs(similar(word, true)) do
					if #matches < 3 then table.insert(matches, {text=";"..labels[name].usage, fill=name..behind, guess=true}) end
				end
			end
		elseif word ~= "" then
			for pass = 1, 2 do -- names that start with it first, then names that contain it
				for _, name in ipairs(names) do
					local at = name:find(word, 1, true)
					if at and (at == 1) == (pass == 1) and #matches < MAX then
						table.insert(matches, {text=";"..labels[name].usage, fill=name.." "})
					end
				end
			end
			if #matches < MAX and (labels[word] or not commands[word]) then
				local shown = {}
				for _, match in ipairs(matches) do shown[match.fill] = true end
				for _, name in ipairs(similar(word)) do
					if #matches < MAX and not shown[name.." "] then
						table.insert(matches, {text=";"..labels[name].usage, fill=name.." ", guess=true})
					end
				end
			end
		end
		local height = #matches * HEIGHT
		local room = gui.AbsoluteSize.Y - bar.AbsolutePosition.Y - bar.AbsoluteSize.Y
		list.Size = UDim2.new(1,0,0,height)
		list.Position = room >= height + GAP and UDim2.new(0,0,1,GAP) or UDim2.new(0,0,0,-height-GAP) -- above if it won't fit
		list.Visible = #matches > 0
		paint()
	end
	local function accept(i)
		local match = matches[i]
		if not match then return end
		if match.fill then input.Text = match.fill end
		if not input:IsFocused() then input:CaptureFocus() end
		input.CursorPosition = #input.Text + 1
	end
	for i = 1, MAX do
		buttons[i] = make("TextButton", {Size=UDim2.new(1,0,0,HEIGHT), Position=UDim2.new(0,0,0,(i-1)*HEIGHT), BorderSizePixel=0,
			Text="", TextSize=14, TextXAlignment=Enum.TextXAlignment.Left, TextTruncate=Enum.TextTruncate.AtEnd,
			AutoButtonColor=false}, list)
		buttons[i].Activated:Connect(function() accept(i) end)
	end
	suggestKey = function(key)
		if key == K.Tab then
			accept(selected)
		elseif (key == K.Up or key == K.Down) and #matches > 0 then
			selected = (selected - 1 + (key == K.Down and 1 or -1)) % #matches + 1
			chosen = true
			paint()
		end
	end
	finishText = function(text)
		if text ~= shownFor then refresh() end
		local match = matches[selected]
		if not (match and match.fill) then return text end
		return (match.fill:gsub("%s+$", "")), match.guess and not chosen -- true: only a guess, so ask first
	end
	input:GetPropertyChangedSignal("Text"):Connect(refresh)
end)()

---------------- Input ----------------
local function run(text)
	local args = {}
	for word in text:gmatch("%S+") do table.insert(args, word) end
	if not args[1] then return end
	local name = table.remove(args, 1):lower():gsub("^[;/]", "")
	if not commands[name] then return notify("Unknown command: "..name) end
	if not (hum() and root()) then return notify("Character not ready") end
	local ok, problem = pcall(commands[name], table.unpack(args))
	if not ok then
		warn("[CommandBar] ;"..name..": "..tostring(problem))
		notify(";"..name.." failed - see F9")
	end
	return nil
end

-- Enter on a command that still needs something (a player, a name, a number) fills it in and waits for the rest
local waitsForMore
;(function()
	local function set(names)
		local t = {}
		for name in names:gmatch("%S+") do t[name] = true end
		return t
	end
	local needs = set("setwp wp delwp topos theme timer volume fpscap") -- nothing to do without it
	local values = set("speed jump hipheight gravity fov zoom time hslead hsoffset") -- typed in full without a number: the normal value
	waitsForMore = function(name, completed) -- completed: autocomplete finished the name for you
		if not labels[name] or name == "unlocate" or name == "spectate" or name == "stareat" then return false end -- alone: everyone, or the window
		return labels[name].usage:find("<player", 1, true) ~= nil or needs[name] or (completed and values[name]) or false
	end
end)()
input.FocusLost:Connect(function(enter)
	if not enter then return end -- stay open so the gear can be clicked
	local typed = (input.Text:match("^%s*[;/]?(%S*)") or ""):lower()
	local text, guess = finishText(input.Text)
	local alone = text:match("^%s*[;/]?(%S+)$")
	if guess then notify("Did you mean ;"..text.."? Press Enter again") end
	if guess or alone and waitsForMore(alone:lower(), typed ~= alone:lower()) then
		input.Text = alone and alone:lower().." " or text -- stay open: lists the players, or shows what to type
		task.defer(function()
			input:CaptureFocus()
			input.CursorPosition = #input.Text + 1
		end)
		return
	end
	input.Text, bar.Visible = "", settings.Visible -- with settings open, auto-hide closes it instead
	run(text)
end)

track(UIS.InputBegan:Connect(function(i, processed)
	if rebinding and i.UserInputType == Enum.UserInputType.Keyboard then
		local new = i.KeyCode
		if new == K.Backspace then
			if rebinding ~= "Open" then keys[rebinding] = NONE end
		else
			for action, key in pairs(keys) do -- swap if already used
				if key == new and (action ~= "Open" or keys[rebinding] ~= NONE) then
					keys[action] = keys[rebinding]
				elseif key == new then
					new = keys[rebinding] -- never leave Open unbound
				end
			end
			keys[rebinding] = new
		end
		rebinding = nil
		refreshKeys()
		return
	end
	-- the auto clicker's key: stops it no matter what, starts it only while its window is open and you aren't typing
	if i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode ~= NONE and i.KeyCode == keys["Auto clicker"]
		and fly.clickerKey and fly.clickerKey(isTyping()) then return end
	if input:IsFocused() and i.UserInputType == Enum.UserInputType.Keyboard then return suggestKey(i.KeyCode) end
	-- the lock key works even when the game also uses it (many use Shift to run), but never while typing
	if i.UserInputType == Enum.UserInputType.Keyboard and lock.lockPressed(i.KeyCode)
		and not isTyping() then
		lock.toggleCtrlLock()
		return
	end
	-- FTP works even when the game uses the key too (a "press F" prompt nearby used to swallow it), but never while typing
	if ftp and i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode == keys.FTP and keys.FTP ~= NONE
		and not isTyping() then
		if hum() and root() then task.spawn(ftpGo) end
		return
	end
	-- the stare key works even when the game uses it too (E often picks things up), but never while typing
	if i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode ~= NONE and i.KeyCode == keys["Stare at"] and fly.stareKey
		and not isTyping() then fly.stareKey() end
	if processed or isTyping() then return end
	if i.UserInputType == Enum.UserInputType.MouseButton1 then
		if clickTp and root() then
			local mouse = player:GetMouse()
			if mouse.Target then char():PivotTo(CFrame.new(mouse.Hit.Position + Vector3.new(0,3,0))) end
		end
		return
	end
	if i.UserInputType ~= Enum.UserInputType.Keyboard or i.KeyCode == NONE then return end
	if i.KeyCode == keys.Open then
		openBar()
		task.defer(function() input:CaptureFocus(); task.wait(); input.Text = "" end)
	elseif i.KeyCode == keys.Settings then
		if settings.Visible then settings.Visible = false else showTab("keys") end
	elseif not (hum() and root()) then
		return
	elseif sitState.active and i.KeyCode == keys.Unsit then
		unsit("Stopped sitting")
	elseif i.KeyCode == keys.Fly then
		setFly(not flying, "normal")
	elseif i.KeyCode == keys.SFly and fly.windowOpen then -- the SFly key only works while the fly window is open
		setFly(not (flying and fly.style == "superman"), "superman")
	elseif i.KeyCode == keys.Freecam and freecam.set then
		freecam.set(not freecam.on)
	elseif i.KeyCode == keys.Sit and hum() then
		if hum().Sit then commands.unsit() else commands.sit() end
	elseif i.KeyCode == keys.Noclip then
		setNoclip(not noclip)
		notify(noclip and "Noclip on" or "Noclip off")
	elseif i.KeyCode == keys.Sprint then
		change(hum(), "WalkSpeed", hum().WalkSpeed > 16 and 16 or 32)
	elseif i.KeyCode == keys.ClickTP then
		clickTp = not clickTp
		notify(clickTp and "Click TP on" or "Click TP off")
	elseif i.KeyCode == keys.Reset then
		commands.normal()
	end
	return nil
end))

---------------- Loops ----------------
track(RunService.Stepped:Connect(timed("Movement (cfspeed, noclip, fly, follow, floor)", function(_, dt)
	if cfSpeed > 0 and not flying and hum() and root() then
		local h, r = hum(), root()
		if h.Health > 0 and not h.Sit and not h.PlatformStand and not r.Anchored then
			r.CFrame += h.MoveDirection * cfSpeed * dt
		end
	end
	moveFloor()
	if antiFling then antiFlingStep(flying or sitState.active or os.clock() < fakeFlingUntil) end
	if noclip and char() then
		for _, part in ipairs(bodyParts(char())) do
			if part.CanCollide then
				clipped[part] = true
				part.CanCollide = false
			end
		end
	end
	if flying then flyStep(dt) end
	if following and hum() then
		local c = following.Character
		local t = c and c:FindFirstChild("HumanoidRootPart")
		if t then hum():MoveTo(t.Position) end
	end
end)))

track(player.CharacterAdded:Connect(function()
	endFlight()
	flying, spinner, following, clipped = false, nil, nil, {}
end))

---------------- Auto exec tab ----------------
-- What turns on by itself every time the script runs, including from your executor's auto execute folder
local runAuto
;(function()
	local list = {
		{"ESP", "esp"}, {"Hide everyone", "hide all"}, {"Infinite baseplate", "infbaseplate"}, {"Low graphics", "lowgfx"},
		{"Ctrl lock", "ctrllock"}, {"Shift lock", "shiftlock"}, {"FTP (F teleports to mouse)", "ftp"},
		{"Click TP", "clicktp"}, {"Noclip", "noclip"}, {"Full bright", "bright"}, {"No fog", "nofog"},
		{"AntiVCB", "antivcb"}, {"FPS window", "fps"}, {"Anti-AFK", "antiafk"}, {"Anti void", "antivoid"},
		{"Infinite jump", "infjump"}, {"MM2 ESP", "mm2esp"}, {"MM2 gun ESP", "mm2gun"},
	}
	local on, extra = {}, ""
	make("TextLabel", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10), BorderSizePixel=0, TextSize=13,
		TextWrapped=true, Text="Turned on every time the script runs. Gold = on. Click a star to keep it at the top."}, autoPage)
	local GOLD = Color3.fromRGB(255, 200, 50)
	local buttons, antiFlingRow, box = {}, nil, nil
	local favorites: any = {} -- [command] = true: its star is on, so its row is at the top
	local lines: any = {} -- every row that can be a favorite, in the usual order: {id, row, star, reset}
	local function light(control, lit) -- gold when it runs by itself, your menu theme when it doesn't
		control.BackgroundColor3, control.TextColor3 = lit and GOLD or bg, lit and BLACK or fg
	end
	local function arrange() -- favorites first, everything else below in the usual order
		local place = 1 -- the text at the top is line 1
		for pass = 1, 2 do
			for _, line in ipairs(lines) do
				local favorite = favorites[line.id] == true
				if favorite == (pass == 1) then
					place += 1
					for _, o in ipairs({line.row, line.star, line.reset}) do
						o.Position = UDim2.new(o.Position.X.Scale, o.Position.X.Offset, 0, 10 + (place - 1) * 42)
					end
					line.star.Text = favorite and "★" or "☆"
					line.star.BackgroundColor3, line.star.TextColor3 = bg, favorite and GOLD or fg
				end
			end
		end
	end
	local function addLine(id, control, reset) -- gives a row its Reset button and its star
		local line = {id = id, row = control, reset = addReset(control, reset)}
		line.star = make("TextButton", {Size=UDim2.new(0,34,0,34), Position=control.Position, Text="☆", TextSize=20}, control.Parent)
		line.star.Activated:Connect(function()
			favorites[id] = not favorites[id] or nil
			arrange()
		end)
		control.Position += UDim2.fromOffset(40, 0)
		control.Size -= UDim2.fromOffset(40, 0)
		table.insert(lines, line)
	end
	local function paint()
		for i, item in ipairs(list) do
			buttons[i].Text = item[1]..": "..(on[item[2]] and "On" or "Off")
			light(buttons[i], on[item[2]])
		end
		antiFlingRow.Text = "Anti-fling: "..options["Anti-fling"].get().." (same as Options)"
		light(antiFlingRow, options["Anti-fling"].get() == "On")
		light(box, box.Text:find("%S") ~= nil)
		arrange()
	end
	for i, item in ipairs(list) do
		buttons[i] = row(autoPage, i + 1, "")
		buttons[i].Activated:Connect(function()
			on[item[2]] = not on[item[2]] or nil
			paint()
		end)
		addLine(item[2], buttons[i], function()
			on[item[2]] = nil
			paint()
		end)
	end
	local n = #list + 2
	antiFlingRow = row(autoPage, n, "")
	antiFlingRow.Activated:Connect(function()
		local o = options["Anti-fling"]
		o.set(o.get() == "On" and "Off" or "On")
		paint()
	end)
	addLine("antifling", antiFlingRow, function()
		options["Anti-fling"].set(nil)
		paint()
	end)
	make("TextLabel", {Size=UDim2.new(1,-20,0,24), Position=UDim2.new(0,10,0,10+n*42), BorderSizePixel=0, TextSize=13,
		TextXAlignment=Enum.TextXAlignment.Left, Text="Also run these (split with ;)"}, autoPage)
	box = make("TextBox", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,36+n*42), Text="",
		PlaceholderText="speed 30; fov 90", PlaceholderColor3=GRAY, ClearTextOnFocus=false, ClipsDescendants=true,
		TextXAlignment=Enum.TextXAlignment.Left}, autoPage)
	box.FocusLost:Connect(function() extra = box.Text; paint() end)
	addReset(box, function() extra, box.Text = "", ""; paint() end)
	make("TextButton", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,80+n*42), Text="Turn all off"}, autoPage)
		.Activated:Connect(function()
			on, extra, box.Text = {}, "", ""
			paint()
		end)
	autoPage:GetPropertyChangedSignal("Visible"):Connect(paint) -- Anti-fling may have changed in Options
	options["Auto exec"] = { -- saved with the other options
		paint = paint, -- called after the menu is repainted, which would lose the gold
		get = function()
			local names = {}
			for cmd in pairs(on) do table.insert(names, cmd) end
			table.sort(names)
			local stars = {}
			for id in pairs(favorites) do table.insert(stars, id) end
			table.sort(stars)
			return {on = names, extra = extra, favorites = stars}
		end,
		set = function(value)
			if type(value) ~= "table" then return end
			on = {}
			for _, cmd in ipairs(type(value.on) == "table" and value.on or {}) do on[cmd] = true end
			favorites = {}
			for _, id in ipairs(type(value.favorites) == "table" and value.favorites or {}) do favorites[id] = true end
			extra = type(value.extra) == "string" and value.extra or ""
			box.Text = extra
			paint()
		end,
	}
	paint()
	runAuto = function()
		local wanted = {}
		for _, item in ipairs(list) do
			if on[item[2]] then table.insert(wanted, item[2]) end
		end
		for cmd in extra:gmatch("[^;\n]+") do
			if cmd:match("%S") then table.insert(wanted, cmd) end
		end
		if #wanted == 0 then return end
		for _ = 1, 200 do -- wait up to 20 seconds for your character
			if hum() and root() then break end
			task.wait(0.1)
		end
		quietNotify = true
		for _, cmd in ipairs(wanted) do run(cmd) end
		quietNotify = false
		notify("Auto exec: turned on "..#wanted..(#wanted == 1 and " thing" or " things"))
	end
end)()

---------------- Unload ----------------
-- Runs when this copy's gui is destroyed, which a newer copy does as it starts
gui.Destroying:Connect(function()
	for _, connection in ipairs(connections) do connection:Disconnect() end
	unsit()
	lock.setShiftLock(false)
	lock.resetBoundKey()
	lock.useLockKey(nil)
	lock.setCtrlLock(false)
	if flying then setFly(false) end
	setNoclip(false)
	setAntiFling(false)
	clearFloor()
	Hide.clear(true)
	Mute.clear()
	LowGfx.set(false)
	if terrainTool then terrainTool.unload() end -- puts the ground back
	unspin()
	clearFx()
	following, cfSpeed, clickTp, ftp = nil, 0, false, false
end)

task.spawn(function()
	loadSettings() -- use your saved settings on start
	print("[CommandBar] Loaded in "..guiHome..(guiHome == "PlayerGui" and " (CoreGui blocked)" or ""))
	Device.start() -- the opening screen, or which key opens the bar
	task.spawn(runAuto)
	autoSaveLoop()
end)
