import Foundation
import Testing
@testable import KartickyCore

// Ochrana před barvou do konce tahu (Brave the Elements, otázka z tréninku pilota e04184a0).

private func printing(_ name: String, _ type: String, _ cost: String = "", text: String? = nil, power: String? = nil, toughness: String? = nil) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private let braveText = "Choose a color. White creatures you control gain protection from the chosen color until end of turn."
private let brave = printing("Brave the Elements", "Instant", "{W}", text: braveText)
private let plains = printing("Plains", "Basic Land — Plains", text: "({T}: Add {W}.)")
private let swamp = printing("Swamp", "Basic Land — Swamp", text: "({T}: Add {B}.)")
private let murder = printing("Murder", "Instant", "{1}{B}{B}", text: "Destroy target creature.")

private func creature(_ name: String, _ cost: String, _ size: Int) -> CardPrinting {
    printing(name, "Creature — Test", cost, power: String(size), toughness: String(size))
}

/// Dva hráči, prázdný stůl a prázdné ruce.
private func duel() throws -> EngineGame {
    let deck = try #require(OpponentDecks.all.first).deck
    let game = EngineGame(decks: [EngineDeck(deck), EngineDeck(deck)], seed: 1)
    game.battlefield.removeAll()
    game.stack.removeAll()
    for seat in game.players.indices { game.players[seat].hand.removeAll() }
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ card: CardPrinting, seat: Int) -> Int {
    game.cards.append(EngineCard(card))
    let id = game.enter(game.cards.count - 1, controller: seat)
    if let index = game.index(of: id) {
        game.battlefield[index].sick = false
        game.battlefield[index].tapped = false
    }
    return id
}

private func toHand(_ game: EngineGame, _ card: CardPrinting, seat: Int) -> Int {
    game.cards.append(EngineCard(card))
    game.players[seat].hand.append(game.cards.count - 1)
    return game.cards.count - 1
}

@Test func braveTheElementsIsRead() {
    let card = EngineCard(brave)
    #expect(card.modes == [[.protectionFromColor(ManaBit.white)]])
    #expect(card.support == .full)
    // Bez barvy v textu chrání všechny tvoje bytosti.
    #expect(protectionEffects("choose a color. creatures you control gain protection from the chosen color until end of turn.") == [.protectionFromColor(0)])
    #expect(protectionEffects("choose a color. target creature gains protection from the chosen color until end of turn.") == nil)
}

@Test func protectionStopsBlockersTargetingAndDamageOfThatColor() throws {
    let game = try duel()
    let knight = put(game, creature("Knight", "{1}{W}", 3), seat: 0)
    let shade = put(game, creature("Shade", "{1}{B}", 2), seat: 1)
    let elf = put(game, creature("Elf", "{1}{G}", 2), seat: 1)
    let index = try #require(game.index(of: knight))
    game.battlefield[index].protection = ManaBit.black
    let attacker = game.battlefield[index]
    #expect(!game.canBlock(try #require(game.battlefield.first { $0.id == shade }), attacker))
    #expect(game.canBlock(try #require(game.battlefield.first { $0.id == elf }), attacker))

    // Černé zranění se předejde, zelené ne.
    game.resolvingColors = ManaBit.black
    #expect(!game.targetable(game.battlefield[index], by: 1))
    game.dealDamage(knight, 2)
    #expect(game.battlefield[index].damage == 0)
    game.resolvingColors = ManaBit.green
    #expect(game.targetable(game.battlefield[index], by: 1))
    game.dealDamage(knight, 2)
    #expect(game.battlefield[index].damage == 2)
    game.resolvingColors = 0
}

@Test func braveTheElementsAnswersRemovalWithItsColor() throws {
    let game = try duel()
    let knight = put(game, creature("Knight", "{2}{W}", 4), seat: 1)
    let bear = put(game, creature("Bear", "{1}{G}", 2), seat: 1)
    put(game, plains, seat: 1)
    toHand(game, brave, seat: 1)
    for _ in 0..<3 { put(game, swamp, seat: 0) }
    let spell = toHand(game, murder, seat: 0)

    #expect(game.cast(0, card: spell, handIndex: 0, commanderSlot: nil))
    // Murder mířil na Knighta; ten dostal ochranu před černou, takže zemřel medvěd.
    let survivor = try #require(game.battlefield.first { $0.id == knight })
    #expect(survivor.protection == ManaBit.black)
    #expect(game.index(of: bear) == nil)
    #expect(game.players[1].hand.isEmpty)
    #expect(game.players[1].graveyard.contains { game.cards[$0].name == "Brave the Elements" })
}

@Test func braveTheElementsBeforeBlocksPicksTheBlockersColor() throws {
    let game = try duel()
    let knight = put(game, creature("Knight", "{1}{W}", 3), seat: 0)
    put(game, plains, seat: 0)
    toHand(game, brave, seat: 0)
    let shade = put(game, creature("Shade", "{1}{B}", 2), seat: 1)
    put(game, creature("Ghoul", "{1}{B}", 2), seat: 1)
    put(game, creature("Elf", "{1}{G}", 1), seat: 1)
    let index = try #require(game.index(of: knight))
    game.battlefield[index].attacking = 1

    game.castProtectionBeforeBlocks(0)
    let attacker = try #require(game.battlefield.first { $0.id == knight })
    #expect(attacker.protection == ManaBit.black)
    #expect(!game.canBlock(try #require(game.battlefield.first { $0.id == shade }), attacker))
    #expect(game.players[0].hand.isEmpty)
}

@Test func braveTheElementsWaitsWhenOnlyOneBlockerOfManyHasTheColor() throws {
    let game = try duel()
    let knight = put(game, creature("Knight", "{1}{W}", 3), seat: 0)
    put(game, plains, seat: 0)
    toHand(game, brave, seat: 0)
    put(game, creature("Shade", "{1}{B}", 2), seat: 1)
    put(game, creature("Elf", "{1}{G}", 2), seat: 1)
    put(game, creature("Goblin", "{1}{R}", 2), seat: 1)
    let index = try #require(game.index(of: knight))
    game.battlefield[index].attacking = 1

    game.castProtectionBeforeBlocks(0)
    #expect(game.players[0].hand.count == 1)
}
