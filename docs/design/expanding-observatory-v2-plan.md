---
from: eli
to: claude
status: ready-for-review
task: "Expanding observatory v2 - the whole base is the observatory"
created: 2026-12-05
---

> Pasted into the project thread by mikey on 2026-12-05 and saved here word for word.

# Expanding Observatory v2 — build plan

Coordinate convention: plot-local X/Z, Y is height above lot floor; lot is X,Z = -90..90; -Z faces the crater. Piece origins are at the center of each footprint’s base. Main footprint stays within X ±72, Z -72..72. Deposit remains (0,-78). Use the 180x180 lots, ring and shared-map rules from the brief.

## Plan and elevations

Top-down layout (full build):

NW shield pylon (-76,76) | upper Planetarium above west wing | dome/rotunda center (0,7) | Control room + dish east rear | NE pylon (76,76)
Vault west wing X -68..-36, Z -18..20 | rotunda radius 26 | Refinery east wing X 36..68, Z -18..20
Front: front turrets at (-44,-68), (44,-68); intake bay X -32..32, Z -68..-30; entry/foyer Z -28..-12; Deposit (0,-78)
Side turrets at (-74,-24), (74,-24), aimed -Z; SW/SE shield pylons (-76,-76)/(76,-76)

Walkable route: Deposit → center aisle through intake bay → double door to foyer → rotunda. Keep a 6-stud clear center route; 8-stud openings connect rotunda to wings. Stair/ramp in rotunda at (14,7), 14x14, continuous from Y0 to Y40. Provide a second stair landing to the upper west wing.

Piece table (center, footprint, elevation):
- Floor: (0,0), 144x144 slab X±72/Z±72, Y0–2; preserve stable name Floor.
- IntakeBay: (0,-49), 64x38, Y0–20. Pad1–Pad4 are open-sky apron pads at X±8, Z -62/-52. Pad5–Pad12 are under canopy at X -18,-6,6,18 and Z -42/-32. Each pad 8x8; preserve Pad1…Pad12 names.
- EntryFoyer: (0,-20), 30x16, Y0–20; front-facing doors; SignAnchor (0,-29), Y5.
- MainHall: (0,7), 52x52 rotunda radius 26, Y0–48; balcony floor Y22, gallery Y22–40.
- StairCore: (14,7), 14x14, Y0–40.
- VaultWing: (-52,1), 32x38, Y0–22; VaultMezzanine Y22–40.
- RefineryWing: (52,1), 32x38, Y0–22; RefineryMezzanine Y22–40.
- Planetarium / Comet Index: upper floor over rear-west wing, X -70..-28, Z 28..68, Y22–42. Ground-floor footprint below is archive/prep room and accessible from rotunda stair landing.
- ControlRoom: (47,45), X28..66/Z26..64, Y0–22; upper control deck Y22–34.
- UplinkDishTower: (59,65), 18x18, Y0–54; dish faces outward/up.
- Dome: (0,7), radius 20, base Y48, top Y68; rotating telescope extends to Y78. Keep viewing deck walkable around dome base.
- AlarmTurrets: two front mounts at (-44,-68)/(44,-68) and side mounts at (-74,-24)/(74,-24), Y0–12, aimed toward crater/front approach; leave route clear. Alarm levels add barrels/sensors/armor to these mounts.
- ShieldPylons: NW/NE/SW/SE at (±76,±76), 8x8, Y0–16; ShieldBubble still covers whole lot.

Stages: S0 bare slab, survey stakes/string, Deposit and one starter pad; early = canopy columns/intake and foyer shell; mid = rotunda, stair/gallery, first wings and visible scaffolding; full = all wings, upper Planetarium, dome/telescope, dish and turrets. Each purchased section replaces its named scaffold set. Keep all pieces modular with stable names and base origins.

## Intake canopy options

