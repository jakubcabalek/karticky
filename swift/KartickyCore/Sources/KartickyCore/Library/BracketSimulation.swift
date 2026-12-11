import Foundation

// Simulace her proti skutečným balíčkům: herní engine (`Engine/`) odehraje několik set her, tvůj balíček
// proti oficiálním Commander preconům (ty jsou stavěné na Bracket 2), buď u stolu čtyř hráčů, nebo v duelu 1 na 1.
// Všechny hráče hraje stejná AI podle pravidel (zásobník, boj, blokování, odstraňování hrozeb).
// Vyrovnaný stůl je kolem 25 % ve čtyřech a 50 % v duelu, takže podíl výher říká,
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
    /// Výsledky podle nejsilnějšího soupeře u stolu (bracket podle obsahu balíčku, ne podle toho, že je to precon).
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
    /// Kolik z `opponentDecks` jsou tvoje vlastní balíčky (zbytek precony).
    public var ownDecks: Int
    /// Kolik hráčů sedělo u stolu: 4, nebo 2 (duel 1 na 1).
    public var players: Int
    /// Podíl výher vyrovnaného balíčku: 25 % ve čtyřech, 50 % v duelu.
    public var fairWinRate: Double { 1 / Double(max(1, players)) }
    public var totalGames: Int { matchups.reduce(0) { $0 + $1.games } }
    /// Kolik her ovlivnila karta, kterou engine nehraje celou: u tebe, u soupeřů, a výsledek bez těchto her.
    public var gamesWithUnsupportedHero: Int { games.filter { !$0.heroUnsupported.isEmpty }.count }
    public var gamesWithUnsupportedOpponent: Int { games.filter { !$0.opponentUnsupported.isEmpty }.count }
    /// Podíl výher jen ve hrách, kde engine u nikoho nenarazil na kartu, kterou nehraje celou (nil = žádná taková hra).
    public var cleanWinRate: BracketMatchup? {
        let clean = games.filter { $0.heroUnsupported.isEmpty && $0.opponentUnsupported.isEmpty }
        return clean.isEmpty ? nil : BracketMatchup(bracket: 0, games: clean.count, wins: clean.filter(\.won).count)
    }
    /// Tvoje karty, které engine nehraje celé, podle toho, v kolika hrách se objevily (nejčastější první).
    public var unsupportedHeroCards: [(name: String, games: Int)] {
        Dictionary(games.flatMap(\.heroUnsupported).map { ($0, 1) }, uniquingKeysWith: +)
            .map { (name: $0.key, games: $0.value) }.sorted { $0.games != $1.games ? $0.games > $1.games : $0.name < $1.name }
    }

    /// Kolik her ovlivnily karty, které engine nehraje celé, a které tvoje nejčastěji (výsledek tím může být zkreslený).
    public var unsupportedNote: String? {
        let total = totalGames
        guard total > 0, gamesWithUnsupportedHero + gamesWithUnsupportedOpponent > 0 else { return nil }
        var text = "Karta, kterou engine nehraje celou, se objevila v \(gamesWithUnsupportedHero) z \(total) her u tebe "
            + "a v \(gamesWithUnsupportedOpponent) u soupeřů."
        let top = unsupportedHeroCards.prefix(3).map { "\($0.name) (\($0.games))" }
        if !top.isEmpty { text += " Nejčastěji: " + top.joined(separator: ", ") + "." }
        return text
    }

    /// Jak si v simulaci vedli soupeři podle svého bracketu (hry a výhry soupeřů daného bracketu).
    public var opponentStrength: [BracketMatchup] = []

    /// Vysvětlení, když balíček proti vyššímu bracketu vychází líp než proti Bracketu 2: rozdíl v rámci náhody,
    /// nebo soupeři z vyššího bracketu v těchto hrách vyhrávali méně.
    public var matchupNote: String? {
        guard let base = matchups.first(where: { $0.bracket <= 2 }),
              let higher = matchups.filter({ $0.bracket > 2 && $0.winRate > base.winRate }).max(by: { $0.games < $1.games })
        else { return nil }
        var parts: [String] = []
        if higher.confidence.lowerBound <= base.confidence.upperBound {
            parts.append("Rozdíl mezi stoly s Bracketem 2 a \(higher.bracket) je v rámci náhody, tolik her ho nerozliší.")
        }
        if let weak = opponentStrength.first(where: { $0.bracket == higher.bracket }),
           let normal = opponentStrength.first(where: { $0.bracket <= 2 }), weak.winRate <= normal.winRate {
            parts.append(
                "Soupeři z Bracketu \(higher.bracket) v těchto hrách vyhráli jen \(percent(weak.winRate)) svých her, "
                    + "soupeři z Bracketu 2 \(percent(normal.winRate)), tvůj balíček proti nim tentokrát hrál líp."
            )
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }

    public init(
        matchups: [BracketMatchup], typicalFinishTurn: Int?, unfinished: Int, comboWins: Int, playsLike: Int,
        averagePlace: Double = 2.5, opponentDecks: Int = 0, unreadCards: [SimulationCardNote] = [],
        manaPerTurn: Double = 0, opponentManaPerTurn: Double = 0, cardsPerTurn: Double = 0, opponentCardsPerTurn: Double = 0,
        games: [SimulatedGame] = [], players: Int = 4, ownDecks: Int = 0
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
        self.players = players
        self.ownDecks = ownDecks
    }
}

