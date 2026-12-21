import Testing
@testable import KartickyCore

private func card(
    _ name: String, _ type: String = "Creature — Test", _ cost: String = "{1}", text: String? = nil,
    power: String? = nil, toughness: String? = nil, keywords: [String] = []
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "keywords": .array(keywords.map(JSONValue.string)),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func creature(_ name: String, _ power: Int, _ toughness: Int, _ keywords: [String] = [], text: String? = nil) -> CardPrinting {
    card(name, text: text ?? (keywords.isEmpty ? nil : keywords.joined(separator: ", ")), power: "\(power)", toughness: "\(toughness)", keywords: keywords)
}

private func board(life: (Int, Int) = (20, 20), _ pieces: [CombatBoard.Piece]) -> CombatBoard {
    CombatBoard(players: [.init(name: "Já", life: life.0), .init(name: "Soupeř", life: life.1)], pieces: pieces)
}

@Test func combatFirstStrikeKillsBeforeDamageBack() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Knight", 2, 2, ["First strike"]), controller: 0),
        .init(id: 2, card: creature("Bear", 2, 2), controller: 1),
    ]))
    let result = calc.resolve(attacks: [.init(piece: 1, defender: 1)], blocks: [.init(blocker: 2, attacker: 1)])
    #expect(result.died == [2])
    #expect(result.life == [20, 20])
}

@Test func combatTrampleAndLifelinkThroughChumpBlock() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Wurm", 6, 6, ["Trample", "Lifelink"]), controller: 0),
        .init(id: 2, card: creature("Squire", 1, 2), controller: 1),
    ]))
    let result = calc.resolve(attacks: [.init(piece: 1, defender: 1)], blocks: [.init(blocker: 2, attacker: 1)])
    #expect(result.died == [2])
    #expect(result.life == [26, 16])
}

@Test func combatBoardStateCountersDamageAndPump() {
    // 2/2 s +1/+1 žetonem a +2/+0 do konce tahu je 5/3; blokuje ho 3/3, která už dostala 1 zranění.
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Bear", 2, 2), controller: 0, counters: 1, powerBonus: 2),
        .init(id: 2, card: creature("Ogre", 3, 3), controller: 1, damage: 1),
    ]))
    #expect(calc.stats(1)! == (5, 3))
    let result = calc.resolve(attacks: [.init(piece: 1, defender: 1)], blocks: [.init(blocker: 2, attacker: 1)])
    #expect(Set(result.died) == [1, 2])
}

@Test func combatGainedKeywordAndTappedBlocker() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Bear", 2, 2), controller: 0, keywords: ["flying"]),
        .init(id: 2, card: creature("Ogre", 3, 3), controller: 1),
        .init(id: 3, card: creature("Hawk", 1, 1, ["Flying"]), controller: 1, tapped: true),
    ]))
    #expect(!calc.canBlock(2, 1))
    #expect(!calc.canBlock(3, 1))
    #expect(calc.bestBlocks(against: [.init(piece: 1, defender: 1)]).first?.life[1] == 18)
}

@Test func combatAnthemAndAuraCount() {
    let anthem = card("Glorious Anthem", "Enchantment", "{1}{W}{W}", text: "Creatures you control get +1/+1.")
    let aura = card("Rancor", "Enchantment — Aura", "{G}",
                    text: "Enchant creature\nEnchanted creature gets +2/+0 and has trample.")
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Bear", 2, 2), controller: 0),
        .init(id: 2, card: anthem, controller: 0),
        .init(id: 3, card: aura, controller: 0, attachedTo: 1),
    ]))
    #expect(calc.stats(1)! == (5, 3))
}

@Test func combatSummoningSickCannotAttack() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Bear", 2, 2), controller: 0, summoningSick: true),
        .init(id: 2, card: creature("Goblin", 2, 2, ["Haste"]), controller: 0, summoningSick: true),
    ]))
    #expect(calc.possibleAttackers == [2])
}

