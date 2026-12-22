import Foundation
import Testing
@testable import KartickyCore

// Chyby nalezené srovnáním s Forge (docs/forge-srovnani.md).

private func card(
    _ name: String, _ type: String, _ cost: String = "", text: String? = nil, power: String? = nil, toughness: String? = nil
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array([]), "keywords": .array([]),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int = 1) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let forest = card("Forest", "Basic Land — Forest", text: "({T}: Add {G}.)")
private let bear = card("Grizzly Bears", "Creature — Bear", "{1}{G}", power: "2", toughness: "2")
private let general = card("Big Boss", "Legendary Creature — Giant", "{3}{G}", power: "7", toughness: "7")
private let bearDeck = Deck(
    id: "D", name: "D", format: "commander", commander: [entry(general)], main: [entry(forest, 40), entry(bear, 59)],
    createdAt: "", updatedAt: ""
)

private func table() -> EngineGame {
    let game = EngineGame(decks: Array(repeating: EngineDeck(bearDeck), count: 4), seed: 1, planning: false)
    game.players[0].hand = []
    game.battlefield.removeAll()
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ printing: CardPrinting, seat: Int = 0) -> Permanent {
    game.cards.append(EngineCard(printing))
    let id = game.enter(game.cards.count - 1, controller: seat)
    let index = game.index(of: id)!
    game.battlefield[index].sick = false
    return game.battlefield[index]
}

private func creature(_ name: String, _ cost: String, _ text: String = "", _ power: Int = 2, _ toughness: Int = 2, type: String = "Creature — Bear") -> CardPrinting {
    card(name, type, cost, text: text, power: "\(power)", toughness: "\(toughness)")
}

@Test func embercleaveIsCheaperOnlyForAttackers() {
    let game = table()
    let cleave = EngineCard(card("Cleave", "Legendary Artifact — Equipment", "{4}{R}{R}", text: "Flash\nThis spell costs {1} less to cast for each attacking creature you control.\nEquip {3}"))
    #expect(cleave.selfReduction == .counted(.attackingCreatures))
    #expect(cleave.cost.generic == 4)
    let first = put(game, creature("A", "{1}{G}"))
    let second = put(game, creature("B", "{1}{G}"))
    #expect(game.selfReduction(0, cleave) == 0)
    for id in [first.id, second.id] { game.battlefield[game.index(of: id)!].attacking = 1 }
    #expect(game.selfReduction(0, cleave) == 2)
}

@Test func steamKinStopsGrowingAtThreeCounters() {
    let kin = EngineCard(creature("Kin", "{1}{R}", "Whenever you cast a red spell, if this creature has fewer than three +1/+1 counters on it, put a +1/+1 counter on this creature.", 1, 1))
    #expect(kin.castCounterCap == 3)
    #expect(kin.triggers[.cast] == [.counters(.fixed(1), .own)])
}

@Test func temporaryElementalTokensHaveHasteAndDie() {
    let game = table()
    let effects = parseEffects("create two 1/1 red elemental creature tokens. they gain haste. sacrifice them at the beginning of the next end step.")
    #expect(effects == [.tokens(.fixed(2), power: 1, toughness: 1, keywords: .haste, subtype: "elemental"), .sacrificeNewTokensAtEnd])
    game.apply(effects, controller: 0, source: nil, x: 0)
    #expect(game.battlefield.filter { $0.isToken && $0.keywords.contains(.haste) }.count == 2)
    game.endTurn()
    #expect(!game.battlefield.contains { $0.isToken })
}

@Test func innkeeperDrawsOnlyForAdventures() {
    let keeper = EngineCard(creature("Keeper", "{G}", "Whenever you cast a creature spell that has an Adventure, draw a card. (It doesn't need to have gone on the adventure first.)", 1, 1))
    #expect(keeper.castAdventure)
    var adventurer = EngineCard(creature("Adventurer", "{1}{G}"))
    #expect(!keeper.castTriggers(on: adventurer))
    adventurer.layout = "adventure"
    #expect(keeper.castTriggers(on: adventurer))
}

@Test func lovestruckNeedsOneOneCreatureToAttack() {
    let game = table()
    let beast = put(game, creature("Beast", "{2}{G}", "This creature can't attack unless you control a 1/1 creature.", 5, 5))
    #expect(game.cards[beast.card].attackUnless != nil)
    game.refreshStatics()
    #expect(game.battlefield[game.index(of: beast.id)!].attackLocked)
    put(game, creature("Human", "{W}", "", 1, 1))
    game.refreshStatics()
    #expect(!game.battlefield[game.index(of: beast.id)!].attackLocked)
}
