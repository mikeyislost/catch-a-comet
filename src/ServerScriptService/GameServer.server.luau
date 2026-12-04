-- GameServer (Script in ServerScriptService)
-- Catch a Comet: comets fall into the crater, players grab them, carry them home,
-- and earn Stardust. Carriers can be bonked, bases can be raided unless shielded.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local MapBuilder = require(script.Parent:WaitForChild("MapBuilder"))

local Map = MapBuilder.Build()
require(script.Parent:WaitForChild("Leaderboards")).Start(Map.Hub and Map.Hub.BoardSlots)

-------------------------------------------------------------------------------
-- Remotes
-------------------------------------------------------------------------------

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
remotes.Parent = ReplicatedStorage

local function makeRemote(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end

local Notify = makeRemote("Notify")             -- server -> client: (text, kind?)
local Fx = makeRemote("Fx")                     -- server -> client: (kind, position?, color?)
local Knockback = makeRemote("Knockback")       -- server -> client: (velocity)
local OfflinePopup = makeRemote("OfflinePopup") -- server -> client: (amount)
local Request = makeRemote("Request")           -- client -> server: (action)

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------

local plotOwners = {} -- [plotIndex] = Player
local playerPlot = {} -- [Player] = plot table from MapBuilder
local carrying = {}   -- [Player] = comet Part
local bonkReady = {}  -- [Player] = os.clock() when the bonker can swing again
local freeShieldUntil = {} -- [Player] = unix time
local freeShieldReady = {} -- [Player] = unix time
local arenaCometCount = 0

local function now(): number
	return os.time()
end

local function notifyAll(text: string, kind: string?)
	Notify:FireAllClients(text, kind)
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function getRoot(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function upLevel(data, key: string): number
	return (data.Upgrades and data.Upgrades[key]) or 0
end

local function observatoryLevel(data): number
	local total = 0
	for _, def in Config.Upgrades do
		total += upLevel(data, def.Key)
	end
	return total
end

local function incomeRate(data): number
	local total = 0
	for _, rarityName in data.Comets do
		total += Config.GetRarity(rarityName).Rate
	end
	-- Stardust Refinery: +10% per level
	-- Rebirth: +25% per rebirth (additive)
	return total * (1 + 0.1 * upLevel(data, "Refinery")) * (1 + Config.RebirthBonus * (data.Rebirths or 0))
end

-- Cosmetics data helpers --------------------------------------------------------

local function cosmeticsOf(data)
	data.Cosmetics = data.Cosmetics or { Owned = {}, Equipped = {} }
	data.Cosmetics.Owned = data.Cosmetics.Owned or {}
	data.Cosmetics.Equipped = data.Cosmetics.Equipped or {}
	return data.Cosmetics
end

local function equipped(data, category: string): string
	local key = cosmeticsOf(data).Equipped[category]
	if key and Config.GetCosmetic(category, key) then
		return key
	end
	return Config.DefaultCosmetic(category)
end

local function owns(data, category: string, key: string): boolean
	if key == Config.DefaultCosmetic(category) then
		return true
	end
	return cosmeticsOf(data).Owned[category .. "." .. key] == true
end

-- "Theme.Lunar" -> "Theme", "Lunar"
local function parseCosmeticId(id: unknown): (string?, string?)
	if type(id) ~= "string" then
		return nil, nil
	end
	return string.match(id, "^(%w+)%.(%w+)$")
end

-- Carry-trail cosmetic: particles that stream behind the comet you're carrying
local function addCarryTrail(comet: BasePart, key: string)
	local e = Instance.new("ParticleEmitter")
	e.Name = "CarryTrail"
	e.LightEmission = 1
	e.Speed = NumberRange.new(0.5, 1.5)
	e.SpreadAngle = Vector2.new(25, 25)
	e.EmissionDirection = Enum.NormalId.Bottom
	if key == "Sparkles" then
		e.Color = ColorSequence.new(Color3.new(1, 1, 1))
		e.Size = NumberSequence.new(0.5, 0)
		e.Lifetime = NumberRange.new(0.8, 1.4)
		e.Rate = 40
	elseif key == "Stardust" then
		e.Color = ColorSequence.new(Color3.fromRGB(255, 210, 90))
		e.Size = NumberSequence.new(0.8, 0.1)
		e.Lifetime = NumberRange.new(2, 3)
		e.Rate = 70
		e.Drag = 1
	else -- Rainbow
		e.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 60, 60)),
			ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 160, 40)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 240, 60)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(80, 230, 100)),
			ColorSequenceKeypoint.new(0.8, Color3.fromRGB(70, 150, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 90, 255)),
		})
		e.Size = NumberSequence.new(0.7, 0)
		e.Lifetime = NumberRange.new(1.5, 2.2)
		e.Rate = 80
	end
	e.Parent = comet
end

local function shieldDuration(data): number
	return Config.FreeShieldDuration + 10 * upLevel(data, "ShieldGen")
end

local function shieldCooldown(data): number
	return math.max(30, Config.FreeShieldCooldown - 15 * upLevel(data, "ShieldGen"))
end

local function canRebirth(data): boolean
	return observatoryLevel(data) >= Config.RebirthMinObsLevel and data.Pads >= Config.RebirthMinPads
end

-- Every Stardust gain goes through here so lifetime earnings (the leaderboard stat) stay right.
-- Spending only lowers Stardust, never TotalEarned.
local function earn(data, amount: number)
	data.Stardust += amount
	data.TotalEarned = (data.TotalEarned or 0) + amount
end

local function isShielded(player: Player): boolean
	local profile = PlayerData.Get(player)
	if profile and profile.Data.ShieldUntil > now() then
		return true
	end
	return (freeShieldUntil[player] or 0) > now()
end

local function discoveredString(data): string
	local names = {}
	for _, r in Config.Rarities do
		if data.Discovered[r.Name] then
			table.insert(names, r.Name)
		end
	end
	return table.concat(names, ",")
end

