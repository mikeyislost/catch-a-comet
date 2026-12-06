-- PlayerData (ModuleScript in ServerScriptService)
-- Loads and saves each player's progress with DataStoreService.
-- In Studio, turn on Game Settings > Security > "Enable Studio Access to API Services"
-- or nothing will save (the game still runs).

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Config"))

local STORE_NAME = "CatchAComet_v1"
local MAX_RECEIPTS = 100
local SCHEMA_VERSION = 1 -- bump it and add MIGRATIONS[old] when the save shape changes
local LOCK_STALE = 360 -- a session lock not refreshed for this long (autosave is every 120 s) is dead
local LOCK_WAIT = 20 -- seconds to wait for another server's leave-save before taking its lock

-- MIGRATIONS[v](data) upgrades a version-v save to v + 1. None yet: Version 1 is the format
-- every save already had (Version missing = 1).
local MIGRATIONS: { [number]: (any) -> () } = {}

local store = nil
do
	local ok, err = pcall(function()
		store = DataStoreService:GetDataStore(STORE_NAME)
	end)
	if not ok then
		warn("[PlayerData] DataStore unavailable, progress will not save:", err)
	end
end

local PlayerData = {}
local profiles = {} -- [Player] = { Data = table, CanSave = boolean }

local function defaultData()
	return {
		Version = SCHEMA_VERSION,
		Stardust = 0,
		TotalEarned = 0,        -- lifetime Stardust earned (leaderboard stat, never goes down)
		Rebirths = 0,           -- each one pays Star Cores for the Rebirth Shop (Phase 4)
		-- StarCores has no default: GameServer grants back-pay for earlier rebirths when it's nil
		Perks = {},             -- [perkKey] = level (Config.Perks); kept through Rebirth
		SpeedLevel = 0,
		Pads = Config.StartPads,
		Comets = {},            -- list of rarity names, one per filled pad
		Upgrades = {},          -- [upgradeKey] = level (see Config.Upgrades)
		Built = {},             -- [stageId] = true for bought base buildings (BaseBuild; BuildVersion is set by its migration)
		Cosmetics = { Owned = {}, Equipped = {} }, -- Owned["Category.Key"] = true, Equipped[Category] = Key
		Settings = {},          -- client settings saved for the player (HighDetail, Sfx, MasterVolume, GameVolume, MusicVolume)
		Discovered = {},        -- [rarityName] = true
		Pity = 0,               -- grabs since the last Epic-or-better (per player)
		ResearchTiers = 0,      -- Research Lab tiers done; each unlocks the next rarity (Phase 4)
		Research = {},          -- [researchKey] = true (Config.Research); kept through Rebirth
		ResearchPoints = 0,     -- RP, earned per comet stored (its rarity number)
		Bounties = {},          -- { { Kind, Goal, Progress } } (Config.Bounties)
		DailyDay = 0,           -- UTC day number of the last daily reward
		DailyStreak = 0,        -- 1-7
		DeepVault = {},         -- banked comets { { R = rarity, At = os.time() } } (Config.DeepVault)
		DeepVaultPaid = 0,      -- os.time() of the last Deep Vault collect
		LastOnline = 0,
		PendingOffline = 0,
		StarterPackBought = false,
		TutorialDone = false,
		ShieldUntil = 0,        -- unix time (paid shield)
		PvP = {},               -- lifetime record: Steals, Heists, Recovered, Robbed
		GraceLeft = Config.NewcomerGrace, -- seconds of newcomer protection left (counts down while online)
		SpeedBoostUntil = 0,    -- unix time
		SpeedBoostAmount = 0,
		Receipts = {},          -- [purchaseId] = unix time, so a purchase is never granted twice
		StarTokens = 0,         -- earn-only currency (weekly set, Shower Scanner), for crates
		CratePity = {},         -- [crateKey] = opens since the last Epic+ (Config.Crates)
		Weekly = { Week = 0, Base = {}, Done = false }, -- Config.Weekly: stats at the week's start
	}
end

local function reconcile(data)
	data.Version = data.Version or 1
	while data.Version < SCHEMA_VERSION do
		MIGRATIONS[data.Version](data)
		data.Version += 1
	end
	-- Profiles saved before TotalEarned existed start from their current Stardust
	if data.TotalEarned == nil then
		data.TotalEarned = data.Stardust or 0
	end
	-- Saves from before the newcomer grace existed aren't newcomers
	if data.GraceLeft == nil then
		data.GraceLeft = 0
	end
	local template = defaultData()
	for key, value in template do
		if data[key] == nil then
			data[key] = value
		end
	end
	return data
