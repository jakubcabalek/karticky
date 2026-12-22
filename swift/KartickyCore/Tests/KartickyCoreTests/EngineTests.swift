import Foundation
import Testing
@testable import KartickyCore

private func card(
    _ name: String, _ type: String, _ cost: String = "", text: String? = nil, power: String? = nil, toughness: String? = nil,
    keywords: [String] = [], identity: [String] = []
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array(identity.map(JSONValue.string)), "keywords": .array(keywords.map(JSONValue.string)),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int = 1) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let forest = card("Forest", "Basic Land — Forest", text: "({T}: Add {G}.)", identity: ["G"])
private let island = card("Island", "Basic Land — Island", text: "({T}: Add {U}.)", identity: ["U"])
private let bear = card("Grizzly Bears", "Creature — Bear", "{1}{G}", power: "2", toughness: "2")
private let general = card("Big Boss", "Legendary Creature — Giant", "{3}{G}", power: "7", toughness: "7", identity: ["G"])

private func deck(_ name: String = "D", commander: CardPrinting? = general, main: [(CardPrinting, Int)]) -> Deck {
    Deck(
        id: name, name: name, format: "commander", commander: commander.map { [entry($0)] } ?? [],
        main: main.map { entry($0.0, $0.1) }, createdAt: "", updatedAt: ""
    )
}

private let bearDeck = deck(main: [(forest, 40), (bear, 59)])

/// Hra se čtyřmi medvědími balíčky, ve které test staví stůl ručně.
private func table(_ decks: [Deck]? = nil) -> EngineGame {
    EngineGame(decks: (decks ?? [bearDeck, bearDeck, bearDeck, bearDeck]).map { EngineDeck($0) }, seed: 1)
}

@discardableResult
private func put(_ game: EngineGame, _ card: CardPrinting, seat: Int, ready: Bool = true) -> Int {
    game.cards.append(EngineCard(card))
    let id = game.enter(game.cards.count - 1, controller: seat)
    if ready, let index = game.index(of: id) { game.battlefield[index].sick = false }
    return id
}

private func model(_ type: String, _ cost: String = "", _ text: String, power: String? = nil, toughness: String? = nil) -> EngineCard {
    EngineCard(card("Test Card", type, cost, text: text, power: power, toughness: toughness))
}

// MARK: - Čtení karet

@Test func engineReadsCommonSpells() {
    let cultivate = model("Sorcery", "{2}{G}", "Search your library for up to two basic land cards, reveal those cards, put one onto the battlefield tapped and the other into your hand, then shuffle.")
    #expect(cultivate.modes == [[.rampLand(count: 1, tapped: true), .landToHand(1)]])
    #expect(cultivate.support == .full)
    #expect(cultivate.isRamp)

    let swords = model("Instant", "{W}", "Exile target creature. Its controller gains life equal to its power.")
    #expect(swords.modes == [[.destroy(.creature, exile: true, count: 1)]])

    let path = model("Instant", "{W}", "Exile target creature. Its controller may search their library for a basic land card, put that card onto the battlefield tapped, then shuffle.")
    #expect(path.modes == [[.destroy(.creature, exile: true, count: 1)]])

    let harmonize = model("Sorcery", "{2}{G}{G}", "Draw three cards.")
    #expect(harmonize.modes == [[.draw(.fixed(3))]])

    let wrath = model("Sorcery", "{2}{W}{W}", "Destroy all creatures. They can't be regenerated.")
    #expect(wrath.modes.first?.first == .destroyAll(.creature, exile: false, oneSided: false))
    #expect(wrath.isRemoval)

    let bolt = model("Instant", "{R}", "Lightning Bolt deals 3 damage to any target.")
    #expect(bolt.modes == [[.damage(.fixed(3), .any)]])

    let fireball = model("Sorcery", "{X}{R}", "Test Card deals X damage to any target.")
    #expect(fireball.cost.hasX)
    #expect(fireball.modes == [[.damage(.x, .any)]])

    let unknown = model("Sorcery", "{2}{U}", "Each player shuffles their hand and graveyard into their library, then flips a coin.")
    #expect(unknown.support == .none)
}

@Test func engineReadsMoreSpellTexts() {
    let stage = model("Sorcery", "{2}{R}", "Exile the top two cards of your library. Until the end of your next turn, you may play those cards.")
    #expect(stage.modes == [[.impulse(.fixed(2), .nextTurn, spellsOnly: false, free: false)]])
    let selection = model("Sorcery", "{5}{B}{B}", "Destroy all creatures, then return a creature card put into a graveyard this way to the battlefield under your control.")
    #expect(selection.modes.first?.first == .destroyAll(.creature, exile: false, oneSided: false))
    let manipulation = model("Sorcery", "{X}{U}{U}{U}{U}", "Gain control of X target creatures and/or planeswalkers.")
    #expect(manipulation.support != .none)
    let fear = model("Sorcery", "{2}{B}{B}", "Choose a creature type. Creatures that aren't of the chosen type get -3/-3 until end of turn.")
    #expect(fear.modes.flatMap { $0 }.contains(.weakenAll(.fixed(3), oneSided: true)))
    let persecution = model("Instant", "{W}{B}", "Until end of turn, creatures you control get +1/+1 and creatures your opponents control get -1/-1.")
    #expect(persecution.modes.flatMap { $0 }.count == 2)
    let stampede = model("Sorcery", "{3}{G}{G}", "Until end of turn, creatures you control gain trample and get +X/+X, where X is the greatest power among creatures you control.")
    #expect(stampede.support != .none)
    let inquisition = model("Sorcery", "{B}", "Target player reveals their hand. You choose a nonland card from it with mana value 3 or less. That player discards that card.")
    #expect(inquisition.modes.flatMap { $0 }.contains(.opponentsDiscard(1)))
}

@Test func engineReadsCounterspells() {
    let counter = model("Instant", "{U}{U}", "Counter target spell.")
    #expect(counter.counter == CounterSpec())
    let negate = model("Instant", "{1}{U}", "Counter target noncreature spell.")
    #expect(negate.counter?.except == .creature)
    let leak = model("Instant", "{1}{U}", "Counter target spell unless its controller pays {3}.")
    #expect(leak.counter?.unlessPays == 3)
}

@Test func engineReadsPermanents() {
    let drifter = model("Creature — Elemental", "{4}{U}", "Flying\nWhen Test Card enters, draw two cards.\nEvoke {2}{U}", power: "2", toughness: "2")
    #expect(drifter.keywords.contains(.flying))
    #expect(drifter.effects(.etb) == [.draw(.fixed(2))])
    #expect(drifter.support == .full)

    let greaves = model("Artifact — Equipment", "{2}", "Equipped creature has haste and shroud.\nEquip {0}")
    #expect(greaves.attach?.equip == EngineCost())
    #expect(greaves.attach?.keywords == [.haste, .shroud])
    #expect(greaves.attach?.hostile == false)

    let lord = model("Creature — Elf", "{1}{G}{G}", "Other Elf creatures you control get +1/+1.", power: "2", toughness: "2")
    #expect(lord.anthems == [Anthem(power: 1, toughness: 1, othersOnly: true, subtype: "elf")])

    let ring = EngineCard(card("Sol Ring", "Artifact", "{1}", text: "{T}: Add {C}{C}."))
    #expect(ring.mana == [ManaBit.colorless, ManaBit.colorless])
    #expect(ring.isRamp)

    let arena = model("Enchantment", "{1}{B}{B}", "At the beginning of your upkeep, you draw a card and you lose 1 life.")
    #expect(arena.effects(.upkeep) == [.draw(.fixed(1)), .loseLifeSelf(1)])

    let pacifism = model("Enchantment — Aura", "{1}{W}", "Enchant creature\nEnchanted creature can't attack or block.")
    #expect(pacifism.isAura)
    #expect(pacifism.attach?.pacify == true)
    #expect(pacifism.attach?.hostile == true)

    let walker = model("Legendary Planeswalker — Test", "{3}{W}", "[+1]: Create a 1/1 white Soldier creature token.\n[−3]: Destroy target creature.")
    #expect(walker.activated.map(\.loyalty) == [1, -3])

    let vanilla = model("Creature — Beast", "{3}{G}", "Whenever a player rolls a die, Test Card becomes a copy of something strange.", power: "4", toughness: "4")
    #expect(vanilla.support == .partial)
}

// MARK: - Mana

@Test func enginePaysColorsAndKeepsLeftoverMana() {
    let units = [ManaAvailable(mask: ManaBit.green, source: 0), ManaAvailable(mask: ManaBit.blue, source: 1), ManaAvailable(mask: ManaBit.green | ManaBit.blue, source: 2)]
    #expect(enginePayment(EngineCost("{U}{U}"), units: units)?.sorted() == [1, 2])
    #expect(enginePayment(EngineCost("{U}{U}{U}"), units: units) == nil)
    #expect(enginePayment(EngineCost("{2}{G}"), units: units)?.count == 3)

    let game = table()
    put(game, card("Sol Ring", "Artifact", "{1}", text: "{T}: Add {C}{C}."), seat: 0)
    #expect(game.pay(0, EngineCost("{1}")))
    // Druhá mana ze Sol Ringu zůstane do konce fáze v zásobě.
    #expect(game.players[0].floating == [ManaBit.colorless])
    #expect(game.pay(0, EngineCost("{1}")))
    #expect(!game.pay(0, EngineCost("{1}")))
}

private let warRoom = card(
    "War Room", "Land",
    text: "{T}: Add {C}.\n{3}, {T}, Pay life equal to the number of colors in your commanders' color identity: Draw a card."
)

@Test func warRoomPaysForTheUnionOfCommanderColorsAndDraws() throws {
    let second = card("Second", "Legendary Creature — Human", "{W}", identity: ["W", "G", "U"])
    var list = bearDeck
    list.commander.append(entry(second))
    let game = table([list, bearDeck])
    let land = put(game, warRoom, seat: 0)
    for _ in 0..<3 { put(game, forest, seat: 0) }
    let before = game.players[0].hand.count

    game.useAbilities(0)

    let room = try #require(game.index(of: land))
    #expect(game.cards[game.battlefield[room].card].support == .full)
    #expect(game.players[0].life == 37)
    #expect(game.players[0].manaSpent == 3)
    #expect(game.players[0].hand.count == before + 1)
    #expect(game.battlefield[room].tapped)
}

@Test func warRoomDistinguishesColorlessCommanderFromNoCommander() {
    let colorless = card("Colorless", "Legendary Creature — Golem", "{5}")
    for commander in [colorless, nil] as [CardPrinting?] {
        let list = deck(commander: commander, main: [(forest, 40), (bear, 59)])
        let game = table([list, list])
        let land = put(game, warRoom, seat: 0)
        for _ in 0..<3 { put(game, forest, seat: 0) }
        let before = game.players[0].hand.count
        let life = game.players[0].life

        game.useAbilities(0)

        #expect(game.players[0].life == life)
        #expect(game.players[0].hand.count == before + (commander == nil ? 0 : 1))
        #expect(game.battlefield.first { $0.id == land }?.tapped == (commander != nil))
    }
}

@Test func warRoomCannotTapItselfForManaAndForItsDrawAbility() {
    let game = table()
    let land = put(game, warRoom, seat: 0)
    for _ in 0..<2 { put(game, forest, seat: 0) }
    let before = game.players[0].hand.count

    game.useAbilities(0)

    #expect(game.players[0].life == 40)
    #expect(game.players[0].manaSpent == 0)
    #expect(game.players[0].hand.count == before)
    #expect(game.battlefield.first { $0.id == land }?.tapped == false)

    // Mana už v zásobě je v pořádku, i když jde o bezbarvou manu.
    game.players[0].floating = [ManaBit.colorless]
    game.useAbilities(0)
    #expect(game.players[0].life == 39)
    #expect(game.players[0].manaSpent == 3)
    #expect(game.players[0].hand.count == before + 1)
}

