import Foundation
import Testing
@testable import KartickyCore

private func card(
    _ name: String, type: String, cost: String = "", text: String? = nil, identity: [String] = [], keywords: [String] = []
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array(identity.map(JSONValue.string)), "keywords": .array(keywords.map(JSONValue.string))
    ]
    if let text { json["oracleText"] = .string(text) }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int = 1) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let forest = card("Forest", type: "Basic Land — Forest", text: "({T}: Add {G}.)", identity: ["G"])
private let island = card("Island", type: "Basic Land — Island", text: "({T}: Add {U}.)", identity: ["U"])
private let solRing = card("Sol Ring", type: "Artifact", cost: "{1}", text: "{T}: Add {C}{C}.")
private let elves = card("Llanowar Elves", type: "Creature — Elf Druid", cost: "{G}", text: "{T}: Add {G}.")
private let bear = card("Grizzly Bears", type: "Creature — Bear", cost: "{1}{G}")
private let counterspell = card("Counterspell", type: "Instant", cost: "{U}{U}", text: "Counter target spell.")
private let tapland = card("Thornwood Falls", type: "Land", text: "Thornwood Falls enters tapped.\n{T}: Add {G} or {U}.")

/// Balíček v pořadí `main` (bez míchání): prvních 7 karet je ruka, pak začne první tah.
private func game(_ main: [CardEntry], commander: [CardEntry] = [], format: String = "commander") -> Goldfish {
    var cards: [Goldfish.Card] = []
    for entry in main {
        for _ in 0..<entry.quantity { cards.append(Goldfish.Card(id: cards.count, entry: entry)) }
    }
    return Goldfish(
        library: Array(cards.dropFirst(7)), hand: Array(cards.prefix(7)), commander: commander, turn: 0,
        onThePlay: true, drawsOnFirstTurn: drawsOnFirstTurn(DeckFormat(rawValue: format) ?? .casual)
    )
}

@Test func keepsTheSampleHand() {
    let deck = Deck(id: "d", name: "D", format: "modern", main: [entry(forest, 20)], createdAt: "", updatedAt: "")
    var hand = SampleHand(deck)
    hand.newHand()
    let goldfish = Goldfish(keeping: hand, commander: [])
    #expect(goldfish.hand == hand.hand)
    #expect(goldfish.turn == 1)
    #expect(goldfish.library.count == 13)
}

@Test func manaProductionReadsTapAbilities() {
    #expect(manaProduction(forest, commanderIdentity: []) == [["G"]])
    #expect(manaProduction(solRing, commanderIdentity: []) == [["C"], ["C"]])
    #expect(manaProduction(tapland, commanderIdentity: []) == [["G", "U"]])
    #expect(manaProduction(bear, commanderIdentity: []).isEmpty)
    let tower = card("Command Tower", type: "Land", text: "{T}: Add one mana of any color in your commander's color identity.")
    #expect(manaProduction(tower, commanderIdentity: ["W", "U"]) == [["W", "U"]])
    #expect(manaProduction(tower, commanderIdentity: []) == [["C"]])
    let signet = card("Arcane Signet", type: "Artifact", text: "{T}: Add one mana of any color in your commander's color identity.")
    #expect(manaProduction(signet, commanderIdentity: ["G"]) == [["G"]])
    let pain = card("Karplusan Forest", type: "Land", text: "{T}: Add {C}.\n{T}: Add {R} or {G}. Karplusan Forest deals 1 damage to you.")
    #expect(manaProduction(pain, commanderIdentity: []) == [["C", "R", "G"]])
    let bare = card("Old Land", type: "Land", identity: ["W", "B"])
    #expect(manaProduction(bare, commanderIdentity: []) == [["W", "B"]])
}

@Test func costParsing() {
    #expect(ManaCost("{2}{W}{W}") == ManaCost(generic: 2, colored: [["W"], ["W"]]))
    #expect(ManaCost("{X}{R}") == ManaCost(generic: 0, colored: [["R"]]))
    #expect(ManaCost("{W/U}{2/B}{G/P}") == ManaCost(generic: 0, colored: [["W", "U"], ["B"], ["G"]]))
    #expect(ManaCost("{1}{U} // {3}{R}") == ManaCost(generic: 1, colored: [["U"]]))
    #expect(ManaCost("").total == 0)
}

@Test func paymentMatchesColorsWithBacktracking() {
    // {G}{U}: jednotka G/U musí jít na U, jinak by G zbylo bez barvy.
    #expect(payment(for: ManaCost("{G}{U}"), from: [["G", "U"], ["G"]]) != nil)
    #expect(payment(for: ManaCost("{U}{U}"), from: [["G", "U"], ["G"]]) == nil)
    #expect(payment(for: ManaCost("{2}"), from: [["C"]]) == nil)
    let used = payment(for: ManaCost("{1}{G}"), from: [["W", "U", "B", "R", "G"], ["G"], ["C"]])
    // Na {G} jde čistě zelená, na {1} bezbarvá; „cokoli“ zůstane.
    #expect(used.map(Set.init) == [1, 2])
}

