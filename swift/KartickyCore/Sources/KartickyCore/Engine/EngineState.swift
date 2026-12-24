import Foundation

// Stav hry: balíček, permanent, hráč, zásobník a výsledek.

/// Proč hráč vypadl.
public enum LossReason: String, Sendable {
    case combat, commanderDamage, lifeLoss, poison, decked, combo

    /// Česky do záznamu hry a přehledů.
    public var label: String {
        switch self {
        case .combat: "zranění v boji"
        case .commanderDamage: "21 zranění od velitele"
        case .lifeLoss: "ztráta životů"
        case .poison: "jed"
        case .decked: "došla knihovna"
        case .combo: "kombinace soupeře"
        }
    }
}

/// Jedna událost v záznamu hry: kdo (sedadlo; nil = hra) a co se stalo.
public struct GameLogEvent: Sendable, Hashable {
    public var seat: Int?
    public var text: String

    public init(seat: Int?, text: String) {
        self.seat = seat
        self.text = text
    }
}

/// Jeden tah v záznamu hry.
public struct GameLogTurn: Sendable, Hashable, Identifiable {
    public var id: Int
    /// Kolikátý tah hráče to je.
    public var number: Int
    public var seat: Int
    /// Životy všech hráčů na začátku tahu (vyřazený má 0 nebo míň).
    public var lives: [Int]
    public var events: [GameLogEvent]
    /// Karty v ruce každého hráče po líznutí na začátku tahu (vyřazený má prázdnou).
    public var hands: [[String]]
    /// Bytosti a další permanenty bez zemí každého hráče na začátku tahu.
    public var boards: [[String]]
    /// Počet zemí každého hráče na začátku tahu.
    public var lands: [Int]

    public init(
        id: Int, number: Int, seat: Int, lives: [Int], events: [GameLogEvent],
        hands: [[String]] = [], boards: [[String]] = [], lands: [Int] = []
    ) {
        self.id = id
        self.number = number
        self.seat = seat
        self.lives = lives
        self.events = events
        self.hands = hands
        self.boards = boards
        self.lands = lands
    }
}

/// Balíček připravený pro engine: karty přečtené jednou, knihovna jako pořadí „slotů“.
public struct EngineDeck: Sendable {
    public var name: String
    var cards: [EngineCard]
    var commanders: [Int]
    /// Hlavní balíček jako indexy do `cards`; pořadí slotů je stálé (párové porovnání v Tune).
    var library: [Int]
    var combos: [[Int]]
    /// Barevná identita velitelů (pro země typu Command Tower).
    var identity: Set<String>
    /// Bracket balíčku podle jeho vlastního obsahu (`assessBracket`); precony nejsou automaticky Bracket 2.
    public var bracket = 2

    public init(_ deck: Deck, bracket: Int = 2) {
        self.bracket = bracket
        name = deck.name
        let identity = Set(deck.commander.flatMap(\.card.colorIdentity))
        self.identity = identity
        var cards: [EngineCard] = []
        var index: [String: Int] = [:]
        func add(_ entry: CardEntry) -> Int {
            if let known = index[entry.card.name] { return known }
            cards.append(EngineCard(entry.card, commanderIdentity: identity))
            index[entry.card.name] = cards.count - 1
            return cards.count - 1
        }
        commanders = deck.commander.prefix(2).map(add)
        library = deck.main.flatMap { entry in Array(repeating: add(entry), count: entry.quantity) }
        self.cards = cards
        var frontIndex = index
        for (name, value) in index where name.contains(" // ") {
            frontIndex[name.components(separatedBy: " // ")[0]] = value
        }
        combos = twoCardCombos.compactMap { combo in
            let pieces = combo.cards.compactMap { frontIndex[$0] }
            return pieces.count == combo.cards.count ? pieces : nil
        }
    }

    /// Karty, kterým engine nerozumí úplně (jméno a míra), od nejhorších.
    public var unsupported: [(name: String, support: EngineSupport)] {
        cards.filter { $0.support != .full }.map { ($0.name, $0.support) }
            .sorted { $0.support != $1.support ? $0.support > $1.support : $0.name < $1.name }
    }

    public var cardCount: Int { library.count + commanders.count }
}

