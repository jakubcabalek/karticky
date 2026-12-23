import Foundation

// Kurzy a tipy uložené u hry: co aplikace před hrou odhadla a kdo komu věřil. Zůstávají v rozehrané
// hře i v záznamu pro statistiky, takže jde po čase říct, jak kurzy sedí a kdo umí tipovat.

/// Kurzy jedné hry. Všechna pole jsou podle sedadel (stejné pořadí jako `LifeGame.players` a `MatchRecord.seats`).
public struct GameOdds: Hashable, Sendable, Codable {
    /// Ukázaná šance na výhru, součet 1.
    public var chances: [Double]
    /// Kolik her v simulaci hráč vyhrál (syrový výsledek enginu, ze kterého se kurzy dolaďují).
    public var engineWins: [Int]
    /// Komu hráč na tomhle sedadle věří (index sedadla), nil = netipoval.
    public var tips: [Int?]

    public init(chances: [Double], engineWins: [Int], tips: [Int?]? = nil) {
        self.chances = chances
        self.engineWins = engineWins
        self.tips = tips ?? Array(repeating: nil, count: chances.count)
    }

    /// Sedadlo s nejvyšší šancí.
    public var favourite: Int? { chances.indices.max { chances[$0] < chances[$1] } }

    /// Patří ke stolu s tolika hráči a dává smysl.
    public func isValid(players: Int) -> Bool {
        players > 1 && chances.count == players && engineWins.count == players && tips.count == players
            && chances.allSatisfy { $0.isFinite && (0...1).contains($0) } && engineWins.allSatisfy { $0 >= 0 }
            && tips.allSatisfy { $0.map((0..<players).contains) ?? true }
    }
}

extension GameOdds {
    init?(json value: JSONValue, players: Int) {
        guard let chances = value["chances"]?.arrayValue?.compactMap(\.numberValue),
              let wins = value["engineWins"]?.arrayValue?.compactMap(\.numberValue),
              wins.allSatisfy({ $0.isFinite && abs($0) < 1e9 }) else { return nil }
        let tips = value["tips"]?.arrayValue?.map { tip in
            tip.numberValue.flatMap { $0.isFinite && abs($0) < 1e9 ? Int($0) : nil }
        }
        self.init(chances: chances, engineWins: wins.map { Int($0) }, tips: tips)
        guard isValid(players: players) else { return nil }
    }

    var json: JSONValue {
        .object([
            "chances": .array(chances.map(JSONValue.number)),
            "engineWins": .array(engineWins.map { .number(Double($0)) }),
            "tips": .array(tips.map { $0.map { .number(Double($0)) } ?? .null }),
        ])
    }
}

/// Procenta bez desetin, která dávají dohromady přesně 100 (zbytek dostanou největší desetinné části).
/// Kdo má nenulovou šanci, má aspoň 1 %.
public func wholePercents(_ chances: [Double]) -> [Int] {
    let total = chances.reduce(0, +)
    guard total > 0, chances.count <= 100 else { return chances.map { _ in 0 } }
    let exact = chances.map { $0 / total * 100 }
    var result = exact.map { $0 > 0 ? max(1, Int($0)) : 0 }
    let order = exact.indices.sorted { left, right in
        let (a, b) = (exact[left] - Double(result[left]), exact[right] - Double(result[right]))
        return a == b ? left < right : a > b
    }
    var missing = 100 - result.reduce(0, +)
    for index in order where missing > 0 && exact[index] > 0 {
        result[index] += 1
        missing -= 1
    }
    // Zvednutí na 1 % mohlo součet přetáhnout: ubere se nejsilnějšímu.
    while missing < 0, let top = result.indices.max(by: { result[$0] < result[$1] }) {
        result[top] -= 1
        missing += 1
    }
    return result
}

// MARK: - Kronika party

/// Největší překvapení: vítěz s nejmenší šancí.
public struct OddsUpset: Hashable, Sendable {
    public var name: String
    public var chance: Double
    public var deck: String?
    public var playedAt: String
}

/// Jak hráč tipuje.
public struct TipsterRow: Hashable, Sendable, Identifiable {
    public var playerKey: String
    public var name: String
    public var tips: Int
    public var hits: Int
    public var id: String { playerKey }
}

/// Jak kurzy sedí se skutečností: kolikrát vyhrál favorit a kolikrát podle kurzů měl.
public struct OddsRecord: Hashable, Sendable {
    public var games = 0
    public var favouriteWins = 0
    public var expectedFavouriteWins = 0.0
}

public struct OddsChronicle: Hashable, Sendable {
    public var upset: OddsUpset?
    /// Nejlepší tipéři první.
    public var tipsters: [TipsterRow] = []
    public var record = OddsRecord()

    /// Nejlepší tipéři: všichni se stejným výsledkem jako první. Prázdné, dokud nikdo netrefil.
    public var bestTipsters: [TipsterRow] {
        guard let best = tipsters.first, best.hits > 0 else { return [] }
        return tipsters.filter { $0.hits == best.hits && $0.tips == best.tips }
    }

    public init(_ matches: [MatchRecord]) {
        var rows: [String: TipsterRow] = [:]
        // Od nejstarší, ať u hráče zůstane jeho poslední jméno.
        for match in sortMatches(matches).reversed() where !match.isDeleted {
            guard let odds = match.odds, odds.isValid(players: match.seats.count),
                  match.winners.count == 1, let winner = match.seats.firstIndex(where: \.won) else { continue }
            let chance = odds.chances[winner]
            record.games += 1
            if let favourite = odds.favourite {
                record.expectedFavouriteWins += odds.chances[favourite]
                if favourite == winner { record.favouriteWins += 1 }
            }
            if chance < 1 / Double(match.seats.count), chance < upset?.chance ?? 1 {
                let seat = match.seats[winner]
                upset = OddsUpset(name: seat.name, chance: chance, deck: seat.deck?.name, playedAt: match.playedAt)
            }
            for (seat, tip) in zip(match.seats, odds.tips) {
                guard let tip else { continue }
                var row = rows[seat.playerKey] ?? TipsterRow(playerKey: seat.playerKey, name: seat.name, tips: 0, hits: 0)
                row.name = seat.name
                row.tips += 1
                if tip == winner { row.hits += 1 }
                rows[seat.playerKey] = row
            }
        }
        tipsters = rows.values.sorted {
            $0.hits != $1.hits ? $0.hits > $1.hits : $0.tips != $1.tips ? $0.tips < $1.tips : $0.name < $1.name
        }
    }
}

public extension MatchRecord {
    /// Shrnutí po hře: „Vyhrála šance 22 %, trefil to Tomáš.“ Nil = hra bez kurzů.
    var oddsSummary: String? {
        guard let odds, odds.isValid(players: seats.count), winners.count == 1,
              let winner = seats.firstIndex(where: \.won) else { return nil }
        let chance = "Šance vítěze před hrou: \(wholePercents(odds.chances)[winner]) %."
        guard odds.tips.contains(where: { $0 != nil }) else { return chance }
        let right = zip(seats, odds.tips).filter { $0.1 == winner }.map(\.0.name)
        return chance + (right.isEmpty ? " Netrefil to nikdo." : " Správný tip: \(right.joined(separator: ", ")).")
    }
}
