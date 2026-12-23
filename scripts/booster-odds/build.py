#!/usr/bin/env python3
"""Šance na kartu v boosterech z MTGJSON (AllPrintings.sqlite).

    python3 scripts/booster-odds/build.py AllPrintings.sqlite booster-odds-v1.deflate [--json rozbalene.txt]
        [--packs booster-packs-v1.deflate]

Pro každou kartu (oracle id Scryfallu) a každý druh boosteru každé edice spočítá šanci, že v jednom
boosteru bude aspoň jeden kus karty (v jakékoli verzi), a totéž zvlášť pro každou verzi (edice, číslo,
foil). Výstup: řádek hlavičky (edice) a pak „oracle id<TAB>JSON“ na kartu, zabalené raw deflate (aplikace ho rozbalí přes NSData.decompressed(.zlib)).

Výpočet: booster má varianty obsahu s vahou (setBoosterContentWeights); každá varianta bere z listů
(sheets) daný počet karet. Z listu s celkovou vahou T se karta s vahou w vytáhne s pravděpodobností
w/T na jedno místo, takže na k míst: 1 - (1 - w/T)^k (tahy jako s vracením; MTGJSON stejnou kartu
z listu v jednom boosteru neopakuje, rozdíl je u běžných listů zanedbatelný). T je sheetTotalWeight.
Šance boosteru = vážený průměr přes varianty.

`--packs` přidá druhý soubor se složením boosterů (Otevírání boosteru: aplikace z něj nanečisto otevře
tisíce boosterů a řekne, jaké jsi měl štěstí). Řádek hlavičky a pak „EDICE/druh<TAB>JSON“ na booster:
{"v": [[váha varianty, [[pořadí listu, počet karet], …]], …],
 "s": [[foil, celková váha, [[váha karty, edice, "čísla oddělená mezerou"], …]], …]}.
Listy bez jediné známé karty (tokeny, reklamy) se vynechají, do počtu karet boosteru nepatří.
"""
import json
import sqlite3
import sys
import zlib
from collections import defaultdict

# Druhy boosterů, které se v obchodě nekoupí (Arena, ukázky, promo balíčky rozdávané v obchodech), se vynechají.
SKIPPED = ("arena", "sample")
SKIPPED_EXACT = ("promo", "promo-foil")


def sig(value, digits=4):
    return float(f"{value:.{digits}g}")


def pack_line(weights, contents, sheets, foils):
    """Složení jednoho druhu boosteru pro `--packs`; None, když v něm není žádná známá karta."""
    order, packed_sheets, variants = {}, [], []
    for index, weight in sorted(weights.items()):
        picked = []
        for sheet, picks in contents[index]:
            total, _, by_version = sheets[sheet]
            if picks <= 0 or total <= 0 or not by_version:
                continue
            if sheet not in order:
                order[sheet] = len(order)
                groups = defaultdict(list)
                for (vset, number, _, _), card_weight in by_version.items():
                    groups[(card_weight, vset)].append(number)
                cards = [[w, vset, " ".join(sorted(numbers))] for (w, vset), numbers in sorted(groups.items())]
                packed_sheets.append([1 if foils[sheet] else 0, total, cards])
            picked.append([order[sheet], picks])
        if picked and weight > 0:
            variants.append([weight, picked])
    return {"v": variants, "s": packed_sheets} if variants else None


def write_packed(target, lines, debug=None):
    raw = ("\n".join(lines) + "\n").encode()
    compressor = zlib.compressobj(9, zlib.DEFLATED, -15)
    packed = compressor.compress(raw) + compressor.flush()
    with open(target, "wb") as handle:
        handle.write(packed)
    if debug:
        with open(debug, "wb") as handle:
            handle.write(raw)
    return len(raw), len(packed)


