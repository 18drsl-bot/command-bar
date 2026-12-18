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
local defaults = {Open=K.Semicolon, Fly=NONE, Noclip=NONE, Sprint=NONE, ClickTP=NONE, Settings=NONE, Reset=NONE, FTP=K.F, Unsit=K.Z, SFly=NONE, CtrlLock=K.LeftControl, ShiftLock=K.LeftShift}
local actions = {"Open","Fly","Noclip","Sprint","ClickTP","Settings","Reset","FTP","Unsit","SFly","CtrlLock","ShiftLock"}
local keys = table.clone(defaults)
local notifications, fg, bg, currentTab = true, WHITE, BLACK, "keys"
local rebinding
local flying, flySpeed, noclip, spinner, following, clickTp, savedPos = false, 50, false, nil, nil, false, nil
local clipped = {}
local cfSpeed = 0 -- extra studs/second (0 = off)

---------------- Unload the previous copy ----------------
local playerGui = player:WaitForChild("PlayerGui")
local coreGui = game:GetService("CoreGui")
for _, place in ipairs({coreGui, playerGui}) do
	pcall(function() -- only an executor may look inside CoreGui
		for _, old in ipairs(place:GetChildren()) do
			if old:IsA("ScreenGui") and old.Name == "CommandBar" then old:Destroy() end -- triggers its unload (see bottom)
		end
	end)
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
if not pcall(function() gui.Parent = coreGui end) then gui.Parent = playerGui end -- no access to CoreGui: the normal place
local typing -- the text box you are typing in; Roblox doesn't always report the ones in CoreGui
gui.DescendantAdded:Connect(function(o)
	if not o:IsA("TextBox") then return end
	o.Focused:Connect(function() typing = o end)
	o.FocusLost:Connect(function() if typing == o then typing = nil end end)
end)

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
local keyTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(0,0,0,30), Text="Keybinds", TextSize=12}, settings)
local cmdTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(1/6,0,0,30), Text="Commands", TextSize=12}, settings)
local optTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(2/6,0,0,30), Text="Options", TextSize=12}, settings)
local customTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(3/6,0,0,30), Text="Customize", TextSize=12}, settings)
local terrainTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(4/6,0,0,30), Text="Baseplate", TextSize=12}, settings)
local autoTab = make("TextButton", {Size=UDim2.new(1/6,0,0,30), Position=UDim2.new(5/6,0,0,30), Text="Auto exec", TextSize=12}, settings)
local function page()
	return make("ScrollingFrame", {Size=UDim2.new(1,0,1,-60), Position=UDim2.new(0,0,0,60),
		AutomaticCanvasSize=Enum.AutomaticSize.Y, CanvasSize=UDim2.new(), ScrollBarThickness=4}, settings)
end
local keyPage, cmdPage, optPage, customPage, terrainPage, autoPage, side = page(), page(), page(), page(), page(), page(), page()
local openTerrain -- builds the Baseplate tab the first time you open it
local terrainTool, terrainSaved, terrainLoading
side.Size = UDim2.new(0,130,1,-60)
cmdPage.Size, cmdPage.Position = UDim2.new(1,-130,1,-60), UDim2.new(0,130,0,60)
make("UIListLayout", {Padding=UDim.new(0,2), SortOrder=Enum.SortOrder.LayoutOrder}, side)
local section, pick = "Menus and players", nil
make("UIListLayout", {SortOrder=Enum.SortOrder.LayoutOrder}, cmdPage)

