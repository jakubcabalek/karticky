# Přepis Kartiček do SwiftUI

Stav: plán, schválený majitelem 17. 11. 2026 („Teď pojedeme jen appku na iPhone“), **přepracovaný 9. 12. 2026 podle redesignu** („je to v úplným začátku, klidně udělejme redesign“).
Důvod: Fakturo ve Swiftu je vizuálně i v plynulosti o level jinde. Vzhled: nativní iOS s fantasy duchem, grafiku dělají obrázky karet, viz `docs/swiftui-design.md` a návrh „Kartičky – redesign“ (claude.ai, https://claude.ai/artifact/5yRL9gAUkCWqyzfqxFQMXp).

**Co je pro majitele zásadní (9. 12. 2026):**
1. „Jednoduše naskenovat rychle celý balíček a ten se mi hezky uloží“ – skenování balíčku je hlavní cesta aplikace (fáze 3).
2. „Aby to četlo i karty, co nejsou anglicky. Mám italský a německý karty“ – italské a německé karty se musí poznat včetně jazyka, i starší bez řádku se sběratelským číslem (fáze 3; jak, viz část 3 „Jazyk naskenované karty“).
3. „Aby to umělo rovnou kartu přeložit a vysvětlit, co dělá“ – upřesněno 9. 12. 2026: u cizojazyčné karty anglický text a česká vysvětlení schopností offline, bez API poplatků (fáze 4).

Swift píše agent s Xcode na Macu (Codex nebo Claude Code), Claude v cloudu navrhuje, převádí logiku do testovacích dat a reviduje každý PR. Stejný postup jako u Fakturo (`jakubcabalek/fakturo`, `docs/swiftui-plan.md`).

## 1. Cíl a hranice

- **iPhone a iPad** (iPad od 1. 1. 2027). Žádný Android ani nové funkce na webu.
- **Web se zmrazí.** karticky-9w4.pages.dev zůstane s poslední Expo verzí, nic nového tam nepřibude. Cloudflare Pages se dál nasazuje kvůli serverovým funkcím v `functions/api/` (ceny z českých e-shopů), které volá i Swift aplikace.
- **Stejné bundle id `com.jakubcabalek.karticky`.** Swift verze je aktualizace dnešní aplikace v TestFlightu (buildy Expo skončily na 3, Swift začíná od 100). Verze 0.2.0, od vydání v App Storu 1.0.0.
- **Data se nemění.** Knihovna má stejný JSON jako `Library` v `cardData.ts` (sbírka, wishlist, balíčky, `deleted`, `pricesUpdatedAt`), stejná tabulka `library_data` v Supabase. Neznámá pole přežijí načtení a uložení.
- **Dokud Swift aplikace nenahradí Expo aplikaci v TestFlightu, je TypeScript zdroj pravdy pro logiku.** Změna v `cardData.ts` a spol. přegeneruje testovací data (bod 8) a Swift ji dožene. Pak se Expo kód smaže a zdrojem pravdy je `KartickyCore`.

## 2. Kde to v repozitáři žije

```
swift/
  project.yml                 # XcodeGen; Karticky.xcodeproj se generuje a necommituje
  Karticky/                   # aplikace (SwiftUI)
    KartickyApp.swift
    AppModel.swift            # @Observable: knihovna, ukládání, synchronizace
    Screens/                  # Sbírka (+ hledání), Detail karty, Skenování, Balíčky, Detail balíčku, Wishlist, Životy, Profil
    Services/                 # Scryfall, LocalStore, Cloud (Supabase), ShopPrices, Scanner (kamera + Vision)
    Resources/                # Assets.xcassets, Localizable.xcstrings, scan-index-v1.bin (stahuje se při buildu)
  KartickyUI/                 # komponenty: obrázek karty, lesk fólie, barvy many, panel života, rámeček skeneru (docs/swiftui-design.md)
  KartickyCore/               # Swift Package: čistá logika (port cardData.ts a spol.), jen Foundation
    Tests/KartickyCoreTests/Fixtures/cases.json   # generované z TypeScriptu
  KartickyTests/              # testy aplikace a snapshoty obrazovek (__Snapshots__)
```

- Ne do `ios/`: tu si generuje Expo.
- `Karticky.xcodeproj`, `swift/build/`, `.build/` a `swift/Config/Secrets.xcconfig` jsou v `.gitignore`.
- `KartickyCore` nesmí importovat SwiftUI, UIKit ani Supabase. Testuje se `swift test` a Claude ho reviduje bez Xcode.

## 3. Technická rozhodnutí

| Věc | Rozhodnutí | Proč |
| --- | --- | --- |
| Minimální iOS | 18.0; Liquid Glass (`glassEffect`, systémová lišta) za `if #available(iOS 26, *)` | Nativní vzhled jako Fakturo. |
| Architektura | `@Observable` `AppModel` s knihovnou; ViewModel pro každou obrazovku (`@Observable`, protokol, mock v `#if DEBUG` pro náhledy a snapshoty) | Jako Fakturo. |
| Závislosti | `supabase-swift`, `swift-snapshot-testing` (jen testy). Nic dalšího bez domluvy. | |
| Scryfall | `URLSession`, 100 ms mezi požadavky (actor), hlavičky `Accept: application/json` a `User-Agent: Karticky/<verze>` (Scryfall ho vyžaduje), `/cards/collection` po 75 | Stejná pravidla jako `scryfall.ts`. |
| Obrázky karet | `AsyncImage` s vlastní cache na disku (`Caches/cards/`), nikdy neořezávat řádek s autorem a copyrightem | Pravidla Scryfall a WotC. |
| Ceny z e-shopů | `GET https://karticky-9w4.pages.dev/api/shop-prices?name=…` | Funkce už běží, Swift nic neparsuje. |
| Skenování | `Services/Scanner`: `AVCaptureSession` + `VNDetectRectanglesRequest` + perspektivní srovnání + Vision OCR, převzaté z `modules/card-scanner/ios` (bez ExpoModulesCore). Rozpoznání: `cardHash`, `liveScan`, `scanIdentify` z `KartickyCore`. Index `scan-index-v1.bin` v balíčku aplikace. | Kód kamery už je Swift; logika rozpoznání je otestovaná na fixture. |
| Jazyk naskenované karty | Pořadí: (1) řádek se sběratelským číslem (karty od 2020, „MH3 • IT“) → přesný printing; (2) **jméno karty z OCR** (horní řádek) → Scryfall `/cards/search?q=!"<jméno>" lang:any&unique=prints` (Scryfall hledá i přeložená jména, `printed_name`); (3) **slova v typovém řádku** („Creatura“, „Istantaneo“, „Stregoneria“, „Terra“ = it; „Kreatur“, „Spontanzauber“, „Hexerei“, „Land“ + další = de; podobně fr, es, pt) jako `languagesFromScript` pro latinku; (4) ilustrace z indexu (stejná ve všech jazycích) a obvyklý jazyk uživatele. Výsledek vždy ukáže jazyk a jde jedním ťuknutím změnit. | Majitel má italské a německé karty včetně starších bez řádku se sběratelským číslem; ilustrace sama jazyk neřekne. |
| Text a vysvětlení karty | Bez placených služeb (majitel 9. 12. 2026: „nechci žádný API poplatky“). U italské, německé a jiné cizojazyčné karty ukáže detail nejdřív anglický Oracle text ze Scryfallu, přepínač Anglicky / jazyk karty ukáže vytištěný text (`printed_text`). Česká vysvětlení schopností a pojmů z offline slovníku (`keywords.ts` → `Keywords.swift`, „Co karta umí“). | Apple Translation češtinu neumí (ani v iOS 27, ověřeno 9. 12. 2026) a překlad přes Claude API majitel nechce kvůli poplatkům. Oracle text je stejný pro všechny jazykové verze. |
| Lokální data | `Application Support/karticky-library-v1.json`, rozehraná hra `karticky-life-game-v1.json`; zápis po každé změně (s krátkým zpožděním) | Stejné názvy jako klíče v AsyncStorage. |
| Účty | Supabase: Sign in with Apple nativně (`ASAuthorizationController` → `signInWithIdToken`), Google/Facebook přes `ASWebAuthenticationSession` (PKCE, `karticky://auth-callback`), e-mail + heslo. Bez účtu vše funguje lokálně. | Jako `cloud.ts`. Účty jsou volitelné; bez `Secrets.xcconfig` jsou vypnuté. |
| Haptika | `sensoryFeedback` u změny životů, přidání karty, rozpoznání karty | Část „plynulosti“. |

## 4. Data a kompatibilita

1. **Neznámá pole se nesmí ztratit.** Každý model (`CardPrinting`, `CardEntry`, `Deck`, `Library`) si při dekódování schová nepoznané klíče (`extra: [String: JSONValue]`) a při zápisu je vrátí.
2. **Dekódování nesmí spadnout.** Načtení vždy přes port `normalizeLibrary` se stejným výsledkem jako TS na fixture. Jedna divná karta nesmí zablokovat celou knihovnu.
3. **Chybějící pole zůstávají chybějící** (nezapisovat `null`, kde TS pole vynechává).
4. **Čas jako text ISO 8601** (`addedAt`, `updatedAt`, `pricesUpdatedAt`, hodnoty v `deleted`), ceny jako čísla v eurech/dolarech jako ze Scryfallu.
5. **Synchronizace jako `App.tsx`:** při přihlášení a návratu do aplikace načíst `library_data` (`data`, `revision`), spojit přes `mergeLibraries`, zapsat s `revision = expected + 1 where revision = expected`; konflikt = načíst, spojit, zkusit znovu (max. 3×). Změny odcházejí 1,5 s po posledním ťuknutí. Mazání přes `recordDeletions`.
6. **Přechod z Expo aplikace na tomtéž iPhonu** (hotovo 9. 12. 2026, `ExpoStorage.swift`, `Services/ExpoTakeover.swift`): při prvním spuštění jednou přečíst AsyncStorage (`Application Support/<bundle id>/RCTAsyncLocalStorage_V1/manifest.json`, hodnoty nad 1024 znaků v souborech pojmenovaných MD5 klíče; starší verze měly složku v `Documents`) – klíče `karticky-library-v1`, `karticky-dev-library-v1` a `karticky-life-game-v1` – převést přes `normalizeLibrary` / `LifeGame(json:)`, knihovnu **spojit** se Swift knihovnou (`mergeLibraries`, nikdy nepřepsat), hru převzít jen, když ve Swift aplikaci žádná není. Expo data se nemažou. Ověřit na telefonu s Expo buildem 3.

## 5. Převod logiky do `KartickyCore`

| TypeScript | Swift | Poznámka |
| --- | --- | --- |
| `cardData.ts` | `Models.swift`, `Library.swift`, `Prices.swift`, `Merge.swift` | Všechno exportované; `formatPrice` vlastní implementací ověřenou na fixture (ne `FormatStyle`, ten dává jiné mezery). |
| `scryfall.ts` (`parseCard`, `parseCollectorLine`) | `Scryfall.swift` | Síť (`searchCards`, `fetchCollection` …) patří do `Services/Scryfall` v aplikaci. |
| `cardHash.ts` | `CardHash.swift` | Stejný hash bit po bitu (index se staví v Node). `Pixels` = šířka, výška, RGBA bajty. |
| `scanIdentify.ts`, `liveScan.ts` | `ScanIdentify.swift`, `LiveScan.swift` | Hledání na Scryfallu se předává jako `async` closure. |
| `deckText.ts`, `deckStats.ts` | `DeckText.swift`, `DeckStats.swift` | Texty česky stejně jako v TS. |
| `keywords.ts` | `Keywords.swift` | Celý slovník. |
| `lifeCounter.ts` | `LifeCounter.swift` | Náhoda (`rollDie`, `flipCoin`, `pickStartingPlayer`) bere generátor jako parametr. |
| `base64.ts` | nepřevádí se, `Data(base64Encoded:)` | Fixture ho pokrývají jen pro kontrolu. |
| `theme.ts`, `cardFrame.tsx`, `nav.tsx` | nepřevádí se | Swift má nativní vzhled, viz `docs/swiftui-design.md`. |

Pravidla: stejné názvy funkcí (camelCase), ať jde review dělat vedle sebe; „teď“ jako parametr, ne `Date()` uvnitř; porovnávání textů jako TS (ne `localizedCompare`).

## 6. Fáze

Každá fáze je jeden nebo víc PR do `main` (větve `codex/swift-<téma>` nebo `claude/swift-<téma>`). Další fáze začíná, až je předchozí sloučená.

0. **Kostra** – hotovo (#9).
1. **Navigace a komponenty** – hotovo (#9), po redesignu se mění: lišta **Sbírka · Balíčky · Skenovat (kulaté zlaté) · Hra · Hledat**, Wishlist je seznam „Chci“ ve Sbírce, vzhled podle `docs/swiftui-design.md` (písmo Cinzel, staré zlato, zlacené panely).
2. **Knihovna offline** – modely a `normalizeLibrary`, `LocalStore`, `AppModel` (#13, #14), Sbírka s hodnotou v Kč a seznamy (šanony, Na výměnu, Bulk, Chci), Hledat jako samostatná záložka (nejdřív karty, které mám, pak Scryfall) **s filtry**, denní obnova cen.
3. **Skenování balíčku a jazyky (priorita majitele)** – živá kamera, karty se přikládají jedna po druhé a ukládají samy, cíl „Nový balíček“ / existující balíček / sbírka / Chci, štítek jazyka u každé karty, průběh a hodnota dávky, zamčení edice, dávka přežije zavření appky. Po dokončení obrazovka **„Balíček naskenován“**: název, velitel (navržený: jediná legendární bytost v barvách balíčku), přehled jazyků, „Zkontroluj N karet“ jen u nejistých, přepínač „Přidat i do sbírky“, Uložit. Rozpoznání jazyka podle bodu „Jazyk naskenované karty“ v části 3. **Testovací sada:** fotky skutečných italských a německých karet majitele (i starších bez řádku se sběratelským číslem) v `KartickyCoreTests`, cíl: správná karta i jazyk u ≥ 95 %.
4. **Detail karty** – velká karta (lesk, natočení), jméno v jazyce karty + anglicky, Máš N× a kde, „Text karty“ s přepínačem Anglicky / jazyk karty, „Co karta umí“ (offline slovník), „Kde ji koupit“ (e-shopy v Kč, nejlevnější zvýrazněná), rulings ze Scryfallu.
5. **Balíčky** – seznam, detail s velitelem, chybí N karet + cena → do Chci, křivka many, typy, legalita, import a export textu, zkušební ruka.
6. **Šanony a import/export** – přesun karet mezi seznamy, hodnota po šanonech, import CSV (ManaBox, Moxfield, Dragon Shield, Delver Lens, Archidekt; náhled před zápisem), export CSV + záloha.
7. **Hra** – počítadlo životů 2–6 hráčů (panely v barvách many, otočená horní řada, jed, commander damage, žetony, kostky, „Kdo začne?“, zpět), uložení hry, obrazovka nezhasíná.
8. **Účet a převod** – přihlášení, synchronizace, převzetí dat z Expo aplikace, Profil, první Swift build se skutečnými daty do TestFlightu.
9. **Po prvním buildu** – doporučení z EDHREC k veliteli, nástroj na výměnu, vývoj hodnoty sbírky + widget, stav karty (NM/LP…) u kusu, sdílení balíčku odkazem.

**Nová pole řádku sbírky (9. 12. 2026, `Binders.swift`):** `binder` (text, jméno šanonu; „Na výměnu“ je šanon pro Výměnu) a `condition` („NM“, „LP“, „MP“, „HP“, „DMG“). Obě chybí, když nejsou nastavená.

Nová pole v datech (šanon, stav karty …) jsou volitelná a TypeScript je nezná. Proto: zapisuje je jen Swift, Expo aplikace a web po prvním Swift buildu do synchronizace nezapisují (web je zmrazený, Expo aplikaci nahradí Swift), a pole se popíšou v tomto souboru u fáze, která je přidává.

Build do TestFlightu jde udělat po kterékoli fázi (`scripts/testflight.sh`), ale nahradí Expo aplikaci u testerů. Proto první Swift build se skutečnými daty až po fázi 3 (skenování balíčku) a s převzetím dat (část fáze 8 se udělá dřív).

## 7. Co se nedělá (zatím)

Android, web, widgety, push upozornění na zlevnění (jen v aplikaci jako dnes), sdílení balíčků odkazem.

## 8. Jak ověřit, že Swift počítá stejně

1. **Testovací data z TypeScriptu.** `node scripts/swift-fixtures.cjs` spustí stávající testy (`tests/*.test.cjs`) a každé volání exportované funkce z převáděných modulů s čistými daty zapíše jako případ `{ module, function, args, result }` do `swift/KartickyCore/Tests/KartickyCoreTests/Fixtures/cases.json` (dnes 187 případů). „Teď“ je pevné (`now` v hlavičce), takže výchozí argumenty s časem jsou stabilní. Kódování hodnot, které JSON neumí (`undefined`, bajty, typová pole), je popsané v hlavičce skriptu.
2. **Swift test `portedFunctionsMatchTypeScript`** projde případy a pro každou funkci, která má záznam v `Fixtures.ports`, zavolá port a porovná výsledek jako JSON. Port funkce = řádek v `ports` + zelený test.
3. **Když se změní TS logika**, PR přegeneruje fixture. CI (`web.yml`) spouští `node scripts/swift-fixtures.cjs --check` a selže, když commitnuté fixture neodpovídají TS.
4. **Nový test v TS = nové případy pro Swift.** Kde Swift potřebuje víc pokrytí, přidá se test do `tests/`, ne ruční JSON.

## 9. Build, kontroly, TestFlight

- `scripts/swift-check.sh` (`--fast`, `--core`, `--record`): XcodeGen, SwiftLint, `swift test` v `KartickyCore`, testy aplikace na pevném simulátoru projektu „Karticky iPhone 18 Pro“ (iOS 27.2, zámek proti souběžným běhům; jiné simulátory nevytvářej, opravdu souběžný běh jen přes dočasný `KARTICKY_SIM="Karticky tmp <téma> <RRRR-MM-DD>"`, který pak smažeš). Krátký výstup, celé výpisy ve `swift/build/check/`.
- `scripts/testflight.sh [číslo]`: build z `origin/main` do App Store Connect, malý PR s novým číslem. Podepisuje tým `NL96UW5HVB` přihlášený v Xcode (ověřit při prvním buildu, že aplikace Kartičky v App Store Connect patří stejnému týmu).
- Workflow „Swift checks (aplikace)“ pouští u PR do `main` testy aplikace na macOS stroji GitHubu, Jakubův Mac k tomu není potřeba.

## 10. Review

- Každý Swift PR reviduje druhý agent: porovnání s TS, kompatibilita dat (bod 4), fixture, texty, snapshoty.
- PR popis česky: co je hotové pro uživatele, jak to bylo vyzkoušeno (simulátor / telefon, iOS), výstup `scripts/swift-check.sh`.
- Snapshoty obrazovek v PR, když se mění vzhled.
