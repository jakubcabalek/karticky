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
        #expect(try await store.load() == data)
    }

    @Test func gameFileIsSortedJSONAndRoundTrips() async throws {
        let store = FileGameStore(directory: temporaryDirectory())
        let game = LifeGame(players: 2, format: .commander, now: "2026-12-09T20:00:00.000Z")
        try await store.save(game)

        #expect(store.url.lastPathComponent == "karticky-life-game-v1.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try Data(contentsOf: store.url) == encoder.encode(game))
        #expect(try await store.load() == game)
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
        #expect(try await store.load().ratesCheckedAt == prices.ratesCheckedAt)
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
        #expect(try await store.load() == nil)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{ nedopsané".utf8).write(to: store.url)
        #expect(try await store.load() == nil)
        #expect(try await FilePriceStore(directory: directory).load().history == PriceHistory())
    }

    /// Poškozený soubor se odloží vedle, ať ho další zápis nepřepíše.
    @Test func brokenFileIsSetAside() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileStatsStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let broken = Data("{ nedopsané".utf8)
        try broken.write(to: store.url)

        #expect(try await store.load() == nil)
        try await store.save(.fresh())
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let kept = try #require(files.first { $0.lastPathComponent.contains("broken") })
        #expect(try Data(contentsOf: kept) == broken)
    }

    /// Statistiky, které při startu nejdou přečíst, se nesmí přepsat prázdnými.
    @Test func unreadableStatsAreNeverOverwritten() async {
        let data = StatsData(profile: PlayerProfile(id: "kuba", name: "Kuba"), matches: [], friends: [])
        let store = MemoryStatsStore(data, failingLoads: 1)
        let model = StatsModel(store: store)
        await model.load()
        #expect(!model.isLoaded)
        model.rename(to: "Někdo jiný")
        await model.saveNow()
        #expect(await store.data == data)

        await model.load()
        #expect(model.isLoaded)
        #expect(model.data == data)
    }

    /// Obnova na pozadí před odemčením nesmí přepsat historii cen ani do ní zapsat nulu za prázdnou sbírku.
    @Test func refreshWaitsForReadableData() async {
        let rates = ExchangeRates(date: "2026-12-09", eur: 25, usd: 21)
        let saved = StoredPrices(rates: rates, ratesCheckedAt: nil, history: PriceHistory())
        func tracker(_ store: MemoryPriceStore) -> PriceTracker {
            PriceTracker(store: store, dependencies: .init(
                fetchRates: { rates }, fetchCards: { _ in [] },
                fetchShopPrices: { ShopPrices(name: $0, shops: []) }, notify: { _, _ in }
            ))
        }
        let lockedPrices = MemoryPriceStore(saved, failingLoads: 1)
        await tracker(lockedPrices).refresh(AppModel(store: MemoryLibraryStore(.sample)))
        #expect(await lockedPrices.saves == 0)

        let lockedLibrary = MemoryPriceStore(saved)
        await tracker(lockedLibrary).refresh(AppModel(store: MemoryLibraryStore(.sample, failingLoads: 1)))
        #expect(await lockedLibrary.saves == 0)
    }
}
