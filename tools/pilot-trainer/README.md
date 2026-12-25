# Trénink pilota

Lokální nástroj pro trénování pilota (AI hráče) herního enginu Kartiček. Není součástí aplikace ani webu.

```bash
cd ~/karticky            # nebo worktree s touto větví
node tools/pilot-trainer/server.mjs
# → http://localhost:4790
```

Při prvním spuštění se sestaví Swift engine (`swift build -c release`, chvíli to trvá). `--no-build` použije
už sestavený, `--offline` nestahuje chybějící karty ze Scryfallu. Port: `PORT=…`.

## Jak to funguje

- **Engine** je `swift/KartickyCore/Sources/KartickyCore/Engine`. Jediné napojení je `EngineGame.pilot`
  (`EnginePilot.swift`): u rozhodnutí sledovaného hráče (země, kouzlo nebo nic, útok, bloky) se AI rozhodne
  jako vždy a pak se zeptá tréninku. Program `pilot-trainer-engine` (tahle složka) ho volá po řádcích JSON.
- **Partie** = balíčky + semínko + sedadlo + seznam voleb (id možností). Každý krok se přehraje od začátku,
  engine je deterministický. Návrat před rozhodnutí = nová větev partie s kratším seznamem voleb.
- **Pilot vidí jen to, co jeho hráč**: vlastní ruku, veřejné zóny a počty karet soupeře. Plánování dopředu
  soupeřovy skryté zóny zamíchá (`hideInformation`). Lízání soupeře je v záznamu zamaskované.
- **Zdůvodnění**: pilot text nepíše. Panel ukazuje jeho skóre a faktory (odhad, synergie, velitel, ramp …)
  a z nich složené zdůvodnění; u kouzel i skóre zkušebního dohrání tahu, když rozhodovalo.
- **Cíl**: engine vybírá cíle až při vyhodnocení. Panel ukazuje cíl, na který by efekt mířil teď.
- **Stůl**: obrázky karet ze Scryfallu jako při skutečné hře – soupeř nahoře (země vzadu, ruka jen jako rubové
  strany), ty dole s rukou v řadě. Klepnuté karty jsou otočené, stejné země na sobě (×3), síla/odolnost
  a stav (žeton, nemoc z vyvolání, velitel) u karty. Karta z návrhu pilota svítí modře, jeho cíl červeně,
  „!“ = engine kartu nehraje celou. Najetí myší ukáže kartu zvětšenou a co z ní engine nečte. Obrázky jsou
  celé karty (s řádkem autora a copyrightu), odkazy na ně server jednou zjistí přes `/cards/collection`.

- **Stůl a historie**: návrh pilota svítí žlutě, jeho cíl červeně. Hřbitovy obou hráčů jsou vidět celé.
  V historii jsou rozhodnutí obou hráčů s „Co chce zahrát“ a „Proč“, proložená automatickými kroky;
  „Ukázat stůl“ ukáže bojiště, ruku a hřbitovy přesně v okamžiku rozhodnutí.
- **Boj**: u útoku a bloků jde přes „Opravit tah“ → „Vlastní sestava“ určit každé bytosti cíl. Engine
  sestavu ověří (`custom` v `pilotAttack` / `pilotBlocks`), nelegální odmítne.
- **Karty s ⚠** jdou rozkliknout přímo na stole a vysvětlit; vysvětlení jde do „K dořešení“.
- **Balíčky**: registr s verzemi (`registry.json`), import z odkazu Archidekt (Moxfield odmítá automatické
  načtení, HTTP 403 – vlož textový export) nebo z textu / .txt, náhled se sekcemi a opravou neznámých řádků.
- **Automatické odesílání oprav**: po každé opravě nebo vysvětlení server do 5 s pošle `corrections.json`
  a `issues.json` do větve `pilot-training` (git worktree v `PILOT_DATA/sync-repo`, přihlášení z Macu).
  Naplánovaná úloha Clauda je třikrát denně zapracuje do PR a do `status.json` zapíše, v jakém PR jsou;
  appka to ukazuje u oprav. Vypnout: `PILOT_SYNC=0` nebo `--no-sync`.

## Data (mimo repozitář)

`~/karticky-pilot-data` (nebo `PILOT_DATA`):

- `games.json` – partie (balíčky i s textem, semínko, sedadlo, volby, verze enginu),
- `corrections.json` – opravy: balíčky a jejich verze, seed, verze enginu a pilota, replay (volby do rozhodnutí),
  původní návrh, oprava nebo očekávaný výsledek (chyba pravidel), komentář, pohled hráče v tu chvíli, stav
  `saved` (jen uložená) / `applied` (promítnutá do nové verze pilota),
- `issues.json` – „K dořešení“: engine neumí vyhodnotit efekt (karta se sesílá / přichází a engine nečte celý
  text), pilot si není jistý (zkušební dohrání dvě nejlepší kouzla nerozlišilo), chybí data o kartě; odpovědi
  (pravidlo k ověření proti Oracle textu, nebo strategická rada s kontextem),
- `decks/*.txt` – vlastní balíčky (text z Moxfieldu / Archidektu), `scryfall-cards.json` – dotažené karty,
  `card-images.json` – odkazy na obrázky karet (Scryfall CDN),
- `export-latest.json` – poslední export (stejný jako tlačítko „Export do JSON“).

Balíčky v `tools/pilot-trainer/decks/*.txt` jsou v repozitáři (první řádek `# Název`).

## Z opravy na změnu pilota

Export (`karticky-pilot-training-v1`) má u každé opravy `replay` (seed, sedadlo, volby) a `decks`. Regresní test:

```swift
let run = PilotTrainer.run(decks: decks, seed: seed, seat: seat, choices: replay.choices)
#expect(run.pending?.options[run.pending!.suggested].id == correction.id)
```

Po změně pilota tlačítko „Ověřit proti aktuálnímu pilotovi“ přehraje stav a když pilot volí opravenou akci,
označí opravu jako promítnutou (s verzí pilota = hash `EngineAI*.swift`, `EngineCombat.swift`, `EngineCombatDamage.swift`, `EngineLookahead.swift`, `EnginePilot*.swift`).

## Ověření celé smyčky

```bash
node tools/pilot-trainer/verify.mjs   # partie, oprava, pokračování, návrat, restart, export, nepodporovaná karta
```
