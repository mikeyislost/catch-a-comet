-- GameServer (Script in ServerScriptService)
-- Catch a Comet: comets fall into the crater, players grab them, carry them home,
-- and earn Stardust. Carriers can be bonked, bases can be raided unless shielded.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local MapBuilder = require(script.Parent:WaitForChild("MapBuilder"))
local BaseBuild = require(script.Parent:WaitForChild("BaseBuild"))
local AdminApi = require(script.Parent:WaitForChild("AdminApi"))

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

-- PvP analytics (Creator Dashboard > Analytics > Custom). Field 1 says which way it went.
local AnalyticsService = game:GetService("AnalyticsService")
local function track(player: Player, event: string, value: number?, field: string?)
	pcall(AnalyticsService.LogCustomEvent, AnalyticsService, player, event, value or 1,
		field and { [Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = field } or nil)
end
-- First-session funnel (Creator Dashboard > Analytics > Funnels). Roblox counts each step once
-- per player, so calling a step again is harmless.
local function funnel(player: Player, step: number, name: string)
	pcall(AnalyticsService.LogOnboardingFunnelStepEvent, AnalyticsService, player, step, name)
end
local joinedAt = {} -- [Player] = os.clock() at join (SessionEnd minutes)
-- Lifetime PvP record (shown in the Star Scope)
local function record(player: Player, key: string)
	local profile = PlayerData.Get(player)
	if profile then
		profile.Data.PvP = profile.Data.PvP or {}
		profile.Data.PvP[key] = (profile.Data.PvP[key] or 0) + 1
	end
end
local lastLoss = {} -- [Player] = os.clock() of their last stolen/bonked comet (quit-after-loss)
local stealPairs = {} -- ["thiefId>victimId"] = steals this server (repeat victims)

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

local function perkLevel(data, key: string): number
	return data.Perks and data.Perks[key] or 0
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
	-- Star Forge income booster (Config.StarForge.Boosters)
	local boost = (data.IncomeBoostUntil or 0) > now() and (data.IncomeBoostMult or 1) or 1
	-- Orbital Ring boost (Config.OrbitalRing)
	local ring = (data.RingUntil or 0) > now() and Config.OrbitalRing.Mult or 1
	return total * (1 + 0.1 * upLevel(data, "Refinery")) * boost * ring * (AdminApi.IncomeMult[data] or 1)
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

-- Earned cosmetics and titles (Config item.Earn = { stat, goal }) --------------
local function statValue(data, stat: string): number
	local rarity = string.match(stat, "^Found:(.+)$")
	if rarity then
		return data.Discovered[rarity] and 1 or 0
	elseif stat == "Index" then
		local n = 0
		for _, found in data.Discovered do
			n += found and 1 or 0
		end
		return n
	elseif stat == "Rebirths" then
		return data.Rebirths or 0
	end
	return (data.PvP or {})[stat] or (data.Stats or {})[stat] or 0
end

local function bumpStat(data, stat: string)
	data.Stats = data.Stats or {}
	data.Stats[stat] = (data.Stats[stat] or 0) + 1
end

-- Grants every earned item not owned yet, with one notice listing them
local function checkRewards(player: Player, data)
	local owned = cosmeticsOf(data).Owned
	local names = {}
	for _, cat in Config.CosmeticCategories do
		for _, item in Config.Cosmetics[cat.Key] or {} do
			local id = cat.Key .. "." .. item.Key
			if item.Earn and not owned[id] and statValue(data, item.Earn[1]) >= item.Earn[2] then
				owned[id] = true
				table.insert(names, cat.Key == "Title" and ("title " .. item.Name) or (item.Name .. " " .. string.lower(cat.Name)))
			end
		end
	end
	if #names > 0 then
		Notify:FireClient(player, ("Unlocked %s! Equip in Customize."):format(table.concat(names, ", ")), "Good")
	end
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

local function unlockedTiers(data): number
	return Config.UnlockedTiers(data.Rebirths, data.ResearchTiers)
end

local function researched(data, key: string): boolean
	return data.Research ~= nil and data.Research[key] == true
end

-- Grabs until the guaranteed good comet, less any Research Lab pity research
local function pityCatches(data): number
	local n = Config.PityCatches
	for _, def in Config.Research do
		if def.Pity and researched(data, def.Key) then
			n -= def.Pity
		end
	end
	return n
end

local function canRebirth(data): boolean
	return observatoryLevel(data) >= Config.RebirthMinObsLevel and data.Pads >= Config.RebirthMinPads
end
BaseBuild.CanRebirth = canRebirth

-- Every Stardust gain goes through here so lifetime earnings (the leaderboard stat) stay right.
-- Spending only lowers Stardust, never TotalEarned.
local function earn(data, amount: number)
	data.Stardust += amount
	data.TotalEarned = (data.TotalEarned or 0) + amount
end

local function isShielded(player: Player): boolean
	local profile = PlayerData.Get(player)
	if profile and (profile.Data.ShieldUntil > now() or (profile.Data.GraceLeft or 0) > 0) then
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

local oddsText -- Lucky Shower odds for the shop (defined after playerLuck)
local function refreshAttributes(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	local plot = playerPlot[player]

	player:SetAttribute("Rate", incomeRate(data))
	local bounties = {}
	for _, b in data.Bounties or {} do
		local def = Config.GetBounty(b.Kind)
		table.insert(bounties, { Text = def and def.Text:format(b.Goal) or b.Kind, Progress = b.Progress, Goal = b.Goal })
	end
	player:SetAttribute("Bounties", HttpService:JSONEncode(bounties))
	player:SetAttribute("DailyStreak", data.DailyStreak or 0)
	player:SetAttribute("Pity", data.Pity or 0)
	player:SetAttribute("UnlockedTiers", unlockedTiers(data))
	player:SetAttribute("PityCatches", pityCatches(data))
	player:SetAttribute("ShowerOdds", oddsText(data))
	player:SetAttribute("ResearchPoints", data.ResearchPoints or 0)
	player:SetAttribute("StarCores", data.StarCores or 0)
	for _, perk in Config.Perks do
		player:SetAttribute("Perk_" .. perk.Key, perkLevel(data, perk.Key))
	end
	local done = {}
	for key, on in data.Research or {} do
		if on then
			table.insert(done, key)
		end
	end
	player:SetAttribute("Research", table.concat(done, ","))
	player:SetAttribute("LabBuilt", data.Built ~= nil and data.Built.Lab == true)
	player:SetAttribute("SpeedLevel", data.SpeedLevel)
	player:SetAttribute("Pads", data.Pads)
	player:SetAttribute("CometCount", #data.Comets)
	player:SetAttribute("ShieldUntil", math.max(data.ShieldUntil, freeShieldUntil[player] or 0, (data.GraceLeft or 0) > 0 and now() + data.GraceLeft or 0))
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
	checkRewards(player, data)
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
	player:SetAttribute("Set_Shake", data.Settings.Shake)
	player:SetAttribute("Set_MasterVolume", data.Settings.MasterVolume)
	player:SetAttribute("Set_GameVolume", data.Settings.GameVolume)
	player:SetAttribute("Set_MusicVolume", data.Settings.MusicVolume)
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
	local titleKey = equipped(data, "Title")
	local title = titleKey ~= Config.DefaultCosmetic("Title") and Config.GetCosmetic("Title", titleKey) or nil
	if head and not title and rebirths == 0 and head:FindFirstChild("RebirthTag") then
		head.RebirthTag:Destroy()
	end
	if head and (rebirths > 0 or title) then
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
		-- the head tag shows your title (if any) and rebirths
		local text = (tag :: BillboardGui):FindFirstChild("Text") :: TextLabel
		if title then
			text.Text = rebirths > 0 and ("%s · R%d"):format(title.Name, rebirths) or title.Name
			text.TextColor3 = title.Color or Color3.new(1, 1, 1);
			(tag :: BillboardGui).Size = UDim2.fromOffset(200, 26)
		else
			text.Text = ("Rebirth %d"):format(rebirths)
			text.TextColor3 = Color3.fromRGB(200, 120, 255);
			(tag :: BillboardGui).Size = UDim2.fromOffset(80, 26)
		end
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
	local speed = Config.BaseWalkSpeed + data.SpeedLevel * Config.SpeedPerLevel + 2 * perkLevel(data, "SwiftBoots")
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
					if math.abs(rel.X) < 91 and math.abs(rel.Z) < 91 then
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
-- Bounties and the daily reward (Config.Bounties, Config.Daily)
-------------------------------------------------------------------------------

local function bountyAllowed(def): boolean
	return #Players:GetPlayers() >= (def.MinPlayers or 1)
end

-- Drops bounties that no longer exist or need more players than are here, then tops up to
-- Config.BountySlots with kinds the player doesn't have yet.
local function fillBounties(data)
	local list = {}
	local have = {}
	for _, b in data.Bounties or {} do
		local def = Config.GetBounty(b.Kind)
		if def and bountyAllowed(def) and not have[b.Kind] then
			table.insert(list, b)
			have[b.Kind] = true
		end
	end
	while #list < Config.BountySlots do
		local pool = {}
		for _, def in Config.Bounties do
			if not have[def.Kind] and bountyAllowed(def) then
				table.insert(pool, def)
			end
		end
		if #pool == 0 then
			break
		end
		local def = pool[math.random(#pool)]
		table.insert(list, { Kind = def.Kind, Goal = def.Goals[math.random(#def.Goals)], Progress = 0 })
		have[def.Kind] = true
	end
	data.Bounties = list
end

local function bountyProgress(player: Player, kind: string)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	for i, b in data.Bounties or {} do
		if b.Kind == kind then
			b.Progress += 1
			if b.Progress >= b.Goal then
				local def = Config.GetBounty(kind)
				local pay = math.max(Config.BountyMinStardust, math.floor(incomeRate(data) * def.Seconds * b.Goal))
				earn(data, pay)
				data.ResearchPoints = (data.ResearchPoints or 0) + def.RP
				table.remove(data.Bounties, i)
				fillBounties(data)
				Notify:FireClient(player, ("Bounty done: %s! +%s Stardust, +%d RP"):format(def.Text:format(b.Goal), Config.FormatNumber(pay), def.RP), "Good")
				track(player, "BountyDone", 1, kind)
				Fx:FireClient(player, "Upgrade")
			end
			break
		end
	end
	refreshAttributes(player)
end

local function claimDaily(player: Player, data)
	local today = math.floor(os.time() / 86400)
	if (data.DailyDay or 0) >= today then
		return
	end
	local streak = (data.DailyDay == today - 1) and (data.DailyStreak or 0) % #Config.Daily.Seconds + 1 or 1
	data.DailyDay = today
	data.DailyStreak = streak
	bumpStat(data, "DaysPlayed") -- never resets (login cosmetics and titles)
	local pay = math.max(Config.Daily.DailyMinStardust, math.floor(incomeRate(data) * Config.Daily.Seconds[streak]))
	earn(data, pay)
	local extra = ""
	if streak == #Config.Daily.Seconds then
		data.StarCores = (data.StarCores or 0) + Config.Daily.Day7Cores
		extra = (" and %d Star Core"):format(Config.Daily.Day7Cores)
	end
	Notify:FireClient(player, ("Daily reward, day %d of %d: +%s Stardust%s! Come back tomorrow for more."):format(streak, #Config.Daily.Seconds, Config.FormatNumber(pay), extra), "Good")
	refreshAttributes(player)
end

-------------------------------------------------------------------------------
-- Comet parts
-------------------------------------------------------------------------------

-- Picks a position (1-6) in a player's 6-tier window. `luck` multiplies the weights of the
-- window's 3rd tier and up.
local function rollWindowPos(luck: number): number
	local weights, total = {}, 0
	for pos, w in Config.WindowWeights do
		weights[pos] = pos >= 3 and w * luck or w
		total += weights[pos]
	end
	local roll = math.random() * total
	for i, w in weights do
		roll -= w
		if roll <= 0 then
			return i
		end
	end
	return #weights
end

-- A player's luck for one meteor: the meteor's own luck, plus Uplink and Lucky Sky
local function playerLuck(data, luck: number): number
	return (luck + Config.UplinkLuckPerLevel * upLevel(data, "Uplink")) * (1 + 0.05 * perkLevel(data, "LuckySky"))
end

-- Chance of each tier in a player's window for one meteor of this luck: the same weights as
-- rollWindowPos, plus the Telescope's one-tier bump (never past the top tier). Pity not included.
local function windowOdds(data, luck: number): { number }
	local w, total = {}, 0
	for pos, x in Config.WindowWeights do
		w[pos] = pos >= 3 and x * luck or x
		total += w[pos]
	end
	local b = math.min(1, 0.03 * upLevel(data, "Telescope"))
	local odds = {}
	for pos in w do
		odds[pos] = w[pos] / total * (pos < #w and 1 - b or 1) + (pos > 1 and w[pos - 1] / total * b or 0)
	end
	return odds
end

-- Paid random items policy: the Lucky Shower changes odds, so the shop shows the real ones first.
-- One line per tier: "Name  normal% -> shower%"
function oddsText(data): string
	local normal, shower = windowOdds(data, playerLuck(data, 1)), windowOdds(data, playerLuck(data, Config.ShowerLuck))
	local function pct(x: number): string
		return x >= 0.01 and ("%.1f%%"):format(x * 100) or ("%.2f%%"):format(x * 100)
	end
	local bottom = unlockedTiers(data) - #Config.WindowWeights
	local lines = {}
	for pos = #normal, 1, -1 do
		table.insert(lines, ("%s  %s -> %s"):format(Config.Rarities[bottom + pos].Name, pct(normal[pos]), pct(shower[pos])))
	end
	return table.concat(lines, "\n")
end

-- Rolls a rarity from this player's own 6-tier window (rebirths and research slide it up),
-- or uses `pos` if it was rolled already (a meteor's hint). Also runs the pity meter.
local function rollRarity(data, luck: number, pos: number?): (string, boolean)
	pos = pos or rollWindowPos(luck)
	local pityHit = false
	if pos >= 4 then
		data.Pity = 0
	else
		data.Pity = (data.Pity or 0) + 1
		if data.Pity >= pityCatches(data) then
			pos, data.Pity, pityHit = 4, 0, true
		end
	end
	local bottom = unlockedTiers(data) - #Config.WindowWeights
	return Config.Rarities[bottom + pos].Name, pityHit
end

local function cometSize(rarityName: string): Vector3
	-- grows per rarity, capped so the top tiers still fit on a pad
	return Vector3.new(3.5, 3.5, 3.5) * (1 + (math.min(Config.RarityIndex(rarityName), 9) - 1) * 0.12)
end

local function makeComet(rarityName: string): Part
	local rarity = Config.GetRarity(rarityName)
	local comet = Instance.new("Part")
	comet.Name = "Comet"
	comet.Shape = Enum.PartType.Ball
	comet.Size = cometSize(rarityName)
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

-- Each landed meteor's roll for every player in the server, made when it lands so each
-- client can be shown a hint of its own roll. Used when that player grabs it.
local meteorRolls: { [Part]: { [Player]: number } } = setmetatable({}, { __mode = "k" }) :: any

-- An unrevealed meteor: no rarity until someone grabs it (rolled from the grabber's table)
local METEOR_GLOW = Color3.fromRGB(255, 130, 50)
local LUCKY_GLOW = Color3.fromRGB(255, 210, 80)
local function makeMeteor(lucky: boolean): Part
	local meteor = makeComet(Config.Rarities[1].Name)
	meteor:SetAttribute("Rarity", nil)
	meteor.Material = Enum.Material.Slate
	meteor.Color = Color3.fromRGB(85, 75, 80)
	local glow = lucky and LUCKY_GLOW or METEOR_GLOW
	local light = meteor:FindFirstChildOfClass("PointLight")
	if light then
		light.Color = glow
		light.Brightness = lucky and 2 or 1
	end
	local sparkles = meteor:FindFirstChild("Sparkles") :: ParticleEmitter?
	if sparkles then
		sparkles.Color = ColorSequence.new(glow)
		sparkles.Rate = lucky and 40 or 12
	end
	local gui = meteor:FindFirstChildOfClass("BillboardGui")
	local label = gui and gui:FindFirstChildOfClass("TextLabel")
	if label then
		label.Text = lucky and "LUCKY\nmeteor" or "Meteor"
		label.TextColor3 = glow
	end
	if gui then
		gui.Enabled = false -- no name over unrevealed meteors: a shower's cluster stacked them into a wall of text
	end
	return meteor
end

local function addPrompt(comet: Part, actionText: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	local rarityName = comet:GetAttribute("Rarity")
	prompt.ObjectText = rarityName and (rarityName .. " Comet") or "Meteor"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = comet
	return prompt
end

-- Observatory dome meshes (Eli's CAC_Dome_T1..T3 in ServerStorage.DomeMeshes) sit on the
-- tower once it's built. The tier follows the Telescope: T2 at Lv 5, T3 at Lv 9.
local DOME_TEMPLATES = game:GetService("ServerStorage"):FindFirstChild("DomeMeshes")

local function domeTierFor(telescopeLevel: number): number
	if telescopeLevel >= 9 then
		return 3
	elseif telescopeLevel >= 7 then
		return 2
	end
	return 1
end

-- Puts the tier's dome mesh on the plot's tower (nil removes it). Keeps colour/material.
local function setDomeTier(plot, tier: number?): boolean
	local current = plot.Model:FindFirstChild("Dome") :: BasePart?
	if not tier then
		if current then
			current:Destroy()
			return true
		end
		return false
	end
	local template = DOME_TEMPLATES and DOME_TEMPLATES:FindFirstChild("T" .. tier) :: BasePart?
	if not template or (current and current:GetAttribute("Tier") == tier) then
		return false
	end
	local dome = template:Clone()
	dome.Name = "Dome"
	dome:SetAttribute("Tier", tier)
	dome.Size = template.Size * (BaseBuild.DOME_DIAMETER / math.max(template.Size.X, template.Size.Z))
	dome.CanCollide = false -- the stair comes up inside the dome
	dome:SetAttribute("Height", dome.Size.Y)
	-- base sits on the rotunda roof, opening faces the crater (-Z)
	local t = BaseBuild.TOWER
	dome.CFrame = plot.Origin * CFrame.new(t.X, BaseBuild.TOWER_TOP + dome.Size.Y / 2, t.Z)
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

-- Forward declarations
local pickUp
local renderPlot
local renderBase
local clearBase
local applyCosmetics
local resetCosmetics
local refreshBaseExtras -- tycoon buy buttons + Comet Index wall (defined further down)

-- Recolour a comet in place (used by the Telescope upgrade)
local function retintComet(comet: Part, rarityName: string)
	local rarity = Config.GetRarity(rarityName)
	comet:SetAttribute("Rarity", rarityName)
	comet.Color = rarity.Color
	comet.Size = cometSize(rarityName)
	comet.Material = Enum.Material.Neon -- a revealed meteor turns into a glowing comet
	local light = comet:FindFirstChildOfClass("PointLight")
	if light then
		light.Color = rarity.Color
		light.Brightness = 2
	end
	local sparkles = comet:FindFirstChild("Sparkles")
	if sparkles then
		(sparkles :: ParticleEmitter).Color = ColorSequence.new(rarity.Color);
		(sparkles :: ParticleEmitter).Rate = 10 + Config.RarityIndex(rarityName) * 8
	end
	local gui = comet:FindFirstChildOfClass("BillboardGui")
	local label = gui and gui:FindFirstChildOfClass("TextLabel")
	if gui then
		gui.Enabled = true
	end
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

local function randomArenaPoint(inCore: boolean): Vector3
	-- Lucky single drops land in the glowing impact core in the middle of the crater
	if inCore and Map.CoreRadius then
		local rc = math.sqrt(math.random()) * Map.CoreRadius
		local ac = math.random() * math.pi * 2
		return Vector3.new(math.cos(ac) * rc, 2.5, math.sin(ac) * rc)
	end
	local r = math.sqrt(math.random()) * Map.ArenaRadius * 0.85
	local a = math.random() * math.pi * 2
	return Vector3.new(math.cos(a) * r, 2.5, math.sin(a) * r)
end

local function spawnComet(luck: number, ignoreCap: boolean?, forcedRarity: string?, at: Vector3?)
	if not ignoreCap and arenaCometCount >= Config.MaxCometsInArena then
		return
	end
	arenaCometCount += 1

	-- Meteors fall unrevealed. Lucky ones (showers, and the share that lands in the core)
	-- roll with extra luck for whoever grabs them. Admin-spawned comets come pre-revealed.
	local inCore = not forcedRarity and luck <= 1 and math.random() < Config.CoreChance
	local meteorLuck = luck > 1 and luck or (inCore and Config.CoreLuck or 1)
	local lucky = meteorLuck > 1
	local target = at or randomArenaPoint(inCore)
	local glowColor = forcedRarity and Config.GetRarity(forcedRarity).Color or (lucky and LUCKY_GLOW or METEOR_GLOW)

	-- Satellite Uplink: pings where lucky meteors land
	if lucky then
		for player, profile in PlayerData.All() do
			if player.Parent and upLevel(profile.Data, "Uplink") > 0 then
				Fx:FireClient(player, "Uplink", target, LUCKY_GLOW)
				if inCore then
					Notify:FireClient(player, "Uplink: a LUCKY meteor is landing in the core!", "Good")
				end
			end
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

	-- Each player's roll is made now, so Telescope 10 can show the good ones before they land
	local rolls = {}
	if not forcedRarity then
		for player, profile in PlayerData.All() do
			if player.Parent then
				local data = profile.Data
				rolls[player] = rollWindowPos(playerLuck(data, meteorLuck))
				if rolls[player] >= 4 and upLevel(data, "Telescope") >= 10 then
					Fx:FireClient(player, "Uplink", target, Config.Rarities[unlockedTiers(data) - #Config.WindowWeights + rolls[player]].Color)
				end
			end
		end
	end

	task.delay(Config.LandingWarning - 0.6, function()
		local comet = forcedRarity and makeComet(forcedRarity) or makeMeteor(lucky)
		comet:SetAttribute("Luck", meteorLuck)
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

		Fx:FireAllClients("Impact", target, glowColor)
		placeInArena(comet, target)
		if not forcedRarity then
			-- Hint: every player gets a faint tint of the rarity this meteor would be for them
			-- (only they see it). Pity and the Telescope can still lift it at pickup.
			for player, profile in PlayerData.All() do
				if player.Parent then
					local data = profile.Data
					rolls[player] = rolls[player] or rollWindowPos(playerLuck(data, meteorLuck))
					local bottom = unlockedTiers(data) - #Config.WindowWeights
					Fx:FireClient(player, "MeteorHint", comet, Config.Rarities[bottom + rolls[player]].Color)
				end
			end
			meteorRolls[comet] = rolls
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
		local profile = PlayerData.Get(player)
		if profile and not comet:GetAttribute("Rarity") then
			-- Reveal: roll from the grabber's own drop table. The rarity sticks from now on,
			-- through bonks, drops and steals.
			local data = profile.Data
			local rolls = meteorRolls[comet]
			meteorRolls[comet] = nil
			local rarityName, pityHit = rollRarity(data, playerLuck(data, comet:GetAttribute("Luck") or 1), rolls and rolls[player])
			funnel(player, 2, "First pickup")
			-- Telescope: +3% per level to bump it one more tier (never past what you've unlocked)
			local idx = Config.RarityIndex(rarityName)
			local tele = upLevel(data, "Telescope")
			local bumped = tele > 0 and idx < unlockedTiers(data) and math.random() < 0.03 * tele
			if bumped then
				rarityName = Config.Rarities[idx + 1].Name
				idx += 1
			end
			retintComet(comet, rarityName)
			bountyProgress(player, "Catch")
			Fx:FireClient(player, "Pickup", comet.Position, comet.Color)
			local goodTier = Config.Rarities[unlockedTiers(data) - #Config.WindowWeights + 4].Name
			if pityHit then
				Notify:FireClient(player, ("Guaranteed %s+ after a dry streak: it's a %s comet!"):format(goodTier, string.upper(rarityName)), "Good")
			elseif bumped then
				Notify:FireClient(player, ("Telescope boost! It's a %s comet!"):format(string.upper(rarityName)), "Good")
			elseif (data.Pity or 0) > 0 and pityCatches(data) - data.Pity <= 3 then
				-- visible pity: the last few grabs before the guarantee count down
				local left = pityCatches(data) - data.Pity
				Notify:FireClient(player, ("%s+ guaranteed within %d grab%s"):format(goodTier, left, left == 1 and "" or "s"))
			elseif idx >= 3 then
				Notify:FireClient(player, ("It's a %s comet!"):format(string.upper(rarityName)), "Good")
			end
			if idx >= 5 then
				local article = string.find(rarityName, "^[AEIOU]") and "an" or "a"
				notifyAll(("%s found %s %s comet!"):format(player.DisplayName, article, string.upper(rarityName)), "Big")
			end
			refreshAttributes(player)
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
	if not Config.IsForged(rarityName) then
		data.Discovered[rarityName] = true
	end
	-- Research Points: the comet's rarity number (Common 1 .. Singularity 12)
	local rp = Config.RarityIndex(rarityName)
	data.ResearchPoints = (data.ResearchPoints or 0) + rp
	local rpNote = (data.Built and data.Built.Lab) and ("  +%d RP"):format(rp) or ""

	if #data.Comets < data.Pads then
		table.insert(data.Comets, rarityName)
		return ("%s comet stored! +%s Stardust/s%s"):format(rarityName, Config.FormatNumber(Config.GetRarity(rarityName).Rate), rpNote)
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
		return ("Base full! Swapped out a %s for %s Stardust. Buy more pads in Upgrades.%s"):format(
			sold,
			Config.FormatNumber(sellValue(sold)),
			rpNote
		)
	end

	earn(data, sellValue(rarityName))
	return ("Base full! Sold the %s for %s Stardust. Buy more pads in Upgrades.%s"):format(
		rarityName,
		Config.FormatNumber(sellValue(rarityName)),
		rpNote
	)
end

-- Orbital Ring (Rebirth 6 wing): comets brought home within the level's Window seconds of each
-- other build a chain; at Links the ring is charged, and its owner presses it for Seconds of
-- x Mult income while arena comets near them slide toward them. Numbers: Config.OrbitalRing
local ringChain = {} -- [Player] = { Count = links, At = os.clock() of the last delivery }

local function ringLevel(data)
	return Config.OrbitalRing.Levels[upLevel(data, "Ring")] or Config.OrbitalRing.Levels[0]
end

local function ringChainCount(player: Player, data): number
	local c = ringChain[player]
	if not c then
		return 0
	end
	local lv = ringLevel(data)
	if c.Count >= lv.Links then
		return lv.Links -- a charged ring keeps its charge until it's used
	end
	return os.clock() - c.At <= lv.Window and c.Count or 0
end

local function ringText(player: Player, data): string
	local lv = ringLevel(data)
	local left = (data.RingUntil or 0) - now()
	if left > 0 then
		return ("Orbital Ring\nACTIVE: x%d income, %d s"):format(Config.OrbitalRing.Mult, left)
	end
	local n = ringChainCount(player, data)
	if n >= lv.Links then
		return "Orbital Ring\nCHARGED! Press E"
	end
	return ("Orbital Ring\nChain %d/%d\nBring comets home %d s apart"):format(n, lv.Links, lv.Window)
end

-- Counts a delivery toward the chain. Returns text for the deposit message.
local function ringOnDeposit(player: Player): string
	local profile = PlayerData.Get(player)
	local data = profile and profile.Data
	if not data or not (data.Built and data.Built.Ring) or (data.RingUntil or 0) > now() then
		return ""
	end
	local lv = ringLevel(data)
	local n = ringChainCount(player, data)
	if n >= lv.Links then
		return ""
	end
	n += 1
	ringChain[player] = { Count = n, At = os.clock() }
	if n >= lv.Links then
		Notify:FireClient(player, "Orbital Ring CHARGED! Press it in your Refinery wing.", "Big")
	end
	return ("  Ring chain %d/%d"):format(n, lv.Links)
end

local function useRing(player: Player)
	local profile = PlayerData.Get(player)
	local data = profile and profile.Data
	if not data or not (data.Built and data.Built.Ring) then
		return
	end
	local lv = ringLevel(data)
	if (data.RingUntil or 0) > now() then
		Notify:FireClient(player, "The Orbital Ring is already active.")
		return
	elseif ringChainCount(player, data) < lv.Links then
		Notify:FireClient(player, ("Charge the ring first: bring %d comets home, each within %d s of the last."):format(lv.Links, lv.Window), "Bad")
		return
	end
	ringChain[player] = nil
	data.RingUntil = now() + lv.Seconds
	refreshAttributes(player)
	Notify:FireClient(player, ("ORBITAL RING! x%d income for %d s, and comets near you drift your way."):format(Config.OrbitalRing.Mult, lv.Seconds), "Big")
end

-- While a player's ring is active, arena comets within PullRadius slide toward them
task.spawn(function()
	local cfg = Config.OrbitalRing
	while true do
		local dt = task.wait(0.1)
		for _, player in Players:GetPlayers() do
			local profile = PlayerData.Get(player)
			local root = getRoot(player)
			if profile and root and (profile.Data.RingUntil or 0) > now() then
				for _, comet in Map.Comets:GetChildren() do
					if comet:IsA("BasePart") and comet:GetAttribute("State") == "Arena" then
						-- shortcut: slides flat at the comet's own height; drop to the ground if the crater floor needs it
						local offset = Vector3.new(root.Position.X - comet.Position.X, 0, root.Position.Z - comet.Position.Z)
						local d = offset.Magnitude
						if d > 4 and d < cfg.PullRadius then
							comet.CFrame += offset.Unit * math.min(d - 4, cfg.PullSpeed * dt)
						end
					end
				end
			end
		end
	end
end)

-- Star Scope (the Dome, B11): mark a rival base; a heist on it pays a bonus. Config.StarScope
local scopeMark = {} -- [Player] = { Target = Player, Until = unix time }
local scopeReady = {} -- [Player] = unix time
local scopeLast = {} -- [Player] = UserId of the last base they marked (no marking it twice in a row)

local function heistSeconds(data): number
	return Config.StarScope.HeistSeconds + Config.StarScope.PerTelescope * math.max(0, upLevel(data, "Telescope") - 8)
end

-- x(their income / yours), 1..LeaderMax: robbing someone richer pays more
local function leaderMult(thiefData, targetData): number
	return math.clamp(incomeRate(targetData) / math.max(incomeRate(thiefData), 1), 1, Config.StarScope.LeaderMax)
end

local function clearMark(player: Player)
	scopeMark[player] = nil
	player:SetAttribute("ScopeTarget", nil)
end

local function bestComet(data): string?
	local best, bestRate = nil, -1
	for _, r in data.Comets do
		local rate = Config.GetRarity(r).Rate
		if rate > bestRate then
			best, bestRate = r, rate
		end
	end
	return best
end

local function useScope(player: Player)
	local profile = PlayerData.Get(player)
	if not (profile and profile.Data.Built and profile.Data.Built.B11) then
		return
	end
	local rivals = {}
	for _, other in Players:GetPlayers() do
		local p = other ~= player and PlayerData.Get(other)
		if p then
			table.insert(rivals, { Id = other.UserId, Name = other.DisplayName, Best = bestComet(p.Data), Count = #p.Data.Comets, Shielded = isShielded(other), New = (p.Data.GraceLeft or 0) > 0, Last = scopeLast[player] == other.UserId, Mult = leaderMult(profile.Data, p.Data) })
		end
	end
	local mark = scopeMark[player]
	Fx:FireClient(player, "OpenScope", rivals, {
		Target = mark and mark.Target.DisplayName,
		MarkLeft = mark and math.max(0, mark.Until - now()) or 0,
		ReadyIn = math.max(0, (scopeReady[player] or 0) - now()),
		HeistSeconds = heistSeconds(profile.Data),
		Record = profile.Data.PvP or {},
	})
end

local function scopeMarkRequest(player: Player, targetId: unknown)
	local profile = PlayerData.Get(player)
	if not (profile and profile.Data.Built and profile.Data.Built.B11) or type(targetId) ~= "number" then
		return
	end
	if (scopeReady[player] or 0) > now() then
		Notify:FireClient(player, ("The Star Scope is recalibrating: %d s."):format(scopeReady[player] - now()))
		return
	end
	local target = Players:GetPlayerByUserId(targetId)
	local tp = target and target ~= player and PlayerData.Get(target)
	if not tp then
		Notify:FireClient(player, "That player isn't here any more.", "Bad")
		return
	end
	if #tp.Data.Comets <= 1 then
		Notify:FireClient(player, "They're down to their last comet. Nothing to steal!", "Bad")
		return
	end
	if scopeLast[player] == target.UserId then
		Notify:FireClient(player, ("You marked %s last time. Pick a different base!"):format(target.DisplayName), "Bad")
		return
	end
	if isShielded(target) then
		Notify:FireClient(player, "Their shield is up. Pick another base!", "Bad")
		return
	end
	scopeLast[player] = target.UserId
	track(player, "ScopeMark")
	local mark = { Target = target, Until = now() + Config.StarScope.MarkSeconds }
	scopeMark[player] = mark
	scopeReady[player] = now() + Config.StarScope.Cooldown
	player:SetAttribute("ScopeTarget", target.UserId) -- clients draw the pillar / the red glow
	task.delay(Config.StarScope.MarkSeconds, function()
		if scopeMark[player] == mark then
			clearMark(player)
		end
	end)
	Notify:FireClient(target, ("%s marked your base with their Star Scope! Guard your pads or raise your shield."):format(player.DisplayName), "Bad")
	Fx:FireClient(target, "Alarm")
	Notify:FireClient(player, ("Marked %s's base for %d s. Steal a comet and get it home for a heist bonus!"):format(target.DisplayName, Config.StarScope.MarkSeconds), "Good")
end

-- Deposit of a comet stolen from your marked target: one-off bonus. Returns a message suffix.
local function heistBonus(player: Player, stolenFrom: number?, rarityName: string): string
	local mark = scopeMark[player]
	local profile = PlayerData.Get(player)
	if not (stolenFrom and mark and profile and mark.Until > now() and mark.Target.UserId == stolenFrom) then
		return ""
	end
	local tp = PlayerData.Get(mark.Target)
	local mult = tp and leaderMult(profile.Data, tp.Data) or 1
	local bonus = Config.GetRarity(rarityName).Rate * heistSeconds(profile.Data) * mult
	earn(profile.Data, bonus)
	track(player, "Heist", math.floor(mult * 10) / 10)
	record(player, "Heists")
	clearMark(player)
	if mark.Target.Parent then
		Notify:FireClient(mark.Target, ("%s pulled off a heist on your base."):format(player.DisplayName), "Bad")
	end
	return ("  HEIST! +%s Stardust"):format(Config.FormatNumber(bonus))
end

-- Shower Scanner: a shared co-op bar during each shower (Config.Scanner)
local scanner = nil -- { Until, Goal, Progress, Done, Who = { [Player] = true } }
local function scannerDeposit(player: Player)
	if not scanner or scanner.Done or now() > scanner.Until then
		return
	end
	scanner.Progress += 1
	scanner.Who[player] = true
	Workspace:SetAttribute("ScannerProgress", scanner.Progress)
	if scanner.Progress < scanner.Goal then
		return
	end
	scanner.Done = true
	local cfg = Config.Scanner
	notifyAll("SHOWER SCANNER COMPLETE! Everyone who brought a comet home gets a bonus.", "Big")
	for p in scanner.Who do
		local profile = p.Parent and PlayerData.Get(p)
		if profile then
			local pay = math.max(cfg.MinStardust, math.floor(incomeRate(profile.Data) * cfg.Seconds))
			earn(profile.Data, pay)
			profile.Data.ResearchPoints = (profile.Data.ResearchPoints or 0) + cfg.RP
			bumpStat(profile.Data, "Scanners")
			Notify:FireClient(p, ("Scanner bonus: +%s Stardust, +%d RP"):format(Config.FormatNumber(pay), cfg.RP), "Good")
			Fx:FireClient(p, "Upgrade")
			track(p, "ScannerDone", scanner.Goal)
			refreshAttributes(p)
		end
	end
end

local function deposit(player: Player)
	local comet = carrying[player]
	if not comet then
		return
	end
	carrying[player] = nil
	local rarityName = comet:GetAttribute("Rarity") :: string
	local stolenFrom = comet:GetAttribute("StolenFrom")
	comet:Destroy()

	local heist = heistBonus(player, stolenFrom, rarityName)
	local message = storeComet(player, rarityName) .. ringOnDeposit(player) .. heist
	funnel(player, 3, "First deposit")
	local depositProfile = PlayerData.Get(player)
	if depositProfile then
		bumpStat(depositProfile.Data, "Delivered")
	end
	scannerDeposit(player)
	bountyProgress(player, "Deliver")
	if Config.RarityIndex(rarityName) >= 3 then
		bountyProgress(player, "Rare")
	end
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
	-- A moment worth sharing (Epic-or-better for you, or a heist): the client may offer an invite
	local profile = PlayerData.Get(player)
	if heist ~= "" or (profile and Config.RarityIndex(rarityName) - (unlockedTiers(profile.Data) - #Config.WindowWeights) >= 4) then
		Fx:FireClient(player, "InviteMoment")
	end
end

-- Star Forge: load the comet you carry (Inputs of one rarity start a burn), or collect a
-- finished Forged Star, which is stored like a comet brought home. Numbers: Config.StarForge
local function forgeLevel(data)
	return Config.StarForge.Levels[upLevel(data, "Forge")] or Config.StarForge.Levels[0]
end

local function forgeText(data): string
	local f = data.Forge
	if f and f.ReadyAt then
		local left = f.ReadyAt - os.time()
		return left > 0 and ("Star Forge\nForged %s in %d s"):format(f.Out, left) or ("Star Forge\nForged %s ready! (E)"):format(f.Out)
	elseif f and f.Rarity then
		return ("Star Forge\n%d/%d %s"):format(f.Count, Config.StarForge.Inputs, f.Rarity)
	end
	return ("Star Forge\nBring %d comets of one rarity"):format(Config.StarForge.Inputs)
end

local function rollBooster()
	local total = 0
	for _, b in Config.StarForge.Boosters do
		total += b.Weight
	end
	local pick = math.random() * total
	for _, b in Config.StarForge.Boosters do
		pick -= b.Weight
		if pick <= 0 then
			return b
		end
	end
	return Config.StarForge.Boosters[1]
end

local function applyBooster(player: Player, data, booster, fusedRarity: string): string
	if booster.Kind == "Income" then
		data.IncomeBoostMult = booster.Mult
		data.IncomeBoostUntil = math.max(now(), data.IncomeBoostUntil or 0) + booster.Seconds
	elseif booster.Kind == "Speed" then
		data.SpeedBoostAmount = math.max(booster.Amount, data.SpeedBoostUntil > now() and data.SpeedBoostAmount or 0)
		data.SpeedBoostUntil = math.max(now(), data.SpeedBoostUntil) + booster.Seconds
		applySpeed(player)
	elseif booster.Kind == "Comet" then
		storeComet(player, fusedRarity)
	end
	return booster.Name
end

local function useForge(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	if not (data.Built and data.Built.Forge) then
		return
	end
	local f = data.Forge or {}
	data.Forge = f
	if f.ReadyAt then
		if os.time() < f.ReadyAt then
			Notify:FireClient(player, ("The forge is still burning: %d s left."):format(f.ReadyAt - os.time()))
			return
		end
		local name = "Forged " .. f.Out
		local message = storeComet(player, name)
		if f.Booster then
			message ..= "  Booster: " .. f.Booster .. "!"
		end
		data.Forge = nil
		renderPlot(player)
		refreshAttributes(player)
		Fx:FireClient(player, "Upgrade")
		Notify:FireClient(player, message, "Good")
		return
	end
	local comet = carrying[player]
	if not comet then
		Notify:FireClient(player, (string.gsub(forgeText(data), "\n", ": ")))
		return
	end
	local rarityName = comet:GetAttribute("Rarity") :: string?
	if not rarityName then
		return
	end
	local idx = Config.RarityIndex(rarityName)
	if Config.IsForged(rarityName) then
		Notify:FireClient(player, "A Forged Star can't be forged again.", "Bad")
		return
	elseif idx >= #Config.Rarities then
		Notify:FireClient(player, "Singularity is already the top rarity.", "Bad")
		return
	elseif f.Rarity and f.Rarity ~= rarityName then
		Notify:FireClient(player, ("The forge is loaded with %s comets. Bring %s, or place this one."):format(f.Rarity, f.Rarity), "Bad")
		return
	end
	carrying[player] = nil
	comet:Destroy()
	applySpeed(player)
	f.Rarity = rarityName
	f.Count = (f.Count or 0) + 1
	if f.Count >= Config.StarForge.Inputs then
		local lv = forgeLevel(data)
		local double = math.random() < lv.Double
		f.Out = Config.Rarities[math.min(#Config.Rarities, idx + (double and 2 or 1))].Name
		f.ReadyAt = os.time() + lv.Burn
		f.Booster = math.random() < lv.Booster and applyBooster(player, data, rollBooster(), rarityName) or nil
		f.Rarity, f.Count = nil, nil
		local extra = (double and "  DOUBLE TIER-UP!" or "") .. (f.Booster and ("  Booster: " .. f.Booster .. "!") or "")
		Notify:FireClient(player, ("Forging a Forged %s! Ready in %d s.%s"):format(f.Out, lv.Burn, extra), "Good")
	else
		Notify:FireClient(player, ("%d/%d %s comets in the forge."):format(f.Count, Config.StarForge.Inputs, rarityName), "Good")
	end
	renderPlot(player)
	refreshAttributes(player)
end

-- Deep Vault (Rebirth 7 wing): bank the comet you carry (safe from thieves, earns into the vault
-- with a growing multiplier, offline too), or press empty-handed to collect. Numbers: Config.DeepVault
local function deepLevel(data)
	return Config.DeepVault.Levels[upLevel(data, "Deep")] or Config.DeepVault.Levels[0]
end

local function deepBanked(data): number
	local max = deepLevel(data).Max
	local paid = data.DeepVaultPaid or 0
	local stop = math.min(now(), paid + Config.DeepVault.CapHours * 3600)
	local total = 0
	for _, e in data.DeepVault or {} do
		total += Config.DeepVaultEarned(Config.GetRarity(e.R).Rate, e.At, math.max(e.At, paid), stop, max)
	end
	return math.floor(total)
end

local function deepText(data): string
	local vault = data.DeepVault or {}
	local slots = deepLevel(data).Slots
	if #vault == 0 then
		return ("Deep Vault  0/%d\nBank a comet here"):format(slots)
	end
	return ("Deep Vault  %d/%d\n%s banked (E)"):format(#vault, slots, Config.FormatNumber(deepBanked(data)))
end

local function useDeep(player: Player)
	local profile = PlayerData.Get(player)
	if not profile then
		return
	end
	local data = profile.Data
	if not (data.Built and data.Built.Deep) then
		return
	end
	data.DeepVault = data.DeepVault or {}
	local vault = data.DeepVault
	local comet = carrying[player]
	if not comet then
		local amount = deepBanked(data)
		if amount <= 0 then
			Notify:FireClient(player, "Carry a comet here to bank it in the Deep Vault. Banked comets are safe and earn more the longer they stay.")
			return
		end
		earn(data, amount)
		data.DeepVaultPaid = now()
		refreshAttributes(player)
		Fx:FireClient(player, "Upgrade")
		Notify:FireClient(player, ("Collected %s Stardust from the Deep Vault!"):format(Config.FormatNumber(amount)), "Good")
		return
	end
	local rarityName = comet:GetAttribute("Rarity") :: string?
	if not rarityName then
		return
	end
	local note = ""
	if #vault == 0 then
		data.DeepVaultPaid = now() -- nothing was earning, so the collect window starts now
	elseif #vault >= deepLevel(data).Slots then
		-- full: pay out what's banked, then swap out the worst comet if this one is better
		local worst, worstRate = 1, math.huge
		for i, e in vault do
			local rate = Config.GetRarity(e.R).Rate
			if rate < worstRate then
				worst, worstRate = i, rate
			end
		end
		if Config.GetRarity(rarityName).Rate <= worstRate then
			Notify:FireClient(player, "The Deep Vault is full of better comets. Place this one on a pad.", "Bad")
			return
		end
		local sold = vault[worst].R
		local paid = deepBanked(data) + sellValue(sold)
		earn(data, paid)
		data.DeepVaultPaid = now()
		table.remove(vault, worst)
		note = ("  Swapped out a %s (+%s Stardust)."):format(sold, Config.FormatNumber(paid))
	end
	carrying[player] = nil
	comet:Destroy()
	applySpeed(player)
	if not Config.IsForged(rarityName) then
		data.Discovered[rarityName] = true
	end
	data.ResearchPoints = (data.ResearchPoints or 0) + Config.RarityIndex(rarityName)
	table.insert(vault, { R = rarityName, At = now() })
	refreshAttributes(player)
	Fx:FireClient(player, "Upgrade")
	Notify:FireClient(player, ("%s banked in the Deep Vault (%d/%d): safe from thieves.%s"):format(rarityName, #vault, deepLevel(data).Slots, note), "Good")
end

local function trySteal(thief: Player, owner: Player, padIndex: number, expected: string)
	-- Every rejection tells the thief why, so a steal never silently "does nothing"
	local function reject(reason: string, message: string)
		print(("[Steal] %s -> %s pad %d (%s): %s"):format(thief.Name, owner.Name, padIndex, expected, reason))
		track(thief, "StealBlocked", 1, reason)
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
		local grace = PlayerData.Get(owner) and PlayerData.Get(owner).Data.GraceLeft or 0
		reject("shielded", grace > 0 and ("They're new here: protected for another %d min."):format(math.ceil(grace / 60)) or "Their shield is up! Come back later.")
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
	if #profile.Data.Comets <= 1 then
		reject("last comet", "That's their last comet. Leave them one!")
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
	local thiefProfile = PlayerData.Get(thief)
	if thiefProfile and (thiefProfile.Data.GraceLeft or 0) > 0 then
		thiefProfile.Data.GraceLeft = 0
		Notify:FireClient(thief, "You stole, so your newcomer shield is down.", "Bad")
	end
	bountyProgress(thief, "Steal")
	track(thief, "StealSuccess", 1, expected)
	record(thief, "Steals")
	record(owner, "Robbed")
	track(owner, "CometStolen", 1, expected)
	lastLoss[owner] = os.clock()
	local pair = thief.UserId .. ">" .. owner.UserId
	stealPairs[pair] = (stealPairs[pair] or 0) + 1
	if stealPairs[pair] >= 2 then
		track(owner, "RepeatVictim", stealPairs[pair])
	end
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
		pad.Transparency = unlocked and 0 or 1
		pad.CanCollide = unlocked

		local rarityName = data.Comets[i]
		if rarityName then
			local comet = makeComet(rarityName)
			comet.CFrame = CFrame.new(pad.Position + Vector3.new(0, 3, 0))
			comet:SetAttribute("State", "Placed")
			-- Placed comets glow with neon only: lights are budgeted at 2-3 per base
			local glowLight = comet:FindFirstChildOfClass("PointLight")
			if glowLight then
				glowLight:Destroy()
			end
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

	renderBase(player)
	applyCosmetics(player)
	refreshBaseExtras(player)
end

local function clearPlot(plot)
	setDomeTier(plot, nil)
	clearBase(plot)
	resetCosmetics(plot)
	refreshBaseExtras(nil, plot)
	plot.Visuals:ClearAllChildren()
	plot.Sign.Text = ""
	plot.Shield.Transparency = 1
	for i, pad in plot.Pads do
		pad.Transparency = i == 1 and 0 or 1
		pad.CanCollide = i == 1
	end
end

-------------------------------------------------------------------------------
-- Expanding observatory: bought BaseBuild stages, built piece by piece
-------------------------------------------------------------------------------

local builtPieces = {} -- [plotIndex] = { ["StageId:step"] = { BasePart } }

local function accentColor(plot): Color3
	return plot.TrimColor or plot.Color
end

local function makePiece(plot, spec, folder: Instance): BasePart
	local p = Instance.new(spec.Class or "Part") :: Part
	p.Name = spec.Name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if spec.HD then
		-- extras the client hides when High Detail is off
		local hd = folder:FindFirstChild("HighDetail")
		if not hd then
			hd = Instance.new("Folder")
			hd.Name = "HighDetail"
			hd.Parent = folder
		end
		folder = hd
	end
	if spec.Shape then
		p.Shape = spec.Shape
	end
	p.Size = spec.Size
	p.CFrame = plot.Origin * spec.CF
	if spec.Color == "Accent" then
		p.Color = accentColor(plot)
		p:SetAttribute("Accent", true) -- cosmetics recolour these with the trim
	elseif typeof(spec.Color) == "Color3" then
		p.Color = spec.Color
	else
		p.Color = BaseBuild.Palette[spec.Color] or BaseBuild.Palette.Metal
	end
	p.Material = spec.Material or Enum.Material.SmoothPlastic
	p.Transparency = spec.Transparency or 0
	p.CanCollide = spec.Collide == true
	p.CanQuery = spec.Collide == true
	p.CanTouch = false
	if spec.Light then
		local l = Instance.new("PointLight")
		l.Color = p.Color
		l.Range = spec.Light
		l.Brightness = 1
		l.Parent = p
	end
	p.Parent = folder
	return p
end

-- New pieces drop into place and fade in
local function animateIn(p: BasePart, delay: number)
	local target = p.CFrame
	local alpha = p.Transparency
	p.CFrame = target + Vector3.new(0, 8, 0)
	p.Transparency = 1
	TweenService:Create(p, TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, delay), { CFrame = target, Transparency = alpha }):Play()
end

function clearBase(plot)
	builtPieces[plot.Index] = nil
	if plot.UpgradeVisuals then
		plot.UpgradeVisuals:ClearAllChildren()
	end
end

-- Builds whatever the player's data says is built, adding only what's new and removing
-- what isn't built any more (Rebirth). animate = a purchase: tween the new pieces in.
-- Hall doorways that stay closed until the room behind them is built
local DOOR_PLUGS = { LabDoorPlug = "Lab", ControlDoorPlug = "B10" }

-- Lift in the rotunda: up goes ground -> gallery -> dome room; down always goes to the ground
local LIFT_UP = { LiftPadG = "LiftPadU", LiftPadU = "LiftPadR" }
local function addLiftPrompts(plot, pad: BasePart)
	local function prompt(text: string, target: string, key: Enum.KeyCode, pad2: Enum.KeyCode, offset: Vector2)
		local pr = Instance.new("ProximityPrompt")
		pr.ActionText = text
		pr.ObjectText = "Lift"
		pr.HoldDuration = 0
		pr.MaxActivationDistance = 8
		pr.RequiresLineOfSight = false
		pr.KeyboardKeyCode = key
		pr.GamepadKeyCode = pad2
		pr.UIOffset = offset
		pr.Parent = pad
		pr.Triggered:Connect(function(who)
			local dest = plot.UpgradeVisuals:FindFirstChild(target) :: BasePart?
			local root = getRoot(who)
			if not dest then
				Notify:FireClient(who, "Build the Upper Floor Structure to reach the dome room.")
			elseif root and who.Character then
				who.Character:PivotTo(CFrame.new(dest.Position + Vector3.new(0, 4, 0)) * root.CFrame.Rotation)
			end
		end)
	end
	if LIFT_UP[pad.Name] then
		prompt("Ride up", LIFT_UP[pad.Name], Enum.KeyCode.E, Enum.KeyCode.ButtonX, Vector2.zero)
	end
	if pad.Name ~= "LiftPadG" then
		local both = pad.Name == "LiftPadU" -- two prompts: stack them and use different keys
		prompt("Ride down", "LiftPadG", both and Enum.KeyCode.F or Enum.KeyCode.E, both and Enum.KeyCode.ButtonY or Enum.KeyCode.ButtonX, both and Vector2.new(0, 80) or Vector2.zero)
	end
end

function renderBase(player: Player, animate: boolean?)
	local plot = playerPlot[player]
	local profile = PlayerData.Get(player)
	if not plot or not profile or not plot.UpgradeVisuals then
		return
	end
	local data = profile.Data
	local have = builtPieces[plot.Index] or {}
	builtPieces[plot.Index] = have
	local want = {}
	local newParts = {}
	local function add(key: string, specs)
		want[key] = true
		if not have[key] then
			local list = {}
			for _, spec in specs() do
				local p = makePiece(plot, spec, plot.UpgradeVisuals)
				table.insert(list, p)
				table.insert(newParts, p)
			end
			have[key] = list
		end
	end
	for _, stage in BaseBuild.Stages do
		for step = 1, BaseBuild.Progress(data, stage) do
			add(stage.Id .. ":" .. step, function()
				return stage.Build(step)
			end)
		end
		-- the next building stands in scaffolding until it's bought
		if BaseBuild.ShowScaffold(data, stage) then
			add(stage.Id .. ":scaffold", stage.Scaffold)
		end
	end
	for key, list in have do
		if not want[key] then
			for _, p in list do
				p:Destroy()
			end
			have[key] = nil
		end
	end

	-- Research Lab: one pod lights up per research done; the terminal opens the Lab menu
	local doneCount = 0
	for _, def in Config.Research do
		if researched(data, def.Key) then
			doneCount += 1
		end
	end
	for _, p in plot.UpgradeVisuals:GetChildren() do
		local podIndex = tonumber(string.match(p.Name, "^LabPod(%d+)$"))
		if podIndex and p:IsA("BasePart") then
			local lit = podIndex <= doneCount
			p.Material = lit and Enum.Material.Neon or Enum.Material.Glass
			p.Color = lit and Color3.fromRGB(120, 230, 255) or BaseBuild.Palette.Glass
			p.Transparency = lit and 0.15 or 0.4
		elseif DOOR_PLUGS[p.Name] and p:IsA("BasePart") then
			local open = data.Built ~= nil and data.Built[DOOR_PLUGS[p.Name]] == true -- the hall's door opens once its room exists
			p.Transparency = open and 1 or 0
			p.CanCollide = not open
			p.CanQuery = not open
		elseif string.match(p.Name, "^LiftPad%u$") and p:IsA("BasePart") and not p:FindFirstChildOfClass("ProximityPrompt") then
			addLiftPrompts(plot, p)
		elseif p.Name == "ForgeCore" and not p:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Use forge"
			prompt.ObjectText = "Star Forge"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = p
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(200, 56)
			gui.StudsOffset = Vector3.new(0, 5, 0)
			gui.MaxDistance = 80
			gui.Parent = p
			local text = Instance.new("TextLabel")
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.TextScaled = true
			text.Font = Enum.Font.GothamBlack
			text.TextColor3 = Color3.fromRGB(255, 200, 120)
			text.TextStrokeTransparency = 0.1
			text.Parent = gui
			task.spawn(function()
				while p.Parent do
					text.Text = forgeText(data)
					task.wait(1)
				end
			end)
			prompt.Triggered:Connect(function(who)
				if who == player then
					useForge(who)
				else
					Notify:FireClient(who, ("This is %s's forge."):format(player.DisplayName))
				end
			end)
		elseif p.Name == "RingConsole" and not p:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Fire ring"
			prompt.ObjectText = "Orbital Ring"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = p
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(220, 66)
			gui.StudsOffset = Vector3.new(0, 4, 0)
			gui.MaxDistance = 80
			gui.Parent = p
			local text = Instance.new("TextLabel")
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.TextScaled = true
			text.Font = Enum.Font.GothamBlack
			text.TextColor3 = Color3.fromRGB(150, 210, 255)
			text.TextStrokeTransparency = 0.1
			text.Parent = gui
			-- the ring's 10 segments light up with the chain; all of them glow while it's active
			local visuals = plot.UpgradeVisuals
			task.spawn(function()
				while p.Parent do
					text.Text = ringText(player, data)
					local lv = ringLevel(data)
					local active = (data.RingUntil or 0) > now()
					local lit = active and 10 or math.floor(ringChainCount(player, data) / lv.Links * 10)
					for i = 1, 10 do
						local seg = visuals:FindFirstChild("RingSeg" .. i)
						if seg and seg:IsA("BasePart") then
							seg.Material = i <= lit and Enum.Material.Neon or Enum.Material.Metal
							seg.Color = i <= lit and (active and Color3.fromRGB(255, 220, 120) or Color3.fromRGB(120, 200, 255)) or BaseBuild.Palette.Steel
						end
					end
					task.wait(0.5)
				end
			end)
			prompt.Triggered:Connect(function(who)
				if who == player then
					useRing(who)
				else
					Notify:FireClient(who, ("This is %s's Orbital Ring."):format(player.DisplayName))
				end
			end)
		elseif p.Name == "DeepDoor" and not p:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Use vault"
			prompt.ObjectText = "Deep Vault"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = p
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(220, 60)
			gui.StudsOffset = Vector3.new(0, 12.5, 0) -- clear of the bunker roof
			gui.MaxDistance = 80
			gui.Parent = p
			local text = Instance.new("TextLabel")
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.TextScaled = true
			text.Font = Enum.Font.GothamBlack
			text.TextColor3 = Color3.fromRGB(255, 210, 110)
			text.TextStrokeTransparency = 0.1
			text.Parent = gui
			-- one lamp per slot: lit in the banked comet's colour
			local visuals = plot.UpgradeVisuals
			task.spawn(function()
				while p.Parent do
					text.Text = deepText(data)
					local vault = data.DeepVault or {}
					for i = 1, 8 do
						local lamp = visuals:FindFirstChild("DeepSlot" .. i)
						if lamp and lamp:IsA("BasePart") then
							local e = vault[i]
							lamp.Material = e and Enum.Material.Neon or Enum.Material.Metal
							lamp.Color = e and Config.GetRarity(e.R).Color or (i <= deepLevel(data).Slots and BaseBuild.Palette.Steel or BaseBuild.Palette.Dark)
						end
					end
					task.wait(1)
				end
			end)
			prompt.Triggered:Connect(function(who)
				if who == player then
					useDeep(who)
				else
					Notify:FireClient(who, ("This is %s's Deep Vault."):format(player.DisplayName))
				end
			end)
		elseif p.Name == "GreatPier" and not p:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Scope rivals"
			prompt.ObjectText = "Star Scope"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = p
			prompt.Triggered:Connect(function(who)
				if who == player then
					useScope(who)
				else
					Notify:FireClient(who, ("This is %s's Star Scope."):format(player.DisplayName))
				end
			end)
		elseif p.Name == "LabTerminal" and not p:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Research"
			prompt.ObjectText = "Research Lab"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = p
			-- same look as the buy-button labels
			local gui = Instance.new("BillboardGui")
			gui.Size = UDim2.fromOffset(180, 56)
			gui.StudsOffset = Vector3.new(0, 4.5, 0)
			gui.MaxDistance = 60
			gui.Parent = p
			local text = Instance.new("TextLabel")
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.TextScaled = true
			text.Font = Enum.Font.GothamBlack
			text.TextColor3 = Color3.new(1, 1, 1)
			text.TextStrokeTransparency = 0.1
			text.Text = "Research Lab\nPress E to research"
			text.Parent = gui
			prompt.Triggered:Connect(function(who)
				if who == player then
					Fx:FireClient(who, "OpenLab")
				else
					Notify:FireClient(who, ("This is %s's lab."):format(player.DisplayName))
				end
			end)
		end
	end

	-- The dome goes on once the dome stage is built
	local towerBuilt = BaseBuild.Progress(data, BaseBuild.ById[BaseBuild.DOME_STAGE]) > 0
	local tier = towerBuilt and domeTierFor(upLevel(data, "Telescope")) or nil
	local oldDome = plot.Model:FindFirstChild("Dome")
	local oldTier = oldDome and oldDome:GetAttribute("Tier")
	if setDomeTier(plot, tier) and tier then
		local newDome = plot.Model:FindFirstChild("Dome") :: BasePart?
		if newDome and animate then
			table.insert(newParts, newDome)
			if oldTier and tier > oldTier then
				Notify:FireClient(player, ("Your observatory dome upgraded to tier %d!"):format(tier), "Good")
			end
		end
	end

	if animate and #newParts > 0 then
		for i, p in newParts do
			animateIn(p, math.min(i - 1, 12) * 0.04)
		end
		Fx:FireAllClients("Build", newParts[1].Position, accentColor(plot))
	end
end

-- Server-side gate for upgrade buys from the menus: the level's build stage must be
-- unlocked at the base (its prerequisite built). Returns true (and tells the player) if locked.
local function stageLocked(player: Player, data, system: string, level: number): boolean
	local stage = BaseBuild.StageForLevel(system, level)
	if stage and not BaseBuild.IsAvailable(data, stage) then
		Notify:FireClient(player, BaseBuild.LockReason(data, stage))
		return true
	end
	return false
end

-------------------------------------------------------------------------------
-- Customization: themes, domes, trims, pads, portal and sign colour on the base
-------------------------------------------------------------------------------

local DEFAULT_DOME_COLOR = Color3.fromRGB(235, 235, 245)
local DEFAULT_PAD_COLOR = Color3.fromRGB(230, 230, 240)
local TRIM_PARTS = { Trim = true } -- plus any base piece tagged with the "Accent" attribute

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
		floor.Color = BaseBuild.Palette.Floor
		floor.Material = Enum.Material.Slate
	end
	local wall = m:FindFirstChild("Wall") :: BasePart?
	if wall then
		wall.Color = plot.Color:Lerp(Color3.new(0, 0, 0), 0.4)
		wall.Material = Enum.Material.Brick
	end
	plot.TrimColor = plot.Color
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and (TRIM_PARTS[p.Name] or p:GetAttribute("Accent")) then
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
	plot.TrimColor = trimColor
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and (TRIM_PARTS[p.Name] or p:GetAttribute("Accent")) then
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
				if math.abs(rel.X) < 91 and math.abs(rel.Z) < 91 then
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

	-- Revenge: bonking the thief who carries your comet sends it straight back to your pads
	local stolen = carrying[best]
	local mine = PlayerData.Get(player)
	if stolen and stolen:GetAttribute("StolenFrom") == player.UserId and mine and #mine.Data.Comets < mine.Data.Pads then
		carrying[best] = nil
		table.insert(mine.Data.Comets, stolen:GetAttribute("Rarity"))
		stolen:Destroy()
		applySpeed(best)
		refreshAttributes(best)
		renderPlot(player)
		refreshAttributes(player)
		Fx:FireClient(player, "Deposit", playerPlot[player] and playerPlot[player].Deposit.Position)
		Notify:FireClient(best, ("%s bonked you and took their comet back!"):format(player.DisplayName), "Bad")
		Notify:FireClient(player, "BONK! Your comet flew back home.", "Good")
		bountyProgress(player, "Bonk")
		track(player, "RevengeBonk")
		record(player, "Recovered")
		return
	end

	if carrying[best] then
		dropComet(best)
		Notify:FireClient(best, ("%s bonked you! Your comet is on the ground: grab it back!"):format(player.DisplayName), "Bad")
		Notify:FireClient(player, "BONK! They dropped it. Grab it!", "Good")
		bountyProgress(player, "Bonk")
		track(best, "LostToBonk")
		lastLoss[best] = os.clock()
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
	elseif category == "Title" then
		refreshAttributes(player) -- the head tag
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
	if category == "Trail" or category == "Bonker" or category == "Title" then
		Notify:FireClient(player, "That one can't be previewed yet. Check the description!")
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
	funnel(player, 5, "First purchase")
	return true
end

-- The rebirth itself (requirements and cost are checked by the caller; admin Force Rebirth skips them)
local function doRebirth(player: Player, data)
	dropComet(player)
	-- Reset the run; cosmetics, Comet Index, Robux items, settings and TotalEarned are kept
	data.Rebirths = (data.Rebirths or 0) + 1
	data.StarCores = (data.StarCores or 0) + Config.StarCoresFor(data.Rebirths)
	data.Stardust = 0
	data.SpeedLevel = 0
	data.Pads = math.min(Config.MaxPads, Config.StartPads + perkLevel(data, "HeadStart"))
	data.Comets = {}
	data.Upgrades = {}
	data.Built = {} -- the observatory goes back to a bare slab
	data.Forge = nil
	data.DeepVault = {} -- banked comets go with the rest of the base
	data.DeepVaultPaid = 0
	local start = 0
	for _, def in Config.Research do
		if def.Start and researched(data, def.Key) then
			start = math.max(start, def.Start)
		end
	end
	BaseBuild.ApplyStart(data, start) -- Quick Rebuild research
	ringChain[player] = nil
	renderPlot(player)
	applySpeed(player)
	local plot = playerPlot[player]
	if plot then
		Fx:FireAllClients("Build", plot.Deposit.Position, Color3.fromRGB(200, 120, 255))
	end
	Fx:FireClient(player, "Shower")
	notifyAll(("%s REBIRTHED! Rebirth %d"):format(player.DisplayName, data.Rebirths), "Big")
	track(player, "Rebirth", data.Rebirths)
	Notify:FireClient(player, ("+%d Star Cores! Spend them in the Rebirth Shop."):format(Config.StarCoresFor(data.Rebirths)), "Good")
	task.spawn(PlayerData.Save, player)
end

local function handleRequest(player: Player, action: unknown, arg: unknown, arg2: unknown)
	local profile = PlayerData.Get(player)
	if not profile or type(action) ~= "string" then
		return
	end
	local data = profile.Data
	local stardustBefore = data.Stardust

	if action == "Ready" then
		if data.PendingOffline > 0 then
			OfflinePopup:FireClient(player, data.PendingOffline)
		end
		claimDaily(player, data)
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
		elseif stageLocked(player, data, "Speed", data.SpeedLevel + 1) then
			-- told the player what to build first
		elseif tryBuy(player, Config.SpeedCost(data.SpeedLevel)) then
			data.SpeedLevel += 1
			renderBase(player, true)
			applySpeed(player)
			Fx:FireClient(player, "Upgrade")
			Notify:FireClient(player, ("Speed upgraded to level %d!"):format(data.SpeedLevel), "Good")
		end
	elseif action == "BuyPad" then
		if data.Pads >= Config.MaxPads then
			Notify:FireClient(player, "All pads unlocked!")
		elseif stageLocked(player, data, "Pads", data.Pads + 1) then
			-- told the player what to build first
		elseif tryBuy(player, Config.PadCost(data.Pads)) then
			data.Pads += 1
			renderBase(player, true)
			renderPlot(player)
			local newPad = playerPlot[player] and playerPlot[player].Pads[data.Pads]
			if newPad then
				animateIn(newPad, 0.1)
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
			elseif stageLocked(player, data, def.Key, level + 1) then
				-- told the player what to build first
			elseif tryBuy(player, Config.UpgradeCost(def, level)) then
				data.Upgrades[def.Key] = level + 1
				renderBase(player, true)
				applySpeed(player)
				Fx:FireClient(player, "Upgrade")
				Notify:FireClient(player, ("%s upgraded to level %d!"):format(def.Name, level + 1), "Good")
			end
		end
	elseif action == "BuyStage" then
		-- a building stage of the expanding observatory (walls, decks, rooms)
		local stage = type(arg) == "string" and BaseBuild.ById[arg] or nil
		if stage and stage.Kind == "Build" then
			data.Built = data.Built or {}
			if data.Built[stage.Id] then
				Notify:FireClient(player, stage.Name .. " is already built.")
			elseif not BaseBuild.IsAvailable(data, stage) then
				Notify:FireClient(player, BaseBuild.LockReason(data, stage))
			elseif tryBuy(player, stage.Price) then
				data.Built[stage.Id] = true
				renderBase(player, true)
				applyCosmetics(player)
				Fx:FireClient(player, "Upgrade")
				Notify:FireClient(player, ("Built: %s!"):format(stage.Name), "Good")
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
			elseif item.Earn then
				Notify:FireClient(player, "Not for sale. " .. (item.Desc or "Earn it by playing."))
			elseif tryBuy(player, item.Price or 0) then
				cosmeticsOf(data).Owned[category .. "." .. key] = true
				Fx:FireClient(player, "Purchase")
				equipCosmetic(player, data, category, key)
			end
		end
	elseif action == "SetSetting" then
		if (arg == "HighDetail" or arg == "Sfx" or arg == "Shake") and type(arg2) == "boolean" then
			data.Settings = data.Settings or {}
			data.Settings[arg] = arg2
		elseif (arg == "MasterVolume" or arg == "GameVolume" or arg == "MusicVolume") and type(arg2) == "number" and arg2 == arg2 then
			data.Settings = data.Settings or {}
			data.Settings[arg] = math.clamp(math.round(arg2 * 20) / 20, 0, 1)
		end
	elseif action == "Rebirth" then
		local cost = Config.RebirthCost(data.Rebirths or 0)
		if not canRebirth(data) then
			Notify:FireClient(player, ("Rebirth unlocks at Observatory Lv %d with %d pads."):format(Config.RebirthMinObsLevel, Config.RebirthMinPads))
		elseif data.Stardust < cost then
			Notify:FireClient(player, "Not enough Stardust to rebirth!", "NotEnough")
		else
			doRebirth(player, data)
		end
	elseif action == "Research" then
		local def = type(arg) == "string" and Config.GetResearch(arg) or nil
		data.Research = data.Research or {}
		if not def then
			return
		elseif not (data.Built and data.Built.Lab) then
			Notify:FireClient(player, "Build the Research Lab first.")
		elseif researched(data, def.Key) then
			Notify:FireClient(player, def.Name .. " is already done.")
		elseif def.Needs and not researched(data, def.Needs) then
			Notify:FireClient(player, ("Research %s first."):format(Config.GetResearch(def.Needs).Name))
		elseif def.Tier and unlockedTiers(data) >= #Config.Rarities then
			Notify:FireClient(player, "Every rarity is already unlocked!")
		elseif (data.ResearchPoints or 0) < def.RP then
			Notify:FireClient(player, ("Not enough Research Points! Bring home comets to earn RP (%d/%d)."):format(data.ResearchPoints or 0, def.RP), "NotEnough")
		elseif tryBuy(player, def.Stardust) then
			data.ResearchPoints -= def.RP
			data.Research[def.Key] = true
			if def.Tier then
				data.ResearchTiers = (data.ResearchTiers or 0) + 1
				local newTier = Config.Rarities[unlockedTiers(data)]
				Notify:FireClient(player, ("%s done! %s comets can now drop for you."):format(def.Name, string.upper(newTier.Name)), "Good")
			else
				Notify:FireClient(player, ("%s done!"):format(def.Name), "Good")
			end
			Fx:FireClient(player, "Upgrade")
			renderBase(player, true)
			renderPlot(player)
		end
	elseif action == "DropComet" then
		-- let go of a carried comet where you stand (anyone can grab it again)
		if carrying[player] then
			dropComet(player)
			applySpeed(player)
		else
			Notify:FireClient(player, "You aren't carrying a comet.")
		end
	elseif action == "BuyPerk" then
		local perk = type(arg) == "string" and Config.GetPerk(arg) or nil
		if not perk then
			return
		end
		data.Perks = data.Perks or {}
		local lv = perkLevel(data, perk.Key)
		local cost = Config.PerkCost(perk, lv)
		if lv >= perk.Max then
			Notify:FireClient(player, perk.Name .. " is maxed out!")
		elseif (data.StarCores or 0) < cost then
			Notify:FireClient(player, ("Not enough Star Cores! (%d/%d) Rebirth to earn more."):format(data.StarCores or 0, cost), "NotEnough")
		else
			data.StarCores -= cost
			data.Perks[perk.Key] = lv + 1
			if perk.Key == "HeadStart" and data.Pads < Config.MaxPads then
				data.Pads += 1 -- the pad this run too, not only from the next one
				renderPlot(player)
			end
			applySpeed(player)
			Fx:FireClient(player, "Upgrade")
			Notify:FireClient(player, ("%s is now level %d!"):format(perk.Name, lv + 1), "Good")
		end
	elseif action == "TutorialDone" then
		data.TutorialDone = true
		funnel(player, 4, "Tutorial done")
	elseif action == "ScopeMark" then
		scopeMarkRequest(player, arg)
	end

	-- Admin pacing measurement: log every purchase (Stardust went down) with a timestamp
	local pace = AdminApi.Pacing[player]
	if pace and data.Stardust < stardustBefore then
		table.insert(pace, { T = os.clock(), Action = action .. (type(arg) == "string" and " " .. arg or ""), Cost = stardustBefore - data.Stardust })
	end

	refreshAttributes(player)
end
Request.OnServerEvent:Connect(handleRequest)

-------------------------------------------------------------------------------
-- Tycoon buy buttons (the next 1-3 BaseBuild stages) and the Comet Index gallery
-------------------------------------------------------------------------------

local MAX_BUTTONS = 4 -- the next 3 steps, plus Rebirth when it's available
local BUTTON_READY = Color3.fromRGB(70, 220, 110)
local BUTTON_IDLE = Color3.fromRGB(96, 100, 120)
local BUTTON_REBIRTH = Color3.fromRGB(170, 100, 255)

-- Price of the stage's next purchase
local function stageCost(data, stage): number
	if stage.Kind == "Build" then
		return stage.Price
	elseif stage.Kind == "Pad" then
		return Config.PadCost(data.Pads)
	elseif stage.Kind == "Rebirth" then
		return Config.RebirthCost(data.Rebirths or 0)
	elseif stage.System == "Speed" then
		return Config.SpeedCost(data.SpeedLevel)
	end
	return Config.UpgradeCost(Config.GetUpgrade(stage.System), upLevel(data, stage.System))
end

local function stageTitle(data, stage): string
	if stage.Kind == "System" and stage.Steps > 1 then
		local step = BaseBuild.SystemLevel(data, stage.System) - stage.From + 2
		return ("%s  (%d/%d)"):format(stage.Name, step, stage.Steps)
	elseif stage.Kind == "Rebirth" then
		return ("REBIRTH #%d"):format((data.Rebirths or 0) + 1)
	end
	return stage.Name
end

local function buyStage(player: Player, stage)
	if stage.Kind == "Rebirth" then
		Fx:FireClient(player, "RebirthPrompt") -- the client shows a confirm dialog first
	elseif stage.Kind == "Build" then
		handleRequest(player, "BuyStage", stage.Id)
	elseif stage.Kind == "Pad" then
		handleRequest(player, "BuyPad")
	elseif stage.System == "Speed" then
		handleRequest(player, "BuySpeed")
	else
		handleRequest(player, "BuyUpgrade", stage.System)
	end
end

local buttonDebounce = {}
local plotExtras = {} -- [plotIndex] = { Buttons = { button }, Plinths = { [rarity] = plinth } }

local function textLabel(parent: Instance, font: Enum.Font): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.TextScaled = true
	t.Font = font
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.3
	t.Text = ""
	t.Parent = parent
	return t
end

local function buildPlotExtras(plot)
	local o: CFrame = plot.Origin
	local folder = Instance.new("Folder")
	folder.Name = "BaseExtras"
	folder.Parent = plot.Model
	local extras = { Buttons = {}, Plinths = {} }

	-- A small pool of step-on buttons, moved onto the next stages' spots
	for i = 1, MAX_BUTTONS do
		local pad = Instance.new("Part")
		pad.Name = "BuyButton" .. i
		pad.Size = Vector3.new(6, 0.6, 6)
		pad.CFrame = o * CFrame.new(0, -10, 0)
		pad.Anchored = true
		pad.CanQuery = false
		pad.CanCollide = false
		pad.CanTouch = false
		pad.Transparency = 1
		pad.Material = Enum.Material.SmoothPlastic
		pad.Color = BUTTON_IDLE
		pad.TopSurface = Enum.SurfaceType.Smooth
		pad:SetAttribute("BuyButton", true)
		pad.Parent = folder

		-- Price painted on the top face (always on, never overlaps anything)
		local top = Instance.new("SurfaceGui")
		top.Name = "PriceTop"
		top.Face = Enum.NormalId.Top
		top.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		top.PixelsPerStud = 30
		top.LightInfluence = 0
		top.Enabled = false
		top.Parent = pad
		local topText = textLabel(top, Enum.Font.GothamBlack)
		topText.Size = UDim2.fromScale(0.9, 0.5)
		topText.Position = UDim2.fromScale(0.05, 0.25)

		-- Name + price label: the client shows it on its owner's buttons (small, readable across
		-- the lot and through walls) and big on the nearest button
		local gui = Instance.new("BillboardGui")
		gui.Name = "NearLabel"
		gui.Size = UDim2.fromOffset(180, 56)
		gui.StudsOffset = Vector3.new(0, 3.5, 0)
		gui.MaxDistance = 150
		gui.AlwaysOnTop = true
		gui.Enabled = false
		gui.Parent = pad
		local label = textLabel(gui, Enum.Font.GothamBlack)
		label.TextStrokeTransparency = 0.1

		local button = { Part = pad, Top = top, TopText = topText, Label = label, Stage = nil }
		pad.Touched:Connect(function(hit)
			local who = Players:GetPlayerFromCharacter(hit.Parent)
			local stage = button.Stage
			if not who or not stage or plotOwners[plot.Index] ~= who or pad.Transparency >= 1 then
				return -- visitors can look, but only the owner can buy
			end
			local t = os.clock()
			if (buttonDebounce[who] or 0) > t then
				return
			end
			buttonDebounce[who] = t + 0.8
			buyStage(who, stage)
			refreshBaseExtras(who)
		end)
		extras.Buttons[i] = button
	end

	-- Comet Index gallery: a plinth per rarity, hidden until the Gallery is built
	for i, r in Config.Rarities do
		local pos = BaseBuild.PlinthPositions[i]
		if pos then
			local base = BaseBuild.GALLERY_FLOOR
			local column = Instance.new("Part")
			column.Name = "IndexPlinth"
			column.Shape = Enum.PartType.Cylinder
			column.Size = Vector3.new(3, 2.4, 2.4)
			column.CFrame = o * CFrame.new(pos.X, base + 1.5, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
			column.Anchored = true
			column.CanQuery = false
			column.Color = BaseBuild.Palette.Metal
			column.Material = Enum.Material.SmoothPlastic
			column.Parent = folder
			local orb = Instance.new("Part")
			orb.Name = "IndexOrb_" .. r.Name
			orb.Shape = Enum.PartType.Ball
			orb.Size = Vector3.new(1.8, 1.8, 1.8)
			orb.CFrame = o * CFrame.new(pos.X, base + 4, pos.Z)
			orb.Anchored = true
			orb.CanCollide = false
			orb.Parent = folder
			local light = Instance.new("PointLight")
			light.Range = 7
			light.Brightness = 1
			light.Color = r.Color
			light.Parent = orb
			local g = Instance.new("BillboardGui")
			g.Size = UDim2.fromOffset(90, 26)
			g.StudsOffset = Vector3.new(0, 1.8, 0)
			g.MaxDistance = 24
			g.Parent = orb
			local l = textLabel(g, Enum.Font.GothamBold)
			-- Click an orb to read about that comet (works for visitors too)
			local click = Instance.new("ClickDetector")
			click.MaxActivationDistance = 30
			click.Parent = orb
			click.MouseClick:Connect(function(who)
				local owner = plotOwners[plot.Index]
				local ownerProfile = owner and PlayerData.Get(owner)
				if ownerProfile and ownerProfile.Data.Discovered[r.Name] then
					Notify:FireClient(who, ("%s comet: +%s Stardust/s"):format(r.Name, Config.FormatNumber(r.Rate)))
				else
					Notify:FireClient(who, "??? Not discovered yet. Keep catching comets!")
				end
			end)
			extras.Plinths[r.Name] = { Column = column, Orb = orb, Light = light, Gui = g, Label = l }
		end
	end

	plotExtras[plot.Index] = extras
end

for _, plot in Map.Plots do
	buildPlotExtras(plot)
end

-- Gallery sign text (on the GallerySign piece the Gallery stage builds)
local function setGallerySign(plot, text: string)
	local sign = plot.UpgradeVisuals and plot.UpgradeVisuals:FindFirstChild("GallerySign")
	if not sign then
		return
	end
	local gui = sign:FindFirstChild("SignGui")
	if not gui then
		gui = Instance.new("SurfaceGui")
		gui.Name = "SignGui"
		gui.Face = Enum.NormalId.Front -- faces into the gallery (-Z)
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 30
		gui.LightInfluence = 0
		gui.Parent = sign
		local t = textLabel(gui, Enum.Font.GothamBlack)
		t.TextColor3 = Color3.fromRGB(255, 210, 120)
	end
	(gui:FindFirstChildOfClass("TextLabel") :: TextLabel).Text = text
end

-- Move the buttons onto the next stages and update the gallery (or blank an empty plot)
function refreshBaseExtras(player: Player?, emptyPlot)
	local plot = emptyPlot or (player and playerPlot[player])
	local extras = plot and plotExtras[plot.Index]
	if not extras then
		return
	end
	local profile = player and PlayerData.Get(player)
	local data = profile and profile.Data

	local stages = data and BaseBuild.ActiveStages(data, 3, true) or {}
	for i, b in extras.Buttons do
		local stage = stages[i]
		b.Stage = stage
		local pad = b.Part
		if stage and data then
			local spot = BaseBuild.Spots[stage.Spot]
			-- turned so the price on the top face reads upright when walking in from the crater
			local cf = plot.Origin * CFrame.new(spot.X, spot.Y + 0.3, spot.Z) * CFrame.Angles(0, math.rad(90), 0)
			if pad.CFrame ~= cf then
				pad.CFrame = cf
			end
			local cost = stageCost(data, stage)
			local afford = data.Stardust >= cost
			pad.Transparency = 0
			pad.CanCollide = true
			pad.CanTouch = true
			pad.Color = stage.Kind == "Rebirth" and BUTTON_REBIRTH or (afford and BUTTON_READY or BUTTON_IDLE)
			pad.Material = afford and Enum.Material.Neon or Enum.Material.SmoothPlastic
			b.Top.Enabled = true
			b.TopText.Text = Config.FormatNumber(cost)
			pad:SetAttribute("Cost", cost) -- the client marks the cheapest button as "next"
			b.Label.Text = ("%s\n%s Stardust"):format(stageTitle(data, stage), Config.FormatNumber(cost))
			b.Label.TextColor3 = afford and Color3.new(1, 1, 1) or Color3.fromRGB(200, 200, 215)
		else
			pad.Transparency = 1
			pad.CanCollide = false
			pad.CanTouch = false
			pad.CFrame = plot.Origin * CFrame.new(0, -10, 0)
			b.Top.Enabled = false
			b.Label.Text = ""
			pad:SetAttribute("Cost", nil)
		end
	end

	local galleryBuilt = data ~= nil and BaseBuild.Progress(data, BaseBuild.ById[BaseBuild.INDEX_STAGE]) > 0
	local found = 0
	for _, r in Config.Rarities do
		local pl = extras.Plinths[r.Name]
		local discovered = data ~= nil and data.Discovered[r.Name] == true
		local locked = data ~= nil and Config.RarityIndex(r.Name) > unlockedTiers(data)
		if discovered then
			found += 1
		end
		if pl then
			pl.Column.Transparency = galleryBuilt and 0 or 1
			pl.Column.CanCollide = galleryBuilt
			pl.Orb.Transparency = galleryBuilt and 0 or 1
			pl.Orb.Color = discovered and r.Color or Color3.fromRGB(110, 112, 125)
			pl.Orb.Material = discovered and Enum.Material.Neon or Enum.Material.SmoothPlastic
			pl.Light.Enabled = false -- neon is enough; lights are budgeted at 2-3 per base
			pl.Gui.Enabled = galleryBuilt
			pl.Label.Text = discovered and (r.Name .. " comet") or locked and "Locked: rebirth or research" or "Undiscovered"
			pl.Label.TextColor3 = discovered and r.Color or Color3.fromRGB(150, 150, 170)
		end
	end
	if galleryBuilt then
		setGallerySign(plot, ("COMET INDEX  %d/%d"):format(found, #Config.Rarities))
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
	-- Saves from before the expanding base: count everything up to their progress as built
	BaseBuild.Migrate(data)
	-- Rebirths from before the Rebirth Shop pay their Star Cores now (3 + n each)
	if data.StarCores == nil then
		data.StarCores = 0
		for n = 1, data.Rebirths or 0 do
			data.StarCores += Config.StarCoresFor(n)
		end
	end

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

	funnel(player, 1, "Joined")
	joinedAt[player] = os.clock()

	-- Keep the camera close enough to read the action (set per player, not in game settings)
	player.CameraMaxZoomDistance = 80 -- the 180-stud lots need a little more room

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

	-- Bounties: the PvP ones roll for everyone once there's someone to play against
	fillBounties(data)
	for _, other in Players:GetPlayers() do
		local otherProfile = other ~= player and PlayerData.Get(other)
		if otherProfile then
			fillBounties(otherProfile.Data)
			refreshAttributes(other)
		end
	end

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
	if lastLoss[player] and os.clock() - lastLoss[player] < 120 then
		track(player, "QuitAfterLoss", math.floor(os.clock() - lastLoss[player]))
	end
	lastLoss[player] = nil
	if joinedAt[player] then
		track(player, "SessionEnd", math.floor((os.clock() - joinedAt[player]) / 60))
		joinedAt[player] = nil
	end

	local plot = playerPlot[player]
	if plot then
		plotOwners[plot.Index] = nil
		clearPlot(plot)
	end
	playerPlot[player] = nil
	bonkReady[player] = nil
	freeShieldUntil[player] = nil
	freeShieldReady[player] = nil
	ringChain[player] = nil
	scopeMark[player] = nil
	scopeReady[player] = nil
	scopeLast[player] = nil

	PlayerData.Release(player)
	-- the last other player left: PvP bounties swap for ones that can be done alone (after a
	-- moment, once the leaver is out of the player list)
	task.delay(1, function()
		for _, other in Players:GetPlayers() do
			local profile = PlayerData.Get(other)
			if profile then
				fillBounties(profile.Data)
				refreshAttributes(other)
			end
		end
	end)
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
	-- open the Shower Scanner for this shower
	local cfg = Config.Scanner
	local run = { Until = now() + cfg.Window, Goal = math.clamp(cfg.PerPlayer * #Players:GetPlayers(), cfg.MinGoal, cfg.MaxGoal), Progress = 0, Done = false, Who = {} }
	scanner = run
	Workspace:SetAttribute("ScannerGoal", run.Goal)
	Workspace:SetAttribute("ScannerProgress", 0)
	Workspace:SetAttribute("ScannerUntil", run.Until)
	task.delay(cfg.Window, function()
		if scanner == run and not run.Done then
			notifyAll(("The Shower Scanner got %d/%d. Try again next shower!"):format(run.Progress, run.Goal))
		end
	end)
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
		if not AdminApi.DropsPaused then
			spawnComet(1)
		end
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

-- Hot zone: halfway between showers, a red ring where lucky meteors keep landing (Config.HotZone)
local function startHotZone()
	local hz = Config.HotZone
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
	notifyAll(("HOT ZONE! Lucky meteors are landing in the red ring for %d s!"):format(hz.Duration), "Big")
	for _ = 1, math.floor(hz.Duration / hz.Every) do
		local ra, rr = math.random() * math.pi * 2, math.sqrt(math.random()) * hz.Radius
		spawnComet(hz.Luck, true, nil, center + Vector3.new(math.cos(ra) * rr, 2.5, math.sin(ra) * rr))
		task.wait(hz.Every)
	end
	ring:Destroy()
end
AdminApi.StartHotZone = startHotZone

task.spawn(function()
	task.wait(Config.HotZone.Offset)
	while true do
		if not AdminApi.DropsPaused then
			startHotZone()
		end
		task.wait(Config.HotZone.Interval - Config.HotZone.Duration)
	end
end)

-- Income, shields, speed boost expiry
task.spawn(function()
	while true do
		task.wait(1)
		for player, profile in PlayerData.All() do
			if player.Parent and playerPlot[player] then
				earn(profile.Data, incomeRate(profile.Data))
				if (profile.Data.GraceLeft or 0) > 0 then
					profile.Data.GraceLeft -= 1
					if profile.Data.GraceLeft <= 0 then
						Notify:FireClient(player, "Your newcomer shield is down: others can steal from you now. Use the Shield button to protect your base!", "Bad")
					end
				end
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

-- Hooks for the Admin script (server-only; the Admin script checks who may use them)
AdminApi.Map = Map
AdminApi.IncomeRate = incomeRate
AdminApi.StageCost = stageCost
AdminApi.HandleRequest = handleRequest
-- Test bot: the cheapest of your next buys (what the gold pillar points at), bought through the
-- same path as the floor buttons if you can afford it. Returns name, cost, bought.
AdminApi.BuyNext = function(player: Player): (string?, number?, boolean?)
	local profile = PlayerData.Get(player)
	if not profile then
		return nil
	end
	local data = profile.Data
	local best, bestCost = nil, math.huge
	for _, stage in BaseBuild.ActiveStages(data, 3) do
		local cost = stageCost(data, stage)
		if stage.Kind ~= "Rebirth" and cost < bestCost then
			best, bestCost = stage, cost
		end
	end
	if not best then
		return nil
	end
	local bought = data.Stardust >= bestCost
	if bought then
		buyStage(player, best)
	end
	return best.Name, bestCost, bought
end
AdminApi.ForceRebirth = function(player: Player)
	local data = PlayerData.Get(player)
	if data then
		doRebirth(player, data.Data)
		refreshAttributes(player)
	end
end
AdminApi.StartShower = startShower
AdminApi.EquipCosmetic = equipCosmetic
AdminApi.PlotOf = function(player: Player)
	return playerPlot[player]
end
AdminApi.SpawnComet = function(rarityName: string)
	spawnComet(1, true, rarityName)
end
AdminApi.SetShield = function(player: Player, on: boolean)
	freeShieldUntil[player] = on and now() + 3600 or 0
	refreshAttributes(player)
end
AdminApi.Refresh = function(player: Player)
	dropComet(player)
	renderPlot(player)
	applySpeed(player)
	refreshAttributes(player)
end

-- Autosave
task.spawn(function()
	while true do
		task.wait(120)
		for player in PlayerData.All() do
			task.spawn(PlayerData.Save, player)
		end
	end
end)
