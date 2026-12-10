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

// MARK: - Zákazy na kartě mají přednost (Sigarda × Sheoldred a podobné)

private let sigarda = card(
    "Sigarda, Host of Herons", "Legendary Creature — Angel",
    "Flying, hexproof\nSpells and abilities your opponents control can't cause you to sacrifice permanents.",
    keywords: ["Flying", "Hexproof"], pt: ("5", "5"), colors: ["G", "W"], cmc: 5
)
private let sheoldred = card(
    "Sheoldred, Whispering One", "Legendary Creature — Phyrexian Praetor",
    "Swampwalk\nAt the beginning of your upkeep, return target creature card from your graveyard to the battlefield.\n"
        + "At the beginning of each opponent's upkeep, that player sacrifices a creature.",
    keywords: ["Swampwalk", "Landwalk"], pt: ("6", "6"), colors: ["B"], cmc: 7
)

@Test func sigardaStopsSheoldredSacrifice() {
    let result = explainInteraction(mine: sigarda, theirs: sheoldred)
    let all = result.notes.map { $0.title + " " + $0.text }.joined(separator: "\n")
    #expect(result.notes.first?.title == "Sigarda, Host of Herons: soupeř tě nedonutí obětovat")
    #expect(!all.contains("musí ji obětovat"))
    #expect(!all.contains("Necílí, takže ochrana nepomůže"))
    #expect(all.contains("Sheoldred, Whispering One má swampwalk"))
    // Opačně Sheoldred obětovat musí (Sigarda nic takového nedělá) a Sigarda jinak nepomáhá.
    let reverse = texts(sheoldred, sigarda)
    #expect(!reverse.contains("soupeř tě nedonutí obětovat"))
}

@Test func edictStillWorksWithoutGuard() {
    #expect(texts(edict, bears).contains("Diabolic Edict: obětování"))
    #expect(!texts(edict, bears).contains("nedonutí"))
}

@Test func grantedAndWordedHexproofCounts() {
    let shield = card("Shielded One", "Creature — Human", "Creatures you control have hexproof.", pt: ("1", "1"))
    #expect(titles(murder, shield).contains("Murder nemůže zacílit Shielded One"))
    let worded = card("Worded One", "Creature — Human", "Worded One can't be the target of spells or abilities your opponents control.", pt: ("1", "1"))
    #expect(titles(murder, worded).contains("Murder nemůže zacílit Worded One"))
}

@Test func platinumAngelStopsAltWin() {
    let angelCard = card("Platinum Angel", "Artifact Creature — Angel", "Flying\nYou can't lose the game and your opponents can't win the game.",
                         keywords: ["Flying"], pt: ("4", "4"), cmc: 7)
    let maniac = card("Laboratory Maniac", "Creature — Human Wizard",
                      "If you would draw a card while your library has no cards in it, you win the game instead.", pt: ("2", "2"), colors: ["U"])
    #expect(titles(angelCard, maniac).contains("Platinum Angel: tahle výhra neprojde"))
}

@Test func silenceAndSearchBans() {
    let abolisher = card("Grand Abolisher", "Creature — Human Cleric",
                         "During your turn, your opponents can't cast spells or activate abilities of artifacts, creatures, enchantments, or planeswalkers.",
                         pt: ("2", "2"), colors: ["W"])
    // Grand Abolisher má jiné znění („During your turn, your opponents can't cast spells“).
    let dosan = card("Dosan the Falling Leaf", "Legendary Creature — Human Monk", "Players can cast spells only during their own turns.", pt: ("2", "2"))
    _ = dosan
    #expect(titles(abolisher, counterspell).contains("V tahu Grand Abolisher se neodpovídá"))
    let stranglehold = card("Stranglehold", "Enchantment", "Your opponents can't search libraries.\nIf an opponent would begin an extra turn, that player skips that turn instead.", colors: ["R"])
    let tutor = card("Demonic Tutor", "Sorcery", "Search your library for a card, put that card into your hand, then shuffle.", colors: ["B"])
    #expect(titles(stranglehold, tutor).contains("Demonic Tutor nemůže prohledat knihovnu"))
}

@Test func preventionOnSelfStopsDamage() {
    let wall = card("Prevented Wall", "Creature — Wall", "Defender\nPrevent all damage that would be dealt to Prevented Wall.", keywords: ["Defender"], pt: ("0", "4"))
    #expect(titles(bolt, wall).contains("Poškození Prevented Wall se zabrání"))
}
