import Foundation
import Testing
@testable import KartickyCore

// Karty 101–250 z fronty „K dořešení“ (`Resources/CardScripts/101-250.json`): u každé přepsané karty
// test ověří, že engine z definice opravdu dělá to, co karta (zjednodušeně) dělá.
// Plus nová primitiva: mana do zásoby ze spouštěče a mana propůjčená jiným bytostem.

private let printings: [String: CardPrinting] = {
    var all: [String: CardPrinting] = [:]
    for deck in OpponentDecks.all + OpponentDecks.duel {
        for entry in deck.deck.commander + deck.deck.main { all[entry.card.name] = entry.card }
    }
    for card in OpponentDecks.upgradeCards { all[card.name] = card }
    return all
}()

private func model(_ name: String) -> EngineCard {
    guard let printing = printings[name] else {
        Issue.record("\(name) není v preconech")
        return EngineCard(CardPrinting(json: ["id": .string(name), "name": .string(name), "typeLine": .string("Artifact")]))
    }
    return EngineCard(printing)
}

private func fixed(_ value: Int) -> Amount { .fixed(value) }
private let none: Abilities = []

// MARK: - Definice karet

/// Karta → co z její definice musí engine mít.
private let expectations: [(String, @Sendable (EngineCard) -> Bool)] = [
    ("Bloodthirsty Adversary", { $0.triggers[.etb] == [.counters(fixed(1), .own)] }),
    ("Bramble Sovereign", { $0.triggers[.creatureEnters] == [.copyToken(1, own: true, nonland: false)] }),
    ("Breeches, Brazen Plunderer", { $0.groupDamageFilter == "pirate" && $0.triggers[.groupCombatDamage] == [.draw(fixed(1))] }),
    ("Bright-Palm, Soul Awakener", { $0.triggers[.attack] == [.counters(fixed(2), .target)] }),
    ("Brightcap Badger // Fungus Frolic", { $0.anthems.contains { $0.subtype == "saproling" && $0.mana == ManaBit.green } }),
    ("Captain N'ghathrod", { $0.triggers[.endStep] == [.raise([.artifact, .creature], toBattlefield: true, anyGraveyard: true)] }),
    ("Careful Cultivation", { $0.attach?.power == 1 && $0.attach?.toughness == 3 && $0.attach?.keywords == .reach }),
    ("Coalition Relic", { $0.support == .full && $0.mana == [ManaBit.anyColor] }),
    ("Coral Atoll", { $0.support == .full }),
    ("Karoo", { $0.support == .full }),
    ("Cosmic Crucible", { $0.triggers[.upkeep] == [.addMana(fixed(4))] }),
    ("Council of Reeds", { $0.triggers[.upkeep] == [.tokens(fixed(1), power: 2, toughness: 2, keywords: none, subtype: "human")] }),
    ("Dire Fleet Daredevil", { $0.triggers[.etb] == [.draw(fixed(1))] }),
    ("Dire Fleet Ravager", { $0.triggers[.etb] == [.loseLifeOpponents(fixed(8)), .loseLifeSelf(8)] }),
    ("Dogmeat, Ever Loyal", { $0.triggers[.youAttack] == [.treasure(fixed(1))] }),
    ("Duplicant", { $0.anthems.contains { $0.selfOnly && $0.power == 2 } }),
    ("Enduring Scalelord", { $0.triggers[.creatureEnters] == [.counters(fixed(1), .own)] }),
    ("Esika's Chariot", { $0.triggers[.attack] == [.tokens(fixed(1), power: 4, toughness: 4, keywords: none, subtype: "cat")] }),
    ("Esika, God of the Tree // The Prismatic Bridge", { $0.anthems.contains { $0.othersOnly && $0.keywords == .vigilance && $0.mana == ManaBit.anyColor } }),
    ("Eternal Skylord", { $0.anthems.contains { $0.subtype == "zombie" && $0.keywords == .flying } }),
    ("Faramir, Steward of Gondor", { $0.triggers[.etb] == [.monarch] }),
    ("Fathom Mage", { $0.triggers[.creatureEnters] == [.draw(fixed(1))] }),
    ("Forgotten Ancient", { $0.support == .full }),
    ("Forsaken Monument", { $0.castOnly == .artifact && $0.triggers[.cast] == [.gainLife(fixed(2))] }),
    ("Fractured Powerstone", { $0.support == .full }),
    ("Ichor Elixir", { $0.support == .full }),
    ("Frontier Warmonger", { $0.triggers[.youAttack] == [.pumpTeam(power: fixed(0), toughness: fixed(0), keywords: .menace)] }),
    ("Galepowder Mage", { $0.triggers[.attack] == [.tapDown(1, stun: false)] }),
    ("Gemhide Sliver", { $0.anthems.contains { $0.subtype == "sliver" && $0.mana == ManaBit.anyColor } }),
    ("Geometric Nexus", { $0.activated.contains { $0.tap && $0.cost.generic == 6 && $0.effects == [.tokens(fixed(1), power: 5, toughness: 5, keywords: none, subtype: "fractal")] } }),
    ("Giggling Skitterspike", { $0.triggers[.attack] == [.damageOpponents(fixed(1))] && $0.activated.contains { $0.effects == [.counters(fixed(5), .own)] } }),
    ("Gisa and Geralf", { $0.triggers[.upkeep] == [.raise(.creature, toBattlefield: false, anyGraveyard: false)] }),
    ("Gisela, the Broken Blade // Brisela, Voice of Nightmares", { $0.support == .full }),
    ("Gonti, Canny Acquisitor", { $0.triggers[.groupCombatDamage] == [.draw(fixed(1))] }),
    ("Gonti, Lord of Luxury", { $0.triggers[.etb] == [.draw(fixed(1))] }),
    ("Goreclaw, Terror of Qal Sisma", { $0.costReductions == [CostReduction(amount: 1, types: .creature)] }),
    ("Halo Fountain", { $0.activated.count == 2 && $0.activated.contains { $0.effects == [.draw(fixed(1))] } }),
    ("Herald of Amity", { $0.triggers[.attack] == [.pumpSelf(power: fixed(2), toughness: fixed(2), keywords: none)] }),
    ("Hydroid Krasis", { $0.triggers[.etb] == [.draw(fixed(2)), .gainLife(fixed(2))] }),
    ("Immoral Bargain", { $0.castExtra == [.sacrifice(PermanentFilter(types: .creature), count: 1)] }),
    ("Incubation Druid", { $0.activated.contains { $0.cost.total == 5 && $0.effects == [.counters(fixed(3), .own)] } }),
    ("Janice Rand, Essential Aide", { $0.triggers[.youAttack] == [.rampLand(count: 1, tapped: true), .counters(fixed(1), .target)] }),
    ("Jean-Luc Picard, Luminary", { $0.triggers[.artifactEnters] == [.draw(fixed(1))] && $0.triggers[.drawCard] == [.counters(fixed(1), .target)] }),
    ("Jefferies Tube", { $0.unread.isEmpty }),
    ("Kamiz, Obscura Oculus", { $0.triggers[.youAttack] == [.pump(power: fixed(0), toughness: fixed(0), keywords: .unblockable)] }),
    ("Kaza, Roil Chaser", { $0.costReductions == [CostReduction(amount: 1, types: [.instant, .sorcery])] }),
    ("Keeper of the Accord", { $0.triggers[.endStep] == [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "soldier")] && $0.triggers[.upkeep] == [.rampLand(count: 1, tapped: true)] }),
    ("Khalni Heart Expedition", { $0.unread.isEmpty }),
    ("Kindred Discovery", { $0.triggers[.creatureEnters] == [.draw(fixed(1))] }),
    ("Kresh the Bloodbraided", { $0.triggers[.creatureDies] == [.counters(fixed(2), .own)] }),
    ("Lathliss, Dragon Queen", { $0.activated.contains { $0.effects == [.pumpTeam(power: fixed(1), toughness: fixed(0), keywords: none)] } }),
    ("Lord of the Nazgûl", { $0.support == .full }),
    ("Lotus Cobra", { $0.triggers[.landfall] == [.addMana(fixed(1))] && $0.support == .full }),
    ("Malcolm, Keen-Eyed Navigator", { $0.groupDamageFilter == "pirate" && $0.triggers[.groupCombatDamage] == [.treasure(fixed(1))] }),
    ("Marionette Master", { $0.watches.contains { $0.event == .dies && $0.filter.types == .artifact && $0.effects == [.loseLifeTarget(fixed(4))] } }),
    ("Marisi, Breaker of the Coil", { $0.support == .full }),
    ("Marvo, Deep Operative", { $0.triggers[.attack] == [.draw(fixed(1))] }),
    ("Merchant of Venom", { $0.triggers[.creatureDies] == [.counters(fixed(1), .own)] }),
    ("Midnight Banshee", { $0.triggers[.upkeep] == [.weakenAll(fixed(1), oneSided: true)] }),
    ("Mirko, Obsessive Theorist", { $0.triggers[.upkeep] == [.counters(fixed(1), .own)] }),
    ("Moonstone Eulogist", { $0.watches.contains { $0.event == .dies && $0.effects == [.gainLife(fixed(1)), .counters(fixed(1), .own)] } }),
    ("Moorland Rescuer", { $0.triggers[.dies] == [.raise(.creature, toBattlefield: true, anyGraveyard: false)] }),
    ("Mortuary Mire", { $0.triggers[.etb] == [.raise(.creature, toBattlefield: false, anyGraveyard: false)] }),
    ("Octavia, Living Thesis", { $0.cost.generic < 6 && $0.castOnly == [.instant, .sorcery] && $0.triggers[.cast] == [.pump(power: fixed(4), toughness: fixed(4), keywords: none)] }),
    ("Opportunistic Dragon", { $0.triggers[.etb] == [.steal(PermFilter(types: .artifact))] }),
    ("Orzhov Advokist", { $0.triggers[.upkeep] == [.counters(fixed(2), .target)] }),
    ("Panther Habit", { $0.attach?.keywords == .indestructible }),
    ("Papalymo Totolymo", { $0.activated.contains { $0.tap && $0.sacrifice && $0.effects == [.edict(1)] } }),
    ("Research Thief", { $0.groupDamageFilter == "artifact" && $0.triggers[.groupCombatDamage] == [.draw(fixed(1))] }),
    ("Restoration Angel", { $0.support == .full }),
    ("Rile", { $0.modes == [[.pump(power: fixed(0), toughness: fixed(0), keywords: .trample), .draw(fixed(1))]] }),
    ("Rin and Seri, Inseparable // Rin and Seri, Inseparable", { $0.castOnly == .creature && $0.triggers[.cast] == [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "cat")] }),
    ("Rishkar, Peema Renegade", { $0.anthems.contains { $0.countersOnly && $0.mana == ManaBit.green } }),
    ("Sand Scout", { $0.triggers[.upkeep] == [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "sand warrior")] }),
    ("Setzer, Wandering Gambler", { $0.triggers[.etb] == [.tokens(fixed(1), power: 3, toughness: 3, keywords: .flying, subtype: "vehicle")] && $0.groupDamageFilter == "vehicle" }),
    ("Shalai, Voice of Plenty", { $0.anthems.contains { $0.othersOnly && $0.keywords == .hexproof } }),
    ("Shipbreaker Kraken", { $0.activated.contains { $0.effects == [.counters(fixed(4), .own), .tapDown(4, stun: true)] } }),
    ("Sicarian Infiltrator", { $0.triggers[.etb] == [.draw(fixed(1))] }),
    ("Sidar Jabari of Zhalfir", { $0.triggers[.combatDamage] == [.raise(.creature, toBattlefield: true, anyGraveyard: false)] }),
    ("Sigarda's Vanguard", { $0.triggers[.attack] == [.pumpTeam(power: fixed(0), toughness: fixed(0), keywords: .doubleStrike)] }),
    ("Sliver Gravemother", { $0.unread.count == 1 }),
    ("Metalwork Colossus", { $0.cost.generic < 11 && $0.unread.count == 1 }),
    ("Spark Double", { $0.clone == .ownCreature }),
    ("Staff of the Storyteller", { $0.activated.contains { $0.tap && $0.effects == [.draw(fixed(1))] } }),
    ("Struggle for Project Purity", { $0.triggers[.upkeep] == [.eachPlayerDraws(fixed(1)), .draw(fixed(2))] }),
    ("Teval, the Balanced Scale", { $0.triggers[.upkeep] == [.tokens(fixed(1), power: 2, toughness: 2, keywords: none, subtype: "zombie druid")] }),
    ("The Eighth Doctor", { $0.triggers[.upkeep] == [.raise(.artifact, toBattlefield: false, anyGraveyard: false)] }),
    ("The Thirteenth Doctor", { $0.anthems.contains { $0.countersOnly && $0.keywords == .vigilance } }),
    ("The Wasp, Winsome Avenger", { $0.triggers[.etb] == [.pump(power: fixed(0), toughness: fixed(0), keywords: .hexproof)] }),
    ("Thief of Sanity", { $0.triggers[.combatDamage] == [.draw(fixed(1))] }),
    ("Timely Ward", { $0.support == .full }),
    ("Tocasia's Welcome", { $0.triggers[.endStep] == [.draw(fixed(1))] }),
    ("Tome of Legends", { $0.activated.contains { $0.tap && $0.cost.generic == 1 && $0.effects == [.draw(fixed(1))] } }),
    ("Trostani, Selesnya's Voice", { $0.activated.contains { $0.tap && $0.effects == [.copyToken(1, own: true, nonland: false)] } }),
    ("U.S.S. Defiant, Mirror Migrant", { $0.unread.isEmpty }),
    ("Uurg, Spawn of Turg", { $0.scaling == Scaling(count: .lands, power: true, toughness: false) && $0.power == 0 }),
    ("Verdurous Gearhulk", { $0.triggers[.etb] == [.counters(fixed(4), .target)] }),
]