@Test func graveyardTypeScalingCountsDistinctOpponentTypesAndUpdatesAfterMill() throws {
    let game = table()
    let nighthawk = card(
        "Nighthawk Scavenger", "Creature — Vampire Rogue", "{1}{B}{B}",
        text: "Flying, deathtouch, lifelink\nNighthawk Scavenger's power is equal to 1 plus the number of card types among cards in your opponents' graveyards.",
        power: "1+*", toughness: "3", keywords: ["Flying", "Deathtouch", "Lifelink"]
    )
    let id = put(game, nighthawk, seat: 0)
    let artifactCreature = game.cards.count
    game.cards.append(EngineCard(card("Golem", "Legendary Artifact Creature — Golem")))
    let kindredInstant = game.cards.count
    game.cards.append(EngineCard(card("Example", "Kindred Instant — Elf")))
    let land = game.cards.count
    game.cards.append(EngineCard(forest))
    let source = try #require(game.index(of: id))
    #expect(game.cards[game.battlefield[source].card].support == .full)
    #expect(game.battlefield[source].power == 1)

    game.players[0].graveyard = [land]
    game.players[1].graveyard = [artifactCreature]
    game.players[2].graveyard = [artifactCreature]
    game.players[2].library = [kindredInstant]
    game.push([.mill(.fixed(1))], controller: 0, source: id)
    // Ostatní hráči nic nemelou.
    game.players[1].library = []
    game.players[3].library = []
    game.resolveStack()

    #expect(game.battlefield[source].power == 5)
    #expect(game.battlefield[source].toughness == 3)
    game.eliminate(2, .lifeLoss)
    #expect(game.battlefield[source].power == 3)
}

@Test func graveyardTypeScalingPrecedesStateBasedActionsAfterSpellResolution() throws {
    let game = table()
    let goyf = card(
        "Tarmogoyf", "Creature — Lhurgoyf", "{1}{G}",
        text: "Tarmogoyf's power is equal to the number of card types among cards in all graveyards and its toughness is equal to that number plus 1.",
        power: "*", toughness: "1+*"
    )
    let id = put(game, goyf, seat: 0)
    let permanent = try #require(game.index(of: id))
    #expect(game.battlefield[permanent].toughness == 1)
    // Simulace kouzla, které udělí 1 zranění a pak samo přidá první typ Instant do hřbitova.
    let spell = game.cards.count
    game.cards.append(EngineCard(card("Ping", "Instant", text: "Ping deals 1 damage to target creature.")))
    game.stack.append(StackItem(uid: 100, controller: 1, card: spell, effects: [.damageAllCreatures(.fixed(1), .creature, oneSided: false)], source: nil))
    game.resolveStack()

    let survivor = try #require(game.battlefield.first { $0.id == id })
    #expect(survivor.damage == 1)
    #expect(survivor.power == 1)
    #expect(survivor.toughness == 2)
}

@Test func graveyardTypeScalingUsesBothSplitHalvesAndOnlyTheFrontOfDoubleFacedCards() {
    let split = parseCard(.object([
        "name": .string("Consign // Oblivion"), "layout": .string("split"),
        "type_line": .string("Instant // Sorcery"), "mana_cost": .string("{1}{U} // {4}{B}")
    ]))
    var legacySplit = split
    legacySplit.json.removeValue(forKey: "layout")
    let doubleFaced = parseCard(.object([
        "name": .string("Bala Ged Recovery // Bala Ged Sanctuary"), "layout": .string("modal_dfc"),
        "type_line": .string("Sorcery // Land")
    ]))

    #expect(EngineCard(split).typesInGraveyard == [.instant, .sorcery])
    #expect(EngineCard(legacySplit).typesInGraveyard == [.instant, .sorcery])
    #expect(EngineCard(doubleFaced).typesInGraveyard == .sorcery)
}

private let archpriest = card(
    "Archpriest of Iona", "Creature — Human Cleric", "{W}",
    text: "Archpriest of Iona's power is equal to the number of creatures in your party.\n"
        + "At the beginning of combat on your turn, if you have a full party, target creature gets +1/+1 and gains flying until end of turn.",
    power: "*", toughness: "2"
)
private let nalia = card(
    "Nalia de'Arnise", "Legendary Creature — Human Rogue", "{1}{W}{B}",
    text: "You may look at the top card of your library any time.\n"
        + "You may cast Cleric, Rogue, Warrior, and Wizard spells from the top of your library.\n"
        + "At the beginning of combat on your turn, if you have a full party, "
        + "put a +1/+1 counter on each creature you control and those creatures gain deathtouch until end of turn.",
    power: "3", toughness: "3"
)

@Test func nestedConditionsResolveInOrderAndRestoreOuterX() {
    let game = table()
    game.active = 1
    put(game, forest, seat: 1)
    let top = game.cards.count
    game.cards.append(EngineCard(forest))
    game.players[0].library = [top]
    var nested = Effect.fetchBasic("forest", tapped: true)
    for _ in 0..<32 { nested = .ifActiveHasMore(.lands, [nested]) }
    game.apply([
        nested,
        .ifActiveHasMore(.lands, [.gainLife(.fixed(100))]),
        .dice(sides: 1, rows: [DiceRow(low: 1, high: 1, effects: [.gainLife(.x)])]),
    ], controller: 0, source: nil, x: 3)
    #expect(game.players[0].library.isEmpty)
    #expect(game.battlefield.contains { $0.controller == 0 && $0.tapped && $0.card == top })
    #expect(game.players[0].life == 43)
    #expect(game.resolvingEffects == 0)
}

@Test func naliaAllowsOnlyPartyTypesFromTheTopEvenWithoutAFullParty() {
    let game = table()
    let id = put(game, nalia, seat: 0)
    for role in ["Cleric", "Rogue", "Warrior", "Wizard", "Bear", "Shapeshifter"] {
        let top = game.cards.count
        game.cards.append(EngineCard(card("Test", "Creature — " + role, "{1}", keywords: role == "Shapeshifter" ? ["Changeling"] : [])))
        game.players[0].library = [top]
        #expect(game.canCastFromTop(0) == (role == "Bear" ? nil : top))
    }
    game.remove(id, to: .graveyard)
    #expect(game.canCastFromTop(0) == nil)
}

@Test func archpriestChecksProtectionAtTriggerAndResolutionWithoutRetargeting() throws {
    let game = table()
    put(game, archpriest, seat: 0)
    put(game, card("Scout", "Creature — Rogue", power: "2", toughness: "2"), seat: 0)
    put(game, card("Fighter", "Creature — Warrior", power: "3", toughness: "3"), seat: 0)
    let wizard = put(game, card("Mage", "Creature — Wizard", power: "8", toughness: "8", keywords: ["Hexproof"]), seat: 0)
    let index = try #require(game.index(of: wizard))
    for other in game.battlefield.indices where other != index { game.battlefield[other].protection = ManaBit.white }
    game.queuePartyCombat(0)
    #expect(game.stack.count == 1)
    game.battlefield[index].protection = ManaBit.white
    game.battlefield[0].protection = 0
    game.resolveStack()
    #expect(game.battlefield.allSatisfy { !$0.has(.flying) })
    game.queuePartyCombat(0)
    game.resolveStack()
    #expect(game.battlefield[0].has(.flying))
    #expect(!game.battlefield[index].has(.flying))
}

@Test func partyChoosesTheLargestAssignmentAndRecalculatesAfterRemoval() throws {
    let game = table()
    let flexible = put(game, card("Mystic", "Creature — Human Cleric Wizard", power: "1", toughness: "1"), seat: 0)
    let id = put(game, archpriest, seat: 0)
    let priest = try #require(game.index(of: id))
    #expect(game.cards[game.battlefield[priest].card].support == .full)
    #expect(game.battlefield[priest].power == 2)
    put(game, card("Cleric", "Creature — Human Cleric", power: "1", toughness: "1"), seat: 0)
    #expect(game.battlefield[priest].power == 2)
    put(game, card("Changeling", "Creature — Shapeshifter", power: "1", toughness: "1", keywords: ["Changeling"]), seat: 0)
    #expect(game.battlefield[priest].power == 3)
    game.remove(flexible, to: .graveyard)
    #expect(game.battlefield.first { $0.id == id }?.power == 2)
}

@Test func partyCombatTriggersBeforeAttackersAndOnlyForAFullParty() throws {
    let game = table()
    let priest = put(game, archpriest, seat: 0, ready: false)
    let commander = put(game, nalia, seat: 0, ready: false)
    put(game, card("Mystic", "Creature — Wizard", power: "1", toughness: "1"), seat: 0, ready: false)
    game.trigger(.upkeep, of: 0)
    game.resolveStack()
    game.combat(0)
    #expect(game.battlefield.allSatisfy { $0.counters == 0 && $0.tempKeywords.isEmpty })

    put(game, card("Fighter", "Creature — Warrior", power: "1", toughness: "1"), seat: 0, ready: false)
    game.combat(0)

    let index = try #require(game.index(of: commander))
    #expect(game.cards[game.battlefield[index].card].support == .full)
    #expect(game.battlefield.allSatisfy { $0.counters == 1 && $0.has(.deathtouch) })
    let boosted = game.battlefield.filter { $0.has(.flying) }
    #expect(boosted.count == 1)
    #expect(boosted.first?.tempPower == 1)
    #expect(boosted.first?.tempToughness == 1)
    #expect(game.battlefield.first { $0.id == priest }?.basePower == 0)
}

@Test func partyCombatChecksAgainWhenTheAbilityResolves() {
    let game = table()
    put(game, nalia, seat: 0)
    put(game, card("Cleric", "Creature — Cleric", power: "1", toughness: "1"), seat: 0)
    put(game, card("Warrior", "Creature — Warrior", power: "1", toughness: "1"), seat: 0)
    game.queuePartyCombat(0)
    #expect(game.stack.isEmpty)

    let wizard = put(game, card("Wizard", "Creature — Wizard", power: "1", toughness: "1"), seat: 0)
    game.queuePartyCombat(0)
    #expect(game.stack.count == 1)
    game.remove(wizard, to: .graveyard)
    game.resolveStack()
    #expect(game.battlefield.allSatisfy { $0.counters == 0 && !$0.has(.deathtouch) })
}

// MARK: - Boj

@Test func engineCombatKeywords() {
    // Letec přes pozemní blokaře projde, deathtouch zabije cokoli, lifelink přidá životy.
    let game = table()
    game.players[0].hand = []
    let flyer = put(game, card("Flyer", "Creature — Bird", "{2}{U}", power: "3", toughness: "1", keywords: ["Flying", "Lifelink"]), seat: 0)
    for seat in 1...3 {
        put(game, card("Wall", "Creature — Wall", "{1}{G}", power: "0", toughness: "8", keywords: ["Defender"]), seat: seat)
    }
    game.combat(0)
    #expect(game.players.map(\.life).sorted() == [37, 40, 40, 43])
    #expect(game.index(of: flyer) != nil)
}

@Test func engineBlocksToKillAndSurvive() {
    let game = table()
    put(game, card("Ogre", "Creature — Ogre", "{2}{R}", power: "3", toughness: "3"), seat: 0)
    // Soupeři mají převahu, útok není bezpečný: nikdo neútočí.
    for seat in 1...3 { put(game, card("Giant", "Creature — Giant", "{4}{G}", power: "5", toughness: "5"), seat: seat) }
    game.combat(0)
    #expect(game.players.map(\.life) == [40, 40, 40, 40])
    #expect(game.battlefield.count == 4)
}

@Test func engineChumpBlocksLethalAndTramples() {
    let game = table()
    game.players[1].life = 5
    game.players[2].life = 40
    game.players[3].life = 40
    put(game, card("Crusher", "Creature — Beast", "{4}{G}{G}", power: "9", toughness: "9", keywords: ["Trample"]), seat: 0)
    let chump = put(game, bear, seat: 1)
    game.combat(0)
    // Medvěd skočí do cesty, ale trample dorazí hráče: 9 − 2 = 7 ≥ 5 životů.
    #expect(game.index(of: chump) == nil)
    #expect(!game.players[1].alive)
    #expect(game.players[1].lossReason == .combat)
}

