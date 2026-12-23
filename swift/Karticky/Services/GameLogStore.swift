import Foundation
import KartickyCore

/// Kam se ukládá celý průběh her (pro film hry). V aplikaci soubory, v náhledech a testech paměť.
protocol GameLogStore: Sendable {
    func load(_ matchId: String) async -> GameLog?
    func save(_ log: GameLog) async throws
    /// Id her (`LifeGame.matchId`), které mají film: dohrané, s vítězem.
    func finished() async -> Set<String>
}

/// Průběh každé hry v `Application Support/karticky-game-logs/<id hry>.json`. Drží posledních
/// `limit` her, starší soubory maže (statistiky hry zůstávají).
actor FileGameLogStore: GameLogStore {
    static let folder = "karticky-game-logs"
    private let directory: URL
    private let limit: Int

    init(directory: URL? = nil, limit: Int = 100) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = support.appending(path: Self.folder, directoryHint: .isDirectory)
        self.limit = limit
    }

    func load(_ matchId: String) -> GameLog? { file(matchId).read() }

    func save(_ log: GameLog) throws {
        try file(log.game.matchId).write(log)
        prune()
    }

    func finished() -> Set<String> {
        Set(files().compactMap { url -> String? in
            let log = JSONFileStore<GameLog>(fileName: url.lastPathComponent, directory: directory).read()
            return log.flatMap { $0.game.winner == nil ? nil : $0.game.matchId }
        })
    }

    private func file(_ matchId: String) -> JSONFileStore<GameLog> {
        JSONFileStore(fileName: matchId.replacingOccurrences(of: ":", with: "-") + ".json", directory: directory)
    }

    /// Soubory od nejnovější hry (id začíná časem začátku).
    private func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func prune() {
        for url in files().dropFirst(limit) { try? FileManager.default.removeItem(at: url) }
    }
}

actor MemoryGameLogStore: GameLogStore {
    private var logs: [String: GameLog]

    init(_ logs: [GameLog] = []) {
        self.logs = Dictionary(logs.map { ($0.game.matchId, $0) }) { $1 }
    }

    func load(_ matchId: String) -> GameLog? { logs[matchId] }
    func save(_ log: GameLog) { logs[log.game.matchId] = log }
    func finished() -> Set<String> { Set(logs.values.filter { $0.game.winner != nil }.map(\.game.matchId)) }
}
