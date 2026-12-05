---
tags: [catch-a-comet, balance, plan]
status: planned (not built)
updated: 2026-12-05
---
# Phase 4 plan: pacing, comet rarities, Rebirth Shop

Asked for by mikey on 2026-12-05. Research input: the Study group on the canvas. Its main point is to pace purchases evenly rather than exponentially, so a player who waited 5 seconds early on is not waiting 5 minutes later.

Nothing here is built yet. Numbers are starting values for the Phase 4 balance pass.

## The problem (mikey)

> "there is a steep curve where you really arent doing much and it gets kind of boring. especially after multiple rebirths … you just sit there in the middle waiting for the next epic/legendary comet to drop."

Why it happens in the current numbers (`Config.luau`):

- **Too few comets per player.** One drop every 12 s is shared by up to 7 players. That is about one comet per player every 84 s, and Rare or better is only 15% of drops. Most of a session is waiting.
- **Commons stop mattering.** Once the pads hold Rare+, a Common is worth nothing to you. You only care about the roughly 5% Epic+ drops.
- **Prices grow exponentially, income doesn't.** Upgrades use `Base × Growth^L` (1.9–4×), and pads go ×3 to 1.64M. Income grows mostly by luck.
- **Rebirth gets slower every time.** Rebirth cost grows ×3 (500K, 1.5M, 4.5M, 13.5M), but the reward is only +25% income, added each time.
  - Rebirth 4 costs 27× rebirth 1 but pays only 1.75× income.
  - So the 4th run takes roughly 15× longer than the 1st.

## 1. Pacing and downtime

### Pacing targets (active play, one player)

| Stage of a run | Wait for the next purchase |
|---|---|
| First 5 min | 10–30 s |
| 5–20 min | 30–90 s |
| 20 min to rebirth | 1–3 min |
| Hard cap at any stage | **5 min** |
| Whole run to rebirth | 1st run 45–60 min; later runs 30–45 min, kept flat by the Rebirth Shop perks |

### Pricing method

Stop pricing with `Base × Growth^L`. Price each of the 76 build-order steps (plus speed) as:

**income you'll have at that step × target seconds for that step.**

- A small sim script (`tools/economy_sim.py`) models catches per minute, the drop table, pads and Refinery. It writes out the cost table, so costs follow income instead of running away from it.
- Pad11 (547K) and Pad12 (1.64M) get re-priced by the same rule.
- Rebirth cost growth is set to match the income jump a rebirth gives (see the sliding drop table in section 2), so every run takes about the same time.

### Less downtime (v1 picks, in priority order)

1. **Enough comets for everyone.** Keep at least 2 catchable comets per player in the crater, topped up straight away when one is grabbed. Single drops become per player, not per server. Showers stay as the big moment.
2. **Bad-luck protection (pity meter).** Guarantee an Epic+ within every 15 catches, shown as a meter on the HUD. Rebirth Shop perks shorten it.
3. **Stardust fragments.** Small pickups scattered across the crater that respawn. Walk over one to collect about 5–10 s of income. There is always something to grab on the way out and back.
4. **Bounties.** 3 rotating short tasks, for example "catch 5 comets", "deliver a Rare+", "bonk a carrier". They pay Stardust and Research Points (and Star Cores at higher tiers). These are the "quests" already planned for Phase 4.
5. **Next-upgrade pointer.** A beam or arrow from the player to the next build button they can afford, shown when they have enough Stardust. Right now only the nearest button shows its name.
6. Later: mini-events every ~90 s between showers (a Golden comet race, a fragment rain, a 30 s double-value window).

### Measuring it (Test Log)

- For each stage, log the seconds from one purchase to the next affordable one.
- Do a timed solo run (fresh test account) to Observatory Lv 20 and 8 pads.
- Do a 2-player run, then the 7-player test.
- Pass if no wait goes over 5 min and run 1 takes 45–60 min.

## 2. Comet rarities: a 12-tier ladder (room for 20)

The first six stay exactly as they are, so current saves and income don't change. Each new tier is worth about ×3 the one below.

| # | Rarity | Stardust/s | Colour | How you unlock it |
|---|---|---|---|---|
| 1 | Common | 1 | grey-blue | start |
| 2 | Uncommon | 3 | green | start |
| 3 | Rare | 10 | blue | start |
| 4 | Epic | 35 | purple | start |
| 5 | Legendary | 120 | orange | start |
| 6 | Cosmic | 500 | pink | start (0.1%) |
| 7 | Celestial | 1,500 | pale gold | Lab research, tier 1 |
| 8 | Nebula | 4,500 | violet-teal | Lab research, tier 2 |
| 9 | Quasar | 13,500 | electric cyan | Rebirth 1 |
| 10 | Supernova | 40,000 | white-yellow | Rebirth 2 |
| 11 | Void | 120,000 | black with purple rim | Rebirth 3 + Lab research, tier 3 |
| 12 | Singularity | 360,000 | black with white ring | Rebirth 5, or a Rebirth Shop purchase |

Tiers 13–20 are left for events, limited comets and later rebirths.

