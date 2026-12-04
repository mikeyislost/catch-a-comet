-- MapBuilder (ModuleScript in ServerScriptService)
-- v2: builds the whole world from code for 10-player servers:
--   * a layered central crater (rock spires, lava cracks, a glowing impact core)
--   * 10 observatory plots in a wide ring, each fenced with a gate and a lit path
--   * the Starport lobby hub (spawn plaza, kiosks, leaderboard slots, Comet Index wall)
--   * themed zones between plots, a perimeter cliff wall and a sky with a ringed planet
-- The game only relies on the named parts this module returns, so builds can be
-- swapped for hand-made models later as long as the names stay the same.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))

local MapBuilder = {}

local ARENA_RADIUS = 85
local PLOT_DISTANCE = 250
local PLOT_SIZE = 64
local WORLD_RADIUS = 540

local HUB_ANGLE = math.rad(360 / 20) -- halfway between plot 1 and plot 2
local HUB_DISTANCE = 165
local HUB_RADIUS = 42

local PLOT_COLORS = {
	Color3.fromRGB(80, 110, 200),
	Color3.fromRGB(200, 90, 90),
	Color3.fromRGB(90, 180, 110),
	Color3.fromRGB(210, 170, 70),
	Color3.fromRGB(160, 90, 200),
	Color3.fromRGB(70, 180, 190),
	Color3.fromRGB(220, 120, 60),
	Color3.fromRGB(230, 110, 170),
	Color3.fromRGB(120, 200, 80),
	Color3.fromRGB(150, 150, 170),
}

-------------------------------------------------------------------------------
-- Part helpers
-------------------------------------------------------------------------------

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

-- Pure decoration: no collisions, raycasts or touch events, cheap for physics
local function deco(props): Part
	local p = part(props)
	p.CanCollide = props.CanCollide == true
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local function glow(props): Part
	local p = deco(props)
	p.Material = Enum.Material.Neon
	p.CastShadow = false
	return p
end

local function wedge(props): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.CanQuery = false
	p.CanTouch = false
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

