-- Admin (Script in ServerScriptService)
-- Admin panel v1 (Phase 4 testing tool). The server decides everything:
--   * who is an admin: AdminList (server-only UserIds), and only in Studio unless Config.AdminEnabled
--   * every command is re-validated here; client values are never trusted
--   * non-admins get no UI and every request from them is refused and logged
--   * any admin change to a player's data turns saving OFF for that player's session (sandbox),
--     so testing can never overwrite a real save. Nothing is banned or wiped.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local PlayerData = require(script.Parent:WaitForChild("PlayerData"))
local BaseBuild = require(script.Parent:WaitForChild("BaseBuild"))
local AdminApi = require(script.Parent:WaitForChild("AdminApi"))

local listModule = script.Parent:FindFirstChild("AdminList")
local okList, AdminList = pcall(function()
	return listModule and require(listModule) or {}
end)
if not okList or type(AdminList) ~= "table" then
	warn("[Admin] AdminList failed to load; nobody is an admin")
	AdminList = {}
end

local function isAdmin(player: Player): boolean
	return (RunService:IsStudio() or Config.AdminEnabled == true) and AdminList[player.UserId] == true
end

-- Log ---------------------------------------------------------------------------

local logStore = nil
pcall(function()
	logStore = DataStoreService:GetDataStore("CatchAComet_AdminLog")
end)
local LOG_KEEP = 200

local function log(admin: Player, action: string, target: Player?, detail: string?)
	local entry = {
		T = os.time(),
		Admin = admin.UserId,
		AdminName = admin.Name,
		Action = action,
		Target = target and target.UserId or nil,
		Detail = detail,
		Studio = RunService:IsStudio(),
	}
	print(("[Admin] %s -> %s%s%s"):format(admin.Name, action, target and (" @" .. target.Name) or "", detail and (" " .. detail) or ""))
	if logStore then
		task.spawn(pcall, function()
			logStore:UpdateAsync("log", function(old)
				local list = type(old) == "table" and old or {}
				table.insert(list, entry)
				while #list > LOG_KEEP do
					table.remove(list, 1)
				end
				return list
			end)
		end)
	end
end

-- Helpers -------------------------------------------------------------------------

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent
local AdminCommand = Instance.new("RemoteFunction")
AdminCommand.Name = "AdminCommand"
AdminCommand.Parent = Remotes

local function num(v: unknown, lo: number, hi: number): number?
	if type(v) ~= "number" or v ~= v then
		return nil
	end
	return math.clamp(math.floor(v), lo, hi)
end

local function targetOf(admin: Player, args): Player?
	local id = args.Target
	if id == nil then
		return admin
	end
	if type(id) ~= "number" then
		return nil
	end
	return Players:GetPlayerByUserId(id)
end

-- Turn saving off for a player whose data an admin touched (real saves stay safe)
local function sandbox(target: Player)
	local profile = PlayerData.Get(target)
	if profile and profile.CanSave then
		profile.CanSave = false
		target:SetAttribute("AdminSandbox", true)
		Notify:FireClient(target, "Admin test mode: progress from this session won't save.", "Bad")
	end
	return profile
end

local function resetRun(data)
	data.Stardust = 0
	data.SpeedLevel = 0
	data.Pads = Config.StartPads
	data.Comets = {}
	data.Upgrades = {}
	data.Built = {}
end

-- Builds stages 1..step in order (step 0 = bare slab). Rebirth is never applied.
local function jumpTo(data, step: number)
	resetRun(data)
	for i, stage in BaseBuild.Stages do
		if i > step or stage.Kind == "Rebirth" then
			break
		end
		if stage.Kind == "Build" then
			data.Built[stage.Id] = true
		elseif stage.Kind == "Pad" then
			data.Pads = math.max(data.Pads, stage.Pad)
		elseif stage.System == "Speed" then
			data.SpeedLevel = math.max(data.SpeedLevel, stage.To)
		elseif stage.Kind == "System" then
			data.Upgrades[stage.System] = math.max(data.Upgrades[stage.System] or 0, stage.To)
		end
	end
end

local function buildableSteps(): number
	local n = 0
	for _, stage in BaseBuild.Stages do
		if stage.Kind ~= "Rebirth" then
			n += 1
		end
	end
	return n
end

