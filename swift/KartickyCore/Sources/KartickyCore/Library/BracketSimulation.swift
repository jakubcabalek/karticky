import Foundation

// Simulace her proti skutečným balíčkům: herní engine (`Engine/`) odehraje několik set her u stolu
// čtyř hráčů, tvůj balíček proti oficiálním Commander preconům (ty jsou stavěné na Bracket 2).
// Všechny hráče hraje stejná AI podle pravidel (zásobník, boj, blokování, odstraňování hrozeb).
// Vyrovnaný stůl je kolem 25 % (každý ze čtyř vyhraje čtvrtinu her), takže podíl výher říká,
// jestli balíček hraje jako precon, slabší, nebo silnější.
// Všechno běží v telefonu, bez sítě; výsledek je stejný pro stejný balíček (pevné semínko náhody).

/// Generátor náhodných čísel s pevným semínkem (SplitMix64), ať simulace dává pořád stejný výsledek.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Výsledky proti balíčkům jednoho bracketu.
public struct BracketMatchup: Hashable, Sendable {
    public var bracket: Int
    public var games: Int
    public var wins: Int
    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }

    /// 95% interval spolehlivosti (Wilsonův): kde skutečný podíl výher nejspíš leží.
    public var confidence: ClosedRange<Double> {
        guard games > 0 else { return 0...1 }
        let n = Double(games), p = winRate, z = 1.96
        let center = (p + z * z / (2 * n)) / (1 + z * z / n)
        let margin = z * ((p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()) / (1 + z * z / n)
        return max(0, center - margin)...min(1, center + margin)
    }

    public init(bracket: Int, games: Int, wins: Int) {
        self.bracket = bracket
        self.games = games
        self.wins = wins
    }
}

/// Karta, které simulace nerozumí úplně.
public struct SimulationCardNote: Hashable, Sendable {
    public var name: String
    public var support: EngineSupport

    public init(name: String, support: EngineSupport) {
        self.name = name
        self.support = support
    }
}

public struct BracketSimulation: Hashable, Sendable {
    /// Výsledky podle bracketu soupeřů. Zatím jen proti preconům (Bracket 2).
    public var matchups: [BracketMatchup]
    /// Ve kterém tahu balíček obvykle vyhrává (medián vyhraných her), `nil` když nevyhrál ani jednou.
    public var typicalFinishTurn: Int?
    /// Kolik her se do limitu tahů nerozhodlo.
    public var unfinished: Int
    /// Kolik her vyhrála kombinace dvou karet.
    public var comboWins: Int
    /// Kam balíček podle simulace patří (1–4), viz `playsLike(winRate:)`.
    public var playsLike: Int
    /// Průměrné umístění u stolu (1 = vítěz, 4 = vypadl první).
    public var averagePlace: Double
    /// Proti kolika různým balíčkům se hrálo.
    public var opponentDecks: Int
    /// Karty balíčku, které engine nehraje celé (od těch, kterým nerozumí vůbec).
    public var unreadCards: [SimulationCardNote]
    /// Mana utracená za tah: tvůj balíček a průměr soupeřů.
    public var manaPerTurn: Double
    public var opponentManaPerTurn: Double
    /// Karty líznuté za tah: tvůj balíček a průměr soupeřů.
    public var cardsPerTurn: Double
    public var opponentCardsPerTurn: Double
    /// Jednotlivé hry v pořadí, jak se hrály (pro přehled a přehrání se záznamem).
    public var games: [SimulatedGame]
    public var totalGames: Int { matchups.reduce(0) { $0 + $1.games } }