@Test func queueCards101To250DoWhatTheyShould() {
    for (name, check) in expectations {
        let card = model(name)
        #expect(check(card), "\(name): definice nedělá, co má")
    }
}

/// Každá karta se skriptem v 101-250.json má svůj test výše (a naopak).
@Test func queueCards101To250AllHaveARulesTest() throws {
    let file = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/KartickyCore/Resources/CardScripts/101-250.json")
    let scripted = try JSONDecoder().decode([String: [String: [String]]].self, from: Data(contentsOf: file))
    let tested = Set(expectations.map(\.0))
    for name in scripted.keys { #expect(tested.contains(name), "\(name) nemá test") }
}

// MARK: - Nová primitiva ve hře

private func printing(_ name: String, _ type: String, _ cost: String, text: String, power: String? = nil, toughness: String? = nil) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost), "oracleText": .string(text),
    ]
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private func emptyTable() -> EngineGame {
    let forest = printing("Forest", "Basic Land — Forest", "", text: "({T}: Add {G}.)")
    let bear = printing("Grizzly Bears", "Creature — Bear", "{1}{G}", text: "", power: "2", toughness: "2")
    let deck = Deck(id: "D", name: "D", format: "commander", commander: [], main: [entry(forest, 40), entry(bear, 59)], createdAt: "", updatedAt: "")
    let game = EngineGame(decks: Array(repeating: EngineDeck(deck), count: 4), seed: 1)
    game.battlefield.removeAll()
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ card: CardPrinting, seat: Int = 0) -> Int {
    game.cards.append(EngineCard(card))
    let id = game.enter(game.cards.count - 1, controller: seat)
    if let index = game.index(of: id) { game.battlefield[index].sick = false }
    return id
}

