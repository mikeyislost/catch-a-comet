-- AdminPanel (LocalScript in StarterPlayerScripts)
-- Admin panel v1. This script only shows or hides the panel: the server decides who is an
-- admin (it sets the IsAdmin attribute) and re-checks every command. Open with F8 or the
-- ADMIN button.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local player = Players.LocalPlayer

if not player:GetAttribute("IsAdmin") then
	player:GetAttributeChangedSignal("IsAdmin"):Wait()
end
local AdminCommand = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("AdminCommand") :: RemoteFunction

-- UI helpers ---------------------------------------------------------------------------

local DARK = Color3.fromRGB(22, 24, 34)
local MID = Color3.fromRGB(40, 44, 60)
local ACCENT = Color3.fromRGB(255, 170, 60)
local TEXT = Color3.fromRGB(235, 235, 245)

local gui = Instance.new("ScreenGui")
gui.Name = "AdminPanel"
gui.ResetOnSpawn = false
gui.DisplayOrder = 50
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 6)
	c.Parent = parent
end

local toggleButton = Instance.new("TextButton")
toggleButton.Name = "AdminToggle"
toggleButton.Size = UDim2.fromOffset(64, 26)
toggleButton.Position = UDim2.new(0, 8, 0, 252) -- under the Stardust and Bounties panels
toggleButton.BackgroundColor3 = ACCENT
toggleButton.TextColor3 = DARK
toggleButton.Font = Enum.Font.GothamBlack
toggleButton.TextSize = 13
toggleButton.Text = "ADMIN"
toggleButton.Parent = gui
corner(toggleButton)

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.new(0, 440, 0.72, 0) -- stops above the HUD buttons
panel.Position = UDim2.new(1, -450, 0.07, 0)
panel.BackgroundColor3 = DARK
panel.BackgroundTransparency = 0.05
panel.Visible = false
panel.Parent = gui
corner(panel)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -150, 0, 30)
title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBlack
title.TextSize = 16
title.TextColor3 = ACCENT
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "ADMIN PANEL  (F8)"
title.Parent = panel

local targetButton = Instance.new("TextButton")
targetButton.Size = UDim2.fromOffset(140, 26)
targetButton.Position = UDim2.new(1, -146, 0, 6)
targetButton.BackgroundColor3 = MID
targetButton.TextColor3 = TEXT
targetButton.Font = Enum.Font.GothamBold
targetButton.TextSize = 12
targetButton.Parent = panel
corner(targetButton)

local body = Instance.new("ScrollingFrame")
body.Size = UDim2.new(1, -12, 0.64, -40)
body.Position = UDim2.fromOffset(6, 38)
body.BackgroundTransparency = 1
body.ScrollBarThickness = 6
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.CanvasSize = UDim2.new()
body.Parent = panel
local bodyLayout = Instance.new("UIListLayout")
bodyLayout.Padding = UDim.new(0, 4)
bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
bodyLayout.Parent = body

local outFrame = Instance.new("ScrollingFrame")
outFrame.Size = UDim2.new(1, -12, 0.36, -6)
outFrame.Position = UDim2.new(0, 6, 0.64, 0)
outFrame.BackgroundColor3 = Color3.fromRGB(10, 11, 16)
outFrame.ScrollBarThickness = 6
outFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
outFrame.CanvasSize = UDim2.new()
outFrame.Parent = panel
corner(outFrame)
local out = Instance.new("TextLabel")
out.Size = UDim2.new(1, -10, 0, 0)
out.Position = UDim2.fromOffset(5, 4)
out.AutomaticSize = Enum.AutomaticSize.Y
out.BackgroundTransparency = 1
out.Font = Enum.Font.Code
out.TextSize = 12
out.TextWrapped = true
out.TextXAlignment = Enum.TextXAlignment.Left
out.TextYAlignment = Enum.TextYAlignment.Top
out.TextColor3 = TEXT
out.Text = "Ready. Data changes switch saving off for that player's session."
out.Parent = outFrame

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

local function section(text: string)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(1, -8, 0, 22)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextSize = 13
	l.TextColor3 = ACCENT
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.LayoutOrder = nextOrder()
	l.Parent = body
end

