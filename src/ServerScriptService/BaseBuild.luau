-- BaseBuild (ModuleScript in ServerScriptService)
-- Expanding observatory v2: the whole base is the observatory (Eli's v2 plan, 2026-12-05,
-- docs/design/expanding-observatory-v2-plan.md). Greybox pass with the hybrid intake (option A).
--
-- 77 ordered steps: 12 buildings (B1..B11 and the Research Lab), every pad / Speed / upgrade level as its own
-- step, then Rebirth. Each step knows its buy-button spot, price or upgrade level, its
-- prerequisite (the latest building before it) and the greybox pieces it adds. Buildings
-- also have a scaffold set that shows while they are the next thing to build and is
-- replaced by the finished pieces when bought. GameServer decides what is built from saved
-- data; this module only describes and answers queries.
--
-- Plot-local coordinates: x = right, z = back, -Z faces the crater. The lot is 180 x 180,
-- its slab top is y = 1 (FLOOR). The B1 foundation (144 x 144) raises the building ground to
-- y = 1.5 (GROUND); Eli's "Y" heights are measured from GROUND.
--
-- Stage kinds:
--   Build   - bought once for Price (saved in data.Built[Id])
--   Pad     - comet pad N (data.Pads >= N)
--   System  - one level of an existing upgrade (Speed, Telescope, Refinery, ...)
--   Rebirth - the portal and button appear once the player can rebirth

local BaseBuild = {}

local RGB = Color3.fromRGB
local UP = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's X axis upright
local CYL = Enum.PartType.Cylinder
local BALL = Enum.PartType.Ball

BaseBuild.Palette = {
	Floor = RGB(58, 62, 90), -- the lot slab (dark violet-blue slate)
	Concrete = RGB(178, 168, 150), -- warm concrete foundations
	Plaster = RGB(236, 232, 222), -- off-white walls and panels
	Steel = RGB(58, 62, 74), -- dark steel ribs, frames, beams
	Metal = RGB(200, 204, 216), -- light machinery
	Dark = RGB(46, 50, 70),
	Copper = RGB(184, 115, 70),
	Path = RGB(96, 98, 110),
	Glass = RGB(170, 210, 240),
	Fluid = RGB(235, 190, 80),
	Scaffold = RGB(240, 176, 40), -- construction yellow
	Survey = RGB(255, 120, 40), -- survey stakes and string
	Warn = RGB(230, 70, 70),
	ShieldBlue = RGB(110, 200, 255),
	Purple = RGB(170, 100, 255),
	-- "Accent" is resolved by GameServer to the plot's trim colour (cosmetics recolour it)
}

local FLOOR = 1 -- top of the lot slab
local G = 1.5 -- top of the B1 foundation: the building's ground floor
local U = G + 22 -- upper floor (gallery, Planetarium)
local R = G + 48 -- roof deck; the dome sits on it
local DOOR_W, DOOR_H = 12, 14 -- every doorway (was 8 x 12, which felt cramped)
BaseBuild.FLOOR = FLOOR
BaseBuild.GROUND = G
BaseBuild.UPPER = U
BaseBuild.ROOF = R

-- Rotunda (main hall): regular octagon, apothem 26, centre (0, 7)
local RC = Vector3.new(0, 0, 7)
local APO = 26
-- The dome mesh sits on the roof deck at the rotunda centre, scaled to this diameter
BaseBuild.TOWER = RC
BaseBuild.TOWER_TOP = R
BaseBuild.DOME_DIAMETER = 40
BaseBuild.DOME_STAGE = "B11" -- the dome appears once this is built
BaseBuild.INDEX_STAGE = "B9" -- the Comet Index (Planetarium) shows once this is built

BaseBuild.DEPOSIT = Vector3.new(0, 0, -78) -- at the front of the lot, so the carry from the crater is short
BaseBuild.SIGN = Vector3.new(0, G + 26, -29) -- owner sign, over the foyer roof
BaseBuild.SHIELD_SIZE = 260 -- ShieldBubble diameter, covers the 180 x 180 lot

-- Comet pads (hybrid intake, option A). Pad1-4 sit on the open-sky apron; Pad5-12 under the
-- canopy. Eli's canopy columns were x = -18, -6, 6, 18, which left only 4 studs of aisle;
-- they are at +-8 / +-20 here so the centre aisle stays 8 wide.
BaseBuild.PadPositions = {
	Vector3.new(-8, 0, -62), Vector3.new(8, 0, -62), Vector3.new(-8, 0, -52), Vector3.new(8, 0, -52),
	Vector3.new(-20, 0, -42), Vector3.new(-8, 0, -42), Vector3.new(8, 0, -42), Vector3.new(20, 0, -42),
	Vector3.new(-20, 0, -32), Vector3.new(-8, 0, -32), Vector3.new(8, 0, -32), Vector3.new(20, 0, -32),
}

-- Buy-button spots: x, top surface y, z. Kept off the centre aisle and the stair, because
-- walking onto an affordable button buys it.
BaseBuild.Spots = {
	S = Vector3.new(-10, G, -22), -- Speed: in the foyer
	T = Vector3.new(-9, G, 22), -- Telescope: back of the rotunda, off the NW wall
	R = Vector3.new(42, G, -6), -- Refinery: inside the east wing
	V = Vector3.new(-42, G, -6), -- Vault: inside the west wing
	U = Vector3.new(50, G, 34), -- Uplink + Tractor: control room
	Sh = Vector3.new(62, G, -64), -- Shield: front right, toward the SE pylon
	Al = Vector3.new(-56, G, -58), -- Alarm: front left, by the turrets
	B1 = Vector3.new(12, FLOOR, -70), -- before the foundation exists
	B2 = Vector3.new(-24, G, -54),
	B3 = Vector3.new(9, G, -23), -- foyer centre line, off the side wall
	B4 = Vector3.new(12, G, -8),
	B5 = Vector3.new(-12, G, -4),
	B6 = Vector3.new(-14, G, 12),
	B7 = Vector3.new(54, G, -4),
	B8 = Vector3.new(-54, G, -4),
	B9 = Vector3.new(-40, G, 24),
	B10 = Vector3.new(16, G, 19), -- in the hall, in front of the NE door to the control room
	B11 = Vector3.new(8, G, 26),
	Lab = Vector3.new(-16, G, 18), -- in the hall, in front of the NW door to the Research Lab
	Rebirth = Vector3.new(30, FLOOR, -77),
	Forge = Vector3.new(-50, G, -4), -- west (Vault) wing, beside the Star Forge's path from the door
	F = Vector3.new(-50, G, -4), -- Forge levels are bought in the Upgrades tab only, never on the floor
	Ring = Vector3.new(44, G, -2), -- east (Refinery) wing, in front of the ring
	O = Vector3.new(44, G, -2), -- Ring levels are bought in the Upgrades tab only, never on the floor
	Deep = Vector3.new(-42, FLOOR, -36), -- front-left yard, in front of the Deep Vault's door
	DV = Vector3.new(-42, FLOOR, -36), -- Deep Vault levels are bought in the Upgrades tab only
}
for i, p in BaseBuild.PadPositions do
	BaseBuild.Spots["P" .. i] = Vector3.new(p.X, G, p.Z) -- a pad's button sits where the pad will appear
end

-- Comet Index: one plinth per rarity (12) in a ring around the upper-floor Planetarium
-- (centre (-49, 48)). The gap at about -32 degrees is the walkway in from the bridge door.
BaseBuild.PlinthPositions = {}
for i = 0, 11 do
	local a = math.rad(350 + i * 26)
	table.insert(BaseBuild.PlinthPositions, Vector3.new(-49 + math.cos(a) * 13, 0, 48 + math.sin(a) * 13))
end
BaseBuild.GALLERY_FLOOR = U

-- Piece spec helpers -------------------------------------------------------------

local function PC(name: string, size: Vector3, cf: CFrame, o: { [string]: any }?)
	local opts = o or {}
	return {
		Name = name,
		Size = size,
		CF = cf,
		Color = opts.Color or "Plaster",
		Material = opts.Material,
		Shape = opts.Shape,
		Class = opts.Class,
		Transparency = opts.Transparency,
		Collide = opts.Collide,
		Light = opts.Light,
		HD = opts.HD,
	}
end

