-- GaitClips (ModuleScript in ReplicatedStorage)
-- Walk, jog, sprint, idle and landing adapted from mikey's reference clips (vault: Animation References).
-- Studio preview only. The clips' motion was generated under the Tencent HunyuanVideo Community licence,
-- which excludes the EU, UK and South Korea: settle that before publishing these.
-- Loops are Fourier fits: each channel is mean, cos1, sin1, cos2, sin2... and phase 0 is the left foot
-- touching down. Walk and sprint were made symmetric, so the right side is the left half a cycle later.
-- Joints are rotation vectors in degrees (all x, then all y, then all z); pos is hips x then y, studs/100.

local DATA = {
	Walk = { period = 1.366,
		pos = { 0,4,-5,0,0,1,0, 9,0,0,-1,-6,0,0 },
		LowerTorso = { -1,0,0,-1,0,0,0, 0,-5,-5,0,0,1,0, 0,-2,-2,0,0,2,-1 },
		UpperTorso = { -6,0,0,0,0,0,0, 0,8,-1,0,0,-1,1, 0,4,3,0,0,-2,1 },
		Head = { 17,0,0,0,-1,0,0, 0,-2,2,0,0,0,-1, 0,-2,4,0,0,0,-1 },
		LeftUpperArm = { 16,-9,4,0,-3,0,1, -3,5,-3,1,1,-1,0, 1,5,-2,0,2,0,0 },
		LeftLowerArm = { 3,-2,-1,2,0,-1,0, 10,2,-1,2,-1,0,0, -10,-4,0,1,-1,-1,0 },
		LeftHand = { -20,2,0,1,1,0,0, -11,0,0,-1,0,0,0, 14,0,0,-1,1,1,0 },
		LeftUpperLeg = { 6,23,0,-1,-2,0,0, 7,9,0,-1,3,1,0, -1,2,8,2,-1,-2,1 },
		LeftLowerLeg = { -26,1,25,17,-9,0,-5, -3,-4,-1,0,-2,-1,0, 6,1,-3,-1,0,-1,-2 },
		LeftFoot = { -3,-2,0,0,-4,-3,0, 11,1,0,-2,0,-1,0, 1,-2,-4,-1,1,1,0 },
	},
	Sprint = { period = 0.645,
		pos = { 0,2,-1,0,0,0,0, -22,0,0,5,2,0,0 },
		LowerTorso = { -19,0,0,-2,2,0,0, 0,-9,7,0,0,0,0, 0,-3,-2,0,0,0,2 },
		UpperTorso = { -32,0,0,1,-4,0,0, 0,23,-6,0,0,0,0, 0,11,1,0,0,0,-2 },
		Head = { 28,0,0,-1,1,0,0, 0,-14,-2,0,0,0,2, 0,-1,-1,0,0,0,1 },
		LeftUpperArm = { -15,-40,21,-3,-3,1,0, -23,-10,9,8,-1,0,0, -35,16,-13,-4,4,0,0 },
		LeftLowerArm = { 84,-21,15,8,-2,-1,-2, 13,4,-2,0,0,-1,1, -15,5,-1,-1,0,0,1 },
		LeftHand = { 2,-2,2,0,0,0,0, 4,1,1,-1,0,0,0, -19,5,-5,1,-1,-1,0 },
		LeftUpperLeg = { 35,43,-8,-6,-6,-2,0, 13,-2,1,-1,0,0,0, -9,8,7,0,1,-2,-3 },
		LeftLowerLeg = { -71,-2,36,23,-2,0,-1, -1,1,0,0,0,0,0, 4,0,2,0,0,0,1 },
		LeftFoot = { -7,26,31,-3,-7,3,-3, 20,-1,-7,1,3,-1,0, 3,-6,0,2,0,1,1 },
	},
	Idle = { period = 5.000,
		pos = { -1,1,0,0,0, -1,0,0,0,0 },
		LowerTorso = { 2,-1,-1,0,0, 0,0,0,0,0, -2,0,0,0,0 },
		UpperTorso = { -2,0,1,1,0, 1,1,0,0,-1, 1,0,0,0,-1 },
		Head = { 6,1,-1,-3,0, -1,-1,-1,0,1, 0,0,0,0,0 },
		LeftUpperArm = { -3,0,-1,-1,0, 14,1,1,1,-2, 2,0,0,0,-1 },
		LeftLowerArm = { 10,1,0,0,0, -29,1,-2,-2,0, -6,0,0,0,0 },
		LeftHand = { 19,0,2,0,1, -13,1,-2,1,-2, 2,-1,0,0,1 },
		LeftUpperLeg = { 2,0,0,0,0, -1,0,0,0,0, -10,0,0,0,0 },
		LeftLowerLeg = { -4,0,0,0,0, 1,0,0,0,0, 3,0,0,0,0 },
		LeftFoot = { -1,0,0,0,0, 33,0,0,0,0, 7,1,-1,-1,1 },
		RightUpperArm = { 2,-1,-1,-1,1, -16,-1,0,-1,2, -2,0,0,0,1 },
		RightLowerArm = { 8,0,0,0,-1, 32,-1,2,2,0, 10,0,0,0,0 },
		RightHand = { 1,-1,1,0,1, 11,-1,0,0,1, -9,1,0,0,0 },
		RightUpperLeg = { -1,1,1,0,-2, -4,0,0,0,0, 12,1,0,0,-1 },
		RightLowerLeg = { -8,-2,0,0,3, 0,1,0,0,-1, -4,-1,0,0,1 },
		RightFoot = { 0,2,1,1,-1, -16,0,1,0,0, -3,0,-1,-1,0 },
	},
	Land = { times = { 0, 0.06, 0.12, 0.2, 0.3, 0.4, 0.52, 0.66, 0.85 },
		pos = { 0,0,0,0,0,0,0,0,0, 7,-21,-18,-10,-4,2,5,11,10 },
		LowerTorso = { 5,4,1,0,1,4,6,2,0, 1,4,10,16,29,21,12,-2,0, 0,2,6,0,-7,-4,-3,-2,-2 },
		UpperTorso = { -36,-46,-47,-37,-26,-21,-18,-8,-2, 0,1,-2,7,1,-3,8,1,-1, 8,6,-3,-4,7,8,3,2,3 },
		Head = { 13,27,29,12,0,-5,-10,-14,-14, 57,59,62,53,45,55,52,53,49, 24,25,29,33,18,19,21,16,12 },
		LeftUpperArm = { -42,18,46,13,-6,20,4,-1,2, -5,8,-11,-18,-11,-12,-5,2,5, -68,-32,-18,-15,-23,-24,-23,-15,-12 },
		LeftLowerArm = { 75,31,41,47,48,30,29,25,17, -16,-13,-9,-11,-19,-17,-19,-19,-16, -6,-1,-3,-7,-5,-2,3,-1,-2 },
		LeftHand = { -11,-23,-9,-15,-18,-7,-12,-9,-6, 14,35,11,3,6,-41,-51,-38,-47, -14,4,7,5,2,3,0,-6,-6 },
		LeftUpperLeg = { 28,34,32,44,22,-3,24,7,9, 5,5,5,14,5,22,11,12,12, -19,-10,-7,-14,-5,-9,-23,-12,-12 },
		LeftLowerLeg = { -45,-77,-85,-83,-42,-47,-35,-16,-16, -12,-9,-7,-14,-13,-12,-4,-2,-4, 17,10,10,11,11,12,16,7,9 },
		LeftFoot = { -5,30,37,14,16,10,-7,-1,1, 17,22,21,15,16,5,12,15,13, -7,-8,-13,-6,-11,-15,-3,-10,-12 },
		RightUpperArm = { -46,4,37,37,-8,-2,6,-3,-6, -7,4,15,12,-1,5,6,2,4, 62,15,14,12,-1,13,15,13,11 },
		RightLowerArm = { 108,55,42,76,40,21,27,23,21, 9,2,1,10,10,13,14,14,13, 1,5,4,-1,5,-1,-3,-1,1 },
		RightHand = { -21,-21,-9,5,-6,-6,-6,-11,-12, 14,7,32,14,21,39,30,34,39, 21,24,25,24,11,3,12,10,8 },
		RightUpperLeg = { 41,52,45,19,15,27,14,7,4, -16,-16,-7,-9,-14,-35,-18,-19,-14, 5,-5,-5,11,24,-8,0,17,17 },
		RightLowerLeg = { -62,-85,-79,-54,-75,-33,-36,-24,-19, 13,13,8,10,10,5,3,10,8, -11,-4,-3,-2,1,-7,-3,-4,-5 },
		RightFoot = { -10,16,24,23,9,8,14,10,11, -9,-11,-14,-11,-17,-10,-18,-8,-11, -7,3,-4,-13,-7,-3,-3,-18,-18 },
	},
}