/// Vyrovnaný stůl čtyř hráčů.
public let fairWinRate = 0.25

/// Soupeři pro simulaci: vzorek preconů rozložený přes roky vydání (každý šestý), přečtený jednou.
/// Každý precon má svůj bracket podle obsahu: od října 2025 nejsou precony automaticky Bracket 2
/// (některé mají Game Changery nebo ničení zemí a patří výš).
enum OpponentField {
    static let standard: [EngineDeck] = {
        let all = OpponentDecks.all
        // Bracket 2: vzorek preconů přes roky vydání (každý šestý), jen ty, které jsou Bracket 2 i podle obsahu.
        // Bracket 3: vylepšené precony (každý dvanáctý, `UpgradedDecks`), protože precon s jedním Game Changerem
        // je Bracket 3 jen podle pravidel, hraje ale pořád jako precon.
        let core = stride(from: 2, to: all.count, by: 6).compactMap { index -> EngineDeck? in
            let bracket = assessBracket(all[index].deck).minimum
            return bracket <= 2 ? EngineDeck(all[index].deck, bracket: bracket) : nil
        }
        let upgraded = stride(from: 5, to: all.count, by: 12).compactMap { index -> EngineDeck? in
            guard let deck = UpgradedDecks.upgrade(all[index]) else { return nil }
            return EngineDeck(deck.deck, bracket: max(3, assessBracket(deck.deck).minimum))
        }
        return core + upgraded
    }()
}

/// Odehraje `games` her proti preconům a `own` (vlastním commander balíčkům, viz `ownCommanderOpponents`), výchozí 400:
/// `players` 4 = stůl čtyř hráčů, 2 = duel 1 na 1.
public func simulateBrackets(
    _ deck: Deck, players: Int = 4, own: [Deck] = [], games: Int = 400, seed: UInt64 = 0x4B61_7274
) -> BracketSimulation {
    var result = simulateBrackets(deck, games: games, seed: seed, field: bracketField(own: own), players: players)
    result.ownDecks = own.count
    return result
}

/// Vlastní commander balíčky použitelné jako soupeři: s velitelem, aspoň 90 karet, jiné než `deck`.
public func ownCommanderOpponents(for deck: Deck, in decks: [Deck]) -> [Deck] {
    decks.filter { other in
        other.id != deck.id && !other.commander.isEmpty
            && (other.commander + other.main).reduce(0) { $0 + $1.quantity } >= 90
    }
}

/// Pole soupeřů: precony a vlastní balíčky (ty se do stolu losují stejně jako precony).
private func bracketField(own: [Deck]) -> [EngineDeck] {
    OpponentField.standard + own.map { EngineDeck($0, bracket: assessBracket($0).minimum) }
}

