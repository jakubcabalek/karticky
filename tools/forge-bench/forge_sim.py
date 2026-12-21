#!/usr/bin/env python3
"""Pustí `forge sim` na všech párech balíčků (paralelně) a výsledky uloží do JSON.

Forge (GPL-3.0) se jen spouští jako nástroj mimo repozitář; nic z něj se sem nekopíruje.

  python3 -I forge_sim.py --forge ~/forge-bench/forge --java ~/forge-bench/jdk/.../bin/java \
      --decks-dir ~/forge-bench/decks --decks A,B,C --games 100 --jobs 4 --out ~/forge-bench/forge.json
"""
import argparse, itertools, json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

p = argparse.ArgumentParser()
p.add_argument("--forge", required=True)
p.add_argument("--java", default="java")
p.add_argument("--decks-dir", required=True)
p.add_argument("--decks", required=True)
p.add_argument("--games", type=int, default=100)
p.add_argument("--seed", type=int, default=20261220)
p.add_argument("--jobs", type=int, default=4)
p.add_argument("--logs", default=None, help="složka na surové výstupy (výchozí vedle --out)")
p.add_argument("--out", required=True)
a = p.parse_args()

forge = os.path.expanduser(a.forge)
jar = next(f for f in os.listdir(forge) if f.startswith("forge-gui-desktop") and f.endswith(".jar"))
decks = a.decks.split(",")
logs = os.path.expanduser(a.logs or os.path.join(os.path.dirname(os.path.expanduser(a.out)), "logs"))
os.makedirs(logs, exist_ok=True)

TURN = re.compile(r"Game Outcome: Turn (\d+)")
LOST = re.compile(r"Game Outcome: Ai\(\d\)-(\S+) has lost because (.+)")


def run(pair):
    x, y = pair
    log = os.path.join(logs, f"{x}__{y}.txt")
    if not os.path.exists(log):
        cmd = [os.path.expanduser(a.java), "-Xmx3g", "-Djava.awt.headless=true", "-Dio.netty.tryReflectionSetAccessible=true",
               "-Dfile.encoding=UTF-8", "-jar", jar, "sim", "-d", x + ".dck", y + ".dck", "-D", os.path.expanduser(a.decks_dir),
               "-n", str(a.games), "-s", str(a.seed), "-q"]
        out = subprocess.run(cmd, cwd=forge, capture_output=True, text=True).stdout
        with open(log + ".tmp", "w") as f:
            f.write(out)
        os.replace(log + ".tmp", log)
    text = open(log).read()
    res = {"a": x, "b": y, "games": 0, "winsA": 0, "winsB": 0, "draws": 0, "winTurnsA": [], "winTurnsB": [], "lossReasonsA": {}, "lossReasonsB": {}}
    # Každá hra: řádky „Game Outcome“ následované „Game Result“.
    pending_turn, pending_lost = None, []
    for line in text.splitlines():
        if m := TURN.search(line):
            pending_turn = int(m.group(1))
        elif m := LOST.search(line):
            pending_lost.append((m.group(1), m.group(2).strip()))
        elif line.startswith("Game Result:"):
            res["games"] += 1
            own = pending_turn  # Forge píše kolo (tah každého hráče), ne součet tahů
            if f"-{x} has won" in line:
                res["winsA"] += 1; res["winTurnsA"].append(own)
            elif f"-{y} has won" in line:
                res["winsB"] += 1; res["winTurnsB"].append(own)
            else:
                res["draws"] += 1
            for who, why in pending_lost:
                key = "lossReasonsA" if who == x else "lossReasonsB"
                res[key][why] = res[key].get(why, 0) + 1
            pending_turn, pending_lost = None, []
    print(f"{x} vs {y}: {res['winsA']}-{res['winsB']} ({res['draws']} remíz)", file=sys.stderr, flush=True)
    return res


pairs = list(itertools.combinations(decks, 2))
with ThreadPoolExecutor(a.jobs) as pool:
    results = list(pool.map(run, pairs))
json.dump({"engine": "forge", "games": a.games, "seed": a.seed, "pairs": results}, open(os.path.expanduser(a.out), "w"), indent=1)
