-- Kinematic (ModuleScript in StarterPlayerScripts.Controllers)
-- Route 2 of Movement Research: our own character mover. Roblox's physics does not move or collide
-- the character; we sweep a box with Workspace:Blockcast (collide and slide, step up, ground snap)
-- at a fixed 60 Hz and write the result to the root part. Humanoid stays for looks, health and
-- the Animator. Thumbstick and keys come through Humanoid.MoveDirection. Off unless
-- Config.Movement.Kinematic is true.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kinematic = {}

local player = Players.LocalPlayer
local cfg, kin
local knockedUntil = 0
local pendingKnock: Vector3? = nil

local STEP_DT = 1 / 60
-- classic R15 animations (run, idle, jump, fall)
local ANIMS = { Idle = "rbxassetid://507766666", Jump = "rbxassetid://507765000", Fall = "rbxassetid://507767968", -- Back/StrafeL/StrafeR: generated placeholder clips (Eli redoes later)
	Fidget = "rbxassetid://116932071799310", Back = "rbxassetid://93695669723318", StrafeL = "rbxassetid://86922191314931", StrafeR = "rbxassetid://140419466678198" }

-- our own walk, jog and sprint are posed in code (GaitClips), so any speed gets its own stride and cadence
local gaits = require(ReplicatedStorage:WaitForChild("GaitClips"))
local stepLevel = require(ReplicatedStorage:WaitForChild("SoundLevels")).Footstep
-- Limit pose reach to what the rig can draw. Running cadence absorbs the rest of the speed change.
local STRIDE_MIN, STRIDE_MAX = 0.6, 1.2
local WALK_CADENCE_MIN, WALK_CADENCE_MAX = 0.65, 1.5
local GAIT_JOINTS = { LowerTorso = "Root", UpperTorso = "Waist", Head = "Neck" }
for _, side in { "Left", "Right" } do
	GAIT_JOINTS[side .. "UpperLeg"], GAIT_JOINTS[side .. "LowerLeg"], GAIT_JOINTS[side .. "Foot"] = side .. "Hip", side .. "Knee", side .. "Ankle"
	GAIT_JOINTS[side .. "UpperArm"], GAIT_JOINTS[side .. "LowerArm"], GAIT_JOINTS[side .. "Hand"] = side .. "Shoulder", side .. "Elbow", side .. "Wrist"
end
-- the strafe and backpedal clips' own ground speed (studs/s): playback speed = move speed / NAT
local NAT = { Back = 12.7, StrafeL = 14, StrafeR = 14 }

-- critically damped spring (Holden, "Spring-It-On"): smooth, no bounce, same at any frame rate
local function spring(x: number, v: number, goal: number, halflife: number, dt: number): (number, number)
	local y = 2 * math.log(2) / halflife
	local j0 = x - goal
	local j1 = v + j0 * y
	local e = math.exp(-y * dt)
	return e * (j0 + j1 * dt) + goal, e * (v - y * dt * j1)
end

-- walk, jog and sprint speeds for a character whose top speed is WalkSpeed
local function paces(top: number): (number, number, number)
	return math.min(kin.WalkPace, top * 0.5),
		math.max(top * kin.JogShare, math.min(top, kin.JogMin)),
		math.max(top * kin.SprintShare, math.min(top, kin.SprintMin))
end

