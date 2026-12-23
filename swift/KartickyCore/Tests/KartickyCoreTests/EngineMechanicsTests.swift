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

// MARK: - Lícem dolů: morph, megamorph, disguise, manifest, cloak (CR 708, 702.37, 702.168, 701.40, 701.58, 701.62)

private let colossus = card("Krosan Colossus", "Creature — Beast", "{6}{G}{G}{G}", text: "Morph {6}{G}{G} (You may cast this card face down as a 2/2 creature for {3}. Turn it face up any time for its morph cost.)", power: "9", toughness: "9")
private let dragonslayer = card("Hidden Dragonslayer", "Creature — Human Warrior", "{1}{W}", text: "Lifelink\nMegamorph {2}{W} (You may cast this card face down as a 2/2 creature for {3}. Turn it face up any time for its megamorph cost and put a +1/+1 counter on it.)\nWhen this creature is turned face up, destroy target creature with power 4 or greater an opponent controls.", power: "2", toughness: "1")
private let plains = card("Plains", "Basic Land — Plains", text: "({T}: Add {W}.)")

@Test func faceDownTextsAreRead() {
    let angel = model("Creature — Angel", "{4}{W}{W}", "Flying\nWhenever this creature deals damage, you gain that much life.\nMorph {2}{W}{W} (You may cast this card face down as a 2/2 creature for {3}. Turn it face up any time for its morph cost.)", power: "4", toughness: "5")
    #expect(angel.morph == EngineCost("{2}{W}{W}"))
    #expect(!angel.megamorph)
    let slayer = EngineCard(dragonslayer)
    #expect(slayer.megamorph)
    #expect(slayer.morph == EngineCost("{2}{W}"))
    #expect(slayer.triggers[.turnedFaceUp]?.isEmpty == false)
    #expect(slayer.unread.isEmpty)
    let gardener = model("Creature — Dryad", "{3}{G}", "Disguise {G} (You may cast this card face down for {3} as a 2/2 creature with ward {2}. Turn it face up any time for its disguise cost.)\nWhen this creature is turned face up, search your library for a land card with a basic land type, reveal it, put it into your hand, then shuffle.", power: "2", toughness: "2")
    #expect(gardener.disguise)
    #expect(gardener.triggers[.turnedFaceUp] == [.landToHand(1)])
    let whisperwood = model("Creature — Elemental", "{3}{G}{G}", "At the beginning of your end step, manifest the top card of your library. (Put it onto the battlefield face down as a 2/2 creature. Turn it face up any time for its mana cost if it's a creature card.)", power: "4", toughness: "4")
    #expect(whisperwood.triggers[.endStep] == [.manifest(.fixed(1), dread: false, cloak: false)])
    let pipes = model("Enchantment", "{1}{U}", "When this enchantment enters, manifest dread twice.")
    #expect(pipes.triggers[.etb] == [.manifest(.fixed(2), dread: true, cloak: false)])
    let veiled = parseEffects("cloak the top card of your library.")
    #expect(veiled == [.manifest(.fixed(1), dread: false, cloak: true)])
}

@Test func castsMorphFaceDownWhenCardIsTooExpensive() {
    let game = table()
    for _ in 0..<3 { put(game, forest) }
    let beast = add(game, colossus)
    game.players[0].hand = [beast]
    game.active = 0
    game.mainPhase(0, precombat: true)
    // CR 708.4: lícem dolů za {3}, na bojišti bezejmenná 2/2 bez schopností.
    let permanent = game.battlefield.first { $0.printed == beast }
    #expect(permanent?.faceDown == true)
    #expect(permanent?.power == 2 && permanent?.toughness == 2)
    #expect(permanent.map { game.cards[$0.card].name } == "Karta lícem dolů")
    #expect(permanent?.upCost == EngineCost("{6}{G}{G}"))
    #expect(game.players[0].hand.isEmpty)
}

@Test func megamorphTurnsFaceUpWithCounterAndTrigger() {
    let game = table()
    for _ in 0..<3 { put(game, plains) }
    let slayer = add(game, dragonslayer)
    let id = game.enterFaceDown(slayer, controller: 0, upCost: game.cards[slayer].morph, megamorph: true, ward: false)
    let giant = put(game, card("Giant", "Creature — Giant", "{4}", power: "5", toughness: "5"), seat: 1)
    #expect(game.turnFaceUp(id))
    let up = game.battlefield.first { $0.id == id }
    // Stejný permanent (CR 708.8), skutečná karta, +1/+1 žeton z megamorph, schopnosti zpět.
    #expect(up?.faceDown == false)
    #expect(up.map { game.cards[$0.card].name } == "Hidden Dragonslayer")
    #expect(up?.power == 3 && up?.toughness == 2)
    #expect(up?.has(.lifelink) == true)
    // „When this creature is turned face up“: zničí soupeřovu bytost se silou 4+.
    #expect(game.index(of: giant) == nil)
    // Podruhé už otočit nejde.
    #expect(!game.turnFaceUp(id))
}

@Test func manifestedCardsTurnUpOnlyIfCreatures() {
    let game = table()
    let creature = add(game, bear)
    let instant = add(game, card("Shock", "Instant", "{R}", text: "Shock deals 2 damage to any target."))
    game.players[0].library += [instant, creature]
    game.apply([.manifest(.fixed(2), dread: false, cloak: false)], controller: 0, source: nil, x: 0)
    let bearDown = game.battlefield.first { $0.printed == creature }
    let shockDown = game.battlefield.first { $0.printed == instant }
    #expect(bearDown?.upCost == EngineCost("{1}{G}"))
    #expect(shockDown?.upCost == nil)
    #expect(shockDown?.isCreature == true)
    #expect(!game.turnFaceUp(shockDown!.id, pay: true))
    // Když lícem dolů opustí bojiště, do hřbitova jde skutečná karta (CR 708.9).
    game.remove(shockDown!.id, to: .graveyard)
    #expect(game.players[0].graveyard.last == instant)
}

@Test func manifestDreadKeepsCreatureAndMillsOther() {
    let game = table()
    let land = add(game, forest)
    let creature = add(game, bear)
    game.players[0].library += [creature, land]
    game.apply([.manifest(.fixed(1), dread: true, cloak: false)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.contains { $0.printed == creature && $0.faceDown })
    #expect(game.players[0].graveyard.last == land)
}

@Test func cloakGivesWard() {
    let game = table()
    game.players[0].library.append(add(game, bear))
    game.apply([.manifest(.fixed(1), dread: false, cloak: true)], controller: 0, source: nil, x: 0)
    let cloaked = game.battlefield.first { $0.faceDown }
    #expect(cloaked.map { game.cards[$0.card].ward } == .mana(2))
}

@Test func faceDownCreaturesAreTurnedUpBeforeCombat() {
    let game = table()
    for _ in 0..<3 { put(game, forest) }
    let creature = add(game, bear)
    let id = game.enterFaceDown(creature, controller: 0, upCost: game.cards[creature].cost, megamorph: false, ward: false)
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.battlefield.first { $0.id == id }?.faceDown == false)
}

// MARK: - Hlasování (CR 701.38)

private let plea = card("Plea for Power", "Sorcery", "{3}{U}", text: "Will of the council — Starting with you, each player votes for time or knowledge. If time gets more votes, take an extra turn after this one. If knowledge gets more votes or the vote is tied, draw three cards.")

@Test func voteTextsAreRead() {
    let will = EngineCard(plea)
    #expect(will.modes == [[.vote(Vote(labels: ["time", "knowledge"], options: [[.extraTurn], [.draw(.fixed(3))]]))]])
    #expect(will.support == .full)
    let judgment = model("Sorcery", "{1}{W}{W}", "Will of the council — Starting with you, each player votes for a nonland permanent you don't control. Exile each permanent with the most votes or tied for most votes.")
    #expect(judgment.modes == [[.voteExile]])
    let tivit = EngineCard(card("Tivit, Seller of Secrets", "Legendary Creature — Sphinx Demon Rogue", "{4}{W}{U}{B}", text: "Flying, ward {3}\nCouncil's dilemma — Whenever Tivit enters or deals combat damage to a player, starting with you, each player votes for evidence or bribery. For each evidence vote, investigate. For each bribery vote, create a Treasure token.\nWhile voting, you may vote an additional time. (The votes can be for different choices or for the same choice.)", power: "6", toughness: "6"))
    #expect(tivit.extraVote)
    let vote = Effect.vote(Vote(labels: ["evidence", "bribery"], options: [[.artifactToken(.fixed(1), .clue)], [.treasure(.fixed(1))]], dilemma: true))
    #expect(tivit.triggers[.etb] == [vote], "\(tivit.triggers) \(tivit.unread)")
    // Tajné hlasování engine nehraje (zůstane nepřečtené).
    #expect(model("Sorcery", "{3}{R}", "Secret council — Each player secretly votes for truth or consequences, then those votes are revealed.").modes.isEmpty)
}

