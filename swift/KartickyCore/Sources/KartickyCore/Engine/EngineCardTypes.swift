import Foundation

// Základní stavebnice karty enginu: typy, klíčová slova, filtry permanentů a počty v textu.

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
