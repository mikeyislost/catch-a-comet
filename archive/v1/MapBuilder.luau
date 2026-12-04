-- MapBuilder (ModuleScript in ServerScriptService)
-- Builds a simple placeholder map from code: a central crater where comets land,
-- and observatory plots in a ring around it. Swap in your own builds later; the
-- game only needs the named parts this module returns.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))

local MapBuilder = {}

local ARENA_RADIUS = 60
local PLOT_DISTANCE = 150
local PLOT_SIZE = 56

local PLOT_COLORS = {
	Color3.fromRGB(80, 110, 200),
	Color3.fromRGB(200, 90, 90),
	Color3.fromRGB(90, 180, 110),
	Color3.fromRGB(210, 170, 70),
	Color3.fromRGB(160, 90, 200),
	Color3.fromRGB(70, 180, 190),
	Color3.fromRGB(220, 120, 60),
	Color3.fromRGB(150, 150, 160),
}

local function part(props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

local function billboard(parent: Instance, text: string, size: UDim2, offset: Vector3, maxDistance: number?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = size
	gui.StudsOffset = offset
	gui.AlwaysOnTop = true
	gui.MaxDistance = maxDistance or 200
	gui.Parent = parent

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = gui
	return label
end

local function setupLighting()
	Lighting.ClockTime = 20.5 -- night sky so neon comets pop
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(70, 70, 100)
	Lighting.OutdoorAmbient = Color3.fromRGB(120, 120, 160)

	if not Lighting:FindFirstChildOfClass("BloomEffect") then
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.6
		bloom.Size = 30
		bloom.Threshold = 0.9
		bloom.Parent = Lighting
	end
end

function MapBuilder.Build()
	setupLighting()

	-- Remove the default template baseplate so it doesn't z-fight with our ground.
	local oldBaseplate = Workspace:FindFirstChild("Baseplate")
	if oldBaseplate then
		oldBaseplate:Destroy()
	end

	local map = Instance.new("Folder")
	map.Name = "Map"
	map.Parent = Workspace

	part({
		Name = "Ground",
		Size = Vector3.new(700, 4, 700),
		Position = Vector3.new(0, -2, 0),
		Color = Color3.fromRGB(45, 50, 70),
		Material = Enum.Material.Slate,
		Parent = map,
	})

	-- Crater floor (a flat cylinder; cylinders run along X, so tip it on its side)
	part({
		Name = "Crater",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, ARENA_RADIUS * 2, ARENA_RADIUS * 2),
		CFrame = CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(30, 25, 40),
		Material = Enum.Material.CrackedLava,
		CanCollide = false,
		Parent = map,
	})

	-- Rocks around the rim
	local rng = Random.new(42)
	for i = 1, 24 do
		local angle = (i / 24) * math.pi * 2
		local r = ARENA_RADIUS + rng:NextNumber(2, 6)
		local size = rng:NextNumber(4, 9)
		part({
			Name = "Rock",
			Size = Vector3.new(size, size * 0.7, size),
			CFrame = CFrame.new(math.cos(angle) * r, size * 0.25, math.sin(angle) * r)
				* CFrame.Angles(rng:NextNumber(0, 1), rng:NextNumber(0, 6), rng:NextNumber(0, 1)),
			Color = Color3.fromRGB(70, 65, 80),
			Material = Enum.Material.Basalt,
			Parent = map,
		})
	end

	local cometsFolder = Instance.new("Folder")
	cometsFolder.Name = "Comets"
	cometsFolder.Parent = Workspace

	local plotsFolder = Instance.new("Folder")
	plotsFolder.Name = "Plots"
	plotsFolder.Parent = Workspace

	local plots = {}
	for index = 1, Config.PlotCount do
		local angle = ((index - 1) / Config.PlotCount) * math.pi * 2
		local pos = Vector3.new(math.cos(angle) * PLOT_DISTANCE, 0, math.sin(angle) * PLOT_DISTANCE)
		-- -Z of this CFrame faces the crater
		local origin = CFrame.lookAt(pos, Vector3.new(0, 0, 0))

		local model = Instance.new("Model")
		model.Name = "Plot" .. index
		model.Parent = plotsFolder

		local color = PLOT_COLORS[((index - 1) % #PLOT_COLORS) + 1]

		local floor = part({
			Name = "Floor",
			Size = Vector3.new(PLOT_SIZE, 1, PLOT_SIZE),
			CFrame = origin * CFrame.new(0, 0.5, 0),
			Color = color,
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})
		model.PrimaryPart = floor

		-- Low back wall with a telescope-ish tower, purely decorative
		part({
			Name = "Wall",
			Size = Vector3.new(PLOT_SIZE, 6, 2),
			CFrame = origin * CFrame.new(0, 4, PLOT_SIZE / 2 - 1),
			Color = color:Lerp(Color3.new(0, 0, 0), 0.4),
			Material = Enum.Material.Brick,
			Parent = model,
		})
		part({
			Name = "Tower",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(18, 8, 8),
			CFrame = origin * CFrame.new(PLOT_SIZE / 2 - 6, 9, PLOT_SIZE / 2 - 6) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(220, 220, 230),
			Material = Enum.Material.SmoothPlastic,
			Parent = model,
		})

		local deposit = part({
			Name = "Deposit",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4, 14, 14),
			CFrame = origin * CFrame.new(0, 1.2, -PLOT_SIZE / 2 + 9) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(120, 255, 255),
			Material = Enum.Material.Neon,
			Transparency = 0.3,
			CanCollide = false,
			Parent = model,
		})
		billboard(deposit, "DROP COMETS HERE", UDim2.fromOffset(200, 40), Vector3.new(0, 5, 0), 120)

		local pads = {}
		for i = 1, Config.MaxPads do
			local row = (i - 1) // 4
			local col = (i - 1) % 4
			local pad = part({
				Name = "Pad" .. i,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1, 8, 8),
				CFrame = origin * CFrame.new(-18 + col * 12, 1.5, 4 + row * 12) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromRGB(230, 230, 240),
				Material = Enum.Material.Metal,
				Parent = model,
			})
			local lockLabel = billboard(pad, "LOCKED", UDim2.fromOffset(90, 26), Vector3.new(0, 2.5, 0), 60)
			lockLabel.Name = "LockLabel"
			pads[i] = pad
		end

		local signAnchor = part({
			Name = "SignAnchor",
			Size = Vector3.new(1, 1, 1),
			CFrame = origin * CFrame.new(0, 16, 0),
			Transparency = 1,
			CanCollide = false,
			CanQuery = false,
			Parent = model,
		})
		local sign = billboard(signAnchor, "Empty Observatory", UDim2.fromOffset(320, 50), Vector3.zero, 400)

		local shield = part({
			Name = "ShieldBubble",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(PLOT_SIZE * 1.15, PLOT_SIZE * 1.15, PLOT_SIZE * 1.15),
			CFrame = origin,
			Color = Color3.fromRGB(110, 200, 255),
			Material = Enum.Material.ForceField,
			Transparency = 1,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Parent = model,
		})

		local visuals = Instance.new("Folder")
		visuals.Name = "PlacedComets"
		visuals.Parent = model

		plots[index] = {
			Index = index,
			Model = model,
			Origin = origin,
			Deposit = deposit,
			Pads = pads,
			Sign = sign,
			Shield = shield,
			Visuals = visuals,
			Spawn = origin * CFrame.new(0, 4, -4),
		}
	end

	return {
		ArenaRadius = ARENA_RADIUS,
		Comets = cometsFolder,
		Plots = plots,
	}
end

return MapBuilder
