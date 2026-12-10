import Foundation

// Souboj dvou konkrétních balíčků z knihovny proti sobě: dva commander balíčky hrají Commander
// jeden na jednoho (40 životů, velitelé), balíčky bez velitele hrají souboj formátu na 60 karet.

/// Výsledek série her jednoho balíčku proti druhému.
public struct HeadToHead: Hashable, Sendable {
    public var opponentId: String
    public var opponentName: String
    /// Commander jeden na jednoho (jinak souboj na 20 životů).
    public var commander: Bool
    public var games: Int
    public var wins: Int
    /// Hry, které se do limitu tahů nerozhodly.
    public var draws: Int
    /// Tah, ve kterém balíček obvykle vyhrává (medián); nil = nevyhrál ani jednou.
    public var typicalWinTurn: Int?
    /// Jednotlivé hry (pro přehled a přehrání se záznamem).
    public var played: [SimulatedGame]

    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }
    public var lossRate: Double { games > 0 ? Double(games - wins - draws) / Double(games) : 0 }
    /// 95% interval spolehlivosti podílu výher.
    public var confidence: ClosedRange<Double> { BracketMatchup(bracket: 0, games: games, wins: wins).confidence }

    public init(
        opponentId: String, opponentName: String, commander: Bool, games: Int, wins: Int, draws: Int,
        typicalWinTurn: Int?, played: [SimulatedGame] = []
    ) {
        self.opponentId = opponentId
        self.opponentName = opponentName
        self.commander = commander
        self.games = games
        self.wins = wins
        self.draws = draws
        self.typicalWinTurn = typicalWinTurn
        self.played = played
    }
}

/// Balíčky z knihovny, proti kterým jde `deck` postavit: commander proti commanderu, jinak 60 karet proti 60.
public func headToHeadOpponents(for deck: Deck, in decks: [Deck]) -> [Deck] {
    let others = deck.deckFormat == .commander
        ? ownCommanderOpponents(for: deck, in: decks)
        : ownDuelOpponents(for: deck, in: decks)
    return others.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// Odehraje `games` her `deck` proti `opponent` (oba hraje stejná AI, začíná se střídavě podle semínka).
public func simulateHeadToHead(_ deck: Deck, against opponent: Deck, games: Int = 100, seed: UInt64 = 0x4832_4832) -> HeadToHead {
    let (hero, other, commander) = headToHeadDecks(deck, opponent)
    var summary = PodSummary()
    var played: [SimulatedGame] = []
    playPod(hero: hero, field: [other], games: games, seed: seed, opponents: 1) {
        summary.add($0.result)
        played.append($0.game)
    }
    return HeadToHead(
        opponentId: opponent.id, opponentName: opponent.name, commander: commander, games: summary.games, wins: summary.wins,
        draws: summary.draws, typicalWinTurn: summary.typicalWinTurn, played: played
    )
}

/// Záznam jedné hry ze `simulateHeadToHead`.
public func replayHeadToHeadGame(_ deck: Deck, against opponent: Deck, game: SimulatedGame) -> GameReplay {
    let (hero, other, _) = headToHeadDecks(deck, opponent)
    return replayPodGame(hero: hero, field: [other], gameSeed: game.seed, opponents: 1)
}

private func headToHeadDecks(_ deck: Deck, _ opponent: Deck) -> (EngineDeck, EngineDeck, Bool) {
    let commander = deck.deckFormat == .commander && !deck.commander.isEmpty && !opponent.commander.isEmpty
    if commander { return (EngineDeck(deck), EngineDeck(opponent), true) }
    return (EngineDeck(withoutCommander(deck)), EngineDeck(withoutCommander(opponent)), false)
}
