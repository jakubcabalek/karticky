# Učení pilota neuronkou

Lokální nástroj (Mac) pro učení pilota enginu Kartiček ze hry sama se sebou. Není součástí aplikace ani webu.

## Jak to funguje

Pilot si před důležitým rozhodnutím (co seslat, kým útočit) zkusmo dohraje dvě nejlepší možnosti až do svého
dalšího tahu a vybere tu, po které „stojí nejlíp“ (`EngineLookahead.swift`). Dřív to „stojí nejlíp“ počítal ručně
psaný vzorec (životy, karty v ruce, hrozba na stole). Teď to může být **neuronová síť** (`EngineValueNet.swift`),
která z pozice odhadne šanci na výhru.

Síť se učí z her, které engine odehraje sám se sebou:

1. **Hry** – precony u stolu po čtyřech. Na začátku každého tahu se zapíše popis pozice každého živého hráče
   (72 čísel: životy, jed, karty v ruce a knihovně, země a mana, bytosti, síla, létání, velitel, zranění od velitele …
   za hráče, nejnebezpečnějšího soupeře a průměr soupeřů). Síť vidí jen to, co hráč vidí.
2. **Výsledek** – po hře dostane každá pozice 1, když ten hráč vyhrál, jinak 0.
3. **Trénink** – síť 72 → 64 → 32 → 1 (ReLU, na konci sigmoida) se učí předpovídat výsledek z pozice
   (Adam, cross-entropy). 10 % her jde stranou na ověření; trénink končí, když se ověření 3 epochy nezlepší, a vrací nejlepší epochu.
4. **Arena** – stejné hry se odehrají dvakrát: jednou má jedno sedadlo síť, podruhé ne. Počítá se, kolik her
   síť otočila z prohry na výhru a naopak. „Jasný rozdíl“ = víc než šum (95 %).
5. **Další generace** hraje se sítí z předchozí a učí se z vlastních her (posledních dvou generací).

Bez sítě hraje engine přesně jako dřív. V aplikaci zatím síť není: přidá se, až arena ukáže jasné zlepšení.

## Spuštění

```bash
cd ~/karticky-<worktree>/tools/pilot-learn
swift build -c release
.build/release/pilot-learn loop --out ~/karticky-pilot-learn --generations 4 --games 2000
```

Výsledky: `~/karticky-pilot-learn/gen-N.kval` (pozice), `gen-N.json` (síť), `best.json` (nejlepší síť, která jasně
porazila ruční odhad). Jednotlivé kroky:

```bash
.build/release/pilot-learn selfplay --out data.kval --games 2000 [--net net.json] [--players 4] [--seed 1]
.build/release/pilot-learn train --data a.kval,b.kval --out net.json [--epochs 20] [--hidden 64,32] [--start net.json]
.build/release/pilot-learn arena --net net.json [--baseline jina.json] [--games 400]
```

`--patience N` (early stopping), `--arena N` (počet párových her areny v `loop`, výchozí 2000). `--decks id1,id2` omezí balíčky na vybrané precony (id z `OpponentDecks.json`).

## Co dál

- Síť do aplikace (`Resources`), když arena ukáže jasné zlepšení.
- Opravy z tréninku pilota (`tools/pilot-trainer`) jako další trénovací data: pozice po opravené akci má vyjít
  lépe než po původním návrhu.
- Síť i pro výběr kandidátů (teď dohrává jen dvě nejlepší kouzla podle ručního odhadu).