@Test func willOfTheCouncilMajorityAndTie() {
    // Čtyři hráči: já „time“, tři soupeři „knowledge“ → líznu tři.
    let game = table()
    let spell = add(game, card("Free Plea", "Sorcery", "", text: plea.oracleText))
    game.players[0].hand = [spell]
    let library = game.players[0].library.count
    game.cast(0, card: spell, handIndex: 0, commanderSlot: nil)
    #expect(game.players[0].library.count == library - 3)
    #expect(game.players[0].extraTurns == 0)

    // Dva hráči, 1 : 1 → shoda, vyhrává „knowledge“.
    let duel = EngineGame(decks: [EngineDeck(bearDeck), EngineDeck(bearDeck)], seed: 1, planning: false)
    let vote = Vote(labels: ["time", "knowledge"], options: [[.extraTurn], [.draw(.fixed(3))]])
    duel.apply([.vote(vote)], controller: 0, source: nil, x: 0)
    #expect(duel.players[0].extraTurns == 0)
    // S hlasem navíc (The Valeyard) 2 : 1 → extra tah.
    put(duel, card("The Valeyard", "Legendary Creature — Time Lord", "{4}{B}", text: "While voting, you may vote an additional time.", power: "3", toughness: "4"))
    duel.apply([.vote(vote)], controller: 0, source: nil, x: 0)
    #expect(duel.players[0].extraTurns == 1)
}

@Test func councilsDilemmaAppliesEachVote() {
    let game = table()
    let vote = Vote(labels: ["evidence", "bribery"], options: [[.draw(.fixed(1))], [.treasure(.fixed(1))]], dilemma: true)
    let library = game.players[0].library.count
    game.apply([.vote(vote)], controller: 0, source: nil, x: 0)
    // Já hlasuju pro líznutí, tři soupeři pro poklad (pro mě horší): 1 karta a 3 poklady.
    #expect(game.players[0].library.count == library - 1)
    #expect(game.battlefield.filter { $0.controller == 0 && game.cards[$0.card].name == "Treasure" }.count == 3)
}

@Test func councilsJudgmentExilesMostVotedIgnoringHexproof() {
    let game = table()
    let titan = put(game, card("Titan", "Creature — Giant", "{6}", text: "Hexproof", power: "7", toughness: "7"), seat: 1)
    let small = put(game, bear, seat: 2)
    let mine = put(game, card("Mine", "Creature — Giant", "{6}", power: "8", toughness: "8"), seat: 0)
    game.apply([.voteExile], controller: 0, source: nil, x: 0)
    // Já, hráč 2 a hráč 3 hlasujeme pro Titána, hráč 1 pro medvěda: vyhostí se jen Titán (hlasování necílí).
    #expect(game.index(of: titan) == nil)
    #expect(game.index(of: small) != nil)
    #expect(game.index(of: mine) != nil)
}

// MARK: - Barvy kouzel a pořadí v tahu u spouštěčů seslání (CR 105.2, 202.2, 603.2)

@Test func castTriggerColorAndSubtypeFiltersAreRead() {
    let splendor = model("Enchantment", "{3}{W}{W}", "Whenever you cast a white spell, you gain 1 life.")
    #expect(splendor.castColors == ManaBit.white)
    #expect(splendor.triggers[.cast] == [.gainLife(.fixed(1))])
    #expect(splendor.unread.isEmpty)
    let rin = model("Legendary Creature — Cat Dog", "{1}{R}{G}{W}", "Whenever you cast a Dog spell, create a 1/1 green Cat creature token.", power: "4", toughness: "4")
    #expect(rin.castSubtypes == ["dog"])
    let monument = model("Artifact", "{5}", "Whenever you cast a colorless spell, you gain 2 life.")
    #expect(monument.castColorless)
    let vision = model("Enchantment", "{3}{R}{R}", "Whenever you cast your first instant or sorcery spell each turn, copy that spell. You may choose new targets for the copy.")
    #expect(vision.castNth == 1)
    #expect(vision.castOnly == [.instant, .sorcery])
    // Barva kouzla z manové ceny, hybrid má obě barvy.
    #expect(model("Instant", "{1}{W/U}", "Draw a card.").colors == ManaBit.white | ManaBit.blue)
    #expect(model("Artifact", "{3}", "Draw a card.").colors == 0)
}

@Test func colorCastTriggerOnlyFiresForThatColor() {
    let game = table()
    put(game, card("Sigarda's Splendor", "Enchantment", "{3}{W}{W}", text: "Whenever you cast a white spell, you gain 1 life."))
    put(game, plains)
    put(game, forest)
    let white = add(game, card("Glimmer", "Sorcery", "{W}", text: "Draw a card."))
    let green = add(game, card("Growth", "Sorcery", "{G}", text: "Draw a card."))
    game.players[0].hand = [green, white]
    let life = game.players[0].life
    #expect(game.cast(0, card: green, handIndex: 0, commanderSlot: nil))
    #expect(game.players[0].life == life)
    #expect(game.cast(0, card: white, handIndex: 0, commanderSlot: nil))
    #expect(game.players[0].life == life + 1)
}

@Test func firstSpellEachTurnTriggersOnlyOnce() {
    let game = table()
    put(game, card("Double Vision", "Enchantment", "{3}{R}{R}", text: "Whenever you cast your first instant or sorcery spell each turn, copy that spell. You may choose new targets for the copy."))
    let spell = add(game, card("Free Draw", "Sorcery", "", text: "Draw a card."))
    game.players[0].hand = [spell, spell]
    let library = game.players[0].library.count
    game.cast(0, card: spell, handIndex: 0, commanderSlot: nil)
    #expect(game.players[0].library.count == library - 2)
    game.cast(0, card: spell, handIndex: 0, commanderSlot: nil)
    #expect(game.players[0].library.count == library - 3)
}

// MARK: - Energie (CR 107.14)

@Test func energyTextsAreRead() {
    let hub = model("Land", "", "When this land enters, you get {E} (an energy counter).\n{T}: Add {C}.")
    #expect(hub.triggers[.etb] == [.energy(.fixed(1))])
    let cub = EngineCard(card("Longtusk Cub", "Creature — Cat", "{1}{G}", text: "Whenever Longtusk Cub deals combat damage to a player, you get {E}{E} (two energy counters).\nPay {E}{E}: Put a +1/+1 counter on Longtusk Cub.", power: "2", toughness: "2"))
    #expect(cub.triggers[.combatDamage] == [.energy(.fixed(2))])
    #expect(cub.activated.first?.extra == [.payEnergy(2)])
    #expect(cub.activated.first?.effects == [.counters(.fixed(1), .own)])
    #expect(cub.unread.isEmpty)
    let whale = parseEffects("you get six {e} .")
    #expect(whale == [.energy(.fixed(6))])
    let synth = model("Artifact Creature — Synth", "{3}{R}", "{T}, Pay {E}{E}{E}: This creature deals 3 damage to any target.", power: "2", toughness: "2")
    #expect(synth.activated.first?.extra == [.payEnergy(3)])
    #expect(synth.activated.first?.tap == true)
}

@Test func energyIsGainedAndSpentOnAbilities() {
    let game = table()
    let cub = put(game, card("Longtusk Cub", "Creature — Cat", "{1}{G}", text: "Pay {E}{E}: Put a +1/+1 counter on Longtusk Cub.", power: "2", toughness: "2"))
    game.apply([.energy(.fixed(3))], controller: 0, source: nil, x: 0)
    #expect(game.players[0].energy == 3)
    game.active = 0
    game.mainPhase(0, precombat: true)
    // Za 3 energie jde aktivovat jen jednou (zbude 1, na další {E}{E} nestačí).
    #expect(game.players[0].energy == 1)
    #expect(game.battlefield.first { $0.id == cub }?.counters == 1)
}

// MARK: - Opravy z tréninku pilota (větev pilot-training)

private let summit = card("Dragonskull Summit", "Land", text: "This land enters tapped unless you control a Swamp or a Mountain.\n{T}: Add {B} or {R}.")
private let swamp = card("Swamp", "Basic Land — Swamp", text: "({T}: Add {B}.)")
private let rendezvous = card("Secret Rendezvous", "Sorcery", "{1}{W}{W}", text: "You and target opponent each draw three cards.")
private let soloDraw = card("Solo Study", "Sorcery", "{1}{W}{W}", text: "Draw two cards.")

@Test func checkLandEntersTappedWithoutItsBasicType() {
    // CR 614.1d: „enters tapped unless you control a Swamp or a Mountain“ (Castle Locthwain, Dragonskull Summit).
    #expect(EngineCard(summit).tappedUnless == ["swamp", "mountain"])
    #expect(!EngineCard(summit).entersTapped)
    let game = table()
    let first = put(game, summit)
    #expect(game.battlefield.first { $0.id == first }?.tapped == true)
    put(game, swamp)
    let second = put(game, summit)
    #expect(game.battlefield.first { $0.id == second }?.tapped == false)
}

@Test func xCreatureDoesNotMakeUntappedLandUseful() {
    // Oprava f93db673: s Mikaeus, the Lunarch v ruce (za {W} s X = 0 by byl 0/0 a hned umřel) se v prvním tahu
    // hraje napřed země, která přijde klepnutá; Plains počká na tah, kdy za ni půjde něco seslat.
    let game = table()
    let mikaeus = add(game, card("Mikaeus, the Lunarch", "Legendary Creature — Human Soldier", "{X}{W}", text: "Mikaeus enters with X +1/+1 counters on it.", power: "0", toughness: "0"))
    let land = add(game, plains)
    let checkLand = add(game, summit)
    game.players[0].hand = [mikaeus, land, checkLand]
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].hand.contains(land))
    #expect(game.battlefield.contains { $0.card == checkLand && $0.tapped })
}

