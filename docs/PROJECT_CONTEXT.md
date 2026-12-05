---
tags: [ai-collab, context, catch-a-comet]
updated: 2026-12-04
maintainer: claude
---
# PROJECT_CONTEXT: Catch a Comet

> Give this to Eli (ChatGPT) with every task. Claude keeps it current. Game notes: [[Catch a Comet/Catch a Comet - Home|Home]], [[Catch a Comet/v2 Plan|v2 Plan]].

## 1. Concept and core loop
A Roblox collect-and-steal **simulation** game. You're a comet hunter: comets fall into a central crater (a red landing circle gives 3 s warning). Grab one (E), carry it home at reduced speed while rivals try to **bonk** you so you drop it, then place it on a pad at your **observatory**, where it earns **Stardust** every second. Spend Stardust on speed, more pads and observatory upgrades. Bases can be raided (a 1.5 s hold to steal) unless shielded. A Meteor Shower comes every 5 min.

**Loop:** watch marker → grab → carry home → place on pad → earn Stardust → upgrade → repeat.

## 2. Status
- Studio place: "Untitled Experience", placeId `112273318959271`, universe `10781112897`. **Saved version 20, not published.**
- v2 (pre-launch expansion) for **10-player servers**:
  - Phase 1 (map) ✅
  - Phase 2 (observatory upgrades) ✅
  - Phase 3 (customization: Stardust and Robux, plus a Settings menu with a **High Detail** toggle) next
  - Phase 4: 10-player test and balance, **Rebirth**, quests and daily rewards
- Landscape-only. Server Size should be 7 (owner sets it in Game Settings).

## 3. Systems (Luau scripts)
| Script | Type / location | Owns |
|---|---|---|
| Config | ModuleScript, ReplicatedStorage | **Source of truth for all balance**: rarities (name, weight, rate, color), timers, costs, `Upgrades` table, developer products (IDs, off sale), FormatNumber |
| PlayerData | ModuleScript, ServerScriptService | DataStore load/save, profile defaults (Stardust, TotalEarned, SpeedLevel, Pads, Comets, Upgrades, Discovered, receipts…) |
| MapBuilder | ModuleScript, ServerScriptService | Builds the whole world procedurally at runtime: crater, 7 plots, Starport hub, zones, sky |
| Leaderboards | ModuleScript, ServerScriptService | Two global SurfaceGui boards (lifetime earned, best income) |
| GameServer | Script, ServerScriptService | Comet spawns, carrying, deposits, stealing, bonking, shields, upgrades and their visuals, purchases, income loop, autosave |
| GameClient | LocalScript, StarterPlayerScripts | HUD, shop, upgrades menu, offline popup, intro cutscene, tutorial beam, sounds, camera shake, responsive phone layout |

- **Remotes** (`ReplicatedStorage.Remotes`): `Notify`, `Fx` (Impact/Pickup/Deposit/Bonk/Alarm/Purchase/Upgrade/Shower/Uplink), `Knockback`, `OfflinePopup`, `Request` (Ready, CollectOffline, BuySpeed, BuyPad, Shield, BuyUpgrade+key, TutorialDone).
- **Player attributes:** Rate, SpeedLevel, Pads, CometCount, ShieldUntil, FreeShieldReadyAt, StarterPackBought, TutorialDone, BoostUntil, Discovered, Carrying, PlotIndex, TotalEarned, `Up_<UpgradeKey>`, ObsLevel. Workspace attribute: `NextShowerAt`.
- **DataStores:** `CatchAComet_v1` (key `player_<UserId>`), and the OrderedDataStores `CatchAComet_TopEarned_v1` and `CatchAComet_TopIncome_v1`.
- **Observatory upgrades:** Telescope, Refinery, Tractor, ShieldGen, Alarm, Vault, Uplink. Pads 3–12.
- Script copies on disk: the **git repo** `D:\Roblox games\CatchAComet` in Rojo layout (`src/ReplicatedStorage`, `src/ServerScriptService`, `src/StarterPlayer/StarterPlayerScripts`, `default.project.json`), kept byte-identical with Studio. GitHub (private): **https://github.com/mikeyislost/catch-a-comet**, branch `main`. Claude pushes after each commit.

