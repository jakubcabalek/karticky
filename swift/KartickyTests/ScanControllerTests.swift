import Foundation
import KartickyCore
import XCTest
@testable import Karticky

/// Rychlý sken do Sbírky: jeden kus v rámečku se zapíše jednou, druhý kus po vyndání prvního znovu;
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
    /// Co kamera čte z karty: řádek se sběratelským číslem, nebo jen jméno.
    private let lineFrame = CameraFrame(lines: ["0075 C", "UNF • EN"], cardFound: true)
    private let nameFrame = CameraFrame(lines: ["Gray Merchant of Asphodel", "Creature — Zombie"], cardFound: true)
    private let empty = CameraFrame(lines: [], cardFound: false)

    private func controller(_ clock: TestClock, printings: [CardPrinting]? = nil) -> (ScanController, AppModel) {
        let unf = unf
        let all = printings
        let lookup = ScanLookup(
            bySetNumber: { set, number, _ in set == "unf" && number == "75" ? unf : nil },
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
}
