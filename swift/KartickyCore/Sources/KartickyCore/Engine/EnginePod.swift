import Foundation

// Série her u jednoho stolu: tvůj balíček (sedadlo 0) proti soupeřům vylosovaným z pole balíčků.
// Výsledek je stejný pro stejné balíčky a semínko.

/// Souhrn série her z pohledu hráče na sedadle 0.
public struct PodSummary: Sendable, Hashable {
    public var games = 0
    public var wins = 0
    /// Hry, které se do limitu tahů nerozhodly.
    public var draws = 0
    /// Součet umístění (1 = vítěz), průměr přes `averagePlace`.
    public var placeTotal = 0
    public var comboWins = 0
    /// Tahy, ve kterých hrdina vyhrál (pro medián).
    public var winTurns: [Int] = []
    /// Proč hrdina prohrál.
    public var losses: [String: Int] = [:]
    /// Průměry na tah: mana, karty a kouzla hrdiny a průměrného soupeře.
    public var heroTurns = 0
    public var heroMana = 0
    public var heroCards = 0
    public var heroSpells = 0
    public var otherTurns = 0
    public var otherMana = 0
    public var otherCards = 0
    public var otherSpells = 0

    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }
    public var averagePlace: Double { games > 0 ? Double(placeTotal) / Double(games) : 0 }
    public var typicalWinTurn: Int? {
        let sorted = winTurns.sorted()
        return sorted.isEmpty ? nil : sorted[sorted.count / 2]
    }

    mutating func add(_ result: EngineGameResult) {
        games += 1
        if result.winner == 0 {
            wins += 1
            winTurns.append(result.turns)
            if result.comboWin { comboWins += 1 }
        } else if result.winner == nil {
            draws += 1
        }
        placeTotal += result.places[0]
        if let reason = result.reasons[0] { losses[reason.rawValue, default: 0] += 1 }
        heroTurns += result.playerTurns[0]
        heroMana += result.manaSpent[0]
        heroCards += result.cardsDrawn[0]
        heroSpells += result.spellsCast[0]
        for seat in result.places.indices.dropFirst() {
            otherTurns += result.playerTurns[seat]
            otherMana += result.manaSpent[seat]
            otherCards += result.cardsDrawn[seat]
            otherSpells += result.spellsCast[seat]
        }
    }
}

/// Odehraje `games` her: hrdina na sedadle 0 a tři soupeři vylosovaní z `field` (bez opakování u stolu).
/// S `opponents: 1` a balíčky bez velitele jde o souboj formátu na 60 karet (20 životů).
public func simulatePod(
    hero: EngineDeck, field: [EngineDeck], games: Int, seed: UInt64, opponents: Int = 3
) -> PodSummary {
    var summary = PodSummary()
    playPod(hero: hero, field: field, games: games, seed: seed, opponents: opponents) { summary.add($0.result) }
    return summary
}

/// Jedna odehraná hra série: stačí na přehled her a na její přehrání se záznamem (`replayPodGame`).
public struct SimulatedGame: Sendable, Hashable, Identifiable {
    /// Pořadí hry v sérii od 0.
    public var id: Int
    /// Semínko hry: určuje soupeře u stolu, míchání i hody.
    public var seed: UInt64
    /// Jména soupeřů u stolu podle sedadel (hrdina je sedadlo 0).
    public var opponents: [String]
    public var won: Bool
    /// Hra se do limitu tahů nerozhodla.
    public var draw: Bool
    /// Umístění hrdiny (1 = vítěz).
    public var place: Int
    /// Tah, ve kterém hra skončila.
    public var turns: Int
    /// Proč hrdina vypadl (nil = vyhrál nebo se nerozhodlo).
    public var loss: LossReason?
    /// Nejvyšší bracket mezi soupeři u stolu.
    public var tableBracket: Int
    /// Karty, které engine nehraje celé a v téhle hře se objevily: tvoje a soupeřů.
    public var heroUnsupported: [String] = []
    public var opponentUnsupported: [String] = []

    public init(
        id: Int, seed: UInt64, opponents: [String], won: Bool, draw: Bool, place: Int, turns: Int, loss: LossReason?,
        tableBracket: Int = 2
    ) {
        self.tableBracket = tableBracket
        self.id = id
        self.seed = seed
        self.opponents = opponents
        self.won = won
        self.draw = draw
        self.place = place
        self.turns = turns
        self.loss = loss
    }
}

