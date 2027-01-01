# Vzhled Swift aplikace: „inkoust a jiskra“

Majitel 22. 12. 2026: „chci, ať to vypadá prémiově, tohle je furt takový nic moc“ a „prémiový myslím jako profesionální, ale ne stránka s diamantama, furt je to aplikace na hry, ale chci, aby to mělo šmrnc“. Zlato, Cinzel, kurzíva a rámečky kolem všeho (redesign z 9. 12., „noční stůl při svíčce“) proto skončily. Starší zadání platí dál: nativně vypadající aplikace (17. 11.), grafiku dělají karty.

## Koncept

Kartičky jsou appka pro hráče Commanderu v Česku. Odlišuje je: **všechno v korunách** (ceny českých e-shopů, nejlevnější zvýrazněná), **rychlé skenování celého balíčku** včetně italských, německých a dalších jazykových verzí, **česky**: překlad textu karty a vysvětlení, co karta dělá.

## Zásady

- **Systémové ovládání, vlastní povrch.** `TabView`, `NavigationStack`, `List`, `.searchable`, `sheet`, `Menu`, swipe akce a kontextová menu zůstávají systémové (chování, přístupnost, Dynamic Type do accessibility3).
- **Barvu dělají karty a mana.** Rozhraní je skoro neutrální: chladný inkoust, plochy odlišené jasem. Barevné jsou obrázky karet, barvy many (hráči, balíčky, ikony řádků) a jedna jiskra.
- **Jeden akcent.** Oranžová jiskra patří hlavnímu tlačítku obrazovky, tlačítku Skenovat, tintu a grafům. Vybraný stav (kapsle, záložka, segment) akcent nepoužívá: je světlejší nebo obrácený.
- **Hloubka místo obrysů.** Panel je plocha s vlasovou linkou nahoře a měkkým stínem. Žádné barevné rámečky, dvojité linky ani ornamenty.
- **Velká, sebevědomá čísla.** Hodnota sbírky, životy, počty: titulkové písmo, těsné prostrkání, číslice stejné šířky.
- **Pohyb s citem:** tlačítka a dlaždice se při stisku pružně zmáčknou, vybraný segment se přesouvá, lesk fólie podle náklonu (při „Omezit pohyb“ statický), haptika u životů a rozpoznání karty.
- **Žádné kopie grafiky Magicu** (rámy, mana symboly, písmo Beleren/Plantin). Obrázky karet jen celé, s řádkem autora.

## Písmo

- **Titulky a velká čísla:** Bricolage Grotesque (Google Fonts, licence OFL, přibalené jako tři pevné řezy z variabilního písma: ExtraBold a SemiBold při šířce 88, zúžený ExtraBold při šířce 75 pro životy). `Font.display(size, relativeTo:)`, `Font.displayFixed(size, condensed:)`. Záporné prostrkání (asi −2,5 % velikosti).
- **Všechno ostatní:** SF (systém), Dynamic Type. Podtitulek pod titulkem je `.subheadline` v `kartickyLore`; na čtyřech hlavních záložkách se nepoužívá.
- Stará jména `.cinzel`, `.cinzelFixed`, `.lore` vedou na nové písmo, v novém kódu se nepoužívají.

## Barvy (`KartickyUI/Theme.swift`, tmavý / světlý)