@Test func sharedDrawGivesCardsToOneOpponent() {
    let model = EngineCard(rendezvous)
    #expect(model.unread.isEmpty)
    #expect(model.modes.first?.contains(.draw(.fixed(3))) == true)
    #expect(model.modes.first?.contains(.opponentDraws(.fixed(3))) == true)
    let game = table()
    let mine = game.players[0].hand.count
    let theirs = (1...3).reduce(0) { $0 + game.players[$1].hand.count }
    game.apply([.draw(.fixed(3)), .opponentDraws(.fixed(3))], controller: 0, source: nil, x: 0)
    #expect(game.players[0].hand.count == mine + 3)
    #expect((1...3).reduce(0) { $0 + game.players[$1].hand.count } == theirs + 3)
}

@Test func aiPrefersDrawingAloneOverSharedDraw() {
    // Opravy 9c3dcffb, 39afeb03, f10c362a, a1b48212, 78693d29: Secret Rendezvous dá tři karty i soupeři,
    // takže za stejnou manu má přednost líznutí jen pro mě.
    let game = table()
    for _ in 0..<3 { put(game, plains) }
    let shared = add(game, rendezvous)
    let solo = add(game, soloDraw)
    game.players[0].hand = [shared, solo]
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].graveyard.contains(solo))
    #expect(game.players[0].hand.contains(shared))
}

@Test func chosenColorRockIsRamp() {
    // Oprava 34d8d88f: Heraldic Banner je zdroj many („one mana of the chosen color“), takže ho pilot v 3. tahu
    // zahraje před líznutím, ať má příští tah víc many a andělé +1/+0.
    let text = "As this artifact enters, choose a color.\nCreatures you control of the chosen color get +1/+0.\n{T}: Add one mana of the chosen color."
    let banner = card("Heraldic Banner", "Artifact", "{3}", text: text)
    #expect(manaProduction(banner, commanderIdentity: ["W"]) == [["W"]])
    #expect(manaProduction(banner, commanderIdentity: []).first?.count == 5)
    #expect(EngineCard(banner).isRamp)
    let game = table()
    for _ in 0..<3 { put(game, plains) }
    let rock = add(game, banner)
    let solo = add(game, soloDraw)
    game.players[0].hand = [solo, rock]
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.battlefield.contains { $0.card == rock })
    #expect(game.players[0].hand.contains(solo))
}

// MARK: - Pojmenované žetony (CR 122)

private let tome = card("Tome of Legends", "Artifact", "{2}", text: "Tome of Legends enters with a page counter on it.\nWhenever your commander enters or attacks, put a page counter on Tome of Legends.\n{1}, {T}, Remove a page counter from Tome of Legends: Draw a card.")

@Test func namedCounterTextsAreRead() {
    let model = EngineCard(tome)
    #expect(model.enterNamed == ["page": 1])
    #expect(model.activated.first?.extra == [.removeNamed("page", 1)])
    let expedition = EngineCard(card("Ior Ruin Expedition", "Enchantment", "{1}{U}", text: "Landfall — Whenever a land you control enters, you may put a quest counter on Ior Ruin Expedition.\nRemove three quest counters from Ior Ruin Expedition and sacrifice it: Draw two cards."))
    #expect(expedition.triggers[.landfall] == [.namedCounters("quest", .fixed(1), onTarget: false)])
    #expect(expedition.activated.first?.extra == [.removeNamed("quest", 3)])
    #expect(expedition.activated.first?.sacrifice == true)
    #expect(expedition.unread.isEmpty)
    #expect(parseEffects("put a shield counter on target creature.") == [.namedCounters("shield", .fixed(1), onTarget: true)])
    let rose = EngineCard(card("Rose Tyler", "Legendary Creature — Human", "{2}{W}", text: "Rose Tyler gets +1/+1 for each time counter on it.", power: "1", toughness: "1"))
    #expect(rose.namedScaling == "time")
}

@Test func namedCountersArePaidFromSource() {
    let game = table()
    for _ in 0..<3 { put(game, forest) }
    let id = put(game, tome)
    #expect(game.battlefield.first { $0.id == id }?.named == ["page": 1])
    let library = game.players[0].library.count
    game.active = 0
    game.mainPhase(0, precombat: true)
    // Jeden žeton = jedno líznutí, pak už schopnost aktivovat nejde.
    #expect(game.battlefield.first { $0.id == id }?.named["page"] == 0)
    #expect(game.players[0].library.count == library - 1)
}

@Test func shieldCounterPreventsDamageAndDestruction() {
    let game = table()
    let bearId = put(game, bear)
    game.apply([.namedCounters("shield", .fixed(2), onTarget: true)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == bearId }?.named["shield"] == 2)
    // CR 122.1c: zranění se nezapočítá, sundá se shield.
    game.dealDamage(bearId, 5)
    #expect(game.battlefield.first { $0.id == bearId }?.damage == 0)
    #expect(game.battlefield.first { $0.id == bearId }?.named["shield"] == 1)
    game.apply([.destroyAll(.creature, exile: false, oneSided: false)], controller: 1, source: nil, x: 0)
    #expect(game.index(of: bearId) != nil)
    #expect(game.battlefield.first { $0.id == bearId }?.named["shield"] == 0)
    game.apply([.destroyAll(.creature, exile: false, oneSided: false)], controller: 1, source: nil, x: 0)
    #expect(game.index(of: bearId) == nil)
}

@Test func keywordCountersAndCounterScaling() {
    let game = table()
    let bearId = put(game, bear)
    game.apply([.namedCounters("flying", .fixed(1), onTarget: true)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == bearId }?.has(.flying) == true)
    let rose = put(game, card("Rose Tyler", "Legendary Creature — Human", "{2}{W}", text: "Rose Tyler gets +1/+1 for each time counter on it.", power: "1", toughness: "1"))
    game.apply([.namedCounters("time", .fixed(3), onTarget: false)], controller: 0, source: rose, x: 0)
    #expect(game.battlefield.first { $0.id == rose }?.power == 4)
    // Proliferate přidá i pojmenované žetony.
    game.apply([.proliferate], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == rose }?.power == 5)
}

// MARK: - Schopnosti ze hřbitova (CR 113.6k, unearth 702.84, embalm 702.128, eternalize 702.129, encore 702.141, scavenge 702.97)

@Test func graveyardAbilitiesAreRead() {
    let steel = EngineCard(card("Spectral Steel", "Enchantment — Aura", "{1}{W}", text: "Enchant creature\nEnchanted creature gets +2/+2.\n{1}{W}, Exile this card from your graveyard: Return another target Aura or Equipment card from your graveyard to your hand."))
    // „Aura or Equipment“: výběr ze hřbitova ověří podtyp.
    #expect(steel.graveyardAbilities == [GraveyardAbility(cost: EngineCost("{1}{W}"), kind: .exileFor([
        .raise([], toBattlefield: false, anyGraveyard: false, filter: PermanentFilter(subtypes: ["aura", "equipment"], any: true)),
    ]))])
    let relic = EngineCard(card("Relic Keeper", "Enchantment", "{1}{W}", text: "{1}{W}, Exile this card from your graveyard: Return another target artifact or enchantment card from your graveyard to your hand."))
    #expect(relic.graveyardAbilities.count == 1)
    let fiend = EngineCard(card("Hellspark Fiend", "Creature — Elemental", "{1}{R}", text: "Haste\nUnearth {1}{R} ({1}{R}: Return this card from your graveyard to the battlefield. It gains haste. Exile it at the beginning of the next end step or if it would leave the battlefield. Unearth only as a sorcery.)", power: "3", toughness: "1"))
    #expect(fiend.graveyardAbilities == [GraveyardAbility(cost: EngineCost("{1}{R}"), kind: .unearth)])
    let witness = EngineCard(card("Timeless Witness", "Creature — Human Shaman", "{2}{G}{G}", text: "When this creature enters, return target card from your graveyard to your hand.\nEternalize {5}{G}{G}", power: "2", toughness: "1"))
    #expect(witness.graveyardAbilities == [GraveyardAbility(cost: EngineCost("{5}{G}{G}"), kind: .embalm(eternalize: true))])
    let brawler = EngineCard(card("Dodgy Jalopy", "Creature — Beast", "{3}{G}", text: "Scavenge {2}{G}", power: "4", toughness: "4"))
    #expect(brawler.graveyardAbilities.first?.kind == .scavenge)
}

@Test func unearthReturnsWithHasteAndIsExiledAtEnd() {
    let game = table()
    for _ in 0..<2 { put(game, card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)")) }
    let fiend = add(game, card("Fiend", "Creature — Elemental", "{1}{R}", text: "Unearth {1}{R}", power: "3", toughness: "1"))
    game.players[0].graveyard = [fiend]
    game.active = 0
    game.mainPhase(0, precombat: true)
    let back = game.battlefield.first { $0.card == fiend }
    #expect(back?.exileAtEnd == true)
    #expect(back?.canAct == true)
    // Kdyby odcházela jinam, jde do exilu (ne do hřbitova).
    game.remove(back!.id, to: .graveyard)
    #expect(!game.players[0].graveyard.contains(fiend))
}

@Test func eternalizeMakesFourFourTokenAndScavengeAddsCounters() {
    let game = table()
    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 7)
    let witness = add(game, card("Witness", "Creature — Human", "{2}{G}{G}", text: "Eternalize {5}{G}{G}", power: "2", toughness: "1"))
    game.players[0].graveyard = [witness]
    #expect(game.activateFromGraveyard(0, index: 0, ability: game.cards[witness].graveyardAbilities[0]))
    let token = game.battlefield.first { $0.isToken && game.cards[$0.card].name == "Witness" }
    #expect(token?.power == 4 && token?.toughness == 4)
    #expect(game.players[0].graveyard.isEmpty)

    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 3)
    let jalopy = add(game, card("Jalopy", "Creature — Beast", "{3}{G}", text: "Scavenge {2}{G}", power: "4", toughness: "4"))
    game.players[0].graveyard = [jalopy]
    #expect(game.activateFromGraveyard(0, index: 0, ability: game.cards[jalopy].graveyardAbilities[0]))
    #expect(game.battlefield.first { $0.id == token?.id }?.power == 8)
}

