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

## Kopie kouzel (CR 707.10, storm CR 702.40)

Kopie má stejné efekty i X, ovládá ji ten, kdo kopíruje, neseslala se (nespouští „whenever you cast“, nepočítá se do stormu)
a po vyhodnocení zmizí. Kopíruje se nejvyšší instant nebo sorcery na zásobníku. AI sešle kopírovací instant z ruky
jako odpověď na vlastní kouzlo, když za to stojí; v hlavní fázi s prázdným zásobníkem ho nehraje.

| Věta | Efekt |
| --- | --- |
| `copy target instant or sorcery spell.` | `.copySpell(1, own: true)` |
| `copy target instant or sorcery spell an opponent controls twice.` | `.copySpell(2, own: false)` |
| `whenever you cast an instant or sorcery spell, copy that spell.` | spouštěč při seslání s kopií |
| klíčové slovo `Storm` | kopie za každé kouzlo seslané v tahu před ním (všemi hráči) |

## Lícem dolů (CR 708, morph 702.37, disguise 702.168, manifest 701.40, cloak 701.58, manifest dread 701.62)

Permanent lícem dolů je bezejmenná bezbarvá bytost 2/2 bez schopností (`faceDown`, skutečná karta v `printed`),
disguise a cloak navíc s ward {2}. Otočení lícem nahoru je zvláštní akce bez zásobníku; je to stále tentýž permanent
(žádné „enters“), spustí „when ~ is turned face up“, megamorph přidá +1/+1 žeton. Manifestovaná karta jde otočit za
svou manovou cenu, jen když je to bytost (nebo za morph). Když opustí bojiště, jde do zóny skutečná karta.
AI sešle kartu s morph lícem dolů za {3}, když na ni samotnou nemá, a před bojem otočí, na co má manu.

| Věta | Efekt |
| --- | --- |
| `morph {2}{w}{w}` / `megamorph {1}{g}` / `disguise {g}` | `morph`, `megamorph`, `disguise` |
| `when ~ is turned face up, destroy target artifact.` | spouštěč `.turnedFaceUp` |
| `manifest the top card of your library.` | `.manifest(1)` |
| `manifest dread twice.` | `.manifest(2, dread: true)` |
| `cloak the top card of your library.` | `.manifest(1, cloak: true)` |

## Hlasování (CR 701.38)

Každý živý hráč má jeden hlas (a jeden navíc za každý svůj permanent „while voting, you may vote an additional time“).
Kdo hlasování vyhlásil, hlasuje pro možnost, která je pro něj lepší, soupeři pro tu horší. Will of the council: vyhraje
většina, při shodě možnost s „or the vote is tied“. Council's dilemma: efekt za každý hlas. Council's Judgment: každý
hlasuje pro nejnebezpečnější nezemní permanent, který vyhlašující neovládá (soupeř raději cizí než svůj); vyhostí se
všechny s nejvíc hlasy, hexproof ani ward nepomůžou (hlasování necílí). Tajné hlasování (secret council) engine nehraje.

| Věta | Efekt |
| --- | --- |
| `each player votes for time or knowledge. if time gets more votes, take an extra turn after this one. if knowledge gets more votes or the vote is tied, draw three cards.` | `.vote` (will of the council) |
| `each player votes for evidence or bribery. for each evidence vote, investigate. for each bribery vote, create a treasure token.` | `.vote` (dilemma) |
| `each player votes for a nonland permanent you don't control. exile each permanent with the most votes or tied for most votes.` | `.voteExile` |
| `while voting, you may vote an additional time.` | `extraVote` |

## Barvy kouzel a pořadí v tahu u „whenever you cast“ (CR 105.2, 202.2)

Barva karty se bere z manové ceny (hybrid má obě barvy, karta lícem dolů je bezbarvá).

| Věta | Filtr |
| --- | --- |
| `whenever you cast a white spell, …` | `castColors` |
| `whenever you cast a multicolored spell, …` / `a colorless spell` | `castMulticolored` / `castColorless` |
| `whenever you cast a dog spell, …` | `castSubtypes` |
| `whenever you cast your first instant or sorcery spell each turn, …` | `castNth = 1` (počítají se jen kouzla, na která filtr sedí) |

## Energie (CR 107.14)

