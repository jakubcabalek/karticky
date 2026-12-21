import Foundation
import Testing
@testable import KartickyCore

// Nahrazovací a předcházecí efekty (CR 614–616).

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

/// Hra čtyř medvědích balíčků bez plánování; hráč 0 má prázdnou ruku a test mu staví stůl i knihovnu ručně.
private func table() -> EngineGame {
    let game = EngineGame(decks: Array(repeating: EngineDeck(bearDeck), count: 4), seed: 1, planning: false)
    game.players[0].hand = []
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ card: CardPrinting, seat: Int = 0) -> Int {
    let id = game.enter(add(game, card), controller: seat)
    if let index = game.index(of: id) { game.battlefield[index].sick = false }
    return id
}

private func add(_ game: EngineGame, _ card: CardPrinting) -> Int {
    game.cards.append(EngineCard(card))
    return game.cards.count - 1
}

private func model(_ type: String, _ cost: String = "", _ text: String, power: String? = nil, toughness: String? = nil) -> EngineCard {
    EngineCard(card("Test Card", type, cost, text: text, power: power, toughness: toughness))
}


private func source(_ game: EngineGame, _ id: Int, combat: Bool = false) -> DamageFrom {
    let permanent = game.battlefield.first { $0.id == id }!
    return DamageFrom(controller: permanent.controller, permanent: permanent, colors: game.colorsOf(permanent), combat: combat)
}

@Test func damageReplacementsAreRead() {
    let dictate = model("Enchantment", "{3}{R}{R}", "If a source would deal damage to a permanent or player, it deals double that damage to that permanent or player instead.")
    #expect(dictate.damageReplacements == [DamageReplacement(change: .double)])
    let torbran = model("Legendary Creature — Dwarf Noble", "{1}{R}{R}{R}", "If a red source you control would deal damage to an opponent or a permanent an opponent controls, it deals that much damage plus 2 instead.", power: "2", toughness: "4")
    #expect(torbran.damageReplacements == [DamageReplacement(source: .yours, sourceColors: ManaBit.red, target: .opponents, change: .plus(2))])
    let violence = model("Enchantment", "{2}{R}{R}", "If a creature you control would deal damage to a permanent or player, it deals double that damage instead.")
    #expect(violence.damageReplacements.first?.source == .yourCreatures)
    let herb = model("Artifact", "{1}", "If a source an opponent controls would deal damage to you, prevent 1 of that damage.")
    #expect(herb.damageReplacements == [DamageReplacement(source: .opponents, target: .you, change: .reduce(1))])
    let gisela = model("Legendary Creature — Angel", "{4}{R}{W}{W}", "Flying, first strike\nIf a source would deal damage to you or a permanent you control, prevent half that damage, rounded up.", power: "5", toughness: "5")
    #expect(gisela.damageReplacements == [DamageReplacement(target: .youAndYours, change: .halve)])
    let fogBank = model("Creature — Wall", "{1}{U}", "Defender, flying\nPrevent all combat damage that would be dealt to and dealt by this creature.", power: "0", toughness: "2")
    #expect(fogBank.damageReplacements.count == 2 && fogBank.unread.isEmpty)
    let drogskol = model("Creature — Spirit Soldier", "{3}{W}{W}", "Prevent all noncombat damage that would be dealt to Spirits you control.", power: "3", toughness: "3")
    #expect(drogskol.damageReplacements.first?.combat == false)
    let squire = model("Creature — Human Soldier", "{3}{W}", "When this creature enters, prevent all damage that would be dealt to you this turn.", power: "1", toughness: "1")
    #expect(squire.triggers[.etb] == [.shieldYou])
}

@Test func enterAndDeathReplacementsAreRead() {
    let grumgully = model("Legendary Creature — Goblin Shaman", "{1}{R}{G}", "Each other non-Human creature you control enters with an additional +1/+1 counter on it.", power: "3", toughness: "3")
    #expect(grumgully.enterBonuses.first?.filter.excludedSubtypes == ["human"])
    #expect(grumgully.enterBonuses.first?.filter.other == true)
    let mimic = model("Artifact Creature — Shapeshifter", "{2}", "As this creature enters, choose a creature type.\nEach other creature you control of the chosen type enters with an additional +1/+1 counter on it.", power: "2", toughness: "1")
    #expect(mimic.enterBonuses.first?.chosenType == true && mimic.unread.isEmpty)
    let oath = model("Legendary Enchantment", "{2}{W}", "Each planeswalker you control enters with an additional loyalty counter on it.")
    #expect(oath.enterBonuses.first?.loyalty == true)
    let kalitas = model("Legendary Creature — Vampire Warrior", "{2}{B}{B}", "Lifelink\nIf a nontoken creature an opponent controls would die, instead exile that card and create a 2/2 black Zombie creature token.", power: "3", toughness: "4")
    #expect(kalitas.deathReplacements.first?.whose == .opponent && kalitas.deathReplacements.first?.effects.isEmpty == false)
    let lorcan = model("Legendary Creature — Devil Warlock", "{5}{B}{B}", "If a Warlock you control would die, exile it instead.", power: "6", toughness: "6")
    #expect(lorcan.deathReplacements.first?.filter.subtypes == ["warlock"])
    #expect(model("Artifact", "{3}", "Creatures enter tapped.").enterTapped.count == 1)
    #expect(model("Legendary Creature — Human Wizard", "{1}{U}{R}", "If one or more tokens would be created under your control, twice that many of those tokens are created instead.", power: "2", toughness: "3").tokenDoubler)
    #expect(model("Creature — Snake", "{B}{G}", "If one or more counters would be put on an artifact or creature you control, that many plus one of each of those kinds of counters are put on that permanent instead.", power: "2", toughness: "3").counterBonus == 1)
}

