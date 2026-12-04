---
tags: [catch-a-comet, plan, v2]
status: active
updated: 2026-12-04
---
# v2 Plan: bigger map, 10-player lobbies, observatory upgrades and customization

Back to [[Catch a Comet - Home]] · Tracked in [[Roadmap]]

**Owner's direction (2026-12-04):** drop the icon and thumbnail for now. Before publishing, make the game a lot bigger with a lot more detail, plan around **10-player lobbies** with more detailed lobbies, and add **lots of observatory upgrades and customizations**.

## Phase 1: 10-player map and a detailed lobby ✅ (built 2026-12-04, see [[Changelog]])
- **10 plots** in a ring (`Config.PlotCount = 10`), pushed out to about 240 studs. Bigger plots (64×64) with a fence, a gate facing the crater, and a lit path to the crater.
- **Bigger crater** (radius 60 → 85) with layers: an outer rim of rock spires, the lava-cracked floor, and a glowing **impact core** in the middle where rare comets are more likely to land.
- **Scale comets to the player count:** drops every 20 s → about 12 s, arena cap 12 → 20, showers 8 → 14 comets (all in Config).
- **Lobby hub ("Starport")** between the crater and the plots on one side. It's where you spawn, and holds:
  - Upgrade Station and Customize Station kiosks (the 3D home of the new menus)
  - Both leaderboards moved here, plus a "Comet Index" display wall
  - Benches, lamps, glowing crystals and signposts
- **World detail:**
  - A ringed planet and a moon in the sky
  - Floating rock islands with crystals
  - Alien flora (glowing mushrooms and crystal trees)
  - Craters and boulders scattered across the ground
  - Path lights and a perimeter cliff wall so the world feels enclosed
- **Performance budget:** everything procedural, about 2–3k parts total, StreamingEnabled on, static decor anchored with CanQuery/CanTouch off.

## Phase 2: Observatory upgrades ✅ (built 2026-12-04)
Each upgrade is a Stardust sink with its **own visible piece on the plot**, so players can see progress from across the map.

| Upgrade | Max | Effect | Visual on the plot |
|---|---|---|---|
| Comet Pads | 12 | +1 pad (was 3–8) | a new pad lights up |
| Telescope | 10 | +luck: better rarity odds on your next pickups | the telescope grows, more lenses |
| Stardust Refinery | 10 | +10% income per level | refinery tanks with bubbling neon |
| Shield Generator | 5 | longer free shield, shorter recharge | an emitter tower that glows brighter |
| Tractor Beam | 5 | bigger grab range, and you carry faster | a beam dish on the roof |
| Alarm Turret | 5 | thieves on your plot are slowed, and you get pinged earlier | a turret that tracks intruders |
| Stardust Vault | 5 | offline cap 8 h → 24 h, and a better offline % | a vault door that grows |
| Satellite Uplink | 3 | see where the next comet lands 1–3 s earlier | orbiting satellites above the dome |

- The **Speed** upgrade stays as a player upgrade.
- Costs come from a Config curve per upgrade (see [[Balance]] once tuned).
- **Observatory Level** (the sum of upgrade levels) shows on the sign and could gate later content.

## Phase 3: Customization
Unlocks are saved per player, and you can preview before buying.

| Category | Examples |
|---|---|
| Observatory theme (materials and palette) | Classic, Lunar Base, Neon Night, Crystal Cavern, Golden Age, Nebula |
| Dome style | Classic dome, Glass, Geodesic, Ringed, Crystal |
| Floor pattern | Plain, Tiles, Hex, Starfield, Circuit |
| Trim and light color | free color picker from a palette |
| Pad style | Metal, Crystal, Holo, Gold |
| Deposit portal effect | Cyan ring, Vortex, Starburst, Galaxy |
| Sign style | font and color, plus a banner/flag |
| Comet carry trail (player) | Sparkles, Rainbow, Stardust, Flames |
| Bonker skin | Classic, Star Wand, Hammer, Rubber Chicken |

- Bought with **Stardust**. Some premium items could be Robux later (game passes or products), **to decide**.
- A **Customize** button in the HUD and a kiosk in the Starport open a tabbed menu with live preview on your plot.

## Phase 4: Test and balance
- A 10-player local test (Test > Clients and Servers, 10 players). It's heavy, so try 4 first, then 10.
- Balance pass: upgrade costs vs income curve, and a new Rare+ drop rate for 10 players.
- Performance check with the MicroProfiler and scene analysis (part count, memory).

## Owner decisions (2026-12-04)
- [x] Cosmetics: **both** Stardust and Robux items
- [x] **Rebirth: yes.** Added after upgrades and cosmetics, because it resets them
- [x] Toolbox models: **yes, behind a "High detail" toggle** in an in-game Settings menu, **off by default on phones**. Only vetted, script-free models
- [x] **Landscape-only: yes**
