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
/// Restoration Angel: vlastní ne-Angel bytost hned zpět pod tvou kontrolou.
private let restorationFlicker: Flicker = {
    var filter = PermFilter.creature
    filter.excludedSubtypes = ["angel"]
    return Flicker(filter: filter, own: true, yourControl: true)
}()

private let expectations: [(String, @Sendable (EngineCard) -> Bool)] = [
    // Skripty (101-250.json)
    ("Coral Atoll", { $0.support == .full && $0.triggers[.etb] == [.bounceLandOrSacrifice("island")] }),
    ("Karoo", { $0.support == .full && $0.triggers[.etb] == [.bounceLandOrSacrifice("plains")] }),
    ("Council of Reeds", { $0.unread.count == 1 }),
    ("Sliver Gravemother", { $0.unread.count == 1 }),
    ("Fractured Powerstone", { $0.support == .full }),
    ("Ichor Elixir", { $0.support == .full }),
    ("Herald of Amity", { $0.triggers[.attack] == [.pumpSelf(power: .count(.auras), toughness: .count(.auras), keywords: none)] }),
    ("Kresh the Bloodbraided", { $0.watches.contains { $0.event == .dies && $0.filter.other && $0.x == .power && $0.effects == [.counters(.x, .own)] } }),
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
    ("Incubation Druid", { $0.activated.contains { $0.effects == [.adapt(.fixed(3))] } }),
    ("Mortuary Mire", { $0.triggers[.etb] == [.graveToTop(.creature)] }),
    ("Shipbreaker Kraken", { $0.activated.contains { $0.effects == [.monstrosity(.fixed(4))] } && $0.triggers[.becomesMonstrous] == [.tapLock(4)] && $0.support == .full }),
    ("Giggling Skitterspike", { $0.activated.contains { $0.effects == [.monstrosity(.fixed(5))] } }),
    ("Eternal Skylord", { $0.anthems.contains { $0.subtype == "zombie" && $0.tokensOnly && $0.keywords == .flying } }),
    ("Brightcap Badger // Fungus Frolic", { card in ["fungus", "saproling"].allSatisfy { kind in card.anthems.contains { $0.subtype == kind && $0.mana == ManaBit.green } } }),
    ("Gemhide Sliver", { $0.anthems.contains { $0.subtype == "sliver" && $0.mana == ManaBit.anyColor } && $0.support == .full }),
    ("Spark Double", { $0.clone == .ownCreature && $0.cloneCounters == 1 }),
    ("Rin and Seri, Inseparable // Rin and Seri, Inseparable", { card in
        card.castSubtypes == ["dog"] && card.triggers[.cast] == [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "cat")]
            && card.castWatches.contains { $0.filter.subtypes == ["cat"] && $0.effects == [.tokens(fixed(1), power: 1, toughness: 1, keywords: none, subtype: "dog")] }
    }),
    ("Forsaken Monument", { $0.castColorless && $0.triggers[.cast] == [.gainLife(fixed(2))] }),
    ("Faramir, Steward of Gondor", { $0.watches.contains { $0.event == .enters && $0.filter.legendary && $0.filter.minValue == 4 && $0.effects == [.monarch] } }),
    ("Lotus Cobra", { $0.triggers[.landfall] == [.addMana(fixed(1))] && $0.support == .full }),
    ("Cosmic Crucible", { $0.triggers[.precombatMain] == [.addMana(fixed(4))] }),
    ("Esika, God of the Tree // The Prismatic Bridge", { $0.anthems.contains { $0.othersOnly && $0.keywords == .vigilance && $0.mana == ManaBit.anyColor } }),
    ("Rishkar, Peema Renegade", { $0.anthems.contains { $0.countersOnly && $0.mana == ManaBit.green } }),
    ("Sidar Jabari of Zhalfir", { $0.triggers[.combatDamage] == [.raiseTribe("knight")] }),
    ("The Thirteenth Doctor", { $0.triggers[.endStep] == [.untapCountered] }),
    ("Research Thief", { $0.teamDamageFilter == "artifact" && $0.triggers[.teamCombatDamage] == [.draw(fixed(1))] }),
    ("Fathom Mage", { $0.triggers[.counterOnSelf] == [.draw(fixed(1))] }),
    ("Enduring Scalelord", { $0.triggers[.countersOnOther] == [.counters(fixed(1), .own)] }),
    ("Merchant of Venom", { $0.watches.contains { $0.event == .sacrificed && $0.whose == .any && $0.effects == [.counters(fixed(1), .own)] } }),
    ("Moonstone Eulogist", { $0.watches.contains { $0.event == .sacrificed && $0.whose == .you && $0.filter.types == .artifact } }),
    ("Halo Fountain", { card in
        card.support == .full && card.activated.contains { $0.effects == [.winGame] && $0.extra == [.untapTapped(PermanentFilter(types: .creature), count: 15)] }
            && card.activated.contains { $0.effects == [.draw(fixed(1))] && $0.extra == [.untapTapped(PermanentFilter(types: .creature), count: 2)] }
    }),
    ("Staff of the Storyteller", { $0.support == .full && $0.triggers[.tokensCreated] == [.namedCounters("story", fixed(1), onTarget: false)] }),
    ("Tome of Legends", { $0.support == .full && $0.watches.filter { $0.filter.commander }.count == 2 }),
    ("Coalition Relic", { $0.support == .full && $0.triggers[.precombatMain] == [.manaFromCounters] }),
    ("Khalni Heart Expedition", { $0.support == .full && $0.activated.contains { $0.sacrifice && $0.extra == [.removeNamed("quest", 3)] } }),
    ("Jean-Luc Picard, Luminary", { $0.watches.contains { $0.filter.historic && $0.filter.minValue == 3 && $0.filter.other && $0.effects == [.draw(fixed(1))] } }),
    ("Captain N'ghathrod", { $0.triggers[.endStep] == [.raiseMilled([.artifact, .creature])] }),
    ("Octavia, Living Thesis", { $0.selfReduction == .fixed(8, .graveyard(creaturesOnly: false, spellsOnly: true, all: false), atLeast: 8) && $0.triggers[.cast] == [.setBase(8)] }),
    ("Metalwork Colossus", { $0.selfReduction == .counted(.noncreatureArtifactValue) }),
    ("Struggle for Project Purity", { $0.support == .full && $0.triggers[.upkeep] == [.opponentsDrawYouMatch] }),
    ("Careful Cultivation", { $0.attach?.mana == [ManaBit.green, ManaBit.green] && $0.attach?.toughness == 3 && $0.mana.isEmpty }),
    ("Isperia, Supreme Judge", { $0.triggers[.attackedYou] == [.draw(fixed(1))] }),
    // Dávka 3
    ("Verdurous Gearhulk", { $0.triggers[.etb] == [.counters(fixed(4), .target)] }),
    ("Tocasia's Welcome", { $0.watches.contains { $0.filter.maxValue == 3 && $0.batch && $0.oncePerTurn && $0.effects == [.draw(fixed(1))] } }),
    ("Keeper of the Accord", { $0.support == .full && $0.triggers[.opponentEndStep]?.count == 2 }),
    // Obecný flicker (PR 133): vlastní ne-Angel bytost hned zpět pod tvou kontrolou; jiná bytost zpět na konci tahu.
    ("Restoration Angel", { $0.triggers[.etb] == [.flicker(restorationFlicker)] }),
    ("Galepowder Mage", { $0.triggers[.attack] == [.flicker(Flicker(filter: .creature, delayed: true))] }),
    ("Kindred Discovery", { $0.choosesCreatureType && $0.watches.filter { $0.filter.subtypes == [chosenTypeMarker] }.count == 2 }),
    ("Sigarda's Vanguard", { $0.triggers[.etb] == [.doubleStrikeDistinctPowers] && $0.triggers[.attack] == [.doubleStrikeDistinctPowers] }),
    ("Frontier Warmonger", { $0.triggers[.attackersVsOpponents] == [.menaceToAttackersOfOpponents] }),
    ("Papalymo Totolymo", { $0.support == .full && $0.activated.contains { $0.effects == [.edictLostLifeGreatestPower] && $0.sacrifice } }),
    // Dávka 4: podmínky „as long as“ a další
    ("Paradise Druid", { $0.anthems.contains { $0.selfOnly && $0.untappedOnly && $0.keywords == .hexproof } }),
    ("Shimmer Dragon", { $0.anthems.contains { $0.selfOnly && $0.minCount == .artifacts && $0.minCountValue == 4 && $0.keywords == .hexproof } }),
    ("Lyse Hext", { $0.anthems.contains { $0.selfOnly && $0.minNoncreatureCasts == 2 && $0.keywords == .doubleStrike } }),
    ("Trostani, Selesnya's Voice", { $0.watches.contains { $0.x == .toughness && $0.filter.other && $0.effects == [.gainLife(.x)] } }),
    ("Midnight Banshee", { $0.triggers[.upkeep] == [.minusCounterNonColor(ManaBit.black)] }),
    ("Janice Rand, Essential Aide", { $0.watches.filter { $0.filter.commander && $0.eventSource && $0.effects == [.counters(fixed(1), .own), .revealUntilLand] }.count == 2 }),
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

