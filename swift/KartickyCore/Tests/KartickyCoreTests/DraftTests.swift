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
    for (_, name) in basicLandNames { cards.append(card(name, colors: [], type: "Basic Land — \(name)")) }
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

@Test func draftLogsEveryPickWithAdvice() {
    var generator = DraftRandom(5)
    var draft = Draft(pool: testPool(), using: &generator)
    var followed = 0
    while !draft.isFinished {
        let advice = draft.suggestedPick
        #expect(advice != nil)
        // Polovinu výběrů podle rady, polovinu poslední kartu v balíčku.
        let card = draft.log.count.isMultiple(of: 2) ? advice?.id ?? -1 : draft.currentPack[draft.currentPack.count - 1].id
        if card == advice?.id { followed += 1 }
        draft.take(card, using: &generator)
    }
    #expect(draft.log.count == 42)
    #expect(draft.log.filter(\.followedAdvice).count == followed)
    #expect(draft.suggestedPick == nil)
    #expect(draft.adviceAgreement > 0.4)
    #expect(draft.missedPicks(limit: 3).count <= 3)
    #expect(draft.missedPicks().allSatisfy { !$0.followedAdvice })
    #expect(draft.rivalPowers.count == 7)
}

@Test func botsGetDifferentFavouriteColors() {
    var generator = DraftRandom(9)
    let draft = Draft(pool: testPool(), using: &generator)
    #expect(draft.tables[0].bias.isEmpty)
    #expect(draft.tables.dropFirst().allSatisfy { $0.bias.count == 1 })
}

@Test func botFillsTwoDropsAndCreaturesLate() {
    let pool = testPool()
    // 16 červených drahých kouzel: bot potřebuje bytosti a levné karty.
    let picked = (0..<16).map { card("spell\($0)", colors: ["R"], cost: "{4}{R}", type: "Sorcery") }
    var bear = card("bear", colors: ["R"], cost: "{1}{R}")
    bear.json["cmc"] = .number(2)
    let pack = [card("burn", colors: ["R"], cost: "{4}{R}", type: "Sorcery"), bear]
    #expect(botPick(pack, picked: picked, pool: pool) == 1)
}

@Test func gradeRewardsGoodDecksAndExplainsBadOnes() {
    let pool = testPool()
    func spell(_ name: String, cmc: Double, creature: Bool = true, text: String = "", rarity: String = "uncommon") -> CardPrinting {
        var printing = card(name, rarity: rarity, colors: ["W"], cost: "{W}", type: creature ? "Creature — Knight" : "Instant", text: text)
        printing.json["cmc"] = .number(cmc)
        return printing
    }
    let good = (0..<23).map { index in
        spell("g\(index)", cmc: Double(2 + index % 4), creature: index < 16, text: index >= 18 ? "Destroy target creature." : "", rarity: "rare")
    }
    let great = gradeDeck(good, landCount: 17, pool: pool, rivals: [10, 20, 30])
    #expect(great.cardCount == 40)
    #expect(great.lands == 17)
    #expect(great.creatures == 16)
    #expect(great.removal == 5)
    #expect(great.tips.isEmpty)
    #expect(!great.strengths.isEmpty)
    #expect(great.rank == 1)
    #expect(great.curve.reduce(0, +) == 23)
    #expect(great.bestCards.count == 3)

    let bad = (0..<10).map { spell("b\($0)", cmc: 7, creature: false, rarity: "common") }
    let poor = gradeDeck(bad, landCount: 12, pool: pool, rivals: [90])
    #expect(poor.grade > great.grade)
    #expect(poor.rank == 2)
    #expect(poor.tips.count >= 4)
    #expect(poor.tips.contains { $0.contains("40") })
    #expect(schoolGrade(80) == 1)
    #expect(schoolGrade(10) == 5)
    #expect(great.gradeName == ["výborně", "chvalitebně", "dobře", "dostatečně", "nedostatečně"][great.grade - 1])
}

@Test func draftSurvivesSaveAndLoadMidway() throws {
    var generator = DraftRandom(21)
    var draft = Draft(pool: testPool(), using: &generator)
    for _ in 0..<17 { draft.take(draft.currentPack[0].id, using: &generator) }
    let data = try JSONEncoder().encode(draft)
    var loaded = try JSONDecoder().decode(Draft.self, from: data)
    #expect(loaded.round == 1)
    #expect(loaded.pick == 3)
    #expect(loaded.currentPack.map(\.id) == draft.currentPack.map(\.id))
    #expect(loaded.myPicks.map(\.id) == draft.myPicks.map(\.id))
    #expect(loaded.log == draft.log)
    #expect(loaded.tables == draft.tables)
    #expect(loaded.pool.commons.count == draft.pool.commons.count)
    #expect(loaded.pool.score(loaded.pool.rares[0]) == draft.pool.score(draft.pool.rares[0]))
    // Pokračuje se bez opakování id karet.
    while !loaded.isFinished { loaded.take(loaded.currentPack[0].id, using: &generator) }
    #expect(Set(loaded.picks.flatMap { $0 }.map(\.id)).count == 8 * 42)
    let deck = DraftDeck(main: [1, 2], lands: ["W": 17])
    #expect(try JSONDecoder().decode(DraftDeck.self, from: JSONEncoder().encode(deck)) == deck)
}
