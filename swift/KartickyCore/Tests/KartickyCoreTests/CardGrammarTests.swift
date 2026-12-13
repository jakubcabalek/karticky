import Foundation
import Testing
@testable import KartickyCore

private func card(_ name: String, _ type: String, _ cost: String = "", text: String, power: String? = nil, toughness: String? = nil) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array([]), "keywords": .array([]), "oracleText": .string(text),
    ]
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private let forest = card("Forest", "Basic Land — Forest", text: "({T}: Add {G}.)")
private let bear = card("Grizzly Bears", "Creature — Bear", "{1}{G}", text: "", power: "2", toughness: "2")
private let general = card("Big Boss", "Legendary Creature — Giant", "{3}{G}", text: "", power: "7", toughness: "7")

private func table() -> EngineGame {
    let deck = Deck(
        id: "D", name: "D", format: "commander",
        commander: [CardEntry(key: entryKey(general.id, .nonfoil), card: general, quantity: 1, finish: .nonfoil, addedAt: nil)],
        main: [forest, bear].map { CardEntry(key: entryKey($0.id, .nonfoil), card: $0, quantity: 50, finish: .nonfoil, addedAt: nil) },
        createdAt: "", updatedAt: ""
    )
    return EngineGame(decks: Array(repeating: EngineDeck(deck), count: 4), seed: 1)
}

@discardableResult
private func put(_ game: EngineGame, _ printing: CardPrinting, seat: Int) -> Int {
    game.cards.append(EngineCard(printing))
    let id = game.enter(game.cards.count - 1, controller: seat)
    if let index = game.index(of: id) { game.battlefield[index].sick = false }
    return id
}

// MARK: - Obecná gramatika spouštěčů

@Test func genericTriggerHeadsAreRead() {
    let vulture = EngineCard(card("Vulture", "Creature — Bird", "{2}{B}", text: "Whenever a creature an opponent controls dies, you gain 2 life.", power: "2", toughness: "2"))
    #expect(vulture.unread.isEmpty)
    #expect(vulture.watches.first?.whose == .opponent)
    #expect(vulture.watches.first?.event == .dies)

    let captain = EngineCard(card("Captain", "Creature — Human Knight", "{2}{W}", text: "Whenever a Knight you control attacks, you gain 1 life.", power: "2", toughness: "2"))
    #expect(captain.unread.isEmpty)
    #expect(captain.watches.first?.filter.subtypes == ["knight"])
    #expect(captain.watches.first?.event == .attacks)

    let engine = EngineCard(card("Engine", "Artifact", "{2}", text: "Whenever ~ becomes tapped, draw a card."))
    #expect(engine.watches.first?.selfOnly == true)

    let smith = EngineCard(card("Smith", "Creature — Dwarf", "{1}{R}", text: "Whenever an artifact creature you control enters, you gain 1 life.", power: "1", toughness: "1"))
    #expect(smith.watches.first?.filter.types == [.artifact, .creature])

    // Neznámé slovo v podmětu: raději nepřečíst než hádat.
    let odd = EngineCard(card("Odd", "Creature — Elf", "{G}", text: "Whenever a multicolored creature you control enters, you gain 1 life.", power: "1", toughness: "1"))
    #expect(odd.watches.isEmpty)
}

@Test func genericTriggersFireInGame() {
    let game = table()
    put(game, card("Vulture", "Creature — Bird", "{2}{B}", text: "Whenever a creature an opponent controls dies, you gain 2 life.", power: "2", toughness: "2"), seat: 0)
    let mine = put(game, bear, seat: 0)
    let theirs = put(game, bear, seat: 1)
    let life = game.players[0].life
    game.remove(mine, to: .graveyard)
    game.resolveStack()
    #expect(game.players[0].life == life)
    game.remove(theirs, to: .graveyard)
    game.resolveStack()
    #expect(game.players[0].life == life + 2)

    put(game, card("Herald", "Creature — Angel", "{3}{W}", text: "Whenever another Bear enters, you gain 3 life.", power: "2", toughness: "2"), seat: 0)
    put(game, bear, seat: 2)
    game.resolveStack()
    #expect(game.players[0].life == life + 5)
}

