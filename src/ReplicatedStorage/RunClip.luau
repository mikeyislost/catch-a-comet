-- RunClip (ModuleScript in ReplicatedStorage)
-- Our run cycle, built in code: the feet follow a path and the hip and knee angles are solved from it,
-- so knees can only fold backwards and the planted foot can only travel front to back.
-- Joint angles: +X swings a hanging limb forward. Studio preview only (RegisterKeyframeSequence);
-- publishing it as a real animation asset needs mikey's OK.

local LEG = 2 -- studs, hip to ankle on a default R15
local PERIOD = 0.5 -- seconds for both steps
local STANCE = 0.3 -- fraction of the cycle each foot is on the ground
local FRONT, BACK = 0.42, 0.55 -- foot reach ahead of and behind the hip, in leg lengths
local HEIGHT, BOB = 0.89, 0.035 -- hip height over the planted ankle and its bounce, in leg lengths
local LIFT = 0.42 -- how high the swinging heel comes up
local LEAN = math.rad(8) -- forward lean of the hips
local SAMPLES = 20

local RunClip = {}
RunClip.Speed = (FRONT + BACK) * LEG / (STANCE * PERIOD) -- studs/s at playback speed 1

-- Foot and leg at phase p (0 = this foot touches down): forward offset, bend and thigh angle.
function RunClip.Leg(p: number)
	p %= 1
	local height = HEIGHT - BOB * math.cos(4 * math.pi * (p - STANCE / 2)) -- hips lowest mid-stance
	local z, lift = 0, 0
	if p < STANCE then
		z = FRONT - (FRONT + BACK) * p / STANCE
	else
		local u = (p - STANCE) / (1 - STANCE)
		z = -BACK + (FRONT + BACK) * u * u * (3 - 2 * u)
		lift = LIFT * math.sin(math.pi * u ^ 0.7)
	end
	local down = height - lift
	local r = math.min(math.sqrt(z * z + down * down), 0.999)
	local bend = math.acos(math.clamp((r * r - 0.5) / 0.5, -1, 1)) -- two equal halves of length 0.5
	local thigh = math.atan2(z, down) + bend / 2
	return z, bend, thigh, height
end

local function pose(parent: Instance, name: string, cf: CFrame?): Pose
	local p = Instance.new("Pose")
	p.Name = name
	p.CFrame = cf or CFrame.identity
	p.Weight = cf and 1 or 0
	p.Parent = parent
	return p
end

function RunClip.Build(): KeyframeSequence
	local seq = Instance.new("KeyframeSequence")
	seq.Loop = true
	seq.Priority = Enum.AnimationPriority.Movement
	for i = 0, SAMPLES do
		local p = i / SAMPLES
		local kf = Instance.new("Keyframe")
		kf.Time = p * PERIOD
		local _, _, _, height = RunClip.Leg(p)
		local swing = math.cos(2 * math.pi * p) -- +1 as the left foot touches down
		local hipYaw = math.rad(-8) * swing
		local root = pose(kf, "HumanoidRootPart")
		local hips = pose(root, "LowerTorso", CFrame.new(0, (height - 1) * LEG, 0) * CFrame.Angles(-LEAN, hipYaw, 0))
		local chest = pose(hips, "UpperTorso", CFrame.Angles(math.rad(-7), math.rad(18) * swing, 0))
		pose(chest, "Head", CFrame.Angles(math.rad(11), math.rad(-10) * swing, 0))
		for side, name in { [0] = "Left", [0.5] = "Right" } do
			local out = name == "Left" and -1 or 1
			local _, bend, thigh = RunClip.Leg(p + side)
			local upper = pose(hips, name .. "UpperLeg", CFrame.Angles(thigh + LEAN, 0, 0))
			local lower = pose(upper, name .. "LowerLeg", CFrame.Angles(-bend, 0, 0))
			local flat = bend - thigh -- keeps the sole level with the ground
			pose(lower, name .. "Foot", CFrame.Angles((p + side) % 1 < STANCE and flat or flat * 0.4 - 0.25, 0, 0))
			-- arms swing against the leg on their side, a beat behind it
			local arm = -math.cos(2 * math.pi * (p + side - 0.05))
			local shoulder = pose(chest, name .. "UpperArm", CFrame.Angles(math.rad(10 + 48 * arm), 0, out * math.rad(8)))
			local elbow = pose(shoulder, name .. "LowerArm", CFrame.Angles(math.rad(82 + 18 * arm), 0, 0))
			pose(elbow, name .. "Hand", CFrame.identity)
		end
		kf.Parent = seq
	end
	return seq
end

-- Self-check: the three faults the hand-made clips had
do
	local maxBend, lastZ = 0, math.huge
	for i = 0, 100 do
		local z, bend = RunClip.Leg(i / 100)
		assert(bend >= 0, "knee must never fold forwards")
		maxBend = math.max(maxBend, bend)
		if i / 100 < STANCE then
			assert(z < lastZ, "planted foot must travel backwards")
			lastZ = z
		end
	end
	assert(maxBend > math.rad(90), "swinging knee must fold past 90 degrees")
end

return RunClip
