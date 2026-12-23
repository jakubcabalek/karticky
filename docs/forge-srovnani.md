# Srovnání enginu s Forge (21. 12. 2026)

Nástroj: `tools/forge-bench` (README tam). Forge 2.0.16 běžel jen lokálně na Macu jako program; nic z něj v repu není.

## Jak se měřilo

- **Balíčky:** 31 balíčků na 60 karet, se kterými počítají naše souboje 1 na 1 (`DuelDecks.json`: Challenger Decky
  a Modern Event Deck z MTGJSON). Forge zná všechny jejich karty.
- **Kartičky:** každý pár 400 her (main `010e7df`, pak s opravou z tohoto PR).
- **Forge:** AI proti AI (výchozí profil, bez Monte Carlo), každý pár 40 her, semínko 20261220.
  Všech 31 balíčků: 465 párů, 18 600 her (dopočítáno 22. 12., viz „Všech 31 balíčků“ níže).
- Porovnává se podíl výher každého balíčku proti ostatním 11 a průměrný tah výhry (kolikátý vlastní tah).
  „z“ je rozdíl v násobcích směrodatné chyby; |z| ≥ 2,5 bereme jako skutečný rozdíl, ne náhodu.

## Výsledek

Před opravou se pořadí balíčků shodovalo s Forge na 0,71 (Spearman), průměrný rozdíl v jednom páru byl 13 bodů.
Jeden balíček byl úplně mimo: **Azorius Control** vyhrával u nás 22 %, ve Forge 52 %.

Příčina: **Dream Trawler** („Whenever you draw a card, ~ gets +1/+0“) engine četl jako „při líznutí lízni kartu“,
protože hlava spouštěče sama obsahuje „draw a card“. Jakmile Trawler přišel do hry, lízal donekonečna a balíček
prohrál došlou knihovnou (767 z 1 751 proher). Navíc se spouštěč „whenever you draw“ spouštěl při každém líznutí
dvakrát (zdvojený řádek v `EngineGame.draw`). Obojí je opravené v tomto PR (test `drawTriggerDoesNotDrawAgain`).

Po opravě: Azorius Control 53 % (Forge 52 %), proti všem 30 balíčkům 20 % → 51 %. Shoda pořadí 0,73,
průměrný rozdíl v páru 10 bodů, prohry došlou knihovnou u Azoria 767 → 42 (zbylé jsou od mill balíčku Dimir Rogue).

| Balíček | Kartičky | Forge | Rozdíl | z | Tah výhry Kartičky | Tah výhry Forge |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Dimir Rogue (Q05) | 51 % | 64 % | −14 b. | −5,6 | 8,2 | 7,9 |
| Izzet Phoenix (Q08) | 22 % | 32 % | −9 b. | −4,0 | 10,1 | 9,3 |
| Orzhov Auras (Q06) | 42 % | 50 % | −8 b. | −3,3 | 7,6 | 7,8 |
| Azorius Spirits (Q06) | 51 % | 56 % | −6 b. | −2,3 | 7,2 | 6,8 |
| Rakdos Vampires (Q07) | 47 % | 52 % | −4 b. | −1,8 | 7,9 | 7,7 |
| Azorius Control (Q05) | 53 % | 52 % | 0 b. | 0,0 | 13,0 | 11,8 |
| Lotus Field Combo (Q06) | 1 % | 0 % | +1 b. | – | 13,5 | – |
| Mono-Red Burn (Q06) | 63 % | 62 % | +2 b. | +0,7 | 6,8 | 7,3 |
| Hazoret Aggro (Q01) | 56 % | 53 % | +3 b. | +1,2 | 6,9 | 7,3 |
| Mono-Red Aggro (Q05) | 59 % | 49 % | +10 b. | +4,1 | 7,0 | 7,0 |
| Gruul Stompy (Q08) | 81 % | 70 % | +11 b. | +4,9 | 6,8 | 8,0 |
| Mono-Green Stompy (Q05) | 73 % | 60 % | +14 b. | +5,7 | 7,2 | 7,6 |

Tah výhry sedí dobře (do jednoho tahu), takže tempo her engine napodobuje věrně. Rozdíly jsou v tom, kdo vyhrává.

## Zbývající velké rozdíly a pravděpodobné příčiny

1. **Přímočaré bytosti jsou u nás silnější** (Mono-Green Stompy +14, Gruul Stompy +11, Mono-Red Aggro +10).
   Zrcadlový obraz bodů 2–4: soupeři u nás neumí to, čím se proti nim brání (odpovědi v reakci, ochranné triky,
   lepší bloky). Forge má plnou prioritu ve všech krocích, náš tah je zjednodušený a odpovídá hlavně na kouzla.
2. **Dimir Rogue −14** (nejvíc proti Stompy: 30 % vs 65 %). Engine nečte celé 8 karet balíčku, hlavně jeho plán:
   „as long as an opponent has eight or more cards in their graveyard“ (Thieves' Guild Enforcer, Soaring
   Thought-Thief, Blackbloom Rogue, Merfolk Windrobber, Vantress Gargoyle) a vůbec nečte **Heartless Act**
   (hlavní odstranění bytosti). Bez nich je to balíček slabých bytostí.