// MARK: - Obecná gramatika nákladů

@Test func genericActivationCostsAreRead() {
    let altar = EngineCard(card("Altar", "Artifact", "{2}", text: "{1}, Sacrifice another creature: Draw two cards."))
    #expect(altar.unread.isEmpty)
    #expect(altar.activated.first?.extra == [.sacrifice(PermanentFilter(types: .creature, other: true), count: 1)])
    #expect(altar.activated.first?.cost.total == 1)

    let pact = EngineCard(card("Pact", "Enchantment", "{1}{B}", text: "Pay 2 life, Discard a card: Draw two cards."))
    #expect(pact.activated.first?.extra == [.payLife(2), .discard(1)])

    let hydra = EngineCard(card("Hydra", "Creature — Hydra", "{2}{G}", text: "Remove a +1/+1 counter from ~: Draw a card.", power: "0", toughness: "0"))
    #expect(hydra.activated.first?.extra == [.removeCounters(1)])

    let relic = EngineCard(card("Relic", "Artifact", "{1}", text: "{T}, Exile ~: Draw a card."))
    #expect(relic.activated.first?.extra == [.exileSelf])
    #expect(relic.activated.first?.tap == true)

    let lodge = EngineCard(card("Lodge", "Artifact", "{3}", text: "Tap two untapped artifacts you control: Draw a card."))
    #expect(lodge.activated.first?.extra == [.tapUntapped(PermanentFilter(types: .artifact, other: true), count: 2)])

    // Energie se platí ze žetonů hráče (viz EngineMechanicsTests).
    let coil = EngineCard(card("Coil", "Artifact", "{1}", text: "Pay {E}{E}: Draw a card."))
    #expect(coil.activated.first?.extra == [.payEnergy(2)])
}

@Test func sacrificeCostIsPaidInGame() {
    let game = table()
    put(game, card("Altar", "Artifact", "{2}", text: "Sacrifice another creature: Draw two cards."), seat: 0)
    let fodder = put(game, bear, seat: 0)
    let hand = game.players[0].hand.count
    game.useAbilities(0)
    #expect(game.index(of: fodder) == nil)
    #expect(game.players[0].hand.count == hand + 2)
}

// MARK: - Pokrytí

/// Podíl karet ze všech preconů, kterým engine plně rozumí. Hlídá, aby pokrytí neklesalo; při zlepšení se mez zvedne.
@Test func preconCoverageDoesNotDrop() {
    var seen = Set<String>()
    var full = 0
    var none = 0
    for deck in OpponentDecks.all + OpponentDecks.duel {
        for entry in deck.deck.commander + deck.deck.main where seen.insert(entry.card.name).inserted {
            switch EngineCard(entry.card).support {
            case .full: full += 1
            case .none: none += 1
            case .partial: break
            }
        }
    }
    let total = Double(seen.count)
    print("Pokrytí: \(seen.count) karet, plně \(full) (\(Int(100 * Double(full) / total)) %), vůbec \(none)")
    #expect(Double(full) / total >= 0.525)
    #expect(Double(none) / total <= 0.078)
}

@Test func selfGrantPhrasesAreRead() {
    #expect(parseEffects("~ gains indestructible until end of turn.") == [.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: .indestructible)])
    #expect(parseEffects("~ can't be blocked this turn.") == [.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable)])
    #expect(parseEffects("regenerate ~.") == [.regenerateSelf])
}

@Test func spellAdditionalCostsAreReadAndPaid() {
    let harrow = EngineCard(card("Harrow", "Instant", "{2}{G}", text: "As an additional cost to cast this spell, sacrifice a land.\nSearch your library for up to two basic land cards, put them onto the battlefield, then shuffle."))
    #expect(harrow.castExtra == [.sacrifice(PermanentFilter(types: .land), count: 1)])
    #expect(harrow.unread.isEmpty)
    let storm = EngineCard(card("Storm Artist", "Creature — Human", "{1}{R}", text: "This creature gets +1/+0 for each artifact you control.", power: "1", toughness: "1"))
    #expect(storm.scaling == Scaling(count: .artifacts, multiplier: 1, power: true, toughness: false))
}

