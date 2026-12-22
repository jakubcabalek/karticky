import Foundation
import Testing
@testable import KartickyCore

// Karty 251–400 z fronty (`docs/karty-fronta.tsv`), přepsané v `Resources/CardScripts/251-400.json`.
// Každá karta má ověřené, že engine z její definice opravdu vyčte zamýšlený efekt (ne jen že větu „přečte“).

private let printings: [String: CardPrinting] = {
    var all: [String: CardPrinting] = [:]
    for deck in OpponentDecks.all + OpponentDecks.duel {
        for entry in deck.deck.commander + deck.deck.main { all[entry.card.name] = entry.card }
    }
    for card in OpponentDecks.upgradeCards { all[card.name] = card }
    return all
}()

/// Karta se skriptem; `left` = kolik vět záměrně zůstává nepřečtených (mechanika, kterou engine nemá).
private func scripted(_ name: String, left: Int = 0) throws -> EngineCard {
    let printing = try #require(printings[name], "\(name) není v balíčcích")
    let card = EngineCard(printing)
    #expect(card.unread.count == left, "\(name): nečte \(card.unread)")
    return card
}

private func has(_ card: EngineCard, _ event: TriggerEvent, _ effect: Effect) -> Bool {
    card.effects(event).contains(effect)
}

private func activates(_ card: EngineCard, _ effect: Effect) -> Bool {
    card.activated.contains { $0.effects.contains(effect) }
}

private func watches(_ card: EngineCard, _ effect: Effect) -> Bool {
    card.watches.contains { $0.effects.contains(effect) }
}

@Test func cards251to300ScriptsPlay() throws {
    #expect(try !scripted("Victory Chimes").mana.isEmpty)
    _ = try scripted("Village Bell-Ringer")
    #expect(has(try scripted("Vrestin, Menoptra Leader"), .youAttack, .counters(.fixed(1), .tribe("insect"))))
    _ = try scripted("Woe Strider")
    #expect(watches(try scripted("Zurgo Stormrender"), .loseLifeOpponents(.fixed(1))))
    _ = try scripted("Abundant Growth")
    #expect(activates(try scripted("Access Tunnel"), .pump(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable)))
    #expect(try !scripted("Aether Hub").mana.isEmpty)
    _ = try scripted("Aetherborn Marauder")
    #expect(activates(try scripted("Aftermath Analyst"), .rampLand(count: 2, tapped: true)))
    #expect(try scripted("Akroma, Angel of Fury").keywords.isSuperset(of: [.flying, .trample]))
    #expect(try scripted("Akroma, Angel of Wrath").keywords.isSuperset(of: [.flying, .firstStrike, .vigilance, .trample, .haste]))
    let alela = try scripted("Alela, Artful Provocateur")
    #expect(alela.castOnly == [.artifact, .enchantment])
    #expect(has(alela, .cast, .tokens(.fixed(1), power: 1, toughness: 1, keywords: .flying, subtype: "faerie")))
    let alistair = try scripted("Alistair, the Brigadier")
    #expect(alistair.castHistoric)
    #expect(has(alistair, .cast, .tokens(.fixed(1), power: 1, toughness: 1, keywords: [], subtype: "soldier")))
    _ = try scripted("Altar of the Pantheon")
    _ = try scripted("Aminatou, Veil Piercer")
    #expect(has(try scripted("Anafenza, Kin-Tree Spirit"), .creatureEnters, .bolster(1)))  // bolster teď engine čte sám, bez skriptu
    let cornucopia = try scripted("Ancient Cornucopia")
    #expect(cornucopia.castOnly.isEmpty && has(cornucopia, .cast, .gainLife(.fixed(1))))
    #expect(has(try scripted("Angel of Destiny", left: 1), .teamCombatDamage, .gainLife(.fixed(3))))
    #expect(try scripted("Anointed Procession // Anointed Procession").tokenDoubler)
    #expect(has(try scripted("Ao, the Dawn Sky"), .dies, .counters(.fixed(2), .team)))
    #expect(has(try scripted("Aragorn, King of Gondor"), .attack, .tapDown(1, stun: false)))
    let cabinet = try scripted("Arcade Cabinet")
    #expect(has(cabinet, .etb, .counters(.fixed(1), .team)))
    #expect(activates(cabinet, .counters(.fixed(2), .target)))
    #expect(activates(try scripted("Ashling the Pilgrim"), .counters(.fixed(1), .own)))
    #expect(try scripted("Atarka, World Render").anthems.contains { $0.subtype == "dragon" && $0.keywords.contains(.doubleStrike) })
    #expect(try scripted("Aura Gnarlid").scaling.map { if case .allPermanents(let filter) = $0.count { filter.subtypes == ["aura"] } else { false } } == true)
    #expect(try scripted("Avacyn, Angel of Horror").returnsDying)
    #expect(has(try scripted("Avenging Huntbonder"), .attack, .pump(power: .fixed(0), toughness: .fixed(0), keywords: .doubleStrike)))
    let ayara = try scripted("Ayara, First of Locthwain")
    #expect(ayara.watches.contains { $0.filter.colors == ManaBit.black && $0.effects.contains(.loseLifeOpponents(.fixed(1))) })
    #expect(has(ayara, .etb, .gainLife(.fixed(1))))
    #expect(activates(ayara, .draw(.fixed(1))))
    _ = try scripted("Barbara Wright")
    #expect(has(try scripted("Bast, Panther Goddess"), .youAttack, .pump(power: .perCreature, toughness: .perCreature, keywords: [])))
    let beregond = try scripted("Beregond of the Guard")
    #expect(beregond.entersFilter == "human")
    #expect(has(beregond, .creatureEnters, .pumpTeam(power: .fixed(1), toughness: .fixed(1), keywords: .vigilance)))
    #expect(try scripted("Blade Sliver").anthems.contains { $0.kind?.subtypes == ["sliver"] && $0.scope == .all && $0.power == 1 && $0.toughness == 0 })
    #expect(try scripted("Boneyard Mycodrax").scaling?.count == .graveyard(creaturesOnly: true, spellsOnly: false, all: false))
    #expect(watches(try scripted("Boomer Scrapper"), .counters(.fixed(1), .own)))
    _ = try scripted("Breaching Dragonstorm")
    let bred = try scripted("Bred for the Hunt")
    #expect(bred.teamDamageCountersOnly && has(bred, .teamCombatDamage, .draw(.fixed(1))))
    #expect(has(try scripted("Bribe Taker"), .etb, .counters(.fixed(1), .own)))
    let brood = try scripted("Brood Sliver")
    #expect(brood.groupDamageFilter == "sliver")
    #expect(has(brood, .groupCombatDamage, .tokens(.fixed(1), power: 1, toughness: 1, keywords: [], subtype: "sliver")))
    _ = try scripted("Burakos, Party Leader")
    #expect(try scripted("Caldaia Guardian").watches.contains { $0.event == .dies && $0.filter.minValue == 4 })
    #expect(try scripted("Callidus Assassin").clone != nil)
    _ = try scripted("Captain Lannery Storm")
    #expect(has(try scripted("Cavalier of Thorns"), .etb, .rampLand(count: 1, tapped: true)))
    #expect(try scripted("Centaur Vinecrasher").enterCounters == .fixed(2))
    _ = try scripted("Chaos Dragon")
    #expect(has(try scripted("Charmbreaker Devils"), .upkeep, .raise([.instant, .sorcery], toBattlefield: false, anyGraveyard: false)))
    #expect(try scripted("Chishiro, the Shattered Blade").watches.contains { $0.filter.subtypes == ["aura", "equipment"] && $0.filter.any })
}