func simulateBrackets(_ deck: Deck, games: Int, seed: UInt64, field: [EngineDeck], players: Int = 4) -> BracketSimulation {
    let opponents = max(1, min(3, players - 1))
    let hero = EngineDeck(deck)
    var summary = PodSummary()
    var played: [SimulatedGame] = []
    let gameSeed = seed ^ UInt64(truncatingIfNeeded: deckSignature(deck))
    // Bracket soupeřů podle jména (jména v poli jsou jedinečná, u duplicit stačí první).
    var bracketOf: [String: Int] = [:]
    for deck in field where bracketOf[deck.name] == nil { bracketOf[deck.name] = deck.bracket }
    var strength: [Int: (games: Int, wins: Int)] = [:]
    playPod(hero: hero, field: field, games: games, seed: gameSeed, opponents: opponents) {
        summary.add($0.result)
        played.append($0.game)
        for (index, name) in $0.game.opponents.enumerated() {
            let bracket = bracketOf[name] ?? 2
            strength[bracket, default: (0, 0)].games += 1
            if $0.result.winner == index + 1 { strength[bracket, default: (0, 0)].wins += 1 }
        }
    }
    func perTurn(_ total: Int, _ turns: Int) -> Double { turns > 0 ? Double(total) / Double(turns) : 0 }
    // Výsledky podle nejsilnějšího soupeře u stolu. „Hraje jako“ se měří proti stolům čistě z Bracketu 2
    // (na ty jsou nastavené prahy), když jich je dost; jinak proti všem.
    let matchups = Dictionary(grouping: played, by: \.tableBracket).sorted { $0.key < $1.key }.map { bracket, games in
        BracketMatchup(bracket: bracket, games: games.count, wins: games.filter(\.won).count)
    }
    let core = matchups.first { $0.bracket <= 2 }
    let calibration = core.map { $0.games >= min(60, games / 4) ? $0.winRate : summary.winRate } ?? summary.winRate
    var simulation = BracketSimulation(
        matchups: matchups,
        typicalFinishTurn: summary.typicalWinTurn, unfinished: summary.draws, comboWins: summary.comboWins,
        playsLike: playsLike(winRate: calibration, players: opponents + 1), averagePlace: summary.averagePlace, opponentDecks: field.count,
        unreadCards: hero.unsupported.map { SimulationCardNote(name: $0.name, support: $0.support) },
        manaPerTurn: perTurn(summary.heroMana, summary.heroTurns), opponentManaPerTurn: perTurn(summary.otherMana, summary.otherTurns),
        cardsPerTurn: perTurn(summary.heroCards, summary.heroTurns), opponentCardsPerTurn: perTurn(summary.otherCards, summary.otherTurns),
        games: played, players: opponents + 1
    )
    simulation.opponentStrength = strength.sorted { $0.key < $1.key }.map { BracketMatchup(bracket: $0.key, games: $0.value.games, wins: $0.value.wins) }
    return simulation
}

/// Záznam jedné hry ze simulace proti preconům: stejný balíček a stejná hra dají stejný průběh.
public func replayBracketGame(_ deck: Deck, game: SimulatedGame, players: Int = 4, own: [Deck] = []) -> GameReplay {
    replayPodGame(hero: EngineDeck(deck), field: bracketField(own: own), gameSeed: game.seed, opponents: max(1, min(3, players - 1)))
}

/// Kam balíček patří podle podílu výher proti stolům z Bracketu 2.
/// Stůl čtyř hráčů: pod 10 % slabší než precon (1), do 40 % jako precon (2), do 65 % vylepšený (3), nad to 4.
/// Duel 1 na 1: pod 25 % (1), do 65 % (2), do 85 % (3), nad to 4.
public func playsLike(winRate: Double, players: Int = 4) -> Int {
    if players == 2 {
        switch winRate {
        case ..<0.25: return 1
        case ..<0.65: return 2
        case ..<0.85: return 3
        default: return 4
        }
    }
    return switch winRate {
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
