import Foundation

// Herní engine: jedna hra Commanderu pro 2–4 hráče od zamíchání po posledního hráče u stolu.
// Všechny hráče hraje stejná AI (`EngineAI.swift`). Je to deterministický kód bez sítě:
// stejné semínko = stejná hra.
//
// Co engine hraje podle pravidel: tahy a fáze, jedna země za tah, mana ze zemí a zdrojů (barvy),
// zóna velitele s daní {2}, zásobník (kouzlo → odpovědi protikouzly → vyhodnocení od posledního),
// spouštěné schopnosti přes zásobník, boj (útočníci na hráče, blokování, first strike, double strike,
// trample, deathtouch, lifelink, flying/reach, menace, vigilance, haste, defender, indestructible),
// stavové akce (0 životů, 10 jedu, 21 zranění od velitele, lízání z prázdné knihovny), žetony,
// +1/+1 žetony, aury a vybavení, monarchu.
// Co zjednodušuje: cíle se vybírají až při vyhodnocení, priorita se předává jen kvůli protikouzlům,
// planeswalkery nejde napadnout, karty, kterým engine nerozumí, hrají jen jako tělo (viz `EngineSupport`).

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

final class EngineGame {
    var cards: [EngineCard]
    var players: [EnginePlayer]
    var battlefield: [Permanent] = []
    var stack: [StackItem] = []
    var nextId = 1
    var active = 0
    var monarch: Int?
    var finished = false
    var winner: Int?
    var comboWin = false
    /// Karty, které se vrátí na bojiště na začátku dalšího end stepu (Avacyn, Angel of Horror).
    var delayedReturns: [DelayedReturn] = []
    /// Fog: tenhle tah se bojové zranění neudělí.
    var fogged = false
    /// Je na bojišti aura nebo vybavení, které mění vrstvy hostitele (Lignify, Imprisoned in the Moon)?
    var layeredHosts = false
    /// Je na bojišti karta s omezením boje (`CombatRule`)? Bez ní se omezení vůbec nehledají.
    var combatRuleHosts = false
    /// Odstranění v reakci na útok míří jen na útočníky na tohoto hráče (`EngineInstantSpeed`).
    var removalFocus: Int?
    /// Bojový trik míří na tuhle bytost (`castCombatTricks`).
    var pumpFocus: Int?
    /// Kalkulačka boje (`CombatCalculator`): bloky zadané zvenku místo rozhodnutí AI (útočník, blokující).
    var scriptedBlocks: [(attacker: Int, blocker: Int)]?
    /// Bloky posledního boje (útočník, blokující), jak byly vyhlášené.
    var lastBlocks: [(attacker: Int, blocker: Int)] = []
    /// Hledání výhry (`WinFinder`): cíle zvolené předem podle `uid` položky zásobníku. Nenulové = za hráče rozhoduje
    /// hledání, takže engine sám nehraje ochranu ani triky. `aim` jsou cíle právě vyhodnocované položky.
    var aims: [Int: [EffectAim]]?
    var aim: [EffectAim]?
    var random: SeededRandom
    var log: [GameLogTurn]?
    /// Pořadové číslo kroku záznamu (přes všechny tahy, záhlaví tahu je taky krok, jako ve `firstLogDifference`), před kterým se uloží kopie stavu do `captured`.
    var captureBefore: Int?
    var captured: EngineGame?
    private(set) var loggedEvents = 0
    /// Jména hráčů (balíčků) do záznamu.
    let names: [String]
    /// Kolik tahů smí každý hráč odehrát, než se hra prohlásí za nerozhodnou.
    let maxTurns: Int
    private var stackGuard = 0
    /// Kouzla seslaná v tomto tahu všemi hráči (storm, CR 702.40a).
    var spellsThisTurn = 0
    /// Model druhé strany karty v `cards` (adventure, transform), aby se nepřidával pořád znovu.
    var sides: [Int: Int] = [:]
    private(set) var turnCount = 0
    /// Právě se vyhodnocují efekty (cíl se vybírá doopravdy, ne jen pro odhad): platí se ward.
    var resolvingEffects = 0
    /// Zanoření při oceňování blikání (`etbValue`).
    var flickerDepth = 0
    /// Barvy kouzla nebo zdroje schopnosti, které se právě vyhodnocuje (ochrana před barvou, `EngineProtection`).
    var resolvingColors: ManaMask = 0
    /// Hráči si před důležitými rozhodnutími (co seslat, kým a na koho útočit) zkusmo dohrají
    /// každou možnost až do svého dalšího tahu a vyberou tu, po které stojí nejlíp. Ve zkušebních
    /// kopiích je vypnuté, takže se nevětví donekonečna.
    var planning = true
    /// Jen pro testy: plánují jen tato sedadla (`nil` = všichni).
    var planners: Set<Int>?
    /// Hráči, kteří při výběru kouzla nepočítají synergie (pro srovnání v testech).
    var withoutSynergy: Set<Int> = []
    /// Trénink pilota (`EnginePilot.swift`): rozhodnutí sledovaného hráče jdou přes něj. Kopie hry ho nemají.
    var pilot: PilotSession?
    /// Skóre možností z posledního zkušebního dohrání (`bestOption`), pro zdůvodnění v tréninku.
    var lastPlanningScores: [Double] = []

    func plans(_ seat: Int) -> Bool { planning && (planners?.contains(seat) ?? true) }

    /// Souboj dvou balíčků bez velitele (Standard, Modern a další formáty na 60 karet): 20 životů,
    /// začínající hráč si v prvním tahu nelíže a mulligan stojí kartu.
    let duel: Bool
    /// Hra dvou hráčů (i Commander 1 na 1): začínající hráč si v prvním tahu nelíže.
    let twoPlayer: Bool
    /// Životy na začátku hry (podmínky typu „7 life more than your starting life total“).
    let startingLife: Int
    /// Na bojiště už přišla karta s trvalým bonusem podmíněným životy: po změně životů se bonusy přepočítají.
    var lifeStatics = false

    /// `life`: bez zadání 40 v Commanderu a 20 v souboji.
    init(
        decks: [EngineDeck], seed: UInt64, life: Int? = nil, maxTurns: Int = 25, log: Bool = false, planning: Bool = true,
        pilot: PilotSession? = nil
    ) {
        self.planning = planning
        self.pilot = pilot
        duel = decks.count == 2 && decks.allSatisfy { $0.commanders.isEmpty }
        twoPlayer = decks.count == 2
        let life = life ?? (duel ? 20 : 40)
        startingLife = life
        cards = []
        players = []
        random = SeededRandom(seed: seed)
        self.maxTurns = maxTurns
        self.log = log ? [] : nil
        names = decks.map(\.name)
        for (seat, deck) in decks.enumerated() {
            let offset = cards.count
            cards += deck.cards
            var player = EnginePlayer()
            player.life = life
            // Dvě políčka (velitel a partner) na každého hráče; výchozích 8 stačí jen pro čtyři.
            player.commanderDamage = [Int](repeating: 0, count: 2 * max(4, decks.count))
            player.commanders = deck.commanders.map { $0 + offset }
            player.commanderColorCount = deck.identity.count
            player.inCommandZone = deck.commanders.map { _ in true }
            player.commanderCasts = deck.commanders.map { _ in 0 }
            player.combos = deck.combos.map { $0.map { $0 + offset } }
            // Každý hráč má vlastní proud náhody na míchání: stejné semínko a stejné sloty = stejné pořadí,
            // ať se balíčky ostatních nebo jedna vyměněná karta mění jakkoli.
            var shuffle = SeededRandom(seed: seed &* 0x9E37_79B9 &+ UInt64(seat + 1) &* 0xD1B5_4A32_D192_ED03)
            var order = Array(deck.library.indices).shuffled(using: &shuffle)
            var hand = order.suffix(7).map { deck.library[$0] }
            // London mulligan: v Commanderu je první zdarma, každý další (v souboji každý) stojí kartu pod knihovnu.
            var mulligans = 0
            while mulligans < 2 {
                let keep = Self.keepable(hand.map { deck.cards[$0] })
                // Trénink pilota: nechat ruku / mulligan jako rozhodnutí (bez pilota stejné jako dřív).
                let decided = pilot?.mulligan(
                    seat: seat, names: decks.map(\.name), life: life, hand: hand.map { deck.cards[$0] },
                    library: deck.library.count - hand.count, mulligans: mulligans, duel: duel, aiKeep: keep
                ) ?? keep
                if decided { break }
                mulligans += 1
                order = Array(deck.library.indices).shuffled(using: &shuffle)
                hand = order.suffix(7).map { deck.library[$0] }
                let bottom = duel ? mulligans : mulligans - 1
                for _ in 0..<bottom where hand.count > 1 {
                    let drop = Self.worstCard(hand.map { deck.cards[$0] })
                    let slot = order.count - hand.count + drop
                    order.insert(order.remove(at: slot), at: 0)
                    hand.remove(at: drop)
                }
            }
            let kept = hand.count
            player.library = order.dropLast(min(kept, order.count)).map { deck.library[$0] + offset }
            player.hand = hand.map { $0 + offset }
            players.append(player)
        }
    }

    /// Kopie rozehrané hry pro zkušební dohrání tahů: bez záznamu a bez dalšího plánování.
    init(copying other: EngineGame) {
        batchFired = other.batchFired
        cards = other.cards
        players = other.players
        battlefield = other.battlefield
        stack = other.stack
        nextId = other.nextId
        active = other.active
        monarch = other.monarch
        finished = other.finished
        winner = other.winner
        comboWin = other.comboWin
        delayedReturns = other.delayedReturns
        random = other.random
        log = nil
        names = other.names
        maxTurns = other.maxTurns
        stackGuard = other.stackGuard
        spellsThisTurn = other.spellsThisTurn
        sides = other.sides
        turnCount = other.turnCount
        resolvingEffects = other.resolvingEffects
        resolvingColors = other.resolvingColors
        duel = other.duel
        twoPlayer = other.twoPlayer
        startingLife = other.startingLife
        lifeStatics = other.lifeStatics
        layeredHosts = other.layeredHosts
        combatRuleHosts = other.combatRuleHosts
        withoutSynergy = other.withoutSynergy
        aims = other.aims
        planning = false
    }

    func note(_ seat: Int?, _ text: @autoclosure () -> String) {
        guard log != nil, let last = log?.indices.last else { return }
        // Přehrání: stav hry těsně před zvoleným krokem záznamu (pro rozbor podezřelého rozhodnutí).
        if captureBefore == loggedEvents { captured = EngineGame(copying: self) }
        loggedEvents += 1
        log?[last].events.append(GameLogEvent(seat: seat, text: text()))
    }

    // MARK: - Běh hry

    /// Plánování dopředu (`EngineLookahead`) hraje kopie hry uvnitř tahu, takže se zásobník zanořuje hluboko.
    func run() -> EngineGameResult { onLargeStack { runGame() } }

    private func runGame() -> EngineGameResult {
        active = Int.random(in: 0..<players.count, using: &random)
        // Leyline (CR 103.6): po mulliganech začíná hru na bojišti.
        for seat in players.indices {
            for card in players[seat].hand where cards[card].leyline {
                players[seat].hand.removeAll { $0 == card }
                enter(card, controller: seat)
                note(seat, "začíná hru s \(cards[card].name) na bojišti")
            }
        }
        var safety = 0
        while !finished && safety < maxTurns * players.count * 2 {
            safety += 1
            if players[active].turns >= maxTurns { break }
            takeTurn(active)
            if finished { break }
            if players[active].alive && players[active].extraTurns > 0 {
                players[active].extraTurns -= 1
                continue
            }
            active = nextAlive(after: active)
        }
        return result()
    }

    /// Ruka, kterou zkušený hráč nechá: 2–5 zemí (u 6 karet 2–4) a se dvěma zeměmi něco levného nebo ramp.
    static func keepable(_ hand: [EngineCard]) -> Bool {
        let lands = hand.filter(\.isLand).count
        let spells = hand.filter { !$0.isLand }
        guard lands >= 2, lands <= (hand.count >= 7 ? 5 : 4) else { return false }
        if lands == 2 {
            return spells.contains { $0.manaValue <= 2 && ($0.isRamp || $0.manaValue <= 1) } || spells.filter { $0.manaValue <= 3 }.count >= 2
        }
        // Se třemi a víc zeměmi aspoň jedno kouzlo, které půjde zahrát brzy.
        return spells.contains { $0.manaValue <= lands + 1 }
    }

    /// Co dát pod knihovnu po mulliganu: přebytečnou zemi, jinak nejdražší kouzlo.
    static func worstCard(_ hand: [EngineCard]) -> Int {
        let lands = hand.indices.filter { hand[$0].isLand }
        if lands.count > 3, let land = lands.last { return land }
        let spells = hand.indices.filter { !hand[$0].isLand }
        return spells.max { hand[$0].manaValue < hand[$1].manaValue } ?? hand.count - 1
    }

    func nextAlive(after seat: Int) -> Int {
        var next = seat
        for _ in players.indices {
            next = (next + 1) % players.count
            if players[next].alive { return next }
        }
        return seat
    }

    var aliveCount: Int { players.filter(\.alive).count }

    /// Přijde karta teď klepnutá? I check land, když hráč neovládá zemi potřebného typu.
    func landEntersTapped(_ seat: Int, _ card: Int) -> Bool {
        let model = cards[card]
        if model.entersTapped { return true }
        guard !model.tappedUnless.isEmpty else { return false }
        return !battlefield.contains { permanent in
            permanent.controller == seat && permanent.types.contains(.land)
                && model.tappedUnless.contains { cards[permanent.card].isType($0) }
        }
    }

    func opponents(of seat: Int) -> [Int] {
        players.indices.filter { $0 != seat && players[$0].alive }
    }

    private func result() -> EngineGameResult {
        var places = players.map(\.place)
        let left = players.indices.filter { players[$0].alive }
        for seat in left { places[seat] = 1 }
        let winnerSeat = finished ? winner : nil
        return EngineGameResult(
            winner: winnerSeat, places: places,
            turns: winnerSeat.map { players[$0].turns } ?? (finished ? players.map(\.turns).max() ?? 0 : maxTurns),
            reasons: players.map(\.lossReason), manaSpent: players.map(\.manaSpent),
            cardsDrawn: players.map(\.cardsDrawn), spellsCast: players.map(\.spellsCast),
            playerTurns: players.map(\.turns), comboWin: comboWin,
            unsupported: players.map { $0.unsupported.map { cards[$0].name }.sorted() }
        )
    }

    func takeTurn(_ seat: Int) {
        players[seat].turns += 1
        for index in players.indices {
            players[index].drawnThisTurn = 0
            players[index].milledThisTurn.removeAll()
            players[index].lostLifeThisTurn = false
            players[index].damagedThisTurn = 0
            players[index].attackedWithThisTurn = 0
            players[index].createdTokenThisTurn = false
            players[index].noncreatureCastThisTurn = 0
        }
        players[seat].landsPlayed = 0
        spellsThisTurn = 0
        for index in players.indices {
            players[index].castLastTurn = players[index].castThisTurn.count
            players[index].castThisTurn.removeAll()
        }
        // Podmínky „this turn“, „during your turn“ a „can't attack unless“ se mění se začátkem tahu.
        if battlefield.contains(where: { permanent in
            cards[permanent.card].attackUnless != nil
                || cards[permanent.card].anthems.contains { $0.minNoncreatureCasts != nil || $0.yourTurnOnly || $0.general != nil }
        }) { refreshStatics() }
        if let count = log?.count {
            if captureBefore == loggedEvents { captured = EngineGame(copying: self) }
            loggedEvents += 1
            log?.append(GameLogTurn(id: count, number: players[seat].turns, seat: seat, lives: players.map(\.life), events: []))
        }
        for index in battlefield.indices where battlefield[index].goadedBy == seat {
            battlefield[index].goadedBy = nil
        }
        if battlefield.contains(where: { $0.untilNextTurn.contains { $0.seat == seat } }) {
            for index in battlefield.indices { battlefield[index].untilNextTurn.removeAll { $0.seat == seat } }
            refreshStatics()
        }
        for index in battlefield.indices where battlefield[index].controller == seat {
            if let lock = battlefield[index].lockedBy, self.index(of: lock) != nil {
                // Zamčená bytost zůstává klepnutá.
            } else if cards[battlefield[index].card].noUntap {
                // Zůstává klepnutý (jen untap efektem).
            } else if battlefield[index].stunned {
                battlefield[index].stunned = false
            } else {
                battlefield[index].tapped = false
            }
            battlefield[index].sick = false
            battlefield[index].usedAbility = false
        }
        for index in battlefield.indices where battlefield[index].controller != seat && cards[battlefield[index].card].untapsEachUntap {
            if !battlefield[index].stunned { battlefield[index].tapped = false }
        }
        trigger(.upkeep, of: seat)
        triggerAll(.eachUpkeep, opponents: .opponentUpkeep, active: seat)
        resolveStack()
        tickSuspended(seat)
        if !(twoPlayer && turnCount == 0) {
            trigger(.drawStep, of: seat)
            resolveStack()
            let before = players[seat].hand.count
            draw(seat, 1, drawStep: true)
            if let card = players[seat].hand.last, players[seat].hand.count > before { note(seat, "lízne \(cards[card].name)") }
        }
        refreshStatics()
        snapshotTurn()
        turnCount += 1
        advanceSagas(seat)
        resolveStack()
        checkState()
        guard !finished, players[seat].alive else { return endTurn() }
        finishTurn(seat, from: .precombatMain)
    }