-- our changes to the references: stride and arm swing, forward lean, cadence, and the ground speed
-- each loop is played for (playback speed = move speed / speed)
local TUNE = {
	Walk = { from = "Walk", legs = 1.1, arms = 1, lean = 1, speed = 2.6 },
	Jog = { from = "Sprint", legs = 0.72, arms = 0.7, lean = 0.45, period = 0.7, speed = 11 },
	Sprint = { from = "Sprint", legs = 1, arms = 1, lean = 0.8, speed = 15 },
	Idle = { from = "Idle", legs = 1, arms = 1, lean = 1, speed = 1 },
}
local PARENT = { LowerTorso = "HumanoidRootPart", UpperTorso = "LowerTorso", Head = "UpperTorso" }
local ORDER = { "LowerTorso", "UpperTorso", "Head" }
for _, side in { "Left", "Right" } do
	for _, chain in { { "UpperTorso", "UpperArm", "LowerArm", "Hand" }, { "LowerTorso", "UpperLeg", "LowerLeg", "Foot" } } do
		local parent = chain[1]
		for i = 2, 4 do
			local name = side .. chain[i]
			PARENT[name], parent = parent, name
			table.insert(ORDER, name)
		end
	end
end

local GaitClips = {}

local function wave(c: { number }, offset: number, n: number, p: number, swing: number): number
	local v = c[offset + 1]
	for k = 1, (n - 1) / 2 do
		local a = 2 * math.pi * k * p
		v += swing * (c[offset + 2 * k] * math.cos(a) + c[offset + 2 * k + 1] * math.sin(a))
	end
	return v