// MARK: - Monstrosity, adapt (CR 701.37, 701.46) a channel (CR 207.2c)

private let captain = card("Kalemne's Captain", "Creature — Giant Soldier", "{3}{W}{W}", text: "Vigilance\n{5}{W}{W}: Monstrosity 3. (If this creature isn't monstrous, put three +1/+1 counters on it and it becomes monstrous.)\nWhen this creature becomes monstrous, exile all artifacts and enchantments.", power: "5", toughness: "5")

@Test func monstrosityIsReadWithItsTrigger() {
    let model = EngineCard(captain)
    #expect(model.activated.first?.effects == [.monstrosity(.fixed(3))])
    #expect(model.activated.first?.cost == EngineCost("{5}{W}{W}"))
    #expect(!model.effects(.becomesMonstrous).isEmpty)
    #expect(model.support == .full)
    let lion = EngineCard(card("Fleecemane Lion", "Creature — Cat", "{G}{W}", text: "{3}{G}{W}: Monstrosity 1.\nAs long as this creature is monstrous, it has hexproof and indestructible.", power: "3", toughness: "3"))
    #expect(lion.monstrousKeywords == [.hexproof, .indestructible])
    let deathclaw = EngineCard(card("Alpha Deathclaw", "Creature — Lizard Mutant", "{5}{B}{G}", text: "Menace, trample\nWhen this creature enters or becomes monstrous, destroy target permanent.\n{5}{B}{G}: Monstrosity 4.", power: "6", toughness: "6"))
    #expect(!deathclaw.effects(.etb).isEmpty && deathclaw.effects(.etb) == deathclaw.effects(.becomesMonstrous))
    let maester = EngineCard(card("Maester Seymour", "Creature — Human", "{1}{G}{U}", text: "{3}{G}{G}: Monstrosity X, where X is the number of counters among creatures you control.", power: "3", toughness: "3"))
    #expect(maester.activated.first?.effects == [.monstrosity(.fixed(3))])
}

@Test func monstrosityHappensOnlyOnceAndTriggersWithX() {
    let game = table()
    let hydra = put(game, card("Hydra Broodmaster", "Creature — Hydra", "{4}{G}{G}", text: "{X}{X}{G}: Monstrosity X.\nWhen this creature becomes monstrous, you gain X life.", power: "7", toughness: "7"))
    let life = game.players[0].life
    game.apply([.monstrosity(.x)], controller: 0, source: hydra, x: 3)
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == hydra }?.power == 10)
    #expect(game.battlefield.first { $0.id == hydra }?.monstrous == true)
    #expect(game.players[0].life == life + 3)
    // CR 701.37a: podruhé už nic.
    game.apply([.monstrosity(.fixed(2))], controller: 0, source: hydra, x: 0)
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == hydra }?.power == 10)
    #expect(game.players[0].life == life + 3)

    let lion = put(game, card("Fleecemane Lion", "Creature — Cat", "{G}{W}", text: "{3}{G}{W}: Monstrosity 1.\nAs long as this creature is monstrous, it has hexproof and indestructible.", power: "3", toughness: "3"))
    #expect(game.battlefield.first { $0.id == lion }?.has(.hexproof) == false)
    game.apply([.monstrosity(.fixed(1))], controller: 0, source: lion, x: 0)
    #expect(game.battlefield.first { $0.id == lion }?.has(.indestructible) == true)
}

@Test func adaptOnlyWithoutCountersAndAIActivatesMonstrosityOnce() {
    let game = table()
    let druid = put(game, card("Benthic Biomancer", "Creature — Merfolk", "{U}", text: "{1}{U}: Adapt 1.", power: "1", toughness: "1"))
    game.apply([.adapt(.fixed(1))], controller: 0, source: druid, x: 0)
    game.apply([.adapt(.fixed(1))], controller: 0, source: druid, x: 0)
    #expect(game.battlefield.first { $0.id == druid }?.counters == 1)

    let ai = table()
    for _ in 0..<14 { put(ai, card("Plains", "Basic Land — Plains", text: "({T}: Add {W}.)")) }
    let id = put(ai, captain)
    ai.active = 0
    ai.useAbilities(0)
    #expect(ai.battlefield.first { $0.id == id }?.monstrous == true)
    #expect(ai.battlefield.first { $0.id == id }?.counters == 3)
    // Další tah: už monstrózní, schopnost znovu nepoužije.
    for index in ai.battlefield.indices { ai.battlefield[index].tapped = false; ai.battlefield[index].usedAbility = false }
    ai.useAbilities(0)
    #expect(ai.battlefield.first { $0.id == id }?.counters == 3)
    #expect(ai.battlefield.filter { $0.controller == 0 && $0.tapped }.count == 0)
}

@Test func channelIsAHandAbility() {
    let sniper = EngineCard(card("Twinshot Sniper", "Artifact Creature — Goblin Archer", "{3}{R}", text: "Reach\nWhen this creature enters, it deals 2 damage to any target.\nChannel — {1}{R}, Discard this card: It deals 2 damage to any target.", power: "2", toughness: "3"))
    #expect(sniper.channel.count == 1)
    #expect(sniper.channel.first?.cost == EngineCost("{1}{R}"))
    #expect(sniper.channel.first?.effects.first.map { if case .damage = $0 { true } else { false } } == true)
    #expect(sniper.activated.isEmpty)
    let tanuki = EngineCard(card("Greater Tanuki", "Creature — Raccoon Dog", "{4}{G}{G}", text: "Trample\nChannel — {2}{G}, Discard this card: Search your library for a basic land card, put it onto the battlefield tapped, then shuffle.", power: "6", toughness: "5"))
    #expect(tanuki.channel.first?.effects == [.rampLand(count: 1, tapped: true)])
    #expect(tanuki.support == .full)
}

@Test func aiChannelsCardItCannotCast() {
    let game = table()
    for _ in 0..<3 { put(game, forest) }
    let tanuki = add(game, card("Greater Tanuki", "Creature — Raccoon Dog", "{4}{G}{G}", text: "Trample\nChannel — {2}{G}, Discard this card: Search your library for a basic land card, put it onto the battlefield tapped, then shuffle.", power: "6", toughness: "5"))
    game.players[0].hand = [tanuki]
    game.players[0].library += [add(game, forest)]
    game.active = 0
    game.mainPhase(0, precombat: false)
    #expect(game.players[0].graveyard.contains(tanuki))
    #expect(game.battlefield.filter { $0.controller == 0 && $0.types.contains(.land) }.count == 4)
}

// MARK: - Class (CR 716) a level up (CR 711)

private let wizardClass = card("Wizard Class", "Enchantment — Class", "{U}", text: "(Gain the next level as a sorcery to add its ability.)\nYou have no maximum hand size.\n{2}{U}: Level 2\nWhen this Class becomes level 2, draw two cards.\n{4}{U}: Level 3\nWhenever you draw a card, put a +1/+1 counter on target creature you control.")
private let tuskcaller = card("Kazandu Tuskcaller", "Creature — Human Shaman", "{1}{G}", text: "Level up {1}{G} ({1}{G}: Put a level counter on this. Level up only as a sorcery.)\nLEVEL 2-5\n1/1\n{T}: Create a 3/3 green Elephant creature token.\nLEVEL 6+\n1/1\n{T}: Create two 3/3 green Elephant creature tokens.", power: "1", toughness: "1")

@Test func classLevelsAreReadSeparately() {
    let model = EngineCard(wizardClass)
    #expect(model.classLevels.map(\.level) == [2, 3])
    #expect(model.classLevels.first?.cost == EngineCost("{2}{U}"))
    #expect(model.classLevels.first?.model.levelTriggers[2] == [.draw(.fixed(2))])
    // Úroveň 1 nemá schopnosti vyšších úrovní, úroveň 3 má všechny.
    #expect(model.levelTriggers.isEmpty && model.triggers[.drawCard] == nil)
    #expect(model.classLevels.last?.model.triggers[.drawCard] != nil)
    #expect(model.support == .full)
}

@Test func gainingClassLevelTriggersAndAddsAbilities() {
    let game = table()
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    let id = put(game, wizardClass)
    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 3)
    #expect(game.gainClassLevel(id))
    #expect(game.players[0].hand.count == 2)
    #expect(game.battlefield.first { $0.id == id }?.classLevel == 2)
    // Na úroveň 3 chybí mana.
    #expect(!game.gainClassLevel(id))
    // Při odchodu jde do hřbitova skutečná karta.
    let real = game.battlefield.first { $0.id == id }!.printed!
    game.remove(id, to: .graveyard)
    #expect(game.players[0].graveyard.last == real)
}

