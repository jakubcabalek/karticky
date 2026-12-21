# Srovnání enginu s Forge (21. 12. 2026)

Nástroj: `tools/forge-bench` (README tam). Forge 2.0.16 běžel jen lokálně na Macu jako program; nic z něj v repu není.

## Jak se měřilo

- **Balíčky:** 31 balíčků na 60 karet, se kterými počítají naše souboje 1 na 1 (`DuelDecks.json`: Challenger Decky
  a Modern Event Deck z MTGJSON). Forge zná všechny jejich karty.
- **Kartičky:** každý pár 400 her (main `010e7df`, pak s opravou z tohoto PR).
- **Forge:** AI proti AI (výchozí profil, bez Monte Carlo), každý pár 40 her, semínko 20261220.
  Zatím dohráno 12 balíčků (66 párů, 2 640 her); zbylých 19 balíčků se dopočítává.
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

## Poznámka k testům

`swift test` v `KartickyCore` občas spadne signálem 10 v `simulationIsStableAndSane` (CommanderBracketTests).
Padá stejně i na main bez této změny, když se test pustí samostatně; nesouvisí s opravou.