local function refreshAttributes(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	local plot = playerPlot[player]

	player:SetAttribute("Rate", incomeRate(data))
	player:SetAttribute("SpeedLevel", data.SpeedLevel)
	player:SetAttribute("Pads", data.Pads)
	player:SetAttribute("CometCount", #data.Comets)
	player:SetAttribute("ShieldUntil", math.max(data.ShieldUntil, freeShieldUntil[player] or 0))
	player:SetAttribute("FreeShieldReadyAt", freeShieldReady[player] or 0)
	player:SetAttribute("StarterPackBought", data.StarterPackBought)
	player:SetAttribute("TutorialDone", data.TutorialDone)
	player:SetAttribute("BoostUntil", data.SpeedBoostUntil)
	player:SetAttribute("Discovered", discoveredString(data))
	player:SetAttribute("Carrying", carrying[player] ~= nil)
	player:SetAttribute("PlotIndex", plot and plot.Index or 0)
	player:SetAttribute("TotalEarned", math.floor(data.TotalEarned or 0))
	for _, def in Config.Upgrades do
		player:SetAttribute("Up_" .. def.Key, upLevel(data, def.Key))
	end
	player:SetAttribute("ObsLevel", observatoryLevel(data))
	-- Cosmetics and settings, for the Customize and Settings menus
	local cos = cosmeticsOf(data)
	for _, cat in Config.CosmeticCategories do
		player:SetAttribute("Cos_" .. cat.Key, equipped(data, cat.Key))
	end
	local owned = {}
	for id in cos.Owned do
		table.insert(owned, id)
	end
	player:SetAttribute("CosOwned", table.concat(owned, ","))
	data.Settings = data.Settings or {}
	player:SetAttribute("Set_HighDetail", data.Settings.HighDetail)
	player:SetAttribute("Set_Sfx", data.Settings.Sfx)
	-- Rebirth info for the confirm dialog, the player list and the head tag
	local rebirths = data.Rebirths or 0
	player:SetAttribute("Rebirths", rebirths)
	player:SetAttribute("RebirthCost", Config.RebirthCost(rebirths))
	player:SetAttribute("RebirthReady", canRebirth(data))
	local rebirthStat = player:FindFirstChild("leaderstats") and player.leaderstats:FindFirstChild("Rebirths")
	if rebirthStat then
		(rebirthStat :: IntValue).Value = rebirths
	end
	local head = player.Character and player.Character:FindFirstChild("Head")
	if head and rebirths > 0 then
		local tag = head:FindFirstChild("RebirthTag") :: BillboardGui?
		if not tag then
			local newTag = Instance.new("BillboardGui")
			newTag.Name = "RebirthTag"
			newTag.Size = UDim2.fromOffset(80, 26)
			newTag.StudsOffset = Vector3.new(0, 2.6, 0)
			newTag.MaxDistance = 80
			local text = Instance.new("TextLabel")
			text.Name = "Text"
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.TextScaled = true
			text.Font = Enum.Font.GothamBlack
			text.TextColor3 = Color3.fromRGB(200, 120, 255)
			text.TextStrokeTransparency = 0.2
			text.Parent = newTag
			newTag.Parent = head
			tag = newTag
		end
		((tag :: BillboardGui):FindFirstChild("Text") :: TextLabel).Text = ("Rebirth %d"):format(rebirths)
	end

	local leaderstats = player:FindFirstChild("leaderstats")
	local stardust = leaderstats and leaderstats:FindFirstChild("Stardust")
	if stardust then
		(stardust :: NumberValue).Value = math.floor(data.Stardust)
	end
end

local function applySpeed(player: Player)
	local profile = PlayerData.Get(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not profile or not humanoid then
		return
	end
	local data = profile.Data
	local speed = Config.BaseWalkSpeed + data.SpeedLevel * Config.SpeedPerLevel
	if data.SpeedBoostUntil > now() then
		speed += data.SpeedBoostAmount
	end
	if carrying[player] then
		-- Tractor Beam: +5% carry speed per level (never faster than walking)
		speed *= math.min(1, Config.CarrySpeedMultiplier + 0.05 * upLevel(data, "Tractor"))
	end
	-- Alarm Turret: intruders standing on someone else's base are slowed
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		for owner, plot in playerPlot do
			if owner ~= player then
				local ownerProfile = PlayerData.Get(owner)
				local alarm = ownerProfile and upLevel(ownerProfile.Data, "Alarm") or 0
				if alarm > 0 then
					local rel = plot.Origin:PointToObjectSpace(root.Position)
					if math.abs(rel.X) < 32 and math.abs(rel.Z) < 32 then
						speed *= 1 - 0.08 * alarm
					end
				end
			end
		end
	end
	humanoid.WalkSpeed = speed
end

local function addStardust(player: Player, amount: number)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	earn(profile.Data, amount)
	refreshAttributes(player)
end

-------------------------------------------------------------------------------
-- Comet parts
-------------------------------------------------------------------------------

local function rollRarity(luck: number): string
	local total = 0
	local weights = {}
	for i, r in Config.Rarities do
		local w = r.Weight
		if i >= 3 then
			w *= luck
		end
		weights[i] = w
		total += w
	end
	local roll = math.random() * total
	for i, r in Config.Rarities do
		roll -= weights[i]
		if roll <= 0 then
			return r.Name
		end
	end
	return Config.Rarities[1].Name
end

local function makeComet(rarityName: string): Part
	local rarity = Config.GetRarity(rarityName)
	local comet = Instance.new("Part")
	comet.Name = "Comet"
	comet.Shape = Enum.PartType.Ball
	comet.Size = Vector3.new(3.5, 3.5, 3.5) * (1 + (Config.RarityIndex(rarityName) - 1) * 0.12)
	comet.Material = Enum.Material.Neon
	comet.Color = rarity.Color
	comet.Anchored = true
	comet.CanCollide = false
	comet.CastShadow = false
	comet:SetAttribute("Rarity", rarityName)

	local light = Instance.new("PointLight")
	light.Color = rarity.Color
	light.Range = 14
	light.Brightness = 2
	light.Parent = comet

	local trail = Instance.new("ParticleEmitter")
	trail.Name = "Sparkles"
	trail.Color = ColorSequence.new(rarity.Color)
	trail.LightEmission = 1
	trail.Size = NumberSequence.new(0.4, 0)
	trail.Lifetime = NumberRange.new(0.5, 1)
	trail.Rate = 10 + Config.RarityIndex(rarityName) * 8
	trail.Speed = NumberRange.new(1, 3)
	trail.SpreadAngle = Vector2.new(180, 180)
	trail.Parent = comet

	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(140, 44)
	gui.StudsOffset = Vector3.new(0, 3.5, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 80
	gui.Parent = comet

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = rarity.Color
	label.TextStrokeTransparency = 0.2
	label.Text = ("%s\n+%s/s"):format(rarityName, Config.FormatNumber(rarity.Rate))
	label.Parent = gui

	return comet
end

local function addPrompt(comet: Part, actionText: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = comet:GetAttribute("Rarity") .. " Comet"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = comet
	return prompt
end

-- Observatory dome meshes (Eli's CAC_Dome_T1..T3 in ServerStorage.DomeMeshes) swap tiers
-- as Observatory Level rises. Each is ~1-4k triangles, so no High Detail fallback needed.
local DOME_TEMPLATES = game:GetService("ServerStorage"):FindFirstChild("DomeMeshes")
local DOME_TIER_LEVELS = { 0, 10, 25 } -- Observatory Level needed for tier 1, 2, 3

local function domeTierFor(level: number): number
	local tier = 1
	for i, need in DOME_TIER_LEVELS do
		if level >= need then
			tier = i
		end
	end
	return tier
end

-- Replaces the plot's "Dome" part with the tier's mesh (keeps its current colour/material)
local function setDomeTier(plot, tier: number): boolean
	local template = DOME_TEMPLATES and DOME_TEMPLATES:FindFirstChild("T" .. tier) :: BasePart?
	local current = plot.Model:FindFirstChild("Dome") :: BasePart?
	if not template or (current and current:GetAttribute("Tier") == tier) then
		return false
	end
	local dome = template:Clone()
	dome.Name = "Dome"
	dome:SetAttribute("Tier", tier)
	dome:SetAttribute("Height", template.Size.Y)
	-- base sits on top of the tower (top at y = 18), opening faces the crater (-Z)
	dome.CFrame = plot.Origin * CFrame.new(25, 18 + template.Size.Y / 2, 25)
	if current then
		dome.Color = current.Color
		dome.Material = current.Material
		dome.Transparency = current.Transparency
		current:Destroy()
	else
		dome.Color = Color3.fromRGB(235, 235, 245)
		dome.Material = Enum.Material.Metal
	end
	dome.Parent = plot.Model
	return true
end

for _, plot in Map.Plots do
	setDomeTier(plot, 1)
end

-- Forward declarations
local pickUp
local renderPlot
local renderUpgradeVisuals
local applyCosmetics
local resetCosmetics
local refreshBaseExtras -- tycoon buy buttons + Comet Index wall (defined further down)

-- Recolour a comet in place (used by the Telescope upgrade)
local function retintComet(comet: Part, rarityName: string)
	local rarity = Config.GetRarity(rarityName)
	comet:SetAttribute("Rarity", rarityName)
	comet.Color = rarity.Color
	comet.Size = Vector3.new(3.5, 3.5, 3.5) * (1 + (Config.RarityIndex(rarityName) - 1) * 0.12)
	local light = comet:FindFirstChildOfClass("PointLight")
	if light then
		light.Color = rarity.Color
	end
	local sparkles = comet:FindFirstChild("Sparkles")
	if sparkles then
		(sparkles :: ParticleEmitter).Color = ColorSequence.new(rarity.Color)
	end
	local gui = comet:FindFirstChildOfClass("BillboardGui")
	local label = gui and gui:FindFirstChildOfClass("TextLabel")
	if label then
		label.TextColor3 = rarity.Color
		label.Text = ("%s\n+%s/s"):format(rarityName, Config.FormatNumber(rarity.Rate))
	end
	local prompt = comet:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.ObjectText = rarityName .. " Comet"
	end
end

local function scheduleDespawn(comet: Part)
	local token = (comet:GetAttribute("DespawnToken") or 0) + 1
	comet:SetAttribute("DespawnToken", token)
	task.delay(Config.CometLifetime, function()
		if comet.Parent and comet:GetAttribute("State") == "Arena" and comet:GetAttribute("DespawnToken") == token then
			arenaCometCount -= 1
			comet:Destroy()
		end
	end)
end

local function placeInArena(comet: Part, position: Vector3)
	comet.Anchored = true
	comet.CFrame = CFrame.new(position)
	comet:SetAttribute("State", "Arena")
	comet.Parent = Map.Comets

	local prompt = comet:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		prompt = addPrompt(comet, "Grab")
		prompt.Triggered:Connect(function(player)
			pickUp(player, comet)
		end)
	end
	prompt.Enabled = true
	scheduleDespawn(comet)
end

local function randomArenaPoint(rarityName: string?): Vector3
	-- Rare-or-better comets favour the glowing impact core in the middle of the crater
	if rarityName and Map.CoreRadius and Config.RarityIndex(rarityName) >= 3 and math.random() < (Config.CoreChance or 0) then
		local rc = math.sqrt(math.random()) * Map.CoreRadius
		local ac = math.random() * math.pi * 2
		return Vector3.new(math.cos(ac) * rc, 2.5, math.sin(ac) * rc)
	end
	local r = math.sqrt(math.random()) * Map.ArenaRadius * 0.85
	local a = math.random() * math.pi * 2
	return Vector3.new(math.cos(a) * r, 2.5, math.sin(a) * r)
end

local function spawnComet(luck: number, ignoreCap: boolean?)
	if not ignoreCap and arenaCometCount >= Config.MaxCometsInArena then
		return
	end
	arenaCometCount += 1

	local rarityName = rollRarity(luck)
	local rarity = Config.GetRarity(rarityName)
	local target = randomArenaPoint(rarityName)

	-- Satellite Uplink: early ping for rare drops (Lv1 Legendary+, Lv2 Epic+, Lv3 Rare+)
	local idx = Config.RarityIndex(rarityName)
	for player, profile in PlayerData.All() do
		local uplink = upLevel(profile.Data, "Uplink")
		if uplink > 0 and player.Parent and idx >= 6 - uplink then
			Fx:FireClient(player, "Uplink", target, rarity.Color)
			Notify:FireClient(player, ("Uplink: a %s comet is about to land!"):format(string.upper(rarityName)), "Good")
		end
	end

	-- Landing marker: players see where it will hit and race for it
	local marker = Instance.new("Part")
	marker.Name = "LandingMarker"
	marker.Shape = Enum.PartType.Cylinder
	marker.Size = Vector3.new(0.2, 9, 9)
	marker.CFrame = CFrame.new(target.X, 0.2, target.Z) * CFrame.Angles(0, 0, math.rad(90))
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.Material = Enum.Material.Neon
	marker.Color = Color3.fromRGB(255, 70, 70)
	marker.Transparency = 0.35
	marker.Parent = Map.Comets
	TweenService:Create(
		marker,
		TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Transparency = 0.8 }
	):Play()

	task.delay(Config.LandingWarning - 0.6, function()
		local comet = makeComet(rarityName)
		comet.CFrame = CFrame.new(target + Vector3.new(30, 160, 20))
		comet:SetAttribute("State", "Falling")
		comet.Parent = Map.Comets
		local fall = TweenService:Create(comet, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = CFrame.new(target),
		})
		fall:Play()
		fall.Completed:Wait()
		marker:Destroy()

		local boom = Instance.new("Explosion")
		boom.Position = target
		boom.BlastRadius = 6
		boom.BlastPressure = 0
		boom.DestroyJointRadiusPercent = 0
		boom.Parent = Workspace

		Fx:FireAllClients("Impact", target, rarity.Color)
		placeInArena(comet, target)

		if Config.RarityIndex(rarityName) >= 5 then
			notifyAll(("A %s comet just landed in the crater!"):format(string.upper(rarityName)), "Big")
		end
	end)
end

-------------------------------------------------------------------------------
-- Carrying
-------------------------------------------------------------------------------

local function attachToPlayer(player: Player, comet: Part): boolean
	local root = getRoot(player)
	if not root then
		return false
	end
	local prompt = comet:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = false
	end
	comet:SetAttribute("State", "Carried")
	comet:SetAttribute("Carrier", player.UserId)
	comet.Massless = true
	comet.CFrame = root.CFrame * CFrame.new(0, 4.5, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Name = "CarryWeld"
	weld.Part0 = root
	weld.Part1 = comet
	weld.Parent = comet
	comet.Anchored = false
	comet.Parent = Map.Comets

	-- Carry-trail cosmetic
	local trailProfile = PlayerData.Get(player)
	local trailKey = trailProfile and equipped(trailProfile.Data, "Trail") or "None"
	if trailKey ~= "None" and not comet:FindFirstChild("CarryTrail") then
		addCarryTrail(comet, trailKey)
	end

	carrying[player] = comet
	applySpeed(player)
	refreshAttributes(player)
	Fx:FireClient(player, "Pickup", comet.Position, comet.Color)
	return true
end

function pickUp(player: Player, comet: Part)
	if carrying[player] then
		Notify:FireClient(player, "You can only carry one comet at a time!")
		return
	end
	if comet:GetAttribute("State") ~= "Arena" then
		return
	end
	if attachToPlayer(player, comet) then
		arenaCometCount -= 1
		-- Telescope: +3% per level to bump the comet up one rarity
		local profile = PlayerData.Get(player)
		local tele = profile and upLevel(profile.Data, "Telescope") or 0
		local idx = Config.RarityIndex(comet:GetAttribute("Rarity"))
		if tele > 0 and idx < #Config.Rarities and math.random() < 0.03 * tele then
			local better = Config.Rarities[idx + 1].Name
			retintComet(comet, better)
			Fx:FireClient(player, "Pickup", comet.Position, comet.Color)
			Notify:FireClient(player, ("Telescope boost! It's actually a %s comet!"):format(string.upper(better)), "Good")
		end
	end
end

local function dropComet(player: Player)
	local comet = carrying[player]
	if not comet then
		return
	end
	carrying[player] = nil

	local weld = comet:FindFirstChild("CarryWeld")
	if weld then
		weld:Destroy()
	end
	local carryTrail = comet:FindFirstChild("CarryTrail")
	if carryTrail then
		carryTrail:Destroy()
	end
	comet:SetAttribute("Carrier", nil)

	if not comet.Parent then
		return
	end

	-- Drop it on the ground where the carrier was
	local pos = comet.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { Map.Comets }
	if player.Character then
		table.insert(ignore, player.Character)
	end
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(pos, Vector3.new(0, -50, 0), params)
	local groundY = hit and hit.Position.Y or 0
	arenaCometCount += 1
	placeInArena(comet, Vector3.new(pos.X, groundY + 2.5, pos.Z))

	applySpeed(player)
	refreshAttributes(player)
end

-------------------------------------------------------------------------------
-- Bases
-------------------------------------------------------------------------------

local function sellValue(rarityName: string): number
	return Config.GetRarity(rarityName).Rate * Config.ReplaceSellSeconds
end

-- Adds a comet to a player's base. Returns a message for the player.
local function storeComet(player: Player, rarityName: string): string
	local profile = PlayerData.Get(player)
	if not profile then
		return ""
	end
	local data = profile.Data
	data.Discovered[rarityName] = true

	if #data.Comets < data.Pads then
		table.insert(data.Comets, rarityName)
		return ("%s comet stored! +%s Stardust/s"):format(rarityName, Config.FormatNumber(Config.GetRarity(rarityName).Rate))
	end

	-- Base full: keep the better comet, sell the worse one
	local worstIndex, worstRate = 1, math.huge
	for i, name in data.Comets do
		local rate = Config.GetRarity(name).Rate
		if rate < worstRate then
			worstIndex, worstRate = i, rate
		end
	end

	if Config.GetRarity(rarityName).Rate > worstRate then
		local sold = data.Comets[worstIndex]
		data.Comets[worstIndex] = rarityName
		earn(data, sellValue(sold))
		return ("Base full! Swapped out a %s for %s Stardust. Buy more pads in Upgrades."):format(
			sold,
			Config.FormatNumber(sellValue(sold))
		)
	end

	earn(data, sellValue(rarityName))
	return ("Base full! Sold the %s for %s Stardust. Buy more pads in Upgrades."):format(
		rarityName,
		Config.FormatNumber(sellValue(rarityName))
	)
end

local function deposit(player: Player)
	local comet = carrying[player]
	if not comet then
		return
	end
	carrying[player] = nil
	local rarityName = comet:GetAttribute("Rarity") :: string
	comet:Destroy()

	local message = storeComet(player, rarityName)
	renderPlot(player)
	applySpeed(player)
	refreshAttributes(player)

	local plot = playerPlot[player]
	Fx:FireClient(player, "Deposit", plot and plot.Deposit.Position, Config.GetRarity(rarityName).Color)
	Notify:FireClient(player, message, "Good")

	if Config.RarityIndex(rarityName) >= 4 then
		local article = string.find(rarityName, "^[AEIOU]") and "an" or "a"
		notifyAll(("%s brought home %s %s comet!"):format(player.DisplayName, article, string.upper(rarityName)), "Big")
	end
end

local function trySteal(thief: Player, owner: Player, padIndex: number, expected: string)
	-- Every rejection tells the thief why, so a steal never silently "does nothing"
	local function reject(reason: string, message: string)
		print(("[Steal] %s -> %s pad %d (%s): %s"):format(thief.Name, owner.Name, padIndex, expected, reason))
		Notify:FireClient(thief, message, "Bad")
	end
	if thief == owner then
		reject("own comet", "That's your own comet!")
		return
	end
	if not owner.Parent then
		reject("owner left", "That observatory's owner has left.")
		return
	end
	if carrying[thief] then
		reject("already carrying", "You can only carry one comet at a time!")
		return
	end
	if isShielded(owner) then
		reject("shielded", "Their shield is up! Come back later.")
		return
	end
	if not getRoot(thief) then
		reject("thief dead", "You can't steal right now.")
		return
	end
	local profile = PlayerData.Get(owner)
	if not profile then
		reject("no owner profile", "Their base is still loading. Try again.")
		return
	end
	if profile.Data.Comets[padIndex] ~= expected then
		reject("pad changed", "That comet just moved. Try again!")
		renderPlot(owner)
		return
	end
	print(("[Steal] %s stole %s from %s pad %d"):format(thief.Name, expected, owner.Name, padIndex))

	table.remove(profile.Data.Comets, padIndex)
	renderPlot(owner)
	refreshAttributes(owner)

	local comet = makeComet(expected)
	comet:SetAttribute("StolenFrom", owner.UserId)
	if not attachToPlayer(thief, comet) then
		-- Thief died mid-steal: put it back
		table.insert(profile.Data.Comets, expected)
		renderPlot(owner)
		refreshAttributes(owner)
		comet:Destroy()
		return
	end

	Notify:FireClient(owner, ("%s stole your %s comet! Bonk them before they get home!"):format(thief.DisplayName, expected), "Bad")
	Fx:FireClient(owner, "Alarm")
	Notify:FireClient(thief, "Run! Get it home before they bonk you!", "Good")
end

function renderPlot(player: Player)
	local plot = playerPlot[player]
	local profile = PlayerData.Get(player)
	if not plot or not profile then
		return
	end
	local data = profile.Data

	plot.Visuals:ClearAllChildren()

	for i, pad in plot.Pads do
		local unlocked = i <= data.Pads
		pad.Transparency = unlocked and 0 or 0.6
		local lock = pad:FindFirstChild("LockLabel", true)
		if lock then
			(lock :: TextLabel).Visible = not unlocked
		end

		local rarityName = data.Comets[i]
		if rarityName then
			local comet = makeComet(rarityName)
			comet.CFrame = CFrame.new(pad.Position + Vector3.new(0, 3, 0))
			comet:SetAttribute("State", "Placed")
			-- Smaller, short-range labels so a full base doesn't stack text over itself
			local tag = comet:FindFirstChildOfClass("BillboardGui")
			if tag then
				tag.Size = UDim2.fromOffset(90, 30)
				tag.MaxDistance = 35
				tag.AlwaysOnTop = false
			end
			comet.Parent = plot.Visuals
			TweenService:Create(
				comet,
				TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ CFrame = comet.CFrame + Vector3.new(0, 1, 0) }
			):Play()

			local prompt = addPrompt(comet, "Steal")
			prompt.HoldDuration = 1.5 -- stealing takes a moment, giving the owner time to react
			prompt:SetAttribute("OwnerUserId", player.UserId)
			local padIndex = i
			prompt.Triggered:Connect(function(thief)
				trySteal(thief, player, padIndex, rarityName)
			end)
		end
	end

	renderUpgradeVisuals(player)
	applyCosmetics(player)
	refreshBaseExtras(player)
end

local function clearPlot(plot)
	setDomeTier(plot, 1)
	resetCosmetics(plot)
	refreshBaseExtras(nil, plot)
	plot.Visuals:ClearAllChildren()
	if plot.UpgradeVisuals then
		plot.UpgradeVisuals:ClearAllChildren()
	end
	local tel = plot.Model:FindFirstChild("Telescope")
	if tel then
		tel.Size = Vector3.new(12, 2.2, 2.2)
		tel.Color = Color3.fromRGB(60, 60, 80)
	end
	plot.Sign.Text = ""
	plot.Shield.Transparency = 1
	for _, pad in plot.Pads do
		pad.Transparency = 0.6
		local lock = pad:FindFirstChild("LockLabel", true)
		if lock then
			(lock :: TextLabel).Visible = true
		end
	end
end

-------------------------------------------------------------------------------
-- Observatory upgrade visuals (rebuilt whenever a level changes)
-------------------------------------------------------------------------------

local function vpart(folder: Instance, props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = folder
	return p
end

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's X axis upright

-- Which upgrade-visual parts "build in" (scale up from nothing) when that upgrade is bought
local BUILD_PREFIXES = {
	Telescope = { "TelescopeLens" },
	Refinery = { "Refinery" },
	Vault = { "Vault" },
	ShieldGen = { "Shield" },
	Alarm = { "Turret", "AlarmLight" },
	Tractor = { "Dish" },
	Uplink = { "Satellite", "SolarPanel", "SatLight" },
}

function renderUpgradeVisuals(player: Player, animateKey: string?)
	local plot = playerPlot[player]
	local profile = PlayerData.Get(player)
	if not plot or not profile or not plot.UpgradeVisuals then
		return
	end
	local data = profile.Data
	local folder = plot.UpgradeVisuals
	folder:ClearAllChildren()
	local o: CFrame = plot.Origin
	local accent: Color3 = plot.Color or Color3.fromRGB(120, 200, 255)
	local metal = Color3.fromRGB(200, 200, 215)
	local dark = Color3.fromRGB(55, 55, 75)

	-- Dome tier follows Observatory Level (T1 Lv 0-9, T2 Lv 10-24, T3 Lv 25+)
	local oldDome = plot.Model:FindFirstChild("Dome")
	local oldTier = oldDome and oldDome:GetAttribute("Tier") or 1
	local tier = domeTierFor(observatoryLevel(data))
	if setDomeTier(plot, tier) and tier > oldTier then
		local newDome = plot.Model:FindFirstChild("Dome") :: BasePart?
		if newDome then
			local target = newDome.Size
			newDome.Size = target * 0.05
			TweenService:Create(newDome, TweenInfo.new(0.8, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = target }):Play()
			Fx:FireAllClients("Build", newDome.Position, accent)
			Notify:FireClient(player, ("Your observatory dome upgraded to tier %d!"):format(tier), "Good")
		end
	end

	-- Telescope: the tube grows and turns gold at level 5+, with a glowing lens ring
	local t = upLevel(data, "Telescope")
	local tel = plot.Model:FindFirstChild("Telescope") :: BasePart?
	if tel then
		local d = 2.2 + t * 0.18
		tel.Size = Vector3.new(12 + t * 1.2, d, d)
		tel.Color = t >= 5 and Color3.fromRGB(255, 200, 60) or Color3.fromRGB(60, 60, 80)
		if t >= 1 then
			vpart(folder, {
				Name = "TelescopeLens",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.4, d + 0.9, d + 0.9),
				CFrame = tel.CFrame * CFrame.new(tel.Size.X / 2, 0, 0),
				Color = accent,
				Material = Enum.Material.Neon,
			})
		end
	end

	-- Refinery: one glass tank of glowing stardust per 2 levels along the back wall
	local r = upLevel(data, "Refinery")
	for i = 1, math.ceil(r / 2) do
		local base = o * CFrame.new(-27 + (i - 1) * 4.6, 0, 27)
		local full = math.min(2, r - (i - 1) * 2) / 2 -- 0.5 or 1
		vpart(folder, { Name = "RefineryTank", Shape = Enum.PartType.Cylinder, Size = Vector3.new(8, 4, 4), CFrame = base * CFrame.new(0, 5, 0) * UPRIGHT, Color = Color3.fromRGB(180, 220, 255), Material = Enum.Material.Glass, Transparency = 0.55 })
		vpart(folder, { Name = "RefineryFluid", Shape = Enum.PartType.Cylinder, Size = Vector3.new(7 * full, 3.3, 3.3), CFrame = base * CFrame.new(0, 1.5 + 3.5 * full, 0) * UPRIGHT, Color = Color3.fromRGB(255, 200, 60), Material = Enum.Material.Neon })
		vpart(folder, { Name = "RefineryCap", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 4.4, 4.4), CFrame = base * CFrame.new(0, 9.2, 0) * UPRIGHT, Color = metal, Material = Enum.Material.Metal })
	end

	-- Stardust Vault: a safe that grows taller, with a glowing door ring
	local v = upLevel(data, "Vault")
	if v > 0 then
		local h = 5 + v
		local base = o * CFrame.new(6, 0, 27)
		vpart(folder, { Name = "Vault", Size = Vector3.new(8, h, 4), CFrame = base * CFrame.new(0, 1 + h / 2, 0), Color = dark, Material = Enum.Material.DiamondPlate })
		vpart(folder, { Name = "VaultDoor", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 4.5, 4.5), CFrame = base * CFrame.new(0, 1 + h / 2, -2.1) * CFrame.Angles(0, math.rad(90), 0), Color = Color3.fromRGB(255, 200, 60), Material = Enum.Material.Neon })
	end

	-- Shield Generator: a pylon in the front-right corner, taller each level
	local s = upLevel(data, "ShieldGen")
	if s > 0 then
		local h = 6 + s * 2
		local base = o * CFrame.new(26, 0, -26)
		vpart(folder, { Name = "ShieldPylon", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 2, 2), CFrame = base * CFrame.new(0, 1 + h / 2, 0) * UPRIGHT, Color = metal, Material = Enum.Material.Metal })
		local orb = vpart(folder, { Name = "ShieldOrb", Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), CFrame = base * CFrame.new(0, 2 + h, 0), Color = Color3.fromRGB(110, 200, 255), Material = Enum.Material.Neon })
		local light = Instance.new("PointLight")
		light.Color = orb.Color
		light.Range = 8 + s * 3
		light.Brightness = 1 + s * 0.3
		light.Parent = orb
	end

	-- Alarm Turret: front-left corner, more red warning lights per level
	local a = upLevel(data, "Alarm")
	if a > 0 then
		local base = o * CFrame.new(-26, 0, -26)
		vpart(folder, { Name = "TurretBase", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 4, 4), CFrame = base * CFrame.new(0, 2.5, 0) * UPRIGHT, Color = dark, Material = Enum.Material.Metal })
		vpart(folder, { Name = "TurretHead", Size = Vector3.new(3, 2.4, 3), CFrame = base * CFrame.new(0, 5, 0), Color = metal, Material = Enum.Material.Metal })
		vpart(folder, { Name = "TurretBarrel", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3 + a * 0.4, 0.8, 0.8), CFrame = base * CFrame.new(0, 5.2, -2 - a * 0.2) * CFrame.Angles(0, math.rad(90), 0), Color = dark, Material = Enum.Material.Metal })
		for i = 1, a do
			vpart(folder, { Name = "AlarmLight", Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7), CFrame = base * CFrame.new(-1.6 + (i - 1) * 0.8, 6.5, 0), Color = Color3.fromRGB(255, 60, 60), Material = Enum.Material.Neon })
		end
	end

	-- Tractor Beam: a dish on top of the dome that grows each level
	local tr = upLevel(data, "Tractor")
	local domeNow = plot.Model:FindFirstChild("Dome")
	local domeTop = o * CFrame.new(25, 18 + (domeNow and domeNow:GetAttribute("Height") or 6.2), 25)
	if tr > 0 then
		vpart(folder, { Name = "DishMast", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 0.6, 0.6), CFrame = domeTop * CFrame.new(0, 1.5, 0) * UPRIGHT, Color = metal, Material = Enum.Material.Metal })
		local dish = 3 + tr * 0.8
		vpart(folder, { Name = "Dish", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, dish, dish), CFrame = domeTop * CFrame.new(0, 3.2, 0) * CFrame.Angles(math.rad(-40), 0, 0) * UPRIGHT, Color = metal, Material = Enum.Material.Metal })
		vpart(folder, { Name = "DishCore", Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), CFrame = domeTop * CFrame.new(0, 3.5, -0.4), Color = Color3.fromRGB(120, 255, 200), Material = Enum.Material.Neon })
	end

	-- Satellite Uplink: satellites hovering above the dome
	local u = upLevel(data, "Uplink")
	for i = 1, u do
		local ang = (i / 3) * math.pi * 2
		local satCf = domeTop * CFrame.new(math.cos(ang) * 8, 8 + i * 1.5, math.sin(ang) * 8) * CFrame.Angles(0, ang, 0)
		vpart(folder, { Name = "Satellite", Size = Vector3.new(1.6, 1.6, 2.4), CFrame = satCf, Color = metal, Material = Enum.Material.Metal })
		vpart(folder, { Name = "SolarPanel", Size = Vector3.new(6, 0.15, 1.8), CFrame = satCf, Color = Color3.fromRGB(50, 90, 200), Material = Enum.Material.Glass })
		vpart(folder, { Name = "SatLight", Shape = Enum.PartType.Ball, Size = Vector3.new(0.6, 0.6, 0.6), CFrame = satCf * CFrame.new(0, 1, 0), Color = accent, Material = Enum.Material.Neon })
	end

	-- Build-in effect for the upgrade that was just bought
	local prefixes = animateKey and BUILD_PREFIXES[animateKey]
	if prefixes then
		local burstAt: Vector3? = nil
		for _, p in folder:GetChildren() do
			if p:IsA("BasePart") then
				for _, pre in prefixes do
					if string.sub(p.Name, 1, #pre) == pre then
						local target = p.Size
						p.Size = target * 0.05
						TweenService:Create(p, TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = target }):Play()
						burstAt = burstAt or p.Position
						break
					end
				end
			end
		end
		if burstAt then
			Fx:FireAllClients("Build", burstAt, accent)
		end
	end
