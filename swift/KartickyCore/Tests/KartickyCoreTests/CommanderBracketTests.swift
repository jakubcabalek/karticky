import Foundation
import Testing
@testable import KartickyCore

private func card(
    _ name: String, type: String, cost: String = "", text: String? = nil, identity: [String] = [],
    power: String? = nil, keywords: [String] = []
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array(identity.map(JSONValue.string)), "keywords": .array(keywords.map(JSONValue.string))
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power {
        json["power"] = .string(power)
        json["toughness"] = .string(power)
    }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int = 1) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let forest = card("Forest", type: "Basic Land — Forest", text: "({T}: Add {G}.)", identity: ["G"])
private let commander = card(
    "Gaddock Teeg", type: "Legendary Creature — Kithkin Advisor", cost: "{G}{W}", identity: ["G", "W"], power: "2"
)
private let bear = card("Grizzly Bears", type: "Creature — Bear", cost: "{1}{G}", power: "2")

/// Commander balíček: velitel, `extra` karty a zbytek do 99 lesy a medvědi.
private func deck(_ extra: [CardPrinting], bears: Int = 40) -> Deck {
    let filler = 99 - extra.count - bears
    return Deck(
        id: "d", name: "D", format: "commander", commander: [entry(commander)],
        main: extra.map { entry($0) } + [entry(bear, bears), entry(forest, filler)], createdAt: "", updatedAt: ""
    )
}

@Test func plainDeckIsBracketTwo() {
    let result = assessBracket(deck([]))
    #expect(result.minimum == 2)
    #expect(result.reasons.isEmpty)
    #expect(gameChangers.count == 53)
}

@Test func gameChangersRaiseTheBracket() {
    let rhystic = card("Rhystic Study", type: "Enchantment", cost: "{2}{U}")
    let tutor = card("Demonic Tutor", type: "Sorcery", cost: "{1}{B}", text: "Search your library for a card.")
    let three = assessBracket(deck([rhystic, tutor]))
    #expect(three.minimum == 3)
    #expect(three.gameChangers.sorted() == ["Demonic Tutor", "Rhystic Study"])
    // Tutor, který je Game Changer, se mezi obyčejné tutory nepočítá.
    #expect(three.tutors.isEmpty)
    let more = ["Mana Vault", "Ancient Tomb", "Smothering Tithe"].map { card($0, type: "Artifact") }
    #expect(assessBracket(deck([rhystic, tutor] + more)).minimum == 4)
}

@Test func massLandDenialAndExtraTurns() {
    let armageddon = card("Armageddon", type: "Sorcery", cost: "{3}{W}", text: "Destroy all lands.")
    #expect(isMassLandDenial(armageddon))
    let custom = card("Land Eater", type: "Sorcery", text: "Destroy all artifacts, creatures, and lands.")
    #expect(isMassLandDenial(custom))
    let wrath = card("Wrath of God", type: "Sorcery", text: "Destroy all creatures. They can't be regenerated.")
    #expect(!isMassLandDenial(wrath))
    #expect(assessBracket(deck([armageddon])).minimum == 4)

    let time = card("Time Warp", type: "Sorcery", cost: "{3}{U}{U}", text: "Target player takes an extra turn after this one.")
    #expect(givesExtraTurn(time))
    #expect(!givesExtraTurn(card("No Turns", type: "Enchantment", text: "Players can't take extra turns.")))
    #expect(assessBracket(deck([time])).minimum == 2)
    let many = (1...4).map { card("Turn \($0)", type: "Sorcery", text: "Take an extra turn after this one.") }
    // „Málo extra tahů“: dvě karty jsou pořád Bracket 2, tři až čtyři 3, pět a víc 4.
    let lots = (1...5).map { card("Turn \($0)", type: "Sorcery", text: "Take an extra turn after this one.") }
    #expect(assessBracket(deck(Array(many.prefix(2)))).minimum == 2)
    #expect(assessBracket(deck(Array(many.prefix(3)))).minimum == 3)
    #expect(assessBracket(deck(lots)).minimum == 4)
    // Ničení všeho kromě zemí (Elspeth Tirel, Scourglass) ani Ruinous Ultimatum není ničení zemí.
    let elspeth = card("Elspeth Tirel", type: "Legendary Planeswalker — Elspeth", text: "−5: Destroy all other permanents except for lands and tokens.")
    let scourglass = card("Scourglass", type: "Artifact", text: "{T}, Sacrifice Scourglass: Destroy all permanents except for artifacts and lands. Activate only during your upkeep.")
    let ultimatum = card("Ruinous Ultimatum", type: "Sorcery", text: "Destroy all nonland permanents your opponents control.")
    #expect(!isMassLandDenial(elspeth) && !isMassLandDenial(scourglass) && !isMassLandDenial(ultimatum))
}