local refreshKeys
local function paintTabs()
	for id, t in pairs({keys={keyTab,keyPage}, cmds={cmdTab,cmdPage}, opts={optTab,optPage}, custom={customTab,customPage}, terrain={terrainTab,terrainPage}, auto={autoTab,autoPage}}) do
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
local function isMenu(o) -- the bar, its message box, the theme buttons and the Baseplate tab have their own colors
	return not (o == bar or o:IsDescendantOf(bar) or o == status or o:IsDescendantOf(status) or o:IsDescendantOf(swatches)
		or o:IsDescendantOf(terrainPage))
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
		if terrainTool then terrainTool.repaint() end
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
	row(optPage, 13, "Reset options").Activated:Connect(function()
		for _, label in ipairs({"Menu theme","Fly speed","Notifications","Menu corners","Auto-hide bar","Anti-fling","ESP chams","ESP outline","ESP names","ESP health","ESP transparent","ESP team colors"}) do options[label].set(nil) end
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
end

local flyNoclip = false -- noclip was turned on by ;sfly, so it goes off with it
local function setNoclip(on)
	noclip, flyNoclip = on, false
	if not on then
		for part in pairs(clipped) do part.CanCollide = true end
		clipped = {}
	end
end

-- ;fly keeps you upright; ;sfly ("superman") lies flat, passes through walls and boosts while you hold left click
local fly = {style = "normal"} -- plus the parts of the current flight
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
			for _, track in ipairs(h:GetPlayingAnimationTracks()) do track:Stop() end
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
	local ok, track = pcall(function() return hum():LoadAnimation(fly.animation) end)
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
	if not (typing or UIS:GetFocusedTextBox()) then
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
		local boost = superman and UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) and 1.5 or 1
		want = dir.Unit * math.min(dir.Magnitude, 1) * flySpeed * boost
	elseif superman then
		want = Vector3.yAxis * (math.sin(os.clock()) * 0.5) -- hovers gently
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
end

local function unspin()
	if spinner then spinner:Destroy(); spinner = nil end
end

