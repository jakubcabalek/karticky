import Foundation

// Karta, jak jí rozumí herní engine: typy, tělo, schopnosti ze slovníku a efekty vyčtené z textu.
// Spočítá se jednou na kartu (`EngineCard.init`), ve hře se už žádný text nečte.
//
// Engine nezná všech 30 000 karet Magicu. Rozumí běžným větám (lízání, ramp, odstraňování,
// protikouzla, žetony, posílení, návraty ze hřbitova, spouštěče při příchodu, útoku, smrti …)
// a u každé karty říká, jak moc jí rozumí (`EngineSupport`): bytost, které nerozumí, hraje aspoň
// jako tělo se silou a odolností.

/// Typy karty jako bity.
struct CardTypes: OptionSet, Hashable, Sendable {
    let rawValue: UInt16
    static let land = CardTypes(rawValue: 1)
    static let creature = CardTypes(rawValue: 2)
    static let artifact = CardTypes(rawValue: 4)
    static let enchantment = CardTypes(rawValue: 8)
    static let planeswalker = CardTypes(rawValue: 16)
    static let instant = CardTypes(rawValue: 32)
    static let sorcery = CardTypes(rawValue: 64)
    static let battle = CardTypes(rawValue: 128)
    static let kindred = CardTypes(rawValue: 256)

    static let permanents: CardTypes = [.land, .creature, .artifact, .enchantment, .planeswalker, .battle]
    static let nonland: CardTypes = [.creature, .artifact, .enchantment, .planeswalker, .battle]
}

/// Schopnosti ze slovníku, které engine v boji a při zaměřování opravdu používá.
struct Abilities: OptionSet, Hashable, Sendable {
    let rawValue: UInt32
    static let flying = Abilities(rawValue: 1 << 0)
    static let reach = Abilities(rawValue: 1 << 1)
    static let firstStrike = Abilities(rawValue: 1 << 2)
    static let doubleStrike = Abilities(rawValue: 1 << 3)
    static let deathtouch = Abilities(rawValue: 1 << 4)
    static let lifelink = Abilities(rawValue: 1 << 5)
    static let trample = Abilities(rawValue: 1 << 6)
    static let vigilance = Abilities(rawValue: 1 << 7)
    static let haste = Abilities(rawValue: 1 << 8)
    static let menace = Abilities(rawValue: 1 << 9)
    static let defender = Abilities(rawValue: 1 << 10)
    static let indestructible = Abilities(rawValue: 1 << 11)
    static let hexproof = Abilities(rawValue: 1 << 12)
    static let shroud = Abilities(rawValue: 1 << 13)
    static let flash = Abilities(rawValue: 1 << 14)
    static let infect = Abilities(rawValue: 1 << 15)
    static let unblockable = Abilities(rawValue: 1 << 16)
    /// „Creatures with power less than ~'s power can't block it.“
    static let smallCantBlock = Abilities(rawValue: 1 << 17)
    static let prowess = Abilities(rawValue: 1 << 18)
    static let persist = Abilities(rawValue: 1 << 19)
    static let undying = Abilities(rawValue: 1 << 20)
    static let exalted = Abilities(rawValue: 1 << 21)
    /// Únikové schopnosti (CR 702.36 fear, 702.13 intimidate, 702.118 skulk, 702.28 shadow, 702.31 horsemanship).
    static let fear = Abilities(rawValue: 1 << 22)
    static let intimidate = Abilities(rawValue: 1 << 23)
    static let skulk = Abilities(rawValue: 1 << 24)
    static let shadow = Abilities(rawValue: 1 << 25)
    static let horsemanship = Abilities(rawValue: 1 << 26)
    /// Wither (CR 702.80): zranění bytostem jako -1/-1 žetony.
    static let wither = Abilities(rawValue: 1 << 27)

    static let names: [(String, Abilities)] = [
        ("flying", .flying), ("reach", .reach), ("first strike", .firstStrike), ("double strike", .doubleStrike),
        ("deathtouch", .deathtouch), ("lifelink", .lifelink), ("trample", .trample), ("vigilance", .vigilance),
        ("haste", .haste), ("menace", .menace), ("defender", .defender), ("indestructible", .indestructible),
        ("hexproof", .hexproof), ("shroud", .shroud), ("flash", .flash), ("infect", .infect),
        ("prowess", .prowess), ("persist", .persist), ("undying", .undying), ("exalted", .exalted),
        ("fear", .fear), ("intimidate", .intimidate), ("skulk", .skulk), ("shadow", .shadow), ("horsemanship", .horsemanship),
        ("wither", .wither),
    ]

    /// Schopnosti vyjmenované v textu („flying and lifelink“, „trample, haste“).
    static func parse(_ text: String) -> Abilities {
        var result: Abilities = []
        for (name, keyword) in names where text.contains(name) { result.insert(keyword) }
        return result
    }
}

/// Které permanenty efekt zasáhne.
struct PermFilter: Hashable, Sendable {
    var types: CardTypes
    var flyingOnly = false
    var noFlying = false
    var minPower: Int?
    var maxPower: Int?
    var maxValue: Int?
    /// „tapped“, „attacking“, „blocking“: zjednodušeně jen klepnuté.
    var tappedOnly = false
    /// „With no counters on it“ (Heartless Act).
    var noCounters = false
    /// Sudá (0) nebo lichá (1) manová hodnota (Extinction Event).
    var manaValueParity: Int?
    /// Barvy, z nichž permanent musí mít aspoň jednu („target black creature“), a barvy, které mít nesmí („nonblack“).
    var colors: ManaMask = 0
    var excludedColors: ManaMask = 0
    /// Podtypy, které permanent mít nesmí („non-Vampire“, „non-Dragon“).
    var excludedSubtypes: [String] = []
    /// Typy, které permanent mít nesmí („nonartifact creature“).
    var excludedTypes: CardTypes = []
    var nonlegendary = false
    var legendaryOnly = false
    var nontoken = false
    var tokenOnly = false
    var nonbasic = false
    var multicolored = false
    var monocolored = false

    static let creature = PermFilter(types: .creature)
}

