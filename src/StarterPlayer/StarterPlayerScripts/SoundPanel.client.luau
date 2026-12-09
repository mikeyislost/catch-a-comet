-- SoundPanel (LocalScript in StarterPlayerScripts)
-- Admin-only tuning of ReplicatedStorage.SoundLevels by ear (F7 or the SOUNDS button).
-- Changes are live on this client only and are lost on stop: Export, then paste into the module.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
if not player:GetAttribute("IsAdmin") then
	player:GetAttributeChangedSignal("IsAdmin"):Wait()
end
local Config = require(ReplicatedStorage:WaitForChild("Config"))
local SoundLevels = require(ReplicatedStorage:WaitForChild("SoundLevels"))

local names, defaults = {}, {}
for name, info in SoundLevels do
	table.insert(names, name)
	defaults[name] = info.Volume
end
table.sort(names)

local DARK = Color3.fromRGB(22, 24, 34)
local MID = Color3.fromRGB(40, 44, 60)
local ACCENT = Color3.fromRGB(255, 170, 60)
local TEXT = Color3.fromRGB(235, 235, 245)

local gui = Instance.new("ScreenGui")
gui.Name = "SoundPanel"
gui.ResetOnSpawn = false
gui.DisplayOrder = 51
gui.Parent = player:WaitForChild("PlayerGui")

local function make(class: string, parent: Instance, props: { [string]: any }): any
	local o = Instance.new(class)
	if o:IsA("GuiObject") then
		o.BackgroundColor3 = MID
		o.BorderSizePixel = 0
	end
	if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
		o.TextColor3 = TEXT
		o.Font = Enum.Font.GothamBold
		o.TextSize = 13
	end
	for k, v in props do
		(o :: any)[k] = v
	end
	o.Parent = parent
	return o
end

local toggle = make("TextButton", gui, { Name = "SoundToggle", Text = "SOUNDS", Size = UDim2.fromOffset(72, 26),
	Position = UDim2.fromOffset(76, 252), BackgroundColor3 = ACCENT, TextColor3 = DARK })
local panel = make("Frame", gui, { Name = "Panel", Size = UDim2.new(0, 440, 0.72, 0),
	Position = UDim2.new(1, -450, 0.07, 0), BackgroundColor3 = DARK, Visible = false, Active = true })
make("TextLabel", panel, { Text = "SOUND LEVELS  (F7)  base volume", Size = UDim2.new(1, -20, 0, 30),
	Position = UDim2.fromOffset(10, 2), BackgroundTransparency = 1, TextColor3 = ACCENT, TextXAlignment = Enum.TextXAlignment.Left })
local list = make("ScrollingFrame", panel, { Size = UDim2.new(1, -12, 1, -74), Position = UDim2.fromOffset(6, 34),
	BackgroundTransparency = 1, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6 })
make("UIListLayout", list, { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder })

local function slider(name: string): number
	local v = player:GetAttribute(name)
	if type(v) == "number" then
		return v
	end
	return (Config.Audio :: any)["Default" .. string.sub(name, 5)]
end

local preview = make("Sound", SoundService, { Name = "SoundPanelPreview" })
local function playPreview(info)
	preview:Stop()
	preview.SoundId = info.Id
	preview.PlaybackSpeed = info.Speed or 1
	preview.PlaybackRegionsEnabled = info.Region ~= nil
	if info.Region then
		preview.PlaybackRegion = NumberRange.new(info.Region[1], info.Region[2])
	end
	preview.Volume = info.Volume * slider("Set_GameVolume") * slider("Set_MasterVolume")
	preview:Play()
end

