-- Fragments (ModuleScript in ServerScriptService.Systems)
-- Small glowing pickups scattered around the crater (Config.Fragments). Touch one for a few
-- seconds of your income; it comes back somewhere else after Respawn seconds.

local Players = game:GetService("Players")

local Fragments = {}

local ctx

local function spawnOne()
	local cfg = ctx.Config.Fragments
	local r, a = math.sqrt(math.random()) * ctx.Map.ArenaRadius * 0.85, math.random() * math.pi * 2
	local part = Instance.new("Part")
	part.Name = "Fragment"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(1.4, 1.4, 1.4)
	part.Position = Vector3.new(math.cos(a) * r, 2, math.sin(a) * r)
	part.Anchored, part.CanCollide, part.CanQuery = true, false, false
	part.Material = Enum.Material.Neon
	part.Color = Color3.fromRGB(170, 220, 255)
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness = part.Color, 8, 1.5
	light.Parent = part
	local taken = false
	part.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		local profile = player and ctx.PlayerData.Get(player)
		if taken or not profile then
			return
		end
		taken = true
		part:Destroy()
		local pay = math.max(cfg.Min, math.floor(ctx.IncomeRate(profile.Data) * cfg.Seconds))
		ctx.Earn(profile.Data, pay)
		ctx.Fx:FireClient(player, "Fragment", part.Position, pay)
		task.delay(cfg.Respawn, spawnOne)
	end)
	part.Parent = ctx.Map.Comets
end

function Fragments.Init(c)
	ctx = c
end

function Fragments.Start()
	for _ = 1, ctx.Config.Fragments.Count do
		spawnOne()
	end
end

return Fragments
