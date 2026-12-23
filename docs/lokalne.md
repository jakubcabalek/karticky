# Co běží na Macu bez agentů

Překlad, testy i nahrání do TestFlightu jsou obyčejné příkazy. Agent je potřeba na psaní kódu a revize, ne na jejich spouštění.

Jednou nainstalovat: Xcode, `brew install xcodegen mint gh` a ve složce `swift/` `mint bootstrap` (SwiftLint).

## 1. Kontrola Swiftu: `scripts/swift-check.sh`

```bash
scripts/swift-check.sh          # všechno: SwiftLint, výpočty (KartickyCore), testy aplikace
scripts/swift-check.sh --fast   # rychlá kontrola během práce
scripts/swift-check.sh --core   # jen výpočty (swift test)
scripts/swift-check.sh --app    # jen testy aplikace (tohle pouští CI)
scripts/swift-check.sh --record # přenahraje referenční snímky obrazovek
```

Vypíše pár řádků; celé výpisy jsou ve `swift/build/check/`.

## 2. Build do TestFlightu: `scripts/testflight.sh`

```bash
cd ~/karticky && git pull && scripts/testflight.sh
```

Postaví aktuální `main` s číslem buildu o 1 vyšším, přibalí index obrázků karet, nahraje build do App Store Connect a otevře malý PR s novým číslem. Podepisuje účtem Apple přihlášeným v Xcode. Za 10–30 minut je v TestFlightu.

Účty (Supabase) potřebují `swift/Config/Secrets.xcconfig` (vzor `Secrets.example.xcconfig`: jen veřejná adresa projektu a publishable klíč). Bez něj aplikace běží bez přihlášení.

## 3. Testy u každého PR samy: GitHub Actions

Na Macu není potřeba nic nastavovat. U každého PR, který mění `swift/`, běží na strojích GitHubu (pro veřejný repozitář zdarma) `scripts/swift-check.sh --app` na simulátoru s iOS 27.2, SwiftLint a zvlášť testy KartickyCore na Linuxu. Mac se kvůli kontrole PR nezatěžuje. Po přechodu na nové Xcode změň verzi i ve `.github/workflows/swift.yml`.