local dragging: ((number) -> ())? = nil
for order, name in names do
	local info = SoundLevels[name]
	local row = make("Frame", list, { Name = name, LayoutOrder = order, Size = UDim2.new(1, -10, 0, 50) })
	make("TextLabel", row, { Text = ("%s  [%s]  %s"):format(name, info.Category, info.Desc), Size = UDim2.new(1, -12, 0, 20),
		Position = UDim2.fromOffset(6, 2), BackgroundTransparency = 1, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left })
	-- the music is always playing, so it needs no preview
	local playButton = make("TextButton", row, { Name = "Play", Text = info.Id and "Play" or "live",
		Size = UDim2.fromOffset(44, 22), Position = UDim2.fromOffset(6, 24), BackgroundColor3 = DARK })
	local bar = make("TextButton", row, { Name = "Bar", Text = "", AutoButtonColor = false, Size = UDim2.new(1, -188, 0, 14),
		Position = UDim2.fromOffset(58, 28), BackgroundColor3 = DARK })
	local fill = make("Frame", bar, { BackgroundColor3 = ACCENT })
	local box = make("TextBox", row, { Name = "Value", Size = UDim2.fromOffset(52, 22), Position = UDim2.new(1, -122, 0, 24),
		BackgroundColor3 = DARK, ClearTextOnFocus = false })
	local reset = make("TextButton", row, { Name = "Reset", Text = "Reset", Size = UDim2.fromOffset(56, 22),
		Position = UDim2.new(1, -62, 0, 24), BackgroundColor3 = DARK })

	local max = math.max(1, defaults[name]) -- a saved level may be above 1 (Click)
	local function paint()
		fill.Size = UDim2.fromScale(info.Volume / max, 1)
		box.Text = ("%.2f"):format(info.Volume)
	end
	local function set(v: number)
		info.Volume = math.round(math.clamp(v, 0, max) * 100) / 100
		paint()
		-- GameClient re-applies the music level when this changes
		player:SetAttribute("SoundLevelsRev", (player:GetAttribute("SoundLevelsRev") or 0) + 1)
	end
	local function drag(x: number)
		set((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X * max)
	end
	paint()
	playButton.Activated:Connect(function()
		if info.Id then
			playPreview(info)
		end
	end)
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = drag
			drag(input.Position.X)
		end
	end)
	box.FocusLost:Connect(function()
		local v = tonumber(box.Text)
		if v and v == v then
			set(v)
		else
			paint()
		end
	end)
	reset.Activated:Connect(function()
		set(defaults[name])
	end)
end

UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		dragging(input.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = nil
	end
end)

-- Export: the same text as the table in the module, so it pastes straight over it
local function export(): string
	local lines = { "return {" }
	for _, name in names do
		local i = SoundLevels[name]
		local extra = if i.Id then (", Id = %q"):format(i.Id) else ""
		if i.Speed then
			extra ..= (", Speed = %g"):format(i.Speed)
		end
		if i.Region then
			extra ..= (", Region = { %g, %g }"):format(i.Region[1], i.Region[2])
		end
		table.insert(lines, ("\t%s = { Volume = %g, Category = %q, Desc = %q%s },"):format(name, i.Volume, i.Category, i.Desc, extra))
	end
	table.insert(lines, "}")
	return table.concat(lines, "\n")
end

local exportBox = make("TextBox", panel, { Name = "Export", Size = UDim2.new(1, -12, 1, -74), Position = UDim2.fromOffset(6, 34),
	BackgroundColor3 = DARK, Visible = false, ZIndex = 5, MultiLine = true, ClearTextOnFocus = false, TextEditable = false,
	TextWrapped = true, Font = Enum.Font.Code, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top })
local exportButton = make("TextButton", panel, { Name = "ExportButton", Text = "Save / Export", Size = UDim2.new(1, -12, 0, 30),
	Position = UDim2.new(0, 6, 1, -36), BackgroundColor3 = ACCENT, TextColor3 = DARK })
exportButton.Activated:Connect(function()
	exportBox.Visible = not exportBox.Visible
	exportButton.Text = if exportBox.Visible then "Printed to Output. Click here to go back" else "Save / Export"
	if exportBox.Visible then
		exportBox.Text = export()
		print("[SoundLevels export]\n" .. exportBox.Text)
	end
end)

local function flip()
	panel.Visible = not panel.Visible
	local admin = player.PlayerGui:FindFirstChild("AdminPanel")
	if panel.Visible and admin then
		(admin :: any).Panel.Visible = false -- same spot on screen
	end
end
toggle.Activated:Connect(flip)
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.F7 then
		flip()
	end
end)