---------------- Anti-fling ----------------
-- Other players can't push you, and if something still launches you it puts you back
local antiFling, ghosted, safeSpot, nextTidy = false, {}, nil, 0 -- ghosted: their parts that had collision on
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
			for _, part in ipairs(p.Character:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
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
	local state = {
		material = Enum.Material.Grass,
		label = "Grass",
		range = DEFAULT_RANGE,
		active = false,        -- true while ground is being generated
		cleared = false,       -- true after switching OFF
		decor = false,          -- optional fine grass pieces (off by default)
		drop = 2.2,            -- default drop in studs; editable in GUI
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
		local o = Instance.new(class)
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
	local W   = 460
	local P   = 10
	local TH  = isTouch and 42 or 36
	local TW  = W - P * 2
	local HIT = isTouch and 34 or 22
	local KS  = isTouch and 24 or 16
	local BH  = isTouch and 38 or 28
	local GAP = isTouch and 6 or 5
	local AH  = isTouch and 40 or 32
	local FS  = isTouch and 12 or 11
	local CB  = isTouch and 32 or 24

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

	-- Tall invisible hit area so a finger can grab the slider easily
	local sliderHit = make("Frame", {
		Size = UDim2.new(0, TW, 0, HIT),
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

	local BW = (TW - 6) / 2
	local matBtns = {}
	for i, m in ipairs(MATS) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local b = make("TextButton", {
			Size = UDim2.new(0, BW, 0, BH),
			Position = UDim2.new(0, P + col * (BW + 6), 0, BY + row * (BH + GAP)),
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
		Size = UDim2.new(0, BW, 0, AH),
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
		Size = UDim2.new(0, BW, 0, AH),
		Position = UDim2.new(0, P + BW + 6, 0, applyY),
		BackgroundColor3 = C.btn,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = C.text,
		Font = Enum.Font.Gotham,
		TextSize = FS,
	}, terrainPage)
	round(decorBtn, 7)
	outline(decorBtn, C.border)

	-- Drop label stays outside the numeric input box.
	local dropPanel = make("Frame", {
	    Size = UDim2.new(0, BW, 0, AH),
	    Position = UDim2.new(0, P, 0, row2Y),
	    BackgroundColor3 = C.btn, BorderSizePixel = 0,
	}, terrainPage)
	round(dropPanel, 7)
	outline(dropPanel, C.border)
	make("TextLabel", {
	    Size = UDim2.new(0.46, -4, 1, 0),
	    Position = UDim2.fromOffset(6, 0),
	    BackgroundTransparency = 1,
	    Text = "Drop", TextColor3 = C.text,
	    Font = Enum.Font.Gotham, TextSize = FS,
	    TextXAlignment = Enum.TextXAlignment.Left,
	}, dropPanel)
	local dropBox = make("TextBox", {
	    Size = UDim2.new(0.54, -8, 1, -8),
	    Position = UDim2.new(0.46, 2, 0, 4),
	    BackgroundColor3 = C.track, BorderSizePixel = 0,
	    Text = tostring(state.drop), TextColor3 = C.text,
	    Font = Enum.Font.GothamBold, TextSize = FS + 1,
	    ClearTextOnFocus = false, MultiLine = false,
	    TextEditable = true, TextXAlignment = Enum.TextXAlignment.Left,
	}, dropPanel)
	round(dropBox, 5)

	local chopBtn = make("TextButton", {
		Size = UDim2.new(0, BW, 0, AH),
		Position = UDim2.new(0, P + BW + 6, 0, row2Y),
		BackgroundColor3 = C.btn,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = C.text,
		Font = Enum.Font.Gotham,
		TextSize = FS,
	}, terrainPage)
	round(chopBtn, 7)
	outline(chopBtn, C.border)

	local statusLbl = make("TextLabel", {
		Size = UDim2.new(0, TW - 90, 0, 32),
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
	 local speedBtn = tool(colorScroll,"Rainbow: 8s/cycle",UDim2.new(.5,3,0,504),UDim2.new(.5,-P-3,0,30))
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
	  if state.material == Enum.Material.Grass then setStatus("Grass always uses its own color", C.sub) return end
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
	 track(RunService.Heartbeat:Connect(function(dt)
	  if not rainbow or not state.active or state.material == nil or (target()=="Grass" and state.material~=Enum.Material.Grass) then return end
	  phase=(phase+dt/speeds[speedIndex])%1
	  elapsed=elapsed+dt
	  if elapsed<0.1 then return end
	  elapsed=0
	  local color=Color3.fromHSV(phase,0.85,1)
	  applyPickerColor(color)
	  if colorPage.Visible then sync(color) end
	 end))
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
		return (s.X > 100 and s.Z > 100) or nameLooksLikeFloor(p.Name)
	end

	-- Always move from the saved original transform, never from the last drop.
	local function applyPlateDrop(p)
	    if not p.Parent or not p.Anchored then return end
	    if originalPlateCFrames[p] == nil then
	        originalPlateCFrames[p] = p.CFrame
	    end
	    local target = originalPlateCFrames[p] - Vector3.new(0, state.drop, 0)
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

	local function scan()
		for _, d in ipairs(workspace:GetDescendants()) do
			if isBaseplate(d) then
	            plates[d] = true
	            if originalPlateColors[d] == nil then originalPlateColors[d] = d.Color end
	        end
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
	        state.floorY = original.Position.Y + halfHeight - state.drop
	        state.topY = state.floorY
		else
			state.floorY = -state.drop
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
			state.topY = floor.top()
			dirty, planTimer = true, 1 -- for the blades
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
		floor.off() -- Refresh puts the grass floor at your feet again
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
	track(RunService.Heartbeat:Connect(function(dt)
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
	end))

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
	track(decorBtn.Activated:Connect(function()
		state.decor = not state.decor
		refreshDecorText()
		if state.active then
			dirty = true
			planTimer = 1   -- add or remove the grass pieces right away
		end
	end))

	-- Drop: move the floor immediately; rebuild terrain after typing settles.
	local filteringDrop = false
	local dropRevision = 0
	local function updateDrop(value)
	    value = math.clamp(value, 0, MAX_DROP)
	    if value == state.drop then return end
	    state.drop = value
	    if usesFloor() then return end -- the grass floor has no drop; used when you switch material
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

	-- Chop: how bumpy the grass is
	local function refreshChopText()
		chopBtn.Text = "Chop: " .. CHOPS[state.chopIdx].name
	end
	refreshChopText()
	track(chopBtn.Activated:Connect(function()
		local wasFloor = usesFloor()
		state.chopIdx = state.chopIdx % #CHOPS + 1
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
	end))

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

	track(workspace.DescendantAdded:Connect(function(d)
		if not d:IsA("BasePart") then return end
		local s = d.Size
		if not (s.X > 100 or s.Z > 100 or nameLooksLikeFloor(d.Name)) then return end
		task.delay(0.3, function()
			if unloaded or plates[d] or not d.Parent then return end
			if not isBaseplate(d) then return end
			plates[d] = true
	        if originalPlateColors[d] == nil then originalPlateColors[d] = d.Color end
			if state.cleared or not state.active or usesFloor() then return end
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
	end))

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

---------------- Hide players ----------------
-- Makes people vanish from your screen only: body, name, effects and sounds, and you walk through them
local Esp, Hide, LowGfx = {on = false}, {}, {on = false}
do
	local hidden = {} -- [UserId] = true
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
	end
	Hide.isHidden = function(p) return hidden[p.UserId] == true end
	Hide.set = function(p, on)
		hidden[p.UserId] = on or nil
		if not on and p.Character then show(p.Character) end -- hiding happens in the loop below
	end
	Hide.clear = function()
		for _, p in ipairs(Players:GetPlayers()) do
			if hidden[p.UserId] then Hide.set(p, false) end
		end
		hidden = {}
	end
	-- Every frame, so new parts (respawns, tools, hats) vanish too, and the game can't turn collision back on
	track(RunService.Stepped:Connect(function()
		if not next(hidden) then return end
		for _, p in ipairs(Players:GetPlayers()) do
			if hidden[p.UserId] and p ~= player and p.Character then
				for _, o in ipairs(p.Character:GetDescendants()) do
					if not saved[o] then
						hideObject(o)
					elseif o:IsA("BasePart") and o.CanCollide then
						o.CanCollide = false
					end
				end
			end
		end
	end))
end

---------------- ESP ----------------
-- Everyone else, through walls: chams (color), outline, name and distance, health. Only you see it.
do
	local look = {chams = true, outline = true, names = true, health = true, transparent = false, team = true}
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.ResetOnSpawn = "CommandBarESP", false
	if not pcall(function() screen.Parent = coreGui end) then screen.Parent = playerGui end
	gui.Destroying:Connect(function() screen:Destroy() end)
	local marks = {} -- [player] = what was made for them
	local RED, GREEN = Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 220, 90)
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
			if p.Parent ~= Players or not Esp.on or Hide.isHidden(p) then remove(p) end
		end
		if not Esp.on then return end
		local me = root()
		for _, p in ipairs(Players:GetPlayers()) do
			local character = p.Character
			local h = character and character:FindFirstChildOfClass("Humanoid")
			local part = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
			if p == player or not (h and part) or Hide.isHidden(p) then
				remove(p)
			else
				local m = marks[p]
				if not m or m.character ~= character then m = build(p, character) end
				local color = look.team and p.Team and p.TeamColor.Color or RED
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
	track(RunService.Heartbeat:Connect(function(dt)
		elapsed = elapsed + dt
		if elapsed < 0.1 then return end
		elapsed = 0
		update()
	end))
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
end

---------------- Low graphics ----------------
-- Plain materials, no shadows, textures or effects, for more FPS. Everything goes back with ;unlowgfx.
do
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
		for _, place in ipairs({workspace, Lighting}) do
			table.insert(conns, place.DescendantAdded:Connect(function(o) if LowGfx.on then lower(o) end end))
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
end

---------------- Ctrl lock and shift lock ----------------
-- The same lock, switched by Ctrl (;ctrllock) or Shift (;shiftlock): the mouse stays in the middle, you face where the camera looks,
-- and the camera sits over your right shoulder
local CTRL_OFFSET, CTRL_ICON = Vector3.new(1.75, 0, 0), "rbxasset://textures/MouseLockedCursor.png"
local ctrlLock, ctrlSaved = false, nil -- ctrlSaved: what was there before, to put back
local lockKey = nil -- "CtrlLock" or "ShiftLock": the key that switches the lock; none until ;ctrllock or ;shiftlock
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
	if lockKey == "CtrlLock" and flying then return false end -- flying uses Left Ctrl to go down
	return key == k or (k == K.LeftShift and key == K.RightShift) -- either Shift, like Roblox's
end
local function ctrlStep()
	-- the mouse is free while you use the command bar or settings
	local free = settings.Visible or bar.Visible or typing ~= nil or UIS:GetFocusedTextBox() ~= nil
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
		RunService:BindToRenderStep("CommandBarCtrlLock", Enum.RenderPriority.Camera.Value + 1, ctrlStep) -- right after the camera moves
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
add("ctrllock", "ctrllock - turn on, then Ctrl switches it", function() lockOn("CtrlLock", "Ctrl lock") end)
add("unctrllock", "unctrllock - off, Ctrl does nothing", function() lockOff("Ctrl lock") end)
add("shiftlock", "shiftlock - turn on, then Shift switches it", function() lockOn("ShiftLock", "Shift lock") end)
add("unshiftlock", "unshiftlock - off, Shift does nothing", function() lockOff("Shift lock") end)
add("esp", "esp - see everyone through walls", function() Esp.set(true); notify("ESP on") end)
add("unesp", "unesp - turn ESP off", function() Esp.set(false); notify("ESP off") end)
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
		notify((on and "Hidden: " or "Shown: ")..p.Name)
	end
end
add("hide", "hide <player/all> - make them vanish (you only)", hideCommand(true))
add("unhide", "unhide <player/all> - show them again", hideCommand(false))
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
		local send = request or http_request or (syn and syn.request) -- whichever your executor has
		if send then
			ok, body = pcall(function() return send({Url = url, Method = "GET"}).Body end)
			if ok and type(body) == "string" then return body end
		end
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
		notify("Server hopping...")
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
		useLockKey(nil)
		setCtrlLock(false)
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
group = "Menus and players"
add("resetall", "resetall - undo every tab on the left", resetAll)

---------------- Sections ----------------
for title, names in pairs({
	["Menus and players"] = "help settings customize theme tp view unview follow unfollow age id dist players count ping coords rejoin serverhop hop autoexec",
	["ESP"] = "esp unesp chams unchams espoutline unespoutline espnames unespnames esphealth unesphealth esptransparent unesptransparent hide unhide",
	["Movement"] = "speed cfspeed uncfspeed jump hipheight gravity fly unfly sfly unsfly noclip clip antifling unantifling sit leap freeze unfreeze spin unspin stun unstun sprint walk moon normal reset",
	["Teleport"] = "savepos loadpos clicktp unclicktp ftp unftp",
	["Head sit"] = "headsit hs unheadsit uhs rehs hsnext hsprev hsview hsauto hsoffset",
	["Camera and screen"] = "ctrllock unctrllock shiftlock unshiftlock fov zoom firstperson thirdperson hideui showui",
	["World"] = "infbaseplate uninfbaseplate simplegrass unsimplegrass baseplate unbaseplate lowgfx unlowgfx time day night bright dark fog nofog",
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
	local b = make("TextButton", {Size=UDim2.new(1,-6,0,30), Text=title, TextSize=13, TextWrapped=true}, side)
	sectionButtons[title] = b
	b.Activated:Connect(function() pick(title) end)
end
make("TextButton", {Size=UDim2.new(1,-6,0,30), LayoutOrder=1, Text="Reset everything", TextSize=13, TextWrapped=true}, side)
	.Activated:Connect(resetAll)
side.Visible = false
pick(section)

---------------- Suggestions ----------------
-- A list under the bar with the commands, then the players, that match what you are typing
local suggestKey -- handles Tab and the arrow keys while typing
local finishText -- on Enter: swaps what you typed for the highlighted command or player
do
	local MAX, HEIGHT, GAP = 6, 24, 6
	local names = {}
	for name in pairs(commands) do table.insert(names, name) end
	table.sort(names)
	local list = make("Frame", {Visible=false}, bar) -- inside the bar, so it moves and hides with it
	local listStroke = list:FindFirstChildOfClass("UIStroke")
	local buttons, matches, selected = {}, {}, 1 -- each match: text = what is shown, fill = what picking it types
	local shownFor

	local function paint()
		list.BackgroundColor3, listStroke.Color = look.bg, look.accent
		for i, b in ipairs(buttons) do
			local match, on = matches[i], i == selected
			b.Visible = match ~= nil
			if match then
				b.Text = "  "..match.text
				b.BackgroundColor3, b.TextColor3 = on and look.text or look.bg, on and look.bg or look.text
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
			table.insert(matches, {text=p.DisplayName.." (@"..p.Name..")", fill=word.." "..p.Name})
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
	local function refresh()
		local text = input.Text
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
			paint()
		end
	end
	finishText = function(text)
		if text ~= shownFor then refresh() end
		local match = matches[selected]
		return match and match.fill and match.fill:gsub("%s+$", "") or text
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
	local ok, problem = pcall(commands[name], table.unpack(args))
	if not ok then
		warn("[CommandBar] ;"..name..": "..tostring(problem))
		notify(";"..name.." failed - see F9")
	end
end

input.FocusLost:Connect(function(enter)
	if not enter then return end -- stay open so the gear can be clicked
	local text = finishText(input.Text)
	local alone = text:match("^%s*[;/]?(%S+)$")
	if alone and labels[alone:lower()] and labels[alone:lower()].usage:find("<player>", 1, true) then
		input.Text = alone:lower().." " -- it needs a player: stay open and list them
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
	if input:IsFocused() and i.UserInputType == Enum.UserInputType.Keyboard then return suggestKey(i.KeyCode) end
	-- the lock key works even when the game also uses it (many use Shift to run), but never while typing
	if i.UserInputType == Enum.UserInputType.Keyboard and lockPressed(i.KeyCode)
		and not typing and not UIS:GetFocusedTextBox() then
		setCtrlLock(not ctrlLock)
		return
	end
	if processed or typing then return end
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
		setFly(not flying, "normal")
	elseif i.KeyCode == keys.SFly then
		setFly(not (flying and fly.style == "superman"), "superman")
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
	moveFloor()
	if antiFling then antiFlingStep(flying or sitState.active) end
	if noclip and char() then
		for _, part in ipairs(char():GetDescendants()) do
			if part:IsA("BasePart") and part.CanCollide then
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
end))

track(player.CharacterAdded:Connect(function()
	endFlight()
	flying, spinner, following, clipped = false, nil, nil, {}
end))

---------------- Auto exec tab ----------------
-- What turns on by itself every time the script runs, including from your executor's auto execute folder
local runAuto
do
	local list = {
		{"ESP", "esp"}, {"Hide everyone", "hide all"}, {"Infinite baseplate", "infbaseplate"}, {"Low graphics", "lowgfx"},
		{"Ctrl lock", "ctrllock"}, {"Shift lock", "shiftlock"}, {"FTP (F teleports to mouse)", "ftp"},
		{"Click TP", "clicktp"}, {"Noclip", "noclip"}, {"Full bright", "bright"}, {"No fog", "nofog"},
	}
	local on, extra = {}, ""
	make("TextLabel", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,10), BorderSizePixel=0, TextSize=13,
		TextWrapped=true, Text="Turned on every time the script runs. Click to switch."}, autoPage)
	local buttons, antiFlingRow = {}, nil
	local function paint()
		for i, item in ipairs(list) do buttons[i].Text = item[1]..": "..(on[item[2]] and "On" or "Off") end
		antiFlingRow.Text = "Anti-fling: "..options["Anti-fling"].get().." (same as Options)"
	end
	for i, item in ipairs(list) do
		buttons[i] = row(autoPage, i + 1, "")
		buttons[i].Activated:Connect(function()
			on[item[2]] = not on[item[2]] or nil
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
	make("TextLabel", {Size=UDim2.new(1,-20,0,24), Position=UDim2.new(0,10,0,10+n*42), BorderSizePixel=0, TextSize=13,
		TextXAlignment=Enum.TextXAlignment.Left, Text="Also run these (split with ;)"}, autoPage)
	local box = make("TextBox", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,36+n*42), Text="",
		PlaceholderText="speed 30; fov 90", PlaceholderColor3=GRAY, ClearTextOnFocus=false, ClipsDescendants=true,
		TextXAlignment=Enum.TextXAlignment.Left}, autoPage)
	box.FocusLost:Connect(function() extra = box.Text end)
	make("TextButton", {Size=UDim2.new(1,-20,0,34), Position=UDim2.new(0,10,0,80+n*42), Text="Turn all off"}, autoPage)
		.Activated:Connect(function()
			on, extra, box.Text = {}, "", ""
			paint()
		end)
	autoTab.Activated:Connect(paint) -- Anti-fling may have changed in Options
	options["Auto exec"] = { -- saved with the other options
		get = function()
			local names = {}
			for cmd in pairs(on) do table.insert(names, cmd) end
			table.sort(names)
			return {on = names, extra = extra}
		end,
		set = function(value)
			if type(value) ~= "table" then return end
			on = {}
			for _, cmd in ipairs(type(value.on) == "table" and value.on or {}) do on[cmd] = true end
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
end

---------------- Unload ----------------
-- Runs when this copy's gui is destroyed, which a newer copy does as it starts
gui.Destroying:Connect(function()
	for _, connection in ipairs(connections) do connection:Disconnect() end
	unsit()
	useLockKey(nil)
	setCtrlLock(false)
	if flying then setFly(false) end
	setNoclip(false)
	setAntiFling(false)
	clearFloor()
	Hide.clear()
	LowGfx.set(false)
	if terrainTool then terrainTool.unload() end -- puts the ground back
	unspin()
	clearFx()
	following, cfSpeed, clickTp, ftp = nil, 0, false, false
end)

task.spawn(function()
	loadSettings() -- use your saved settings on start
	notify("Command bar v27 loaded - press "..keys.Open.Name)
	task.spawn(runAuto)
	autoSaveLoop()
end)