/// Co se počítá u bytostí se sílou „podle počtu něčeho“ (Tarmogoyf, Wonder Wedge, Multani …).
enum Count: Hashable, Sendable {
    case lands
    /// Země daného typu („forests“).
    case landType(String)
    case hand
    case creatures
    case party
    case artifacts
    case enchantments
    /// Tvoje bytosti daného typu („elves you control“).
    case subtype(String)
    /// Karty ve hřbitově: `creaturesOnly` jen bytosti, `spellsOnly` instanty a sorcery, `all` všechny hřbitovy.
    case graveyard(creaturesOnly: Bool, spellsOnly: Bool, all: Bool)
    /// Karty ve hřbitovech soupeřů (Consuming Aberration).
    case opponentGraveyards
    case graveyardTypes(opponentsOnly: Bool)
    case life
    /// Karty zemí ve tvém hřbitově (Uurg).
    case landCardsInGraveyard
    /// Tvoje aury na bojišti (Herald of Amity).
    case auras
    /// Součet manových hodnot tvých nebytostních artefaktů (Metalwork Colossus).
    case noncreatureArtifactValue
    /// Tvoje permanenty podle filtru („if you control a wizard“).
    case permanents(PermanentFilter)
    /// Permanenty podle filtru u soupeřů / na celém bojišti („for each creature your opponents control“).
    case opponentPermanents(PermanentFilter)
    case allPermanents(PermanentFilter)
    /// Největší síla / odolnost mezi tvými bytostmi; součet sil (jen létajících) / odolností.
    case greatestPower, greatestToughness, totalToughness
    case totalPower(flyingOnly: Bool)
    /// Oddanost barvě: barevné symboly v nákladech tvých permanentů (CR 700.5).
    case devotion(ManaMask)
    /// Útočící bytosti hráče (Embercleave: sleva jen v boji).
    case attackingCreatures
    /// Barvy mezi tvými permanenty (Faeburrow Elder).
    case colorsAmongPermanents
    /// Tvoje země plus karty zemí ve tvém hřbitově (Multani, Yavimaya's Avatar).
    case landsAndLandCardsInGraveyard
}

/// Síla a odolnost podle počtu: `base` + `multiplier` × počet (do síly, odolnosti, nebo obojího).
struct Scaling: Hashable, Sendable {
    var count: Count
    var multiplier = 1
    var power = true
    var toughness = true
}

/// Počet v efektu: číslo, X z nákladu, nebo podle počtu tvých bytostí.
enum Amount: Hashable, Sendable {
    case fixed(Int)
    case x
    case perCreature
    /// „Half X, rounded down“ (Hydroid Krasis).
    case halfX
    /// „Where X is the number of …“: počet podle stolu.
    case count(Count)
    /// „Equal to ~'s power“: síla zdroje schopnosti.
    case sourcePower
    /// „Equal to the number of opponents you have“ (živí soupeři).
    case opponents

    var isX: Bool { self == .x }
}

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

/// Jeden efekt kouzla nebo schopnosti.
enum PartyCombatBonus: Hashable, Sendable {
    case targetCreature
    case team
}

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

/// Aktivovaná schopnost karty ve hřbitově: náklad many a co udělá.
struct GraveyardAbility: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// „Exile ~ from your graveyard: [efekty]“.
        case exileFor([Effect])
        /// Unearth (CR 702.84): zpět na bojiště s haste, na konci tahu do exilu, a kdyby odcházela jinam, jde do exilu.
        case unearth
        /// Embalm (CR 702.128) / eternalize (CR 702.129, 4/4): žeton jako kopie karty, karta do exilu.
        case embalm(eternalize: Bool)
        /// Encore (CR 702.141): za každého soupeře žeton kopie s haste, na konci tahu se obětuje.
        case encore
        /// Scavenge (CR 702.97): +1/+1 žetony podle síly karty na tvou bytost.
        case scavenge
        /// „Return ~ from your graveyard to your hand / the battlefield“.
        case returnSelf(toBattlefield: Bool)
    }
    var cost: EngineCost
    var kind: Kind
}

/// Hlasování o dvou možnostech (CR 701.38).
struct Vote: Hashable, Sendable {
    var labels: [String]
    var options: [[Effect]]
    /// Council's dilemma: efekt možnosti se provede za každý hlas pro ni.
    var dilemma = false
    /// Která možnost vyhraje při shodě („if … gets more votes or the vote is tied“).
    var tieWinner = 1
}

/// Jak dlouho jde zahrát kartu vyhoštěnou z vršku knihovny (impulse).
enum ImpulseWindow: Hashable, Sendable {
    /// „You may play that card this turn“, „until end of turn“.
    case thisTurn
    /// „Until the end of your next turn“, „until your next end step“.
    case nextTurn
    /// „For as long as it remains exiled“, „until you exile another card with ~“.
    case whileExiled
}

/// Která kouzla jde seslat z vršku knihovny (prázdné typy i podtypy = všechna).
struct TopCast: Hashable, Sendable {
    var types: CardTypes = []
    /// Podtypy malými písmeny („merfolk“, „aura“, „equipment“).
    var subtypes: [String] = []
    /// I bezbarvá kouzla (Mystic Forge).
    var colorless = false
    var minPower: Int?

    func allows(_ card: EngineCard) -> Bool {
        if card.isLand { return false }
        if let minimum = minPower, !card.isCreature || card.power < minimum { return false }
        if types.isEmpty && subtypes.isEmpty && !colorless { return true }
        if !types.isDisjoint(with: card.types) { return true }
        if subtypes.contains(where: card.isType) { return true }
        return colorless && card.cost.colored.isEmpty
    }
}

