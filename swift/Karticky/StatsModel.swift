import Foundation
import KartickyCore
import Observation
import UIKit

/// Co se ukládá pro statistiky: já, odehrané hry a spárovaní kamarádi.
struct StatsData: Codable, Hashable, Sendable {
    var profile: PlayerProfile
    var matches: [MatchRecord]
    var friends: [Friend]

    static func fresh() -> StatsData {
        StatsData(profile: PlayerProfile(id: UUID().uuidString.lowercased(), name: ""), matches: [], friends: [])
    }
}

/// Kam se statistiky ukládají. V aplikaci soubor, v náhledech a testech paměť.
protocol StatsStore: Sendable {
    /// Chyba = statistiky na disku jsou, ale teď nejdou přečíst (`FileUnreadable`).
    func load() async throws -> StatsData?
    func save(_ data: StatsData) async throws
}

/// Statistiky v `Application Support/karticky-matches-v1.json`.
actor FileStatsStore: StatsStore {
    static let fileName = "karticky-matches-v1.json"
    private nonisolated let file: JSONFileStore<StatsData>
    nonisolated var url: URL { file.url }

    init(directory: URL? = nil) {
        file = JSONFileStore(fileName: Self.fileName, directory: directory)
    }

    func load() throws -> StatsData? { try file.load() }
    func save(_ data: StatsData) throws { try file.write(data) }
}

actor MemoryStatsStore: StatsStore {
    private(set) var data: StatsData?

    /// Test: kolikrát ještě má načtení selhat.
    private var failingLoads: Int

    init(_ data: StatsData? = nil, failingLoads: Int = 0) {
        self.data = data
        self.failingLoads = failingLoads
    }

    func load() throws -> StatsData? {
        if failingLoads > 0 {
            failingLoads -= 1
            throw FileUnreadable(underlying: CocoaError(.fileReadNoPermission))
        }
        return data
    }

    func save(_ data: StatsData) { self.data = data }
}

/// Statistiky her: kdo jsem, odehrané hry, kamarádi. Hry se zapisují z Hry (konec hry) nebo ručně.
@MainActor @Observable
final class StatsModel {
    private(set) var data: StatsData
    private(set) var isLoaded: Bool

    @ObservationIgnored private let store: StatsStore
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private let pendingSave = SaveDebouncer()
    @ObservationIgnored private let retry = LoadRetry()
    @ObservationIgnored var saveDelay: Duration = .milliseconds(400)

    init(store: StatsStore, data: StatsData? = nil, clock: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.clock = clock
        self.data = data ?? .fresh()
        isLoaded = data != nil
    }

    var now: String { isoString(clock()) }

    var profile: PlayerProfile { data.profile }
    var friends: [Friend] { data.friends }
    /// Hry bez smazaných, nejnovější první.
    var matches: [MatchRecord] { data.matches.filter { !$0.isDeleted } }
    /// Jméno pro panely a statistiky; dokud ho nezadám, „Já“.
    var myName: String { data.profile.name.isEmpty ? String(localized: "Já") : data.profile.name }

    /// Jméno pro ostatní telefony. „Já“ by u kamaráda znamenalo jeho samotného, bez jména proto posílám název telefonu.
    var sharedName: String { data.profile.name.isEmpty ? UIDevice.current.name : data.profile.name }

    var myStats: PlayerStats { PlayerStats(playerKey: profile.playerKey, name: myName, matches: data.matches) }

    func load() async {
        guard !isLoaded else { return }
        do {
            if let saved = try await store.load() { data = saved } else { scheduleSave() }
            isLoaded = true
            retry.stop()
        } catch {
            // Nenačtené statistiky se neukládají (`saveNow`), odehrané hry na disku zůstanou.
            retry.start { [weak self] in await self?.load() }
        }
    }

    func change(_ update: (inout StatsData) -> Void) {
        var next = data
        update(&next)
        guard next != data else { return }
        data = next
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave.schedule(after: saveDelay) { [weak self] in await self?.saveNow() }
    }

    func saveNow() async {
        pendingSave.cancel()
        guard isLoaded else { return }
        try? await store.save(data)
    }

    // MARK: - Akce

    func rename(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        change { $0.profile.name = trimmed }
    }

    func save(_ match: MatchRecord) {
        change { $0.matches = upsertMatch($0.matches, match) }
    }

    func delete(_ id: String) {
        let now = now
        change { $0.matches = deleteMatch($0.matches, id, now: now) }
    }