- **Plochy:** `kartickyBackground` `#0B0C10` / `#F4F3F0`, `kartickySurface` `#15171D` / `#FFFFFF`, `kartickySurfaceRaised` `#1F222B` / `#E9E8E4`, `kartickyHairline` bílá 7 % / černá 8 %. Pozadí má nahoře jemnou auru (jiskra vpravo, modrá vlevo).
- **Text:** `kartickyHeading` `#F4F5F7` / `#14161B`, `kartickyLore` `#9BA1AE` / `#555B68`, `kartickyMuted` `#858C9A` / `#666C7A`. Ceny mají barvu hlavního textu, polotučně.
- **Jiskra:** `kartickyAccent` `#FF7A33` / `#C8480F` (tint, odkazy), výplň hlavního tlačítka přechod `#FFB23E → #FF7A33` (`kartickyAccentBright`, `kartickyAccentFill`) s tmavým textem `kartickyOnAccent` `#1C0E05`. Žádná fialová.
- **Stavy:** `kartickyPositive` `#4ED68A` („máš“, „přidáno“, „zlevnilo“), `kartickyWarning` `#FFC94A` („chybí“, „zkontroluj“), `kartickyDanger` `#FF8A70`.
- **Barvy many** (kolečka, grafy, panely hry, ikony): W `#F2E9C9`, U `#4A9DF0`, B `#8A78A0`, R `#F0553A`, G `#3FB267`, C `#A9B0BC`.
- **Vždy tmavé obrazovky** (skener, počítadlo životů): pozadí `#050608`, plovoucí panely `#101217` 90 % s hranou bílá 12 %, text bílý a bílá 68 %.

## Navigace

Spodní skleněná lišta: **Sbírka, Balíčky, Hra, Hledat** (vybraná záložka je bílá, ostatní tiché) a vedle ní kulaté tlačítko **Skenovat** v přechodu jiskry, jediný barevný prvek lišty. Wishlist je seznam „Chci“ ve Sbírce.

Rozdělení (přepracováno 21. 12. 2026, „zamysli se nad strukturou všech menu“):

- **Každá záložka má jednu věc a ta je vidět hned.** Sbírka = karty, Balíčky = balíčky, Hra = všechno u stolu, Hledat = hledání karet. Vedlejší cesty jsou jeden řádek zkratek (`ShortcutBar`: stejně široké buňky, ikona a název), všechny vidět bez posouvání, ne sekce dlaždic nad obsahem.
- **Erb vpravo nahoře je na všech čtyřech záložkách** (`ProfileButton`) a otevírá Nastavení.
- **Nejvýš jedno hlavní tlačítko (`.gold`) na obrazovku**, ta nejčastější věc (Balíčky: „+“, detail karty: přidat do sbírky). Ostatní jsou tichá (`.kartickyQuiet`), stejně tak tlačítko, které se opakuje v každém řádku. Další funkce nejsou ikony bez popisku.
- **Rozcestník je jeden panel** (`HubPanel`) s řádky `HubRow` / `HubRowLabel` a vláskovou linkou, ne řada samostatných karet. Řádky mají `IconTile` v různých barvách.
- **Sbírka:** „+“ v hlavičce, Hodnota pokladu, zkratky *Chci · Šanony · Edice · Výměna* (import, export a záloha jsou v Nastavení), pak hned hledání, řazení, filtry a karty. Prázdná sbírka nabízí jen Skenovat, Vyhledat a Importovat.
- **Balíčky:** zkratky *Co koupit · Kolize · Postavit ze sbírky* (jen když je co ukázat), pak balíčky.
- **Hra** je rozcestník (`GameHubScreen`): panel počítadla životů (*Pokračovat* v rozehrané hře se stavem hráčů, nebo *Hrát*; vedle *Nová hra / Nastavit*), **U stolu** (Vyfotit boj, i s ručním zadáním; Najdi výhru; Kostky a mince; Pravidla, i se střetem dvou karet), **Před hrou a po hře** (Kdo dneska vyhraje?, Statistiky her, Otevřít booster, Draft; Draft je ve verzi 1.0 schovaný přepínačem `ReleaseFeatures.draft`). Rozdělaný booster nebo draft změní svůj řádek na *Pokračovat*. Počítadlo se otevírá přes celou obrazovku a křížek vrací sem.
- **Hledat** hledá jen karty. „+“ u výsledku ji přidá do Sbírky, Chci nebo balíčku bez otevření; bez dotazu jsou vidět poslední hledání.
- **Každá funkce má jedno místo.** Co je na obrazovce, není znovu v nabídce „…“ (výjimka: podržení karty je zkratka k tomu, co má její detail).
- **Karta vede dál:** z detailu jde „Do balíčku“, ťuknutí na balíček v „V balíčcích“ ho otevře (`appLinks`). Totéž ze Sbírky, Hledat i balíčku.
- **Ťuknutí na záložku, na které už jsi,** ji vrátí na začátek (v Hledat otevře klávesnici).
- **Ukládání a odchod jsou všude stejné** (24. 12. 2026, „blbě se tam orientuje, odchází, ukládá“):
  - Obrazovka přes celý displej má vlevo nahoře křížek *Zavřít*. Zavření nic nezahodí a na nic se neptá, rozdělané jde dokončit tam, odkud se otevřela. Zahodit je samostatná akce uvnitř.
  - List, který ukládá průběžně nebo jen něco ukazuje, má vpravo nahoře *Hotovo*.
  - Formulář, který se ukládá najednou, a výběr karty mají vlevo *Zrušit* (formulář vpravo *Uložit*). Rozepsaný formulář nejde zavřít stažením dolů.
  - Zadané u stolu (boj, výhra) a výměna přežijí návrat zpátky, dokud aplikace běží; maže je *Vyčistit*.
  - Tlačítko, které ukládá, říká co a kam. Po uložení mimo dohled to potvrdí hlášení nad lištou (`appLinks.notify`, `AppNotice`) s *Otevřít*.
  - Ptáme se jen na to, co nejde vrátit. Smazaná karta se neptá, hlášení nabízí *Vrátit*.
