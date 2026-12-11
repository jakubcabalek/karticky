import Foundation
import Testing
@testable import KartickyCore

// Pravidlové testy mechanik, které engine dřív neuměl (s pevně postaveným stavem hry).
// Odkazy „CR“ jsou na Comprehensive Rules z 6. 11. 2026.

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

private func onBattlefield(_ game: EngineGame, _ name: String, seat: Int = 0) -> Bool {
    game.battlefield.contains { $0.controller == seat && game.cards[$0.card].name == name }
}

// MARK: - Impulse a kouzla z vršku knihovny

@Test func impulseTextsAreRead() {
    let stage = model("Sorcery", "{2}{R}", "Exile the top two cards of your library. Until the end of your next turn, you may play those cards.")
    #expect(stage.modes == [[.impulse(.fixed(2), .nextTurn, spellsOnly: false, free: false)]])
    #expect(stage.support == .full)
    let siege = model("Creature — Human", "{1}{R}", "At the beginning of your upkeep, exile the top card of your library. You may play that card this turn.", power: "2", toughness: "2")
    #expect(siege.triggers[.upkeep] == [.impulse(.fixed(1), .thisTurn, spellsOnly: false, free: false)])
    let desire = model("Sorcery", "{4}{U}{U}", "Shuffle your library. Then exile the top card of your library. Until end of turn, you may play that card without paying its mana cost.")
    #expect(desire.modes.first?.contains(.impulse(.fixed(1), .thisTurn, spellsOnly: false, free: true)) == true)
    let rassilon = model("Creature — Time Lord", "{3}{B}{R}", "At the beginning of your upkeep, you lose 2 life and exile the top card of your library. You may play that card for as long as it remains exiled.", power: "4", toughness: "4")
    #expect(rassilon.triggers[.upkeep]?.contains(.impulse(.fixed(1), .whileExiled, spellsOnly: false, free: false)) == true)
    let commune = model("Instant", "{X}{R}{R}", "Exile the top X cards of your library. Until the end of your next turn, you may play those cards.")
    #expect(commune.modes == [[.impulse(.x, .nextTurn, spellsOnly: false, free: false)]])
    #expect(commune.isDraw)
    // Omezení podle hodnoty (Epic Experiment) engine dál bere jako jednu kartu navíc.
    let experiment = model("Sorcery", "{X}{U}{R}", "Exile the top X cards of your library. You may cast instant and sorcery spells with mana value X or less from among them without paying their mana costs. Then put all cards exiled this way that weren't cast into your graveyard.")
    #expect(experiment.modes == [[.draw(.fixed(1))]])
}

@Test func castFromTopTextsAreRead() {
    let forge = model("Artifact", "{4}", "You may look at the top card of your library any time.\nYou may cast artifact spells and colorless spells from the top of your library.\n{T}, Pay 2 life: Exile the top card of your library.")
    #expect(forge.castFromTop == TopCast(types: .artifact, colorless: true))
    let melek = model("Legendary Creature — Weird", "{4}{U}{R}", "You may look at the top card of your library any time.\nYou may cast instant and sorcery spells from the top of your library.", power: "2", toughness: "4")
    #expect(melek.castFromTop == TopCast(types: [.instant, .sorcery]))
    #expect(melek.unread.isEmpty)
    let mihail = model("Legendary Creature — Merfolk Pirate", "{1}{U}{U}", "You may look at the top card of your library any time.\nYou may cast Merfolk spells from the top of your library.", power: "3", toughness: "3")
    #expect(mihail.castFromTop == TopCast(subtypes: ["merfolk"]))
    let multiverse = model("Enchantment", "{6}{U}{U}", "You may play lands and cast spells from the top of your library.")
    #expect(multiverse.castFromTop == TopCast())
    #expect(multiverse.landsFromLibrary)
    // Nebytostní a barevné filtry engine nezná: věta zůstane nepřečtená, ne špatně přečtená.
    #expect(model("Enchantment", "{2}{U}", "You may cast noncreature spells from the top of your library.").castFromTop == nil)
}

