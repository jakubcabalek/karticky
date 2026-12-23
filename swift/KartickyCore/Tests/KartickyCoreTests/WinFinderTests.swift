import Foundation
import Testing
@testable import KartickyCore

private func card(
    _ name: String, _ type: String = "Creature — Test", _ cost: String = "{1}", text: String? = nil,
    power: Int? = nil, toughness: Int? = nil, keywords: [String] = [], colors: [String] = []
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "keywords": .array(keywords.map(JSONValue.string)), "colors": .array(colors.map(JSONValue.string)),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string("\(power)") }
    if let toughness { json["toughness"] = .string("\(toughness)") }
    return CardPrinting(json: json)
}

private func creature(_ name: String, _ power: Int, _ toughness: Int, _ keywords: [String] = [], text: String? = nil) -> CardPrinting {
    card(name, text: text ?? (keywords.isEmpty ? nil : keywords.joined(separator: ", ")), power: power, toughness: toughness, keywords: keywords)
}

private let bolt = card("Lightning Bolt", "Instant", "{R}", text: "Lightning Bolt deals 3 damage to any target.", colors: ["R"])
private let unsummon = card("Unsummon", "Instant", "{U}", text: "Return target creature to its owner's hand.", colors: ["U"])
private let growth = card("Giant Growth", "Instant", "{G}", text: "Target creature gets +3/+3 until end of turn.", colors: ["G"])
private let pump4 = card("Brute Force", "Instant", "{1}{R}", text: "Target creature gets +4/+0 until end of turn.", colors: ["R"])

/// `mine` a `theirs`: bytosti; id jde od 1, soupeřovy od 101.
private func search(
    life: Int, _ mine: [CardPrinting], _ theirs: [CardPrinting] = [], hand: [CardPrinting] = [], mana: [String: Int] = [:],
    change: (inout WinBoard) -> Void = { _ in }
) -> WinSearchResult {
    let pieces = mine.enumerated().map { CombatBoard.Piece(id: $0.offset + 1, card: $0.element, controller: 0) }
        + theirs.enumerated().map { CombatBoard.Piece(id: $0.offset + 101, card: $0.element, controller: 1) }
    var board = WinBoard(
        table: CombatBoard(players: [.init(name: "Já", life: 20), .init(name: "Eva", life: life)], pieces: pieces),
        hand: hand.enumerated().map { .init(id: $0.offset, card: $0.element) }, mana: mana
    )
    change(&board)
    let finder = WinFinder(board: board)
    finder.timeLimit = nil
    return finder.search()
}

private func found(_ result: WinSearchResult) -> WinPlan? {
    if case .found(let plan) = result { plan } else { nil }
}

@Test func winPlainAttackIntoEmptyBoard() throws {
    let plan = try #require(found(search(life: 5, [creature("Drak", 5, 5)])))
    #expect(plan.steps.map(\.text) == ["Zaútoč: Drak."])
    #expect(plan.commonReply == [])
    #expect(plan.endsGame && plan.toCheck.isEmpty)
}

@Test func winNeedsToBeatEveryBlock() {
    // Obránce smí bytost prostě zablokovat, takže útok 5/5 do jedné bytosti výhra není.
    #expect(search(life: 5, [creature("Drak", 5, 5)], [creature("Medvěd", 2, 2)]) == .notFound(complete: true))
    // Tapnutá bytost neblokuje.
    let tapped = search(life: 5, [creature("Drak", 5, 5)], [creature("Medvěd", 2, 2)]) { $0.table.pieces[1].tapped = true }
    #expect(found(tapped) != nil)
}

@Test func winFromProposalPicture() throws {
    // Vrátit blokaře, zaútočit a po blocích zesílit draka: 6 + 2 + 5 + 4 = 17 ≥ 15.
    let mine = [creature("Trampler", 6, 6, ["Trample"]), creature("Drak", 5, 5, ["Flying"])]
    let plan = try #require(found(search(
        life: 15, mine, [creature("Blokař", 4, 4, ["Reach"])], hand: [pump4, unsummon], mana: ["R": 2, "U": 1]
    )))
    #expect(plan.steps.map(\.text) == ["Zahraj Unsummon, cíl Blokař.", "Zaútoč: Trampler a Drak."])
    #expect(plan.commonReply?.count == 1)
    #expect(plan.commonReply?.first?.text.hasPrefix("Zahraj Brute Force, cíl ") == true)
    // Bez many na Unsummon výhra není.
    #expect(found(search(life: 15, mine, [creature("Blokař", 4, 4, ["Reach"])], hand: [pump4, unsummon], mana: ["R": 2])) == nil)
}

