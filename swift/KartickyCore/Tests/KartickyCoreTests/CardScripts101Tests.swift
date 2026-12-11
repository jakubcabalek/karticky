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
    // Skripty (101-250.json)
    ("Coral Atoll", { $0.support == .full }),
    ("Karoo", { $0.support == .full }),
    ("Council of Reeds", { $0.unread.count == 1 }),
    ("Sliver Gravemother", { $0.unread.count == 1 }),
    ("Fractured Powerstone", { $0.support == .full }),
    ("Ichor Elixir", { $0.support == .full }),
    ("Herald of Amity", { $0.triggers[.attack] == [.pumpSelf(power: .count(.auras), toughness: .count(.auras), keywords: none)] }),
    ("Kresh the Bloodbraided", { $0.triggers[.creatureDies] == [.counters(.x, .own)] }),
    ("Sicarian Infiltrator", { $0.triggers[.etb] == [.draw(fixed(1))] }),
    // Čtené nově přímo z Oracle textu
    ("Goreclaw, Terror of Qal Sisma", { $0.costReductions == [CostReduction(amount: 2, types: .creature, minPower: 4)] }),
    ("Dire Fleet Ravager", { $0.triggers[.etb] == [.loseThirdOfLife] }),
    ("Lathliss, Dragon Queen", { $0.activated.contains { $0.effects == [.pumpTribe("dragon", power: 1, toughness: 0)] } }),
    ("Hydroid Krasis", { $0.triggers[.etb] == [.gainLife(.halfX), .draw(.halfX)] }),
    ("Uurg, Spawn of Turg", { $0.scaling == Scaling(count: .landCardsInGraveyard, power: true, toughness: false) && $0.power == 0 }),
    ("Marionette Master", { $0.watches.contains { $0.event == .dies && $0.filter.types == .artifact && $0.effects == [.loseLifeTarget(.sourcePower)] } }),
    ("Esika's Chariot", { $0.triggers[.attack] == [.populate] }),
    ("Trostani, Selesnya's Voice", { $0.activated.contains { $0.tap && $0.effects == [.populate] } }),
    ("Incubation Druid", { $0.activated.contains { $0.effects == [.adapt(3)] } }),
    ("Mortuary Mire", { $0.triggers[.etb] == [.graveToTop(.creature)] }),
    ("Shipbreaker Kraken", { $0.activated.contains { $0.effects == [.monstrosity(4)] } && $0.triggers[.becomesMonstrous] == [.tapLock(4)] && $0.support == .full }),
    ("Giggling Skitterspike", { $0.activated.contains { $0.effects == [.monstrosity(5)] } }),
    ("Eternal Skylord", { $0.anthems.contains { $0.subtype == "zombie" && $0.tokensOnly && $0.keywords == .flying } }),
    ("Brightcap Badger // Fungus Frolic", { card in ["fungus", "saproling"].allSatisfy { kind in card.anthems.contains { $0.subtype == kind && $0.mana == ManaBit.green } } }),
    ("Gemhide Sliver", { $0.anthems.contains { $0.subtype == "sliver" && $0.mana == ManaBit.anyColor } && $0.support == .full }),
    ("Spark Double", { $0.clone == .ownCreature && $0.cloneCounters == 1 }),
    ("Rin and Seri, Inseparable // Rin and Seri, Inseparable", { $0.castWatches == [
        CastWatch(subtype: "dog", effects: [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "cat")]),
        CastWatch(subtype: "cat", effects: [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "dog")]),
    ] }),
    ("Forsaken Monument", { $0.castWatches == [CastWatch(colorless: true, effects: [.gainLife(fixed(2))])] }),
    ("Faramir, Steward of Gondor", { $0.watches.contains { $0.event == .enters && $0.filter.legendary && $0.filter.minValue == 4 && $0.effects == [.monarch] } }),
    ("Lotus Cobra", { $0.triggers[.landfall] == [.addMana(fixed(1))] && $0.support == .full }),
    ("Cosmic Crucible", { $0.triggers[.upkeep] == [.addMana(fixed(4))] }),
    ("Esika, God of the Tree // The Prismatic Bridge", { $0.anthems.contains { $0.othersOnly && $0.keywords == .vigilance && $0.mana == ManaBit.anyColor } }),
    ("Rishkar, Peema Renegade", { $0.anthems.contains { $0.countersOnly && $0.mana == ManaBit.green } }),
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
