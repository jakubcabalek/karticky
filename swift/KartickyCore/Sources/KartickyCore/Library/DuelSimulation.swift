import Foundation

// Simulace balíčku na 60 karet (Standard, Pioneer, Modern…): souboje jeden na jednoho herním enginem
// proti oficiálním turnajovým balíčkům (Challenger Decky z MTGJSON) a proti vlastním balíčkům hráče.

/// Výsledek proti jednomu soupeři.
public struct DuelMatchup: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Vlastní balíček hráče (ne přibalený turnajový).
    public var isOwn: Bool
    public var games: Int
    public var wins: Int
    /// Jednotlivé hry (pro přehled a přehrání se záznamem).
    public var played: [SimulatedGame]

    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }

    public init(id: String, name: String, isOwn: Bool, games: Int, wins: Int, played: [SimulatedGame] = []) {
        self.id = id
        self.name = name
        self.isOwn = isOwn
        self.games = games
        self.wins = wins
        self.played = played
    }
}

public struct DuelSimulation: Hashable, Sendable {
    /// Soupeři od nejtěžšího (nejmenší podíl výher).
    public var matchups: [DuelMatchup]
    /// Tah, ve kterém balíček obvykle vyhrává (medián); nil = nevyhrál ani jednou.
    public var typicalWinTurn: Int?
    public var unreadCards: [SimulationCardNote]

    public var games: Int { matchups.reduce(0) { $0 + $1.games } }
    public var wins: Int { matchups.reduce(0) { $0 + $1.wins } }
    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }
    /// 95% interval spolehlivosti celkového podílu výher.
    public var confidence: ClosedRange<Double> { BracketMatchup(bracket: 0, games: games, wins: wins).confidence }

    public init(matchups: [DuelMatchup], typicalWinTurn: Int?, unreadCards: [SimulationCardNote]) {
        self.matchups = matchups
        self.typicalWinTurn = typicalWinTurn
        self.unreadCards = unreadCards
    }
}

/// Přibalení soupeři pro formát: pro Standard a Pioneer balíčky toho formátu, jinak všechny
/// (Modern a starší formáty mají v datech jen pár balíčků, takže se měří proti celému poli).
public func duelOpponents(for format: DeckFormat) -> [OpponentDeck] {
    let all = OpponentDecks.duel
    let same = all.filter { $0.deck.format == format.rawValue }
    return same.count >= 6 ? same : all
}

/// Vlastní balíčky použitelné jako soupeři: bez velitele, aspoň 40 karet, jiný než `deck`.
public func ownDuelOpponents(for deck: Deck, in decks: [Deck]) -> [Deck] {
    decks.filter { other in
        other.id != deck.id && other.commander.isEmpty && other.deckFormat != .commander
            && other.main.reduce(0) { $0 + $1.quantity } >= 40
    }
}

/// Odehraje souboje proti přibaleným balíčkům formátu a proti `own` (vlastním balíčkům), `gamesEach` her s každým.
public func simulateDuels(_ deck: Deck, own: [Deck] = [], gamesEach: Int = 40, seed: UInt64 = 0x4475_656C) -> DuelSimulation {
    let bundled = duelOpponents(for: deck.deckFormat).map { (id: $0.deck.id, name: $0.name, own: false, deck: $0.deck) }
    let mine = own.map { (id: $0.id, name: $0.name, own: true, deck: $0) }
    return simulateDuels(deck, opponents: mine + bundled, gamesEach: gamesEach, seed: seed)
}

func simulateDuels(
    _ deck: Deck, opponents: [(id: String, name: String, own: Bool, deck: Deck)], gamesEach: Int, seed: UInt64
) -> DuelSimulation {
    let hero = EngineDeck(withoutCommander(deck))
    var matchups: [DuelMatchup] = []
    var winTurns: [Int] = []
    for (index, opponent) in opponents.enumerated() {
        var summary = PodSummary()
        var played: [SimulatedGame] = []
        playPod(
            hero: hero, field: [EngineDeck(withoutCommander(opponent.deck))], games: gamesEach,
            seed: seed &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15, opponents: 1
        ) {
            summary.add($0.result)
            played.append($0.game)
        }
        matchups.append(DuelMatchup(
            id: opponent.id, name: opponent.name, isOwn: opponent.own, games: summary.games, wins: summary.wins, played: played
        ))
        winTurns += summary.winTurns
    }
    matchups.sort { $0.winRate != $1.winRate ? $0.winRate < $1.winRate : $0.name < $1.name }
    winTurns.sort()
    return DuelSimulation(
        matchups: matchups, typicalWinTurn: winTurns.isEmpty ? nil : winTurns[winTurns.count / 2],
        unreadCards: hero.unsupported.map { SimulationCardNote(name: $0.name, support: $0.support) }
    )
}

/// Záznam jedné hry souboje proti soupeři `matchup` (přibalený balíček, nebo jeden z `own`); nil = soupeř už neexistuje.
public func replayDuelGame(_ deck: Deck, matchup: DuelMatchup, own: [Deck], game: SimulatedGame) -> GameReplay? {
    let opponent = matchup.isOwn
        ? own.first { $0.id == matchup.id }
        : OpponentDecks.duel.first { $0.deck.id == matchup.id }?.deck
    guard let opponent else { return nil }
    return replayPodGame(
        hero: EngineDeck(withoutCommander(deck)), field: [EngineDeck(withoutCommander(opponent))], gameSeed: game.seed, opponents: 1
    )
}

/// Souboj je bez velitele: balíček s vyplněným velitelem (omylem u formátu na 60 karet) ho dostane do hlavního balíčku.
private func withoutCommander(_ deck: Deck) -> Deck {
    guard !deck.commander.isEmpty else { return deck }
    var copy = deck
    copy.main += deck.commander
    copy.commander = []
    return copy
}