local function nextBuy(target: Player, data)
	local best = nil
	for _, stage in BaseBuild.ActiveStages(data, 3) do
		local cost = AdminApi.StageCost(data, stage)
		if not best or cost < best.Cost then
			best = { Name = stage.Name, Cost = cost }
		end
	end
	if not best then
		return "nothing left to buy"
	end
	local rate = AdminApi.IncomeRate(data)
	local short = math.max(0, best.Cost - data.Stardust)
	local secs = short == 0 and 0 or (rate > 0 and short / rate or math.huge)
	return ("%s: %s (have %s, +%s/s) -> %s"):format(
		best.Name,
		Config.FormatNumber(best.Cost),
		Config.FormatNumber(math.floor(data.Stardust)),
		Config.FormatNumber(rate),
		secs == 0 and "affordable now" or secs == math.huge and "no income" or ("%d s of income"):format(math.ceil(secs))
	)
end

local function serverInfo(): string
	local lines = { ("Players: %d / %d"):format(#Players:GetPlayers(), Players.MaxPlayers) }
	for i, plot in AdminApi.Map.Plots do
		local n = 0
		for _, d in plot.Model and plot.Model:GetDescendants() or {} do
			if d:IsA("BasePart") then
				n += 1
			end
		end
		local owner = nil
		for _, p in Players:GetPlayers() do
			if AdminApi.PlotOf(p) == plot then
				owner = p.Name
			end
		end
		table.insert(lines, ("Plot %d: %d parts%s"):format(i, n, owner and (" (" .. owner .. ")") or ""))
	end
	local cfg = {}
	for k, v in Config do
		if type(v) == "number" or type(v) == "boolean" then
			table.insert(cfg, k .. "=" .. tostring(v))
		end
	end
	table.sort(cfg)
	table.insert(lines, "Drops paused: " .. tostring(AdminApi.DropsPaused))
	table.insert(lines, "Config: " .. table.concat(cfg, ", "))
	return table.concat(lines, "\n")
end

-- Commands ---------------------------------------------------------------------------
-- Each returns (ok, message). `t` is the target player, `data` their profile data.

local Commands = {}

Commands.SetStardust = function(admin, t, args)
	local amount = num(args.Amount, 0, 1e15)
	if not amount then
		return false, "Amount must be a number"
	end
	sandbox(t).Data.Stardust = amount -- not "earned": the leaderboard stat is untouched
	return true, ("%s now has %s Stardust"):format(t.Name, Config.FormatNumber(amount))
end

Commands.AddStardust = function(admin, t, args)
	local amount = num(args.Amount, -1e15, 1e15)
	if not amount then
		return false, "Amount must be a number"
	end
	local data = sandbox(t).Data
	data.Stardust = math.max(0, data.Stardust + amount)
	return true, ("%s now has %s Stardust"):format(t.Name, Config.FormatNumber(data.Stardust))
end

Commands.AddResearchPoints = function(admin, t, args)
	local amount = num(args.Amount, -1e9, 1e9)
	if not amount then
		return false, "Amount must be a number"
	end
	local data = sandbox(t).Data
	data.ResearchPoints = math.max(0, (data.ResearchPoints or 0) + amount)
	return true, ("%s now has %d RP"):format(t.Name, data.ResearchPoints)
end

Commands.SetUpgrade = function(admin, t, args)
	local key = args.Key
	local data = PlayerData.Get(t).Data
	if key == "Speed" then
		local lv = num(args.Level, 0, Config.MaxSpeedLevel)
		if not lv then
			return false, "Level must be a number"
		end
		sandbox(t)
		data.SpeedLevel = lv
		return true, ("Speed = %d"):format(lv)
	end
	local def = type(key) == "string" and Config.GetUpgrade(key) or nil
	local lv = def and num(args.Level, 0, def.Max)
	if not def or not lv then
		return false, "Unknown upgrade or bad level"
	end
	sandbox(t)
	data.Upgrades[def.Key] = lv
	return true, ("%s = %d"):format(def.Name, lv)
end

Commands.SetPads = function(admin, t, args)
	local count = num(args.Count, 1, Config.MaxPads)
	if not count then
		return false, "Count must be a number"
	end
	local data = sandbox(t).Data
	data.Pads = count
	while #data.Comets > count do
		table.remove(data.Comets)
	end
	return true, ("Pads = %d"):format(count)
end

Commands.JumpToStep = function(admin, t, args)
	local max = buildableSteps()
	local step = num(args.Step, 0, max)
	if not step then
		return false, "Step must be a number"
	end
	jumpTo(sandbox(t).Data, step)
	local stage = BaseBuild.Stages[step]
	return true, ("Built steps 1-%d of %d%s"):format(step, max, stage and (" (last: " .. stage.Name .. ")") or "")
end

Commands.ForceRebirth = function(admin, t, args)
	-- skips every requirement and the cost (mikey, 2026-12-05): a test tool, not the player rule
	local data = sandbox(t).Data
	AdminApi.ForceRebirth(t)
	return true, ("%s rebirthed (now %d)"):format(t.Name, data.Rebirths or 0), true
end

Commands.ResetOwnSave = function(admin, t, args)
	if t ~= admin then
		return false, "You can only reset your own save"
	end
	if args.Confirm ~= "RESET" then
		return false, "Type RESET to confirm"
	end
	local data = sandbox(admin).Data
	resetRun(data)
	data.Rebirths = 0
	data.StarCores = 0
	data.Perks = {}
	data.Research = {}
	data.ResearchTiers = 0
	data.ResearchPoints = 0
	data.Discovered = {}
	data.TutorialDone = false
	data.Cosmetics = { Owned = {}, Equipped = {} }
	data.Stats = {}
	data.Weekly = { Week = 0, Base = {}, Done = false }
	data.StarTokens = 0
	data.CratePity = {}
	data.PendingOffline = 0 -- the real save's offline earnings would leak into the test run
	data.DeepVault = {}
	data.DeepVaultPaid = 0
	data.GraceLeft = Config.NewcomerGrace -- a fresh start is a newcomer
	return true, "Fresh start for this session. Your real save is untouched (saving is off)."
end

Commands.SpawnComet = function(admin, t, args)
	if type(args.Rarity) ~= "string" or Config.GetRarity(args.Rarity).Name ~= args.Rarity then -- GetRarity falls back to Common
		return false, "Unknown rarity"
	end
	local count = num(args.Count or 1, 1, 20) or 1
	for _ = 1, count do
		AdminApi.SpawnComet(args.Rarity)
	end
	return true, ("Spawned %d %s"):format(count, args.Rarity), true
end

Commands.Shower = function()
	AdminApi.StartShower(nil)
	return true, "Meteor shower started", true
end

Commands.HotZone = function()
	task.spawn(AdminApi.StartHotZone)
	return true, "Hot zone started", true
end

Commands.PauseDrops = function(admin, t, args)
	AdminApi.DropsPaused = args.On == true
	return true, AdminApi.DropsPaused and "Single drops paused" or "Single drops running", true
end

Commands.DropInterval = function(admin, t, args)
	local s = num(args.Seconds, 1, 120)
	if not s then
		return false, "Seconds must be a number"
	end
	Config.DropInterval = s -- this server only, until it restarts
	return true, ("Drop interval = %d s (this server)"):format(s), true
end

Commands.Shield = function(admin, t, args)
	AdminApi.SetShield(t, args.On == true)
	return true, ("%s shield %s"):format(t.Name, args.On == true and "ON for 1 h" or "OFF"), true
end

Commands.IncomeMult = function(admin, t, args)
	if type(args.Mult) ~= "number" or args.Mult ~= args.Mult then
		return false, "Mult must be a number"
	end
	local mult = math.clamp(args.Mult, 0, 1000)
	local data = sandbox(t).Data
	AdminApi.IncomeMult[data] = mult ~= 1 and mult or nil
	return true, ("%s income x%g"):format(t.Name, mult)
end

Commands.Teleport = function(admin, t, args)
	local root = admin.Character and admin.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false, "No character"
	end
	if args.Where == "Crater" then
		root.CFrame = CFrame.new(0, 6, 24)
	elseif args.Where == "Base" then
		local plot = AdminApi.PlotOf(t)
		if not plot then
			return false, t.Name .. " has no base"
		end
		root.CFrame = CFrame.new(plot.Deposit.Position + Vector3.new(0, 5, 0))
	else
		return false, "Where = Crater or Base"
	end
	return true, "Teleported", true
end

Commands.Timers = function(admin, t)
	return true, nextBuy(t, PlayerData.Get(t).Data), true
end

-- Test bot step: buy the cheapest next buy if affordable. Reply "name|cost|bought".
Commands.BuyNext = function(admin, t)
	sandbox(t)
	local name, cost, bought = AdminApi.BuyNext(t)
	if not name then
		return true, "none", true
	end
	return true, ("%s|%d|%s"):format(name, cost, tostring(bought)), true
end

Commands.PacingStart = function(admin, t)
	AdminApi.Pacing[t] = {}
	return true, ("Measuring %s's purchases. Play, then press Stop."):format(t.Name), true
end

Commands.PacingStop = function(admin, t)
	local list = AdminApi.Pacing[t]
	AdminApi.Pacing[t] = nil
	if not list or #list == 0 then
		return true, "No purchases recorded", true
	end
	local lines, waits = {}, {}
	for i, e in list do
		local wait = i > 1 and e.T - list[i - 1].T or 0
		table.insert(waits, wait)
		table.insert(lines, ("%d. %s  %s  +%d s"):format(i, e.Action, Config.FormatNumber(e.Cost), math.floor(wait)))
	end
	table.sort(waits)
	table.insert(lines, 1, ("%d purchases, median wait %d s, longest %d s"):format(#list, math.floor(waits[math.ceil(#waits / 2)]), math.floor(waits[#waits])))
	return true, table.concat(lines, "\n"), true
end

Commands.Info = function(admin, t)
	return true, serverInfo() .. "\n\n" .. t.Name .. ": " .. nextBuy(t, PlayerData.Get(t).Data), true
end

Commands.Cosmetic = function(admin, t, args)
	if t ~= admin then
		return false, "Cosmetics are self only"
	end
	local cat, key = args.Category, args.Key
	if type(cat) ~= "string" or type(key) ~= "string" or not Config.GetCosmetic(cat, key) then
		return false, "Unknown cosmetic"
	end
	local data = sandbox(admin).Data
	data.Cosmetics.Owned[cat .. "." .. key] = true
	AdminApi.EquipCosmetic(admin, data, cat, key)
	return true, ("Unlocked and equipped %s.%s"):format(cat, key)
end

-- Sets a play counter (data.Stats) so earned cosmetics and titles can be tested
Commands.SetStat = function(admin, t, args)
	local value = num(args.Value, 0, 1e6)
	if type(args.Stat) ~= "string" or not value then
		return false, "Stat must be a name and Value a number"
	end
	local data = sandbox(t).Data
	data.Stats = data.Stats or {}
	data.Stats[args.Stat] = value
	return true, ("%s.%s = %d"):format(t.Name, args.Stat, value)
end

Commands.SetTokens = function(admin, t, args)
	local value = num(args.Value, 0, 1e6)
	if not value then
		return false, "Value must be a number"
	end
	sandbox(t).Data.StarTokens = value
	return true, ("%s has %d Star Tokens"):format(t.Name, value)
end

-- Entry point ----------------------------------------------------------------------

local lastRefused = {}

AdminCommand.OnServerInvoke = function(admin: Player, cmd: unknown, args: unknown)
	if not isAdmin(admin) then
		if (lastRefused[admin] or 0) < os.clock() - 5 then -- don't let a spammer flood the log
			lastRefused[admin] = os.clock()
			warn(("[Admin] REFUSED %s (%d): %s"):format(admin.Name, admin.UserId, tostring(cmd)))
			log(admin, "REFUSED " .. tostring(cmd):sub(1, 40), nil, nil)
		end
		return false, "Not allowed"
	end
	if type(cmd) ~= "string" or not Commands[cmd] then
		return false, "Unknown command"
	end
	args = type(args) == "table" and args or {}
	local target = targetOf(admin, args)
	if not target or not PlayerData.Get(target) then
		return false, "Target player not found"
	end
	local ok, success, message, noRefresh = pcall(Commands[cmd], admin, target, args)
	if not ok then
		warn("[Admin] " .. cmd .. " failed: " .. tostring(success))
		return false, "Error: " .. tostring(success)
	end
	if success and not noRefresh then
		AdminApi.Refresh(target)
	end
	log(admin, cmd, target, HttpService:JSONEncode(args):sub(1, 200))
	return success, message
end

local function markAdmin(player: Player)
	player:SetAttribute("IsAdmin", isAdmin(player) or nil)
end
Players.PlayerAdded:Connect(markAdmin)
for _, p in Players:GetPlayers() do
	markAdmin(p)
end
Players.PlayerRemoving:Connect(function(p)
	lastRefused[p] = nil
	AdminApi.Pacing[p] = nil
end)
