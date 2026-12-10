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
    if let power { json["power"] = .string(power) }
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
    #expect(assessBracket(deck(Array(many.prefix(2)))).minimum == 3)
    #expect(assessBracket(deck(many)).minimum == 4)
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
    let slow = deck([])
    let first = simulateBrackets(slow, gamesPerBracket: 100)
    let again = simulateBrackets(slow, gamesPerBracket: 100)
    #expect(first == again)
    #expect(first.totalGames == 300)
    #expect(first.matchups.map(\.bracket) == [1, 2, 3])
    // Proti silnějším soupeřům vyhrává míň.
    #expect(first.matchups[0].winRate >= first.matchups[2].winRate)
    // Obyčejný balíček s medvědy proti Bracketu 3 nevyhrává.
    #expect(first.matchups[2].winRate < 0.4)
    #expect(first.playsLike <= 2)

    // Rychlá kombinace vyhrává proti Bracketu 3 výrazně víc než medvědi.
    let oracle = card("Thassa's Oracle", type: "Creature — Merfolk Wizard", cost: "{U}{U}", power: "1")
    let consult = card("Demonic Consultation", type: "Instant", cost: "{B}")
    let island = card("Island", type: "Basic Land — Island", text: "({T}: Add {U}.)", identity: ["U"])
    let swamp = card("Swamp", type: "Basic Land — Swamp", text: "({T}: Add {B}.)", identity: ["B"])
    let combo = Deck(
        id: "c", name: "C", format: "commander", commander: [],
        main: [entry(oracle, 15), entry(consult, 15), entry(island, 20), entry(swamp, 20), entry(bear, 29)],
        createdAt: "", updatedAt: ""
    )
    let fast = simulateBrackets(combo, gamesPerBracket: 100)
    #expect(fast.comboWins > 0)
    #expect(fast.matchups[2].winRate > first.matchups[2].winRate)
    #expect(fast.playsLike == 4)
}

@Test func simulatedCardReadsText() {
    let draw = SimulatedCard(card("Divination", type: "Sorcery", cost: "{2}{U}", text: "Draw two cards."), commanderIdentity: [])
    #expect(draw.draws == 2)
    let drain = SimulatedCard(card("Drain", type: "Sorcery", text: "Each opponent loses 3 life. You gain life equal to the life lost this way."), commanderIdentity: [])
    #expect(drain.drain == 3)
    let ramp = SimulatedCard(card("Rampant Growth", type: "Sorcery", cost: "{1}{G}", text: "Search your library for a basic land card, put that card onto the battlefield tapped, then shuffle."), commanderIdentity: [])
    #expect(ramp.rampLands == 1)
    #expect(SimulatedCard(bear, commanderIdentity: []).power == 2)
}

@Test func playsLikePicksTheFairestBracket() {
    func matchups(_ rates: [Int]) -> [BracketMatchup] {
        rates.enumerated().map { BracketMatchup(bracket: $0.offset + 1, games: 100, wins: $0.element) }
    }
    #expect(playsLike(matchups([20, 10, 5])) == 1)
    #expect(playsLike(matchups([45, 27, 12])) == 2)
    #expect(playsLike(matchups([70, 50, 26])) == 3)
    #expect(playsLike(matchups([90, 80, 60])) == 4)
}

@Test func fourTutorsMeanBracketThree() {
    let tutors = (1...4).map {
        card("Tutor \($0)", type: "Sorcery", cost: "{2}{B}", text: "Search your library for a card, put it into your hand, then shuffle.")
    }
    let result = assessBracket(deck(tutors))
    #expect(result.minimum == 3)
    #expect(assessBracket(deck(Array(tutors.prefix(3)))).minimum == 2)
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
