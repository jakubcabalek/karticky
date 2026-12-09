import Foundation
import Testing
@testable import KartickyCore

// Draft simulátor (Draft.swift). TypeScript ho nemá, proto vlastní testy místo fixture.

/// Opakovatelná náhoda (SplitMix64), ať testy dávají pokaždé stejný draft.
private struct DraftRandom: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

private func card(
    _ name: String, rarity: String = "common", colors: [String] = [], cost: String = "", type: String = "Creature — Bear",
    text: String = ""
) -> CardPrinting {
    CardPrinting(json: [
        "id": .string("id-\(name)"), "oracleId": .string("o-\(name)"), "name": .string(name), "set": .string("tst"),
        "rarity": .string(rarity), "colors": .array(colors.map(JSONValue.string)), "manaCost": .string(cost),
        "typeLine": .string(type), "oracleText": .string(text)
    ])
}

/// Edice: 60 obyčejných, 30 neobvyklých, 15 vzácných, 5 mýtických ve všech barvách + základní země.
private func testPool() -> DraftPool {
    var cards: [CardPrinting] = []
    let groups: [(String, Int)] = [("common", 60), ("uncommon", 30), ("rare", 15), ("mythic", 5)]
    for (rarity, count) in groups {
        for index in 0..<count {
            let color = manaOrder[index % 5]
            let type = index % 3 == 2 ? "Instant" : "Creature — Bear"
            cards.append(card("\(rarity)-\(index)", rarity: rarity, colors: [color], cost: "{1}{\(color)}", type: type))
        }
    }
    cards.append(card("Wastes Gate", rarity: "common", type: "Land"))
    for (color, name) in basicLandNames { cards.append(card(name, colors: [], type: "Basic Land — \(name)")) }
    return DraftPool(code: "tst", name: "Test", cards: cards)
}

@Test func poolSortsCardsByRarityAndKeepsBasicsAside() {
    let pool = testPool()
    #expect(pool.commons.count == 61)
    #expect(pool.uncommons.count == 30)
    #expect(pool.rares.count == 15)
    #expect(pool.mythics.count == 5)
    #expect(pool.basics.count == 5)
    #expect(pool.basics["U"]?.name == "Island")
    #expect(pool.canDraft)
    #expect(!DraftPool(code: "x", name: "X", cards: [card("a")]).canDraft)
}

@Test func boosterHasRareThreeUncommonsTenCommonsWithoutRepeats() {
    let pool = testPool()
    var generator = DraftRandom(1)
    var mythics = 0
    for _ in 0..<400 {
        let pack = openBooster(pool, using: &generator)
        #expect(pack.count == 14)
        #expect(["rare", "mythic"].contains(pack[0].rarity))
        #expect(pack.filter { $0.rarity == "uncommon" }.count == 3)
        #expect(pack.filter { $0.rarity == "common" }.count == 10)
        #expect(Set(pack.map(\.id)).count == 14)
        #expect(!pack.contains { $0.typeLine.hasPrefix("Basic") })
        if pack[0].rarity == "mythic" { mythics += 1 }
    }
    // Každý osmý booster má mýtickou (400 / 8 = 50).
    #expect((25...80).contains(mythics))
}

@Test func scoreFavoursRarityRemovalAndCreatures() {
    let pool = testPool()
    let plain = card("x", type: "Sorcery")
    let removal = card("y", type: "Instant", text: "Destroy target creature.")
    let bear = card("z")
    #expect(pool.score(removal) > pool.score(plain))
    #expect(pool.score(bear) > pool.score(plain))
    #expect(pool.score(card("r", rarity: "rare", type: "Sorcery")) > pool.score(plain))
}

@Test func botStaysInItsColorsAfterAFewPicks() {
    let pool = testPool()
    let red = (0..<6).map { card("red\($0)", colors: ["R"], cost: "{R}") }
    let pack = [card("blue", rarity: "uncommon", colors: ["U"], cost: "{U}"), card("redbear", colors: ["R"], cost: "{R}")]
    #expect(leaningColors(red, pool: pool) == ["R"])
    #expect(botPick(pack, picked: red, pool: pool) == 1)
    // Na začátku draftu bere silnější kartu bez ohledu na barvy.
    #expect(botPick(pack, picked: [], pool: pool) == 0)
}

