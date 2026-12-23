import Foundation

// Kurzy stolu: engine odehraje stovky her s balíčky, které jsou opravdu u stolu, a z výsledků
// se spočítá šance každého hráče.
//
// Syrový výsledek enginu se neukazuje. Engine nehraje všechny karty celé a rozdíly mezi balíčky přehání,
// proto se dolaďuje ve dvou krocích (`OddsModel`):
// 1. Stlačení rozdílů. Výchozí síla 0,45 je změřená: 30 balíčků, které hrály stejné souboje u nás i ve
//    Forge (docs/forge-srovnani.md), regrese logitů podílu výher dává 0,41 až 0,46.
// 2. Skutečné hry party. Kdo (a s čím) doopravdy vyhrává častěji, než engine čekal, má šanci vyšší.
//    Podle her s uloženými kurzy se ladí i samotné stlačení.

// MARK: - Simulace

/// Hry odehrané u jednoho stolu.
public struct TableTally: Hashable, Sendable {
    /// Výhry podle sedadel.
    public var wins: [Int]
    /// Odehrané hry včetně nerozhodnutých.
    public var games = 0

    public init(players: Int) { wins = Array(repeating: 0, count: players) }

    public init(wins: [Int], games: Int) {
        self.wins = wins
        self.games = games
    }
}

/// Stůl připravený k simulaci: karty přečtené jednou, hry se přidávají po dávkách.
public struct TableSimulator: Sendable {
    /// Nil = balíček neznáme, v každé hře ho zastoupí náhodný hotový balíček.
    private let decks: [EngineDeck?]
    private let field: [EngineDeck]
    private let seed: UInt64
    private let life: Int?

    /// `decks` podle sedadel. `commander: false` = hra na 60 karet (neznámý balíček zastoupí turnajový).
    public init(decks: [Deck?], commander: Bool = true, life: Int? = nil, seed: UInt64 = 0x5374_756C) {
        self.decks = decks.map { deck in deck.flatMap { isSimulable($0) ? EngineDeck($0) : nil } }
        if self.decks.contains(where: { $0 == nil }) {
            field = commander ? Self.precons : Self.tournament
        } else {
            field = []
        }
        self.life = life
        self.seed = seed
    }

    /// Zástupci neznámého balíčku: osm hotových balíčků rozložených přes roky vydání (celé pole soupeřů
    /// z hodnocení bracketu by se četlo přes půl minuty).
    private static let precons = spread(OpponentDecks.all)
    private static let tournament = spread(OpponentDecks.duel)

    private static func spread(_ decks: [OpponentDeck]) -> [EngineDeck] {
        stride(from: 0, to: decks.count, by: max(1, decks.count / 8)).prefix(8).map { EngineDeck(decks[$0].deck) }
    }

    public var players: Int { decks.count }

    /// Odehraje dalších `count` her a přičte je k `tally`. Hra má semínko podle svého pořadí, takže
    /// výsledek nezávisí na velikosti dávek.
    public func play(_ count: Int, adding tally: TableTally) -> TableTally {
        guard players > 1, count > 0 else { return tally }
        let winners = TableWinners(count: count)
        DispatchQueue.concurrentPerform(iterations: count) { index in
            winners.set(index, winner(game: tally.games + index))
        }
        var result = tally
        result.games += count
        for winner in winners.all { if let winner { result.wins[winner] += 1 } }
        return result
    }

    /// Sedadlo vítěze jedné hry (nil = nerozhodně). Pořadí u stolu se v každé hře zamíchá,
    /// ať nerozhoduje, kdo sedí vedle koho.
    private func winner(game: Int) -> Int? {
        var random = SeededRandom(seed: seed ^ (UInt64(game + 1) &* 0x9E37_79B9_7F4A_7C15))
        let order = decks.indices.shuffled(using: &random)
        let table = order.compactMap { decks[$0] ?? field.randomElement(using: &random) }
        guard table.count == decks.count else { return nil }
        return EngineGame(decks: table, seed: random.next(), life: life).run().winner.map { order[$0] }
    }
}

/// Má balíček dost karet na to, aby simulace něco řekla?
public func isSimulable(_ deck: Deck) -> Bool {
    (deck.commander + deck.main).reduce(0) { $0 + $1.quantity } >= 40
}

/// Vítězové her z více vláken najednou.
private final class TableWinners: @unchecked Sendable {
    private var slots: [Int?]
    private let lock = NSLock()

