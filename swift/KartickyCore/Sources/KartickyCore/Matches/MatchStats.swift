import Foundation

// Statistiky a rozbor her: jak se hráči daří celkově, s jednotlivými balíčky, proti komu,
// když začíná, na co prohrává. Ve hře pro více hráčů není 50 % průměr: ve čtyřech vyhrává
// náhodný hráč ve 25 % her. Proto se vedle procenta výher počítá i „očekávané“ (součet
// 1 / počet hráčů) a výkon se hodnotí proti němu.

public extension MatchDeck {
    /// Balíček z knihovny: barvy velitele (bez velitele barvy karet), jméno velitele.
    init(deck: Deck) {
        let played = deck.commander + deck.main
        let letters = deck.commander.isEmpty
            ? played.flatMap { $0.card.colors.isEmpty ? $0.card.colorIdentity : $0.card.colors }
            : deck.commander.flatMap(\.card.colorIdentity)
        let order = ["W", "U", "B", "R", "G"]
        self.init(
            id: deck.id, name: deck.name,
            colors: order.filter(Set(letters).contains),
            commander: deck.commander.isEmpty ? nil : deck.commander.map { $0.card.printedName ?? $0.card.name }.joined(separator: " a ")
        )
    }
}

/// Výsledky jedné skupiny her (celkem, s balíčkem, proti soupeři …).
public struct WinRecord: Hashable, Sendable {
    public var games = 0
    public var wins = 0
    /// Kolik výher by měl náhodný hráč (součet 1 / počet hráčů).
    public var expectedWins = 0.0

    public init(games: Int = 0, wins: Int = 0, expectedWins: Double = 0) {
        self.games = games
        self.wins = wins
        self.expectedWins = expectedWins
    }

    public var losses: Int { games - wins }
    public var winRate: Double { games == 0 ? 0 : Double(wins) / Double(games) }
    public var expectedRate: Double { games == 0 ? 0 : expectedWins / Double(games) }
    /// Výhry proti očekávání: 1 = jako náhoda, 2 = dvakrát častěji.
    public var performance: Double { expectedWins == 0 ? 0 : Double(wins) / expectedWins }

    mutating func add(_ match: MatchRecord, won: Bool) {
        games += 1
        if won { wins += 1 }
        expectedWins += 1 / Double(max(1, match.seats.count))
    }
}

/// Jak se hráči daří s jedním balíčkem.
public struct DeckResult: Hashable, Sendable, Identifiable {
    public var deck: MatchDeck
    public var record: WinRecord
    public var lastPlayed: String
    /// Výsledky od nejnovější hry (true = výhra), nejvýš 10.
    public var form: [Bool]
    public var id: String { deck.key }
}

/// Jak to jde proti jednomu soupeři (hry, ve kterých hráli oba).
public struct OpponentResult: Hashable, Sendable, Identifiable {
    public var playerKey: String
    public var name: String
    public var games: Int
    /// Vyhrál jsem já.
    public var myWins: Int
    /// Vyhrál soupeř.
    public var theirWins: Int
    /// Soupeřovy balíčky v těch hrách (od nejčastějšího).
    public var decks: [String]
    public var id: String { playerKey }
}

/// Celkové statistiky jednoho hráče.
public struct PlayerStats: Hashable, Sendable {
    public var playerKey: String
    public var name: String
    public var overall = WinRecord()
    public var decks: [DeckResult] = []
    public var opponents: [OpponentResult] = []
    /// Výsledky podle formátu (`MatchRecord.format`, nil = neznámý).
    public var formats: [String: WinRecord] = [:]
    public var wentFirst = WinRecord()
    public var wentLater = WinRecord()
    public var defeats: [DefeatKind: Int] = [:]
    /// Od nejnovější hry, nejvýš 10.
    public var form: [Bool] = []
    /// Aktuální série: kladná = výhry v řadě, záporná = prohry.
    public var streak = 0
    public var averageMinutes: Int?
}