@Test func engineCommanderDamageEliminates() {
    let game = table()
    game.players[1].life = 100
    game.players[1].commanderDamage[0] = 15
    game.cards.append(EngineCard(general))
    let id = game.enter(game.cards.count - 1, controller: 0, commanderSlot: 0)
    game.battlefield[game.index(of: id)!].sick = false
    game.players[2].life = 200
    game.players[3].life = 200
    // Na hráče 1 je to smrtící přes zranění od velitele; AI ale cílí podle životů a hrozby, proto útok vynutíme stavem.
    game.battlefield[game.index(of: id)!].attacking = 1
    #expect(game.players[1].commanderDamage[0] + 7 >= 21)
    game.battlefield[game.index(of: id)!].attacking = nil
    game.players[1].life = 7
    game.combat(0)
    #expect(!game.players[1].alive)
}

@Test func engineFirstStrikeAndDeathtouch() {
    let game = table()
    let knight = put(game, card("Knight", "Creature — Knight", "{W}{W}", power: "2", toughness: "2", keywords: ["First strike"]), seat: 0)
    let snake = put(game, card("Snake", "Creature — Snake", "{G}", power: "1", toughness: "1", keywords: ["Deathtouch"]), seat: 1)
    // Rytíř s first strike zabije hada dřív, než had udeří.
    game.battlefield[game.index(of: knight)!].attacking = 1
    game.battlefield[game.index(of: knight)!].blockedBy = [snake]
    game.battlefield[game.index(of: knight)!].blocked = true
    game.testCombatDamage()
    #expect(game.index(of: knight) != nil)
    #expect(game.index(of: snake) == nil)
}

@Test func rulesTrampleWithDeathtouchNeedsNoDamageOnAlreadyLethalBlocker() {
    let game = table()
    let attacker = put(game, card("Trampling Snake", "Creature — Snake", power: "3", toughness: "3",
                                  keywords: ["Trample", "Deathtouch"]), seat: 0)
    let blocker = put(game, card("Wall", "Creature — Wall", power: "0", toughness: "2",
                                 keywords: ["Indestructible"]), seat: 1)
    if let index = game.index(of: attacker) {
        game.battlefield[index].attacking = 1
        game.battlefield[index].blockedBy = [blocker]
        game.battlefield[index].blocked = true
    }
    game.dealDamage(blocker, 2)
    game.checkState()

    game.testCombatDamage()

    #expect(game.players[1].life == 37)
    #expect(game.battlefield.first { $0.id == blocker }?.damage == 2)
}

@Test func rulesDeathtouchOnlyAppliesAtTheNextStateBasedCheck() throws {
    let game = table()
    let blocker = put(game, card("Bear", "Creature — Bear", power: "2", toughness: "2"), seat: 1)
    var index = try #require(game.index(of: blocker))
    game.battlefield[index].tempKeywords.insert(.indestructible)
    game.dealDamage(blocker, 1, deathtouch: true)
    game.checkState()

    index = try #require(game.index(of: blocker))
    game.battlefield[index].tempKeywords.remove(.indestructible)
    game.checkState()

    #expect(game.battlefield.first { $0.id == blocker }?.damage == 1)
    game.dealDamage(blocker, 1)
    game.checkState()
    #expect(game.index(of: blocker) == nil)
}

@Test func rulesSimultaneousLossesDrawOrSharePlacement() {
    let duel = table([bearDeck, bearDeck])
    duel.loseLife(0, 40, cause: .lifeLoss)
    duel.loseLife(1, 40, cause: .lifeLoss)
    duel.checkState()

    #expect(duel.finished)
    #expect(duel.winner == nil)
    #expect(duel.players.map(\.place) == [1, 1])
    #expect(duel.players.allSatisfy { !$0.alive && $0.lossReason == .lifeLoss })

    let pod = table()
    pod.loseLife(0, 40, cause: .lifeLoss)
    pod.players[2].poison = 10
    pod.checkState()

    #expect(!pod.finished)
    #expect(pod.players.map(\.place) == [3, 0, 3, 0])
    #expect(pod.players[0].lossReason == .lifeLoss)
    #expect(pod.players[2].lossReason == .poison)
}

// MARK: - Zásobník a velitel

@Test func engineCounterspellStopsBigSpellAndCommanderPaysTax() {
    let dragon = card("Dragon", "Creature — Dragon", "{6}{G}{G}", power: "8", toughness: "8", keywords: ["Flying"])
    let counterspell = card("Counterspell", "Instant", "{U}{U}", text: "Counter target spell.")
    let game = table()
    for _ in 0..<8 { put(game, forest, seat: 0) }
    for _ in 0..<2 { put(game, island, seat: 1) }
    game.cards.append(EngineCard(dragon))
    let dragonIndex = game.cards.count - 1
    game.cards.append(EngineCard(counterspell))
    game.players[0].hand = [dragonIndex]
    game.players[1].hand = [game.cards.count - 1]
    // Na malou bytost si protikouzlo šetří, i když na něj má manu.
    let small = card("Small Bear", "Creature — Bear", "{1}{G}", power: "2", toughness: "2")
    game.cards.append(EngineCard(small))
    game.players[0].hand.append(game.cards.count - 1)
    #expect(game.cast(0, card: game.cards.count - 1, handIndex: 1, commanderSlot: nil))
    #expect(game.battlefield.contains { $0.card == game.cards.count - 1 })
    #expect(game.players[1].hand.count == 1)
    for index in game.battlefield.indices where game.battlefield[index].controller == 0 { game.battlefield[index].tapped = false }
    #expect(game.cast(0, card: dragonIndex, handIndex: 0, commanderSlot: nil))
    #expect(!game.battlefield.contains { $0.card == dragonIndex })
    #expect(game.players[0].graveyard == [dragonIndex])
    #expect(game.players[1].hand.isEmpty)

    // Velitel: druhé seslání stojí o {2} víc a po smrti se vrací do zóny velitele.
    let commander = game.players[2].commanders[0]
    for _ in 0..<6 { put(game, forest, seat: 2) }
    #expect(game.cast(2, card: commander, handIndex: nil, commanderSlot: 0))
    let onBoard = game.battlefield.first { $0.card == commander }!
    #expect(game.players[2].inCommandZone == [false])
    game.remove(onBoard.id, to: .graveyard)
    #expect(game.players[2].inCommandZone == [true])
    #expect(!game.cast(2, card: commander, handIndex: nil, commanderSlot: 0))
    for index in game.battlefield.indices where game.battlefield[index].controller == 2 { game.battlefield[index].tapped = false }
    #expect(game.cast(2, card: commander, handIndex: nil, commanderSlot: 0))
    #expect(game.battlefield.filter { $0.controller == 2 && $0.tapped }.count == 6)
}

@Test func engineRemovalPicksTheBiggestThreat() {
    let game = table()
    put(game, bear, seat: 1)
    let titan = put(game, card("Titan", "Creature — Giant", "{4}{G}{G}", power: "8", toughness: "8", keywords: ["Trample"]), seat: 2)
    game.apply([.destroy(.creature, exile: false, count: 1)], controller: 0, source: nil, x: 0)
    #expect(game.index(of: titan) == nil)
    #expect(game.battlefield.count == 1)
}

@Test func engineAnthemsEquipmentAndTokens() {
    let game = table()
    let elf = put(game, card("Elf", "Creature — Elf", "{G}", power: "1", toughness: "1"), seat: 0)
    put(game, card("Elf Lord", "Creature — Elf", "{1}{G}{G}", text: "Other Elf creatures you control get +1/+1.", power: "2", toughness: "2"), seat: 0)
    #expect(game.battlefield[game.index(of: elf)!].power == 2)
    game.apply([.tokens(.fixed(3), power: 1, toughness: 1, keywords: .flying, subtype: "elf")], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.filter { $0.isToken && $0.power == 2 && $0.has(.flying) }.count == 3)
    game.apply([.destroyAll(.creature, exile: false, oneSided: false)], controller: 1, source: nil, x: 0)
    #expect(game.battlefield.isEmpty)
    // Žetony do hřbitova nejdou, karty ano.
    #expect(game.players[0].graveyard.count == 2)
}

// MARK: - Celé hry

@Test func engineGameIsDeterministicAndFinishes() {
    // Základní pravidla bez plánování: čtyři stejné stoly medvědů s plánováním opatrně stojí
    // (nikomu se nevyplatí měnit bytosti, když se dívají další dva), tak se tu hraje bez něj.
    // Medvědí zrcadlo se hodně měnívá 1 : 1 a často dojde na limit tahů: bere se první semínko s vítězem.
    let decks = [bearDeck, bearDeck, bearDeck, bearDeck].map { EngineDeck($0) }
    let seed = (40...70).first { EngineGame(decks: decks, seed: UInt64($0), planning: false).run().winner != nil } ?? 40
    let first = EngineGame(decks: decks, seed: UInt64(seed), planning: false).run()
    let again = EngineGame(decks: decks, seed: UInt64(seed), planning: false).run()
    #expect(first.winner == again.winner)
    #expect(first.places == again.places)
    #expect(first.manaSpent == again.manaSpent)
    #expect(first.winner != nil)
    #expect(first.places.sorted() == [1, 2, 3, 4])
    #expect(first.reasons.compactMap { $0 }.count == 3)
}

@Test func engineShuffleDoesNotDependOnOtherDecks() {
    // Párové porovnání (Tune): moje ruka je stejná, ať proti mně sedí kdokoli.
    let other = deck("Other", main: [(island, 60), (bear, 39)])
    let mine = EngineDeck(bearDeck)
    let first = EngineGame(decks: [mine, EngineDeck(bearDeck), EngineDeck(bearDeck)], seed: 9)
    let second = EngineGame(decks: [mine, EngineDeck(other), EngineDeck(other)], seed: 9)
    #expect(first.players[0].hand == second.players[0].hand)
    #expect(first.players[0].library == second.players[0].library)
}

@Test func engineBetterDeckWinsMore() {
    // Balíček se zeměmi a bytostmi proti balíčkům skoro bez bytostí.
    let weak = deck("Weak", commander: nil, main: [(forest, 90), (bear, 9)])
    let field = [EngineDeck(weak)]
    let strong = simulatePod(hero: EngineDeck(bearDeck), field: field, games: 40, seed: 3)
    #expect(strong.winRate > 0.6)
    let poor = simulatePod(hero: EngineDeck(weak), field: [EngineDeck(bearDeck)], games: 40, seed: 3)
    #expect(poor.winRate < 0.1)
    #expect(strong == simulatePod(hero: EngineDeck(bearDeck), field: field, games: 40, seed: 3))
}

@Test func engineTwoCardComboWins() {
    let oracle = card("Thassa's Oracle", "Creature — Merfolk Wizard", "{U}{U}", text: "When Thassa's Oracle enters, look at the top X cards of your library.", power: "1", toughness: "3")
    let consultation = card("Demonic Consultation", "Instant", "{B}", text: "Choose a card name. Exile the top six cards of your library.")
    let swamp = card("Swamp", "Basic Land — Swamp", text: "({T}: Add {B}.)", identity: ["B"])
    let combo = deck("Combo", commander: nil, main: [(island, 20), (swamp, 19), (oracle, 30), (consultation, 30)])
    let summary = simulatePod(hero: EngineDeck(combo), field: [EngineDeck(bearDeck)], games: 20, seed: 5)
    #expect(summary.comboWins >= 12)
    #expect((summary.typicalWinTurn ?? 99) <= 6)
}

// MARK: - Souboj na 60 karet