    public init(
        matchups: [BracketMatchup], typicalFinishTurn: Int?, unfinished: Int, comboWins: Int, playsLike: Int,
        averagePlace: Double = 2.5, opponentDecks: Int = 0, unreadCards: [SimulationCardNote] = [],
        manaPerTurn: Double = 0, opponentManaPerTurn: Double = 0, cardsPerTurn: Double = 0, opponentCardsPerTurn: Double = 0,
        games: [SimulatedGame] = []
    ) {
        self.matchups = matchups
        self.typicalFinishTurn = typicalFinishTurn
        self.unfinished = unfinished
        self.comboWins = comboWins
        self.playsLike = playsLike
        self.averagePlace = averagePlace
        self.opponentDecks = opponentDecks
        self.unreadCards = unreadCards
        self.manaPerTurn = manaPerTurn
        self.opponentManaPerTurn = opponentManaPerTurn
        self.cardsPerTurn = cardsPerTurn
        self.opponentCardsPerTurn = opponentCardsPerTurn
        self.games = games
    }
}

/// Vyrovnaný stůl čtyř hráčů.
public let fairWinRate = 0.25

/// Soupeři pro simulaci: vzorek preconů rozložený přes roky vydání (každý šestý), přečtený jednou.
enum OpponentField {
    static let standard: [EngineDeck] = {
        let all = OpponentDecks.all
        return stride(from: 2, to: all.count, by: 6).map { EngineDeck(all[$0].deck) }
    }()
}

/// Odehraje `games` her u stolu čtyř hráčů proti preconům (výchozí 400).
public func simulateBrackets(_ deck: Deck, games: Int = 400, seed: UInt64 = 0x4B61_7274) -> BracketSimulation {
    simulateBrackets(deck, games: games, seed: seed, field: OpponentField.standard)
}

func simulateBrackets(_ deck: Deck, games: Int, seed: UInt64, field: [EngineDeck]) -> BracketSimulation {
    let hero = EngineDeck(deck)
    var summary = PodSummary()
    var played: [SimulatedGame] = []
    playPod(hero: hero, field: field, games: games, seed: seed ^ UInt64(truncatingIfNeeded: deckSignature(deck))) {
        summary.add($0.result)
        played.append($0.game)
    }
    func perTurn(_ total: Int, _ turns: Int) -> Double { turns > 0 ? Double(total) / Double(turns) : 0 }
    return BracketSimulation(
        matchups: [BracketMatchup(bracket: 2, games: summary.games, wins: summary.wins)],
        typicalFinishTurn: summary.typicalWinTurn, unfinished: summary.draws, comboWins: summary.comboWins,
        playsLike: playsLike(winRate: summary.winRate), averagePlace: summary.averagePlace, opponentDecks: field.count,
        unreadCards: hero.unsupported.map { SimulationCardNote(name: $0.name, support: $0.support) },
        manaPerTurn: perTurn(summary.heroMana, summary.heroTurns), opponentManaPerTurn: perTurn(summary.otherMana, summary.otherTurns),
        cardsPerTurn: perTurn(summary.heroCards, summary.heroTurns), opponentCardsPerTurn: perTurn(summary.otherCards, summary.otherTurns),
        games: played
    )
}

/// Záznam jedné hry ze simulace proti preconům: stejný balíček a stejná hra dají stejný průběh.
public func replayBracketGame(_ deck: Deck, game: SimulatedGame) -> GameReplay {
    replayPodGame(hero: EngineDeck(deck), field: OpponentField.standard, gameSeed: game.seed)
}

/// Kam balíček patří podle podílu výher proti preconům (Bracket 2) u stolu čtyř hráčů:
/// pod 10 % slabší než precon (1), do 40 % jako precon (2), do 65 % vylepšený (3), nad to 4.
public func playsLike(winRate: Double) -> Int {
    switch winRate {
    case ..<0.10: 1
    case ..<0.40: 2
    case ..<0.65: 3
    default: 4
    }
}

/// Otisk balíčku pro semínko: stejné karty dají stejný výsledek, jiný balíček jiný.
private func deckSignature(_ deck: Deck) -> Int {
    var hash: UInt64 = 1_469_598_103_934_665_603
    for entry in (deck.commander + deck.main).sorted(by: { $0.card.name < $1.card.name }) {
        for byte in "\(entry.card.name)×\(entry.quantity);".utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
    return Int(truncatingIfNeeded: hash)
}
