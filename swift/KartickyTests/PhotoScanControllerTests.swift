import KartickyCore
import XCTest
@testable import Karticky

/// Skenování z fotek: karty z fotky jdou do dávky jako z kamery, i stejná karta víckrát.
@MainActor
final class PhotoScanControllerTests: XCTestCase {
    private let bolt = CardPrinting(json: [
        "id": .string("bolt-m10"), "oracleId": .string("o-bolt"), "name": .string("Lightning Bolt"),
        "set": .string("m10"), "setName": .string("Magic 2010"), "collectorNumber": .string("146"),
        "lang": .string("en"), "typeLine": .string("Instant"), "manaCost": .string("{R}")
    ])

    private func controller() -> ScanController {
        let card = bolt
        let lookup = ScanLookup(
            bySetNumber: { _, _, _ in nil },
            byName: { name, _, _ in name.lowercased().contains("bolt") ? [card] : [] },
            fuzzy: { name in name.lowercased().contains("bolt") ? card : nil }
        )
        return ScanController(
            lookup: lookup, store: MemoryScanBatchStore(),
            batch: ScanBatch(target: .always(.newDeck), startedAt: "2026-12-10T00:00:00.000Z")
        )
    }

    func testSameCardTwiceOnOnePhotoCountsTwice() async {
        let scan = controller()
        let frame = CameraFrame(lines: ["Lightning Bolt", "Instant", "Lightning Bolt deals 3 damage to any target."], cardFound: true)
        let unreadable = CameraFrame(lines: ["xqzzv"], cardFound: true)
        let result = await scan.addFromPhoto([frame, frame, unreadable])
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(result.missed, 1)
        XCTAssertEqual(scan.batch.items.map(\.card.id), ["bolt-m10", "bolt-m10"])
        XCTAssertNil(scan.hint)
    }
}