    enum TurnStep: Int, Comparable {
        case precombatMain, combat, postcombatMain

        static func < (lhs: TurnStep, rhs: TurnStep) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Zbytek tahu od dané fáze (i ve zkušební kopii uprostřed tahu).
    func finishTurn(_ seat: Int, from step: TurnStep) {
        func going() -> Bool { !finished && players[seat].alive }
        if step <= .precombatMain, going() {
            trigger(.precombatMain, of: seat)
            resolveStack()
            mainPhase(seat, precombat: true)
            clearFloating()
        }
        if step <= .combat, going() {
            trigger(.beginCombat, of: seat)
            returnCombatPhoenixes(seat)
            resolveStack()
            if going() { combat(seat) }
        }
        clearFloating()
        if going() {
            trigger(.postcombatMain, of: seat)
            resolveStack()
        }
        if going() { mainPhase(seat, precombat: false) }
        if going() {
            returnDelayed()
            trigger(.endStep, of: seat)
            triggerAll(.eachEndStep, opponents: .opponentEndStep, active: seat)
            if monarch == seat { draw(seat, 1) }
            resolveStack()
        }
        endTurn()
    }

    /// Hraje další tahy, dokud není znovu na tahu `seat` (nebo hra neskončí).
    func playOn(until seat: Int) {
        var safety = 0
        while !finished && safety < players.count * 2 {
            safety += 1
            if players[active].alive && players[active].extraTurns > 0 {
                players[active].extraTurns -= 1
            } else {
                active = nextAlive(after: active)
            }
            if active == seat || players[active].turns >= maxTurns { return }
            takeTurn(active)
        }
    }

    /// Ságy: v každém dalším tahu další kapitola, po poslední se obětují.
    private func advanceSagas(_ seat: Int) {
        var finishedSagas: [Int] = []
        for index in battlefield.indices where battlefield[index].controller == seat {
            let chapters = cards[battlefield[index].card].chapters
            guard !chapters.isEmpty else { continue }
            battlefield[index].loyalty += 1
            let chapter = battlefield[index].loyalty
            if chapter < chapters.count { push(chapters[chapter], controller: seat, source: battlefield[index].id) }
            if chapter >= chapters.count - 1 { finishedSagas.append(battlefield[index].id) }
        }
        resolveStack()
        for id in finishedSagas { sacrifice(id) }
    }

    func endTurn() {
        let seat = active
        respondAtEndOfTurn()
        for permanent in battlefield where permanent.exileAtEnd { remove(permanent.id, to: permanent.isToken ? .nowhere : .exile) }
        for permanent in battlefield where permanent.sacrificeAtEndStep { remove(permanent.id, to: .graveyard) }
        if players[seat].alive {
            let unlimited = battlefield.contains { $0.controller == seat && cards[$0.card].noMaxHandSize }
            while !unlimited && players[seat].hand.count > 7 { discard(seat, 1) }
        }
        for index in battlefield.indices {
            battlefield[index].damage = 0
            battlefield[index].deathtouched = false
            battlefield[index].tempPower = 0
            battlefield[index].tempToughness = 0
            battlefield[index].tempKeywords = []
            battlefield[index].tempSetPower = nil
            battlefield[index].tempSetToughness = nil
            battlefield[index].tempLostAbilities = false
            battlefield[index].protection = cards[battlefield[index].card].protectionColors
            battlefield[index].regenShields = 0
            battlefield[index].triggeredThisTurn = []
        }
        endThemeEffects()
        for owner in players.indices where !players[owner].playable.isEmpty {
            let turns = players[owner].turns
            players[owner].playable.removeAll { $0.expired(owner: owner, active: seat, turns: turns) }
        }
        clearFloating()
        checkState()
    }

    private func clearFloating() {
        for seat in players.indices { players[seat].floating.removeAll(keepingCapacity: true) }
    }

    // MARK: - Karty a zóny

    /// `drawStep`: první líznutí v kroku lízání (Notion Thief ho nenahrazuje). `replacedBy`: Notion Thiefy, které už
    /// tohle líznutí jednou nahradily (CR 614.5: náhrada se na stejnou událost ani na její náhradu znovu neuplatní;
    /// bez toho by se dva Thiefy u různých hráčů přehazovaly donekonečna).
    func draw(_ seat: Int, _ count: Int, drawStep: Bool = false, replacedBy: Set<Int> = []) {
        guard players[seat].alive else { return }
        var drawn = 0
        for number in 0..<max(0, count) {
            // Notion Thief: „if an opponent would draw a card except the first one they draw in each of their draw steps,
            // instead that player skips that draw and you draw a card“ (náhradní efekt, CR 614).
            if !(drawStep && number == 0),
               let thief = battlefield.first(where: {
                   $0.controller != seat && players[$0.controller].alive && cards[$0.card].stealsDraws && !replacedBy.contains($0.id)
               }) {
                note(thief.controller, "\(cards[thief.card].name): lízne místo soupeře")
                draw(thief.controller, 1, replacedBy: replacedBy.union([thief.id]))
                continue
            }
            drawn += 1
            guard let card = players[seat].library.popLast() else {
                eliminate(seat, .decked)
                return
            }
            players[seat].hand.append(card)
            players[seat].cardsDrawn += 1
            if cards[card].support == .none && !cards[card].isLand { touch(seat, card) }
        }
        let before = players[seat].drawnThisTurn
        players[seat].drawnThisTurn += max(0, drawn)
        if before < 2 && players[seat].drawnThisTurn >= 2 { trigger(.secondDraw, of: seat) }
        if drawn > 0 {
            trigger(.drawCard, of: seat)
            triggerOpponents(.opponentDraws, of: seat, times: drawn)
        }
    }

    func gainLife(_ seat: Int, _ amount: Int) {
        guard amount > 0, players[seat].alive else { return }
        var amount = amount
        for permanent in battlefield where permanent.controller == seat {
            amount += cards[permanent.card].lifeBonus
        }
        for permanent in battlefield where permanent.controller == seat && cards[permanent.card].lifeDoubler {
            amount *= 2
        }
        players[seat].life += min(amount, 1000)
        if lifeStatics { refreshStatics() }
        trigger(.gainLife, of: seat)
    }

    /// Zahodí karty, které hráč potřebuje nejmíň: přebytečné země, jinak nejdražší kartu.
    func discard(_ seat: Int, _ count: Int) {
        for _ in 0..<count {
            guard !players[seat].hand.isEmpty else { return }
            let hand = players[seat].hand
            let landsInHand = hand.filter { cards[$0].isLand }.count
            let landsInPlay = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            var pick = 0
            if landsInHand > 1 && landsInPlay + landsInHand > 7, let land = hand.firstIndex(where: { cards[$0].isLand }) {
                pick = land
            } else {
                var worst = -1
                for (index, card) in hand.enumerated() where !cards[card].isLand && cards[card].manaValue > worst {
                    worst = cards[card].manaValue
                    pick = index
                }
            }
            note(seat, "odhazuje \(cards[players[seat].hand[pick]].name)")
            players[seat].graveyard.append(players[seat].hand.remove(at: pick))
            discarded(seat)
        }
    }

    /// Do záznamu: ruce, stůl a země všech hráčů na začátku tahu (po líznutí).
    private func snapshotTurn() {
        guard let last = log?.indices.last else { return }
        log?[last].hands = players.map { $0.alive ? $0.hand.map { cards[$0].name } : [] }
        log?[last].boards = players.indices.map { seat in
            battlefield.filter { $0.controller == seat && !$0.types.contains(.land) }.map { permanent in
                let name = cards[permanent.card].name
                return permanent.isCreature ? "\(name) \(permanent.power)/\(permanent.toughness)" : name
            }
        }
        log?[last].lands = players.indices.map { seat in
            battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
        }
    }

    func index(of id: Int) -> Int? {
        battlefield.firstIndex { $0.id == id }
    }

    /// Permanent přijde na bojiště: spouštěče příchodu, landfall, kombinace.
    @discardableResult
    func enter(
        _ card: Int, controller: Int, owner: Int? = nil, tapped: Bool = false, commanderSlot: Int? = nil,
        token: Bool = false, x: Int = 0, attachTo: Int? = nil
    ) -> Int {
        var card = card
        let printed = card
        if token { players[controller].createdTokenThisTurn = true }
        if let source = cards[card].clone {
            // Klon: kopie nejsilnějšího vhodného permanentu; bez něj přijde jako 0/0 a hned umře.
            if let copy = cloneTarget(controller, source) {
                cards.append(cards[copy.card])
                card = cards.count - 1
                cards[card].cascade = false
                cards[card].clone = nil
            }
        }
        let model = cards[card]
        if !token { touch(controller, printed) }
        var permanent = Permanent(
            id: nextId, card: card, owner: owner ?? controller, controller: controller, types: model.types,
            basePower: model.power, baseToughness: model.toughness, baseKeywords: model.keywords, mana: model.mana
        )
        nextId += 1
        permanent.isToken = token
        permanent.commanderSlot = commanderSlot
        permanent.sacForMana = model.sacrificeForMana
        permanent.protection = model.protectionColors
        permanent.tapped = tapped || landEntersTapped(controller, card)
        if printed != card { permanent.printed = printed }
        if model.isCreature, battlefield.contains(where: { $0.controller != controller && cards[$0.card].opponentsEnterTapped }) {
            permanent.tapped = true
        }
        permanent.loyalty = model.chapters.isEmpty ? model.loyalty : 0
        permanent.attachedTo = attachTo
        if model.choosesCreatureType { permanent.chosenType = favoriteCreatureType(controller) }
        if entersTappedByEffect(permanent, controller: controller) { permanent.tapped = true }
        permanent.counters -= model.enterMinusCounters
        if printed != card, cards[printed].cloneCounters > 0 { permanent.counters += cards[printed].cloneCounters }
        permanent.named = model.enterNamed
        if let counters = model.enterCounters {
            permanent.counters += boostedCounters(amountValue(counters, x: x, controller: controller), controller: controller, creature: permanent.isCreature)
        }
        if model.isCreature {
            for other in battlefield where other.controller == controller {
                guard let tribe = cards[other.card].tribeEnterBonus, model.isType(tribe) else { continue }
                let already = battlefield.filter { $0.controller == controller && $0.isCreature && cards[$0.card].isType(tribe) }.count
                permanent.counters += boostedCounters(already, controller: controller, creature: true)
            }
            // Dearly Departed: „as long as ~ is in your graveyard, each Human creature you control enters with an additional +1/+1 counter“.
            for dead in players[controller].graveyard {
                guard let tribe = cards[dead].graveyardEnterCounter, model.isType(tribe) else { continue }
                permanent.counters += boostedCounters(1, controller: controller, creature: true)
            }
        }
        applyEnterBonuses(&permanent, controller: controller)
        if !lifeStatics, model.anthems.contains(where: { $0.minLife != nil || $0.lifeAboveStart != nil }) { lifeStatics = true }
        battlefield.append(permanent)
        let id = permanent.id
        refreshStatics()
        // Žetony, se kterými bytost přichází, se taky „pokládají“ (pravidlo 122.6).
        if permanent.isCreature && permanent.counters > 0 { countersPut(on: permanent, permanent.counters) }
        if printed != card {
            note(controller, "\(cards[printed].name) přichází jako kopie \(model.name)")
        } else {
            note(controller, model.isLand ? "země \(model.name)" : "na bojiště přichází \(model.name)")
        }
        if !token { pilot?.played(self, card: printed, seat: controller, how: model.isLand ? "hraje zemi" : "dává na bojiště") }
        push(model.effects(.etb), controller: controller, source: id, x: x)
        if !model.chapters.isEmpty { push(model.chapters[0], controller: controller, source: id) }
        if model.isLand { trigger(.landfall, of: controller) }
        if model.isCreature {
            for other in battlefield where other.controller == controller && other.id != id {
                let source = cards[other.card]
                guard let effects = source.triggers[.creatureEnters] else { continue }
                if let filter = source.entersFilter, !model.isType(filter) { continue }
                push(effects, controller: controller, source: other.id)
            }
        }
        if let entered = battlefield.first(where: { $0.id == id }) { watch(.enters, entered) }
        if model.types.contains(.artifact) { trigger(.artifactEnters, of: controller, except: id) }
        if model.types.contains(.enchantment) { trigger(.enchantmentEnters, of: controller, except: id) }
        checkCombo(controller, resolved: nil)
        return id
    }

    /// Spouštěče „one or more …“, které už v téhle události (vyhodnocení, stavové akce, útok) proběhly (CR 603.2c).
    var batchFired: Set<Int> = []

    /// Obětování (CR 701.21): spustí „whenever you sacrifice …“ (dívá se zpět v čase, CR 603.10a) a jde do hřbitova.
    func sacrifice(_ id: Int) {
        guard let permanent = battlefield.first(where: { $0.id == id }) else { return }
        watch(.sacrificed, permanent)
        remove(id, to: .graveyard)
    }

    /// Zničení (ne obětování, ne exil): štít regenerace ho nahradí (CR 701.19a). Vrací, jestli permanent opravdu odešel.
    @discardableResult
    func destroy(_ id: Int) -> Bool {
        // Shield žeton (CR 122.1c): místo zničení se sundá.
        if useShield(id) { return false }
        guard let index = index(of: id) else { return false }
        if battlefield[index].regenShields > 0 {
            battlefield[index].regenShields -= 1
            battlefield[index].damage = 0
            battlefield[index].deathtouched = false
            battlefield[index].tapped = true
            battlefield[index].attacking = nil
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
            for other in battlefield.indices { battlefield[other].blockedBy.removeAll { $0 == id } }
            note(battlefield[index].controller, "\(cards[battlefield[index].card].name) se regeneruje")
            return false
        }
        remove(id, to: .graveyard)
        return true
    }

    /// Odpovídá permanent filtru spouštěče nebo nákladu (typ, podtyp, token)?
    func matches(_ filter: PermanentFilter, _ permanent: Permanent) -> Bool {
        if permanent.emblem { return false }
        let model = cards[permanent.card]
        if filter.any {
            let typeHit = !filter.types.isDisjoint(with: permanent.types)
            let subtypeHit = filter.subtypes.contains(where: model.isType)
            if !(filter.types.isEmpty && filter.subtypes.isEmpty) && !typeHit && !subtypeHit { return false }
        } else {
            if !permanent.types.isSuperset(of: filter.types) { return false }
            if !filter.subtypes.allSatisfy(model.isType) { return false }
        }
        if filter.nontoken && permanent.isToken { return false }
        if filter.tokenOnly && !permanent.isToken { return false }
        if filter.legendary && !cards[permanent.card].legendary { return false }
        if filter.historic && !(cards[permanent.card].legendary || permanent.types.contains(.artifact) || cards[permanent.card].subtypes.contains("saga")) {
            return false
        }
        if filter.commander && permanent.commanderSlot == nil { return false }
        if let maximum = filter.maxValue, cards[permanent.card].manaValue > maximum { return false }
        if !filter.keywords.isEmpty && !permanent.keywords.isSuperset(of: filter.keywords) { return false }
        if let minimum = filter.minValue, permanent.isToken || cards[permanent.card].manaValue < minimum { return false }
        if filter.colors != 0 && cards[permanent.card].colors & filter.colors == 0 { return false }
        if filter.countersOnly && permanent.counters <= 0 { return false }
        if let power = filter.exactPower, permanent.power != power { return false }
        if let toughness = filter.exactToughness, permanent.toughness != toughness { return false }
        if filter.excludedSubtypes.contains(where: model.isType) || !filter.excludedTypes.isDisjoint(with: permanent.types) { return false }
        return true
    }

