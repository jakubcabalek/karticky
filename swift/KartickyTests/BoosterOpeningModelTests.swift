import Foundation
import KartickyCore
import XCTest
@testable import Karticky

/// Otevírání boosteru: poznání boosteru z karet, foil podle složení, srovnání a uložení do Sbírky.
@MainActor
final class BoosterOpeningModelTests: XCTestCase {
    private let odds = """
    {"version":1,"sets":{"AAA":["Edice A","2026-11-13"]}}
    o1\t[["AAA","play",0.5,[["AAA","1",0,0.5]]]]
    o2\t[["AAA","play",0.1,[["AAA","2",0,0.1]]],["AAA","collector",0.4,[["AAA","2",1,0.4]]]]

    """
    private let packs = """
    {"version":1,"sets":{"AAA":["Edice A","2026-11-13"]}}
    AAA/play\t{"v":[[1,[[0,1]]]],"s":[[0,2,[[1,"AAA","1 2"]]]]}

    """

    private func item(_ number: String, eur: Double) -> ScanItem {
        let card = CardPrinting(json: [
            "id": .string("id\(number)"), "oracleId": .string("o\(number)"), "name": .string("Karta \(number)"),
            "set": .string("aaa"), "collectorNumber": .string(number), "lang": .string("en"),
            "prices": .object(["eur": .number(eur), "usd": .number(eur)])
        ])
        return ScanItem(id: number, card: card, destination: .collection, scannedAt: "t")
    }

    private func booster(_ items: [ScanItem], source: BoosterDataSource? = nil) throws -> BoosterOpeningModel {
        let pack = try XCTUnwrap(BoosterPackIndex(data: Data(packs.utf8))?.pack(set: "AAA", booster: "play"))
        let prices = BoosterPrices([item("1", eur: 1).card, item("2", eur: 9).card])
        return BoosterOpeningModel(
            scan: ScanController(
                store: MemoryScanBatchStore(), batch: ScanBatch(target: .always(.collection), items: items, startedAt: "t")
            ),
            odds: BoosterOddsModel(index: BoosterOddsIndex(data: Data(odds.utf8))),
            source: source ?? BoosterDataSource(pack: { _ in pack }, prices: { _, _ in prices })
        )
    }

    func testRecognisesBoosterAndCompares() async throws {
        let model = try booster([item("2", eur: 9)])
        XCTAssertEqual(model.kind?.id, "AAA/play")
        await model.prepareComparison()
        XCTAssertEqual(model.phase, .ready)
        XCTAssertEqual(model.size, 1)
        XCTAssertTrue(model.isComplete)
        let luck = try XCTUnwrap(model.luck(.eur))
        XCTAssertEqual(luck.average, 5, accuracy: 0.001)
        XCTAssertEqual(luck.better, 0.5, accuracy: 0.02)
        XCTAssertEqual(model.chanceText(item("2", eur: 9)), "1 z 10")
    }

    func testFoilFollowsChosenBoosterUntilUserChangesIt() throws {
        let model = try booster([item("2", eur: 9)])
        let collector = try XCTUnwrap(model.kinds.first { $0.booster == "collector" })
        let play = try XCTUnwrap(model.kinds.first { $0.booster == "play" })
        model.choose(collector)
        XCTAssertEqual(model.scan.batch.items[0].finish, .foil)
        model.choose(play)
        XCTAssertEqual(model.scan.batch.items[0].finish, .nonfoil)
        model.toggleFoil("2")
        model.choose(collector)
        model.choose(play)
        XCTAssertEqual(model.scan.batch.items[0].finish, .foil)
    }

    func testWithoutDataThereIsNoComparison() async throws {
        let model = try booster([item("1", eur: 1)], source: BoosterDataSource.none)
        await model.prepareComparison()
        XCTAssertEqual(model.phase, .unavailable)
        XCTAssertNil(model.luck(.eur))
        XCTAssertEqual(model.value(.eur), 1)
    }

    func testSaveWritesCollectionAndStartsNextBooster() throws {
        let model = try booster([item("1", eur: 1), item("2", eur: 9)])
        let app = AppModel(store: MemoryLibraryStore(), library: Library())
        XCTAssertEqual(model.save(into: app), 2)
        XCTAssertEqual(app.library.collection.count, 2)
        XCTAssertTrue(app.library.decks.isEmpty)
        XCTAssertTrue(model.scan.batch.items.isEmpty)
        XCTAssertNil(model.kind)
    }
}
