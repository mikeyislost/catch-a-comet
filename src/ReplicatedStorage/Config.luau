--!strict
-- Config (ModuleScript in ReplicatedStorage)
-- Every balance number lives here so you can tune the game without touching code.
-- Numbers marked GUESS are starting values to A/B test, not proven numbers.

local Config = {}

-- Comets -------------------------------------------------------------------

-- Order matters: lowest to highest rarity. 12 tiers (room for 20); each is about x3 the one below.
Config.Rarities = {
	{ Name = "Common",      Rate = 1,      Color = Color3.fromRGB(170, 190, 210) },
	{ Name = "Uncommon",    Rate = 3,      Color = Color3.fromRGB(90, 220, 120) },
	{ Name = "Rare",        Rate = 10,     Color = Color3.fromRGB(70, 150, 255) },
	{ Name = "Epic",        Rate = 35,     Color = Color3.fromRGB(180, 90, 255) },
	{ Name = "Legendary",   Rate = 120,    Color = Color3.fromRGB(255, 170, 40) },
	{ Name = "Cosmic",      Rate = 500,    Color = Color3.fromRGB(255, 80, 200) },
	{ Name = "Celestial",   Rate = 1500,   Color = Color3.fromRGB(255, 240, 170) },
	{ Name = "Nebula",      Rate = 4500,   Color = Color3.fromRGB(90, 230, 210) },
	{ Name = "Quasar",      Rate = 13500,  Color = Color3.fromRGB(0, 255, 255) },
	{ Name = "Supernova",   Rate = 40000,  Color = Color3.fromRGB(255, 90, 40) },
	{ Name = "Void",        Rate = 120000, Color = Color3.fromRGB(120, 40, 200) },
	{ Name = "Singularity", Rate = 360000, Color = Color3.fromRGB(255, 255, 255) },
}

-- Each player's drop table is a 6-tier window on the ladder, with these weights from the
-- bottom of the window up. Phase 4 decision (2026-12-05): each rebirth OR each research tier
-- unlocks the next rarity, whichever comes first, and the window slides up one per unlock.
Config.WindowWeights = { 60, 25, 10, 4, 0.9, 0.1 }
Config.BaseTiers = 6               -- tiers unlocked from the start (Common..Cosmic)
Config.PityCatches = 15            -- guarantee the window's 4th tier (Epic at the start) within this many grabs

-- Audio (Settings menu). Volumes are 0-1 multipliers on top of each sound's own level; the
-- defaults are deliberately quiet. Music: the playlist below, played in order on a loop.
Config.Audio = {
	DefaultMasterVolume = 1, -- Main Volume, on top of the other two
	DefaultGameVolume = 0.5,
	DefaultMusicVolume = 0.3,
	MusicLevel = 0.5, -- music's own level before the player's Music Volume
	-- the music player's playlist, in order: { Id = "rbxassetid://...", Name = "Song", Artist = "Artist",
	-- Icon = "rbxassetid://..." (cover image, optional) }. Empty = the player shows "No music yet".
	Music = {
		-- NCS tracks Roblox approved (2026-12-05); the full upload list with moderation states is
		-- CatchAComet_Art/Exports/Music/ledger.tsv
		{ Id = "rbxassetid://71280536748266", Name = "Ark", Artist = "Star Party", Icon = "rbxassetid://90218049966384" },
		{ Id = "rbxassetid://103349714913873", Name = "Arrow", Artist = "Jim Yosef", Icon = "rbxassetid://129145596281906" },
		{ Id = "rbxassetid://93113708009901", Name = "Be Together", Artist = "Zaza", Icon = "rbxassetid://98266848358771" },
		{ Id = "rbxassetid://75066272684962", Name = "Candyland", Artist = "Tobu", Icon = "rbxassetid://93605612458116" },
		{ Id = "rbxassetid://113444476275556", Name = "Drop It", Artist = "Aero Chord", Icon = "rbxassetid://94067248260629" },
		{ Id = "rbxassetid://118152157239756", Name = "Eclipse", Artist = "Jim Yosef", Icon = "rbxassetid://90380265750120" },
		{ Id = "rbxassetid://99068200167235", Name = "Energy", Artist = "Elektronomia", Icon = "rbxassetid://116844493359608" },
		{ Id = "rbxassetid://71286053398008", Name = "Entropy", Artist = "Distrion", Icon = "rbxassetid://82509588293660" },
		{ Id = "rbxassetid://139019292331925", Name = "Fall To Light", Artist = "Laszlo", Icon = "rbxassetid://91531364895694" },
		{ Id = "rbxassetid://105399334121832", Name = "Fearless", Artist = "Lost Sky", Icon = "rbxassetid://129052734243499" }, -- approved on appeal
		{ Id = "rbxassetid://120328274827277", Name = "Fearless Pt. II", Artist = "Lost Sky" }, -- approved on appeal
		{ Id = "rbxassetid://87816159849113", Name = "Flares", Artist = "NIVIRO", Icon = "rbxassetid://116917865444556" },
		{ Id = "rbxassetid://117024707857187", Name = "Flashback", Artist = "Elektronomia", Icon = "rbxassetid://105119541853984" },
		{ Id = "rbxassetid://98757126031576", Name = "Gravity", Artist = "Diamond Eyes" }, -- approved on appeal
		{ Id = "rbxassetid://79789417558616", Name = "Hello", Artist = "OMFG", Icon = "rbxassetid://136281050078627" },
		{ Id = "rbxassetid://114476974533004", Name = "Hope (Original Mix)", Artist = "Tobu", Icon = "rbxassetid://115784360220245" },
		{ Id = "rbxassetid://109661043829935", Name = "Infectious (Original Mix)", Artist = "Tobu", Icon = "rbxassetid://81371820372012" },
		{ Id = "rbxassetid://79146825070838", Name = "Invincible", Artist = "Deaf Kev", Icon = "rbxassetid://78057813855003" },
		{ Id = "rbxassetid://133544063956666", Name = "Invisible", Artist = "Zeus X Crona", Icon = "rbxassetid://77894729672724" },
		{ Id = "rbxassetid://83779867366872", Name = "Jumbo", Artist = "Alex Skrindo", Icon = "rbxassetid://104695279192123" },
		{ Id = "rbxassetid://106760482961098", Name = "Let's Go!", Artist = "Lensko", Icon = "rbxassetid://104441842320299" },
		{ Id = "rbxassetid://77955549712791", Name = "Limitless", Artist = "Elektronomia", Icon = "rbxassetid://135270533842622" },
		{ Id = "rbxassetid://125359381977853", Name = "Lights", Artist = "Jim Yosef", Icon = "rbxassetid://77961856767410" },
		{ Id = "rbxassetid://133623785434169", Name = "Lost", Artist = "Lost Sky", Icon = "rbxassetid://81821199148289" },
		{ Id = "rbxassetid://78688302990636", Name = "Nekozilla", Artist = "Different Heaven", Icon = "rbxassetid://92860903890034" },
		{ Id = "rbxassetid://103972132455684", Name = "Nevada", Artist = "Vicetone" },
		{ Id = "rbxassetid://89778608884561", Name = "Passion", Artist = "Jim Yosef", Icon = "rbxassetid://135056589453775" },
		{ Id = "rbxassetid://86551053862414", Name = "Popsicle", Artist = "LFZ", Icon = "rbxassetid://125129875181580" },
		{ Id = "rbxassetid://80287362299385", Name = "Puzzle", Artist = "RetroVision", Icon = "rbxassetid://124630637533246" },
		{ Id = "rbxassetid://87328134281284", Name = "Reflections", Artist = "Kasger", Icon = "rbxassetid://74956076116840" },
		{ Id = "rbxassetid://72150788374118", Name = "Rubik", Artist = "Distrion", Icon = "rbxassetid://101954401680332" },
		{ Id = "rbxassetid://131233053261498", Name = "Sky High pt.II", Artist = "Elektronomia", Icon = "rbxassetid://121971751039824" },
		{ Id = "rbxassetid://132833974326028", Name = "Sparks", Artist = "Elektronomia", Icon = "rbxassetid://103818016896164" },
		{ Id = "rbxassetid://118722488019445", Name = "Speed", Artist = "Jim Yosef", Icon = "rbxassetid://77467449975382" },
		{ Id = "rbxassetid://94165826817477", Name = "Time Lapse", Artist = "TheFatRat", Icon = "rbxassetid://120207319596799" },
		{ Id = "rbxassetid://84964400143788", Name = "Vitality", Artist = "Elektronomia", Icon = "rbxassetid://128052647183548" },
	},
}