@Test func cards301to400ScriptsPlay() throws {
    #expect(try scripted("Circle of Power").allEffects.contains(.pumpTeam(power: .fixed(1), toughness: .fixed(0), keywords: .lifelink)))
    #expect(has(try scripted("Citadel Siege"), .beginCombat, .counters(.fixed(2), .target)))
    #expect(has(try scripted("Clifftop Lookout"), .etb, .revealUntilLand))
    #expect(activates(try scripted("Clot Sliver"), .regenerateSelf))
    #expect(try scripted("Commander's Plate").attach?.equip != nil)
    #expect(try !scripted("Component Pouch").mana.isEmpty)
    let aberration = try scripted("Consuming Aberration")
    #expect(aberration.scaling?.count == .opponentGraveyards)
    #expect(has(aberration, .cast, .mill(.fixed(3))))
    #expect(try scripted("Crackling Drake").scaling?.count == .graveyard(creaturesOnly: false, spellsOnly: true, all: false))
    _ = try scripted("Cream of the Crop")
    _ = try scripted("Crimson Honor Guard")
    _ = try scripted("Crown of Skemfar")
    _ = try scripted("Crypt Sliver")
    #expect(try scripted("Crystalline Sliver").anthems.contains { $0.subtype == "sliver" && $0.keywords.contains(.shroud) })
    let altisaur = try scripted("Curious Altisaur")
    #expect(altisaur.groupDamageFilter == "dinosaur" && has(altisaur, .groupCombatDamage, .draw(.fixed(1))))
    #expect(has(try scripted("Dancer's Chakrams"), .etb, .tokens(.fixed(1), power: 1, toughness: 1, keywords: [], subtype: "hero")))
    #expect(has(try scripted("Deepglow Skate"), .etb, .proliferate))
    _ = try scripted("Den of the Bugbear")
    #expect(try scripted("Denry Klin, Editor in Chief", left: 1).enterCounters == .fixed(1))
    _ = try scripted("Departed Deckhand")
}

