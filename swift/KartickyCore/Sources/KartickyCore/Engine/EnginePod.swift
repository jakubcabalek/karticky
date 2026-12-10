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
    playPod(hero: hero, field: field, games: games, seed: seed, opponents: opponents) { summary.add($0) }
    return summary
}

/// Série her: každá hra má vlastní semínko a soupeře odvozené jen ze `seed` a pořadí hry, takže dvě verze
/// hrdinova balíčku hrají stejné hry proti stejným soupeřům (párové porovnání v Tune).
func playPod(
    hero: EngineDeck, field: [EngineDeck], games: Int, seed: UInt64, opponents: Int = 3,
    each: (EngineGameResult) -> Void
) {
    guard !field.isEmpty else { return }
    var random = SeededRandom(seed: seed)
    for _ in 0..<games {
        let gameSeed = random.next()
        var picker = SeededRandom(seed: gameSeed ^ 0xA5A5_5A5A)
        var pool = Array(field.indices)
        var table = [hero]
        for _ in 0..<min(opponents, max(1, pool.count)) {
            if pool.isEmpty { pool = Array(field.indices) }
            let pick = pool.remove(at: Int.random(in: 0..<pool.count, using: &picker))
            table.append(field[pick])
        }
        each(EngineGame(decks: table, seed: gameSeed).run())
    }
}
