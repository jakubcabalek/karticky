import Foundation
import KartickyCore
import XCTest
@testable import Karticky

/// Rychlý sken do Sbírky: jeden kus v rámečku se zapíše jednou, druhý kus po vyndání prvního znovu,
/// jiná karta položená na předchozí hned; kamera čte dál, i když se předchozí karta ještě dohledává;
/// „Jiná edice“ načte tisky ze Scryfallu a vymění uložený kus bez navýšení počtu.
@MainActor
final class ScanControllerTests: XCTestCase {
    private final class TestClock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private static func printing(_ id: String, set: String, number: String, lang: String = "en") -> CardPrinting {
        CardPrinting(json: [
            "id": .string(id), "oracleId": .string("o-gray"), "name": .string("Gray Merchant of Asphodel"),
            "set": .string(set), "setName": .string(set.uppercased()), "collectorNumber": .string(number),
            "lang": .string(lang), "typeLine": .string("Creature — Zombie"), "manaCost": .string("{3}{B}{B}")
        ])
    }

    private let unf = printing("gray-unf", set: "unf", number: "75")
    private let ths = printing("gray-ths", set: "ths", number: "89")
    private let thsDE = printing("gray-ths-de", set: "ths", number: "89", lang: "de")
    private let bolt = CardPrinting(json: [
        "id": .string("bolt-m10"), "oracleId": .string("o-bolt"), "name": .string("Lightning Bolt"),
        "set": .string("m10"), "setName": .string("Magic 2010"), "collectorNumber": .string("146"), "lang": .string("en")
    ])
    private let boltFrame = CameraFrame(lines: ["Lightning Bolt", "Instant", "0146 C", "M10 • EN"], cardFound: true)
    /// Co kamera čte z karty: řádek se sběratelským číslem, nebo jen jméno.
    private let lineFrame = CameraFrame(lines: ["0075 C", "UNF • EN"], cardFound: true)
    private let nameFrame = CameraFrame(lines: ["Gray Merchant of Asphodel", "Creature — Zombie"], cardFound: true)
    private let empty = CameraFrame(lines: [], cardFound: false)

    private func controller(_ clock: TestClock, printings: [CardPrinting]? = nil) -> (ScanController, AppModel) {
        let unf = unf
        let bolt = bolt
        let all = printings
        let lookup = ScanLookup(
            bySetNumber: { set, number, _ in set == "unf" && number == "75" ? unf : set == "m10" && number == "146" ? bolt : nil },
            byName: { _, _, _ in [unf] },
            fuzzy: { _ in unf },
            printings: { _ in
                guard let all else { throw URLError(.notConnectedToInternet) }
                return all
            }
        )
        let scan = ScanController(
            lookup: lookup, store: MemoryScanBatchStore(),
            batch: ScanBatch(target: .quick(.collection), startedAt: "2026-12-10T00:00:00.000Z"), clock: { clock.now }
        )
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        scan.model = model
        return (scan, model)
    }

    /// Snímky po 0,1 s; po každém se nechá doběhnout rozpoznání.
    private func show(_ scan: ScanController, _ clock: TestClock, _ frames: [CameraFrame]) async {
        for frame in frames {
            clock.now += 0.1
            scan.handle(frame)
            // Rozpoznání běží v samostatné úloze; počká se, než doběhne (pod zátěží to trvá déle).
            for _ in 0..<20 { await Task.yield() }
            for _ in 0..<500 where scan.isIdentifying { try? await Task.sleep(for: .milliseconds(2)) }
        }
    }

    private func copies(_ model: AppModel) -> Int { model.library.collection.reduce(0) { $0 + $1.quantity } }

    func testCardLeftInFrameIsSavedOnceAndSecondCopyAfterRemoval() async {
        let clock = TestClock()
        let (scan, model) = controller(clock)
        // Karta leží 6 s v rámečku a hýbe se: střídá se řádek, jméno a krátké výpadky OCR.
        var held: [CameraFrame] = []
        for tick in 0..<60 { held.append([lineFrame, lineFrame, nameFrame, empty, nameFrame, lineFrame][tick % 6]) }
        await show(scan, clock, held)
        XCTAssertEqual(copies(model), 1)
        XCTAssertTrue(scan.waitingForRemoval)

        // Vyndání: prázdný rámeček 1,6 s. Pak druhý kus stejného tisku.
        await show(scan, clock, Array(repeating: empty, count: 16))
        XCTAssertFalse(scan.waitingForRemoval)
        await show(scan, clock, [lineFrame, lineFrame, lineFrame])
        XCTAssertEqual(copies(model), 2)
        XCTAssertEqual(scan.batch.items.count, 2)
    }

