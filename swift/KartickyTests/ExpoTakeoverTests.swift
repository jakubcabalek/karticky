import Foundation
@testable import Karticky
import KartickyCore
import Testing

/// Převzetí dat z Expo aplikace: spojení s knihovnou Swift aplikace, hra jen když žádná není, jednou.
final class ExpoTakeoverTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "expo-\(UUID().uuidString)")
    private let defaults: UserDefaults

    private let suite = "expo-takeover-\(UUID().uuidString)"

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeExpo(library: Library?, game: LifeGame?) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var manifest: [String: JSONValue] = [:]
        if let library {
            // Knihovna v souboru pojmenovaném MD5 klíče, jako u hodnot delších než 1024 znaků.
            manifest["karticky-library-v1"] = .null
            try library.encoded().write(to: directory.appending(path: ExpoStorage.fileName(forKey: "karticky-library-v1")))
        }
        if let game {
            manifest[ExpoStorage.gameKey] = .string(String(bytes: game.json.serialized(sortedKeys: true), encoding: .utf8) ?? "")
        }
        try JSONValue.object(manifest).serialized(sortedKeys: true).write(to: directory.appending(path: "manifest.json"))
    }

    private func card(_ id: String) -> CardPrinting {
        CardPrinting(json: ["id": .string(id), "name": .string("Karta \(id)"), "set": .string("dom"), "lang": .string("en")])
    }

    @Test func mergesLibraryAndTakesGameOnce() async throws {
        var expo = emptyLibrary()
        expo.collection = addCard([], card("expo-card"), quantity: 3, now: "2026-11-01T00:00:00.000Z")
        let game = LifeGame(players: 2, format: .commander, now: "2026-11-01T00:00:00.000Z")
        try writeExpo(library: expo, game: game)

        var swift = emptyLibrary()
        swift.collection = addCard([], card("swift-card"), now: "2026-12-01T00:00:00.000Z")
        let libraryStore = MemoryLibraryStore(swift)
        let gameStore = MemoryGameStore()

        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: libraryStore, gameStore: gameStore)
        let saved = await libraryStore.library
        #expect(Set(saved.collection.map(\.card.id)) == ["expo-card", "swift-card"])
        #expect(await gameStore.game == game)
        #expect(defaults.bool(forKey: ExpoTakeover.doneKey))
        let summary = try #require(defaults.data(forKey: ExpoTakeover.summaryKey))
        #expect(try JSONDecoder().decode(ExpoTakeover.Summary.self, from: summary).cards == 3)

        // Podruhé už nic: karta smazaná ve Swift aplikaci se z Expo dat nevrátí.
        try await libraryStore.save(swift)
        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: libraryStore, gameStore: gameStore)
        #expect(await libraryStore.library == swift)
    }

    @Test func keepsRunningGame() async throws {
        let expoGame = LifeGame(players: 2, format: .commander, now: "2026-11-01T00:00:00.000Z")
        let swiftGame = LifeGame(players: 4, format: .commander, now: "2026-12-01T00:00:00.000Z")
        try writeExpo(library: nil, game: expoGame)
        let gameStore = MemoryGameStore(swiftGame)
        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: MemoryLibraryStore(), gameStore: gameStore)
        #expect(await gameStore.game == swiftGame)
    }

    @Test func unreadableLibraryWaitsForNextLaunch() async throws {
        var expo = emptyLibrary()
        expo.collection = addCard([], card("expo-card"), now: "2026-11-01T00:00:00.000Z")
        try writeExpo(library: expo, game: nil)
        let libraryStore = MemoryLibraryStore(failingLoads: 1)
        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: libraryStore, gameStore: MemoryGameStore())
        #expect(!defaults.bool(forKey: ExpoTakeover.doneKey))
        #expect(await libraryStore.saves == 0)

        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: libraryStore, gameStore: MemoryGameStore())
        #expect(await libraryStore.library.collection.map(\.card.id) == ["expo-card"])
        #expect(defaults.bool(forKey: ExpoTakeover.doneKey))
    }

    @Test func nothingToTakeOver() async {
        let libraryStore = MemoryLibraryStore()
        await ExpoTakeover.run(defaults: defaults, directories: [directory], libraryStore: libraryStore, gameStore: MemoryGameStore())
        #expect(defaults.bool(forKey: ExpoTakeover.doneKey))
        #expect(defaults.data(forKey: ExpoTakeover.summaryKey) == nil)
        #expect(await libraryStore.saves == 0)
    }
}
