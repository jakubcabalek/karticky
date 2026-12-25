import Foundation
import KartickyCore
import KartickyUI
import os
import Testing
@testable import Karticky

@MainActor
private final class ShownNotice {
    var notice: AppNotice?
}

@MainActor
struct AppModelTests {
    private let card = CardPrinting(json: [
        "id": .string("bolt"), "name": .string("Lightning Bolt"), "prices": .object(["eur": .number(1.2)])
    ])

    @Test func addRemoveAndSave() async throws {
        let store = MemoryLibraryStore()
        let model = AppModel(store: store, library: Library(), clock: { Date(timeIntervalSince1970: 1_794_916_800) })
        model.saveDelay = .zero

        model.add(card, to: .collection)
        model.add(card, to: .collection, quantity: 2)
        #expect(model.library.collection.map(\.quantity) == [3])
        #expect(model.library.collection[0].addedAt == "2026-11-17T12:00:00.000Z")

        model.remove("bolt:nonfoil", from: .collection)
        #expect(model.library.collection.isEmpty)
        // Smazání se zapíše, ať ho synchronizace nevrátí.
        #expect(model.library.deleted?["c:bolt:nonfoil"] == "2026-11-17T12:00:00.000Z")

        await model.saveNow()
        #expect(await store.library == model.library)
    }

    /// „Vrátit“ v hlášení vrátí řádek i s tím, co na něm bylo, a synchronizace ho podruhé nesmaže.
    @Test func removedCardComesBack() async throws {
        let time = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_794_916_800))
        let model = AppModel(store: MemoryLibraryStore(), library: Library(), clock: {
            time.withLock { now in
                now += 1
                return now
            }
        })
        model.add(card, to: .collection, quantity: 3)
        model.update(.collection) { entries in entries.map { var entry = $0; entry.extra["binder"] = .string("Rare"); return entry } }
        let entry = try #require(model.library.collection.first)

        let shown = ShownNotice()
        var links = AppLinks()
        links.notify = { shown.notice = $0 }
        model.removeWithUndo(entry, from: .collection, links: links)
        #expect(model.library.collection.isEmpty)
        let afterRemoval = model.library

        try #require(shown.notice?.action).run()
        #expect(model.library.collection.map(\.quantity) == [3])
        #expect(model.library.collection[0].extra["binder"] == .string("Rare"))
        #expect(mergeLibraries(model.library, afterRemoval).collection.map(\.key) == ["bolt:nonfoil"])
    }

    @Test func wishlistTargetAndAcquire() {
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        model.add(card, to: .wishlist)
        model.setTargetPrice("bolt:nonfoil", to: 1.5)
        #expect(priceAlerts(model.library.wishlist).count == 1)
        model.markAcquired("bolt:nonfoil")
        #expect(model.library.wishlist.isEmpty)
        #expect(model.library.collection.map(\.key) == ["bolt:nonfoil"])
    }

    @Test func unchangedLibraryIsNotSaved() async {
        let store = MemoryLibraryStore()
        let model = AppModel(store: store, library: Library())
        model.saveDelay = .zero
        model.remove("nothing", from: .collection)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await store.saves == 0)
    }

    @Test func notLoadedLibraryIsNeverSaved() async {
        let store = MemoryLibraryStore(.sample)
        let model = AppModel(store: store)
        model.add(card, to: .collection)
        await model.saveNow()
        #expect(await store.saves == 0)
        await model.load()
        #expect(model.library == .sample)
        model.add(card, to: .collection)
        await model.saveNow()
        #expect(await store.library.collection.count == Library.sample.collection.count + 1)
    }

    @Test func fileStoreRoundTripAndBrokenFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileLibraryStore(directory: directory)
        #expect(try await store.load() == Library())

        try await store.save(.sample)
        #expect(try await store.load() == .sample)

        try Data("{ nedopsané".utf8).write(to: store.url)
        #expect(try await store.load() == Library())
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path())
        #expect(files.contains { $0.contains("broken") })
    }

    @Test func pricesFromTyping() {
        let rates = ExchangeRates(date: "2026-12-09", eur: 25, usd: 20)
        #expect(targetFromField("12,5", nil) == .value(12.5))
        #expect(targetFromField("250 Kč", rates) == .value(10))
        #expect(targetFromField("", rates) == .empty)
        #expect(targetFromField("abc", rates) == .invalid)
        #expect(targetFromField("0,1", rates) == .invalid)
        #expect(targetFieldText(10, rates) == "250")
        #expect(targetFieldText(12.5, nil) == "12,50")
        #expect(formatNumber(12.5) == "12,50")
        #expect(cardCount(1) == "1 karta")
        #expect(cardCount(3) == "3 karty")
        #expect(cardCount(12) == "12 karet")
        #expect(droppedLabel(1) == "1 zlevnila")
        #expect(droppedLabel(3) == "3 zlevnily")
        #expect(droppedLabel(5) == "5 zlevnilo")
    }

    @Test func searchFilters() {
        let collection = Library.sample.collection
        #expect(collection.filter(CollectionFilter.all.matches).count == collection.count)
        #expect(collection.filter(CollectionFilter.foil.matches).allSatisfy { $0.finish == .foil })
        #expect(collection.filter(CollectionFilter.color(.red).matches).allSatisfy { $0.card.colors.contains("R") })
    }
}
