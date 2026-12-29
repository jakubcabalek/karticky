import Foundation
import KartickyCore
import Observation

/// Kam se rozehraná hra ukládá. V aplikaci soubor, v náhledech a testech paměť.
protocol GameStore: Sendable {
    /// Chyba = hra na disku je, ale teď nejde přečíst (`FileUnreadable`).
    func load() async throws -> LifeGame?
    func save(_ game: LifeGame) async throws
}

/// Hra v `Application Support/karticky-life-game-v1.json` (stejný název jako klíč v AsyncStorage
/// Expo aplikace). Poškozený soubor se odloží vedle a začne se nová hra.
actor FileGameStore: GameStore {
    static let fileName = "karticky-life-game-v1.json"
    private nonisolated let file: JSONFileStore<LifeGame>
    nonisolated var url: URL { file.url }

    init(directory: URL? = nil) {
        file = JSONFileStore(fileName: Self.fileName, directory: directory)
    }

    func load() throws -> LifeGame? { try file.load() }
    func save(_ game: LifeGame) throws { try file.write(game) }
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
    /// Hra a změny, které už z její historie vypadly (pro film hry).
    private(set) var log: GameLog
    var game: LifeGame { log.game }
    /// Id dohraných her, ke kterým jde pustit film.
    private(set) var filmIds: Set<String> = []
    /// Panel, přes který zrovna běží losování „Kdo začne?“.
    private(set) var spotlight: String?
    private(set) var isPicking = false

    @ObservationIgnored private let store: GameStore
    @ObservationIgnored private let logs: GameLogStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored let random: @Sendable () -> Double
    @ObservationIgnored private let pendingSave = SaveDebouncer()
    @ObservationIgnored private var isLoaded: Bool
    @ObservationIgnored private let retry = LoadRetry()
    @ObservationIgnored var saveDelay: Duration = .milliseconds(400)

    init(
        store: GameStore, logs: GameLogStore = MemoryGameLogStore(), game: LifeGame? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.store = store
        self.logs = logs
        self.clock = clock
        self.random = random
        isLoaded = game != nil
        log = GameLog(game: game ?? LifeGame(players: 4, format: .commander, now: isoString(clock())))
    }

    var now: String { isoString(clock()) }
    var currentDate: Date { clock() }

    /// Načte uloženou hru (jednou, při startu). Žádná uložená = Commander pro 4 hráče.
    func load() async {
        guard !isLoaded else { return }
        let stored: LifeGame?
        do {
            stored = try await store.load()
        } catch {
            retry.start { [weak self] in await self?.load() }
            return
        }
        retry.stop()
        if let saved = stored {
            // Průběh se ukládá zvlášť: starší změny z něj, hra sama vždy z hlavního souboru.
            let earlier = await logs.load(saved.matchId)?.earlier ?? []
            log = GameLog(game: saved, earlier: earlier)
        }
        isLoaded = true
        filmIds.formUnion(await logs.finished())
    }

    /// Sdílený stůl (`SharedTable`): dostane každou změnu z tohoto telefonu (před, po).
    @ObservationIgnored var onLocalChange: (@MainActor (LifeGame, LifeGame) -> Void)?

    func change(_ update: (inout LifeGame) -> Void) {
        var next = game
        update(&next)
        guard next != game else { return }
        let previous = game
        replace(with: next)
        isLoaded = true
        scheduleSave()
        onLocalChange?(previous, next)
    }

    /// Hra z jiného telefonu u stolu: ukáže se a uloží, zpátky se neposílá.
    func receive(_ shared: LifeGame) {
        guard shared != game else { return }
        replace(with: shared)
        isLoaded = true
        scheduleSave()
    }

    private func replace(with next: LifeGame) {
        // Nová hra: průběh té dohrané se uloží hned, ne až po zpoždění (to už by ukládalo novou).
        if next.startedAt != log.game.startedAt, log.game.winner != nil {
            let finished = log
            Task { try? await logs.save(finished) }
        }
        log.update(to: next)
        if next.winner != nil { filmIds.insert(next.matchId) } else { filmIds.remove(next.matchId) }
    }

    /// Film dohrané hry podle id záznamu ve Statistikách.
    func gameLog(_ matchId: String) async -> GameLog? {
        matchId == game.matchId ? log : await logs.load(matchId)
    }

    private func scheduleSave() {
        pendingSave.schedule(after: saveDelay) { [weak self] in await self?.saveNow() }
    }

    /// Okamžitý zápis (aplikace jde do pozadí).
    func saveNow() async {
        pendingSave.cancel()
        guard isLoaded else { return }
        let log = log
        try? await store.save(log.game)
        if !log.earlier.isEmpty || !log.game.history.isEmpty { try? await logs.save(log) }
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
        change { $0.makeActive(playerId, at: now) }
    }

    func setTimer(_ mode: GameTimer.Mode?, seconds: Int? = nil) {
        let now = now
        change { $0.setTimer(mode, seconds: seconds, at: now) }
    }

    func toggleTimerPause() {
        let now = now
        change { $0.toggleTimerPause(at: now) }
    }

    func newGame(players: Int, startingLife: Int, commander: Bool, format: GameFormat?) {
        let names = game.players.map(\.name)
        let colors = game.players.map(\.color)
        let now = now
        let seats = game.players
        let timer = game.timer?.fresh
        change {
            $0 = LifeGame(
                players: players, startingLife: startingLife, commander: commander, format: format,
                names: names, colors: colors, now: now
            )
            $0.timer = timer
            // Kdo kde sedí, s jakým balíčkem hraje a jeho velitel na panelu zůstane.
            for (index, seat) in seats.enumerated() where index < $0.players.count {
                $0.players[index].profileId = seat.profileId
                $0.players[index].deck = seat.deck
                $0.players[index].partner = seat.partner
                $0.players[index].commanderName = seat.commanderName
                $0.players[index].commanderImage = seat.commanderImage
                $0.players[index].infect = seat.infect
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
        GameModel(store: FileGameStore(), logs: FileGameLogStore())
    }

    #if DEBUG
    /// Model pro náhledy a snapshoty: rozehraná hra se vším, co panel umí ukázat.
    static func preview(players: Int = 4, timer: GameTimer.Mode? = nil) -> GameModel {
        let now = "2026-12-09T20:00:00.000Z"
        var game = LifeGame(players: players, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára", "Ondra", "Míša"], now: now)
        game.changeLife("p1", by: -3, at: now)
        game.changeCounter("p2", .poison, by: 3, at: now)
        game.changeCommanderDamage("p3", from: "p1", by: 7, at: now)
        game.changeCounter("p1", .commanderCasts, by: 1, at: now)
        game.toggleMonarch("p4")
        game.setTimer(timer, at: now)
        game.startTurns(with: "p1", at: "2026-12-09T20:58:00.000Z")
        return GameModel(
            store: MemoryGameStore(game), game: game,
            clock: { Date(timeIntervalSince1970: 1_796_850_000) }, random: { 0.42 }
        )
    }

    /// Čerstvá hra bez jediné změny (záložka Hra nabízí „Hrát“, ne „Pokračovat“).
    static func previewFresh(players: Int = 4) -> GameModel {
        let now = "2026-12-09T20:00:00.000Z"
        let game = LifeGame(players: players, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára", "Ondra", "Míša"], now: now)
        return GameModel(
            store: MemoryGameStore(game), game: game,
            clock: { Date(timeIntervalSince1970: 1_796_850_000) }, random: { 0.42 }
        )
    }
    #endif
}