end

-------------------------------------------------------------------------------
-- Customization: themes, domes, trims, pads, portal and sign colour on the base
-------------------------------------------------------------------------------

local DEFAULT_DOME_COLOR = Color3.fromRGB(235, 235, 245)
local DEFAULT_PAD_COLOR = Color3.fromRGB(230, 230, 240)
local TRIM_PARTS = { Trim = true, FenceRail = true, GateArch = true, DomeBand = true }

local function portalFx(deposit: BasePart, kind: string?)
	local old = deposit:FindFirstChild("PortalFx")
	if old then
		old:Destroy()
	end
	if not kind then
		return
	end
	local e = Instance.new("ParticleEmitter")
	e.Name = "PortalFx"
	e.LightEmission = 1
	e.EmissionDirection = Enum.NormalId.Right -- the cylinder's +X face points up
	if kind == "Vortex" then
		e.Color = ColorSequence.new(Color3.fromRGB(170, 90, 255), Color3.fromRGB(90, 200, 255))
		e.Size = NumberSequence.new(0.6, 0)
		e.Lifetime = NumberRange.new(1, 1.6)
		e.Rate = 40
		e.Speed = NumberRange.new(2, 4)
		e.RotSpeed = NumberRange.new(180, 360)
		e.SpreadAngle = Vector2.new(10, 10)
	elseif kind == "Starburst" then
		e.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120))
		e.Size = NumberSequence.new(0.5, 0)
		e.Lifetime = NumberRange.new(0.6, 1.2)
		e.Rate = 60
		e.Speed = NumberRange.new(6, 10)
		e.SpreadAngle = Vector2.new(60, 60)
	else -- Galaxy
		e.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 200)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(120, 90, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 220, 255)),
		})
		e.Size = NumberSequence.new(0.7, 0)
		e.Lifetime = NumberRange.new(1.5, 2.5)
		e.Rate = 50
		e.Speed = NumberRange.new(1, 3)
		e.SpreadAngle = Vector2.new(30, 30)
	end
	e.Parent = deposit