## 4. World layout (studs)
- Crater radius 85 at the origin, with a glowing impact core (radius 13). Ground top is y = 0.
- 7 plots in a ring at radius 288. Each plot is **180 × 180** (since 2026-12-05, for 7-player servers; neighbouring lots' inner corners are about 10 studs apart) and starts as a bare slab that grows through the 47 `BaseBuild` stages; its local **−Z faces the crater**. The 47 greybox stages were laid out for the old 90-stud lot and sit in its middle until Eli's v2 whole-building plan replaces them. Greybox pieces live in `UpgradeVisuals` and keep stable names so meshes can replace them.
  - Observatory tower: cylinder Ø9 × 18 at local (25, 9, 25), with a **dome Ø12 centred at y = 18** on top.
  - Telescope: a tube about 12 long pointing toward the crater, tilted up 35°.
  - Deposit (drop zone): 16 wide at local (0, 1.2, −78), at the front of the lot (radius about 210, about 125 studs from the crater rim). Comet pads: Ø8, rows at z = −2, 9, 20 and columns at x = −24, −12, 0, 12.
  - Upgrade machinery: refinery tanks along the back wall (x −27…−9, z 27), vault (6, 27), shield pylon (26, −26), turret (−26, −26), dish and satellites above the dome.
- Starport hub: a plaza (radius 42) at angle π/7 (about 25.7°, the gap between plots 1 and 2), radius 360 (66 studs clear of each lot), with kiosks, a comet sculpture, the Comet Index wall and leaderboards.
- World edge: cliff ring at radius about 550. Sky: a ringed planet and a moon (far away, Persistent streaming).
- StreamingEnabled is **on**, so far-off content streams in as you approach.

## 5. Art direction
- **Night sky, neon sci-fi.** A dark violet-blue world (ground about RGB 72,74,98) with glowing accents, bloom and a soft violet atmosphere.
- **Comet rarity colors** (from Config): Common (170,190,210), Uncommon (90,220,120), Rare (70,150,255), Epic (180,90,255), Legendary (255,170,40), Cosmic (255,80,200).
- Each plot has an accent color (blue, red, green, gold, purple, teal, orange, pink, lime, grey).
- **Chunky, readable shapes**, legible at phone size and from 50+ studs. Neon is reserved for things that matter (comets, pads, paths, trims).
- The current map is built from basic parts (about 1,400). New meshes should look like an upgrade of that style, not something foreign to it.
- **High Detail toggle:** heavier decorative models load only when it's on (off by default on phones and low-end devices). Gameplay never depends on them.

## 6. Naming: parts the code depends on (never rename)
- Workspace folders: `Map`, `Plots`, `Comets`, `Leaderboards`. Plot models: `Plot1`…`Plot7`.
- Inside each plot: `Floor`, `Deposit`, `Pad1`…`Pad12` (each with a `LockLabel` billboard), `SignAnchor`, `ShieldBubble`, `Telescope` (resized by code), and the folders `PlacedComets` and `UpgradeVisuals`.
- Upgrade machine parts (rebuilt by code inside `UpgradeVisuals`): RefineryTank/RefineryFluid/RefineryCap, Vault/VaultDoor, ShieldPylon/ShieldOrb, TurretBase/TurretHead/TurretBarrel/AlarmLight, DishMast/Dish/DishCore, Satellite/SolarPanel/SatLight, TelescopeLens.
- Comets: Part `Comet` with attributes `Rarity` and `State` (Falling/Arena/Carried/Placed).
- Hub kiosk prompts: `OpenUpgrades`, `OpenShop`, `OpenCustomize`.
- A mesh that replaces a procedural part **keeps the same name**, or comes with a note saying which part it replaces.

## 7. Asset pipeline: Blender → Roblox
- **Scale:** 1 stud ≈ 0.28 m (character about 5 studs tall). Simplest approach: **model with 1 Blender unit = 1 stud** (Unit System None or Metric with Unit Scale 1), then **check the size in the Studio 3D Importer preview on the first import** and record the scale factor that works here. If you work in real metres instead, multiply by 1/0.28 ≈ 3.57.
- **Budget:** under 20k triangles per mesh, and **aim for 1–5k for props**. Prefer several small meshes over one huge one, and reuse instances.
- **Clean-up before export:** apply all transforms (scale 1, rotation 0), recalculate normals outward, merge by distance, no n-gons on curved surfaces, **origin at the base centre** (bottom of the object), forward = −Z in Roblox terms.
- **Textures:** PBR at **1024 px max** (Color/Albedo, Normal, Roughness, Metalness), applied in Studio as a **SurfaceAppearance**. Prefer plain colors and Neon material in Studio where possible (cheaper on phones).
- **Export:** `.fbx` (preferred) or `.obj`, one asset per file, named like `CAC_<AssetName>_v01.fbx`.
- **Import:** Studio's 3D Importer (Claude does this). **No scripts inside models**, and Claude strips any it finds.
- **Folders (outside the vault):**
  - `.blend` sources: `D:\Roblox games\CatchAComet_Art\Blender\`
  - Exports: `D:\Roblox games\CatchAComet_Art\Exports\<task>\`
  - Game marketing captures: `D:\Roblox games\CatchAComet\marketing\`
  - Product icons: `D:\Roblox games\CatchAComet\icons\`

## 8. Known limits
- The code is on GitHub at https://github.com/mikeyislost/catch-a-comet (private). ChatGPT reads it through its GitHub integration if mikey grants it access to the repo. Claude pushes after each commit.
- ChatGPT can't be triggered from Obsidian. Every handoff goes through mikey (see [[Workflow]]).
- Claude can't watch the Studio viewport while the Studio window is minimized (screenshots come out blank).
- Nothing is published. Publishing, game settings and Robux products are the owner's call.
