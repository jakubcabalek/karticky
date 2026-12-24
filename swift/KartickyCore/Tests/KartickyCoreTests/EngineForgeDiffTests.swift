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

@Test func heartlessActAndExtinctionEventAreRead() {
    let act = EngineCard(card("Act", "Instant", "{1}{B}", text: "Choose one —\n• Destroy target creature with no counters on it.\n• Remove up to three counters from target creature."))
    #expect(act.modes.contains { $0.contains { if case .destroy(let filter, _, _) = $0 { filter.noCounters } else { false } } })
    let game = table()
    let event = EngineCard(card("Event", "Sorcery", "{3}{B}", text: "Choose odd or even. Exile each creature with mana value of the chosen quality. (Zero is even.)"))
    #expect(event.support == .full)
    // Soupeř má dvě bytosti za 2 (sudé), já jednu za 3 (liché): vyhoví sudé.
    put(game, creature("Mine", "{2}{G}"))
    put(game, creature("Theirs", "{1}{G}"), seat: 1)
    put(game, creature("Theirs Too", "{1}{G}"), seat: 1)
    #expect(game.bestParity(0).parity == 0)
    game.apply([.exileByParity], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.filter(\.isCreature).count == 1)
}

@Test func cloverCavalcadeAndVehicles() {
    let clover = EngineCard(card("Clover", "Artifact", "{2}", text: "Whenever you cast an Adventure instant or sorcery spell, copy it. You may choose new targets for the copy."))
    #expect(clover.support == .full && clover.castAdventure, "\(clover.unread)")

    let game = table()
    let cavalcade = put(game, card("Cavalcade", "Enchantment", "{R}", text: "Whenever a creature you control with power 1 or less attacks, this enchantment deals 1 damage to the player or planeswalker that creature is attacking."))
    #expect(game.cards[cavalcade.card].support == .full)
    let goblin = put(game, creature("Goblin", "{R}", "", 1, 1))
    game.attack(0, [(goblin.id, 1)])
    #expect(game.players[1].life == 40 - 1 - 1)

    let crewGame = table()
    let kiran = put(crewGame, card("Kiran", "Legendary Artifact — Vehicle", "{2}", text: "Flying, vigilance\nCrew 3", power: "4", toughness: "4"))
    #expect(crewGame.cards[kiran.card].crew == 3)
    let pilot = put(crewGame, creature("Pilot", "{2}{R}", "Whenever this creature crews a Vehicle, that Vehicle gets +1/+1 until end of turn.", 3, 1))
    #expect(crewGame.cards[pilot.card].support == .full)
    crewGame.crewVehicles(0)
    let crewed = crewGame.battlefield[crewGame.index(of: kiran.id)!]
    #expect(crewed.isCreature && crewed.power == 5)
    #expect(crewGame.battlefield[crewGame.index(of: pilot.id)!].tapped)
}

@Test func vehiclesBlockAndCrewWithLoyalty() {
    let game = table()
    let kiran = put(game, card("Kiran", "Legendary Artifact — Vehicle", "{2}", text: "Flying, vigilance\nCrew 3\nYou may remove a loyalty counter from a planeswalker you control rather than pay Kiran's crew cost.", power: "4", toughness: "4"), seat: 1)
    #expect(game.cards[kiran.card].crewByLoyalty && game.cards[kiran.card].support == .full)
    let walker = put(game, card("Walker", "Legendary Planeswalker — Test", "{3}", text: "[+1]: You gain 1 life.", ), seat: 1)
    game.battlefield[game.index(of: walker.id)!].loyalty = 4
    let attacker = put(game, creature("Ogre", "{2}{R}", "", 3, 3))
    game.attack(0, [(attacker.id, 1)])
    #expect(game.battlefield[game.index(of: walker.id)!].loyalty == 3)
    #expect(game.index(of: attacker.id) == nil)
}

@Test func phoenixNivAndOtherForgeCards() {
    let phoenix = EngineCard(creature("Phoenix", "{3}{R}", "Flying, haste\nAt the beginning of combat on your turn, if you've cast three or more instant and sorcery spells this turn, return this card from your graveyard to the battlefield.", 3, 2))
    #expect(phoenix.combatReturnSpells == 3 && phoenix.support == .full)
    let niv = EngineCard(creature("Niv", "{U}{U}{U}{R}{R}{R}", "Flying\nWhenever a player casts an instant or sorcery spell, you draw a card.", 5, 5))
    #expect(niv.castWatches.contains { $0.anyPlayer })
    let story = EngineCard(card("Story", "Instant", "{5}{U}{U}", text: "This spell costs {3} less to cast if an opponent has seven or more cards in their graveyard.\nDraw four cards."))
    #expect(story.support == .full)
    for (name, text) in [
        ("Bolt", "Bolt deals damage to target creature equal to the total number of instant and sorcery cards you own in exile and in your graveyard.\nJump-start"),
        ("Strings", "You may tap or untap target permanent, then you may tap or untap another target permanent.\nCipher"),
    ] {
        let model = EngineCard(card(name, "Sorcery", "{1}{U}", text: text))
        #expect(model.support == .full, "\(name): \(model.unread)")
    }
    let gargoyle = EngineCard(creature("Gargoyle", "{1}{U}", "Flying\nThis creature can't attack unless defending player has seven or more cards in their graveyard.", 5, 4))
    #expect(gargoyle.attackUnless != nil)
}

@Test func burnAndAttackersGoAfterPlaneswalkers() {
    let game = table()
    let walker = put(game, card("Pyro Walker", "Legendary Planeswalker — Chandra", "{1}{R}{R}", text: "[0]: Create two 1/1 red Elemental creature tokens."), seat: 1)
    let index = game.index(of: walker.id)!
    game.battlefield[index].loyalty = 3
    // Zranění „any target“ sundá planeswalkera, když soupeř nemá hrozivější bytost.
    game.apply([.damage(.fixed(3), .any)], controller: 0, source: nil, x: 0)
    game.checkState()
    #expect(game.index(of: walker.id) == nil)

    let second = put(game, card("Pyro Walker", "Legendary Planeswalker — Chandra", "{1}{R}{R}", text: "[0]: Create two 1/1 red Elemental creature tokens."), seat: 1)
    game.battlefield[game.index(of: second.id)!].loyalty = 2
    let small = put(game, creature("Small", "{R}", "", 2, 1))
    let big = put(game, creature("Big", "{3}{R}", "", 5, 5))
    let redirect = game.planeswalkerAttacks([(small.id, 1), (big.id, 1)])
    #expect(redirect[small.id] == second.id && redirect[big.id] == nil)
}