Hráč má energetické žetony (`energy`). `you get {e}{e}` nebo `you get six {e}` → `.energy(N)`; v nákladu aktivace
`pay {e}{e}` nebo `pay eight {e}` → `ExtraCost.payEnergy(N)` (bez energie se schopnost nedá aktivovat).

## Pojmenované žetony (CR 122)

Permanent má kromě +1/+1 a věrnosti slovník `named` (charge, quest, page, time, shield …). Žetony schopností
(flying, deathtouch, lifelink …) dávají schopnost (CR 122.1b). Shield (CR 122.1c): místo zranění nebo zničení se
sundá jeden shield žeton. Proliferate přidá po jednom od každého druhu.

| Věta | Efekt |
| --- | --- |
| `~ enters with a page counter on it.` | `enterNamed` |
| `put a quest counter on ~.` | `.namedCounters("quest", 1, onTarget: false)` |
| `put a shield counter on target creature.` | `.namedCounters("shield", 1, onTarget: true)` (tvoje nejlepší bytost) |
| `{1}, {t}, remove a page counter from ~: draw a card.` | náklad `.removeNamed("page", 1)` |
| `remove three quest counters from ~ and sacrifice it: draw two cards.` | `.removeNamed` + obětování |
| `~ gets +1/+1 for each time counter on it.` | `namedScaling` |

## Schopnosti ze hřbitova (CR 113.6k)

AI je po kouzlech zkusí v hlavní fázi (unearth a encore jen před bojem), když se vyplatí a je na ně mana.

| Věta | Druh |
| --- | --- |
| `{1}{w}, exile ~ from your graveyard: return target … to your hand.` | `.exileFor(efekty)` |
| `{2}{g}: return ~ from your graveyard to your hand.` | `.returnSelf` |
| `unearth {1}{r}` | zpět s haste, na konci tahu a místo každého jiného odchodu do exilu (CR 702.84) |
| `embalm {5}{w}` / `eternalize {2}{w}{w}` | žeton kopie (eternalize 4/4) |
| `encore {3}{r}` | žeton kopie s haste za každého soupeře, na konci tahu pryč |
| `scavenge {4}{b}` | +1/+1 žetony podle síly karty na tvou bytost |

## Monstrosity (CR 701.37), adapt (CR 701.46) a channel (CR 207.2c)

Monstrosity přidá žetony jen bytosti, která ještě není monstrózní, a spustí „when ~ becomes monstrous“ s X = N.
Adapt přidá žetony jen bytosti bez +1/+1 žetonů. AI schopnost nepoužije, když by nic neudělala.
Channel je schopnost karty v ruce; AI ji použije po kouzlech, když efekt teď za něco stojí (země až při dostatku zemí).

| Věta | Efekt |
| --- | --- |
| `{5}{w}{w}: monstrosity 3.` | `.monstrosity(3)` (X v nákladu: `.monstrosity(.x)`, „where X is …“: odhad 3) |
| `when ~ becomes monstrous, …` | spouštěč `.becomesMonstrous` |
| `when ~ enters or becomes monstrous, …` | `.etb` i `.becomesMonstrous` |
| `as long as ~ is monstrous, it has hexproof and indestructible.` | `monstrousKeywords` |
| `{2}{g}{u}: adapt 1.` | `.adapt(1)` |
| `channel — {1}{r}, discard ~: it deals 2 damage to any target.` | `channel` (náklad bez „discard ~“) |

## Class (CR 716) a level up (CR 711)

Úrovně jsou samostatné modely téže karty (`classLevels`, `levelBands`). Permanent při změně úrovně dostane model
úrovně, skutečná karta zůstává v `printed` (do hřbitova jde ona). Class: model úrovně N má schopnosti všech úrovní
do N, „when this Class becomes level N“ se spustí jen při dosažení N. Level up: pásy se nesčítají, platí nejvyšší
dosažený. AI zvedá Class po kouzlech, když zbývá mana, a level up, když je další pás nejvýš tři úrovně daleko.

| Věta | Efekt |
| --- | --- |
| `{2}{u}: level 2` | začátek úrovně 2 s nákladem |
| `when ~ becomes level 2, draw two cards.` | `levelTriggers[2]` |
| `level up {1}{g}` | aktivovaná `.levelUp` (žeton „level“) |
| `level 2-5` / `level 6+` a pod tím `1/1` | pás od úrovně 2 / 6 se sílou a odolností |

