-- GaitClips (ModuleScript in ReplicatedStorage)
-- Our walk, jog and sprint, built in code from poses matched by eye to mikey's reference videos.
-- Each leg table is evenly spaced poses of one leg (8; 16 for the walk), starting as that foot touches down; the other
-- leg is half a cycle later. Angles in degrees. +X swings a hanging limb forward.
-- Kinematic poses the joints from these every frame, so stride and cadence follow any speed
-- (stride s: 1 = as written). Build makes a clip of the same poses for the pose review tool.

local GaitClips = {}

-- thigh = from straight down (+ forward), knee = bend, toe = foot tilt against the ground (+ toe up)
-- The foot follows real gait: heel (jog) or ball (sprint) lands, flat, heel peels up, toe trails the shin in swing.
-- stance = share of the pose table with the foot down; duty = share of the cycle it is down when that is
-- shorter (running has a flight phase), lean/chest = forward lean of hips and chest
-- arm = {middle, swing, forward peak phase}, elbow = {middle, swing}, out = arms away from the body
-- weight: sway = hips over the planted foot (studs), list = free hip drops, nod = chest dips after a landing,
-- flop = the hand trails the arm. Elbows, hands and head run behind what drives them (overlap).
local GAITS = {
	Walk = {
		period = 0.9, stance = 0.5, bob = 0.08, lean = 2, chest = 2, twist = 14,
		grip = 1, -- the poses below are fitted on the avatar so the planted foot stays put at the walk pace
		thigh = { 33, 27.5, 22, 13, 3.5, -4, -10.5, -17.5, -23, -23, -16, 1.5, 22, 38, 48, 43 },
		knee = { 2, 7.5, 15, 10.5, 4, 3, 5, 8, 16, 34.5, 53.5, 65, 67.5, 51, 29.5, 12.5 },
		toe = { 18, 11, 4, 0, -2, -7, -15, -27, -40, -42, -34, -22, -10, 2, 12, 18 },
		arm = { 2, 18, 0.5 }, elbow = { 14, 8 }, out = 6, backOut = 0, inward = 0,
		sway = 0.09, list = 4, nod = 1.5, flop = 10,
	},
	-- Jog and sprint follow measured running (vault: Running Biomechanics Research): short contact, long flight,
	-- the foot lands just ahead of the hips and the thighs scissor. After toe-off the back leg stays near straight and keeps driving back (BotW and human push-off), then folds. Written at the game's own paces (19.8, 29.9).
	Jog = {
		period = 0.612, stance = 0.3125, duty = 0.18, bob = 0.09, grip = 1.1, lean = 7, chest = 5, twist = 14,
		thigh = { 33, 27.5, 20, 6.5, -10, -28, -40, -38, -26, -4, 12, 29.5, 42.5, 49.5, 47, 41 },
		knee = { 20, 32, 41.5, 39, 30, 20, 22, 34, 66, 103, 104, 96.5, 79, 57.5, 34.5, 23 },
		toe = { 6, 0, 0, -4, -18, -48, -84, -109, -114, -108, -89, -62, -30, -1, 18, 20 },
		arm = { -28, 44, 0.28 }, elbow = { 72, 16 }, out = 9, backOut = 4, inward = 8,
		sway = 0.06, list = 4, nod = 2, flop = 6,
	},
	Sprint = {
		period = 0.429, stance = 0.3125, duty = 0.175, bob = 0.08, grip = 1.04, lean = 12, chest = 8, twist = 11,
		thigh = { 37, 28.5, 18.5, 4, -13.5, -33, -46, -42, -24, 1.5, 26, 54, 72, 80, 70, 54 },
		knee = { 26, 35, 42, 39, 31, 22, 26, 46, 90, 133.5, 136.5, 127, 104, 76.5, 47, 31 },
		toe = { -8, -3, -3, -12, -28, -55, -101, -133, -138, -131, -108, -71, -31, 1, 21, 18 },
		arm = { -16, 60, 0.28 }, elbow = { 80, 16 }, out = 8, backOut = 6, inward = 0,
		sway = 0.04, list = 5, nod = 3, flop = 8,
	},
}
GaitClips.Gaits = GAITS -- the pose review tool tries values live

