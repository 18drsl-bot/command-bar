-- LocalScript: put in StarterPlayer > StarterPlayerScripts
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
local defaults = {Open=K.Semicolon, Fly=NONE, Noclip=NONE, Sprint=NONE, ClickTP=NONE, Settings=NONE, Reset=NONE, FTP=K.F, Unsit=K.Z}
local actions = {"Open","Fly","Noclip","Sprint","ClickTP","Settings","Reset","FTP","Unsit"}
local keys = table.clone(defaults)
local notifications, fg, bg, currentTab = true, WHITE, BLACK, "keys"
local rebinding
local flying, flySpeed, noclip, spinner, following, clickTp, savedPos = false, 50, false, nil, nil, false, nil
local clipped = {}
local cfSpeed = 0 -- extra studs/second (0 = off)

---------------- Unload the previous copy ----------------
local playerGui = player:WaitForChild("PlayerGui")
for _, old in ipairs(playerGui:GetChildren()) do
	if old:IsA("ScreenGui") and old.Name == "CommandBar" then old:Destroy() end -- triggers its unload (see bottom)
end
local connections = {}
local function track(connection) table.insert(connections, connection) end
track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function() -- the game can swap the camera while loading
	camera = workspace.CurrentCamera or camera
end))

---------------- UI ----------------
local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.DisplayOrder = "CommandBar", false, 1000
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local function make(class, props, parent)
	local o = Instance.new(class)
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

local settings = make("Frame", {Size=UDim2.new(0,460,0,320), Position=UDim2.new(0.5,-230,0.5,-160), Visible=false, Active=true}, gui)
local titleBar = make("TextLabel", {Size=UDim2.new(1,-30,0,30), Text="Settings", Active=true}, settings)
do -- drag the title bar to move the window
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
end
local close = make("TextButton", {Size=UDim2.new(0,30,0,30), Position=UDim2.new(1,-30,0,0), Text="X"}, settings)
local keyTab = make("TextButton", {Size=UDim2.new(1/4,0,0,30), Position=UDim2.new(0,0,0,30), Text="Keybinds"}, settings)
local cmdTab = make("TextButton", {Size=UDim2.new(1/4,0,0,30), Position=UDim2.new(1/4,0,0,30), Text="Commands"}, settings)
local optTab = make("TextButton", {Size=UDim2.new(1/4,0,0,30), Position=UDim2.new(2/4,0,0,30), Text="Options"}, settings)
local customTab = make("TextButton", {Size=UDim2.new(1/4,0,0,30), Position=UDim2.new(3/4,0,0,30), Text="Customize"}, settings)
local function page()
	return make("ScrollingFrame", {Size=UDim2.new(1,0,1,-60), Position=UDim2.new(0,0,0,60),
		AutomaticCanvasSize=Enum.AutomaticSize.Y, CanvasSize=UDim2.new(), ScrollBarThickness=4}, settings)
end
local keyPage, cmdPage, optPage, customPage, side = page(), page(), page(), page(), page()
side.Size = UDim2.new(0,130,1,-60)
cmdPage.Size, cmdPage.Position = UDim2.new(1,-130,1,-60), UDim2.new(0,130,0,60)
make("UIListLayout", {Padding=UDim.new(0,2), SortOrder=Enum.SortOrder.LayoutOrder}, side)
local section, pick = "Menus and players", nil
make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder}, cmdPage)

local refreshKeys
local function paintTabs()
	for id, t in pairs({keys={keyTab,keyPage}, cmds={cmdTab,cmdPage}, opts={optTab,optPage}, custom={customTab,customPage}}) do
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
close.Activated:Connect(function() settings.Visible = false end)
gear.Activated:Connect(function()
	if settings.Visible then settings.Visible = false else showTab("keys") end
end)

local keyButtons = {}
local function row(parent, i, text)
	return make("TextButton", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10+(i-1)*42), Text=text}, parent)
end
refreshKeys = function()
	for action, b in pairs(keyButtons) do b.Text = action.." key: "..(keys[action] == NONE and "None" or keys[action].Name) end