private func creature(_ name: String, _ power: Int, text: String = "", type: String = "Creature — Bear") -> CardPrinting {
    printing(name, type, "{2}", text: text, power: String(power), toughness: String(power))
}

private func permanent(_ game: EngineGame, _ id: Int) -> Permanent? { game.battlefield.first { $0.id == id } }

@Test func thirdOfLifeIsRoundedUpForEachPlayer() {
    let game = emptyTable()
    game.players[0].life = 40
    game.players[1].life = 20
    game.players[2].life = 7
    game.apply([.loseThirdOfLife], controller: 0, source: nil, x: 0)
    #expect(game.players[0].life == 26)
    #expect(game.players[1].life == 13)
    #expect(game.players[2].life == 4)
}

@Test func monstrosityHappensOnceAndLocksBlockers() {
    let game = emptyTable()
    let kraken = put(game, printing(
        "Shipbreaker Kraken", "Creature — Kraken", "{6}{U}{U}",
        text: "{6}{U}{U}: Monstrosity 4.\nWhen this creature becomes monstrous, tap up to four target creatures. Those creatures don't untap during their controllers' untap steps for as long as you control this creature.",
        power: "6", toughness: "6"
    ))
    let victim = put(game, creature("Bear", 2), seat: 1)
    game.apply([.monstrosity(.fixed(4))], controller: 0, source: kraken, x: 0)
    game.resolveStack()
    #expect(permanent(game, kraken)?.counters == 4)
    #expect(permanent(game, victim)?.tapped == true)
    #expect(permanent(game, victim)?.lockedBy == kraken)
    // Podruhé už nic.
    game.apply([.monstrosity(.fixed(4))], controller: 0, source: kraken, x: 0)
    game.resolveStack()
    #expect(permanent(game, kraken)?.counters == 4)
}

