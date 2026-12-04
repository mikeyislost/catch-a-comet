--!strict
-- Config (ModuleScript in ReplicatedStorage)
-- Every balance number lives here so you can tune the game without touching code.
-- Numbers marked GUESS are starting values to A/B test, not proven numbers.

local Config = {}

-- Comets -------------------------------------------------------------------

-- Order matters: lowest to highest rarity.
Config.Rarities = {
	{ Name = "Common",    Weight = 60,  Rate = 1,   Color = Color3.fromRGB(170, 190, 210) },
	{ Name = "Uncommon",  Weight = 25,  Rate = 3,   Color = Color3.fromRGB(90, 220, 120) },
	{ Name = "Rare",      Weight = 10,  Rate = 10,  Color = Color3.fromRGB(70, 150, 255) },
	{ Name = "Epic",      Weight = 4,   Rate = 35,  Color = Color3.fromRGB(180, 90, 255) },
	{ Name = "Legendary", Weight = 0.9, Rate = 120, Color = Color3.fromRGB(255, 170, 40) },
	{ Name = "Cosmic",    Weight = 0.1, Rate = 500, Color = Color3.fromRGB(255, 80, 200) },
}

Config.DropInterval = 12          -- seconds between single comet drops (GUESS, tuned for 10 players)
Config.LandingWarning = 3         -- seconds the landing marker shows before impact
Config.CometLifetime = 75         -- seconds an unclaimed comet stays in the crater
Config.CoreChance = 0.6           -- chance a Rare-or-better comet lands in the glowing impact core
Config.MaxCometsInArena = 20

Config.ShowerInterval = 300       -- a Meteor Shower every 5 minutes (restock / FOMO timer)
Config.ShowerCount = 14           -- comets per shower
Config.ShowerLuck = 3             -- multiplies the weight of Rare and above during showers

-- Carrying and bonking ------------------------------------------------------

Config.CarrySpeedMultiplier = 0.7 -- carriers walk at 70% speed (tension on the way home)
Config.BonkRange = 8
Config.BonkCooldown = 1.2
Config.BonkKnockback = 70

-- Bases ---------------------------------------------------------------------

Config.PlotCount = 10             -- one plot per player; set Server Size to match
Config.StartPads = 3
Config.MaxPads = 12
Config.FreeShieldDuration = 30    -- the free shield lasts 30 s...
Config.FreeShieldCooldown = 120   -- ...and recharges every 2 minutes

-- Economy -------------------------------------------------------------------

Config.BaseWalkSpeed = 16
Config.SpeedPerLevel = 2
Config.MaxSpeedLevel = 10

function Config.SpeedCost(level: number): number
	-- cost of going from `level` to `level + 1`
	return math.floor(100 * 2.2 ^ level)
end

function Config.PadCost(currentPads: number): number
	return math.floor(250 * 3 ^ (currentPads - Config.StartPads))
end

-- Observatory upgrades -------------------------------------------------------
-- Each one is a Stardust sink with a visible piece on the player's base.
-- Cost of going from `level` to `level + 1` = floor(Base * Growth ^ level).

Config.Upgrades = {
	{ Key = "Telescope", Name = "Telescope", Max = 10, Base = 400, Growth = 1.9, Desc = "+3% chance per level to upgrade a comet's rarity when you grab it" },
	{ Key = "Refinery", Name = "Stardust Refinery", Max = 10, Base = 600, Growth = 2.0, Desc = "+10% income per level" },
	{ Key = "Tractor", Name = "Tractor Beam", Max = 5, Base = 500, Growth = 2.4, Desc = "Carry comets faster: +5% carry speed per level" },
	{ Key = "ShieldGen", Name = "Shield Generator", Max = 5, Base = 800, Growth = 2.5, Desc = "Free shield lasts +10s and recharges 15s faster per level" },
	{ Key = "Alarm", Name = "Alarm Turret", Max = 5, Base = 700, Growth = 2.5, Desc = "Intruders on your base move 8% slower per level, and you get warned" },
	{ Key = "Vault", Name = "Stardust Vault", Max = 5, Base = 1000, Growth = 2.6, Desc = "+4h offline cap and +5% offline earnings per level" },
	{ Key = "Uplink", Name = "Satellite Uplink", Max = 3, Base = 2500, Growth = 4, Desc = "Pings you where rare comets will land (Legendary+, then Epic+, then Rare+)" },
}

