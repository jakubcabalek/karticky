# Kartičky – stav práce (sdílená paměť agentů)

Agenti si nic nepamatují mezi sezeními. Tady je, kde se skončilo. Na začátku sezení: `git fetch origin`, přečíst `AGENTS.md`, tento soubor a `gh pr list`. Při první commitu zapsat svůj řádek do „Teď rozpracované“, na konci ho přesunout a upravit frontu.

## Teď rozpracované

| Agent | Větev | Co | Stav |
| --- | --- | --- | --- |
| Claude Code | `claude/swift-knihovna-core` | A1: modely a logika knihovny v KartickyCore | PR otevřený, čeká na revizi |
| Claude Code | `claude/swift-knihovna-app` | A2: ukládání, AppModel, skutečná Sbírka a Wishlist (staví na #13 a #12) | PR otevřený, čeká na revizi |
| Claude Code | `claude/project-thread-2snbxt` | Výkon a stabilita: knihovna se při nečitelném souboru nepřepíše, zálohy, rychlý JSON, cache obrázků, testy velké sbírky, KartickyCore CI na Linuxu | PR otevřený |
| Claude Code | `claude/swift-redesign` | Redesign Swift aplikace pro build 102 (Cinzel, staré zlato, lišta Sbírka · Balíčky · Hra · Hledat + Skenovat, Chci ve Sbírce) | PR otevřený, čeká na revizi |
| Claude Code | `claude/project-thread-r7rihw` | Fáze 5: Balíčky (seznam, detail s velitelem, přidávání karet ze Scryfallu, chybí + do Chci, křivka many, legalita, import/export textu); `ScryfallClient` pro síť Scryfallu | rozpracované |
| Claude Code | `claude/project-thread-girumj` | Fáze 4 (část): detail karty – anglický text u cizojazyčných karet (přepínač na jazyk karty), „Co karta umí“ z offline slovníku (`Keywords.swift`, port keywords.ts) | PR #18 otevřený |

## Fronta (Swift, podle docs/swiftui-plan.md)

1. **Fáze 2** – knihovna offline, hledání s filtry, detail karty, Sbírka, Wishlist.
2. **Fáze 3** – šanony, import/export CSV.
3. Fáze 4–7 podle plánu.

## Pro Jakuba

- Self-hosted runner pro Swift testy u PR (`docs/lokalne.md`, bod 3) – volitelné.
- Ověřit, že aplikace Kartičky v App Store Connect patří týmu `NL96UW5HVB` (podepisování z Xcode).

## Hotovo

- 9. 12. 2026 – fáze 5 Balíčky (`claude/project-thread-r7rihw`, PR #24): seznam rozdělený na Mám doma / Online návrhy, detail s velitelem, dlaždice (karty, průměr many, co chybí → Chci), křivka many, legalita formátu, rozbor (země, šance na 2–4 země v první ruce a na zem v každém tahu do 3. a 4. tahu, bilance barev), přidávání ze Scryfallu i z vlastní sbírky s limitem kusů (Commander 1, jinak 4), import a export seznamu (Moxfield, Archidekt, Arena), kopie balíčku, „Postavil jsem ho“, zkušební ruka (London mulligan, v Commanderu první zdarma, tahy podle pravidel – začínající ve hře dvou hráčů v prvním tahu nelíže), `ScryfallClient`, `DeckStats`/`DeckText` s fixture z TypeScriptu. Zbývá ručně proklikat Co chybí, nový balíček z vloženého seznamu, nabídku ⋯ a detail karty v simulátoru.
- 9. 12. 2026 – fáze 7 Hra (`claude/project-thread-5uz3ct`, PR #21): `LifeCounter.swift` v KartickyCore (port lifeCounter.ts + partneři, daň, Brawl 25/30, monarcha, iniciativa, den/noc, tahy, velitel s ilustrací), panely 1–6 hráčů kolem stolu, žetony v panelu, Kdo začne?, Konec tahu, kostky k4–k100, mince, planární kostka, nastavení a historie. Zbývá: velitel s infectem (commander damage jako jed), zranění od vlastního velitele v rukou soupeře, převzetí rozehrané hry z Expo aplikace (fáze 8).
- 17. 11. 2026 – plán přepisu, kostra `swift/`, testovací data z TS (PR #8).
- 17. 11. 2026 – fáze 0 a 1 (`claude/swift-zaklad`): kostra jde přeložit beze změn; navigace s vlastní skleněnou lištou (4 záložky + kulaté Skenovat; systémová záložka s rolí hledání se na iOS 27 neoddělí), komponenty `CardImage` (cache v `Caches/cards/`), `FoilShine`, `ManaDots`, `PriceText`, `ColorIdentityGradient`, `CardSummary` + mock data, `formatPrice` v KartickyCore (6 případů z fixture), snapshoty obrazovek a komponent. Snapshoty obrazovek jdou jen s `drawHierarchyInKeyWindow: true` (jinak prázdné) a s tolerancí barvy kvůli sklu.
- 17. 11. 2026 – doladění (`claude/swift-dolazeni`): velký titulek Sbírky (hledání se ukáže stažením dolů), vybraná záložka na hustém materiálu, nová ikona bez fialové (`scripts/swift-icon.swift`).