- **Stavy:** prázdná obrazovka vždy nabízí další krok, chyba *Zkusit znovu* a řekne, co se nepovedlo. Dokud se knihovna nenačte, netvrdíme, že je prázdná (`LibraryStatusView`).

## iPad

Od 1. 1. 2027 běží stejná aplikace i na iPadu (Jakub: „udělej verzi pro ipad“), ve všech natočeních i v okně. Není to druhá aplikace ani jiný vzhled, jen se jinak skládá:

- **Rozhoduje šířka, ne typ zařízení** (`horizontalSizeClass`, u sloupců naměřená šířka). Úzké okno na iPadu vypadá jako telefon.
- **Postranní lišta** (`AppSideRail`) místo spodní: záložky nahoře, Skenovat dole. ⌘1 až ⌘4 přepíná záložky.
- **Obsah se neroztahuje od kraje ke kraji.** `kartickyScreenBackground(width:)` ho drží uprostřed: `.readable` (výchozí: seznamy, formuláře, text), `.medium` (Hra), `.wide` (mřížky karet a dva sloupce). Pozadí jde do krajů.
- **Mřížky** (`cardGridColumns`) přidávají sloupce, karty zůstávají podobně velké. Balíčky jsou vedle sebe.
- **Detail karty a balíčku** (`SidePaneLayout`): vlevo karta nebo hlavička balíčku a stojí na místě, vpravo obsah.
- **Počítadlo** vyplní celý displej i na šířku, ovládání a štítky jsou větší; obrázky v Rozložení stolu mají tvar iPadu (`tableShape`).
- **Kamera** se otáčí s rozhraním. Když ji systém v děleném okně vypne, obrazovka to řekne.
- **Texty:** kde se mluví o „telefonu“ jako o tomhle zařízení, má `Localizable.xcstrings` variantu pro iPad.

## Obrazovky