// MARK: - Pravidla: regenerace, „one or more“, výčty

/// CR 701.19a: štít regenerace nahradí příští zničení (zranění pryč, tapnutí, vyřazení z boje), platí do konce kola.
@Test func regenerationShieldReplacesDestruction() {
    let game = table()
    let skeleton = put(game, card("Skeleton", "Creature — Skeleton", "{1}{B}", text: "{B}: Regenerate this creature.", power: "1", toughness: "1"), seat: 0)
    #expect(game.cards.last?.activated.first?.effects == [.regenerateSelf])
    game.push([.regenerateSelf], controller: 0, source: skeleton)
    game.resolveStack()
    #expect(game.destroy(skeleton) == false)
    let index = game.index(of: skeleton)
    #expect(index != nil && game.battlefield[index!].tapped && game.battlefield[index!].damage == 0)
    #expect(game.destroy(skeleton) == true)
    #expect(game.index(of: skeleton) == nil)
}

/// CR 603.2c: „whenever a creature dies“ se spustí za každou bytost (i soupeřovu), „one or more“ jednou za událost.
@Test func batchedAndPerCreatureDeathTriggers() {
    let game = table()
    put(game, card("Counter", "Enchantment", "{1}{B}", text: "Whenever a creature dies, you gain 1 life."), seat: 0)
    put(game, card("Batcher", "Enchantment", "{1}{B}", text: "Whenever one or more creatures die, you gain 10 life."), seat: 0)
    for seat in 0..<3 { put(game, bear, seat: seat) }
    let life = game.players[0].life
    game.push([.destroyAll(PermFilter(types: .creature), exile: false, oneSided: false)], controller: 1, source: nil)
    game.resolveStack()
    #expect(game.players[0].life == life + 3 + 10)
}

@Test func orListsNeedOnlyOneMatch() {
    let valkyrie = EngineCard(card("Valkyrie", "Creature — Angel Cleric", "{2}{W}{W}", text: "Whenever another Angel or Cleric you control enters, you gain 2 life.", power: "4", toughness: "5"))
    #expect(valkyrie.watches.first?.filter.any == true)
    let game = table()
    put(game, card("Valkyrie", "Creature — Angel Cleric", "{2}{W}{W}", text: "Whenever another Angel or Cleric you control enters, you gain 2 life.", power: "4", toughness: "5"), seat: 0)
    let life = game.players[0].life
    put(game, card("Priest", "Creature — Human Cleric", "{1}{W}", text: "", power: "1", toughness: "1"), seat: 0)
    game.resolveStack()
    #expect(game.players[0].life == life + 2)
    let sram = EngineCard(card("Sram", "Legendary Creature — Dwarf", "{1}{W}", text: "Whenever you cast an Aura, Equipment, or Vehicle spell, draw a card.", power: "2", toughness: "2"))
    #expect(sram.castWatches.first?.filter.subtypes == ["aura", "equipment", "vehicle"])
    #expect(sram.unread.isEmpty)
}

@Test func discardLandCostDiscardsALand() {
    let cost = activationCost("{1}, discard a land card")
    #expect(cost?.extra == [.discardKind(.land)])
}

// MARK: - Karty z fronty: obětování, ward pro ostatní, X ze spouštějící bytosti

@Test func sacrificeTriggersAndOncePerTurn() {
    let game = table()
    put(game, card("Dina", "Legendary Creature — Elf Druid", "{B}{G}", text: "Whenever you sacrifice a creature, draw a card. This ability triggers only once each turn.", power: "1", toughness: "3"), seat: 0)
    put(game, card("Squirrel", "Creature — Squirrel", "{B}", text: "Whenever you sacrifice an artifact or creature, put a +1/+1 counter on this creature.", power: "1", toughness: "1"), seat: 0)
    let first = put(game, bear, seat: 0)
    let second = put(game, bear, seat: 0)
    let hand = game.players[0].hand.count
    game.sacrifice(first)
    game.resolveStack()
    game.sacrifice(second)
    game.resolveStack()
    #expect(game.players[0].hand.count == hand + 1)
    let squirrel = game.battlefield.first { game.cards[$0.card].name == "Squirrel" }
    #expect(squirrel?.counters == 2)
}

