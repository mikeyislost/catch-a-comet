-- ActionFeedback (ModuleScript in StarterPlayerScripts.Controllers)
-- Shared game-feel recipes for the three actions players repeat most:
-- collect, carry/run, and deposit. The server owns the result; this module owns
-- the short local presentation. Effects are intentionally small, causal, and
-- reduced automatically on low detail settings.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

local ActionFeedback = {}
local ctx
local player = Players.LocalPlayer

local GOLD = Color3.fromRGB(255, 214, 92)
local CYAN = Color3.fromRGB(100, 232, 255)

local function reducedMotion(): boolean
	return player:GetAttribute("Set_Shake") == false
end

local function highDetail(): boolean
	return player:GetAttribute("Set_HighDetail") ~= false
end

local function validPosition(position: any): boolean
	return typeof(position) == "Vector3" and position.X == position.X and position.Y == position.Y and position.Z == position.Z
end

local function makeAnchor(position: Vector3): Part
	local part = Instance.new("Part")
	part.Name = "ActionFeedback"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.Position = position
	part.Parent = Workspace
	return part
end

local function orb(position: Vector3, color: Color3, startSize: number, endSize: number, duration: number)
	local part = makeAnchor(position)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = 0.12
	part.Size = Vector3.new(startSize, startSize, startSize)
	local tween = TweenService:Create(
		part,
		TweenInfo.new(duration, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{ Size = Vector3.new(endSize, endSize, endSize), Transparency = 1 }
	)
	tween:Play()
	Debris:AddItem(part, duration + 0.05)
end

local function burst(position: Vector3, color: Color3, amount: number, speed: number, lifetime: number)
	local holder = makeAnchor(position)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.LightEmission = 0.9
	emitter.Lifetime = NumberRange.new(lifetime * 0.75, lifetime)
	emitter.Speed = NumberRange.new(speed * 0.65, speed)
	emitter.SpreadAngle = Vector2.new(360, 360)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.55, 0.22),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Rate = 0
	emitter.Parent = holder
	emitter:Emit(amount)
	Debris:AddItem(holder, lifetime + 0.15)
end

local function pickupFeedback(position: any, color: Color3?)
	if not validPosition(position) then
		return
	end
	local tint = color or CYAN
	-- Anticipation/contact: one tight flash, then a fast settle. The existing
	-- pickup chime supplies the audible confirmation in the shared HUD layer.
	orb(position + Vector3.new(0, 0.35, 0), tint, 0.7, 2.8, 0.18)
	if highDetail() then
		burst(position + Vector3.new(0, 0.35, 0), tint, 10, 6, 0.28)
	end
end

local function depositFeedback(position: any, color: Color3?)
	if not validPosition(position) then
		return
	end
	local tint = color or GOLD
	-- Contact -> accepted -> reward: a larger local pulse and a few rising
	-- motes make the causal order readable without a global screen flash.
	orb(position + Vector3.new(0, 0.5, 0), tint, 0.9, 3.8, 0.26)
	if highDetail() then
		burst(position + Vector3.new(0, 0.8, 0), tint, 16, 7, 0.42)
	end
	for i = 1, 3 do
		local angle = (i - 1) * math.pi * 2 / 3
		local start = position + Vector3.new(math.cos(angle) * 1.1, 0.35, math.sin(angle) * 1.1)
		local part = makeAnchor(start)
		part.Shape = Enum.PartType.Ball
		part.Material = Enum.Material.Neon
		part.Color = tint
		part.Transparency = 0.05
		part.Size = Vector3.new(0.22, 0.22, 0.22)
		TweenService:Create(
			part,
			TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = position + Vector3.new(0, 2.4, 0), Size = Vector3.new(0.02, 0.02, 0.02), Transparency = 1 }
		):Play()
		Debris:AddItem(part, 0.5)
	end
end

local carried = false
local nextStep = 0

local function stepFeedback(root: BasePart)
	local ground = root.Position - Vector3.new(0, 2.7, 0)
	local tint = carried and GOLD or CYAN
	-- This is the movement layer: a low-cost contact echo, not a permanent
	-- particle trail. It gives the run a readable cadence and becomes warmer
	-- while carrying something valuable.
	orb(ground, tint, 0.12, carried and 0.7 or 0.5, 0.16)
end

local function onCarryChanged()
	local nowCarried = player:GetAttribute("Carrying") == true
	if nowCarried == carried then
		return
	end
	carried = nowCarried
	nextStep = 0
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		orb(root.Position - Vector3.new(0, 2.2, 0), carried and GOLD or CYAN, 0.35, 1.4, 0.2)
		if highDetail() then
			burst(root.Position - Vector3.new(0, 1.8, 0), carried and GOLD or CYAN, 6, 4, 0.25)
		end
	end
end

function ActionFeedback.Init(c)
	ctx = c
	ctx.OnFx("Pickup", pickupFeedback)
	ctx.OnFx("Deposit", depositFeedback)
	player:GetAttributeChangedSignal("Carrying"):Connect(onCarryChanged)
	player.CharacterAdded:Connect(function()
		carried = player:GetAttribute("Carrying") == true
		nextStep = 0
	end)
end

function ActionFeedback.Start()
	RunService.Heartbeat:Connect(function()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			return
		end
		local velocity = root.AssemblyLinearVelocity
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		local moving = speed > 4 and humanoid.MoveDirection.Magnitude > 0.1
		if not moving then
			nextStep = 0
			return
		end
		local now = os.clock()
		if now >= nextStep then
			nextStep = now + (carried and 0.34 or 0.42)
			if highDetail() and not reducedMotion() then
				stepFeedback(root)
			end
		end
	end)
end

return ActionFeedback
