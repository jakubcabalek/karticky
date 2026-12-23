import Foundation
import Testing
@testable import KartickyCore

// Pravidla boje (CR 506–511, 702) důležitá pro kalkulačku combatu.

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

private func table() -> EngineGame {
    let game = EngineGame(decks: Array(repeating: EngineDeck(bearDeck), count: 4), seed: 1, planning: false)
    game.players[0].hand = []
    game.battlefield.removeAll()
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ printing: CardPrinting, seat: Int = 0) -> Permanent {
    game.cards.append(EngineCard(printing))
    let id = game.enter(game.cards.count - 1, controller: seat)
    let index = game.index(of: id)!
    game.battlefield[index].sick = false
    return game.battlefield[index]
}

private func creature(_ name: String, _ cost: String, _ text: String = "", _ power: Int = 2, _ toughness: Int = 2, type: String = "Creature — Bear") -> CardPrinting {
    card(name, type, cost, text: text, power: "\(power)", toughness: "\(toughness)")
}

@Test func evasionKeywordsAreReadAndPlayed() {
    let game = table()
    let shade = put(game, creature("Shade", "{1}{B}", "Fear"))
    let rider = put(game, creature("Rider", "{1}{R}", "Intimidate"))
    let sneak = put(game, creature("Sneak", "{1}{U}", "Skulk", 2, 1))
    let ghost = put(game, creature("Ghost", "{1}{B}", "Shadow"))
    let horse = put(game, creature("Nomad", "{1}{W}", "Horsemanship"))
    let walker = put(game, creature("Walker", "{1}{B}", "Swampwalk"))
    for model in [shade, rider, sneak, ghost, horse, walker] { #expect(game.cards[model.card].support == .full) }
    let green = put(game, creature("Elf", "{1}{G}", "", 3, 3), seat: 1)
    let black = put(game, creature("Zombie", "{1}{B}", "", 1, 1), seat: 1)
    let red = put(game, creature("Goblin", "{R}", "", 1, 1), seat: 1)
    let golem = put(game, card("Golem", "Artifact Creature — Golem", "{3}", power: "3", toughness: "3"), seat: 1)
    #expect(!game.canBlock(green, shade) && game.canBlock(black, shade) && game.canBlock(golem, shade))
    #expect(!game.canBlock(green, rider) && game.canBlock(red, rider) && game.canBlock(golem, rider))
    #expect(!game.canBlock(green, sneak) && game.canBlock(red, sneak))
    #expect(!game.canBlock(green, ghost))
    #expect(!game.canBlock(green, horse))
    #expect(game.canBlock(green, walker))
    put(game, card("Swamp", "Basic Land — Swamp", text: "({T}: Add {B}.)"), seat: 1)
    #expect(!game.canBlock(green, walker))
    let shadowBlocker = put(game, creature("Wisp", "{B}", "Shadow", 1, 1), seat: 1)
    #expect(game.canBlock(shadowBlocker, ghost) && !game.canBlock(shadowBlocker, shade))
}

@Test func staticProtectionStopsBlocksAndDamage() {
    let game = table()
    let knight = put(game, creature("Knight", "{W}{W}", "First strike\nProtection from black", 2, 2))
    #expect(game.cards[knight.card].protectionColors == ManaBit.black)
    #expect(game.cards[knight.card].support == .full)
    let zombie = put(game, creature("Zombie", "{1}{B}", "", 4, 4), seat: 1)
    #expect(!game.canBlock(zombie, knight))
    let from = DamageFrom(controller: 1, permanent: zombie, colors: game.colorsOf(zombie), combat: true)
    #expect(game.dealDamage(knight.id, 4, from: from) == 0)
    // Ochrana vydrží i konec tahu (není to dočasný efekt).
    game.endTurn()
    #expect(game.battlefield.first { $0.id == knight.id }?.protection == ManaBit.black)
    let both = EngineCard(creature("Paladin", "{2}{W}", "Protection from white and from blue"))
    #expect(both.protectionColors == ManaBit.white | ManaBit.blue)
}

@Test func witherAndInfectLeaveMinusCounters() {
    let game = table()
    let wither = put(game, creature("Thorn", "{1}{B}", "Wither", 2, 2))
    let target = put(game, creature("Elf", "{1}{G}", "", 3, 3), seat: 1)
    game.dealDamage(target.id, 2, from: DamageFrom(controller: 0, permanent: wither, colors: game.colorsOf(wither), combat: true))
    let after = game.battlefield.first { $0.id == target.id }!
    #expect(after.counters == -2 && after.damage == 0)
    game.endTurn()
    #expect(game.battlefield.first { $0.id == target.id }?.counters == -2)
}

@Test func attackingPlaneswalkerRemovesLoyaltyAndTrampleSpillsOver() {
    let game = table()
    let walker = put(game, card("Sage", "Legendary Planeswalker — Test", "{2}{U}{U}", text: "+1: Draw a card."), seat: 1)
    let walkerIndex = game.index(of: walker.id)!
    game.battlefield[walkerIndex].loyalty = 4
    let ogre = put(game, creature("Ogre", "{2}{R}", "", 3, 3))
    let life = game.players[1].life
    game.attack(0, [(ogre.id, 1)], planeswalkers: [ogre.id: walker.id])
    game.testCombatDamage()
    #expect(game.battlefield.first { $0.id == walker.id }?.loyalty == 1)
    #expect(game.players[1].life == life)
    game.battlefield[game.index(of: ogre.id)!].attacking = nil
    let wurm = put(game, creature("Wurm", "{4}{G}", "Trample", 5, 5))
    game.attack(0, [(wurm.id, 1)], planeswalkers: [wurm.id: walker.id])
    game.testCombatDamage()
    game.checkState()
    #expect(game.battlefield.first { $0.id == walker.id } == nil)
    #expect(game.players[1].life == life - 4)
    #expect(game.battlefield.first { $0.id == wurm.id }?.attackingPermanent == walker.id)
}

@Test func noncombatDamageToPlaneswalkerRemovesLoyalty() {
    let game = table()
    let walker = put(game, card("Sage", "Legendary Planeswalker — Test", "{2}{U}{U}", text: "+1: Draw a card."), seat: 1)
    game.battlefield[game.index(of: walker.id)!].loyalty = 5
    game.dealDamage(walker.id, 2)
    #expect(game.battlefield.first { $0.id == walker.id }?.loyalty == 3)
}

// MARK: - Vrstvy (CR 613)

private func enchant(_ game: EngineGame, _ aura: CardPrinting, on host: Permanent, seat: Int = 0) {
    let id = put(game, aura, seat: seat).id
    game.battlefield[game.index(of: id)!].attachedTo = host.id
    game.refreshStatics()
}

@Test func auraSetsBasePowerAndRemovesAbilities() {
    let lignify = EngineCard(card("Lignify", "Tribal Enchantment — Treefolk Aura", "{1}{G}", text: "Enchant creature\nEnchanted creature is a Treefolk with base power and toughness 0/4 and loses all abilities."))
    #expect(lignify.attach?.basePower == 0 && lignify.attach?.baseToughness == 4 && lignify.attach?.losesAbilities == true)
    #expect(lignify.support == .full)
    let game = table()
    let dragon = put(game, creature("Dragon", "{4}{R}{R}", "Flying", 6, 6), seat: 1)
    put(game, card("Anthem", "Enchantment", "{2}{W}", text: "Creatures you control get +1/+1."), seat: 1)
    enchant(game, card("Lignify", "Tribal Enchantment — Treefolk Aura", "{1}{G}", text: "Enchant creature\nEnchanted creature is a Treefolk with base power and toughness 0/4 and loses all abilities."), on: dragon)
    let after = game.battlefield.first { $0.id == dragon.id }!
    // 7b nastaví 0/4, 7c přidá +1/+1 z anthemu (CR 613.4).
    #expect(after.power == 1 && after.toughness == 5)
    #expect(!after.has(.flying))
}

@Test func lostAbilitiesStopStaticBonuses() {
    let game = table()
    let lord = put(game, creature("Lord", "{1}{B}{B}", "Other creatures you control get +1/+1.", 2, 2), seat: 1)
    let zombie = put(game, creature("Zombie", "{B}", "", 2, 2), seat: 1)
    #expect(game.battlefield.first { $0.id == zombie.id }?.power == 3)
    enchant(game, card("Transformation", "Enchantment — Aura", "{1}{G}", text: "Enchant creature\nEnchanted creature loses all abilities and is a green Elk creature with base power and toughness 3/3."), on: lord)
    #expect(game.battlefield.first { $0.id == zombie.id }?.power == 2)
    #expect(game.battlefield.first { $0.id == lord.id }?.power == 3)
}

@Test func imprisonedCreatureIsOnlyALand() {
    let game = table()
    let titan = put(game, creature("Titan", "{4}{G}{G}", "Trample", 7, 7), seat: 1)
    enchant(game, card("Prison", "Enchantment — Aura", "{2}{U}", text: "Enchant creature, land, or planeswalker\nEnchanted permanent is a colorless land with \"{T}: Add {C}\" and loses all other card types and abilities."), on: titan)
    let after = game.battlefield.first { $0.id == titan.id }!
    #expect(!after.isCreature)
    #expect(game.availableMana(1).contains { $0.mask == ManaBit.colorless })
}

@Test func equipmentSetsBasePower() {
    let game = table()
    let elf = put(game, creature("Elf", "{G}", "", 1, 1))
    enchant(game, card("Belt", "Artifact — Equipment", "{4}", text: "Equipped creature has base power and toughness 10/10.\nEquip {10}"), on: elf)
    #expect(game.battlefield.first { $0.id == elf.id }?.power == 10)
}

@Test func scopedAnthemsReachOpponentsAndAllCreatures() {
    let game = table()
    let mine = put(game, creature("Elf", "{G}", "", 2, 2, type: "Creature — Elf"))
    let theirs = put(game, creature("Bird", "{1}{U}", "Flying", 2, 2), seat: 1)
    put(game, card("Curse", "Enchantment", "{2}{B}", text: "Creatures your opponents control get -1/-1."))
    #expect(game.battlefield.first { $0.id == theirs.id }?.power == 1)
    #expect(game.battlefield.first { $0.id == mine.id }?.power == 2)
    put(game, card("Archetype", "Enchantment Creature — Human Wizard", "{4}{U}{U}", text: "Creatures your opponents control lose flying and can't have or gain flying.", power: "3", toughness: "2"))
    #expect(game.battlefield.first { $0.id == theirs.id }?.has(.flying) == false)
    put(game, card("Massacre", "Enchantment", "{2}{B}", text: "Non-Elf creatures get -1/-1."), seat: 2)
    #expect(game.battlefield.first { $0.id == mine.id }?.power == 2)
    #expect(game.battlefield.first { $0.id == theirs.id }?.power == 0)
    let avatar = EngineCard(card("Avatar", "Creature — Avatar", "{6}{R}{R}", text: "All creatures have double strike.", power: "8", toughness: "8"))
    #expect(avatar.anthems.first?.scope == .all && avatar.anthems.first?.keywords == .doubleStrike)
    // Neznámá schopnost: věta zůstane nepřečtená.
    #expect(EngineCard(card("X", "Enchantment", "{2}", text: "Creatures your opponents control have ward {2}.")).anthems.isEmpty)
}

@Test func manlandsWithAllCreatureTypesAndUnblockableKeyrunes() {
    let vault = EngineCard(card("Vault", "Land", "", text: "{T}: Add {C}.\n{1}: This land becomes a 2/2 creature with all creature types until end of turn. It's still a land."))
    #expect(vault.activated.contains { $0.effects == [.animate(power: 2, toughness: 2, keywords: [])] })
    #expect(vault.support == .full)
    let keyrune = EngineCard(card("Keyrune", "Artifact", "{3}", text: "{T}: Add {U} or {B}.\n{U}{B}: This artifact becomes a 2/2 blue and black Horror artifact creature until end of turn and can't be blocked this turn."))
    #expect(keyrune.activated.contains { $0.effects == [.animate(power: 2, toughness: 2, keywords: .unblockable)] })
}

@Test func staticBlockRestrictionsAreEnforced() {
    let game = table()
    let champion = put(game, creature("Champion", "{1}{G}", "Creatures with power less than this creature's power can't block creatures you control.", 3, 3))
    #expect(game.cards[champion.card].support == .full)
    let attacker = put(game, creature("Attacker", "{G}", "", 1, 1))
    let small = put(game, creature("Small", "{G}", "", 2, 2), seat: 1)
    let big = put(game, creature("Big", "{G}", "", 3, 3), seat: 1)
    game.refreshStatics()
    #expect(!game.canBlock(small, attacker))
    #expect(game.canBlock(big, attacker))

    let sidar = EngineCard(creature("Sidar", "{2}{W}", "Creatures your opponents control without flying or reach can't block creatures with power 2 or less.", 2, 3))
    #expect(sidar.combatRules == [CombatRule(kind: .cantBlock, attackerMaxPower: 2, blockerOpponents: true, blockerWithout: [.flying, .reach])])
    let tetsuko = EngineCard(creature("Tetsuko", "{1}{U}", "Creatures you control with power or toughness 1 or less can't be blocked.", 1, 3))
    #expect(tetsuko.combatRules.first?.attackerPowerOrToughnessMax == 1)
}

@Test func attackRestrictionsAndCombatLimits() {
    let game = table()
    put(game, card("Wurm", "Enchantment", "{1}{G}", text: "Creatures with flying can't attack you or planeswalkers you control."), seat: 1)
    let flyer = put(game, creature("Flyer", "{1}{U}", "Flying"))
    let walker = put(game, creature("Walker", "{1}{G}"))
    game.refreshStatics()
    #expect(!game.combatRulesAllow(flyer, against: 1))
    #expect(game.combatRulesAllow(walker, against: 1))
    let moved = game.applyAttackRules(0, [(flyer.id, 1), (walker.id, 1)])
    #expect(moved.first { $0.id == flyer.id }?.defender != 1)

    put(game, creature("Arbiter", "{4}", "No more than one creature can attack each combat.\nNo more than one creature can block each combat.", 1, 5), seat: 2)
    game.refreshStatics()
    #expect(game.combatLimit(attack: true) == 1)
    #expect(game.combatLimit(attack: false) == 1)
    #expect(game.applyAttackRules(0, [(walker.id, 1), (flyer.id, 3)]).count == 1)

    let cloak = EngineCard(card("Cloak", "Artifact — Equipment", "{3}", text: "Equipped creature can't be blocked and has shroud.\nEquip {2}"))
    #expect(cloak.attach?.keywords == [.unblockable, .shroud])
    #expect(cloak.support == .full)
}

@Test func godsNeedHandSizeAndOpponentsMustAttack() {
    let game = table()
    let kefnet = put(game, creature("Kefnet", "{2}{U}", "Flying\nThis creature can't attack or block unless you have seven or more cards in hand.", 4, 5))
    #expect(game.cards[kefnet.card].support == .full)
    let attacker = put(game, creature("Bear", "{1}{G}"), seat: 1)
    game.refreshStatics()
    let locked = game.battlefield[game.index(of: kefnet.id)!]
    #expect(locked.attackLocked && locked.blockLocked)
    #expect(!game.canBlock(locked, attacker))

    let turtle = EngineCard(creature("Turtle", "{4}{U}{U}", "Creatures your opponents control attack each combat if able.", 5, 7))
    #expect(turtle.combatRules == [CombatRule(kind: .opponentsMustAttack)])
    let annex = EngineCard(card("Annex", "Artifact", "{2}{W}{W}", text: "Creatures can't attack you or planeswalkers you control unless their controller pays {W/P} for each of those creatures."))
    #expect(annex.attackTax == 1)
}

@Test func attackKeywordsTriggerOnAttack() {
    let game = table()
    let crier = put(game, creature("Crier", "{1}{R}", "Battle cry (Whenever this creature attacks, each other attacking creature gets +1/+0 until end of turn.)", 2, 2))
    let brawler = put(game, creature("Brawler", "{1}{R}", "Melee (Whenever this creature attacks, it gets +1/+1 until end of turn for each opponent you attacked this combat.)", 2, 2))
    let mentor = put(game, creature("Sage", "{2}{W}", "Mentor (Whenever this creature attacks, put a +1/+1 counter on target attacking creature with lesser power.)", 3, 3))
    let rookie = put(game, creature("Rookie", "{W}", "Training (Whenever this creature attacks with another creature with greater power, put a +1/+1 counter on this creature.)", 1, 1))
    let model = game.cards[crier.card]
    #expect(model.combatKeywords.battleCry && model.support == .full)
    #expect(game.cards[rookie.card].combatKeywords.training)
    #expect(game.cards[mentor.card].combatKeywords.mentor)
    #expect(game.cards[brawler.card].combatKeywords.melee)
    game.applyAttackKeywords(0, [])
    for (id, defender) in [(crier.id, 1), (brawler.id, 1), (mentor.id, 2), (rookie.id, 3)] {
        game.battlefield[game.index(of: id)!].attacking = defender
    }
    game.applyAttackKeywords(0, [(crier.id, 1), (brawler.id, 1), (mentor.id, 2), (rookie.id, 3)])
    let at = { (id: Int) in game.battlefield[game.index(of: id)!] }
    #expect(at(crier.id).power - at(crier.id).counters == 2)
    #expect(at(brawler.id).power == 2 + 1 + 3 && at(brawler.id).toughness == 2 + 3)
    #expect(game.battlefield.map(\.counters).reduce(0, +) == 2, "\(game.battlefield.map { ($0.power, $0.counters) })")

    let hydra = EngineCard(creature("Hydra", "{4}{G}", "Myriad\nAfflict 2", 4, 4))
    #expect(hydra.combatKeywords.myriad && hydra.combatKeywords.afflict == 2)
}

@Test func myriadCopiesAttackOtherOpponentsAndLeave() {
    let game = table()
    let hydra = put(game, creature("Hydra", "{4}{G}", "Myriad", 4, 4))
    game.attack(0, [(hydra.id, 1)])
    #expect(game.players[2].life < 40 && game.players[3].life < 40)
    #expect(game.battlefield.filter { $0.isToken }.isEmpty)
}

@Test func instantRemovalIsHeldForTheAttack() {
    let game = table()
    let shock = EngineCard(card("Zap", "Instant", "{R}", text: "Zap deals 3 damage to target creature."))
    #expect(game.heldForResponse(shock))
    #expect(!game.heldForResponse(EngineCard(card("Rot", "Sorcery", "{1}{B}", text: "Destroy target creature."))))
    // Burn do libovolného cíle se nedrží: jinak ho Mono-Red Burn nikdy nepošle do hráče (regrese z forge-bench).
    #expect(!game.heldForResponse(EngineCard(card("Shock", "Instant", "{R}", text: "Shock deals 2 damage to any target."))))
    // Obránce (hráč 1) má v ruce Zap a horu; útočník (hráč 0) útočí medvědem 3/3, další bytost 4/4 doma.
    let mountain = card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)")
    put(game, mountain, seat: 1)
    game.cards.append(shock)
    game.players[1].hand = [game.cards.count - 1]
    let attacker = put(game, creature("Bear", "{1}{G}", "", 3, 3))
    let home = put(game, creature("Home", "{1}{G}", "", 4, 4))
    game.battlefield[game.index(of: home.id)!].sick = true
    game.attack(0, [(attacker.id, 1)])
    #expect(game.players[1].hand.isEmpty)
    #expect(game.index(of: attacker.id) == nil)
    #expect(game.index(of: home.id) != nil)
}