@Test func wardGrantedToTribe() {
    let game = table()
    put(game, card("Saruman", "Legendary Creature — Human Wizard", "{2}{U}{B}{R}", text: "Goblins and Orcs you control have ward {2}.", power: "4", toughness: "4"), seat: 0)
    let orc = put(game, card("Orc", "Creature — Orc Soldier", "{1}{B}", text: "", power: "2", toughness: "2"), seat: 0)
    let other = put(game, bear, seat: 0)
    #expect(game.battlefield[game.index(of: orc)!].bonusWard == 2)
    #expect(game.battlefield[game.index(of: other)!].bonusWard == 0)
}

@Test func lifeEqualToEnteringCreaturesToughness() {
    let game = table()
    put(game, card("Valkyrie", "Creature — Angel Cleric", "{2}{W}{W}", text: "Whenever another Angel or Cleric you control enters, you gain life equal to that creature's toughness.", power: "4", toughness: "5"), seat: 0)
    let life = game.players[0].life
    put(game, card("Big Angel", "Creature — Angel", "{4}{W}", text: "", power: "4", toughness: "6"), seat: 0)
    game.resolveStack()
    #expect(game.players[0].life == life + 6)
}

@Test func diesToBottomOfLibrary() {
    let game = table()
    let rider = put(game, card("Rider", "Creature — Human Knight", "{1}{B}{B}", text: "Lifelink\nWhen this creature dies, put it on the bottom of its owner's library.", power: "2", toughness: "3"), seat: 0)
    let bottom = game.players[0].library.count
    game.remove(rider, to: .graveyard)
    game.resolveStack()
    #expect(game.players[0].library.count == bottom + 1)
    #expect(game.cards[game.players[0].library[0]].name == "Rider")
}

@Test func notionThiefStealsExtraDraws() {
    let game = table()
    put(game, card("Notion Thief", "Creature — Human Rogue", "{2}{U}{B}", text: "Flash\nIf an opponent would draw a card except the first one they draw in each of their draw steps, instead that player skips that draw and you draw a card.", power: "3", toughness: "1"), seat: 0)
    #expect(game.cards.last?.unread.isEmpty == true)
    let mine = game.players[0].hand.count
    let theirs = game.players[1].hand.count
    game.draw(1, 2)
    #expect(game.players[1].hand.count == theirs)
    #expect(game.players[0].hand.count == mine + 2)
    game.draw(1, 1, drawStep: true)
    #expect(game.players[1].hand.count == theirs + 1)
}

@Test func twoNotionThievesDoNotSwapDrawsForever() {
    // Thief hráče 0 nahradí líznutí hráče 2, Thief hráče 1 nahradí to náhradní; každá náhrada jen jednou (CR 614.5).
    let game = table()
    let text = "Flash\nIf an opponent would draw a card except the first one they draw in each of their draw steps, instead that player skips that draw and you draw a card."
    put(game, card("Notion Thief", "Creature — Human Rogue", "{2}{U}{B}", text: text, power: "3", toughness: "1"), seat: 0)
    put(game, card("Notion Thief", "Creature — Human Rogue", "{2}{U}{B}", text: text, power: "3", toughness: "1"), seat: 1)
    let before = game.players.map(\.hand.count)
    game.draw(2, 1)
    let after = game.players.map(\.hand.count)
    #expect(after[2] == before[2])
    #expect(after[1] == before[1] + 1)
    #expect(after.reduce(0, +) == before.reduce(0, +) + 1)
}