end

-- Put a plot back to its default look (used when a player leaves and before re-applying)
function resetCosmetics(plot)
	local m = plot.Model
	local floor = m:FindFirstChild("Floor") :: BasePart?
	if floor then
		floor.Color = plot.Color
		floor.Material = Enum.Material.SmoothPlastic
	end
	local wall = m:FindFirstChild("Wall") :: BasePart?
	if wall then
		wall.Color = plot.Color:Lerp(Color3.new(0, 0, 0), 0.4)
		wall.Material = Enum.Material.Brick
	end
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") and TRIM_PARTS[p.Name] then
			p.Color = plot.Color
		end
	end
	local dome = m:FindFirstChild("Dome") :: BasePart?
	if dome then
		dome.Color = DEFAULT_DOME_COLOR
		dome.Material = Enum.Material.Metal
		dome.Transparency = 0
	end
	for _, pad in plot.Pads do
		pad.Color = DEFAULT_PAD_COLOR
		pad.Material = Enum.Material.Metal
	end
	plot.Deposit.Color = Color3.fromRGB(120, 255, 255)
	portalFx(plot.Deposit, nil)
	plot.Sign.TextColor3 = Color3.new(1, 1, 1)
	local extra = m:FindFirstChild("CosmeticVisuals")
	if extra then
		extra:ClearAllChildren()
	end