local function billboard(parent: Instance, text: string, size: UDim2, offset: Vector3, maxDistance: number?, alwaysOnTop: boolean?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = size
	gui.StudsOffset = offset
	gui.AlwaysOnTop = alwaysOnTop ~= false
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

local function polar(angle: number, radius: number, y: number?): Vector3
	return Vector3.new(math.cos(angle) * radius, y or 0, math.sin(angle) * radius)
end

-- Angular distance helper (radians, 0..pi)
local function angleGap(a: number, b: number): number
	local d = (a - b) % (math.pi * 2)
	return math.min(d, math.pi * 2 - d)
end

-------------------------------------------------------------------------------
-- Lighting and sky
-------------------------------------------------------------------------------

local function setupLighting()
	Lighting.ClockTime = 20.5 -- night sky so neon comets pop
	Lighting.Brightness = 2.5
	Lighting.Ambient = Color3.fromRGB(110, 105, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 145, 190)
	Lighting.ExposureCompensation = 0.3 -- keeps the night mood but players stay readable

	if not Lighting:FindFirstChildOfClass("BloomEffect") then
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.6
		bloom.Size = 30
		bloom.Threshold = 0.9
		bloom.Parent = Lighting
	end

	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
	sky.StarCount = 5000
	sky.CelestialBodiesShown = true
	sky.Parent = Lighting

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.22
	atmosphere.Offset = 0.1
	atmosphere.Color = Color3.fromRGB(90, 80, 140)
	atmosphere.Decay = Color3.fromRGB(40, 30, 80)
	atmosphere.Glare = 0.2
	atmosphere.Haze = 1.1
	atmosphere.Parent = Lighting

	if not Lighting:FindFirstChildOfClass("ColorCorrectionEffect") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Saturation = 0.15
		cc.Contrast = 0.08
		cc.TintColor = Color3.fromRGB(235, 235, 255)
		cc.Parent = Lighting
	end
end

local function buildSky(map: Instance)
	local sky = Instance.new("Model")
	sky.Name = "SkyObjects"
	sky.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- always visible, even far away
	sky.Parent = map

	-- Ringed planet
	local planetPos = Vector3.new(-1100, 520, -1300)
	deco({
		Name = "Planet",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(520, 520, 520),
		Position = planetPos,
		Color = Color3.fromRGB(120, 80, 170),
		Material = Enum.Material.SmoothPlastic,
		CastShadow = false,
		Parent = sky,
	})
	glow({
		Name = "PlanetRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, 1100, 1100),
		CFrame = CFrame.new(planetPos) * CFrame.Angles(math.rad(18), 0, math.rad(90 - 14)),
		Color = Color3.fromRGB(200, 160, 255),
		Transparency = 0.55,
		Parent = sky,
	})

	-- Moon
	deco({
		Name = "Moon",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(180, 180, 180),
		Position = Vector3.new(1300, 640, 700),
		Color = Color3.fromRGB(225, 225, 235),
		Material = Enum.Material.Slate,
		CastShadow = false,
		Parent = sky,
	})
end

-------------------------------------------------------------------------------
-- Crater
-------------------------------------------------------------------------------

local function buildCrater(map: Instance, rng: Random, plotAngles: { number })
	-- Floor (a flat cylinder; cylinders run along X, so tip it on its side)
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

	-- Glowing impact core (rare comets like to land here)
	glow({
		Name = "ImpactCore",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 26, 26),
		CFrame = CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 120, 60),
		Transparency = 0.35,
		Parent = map,
	})
	for i = 1, 3 do
		glow({
			Name = "CoreRing",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.15, 26 + i * 10, 26 + i * 10),
			CFrame = CFrame.new(0, 0.6 - i * 0.01, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(255, 90, 40),
			Transparency = 0.6 + i * 0.1,
			Parent = map,
		})
	end

	-- Glowing rim
	local RIM_SEGMENTS = 64
	for i = 1, RIM_SEGMENTS do
		local angle = (i / RIM_SEGMENTS) * math.pi * 2
		local pos = polar(angle, ARENA_RADIUS, 0.7)
		glow({
			Name = "RimGlow",
			Size = Vector3.new(0.8, 0.3, ARENA_RADIUS * 2 * math.pi / RIM_SEGMENTS + 0.3),
			CFrame = CFrame.lookAt(pos, pos + Vector3.new(-math.sin(angle), 0, math.cos(angle))),
			Color = Color3.fromRGB(255, 120, 40),
			Parent = map,
		})
	end

	-- Lava cracks
	for _ = 1, 20 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(16, ARENA_RADIUS - 12)
		glow({
			Name = "LavaCrack",
			Size = Vector3.new(rng:NextNumber(0.3, 0.8), 0.1, rng:NextNumber(10, 28)),
			CFrame = CFrame.new(polar(a, r, 0.6)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			Color = Color3.fromRGB(255, 90, 30),
			Transparency = 0.2,
			Parent = map,
		})
	end

	-- Rim rocks and tall spires, leaving a clear gap where each plot's path arrives
	for i = 1, 70 do
		local angle = (i / 70) * math.pi * 2 + rng:NextNumber(-0.03, 0.03)
		local nearPath = false
		for _, pa in plotAngles do
			if angleGap(angle, pa) < math.rad(5) then
				nearPath = true
				break
			end
		end
		if not nearPath then
			local r = ARENA_RADIUS + rng:NextNumber(2, 9)
			local tall = rng:NextNumber() < 0.25
			local w = rng:NextNumber(4, 10)
			local h = tall and rng:NextNumber(14, 26) or w * 0.7
			deco({
				Name = tall and "Spire" or "Rock",
				CanCollide = true,
				Size = Vector3.new(w, h, w * rng:NextNumber(0.8, 1.2)),
				CFrame = CFrame.new(polar(angle, r, h * 0.35))
					* CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, 6), rng:NextNumber(-0.25, 0.25)),
				Color = Color3.fromRGB(70, 65, 85),
				Material = Enum.Material.Basalt,
				Parent = map,
			})
		end
	end

	-- Ambient embers rising from the crater (one emitter, cheap)
	local emberSource = deco({
		Name = "EmberSource",
		Size = Vector3.new(ARENA_RADIUS * 1.6, 1, ARENA_RADIUS * 1.6),
		Position = Vector3.new(0, 1, 0),
		Transparency = 1,
		CanCollide = false,
		Parent = map,
	})
	local embers = Instance.new("ParticleEmitter")
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 140, 60), Color3.fromRGB(255, 60, 30))
	embers.LightEmission = 1
	embers.Size = NumberSequence.new(0.35, 0)
	embers.Lifetime = NumberRange.new(3, 6)
	embers.Rate = 25
	embers.Speed = NumberRange.new(2, 5)
	embers.SpreadAngle = Vector2.new(15, 15)
	embers.EmissionDirection = Enum.NormalId.Top
	embers.Parent = emberSource