## Vícestranné karty: transform (CR 701.27, 712) a modální oboustranné karty (CR 712.12)

Druhá strana přichází z dat: u preconů pole `b` a druh karty `y` z `scripts/opponent-decks.mjs` (loader je dá do
`back` a `layout`), engine z ní postaví `EngineCard.back`. Bytost na druhé straně bez síly a odolnosti v datech
engine nepostaví. Otočený permanent má model druhé strany, karta zůstává v `printed`.

| Věta | Efekt |
| --- | --- |
| `{5}{g}{g}: transform ~.` | `.transform` (AI jen na silnější stranu, zpátky ne) |
| `exile ~, then return her to the battlefield transformed under her owner's control.` | `.transform` (zjednodušeně, CR 712.14a) |
| `{b}: transform ~. activate only if …` | engine nečte (podmínku neumí ověřit) |
| modal_dfc se zemí vzadu | AI zahraje zadní stranu jako zemi, když nemá jinou a přední strana je daleko |

## Adventure (CR 715)

Karta s `layout` adventure a druhou polovinou (instant nebo sorcery) jde seslat jako adventure: kouzlo má jen
vlastnosti druhé poloviny (cena, efekty, spouštěče seslání). Po vyhodnocení jde karta do exilu s povolením seslat
bytost (`playable`, okno `whileExiled`), při zrušení kouzla do hřbitova. AI dává adventure malý bonus, protože
karta zůstane k seslání.

## Prepare (CR 723)

Karta s `layout` prepare má prepare kouzlo jako druhou stranu. Připravený permanent (`prepared`) smí jeho hráč
seslat kopii prepare kouzla; seslání ho odpřipraví a kopie po vyhodnocení nikam nejde (CR 707.10a). Při odchodu
permanentu z bojiště možnost zmizí.

| Věta | Efekt |
| --- | --- |
| `when ~ enters, ~ becomes prepared.` | `.prepare` |
| `at the beginning of your upkeep, if …, ~ becomes prepared.` | engine nečte (podmínku „if“ u spouštěčů neověřuje) |

## Mutate (CR 702.140, 725)

Bytost seslaná za mutate cenu se sloučí s tvou ne-lidskou bytostí: nahoru jde silnější (síla, odolnost, typ),
sloučený permanent má schopnosti všech karet, zůstává tentýž objekt (může útočit, pokud mohl) a nespouští ETB.
Při odchodu jdou všechny jeho karty do téže zóny.

| Věta | Efekt |
| --- | --- |
| `mutate {u}` | `mutate` (cena) |
| `whenever ~ mutates, draw a card.` | spouštěč `.mutates` |

## Emblémy (CR 114)

Emblém je objekt hráče (u engine permanent bez typů s `emblem`), na který nejde cílit, zničit ho ani ho odstranit;
působí jen jeho schopnosti. Text v uvozovkách se čte jako samostatná karta a emblém se přečte, jen když engine
rozumí všem jeho větám.

| Věta | Efekt |
| --- | --- |
| `you get an emblem with "creatures you control get +2/+2 and have flying."` | `.emblem(text, opponents: false)` |
| `each opponent gets an emblem with "…"` / `target opponent gets …` | `.emblem(text, opponents: true)` |

## Hod kostkou s tabulkou výsledků (CR 706.2)

Odstavec končící „roll a dN.“ a pod ním řádky „1—9 | …“ jsou jeden efekt: engine hodí kostkou a provede řádek,
do kterého výsledek padne. AI počítá s průměrem řádků vážených rozsahem. Aktivované „{t}: roll a d20.“ a hody
s pravidly navíc („roll two d20 and ignore the lower roll“) engine zatím nečte.

| Věta | Efekt |
| --- | --- |
| `whenever ~ attacks, roll a d20.` + `1—9 | …` `10—19 | …` `20 | …` | `.dice(sides: 20, rows:)` ve spouštěči |

## Podmínky aktivace (CR 602.5b)

„Activate only as a sorcery“, „only once each turn“ a „during your turn“ engine splní vždy (AI aktivuje jen ve své
hlavní fázi a každý permanent jednou za tah). Ověřuje „activate only if you control N or more …“ (i „a/an …“
a „no …“) a „creatures you control have total power N or greater“. Schopnost s jinou podmínkou engine nečte.