@Test func impulseExilesTopCardsAndLandUsesLandDrop() {
    let game = table()
    let land = add(game, forest)
    game.players[0].library.append(land)
    let before = game.players[0].library.count
    game.apply([.impulse(.fixed(1), .thisTurn, spellsOnly: false, free: false)], controller: 0, source: nil, x: 0)
    #expect(game.players[0].library.count == before - 1)
    #expect(game.players[0].playable.map(\.card) == [land])
    #expect(!game.players[0].hand.contains(land))

    // CR 305.2: země z exilu se hraje jako normální zahrání země.
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].playable.isEmpty)
    #expect(game.players[0].landsPlayed == 1)
    #expect(game.battlefield.contains { $0.card == land && $0.controller == 0 })
}

@Test func impulseSpellsOnlyCannotPlayLand() {
    let game = table()
    let land = add(game, forest)
    game.players[0].library.append(land)
    game.apply([.impulse(.fixed(1), .thisTurn, spellsOnly: true, free: false)], controller: 0, source: nil, x: 0)
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].playable.map(\.card) == [land])
    #expect(game.players[0].landsPlayed == 0)
}

@Test func impulseCardIsCastAndPaidFromExile() {
    let game = table()
    put(game, forest)
    put(game, forest)
    let creature = add(game, bear)
    game.players[0].library.append(creature)
    game.apply([.impulse(.fixed(1), .nextTurn, spellsOnly: false, free: false)], controller: 0, source: nil, x: 0)
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].playable.isEmpty)
    #expect(game.battlefield.contains { $0.card == creature })
    let untappedLands = game.battlefield.filter { $0.controller == 0 && $0.types.contains(.land) && !$0.tapped }
    #expect(untappedLands.isEmpty)
}

@Test func freeImpulseNeedsNoMana() {
    let game = table()
    let creature = add(game, bear)
    game.players[0].library.append(creature)
    game.apply([.impulse(.fixed(1), .thisTurn, spellsOnly: false, free: true)], controller: 0, source: nil, x: 0)
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.battlefield.contains { $0.card == creature })
}

@Test func impulseWindowsExpire() {
    let game = table()
    // Drahá karta, kterou nikdo nezaplatí: test sleduje jen, kdy propadne.
    let titan = add(game, card("Titan", "Creature — Giant", "{20}", power: "20", toughness: "20"))
    game.players[0].library += [titan, titan, titan]
    game.players[0].turns = 1
    game.apply([.impulse(.fixed(1), .thisTurn, spellsOnly: false, free: false)], controller: 0, source: nil, x: 0)
    game.apply([.impulse(.fixed(1), .nextTurn, spellsOnly: false, free: false)], controller: 0, source: nil, x: 0)
    game.apply([.impulse(.fixed(1), .whileExiled, spellsOnly: false, free: false)], controller: 0, source: nil, x: 0)
    #expect(game.players[0].playable.map(\.window) == [.thisTurn, .nextTurn, .whileExiled])

    game.active = 0
    game.finishTurn(0, from: .postcombatMain)
    #expect(game.players[0].playable.map(\.window) == [.nextTurn, .whileExiled])
    // Tah soupeře: „until the end of your next turn“ pořád platí.
    game.active = 1
    game.finishTurn(1, from: .postcombatMain)
    #expect(game.players[0].playable.map(\.window) == [.nextTurn, .whileExiled])
    // Konec mého dalšího tahu: propadne.
    game.active = 0
    game.players[0].turns = 2
    game.finishTurn(0, from: .postcombatMain)
    #expect(game.players[0].playable.map(\.window) == [.whileExiled])
}

@Test func castsAllowedSpellsFromTopOfLibrary() {
    let game = table()
    put(game, card("Mystic Forge", "Artifact", "{4}", text: "You may cast artifact spells and colorless spells from the top of your library."))
    put(game, forest)
    put(game, forest)
    let bauble = add(game, card("Mind Stone", "Artifact", "{2}", text: "{T}: Add {C}."))
    let creature = add(game, bear)
    game.players[0].library += [creature, bauble]
    game.active = 0
    game.mainPhase(0, precombat: true)
    // Artefakt z vršku jde seslat, medvěd pod ním už ne (není artefakt ani bezbarvý).
    #expect(game.battlefield.contains { $0.card == bauble })
    #expect(!game.battlefield.contains { $0.card == creature })
    #expect(game.players[0].library.last == creature)
}

// MARK: - Kopie kouzel (CR 707.10, storm 702.40)