- **Sbírka:** titulek, karta „Hodnota pokladu“ (Kč, změna za týden, graf 30 dní), Seznamy jako kapsle (Vše, šanony, Na výměnu, Chci s odznakem „3 zlevnily“, Bulk), mřížka karet po 3 (jméno, počet a foil, cena v Kč).
- **Detail karty** (pod kartou přepínač *Jak funguje* / *Verze a ceny*): záře v barvě karty, karta s leskem, jméno v jazyce karty + „česky …“, mana, typ, edice, jazyk, „Máš 2× · foil“. Tlačítka *Do sbírky* / *Chci* / *Do balíčku*. **Text karty** s přepínačem Česky / jazyk karty, nadpis **Co dělá** s vysvětlením lidskou řečí. **Kde ji koupit:** e-shopy v Kč se skladem, nejlevnější zvýrazněná. Patička „Data o kartách: Scryfall · překlad strojový, může být nepřesný“.
- **Skenování karet** (`ScanScreen`, 24. 12. 2026): celá obrazovka kamera a bílé rohy rámečku. Jeden způsob práce: každá přečtená karta se **hned uloží** tam, co je napsané nahoře uprostřed (*Ukládat do: Sbírka ▾*, dál Chci, Nový balíček, existující balíčky; u balíčku přepínač „i do Sbírky“). Tlačítko Uložit neexistuje. Vlevo křížek jen zavře, vpravo „…“ má svítilnu, foily a výběr z fotek. Dole poslední karta s počtem, *Upravit* (foil, jiná edice nebo karta, přesunout) a *Vrátit*; pod ní počet karet (otevře seznam) a *Hotovo*. Hotovo nový balíček pojmenuje podle velitele a otevře; po křížku na rozdělaný nový balíček nebo karty ke kontrole skener počká.
- **Naskenované karty** (`ScanListScreen`): list se všemi kartami, nejisté nahoře (*Sedí*), změny platí hned. Hotovo ve skeneru ho samo ukáže, když je co zkontrolovat.
- **Balíček:** hlavička v přechodu barev velitele s jeho kartou, dlaždice (99/100 karet, průměr many, „7 chybí · 1 340 Kč · do Chci“), křivka many (Swift Charts, sloupce v barvě jiskry), typy karet.
- **Hra:** 2–6 panelů v přechodech barev many se světlou hranou (hráč na tahu ji má silnější), horní řada otočená, životy v titulkovém písmu, štítky jed a velitel, uprostřed tmavá kapsle (Zpět, kostka, *Kdo začne?*, Ukončit).
- **Nastavení hry** (`GameSetupSheet`, 25. 12. 2026): nahoře *Hráči u stolu*, jeden řádek na hráče (barva panelu, jméno, „To jsi ty“ a balíček), pod nimi *Nová hra*. Ťuknutí otevře stránku hráče (`PlayerSetupScreen`): *Kdo to je* (Já / spárovaný kamarád / Někdo jiný, každý s vysvětlením), *S čím hraje*, *Vzhled panelu*. Telefon bez vyplněného jména se ostatním hlásí svým názvem, nikdy „Já“.
- **Rozložení stolu** (`TableLayoutScreen` v Nastavení hry, 28. 12. 2026): nahoře telefon se jmény hráčů, ťuknutí na místo = tady sedím já; pod ním nabídka rozložení pro daný počet hráčů (já v čele a ostatní po stranách, dva proti dvěma po stranách, každý na jedné straně …). Nové rozložení mě posadí dolů. Pořadí tahů se nemění, stůl se jen pootočí. Volba je jen v telefonu, zvlášť pro každý počet hráčů. U sdíleného stolu platí tvar rozložení, ale panely nejsou otočené a vlastní je vždy první. Když někdo sedí po straně, ovládání uprostřed se po chvíli sbalí. Čárka v obrázku rozložení ukazuje, u kterého kraje kdo sedí (jinak vypadají dvě nabídky stejně); když střed displeje leží na hraně mého panelu (já v čele), jméno je o kus níž a odpočet hry zůstává vodorovně.
- **Časovač** (`GameTimerSection` v Nastavení hry, 28. 12. 2026): vypnutý, na tah, nebo na celou hru; platí hned a zůstává i pro další hru. V rozehrané hře je v ovládání místo *Kdo začne?* zbývající čas, ťuknutí ho zastaví a pustí. Limit na tah ukazuje i tlačítko *Konec tahu*. Posledních deset sekund a přes čas je červeně, po vypršení telefon zapípá, tah ale vždy ukončuje hráč. Tikání se u sdíleného stolu neposílá, každý telefon ho dopočítá.
- **Hledat:** titulek, pole hledání (jména ve všech jazycích), filtry jako kapsle (barvy, typ, cena v Kč, edice), sekce „Ve sbírce“ (s „máš N×“) a „Všechny karty“ (+ do Chci).