@Test func landfallManaGoesToThePool() {
    let game = emptyTable()
    let cobra = printing("Lotus Cobra", "Creature — Snake", "{1}{G}", text: "Landfall — Whenever a land you control enters, add one mana of any color.", power: "2", toughness: "1")
    put(game, cobra)
    game.resolveStack()
    let before = game.availableMana(0).count
    put(game, printing("Wastes", "Basic Land", "", text: "{T}: Add {C}."))
    game.resolveStack()
    // Země sama (1) + mana z Cobry v zásobě (1).
    #expect(game.availableMana(0).count == before + 2)
    #expect(game.players[0].floating == [ManaBit.anyColor])
}

@Test func grantedManaAbilitiesTapForMana() {
    let game = emptyTable()
    let sliver = printing("Gemhide Sliver", "Creature — Sliver", "{1}{G}", text: "All Slivers have \"{T}: Add one mana of any color.\"", power: "1", toughness: "1")
    let other = printing("Muscle Sliver", "Creature — Sliver", "{1}{G}", text: "All Sliver creatures get +1/+1.", power: "1", toughness: "1")
    let bear = printing("Grizzly Bears", "Creature — Bear", "{1}{G}", text: "", power: "2", toughness: "2")
    put(game, sliver)
    put(game, other)
    put(game, bear)
    game.refreshStatics()
    // Gemhide sám (vlastní schopnost) + druhý sliver (propůjčená); medvěd ne.
    #expect(game.availableMana(0).count == 2)
    #expect(game.pay(0, EngineCost(generic: 2)))
    #expect(game.battlefield.filter { $0.tapped }.count == 2)

    let rishkar = EngineCard(printing(
        "Rishkar", "Legendary Creature — Elf", "{2}{G}",
        text: "Each creature you control with a counter on it has \"{T}: Add {G}.\"", power: "2", toughness: "2"
    ))
    #expect(rishkar.anthems.first?.countersOnly == true)
    #expect(rishkar.anthems.first?.mana == ManaBit.green)
}