function Config.GetUpgrade(key: string)
	for _, u in Config.Upgrades do
		if u.Key == key then
			return u
		end
	end
	return nil
end

function Config.UpgradeCost(def, level: number): number
	return math.floor(def.Base * def.Growth ^ level)
end

-- A comet bumped off a full base (or sold) is worth this many seconds of its income.
Config.ReplaceSellSeconds = 30

Config.OfflineRate = 0.5          -- offline earnings at 50% of live income
Config.OfflineCapSeconds = 8 * 3600

-- Monetization --------------------------------------------------------------
-- Create these as Developer Products in Creator Hub (your game > Monetization >
-- Developer Products) and paste the IDs here. An ID of 0 means "not set up yet":
-- the button shows but tells you it isn't configured.

Config.Products = {
	StarterPack   = { Id = 3739669519, Price = 49,  Name = "Starter Pack",     Desc = "500 Stardust, a Rare comet and a 1-hour shield. One time only." },
	DoubleOffline = { Id = 3739669604, Price = 19,  Name = "2x Offline",       Desc = "Double the Stardust you earned while away." },
	Shield24h     = { Id = 3739669621, Price = 79,  Name = "24h Shield",       Desc = "Nobody can steal from your base for 24 hours." },
	SpeedS        = { Id = 3739669637, Price = 15,  Name = "+4 Speed",         Desc = "+4 walk speed for 15 minutes." },
	SpeedM        = { Id = 3739669721, Price = 39,  Name = "+10 Speed",        Desc = "+10 walk speed for 15 minutes." },
	SpeedL        = { Id = 3739669749, Price = 99,  Name = "+25 Speed",        Desc = "+25 walk speed for 15 minutes." },
	StardustS     = { Id = 3739669767, Price = 25,  Name = "Stardust Pouch",   Desc = "10 minutes of your income (at least 300)." },
	StardustM     = { Id = 3739669835, Price = 99,  Name = "Stardust Crate",   Desc = "1 hour of your income (at least 2,000)." },
	StardustL     = { Id = 3739669855, Price = 399, Name = "Stardust Vault",   Desc = "8 hours of your income (at least 15,000)." },
	LuckyShower   = { Id = 3739669869, Price = 99,  Name = "Lucky Shower",     Desc = "Start a Meteor Shower for the whole server, with your name on it." },
}

-- Order the shop shows products in (cheap starter offer first).
Config.ShopOrder = { "StarterPack", "StardustS", "StardustM", "StardustL", "SpeedS", "SpeedM", "SpeedL", "Shield24h", "LuckyShower" }

Config.SpeedBoostSeconds = 15 * 60
Config.SpeedBoosts = { SpeedS = 4, SpeedM = 10, SpeedL = 25 }
Config.StardustPacks = {
	StardustS = { Seconds = 600,   Min = 300 },
	StardustM = { Seconds = 3600,  Min = 2000 },
	StardustL = { Seconds = 28800, Min = 15000 },
}

-- After this many "not enough Stardust" misses in a session, open the shop directly.
Config.MissesBeforeShop = 3

-- Helpers ---------------------------------------------------------------------

function Config.GetRarity(name: string)
	for _, r in Config.Rarities do
		if r.Name == name then
			return r
		end
	end
	return Config.Rarities[1]
end

function Config.RarityIndex(name: string): number
	for i, r in Config.Rarities do
		if r.Name == name then
			return i
		end
	end
	return 1
end

function Config.FormatNumber(n: number): string
	n = math.floor(n)
	local suffixes = { "", "K", "M", "B", "T", "Qa" }
	local i = 1
	local v = n
	while math.abs(v) >= 1000 and i < #suffixes do
		v /= 1000
		i += 1
	end
	if i == 1 then
		return tostring(n)
	end
	return string.format("%.1f%s", v, suffixes[i])
end

return Config