## Komponenty (`KartickyUI`)

`CardImage` (obrázek ze Scryfallu s cache, zaoblení podle poměru karty, placeholder, tenká světlá hrana), `FoilShine`, `ManaDots`, `PriceText`, `ColorIdentityGradient`, `ScanFrame` (bílé rohy), `GildedPanel` / `.gildedPanel` / `.kartickyPanel(prominent:)` (panel; `double`/`prominent` je hlavní panel obrazovky s nádechem jiskry), `Ornament` (nadpis sekce: malé verzálky vlevo), `IconTile` (ikona řádku v barevném čtverci), `LanguageBadge`, `KartickyChip` (vybraná je obrácená), `PositiveBadge`, `StatTile`, `ScreenHeader`, `ToolbarTitle`, `TreasureAmount`, `KartickySegmented`. Tlačítka: `.buttonStyle(.gold)` nebo `.kartickyPrimary` (hlavní, jiskra), `.kartickyQuiet` (vedlejší, zvýšená plocha), `.kartickyPressable` (dlaždice a karty). Jména s „gilded“ a „gold“ zůstala z předchozího vzhledu, ať se obrazovky nemusely přepisovat. Obrazovky si komponenty nekreslí samy a nepíšou barvy natvrdo.

**Jednotný povrch obrazovek:**

- Každá obrazovka má pozadí s aurou: `.kartickyScreenBackground()`; seznam se sekcemi `.kartickyList()` (insetGrouped + pozadí).
- **Jeden titulek v obsahu:** hlavní záložky `ScreenHeader` (36 pt), podobrazovky a listy `ScreenHeader(…, compact: true)` (28 pt) s nejvýš jedním podtitulkem; v seznamu jako první řádek s `.kartickyHeaderRow()`. Navigační lišta má jen tlačítka: `.kartickyNavigationTitle("…")` nechá název pro tlačítko Zpět, ale v liště ho neukáže.
- Řádky `List`/`Form` mají `.kartickyRow()` (plocha panelu, vlasová linka mezi řádky), souhrny a panely uvnitř seznamu `.kartickyClearRow()`. Krátké přehledy jsou ve `ScrollView` s `GildedPanel`.
- Nadpisy sekcí jsou `Ornament`, ne systémový šedý nadpis.
- Přepínače období a zobrazení `KartickySegmented`, ne systémový `.segmented`.
- **Klávesnice:** obrazovka s poli má `.kartickyDismissesKeyboard()` (potažení obsahu dolů klávesnici zavře, nad klávesnicí „Hotovo“; jednou na obrazovku, ne na každé pole), seznam s `.searchable` aspoň `.scrollDismissesKeyboard(.interactively)`. Jména: Return skočí na další pole (`.submitLabel(.next)`), u posledního `.done`. Spodní lišta se při psaní schová (`RootView`).
- Jedno hlavní tlačítko na obrazovku `.buttonStyle(.gold)`, akcent jen `Color.kartickyAccent`, čísla v titulkovém písmu, ceny přes `PriceText`, „máš“ `kartickyPositive`, „chybí“ `kartickyWarning`.

## Snapshoty

Každá obrazovka s mock daty: tmavý a světlý režim, iPhone 18 Pro, nejmenší iPhone, accessibility3. Hlavní obrazovky i na iPadu 13" na výšku a na šířku (`PadSnapshots`). Referenční PNG v `swift/KartickyTests/__Snapshots__`.