    /// Hra z počítadla: má vítěze → zapíše (nebo přepíše) se; vítěz zmizel (Zpět) → zápis se smaže.
    func record(_ game: LifeGame) {
        let now = now
        if let match = game.matchRecord(endedAt: now, recordedBy: profile.id) {
            let existing = data.matches.first { $0.id == match.id }
            // Stejný výsledek znovu (např. po načtení hry) nepřepisuje čas konce.
            if let existing, !existing.isDeleted, existing.seats == match.seats { return }
            save(match)
        } else if data.matches.contains(where: { $0.id == game.matchId && !$0.isDeleted }) {
            delete(game.matchId)
        }
    }

    func removeFriend(_ id: String) {
        change { $0.friends.removeAll { $0.id == id } }
    }

    /// Balíček od kamaráda (synchronizace přes telefon). Vrátí, kolik her přibylo nebo se změnilo.
    @discardableResult
    func receive(_ packet: SyncPacket) -> Int {
        let now = now
        var changed = 0
        change { data in
            let result = KartickyCore.receive(packet, me: data.profile, matches: data.matches, friends: data.friends, now: now)
            data.matches = result.matches
            data.friends = result.friends
            changed = result.changed
        }
        return changed
    }

    /// Co pošlu kamarádovi: moje jméno, balíčky (i s kartami, pro kurzy stolu) a hry, kde hrál i on.
    func packet(for friendKey: String, decks: [Deck]) -> SyncPacket {
        SyncPacket(from: PlayerProfile(id: profile.id, name: sharedName), decks: decks.map(MatchDeck.init(deck:)),
                   matches: data.matches, to: friendKey, lists: decks.filter(isSimulable).map(DeckList.init))
    }
}

extension Friend {
    /// Jméno kamaráda na obrazovce. Starší verze posílaly „Já“, když jméno nebylo vyplněné;
    /// v nabídce hráčů pak stálo dvakrát „Já“ a nešlo poznat, kdo je kdo.
    var displayName: String { Self.displayName(profile.name) }

    static func displayName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["", "já"].contains(trimmed.lowercased()) ? String(localized: "Kamarád beze jména") : trimmed
    }
}

extension StatsModel {
    static func live() -> StatsModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-KartickySampleLibrary") {
            return preview()
        }
        #endif
        return StatsModel(store: FileStatsStore())
    }

    #if DEBUG
    /// Ukázkové hry pro náhledy a snapshoty.
    static func preview() -> StatsModel {
        let me = PlayerProfile(id: "kuba", name: "Kuba")
        let eva = PlayerProfile(id: "eva", name: "Eva")
        let atraxa = MatchDeck(
            id: "atraxa", name: "Atraxa superfriends", colors: ["W", "U", "B", "G"], commander: "Atraxa, Praetors' Voice"
        )
        let krenko = MatchDeck(id: "izzet", name: "Izzet tempo", colors: ["U", "R"])
        let edgar = MatchDeck(id: "e1", name: "Edgar Markov", colors: ["W", "B", "R"], commander: "Edgar Markov")
        let results: [(MatchDeck, Int)] = [
            (atraxa, 0), (atraxa, 0), (krenko, 1), (atraxa, 2), (krenko, 1), (atraxa, 0), (krenko, 3), (atraxa, 1), (krenko, 1)
        ]
        let matches = results.enumerated().map { index, item in
            let day = String(format: "%02d", 20 - index * 2)
            let seats = [
                MatchSeat(name: "Kuba", profileId: me.id, deck: item.0, won: item.1 == 0, defeat: item.1 == 0 ? nil : .commander,
                          wentFirst: index.isMultiple(of: 2)),
                MatchSeat(name: "Eva", profileId: eva.id, deck: edgar, won: item.1 == 1, defeat: item.1 == 1 ? nil : .life),
                MatchSeat(name: "Tomáš", won: item.1 == 2, defeat: item.1 == 2 ? nil : .life),
                MatchSeat(name: "Bára", won: item.1 == 3, defeat: item.1 == 3 ? nil : .poison)
            ]
            return MatchRecord(
                id: "m\(index)", playedAt: "2026-11-\(day)T19:00:00.000Z", endedAt: "2026-11-\(day)T20:20:00.000Z",
                format: "commander", seats: seats, recordedBy: me.id, updatedAt: "2026-11-\(day)T20:20:00.000Z"
            )
        }
        let friend = Friend(profile: eva, decks: [edgar], lastSyncAt: "2026-11-20T21:00:00.000Z")
        let data = StatsData(profile: me, matches: matches, friends: [friend])
        return StatsModel(store: MemoryStatsStore(data), data: data, clock: { Date(timeIntervalSince1970: 1_796_850_000) })
    }
    #endif
}