end

local function keyFor(player: Player): string
	return "player_" .. player.UserId
end

-- The save's session lock: { Job = server JobId, At = unix time }. Another server holding a
-- fresh lock means the player's last server is still saving them.
local function lockedByOther(old): boolean
	local lock = type(old) == "table" and old.Lock
	return type(lock) == "table" and lock.Job ~= game.JobId and os.time() - (lock.At or 0) < LOCK_STALE
end

function PlayerData.Load(player: Player)
	local data = nil
	local canSave = store ~= nil
	local hasLock = false

	if store then
		local waited, failures = 0, 0
		while true do
			local locked = false
			local ok, result = pcall(function()
				return store:UpdateAsync(keyFor(player), function(old)
					locked, hasLock = false, false -- the transform can run more than once
					if lockedByOther(old) and waited < LOCK_WAIT then
						locked = true
						return nil -- leave it; their leave-save is still running
					end
					if type(old) ~= "table" then
						return nil -- new player: the first save writes it
					end
					old.Lock = { Job = game.JobId, At = os.time() }
					hasLock = true
					return old, { player.UserId }
				end)
			end)
			if ok and not locked then
				data = result
				break
			elseif ok then
				waited += 2
				task.wait(2)
			else
				failures += 1
				warn(("[PlayerData] Load attempt %d failed for %s: %s"):format(failures, player.Name, tostring(result)))
				if failures == 3 then
					-- Never overwrite real progress with a blank profile.
					canSave = false
					break
				end
				task.wait(1.5)
			end
			if not player.Parent then
				canSave = false -- left while we waited: don't take the lock from the other server
				break
			end
		end
	end

	local profile = {
		Data = reconcile(type(data) == "table" and data or defaultData()),
		CanSave = canSave,
		HasLock = canSave and hasLock,
	}
	profiles[player] = profile
	return profile
end

function PlayerData.Get(player: Player)
	return profiles[player]
end

local function pruneReceipts(data)
	local list = {}
	for id, t in data.Receipts do
		table.insert(list, { Id = id, T = t })
	end
	if #list <= MAX_RECEIPTS then
		return
	end
	table.sort(list, function(a, b)
		return a.T > b.T
	end)
	local keep = {}
	for i = 1, MAX_RECEIPTS do
		keep[list[i].Id] = list[i].T
	end
	data.Receipts = keep
end

-- Writes the save unless another server has taken the lock since (then this server's copy
-- is the older one). release = true drops the lock (the player is leaving).
function PlayerData.Save(player: Player, release: boolean?): boolean
	local profile = profiles[player]
	if not profile or not profile.CanSave or not store then
		return false
	end
	local data = profile.Data
	data.LastOnline = os.time()
	pruneReceipts(data)

	for attempt = 1, 3 do
		local stolen = false
		local ok, err = pcall(function()
			store:UpdateAsync(keyFor(player), function(old)
				stolen = false
				if lockedByOther(old) then
					stolen = true
					return nil
				end
				data.Lock = not release and { Job = game.JobId, At = os.time() } or nil
				return data, { player.UserId }
			end)
		end)
		if ok and stolen then
			warn(("[PlayerData] %s's save is locked by another server; not saving here"):format(player.Name))
			profile.CanSave = false
			return false
		elseif ok then
			return true
		end
		warn(("[PlayerData] Save attempt %d failed for %s: %s"):format(attempt, player.Name, tostring(err)))
		task.wait(1)
	end
	return false
end

function PlayerData.Release(player: Player)
	local profile = profiles[player]
	if profile and not profile.CanSave and profile.HasLock and store then
		-- saving was turned off (admin sandbox): still hand back the lock, and change nothing else
		pcall(function()
			store:UpdateAsync(keyFor(player), function(old)
				if type(old) ~= "table" or type(old.Lock) ~= "table" or old.Lock.Job ~= game.JobId then
					return nil
				end
				old.Lock = nil
				return old, { player.UserId }
			end)
		end)
	end
	PlayerData.Save(player, true)
	profiles[player] = nil
end

function PlayerData.All()
	return profiles
end

return PlayerData