@Test func twoCardCombos() {
    let oracle = card("Thassa's Oracle", type: "Creature — Merfolk Wizard", cost: "{U}{U}", power: "1")
    let consult = card("Demonic Consultation", type: "Instant", cost: "{B}")
    let early = assessBracket(deck([oracle, consult]))
    #expect(early.combos.count == 1)
    #expect(early.earlyCombos.count == 1)
    #expect(early.minimum == 4)

    let mikaeus = card("Mikaeus, the Unhallowed", type: "Legendary Creature — Zombie Cleric", cost: "{3}{B}{B}{B}", power: "5")
    let triskelion = card("Triskelion", type: "Artifact Creature — Construct", cost: "{6}", power: "1")
    let late = assessBracket(deck([mikaeus, triskelion]))
    #expect(late.earlyCombos.isEmpty)
    #expect(late.minimum == 3)
    // Jen jedna půlka kombinace nic nezvedá.
    #expect(assessBracket(deck([mikaeus])).combos.isEmpty)
}

@Test func tutorsAreCountedButDoNotRaise() {
    let tutor = card("Diabolic Tutor", type: "Sorcery", cost: "{2}{B}{B}", text: "Search your library for a card, put that card into your hand, then shuffle.")
    let ramp = card("Cultivate", type: "Sorcery", cost: "{2}{G}", text: "Search your library for up to two basic land cards, reveal those cards, put one onto the battlefield tapped and the other into your hand, then shuffle.")
    #expect(isTutor(tutor))
    #expect(!isTutor(ramp))
    let result = assessBracket(deck([tutor, ramp]))
    #expect(result.tutors == ["Diabolic Tutor"])
    #expect(result.minimum == 2)
}