@Test func firstTurnDrawFollowsFormat() {
    let commander = game([entry(forest, 20)])
    #expect(commander.turn == 1)
    #expect(commander.hand.count == 8)
    let modern = game([entry(forest, 20)], format: "modern")
    #expect(modern.hand.count == 7)
}

@Test func oneLandPerTurnAndManaFromLands() {
    var goldfish = game([entry(forest, 10), entry(island, 10)], format: "modern")
    let forests = goldfish.hand.filter { $0.entry.card.name == "Forest" }
    #expect(forests.count == 7)
    #expect(goldfish.play(forests[0].id) == .played)
    #expect(goldfish.play(forests[1].id) == .landAlreadyPlayed)
    #expect(goldfish.availableMana.total == 1)
    #expect(goldfish.availableMana.byColor == ["G": 1])
    goldfish.nextTurn()
    #expect(goldfish.play(forests[1].id) == .played)
    #expect(goldfish.availableMana.total == 2)
}

@Test func castingPaysAndMovesTheCard() {
    var goldfish = game([entry(forest, 2), entry(bear), entry(counterspell), entry(solRing), entry(elves), entry(forest, 20)])
    let hand = goldfish.hand
    #expect(goldfish.play(hand[0].id) == .played)
    #expect(goldfish.play(hand[2].id) == .notEnoughMana)
    // Sol Ring za {1} ze Forestu, pak z něj {C}{C}: medvěd {1}{G} ne (chybí zelená), Counterspell ne.
    #expect(goldfish.play(hand[4].id) == .played)
    #expect(goldfish.battlefield.map(\.card.entry.card.name) == ["Forest", "Sol Ring"])
    #expect(goldfish.battlefield[0].tapped)
    #expect(goldfish.availableMana.total == 2)
    #expect(!goldfish.canAfford(hand[2]))
    goldfish.nextTurn()
    #expect(goldfish.play(hand[1].id) == .played)
    // Les + les + Sol Ring = 4: medvěd {1}{G} zaplatí les a jedna z Sol Ringu, druhá zbude plovoucí.
    #expect(goldfish.play(hand[2].id) == .played)
    #expect(goldfish.availableMana.total == 2)
    #expect(goldfish.play(hand[3].id) == .notEnoughMana)
    // Elf za {G} z druhého lesa; sám dá manu až příští tah.
    #expect(goldfish.play(hand[5].id) == .played)
    #expect(goldfish.availableMana.total == 1)
    goldfish.nextTurn()
    #expect(goldfish.availableMana.total == 5)
    #expect(goldfish.floating.isEmpty)
}

@Test func instantsGoToGraveyardAndTaplandsEnterTapped() {
    var goldfish = game([entry(tapland), entry(island, 2), entry(counterspell), entry(forest, 20)])
    let hand = goldfish.hand
    #expect(goldfish.play(hand[0].id) == .played)
    #expect(goldfish.battlefield[0].tapped)
    #expect(goldfish.availableMana.total == 0)
    goldfish.nextTurn()
    goldfish.play(hand[1].id)
    #expect(goldfish.play(hand[3].id) == .played)
    #expect(goldfish.graveyard.map(\.entry.card.name) == ["Counterspell"])
}

@Test func commanderTaxAndReturnToCommandZone() {
    let commander = card("Marwyn", type: "Legendary Creature — Elf Druid", cost: "{2}{G}", identity: ["G"])
    var goldfish = game([entry(forest, 30)], commander: [entry(commander)])
    let id = goldfish.commandZone[0].id
    #expect(goldfish.cost(of: goldfish.commandZone[0]).total == 3)
    #expect(goldfish.play(id) == .notEnoughMana)
    #expect(goldfish.play(id, free: true) == .played)
    #expect(goldfish.commandZone.isEmpty)
    goldfish.remove(id)
    #expect(goldfish.commandZone.map(\.id) == [id])
    #expect(goldfish.graveyard.isEmpty)
    // Bez placení se daň nepočítá; po seslání za manu ano.
    #expect(goldfish.cost(of: goldfish.commandZone[0]).total == 3)
    for _ in 0..<3 {
        goldfish.play(goldfish.hand.first { $0.entry.card.name == "Forest" }?.id ?? -1)
        goldfish.nextTurn()
    }
    #expect(goldfish.play(id) == .played)
    goldfish.returnToHand(id)
    #expect(goldfish.commandZone.map(\.id) == [id])
    #expect(goldfish.cost(of: goldfish.commandZone[0]).total == 5)
    #expect(goldfish.commanderIdentity == ["G"])
}

@Test func creaturesWithHasteTapImmediately() {
    let hasty = card("Hasty Dork", type: "Creature — Goblin", cost: "{0}", text: "Haste\n{T}: Add {R}.", keywords: ["Haste"])
    var goldfish = game([entry(hasty), entry(forest, 20)])
    #expect(goldfish.play(goldfish.hand[0].id) == .played)
    #expect(goldfish.availableMana.total == 1)
}