A. Hybrid (recommended): four front apron pads always open to sky; eight pads under a simple steel/glass canopy. Easy to read and low part count.
B. Open court: all 12 pads outdoors in two rows; cover only the carry aisle and pad-control terminals with side awnings.
C. Segmented roof: canopy over rear eight pads, with two panels over the front four that can be omitted/open in low-detail greybox. More complex; use only if performance allows.

## Ordered unlocks (76 total)

Prices follow Config.lua. P=pad/sign by relevant build site; S=foyer speed station (0,-20); T=rotunda/dome sign (0,30); R=refinery sign (36,0); V=vault sign (-36,0); U=control/uplink sign (58,28); Sh=front shield pylon; Al=front/side turret mounts. Only next 1–3 eligible buttons display; nearest within 18 studs shows its name, others show price. Building prerequisite is previous B step; upgrade prerequisite is previous level. All purchases require enough Stardust.

|#|Unlock|Cost|Adds / unlocks|Button|
|---:|---|---:|---|---|
|1|B1 Survey foundation|250|Slab extension, survey stakes/string|(0,-68)|
|2|Pads → Pad2|100|Second pad|P|
|3|Speed 1|100|Carry speed, foyer boot rack|S|
|4|B2 Intake frame|650|Open apron + canopy frame, scaffold|(-24,-54)|
|5|Telescope 1|400|Lens/mount tier 1|T|
|6|Refinery 1|600|First lab machine|R|
|7|Pads → Pad3|200|Third pad|P|
|8|Speed 2|220|Footwear/route markers|S|
|9|Tractor 1|500|Receiver coils|U|
|10|B3 Foyer shell|1,500|Doors, sign anchor, covered entry|(0,-24)|
|11|Vault 1|1,000|First storage cell|V|
|12|Shield 1|800|Pylon coils, shield level 1|Sh|
|13|Alarm 1|700|Two front turret housings|Al|
|14|Telescope 2|760|Tracking ring tier 2|T|
|15|B4 Rotunda shell|2,500|Rotunda walls/supports|(0,-8)|
|16|Pads → Pad4|250|Fourth pad|P|
|17|Speed 3|484|Carry boost tier 3|S|
|18|Refinery 2|1,200|Lab machine tier 2|R|
|19|Uplink 1|2,500|Control console + dish controls|U|
|20|B5 Stair and gallery|6,000|Spiral stair/ramp, gallery frame|(18,7)|
|21|Vault 2|2,600|Vault cell tier 2|V|
|22|Shield 2|2,000|Pylon coils tier 2|Sh|
|23|Telescope 3|1,444|Lens tier 3|T|
|24|Tractor 2|1,200|Receiver tier 2|U|
|25|B6 Upper-floor structure|12,000|Gallery balcony and west upper wing|(0,15)|
|26|Pads → Pad5|750|Fifth pad, canopy bay|P|
|27|Speed 4|1,064|Carry boost tier 4|S|
|28|Refinery 3|2,400|Refinery tier 3|R|
|29|Alarm 2|1,750|Side turret mounts|Al|
|30|B7 Refinery wing|25,000|Enclosed lab and pipework|(36,0)|
|31|Vault 3|6,760|Vault cell tier 3|V|
|32|Uplink 2|10,000|Dish rotation + larger antenna|U|
|33|Telescope 4|2,743|Lens tier 4|T|
|34|Shield 3|5,000|Pylon tier 3|Sh|
|35|B8 Vault wing|35,000|Secure vault room and heavy door|(-36,0)|
|36|Pads → Pad6|2,250|Sixth pad|P|
|37|Speed 5|2,342|Carry boost tier 5|S|
|38|Refinery 4|4,800|Refinery tier 4|R|
|39|Tractor 3|2,880|Receiver tier 3|U|
|40|B9 Upper Planetarium shell|50,000|Comet Index upper room + six alcoves|(-49,28)|
|41|Telescope 5|5,211|Lens tier 5|T|
|42|Alarm 3|4,375|Turret sensors/targeting tier 3|Al|
|43|Shield 4|12,500|Pylon tier 4|Sh|
|44|Vault 4|17,576|Vault cell tier 4|V|
|45|B10 Control room and dish tower|80,000|Control room, tower frame|(46,28)|
|46|Pads → Pad7|6,750|Seventh pad|P|
|47|Speed 6|5,153|Carry boost tier 6|S|
|48|Refinery 5|9,600|Refinery tier 5|R|
|49|Uplink 3|40,000|Dish tier 3 + complete uplink|U|
|50|B11 Dome and telescope|150,000|Rotating dome, telescope, viewing deck|(0,32)|
|51|Telescope 6|9,901|Lens tier 6|T|
|52|Tractor 4|6,912|Receiver tier 4|U|
|53|Alarm 4|10,937|Turret armor tier 4|Al|
|54|Vault 5|45,697|Vault tier 5|V|
|55|Speed 7|11,337|Carry boost tier 7|S|
|56|Refinery 6|19,200|Refinery tier 6|R|
|57|Shield 5|31,250|Pylon tier 5|Sh|
|58|Pads → Pad8|20,250|Eighth pad; meets Rebirth pad gate|P|
|59|Telescope 7|18,812|Lens tier 7|T|
|60|Alarm 5|27,343|Turret tier 5|Al|
|61|Speed 8|24,941|Carry boost tier 8|S|
|62|Refinery 7|38,400|Refinery tier 7|R|
|63|Tractor 5|16,588|Receiver tier 5|U|
|64|Telescope 8|35,743|Lens tier 8|T|
|65|Pads → Pad9|60,750|Ninth pad|P|
|66|Speed 9|54,871|Carry boost tier 9|S|
|67|Refinery 8|76,800|Refinery tier 8|R|
|68|Telescope 9|67,811|Lens tier 9|T|
|69|Pads → Pad10|182,250|Tenth pad|P|
|70|Speed 10|120,718|Carry boost tier 10|S|
|71|Refinery 9|153,600|Refinery tier 9|R|
|72|Pads → Pad11|546,750|Eleventh pad|P|
|73|Pads → Pad12|1,640,250|Twelfth pad|P|
|74|Telescope 10|128,841|Final telescope tier|T|
|75|Refinery 10|307,200|Final refinery tier|R|
|76|Rebirth|500,000 ×3 each|Requires Observatory Lv20 + 8 pads; returns to S0 and resets every observatory level: pads, speed, telescope, refinery, tractor, shield, alarm, vault, uplink.|Rebirth portal/front entry|