end

-- override: { [category] = key } to preview items without owning them
function applyCosmetics(player: Player, override: { [string]: string }?)
	local plot = playerPlot[player]
	local profile = PlayerData.Get(player)
	if not plot or not profile then
		return
	end
	local data = profile.Data
	local function pick(category: string)
		local key = override and override[category] or equipped(data, category)
		return Config.GetCosmetic(category, key)
	end

	resetCosmetics(plot)
	local m = plot.Model
	local extra = m:FindFirstChild("CosmeticVisuals")
	if not extra then
		extra = Instance.new("Folder")
		extra.Name = "CosmeticVisuals"
		extra.Parent = m
	end

	local theme = pick("Theme")
	local floor = m:FindFirstChild("Floor") :: BasePart?
	if theme and theme.Floor and floor then
		floor.Color = theme.Floor[1]
		floor.Material = theme.Floor[2]
	end
	local wall = m:FindFirstChild("Wall") :: BasePart?
	if theme and theme.Wall and wall then
		wall.Color = theme.Wall[1]
		wall.Material = theme.Wall[2]
	end

	-- Trim colour: a bought trim wins, then the theme's trim, then the plot colour
	local trimItem = pick("Trim")
	local trimColor = (trimItem and trimItem.Color) or (theme and theme.Trim) or plot.Color
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") and TRIM_PARTS[p.Name] then
			p.Color = trimColor
		end
	end

	local domeItem = pick("Dome")
	local dome = m:FindFirstChild("Dome") :: BasePart?
	if domeItem and dome then
		if domeItem.Color then
			dome.Color = domeItem.Color
		end
		if domeItem.Material then
			dome.Material = domeItem.Material
		end
		dome.Transparency = domeItem.Transparency or 0
		if domeItem.Ring then
			local ring = Instance.new("Part")
			ring.Name = "DomeRing"
			ring.Shape = Enum.PartType.Cylinder
			ring.Size = Vector3.new(0.4, 20, 20)
			ring.CFrame = dome.CFrame * CFrame.Angles(0, 0, math.rad(75)) -- an almost-flat ring, tilted like a planet's
			ring.Color = trimColor
			ring.Material = Enum.Material.Neon
			ring.Transparency = 0.25
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Parent = extra
		end
	end

	local padItem = pick("Pad")
	if padItem and padItem.Material then
		for i, pad in plot.Pads do
			pad.Color = padItem.Color
			pad.Material = padItem.Material
			if i <= data.Pads and padItem.Transparency then
				pad.Transparency = padItem.Transparency
			end
		end
	end

	local portal = pick("Portal")
	if portal and portal.Color then
		plot.Deposit.Color = portal.Color
		portalFx(plot.Deposit, portal.Fx)
	end

	local sign = pick("Sign")
	if sign and sign.Color then
		plot.Sign.TextColor3 = sign.Color
	end
end

-- Alarm Turret: warn owners when someone walks onto their base (once per intruder per 15 s)
local lastIntruderWarn = {} -- ["ownerId:intruderId"] = os.clock()
local function checkIntruders(owner: Player, profile)
	if upLevel(profile.Data, "Alarm") <= 0 then
		return
	end
	local plot = playerPlot[owner]
	if not plot then
		return
	end
	for _, other in Players:GetPlayers() do
		if other ~= owner then
			local root = getRoot(other)
			if root then
				local rel = plot.Origin:PointToObjectSpace(root.Position)
				if math.abs(rel.X) < 32 and math.abs(rel.Z) < 32 then
					local key = owner.UserId .. ":" .. other.UserId
					if os.clock() - (lastIntruderWarn[key] or 0) > 15 then
						lastIntruderWarn[key] = os.clock()
						Notify:FireClient(owner, ("ALARM! %s is on your base!"):format(other.DisplayName), "Bad")
						Fx:FireClient(owner, "Alarm")
					end
				end
			end
		end
	end
end

-------------------------------------------------------------------------------
-- Bonker tool
-------------------------------------------------------------------------------

local function onBonk(player: Player)
	local t = os.clock()
	if (bonkReady[player] or 0) > t then
		return
	end
	bonkReady[player] = t + Config.BonkCooldown

	local root = getRoot(player)
	if not root then
		return
	end

	local best, bestDist = nil, Config.BonkRange
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local otherRoot = getRoot(other)
			if otherRoot then
				local offset = otherRoot.Position - root.Position
				local dist = offset.Magnitude
				local facing = dist > 0 and root.CFrame.LookVector:Dot(offset.Unit) or 1
				if dist < bestDist and facing > 0.1 then
					best, bestDist = other, dist
				end
			end
		end
	end

	if not best then
		return
	end
	local victimRoot = getRoot(best)
	if not victimRoot then
		return
	end

	local dir = (victimRoot.Position - root.Position) * Vector3.new(1, 0, 1)
	dir = dir.Magnitude > 0 and dir.Unit or root.CFrame.LookVector
	Knockback:FireClient(best, dir * Config.BonkKnockback + Vector3.new(0, 45, 0))
	Fx:FireAllClients("Bonk", victimRoot.Position)

	if carrying[best] then
		dropComet(best)
		Notify:FireClient(best, ("%s bonked you and you dropped your comet!"):format(player.DisplayName), "Bad")
		Notify:FireClient(player, "BONK! They dropped it. Grab it!", "Good")
	end
