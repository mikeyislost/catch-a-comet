-- GaitClips (ModuleScript in ReplicatedStorage)
-- Our walk, jog and sprint, built in code from poses matched by eye to mikey's reference videos.
-- Each leg table is 8 evenly spaced poses of one leg, starting as that foot touches down; the other
-- leg is half a cycle later. Angles in degrees. +X swings a hanging limb forward.
-- Studio preview only (RegisterKeyframeSequence); publishing them as animation assets needs mikey's OK.

local GaitClips = {}

-- thigh = from straight down (+ forward), knee = bend, toe = foot tilt (+ toe up)
-- stance = share of the cycle a foot is down, lean/chest = forward lean of hips and chest
-- arm = {middle, swing, forward peak phase}, elbow = {middle, swing}, out = arms away from the body
local GAITS = {
	Walk = {
		period = 0.9, stance = 0.5, bob = 0.05, lean = 2, chest = 2, twist = 6,
		thigh = { 28, 20, 5, -8, -20, -10, 15, 32 },
		knee = { 3, 18, 6, 4, 12, 45, 62, 28 },
		toe = { 18, 0, 0, 0, -12, -30, -5, 10 },
		arm = { 2, 18, 0.5 }, elbow = { 14, 8 }, out = 6, backOut = 0, inward = 0,
	},
	Jog = {
		period = 0.533, stance = 0.32, bob = 0.12, lean = 7, chest = 6, twist = 14,
		thigh = { 28, 10, -14, -34, -30, -2, 35, 45 },
		knee = { 20, 40, 30, 28, 90, 112, 85, 38 },
		toe = { 8, 0, -5, -35, -35, -15, 0, 8 },
		arm = { -16, 40, 0.45 }, elbow = { 85, 10 }, out = 12, backOut = 4, inward = 18,
	},
	Sprint = {
		period = 0.5, stance = 0.25, bob = 0.22, lean = 22, chest = 16, twist = 16,
		thigh = { 40, 12, -40, -50, -25, 20, 65, 62 },
		knee = { 35, 62, 15, 55, 112, 118, 95, 45 },
		toe = { 5, 0, -35, -45, -30, -10, 0, 8 },
		arm = { 30, 72, 0.4 }, elbow = { 42, 14 }, out = 16, backOut = 26, inward = 0,
	},
}
local SAMPLES = 24

-- smooth loop through the evenly spaced poses
local function curve(keys: { number }, p: number): number
	local n = #keys
	local x = (p % 1) * n
	local i = math.floor(x)
	local t = x - i
	local a, b = keys[(i - 1) % n + 1], keys[i % n + 1]
	local c, d = keys[(i + 1) % n + 1], keys[(i + 2) % n + 1]
	return b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
end

-- one leg at phase p: thigh and knee (radians), then the ankle's forward and downward reach in studs
local function leg(g, p: number)
	local thigh = math.rad(curve(g.thigh, p))
	local knee = math.rad(math.max(curve(g.knee, p), 0)) -- never folds forward
	return thigh, knee, math.sin(thigh) + math.sin(thigh - knee), math.cos(thigh) + math.cos(thigh - knee)
end

local function pose(parent: Instance, name: string, cf: CFrame?): Pose
	local p = Instance.new("Pose")
	p.Name = name
	p.CFrame = cf or CFrame.identity
	p.Weight = cf and 1 or 0
	p.Parent = parent
	return p
end

local function angles(x: number, y: number?, z: number?): CFrame
	return CFrame.Angles(math.rad(x), math.rad(y or 0), math.rad(z or 0))
end

-- the clip and its own ground speed (studs/s at playback speed 1)
function GaitClips.Build(name: string): (KeyframeSequence, number)
	local g = GAITS[name]
	local _, _, front = leg(g, 0)
	local _, _, back = leg(g, g.stance)
	local speed = (front - back) / (g.stance * g.period)
	local _, _, _, midDown = leg(g, g.stance / 2) -- hips sit where the planted leg reaches mid step

	local seq = Instance.new("KeyframeSequence")
	seq.Loop = true
	seq.Priority = Enum.AnimationPriority.Movement
	for i = 0, SAMPLES do
		local p = i / SAMPLES
		local kf = Instance.new("Keyframe")
		kf.Time = p * g.period
		local rise = -math.cos(4 * math.pi * (p - g.stance / 2)) -- lowest mid step, twice a cycle
		if name == "Walk" then
			rise = -rise -- a walk is highest over the planted leg
		end
		local swing = math.cos(2 * math.pi * p) -- +1 as the left foot touches down
		local root = pose(kf, "HumanoidRootPart")
		local hipY = midDown - 2 + g.bob * (rise + (name == "Walk" and -1 or 1))
		local hips = pose(root, "LowerTorso", CFrame.new(0, hipY, 0) * angles(-g.lean, -0.5 * g.twist * swing))
		local chest = pose(hips, "UpperTorso", angles(-g.chest, g.twist * swing))
		-- the head stays on the road ahead whatever the body does
		pose(chest, "Head", angles(0.8 * (g.lean + g.chest), -0.5 * g.twist * swing))
		for offset, side in { [0] = "Left", [0.5] = "Right" } do
			local out = side == "Left" and -1 or 1
			local q = p + offset
			local thigh, knee = leg(g, q)
			local upper = pose(hips, side .. "UpperLeg", CFrame.Angles(thigh + math.rad(g.lean), 0, 0))
			local lower = pose(upper, side .. "LowerLeg", CFrame.Angles(-knee, 0, 0))
			pose(lower, side .. "Foot", CFrame.Angles(knee - thigh + math.rad(curve(g.toe, q)), 0, 0))
			local arm = math.cos(2 * math.pi * (q - g.arm[3])) -- +1 fully forward
			local shoulder = pose(chest, side .. "UpperArm", angles(g.arm[1] + g.arm[2] * arm, out * g.inward, out * (g.out + g.backOut * math.max(-arm, 0))))
			local elbow = pose(shoulder, side .. "LowerArm", angles(g.elbow[1] + g.elbow[2] * arm))
			pose(elbow, side .. "Hand", CFrame.identity)
		end
		kf.Parent = seq
	end
	return seq, speed
end

-- Self-check: every gait's planted foot must travel front to back
for name, g in GAITS do
	local lastZ = math.huge
	for i = 0, 10 do
		local _, _, z = leg(g, g.stance * i / 10)
		assert(z < lastZ, name .. ": planted foot must travel backwards")
		lastZ = z
	end
end

return GaitClips