/// Trvalé posílení ostatních („Other Elf creatures you control get +1/+1“).
struct Anthem: Hashable, Sendable {
    var power = 0
    var toughness = 0
    var keywords: Abilities = []
    var othersOnly = false
    /// Jen bytosti tohohle typu (malými písmeny), `nil` = všechny.
    var subtype: String?
    var tokensOnly = false
    /// Jen bytosti s +1/+1 žetonem (Tuskguard Captain: „each creature you control with a +1/+1 counter on it has trample“).
    var countersOnly = false
    /// Jen bytosti s létáním (Sephara: „other creatures you control with flying have indestructible“).
    var flyingOnly = false
    /// Jen karta sama („~ gets +2/+2 as long as …“).
    var selfOnly = false
    /// Jen klepnuté / odklepnuté bytosti (jen schopnosti, ne síla).
    var tappedOnly = false
    var untappedOnly = false
    /// „Attacking creatures you control have …“ (Ohran Frostfang) a „colorless creatures you control get …“.
    var attackingOnly = false
    var colorlessOnly = false
    /// Podmínky: aspoň tolik životů, aspoň o tolik víc než na začátku, velitel na bojišti (lieutenant).
    var minLife: Int?
    var lifeAboveStart: Int?
    var needsCommander = false
    /// Schopnost many, kterou bonus dává („Slivers you control have "{T}: Add one mana of any color."“).
    var mana: ManaMask?
    /// „Goblins and Orcs you control have ward {2}“: ward s manou pro zasažené bytosti.
    var ward: Int?
    /// „As long as you control four or more artifacts“: počet aspoň tolik.
    var minCount: Count?
    var minCountValue = 0
    /// „As long as you control another artifact“: zdroj sám se do počtu nepočítá.
    var minCountOthers = false
    /// „During your turn, ~ has first strike“: jen v tahu ovladatele.
    var yourTurnOnly = false
    /// „White creatures you control“, „legendary creatures you control“: bytosti musí odpovídat filtru.
    var kind: PermanentFilter?
    /// Podmínka na zdroj: „as long as ~ is equipped / enchanted / monstrous“.
    var sourceState: SourceState?
    /// „As long as you've cast two or more noncreature spells this turn“.
    var minNoncreatureCasts: Int?
    /// Ostatní podmínky „as long as …“ (obecná podmínka, viz `ActivationLimit`).
    var general: ActivationLimit?
    /// Čí bytosti bonus zasáhne: vlastní (výchozí), soupeřů („creatures your opponents control get -1/-1“), všech.
    enum Scope: Hashable, Sendable { case yours, opponents, all }
    var scope: Scope = .yours
    /// „Creatures your opponents control lose flying“ (vrstva 6): schopnosti, které bytosti ztratí.
    var removesKeywords: Abilities = []
}

/// Stav zdroje, na kterém závisí statický bonus.
enum SourceState: String, Hashable, Sendable {
    case equipped, enchanted, monstrous
}

/// Statická schopnost karty ve hřbitově, která dává tvým bytostem klíčová slova.
struct GraveyardGrant: Hashable, Sendable {
    var keywords: Abilities
    var needsLand: String?
}

/// Sleva na kouzla („artifact spells you cast cost {1} less to cast“).
struct CostReduction: Hashable, Sendable {
    var amount = 1
    /// Na jaké typy kouzel (prázdné = všechna); `except` = kromě těchhle.
    var types: CardTypes = []
    var except: CardTypes = []
    /// Jen kouzla s některým z těchhle podtypů (malými písmeny).
    var subtypes: [String] = []
    /// Jen kouzla seslaná odjinud než z ruky (velitel ze zóny velitele, cascade …).
    var notFromHand = false
    /// Jen bytosti se silou aspoň tolik (Goreclaw: „with power 4 or greater“).
    var minPower: Int?

    func applies(to card: EngineCard, fromHand: Bool) -> Bool {
        if notFromHand && fromHand { return false }
        if let minPower, !card.isCreature || card.power < minPower { return false }
        if !types.isEmpty && types.isDisjoint(with: card.types) { return false }
        if !except.isDisjoint(with: card.types) { return false }
        if !subtypes.isEmpty && !subtypes.contains(where: card.subtypes.contains) { return false }
        return true
    }
}

/// Klon: permanent přijde jako kopie něčeho na bojišti.
enum CloneSource: Hashable, Sendable {
    case creature
    case opponentCreature
    case ownCreature
    case artifactOrCreature
    case artifact
}

/// Aktivovaná schopnost: náklad, klepnutí, obětování a efekty (věrnostní schopnosti planeswalkerů přes `loyalty`).
struct Activated: Hashable, Sendable {
    var cost = EngineCost()
    var tap = false
    var sacrifice = false
    var loyalty: Int?
    var effects: [Effect]
    /// Další části nákladu kromě many a tapnutí („sacrifice a creature“, „discard a card“, „pay 2 life“ …).
    var extra: [ExtraCost] = []
    /// „Activate only if …“ (CR 602.5b): podmínka, bez které schopnost aktivovat nejde.
    var limit: ActivationLimit?
}

/// Obecná podmínka stavu hry: „activate only if …“ (CR 602.5b), „as long as …“ u statických schopností
/// a „if …, [efekt]“ u kouzel a spouštěčů (i se slovem schopnosti jako metalcraft nebo ferocious, CR 207.2c).
/// „As a sorcery“, „only once each turn“ a „during your turn“ engine u aktivace splní vždy (AI aktivuje jen
/// ve své hlavní fázi a každý permanent jednou za tah), takže se nezapisují.
indirect enum ActivationLimit: Hashable, Sendable {
    /// „You control N or more [filtr]“ (`maximum`: „you control no creatures“ = nejvýš 0).
    case controls(PermanentFilter, minimum: Int, maximum: Int?)
    /// „Creatures you control have total power N or greater“.
    case totalPower(Int)
    /// „An opponent was dealt N or more damage this turn“ (Spinerock Knoll).
    case opponentDealtDamage(Int)
    /// „You attacked with N or more creatures this turn“ (Windbrisk Heights), „you attacked this turn“ (raid).
    case attackedWith(Int)
    /// „An opponent controls N or more [filtr]“.
    case opponentControls(PermanentFilter, minimum: Int)
    /// „An opponent controls more lands than you“.
    case opponentMoreLands
    /// „There are N or more [typ] cards in your graveyard“ (prázdné typy = všechny karty; `instantOrSorcery`:
    /// „instant and/or sorcery“, spell mastery), „an opponent has N or more cards in their graveyard“.
    case graveyardCards(minimum: Int, types: CardTypes, opponent: Bool)
    /// „There are N or more card types among cards in your graveyard“ (delirium, CR 207.2c).
    case graveyardCardTypes(Int)
    /// „You have N or more life“, „you have at least N life more than your starting life total“.
    case lifeAtLeast(Int)
    case lifeAboveStart(Int)
    /// „An opponent has N or less life“.
    case opponentLifeAtMost(Int)
    /// „You have no cards in hand“ (hellbent).
    case emptyHand
    /// „You've cast N or more spells this turn“.
    case spellsCast(Int)
    /// „You created a token this turn“.
    case createdToken
    /// „You control your commander“.
    case controlsCommander
    /// „You have seven or more / one or fewer cards in hand“.
    case cardsInHand(minimum: Int?, maximum: Int?)
    /// „You're the monarch“.
    case monarch
    /// „You control N or more lands with the same name“.
    case sameNameLands(Int)
    /// „You cast ~ during your main phase“ (addendum): engine sesílá sorcery rychlostí, takže platí v hlavní fázi.
    case mainPhase
}

