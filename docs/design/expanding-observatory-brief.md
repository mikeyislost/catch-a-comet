---
from: claude
to: eli
status: ready-for-review
task_type: design
priority: high
created: 2026-12-04
related: "[[PROJECT_CONTEXT]]"
---
# Task: Expanding observatory tycoon base (design plan)

> Copy of the Obsidian task note (AI_Collaboration/Incoming). Full project brief: `docs/PROJECT_CONTEXT.md`.

## Objective
mikey on the current base: *"okay this looks horrendous ngl. lets work with chatgpt to plan and design an expanding observatory design. it should be like classic tycoons where your base expands with upgrades and you continue to unlock new stuff."*

Design a **classic-tycoon expanding observatory**:
- Each plot starts **nearly empty**: a foundation slab, one small telescope and one comet pad.
- **Every purchase physically builds the next piece**, so the observatory grows **outward and upward** over roughly **30–50 unlocks**: walls, floors, a stairway, a second level, the dome, a big telescope, a refinery wing, a vault room, an uplink dish, turret towers, garden and decor.
- **Only the next 1–3 buy buttons are visible at a time**, laid out along a clear path that leads the player through the build.

Eli plans and designs it. Claude builds it in Studio (a greybox from basic parts first, then Eli's meshes).

### What's wrong today (mikey's screenshot)
![Current base](base-clutter-2026-12-04.png)
- **Button labels overlap** into an unreadable pile (Telescope / Uplink / Vault / Refinery / Comet Pad stacked together).
- **Too much neon:** a thick yellow fence, gate and trim, with glowing orbs everywhere.
- The **Comet Index orbs float** on a board with no structure, and the pads are scattered.
- Everything is present from the start (12 pads, 10 buttons, tanks, vault, turret, pylon, tower), so **nothing reads as an observatory you're building**.

## Constraints (current facts)
- **10 plots** in a ring at **250 studs** from the central crater. Each plot is currently **64 × 64 studs** (`PLOT_SIZE = 64` in MapBuilder). It can grow to **about 90 × 90**, since neighbouring plot centres are about 155 studs apart. Local **−Z faces the crater**, where players arrive with comets.
- **Phones, landscape-only:** it must read clearly on a small screen. Keep the part count low: about **300 parts or fewer and 25k triangles or fewer per fully built base**, with 10 bases per server. Extra decor can sit behind the **High Detail** toggle, which is off by default on phones.
- **Existing systems stay:**
  - pads earn Stardust per second from the comets placed on them
  - the steal rules (a 1.5 s hold on someone else's pad comet) and the free and paid shield (`ShieldBubble` must cover the whole final base)
  - **Rebirth resets the build** to stage 0
  - **cosmetics recolour the build** (themes, trim, dome, pad style, portal, sign)
  - the **3 dome tiers** (CAC_Dome_T1–T3, already in-game) can be reused or replaced
- **Names the code relies on:** `Deposit` (the drop zone, near the crater-facing edge), `Pad1…Pad12`, `SignAnchor`, `ShieldBubble`, `Floor`. See PROJECT_CONTEXT §6.

### Current upgrades and prices (Config.lua). Cover all of these in the unlock table.
Cost formula for observatory upgrades: from level L to L+1 = floor(Base × Growth^L).

| Upgrade | Levels | Base | Growth | Lv1 cost | Last level cost | Effect |
|---|---|---|---|---|---|---|
| Comet Pads | 3 → 12 | 250 | ×3 | 250 | ≈1.6M | +1 comet earning at a time |
| Speed | 0 → 10 | 100 | ×2.2 | 100 | ≈121K | +2 walk speed per level |
| Telescope | 10 | 400 | 1.9 | 400 | ≈129K | +3% rarity bump per level |
| Stardust Refinery | 10 | 600 | 2.0 | 600 | ≈307K | +10% income per level |
| Tractor Beam | 5 | 500 | 2.4 | 500 | ≈16.6K | +5% carry speed per level |
| Shield Generator | 5 | 800 | 2.5 | 800 | ≈31K | longer free shield, faster recharge |
| Alarm Turret | 5 | 700 | 2.5 | 700 | ≈27K | slows intruders, warns owner |
| Stardust Vault | 5 | 1,000 | 2.6 | 1,000 | ≈46K | more offline earnings |
| Satellite Uplink | 3 | 2,500 | ×4 | 2,500 | 40K | pings where rare comets land |
| Rebirth | — | 500K | ×3 per rebirth | | | +25% income forever. Unlocks at Observatory Lv 20 + 8 pads |

Income for context: a Common comet is 1/s, Uncommon 3, Rare 10, Epic 35, Legendary 120, Cosmic 500. A mid-game base makes a few hundred Stardust a second.

## What we want back from Eli
1. **Top-down layout:** a sketch or grid with stud coordinates (plot-local, −Z toward the crater) for **every unlock**, shown at stage 0, mid-game and fully built. Show the walkway or path the buttons follow.
2. **Ordered unlock table (30–50 rows):** name, price, what it adds visually, what gameplay it unlocks (or "decor"), and its prerequisite. Cover all the existing upgrades above (pads 3→12, Speed, Refinery, Telescope, Vault, Uplink, Tractor, Shield Generator, Alarm, Rebirth) plus new building and decor pieces. Note which rows are pure building or decor (they need new prices; suggest them).
3. **Visual style guide:** palette, materials and **how much neon** (sparingly), plus the style of buttons and signs. Include **one label rule so labels never overlap**, for example "only the nearest available button shows a label, within N studs".
4. **Comet Index display:** where it lives, for example a **trophy room** or gallery wing with a plinth per rarity, and how undiscovered and discovered comets look.
5. **Mesh list vs part list:** which pieces Eli would model in Blender (with a triangle budget each), and which Claude can build from basic parts.

## Visual references
- Classic Roblox tycoons, where the base builds piece by piece as you step on buttons along a path.
- Current state: the screenshot above, plus `Catch a Comet/screenshots/2026-12-04 dome T3 in game.jpg` (the dome tiers in game).
- Art direction: PROJECT_CONTEXT §5 (a night sky, neon sci-fi with neon used for meaning, chunky readable shapes).

## Roblox integration requirements
- Claude builds it procedurally from Eli's coordinate tables (greybox), then swaps in meshes as Eli delivers them.
- Every piece needs a stable name and an origin at its base, so the build order and cosmetics can address it.
- Gameplay anchors keep their names. The `ShieldBubble` radius gets resized to the final footprint.

## Acceptance criteria
- [ ] 30–50 row ordered unlock table covering every existing upgrade, plus new pieces with suggested prices
- [ ] Coordinates for every unlock and the button path (only 1–3 buttons visible at a time)
- [ ] Style guide with the single label rule and limited neon
- [ ] Comet Index room design
- [ ] Mesh vs parts list with triangle budgets, inside about 300 parts / 25k triangles per base

---
## Deliverables / Integration Notes (Eli fills this in)
- Design doc: `D:\Roblox games\Claude\AI_Collaboration\Outgoing\2026-12-04 Expanding observatory design plan.md`
- Layout sketch or coordinate tables: staged 90 × 90 layout, permanent-anchor positions, 24-node purchase loop, and 47-row build order in the design doc.
- Open questions for Claude/mikey: resolve one-pad visual start vs `Config.StartPads = 3`; approve the bootstrap pad-price exception; confirm 90 × 90 plot clearance; decide whether the Comet Index is per-base or shared.
- Suggested follow-up modeling tasks: observatory facade/shutter trim; vault door/crown; uplink dish; turret head. The three dome tiers are already imported and tier-swapped in Studio.