    init(count: Int) { slots = Array(repeating: nil, count: count) }

    func set(_ index: Int, _ value: Int?) {
        lock.lock()
        slots[index] = value
        lock.unlock()
    }

    var all: [Int?] { slots }
}

// MARK: - Dolaďení podle skutečných her

/// Kdo sedí u stolu a s čím hraje.
public struct OddsSeat: Hashable, Sendable {
    public var playerKey: String
    public var deckKey: String?

    public init(playerKey: String, deckKey: String?) {
        self.playerKey = playerKey
        self.deckKey = deckKey
    }

    public init(_ player: LifePlayer) {
        let seat = MatchSeat(name: player.name, profileId: player.profileId, deck: player.deck)
        self.init(playerKey: seat.playerKey, deckKey: seat.deck?.key)
    }

    /// Hráč s konkrétním balíčkem.
    fileprivate var pairKey: String? { deckKey.map { "\(playerKey)|\($0)" } }
}

/// Model šancí: `síla = stlačení × skóre enginu + hráč + hráč s balíčkem`, šance = softmax sil u stolu.
/// Parametry se odhadují ze skutečných her s opatrnými výchozími hodnotami (MAP), takže pár her
/// kurzy jen pootočí a teprve desítky her je opravdu změní.
public struct OddsModel: Hashable, Sendable {
    /// Výchozí stlačení podle srovnání s Forge, viz začátek souboru.
    public static let defaultScale = 0.45
    private static let scaleSpread = 0.15
    private static let skillSpread = 0.4

    public private(set) var scale = OddsModel.defaultScale
    /// Kolik skutečných her hráčů u stolu se do kurzů započítalo.
    public private(set) var games = 0
    private var skills: [String: Double] = [:]

    public init() {}

    /// Odhad ze skutečných her. `table` a `tally` je dnešní stůl: u starších her bez uložených kurzů
    /// zastoupí skóre balíčku to dnešní, aby se síla balíčku nepočítala dvakrát.
    public init(matches: [MatchRecord], table: [OddsSeat], tally: TableTally) {
        let today = Self.scores(tally.wins)
        var deckScores: [String: Double] = [:]
        for (seat, score) in zip(table, today) { if let key = seat.deckKey { deckScores[key] = score } }
        let present = Set(table.map(\.playerKey))
        let samples = matches.compactMap { Sample($0, deckScores: deckScores) }
        games = samples.filter { !present.isDisjoint(with: $0.seats.map(\.playerKey)) }.count
        fit(samples)
    }

    /// Šance hráčů u stolu, součet 1.
    public func chances(table: [OddsSeat], tally: TableTally) -> [Double] {
        Self.softmax(zip(table, Self.scores(tally.wins)).map { strength($0, score: $1) })
    }

    /// Skóre enginu: logaritmus podílu výher, s jednou výhrou navíc pro každého (nula výher neznamená nulovou šanci).
    static func scores(_ wins: [Int]) -> [Double] {
        let logs = wins.map { log(Double($0 + 1)) }
        let mean = logs.reduce(0, +) / Double(max(1, logs.count))
        return logs.map { $0 - mean }
    }

    private func strength(_ seat: OddsSeat, score: Double) -> Double {
        scale * score + (skills[seat.playerKey] ?? 0) + (seat.pairKey.flatMap { skills[$0] } ?? 0)
    }

    private static func softmax(_ values: [Double]) -> [Double] {
        let top = values.max() ?? 0
        let powers = values.map { exp($0 - top) }
        let total = powers.reduce(0, +)
        return powers.map { $0 / total }
    }

    private struct Sample {
        var seats: [OddsSeat]
        var scores: [Double]
        var winner: Int

        init?(_ match: MatchRecord, deckScores: [String: Double]) {
            guard !match.isDeleted, match.seats.count > 1, match.winners.count == 1,
                  let winner = match.seats.firstIndex(where: \.won) else { return nil }
            self.winner = winner
            seats = match.seats.map { OddsSeat(playerKey: $0.playerKey, deckKey: $0.deck?.key) }
            if let odds = match.odds, odds.isValid(players: match.seats.count) {
                scores = OddsModel.scores(odds.engineWins)
            } else {
                scores = seats.map { $0.deckKey.flatMap { deckScores[$0] } ?? 0 }
            }
        }
    }