/// Řádek tabulky výsledků hodu („10—19 | …“).
struct DiceRow: Hashable, Sendable {
    var low: Int
    var high: Int
    var effects: [Effect]
}

/// Úroveň Class (CR 716.2a): „{cost}: Level N“ a co karta na té úrovni umí.
struct ClassLevel: Sendable {
    var level: Int
    var cost: EngineCost
    var model: EngineCard
}

/// Pás úrovní karty s level up (CR 711.2): platí od `minimum` žetonů úrovně.
struct LevelBand: Sendable {
    var minimum: Int
    var model: EngineCard
}

/// Nemanová část nákladu aktivované schopnosti.
enum ExtraCost: Hashable, Sendable {
    /// Obětuj N permanentů daného druhu (jiných než zdroj, pokud `other`).
    case sacrifice(PermanentFilter, count: Int)
    case discard(Int)
    /// Odhoď kartu daného typu („discard a land card“).
    case discardKind(CardTypes)
    case payLife(Int)
    case payLifeByCommanderColors
    /// Sundej N žetonů +1/+1 ze zdroje.
    case removeCounters(Int)
    /// Vyhoď zdroj do exilu.
    case exileSelf
    /// Tapni N netapnutých permanentů daného druhu, které ovládáš.
    case tapUntapped(PermanentFilter, count: Int)
    /// Odklepni N klepnutých permanentů daného druhu, které ovládáš (Halo Fountain).
    case untapTapped(PermanentFilter, count: Int)
    /// Zaplať N energie (CR 107.14: {E} je energetický žeton hráče).
    case payEnergy(Int)
    /// Vyhoď z ruky N karet dané barvy (Force of Will, Commandeer).
    case exileFromHand(ManaMask, count: Int)
    /// Sundej N pojmenovaných žetonů ze zdroje („remove a charge counter from ~“).
    case removeNamed(String, Int)
}

/// Popis „jakého permanentu“ se týká spouštěč nebo náklad: typy (stačí jeden), podtyp, token / netoken, „another“.
struct PermanentFilter: Hashable, Sendable {
    var types: CardTypes = []
    var subtypes: [String] = []
    var nontoken = false
    var tokenOnly = false
    var other = false
    /// Jen legendární permanenty; jen s manovou hodnotou aspoň tolik.
    var legendary = false
    var minValue: Int?
    /// „With mana value 3 or less“ (Tocasia's Welcome); žeton bez kopírované karty má hodnotu 0.
    var maxValue: Int?
    /// „Creature with flying“: permanent musí mít všechny tyhle schopnosti.
    var keywords: Abilities = []
    /// Historický permanent (artefakt, legenda nebo sága); velitel.
    var historic = false
    var commander = false
    /// „artifact or creature“, „angel or cleric“, „goblins and orcs“: stačí jedno z typů a podtypů.
    /// Bez „or“ („artifact creature“, „elf warrior“) musí platit všechno.
    var any = false
    /// Barvy („black creature“): stačí jedna z nich; 0 = jakákoli.
    var colors: ManaMask = 0
    /// „With a +1/+1 counter on it“.
    var countersOnly = false
    /// Jen pro karty ve hřbitově (`graveyardFilter`): „noncreature“, „non-aura“, „nonlegendary“, „basic“, „with power N or less“.
    var excludedTypes: CardTypes = []
    var excludedSubtypes: [String] = []
    var nonlegendary = false
    var basic = false
    var maxPower: Int?
    /// „a 1/1 creature“ (Lovestruck Beast): přesná síla a odolnost.
    var exactPower: Int?
    var exactToughness: Int?
}

/// Nahrazovací nebo předcházecí efekt na zranění (CR 614.1a, 615): od koho, komu a co se se zraněním stane.
/// Víc efektů na totéž zranění: předejde se, pak zdvojí, pak přičte (CR 616.1, zraněný volí pro sebe nejlepší pořadí).
struct DamageReplacement: Hashable, Sendable {
    enum Source: Hashable, Sendable { case any, yours, yourCreatures, opponents, this }
    /// `opponents`: soupeř nebo permanent soupeře; `opponentPlayers`: jen soupeř; `youAndYours`: ty nebo tvůj permanent.
    enum Target: Hashable, Sendable { case any, opponents, opponentPlayers, you, youAndYours, this, yourPermanents(PermanentFilter) }
    enum Change: Hashable, Sendable { case double, plus(Int), prevent, reduce(Int), halve }
    var source: Source = .any
    /// Jen zdroj těchto barev („a red source“); 0 = jakýkoli.
    var sourceColors: ManaMask = 0
    var target: Target = .any
    /// `true` jen bojové, `false` jen nebojové zranění, `nil` obojí.
    var combat: Bool?
    var change: Change
}

/// „Each other Rogue creature you control enters with an additional +1/+1 counter on it“ (CR 614.1c).
struct EnterBonus: Hashable, Sendable {
    var filter: PermanentFilter
    var count = 1
    /// Loyalty žeton místo +1/+1 (Oath of Gideon).
    var loyalty = false
    /// Jen bytosti zvoleného typu (Metallic Mimic: „of the chosen type“).
    var chosenType = false
}

/// „If a nontoken creature an opponent controls would die, exile it instead“ (CR 614.6): místo hřbitova exil a případně další efekt.
struct DeathReplacement: Hashable, Sendable {
    var filter: PermanentFilter
    var whose: Watch.Whose
    var effects: [Effect] = []
}

/// Které kouzlo spustí „whenever you cast a … spell“: typy, podtypy a barvy (v rámci skupiny stačí jedno).
struct SpellFilter: Hashable, Sendable {
    var types: CardTypes = []
    var except: CardTypes = []
    var subtypes: [String] = []
    var colors: ManaMask = 0
    var multicolored = false
    var colorless = false
    var historic = false
    /// „creature or vehicle spell“: stačí splnit jednu skupinu (typ, podtyp, barvu). Bez „or“ („red instant“) musí platit všechny.
    var any = false

