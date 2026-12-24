# Skripty karet pro engine

Engine čte Oracle text obecnou gramatikou (`swift/KartickyCore/Sources/KartickyCore/Engine/`: efekty `EngineParse.swift`, vzory
`EngineParsePatterns.swift`, cíle `EngineParseFilters.swift`, odstavce karty `EngineCardParagraphs*.swift`, spouštěče
a posílení `EngineCardAbilities.swift`, cena a podmínky aktivace `EngineParseActivation.swift`).
Věty, které nepřečte, se dají přepsat ručně v `swift/KartickyCore/Sources/KartickyCore/Resources/CardScripts/*.json`.

## Formát

```json
{
  "Jméno karty": {
    "věta přesně jak ji engine vypíše v EngineCard.unread": ["řádek 1, který engine přečte", "řádek 2"]
  }
}
```

- Klíč věty: malá písmena, jméno karty nahrazené „~“, bez připomínek v závorkách, „enters the battlefield“ → „enters“.
  Nejjednodušší je vzít ho z `docs/karty-fronta.tsv` (sloupec `veta`).
- Řádky jsou věty v angličtině ve tvaru, který gramatika umí (např. `whenever a creature you control dies, draw a card.`,
  `{2}, sacrifice another creature: draw two cards.`). Když gramatika akci nezná, doplň ji v `EngineParse.swift` /
  `EngineEffects.swift` (nové primitivum) a napiš na ni test.
- Jen přesné definice, žádné přibližnosti (Jakub, 11. 12. 2026). Když engine akci nemá, doplň ji do enginu s testem.
- Prázdný seznam `[]` jen u věty, která na hru opravdu nemá vliv.
- Význam karty rozhoduj z Oracle textu a `docs/pravidla/` (jsi judge). Když máš podezření, že výklad může být špatně, zeptej se Jakuba.

## Kdo píše který soubor

Každé vlákno / dávka má vlastní soubor, aby se změny nepřepisovaly:

- `000-example.json` – prázdná ukázka
- `001-top100.json` – karty 1–100 z fronty
- `101-250.json`, `251-400.json` – další dávky

## Fronta

`docs/karty-fronta.tsv`: karty z tréninkové fronty (větev `pilot-training`, `issues.json`), které engine pořád nečte,
seřazené podle počtu výskytů v partiích. Sloupce: pořadí karty, výskyty, karta, věta.

## Kontrola

`swift test --filter CardScript` ověří, že každý soubor je platný JSON, každá věta v kartě opravdu je
a po přepsání se přečte. `preconCoverageDoesNotDrop` hlídá celkové pokrytí; po dávce zvedni jeho mez.

## Tvary, které gramatika umí navíc (dávka 101–250)

- Mana ve spouštěči: `landfall — whenever a land you control enters, add one mana of any color.`,
  `at the beginning of your upkeep, add four mana in any combination of colors.` (jde do zásoby a vydrží do konce fáze).
- Propůjčená mana: `[other ][each ][typ ]creatures you control [with a counter on it ]have [schopnosti and ]"{t}: add {g}."`
  (také `one mana of any color`), např. `sliver creatures you control have "{t}: add one mana of any color."`.