## Explore, connive, discover (CR 701.44, 701.50, 701.57)

| Věta | Efekt |
| --- | --- |
| `when ~ enters, it explores.` / `target creature you control explores.` | `.explore` (země do ruky, jinak +1/+1; nezemi AI nechá nahoře, jen když ji brzy sešle) |
| `target creature you control connives.` / `~ connives 2.` | `.connive` (lízni, odhoď, +1/+1 za odhozenou nezemi) |
| `discover 3.` | `.discover(3)` (kouzlo zdarma, zbytek dospod v náhodném pořadí) |

## Kicker (CR 702.33)

`kicker {cost}` je dodatečná cena. „If ~ was kicked, …“ (bez „instead“) přidá u kouzla efekt, u permanentu se provede
při příchodu; „when ~ enters, if it was kicked, …“ jde jen s kickerem. AI kickuje, když na to má a kicker něco přidá.
Multikicker a „… instead“ varianty engine nečte (hraje základ).

## Suspend (CR 702.62) a karty bez manové ceny (CR 202.1b)

Karta bez manové ceny (`noManaCost`, např. Ancestral Vision, Living End) se z ruky normálně nesešle. `suspend N—{cost}`:
AI ji za cenu suspendu vyhostí s N časovými žetony (když jinak seslat nejde nebo je daleko nad manou), na začátku
každé své údržby sundá jeden a po posledním ji sešle zdarma; bytost má haste.

## Oddanost (CR 700.5)

`devotion(seat, to:)` počítá barevné symboly v manových cenách permanentů hráče (hybridní jednou). Bohové z Therosu:
„as long as your devotion to white is less than five, ~ isn't a creature“ (`devotionCreature`) – při přepočtu statik
je permanent bytostí, jen když má hráč dost oddanosti.

## Hideaway (CR 702.75) a zkrácená jména legend (CR 201.5c)

Hideaway N je spouštěč při příchodu: z N vrchních karet se lícem dolů vyhostí nejdražší kouzlo, kterému engine rozumí
(jinak první karta), zbytek jde dospod knihovny. Karta zůstane spojená s permanentem (`Permanent.hidden`). Aktivovaná
schopnost „you may play the exiled card without paying its mana cost if …“ ji zahraje: kouzlo zdarma, zemi jen s volným
zahráním země. Podmínka je součást efektu, AI schopnost použije, jen když platí. Hráč si v tahu pamatuje utržené
zranění (`damagedThisTurn`) a počet útočníků (`attackedWithThisTurn`).

| Věta | Efekt |
| --- | --- |
| `hideaway 4` | spouštěč `.etb` → `.hideaway(4)` |
| `{g}, {t}: you may play the exiled card without paying its mana cost if creatures you control have total power 10 or greater.` | `.playHidden`, podmínka `.totalPower(10)` |
| `… if you attacked with three or more creatures this turn.` | `.attackedWith(3)` |
| `… if an opponent was dealt 7 or more damage this turn.` | `.opponentDealtDamage(7)` |

Legenda se v textu může jmenovat zkráceně: „Daxos“ za „Daxos of Meletis“, „Kefnet“ za „Kefnet the Mindful“. Engine u
legendárních karet nahradí „~“ i část jména před „ the “ nebo „ of “ (jen celé slovo, aspoň 4 znaky).

## Obecná podmínka (CR 602.5b, 207.2c, 608.2c)

Jedna podmínka (`ActivationLimit`, čte ji `activationCondition`) platí pro „activate only if …“, pro „as long as …“
u statických schopností (`Anthem.general`) a pro „if …, [efekt]“ u kouzel a spouštěčů, i se slovem schopnosti
před ní (metalcraft, ferocious, spell mastery …). Efekt `.conditional` podmínku ověří až při vyhodnocení.

