import Testing
@testable import KartickyCore

// „Jak se dvě karty potkají“ (CardInteraction.swift): skutečné Oracle texty ze Scryfallu.

private func card(
    _ name: String, _ type: String, _ text: String, keywords: [String] = [], pt: (String, String)? = nil,
    colors: [String] = [], cmc: Double = 1
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "oracleText": .string(text),
        "keywords": .array(keywords.map(JSONValue.string)), "colors": .array(colors.map(JSONValue.string)), "cmc": .number(cmc)
    ]
    if let pt {
        json["power"] = .string(pt.0)
        json["toughness"] = .string(pt.1)
    }
    return CardPrinting(json: json)
}

private let murder = card("Murder", "Instant", "Destroy target creature.", colors: ["B"], cmc: 3)
private let colossus = card(
    "Darksteel Colossus", "Artifact Creature — Golem",
    "Trample, indestructible\nIf Darksteel Colossus would be put into a graveyard from anywhere, reveal Darksteel Colossus "
        + "and shuffle it into its owner's library instead.",
    keywords: ["Trample", "Indestructible"], pt: ("11", "11"), cmc: 11
)
private let swords = card("Swords to Plowshares", "Instant", "Exile target creature. Its controller gains life equal to its power.", colors: ["W"])
private let bolt = card("Lightning Bolt", "Instant", "Lightning Bolt deals 3 damage to any target.", colors: ["R"])
private let bears = card("Grizzly Bears", "Creature — Bear", "", pt: ("2", "2"), colors: ["G"], cmc: 2)
private let counterspell = card("Counterspell", "Instant", "Counter target spell.", colors: ["U"], cmc: 2)
private let negate = card("Negate", "Instant", "Counter target noncreature spell.", colors: ["U"], cmc: 2)
private let ulamog = card(
    "Ulamog, the Infinite Gyre", "Legendary Creature — Eldrazi",
    "When you cast this spell, destroy target permanent.\nAnnihilator 4\nIndestructible",
    keywords: ["Annihilator", "Indestructible"], pt: ("11", "11"), cmc: 11
)
private let thrun = card(
    "Thrun, the Last Troll", "Legendary Creature — Troll Shaman",
    "This spell can't be countered.\nHexproof\n{1}{G}: Regenerate Thrun.", keywords: ["Hexproof"], pt: ("4", "4"), colors: ["G"], cmc: 4
)
private let edict = card("Diabolic Edict", "Instant", "Target player sacrifices a creature of their choice.", colors: ["B"], cmc: 2)
private let typhoid = card("Typhoid Rats", "Creature — Rat", "Deathtouch", keywords: ["Deathtouch"], pt: ("1", "1"), colors: ["B"])
private let knight = card(
    "White Knight", "Creature — Human Knight", "First strike\nProtection from black",
    keywords: ["First strike", "Protection"], pt: ("2", "2"), colors: ["W"], cmc: 2
)
private let angel = card("Serra Angel", "Creature — Angel", "Flying, vigilance", keywords: ["Flying", "Vigilance"], pt: ("4", "4"), colors: ["W"], cmc: 5)
private let grasp = card("Dismember", "Instant", "Target creature gets -5/-5 until end of turn.", colors: ["B"], cmc: 3)

private func titles(_ mine: CardPrinting, _ theirs: CardPrinting) -> [String] {
    explainInteraction(mine: mine, theirs: theirs).notes.map(\.title)
}

private func texts(_ mine: CardPrinting, _ theirs: CardPrinting) -> String {
    explainInteraction(mine: mine, theirs: theirs).notes.map { $0.title + " " + $0.text }.joined(separator: "\n")
}

@Test func destroyDoesNothingToIndestructible() {
    let result = explainInteraction(mine: murder, theirs: colossus)
    #expect(result.notes.first?.title == "Murder nezničí Darksteel Colossus")
    #expect(result.notes.first?.rule == "702.12")
    #expect(result.isDirect)
}

@Test func exileBeatsIndestructible() {
    #expect(titles(swords, colossus).contains("Swords to Plowshares vyhostí Darksteel Colossus"))
}

@Test func boltKillsBearsButNotColossus() {
    #expect(titles(bolt, bears).contains("Lightning Bolt zabije Grizzly Bears"))
    #expect(titles(bolt, colossus).contains("Darksteel Colossus poškození přežije"))
}

@Test func shrinkKillsIndestructibleOnlyWhenEnough() {
    #expect(titles(grasp, ulamog).contains("Ulamog, the Infinite Gyre se zmenší, ale přežije"))
    let small = card("Indestructible Bear", "Creature — Bear", "Indestructible", keywords: ["Indestructible"], pt: ("2", "2"))
    #expect(titles(grasp, small).contains("Indestructible Bear zemře na odolnost 0"))
}