Config.DropInterval = 12          -- seconds between single comet drops (GUESS, tuned for 10 players)
Config.LandingWarning = 3         -- seconds the landing marker shows before impact
Config.CometLifetime = 75         -- seconds an unclaimed comet stays in the crater
-- Meteors fall unrevealed; rarity is rolled on pickup from the grabber's own drop table.
Config.CoreChance = 0.2           -- share of single drops that land in the glowing impact core (lucky)
Config.CoreLuck = 3               -- core meteors multiply the grabber's Rare-and-up weights
Config.UplinkLuckPerLevel = 0.5   -- Satellite Uplink: +0.5 luck per level on every meteor you grab
Config.MaxCometsInArena = 20

Config.ShowerInterval = 300       -- a Meteor Shower every 5 minutes (restock / FOMO timer)
Config.ShowerCount = 14           -- comets per shower
Config.ShowerLuck = 3             -- shower meteors multiply the grabber's Rare-and-up weights
-- Hot zone: halfway between showers a red ring opens somewhere in the crater; for Duration s a
-- meteor with Luck lands inside it every Every s, so players meet and contest them. GUESSES.
Config.HotZone = { Interval = 300, Offset = 150, Duration = 45, Every = 3, Radius = 20, Luck = 2 }
-- Shower Scanner (co-op): every comet anyone brings home in the Window s after a shower starts
-- fills one shared bar (goal = PerPlayer x players, MinGoal..MaxGoal). When it fills, everyone
-- who delivered gets RP and Seconds of their own income (at least MinStardust). GUESSES.
-- Fragments: small glowing bits around the crater. Touch one for a few seconds of your
-- income (mikey 2026-12-06: "sure"). Kept small so they don't change pacing much.
Config.Fragments = { Count = 8, Respawn = 30, Seconds = 2, Min = 5 }

Config.Scanner = { Window = 120, PerPlayer = 2, MinGoal = 2, MaxGoal = 10, RP = 10, Seconds = 60, MinStardust = 300, Tokens = 5 }

-- Carrying and bonking ------------------------------------------------------

Config.CarrySpeedMultiplier = 0.7 -- carriers walk at 70% speed (tension on the way home)
Config.BonkRange = 8
Config.BonkCooldown = 1.2
Config.BonkKnockback = 70
-- Movement check (Systems/Movement): how fast a character may really move, from the server's WalkSpeed
Config.Movement = {
	CheckEvery = 1,        -- seconds between position samples (longer windows smooth out lag bursts)
	SpeedMargin = 1.5,     -- allowed = WalkSpeed x margin + slack (laggy and mobile players)
	SpeedSlack = 6,
	KnockbackGrace = 2.5,  -- no checks this long after a bonk (client ragdoll is 1.2 s)
	LiftGrace = 2,         -- no checks this long after a lift teleport
	Enforce = false,       -- false = log only; true = rubber-band the player back
	-- Custom controller (step 2 of Movement Research): OFF = Roblox's default Humanoid movement
	Custom = false,
	RunAccel = 0.12,       -- seconds to reach full speed while running (ControllerManager GroundController)
	RunDecel = 0.15,
	CarryAccel = 0.35,     -- a carried comet makes you heavier to start and stop
	CarryDecel = 0.3,
	JumpVelocity = 53,     -- studs/s upward, about the default 7.2 stud jump
	RideExtra = 0,         -- GroundController.GroundOffset = Humanoid.HipHeight + this; root stands at the default Humanoid height (the controller default of 1 sinks the feet ~1 stud)
	KnockedTime = 1.2,     -- input is ignored this long after a bonk (matches the old ragdoll)
	-- Route 2: our own kinematic controller with shape-cast collision (Controllers/Kinematic). OFF by default.
	Kinematic = false,
	Kin = {
		Width = 2,            -- body box width (studs)
		Height = 5,           -- body box height from the feet
		StepHeight = 1.6,     -- ledges up to this high are walked up (plot pads stand 1.4 above the floor)
		SnapDown = 0.6,       -- stay glued to ground that drops away by this much
		Skin = 0.03,          -- gap kept from surfaces
		MinGroundY = 0.6,     -- surface normal.Y needed to stand on it (about 53 degrees)
		Gravity = 196.2,      -- going up
		FallGravity = 330,    -- going down (heavier = less floaty)
		JumpCut = 0.45,       -- releasing jump while rising keeps this much of the rise speed
		Coyote = 0.1,         -- seconds you can still jump after leaving a ledge
		JumpBuffer = 0.1,     -- seconds an early jump press is remembered
		AirAccel = 0.35,      -- seconds to change speed in the air (ground uses RunAccel/CarryAccel)
		MaxFall = 160,        -- terminal speed
		Turn = 10,            -- body turn smoothing (higher = snappier); the head turns ahead of it
		WalkPace = 5,         -- walk speed, studs/s (C toggles)
		JogShare = 0.43,      -- default jog as a share of WalkSpeed
		SprintShare = 0.65,   -- sprint (hold Shift) as a share of WalkSpeed
		JogMin = 12,          -- ...a slow character still jogs and sprints at least this fast (never past WalkSpeed)
		SprintMin = 16,
		StrafeSpeed = 0.5,    -- locked on: sideways speed as a fraction of run speed
		BackSpeed = 0.35,     -- locked on: backwards speed as a fraction of run speed
		HopSpeed = 38,        -- locked on: sidehop (jump while moving sideways) studs/s
		HopUp = 0.75,         -- sidehop height as a fraction of a normal jump
		HopTime = 0.6,        -- sidehop body roll time, s
		FlipSpeed = 30,       -- locked on: backflip (jump while moving backwards) studs/s
		FlipUp = 1.0,         -- backflip height as a fraction of a normal jump
		FlipTime = 0.6,       -- backflip somersault time, s
		LeanTurn = 0.04,      -- body roll into a turn, rad per rad/s of turning
		LeanMax = 0.2,        -- most the body rolls into a turn, rad
		LeanFwd = 0.03,       -- forward lean at full run, rad (the run clips already lean)
		LeanAccel = 0.01,     -- lean into speeding up and back into braking, rad per stud/s of change
		LeanAccelMax = 0.18,  -- most that lean adds, rad
		FidgetAfter = 7,      -- idle seconds before a fidget animation
		LedgeReach = 1.2,     -- how far in front of the body a ledge is looked for
		LedgeMin = 3.0,       -- ledge top must be this far above the feet to grab (studs)
		LedgeMax = 4.6,       -- ...and at most this far (higher ledges are too tall)
		HangDrop = 3.0,       -- feet hang this far below the ledge top
		LedgeOver = 0.8,      -- how far onto the top the pull-up finishes
		ClimbTime = 0.35,     -- seconds for the pull-up
		GrabCooldown = 0.4,   -- no re-grab for this long after letting go
	},
	-- Our own third-person camera (Controllers/CameraRig). OFF = Roblox's default camera. Works with or without Kinematic.
	CustomCamera = false,
	Cam = {
		Distance = 11,        -- starting distance behind the character (studs)
		MinDistance = 4,
		Height = 2.2,         -- look-at point above the root
		Shoulder = 1.6,       -- camera slides this far to the right so the character sits left of centre
		ShoulderLock = 2.4,   -- same, while shift lock is on
		Pitch = -10,          -- starting pitch (degrees, negative looks down)
		PitchMin = -75,
		PitchMax = 60,
		FollowXZ = 40,        -- how tightly the camera follows sideways (higher = tighter)
		FollowY = 7,          -- how tightly it follows height (low = steps and ledge climbs do not bounce the view)
		TurnSmooth = 28,      -- look input smoothing (higher = snappier)
		ZoomSmooth = 10,
		MouseDeg = 0.25,      -- degrees per pixel at mouse sensitivity 1
		TouchDeg = 0.35,
		PadDeg = 140,         -- degrees per second at full right stick
		ZoomStep = 2,         -- studs per wheel click
		Radius = 0.45,        -- camera collision sphere
		PushOut = 12,         -- how fast the camera eases back out after a wall blocked it
		FovBase = 68,
		FovRun = 6,           -- extra degrees at full speed
	},
}