3. **Orzhov Auras −8** (proti Mono-Green Stompy 80 % vs 48 % pro Stompy). Balíček žije z ochrany v reakci
   (Alseid of Life's Bounty, Selfless Savior, Karametra's Blessing): obětovat / dát ochranu, když soupeř míří
   na očarovanou bytost. U nás to v reakci na boj a na odstranění nehraje, takže Stompy bere dvě karty za jednu.
   Gryff's Boon nečte návrat ze hřbitova.
4. **Izzet Phoenix −9.** Arclight Phoenix (návrat ze hřbitova po třetím instantu/sorcery v tahu) a Thing in the
   Ice čte jen zčásti, takže motor balíčku nefunguje. Azorius Spirits −6: Spell Queller, Rattlechains
   a Mausoleum Wanderer jsou kouzla v reakci (flash, protikouzla), viz bod 1.
5. **Lotus Field Combo** neumí ani jeden engine (u nás 1 %, Forge 0 %). Hidden Strings engine nečte vůbec;
   Forge AI kombinaci taky nehraje. Pro srovnání nepoužitelné.

## Co z toho plyne

- Oprava Dream Trawleru je v tomto PR. Stejná past může být u jiných hlav spouštěčů, které obsahují text efektu;
  oprava teď čte efekty až za čárkou u všech hlav se slovem „draw“.
- Největší systémový rozdíl je **chování v reakci** (instanty, flash, oběť/ochrana v reakci na cíl a v boji).
  To je i bod „Průběh tahu“ v přehledu Forge; doporučuji ho jako další kus práce enginu, ověřený touto arénou.
- Podmínky „as long as an opponent has N or more cards in their graveyard“ a Heartless Act: malá práce v gramatice,
  zvedne Dimir Rogue.


## Všech 31 balíčků (22. 12. 2026, main `08dba8d`)

Kartičky 400 her na pár (186 000 her), Forge 40 her na pár (18 600 her). Podíl výher každého balíčku proti
ostatním 30, seřazeno od balíčků, které jsou u nás nejslabší proti Forge.

| Balíček | Kartičky výhry | Forge výhry | Rozdíl | z | Kartičky tah výhry (průměr) | Forge tah výhry (průměr) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| DimirControl_Q08 | 4% | 26% | -21 b. | -16.8 | 16.9 | 14.7 |
| VehicleRush_Q01 | 35% | 52% | -16 b. | -10.8 | 7.8 | 7.6 |
| ArcaneTempo_Q02 | 32% | 48% | -15 b. | -10.2 | 9.5 | 9.7 |
| OrzhovAuras_Q06 | 39% | 55% | -15 b. | -10.0 | 7.6 | 7.7 |
| AzoriusSpirits_Q06 | 50% | 62% | -13 b. | -8.6 | 7.0 | 6.7 |
| IzzetPhoenix_Q08 | 20% | 32% | -12 b. | -8.7 | 10.1 | 9.2 |
| CounterSurge_Q01 | 40% | 52% | -12 b. | -7.9 | 8.3 | 8.4 |
| AlliedFires_Q04 | 45% | 52% | -8 b. | -5.0 | 11.8 | 11.3 |
| DimirRogue_Q05 | 58% | 65% | -7 b. | -5.1 | 7.6 | 8.1 |
| FlashOfFerocity_Q04 | 35% | 40% | -4 b. | -2.9 | 8.9 | 9.7 |
| DimirControl_Q07 | 42% | 46% | -4 b. | -2.5 | 11.9 | 11.7 |
| AzoriusControl_Q05 | 49% | 52% | -3 b. | -2.3 | 13.8 | 12.5 |
| MonoRedBurn_Q06 | 62% | 65% | -3 b. | -2.2 | 6.7 | 7.3 |
| RakdosVampires_Q07 | 53% | 56% | -3 b. | -1.8 | 7.5 | 7.8 |
| HazoretAggro_Q01 | 54% | 55% | -1 b. | -0.9 | 6.9 | 7.3 |
| DeadlyDiscovery_Q02 | 57% | 58% | -1 b. | -0.9 | 9.3 | 10.2 |
| LightningAggro_Q02 | 61% | 62% | -1 b. | -0.8 | 7.1 | 7.8 |
| GruulStompy_Q07 | 52% | 54% | -1 b. | -0.7 | 8.2 | 8.2 |
| SecondSunControl_Q01 | 37% | 38% | -1 b. | -0.5 | 9.3 | 13.4 |
| LotusFieldCombo_Q06 | 1% | 0% | +1 b. | +11.7 | 14.0 | – |
| MarchOfTheMultitudes_MD1 | 67% | 64% | +3 b. | +2.2 | 7.9 | 8.0 |
| MonoGreenStompy_Q05 | 67% | 62% | +6 b. | +4.0 | 7.2 | 7.8 |
| OrzhovHumans_Q08 | 77% | 71% | +6 b. | +4.5 | 6.5 | 7.2 |
| GruulStompy_Q08 | 76% | 70% | +7 b. | +4.7 | 7.0 | 8.0 |
| UnitedAssault_Q02 | 65% | 58% | +7 b. | +4.9 | 6.4 | 6.8 |
| SongDance_Q03 | 46% | 36% | +10 b. | +7.2 | 7.8 | 7.9 |
| AwakeningEarth_Q03 | 37% | 26% | +11 b. | +8.0 | 9.7 | 9.3 |
| MonoWhiteAggro_Q07 | 73% | 60% | +13 b. | +8.7 | 6.9 | 7.3 |
| MonoRedAggro_Q05 | 69% | 51% | +17 b. | +11.6 | 6.6 | 7.2 |
| FinalAdventure_Q04 | 66% | 47% | +19 b. | +12.5 | 8.2 | 9.3 |
| CavalcadeCharge_Q04 | 73% | 36% | +36 b. | +25.1 | 6.5 | 7.5 |