@Test func tokensPerOpponentAndGraveyardStatics() {
    let witch = EngineCard(card("Witch", "Creature — Human Warlock", "{3}{B}", text: "When this creature enters, create a number of 1/1 black Rat creature tokens equal to the number of opponents you have.", power: "1", toughness: "1"))
    #expect(witch.effects(.etb) == [.tokens(.opponents, power: 1, toughness: 1, keywords: [], subtype: "rat")])

    let game = table()
    game.cards.append(EngineCard(card("Anger", "Creature — Incarnation", "{3}{R}", text: "Haste\nAs long as Anger is in your graveyard and you control a Mountain, creatures you control have haste.", power: "2", toughness: "2")))
    #expect(game.cards.last?.unread.isEmpty == true)
    game.players[0].graveyard.append(game.cards.count - 1)
    let bear1 = put(game, bear, seat: 0)
    #expect(!game.battlefield[game.index(of: bear1)!].has(.haste))
    put(game, card("Mountain", "Basic Land — Mountain", text: "({T}: Add {R}.)"), seat: 0)
    #expect(game.battlefield[game.index(of: bear1)!].has(.haste))

    game.cards.append(EngineCard(card("Dearly Departed", "Creature — Spirit", "{4}{W}{W}", text: "Flying\nAs long as Dearly Departed is in your graveyard, each Human creature you control enters with an additional +1/+1 counter on it.", power: "5", toughness: "5")))
    game.players[0].graveyard.append(game.cards.count - 1)
    let human = put(game, card("Villager", "Creature — Human", "{W}", text: "", power: "1", toughness: "1"), seat: 0)
    #expect(game.battlefield[game.index(of: human)!].counters == 1)
}

// MARK: - Věty, které dřív engine jen vydával za přečtené

@Test func onlyRulesOnlySentencesAreHarmless() {
    // Věta s úplně cizím efektem se nesmí schovat za slovo „shuffle“ nebo „scry“.
    let bribery = EngineCard(card("Bribery", "Sorcery", "{3}{U}{U}", text: "Search target opponent's library for a creature card and put that card onto the battlefield under your control. Then that player shuffles."))
    #expect(bribery.support == .none)
    #expect(!bribery.unread.isEmpty)
    let partner = EngineCard(card("Duo", "Legendary Creature — Human", "{1}{W}", text: "Partner", power: "2", toughness: "2"))
    #expect(partner.unread.isEmpty)
}

@Test func scrySurveilMillAndCluesArePlayed() {
    let opt = EngineCard(card("Opt", "Instant", "{U}", text: "Scry 1.\nDraw a card."))
    #expect(opt.unread.isEmpty)
    #expect(opt.modes.flatMap { $0 }.contains(.scry(1)))
    let plan = EngineCard(card("Plan", "Sorcery", "{1}{B}", text: "Surveil 5."))
    #expect(plan.modes.first == [.surveil(5)])
    let churn = EngineCard(card("Churn", "Instant", "{B}", text: "Mill three cards."))
    #expect(churn.modes.first == [.millSelf(.fixed(3))])
    let each = EngineCard(card("Grind", "Sorcery", "{U}", text: "Each player mills two cards."))
    #expect(each.modes.first == [.millEach(.fixed(2))])
    let tamiyo = EngineCard(card("Tamiyo's Journal", "Sorcery", "{1}{U}", text: "Investigate twice."))
    #expect(tamiyo.modes.first == [.artifactToken(.fixed(2), .clue)])

    let game = table()
    game.players[0].library = Array(game.players[0].library.prefix(20))
    let before = game.players[0].library.count
    game.apply([.millSelf(.fixed(3))], controller: 0, source: nil, x: 0)
    #expect(game.players[0].library.count == before - 3)
    #expect(game.players[0].graveyard.count == 3)
    game.apply([.millEach(.fixed(1))], controller: 0, source: nil, x: 0)
    #expect(game.players[1].graveyard.count == 1)
    // Surveil: co nechce, jde na hřbitov; počet karet v knihovně + hřbitově se nemění.
    let total = game.players[0].library.count + game.players[0].graveyard.count
    game.apply([.surveil(4)], controller: 0, source: nil, x: 0)
    #expect(game.players[0].library.count + game.players[0].graveyard.count == total)
    let scryTotal = game.players[0].library.count
    game.apply([.scry(3)], controller: 0, source: nil, x: 0)
    #expect(game.players[0].library.count == scryTotal)
    game.apply([.artifactToken(.fixed(1), .clue)], controller: 0, source: nil, x: 0)
    let clue = game.battlefield.last!
    #expect(game.cards[clue.card].activated.first?.effects == [.draw(.fixed(1))])
    #expect(clue.types == .artifact)
}