### Sliding drop table (the key change)

Adding rarer tiers alone would mean *more* waiting. So the drop table is a **6-tier window**.

- The window uses the current weights: 60 / 25 / 10 / 4 / 0.9 / 0.1.
- Each new tier you unlock slides the window up one. The lowest tier stops dropping.
- After Rebirth 1, Commons stop falling, so every catch is useful again.
- Income goes up about ×3 for each step the window moves. That matches a ×3 rebirth cost, so runs stay the same length.
- In code it is just an offset into `Config.Rarities`. The Telescope's "+1 rarity" bump keeps working.

Later variety at low cost: variants (Shiny ×2, Golden ×5) on any tier. That gives 12 tiers × 3 Index entries without new rarities.

### Mixed lobbies: everyone has their own drop table (decided 2026-12-05)

Players in one server can be at different rebirths and research levels, so the drop table can't be shared.

1. Comets fall as **generic meteors** with no rarity.
2. On **pickup**, the server rolls the rarity from **that player's own drop table** (their window, research and Telescope) and stores it on the comet, server-side only.
3. The rarity is **revealed on pickup**. A stolen or bonked comet keeps its rarity.
4. The pity meter, Comet Index and Research unlocks are **per player**.
5. The shared spawn rate and lobby size stay the same, so the crater doesn't flood.

Side effect: players can no longer spot the best comet from a distance. Shower meteors (and the impact core) are still the "lucky" ones to run for. The economy sim assumes this.

## Built 2026-12-05 (place version 41): per-player meteor rolls and the 12-tier ladder