@Test func winReplyDependsOnBlock() throws {
    // Dva útočníci 2/2 a jeden blokař: pumpa jde na toho, kdo prošel.
    let plan = try #require(found(search(
        life: 5, [creature("Levý", 2, 2), creature("Pravý", 2, 2)], [creature("Zeď", 0, 8)], hand: [growth], mana: ["G": 1]
    )))
    #expect(plan.replies.count == 3)
    #expect(plan.commonReply == nil)
    let wall = try #require(plan.blockers.first)
    let left = try #require(plan.attackers.first { $0.name == "Levý" })
    #expect(plan.reply(to: [.init(blocker: wall.id, attacker: left.id)])?.steps.map(\.text) == ["Zahraj Giant Growth, cíl Pravý."])
}

@Test func winWithBurnOnly() throws {
    let plan = try #require(found(search(life: 6, [], hand: [bolt, bolt], mana: ["R": 2])))
    #expect(plan.steps.map(\.text) == ["Zahraj Lightning Bolt, cíl Eva.", "Zahraj Lightning Bolt, cíl Eva."])
    #expect(plan.replies.isEmpty)
    #expect(search(life: 7, [], hand: [bolt, bolt], mana: ["R": 2]) == .notFound(complete: true))
    #expect(search(life: 6, [], hand: [bolt, bolt], mana: ["R": 1, "U": 3]) == .notFound(complete: true))
}

@Test func winBurnAfterCombat() throws {
    let lavaSpike = card("Lava Spike", "Sorcery", "{R}", text: "Lava Spike deals 3 damage to target player or planeswalker.", colors: ["R"])
    let plan = try #require(found(search(life: 5, [creature("Goblin", 2, 1)], hand: [lavaSpike], mana: ["R": 1])))
    // Sorcery nejde po blocích, jen po boji (nebo před ním).
    let texts = plan.steps.map(\.text) + (plan.commonReply ?? []).map(\.text)
    #expect(texts == ["Zaútoč: Goblin.", "Po boji zahraj Lava Spike, cíl Eva."])
}

@Test func winSorceryPumpIsNotPlayedAfterBlocks() {
    // Sorcery pumpa se musí zahrát před útokem a soupeř pak zablokuje zesílenou bytost.
    let sorcery = card("Zesílení", "Sorcery", "{G}", text: "Target creature gets +3/+3 until end of turn.", colors: ["G"])
    let two = [creature("Levý", 2, 2), creature("Pravý", 2, 2)]
    #expect(found(search(life: 5, two, [creature("Zeď", 0, 8)], hand: [sorcery], mana: ["G": 1])) == nil)
}

@Test func winHasteCreatureAndLand() throws {
    let raider = card("Nájezdník", "Creature — Goblin", "{1}{R}", text: "Haste", power: 3, toughness: 1, keywords: ["Haste"], colors: ["R"])
    let mountain = card("Mountain", "Basic Land — Mountain", "", text: "({T}: Add {R}.)")
    let plan = try #require(found(search(life: 5, [creature("Goblin", 2, 1)], hand: [raider, mountain], mana: ["R": 1])))
    #expect(plan.steps.map(\.text) == ["Zahraj zemi Mountain.", "Zahraj Nájezdník.", "Zaútoč: Goblin a Nájezdník."])
    let played = search(life: 5, [creature("Goblin", 2, 1)], hand: [raider, mountain], mana: ["R": 1]) { $0.landPlayed = true }
    #expect(found(played) == nil)
    // Bez haste nově zahraná bytost neútočí.
    #expect(found(search(life: 5, [creature("Goblin", 2, 1)], hand: [creature("Obr", 3, 3)], mana: ["R": 2])) == nil)
}