@Test func countersPutOnCreatureTriggerPerCounterAndOnOthers() {
    let game = emptyTable()
    let mage = put(game, creature("Fathom Mage", 1, text: "Whenever a +1/+1 counter is put on this creature, you may draw a card."))
    let lord = put(game, creature("Enduring Scalelord", 4, text: "Whenever one or more +1/+1 counters are put on another creature you control, you may put a +1/+1 counter on this creature."))
    let hand = game.players[0].hand.count
    if let index = game.index(of: mage) { game.addCounters(index, 2) }
    game.resolveStack()
    #expect(game.players[0].hand.count == hand + 2)
    #expect(permanent(game, lord)?.counters == 1)
}

@Test func sacrificesTriggerWatchers() {
    let game = emptyTable()
    let merchant = put(game, creature("Merchant of Venom", 2, text: "Whenever a player sacrifices a permanent, put a +1/+1 counter on this creature."))
    let fodder = put(game, creature("Fodder", 1), seat: 1)
    game.sacrifice(fodder)
    game.resolveStack()
    #expect(permanent(game, merchant)?.counters == 1)
    #expect(permanent(game, fodder) == nil)
}

@Test func chargeCountersBecomeMana() {
    let game = emptyTable()
    let relic = put(game, printing("Coalition Relic", "Artifact", "{3}", text: "{T}: Add one mana of any color."))
    game.apply([.namedCounters("charge", .fixed(2), onTarget: false)], controller: 0, source: relic, x: 0)
    game.apply([.manaFromCounters], controller: 0, source: relic, x: 0)
    #expect(game.players[0].floating.count == 2)
    #expect(permanent(game, relic)?.named["charge", default: 0] == 0)
}