@Test func levelUpBandsChangeAbilities() {
    let model = EngineCard(tuskcaller)
    #expect(model.levelBands.map(\.minimum) == [2, 6])
    #expect(model.activated.map(\.effects) == [[.levelUp]])
    #expect(model.levelBands[0].model.activated.count == 2)
    #expect(model.support == .full)

    let game = table()
    let id = put(game, tuskcaller)
    game.apply([.levelUp], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.band == 0)
    game.apply([.levelUp], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.band == 2)
    #expect(game.cards[game.battlefield.first { $0.id == id }!.card].activated.count == 2)
    // AI: pás 2–5 dělá slony, takže je použije.
    for _ in 0..<2 { put(game, forest) }
    game.active = 0
    game.useAbilities(0)
    #expect(game.battlefield.contains { $0.isToken && $0.power == 3 })
}

@Test func aiLevelsUpTowardsNextBand() {
    let game = table()
    for _ in 0..<2 { put(game, forest) }
    let id = put(game, tuskcaller)
    game.active = 0
    game.useAbilities(0)
    #expect(game.battlefield.first { $0.id == id }?.named["level"] == 1)
}

// MARK: - Vícestranné karty: transform (CR 701.27, 712) a modální oboustranné karty (CR 712.12)

private func faced(_ name: String, _ type: String, _ cost: String, text: String, power: String? = nil, toughness: String? = nil,
                   layout: String, back: [String: JSONValue]) -> CardPrinting {
    var printing = card(name, type + " // " + (back["typeLine"]?.stringValue ?? ""), cost, text: text, power: power, toughness: toughness)
    printing.json["layout"] = .string(layout)
    printing.json["back"] = .object(back)
    return printing
}

private let oddity = faced(
    "Ulvenwald Oddity // Ulvenwald Behemoth", "Creature — Beast", "{2}{G}{G}",
    text: "Trample, haste\n{5}{G}{G}: Transform this creature.\n//\nTrample, haste\nOther creatures you control get +1/+1 and have trample and haste.",
    power: "4", toughness: "4", layout: "transform",
    back: ["name": .string("Ulvenwald Behemoth"), "typeLine": .string("Creature — Horror"), "power": .string("8"), "toughness": .string("8")]
)

@Test func backFaceIsReadFromData() {
    let model = EngineCard(oddity)
    #expect(model.layout == "transform")
    #expect(model.back?.name == "Ulvenwald Behemoth")
    #expect(model.back?.power == 8)
    #expect(model.back?.anthems.isEmpty == false)
    #expect(model.activated.first?.effects == [.transform])
    // Podmíněné otočení: podmínka aktivace jde s ním (CR 602.5b).
    let keeper = EngineCard(card("Bloodline Keeper", "Creature — Vampire", "{2}{B}{B}", text: "{B}: Transform this creature. Activate only if you control five or more Vampires.", power: "3", toughness: "3"))
    #expect(keeper.activated.first { $0.effects == [.transform] }?.limit == .controls(PermanentFilter(subtypes: ["vampire"]), minimum: 5, maximum: nil))
}

@Test func transformSwapsFacesAndBack() {
    let game = table()
    let id = put(game, oddity)
    let bearId = put(game, bear)
    game.apply([.transform], controller: 0, source: id, x: 0)
    let flipped = game.battlefield.first { $0.id == id }!
    #expect(flipped.transformed && flipped.power == 8)
    #expect(game.cards[flipped.card].name == "Ulvenwald Behemoth")
    #expect(game.battlefield.first { $0.id == bearId }?.power == 3)
    game.apply([.transform], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.power == 4)
    // Do hřbitova jde karta, ne strana.
    game.apply([.transform], controller: 0, source: id, x: 0)
    let real = game.battlefield.first { $0.id == id }!.printed!
    game.remove(id, to: .graveyard)
    #expect(game.cards[game.players[0].graveyard.last!].name == "Ulvenwald Oddity // Ulvenwald Behemoth")
    #expect(game.players[0].graveyard.last == real)
}

@Test func aiTransformsOnlyToStrongerSide() {
    let game = table()
    for _ in 0..<7 { put(game, forest) }
    let id = put(game, oddity)
    game.active = 0
    game.useAbilities(0)
    #expect(game.battlefield.first { $0.id == id }?.transformed == true)
    for index in game.battlefield.indices { game.battlefield[index].tapped = false; game.battlefield[index].usedAbility = false }
    game.useAbilities(0)
    #expect(game.battlefield.first { $0.id == id }?.transformed == true)
}

@Test func modalCardBackPlaysAsLand() {
    let game = table()
    let restoration = add(game, faced(
        "Sea Gate Restoration // Sea Gate, Reborn", "Sorcery", "{4}{U}{U}{U}",
        text: "Draw cards equal to the number of cards in your hand plus one. You have no maximum hand size for the rest of the game.\n//\nAs Sea Gate, Reborn enters, you may pay 3 life. If you don't, it enters tapped.\n{T}: Add {U}.",
        layout: "modal_dfc", back: ["name": .string("Sea Gate, Reborn"), "typeLine": .string("Land")]
    ))
    game.players[0].hand = [restoration]
    game.active = 0
    game.mainPhase(0, precombat: true)
    let land = game.battlefield.first { $0.printed == restoration }
    #expect(land != nil && land!.types.contains(.land))
    #expect(game.players[0].hand.isEmpty)
}

// MARK: - Adventure (CR 715)

private let lovestruck = faced(
    "Lovestruck Beast // Heart's Desire", "Creature — Beast Noble", "{2}{G}",
    text: "This creature can't attack unless you control a 1/1 creature.\n//\nCreate a 1/1 white Human creature token.",
    power: "5", toughness: "5", layout: "adventure",
    back: ["name": .string("Heart's Desire"), "typeLine": .string("Sorcery — Adventure"), "manaCost": .string("{G}")]
)

@Test func adventureGoesToExileAndCreatureIsCastLater() {
    let game = table()
    put(game, forest)
    let beast = add(game, lovestruck)
    game.players[0].hand = [beast]
    #expect(game.cast(0, card: beast, handIndex: 0, commanderSlot: nil, adventure: true))
    // Žeton 1/1 z adventure, karta v exilu s povolením seslat bytost.
    #expect(game.battlefield.contains { $0.isToken && $0.power == 1 })
    #expect(game.players[0].playable.map(\.card) == [beast])
    #expect(!game.players[0].graveyard.contains(beast))
    // Bytost z exilu.
    for _ in 0..<3 { put(game, forest) }
    #expect(game.cast(0, card: beast, handIndex: nil, commanderSlot: nil, exileIndex: 0))
    #expect(game.battlefield.contains { $0.card == beast && $0.power == 5 })
}

@Test func aiPlaysAdventureFirstWhenItCannotCastCreature() {
    let game = table()
    put(game, forest)
    let beast = add(game, lovestruck)
    game.players[0].hand = [beast]
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[0].playable.map(\.card) == [beast])
}

// MARK: - Prepare (CR 723)

private let skypainter = faced(
    "Inspired Skypainter // Maestro's Gift", "Creature — Lizard Wizard", "{2}{U}",
    text: "Flying\nWhen this creature enters, this creature becomes prepared.\n//\nDraw two cards.",
    power: "2", toughness: "2", layout: "prepare",
    back: ["name": .string("Maestro's Gift"), "typeLine": .string("Sorcery"), "manaCost": .string("{1}{U}")]
)

@Test func preparedPermanentCastsCopyOfItsSpell() {
    let model = EngineCard(skypainter)
    #expect(model.effects(.etb) == [.prepare])
    let conditional = EngineCard(card("Lorespinner", "Creature — Jackal Wizard", "{2}{R}", text: "At the beginning of your upkeep, if a player has one or fewer cards in hand, this creature becomes prepared.", power: "3", toughness: "2"))
    #expect(!conditional.effects(.upkeep).contains(.prepare))

    let game = table()
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    let id = put(game, skypainter)
    // Spouštěč při příchodu ho připraví.
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == id }?.prepared == true)
    for _ in 0..<2 { put(game, forest) }
    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 2)
    let real = game.battlefield.first { $0.id == id }!.card
    #expect(game.cast(0, card: real, handIndex: nil, commanderSlot: nil, prepared: id))
    #expect(game.players[0].hand.count == 2)
    #expect(game.battlefield.first { $0.id == id }?.prepared == false)
    // Kopie nikam nejde a druhou už seslat nejde.
    #expect(game.players[0].graveyard.isEmpty)
    #expect(!game.cast(0, card: real, handIndex: nil, commanderSlot: nil, prepared: id))
}

@Test func aiCastsPreparedCopy() {
    let game = table()
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    for _ in 0..<2 { put(game, card("Island", "Basic Land — Island", text: "({T}: Add {U}.)")) }
    let id = put(game, skypainter)
    game.resolveStack()
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.battlefield.first { $0.id == id }?.prepared == false)
    #expect(game.players[0].hand.count >= 1)
}

// MARK: - Mutate (CR 702.140, 725)

