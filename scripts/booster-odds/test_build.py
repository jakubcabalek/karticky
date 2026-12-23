#!/usr/bin/env python3
"""Malá ruční databáze ve tvaru AllPrintings.sqlite a kontrola šancí.  python3 -I scripts/booster-odds/test_build.py"""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))


def read(path):
    with open(path, "rb") as handle:
        raw = zlib.decompressobj(-15).decompress(handle.read()).decode()
    lines = raw.strip().split("\n")
    return json.loads(lines[0]), {line.split("\t")[0]: json.loads(line.split("\t")[1]) for line in lines[1:]}


def build(db_path, out_path, packs_path):
    subprocess.run(
        [sys.executable, "-I", os.path.join(HERE, "build.py"), db_path, out_path, "--packs", packs_path],
        check=True, capture_output=True,
    )
    return (*read(out_path), *read(packs_path))


def main():
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "a.sqlite")
        db = sqlite3.connect(path)
        db.executescript("""
            CREATE TABLE cards(uuid, setCode, number, name);
            CREATE TABLE cardIdentifiers(uuid, scryfallId, scryfallOracleId);
            CREATE TABLE sets(code, name, releaseDate);
            CREATE TABLE setBoosterContentWeights(setCode, boosterName, boosterIndex, boosterWeight);
            CREATE TABLE setBoosterContents(setCode, boosterName, boosterIndex, sheetName, sheetPicks);
            CREATE TABLE setBoosterSheets(setCode, boosterName, sheetName, sheetIsFoil, sheetHasBalanceColors, sheetTotalWeight);
            CREATE TABLE setBoosterSheetCards(setCode, boosterName, sheetName, cardUuid, cardWeight);
            INSERT INTO sets VALUES ('AAA', 'Edice A', '2025-01-01'), ('BBB', 'Bonus B', '2025-01-01');
            INSERT INTO cards VALUES ('u1','AAA','1','Jedna'), ('u2','AAA','2','Dva'), ('u1s','BBB','7','Jedna'), ('u3','AAA','3','Tri');
            INSERT INTO cardIdentifiers VALUES ('u1','s1','o1'), ('u2','s2','o2'), ('u1s','s1s','o1'), ('u3','s3','o3');
            INSERT INTO setBoosterContentWeights VALUES ('AAA','draft',0,3), ('AAA','draft',1,1), ('AAA','arena',0,1);
            INSERT INTO setBoosterContents VALUES ('AAA','draft',0,'common',2), ('AAA','draft',1,'common',1), ('AAA','draft',1,'foil',1),
                ('AAA','draft',0,'token',1),
                ('AAA','arena',0,'common',1);
            INSERT INTO setBoosterSheets VALUES ('AAA','draft','common',0,0,4), ('AAA','draft','foil',1,0,10), ('AAA','arena','common',0,0,4),
                ('AAA','draft','token',0,0,1);
            INSERT INTO setBoosterSheetCards VALUES ('AAA','draft','common','u1',1), ('AAA','draft','common','u2',3),
                ('AAA','draft','foil','u1s',5), ('AAA','draft','foil','u3',5), ('AAA','arena','common','u1',4),
                ('AAA','draft','token','neznama',1);
        """)
        db.commit()
        header, cards, packs_header, packs = build(path, os.path.join(tmp, "out.deflate"), os.path.join(tmp, "packs.deflate"))
        assert header["version"] == 1 and header["sets"]["BBB"] == ["Bonus B", "2025-01-01"], header
        (entry,) = cards["o1"]  # arena se vynechá
        assert entry[0:2] == ["AAA", "draft"], entry
        # Varianta 0 (3/4): 2 tahy z common, karta 1/4 → 1 - (3/4)^2 = 7/16.
        # Varianta 1 (1/4): 1 tah z common (1/4) a foil (5/10 jiná verze) → 1 - 3/4 * 1/2 = 5/8.
        expected = 3 / 4 * 7 / 16 + 1 / 4 * 5 / 8
        assert abs(entry[2] - expected) < 1e-3, (entry[2], expected)
        versions = {(v[0], v[1], v[2]): v[3] for v in entry[3]}
        assert abs(versions[("AAA", "1", 0)] - (3 / 4 * 7 / 16 + 1 / 4 * 1 / 4)) < 1e-3, versions
        assert abs(versions[("BBB", "7", 1)] - 1 / 4 * 1 / 2) < 1e-3, versions
        assert abs(cards["o3"][0][2] - 1 / 8) < 1e-3, cards["o3"]
        # Složení: arena chybí, list s tokenem (karta, kterou neznáme) taky.
        assert packs_header == header, packs_header
        assert packs == {"AAA/draft": {
            "v": [[3, [[0, 2]]], [1, [[0, 1], [1, 1]]]],
            "s": [[0, 4, [[1, "AAA", "1"], [3, "AAA", "2"]]], [1, 10, [[5, "AAA", "3"], [5, "BBB", "7"]]]],
        }}, packs
    print("booster-odds: v pořádku")


if __name__ == "__main__":
    main()