| Podmínka | Případ |
| --- | --- |
| `you control N or more …` / `an opponent controls N or more …` | `.controls` / `.opponentControls` |
| `an opponent controls more lands than you` | `.opponentMoreLands` |
| `there are N or more [creature / instant and/or sorcery] cards in your graveyard` | `.graveyardCards` |
| `an opponent has N or more cards in their graveyard` | `.graveyardCards(opponent: true)` |
| `there are N or more card types among cards in your graveyard` | `.graveyardCardTypes` |
| `you have N or more life` / `at least N life more than your starting life total` / `an opponent has N or less life` | `.lifeAtLeast` / `.lifeAboveStart` / `.opponentLifeAtMost` |
| `you have no cards in hand`, `you've cast N or more spells this turn`, `you created a token this turn` | `.emptyHand`, `.spellsCast`, `.createdToken` |
| `you attacked this turn`, `you control your commander`, `you're the monarch`, `… lands with the same name` | `.attackedWith(1)`, `.controlsCommander`, `.monarch`, `.sameNameLands` |

## Spouštěče kroků, cyklování a odchodu z bojiště (CR 603, 502–507, 702.29)

Spouštěče na začátku kroku dřív padaly do udržovací fáze, teď mají vlastní událost a engine je spustí ve správném
okamžiku tahu (každá se vyhodnotí před tím, než daný krok pokračuje).

| Věta | Událost |
| --- | --- |
| `at the beginning of your draw step` | `.drawStep` (před líznutím) |
| `at the beginning of your precombat main phase` / `first main phase` | `.precombatMain` (mana zůstává do konce hlavní fáze) |
| `at the beginning of combat on your turn` | `.beginCombat` (před útoky) |
| `at the beginning of your postcombat main phase` / `second main phase` | `.postcombatMain` |
| `whenever you cycle a card` / `another card` | `.cycle`; `whenever you cycle or discard …` je `.discard` |
| `when you cycle ~` | `cycleEffects` |
| `when ~ leaves the battlefield` | `leavesEffects` |
| `whenever [filtr] leaves the battlefield` | `Watch` s událostí `.leaves` |

Odchod z bojiště, jehož efekt závisí na stavu odcházejícího objektu („if it was attacking“, „otherwise“), engine
nečte, protože ten stav efektu nepředává.

## Nahrazovací a předcházecí efekty (CR 614–616)

Engine ptá všech permanentů na bojišti při každé události, kterou nahrazení mění (`EngineReplacement.swift`,
čte `EngineParseReplacement.swift`). U zranění platí pořadí předejít → zmenšit → zdvojit → přičíst, tedy pořadí,
které by zvolil zraněný hráč (CR 616.1).

| Věta | Model |
| --- | --- |
| `if a [red] source [you control / an opponent controls] would deal damage to …, it deals double that damage … instead` | `DamageReplacement(.double)` |
| `… it deals that much damage plus N instead` (Torbran) | `.plus(N)` |
| `…, prevent N of that damage` / `prevent half that damage, rounded up` | `.reduce(N)` / `.halve` |
| `prevent all [combat / noncombat] damage that would be dealt to ~ / to [filtr] you control` (i „to and dealt by ~“) | `.prevent` |
| `prevent all damage that would be dealt to you this turn` | efekt `.shieldYou` (do konce tahu) |
| `each [other] [filtr] you control [of the chosen type] enters with an additional +1/+1 / loyalty counter` | `EnterBonus` |
| `creatures enter tapped` | `enterTapped` |
| `if a [filtr] [you control / an opponent controls] would die, exile it instead` (i „instead exile that card and …“) | `DeathReplacement` |

Zranění nese zdroj (`DamageFrom`: ovladatel, permanent, barvy, bojové), takže efekty rozliší „source you control“,
„creature you control“ i „red source“. Lifelink a velitelské zranění počítají se zraněním po nahrazení.

## Únikové schopnosti, wither a statická ochrana (CR 702.13–702.36, 702.80)

Dřív je gramatika brala jako „méně důležitá“ klíčová slova: karta byla plně přečtená, ale boj je ignoroval.

| Schopnost | V boji |
| --- | --- |
| fear / intimidate | blokovat smí jen artefaktová nebo černá bytost / artefaktová nebo sdílející barvu |
| skulk | neblokuje bytost s větší silou |
| shadow | blokuje a je blokována jen bytostmi se shadow |
| horsemanship | blokovat smí jen bytost s horsemanship |
| islandwalk, swampwalk … | neblokovatelná, když obránce ovládá zemi toho typu (`landwalk`) |
| protection from [barva] (i „from X and from Y“) | `protectionColors`: nelze blokovat ani zranit zdrojem té barvy, vydrží konec tahu |
| wither (a infect proti bytostem) | zranění bytosti jako -1/-1 žetony |