end

local function rot(v: Vector3): CFrame
	return v.Magnitude > 1e-3 and CFrame.fromAxisAngle(v.Unit, math.rad(v.Magnitude)) or CFrame.identity
end

local function keyframe(seq: KeyframeSequence, time: number, joints: { [string]: CFrame })
	local kf = Instance.new("Keyframe")
	kf.Time = time
	local poses = {}
	local root = Instance.new("Pose")
	root.Name, root.Weight, root.Parent = "HumanoidRootPart", 0, kf
	poses.HumanoidRootPart = root
	for _, name in ORDER do
		local pose = Instance.new("Pose")
		pose.Name, pose.CFrame, pose.Parent = name, joints[name] or CFrame.identity, poses[PARENT[name]]
		poses[name] = pose
	end
	kf.Parent = seq
end

-- the clip, and the ground speed it is played for (studs/s at playback speed 1)
function GaitClips.Build(name: string): (KeyframeSequence, number)
	local seq = Instance.new("KeyframeSequence")
	seq.Priority = Enum.AnimationPriority.Movement
	if name == "Land" then
		local d = DATA.Land
		local n = #d.times
		seq.Loop = false
		seq.Priority = Enum.AnimationPriority.Action
		for i, time in d.times do
			local joints = {}
			for _, joint in ORDER do
				local c = d[joint]
				if c then
					local v = Vector3.new(c[i], c[n + i], c[2 * n + i])
					-- the reference looks off to the side as it lands; ours keeps facing ahead
					if joint == "Head" then
						v = Vector3.new(v.X, 0, 0)
					elseif joint == "LowerTorso" then
						v = Vector3.new(v.X, 0, v.Z)
					end
					joints[joint] = rot(v)
				end
			end
			joints.LowerTorso = CFrame.new(d.pos[i] / 100, d.pos[n + i] / 100, 0) * joints.LowerTorso
			keyframe(seq, time, joints)
		end
		return seq, 1
	end

	local t = TUNE[name]
	local d = DATA[t.from]
	local period = t.period or d.period
	seq.Loop = true
	-- lean less (or more): the hips and chest change, the legs and head make up the difference
	local dHips = (t.lean - 1) * d.LowerTorso[1]
	local dChest = (t.lean - 1) * d.UpperTorso[1]
	local samples = name == "Idle" and 20 or 30
	for i = 0, samples do
		local p = i / samples
		local joints = {}
		for _, joint in ORDER do
			local c, phase, mirror = d[joint], p, 1
			if not c and string.sub(joint, 1, 5) == "Right" then
				c, phase, mirror = d["Left" .. string.sub(joint, 6)], p + 0.5, -1
			end
			if c then
				local n = #c / 3
				local leg = string.find(joint, "Leg") or string.find(joint, "Foot")
				local arm = string.find(joint, "Arm") or string.find(joint, "Hand")
				local swing = leg and t.legs or arm and t.arms or 1
				local x = wave(c, 0, n, phase, swing)
				if joint == "LowerTorso" then
					x += dHips
				elseif joint == "UpperTorso" then
					x += dChest
				elseif joint == "Head" then
					x -= dHips + dChest
				elseif string.find(joint, "UpperLeg") then
					x -= dHips
				end
				joints[joint] = rot(Vector3.new(x, mirror * wave(c, n, n, phase, swing), mirror * wave(c, 2 * n, n, phase, swing)))
			end
		end
		local n = #d.pos / 2
		joints.LowerTorso = CFrame.new(wave(d.pos, 0, n, p, 1) / 100, wave(d.pos, n, n, p, 1) / 100, 0) * joints.LowerTorso
		keyframe(seq, p * period, joints)
	end
	return seq, t.speed
end

-- Self-check: loops need an odd number of terms per channel
for _, name in { "Walk", "Sprint", "Idle" } do
	for joint, c in DATA[name] do
		if joint ~= "period" then
			assert(#c % (joint == "pos" and 4 or 6) == (joint == "pos" and 2 or 3), name .. " " .. joint .. ": bad data")
		end
	end
end

return GaitClips
