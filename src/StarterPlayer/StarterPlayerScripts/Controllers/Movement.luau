-- Movement (ModuleScript in StarterPlayerScripts.Controllers)
-- Client driver for the custom controller (Systems/Movement builds the ControllerManager when
-- Config.Movement.Custom is on). It reads the stock thumbstick/keys through Humanoid.MoveDirection,
-- so mobile input and the camera keep working, and feeds them to the physics controller.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = {}

local player = Players.LocalPlayer
local cfg
local knockedUntil = 0

local function drive(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart
	local manager = character:WaitForChild("ControllerManager", 10) :: ControllerManager?
	if not manager then
		return
	end
	local ground = manager:WaitForChild("GroundController") :: GroundController
	local air = manager:WaitForChild("AirController") :: AirController
	local face = root.CFrame.LookVector

	local function grounded(): boolean
		return manager.GroundSensor.SensedPart ~= nil
	end

	local beat = RunService.Heartbeat:Connect(function()
		if not character.Parent then
			return
		end
		local knocked = os.clock() < knockedUntil
		local dir = knocked and Vector3.zero or humanoid.MoveDirection
		manager.MovingDirection = dir
		if dir.Magnitude > 0.05 then
			face = dir.Unit
		end
		manager.FacingDirection = face
		manager.BaseMoveSpeed = humanoid.WalkSpeed
		local carry = player:GetAttribute("Carrying") == true
		ground.AccelerationTime = carry and cfg.CarryAccel or cfg.RunAccel
		ground.DecelerationTime = carry and cfg.CarryDecel or cfg.RunDecel
		manager.ActiveController = (grounded() and not knocked) and ground or air
	end)
	local jump = UserInputService.JumpRequest:Connect(function()
		if grounded() and os.clock() >= knockedUntil then
			root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, cfg.JumpVelocity, root.AssemblyLinearVelocity.Z)
		end
	end)
	character.Destroying:Once(function()
		beat:Disconnect()
		jump:Disconnect()
	end)
end

function Movement.Init(ctx)
	cfg = ctx.Config.Movement
	if not cfg.Custom or cfg.Kinematic then
		return
	end
	-- the existing Knockback handler flings the character; here we just stop steering for a moment
	ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback").OnClientEvent:Connect(function()
		knockedUntil = os.clock() + cfg.KnockedTime
	end)
	local function onCharacter(character: Model)
		task.spawn(drive, character)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end
end

return Movement