end

local function makeBonker(skin: string?): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Bonker"
	tool.CanBeDropped = false
	tool.ToolTip = "Bonk comet carriers to make them drop it"
	tool.GripPos = Vector3.new(0, -1.2, 0)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.8, 4, 0.8)
	handle.Color = Color3.fromRGB(255, 200, 80)
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(2, 2, 2)
	head.Color = Color3.fromRGB(255, 120, 200)
	head.Material = Enum.Material.SmoothPlastic
	head.CanCollide = false
	head.Massless = true

	-- Bonker skins (cosmetic only, same reach and power)
	if skin == "StarWand" then
		handle.Size = Vector3.new(0.5, 4, 0.5)
		handle.Color = Color3.fromRGB(150, 110, 255)
		handle.Material = Enum.Material.Neon
		head.Size = Vector3.new(2.2, 2.2, 2.2)
		head.Color = Color3.fromRGB(255, 220, 90)
		head.Material = Enum.Material.Neon
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = Color3.fromRGB(255, 230, 140)
		sparkles.Parent = head
	elseif skin == "Hammer" then
		handle.Color = Color3.fromRGB(120, 80, 50)
		handle.Material = Enum.Material.Wood
		head.Shape = Enum.PartType.Block
		head.Size = Vector3.new(3, 1.6, 1.6)
		head.Color = Color3.fromRGB(150, 150, 165)
		head.Material = Enum.Material.Metal
	elseif skin == "Chicken" then
		handle.Color = Color3.fromRGB(255, 220, 80)
		head.Size = Vector3.new(2.4, 1.8, 1.8)
		head.Color = Color3.fromRGB(255, 230, 90)
	end

	head.CFrame = handle.CFrame * CFrame.new(0, 2.2, 0)
	head.Parent = tool
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = head
	weld.Parent = head

	if skin == "Chicken" then
		local beak = Instance.new("Part")
		beak.Name = "Beak"
		beak.Size = Vector3.new(0.5, 0.4, 0.8)
		beak.Color = Color3.fromRGB(255, 140, 40)
		beak.CanCollide = false
		beak.Massless = true
		beak.CFrame = head.CFrame * CFrame.new(0, 0.2, -1.1)
		beak.Parent = tool
		local beakWeld = Instance.new("WeldConstraint")
		beakWeld.Part0 = head
		beakWeld.Part1 = beak
		beakWeld.Parent = beak
	end

	return tool
end