-- Bases ---------------------------------------------------------------------

Config.PlotCount = 7              -- one plot per player (180 x 180 lots); set Server Size to 7
Config.StartPads = 1               -- the expanding base starts with one pad (Pad2/Pad3 are cheap)
Config.MaxPads = 12
Config.FreeShieldDuration = 30    -- the free shield lasts 30 s...
Config.FreeShieldCooldown = 120   -- ...and recharges every 2 minutes

-- Economy -------------------------------------------------------------------

Config.BaseWalkSpeed = 16
Config.SpeedPerLevel = 2
Config.MaxSpeedLevel = 10

-- Progression v3 prices (mikey: "go v3 prices", 2026-12-05) for the steps that need rebirths,
-- keyed by step id. From tools/progression_v3_sim.py: income when you reach the step x 2-5 min.
Config.StepPrices = {
	-- Rebirth 1
	Pad9 = 822000, Speed7 = 735400, Telescope6 = 297300, Refinery5 = 171100, Tractor4 = 360400, Alarm4 = 479700, Vault5 = 526100,
	-- Rebirth 2
	Pad10 = 4224000, Speed8 = 3270900, Telescope7 = 2094900, Refinery6 = 1449600, Uplink3 = 800000, Shield5 = 1961100, Alarm5 = 2742900,
	-- Rebirth 3
	Pad11 = 21141000, Speed9 = 13464000, Telescope8 = 11475000, Refinery7 = 8268000, Refinery8 = 16256300, Tractor5 = 9639000,
	-- Rebirth 4
	Pad12 = 71979600, Speed10 = 44220600, Telescope9 = 35626500, Telescope10 = 88942800, Refinery9 = 55792800, Refinery10 = 107445000,
}

function Config.SpeedCost(level: number): number
	-- cost of going from `level` to `level + 1`
	return Config.StepPrices["Speed" .. (level + 1)] or math.floor(100 * 2.2 ^ level)
end

local BOOTSTRAP_PAD_COST = { 100, 200 } -- Pad2, Pad3
-- Phase 4 pacing (economy sim, 2026-12-05): flatten the last three pads (were 182K / 547K / 1.64M)
local LATE_PAD_COST = { [9] = 109600, [10] = 142100, [11] = 159100 } -- Pad10, Pad11, Pad12

function Config.PadCost(currentPads: number): number
	-- cost of buying pad number currentPads + 1 (Pad4 = 250, then x3 each)
	local v3 = Config.StepPrices["Pad" .. (currentPads + 1)]
	if v3 then
		return v3
	end
	if BOOTSTRAP_PAD_COST[currentPads] then
		return BOOTSTRAP_PAD_COST[currentPads]
	end
	if LATE_PAD_COST[currentPads] then
		return LATE_PAD_COST[currentPads]
	end
	return math.floor(250 * 3 ^ (currentPads - 3))
end

-- Observatory upgrades -------------------------------------------------------
-- Each one is a Stardust sink with a visible piece on the player's base.
-- Cost of going from `level` to `level + 1` = floor(Base * Growth ^ level),
-- unless Costs[level + 1] sets it (Phase 4 pacing fixes from the economy sim, 2026-12-05).