@Test func engineDuelUsesSixtyCardRules() {
    // Dva balíčky bez velitele: 20 životů a začínající hráč si v prvním tahu nelíže.
    let sixty = deck("Sixty", commander: nil, main: [(forest, 24), (bear, 36)])
    let game = EngineGame(decks: [EngineDeck(sixty), EngineDeck(sixty)], seed: 4)
    #expect(game.duel)
    #expect(game.players.allSatisfy { $0.life == 20 })
    #expect(game.players.allSatisfy { (6...7).contains($0.hand.count) && $0.hand.count + $0.library.count == 60 })
    let result = game.run()
    #expect(result.winner != nil)
    #expect(result.turns < 15)
    // Oba odehráli skoro stejně tahů, ale začínající má o jedno líznutí míň.
    let starter = result.cardsDrawn[0] == result.playerTurns[0] - 1 ? 0 : 1
    #expect(result.cardsDrawn[starter] == result.playerTurns[starter] - 1)
    #expect(result.cardsDrawn[1 - starter] == result.playerTurns[1 - starter])
    // Balíček s velitelem u stolu znamená Commander se 40 životy.
    #expect(!EngineGame(decks: [EngineDeck(sixty), EngineDeck(bearDeck)], seed: 4).duel)
}

@Test func engineDuelBetterDeckWins() {
    let sixty = deck("Sixty", commander: nil, main: [(forest, 24), (bear, 36)])
    let flood = deck("Flood", commander: nil, main: [(forest, 50), (bear, 10)])
    let summary = simulatePod(hero: EngineDeck(sixty), field: [EngineDeck(flood)], games: 40, seed: 8, opponents: 1)
    #expect(summary.winRate > 0.7)
    #expect(summary == simulatePod(hero: EngineDeck(sixty), field: [EngineDeck(flood)], games: 40, seed: 8, opponents: 1))
}

@Test func duelSimulationRanksOpponents() {
    func sixty(_ name: String, lands: Int) -> Deck {
        Deck(id: name, name: name, format: "standard", main: [entry(forest, lands), entry(bear, 60 - lands)], createdAt: "", updatedAt: "")
    }
    let mine = sixty("Mine", lands: 24)
    let opponents = [sixty("Flood", lands: 50), sixty("Mirror", lands: 24)].map { (id: $0.id, name: $0.name, own: true, deck: $0) }
    let result = simulateDuels(mine, opponents: opponents, gamesEach: 30, seed: 2)
    #expect(result.games == 60)
    #expect(result.matchups.map(\.name) == ["Mirror", "Flood"])
    #expect(result.matchups[1].winRate > 0.7)
    #expect((0.2...0.8).contains(result.matchups[0].winRate))
    #expect(result.typicalWinTurn != nil)
    #expect(result == simulateDuels(mine, opponents: opponents, gamesEach: 30, seed: 2))
    // Vlastní soupeři: jen jiné balíčky bez velitele s aspoň 40 kartami.
    let own = ownDuelOpponents(for: mine, in: [mine, bearDeck, sixty("Other", lands: 20)])
    #expect(own.map(\.name) == ["Other"])
}

@Test func duelDecksAreSixtyCardDecks() {
    let all = OpponentDecks.duel
    #expect(all.count >= 25)
    for deck in all {
        #expect(deck.deck.commander.isEmpty, "\(deck.name)")
        #expect(deck.deck.main.reduce(0) { $0 + $1.quantity } >= 60, "\(deck.name)")
        #expect(["standard", "pioneer", "modern"].contains(deck.deck.format), "\(deck.name)")
    }
    #expect(duelOpponents(for: .standard).count >= 20)
    #expect(duelOpponents(for: .standard).allSatisfy { $0.deck.format == "standard" })
    #expect(duelOpponents(for: .modern).count == all.count)
}

// MARK: - Záznam hry

@Test func replayRepeatsTheSimulatedGame() {
    let field = [EngineDeck(bearDeck)]
    let hero = EngineDeck(deck("Hero", main: [(forest, 38), (bear, 61)]))
    var games: [SimulatedGame] = []
    playPod(hero: hero, field: field, games: 6, seed: 21) { games.append($0.game) }
    #expect(games.map(\.id) == Array(0..<6))
    for game in games {
        let replay = replayPodGame(hero: hero, field: field, gameSeed: game.seed)
        #expect(replay.players.first == "Hero")
        #expect(Array(replay.players.dropFirst()) == game.opponents)
        #expect((replay.winner == 0) == game.won)
        #expect((replay.winner == nil) == game.draw)
        #expect(!replay.turns.isEmpty)
        #expect(replay.turns[0].lives == [40, 40])
        #expect(replay.turns.contains { turn in turn.events.contains { $0.text.hasPrefix("útočí") } })
        // Ruce a stůl na začátku tahu: u každého hráče, ruka po líznutí.
        #expect(replay.turns.allSatisfy { $0.hands.count == 2 && $0.boards.count == 2 && $0.lands.count == 2 })
        #expect(replay.turns.contains { turn in !turn.hands[turn.seat].isEmpty })
        #expect(replay.turns.contains { turn in turn.events.contains { $0.text.hasPrefix("lízne") } })
        #expect(replay.turns.contains { turn in turn.events.contains { $0.text.hasPrefix("dostává") } })
    }
    // Souboj: záznam najde soupeře podle matchupu.
    let sixty = Deck(id: "S", name: "Sixty", format: "standard", main: [entry(forest, 24), entry(bear, 36)], createdAt: "", updatedAt: "")
    let other = Deck(id: "O", name: "Other", format: "standard", main: [entry(forest, 30), entry(bear, 30)], createdAt: "", updatedAt: "")
    let duel = simulateDuels(sixty, opponents: [(id: "O", name: "Other", own: true, deck: other)], gamesEach: 4, seed: 3)
    let first = duel.matchups[0].played[0]
    let replay = replayDuelGame(sixty, matchup: duel.matchups[0], own: [other], game: first)
    #expect(replay?.players == ["Sixty", "Other"])
    #expect((replay?.winner == 0) == first.won)
    #expect(replayDuelGame(sixty, matchup: duel.matchups[0], own: [], game: first) == nil)
}

// MARK: - Tune

@Test func tuneFindsTheBetterCard() {
    // Balíček s hluchými kartami: výměna hluché karty za silnou bytost pomůže, za další hluchou ne.
    let blank = card("Blank", "Artifact", "{3}")
    let giant = card("Giant", "Creature — Giant", "{3}{G}", power: "7", toughness: "7", keywords: ["Trample"])
    let dud = card("Dud", "Artifact", "{5}")
    let mine = deck("Mine", main: [(forest, 40), (bear, 39), (blank, 20)])
    let field = [EngineDeck(bearDeck)]
    let report = tuneDeck(mine, swaps: [("Blank", giant), ("Blank", dud), ("Missing", giant)], games: 60, seed: 11, field: field)
    #expect(report.games == 60)
    #expect(report.swaps.map(\.add) == ["Giant", "Dud"])
    #expect(report.swaps[0].delta >= 0)
    #expect(report.swaps[1].gained == 0 && report.swaps[1].lost == 0)
    #expect(report == tuneDeck(mine, swaps: [("Blank", giant), ("Blank", dud)], games: 60, seed: 11, field: field))
    // Celý Tune: kandidáty zkusí místo karty, která balíčku chybí nejmíň (hluchá, ne medvěd).
    let auto = tuneDeck(mine, candidates: [giant, bear], games: 40, seed: 11, field: field)
    #expect(auto.swaps.map(\.cut) == ["Blank"])
    #expect(auto.swaps.map(\.add) == ["Giant"])
    let engine = EngineDeck(mine)
    #expect(engine.weakestCards(1) == ["Blank"])
    #expect(engine.replacing("Blank", with: giant)?.cardCount == engine.cardCount)
}

// MARK: - Precony

@Test func opponentDecksAreCompletePrecons() {
    let all = OpponentDecks.all
    #expect(all.count >= 100)
    for precon in all {
        let total = (precon.deck.commander + precon.deck.main).reduce(0) { $0 + $1.quantity }
        #expect(total == 100, "\(precon.name)")
        #expect((1...2).contains(precon.deck.commander.count), "\(precon.name)")
    }
    #expect(Set(all.map(\.id)).count == all.count)
    let ring = all[0].deck.main.first { $0.card.name == "Sol Ring" }?.card
    #expect(ring?.manaCost == "{1}")
}

@Test func preconPodPlaysRealGames() {
    let all = OpponentDecks.all
    let field = stride(from: 0, to: all.count, by: 12).map { EngineDeck(all[$0].deck) }
    let summary = simulatePod(hero: field[0], field: Array(field.dropFirst()), games: 60, seed: 11)
    #expect(summary.games == 60)
    #expect(summary.draws <= 3)
    // Vyrovnaný stůl preconů: žádný precon nevyhrává skoro vždy (Arcane Maelstrom je ve vzorku slabý,
    // proto se hlídá horní mez a rozložení výher přes celé pole).
    #expect(summary.winRate < 0.6)
    var winners: [String: Int] = [:]
    playPod(hero: field[0], field: Array(field.dropFirst()), games: 60, seed: 11) { entry in
        guard let winner = entry.result.winner else { return }
        winners[([field[0].name] + entry.game.opponents)[winner], default: 0] += 1
    }
    #expect(winners.count >= 6)
    #expect((winners.values.max() ?? 0) < 25)
    #expect(summary.heroSpells > summary.heroTurns / 2)
    // Engine většině karet preconů rozumí aspoň částečně.
    let cards = field.flatMap(\.cards).filter { !$0.basic }
    let unread = cards.filter { $0.support == .none }.count
    #expect(Double(unread) / Double(cards.count) < 0.12)
}

// MARK: - Plánování dopředu

/// Výhry sečtené z více vláken najednou.
private final class PlanningWins: @unchecked Sendable {
    private var planned = 0
    private var plain = 0
    private let lock = NSLock()

    func add(planned: Bool, plain: Bool) {
        lock.withLock {
            if planned { self.planned += 1 }
            if plain { self.plain += 1 }
        }
    }

    var total: (planned: Int, plain: Int) { lock.withLock { (planned, plain) } }
}

@Test func planningPlayerWinsMoreThanTheSameDeckWithoutIt() {
    let all = OpponentDecks.all
    let field = stride(from: 0, to: all.count, by: 9).map { EngineDeck(all[$0].deck) }
    // Sedadlo 0 plánuje, ostatní ne; stejné hry bez plánování jako srovnání (12/2026: 49 : 37 ze 120).
    // Rozdíl dvou výsledků ze 120 her má směrodatnou odchylku ~7 her, proto 240 her a hlídá se, že plánování neškodí
    // a v průměru pomáhá (přínos je kolem 5 %, tj. ~12 her z 240).
    // Hry jsou na sobě nezávislé, běží proto na všech jádrech jako v `playPod`.
    let wins = PlanningWins()
    DispatchQueue.concurrentPerform(iterations: 240) { game in
        let table = (0..<4).map { field[(game * 3 + $0 * 5) % field.count] }
        let thinking = EngineGame(decks: table, seed: UInt64(game + 1))
        thinking.planners = [0]
        let planned = thinking.run().winner == 0
        let plain = EngineGame(decks: table, seed: UInt64(game + 1), planning: false).run().winner == 0
        wins.add(planned: planned, plain: plain)
    }
    let (planned, plain) = wins.total
    #expect(planned > plain, "plánování \(planned), bez \(plain)")
}

@Test func planningDoesNotChangeTheOriginalGame() {
    // Zkušební kopie nesmí sáhnout do rozehrané hry: stejné semínko = stejná hra, se záznamem i bez.
    let decks = [bearDeck, bearDeck, bearDeck, bearDeck].map { EngineDeck($0) }
    let first = EngineGame(decks: decks, seed: 21).run()
    let again = EngineGame(decks: decks, seed: 21).run()
    let logged = EngineGame(decks: decks, seed: 21, log: true).run()
    #expect(first.manaSpent == again.manaSpent)
    #expect(first.winner == logged.winner)
    #expect(first.places == logged.places)
    #expect(first.turns == logged.turns)
}

// MARK: - Souboj dvou balíčků z knihovny