@Test func simulationIsStableAndSane() {
    // Medvědi a lesy proti skutečným preconům: stejný výsledek pokaždé, rozumné tvary.
    let slow = deck([])
    let first = simulateBrackets(slow, games: 60)
    let again = simulateBrackets(slow, games: 60)
    #expect(first == again)
    #expect(first.totalGames == 60)
    // Precony mají bracket podle obsahu: ve vzorku jsou i Bracket 3 a 4 (Game Changery, ničení zemí).
    #expect(first.matchups.map(\.bracket).first == 2)
    #expect(first.matchups.count > 1)
    #expect(first.matchups.reduce(0) { $0 + $1.games } == 60)
    #expect(OpponentField.standard.contains { $0.bracket >= 3 })
    #expect(first.games.allSatisfy { (2...4).contains($0.tableBracket) })
    #expect(first.opponentDecks >= 12)
    #expect((1.0...4.0).contains(first.averagePlace))
    #expect(first.manaPerTurn > 0 && first.opponentManaPerTurn > 0)
    #expect(first.unreadCards.isEmpty)
    #expect(first.players == 4 && first.fairWinRate == 0.25)

    // Duel 1 na 1 proti stejným preconům: dva hráči u stolu, záznam hry to odpovídá.
    let duel = simulateBrackets(slow, players: 2, games: 30)
    #expect(duel.players == 2 && duel.fairWinRate == 0.5)
    #expect(duel.games.allSatisfy { $0.opponents.count == 1 })
    #expect((1.0...2.0).contains(duel.averagePlace))
    let replay = replayBracketGame(slow, game: duel.games[0], players: 2)
    #expect(replay.players.count == 2)
    #expect((replay.winner == 0) == duel.games[0].won)

    // Vlastní commander balíčky jako soupeři: přidají se k preconům a záznam hry je najde.
    let mine = Deck(
        id: "mine", name: "Můj balíček", format: "commander", commander: slow.commander, main: slow.main, createdAt: "", updatedAt: ""
    )
    let own = ownCommanderOpponents(for: slow, in: [slow, mine])
    #expect(own.map(\.id) == ["mine"])
    let withOwn = simulateBrackets(slow, players: 2, own: own, games: 30)
    #expect(withOwn.ownDecks == 1 && withOwn.opponentDecks == first.opponentDecks + 1)
    if let game = withOwn.games.first(where: { $0.opponents == ["Můj balíček"] }) {
        #expect(replayBracketGame(slow, game: game, players: 2, own: own).players == [slow.name, "Můj balíček"])
    }

    // Rychlá kombinace vyhrává proti preconům výrazně víc než medvědi.
    let oracle = card("Thassa's Oracle", type: "Creature — Merfolk Wizard", cost: "{U}{U}", power: "1")
    let consult = card("Demonic Consultation", type: "Instant", cost: "{B}")
    let island = card("Island", type: "Basic Land — Island", text: "({T}: Add {U}.)", identity: ["U"])
    let swamp = card("Swamp", type: "Basic Land — Swamp", text: "({T}: Add {B}.)", identity: ["B"])
    let combo = Deck(
        id: "c", name: "C", format: "commander", commander: [],
        main: [entry(oracle, 15), entry(consult, 15), entry(island, 20), entry(swamp, 20), entry(bear, 29)],
        createdAt: "", updatedAt: ""
    )
    // Kombo vyhrává proti stolům z Bracketu 2 kolem 60–65 %, tedy na hranici Bracketu 3 a 4: při 60 hrách
    // o tom rozhodovala jedna hra. Víc her a Bracket 3 nebo 4; rychlost komba hlídá kontrola výher a tahu níž.
    let fast = simulateBrackets(combo, games: 120)
    #expect(fast.comboWins > 0)
    #expect(fast.matchups[0].winRate > first.matchups[0].winRate)
    #expect(fast.playsLike >= 3)
    #expect((fast.typicalFinishTurn ?? 99) <= 8)
}

@Test func simulationListsCardsTheEngineDoesNotPlay() {
    let strange = card("Strange", type: "Enchantment", cost: "{2}{G}", text: "Whenever a player rolls a die, flip a coin.")
    let result = simulateBrackets(deck([strange]), games: 4)
    #expect(result.unreadCards == [SimulationCardNote(name: "Strange", support: .none)])
}

@Test func playsLikeFollowsTheWinRateAgainstPrecons() {
    #expect(playsLike(winRate: 0.04) == 1)
    #expect(playsLike(winRate: 0.25) == 2)
    #expect(playsLike(winRate: 0.5) == 3)
    #expect(playsLike(winRate: 0.8) == 4)
    // V duelu je vyrovnaný balíček na 50 %.
    #expect(playsLike(winRate: 0.5, players: 2) == 2)
    #expect(playsLike(winRate: 0.2, players: 2) == 1)
    #expect(playsLike(winRate: 0.9, players: 2) == 4)
}

@Test func tutorsNeverRaiseTheBracket() {
    // Od 21. 10. 2025 tutory bracket neomezují; ty nejsilnější jsou Game Changery.
    let tutors = (1...6).map {
        card("Tutor \($0)", type: "Sorcery", cost: "{2}{B}", text: "Search your library for a card, put it into your hand, then shuffle.")
    }
    let result = assessBracket(deck(tutors))
    #expect(result.minimum == 2)
    #expect(result.tutors.count == 6)
}

@Test func confidenceIntervalAroundTheWinRate() {
    let matchup = BracketMatchup(bracket: 2, games: 200, wins: 50)
    #expect(matchup.confidence.contains(0.25))
    #expect(matchup.confidence.lowerBound > 0.18 && matchup.confidence.upperBound < 0.32)
    #expect(BracketMatchup(bracket: 1, games: 0, wins: 0).confidence == 0...1)
}

