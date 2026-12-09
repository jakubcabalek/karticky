# Kartičky – stav práce (sdílená paměť agentů)

Agenti si nic nepamatují mezi sezeními. Tady je, kde se skončilo. Na začátku sezení: `git fetch origin`, přečíst `AGENTS.md`, tento soubor a `gh pr list`. Při první commitu zapsat svůj řádek do „Teď rozpracované“, na konci ho přesunout a upravit frontu.

## Teď rozpracované

| Agent | Větev | Co | Stav |
| --- | --- | --- | --- |
| Claude Code | `claude/swift-knihovna-core` | A1: modely a logika knihovny v KartickyCore | PR otevřený, čeká na revizi |
| Claude Code | `claude/swift-knihovna-app` | A2: ukládání, AppModel, skutečná Sbírka a Wishlist (staví na #13 a #12) | PR otevřený, čeká na revizi |
| Claude Code | `claude/project-thread-ggtia4` | Podle konkurence (ManaBox, Dragon Shield, EchoMTG): import/export CSV + záloha, šanony a stav karty, doplňování edic, výměna | PR otevřený, čeká na build na Macu a revizi |
| Claude Code | `claude/project-thread-2snbxt` | Výkon a stabilita: knihovna se při nečitelném souboru nepřepíše, zálohy, rychlý JSON, cache obrázků, testy velké sbírky, KartickyCore CI na Linuxu | PR otevřený |
| Claude Code | `claude/swift-redesign` | Redesign Swift aplikace pro build 102 (Cinzel, staré zlato, lišta Sbírka · Balíčky · Hra · Hledat + Skenovat, Chci ve Sbírce) | PR otevřený, čeká na revizi |
| Claude Code | `claude/project-thread-r7rihw` | Fáze 5: Balíčky (seznam, detail s velitelem, přidávání karet ze Scryfallu, chybí + do Chci, křivka many, legalita, import/export textu); `ScryfallClient` pro síť Scryfallu | rozpracované |
| Claude Code | `claude/project-thread-33ab84` | Sken: edice i u starých karet (číslo „123/350“, ilustrátor, rok ©) a foil (hvězdička v řádku edice, jediné provedení, přepínač Foily) | rozpracované |
| Claude Code | `claude/project-thread-5gvpz9` | Draft simulátor (z Balíčků): edice ze Scryfallu, 8 hráčů se 7 boty, 3 boostery, stavba balíčku na 40 karet a uložení do Balíčků | PR #27 otevřený |
| Claude Code | `claude/project-thread-uf8t21` | Statistiky her: hráč a balíček u panelu ve Hře, zápis výsledku na konci hry, Statistiky (podle balíčku, soupeři, rozbor, žebříček party), ruční zápis, Parta přes MultipeerConnectivity (staví na větvích Hry 5uz3ct a Balíčků r7rihw) | rozpracované |
| Claude Code | `claude/project-thread-girumj` | Fáze 4 (část): detail karty – anglický text u cizojazyčných karet (přepínač na jazyk karty), „Co karta umí“ z offline slovníku (`Keywords.swift`, port keywords.ts) | PR #18 otevřený |
| Claude Code | `claude/project-thread-bt0t5w` | Refaktoring po krocích, 1. krok KartickyCore beze změny chování: `Dates.swift` (jedno čtení ISO data), `CzechPlural.swift`, `updating`/`cardEntries` pro řádky sbírky, `CardLanguages.swift`, počítadlo rozdělené na `LifeCounter` / `LifeGameJSON` / `TableTools`. Další krok: obrazovky (jen s buildem na Macu) | PR otevřený |
| Claude Code | `claude/project-thread-bvk9h5` | Refaktoring 2. krok, aplikační vrstva beze změny chování a vzhledu: jedno časové razítko (`isoString` z KartickyCore), `JSONFileStore` + `SaveDebouncer` pro soubory statistik, hry a cen (formát hlídají testy), `ToolbarTitle`/`TreasureAmount` v KartickyUI, `changeDirection`/`periodText` sdílené s widgetem, čistý přesun částí Sbírky, Statistik, Kde koupit a sítě cen do vlastních souborů | hotovo, čeká na PR |

## Fronta (Swift, podle docs/swiftui-plan.md)

1. **Fáze 2** – knihovna offline, hledání s filtry, detail karty, Sbírka, Wishlist.
2. **Fáze 3** – šanony, import/export CSV.
3. Fáze 4–7 podle plánu.

## Pro Jakuba

- Na telefonu, kde byla Expo aplikace (build 3), nainstalovat Swift build s převzetím dat a podívat se do Nastavení na řádek „Převzato …“: sedí počet karet, Chci a balíčků? Kdyby ne, Expo data na telefonu pořád jsou a převzetí jde zopakovat.

- Self-hosted runner pro Swift testy u PR (`docs/lokalne.md`, bod 3) – volitelné.
- Ověřit, že aplikace Kartičky v App Store Connect patří týmu `NL96UW5HVB` (podepisování z Xcode).

## Hotovo

- 9. 12. 2026 – doporučení z EDHREC (`claude/edhrec`): v detailu balíčku s velitelem tlačítko „Doporučení k veliteli“ (i v nabídce „…“). Skupiny jako na EDHREC česky (Nové karty, Nejhranější, Typické pro tohohle velitele, Bytosti, …), bez karet, které už v balíčku jsou, v každé skupině nahoře karty ze sbírky („Máš“), podíl balíčků. Karta jde do balíčku (ze sbírky, jinak tisk ze Scryfallu) nebo do Chci. Partneři: nejdřív stránka dvojice, pak každý zvlášť. Cache odpovědí v `Caches/edhrec` na týden, mezi dotazy na EDHREC aspoň 1 s. `KartickyCore/Library/EDHREC.swift` (adresa, čtení, řazení; fixture ze skutečné odpovědi), `Services/EdhrecClient.swift`, `Screens/Decks/EdhrecSheet.swift`. Vyzkoušeno v simulátoru se skutečným EDHREC (Atraxa).

- 9. 12. 2026 – převzetí dat z Expo aplikace (`claude/prevzeti-expo`): při prvním spuštění Swift aplikace se jednou přečte AsyncStorage Expo aplikace (`Application Support/<bundle id>/RCTAsyncLocalStorage_V1`, starší složky v `Documents`; hodnoty v `manifest.json` nebo v souboru pojmenovaném MD5 klíče), knihovna veřejné i testovací verze se **spojí** se Swift knihovnou (`mergeLibraries`, nic se nepřepíše) a rozehraná hra se převezme, když ve Swift aplikaci žádná není. Expo data zůstanou beze změny. Souhrn „Převzato …“ v Nastavení. `ExpoStorage.swift` (KartickyCore, fixture složky AsyncStorage z TypeScriptu), `Services/ExpoTakeover.swift`. Ověřeno v simulátoru se složkou AsyncStorage; na telefonu s Expo buildem 3 ověří Jakub (viz Pro Jakuba).

- 9. 12. 2026 – fáze 5 Balíčky (`claude/project-thread-r7rihw`, PR #24): seznam rozdělený na Mám doma / Online návrhy, detail s velitelem, dlaždice (karty, průměr many, co chybí → Chci), křivka many, legalita formátu, rozbor (země, šance na 2–4 země v první ruce a na zem v každém tahu do 3. a 4. tahu, bilance barev), přidávání ze Scryfallu i z vlastní sbírky s limitem kusů (Commander 1, jinak 4), import a export seznamu (Moxfield, Archidekt, Arena), kopie balíčku, „Postavil jsem ho“, zkušební ruka (London mulligan, v Commanderu první zdarma, tahy podle pravidel – začínající ve hře dvou hráčů v prvním tahu nelíže), `ScryfallClient`, `DeckStats`/`DeckText` s fixture z TypeScriptu. Vše prokliknuto v simulátoru (opravy PR #30). Zbývá: tvar „Balíček má 2 karet“ v deckStats.ts (opravit v TS + fixture + Swift), doporučení z EDHREC.
- 9. 12. 2026 – sledování ceny sbírky (`claude/project-thread-u7z25p`, PR #19): `PriceTracking.swift` v KartickyCore (kurz ČNB, historie hodnoty v EUR i USD, změna za týden jen z pohybu cen, vývoj ceny karet z Chci, cílová cena bez tichého zahození), `PriceTracker` (denní obnova přes ScryfallClient, i na pozadí, upozornění „Zlevnilo“), Hodnota pokladu s grafem a obrazovka vývoje hodnoty, Nastavení měny (€ Cardmarket / $ TCGplayer, volitelně Kč), Kde koupit: Cardmarket + odkazy do Najády, Černého rytíře a Blacklotusu (`functions/api/shop-prices` obchody nestahuje kvůli robots.txt, jen odkazy). Zbývá: widget Hodnota pokladu (lokální větev `claude/widget-hodnota-pokladu` na Macu, čeká na App Group v Apple účtu), ceny z obchodů až s jejich feedem nebo svolením.
- 9. 12. 2026 – fáze 7 Hra (`claude/project-thread-5uz3ct`, PR #21): `LifeCounter.swift` v KartickyCore (port lifeCounter.ts + partneři, daň, Brawl 25/30, monarcha, iniciativa, den/noc, tahy, velitel s ilustrací), panely 1–6 hráčů kolem stolu, žetony v panelu, Kdo začne?, Konec tahu, kostky k4–k100, mince, planární kostka, nastavení a historie. Zbývá: velitel s infectem (commander damage jako jed), zranění od vlastního velitele v rukou soupeře, převzetí rozehrané hry z Expo aplikace (fáze 8).
- 17. 11. 2026 – plán přepisu, kostra `swift/`, testovací data z TS (PR #8).
- 17. 11. 2026 – fáze 0 a 1 (`claude/swift-zaklad`): kostra jde přeložit beze změn; navigace s vlastní skleněnou lištou (4 záložky + kulaté Skenovat; systémová záložka s rolí hledání se na iOS 27 neoddělí), komponenty `CardImage` (cache v `Caches/cards/`), `FoilShine`, `ManaDots`, `PriceText`, `ColorIdentityGradient`, `CardSummary` + mock data, `formatPrice` v KartickyCore (6 případů z fixture), snapshoty obrazovek a komponent. Snapshoty obrazovek jdou jen s `drawHierarchyInKeyWindow: true` (jinak prázdné) a s tolerancí barvy kvůli sklu.
- 17. 11. 2026 – doladění (`claude/swift-dolazeni`): velký titulek Sbírky (hledání se ukáže stažením dolů), vybraná záložka na hustém materiálu, nová ikona bez fialové (`scripts/swift-icon.swift`).