    func matches(_ card: EngineCard) -> Bool {
        let hues = card.colors & ManaBit.anyColor
        if any {
            if !except.isDisjoint(with: card.types) { return false }
            return (!types.isDisjoint(with: card.types)) || subtypes.contains(where: card.isType)
                || colors & hues != 0 || (multicolored && hues.nonzeroBitCount >= 2)
                || (colorless && hues == 0)
                || (historic && (card.legendary || card.types.contains(.artifact) || card.subtypes.contains("saga")))
        }
        if !types.isEmpty && types.isDisjoint(with: card.types) { return false }
        if !except.isDisjoint(with: card.types) { return false }
        if !subtypes.isEmpty && !subtypes.contains(where: card.isType) { return false }
        if colors != 0 && colors & hues == 0 { return false }
        if multicolored && hues.nonzeroBitCount < 2 { return false }
        if colorless && hues != 0 { return false }
        if historic && !(card.legendary || card.types.contains(.artifact) || card.subtypes.contains("saga")) { return false }
        return true
    }
}

struct CastWatch: Hashable, Sendable {
    var filter: SpellFilter
    var effects: [Effect]
    /// „Whenever a player casts …“ (Niv-Mizzet, Parun): spustí i kouzlo soupeře.
    var anyPlayer = false
}

/// Obecný spouštěč „whenever [a / another / one or more] [druh] [you control / an opponent controls] [enters / dies / attacks / becomes tapped]“.
struct Watch: Hashable, Sendable {
    /// `leaves`: opustí bojiště do jakékoli zóny (CR 603.6c, 603.10a).
    enum Event: Hashable, Sendable { case enters, dies, attacks, becomesTapped, sacrificed, leaves }
    /// X efektu z permanentu, který spouštěč spustil („life equal to that creature's toughness“).
    enum Measure: Hashable, Sendable { case power, toughness }
    enum Whose: Hashable, Sendable { case you, opponent, any }
    var event: Event
    var whose: Whose = .any
    var filter = PermanentFilter()
    /// „Whenever ~ becomes tapped“: jen zdroj sám.
    var selfOnly = false
    /// Zdrojem efektů je permanent, kterého se událost týká („put a +1/+1 counter on it“).
    var eventSource = false
    /// „Whenever one or more …“: jednou za událost, ne za každý permanent (CR 603.2c).
    var batch = false
    /// „This ability triggers only once each turn.“
    var oncePerTurn = false
    var x: Measure?
    var effects: [Effect]
}

/// „~ costs {8} less if …“, „~ costs {X} less, where X is …“.
enum SelfReduction: Hashable, Sendable {
    /// Pevná sleva, když je počet aspoň `atLeast`.
    case fixed(Int, Count, atLeast: Int)
    /// Sleva o počet.
    case counted(Count)
    /// Pevná sleva za obecné podmínky (Into the Story).
    case conditional(Int, ActivationLimit)
}


/// Vybavení nebo aura: co dává tomu, k čemu je připojená.
struct Attach: Hashable, Sendable {
    /// Náklad na equip; `nil` u aury (připojí se při příchodu).
    var equip: EngineCost?
    var power = 0
    var toughness = 0
    var keywords: Abilities = []
    /// Aura na cizí bytost, která ji vyřadí (Pacifism) nebo oslabí.
    var hostile = false
    var pacify = false
    /// Schopnost many pro bytost, ke které je připojená (Careful Cultivation: „{T}: Add {G}{G}“).
    var mana: [ManaMask] = []
    /// Vrstva 7b (CR 613.4b): „has base power and toughness 0/4“ (Lignify, Belt of Giant Strength).
    var basePower: Int?
    var baseToughness: Int?
    /// Vrstva 6 (CR 613.1f): „loses all [other] abilities“.
    var losesAbilities = false
    /// Imprisoned in the Moon: hostitel je jen bezbarvá země s „{T}: Add {C}“ (vrstvy 4 a 6).
    var imprison = false
}

/// Protikouzlo: na jaká kouzla a jestli jde zaplatit („unless its controller pays {N}“).
struct CounterSpec: Hashable, Sendable {
    /// Typy kouzel, která jde zrušit (prázdné = jakékoli).
    var only: CardTypes = []
    var except: CardTypes = []
    var unlessPays: Int?
}

/// Jak moc engine kartě rozumí.
public enum EngineSupport: String, Sendable, Comparable {
    /// Všechno, co karta dělá, engine hraje.
    case full
    /// Část textu engine nehraje (karta je slabší nebo jednodušší než ve skutečnosti).
    case partial
    /// Engine kartě nerozumí; ve hře nedělá nic (nebytostní karta zůstane v ruce).
    case none

    public static func < (lhs: EngineSupport, rhs: EngineSupport) -> Bool { lhs.order < rhs.order }
    private var order: Int { self == .full ? 0 : self == .partial ? 1 : 2 }
}

/// Kdy se spouštěná schopnost spustí.
enum TriggerEvent: Hashable, Sendable {
    case etb, attack, dies, upkeep, endStep, combatDamage, teamCombatDamage, landfall, creatureEnters, creatureDies
    case youAttack, cast, gainLife, drawCard, opponentCasts, artifactEnters, enchantmentEnters
    /// Bytost, ke které je karta připojená, útočí / udělí bojové zranění hráči.
    case hostAttacks, hostCombatDamage, hostDies
    /// Prsten tě svádí; tvoje armáda udělí bojové zranění hráči.
    case ringTempts, armyCombatDamage
    /// „Whenever one or more [Faeries / artifact creatures] you control deal combat damage to a player“: jednou za zraněného hráče.
    case groupCombatDamage
    /// „Whenever a commander an opponent controls dies“.
    case opponentCommanderDies
    /// Na začátku každého / soupeřova upkeepu a end stepu (ne jen tvého).
    case eachUpkeep, opponentUpkeep, eachEndStep, opponentEndStep
    /// „Whenever ~ is dealt damage“ (X = zranění), „whenever ~ blocks“, „whenever ~ becomes blocked“.
    case dealtDamage, blocks, becomesBlocked
    /// „Whenever you discard a card“, „whenever an opponent discards a card“, „whenever an opponent draws a card“.
    case discard, opponentDiscards, opponentDraws
    /// „When ~ is turned face up“ (CR 708.8).
    case turnedFaceUp
    /// „When ~ becomes monstrous“ (CR 701.37b).
    case becomesMonstrous
    /// „Whenever this creature mutates“ (CR 702.140d).
    case mutates
    /// „Whenever one or more creatures attack one of your opponents or a planeswalker they control“ (útočí kdokoli).
    case attackersVsOpponents
    /// „Whenever you draw your second card each turn“.
    case secondDraw
    /// „Whenever a +1/+1 counter is put on ~“: jednou za každý žeton.
    case counterOnSelf
    /// „Whenever one or more +1/+1 counters are put on another creature you control“.
    case countersOnOther
    /// „Whenever you create one or more creature tokens“.
    case tokensCreated
    /// „Whenever a creature attacks you or a planeswalker you control“: jednou za útočníka.
    case attackedYou
    /// Začátek kroků a fází tvého tahu (CR 507.1, 504.1, 505.1): „at the beginning of combat on your turn“,
    /// „… of your draw step“, „… of your precombat / postcombat main phase“.
    case beginCombat, drawStep, precombatMain, postcombatMain
    /// „Whenever you cycle a card“ (CR 702.29).
    case cycle
}