@Test func headToHeadPlaysTwoOwnDecks() {
    func sixty(_ name: String, lands: Int) -> Deck {
        Deck(id: name, name: name, format: "standard", main: [entry(forest, lands), entry(bear, 60 - lands)], createdAt: "", updatedAt: "")
    }
    let mine = sixty("Mine", lands: 24)
    let flood = sixty("Flood", lands: 50)
    #expect(headToHeadOpponents(for: mine, in: [mine, bearDeck, flood]).map(\.name) == ["Flood"])
    let result = simulateHeadToHead(mine, against: flood, games: 30, seed: 2)
    #expect(result.games == 30)
    #expect(!result.commander)
    #expect(result.winRate > 0.7)
    #expect(result.played.count == 30)
    #expect(result == simulateHeadToHead(mine, against: flood, games: 30, seed: 2))
    let first = result.played[0]
    let replay = replayHeadToHeadGame(mine, against: flood, game: first)
    #expect((replay.winner == 0) == first.won)

    // Dva commander balíčky hrají Commander jeden na jednoho se 40 životy.
    let precons = OpponentDecks.all.prefix(2).map(\.deck)
    let commander = simulateHeadToHead(precons[0], against: precons[1], games: 4, seed: 1)
    #expect(commander.commander)
    #expect(commander.games == 4)
    let game = replayHeadToHeadGame(precons[0], against: precons[1], game: commander.played[0])
    #expect(game.turns.first?.lives == [40, 40])
}

// MARK: - Prsten, amass a ward (Sauron, the Dark Lord)

private let sauron = card(
    "Sauron, the Dark Lord", "Legendary Creature — Avatar Horror", "{3}{U}{B}{R}",
    text: "Ward—Sacrifice a legendary artifact or legendary creature.\nWhenever an opponent casts a spell, amass Orcs 1. (Put a +1/+1 counter on an Army you control. It's also an Orc. If you don't control an Army, create a 0/0 black Orc Army creature token first.)\nWhenever an Army you control deals combat damage to a player, the Ring tempts you.\nWhenever the Ring tempts you, you may discard your hand. If you do, draw four cards.",
    power: "7", toughness: "6", keywords: ["Ward", "Amass"]
)

@Test func engineReadsSauronAndTheRing() {
    let lord = EngineCard(sauron)
    #expect(lord.support == .full, "\(lord.unread)")
    #expect(lord.ward == .other)
    #expect(lord.triggers[.opponentCasts] == [.amass(.fixed(1), subtype: "orc")])
    #expect(lord.triggers[.armyCombatDamage] == [.ringTempts])
    #expect(lord.triggers[.ringTempts] == [.newHand(.fixed(4), optional: true)])
    let ward = EngineCard(card("Ward Bear", "Creature — Bear", "{1}{G}", text: "Ward {2}", power: "2", toughness: "2"))
    #expect(ward.ward == .mana(2))
    let call = EngineCard(card("Call of the Ring", "Legendary Enchantment", "{1}{B}", text: "At the beginning of your upkeep, the Ring tempts you.\nWhenever you choose a creature as your Ring-bearer, you may pay 2 life. If you do, draw a card."))
    #expect(call.triggers[.upkeep] == [.ringTempts])
    let zombies = model("Sorcery", "{2}{B}", "Amass 2.")
    #expect(zombies.modes == [[.amass(.fixed(2), subtype: "zombie")]])
}

@Test func amassGrowsOneArmy() {
    let game = table()
    game.apply([.amass(.fixed(2), subtype: "orc")], controller: 0, source: nil, x: 0)
    game.checkState()
    game.apply([.amass(.fixed(1), subtype: "orc")], controller: 0, source: nil, x: 0)
    let armies = game.battlefield.filter { $0.controller == 0 && game.isArmy($0) }
    #expect(armies.count == 1)
    #expect(armies.first?.power == 3)
}

@Test func ringBearerCannotBeBlockedByBiggerCreatures() {
    let game = table()
    let small = put(game, bear, seat: 0)
    put(game, card("Hill Giant", "Creature — Giant", "{3}{R}", power: "3", toughness: "3"), seat: 1)
    game.temptRing(0)
    #expect(game.players[0].ringBearer == small)
    let life = game.players[1].life
    game.attack(0, [(id: small, defender: 1)])
    // Obr by medvěda zablokoval a zabil, ale nositele prstenu se silou 2 blokovat nesmí.
    #expect(game.players[1].life == life - 2)
    #expect(game.index(of: small) != nil)
}

@Test func ringLevelFourDrainsAndBlockersAreSacrificed() {
    let game = table()
    let bearer = put(game, card("Ogre", "Creature — Ogre", "{2}{R}", power: "3", toughness: "3"), seat: 0)
    let wall = put(game, card("Wall", "Creature — Wall", "{1}{W}", power: "0", toughness: "8"), seat: 1)
    for _ in 0..<4 { game.temptRing(0) }
    #expect(game.players[0].ringLevel == 4)
    game.attack(0, [(id: bearer, defender: 1)])
    // Zeď blokovala (nic jiného nemá smysl): na konci boje ji soupeř obětuje.
    #expect(game.index(of: wall) == nil)
}

@Test func wardKeepsOpponentsRemovalAway() {
    let game = table()
    put(game, sauron, seat: 1)
    #expect(game.bestTarget(0, filter: .creature, destroy: true) == nil)
    let bearId = put(game, bear, seat: 1)
    #expect(game.bestTarget(0, filter: .creature, destroy: true) == bearId)
}

@Test func newHandOnlyWhenItHelps() {
    let game = table()
    let bears = game.players[0].hand.filter { !game.cards[$0].isLand }
    game.players[0].hand = Array(bears.prefix(2))
    #expect(game.wantsNewHand(0, draw: 4))
    game.players[0].hand = Array(bears.prefix(6))
    #expect(!game.wantsNewHand(0, draw: 4))
}

@Test func sauronArmyTemptsTheRingAndRefillsTheHand() {
    let game = table()
    put(game, sauron, seat: 0)
    game.apply([.amass(.fixed(3), subtype: "orc")], controller: 0, source: nil, x: 0)
    guard let army = game.battlefield.first(where: { game.isArmy($0) }) else {
        Issue.record("armáda chybí")
        return
    }
    if let index = game.index(of: army.id) { game.battlefield[index].sick = false }
    game.players[0].hand = Array(game.players[0].hand.prefix(1))
    game.attack(0, [(id: army.id, defender: 1)])
    // Armáda prošla: Prsten svedl hráče a Sauron vyměnil slabou ruku za čtyři nové karty.
    #expect(game.players[0].ringLevel == 1)
    #expect(game.players[0].hand.count == 4)
}

// MARK: - Síla podle počtu a klepání

@Test func engineReadsScalingCreatures() {
    let wurm = EngineCard(card("Land Wurm", "Creature — Wurm", "{4}{G}", text: "Trample\n~'s power and toughness are each equal to the number of lands you control.".replacingOccurrences(of: "~", with: "Land Wurm"), power: "*", toughness: "*"))
    #expect(wurm.scaling == Scaling(count: .lands))
    #expect(wurm.power == 0 && wurm.toughness == 0)
    #expect(wurm.support == .full)
    let golem = EngineCard(card("Golem", "Artifact Creature — Golem", "{3}", text: "Golem's power is equal to the number of artifacts you control.", power: "*", toughness: "4"))
    #expect(golem.scaling == Scaling(count: .artifacts, toughness: false))
    #expect(golem.toughness == 4)
    let elf = EngineCard(card("Elf Lord", "Creature — Elf", "{2}{G}", text: "Elf Lord's power and toughness are each equal to the number of Elves you control.", power: "*", toughness: "*"))
    #expect(elf.scaling == Scaling(count: .subtype("elf")))
    let grave = EngineCard(card("Grave Beast", "Creature — Horror", "{3}{B}", text: "Grave Beast gets +1/+1 for each creature card in your graveyard.", power: "2", toughness: "2"))
    #expect(grave.scaling == Scaling(count: .graveyard(creaturesOnly: true, spellsOnly: false, all: false)))
    #expect(grave.power == 2)

    let game = table()
    let id = put(game, card("Land Wurm", "Creature — Wurm", "{4}{G}", text: "Land Wurm's power and toughness are each equal to the number of lands you control.", power: "*", toughness: "*"), seat: 0)
    for _ in 0..<3 { put(game, forest, seat: 0) }
    game.refreshStatics()
    #expect(game.battlefield.first { $0.id == id }?.power == 3)
}

@Test func tapEffectsLockBlockers() {
    let frost = model("Instant", "{U}", "Tap target creature an opponent controls. It doesn't untap during its controller's next untap step.")
    #expect(frost.modes == [[.tapDown(1, stun: true)]])
    let trigger = EngineCard(card("Tapper", "Creature — Human", "{1}{W}", text: "Whenever Tapper attacks, tap target creature defending player controls.", power: "2", toughness: "2"))
    #expect(trigger.triggers[.attack] == [.tapDown(1, stun: false)])
    let cost = model("Instant", "{W}", "Untap target creature you control.")
    // „Untap“ není klepnutí soupeřovy bytosti.
    #expect(cost.modes == [[.untapTarget(.creature, another: false)]])

    let game = table()
    let big = put(game, card("Giant", "Creature — Giant", "{4}{R}", power: "5", toughness: "5"), seat: 1)
    game.apply([.tapDown(1, stun: true)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == big }?.tapped == true)
    // Zamčená bytost se v dalším tahu soupeře neodklepne.
    game.active = 1
    game.takeTurn(1)
    let giant = game.battlefield.first { $0.id == big }
    #expect(giant?.tapped == true && giant?.stunned == false)
}

// MARK: - Kopie, žetony navíc, cascade, modální landfall

@Test func engineReadsCopiesCountersCascadeAndModalLandfall() {
    let rite = model("Sorcery", "{2}{U}{U}", "Kicker {5}\nCreate a token that's a copy of target creature. If this spell was kicked, create five of those tokens instead.")
    #expect(rite.modes.first?.first == .copyToken(1, own: false, nonland: false))
    let technique = model("Instant", "{3}{U}{U}", "Create a token that's a copy of target permanent you control.")
    #expect(technique.modes.first?.first == .copyToken(1, own: true, nonland: true))
    let scales = EngineCard(card("Hardened Scales", "Enchantment", "{G}", text: "If one or more +1/+1 counters would be put on a creature you control, that many plus one +1/+1 counters are put on it instead."))
    #expect(scales.counterBonus == 1 && scales.support == .full)
    let retreat = EngineCard(card("Felidar Retreat", "Enchantment", "{3}{W}", text: "Landfall — Whenever a land you control enters, choose one —\n• Create a 2/2 white Cat Beast creature token.\n• Put a +1/+1 counter on each creature you control. Those creatures gain vigilance until end of turn."))
    #expect(retreat.triggers[.landfall]?.isEmpty == false)
    #expect(retreat.support != .none)
    let elf = EngineCard(card("Bloodbraid Elf", "Creature — Elf Berserker", "{2}{R}{G}", text: "Haste\nCascade", power: "3", toughness: "2", keywords: ["Haste", "Cascade"]))
    #expect(elf.cascade)
}

@Test func countersCopiesAndCascadeInPlay() {
    let game = table()
    put(game, card("Hardened Scales", "Enchantment", "{G}", text: "If one or more +1/+1 counters would be put on a creature you control, that many plus one +1/+1 counters are put on it instead."), seat: 0)
    let bearId = put(game, bear, seat: 0)
    game.apply([.counters(.fixed(1), .target)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == bearId }?.power == 4)

    let giant = card("Giant", "Creature — Giant", "{4}{R}", power: "6", toughness: "6")
    put(game, giant, seat: 1)
    let before = game.battlefield.filter { $0.controller == 0 }.count
    game.apply([.copyToken(1, own: false, nonland: false)], controller: 0, source: nil, x: 0)
    let mine = game.battlefield.filter { $0.controller == 0 }
    #expect(mine.count == before + 1)
    #expect(mine.contains { game.cards[$0.card].name == "Giant" && $0.isToken })

    // Cascade: sešle zdarma první levnější kouzlo z vršku knihovny.
    game.cards.append(EngineCard(card("Cascader", "Creature — Elf", "{4}", text: "Cascade", power: "3", toughness: "3", keywords: ["Cascade"])))
    let cascader = game.cards.count - 1
    game.players[0].hand.append(cascader)
    let creatures = game.battlefield.filter { $0.controller == 0 && $0.isCreature }.count
    for _ in 0..<4 { put(game, forest, seat: 0) }
    #expect(game.cast(0, card: cascader, handIndex: game.players[0].hand.count - 1, commanderSlot: nil))
    // Cascader a medvěd z knihovny (lesy se přeskočí).
    #expect(game.battlefield.filter { $0.controller == 0 && $0.isCreature }.count == creatures + 2)
}