private let divination = card("Divination", "Sorcery", "{2}{U}", text: "Draw two cards.")
private let reverberate = card("Reverberate", "Instant", "{R}{R}", text: "Copy target instant or sorcery spell. You may choose new targets for the copy.")

@Test func copyTextsAreRead() {
    #expect(EngineCard(reverberate).modes == [[.copySpell(1, own: true)]])
    #expect(EngineCard(reverberate).support == .full)
    let venser = parseEffects("copy target instant or sorcery spell an opponent controls twice. you may choose new targets for the copies.")
    #expect(venser == [.copySpell(2, own: false)])
    let swarm = model("Creature — Insect", "{6}{U}", "Flying\nWhenever you cast an instant or sorcery spell, you may copy that spell. You may choose new targets for the copy.", power: "6", toughness: "6")
    #expect(swarm.triggers[.cast] == [.copySpell(1, own: true)])
    #expect(swarm.castOnly == [.instant, .sorcery])
    let staff = model("Artifact", "{4}", "{7}, {T}: Copy target instant or sorcery spell you control. You may choose new targets for the copy.")
    #expect(staff.activated.first?.effects == [.copySpell(1, own: true)])
    var grapeshot = card("Grapeshot", "Sorcery", "{1}{R}", text: "Grapeshot deals 1 damage to any target.\nStorm")
    grapeshot = CardPrinting(json: grapeshot.json.merging(["keywords": .array([.string("Storm")])]) { $1 })
    #expect(EngineCard(grapeshot).storm)
}

@Test func castTriggerCopiesSpellButCopyIsNotCast() {
    let game = table()
    put(game, card("Swarm Intelligence", "Enchantment", "{6}{U}", text: "Whenever you cast an instant or sorcery spell, you may copy that spell. You may choose new targets for the copy."))
    for _ in 0..<3 { put(game, card("Island", "Basic Land — Island", text: "({T}: Add {U}.)")) }
    let spell = add(game, divination)
    game.players[0].hand = [spell]
    let library = game.players[0].library.count
    game.cast(0, card: spell, handIndex: 0, commanderSlot: nil)
    // Originál i kopie lízly po dvou.
    #expect(game.players[0].library.count == library - 4)
    // CR 707.10: kopie se neseslala (jedno seslání), CR 707.10a: do hřbitova jde jen originál.
    #expect(game.players[0].spellsCast == 1)
    #expect(game.players[0].graveyard.filter { $0 == spell }.count == 1)
    #expect(game.stack.isEmpty)
}

@Test func stormCopiesForEachEarlierSpellThisTurn() {
    let game = table()
    let drain = add(game, card("Drain", "Sorcery", "", text: "Each opponent loses 1 life."))
    game.cards[drain].storm = true
    let filler = add(game, card("Filler", "Sorcery", "", text: "Each opponent loses 1 life."))
    game.players[0].hand = [filler, filler, drain]
    game.cast(0, card: filler, handIndex: 0, commanderSlot: nil)
    game.cast(0, card: filler, handIndex: 0, commanderSlot: nil)
    let before = game.players[1].life
    game.cast(0, card: drain, handIndex: 0, commanderSlot: nil)
    // Dvě kouzla před ním = dvě kopie + originál.
    #expect(game.players[1].life == before - 3)
    #expect(game.spellsThisTurn == 3)
}

@Test func reverberateCopiesOwnSpellInResponse() {
    let game = table()
    game.planning = false
    for _ in 0..<5 { put(game, card("Volcano", "Land", text: "{T}: Add {U} or {R}.")) }
    let spell = add(game, divination)
    let copy = add(game, reverberate)
    game.players[0].hand = [spell, copy]
    let library = game.players[0].library.count
    game.cast(0, card: spell, handIndex: 0, commanderSlot: nil)
    #expect(game.players[0].library.count == library - 4)
    #expect(game.players[0].hand.filter { $0 == copy }.isEmpty)
    #expect(game.players[0].graveyard.contains(copy))
}

@Test func copySpellIsNotCastWithEmptyStack() {
    let game = table()
    for _ in 0..<3 { put(game, card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)")) }
    let copy = add(game, reverberate)
    game.players[0].hand = [copy]
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].hand == [copy])
}