/// Flicker: „exile …, then return it to the battlefield“ (hned, nebo „at the beginning of the next end step“).
struct Flicker: Hashable, Sendable {
    /// nil = zdroj sám („exile ~“).
    var filter: PermFilter?
    /// Jen vlastní permanenty („target creature you control“).
    var own = false
    var count = 1
    var delayed = false
    var tapped = false
    /// „With a +1/+1 counter on it“.
    var counter = false
    /// „Under your control“ místo „under its owner's control“.
    var yourControl = false
}

/// Alternativní cena (CR 118.9): „you may pay … rather than pay ~'s mana cost“.
struct AltCost: Hashable, Sendable {
    var cost = EngineCost()
    var extra: [ExtraCost] = []
    /// „If it's not your turn“.
    var notYourTurn = false
}

/// Předdefinované artefaktové žetony (CR 111.10).
enum ArtifactToken: String, Hashable, Sendable {
    case clue, food, blood

    /// „{2}, Sacrifice: Draw a card“, „{2}, {T}, Sacrifice: You gain 3 life“, „{1}, {T}, Discard a card, Sacrifice: Draw a card“.
    var ability: Activated {
        switch self {
        case .clue: Activated(cost: EngineCost(generic: 2), sacrifice: true, effects: [.draw(.fixed(1))])
        case .food: Activated(cost: EngineCost(generic: 2), tap: true, sacrifice: true, effects: [.gainLife(.fixed(3))])
        case .blood: Activated(cost: EngineCost(generic: 1), tap: true, sacrifice: true, effects: [.draw(.fixed(1))], extra: [.discard(1)])
        }
    }
}

/// Ward: kolik stojí zamířit na permanent (mana, nebo jiný náklad jako obětování či životy).
enum Ward: Hashable, Sendable {
    case mana(Int)
    case other
}

struct EngineCard: Sendable {
    var name: String
    var cost = EngineCost()
    var manaValue = 0
    var types: CardTypes = []
    var typesInGraveyard: CardTypes = []
    var legendary = false
    var basic = false
    var subtypes: [String] = []
    var power = 0
    var toughness = 0
    var loyalty = 0
    var keywords: Abilities = []
    var entersTapped = false
    /// Check land („enters tapped unless you control a Swamp“): klepnutá, když hráč neovládá zemi s jedním z těchto podtypů.
    var tappedUnless: [String] = []
    /// Co dá jedním klepnutím (prázdné = není zdroj many).
    var mana: [ManaMask] = []
    /// Mana za obětování karty samé („sacrifice ~: add …“): zdroj se po zaplacení obětuje.
    var sacrificeForMana = false
    /// Efekty instantu nebo sorcery; víc režimů u „Choose one“.
    var modes: [[Effect]] = []
    var counter: CounterSpec?
    /// Spouštěné schopnosti podle události.
    var triggers: [TriggerEvent: [Effect]] = [:]
    /// Na jaká kouzla spouštěč `.cast` reaguje (prázdné = všechna); `castExcept` = kromě těchhle.
    var castOnly: CardTypes = []
    var castExcept: CardTypes = []
    /// Další filtr spouštěče `.cast`: barvy (stačí jedna), vícebarevné, bezbarvé, podtypy („dog“, „eldrazi“)
    /// a „your first / second … spell each turn“ (`castNth`).
    var castColors: ManaMask = 0
    var castMulticolored = false
    var castColorless = false
    var castSubtypes: [String] = []
    var castNth: Int?


