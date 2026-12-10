import Foundation

// Další pohledy na odehrané hry: velitelé, barvy many, velikost stolu, souboje balíčků,
// meta party (kdo s čím hraje a jak to funguje) a vývoj úspěšnosti v čase pro grafy.
// Všechno počítá výhry i „průměr u stolu“ (1 / počet hráčů), jako `PlayerStats`.

/// Výsledky jedné skupiny her (velitel, barva, velikost stolu …).
public struct GroupResult: Hashable, Sendable, Identifiable {
    public var key: String
    public var label: String
    /// Barvy jako písmena W U B R G (u velitele a barvy), jinak prázdné.
    public var colors: [String]
    public var record: WinRecord
    public var id: String { key }

    public init(key: String, label: String, colors: [String] = [], record: WinRecord = WinRecord()) {
        self.key = key
        self.label = label
        self.colors = colors
        self.record = record
    }
}

/// Můj balíček proti jednomu soupeřovu balíčku (hry, kde byly oba u stolu).
public struct MatchupResult: Hashable, Sendable, Identifiable {
    /// Soupeřův balíček a kdo s ním hrál.
    public var deck: MatchDeck
    public var owner: String
    public var games: Int
    public var myWins: Int
    public var theirWins: Int
    public var id: String { "\(owner)|\(deck.key)" }
}

/// Bod grafu vývoje: hra v pořadí od nejstarší, klouzavé procento výher a průměr u stolu.
public struct TrendPoint: Hashable, Sendable, Identifiable {
    public var index: Int
    public var playedAt: String
    public var won: Bool
    /// Procento výher z posledních `window` her (včetně této).
    public var rollingRate: Double
    /// Průměr u stolu za stejné hry.
    public var rollingExpected: Double
    /// Procento výher od začátku.
    public var cumulativeRate: Double
    public var id: Int { index }
}

/// Měsíc pro sloupcový graf: „2026-11“ a výsledky za něj.
public struct MonthResult: Hashable, Sendable, Identifiable {
    public var month: String
    public var record: WinRecord
    public var id: String { month }
}

private let manaOrder = ["W", "U", "B", "R", "G"]

/// Moje hry (nejstarší první), ve kterých seděl hráč `playerKey`; smazané se nepočítají.
private func chronological(_ playerKey: String, _ matches: [MatchRecord]) -> [(MatchRecord, MatchSeat)] {
    sortMatches(matches).reversed().compactMap { match in
        guard !match.isDeleted, let seat = match.seat(for: playerKey) else { return nil }
        return (match, seat)
    }
}

private func sortedGroups(_ groups: [String: GroupResult]) -> [GroupResult] {
    groups.values.sorted { lhs, rhs in
        lhs.record.games == rhs.record.games ? lhs.label < rhs.label : lhs.record.games > rhs.record.games
    }
}

// MARK: - Velitelé, barvy, stůl

/// Moje výsledky podle velitele (stejný velitel v různých balíčcích se sčítá).
public func commanderResults(playerKey: String, matches: [MatchRecord]) -> [GroupResult] {
    var groups: [String: GroupResult] = [:]
    for (match, seat) in chronological(playerKey, matches) {
        guard let commander = seat.deck?.commander, !commander.isEmpty else { continue }
        let key = commander.lowercased()
        var group = groups[key] ?? GroupResult(key: key, label: commander, colors: seat.deck?.colors ?? [])
        group.record.add(match, won: seat.won)
        groups[key] = group
    }
    return sortedGroups(groups)
}

/// Moje výsledky podle barvy many: hra se počítá u každé barvy balíčku (bezbarvý balíček jako „C“).
public func colorResults(playerKey: String, matches: [MatchRecord]) -> [GroupResult] {
    var groups: [String: GroupResult] = [:]
    for (match, seat) in chronological(playerKey, matches) {
        guard let deck = seat.deck else { continue }
        let letters = deck.colors.isEmpty ? ["C"] : deck.colors
        for letter in letters {
            var group = groups[letter] ?? GroupResult(key: letter, label: letter, colors: [letter])
            group.record.add(match, won: seat.won)
            groups[letter] = group
        }
    }
    return (manaOrder + ["C"]).compactMap { groups[$0] }
}

/// Moje výsledky podle počtu hráčů u stolu („2 hráči“, „4 hráči“ …).
public func tableSizeResults(playerKey: String, matches: [MatchRecord]) -> [GroupResult] {
    var groups: [Int: GroupResult] = [:]
    for (match, seat) in chronological(playerKey, matches) {
        let size = match.seats.count
        var group = groups[size] ?? GroupResult(key: "\(size)", label: size <= 4 ? "\(size) hráči" : "\(size) hráčů")
        group.record.add(match, won: seat.won)
        groups[size] = group
    }
    return groups.keys.sorted().compactMap { groups[$0] }
}

// MARK: - Souboje balíčků