local function drive(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart
	humanoid.EvaluateStateMachine = false
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false -- our own collision now
		end
	end
	local footOffset = humanoid.HipHeight + root.Size.Y / 2
	local w, h, skin, step = kin.Width, kin.Height, kin.Skin, kin.StepHeight

	-- animations: the stock Animate script listens to Humanoid states, which are off now
	local animate = character:FindFirstChild("Animate")
	if animate and animate:IsA("LocalScript") then
		animate.Enabled = false
	end
	local animator = humanoid:WaitForChild("Animator") :: Animator
	for _, track in animator:GetPlayingAnimationTracks() do
		track:Stop(0)
	end
	local tracks = {}
	for name, id in ANIMS do
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if ok then
			track.Priority = name == "Fidget" and Enum.AnimationPriority.Action
				or name == "Idle" and Enum.AnimationPriority.Core -- stays under the gaits
				or Enum.AnimationPriority.Movement
			track.Looped = name ~= "Jump" and name ~= "Fidget"
			tracks[name] = track
		end
	end
	local function joint(partName: string, jointName: string): any
		local part = character:FindFirstChild(partName)
		local m = part and part:FindFirstChild(jointName)
		-- the live character drives its limbs through AnimationConstraints (older rigs: Motor6D); both have Transform
		return m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) and m or nil
	end
	local lockedNow = false
	local walking = false
	local moveGait = "Jog" -- the gait being asked for; kept while slowing down
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local hopKind, hopT = nil, 0 -- shift lock sidehop ("L"/"R") or backflip ("B") in progress
	local lean, turnRate, idleT = 0, 0, 0
	local lagSpeed, leanF, leanFV = 0, 0, 0 -- speed a moment ago (so speeding up and braking show) and the forward lean
	-- procedural layer: how far the wanted direction is from the body, and how hard the knees are giving
	local turnAhead, headTurn, headTurnV, chestTurn, chestTurnV = 0, 0, 0, 0, 0
	local squash, squashV, landHalf = 0, 0, 0.12
	local twist, twistGoal = 0, 0 -- shift lock: the body angles into forward diagonals (radians, drawn only)
	local current
	local function play(name: string, speed: number?)
		local track = tracks[name]
		if not track then
			return
		end
		if current ~= name then
			if current and tracks[current] then
				tracks[current]:Stop(0.15)
			end
			track:Play(0.15)
			current = name
		end
		track:AdjustSpeed(speed or 1)
	end

	-- locomotion fades by weight: one gait normally; while locked on, Jog, Back, StrafeL and StrafeR
	-- mix by the move angle, so a diagonal is a blend of the two nearest. Walk, jog and sprint share one
	-- cycle phase (0 = left foot down), so a gait change keeps the same foot forward.
	local MAXSPEED = 2.4
	local blend = { Walk = 0, Jog = 0, Sprint = 0, Back = 0, StrafeL = 0, StrafeR = 0 }
	local stride = { Walk = 1, Jog = 1, Sprint = 1 }
	local phase = 0
	local runningCadence = 1
	local function setBlend(target: { [string]: number }?, hs: number, dt: number)
		local k = 1 - math.exp(-dt * 14)
		local rate, total = 0, 0
		local runCadence, runWeight = 0, 0
		for name, w in blend do
			w += ((target and target[name] or 0) - w) * k
			blend[name] = w
			local track = tracks[name]
			if stride[name] then
				if w > 0.02 then
					local s = math.clamp(math.sqrt(hs / gaits.Speed(name, 1)), STRIDE_MIN, STRIDE_MAX)
					stride[name] = s
					local cadence = hs / gaits.Speed(name, s)
					if name == "Walk" then
						cadence = math.clamp(cadence, WALK_CADENCE_MIN, WALK_CADENCE_MAX)
					else
						runCadence += w * cadence
						runWeight += w
					end
					rate += w * cadence / gaits.Gaits[name].period
					total += w
				end
			elseif track then
				if w > 0.02 then
					if not track.IsPlaying then
						track:Play(0.1, w)
					end
					track:AdjustWeight(w, 0)
					track:AdjustSpeed(math.clamp(hs / NAT[name], 0.5, MAXSPEED))
				elseif track.IsPlaying then
					track:Stop(0.1)
				end
			end
		end
		runningCadence = if runWeight > 0 then runCadence / runWeight else 1
		if total > 0 then
			phase = (phase + dt * rate / total) % 1
		else
			phase = 0
		end
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	-- Blockcast and Raycast never see a part the shape starts inside, so a body that sinks even a
	-- little into a wall stops colliding with it. A probe checks the body's core every step.
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	local probe = Instance.new("Part")
	probe.Name = "KinematicProbe"
	probe.Anchored, probe.CanCollide, probe.CanTouch, probe.CanQuery = true, false, false, false
	probe.Transparency, probe.CastShadow = 1, false
	probe.Size = Vector3.new(w * 0.7, h - step - 0.4, w * 0.7)
	probe.Parent = workspace.CurrentCamera
	local function refreshFilter()
		local list = {}
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(list, p.Character) -- players walk through each other
			end
		end
		params.FilterDescendantsInstances = list
		table.insert(list, probe)
		overlap.FilterDescendantsInstances = list
	end
	refreshFilter()

	local feet = root.Position - Vector3.new(0, footOffset, 0)
	local vel = Vector3.zero
	local grounded, coyote, buffer = false, 0, 0
	local face = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	face = face.Magnitude > 0 and face.Unit or Vector3.new(0, 0, -1)
	local jumpHeld, cut = false, false
	-- ledge grab: hanging on a ledge, or pulling up onto it (climbT is the time into the pull)
	local hanging, climbT, grabCool = false, nil, 0
	local grabAge = 0
	local jumpPoseAge: number? = nil
	local jumpLead, jumpRun = "Left", 0
	local launchPush = Vector3.zero
	local hangNormal, hangTop, hangPoint = Vector3.zero, 0, Vector3.zero
	local hangContacts: { [string]: RaycastResult } = {}
	local function findLedgeContacts(wall: RaycastResult, top: RaycastResult, inward: Vector3)
		local edge = Vector3.new(wall.Position.X, top.Position.Y, wall.Position.Z)
		local right = inward:Cross(Vector3.yAxis)
		local torso = character:FindFirstChild("UpperTorso")
		local spread = if torso and torso:IsA("BasePart") then math.clamp(torso.Size.X * 0.68, 0.88, 1.3) else 1.0
		table.clear(hangContacts)
		for _, side in { "Left", "Right" } do
			local sign = if side == "Left" then -1 else 1
			for _, width in { spread, spread * 0.84, spread * 0.66, spread * 0.52 } do
				for _, inset in { 0.24, 0.42, 0.60 } do
					local above = edge + right * (sign * width) + inward * inset + Vector3.yAxis
					-- The lip may be capped by a separate piece higher than the center probe.
					local contact = workspace:Raycast(above, -Vector3.yAxis * 2, params)
					if contact and contact.Normal.Y > 0.65 and math.abs(contact.Position.Y - edge.Y) < 0.7 then
						hangContacts[side] = contact
						break
					end
				end
				if hangContacts[side] then break end
			end
		end
	end
	local climbFrom, climbTo = Vector3.zero, Vector3.zero
	local acc, lastFilter = 0, os.clock()
	local shown = Vector3.zero
	local prevFeet, prevFace, smoothY = feet, face, feet.Y -- render interpolation between fixed steps

	local function cast(origin: Vector3, size: Vector3, dir: Vector3)
		return workspace:Blockcast(CFrame.new(origin), size, dir, params)
	end
	-- Casts are narrower than the body and sideways hits stop that much short: a cast box that touches
	-- a part when it starts ignores it, so it needs room. Every cast must use this same width.
	local pad = 0.1
	local cw = w - pad * 2

	-- true when the middle of the body (above step height) is inside something solid
	local function inside(at: Vector3): boolean
		probe.CFrame = CFrame.new(at + Vector3.new(0, step + (h - step) / 2, 0))
		return #workspace:GetPartsInPart(probe, overlap) > 0
	end
	-- the flat direction that leads off whatever the body overlaps at bad
	local function awayFrom(bad: Vector3, from: Vector3): Vector3?
		inside(bad)
		local part = workspace:GetPartsInPart(probe, overlap)[1]
		if not part then
			return nil
		end
		local mid = from + Vector3.new(0, step + (h - step) / 2, 0)
		local at, half = part.CFrame:PointToObjectSpace(mid), part.Size / 2
		local near = part.CFrame:PointToWorldSpace(at:Max(-half):Min(half))
		local out = (mid - near) * Vector3.new(1, 0, 1)
		if out.Magnitude < 0.05 then
			out = (mid - part.Position) * Vector3.new(1, 0, 1)
		end
		return if out.Magnitude > 0.01 then out.Unit else nil
	end
	local lastSafe: Vector3? = nil
	local stuckSteps = 0
	local wedge = 0 -- steps spent unable to slide off a steep face

	-- horizontal collide and slide with the body box lifted by lift (the step height on the ground;
	-- nothing in the air, or a jump drifts the feet into a block and then falls into it)
	local function slide(from: Vector3, delta: Vector3, lift: number): Vector3
		local pos, remaining = from, delta
		for _ = 1, 3 do
			local len = remaining.Magnitude
			if len < 1e-4 then
				break
			end
			local hit = cast(pos + Vector3.new(0, lift + (h - lift) / 2, 0), Vector3.new(cw, h - lift, cw), remaining)
			if not hit then
				pos += remaining
				break
			end
			local dir = remaining / len
			-- gap measured from the surface: a glancing hit would otherwise leave none at all
			local move = math.max(hit.Distance - pad / math.max(-dir:Dot(hit.Normal), 0.2), 0)
			pos += dir * move
			local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			if n.Magnitude < 1e-3 then
				break
			end
			n = n.Unit
			local left = remaining - dir * move
			remaining = left - n * left:Dot(n)
		end
		return pos
	end

	local flat = Vector3.new(cw, 0.2, cw)
	local function simulate(dt: number)
		local carry = player:GetAttribute("Carrying") == true
		local knocked = os.clock() < knockedUntil
		if pendingKnock then
			vel, grounded, pendingKnock = pendingKnock, false, nil
		end
		grabCool = math.max(grabCool - dt, 0)
		if climbT then
			climbT += dt
			local a = math.min(climbT / kin.ClimbTime, 1)
			local sm = a * a * (3 - 2 * a)
			feet = climbFrom:Lerp(climbTo, sm)
			vel = Vector3.zero
			if a >= 1 then
				climbT, grounded, coyote = nil, true, kin.Coyote
				-- a tilted top can stand higher than where the grab measured it
				local hit = cast(feet + Vector3.new(0, step + 0.1, 0), flat, Vector3.new(0, -(step + kin.SnapDown), 0))
				if hit then
					feet = Vector3.new(feet.X, feet.Y + step - hit.Distance + skin, feet.Z)
				end
			end
			return
		end
		if hanging then
			vel = Vector3.zero
			local move = humanoid.MoveDirection
			if buffer > 0 then
				-- jump while hanging pulls you up and over the ledge
				buffer, hanging = 0, false
				climbFrom = feet
				climbTo = Vector3.new(hangPoint.X, hangTop + 0.1, hangPoint.Z) + (-hangNormal) * (w / 2 + kin.LedgeOver)
				climbT = 0
			elseif move.Magnitude > 0.1 and move:Dot(hangNormal) > 0.4 then
				-- walk away from the wall to let go
				hanging = false
				grabCool = kin.GrabCooldown
			end
			return
		end
		-- horizontal velocity toward the wanted velocity
		local dir = knocked and Vector3.zero or humanoid.MoveDirection
		local speed = humanoid.WalkSpeed
		-- shift lock only moves the camera: the body turns where you steer. Targeting (later) sets
		-- lockDir to the target, which brings back strafing, backing up, sidehop and backflip.
		local lockDir: Vector3? = nil
		lockedNow = lockDir ~= nil
		-- three gaits: jog by default, hold Shift (or L3) to sprint, C toggles walk (a light stick walks too)
		local sprinting = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL3)
			or (touchOnly and dir.Magnitude > 0.95)
		local walkPace, jogPace, sprintPace = paces(speed)
		local pace = walking and walkPace or sprinting and sprintPace or jogPace
		if dir.Magnitude > 0.05 then
			moveGait = (walking or dir.Magnitude < 0.5) and "Walk" or sprinting and "Sprint" or "Jog"
		end
		local want = dir * pace
		if lockDir and dir.Magnitude > 0.05 then
			-- locked on: sidestepping and backing up are slower than running forward
			local right = Vector3.new(-lockDir.Z, 0, lockDir.X)
			local f, r = dir:Dot(lockDir), dir:Dot(right)
			want = (lockDir * f * (f >= 0 and 1 or kin.BackSpeed) + right * r * kin.StrafeSpeed) * pace
		end
		local hv = Vector3.new(vel.X, 0, vel.Z)
		if grounded then
			launchPush = Vector3.zero
		elseif jumpPoseAge and not knocked and not hopKind then
			launchPush *= math.exp(-dt * 3.6)
			if dir.Magnitude < 0.05 then
				want = hv -- no braking force in the air when the input is released
			elseif launchPush.Magnitude > 0.01 then
				want += launchPush * math.max(dir:Dot(launchPush.Unit), 0)
			end
		end
		local time
		if grounded and not knocked then
			if want.Magnitude > 0.1 then
				time = carry and cfg.CarryAccel or cfg.RunAccel
			else
				time = carry and cfg.CarryDecel or cfg.RunDecel
			end
		else
			time = knocked and 1.2 or (hopKind and 1.5 or kin.AirAccel)
		end
		local diff = want - hv
		local maxChange = speed * dt / math.max(time, 0.001)
		hv = diff.Magnitude <= maxChange and want or hv + diff.Unit * maxChange
		vel = Vector3.new(hv.X, vel.Y, hv.Z)
		local oldFace = face
		if lockDir then
			-- locked on: face the target, strafing included
			face = face:Lerp(lockDir, 1 - math.exp(-dt * kin.Turn * 2))
			face = face.Magnitude > 0.01 and face.Unit or lockDir
		elseif dir.Magnitude > 0.05 then
			local d = (dir * Vector3.new(1, 0, 1)).Unit
			-- turn by angle: blending the vectors stalls when you steer straight back
			local a = math.atan2(face:Cross(d).Y, face:Dot(d))
			face = CFrame.Angles(0, a * (1 - math.exp(-dt * kin.Turn)), 0):VectorToWorldSpace(face).Unit
		end
		turnRate = oldFace:Cross(face).Y / math.max(dt, 1e-3) -- rad/s, left turn positive

		-- jump (coyote time and buffer); releasing early cuts the rise
		buffer = math.max(buffer - dt, 0)
		if not grounded then
			coyote = math.max(coyote - dt, 0)
		end
		if buffer > 0 and (grounded or coyote > 0) and not knocked then
			local kind, right = nil, lockDir and Vector3.new(-lockDir.Z, 0, lockDir.X)
			if lockDir and right and dir.Magnitude > 0.3 then
				-- locked on: jumping sideways is a sidehop, jumping backwards a backflip
				local f, r = dir:Dot(lockDir), dir:Dot(right)
				if f < -0.6 and math.abs(r) < 0.6 then
					kind = "B"
				elseif math.abs(r) > 0.6 and math.abs(r) >= math.abs(f) then
					kind = r > 0 and "R" or "L"
				end
			end
			if kind and right and lockDir then
				local d = kind == "B" and -lockDir or right * (kind == "R" and 1 or -1)
				local up = cfg.JumpVelocity * (kind == "B" and kin.FlipUp or kin.HopUp)
				vel = d * (kind == "B" and kin.FlipSpeed or kin.HopSpeed) + Vector3.new(0, up, 0)
				hopKind, hopT = kind, 0
			else
				local takeoffSpeed = hv.Magnitude
				jumpRun = math.clamp((takeoffSpeed - walkPace) / math.max(jogPace - walkPace, 1), 0, 1)
				launchPush = Vector3.zero
				if not carry and moveGait ~= "Walk" and takeoffSpeed > walkPace + 2
					and dir:Dot(hv.Unit) > 0.5 then
					launchPush = hv.Unit * math.min(takeoffSpeed * 0.15, 4) * jumpRun
				end
				vel = hv + launchPush + Vector3.yAxis * cfg.JumpVelocity
				jumpPoseAge, jumpLead = 0, if phase < 0.5 then "Right" else "Left"
			end
			grounded, coyote, buffer, cut = false, 0, 0, false
		end
		if not jumpHeld and vel.Y > 0 and not cut and not grounded then
			vel = Vector3.new(vel.X, vel.Y * kin.JumpCut, vel.Z)
			cut = true
		end
		if not grounded then
			local g = vel.Y > 0 and kin.Gravity or kin.FallGravity
			vel = Vector3.new(vel.X, math.max(vel.Y - g * dt, -kin.MaxFall), vel.Z)
		end

		-- airborne near a ledge: grab it when its top is in reach
		if not grounded and vel.Y < 1 and grabCool <= 0 then
			local moveDir = Vector3.new(vel.X, 0, vel.Z)
			local dirF = moveDir.Magnitude > 0.5 and moveDir.Unit or face
			local wall = workspace:Blockcast(CFrame.new(feet + Vector3.new(0, 2.4, 0)), Vector3.new(w * 0.8, 0.5, w * 0.8), dirF * (w / 2 + kin.LedgeReach), params)
			if wall and math.abs(wall.Normal.Y) < 0.35 then
				local n = Vector3.new(wall.Normal.X, 0, wall.Normal.Z)
				if n.Magnitude > 0.5 then
					n = n.Unit
					local wp = wall.Position
					local top = workspace:Raycast(Vector3.new(wp.X, feet.Y + kin.LedgeMax + 2, wp.Z) - n * 0.4, Vector3.new(0, -(kin.LedgeMax + 3), 0), params)
					if top and top.Normal.Y > 0.7 then
						local rel = top.Position.Y - feet.Y
						local hx = wp + n * (w / 2 + 0.02)
						local hangAt = Vector3.new(hx.X, top.Position.Y - kin.HangDrop, hx.Z)
						local overAt = Vector3.new(wp.X, top.Position.Y + 0.1, wp.Z) + (-n) * (w / 2 + kin.LedgeOver)
						-- only grab where the hang and the pull-up spot are both clear
						if rel >= kin.LedgeMin and rel <= kin.LedgeMax and not inside(hangAt) and not inside(overAt) then
							hanging, hangNormal, hangTop, hangPoint = true, n, top.Position.Y, wp
							face, grabAge = -n, 0
							findLedgeContacts(wall, top, face)
							feet = hangAt
							vel = Vector3.zero
							grounded, cut = false, false
						end
					end
				end
			end
		end
		if hanging then
			return
		end
		local from, delta = feet, Vector3.new(vel.X, 0, vel.Z) * dt
		feet = slide(from, delta, if grounded then step else 0)

		-- vertical
		local landed, fall = false, -vel.Y
		if grounded and vel.Y <= 0 then
			-- walk up steps and stay glued to the ground in one cast down from step height
			local hit = cast(feet + Vector3.new(0, step + 0.1, 0), flat, Vector3.new(0, -(step + kin.SnapDown), 0))
			if hit and hit.Normal.Y < kin.MinGroundY and hit.Distance < step - 0.05 then
				-- too steep to step onto: it is a wall, so collide with the whole body
				feet = slide(from, delta, 0)
				hit = cast(feet + Vector3.new(0, step + 0.1, 0), flat, Vector3.new(0, -(step + kin.SnapDown), 0))
			end
			if hit and hit.Normal.Y >= kin.MinGroundY then
				feet = Vector3.new(feet.X, feet.Y + step - hit.Distance + skin, feet.Z)
				vel = Vector3.new(vel.X, 0, vel.Z)
				landed, wedge = true, 0
			elseif wedge > 6 and (feet - from).Magnitude < 0.05 then
				landed = true -- still wedged and not walking out
			end
		else
			local dy = vel.Y * dt
			if dy < 0 then
				local hit = cast(feet + Vector3.new(0, 0.1, 0), flat, Vector3.new(0, dy, 0))
				if hit then
					local drop = math.max(hit.Distance - skin / math.max(math.abs(hit.Normal.Y), 0.2), 0)
					feet -= Vector3.new(0, drop, 0)
					local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
					if hit.Normal.Y >= kin.MinGroundY or n.Magnitude < 0.05 then
						landed, wedge = hit.Normal.Y >= kin.MinGroundY, 0
						vel = Vector3.new(vel.X, 0, vel.Z)
					else
						-- too steep to stand on: slide down and away, keeping the fall speed
						local rest, top = -dy - drop, feet.Y
						feet = slide(feet, n.Unit * (rest * math.max(hit.Normal.Y, 0) / n.Magnitude + 0.05), 0)
						local under = cast(feet + Vector3.new(0, 0.1, 0), flat, Vector3.new(0, -rest, 0))
						feet -= Vector3.new(0, under and math.max(under.Distance - skin / math.max(math.abs(under.Normal.Y), 0.2), 0) or rest, 0)
						-- wedged between steep faces: nowhere left to fall, so let the player stand and jump out
						wedge = if drop + top - feet.Y < 0.02 then wedge + 1 else 0
						if wedge > 6 then
							landed, vel = true, Vector3.new(vel.X, 0, vel.Z)
						end
					end
				else
					feet += Vector3.new(0, dy, 0)
					wedge = 0
				end
			elseif dy > 0 then
				local hit = cast(feet + Vector3.new(0, h - 0.1, 0), flat, Vector3.new(0, dy, 0))
				if hit then
					feet += Vector3.new(0, math.max(hit.Distance - skin / math.max(math.abs(hit.Normal.Y), 0.2), 0), 0)
					vel = Vector3.new(vel.X, 0, vel.Z)
				else
					feet += Vector3.new(0, dy, 0)
				end
			end
		end
		if landed then
			if not grounded and fall > 20 then
				-- knees give with the fall speed; moving off recovers faster than standing
				landHalf = Vector3.new(vel.X, 0, vel.Z).Magnitude > 3 and 0.07 or 0.12
				squashV += math.clamp(fall / 100, 0, 1) * (2 * math.log(2) / landHalf) * math.exp(1)
			end
			grounded, coyote = true, kin.Coyote
		elseif grounded then
			grounded, coyote = false, kin.Coyote -- walked off a ledge
		end
	end

	-- joints only take what is written before the physics step, so the frame is moved and posed here,
	-- and Heartbeat puts the root back where it was posed (physics nudges it in between)
	local posture -- set below
	local drawCF = root.CFrame
	local beat = RunService.PreSimulation:Connect(function(dt)
		if not character.Parent or humanoid.Health <= 0 then
			return
		end
		if os.clock() - lastFilter > 0.5 then
			lastFilter = os.clock()
			refreshFilter()
		end
		acc = math.min(acc + dt, STEP_DT * 4)
		local before, steps = feet, 0
		while acc >= STEP_DT do
			acc -= STEP_DT
			prevFeet, prevFace = feet, face
			simulate(STEP_DT)
			if not hanging and not climbT then
				if not inside(feet) then
					lastSafe, stuckSteps = feet, 0
				elseif lastSafe and not inside(lastSafe) then
					-- sank into something: go back to the last clear spot instead of passing through
					stuckSteps += 1
					local bad = feet
					feet, vel, grounded = lastSafe, Vector3.zero, false
					-- held in the air against something: ease sideways off it until the fall is clear
					local out = stuckSteps > 3 and awayFrom(bad, feet)
					if out and not inside(feet + out * 0.15) then
						feet += out * 0.15
						lastSafe = feet
					end
					if stuckSteps > 30 then
						coyote = kin.Coyote -- wedged in mid-air: allow a jump out
					end
				end
			end
			steps += 1
		end
		if steps > 0 then
			-- velocity from what we really moved: pushing into a wall must not shove the root through it
			local moved = (feet - before) / (steps * STEP_DT)
			shown = Vector3.new(moved.X, vel.Y, moved.Z) -- a step-up pop must not become upward speed
		end
		-- draw between the last two 60 Hz states so high refresh rates stay smooth
		local alpha = acc / STEP_DT
		local drawFeet = (feet - prevFeet).Magnitude > 6 and feet or prevFeet:Lerp(feet, alpha)
		local drawFace = prevFace:Lerp(face, alpha)
		if drawFace.Magnitude < 0.01 then
			drawFace = face
		end
		-- stepping up a ledge moves the feet at once; ease the drawn height so the body does not pop
		local dy = drawFeet.Y - smoothY
		if grounded and math.abs(dy) < 1.5 then
			smoothY += dy * (1 - math.exp(-dt * 30))
		else
			smoothY = drawFeet.Y
		end
		drawFace = CFrame.Angles(0, -twist, 0):VectorToWorldSpace(drawFace)
		local at = Vector3.new(drawFeet.X, smoothY + footOffset, drawFeet.Z)
		-- body tilt: roll into turns, lean with speed and acceleration, hop roll and backflip spin
		local flatSpeed = (vel * Vector3.new(1, 0, 1)).Magnitude
		local frac = math.clamp(flatSpeed / 30, 0, 1)
		local rollGoal = lockedNow and 0 or math.clamp(turnRate * kin.LeanTurn, -kin.LeanMax, kin.LeanMax) * frac
		lean += (rollGoal - lean) * (1 - math.exp(-dt * 12))
		lagSpeed += (flatSpeed - lagSpeed) * (1 - math.exp(-dt * 7))
		local push = math.clamp((flatSpeed - lagSpeed) * kin.LeanAccel, -kin.LeanAccelMax, kin.LeanAccelMax)
		leanF, leanFV = spring(leanF, leanFV, -kin.LeanFwd * frac - push, 0.1, dt)
		local pitch, roll = leanF, lean
		if hopKind then
			hopT += dt
			if grounded and hopT > 0.15 then
				hopKind = nil
			elseif hopKind == "B" then
				local a = math.min(hopT / kin.FlipTime, 1)
				pitch += math.pi * 2 * a * a * (3 - 2 * a)
			else
				roll += (hopKind == "R" and -1 or 1) * 0.3 * math.sin(math.pi * math.min(hopT / kin.HopTime, 1))
			end
		end
		drawCF = CFrame.lookAt(at, at + drawFace) * CFrame.Angles(pitch, 0, roll)
		root.CFrame = drawCF
		root.AssemblyLinearVelocity = shown
		root.AssemblyAngularVelocity = Vector3.zero
		local hs = (vel * Vector3.new(1, 0, 1)).Magnitude
		twistGoal = 0
		-- the head and chest turn to where you are steering before the body gets there
		local steer = humanoid.MoveDirection
		turnAhead = 0
		if not (lockedNow or hopKind or hanging or climbT) and steer.Magnitude > 0.05 then
			turnAhead = math.clamp(math.atan2(face:Cross(steer).Y, face:Dot(steer)), -0.87, 0.87)
		end
		local fidget = tracks.Fidget
		if hs > 1 or not grounded then
			idleT = 0
			if fidget and fidget.IsPlaying then
				fidget:Stop(0.2)
			end
		else
			idleT += dt
			if fidget and idleT > kin.FidgetAfter and not fidget.IsPlaying then
				fidget:Play(0.3)
				idleT = 0
			end
		end
		if not grounded then
			setBlend(nil, hs, dt)
			play(vel.Y > 0 and "Jump" or "Fall")
		elseif hs > 1 then
			play("Idle")
			if lockedNow then
				-- weights from the move direction relative to the body: forward, back, left, right components
				local hv = vel * Vector3.new(1, 0, 1)
				local fz, rt = hv:Dot(face) / hs, hv:Dot(Vector3.new(-face.Z, 0, face.X)) / hs
				local wt = { Jog = math.max(fz, 0), Back = math.max(-fz, 0), StrafeR = math.max(rt, 0), StrafeL = math.max(-rt, 0) }
				local sum = wt.Jog + wt.Back + wt.StrafeR + wt.StrafeL
				for name, v in wt do
					wt[name] = v / sum
				end
				local ang = math.atan2(rt, fz)
				if math.abs(ang) < math.pi / 2 then
					twistGoal = math.rad(25) * math.sin(2 * ang) -- 0 straight and sideways, most at 45 degrees
				end
				setBlend(wt, hs, dt)
			else
				-- by what is asked for, not by speed: starting and stopping do not run through every gait
				setBlend({ [moveGait] = 1 }, hs, dt)
			end
		else
			setBlend(nil, hs, dt)
			play("Idle")
		end
		twist += (twistGoal - twist) * (1 - math.exp(-dt * 10))
		posture(dt, drawCF, smoothY)
	end)
	-- procedural layer over the playing clip (the animator has already written Transform):
	-- head and chest lead a turn, and the knees give on landing
	local joints = {} -- found on first use: the limbs can arrive after the character
	local function bend(partName: string, jointName: string, cf: CFrame, drop: number?)
		local j = joints[partName] or joint(partName, jointName)
		if j then
			joints[partName] = j
			j.Transform = CFrame.new(0, -(drop or 0), 0) * j.Transform * cf
		end
	end
	local written = {} -- what we last wrote, so a joint no clip touched does not feed back into itself
	local function rotation(x: number, y: number?, z: number?): CFrame
		return CFrame.Angles(math.rad(x), math.rad(y or 0), math.rad(z or 0))
	end
	local function poseGaits()
		local mixed, total = nil, 0
		for name, s in stride do
			local w = blend[name]
			if w > 0.02 then
				total += w
				local cfs = gaits.Pose(name, phase, s)
				if mixed then
					for part, cf in cfs do
						mixed[part] = mixed[part]:Lerp(cf, w / total)
					end
				else
					mixed = cfs
				end
			end
		end
		if not mixed then
			return
		end
		for part, jointName in GAIT_JOINTS do
			local j = joints[part] or joint(part, jointName)
			if j then
				joints[part] = j
				local base = j.Transform == written[part] and CFrame.identity or j.Transform
				j.Transform = base:Lerp(mixed[part], math.min(total, 1))
				written[part] = j.Transform
			end
		end
	end
	-- feet: the clips give the body and the foot's tilt, this gives where each foot goes in the world
	local legs = { Left = { fade = 0, offset = Vector3.zero }, Right = { fade = 0, offset = Vector3.zero } }
	-- The built-in loop has silence before its first hit and another hit soon after.
	-- Isolate one impact so each posed foot contact makes exactly one prompt sound.
	local stepSounds: { [string]: Sound } = {}
	for _, side in { "Left", "Right" } do
		local sound = Instance.new("Sound")
		sound.Name = "KinematicStep" .. side
		sound.SoundId = stepLevel.Id
		sound.Looped = false
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(stepLevel.Region[1], stepLevel.Region[2])
		sound.RollOffMaxDistance = 45
		sound.Parent = root
		stepSounds[side] = sound
	end
	local function footstep(side: string)
		local master = player:GetAttribute("Set_MasterVolume")
		local sfx = player:GetAttribute("Set_GameVolume")
		local volume = stepLevel.Volume * (if type(master) == "number" then master else 1)
			* (if type(sfx) == "number" then sfx else if player:GetAttribute("Set_Sfx") == false then 0 else 1)
		if volume <= 0 then return end
		local sound = stepSounds[side]
		sound:Stop()
		sound.Volume = volume
		sound.PlaybackSpeed = if side == "Left" then 0.98 else 1.02
		sound:Play()
	end
	local pelvis = 0
	local function get(part: string): any
		local j = joints[part] or joint(part, GAIT_JOINTS[part])
		joints[part] = j
		return j
	end
	local function frames(j: any): (CFrame, CFrame)
		if j:IsA("Motor6D") then
			return j.C0, j.C1
		end
		return j.Attachment0.CFrame, j.Attachment1.CFrame
	end
	local function child(parent: CFrame, j: any): CFrame -- where a joint puts its child part
		local c0, c1 = frames(j)
		return parent * c0 * j.Transform * c1:Inverse()
	end
	-- hip to ankle with the knee just short of the pose's straight; past this the avatar's knee looks bent backwards
	local function longest(hip: any, knee: any, ankle: any, bent: number?): number
		local _, hipC1 = frames(hip)
		local kneeC0, kneeC1 = frames(knee)
		local ankleC0 = frames(ankle)
		return (hipC1:Inverse() * kneeC0 * CFrame.Angles(math.rad(-(bent or 5)), 0, 0) * kneeC1:Inverse() * ankleC0).Position.Magnitude
	end
	-- two-bone reach: bend the knee to the right length, swing the hip onto the goal, turn the knee with the foot
	local function reach(hips: CFrame, hip: any, knee: any, ankle: any, target: CFrame, twist: number, elbowDirection: Vector3?, elbowWeight: number?)
		local bendSign = if elbowDirection then 1 else -1
		local hipC0, kneeC0 = frames(hip), frames(knee)
		local ankleC0, ankleC1 = frames(ankle)
		local base = hips * hipC0
		local from = base.Position
		local goal = (target * ankleC1).Position
		for _ = 1, 2 do
			local mid = (child(hips, hip) * kneeC0).Position
			local tip = (child(child(hips, hip), knee) * ankleC0).Position
			local a, b = (mid - from).Magnitude, (tip - mid).Magnitude
			local d = math.clamp((goal - from).Magnitude, math.abs(a - b) + 0.01, longest(hip, knee, ankle, -5 * bendSign))
			local want = math.acos(math.clamp((a * a + b * b - d * d) / (2 * a * b), -1, 1))
			knee.Transform = CFrame.Angles(bendSign * ((from - mid):Angle(tip - mid) - want), 0, 0) * knee.Transform
		end
		local function turnHip(world: CFrame)
			hip.Transform = base.Rotation:Inverse() * world * base.Rotation * hip.Transform
		end
		local tip = (child(child(hips, hip), knee) * ankleC0).Position
		local axis = (tip - from):Cross(goal - from)
		if axis.Magnitude > 1e-6 then
			turnHip(CFrame.fromAxisAngle(axis.Unit, (tip - from):Angle(goal - from)))
		end
		if elbowDirection and (goal - from).Magnitude > 1e-3 then
			-- Turning the arm around the shoulder-to-wrist line changes where the elbow points
			-- without moving the wrist. Aim outward and down instead of folding up beside the head.
			local line = (goal - from).Unit
			local elbow = (child(hips, hip) * kneeC0).Position - from
			local current = elbow - line * elbow:Dot(line)
			local desired = elbowDirection - line * elbowDirection:Dot(line)
			if current.Magnitude > 1e-3 and desired.Magnitude > 1e-3 then
				local angle = math.atan2(line:Dot(current:Cross(desired)), current:Dot(desired))
				turnHip(CFrame.fromAxisAngle(line, angle * (elbowWeight or 1)))
			end
		elseif math.abs(twist) > 1e-3 then
			turnHip(CFrame.fromAxisAngle((goal - from).Unit, -twist))
		end
		ankle.Transform = (child(child(hips, hip), knee) * ankleC0):ToObjectSpace(target * ankleC1).Rotation
	end
	local function flat(v: Vector3): Vector3
		return Vector3.new(v.X, 0, v.Z)
	end
	local function yawBetween(a: Vector3, b: Vector3): number
		return math.atan2(a:Cross(b).Y, a:Dot(b))
	end
	local function smooth(x: number): number
		x = math.clamp(x, 0, 1)
		return x * x * (3 - 2 * x)
	end
	-- The clip draws every step from what you are pressing now. A foot is held in place only while the clip has it
	-- down; when it lets go, just the gap back to the clip is carried over and it closes by itself, so no step is
	-- ever finished toward an old direction. (Unreal's foot lock with an unplant radius, blended out.)
	local function plantFeet(dt: number, at: CFrame, floorY: number)
		local total, duty = 0, 0 -- the share of the cycle a foot is down, blended so a gait change cannot jump it
		for n in stride do
			total += blend[n]
			duty += blend[n] * (gaits.Gaits[n].duty or gaits.Gaits[n].stance)
		end
		duty /= math.max(total, 1e-3)
		local heading = flat(at.LookVector).Unit
		local planting = grounded and not (hopKind or hanging or climbT) and total > 0.05
		local rootJoint = get("LowerTorso")
		if not rootJoint then
			return
		end
		local hips = child(at, rootJoint)
		local work, drop = {}, 0
		for side, leg in legs do
			local hip, knee, ankle = get(side .. "UpperLeg"), get(side .. "LowerLeg"), get(side .. "Foot")
			local foot = character:FindFirstChild(side .. "Foot") :: BasePart?
			if not (hip and knee and ankle and foot) then
				continue
			end
			local gait = child(child(child(hips, hip), knee), ankle) -- where the pose alone puts the foot
			local size = foot.Size / 2
			local look = gait.LookVector
			local pitch = math.asin(math.clamp(look.Y, -1, 1))
			local target: CFrame? = nil
			local twist = 0
			if planting then
				local q = (phase + (side == "Left" and 0 or 0.5)) % 1
				local hit = workspace:Raycast(Vector3.new(gait.X, floorY + 1.5, gait.Z), Vector3.new(0, -3, 0), params)
				local under = Vector3.new(gait.X, hit and hit.Position.Y or floorY, gait.Z) -- the clip's foot, on the ground
				local mine = heading:Cross(Vector3.yAxis) * (side == "Left" and -1 or 1)
				local function across(p: Vector3): number -- how far a spot is on this foot's own side
					return mine:Dot(flat(p - at.Position))
				end
				under += mine * math.max(size.X + 0.03 - across(under), 0) -- the legs keep a foot's width apart
				local walk = math.clamp((duty - 0.28) / 0.2, 0, 1) -- 1 walking, 0 jogging and sprinting
				-- a walking foot sets down a touch early (skimming reads as slip); a running one only a frame early
				local down = q < duty or q > 1 - math.max(0.05 * walk, 0.02)
				if down and leg.wasDown == false and hit and flat(vel).Magnitude > 1 then
					footstep(side)
				end
				leg.wasDown = down
				if not leg.spot then
					leg.spot, leg.fwd, leg.raise, leg.lift = under, heading, 0, 0
					leg.gap = if leg.fade > 0 then flat(at:VectorToWorldSpace(leg.offset)) * smooth(leg.fade) else Vector3.zero
					leg.gapV, leg.lock, leg.bad, leg.under = Vector3.zero, false, false, under
				end
				if leg.lock and (not down or leg.bad) then
					leg.lock, leg.bad = false, false
					-- carry the speed too, so the foot leaves from rest instead of snapping to the clip's pace
					leg.gap, leg.gapV = flat(leg.spot - under), -flat(under - leg.under) / math.max(dt, 1e-3)
				elseif down and leg.gap.Magnitude < 0.1 and leg.lift < 0.05 then
					leg.lock = true -- before moving it again, so it holds where it was last drawn
				end
				leg.under = under
				local height, arriving, lift = 0, 1, 0
				local swingPoseWeight = 0
				if not leg.lock then
					-- Recover from a plant over a consistent share of a running step.
					local recoveryRate = walk + (1 - walk) * math.clamp(runningCadence, 0.65, 1.8)
					leg.gap, leg.gapV = spring(leg.gap, leg.gapV, Vector3.zero, 0.05 / recoveryRate, dt)
					leg.spot = under + leg.gap
					leg.fwd = CFrame.Angles(0, yawBetween(leg.fwd, heading) * (1 - math.exp(-dt * 18)), 0) * leg.fwd
					if not down then
						local t = (q - duty) / (1 - duty)
						-- Hand the middle of a running swing back to the authored pose.
						-- Keep the ground solver at release and before the next plant.
						swingPoseWeight = (1 - walk) * smooth(t / 0.24) * smooth((1 - t) / 0.26)
						local low = math.min((gait * Vector3.new(0, -size.Y, size.Z)).Y, (gait * Vector3.new(0, -size.Y, -size.Z)).Y) - floorY
						local arc = math.max(math.sin(math.pi * t), 0) ^ (1 - 0.3 * walk) * (0.2 - 0.03 * walk)
						-- off the ground at once (easing up skims), set down gently
						height = (math.max(low, 0) * (1 - walk) + arc) * smooth((1 - t) / 0.35)
						arriving = smooth((t - 0.6) / 0.4) * walk -- dipping for a running landing bounces
					else
						-- still away from where the clip has it: step there, off the ground, before holding
						lift = math.min(leg.gap.Magnitude, 1) * 0.3
					end
				else
					-- a planted foot only pivots on its ball once the body has turned well past it
					local off = yawBetween(leg.fwd, heading)
					local excess = math.abs(off) - 0.7
					if excess > 0 then
						local ball = leg.spot + leg.fwd * size.Z
						leg.fwd = CFrame.Angles(0, math.sign(off) * math.min(excess, dt * 8), 0) * leg.fwd
						leg.spot = ball - leg.fwd * size.Z
					end
				end
				if not leg.lock then
					leg.spot += mine * math.max(0.22 - across(leg.spot), 0) -- a leftover gap never carries a foot across
				end
				leg.lift += (lift - leg.lift) * (1 - math.exp(-dt * 25))
				height += leg.lift
				local hipC0 = frames(hip)
				local _, ankleC1 = frames(ankle)
				local from = (hips * hipC0).Position
				local length = longest(hip, knee, ankle)
				local comfort = longest(hip, knee, ankle, 18)
				-- the foot at its spot with a given tilt, and how far the hips would have to drop for the leg to reach it
				local function place(p: number, len: number): (CFrame, number)
					local turn = CFrame.lookAlong(Vector3.zero, leg.fwd) * CFrame.Angles(p, 0, 0)
					local pivot = leg.spot + leg.fwd * (p >= 0 and -size.Z or size.Z) + Vector3.yAxis * height
					local cf = turn + (pivot - turn * Vector3.new(0, -size.Y, p >= 0 and size.Z or -size.Z))
					local d = (cf * ankleC1).Position - from
					local out = flat(d).Magnitude
					return cf, out < len and -d.Y - math.sqrt(len * len - out * out) or 9
				end
				-- a trailing leg that is getting long lifts its heel, so the knee keeps a bend and the hips need not dip
				local raise = 0
				if leg.lock then
					local planted, over = place(pitch, comfort)
					local behind = math.clamp(-leg.fwd:Dot((planted * ankleC1).Position - from) / 0.6, 0, 1)
					if over > 0 and behind > 0 then
						local lo, hi = 0, 0.7
						for _ = 1, 8 do
							local mid = (lo + hi) / 2
							local _, o = place(pitch - mid, comfort)
							if o > 0 then lo = mid else hi = mid end
						end
						raise = hi * behind
					end
				end
				leg.raise += (raise - leg.raise) * (1 - math.exp(-dt * 20))
				local cf, need = place(pitch - leg.raise, length)
				-- too far from the clip, out of reach, crossing or twisted: let go next frame
				leg.bad = leg.lock and (need > 0.3 or across(cf.Position) < 0.22 or flat(cf.Position - gait.Position).Magnitude > 1.4 or math.abs(yawBetween(leg.fwd, heading)) > 1.4)
				if need < 1 and not leg.bad then
					drop = math.max(drop, need * arriving)
				end
				if swingPoseWeight > 0 then
					local apart = mine * math.max(0.22 - across(gait.Position), 0)
					cf = cf:Lerp(gait + apart, swingPoseWeight)
					local soleDepth = math.abs(cf.RightVector.Y) * size.X
						+ math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z
					local clearance = under.Y + 0.04 * swingPoseWeight
					cf += Vector3.yAxis * math.max(clearance - (cf.Y - soleDepth), 0)
				end
				target = cf
				twist = math.clamp(yawBetween(heading, leg.fwd) * 0.5, -0.5, 0.5) * (1 - swingPoseWeight)
				leg.offset, leg.turn, leg.fade = at:VectorToObjectSpace(cf.Position - gait.Position), at.Rotation:Inverse() * cf.Rotation, 1
			else
				leg.spot = nil
				leg.wasDown = nil
				if leg.fade > 0 then
					leg.fade = math.max(leg.fade - dt / 0.2, 0) -- ease back into the pose
					local k = smooth(leg.fade)
					local lift = math.min(flat(leg.offset).Magnitude, 1) * 0.3 * math.sin(math.pi * k) -- step back, not drag
					target = gait.Rotation:Lerp(at.Rotation * leg.turn, k) + (gait.Position + at:VectorToWorldSpace(leg.offset) * k + Vector3.yAxis * lift)
				end
			end
			work[side] = { hip, knee, ankle, target, twist }
		end
		pelvis += (math.max(drop, 0) - pelvis) * (1 - math.exp(-dt * (drop > pelvis and 18 or 8))) -- the hips give gently: a sudden drop reads as a bounce
		if pelvis > 0.005 then
			rootJoint.Transform = CFrame.new(0, -pelvis, 0) * rootJoint.Transform
			hips = child(at, rootJoint)
		end
		for _, w in work do
			if w[4] then
				reach(hips, w[1], w[2], w[3], w[4], w[5])
			end
		end
	end
	local jumpPoseWeight, jumpVerticalSpeed = 0, 0
	local function poseJump(dt: number): boolean
		if not jumpPoseAge then
			jumpPoseWeight = 0
			return false
		end
		local catching = hanging or climbT
		if not catching and not grounded then
			jumpPoseAge += dt
			jumpVerticalSpeed = vel.Y
		end
		if grounded or (catching and grabAge >= 0.12) then
			jumpPoseWeight *= math.exp(-dt * 24)
			if jumpPoseWeight < 0.015 then
				jumpPoseAge = nil
				return false
			end
		elseif not catching then
			jumpPoseWeight = smooth(jumpPoseAge / 0.075)
		end

		local extend = 1 - smooth(jumpPoseAge / 0.115)
		local open = smooth((0.05 - jumpVerticalSpeed / cfg.JumpVelocity) / 0.78)
		local gather = smooth((jumpPoseAge - 0.045) / 0.16) * (1 - open)
		local function set(part: string, pose: CFrame)
			local j = get(part)
			if j then
				local base = if j.Transform == written[part] then CFrame.identity else j.Transform
				j.Transform = base:Lerp(pose, jumpPoseWeight)
				written[part] = j.Transform
			end
		end
		set("LowerTorso", rotation(-2 - jumpRun * (8 * extend + 4 * gather) + 2 * open))
		local turn = (if jumpLead == "Left" then 1 else -1) * jumpRun * (3 + 4 * extend) * (1 - open)
		set("UpperTorso", rotation(-3 * extend + 3 * open, turn))
		set("Head", rotation(2 + 4 * extend * jumpRun - 2 * open, -turn * 0.35))
		for _, side in { "Left", "Right" } do
			local lead = side == jumpLead
			local sign = if side == "Left" then -1 else 1
			local thigh = 3 + 22 * gather + 10 * open
			local knee = 7 + 35 * gather + 18 * open
			local split = if lead then 27 * extend + 19 * gather else -29 * extend - 22 * gather
			thigh += split * jumpRun
			knee += (if lead then 13 * extend + 12 * gather else 5 * extend + 18 * gather) * jumpRun
			set(side .. "UpperLeg", rotation(thigh, 0, sign * (3 + 4 * open)))
			set(side .. "LowerLeg", rotation(-knee))
			set(side .. "Foot", rotation(-9 * extend + (knee * 0.35 - thigh * 0.42) * (1 - extend)))
			local swing = if lead then -32 * extend - 18 * gather else 30 * extend + 15 * gather
			local arm = 25 * extend + 12 * gather + 9 * open + swing * jumpRun
			set(side .. "UpperArm", rotation(arm, 0, sign * (12 + 18 * open)))
			set(side .. "LowerArm", rotation(29 + 18 * extend * jumpRun + 17 * gather - 10 * open))
			set(side .. "Hand", rotation(-5, 0, sign * 4))
		end
		return true
	end
	local function ledgeGripTarget(side: string, front: Vector3): CFrame?
		local contact = hangContacts[side]
		local hand = character:FindFirstChild(side .. "Hand")
		if not contact or not hand or not hand:IsA("BasePart") then
			return nil
		end
		local normal = contact.Normal
		local tangent = (front - normal * front:Dot(normal)).Unit
		-- In the neutral R15 rig the palms face inward and the fingers point along -Y.
		local palmSign = if side == "Left" then 1 else -1
		local handRight, handUp = -normal * palmSign, -tangent
		local gripRotation = CFrame.fromMatrix(Vector3.zero, handRight, handUp, handRight:Cross(handUp))
		local pad = Vector3.new(hand.Size.X * palmSign * 0.44, -hand.Size.Y * 0.24, hand.Size.Z * 0.12)
		return gripRotation + (contact.Position + normal * 0.015 - gripRotation:VectorToWorldSpace(pad))
	end
	local function lowestHang(at: CFrame, origin: Vector3, targets: { [string]: CFrame }, roll: number): Vector3
		local hips, waist = get("LowerTorso"), get("UpperTorso")
		if not hips or not waist then return origin end
		local hipC0, hipC1 = frames(hips)
		local waistC0, waistC1 = frames(waist)
		local chest = (at.Rotation + origin) * hipC0 * rotation(-4, 0, roll) * hipC1:Inverse()
			* waistC0 * rotation(2) * waistC1:Inverse()
		local drop = 0.62
		local hasGrip = false
		for side, target in targets do
			local shoulder, elbow, wrist = get(side .. "UpperArm"), get(side .. "LowerArm"), get(side .. "Hand")
			if shoulder and elbow and wrist then
				local shoulderC0 = frames(shoulder)
				local _, wristC1 = frames(wrist)
				local gap = (target * wristC1).Position - (chest * shoulderC0).Position
				local length = longest(shoulder, elbow, wrist, -5) * 0.985
				local vertical = math.sqrt(math.max(length * length - flat(gap).Magnitude ^ 2, 0))
				drop = math.min(drop, vertical - gap.Y)
				hasGrip = true
			end
		end
		return origin - Vector3.yAxis * (if hasGrip then math.clamp(drop, -0.3, 0.62) else 0)
	end
	local hangingDrawY, hangingOffsetY = 0, 0
	local function poseLedge(dt: number, at: CFrame, jumpApplied: boolean)
		if not (hanging or climbT) then
			if grounded then
				hangingOffsetY = 0
			elseif hangingOffsetY < -0.001 then
				-- Let the falling collision root catch up to the lowered hang pose.
				local fallen = math.max(hangingDrawY - at.Y, 0)
				local release = math.max(1 - fallen / (-2 * hangingOffsetY), 0)
				local rootJoint = get("LowerTorso")
				if rootJoint then
					local base = if rootJoint.Transform == written.LowerTorso then CFrame.identity else rootJoint.Transform
					local shift = at:VectorToObjectSpace(Vector3.yAxis * (hangingOffsetY * release * release))
					rootJoint.Transform = CFrame.new(shift) * base
					written.LowerTorso = rootJoint.Transform
				end
			end
			return
		end
		grabAge += dt
		local progress = if climbT then math.clamp(climbT / kin.ClimbTime, 0, 1) else 0
		local grip = smooth(grabAge / 0.1)
		local lift = smooth(progress / 0.65)
		local over = smooth((progress - 0.38) / 0.62)
		local stand = smooth((progress - 0.63) / 0.37)
		local tuck = lift * (1 - stand)
		local ledge = Vector3.new(hangPoint.X, hangTop, hangPoint.Z)
		local front = -hangNormal
		local ledgeRight = front:Cross(Vector3.yAxis)
		local standRoot = Vector3.new(climbTo.X, hangTop + 0.1 + footOffset, climbTo.Z)
		local highestGrip = hangTop
		for _, contact in hangContacts do highestGrip = math.max(highestGrip, contact.Position.Y) end
		local rise = (highestGrip - hangTop) * 0.7
		local targets = { Left = ledgeGripTarget("Left", front), Right = ledgeGripTarget("Right", front) }
		local baseHang = ledge + hangNormal * (w / 2 + skin - 0.10) - Vector3.yAxis * (1.48 - rise)
		local spread = targets.Right and targets.Left and targets.Right.Position - targets.Left.Position
		local bank = if spread then math.clamp(math.deg(math.atan2(spread.Y, math.max(flat(spread).Magnitude, 0.1))), -11, 11) else 0
		local hangRoot = lowestHang(at, baseHang, targets, bank)
		local visual = hangRoot
		if climbT then
			local horizontal = hangRoot:Lerp(standRoot, over)
			local up = hangRoot.Y + (standRoot.Y - 0.65 - hangRoot.Y) * lift + 0.65 * stand
			visual = Vector3.new(horizontal.X, up, horizontal.Z)
		end
		hangingDrawY = at.Y
		hangingOffsetY = if hanging then grip * (visual.Y - at.Y) else 0
		local function set(part: string, target: CFrame)
			local j = get(part)
			if j then
				local base = if not jumpApplied and j.Transform == written[part] then CFrame.identity else j.Transform
				j.Transform = base:Lerp(target, grip)
				written[part] = j.Transform
			end
		end
		set("LowerTorso", CFrame.new(at:VectorToObjectSpace(visual - at.Position)) * rotation(-4 - 30 * tuck, 0, bank * (1 - stand)))
		set("UpperTorso", rotation(2 - 18 * tuck, 5 * tuck))
		set("Head", rotation(-10 * (1 - lift) + 24 * tuck))
		local hips, waist = get("LowerTorso"), get("UpperTorso")
		local chest = hips and waist and child(child(at, hips), waist)
		for _, side in { "Left", "Right" } do
			local sign = if side == "Left" then -1 else 1
			local lead = if side == "Left" then 1 else 0.65
			set(side .. "UpperLeg", rotation((12 + 7 * sign) * (1 - stand) + 64 * tuck * lead, 0, 3 * sign))
			set(side .. "LowerLeg", rotation(-18 * (1 - stand) - 73 * tuck * lead))
			set(side .. "Foot", rotation(8 * (1 - stand) + 18 * tuck))
			local release = smooth((progress - (if side == "Left" then 0.51 else 0.56)) / 0.30)
			set(side .. "UpperArm", rotation((137 - 95 * lift) * (1 - stand), 0, sign * (22 + 13 * tuck)))
			set(side .. "LowerArm", rotation((28 + 45 * tuck) * (1 - stand)))
			set(side .. "Hand", CFrame.identity)
			local shoulder, elbow, wrist = get(side .. "UpperArm"), get(side .. "LowerArm"), get(side .. "Hand")
			local target = targets[side]
			if chest and shoulder and elbow and wrist and target and release < 1 then
				local hand = child(child(child(chest, shoulder), elbow), wrist)
				local plantedWeight = grip * (1 - release)
				local outAndDown = ledgeRight * (sign * (0.72 - 0.33 * lift))
					- Vector3.yAxis * (0.7 + 0.25 * lift) - front * (0.12 + 0.52 * lift)
				reach(chest, shoulder, elbow, wrist, hand:Lerp(target, plantedWeight), 0, outAndDown, plantedWeight)
				written[side .. "UpperArm"], written[side .. "LowerArm"], written[side .. "Hand"] =
					shoulder.Transform, elbow.Transform, wrist.Transform
			end
		end
	end
	local idleCorrection = 0
	posture = function(dt: number, at: CFrame, floorY: number)
		poseGaits()
		local jumpApplied = poseJump(dt)
		local fidget = tracks.Fidget
		local relaxed = grounded and current == "Idle" and idleT > 0 and not (fidget and fidget.IsPlaying)
			and not player:GetAttribute("Carrying")
		idleCorrection += ((if relaxed then 1 else 0) - idleCorrection) * (1 - math.exp(-dt * 14))
		if idleCorrection > 0.001 then
			-- Keep the original idle track's motion; ease its backward lean.
			bend("LowerTorso", "Root", rotation(-2 * idleCorrection))
			bend("UpperTorso", "Waist", rotation(-3 * idleCorrection))
			for _, side in { "Left", "Right" } do
				bend(side .. "UpperLeg", side .. "Hip", rotation(3 * idleCorrection))
				bend(side .. "LowerLeg", side .. "Knee", rotation(-idleCorrection))
			end
		end
		headTurn, headTurnV = spring(headTurn, headTurnV, turnAhead, 0.05, dt)
		chestTurn, chestTurnV = spring(chestTurn, chestTurnV, turnAhead * 0.35, 0.07, dt)
		squash, squashV = spring(squash, squashV, 0, landHalf, dt)
		local s = math.clamp(squash, 0, 1)
		local function x(deg: number): CFrame
			return CFrame.Angles(math.rad(deg) * s, 0, 0)
		end
		bend("UpperTorso", "Waist", x(-30) * CFrame.Angles(0, chestTurn, 0))
		bend("Head", "Neck", x(15) * CFrame.Angles(0, headTurn * 0.8, 0))
		if s >= 0.01 then
			bend("LowerTorso", "Root", CFrame.identity, 0.7 * s)
			for _, side in { "Left", "Right" } do
				bend(side .. "UpperLeg", side .. "Hip", x(50))
				bend(side .. "LowerLeg", side .. "Knee", x(-100))
				bend(side .. "Foot", side .. "Ankle", x(50))
				local out = side == "Left" and -1 or 1
				bend(side .. "UpperArm", side .. "Shoulder", CFrame.Angles(0, 0, math.rad(35) * out * s))
			end
		end
		plantFeet(dt, at, floorY)
		poseLedge(dt, at, jumpApplied)
	end
	local hold = RunService.Heartbeat:Connect(function()
		if character.Parent and humanoid.Health > 0 then
			root.CFrame = drawCF
		end
	end)
	local pressed = UserInputService.JumpRequest:Connect(function()
		buffer, jumpHeld = kin.JumpBuffer, true
	end)
	local toggleWalk = UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.C then
			walking = not walking
		end
	end)
	local released = UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			jumpHeld = false
		end
	end)
	-- touch has no key release: treat a tap as a short hold
	local touch = UserInputService.JumpRequest:Connect(function()
		if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
			task.delay(0.18, function()
				jumpHeld = false
			end)
		end
	end)
	character.Destroying:Once(function()
		probe:Destroy()
		beat:Disconnect()
		hold:Disconnect()
		pressed:Disconnect()
		released:Disconnect()
		toggleWalk:Disconnect()
		touch:Disconnect()
	end)
end

function Kinematic.Init(ctx)
	cfg = ctx.Config.Movement
	kin = cfg.Kin
	if not cfg.Kinematic then
		return
	end
	ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback").OnClientEvent:Connect(function(velocity: Vector3)
		knockedUntil = os.clock() + cfg.KnockedTime
		pendingKnock = velocity
	end)
	local function onCharacter(character: Model)
		task.spawn(drive, character)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end
end

return Kinematic