@Test func counterspellAndUncounterable() {
    #expect(titles(counterspell, thrun).contains("Thrun, the Last Troll nejde zrušit"))
    // Protikouzlo cílí kouzlo na zásobníku; hexproof chrání jen na bojišti, takže o něm nic neříká.
    #expect(!titles(counterspell, thrun).contains("Necílí, takže ochrana nepomůže"))
    let ulamogText = texts(counterspell, ulamog)
    #expect(ulamogText.contains("Counterspell zruší Ulamog, the Infinite Gyre"))
    #expect(ulamogText.contains("„When you cast“ proběhne i tak"))
    #expect(!titles(negate, bears).contains { $0.contains("zruší") })
}

@Test func hexproofStopsTargetedButNotEdict() {
    #expect(titles(murder, thrun).contains("Murder nemůže zacílit Thrun, the Last Troll"))
    #expect(!titles(murder, thrun).contains("Murder zničí Thrun, the Last Troll"))
    let edictText = texts(edict, thrun)
    #expect(edictText.contains("Necílí, takže ochrana nepomůže"))
    #expect(edictText.contains("Diabolic Edict: obětování"))
}

@Test func protectionFromBlackStopsMurderAndBlocks() {
    #expect(titles(murder, knight).contains("Murder nemůže zacílit White Knight"))
    let combat = texts(knight, typhoid)
    // Krysa nemůže blokovat rytíře s ochranou před černou.
    #expect(combat.contains("White Knight útočí, Typhoid Rats neblokuje"))
    // Rytíř blokuje krysu: poškození od černé krysy se zabrání, rytíř udeří první.
    #expect(combat.contains("Typhoid Rats zemře, White Knight přežije"))
}

@Test func flyingCantBeBlockedAndDeathtouchTrades() {
    let combat = texts(bears, angel)
    #expect(combat.contains("Serra Angel útočí, Grizzly Bears neblokuje"))
    #expect(combat.contains("Grizzly Bears zemře, Serra Angel přežije"))
    let rats = texts(typhoid, angel)
    #expect(rats.contains("Typhoid Rats (1/1) útočí, Serra Angel (4/4) blokuje"))
    #expect(rats.contains("zemřou obě"))
}

@Test func firstStrikeKillsBeforeDamage() {
    let combat = explainInteraction(mine: knight, theirs: bears).notes.filter { $0.kind == .combat }
    #expect(combat.allSatisfy { $0.text.contains("Grizzly Bears zemře, White Knight přežije") })
}

@Test func tramplePushesThroughBlocker() {
    let text = texts(colossus, bears)
    #expect(text.contains("9 poškození projde přes blokujícího na hráče (trample)"))
}

@Test func timingAndStackNotes() {
    let result = explainInteraction(mine: thrun, theirs: murder)
    let timing = result.notes.filter { $0.kind == .timing }.map(\.title)
    #expect(timing.contains("Kdy jde zahrát Murder"))
    #expect(timing.contains("Kdo odpoví později, vyhodnotí se dřív"))
    #expect(result.notes.contains { $0.title == "Thrun, the Last Troll se může regenerovat" } == false)
}

@Test func regenerationAnswersDestroyWithoutHexproof() {
    let troll = card("River Troll", "Creature — Troll", "{G}: Regenerate River Troll.", pt: ("2", "2"), colors: ["G"])
    #expect(titles(murder, troll).contains("River Troll se může regenerovat"))
}

@Test func descriptorMatching() {
    let bearCard = InteractionCard(bears, owner: .theirs)
    #expect(applies("target creature", to: bearCard) == .yes)
    #expect(applies("target nongreen creature", to: bearCard) == .no)
    #expect(applies("target artifact or enchantment", to: bearCard) == .no)
    #expect(applies("target creature with power 3 or less", to: bearCard) == .yes)
    #expect(applies("target creature with mana value 1 or less", to: bearCard) == .no)
    #expect(applies("target creature you control", to: bearCard) == .no)
    #expect(applies("target attacking creature", to: bearCard) == .maybe("když útočí"))
    #expect(applies("any target", to: bearCard) == .yes)
}

@Test func nameIsReplacedAndReminderRemoved() {
    let text = normalizedOracle("Ulamog, the Infinite Gyre can't be blocked. (Reminder.)\nThis creature has flying.", name: "Ulamog, the Infinite Gyre")
    #expect(text == "~ can't be blocked.\n~ has flying.")
}

@Test func relevantRulingsFilter() {
    let interaction = explainInteraction(mine: murder, theirs: colossus)
    let rulings = [
        CardRuling(date: "2020-01-01", text: "Indestructible permanents can't be destroyed."),
        CardRuling(date: "2020-01-02", text: "This is about mana costs.")
    ]
    #expect(relevantRulings(rulings, interaction: interaction, otherName: "Murder").map(\.date) == ["2020-01-01"])
}
