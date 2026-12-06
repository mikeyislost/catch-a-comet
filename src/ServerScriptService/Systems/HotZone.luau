-- HotZone (ModuleScript in ServerScriptService.Systems)
-- Halfway between showers, a red ring where lucky meteors keep landing (Config.HotZone).

local HotZone = {}

local ctx

local function startHotZone()
	local hz = ctx.Config.HotZone
	local Map = ctx.Map
	local a, r = math.random() * math.pi * 2, Map.ArenaRadius * (0.3 + 0.45 * math.random())
	local center = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
	local ring = Instance.new("Part")
	ring.Name = "HotZone"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.3, hz.Radius * 2 + 4, hz.Radius * 2 + 4)
	ring.CFrame = CFrame.new(center + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored, ring.CanCollide, ring.CanQuery, ring.CanTouch = true, false, false, false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(255, 90, 40)
	ring.Transparency = 0.6
	local column = ring:Clone()
	column.Name = "HotZoneColumn"
	column.Size = Vector3.new(160, hz.Radius * 2, hz.Radius * 2)
	column.CFrame = CFrame.new(center + Vector3.new(0, 80, 0)) * CFrame.Angles(0, 0, math.rad(90))
	column.Transparency = 0.88
	column.Parent = ring
	ring.Parent = Map.Comets
	ctx.NotifyAll(("HOT ZONE! Lucky meteors are landing in the red ring for %d s!"):format(hz.Duration), "Big")
	for _ = 1, math.floor(hz.Duration / hz.Every) do
		local ra, rr = math.random() * math.pi * 2, math.sqrt(math.random()) * hz.Radius
		ctx.SpawnComet(hz.Luck, true, nil, center + Vector3.new(math.cos(ra) * rr, 2.5, math.sin(ra) * rr))
		task.wait(hz.Every)
	end
	ring:Destroy()
end

function HotZone.Init(c)
	ctx = c
	ctx.AdminApi.StartHotZone = startHotZone
end

function HotZone.Start()
	local hz = ctx.Config.HotZone
	task.wait(hz.Offset)
	while true do
		if not ctx.AdminApi.DropsPaused then
			startHotZone()
		end
		task.wait(hz.Interval - hz.Duration)
	end
end

return HotZone