end
for i, action in ipairs(actions) do
	local b = row(keyPage, i, "")
	keyButtons[action] = b
	b.Activated:Connect(function()
		local cancel = rebinding == action -- clicking the same keybind again cancels
		rebinding = nil
		refreshKeys()
		if not cancel then
			rebinding = action
			b.Text = "Press a key... (click again to cancel)"
		end
	end)
end
row(keyPage, #actions + 1, "Reset all keybinds").Activated:Connect(function()
	keys, rebinding = table.clone(defaults), nil
	refreshKeys()
end)
refreshKeys()

local function notify(msg)
	if not notifications then return end
	status.Text, status.Visible = msg, true
	task.delay(3, function() if status.Text == msg then status.Visible = false end end)
end

---------------- Options ----------------
-- Click a row to step through its choices. The first choice is the default.
local options = {} -- every choice row by label, for auto-save
local function option(parent, i, label, choices, apply)
	local n = 1
	local b = row(parent, i, label..": "..tostring(choices[1]))
	local function set(value)
		n = value ~= nil and table.find(choices, value) or 1
		b.Text = label..": "..tostring(choices[n])
		apply(choices[n])
	end
	b.Activated:Connect(function() set(choices[n % #choices + 1]) end)
	options[label] = {get = function() return choices[n] end, set = set}
	return set
end

local look = {bg=BLACK, bg2=BLACK, text=WHITE, accent=WHITE, effect="None"} -- command bar colors
local swatches = make("Frame", {Size=UDim2.new(1,-20,0,138), Position=UDim2.new(0,10,0,10),
	BackgroundTransparency=1, BorderSizePixel=0}, customPage)
local function isMenu(o) -- the bar, its message box and the theme buttons have their own colors
	return not (o == bar or o:IsDescendantOf(bar) or o == status or o:IsDescendantOf(status) or o:IsDescendantOf(swatches))
end
local menuTheme = "Black"
local function paintMenu()
	fg, bg = WHITE, BLACK
	if menuTheme == "White" then fg, bg = BLACK, WHITE end
	if menuTheme == "Match bar" then fg, bg = look.text, look.bg end
	for _, o in ipairs(gui:GetDescendants()) do
		if isMenu(o) then
			if o:IsA("GuiObject") then
				o.BackgroundColor3, o.BorderColor3 = bg, fg
				if not o:IsA("Frame") and not o:IsA("ScrollingFrame") then o.TextColor3 = fg end
			elseif o:IsA("UIStroke") then
				o.Color = fg
			end
		end
	end
	paintTabs()
end
option(optPage, 1, "Menu theme", {"Black","White","Match bar"}, function(v) menuTheme = v; paintMenu() end)
option(optPage, 2, "Fly speed", {50,100,200,25}, function(v) flySpeed = v end)
option(optPage, 3, "Notifications", {"On","Off"}, function(v) notifications = v == "On" end)
option(optPage, 4, "Menu corners", {8,12,16,20,0,4}, function(v)
	for _, o in ipairs(gui:GetDescendants()) do
		if o:IsA("UICorner") and isMenu(o) then o.CornerRadius = UDim.new(0,v) end
	end
end)

---------------- Customize ----------------
local setTheme, openBar, loadSettings, autoSaveLoop
do
	local barY, barW, barH, openStyle, tween = 0.02, 420, 40, "None", nil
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

	local boxes = {}
	local function paintBar()
		local bg2 = look.bg2
		if look.effect == "Moving gradient" and bg2 == look.bg then bg2 = look.bg:Lerp(look.accent, 0.4) end
		bar.BackgroundColor3 = WHITE -- the gradient supplies the real color
		gradient.Color, gradient.Rotation = ColorSequence.new(look.bg, bg2), 0
		input.TextColor3, input.PlaceholderColor3 = look.text, look.text:Lerp(look.bg, 0.45)
		gear.TextColor3 = look.text
		barStroke.Color, gearStroke.Color, statusStroke.Color = look.accent, look.accent, look.accent
		barStroke.Transparency = 0
		status.BackgroundColor3, status.TextColor3 = look.bg, look.text
		for key, box in pairs(boxes) do box.Text = "#"..look[key]:ToHex():upper() end
		if menuTheme == "Match bar" then paintMenu() end
	end

	-- name, background, second background, text, outline, effect
	local themes = {
		{"Classic","000000","000000","FFFFFF","FFFFFF"}, {"Paper","FFFFFF","FFFFFF","000000","000000"},
		{"Stealth","1B1D21","101114","C9CDD3","3A3E45"}, {"Midnight","0B1030","1C2A66","DCE4FF","5B7CFF"},
		{"Ocean","00344D","006E8A","E0FBFF","35D6ED"}, {"Forest","10291A","23502F","E6F5E1","7CC36A"},
		{"Sunset","5A1846","B8432F","FFF0DC","FFB347"}, {"Candy","FFC2E2","C9E4FF","5A2450","FF5FB0"},
		{"Ice","E6F7FF","B5DFF5","12384D","5BB8E8"}, {"Gold","1A1405","4A3A0C","FFE9A8","D4AF37"},
		{"Crimson","240207","5E0A18","FFE1E4","FF2E4C"}, {"Hacker","000000","001A06","39FF6A","1FBF48"},
		{"Neon","0A0014","1A0033","7DFBFF","FF2BD6","Pulse"}, {"Galaxy","0D0626","4B1D7A","F0E4FF","A66BFF","Moving gradient"},
		{"Lava","2B0500","A32A00","FFF0D6","FF7A1A","Moving gradient"}, {"Rainbow","0E0E12","0E0E12","FFFFFF","FFFFFF","Rainbow outline"},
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

	local line = 3.5 -- rows start under the theme buttons
	local function nextLine() line = line + 1; return line end
	local function textRow(label, text, done)
		local y = 10 + (nextLine()-1)*42
		make("TextLabel", {Size=UDim2.new(0.5,-14,0,34), Position=UDim2.new(0,10,0,y), Text=label}, customPage)
		local box = make("TextBox", {Size=UDim2.new(0.5,-14,0,34), Position=UDim2.new(0.5,4,0,y), Text=text,
			ClearTextOnFocus=false, ClipsDescendants=true}, customPage)
		box.FocusLost:Connect(function() done(box.Text) end)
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
		boxes[key] = textRow(c[2], "", function(text)
			local ok, color = pcall(Color3.fromHex, (text:gsub("%s", "")))
			if ok and color then look[key] = color else notify("Use a hex color like #FF8800") end
			paintBar()
		end)
	end
	setEffect = choice("Effect", {"None","Rainbow outline","Rainbow text","Pulse","Moving gradient"}, function(v)
		look.effect = v
		paintBar()
	end)
	choice("Font", {"Code","Gotham","GothamBold","Arcade","SciFi","Fantasy","Cartoon","Bangers","FredokaOne","Michroma"}, function(v)
		input.Font, status.Font = Enum.Font[v], Enum.Font[v]
	end)
	choice("Text size", {16,20,24,12}, function(v) input.TextSize = v end)
	choice("Text align", {"Left","Center","Right"}, function(v) input.TextXAlignment = Enum.TextXAlignment[v] end)
	choice("See-through", {"0%","25%","50%","75%","100%"}, function(v)
		bar.BackgroundTransparency = tonumber(v:match("%d+")) / 100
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
	choice("Bar width", {420,560,300}, function(v) barW = v; place() end)
	choice("Bar height", {40,50,60,32}, function(v) barH = v; place() end)
	choice("Open animation", {"None","Slide","Grow"}, function(v) openStyle = v end)
	local hintBox = textRow("Hint text", hint, function(text) input.PlaceholderText = text end)
	row(customPage, nextLine(), "Reset customization").Activated:Connect(function()
		for _, set in ipairs(resets) do set(nil) end
		input.PlaceholderText, hintBox.Text = hint, hint
		setTheme("Classic")
	end)
	place()
	paintBar()

	-- Hide the bar when nothing has been typed for a while
	local hideAfter, lastActive = 5, os.clock()
	local function active() lastActive = os.clock() end
	option(optPage, 5, "Auto-hide bar", {"5 seconds","10 seconds","3 seconds","Off"}, function(v)
		hideAfter = tonumber(v:match("%d+")) -- nil when Off
		active()
	end)
	row(optPage, 6, "Reset options").Activated:Connect(function()
		for _, label in ipairs({"Menu theme","Fly speed","Notifications","Menu corners","Auto-hide bar"}) do options[label].set(nil) end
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
		for label, o in pairs(options) do
			local value = data.options and data.options[label]
			if value ~= nil then o.set(value) end
		end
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
	if type(writefile) == "function" and type(readfile) == "function" then
		local SAVE_FILE = "CommandBarSettings.json"
		loadSettings = function()
			local ok, json = pcall(readfile, SAVE_FILE) -- fails the first time, no file yet
			if ok and type(json) == "string" then applySettings(json) end
		end
		autoSaveLoop = function()
			local last, warned
			while gui.Parent do
				local json = snapshot()
				if json ~= last then
					local ok, err = pcall(writefile, SAVE_FILE, json)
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

	track(RunService.RenderStepped:Connect(function()
		if not bar.Visible then return end
		local t = os.clock()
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
		elseif look.effect == "Moving gradient" then
			gradient.Rotation = t*60%360
		end
	end))
end

---------------- Helpers ----------------
local function char() return player.Character end
local function hum() return char() and char():FindFirstChildOfClass("Humanoid") end
local function root() return char() and char():FindFirstChild("HumanoidRootPart") end

local function find(name)
	name = (name or ""):lower()
	if name == "" then return end
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and (p.Name:lower():sub(1,#name) == name or p.DisplayName:lower():sub(1,#name) == name) then
			return p
		end
	end
end

local function tpTo(p)
	local target = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if target and root() then
		char():PivotTo(target.CFrame * CFrame.new(0,0,3))
		return true
	end
end

local function setFly(on)
	flying = on
	if hum() then hum().PlatformStand = on end
end

local function setNoclip(on)
	noclip = on
	if not on then
		for part in pairs(clipped) do part.CanCollide = true end
		clipped = {}
	end
end

local function unspin()
	if spinner then spinner:Destroy(); spinner = nil end
end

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
-- While ;ftp is on, the FTP key (F by default) teleports you to your mouse
local ftp, unsit = false, nil
local function ftpGo()
	local h, r, mouse = hum(), root(), player:GetMouse()
	local part = mouse.Target
	if not (h and r and part) or h.Health <= 0 then return end
	if part.Transparency >= 1 and part.CanCollide then return end -- invisible walls
	local pos = mouse.Hit.Position
	if pos.Y < -100 then return end
	unsit()
	r.CFrame = CFrame.new(pos + Vector3.new(0,3,0))
end

---------------- Head sit ----------------
-- This is the HeadSit script itself, without its window
local HeadSit, sitState = {}, nil
function HeadSit.setStatus(msg) notify(msg) end
do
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

		for _, p in ipairs(Players:GetPlayers()) do
			if p.Name:lower() == lower or p.DisplayName:lower() == lower then return p end
		end
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Name:lower():sub(1, #lower) == lower
			or p.DisplayName:lower():sub(1, #lower) == lower then return p end
		end
		for _, p in ipairs(Players:GetPlayers()) do
			if p.Name:lower():find(lower, 1, true)
			or p.DisplayName:lower():find(lower, 1, true) then return p end
		end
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

		sitState.moveConn = RunService.Heartbeat:Connect(function()
			if not sitState.active then return end
			if not sitState.autoStop.move then return end
			if not hum.Parent then return end
			if hum.MoveDirection.Magnitude > 0.1 then
				HeadSit.setStatus("Auto-stop: moved.")
				HeadSit.stop()
			end
		end)
	end

	-- Start / Stop

	local function startHiddenPath(target)
		local myRoot = getRoot(player.Character)
		local targetHead = getHead(target.Character)
		if not myRoot or not targetHead then return false end

		sitState.conn = RunService.PreSimulation:Connect(function()
			if not sitState.active or sitState.respawning then return end
			local mr = getRoot(player.Character)
			local th = getHead(target.Character)
			if not mr then
				HeadSit.stop()
				return
			end
			if not th then return end   -- target respawning; we re-sit when they're back

			if sethiddenproperty then
				pcall(sethiddenproperty, mr, "PhysicsRepRootPart", th)
			end

			mr.CFrame = th.CFrame * HeadSit.place(th)
			mr.AssemblyLinearVelocity = Vector3.zero
			mr.AssemblyAngularVelocity = Vector3.zero

			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum then
				if hum.Sit ~= true then hum.Sit = true end
				if hum.AutoRotate ~= false then hum.AutoRotate = false end
				if hum.PlatformStand ~= false then hum.PlatformStand = false end
			end
		end)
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

		local usedHidden = false
		if sethiddenproperty then
			usedHidden = startHiddenPath(target)
		end
		if not usedHidden then
			attachFallback(myRoot, getHead(target.Character))
		end

		HeadSit.setStatus(
			"Sitting on " .. target.Name .. (usedHidden and "  [rep]" or "  [align]"),
			Color3.fromRGB(0, 255, 180)
		)
		return true
	end

	function HeadSit.stop()
		if not sitState.active then return end
		sitState.active = false

		if sitState.conn      then pcall(function() sitState.conn:Disconnect()      end) sitState.conn = nil      end
		if sitState.charConn  then pcall(function() sitState.charConn:Disconnect()  end) sitState.charConn = nil  end
		if sitState.stateConn then pcall(function() sitState.stateConn:Disconnect() end) sitState.stateConn = nil end
		if sitState.moveConn  then pcall(function() sitState.moveConn:Disconnect()  end) sitState.moveConn = nil  end
		if sitState.targetConn then pcall(function() sitState.targetConn:Disconnect() end) sitState.targetConn = nil end

		detachPhysics()

		if sethiddenproperty then
			local root = getRoot(player.Character)
			if root then
				pcall(sethiddenproperty, root, "PhysicsRepRootPart", nil)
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
			end
			HeadSit.setStatus("Re-applied to " .. sitState.target.Name,
				Color3.fromRGB(0, 255, 180))
		else
			HeadSit.setStatus("Not sitting on anyone.")
		end
	end

	-- Watch the target (or a given player) through the camera; false puts it back on you
	function HeadSit.spectate(on, who)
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
		if #list == 0 then HeadSit.setStatus("No other players.") return end
		local idx = 0
		for i, p in ipairs(list) do if p == sitState.target then idx = i break end end
		local nextIdx = ((idx - 1 + step) % #list) + 1
		if idx == 0 then nextIdx = step > 0 and 1 or #list end
		HeadSit.start(list[nextIdx].Name)
	end
end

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
end
track(RunService.Stepped:Connect(function()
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
end))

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
do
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
end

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
add("cfspeed", "cfspeed <n> - CFrame speed", function(a)
	cfSpeed = math.max(num(a,50), 0)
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
add("fly", "fly <speed> - start flying", function(a) flySpeed = num(a,flySpeed); setFly(true) end)
add("unfly", "unfly - stop flying", function() setFly(false) end)
add("noclip", "noclip - walk through walls", function() setNoclip(true) end)
add("clip", "clip - collide again", function() setNoclip(false) end)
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
	local h = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
	if h then camera.CameraSubject = h else notify("Player not found") end
end)
add("unview", "unview - camera back to you", function() camera.CameraSubject = hum() end)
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
end)
add("hsauto", "hsauto - stop on jump/move (on/off)", function()
	local on = not sitState.autoStop.move
	sitState.autoStop.move, sitState.autoStop.jump = on, on
	notify(on and "Jumping or moving stops sitting" or "Only ;uhs or the Unsit key stops sitting")
end)
add("hsoffset", "hsoffset <x> <y> <z> - adjust the spot", function(x, y, z)
	if not x then setSitOffset(); return notify("Offset reset") end
	setSitOffset({num(x,0), num(y,0), num(z,0)})
	notify("Offset: "..table.concat(sitXYZ, ", "))
end)
add("coords", "coords - show position", function() notify(tostring(root().Position)) end)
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

-- More commands
local StarterGui = game:GetService("StarterGui")
add("sprint", "sprint - speed 32", function() change(hum(), "WalkSpeed", 32) end)
add("walk", "walk - speed 16", function() change(hum(), "WalkSpeed", 16) end)
add("moon", "moon - low gravity", function() change(workspace, "Gravity", 30) end)
add("normal", "normal - reset movement and camera", function()
	change(hum(), "WalkSpeed", 16); setJump(50)
	change(workspace, "Gravity", 196.2); change(camera, "FieldOfView", 70)
	camera.CameraSubject = hum()
	following, cfSpeed = nil, 0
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
add("dark", "dark - dim lighting", function() change(Lighting, "Brightness", 0) end)
add("firstperson", "firstperson - lock first person", function() change(player, "CameraMode", Enum.CameraMode.LockFirstPerson) end)
add("thirdperson", "thirdperson - normal camera", function() change(player, "CameraMode", Enum.CameraMode.Classic) end)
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
		local ok, played = pcall(function() return hum():PlayEmote(e) end)
		if not (ok and played) then notify("Emote needs an R15 avatar") end
	end)
end

---------------- Resets ----------------
-- One per tab on the left. Each puts back what that tab's commands can change.
local function cameraBack()
	sitState.spectating = false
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
	end,
	["Camera and screen"] = function()
		undo(camera, "FieldOfView")
		undo(player, "CameraMaxZoomDistance", "CameraMode")
		cameraBack()
		if uiHidden then commands.showui() end
	end,
	["World"] = function() undo(Lighting, "ClockTime", "Brightness", "GlobalShadows", "FogEnd") end,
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
group = "Menus and players"
add("resetall", "resetall - undo every tab on the left", resetAll)

---------------- Sections ----------------
for title, names in pairs({
	["Menus and players"] = "help settings customize theme tp view unview follow unfollow age id dist players count ping coords rejoin",
	["Movement"] = "speed cfspeed uncfspeed jump hipheight gravity fly unfly noclip clip sit leap freeze unfreeze spin unspin stun unstun sprint walk moon normal reset",
	["Teleport"] = "savepos loadpos clicktp unclicktp ftp unftp",
	["Head sit"] = "headsit hs unheadsit uhs rehs hsnext hsprev hsview hsauto hsoffset",
	["Camera and screen"] = "fov zoom firstperson thirdperson hideui showui",
	["World"] = "time day night bright dark fog nofog",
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
for _, title in ipairs({"Menus and players","Movement","Teleport","Head sit","Camera and screen","World",
	"Effects","Colors","Materials","Quick values","Emotes"}) do
	local b = make("TextButton", {Size=UDim2.new(1,-6,0,30), Text=title, TextSize=13, TextWrapped=true}, side)
	sectionButtons[title] = b
	b.Activated:Connect(function() pick(title) end)
end
make("TextButton", {Size=UDim2.new(1,-6,0,30), LayoutOrder=1, Text="Reset everything", TextSize=13, TextWrapped=true}, side)
	.Activated:Connect(resetAll)
side.Visible = false
pick(section)

---------------- Suggestions ----------------
-- A list under the bar with the commands that match what you are typing
local suggestKey -- handles Tab and the arrow keys while typing
do
	local MAX, HEIGHT, GAP = 6, 24, 6
	local names = {}
	for name in pairs(commands) do table.insert(names, name) end
	table.sort(names)
	local list = make("Frame", {Visible=false}, bar) -- inside the bar, so it moves and hides with it
	local listStroke = list:FindFirstChildOfClass("UIStroke")
	local buttons, matches, selected, typingArgs = {}, {}, 1, false

	local function paint()
		list.BackgroundColor3, listStroke.Color = look.bg, look.accent
		for i, b in ipairs(buttons) do
			local name, on = matches[i], i == selected
			b.Visible = name ~= nil
			if name then
				b.Text = "  ;"..labels[name].usage
				b.BackgroundColor3, b.TextColor3 = on and look.text or look.bg, on and look.bg or look.text
			end
		end
	end
	local function refresh()
		local text = input.Text
		if text:find("\t") then -- Tab picks a suggestion, so never leave it in the text
			input.Text = (text:gsub("\t", ""))
			return
		end
		local word, rest = text:lower():match("^%s*[;/]?(%S*)(.*)$")
		matches, selected, typingArgs = {}, 1, rest ~= ""
		if typingArgs then -- past the name: keep showing how that command is used
			if commands[word] then matches[1] = word end
		elseif word ~= "" then
			for pass = 1, 2 do -- names that start with it first, then names that contain it
				for _, name in ipairs(names) do
					local at = name:find(word, 1, true)
					if at and (at == 1) == (pass == 1) and #matches < MAX then table.insert(matches, name) end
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
		local name = matches[i]
		if not name then return end
		if not typingArgs then input.Text = name.." " end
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
			paint()
		end
	end
	input:GetPropertyChangedSignal("Text"):Connect(refresh)
end

---------------- Input ----------------
local function run(text)
	local args = {}
	for word in text:gmatch("%S+") do table.insert(args, word) end
	if not args[1] then return end
	local name = table.remove(args, 1):lower():gsub("^[;/]", "")
	if not commands[name] then return notify("Unknown command: "..name) end
	if not (hum() and root()) then return notify("Character not ready") end
	commands[name](table.unpack(args))
end

input.FocusLost:Connect(function(enter)
	if not enter then return end -- stay open so the gear can be clicked
	local text = input.Text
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
	if input:IsFocused() and i.UserInputType == Enum.UserInputType.Keyboard then return suggestKey(i.KeyCode) end
	if processed then return end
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
	elseif ftp and i.KeyCode == keys.FTP then
		ftpGo()
	elseif sitState.active and i.KeyCode == keys.Unsit then
		unsit("Stopped sitting")
	elseif i.KeyCode == keys.Fly then
		setFly(not flying)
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
end))

---------------- Loops ----------------
track(RunService.Stepped:Connect(function(_, dt)
	if cfSpeed > 0 and not flying and hum() and root() then
		local h, r = hum(), root()
		if h.Health > 0 and not h.Sit and not h.PlatformStand and not r.Anchored then
			r.CFrame += h.MoveDirection * cfSpeed * dt
		end
	end
	if noclip and char() then
		for _, part in ipairs(char():GetDescendants()) do
			if part:IsA("BasePart") and part.CanCollide then
				clipped[part] = true
				part.CanCollide = false
			end
		end
	end
	if flying and root() then
		local dir = Vector3.zero
		if not UIS:GetFocusedTextBox() then
			local cf = camera.CFrame
			local function down(k) return UIS:IsKeyDown(Enum.KeyCode[k]) and 1 or 0 end
			dir = cf.LookVector * (down("W") - down("S")) + cf.RightVector * (down("D") - down("A"))
				+ Vector3.yAxis * (down("Space") - down("LeftControl"))
		end
		root().AssemblyLinearVelocity = dir.Magnitude > 0 and dir.Unit * flySpeed or Vector3.zero
		root().AssemblyAngularVelocity = Vector3.zero
	end
	if following and hum() then
		local c = following.Character
		local t = c and c:FindFirstChild("HumanoidRootPart")
		if t then hum():MoveTo(t.Position) end
	end
end))

track(player.CharacterAdded:Connect(function()
	flying, spinner, following, clipped = false, nil, nil, {}
end))

---------------- Unload ----------------
-- Runs when this copy's gui is destroyed, which a newer copy does as it starts
gui.Destroying:Connect(function()
	for _, connection in ipairs(connections) do connection:Disconnect() end
	unsit()
	if flying then setFly(false) end
	setNoclip(false)
	unspin()
	clearFx()
	following, cfSpeed, clickTp, ftp = nil, 0, false, false
end)

task.spawn(function()
	loadSettings() -- use your saved settings on start
	notify("Command bar loaded - press "..keys.Open.Name)
	autoSaveLoop()
end)