Config.Upgrades = {
	{ Key = "Telescope", Name = "Telescope", Max = 10, Base = 400, Growth = 1.9, Desc = "+3% chance per level to upgrade a comet's rarity when you grab it. Lv 10: a beam shows your best meteors before they land" },
	{ Key = "Refinery", Name = "Stardust Refinery", Max = 10, Base = 600, Growth = 2.0, Costs = { [9] = 120400, [10] = 183200 }, Desc = "+10% income per level" },
	{ Key = "Tractor", Name = "Tractor Beam", Max = 5, Base = 500, Growth = 2.4, Desc = "Carry comets faster: +5% carry speed per level" },
	{ Key = "ShieldGen", Name = "Shield Generator", Max = 5, Base = 800, Growth = 2.5, Desc = "Free shield lasts +10s and recharges 15s faster per level" },
	{ Key = "Alarm", Name = "Alarm Turret", Max = 5, Base = 700, Growth = 2.5, Desc = "Intruders on your base move 8% slower per level, and you get warned" },
	{ Key = "Vault", Name = "Stardust Vault", Max = 5, Base = 1000, Growth = 2.6, Costs = { [5] = 38100 }, Desc = "+4h offline cap and +5% offline earnings per level" },
	{ Key = "Uplink", Name = "Satellite Uplink", Max = 3, Base = 2500, Growth = 4, Costs = { 2000, 7100, 26600 }, Desc = "Pings lucky meteors (core and shower) and adds luck to every meteor you grab" },
	-- Wing prices (mikey OK, 2026-12-05): a full wing (building + 10 levels) is ~15-20 min of
	-- end-of-run income at its rebirth (sim: R5 ~50M/min, R6/R7 ~100M/min). Wings reset each rebirth.
	-- Rebirth 5 wing (levels in Config.StarForge.Levels)
	{ Key = "Forge", Name = "Star Forge", Max = 10, Base = 20000000, Growth = 1.25, MinRebirths = 5, Desc = "Faster burns, more double tier-ups and boosters" },
	-- Rebirth 6 wing (levels in Config.OrbitalRing.Levels)
	{ Key = "Ring", Name = "Orbital Ring", Max = 10, Base = 40000000, Growth = 1.25, MinRebirths = 6, Desc = "Shorter chains, a longer chain window and a longer boost" },
	-- Rebirth 7 wing (levels in Config.DeepVault.Levels)
	{ Key = "Deep", Name = "Deep Vault", Max = 10, Base = 45000000, Growth = 1.25, MinRebirths = 7, Desc = "More vault slots and a higher value cap" },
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
	local v3 = Config.StepPrices[(def.Key == "ShieldGen" and "Shield" or def.Key) .. (level + 1)]
	return v3 or def.Costs and def.Costs[level + 1] or math.floor(def.Base * def.Growth ^ level)
end

-- Customization ---------------------------------------------------------------
-- Cosmetics are bought with Stardust (Price) or Robux (Premium = key into
-- Config.PremiumProducts), or earned (Earn = { stat, goal }: unlocked by playing, never sold;
-- stats: Delivered, Scanners, DaysPlayed, Rebirths, Index, Steals, Heists, Recovered,
-- "Found:<Rarity>"). The first item in each category is the free default.
-- Owned/equipped items are saved per player in PlayerData.Cosmetics.

local RGB = Color3.fromRGB

Config.CosmeticCategories = {
	{ Key = "Theme", Name = "Themes" },
	{ Key = "Dome", Name = "Domes" },
	{ Key = "Trim", Name = "Trim" },
	{ Key = "Pad", Name = "Pads" },
	{ Key = "Portal", Name = "Portal" },
	{ Key = "Sign", Name = "Sign" },
	{ Key = "Trail", Name = "Trail" },
	{ Key = "Bonker", Name = "Bonker" },
	{ Key = "Title", Name = "Title" },
}

Config.Cosmetics = {
	Theme = {
		{ Key = "Classic", Name = "Classic", Price = 0, Desc = "Your plot's own color" },
		{ Key = "Lunar", Name = "Lunar Base", Price = 1500, Desc = "Grey moon-rock and concrete", Floor = { RGB(150, 150, 160), Enum.Material.Slate }, Wall = { RGB(110, 110, 120), Enum.Material.Concrete } },
		{ Key = "NeonNight", Name = "Neon Night", Price = 5000, Desc = "Black glass with cyan neon", Floor = { RGB(20, 20, 35), Enum.Material.Glass }, Wall = { RGB(15, 15, 25), Enum.Material.Metal }, Trim = RGB(0, 255, 255) },
		{ Key = "Crystal", Name = "Crystal Cavern", Price = 12000, Desc = "Icy crystal floor", Floor = { RGB(150, 220, 255), Enum.Material.Ice }, Wall = { RGB(100, 160, 220), Enum.Material.Glass }, Trim = RGB(160, 230, 255) },
		{ Key = "Volcanic", Name = "Volcanic", Price = 20000, Desc = "Basalt with lava trim", Floor = { RGB(50, 35, 35), Enum.Material.Basalt }, Wall = { RGB(40, 25, 25), Enum.Material.Basalt }, Trim = RGB(255, 110, 40) },
		{ Key = "Golden", Name = "Golden Age", Price = 50000, Desc = "Gold and marble", Floor = { RGB(230, 190, 90), Enum.Material.Foil }, Wall = { RGB(200, 160, 70), Enum.Material.Marble }, Trim = RGB(255, 230, 140) },
		{ Key = "Nebula", Name = "Nebula", Premium = "ThemeNebula", Desc = "Deep-space glass, pink neon", Floor = { RGB(70, 30, 110), Enum.Material.Glass }, Wall = { RGB(50, 20, 80), Enum.Material.Glass }, Trim = RGB(255, 80, 200) },
	},
	Dome = {
		{ Key = "Classic", Name = "Classic", Price = 0, Desc = "White metal dome" },
		{ Key = "Glass", Name = "Glass", Price = 2000, Desc = "See-through glass dome", Color = RGB(180, 220, 255), Material = Enum.Material.Glass, Transparency = 0.35 },
		{ Key = "Copper", Name = "Copper", Price = 4000, Desc = "Warm copper plating", Color = RGB(190, 110, 70), Material = Enum.Material.Metal },
		{ Key = "Ringed", Name = "Ringed", Price = 8000, Desc = "A glowing planet ring", Ring = true },
		{ Key = "CrystalDome", Name = "Crystal", Price = 15000, Desc = "Glowing crystal dome", Color = RGB(120, 230, 255), Material = Enum.Material.Neon, Transparency = 0.3 },
		{ Key = "Galaxy", Name = "Galaxy", Premium = "DomeGalaxy", Desc = "Purple galaxy with a ring", Color = RGB(90, 40, 160), Material = Enum.Material.Neon, Ring = true },
		{ Key = "RoseDome", Name = "Rose Glass", Crate = "Nebula", Tier = "Rare", Desc = "From the Nebula Crate", Color = RGB(255, 140, 190), Material = Enum.Material.Glass, Transparency = 0.4 },
		{ Key = "SwirlDome", Name = "Nebula Swirl", Crate = "Nebula", Tier = "Legendary", Desc = "From the Nebula Crate", Color = RGB(170, 90, 255), Material = Enum.Material.ForceField, Transparency = 0.3 },
		{ Key = "AuroraDome", Name = "Aurora", Earn = { "DaysPlayed", 30 }, Desc = "Earned: play on 30 different days", Color = RGB(80, 255, 190), Material = Enum.Material.Neon, Transparency = 0.35 },
	},
	Trim = {
		{ Key = "Plot", Name = "Plot Color", Price = 0, Desc = "Matches your plot" },
		{ Key = "Gold", Name = "Gold", Price = 500, Color = RGB(255, 200, 60) },
		{ Key = "Cyan", Name = "Cyan", Price = 500, Color = RGB(0, 230, 255) },
		{ Key = "Pink", Name = "Pink", Price = 500, Color = RGB(255, 90, 200) },
		{ Key = "Lime", Name = "Lime", Price = 500, Color = RGB(140, 255, 80) },
		{ Key = "White", Name = "White", Price = 500, Color = RGB(255, 255, 255) },
		{ Key = "Red", Name = "Red", Price = 500, Color = RGB(255, 60, 60) },
		{ Key = "Aurora", Name = "Aurora", Earn = { "DaysPlayed", 3 }, Desc = "Earned: play on 3 different days", Color = RGB(120, 255, 200) },
		{ Key = "Mint", Name = "Mint", Crate = "Nebula", Tier = "Common", Desc = "From the Nebula Crate", Color = RGB(150, 255, 200) },
		{ Key = "Lavender", Name = "Lavender", Crate = "Nebula", Tier = "Common", Desc = "From the Nebula Crate", Color = RGB(190, 160, 255) },
		{ Key = "Ember", Name = "Ember", Earn = { "WeeklySets", 1 }, Desc = "Earned: finish a weekly set", Color = RGB(255, 110, 40) },
	},
	Pad = {
		{ Key = "Metal", Name = "Metal", Price = 0, Desc = "Standard pads" },
		{ Key = "CrystalPad", Name = "Crystal", Price = 3000, Color = RGB(120, 230, 255), Material = Enum.Material.Neon, Transparency = 0.3 },
		{ Key = "Holo", Name = "Hologram", Price = 6000, Color = RGB(120, 255, 220), Material = Enum.Material.ForceField },
		{ Key = "GoldPad", Name = "Gold", Price = 15000, Color = RGB(255, 200, 60), Material = Enum.Material.Foil },
		{ Key = "LavaPad", Name = "Lava", Crate = "Nebula", Tier = "Rare", Desc = "From the Nebula Crate", Color = RGB(255, 90, 30), Material = Enum.Material.CrackedLava },
		{ Key = "GalaxyPad", Name = "Galaxy", Crate = "Nebula", Tier = "Epic", Desc = "From the Nebula Crate", Color = RGB(140, 80, 255), Material = Enum.Material.Neon, Transparency = 0.25 },
		{ Key = "FrostPad", Name = "Frost", Earn = { "WeeklySets", 3 }, Desc = "Earned: finish 3 weekly sets", Color = RGB(180, 230, 255), Material = Enum.Material.Ice },
		{ Key = "TeamPad", Name = "Team Spirit", Earn = { "Scanners", 5 }, Desc = "Earned: help fill 5 Shower Scanners", Color = RGB(255, 170, 60), Material = Enum.Material.ForceField },
	},
	Portal = {
		{ Key = "Cyan", Name = "Cyan Ring", Price = 0, Desc = "Standard drop zone" },
		{ Key = "Vortex", Name = "Vortex", Price = 4000, Color = RGB(170, 90, 255), Fx = "Vortex" },
		{ Key = "Starburst", Name = "Starburst", Price = 8000, Color = RGB(255, 200, 60), Fx = "Starburst" },
		{ Key = "GalaxyPortal", Name = "Galaxy", Premium = "PortalGalaxy", Color = RGB(255, 80, 200), Fx = "Galaxy" },
		{ Key = "Eclipse", Name = "Eclipse", Earn = { "DaysPlayed", 14 }, Desc = "Earned: play on 14 different days", Color = RGB(255, 140, 40), Fx = "Eclipse" },
	},
	Sign = {
		{ Key = "White", Name = "White", Price = 0 },
		{ Key = "Gold", Name = "Gold", Price = 1000, Color = RGB(255, 200, 60) },
		{ Key = "Cyan", Name = "Cyan", Price = 1000, Color = RGB(0, 230, 255) },
		{ Key = "Pink", Name = "Pink", Price = 1000, Color = RGB(255, 90, 200) },
		{ Key = "Starlight", Name = "Starlight", Earn = { "DaysPlayed", 5 }, Desc = "Earned: play on 5 different days", Color = RGB(200, 220, 255) },
		{ Key = "Coral", Name = "Coral", Crate = "Nebula", Tier = "Common", Desc = "From the Nebula Crate", Color = RGB(255, 130, 110) },
		{ Key = "Sunset", Name = "Sunset", Crate = "Nebula", Tier = "Common", Desc = "From the Nebula Crate", Color = RGB(255, 170, 80) },
		{ Key = "Nebula", Name = "Nebula", Earn = { "WeeklySets", 2 }, Desc = "Earned: finish 2 weekly sets", Color = RGB(170, 110, 255) },
	},
	Trail = {
		{ Key = "None", Name = "None", Price = 0, Desc = "No trail while carrying" },
		{ Key = "Sparkles", Name = "Sparkles", Price = 2500, Desc = "White sparkles behind your comet" },
		{ Key = "Stardust", Name = "Stardust", Price = 6000, Desc = "A long trail of golden dust" },
		{ Key = "Rainbow", Name = "Rainbow", Premium = "TrailRainbow", Desc = "Every color at once" },
		{ Key = "CometTail", Name = "Comet Tail", Earn = { "DaysPlayed", 7 }, Desc = "Earned: play on 7 different days" },
	},
	Bonker = {
		{ Key = "Classic", Name = "Classic", Price = 0, Desc = "The trusty pink bonker" },
		{ Key = "StarWand", Name = "Star Wand", Price = 3000, Desc = "A glowing star on a stick" },
		{ Key = "Hammer", Name = "Hammer", Price = 7000, Desc = "Heavy-duty bonking" },
		{ Key = "Chicken", Name = "Rubber Chicken", Premium = "BonkerChicken", Desc = "Maximum humiliation" },
		{ Key = "MeteorMace", Name = "Meteor Mace", Earn = { "DaysPlayed", 21 }, Desc = "Earned: play on 21 different days" },
	},
	-- Shown over your name. Earned only.
	Title = {
		{ Key = "None", Name = "No title", Price = 0, Desc = "Earn titles by playing" },
		{ Key = "Stargazer", Name = "Stargazer", Earn = { "Delivered", 1 }, Desc = "Bring your first comet home", Color = RGB(180, 220, 255) },
		{ Key = "Hauler", Name = "Comet Hauler", Earn = { "Delivered", 250 }, Desc = "Bring 250 comets home", Color = RGB(140, 200, 255) },
		{ Key = "Collector", Name = "Collector", Earn = { "Index", 6 }, Desc = "Find 6 kinds of comet", Color = RGB(120, 230, 160) },
		{ Key = "Archivist", Name = "Archivist", Earn = { "Index", 12 }, Desc = "Find all 12 kinds of comet", Color = RGB(80, 255, 140) },
		{ Key = "LegendHunter", Name = "Legend Hunter", Earn = { "Found:Legendary", 1 }, Desc = "Find a Legendary comet", Color = RGB(255, 170, 40) },
		{ Key = "CosmicSoul", Name = "Cosmic Soul", Earn = { "Found:Cosmic", 1 }, Desc = "Find a Cosmic comet", Color = RGB(255, 80, 200) },
		{ Key = "Reborn", Name = "Reborn", Earn = { "Rebirths", 1 }, Desc = "Rebirth once", Color = RGB(200, 120, 255) },
		{ Key = "StarVeteran", Name = "Star Veteran", Earn = { "Rebirths", 5 }, Desc = "Rebirth 5 times", Color = RGB(170, 90, 255) },
		{ Key = "Thief", Name = "Comet Thief", Earn = { "Steals", 10 }, Desc = "Steal 10 comets", Color = RGB(255, 90, 90) },
		{ Key = "HeistMaster", Name = "Heist Master", Earn = { "Heists", 25 }, Desc = "Pull off 25 heists", Color = RGB(255, 60, 60) },
		{ Key = "Avenger", Name = "Avenger", Earn = { "Recovered", 10 }, Desc = "Win back 10 comets with a revenge bonk", Color = RGB(255, 200, 60) },
		{ Key = "TeamPlayer", Name = "Team Player", Earn = { "Scanners", 10 }, Desc = "Help fill 10 Shower Scanners", Color = RGB(255, 170, 60) },
		{ Key = "Regular", Name = "Regular", Earn = { "DaysPlayed", 7 }, Desc = "Play on 7 different days", Color = RGB(200, 220, 255) },
		{ Key = "Veteran", Name = "Veteran", Earn = { "DaysPlayed", 30 }, Desc = "Play on 30 different days", Color = RGB(255, 230, 140) },
		{ Key = "CometHunter", Name = "Comet Hunter", Earn = { "WeeklySets", 4 }, Desc = "Finish 4 weekly sets", Color = RGB(255, 150, 60) },
	},
}

-- Robux-only cosmetics. Id 0 = not created yet (needs mikey's OK to create);
-- the menu shows "coming soon" until an Id is filled in.
Config.PremiumProducts = {
	ThemeNebula = { Id = 0, Price = 149, Item = "Theme.Nebula" },
	DomeGalaxy = { Id = 0, Price = 99, Item = "Dome.Galaxy" },
	PortalGalaxy = { Id = 0, Price = 79, Item = "Portal.GalaxyPortal" },
	TrailRainbow = { Id = 0, Price = 99, Item = "Trail.Rainbow" },
	BonkerChicken = { Id = 0, Price = 129, Item = "Bonker.Chicken" },
}

function Config.GetCosmetic(category: string, key: string)
	for _, item in Config.Cosmetics[category] or {} do
		if item.Key == key then
			return item
		end
	end
	return nil
end

function Config.DefaultCosmetic(category: string): string
	local list = Config.Cosmetics[category]
	return list and list[1].Key or ""
end

-- A comet bumped off a full base (or sold) is worth this many seconds of its income.
Config.ReplaceSellSeconds = 30

-- Rebirth: reset Stardust, pads and upgrades. The reward is Star Cores for the
-- Rebirth Shop (Config.Perks); there is no flat income bonus any more.
Config.RebirthCostGrowth = 1.5    -- past the Config.RebirthCosts list, each rebirth costs 1.5x the last (was 3x; income plateaus ~1.7M/s past R6, mikey OK 2026-12-05)
Config.RebirthMinObsLevel = 20    -- the base must be built out first...
Config.RebirthMinPads = 8         -- ...and have at least this many pads

-- Rebirth Shop v1 (Phase 4 Plan): perks bought with Star Cores, kept through every rebirth.
-- Each rebirth pays 3 + the rebirth number. Costs: Cost[lv + 1], or the last entry.
Config.Perks = {
	{ Key = "HeadStart", Name = "Head Start", Max = 4, Cost = { 1, 2, 3, 4 }, Desc = "Start each run with +1 pad per level" },
	{ Key = "LuckySky", Name = "Lucky Sky", Max = 5, Cost = { 3 }, Desc = "+5% weight on Rare and better per level" },
	{ Key = "SwiftBoots", Name = "Swift Boots", Max = 5, Cost = { 2 }, Desc = "+2 base walk speed per level" },
}

function Config.GetPerk(key: string)
	for _, perk in Config.Perks do
		if perk.Key == key then
			return perk
		end
	end
	return nil
end

function Config.PerkCost(perk, level: number): number
	return perk.Cost[level + 1] or perk.Cost[#perk.Cost]
end

function Config.StarCoresFor(rebirthNumber: number): number
	return 3 + rebirthNumber
end

-- Progression v3: rebirth N costs N+4 minutes of end-of-run income (rebirths 1-6); past that, x1.5 each.
Config.RebirthCosts = { 139000, 1712000, 9072000, 44064000, 227070000, 497100000 }

function Config.RebirthCost(rebirths: number): number
	local list = Config.RebirthCosts
	return list[rebirths + 1] or math.floor(list[#list] * Config.RebirthCostGrowth ^ (rebirths + 1 - #list))
end

-- Research Lab (Phase 4): a room built mid-run. Research spends Stardust + Research Points
-- (RP: each comet brought home or stolen pays its rarity number, Common 1 .. Singularity 12)
-- and is kept through Rebirth. Costs are GUESS values for the first playtests.
Config.Research = {
	{ Key = "Rarity1", Name = "Rarity Research I", RP = 120, Stardust = 15000, Tier = true },
	{ Key = "Rarity2", Name = "Rarity Research II", RP = 400, Stardust = 60000, Tier = true, Needs = "Rarity1" },
	{ Key = "Rarity3", Name = "Rarity Research III", RP = 1200, Stardust = 250000, Tier = true, Needs = "Rarity2" },
	{ Key = "Pity", Name = "Pity Calibration", RP = 200, Stardust = 30000, Pity = 3, Desc = "Your guaranteed good comet comes 3 grabs sooner" },
	-- Quick Rebuild (mikey, 2026-12-05: re-unlocking everything after each rebirth is tedious):
	-- each rebirth starts with the first Start steps of the core build (47 steps, B1 .. Pad8) done.
	-- One card in the Lab (Group). Costs are GUESSES.
	{ Key = "Start1", Name = "Quick Rebuild I", Group = "Start", RP = 150, Stardust = 50000, Start = 10, Desc = "Rebirth with your observatory built up to the Foyer Shell (10 steps)" },
	{ Key = "Start2", Name = "Quick Rebuild II", Group = "Start", RP = 400, Stardust = 250000, Start = 20, Needs = "Start1", Desc = "Rebirth with your observatory built up to the Stair and Gallery (20 steps)" },
	{ Key = "Start3", Name = "Quick Rebuild III", Group = "Start", RP = 1000, Stardust = 1500000, Start = 30, Needs = "Start2", Desc = "Rebirth with your observatory built up to the Refinery Wing (30 steps)" },
	{ Key = "Start4", Name = "Quick Rebuild IV", Group = "Start", RP = 2500, Stardust = 8000000, Start = 40, Needs = "Start3", Desc = "Rebirth with your observatory built up to the Upper Planetarium (40 steps)" },
}

function Config.GetResearch(key: string)
	for _, r in Config.Research do
		if r.Key == key then
			return r
		end
	end
	return nil
end

-- Bounties (Phase 4): 3 short tasks at a time. Finishing one pays Seconds x Goal of your income
-- (at least BountyMinStardust) plus RP, and a new one rolls in. MinPlayers: needs other players,
-- so it only rolls (and stays) while the server has that many. Numbers are GUESSES.
Config.Bounties = {
	{ Kind = "Catch", Text = "Catch %d comets", Goals = { 4, 6, 8 }, Seconds = 15, RP = 5 },
	{ Kind = "Deliver", Text = "Bring %d comets home", Goals = { 3, 5, 7 }, Seconds = 20, RP = 6 },
	{ Kind = "Rare", Text = "Bring home %d Rare+", Goals = { 1, 2, 3 }, Seconds = 40, RP = 10 },
	{ Kind = "Steal", Text = "Steal %d comets", Goals = { 1, 2 }, Seconds = 60, RP = 10, MinPlayers = 2 },
	{ Kind = "Bonk", Text = "Bonk %d comet carriers", Goals = { 1, 2 }, Seconds = 60, RP = 10, MinPlayers = 2 },
}
Config.BountySlots = 3
function Config.GetBounty(kind: string)
	for _, def in Config.Bounties do
		if def.Kind == kind then
			return def
		end
	end
	return nil
end
Config.BountyMinStardust = 150

-- Crates (mikey 2026-12-06: Star Tokens only at first). Star Tokens are earn-only, so these are
-- not paid random items; if Robux ever buys tokens or crates, the paid random items rules apply.
-- Items list Crate = key and Tier. A tier is picked by Weight, then an item in it at random.
-- Pity: an Epic+ item at least every Pity opens. Duplicates refund Star Tokens.
Config.Crates = {
	Nebula = {
		Name = "Nebula Crate",
		Cost = 25,
		Pity = 10,
		Tiers = {
			{ Name = "Common", Weight = 60, Refund = 5 },
			{ Name = "Rare", Weight = 25, Refund = 10 },
			{ Name = "Epic", Weight = 11, Refund = 20 },
			{ Name = "Legendary", Weight = 4, Refund = 40 },
		},
	},
}
Config.CrateOrder = { "Nebula" }

-- Weekly set: 5 bigger goals, counted from Monday 00:00 UTC. Finishing all 5 pays Star Tokens
-- (for crates later) and counts toward the WeeklySets cosmetics. Missing a week costs nothing.
Config.Weekly = {
	Tokens = 50,
	Tasks = {
		{ Stat = "Delivered", Goal = 60, Text = "Bring %d comets home" },
		{ Stat = "Caught", Goal = 100, Text = "Catch %d comets" },
		{ Stat = "EpicHome", Goal = 3, Text = "Bring home %d Epic+" },
		{ Stat = "Scanners", Goal = 3, Text = "Fill %d Shower Scanners" },
		{ Stat = "DaysPlayed", Goal = 3, Text = "Play on %d days" },
	},
}

-- Daily reward: claimed on join once per UTC day. Coming back the next day raises the streak
-- (1-7, then starts over); missing a day resets it. Pays Seconds of income (at least
-- DailyMinStardust), and day 7 adds a Star Core. GUESSES.
Config.Daily = { Seconds = { 60, 90, 120, 180, 240, 300, 480 }, DailyMinStardust = 300, Day7Cores = 1 }

Config.OfflineRate = 0.5          -- offline earnings at 50% of live income
Config.OfflineCapSeconds = 8 * 3600

-- Monetization --------------------------------------------------------------
-- Create these as Developer Products in Creator Hub (your game > Monetization >
-- Developer Products) and paste the IDs here. An ID of 0 means "not set up yet":
-- the button shows but tells you it isn't configured.

Config.Products = {
	StarterPack   = { Id = 3739669519, Price = 49,  Name = "Starter Pack",     Desc = "500 Stardust, a Rare comet and a 1-hour shield. One time only." },
	DoubleOffline = { Id = 3739669604, Price = 19,  Name = "2x Offline",       Desc = "Double the Stardust you earned while away." },
	Shield1h      = { Id = 3739669621, Price = 25,  Name = "1h Shield",        Desc = "Nobody can steal from your base for 1 hour." },
	SpeedS        = { Id = 3739669637, Price = 15,  Name = "+2 Speed",         Desc = "+2 walk speed for 15 minutes." },
	SpeedM        = { Id = 3739669721, Price = 39,  Name = "+5 Speed",         Desc = "+5 walk speed for 15 minutes." },
	SpeedL        = { Id = 3739669749, Price = 99,  Name = "+10 Speed",        Desc = "+10 walk speed for 15 minutes." },
	StardustS     = { Id = 3739669767, Price = 25,  Name = "Stardust Pouch",   Desc = "10 minutes of your income (at least 300)." },
	StardustM     = { Id = 3739669835, Price = 99,  Name = "Stardust Crate",   Desc = "1 hour of your income (at least 2,000)." },
	StardustL     = { Id = 3739669855, Price = 399, Name = "Stardust Vault",   Desc = "8 hours of your income (at least 15,000)." },
	LuckyShower   = { Id = 3739669869, Price = 99,  Name = "Lucky Shower",     Desc = "Start a Meteor Shower for the whole server, with your name on it." },
}

-- Order the shop shows products in (cheap starter offer first).
Config.ShopOrder = { "StarterPack", "StardustS", "StardustM", "StardustL", "SpeedS", "SpeedM", "SpeedL", "Shield1h", "LuckyShower" }

Config.SpeedBoostSeconds = 15 * 60
Config.SpeedBoosts = { SpeedS = 2, SpeedM = 5, SpeedL = 10 } -- mikey 2026-12-06: small, so paid speed doesn't win PvP chases
Config.StardustPacks = {
	StardustS = { Seconds = 600,   Min = 300 },
	StardustM = { Seconds = 3600,  Min = 2000 },
	StardustL = { Seconds = 28800, Min = 15000 },
}

-- Admin panel: always on in Studio for UserIds in ServerScriptService.AdminList.
-- On live servers it stays off unless this is true (and the player is on that list).
Config.AdminEnabled = false

-- After this many "not enough Stardust" misses in a session, open the shop directly.
Config.MissesBeforeShop = 3

-- Helpers ---------------------------------------------------------------------

-- Star Forge (Rebirth 5 wing). Every number the forge uses lives here; the server code only
-- reads this table. Inputs comets of one rarity burn into a "Forged <next rarity>" that earns
-- like that rarity x Multiplier. Forged Stars can't be forged again. All values are GUESSES.
Config.StarForge = {
	Name = "Star Forge",
	MinRebirths = 5,
	Inputs = 3,
	Multiplier = 1.5,
	-- per Forge level (0 = just built): burn seconds, chance the star jumps two rarities
	-- instead of one, chance of a random booster on each finished fuse
	Levels = {
		[0] = { Burn = 90, Double = 0.00, Booster = 0.00 },
		[1] = { Burn = 85, Double = 0.02, Booster = 0.04 },
		[2] = { Burn = 80, Double = 0.04, Booster = 0.08 },
		[3] = { Burn = 75, Double = 0.06, Booster = 0.12 },
		[4] = { Burn = 70, Double = 0.08, Booster = 0.16 },
		[5] = { Burn = 65, Double = 0.10, Booster = 0.20 },
		[6] = { Burn = 60, Double = 0.12, Booster = 0.24 },
		[7] = { Burn = 55, Double = 0.14, Booster = 0.28 },
		[8] = { Burn = 50, Double = 0.16, Booster = 0.32 },
		[9] = { Burn = 45, Double = 0.18, Booster = 0.36 },
		[10] = { Burn = 40, Double = 0.20, Booster = 0.40 },
	},
	-- One is picked by Weight when a booster rolls. Kind: Income (x Mult for Seconds),
	-- Speed (+Amount walk speed for Seconds), Comet (a free comet of the fused rarity)
	Boosters = {
		{ Key = "Income2x", Name = "x2 income for 2 minutes", Kind = "Income", Mult = 2, Seconds = 120, Weight = 45 },
		{ Key = "FreeComet", Name = "a free comet", Kind = "Comet", Weight = 35 },
		{ Key = "Speed10", Name = "+10 speed for 2 minutes", Kind = "Speed", Amount = 10, Seconds = 120, Weight = 20 },
	},
}

-- Orbital Ring (Rebirth 6 wing). Comets brought home within Window seconds of each other build
-- a chain; at Links the ring is charged. Pressing it gives Seconds of x Mult income and pulls
-- arena comets within PullRadius toward you at PullSpeed studs/s. All values are GUESSES.
Config.OrbitalRing = {
	Name = "Orbital Ring",
	MinRebirths = 6,
	Mult = 2,
	PullRadius = 60,
	PullSpeed = 12,
	-- per Ring level (0 = just built)
	Levels = {
		[0] = { Links = 10, Window = 20, Seconds = 60 },
		[1] = { Links = 10, Window = 22, Seconds = 64 },
		[2] = { Links = 9, Window = 24, Seconds = 68 },
		[3] = { Links = 9, Window = 26, Seconds = 72 },
		[4] = { Links = 8, Window = 28, Seconds = 76 },
		[5] = { Links = 8, Window = 30, Seconds = 80 },
		[6] = { Links = 7, Window = 32, Seconds = 84 },
		[7] = { Links = 7, Window = 34, Seconds = 88 },
		[8] = { Links = 6, Window = 36, Seconds = 92 },
		[9] = { Links = 6, Window = 38, Seconds = 96 },
		[10] = { Links = 5, Window = 40, Seconds = 100 },
	},
}

-- Star Scope (the Dome's telescope, Rebirth 3). Mark a rival base: they get warned and see you
-- glow red; you get a red pillar over their base. Steal from them and get it home while the mark
-- lasts for a heist bonus of the comet's Rate x HeistSeconds (+PerTelescope a level above 8).
-- Bonking a thief who carries your comet sends it straight home. All GUESSES.
-- Newcomer grace: a brand-new save can't be stolen from (or marked) for this many seconds of
-- play. Shows as a shield. Stealing from someone ends your own grace early.
Config.NewcomerGrace = 600

Config.StarScope = {
	MarkSeconds = 90,
	Cooldown = 120,
	HeistSeconds = 60,
	PerTelescope = 30,
	LeaderMax = 3, -- heist bonus x (their income / yours), from 1 up to this: the leader is the juiciest target
}

-- Deep Vault (Rebirth 7 wing). Bank a comet you carry instead of placing it: banked comets can't
-- be stolen and earn into the vault (their Rate x their multiplier), offline too, for up to
-- CapHours after your last collect. A comet's multiplier starts at Start and grows GrowPerMin
-- a minute up to the level's Max. Press the vault door empty-handed to collect. All GUESSES.
Config.DeepVault = {
	Name = "Deep Vault",
	MinRebirths = 7,
	Start = 0.5,
	GrowPerMin = 0.01,
	CapHours = 8,
	-- per Deep Vault level (0 = just built)
	Levels = {
		[0] = { Slots = 3, Max = 2.0 },
		[1] = { Slots = 3, Max = 2.1 },
		[2] = { Slots = 4, Max = 2.2 },
		[3] = { Slots = 4, Max = 2.3 },
		[4] = { Slots = 5, Max = 2.4 },
		[5] = { Slots = 5, Max = 2.5 },
		[6] = { Slots = 6, Max = 2.6 },
		[7] = { Slots = 6, Max = 2.7 },
		[8] = { Slots = 7, Max = 2.8 },
		[9] = { Slots = 7, Max = 2.9 },
		[10] = { Slots = 8, Max = 3.0 },
	},
}

-- Stardust a comet earning `rate`/s, banked at time `at`, earns in the Deep Vault between
-- times a and b (its multiplier climbs linearly from Start, then holds at max)
function Config.DeepVaultEarned(rate: number, at: number, a: number, b: number, max: number): number
	if b <= a then
		return 0
	end
	local start = Config.DeepVault.Start
	local g = Config.DeepVault.GrowPerMin / 60
	local top = math.max(0, (max - start) / g) -- seconds until the multiplier reaches max
	local function area(u: number): number
		u = math.max(0, u)
		if u <= top then
			return start * u + g * u * u / 2
		end
		return start * top + g * top * top / 2 + max * (u - top)
	end
	return rate * (area(b - at) - area(a - at))
end
assert(math.abs(Config.DeepVaultEarned(1, 0, 0, 9000, 2) - 11250) < 1e-6) -- x0.5 -> x2 over 150 min
assert(math.abs(Config.DeepVaultEarned(1, 0, 9000, 9060, 2) - 120) < 1e-6) -- capped at x2

local FORGED_PREFIX = "Forged "
local forgedCache = {}

function Config.IsForged(name: string): boolean
	return string.sub(name, 1, #FORGED_PREFIX) == FORGED_PREFIX
end

function Config.GetRarity(name: string)
	if Config.IsForged(name) then
		local cached = forgedCache[name]
		if not cached then
			local base = Config.GetRarity(string.sub(name, #FORGED_PREFIX + 1))
			cached = { Name = name, Rate = base.Rate * Config.StarForge.Multiplier, Color = base.Color, Forged = true }
			forgedCache[name] = cached
		end
		return cached
	end
	for _, r in Config.Rarities do
		if r.Name == name then
			return r
		end
	end
	return Config.Rarities[1]
end

-- How many rarity tiers a player has unlocked: 6 to start, +1 per rebirth and +1 per
-- Research Lab rarity tier (research stacks on top of rebirths and is kept through them),
-- up to the top of the ladder.
function Config.UnlockedTiers(rebirths: number?, researchTiers: number?): number
	return math.min(#Config.Rarities, Config.BaseTiers + (rebirths or 0) + (researchTiers or 0))
end

function Config.RarityIndex(name: string): number
	if Config.IsForged(name) then
		name = string.sub(name, #FORGED_PREFIX + 1)
	end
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