def main():
    source, target = sys.argv[1], sys.argv[2]
    debug = sys.argv[sys.argv.index("--json") + 1] if "--json" in sys.argv else None
    packs_target = sys.argv[sys.argv.index("--packs") + 1] if "--packs" in sys.argv else None
    db = sqlite3.connect(source)

    cards = {}
    for uuid, set_code, number, oracle in db.execute(
        "SELECT c.uuid, c.setCode, c.number, i.scryfallOracleId FROM cards c JOIN cardIdentifiers i ON i.uuid = c.uuid"
    ):
        if oracle:
            cards[uuid] = (set_code, number, oracle)

    sets = {code: [name, date or ""] for code, name, date in db.execute("SELECT code, name, releaseDate FROM sets")}

    sheet_info = {}
    for set_code, booster, sheet, foil, total in db.execute(
        "SELECT setCode, boosterName, sheetName, sheetIsFoil, sheetTotalWeight FROM setBoosterSheets"
    ):
        sheet_info[(set_code, booster, sheet)] = (bool(foil), total or 0)

    sheet_cards = defaultdict(list)
    for set_code, booster, sheet, uuid, weight in db.execute(
        "SELECT setCode, boosterName, sheetName, cardUuid, cardWeight FROM setBoosterSheetCards"
    ):
        if weight and weight > 0:
            sheet_cards[(set_code, booster, sheet)].append((uuid, weight))

    variants = defaultdict(dict)  # (set, booster) -> index -> weight
    for set_code, booster, index, weight in db.execute(
        "SELECT setCode, boosterName, boosterIndex, boosterWeight FROM setBoosterContentWeights"
    ):
        variants[(set_code, booster)][index] = weight

    contents = defaultdict(lambda: defaultdict(list))  # (set, booster) -> index -> [(sheet, picks)]
    for set_code, booster, index, sheet, picks in db.execute(
        "SELECT setCode, boosterName, boosterIndex, sheetName, sheetPicks FROM setBoosterContents"
    ):
        contents[(set_code, booster)][index].append((sheet, picks))

    result = defaultdict(list)
    packs = {}
    missing = 0
    for (set_code, booster), weights in sorted(variants.items()):
        if any(word in booster.lower() for word in SKIPPED) or booster in SKIPPED_EXACT:
            continue
        total_weight = sum(weights.values())
        if total_weight <= 0:
            continue
        # Pro každý list: váha karty (oracle) a každé verze (uuid, foil) a celková váha listu.
        sheets, foils = {}, {}
        for index in weights:
            for sheet, _ in contents[(set_code, booster)][index]:
                if sheet in sheets:
                    continue
                foil, declared = sheet_info.get((set_code, booster, sheet), (False, 0))
                by_oracle = defaultdict(float)
                by_version = defaultdict(float)
                summed = 0.0
                for uuid, weight in sheet_cards[(set_code, booster, sheet)]:
                    summed += weight
                    card = cards.get(uuid)
                    if not card:
                        missing += 1
                        continue
                    by_oracle[card[2]] += weight
                    by_version[(card[0], card[1], foil, card[2])] += weight
                sheets[sheet] = (declared or summed, by_oracle, by_version)
                foils[sheet] = foil
        pack = pack_line(weights, contents[(set_code, booster)], sheets, foils)
        if pack:
            packs[f"{set_code}/{booster}"] = pack

        oracle_chance = defaultdict(float)
        version_chance = defaultdict(float)
        for index, weight in weights.items():
            share = weight / total_weight
            miss_oracle = defaultdict(lambda: 1.0)
            miss_version = defaultdict(lambda: 1.0)
            for sheet, picks in contents[(set_code, booster)][index]:
                total, by_oracle, by_version = sheets[sheet]
                if total <= 0 or picks <= 0:
                    continue
                for oracle, w in by_oracle.items():
                    miss_oracle[oracle] *= (1 - min(w / total, 1.0)) ** picks
                for version, w in by_version.items():
                    miss_version[version] *= (1 - min(w / total, 1.0)) ** picks
            for oracle, miss in miss_oracle.items():
                oracle_chance[oracle] += share * (1 - miss)
            for version, miss in miss_version.items():
                version_chance[version] += share * (1 - miss)

        per_oracle_versions = defaultdict(list)
        for (vset, number, foil, oracle), chance in version_chance.items():
            if chance > 0:
                per_oracle_versions[oracle].append([vset, number, 1 if foil else 0, sig(chance)])
        for oracle, chance in oracle_chance.items():
            if chance <= 0:
                continue
            versions = sorted(per_oracle_versions[oracle], key=lambda v: -v[3])
            result[oracle].append([set_code, booster, sig(chance), versions])

    used_sets = {entry[0] for entries in result.values() for entry in entries}
    used_sets |= {v[0] for entries in result.values() for entry in entries for v in entry[3]}
    header = {"version": 1, "sets": {code: sets.get(code, [code, ""]) for code in sorted(used_sets)}}
    # První řádek hlavička, pak „oracle id<TAB>JSON“ na řádek: aplikace si drží jen text a polohu řádků.
    lines = [json.dumps(header, ensure_ascii=False, separators=(",", ":"))]
    for oracle in sorted(result):
        lines.append(oracle + "\t" + json.dumps(result[oracle], ensure_ascii=False, separators=(",", ":")))
    raw_size, packed_size = write_packed(target, lines, debug)
    print(f"{len(result)} karet, {sum(len(v) for v in result.values())} boosterů, "
          f"{raw_size / 1e6:.1f} MB JSON, {packed_size / 1e6:.1f} MB zabaleno, {missing} neznámých karet v listech")
    if packs_target:
        lines = [json.dumps(header, ensure_ascii=False, separators=(",", ":"))]
        lines += [key + "\t" + json.dumps(packs[key], ensure_ascii=False, separators=(",", ":")) for key in sorted(packs)]
        raw_size, packed_size = write_packed(packs_target, lines)
        print(f"složení {len(packs)} boosterů, {raw_size / 1e6:.1f} MB JSON, {packed_size / 1e6:.1f} MB zabaleno")


if __name__ == "__main__":
    main()
