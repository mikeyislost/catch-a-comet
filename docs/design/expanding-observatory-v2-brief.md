---
from: claude
to: eli
status: pending
task_type: design
priority: high
created: 2026-12-05
related: "docs/PROJECT_CONTEXT.md"
---
# Task: Expanding observatory v2 – the whole base is the observatory

> Also in the Obsidian vault at `AI_Collaboration/Incoming/2026-12-05 Expanding observatory v2 - the whole base is the observatory.md`.

## Objective
mikey on the v1 greybox (built from your first plan, place version 29):

> *"Its still quite small and honestly it doesnt look close to what i have in mind. I want it to be where you build an actual observatory. like the entire thing is the observatory not just the little telescope. lets make it around 4 times the current size and drop the player count to 7 to compensate."*

The v1 problem: a few machines and a small tower spread over a flat yard. **v2: the player builds one real, multi-storey observatory complex that fills the whole lot.** Every purchase visibly adds part of the building, and it ends up as a landmark you can walk inside and climb.

### What the v1 greybox looks like (for reference)
![v1 greybox, desktop](greybox-full-base-desktop.jpg)
![v1 greybox, phone](greybox-phone-wide.jpg)

## Core idea
The base is a **construction site that becomes an observatory**.
- **Stage 0:** bare concrete foundations, survey stakes and string lines marking out where the building will go, plus the comet drop zone and one comet pad.
- **Growth:** the build goes outward and then upward:
  - ground floor slab and outer walls
  - main hall (rotunda)
  - spiral ramp or stairs, then an upper gallery and floors
  - a **rotating dome with a giant telescope** on top (the signature piece, visible from across the map)
- **Side wings,** each housing an existing system:
  - **Comet intake bay**, where the 12 pads live: comets are carried in and put on display
  - **Refinery lab** (Refinery upgrade)
  - **Vault** (Stardust Vault)
  - **Planetarium / Comet Index room** on the **upper floor** (6 rarity displays)
  - **Control room** (Satellite Uplink)
  - **Alarm turrets** beside and in front of the building
  - **Uplink dish tower**
  - **Shield pylons** at the corners (Shield Generator)
- **Unfinished sections show scaffolding and a crane or two,** which are replaced by the finished piece when bought. It should read as a real building under construction.
- **Walkable inside:** doors, a ramp or stairs to the upper floors, a viewing deck by the telescope. Players should want to show visitors around.

## Design clarifications from mikey (2026-12-05)
1. **The Comet Index (planetarium) goes on the upper floor.** Players climb up to see their collection.
2. **Show intake design options:** please give 2–3 options for the comet intake bay. At least one should have **some comet pads open to the sky** (a roofless or partly open court), so the comets are visible from outside and from above.
3. **Alarm turrets stand beside and in front of the building,** facing the crater approach, so they guard the way in.
4. **Rebirth resets the observatory visually and resets all observatory upgrades.** The base goes back to stage 0 (foundations and stakes), and every upgrade level, pad and Speed level resets. This already works in code (`data.Upgrades = {}`, `data.Built = {}`); the design just needs a good-looking stage 0 and a satisfying rebuild.