/// Jak si můj balíček (`deckKey`, nil = všechny moje balíčky) vede proti balíčkům soupeřů.
public func deckMatchups(playerKey: String, deckKey: String? = nil, matches: [MatchRecord]) -> [MatchupResult] {
    var results: [String: MatchupResult] = [:]
    for (match, seat) in chronological(playerKey, matches) {
        if let deckKey, seat.deck?.key != deckKey { continue }
        for other in match.seats where other.playerKey != playerKey {
            guard let deck = other.deck else { continue }
            let id = "\(other.playerKey)|\(deck.key)"
            var result = results[id] ?? MatchupResult(deck: deck, owner: other.name, games: 0, myWins: 0, theirWins: 0)
            result.games += 1
            if seat.won { result.myWins += 1 }
            if other.won { result.theirWins += 1 }
            result.owner = other.name
            results[id] = result
        }
    }
    return results.values.sorted { lhs, rhs in
        lhs.games == rhs.games ? lhs.deck.name < rhs.deck.name : lhs.games > rhs.games
    }
}

// MARK: - Meta party

/// Všichni velitelé ze všech her (všech hráčů): kolikrát se hráli a jak často vyhráli.
/// Ukazuje, co je v partě silné.
public func metaCommanders(_ matches: [MatchRecord]) -> [GroupResult] {
    var groups: [String: GroupResult] = [:]
    for match in matches where !match.isDeleted {
        for seat in match.seats {
            guard let commander = seat.deck?.commander, !commander.isEmpty else { continue }
            let key = commander.lowercased()
            var group = groups[key] ?? GroupResult(key: key, label: commander, colors: seat.deck?.colors ?? [])
            group.record.add(match, won: seat.won)
            groups[key] = group
        }
    }
    return sortedGroups(groups)
}

// MARK: - Vývoj v čase

/// Body grafu vývoje od nejstarší hry. `window` = kolik posledních her se průměruje.
/// Jen moje hry s balíčkem `deckKey`, když je zadaný.
public func winRateTrend(playerKey: String, deckKey: String? = nil, matches: [MatchRecord], window: Int = 10) -> [TrendPoint] {
    let games = chronological(playerKey, matches).filter { deckKey == nil || $0.1.deck?.key == deckKey }
    var points: [TrendPoint] = []
    var wins = 0
    for (index, (match, seat)) in games.enumerated() {
        if seat.won { wins += 1 }
        let recent = games[max(0, index - max(1, window) + 1)...index]
        var record = WinRecord()
        for (recentMatch, recentSeat) in recent { record.add(recentMatch, won: recentSeat.won) }
        points.append(TrendPoint(
            index: index + 1, playedAt: match.playedAt, won: seat.won,
            rollingRate: record.winRate, rollingExpected: record.expectedRate,
            cumulativeRate: Double(wins) / Double(index + 1)
        ))
    }
    return points
}

/// Výsledky po měsících (podle začátku hry), od nejstaršího.
public func monthlyResults(playerKey: String, matches: [MatchRecord]) -> [MonthResult] {
    var months: [String: WinRecord] = [:]
    for (match, seat) in chronological(playerKey, matches) {
        let month = String(match.playedAt.prefix(7))
        guard month.count == 7 else { continue }
        months[month, default: WinRecord()].add(match, won: seat.won)
    }
    return months.keys.sorted().compactMap { month in months[month].map { MonthResult(month: month, record: $0) } }
}

// MARK: - Další postřehy

public extension PlayerStats {
    /// Postřehy z velitelů, barev a velikosti stolu (doplňují `insights`).
    func breakdownInsights(matches: [MatchRecord]) -> [Insight] {
        var result: [Insight] = []
        let minimum = Self.minimumGames
        let sizes = tableSizeResults(playerKey: playerKey, matches: matches).filter { $0.record.games >= minimum }
        if sizes.count >= 2,
           let best = sizes.max(by: { $0.record.performance < $1.record.performance }),
           let worst = sizes.min(by: { $0.record.performance < $1.record.performance }),
           best.record.performance - worst.record.performance >= 0.5 {
            result.append(Insight(
                "Nejvíc ti sedí stůl, kde jsou \(best.label): \(percent(best.record.winRate)) výher (průměr \(percent(best.record.expectedRate))).",
                .neutral
            ))
        }
        let colors = colorResults(playerKey: playerKey, matches: matches).filter { $0.record.games >= minimum }
        if colors.count >= 2, let best = colors.max(by: { $0.record.performance < $1.record.performance }),
           best.record.performance >= 1.25 {
            result.append(Insight(
                "Nejlíp ti jdou \(colorName(best.key)) balíčky: \(best.record.wins) z \(gamesWord(best.record.games)).", .good
            ))
        }
        let trend = winRateTrend(playerKey: playerKey, matches: matches)
        if trend.count >= 2 * 10, let last = trend.last {
            let before = trend[trend.count - 11]
            let change = last.rollingRate - before.rollingRate
            if change >= 0.2 {
                result.append(Insight("Zlepšuješ se: posledních 10 her \(percent(last.rollingRate)), předtím \(percent(before.rollingRate)).", .good))
            } else if change <= -0.2 {
                result.append(Insight("Poslední dobou se nedaří: posledních 10 her \(percent(last.rollingRate)), předtím \(percent(before.rollingRate)).", .bad))
            }
        }
        return result
    }
}

/// Barva many jako přídavné jméno k „balíčky“: „bílé“, „modré“ …
public func colorName(_ letter: String) -> String {
    switch letter {
    case "W": "bílé"
    case "U": "modré"
    case "B": "černé"
    case "R": "červené"
    case "G": "zelené"
    default: "bezbarvé"
    }
}
