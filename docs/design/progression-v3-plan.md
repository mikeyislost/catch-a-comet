# Progression v3 plan: rebirth as prestige (DRAFT; tier gates built in place v52)

2026-12-05. Plan only: no prices or gates are changed in the game until mikey approves.
Sim: `tools/progression_v3_sim.py` (run it to reproduce every number below).

## The problem
Today all 76 steps are reachable before the first rebirth, and Rebirth is the last button. After
that there is nothing left but "rebirth", and a rebirth only replays the same 76 steps faster.

mikey's rule: rebirth must unlock *more* game. Everything after the first rebirth unlock is much
harder, and each rebirth lets you get further than the run before (example: the Research Lab
needs Rebirth 1).

## Tiers
A step's tier = the number of rebirths you need before its button appears. Tier 0 is today's
core build, which ends at Observatory Lv 25 (rebirth needs 20) and 8 pads.

| Tier | Needs | New steps | What's new to do |
|---|---|---|---|
| 0 | - | 47: B1-B9 (to Upper Planetarium), Pads 2-8, Speed 1-6, Telescope 1-5, Refinery 1-4, Tractor 1-3, Vault 1-4, Shield 1-4, Alarm 1-3, Uplink 1-2 | The core build, then the first rebirth |
| 1 | Rebirth 1 | 8: **Research Lab**, Pad 9, Speed 7, Telescope 6, Refinery 5, Tractor 4, Alarm 4, Vault 5 | Research Points and Rarity Research; Celestial window; Rebirth Shop opens |
| 2 | Rebirth 2 | 8: **Control Room and Dish Tower**, Pad 10, Speed 8, Telescope 7, Refinery 6, Uplink 3, Shield 5, Alarm 5 | Uplink 3 pings; Nebula window; new perk slot (proposal: Core Engine income perk) |
| 3 | Rebirth 3 | 7: **Dome and Telescope**, Pad 11, Speed 9, Telescope 8, Refinery 7-8, Tractor 5 | The big dome (T2/T3 dome meshes); Quasar window |
| 4 | Rebirth 4 | 6: Pad 12, Speed 10, Telescope 9-10, Refinery 9-10 | Maxing out; Supernova window. **Needs a new building (decision)** |
| 5+ | Rebirth 5+ | none yet | **Needs new content (decision)**: today R5 is "wait and rebirth" |

Rebirth requirement per tier (proposal): your tier's building plus its top pad
(R0→1: Obs Lv 20 + 8 pads as today; R1→2: Lab + Pad 9; R2→3: Control Room + Pad 10; R3→4: Dome + Pad 11).

## Cost curve
- Tier 0 keeps today's live prices (already fitted: no wait over 1.4 min in the sim).
- Each later tier is priced as (income when you reach the step) x (target seconds). The target
  rises inside the tier and from tier to tier: T1 120→200 s, T2 150→240 s, T3 180→270 s, T4 210→300 s.
- Each rebirth slides the rarity window up one tier (x3 income), so new-tier prices are much
  higher than today's (Lab 16K → 118K, Refinery 10 183K → 107M). Old tiers get cheap on a re-run.
- Rebirth cost = N minutes of end-of-run income, N = 5, 6, 7, 8, 9, 10 for rebirth 1..6
  (139K, 1.7M, 9.1M, 44M, 227M, 497M). Today: 500K x3 per rebirth.

## Run times (sim, solo, median of 30 runs)

| Run | Steps (new) | Full run 1x | At 10x | Longest wait | Waits > 2 min | New-tier waits |
|---|---|---|---|---|---|---|
| Today (R0, all 76) | 76 | 38.8 min (bot: 98.8) | 3.9 min | - | - | - |
| R0 | 47 | 21.9 min | 2.2 min | 1.4 min | 0 | - |
| R1 | 55 (8) | 33.8 min | 3.4 min | 3.3 min | 7 | 1.8-3.3 min |
| R2 | 63 (8) | 42.2 min | 4.2 min | 3.9 min | 7 | 1.9-3.9 min |
| R3 | 70 (7) | 46.5 min | 4.7 min | 4.3 min | 6 | 2.0-4.3 min |
| R4 | 76 (6) | 51.2 min | 5.1 min | 4.4 min | 6 | 3.4-4.4 min |
| R5 | 76 (0) | 30.9 min | 3.1 min | 2.7 min | 2 | - (no new tier) |

"Full run" includes the rebirth cost. Every new tier lands in the 2-5 minute band, each tier
takes longer than the one before, and each rebirth reaches steps the previous run couldn't.
R5 gets *shorter* because there is nothing new: that's the content gap below.

**About the numbers:** the sim's trip model is faster than the bot (today's 76 steps: sim 38.8 min,
10x bot 98.8 sim min, since the 10x bot can't walk 10x faster). Use the sim for the shape and the
ratios; the bot re-measures once the tiers are built (it can't play gates that don't exist yet).

## Decisions for mikey
1. Approve the tier split above (Lab needs R1, Control Room R2, Dome R3, the top levels R4)?
2. Approve the new-tier price curve (2-5 min per step, rising per tier) and the rebirth cost rule
   (5-10 minutes of end-of-run income, instead of 500K x3)?
3. Tier 4 and 5+ need new content. Options: a new wing per rebirth (e.g. Star Forge, Orbital Ring),
   more rarity research, more perks, or a second pad floor. Which direction?
4. Rarity Research: keep "rebirth OR research, whichever comes first", or make research stack
   on top of rebirths (more reason to use the Lab)?

## New wings after Rebirth 4 (candidates, mikey picks)
Each wing changes how you play, not just a number. Prices follow the approved rule (2-5 min a step).

| Rebirth | Wing | Mechanic | What changes for the player |
|---|---|---|---|
| 5 | **Star Forge** | Carry 3 comets of one rarity into the forge; after a 90 s burn it makes a Forged Star that sits on a pad and earns like the next rarity x1.5. Forge levels: shorter burn, a second slot | A new choice per comet: place it now, or save three to fuse. A reason to keep catching when pads are full |
| 6 | **Orbital Ring** | Deliveries within 20 s of each other build a chain; at 10 links the ring charges. Press it for 60 s of x2 income on all pads and meteors pulled toward you | Rewards active, fast play and timing the boost with a shower |
| 7 | **Deep Vault** | Store comets instead of placing them. Stored comets gain value (+1% a minute, up to x2) and can't be stolen; sell or place later | A cash-out decision, a bank for offline play, and a counter to thieves |
| 8 (spare) | **Bounty Board** | Rotating requests ("bring a Nebula", "3 Rares in 2 min") pay Star Cores or a rarity reroll | Short goals between big buys, and another source of Star Cores |

## Not covered yet
2-7 player servers, steals and bonks, pity, research effects, offline earnings, and Robux boosts.
