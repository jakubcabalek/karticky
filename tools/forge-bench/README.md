# Srovnání enginu s Forge

Lokální nástroj (Mac): stejné balíčky odehrát naším enginem a [Forge](https://github.com/Card-Forge/forge)
(AI proti AI) a porovnat podíl výher a tah výhry. Velké rozdíly ukazují chyby v enginu nebo v pilotovi.
Výsledky a rozbor: `docs/forge-srovnani.md`.

**Forge je GPL-3.0.** Spouští se jen jako program mimo repozitář. Nic z jeho kódu, skriptů karet ani puzzle
do repa nepatří a nepřepisuje se do Swiftu (viz přehled „Forge jako vzor pro engine Kartiček“).
Do Forge jde jen náš seznam karet (`.dck`), zpátky jen výsledky her.

## Příprava (jednou)

```bash
mkdir -p ~/forge-bench/forge ~/forge-bench/jdk && cd ~/forge-bench
curl -sSL -o jdk.tar.gz "https://api.adoptium.net/v3/binary/latest/21/ga/mac/aarch64/jdk/hotspot/normal/eclipse"
tar -xzf jdk.tar.gz -C jdk
gh release download forge-2.0.16 -R Card-Forge/forge -p 'forge-installer-2.0.16.tar.bz2'
tar -xjf forge-installer-2.0.16.tar.bz2 -C forge
```

Java je přenosná (jen v `~/forge-bench`), nic se neinstaluje do systému.

## Spuštění

```bash
cd tools/forge-bench && swift build -c release
.build/release/forge-bench decks                           # 31 balíčků z DuelDecks.json
.build/release/forge-bench export --out ~/forge-bench/decks
D=$(ls ~/forge-bench/decks | sed 's/\.dck$//' | paste -sd, -)
.build/release/forge-bench run --decks "$D" --games 400 > ~/forge-bench/karticky.json   # ~1 min
JAVA=~/forge-bench/jdk/jdk-21*/Contents/Home/bin/java
python3 -I forge_sim.py --forge ~/forge-bench/forge --java $JAVA --decks-dir ~/forge-bench/decks \
    --decks "$D" --games 40 --jobs 5 --out ~/forge-bench/forge.json                     # hodiny
python3 -I compare.py ~/forge-bench/karticky.json ~/forge-bench/forge.json [--decks A,B,…]
```

- `run` hraje každý pár balíčků: polovina her s jedním na sedadle 0, polovina s druhým (začíná se náhodně).
- `forge_sim.py` pouští `forge sim -d A.dck B.dck -n N -s SEED -q` pro každý pár (paralelně) a surový výstup
  ukládá do `~/forge-bench/logs/A__B.txt`; hotové páry při dalším spuštění přeskočí. Forge hraje ~1 s na hru,
  ale na jedno jádro jich moc neodehraje: 465 párů × 40 her trvá několik hodin.
- Forge píše „Turn N“ jako kolo (tah každého hráče), stejně jako náš `turns` (kolikátý tah vítěze).
- Výsledky Forge pro 31 balíčků jsou uložené v `~/forge-bench/forge-40.json` (a surově v `logs/`): po změně enginu
  stačí znovu `run` a `compare.py`.
- `probe --decks HRDINA,SOUPEŘ [--loss decked]` vypíše záznam první prohry hrdiny naším enginem (na hledání příčin).
