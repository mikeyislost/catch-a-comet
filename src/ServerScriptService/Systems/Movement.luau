-- Movement (ModuleScript in ServerScriptService.Systems)
-- Step 1 of the custom movement plan (vault: Movement Research): a server check of how fast each
-- character really moves. Clients own their character physics, so the server's WalkSpeed is the
-- truth and the replicated position is what we test. Log-only for now (Config.Movement.Enforce).

local Players = game:GetService("Players")

local Movement = {}

local ctx
local last = {} -- [player] = { root, pos, t }
local graceUntil = {} -- [player] = os.clock() until which flags are skipped (knockback, lifts)
local flags = {} -- [player] = count this session

-- Horizontal studs/s a character may move, given the server's WalkSpeed.
local function allowedSpeed(walkSpeed: number): number
	local m = ctx.Config.Movement
	return walkSpeed * m.SpeedMargin + m.SpeedSlack
end
Movement.AllowedSpeed = allowedSpeed

-- True when a horizontal move of `dist` studs over `dt` seconds is too fast.
local function tooFast(dist: number, dt: number, walkSpeed: number): boolean
	return dt > 0 and dist / dt > allowedSpeed(walkSpeed)
end
Movement.TooFast = tooFast

local function check(player: Player, now: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root or humanoid.Health <= 0 then
		last[player] = nil
		return
	end
	local pos = root.Position
	local prev = last[player]
	last[player] = { root = root, pos = pos, t = now }
	-- New character (respawn), or a grace window after knockback or a lift: start a fresh sample
	if not prev or prev.root ~= root or (graceUntil[player] or 0) > now then
		return
	end
	local dt = now - prev.t
	local dist = ((pos - prev.pos) * Vector3.new(1, 0, 1)).Magnitude
	if tooFast(dist, dt, humanoid.WalkSpeed) then
		flags[player] = (flags[player] or 0) + 1
		warn(
			("[Movement] %s moved %.0f studs in %.2f s (%.0f/s, allowed %.0f/s, WalkSpeed %.0f, flag #%d)"):format(
				player.Name,
				dist,
				dt,
				dist / dt,
				allowedSpeed(humanoid.WalkSpeed),
				humanoid.WalkSpeed,
				flags[player]
			)
		)
		if ctx.Config.Movement.Enforce then
			-- shortcut: enforcement is a plain rubber-band; drop the comet here too once we turn it on
			character:PivotTo(CFrame.new(prev.pos) * root.CFrame.Rotation)
			last[player] = { root = root, pos = prev.pos, t = now }
		end
	end
end

-- Skip checks for a few seconds after a server-approved fast move.
function Movement.Grace(player: Player, seconds: number)
	graceUntil[player] = math.max(graceUntil[player] or 0, os.clock() + seconds)
end

function Movement.Flags(player: Player): number
	return flags[player] or 0
end

-- Custom controller: swap the Humanoid state machine for Roblox's physics controllers. The client
-- (Controllers/Movement) then drives them; Humanoid.WalkSpeed stays the server's speed truth.
local function buildController(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not root or not humanoid or character:FindFirstChildOfClass("ControllerManager") then
		return
	end
	local cfg = ctx.Config.Movement
	local manager = Instance.new("ControllerManager")
	manager.RootPart = root
	manager.BaseMoveSpeed = humanoid.WalkSpeed
	manager.Parent = character
	local ground = Instance.new("GroundController")
	ground.AccelerationTime, ground.DecelerationTime = cfg.RunAccel, cfg.RunDecel
	ground.GroundOffset = humanoid.HipHeight + cfg.RideExtra
	ground.Parent = manager
	Instance.new("AirController").Parent = manager
	local floor = Instance.new("ControllerPartSensor")
	floor.Name, floor.SensorMode, floor.SearchDistance = "GroundSensor", Enum.SensorMode.Floor, ground.GroundOffset + 1.5
	floor.Parent = root
	manager.GroundSensor = floor
	manager.ActiveController = ground
	humanoid.EvaluateStateMachine = false
end

function Movement.Init(c)
	ctx = c
	ctx.Events.MovementGrace:Connect(Movement.Grace)
	ctx.Events.PlayerRemoving:Connect(function(player)
		last[player], graceUntil[player], flags[player] = nil, nil, nil
	end)
	ctx.AdminApi.MovementFlags = Movement.Flags

	if ctx.Config.Movement.Custom and not ctx.Config.Movement.Kinematic then
		local function watch(player: Player)
			if player.Character then
				task.spawn(buildController, player.Character)
			end
			player.CharacterAdded:Connect(function(character)
				task.spawn(buildController, character)
			end)
		end
		Players.PlayerAdded:Connect(watch)
		for _, player in Players:GetPlayers() do
			watch(player)
		end
	end

	-- Self-check of the speed rule (runs once at server start)
	assert(not tooFast(16, 1, 16), "walking at WalkSpeed must pass")
	assert(not tooFast(16 * ctx.Config.Movement.SpeedMargin, 1, 16), "lag margin must pass")
	assert(tooFast(100, 1, 16), "100 studs/s at WalkSpeed 16 must flag")
	assert(not tooFast(5, 0, 16), "zero dt must not flag")
end

function Movement.Start()
	local every = ctx.Config.Movement.CheckEvery
	while true do
		task.wait(every)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			check(player, now)
		end
	end
end

return Movement