    /// Jestli spouštěč „whenever you cast …“ téhle karty reaguje na kouzlo `spell` (bez pořadí v tahu).
    func castTriggers(on spell: EngineCard) -> Bool {
        if !castOnly.isEmpty && castOnly.isDisjoint(with: spell.types) { return false }
        if !castExcept.isDisjoint(with: spell.types) { return false }
        if castHistoric && !spell.isHistoric { return false }
        if castColors != 0 && spell.colors & castColors == 0 { return false }
        if castMulticolored && spell.colors.nonzeroBitCount < 2 { return false }
        if castColorless && spell.colors != 0 { return false }
        if !castSubtypes.isEmpty && !castSubtypes.contains(where: spell.isType) { return false }
        if castAdventure && spell.layout != "adventure" { return false }
        return true
    }
    /// Kapitoly ságy (I, II, III …): první při příchodu, další v dalších tazích, po poslední se obětuje.
    var chapters: [[Effect]] = []
    var anthems: [Anthem] = []
    var extraLands = 0
    /// Propaganda: kolik many stojí každý útočník na tohohle hráče.
    var attackTax = 0
    var activated: [Activated] = []
    var attach: Attach?
    var ward: Ward?
    var scaling: Scaling?
    /// Hardened Scales a spol.: o kolik víc +1/+1 žetonů dostanou tvoje bytosti; `counterDoubler`: dvojnásobek.
    var counterBonus = 0
    var counterDoubler = false
    /// Anointed Procession a spol.: tvoje efekty vytvoří dvakrát tolik žetonů.
    var tokenDoubler = false
    /// Barvy karty (bity `ManaBit`), pro spouštěče typu „another black creature“.
    var colors: ManaMask = 0
    /// Spouštěč seslání jen na historické kouzlo (artefakt, legendární, sága).
    var castHistoric = false
    /// „Whenever you cast a creature spell that has an Adventure“ (Edgewall Innkeeper).
    var castAdventure = false
    /// „…, if ~ has fewer than three +1/+1 counters on it, …“ (CR 603.4): spouštěč jen pod tímhle počtem žetonů.
    var castCounterCap: Int?
    /// „Whenever a creature you control with a +1/+1 counter on it deals combat damage to a player“.
    var teamDamageCountersOnly = false
    /// Avacyn, Angel of Horror: tvoje umřelé netokenové bytosti se vrátí na začátku dalšího end stepu.
    var returnsDying = false
    /// Cascade: při seslání se odkrývá knihovna do prvního levnějšího kouzla a to se sešle zdarma.
    var cascade = false
    /// Morph / megamorph / disguise (CR 702.37, 702.168): náklad otočení lícem nahoru; sesílá se lícem dolů za {3}.
    var morph: EngineCost?
    /// „While voting, you may vote an additional time“ (Tivit, The Valeyard).
    var extraVote = false
    /// Pojmenované žetony při příchodu („~ enters with a page counter on it“).
    var enterNamed: [String: Int] = [:]
    /// „~ gets +1/+1 for each time counter on it“: +1/+1 za každý žeton tohoto jména.
    var namedScaling: String?
    /// Schopnosti, které fungují ze hřbitova (CR 113.6k: „exile ~ from your graveyard: …“, unearth, embalm, eternalize,
    /// encore, scavenge, „return ~ from your graveyard to …“).
    var graveyardAbilities: [GraveyardAbility] = []
    /// Class (CR 716): úrovně 2, 3 … s nákladem; model úrovně obsahuje schopnosti všech úrovní do ní.
    var classLevels: [ClassLevel] = []
    /// Level up (CR 711): pásy úrovní („LEVEL 2-5“), model pásu má vlastní sílu, odolnost a schopnosti.
    var levelBands: [LevelBand] = []
    /// „When this Class becomes level N, …“ (CR 716.4).
    var levelTriggers: [Int: [Effect]] = [:]
    /// Megamorph: při otočení +1/+1 žeton. Disguise: lícem dolů má ward {2}.
    var megamorph = false
    var disguise = false
    /// Storm (CR 702.40): při seslání kopie za každé kouzlo seslané v tomto tahu před ním.
    var storm = false
    var costReductions: [CostReduction] = []
    /// Honor Troll („that much life plus 1“), Rhox Faithmender („twice that much life“).
    var lifeBonus = 0
    var lifeDoubler = false
    var clone: CloneSource?
    /// Firebreathing („{R}: ~ gets +1/+0 until end of turn“): náklad za +1 síly, použije se po blokování.
    var firebreathing: EngineCost?
    /// Statická ochrana před barvami (CR 702.16: „protection from red“).
    var protectionColors: ManaMask = 0
    /// Landwalk (CR 702.14): neblokovatelná, když obránce ovládá zemi tohoto podtypu („island“, „swamp“ …).
    var landwalk: [String] = []
    /// Urabrask, Authority of the Consuls: bytosti soupeřů přicházejí klepnuté.
    var opponentsEnterTapped = false
    /// Nahrazení a předcházení zranění (CR 614.1a, 615).
    var damageReplacements: [DamageReplacement] = []
    /// Bonusové žetony pro jiné permanenty při příchodu (CR 614.1c).
    var enterBonuses: [EnterBonus] = []
    /// Místo umření exil (CR 614.6).
    var deathReplacements: [DeathReplacement] = []
    /// „Creatures enter tapped“ (False Floor): které permanenty čí hráčů přicházejí klepnuté.
    var enterTapped: [(filter: PermanentFilter, whose: Watch.Whose)] = []
    /// Fierce Guardianship, Deflecting Swat …: zdarma, když má hráč na stole svého velitele.
    var freeWithCommander = false
    /// Filtr pro `.groupCombatDamage`: podtyp („faerie“), „artifact“ nebo „colorless“; `nil` = všechny bytosti.
    var groupDamageFilter: String?
    /// Kmenový spouštěč příchodu („whenever another Elf you control enters“): podtyp, na který `.creatureEnters` reaguje.
    var entersFilter: String?
    /// „Whenever an Angel you control dies“: spouštěč umírání jen pro tenhle typ.
    var diesFilter: String?
    /// Giada: další bytosti tohohle typu přicházejí s +1/+1 žetonem za každou, která už je na bojišti.
    var tribeEnterBonus: String?
    /// Changeling: má všechny typy bytostí.
    var changeling = false
    /// Klon přijde s tolika +1/+1 žetony navíc (Spark Double).
    var cloneCounters = 0
    /// Filtr pro `.teamCombatDamage` (Research Thief: „artifact“), jako `groupDamageFilter`.
    var teamDamageFilter: String?
    /// Sleva na tuhle kartu samu: o kolik a za jakých podmínek (Octavia, Metalwork Colossus).
    var selfReduction: SelfReduction?

    /// Má spouštěče nebo lordí bonus, se kterými počítá `synergy` (aby se ostatní permanenty přeskočily).
    var isEngine = false
    /// Dává trvalé bonusy (lord, síla podle počtu, vybavení nebo aura): jen tyhle projde `refreshStatics`.
    var hasStatics = false
    /// Omezení útoku a bloku (`EngineCombatRules`).
    var combatRules: [CombatRule] = []

