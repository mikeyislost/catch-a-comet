-- CameraRig (ModuleScript in StarterPlayerScripts.Controllers)
-- Our own third-person shoulder camera: the character sits left of centre, orbit with right mouse
-- drag / touch drag / right stick, wheel zoom, smoothed follow (height damped so steps and ledge
-- climbs do not bounce the view), sphere-cast collision and a small speed FOV kick.
-- Shift lock (LeftShift or right stick click): the mouse steers the camera at all times, the
-- character faces where the camera looks, and the shoulder opens a little wider.
-- Off unless Config.Movement.CustomCamera. It leaves the camera alone while something else
-- (the intro fly-through) drives it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CameraRig = {}

local player = Players.LocalPlayer
local facing: Vector3? = nil

local function damp(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

-- Where shift lock wants the character to face (flat unit vector), or nil when it is off.
function CameraRig.LockedFacing(): Vector3?
	return facing
end

function CameraRig.Init(ctx)
	local cfg = ctx.Config.Movement
	if not cfg.CustomCamera then
		return
	end
	local c = cfg.Cam
	local camera = workspace.CurrentCamera
	local yaw, pitch = 0, math.rad(c.Pitch)
	local goalYaw, goalPitch = yaw, pitch
	local dist, goalDist = c.Distance, c.Distance
	local shoulder = c.Shoulder
	local focus: Vector3? = nil
	local pull, sidePull = nil, nil -- distances the last wall casts allowed, eased back out
	local owned, lastCF = false, nil
	local dragging, touchLook = false, nil
	local stick = Vector2.zero
	local locked = false

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true

	local dot = Instance.new("Frame") -- small aiming dot while locked
	dot.Size = UDim2.fromOffset(6, 6)
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BackgroundTransparency = 0.25
	dot.BorderSizePixel = 0
	dot.Visible = false
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot
	local dotGui = Instance.new("ScreenGui")
	dotGui.Name = "ShiftLockDot"
	dotGui.IgnoreGuiInset = true
	dotGui.ResetOnSpawn = false
	dotGui.Parent = player:WaitForChild("PlayerGui")
	dot.Parent = dotGui

	local function look(dx: number, dy: number, k: number)
		goalYaw -= dx * k
		goalPitch = math.clamp(goalPitch - dy * k, math.rad(c.PitchMin), math.rad(c.PitchMax))
	end

	local function zoomLimits()
		local lo = math.max(player.CameraMinZoomDistance, c.MinDistance)
		local hi = math.max(player.CameraMaxZoomDistance, lo)
		return lo, hi
	end

	local function setLocked(on: boolean)
		locked = on
		dot.Visible = on
		UserInputService.MouseBehavior = on and Enum.MouseBehavior.LockCenter or Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = not on
		if not on then
			facing = nil
		end
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.ButtonR3 then
			if not processed then
				setLocked(not locked)
			end
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
			dragging = true
			if not locked then
				UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			end
		elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
			touchLook = input
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = false
			if not locked then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
		elseif input == touchLook then
			touchLook = nil
		end
	end)
	UserInputService.InputChanged:Connect(function(input, processed)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement and (dragging or locked) then
			look(input.Delta.X, input.Delta.Y, math.rad(c.MouseDeg) * UserInputService.MouseDeltaSensitivity)
		elseif t == Enum.UserInputType.Touch and input == touchLook then
			look(input.Delta.X, input.Delta.Y, math.rad(c.TouchDeg))
		elseif t == Enum.UserInputType.MouseWheel and not processed then
			local lo, hi = zoomLimits()
			goalDist = math.clamp(goalDist - input.Position.Z * c.ZoomStep, lo, hi)
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stick = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)

	RunService:BindToRenderStep("CameraRig", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		-- take over when the default camera is active; step back when something else moves it
		if camera.CameraType == Enum.CameraType.Custom then
			camera.CameraType = Enum.CameraType.Scriptable
			owned, lastCF, focus, pull, sidePull = true, nil, nil, nil, nil
			local fwd = camera.CFrame.LookVector
			goalYaw = math.atan2(-fwd.X, -fwd.Z)
			yaw = goalYaw
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			owned = false
			facing = nil
			return
		end
		if owned and lastCF and (camera.CFrame.Position - lastCF.Position).Magnitude > 0.05 then
			owned = false -- an outside tween is writing the camera
		end
		if not owned then
			facing = nil
			return
		end
		if locked and UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter -- Roblox lets go of it now and then
		end

		if stick.Magnitude > 0.15 then
			look(stick.X * math.rad(c.PadDeg) * dt, -stick.Y * math.rad(c.PadDeg) * dt, 1)
		end
		local lo, hi = zoomLimits()
		goalDist = math.clamp(goalDist, lo, hi)
		yaw += (goalYaw - yaw) * damp(c.TurnSmooth, dt)
		pitch += (goalPitch - pitch) * damp(c.TurnSmooth, dt)
		dist += (goalDist - dist) * damp(c.ZoomSmooth, dt)
		shoulder += ((locked and c.ShoulderLock or c.Shoulder) - shoulder) * damp(8, dt)

		local target = root.Position + Vector3.new(0, c.Height, 0)
		if not focus then
			focus = target
		else
			local fx = damp(c.FollowXZ, dt)
			focus = Vector3.new(
				focus.X + (target.X - focus.X) * fx,
				focus.Y + (target.Y - focus.Y) * damp(c.FollowY, dt),
				focus.Z + (target.Z - focus.Z) * fx
			)
		end

		local rot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
		local back = rot.LookVector * -1
		params.FilterDescendantsInstances = { character }
		-- first slide out to the shoulder, then back; each cast stops short of walls
		local sideHit = workspace:Spherecast(focus, 0.2, rot.RightVector * shoulder, params)
		local sideAllowed = sideHit and math.max(sideHit.Distance - 0.1, 0) or shoulder
		if not sidePull or sideAllowed < sidePull then
			sidePull = sideAllowed
		else
			sidePull += (sideAllowed - sidePull) * damp(c.PushOut, dt)
		end
		local base = focus + rot.RightVector * math.min(sidePull, shoulder)
		local hit = workspace:Spherecast(base, c.Radius, back * dist, params)
		local allowed = hit and math.max(hit.Distance, 0.5) or dist
		-- snap in at once, ease back out so the view does not pop
		if not pull or allowed < pull then
			pull = allowed
		else
			pull += (allowed - pull) * damp(c.PushOut, dt)
		end
		local pos = base + back * math.min(pull, dist)
		camera.CFrame = CFrame.lookAt(pos, pos + rot.LookVector) -- parallel look keeps the character off-centre
		lastCF = camera.CFrame
		local flat = Vector3.new(rot.LookVector.X, 0, rot.LookVector.Z)
		facing = locked and flat.Magnitude > 0.01 and flat.Unit or nil
		local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
		camera.FieldOfView += (c.FovBase + c.FovRun * math.clamp(speed / 24, 0, 1) - camera.FieldOfView) * damp(6, dt)
	end)
end

return CameraRig
