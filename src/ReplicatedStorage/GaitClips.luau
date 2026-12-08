-- GaitClips (ModuleScript in ReplicatedStorage)
-- Our walk, jog and sprint, built in code from poses matched by eye to mikey's reference videos.
-- Each leg table is 8 evenly spaced poses of one leg, starting as that foot touches down; the other
-- leg is half a cycle later. Angles in degrees. +X swings a hanging limb forward.
-- Studio preview only (RegisterKeyframeSequence); publishing them as animation assets needs mikey's OK.

local GaitClips = {}

-- thigh = from straight down (+ forward), knee = bend, toe = foot tilt (+ toe up)
-- stance = share of the pose table with the foot down; duty = share of the cycle it is down when that is
-- shorter (running has a flight phase), lean/chest = forward lean of hips and chest
-- arm = {middle, swing, forward peak phase}, elbow = {middle, swing}, out = arms away from the body
-- weight: sway = hips over the planted foot (studs), list = free hip drops, nod = chest dips after a landing,
-- flop = the hand trails the arm. Elbows, hands and head run behind what drives them (overlap).
local GAITS = {
	Walk = {
		period = 0.9, stance = 0.5, bob = 0.08, lean = 2, chest = 2, twist = 14,
		thigh = { 32, 23, 6, -10, -24, -12, 18, 37 },
		knee = { 3, 18, 6, 4, 12, 45, 62, 28 },
		toe = { 18, 0, 0, 0, -12, -30, -5, 10 },
		arm = { 2, 18, 0.5 }, elbow = { 14, 8 }, out = 6, backOut = 0, inward = 0,
		sway = 0.09, list = 4, nod = 1.5, flop = 10,
	},
	Jog = {
		period = 0.68, stance = 0.36, duty = 0.28, bob = 0.14, grip = 1.1, lean = 7, chest = 5, twist = 14,
		thigh = { 36, 10, -20, -44, -22, 20, 62, 56 },
		knee = { 20, 42, 26, 22, 88, 112, 70, 22 },
		toe = { 10, 0, -8, -35, -30, -10, 0, 8 },
		arm = { -24, 38, 0.45 }, elbow = { 58, 18 }, out = 9, backOut = 4, inward = 8,
		sway = 0.06, list = 4, nod = 2, flop = 6,
	},
	Sprint = {
		period = 0.5, stance = 0.27, duty = 0.2, bob = 0.22, grip = 1.04, lean = 22, chest = 16, twist = 16,
		thigh = { 40, 12, -40, -50, -25, 20, 65, 62 },
		knee = { 35, 62, 15, 55, 112, 118, 95, 45 },
		toe = { 5, 0, -35, -45, -30, -10, 0, 8 },
		arm = { 30, 72, 0.4 }, elbow = { 42, 14 }, out = 16, backOut = 26, inward = 0,
		sway = 0.04, list = 5, nod = 4, flop = 18,
	},
}
GaitClips.Gaits = GAITS -- the pose review tool tries values live
local SAMPLES = 24
local LAG = 0.09 -- share of a cycle each link of a chain runs behind the one above it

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

-- cycle phase to pose table phase: the planted part of the table plays in duty, the swing gets the rest
local function warp(g, p: number): number
	local d = g.duty or g.stance
	p %= 1
	return p < d and p / d * g.stance or g.stance + (p - d) / (1 - d) * (1 - g.stance)
end

-- one leg at phase p: thigh and knee (radians), then the ankle's forward and downward reach in studs
local function leg(g, p: number)
	p = warp(g, p)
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
	local duty = g.duty or g.stance
	local _, _, front = leg(g, 0)
	local _, _, back = leg(g, duty)
	local speed = (front - back) / (duty * g.period) * (g.grip or 1) -- grip: measured on the avatar
	local _, _, _, midDown = leg(g, duty / 2) -- hips sit where the planted leg reaches mid step

	local seq = Instance.new("KeyframeSequence")
	seq.Loop = true
	seq.Priority = Enum.AnimationPriority.Movement
	for i = 0, SAMPLES do
		local p = i / SAMPLES
		local kf = Instance.new("Keyframe")
		kf.Time = p * g.period
		local rise = -math.cos(4 * math.pi * (p - duty / 2)) -- lowest mid step, twice a cycle
		if name == "Walk" then
			rise = -rise -- a walk is highest over the planted leg
		end
		local swing = math.cos(2 * math.pi * p) -- +1 as the left foot touches down
		local root = pose(kf, "HumanoidRootPart")
		local hipY = midDown - 2 + g.bob * (rise + (name == "Walk" and -1 or 1))
		local over = math.cos(2 * math.pi * (p - duty / 2)) -- +1 with the weight on the left leg
		local list = -g.list * over
		local hips = pose(root, "LowerTorso", CFrame.new(-g.sway * over, hipY, 0) * angles(-g.lean, -0.5 * g.twist * swing, list))
		local nod = g.nod * math.cos(4 * math.pi * (p - duty / 2 - LAG))
		-- the chest turns against the hips, a beat behind them
		local turn = 0.5 * g.twist * (swing + math.cos(2 * math.pi * (p - 2 * LAG)))
		local chest = pose(hips, "UpperTorso", angles(-g.chest - nod, turn, -list))
		-- the head stays on the road ahead whatever the body does
		local late = math.cos(2 * math.pi * (p - LAG))
		pose(chest, "Head", angles(0.8 * (g.lean + g.chest) + 0.5 * nod, -0.5 * g.twist * late))
		for offset, side in { [0] = "Left", [0.5] = "Right" } do
			local out = side == "Left" and -1 or 1
			local q = p + offset
			local thigh, knee = leg(g, q)
			local upper = pose(hips, side .. "UpperLeg", CFrame.Angles(thigh + math.rad(g.lean), 0, math.rad(-list)))
			local lower = pose(upper, side .. "LowerLeg", CFrame.Angles(-knee, 0, 0))
			pose(lower, side .. "Foot", CFrame.Angles(knee - thigh + math.rad(curve(g.toe, warp(g, q))), 0, 0))
			local arm = math.cos(2 * math.pi * (q - g.arm[3])) -- +1 fully forward
			local shoulder = pose(chest, side .. "UpperArm", angles(g.arm[1] + g.arm[2] * arm, out * g.inward, out * (g.out + g.backOut * math.max(-arm, 0))))
			local bend = math.cos(2 * math.pi * (q - g.arm[3] - LAG))
			local elbow = pose(shoulder, side .. "LowerArm", angles(g.elbow[1] + g.elbow[2] * bend))
			pose(elbow, side .. "Hand", angles(-g.flop * math.sin(2 * math.pi * (g.arm[3] + 2 * LAG - q))))
		end
		kf.Parent = seq
	end
	return seq, speed
end

-- Self-check: every gait's planted foot must travel front to back
for name, g in GAITS do
	local lastZ = math.huge
	for i = 0, 10 do
		local _, _, z = leg(g, (g.duty or g.stance) * i / 10 * 0.999)
		assert(z < lastZ, name .. ": planted foot must travel backwards")
		lastZ = z
	end
end

return GaitClips
