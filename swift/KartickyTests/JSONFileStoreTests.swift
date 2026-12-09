import Foundation
import KartickyCore
import Testing
@testable import Karticky

/// Soubory statistik, hry a cen: stejné jméno, stejný obsah jako před sjednocením do `JSONFileStore`.
@MainActor
struct JSONFileStoreTests {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    @Test func statsFileIsSortedJSONAndRoundTrips() async throws {
        let directory = temporaryDirectory()
        let store = FileStatsStore(directory: directory)
        let data = StatsData(profile: PlayerProfile(id: "kuba", name: "Kuba"), matches: [], friends: [])
        try await store.save(data)

        #expect(store.url.lastPathComponent == "karticky-matches-v1.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try Data(contentsOf: store.url) == encoder.encode(data))
        #expect(await store.load() == data)
    }

    @Test func gameFileIsSortedJSONAndRoundTrips() async throws {
        let store = FileGameStore(directory: temporaryDirectory())
        let game = LifeGame(players: 2, format: .commander, now: "2026-12-09T20:00:00.000Z")
        try await store.save(game)

        #expect(store.url.lastPathComponent == "karticky-life-game-v1.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try Data(contentsOf: store.url) == encoder.encode(game))
        #expect(await store.load() == game)
    }

    @Test func pricesFileKeepsUnsortedEncoding() async throws {
        let store = FilePriceStore(directory: temporaryDirectory())
        let prices = StoredPrices(rates: nil, ratesCheckedAt: Date(timeIntervalSince1970: 1_796_850_000), history: PriceHistory())
        try await store.save(prices)

        #expect(store.url.lastPathComponent == "karticky-prices-v1.json")
        // Bez řazení klíčů není pořadí v JSON stálé ani mezi dvěma zápisy, porovná se tedy obsah.
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? NSDictionary
        let expected = try JSONSerialization.jsonObject(with: JSONEncoder().encode(prices)) as? NSDictionary
        #expect(written != nil && written == expected)
        #expect(await store.load().ratesCheckedAt == prices.ratesCheckedAt)
    }

    @Test func scanBatchFileRoundTripsAndClears() throws {
        let store = FileScanBatchStore(directory: temporaryDirectory())
        let batch = ScanBatch(startedAt: "2026-12-10T08:00:00.000Z")
        store.save(batch)

        #expect(store.url.lastPathComponent == "karticky-scan-batch-v1.json")
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? NSDictionary
        let expected = try JSONSerialization.jsonObject(with: JSONEncoder().encode(batch)) as? NSDictionary
        #expect(written != nil && written == expected)
        #expect(store.load() == batch)
        store.clear()
        #expect(store.load() == nil)
    }

    @Test func missingOrBrokenFileReadsAsNothing() async throws {
        let directory = temporaryDirectory()
        let store = FileGameStore(directory: directory)
        #expect(await store.load() == nil)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{ nedopsané".utf8).write(to: store.url)
        #expect(await store.load() == nil)
        #expect(await FilePriceStore(directory: directory).load().history == PriceHistory())
    }
}
