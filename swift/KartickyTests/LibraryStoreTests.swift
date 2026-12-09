import Foundation
import KartickyCore
import KartickyUI
import Testing
@testable import Karticky

/// Ukládání knihovny: žádná ztráta dat, ani když soubor nejde přečíst, ani při rychlých změnách.
@MainActor
struct LibraryStoreTests {
    private let card = CardPrinting(json: [
        "id": .string("bolt"), "name": .string("Lightning Bolt"), "prices": .object(["eur": .number(1.2)])
    ])

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    /// Hlavní oprava: knihovna, kterou při startu nejde přečíst (telefon ještě nebyl odemčen),
    /// se nesmí nahradit prázdnou a pak uložit přes skutečná data.
    @Test func unreadableLibraryIsNeverOverwritten() async {
        let store = MemoryLibraryStore(.sample, failingLoads: 1)
        let model = AppModel(store: store)
        model.saveDelay = .zero
        await model.load()
        #expect(!model.isLoaded)
        #expect(model.loadFailed)

        model.add(card, to: .collection)
        await model.saveNow()
        #expect(await store.saves == 0)
        #expect(await store.library == .sample)

        // Data jsou zase dostupná: druhý pokus načte skutečnou knihovnu.
        await model.load()
        #expect(model.isLoaded)
        #expect(!model.loadFailed)
        #expect(model.library == .sample)
    }

    @Test func fileThatCannotBeReadThrows() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLibraryStore(directory: directory)
        // Místo souboru složka: existuje, ale přečíst nejde (stejně jako soubor chráněný do odemčení).
        try FileManager.default.createDirectory(at: store.url, withIntermediateDirectories: true)
        await #expect(throws: LibraryUnreadable.self) { try await store.load() }
        #expect(FileManager.default.fileExists(atPath: store.url.path(percentEncoded: false)))
    }

    @Test func brokenFileFallsBackToBackup() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLibraryStore(directory: directory)
        try await store.save(.sample)
        var changed = Library.sample
        changed.collection.removeLast()
        // Druhý zápis odloží předchozí verzi jako zálohu.
        try await store.save(changed)
        #expect(FileManager.default.fileExists(atPath: store.backupURL.path(percentEncoded: false)))
        #expect(try await store.load() == changed)

        try Data("{ nedopsané".utf8).write(to: store.url)
        #expect(try await store.load() == .sample)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        #expect(files.contains { $0.contains("broken") })
    }

    @Test func backupIsTakenAtMostDaily() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLibraryStore(directory: directory)
        try await store.save(.sample)
        try await store.save(Library())
        try await store.save(Library(deleted: [:]))
        // Záloha je pořád ta první (sample), ne prázdná knihovna z druhého zápisu.
        let backup = try Library.decode(Data(contentsOf: store.backupURL))
        #expect(backup == .sample)
    }

    @Test func savedFileIsReadableByOlderVersions() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLibraryStore(directory: directory)
        try await store.save(.sample)
        // Dřívější verze četla soubor přes JSONDecoder; nový zápis jí musí jít přečíst.
        let data = try Data(contentsOf: store.url)
        #expect(try JSONDecoder().decode(Library.self, from: data) == .sample)
    }

    @Test func rapidChangesEndWithLatestLibrarySaved() async {
        let store = MemoryLibraryStore()
        let model = AppModel(store: store, library: Library())
        model.saveDelay = .zero
        for quantity in 1...20 {
            model.add(card, to: .collection, quantity: quantity)
            if quantity.isMultiple(of: 3) { Task { await model.saveNow() } }
        }
        await model.saveNow()
        #expect(await store.library == model.library)
        #expect(model.library.collection.first?.quantity == 210)
    }

    @Test func nothingNewMeansNoWrite() async {
        let store = MemoryLibraryStore()
        let model = AppModel(store: store, library: Library())
        model.add(card, to: .collection)
        await model.saveNow()
        await model.saveNow()
        await model.saveNow()
        #expect(await store.saves == 1)
    }
}