@Test func untapCostUntapsTappedCreatures() {
    let game = emptyTable()
    let first = put(game, creature("A", 1))
    let second = put(game, creature("B", 2))
    for id in [first, second] { if let index = game.index(of: id) { game.battlefield[index].tapped = true } }
    let cost: [ExtraCost] = [.untapTapped(PermanentFilter(types: .creature), count: 2)]
    #expect(game.extraPenalty(cost, seat: 0, source: nil) != nil)
    game.payExtra(cost, seat: 0, source: nil)
    #expect(game.battlefield.allSatisfy { !$0.tapped })
    #expect(game.extraPenalty(cost, seat: 0, source: nil) == nil)
}

@Test func brotherhoodDrawsAsManyAsOpponentsDid() {
    let game = emptyTable()
    let hands = game.players.map(\.hand.count)
    game.apply([.opponentsDrawYouMatch], controller: 0, source: nil, x: 0)
    #expect(game.players[0].hand.count == hands[0] + 3)
    for seat in 1...3 { #expect(game.players[seat].hand.count == hands[seat] + 1) }
}

@Test func dyingCreaturePowerIsX() {
    let game = emptyTable()
    let kresh = put(game, printing("Kresh", "Legendary Creature — Lizard", "{R}{G}{B}", text: "", power: "3", toughness: "3"))
    if let index = game.index(of: kresh) { game.cards[game.battlefield[index].card].triggers[.creatureDies] = [.counters(.x, .own)] }
    let big = put(game, creature("Big", 5))
    game.remove(big, to: .graveyard)
    game.resolveStack()
    #expect(permanent(game, kresh)?.counters == 5)
}

@Test func milledThisTurnCanBeReanimated() {
    let game = emptyTable()
    let ogre = creature("Ogre", 5)
    game.cards.append(EngineCard(ogre))
    game.players[1].library.append(game.cards.count - 1)
    game.apply([.mill(.fixed(1))], controller: 0, source: nil, x: 0)
    game.apply([.raiseMilled([.artifact, .creature])], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.contains { $0.controller == 0 && $0.owner == 1 && game.cards[$0.card].name == "Ogre" })
}

// MARK: - Dávka 3

@Test func tocasiasWelcomeDrawsOncePerTurnForCheapCreatures() {
    let game = emptyTable()
    put(game, printings["Tocasia's Welcome"]!)
    let hand = game.players[0].hand.count
    put(game, printing("Big", "Creature — Giant", "{5}", text: "", power: "5", toughness: "5"))
    game.resolveStack()
    #expect(game.players[0].hand.count == hand)
    put(game, printing("Small", "Creature — Bear", "{1}{G}", text: "", power: "2", toughness: "2"))
    game.resolveStack()
    put(game, printing("Small", "Creature — Bear", "{1}{G}", text: "", power: "2", toughness: "2"))
    game.resolveStack()
    #expect(game.players[0].hand.count == hand + 1)
}

@Test func keeperOfTheAccordCatchesUpOnOpponentsEndStep() {
    let game = emptyTable()
    let plains = printing("Plains", "Basic Land — Plains", "", text: "({T}: Add {W}.)")
    game.cards.append(EngineCard(plains))
    game.players[0].library.insert(game.cards.count - 1, at: 0)
    put(game, printings["Keeper of the Accord"]!)
    for _ in 0..<3 { put(game, creature("Bear", 2), seat: 1) }
    for _ in 0..<2 { put(game, printing("Forest", "Basic Land — Forest", "", text: "({T}: Add {G}.)"), seat: 1) }
    game.active = 1
    game.opponentEndStep(1)
    game.resolveStack()
    #expect(game.battlefield.contains { $0.controller == 0 && $0.isToken && game.cards[$0.card].isType("soldier") })
    #expect(game.battlefield.contains { $0.controller == 0 && $0.tapped && game.cards[$0.card].name == "Plains" })
    // Na konci vlastního tahu ani u soupeře, který nemá víc, se nespustí.
    let count = game.battlefield.count
    game.active = 2
    game.opponentEndStep(2)
    game.resolveStack()
    #expect(game.battlefield.count == count)
}

@Test func restorationAngelBlinksOwnCreatureWithEnterTrigger() {
    let game = emptyTable()
    let scout = put(game, creature("Scout", 1, text: "When this creature enters, draw a card."))
    game.resolveStack()
    let hand = game.players[0].hand.count
    var angel = Flicker(filter: .creature, own: true, yourControl: true)
    angel.filter?.excludedSubtypes = ["angel"]
    game.apply([.flicker(angel)], controller: 0, source: nil, x: 0)
    game.resolveStack()
    #expect(permanent(game, scout) == nil)
    #expect(game.battlefield.contains { game.cards[$0.card].name == "Scout" })
    #expect(game.players[0].hand.count == hand + 1)
}

@Test func galepowderMageExilesUntilNextEndStep() {
    let game = emptyTable()
    let wall = put(game, creature("Wall", 4), seat: 1)
    game.apply([.flicker(Flicker(filter: .creature, delayed: true))], controller: 0, source: nil, x: 0)
    #expect(permanent(game, wall) == nil)
    game.returnDelayed()
    #expect(game.battlefield.contains { $0.controller == 1 && game.cards[$0.card].name == "Wall" })
}

@Test func papalymoHitsOnlyOpponentsWhoLostLife() {
    let game = emptyTable()
    let big = put(game, creature("Big", 3), seat: 1)
    let small = put(game, creature("Small", 1), seat: 1)
    let safe = put(game, creature("Safe", 5), seat: 2)
    game.loseLife(1, 1, cause: .lifeLoss)
    game.apply([.edictLostLifeGreatestPower], controller: 0, source: nil, x: 0)
    #expect(permanent(game, big) == nil)
    #expect(permanent(game, small) != nil)
    #expect(permanent(game, safe) != nil)
}

@Test func frontierWarmongerGivesMenaceOnlyToAttackersOfItsOpponents() {
    let game = emptyTable()
    let mine = put(game, creature("Mine", 2))
    let theirs = put(game, creature("Theirs", 2), seat: 1)
    let other = put(game, creature("Other", 2), seat: 2)
    game.battlefield[game.index(of: mine)!].attacking = 1
    game.battlefield[game.index(of: theirs)!].attacking = 0
    game.battlefield[game.index(of: other)!].attacking = 3
    game.apply([.menaceToAttackersOfOpponents], controller: 0, source: nil, x: 0)
    #expect(permanent(game, mine)?.has(.menace) == true)
    #expect(permanent(game, theirs)?.has(.menace) == false)
    #expect(permanent(game, other)?.has(.menace) == true)
}

@Test func sigardasVanguardPicksOneCreaturePerPower() {
    let game = emptyTable()
    let ids = [put(game, creature("A", 2)), put(game, creature("B", 2)), put(game, creature("C", 3))]
    game.apply([.doubleStrikeDistinctPowers], controller: 0, source: nil, x: 0)
    #expect(ids.filter { permanent(game, $0)?.has(.doubleStrike) == true }.count == 2)
    #expect(permanent(game, ids[2])?.has(.doubleStrike) == true)
}

@Test func kindredDiscoveryDrawsForTheChosenType() {
    let game = emptyTable()
    let discovery = put(game, printings["Kindred Discovery"]!)
    #expect(permanent(game, discovery)?.chosenType == "bear")
    let hand = game.players[0].hand.count
    put(game, creature("Bear", 2))
    put(game, creature("Goblin", 2, type: "Creature — Goblin"))
    game.resolveStack()
    #expect(game.players[0].hand.count == hand + 1)
}

// MARK: - Dávka 4

@Test func asLongAsConditionsSwitchKeywordsOnAndOff() {
    let game = emptyTable()
    let druid = put(game, printings["Paradise Druid"]!)
    #expect(permanent(game, druid)?.has(.hexproof) == true)
    game.battlefield[game.index(of: druid)!].tapped = true
    #expect(permanent(game, druid)?.has(.hexproof) == false)

    let dragon = put(game, printings["Shimmer Dragon"]!)
    #expect(permanent(game, dragon)?.has(.hexproof) == false)
    for _ in 0..<4 { put(game, printing("Relic", "Artifact", "{1}", text: "")) }
    #expect(permanent(game, dragon)?.has(.hexproof) == true)

    let lyse = put(game, printings["Lyse Hext"]!)
    #expect(permanent(game, lyse)?.has(.doubleStrike) == false)
    game.players[0].noncreatureCastThisTurn = 2
    game.refreshStatics()
    #expect(permanent(game, lyse)?.has(.doubleStrike) == true)
}

@Test func trostaniGainsLifeEqualToToughness() {
    let game = emptyTable()
    put(game, printings["Trostani, Selesnya's Voice"]!)
    game.resolveStack()
    let life = game.players[0].life
    put(game, printing("Wall", "Creature — Wall", "{2}", text: "", power: "0", toughness: "6"))
    game.resolveStack()
    #expect(game.players[0].life == life + 6)
}

@Test func midnightBansheeShrinksEveryNonblackCreatureForGood() {
    let game = emptyTable()
    let bear = put(game, creature("Bear", 2))
    let shade = put(game, printing("Shade", "Creature — Shade", "{1}{B}", text: "", power: "2", toughness: "2"), seat: 1)
    // Barvy bere engine z dat karty (pole colors); testovací karta je nemá, tak je doplníme.
    game.cards[permanent(game, shade)!.card].colors = ManaBit.black
    game.apply([.minusCounterNonColor(ManaBit.black)], controller: 0, source: nil, x: 0)
    #expect(permanent(game, bear)?.counters == -1)
    #expect(permanent(game, shade)?.counters == 0)
}

@Test func chosenTypeLordBoostsOnlyThatType() {
    let game = emptyTable()
    put(game, printing("Banner", "Artifact", "{2}", text: "As this artifact enters, choose a creature type.\nCreatures you control of the chosen type get +1/+1."))
    let bear = put(game, creature("Bear", 2))
    let goblin = put(game, creature("Goblin", 2, type: "Creature — Goblin"))
    #expect(permanent(game, bear)?.power == 3)
    #expect(permanent(game, goblin)?.power == 2)
}

// MARK: - Modern: „~ costs {N} less“

@Test func selfCostReductionsReadConditionsExactly() {
    let journeymage = EngineCard(printing("Journeymage", "Creature — Human Wizard", "{4}{U}", text: "This spell costs {1} less to cast if you control a Wizard.", power: "3", toughness: "2"))
    #expect(journeymage.support == .full)
    let flyer = EngineCard(printing("Skyrider", "Creature — Bird", "{4}{U}", text: "This spell costs {2} less to cast if you control a creature with flying.", power: "3", toughness: "3"))
    let game = emptyTable()
    #expect(game.selfReduction(0, journeymage) == 0)
    put(game, creature("Wizard", 1, type: "Creature — Human Wizard"))
    #expect(game.selfReduction(0, journeymage) == 1)
    #expect(game.selfReduction(0, flyer) == 0)
    put(game, creature("Bird", 1, text: "Flying", type: "Creature — Bird"))
    #expect(game.selfReduction(0, flyer) == 2)

    let colossus = EngineCard(printing("Colossus", "Creature — Giant", "{7}", text: "This spell costs {X} less to cast, where X is the greatest power among creatures you control.", power: "7", toughness: "7"))
    put(game, creature("Ogre", 5, type: "Creature — Ogre"))
    #expect(game.selfReduction(0, colossus) == 5)
    let disciple = EngineCard(printing("Disciple", "Creature — Human", "{4}{B}{B}", text: "This spell costs {X} less to cast, where X is your devotion to black.", power: "4", toughness: "4"))
    put(game, printing("Shade", "Creature — Shade", "{B}{B}", text: "", power: "1", toughness: "1"))
    #expect(game.selfReduction(0, disciple) == 2)
}

@Test func shieldCounterReplacesDamageOrDestructionOnce() {
    let game = emptyTable()
    let guardian = put(game, creature("Guardian", 2, text: "This creature enters with a shield counter on it."))
    #expect(permanent(game, guardian)?.named["shield"] == 1)
    game.dealDamage(guardian, 5)
    #expect(permanent(game, guardian)?.damage == 0 && permanent(game, guardian)?.named["shield", default: 0] == 0)
    game.dealDamage(guardian, 5)
    game.checkState()
    #expect(permanent(game, guardian) == nil)

    let knight = put(game, creature("Knight", 2, text: "This creature enters with a shield counter on it."))
    #expect(game.destroy(knight) == false)
    #expect(game.destroy(knight) == true)

    let ghost = put(game, creature("Ghost", 3, text: "This creature enters with a -1/-1 counter on it."))
    #expect(permanent(game, ghost)?.power == 2)
}

@Test func controlConditionCountsOthersOnlyWhenAsked() {
    let game = emptyTable()
    let golem = put(game, printing("Golem", "Artifact Creature — Golem", "{3}", text: "This creature gets +2/+2 as long as you control another artifact.", power: "1", toughness: "1"))
    #expect(permanent(game, golem)?.power == 1)
    put(game, printing("Relic", "Artifact", "{1}", text: ""))
    #expect(permanent(game, golem)?.power == 3)
    let scout = put(game, creature("Scout", 1, text: "This creature gets +1/+1 as long as you control a Plains."))
    #expect(permanent(game, scout)?.power == 1)
    put(game, printing("Plains", "Basic Land — Plains", "", text: "({T}: Add {W}.)"))
    #expect(permanent(game, scout)?.power == 2)
}

// MARK: - Modern: „during your turn“, „can't attack unless“, lordi s barvou

@Test func duringYourTurnAndAttackConditions() {
    let game = emptyTable()
    game.active = 0
    let duelist = put(game, creature("Duelist", 2, text: "During your turn, this creature has first strike."))
    game.refreshStatics()
    #expect(permanent(game, duelist)?.has(.firstStrike) == true)
    game.active = 1
    game.refreshStatics()
    #expect(permanent(game, duelist)?.has(.firstStrike) == false)

    let golem = put(game, creature("Golem", 3, text: "This creature can't attack unless you control another artifact.", type: "Artifact Creature — Golem"))
    #expect(permanent(game, golem)?.attackLocked == true)
    put(game, printing("Relic", "Artifact", "{1}", text: ""))
    #expect(permanent(game, golem)?.attackLocked == false)

    let wall = put(game, creature("Statue", 4, text: "This creature can't attack or block."))
    #expect(permanent(game, wall)?.pacified == true)
}

@Test func coloredAndLegendaryLordsBoostOnlyTheirCreatures() {
    let game = emptyTable()
    put(game, printing("Banner", "Enchantment", "{2}", text: "White creatures you control get +1/+1."))
    let knight = put(game, printing("Knight", "Creature — Knight", "{W}", text: "", power: "2", toughness: "2"))
    game.cards[permanent(game, knight)!.card].colors = ManaBit.white
    let bear = put(game, creature("Bear", 2))
    game.refreshStatics()
    #expect(permanent(game, knight)?.power == 3)
    #expect(permanent(game, bear)?.power == 2)
    // „Have first strike and equip abilities … cost less“: druhou část engine neumí, věta zůstane nepřečtená.
    let captain = EngineCard(printing("Captain", "Creature — Human", "{2}", text: "Creatures you control have first strike and equip abilities you activate cost {1} less to activate.", power: "2", toughness: "2"))
    #expect(captain.support != .full)
}

@Test func equippedConditionTurnsBonusOn() {
    let game = emptyTable()
    let squire = put(game, creature("Squire", 1, text: "As long as this creature is equipped, it gets +1/+1 and has first strike."))
    #expect(permanent(game, squire)?.power == 1)
    let sword = put(game, printing("Sword", "Artifact — Equipment", "{1}", text: "Equip {1}"))
    game.battlefield[game.index(of: sword)!].attachedTo = squire
    game.refreshStatics()
    #expect(permanent(game, squire)?.power == 2)
    #expect(permanent(game, squire)?.has(.firstStrike) == true)
}

@Test func karooReturnsAnUntappedLandOrIsSacrificed() {
    let game = emptyTable()
    let atoll = put(game, printings["Coral Atoll"]!)
    game.resolveStack()
    #expect(permanent(game, atoll) == nil)
    let island = put(game, printing("Island", "Basic Land — Island", "", text: "({T}: Add {U}.)"))
    let second = put(game, printings["Coral Atoll"]!)
    game.resolveStack()
    #expect(permanent(game, second) != nil)
    #expect(permanent(game, island) == nil)
    #expect(game.players[0].hand.contains { game.cards[$0].name == "Island" })
}
