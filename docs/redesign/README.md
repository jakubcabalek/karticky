# Návrh „Kartičky – redesign“ (9. 12. 2026)

> **Vzhled z tohoto návrhu už neplatí** (22. 12. 2026): zlato, Cinzel a zlacené panely nahradil „inkoust a jiskra“, popsaný v `docs/swiftui-design.md`. Soubory tu zůstávají jako předloha rozložení a textů obrazovek, barvy a písmo z nich neber.

Zdrojové soubory obrazovek z návrhového plátna na claude.ai (https://claude.ai/artifact/5yRL9gAUkCWqyzfqxFQMXp). Každý `.dc.html` je jedna obrazovka iPhonu 390 × 844 bodů: HTML s inline styly, data a stav ve skriptu `Component` dole. Slouží jako přesná předloha barev, rozměrů a textů pro SwiftUI; slovní popis je v `docs/swiftui-design.md`.

| Soubor | Obrazovka |
| --- | --- |
| `Main.dc.html` | Sbírka |
| `Karta.dc.html` | Detail karty (překlad, Co dělá, Kde ji koupit) |
| `Skenovat.dc.html` | Skenování balíčku |
| `BalicekUlozit.dc.html` | Balíček naskenován |
| `Balicek.dc.html` | Balíček |
| `Hra.dc.html` | Hra (životy) |
| `Hledat.dc.html` | Hledat |
| `Draft.dc.html` | Draft: výběr z boosteru (vybraná karta zvednutá se zlatou září, tlačítko „Vzít …“) |
| `Statistiky.dc.html` | Statistiky her (jeden velký titulek bez malého v liště, posledních 10 her jako kosočtverce, Rozbor, úspěšnost balíčků) |
| `Hodnota.dc.html` | Vývoj hodnoty pokladu (graf v panelu s obdobím, Zdražilo / Zlevnilo) |
| `CoKoupit.dc.html` | Co koupit (titulek + lore, souhrnný panel, skupiny po balíčcích s barvami a ornamentem) |
| `Zkusebni.dc.html` | Zkušební hra (mana jako kapsle, Bojiště a Země, ruka jako vějíř dole, tlačítka tahu) |

Karty v návrhu jsou barevné zástupné obdélníky s vymyšlenými jmény; v aplikaci jsou to obrázky ze Scryfallu (`CardImage`).

## Společná pravidla pro všechny obrazovky (10. 12. 2026)

- **Jeden titulek.** Velký titulek v Cinzel uvnitř obsahu, pod ním nejvýš jeden lore řádek v Cormorant kurzívě. V navigační liště nahoře už se stejný název neopakuje (jen tlačítka Zpět / Zavřít / akce).
- **Nadpisy sekcí** jako Ornament (malé verzálky, zlatá linka do stran), ne šedý systémový text.
- **Všechny seznamy** ve zlacených panelech (`#1D1610 → #130E0A`, okraj zlata 32 %), řádky oddělené zlatou linkou 12–14 %.
- **Jedno hlavní tlačítko na obrazovku** ve zlatém přechodu, ostatní tmavé se zlatým okrajem.
- **Přepínače období a zobrazení** jako zlatá segmentová kapsle (vybraný segment ve zlatém přechodu).
- **Čísla** (hodnota, životy, počty v dlaždicích) v Cinzel.