- **Meteors fall unrevealed.** Rarity is rolled on pickup from the grabber's own window, then revealed with a pop and a colour change. The rarity sticks through drops, bonks and steals.
- **Lucky meteors:** shower meteors, and the 20% of single drops that land in the glowing core, roll at x3 luck.
- **Satellite Uplink** (mikey's pick via the decision card, relayed): pings where lucky meteors land, and adds +0.5 luck per level to every meteor you grab.
- **Unlock rule** (mikey's pick via the decision card, relayed): each rebirth OR each research tier unlocks the next rarity, whichever comes first. Research lets players get ahead between rebirths, and the 6-tier window slides up with each unlock.
- **Pity is per player:** the window's 4th tier is guaranteed within 15 grabs.
- **The Comet Index** has 12 plinths ("Locked: rebirth or research" until unlocked). The Starport wall shows 2 rows of 6, and the HUD Index shows 12 dots.
- **Not built yet:** the Research Lab, so only rebirths unlock new tiers for now.

### Research Lab (a room inside the observatory, decided by mikey on 2026-12-05)

- A room inside the observatory, built as a mid-run step. It fits one of the ground-floor wings. Its equipment fills in as research tiers are bought.
- It spends **Stardust + Research Points**. RP come from catches (more for higher rarity) and bounties.
- Research tiers:
  - Celestial
  - Nebula
  - Void
  - pity −3
  - fragment value +50%
  - later, Comet Fusion: 3 of one rarity become 1 of the next, which uses up spare low comets
- Research is kept through Rebirth, so it is long-term progress.

### Comet Index

- One plinth per rarity, so 12.
- The current ring (radius 13 on the upper floor) fits 12 at about 6.8-stud spacing. Check this in the greybox.
- If variants are added, a second gallery wing will be needed.
- Plinths for locked tiers show "Locked: Rebirth 2" (or the research needed) as a goal.

## 3. Rebirth Shop

Each rebirth pays **Star Cores**: 3 + the rebirth number, so 4, 5, 6 and so on. Higher bounties pay a few extra Star Cores.

**Decided (mikey, 2026-12-05):** the flat +25% income per rebirth is gone, and it was removed from the game the same day. The income bonus is now the Core Engine perk, bought with Star Cores. Nobody has rebirthed for real yet, so there are no saves to migrate. Until Rebirth Shop v1 is built, a rebirth gives no reward, and the dialog says the shop is coming soon.

| Perk | Effect per level | Cost (Star Cores) | Max |
|---|---|---|---|
| Head Start | Start each run with +1 pad | 1, 2, 3, 4 | 4 |
| Seed Fund | Start each run with 5 min of last run's income | 2 | 3 |
| Keep the Lens | Keep 2 Telescope levels through rebirth | 2 | 5 |
| Lucky Sky | +5% weight on Rare+ | 3 | 5 |
| Pity Pal | Pity meter −2 catches | 2 | 4 |
| Swift Boots | +2 base walk speed | 2 | 5 |
| Long Arms | +3 studs grab range and fragment magnet | 1 | 3 |
| Comet Drone | A drone brings one Common/Uncommon home every 60 s (−10 s per level) | 8 | 3 |
| Quick Shield | Free shield recharges 10 s faster | 1 | 5 |
| Collector | +1% income per Index entry found | 3 | 3 |
| Night Shift | +10% offline rate | 2 | 3 |
| Core Engine | +10% income, permanent (replaces the old +25% per rebirth) | 2, 3, 4 … | 10 |
| Exclusives | Rebirth-only dome, trail, title | 5 each | 1 |

**Something new every rebirth:**
- R1: Rebirth Shop opens, Quasar unlocks and the window slides.
- R2: Supernova and an exclusive dome.
- R3: Void and Comet Fusion.
- R4: an exclusive trail.
- R5: Singularity.
- Each one is shown on the Rebirth confirm dialog.

## Economy sim results (2026-12-05, report only, nothing applied)

The sim is `tools/economy_sim.py`, using today's 76 stages from Studio (`tools/stages_current.json`). The full output is in `tools/sim_report.txt`. It is a median of 40 runs, one player buying the build order in sequence, with rarity rolled on pickup.

| Scenario | Run to Rebirth | Waits > 5 min | Longest waits |
|---|---|---|---|
| Today, solo | 79 min | 2 | Pad12 14 min, Pad11 6 min |
| Today, 7 players | 118 min | 4 | Pad12 22 min, B11 7 min, Rebirth 7 min |
| Today's prices + comet top-up | 82 min | 2 | Pad12 17 min, Pad11 7 min |
| **Proposed prices + top-up, 7 players** | **56 min** | 1 (Rebirth, 5.4 min) | Refinery10 2.5 min, Pad12 2.2 min |
| Proposed + top-up, solo | 55 min | 1 (Rebirth, 6.7 min) | |
| Proposed, no top-up, 7 players | 78 min | 1 (Rebirth, 8.8 min) | 10 waits over 2 min |

Proposed price changes. Only 20 steps change, all cheaper except Rebirth; the other 56 stay as they are:

| Step | Now | Proposed |
|---|---|---|
| B2 / B3 / B4 | 650 / 1,500 / 2,500 | 580 / 850 / 1,200 |
| B5 / B6 / B7 | 6,000 / 12,000 / 25,000 | 2,400 / 3,800 / 5,800 |
| B8 / B9 / B10 / B11 | 35K / 50K / 80K / 150K | 8.9K / 14K / 20K / 27.2K |
| Uplink 1 / 2 / 3 | 2,500 / 10,000 / 40,000 | 2,000 / 7,100 / 26,600 |
| Vault 5 | 45,697 | 38,100 |
| Pad10 / Pad11 / Pad12 | 182K / 547K / 1.64M | 110K / 142K / 159K |
| Refinery 9 / 10 | 153.6K / 307.2K | 120.4K / 183.2K |
| Rebirth (first) | 500K | 507K (≈ 5 min of end-game income) |

What it says:
- The building steps (B5–B11) and Pad10–12 are the walls, and the comet top-up is worth about 30% of run time on its own.
- With both changes, run 1 lands in the 45–60 min target, and only the final Rebirth goal goes slightly over 5 min. That one is on purpose.

Limits: no stealing or bonking, no offline earnings, perfect buying, and the trip time is a rough estimate (160 studs each way). Check against the timed playtest.

## Admin panel v1 (Phase 4 testing tool, built 2026-12-05)

- **Opening it:** F8 or the ADMIN button. Only shown to players the server marks as admin: the UserId must be in `ServerScriptService.AdminList` (kept out of git), and the server must be Studio or have `Config.AdminEnabled = true`.
- **Server-side checks:** every command goes through one RemoteFunction, and the server re-checks it with types and ranges clamped. Requests from non-admins are refused and logged.
- **Logging:** every action is printed and appended to the `CatchAComet_AdminLog` DataStore (last 200).
- **Sandbox:** any change to a player's data switches saving off for that player's session, so tests never overwrite a real save. "Reset my save" is a session-only fresh start, behind a confirm click.
- **Commands:**
  - Player: set or add Stardust, set any upgrade or Speed level, set pads, jump to build step N, force Rebirth (server checks still apply)
  - Drops: spawn a comet of a rarity, start a shower, pause drops, set the drop interval, shield on or off, income multiplier
  - Testing: teleport to the crater or a base, next-buy timer, High Detail toggle, pacing measurement (time between purchases)
  - Server: player count, parts per plot, Config values
  - Cosmetics: unlock and equip any item for yourself

![Admin panel v1](admin-panel-v1.jpg)

## Build order (Phase 4)

1. Economy sim and cost table, then re-price pads, upgrades, build steps and rebirth.
2. Downtime v1: per-player comet top-up, pity meter, fragments, next-upgrade pointer.
3. Rarity ladder plus sliding window, 12 Index plinths and locked labels.
4. Rebirth Shop v1: Star Cores and the perk table above.
5. Research Lab room plus research tiers.
6. Bounties (the planned quests), then the 7-player test and tuning.

## Questions for mikey

- ~~Rebirth currency name~~ Decided: **Star Cores**.
- ~~Rarity names~~ Approved: Celestial, Nebula, Quasar, Supernova, Void, Singularity.
- ~~Research room name~~ Decided: **Research Lab**, a room inside the observatory.
- ~~+25% per rebirth~~ Decided: dropped. The income bonus is the Core Engine perk.
