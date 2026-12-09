import Foundation
import KartickyCore
import Observation

/// Kam se rozehraná hra ukládá. V aplikaci soubor, v náhledech a testech paměť.
protocol GameStore: Sendable {
    func load() async -> LifeGame?
    func save(_ game: LifeGame) async throws
}

/// Hra v `Application Support/karticky-life-game-v1.json` (stejný název jako klíč v AsyncStorage
/// Expo aplikace). Poškozený soubor = nová hra, nic nespadne.
actor FileGameStore: GameStore {
    static let fileName = "karticky-life-game-v1.json"
    nonisolated let url: URL

    init(directory: URL? = nil) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: Self.fileName)
    }

    func load() -> LifeGame? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LifeGame.self, from: data)
    }

    func save(_ game: LifeGame) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(game).write(to: url, options: [.atomic])
    }
}

/// Hra jen v paměti: náhledy, snapshoty, testy.
actor MemoryGameStore: GameStore {
    private(set) var game: LifeGame?
    private(set) var saves = 0

    init(_ game: LifeGame? = nil) {
        self.game = game
    }

    func load() -> LifeGame? { game }

    func save(_ game: LifeGame) {
        self.game = game
        saves += 1
    }
}

/// Stav Hry: rozehraná hra, její ukládání a losování, kdo začne.
@MainActor @Observable
final class GameModel {
    private(set) var game: LifeGame
    /// Panel, přes který zrovna běží losování „Kdo začne?“.
    private(set) var spotlight: String?
    private(set) var isPicking = false

    @ObservationIgnored private let store: GameStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored let random: @Sendable () -> Double
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var isLoaded: Bool
    @ObservationIgnored var saveDelay: Duration = .milliseconds(400)

    init(
        store: GameStore, game: LifeGame? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.store = store
        self.clock = clock
        self.random = random
        isLoaded = game != nil
        self.game = game ?? LifeGame(players: 4, format: .commander, now: Self.iso(clock()))
    }

    private static func iso(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    }

    var now: String { Self.iso(clock()) }
    var currentDate: Date { clock() }

    /// Načte uloženou hru (jednou, při startu). Žádná uložená = Commander pro 4 hráče.
    func load() async {
        guard !isLoaded else { return }
        if let saved = await store.load() { game = saved }
        isLoaded = true
    }

    func change(_ update: (inout LifeGame) -> Void) {
        var next = game
        update(&next)
        guard next != game else { return }
        game = next
        isLoaded = true
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let delay = saveDelay
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.saveNow()
        }
    }

    /// Okamžitý zápis (aplikace jde do pozadí).
    func saveNow() async {
        pendingSave?.cancel()
        pendingSave = nil
        guard isLoaded else { return }
        try? await store.save(game)
    }

    // MARK: - Akce

    func changeLife(_ playerId: String, by delta: Int) {
        let now = now
        change { $0.changeLife(playerId, by: delta, at: now) }
    }

    func changeCounter(_ playerId: String, _ kind: CounterKind, by delta: Int) {
        let now = now
        change { $0.changeCounter(playerId, kind, by: delta, at: now) }
    }

    func changeCommanderDamage(_ playerId: String, from source: String, by delta: Int) {
        let now = now
        change { $0.changeCommanderDamage(playerId, from: source, by: delta, at: now) }
    }

    func undo() { change { $0.undo() } }

    func endTurn() {
        let now = now
        change { $0.endTurn(at: now) }
    }

    /// Hráč je na tahu (bez losování); první volba začne počítat tahy.
    func makeActive(_ playerId: String) {
        let now = now
        change { game in
            if game.activePlayer == nil {
                game.startTurns(with: playerId, at: now)
            } else {
                game.activePlayer = playerId
                game.turnStartedAt = now
            }
        }
    }

    func newGame(players: Int, startingLife: Int, commander: Bool, format: GameFormat?) {
        let names = game.players.map(\.name)
        let colors = game.players.map(\.color)
        let now = now
        let seats = game.players.map { ($0.profileId, $0.deck) }
        change {
            $0 = LifeGame(
                players: players, startingLife: startingLife, commander: commander, format: format,
                names: names, colors: colors, now: now
            )
            // Kdo kde sedí a s jakým balíčkem hraje zůstane (pro statistiky).
            for (index, seat) in seats.enumerated() where index < $0.players.count {
                $0.players[index].profileId = seat.0
                $0.players[index].deck = seat.1
            }
        }
    }

    func restart() {
        let now = now
        change { $0 = $0.restarted(now: now) }
    }

    /// „Kdo začne?“: zlatý rámeček běží po panelech dokola, zpomaluje a zastaví se
    /// na náhodně vybraném hráči (pravidlo 103.1).
    func pickFirstPlayer() async {
        guard !isPicking, let picked = pickStartingPlayer(game, random: random) else { return }
        let order = game.players.filter { !$0.conceded }.map(\.id)
        guard let target = order.firstIndex(of: picked.id) else { return }
        isPicking = true
        let steps = order.count * 3 + target
        for step in 0...steps {
            spotlight = order[step % order.count]
            let progress = Double(step) / Double(max(1, steps))
            try? await Task.sleep(for: .milliseconds(Int(60 + 260 * progress * progress)))
        }
        let now = now
        change { $0.startTurns(with: picked.id, at: now) }
        isPicking = false
        try? await Task.sleep(for: .seconds(2.5))
        if !isPicking { spotlight = nil }
    }
}

extension GameModel {
    static func live() -> GameModel {
        GameModel(store: FileGameStore())
    }

    #if DEBUG
    /// Model pro náhledy a snapshoty: rozehraná hra se vším, co panel umí ukázat.
    static func preview(players: Int = 4) -> GameModel {
        let now = "2026-12-09T20:00:00.000Z"
        var game = LifeGame(players: players, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára", "Ondra", "Míša"], now: now)
        game.changeLife("p1", by: -3, at: now)
        game.changeCounter("p2", .poison, by: 3, at: now)
        game.changeCommanderDamage("p3", from: "p1", by: 7, at: now)
        game.changeCounter("p1", .commanderCasts, by: 1, at: now)
        game.toggleMonarch("p4")
        game.startTurns(with: "p1", at: "2026-12-09T20:58:00.000Z")
        return GameModel(
            store: MemoryGameStore(game), game: game,
            clock: { Date(timeIntervalSince1970: 1_796_850_000) }, random: { 0.42 }
        )
    }
    #endif
}
