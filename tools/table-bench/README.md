# table-bench

Měření rozpoznání fotky stolu pro „Spočítat boj“ (jen Mac, Vision).

1. Scény: `python3 make_scenes.py --out ~/karticky-table-bench --scenes 40 --seed 1`
   (Pillow a numpy; obrázky karet se stáhnou ze Scryfallu jednou do `~/karticky-table-bench/cards`).
   Každá scéna je `scene-NNN.jpg` + `scene-NNN.json` (jméno, vytištěné jméno, strana, tapnutí,
   střed karty v souřadnicích Vision) a štítky (tapnuté, šikmo, odlesk, šero, obaly, aury, cizí jazyk …).
2. Měření: `swift run -c release TableBench ~/karticky-table-bench/scenes [--json report.json]`.
   Čte se stejným kódem jako v aplikaci (`TablePhotoReader.swift` a `CardImageReader.swift`
   jsou symlinky do `swift/Karticky/Services/Scanner`). Jméno se hodnotí offline:
   kandidát z `cardNameCandidates` musí mít `nameSimilarity` ≥ 0,75 k anglickému nebo vytištěnému jménu.

3. S ilustracemi: stáhnout index (`curl -L -o ~/karticky-table-bench/scan-index-v1.bin
   https://github.com/jakubcabalek/karticky/releases/download/scan-index/scan-index-v1.bin`) a přidat
   `--art ~/karticky-table-bench/scan-index-v1.bin`. Karta se pak počítá jako určená i podle ilustrace
   (jména k id ze Scryfallu se uloží do `scenes/art-names.json`).

Výstup: po scénách (co chybí, co nešlo přečíst, špatná strana nebo tapnutí), celkem a po štítcích.