@Test func deckPowerRatesAndAdvises() {
    let plain = deckPower(deck([]))
    #expect(plain.rating <= 4)
    #expect(plain.ramp.isShort && plain.draw.isShort && plain.removal.isShort)
    #expect(plain.advice.count >= 3)

    let sol = card("Sol Ring", type: "Artifact", cost: "{1}", text: "{T}: Add {C}{C}.")
    #expect(isFastMana(sol) && isRamp(sol))
    let signet = card("Arcane Signet", type: "Artifact", cost: "{2}", text: "{T}: Add one mana of any color in your commander's color identity.")
    #expect(isRamp(signet) && !isFastMana(signet))
    #expect(isCardDraw(card("Divination", type: "Sorcery", text: "Draw two cards.")))
    #expect(isRemoval(card("Swords", type: "Instant", text: "Exile target creature. Its controller gains life equal to its power.")))
    #expect(isRemoval(card("Counterspell", type: "Instant", text: "Counter target spell.")))
    #expect(!isRemoval(card("Grizzly Bears", type: "Creature — Bear")))

    let oracle = card("Thassa's Oracle", type: "Creature — Merfolk Wizard", cost: "{U}{U}", power: "1")
    let consult = card("Demonic Consultation", type: "Instant", cost: "{B}")
    let strong = ["Mana Vault", "Chrome Mox", "Mox Diamond", "Grim Monolith", "Ancient Tomb"]
        .map { card($0, type: "Artifact", cost: "{1}", text: "{T}: Add {C}{C}.") }
    let tutors = ["Demonic Tutor", "Vampiric Tutor", "Imperial Seal", "Mystical Tutor"]
        .map { card($0, type: "Sorcery", cost: "{B}", text: "Search your library for a card, then shuffle.") }
    let fast = deckPower(deck(strong + tutors + [oracle, consult]))
    #expect(fast.rating >= 8)
    #expect(fast.playstyle == .combo)
    #expect(fast.rating > plain.rating)
}

@Test func higherBracketWinRateIsExplained() {
    var simulation = BracketSimulation(
        matchups: [BracketMatchup(bracket: 2, games: 280, wins: 70), BracketMatchup(bracket: 3, games: 120, wins: 36)],
        typicalFinishTurn: 9, unfinished: 0, comboWins: 0, playsLike: 2
    )
    simulation.opponentStrength = [BracketMatchup(bracket: 2, games: 800, wins: 210), BracketMatchup(bracket: 3, games: 400, wins: 76)]
    let note = simulation.matchupNote ?? ""
    #expect(note.contains("v rámci náhody"))
    #expect(note.contains("19 %"))
    // Proti B3 hůř než proti B2: nic vysvětlovat netřeba.
    simulation.matchups[1].wins = 20
    #expect(simulation.matchupNote == nil)
}

@Test func standardFieldHasUpgradedBracket3Decks() {
    let field = OpponentField.standard
    let upgraded = field.filter { $0.name.hasSuffix("(vylepšený)") }
    #expect(upgraded.count >= 10)
    #expect(upgraded.allSatisfy { $0.bracket >= 3 })
    #expect(field.filter { !$0.name.hasSuffix("(vylepšený)") }.allSatisfy { $0.bracket == 2 })
}

@Test func upgradedPreconKeepsSizeAndColors() throws {
    let precon = try #require(OpponentDecks.all.first { $0.name == "Maestros Massacre" })
    let upgraded = try #require(UpgradedDecks.upgrade(precon))
    let size = { (deck: Deck) in deck.main.reduce(0) { $0 + $1.quantity } }
    #expect(size(upgraded.deck) == size(precon.deck))
    let identity = Set(precon.deck.commander.flatMap(\.card.colorIdentity))
    #expect(upgraded.deck.main.allSatisfy { Set($0.card.colorIdentity).isSubset(of: identity) })
    let assessment = assessBracket(upgraded.deck)
    #expect(assessment.minimum == 3)
    #expect(assessment.gameChangers.count == 3)
}
