-- CameraRig (ModuleScript in StarterPlayerScripts.Controllers)
-- Our own third-person camera: orbit with right mouse / touch drag / right stick, wheel zoom,
-- smoothed follow (height damped so steps and ledge climbs do not bounce the view), a sphere cast
-- so walls never poke through, and a small speed FOV kick. Off unless Config.Movement.CustomCamera.
-- It leaves the camera alone while something else (the intro fly-through) drives it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CameraRig = {}

local player = Players.LocalPlayer

local function damp(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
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
	local focus: Vector3? = nil
	local pull = nil -- distance the last wall cast allowed, eased back out
	local owned, lastCF = false, nil
	local dragging, touchLook = false, nil
	local stick = Vector2.zero

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true

	local function zoomLimits()
		local lo = math.max(player.CameraMinZoomDistance, c.MinDistance)
		local hi = math.max(player.CameraMaxZoomDistance, lo)
		return lo, hi
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
			dragging = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
			touchLook = input
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		elseif input == touchLook then
			touchLook = nil
		end
	end)
	UserInputService.InputChanged:Connect(function(input, processed)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement and dragging then
			local k = math.rad(c.MouseDeg) * UserInputService.MouseDeltaSensitivity
			goalYaw -= input.Delta.X * k
			goalPitch = math.clamp(goalPitch - input.Delta.Y * k, math.rad(c.PitchMin), math.rad(c.PitchMax))
		elseif t == Enum.UserInputType.Touch and input == touchLook then
			local k = math.rad(c.TouchDeg)
			goalYaw -= input.Delta.X * k
			goalPitch = math.clamp(goalPitch - input.Delta.Y * k, math.rad(c.PitchMin), math.rad(c.PitchMax))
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
			owned, lastCF, focus, pull = true, nil, nil, nil
			local look = camera.CFrame.LookVector
			goalYaw = math.atan2(-look.X, -look.Z)
			yaw = goalYaw
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			owned = false
			return
		end
		if owned and lastCF and (camera.CFrame.Position - lastCF.Position).Magnitude > 0.05 then
			owned = false -- an outside tween is writing the camera
		end
		if not owned then
			return
		end

		if stick.Magnitude > 0.15 then
			goalYaw -= stick.X * math.rad(c.PadDeg) * dt
			goalPitch = math.clamp(goalPitch + stick.Y * math.rad(c.PadDeg) * dt, math.rad(c.PitchMin), math.rad(c.PitchMax))
		end
		local lo, hi = zoomLimits()
		goalDist = math.clamp(goalDist, lo, hi)
		yaw += (goalYaw - yaw) * damp(c.TurnSmooth, dt)
		pitch += (goalPitch - pitch) * damp(c.TurnSmooth, dt)
		dist += (goalDist - dist) * damp(c.ZoomSmooth, dt)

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
		local hit = workspace:Spherecast(focus, c.Radius, back * dist, params)
		local allowed = hit and math.max(hit.Distance, 0.5) or dist
		-- snap in at once, ease back out so the view does not pop
		if not pull or allowed < pull then
			pull = allowed
		else
			pull += (allowed - pull) * damp(c.PushOut, dt)
		end
		local pos = focus + back * math.min(pull, dist)
		camera.CFrame = CFrame.lookAt(pos, focus)
		lastCF = camera.CFrame
		local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
		camera.FieldOfView += (c.FovBase + c.FovRun * math.clamp(speed / 24, 0, 1) - camera.FieldOfView) * damp(6, dt)
	end)
end

return CameraRig