struct Permanent {
    var id: Int
    /// Index do tabulky karet hry.
    var card: Int
    var owner: Int
    var controller: Int
    var types: CardTypes
    var basePower: Int
    var baseToughness: Int
    var baseKeywords: Abilities
    var mana: [ManaMask]
    var sacForMana = false
    var isToken = false
    var commanderSlot: Int?
    /// Typ bytosti zvolený při příchodu („as ~ enters, choose a creature type“).
    var chosenType: String?
    /// Karty vyhoštěné „until ~ leaves the battlefield“: vrátí se vlastníkovi, až tenhle permanent odejde.
    var holding: [DelayedReturn] = []
    /// Karta vyhoštěná lícem dolů přes hideaway (CR 702.75a), kterou smí zahrát jeho schopnost.
    var hidden: Int?
    /// Klon: karta, která opravdu leží na stole (do hřbitova nebo ruky jde ona, ne kopie).
    var printed: Int?
    /// Lícem dolů (CR 708): skutečná karta je `printed`, `card` je bezejmenná 2/2. `upCost` = za kolik jde otočit
    /// (nil = nejde, třeba manifestovaná nebytostní karta).
    var faceDown = false
    var upCost: EngineCost?
    var megamorph = false
    /// Pojmenované žetony kromě +1/+1 a věrnosti (CR 122): charge, quest, page, shield, flying …
    var named: [String: Int] = [:]
    /// Monstrózní (CR 701.37b): monstrosity už podruhé nic neudělá.
    var monstrous = false
    /// Úroveň Class (CR 716.3: vstupuje na úrovni 1) a pás level up (0 = karta bez pásu).
    var classLevel = 1
    /// Otočený na druhou stranu (CR 712.8e).
    var transformed = false
    /// Připravený (CR 723.3a): hráč smí seslat kopii jeho prepare kouzla.
    var prepared = false
    /// Další karty sloučeného permanentu (mutate, CR 725): při odchodu jdou do stejné zóny.
    var mergedCards: [Int] = []
    /// Emblém (CR 114): neopouští zónu velitele, nedá se na něj cílit ani ho zničit; jen jeho schopnosti působí.
    var emblem = false
    var band = 0
    /// Unearth a encore: na konci tahu do exilu (unearth i místo každého jiného odchodu z bojiště).
    var exileAtEnd = false
    /// Žeton z myriad: zmizí na konci boje.
    var exileAtEndOfCombat = false
    /// Žeton, který se obětuje na začátku dalšího end stepu (Chandra, Acolyte of Flame).
    var sacrificeAtEndStep = false
    var tapped = false
    /// Při dalším odklepnutí zůstane klepnutý (stun counter, „doesn't untap during its controller's next untap step“).
    var stunned = false
    /// Goad: hráč, který bytost vyprovokoval (do svého dalšího tahu); musí útočit a ne na něj.
    var goadedBy: Int?
    var sick = true
    var damage = 0
    var deathtouched = false
    var counters = 0
    var loyalty = 0
    var tempPower = 0
    var tempToughness = 0
    var tempKeywords: Abilities = []
    var bonusPower = 0
    var bonusToughness = 0
    var bonusKeywords: Abilities = []
    /// Schopnosti jen pro klepnutou / odklepnutou bytost (Saryth: „other tapped creatures you control have deathtouch“).
    var tappedKeywords: Abilities = []
    /// Neodklepne se, dokud je tenhle permanent na bojišti (Shipbreaker Kraken).
    var lockedBy: Int?
    /// Mana z trvalých bonusů jiných karet (Gemhide Sliver, Rishkar …), přepočítá `refreshStatics`.
    var bonusMana: [ManaMask] = []
    var untappedKeywords: Abilities = []
    var pacified = false
    /// Teď nesmí útočit („can't attack unless …“ neplatí).
    var attackLocked = false
    /// Teď nesmí blokovat („can't attack or block unless …“ neplatí).
    var blockLocked = false
    /// Oživený do konce tahu (manland): původní podoba (`EngineThemeEffects`).
    var animation: Animation?
    /// „Can't block this turn“.
    var cantBlock = false
    /// Ochrana před barvami do konce tahu (CR 702.16): nejde zablokovat, zamířit ani zranit nikým té barvy.
    var protection: ManaMask = 0
    /// Účinky „until your next turn“ (`EngineThemeEffects`), započtené v `refreshStatics`.
    var untilNextTurn: [HeldEffect] = []
    /// Ukradený do konce tahu: původní kontrolor (a jestli se na konci tahu obětuje).
    var borrowedFrom: Int?
    var sacrificeAtEnd = false
    var attachedTo: Int?
    var usedAbility = false
    var attacking: Int?
    /// Útočí na planeswalkera tohoto id (CR 506.3, 508.1b); `attacking` je pak jeho ovladatel.
    var attackingPermanent: Int?
    /// Štíty regenerace do konce kola (CR 701.19a).
    var regenShields = 0
    /// Ward s manou od jiného permanentu (anthem „… have ward {2}“).
    var bonusWard = 0
    /// Spouštěče „only once each turn“, které už tenhle tah proběhly (číslo spouštěče).
    var triggeredThisTurn: Set<Int> = []
    var blockedBy: [Int] = []
    var blocked = false
    /// Vrstva 7b: základní síla a odolnost nastavená statickým efektem (aura, vybavení) a do konce tahu (CR 613.4b).
    var setPower: Int?
    var setToughness: Int?
    var tempSetPower: Int?
    var tempSetToughness: Int?
    /// Vrstva 6: ztratil všechny vlastní schopnosti (CR 613.1f) staticky nebo do konce tahu.
    var lostAbilities = false
    var tempLostAbilities = false
    /// Imprisoned in the Moon: není bytost, jen země (vrstva 4).
    var imprisoned = false
    /// Schopnosti, které bytost ztratila statickým efektem („lose flying and can't have or gain flying“).
    var lostKeywords: Abilities = []

