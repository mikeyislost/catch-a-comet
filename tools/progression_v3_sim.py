"""Progression v3 sim (plan only: it never touches the game).

Rebirth as prestige: each rebirth unlocks a new tier of steps that the run before couldn't reach.
Models one solo player (same trip/drop model as economy_sim.py) playing rebirth 0, 1, 2, ...:
- the run buys every step of every unlocked tier in build order, then rebirths
- each rebirth slides the 6-tier rarity window up one (Phase 4 rule), pays 3 + n Star Cores,
  and the player spends them on perks (Swift Boots, Lucky Sky, Head Start), cheapest first
- tier 0 keeps today's live prices; tiers 1+ are priced as (income when you reach the step)
  x (that tier's target seconds), and the rebirth itself as a few minutes of end-of-run income

Usage: python tools/progression_v3_sim.py      (prints the tier table, prices and run times)
"""
import random, statistics

RATES = [1, 3, 10, 35, 120, 500, 1500, 4500, 13500, 40000, 120000, 360000]
WINDOW = [60, 25, 10, 4, 0.9, 0.1]
DROP, LIFETIME, SHOWER_EVERY, SHOWER_N, SHOWER_LUCK, CORE_CHANCE, CORE_LUCK = 12, 75, 300, 14, 3, 0.2, 3
TRIP_STUDS, SELL_S = 160, 30

# Today's live prices (bot log, 2026-12-05), in today's build order
LIVE = """B1 250|Pad2 100|Speed1 100|B2 580|Telescope1 400|Refinery1 600|Pad3 200|Speed2 220|Tractor1 500|B3 850|Vault1 1000|Shield1 800|Alarm1 700|Telescope2 760|B4 1200|Pad4 250|Speed3 484|Refinery2 1200|Uplink1 2000|B5 2400|Vault2 2600|Shield2 2000|Telescope3 1444|Tractor2 1200|B6 3800|Pad5 750|Speed4 1064|Refinery3 2400|Alarm2 1750|B7 5800|Vault3 6760|Uplink2 7100|Telescope4 2743|Shield3 5000|B8 8900|Pad6 2250|Speed5 2342|Refinery4 4800|Tractor3 2880|B9 14000|Telescope5 5212|Alarm3 4375|Shield4 12500|Vault4 17576|Lab 16000|B10 20000|Pad7 6750|Speed6 5153|Refinery5 9600|Uplink3 26600|B11 27200|Telescope6 9904|Tractor4 6911|Alarm4 10937|Vault5 38100|Speed7 11337|Refinery6 19200|Shield5 31250|Pad8 20250|Telescope7 18818|Alarm5 27343|Speed8 24943|Refinery7 38400|Tractor5 16588|Telescope8 35754|Pad9 60750|Speed9 54875|Refinery8 76800|Telescope9 67934|Pad10 109600|Speed10 120726|Refinery9 120400|Pad11 142100|Pad12 159100|Telescope10 129075|Refinery10 183200"""
LIVE = [(s.split()[0], int(s.split()[1])) for s in LIVE.split("|")]

# Proposed tiers: the rebirth count a step needs. Everything not listed is tier 0.
TIER = {}
for t, ids in {
    1: "Lab Refinery5 Telescope6 Tractor4 Speed7 Alarm4 Vault5 Pad9",
    2: "B10 Uplink3 Refinery6 Shield5 Telescope7 Speed8 Alarm5 Pad10",
    3: "B11 Refinery7 Tractor5 Telescope8 Speed9 Pad11 Refinery8",
    4: "Telescope9 Speed10 Refinery9 Pad12 Telescope10 Refinery10",
}.items():
    for i in ids.split():
        TIER[i] = t
TARGET = {0: None, 1: (120, 200), 2: (150, 240), 3: (180, 270), 4: (210, 300)}  # seconds per step, first..last
REBIRTH_MIN = {0: 5, 1: 6, 2: 7, 3: 8, 4: 9, 5: 10}  # rebirth costs this many minutes of end-of-run income


def kind(sid):
    for k in ("Pad", "Speed", "Telescope", "Refinery", "Tractor", "Vault", "Shield", "Alarm", "Uplink"):
        if sid.startswith(k) and sid[len(k):].isdigit():
            return k, int(sid[len(k):])
    return "Build", 0


