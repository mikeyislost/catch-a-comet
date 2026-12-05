"""Catch a Comet economy sim (Phase 4 pacing). Report only: it never touches the game.

Models one player running the 76-step build order to Rebirth:
- comets drop into the player's share of the crater (server drop interval x players),
  live 75 s, and the player walks out, grabs one, and carries it home
- comets are generic meteors: rarity is rolled on pickup from the player's own drop table
  (Phase 4 decision, 2026-12-05), so the player can't pick the best one by sight
- pads keep the best comets; a comet that doesn't fit is sold for 30 s of its income
- Telescope bumps rarity, Refinery multiplies income, Speed/Tractor shorten the trip
- the player buys the next stage in order as soon as they can afford it

Usage: python tools/economy_sim.py stages.json   (stages dumped from Studio: [id, kind, system, level, cost])
"""
import json, random, statistics, sys

RARITIES = [("Common", 60, 1), ("Uncommon", 25, 3), ("Rare", 10, 10), ("Epic", 4, 35), ("Legendary", 0.9, 120), ("Cosmic", 0.1, 500)]
DROP_INTERVAL, LIFETIME, SHOWER_INTERVAL, SHOWER_COUNT, SHOWER_LUCK = 12, 75, 300, 14, 3
TRIP_STUDS, SELL_SECONDS, START_PADS = 160, 30, 1


def roll(luck=1.0):
    w = [wt * (luck if i >= 2 else 1) for i, (_, wt, _) in enumerate(RARITIES)]
    return random.choices(range(len(RARITIES)), w)[0]


def run(stages, players=1, topup=False, seed=0):
    """Return (time each stage was bought, income when bought). topup = Phase 4 'always a comet for you'."""
    random.seed(seed)
    t, stardust = 0.0, 0.0
    lv = {"Speed": 0, "Telescope": 0, "Refinery": 0, "Tractor": 0}
    pads, comets = START_PADS, []
    arena = []  # (expires, luck); rarity is rolled on pickup
    next_drop, next_shower = 0.0, SHOWER_INTERVAL
    bought = []
    i = 0
    income = lambda: sum(RARITIES[c][2] for c in comets) * (1 + 0.1 * lv["Refinery"])
    while i < len(stages) and t < 6 * 3600:
        # spawn into this player's share of the crater up to now
        while next_drop <= t:
            arena.append((next_drop + LIFETIME, 1.0))
            next_drop += DROP_INTERVAL * players
        while next_shower <= t:
            for _ in range(round(SHOWER_COUNT / players)):
                arena.append((next_shower + LIFETIME, SHOWER_LUCK))
            next_shower += SHOWER_INTERVAL
        arena = [a for a in arena if a[0] > t]
        if not arena and topup:
            arena.append((t + LIFETIME, 1.0))
        # one trip: out, grab the best, carry home
        v = 16 + 2 * lv["Speed"]
        trip = TRIP_STUDS / v + TRIP_STUDS / (v * 0.7 * (1 + 0.05 * lv["Tractor"])) + 3
        if arena:
            best = max(arena, key=lambda a: a[1])  # shower meteors are luckier, so go for those first
            arena.remove(best)
            r = roll(best[1])
            if r < len(RARITIES) - 1 and random.random() < 0.03 * lv["Telescope"]:
                r += 1
            dt = trip
        else:
            r, dt = None, 2.0  # nothing to grab: stand and wait (the downtime mikey sees)
        stardust += income() * dt
        t += dt
        if r is not None:
            if len(comets) < pads:
                comets.append(r)
            else:
                low = min(comets)
                if r > low:
                    comets.remove(low)
                    comets.append(r)
                    stardust += RARITIES[low][2] * SELL_SECONDS
                else:
                    stardust += RARITIES[r][2] * SELL_SECONDS
        # buy as many stages in order as affordable
        while i < len(stages) and stardust >= stages[i][4]:
            sid, kind, system, level, cost = stages[i]
            stardust -= cost
            if kind == "Pad":
                pads = level
            elif system in lv:
                lv[system] = level
            bought.append((t, income()))
            i += 1
    return bought


def summarise(stages, players, topup, runs=40):
    times = [run(stages, players, topup, s) for s in range(runs)]
    n = min(len(b) for b in times)
    med_t = [statistics.median(b[k][0] for b in times) for k in range(n)]
    med_inc = [statistics.median(b[k][1] for b in times) for k in range(n)]
    waits = [med_t[0]] + [med_t[k] - med_t[k - 1] for k in range(1, n)]
    return med_t, med_inc, waits, n


def target_seconds(k, n):
    # mikey's pacing target: ~15 s early, rising gently to ~150 s, never above 300 s
    return min(300, 10 + 110 * (k / (n - 1)) ** 1.3)


def fit(stages, players, topup, rounds=6):
    """Re-price each step as (income when you reach it) x (target seconds), never above today's price
    (the goal is to cut the long waits, not to make cheap steps dearer). Order and kinds unchanged."""
    s = [list(x) for x in stages]
    for _ in range(rounds):
        med_t, med_inc, waits, n = summarise(s, players, topup, runs=20)
        for k in range(len(s)):
            inc = med_inc[k - 1] if 0 < k <= n else (med_inc[n - 1] if k > n else 1)
            want = max(50, inc) * target_seconds(k, len(s))
            if s[k][1] == "Rebirth":
                want = max(50, inc) * 300  # the last goal: ~5 min of end-game income
            if s[k][1] != "Rebirth" and want >= 0.9 * stages[k][4]:
                s[k][4] = stages[k][4]  # close enough: keep today's price
                continue
            s[k][4] = int(round(want, -1 if want < 1000 else -2))
    return s


if __name__ == "__main__":
    assert abs(sum(w for _, w, _ in RARITIES) - 100) < 1e-9
    stages = json.load(open(sys.argv[1]))
    fmt = lambda s: f"{s/60:5.1f} min" if s >= 60 else f"{s:5.0f} s  "
    for label, players, topup in [("Solo, today", 1, False), ("7 players, today", 7, False), ("7 players + comet top-up (Phase 4)", 7, True)]:
        med_t, _, waits, n = summarise(stages, players, topup)
        worst = sorted(range(n), key=lambda k: -waits[k])[:5]
        print(f"\n== CURRENT PRICES, {label}: bought {n}/{len(stages)} in {fmt(med_t[-1])}")
        print("   longest waits: " + ", ".join(f"{stages[k][0]} {fmt(waits[k]).strip()}" for k in worst))
        print("   waits > 5 min: %d, > 2 min: %d" % (sum(w > 300 for w in waits), sum(w > 120 for w in waits)))
    new = fit(stages, 7, True)
    json.dump(new, open("tools/proposed_prices.json", "w"), indent=0)
    for label, players, topup in [("7 players + top-up", 7, True), ("Solo + top-up", 1, True), ("7 players, no top-up", 7, False)]:
        med_t, _, waits, n = summarise(new, players, topup)
        worst = sorted(range(n), key=lambda k: -waits[k])[:3]
        print(f"\n== PROPOSED PRICES, {label}: bought {n}/{len(new)} in {fmt(med_t[-1])}, waits > 5 min: {sum(w > 300 for w in waits)}, > 2 min: {sum(w > 120 for w in waits)}")
        print("   longest waits: " + ", ".join(f"{new[k][0]} {fmt(waits[k]).strip()}" for k in worst))
    print("\nstep, current -> proposed")
    for a, b in zip(stages, new):
        print(f"{a[0]:12s} {a[4]:>9,} -> {b[4]:>9,}" + ("" if a[4] == b[4] else "   *"))
