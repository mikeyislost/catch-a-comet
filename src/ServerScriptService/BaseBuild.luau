-- BaseBuild (ModuleScript in ServerScriptService)
-- The expanding tycoon observatory (Eli's design plan, 2026-12-04, greybox pass).
-- 47 ordered build stages. Each stage knows its buy-button spot, price or the system
-- levels it covers, its prerequisite, and the greybox pieces it adds. GameServer
-- decides what is built from saved data; this module describes and answers queries.
--
-- Plot-local coordinates: x = right, z = back, -Z faces the crater. The lot is 90 x 90
-- and the floor's top surface is at y = 1.
--
-- Stage kinds:
--   Build   - bought once for Price (saved in data.Built[Id])
--   Pad     - comet pad N (data.Pads >= N)
--   System  - levels From..To of an existing upgrade; each level adds Build(step)
--   Rebirth - the portal and button appear once the player can rebirth

local BaseBuild = {}

local RGB = Color3.fromRGB
local UP = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's X axis upright

BaseBuild.Palette = {
	Floor = RGB(58, 62, 90), -- dark violet-blue slate
	Metal = RGB(200, 204, 216), -- cool light-grey shell
	Dark = RGB(46, 50, 70), -- charcoal-blue structure
	Path = RGB(84, 88, 116),
	Glass = RGB(170, 210, 240),
	Fluid = RGB(235, 190, 80),
	Warn = RGB(230, 70, 70),
	Purple = RGB(170, 100, 255),
	-- "Accent" is resolved by GameServer to the plot's trim colour (cosmetics recolour it)
}

local FLOOR = 1 -- top of the lot slab
BaseBuild.FLOOR = FLOOR
BaseBuild.CORE = Vector3.new(18, 0, 13) -- observatory core deck centre (22 x 22)
BaseBuild.TOWER = Vector3.new(18, 0, 16) -- tower centre; the dome mesh sits on top
BaseBuild.DECK_TOP = 3
BaseBuild.TOWER_TOP = 14
-- The lot is 180 x 180 since 2026-12-05 (7 players). The stages below are still the 90-stud
-- greybox, sitting in the middle, until Eli's v2 whole-building plan replaces them.
BaseBuild.DEPOSIT = Vector3.new(0, 0, -78) -- at the front of the lot, so the carry from the crater is short
BaseBuild.SIGN = Vector3.new(0, 30, -88)
BaseBuild.SHIELD_SIZE = 260 -- ShieldBubble diameter, covers the 180 x 180 lot

-- Comet pads: 3 x 4 grid in the west yard, Pad1 nearest the deposit
BaseBuild.PadPositions = {
	Vector3.new(-12, 0, -22), Vector3.new(-24, 0, -22), Vector3.new(-36, 0, -22),
	Vector3.new(-12, 0, -10), Vector3.new(-24, 0, -10), Vector3.new(-36, 0, -10),
	Vector3.new(-12, 0, 2), Vector3.new(-24, 0, 2), Vector3.new(-36, 0, 2),
	Vector3.new(-12, 0, 14), Vector3.new(-24, 0, 14), Vector3.new(-36, 0, 14),
}

-- Buy-button spots: open floor next to what each button builds. Stages of the same
-- system share a spot (they are never shown together because of their prerequisites).
BaseBuild.Spots = {
	Vector3.new(-10, 0, -34), -- 1 front, left of the deposit (Speed)
	Vector3.new(-22, 0, -34), -- 2 front yard
	Vector3.new(-34, 0, -34), -- 3 front yard corner
	Vector3.new(10, 0, -34), -- 4 front, right of the deposit
	Vector3.new(22, 0, -34), -- 5 front right
	Vector3.new(0, 0, -24), -- 6 centre aisle
	Vector3.new(0, 0, -14), -- 7 centre aisle
	Vector3.new(0, 0, -4), -- 8 centre aisle
	Vector3.new(0, 0, 6), -- 9 centre aisle, by the core deck
	Vector3.new(0, 0, 16), -- 10 centre aisle, telescope side
	Vector3.new(12, 0, -22), -- 11 east field
	Vector3.new(22, 0, -22), -- 12 east field, by the shield generator
	Vector3.new(14, 0, -8), -- 13 in front of the core deck
	Vector3.new(22, 0, -4), -- 14 in front of the core deck
	Vector3.new(37, 0, 10), -- 15 by the vault
	Vector3.new(37, 0, 20), -- 16 by the refinery
	Vector3.new(-12, 0, 26), -- 17 back yard, by the gallery
	Vector3.new(-24, 0, 26), -- 18 back yard
	Vector3.new(-36, 0, 26), -- 19 back yard
	Vector3.new(-14, 0, 38), -- 20 back yard, by the portal
}

-- Comet Index gallery plinths (two rows of three), shown once the Gallery is built
BaseBuild.PlinthPositions = {
	Vector3.new(1, 0, 32), Vector3.new(7, 0, 32), Vector3.new(13, 0, 32),
	Vector3.new(1, 0, 37), Vector3.new(7, 0, 37), Vector3.new(13, 0, 37),
}
BaseBuild.GALLERY_FLOOR = 2.2

-- Piece spec helpers -------------------------------------------------------------

local function P(name: string, size: Vector3, x: number, y: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	return {
		Name = name,
		Size = size,
		CF = CFrame.new(x, y, z) * (opts.Rot or CFrame.identity),
		Color = opts.Color or "Metal",
		Material = opts.Material,
		Shape = opts.Shape,
		Transparency = opts.Transparency,
		Collide = opts.Collide,
		Light = opts.Light,
	}
end

-- Upright cylinder: base at y, given height and diameter
local function Cyl(name: string, height: number, diameter: number, x: number, base: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Shape = Enum.PartType.Cylinder
	opts.Rot = (opts.Rot or CFrame.identity) * UP
	return P(name, Vector3.new(height, diameter, diameter), x, base + height / 2, z, opts)
end

local function Ball(name: string, d: number, x: number, y: number, z: number, o: { [string]: any }?)
	local opts = o or {}
	opts.Shape = Enum.PartType.Ball
	return P(name, Vector3.new(d, d, d), x, y, z, opts)
end

-- Floor slab sitting on the lot: top surface at FLOOR + t
local function Slab(name: string, w: number, d: number, x: number, z: number, t: number?, o: { [string]: any }?)
	local opts = o or {}
	opts.Color = opts.Color or "Floor"
	opts.Material = opts.Material or Enum.Material.Slate
	opts.Collide = true
	local th = t or 1
	return P(name, Vector3.new(w, th, d), x, FLOOR + th / 2, z, opts)
end

-- Wall standing on `base`; rotY 90 runs it along z
local function Wall(name: string, w: number, h: number, thick: number, x: number, z: number, base: number, rotY: number?, o: { [string]: any }?)
	local opts = o or {}
	opts.Color = opts.Color or "Metal"
	opts.Material = opts.Material or Enum.Material.SmoothPlastic
	opts.Collide = true
	opts.Rot = CFrame.Angles(0, math.rad(rotY or 0), 0)
	return P(name, Vector3.new(w, h, thick), x, base + h / 2, z, opts)
end

local function glass(transparency: number?)
	return { Color = "Glass", Material = Enum.Material.Glass, Transparency = transparency or 0.45 }
end

local C = BaseBuild.CORE
local T = BaseBuild.TOWER
local TOP = BaseBuild.TOWER_TOP
local DECK = BaseBuild.DECK_TOP

-- Telescope tube on the core deck, pointing at the crater (-Z) and tilted 35 degrees up
local TELE_CF = CFrame.new(C.X, DECK + 4.5, 5) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(35))
local TELE_DIR = TELE_CF.RightVector
BaseBuild.TELESCOPE_CF = TELE_CF

-- Refinery tank grid (6 tanks) on the refinery floor (x 26..44, z 28..44, top y = 2)
local TANKS = {
	Vector3.new(30, 0, 32), Vector3.new(35, 0, 32), Vector3.new(40, 0, 32),
	Vector3.new(30, 0, 39), Vector3.new(35, 0, 39), Vector3.new(40, 0, 39),
}
local function tank(i: number)
	local p = TANKS[i]
	return {
		Cyl("RefineryTank", 7, 4, p.X, 2, p.Z, glass()),
		Cyl("RefineryFluid", 5, 3.2, p.X, 2.2, p.Z, { Color = "Fluid" }),
		Cyl("RefineryCap", 0.6, 4.4, p.X, 9, p.Z, { Color = "Dark" }),
	}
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

-- Speed: one painted sprint stripe per level along the centre aisle
local function speedStripe(level: number)
	local z = -24 + (level - 1) * 5.2
	return P("SpeedStripe", Vector3.new(1.2, 0.08, 3.6), -4.5, FLOOR + 0.14, z, { Color = "Accent", Material = level >= 10 and Enum.Material.Neon or Enum.Material.SmoothPlastic })
end
local function speedStage(id, name, spot, from, to, prereq)
	return { Id = id, Name = name, Spot = spot, Kind = "System", System = "Speed", From = from, To = to, Prereq = prereq, Build = function(step)
		return { speedStripe(from + step - 1) }
	end }
end

local function padStage(n: number, spot: number, prereq: string?)
	local pos = BaseBuild.PadPositions[n]
	return {
		Id = "Pad" .. n,
		Name = "Comet Pad " .. n,
		Spot = spot,
		Kind = "Pad",
		Pad = n,
		Prereq = prereq,
		Build = function()
			return { Slab("YardTile", 11.6, 11.6, pos.X, pos.Z, 0.3, { Color = "Path" }) }
		end,
	}
end

local function turret(x: number, z: number)
	return {
		Cyl("TurretBase", 4, 3.5, x, FLOOR, z, { Color = "Dark" }),
		P("TurretHead", Vector3.new(3, 2, 3), x, FLOOR + 5, z, { Color = "Metal" }),
	}
end

local function tilted(degrees: number)
	return CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(degrees))
end

-- Stage definitions --------------------------------------------------------------

BaseBuild.Stages = {
	{ Id = "EntryDeck", Name = "Entry Deck", Spot = 4, Kind = "Build", Price = 100, Build = function()
		return {
			Slab("EntryDeck", 22, 4, 0, -43, 0.3, { Color = "Path" }),
			Slab("Aisle", 6, 50, 0, -2, 0.1, { Color = "Path" }),
			Cyl("EntryLampPost", 4, 0.5, -10, FLOOR, -43, { Color = "Dark" }),
			Cyl("EntryLampPost", 4, 0.5, 10, FLOOR, -43, { Color = "Dark" }),
			Ball("EntryLamp", 1, -10, FLOOR + 4.5, -43, { Color = RGB(255, 225, 160), Material = Enum.Material.Neon, Light = 12 }),
			Ball("EntryLamp", 1, 10, FLOOR + 4.5, -43, { Color = RGB(255, 225, 160), Material = Enum.Material.Neon, Light = 12 }),
		}
	end },
	padStage(2, 2, "EntryDeck"),
	padStage(3, 3, "Pad2"),
	speedStage("Speed1", "Speed I", 1, 1, 2, "Pad3"),
	{ Id = "Plinth", Name = "Observatory Plinth", Spot = 9, Kind = "Build", Price = 650, Prereq = "Speed1", Build = function()
		return {
			Slab("CoreDeck", 22, 22, C.X, C.Z, DECK - FLOOR, { Color = "Dark", Material = Enum.Material.Concrete }),
			P("CoreTrim", Vector3.new(22.2, 0.15, 0.5), C.X, DECK + 0.05, C.Z - 10.8, { Color = "Accent" }),
			Wall("CoreStep", 6, 1, 3, C.X, C.Z - 12.5, FLOOR, 0, { Color = "Dark", Material = Enum.Material.Concrete }),
		}
	end },
	{ Id = "Tele1", Name = "Telescope I", Spot = 10, Kind = "System", System = "Telescope", From = 1, To = 2, Prereq = "Plinth", Build = function(step)
		if step == 1 then
			return { Cyl("ScopePier", 3.5, 2.4, C.X, DECK, 5, { Color = "Dark" }) }
		end
		return { P("Telescope", Vector3.new(10, 2, 2), 0, 0, 0, { Rot = TELE_CF, Color = "Dark", Shape = Enum.PartType.Cylinder }) }
	end },
	padStage(4, 7, "Pad3"),
	{ Id = "Tower", Name = "Tower Shell", Spot = 8, Kind = "Build", Price = 900, Prereq = "Tele1", Build = function()
		return {
			Cyl("TowerShell", TOP - DECK, 10, T.X, DECK, T.Z, { Color = "Metal", Collide = true }),
			Cyl("TowerBase", 1, 11, T.X, DECK, T.Z, { Color = "Dark" }),
			Wall("TowerDoor", 3, 5, 0.4, T.X, T.Z - 5, DECK, 0, { Color = "Dark" }),
		}
	end },
	{ Id = "Ref1", Name = "Refinery I", Spot = 16, Kind = "System", System = "Refinery", From = 1, To = 2, Prereq = "Tower", Build = function(step)
		if step == 1 then
			return concat({ Slab("RefineryFloor", 18, 16, 35, 36, 1, { Color = "Dark", Material = Enum.Material.Concrete }) }, tank(1))
		end
		return concat(tank(2), { P("RefineryPipe", Vector3.new(5, 0.7, 0.7), 32.5, 7.5, 32, { Color = "Dark" }) })
	end },
	padStage(5, 6, "Pad4"),
	speedStage("Speed2", "Speed II", 1, 3, 5, "Speed1"),
	{ Id = "Tele2", Name = "Telescope II", Spot = 10, Kind = "System", System = "Telescope", From = 3, To = 4, Prereq = "Tele1", Build = function(step)
		if step == 1 then
			return { Cyl("ScopeMount", 1.4, 3.2, C.X, DECK + 3.4, 5, { Color = "Metal" }) }
		end
		return { P("LensHousing", Vector3.new(1.2, 3, 3), 0, 0, 0, { Rot = TELE_CF * CFrame.new(5, 0, 0), Color = "Metal", Shape = Enum.PartType.Cylinder }) }
	end },
	{ Id = "Stairs", Name = "Stairs & Catwalk", Spot = 14, Kind = "Build", Price = 1500, Prereq = "Tower", Build = function()
		local list = {}
		for i = 1, 6 do
			local top = DECK + i * 1.2
			table.insert(list, P("Stair", Vector3.new(4, 1, 2), 26, top - 0.5, 5 + i * 2, { Color = "Dark", Collide = true }))
		end
		local walkY = DECK + 7.2
		table.insert(list, P("Landing", Vector3.new(4, 0.6, 5), 26, walkY - 0.3, 20.5, { Color = "Dark", Collide = true }))
		table.insert(list, P("Catwalk", Vector3.new(18, 0.6, 3), 19, walkY - 0.3, 24.5, { Color = "Dark", Collide = true }))
		table.insert(list, P("CatwalkRail", Vector3.new(18, 0.3, 0.3), 19, walkY + 1.2, 25.9, { Color = "Metal" }))
		return list
	end },
	{ Id = "Tractor1", Name = "Tractor I", Spot = 13, Kind = "System", System = "Tractor", From = 1, To = 2, Prereq = "Stairs", Build = function(step)
		if step == 1 then
			return { Cyl("BeamMast", 5, 0.7, 26, DECK, 4, { Color = "Metal" }) }
		end
		return { Cyl("BeamCoil", 1, 1.6, 26, DECK + 2, 4, { Color = "Dark" }), Cyl("BeamCoil", 1, 1.6, 26, DECK + 3.6, 4, { Color = "Dark" }) }
	end },
	padStage(6, 7, "Pad5"),
	{ Id = "Ref2", Name = "Refinery II", Spot = 16, Kind = "System", System = "Refinery", From = 3, To = 4, Prereq = "Ref1", Build = function(step)
		if step == 1 then
			return tank(3)
		end
		return concat(tank(4), { Cyl("SmokeStack", 12, 1.6, 43, 2, 43, { Color = "Dark" }) })
	end },
	{ Id = "Shield1", Name = "Shield I", Spot = 12, Kind = "System", System = "ShieldGen", From = 1, To = 1, Prereq = "Tower", Build = function()
		return {
			Slab("ShieldPlinth", 8, 8, 36, -22, 1.2, { Color = "Dark", Material = Enum.Material.Concrete }),
			Cyl("ShieldCore", 4, 2, 36, 2.2, -22, { Color = "Metal" }),
			Ball("ShieldLamp", 1.2, 36, 6.8, -22, { Color = RGB(110, 200, 255), Material = Enum.Material.Neon, Light = 10 }),
		}
	end },
	padStage(7, 9, "Pad6"),
	{ Id = "Tele3", Name = "Telescope III", Spot = 10, Kind = "System", System = "Telescope", From = 5, To = 6, Prereq = "Tele2", Build = function(step)
		if step == 1 then
			return { Cyl("UpperRing", 1, 11.2, T.X, TOP - 2, T.Z, { Color = "Dark" }) }
		end
		return { Cyl("UpperRingTrim", 0.3, 11.4, T.X, TOP - 0.3, T.Z, { Color = "Accent" }) }
	end },
	{ Id = "Gallery", Name = "Comet Index Gallery", Spot = 17, Kind = "Build", Price = 3000, Prereq = "Stairs", Build = function()
		return {
			Slab("GalleryFloor", 20, 14, 7, 35, 1.2, { Color = "Dark", Material = Enum.Material.Concrete }),
			Wall("GalleryWall", 20, 8, 1, 7, 41.5, 2.2, 0),
			Wall("GalleryWall", 14, 8, 1, -2.5, 35, 2.2, 90),
			Wall("GalleryWall", 14, 8, 1, 16.5, 35, 2.2, 90),
			P("GallerySign", Vector3.new(12, 2.4, 0.3), 7, 8, 40.85, { Color = "Dark" }),
			P("GalleryTrim", Vector3.new(20.2, 0.3, 0.3), 7, 10.3, 41, { Color = "Accent" }),
		}
	end },
	{ Id = "Vault1", Name = "Vault I", Spot = 15, Kind = "System", System = "Vault", From = 1, To = 2, Prereq = "Tower", Build = function(step)
		if step == 1 then
			local function dp()
				return { Color = "Dark", Material = Enum.Material.DiamondPlate }
			end
			return {
				Slab("VaultFloor", 14, 14, 34, -5, 1.2, { Color = "Dark", Material = Enum.Material.Concrete }),
				Wall("VaultWall", 14, 7, 1, 34, 1.5, 2.2, 0, dp()),
				Wall("VaultWall", 14, 7, 1, 40.5, -5, 2.2, 90, dp()),
				Wall("VaultWall", 14, 7, 1, 34, -11.5, 2.2, 0, dp()),
				Wall("VaultWall", 4, 7, 1, 27.5, -10, 2.2, 90, dp()),
				Wall("VaultWall", 4, 7, 1, 27.5, 0, 2.2, 90, dp()),
			}
		end
		return {
			P("VaultDoor", Vector3.new(0.6, 6, 6), 27.3, 5.4, -5, { Color = "Metal", Shape = Enum.PartType.Cylinder }),
			P("VaultLockRib", Vector3.new(0.3, 5, 0.4), 26.9, 5.4, -6.2, { Color = "Dark" }),
			P("VaultLockRib", Vector3.new(0.3, 5, 0.4), 26.9, 5.4, -3.8, { Color = "Dark" }),
		}
	end },
	padStage(8, 8, "Pad7"),
	{ Id = "Alarm1", Name = "Alarm I", Spot = 3, Kind = "System", System = "Alarm", From = 1, To = 2, Prereq = "Shield1", Build = function(step)
		if step == 1 then
			return turret(-41, -41)
		end
		return { Cyl("TurretSensor", 1, 1, -41, FLOOR + 6, -41, { Color = "Warn", Material = Enum.Material.Neon }) }
	end },
	{ Id = "Ref3", Name = "Refinery III", Spot = 16, Kind = "System", System = "Refinery", From = 5, To = 6, Prereq = "Ref2", Build = function(step)
		if step == 1 then
			return {
				P("RefineryRoof", Vector3.new(18, 0.6, 6), 35, 10, 32, { Color = "Dark" }),
				P("OutputPipe", Vector3.new(0.9, 0.9, 8), 27, 7, 35, { Color = "Dark" }),
			}
		end
		return concat(tank(5), tank(6))
	end },
	speedStage("Speed3", "Speed III", 1, 6, 8, "Speed2"),
	{ Id = "Tractor2", Name = "Tractor II", Spot = 13, Kind = "System", System = "Tractor", From = 3, To = 4, Prereq = "Tractor1", Build = function(step)
		if step == 1 then
			return { P("BeamDish", Vector3.new(0.4, 4, 4), 26, DECK + 5.6, 4, { Color = "Metal", Shape = Enum.PartType.Cylinder, Rot = tilted(50) }) }
		end
		return { Cyl("SideCoil", 2, 1, 24, DECK, 3, { Color = "Dark" }), Cyl("SideCoil", 2, 1, 28, DECK, 3, { Color = "Dark" }) }
	end },
	padStage(9, 7, "Pad8"),
	{ Id = "Facade", Name = "Upper Facade", Spot = 14, Kind = "Build", Price = 8000, Prereq = "Tele3", Build = function()
		return {
			Cyl("WindowBand", 2, 10.3, T.X, TOP - 5, T.Z, glass(0.2)),
			P("ServiceBalcony", Vector3.new(8, 0.5, 3), T.X, TOP - 5.25, T.Z - 6.4, { Color = "Dark", Collide = true }),
			P("BalconyRail", Vector3.new(8, 0.3, 0.3), T.X, TOP - 4.2, T.Z - 7.8, { Color = "Metal" }),
		}
	end },
	{ Id = "Tele4", Name = "Telescope IV", Spot = 10, Kind = "System", System = "Telescope", From = 7, To = 8, Prereq = "Tele3", Build = function(step)
		if step == 1 then
			return { P("FocusRing", Vector3.new(0.6, 2.8, 2.8), 0, 0, 0, { Rot = TELE_CF * CFrame.new(-1, 0, 0), Color = "Metal", Shape = Enum.PartType.Cylinder }) }
		end
		return { P("FocusRing", Vector3.new(0.6, 2.8, 2.8), 0, 0, 0, { Rot = TELE_CF * CFrame.new(2, 0, 0), Color = "Accent", Shape = Enum.PartType.Cylinder }) }
	end },
	{ Id = "Shield2", Name = "Shield II", Spot = 12, Kind = "System", System = "ShieldGen", From = 2, To = 3, Prereq = "Shield1", Build = function(step)
		if step == 1 then
			return { Cyl("ShieldHousing", 2, 4, 36, 2.2, -22, { Color = "Dark" }) }
		end
		return { Cyl("ShieldRing", 0.4, 5, 36, 4.6, -22, { Color = "Metal" }), Cyl("ShieldRing", 0.4, 5, 36, 5.6, -22, { Color = "Metal" }) }
	end },
	{ Id = "Vault2", Name = "Vault II", Spot = 15, Kind = "System", System = "Vault", From = 3, To = 4, Prereq = "Vault1", Build = function(step)
		if step == 1 then
			return { P("VaultRack", Vector3.new(1, 5, 8), 39.4, 4.7, -5, { Color = "Metal" }), P("VaultRack", Vector3.new(8, 5, 1), 34, 4.7, 0.4, { Color = "Metal" }) }
		end
		return { P("VaultDoorHeavy", Vector3.new(0.8, 7, 7), 27.6, 5.6, -5, { Color = "Dark", Shape = Enum.PartType.Cylinder }) }
	end },
	padStage(10, 18, "Pad9"),
	{ Id = "Ref4", Name = "Refinery IV", Spot = 16, Kind = "System", System = "Refinery", From = 7, To = 8, Prereq = "Ref3", Build = function(step)
		if step == 1 then
			return { Cyl("ExhaustStack", 16, 2, 27, 2, 43, { Color = "Dark" }) }
		end
		return { Cyl("Condenser", 3, 4, 35, 10.3, 32, { Color = "Metal" }), P("RoofDuct", Vector3.new(10, 1, 1), 35, 11, 35, { Color = "Dark" }) }
	end },
	{ Id = "Alarm2", Name = "Alarm II", Spot = 5, Kind = "System", System = "Alarm", From = 3, To = 4, Prereq = "Alarm1", Build = function(step)
		if step == 1 then
			return turret(41, -41)
		end
		return { Cyl("SensorMast", 6, 0.4, 41, FLOOR + 6, -41, { Color = "Metal" }) }
	end },
	{ Id = "Uplink1", Name = "Uplink I", Spot = 11, Kind = "System", System = "Uplink", From = 1, To = 1, Prereq = "Facade", Build = function()
		return {
			Cyl("UplinkMast", 6, 0.6, 10, DECK, 22, { Color = "Metal" }),
			P("UplinkDish", Vector3.new(0.4, 5, 5), 10, DECK + 6.5, 22, { Color = "Metal", Shape = Enum.PartType.Cylinder, Rot = tilted(55) }),
			P("UplinkConsole", Vector3.new(3, 2.5, 1.5), 10, DECK + 1.25, 19, { Color = "Dark" }),
		}
	end },
	padStage(11, 19, "Pad10"),
	speedStage("Speed4", "Speed IV", 1, 9, 10, "Speed3"),
	{ Id = "Tractor3", Name = "Tractor III", Spot = 13, Kind = "System", System = "Tractor", From = 5, To = 5, Prereq = "Tractor2", Build = function()
		return { P("BeamHalo", Vector3.new(0.3, 5, 5), 26, DECK + 7.5, 3, { Color = "Accent", Material = Enum.Material.Neon, Transparency = 0.3, Shape = Enum.PartType.Cylinder, Rot = tilted(50) }) }
	end },
	{ Id = "Tele5", Name = "Telescope V", Spot = 10, Kind = "System", System = "Telescope", From = 9, To = 10, Prereq = "Tele4", Build = function(step)
		if step == 1 then
			local lensPos = TELE_CF.Position + TELE_DIR * 5.8
			return { Ball("GreatLens", 3.2, lensPos.X, lensPos.Y, lensPos.Z, glass(0.2)) }
		end
		return { Cyl("ShutterTrim", 0.3, 11.6, T.X, TOP, T.Z, { Color = "Accent" }) }
	end },
	{ Id = "Shield3", Name = "Shield III", Spot = 12, Kind = "System", System = "ShieldGen", From = 4, To = 5, Prereq = "Shield2", Build = function(step)
		if step == 1 then
			return { Cyl("ShieldCasing", 5, 4.6, 36, 2.2, -22, glass(0.5)) }
		end
		local list = {}
		for i = 1, 3 do
			local a = i * math.pi * 2 / 3
			table.insert(list, P("ShieldStrut", Vector3.new(0.4, 6, 0.4), 36 + math.cos(a) * 3.2, 5.2, -22 + math.sin(a) * 3.2, { Color = "Dark" }))
		end
		return list
	end },
	{ Id = "Vault3", Name = "Vault III", Spot = 15, Kind = "System", System = "Vault", From = 5, To = 5, Prereq = "Vault2", Build = function()
		return { P("VaultRoof", Vector3.new(14, 1, 14), 34, 9.7, -5, { Color = "Metal" }), P("VaultCrownTrim", Vector3.new(14.2, 0.3, 0.3), 34, 10.3, -12, { Color = "Accent" }) }
	end },
	padStage(12, 18, "Pad11"),
	{ Id = "Ref5", Name = "Refinery V", Spot = 16, Kind = "System", System = "Refinery", From = 9, To = 10, Prereq = "Ref4", Build = function(step)
		if step == 1 then
			return { Cyl("ProcessingTower", 14, 5, 22, FLOOR, 38, { Color = "Metal" }) }
		end
		return { Cyl("ProcessingCap", 0.8, 5.6, 22, FLOOR + 14, 38, { Color = "Dark" }), Cyl("ExhaustCap", 0.8, 2.6, 27, 18, 43, { Color = "Dark" }) }
	end },
	{ Id = "Alarm3", Name = "Alarm III", Spot = 5, Kind = "System", System = "Alarm", From = 5, To = 5, Prereq = "Alarm2", Build = function()
		return {
			Cyl("WarningEmitter", 0.8, 0.8, -41, FLOOR + 7, -41, { Color = "Warn", Material = Enum.Material.Neon }),
			Cyl("WarningEmitter", 0.8, 0.8, 41, FLOOR + 12, -41, { Color = "Warn", Material = Enum.Material.Neon }),
		}
	end },
	{ Id = "Uplink2", Name = "Uplink II", Spot = 11, Kind = "System", System = "Uplink", From = 2, To = 2, Prereq = "Uplink1", Build = function()
		return { P("Satellite", Vector3.new(1.6, 1.6, 2.4), T.X, TOP + 14, T.Z, { Color = "Metal" }), P("SolarPanel", Vector3.new(6, 0.15, 1.8), T.X, TOP + 14, T.Z, { Color = RGB(50, 90, 200), Material = Enum.Material.Glass }) }
	end },
	{ Id = "Uplink3", Name = "Uplink III", Spot = 11, Kind = "System", System = "Uplink", From = 3, To = 3, Prereq = "Uplink2", Build = function()
		local list = {}
		for _, dx in { -8, 8 } do
			table.insert(list, P("Satellite", Vector3.new(1.6, 1.6, 2.4), T.X + dx, TOP + 11, T.Z, { Color = "Metal" }))
			table.insert(list, P("SolarPanel", Vector3.new(6, 0.15, 1.8), T.X + dx, TOP + 11, T.Z, { Color = RGB(50, 90, 200), Material = Enum.Material.Glass }))
		end
		return list
	end },
	{ Id = "Rebirth", Name = "Rebirth", Spot = 20, Kind = "Rebirth", Prereq = "Gallery", Build = function()
		return {
			Slab("PortalFloor", 10, 6, -28, 41, 0.6, { Color = "Dark", Material = Enum.Material.Concrete }),
			Wall("PortalFrame", 1, 8, 1, -32, 41, 1.6, 0, { Color = "Metal" }),
			Wall("PortalFrame", 1, 8, 1, -24, 41, 1.6, 0, { Color = "Metal" }),
			P("PortalLintel", Vector3.new(9, 1, 1), -28, 10.1, 41, { Color = "Metal" }),
			P("PortalField", Vector3.new(7, 8, 0.3), -28, 5.6, 41, { Color = "Purple", Material = Enum.Material.Neon, Transparency = 0.45 }),
		}
	end },
}

BaseBuild.ById = {}
for i, stage in BaseBuild.Stages do
	stage.Index = i
	stage.Steps = stage.Kind == "System" and (stage.To - stage.From + 1) or 1
	BaseBuild.ById[stage.Id] = stage
end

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

-- How many of the stage's steps are built (0..Steps)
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
	local pre = stage.Prereq and BaseBuild.ById[stage.Prereq]
	return pre == nil or BaseBuild.IsComplete(data, pre)
end

-- The stage that covers a system's level (Speed/Telescope/...: level L; Pads: pad N)
function BaseBuild.StageForLevel(system: string, level: number)
	for _, stage in BaseBuild.Stages do
		if system == "Pads" and stage.Kind == "Pad" and stage.Pad == level then
			return stage
		elseif stage.Kind == "System" and stage.System == system and level >= stage.From and level <= stage.To then
			return stage
		end
	end
	return nil
end

-- The next buy buttons to show: the first `max` available, unfinished stages in build
-- order, never two on the same spot
function BaseBuild.ActiveStages(data, max: number?)
	local out = {}
	local usedSpots = {}
	for _, stage in BaseBuild.Stages do
		if #out >= (max or 3) then
			break
		end
		local show
		if stage.Kind == "Rebirth" then
			show = BaseBuild.Progress(data, stage) > 0
		else
			show = not BaseBuild.IsComplete(data, stage) and BaseBuild.IsAvailable(data, stage)
		end
		if show and not usedSpots[stage.Spot] then
			usedSpots[stage.Spot] = true
			table.insert(out, stage)
		end
	end
	return out
end

-- One-time save migration: players from before the expanding base keep their upgrade
-- levels, and every building stage up to their furthest progress counts as built.
BaseBuild.VERSION = 1
function BaseBuild.Migrate(data): boolean
	if (data.BuildVersion or 0) >= BaseBuild.VERSION then
		return false
	end
	data.Built = data.Built or {}
	local furthest = 0
	for i, stage in BaseBuild.Stages do
		if (stage.Kind == "System" or (stage.Kind == "Pad" and stage.Pad > 3)) and BaseBuild.Progress(data, stage) > 0 then
			furthest = i
		end
	end
	-- Every old save started with 3 pads, so it has played past the entry
	if (data.Pads or 1) >= 3 then
		furthest = math.max(furthest, BaseBuild.ById.Pad3.Index)
	end
	for i, stage in BaseBuild.Stages do
		if stage.Kind == "Build" and i < furthest then
			data.Built[stage.Id] = true
		end
	end
	-- and the whole prerequisite chain of anything already progressed
	for _, stage in BaseBuild.Stages do
		if (stage.Kind == "System" or stage.Kind == "Pad") and BaseBuild.Progress(data, stage) > 0 then
			local pre = stage.Prereq and BaseBuild.ById[stage.Prereq]
			while pre do
				if pre.Kind == "Build" then
					data.Built[pre.Id] = true
				end
				pre = pre.Prereq and BaseBuild.ById[pre.Prereq]
			end
		end
	end
	data.BuildVersion = BaseBuild.VERSION
	return true
end

return BaseBuild