def run(steps, rebirths, perks, seed):
    """One run from an empty floor: buy every unlocked step in order. Returns (buy times, incomes)."""
    rnd = random.Random(seed)
    lv = {"Speed": 0, "Telescope": 0, "Refinery": 0, "Tractor": 0, "Uplink": 0}
    pads = 1 + perks["HeadStart"]
    comets, arena, t, dust = [], [], 0.0, 0.0
    nd, ns, out = 0.0, SHOWER_EVERY, []
    base = min(rebirths, len(RATES) - 6)  # the window slides up one per rebirth
    income = lambda: sum(RATES[c] for c in comets) * (1 + 0.1 * lv["Refinery"])
    i = 0
    while i < len(steps) and t < 8 * 3600:
        while nd <= t:
            arena.append((nd + LIFETIME, CORE_LUCK if rnd.random() < CORE_CHANCE else 1))
            nd += DROP
        while ns <= t:
            arena += [(ns + LIFETIME, SHOWER_LUCK)] * SHOWER_N
            ns += SHOWER_EVERY
        arena = [a for a in arena if a[0] > t]
        v = 16 + 2 * lv["Speed"] + 2 * perks["SwiftBoots"]
        trip = TRIP_STUDS / v + TRIP_STUDS / (v * 0.7 * (1 + 0.05 * lv["Tractor"])) + 3
        if arena:
            best = max(arena, key=lambda a: a[1])
            arena.remove(best)
            luck = (best[1] + 0.5 * lv["Uplink"]) * (1 + 0.05 * perks["LuckySky"])
            w = [x * (luck if k >= 2 else 1) for k, x in enumerate(WINDOW)]
            r = base + rnd.choices(range(6), w)[0]
            if r < base + 5 and rnd.random() < 0.03 * lv["Telescope"]:
                r += 1
            dt = trip
        else:
            r, dt = None, 2.0
        dust += income() * dt
        t += dt
        if r is not None:
            if len(comets) < pads:
                comets.append(r)
            else:
                low = min(comets)
                dust += RATES[min(r, low)] * SELL_S
                if r > low:
                    comets.remove(low)
                    comets.append(r)
        while i < len(steps) and dust >= steps[i][1]:
            sid, cost = steps[i]
            dust -= cost
            k, n = kind(sid)
            if k == "Pad":
                pads = max(pads, n)
            elif k in lv:
                lv[k] = n
            out.append((t, income()))
            i += 1
    return out


def median_run(steps, rebirths, perks, runs=30):
    rs = [run(steps, rebirths, perks, s) for s in range(runs)]
    n = min(len(r) for r in rs)
    return [statistics.median(r[k][0] for r in rs) for k in range(n)], [statistics.median(r[k][1] for r in rs) for k in range(n)]


def buy_perks(perks, cores):
    cost = {"SwiftBoots": lambda l: 2, "LuckySky": lambda l: 3, "HeadStart": lambda l: l + 1}
    cap = {"SwiftBoots": 5, "LuckySky": 5, "HeadStart": 4}
    while True:
        opts = [(cost[k](perks[k]), k) for k in perks if perks[k] < cap[k] and cost[k](perks[k]) <= cores]
        if not opts:
            return cores
        c, k = min(opts)
        cores -= c
        perks[k] += 1


def plan(max_rebirth=5):
    """Price tiers 1..4 from the run that first reaches them; return per-rebirth results."""
    prices = dict(LIVE)
    perks, cores, rows = {"SwiftBoots": 0, "LuckySky": 0, "HeadStart": 0}, 0, []
    for rb in range(max_rebirth + 1):
        tier_ids = [s for s, _ in LIVE if TIER.get(s, 0) <= rb]
        new = [s for s in tier_ids if TIER.get(s, 0) == rb and rb > 0]
        for _ in range(4 if new else 1):  # fit the new tier's prices to the income you have when you get there
            steps = [(s, prices[s]) for s in tier_ids]
            times, inc = median_run(steps, rb, perks)
            if not new:
                break
            lo, hi = TARGET[rb]
            for j, s in enumerate(new):
                k = tier_ids.index(s)
                want = max(50, inc[k - 1] if 0 < k <= len(inc) else inc[-1]) * (lo + (hi - lo) * j / max(1, len(new) - 1))
                prices[s] = int(round(want, -2 if want >= 1000 else -1))
        steps = [(s, prices[s]) for s in tier_ids]
        times, inc = median_run(steps, rb, perks)
        waits = [times[0]] + [times[k] - times[k - 1] for k in range(1, len(times))]
        reb_cost = int(round(inc[-1] * 60 * REBIRTH_MIN[rb], -3))
        total = times[-1] + REBIRTH_MIN[rb] * 60
        tier_w = [waits[tier_ids.index(s)] for s in new] if new else []
        rows.append(dict(rb=rb, steps=len(steps), new=len(new), total=total, reb_cost=reb_cost, end_income=inc[-1],
                         longest=max(waits), over2=sum(w > 120 for w in waits), tier_w=tier_w, perks=dict(perks)))
        cores += 3 + (rb + 1)
        cores = buy_perks(perks, cores)
    return prices, rows


if __name__ == "__main__":
    # today's game for comparison: all 76 steps on rebirth 0
    t, _ = median_run(LIVE, 0, {"SwiftBoots": 0, "LuckySky": 0, "HeadStart": 0})
    print(f"TODAY: all 76 steps on rebirth 0 in {t[-1] / 60:.1f} min (bot at 10x measured 98.8 sim min)")
    prices, rows = plan()
    print("\nrebirth | steps (new) | run to rebirth 1x | 10x | longest wait | waits>2min | new-tier waits | rebirth cost | perks")
    for r in rows:
        tw = f"{min(r['tier_w']) / 60:.1f}-{max(r['tier_w']) / 60:.1f} min" if r["tier_w"] else "-"
        print(f"R{r['rb']} | {r['steps']} ({r['new']}) | {r['total'] / 60:.1f} min | {r['total'] / 600:.1f} min | "
              f"{r['longest'] / 60:.1f} min | {r['over2']} | {tw} | {r['reb_cost']:,} | {r['perks']}")
    print("\nnew-tier prices (today -> v3):")
    for s, p in LIVE:
        if TIER.get(s, 0):
            print(f"T{TIER[s]} {s:12s} {p:>9,} -> {prices[s]:>12,}")