@Test func damageIsDoubledPlusAndPrevented() {
    let game = table()
    put(game, card("Dictate", "Enchantment", "{3}{R}{R}", text: "If a source would deal damage to a permanent or player, it deals double that damage to that permanent or player instead."))
    let life = game.players[1].life
    game.apply([.damage(.fixed(3), .player)], controller: 0, source: nil, x: 0)
    #expect(life - game.players[1].life == 6)
    let torbranGame = table()
    put(torbranGame, card("Torbran", "Legendary Creature — Dwarf Noble", "{1}{R}{R}{R}", text: "If a red source you control would deal damage to an opponent or a permanent an opponent controls, it deals that much damage plus 2 instead.", power: "2", toughness: "4"))
    let goblin = put(torbranGame, card("Goblin", "Creature — Goblin", "{R}", power: "1", toughness: "1"))
    let bear = put(torbranGame, card("Bear", "Creature — Bear", "{1}{G}", power: "2", toughness: "2"))
    #expect(torbranGame.replacedDamage(1, from: source(torbranGame, goblin), to: .player(1)) == 3)
    #expect(torbranGame.replacedDamage(1, from: source(torbranGame, bear), to: .player(1)) == 1)
    #expect(torbranGame.replacedDamage(1, from: source(torbranGame, goblin), to: .player(0)) == 1)
}

@Test func preventionStopsOnlyTheRightDamage() {
    let game = table()
    let seraph = put(game, card("Seraph", "Creature — Angel", "{3}{W}", text: "Flying\nPrevent all combat damage that would be dealt to this creature.", power: "3", toughness: "3"), seat: 1)
    let attacker = put(game, card("Ogre", "Creature — Ogre", "{2}{R}", power: "5", toughness: "5"))
    #expect(game.dealDamage(seraph, 5, from: source(game, attacker, combat: true)) == 0)
    #expect(game.dealDamage(seraph, 2, from: source(game, attacker)) == 2)
    put(game, card("Herb", "Artifact", "{1}", text: "If a source an opponent controls would deal damage to you, prevent 1 of that damage."), seat: 1)
    let life = game.players[1].life
    game.damagePlayer(1, 3, from: source(game, attacker))
    #expect(life - game.players[1].life == 2)
    game.apply([.shieldYou], controller: 1, source: nil, x: 0)
    game.damagePlayer(1, 3, from: source(game, attacker))
    #expect(life - game.players[1].life == 2)
    game.endThemeEffects()
    #expect(!game.players[1].damageShield)
}

@Test func enterBonusesAndEnterTapped() {
    let game = table()
    let grumgully = put(game, card("Grumgully", "Legendary Creature — Goblin Shaman", "{1}{R}{G}", text: "Each other non-Human creature you control enters with an additional +1/+1 counter on it.", power: "3", toughness: "3"))
    let goblin = put(game, card("Goblin", "Creature — Goblin", "{R}", power: "1", toughness: "1"))
    let human = put(game, card("Villager", "Creature — Human", "{W}", power: "1", toughness: "1"))
    let foreign = put(game, card("Elf", "Creature — Elf", "{G}", power: "1", toughness: "1"), seat: 1)
    let counters = { (id: Int) in game.battlefield.first { $0.id == id }?.counters }
    #expect(counters(grumgully) == 0)
    #expect(counters(goblin) == 1)
    #expect(counters(human) == 0)
    #expect(counters(foreign) == 0)
    put(game, card("Floor", "Artifact", "{2}", text: "Creatures enter tapped."), seat: 2)
    let late = game.enter(add(game, card("Wolf", "Creature — Wolf", "{1}{G}", power: "2", toughness: "2")), controller: 3)
    #expect(game.battlefield.first { $0.id == late }?.tapped == true)
}

@Test func deathReplacementExilesAndCreatesZombie() {
    let game = table()
    put(game, card("Kalitas", "Legendary Creature — Vampire Warrior", "{2}{B}{B}", text: "Lifelink\nIf a nontoken creature an opponent controls would die, instead exile that card and create a 2/2 black Zombie creature token.", power: "3", toughness: "4"))
    let victim = put(game, card("Elf", "Creature — Elf", "{G}", power: "1", toughness: "1"), seat: 1)
    let graveyard = game.players[1].graveyard.count
    game.destroy(victim)
    game.resolveStack()
    #expect(game.players[1].graveyard.count == graveyard)
    #expect(game.battlefield.contains { $0.controller == 0 && $0.isToken && $0.isCreature })
    let own = put(game, card("Bear", "Creature — Bear", "{1}{G}", power: "2", toughness: "2"))
    let mine = game.players[0].graveyard.count
    game.destroy(own)
    #expect(game.players[0].graveyard.count == mine + 1)
}