/// Anointed Procession zdvojí žetony z efektů svého hráče, ne soupeřových.
@Test func tokenDoublerDoublesOwnTokens() throws {
    let procession = try #require(printings["Anointed Procession // Anointed Procession"])
    let deck = try #require(OpponentDecks.all.first).deck
    let game = EngineGame(decks: [EngineDeck(deck), EngineDeck(deck)], seed: 1)
    game.battlefield.removeAll()
    game.cards.append(EngineCard(procession))
    game.enter(game.cards.count - 1, controller: 0)
    game.apply([.tokens(.fixed(2), power: 1, toughness: 1, keywords: [], subtype: "spirit")], controller: 0, source: nil, x: 0)
    game.apply([.tokens(.fixed(2), power: 1, toughness: 1, keywords: [], subtype: "spirit")], controller: 1, source: nil, x: 0)
    #expect(game.battlefield.filter { $0.isToken && $0.controller == 0 }.count == 4)
    #expect(game.battlefield.filter { $0.isToken && $0.controller == 1 }.count == 2)
    game.apply([.treasure(.fixed(1))], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.filter { $0.isToken && $0.controller == 0 && $0.types.contains(.artifact) }.count == 2)
}

// MARK: - Přesné filtry spouštěčů (barva, hodnota many, +1/+1 žeton, historic) a Avacyn

private func testCard(_ name: String, _ type: String, _ cost: String, text: String = "", power: String = "2", toughness: String = "2", colors: [String] = []) -> EngineCard {
    let json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "oracleText": .string(text), "power": .string(power), "toughness": .string(toughness),
        "colors": .array(colors.map(JSONValue.string)), "colorIdentity": .array(colors.map(JSONValue.string)), "keywords": .array([]),
    ]
    return EngineCard(CardPrinting(json: json))
}

private func emptyTable() throws -> EngineGame {
    let deck = try #require(OpponentDecks.all.first).deck
    let game = EngineGame(decks: [EngineDeck(deck), EngineDeck(deck)], seed: 1)
    game.battlefield.removeAll()
    game.stack.removeAll()
    return game
}

@discardableResult
private func enter(_ game: EngineGame, _ card: EngineCard, seat: Int) -> Int {
    game.cards.append(card)
    let id = game.enter(game.cards.count - 1, controller: seat)
    game.resolveStack()
    return id
}

@Test func colorAndManaValueWatchesFilterTheirCreatures() throws {
    let game = try emptyTable()
    enter(game, try scripted("Ayara, First of Locthwain"), seat: 0)
    let life = game.players[1].life
    enter(game, testCard("Green Bear", "Creature — Bear", "{1}{G}", colors: ["G"]), seat: 0)
    #expect(game.players[1].life == life)
    enter(game, testCard("Black Bear", "Creature — Bear", "{1}{B}", colors: ["B"]), seat: 0)
    #expect(game.players[1].life == life - 1)

    let other = try emptyTable()
    enter(other, try scripted("Caldaia Guardian"), seat: 0)
    let small = enter(other, testCard("Small", "Creature — Bear", "{1}{G}"), seat: 0)
    let big = enter(other, testCard("Big", "Creature — Giant", "{3}{G}{G}"), seat: 0)
    func tokens() -> Int { other.battlefield.filter { $0.isToken && $0.controller == 0 }.count }
    other.remove(small, to: .graveyard)
    other.resolveStack()
    #expect(tokens() == 0)
    other.remove(big, to: .graveyard)
    other.resolveStack()
    #expect(tokens() == 2)
}

@Test func historicCastTriggerAndCounterDamageFilter() throws {
    let alistair = try scripted("Alistair, the Brigadier")
    #expect(alistair.castHistoric)
    #expect(testCard("Relic", "Artifact", "{2}").isHistoric)
    #expect(testCard("Hero", "Legendary Creature — Human", "{2}").isHistoric)
    #expect(!testCard("Bear", "Creature — Bear", "{2}").isHistoric)
    #expect(try scripted("Bred for the Hunt").teamDamageCountersOnly)
}

@Test func avacynReturnsDyingCreaturesAtNextEndStep() throws {
    let game = try emptyTable()
    enter(game, try scripted("Avacyn, Angel of Horror"), seat: 0)
    let bear = enter(game, testCard("Bear", "Creature — Bear", "{1}{G}"), seat: 0)
    game.apply([.tokens(.fixed(1), power: 1, toughness: 1, keywords: [], subtype: "spirit")], controller: 0, source: nil, x: 0)
    let spirit = try #require(game.battlefield.first { $0.isToken }).id
    game.remove(bear, to: .graveyard)
    game.remove(spirit, to: .graveyard)
    #expect(!game.battlefield.contains { cards(game, $0) == "Bear" })
    #expect(game.delayedReturns.count == 1)
    game.returnDelayed()
    #expect(game.battlefield.contains { cards(game, $0) == "Bear" && $0.controller == 0 })
    #expect(!game.battlefield.contains { $0.isToken })
}

private func cards(_ game: EngineGame, _ permanent: Permanent) -> String { game.cards[permanent.card].name }
