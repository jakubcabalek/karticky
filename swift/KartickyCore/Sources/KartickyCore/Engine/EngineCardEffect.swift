import Foundation

// Co kouzlo nebo schopnost udělá: jednotlivé efekty a jejich cíle.

enum DamageTarget: Hashable, Sendable {
    case any
    case creature(PermFilter)
    case player
}

enum CounterTarget: Hashable, Sendable {
    case own
    case target
    case team
    /// Jen bytosti daného typu („each Wraith you control“).
    case tribe(String)
}

/// Komu dá bonus schopnost s plnou partou na začátku boje.
enum PartyCombatBonus: Hashable, Sendable {
    case targetCreature
    case team
}

/// Jeden efekt kouzla nebo schopnosti.
enum Effect: Hashable, Sendable {
    case draw(Amount)
    case eachPlayerDraws(Amount)
    /// „You and target opponent each draw three cards“ (Secret Rendezvous): jeden soupeř lízne taky.
    case opponentDraws(Amount)
    case discardSelf(Int)
    case opponentsDiscard(Int)
    case loseLifeOpponents(Amount)
    case loseLifeTarget(Amount)
    case gainLife(Amount)
    case loseLifeSelf(Int)
    case damage(Amount, DamageTarget)
    case damageOpponents(Amount)
    case damageAllCreatures(Amount, PermFilter, oneSided: Bool)
    case destroy(PermFilter, exile: Bool, count: Int)
    case destroyAll(PermFilter, exile: Bool, oneSided: Bool)
    /// „Choose odd or even. Exile each creature with mana value of the chosen quality.“
    case exileByParity
    case bounce(PermFilter)
    case bounceAll(PermFilter, oneSided: Bool)
    case weaken(Amount)
    case weakenAll(Amount, oneSided: Bool)
    /// Tvoje bytost udělí zranění rovné své síle cílové bytosti (`fight`: a dostane zpět).
    case bite(fight: Bool)
    case edict(Int)
    case steal(PermFilter)
    case tokens(Amount, power: Int, toughness: Int, keywords: Abilities, subtype: String)
    /// „Sacrifice them at the beginning of the next end step“: žetony z předchozího `.tokens` jsou jen do konce tahu.
    case sacrificeNewTokensAtEnd
    case treasure(Amount)
    case rampLand(count: Int, tapped: Bool)
    case landToHand(Int)
    case landFromHand(Int)
    /// Najdi kartu v knihovně (prázdné typy = jakoukoli) do ruky nebo na bojiště.
    case tutor(CardTypes, toBattlefield: Bool)
    case pump(power: Amount, toughness: Amount, keywords: Abilities)
    /// „~ gets +X/+0 until end of turn“: bonus pro kartu, které schopnost patří.
    case pumpSelf(power: Amount, toughness: Amount, keywords: Abilities)
    /// „Regenerate ~“ (CR 701.19a): štít, který do konce kola nahradí příští zničení (odstraní zranění, tapne, vyřadí z boje).
    case regenerateSelf
    /// „When ~ dies, put it on the bottom of its owner's library“ (Murderous Rider).
    case tuckSelf
    /// „You may pay {2}. If you do, …“: volitelná platba, po ní efekty.
    indirect case payThen(EngineCost, [Effect])
    /// „Sacrifice ~.“ / „Return ~ to its owner's hand.“ (zdroj efektu).
    case sacrificeSelf, bounceSelf
    case pumpTeam(power: Amount, toughness: Amount, keywords: Abilities)
    /// Cíl Archpriest of Iona je zvolen při spuštění. Bez cíle jde o plošný efekt Nalie.
    case partyCombat(target: Int?, sourceColors: ManaMask)
    case counters(Amount, CounterTarget)
    /// Karta ze hřbitova do ruky nebo na bojiště.
    /// Karta ze hřbitova do ruky nebo na bojiště; `filter` = další omezení (podtyp, „non-…“, „with mana value N or less“).
    case raise(CardTypes, toBattlefield: Bool, anyGraveyard: Bool, filter: PermanentFilter? = nil)
    case massReanimate
    /// Living Death: každý hráč obětuje bytosti a vrátí bytosti ze svého hřbitova.
    case livingDeath
    /// Proliferate: žeton navíc na každý vlastní permanent s +1/+1 nebo věrností a jed navíc každému otrávenému soupeři.
    case proliferate
    /// Mill soupeřů („target player / each opponent mills“).
    case mill(Amount)
    /// „Mill N cards“ (sám sebe) a „each player mills N cards“ (CR 701.17).
    case millSelf(Amount), millEach(Amount)
    case flicker(Flicker)
    /// „Exile target … until ~ leaves the battlefield“: karta se vrátí, až zdroj opustí bojiště (CR 610.3).
    case exileUntilLeaves(PermFilter)
    /// Clue, Food a Blood žetony (CR 111.10b–d): artefakty se schopností, investigate = Clue.
    case artifactToken(Amount, ArtifactToken)
    /// Scry N (CR 701.22) a surveil N (CR 701.25).
    case scry(Int), surveil(Int)
    /// „Exile all graveyards“ / „exile target player's graveyard“.
    case exileGraveyards(all: Bool)
    case extraTurn
    case monarch
    /// Amass: přidá +1/+1 žetony armádě (když žádnou nemá, vznikne žeton 0/0 armády daného typu).
    case amass(Amount, subtype: String)
    /// Prsten tě svádí (The Lord of the Rings): úroveň prstenu +1 a nový nositel prstenu.
    case ringTempts
    /// Odhoď celou ruku a lízni N (`optional`: jen když se to vyplatí).
    case newHand(Amount, optional: Bool)
    /// Wheel (Wheel of Fortune, Magus of the Wheel, Echo of Eons): každý hráč odhodí ruku a lízne N.
    case wheel(Int)
    /// Žeton, který je kopií nejlepší bytosti (`own`: jen tvého permanentu, `nonland`: i nebytostní permanent).
    case copyToken(Int, own: Bool, nonland: Bool)
    /// Goad: N soupeřových bytostí musí do tvého dalšího tahu útočit, a to ne na tebe.
    case goad(Int)
    /// Klepni N soupeřových bytostí (nejsilnější nezklepnuté); `stun`: v dalším odklepnutí se neodklepnou.
    case tapDown(Int, stun: Bool)
    /// Mana navíc do zásoby (Lotus Cobra, Cosmic Crucible): N jednotek libovolné barvy, vydrží do konce fáze.
    case addMana(Amount)
    /// Každý hráč ztratí třetinu životů, zaokrouhleno nahoru (Dire Fleet Ravager).
    case loseThirdOfLife
    /// „Dragons you control get +1/+0 until end of turn“: posílení jen bytostí daného typu.
    case pumpTribe(String, power: Int, toughness: Int)
    /// Populate / „copy of target token you control“: kopie nejlepšího vlastního žetonu bytosti.
    case populate
    /// Karta daného typu z tvého hřbitova navrch knihovny (Mortuary Mire).
    case graveToTop(CardTypes)
    /// Klepni N soupeřových bytostí; neodklepnou se, dokud zdroj zůstane na bojišti (Shipbreaker Kraken).
    case tapLock(Int)
    /// Odklepni své bytosti s žetonem (The Thirteenth Doctor).
    case untapCountered
    /// Bytost daného typu ze tvého hřbitova na bojiště (Sidar Jabari: „target Knight creature card“).
    case raiseTribe(String)
    /// Sundej ze zdroje všechny charge žetony a přidej tolik many libovolné barvy (Coalition Relic).
    case manaFromCounters
    /// Vyhraješ hru (Halo Fountain).
    case winGame
    /// Brotherhood (Struggle for Project Purity): každý soupeř lízne kartu, ty tolik, kolik jich lízli.
    case opponentsDrawYouMatch
    /// Ze soupeřových hřbitovů artefakt nebo bytost, která tam tento tah přišla z knihovny (Captain N'ghathrod).
    case raiseMilled(CardTypes)
    /// Cílová bytost má základní sílu a odolnost N/N do konce tahu (Octavia).
    case setBase(Int)
    /// Odkrývej vršek knihovny do první země, ta jde klepnutá na bojiště, zbytek pod knihovnu (Janice Rand).
    case revealUntilLand
    /// Podmínka spouštěče na konci soupeřova tahu: „if that player controls more creatures / lands than you“ (Keeper of the Accord).
    case ifActiveHasMore(Count, [Effect])
    /// „Search your library for a basic Plains card, put it onto the battlefield (tapped)“: jen základní země s tím podtypem.
    case fetchBasic(String, tapped: Bool)
    /// „Each opponent who lost life this turn sacrifices a creature with the greatest power among creatures they control.“
    case edictLostLifeGreatestPower
    /// Útočníci, kteří právě útočí na soupeře ovladatele, dostanou do konce tahu menace (Frontier Warmonger).
    case menaceToAttackersOfOpponents
    /// „Choose any number of creatures with different powers. Those creatures gain double strike until end of turn“ (Sigarda's Vanguard).
    case doubleStrikeDistinctPowers
    /// „Put a -1/-1 counter on each nonblack creature“ (Midnight Banshee): trvalý žeton, i na vlastní bytosti.
    case minusCounterNonColor(ManaMask)
    /// „Sacrifice it unless you return an untapped Island you control to its owner's hand“ (Coral Atoll, Karoo).
    case bounceLandOrSacrifice(String)
    /// „Until end of turn, ~ becomes a N/N … creature“ (manlandy, keyruny): zdroj je do konce tahu bytost.
    case animate(power: Int, toughness: Int, keywords: Abilities)
    /// „Target creature can't block this turn“: nejsilnější soupeřův blokař.
    case cantBlock
    /// „Gain control of target … until end of turn. Untap it. It gains haste“ (`sacrifice`: na konci tahu se obětuje).
    case threaten(PermFilter, power: Int, keywords: Abilities, sacrifice: Bool)
    /// „Prevent all combat damage that would be dealt this turn“.
    case fog
    /// „Prevent all damage that would be dealt to you this turn“.
    case shieldYou
    /// „Choose a color. White creatures you control gain protection from the chosen color until end of turn“
    /// (Brave the Elements): tvoje bytosti dané barvy (0 = všechny) dostanou ochranu před zvolenou barvou.
    case protectionFromColor(ManaMask)
    /// „Tap enchanted creature“ (aura).
    case tapHost
    /// „When ~ enters, attach it to target creature you control“ (výbava), případně s „that creature gains … until end of turn“.
    case attachSelf(subtype: String?, legendary: Bool, keywords: Abilities)
    /// „Create a token that's a copy of ~“.
    case copySelf
    /// „Look at the top N cards … you may put a [druh] card from among them onto the battlefield“.
    case digOnto(DigOnto)
    /// Mana jako efekt („when ~ enters, add {r}“): do zásoby hráče, propadne s koncem fáze.
    case addColoredMana([ManaMask])
    case holdUntilNextTurn(Hold)
    case untapSelf
    /// Vlkodlak: `toNight` = „if no spells were cast last turn, transform ~“, jinak „if a player cast two or more …“.
    case dayNight(toNight: Bool)
    case bolster(Int)
    case support(Int)
    case returnLand
    case untapTarget(CardTypes, another: Bool)
    /// Karty ze soupeřova hřbitova do exilu (nebo dospod knihovny).
    case graveyardHate(Int, bottom: Bool)
    /// Impulse (CR 601.3, 305.2): vyhosť N vrchních karet knihovny; dokud platí `window`, jde je zahrát jako z ruky
    /// (`spellsOnly`: jen seslat, ne zahrát zemi; `free`: bez placení many).
    case impulse(Amount, ImpulseWindow, spellsOnly: Bool, free: Bool)
    /// Kopie instantu nebo sorcery na zásobníku (CR 707.10): N kopií nejvyššího takového kouzla
    /// (`own`: jen kouzla hráče, který kopíruje). Kopie se neseslala a po vyhodnocení zmizí.
    case copySpell(Int, own: Bool)
    /// Manifest (CR 701.40): vrchní karta knihovny přijde lícem dolů jako 2/2; `dread` (CR 701.62): ze dvou vrchních
    /// se vybere jedna, druhá jde do hřbitova; `cloak` (CR 701.58): navíc ward {2}.
    case manifest(Amount, dread: Bool, cloak: Bool)
    /// Hlasování mezi dvěma možnostmi (CR 701.38): will of the council (vyhraje většina, při shodě `tieWinner`)
    /// nebo council's dilemma (efekt za každý hlas).
    case vote(Vote)
    /// „You get {E}{E}“: hráč dostane N energetických žetonů (CR 107.14, 122.1).
    case energy(Amount)
    /// Pojmenované žetony (CR 122): „put a charge counter on ~“ (`onTarget`: na tvou nejlepší bytost, např. shield).
    /// Žetony schopností (flying, deathtouch …) dávají tu schopnost (CR 122.1b), shield chrání (CR 122.1c).
    case namedCounters(String, Amount, onTarget: Bool)
    /// Council's Judgment: každý hráč hlasuje pro nezemní permanent, který neovládáš; vyhostí se ty s nejvíc hlasy.
    case voteExile
    /// Monstrosity N (CR 701.37): když zdroj ještě není monstrózní, dostane N žetonů +1/+1 a stane se monstrózním
    /// (spustí „when ~ becomes monstrous“, X v něm je N).
    case monstrosity(Amount)
    /// Adapt N (CR 701.46): N žetonů +1/+1 na zdroj, jen když na něm žádné nejsou.
    case adapt(Amount)
    /// Level up (CR 702.87): žeton úrovně na zdroj; od dané úrovně platí jiný pás (síla, odolnost, schopnosti).
    case levelUp
    /// Transform (CR 701.27): permanent se otočí na druhou stranu (nebo zpět).
    case transform
    /// Prepare (CR 723.3a): zdroj se stane připraveným; jeho hráč smí seslat kopii prepare kouzla (druhé strany).
    case prepare
    /// Explore (CR 701.44): odhal vrchní kartu; země do ruky, jinak žeton +1/+1 a kartu nech nahoře nebo do hřbitova.
    /// `onTarget`: tvá nejlepší bytost, jinak zdroj.
    case explore(onTarget: Bool)
    /// Connive N (CR 701.50): lízni N, odhoď N, za každou odhozenou nezemi žeton +1/+1.
    case connive(Amount, onTarget: Bool)
    /// Discover N (CR 701.57): vyhosť shora až po nezemi s manovou hodnotou ≤ N, sešli ji zdarma (nebo do ruky),
    /// zbytek dospod knihovny.
    case discover(Int)
    /// Hideaway N (CR 702.75a): při příchodu prohlédni N vrchních karet, jednu vyhosť lícem dolů (zůstane spojená
    /// s tímto permanentem), zbytek dospod knihovny v náhodném pořadí.
    case hideaway(Int)
    /// „If …, [efekty]“ a slova schopností (metalcraft, ferocious, spell mastery …): efekty jen, když podmínka platí
    /// při vyhodnocení (CR 608.2c).
    case conditional(ActivationLimit, [Effect])
    /// „You may play the exiled card without paying its mana cost“ (CR 702.75, 607.2a): zahraje kartu,
    /// kterou tenhle permanent vyhostil přes hideaway (kouzlo zdarma, zemi jen s volným zahráním země).
    case playHidden
    /// Hod kostkou s tabulkou výsledků (CR 706.2): efekt řádku, do kterého padne výsledek.
    case dice(sides: Int, rows: [DiceRow])
    /// Emblém (CR 114): objekt v zóně velitele se schopnostmi z textu v uvozovkách (`opponents`: dostane ho každý soupeř).
    case emblem(String, opponents: Bool)

    /// Efekt míří na soupeře nebo jeho věci (pro rozhodování, kdy kouzlo seslat).
    var isRemoval: Bool {
        switch self {
        case .destroy, .bounce, .weaken, .bite, .edict, .steal, .exileUntilLeaves: true
        case .damage(_, let target): target != .player
        default: false
        }
    }

    var isWipe: Bool {
        switch self {
        case .destroyAll, .damageAllCreatures, .weakenAll, .bounceAll: true
        default: false
        }
    }
}