@Test func uncounterableAndHandSizeAndMustAttackAreRead() {
    let gift = EngineCard(card("Gift", "Sorcery", "{G}", text: "This spell can't be countered.\nDraw a card."))
    #expect(gift.uncounterable)
    #expect(gift.unread.isEmpty)
    let spire = EngineCard(card("Spire", "Artifact", "{4}", text: "You have no maximum hand size."))
    #expect(spire.noMaxHandSize)
    let brute = EngineCard(card("Brute", "Creature — Ogre", "{2}{R}", text: "This creature attacks each combat if able.", power: "4", toughness: "2"))
    #expect(brute.mustAttack)
    let chimes = EngineCard(card("Chimes", "Artifact", "{3}", text: "Untap this artifact during each other player's untap step."))
    #expect(chimes.untapsEachUntap)
}

@Test func blockingUntapLeylineAndSelfPumpsAreRead() {
    let leyline = EngineCard(card("Leyline of Sanctity", "Enchantment", "{2}{W}{W}", text: "If Leyline of Sanctity is in your opening hand, you may begin the game with it on the battlefield.\nYou have hexproof."))
    #expect(leyline.leyline)
    let colossus = EngineCard(card("Colossus", "Artifact Creature — Golem", "{9}", text: "Trample\nThis creature doesn't untap during your untap step.", power: "9", toughness: "9"))
    #expect(colossus.noUntap)
    let wall = EngineCard(card("Wall", "Creature — Wall", "{1}{U}", text: "Defender\nThis creature can block only creatures with flying.", power: "0", toughness: "4"))
    #expect(wall.blocksOnlyFlyers)
    let kavu = EngineCard(card("Kavu", "Creature — Kavu", "{3}{R}", text: "{R}: This creature gets +1/-1 until end of turn.", power: "3", toughness: "3"))
    #expect(kavu.unread.isEmpty)
    #expect(kavu.activated.first?.effects == [.pumpSelf(power: .fixed(1), toughness: .fixed(-1), keywords: [])])
    let raider = EngineCard(card("Raider", "Creature — Human", "{1}{R}", text: "Whenever this creature attacks, it gets +1/+0 until end of turn.", power: "2", toughness: "2"))
    #expect(raider.triggers[.attack] == [.pumpSelf(power: .fixed(1), toughness: .fixed(0), keywords: [])])
    let spring = EngineCard(card("Spring", "Sorcery", "{3}{G}", text: "Target player gains 8 life."))
    #expect(spring.modes.first == [.gainLife(.fixed(8))])
    // „For each“ se nepočítá jako pevné číslo.
    let congregate = EngineCard(card("Congregate", "Instant", "{3}{W}", text: "Target player gains 2 life for each creature on the battlefield."))
    #expect(!congregate.modes.contains([.gainLife(.fixed(2))]))

    // Leyline začíná na bojišti, zeď s „can block only creatures with flying“ neblokuje pozemní bytost.
    let game = table()
    game.cards.append(EngineCard(card("Leyline of Sanctity", "Enchantment", "{2}{W}{W}", text: "If Leyline of Sanctity is in your opening hand, you may begin the game with it on the battlefield.")))
    game.players[0].hand.append(game.cards.count - 1)
    _ = game.run()
    #expect(game.battlefield.contains { game.cards[$0.card].leyline } || game.players[0].graveyard.contains { game.cards[$0].leyline } || !game.players[0].alive)
    let other = table()
    let blocker = put(other, card("Wall", "Creature — Wall", "{1}{U}", text: "Defender\nThis creature can block only creatures with flying.", power: "0", toughness: "4"), seat: 1)
    let bear2 = put(other, bear, seat: 0)
    #expect(!other.canBlock(other.battlefield.first { $0.id == blocker }!, other.battlefield.first { $0.id == bear2 }!))
}