    func testOtherCardOnTopIsSavedWithoutRemovingFirst() async {
        let clock = TestClock()
        let (scan, model) = controller(clock)
        await show(scan, clock, [lineFrame, lineFrame, lineFrame, boltFrame, boltFrame, boltFrame, boltFrame])
        XCTAssertEqual(scan.batch.items.map(\.card.id), ["gray-unf", "bolt-m10"])
        XCTAssertEqual(copies(model), 2)
        XCTAssertTrue(scan.waitingForRemoval)
    }

    func testNextCardIsReadWhileFirstIsLookedUp() async {
        let clock = TestClock()
        let unf = unf, bolt = bolt
        let lookup = ScanLookup(
            bySetNumber: { set, _, _ in
                if set == "unf" { try await Task.sleep(for: .milliseconds(150)) }
                return set == "unf" ? unf : bolt
            },
            byName: { _, _, _ in [] }, fuzzy: { _ in nil }
        )
        let scan = ScanController(
            lookup: lookup, store: MemoryScanBatchStore(),
            batch: ScanBatch(target: .always(.collection), startedAt: "2026-12-10T00:00:00.000Z"), clock: { clock.now }
        )
        // Všechny snímky přijdou, než se první karta dohledá.
        for frame in [lineFrame, lineFrame, boltFrame, boltFrame] {
            clock.now += 0.1
            scan.handle(frame)
        }
        for _ in 0..<500 where scan.isIdentifying { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(scan.batch.items.map(\.card.id), ["gray-unf", "bolt-m10"])
    }

    func testOfflineCardIsRetriedAndThenReported() async {
        let clock = TestClock()
        let lookup = ScanLookup(
            bySetNumber: { _, _, _ in throw URLError(.notConnectedToInternet) },
            byName: { _, _, _ in throw URLError(.notConnectedToInternet) }, fuzzy: { _ in throw URLError(.notConnectedToInternet) }
        )
        let scan = ScanController(
            lookup: lookup, store: MemoryScanBatchStore(), batch: ScanBatch(target: .always(.collection), startedAt: "t"),
            retryDelays: [.milliseconds(1)], clock: { clock.now }
        )
        await show(scan, clock, [lineFrame, lineFrame])
        XCTAssertTrue(scan.batch.items.isEmpty)
        XCTAssertEqual(scan.hint?.contains("internet"), true)
        XCTAssertFalse(scan.waitingForRemoval)
    }

    func testQuantityAndFixingOlderCard() async throws {
        let clock = TestClock()
        let (scan, model) = controller(clock)
        await show(scan, clock, [lineFrame, lineFrame, boltFrame, boltFrame])
        let first = try XCTUnwrap(scan.batch.items.first).id
        scan.setQuantity(4, for: first)
        XCTAssertEqual(copies(model), 5)
        // Opravuje se starší karta, ne ta poslední.
        XCTAssertNotEqual(scan.lastItem?.id, first)
        XCTAssertEqual(scan.batch.items.first?.card.id, "gray-unf")
        // Úplně jiná karta: tisky té původní se už nenabízejí.
        scan.replace(first, with: bolt)
        XCTAssertEqual(model.library.collection.map(\.quantity), [5])
        let fixed = try XCTUnwrap(scan.batch.items.first { $0.id == first })
        XCTAssertEqual(fixed.card.id, "bolt-m10")
        XCTAssertEqual(fixed.alternatives, [])
        XCTAssertEqual(fixed.quantity, 4)
    }

    func testOtherPrintingLoadsAndReplacesSavedCopy() async throws {
        let clock = TestClock()
        let (scan, model) = controller(clock, printings: [unf, ths, thsDE])
        await show(scan, clock, [lineFrame, lineFrame])
        let item = try XCTUnwrap(scan.lastItem)
        XCTAssertTrue(item.alternatives.isEmpty)

        let count = try await scan.loadAlternatives(item.id)
        XCTAssertEqual(count, 2)
        XCTAssertEqual(scan.lastItem?.alternatives.map(\.id), ["gray-ths", "gray-ths-de"])

        scan.replace(item.id, with: ths)
        XCTAssertEqual(model.library.collection.map(\.card.id), ["gray-ths"])
        XCTAssertEqual(copies(model), 1)
    }

    func testNoOtherPrintingAndFailedLoad() async throws {
        let clock = TestClock()
        let (only, _) = controller(clock, printings: [unf])
        await show(only, clock, [lineFrame, lineFrame])
        let onlyCount = try await only.loadAlternatives(XCTUnwrap(only.lastItem).id)
        XCTAssertEqual(onlyCount, 0)

        let (offline, _) = controller(clock)
        await show(offline, clock, [lineFrame, lineFrame])
        let id = try XCTUnwrap(offline.lastItem).id
        do {
            try await offline.loadAlternatives(id)
            XCTFail("bez sítě se tisky nenačtou")
        } catch {}
        XCTAssertTrue(offline.loadingAlternatives.isEmpty)
    }

    // MARK: - Nový balíček, přesun a odchod

    private func newDeckController(_ clock: TestClock) -> (ScanController, AppModel) {
        let (scan, model) = controller(clock)
        scan.setTarget(.quick(.newDeck))
        return (scan, model)
    }

    func testNewDeckCardsGoToCollectionTooAndDeckIsKeptForLater() async throws {
        let clock = TestClock()
        let (scan, model) = newDeckController(clock)
        await show(scan, clock, [lineFrame, lineFrame, boltFrame, boltFrame])
        let deck = try XCTUnwrap(model.library.decks.first)
        XCTAssertEqual(scan.batch.newDeckId, deck.id)
        XCTAssertEqual(deck.main.count, 2)
        XCTAssertEqual(copies(model), 2)
        // Návrat ke skeneru: pokračuje se ve stejném balíčku.
        scan.startQuick(into: model)
        XCTAssertEqual(scan.batch.target, .quick(.deck(deck.id)))
        XCTAssertEqual(scan.batch.items.count, 2)

        XCTAssertEqual(scan.finishQuick(), deck.id)
        XCTAssertTrue(scan.batch.items.isEmpty)
        XCTAssertEqual(scan.batch.target, .quick(.newDeck))
        XCTAssertEqual(model.library.decks.count, 1)
    }

    func testUndoingEveryCardRemovesNewDeck() async throws {
        let clock = TestClock()
        let (scan, model) = newDeckController(clock)
        await show(scan, clock, [lineFrame, lineFrame])
        scan.remove(try XCTUnwrap(scan.lastItem).id)
        XCTAssertEqual(copies(model), 0)
        XCTAssertNil(scan.finishQuick())
        XCTAssertTrue(model.library.decks.isEmpty)
    }

    func testMovingSavedCard() async throws {
        let clock = TestClock()
        let (scan, model) = newDeckController(clock)
        await show(scan, clock, [lineFrame, lineFrame])
        let id = try XCTUnwrap(scan.lastItem).id
        scan.move(id, to: .wishlist)
        XCTAssertEqual(model.library.wishlist.map(\.card.id), ["gray-unf"])
        XCTAssertEqual(copies(model), 0)
        XCTAssertEqual(model.library.decks.first?.main, [])
        scan.move(id, to: .collection)
        XCTAssertTrue(model.library.wishlist.isEmpty)
        XCTAssertEqual(copies(model), 1)
    }

    func testDeletedDeckFallsBackToCollection() {
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        let scan = ScanController(
            store: MemoryScanBatchStore(), batch: ScanBatch(target: .quick(.deck("smazany")), startedAt: "t")
        )
        scan.startQuick(into: model)
        XCTAssertEqual(scan.batch.target, .quick(.collection))
    }

    /// Dávka ze starší verze: nic se neztratí ani nezapíše bez zeptání, pak se skener přepne na ukládání hned.
    func testUnsavedCardsFromOlderVersion() {
        let model = AppModel(store: MemoryLibraryStore(), library: Library())
        var batch = ScanBatch(target: .ask, startedAt: "t")
        _ = batch.add(ScanIdentification(status: .found, method: .name, printing: unf), id: "1", now: "t")
        _ = batch.add(ScanIdentification(status: .found, method: .name, printing: bolt), id: "2", now: "t")
        batch.update("2") { $0.destination = .newDeck }
        let scan = ScanController(store: MemoryScanBatchStore(), batch: batch)
        scan.startQuick(into: model)
        XCTAssertTrue(scan.hasUnsavedCards)
        XCTAssertEqual(copies(model), 0)

        XCTAssertNotNil(scan.saveUnsavedCards(into: model))
        XCTAssertEqual(model.library.decks.first?.main.map(\.card.id), ["bolt-m10"])
        XCTAssertEqual(copies(model), 2)
        scan.startQuick(into: model)
        XCTAssertFalse(scan.hasUnsavedCards)
        XCTAssertEqual(scan.batch.target, .quick(.collection))
    }

    func testSavedText() {
        let one = ScanItem(id: "1", card: bolt, destination: .collection, scannedAt: "t")
        let more = ScanItem(id: "2", card: unf, quantity: 4, destination: .wishlist, scannedAt: "t")
        XCTAssertEqual(scanSavedText([one], decks: []), "1 karta uložena do Sbírky")
        XCTAssertEqual(scanSavedText([more], decks: []), "4 karty uloženy do Chci")
        XCTAssertEqual(scanSavedText([one, more], decks: []), "5 karet uloženo")
    }
}