@Test func winStealsBlocker() throws {
    let treason = card(
        "Act of Treason", "Sorcery", "{2}{R}",
        text: "Gain control of target creature until end of turn. Untap that creature. It gains haste until end of turn.", colors: ["R"]
    )
    let plan = try #require(found(search(life: 6, [creature("Goblin", 2, 1)], [creature("Obr", 4, 4)], hand: [treason], mana: ["R": 3])))
    #expect(plan.steps.map(\.text) == ["Zahraj Act of Treason, cíl Obr.", "Zaútoč: Goblin a Obr."])
    #expect(plan.toCheck.isEmpty)
}

@Test func winRespectsHexproofAndIndestructible() {
    let murder = card("Murder", "Instant", "{B}", text: "Destroy target creature.", colors: ["B"])
    let mine = [creature("Drak", 5, 5)]
    #expect(found(search(life: 5, mine, [creature("Medvěd", 2, 2)], hand: [murder], mana: ["B": 1])) != nil)
    #expect(found(search(life: 5, mine, [creature("Medvěd", 2, 2, ["Hexproof"])], hand: [murder], mana: ["B": 1])) == nil)
    #expect(found(search(life: 5, mine, [creature("Medvěd", 2, 2, ["Indestructible"])], hand: [murder], mana: ["B": 1])) == nil)
}

@Test func winEquipMovesToEvasiveCreature() throws {
    let sword = card("Meč", "Artifact — Equipment", "{2}", text: "Equipped creature gets +3/+0.\nEquip {2}")
    let mine = [creature("Medvěd", 2, 2), creature("Pták", 1, 1, ["Flying"]), sword]
    let result = search(life: 4, mine, [creature("Zeď", 0, 8)], mana: ["C": 2]) { $0.table.pieces[2].attachedTo = 1 }
    let plan = try #require(found(result))
    #expect(plan.steps.first?.text == "Vybav Meč, cíl Pták.")
}

@Test func winMarksCardsReadOnlyApproximately() throws {
    let fling = card(
        "Odhad", "Instant", "{R}", text: "Odhad deals 3 damage to any target. If a creature died this turn, draw a card.", colors: ["R"]
    )
    let plan = try #require(found(search(life: 3, [], hand: [fling], mana: ["R": 1])))
    #expect(plan.toCheck.map(\.card) == ["Odhad"])
    // Když stačí jistá karta, použije se ona.
    let sure = try #require(found(search(life: 3, [], hand: [fling, bolt], mana: ["R": 1])))
    #expect(sure.toCheck.isEmpty)
}

@Test func winDrawingUnknownCardsIsHarmless() {
    let cantrip = card("Opt", "Instant", "{U}", text: "Scry 1.\nDraw a card.", colors: ["U"])
    let prowess = creature("Mnich", 1, 2, ["Prowess"])
    // Lízání z neznámé knihovny nikoho neporazí, ale prowess útok zesílí.
    #expect(found(search(life: 2, [prowess], hand: [cantrip], mana: ["U": 1])) != nil)
    #expect(found(search(life: 3, [prowess], hand: [cantrip], mana: ["U": 1])) == nil)
}

@Test func winAttackTriggerPicksTarget() throws {
    let archer = creature("Střelec", 2, 2, text: "Whenever Střelec attacks, it deals 1 damage to any target.")
    let plan = try #require(found(search(life: 3, [archer])))
    #expect(plan.steps.map(\.text) == ["Zaútoč: Střelec.", "Spustí se Střelec, cíl Eva."])
}

@Test func winThreePlayersKnocksOutOne() throws {
    let result = search(life: 4, [creature("Drak", 5, 5)]) { $0.table.players.append(.init(name: "Tom", life: 30)) }
    let plan = try #require(found(result))
    #expect(plan.defeated == [1])
    #expect(!plan.endsGame)
}

@Test func winManaFromCreatureIsNotSpentTwice() {
    let elf = card("Elf", "Creature — Elf", "{G}", text: "{T}: Add {G}.", power: 1, toughness: 1, colors: ["G"])
    // Elf buď zaútočí, nebo dá manu na pumpu, ne obojí.
    #expect(found(search(life: 6, [creature("Medvěd", 2, 2), elf], hand: [growth])) == nil)
    #expect(found(search(life: 5, [creature("Medvěd", 2, 2), elf], hand: [growth])) != nil)
}

