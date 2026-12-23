import Foundation
import Testing
@testable import KartickyCore

// Otevírání boosteru: složení boosteru, ceny, srovnání s nanečisto otevřenými boostery a poznání druhu.

/// Edice AAA: „play“ = 2 commony (z 1, 2, 3) a rare slot (10 třikrát častější než mythic 11), v každém
/// čtvrtém boosteru navíc foil. „collector“ = jen foily.
private let packs = """
{"version":1,"sets":{"AAA":["Edice A","2026-01-01"]}}
AAA/collector\t{"v":[[1,[[0,2]]]],"s":[[1,2,[[1,"AAA","10 11"]]]]}
AAA/play\t{"v":[[3,[[0,2],[1,1]]],[1,[[0,2],[1,1],[2,1]]]],"s":[[0,3,[[1,"AAA","1 2 3"]]],[0,4,[[1,"AAA","11"],[3,"AAA","10"]]],[1,2,[[1,"AAA","1 11"]]]]}

"""

private func pack(_ booster: String = "play") throws -> BoosterPack {
    let index = try #require(BoosterPackIndex(data: Data(packs.utf8)))
    return try #require(index.pack(set: "aaa", booster: booster))
}

private func card(_ number: String, eur: Double?, foil: Double? = nil, lang: String = "en", rarity: String = "common") -> CardPrinting {
    var card = CardPrinting(json: [
        "id": .string("\(number)-\(lang)"), "oracleId": .string("o\(number)"), "name": .string("Karta \(number)"),
        "set": .string("aaa"), "collectorNumber": .string(number), "lang": .string(lang), "rarity": .string(rarity)
    ])
    card.prices = CardPrices(eur: eur, eurFoil: foil)
    return card
}

private let prices = BoosterPrices([
    card("1", eur: 0.1, foil: 0.5), card("2", eur: 0.1), card("3", eur: 0.1), card("10", eur: 1, foil: 3), card("11", eur: 20, foil: 50)
])

private func item(_ card: CardPrinting, _ finish: Finish = .nonfoil) -> ScanItem {
    ScanItem(id: card.id, card: card, finish: finish, destination: .collection, scannedAt: "t")
}

private func chances(_ oracleId: String) -> [BoosterChance] {
    func chance(_ booster: String, _ number: String, _ foil: Bool, _ value: Double) -> BoosterChance {
        BoosterChance(
            set: "AAA", setName: "Edice A", released: "2026-01-01", booster: booster, chance: value,
            versions: [BoosterVersionChance(set: "AAA", collectorNumber: number, foil: foil, chance: value)]
        )
    }
    switch oracleId {
    case "o1": return [chance("play", "1", false, 0.66)]
    case "o10": return [chance("play", "10", false, 0.75), chance("collector", "10", true, 1)]
    case "o11": return [chance("play", "11", false, 0.25), chance("collector", "11", true, 1)]
    default: return []
    }
}

@Test func readsPackContents() throws {
    let play = try pack()
    #expect(play.cardCount == 3)
    #expect(play.sheets.map(\.versions.count) == [3, 2, 2])
    #expect(Set(play.printings) == Set(["1", "2", "3", "10", "11"].map { .setNumber(set: "aaa", number: $0) }))
    #expect(BoosterPackIndex(data: Data(packs.utf8))?.pack(set: "AAA", booster: "neni") == nil)
}

@Test func averageMatchesHandCalculationAndSimulation() throws {
    let play = try pack()
    // 2 × 0,1 + (20 × 1/4 + 1 × 3/4) + 1/4 × (0,5 + 50) / 2
    let expected = 0.2 + 5.75 + 0.25 * 25.25
    #expect(abs(play.averageValue(prices, .eur) - expected) < 1e-9)
    #expect(abs(play.coverage(prices) - 1) < 1e-9)
    var random = SeededRandom(seed: 7)
    let simulated = play.simulate(40000, prices: prices, currency: .eur, using: &random)
    #expect(simulated == simulated.sorted())
    #expect(abs(simulated.reduce(0, +) / 40000 - expected) < 0.25)
    // Nejlevnější možný booster: dva různé commony a běžná rare, tři čtvrtiny ze tří čtvrtin.
    #expect(abs(simulated[0] - 1.2) < 1e-9)
    #expect(abs(Double(simulated.count { abs($0 - 1.2) < 1e-9 }) / 40000 - 9.0 / 16) < 0.02)
}