    var power: Int { (tempSetPower ?? setPower ?? basePower) + counters + tempPower + bonusPower }
    var toughness: Int { (tempSetToughness ?? setToughness ?? baseToughness) + counters + tempToughness + bonusToughness }
    /// Vlastní schopnosti karty neplatí (vrstva 6).
    var abilitiesLost: Bool { lostAbilities || tempLostAbilities || imprisoned }
    var keywords: Abilities {
        let own = abilitiesLost ? [] : baseKeywords.union(counterKeywords)
        return own.union(tempKeywords).union(bonusKeywords).union(tapped ? tappedKeywords : untappedKeywords).subtracting(lostKeywords)
    }
    /// Žetony schopností (CR 122.1b): flying counter dává flying atd.
    var counterKeywords: Abilities {
        guard !named.isEmpty else { return [] }
        var result: Abilities = []
        for (name, keyword) in Abilities.names where (named[name] ?? 0) > 0 { result.insert(keyword) }
        return result
    }
    var isCreature: Bool { types.contains(.creature) && !imprisoned }
    func has(_ keyword: Abilities) -> Bool { keywords.contains(keyword) }
    var canAct: Bool { !sick || has(.haste) }
}

struct EnginePlayer {
    /// Karty, které engine nehraje celé a v téhle hře se dostaly do hry (seslané, na bojišti, nebo líznuté a mrtvé v ruce).
    var unsupported: Set<Int> = []
    var life = 40
    var poison = 0
    var library: [Int] = []
    var hand: [Int] = []
    var graveyard: [Int] = []
    var commanders: [Int] = []
    var commanderColorCount = 0
    var inCommandZone: [Bool] = []
    var commanderCasts: [Int] = []
    /// Zranění od velitelů: index = sedadlo útočníka × 2 + pořadí velitele.
    var commanderDamage = [Int](repeating: 0, count: 8)
    var landsPlayed = 0
    var floating: [ManaMask] = []
    var alive = true
    var extraTurns = 0
    var turns = 0
    var place = 0
    var lossReason: LossReason?
    var lastHit: LossReason = .lifeLoss
    var combos: [[Int]] = []
    var manaSpent = 0
    var cardsDrawn = 0
    var spellsCast = 0
    /// Líznuto v tomhle tahu (pro „your second card each turn“) a karty, které tento tah šly z knihovny do hřbitova.
    var drawnThisTurn = 0
    var milledThisTurn: [Int] = []
    /// Ztratil hráč v tomhle tahu život (Papalymo Totolymo)?
    var lostLifeThisTurn = false
    /// Zranění, které hráč v tomto tahu dostal (Spinerock Knoll), a kolika bytostmi v tomto tahu útočil (Windbrisk Heights).
    var damagedThisTurn = 0
    var attackedWithThisTurn = 0
    /// Vytvořil hráč v tomto tahu žeton (Idol of Oblivion)?
    var createdTokenThisTurn = false
    /// „Prevent all damage that would be dealt to you this turn“ (do konce tahu).
    var damageShield = false
    /// Nebytostní kouzla seslaná v tomhle tahu (Lyse Hext).
    var noncreatureCastThisTurn = 0
    /// Ve kterém tahu už hráč zkusmo dohrával volbu kouzla (jednou za tah).
    var plannedTurn = -1
    /// Kolikrát hráče svedl Prsten (0–4) a která jeho bytost je nositel prstenu.
    var ringLevel = 0
    var ringBearer: Int?
    /// Karty vyhoštěné impulsem, které jde zahrát (CR 601.3: seslat odjinud než z ruky jen s dovolením efektu).
    var playable: [PlayableExile] = []
    /// Suspendované karty v exilu a jejich časové žetony (CR 702.62a).
    var suspended: [(card: Int, time: Int)] = []
    /// Karty kouzel, která hráč seslal v tomto tahu (pro „your first / second spell each turn“).
    var castThisTurn: [Int] = []
    /// Kolik kouzel hráč seslal v minulém tahu (vlkodlaci: „if no spells were cast last turn“).
    var castLastTurn = 0
    /// Energetické žetony hráče ({E}, CR 107.14).
    var energy = 0
}