@Test func winBigBoardStaysWithinLimit() {
    let mine = (1...6).map { creature("Útočník \($0)", $0, $0) }
    let theirs = (1...6).map { creature("Obránce \($0)", $0, $0) }
    let begin = Date()
    let result = search(life: 40, mine, theirs, hand: [bolt, growth, unsummon, pump4], mana: ["*": 5])
    #expect(found(result) == nil)
    print("WINFINDER velký stůl \(Date().timeIntervalSince(begin)) s, \(result)")
}

@Test func combatDrawTriggerDoesNotDeckAttacker() {
    let thief = creature("Zloděj", 2, 2, text: "Whenever Zloděj deals combat damage to a player, draw a card.")
    let calculator = CombatCalculator(board: CombatBoard(
        players: [.init(name: "Já", life: 20), .init(name: "Eva", life: 20)], pieces: [.init(id: 1, card: thief, controller: 0)]
    ))
    let outcome = calculator.resolve(attacks: [.init(piece: 1, defender: 1)], blocks: [])
    #expect(outcome.eliminated.isEmpty)
}

@Test func winKeepsCreaturesWithUnknownSize() throws {
    // Molimo nezná počet zemí, ale na stole leží a blokovat může.
    var json = creature("Molimo", 0, 0, text: "Molimo's power and toughness are each equal to the number of lands you control.").json
    json["power"] = .string("*")
    json["toughness"] = .string("*")
    let molimo = CardPrinting(json: json)
    #expect(found(search(life: 5, [creature("Drak", 5, 5)], [molimo])) == nil)
    let plan = try #require(found(search(life: 5, [creature("Drak", 5, 5, ["Flying"])], [molimo])))
    #expect(plan.toCheck.map(\.card).contains("Molimo"))
}

@Test func winWarnsAboutOpponentAbilities() throws {
    let healer = creature("Léčitel", 1, 1, text: "{T}: You gain 1 life.")
    let flyer = creature("Drak", 5, 5, ["Flying"])
    let plan = try #require(found(search(life: 5, [flyer], [healer])))
    #expect(plan.responses.map(\.card) == ["Léčitel"])
    let tapped = try #require(found(search(life: 5, [flyer], [healer]) { $0.table.pieces[1].tapped = true }))
    #expect(tapped.responses.isEmpty)
}

@Test func winNamesChosenMode() throws {
    let charm = card(
        "Volba", "Instant", "{R}", text: "Choose one —\n• Destroy target artifact.\n• Volba deals 3 damage to target player.", colors: ["R"]
    )
    let plan = try #require(found(search(life: 3, [], hand: [charm], mana: ["R": 1])))
    #expect(plan.steps.map(\.text) == ["Zahraj Volba, cíl Eva („Volba deals 3 damage to target player.“)."])
}

@Test func winSearchStopsWhenCancelled() {
    // Zastavené hledání skončí hned na prvním ověření limitu a přizná, že neprošlo všechno.
    let mine = (1...6).map { creature("Můj \($0)", $0, $0) }
    let theirs = (1...6).map { creature("Její \($0)", 1, $0 + 3) }
    let pieces = mine.enumerated().map { CombatBoard.Piece(id: $0.offset, card: $0.element, controller: 0) }
        + theirs.enumerated().map { CombatBoard.Piece(id: $0.offset + 101, card: $0.element, controller: 1) }
    let board = WinBoard(
        table: CombatBoard(players: [.init(name: "Já", life: 20), .init(name: "Eva", life: 14)], pieces: pieces),
        hand: [growth, pump4, bolt, unsummon].enumerated().map { .init(id: $0.offset, card: $0.element) },
        mana: ["G": 1, "R": 3, "U": 1, "C": 1]
    )
    let stop = WinStop()
    stop.set()
    #expect(WinFinder(board: board, stop: stop).search() == .notFound(complete: false))
}

@Test func winSampleBoardsOfScreen() throws {
    // Stejné situace jako ukázky obrazovky (`WinBoard.sampleDependingOnBlocks`): dva letci 5/5, jeden blokař s reachem.
    let plan = try #require(found(search(
        life: 9, [creature("Ember Drake", 5, 5, ["Flying"]), creature("Storm Drake", 5, 5, ["Flying"])],
        [creature("Canopy Sentinel", 4, 4, ["Reach"])], hand: [pump4], mana: ["R": 2]
    )))
    #expect(plan.commonReply == nil)
}