@Test func sheetDoesNotRepeatCardInOnePack() throws {
    var random = SeededRandom(seed: 1)
    // Collector: ze dvou foilů se berou dva, vždycky oba.
    let simulated = try pack("collector").simulate(200, prices: prices, currency: .eur, using: &random)
    #expect(simulated.allSatisfy { $0 == 53 })
}

@Test func missingPricesLowerCoverage() throws {
    let partial = BoosterPrices([card("1", eur: 0.1), card("2", eur: 0.1), card("3", eur: nil)])
    // Známé jsou jen commony (2 karty) a půlka foil listu; v boosteru je průměrně 3,25 karty.
    #expect(abs(try pack().coverage(partial) - 2.125 / 3.25) < 1e-9)
}

@Test func luckCountsOnlyWorsePacks() throws {
    let simulated = [1.0, 1, 1, 2, 5, 5, 8, 9, 10, 40]
    #expect(BoosterLuck(value: 5, simulated: simulated, average: 8)?.percent == 40)
    #expect(BoosterLuck(value: 0.5, simulated: simulated, average: 8)?.percent == 0)
    #expect(BoosterLuck(value: 100, simulated: simulated, average: 8)?.percent == 99)
    #expect(BoosterLuck(value: 1, simulated: [], average: 8) == nil)
}

@Test func recognisesBoosterFromCards() {
    let play = BoosterOpening.candidates([item(card("1", eur: 0.1)), item(card("10", eur: 1))], chances: chances)
    #expect(play.map(\.id) == ["AAA/play", "AAA/collector"])
    let collector = BoosterOpening.candidates([item(card("10", eur: 1), .foil), item(card("11", eur: 1), .foil)], chances: chances)
    #expect(collector.first?.id == "AAA/collector")
    // Stejná karta z jiné edice booster neurčí.
    var other = card("1", eur: 0.1)
    other.json["set"] = .string("bbb")
    #expect(BoosterOpening.candidates([item(other)], chances: chances).isEmpty)
}

@Test func chanceAndFinishOfVersion() {
    let collector = BoosterKind(set: "AAA", setName: "Edice A", booster: "collector")
    let play = BoosterKind(set: "AAA", setName: "Edice A", booster: "play")
    let mythic = card("11", eur: 20)
    #expect(BoosterOpening.chance(of: item(mythic), in: play, chances: chances("o11")) == 0.25)
    #expect(BoosterOpening.chance(of: item(mythic), in: collector, chances: chances("o11")) == nil)
    #expect(BoosterOpening.onlyFinish(of: mythic, in: collector, chances: chances("o11")) == .foil)
    #expect(BoosterOpening.onlyFinish(of: mythic, in: play, chances: chances("o11")) == .nonfoil)
    #expect(BoosterOpening.onlyFinish(of: card("1", eur: 1), in: collector, chances: chances("o1")) == nil)
}

@Test func foreignPrintingUsesEnglishPrice() {
    let german = item(card("11", eur: nil, lang: "de"))
    #expect(BoosterOpening.price(german, .eur, prices: prices) == 20)
    #expect(BoosterOpening.price(german, .eur, prices: nil) == nil)
    #expect(BoosterOpening.value([german, item(card("10", eur: 1.5))], .eur, prices: prices) == 21.5)
}

@Test func revealScalesWithBooster() {
    #expect(BoosterOpening.reveal(price: 0.1, rarity: "common", average: 3) == .plain)
    #expect(BoosterOpening.reveal(price: 0.4, rarity: "mythic", average: 3) == .nice)
    #expect(BoosterOpening.reveal(price: 7, rarity: "rare", average: 3) == .hit)
    // V Collector boosteru za 25 € je sedm eur běžná karta.
    #expect(BoosterOpening.reveal(price: 7, rarity: "rare", average: 25) == .nice)
    #expect(BoosterOpening.reveal(price: nil, rarity: "rare", average: nil) == .plain)
}