-- shortcut: experiment (2026-12-09), mikey asked to see the reference clips as they are. Jog and sprint play one baked
-- cycle of the NPCMotion Sprint clip instead of our own poses; set REF_FOR = {} to go back.
local REF_FOR = { Jog = "Sprint", Sprint = "Sprint" }
local REF = {}
for gait, clip in REF_FOR do
	local data = require(script.Parent:WaitForChild("RefGaits"))[clip]
	local frames = {}
	for i, row in data.frames do
		local f = {}
		for part, v in row do
			local rot = CFrame.Angles(math.rad(v[#v - 2]), math.rad(v[#v - 1]), math.rad(v[#v]))
			f[part] = #v == 6 and CFrame.new(v[1], v[2], v[3]) * rot or rot
		end
		frames[i] = f
	end
	REF[gait] = { frames = frames, speed = data.speed }
	GAITS[gait].period, GAITS[gait].duty = data.cycle, data.duty
end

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

-- one leg at phase p and stride s: thigh and knee (radians), then the ankle's forward and downward reach in studs
local function leg(g, p: number, s: number)
	p = warp(g, p)
	local mean = 0
	for _, v in g.thigh do
		mean += v / #g.thigh
	end
	local thigh = math.rad(mean + (curve(g.thigh, p) - mean) * s)
	local knee = math.rad(math.max(curve(g.knee, p), 0) * math.min(s, 1.1)) -- never folds forward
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

-- ground speed (studs/s) the feet match when one cycle takes g.period at stride s
function GaitClips.Speed(name: string, s: number): number
	if REF[name] then
		return REF[name].speed * s
	end
	local g = GAITS[name]
	local duty = g.duty or g.stance
	local _, _, front = leg(g, 0, s)
	local _, _, back = leg(g, duty, s)
	return (front - back) / (duty * g.period) * (g.grip or 1) -- grip: measured on the avatar
end

-- joint transforms by part name at cycle phase p and stride s
function GaitClips.Pose(name: string, p: number, s: number): { [string]: CFrame }
	local ref = REF[name]
	if ref then
		local n = #ref.frames
		local x = (p % 1) * n
		local i = math.floor(x)
		local a, b, out = ref.frames[i + 1], ref.frames[(i + 1) % n + 1], {}
		for part, cf in a do
			out[part] = cf:Lerp(b[part] or cf, x - i)
		end
		return out
	end
	local g = GAITS[name]
	local duty = g.duty or g.stance
	local _, _, _, midDown = leg(g, duty / 2, s) -- hips sit where the planted leg reaches mid step
	local rise = -math.cos(4 * math.pi * (p - duty / 2)) -- lowest mid step, twice a cycle
	if name == "Walk" then
		rise = -rise -- a walk is highest over the planted leg
	end
	local swing = math.cos(2 * math.pi * p) -- +1 as the left foot touches down
	local hipY = midDown - 2 + g.bob * s * (rise + (name == "Walk" and -1 or 1))
	local over = math.cos(2 * math.pi * (p - duty / 2)) -- +1 with the weight on the left leg
	local list = -g.list * over
	local lean, lean2 = g.lean * (0.5 + 0.5 * s), g.chest * (0.5 + 0.5 * s)
	local reach = math.min(s, 1) -- a longer stride does not swing the arms and torso wider
	local twist = g.twist * reach
	local nod = g.nod * math.cos(4 * math.pi * (p - duty / 2 - LAG))
	-- the chest turns against the hips, a beat behind them
	local turn = 0.5 * twist * (swing + math.cos(2 * math.pi * (p - 2 * LAG)))
	-- the head stays on the road ahead whatever the body does
	local late = math.cos(2 * math.pi * (p - LAG))
	local out = {
		LowerTorso = CFrame.new(-g.sway * over, hipY, 0) * angles(-lean, -0.5 * twist * swing, list),
		UpperTorso = angles(-lean2 - nod, turn, -list),
		Head = angles(0.8 * (lean + lean2) + 0.5 * nod, -0.5 * twist * late),
	}
	for offset, side in { [0] = "Left", [0.5] = "Right" } do
		local sign = side == "Left" and -1 or 1
		local q = p + offset
		local thigh, knee = leg(g, q, s)
		out[side .. "UpperLeg"] = CFrame.Angles(thigh + math.rad(lean), 0, math.rad(-list))
		out[side .. "LowerLeg"] = CFrame.Angles(-knee, 0, 0)
		out[side .. "Foot"] = CFrame.Angles(knee - thigh + math.rad(curve(g.toe, warp(g, q)) * math.min(s, 1) ^ 3), 0, 0) -- small steps stay flatter or the toe scuffs
		local arm = math.cos(2 * math.pi * (q - g.arm[3])) -- +1 fully forward
		out[side .. "UpperArm"] = angles(g.arm[1] + g.arm[2] * reach * arm, sign * g.inward, sign * (g.out + g.backOut * reach * math.max(-arm, 0)))
		local bend = math.cos(2 * math.pi * (q - g.arm[3] - LAG))
		out[side .. "LowerArm"] = angles(g.elbow[1] + g.elbow[2] * reach * bend)
		out[side .. "Hand"] = angles(-g.flop * reach * math.sin(2 * math.pi * (g.arm[3] + 2 * LAG - q)))
	end
	return out
end

local TREE = { LowerTorso = "HumanoidRootPart", UpperTorso = "LowerTorso", Head = "UpperTorso" }
for _, side in { "Left", "Right" } do
	TREE[side .. "UpperLeg"], TREE[side .. "LowerLeg"], TREE[side .. "Foot"] = "LowerTorso", side .. "UpperLeg", side .. "LowerLeg"
	TREE[side .. "UpperArm"], TREE[side .. "LowerArm"], TREE[side .. "Hand"] = "UpperTorso", side .. "UpperArm", side .. "LowerArm"
end

-- the clip and its own ground speed (studs/s at playback speed 1)
function GaitClips.Build(name: string): (KeyframeSequence, number)
	local g = GAITS[name]
	local seq = Instance.new("KeyframeSequence")
	seq.Loop = true
	seq.Priority = Enum.AnimationPriority.Movement
	for i = 0, SAMPLES do
		local p = i / SAMPLES
		local kf = Instance.new("Keyframe")
		kf.Time = p * g.period
		local made = { HumanoidRootPart = pose(kf, "HumanoidRootPart") }
		local cfs = GaitClips.Pose(name, p, 1)
		local function make(part: string): Pose
			if not made[part] then
				made[part] = pose(make(TREE[part]), part, cfs[part])
			end
			return made[part]
		end
		for part in cfs do
			make(part)
		end
		kf.Parent = seq
	end
	return seq, GaitClips.Speed(name, 1)
end

-- Self-check: every gait's planted foot must travel front to back
for name, g in GAITS do
	local lastZ = math.huge
	for i = 0, 10 do
		local _, _, z = leg(g, (g.duty or g.stance) * i / 10 * 0.999, 1)
		assert(z < lastZ, name .. ": planted foot must travel backwards")
		lastZ = z
	end
	assert(GaitClips.Speed(name, 0.6) < GaitClips.Speed(name, 1.2), name .. ": a longer stride must cover more ground")
end

return GaitClips
