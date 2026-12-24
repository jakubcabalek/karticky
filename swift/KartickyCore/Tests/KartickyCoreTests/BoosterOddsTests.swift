import Foundation
import Testing
@testable import KartickyCore

// „Z jakých boosterů padá“: čtení souboru z `scripts/booster-odds/build.py` (rozbaleného) a texty šancí.
// Čísla jsou ze skutečného výpočtu pro LTR (Shadowspear jako Morgul-Knife v Collector boosteru).

private let sample = """
{"version":1,"sets":{"LTC":["Tales of Middle-earth Commander","2023-06-23"],"LTR":["The Lord of the Rings: Tales of Middle-earth","2023-06-23"],"THB":["Theros Beyond Death","2020-01-24"]}}
8b27326f-e7b8-4a4d-b589-df459246d19a\t[["LTR","collector",0.0123,[["LTC","353",0,0.009],["LTC","383",1,0.0033]]],["LTR","box-topper",0.0021,[["LTC","353",0,0.0021]]],["THB","draft",0.0476,[["THB","236",0,0.04],["THB","236",1,0.0076]]]]
aaaa\t[["LTR","draft",0.6,[]]]

"""

private func index() throws -> BoosterOddsIndex {
    try #require(BoosterOddsIndex(data: Data(sample.utf8)))
}

@Test func readsCardLinesLazily() throws {
    let index = try index()
    #expect(index.cardCount == 2)
    let chances = index.chances(oracleId: "8b27326f-e7b8-4a4d-b589-df459246d19a")
    #expect(chances.map(\.id) == ["LTR/collector", "LTR/box-topper", "THB/draft"])
    #expect(chances[0].setName == "The Lord of the Rings: Tales of Middle-earth")
    #expect(chances[0].versions == [
        BoosterVersionChance(set: "LTC", collectorNumber: "353", foil: false, chance: 0.009),
        BoosterVersionChance(set: "LTC", collectorNumber: "383", foil: true, chance: 0.0033),
    ])
    #expect(index.chances(oracleId: "neni").isEmpty)
    #expect(index.chances(oracleId: "aaaa").first?.chance == 0.6)
}

@Test func rejectsUnknownFormat() {
    #expect(BoosterOddsIndex(data: Data("{\"version\":2}\n".utf8)) == nil)
    #expect(BoosterOddsIndex(data: Data("bez hlavičky".utf8)) == nil)
}

@Test func describesChancesInCzech() {
    #expect(BoosterOdds.oneIn(0.0123) == "1 z 81")
    #expect(BoosterOdds.oneIn(0.15) == "1 z 6,7")
    #expect(BoosterOdds.oneIn(0.0004) == "1 z 2\u{00A0}500")
    #expect(BoosterOdds.oneIn(0.6) == nil)
    #expect(BoosterOdds.percent(0.0123) == "1,2 %")
    #expect(BoosterOdds.percent(0.25) == "25 %")
    #expect(BoosterOdds.percent(0.0004) == "0,04 %")
    #expect(BoosterOdds.percent(1) == "100 %")
    #expect(BoosterOdds.describe(0.0123) == "1 z 81 (1,2 %)")
    #expect(BoosterOdds.describe(0.6) == "60 %")
}

@Test func packsForNinetyPercent() {
    #expect(BoosterOdds.packsNeeded(0.5) == 4)
    #expect(BoosterOdds.packsNeeded(1) == 1)
    #expect(BoosterOdds.packsNeeded(0) == nil)
    #expect(BoosterOdds.packsNeeded(0.0123) == 187)
}

@Test func boosterLabels() {
    #expect(BoosterOdds.label("play") == "Play booster")
    #expect(BoosterOdds.label("collector-special") == "Speciální collector booster")
    #expect(BoosterOdds.label("jumpstart-v2") == "Jumpstart booster (v2)")
    #expect(BoosterOdds.label("six") == "Six")
}

@Test func wishlistHighlightPrefersRecentSets() throws {
    let chances = try index().chances(oracleId: "8b27326f-e7b8-4a4d-b589-df459246d19a")
    #expect(BoosterOdds.highlight(chances, today: "2026-01-10")?.id == "LTR/collector")
    // Po třech letech od LTR už není nic „nového“: bere se nejnovější edice.
    #expect(BoosterOdds.highlight(chances, today: "2030-01-10")?.id == "LTR/collector")
    #expect(BoosterOdds.highlight(chances, today: "2022-01-10")?.id == "THB/draft")
    #expect(BoosterOdds.highlight([], today: "2026-01-10") == nil)
}

@Test func keyedLinesFindEveryKeyInAnyOrder() throws {
    let header = #"{"version":1,"sets":{}}"#
    let sorted = try #require(KeyedLinesFile(data: Data("\(header)\na\t1\nab\t2\nb\t3\nč\t4".utf8)))
    #expect(sorted.count == 4)
    #expect(["a", "ab", "b", "č"].map { sorted.value($0)?.numberValue } == [1, 2, 3, 4])
    #expect(["", "0", "aa", "abc", "z", "ž"].allSatisfy { sorted.value($0) == nil })

    // Neseřazený soubor, řádek bez tabulátoru, prázdný řádek a stejný klíč dvakrát (platí poslední).
    let mixed = try #require(KeyedLinesFile(data: Data("\(header)\nz\t1\nrozbitý\n\na\t2\nz\t3\nm\t4\n".utf8)))
    #expect(mixed.count == 4)
    #expect(["a", "m", "z", "rozbitý"].map { mixed.value($0)?.numberValue } == [2, 4, 3, nil])
    #expect(try #require(KeyedLinesFile(data: Data("\(header)\n".utf8))).value("a") == nil)
}
