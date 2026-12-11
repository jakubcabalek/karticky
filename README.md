# Trénink pilota – fronta oprav

Data z tréninkové appky (tools/pilot-trainer na větvi s kódem). Zapisuje je appka sama po každé opravě.

- `corrections.json` – opravy tahů pilota (původní návrh, důvod, oprava, komentář, balíčky, seed, volby pro přehrání).
- `issues.json` – karty a interakce k dořešení, s odpověďmi (pravidlo k ověření proti Oracle textu, nebo strategie).
- `bugreports.json` – automaticky odehrané partie (autoplay): nepodporované karty, nejistý pilot a podezřelé situace.
- `status.json` – zapisuje Claude: která položka je v kterém PR a jestli je zapracovaná.