private let pouncer = card("Pouncing Shoreshark", "Creature — Shark", "{4}{U}", text: "Flash\nMutate {U} (If you cast this spell for its mutate cost, put it over or under target non-Human creature you own. They mutate into the creature on top plus all abilities from under it.)\nWhenever this creature mutates, draw a card.", power: "4", toughness: "3")

@Test func mutateMergesAndTriggers() {
    let model = EngineCard(pouncer)
    #expect(model.mutate == EngineCost("{U}"))
    #expect(model.effects(.mutates) == [.draw(.fixed(1))])

    let game = table()
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    let bearId = put(game, card("Flying Bear", "Creature — Bear", "{1}{G}", text: "Flying", power: "2", toughness: "2"))
    let shark = add(game, pouncer)
    game.players[0].hand = [shark]
    game.players[0].floating = [ManaBit.anyColor]
    #expect(game.cast(0, card: shark, handIndex: 0, commanderSlot: nil, mutateOnto: bearId))
    let merged = game.battlefield.first { $0.id == bearId }!
    // Žralok nahoře (4/3), schopnosti obou, tentýž permanent, který už může útočit.
    #expect(merged.power == 4 && merged.has(.flying) && merged.canAct)
    #expect(game.players[0].hand.count == 1)
    #expect(game.battlefield.filter { $0.controller == 0 && $0.isCreature }.count == 1)
    // Při smrti jdou do hřbitova obě karty.
    game.remove(bearId, to: .graveyard)
    #expect(game.players[0].graveyard.count == 2)
}

@Test func mutateOnHumanIsNotAllowedAndAiMutates() {
    let game = table()
    let human = put(game, card("Villager", "Creature — Human", "{G}", power: "1", toughness: "1"))
    #expect(!game.canMutate(onto: game.battlefield.first { $0.id == human }!, seat: 0))

    let ai = table()
    ai.players[0].library = (0..<5).map { _ in add(ai, forest) }
    put(ai, card("Island", "Basic Land — Island", text: "({T}: Add {U}.)"))
    let bearId = put(ai, bear)
    let shark = add(ai, pouncer)
    ai.players[0].hand = [shark]
    ai.active = 0
    ai.mainPhase(0, precombat: true)
    #expect(ai.battlefield.first { $0.id == bearId }?.power == 4)
}

// MARK: - Emblémy (CR 114)

@Test func emblemsAreReadAndWork() {
    let elspeth = EngineCard(card("Elspeth, Sun's Champion", "Legendary Planeswalker — Elspeth", "{4}{W}{W}", text: "[+1]: Create three 1/1 white Soldier creature tokens.\n[−3]: Destroy all creatures with power 4 or greater.\n[−7]: You get an emblem with \"Creatures you control get +2/+2 and have flying.\""))
    let ultimate = elspeth.activated.first { $0.loyalty == -7 }
    #expect(ultimate?.effects == [.emblem("creatures you control get +2/+2 and have flying.", opponents: false)])
    // Text emblému se nesmí přečíst jako efekt schopnosti (+2/+2 jen do konce tahu).
    #expect(ultimate?.effects.count == 1)
    let tamiyo = parseEffects("draw three cards. you get an emblem with \"you may cast spells from your hand without paying their mana costs.\"")
    #expect(tamiyo.first == .draw(.fixed(3)))

    let game = table()
    let bearId = put(game, bear)
    game.apply([.emblem("creatures you control get +2/+2 and have flying.", opponents: false)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == bearId }?.power == 4)
    #expect(game.battlefield.first { $0.id == bearId }?.has(.flying) == true)
    // Emblém nejde zničit.
    game.apply([.destroyAll(PermFilter(types: .nonland), exile: false, oneSided: false)], controller: 1, source: nil, x: 0)
    game.resolveStack()
    #expect(game.battlefield.contains { $0.emblem && $0.controller == 0 })

    // Emblém, jehož větě engine nerozumí, se nepřečte (a schopnost pak nic nedělá).
    #expect(parseEffects("target opponent gets an emblem with \"whenever a player draws a card, you lose 2 life.\"").isEmpty)
}

// MARK: - Hod kostkou s tabulkou (CR 706.2)

@Test func diceTableIsReadAndRolled() {
    let channeler = EngineCard(card("Chaos Channeler", "Creature — Human Shaman", "{2}{R}", text: "Wild Magic Surge — Whenever this creature attacks, roll a d20.\n1—9 | Exile the top card of your library. You may play it this turn.\n10—19 | Exile the top two cards of your library. You may play them this turn.\n20 | Exile the top three cards of your library. You may play them this turn.", power: "2", toughness: "3"))
    guard case .dice(let sides, let rows)? = channeler.effects(.attack).first else {
        Issue.record("tabulka se nepřečetla")
        return
    }
    #expect(sides == 20)
    #expect(rows.map(\.low) == [1, 10, 20] && rows.map(\.high) == [9, 19, 20])
    #expect(rows.allSatisfy { !$0.effects.isEmpty })
    #expect(channeler.support == .full)

    let game = table()
    game.players[0].library = (0..<10).map { _ in add(game, forest) }
    let gains: [DiceRow] = [DiceRow(low: 1, high: 10, effects: [.gainLife(.fixed(1))]), DiceRow(low: 11, high: 20, effects: [.gainLife(.fixed(2))])]
    let life = game.players[0].life
    game.apply([.dice(sides: 20, rows: gains)], controller: 0, source: nil, x: 0)
    #expect([life + 1, life + 2].contains(game.players[0].life))
}

// MARK: - Podmínky aktivace (CR 602.5b)

@Test func activationLimitsAreReadAndRespected() {
    let sorcery = EngineCard(card("Ludevic", "Creature — Human", "{1}{U}{R}", text: "{2}, {T}: Draw a card. Activate only as a sorcery and only once each turn.", power: "1", toughness: "1"))
    #expect(sorcery.activated.first?.effects == [.draw(.fixed(1))] && sorcery.activated.first?.limit == nil)
    let power = EngineCard(card("Garruk's Lair", "Land", "", text: "{2}{G}, {T}: Draw a card. Activate only if creatures you control have total power 8 or greater."))
    #expect(power.activated.first?.limit == .totalPower(8))
    // Podmínku, kterou engine neověří, raději nečte.
    let unknown = EngineCard(card("Odd", "Artifact", "{2}", text: "{T}: Draw a card. Activate only if an opponent was dealt damage this turn."))
    #expect(unknown.activated.isEmpty && !unknown.unread.isEmpty)

    let game = table()
    for _ in 0..<5 { put(game, forest) }
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    let lair = put(game, card("Garruk's Lair", "Land", "", text: "{2}{G}, {T}: Draw a card. Activate only if creatures you control have total power 8 or greater."))
    game.active = 0
    game.useAbilities(0)
    #expect(game.players[0].hand.isEmpty)
    for _ in 0..<4 { put(game, bear) }
    game.useAbilities(0)
    #expect(game.players[0].hand.count == 1)
    #expect(game.battlefield.first { $0.id == lair }?.tapped == true)
}

// MARK: - Explore, connive, discover (CR 701.44, 701.50, 701.57)

@Test func exploreConniveAndDiscoverAreRead() {
    #expect(parseEffects("when ~ enters, it explores.") == [.explore(onTarget: false)])
    #expect(parseEffects("target creature you control connives.") == [.connive(.fixed(1), onTarget: true)])
    #expect(parseEffects("discover 3.") == [.discover(3)])
}

@Test func exploreLandGoesToHandOtherwiseCounter() {
    let game = table()
    let bearId = put(game, bear)
    game.players[0].library = [add(game, bear), add(game, forest)]
    game.apply([.explore(onTarget: false)], controller: 0, source: bearId, x: 0)
    #expect(game.players[0].hand.count == 1)
    #expect(game.battlefield.first { $0.id == bearId }?.counters == 0)
    game.apply([.explore(onTarget: false)], controller: 0, source: bearId, x: 0)
    #expect(game.battlefield.first { $0.id == bearId }?.counters == 1)
    #expect(game.players[0].hand.count == 1)
}

@Test func conniveCountsNonlandDiscards() {
    let game = table()
    let bearId = put(game, bear)
    game.players[0].library = [add(game, forest), add(game, bear)]
    game.apply([.connive(.fixed(1), onTarget: false)], controller: 0, source: bearId, x: 0)
    // Lízne medvěda (vršek knihovny), odhodí ho (jediná karta) a dostane žeton.
    #expect(game.players[0].hand.isEmpty)
    #expect(game.battlefield.first { $0.id == bearId }?.counters == 1)
}

@Test func discoverCastsFirstCheapNonland() {
    let game = table()
    let big = add(game, general)
    let small = add(game, bear)
    let land = add(game, forest)
    game.players[0].library = [big, small, land]
    game.apply([.discover(3)], controller: 0, source: nil, x: 0)
    #expect(game.stack.last?.card == small)
    #expect(!game.battlefield.contains { $0.card == small })
    game.resolveStack()
    #expect(game.battlefield.contains { $0.card == small })
    // Země šla dospod, velká bytost zůstala.
    #expect(game.players[0].library.first == land && game.players[0].library.contains(big))
}

@Test func discoverFinishesOriginalEffectBeforeResolvingTheSpell() {
    let game = table()
    let small = add(game, bear)
    game.players[0].library = [small]
    game.push([.discover(3), .damageAllCreatures(.fixed(3), .creature, oneSided: false)], controller: 0, source: nil)
    game.resolveStack()
    #expect(game.battlefield.contains { $0.card == small && $0.damage == 0 })
    #expect(game.stack.isEmpty)
}