end

-------------------------------------------------------------------------------
-- Themed zones between plots, perimeter cliffs, floating islands
-------------------------------------------------------------------------------

local function crystal(parent: Instance, pos: Vector3, rng: Random, color: Color3, scale: number)
	local h = rng:NextNumber(4, 11) * scale
	local w = h * rng:NextNumber(0.25, 0.4)
	glow({
		Name = "Crystal",
		Size = Vector3.new(w, h, w),
		CFrame = CFrame.new(pos + Vector3.new(0, h * 0.4, 0)) * CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, 6), rng:NextNumber(-0.35, 0.35)),
		Color = color,
		Transparency = 0.15,
		Parent = parent,
	})
end

local function mushroom(parent: Instance, pos: Vector3, rng: Random)
	local h = rng:NextNumber(6, 15)
	deco({
		Name = "MushroomStem",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(h, h * 0.22, h * 0.22),
		CFrame = CFrame.new(pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(210, 200, 230),
		Material = Enum.Material.SmoothPlastic,
		Parent = parent,
	})
	glow({
		Name = "MushroomCap",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(h * 0.9, h * 0.45, h * 0.9),
		Position = pos + Vector3.new(0, h, 0),
		Color = rng:NextNumber() < 0.5 and Color3.fromRGB(90, 230, 220) or Color3.fromRGB(240, 110, 230),
		Parent = parent,
	})
end

local function boulder(parent: Instance, pos: Vector3, rng: Random, scale: number)
	local s = rng:NextNumber(4, 12) * scale
	deco({
		Name = "Boulder",
		CanCollide = true,
		Size = Vector3.new(s, s * 0.7, s * rng:NextNumber(0.8, 1.3)),
		CFrame = CFrame.new(pos + Vector3.new(0, s * 0.2, 0)) * CFrame.Angles(rng:NextNumber(0, 1), rng:NextNumber(0, 6), rng:NextNumber(0, 1)),
		Color = Color3.fromRGB(78, 72, 92),
		Material = Enum.Material.Basalt,
		Parent = parent,
	})
end

local function buildZones(map: Instance, rng: Random, plotAngles: { number })
	local zones = Instance.new("Folder")
	zones.Name = "Zones"
	zones.Parent = map

	local themes = { "Crystal", "Mushroom", "Ridge", "Crystal", "Mushroom", "Ridge", "Crystal", "Mushroom", "Ridge", "Crystal" }
	local crystalColors = { Color3.fromRGB(120, 200, 255), Color3.fromRGB(190, 120, 255), Color3.fromRGB(120, 255, 200) }
	local count = #plotAngles
	for i = 1, count do
		local mid = plotAngles[i] + math.pi / count -- halfway to the next plot
		if angleGap(mid, HUB_ANGLE) > math.rad(6) then -- the hub sector has its own build
			local theme = themes[((i - 1) % #themes) + 1]
			for _ = 1, 14 do
				local a = mid + rng:NextNumber(-0.11, 0.11)
				local r = rng:NextNumber(115, 300)
				local pos = polar(a, r, 0)
				if theme == "Crystal" then
					crystal(zones, pos, rng, crystalColors[rng:NextInteger(1, #crystalColors)], 1.7)
				elseif theme == "Mushroom" then
					mushroom(zones, pos, rng)
				else
					boulder(zones, pos, rng, 1.4)
				end
			end
		end
	end

	-- Scattered boulders and small craters across the plains
	for _ = 1, 40 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(300, WORLD_RADIUS - 40)
		boulder(zones, polar(a, r, 0), rng, 1)
	end
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(310, WORLD_RADIUS - 60)
		local s = rng:NextNumber(14, 30)
		deco({
			Name = "SmallCrater",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.2, s, s),
			CFrame = CFrame.new(polar(a, r, 0.06)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(38, 36, 52),
			Material = Enum.Material.Slate,
			Parent = zones,
		})
	end

	-- Perimeter cliff wall so the world feels enclosed
	local CLIFFS = 46
	for i = 1, CLIFFS do
		local a = (i / CLIFFS) * math.pi * 2
		local h = rng:NextNumber(40, 90)
		local w = rng:NextNumber(70, 95)
		deco({
			Name = "Cliff",
			CanCollide = true,
			Size = Vector3.new(w, h, 40),
			CFrame = CFrame.lookAt(polar(a, WORLD_RADIUS + 10, h / 2 - 6), Vector3.new(0, h / 2 - 6, 0))
				* CFrame.Angles(rng:NextNumber(-0.15, 0.05), 0, rng:NextNumber(-0.1, 0.1)),
			Color = Color3.fromRGB(60, 55, 78),
			Material = Enum.Material.Rock,
			Parent = zones,
		})
	end

	-- Floating rock islands with crystals, high over the plains
	for _ = 1, 9 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(140, 420)
		local base = polar(a, r, rng:NextNumber(70, 140))
		local s = rng:NextNumber(14, 30)
		deco({
			Name = "FloatingIsland",
			Size = Vector3.new(s, s * 0.4, s * 0.9),
			CFrame = CFrame.new(base) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
			Color = Color3.fromRGB(80, 75, 98),
			Material = Enum.Material.Basalt,
			Parent = zones,
		})
		wedge({
			Name = "IslandUnderside",
			Size = Vector3.new(s * 0.8, s * 0.6, s * 0.45),
			CFrame = CFrame.new(base - Vector3.new(0, s * 0.45, 0)) * CFrame.Angles(math.rad(180), rng:NextNumber(0, 6), 0),
			Color = Color3.fromRGB(70, 65, 88),
			Material = Enum.Material.Basalt,
			CanCollide = false,
			Parent = zones,
		})
		for _ = 1, 3 do
			crystal(zones, base + Vector3.new(rng:NextNumber(-s / 3, s / 3), s * 0.2, rng:NextNumber(-s / 3, s / 3)), rng, crystalColors[rng:NextInteger(1, 3)], 0.8)
		end
	end
end

-------------------------------------------------------------------------------
-- Starport lobby hub
-------------------------------------------------------------------------------

local function lamp(parent: Instance, pos: Vector3, color: Color3)
	deco({
		Name = "LampPost",
		Size = Vector3.new(0.8, 10, 0.8),
		Position = pos + Vector3.new(0, 5, 0),
		Color = Color3.fromRGB(60, 60, 80),
		Material = Enum.Material.Metal,
		Parent = parent,
	})
	local bulb = glow({
		Name = "LampBulb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2, 2, 2),
		Position = pos + Vector3.new(0, 10.6, 0),
		Color = color,
		Parent = parent,
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 18
	light.Brightness = 1.2
	light.Parent = bulb
end

local function kiosk(parent: Instance, cf: CFrame, title: string, color: Color3, promptName: string, actionText: string)
	local model = Instance.new("Model")
	model.Name = promptName .. "Kiosk"
	model.Parent = parent

	part({
		Name = "Counter",
		Size = Vector3.new(10, 4, 4),
		CFrame = cf * CFrame.new(0, 2, 0),
		Color = Color3.fromRGB(35, 35, 60),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	glow({ Name = "CounterTrim", Size = Vector3.new(10.2, 0.4, 4.2), CFrame = cf * CFrame.new(0, 4.1, 0), Color = color, Parent = model })
	for _, x in { -4.6, 4.6 } do
		deco({ Name = "Pillar", Size = Vector3.new(0.8, 9, 0.8), CFrame = cf * CFrame.new(x, 8.5, 1.5), Color = Color3.fromRGB(60, 60, 80), Material = Enum.Material.Metal, Parent = model })
	end
	local roof = deco({ Name = "Roof", Size = Vector3.new(12, 0.8, 6), CFrame = cf * CFrame.new(0, 13.4, 0.5), Color = color, Material = Enum.Material.SmoothPlastic, Parent = model })
	billboard(roof, title, UDim2.fromOffset(220, 46), Vector3.new(0, 3, 0), 140)

	local promptHost = part({
		Name = "PromptHost",
		Size = Vector3.new(1, 1, 1),
		CFrame = cf * CFrame.new(0, 3, -2.5),
		Transparency = 1,
		CanCollide = false,
		Parent = model,
	})
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = promptName -- GameClient listens for these names
	prompt.ActionText = actionText
	prompt.ObjectText = title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = promptHost
end

local function buildHub(map: Instance, rng: Random)
	local hub = Instance.new("Model")
	hub.Name = "Starport"
	hub.Parent = map

	local center = polar(HUB_ANGLE, HUB_DISTANCE, 0)
	-- -Z of this CFrame faces the crater
	local origin = CFrame.lookAt(center, Vector3.zero)

	part({
		Name = "Plaza",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, HUB_RADIUS * 2, HUB_RADIUS * 2),
		CFrame = CFrame.new(center + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(55, 58, 85),
		Material = Enum.Material.Pavement,
		Parent = hub,
	})
	glow({
		Name = "PlazaRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, HUB_RADIUS * 2 + 1.5, HUB_RADIUS * 2 + 1.5),
		CFrame = CFrame.new(center + Vector3.new(0, 0.45, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 200, 60),
		Parent = hub,
	})

	-- Centre monument: a pedestal holding a big comet sculpture
	part({
		Name = "Pedestal",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(4, 10, 10),
		CFrame = CFrame.new(center + Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(70, 70, 95),
		Material = Enum.Material.Marble,
		Parent = hub,
	})
	local sculpture = glow({
		Name = "CometSculpture",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(7, 7, 7),
		Position = center + Vector3.new(0, 10, 0),
		Color = Color3.fromRGB(255, 80, 200),
		Parent = hub,
	})
	local sculptLight = Instance.new("PointLight")
	sculptLight.Color = sculpture.Color
	sculptLight.Range = 30
	sculptLight.Brightness = 2
	sculptLight.Parent = sculpture
	for k = 1, 5 do
		glow({
			Name = "SculptureTail",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(6 - k, 6 - k, 6 - k),
			Position = center + Vector3.new(k * 1.6, 10 + k * 2.2, k * 0.8),
			Color = sculpture.Color,
			Transparency = 0.1 + k * 0.15,
			Parent = hub,
		})
	end
	billboard(sculpture, "STARPORT", UDim2.fromOffset(260, 54), Vector3.new(0, 7, 0), 260)

	-- Kiosks on the crater-facing half, each turned to face the middle of the plaza
	kiosk(hub, origin * CFrame.new(-20, 0.5, -24) * CFrame.Angles(0, math.rad(-140.3), 0), "UPGRADES", Color3.fromRGB(70, 200, 110), "OpenUpgrades", "Upgrade")
	kiosk(hub, origin * CFrame.new(20, 0.5, -24) * CFrame.Angles(0, math.rad(140.3), 0), "CUSTOMIZE", Color3.fromRGB(180, 100, 255), "OpenCustomize", "Customize")
	kiosk(hub, origin * CFrame.new(0, 0.5, -33) * CFrame.Angles(0, math.rad(180), 0), "SHOP", Color3.fromRGB(0, 176, 111), "OpenShop", "Shop")

	-- Comet Index wall at the back: one orb per rarity
	local wallCf = origin * CFrame.new(0, 0.5, 32)
	part({
		Name = "IndexWall",
		Size = Vector3.new(40, 14, 2),
		CFrame = wallCf * CFrame.new(0, 7, 0),
		Color = Color3.fromRGB(30, 30, 52),
		Material = Enum.Material.SmoothPlastic,
		Parent = hub,
	})
	local wallTop = glow({ Name = "IndexWallTrim", Size = Vector3.new(40.4, 0.5, 2.4), CFrame = wallCf * CFrame.new(0, 14.2, 0), Color = Color3.fromRGB(255, 200, 60), Parent = hub })
	billboard(wallTop, "COMET INDEX", UDim2.fromOffset(240, 44), Vector3.new(0, 3, 0), 140)
	for i, r in Config.Rarities do
		local x = -15 + (i - 1) * 6
		local orb = glow({
			Name = "IndexOrb_" .. r.Name,
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3.4, 3.4, 3.4),
			CFrame = wallCf * CFrame.new(x, 8, -1.6),
			Color = r.Color,
			Parent = hub,
		})
		billboard(orb, ("%s\n+%s/s"):format(r.Name, Config.FormatNumber(r.Rate)), UDim2.fromOffset(90, 36), Vector3.new(0, -3.4, 0), 60, false)
	end

	-- Leaderboard slots on either side of the index wall (Leaderboards builds the boards)
	local boardSlots = {
		origin * CFrame.new(-33, 12.5, 22) * CFrame.Angles(0, math.rad(-56), 0), -- both face the plaza centre
		origin * CFrame.new(33, 12.5, 22) * CFrame.Angles(0, math.rad(56), 0),
	}

	-- Lamps around the plaza edge, benches between them
	for i = 1, 10 do
		local a = (i / 10) * math.pi * 2
		local p = center + Vector3.new(math.cos(a) * (HUB_RADIUS - 2), 1, math.sin(a) * (HUB_RADIUS - 2))
		lamp(hub, p, Color3.fromRGB(255, 215, 140))
		local b = a + math.pi / 10
		local bp = center + Vector3.new(math.cos(b) * (HUB_RADIUS - 4), 1, math.sin(b) * (HUB_RADIUS - 4))
		part({
			Name = "Bench",
			Size = Vector3.new(6, 1, 2),
			CFrame = CFrame.lookAt(bp + Vector3.new(0, 1, 0), center + Vector3.new(0, 2, 0)),
			Color = Color3.fromRGB(110, 80, 60),
			Material = Enum.Material.WoodPlanks,
			Parent = hub,
		})
	end

	-- A few crystals around the plaza
	for _ = 1, 8 do
		local a = rng:NextNumber(0, math.pi * 2)
		crystal(hub, center + Vector3.new(math.cos(a) * (HUB_RADIUS + 5), 0, math.sin(a) * (HUB_RADIUS + 5)), rng, Color3.fromRGB(120, 200, 255), 1.2)
	end

	-- Move the template SpawnLocation onto the plaza (players are sent to their plot right after spawning)
	for _, d in Workspace:GetChildren() do
		if d:IsA("SpawnLocation") then
			d.CFrame = CFrame.new(center + Vector3.new(0, 1.2, -10))
			d.Transparency = 1
			d.CanCollide = false
			d.CanQuery = false
			for _, decal in d:GetDescendants() do
				if decal:IsA("Decal") then
					decal.Transparency = 1
				end
			end
		end
	end

	return {
		Center = origin,
		BoardSlots = boardSlots,
	}
end

-------------------------------------------------------------------------------
-- Observatory plots
-------------------------------------------------------------------------------

local function buildPlot(plotsFolder: Instance, index: number, angle: number)
	local pos = polar(angle, PLOT_DISTANCE, 0)
	-- -Z of this CFrame faces the crater
	local origin = CFrame.lookAt(pos, Vector3.zero)
	local half = PLOT_SIZE / 2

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

	-- Back wall
	part({
		Name = "Wall",
		Size = Vector3.new(PLOT_SIZE, 6, 2),
		CFrame = origin * CFrame.new(0, 4, half - 1),
		Color = color:Lerp(Color3.new(0, 0, 0), 0.4),
		Material = Enum.Material.Brick,
		Parent = model,
	})

	-- Side fences (posts and rails) and a front fence with a gate gap
	local fenceColor = color:Lerp(Color3.new(0, 0, 0), 0.5)
	local function fenceRun(from: Vector3, to: Vector3)
		local dir = to - from
		local len = dir.Magnitude
		local steps = math.max(1, math.floor(len / 8))
		for s = 0, steps do
			local p = from + dir * (s / steps)
			deco({ Name = "FencePost", CanCollide = true, Size = Vector3.new(0.8, 4, 0.8), CFrame = origin * CFrame.new(p + Vector3.new(0, 3, 0)), Color = fenceColor, Material = Enum.Material.Metal, Parent = model })
		end
		local mid = (from + to) / 2
		deco({
			Name = "FenceRail",
			CanCollide = true,
			Size = Vector3.new(0.4, 0.4, len),
			CFrame = origin * CFrame.lookAt(mid + Vector3.new(0, 4.4, 0), to + Vector3.new(0, 4.4, 0)),
			Color = color,
			Material = Enum.Material.Neon,
			Parent = model,
		})
	end
	fenceRun(Vector3.new(-half + 0.5, 0, half - 2), Vector3.new(-half + 0.5, 0, -half + 0.5))
	fenceRun(Vector3.new(half - 0.5, 0, half - 2), Vector3.new(half - 0.5, 0, -half + 0.5))
	fenceRun(Vector3.new(-half + 0.5, 0, -half + 0.5), Vector3.new(-9, 0, -half + 0.5))
	fenceRun(Vector3.new(9, 0, -half + 0.5), Vector3.new(half - 0.5, 0, -half + 0.5))

	-- Gate arch at the front
	for _, x in { -8, 8 } do
		part({ Name = "GatePillar", Size = Vector3.new(2, 14, 2), CFrame = origin * CFrame.new(x, 7.5, -half + 0.5), Color = Color3.fromRGB(225, 225, 235), Material = Enum.Material.SmoothPlastic, Parent = model })
	end
	glow({ Name = "GateArch", Size = Vector3.new(18, 1.2, 2.2), CFrame = origin * CFrame.new(0, 14.6, -half + 0.5), Color = color, Parent = model })
	for _, x in { -8, 8 } do
		local bulb = glow({ Name = "GateLamp", Shape = Enum.PartType.Ball, Size = Vector3.new(1.6, 1.6, 1.6), CFrame = origin * CFrame.new(x, 15.8, -half + 0.5), Color = Color3.fromRGB(255, 220, 150), Parent = model })
		local l = Instance.new("PointLight")
		l.Color = bulb.Color
		l.Range = 16
		l.Brightness = 1
		l.Parent = bulb
	end

	-- Observatory tower, dome, band and telescope in the back corner
	local towerXZ = Vector3.new(half - 7, 0, half - 7)
	part({
		Name = "Tower",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(18, 9, 9),
		CFrame = origin * CFrame.new(towerXZ + Vector3.new(0, 9, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(220, 220, 230),
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	part({
		Name = "Dome",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(12, 12, 12),
		CFrame = origin * CFrame.new(towerXZ + Vector3.new(0, 18, 0)),
		Color = Color3.fromRGB(235, 235, 245),
		Material = Enum.Material.Metal,
		Parent = model,
	})
	glow({
		Name = "DomeBand",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 12.3, 12.3),
		CFrame = origin * CFrame.new(towerXZ + Vector3.new(0, 18, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Parent = model,
	})
	part({
		Name = "Telescope",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(12, 2.2, 2.2),
		-- points toward the crater (-Z) and tilts 35 degrees up
		CFrame = origin * CFrame.new(towerXZ + Vector3.new(0, 21.4, -4.8))
			* CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(35)),
		Color = Color3.fromRGB(60, 60, 80),
		Material = Enum.Material.Metal,
		Parent = model,
	})

	-- Glowing trim around the floor
	for _, side in { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		local sx, sz = side[1], side[2]
		glow({
			Name = "Trim",
			Size = sx == 0 and Vector3.new(PLOT_SIZE, 0.3, 0.8) or Vector3.new(0.8, 0.3, PLOT_SIZE),
			CFrame = origin * CFrame.new(sx * (half - 0.4), 1.15, sz * (half - 0.4)),
			Color = color,
			Parent = model,
		})
	end

	-- Glowing path from the gate to the crater rim, with lamps every few tiles
	local pathStart = half + 4
	local pathEnd = PLOT_DISTANCE - ARENA_RADIUS - 8
	local n = 0
	for d = pathStart, pathEnd, 7 do
		n += 1
		glow({
			Name = "PathLight",
			Size = Vector3.new(2.6, 0.15, 2.6),
			CFrame = origin * CFrame.new(0, 0.08, -d),
			Color = color,
			Transparency = 0.25,
			Parent = model,
		})
		if n % 5 == 0 then
			for _, x in { -5, 5 } do
				deco({ Name = "PathPost", Size = Vector3.new(0.5, 3, 0.5), CFrame = origin * CFrame.new(x, 1.5, -d), Color = Color3.fromRGB(60, 60, 80), Material = Enum.Material.Metal, Parent = model })
				glow({ Name = "PathBulb", Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), CFrame = origin * CFrame.new(x, 3.2, -d), Color = color, Parent = model })
			end
		end
	end

	local deposit = part({
		Name = "Deposit",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 14, 14),
		CFrame = origin * CFrame.new(0, 1.2, -half + 10) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(120, 255, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.3,
		CanCollide = false,
		Parent = model,
	})
	billboard(deposit, "DROP COMETS HERE", UDim2.fromOffset(200, 40), Vector3.new(0, 5, 0), 120)
	local depositLight = Instance.new("PointLight")
	depositLight.Color = Color3.fromRGB(120, 255, 255)
	depositLight.Range = 16
	depositLight.Brightness = 1.5
	depositLight.Parent = deposit

	-- Pads: up to 3 rows of 4 behind the deposit (leaves the back corners free for upgrade machinery)
	local pads = {}
	for i = 1, Config.MaxPads do
		local row = (i - 1) // 4
		local col = (i - 1) % 4
		local pad = part({
			Name = "Pad" .. i,
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1, 8, 8),
			CFrame = origin * CFrame.new(-24 + col * 12, 1.5, -2 + row * 11) * CFrame.Angles(0, 0, math.rad(90)),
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
		CFrame = origin * CFrame.new(0, 20, -half + 0.5),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = model,
	})
	-- Empty plots stay unlabeled so the skyline isn't cluttered; GameServer sets the owner's name
	local sign = billboard(signAnchor, "", UDim2.fromOffset(240, 40), Vector3.zero, 150, false)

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

	-- Phase 2 hooks: upgrade visuals and customization will build into these
	local upgradeFolder = Instance.new("Folder")
	upgradeFolder.Name = "UpgradeVisuals"
	upgradeFolder.Parent = model

	return {
		Index = index,
		Model = model,
		Origin = origin,
		Color = color,
		Deposit = deposit,
		Pads = pads,
		Sign = sign,
		Shield = shield,
		Visuals = visuals,
		UpgradeVisuals = upgradeFolder,
		Spawn = origin * CFrame.new(0, 4, -half + 18),
	}
end

-------------------------------------------------------------------------------
-- Build
-------------------------------------------------------------------------------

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

	local rng = Random.new(42)

	part({
		Name = "Ground",
		Size = Vector3.new(WORLD_RADIUS * 2 + 200, 4, WORLD_RADIUS * 2 + 200),
		Position = Vector3.new(0, -2, 0),
		Color = Color3.fromRGB(72, 74, 98),
		Material = Enum.Material.Slate,
		Parent = map,
	})

	local plotAngles = {}
	for index = 1, Config.PlotCount do
		plotAngles[index] = ((index - 1) / Config.PlotCount) * math.pi * 2
	end

	buildSky(map)
	buildCrater(map, rng, plotAngles)
	buildZones(map, rng, plotAngles)
	local hub = buildHub(map, rng)

	local cometsFolder = Instance.new("Folder")
	cometsFolder.Name = "Comets"
	cometsFolder.Parent = Workspace

	local plotsFolder = Instance.new("Folder")
	plotsFolder.Name = "Plots"
	plotsFolder.Parent = Workspace

	local plots = {}
	for index = 1, Config.PlotCount do
		plots[index] = buildPlot(plotsFolder, index, plotAngles[index])
	end

	return {
		ArenaRadius = ARENA_RADIUS,
		CoreRadius = 13,
		Comets = cometsFolder,
		Plots = plots,
		Hub = hub,
	}
end

return MapBuilder