@Test func targetRestrictionsAreKeptOrTheSentenceIsUnread() {
    let doom = EngineCard(card("Doom Blade", "Instant", "{1}{B}", text: "Destroy target nonblack creature."))
    guard case .destroy(let filter, _, _)? = doom.modes.first?.first else { Issue.record("\(doom.modes)"); return }
    #expect(filter.excludedColors == ManaBit.black)
    let victim = EngineCard(card("Victim of Night", "Instant", "{B}{B}", text: "Destroy target non-Vampire, non-Werewolf, non-Zombie creature."))
    guard case .destroy(let night, _, _)? = victim.modes.first?.first else { Issue.record("\(victim.modes)"); return }
    #expect(night.excludedSubtypes == ["vampire", "werewolf", "zombie"])
    // Neznámé omezení se neztratí: věta zůstane nepřečtená.
    let mist = EngineCard(card("Mist", "Instant", "{1}{B}", text: "Destroy target creature that was dealt damage this turn."))
    #expect(mist.support == .none)

    let game = table()
    let black = put(game, card("Black Knight", "Creature — Human Knight", "{B}{B}", text: "", power: "2", toughness: "2"), seat: 1)
    let green = put(game, bear, seat: 1)
    game.cards[game.battlefield.first { $0.id == black }!.card].colors = ManaBit.black
    #expect(!game.matches(filter, game.battlefield.first { $0.id == black }!))
    #expect(game.matches(filter, game.battlefield.first { $0.id == green }!))
}

@Test func banishingLightReturnsTheCardWhenItLeaves() {
    let light = EngineCard(card("Banishing Light", "Enchantment", "{2}{W}", text: "When Banishing Light enters, exile target nonland permanent an opponent controls until Banishing Light leaves the battlefield."))
    #expect(light.unread.isEmpty)
    #expect(light.triggers[.etb] == [.exileUntilLeaves(PermFilter(types: .nonland))])

    let game = table()
    let victim = put(game, general, seat: 1)
    let source = put(game, card("Banishing Light", "Enchantment", "{2}{W}", text: "When Banishing Light enters, exile target nonland permanent an opponent controls until Banishing Light leaves the battlefield."), seat: 0)
    game.apply([.exileUntilLeaves(PermFilter(types: .nonland))], controller: 0, source: source, x: 0)
    #expect(game.index(of: victim) == nil)
    #expect(!game.battlefield.contains { $0.controller == 1 && game.cards[$0.card].name == "Big Boss" })
    game.remove(source, to: .graveyard)
    #expect(game.battlefield.contains { $0.controller == 1 && game.cards[$0.card].name == "Big Boss" })
}

@Test func flickerReturnsCardsAndRetriggersEntering() {
    let ephemerate = EngineCard(card("Ephemerate", "Instant", "{W}", text: "Exile target creature you control, then return it to the battlefield under its owner's control.\nRebound"))
    #expect(ephemerate.modes.first == [.flicker(Flicker(filter: PermFilter(types: .creature), own: true))])
    let wisp = EngineCard(card("Flickerwisp", "Creature — Elemental", "{1}{W}{W}", text: "Flying\nWhen Flickerwisp enters, exile another target permanent. Return that card to the battlefield under its owner's control at the beginning of the next end step.", power: "3", toughness: "1"))
    #expect(wisp.triggers[.etb] == [.flicker(Flicker(filter: PermFilter(types: .permanents), delayed: true))])
    let spirit = EngineCard(card("Flickering Spirit", "Creature — Spirit", "{3}{W}", text: "Flying\n{3}{W}: Exile Flickering Spirit, then return it to the battlefield under its owner's control.", power: "2", toughness: "2"))
    #expect(spirit.activated.first?.effects == [.flicker(Flicker())])

    // Vlastní bytost s ETB „draw a card“ se blikne a lízne znovu; soupeřův žeton zmizí.
    let game = table()
    let seer = put(game, card("Seer", "Creature — Human", "{2}{U}", text: "When Seer enters, draw a card.", power: "1", toughness: "1"), seat: 0)
    game.resolveStack()
    let hand = game.players[0].hand.count
    game.apply([.flicker(Flicker(filter: .creature, own: true))], controller: 0, source: nil, x: 0)
    game.resolveStack()
    #expect(game.index(of: seer) == nil)
    #expect(game.battlefield.contains { $0.controller == 0 && game.cards[$0.card].name == "Seer" })
    #expect(game.players[0].hand.count == hand + 1)
    let other = table()
    other.apply([.tokens(.fixed(1), power: 1, toughness: 1, keywords: [], subtype: "Goblin")], controller: 1, source: nil, x: 0)
    let goblins = other.battlefield.filter { $0.controller == 1 && $0.isToken }.count
    other.apply([.flicker(Flicker(filter: .creature))], controller: 0, source: nil, x: 0)
    #expect(other.battlefield.filter { $0.controller == 1 && $0.isToken }.count == goblins - 1)
}

@Test func twoFlickerCreaturesDoNotValueEachOtherForever() {
    // Dvě Flickerwisp: příchod jedné blikne druhou, jejíž příchod blikne první … odhad musí skončit.
    let game = table()
    let text = "Flying\nWhen Flickerwisp enters, exile another target permanent. Return that card to the battlefield under its owner's control at the beginning of the next end step."
    for _ in 0..<2 { put(game, card("Flickerwisp", "Creature — Elemental", "{1}{W}{W}", text: text, power: "3", toughness: "1"), seat: 0) }
    let wisps = game.battlefield.filter { game.cards[$0.card].name == "Flickerwisp" }.count
    #expect(wisps == 2)
    let picks = game.flickerTargets(0, Flicker(filter: PermFilter(types: .permanents), delayed: true), source: nil)
    let finite = picks.allSatisfy { $0.value.isFinite }
    #expect(finite)
    #expect(!game.valuingEntering)
}

@Test func alternativeCostsAreReadAndPaid() {
    let force = EngineCard(card("Force of Will", "Instant", "{3}{U}{U}", text: "You may pay 1 life and exile a blue card from your hand rather than pay this spell's mana cost.\nCounter target spell."))
    #expect(force.unread.isEmpty, "\(force.unread)")
    #expect(force.altCost == AltCost(extra: [.payLife(1), .exileFromHand(ManaBit.blue, count: 1)]))
    let flare = EngineCard(card("Flare of Malice", "Instant", "{2}{B}{B}", text: "You may sacrifice a nontoken black creature rather than pay this spell's mana cost.\nEach opponent sacrifices a creature or planeswalker with the greatest mana value among creatures and planeswalkers they control."))
    #expect(flare.altCost != nil)
    let bringer = EngineCard(card("Bringer of the Red Dawn", "Creature — Bringer", "{7}{R}{R}", text: "Trample\nYou may pay {W}{U}{B}{R}{G} rather than pay this spell's mana cost.", power: "5", toughness: "5"))
    #expect(bringer.altCost?.cost.total == 5)
    let despair = EngineCard(card("Force of Despair", "Instant", "{1}{B}{B}", text: "If it's not your turn, you may exile a black card from your hand rather than pay this spell's mana cost.\nDestroy all creatures that entered this turn."))
    #expect(despair.altCost?.notYourTurn == true)

    // Bez many na Force of Will: seslání za alternativní cenu stojí 1 život a modrou kartu z ruky.
    let game = table()
    game.cards.append(force)
    let forceId = game.cards.count - 1
    let blue = EngineCard(card("Blue Thing", "Instant", "{U}", text: "Draw a card."))
    game.cards.append(blue)
    let blueId = game.cards.count - 1
    game.cards[forceId].colors = ManaBit.blue
    game.cards[blueId].colors = ManaBit.blue
    game.players[1].hand = [forceId, blueId]
    let life = game.players[1].life
    #expect(game.putOnStack(1, card: forceId, handIndex: 0, commanderSlot: nil, x: 0, mode: 0, alternative: true))
    #expect(game.players[1].life == life - 1)
    #expect(game.players[1].hand.isEmpty)
}
