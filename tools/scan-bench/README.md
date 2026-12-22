# ScanBench

Měří živý skener karet na syntetických snímcích: za jak dlouho kartu přečte a jestli je to správná karta
a správný tisk. Běží jen na Macu (Vision), aplikaci ani telefon nepotřebuje.

```bash
python3 make_frames.py --out ~/karticky-scan-bench --cards 120      # Pillow, numpy; jednou
gh release download scan-index -R jakubcabalek/karticky -D ~/karticky-scan-bench
swift run -c release ScanBench ~/karticky-scan-bench --index ~/karticky-scan-bench/scan-index-v1.bin --verbose
```

Srovnání s původním skenerem (commit 08dba8d) v samostatném worktree:

```bash
SCAN_BENCH_OLD_CORE=<worktree>/swift/KartickyCore swift run --scratch-path .build/old -c release ScanBench ~/karticky-scan-bench
```

Časy jsou z Macu, na telefonu jsou jiné; porovnávat jde jen poměr. Snímky vznikají z obrázků ze Scryfallu,
takže skutečnou kameru (ostření, foil) nenahradí.