    /// Obecné spouštěče (`Watch`) ostatních permanentů na událost `permanent`u.
    func watch(_ event: Watch.Event, _ permanent: Permanent) {
        for other in battlefield where players[other.controller].alive {
            for (number, watch) in cards[other.card].watches.enumerated() where watch.event == event {
                if watch.selfOnly {
                    guard other.id == permanent.id else { continue }
                } else {
                    if watch.filter.other && other.id == permanent.id { continue }
                    var filter = watch.filter
                    if filter.subtypes == [chosenTypeMarker] {
                        guard let chosen = other.chosenType else { continue }
                        filter.subtypes = [chosen]
                    }
                    guard matches(filter, permanent) else { continue }
                    switch watch.whose {
                    case .you: if permanent.controller != other.controller { continue }
                    case .opponent: if permanent.controller == other.controller { continue }
                    case .any: break
                    }
                }
                if watch.batch && !batchFired.insert(other.id * 64 + number).inserted { continue }
                if watch.oncePerTurn {
                    guard let index = index(of: other.id), battlefield[index].triggeredThisTurn.insert(number).inserted else { continue }
                }
                let x = watch.x.map { $0 == .power ? max(0, permanent.power) : max(0, permanent.toughness) } ?? 0
                push(watch.effects, controller: other.controller, source: watch.eventSource ? permanent.id : other.id, x: x)
            }
        }
    }