local function P(name: string, size: Vector3, x: number, y: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	return PC(name, size, CFrame.new(x, y, z) * (opts.Rot or CFrame.identity), opts)
end

-- Upright cylinder: base at y, given height and diameter
local function Cyl(name: string, height: number, diameter: number, x: number, base: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Shape = CYL
	opts.Rot = (opts.Rot or CFrame.identity) * UP
	return P(name, Vector3.new(height, diameter, diameter), x, base + height / 2, z, opts)
end

local function Ball(name: string, d: number, x: number, y: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Shape = BALL
	return P(name, Vector3.new(d, d, d), x, y, z, opts)
end

-- Solid box from (x0, z0) to (x1, z1), base y to top y
local function Box(name: string, x0: number, x1: number, z0: number, z1: number, y0: number, y1: number, o: { [string]: any }?)
	local opts = o or {}
	if opts.Collide == nil then
		opts.Collide = true
	end
	return P(name, Vector3.new(math.abs(x1 - x0), y1 - y0, math.abs(z1 - z0)), (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2, opts)
end

-- 1-thick slab whose top surface is at `top`
local function Slab(name: string, x0: number, x1: number, z0: number, z1: number, top: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Color = opts.Color or "Concrete"
	opts.Material = opts.Material or Enum.Material.Concrete
	return Box(name, x0, x1, z0, z1, top - 1, top, opts)
end

-- A straight wall from a to b (plot-local x/z), base..top, with an optional doorway
-- {centre offset from the wall's middle, width, height}
local function Wall(name: string, ax: number, az: number, bx: number, bz: number, base: number, top: number, door: { number }?, o: { [string]: any }?)
	local opts = o or {}
	opts.Collide = true
	local a = Vector3.new(ax, 0, az)
	local b = Vector3.new(bx, 0, bz)
	local len = (b - a).Magnitude
	local mid = (a + b) / 2
	local along = (b - a).Unit
	local cf = CFrame.lookAt(mid, mid + Vector3.yAxis:Cross(along)) -- local X runs from a to b
	local h = top - base
	local list = {}
	local function seg(nm, x0: number, x1: number, y0: number, y1: number)
		if y1 == top then
			y1 -= 0.1 -- tuck the top under any roof or floor slab, so the two faces don't z-fight
		end
		if x1 - x0 > 0.05 and y1 - y0 > 0.05 then
			table.insert(list, PC(nm, Vector3.new(x1 - x0, y1 - y0, 1), cf * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, 0), opts))
		end
	end
	if door then
		local dc, dw, dh = door[1], door[2], door[3]
		seg(name, -len / 2, dc - dw / 2, base, top)
		seg(name, dc + dw / 2, len / 2, base, top)
		seg(name .. "Lintel", dc - dw / 2, dc + dw / 2, base + dh, top)
	else
		seg(name, -len / 2, len / 2, base, top)
	end
	return list, h
end

local function concat(...)
	local out = {}
	for _, list in { ... } do
		for _, v in list do
			table.insert(out, v)
		end
	end
	return out
end

-- Rotunda helpers: the 8 face directions (outward normals) and vertex directions
local DIRS = {
	S = Vector3.new(0, 0, -1), SE = Vector3.new(1, 0, -1).Unit, E = Vector3.new(1, 0, 0), NE = Vector3.new(1, 0, 1).Unit,
	N = Vector3.new(0, 0, 1), NW = Vector3.new(-1, 0, 1).Unit, W = Vector3.new(-1, 0, 0), SW = Vector3.new(-1, 0, -1).Unit,
}
local FACE_ORDER = { "S", "SE", "E", "NE", "N", "NW", "W", "SW" }
local FACE_W = 2 * APO * math.tan(math.rad(22.5)) + 0.6 -- 22.1, overlapping a little at the corners

-- One rotunda face, base..top, optionally with a centred doorway {width, height}
local function rotundaFace(name: string, dir: string, base: number, top: number, door: { number }?, o: { [string]: any }?)
	local n = DIRS[dir]
	local c = RC + n * (APO - 0.5)
	local right = Vector3.yAxis:Cross(n) -- along the face
	local a = c - right * FACE_W / 2
	local b = c + right * FACE_W / 2
	return (Wall(name, a.X, a.Z, b.X, b.Z, base, top, door and { 0, door[1], door[2] } or nil, o))
end

-- A flat right-triangle slab (WedgePart laid flat), right angle at (cx, cz), legs of length
-- L running along sx (x) and sz (z); top surface at `top`
local function flatTriangle(name: string, cx: number, cz: number, sx: number, sz: number, L: number, top: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Class = "WedgePart"
	opts.Collide = true
	local up = Vector3.yAxis
	local dirU, dirV
	if sx == sz then
		dirU = Vector3.new(sx, 0, 0)
		dirV = Vector3.new(0, 0, -sz)
	else
		dirU = Vector3.new(0, 0, sz)
		dirV = Vector3.new(-sx, 0, 0)
	end
	local corner = Vector3.new(cx, top - 0.5, cz)
	local centre = corner + dirU * (L / 2) - dirV * (L / 2)
	return PC(name, Vector3.new(1, L, L), CFrame.fromMatrix(centre, up, dirU, dirV), opts)
end

-- Octagonal floor plate of the rotunda (top at `top`), leaving the stair core open
local STAIR = { x0 = 4, x1 = 18, z0 = 0, z1 = 14 }
local function rotundaFloor(name: string, top: number, o: { [string]: any }?)
	local a = APO - 0.5
	local h = a * math.tan(math.rad(22.5))
	local cz = RC.Z
	local function op()
		local t = table.clone(o or {})
		t.Color = t.Color or "Concrete"
		t.Material = t.Material or Enum.Material.Concrete
		return t
	end
	local list = {
		Slab(name, -a, STAIR.x0, cz - h, cz + h, top, op()),
		Slab(name, STAIR.x1, a, cz - h, cz + h, top, op()),
		Slab(name, STAIR.x0, STAIR.x1, STAIR.z1, cz + h, top, op()),
		Slab(name, STAIR.x0, STAIR.x1, cz - h, STAIR.z0, top, op()),
		Slab(name, -h, h, cz + h, cz + a, top, op()),
		Slab(name, -h, h, cz - a, cz - h, top, op()),
	}
	for _, s in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
		table.insert(list, flatTriangle(name, s[1] * h, cz + s[2] * h, s[1], s[2], a - h, top, op()))
	end
	return list
end

-- Construction: scaffold frame around a section and a small crane ------------------

local function scaffold(cx: number, cz: number, w: number, d: number, base: number, h: number)
	local o = function()
		return { Color = "Scaffold", Material = Enum.Material.Metal }
	end
	local list = {}
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			table.insert(list, P("ScaffoldPole", Vector3.new(0.5, h, 0.5), cx + sx * w / 2, base + h / 2, cz + sz * d / 2, o()))
		end
	end
	local fz = cz - d / 2 - 1
	table.insert(list, P("ScaffoldBoard", Vector3.new(w, 0.3, 1.6), cx, base + h / 2, fz, o()))
	table.insert(list, P("ScaffoldBoard", Vector3.new(w, 0.3, 1.6), cx, base + h, fz, o()))
	for _, seg in { { cx - w / 2, cx }, { cx, cx + w / 2 } } do
		local a = Vector3.new(seg[1], base, fz)
		local b = Vector3.new(seg[2], base + h, fz)
		table.insert(list, PC("ScaffoldBrace", Vector3.new(0.3, 0.3, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), o()))
	end
	return list
end

local function crane(x: number, z: number, h: number, tx: number, tz: number)
	local o = function()
		return { Color = "Scaffold", Material = Enum.Material.Metal }
	end
	local top = G + h
	local dir = Vector3.new(tx - x, 0, tz - z)
	local L = math.min(dir.Magnitude, 40)
	local root = CFrame.lookAt(Vector3.new(x, top + 1, z), Vector3.new(tx, top + 1, tz))
	local tip = root * CFrame.new(0, 0, -L)
	return {
		P("CraneMast", Vector3.new(2, h, 2), x, G + h / 2, z, o()),
		PC("CraneJib", Vector3.new(1.5, 1.5, L), root * CFrame.new(0, 0, -L / 2), o()),
		PC("CraneCounterJib", Vector3.new(1.5, 1.5, 12), root * CFrame.new(0, 0, 6), o()),
		PC("CraneCab", Vector3.new(3, 3, 3), root * CFrame.new(0, -2.5, -2), { Color = "Steel" }),
		PC("CraneCable", Vector3.new(0.2, 14, 0.2), tip * CFrame.new(0, -7.5, 0), { Color = "Steel" }),
	}
end

-- Machinery ------------------------------------------------------------------------

-- Telescope on the rotunda floor (levels 1-5) and the big one in the dome (6-10). The tube
-- points at the crater (-Z), tilted up.
local function tilted(degrees: number)
	return CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(degrees))
end
local HALL_TUBE = CFrame.new(RC.X, G + 13, RC.Z) * tilted(40)
local DOME_TUBE = CFrame.new(RC.X, R + 13, RC.Z) * tilted(50)
BaseBuild.TELESCOPE_CF = DOME_TUBE

local function tank(name: string, x: number, z: number, h: number?, d: number?)
	local hh, dd = h or 8, d or 4
	return {
		Cyl(name, hh, dd, x, G, z, { Color = "Metal", Collide = true }),
		Cyl(name .. "Band", 0.6, dd + 0.4, x, G + hh * 0.7, z, { Color = "Accent" }),
	}
end

local function vaultCell(x: number, z: number, doorSide: number)
	return {
		Box("VaultCell", x - 3, x + 3, z - 3, z + 3, G, G + 6, { Color = "Dark", Material = Enum.Material.DiamondPlate }),
		P("VaultCellDoor", Vector3.new(0.4, 4, 4), x, G + 3, z + doorSide * 3.1, { Color = "Metal", Shape = CYL, Rot = CFrame.Angles(0, math.rad(90), 0) }),
	}
end

local function pylonBase(x: number, z: number)
	return {
		Cyl("PylonBase", 2, 7, x, FLOOR, z, { Color = "Concrete", Material = Enum.Material.Concrete, Collide = true }),
		Box("PylonColumn", x - 1.5, x + 1.5, z - 1.5, z + 1.5, FLOOR + 2, FLOOR + 16, { Color = "Steel", Material = Enum.Material.Metal }),
	}
end
local PYLONS = { { -76, -76 }, { 76, -76 }, { -76, 76 }, { 76, 76 } } -- SW, SE (front), NW, NE

local TURRETS = { { -44, -68 }, { 44, -68 }, { -74, -24 }, { 74, -24 } } -- front pair, side pair
local function turretBase(x: number, z: number): number
	return (math.abs(x) <= 72 and math.abs(z) <= 72) and G or FLOOR
end
local function turret(x: number, z: number)
	local b = turretBase(x, z)
	return {
		Cyl("TurretBase", 4, 5, x, b, z, { Color = "Dark", Collide = true }),
		P("TurretHead", Vector3.new(4, 3, 4), x, b + 5.5, z, { Color = "Metal" }),
		P("TurretBarrel", Vector3.new(6, 1, 1), x - 0.7, b + 5.5, z - 5, { Color = "Steel", Shape = CYL, Rot = CFrame.Angles(0, math.rad(90), 0) }),
	}
end

local function onTurrets(fn)
	local list = {}
	for _, t in TURRETS do
		table.insert(list, fn(t[1], t[2], turretBase(t[1], t[2])))
	end
	return list
end
local function onPylons(fn)
	local list = {}
	for _, p in PYLONS do
		table.insert(list, fn(p[1], p[2]))
	end
	return list
end

-- Speed: one chevron per level along the centre aisle, deposit to foyer
local function speedChevron(level: number)
	local z = -70 + (level - 1) * 4.4
	return { P("SpeedChevron", Vector3.new(5, 0.08, 1.4), 0, G + 0.32, z, { Color = "Accent", Material = level >= 10 and Enum.Material.Neon or Enum.Material.SmoothPlastic }) }
end

-- Refinery machine spots (east wing) and vault cells (west wing)
local REFINERY = {
	{ 42, 15 }, { 48, 15 }, { 54, 15 }, { 60, 15 }, { 48, -13 }, { 54, -13 }, { 60, -13 }, { 64, -4 },
}
local VAULT = { { -44, 15, -1 }, { -52, 15, -1 }, { -60, 15, -1 }, { -52, -13, 1 }, { -60, -13, 1 } }

-- Buildings -----------------------------------------------------------------------

-- A wing (east = +1, west = -1): ground storey with a doorway facing the rotunda, a roof at
-- the upper-floor level, a solid mezzanine block on top and a short connector corridor
local function wing(prefix: string, side: number)
	local x0, x1 = 36 * side, 68 * side
	local inner, outer = 36.5 * side, 67.5 * side
	local list = concat(
		Wall(prefix .. "Wall", inner, -18, inner, 20, G, U, { (7 - 1), DOOR_W, DOOR_H }), -- doorway centred at z = 7
		Wall(prefix .. "Wall", outer, -18, outer, 20, G, U),
		Wall(prefix .. "Wall", x0, -17.5, x1, -17.5, G, U),
		Wall(prefix .. "Wall", x0, 19.5, x1, 19.5, G, U),
		{
			Slab(prefix .. "Roof", math.min(x0, x1) - 0.1, math.max(x0, x1) + 0.1, -18.1, 20.1, U, { Color = "Steel", Material = Enum.Material.Metal }),
			Box(prefix .. "Mezzanine", math.min(44 * side, 68 * side), math.max(44 * side, 68 * side), -10, 20, U, U + 18, { Color = "Plaster" }),
			P(prefix .. "MezzanineWindows", Vector3.new(20, 4, 0.4), 56 * side, U + 10, -10.3, { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.35 }),
			-- connector from the rotunda's side doorway
			Box(prefix .. "Connector", math.min(26 * side, 36 * side), math.max(26 * side, 36 * side), 0, 1, G, G + 14.9, { Color = "Plaster" }),
			Box(prefix .. "Connector", math.min(26 * side, 36 * side), math.max(26 * side, 36 * side), 13, 14, G, G + 14.9, { Color = "Plaster" }),
			Slab(prefix .. "ConnectorRoof", math.min(26 * side, 36 * side) - 0.1, math.max(26 * side, 36 * side) + 0.1, -0.1, 14.1, G + 15, { Color = "Steel", Material = Enum.Material.Metal }),
		}
	)
	return list
end

local function bridgeToPlanetarium()
	local n = DIRS.NW
	local start = RC + n * APO
	local len = (start.X - -28) / -n.X -- until it meets the Planetarium's east wall (x = -28)
	local centre = start + n * (len / 2)
	local cf = CFrame.lookAt(Vector3.new(centre.X, U - 0.4, centre.Z), Vector3.new(centre.X + n.X, U - 0.4, centre.Z + n.Z))
	return {
		PC("PlanetariumBridge", Vector3.new(8, 1, len + 1.8), cf, { Color = "Concrete", Material = Enum.Material.Concrete, Collide = true }),
		PC("BridgeRail", Vector3.new(0.3, 1.2, len - 0.4), cf * CFrame.new(-3.9, 1.1, 0), { Color = "Steel", HD = true }),
		PC("BridgeRail", Vector3.new(0.3, 1.2, len - 0.4), cf * CFrame.new(3.9, 1.1, 0), { Color = "Steel", HD = true }),
	}
end

local function roofParapet()
	local list = {}
	for _, dir in FACE_ORDER do
		for _, p in rotundaFace("RoofParapet", dir, R, R + 1.2, nil, { Color = "Steel", HD = true }) do
			p.Collide = true
			table.insert(list, p)
		end
	end
	return list
end

-- Spiral ramp stair in the rotunda (x 4..18, z 0..14): 4 corner landings per lap, a ramp
-- along each side. Laps 1-2 ground -> upper floor (22), laps 3-4 -> roof deck / dome room (48).
-- The lift (LiftPadG/U/R, GameServer adds the prompts) is the quick way up.
local LIFT = Vector3.new(-2, 0, -6) -- in the hall, on the walk in from the south door
local function liftPad(name: string, top: number)
	return {
		Cyl(name, 0.35, 7, LIFT.X, top, LIFT.Z, { Color = "Accent", Material = Enum.Material.Neon, Transparency = 0.3 }),
		Cyl("LiftRing", 0.2, 8.5, LIFT.X, top, LIFT.Z, { Color = "Steel" }),
	}
end
local CORNERS = { { 6, 2 }, { 16, 2 }, { 16, 12 }, { 6, 12 } }
local function stairCore()
	local o = function()
		return { Color = "Steel", Material = Enum.Material.Metal, Collide = true }
	end
	local list = { Box("StairColumn", 8, 14, 4, 10, G, R, { Color = "Plaster" }) }
	local function ramp(a: Vector3, b: Vector3)
		local mid = (a + b) / 2 - Vector3.new(0, 0.3, 0)
		table.insert(list, PC("StairRamp", Vector3.new(4, 0.6, (b - a).Magnitude + 0.6), CFrame.lookAt(mid, mid + (b - a)), o()))
	end
	local function landing(c, top: number)
		table.insert(list, Box("StairLanding", c[1] - 2.1, c[1] + 2.1, c[2] - 2.1, c[2] + 2.1, top - 0.6, top, o()))
	end
	local h = 0
	for lap = 1, 4 do
		-- two laps per floor: about 25 degrees (one lap per floor was 43-47, too steep to walk)
		local rise = lap <= 2 and 22 / 8 or 26 / 8
		for i = 1, 4 do
			local a = CORNERS[i]
			local b = CORNERS[i % 4 + 1]
			local dx, dz = math.sign(b[1] - a[1]), math.sign(b[2] - a[2])
			ramp(Vector3.new(a[1] + dx * 2, G + h, a[2] + dz * 2), Vector3.new(b[1] - dx * 2, G + h + rise, b[2] - dz * 2))
			h += rise
			landing(b, G + h)
		end
	end
	return list
end

-- Corridor from a diagonal rotunda door (NW to the Lab, NE to the Control Room) to the side
-- room's wall at x = wallX, roofed below the Planetarium bridge (which runs over the NW one).
local function sideCorridor(dir: string, wallX: number)
	local n = DIRS[dir]
	local right = Vector3.yAxis:Cross(n)
	local start = RC + n * APO
	local list = {}
	local function sideWall(off: number)
		local a = start + right * off
		local b = a + n * ((wallX - a.X) / n.X) -- until it meets the room's wall
		for _, p in Wall("CorridorWall", a.X, a.Z, b.X, b.Z, G, G + 18) do
			table.insert(list, p)
		end
		return b
	end
	local half = DOOR_W / 2 + 0.5
	local e1 = sideWall(half)
	local e2 = sideWall(-half)
	-- close the gap between the shorter wall's end and the room's front corner
	local low = math.min(e1.Z, e2.Z)
	table.insert(list, Box("CorridorWall", wallX - 0.5, wallX + 0.5, low - 0.5, 28.1, G, G + 18, { Color = "Plaster" }))
	-- Roof (top G + 19, under the Planetarium bridge): a slab up to where the shorter wall meets
	-- the room, then a flat triangle over the rest, so nothing pokes into the room
	local t1, t2 = (e1 - start):Dot(n), (e2 - start):Dot(n)
	local tShort, side = math.min(t1, t2), t1 > t2 and 1 or -1
	local mid = start + n * (tShort / 2)
	local roofOpts = function()
		return { Color = "Steel", Material = Enum.Material.Metal, Collide = true }
	end
	table.insert(list, PC("CorridorRoof", Vector3.new(DOOR_W + 2, 1, tShort), CFrame.lookAt(Vector3.new(mid.X, G + 18.5, mid.Z), Vector3.new(mid.X + n.X, G + 18.5, mid.Z + n.Z)), roofOpts()))
	-- right angle on the long wall at tShort; legs (length 2*half at 45 degrees) along n and across
	local corner = start + n * tShort + right * side * half
	local L = 2 * half
	local dirU = side == 1 and n or right
	local dirV = Vector3.yAxis:Cross(dirU)
	local opts = roofOpts()
	opts.Class = "WedgePart"
	local centre = Vector3.new(corner.X, G + 18.5, corner.Z) + dirU * (L / 2) - dirV * (L / 2)
	table.insert(list, PC("CorridorRoof", Vector3.new(1, L, L), CFrame.fromMatrix(centre, Vector3.yAxis, dirU, dirV), opts))
	return list
end

-- The panel closing a diagonal rotunda doorway until its room is built (GameServer hides it)
local function doorPlug(name: string, dir: string)
	local n = DIRS[dir]
	local c = RC + n * (APO - 0.5)
	local y = G + DOOR_H / 2
	return PC(name, Vector3.new(DOOR_W, DOOR_H, 0.6), CFrame.lookAt(Vector3.new(c.X, y, c.Z), Vector3.new(c.X + n.X, y, c.Z + n.Z)), { Color = "Steel", Material = Enum.Material.DiamondPlate, Collide = true })
end

-- Stage definitions --------------------------------------------------------------

local Stages = {}
local lastBuild: string? = nil
local defined = {}

-- Gates: every step needs the latest building before it, except basic stat upgrades, which
-- only need the core building named here (mikey, 2026-12-05: Speed 6 needing the control
-- room was too constrained). Specialised systems (Refinery, Vault, Shield, Alarm, Uplink)
-- keep the full gate, and Telescope 6+ still needs the dome its parts sit on.
local BASIC_GATE = { Speed = "B3", Pads = "B3", Tractor = "B4", Telescope = "B4" }
local function gateFor(system: string, lv: number): string?
	local core = BASIC_GATE[system]
	if core and defined[core] and not (system == "Telescope" and lv >= 6) then
		return core
	end
	return lastBuild
end

local function build(id: string, name: string, price: number, buildFn, scaffoldFn)
	table.insert(Stages, { Id = id, Name = name, Spot = id, Kind = "Build", Price = price, Prereq = lastBuild, Build = buildFn, Scaffold = scaffoldFn })
	lastBuild = id
	defined[id] = true
end
local function level(system: string, label: string, lv: number, spot: string, piecesFn)
	table.insert(Stages, {
		Id = label:gsub(" ", "") .. lv,
		Name = ("%s %d"):format(label, lv),
		Spot = spot,
		Kind = "System",
		System = system,
		From = lv,
		To = lv,
		Prereq = gateFor(system, lv),
		Build = function()
			return piecesFn()
		end,
	})
end
local function pad(n: number)
	local p = BaseBuild.PadPositions[n]
	table.insert(Stages, { Id = "Pad" .. n, Name = "Comet Pad " .. n, Spot = "P" .. n, Kind = "Pad", Pad = n, Prereq = gateFor("Pads", n), Build = function()
		return { Slab("PadFooting", p.X - 5, p.X + 5, p.Z - 5, p.Z + 5, G + 0.2) }
	end })
end
local function speed(lv: number)
	level("Speed", "Speed", lv, "S", function()
		return speedChevron(lv)
	end)
end

-- Telescope pieces per level
local TELESCOPE = {
	function()
		return { Cyl("ScopePier", 9, 4, RC.X, G, RC.Z, { Color = "Dark", Collide = true }), P("ScopeMount", Vector3.new(3, 2, 3), RC.X, G + 10, RC.Z, { Color = "Metal" }) }
	end,
	function()
		return { Cyl("TrackingRing", 0.6, 8, RC.X, G + 8.6, RC.Z, { Color = "Accent" }) }
	end,
	function()
		return { PC("HallTelescope", Vector3.new(14, 2.6, 2.6), HALL_TUBE, { Color = "Plaster", Shape = CYL }) }
	end,
	function()
		return { PC("DewShield", Vector3.new(3, 3.2, 3.2), HALL_TUBE * CFrame.new(8, 0, 0), { Color = "Dark", Shape = CYL }) }
	end,
	function()
		return {
			PC("HallLens", Vector3.new(0.3, 2.8, 2.8), HALL_TUBE * CFrame.new(9.6, 0, 0), { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.2, Shape = CYL }),
			PC("HallTubeTrim", Vector3.new(0.6, 3, 3), HALL_TUBE * CFrame.new(-3, 0, 0), { Color = "Accent", Shape = CYL }),
		}
	end,
	function()
		return { PC("Counterweight", Vector3.new(3, 4, 4), DOME_TUBE * CFrame.new(-16.5, 0, 0), { Color = "Dark" }) }
	end,
	function()
		return { PC("FinderScope", Vector3.new(10, 1.2, 1.2), DOME_TUBE * CFrame.new(2, 3.4, 0), { Color = "Metal", Shape = CYL }) }
	end,
	function()
		return { PC("TubeRing", Vector3.new(0.8, 5.6, 5.6), DOME_TUBE * CFrame.new(6, 0, 0), { Color = "Accent", Shape = CYL }) }
	end,
	function()
		return { PC("GreatLens", Vector3.new(0.4, 4.6, 4.6), DOME_TUBE * CFrame.new(15.2, 0, 0), { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.2, Shape = CYL }) }
	end,
	function()
		-- an accent band on top of the dome collar: 24 segments, not a solid disc, so it doesn't
		-- cover the stair opening and lift pad inside the dome (mikey, 2026-12-05)
		local list = {}
		for i = 0, 23 do
			local a = math.rad(i * 15)
			local h = 0.6 + (i % 2) * 0.02
			local cf = CFrame.new(RC.X + math.cos(a) * 20.25, R + 1.52 + h / 2, RC.Z + math.sin(a) * 20.25) * CFrame.Angles(0, -a, 0)
			table.insert(list, PC("DomeTrim", Vector3.new(1.7, h, 5.5), cf, { Color = "Accent" }))
		end
		return list
	end,
}
local function telescope(lv: number)
	level("Telescope", "Telescope", lv, "T", TELESCOPE[lv])
end

local function refinery(lv: number)
	level("Refinery", "Refinery", lv, "R", function()
		if lv == 9 then
			return { Cyl("ProcessingTower", 30, 6, 62, G, 6, { Color = "Metal", Collide = true }), Cyl("ProcessingCap", 1, 6.6, 62, G + 30, 6, { Color = "Accent" }) }
		elseif lv == 10 then
			return { Cyl("ExhaustStack", 34, 3, 65, G, -14, { Color = "Dark", Collide = true }), Cyl("ExhaustRing", 0.8, 3.8, 65, G + 33, -14, { Color = "Accent" }) }
		end
		local p = REFINERY[lv]
		return tank("RefineryTank", p[1], p[2])
	end)
end

local function vault(lv: number)
	level("Vault", "Vault", lv, "V", function()
		local c = VAULT[lv]
		return vaultCell(c[1], c[2], c[3])
	end)
end

local function shield(lv: number)
	level("ShieldGen", "Shield", lv, "Sh", function()
		if lv == 1 then
			return concat(pylonBase(-76, -76), pylonBase(76, -76))
		elseif lv == 2 then
			return concat(pylonBase(-76, 76), pylonBase(76, 76))
		elseif lv == 3 then
			return onPylons(function(x, z)
				return Cyl("PylonCoil", 1, 5.5, x, FLOOR + 10, z, { Color = "Copper", Material = Enum.Material.Metal })
			end)
		elseif lv == 4 then
			return onPylons(function(x, z)
				return Ball("PylonEmitter", 3, x, FLOOR + 17.5, z, { Color = "ShieldBlue", Material = Enum.Material.Neon })
			end)
		end
		return onPylons(function(x, z)
			return Cyl("PylonBand", 0.6, 3.8, x, FLOOR + 6, z, { Color = "Accent" })
		end)
	end)
end

local function alarm(lv: number)
	level("Alarm", "Alarm", lv, "Al", function()
		if lv == 1 then
			return concat(turret(-44, -68), turret(44, -68))
		elseif lv == 2 then
			return concat(turret(-74, -24), turret(74, -24))
		elseif lv == 3 then
			return onTurrets(function(x, z, b)
				return Ball("TurretSensor", 1.2, x, b + 7.6, z, { Color = "Warn", Material = Enum.Material.Neon })
			end)
		elseif lv == 4 then
			return onTurrets(function(x, z, b)
				return Box("TurretArmor", x - 3, x + 3, z - 3, z + 3, b, b + 2.5, { Color = "Dark", Material = Enum.Material.DiamondPlate })
			end)
		end
		return onTurrets(function(x, z, b)
			return P("TurretBarrel", Vector3.new(6, 1, 1), x + 0.7, b + 5.5, z - 5, { Color = "Steel", Shape = CYL, Rot = CFrame.Angles(0, math.rad(90), 0) })
		end)
	end)
end

local TRACTOR = { x = 36, z = 56 }
local function tractor(lv: number)
	level("Tractor", "Tractor", lv, "U", function()
		local x, z = TRACTOR.x, TRACTOR.z
		if lv == 1 then
			return { Cyl("BeamMast", 12, 1.2, x, G, z, { Color = "Metal", Collide = true }), Cyl("BeamCoil", 1.2, 3, x, G + 4, z, { Color = "Dark" }) }
		elseif lv == 2 then
			return { Cyl("BeamCoil", 1.2, 3, x, G + 7, z, { Color = "Dark" }) }
		elseif lv == 3 then
			return { P("BeamDish", Vector3.new(0.4, 4, 4), x, G + 12.5, z, { Color = "Metal", Shape = CYL, Rot = tilted(50) }) }
		elseif lv == 4 then
			return { Cyl("BeamCoil", 1.2, 3, x, G + 10, z, { Color = "Dark" }) }
		end
		return { P("BeamHalo", Vector3.new(0.3, 5, 5), x, G + 14, z, { Color = "Accent", Material = Enum.Material.Neon, Transparency = 0.3, Shape = CYL, Rot = tilted(50) }) }
	end)
end

local function uplink(lv: number)
	level("Uplink", "Uplink", lv, "U", function()
		if lv == 1 then
			return {
				Box("UplinkConsole", 38, 42, 29, 31, G, G + 3, { Color = "Dark" }),
				P("UplinkScreen", Vector3.new(3.6, 1.6, 0.2), 40, G + 3.6, 29.3, { Color = "Accent", Material = Enum.Material.Neon }),
			}
		elseif lv == 2 then
			return {
				Cyl("GroundDishMast", 6, 1, 60, G, 40, { Color = "Metal", Collide = true }),
				P("GroundDish", Vector3.new(0.6, 8, 8), 60, G + 7, 40, { Color = "Metal", Shape = CYL, Rot = tilted(55) }),
			}
		end
		return {
			P("UplinkDish", Vector3.new(1, 14, 14), 59, G + 59, 65, { Color = "Metal", Shape = CYL, Rot = tilted(60) }),
			Cyl("DishFeed", 4, 0.8, 59, G + 55, 65, { Color = "Accent" }),
		}
	end)
end

-- The order below is Eli's unlock table (steps 1-76), plus the Research Lab after B9

build("B1", "Survey Foundation", 250, function()
	local p1 = BaseBuild.PadPositions[1]
	return {
		Box("Foundation", -72, 72, -72, 72, FLOOR, G, { Color = "Concrete", Material = Enum.Material.Concrete }),
		Box("Aisle", -3, 3, -72, -28, G, G + 0.25, { Color = "Path", Material = Enum.Material.Slate }),
		Slab("PadFooting", p1.X - 5, p1.X + 5, p1.Z - 5, p1.Z + 5, G + 0.2),
	}
end, function()
	-- stage 0: survey stakes and string marking out the building, a footing under Pad 1
	local p1 = BaseBuild.PadPositions[1]
	local list = { Slab("PadFooting", p1.X - 5, p1.X + 5, p1.Z - 5, p1.Z + 5, FLOOR + 0.4) }
	for _, c in { { -72, -72 }, { 72, -72 }, { 72, 72 }, { -72, 72 }, { RC.X, RC.Z } } do
		table.insert(list, P("SurveyStake", Vector3.new(0.4, 3, 0.4), c[1], FLOOR + 1.5, c[2], { Color = "Survey" }))
	end
	for _, s in { { 0, -72, 144, 0.1 }, { 0, 72, 144, 0.1 }, { -72, 0, 0.1, 144 }, { 72, 0, 0.1, 144 } } do
		table.insert(list, P("SurveyString", Vector3.new(s[3], 0.1, s[4]), s[1], FLOOR + 2.6, s[2], { Color = "Survey" }))
	end
	return list
end)
pad(2)
speed(1)
build("B2", "Intake Frame", 580, function()
	local list = {
		Box("ApronFloor", -32, 32, -68, -48, G, G + 0.12, { Color = "Path", Material = Enum.Material.Concrete, Collide = false }),
		Box("ApronCurb", -32.5, -32, -68, -48, G, G + 0.8, { Color = "Steel" }),
		Box("ApronCurb", 32, 32.5, -68, -48, G, G + 0.8, { Color = "Steel" }),
	}
	for _, x in { -32, -14, 14, 32 } do
		for _, z in { -48, -28.5 } do
			table.insert(list, Box("CanopyColumn", x - 0.6, x + 0.6, z - 0.6, z + 0.6, G, G + 18, { Color = "Steel", Material = Enum.Material.Metal }))
		end
	end
	table.insert(list, Box("CanopyBeam", -32.6, 32.6, -48.6, -47.4, G + 18, G + 19, { Color = "Steel", Material = Enum.Material.Metal }))
	table.insert(list, Box("CanopyBeam", -32.6, 32.6, -29.1, -27.9, G + 18, G + 19, { Color = "Steel", Material = Enum.Material.Metal }))
	table.insert(list, Box("CanopyBeam", -32.6, -31.4, -48, -28.5, G + 18, G + 19, { Color = "Steel", Material = Enum.Material.Metal }))
	table.insert(list, Box("CanopyBeam", 31.4, 32.6, -48, -28.5, G + 18, G + 19, { Color = "Steel", Material = Enum.Material.Metal }))
	return list
end, function()
	return scaffold(0, -48, 64, 20, G, 18)
end)
telescope(1)
refinery(1)
pad(3)
speed(2)
tractor(1)
build("B3", "Foyer Shell", 850, function()
	return concat(
		Wall("FoyerFront", -15, -27.5, 15, -27.5, G, G + 20, { 0, DOOR_W, DOOR_H }),
		Wall("FoyerSide", -14.5, -27, -14.5, -19, G, G + 20), -- starts behind the front wall, no overlap
		Wall("FoyerSide", 14.5, -27, 14.5, -19, G, G + 20),
		{
			Slab("FoyerRoof", -15, 15, -28, -19, G + 21, { Color = "Steel", Material = Enum.Material.Metal }),
			P("FoyerSign", Vector3.new(14, 3, 0.5), 0, G + 16, -28.3, { Color = "Accent" }),
			P("FoyerDoor", Vector3.new(0.4, 13, 4), -6.3, G + 6.5, -25.4, { Color = "Steel", HD = true }),
			P("FoyerDoor", Vector3.new(0.4, 13, 4), 6.3, G + 6.5, -25.4, { Color = "Steel", HD = true }),
			-- the canopy roof over the rear pads: plaster sides, a glass skylight over the aisle
			Box("CanopyRoof", -32.6, -8, -48.6, -28, G + 19, G + 20, { Color = "Plaster" }),
			Box("CanopyRoof", 8, 32.6, -48.6, -28, G + 19, G + 20, { Color = "Plaster" }),
			Box("CanopySkylight", -8, 8, -48.6, -28, G + 19.2, G + 19.8, { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.4 }),
		}
	)
end, function()
	return scaffold(0, -23.5, 30, 9, G, 20)
end)
vault(1)
shield(1)
alarm(1)
telescope(2)
build("B4", "Rotunda Shell", 1200, function()
	local list = {}
	for _, dir in FACE_ORDER do
		local door = (dir == "S" or dir == "E" or dir == "W" or dir == "NW" or dir == "NE") and { DOOR_W, DOOR_H } or nil
		for _, p in rotundaFace("RotundaWall", dir, G, U, door) do
			table.insert(list, p)
		end
	end
	-- NW / NE doorways to the Research Lab and the Control Room: closed by a panel until the
	-- room is built (GameServer hides it then; stages can only add parts)
	table.insert(list, doorPlug("LabDoorPlug", "NW"))
	table.insert(list, doorPlug("ControlDoorPlug", "NE"))
	-- dark steel ribs at the 8 corners, full height to the roof
	local vr = APO / math.cos(math.rad(22.5)) - 0.6
	for i = 0, 7 do
		local a = math.rad(-67.5 + i * 45)
		table.insert(list, Box("RotundaRib", RC.X + math.cos(a) * vr - 0.8, RC.X + math.cos(a) * vr + 0.8, RC.Z + math.sin(a) * vr - 0.8, RC.Z + math.sin(a) * vr + 0.8, G, R - 0.1, { Color = "Steel", Material = Enum.Material.Metal }))
	end
	table.insert(list, Ball("HallLamp", 2, RC.X, U - 2.5, RC.Z, { Color = RGB(255, 230, 180), Material = Enum.Material.Neon, Light = 40 }))
	return list
end, function()
	return concat(scaffold(RC.X, RC.Z, 52, 52, G, 22), crane(-40, -20, 60, RC.X, RC.Z))
end)
pad(4)
speed(3)
refinery(2)
uplink(1)
build("B5", "Stair and Gallery", 2400, function()
	return concat(stairCore(), rotundaFloor("GalleryFloor", U), liftPad("LiftPadG", G), liftPad("LiftPadU", U))
end, function()
	return scaffold(11, 7, 14, 14, G, 44)
end)
vault(2)
shield(2)
telescope(3)
tractor(2)
build("B6", "Upper Floor Structure", 3800, function()
	local list = {}
	for _, dir in FACE_ORDER do
		local opts = dir == "S" and { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.35 } or nil
		local door = dir == "NW" and { DOOR_W, DOOR_H } or nil -- to the Planetarium bridge
		for _, p in rotundaFace(dir == "S" and "GalleryWindow" or "GalleryWall", dir, U, R, door, opts) do
			table.insert(list, p)
		end
	end
	return concat(list, rotundaFloor("RoofDeck", R, { Color = "Steel", Material = Enum.Material.Metal }), roofParapet(), liftPad("LiftPadR", R))
end, function()
	return concat(scaffold(RC.X, RC.Z, 52, 52, U, 26), crane(-40, -20, 70, RC.X, RC.Z))
end)
pad(5)
speed(4)
refinery(3)
alarm(2)
build("B7", "Refinery Wing", 5800, function()
	return concat(wing("Refinery", 1), {
		P("RefineryPipe", Vector3.new(20, 0.8, 0.8), 52, G + 10, 15, { Color = "Steel", HD = true }),
		P("RefineryPipe", Vector3.new(16, 0.8, 0.8), 56, G + 10, -13, { Color = "Steel", HD = true }),
	})
end, function()
	return concat(scaffold(52, 1, 32, 38, G, 22), crane(52, -30, 40, 52, 1))
end)
vault(3)
uplink(2)
telescope(4)
shield(3)
build("B8", "Vault Wing", 8900, function()
	return concat(wing("Vault", -1), {
		P("VaultHeavyDoor", Vector3.new(0.8, 10, 10), -38.2, G + 5.5, -2, { Color = "Metal", Shape = CYL, Collide = true }),
	})
end, function()
	return concat(scaffold(-52, 1, 32, 38, G, 22), crane(-52, -30, 40, -52, 1))
end)
pad(6)
speed(5)
refinery(4)
tractor(3)
build("B9", "Upper Planetarium", 14000, function()
	local list = concat(
		Wall("PlanetariumWall", -70, 28.5, -28, 28.5, U, U + 20),
		Wall("PlanetariumWall", -70, 67.5, -28, 67.5, U, U + 20),
		Wall("PlanetariumWall", -69.5, 28, -69.5, 68, U, U + 20),
		Wall("PlanetariumWall", -28.5, 28, -28.5, 68, U, U + 20, { 35 - 48, DOOR_W, DOOR_H }), -- door at z = 35
		{
			Slab("PlanetariumFloor", -70, -28, 28, 68, U, { Color = "Concrete" }),
			Slab("PlanetariumRoof", -70, -28, 28, 68, U + 21, { Color = "Steel", Material = Enum.Material.Metal }),
			Ball("PlanetariumDome", 30, -49, U + 21, 48, { Color = "Copper", Material = Enum.Material.Metal }),
			P("GallerySign", Vector3.new(12, 2.4, 0.3), -49, U + 12, 66.8, { Color = "Dark" }),
		},
		bridgeToPlanetarium()
	)
	for _, c in { { -69, 29 }, { -29, 29 }, { -69, 67 }, { -29, 67 } } do
		table.insert(list, Box("PlanetariumColumn", c[1] - 1, c[1] + 1, c[2] - 1, c[2] + 1, G, U - 1, { Color = "Steel", Material = Enum.Material.Metal }))
	end
	return list
end, function()
	return concat(scaffold(-49, 48, 42, 40, G, 42), crane(-20, 60, 60, -49, 48))
end)
telescope(5)
alarm(3)
shield(4)
vault(4)
-- Research Lab (Phase 4): the ground floor under the Planetarium, walled in. The pods fill
-- in (GameServer lights LabPod1..N) as research is done; the terminal opens the Lab menu.
build("Lab", "Research Lab", 118400, function()
	local list = concat(
		-- 0.1 in from the Planetarium columns' faces, so they don't z-fight
		-- entered from the hall's NW door through a short corridor (mikey, 2026-12-05: from
		-- inside the observatory); no outside door any more
		Wall("LabWall", -69.9, 28.6, -28.1, 28.6, G, U),
		Wall("LabWall", -69.9, 67.4, -28.1, 67.4, G, U),
		Wall("LabWall", -69.4, 28.1, -69.4, 67.9, G, U),
		Wall("LabWall", -28.6, 28.1, -28.6, 67.9, G, U, { 37.4 - 48, 14.8, DOOR_H }), -- z 30..44.8, where the corridor meets it
		sideCorridor("NW", -28.1),
		{
			Box("LabFloor", -69, -29, 29, 67, G, G + 0.15, { Color = "Plaster" }),
			Box("LabBench", -40, -32, 40, 58, G, G + 3.5, { Color = "Plaster", Collide = true }),
			P("LabBenchTop", Vector3.new(8.4, 0.3, 18.4), -36, G + 3.65, 49, { Color = "Steel" }),
			P("LabTerminal", Vector3.new(6, 5, 1.5), -49, G + 2.5, 64, { Color = "Dark", Collide = true }),
			P("LabScreen", Vector3.new(5, 3, 0.2), -49, G + 3, 63.2, { Color = "Accent", Material = Enum.Material.Neon }),
			P("LabSign", Vector3.new(12, 2.4, 0.3), -28, G + 16.5, 37.4, { Color = "Accent", Rot = CFrame.Angles(0, math.rad(90), 0) }),
			Ball("LabLamp", 2, -49, U - 2.5, 48, { Color = RGB(220, 240, 255), Material = Enum.Material.Neon, Light = 40 }),
		}
	)
	for i, z in { 36, 44, 52, 60 } do
		table.insert(list, Cyl("LabPodBase", 1, 4, -63, G, z, { Color = "Steel", Collide = true }))
		table.insert(list, Cyl("LabPod" .. i, 6, 3, -63, G + 1, z, { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.4 }))
	end
	return list
end, function()
	return scaffold(-49, 48, 42, 40, G, 22)
end)
build("B10", "Control Room and Dish Tower", 390600, function()
	local list = concat(
		-- entered from the hall's NE door through a short corridor (mikey, 2026-12-05), like the Lab
		Wall("ControlWall", 28, 26.5, 66, 26.5, G, U),
		Wall("ControlWall", 28, 63.5, 66, 63.5, G, U),
		Wall("ControlWall", 28.5, 26, 28.5, 64, G, U, { 36.1 - 45, 16.4, DOOR_H }), -- z 27.9..44.3, where the corridor meets it
		sideCorridor("NE", 28),
		Wall("ControlWall", 65.5, 26, 65.5, 64, G, U),
		{
			Slab("ControlRoof", 27.9, 66.1, 25.9, 64.1, U, { Color = "Steel", Material = Enum.Material.Metal }),
			Box("ControlDeck", 30, 56, 28, 50, U, U + 12, { Color = "Plaster" }),
			P("ControlDeckWindows", Vector3.new(24, 4, 0.4), 43, U + 7, 27.8, { Color = "Glass", Material = Enum.Material.Glass, Transparency = 0.35 }),
			Slab("DishTowerTop", 53, 65, 59, 71, G + 54.5, { Color = "Steel", Material = Enum.Material.Metal }),
		}
	)
	for _, c in { { 54, 60 }, { 64, 60 }, { 54, 70 }, { 64, 70 } } do
		table.insert(list, Box("DishTowerLeg", c[1] - 0.6, c[1] + 0.6, c[2] - 0.6, c[2] + 0.6, G, G + 54, { Color = "Steel", Material = Enum.Material.Metal }))
	end
	return list
end, function()
	return concat(scaffold(47, 45, 38, 38, G, 22), crane(18, 60, 50, 47, 45))
end)
pad(7)
speed(6)
refinery(5)
uplink(3)
-- Collar round the dome's base: a ring of 24 segments, not a solid disc, so the roof deck
-- inside the dome (stair opening, lift pad) stays visible. Odd segments sit 0.02 higher so
-- the overlapping ends don't z-fight.
local function domeCollar()
	local list = {}
	for i = 0, 23 do
		local a = math.rad(i * 15)
		local h = 1.5 + (i % 2) * 0.02
		local cf = CFrame.new(RC.X + math.cos(a) * 20.25, R + h / 2, RC.Z + math.sin(a) * 20.25) * CFrame.Angles(0, -a, 0)
		table.insert(list, PC("DomeCollar", Vector3.new(1.5, h, 5.4), cf, { Color = "Steel", Material = Enum.Material.Metal }))
	end
	return list
end
build("B11", "Dome and Telescope", 2295000, function()
	return concat(domeCollar(), {
		Cyl("GreatPier", 6, 6, RC.X, R, RC.Z, { Color = "Dark", Collide = true }),
		P("GreatMount", Vector3.new(6, 4, 3), RC.X, R + 8, RC.Z, { Color = "Metal" }),
		PC("GreatTelescope", Vector3.new(30, 5, 5), DOME_TUBE, { Color = "Plaster", Shape = CYL }),
	})
end, function()
	return concat(scaffold(RC.X, RC.Z, 40, 40, R, 20), crane(-40, -20, 85, RC.X, RC.Z))
end)
telescope(6)
tractor(4)
alarm(4)
vault(5)
speed(7)
refinery(6)
shield(5)
pad(8)
telescope(7)
alarm(5)
speed(8)
refinery(7)
tractor(5)
telescope(8)
pad(9)
speed(9)
refinery(8)
telescope(9)
pad(10)
speed(10)
refinery(9)
pad(11)
pad(12)
telescope(10)
refinery(10)
-- Star Forge (Rebirth 5 wing, placeholder greybox, inside the Vault wing): fuse 3 comets of one rarity into a
-- Forged Star. Price: about 4 minutes of Rebirth 5 income (Progression v3 price rule)
build("Forge", "Star Forge", 200000000, function()
	-- against the west wing's outer wall, between the vault cell rows; the glowing core faces
	-- the wing's doorway (+X)
	local x, z = -61, 1
	return {
		Box("ForgeBase", x - 5, x + 5, z - 7, z + 7, G, G + 1, { Color = "Steel", Collide = true }),
		Box("ForgeBody", x - 4, x + 3, z - 5, z + 5, G + 1, G + 8, { Color = "Dark", Collide = true }),
		P("ForgeCore", Vector3.new(0.4, 4, 5), x + 3.2, G + 4, z, { Color = RGB(255, 140, 40), Material = Enum.Material.Neon }),
		Box("ForgeChimney", x - 3, x - 0.5, z - 1, z + 1.5, G + 8, G + 14, { Color = "Steel" }),
	}
end)
-- Forge levels (effects in Config.StarForge.Levels): a glowing band climbs the chimney
for lv = 1, 10 do
	level("Forge", "Forge", lv, "F", function()
		local y = G + 8 + lv * 0.55
		return { Box("ForgeBand", -64.1, -61.4, -0.1, 2.6, y - 0.2, y, { Color = RGB(255, 140, 40), Material = Enum.Material.Neon }) }
	end)
end
-- Orbital Ring (Rebirth 6 wing, placeholder greybox, inside the Refinery wing between the tank
-- rows): a plinth with a console and an upright ring of 10 segments facing the wing's doorway.
-- GameServer lights RingSeg1..10 as the delivery chain grows. Price: ~4 min of Rebirth 6 income.
local RING_X, RING_Z, RING_Y, RING_R = 53, -2, G + 9, 6
build("Ring", "Orbital Ring", 400000000, function()
	local list = {
		Cyl("RingPlinth", 1, 10, RING_X, G, RING_Z, { Color = "Steel", Collide = true }),
		P("RingPylon", Vector3.new(1.2, 3, 1.2), RING_X, G + 2.5, RING_Z, { Color = "Dark" }),
		P("RingCore", Vector3.new(1.6, 1.6, 1.6), RING_X, RING_Y, RING_Z, { Color = RGB(120, 200, 255), Material = Enum.Material.Neon, Shape = Enum.PartType.Ball }),
		P("RingConsole", Vector3.new(1.5, 3, 3), RING_X - 4, G + 2.5, RING_Z, { Color = "Metal", Collide = true }),
	}
	for i = 1, 10 do
		local a = math.rad((i - 1) * 36)
		local cf = CFrame.new(RING_X, RING_Y + math.cos(a) * RING_R, RING_Z + math.sin(a) * RING_R) * CFrame.Angles(a, 0, 0)
		table.insert(list, PC("RingSeg" .. i, Vector3.new(0.8, 0.8, 3.6), cf, { Color = "Steel", Material = Enum.Material.Metal }))
	end
	return list
end)
-- Ring levels (effects in Config.OrbitalRing.Levels): a small moon joins the ring's orbit per level
for lv = 1, 10 do
	level("Ring", "Ring", lv, "O", function()
		local a = math.rad((lv - 1) * 36 + 18)
		return { P("RingMoon", Vector3.new(0.9, 0.9, 0.9), RING_X, RING_Y + math.cos(a) * (RING_R + 1.4), RING_Z + math.sin(a) * (RING_R + 1.4), { Color = RGB(200, 230, 255), Material = Enum.Material.Neon, Shape = Enum.PartType.Ball }) }
	end)
end
-- Deep Vault (Rebirth 7, placeholder greybox, in the front-left yard beside the west wing): an
-- armoured bunker with a round vault door facing the pads. GameServer adds the door's prompt and
-- lights DeepSlot1..8 for banked comets. Price: ~5 min of Rebirth 7 income.
local DV_X, DV_Z = -58, -36
build("Deep", "Deep Vault", 500000000, function()
	local door = CFrame.new(DV_X + 7.5, FLOOR + 5.8, DV_Z)
	local list = {
		Box("DeepBase", DV_X - 10, DV_X + 10, DV_Z - 8, DV_Z + 8, FLOOR, FLOOR + 1, { Color = "Steel" }),
		Box("DeepBody", DV_X - 8, DV_X + 7, DV_Z - 6, DV_Z + 6, FLOOR + 1, FLOOR + 13, { Color = "Dark" }),
		Box("DeepRoof", DV_X - 9, DV_X + 8, DV_Z - 7, DV_Z + 7, FLOOR + 13, FLOOR + 14, { Color = "Steel", Material = Enum.Material.Metal }),
		PC("DeepDoorFrame", Vector3.new(0.6, 9.4, 9.4), door, { Color = "Accent", Shape = CYL }),
		PC("DeepDoor", Vector3.new(1, 8, 8), door * CFrame.new(0.3, 0, 0), { Color = "Metal", Material = Enum.Material.Metal, Shape = CYL, Collide = true }),
		PC("DeepWheel", Vector3.new(0.4, 0.6, 4.4), door * CFrame.new(0.95, 0, 0), { Color = "Steel" }),
		PC("DeepWheel", Vector3.new(0.4, 4.4, 0.6), door * CFrame.new(0.95, 0, 0), { Color = "Steel" }),
	}
	-- one lamp per vault slot, in a row above the door
	for i = 1, 8 do
		table.insert(list, P("DeepSlot" .. i, Vector3.new(0.4, 0.8, 0.8), DV_X + 7.2, FLOOR + 11.6, DV_Z - 4.9 + (i - 1) * 1.4, { Color = "Steel" }))
	end
	return list
end)
-- Deep Vault levels (effects in Config.DeepVault.Levels): a gold stud joins the roof edge per level
for lv = 1, 10 do
	level("Deep", "Deep Vault", lv, "DV", function()
		return { P("DeepBand", Vector3.new(0.8, 0.4, 0.8), DV_X + 7.6, FLOOR + 14.2, DV_Z - 6.3 + lv * 1.15, { Color = RGB(255, 200, 80), Material = Enum.Material.Neon }) }
	end)
end
table.insert(Stages, { Id = "Rebirth", Name = "Rebirth", Spot = "Rebirth", Kind = "Rebirth", Prereq = lastBuild, Build = function()
	local x, z = 30, -84
	return {
		Box("PortalFloor", x - 5, x + 5, z - 3, z + 3, FLOOR, FLOOR + 0.6, { Color = "Steel" }),
		Box("PortalFrame", x - 4.5, x - 3.5, z - 0.5, z + 0.5, FLOOR + 0.6, FLOOR + 9.6, { Color = "Metal" }),
		Box("PortalFrame", x + 3.5, x + 4.5, z - 0.5, z + 0.5, FLOOR + 0.6, FLOOR + 9.6, { Color = "Metal" }),
		Box("PortalLintel", x - 4.5, x + 4.5, z - 0.5, z + 0.5, FLOOR + 9.6, FLOOR + 10.6, { Color = "Metal" }),
		P("PortalField", Vector3.new(7, 9, 0.3), x, FLOOR + 5.1, z, { Color = "Purple", Material = Enum.Material.Neon, Transparency = 0.45 }),
	}
end })

BaseBuild.Stages = Stages
BaseBuild.ById = {}
for i, stage in Stages do
	stage.Index = i
	stage.Steps = 1
	BaseBuild.ById[stage.Id] = stage
end

-- Progression v3 tiers (mikey, 2026-12-05): steps past the core build need rebirths. Tier 0
-- ends at the Upper Planetarium (B9), Observatory Lv 25 and 8 pads, where Rebirth unlocks.
-- A tiered step whose old prerequisite is a later-tier building waits for its own tier's
-- building instead. Saves keep anything already built or levelled.
local TIERS = {
	{ Building = "Lab", Steps = { "Lab", "Pad9", "Speed7", "Telescope6", "Refinery5", "Tractor4", "Alarm4", "Vault5" } },
	{ Building = "B10", Steps = { "B10", "Pad10", "Speed8", "Telescope7", "Refinery6", "Uplink3", "Shield5", "Alarm5" } },
	{ Building = "B11", Steps = { "B11", "Pad11", "Speed9", "Telescope8", "Refinery7", "Refinery8", "Tractor5" } },
	{ Building = "B11", Steps = { "Pad12", "Speed10", "Telescope9", "Telescope10", "Refinery9", "Refinery10" } },
	{ Building = "Forge", Steps = { "Forge", "Forge1", "Forge2", "Forge3", "Forge4", "Forge5", "Forge6", "Forge7", "Forge8", "Forge9", "Forge10" } },
	{ Building = "Ring", Steps = { "Ring", "Ring1", "Ring2", "Ring3", "Ring4", "Ring5", "Ring6", "Ring7", "Ring8", "Ring9", "Ring10" } },
	{ Building = "Deep", Steps = { "Deep", "DeepVault1", "DeepVault2", "DeepVault3", "DeepVault4", "DeepVault5", "DeepVault6", "DeepVault7", "DeepVault8", "DeepVault9", "DeepVault10" } },
}
local tierOf = {}
for tier, def in TIERS do
	for _, id in def.Steps do
		local stage = BaseBuild.ById[id]
		assert(stage, "Progression tier lists an unknown step: " .. id)
		stage.MinRebirths = tier
		tierOf[id] = tier
	end
end
for tier, def in TIERS do
	for _, id in def.Steps do
		local stage = BaseBuild.ById[id]
		if id ~= def.Building and stage.Prereq and (tierOf[stage.Prereq] or 0) > tier then
			stage.Prereq = def.Building
		end
	end
end
BaseBuild.ById.Rebirth.Prereq = "B9"

-- Queries (pure functions of saved data) -----------------------------------------

-- Set by GameServer: function(data): boolean
BaseBuild.CanRebirth = function(_data)
	return false
end

function BaseBuild.SystemLevel(data, system: string): number
	if system == "Speed" then
		return data.SpeedLevel or 0
	end
	return (data.Upgrades and data.Upgrades[system]) or 0
end

-- How many of the stage's steps are built (0 or 1)
function BaseBuild.Progress(data, stage): number
	if stage.Kind == "Build" then
		return (data.Built and data.Built[stage.Id]) and 1 or 0
	elseif stage.Kind == "Pad" then
		return (data.Pads or 1) >= stage.Pad and 1 or 0
	elseif stage.Kind == "System" then
		local lv = BaseBuild.SystemLevel(data, stage.System)
		return math.clamp(lv - stage.From + 1, 0, stage.Steps)
	end
	return (BaseBuild.IsAvailable(data, stage) and BaseBuild.CanRebirth(data)) and 1 or 0
end

function BaseBuild.IsComplete(data, stage): boolean
	if stage.Kind == "Rebirth" then
		return false
	end
	return BaseBuild.Progress(data, stage) >= stage.Steps
end

function BaseBuild.IsAvailable(data, stage): boolean
	if (data.Rebirths or 0) < (stage.MinRebirths or 0) then
		return false
	end
	local pre = stage.Prereq and BaseBuild.ById[stage.Prereq]
	return pre == nil or BaseBuild.IsComplete(data, pre)
end

-- Why a stage can't be bought yet, for the player
function BaseBuild.LockReason(data, stage): string
	if (data.Rebirths or 0) < (stage.MinRebirths or 0) then
		return ("%s unlocks at Rebirth %d."):format(stage.Name, stage.MinRebirths)
	end
	local pre = stage.Prereq and BaseBuild.ById[stage.Prereq]
	return ("Build %s at your observatory first to unlock %s."):format(pre and pre.Name or "more", stage.Name)
end

-- A building shows its scaffold while it is the next thing to build
function BaseBuild.ShowScaffold(data, stage): boolean
	return stage.Kind == "Build" and stage.Scaffold ~= nil and BaseBuild.Progress(data, stage) == 0 and BaseBuild.IsAvailable(data, stage)
end

-- The stage that covers a system's level (Speed/Telescope/...: level L; Pads: pad N)
function BaseBuild.StageForLevel(system: string, lv: number)
	for _, stage in Stages do
		if system == "Pads" and stage.Kind == "Pad" and stage.Pad == lv then
			return stage
		elseif stage.Kind == "System" and stage.System == system and lv >= stage.From and lv <= stage.To then
			return stage
		end
	end
	return nil
end

-- The next buy buttons to show: the first `max` available, unfinished stages in build order
-- (never two on the same spot), plus the Rebirth button whenever the player can rebirth.
-- floorOnly: just the observatory steps, for the floor buttons (mikey, 2026-12-05: personal
-- upgrades - Speed, pads, Telescope, Refinery, Tractor, Rebirth - are bought only in the
-- Upgrades tab; buildings and these four observatory systems stay on the floor).
local FLOOR_SYSTEMS = { Vault = true, Uplink = true, Alarm = true, ShieldGen = true }
function BaseBuild.ActiveStages(data, max: number?, floorOnly: boolean?)
	local out = {}
	local usedSpots = {}
	local rebirth = nil
	for _, stage in Stages do
		if floorOnly and not (stage.Kind == "Build" or (stage.Kind == "System" and FLOOR_SYSTEMS[stage.System])) then
			continue
		elseif stage.Kind == "Rebirth" then
			if BaseBuild.Progress(data, stage) > 0 then
				rebirth = stage
			end
		elseif #out < (max or 3) and not usedSpots[stage.Spot] and not BaseBuild.IsComplete(data, stage) and BaseBuild.IsAvailable(data, stage) then
			usedSpots[stage.Spot] = true
			table.insert(out, stage)
		end
	end
	if rebirth then
		table.insert(out, rebirth)
	end
	return out
end

-- Quick Rebuild research: build the first `count` steps of the core build (no rebirth needed)
-- in build order. Only ever raises levels and pads.
function BaseBuild.ApplyStart(data, count: number)
	data.Built = data.Built or {}
	data.Upgrades = data.Upgrades or {}
	local done = 0
	for _, stage in Stages do
		if done >= count then
			break
		elseif stage.Kind == "Rebirth" or (stage.MinRebirths or 0) > 0 then
			continue
		end
		done += 1
		if stage.Kind == "Build" then
			data.Built[stage.Id] = true
		elseif stage.Kind == "Pad" then
			data.Pads = math.max(data.Pads or 1, stage.Pad)
		elseif stage.System == "Speed" then
			data.SpeedLevel = math.max(data.SpeedLevel or 0, stage.To)
		elseif stage.Kind == "System" then
			data.Upgrades[stage.System] = math.max(data.Upgrades[stage.System] or 0, stage.To)
		end
	end
end

-- Save migration to the v2 building: upgrade levels and pads are kept, and every building
-- up to the player's furthest progress counts as built (v1 building ids are dropped).
BaseBuild.VERSION = 2
function BaseBuild.Migrate(data): boolean
	if (data.BuildVersion or 0) >= BaseBuild.VERSION then
		return false
	end
	data.Built = {}
	local furthest = 0
	for i, stage in Stages do
		if (stage.Kind == "System" or stage.Kind == "Pad") and BaseBuild.Progress(data, stage) > 0 then
			furthest = i
		end
	end
	for i, stage in Stages do
		if stage.Kind == "Build" and i < furthest then
			data.Built[stage.Id] = true
		end
	end
	data.BuildVersion = BaseBuild.VERSION
	return true
end

return BaseBuild