@Test func combatDefenderTradesWithBiggerAttackerAndChumpsOnlyWhenLethal() {
    let pieces: [CombatBoard.Piece] = [
        .init(id: 1, card: creature("Giant", 5, 5), controller: 0),
        .init(id: 2, card: creature("Squire", 1, 1), controller: 1),
    ]
    // Při 20 životech se do 5/5 neobětuje 1/1.
    let calm = CombatCalculator(board: board(pieces)).bestBlocks(against: [.init(piece: 1, defender: 1)])
    #expect(calm.first?.blocks.isEmpty == true)
    // Při 5 životech by to byl konec: blokuje.
    let lethal = CombatCalculator(board: board(life: (20, 5), pieces)).bestBlocks(against: [.init(piece: 1, defender: 1)])
    #expect(lethal.first?.blocks == [.init(blocker: 2, attacker: 1)])
    #expect(lethal.first?.eliminated.isEmpty == true)
}

@Test func combatDoubleBlockKillsAttacker() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Giant", 4, 4), controller: 0),
        .init(id: 2, card: creature("Bear A", 2, 2), controller: 1),
        .init(id: 3, card: creature("Bear B", 2, 2), controller: 1),
    ]))
    let double = calc.resolve(attacks: [.init(piece: 1, defender: 1)],
                              blocks: [.init(blocker: 2, attacker: 1), .init(blocker: 3, attacker: 1)])
    #expect(double.died.contains(1))
    #expect(double.died.count == 3)
}

@Test func combatMenaceNeedsTwoBlockers() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Brute", 3, 3, ["Menace"]), controller: 0),
        .init(id: 2, card: creature("Wall", 0, 4), controller: 1),
    ]))
    let options = calc.blockOptions(for: [.init(piece: 1, defender: 1)], limit: 100)
    #expect(options?.count == 1)
    #expect(options?.first?.isEmpty == true)
}

@Test func combatBestAttackFindsLethalAndAvoidsBadAttack() {
    // Soupeř na 3 životech, dvě moje 3/3 proti jeho jedné 2/2: 2/2 zastaví jen jednu, druhá ho dorazí.
    let calc = CombatCalculator(board: board(life: (20, 3), [
        .init(id: 1, card: creature("Ape A", 3, 3), controller: 0),
        .init(id: 2, card: creature("Ape B", 3, 3), controller: 0),
        .init(id: 3, card: creature("Bear", 2, 2), controller: 1),
    ]))
    let best = calc.bestAttacks()
    #expect(best.first?.eliminated == [1])
    #expect(best.first?.attacks.count == 2)

    // Moje 1/1 proti jeho 4/4: útok by ji jen zabil.
    let bad = CombatCalculator(board: board([
        .init(id: 1, card: creature("Squire", 1, 1), controller: 0),
        .init(id: 2, card: creature("Giant", 4, 4), controller: 1),
    ]))
    #expect(bad.bestAttacks().first?.attacks.isEmpty == true)
}

@Test func combatDeathtouchBlockerKillsBigAttacker() {
    let calc = CombatCalculator(board: board([
        .init(id: 1, card: creature("Dragon", 6, 6), controller: 0),
        .init(id: 2, card: creature("Snake", 1, 1, ["Deathtouch"]), controller: 1),
    ]))
    let best = calc.bestBlocks(against: [.init(piece: 1, defender: 1)]).first
    #expect(best?.blocks == [.init(blocker: 2, attacker: 1)])
    #expect(Set(best?.died ?? []) == [1, 2])
}

@Test func combatCommanderDamageCounts() {
    let calc = CombatCalculator(board: board(life: (40, 40), [
        .init(id: 1, card: creature("Boss", 7, 7), controller: 0, commander: true),
    ]))
    let once = calc.resolve(attacks: [.init(piece: 1, defender: 1)], blocks: [])
    #expect(once.life[1] == 33)
    #expect(once.eliminated.isEmpty)
}

@Test func combatSearchOnBusyBoardStaysQuick() {
    // Šest útočníků proti šesti blokujícím: hledání musí zůstat v rozpočtu.
    var pieces: [CombatBoard.Piece] = []
    for index in 0..<6 {
        pieces.append(.init(id: index + 1, card: creature("Mine \(index)", 2 + index % 3, 2 + index % 2), controller: 0))
        pieces.append(.init(id: index + 11, card: creature("Theirs \(index)", 1 + index % 4, 3), controller: 1))
    }
    let calc = CombatCalculator(board: board(pieces))
    let start = ContinuousClock.now
    let best = calc.bestAttacks()
    #expect(!best.isEmpty)
    #expect(ContinuousClock.now - start < .seconds(5))
    print("bestAttacks 6×6:", ContinuousClock.now - start)
}