@Test func combatTrickWinsTheBlock() {
    let game = table()
    let growth = EngineCard(card("Growth", "Instant", "{G}", text: "Target creature gets +3/+3 until end of turn."))
    #expect(game.trickStats(growth)?.power == 3)
    put(game, forest)
    game.cards.append(growth)
    game.players[0].hand = [game.cards.count - 1]
    let attacker = put(game, creature("Bear", "{1}{G}", "", 2, 2))
    let wall = put(game, creature("Wall", "{2}{W}", "", 3, 3), seat: 1)
    game.attack(0, [(attacker.id, 1)])
    // Medvěd 2/2 by proti 3/3 umřel; s pumpou přežije a zeď zabije (pokud ji obránce zablokoval).
    #expect(game.lastBlocks.contains { $0.blocker == wall.id })
    #expect(game.players[0].hand.isEmpty)
    #expect(game.index(of: attacker.id) != nil)
    #expect(game.index(of: wall.id) == nil)
}

@Test func flashCreatureAmbushesAttacker() {
    let game = table()
    let ambusher = EngineCard(creature("Ambusher", "{1}{G}", "Flash", 3, 3))
    #expect(game.heldFlash(ambusher))
    put(game, forest, seat: 1)
    put(game, forest, seat: 1)
    game.cards.append(ambusher)
    game.players[1].hand = [game.cards.count - 1]
    let attacker = put(game, creature("Bear", "{1}{G}", "", 2, 2))
    game.attack(0, [(attacker.id, 1)])
    #expect(game.players[1].hand.isEmpty)
    #expect(game.index(of: attacker.id) == nil)
}