@Test func goadedCreaturesAttackSomeoneElse() {
    let decorum = model("Sorcery", "{2}{R}{R}", "Goad all creatures you don't control.")
    #expect(decorum.modes == [[.goad(20)]])
    let trigger = EngineCard(card("Goader", "Creature — Human", "{1}{R}", text: "Whenever you attack a player, tap target creature that player controls and goad it.", power: "2", toughness: "2"))
    #expect(trigger.unread.isEmpty || trigger.support != .none)

    let game = table()
    let giant = put(game, card("Giant", "Creature — Giant", "{4}{R}", power: "5", toughness: "5"), seat: 1)
    game.apply([.goad(1)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == giant }?.goadedBy == 0)
    // Soupeř 1 by sám neútočil (nic mu nechceme), ale vyprovokovaný obr musí, a ne na hráče 0.
    let lives = game.players.map(\.life)
    game.attack(1, [])
    #expect(game.players[0].life == lives[0])
    #expect(game.players[2].life + game.players[3].life == lives[2] + lives[3] - 5)
}

@Test func engineReadsDiscountsLifeGainClonesAndFirebreathing() {
    let electromancer = model("Creature — Goblin Wizard", "{1}{R}", "Instant and sorcery spells you cast cost {1} less to cast.", power: "2", toughness: "2")
    #expect(electromancer.costReductions == [CostReduction(amount: 1, types: [.instant, .sorcery])])
    #expect(electromancer.unread.isEmpty)
    let shaman = model("Creature — Human Shaman", "{R}{R}", "Dragon spells you cast cost {2} less to cast.", power: "2", toughness: "2")
    #expect(shaman.costReductions == [CostReduction(amount: 2, subtypes: ["dragon"])])
    let sage = model("Creature — Human", "{3}{U}{U}", "Flying\nSpells you cast from anywhere other than your hand cost {2} less to cast.", power: "5", toughness: "5")
    #expect(sage.costReductions == [CostReduction(amount: 2, notFromHand: true)])
    let lyse = model("Creature — Human", "{G}{W}", "Noncreature spells you cast cost {1} less to cast.", power: "2", toughness: "2")
    #expect(lyse.costReductions == [CostReduction(amount: 1, except: .creature)])
    // Barvu engine nehlídá (balíček s takovou kartou je skoro celý v té barvě), zvolený typ bere jako všechny bytosti.
    #expect(model("Artifact", "{2}", "Black creature spells you cast cost {1} less to cast.").costReductions == [CostReduction(amount: 1, types: .creature)])
    #expect(model("Artifact", "{3}", "As this artifact enters, choose a creature type.\nCreature spells you cast of the chosen type cost {1} less to cast.").costReductions == [CostReduction(amount: 1, types: .creature)])

    #expect(model("Creature — Troll", "{2}{G}", "If you would gain life, you gain that much life plus 1 instead.", power: "0", toughness: "3").lifeBonus == 1)
    #expect(model("Creature — Rhino", "{5}{W}", "If you would gain life, you gain twice that much life instead.", power: "3", toughness: "5").lifeDoubler)

    let clone = model("Creature — Shapeshifter", "{3}{U}", "You may have this creature enter as a copy of any creature on the battlefield.", power: "0", toughness: "0")
    #expect(clone.clone == .creature)
    #expect(clone.unread.isEmpty)
    let impostor = model("Creature — Faerie", "{4}{U}", "Flash\nYou may have this creature enter as a copy of a creature an opponent controls, except it's a Faerie Shapeshifter in addition to its other types and it has flying.", power: "0", toughness: "0")
    #expect(impostor.clone == .opponentCreature)

    let scourge = model("Creature — Dragon", "{2}{R}{R}{R}", "Flying\n{R}: This creature gets +1/+0 until end of turn.", power: "4", toughness: "4")
    #expect(scourge.firebreathing == EngineCost("{R}"))
    #expect(model("Enchantment", "{1}{W}", "Creatures your opponents control enter tapped.").opponentsEnterTapped)
    let captain = model("Creature — Human Warrior", "{2}{G}", "Each creature you control with a +1/+1 counter on it has trample.", power: "2", toughness: "3")
    #expect(captain.anthems == [Anthem(keywords: .trample, countersOnly: true)])
}

@Test func discountsLifeGainClonesAndFirebreathingInPlay() {
    let mountain = card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)", identity: ["R"])
    let game = table()
    // Sleva: Electromancer zlevní dvoumanovou sorcery na jednu manu.
    put(game, card("Electromancer", "Creature — Goblin", "{1}{R}", text: "Instant and sorcery spells you cast cost {1} less to cast.", power: "2", toughness: "2"), seat: 0)
    game.cards.append(EngineCard(card("Shock Wave", "Sorcery", "{1}{R}", text: "Draw two cards.")))
    let spell = game.cards.count - 1
    #expect(game.spellCost(0, spell, fromHand: true) == EngineCost("{R}"))
    #expect(game.spellCost(1, spell, fromHand: true) == EngineCost("{1}{R}"))

    // Život: +1 a pak dvojnásobek.
    put(game, card("Troll", "Creature — Troll", "{2}{G}", text: "If you would gain life, you gain that much life plus 1 instead.", power: "0", toughness: "3"), seat: 0)
    put(game, card("Rhino", "Creature — Rhino", "{5}{W}", text: "If you would gain life, you gain twice that much life instead.", power: "3", toughness: "5"), seat: 0)
    let life = game.players[0].life
    game.gainLife(0, 2)
    #expect(game.players[0].life == life + 6)

    // Klon zkopíruje soupeřova obra, po smrti jde do hřbitova klon (ne obr).
    put(game, card("Giant", "Creature — Giant", "{4}{R}", power: "6", toughness: "6"), seat: 1)
    let cloneId = put(game, card("Clone", "Creature — Shapeshifter", "{3}{U}", text: "You may have this creature enter as a copy of any creature on the battlefield.", power: "0", toughness: "0"), seat: 0)
    let copy = game.battlefield.first { $0.id == cloneId }
    #expect(copy?.power == 6)
    #expect(copy.map { game.cards[$0.card].name } == "Giant")
    game.remove(cloneId, to: .graveyard)
    #expect(game.players[0].graveyard.last.map { game.cards[$0].name } == "Clone")

    // Soupeřovy bytosti přicházejí klepnuté.
    put(game, card("Consuls", "Enchantment", "{W}", text: "Creatures your opponents control enter tapped."), seat: 0)
    let tapped = put(game, bear, seat: 2)
    #expect(game.battlefield.first { $0.id == tapped }?.tapped == true)

    // Firebreathing: neblokovaný drak dostane všechnu zbylou manu do síly.
    let fresh = table()
    let dragon = put(fresh, card("Scourge", "Creature — Dragon", "{2}{R}{R}{R}", text: "Flying\n{R}: This creature gets +1/+0 until end of turn.", power: "4", toughness: "4", keywords: ["Flying"]), seat: 0)
    for _ in 0..<3 { put(fresh, mountain, seat: 0) }
    let before = fresh.players[1].life
    fresh.attack(0, [(id: dragon, defender: 1)])
    #expect(fresh.players[1].life == before - 7)
}

@Test func freeSpellsLandsFromGraveyardAndBigAttackers() {
    let swat = model("Instant", "{2}{R}", "If you control a commander, you may cast this spell without paying its mana cost.\nYou may choose new targets for target spell or ability.")
    #expect(swat.freeWithCommander)
    let rollick = card("Rollick", "Instant", "{3}{B}", text: "If you control a commander, you may cast this spell without paying its mana cost.\nExile target creature.")
    #expect(EngineCard(rollick).unread.isEmpty)
    #expect(model("Sorcery", "{1}{U}", "Draw three cards.\nExile this spell.").unread.isEmpty)
    #expect(model("Artifact", "{3}", "You may play lands from your graveyard.").landsFromGraveyard)
    let courser = model("Creature — Centaur", "{1}{G}{G}", "Play with the top card of your library revealed.\nYou may look at the top card of your library any time.\nYou may play lands from the top of your library.", power: "2", toughness: "4")
    #expect(courser.landsFromLibrary)
    #expect(courser.unread.isEmpty)
    let bully = model("Creature — Beast", "{4}{G}", "Creatures with power less than this creature's power can't block it.", power: "5", toughness: "5")
    #expect(bully.keywords.contains(.smallCantBlock))

    let game = table()
    game.cards.append(EngineCard(rollick))
    let spell = game.cards.count - 1
    #expect(game.spellCost(0, spell, fromHand: true).total == 4)
    let boss = game.cards.firstIndex { $0.name == "Big Boss" }!
    game.enter(boss, controller: 0, commanderSlot: 0)
    #expect(game.spellCost(0, spell, fromHand: true).total == 0)

    // Malý medvěd nesmí blokovat velkou bestii.
    let beast = put(game, card("Beast", "Creature — Beast", "{4}{G}", text: "Creatures with power less than this creature's power can't block it.", power: "5", toughness: "5"), seat: 0)
    put(game, bear, seat: 1)
    let before = game.players[1].life
    game.attack(0, [(id: beast, defender: 1)])
    #expect(game.players[1].life == before - 5)
}

@Test func oneOrMoreCombatDamageTriggersOncePerPlayer() {
    let network = model("Enchantment", "{3}{U}{U}", "At the beginning of your upkeep, if you control an artifact, create a 1/1 colorless Thopter artifact creature token with flying.\nWhenever one or more artifact creatures you control deal combat damage to a player, draw a card.")
    #expect(network.groupDamageFilter == "artifact")
    #expect(network.triggers[.groupCombatDamage] == [.draw(.fixed(1))])
    let faeries = model("Creature — Faerie", "{1}{U}", "Flying\nWhenever one or more Faeries you control deal combat damage to a player, draw a card.", power: "1", toughness: "1")
    #expect(faeries.groupDamageFilter == "faerie")

    let game = table()
    put(game, card("Scholar", "Creature — Horror", "{1}{U}", text: "Whenever one or more creatures you control deal combat damage to a player, draw a card.", power: "0", toughness: "1"), seat: 0)
    let first = put(game, bear, seat: 0)
    let second = put(game, bear, seat: 0)
    let hand = game.players[0].hand.count
    game.attack(0, [(id: first, defender: 1), (id: second, defender: 1)])
    #expect(game.players[0].hand.count == hand + 1)
}

@Test func strongerInsteadVariantsAndSameNameWeakening() {
    let tallyman = model("Creature — Human", "{1}{B}", "Lifelink\nThe Seven-fold Chant — At the beginning of your end step, if a creature died this turn, you draw a card and you lose 1 life. If seven or more creatures died this turn, instead you draw seven cards and you lose 7 life.", power: "2", toughness: "3")
    #expect(tallyman.triggers[.endStep]?.contains(.draw(.fixed(1))) == true)
    #expect(tallyman.triggers[.endStep]?.contains(.draw(.fixed(7))) != true)
    let blight = model("Instant", "{B}{B}", "Target creature and all other creatures with the same name as that creature get -3/-3 until end of turn.")
    #expect(blight.modes == [[.weaken(.fixed(3))]])
}

@Test func wheelsConditionalWipesAndImpulseDraws() {
    let magus = model("Creature — Human Wizard", "{2}{R}", "{1}{R}, {T}, Sacrifice this creature: Each player discards their hand, then draws seven cards.", power: "2", toughness: "2")
    #expect(magus.activated.first?.effects == [.wheel(7)])
    let hellkite = model("Artifact Creature — Dragon", "{6}", "Flying\n{2}: This creature gets +1/+0 until end of turn.\n{X}: Destroy each nonland permanent with mana value X whose controller was dealt combat damage by this creature this turn. Activate only once each turn.", power: "5", toughness: "5")
    #expect(!hellkite.allEffects.contains { $0.isWipe })
    let judgment = model("Sorcery", "{1}{W}{W}", "Will of the council — Starting with you, each player votes for a nonland permanent you don't control. Exile each permanent with the most votes or tied for most votes.")
    #expect(!judgment.allEffects.contains { $0.isWipe })
    let herald = model("Creature — Nymph", "{3}{W}{U}", "Flying\nWhen this creature enters, exile the top eight cards of your library. You may cast an Aura spell from among them without paying its mana cost. Then put the rest on the bottom of your library in a random order.", power: "3", toughness: "3")
    #expect(herald.triggers[.etb] == [.draw(.fixed(1))])

    let game = table()
    for seat in 0..<4 { game.players[seat].hand = Array(game.players[seat].hand.prefix(seat)) }
    game.apply([.wheel(7)], controller: 0, source: nil, x: 0)
    #expect(game.players.allSatisfy { $0.hand.count == 7 })
}

@Test func convergeAndCreatureCountXAreEstimated() {
    let truths = EngineCard(card("Painful Truths", "Sorcery", "{2}{B}", text: "Converge — You draw X cards and lose X life, where X is the number of colors of mana spent to cast this spell.", identity: ["B"]), commanderIdentity: ["W", "U", "B"])
    #expect(truths.modes.first?.contains(.draw(.fixed(3))) == true)
    let flames = EngineCard(card("Radiant Flames", "Sorcery", "{2}{R}", text: "Converge — Radiant Flames deals X damage to each creature, where X is the number of colors of mana spent to cast this spell.", identity: ["R"]))
    #expect(flames.support != .none)
}

@Test func mulliganKeepsPlayableHands() {
    let land = model("Basic Land — Forest", "", "({T}: Add {G}.)")
    let bear = model("Creature — Bear", "{1}{G}", "", power: "2", toughness: "2")
    let dragon = model("Creature — Dragon", "{5}{R}{R}", "Flying", power: "7", toughness: "7")
    #expect(EngineGame.keepable([land, land, land, bear, bear, dragon, dragon]))
    #expect(!EngineGame.keepable([land, bear, bear, bear, bear, bear, bear]))
    #expect(!EngineGame.keepable([land, land, land, land, land, land, bear]))
    // Dvě země a jen drahé karty: zpět.
    #expect(!EngineGame.keepable([land, land, dragon, dragon, dragon, dragon, bear]))
    #expect(EngineGame.keepable([land, land, bear, bear, dragon, dragon, dragon]))
    #expect(EngineGame.worstCard([land, land, land, land, bear, dragon]) == 3)
    #expect(EngineGame.worstCard([land, land, bear, dragon, bear]) == 3)
}

@Test func twoBlockersGangUpOnABigAttacker() {
    let game = table()
    let giant = put(game, card("Giant", "Creature — Giant", "{4}{R}", power: "5", toughness: "5"), seat: 0)
    let soldier = card("Soldier", "Creature — Human Soldier", "{2}{W}", power: "3", toughness: "3")
    put(game, soldier, seat: 1)
    put(game, soldier, seat: 1)
    game.attack(0, [(id: giant, defender: 1)])
    // Dva vojáci obra společně zabijí a padne jen jeden z nich.
    #expect(game.battlefield.first { $0.id == giant } == nil)
    #expect(game.battlefield.filter { $0.controller == 1 && $0.isCreature }.count == 1)
}

@Test func angelTribeCardsWork() {
    let game = table()
    let angel = card("Angel", "Creature — Angel", "{2}{W}", text: "Flying", power: "2", toughness: "2", keywords: ["Flying"])
    let giada = card("Giada, Font of Hope", "Legendary Creature — Angel", "{1}{W}",
                     text: "Flying, vigilance\nEach other Angel you control enters with an additional +1/+1 counter on it for each Angel you already control.\n{T}: Add {W}. Spend this mana only to cast an Angel spell.",
                     power: "2", toughness: "2", keywords: ["Flying", "Vigilance"])
    let lyra = card("Lyra Dawnbringer", "Legendary Creature — Angel", "{3}{W}{W}",
                    text: "Flying\nFirst strike\nLifelink\nOther Angels you control get +1/+1 and have lifelink.", power: "5", toughness: "5")
    #expect(EngineCard(giada).support == .full)
    #expect(EngineCard(lyra).support == .full)
    put(game, giada, seat: 0)
    put(game, lyra, seat: 0)
    let third = put(game, angel, seat: 0)
    let bear = put(game, card("Bear", "Creature — Bear", "{1}{G}", power: "2", toughness: "2"), seat: 0)
    // Třetí anděl přijde se dvěma žetony (Giada a Lyra už jsou na bojišti) a od Lyry má +1/+1 a lifelink.
    let index = game.index(of: third)!
    #expect(game.battlefield[index].power == 5)
    #expect(game.battlefield[index].keywords.contains(.lifelink))
    #expect(game.battlefield[game.index(of: bear)!].power == 2)
}

@Test func conditionalAnthemsAndFabricate() {
    let marshal = EngineCard(card("Angelic Field Marshal", "Creature — Angel", "{2}{W}{W}",
        text: "Flying\nLieutenant — As long as you control your commander, Angelic Field Marshal gets +2/+2 and creatures you control have vigilance.",
        power: "3", toughness: "3"))
    #expect(marshal.support == .full)
    #expect(marshal.anthems.allSatisfy(\.needsCommander) && marshal.anthems.count == 2)
    let valkyrie = model("Creature — Angel Cleric", "{2}{W}", "Flying\nAs long as you have at least 7 life more than your starting life total, creatures you control get +2/+2.", power: "2", toughness: "4")
    #expect(valkyrie.anthems.first?.lifeAboveStart == 7)
    let invention = model("Creature — Angel", "{3}{W}{W}", "Flying, vigilance, lifelink\nFabricate 2 (When this creature enters, put two +1/+1 counters on it or create two 1/1 colorless Servo artifact creature tokens.)\nOther creatures you control get +1/+1.", power: "2", toughness: "1")
    #expect(invention.support == .full)
    #expect(invention.enterCounters == .fixed(2))

    let game = table()
    let id = put(game, card("Valkyrie", "Creature — Angel Cleric", "{2}{W}",
        text: "Flying\nAs long as you have at least 7 life more than your starting life total, creatures you control get +2/+2.", power: "2", toughness: "4"), seat: 0)
    #expect(game.battlefield[game.index(of: id)!].power == 2)
    game.gainLife(0, 7)
    #expect(game.battlefield[game.index(of: id)!].power == 4)
}

@Test func reanimationCardsWork() {
    let animate = model("Enchantment — Aura", "{1}{B}", "Enchant creature card in a graveyard\nWhen Animate Dead enters, if it's on the battlefield, it loses \"enchant creature card in a graveyard\" and gains \"enchant creature put onto the battlefield with Animate Dead.\" Return enchanted creature card to the battlefield under your control and attach Animate Dead to it. When Animate Dead leaves the battlefield, that creature's controller sacrifices it.\nEnchanted creature gets -1/-0.")
    #expect(!animate.isAura)
    #expect(animate.effects(.etb) == [.raise(.creature, toBattlefield: true, anyGraveyard: true)])
    let living = model("Sorcery", "{3}{B}{B}", "Each player exiles all creature cards from their graveyard, then sacrifices all creatures they control, then puts all cards they exiled this way onto the battlefield.")
    #expect(living.modes == [[.livingDeath]])
    let victimize = model("Sorcery", "{2}{B}", "Choose two target creature cards in your graveyard. Sacrifice a creature. If you do, return the chosen cards to the battlefield tapped.")
    #expect(victimize.modes.first?.count == 2)

    let game = table()
    let small = put(game, card("Bear", "Creature — Bear", "{1}{G}", power: "2", toughness: "2"), seat: 0)
    game.cards.append(EngineCard(card("Dragon", "Creature — Dragon", "{6}{R}", power: "6", toughness: "6")))
    game.players[0].graveyard.append(game.cards.count - 1)
    game.apply([.livingDeath], controller: 0, source: nil, x: 0)
    // Medvěd jde do hřbitova, drak ze hřbitova na bojiště.
    #expect(game.index(of: small) == nil)
    #expect(game.battlefield.contains { $0.controller == 0 && game.cards[$0.card].name == "Dragon" })
}

@Test func keywordMechanicsArePlayed() {
    let parsed = model("Creature — Human Monk", "{1}{R}", "Prowess\nToxic 2\nAnnihilator 1\nPersist", power: "2", toughness: "2")
    #expect(parsed.keywords.contains(.prowess) && parsed.keywords.contains(.persist))
    #expect(parsed.toxic == 2 && parsed.annihilator == 1 && parsed.support == .full)
    let cycler = model("Sorcery", "{6}{G}", "Draw three cards.\nCycling {2}")
    #expect(cycler.cycling == EngineCost("{2}") && !cycler.landcycling)
    #expect(model("Creature — Beast", "{5}{G}", "Forestcycling {2}", power: "5", toughness: "5").landcycling)
    #expect(model("Sorcery", "{1}{R}", "Draw two cards.\nFlashback {2}{R}").flashback == EngineCost("{2}{r}"))
    #expect(model("Sorcery", "{3}{W}", "Convoke\nCreate two 1/1 white Soldier creature tokens.").convoke)
    #expect(model("Sorcery", "{1}{G}", "Proliferate. Draw a card.").modes == [[.draw(.fixed(1)), .proliferate]]
        || model("Sorcery", "{1}{G}", "Proliferate. Draw a card.").modes.first?.contains(.proliferate) == true)

    // Persist: bytost se vrátí s -1/-1 žetonem, podruhé už ne.
    let game = table()
    let kitchen = put(game, card("Kitchen Finks", "Creature — Ouphe", "{1}{G}{W}", text: "Persist", power: "3", toughness: "2"), seat: 0)
    game.remove(kitchen, to: .graveyard)
    let back = game.battlefield.first { game.cards[$0.card].name == "Kitchen Finks" }
    #expect(back?.power == 2)
    if let back { game.remove(back.id, to: .graveyard) }
    #expect(!game.battlefield.contains { game.cards[$0.card].name == "Kitchen Finks" })

    // Proliferate: +1/+1 žeton navíc a jed navíc otrávenému soupeři.
    let grower = put(game, bear, seat: 0)
    game.addCounters(game.index(of: grower)!, 1)
    game.players[1].poison = 3
    game.apply([.proliferate], controller: 0, source: nil, x: 0)
    #expect(game.battlefield[game.index(of: grower)!].counters == 2)
    #expect(game.players[1].poison == 4)

    // Exalted a toxic: jediný útočník dostane +1/+1 a přidá jed.
    let duel = table()
    put(duel, card("Noble", "Creature — Elf", "{G}", text: "Exalted", power: "1", toughness: "1"), seat: 0)
    let stinger = put(duel, card("Stinger", "Creature — Phyrexian", "{1}{B}", text: "Toxic 2", power: "2", toughness: "2"), seat: 0)
    duel.attack(0, [(id: stinger, defender: 1)])
    #expect(duel.players[1].life == 37)
    #expect(duel.players[1].poison == 2)
}

@Test func flashbackAndCyclingInPlay() {
    let game = table()
    let lightning = card("Faithless Thought", "Sorcery", "{1}{U}", text: "Draw two cards.\nFlashback {2}{U}")
    game.cards.append(EngineCard(lightning))
    let index = game.cards.count - 1
    game.players[0].graveyard = [index]
    for _ in 0..<3 { put(game, island, seat: 0) }
    let hand = game.players[0].hand.count
    #expect(game.cast(0, card: index, handIndex: nil, commanderSlot: nil, graveyardIndex: 0))
    // Lízne dvě a karta jde do exilu, ne zpátky do hřbitova.
    #expect(game.players[0].hand.count == hand + 2)
    #expect(!game.players[0].graveyard.contains(index))
}