    /// Permanent opustí bojiště. Velitel jde do zóny velitele, žeton zmizí, umírající bytost spustí „dies“.
    func remove(_ id: Int, to destination: Destination) {
        guard let position = index(of: id) else { return }
        // Unearth (CR 702.84a): kdyby odcházela jinam než do exilu, jde do exilu.
        var destination = battlefield[position].exileAtEnd && !battlefield[position].isToken ? .exile : destination
        // Nahrazení umření (Kalitas, Lorcan): místo hřbitova exil, případně efekt pro ovladatele nahrazení.
        if destination == .graveyard, let replaced = deathReplacement(for: battlefield[position]) {
            destination = .exile
            if !replaced.effects.isEmpty { push(replaced.effects, controller: replaced.controller, source: nil) }
        }
        let permanent = battlefield.remove(at: position)
        let model = cards[permanent.card]
        note(permanent.controller, "z bojiště odchází \(model.name)")
        defer {
            for held in permanent.holding where players[held.seat].alive {
                enter(held.card, controller: held.seat)
                note(held.seat, "vrací se \(cards[held.card].name)")
            }
        }
        var orphans: [Int] = []
        for index in battlefield.indices where battlefield[index].attachedTo == id {
            if destination == .graveyard && permanent.isCreature {
                push(cards[battlefield[index].card].effects(.hostDies), controller: battlefield[index].controller, source: battlefield[index].id)
            }
            battlefield[index].attachedTo = nil
            if cards[battlefield[index].card].isAura { orphans.append(battlefield[index].id) }
        }
        if !permanent.isToken, players[permanent.owner].alive {
            if let slot = permanent.commanderSlot {
                players[permanent.owner].inCommandZone[slot] = true
            } else {
                switch destination {
                case .graveyard: players[permanent.owner].graveyard.append(permanent.printed ?? permanent.card)
                case .hand: players[permanent.owner].hand.append(permanent.printed ?? permanent.card)
                case .exile, .nowhere: break
                }
            }
        }
        // Sloučený permanent (mutate): ostatní jeho karty jdou do téže zóny (CR 725.4), i když je nahoře token.
        if players[permanent.owner].alive {
            switch destination {
            case .graveyard: players[permanent.owner].graveyard += permanent.mergedCards
            case .hand: players[permanent.owner].hand += permanent.mergedCards
            case .exile, .nowhere: break
            }
        }
        if destination == .graveyard && permanent.isCreature && permanent.commanderSlot != nil {
            for other in battlefield where other.controller != permanent.controller && players[other.controller].alive {
                if let effects = cards[other.card].triggers[.opponentCommanderDies] { push(effects, controller: other.controller, source: other.id) }
            }
        }
        if destination == .graveyard { watch(.dies, permanent) }
        watch(.leaves, permanent)
        if !model.leavesEffects.isEmpty, players[permanent.controller].alive {
            push(model.leavesEffects, controller: permanent.controller, source: nil)
        }
        if destination == .graveyard && permanent.isCreature && model.effects(.dies).contains(.tuckSelf), !permanent.isToken,
           let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
            // „Put it on the bottom of its owner's library“: karta z hřbitova dospod knihovny.
            players[permanent.owner].library.insert(players[permanent.owner].graveyard.remove(at: position), at: 0)
        }
        if destination == .graveyard && permanent.isCreature && players[permanent.controller].alive {
            push(model.effects(.dies), controller: permanent.controller, source: nil)
            for other in battlefield where other.controller == permanent.controller {
                let source = cards[other.card]
                guard let effects = source.triggers[.creatureDies] else { continue }
                if let filter = source.diesFilter, !model.isType(filter) { continue }
                // X spouštěče = síla umírající bytosti (Kresh: „where X is that creature's power“).
                push(effects, controller: permanent.controller, source: other.id, x: max(0, permanent.power))
            }
            // Avacyn, Angel of Horror: karta se vrátí na začátku dalšího end stepu pod kontrolu hráče s Avacyn.
            if !permanent.isToken, permanent.commanderSlot == nil,
               model.returnsDying || battlefield.contains(where: { $0.controller == permanent.controller && cards[$0.card].returnsDying }),
               let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
                players[permanent.owner].graveyard.remove(at: position)
                delayedReturns.append(DelayedReturn(card: permanent.printed ?? permanent.card, seat: permanent.controller))
            }
            // Persist (bez -1/-1 žetonu) a undying (bez +1/+1 žetonu): vrátí se s žetonem.
            let back = !permanent.isToken && permanent.commanderSlot == nil
                && (permanent.baseKeywords.contains(.persist) && permanent.counters >= 0
                    || permanent.baseKeywords.contains(.undying) && permanent.counters <= 0)
            if back, let position = players[permanent.owner].graveyard.lastIndex(of: permanent.printed ?? permanent.card) {
                players[permanent.owner].graveyard.remove(at: position)
                let returned = enter(permanent.printed ?? permanent.card, controller: permanent.owner)
                if let index = index(of: returned) { battlefield[index].counters = permanent.baseKeywords.contains(.persist) ? -1 : 1 }
                refreshStatics()
            }
        }
        for orphan in orphans { remove(orphan, to: .graveyard) }
        refreshStatics()
    }

    /// Trvalé bonusy: lordi a připojené aury a vybavení. Volá se po každé změně bojiště.
    /// Oddanost (CR 700.5): barevné symboly v manových cenách permanentů hráče, které mají některou z barev
    /// (hybridní symbol jednou).
    func devotion(_ seat: Int, to colors: ManaMask) -> Int {
        battlefield.filter { $0.controller == seat && !$0.faceDown && !$0.emblem }.reduce(0) { sum, permanent in
            sum + cards[permanent.printed ?? permanent.card].cost.colored.filter { $0 & colors != 0 }.count
        }
    }

    func refreshStatics() {
        // Bůh je bytost, jen když má hráč dost oddanosti (CR 700.5, 205.1b).
        for index in battlefield.indices {
            guard let god = cards[battlefield[index].card].devotionCreature else { continue }
            if devotion(battlefield[index].controller, to: god.colors) >= god.minimum {
                battlefield[index].types.insert(.creature)
            } else {
                battlefield[index].types.remove(.creature)
            }
        }
        for index in battlefield.indices {
            battlefield[index].bonusPower = 0
            battlefield[index].bonusToughness = 0
            battlefield[index].bonusKeywords = []
            battlefield[index].lostKeywords = []
            battlefield[index].tappedKeywords = []
            battlefield[index].untappedKeywords = []
            battlefield[index].bonusMana = []
            battlefield[index].pacified = false
            battlefield[index].attackLocked = false
            battlefield[index].blockLocked = false
            battlefield[index].bonusWard = 0
            for held in battlefield[index].untilNextTurn {
                battlefield[index].bonusPower -= held.hold.power
                battlefield[index].bonusToughness -= held.hold.toughness
                if held.hold.pacify { battlefield[index].pacified = true }
            }
        }
        // Anger: „as long as ~ is in your graveyard and you control a Mountain, creatures you control have haste“.
        for seat in players.indices where players[seat].alive {
            for dead in players[seat].graveyard {
                guard let grant = cards[dead].graveyardGrant else { continue }
                if let land = grant.needsLand, !battlefield.contains(where: { $0.controller == seat && cards[$0.card].isType(land) }) { continue }
                for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].isCreature {
                    battlefield[index].bonusKeywords.formUnion(grant.keywords)
                }
            }
        }
        // Vrstvy 4, 6 a 7b (CR 613): aury a vybavení, které hostiteli nastaví základní sílu, vezmou schopnosti
        // nebo z něj udělají zemi. Spočítá se dřív než ostatní statické efekty, aby bytost bez schopností nedávala bonusy.
        if layeredHosts {
            for index in battlefield.indices {
                battlefield[index].setPower = nil
                battlefield[index].setToughness = nil
                battlefield[index].lostAbilities = false
                battlefield[index].imprisoned = false
            }
        }
        layeredHosts = false
        for source in battlefield.indices {
            guard let host = battlefield[source].attachedTo, let attach = cards[battlefield[source].card].attach,
                  attach.basePower != nil || attach.baseToughness != nil || attach.losesAbilities || attach.imprison,
                  let index = index(of: host) else { continue }
            layeredHosts = true
            if let power = attach.basePower { battlefield[index].setPower = power }
            if let toughness = attach.baseToughness { battlefield[index].setToughness = toughness }
            if attach.losesAbilities { battlefield[index].lostAbilities = true }
            if attach.imprison { battlefield[index].imprisoned = true }
        }
        combatRuleHosts = battlefield.contains { !cards[$0.card].combatRules.isEmpty }
        refreshAttackLocks()
        for source in battlefield.indices where cards[battlefield[source].card].hasStatics && !battlefield[source].abilitiesLost {
            let permanent = battlefield[source]
            let model = cards[permanent.card]
            for anthem in model.anthems {
                let seat = permanent.controller
                if let minimum = anthem.minLife, players[seat].life < minimum { continue }
                if let above = anthem.lifeAboveStart, players[seat].life < startingLife + above { continue }
                if anthem.needsCommander && !battlefield.contains(where: { $0.controller == seat && $0.commanderSlot != nil }) { continue }
                if let what = anthem.minCount {
                    var have = count(what, for: seat)
                    if anthem.minCountOthers, case .permanents(let filter) = what, matches(filter, permanent) { have -= 1 }
                    if have < anthem.minCountValue { continue }
                }
                if let casts = anthem.minNoncreatureCasts, players[seat].noncreatureCastThisTurn < casts { continue }
                if anthem.yourTurnOnly && active != seat { continue }
                if let general = anthem.general, !allows(general, seat: seat) { continue }
                if let state = anthem.sourceState, !sourceIs(state, permanent) { continue }
                for index in battlefield.indices where battlefield[index].isCreature {
                    switch anthem.scope {
                    case .yours: if battlefield[index].controller != seat { continue }
                    case .opponents: if battlefield[index].controller == seat { continue }
                    case .all: break
                    }
                    if anthem.othersOnly && index == source { continue }
                    if anthem.selfOnly && index != source { continue }
                    if anthem.flyingOnly && !battlefield[index].keywords.contains(.flying) { continue }
                    if anthem.tokensOnly && !battlefield[index].isToken { continue }
                    if anthem.attackingOnly && battlefield[index].attacking == nil { continue }
                    if anthem.colorlessOnly && cards[battlefield[index].card].colors & ManaBit.anyColor != 0 { continue }
                    if let kind = anthem.kind, !matches(kind, battlefield[index]) { continue }
                    if anthem.countersOnly && battlefield[index].counters <= 0 { continue }
                    if var subtype = anthem.subtype {
                        if subtype == chosenTypeMarker {
                            guard let chosen = permanent.chosenType else { continue }
                            subtype = chosen
                        }
                        if !cards[battlefield[index].card].isType(subtype) { continue }
                    }
                    if anthem.tappedOnly {
                        battlefield[index].tappedKeywords.formUnion(anthem.keywords)
                        continue
                    }
                    if anthem.untappedOnly {
                        battlefield[index].untappedKeywords.formUnion(anthem.keywords)
                        continue
                    }
                    if let mana = anthem.mana, battlefield[index].mana.isEmpty { battlefield[index].bonusMana = [mana] }
                if battlefield[index].imprisoned { continue }
                    if let ward = anthem.ward { battlefield[index].bonusWard = max(battlefield[index].bonusWard, ward) }
                    battlefield[index].bonusPower += anthem.power
                    battlefield[index].bonusToughness += anthem.toughness
                    battlefield[index].bonusKeywords.formUnion(anthem.keywords)
                    battlefield[index].lostKeywords.formUnion(anthem.removesKeywords)
                }
            }
            if let name = model.namedScaling, permanent.isCreature {
                let value = permanent.named[name] ?? 0
                battlefield[source].bonusPower += value
                battlefield[source].bonusToughness += value
            }
            if let scaling = model.scaling, permanent.isCreature {
                var number = count(scaling.count, for: permanent.controller)
                // „For each other …“: zdroj sám se nepočítá.
                switch scaling.count {
                case .permanents(let filter), .allPermanents(let filter):
                    if filter.other && matches(filter, permanent) { number -= 1 }
                default: break
                }
                let value = scaling.multiplier * number
                if scaling.power { battlefield[source].bonusPower += value }
                if scaling.toughness { battlefield[source].bonusToughness += value }
            }
            if let attach = model.attach, let host = permanent.attachedTo, let index = index(of: host) {
                battlefield[index].bonusPower += attach.power
                battlefield[index].bonusToughness += attach.toughness
                battlefield[index].bonusKeywords.formUnion(attach.keywords)
                if battlefield[index].mana.isEmpty || battlefield[index].imprisoned { battlefield[index].bonusMana += attach.mana }
                if attach.pacify { battlefield[index].pacified = true }
            }
        }
    }

    // MARK: - Mana

    func availableMana(_ seat: Int, excluding sourceID: Int? = nil) -> [ManaAvailable] {
        var units: [ManaAvailable] = []
        for (index, mask) in players[seat].floating.enumerated() {
            units.append(ManaAvailable(mask: mask, source: -1 - index))
        }
        for (index, permanent) in battlefield.enumerated()
        where permanent.controller == seat && permanent.id != sourceID && !permanent.tapped {
            if permanent.isCreature && !permanent.canAct { continue }
            // Bez vlastních schopností (Imprisoned in the Moon) jen mana, kterou dává aura.
            for mask in permanent.mana.isEmpty || permanent.abilitiesLost ? permanent.bonusMana : permanent.mana {
                units.append(ManaAvailable(mask: mask, source: index))
            }
        }
        return units
    }

    /// Náklad kouzla po slevách z permanentů hráče (snižuje se jen obecná mana).
    func spellCost(_ seat: Int, _ card: Int, fromHand: Bool, convoke: Bool = true) -> EngineCost {
        var cost = cards[card].cost
        if cards[card].freeWithCommander, battlefield.contains(where: { $0.controller == seat && $0.commanderSlot != nil }) {
            return EngineCost()
        }
        guard cost.generic > 0 else { return cost }
        cost.generic = max(0, cost.generic - selfReduction(seat, cards[card]))
        for permanent in battlefield where permanent.controller == seat {
            for reduction in cards[permanent.card].costReductions where reduction.applies(to: cards[card], fromHand: fromHand) {
                cost.generic = max(0, cost.generic - reduction.amount)
            }
        }
        if convoke && cards[card].convoke { cost.generic -= min(cost.generic, convokers(seat).count) }
        return cost
    }

    /// Bytosti, které můžou zaplatit za kouzlo s convoke: odklepnuté, které nedávají manu, od nejslabší.
    func convokers(_ seat: Int) -> [Int] {
        battlefield.filter { $0.controller == seat && $0.isCreature && !$0.tapped && $0.mana.isEmpty }
            .sorted { threat($0) < threat($1) }.map(\.id)
    }

    /// Co klon zkopíruje: nejsilnější vhodný permanent (bez legend vlastního hráče, aby neumřely pravidlem legend).
    func cloneTarget(_ seat: Int, _ source: CloneSource) -> Permanent? {
        battlefield.filter { permanent in
            if cards[permanent.card].legendary && permanent.controller == seat { return false }
            switch source {
            case .creature: return permanent.isCreature
            case .opponentCreature: return permanent.isCreature && permanent.controller != seat
            case .ownCreature: return permanent.isCreature && permanent.controller == seat
            case .artifactOrCreature: return permanent.isCreature || permanent.types.contains(.artifact)
            case .artifact: return permanent.types.contains(.artifact)
            }
        }.max { threat($0) < threat($1) }
    }

    func canPay(_ seat: Int, _ cost: EngineCost, extra: Int = 0, excluding sourceID: Int? = nil) -> Bool {
        enginePayment(cost, extra: extra, units: availableMana(seat, excluding: sourceID)) != nil
    }

    @discardableResult
    func pay(_ seat: Int, _ cost: EngineCost, extra: Int = 0, excluding sourceID: Int? = nil) -> Bool {
        let units = availableMana(seat, excluding: sourceID)
        guard let used = enginePayment(cost, extra: extra, units: units) else { return false }
        var usedUnits = [Bool](repeating: false, count: units.count)
        var tappedSources = Set<Int>()
        for unit in used {
            usedUnits[unit] = true
            if units[unit].source >= 0 { tappedSources.insert(units[unit].source) }
        }
        var floating: [ManaMask] = []
        for (index, unit) in units.enumerated() where !usedUnits[index] {
            // Zbytek ze zásoby zůstává; z klepnutého zdroje s víc jednotkami (Sol Ring) přebytek do zásoby.
            if unit.source < 0 || tappedSources.contains(unit.source) { floating.append(unit.mask) }
        }
        players[seat].floating = floating
        var sacrificed: [Int] = []
        for source in tappedSources {
            battlefield[source].tapped = true
            if battlefield[source].sacForMana { sacrificed.append(battlefield[source].id) }
        }
        for id in sacrificed { sacrifice(id) }
        players[seat].manaSpent += used.count
        return true
    }

    /// Karta, kterou engine nehraje celou, právě ovlivňuje hru: zapíše se k hráči a do záznamu i s důvodem.
    func touch(_ seat: Int, _ card: Int) {
        let model = cards[card]
        guard model.support != .full, players[seat].unsupported.insert(card).inserted else { return }
        let reason = model.unread.first.map { "nehraje: „\($0.prefix(120))“" } ?? "karta nemá efekt, kterému by engine rozuměl"
        note(seat, "⚠︎ \(model.name) \(model.support == .none ? "v simulaci nic nedělá" : "hraje jen zčásti"), \(reason)")
    }

    // MARK: - Zásobník

    func push(_ effects: [Effect], controller: Int, source: Int?, x: Int = 0) {
        guard !effects.isEmpty, players[controller].alive else { return }
        // Permanent bez schopností (vrstva 6) nespouští vlastní spouštěné schopnosti.
        if layeredHosts, let source, let permanent = battlefield.first(where: { $0.id == source }), permanent.abilitiesLost { return }
        stack.append(StackItem(uid: nextId, controller: controller, card: nil, effects: effects, source: source, x: x))
        nextId += 1
    }

    /// Spouštěče daného druhu na všech permanentech hráče.
    /// Spouštěče všech hráčů na krok aktivního hráče: `each` u každého, `opponents` jen u jeho soupeřů.
    func triggerAll(_ each: TriggerEvent, opponents: TriggerEvent, active: Int) {
        for permanent in battlefield where players[permanent.controller].alive {
            let model = cards[permanent.card]
            if let effects = model.triggers[each] { push(effects, controller: permanent.controller, source: permanent.id) }
            if permanent.controller != active, let effects = model.triggers[opponents] {
                push(effects, controller: permanent.controller, source: permanent.id)
            }
        }
    }

    /// Spouštěč permanentů soupeřů hráče `seat` („whenever an opponent draws / discards a card“), `times`krát.
    func triggerOpponents(_ event: TriggerEvent, of seat: Int, times: Int = 1) {
        for permanent in battlefield where permanent.controller != seat && players[permanent.controller].alive {
            guard let effects = cards[permanent.card].triggers[event] else { continue }
            for _ in 0..<times { push(effects, controller: permanent.controller, source: permanent.id) }
        }
    }

    /// Hráč odhodil kartu (i cyklením): „whenever you discard“ a „whenever an opponent discards“.
    func discarded(_ seat: Int, count: Int = 1) {
        for _ in 0..<count { trigger(.discard, of: seat) }
        triggerOpponents(.opponentDiscards, of: seat, times: count)
    }

    func trigger(_ event: TriggerEvent, of seat: Int, except: Int? = nil) {
        for permanent in battlefield where permanent.controller == seat && permanent.id != except {
            if let effects = cards[permanent.card].triggers[event] { push(effects, controller: seat, source: permanent.id) }
        }
    }

    /// Zaplatí a dá kouzlo na zásobník (bez vyhodnocení). `false` = nejde zaplatit.
    func putOnStack(
        _ seat: Int, card: Int, handIndex: Int?, commanderSlot: Int?, x: Int, mode: Int, counterTarget: Int? = nil,
        free: Bool = false, graveyardIndex: Int? = nil, exileIndex: Int? = nil, fromTop: Bool = false, faceDown: Bool = false,
        adventure: Bool = false, prepared: Int? = nil, mutateOnto: Int? = nil, kicked: Bool = false, alternative: Bool = false
    ) -> Bool {
        if kicked && cards[card].kicker == nil { return false }
        if mutateOnto != nil && cards[card].mutate == nil { return false }
        if alternative && (cards[card].altCost == nil || handIndex == nil) { return false }
        // Adventure (CR 715.3) a kopie prepare kouzla (CR 723.3c): kouzlo má jen vlastnosti druhé poloviny karty.
        let adventureSide = adventure || prepared != nil ? side(card) : nil
        if (adventure || prepared != nil) && adventureSide == nil { return false }
        if let prepared {
            guard let index = index(of: prepared), battlefield[index].prepared, battlefield[index].controller == seat else { return false }
        }
        // Lícem dolů je to bezbarvé bezejmenné kouzlo bytosti 2/2 bez schopností (CR 708.4).
        let model = faceDown ? EngineCard.faceDown(ward: false) : cards[adventureSide ?? card]
        let tax = commanderSlot.map { 2 * players[seat].commanderCasts[$0] } ?? 0
        let free = free || exileIndex.map { players[seat].playable[$0].free } ?? false
        let cost = faceDown ? EngineCost(generic: 3)
            : alternative ? cards[card].altCost!.cost
            : mutateOnto != nil ? cards[card].mutate!
            : graveyardIndex != nil ? (model.flashback ?? model.cost)
            : spellCost(seat, adventureSide ?? card, fromHand: handIndex != nil && prepared == nil)
        // Convoke: kolik obecné many zaplatí bytosti (ty se klepnou až po zaplacení zbytku).
        let convoked = !free && graveyardIndex == nil && !faceDown && model.convoke
            ? spellCost(seat, adventureSide ?? card, fromHand: handIndex != nil, convoke: false).generic - cost.generic : 0
        // Kicker se platí navíc i ke kouzlu zdarma (CR 118.9d).
        let kickerCost = kicked ? cards[card].kicker : nil
        if let kickerCost, free {
            guard pay(seat, kickerCost) else { return false }
        }
        guard free || pay(seat, kickerCost.map { cost + $0 } ?? cost, extra: tax + x) else { return false }
        for id in convokers(seat).prefix(max(0, convoked)) {
            if let index = index(of: id) { battlefield[index].tapped = true }
        }
        if let prepared {
            // CR 723.3c: seslání kopie permanent „odpřipraví“.
            if let index = index(of: prepared) { battlefield[index].prepared = false }
        } else if let graveyardIndex {
            players[seat].graveyard.remove(at: graveyardIndex)
        } else if let exileIndex {
            players[seat].playable.remove(at: exileIndex)
        } else if fromTop {
            players[seat].library.removeLast()
        } else if let handIndex {
            players[seat].hand.remove(at: handIndex)
        } else if let commanderSlot {
            players[seat].inCommandZone[commanderSlot] = false
            players[seat].commanderCasts[commanderSlot] += 1
        }
        players[seat].spellsCast += 1
        if faceDown { cards.append(model) }
        players[seat].castThisTurn.append(faceDown ? cards.count - 1 : adventureSide ?? card)
        let stormCount = spellsThisTurn
        spellsThisTurn += 1
        if !model.isCreature {
            players[seat].noncreatureCastThisTurn += 1
            if battlefield.contains(where: { cards[$0.card].anthems.contains { $0.minNoncreatureCasts != nil } }) { refreshStatics() }
        }
        if !model.castExtra.isEmpty { payExtra(model.castExtra, seat: seat, source: nil) }
        if alternative, let alt = cards[card].altCost {
            payExtra(alt.extra, seat: seat, source: nil)
            note(seat, "platí alternativní cenu")
        }
        touch(seat, card)
        if !model.isCreature {
            for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].has(.prowess) {
                battlefield[index].tempPower += 1
                battlefield[index].tempToughness += 1
            }
        }
        let effects = (model.modes.indices.contains(mode) ? model.modes[mode] : []) + (kicked ? model.kickedEffects : [])
        stack.append(StackItem(
            uid: nextId, controller: seat, card: prepared != nil ? adventureSide : card, effects: effects, source: nil, x: x,
            commanderSlot: commanderSlot, counterTarget: counterTarget, exileAfter: graveyardIndex != nil || prepared != nil,
            faceDown: faceDown, adventure: adventure, copy: prepared != nil, mutateOnto: mutateOnto, kicked: kicked
        ))
        nextId += 1
        note(seat, "sesílá \(faceDown ? "kartu lícem dolů" : model.name)\(x > 0 ? " (X = \(x))" : "")")
        pilot?.played(self, card: card, seat: seat, how: "sesílá")
        for permanent in battlefield {
            let source = cards[permanent.card]
            if permanent.controller != seat {
                if let effects = source.triggers[.opponentCasts] { push(effects, controller: permanent.controller, source: permanent.id) }
                for watch in source.castWatches where watch.anyPlayer && watch.filter.matches(model) {
                    push(watch.effects, controller: permanent.controller, source: permanent.id)
                }
                continue
            }
            for watch in source.castWatches where watch.filter.matches(model) {
                push(watch.effects, controller: seat, source: permanent.id, x: source.castValueX ? model.manaValue : 0)
            }
            guard let effects = source.triggers[.cast], source.castTriggers(on: model) else { continue }
            if let cap = source.castCounterCap, permanent.counters >= cap { continue }
            // „Your first / second … spell each turn“: kolikáté takové kouzlo hráče v tomto tahu to je.
            if let nth = source.castNth, players[seat].castThisTurn.filter({ source.castTriggers(on: cards[$0]) }).count != nth { continue }
            // „Where X is that spell's mana value“: X spouštěče je hodnota sesílaného kouzla.
            push(effects, controller: seat, source: permanent.id, x: source.castValueX ? model.manaValue : 0)
        }
        if model.cascade { cascade(seat, below: model.manaValue) }
        // Storm: spouštěč, který při vyhodnocení zkopíruje tohle kouzlo za každé dřív seslané v tahu.
        if model.storm && stormCount > 0 { push([.copySpell(stormCount, own: true)], controller: seat, source: nil) }
        return true
    }

    /// Seslání kouzla včetně odpovědí a vyhodnocení.
    @discardableResult
    func cast(
        _ seat: Int, card: Int, handIndex: Int?, commanderSlot: Int?, x: Int = 0, mode: Int = 0, graveyardIndex: Int? = nil,
        exileIndex: Int? = nil, fromTop: Bool = false, faceDown: Bool = false, adventure: Bool = false, prepared: Int? = nil,
        mutateOnto: Int? = nil, kicked: Bool = false, alternative: Bool = false
    ) -> Bool {
        guard putOnStack(
            seat, card: card, handIndex: handIndex, commanderSlot: commanderSlot, x: x, mode: mode, graveyardIndex: graveyardIndex,
            exileIndex: exileIndex, fromTop: fromTop, faceDown: faceDown, adventure: adventure, prepared: prepared,
            mutateOnto: mutateOnto, kicked: kicked, alternative: alternative
        ) else { return false }
        resolveStack()
        return true
    }

    /// Vyhodnocuje zásobník odshora; před každým kouzlem dostanou ostatní šanci odpovědět protikouzlem.
    func resolveStack() {
        while let top = stack.last, !finished {
            stackGuard += 1
            if stackGuard > 400 {
                stack.removeAll()
                break
            }
            if top.card != nil, let response = counterResponse(to: top) {
                if putOnStack(
                    response.seat, card: players[response.seat].hand[response.handIndex], handIndex: response.handIndex,
                    commanderSlot: nil, x: 0, mode: 0, counterTarget: top.uid, alternative: response.alternative
                ) { continue }
            }
            if let shield = protectionResponse(to: top) {
                if putOnStack(
                    shield.seat, card: players[shield.seat].hand[shield.handIndex], handIndex: shield.handIndex,
                    commanderSlot: nil, x: 0, mode: shield.mode
                ) { continue }
            }
            if top.card != nil, let copy = copyResponse(to: top) {
                if putOnStack(
                    top.controller, card: players[top.controller].hand[copy.handIndex], handIndex: copy.handIndex,
                    commanderSlot: nil, x: 0, mode: copy.mode
                ) { continue }
            }
            stack.removeLast()
            batchFired = []
            resolve(top)
            checkState()
        }
        if stack.isEmpty { stackGuard = 0 }
    }

    func resolve(_ item: StackItem) {
        guard players[item.controller].alive else { return }
        let outerAim = aim
        aim = aims?[item.uid]
        defer { aim = outerAim }
        let outerColors = resolvingColors
        resolvingColors = colorsOf(item)
        defer { resolvingColors = outerColors }
        if let pilot {
            pilot.resolving = item.card.map { cards[$0].name }
                ?? item.source.flatMap { id in battlefield.first { $0.id == id } }.map { "schopnost \(cards[$0.card].name)" }
        }
        if let target = item.counterTarget, let position = stack.firstIndex(where: { $0.uid == target }) {
            let spell = stack[position]
            let spec = item.card.flatMap { cards[$0].counter }
            if let price = spec?.unlessPays, pay(spell.controller, EngineCost(generic: price)) {
                note(spell.controller, "platí {\(price)}, kouzlo projde")
            } else {
                stack.remove(at: position)
                note(spell.controller, "kouzlo \(spell.card.map { cards[$0].name } ?? "?") je zrušeno")
                if let card = spell.card, !spell.copy { spellLeavesStack(card, owner: spell.controller, commanderSlot: spell.commanderSlot) }
            }
        }
        guard let card = item.card else {
            apply(item.effects, controller: item.controller, source: item.source, x: item.x)
            return
        }
        let model = cards[card]
        if item.faceDown {
            enterFaceDown(card, controller: item.controller, upCost: model.morph, megamorph: model.megamorph, ward: model.disguise)
            return
        }
        if let target = item.mutateOnto, mutate(card, onto: target, controller: item.controller) { return }
        if item.adventure {
            // CR 715.4: vyhodnocené adventure jde do exilu a bytost z něj jde později seslat.
            apply(item.effects, controller: item.controller, source: nil, x: item.x)
            if players[item.controller].alive {
                players[item.controller].playable.append(
                    PlayableExile(card: card, window: .whileExiled, since: players[item.controller].turns, spellsOnly: true)
                )
            }
            return
        }
        if model.isPermanent {
            var host: Int?
            if model.isAura {
                host = auraHost(for: model, controller: item.controller)
                if host == nil && model.mana.isEmpty {
                    spellLeavesStack(card, owner: item.controller, commanderSlot: item.commanderSlot)
                    return
                }
            }
            let id = enter(card, controller: item.controller, commanderSlot: item.commanderSlot, x: item.x, attachTo: host)
            if item.kicked && !model.kickedEnters.isEmpty { push(model.kickedEnters, controller: item.controller, source: id) }
        } else {
            apply(item.effects, controller: item.controller, source: nil, x: item.x)
            if !item.exileAfter { spellLeavesStack(card, owner: item.controller, commanderSlot: item.commanderSlot) }
            checkCombo(item.controller, resolved: card)
        }
    }

    private func spellLeavesStack(_ card: Int, owner: Int, commanderSlot: Int?) {
        guard players[owner].alive else { return }
        if let commanderSlot {
            players[owner].inCommandZone[commanderSlot] = true
        } else {
            players[owner].graveyard.append(card)
        }
    }

    /// Kombinace dvou karet: všechny kusy na bojišti (nebo právě vyhodnocené kouzlo) = výhra.
    func checkCombo(_ seat: Int, resolved: Int?) {
        guard !finished, players[seat].alive else { return }
        for combo in players[seat].combos {
            let complete = combo.allSatisfy { piece in
                piece == resolved || battlefield.contains { $0.controller == seat && $0.card == piece }
            }
            guard complete else { continue }
            note(seat, "skládá kombinaci a vyhrává")
            comboWin = true
            for other in opponents(of: seat) { eliminate(other, .combo) }
            return
        }
    }

    // MARK: - Stavové akce a konec hry

    func loseLife(_ seat: Int, _ amount: Int, cause: LossReason) {
        guard amount > 0, players[seat].alive else { return }
        players[seat].life -= amount
        players[seat].lostLifeThisTurn = true
        if lifeStatics { refreshStatics() }
        players[seat].lastHit = cause
        if cause != .combat { note(seat, "ztrácí \(amount) \(amount == 1 ? "život" : amount < 5 ? "životy" : "životů")") }
    }

    /// Zranění hráči mimo boj: ztráta životů a záznam pro „was dealt N or more damage this turn“.
    func damagePlayer(_ seat: Int, _ amount: Int, from source: DamageFrom? = nil) {
        let amount = source.map { replacedDamage(amount, from: $0, to: .player(seat)) } ?? amount
        guard amount > 0, players[seat].alive else { return }
        players[seat].damagedThisTurn += amount
        loseLife(seat, amount, cause: .lifeLoss)
    }

    func eliminate(_ seat: Int, _ reason: LossReason) {
        guard players[seat].alive, !finished else { return }
        eliminate([(seat, reason)])
    }

    /// CR 104.4a, 704.3: ztráty v jedné kontrole se projeví současně.
    private func eliminate(_ losses: [(seat: Int, reason: LossReason)]) {
        let place = aliveCount - losses.count + 1
        let seats = Set(losses.map(\.seat))
        for (seat, reason) in losses {
            players[seat].place = place
            players[seat].alive = false
            players[seat].lossReason = reason
            note(seat, "vypadává ze hry (\(reason.label))")
        }
        battlefield.removeAll { seats.contains($0.controller) || seats.contains($0.owner) }
        for index in battlefield.indices {
            if let host = battlefield[index].attachedTo, self.index(of: host) == nil { battlefield[index].attachedTo = nil }
            if let defender = battlefield[index].attacking, seats.contains(defender) { battlefield[index].attacking = nil }
        }
        stack.removeAll { seats.contains($0.controller) }
        if let monarch, seats.contains(monarch) { self.monarch = nil }
        refreshStatics()
        let left = players.indices.filter { players[$0].alive }
        if left.count <= 1 {
            finished = true
            winner = left.first
            if let winner { players[winner].place = 1 }
        }
    }

    func checkState() {
        refreshGraveyardTypeScaling()
        var changed = true
        var rounds = 0
        while changed && !finished && rounds < 50 {
            changed = false
            rounds += 1
            let losses: [(seat: Int, reason: LossReason)] = players.indices.compactMap { seat in
                let player = players[seat]
                guard player.alive else { return nil }
                if player.life <= 0 { return (seat, player.lastHit) }
                if player.poison >= 10 { return (seat, .poison) }
                if player.commanderDamage.contains(where: { $0 >= 21 }) { return (seat, .commanderDamage) }
                return nil
            }
            if !losses.isEmpty {
                eliminate(losses)
                changed = true
            }
            if finished { return }
            var dead: [Int] = []
            var destroyed: [Int] = []
            for permanent in battlefield {
                if permanent.isCreature {
                    if permanent.toughness <= 0 {
                        dead.append(permanent.id)
                    } else if !permanent.has(.indestructible),
                              permanent.damage >= permanent.toughness || (permanent.deathtouched && permanent.damage > 0) {
                        // Smrtelné zranění je zničení (CR 704.5g), takže ho může nahradit regenerace.
                        destroyed.append(permanent.id)
                    }
                } else if permanent.types.contains(.planeswalker) && permanent.loyalty <= 0 {
                    dead.append(permanent.id)
                } else if cards[permanent.card].isAura && permanent.attachedTo == nil && permanent.mana.isEmpty {
                    dead.append(permanent.id)
                }
            }
            batchFired = []
            for id in destroyed where destroy(id) { changed = true }
            // CR 704.5h: deathtouch platí jen od předchozí kontroly, i když nezničitelnost zničení zabránila.
            for index in battlefield.indices where battlefield[index].deathtouched {
                battlefield[index].deathtouched = false
            }
            for id in dead {
                remove(id, to: .graveyard)
                changed = true
            }
        }
    }

    // MARK: - Efekty

    private func refreshGraveyardTypeScaling() {
        // Karta kouzla už je ve hřbitově, když se po vyhodnocení kontroluje smrtelné zranění.
        if battlefield.contains(where: {
            if case .graveyardTypes? = cards[$0.card].scaling?.count { return true }
            return false
        }) {
            refreshStatics()
        }
    }

    /// Kolik toho hráč má (pro sílu „podle počtu“).
    func count(_ what: Count, for seat: Int) -> Int {
        func mine(_ test: (Permanent) -> Bool) -> Int { battlefield.filter { $0.controller == seat && test($0) }.count }
        switch what {
        case .permanents, .opponentPermanents, .allPermanents, .greatestPower, .greatestToughness, .totalToughness, .totalPower, .devotion:
            return queueCount(what, for: seat)
        case .lands: return mine { $0.types.contains(.land) }
        case .landType(let type): return mine { $0.types.contains(.land) && cards[$0.card].subtypes.contains(type) }
        case .hand: return players[seat].hand.count
        case .creatures: return mine(\.isCreature)
        case .attackingCreatures: return mine { $0.isCreature && $0.attacking != nil }
        case .colorsAmongPermanents:
            let hues = battlefield.filter { $0.controller == seat }.reduce(ManaMask(0)) { $0 | cards[$1.card].colors }
            return (hues & ManaBit.anyColor).nonzeroBitCount
        case .landsAndLandCardsInGraveyard:
            return mine { $0.types.contains(.land) } + players[seat].graveyard.filter { cards[$0].isLand }.count
        case .party: return partySize(seat)
        case .artifacts: return mine { $0.types.contains(.artifact) }
        case .enchantments: return mine { $0.types.contains(.enchantment) }
        case .subtype(let type): return mine { $0.isCreature && cards[$0.card].subtypes.contains(type) }
        case .life: return max(0, players[seat].life)
        case .landCardsInGraveyard: return players[seat].graveyard.filter { cards[$0].isLand }.count
        case .auras: return mine { cards[$0.card].isAura }
        case .noncreatureArtifactValue:
            return battlefield.filter { $0.controller == seat && $0.types.contains(.artifact) && !$0.isCreature && !$0.isToken }
                .reduce(0) { $0 + cards[$1.card].manaValue }
        case .opponentGraveyards:
            return players.indices.filter { $0 != seat }.reduce(0) { $0 + players[$1].graveyard.count }
        case .graveyardTypes(let opponentsOnly):
            let seats = opponentsOnly ? opponents(of: seat) : players.indices.filter { players[$0].alive }
            var types = CardTypes()
            for other in seats {
                for card in players[other].graveyard { types.formUnion(cards[card].typesInGraveyard) }
            }
            return types.rawValue.nonzeroBitCount
        case .graveyard(let creaturesOnly, let spellsOnly, let all):
            let seats = all ? Array(players.indices) : [seat]
            return seats.flatMap { players[$0].graveyard }.filter { card in
                let model = cards[card]
                if creaturesOnly { return model.isCreature }
                if spellsOnly { return model.types.contains(.instant) || model.types.contains(.sorcery) }
                return true
            }.count
        }
    }

    func amountValue(_ amount: Amount, x: Int, controller: Int, source: Int? = nil) -> Int {
        switch amount {
        case .fixed(let value): value
        case .x: x
        case .perCreature: battlefield.filter { $0.controller == controller && $0.isCreature }.count
        case .halfX: x / 2
        case .count(let what): count(what, for: controller)
        case .sourcePower: source.flatMap { index(of: $0) }.map { max(0, battlefield[$0].power) } ?? 0
        case .opponents: players.indices.filter { $0 != controller && players[$0].alive }.count
        }
    }

    func matches(_ filter: PermFilter, _ permanent: Permanent) -> Bool {
        if permanent.emblem { return false }
        guard !filter.types.isDisjoint(with: permanent.types) else { return false }
        if filter.flyingOnly && !permanent.has(.flying) { return false }
        if filter.noFlying && permanent.has(.flying) { return false }
        if let minimum = filter.minPower, permanent.power < minimum { return false }
        if let maximum = filter.maxPower, permanent.power > maximum { return false }
        if let maximum = filter.maxValue, permanent.isToken ? false : cards[permanent.card].manaValue > maximum { return false }
        if filter.tappedOnly && !permanent.tapped && permanent.attacking == nil { return false }
        if filter.noCounters && permanent.counters != 0 { return false }
        if let parity = filter.manaValueParity, (permanent.isToken ? 0 : cards[permanent.card].manaValue) % 2 != parity { return false }
        let model = cards[permanent.card]
        if filter.colors != 0 && model.colors & filter.colors == 0 { return false }
        if model.colors & filter.excludedColors != 0 { return false }
        if filter.excludedSubtypes.contains(where: model.isType) { return false }
        if !filter.excludedTypes.isDisjoint(with: permanent.types) { return false }
        if filter.nonlegendary && model.legendary { return false }
        if filter.legendaryOnly && !model.legendary { return false }
        if filter.nontoken && permanent.isToken { return false }
        if filter.tokenOnly && !permanent.isToken { return false }
        if filter.nonbasic && model.basic { return false }
        let hues = (model.colors & ManaBit.anyColor).nonzeroBitCount
        if filter.multicolored && hues < 2 { return false }
        if filter.monocolored && hues != 1 { return false }
        return true
    }

    func apply(_ effects: [Effect], controller: Int, source: Int?, x: Int) {
        resolvingEffects += 1
        defer { resolvingEffects -= 1 }
        // Vnořený efekt vyřeš před zbytkem věty. Rekurzivní volání velkého switchu
        // při plánování tahu vyčerpávalo zásobník pracovního vlákna.
        var remaining = effects[...]
        var currentX = x
        var pending: [(ArraySlice<Effect>, Int)] = []
        var first = true
        while !finished && players[controller].alive {
            guard let effect = remaining.popFirst() else {
                guard let next = pending.popLast() else { break }
                (remaining, currentX) = next
                continue
            }
            if !first { refreshGraveyardTypeScaling() }
            first = false
            let inner: [Effect]
            let innerX: Int
            switch effect {
            case .ifActiveHasMore(let what, let effects):
                // CR 603.4: podmínka musí stále platit při vyhodnocení.
                guard active != controller, count(what, for: active) > count(what, for: controller) else { continue }
                inner = effects
                innerX = 0
            case .payThen(let cost, let effects):
                guard wantsToPay(cost, for: effects, seat: controller), pay(controller, cost) else { continue }
                inner = effects
                innerX = currentX
            case .dice(let sides, let rows):
                let result = Int.random(in: 1...max(1, sides), using: &random)
                note(controller, "hází k\(sides): \(result)")
                guard let row = rows.first(where: { $0.low <= result && result <= $0.high }) else { continue }
                inner = row.effects
                innerX = currentX
            default:
                apply(effect, controller: controller, source: source, x: currentX)
                continue
            }
            if !remaining.isEmpty { pending.append((remaining, currentX)) }
            remaining = inner[...]
            currentX = innerX
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func apply(_ effect: Effect, controller: Int, source: Int?, x: Int) {
        func value(_ amount: Amount) -> Int { amountValue(amount, x: x, controller: controller, source: source) }
        if aim != nil, applyAimed(effect, controller: controller, source: source, x: x) { return }
        switch effect {
        case .draw(let amount):
            draw(controller, value(amount))
        case .eachPlayerDraws(let amount):
            for seat in players.indices where players[seat].alive { draw(seat, value(amount)) }
        case .opponentDraws(let amount):
            // Cílový soupeř: ten, kdo je nejmenší hrozbou (jemu karty pomůžou nejmíň).
            if let seat = opponents(of: controller).min(by: { playerThreat($0) < playerThreat($1) }) { draw(seat, value(amount)) }
        case .discardSelf(let count):
            discard(controller, count)
        case .opponentsDiscard(let count):
            for seat in opponents(of: controller) { discard(seat, count) }
        case .loseLifeOpponents(let amount):
            for seat in opponents(of: controller) { loseLife(seat, value(amount), cause: .lifeLoss) }
        case .loseLifeTarget(let amount):
            if let seat = preferredOpponent(controller) { loseLife(seat, value(amount), cause: .lifeLoss) }
        case .gainLife(let amount):
            gainLife(controller, value(amount))
        case .loseLifeSelf(let count):
            loseLife(controller, count, cause: .lifeLoss)
        case .damage(let amount, let target):
            let damage = value(amount)
            let from = damageSource(controller: controller, source: source)
            switch target {
            case .player:
                if let seat = preferredOpponent(controller) { damagePlayer(seat, damage, from: from) }
            case .creature(let filter):
                if let id = bestKill(controller, filter: filter, damage: damage) { dealDamage(id, damage, from: from) }
            case .any:
                if let seat = opponents(of: controller).first(where: { players[$0].life <= damage }) {
                    damagePlayer(seat, damage, from: from)
                } else if let id = bestKill(controller, filter: .creature, damage: damage, minimumThreat: 2.5) {
                    dealDamage(id, damage, from: from)
                } else if let seat = preferredOpponent(controller) {
                    damagePlayer(seat, damage, from: from)
                }
            }
        case .damageOpponents(let amount):
            for seat in opponents(of: controller) { damagePlayer(seat, value(amount), from: damageSource(controller: controller, source: source)) }
        case .damageAllCreatures(let amount, let filter, let oneSided):
            let damage = value(amount)
            for permanent in battlefield where permanent.isCreature && matches(filter, permanent) {
                if oneSided && permanent.controller == controller { continue }
                dealDamage(permanent.id, damage, from: damageSource(controller: controller, source: source))
            }
        case .destroy(let filter, let exile, let count):
            for _ in 0..<count {
                guard let id = bestTarget(controller, filter: filter, destroy: !exile) else { break }
                if exile { remove(id, to: .exile) } else { destroy(id) }
            }
        case .flicker(let flicker):
            for pick in flickerTargets(controller, flicker, source: source) {
                guard let index = index(of: pick.id) else { continue }
                let permanent = battlefield[index]
                if permanent.controller != controller { payWard(controller, pick.id) }
                remove(pick.id, to: .exile)
                // Žeton v exilu zaniká, velitel jde do příkazové zóny (CR 111.7, 903.9a).
                guard !permanent.isToken, permanent.commanderSlot == nil else { continue }
                let card = permanent.printed ?? permanent.card
                let seat = flicker.yourControl ? controller : permanent.owner
                guard players[seat].alive else { continue }
                if flicker.delayed {
                    delayedReturns.append(DelayedReturn(card: card, seat: seat))
                } else {
                    let id = enter(card, controller: seat, owner: permanent.owner, tapped: flicker.tapped)
                    if flicker.counter, let back = self.index(of: id) { battlefield[back].counters += 1 }
                }
            }
        case .conditional(let condition, let effects):
            if allows(condition, seat: controller) { apply(effects, controller: controller, source: source, x: x) }
        case .hideaway(let count):
            hideaway(controller, count: count, source: source)
        case .playHidden:
            playHidden(controller, source: source)
        case .exileUntilLeaves(let filter):
            // Zdroj už není na bojišti: nic se nevyhostí (CR 610.3c).
            guard let source, index(of: source) != nil,
                  let id = bestTarget(controller, filter: filter, destroy: false), let target = index(of: id) else { break }
            let held = battlefield[target]
            remove(id, to: .exile)
            if !held.isToken, held.commanderSlot == nil, let index = index(of: source) {
                battlefield[index].holding.append(DelayedReturn(card: held.printed ?? held.card, seat: held.owner))
            }
        case .destroyAll(let filter, let exile, let oneSided):
            let victims = battlefield.filter { permanent in
                matches(filter, permanent) && !(oneSided && permanent.controller == controller)
                    && (exile || !permanent.has(.indestructible)) && permanent.id != source
            }.map(\.id)
            for id in victims { if exile { remove(id, to: .exile) } else { destroy(id) } }
        case .exileByParity:
            var filter = PermFilter(types: .creature)
            filter.manaValueParity = bestParity(controller).parity
            let victims = battlefield.filter { matches(filter, $0) && $0.id != source }.map(\.id)
            for id in victims { remove(id, to: .exile) }
        case .bounce(let filter):
            if let id = bestTarget(controller, filter: filter, destroy: false) { remove(id, to: .hand) }
        case .bounceAll(let filter, let oneSided):
            let victims = battlefield.filter { matches(filter, $0) && !(oneSided && $0.controller == controller) && $0.id != source }
            for id in victims.map(\.id) { remove(id, to: .hand) }
        case .weaken(let amount):
            let drop = value(amount)
            if let id = bestKill(controller, filter: .creature, damage: drop, toughnessOnly: true), let index = index(of: id) {
                battlefield[index].tempPower -= drop
                battlefield[index].tempToughness -= drop
            }
        case .weakenAll(let amount, let oneSided):
            let drop = value(amount)
            for index in battlefield.indices where battlefield[index].isCreature {
                if oneSided && battlefield[index].controller == controller { continue }
                battlefield[index].tempPower -= drop
                battlefield[index].tempToughness -= drop
            }
        case .bite(let fight):
            let mine = source.flatMap { id in battlefield.first { $0.id == id && $0.isCreature } }
                ?? battlefield.filter { $0.controller == controller && $0.isCreature }.max { $0.power < $1.power }
            guard let mine, mine.power > 0,
                  let id = bestKill(controller, filter: .creature, damage: mine.power, deathtouch: mine.has(.deathtouch)),
                  let target = battlefield.first(where: { $0.id == id })
            else { break }
            dealDamage(id, mine.power, deathtouch: mine.has(.deathtouch),
                       from: DamageFrom(controller: mine.controller, permanent: mine, colors: colorsOf(mine)))
            if fight {
                dealDamage(mine.id, target.power, deathtouch: target.has(.deathtouch),
                           from: DamageFrom(controller: target.controller, permanent: target, colors: colorsOf(target)))
            }
        case .edict(let count):
            for seat in opponents(of: controller) {
                for _ in 0..<count {
                    let creatures = battlefield.filter { $0.controller == seat && $0.isCreature }
                    guard let victim = creatures.min(by: { threat($0) < threat($1) }) else { break }
                    sacrifice(victim.id)
                }
            }
        case .steal(let filter):
            if let id = bestTarget(controller, filter: filter, destroy: false), let index = index(of: id) {
                battlefield[index].controller = controller
                battlefield[index].sick = true
                battlefield[index].tapped = false
                battlefield[index].attacking = nil
                refreshStatics()
            }
        case .tokens(let amount, let power, let toughness, let keywords, let subtype):
            // Strop na žetony: nekonečné smyčky spouštěčů nesmí zahltit stůl.
            let room = 60 - battlefield.filter { $0.controller == controller }.count
            let count = min(12, tokenCount(value(amount), controller: controller), room)
            guard count > 0 else { break }
            cards.append(.token(power: power, toughness: toughness, keywords: keywords, subtype: subtype))
            let model = cards.count - 1
            for _ in 0..<count { enter(model, controller: controller, token: true) }
            trigger(.tokensCreated, of: controller)
        case .sacrificeNewTokensAtEnd:
            let model = cards.count - 1
            for index in battlefield.indices where battlefield[index].card == model && battlefield[index].isToken {
                battlefield[index].sacrificeAtEndStep = true
            }
        case .treasure(let amount):
            var treasure = EngineCard.token(power: 0, toughness: 0, keywords: [], subtype: "Treasure")
            treasure.types = .artifact
            treasure.mana = [ManaBit.anyColor]
            cards.append(treasure)
            for _ in 0..<min(8, tokenCount(value(amount), controller: controller)) {
                let id = enter(cards.count - 1, controller: controller, token: true)
                if let index = index(of: id) { battlefield[index].sacForMana = true }
            }
        case .rampLand(let count, let tapped):
            for _ in 0..<count {
                guard let position = landInLibrary(controller) else { break }
                let card = players[controller].library.remove(at: position)
                enter(card, controller: controller, tapped: tapped)
            }
        case .landToHand(let count):
            for _ in 0..<count {
                guard let position = landInLibrary(controller) else { break }
                players[controller].hand.append(players[controller].library.remove(at: position))
            }
        case .landFromHand(let count):
            for _ in 0..<count {
                guard let position = players[controller].hand.firstIndex(where: { cards[$0].isLand }) else { break }
                enter(players[controller].hand.remove(at: position), controller: controller)
            }
        case .tutor(let types, let toBattlefield):
            guard let position = tutorChoice(controller, types: types, permanentOnly: toBattlefield) else { break }
            let card = players[controller].library.remove(at: position)
            note(controller, "hledá v knihovně \(cards[card].name)")
            if toBattlefield { enter(card, controller: controller) } else { players[controller].hand.append(card) }
        case .pump(let power, let toughness, let keywords):
            let ready = battlefield.filter { $0.controller == controller && $0.isCreature && $0.canAct && !$0.tapped }
            let pool = ready.isEmpty ? battlefield.filter { $0.controller == controller && $0.isCreature } : ready
            let focused = pumpFocus.flatMap { id in battlefield.first { $0.id == id && $0.controller == controller } }
            if let best = focused ?? pool.max(by: { $0.power < $1.power }), let index = index(of: best.id) {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .pumpSelf(let power, let toughness, let keywords):
            if let source, let index = index(of: source), battlefield[index].isCreature {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .tuckSelf:
            break
        case .payThen, .dice, .ifActiveHasMore:
            assertionFailure("Vnořené efekty zpracovává smyčka apply(_:controller:source:x:).")
        case .sacrificeSelf:
            if let source, index(of: source) != nil { sacrifice(source) }
        case .bounceSelf:
            if let source, index(of: source) != nil { remove(source, to: .hand) }
        case .regenerateSelf:
            if let source, let index = index(of: source) { battlefield[index].regenShields += 1 }
        case .pumpTeam(let power, let toughness, let keywords):
            for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature {
                battlefield[index].tempPower += value(power)
                battlefield[index].tempToughness += value(toughness)
                battlefield[index].tempKeywords.formUnion(keywords)
            }
        case .partyCombat(let target, let sourceColors):
            let colors = source.flatMap { index(of: $0) }.map { colorsOf(battlefield[$0]) } ?? sourceColors
            resolvePartyCombat(controller, target: target, colors: colors)
        case .counters(let amount, let target):
            let count = value(amount)
            switch target {
            case .own:
                if let source, let index = index(of: source), battlefield[index].isCreature { addCounters(index, count) }
            case .target:
                let creatures = battlefield.filter { $0.controller == controller && $0.isCreature }
                if let best = creatures.max(by: { threat($0) < threat($1) }), let index = index(of: best.id) {
                    addCounters(index, count)
                }
            case .team:
                for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature {
                    addCounters(index, count)
                }
            case .tribe(let subtype):
                for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature
                    && cards[battlefield[index].card].isType(subtype) {
                    addCounters(index, count)
                }
            }
        case .copyToken(let count, let own, let nonland):
            copyToken(controller, count: count, own: own, nonland: nonland)
        case .raise(let types, let toBattlefield, let anyGraveyard, let filter):
            let seats = anyGraveyard && toBattlefield ? players.indices.filter { players[$0].alive } : [controller]
            guard let pick = graveyardChoice(seats, types: types, permanentOnly: toBattlefield, filter: filter) else { break }
            let card = players[pick.seat].graveyard.remove(at: pick.index)
            if toBattlefield {
                enter(card, controller: controller, owner: pick.seat)
            } else {
                players[controller].hand.append(card)
            }
        case .proliferate:
            for index in battlefield.indices where battlefield[index].controller == controller {
                if battlefield[index].counters > 0 { addCounters(index, 1) }
                for name in battlefield[index].named.keys where battlefield[index].named[name]! > 0 { battlefield[index].named[name]! += 1 }
                if battlefield[index].types.contains(.planeswalker) { battlefield[index].loyalty += 1 }
                refreshBand(index)
            }
            for seat in opponents(of: controller) where players[seat].poison > 0 { players[seat].poison += 1 }
            refreshStatics()
        case .livingDeath:
            let seats = players.indices.filter { players[$0].alive }
            var returning: [Int: [Int]] = [:]
            for seat in seats {
                returning[seat] = players[seat].graveyard.filter { cards[$0].isCreature }
                players[seat].graveyard.removeAll { cards[$0].isCreature }
            }
            for permanent in battlefield where permanent.isCreature { remove(permanent.id, to: .graveyard) }
            for seat in seats where players[seat].alive {
                for card in returning[seat] ?? [] { enter(card, controller: seat) }
            }
        case .massReanimate:
            let creatures = players[controller].graveyard.filter { cards[$0].isCreature }
            players[controller].graveyard.removeAll { cards[$0].isCreature }
            for card in creatures { enter(card, controller: controller) }
        case .mill(let amount):
            for seat in opponents(of: controller) {
                for _ in 0..<min(value(amount), players[seat].library.count) {
                    if let card = players[seat].library.popLast() {
                        players[seat].graveyard.append(card)
                        players[seat].milledThisTurn.append(card)
                    }
                }
            }
        case .artifactToken(let amount, let kind):
            var token = EngineCard.token(power: 0, toughness: 0, keywords: [], subtype: kind.rawValue.capitalized)
            token.types = .artifact
            token.activated = [kind.ability]
            cards.append(token)
            for _ in 0..<min(8, tokenCount(value(amount), controller: controller)) {
                enter(cards.count - 1, controller: controller, token: true)
            }
        case .millSelf(let amount):
            mill(controller, value(amount))
        case .millEach(let amount):
            for seat in players.indices where players[seat].alive { mill(seat, value(amount)) }
        case .scry(let count):
            scry(controller, count, surveil: false)
        case .surveil(let count):
            scry(controller, count, surveil: true)
        case .exileGraveyards(let all):
            // Jeden cíl: soupeř s nejvíc kartami na hřbitově.
            let seats = all ? Array(players.indices) : opponents(of: controller).max { players[$0].graveyard.count < players[$1].graveyard.count }.map { [$0] } ?? []
            for seat in seats {
                players[seat].graveyard.removeAll()
            }
        case .extraTurn:
            players[controller].extraTurns += 1
        case .monarch:
            monarch = controller
        case .amass(let amount, let subtype):
            amass(controller, value(amount), subtype: subtype)
        case .ringTempts:
            temptRing(controller)
        case .loseThirdOfLife:
            for seat in players.indices where players[seat].alive {
                loseLife(seat, (max(0, players[seat].life) + 2) / 3, cause: .lifeLoss)
            }
        case .pumpTribe(let subtype, let power, let toughness):
            for index in battlefield.indices where battlefield[index].controller == controller && battlefield[index].isCreature
                && cards[battlefield[index].card].isType(subtype) {
                battlefield[index].tempPower += power
                battlefield[index].tempToughness += toughness
            }
        case .populate:
            populate(controller)
        case .graveToTop(let types):
            if let pick = graveyardChoice([controller], types: types, permanentOnly: false) {
                let card = players[controller].graveyard.remove(at: pick.index)
                players[controller].library.append(card)
            }
        case .fetchBasic, .edictLostLifeGreatestPower, .menaceToAttackersOfOpponents, .doubleStrikeDistinctPowers, .minusCounterNonColor, .bounceLandOrSacrifice:
            applyQueue(effect, controller: controller, source: source)
        case .untapCountered, .raiseTribe, .revealUntilLand, .manaFromCounters, .winGame, .opponentsDrawYouMatch, .raiseMilled, .setBase:
            applyQueue(effect, controller: controller, source: source)
        case .tapLock(let count):
            tapDown(controller, count: count, stun: false, lock: source)
        case .addMana(let amount):
            players[controller].floating += Array(repeating: ManaBit.anyColor, count: min(10, value(amount)))
        case .tapDown(let count, let stun):
            tapDown(controller, count: count, stun: stun)
        case .animate(let power, let toughness, let keywords):
            if let source { animate(source, power: power, toughness: toughness, keywords: keywords) }
        case .cantBlock:
            applyCantBlock(controller)
        case .threaten(let filter, let power, let keywords, let sacrifice):
            threaten(controller, filter: filter, power: power, keywords: keywords, sacrifice: sacrifice)
        case .fog:
            fogged = true
        case .shieldYou:
            players[controller].damageShield = true
        case .protectionFromColor(let creatures):
            grantProtection(controller, creatures: creatures)
        case .tapHost:
            tapHost(source)
        case .attachSelf(let subtype, let legendary, let keywords):
            attachSelf(source, seat: controller, subtype: subtype, legendary: legendary, keywords: keywords)
        case .copySelf:
            copySelf(source, seat: controller)
        case .digOnto(let dig):
            digOnto(controller, dig)
        case .bolster(let count):
            bolster(controller, count: count)
        case .support(let count):
            support(controller, count: count, source: source)
        case .returnLand:
            returnLand(controller, source: source)
        case .dayNight(let toNight):
            // Vlkodlak (CR 701.27): noc po tahu bez kouzel, den po tahu, kdy jeden hráč seslal dvě a víc.
            let casts = players.map(\.castLastTurn)
            let flip = toNight ? casts.allSatisfy { $0 == 0 } : casts.contains { $0 >= 2 }
            if flip, let source, let index = index(of: source) { transform(index) }
        case .untapSelf:
            if let source, let index = index(of: source) { battlefield[index].tapped = false }
        case .untapTarget(let types, let another):
            untapTarget(types, another: another, controller: controller, source: source)
        case .graveyardHate(let count, let bottom):
            graveyardHate(count, bottom: bottom, controller: controller)
        case .holdUntilNextTurn(let hold):
            applyHold(hold, controller: controller)
        case .addColoredMana(let masks):
            players[controller].floating += masks
        case .goad(let count):
            let targets = battlefield.filter { $0.controller != controller && $0.isCreature && !$0.has(.hexproof) && !$0.has(.shroud) }
                .sorted { $0.power > $1.power }.prefix(count)
            for target in targets {
                if let index = index(of: target.id) { battlefield[index].goadedBy = controller }
            }
            if !targets.isEmpty { note(controller, "provokuje (goad) " + targets.map { cards[$0.card].name }.joined(separator: ", ")) }
        case .newHand(let amount, let optional):
            let count = value(amount)
            guard !optional || wantsNewHand(controller, draw: count) else { break }
            note(controller, "odhazuje celou ruku (\(players[controller].hand.count) karet) a lízne \(count)")
            players[controller].graveyard += players[controller].hand
            players[controller].hand.removeAll()
            draw(controller, count)
        case .copySpell(let count, let own):
            copySpell(controller, count: count, own: own)
        case .vote(let vote):
            resolveVote(controller, vote)
        case .energy(let amount):
            players[controller].energy += max(0, value(amount))
        case .namedCounters(let name, let amount, let onTarget):
            let count = max(0, value(amount))
            let target = onTarget
                ? battlefield.filter { $0.controller == controller && $0.isCreature }.max { threat($0) < threat($1) }?.id
                : source
            if count > 0, let target, let index = index(of: target) {
                battlefield[index].named[name, default: 0] += count
                refreshStatics()
            }
        case .voteExile:
            voteExile(controller)
        case .monstrosity(let amount):
            // CR 701.37a: jen když zdroj ještě není monstrózní; X ve spouštěči je N (CR 701.37c).
            guard let source, let index = index(of: source), !battlefield[index].monstrous else { break }
            let count = max(0, value(amount))
            let model = cards[battlefield[index].card]
            if battlefield[index].isCreature { addCounters(index, count) }
            battlefield[index].monstrous = true
            battlefield[index].baseKeywords.formUnion(model.monstrousKeywords)
            note(controller, "\(model.name) je monstrózní (+\(count))")
            push(model.effects(.becomesMonstrous), controller: controller, source: source, x: count)
            refreshStatics()
        case .emblem(let text, let opponents):
            guard let model = EngineCard.emblem(text) else { break }
            for seat in opponents ? self.opponents(of: controller) : [controller] where players[seat].alive {
                cards.append(model)
                let id = enter(cards.count - 1, controller: seat)
                if let index = index(of: id) {
                    battlefield[index].emblem = true
                    battlefield[index].sick = false
                }
                note(seat, "dostává emblém")
            }
            refreshStatics()
        case .explore(let onTarget):
            explore(controller, creature: onTarget ? bestOwnCreature(controller) : source)
        case .connive(let amount, let onTarget):
            connive(controller, count: max(1, value(amount)), creature: onTarget ? bestOwnCreature(controller) : source)
        case .discover(let limit):
            discover(controller, limit: limit)
        case .prepare:
            // CR 723.3a: jen permanent s prepare kouzlem a jen když ještě připravený není.
            guard let source, let index = index(of: source), !battlefield[index].prepared,
                  cards[battlefield[index].printed ?? battlefield[index].card].layout == "prepare",
                  cards[battlefield[index].printed ?? battlefield[index].card].back != nil else { break }
            battlefield[index].prepared = true
            note(controller, "\(cards[battlefield[index].card].name) je připravený")
        case .transform:
            guard let source, let index = index(of: source) else { break }
            transform(index)
        case .levelUp:
            guard let source, let index = index(of: source) else { break }
            battlefield[index].named["level", default: 0] += 1
            refreshBand(index)
            refreshStatics()
        case .adapt(let amount):
            // CR 701.46a: jen když na zdroji nejsou žetony +1/+1.
            guard let source, let index = index(of: source), battlefield[index].counters == 0 else { break }
            addCounters(index, max(0, value(amount)))
            refreshStatics()
        case .manifest(let amount, let dread, let cloak):
            for _ in 0..<min(value(amount), 10) { manifest(controller, dread: dread, cloak: cloak) }
        case .impulse(let amount, let window, let spellsOnly, let free):
            impulse(controller, count: value(amount), window: window, spellsOnly: spellsOnly, free: free)
        case .wheel(let count):
            note(controller, "každý hráč odhazuje ruku a lízne \(count)")
            for seat in players.indices where players[seat].alive {
                players[seat].graveyard += players[seat].hand
                players[seat].hand.removeAll()
                draw(seat, count)
            }
        }
    }

    /// Permanent lícem dolů (CR 708.2): bezejmenná bezbarvá bytost 2/2 bez schopností, skutečná karta je `printed`.
    @discardableResult
    func enterFaceDown(_ card: Int, controller: Int, upCost: EngineCost?, megamorph: Bool, ward: Bool, tapped: Bool = false) -> Int {
        cards.append(.faceDown(ward: ward))
        let id = enter(cards.count - 1, controller: controller, tapped: tapped)
        if let index = index(of: id) {
            battlefield[index].printed = card
            battlefield[index].faceDown = true
            battlefield[index].upCost = upCost
            battlefield[index].megamorph = megamorph
        }
        return id
    }

    /// Manifest (CR 701.40): vrchní karta lícem dolů; otočit jde za její manovou cenu, je-li to bytost, nebo za morph.
    /// Manifest dread (CR 701.62): ze dvou vrchních se manifestuje lepší bytost, druhá jde do hřbitova. Cloak: ward {2}.
    func manifest(_ seat: Int, dread: Bool, cloak: Bool) {
        var top: [Int] = []
        for _ in 0..<(dread ? 2 : 1) {
            if let card = players[seat].library.popLast() { top.append(card) }
        }
        guard !top.isEmpty else { return }
        let pick = top.indices.max { manifestValue(top[$0]) < manifestValue(top[$1]) } ?? 0
        let card = top.remove(at: pick)
        players[seat].graveyard += top
        let model = cards[card]
        var upCost: EngineCost? = model.isCreature ? model.cost : nil
        var mega = false
        if let morph = model.morph, upCost == nil || morph.total < upCost!.total {
            upCost = morph
            mega = model.megamorph
        }
        note(seat, cloak ? "zahaluje (cloak) vrchní kartu knihovny" : "manifestuje vrchní kartu knihovny")
        enterFaceDown(card, controller: seat, upCost: upCost, megamorph: mega, ward: cloak)
    }

    /// Jak dobrá je karta lícem dolů: bytost, kterou jde otočit, podle těla; ostatní nic.
    private func manifestValue(_ card: Int) -> Int {
        let model = cards[card]
        guard model.isCreature || model.morph != nil else { return 0 }
        return 1 + model.power + model.toughness
    }

    /// Otočí permanent lícem nahoru (CR 708.8: zvláštní akce, nejde přes zásobník; spouštěče „when ~ is turned face up“
    /// ano). Megamorph přidá +1/+1 žeton. `false` = nejde otočit nebo zaplatit.
    @discardableResult
    func turnFaceUp(_ id: Int, pay paying: Bool = true) -> Bool {
        guard let start = index(of: id), battlefield[start].faceDown, let real = battlefield[start].printed else { return false }
        let seat = battlefield[start].controller
        if paying {
            guard let cost = battlefield[start].upCost, pay(seat, cost) else { return false }
        }
        guard let index = index(of: id) else { return false }
        let model = cards[real]
        battlefield[index].card = real
        battlefield[index].printed = nil
        battlefield[index].faceDown = false
        battlefield[index].types = model.types
        battlefield[index].basePower = model.power
        battlefield[index].baseToughness = model.toughness
        battlefield[index].baseKeywords = model.keywords
        battlefield[index].mana = model.mana
        if battlefield[index].megamorph { addCounters(index, 1) }
        touch(seat, real)
        note(seat, "otáčí lícem nahoru: \(model.name)")
        push(model.effects(.turnedFaceUp), controller: seat, source: id)
        refreshStatics()
        resolveStack()
        return true
    }

    /// Permanent dostane jiný model téže karty (úroveň Class, pás level up): typy, síla, odolnost, schopnosti, mana.
    /// Skutečná karta zůstává v `printed`, takže při odchodu z bojiště jde do zóny ona.
    func become(_ index: Int, model: EngineCard) {
        let real = battlefield[index].printed ?? battlefield[index].card
        cards.append(model)
        battlefield[index].card = cards.count - 1
        battlefield[index].printed = real
        battlefield[index].types = model.types
        battlefield[index].basePower = model.power
        battlefield[index].baseToughness = model.toughness
        battlefield[index].baseKeywords = model.keywords
        battlefield[index].mana = model.mana
    }

    /// Ne-lidská bytost, kterou hráč vlastní (CR 702.140a: cíl mutate).
    func canMutate(onto permanent: Permanent, seat: Int) -> Bool {
        permanent.owner == seat && permanent.controller == seat && permanent.isCreature && !permanent.faceDown
            && !cards[permanent.card].isType("human") && !permanent.has(.shroud)
    }

    /// Sloučení (CR 702.140c, 725): nahoru jde silnější bytost, sloučený permanent má schopnosti všech karet
    /// a zůstává tentýž objekt (bez nemoci z vyvolání, pokud ji neměl). `false` = cíl už neplatí, bytost přijde normálně.
    func mutate(_ card: Int, onto target: Int, controller: Int) -> Bool {
        guard let index = index(of: target), canMutate(onto: battlefield[index], seat: controller) else { return false }
        let current = cards[battlefield[index].card]
        let incoming = cards[card]
        let onTop = incoming.power + incoming.toughness >= current.power + current.toughness
        let previousTop = battlefield[index].printed ?? battlefield[index].card
        become(index, model: onTop ? incoming.merged(with: current) : current.merged(with: incoming))
        if onTop {
            // Token dospod: sloučený permanent už token není (CR 111.13 se týká jen horní části).
            if !battlefield[index].isToken { battlefield[index].mergedCards.append(previousTop) }
            battlefield[index].isToken = false
            battlefield[index].printed = card
        } else {
            battlefield[index].mergedCards.append(card)
        }
        note(controller, "\(incoming.name) mutuje na \(current.name) (\(onTop ? "nahoru" : "dospod"))")
        push(cards[battlefield[index].card].effects(.mutates), controller: controller, source: target)
        refreshStatics()
        return true
    }

    /// Suspend (CR 702.62a): na začátku údržby sundej časový žeton; po posledním kartu sešli zdarma, bytost má haste.
    func tickSuspended(_ seat: Int) {
        var index = 0
        while index < players[seat].suspended.count, players[seat].alive, !finished {
            players[seat].suspended[index].time -= 1
            guard players[seat].suspended[index].time <= 0 else { index += 1; continue }
            let card = players[seat].suspended.remove(at: index).card
            note(seat, "poslední časový žeton: sesílá \(cards[card].name) zdarma")
            players[seat].playable.append(PlayableExile(card: card, window: .thisTurn, since: players[seat].turns, spellsOnly: true, free: true))
            if cast(seat, card: card, handIndex: nil, commanderSlot: nil, exileIndex: players[seat].playable.count - 1) {
                if let permanent = battlefield.lastIndex(where: { $0.card == card && $0.controller == seat }) {
                    battlefield[permanent].baseKeywords.insert(.haste)
                }
            } else {
                players[seat].playable.removeLast()
                players[seat].graveyard.append(card)
            }
        }
    }

    /// Suspend z ruky (CR 702.62a: kdykoli můžeš seslat sorcery).
    @discardableResult
    func suspendCard(_ seat: Int, handIndex: Int) -> Bool {
        let card = players[seat].hand[handIndex]
        guard let suspend = cards[card].suspend, pay(seat, suspend.cost) else { return false }
        players[seat].hand.remove(at: handIndex)
        players[seat].suspended.append((card, suspend.count))
        note(seat, "suspenduje \(cards[card].name) (\(suspend.count) časových žetonů)")
        return true
    }

    func bestOwnCreature(_ seat: Int) -> Int? {
        battlefield.filter { $0.controller == seat && $0.isCreature }.max { threat($0) < threat($1) }?.id
    }

    /// Explore (CR 701.44a). Nezemi nechá nahoře, jen když se brzy dá seslat.
    func explore(_ seat: Int, creature: Int?) {
        guard let top = players[seat].library.last else { return }
        let model = cards[top]
        if model.isLand {
            players[seat].hand.append(players[seat].library.removeLast())
            note(seat, "prozkoumává (explore): \(model.name) do ruky")
        } else {
            if let creature, let index = index(of: creature) { addCounters(index, 1) }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            let keep = model.manaValue <= lands + 2 && model.support != .none
            if !keep { players[seat].graveyard.append(players[seat].library.removeLast()) }
            note(seat, "prozkoumává (explore): \(model.name) \(keep ? "nechává nahoře" : "do hřbitova"), +1/+1")
        }
        refreshStatics()
    }

    /// Connive (CR 701.50a): žeton +1/+1 za každou odhozenou nezemi (i když bytost mezitím zmizela, žetony se nedají).
    func connive(_ seat: Int, count: Int, creature: Int?) {
        draw(seat, count)
        let before = players[seat].graveyard.count
        discard(seat, count)
        let nonlands = players[seat].graveyard.suffix(from: min(before, players[seat].graveyard.count)).filter { !cards[$0].isLand }.count
        if let creature, let index = index(of: creature), nonlands > 0 { addCounters(index, nonlands) }
        refreshStatics()
    }

    /// Discover N (CR 701.57a): AI sešle nalezenou kartu zdarma, pokud jde o něco, čemu engine rozumí; jinak do ruky.
    func discover(_ seat: Int, limit: Int) {
        var exiled: [Int] = []
        var found: Int?
        while let card = players[seat].library.popLast() {
            let model = cards[card]
            if !model.isLand && model.manaValue <= limit {
                found = card
                break
            }
            exiled.append(card)
        }
        if let found {
            note(seat, "objevuje (discover \(limit)): \(cards[found].name)")
            // CR 608.2g: kouzlo počká na zásobníku, dokud nedoběhne celý původní efekt.
            let model = cards[found]
            let playable = model.support != .none && (model.isPermanent || model.modes.first?.isEmpty == false)
                && extraPenalty(model.castExtra, seat: seat, source: nil) != nil
            if !playable || !putOnStack(seat, card: found, handIndex: nil, commanderSlot: nil, x: 0, mode: 0, free: true) {
                players[seat].hand.append(found)
            }
        }
        players[seat].library.insert(contentsOf: exiled.shuffled(using: &random), at: 0)
    }

    /// Hideaway N (CR 702.75a): z N vrchních karet vyhostí lícem dolů tu, kterou nejvíc chce zahrát později
    /// (nejdražší čtené kouzlo, jinak první), zbytek jde dospod knihovny v náhodném pořadí.
    func hideaway(_ seat: Int, count: Int, source: Int?) {
        var looked: [Int] = []
        for _ in 0..<max(0, count) {
            guard let card = players[seat].library.popLast() else { break }
            looked.append(card)
        }
        guard !looked.isEmpty else { return }
        let spells = looked.filter { !cards[$0].isLand && cards[$0].support != .none }
        let pick = spells.max { cards[$0].manaValue < cards[$1].manaValue } ?? looked[0]
        looked.removeAll { $0 == pick }
        players[seat].library.insert(contentsOf: looked.shuffled(using: &random), at: 0)
        // Zdroj už odešel: karta zůstane v exilu bez možnosti ji zahrát (CR 607.2a).
        if let source, let index = index(of: source) { battlefield[index].hidden = pick }
        note(seat, "hideaway: vyhošťuje kartu lícem dolů")
    }

    /// Zahraje kartu ukrytou přes hideaway: kouzlo zdarma, zemi jen s volným zahráním země (CR 305.2).
    func playHidden(_ seat: Int, source: Int?) {
        guard let source, let index = index(of: source), let card = battlefield[index].hidden else { return }
        let model = cards[card]
        if model.isLand {
            let allowed = 1 + battlefield.filter { $0.controller == seat }.reduce(0) { $0 + cards[$1.card].extraLands }
            guard players[seat].landsPlayed < allowed else { return }
            battlefield[index].hidden = nil
            players[seat].landsPlayed += 1
            note(seat, "hraje ukrytou zemi \(model.name)")
            enter(card, controller: seat)
            return
        }
        battlefield[index].hidden = nil
        note(seat, "hraje ukrytou kartu \(model.name) zdarma")
        players[seat].hand.append(card)
        if !putOnStack(seat, card: card, handIndex: players[seat].hand.count - 1, commanderSlot: nil, x: 0, mode: 0, free: true) {
            // Nejde seslat (např. bez cíle): CR 702.75 ji nechá v exilu.
            players[seat].hand.removeLast()
        }
    }

    /// Index modelu druhé strany karty v `cards` (přidá se jednou).
    func side(_ card: Int) -> Int? {
        if let known = sides[card] { return known }
        guard let back = cards[card].back else { return nil }
        cards.append(back)
        sides[card] = cards.count - 1
        return cards.count - 1
    }

    /// Transform (CR 701.27, 712.8): přední strana ↔ druhá. Nové věrnosti dostane planeswalker z druhé strany
    /// (zjednodušení „exile, then return transformed“, CR 712.14a).
    func transform(_ index: Int) {
        let real = battlefield[index].printed ?? battlefield[index].card
        let front = cards[real]
        guard let back = front.back, front.layout != "modal_dfc" else { return }
        if battlefield[index].transformed {
            become(index, model: front)
        } else {
            become(index, model: back)
            if back.types.contains(.planeswalker) && !front.types.contains(.planeswalker) { battlefield[index].loyalty = back.loyalty }
        }
        battlefield[index].transformed.toggle()
        note(battlefield[index].controller, "otáčí \(front.name) na \(cards[battlefield[index].card].name)")
        refreshStatics()
    }

    /// Level up (CR 711.2): podle počtu žetonů úrovně platí nejvyšší dosažený pás.
    func refreshBand(_ index: Int) {
        let base = cards[battlefield[index].printed ?? battlefield[index].card]
        guard !base.levelBands.isEmpty else { return }
        let level = battlefield[index].named["level"] ?? 0
        let band = base.levelBands.last { $0.minimum <= level }
        guard (band?.minimum ?? 0) != battlefield[index].band else { return }
        become(index, model: band?.model ?? base)
        battlefield[index].band = band?.minimum ?? 0
        note(battlefield[index].controller, "\(base.name) má úroveň \(level)")
    }

    /// Class (CR 716.2a): zaplať náklad další úrovně, karta dostane její schopnosti a spustí „becomes level N“.
    @discardableResult
    func gainClassLevel(_ id: Int) -> Bool {
        guard let start = index(of: id) else { return false }
        let seat = battlefield[start].controller
        let base = cards[battlefield[start].printed ?? battlefield[start].card]
        let next = battlefield[start].classLevel + 1
        guard let level = base.classLevels.first(where: { $0.level == next }), pay(seat, level.cost),
              let index = index(of: id) else { return false }
        become(index, model: level.model)
        battlefield[index].classLevel = next
        note(seat, "\(base.name): úroveň \(next)")
        push(level.model.levelTriggers[next] ?? [], controller: seat, source: id)
        refreshStatics()
        resolveStack()
        return true
    }

    /// Kouzlo, které jde zkopírovat: nejvyšší instant nebo sorcery na zásobníku (u `own` jen hráče `seat`).
    func copyableSpell(_ seat: Int, own: Bool) -> Int? {
        stack.lastIndex { item in
            guard let card = item.card, !cards[card].types.isDisjoint(with: [.instant, .sorcery]) else { return false }
            return !own || item.controller == seat
        }
    }

    /// Kopie kouzla (CR 707.10): stejné efekty i X, ovládá ji ten, kdo kopíruje; neseslala se (žádné spouštěče
    /// seslání ani storm) a po vyhodnocení nikam nejde (CR 707.10a).
    func copySpell(_ seat: Int, count: Int, own: Bool) {
        guard let position = copyableSpell(seat, own: own) else { return }
        let original = stack[position]
        for _ in 0..<min(max(0, count), 20) {
            stack.append(StackItem(
                uid: nextId, controller: seat, card: nil, effects: original.effects, source: nil, x: original.x,
                counterTarget: original.counterTarget
            ))
            nextId += 1
        }
        note(seat, "kopíruje \(original.card.map { cards[$0].name } ?? "kouzlo")\(count > 1 ? " \(count)×" : "")")
    }

    /// Impulse: vrchní karty knihovny jdou do exilu a hráč je smí zahrát, dokud platí `window`.
    func impulse(_ seat: Int, count: Int, window: ImpulseWindow, spellsOnly: Bool, free: Bool) {
        var exiled: [String] = []
        for _ in 0..<max(0, count) {
            guard let card = players[seat].library.popLast() else { break }
            players[seat].playable.append(
                PlayableExile(card: card, window: window, since: players[seat].turns, spellsOnly: spellsOnly, free: free)
            )
            exiled.append(cards[card].name)
        }
        if !exiled.isEmpty { note(seat, "vyhošťuje z vršku knihovny a může zahrát: " + exiled.joined(separator: ", ")) }
    }

    /// Kouzlo z vršku knihovny: dovoluje to některý permanent hráče (Mystic Forge, Future Sight …).
    func canCastFromTop(_ seat: Int) -> Int? {
        guard let top = players[seat].library.last else { return nil }
        let model = cards[top]
        let allowed = battlefield.contains { permanent in
            permanent.controller == seat && cards[permanent.card].castFromTop?.allows(model) == true
        }
        return allowed ? top : nil
    }

    /// Klepne nejnebezpečnější nezklepnuté bytosti soupeřů (blokaře, kteří by zastavili útok).
    func tapDown(_ seat: Int, count: Int, stun: Bool, lock: Int? = nil) {
        let targets = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.has(.hexproof) && !$0.has(.shroud) }
            .sorted { threat($0) > threat($1) }.prefix(count)
        for target in targets {
            guard let index = index(of: target.id) else { continue }
            battlefield[index].tapped = true
            if stun { battlefield[index].stunned = true }
            if let lock { battlefield[index].lockedBy = lock }
        }
        if !targets.isEmpty {
            note(seat, "klepne " + targets.map { cards[$0.card].name }.joined(separator: ", ") + (stun ? " (neodklepne se)" : ""))
        }
    }

    /// +1/+1 žetony na bytost i s Hardened Scales (+1) a zdvojením (Doubling Season, Branching Evolution).
    func addCounters(_ index: Int, _ count: Int) {
        guard count > 0 else { return }
        let added = boostedCounters(count, controller: battlefield[index].controller, creature: battlefield[index].isCreature)
        battlefield[index].counters += added
        if battlefield[index].isCreature { countersPut(on: battlefield[index], added) }
    }

    func boostedCounters(_ count: Int, controller: Int, creature: Bool) -> Int {
        guard count > 0, creature else { return count }
        var total = count
        for permanent in battlefield where permanent.controller == controller {
            total += cards[permanent.card].counterBonus
        }
        for permanent in battlefield where permanent.controller == controller && cards[permanent.card].counterDoubler {
            total *= 2
        }
        return min(total, 200)
    }

    /// Vrátí karty čekající na „beginning of the next end step“ (jen hráčům, kteří ještě hrají).
    func returnDelayed() {
        let waiting = delayedReturns
        delayedReturns = []
        for entry in waiting where players[entry.seat].alive { enter(entry.card, controller: entry.seat) }
        if !waiting.isEmpty { refreshStatics() }
    }

    /// Počet žetonů po zdvojovačích (Anointed Procession, Parallel Lives).
    func tokenCount(_ count: Int, controller: Int) -> Int {
        var total = count
        for permanent in battlefield where permanent.controller == controller && cards[permanent.card].tokenDoubler {
            total *= 2
        }
        return min(total, 64)
    }

    /// Mill (CR 701.17): vrchní karty knihovny na hřbitov.
    func mill(_ seat: Int, _ count: Int) {
        for _ in 0..<min(count, players[seat].library.count) {
            if let card = players[seat].library.popLast() { players[seat].graveyard.append(card) }
        }
    }

    /// Scry / surveil N (CR 701.22, 701.25): co hráč chce brát, zůstane navrchu, zbytek dospod (scry) nebo na hřbitov (surveil).
    func scry(_ seat: Int, _ count: Int, surveil: Bool) {
        let top = Array(players[seat].library.suffix(count))
        players[seat].library.removeLast(top.count)
        var keep: [Int] = [], away: [Int] = []
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            + players[seat].hand.filter { cards[$0].isLand }.count
        var expected = lands
        // Odshora dolů: každá ponechaná země zvyšuje počet zemí pro další karty.
        for card in top.reversed() {
            let model = cards[card]
            let wanted = model.isLand ? expected < 5 || players[seat].hand.contains { cards[$0].manaValue > expected }
                : model.support != .none && model.manaValue <= expected + 2
            if wanted { keep.append(card); if model.isLand { expected += 1 } } else { away.append(card) }
        }
        players[seat].library += keep.reversed()
        if surveil { players[seat].graveyard += away } else { players[seat].library.insert(contentsOf: away, at: 0) }
        if !away.isEmpty { note(seat, "\(surveil ? "surveil" : "scry") \(count): \(away.count) \(surveil ? "na hřbitov" : "dospod")") }
    }

    /// Žeton jako kopie nejlepšího permanentu (u soupeře jen bytosti).
    /// Populate: kopie nejlepšího vlastního žetonu bytosti.
    func populate(_ seat: Int) {
        guard let best = battlefield.filter({ $0.controller == seat && $0.isToken && $0.isCreature }).max(by: { threat($0) < threat($1) })
        else { return }
        enter(best.card, controller: seat, token: true)
        trigger(.tokensCreated, of: seat)
        note(seat, "populate: \(cards[best.card].name)")
    }

    func copyToken(_ seat: Int, count: Int, own: Bool, nonland: Bool) {
        let pool = battlefield.filter { permanent in
            guard !permanent.types.contains(.land), !cards[permanent.card].legendary else { return false }
            if own && permanent.controller != seat { return false }
            return permanent.isCreature || (nonland && permanent.controller == seat)
        }
        guard let best = pool.max(by: { threat($0) < threat($1) }) else { return }
        var copy = cards[best.card]
        copy.cascade = false
        cards.append(copy)
        let model = cards.count - 1
        for _ in 0..<min(count, 6) { enter(model, controller: seat, token: true) }
        if copy.isCreature { trigger(.tokensCreated, of: seat) }
        note(seat, "kopíruje \(copy.name)" + (count > 1 ? " \(count)×" : ""))
    }

    /// Cascade: odkrývá knihovnu do prvního kouzla (ne země) s menší manovou hodnotou, sešle ho zdarma,
    /// zbytek jde pod knihovnu.
    func cascade(_ seat: Int, below value: Int) {
        var revealed: [Int] = []
        while let card = players[seat].library.popLast() {
            let model = cards[card]
            if !model.isLand && model.manaValue < value && (!model.modes.isEmpty || model.isPermanent) {
                note(seat, "cascade: \(model.name)")
                players[seat].library.insert(contentsOf: revealed.shuffled(using: &random), at: 0)
                players[seat].hand.append(card)
                _ = putOnStack(seat, card: card, handIndex: players[seat].hand.count - 1, commanderSlot: nil, x: 0, mode: 0, free: true)
                return
            }
            revealed.append(card)
        }
        players[seat].library.insert(contentsOf: revealed, at: 0)
    }

    func isArmy(_ permanent: Permanent) -> Bool {
        permanent.isCreature && cards[permanent.card].subtypes.contains("army")
    }

    /// Amass N: +1/+1 žetony na armádu; když žádnou nemá, napřed žeton 0/0 armády.
    func amass(_ seat: Int, _ count: Int, subtype: String) {
        guard count > 0 else { return }
        var army = battlefield.filter { $0.controller == seat && isArmy($0) }.max { $0.power < $1.power }?.id
        if army == nil {
            cards.append(.token(power: 0, toughness: 0, keywords: [], subtype: "\(subtype) army"))
            army = enter(cards.count - 1, controller: seat, token: true)
        }
        guard let army, let index = index(of: army) else { return }
        addCounters(index, count)
        note(seat, "amass: \(cards[battlefield[index].card].name) má \(battlefield[index].power)/\(battlefield[index].toughness)")
    }

    /// Prsten svádí hráče: úroveň +1 (nejvýš 4), vybere nositele a spustí „whenever the Ring tempts you“.
    func temptRing(_ seat: Int) {
        players[seat].ringLevel = min(4, players[seat].ringLevel + 1)
        players[seat].ringBearer = ringBearerChoice(seat)
        let bearer = players[seat].ringBearer.flatMap { id in battlefield.first { $0.id == id } }.map { cards[$0.card].name }
        note(seat, "Prsten ho svádí (úroveň \(players[seat].ringLevel))" + (bearer.map { ", nositel \($0)" } ?? ""))
        trigger(.ringTempts, of: seat)
    }

    /// Nositel prstenu: bytost, která z prstenu vytěží nejvíc. Nositele nemůžou blokovat silnější bytosti,
    /// takže se hodí silná bytost, kterou soupeři nemají čím zablokovat, a hlavně ta, co může útočit.
    func ringBearerChoice(_ seat: Int) -> Int? {
        let mine = battlefield.filter { $0.controller == seat && $0.isCreature && !$0.has(.defender) && !$0.pacified }
        let blockers = battlefield.filter { $0.isCreature && $0.controller != seat && players[$0.controller].alive }
        return mine.max { lhs, rhs in ringScore(lhs, blockers: blockers) < ringScore(rhs, blockers: blockers) }?.id
    }

    private func ringScore(_ creature: Permanent, blockers: [Permanent]) -> Double {
        let able = blockers.filter { $0.power <= creature.power }.count
        var score = 2 * Double(max(0, creature.power)) - 1.5 * Double(able) + 0.3 * Double(creature.toughness)
        if creature.has(.flying) || creature.has(.unblockable) || creature.has(.menace) { score += 2 }
        if creature.has(.indestructible) { score += 2 }
        if isArmy(creature) { score += 1 }
        return score
    }

    /// Vyplatí se odhodit ruku a líznout `count`? Ano, když je ruka menší, nebo plná karet, které teď nic neudělají
    /// (země navíc, když jich je dost, a kouzla daleko nad dostupnou manou).
    func wantsNewHand(_ seat: Int, draw count: Int) -> Bool {
        let hand = players[seat].hand
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
        let mana = availableMana(seat).count
        var landsNeeded = max(0, 7 - lands)
        var useful = 0.0
        for card in hand {
            let model = cards[card]
            if model.isLand {
                if landsNeeded > 0 { useful += 1 }
                landsNeeded -= 1
            } else if model.manaValue <= max(mana, lands) + 2 {
                useful += 1
            } else {
                useful += 0.3
            }
        }
        return Double(count) > useful + 0.5
    }

    /// Zranění permanentu; vrací, kolik ho po nahrazeních opravdu dostal (pro lifelink).
    @discardableResult
    func dealDamage(_ id: Int, _ amount: Int, deathtouch: Bool = false, from source: DamageFrom? = nil) -> Int {
        guard amount > 0, let index = index(of: id) else { return 0 }
        // Ochrana před barvou: zranění od zdroje té barvy se předejde (CR 702.16e).
        if battlefield[index].protection & (source?.colors ?? resolvingColors) != 0 { return 0 }
        let amount = source.map { replacedDamage(amount, from: $0, to: .permanent(battlefield[index])) } ?? amount
        guard amount > 0 else { return 0 }
        guard !useShield(id) else { return 0 }
        // Wither a infect (CR 702.80, 702.90): bytosti dostanou místo zranění -1/-1 žetony.
        if let source = source?.permanent, source.has(.wither) || source.has(.infect), battlefield[index].isCreature {
            battlefield[index].counters -= amount
        } else if battlefield[index].types.contains(.planeswalker) && !battlefield[index].isCreature {
            // Zranění planeswalkerovi ubírá věrnost (CR 120.3c).
            battlefield[index].loyalty -= amount
        } else {
            battlefield[index].damage += amount
        }
        if deathtouch { battlefield[index].deathtouched = true }
        if let effects = cards[battlefield[index].card].triggers[.dealtDamage] {
            push(effects, controller: battlefield[index].controller, source: id, x: amount)
        }
        return amount
    }

    /// Aktivuje schopnost karty ve hřbitově (karta je `graveyard[index]`). `false` = nejde zaplatit.
    @discardableResult
    func activateFromGraveyard(_ seat: Int, index: Int, ability: GraveyardAbility) -> Bool {
        guard players[seat].graveyard.indices.contains(index), pay(seat, ability.cost) else { return false }
        let card = players[seat].graveyard.remove(at: index)
        let model = cards[card]
        note(seat, "aktivuje ze hřbitova \(model.name)")
        switch ability.kind {
        case .exileFor(let effects):
            apply(effects, controller: seat, source: nil, x: 0)
        case .unearth:
            let id = enter(card, controller: seat)
            if let position = self.index(of: id) {
                battlefield[position].exileAtEnd = true
                battlefield[position].sick = false
            }
        case .embalm(let eternalize):
            var copy = model
            if eternalize {
                copy.power = 4
                copy.toughness = 4
            }
            cards.append(copy)
            enter(cards.count - 1, controller: seat, token: true)
        case .encore:
            cards.append(model)
            for _ in opponents(of: seat) {
                let id = enter(cards.count - 1, controller: seat, token: true)
                if let position = self.index(of: id) {
                    battlefield[position].exileAtEnd = true
                    battlefield[position].sick = false
                }
            }
        case .scavenge:
            if let best = battlefield.filter({ $0.controller == seat && $0.isCreature }).max(by: { threat($0) < threat($1) }),
               let position = self.index(of: best.id) {
                addCounters(position, model.power)
            }
        case .returnSelf(let toBattlefield):
            if toBattlefield {
                enter(card, controller: seat)
            } else {
                players[seat].hand.append(card)
            }
            resolveStack()
            return true
        }
        resolveStack()
        return true
    }

    /// Shield counter (CR 122.1c): místo zranění nebo zničení se sundá jeden shield žeton. `true` = permanent je chráněný.
    func useShield(_ id: Int) -> Bool {
        guard let index = index(of: id), let shields = battlefield[index].named["shield"], shields > 0 else { return false }
        battlefield[index].named["shield"] = shields - 1
        note(battlefield[index].controller, "\(cards[battlefield[index].card].name) přichází o shield žeton místo zranění nebo zničení")
        return true
    }

    private func landInLibrary(_ seat: Int) -> Int? {
        let library = players[seat].library
        return library.lastIndex { cards[$0].isLand && cards[$0].basic } ?? library.lastIndex { cards[$0].isLand }
    }
}

/// První krok, ve kterém se dva záznamy her liší: pořadové číslo kroku (přes všechny tahy) a oba texty,
/// nebo `nil`, když jsou stejné. Kontrola reprodukovatelnosti a hledání, kde se dvě verze enginu rozešly.
func firstLogDifference(_ first: [GameLogTurn], _ second: [GameLogTurn]) -> (step: Int, first: String?, second: String?)? {
    func steps(_ log: [GameLogTurn]) -> [String] {
        log.flatMap { turn in
            ["tah \(turn.number) hráče \(turn.seat), životy \(turn.lives)"] + turn.events.map { "\($0.seat.map(String.init) ?? "-"): \($0.text)" }
        }
    }
    let (a, b) = (steps(first), steps(second))
    for index in 0..<max(a.count, b.count) {
        let left = index < a.count ? a[index] : nil
        let right = index < b.count ? b[index] : nil
        if left != right { return (index, left, right) }
    }
    return nil
}

/// Karta čekající na návrat na bojiště (Avacyn, Angel of Horror).
struct DelayedReturn: Hashable, Sendable {
    var card: Int
    var seat: Int
}

