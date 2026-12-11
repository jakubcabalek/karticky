# Mechaniky enginu a věty pro skripty karet

Akce, které engine hraje podle pravidel (Comprehensive Rules z 6. 11. 2026), a věty, kterými je jde zapnout
ve skriptech karet (`Resources/CardScripts/*.json`, viz `karty-skripty.md`). Testy: `EngineMechanicsTests.swift`.

## Impulse a kouzla z vršku knihovny (CR 601.3, 305.2)

Vyhoštěné karty leží u hráče v `playable`; AI je hraje jako z ruky (země stojí zahrání země, kouzla se platí,
pokud není „without paying“). Karta, která na konci tahu propadne, má přednost.

| Věta | Efekt |
| --- | --- |
| `exile the top card of your library. you may play that card this turn.` | `.impulse(1, .thisTurn)` |
| `exile the top two cards of your library. until the end of your next turn, you may play those cards.` | `.impulse(2, .nextTurn)` |
| `exile the top card of your library. you may play that card for as long as it remains exiled.` | `.impulse(1, .whileExiled)` |
| `… you may cast those cards this turn.` | jen kouzla, žádné země (`spellsOnly`) |
| `… you may play that card without paying its mana cost.` | zdarma (`free`) |
| `you may cast artifact spells and colorless spells from the top of your library.` | `castFromTop` (typy, podtypy jako `merfolk`, `aura`, `with power 4 or greater`) |
| `you may play lands and cast spells from the top of your library.` | země i všechna kouzla z vršku |
| `you may play lands from the top of your library.` | jen země (už dřív) |