local function row(): Frame
	local f = Instance.new("Frame")
	f.Size = UDim2.new(1, -8, 0, 28)
	f.BackgroundTransparency = 1
	f.LayoutOrder = nextOrder()
	f.Parent = body
	local l = Instance.new("UIListLayout")
	l.FillDirection = Enum.FillDirection.Horizontal
	l.Padding = UDim.new(0, 4)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = f
	return f
end

local function btn(parent: Instance, text: string, width: number, fn: (TextButton) -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(width, 28)
	b.BackgroundColor3 = MID
	b.TextColor3 = TEXT
	b.Font = Enum.Font.GothamBold
	b.TextSize = 12
	b.Text = text
	b.LayoutOrder = nextOrder()
	b.Parent = parent
	corner(b)
	b.MouseButton1Click:Connect(function()
		fn(b)
	end)
	return b
end

local function box(parent: Instance, default: string, width: number): TextBox
	local b = Instance.new("TextBox")
	b.Size = UDim2.fromOffset(width, 28)
	b.BackgroundColor3 = Color3.fromRGB(14, 15, 22)
	b.TextColor3 = TEXT
	b.Font = Enum.Font.Code
	b.TextSize = 13
	b.Text = default
	b.ClearTextOnFocus = false
	b.LayoutOrder = nextOrder()
	b.Parent = parent
	corner(b)
	return b
end

-- A button that cycles through options; returns a getter for the current value
local function cycle(parent: Instance, options: { string }, width: number, onChange: ((string) -> ())?): () -> string
	local i = 1
	local b
	b = btn(parent, options[1], width, function()
		i = i % #options + 1
		b.Text = options[i]
		if onChange then
			onChange(options[i])
		end
	end)
	return function()
		return options[i]
	end
end

-- Target ----------------------------------------------------------------------------

local targetUserId: number? = nil -- nil = me
local function paintTarget()
	local p = targetUserId and Players:GetPlayerByUserId(targetUserId)
	if targetUserId and not p then
		targetUserId = nil
	end
	targetButton.Text = "Target: " .. (p and p.Name or "Me")
end
targetButton.MouseButton1Click:Connect(function()
	local list = Players:GetPlayers()
	local idx = 0
	for i, p in list do
		if p.UserId == (targetUserId or player.UserId) then
			idx = i
		end
	end
	local nextPlayer = list[idx % #list + 1]
	targetUserId = nextPlayer ~= player and nextPlayer.UserId or nil
	paintTarget()
end)
paintTarget()

local function send(cmd: string, args: { [string]: any }?)
	local a = args or {}
	a.Target = targetUserId
	out.Text = "..."
	local ok, success, message = pcall(function()
		return AdminCommand:InvokeServer(cmd, a)
	end)
	if not ok then
		out.Text = "Request failed: " .. tostring(success)
	else
		out.Text = (success and "OK  " or "NO  ") .. tostring(message)
	end
end

local function n(b: TextBox): number?
	return tonumber((b.Text:gsub("[,_%s]", "")))
end

-- Player tools ------------------------------------------------------------------------

section("PLAYER")
do
	local r = row()
	local amount = box(r, "100000", 110)
	btn(r, "Set Stardust", 120, function()
		send("SetStardust", { Amount = n(amount) })
	end)
	btn(r, "Add Stardust", 120, function()
		send("AddStardust", { Amount = n(amount) })
	end)
end
do
	local r = row()
	local amount = box(r, "500", 110)
	btn(r, "Add Research Points", 180, function()
		send("AddResearchPoints", { Amount = n(amount) })
	end)
end
do
	local r = row()
	local keys = { "Speed" }
	for _, u in Config.Upgrades do
		table.insert(keys, u.Key)
	end
	local key = cycle(r, keys, 120)
	local level = box(r, "5", 50)
	btn(r, "Set level", 100, function()
		send("SetUpgrade", { Key = key(), Level = n(level) })
	end)
end
do
	local r = row()
	local pads = box(r, "8", 50)
	btn(r, "Set pads", 90, function()
		send("SetPads", { Count = n(pads) })
	end)
	local step = box(r, "40", 50)
	btn(r, "Jump to step", 120, function()
		send("JumpToStep", { Step = n(step) })
	end)
end
do
	local r = row()
	btn(r, "Force Rebirth", 130, function()
		send("ForceRebirth")
	end)
	local armedAt = 0
	btn(r, "Reset my save...", 150, function(b)
		if os.clock() - armedAt < 5 then
			armedAt = 0
			b.Text = "Reset my save..."
			targetUserId = nil
			paintTarget()
			send("ResetOwnSave", { Confirm = "RESET" })
		else
			armedAt = os.clock()
			b.Text = "Click again to RESET"
			out.Text = "Resets YOUR progress for this session only (saving turns off). Click again within 5 s."
			task.delay(5, function()
				if os.clock() - armedAt >= 5 then
					b.Text = "Reset my save..."
				end
			end)
		end
	end)
end

-- Economy and drops ---------------------------------------------------------------------

section("ECONOMY AND DROPS")
do
	local r = row()
	local names = {}
	for _, rr in Config.Rarities do
		table.insert(names, rr.Name)
	end
	local rarity = cycle(r, names, 110)
	local count = box(r, "1", 40)
	btn(r, "Spawn comet", 120, function()
		send("SpawnComet", { Rarity = rarity(), Count = n(count) })
	end)
end
do
	local r = row()
	btn(r, "Start shower", 110, function()
		send("Shower")
	end)
	local paused = false
	btn(r, "Pause drops", 110, function(b)
		paused = not paused
		b.Text = paused and "Resume drops" or "Pause drops"
		send("PauseDrops", { On = paused })
	end)
	local interval = box(r, tostring(Config.DropInterval), 40)
	btn(r, "Interval", 80, function()
		send("DropInterval", { Seconds = n(interval) })
	end)
end
do
	btn(row(), "Start hot zone", 110, function()
		send("HotZone")
	end)
end
do
	local r = row()
	btn(r, "Shield ON", 90, function()
		send("Shield", { On = true })
	end)
	btn(r, "Shield OFF", 90, function()
		send("Shield", { On = false })
	end)
	local mult = box(r, "10", 50)
	btn(r, "Income x", 90, function()
		send("IncomeMult", { Mult = n(mult) })
	end)
end

-- Testing --------------------------------------------------------------------------------

section("TESTING")
do
	local r = row()
	btn(r, "TP crater", 100, function()
		send("Teleport", { Where = "Crater" })
	end)
	btn(r, "TP to target's base", 160, function()
		send("Teleport", { Where = "Base" })
	end)
end
do
	local r = row()
	btn(r, "Next buy timer", 130, function()
		send("Timers")
	end)
	btn(r, "High Detail on/off", 150, function()
		player:SetAttribute("AdminHighDetail", not player:GetAttribute("AdminHighDetail"))
		out.Text = "High Detail " .. (player:GetAttribute("AdminHighDetail") and "on" or "off") .. " (this client only)"
	end)
end
do
	local r = row()
	btn(r, "Start pacing", 120, function()
		send("PacingStart")
	end)
	btn(r, "Stop + report", 120, function()
		send("PacingStop")
	end)
end

-- Server ---------------------------------------------------------------------------------

section("SERVER")
do
	local r = row()
	btn(r, "Server info + Config", 180, function()
		send("Info")
	end)
end

-- Cosmetics --------------------------------------------------------------------------------

section("COSMETICS (me)")
do
	local r = row()
	local cats = {}
	for _, c in Config.CosmeticCategories do
		table.insert(cats, c.Key)
	end
	local keyIndex = 1
	local keyButton: TextButton
	local function keysOf(cat: string): { string }
		local list = {}
		for _, item in Config.Cosmetics[cat] or {} do
			table.insert(list, item.Key)
		end
		return list
	end
	local category = cycle(r, cats, 90, function(cat)
		keyIndex = 1
		keyButton.Text = keysOf(cat)[1] or "-"
	end)
	keyButton = btn(r, keysOf(cats[1])[1] or "-", 130, function(b)
		local list = keysOf(category())
		keyIndex = keyIndex % #list + 1
		b.Text = list[keyIndex]
	end)
	btn(r, "Unlock + equip", 120, function()
		send("Cosmetic", { Category = category(), Key = keysOf(category())[keyIndex] })
	end)
end

-- Open / close -------------------------------------------------------------------------------

local function toggle()
	panel.Visible = not panel.Visible
	paintTarget()
end
toggleButton.MouseButton1Click:Connect(toggle)
UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.F8 then
		toggle()
	end
end)
