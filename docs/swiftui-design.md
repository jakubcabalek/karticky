# Vzhled Swift aplikace: nativní iOS s fantasy duchem, grafiku dělají karty

Majitel 17. 11. 2026: „Zahoďme ten koncept, že každá stránka je jiná karta. Chci, ať to je native vypadající a do toho nějaká hezká grafika.“ Redesign 9. 12. 2026: „Klidně udělejme redesign“, „dej tomu trošku víc fantasy ducha“.

Návrh: plátno „Kartičky – redesign“ (claude.ai, https://claude.ai/artifact/5yRL9gAUkCWqyzfqxFQMXp), 7 klikacích obrazovek: Sbírka, Detail karty, Skenování balíčku, Balíček naskenován, Balíček, Hra, Hledat. Při rozporu platí plátno, tento soubor ho popisuje slovy.

## Koncept

Kartičky jsou appka pro hráče Commanderu v Česku. Odlišuje je: **všechno v korunách** (ceny českých e-shopů, nejlevnější zvýrazněná), **rychlé skenování celého balíčku** včetně italských, německých a dalších jazykových verzí, **česky**: překlad textu karty a vysvětlení, co karta dělá.

## Zásady

- **Systémové ovládání, fantasy povrch.** `TabView`, `NavigationStack`, `List`, `.searchable`, `sheet`, `Menu`, swipe akce a kontextová menu zůstávají systémové (chování, přístupnost, Dynamic Type do accessibility3). Fantasy dělá písmo, zlato, světlo a ornamenty, ne vlastní ovládací prvky.
- **Grafiku dělají karty samy.** Obrázky karet ze Scryfallu jsou hlavní vizuál; kolem nich teplá záře (rozmazaný obrázek karty nebo barvy many jako pozadí hlavičky).
- **Noční stůl při svíčce.** Výchozí je tmavý režim: téměř černé teplé pozadí s jemnou zlatavou září nahoře (`#2E2014` → `#0D0A08`). Světlý režim později jako „pergamen“.
- **Pohyb a světlo tam, kde dávají smysl:** lesk fólie podle náklonu (`CMMotionManager`, při „Omezit pohyb“ statický), natočení karty prstem, zoom přechod z mřížky do detailu, haptika u životů a rozpoznání karty.
- **Žádné kopie grafiky Magicu** (rámy, mana symboly, písmo Beleren/Plantin). Obrázky karet jen celé, s řádkem autora. Fantasy písmo je naše (Cinzel), ne Beleren.

## Písmo

- **Nadpisy a velká čísla:** Cinzel (Google Fonts, licence OFL, přibalené v aplikaci), 600–700, mírně prostrkané. Titulky obrazovek, hodnota sbírky, životy ve hře, název balíčku, jméno karty v panelu skeneru.
- **Podtitulky „lore“:** Cormorant Garamond kurzíva 16–17 pt pod titulkem („Tvoje pokladnice karet“, „Celý multivesmír karet“, „Přikládej karty jednu po druhé, ukládá se samo“). Nejvýš jeden na obrazovku.
- **Všechno ostatní:** SF (systém), Dynamic Type. Cinzel se při accessibility velikostech zmenšuje opatrně, text nesmí zmizet.

## Barvy

- **Akcent: staré zlato `#D9A653`** (tint, odkazy, aktivní záložka, rámečky), světlé zlato `#F0CF8A` (ceny), pergamenová `#F3E6C8` (nadpisy), `#BFA67A` (lore, popisky). Žádná fialová.
- **Hlavní tlačítka:** zlatý přechod `#EBC57E → #B9873C`, tmavý text `#241708`, jemný horní lesk.
- **Zlacené panely:** pozadí `#1D1610 → #130E0A`, okraj 1 pt `rgba(217,166,83,0.32)`, vnitřní záře. Karta hodnoty sbírky má dvojitý rámeček.
- **Ornament:** tenká zlatá linka mizící do stran kolem malých nadpisů sekcí („Co dělá“, „Ve sbírce · 2“).
- **Barvy many** (kolečka, grafy, panely hry): W `#F4EBCF`, U `#5C9BD1`, B `#4A3F4F`, R `#E0663A`, G `#5E9B4C`, C `#B8AE9C`.
- Zelená `#6FCF8E` / `#8FE0A8` pro „máš“, „přidáno“, „zlevnilo“, „skladem“; žlutá `#F2C14E` pro „chybí“ a „zkontroluj“.

## Navigace

Spodní skleněná lišta se zlatým okrajem: **Sbírka, Balíčky, Hra, Hledat** a vedle ní kulaté tlačítko **Skenovat** jako zlatý drahokam s prstencem. Wishlist je seznam „Chci“ ve Sbírce.

Rozdělení (přepracováno 21. 12. 2026, „zamysli se nad strukturou všech menu“):

- **Každá záložka má jednu věc a ta je vidět hned.** Sbírka = karty, Balíčky = balíčky, Hra = všechno u stolu, Hledat = hledání karet. Vedlejší cesty jsou jeden řádek zkratek (`ShortcutBar`: stejně široké buňky, ikona a název), všechny vidět bez posouvání, ne sekce dlaždic nad obsahem.
- **Erb vpravo nahoře je na všech čtyřech záložkách** (`ProfileButton`) a otevírá Nastavení.
- **Nejvýš jedno zlaté tlačítko v hlavičce** (Balíčky: „+“). Další funkce nejsou ikony bez popisku.
- **Sbírka:** „+“ v hlavičce, Hodnota pokladu, zkratky *Chci · Šanony · Edice · Výměna · Import*, pak hned hledání, řazení, filtry a karty. Prázdná sbírka nabízí jen Skenovat, Vyhledat a Importovat.
- **Balíčky:** zkratky *Co koupit · Kolize · Postavit ze sbírky* (jen když je co ukázat), pak balíčky.
- **Hra** je rozcestník (`GameHubScreen`): panel počítadla životů (*Pokračovat* v rozehrané hře se stavem hráčů, nebo *Hrát*; vedle *Nová hra / Nastavit*), **U stolu** (Kostky a mince, Spočítat boj, Najdi výhru, Jak se potkají dvě karty, Pravidla a encyklopedie), **Kronika a trénink** (Statistiky her, Draft). Počítadlo se otevírá přes celou obrazovku a křížek vrací sem.
- **Hledat** hledá jen karty. „+“ u výsledku ji přidá do Sbírky, Chci nebo balíčku bez otevření; bez dotazu jsou vidět poslední hledání.
- **Každá funkce má jedno místo.** Co je na obrazovce, není znovu v nabídce „…“ (výjimka: podržení karty je zkratka k tomu, co má její detail).
- **Karta vede dál:** z detailu jde „Do balíčku“, ťuknutí na balíček v „V balíčcích“ ho otevře (`appLinks`). Totéž ze Sbírky, Hledat i balíčku.
- **Ťuknutí na záložku, na které už jsi,** ji vrátí na začátek (v Hledat otevře klávesnici).
- **Stavy:** prázdná obrazovka vždy nabízí další krok, chyba *Zkusit znovu* a řekne, co se nepovedlo. Dokud se knihovna nenačte, netvrdíme, že je prázdná (`LibraryStatusView`).

## Obrazovky

- **Sbírka:** titulek + lore, karta „Hodnota pokladu“ (Kč, změna za týden, graf 30 dní), Seznamy jako kapsle (Vše, šanony, Na výměnu, Chci s odznakem „3 zlevnily“, Bulk), mřížka karet po 3 (jméno, počet a foil, cena v Kč).
- **Detail karty:** záře v barvě karty, karta s leskem, jméno v jazyce karty + „česky …“, mana, typ, edice, jazyk, „Máš 2× · foil“. Tlačítka *Do sbírky* / *Chci* / *Do balíčku*. **Text karty** s přepínačem Česky / jazyk karty, ornament **Co dělá** s vysvětlením lidskou řečí. **Kde ji koupit:** e-shopy v Kč se skladem, nejlevnější zlatě. Patička „Data o kartách: Scryfall · překlad strojový, může být nepřesný“.
- **Skenování balíčku:** celá obrazovka kamera, zlaté rohy rámečku, nad kartou štítek „jméno · edice · jazyk“. Nahoře Zavřít, *Ukládat do: Nový balíček ▾*, světlo. Dole zlacený skleněný panel: poslední karta (jméno v jazyce karty, edice, cena, „Přidáno do balíčku“), Foil / Jiná edice / Vrátit, pás posledních karet se štítky jazyka (DE, JA, IT…), průběh „Balíček: 64 karet“ s hodnotou a počtem ke kontrole, *Hotovo, uložit balíček*.
- **Balíček naskenován:** titulek + lore („100 karet ve 4 jazycích, hodnota …“), název, velitel (navržený), kapsle jazyků s počty, žlutý panel „Zkontroluj N karet“ (Ano / Jiná), přepínač „Přidat karty i do sbírky“, velké *Uložit balíček*.
- **Balíček:** hlavička v přechodu barev velitele s jeho kartou, dlaždice (99/100 karet, průměr many, „7 chybí · 1 340 Kč · do Chci“), křivka many (Swift Charts, zlaté sloupce), typy karet.
- **Hra:** 2–6 panelů v přechodech barev many se zlatým vnitřním rámečkem a vinětou, horní řada otočená, životy v Cinzel, štítky jed a velitel, uprostřed zlacená kapsle (Zpět, kostka, *Kdo začne?*, Ukončit).
- **Hledat:** titulek + lore, pole hledání (jména ve všech jazycích), filtry jako kapsle (barvy, typ, cena v Kč, edice), sekce „Ve sbírce“ (s „máš N×“) a „Všechny karty“ (+ do Chci).

## Komponenty (`KartickyUI`)

`CardImage` (obrázek ze Scryfallu s cache, zaoblení podle poměru karty, placeholder, tenký zlatý okraj), `FoilShine` (modifikátor lesku), `ManaDots`, `PriceText`, `ColorIdentityGradient`, `LifePanel`, `ScanFrame`, `GildedPanel` (zlacený panel), `Ornament` (nadpis sekce s linkou), `LanguageBadge` (štítek jazyka karty), `GoldButtonStyle`, `StatTile`, `ScreenHeader` (titulek v Cinzelu + lore na hlavních obrazovkách), `ToolbarTitle`. Obrazovky si je nekreslí samy.

**Jednotný povrch obrazovek** (10. 12. 2026, pravidla v `docs/redesign/README.md`, „Společná pravidla“):

- Každá obrazovka má pozadí se září: `.kartickyScreenBackground()`; seznam se sekcemi `.kartickyList()` (insetGrouped + pozadí).
- **Jeden titulek v obsahu:** hlavní záložky `ScreenHeader` (32 pt), podobrazovky a listy `ScreenHeader(…, compact: true)` (28 pt) s jedním lore řádkem; v seznamu jako první řádek s `.kartickyHeaderRow()`. Navigační lišta má jen tlačítka: `.kartickyNavigationTitle("…")` nechá název pro tlačítko Zpět, ale v liště ho neukáže.
- Řádky `List`/`Form` mají `.kartickyRow()` (barva zlaceného panelu, zlatá linka 13 % mezi řádky), souhrny a panely uvnitř seznamu `.kartickyClearRow()`. Okraj kolem celé sekce systémový seznam neumí; kde na něm záleží (krátké přehledy), je obsah ve `ScrollView` s `GildedPanel`.
- Nadpisy sekcí jsou `Ornament`, ne systémový šedý nadpis.
- Přepínače období a zobrazení `KartickySegmented` (zlatá segmentová kapsle), ne systémový `.segmented`.
- **Klávesnice:** obrazovka s poli má `.kartickyDismissesKeyboard()` (potažení obsahu dolů klávesnici zavře, nad klávesnicí „Hotovo“; jednou na obrazovku, ne na každé pole), seznam s `.searchable` aspoň `.scrollDismissesKeyboard(.interactively)`. Jména: Return skočí na další pole (`.submitLabel(.next)`), u posledního `.done`. Spodní lišta se při psaní schová (`RootView`).
- Jedno hlavní tlačítko na obrazovku `.buttonStyle(.gold)`, akcent jen `Color.kartickyAccent`, čísla v Cinzelu, ceny přes `PriceText`, „máš“ `kartickyPositive`, „chybí“ `kartickyWarning`.

## Snapshoty

Každá obrazovka s mock daty: tmavý a světlý režim, iPhone 18 Pro, nejmenší iPhone, accessibility3. Referenční PNG v `swift/KartickyTests/__Snapshots__`.
