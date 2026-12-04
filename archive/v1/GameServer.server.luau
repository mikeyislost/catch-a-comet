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

local function incomeRate(data): number
	local total = 0
	for _, rarityName in data.Comets do
		total += Config.GetRarity(rarityName).Rate
	end
	return total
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
		speed *= Config.CarrySpeedMultiplier
	end
	humanoid.WalkSpeed = speed
end

local function addStardust(player: Player, amount: number)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	profile.Data.Stardust += amount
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
	gui.MaxDistance = 150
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

-- Forward declarations
local pickUp
local renderPlot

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

local function randomArenaPoint(): Vector3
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
	local target = randomArenaPoint()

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
		data.Stardust += sellValue(sold)
		return ("Base full! Swapped out a %s for %s Stardust. Buy more pads in Upgrades."):format(
			sold,
			Config.FormatNumber(sellValue(sold))
		)
	end

	data.Stardust += sellValue(rarityName)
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
		notifyAll(("%s brought home a %s comet!"):format(player.DisplayName, string.upper(rarityName)), "Big")
	end
end

local function trySteal(thief: Player, owner: Player, padIndex: number, expected: string)
	if thief == owner then
		return
	end
	if carrying[thief] then
		Notify:FireClient(thief, "You can only carry one comet at a time!")
		return
	end
	if isShielded(owner) then
		Notify:FireClient(thief, "Their shield is up! Come back later.")
		return
	end
	local profile = PlayerData.Get(owner)
	if not profile or profile.Data.Comets[padIndex] ~= expected then
		return
	end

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
end

local function clearPlot(plot)
	plot.Visuals:ClearAllChildren()
	plot.Sign.Text = "Empty Observatory"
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

local function makeBonker(): Tool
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
	head.CFrame = handle.CFrame * CFrame.new(0, 2.2, 0)
	head.Parent = tool
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = head
	weld.Parent = head

	return tool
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

local startShower -- forward declaration

local function grantProduct(player: Player, key: string)
	local profile = PlayerData.Get(player)
	assert(profile, "no profile")
	local data = profile.Data
	local rate = incomeRate(data)

	if key == "StarterPack" then
		data.Stardust += 500
		storeComet(player, "Rare")
		data.ShieldUntil = math.max(now(), data.ShieldUntil) + 3600
		data.StarterPackBought = true
		renderPlot(player)
		Notify:FireClient(player, "Starter Pack unlocked! Rare comet, 500 Stardust and a 1-hour shield.", "Good")
	elseif key == "DoubleOffline" then
		local pending = data.PendingOffline
		if pending > 0 then
			data.Stardust += pending * 2
			data.PendingOffline = 0
			Notify:FireClient(player, ("Collected %s Stardust (2x)!"):format(Config.FormatNumber(pending * 2)), "Good")
		else
			local amount = math.max(300, rate * 600)
			data.Stardust += amount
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
		data.Stardust += amount
		Notify:FireClient(player, ("+%s Stardust!"):format(Config.FormatNumber(amount)), "Good")
	elseif key == "LuckyShower" then
		startShower(player.DisplayName)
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

Request.OnServerEvent:Connect(function(player: Player, action: unknown)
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
			Fx:FireClient(player, "Upgrade")
			Notify:FireClient(player, "New comet pad unlocked!", "Good")
		end
	elseif action == "Shield" then
		local t = now()
		if (freeShieldReady[player] or 0) > t then
			Notify:FireClient(player, "Shield is recharging.")
		else
			freeShieldUntil[player] = t + Config.FreeShieldDuration
			freeShieldReady[player] = t + Config.FreeShieldDuration + Config.FreeShieldCooldown
			Notify:FireClient(player, ("Shield up for %d seconds!"):format(Config.FreeShieldDuration), "Good")
		end
	elseif action == "TutorialDone" then
		data.TutorialDone = true
	end

	refreshAttributes(player)
end)

-------------------------------------------------------------------------------
-- Players
-------------------------------------------------------------------------------

local function assignPlot(player: Player)
	for index = 1, #Map.Plots do
		if not plotOwners[index] then
			plotOwners[index] = player
			local plot = Map.Plots[index]
			playerPlot[player] = plot
			plot.Sign.Text = player.DisplayName .. "'s Observatory"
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

	local backpack = player:WaitForChild("Backpack")
	local bonker = makeBonker()
	bonker.Activated:Connect(function()
		onBonk(player)
	end)
	bonker.Parent = backpack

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
		local away = math.clamp(now() - data.LastOnline, 0, Config.OfflineCapSeconds)
		local earned = math.floor(incomeRate(data) * away * Config.OfflineRate)
		if earned > 0 then
			data.PendingOffline += earned
		end
	end

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local stardust = Instance.new("NumberValue")
	stardust.Name = "Stardust"
	stardust.Parent = leaderstats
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
				profile.Data.Stardust += incomeRate(profile.Data)
				applySpeed(player)
				refreshAttributes(player)
				playerPlot[player].Shield.Transparency = isShielded(player) and 0.4 or 1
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