Spearmanova shoda pořadí balíčků: 0.68. Průměrný rozdíl v páru: 16 b. Remízy (limit 25 tahů): Kartičky 762 ze 186 000, z toho 366 u Dimir Control (Q08); Forge žádné.

Tah výhry pořád sedí do jednoho tahu, kromě Second Sun Control (u nás vyhrává o 4 tahy dřív).
Shoda pořadí je na 31 balíčcích 0,68, průměrný rozdíl v páru 16 bodů. Velké rozdíly mají konkrétní příčiny:

### Chyby enginu, které rozdíly vysvětlují (vidět v záznamech her, `forge-bench probe`)

1. **Cavalcade Charge +36 b.** (u nás 73 %, Forge 36 %), nejvíc mimo ze všech:
   - **Embercleave** se sesílá ve 3. tahu se třemi zeměmi. Sleva „{1} less for each attacking creature you control“
     se zjevně počítá i mimo útok (nebo z bytostí, které neútočí); bez útočníků stojí 6 many.
   - **Runaway Steam-Kin** roste na 7/7 a 8/8. Karta dává +1/+1 jen „if ~ has fewer than three +1/+1 counters on it“,
     takže nejvýš 4/4.
   - **Chandra, Acolyte of Flame**: elementálové z [0] zůstávají na stole napořád a nemají haste. Mají mít haste
     a na začátku dalšího konečného kroku se obětovat. Hromadí se jako blokaři.
   - Torbran, Embercleave a Steam-Kin jsou i v Mono-Red Aggro (+17 b.), takže stejné chyby nafukují i ten.
2. **Final Adventure +19 b.**, přesto 175 proher **došlou knihovnou** (Forge žádná): **Edgewall Innkeeper**
   lízá zřejmě při každém seslání bytosti, ne jen bytosti s Adventure (záznam: knihovna došla v 10. tahu
   s osmi kartami v ruce). **Lovestruck Beast** útočí, i když hráč nemá bytost 1/1 (engine to nečte). Lucky Clover
   nečte vůbec.
3. **Dimir Control (Q08) −21 b.** (4 % vs 26 %), 366 remíz: engine vůbec nečte **Extinction Event** a **Heartless Act**
   (hlavní odstranění), Drown in the Loch a Mystical Dispute jen zčásti, a balíček stojí na protikouzlech
   (Censor, Sinister Sabotage). Hraje se tedy jako hromada karet bez účinku; viz i bod 6.
4. **Vehicle Rush −16 b.:** vozidla a posádka (Heart of Kiran, Depala, Veteran Motorist) a Bomat Courier jen zčásti.
5. **Arcane Tempo −15 b.** a **Izzet Phoenix −12 b.:** Beacon Bolt vůbec, Arclight Phoenix, Niv-Mizzet, Parun
   a The Mirari Conjecture jen zčásti.
6. **Hraní v reakci** (systémové): Orzhov Auras −15, Azorius Spirits −13, Counter Surge −12 a naopak přímočaré
   bytosti nahoru (Mono White Aggro +13, Gruul Stompy +7). Ochranné triky, flash a protikouzla v reakci na boj
   a odstranění engine hraje jen omezeně (zjednodušený tah, odpovědi hlavně na kouzla).
7. **Dimir Rogue −7 b.:** podmínky „as long as an opponent has eight or more cards in their graveyard“ a Heartless Act.
8. **Lotus Field Combo** neumí ani jeden engine (Hidden Strings), pro srovnání nepoužitelný.

Body 1 a 2 jsou chyby v textu karet, ne v AI: po jejich opravě by se měl rozdíl u Cavalcade Charge, Mono-Red Aggro
a Final Adventure výrazně zmenšit. Doporučené pořadí: 1, 2, Heartless Act + Extinction Event (bod 3), pak vozidla
a Izzet karty, nakonec hraní v reakci jako větší kus práce. Po každé opravě stačí znovu pustit
`forge-bench run` (4 minuty) a `compare.py` proti uloženému `~/forge-bench/forge-40.json`; Forge se znovu počítat nemusí.

## Poznámka k testům

`swift test` v `KartickyCore` občas spadne signálem 10 v `simulationIsStableAndSane` (CommanderBracketTests).
Padá stejně i na main bez této změny, když se test pustí samostatně; nesouvisí s opravou.