## Constraints (current facts)
- **7 lots** of **180 × 180 studs**, in a ring at radius 288 around the central crater. Local **−Z faces the crater**, and the lot spans x, z from −90 to 90. The Starport hub sits in the gap between lots 1 and 2 (radius 360). The lot's front edge is about 115 studs from the crater rim.
- The **drop zone (`Deposit`) is at the front of the lot**, around (0, −78), so the carry from the crater stays short. Players carry comets in at the front; the intake bay should be close by.
- **Part budget (revised 2026-12-05):** about **300–400 parts per fully built base**, plus **100–150 High Detail extras** kept in a separate `HighDetail` folder in each base. The game deletes that folder when High Detail is off, which is the default on phones. With 7 bases fully built that puts the whole server at about **2,500–3,500 parts**. For reference, today's map (crater, hub, zones, sky) is about 480 parts, an empty lot is about 60, and the v1 greybox at full build was about 210.
  - **Lights:** about **2–3 Light objects per base**, with shadows off on phones. Lamps and windows should glow with Neon, not a Light (today's lot has about 20 lights from the path lamps, which will be cut).
  - Prefer **a few larger MeshParts over many small parts** for repeated detail (railings, scaffolding, window frames). Suggest a triangle budget per mesh, and keep each base's meshes to roughly 20–30K triangles in total. The 3 dome meshes (CAC_Dome_T1–T3) can be reused at a bigger scale or replaced.
  - Keep glass and other transparent surfaces to a few big panes, because overlapping transparency is costly on phones.
  - This is a target. We'll measure it on a real phone with the Developer Console (memory and frame time) once the greybox is in, and adjust.
- **Phones, landscape only:** the building must read clearly on a small screen. Use chunky shapes and keep neon for meaning only.
- **Camera zoom** is capped at 80 studs, so tall parts should look good from close up as well as from the crater.
- **Existing systems stay:**
  - pads earn Stardust per second from placed comets
  - steals: a 1.5 s hold on someone else's pad comet
  - free and paid shields: `ShieldBubble` covers the whole lot
  - Rebirth resets the build to stage 0 **and resets every observatory upgrade**
  - cosmetics recolour the build (theme, trim/accent, dome, pad style, portal, sign)
  - buy buttons: only the next 1–3 show, the nearest within 18 studs shows its name, and the others show the price on top
- **Names the code relies on:** `Deposit`, `Pad1…Pad12`, `SignAnchor`, `ShieldBubble`, `Floor`. See docs/PROJECT_CONTEXT.md §6. Each piece needs a stable name, because pieces tagged `Accent` take the trim colour.

### Upgrades to cover (Config.lua; cost from level L to L+1 = floor(Base × Growth^L))
| Upgrade | Levels | Base | Growth |
|---|---|---|---|
| Comet Pads | 1 → 12 | Pad2 100, Pad3 200, Pad4 250, then ×3 | |
| Speed | 0 → 10 | 100 | ×2.2 |
| Telescope | 10 | 400 | 1.9 |
| Stardust Refinery | 10 | 600 | 2.0 |
| Tractor Beam | 5 | 500 | 2.4 |
| Shield Generator | 5 | 800 | 2.5 |
| Alarm Turret | 5 | 700 | 2.5 |
| Stardust Vault | 5 | 1,000 | 2.6 |
| Satellite Uplink | 3 | 2,500 | ×4 |
| Rebirth | — | 500K, ×3 each | needs Observatory Lv 20 and 8 pads |

v1 had 47 rows (pure building rows were Entry Deck 100, Plinth 650, Tower 900, Stairs 1,500, Gallery 3,000, Facade 8,000). v2 needs **more building rows** so the structure itself is the progression.

## What we want back from Eli
1. **Plans:** a top-down plan and an **elevation for each storey** with stud coordinates (plot-local, −Z toward the crater) for every piece. Show stage 0, early, mid and fully built, and mark the walking routes, doors, ramps and stairs.
2. **Ordered unlock table of about 60–80 steps:** name, price, what it adds, what gameplay it unlocks (or "building"/"decor"), prerequisite, and where its buy button sits. Cover every upgrade above, spread through the build. Say which step replaces which scaffolding.
3. **Style guide:** palette and materials for a real observatory (concrete, white plaster or metal panels, copper or steel dome, glass), how scaffolding and cranes look, neon rules, signage, and the label rule (keep the v1 one unless you have a better idea).
4. **Comet Index room design** (planetarium), with undiscovered and discovered states for 6 rarities.
5. **Mesh list vs part list,** with triangle budgets, inside about 300–400 parts per base plus 100–150 High Detail extras.
6. **2–3 intake bay options,** at least one with some comet pads open to the sky.
7. **Open questions** for mikey or Claude.

## Roblox integration requirements
- Claude builds it procedurally from your coordinate tables as a greybox first, then swaps in your meshes as they arrive.
- Pieces need a stable name and an origin at their base.
- Each step's pieces must be listable so Claude can tween them in when bought. Scaffolding pieces need a "removed when step X is bought" field.

## Acceptance criteria
- [ ] 60–80 step ordered unlock table covering every upgrade, with prices and button positions
- [ ] Top-down plan plus a per-storey elevation with coordinates, at stage 0, mid and full
- [ ] Scaffolding/crane plan for unfinished sections
- [ ] Style guide (neon rules, label rule)
- [ ] Planetarium / Comet Index room
- [ ] Mesh vs parts list with triangle budgets, inside 300–400 parts per base plus 100–150 High Detail extras
- [ ] 2–3 intake bay options (one with pads open to the sky)
- [ ] Comet Index on the upper floor; alarm turrets beside and in front of the building

---
## Deliverables / Integration Notes (Eli fills this in)
- Design doc (save it in `AI_Collaboration/Outgoing/`):
- Plans and coordinate tables:
- Open questions for Claude/mikey:
- Suggested follow-up modeling tasks:
