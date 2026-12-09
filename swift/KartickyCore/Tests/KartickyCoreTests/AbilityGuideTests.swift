import Testing
@testable import KartickyCore

// „Jak karta funguje“: rozbor Oracle textu bez AI (AbilityGuide.swift).

private func guide(_ name: String, _ type: String, _ text: String, keywords: [String] = []) -> AbilityGuide {
    describeAbilities(name: name, typeLine: type, oracleText: text, keywords: keywords)
}

@Test func creatureWithKeywordsEnterTriggerAndTapAbility() {
    let result = guide(
        "Llanowar Visionary", "Creature — Elf Druid",
        "Vigilance\nWhen Llanowar Visionary enters, draw a card.\n{T}: Add {G}.",
        keywords: ["Vigilance"]
    )
    #expect(result.typeNote?.hasPrefix("Tvor:") == true)
    #expect(result.lines.map(\.kind) == [.keywords, .triggered, .activated])
    #expect(result.lines[1].summary.hasPrefix("Když tahle karta přijde na bojiště:"))
    #expect(result.lines[2].summary.contains("tapni ji ({T})"))
    #expect(result.lines[1].text == "When Llanowar Visionary enters, draw a card.")
}

@Test func legendaryShortNameAndAbilityWords() {
    let result = guide(
        "Omnath, Locus of Rage", "Legendary Creature — Elemental",
        "Landfall — Whenever a land you control enters, create a 5/5 red and green Elemental creature token.\n"
            + "Whenever Omnath or another Elemental you control dies, Omnath deals 3 damage to any target.",
        keywords: ["Landfall"]
    )
    #expect(result.lines.map(\.kind) == [.triggered, .triggered])
    #expect(result.lines[0].summary.hasPrefix("Kdykoli tvoje země přijde na bojiště:"))
    #expect(result.lines[1].summary.hasPrefix("Kdykoli tahle karta zemře:"))
}

@Test func youCastTriggerHasNoWrongSubject() {
    let result = guide("Beast Whisperer", "Creature — Elf Druid", "Whenever you cast a creature spell, draw a card.")
    #expect(result.lines[0].summary.hasPrefix("Kdykoli zahraješ tvora:"))
}

@Test func upkeepTriggerAndActivatedCosts() {
    let result = guide(
        "Test", "Artifact",
        "At the beginning of your upkeep, you gain 1 life.\n{2}, {T}, Sacrifice Test: Draw a card. Activate only as a sorcery.\nPay 2 life: Scry 1."
    )
    #expect(result.lines[0].summary.hasPrefix("Proběhne na začátku tvé údržby."))
    #expect(result.lines[1].summary == "Použiješ ji jen ve svém tahu, když je prázdný stack (jako sorcery), když zaplatíš: manu {2}, tapni ji ({T}), obětuj ji.")
    #expect(result.lines[2].summary.contains("zaplať 2 životů"))
}

@Test func spellsModesPlaneswalkersAndSagas() {
    let charm = guide("Charm", "Instant", "Choose one —\n• Destroy target artifact.\n• Draw a card.")
    #expect(charm.typeNote?.hasPrefix("Instant:") == true)
    #expect(charm.lines.map(\.kind) == [.spell, .mode, .mode])

    let walker = guide("Jace", "Legendary Planeswalker — Jace", "+1: Draw a card.\n−3: Return target creature to its owner's hand.\n0: Scry 2.")
    #expect(walker.lines.map(\.kind) == [.loyalty, .loyalty, .loyalty])
    #expect(walker.lines[0].summary.contains("přidej 1 žeton věrnosti"))
    #expect(walker.lines[1].summary.contains("odeber 3 žetony věrnosti"))

    let saga = guide("Saga", "Enchantment — Saga", "(As this Saga enters…)\nI, II — Draw a card.\nIII — Exile this Saga.")
    #expect(saga.typeNote?.hasPrefix("Sága:") == true)
    #expect(saga.lines.filter { $0.kind == .chapter }.count == 2)
}

@Test func staticAbilitiesAndEmptyCards() {
    let sword = guide("Sword", "Artifact — Equipment", "Equipped creature gets +2/+2.\nEquip {2}", keywords: ["Equip"])
    #expect(sword.lines.map(\.kind) == [.staticAbility, .keywords])
    #expect(sword.lines[0].summary.hasPrefix("Platí pro tvora"))
    #expect(guide("Bears", "Creature — Bear", "").lines.isEmpty)
    #expect(describeAbilities(name: "x", typeLine: "", oracleText: nil, keywords: []).isEmpty)
}