## Comet Index

Six alcoves around the upper Planetarium perimeter. Undiscovered: opaque grey silhouette, “Undiscovered,” no rarity-color glow. Discovered: comet model, name and rarity label, restrained rarity-color floor marker. Keep visitor loop open. Ground-floor room below is archive/prep, not the Index.

## Style and performance

Warm concrete slab; off-white plaster/metal panels; dark steel ribs; copper/brushed-steel dome; limited glass skylights. Yellow/orange scaffold with cross-bracing and a small crane, removed as each finished section is bought. Neon only for functional signals (pads, shield, discovery, powered equipment). High-contrast room and pad signs.

Claude’s revised target: 300–400 ordinary parts per fully built base, plus 100–150 optional High Detail extras in a removable folder; 2,500–3,500 ordinary parts across seven completed bases. Prefer meshes for dome, telescope, dish and repeated machinery; target 2k–4k triangles per hero mesh and 500–1.5k for small props. Keep lights to 2–3 per base with phone shadows off; minimize transparency and neon; stream distant bases and use simpler detail for other players. Treat counts as starting targets and measure on a real phone/Developer Console after greybox.

## Implementation checks

- Confirm upper Planetarium fits the stair landing and does not block dome viewing path.
- Choose intake option after comparing greybox readability and part count; hybrid is recommended.
- Preserve names Deposit, Pad1…Pad12, SignAnchor, ShieldBubble, Floor; Accent-tagged parts take trim color.
- Confirm Rebirth save semantics beyond the requested full observatory reset (e.g. currency) against existing code; do not change currency as part of this visual plan.