@Test func fullDraftGivesEveryoneFortyTwoCards() {
    var generator = DraftRandom(7)
    var draft = Draft(pool: testPool(), using: &generator)
    #expect(draft.packSize == 14)
    #expect(draft.currentPack.count == 14)
    #expect(draft.passesLeft)
    #expect(!draft.take(-1, using: &generator))
    var picks = 0
    while !draft.isFinished {
        if draft.round == 1 { #expect(!draft.passesLeft) }
        let first = draft.currentPack[0].id
        #expect(draft.take(first, using: &generator))
        picks += 1
    }
    #expect(picks == 42)
    #expect(draft.picks.allSatisfy { $0.count == 42 })
    let all = draft.picks.flatMap { $0 }.map(\.id)
    #expect(Set(all).count == 8 * 42)
    #expect(draft.currentPack.isEmpty)
    #expect(draft.botColors.count == 7)
}

@Test func packsTravelAroundTheTable() {
    var generator = DraftRandom(3)
    var draft = Draft(pool: testPool(), using: &generator)
    // Balíček hráče na místě 7 přijde doleva ke mně (místo 0) bez jedné karty.
    let fromRight = Set(draft.packs[7].map(\.id))
    draft.take(draft.currentPack[0].id, using: &generator)
    #expect(Set(draft.currentPack.map(\.id)).isSubset(of: fromRight))
    #expect(draft.currentPack.count == 13)
}

@Test func landSplitFollowsManaSymbols() {
    let cards = [card("a", cost: "{W}{W}"), card("b", cost: "{1}{W}"), card("c", cost: "{U}"), card("d", cost: "{W/U}")]
    let split = basicLandSplit(cards, total: 17)
    #expect(split.values.reduce(0, +) == 17)
    #expect((split["W"] ?? 0) > (split["U"] ?? 0))
    #expect((split["U"] ?? 0) >= 3)
    #expect(basicLandSplit([card("e", cost: "{3}")], total: 17).isEmpty)
    #expect(colorPips(cards) == ["W": 4, "U": 2])
}

@Test func suggestedDeckHasFortyCardsInTwoColors() {
    var generator = DraftRandom(11)
    var draft = Draft(pool: testPool(), using: &generator)
    // Hráč draftuje jako bot (drží se dvou barev).
    while !draft.isFinished {
        let pack = draft.currentPack
        let choice = botPick(pack.map(\.card), picked: draft.myPicks.map(\.card), pool: draft.pool)
        draft.take(pack[choice].id, using: &generator)
    }
    let deck = suggestDeck(draft.myPicks, pool: draft.pool)
    let main = draft.myPicks.filter { deck.main.contains($0.id) }
    #expect(main.count + deck.landCount == 40)
    #expect(deck.landCount + main.filter { $0.card.typeLine.contains("Land") }.count == 17)
    #expect(Set(main.flatMap(\.card.colors)).count <= 2)
}

@Test func setListKeepsDraftableReleasedSets() {
    let raw = JSONValue.object(["data": .array([
        .object(["code": .string("new"), "name": .string("Nová"), "set_type": .string("expansion"),
                 "released_at": .string("2026-11-14"), "card_count": .number(280)]),
        .object(["code": .string("fut"), "name": .string("Budoucí"), "set_type": .string("expansion"),
                 "released_at": .string("2027-02-01"), "card_count": .number(280)]),
        .object(["code": .string("cmd"), "name": .string("Commander"), "set_type": .string("commander"),
                 "released_at": .string("2026-11-14"), "card_count": .number(300)]),
        .object(["code": .string("dig"), "name": .string("Alchemy"), "set_type": .string("expansion"), "digital": .bool(true),
                 "released_at": .string("2026-10-01"), "card_count": .number(200)]),
        .object(["code": .string("old"), "name": .string("Stará"), "set_type": .string("core"),
                 "released_at": .string("2024-08-02"), "card_count": .number(271)])
    ])])
    #expect(draftableSets(raw, today: "2026-12-09").map(\.code) == ["new", "old"])
}