-- Give (or replace) the player's Bonker using their equipped skin
local function giveBonker(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	local wasEquipped = false
	for _, holder in { backpack, player.Character } do
		if holder then
			local old = holder:FindFirstChild("Bonker")
			if old then
				wasEquipped = wasEquipped or holder == player.Character
				old:Destroy()
			end
		end
	end
	local profile = PlayerData.Get(player)
	local skin = profile and equipped(profile.Data, "Bonker") or "Classic"
	local bonker = makeBonker(skin)
	bonker.Activated:Connect(function()
		onBonk(player)
	end)
	bonker.Parent = backpack
	if wasEquipped and player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:EquipTool(bonker)
		end
	end
end

local function equipCosmetic(player: Player, data, category: string, key: string)
	cosmeticsOf(data).Equipped[category] = key
	if category == "Bonker" then
		giveBonker(player)
	elseif category ~= "Trail" then
		applyCosmetics(player)
	end
	local item = Config.GetCosmetic(category, key)
	Notify:FireClient(player, ("Equipped %s!"):format(item and item.Name or key), "Good")
end

-- Show an item on your base for 10 seconds without buying it
local previewTokens = {}
local previewOverrides = {} -- [Player] = { [category] = key } while previews are showing
local function previewCosmetic(player: Player, category: string, key: string)
	if category == "Trail" or category == "Bonker" then
		Notify:FireClient(player, "Trails and Bonkers can't be previewed yet. Check the description!")
		return
	end
	local token = (previewTokens[player] or 0) + 1
	previewTokens[player] = token
	-- Previews stack, so you can try a theme and a dome together
	local overrides = previewOverrides[player] or {}
	overrides[category] = key
	previewOverrides[player] = overrides
	applyCosmetics(player, overrides)
	Notify:FireClient(player, "Previewing on your observatory for 10 seconds...")
	task.delay(10, function()
		if previewTokens[player] == token then
			previewOverrides[player] = nil
			if player.Parent then
				applyCosmetics(player)
			end
		end
	end)
end

-------------------------------------------------------------------------------
-- Products
-------------------------------------------------------------------------------

local productKeyById = {}
for key, product in Config.Products do
	if product.Id ~= 0 then
		productKeyById[product.Id] = key
	end
end
for key, product in Config.PremiumProducts do
	if product.Id ~= 0 then
		productKeyById[product.Id] = "Premium:" .. key
	end
end

local startShower -- forward declaration

local function grantProduct(player: Player, key: string)
	local profile = PlayerData.Get(player)
	assert(profile, "no profile")
	local data = profile.Data
	local rate = incomeRate(data)

	if key == "StarterPack" then
		earn(data, 500)
		storeComet(player, "Rare")
		data.ShieldUntil = math.max(now(), data.ShieldUntil) + 3600
		data.StarterPackBought = true
		renderPlot(player)
		Notify:FireClient(player, "Starter Pack unlocked! Rare comet, 500 Stardust and a 1-hour shield.", "Good")
	elseif key == "DoubleOffline" then
		local pending = data.PendingOffline
		if pending > 0 then
			earn(data, pending * 2)
			data.PendingOffline = 0
			Notify:FireClient(player, ("Collected %s Stardust (2x)!"):format(Config.FormatNumber(pending * 2)), "Good")
		else
			local amount = math.max(300, rate * 600)
			earn(data, amount)
			Notify:FireClient(player, ("+%s Stardust!"):format(Config.FormatNumber(amount)), "Good")
		end
	elseif key == "Shield24h" then
		data.ShieldUntil = math.max(now(), data.ShieldUntil) + 86400
		Notify:FireClient(player, "Your base is shielded for 24 hours!", "Good")
	elseif Config.SpeedBoosts[key] then
		local amount = Config.SpeedBoosts[key]
		if data.SpeedBoostUntil > now() then
			amount = math.max(amount, data.SpeedBoostAmount)
		end
		data.SpeedBoostAmount = amount
		data.SpeedBoostUntil = math.max(now(), data.SpeedBoostUntil) + Config.SpeedBoostSeconds
		applySpeed(player)
		Notify:FireClient(player, ("+%d speed for 15 minutes!"):format(Config.SpeedBoosts[key]), "Good")
	elseif Config.StardustPacks[key] then
		local pack = Config.StardustPacks[key]
		local amount = math.max(pack.Min, rate * pack.Seconds)
		earn(data, amount)
		Notify:FireClient(player, ("+%s Stardust!"):format(Config.FormatNumber(amount)), "Good")
	elseif key == "LuckyShower" then
		startShower(player.DisplayName)
	elseif string.sub(key, 1, 8) == "Premium:" then
		local premium = Config.PremiumProducts[string.sub(key, 9)]
		local category, itemKey = parseCosmeticId(premium and premium.Item)
		assert(category and itemKey, "bad premium item " .. key)
		cosmeticsOf(data).Owned[premium.Item] = true
		equipCosmetic(player, data, category, itemKey)
	else
		error("unknown product " .. key)
	end

	Fx:FireClient(player, "Purchase")
	refreshAttributes(player)
end

MarketplaceService.ProcessReceipt = function(info)
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = PlayerData.Get(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if profile.Data.Receipts[info.PurchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local key = productKeyById[info.ProductId]
	if not key then
		warn("[GameServer] Unknown product id", info.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local ok, err = pcall(grantProduct, player, key)
	if not ok then
		warn("[GameServer] Failed to grant", key, err)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	profile.Data.Receipts[info.PurchaseId] = now()
	PlayerData.Save(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-------------------------------------------------------------------------------
-- Client requests
-------------------------------------------------------------------------------

local function tryBuy(player: Player, cost: number): boolean
	local profile = PlayerData.Get(player)
	if not profile then
		return false
	end
	if profile.Data.Stardust < cost then
		Notify:FireClient(player, "Not enough Stardust!", "NotEnough")
		return false
	end
	profile.Data.Stardust -= cost
	return true
end

local function handleRequest(player: Player, action: unknown, arg: unknown, arg2: unknown)
	local profile = PlayerData.Get(player)
	if not profile or type(action) ~= "string" then
		return
	end
	local data = profile.Data

	if action == "Ready" then
		if data.PendingOffline > 0 then
			OfflinePopup:FireClient(player, data.PendingOffline)
		end
	elseif action == "CollectOffline" then
		if data.PendingOffline > 0 then
			local amount = data.PendingOffline
			data.PendingOffline = 0
			addStardust(player, amount)
			Notify:FireClient(player, ("Collected %s Stardust!"):format(Config.FormatNumber(amount)), "Good")
		end
	elseif action == "BuySpeed" then
		if data.SpeedLevel >= Config.MaxSpeedLevel then
			Notify:FireClient(player, "Speed is maxed out!")
		elseif tryBuy(player, Config.SpeedCost(data.SpeedLevel)) then
			data.SpeedLevel += 1
			applySpeed(player)
			Fx:FireClient(player, "Upgrade")
			Notify:FireClient(player, ("Speed upgraded to level %d!"):format(data.SpeedLevel), "Good")
		end
	elseif action == "BuyPad" then
		if data.Pads >= Config.MaxPads then
			Notify:FireClient(player, "All pads unlocked!")
		elseif tryBuy(player, Config.PadCost(data.Pads)) then
			data.Pads += 1
			renderPlot(player)
			local newPad = playerPlot[player] and playerPlot[player].Pads[data.Pads]
			if newPad then
				Fx:FireAllClients("Build", newPad.Position, Color3.fromRGB(120, 255, 255))
			end
			Fx:FireClient(player, "Upgrade")
			Notify:FireClient(player, "New comet pad unlocked!", "Good")
		end
	elseif action == "Shield" then
		local t = now()
		if (freeShieldReady[player] or 0) > t then
			Notify:FireClient(player, "Shield is recharging.")
		else
			local duration = shieldDuration(data)
			freeShieldUntil[player] = t + duration
			freeShieldReady[player] = t + duration + shieldCooldown(data)
			Notify:FireClient(player, ("Shield up for %d seconds!"):format(duration), "Good")
		end
	elseif action == "BuyUpgrade" then
		local def = type(arg) == "string" and Config.GetUpgrade(arg) or nil
		if def then
			data.Upgrades = data.Upgrades or {}
			local level = data.Upgrades[def.Key] or 0
			if level >= def.Max then
				Notify:FireClient(player, def.Name .. " is maxed out!")
			elseif tryBuy(player, Config.UpgradeCost(def, level)) then
				data.Upgrades[def.Key] = level + 1
				renderUpgradeVisuals(player, def.Key)
				applySpeed(player)
				Fx:FireClient(player, "Upgrade")
				Notify:FireClient(player, ("%s upgraded to level %d!"):format(def.Name, level + 1), "Good")
			end
		end
	elseif action == "BuyCosmetic" or action == "EquipCosmetic" or action == "PreviewCosmetic" then
		local category, key = parseCosmeticId(arg)
		local item = category and key and Config.GetCosmetic(category, key)
		if item and category and key then
			if action == "PreviewCosmetic" then
				previewCosmetic(player, category, key)
			elseif owns(data, category, key) then
				equipCosmetic(player, data, category, key)
			elseif action == "EquipCosmetic" then
				Notify:FireClient(player, "You don't own that yet.")
			elseif item.Premium then
				Notify:FireClient(player, "That one is a Robux item.")
			elseif tryBuy(player, item.Price or 0) then
				cosmeticsOf(data).Owned[category .. "." .. key] = true
				Fx:FireClient(player, "Purchase")
				equipCosmetic(player, data, category, key)
			end
		end
	elseif action == "SetSetting" then
		if (arg == "HighDetail" or arg == "Sfx") and type(arg2) == "boolean" then
			data.Settings = data.Settings or {}
			data.Settings[arg] = arg2
		end
	elseif action == "Rebirth" then
		local cost = Config.RebirthCost(data.Rebirths or 0)
		if not canRebirth(data) then
			Notify:FireClient(player, ("Rebirth unlocks at Observatory Lv %d with %d pads."):format(Config.RebirthMinObsLevel, Config.RebirthMinPads))
		elseif data.Stardust < cost then
			Notify:FireClient(player, "Not enough Stardust to rebirth!", "NotEnough")
		else
			dropComet(player)
			-- Reset the run; cosmetics, Comet Index, Robux items, settings and TotalEarned are kept
			data.Rebirths = (data.Rebirths or 0) + 1
			data.Stardust = 0
			data.SpeedLevel = 0
			data.Pads = Config.StartPads
			data.Comets = {}
			data.Upgrades = {}
			renderPlot(player)
			applySpeed(player)
			local plot = playerPlot[player]
			if plot then
				Fx:FireAllClients("Build", plot.Deposit.Position, Color3.fromRGB(200, 120, 255))
			end
			Fx:FireClient(player, "Shower")
			notifyAll(("%s REBIRTHED! Rebirth %d: income x%.2f forever"):format(player.DisplayName, data.Rebirths, 1 + Config.RebirthBonus * data.Rebirths), "Big")
			task.spawn(PlayerData.Save, player)
		end
	elseif action == "TutorialDone" then
		data.TutorialDone = true
	end

	refreshAttributes(player)
end
Request.OnServerEvent:Connect(handleRequest)

-------------------------------------------------------------------------------
-- Tycoon base: step-on buy buttons with an unlock chain, and a Comet Index wall
-------------------------------------------------------------------------------

-- Each button: what it buys, where it sits in the plot (local x, z), and when it appears
local BUTTONS = {
	{ Key = "Pads", Name = "Comet Pad", X = 22, Z = -18 },
	{ Key = "Speed", Name = "Speed", X = 28, Z = -18 },
	{ Key = "Refinery", X = 22, Z = -10 },
	{ Key = "Telescope", X = 28, Z = -10 },
	{ Key = "Vault", X = 22, Z = -2, Unlock = function(d) return upLevel(d, "Refinery") >= 1 end },
	{ Key = "Uplink", X = 28, Z = -2, Unlock = function(d) return upLevel(d, "Telescope") >= 1 end },
	{ Key = "Tractor", X = 22, Z = 6, Unlock = function(d) return d.Pads >= 5 end },
	{ Key = "ShieldGen", X = 28, Z = 6, Unlock = function(d) return observatoryLevel(d) >= 3 end },
	{ Key = "Alarm", X = 22, Z = 14, Unlock = function(d) return upLevel(d, "ShieldGen") >= 1 end },
	{ Key = "Rebirth", Name = "Rebirth", X = 28, Z = 14, Unlock = function(d) return canRebirth(d) end },
}

-- Returns current level, max level and next cost for a button
local function buttonState(data, def): (number, number, number?)
	if def.Key == "Rebirth" then
		local r = data.Rebirths or 0
		return r, math.huge, Config.RebirthCost(r)
	elseif def.Key == "Pads" then
		return data.Pads, Config.MaxPads, data.Pads < Config.MaxPads and Config.PadCost(data.Pads) or nil
	elseif def.Key == "Speed" then
		return data.SpeedLevel, Config.MaxSpeedLevel, data.SpeedLevel < Config.MaxSpeedLevel and Config.SpeedCost(data.SpeedLevel) or nil
	end
	local up = Config.GetUpgrade(def.Key)
	local lv = upLevel(data, def.Key)
	return lv, up.Max, lv < up.Max and Config.UpgradeCost(up, lv) or nil
end

local buttonDebounce = {}
local plotExtras = {} -- [plotIndex] = { Buttons = { [key] = { Part, Label } }, Orbs = { [rarity] = { Part, Label } }, Title }

local function buildPlotExtras(plot)
	local o: CFrame = plot.Origin
	local folder = Instance.new("Folder")
	folder.Name = "BaseExtras"
	folder.Parent = plot.Model
	local extras = { Buttons = {}, Orbs = {} }

	for _, def in BUTTONS do
		local pad = Instance.new("Part")
		pad.Name = "BuyButton_" .. def.Key
		pad.Size = Vector3.new(4.5, 0.5, 4.5)
		pad.CFrame = o * CFrame.new(def.X, 1.25, def.Z)
		pad.Anchored = true
		pad.CanQuery = false
		pad.Material = Enum.Material.Neon
		pad.Color = Color3.fromRGB(110, 110, 120)
		pad.TopSurface = Enum.SurfaceType.Smooth
		pad.Parent = folder

		local gui = Instance.new("BillboardGui")
		gui.Size = UDim2.fromOffset(150, 52)
		gui.StudsOffset = Vector3.new(0, 3.2, 0)
		gui.MaxDistance = 45
		gui.Parent = pad
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.TextScaled = true
		text.Font = Enum.Font.GothamBlack
		text.TextColor3 = Color3.new(1, 1, 1)
		text.TextStrokeTransparency = 0.2
		text.Parent = gui

		pad.Touched:Connect(function(hit)
			local who = Players:GetPlayerFromCharacter(hit.Parent)
			if not who or plotOwners[plot.Index] ~= who or pad.Transparency >= 1 then
				return -- visitors can look, but only the owner can buy
			end
			local t = os.clock()
			if (buttonDebounce[who] or 0) > t then
				return
			end
			buttonDebounce[who] = t + 0.8
			if def.Key == "Rebirth" then
				Fx:FireClient(who, "RebirthPrompt") -- the client shows a confirm dialog first
				return
			elseif def.Key == "Pads" then
				handleRequest(who, "BuyPad")
			elseif def.Key == "Speed" then
				handleRequest(who, "BuySpeed")
			else
				handleRequest(who, "BuyUpgrade", def.Key)
			end
			if refreshBaseExtras then
				refreshBaseExtras(who)
			end
		end)
		extras.Buttons[def.Key] = { Part = pad, Label = text, Gui = gui }
	end

	-- Comet Index wall above the back wall: one orb per rarity, dark until discovered
	local board = Instance.new("Part")
	board.Name = "IndexBoard"
	board.Size = Vector3.new(38, 8, 1)
	board.CFrame = o * CFrame.new(-8, 13, 30.5)
	board.Anchored = true
	board.CanQuery = false
	board.Color = Color3.fromRGB(25, 25, 45)
	board.Material = Enum.Material.SmoothPlastic
	board.Parent = folder
	local titleGui = Instance.new("BillboardGui")
	titleGui.Size = UDim2.fromOffset(260, 40)
	titleGui.StudsOffset = Vector3.new(0, 5.5, 0)
	titleGui.MaxDistance = 90
	titleGui.Parent = board
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 1)
	title.BackgroundTransparency = 1
	title.TextScaled = true
	title.Font = Enum.Font.GothamBlack
	title.TextColor3 = Color3.fromRGB(255, 200, 60)
	title.TextStrokeTransparency = 0.2
	title.Text = "COMET INDEX"
	title.Parent = titleGui
	extras.Title = title

	local total = 0
	for _, r in Config.Rarities do
		total += r.Weight
	end
	for i, r in Config.Rarities do
		local orb = Instance.new("Part")
		orb.Name = "IndexOrb_" .. r.Name
		orb.Shape = Enum.PartType.Ball
		orb.Size = Vector3.new(3.6, 3.6, 3.6)
		orb.CFrame = o * CFrame.new(-23 + (i - 1) * 6, 13, 29.4)
		orb.Anchored = true
		orb.CanCollide = false
		orb.Color = Color3.fromRGB(15, 15, 25)
		orb.Parent = folder
		local g = Instance.new("BillboardGui")
		g.Size = UDim2.fromOffset(90, 30)
		g.StudsOffset = Vector3.new(0, -3, 0)
		g.MaxDistance = 50
		g.Parent = orb
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(1, 1)
		l.BackgroundTransparency = 1
		l.TextScaled = true
		l.Font = Enum.Font.GothamBold
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0.3
		l.Text = "???"
		l.Parent = g
		-- Click an orb to read about that comet (works for visitors too)
		local click = Instance.new("ClickDetector")
		click.MaxActivationDistance = 40
		click.Parent = orb
		click.MouseClick:Connect(function(who)
			local owner = plotOwners[plot.Index]
			local ownerProfile = owner and PlayerData.Get(owner)
			local found = ownerProfile and ownerProfile.Data.Discovered[r.Name]
			if found then
				Notify:FireClient(who, ("%s comet: %.1f%% drop chance, +%s Stardust/s"):format(r.Name, r.Weight / total * 100, Config.FormatNumber(r.Rate)))
			else
				Notify:FireClient(who, "??? Not discovered yet. Keep catching comets!")
			end
		end)
		extras.Orbs[r.Name] = { Part = orb, Label = l }
	end

	plotExtras[plot.Index] = extras
end

for _, plot in Map.Plots do
	buildPlotExtras(plot)
end

-- Update buttons and the Index wall for a player's base (or blank an empty plot)
function refreshBaseExtras(player: Player?, emptyPlot)
	local plot = emptyPlot or (player and playerPlot[player])
	local extras = plot and plotExtras[plot.Index]
	if not extras then
		return
	end
	local profile = player and PlayerData.Get(player)
	local data = profile and profile.Data

	for _, def in BUTTONS do
		local b = extras.Buttons[def.Key]
		local visible = data ~= nil and (def.Unlock == nil or def.Unlock(data))
		b.Part.Transparency = visible and 0 or 1
		b.Part.CanCollide = visible
		b.Part.CanTouch = visible
		b.Gui.Enabled = visible
		if visible and data then
			local lv, max, cost = buttonState(data, def)
			local name = def.Name or Config.GetUpgrade(def.Key).Name
			if def.Key == "Rebirth" then
				b.Part.Color = data.Stardust >= (cost or 0) and Color3.fromRGB(190, 90, 255) or Color3.fromRGB(110, 110, 120)
				b.Label.Text = ("REBIRTH  #%d\n%s"):format(lv + 1, Config.FormatNumber(cost or 0))
			elseif not cost then
				b.Part.Color = Color3.fromRGB(255, 200, 60)
				b.Label.Text = ("%s\nMAX"):format(name)
			else
				b.Part.Color = data.Stardust >= cost and Color3.fromRGB(70, 220, 110) or Color3.fromRGB(110, 110, 120)
				b.Label.Text = ("%s  Lv %d/%d\n%s"):format(name, lv, max, Config.FormatNumber(cost))
			end
		end
	end

	local found = 0
	for _, r in Config.Rarities do
		local orb = extras.Orbs[r.Name]
		local discovered = data ~= nil and data.Discovered[r.Name] == true
		if discovered then
			found += 1
		end
		orb.Part.Color = discovered and r.Color or Color3.fromRGB(15, 15, 25)
		orb.Part.Material = discovered and Enum.Material.Neon or Enum.Material.SmoothPlastic
		orb.Label.Text = discovered and r.Name or "???"
		orb.Label.TextColor3 = discovered and r.Color or Color3.fromRGB(150, 150, 170)
	end
	if data then
		extras.Title.Text = ("COMET INDEX  %d/%d  (%d%%)"):format(found, #Config.Rarities, math.floor(found / #Config.Rarities * 100))
	else
		extras.Title.Text = "COMET INDEX"
	end
end

-------------------------------------------------------------------------------
-- Players
-------------------------------------------------------------------------------

local function assignPlot(player: Player)
	for index = 1, #Map.Plots do
		if not plotOwners[index] then
			plotOwners[index] = player
			local plot = Map.Plots[index]
			playerPlot[player] = plot
			plot.Sign.Text = player.DisplayName .. "'s Observatory" -- the income loop adds the +X/s
			return plot
		end
	end
	return nil
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	character:WaitForChild("HumanoidRootPart")

	local plot = playerPlot[player]
	if plot then
		task.defer(function()
			if character.Parent then
				character:PivotTo(plot.Spawn)
			end
		end)
	end

	player:WaitForChild("Backpack")
	giveBonker(player)

	humanoid.Died:Connect(function()
		dropComet(player)
	end)
	applySpeed(player)
end

local function onPlayerAdded(player: Player)
	local profile = PlayerData.Load(player)
	if not player.Parent then
		PlayerData.Release(player)
		return
	end
	local data = profile.Data

	-- Offline earnings
	if data.LastOnline > 0 then
		-- Stardust Vault: +4h cap and +5% offline rate per level
		local vault = upLevel(data, "Vault")
		local away = math.clamp(now() - data.LastOnline, 0, Config.OfflineCapSeconds + vault * 4 * 3600)
		local earned = math.floor(incomeRate(data) * away * (Config.OfflineRate + 0.05 * vault))
		if earned > 0 then
			data.PendingOffline += earned
		end
	end

	-- Keep the camera close enough to read the action (set per player, not in game settings)
	player.CameraMaxZoomDistance = 60

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local stardust = Instance.new("NumberValue")
	stardust.Name = "Stardust"
	stardust.Parent = leaderstats
	local rebirthsStat = Instance.new("IntValue")
	rebirthsStat.Name = "Rebirths"
	rebirthsStat.Value = data.Rebirths or 0
	rebirthsStat.Parent = leaderstats
	leaderstats.Parent = player

	local plot = assignPlot(player)
	if not plot then
		warn("[GameServer] No free plot for", player.Name, "- raise Config.PlotCount or set the server size to", Config.PlotCount)
	end

	refreshAttributes(player)
	renderPlot(player)

	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end

local function onPlayerRemoving(player: Player)
	dropComet(player)

	local plot = playerPlot[player]
	if plot then
		plotOwners[plot.Index] = nil
		clearPlot(plot)
	end
	playerPlot[player] = nil
	bonkReady[player] = nil
	freeShieldUntil[player] = nil
	freeShieldReady[player] = nil

	PlayerData.Release(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		task.spawn(PlayerData.Save, player)
	end
	task.wait(3)
end)

-------------------------------------------------------------------------------
-- Loops
-------------------------------------------------------------------------------

function startShower(byName: string?)
	if byName then
		notifyAll(("%s started a LUCKY METEOR SHOWER!"):format(byName), "Big")
	else
		notifyAll("METEOR SHOWER! Better odds for rare comets!", "Big")
	end
	Fx:FireAllClients("Shower")
	for i = 1, Config.ShowerCount do
		task.delay(i * 0.5, spawnComet, Config.ShowerLuck, true)
	end
end

-- Single drops
task.spawn(function()
	for _ = 1, 3 do
		spawnComet(1)
	end
	while true do
		task.wait(Config.DropInterval)
		spawnComet(1)
	end
end)

-- Meteor showers on a timer (the "restock" players come back for)
task.spawn(function()
	while true do
		Workspace:SetAttribute("NextShowerAt", now() + Config.ShowerInterval)
		task.wait(Config.ShowerInterval)
		startShower(nil)
	end
end)

-- Income, shields, speed boost expiry
task.spawn(function()
	while true do
		task.wait(1)
		for player, profile in PlayerData.All() do
			if player.Parent and playerPlot[player] then
				earn(profile.Data, incomeRate(profile.Data))
				applySpeed(player)
				refreshAttributes(player)
				playerPlot[player].Shield.Transparency = isShielded(player) and 0.4 or 1
				-- One compact income line per base instead of a label per comet
				playerPlot[player].Sign.Text = ("%s's Observatory  Lv %d  +%s/s"):format(
					player.DisplayName,
					observatoryLevel(profile.Data),
					Config.FormatNumber(incomeRate(profile.Data))
				)
				checkIntruders(player, profile)
				refreshBaseExtras(player)
			end
		end
	end
end)

-- Deposits: carriers who reach their own drop zone
task.spawn(function()
	while true do
		task.wait(0.15)
		for player, comet in carrying do
			local plot = playerPlot[player]
			local root = getRoot(player)
			if not comet.Parent then
				carrying[player] = nil
			elseif plot and root then
				local offset = (root.Position - plot.Deposit.Position) * Vector3.new(1, 0, 1)
				if offset.Magnitude < 8 then
					deposit(player)
				end
			end
		end
	end
end)

-- Autosave
task.spawn(function()
	while true do
		task.wait(120)
		for player in PlayerData.All() do
			task.spawn(PlayerData.Save, player)
		end
	end
end)