    /// Věrohodnost je konkávní, stačí stoupat po gradientu; krok se při zhoršení zkrátí.
    private mutating func fit(_ samples: [Sample]) {
        guard !samples.isEmpty else { return }
        var step = 0.05
        var current = objective(samples)
        for _ in 0..<200 {
            let (scaleSlope, slopes) = gradient(samples)
            var next = self
            next.scale = min(1.2, max(0, scale + step * scaleSlope))
            for (key, slope) in slopes { next.skills[key, default: 0] += step * slope }
            let value = next.objective(samples)
            if value < current {
                step /= 2
                if step < 1e-6 { break }
                continue
            }
            let gain = value - current
            self = next
            current = value
            step *= 1.2
            if gain < 1e-7 { break }
        }
    }

    private func objective(_ samples: [Sample]) -> Double {
        var value = -pow((scale - Self.defaultScale) / Self.scaleSpread, 2) / 2
        for skill in skills.values { value -= pow(skill / Self.skillSpread, 2) / 2 }
        for sample in samples {
            value += log(max(1e-12, Self.softmax(zip(sample.seats, sample.scores).map { strength($0, score: $1) })[sample.winner]))
        }
        return value
    }

    private func gradient(_ samples: [Sample]) -> (scale: Double, skills: [String: Double]) {
        var scaleSlope = -(scale - Self.defaultScale) / pow(Self.scaleSpread, 2)
        var slopes = skills.mapValues { -$0 / pow(Self.skillSpread, 2) }
        for sample in samples {
            let chances = Self.softmax(zip(sample.seats, sample.scores).map { strength($0, score: $1) })
            for (index, seat) in sample.seats.enumerated() {
                let error = (index == sample.winner ? 1 : 0) - chances[index]
                scaleSlope += error * sample.scores[index]
                slopes[seat.playerKey, default: 0] += error
                if let pair = seat.pairKey { slopes[pair, default: 0] += error }
            }
        }
        return (scaleSlope, slopes)
    }
}

// MARK: - Karty balíčků u stolu

/// Balíček kamaráda i s kartami, jen s tím, co potřebuje engine (bez obrázků, cen a edic).
public struct DeckList: Hashable, Sendable, Codable, Identifiable {
    public struct Line: Hashable, Sendable, Codable {
        public var quantity: Int
        public var card: CardPrinting
    }

    public var id: String
    public var name: String
    public var format: String
    public var commander: [Line]
    public var main: [Line]

    private static let keys: Set<String> = [
        "name", "typeLine", "manaCost", "cmc", "oracleText", "colorIdentity", "colors", "keywords",
        "power", "toughness", "loyalty", "layout",
    ]

    public init(_ deck: Deck) {
        func lines(_ entries: [CardEntry]) -> [Line] {
            entries.map { entry in
                var json = entry.card.json.filter { Self.keys.contains($0.key) }
                if let back = entry.card.json["back"]?.objectValue {
                    json["back"] = .object(back.filter { Self.keys.contains($0.key) })
                }
                return Line(quantity: entry.quantity, card: CardPrinting(json: json))
            }
        }
        id = deck.id
        name = deck.name
        format = deck.format
        commander = lines(deck.commander)
        main = lines(deck.main)
    }

    public var deck: Deck {
        func entries(_ lines: [Line]) -> [CardEntry] {
            lines.map {
                CardEntry(key: $0.card.name, card: $0.card, quantity: min(99, max(1, $0.quantity)), finish: .nonfoil, addedAt: nil)
            }
        }
        return Deck(
            id: id, name: name, format: format, commander: entries(commander), main: entries(main), createdAt: "", updatedAt: ""
        )
    }
}

/// Karty balíčku vybraného u panelu: moje knihovna, balíček kamaráda ze synchronizace, nebo hotový balíček (precon).
/// Nil = známe jen jméno.
public func deckCards(for deck: MatchDeck?, library: [Deck], friends: [Friend]) -> Deck? {
    guard let id = deck?.id, !id.isEmpty else { return nil }
    let found = library.first { $0.id == id }
        ?? friends.lazy.flatMap { $0.lists ?? [] }.first { $0.id == id }?.deck
        ?? (id.hasPrefix("precon:") ? OpponentDecks.all.first { $0.deck.id == id }?.deck : nil)
    return found.flatMap { isSimulable($0) ? $0 : nil }
}