public extension PlayerStats {
    /// Statistiky hráče ze všech her, kde seděl u stolu (smazané se nepočítají).
    init(playerKey: String, name: String, matches: [MatchRecord]) {
        self.init(playerKey: playerKey, name: name)
        let mine = sortMatches(matches).filter { !$0.isDeleted && $0.seat(for: playerKey) != nil }
        var decks: [String: DeckResult] = [:]
        var opponents: [String: OpponentTally] = [:]
        var minutes: [Int] = []
        for match in mine {
            guard let seat = match.seat(for: playerKey) else { continue }
            overall.add(match, won: seat.won)
            formats[match.format ?? "", default: WinRecord()].add(match, won: seat.won)
            if match.seats.contains(where: \.wentFirst) {
                if seat.wentFirst { wentFirst.add(match, won: seat.won) } else { wentLater.add(match, won: seat.won) }
            }
            if let defeat = seat.defeat, !seat.won { defeats[defeat, default: 0] += 1 }
            if form.count < 10 { form.append(seat.won) }
            if let duration = match.durationMinutes { minutes.append(duration) }
            if let deck = seat.deck {
                var result = decks[deck.key] ?? DeckResult(deck: deck, record: WinRecord(), lastPlayed: match.playedAt, form: [])
                result.record.add(match, won: seat.won)
                if result.form.count < 10 { result.form.append(seat.won) }
                decks[deck.key] = result
            }
            for other in match.seats where other.playerKey != playerKey {
                var entry = opponents[other.playerKey] ?? OpponentTally(name: other.name)
                entry.games += 1
                if seat.won { entry.mine += 1 }
                if other.won { entry.theirs += 1 }
                if let deck = other.deck { entry.decks[deck.name, default: 0] += 1 }
                opponents[other.playerKey] = entry
            }
        }
        streak = Self.streak(form)
        averageMinutes = minutes.isEmpty ? nil : minutes.reduce(0, +) / minutes.count
        self.decks = decks.values.sorted { lhs, rhs in
            lhs.record.games == rhs.record.games ? lhs.lastPlayed > rhs.lastPlayed : lhs.record.games > rhs.record.games
        }
        self.opponents = opponents.map { key, entry in
            OpponentResult(
                playerKey: key, name: entry.name, games: entry.games, myWins: entry.mine, theirWins: entry.theirs,
                decks: entry.decks.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
            )
        }
        .sorted { $0.games == $1.games ? $0.name < $1.name : $0.games > $1.games }
    }

    func deck(_ key: String) -> DeckResult? { decks.first { $0.deck.key == key } }

    private struct OpponentTally {
        var name: String
        var games = 0
        var mine = 0
        var theirs = 0
        var decks: [String: Int] = [:]
    }

    private static func streak(_ form: [Bool]) -> Int {
        guard let first = form.first else { return 0 }
        let length = form.prefix { $0 == first }.count
        return first ? length : -length
    }
}

// MARK: - Žebříček party

/// Hráč v žebříčku party: kolik her, výher a s čím mu to jde nejlíp.
public struct LeaderboardRow: Hashable, Sendable, Identifiable {
    public var playerKey: String
    public var name: String
    public var record: WinRecord
    public var bestDeck: String?
    public var id: String { playerKey }
}

/// Všichni hráči s aplikací z her party, seřazení podle výkonu proti náhodě (min. 1 hra).
public func leaderboard(_ matches: [MatchRecord], playerKeys: [String]? = nil) -> [LeaderboardRow] {
    let live = matches.filter { !$0.isDeleted }
    var names: [String: String] = [:]
    for match in sortMatches(live).reversed() {
        for seat in match.seats where seat.profileId != nil { names[seat.playerKey] = seat.name }
    }
    let keys = playerKeys ?? Array(names.keys)
    return keys.compactMap { key -> LeaderboardRow? in
        let stats = PlayerStats(playerKey: key, name: names[key] ?? "", matches: live)
        guard stats.overall.games > 0 else { return nil }
        let best = stats.decks.filter { $0.record.games >= 2 }.max { $0.record.performance < $1.record.performance }
        return LeaderboardRow(playerKey: key, name: names[key] ?? "", record: stats.overall, bestDeck: best?.deck.name)
    }
    .sorted { lhs, rhs in
        lhs.record.performance == rhs.record.performance ? lhs.record.wins > rhs.record.wins : lhs.record.performance > rhs.record.performance
    }
}

// MARK: - Rozbor

/// Postřeh z rozboru: krátká věta a jestli je to dobrá, nebo špatná zpráva.
public struct Insight: Hashable, Sendable {
    public enum Tone: String, Sendable { case good, bad, neutral }
    public var text: String
    public var tone: Tone

    public init(_ text: String, _ tone: Tone) {
        self.text = text
        self.tone = tone
    }
}

public extension PlayerStats {
    /// Nejméně her, aby se z nich dalo něco vyvozovat.
    static let minimumGames = 3

