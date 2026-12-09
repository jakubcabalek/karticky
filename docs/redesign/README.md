# Návrh „Kartičky – redesign“ (9. 12. 2026)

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

Karty v návrhu jsou barevné zástupné obdélníky s vymyšlenými jmény; v aplikaci jsou to obrázky ze Scryfallu (`CardImage`).