/// Záznam jedné hry tah po tahu.
public struct GameReplay: Sendable, Hashable {
    /// Jména hráčů podle sedadel (0 = tvůj balíček).
    public var players: [String]
    public var turns: [GameLogTurn]
    /// Sedadlo vítěze, nil = nerozhodně.
    public var winner: Int?
    /// Životy na konci hry.
    public var finalLives: [Int]

    public init(players: [String], turns: [GameLogTurn], winner: Int?, finalLives: [Int]) {
        self.players = players
        self.turns = turns
        self.winner = winner
        self.finalLives = finalLives
    }
}

/// Stůl hry: hrdina a soupeři vylosovaní z `field` jen podle semínka hry.
func podTable(hero: EngineDeck, field: [EngineDeck], gameSeed: UInt64, opponents: Int) -> [EngineDeck] {
    var picker = SeededRandom(seed: gameSeed ^ 0xA5A5_5A5A)
    var pool = Array(field.indices)
    var table = [hero]
    for _ in 0..<min(opponents, max(1, pool.count)) {
        if pool.isEmpty { pool = Array(field.indices) }
        let pick = pool.remove(at: Int.random(in: 0..<pool.count, using: &picker))
        table.append(field[pick])
    }
    return table
}

/// Série her: každá hra má vlastní semínko a soupeře odvozené jen ze `seed` a pořadí hry, takže dvě verze
/// hrdinova balíčku hrají stejné hry proti stejným soupeřům (párové porovnání v Tune).
func playPod(
    hero: EngineDeck, field: [EngineDeck], games: Int, seed: UInt64, opponents: Int = 3,
    each: ((game: SimulatedGame, result: EngineGameResult)) -> Void
) {
    guard !field.isEmpty, games > 0 else { return }
    var random = SeededRandom(seed: seed)
    let seeds = (0..<games).map { _ in random.next() }
    // Hry jsou na sobě nezávislé: běží na všech jádrech najednou, výsledky se předají v pořadí.
    let results = PodResults(count: games)
    DispatchQueue.concurrentPerform(iterations: games) { index in
        let gameSeed = seeds[index]
        let table = podTable(hero: hero, field: field, gameSeed: gameSeed, opponents: opponents)
        let result = EngineGame(decks: table, seed: gameSeed, learnedValue: true).run()
        let game = SimulatedGame(
            id: index, seed: gameSeed, opponents: table.dropFirst().map(\.name), won: result.winner == 0,
            draw: result.winner == nil, place: result.places[0], turns: result.turns, loss: result.reasons[0],
            tableBracket: table.dropFirst().map(\.bracket).max() ?? 2
        )
        var recorded = game
        recorded.heroUnsupported = result.unsupported.first ?? []
        recorded.opponentUnsupported = Array(Set(result.unsupported.dropFirst().joined())).sorted()
        results.set(index, (recorded, result))
    }
    for entry in results.all { each(entry) }
}

/// Výsledky her z více vláken najednou (každé vlákno píše jen do svého políčka).
private final class PodResults: @unchecked Sendable {
    private var slots: [(game: SimulatedGame, result: EngineGameResult)?]
    private let lock = NSLock()

    init(count: Int) { slots = Array(repeating: nil, count: count) }

    func set(_ index: Int, _ value: (game: SimulatedGame, result: EngineGameResult)) {
        lock.lock()
        slots[index] = value
        lock.unlock()
    }

    var all: [(game: SimulatedGame, result: EngineGameResult)] { slots.compactMap(\.self) }
}

/// Přehraje jednu hru série znovu se záznamem: stejné semínko dá stejnou hru.
func replayPodGame(hero: EngineDeck, field: [EngineDeck], gameSeed: UInt64, opponents: Int = 3) -> GameReplay {
    let table = podTable(hero: hero, field: field, gameSeed: gameSeed, opponents: opponents)
    let game = EngineGame(decks: table, seed: gameSeed, log: true, learnedValue: true)
    let result = game.run()
    return GameReplay(players: table.map(\.name), turns: game.log ?? [], winner: result.winner, finalLives: game.players.map(\.life))
}