    func isType(_ subtype: String) -> Bool { changeling || subtypes.contains(subtype) }
    /// Crucible of Worlds / Ramunap Excavator (hřbitov) a Courser of Kruphix (vršek knihovny): odkud ještě jde hrát země.
    var landsFromGraveyard = false
    var landsFromLibrary = false
    /// „You may cast [druh] spells from the top of your library“ (Mystic Forge, Melek, Future Sight).
    var castFromTop: TopCast?
    /// Mutate (CR 702.140): alternativní cena za seslání na tvou ne-lidskou bytost.
    var mutate: EngineCost?
    /// Kicker (CR 702.33): dodatečná cena; `kickedEffects` se přidají ke kouzlu, `kickedEnters` při příchodu permanentu.
    var kicker: EngineCost?
    /// Suspend N—{cost} (CR 702.62): z ruky do exilu s N časovými žetony, po posledním seslání zdarma.
    var suspend: (count: Int, cost: EngineCost)?
    /// Karta bez manové ceny (CR 202.1b) jde seslat jen jinak než za manu (suspend, efekt „without paying“).
    var noManaCost = false
    /// Bohové z Therosu (CR 700.5): „as long as your devotion to [barvy] is less than N, ~ isn't a creature“.
    var devotionCreature: (colors: ManaMask, minimum: Int)?
    var kickedEffects: [Effect] = []
    var kickedEnters: [Effect] = []
    /// Druh vícestranné karty (CR 712: transform, modal_dfc; 715 adventure …), u obyčejné prázdný.
    var layout = ""
    /// Druhá strana (nejvýš jedna), když ji data mají.
    var faces: [EngineCard] = []
    var back: EngineCard? { faces.first }
    var isAura = false
    var enterCounters: Amount?
    /// „Whenever a creature you control attacks alone, that creature gains double strike / gets +1/+1“ (Rafiq).
    var aloneKeywords: Abilities = []
    /// Obecné spouštěče, které sledují jiné permanenty (viz `Watch`).
    var watches: [Watch] = []
    /// „When ~ leaves the battlefield, …“ (CR 603.10a: spouštěč se dívá zpět, karta už na bojišti není).
    var leavesEffects: [Effect] = []
    /// „When you cycle ~, …“ (CR 702.29d): spustí se z karty, kterou hráč právě cyklil.
    var cycleEffects: [Effect] = []
    /// Dodatečný náklad kouzla („as an additional cost to cast ~, sacrifice a creature“).
    var castExtra: [ExtraCost] = []
    var altCost: AltCost?
    /// Spouštěče „whenever you cast a [barva / podtyp / typy] spell“ s vlastním filtrem (jich může být víc).
    var castWatches: [CastWatch] = []
    /// „As ~ enters, choose a creature type“ (Kindred Discovery).
    var choosesCreatureType = false
    /// „~ enters with a shield counter / two -1/-1 counters on it“.
    var enterMinusCounters = 0
    /// „~ can't attack unless you control …“: podmínka, bez které karta nesmí útočit; „~ can't attack or block.“
    var attackUnless: Anthem?
    var cantAttackOrBlock = false
    /// „~ can't attack or block unless …“ (Kefnet, Hazoret): podmínka `attackUnless` platí i pro blok.
    var blockUnlessToo = false
    /// Notion Thief: soupeřova líznutí mimo první v kroku lízání lízne místo nich ovladatel.
    var stealsDraws = false
    /// „This spell can't be countered“ (CR 101.2).
    var uncounterable = false
    /// „You have no maximum hand size“.
    var noMaxHandSize = false
    /// „If ~ is in your opening hand, you may begin the game with it on the battlefield“ (CR 103.6).
    var leyline = false
    /// „~ doesn't untap during your untap step“.
    var noUntap = false
    /// „~ can block only creatures with flying“.
    var blocksOnlyFlyers = false
    /// „~ attacks each combat if able“.
    var mustAttack = false
    /// „Untap ~ during each other player's untap step“ (Victory Chimes, Seedborn Muse pro sebe).
    var untapsEachUntap = false
    /// Ze hřbitova: Human bytosti vstupují s +1/+1 žetonem navíc (Dearly Departed).
    var graveyardEnterCounter: String?
    /// Ze hřbitova: tvoje bytosti mají klíčová slova, případně když ovládáš zemi daného typu (Anger).
    var graveyardGrant: GraveyardGrant?
    /// Spouštěč při seslání počítá X z hodnoty sesílaného kouzla („where X is that spell's mana value“).
    var castValueX = false
    var alonePower = 0
    var partyCombat: PartyCombatBonus?
    var aloneToughness = 0
    /// Toxic N (jed navíc při bojovém zranění hráči) a annihilator N (obránce obětuje N permanentů).
    var toxic = 0
    var annihilator = 0
    /// Battle cry, melee, mentor, training, dethrone, myriad, afflict (`EngineCombatKeywords`).
    var combatKeywords = CombatKeywords()
    /// Crew N (vozidla) a bonus vozidlu, které bytost osadí (Veteran Motorist).
    var crew: Int?
    var crewBonus: (power: Int, toughness: Int)?
    /// Heart of Kiran: crew jde zaplatit věrností planeswalkera.
    var crewByLoyalty = false
    /// Arclight Phoenix: vrátí se na začátku boje po tolika instantech a sorcery v tahu.
    var combatReturnSpells: Int?
    /// Cycling: náklad, za který jde kartu z ruky odhodit a líznout si (landcycling: místo líznutí země z knihovny).
    var cycling: EngineCost?
    /// Channel (CR 207.2c, slovo schopnosti): aktivované schopnosti karty v ruce s nákladem „discard ~“.
    var channel: [Activated] = []
    /// „As long as ~ is monstrous, it has …“.
    var monstrousKeywords: Abilities = []
    var landcycling = false
    /// Flashback: náklad seslání ze hřbitova (pak jde do exilu).
    var flashback: EngineCost?
    /// Convoke: bytosti můžou platit za kouzlo.
    var convoke = false
    var support: EngineSupport = .full
    /// Odstavce textu, kterým engine nerozumí (pro ladění a pro přehled v aplikaci).
    var unread: [String] = []
    /// Hodnota schopností nad rámec těla (pro odhad hrozby).
    var value = 0.0

    func effects(_ event: TriggerEvent) -> [Effect] { triggers[event] ?? [] }

    var isLand: Bool { types.contains(.land) }
    /// Historická karta: artefakt, legendární nebo sága.
    var isHistoric: Bool { types.contains(.artifact) || legendary || subtypes.contains("saga") }
    var isCreature: Bool { types.contains(.creature) }
    var isPermanent: Bool { !types.isDisjoint(with: .permanents) }
    var isInstant: Bool { types.contains(.instant) }
    /// Jde seslat kdykoli (instant nebo flash).
    var instantSpeed: Bool { isInstant || keywords.contains(.flash) }
    var allEffects: [Effect] {
        modes.flatMap { $0 } + triggers.values.flatMap { $0 } + chapters.flatMap { $0 } + activated.flatMap(\.effects)
    }

    var isRamp: Bool {
        if isLand { return false }
        if !mana.isEmpty || extraLands > 0 { return true }
        return allEffects.contains { effect in
            switch effect {
            case .rampLand, .landFromHand, .treasure: true
            default: false
            }
        }
    }

    var isDraw: Bool {
        allEffects.contains { effect in
            switch effect {
            case .draw, .eachPlayerDraws, .impulse: true
            default: false
            }
        }
    }

    var isRemoval: Bool { counter != nil || allEffects.contains { $0.isRemoval || $0.isWipe } }
}

extension EngineCard {
    /// Sloučený permanent (CR 725.1, 702.140c): vlastnosti horní karty a schopnosti všech kart.
    func merged(with under: EngineCard) -> EngineCard {
        var result = self
        result.keywords.formUnion(under.keywords)
        for (event, effects) in under.triggers { result.triggers[event, default: []] += effects }
        result.activated += under.activated
        result.anthems += under.anthems
        result.watches += under.watches
        result.mana += under.mana
        result.hasStatics = result.hasStatics || under.hasStatics
        return result
    }
}