@Test func discoverDoesNotTapCreaturesForFreeConvoke() {
    let game = table()
    let id = put(game, bear)
    let top = add(game, card("Test", "Creature — Wurm", "{3}{G}", text: "Convoke", power: "4", toughness: "4"))
    #expect(game.cards[top].convoke)
    game.players[0].library = [top]
    game.push([.discover(4)], controller: 0, source: nil)
    game.resolveStack()
    #expect(game.battlefield.contains { $0.card == top })
    #expect(game.battlefield.contains { $0.id == id && !$0.tapped })
}

// MARK: - Kicker (CR 702.33)

private let kavu = card("Kavu Titan", "Creature — Kavu", "{1}{G}", text: "Kicker {2}{G}\nIf this spell was kicked, it enters with three +1/+1 counters on it and with trample.", power: "2", toughness: "2")
private let burst = card("Burst Lightning", "Instant", "{R}", text: "Kicker {4}\nBurst Lightning deals 2 damage to any target. If this spell was kicked, it deals 4 damage instead.")
private let rush = card("Ana Rush", "Sorcery", "{1}{G}", text: "Kicker {2}\nYou gain 2 life. If Ana Rush was kicked, draw a card.")
private let goblin = card("Kicked Goblin", "Creature — Goblin", "{1}{R}", text: "Kicker {1}{R}\nWhen this creature enters, if it was kicked, it deals 2 damage to each opponent.", power: "2", toughness: "2")

@Test func kickerIsReadAndPaid() {
    #expect(EngineCard(rush).kicker == EngineCost("{2}"))
    #expect(EngineCard(rush).kickedEffects == [.draw(.fixed(1))])
    #expect(EngineCard(rush).modes == [[.gainLife(.fixed(2))]])
    #expect(EngineCard(goblin).kickedEnters == [.damageOpponents(.fixed(2))])
    // „… instead“ je jiná verze efektu: základ zůstává, kicker se nepřidá.
    #expect(EngineCard(burst).kickedEffects.isEmpty)

    let game = table()
    game.players[0].library = (0..<5).map { _ in add(game, forest) }
    let spell = add(game, rush)
    game.players[0].hand = [spell]
    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 4)
    #expect(game.cast(0, card: spell, handIndex: 0, commanderSlot: nil, kicked: true))
    #expect(game.players[0].hand.count == 1)
    #expect(game.players[0].floating.isEmpty)

    let life = game.players[1].life
    let creature = add(game, goblin)
    game.players[0].hand = [creature]
    game.players[0].floating = Array(repeating: ManaBit.anyColor, count: 4)
    #expect(game.cast(0, card: creature, handIndex: 0, commanderSlot: nil, kicked: true))
    #expect(game.players[1].life == life - 2)
}

@Test func aiKicksWhenItCanAfford() {
    let game = table()
    for _ in 0..<4 { put(game, card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)")) }
    let creature = add(game, goblin)
    game.players[0].hand = [creature]
    let life = game.players[1].life
    game.active = 0
    game.mainPhase(0, precombat: true)
    #expect(game.players[1].life == life - 2)
}

// MARK: - Suspend (CR 702.62) a karty bez manové ceny (CR 202.1b)

private let vision = card("Ancestral Vision", "Sorcery", "", text: "Suspend 4—{U} (Rather than cast this card from your hand, pay {U} and exile it with four time counters on it. At the beginning of your upkeep, remove a time counter. When the last is removed, you may cast it without paying its mana cost.)\nTarget player draws three cards.")

@Test func suspendCountsDownAndCastsForFree() {
    let model = EngineCard(vision)
    #expect(model.noManaCost)
    #expect(model.suspend?.count == 4 && model.suspend?.cost == EngineCost("{U}"))

    let game = table()
    game.players[0].library = (0..<10).map { _ in add(game, forest) }
    put(game, card("Island", "Basic Land — Island", text: "({T}: Add {U}.)"))
    let spell = add(game, vision)
    game.players[0].hand = [spell]
    game.active = 0
    game.mainPhase(0, precombat: true)
    // Bez manové ceny se nesešle, ale suspenduje se.
    #expect(game.players[0].hand.isEmpty)
    #expect(game.players[0].suspended.map(\.time) == [4])
    for _ in 0..<3 { game.tickSuspended(0) }
    #expect(game.players[0].hand.isEmpty)
    game.tickSuspended(0)
    #expect(game.players[0].hand.count == 3)
    #expect(game.players[0].graveyard.contains(spell))
}

// MARK: - Oddanost (CR 700.5)

@Test func godIsCreatureOnlyWithEnoughDevotion() {
    let heliod = card("Heliod, Sun-Crowned", "Legendary Enchantment Creature — God", "{2}{W}", text: "Indestructible\nAs long as your devotion to white is less than five, Heliod isn't a creature.", power: "5", toughness: "5")
    let model = EngineCard(heliod)
    #expect(model.devotionCreature?.minimum == 5)
    #expect(model.support == .full)

    let game = table()
    let id = put(game, heliod)
    game.refreshStatics()
    #expect(game.battlefield.first { $0.id == id }?.isCreature == false)
    #expect(game.devotion(0, to: ManaBit.mask(["W"])) == 1)
    for _ in 0..<2 { put(game, card("Knight", "Creature — Knight", "{W}{W}", power: "2", toughness: "2")) }
    game.refreshStatics()
    #expect(game.battlefield.first { $0.id == id }?.isCreature == true)
}

// MARK: - Zkrácená jména legend (CR 201.5c) a hideaway (CR 702.75)

@Test func legendShortNameIsReadAsSelf() {
    #expect(EngineCard.legendShortName("Daxos of Meletis") == "daxos")
    #expect(EngineCard.legendShortName("Kefnet the Mindful") == "kefnet")
    #expect(EngineCard.legendShortName("Gimli of the Glittering Caves") == "gimli")
    #expect(EngineCard.legendShortName("The Balrog of Moria") == nil)
    #expect(EngineCard.legendShortName("Grizzly Bears") == nil)
    let gimli = EngineCard(card(
        "Gimli of the Glittering Caves", "Legendary Creature — Dwarf Warrior", "{1}{R}",
        text: "Whenever Gimli deals combat damage to a player, create a Treasure token.", power: "2", toughness: "2"
    ))
    #expect(gimli.unread.isEmpty)
    #expect(gimli.triggers[.combatDamage] != nil)
    // Nelegendární karta se nezkracuje (CR 201.5c platí jen pro jméno karty samotné, tady „Ghost“ je jiné slovo).
    let ghost = EngineCard(card("Ghost of the Moor", "Creature — Spirit", "{1}{W}", text: "Flying\nWhenever Ghost attacks, draw a card.", power: "1", toughness: "1"))
    #expect(ghost.triggers[.attack] == nil)
}

private let mosswort = card(
    "Mosswort Bridge", "Land", text: "Hideaway 4 (When this land enters, look at the top four cards of your library, exile one face down, then put the rest on the bottom in a random order.)\nThis land enters tapped.\n{T}: Add {G}.\n{G}, {T}: You may play the exiled card without paying its mana cost if creatures you control have total power 10 or greater."
)

@Test func hideawayLandsAreRead() {
    let bridge = EngineCard(mosswort)
    #expect(bridge.unread.isEmpty)
    #expect(bridge.triggers[.etb] == [.hideaway(4)])
    #expect(bridge.activated.first?.effects == [.playHidden])
    #expect(bridge.activated.first?.limit == .totalPower(10))
    #expect(bridge.activated.first?.tap == true)
    let heights = EngineCard(card("Windbrisk Heights", "Land", text: "Hideaway 4\nThis land enters tapped.\n{T}: Add {W}.\n{W}, {T}: You may play the exiled card without paying its mana cost if you attacked with three or more creatures this turn."))
    #expect(heights.unread.isEmpty)
    #expect(heights.activated.first?.limit == .attackedWith(3))
    let knoll = EngineCard(card("Spinerock Knoll", "Land", text: "Hideaway 4\nThis land enters tapped.\n{T}: Add {R}.\n{R}, {T}: You may play the exiled card without paying its mana cost if an opponent was dealt 7 or more damage this turn."))
    #expect(knoll.unread.isEmpty)
    #expect(knoll.activated.first?.limit == .opponentDealtDamage(7))
}

@Test func hideawayExilesBestCardAndPlaysItWhenConditionHolds() {
    let game = table()
    let colossus = add(game, card("Colossus", "Creature — Giant", "{6}{G}{G}", power: "9", toughness: "9"))
    game.players[0].library = (0..<6).map { _ in add(game, forest) } + [add(game, forest), colossus, add(game, forest)]
    let bridgeId = put(game, mosswort)
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == bridgeId }?.hidden == colossus)
    #expect(!game.players[0].library.contains(colossus))
    #expect(game.players[0].library.count == 8)
    put(game, forest)
    if let index = game.index(of: bridgeId) { game.battlefield[index].tapped = false }
    // Síla 8 < 10: schopnost nic neudělá, AI ji nepoužije.
    for _ in 0..<4 { put(game, bear) }
    game.useAbilities(0)
    #expect(!onBattlefield(game, "Colossus"))
    put(game, bear)
    game.useAbilities(0)
    game.resolveStack()
    #expect(onBattlefield(game, "Colossus"))
    #expect(game.battlefield.first { $0.id == bridgeId }?.hidden == nil)
}