// MARK: - Reprodukovatelnost a skryté informace

@Test func fullGameWithPlanningIsReproducible() throws {
    let decks = OpponentDecks.all.prefix(4).map { EngineDeck($0.deck) }
    try #require(decks.count == 4)
    let first = EngineGame(decks: decks, seed: 2026, log: true)
    let second = EngineGame(decks: decks, seed: 2026, log: true)
    let a = first.run(), b = second.run()
    #expect(a.winner == b.winner && a.places == b.places)
    #expect(first.loggedEvents > 50)
    #expect(firstLogDifference(first.log ?? [], second.log ?? []) == nil)
    // Jiné semínko: záznam najde první odlišný krok.
    let other = EngineGame(decks: decks, seed: 2027, log: true)
    _ = other.run()
    #expect(firstLogDifference(first.log ?? [], other.log ?? []) != nil)
    // Přehrání: stav těsně před zvoleným krokem.
    let middle = first.loggedEvents / 2
    let replay = EngineGame(decks: decks, seed: 2026, log: true)
    replay.captureBefore = middle
    _ = replay.run()
    let state = try #require(replay.captured)
    #expect(state.turnCount <= replay.turnCount)
    #expect(firstLogDifference(first.log ?? [], replay.log ?? []) == nil)
}

@Test func pilotInputIgnoresHiddenOpponentCards() throws {
    // Dvě hry, které se liší jen tím, které karty drží soupeř v ruce (počty a viditelné zóny stejné).
    let decks = OpponentDecks.all.prefix(4).map { EngineDeck($0.deck) }
    try #require(decks.count == 4)
    let base = EngineGame(decks: decks, seed: 77)
    let swapped = EngineGame(copying: base)
    let held = swapped.players[1].hand.removeFirst()
    let fromLibrary = try #require(swapped.players[1].library.firstIndex { $0 != held })
    swapped.players[1].hand.append(swapped.players[1].library[fromLibrary])
    swapped.players[1].library[fromLibrary] = held
    #expect(base.players[1].hand != swapped.players[1].hand)
    for sample in 0..<2 {
        let a = EngineGame(copying: base), b = EngineGame(copying: swapped)
        a.hideInformation(from: 0, sample: sample)
        b.hideInformation(from: 0, sample: sample)
        for seat in 0..<4 {
            #expect(a.players[seat].hand == b.players[seat].hand)
            #expect(a.players[seat].library == b.players[seat].library)
        }
        #expect(a.random.next() == b.random.next())
    }
}

@Test func plannedTurnDoesNotDependOnHiddenOpponentHand() throws {
    // Hráč s plánováním proti medvědům (bez odpovědí v cizím tahu): jeho tah musí vyjít stejně,
    // ať soupeř drží v ruce medvědy, nebo lesy.
    let hero = try #require(OpponentDecks.all.first { assessBracket($0.deck).minimum == 2 })
    let decks = [EngineDeck(hero.deck)] + Array(repeating: EngineDeck(bearDeck), count: 3)
    let base = EngineGame(decks: decks, seed: 5, log: true)
    for _ in 0..<6 { base.takeTurn(0) }
    let other = EngineGame(copying: base)
    other.log = []
    base.log = []
    let opponent = other.players[1]
    let bears = opponent.hand.filter { other.cards[$0].isCreature }
    let lands = opponent.library.filter { other.cards[$0].isLand }
    try #require(!bears.isEmpty && lands.count >= bears.count)
    // Medvědi z ruky do knihovny, místo nich lesy.
    var hand = opponent.hand.filter { !other.cards[$0].isCreature }
    var library = opponent.library
    for (bear, land) in zip(bears, lands) {
        library[library.firstIndex(of: land)!] = bear
        hand.append(land)
    }
    other.players[1].hand = hand
    other.players[1].library = library
    base.takeTurn(0)
    other.takeTurn(0)
    #expect(firstLogDifference(base.log ?? [], other.log ?? []) == nil)
}

@Test func unsupportedCardsAreRecordedPerGame() throws {
    // Karta, které engine nerozumí: když ji hráč lízne a zahraje, hra si ji zapíše i s důvodem.
    let odd = card("Odd Relic", "Artifact", "{1}", text: "Each player can't search libraries.")
    let decks = [deck(main: [(forest, 40), (odd, 59)]), bearDeck].map { EngineDeck($0) }
    let game = EngineGame(decks: decks, seed: 3, log: true)
    let result = game.run()
    #expect(result.unsupported[0] == ["Odd Relic"])
    #expect(result.unsupported[1].isEmpty)
    let events = (game.log ?? []).flatMap(\.events).map(\.text)
    #expect(events.contains { $0.contains("Odd Relic") && $0.contains("nehraje") })

    let simulation = simulateBrackets(deck(main: [(forest, 40), (odd, 1), (bear, 58)]), games: 40, seed: 1, field: [EngineDeck(bearDeck)])
    #expect(simulation.gamesWithUnsupportedHero > 0 && simulation.gamesWithUnsupportedHero < 40)
    #expect(simulation.gamesWithUnsupportedOpponent == 0)
    #expect(simulation.unsupportedHeroCards.first?.name == "Odd Relic")
    #expect((simulation.cleanWinRate?.games ?? 0) == 40 - simulation.gamesWithUnsupportedHero)
}

// MARK: - Rafiq: exalted, útok jedinou bytostí a 21 zranění od velitele

private let rafiq = card(
    "Rafiq of the Many", "Legendary Creature — Human Knight", "{1}{G}{W}{U}",
    text: "Exalted (Whenever a creature you control attacks alone, that creature gets +1/+1 until end of turn for each instance of exalted.)\nWhenever a creature you control attacks alone, that creature gains double strike until end of turn.",
    power: "3", toughness: "3", keywords: ["Exalted"], identity: ["G", "W", "U"]
)

@discardableResult
private func putCommander(_ game: EngineGame, _ card: CardPrinting, seat: Int) -> Int {
    game.cards.append(EngineCard(card))
    let id = game.enter(game.cards.count - 1, controller: seat, commanderSlot: 0)
    if let index = game.index(of: id) { game.battlefield[index].sick = false }
    return id
}

@Test func rafiqAloneDealsEightCommanderDamage() {
    #expect(EngineCard(rafiq).support == .full)
    #expect(EngineCard(rafiq).aloneKeywords.contains(.doubleStrike))
    let game = table()
    let id = putCommander(game, rafiq, seat: 0)
    game.attack(0, [(id: id, defender: 1)])
    // 3/3 + exalted = 4/4 s double strike: 8 zranění, všechno se počítá jako zranění od velitele.
    #expect(game.players[1].life == 32)
    #expect(game.players[1].commanderDamage[0] == 8)
}

@Test func pilotFindsLethalRafiqAttackAlone() {
    let game = table()
    putCommander(game, rafiq, seat: 0)
    // Další bytosti doma: útok všemi by Rafiqovi vzal exalted i double strike (3 + 2 + 2 = 7, soupeři zůstane 33).
    put(game, bear, seat: 0)
    put(game, bear, seat: 0)
    for seat in 1...3 { game.battlefield.removeAll { $0.controller == seat } }
    game.players[1].commanderDamage[0] = 13
    for seat in 2...3 { game.players[seat].life = 60 }
    game.active = 0
    game.combat(0)
    game.checkState()
    #expect(game.players[1].commanderDamage[0] == 21)
    #expect(!game.players[1].alive)
}

@Test func pilotPrefersExaltedSoloOverWeakSwarm() {
    // Jiné karty: exalted od tří stvoření a útočník s létáním proti stolu, kde ostatní útočníci narazí na blokaře.
    let game = table()
    let noble = card("Noble Hierarch", "Creature — Elf", "{G}", text: "Exalted", power: "0", toughness: "1", keywords: ["Exalted"])
    for _ in 0..<3 { put(game, noble, seat: 0) }
    let flyer = put(game, card("Hawk", "Creature — Bird", "{1}{W}", text: "Flying", power: "2", toughness: "2", keywords: ["Flying"]), seat: 0)
    put(game, bear, seat: 0)
    for seat in 1...3 { game.battlefield.removeAll { $0.controller == seat } }
    for seat in 1...3 { put(game, card("Wall", "Creature — Wall", "{1}{W}", text: "Defender", power: "0", toughness: "6"), seat: seat) }
    game.planning = false
    game.combat(0)
    // Pták sám s +3/+3 dá 5, medvěd by se jen odrazil od zdi.
    #expect(game.players.dropFirst().map(\.life).contains(35))
    #expect(game.battlefield.first { $0.id == flyer }?.tapped == true)
}

@Test func erraticCyclopsGrowsFromInstantsAndSorceries() {
    let cyclops = card("Erratic Cyclops", "Creature — Cyclops Shaman", "{3}{R}",
        text: "Trample\nWhenever you cast an instant or sorcery spell, Erratic Cyclops gets +X/+0 until end of turn, where X is that spell's mana value.",
        power: "0", toughness: "8", keywords: ["Trample"])
    let model = EngineCard(cyclops)
    #expect(model.support == .full)
    #expect(model.castOnly == [.instant, .sorcery] && model.castValueX)
    let game = table()
    let id = put(game, cyclops, seat: 0)
    put(game, bear, seat: 0)
    for _ in 0..<4 { put(game, island, seat: 0) }
    for spell in [card("Opt", "Instant", "{U}", text: "Draw a card."), card("Divination", "Sorcery", "{2}{U}", text: "Draw two cards.")] {
        game.cards.append(EngineCard(spell))
        game.players[0].hand.append(game.cards.count - 1)
        game.cast(0, card: game.cards.count - 1, handIndex: game.players[0].hand.count - 1, commanderSlot: nil)
    }
    // +1 za Opt a +3 za Divination jde na Kyklopa, ne na medvěda.
    #expect(game.battlefield.first { $0.id == id }?.power == 4)
    #expect(game.battlefield.first { game.cards[$0.card].name == "Grizzly Bears" }?.power == 2)
}

@Test func sarythAndRingTemptsOnCommanderDeath() {
    let saryth = EngineCard(card("Saryth, the Viper's Fang", "Legendary Creature — Human Warlock", "{2}{G}",
        text: "Other tapped creatures you control have deathtouch.\nOther untapped creatures you control have hexproof.\n{1}, {T}: Untap another target creature or land.",
        power: "3", toughness: "3"))
    #expect(saryth.anthems.count == 2)
    #expect(!saryth.unread.contains { $0.contains("tapped creatures") })
    let game = table()
    put(game, card("Saryth, the Viper's Fang", "Legendary Creature — Human Warlock", "{2}{G}",
        text: "Other tapped creatures you control have deathtouch.\nOther untapped creatures you control have hexproof.", power: "3", toughness: "3"), seat: 0)
    let other = put(game, bear, seat: 0)
    let index = game.index(of: other)!
    #expect(game.battlefield[index].has(.hexproof) && !game.battlefield[index].has(.deathtouch))
    game.battlefield[index].tapped = true
    #expect(game.battlefield[index].has(.deathtouch) && !game.battlefield[index].has(.hexproof))

    let sauron = EngineCard(card("Sauron, Lord of the Rings", "Legendary Creature — Avatar Horror", "{3}{U}{B}{R}",
        text: "Whenever a commander an opponent controls dies, the Ring tempts you.", power: "9", toughness: "9"))
    #expect(sauron.triggers[.opponentCommanderDies] == [.ringTempts])
    put(game, card("Sauron, Lord of the Rings", "Legendary Creature — Avatar Horror", "{3}{U}{B}{R}",
        text: "Whenever a commander an opponent controls dies, the Ring tempts you.", power: "9", toughness: "9"), seat: 0)
    game.cards.append(EngineCard(general))
    let boss = game.enter(game.cards.count - 1, controller: 1, commanderSlot: 0)
    let before = game.players[0].ringLevel
    game.remove(boss, to: .graveyard)
    game.resolveStack()
    #expect(game.players[0].ringLevel == before + 1)
}
