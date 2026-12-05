---
tags: [catch-a-comet, modeling, brief]
status: open, for Eli (ChatGPT)
updated: 2026-12-05
---
# Modeling brief v1 for Eli

mikey: many models look scuffed, especially the bonk sticks and their skins and the meteors. Eli models while Claude keeps building the game. **Nothing in the game changes until each mesh has been imported and checked.**

## 1. What's in the game now (inventory, 2026-12-05)

Almost everything is built from code out of Roblox primitive parts (blocks, balls, cylinders, wedges). The only uploaded meshes are Eli's three dome tiers (T1–T3).

**Size of the build today:** each built-out base is about 355 parts (an empty lot is 63). The crater and zones are about 480 parts and the Starport about 73.

| Item | Source now | Parts | Grade | Why |
|---|---|---|---|---|
| **Bonker (Classic)** | code: cylinder-ish block + ball | 2 | **Scuffed** | Pink ball on a yellow stick, no grip, no shape |
| **Bonker skins (Star Wand, Hammer, Rubber Chicken)** | code: recoloured handle + head (+ beak) | 2–3 | **Scuffed** | Same stick with a different ball or block. The "chicken" is a yellow ball with a block beak |
| **Comets / meteors (all rarities)** | code: one neon ball + light + sparkles, bigger per rarity | 1 | **Scuffed** | A glowing sphere. Every rarity has the same shape, and there's no rock, ice or core |
| Comet on a pad / carried | same part as above | 1 | **Scuffed** | Same sphere |
| Comet Index plinths + orbs (base gallery and Starport wall) | code: column + neon ball | 2 each | **Scuffed** | Plain columns. Need 12 (one per rarity), with a locked look |
| Alarm turrets | code: base, armor, head, barrel, sensor | 5 each | **Scuffed** | They read as boxes on posts, and they're seen up close at the front of every base |
| Telescopes (hall telescope + dome telescope) | code: cylinders + rings | ~10 | **Scuffed** | Hero piece of the game, currently pipes |
| Crater boulders, rocks, spires | code: balls and wedges | ~130 | **Scuffed** | Blobby spheres; the crater is the main arena |
| Zone mushrooms | code: stem + cap | 56 | OK | Readable, but they could share a style pass later |
| Crater crystals | code: rotated blocks | ~60 | OK | Neon reads fine at a distance |
| Cliffs, floating islands | code: wedges / blocks | 64 | OK | Background, fine for now |
| Dome T1–T3 | **Eli meshes** | 1 | **Good** | Last time the accent ring got merged into one mesh, so colour cosmetics can't recolour just the trim |
| Observatory building (walls, rotunda, wings, stairs) | code: greybox from the v2 plan | ~300 | OK | Greybox; a mesh pass is a separate later job |
| Shield pylons | code: base, column, coil | 3 each | OK | Simple but clear |
| Refinery tanks, vault cells, dish tower | code | ~30 | OK | Greybox-level |
| Comet pads + footings | code: slabs | 2 each | OK | Functional; a mesh would be nice later |
| Deposit portal | code: ring + effects | ~3 | OK | Effects carry it |
| Starport lobby (lamps, benches, pillars, comet sculpture) | code | 73 | OK | Fine for a lobby; the comet sculpture should match the new comets later |
| Sky planet / ring / moon | code: balls | 3 | OK | Far away, fine |
| Landing marker | code: neon disc | 1 | OK | Functional on purpose |
| Cosmetics (themes, trims, pads, trails, portals, signs) | code: colours, materials, particles | — | OK | They recolour other models; the only modelled cosmetics are the Bonker skins |

**8 items are Scuffed.** The worst are the Bonker and its skins, the comets, and the Index plinths.

**New for Phase 4** (not in the game yet, model after the list below):
- Stardust fragments (a small pickup)
- Research Lab equipment, in 3 tiers
- Rebirth-only dome, trail and title props

## 2. Rules for every model