    /// Rozbor lidskou řečí, nejdůležitější první. Jen z dost velkého vzorku.
    var insights: [Insight] {
        var result: [Insight] = []
        let minimum = Self.minimumGames
        guard overall.games >= minimum else {
            if overall.games > 0 {
                result.append(Insight("Na rozbor jsou potřeba aspoň \(gamesCount(minimum)), zatím \(gamesCount(overall.games)).", .neutral))
            }
            return result
        }

        let performance = overall.performance
        if performance >= 1.25 {
            result.append(Insight(
                "Vyhráváš \(percent(overall.winRate)) her, náhodný hráč u stejných stolů by měl \(percent(overall.expectedRate)).", .good
            ))
        } else if performance <= 0.75 {
            result.append(Insight(
                "Vyhráváš \(percent(overall.winRate)) her, méně než náhodný hráč u stejných stolů (\(percent(overall.expectedRate))).", .bad
            ))
        } else {
            result.append(Insight(
                "Vyhráváš \(percent(overall.winRate)) her, zhruba jako průměr u stejných stolů (\(percent(overall.expectedRate))).", .neutral
            ))
        }

        if streak >= 3 { result.append(Insight("Máš za sebou \(streak) \(streak <= 4 ? "výhry" : "výher") v řadě.", .good)) }
        if streak <= -3 { result.append(Insight("\(-streak <= 4 ? "Poslední" : "Posledních") \(gamesCount(-streak)) bez výhry. Zkus jiný balíček?", .bad)) }

        let tested = decks.filter { $0.record.games >= minimum }
        if tested.count >= 2, let best = tested.max(by: { $0.record.performance < $1.record.performance }),
           let worst = tested.min(by: { $0.record.performance < $1.record.performance }), best != worst {
            result.append(Insight(
                "Nejlíp ti jde \(best.deck.name): \(best.record.wins) z \(gamesWord(best.record.games)) (\(percent(best.record.winRate))).", .good
            ))
            if worst.record.performance < 0.8 {
                result.append(Insight(
                    "\(worst.deck.name) zaostává: \(worst.record.wins) z \(gamesWord(worst.record.games)) (\(percent(worst.record.winRate))).", .bad
                ))
            }
        } else if let only = tested.first {
            result.append(Insight(
                "S \(only.deck.name) máš \(only.record.wins) z \(gamesWord(only.record.games)) (\(percent(only.record.winRate))).",
                only.record.performance >= 1 ? .good : .neutral
            ))
        }

        if let nemesis = opponents.filter({ $0.games >= minimum && $0.theirWins > $0.myWins }).max(by: { lhs, rhs in
            Double(lhs.theirWins - lhs.myWins) / Double(lhs.games) < Double(rhs.theirWins - rhs.myWins) / Double(rhs.games)
        }) {
            let deck = nemesis.decks.first.map { ", nejčastěji s \($0)" } ?? ""
            result.append(Insight(
                "\(nemesis.name) tě poráží: ve společných hrách je to \(nemesis.myWins) : \(nemesis.theirWins) "
                    + "(\(gamesCount(nemesis.games)))\(deck).", .bad
            ))
        }
        if let victim = opponents.filter({ $0.games >= minimum && $0.myWins > $0.theirWins }).max(by: { lhs, rhs in
            Double(lhs.myWins - lhs.theirWins) / Double(lhs.games) < Double(rhs.myWins - rhs.theirWins) / Double(rhs.games)
        }) {
            result.append(Insight(
                "Proti hráči \(victim.name) se ti daří: ve společných hrách je to \(victim.myWins) : \(victim.theirWins) "
                    + "(\(gamesCount(victim.games))).", .good
            ))
        }

        if wentFirst.games >= 2, wentLater.games >= 2 {
            let difference = wentFirst.winRate - wentLater.winRate
            if abs(difference) >= 0.15 {
                result.append(Insight(
                    "Když začínáš, vyhráváš \(percent(wentFirst.winRate)), jinak \(percent(wentLater.winRate)).", difference > 0 ? .neutral : .good
                ))
            }
        }

        let losses = defeats.values.reduce(0, +)
        if losses >= minimum, let top = defeats.max(by: { $0.value == $1.value ? $0.key.rawValue > $1.key.rawValue : $0.value < $1.value }),
           top.key != .other, Double(top.value) / Double(losses) >= 0.4 {
            let advice: String = switch top.key {
            case .commander: " Hlídej velitele soupeřů, přidej odstranění nebo blokaře."
            case .poison: " Proti infectu se vyplatí víc odstranění stvoření."
            case .life: ""
            case .conceded: " Možná se vzdáváš moc brzy."
            case .other: ""
            }
            result.append(Insight("Nejčastěji prohráváš takto: \(top.key.label.lowercased()) (\(top.value) z \(losses)).\(advice)", .neutral))
        }
        return result
    }
}

/// Po „z“: „z 1 hry“, „z 5 her“.
public func gamesWord(_ count: Int) -> String {
    count == 1 ? "1 hry" : "\(count) her"
}

/// „1 hra“, „2 hry“, „5 her“.
public func gamesCount(_ count: Int) -> String {
    switch abs(count) {
    case 1: "\(count) hra"
    case 2...4: "\(count) hry"
    default: "\(count) her"
    }
}

/// „67 %“ (česky s mezerou).
public func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded())) %"
}
