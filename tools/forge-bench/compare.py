#!/usr/bin/env python3
"""Porovná výsledky našeho enginu (forge-bench run) a Forge (forge_sim.py) a vypíše tabulky v Markdownu.

  python3 -I compare.py karticky.json forge.json [--decks A,B,…]
"""
import json, math, statistics, sys

args = [x for x in sys.argv[1:] if not x.startswith("--")]
ours, forge = (json.load(open(p)) for p in args[:2])
only = None
if "--decks" in sys.argv:
    only = set(sys.argv[sys.argv.index("--decks") + 1].split(","))


def table(data):
    pairs = {}
    for p in data["pairs"]:
        if only and not (p["a"] in only and p["b"] in only):
            continue
        pairs[(p["a"], p["b"])] = p
    return pairs


o, f = table(ours), table(forge)
common = sorted(set(o) & set(f))
decks = sorted({d for pair in common for d in pair})


def deck_stats(pairs, deck):
    wins = games = 0
    turns = []
    for (a, b) in common:
        p = pairs[(a, b)]
        if deck == a:
            wins += p["winsA"]; turns += [t for t in p.get("winTurnsA", []) if t]
        elif deck == b:
            wins += p["winsB"]; turns += [t for t in p.get("winTurnsB", []) if t]
        else:
            continue
        games += p["games"]
    return wins, games, (statistics.median(turns) if turns else None), (statistics.mean(turns) if turns else None)


# Naše JSON nemá tahy výher B: dopočítat ze sedadla A nejde, takže medián tahu u B jen z her, kde byl A.
def z(p1, n1, p2, n2):
    se = math.sqrt(max(p1 * (1 - p1) / n1 + p2 * (1 - p2) / n2, 1e-9))
    return (p1 - p2) / se


print(f"Páry: {len(common)}, balíčky: {len(decks)}\n")
print("| Balíček | Kartičky výhry | Forge výhry | Rozdíl | z | Kartičky tah výhry (průměr) | Forge tah výhry (průměr) |")
print("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
rows = []
for d in decks:
    wo, go, _, mo = deck_stats(o, d)
    wf, gf, _, mf = deck_stats(f, d)
    po, pf = wo / go, wf / gf
    rows.append((po - pf, d, po, pf, z(po, go, pf, gf), mo, mf))
for diff, d, po, pf, zz, mo, mf in sorted(rows, key=lambda r: r[0]):
    fmt = lambda x: f"{x:.1f}" if x else "–"
    print(f"| {d} | {po:.0%} | {pf:.0%} | {diff*100:+.0f} b. | {zz:+.1f} | {fmt(mo)} | {fmt(mf)} |")

print("\n### Páry s velkým rozdílem (|rozdíl| ≥ 25 b. a |z| ≥ 2,5)\n")
print("| A | B | Kartičky A vyhrává | Forge A vyhrává | Rozdíl | z |")
print("| --- | --- | ---: | ---: | ---: | ---: |")
flagged = []
for key in common:
    po = o[key]["winsA"] / o[key]["games"]; pf = f[key]["winsA"] / f[key]["games"]
    zz = z(po, o[key]["games"], pf, f[key]["games"])
    if abs(po - pf) >= 0.25 and abs(zz) >= 2.5:
        flagged.append((abs(po - pf), key, po, pf, zz))
for _, (a, b), po, pf, zz in sorted(flagged, reverse=True):
    print(f"| {a} | {b} | {po:.0%} | {pf:.0%} | {(po-pf)*100:+.0f} b. | {zz:+.1f} |")

# Shoda pořadí balíčků
ro = sorted(decks, key=lambda d: -deck_stats(o, d)[0] / deck_stats(o, d)[1])
rf = sorted(decks, key=lambda d: -deck_stats(f, d)[0] / deck_stats(f, d)[1])
n = len(decks)
rho = 1 - 6 * sum((ro.index(d) - rf.index(d)) ** 2 for d in decks) / (n * (n * n - 1)) if n > 2 else float("nan")
pair_diffs = [abs(o[k]["winsA"] / o[k]["games"] - f[k]["winsA"] / f[k]["games"]) for k in common]
print(f"\nSpearmanova shoda pořadí balíčků: {rho:.2f}. Průměrný rozdíl v páru: {statistics.mean(pair_diffs)*100:.0f} b.")
print(f"Remízy: Kartičky {sum(o[k]['draws'] for k in common)}/{sum(o[k]['games'] for k in common)}, Forge {sum(f[k]['draws'] for k in common)}/{sum(f[k]['games'] for k in common)}")
