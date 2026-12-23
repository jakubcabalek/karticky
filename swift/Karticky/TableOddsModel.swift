import Foundation
import KartickyCore
import Observation

/// Kurzy stolu před hrou: kdo a s čím hraje, simulace po dávkách a tipy. Rozehrané hry se nedotkne,
/// dokud někdo neťukne na „Začít hru“. Žije v rozcestníku Hra, takže zavření obrazovky nic nezahodí.
@MainActor @Observable
final class TableOddsModel {
    /// Tolik her stačí: další už kurzy po doladění posunou nejvýš o procento nebo dvě.
    static let targetGames = 200
    /// Od tolika her se čísla ukazují a ukládají.
    static let minimumGames = 20
    private nonisolated static let batch = 10
    /// Na pomalém telefonu simulace skončí dřív, když už má aspoň polovinu her.
    private static let timeLimit: Duration = .seconds(60)

    /// Nová hra, která se teprve chystá (hráči, balíčky, formát).
    private(set) var draft: LifeGame
    private(set) var tally: TableTally
    private(set) var chances: [Double]
    /// Kolik skutečných her party kurzy doladilo.
    private(set) var realGames = 0
    private(set) var isRunning = false
    private(set) var isDone = false
    /// Podle sedadel: karty balíčku známe a engine s nimi hraje.
    private(set) var known: [Bool]
    /// Komu kdo věří (indexy sedadel).
    private(set) var tips: [Int?]

    @ObservationIgnored private var source: LifeGame?
    @ObservationIgnored private let isFixed: Bool

    init() {
        let empty = LifeGame(players: 4, format: .commander, now: "")
        draft = empty
        tally = TableTally(players: 4)
        chances = Self.even(4)
        known = Array(repeating: true, count: 4)
        tips = Array(repeating: nil, count: 4)
        isFixed = false
    }

    /// Hotové kurzy pro náhledy a snímky.
    init(draft: LifeGame, tally: TableTally, known: [Bool], tips: [Int?]) {
        self.draft = draft
        self.tally = tally
        self.known = known
        self.tips = tips
        chances = OddsModel().chances(table: draft.players.map(OddsSeat.init), tally: tally)
        isDone = true
        isFixed = true
    }

    /// Co rozhoduje o kurzech: kdo sedí u stolu a s jakým balíčkem. Změna spustí simulaci znovu.
    struct TableKey: Hashable {
        var seats: [OddsSeat]
        var format: GameFormat?
        var life: Int
    }

    var key: TableKey { TableKey(seats: draft.players.map(OddsSeat.init), format: draft.format, life: draft.startingLife) }
    var hasOdds: Bool { tally.games >= Self.minimumGames }
    var percents: [Int] { wholePercents(chances) }

    private static func even(_ count: Int) -> [Double] { Array(repeating: 1 / Double(max(1, count)), count: count) }

    // MARK: - Stůl

    /// Převezme hráče z počítadla. Když se tam od minula nic nezměnilo, zůstane rozdělaný stůl i s kurzy.
    func adopt(_ game: LifeGame) {
        guard !isFixed else { return }
        let fresh = game.restarted(now: "")
        guard fresh != source else { return }
        source = fresh
        draft = fresh
        if draft.players.count < 2 { setPlayers(2) }
        reset()
        clearTips()
    }

    func setPlayers(_ count: Int) {
        let count = min(LifeGame.maxPlayers, max(2, count))
        guard count != draft.players.count else { return }
        let blank = LifeGame(
            players: count, startingLife: draft.format?.startingLife(players: count) ?? draft.startingLife,
            commander: draft.commander, format: draft.format, now: ""
        )
        let current = draft.players
        draft = blank
        for index in draft.players.indices where index < current.count { draft.players[index] = current[index] }
        for index in draft.players.indices { draft.players[index].life = draft.startingLife }
        reset()
        clearTips()
    }

    func edit(_ change: (inout LifeGame) -> Void) {
        let before = key
        change(&draft)
        if key != before { reset() }
    }

    func setTip(_ seat: Int, _ tip: Int?) {
        guard tips.indices.contains(seat) else { return }
        tips[seat] = tip
    }

    private func reset() {
        let count = draft.players.count
        tally = TableTally(players: count)
        chances = Self.even(count)
        known = Array(repeating: true, count: count)
        realGames = 0
        isDone = false
    }

    private func clearTips() { tips = Array(repeating: nil, count: draft.players.count) }

    // MARK: - Simulace

    /// Dohraje simulaci u aktuálního stolu. Zrušení (zavřená obrazovka, jiný stůl) nechá, co už je spočítané.
    func run(library: [Deck], friends: [Friend], matches: [MatchRecord]) async {
        guard !isFixed, !isDone else { return }
        // Při psaní jména se stůl mění s každým písmenem: počká se, až se ustálí.
        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        let key = key
        let decks = draft.players.map { deckCards(for: $0.deck, library: library, friends: friends) }
        known = decks.map { $0 != nil }
        isRunning = true
        defer { if key == self.key { isRunning = false } }
        let commander = draft.format != .constructed
        let life = draft.startingLife
        let simulator = await Task.detached(priority: .userInitiated) {
            TableSimulator(decks: decks, commander: commander, life: life)
        }.value
        let started = ContinuousClock.now
        while !Task.isCancelled, key == self.key {
            let before = tally
            let (next, model) = await Task.detached(priority: .userInitiated) {
                let next = simulator.play(Self.batch, adding: before)
                return (next, OddsModel(matches: matches, table: key.seats, tally: next))
            }.value
            guard key == self.key, before == tally else { return }
            tally = next
            realGames = model.games
            chances = model.chances(table: key.seats, tally: next)
            let late = ContinuousClock.now - started > Self.timeLimit && next.games >= Self.targetGames / 2
            if next.games >= Self.targetGames || late {
                isDone = true
                return
            }
        }
    }

    // MARK: - Začátek hry

    /// Založí v počítadle novou hru s hráči, balíčky, kurzy a tipy.
    func start(in game: GameModel) {
        var next = draft
        next.startedAt = game.now
        next.odds = hasOdds ? GameOdds(chances: chances, engineWins: tally.wins, tips: tips) : nil
        game.change { $0 = next }
        // Další otevření obrazovky začne od téhle hry, s novými tipy.
        source = nil
    }
}

#if DEBUG
extension TableOddsModel {
    static func preview() -> TableOddsModel {
        var game = LifeGame(players: 4, format: .commander, names: ["Eva", "Tomáš", "Kuba", "Bára"], now: "2026-12-09T20:00:00.000Z")
        let decks = [
            MatchDeck(id: "e1", name: "Edgar Markov", colors: ["W", "B", "R"]), MatchDeck(id: "t1", name: "Draci", colors: ["R"]),
            MatchDeck(id: "atraxa", name: "Atraxa superfriends", colors: ["W", "U", "B", "G"]), MatchDeck(name: "Elfové od Báry")
        ]
        for (index, deck) in decks.enumerated() { game.players[index].deck = deck }
        return TableOddsModel(
            draft: game, tally: TableTally(wins: [94, 52, 36, 18], games: 200), known: [true, true, true, false], tips: [0, 3, nil, nil]
        )
    }
}
#endif