@Test func moreCombatStaticsAndTriggers() {
    let game = table()
    let frostfang = put(game, creature("Frostfang", "{3}{G}", "Attacking creatures you control have deathtouch.", 2, 6))
    let monument = EngineCard(card("Monument", "Artifact", "{5}", text: "Colorless creatures you control get +2/+2."))
    #expect(monument.anthems.first?.colorlessOnly == true)
    let animosity = put(game, card("Animosity", "Enchantment", "{2}{R}", text: "Whenever a creature you control attacks, it gets +1/+0 until end of turn for each other attacking creature that shares a creature type with it."))
    let heritage = put(game, card("Heritage", "Enchantment", "{2}{W}", text: "Whenever one or more creatures attack, you may have target attacking creature gain double strike until end of turn."))
    for model in [frostfang, animosity, heritage] { #expect(game.cards[model.card].support == .full, "\(game.cards[model.card].unread)") }
    let first = put(game, creature("Elf One", "{G}", "", 2, 2, type: "Creature — Elf"))
    let second = put(game, creature("Elf Two", "{G}", "", 3, 3, type: "Creature — Elf"))
    game.battlefield[game.index(of: first.id)!].attacking = 1
    game.battlefield[game.index(of: second.id)!].attacking = 1
    game.refreshStatics()
    game.applyAttackKeywords(0, [(first.id, 1), (second.id, 1)])
    let elf = game.battlefield[game.index(of: second.id)!]
    #expect(elf.has(.deathtouch) && elf.has(.doubleStrike) && elf.power == 4)

    let baloth = EngineCard(creature("Baloth", "{4}{G}{G}", "Trample\nLieutenant — As long as you control your commander, this creature gets +2/+2 and other creatures you control get +2/+2 and have trample.", 5, 5))
    #expect(baloth.support == .full && baloth.anthems.count == 2)
    let growth = EngineCard(card("Growth", "Enchantment", "{1}{G}{G}{G}{G}", text: "At the beginning of each combat, double the power and toughness of each creature you control until end of turn."))
    #expect(growth.combatKeywords.doublesAtCombat)
}

@Test func scalingByColorsAndLandsAndTeamHexproof() {
    let game = table()
    let elder = put(game, creature("Elder", "{1}{G}{W}", "Vigilance\nThis creature gets +1/+1 for each color among permanents you control.", 0, 0))
    _ = put(game, creature("Bolt Kid", "{R}", "", 1, 1))
    let avatar = put(game, creature("Avatar", "{4}{G}{G}", "Reach, trample\nThis creature gets +1/+1 for each land you control and each land card in your graveyard.", 0, 0))
    _ = put(game, forest)
    game.players[0].graveyard.append(game.cards.count - 1)
    let shalai = put(game, creature("Shalai", "{3}{W}", "Flying\nYou, planeswalkers you control, and other creatures you control have hexproof.", 3, 4))
    for model in [elder, avatar, shalai] { #expect(game.cards[model.card].support == .full, "\(game.cards[model.card].unread)") }
    game.refreshStatics()
    // Barvy: zelená, bílá (Elder, Shalai) a červená.
    #expect(game.battlefield[game.index(of: elder.id)!].power == 3)
    // Jedna země na bojišti a jedna karta země ve hřbitově.
    #expect(game.battlefield[game.index(of: avatar.id)!].power == 2)
    #expect(game.battlefield[game.index(of: avatar.id)!].has(.hexproof))
    #expect(!game.battlefield[game.index(of: shalai.id)!].has(.hexproof))
    let intervention = EngineCard(card("Intervention", "Instant", "{1}{G}", text: "Permanents you control gain hexproof and indestructible until end of turn."))
    #expect(intervention.support == .full)
}

@Test func calculatorReportsCombatGaps() {
    #expect(isCombatSentence("creatures you control get +1/+1 for each color among permanents you control."))
    #expect(!isCombatSentence("{3}, {t}: draw a card."))
    let model = EngineCard(creature("Mystery", "{2}{G}", "This creature gets +1/+1 for each quest counter among spells you've cast.\n{3}, {T}: Draw a card if you control a Wizard named Bob.", 2, 2))
    #expect(model.combatUnread.count == 1)
}