## Útok na planeswalkery (CR 506.3, 120.3c, 702.19c)

`attack(seat, [(id, defender)], planeswalkers: [útočník: id planeswalkera])`. `attacking` zůstává sedadlo obránce
(kvůli blokům), cíl je v `Permanent.attackingPermanent`. Bojové i nebojové zranění planeswalkerovi ubírá věrnost.
Trample přebytek nad zbývající věrností jde jeho ovladateli. Když planeswalker zmizí, útočník bez trample nezraní nikoho.

## Statické bonusy pro cizí a všechny bytosti (CR 613.1f, 613.4c)

`Anthem.scope`: `.yours` (výchozí), `.opponents` („creatures your opponents control / you don't control“), `.all`
(„all creatures“, „non-Elf creatures“, „all Sliver creatures“). `Anthem.removesKeywords` + `Permanent.lostKeywords`:
„creatures your opponents control lose flying [and can't have or gain flying]“ (odebrání vyhrává nad přidáním).
Čte `readScopedAnthem`, jen když engine zná všechny vyjmenované schopnosti.

Oživené země: „with all creature types“ (Mutavault, Faceless Haven) a „… until end of turn and can't be blocked this turn“
(keyruny) se teď čtou; typy bytostí u oživené země engine nesleduje.

## Opravy ze srovnání s Forge (docs/forge-srovnani.md)

- Embercleave: „costs {1} less for each attacking creature you control“ je `SelfReduction.counted(.attackingCreatures)`, mimo boj bez slevy.
- Spouštěč seslání s podmínkou „if ~ has fewer than N +1/+1 counters on it“ (CR 603.4): `castCounterCap` (Runaway Steam-Kin max 4/4).
- „Whenever you cast a … spell that has an Adventure“: `castAdventure`. Jiné „spell that …“ filtry (targets, convoke) se zatím nečtou, dřív se mylně spouštěly na každé kouzlo.
- Dočasné žetony „… they gain haste. Sacrifice them at the beginning of the next end step“: `.sacrificeNewTokensAtEnd`, `Permanent.sacrificeAtEndStep`.
- Podmínka „you control a 1/1 creature“: `PermanentFilter.exactPower/exactToughness` (Lovestruck Beast).

## Omezení útoku a bloku (CR 508.1c, 509.1b)

`EngineCombatRules.swift`: `CombatRule` na kartě, aktivní jen s `EngineGame.combatRuleHosts` (rychlá cesta v horké smyčce).
- `.cantBlock`: „creatures with power less than ~'s power can't block creatures you control“ (Champion of Lambholt),
  „creatures your opponents control without flying or reach can't block creatures with power 2 or less“ (Sidar Kondo),
  „creatures you control with power or toughness 1 or less can't be blocked“ (Tetsuko). Kontroluje `canBlock`.
- `.cantAttackController`: „creatures with flying can't attack you …“ (Sandwurm Convergence). `applyAttackRules` pošle útočníka na jiného soupeře.
- `.maxAttackers` / `.maxBlockers`: Silent Arbiter.
- `.opponentsMustAttack`: Angler Turtle, Fumiko.
- „~ can't attack or block unless …“ (Kefnet, Hazoret, Bast): `blockUnlessToo` + `Permanent.blockLocked`; podmínka `cardsInHand`.
- Daň za útok i „… or planeswalkers you control … for each of those creatures“ (Baird, Norn's Annex; {W/P} jako {1}).
- „Equipped creature can't be blocked and has shroud“ (Whispersilk Cloak).

## Bojová klíčová slova (CR 702.91, 702.104, 702.116, 702.121, 702.130, 702.134, 702.149)

`EngineCombatKeywords.swift`: `EngineCard.combatKeywords` (čte se z každého odstavce v `read`). Hraje se přímo v `attack`:
battle cry (+1/+0 ostatním útočníkům), melee (+1/+1 za napadeného soupeře), dethrone, training, mentor (+1/+1 žeton),
myriad (kopie útočí na ostatní soupeře, `Permanent.exileAtEndOfCombat`), afflict N (po blocích obránce ztratí N životů).

## Hraní v reakci: držené odstranění (CR 116.3, 506.4)

`EngineInstantSpeed.swift`: instant s jediným režimem, který ničí, zraňuje jen bytost nebo vrací bytost (bez X; zranění „any target“ se nedrží, burn ho posílá do hráče), se ve vlastním tahu
nesesílá (`plan`) a `reserve` mu nechá manu. Obránce ho zahraje po vyhlášení útoku na útočníka (`respondToAttack`,
`removalFocus` omezí cíle na bytosti útočící na něj), jinak na konci soupeřova tahu (`respondAtEndOfTurn` v `endTurn`).
Kalkulačka boje se zadanými bloky (`scriptedBlocks`) odpovědi nehraje.

Bojové triky: instant s jedinou pumpou s pevnými čísly (`trickStats`) se drží do boje. Po blocích ho útočník a pak obránci
zahrají na bytost, která tím souboj přežije nebo protivníka zabije (`castCombatTricks`, cíl přes `pumpFocus`),
případně na nezablokovaného útočníka, když tím dorazí obránce.

Bytosti s flash (`heldFlash`) se ve vlastním tahu nesesílají: obránce je zahraje před blokováním, jinak přijdou na konci soupeřova tahu.

## Další karty ze srovnání s Forge

- „With no counters on it“: `PermFilter.noCounters` (Heartless Act).
- Extinction Event: `.exileByParity`, AI zvolí paritu, která soupeři vezme nejvíc (`bestParity`).
- Lucky Clover: spouštěč na „Adventure instant or sorcery spell“ (`castAdventure`, strany adventure karet nesou layout), efekt `.copySpell`.
- Cavalcade of Calamity: `CombatKeywords.pingMaxPower/pingDamage`, zranění obránci při útoku slabé bytosti.
- Vozidla (CR 702.122): `EngineCard.crew`, `crewVehicles` před útokem osadí vozidlo bytostmi, které by neútočily
  (nové napřed, pak nejslabší), když je vozidlo silnější než ztracení útočníci. Veteran Motorist (`crewBonus`),
  Depala („each Vehicle … as long as it's a creature“). Crew za věrnost (Heart of Kiran) a blokování vozidlem zatím ne.
- Blokování vozidlem: obránce před blokováním osadí vozidlo (`crewVehicles(forBlock:)`), když je větší než bytosti, které ho osadí.
  Heart of Kiran: crew za věrnost planeswalkera (`crewByLoyalty`, jen když mu zbydou aspoň dvě).
- Arclight Phoenix: `combatReturnSpells`, návrat z hřbitova na začátku boje (`returnCombatPhoenixes`).
- Niv-Mizzet, Parun: `CastWatch.anyPlayer` („whenever a player casts …“).
- Into the Story: `SelfReduction.conditional`. Vantress Gargoyle: „defending player has …“ jako „an opponent has …“.
- Beacon Bolt (počítá jen hřbitov, exil engine nesleduje), Hidden Strings (`.tapDown(2)`), Shatterskull Smashing
  (X zranění jedné bytosti nebo planeswalkerovi, bez dělení a zdvojení).

## Další bojové věty a co engine z boje nepřečetl

- Anthemy jen pro útočníky (Ohran Frostfang, `Anthem.attackingOnly`, přepočet při vyhlášení útoku a na konci boje)
  a pro bezbarvé bytosti (Forsaken Monument, `colorlessOnly`). Lieutenant s bonusem sobě i ostatním (Thunderfoot Baloth).
- Shared Animosity, Duelist's Heritage, Martial Impetus (`applyTeamAttackBonuses`) a Unnatural Growth
  (`applyCombatDoubling` na začátku každého boje).
- Síla podle počtu barev mezi tvými permanenty (Faeburrow Elder, `Count.colorsAmongPermanents`) a podle zemí
  na bojišti i ve hřbitově (Multani, `landsAndLandCardsInGraveyard`). Shalai dává hexproof ostatním bytostem (hráč
  a planeswalkeři se pomíjí), Heroic Intervention je `.pumpTeam` s hexproof a nezničitelností.
- `CombatCalculator.combatGaps`: karty na stole s nepřečtenými větami, které můžou změnit boj (`isCombatSentence`:
  síla a odolnost, bojové schopnosti, omezení, útok a blok, zranění, prevence, žetony). Spočítat boj je má uživateli přiznat.