- **Format:** FBX, one file per item. Each piece is its own mesh with a clear name, for example `Bonker_Hammer_Handle`, `Bonker_Hammer_Head`, `Comet_Rocky_Body`.
- **Accent and Glow are separate meshes**, every time. Name them `<Item>_Accent` and `<Item>_Glow`. Roblox merged the dome trim last time. The game recolours Accent (rarity, cosmetics) and makes Glow neon in code.
- **A glow is a mesh, not a light.** No lights, cameras, empties, scripts, rigs or extra objects in the file.
- **Origin** at the base centre (bottom middle) of the item. Exception: hand tools, where the origin is at the grip point (see below).
- **Scale in studs:** 1 Blender unit = 1 stud. A player is about 5 studs tall. Sizes are listed per item below.
- **Triangle targets:**
  - Hero pieces (telescope, turret): 2,000–4,000.
  - Small props (plinth, fragment, boulder): 500–1,500.
  - Bonker tools: about 1,000–2,000.
  - Comets: about 800–1,500 each (body + accent + glow together).
- **Style:** match the observatory. Warm concrete, steel, copper, dark trim. Chunky, readable silhouettes that read at phone size. **Neon only for functional bits** (glow cores, rarity accents, indicator lights), never whole surfaces.
- **Materials:** don't bake textures. Use flat colour per mesh; the game applies Roblox materials (Metal, Concrete, Wood and so on).
- Also send a front and side screenshot of each item, and its triangle count.

## 3. What to model, in priority order

### (a) Bonker tools and skins

Each is a **handle mesh + head mesh** (plus `_Accent` / `_Glow` where listed). The head is attached to the handle.

- **Grip point:** the file origin is where the hand holds it, about 1.2 studs from the bottom of the handle. The handle points up +Y. Same reach for every skin: about 4 studs of handle and a head of about 2 studs, so bonk range stays fair.

| Skin | Look | Separate pieces |
|---|---|---|
| Classic | A chunky foam-rubber bonk mallet with a striped wrapped grip, playful | Handle, Head, Accent (stripes) |
| Star Wand | Slim wand with a five-point star head | Handle, Head, Glow (star core) |
| Hammer | Workshop hammer: wood handle, steel head, copper band | Handle, Head, Accent (band) |
| Rubber Chicken | A proper rubber chicken held by the feet: body, beak, comb, floppy neck | Handle (legs), Head (body), Accent (beak + comb) |

Room for more skins later in the same style.

### (b) Meteors and comets

**One base shape per rarity family**, each split into Body + Accent + Glow. The code puts the rarity colour on Accent and Glow and scales the comet per rarity, so one family covers two rarities.

| Family | Rarities | Shape idea |
|---|---|---|
| Rocky | Common, Uncommon | Cratered rock, glowing cracks (Glow) |
| Icy | Rare, Epic | Rock with ice shards growing out (Accent) |
| Crystal | Legendary, Cosmic | Crystal cluster around a bright core (Glow) |
| Stellar | Celestial, Nebula | Smooth stone ringed by a halo band (Accent) |
| Exotic | Quasar, Supernova | Split rock with energy jets out both poles (Glow) |
| Void | Void, Singularity | Dark obsidian sphere with a bright ring (Accent) and an inner core (Glow) |

- Size: about 3.5 studs across for the smallest. The code scales up per rarity.
- Origin: centre of the comet (an exception, because comets are carried overhead and spun).
- Tails and sparkles stay as particles in code; don't model them.
- A generic **"unrevealed meteor"** shape is also needed, since comets fall without a rarity and reveal it on pickup. Use plain dark rock with a dim Glow.

### (c) The other scuffed pieces

1. **Comet Index plinth + orb holder:** a plinth about 6 studs tall and 3 studs wide, a cradle for the orb (orb = a comet mesh at small scale), and a `_Glow` ring that lights when that rarity is found. 12 of them go in a ring of radius 13, so keep it under 4 studs wide.
2. **Alarm turret** (hero, 2,000–4,000): base, armoured body, rotating head (separate mesh so it can turn), barrel, `_Glow` sensor eye. About 6 studs tall.
3. **Telescopes** (hero): the hall telescope (14-stud tube) and the big dome telescope (about 34-stud tube on a fork mount). Tube, mount, lens rings as `_Accent`, lens as `_Glow`.
4. **Crater rocks:** 3 boulders and 2 spires, as a kit to reuse at different sizes. Dark basalt with an optional `_Glow` lava vein.

## 4. Hand-off

- Drop the FBX files plus screenshots in `AI_Collaboration/Incoming/`, with a note listing file → item → triangle count.
- Claude imports each one into a test area (scripts stripped), checks scale, grip point and the Accent/Glow split, and shows mikey screenshots.
- Only after mikey OKs it does the mesh replace the code-built version.