/// Karta v exilu, kterou hráč smí zahrát (impulse).
struct PlayableExile: Hashable {
    var card: Int
    var window: ImpulseWindow
    /// Kolik tahů měl hráč odehraných, když karta šla do exilu (pro „until the end of your next turn“).
    var since: Int
    var spellsOnly = false
    var free = false

    /// Po konci tahu hráče `active` už nejde zahrát.
    func expired(owner: Int, active: Int, turns: Int) -> Bool {
        switch window {
        case .thisTurn: true
        case .nextTurn: owner == active && turns > since
        case .whileExiled: false
        }
    }
}

struct StackItem {
    var uid: Int
    var controller: Int
    /// Kouzlo: index karty. `nil` = spouštěná nebo aktivovaná schopnost.
    var card: Int?
    var effects: [Effect]
    var source: Int?
    var x = 0
    var commanderSlot: Int?
    /// Protikouzlo: `uid` kouzla, na které míří.
    var counterTarget: Int?
    /// Sesláno přes flashback: po vyhodnocení do exilu.
    var exileAfter = false
    /// Kouzlo seslané lícem dolů za {3} (morph, megamorph, disguise).
    var faceDown = false
    /// Seslané jako adventure (CR 715.3): po vyhodnocení do exilu, odkud jde seslat bytost.
    var adventure = false
    /// Kopie (prepare kouzlo, CR 723.3c): po vyhodnocení nebo zrušení nikam nejde (CR 707.10a).
    var copy = false
    /// Mutate (CR 702.140): permanent, na který se bytost sloučí.
    var mutateOnto: Int?
    /// Sesláno s kickerem (CR 702.33).
    var kicked = false
}

enum Destination {
    case graveyard, exile, hand, nowhere
}

/// Výsledek jedné hry.
public struct EngineGameResult: Sendable {
    /// Sedadlo vítěze; `nil` = remíza nebo dosažení limitu tahů.
    public var winner: Int?
    /// Umístění podle sedadel (1 = vítěz; kdo zůstal u nerozhodnuté hry, dělí nejlepší místo).
    public var places: [Int]
    /// Kolikátý tah vítěze hru ukončil (u nerozhodnuté limit).
    public var turns: Int
    public var reasons: [LossReason?]
    public var manaSpent: [Int]
    public var cardsDrawn: [Int]
    public var spellsCast: [Int]
    public var playerTurns: [Int]
    /// Vyhrál kombinací dvou karet.
    public var comboWin: Bool
    /// Podle sedadel: jména karet, které engine nehraje celé a v hře se objevily (viz `GameLogEvent` s důvodem).
    public var unsupported: [[String]] = []
}