@Test func hideawayConditionsTrackDamageAndAttackers() {
    let game = table()
    #expect(!game.allows(.attackedWith(3), seat: 0))
    game.players[0].attackedWithThisTurn = 3
    #expect(game.allows(.attackedWith(3), seat: 0))
    #expect(!game.allows(.opponentDealtDamage(7), seat: 0))
    game.damagePlayer(2, 7)
    #expect(game.allows(.opponentDealtDamage(7), seat: 0))
    #expect(game.players[2].life == 33)
}

// MARK: - Obecná podmínka (CR 602.5b, 207.2c, 608.2c)

@Test func activationConditionsCoverTokensLifeAndGraveyards() {
    let idol = model("Artifact", "{2}", "{T}: Draw a card. Activate only if you created a token this turn.")
    #expect(idol.unread.isEmpty)
    #expect(idol.activated.first?.limit == .createdToken)
    #expect(model("Creature — Vampire", "{1}{B}", "Sacrifice this creature: Draw a card. Activate only if an opponent has eight or more cards in their graveyard.", power: "1", toughness: "1").activated.first?.limit
        == .graveyardCards(minimum: 8, types: [], opponent: true))
    #expect(model("Creature — Human", "{W}", "{W}, {T}: Draw a card. Activate only if an opponent controls more lands than you.", power: "1", toughness: "1").activated.first?.limit == .opponentMoreLands)
    #expect(activationCondition("you have at least 7 life more than your starting life total") == .lifeAboveStart(7))
    #expect(activationCondition("you attacked this turn") == .attackedWith(1))
    #expect(activationCondition("there are seven or more cards in your graveyard") == .graveyardCards(minimum: 7, types: [], opponent: false))
    #expect(activationCondition("there are six or more creature cards in your graveyard") == .graveyardCards(minimum: 6, types: .creature, opponent: false))
    #expect(activationCondition("you control three or more lands with the same name") == .sameNameLands(3))

    let game = table()
    #expect(!game.allows(.createdToken, seat: 0))
    game.cards.append(.token(power: 1, toughness: 1, keywords: [], subtype: "soldier"))
    game.enter(game.cards.count - 1, controller: 0, token: true)
    #expect(game.allows(.createdToken, seat: 0))
    #expect(game.allows(.emptyHand, seat: 0))
    #expect(!game.allows(.opponentMoreLands, seat: 0))
    put(game, forest, seat: 1)
    #expect(game.allows(.opponentMoreLands, seat: 0))
    #expect(!game.allows(.sameNameLands(2), seat: 0))
    put(game, forest)
    put(game, forest)
    #expect(game.allows(.sameNameLands(2), seat: 0))
}

@Test func conditionalSpellEffectChecksOnResolution() {
    let mastery = model("Sorcery", "{1}{U}", "Spell mastery — If there are two or more instant and/or sorcery cards in your graveyard, draw two cards.")
    #expect(mastery.unread.isEmpty)
    #expect(mastery.modes == [[.conditional(.graveyardCards(minimum: 2, types: [.instant, .sorcery], opponent: false), [.draw(.fixed(2))])]])

    let game = table()
    game.players[0].library = (0..<10).map { _ in add(game, forest) }
    let effects = mastery.modes[0]
    game.apply(effects, controller: 0, source: nil, x: 0)
    #expect(game.players[0].hand.isEmpty)
    let sorcery = card("Divination", "Sorcery", "{2}{U}", text: "Draw two cards.")
    game.players[0].graveyard = [add(game, sorcery), add(game, sorcery)]
    game.apply(effects, controller: 0, source: nil, x: 0)
    #expect(game.players[0].hand.count == 2)
}

@Test func asLongAsUsesGeneralCondition() {
    let ghast = card("Bloodghast", "Creature — Vampire Spirit", "{B}{B}", text: "This creature can't block.\nThis creature has haste as long as an opponent has 10 or less life.", power: "2", toughness: "1")
    let parsed = EngineCard(ghast)
    #expect(parsed.anthems.first?.general == .opponentLifeAtMost(10))
    let game = table()
    let id = put(game, ghast)
    game.refreshStatics()
    #expect(game.battlefield.first { $0.id == id }?.has(.haste) == false)
    game.players[1].life = 10
    game.refreshStatics()
    #expect(game.battlefield.first { $0.id == id }?.has(.haste) == true)
}

// MARK: - Spouštěč na líznutí (nalezeno srovnáním s Forge, tools/forge-bench)

@Test func drawTriggerDoesNotDrawAgain() {
    let text = "Flying, lifelink\nWhenever you draw a card, Dream Trawler gets +1/+0 until end of turn.\nWhenever Dream Trawler attacks, draw a card."
    let trawler = card("Dream Trawler", "Creature — Sphinx", "{2}{W}{W}{U}{U}", text: text, power: "3", toughness: "5")
    let model = EngineCard(trawler)
    #expect(model.triggers[.drawCard] == [.pumpSelf(power: .fixed(1), toughness: .fixed(0), keywords: [])])
    #expect(model.triggers[.attack] == [.draw(.fixed(1))])

    // Jedno líznutí = jeden spouštěč (dřív se „whenever you draw“ spouštělo dvakrát) a knihovna ubude o jednu kartu.
    let game = table()
    put(game, trawler)
    let library = game.players[0].library.count
    let stack = game.stack.count
    game.draw(0, 1)
    #expect(game.players[0].library.count == library - 1)
    #expect(game.players[0].alive)
    #expect(game.stack.count - stack <= 1)
}

// MARK: - Spouštěče: kroky tahu, opuštění bojiště, cyklování (CR 507.1, 603.6c, 603.10a, 702.29d)

@Test func stepAndCycleTriggersAreRead() {
    let trainer = model("Creature — Human", "{1}{G}", "At the beginning of combat on your turn, put a +1/+1 counter on target creature you control.", power: "1", toughness: "1")
    #expect(trainer.unread.isEmpty)
    #expect(trainer.triggers[.beginCombat] != nil)
    #expect(model("Enchantment", "{1}{U}", "At the beginning of your draw step, scry 1.").triggers[.drawStep] != nil)
    #expect(model("Enchantment", "{1}{R}", "At the beginning of your postcombat main phase, add {R}{R}.").triggers[.postcombatMain] != nil)
    let gempalm = model("Creature — Bird", "{2}{W}", "Flying\nCycling {2}\nWhen you cycle this card, you gain 3 life.", power: "2", toughness: "2")
    #expect(gempalm.unread.isEmpty)
    #expect(gempalm.cycleEffects == [.gainLife(.fixed(3))])
    #expect(model("Enchantment", "{1}{U}", "Whenever you cycle a card, draw a card.").triggers[.cycle] == [.draw(.fixed(1))])
    #expect(model("Creature — Demon", "{1}{B}{B}", "Whenever you cycle or discard another card, each opponent loses 1 life.", power: "5", toughness: "4").triggers[.discard] != nil)
}

@Test func beginningOfCombatTriggerFiresBeforeAttacks() {
    let game = table()
    game.players[0].library = (0..<10).map { _ in add(game, forest) }
    let wall = put(game, card("Wall", "Creature — Wall", "{1}{G}", text: "Defender", power: "0", toughness: "4"))
    put(game, card("Trainer", "Enchantment", "{1}{G}", text: "At the beginning of combat on your turn, put a +1/+1 counter on target creature you control."))
    game.active = 0
    game.finishTurn(0, from: .combat)
    #expect(game.battlefield.first { $0.id == wall }?.counters == 1)
}

@Test func leavesTheBattlefieldTriggersForSelfAndOthers() {
    let watcher = model("Enchantment", "{1}{W}", "Whenever a creature you control leaves the battlefield, you gain 1 life.")
    #expect(watcher.watches.first?.event == .leaves)
    let game = table()
    game.players[0].library = (0..<10).map { _ in add(game, forest) }
    put(game, card("Watcher", "Enchantment", "{1}{W}", text: "Whenever a creature you control leaves the battlefield, you gain 1 life."))
    let scout = put(game, card("Scout", "Creature — Human", "{1}{U}", text: "When this creature leaves the battlefield, draw a card.", power: "1", toughness: "1"))
    let life = game.players[0].life
    game.remove(scout, to: .exile)
    game.resolveStack()
    #expect(game.players[0].life == life + 1)
    #expect(game.players[0].hand.count == 1)
}

@Test func creaturesFlickeringEachOtherDoNotLoop() throws {
    // Oceňování „bliknu bytost, která při příchodu blikne tuhle“ dřív skončilo přetečením zásobníku.
    let text = "When this creature enters, exile another target creature you control, then return that card to the battlefield under its owner's control."
    let game = table()
    _ = put(game, card("Blinker A", "Creature — Spirit", "{2}{W}", text: text, power: "2", toughness: "2"))
    _ = put(game, card("Blinker B", "Creature — Spirit", "{2}{W}", text: text, power: "2", toughness: "2"))
    let effects = try #require(model("Creature — Spirit", "{2}{W}", text, power: "2", toughness: "2").triggers[.etb])
    #expect(!effects.isEmpty)
    _ = game.score(effects, seat: 0, x: 0, precombat: true)
    #expect(game.flickerDepth == 0)
}
