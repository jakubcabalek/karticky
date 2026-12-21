import Foundation
import Testing
@testable import KartickyCore

// Karty z Modern fronty (`docs/modern-fronta.tsv`), které nejsou v balíčcích soupeřů.
// `Fixtures/ModernScripts/*.json`: Oracle data karet (n, t, m, o, p, h, l jako v `data/modern-oracle.json`)
// a `read` = věty, které engine musí přečíst (gramatikou nebo skriptem z `Resources/CardScripts`).
// Každé vlákno si přidá vlastní soubor.

private let modernFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Fixtures/ModernScripts")

struct ModernFixtureCard {
    var printing: CardPrinting
    var read: [String]
}

func modernFixtureCards() throws -> [String: ModernFixtureCard] {
    var all: [String: ModernFixtureCard] = [:]
    let files = try FileManager.default.contentsOfDirectory(at: modernFolder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "json" }
    for file in files {
        let entries = try JSONDecoder().decode([[String: JSONValue]].self, from: Data(contentsOf: file))
        for entry in entries {
            guard let name = entry["n"]?.stringValue else { continue }
            var json: [String: JSONValue] = ["id": .string(name), "name": .string(name)]
            for (short, long) in [("t", "typeLine"), ("m", "manaCost"), ("o", "oracleText"), ("p", "power"), ("h", "toughness"), ("l", "loyalty")] {
                if let value = entry[short] { json[long] = value }
            }
            let read = entry["read"]?.arrayValue?.compactMap(\.stringValue) ?? []
            all[name] = ModernFixtureCard(printing: CardPrinting(json: json), read: read)
        }
    }
    return all
}

/// Každá věta ze seznamu `read` se přečte; skript, který na kartu z fixture míří, musí mířit na větu, kterou karta má.
@Test func modernFixtureSentencesAreRead() throws {
    let cards = try modernFixtureCards()
    #expect(!cards.isEmpty)
    for (name, fixture) in cards {
        let card = EngineCard(fixture.printing)
        for sentence in fixture.read {
            #expect(!card.unread.contains(sentence), "\(name): „\(sentence)“ se nečte")
        }
        if let scripts = CardScripts.lines[name] {
            let original = EngineCard(fixture.printing, scripts: false)
            for sentence in scripts.keys {
                #expect(original.unread.contains(sentence), "\(name): skriptovaná věta „\(sentence)“ v kartě není (nebo se čte i bez skriptu)")
            }
        }
    }
}

// MARK: - Do konce tahu: oživení, „can't block“, „it gets“, „~ gets +N/-N“

private func modern(_ name: String) throws -> EngineCard {
    let fixture = try #require(try modernFixtureCards()[name], "\(name) není ve fixture")
    return EngineCard(fixture.printing)
}

private func activates(_ card: EngineCard, _ effect: Effect) -> Bool {
    card.activated.contains { $0.effects.contains(effect) }
}

@Test func untilEndOfTurnEffectsAreReadExactly() throws {
    #expect(activates(try modern("Celestial Colonnade"), .animate(power: 4, toughness: 4, keywords: [.flying, .vigilance])))
    #expect(activates(try modern("Creeping Tar Pit"), .animate(power: 3, toughness: 2, keywords: .unblockable)))
    #expect(activates(try modern("Izzet Keyrune"), .animate(power: 2, toughness: 1, keywords: [])))
    #expect(try modern("Goblin Heelcutter").effects(.attack).contains(.cantBlock))
    #expect(try modern("Benalish Veteran").effects(.attack) == [.pumpSelf(power: .fixed(1), toughness: .fixed(1), keywords: [])])
    #expect(activates(try modern("Aetherling"), .pumpSelf(power: .fixed(1), toughness: .fixed(-1), keywords: [])))
    #expect(activates(try modern("Ajani Steadfast"), .pump(power: .fixed(1), toughness: .fixed(1), keywords: [.firstStrike, .vigilance, .lifelink])))
    // Schopnost, kterou engine nezná (ward), nebo „all creature types“: věta zůstane nepřečtená, ne napůl.
    #expect(themeEffects("until end of turn, ~ becomes a 7/7 blue giant creature with ward {3}. it's still a land.") == nil)
    #expect(themeEffects("{1}: ~ becomes a 2/2 creature with all creature types until end of turn. it's still a land.") == nil)
    #expect(themeEffects("whenever ~ attacks, it gets +1/+1 until end of turn for each other attacking goblin.") == nil)
}

private func themeTable() throws -> EngineGame {
    let deck = try #require(OpponentDecks.all.first).deck
    let game = EngineGame(decks: [EngineDeck(deck), EngineDeck(deck)], seed: 1)
    game.battlefield.removeAll()
    game.stack.removeAll()
    for seat in game.players.indices { game.players[seat].hand.removeAll() }
    return game
}

@discardableResult
private func put(_ game: EngineGame, _ card: EngineCard, seat: Int) -> Int {
    game.cards.append(card)
    let id = game.enter(game.cards.count - 1, controller: seat)
    if let index = game.index(of: id) {
        game.battlefield[index].sick = false
        game.battlefield[index].tapped = false
    }
    return id
}

private func basic(_ name: String, _ symbol: String) -> EngineCard {
    EngineCard(CardPrinting(json: [
        "id": .string(name), "name": .string(name), "typeLine": .string("Basic Land — \(name)"),
        "oracleText": .string("({T}: Add {\(symbol)}.)"), "colorIdentity": .array([.string(symbol)]),
    ]))
}

@Test func manlandAnimatesFromOtherLandsAndRevertsAtEndOfTurn() throws {
    let game = try themeTable()
    let colonnade = put(game, try modern("Celestial Colonnade"), seat: 0)
    for _ in 0..<3 { put(game, basic("Plains", "W"), seat: 0) }
    for _ in 0..<2 { put(game, basic("Island", "U"), seat: 0) }
    game.useAbilities(0)
    let land = try #require(game.battlefield.first { $0.id == colonnade })
    #expect(land.isCreature && land.power == 4 && land.has(.flying) && land.has(.vigilance))
    #expect(!land.tapped, "manland se neklepl na vlastní oživení")
    game.endThemeEffects()
    let after = try #require(game.battlefield.first { $0.id == colonnade })
    #expect(!after.isCreature && after.power == 0)
}

@Test func cantBlockStopsTheBestBlocker() throws {
    let game = try themeTable()
    let attacker = put(game, try modern("Benalish Veteran"), seat: 0)
    let wall = put(game, try modern("Aetherling"), seat: 1)
    game.apply([.cantBlock], controller: 0, source: nil, x: 0)
    let blocker = try #require(game.battlefield.first { $0.id == wall })
    let swinging = try #require(game.battlefield.first { $0.id == attacker })
    #expect(!game.canBlock(blocker, swinging))
    game.endThemeEffects()
    #expect(game.canBlock(try #require(game.battlefield.first { $0.id == wall }), swinging))
}

// MARK: - Krádež do konce tahu a fog

@Test func threatenAndFogAreReadExactly() throws {
    #expect(try modern("Act of Treason").modes.contains([.threaten(.creature, power: 0, keywords: .haste, sacrifice: false)]))
    #expect(try modern("Traitorous Blood").modes.contains([.threaten(.creature, power: 0, keywords: [.trample, .haste], sacrifice: false)]))
    #expect(try modern("Traitorous Instinct").modes.contains([.threaten(.creature, power: 2, keywords: .haste, sacrifice: false)]))
    #expect(try modern("Slave of Bolas").modes.contains([.threaten(.creature, power: 0, keywords: .haste, sacrifice: true)]))
    var wrangle = PermFilter.creature
    wrangle.maxPower = 4
    #expect(try modern("Wrangle").modes.contains([.threaten(wrangle, power: 0, keywords: .haste, sacrifice: false)]))
    #expect(try modern("Fog").modes == [[.fog]])
    // „Gain control of target creature“ bez „until end of turn“ a bez obětování je trvalá krádež, ne threaten.
    #expect(themeEffects("gain control of target creature. untap that creature. it gains haste until end of turn.") == nil)
}

private func bear(_ name: String = "Bear", power: Int = 2) -> EngineCard {
    EngineCard(CardPrinting(json: [
        "id": .string(name), "name": .string(name), "typeLine": .string("Creature — Bear"), "manaCost": .string("{1}{G}"),
        "power": .string(String(power)), "toughness": .string(String(power)),
    ]))
}

@Test func threatenBorrowsUntilEndOfTurn() throws {
    let game = try themeTable()
    let giant = put(game, bear("Giant", power: 6), seat: 1)
    if let index = game.index(of: giant) { game.battlefield[index].tapped = true }
    game.apply([.threaten(.creature, power: 2, keywords: .haste, sacrifice: false)], controller: 0, source: nil, x: 0)
    let stolen = try #require(game.battlefield.first { $0.id == giant })
    #expect(stolen.controller == 0 && !stolen.tapped && stolen.has(.haste) && stolen.power == 8)
    game.endThemeEffects()
    #expect(game.battlefield.first { $0.id == giant }?.controller == 1)

    let other = try themeTable()
    let victim = put(other, bear("Victim", power: 5), seat: 1)
    other.apply([.threaten(.creature, power: 0, keywords: .haste, sacrifice: true)], controller: 0, source: nil, x: 0)
    other.endThemeEffects()
    #expect(!other.battlefield.contains { $0.id == victim })
    #expect(other.players[1].graveyard.contains { other.cards[$0].name == "Victim" })
}

@Test func defenderCastsFogAgainstABigAttack() throws {
    let game = try themeTable()
    let fog = try modern("Fog")
    game.cards.append(fog)
    game.players[1].hand.append(game.cards.count - 1)
    put(game, basic("Forest", "G"), seat: 1)
    let attacker = put(game, bear("Giant", power: 7), seat: 0)
    game.players[1].life = 7
    if let index = game.index(of: attacker) { game.battlefield[index].attacking = 1 }
    game.castFogs(attacker: 0)
    #expect(game.fogged)
    #expect(game.players[1].hand.isEmpty)
    #expect(game.players[1].graveyard.contains { game.cards[$0].name == "Fog" })
}

// MARK: - Aury a výbava: „tap enchanted creature“, „attach it to target …“, kopie sebe sama

@Test func attachTapAndSelfCopyAreReadExactly() throws {
    #expect(try modern("Charmed Sleep").effects(.etb) == [.tapHost])
    #expect(try modern("Embercleave").effects(.etb) == [.attachSelf(subtype: nil, legendary: false, keywords: [])])
    #expect(try modern("Coral Sword").effects(.etb) == [.attachSelf(subtype: nil, legendary: false, keywords: .firstStrike)])
    #expect(try modern("Pirate's Cutlass").effects(.etb) == [.attachSelf(subtype: "pirate", legendary: false, keywords: [])])
    #expect(try modern("Mithril Coat").effects(.etb) == [.attachSelf(subtype: nil, legendary: true, keywords: [])])
    #expect(activates(try modern("Myr Propagator"), .copySelf))
    #expect(try modern("Spawnwrithe").effects(.combatDamage) == [.copySelf])
    // Schopnost, kterou engine nezná (flanking): věta zůstane nepřečtená.
    #expect(themeEffects("when ~ enters, attach it to target creature you control. that creature gains flanking until end of turn.") == nil)
}

@Test func equipmentAttachesAuraTapsAndCopiesEnter() throws {
    let game = try themeTable()
    let pirate = put(game, EngineCard(CardPrinting(json: [
        "id": .string("Pirate"), "name": .string("Pirate"), "typeLine": .string("Creature — Human Pirate"), "manaCost": .string("{1}{R}"),
        "power": .string("1"), "toughness": .string("1"),
    ])), seat: 0)
    put(game, bear("Giant", power: 6), seat: 0)
    let cutlass = put(game, try modern("Pirate's Cutlass"), seat: 0)
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == cutlass }?.attachedTo == pirate, "Cutlass jde na piráta, ne na silnější bytost")
    #expect(game.battlefield.first { $0.id == pirate }?.power == 3)

    let enemy = put(game, bear("Enemy", power: 4), seat: 1)
    game.cards.append(try modern("Charmed Sleep"))
    let sleep = game.enter(game.cards.count - 1, controller: 0, attachTo: enemy)
    game.resolveStack()
    #expect(game.battlefield.first { $0.id == enemy }?.tapped == true)
    #expect(game.battlefield.contains { $0.id == sleep })

    let propagator = put(game, try modern("Myr Propagator"), seat: 0)
    game.apply([.copySelf], controller: 0, source: propagator, x: 0)
    #expect(game.battlefield.filter { $0.isToken && game.cards[$0.card].name == "Myr Propagator" }.count == 1)
}

// MARK: - Vršek knihovny

@Test func lookAtTheTopIsReadExactly() throws {
    #expect(try modern("Elvish Rejuvenator").effects(.etb) == [.digOnto(DigOnto(count: 5, types: .land, maxValue: nil, minPower: nil, tapped: true))])
    #expect(activates(try modern("Mayael the Anima"), .digOnto(DigOnto(count: 5, types: .creature, maxValue: nil, minPower: 5, tapped: false))))
    #expect(try modern("Into the Wilds").effects(.upkeep) == [.digOnto(DigOnto(count: 1, types: .land, maxValue: nil, minPower: nil, tapped: false))])
    // Jen pohled nebo přerovnání vršku: přečte se bez efektu.
    let seer = try modern("Crystal Seer")
    #expect(seer.unread.isEmpty && seer.effects(.etb).isEmpty)
}

@Test func digOntoPutsTheBestFittingCardAndBottomsTheRest() throws {
    let game = try themeTable()
    let forest = basic("Forest", "G")
    game.cards.append(forest)
    let land = game.cards.count - 1
    game.cards.append(bear("Small"))
    let small = game.cards.count - 1
    let before = game.players[0].library.count
    // Vršek knihovny je konec pole: bear, forest, bear.
    game.players[0].library += [small, land, small]
    game.apply([.digOnto(DigOnto(count: 3, types: .land, maxValue: nil, minPower: nil, tapped: true))], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.contains { $0.card == land && $0.tapped })
    #expect(game.players[0].library.count == before + 2)
    #expect(Array(game.players[0].library.prefix(2)) == [small, small])
}

// MARK: - Životy, mana jako efekt, „tap or untap“

@Test func lifeManaAndTapEffectsAreReadExactly() throws {
    #expect(try modern("Akki Rockspeaker").effects(.etb) == [.addColoredMana([ManaBit.red])])
    #expect(try modern("Crumbling Vestige").effects(.etb) == [.addMana(.fixed(1))])
    #expect(try modern("Caustic Hound").effects(.dies) == [.loseLifeOpponents(.fixed(4)), .loseLifeSelf(4)])
    #expect(try modern("Pestermite").effects(.etb) == [.tapDown(1, stun: false)])
    #expect(try modern("Ajani's Mantra").effects(.upkeep) == [.gainLife(.fixed(1))])
    #expect(activates(try modern("Orzhov Guildmage"), .loseLifeSelf(1)))
    // Mana jiného druhu nebo „tap or untap all“: věta zůstane nepřečtená.
    #expect(themeEffects("add {e}{e}.") == nil)
    #expect(themeEffects("tap or untap all creatures.") == nil)
}

@Test func ritualAddsFloatingManaAndEachPlayerLoses() throws {
    let game = try themeTable()
    game.apply(try #require(try modern("Desperate Ritual").modes.first), controller: 0, source: nil, x: 0)
    #expect(game.players[0].floating.count == 3)
    let life = game.players.map(\.life)
    game.apply(try modern("Caustic Hound").effects(.dies), controller: 0, source: nil, x: 0)
    #expect(game.players.map(\.life) == life.map { $0 - 4 })
}

// MARK: - Do tvého dalšího tahu

@Test func untilYourNextTurnIsReadExactly() throws {
    #expect(activates(try modern("Liliana, the Last Hope"), .holdUntilNextTurn(Hold(power: 2, toughness: 1, pacify: false, all: false))))
    #expect(activates(try modern("Jace, the Perfected Mind"), .holdUntilNextTurn(Hold(power: 3, toughness: 0, pacify: false, all: false))))
    #expect(try modern("Spara's Adjudicators").effects(.etb) == [.holdUntilNextTurn(Hold(power: 0, toughness: 0, pacify: true, all: false))])
    #expect(try modern("Mouth of the Storm").effects(.etb) == [.holdUntilNextTurn(Hold(power: 3, toughness: 0, pacify: false, all: true))])
    // „Until your next turn“ dvakrát nebo vůbec: věta sem nepatří.
    #expect(themeEffects("until your next turn, target creature gets -2/-0 until your next turn.") == nil)
    #expect(themeEffects("target creature gets -2/-0.") == nil)
}

@Test func untilYourNextTurnLastsThroughTheOpponentsTurn() throws {
    let game = try themeTable()
    let small = put(game, bear("Small", power: 1), seat: 1)
    let big = put(game, bear("Big", power: 5), seat: 1)
    // -2/-1 zabije bytost s odolností 1.
    game.apply([.holdUntilNextTurn(Hold(power: 2, toughness: 1, pacify: false, all: false))], controller: 0, source: nil, x: 0)
    game.checkState()
    #expect(!game.battlefield.contains { $0.id == small })
    // „Can't attack or block“ na nejsilnější bytost, drží přes soupeřův tah a končí na začátku mého.
    game.apply([.holdUntilNextTurn(Hold(power: 0, toughness: 0, pacify: true, all: false))], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == big }?.pacified == true)
    game.takeTurn(1)
    #expect(game.battlefield.first { $0.id == big }?.pacified == true)
    game.takeTurn(0)
    #expect(game.battlefield.first { $0.id == big }?.pacified == false)
}

// MARK: - Odklepnutí a péče o hřbitov

@Test func untapAndGraveyardHateAreReadExactly() throws {
    #expect(try modern("Nettle Sentinel").effects(.cast) == [.untapSelf])
    #expect(activates(try modern("Voyaging Satyr"), .untapTarget(.land, another: false)))
    #expect(activates(try modern("Samut, Voice of Dissent"), .untapTarget(.creature, another: true)))
    #expect(try modern("Arashin Sunshield").effects(.etb) == [.graveyardHate(2, bottom: false)])
    #expect(activates(try modern("Chrome Companion"), .graveyardHate(1, bottom: true)))
    // Víc karet z libovolných hřbitovů by šlo z různých hřbitovů: věta sem nepatří.
    #expect(themeEffects("exile up to two target cards from a graveyard.") == nil)
    #expect(themeEffects("untap target permanent not named ~.") == nil)
}

@Test func untapAndGraveyardHateResolve() throws {
    let game = try themeTable()
    let mine = put(game, bear("Mine", power: 3), seat: 0)
    if let index = game.index(of: mine) { game.battlefield[index].tapped = true }
    game.apply([.untapTarget(.creature, another: false)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == mine }?.tapped == false)

    game.cards.append(bear("Dead", power: 5))
    let dead = game.cards.count - 1
    game.cards.append(basic("Forest", "G"))
    let land = game.cards.count - 1
    game.players[1].graveyard = [dead, land]
    game.apply([.graveyardHate(1, bottom: true)], controller: 0, source: nil, x: 0)
    #expect(game.players[1].graveyard == [land])
    #expect(game.players[1].library.first == dead)
}

// MARK: - Klíčové akce: explore, connive, bolster, support, karoo

@Test func keywordActionsAreReadExactly() throws {
    #expect(try modern("Jadelight Ranger").effects(.etb) == [.explore(onTarget: false), .explore(onTarget: false)])
    #expect(try modern("Kang, Temporal Tyrant").effects(.attack) == [.connive(.fixed(1), onTarget: false)])
    #expect(try modern("Abzan Skycaptain").effects(.dies) == [.bolster(2)])
    #expect(try modern("Gladehart Cavalry").effects(.etb).contains(.support(6)))
    #expect(try modern("Azorius Chancery").effects(.etb) == [.returnLand])
    // „It“ u spouštěče jiné bytosti není karta sama: věta zůstane nepřečtená.
    #expect(themeEffects("whenever a creature you control enters, it explores.") == nil)
    #expect(themeEffects("when ~ enters, it explores.") == [.explore(onTarget: false)])
}

@Test func keywordActionsResolve() throws {
    let game = try themeTable()
    let scout = put(game, bear("Scout", power: 1), seat: 0)
    let big = put(game, bear("Big", power: 4), seat: 0)
    game.cards.append(basic("Forest", "G"))
    let land = game.cards.count - 1
    game.players[0].library.append(land)
    let hand = game.players[0].hand.count
    game.apply([.explore(onTarget: false)], controller: 0, source: scout, x: 0)
    #expect(game.players[0].hand.count == hand + 1 && game.players[0].hand.last == land)

    game.apply([.bolster(2)], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.first { $0.id == scout }?.counters == 2)
    game.apply([.support(1)], controller: 0, source: scout, x: 0)
    #expect(game.battlefield.first { $0.id == big }?.counters == 1)

    let forest = put(game, basic("Forest", "G"), seat: 0)
    if let index = game.index(of: forest) { game.battlefield[index].tapped = true }
    let karoo = put(game, try modern("Azorius Chancery"), seat: 0)
    game.resolveStack()
    #expect(!game.battlefield.contains { $0.id == forest })
    #expect(game.battlefield.contains { $0.id == karoo })
}

// MARK: - Aktivované modální schopnosti

@Test func modalActivatedAbilitiesSplitIntoModes() throws {
    // Umezawa's Jitte: „-1/-1“ a „gain 2 life“; „equipped creature gets +2/+2“ engine nečte, takže ho pilot nevolí.
    let jitte = try modern("Umezawa's Jitte")
    #expect(jitte.activated.map(\.effects) == [[.weaken(.fixed(1))], [.gainLife(.fixed(2))]])
    #expect(jitte.activated.allSatisfy { $0.extra == [.removeNamed("charge", 1)] })
    let bow = try modern("Bow of Nylea")
    #expect(bow.activated.count == 3 && bow.activated.allSatisfy { $0.tap && $0.cost == EngineCost("{1}{g}") })
    // Obětování sebe sama v ceně platí pro každý režim.
    #expect(try modern("Goblin Cratermaker").activated.allSatisfy(\.sacrifice))
}

// MARK: - Vlkodlaci

@Test func werewolvesFlipByLastTurnsSpells() throws {
    #expect(try modern("Afflicted Deserter // Werewolf Ransacker").effects(.eachUpkeep) == [.dayNight(toNight: true)])
    let wolf = EngineCard(CardPrinting(json: [
        "id": .string("Wolf"), "name": .string("Village Wolf"), "typeLine": .string("Creature — Human Werewolf"),
        "manaCost": .string("{1}{G}"), "power": .string("2"), "toughness": .string("2"),
        "oracleText": .string("At the beginning of each upkeep, if no spells were cast last turn, transform Village Wolf.\n//\nAt the beginning of each upkeep, if a player cast two or more spells last turn, transform Night Wolf."),
        "back": .object(["name": .string("Night Wolf"), "typeLine": .string("Creature — Werewolf"), "power": .string("4"), "toughness": .string("4")]),
    ]))
    #expect(wolf.unread.isEmpty)
    let game = try themeTable()
    let id = put(game, wolf, seat: 0)
    game.players[1].castLastTurn = 1
    game.apply([.dayNight(toNight: true)], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.power == 2, "po tahu s kouzlem zůstává den")
    game.players[1].castLastTurn = 0
    game.apply([.dayNight(toNight: true)], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.power == 4)
    game.players[1].castLastTurn = 2
    game.apply([.dayNight(toNight: false)], controller: 0, source: id, x: 0)
    #expect(game.battlefield.first { $0.id == id }?.power == 2)
}

// MARK: - Mana za obětování

@Test func sacrificeForManaPaysOnceAndSacrifices() throws {
    let golem = try modern("Composite Golem")
    #expect(golem.sacrificeForMana && golem.mana.count == 5)
    let game = try themeTable()
    let id = put(game, try modern("Catalyst Elemental"), seat: 0)
    #expect(game.canPay(0, EngineCost("{r}{r}")))
    #expect(game.pay(0, EngineCost("{r}{r}")))
    #expect(!game.battlefield.contains { $0.id == id })
    #expect(game.players[0].graveyard.contains { game.cards[$0].name == "Catalyst Elemental" })
}

// MARK: - Návrat ze hřbitova jen s ověřitelným omezením

@Test func graveyardReturnRespectsManaValueAndRejectsUnknownFilters() throws {
    let unearth = sorcery("Return target creature card with mana value 3 or less from your graveyard to the battlefield.")
    #expect(unearth.modes == [[.raise(.creature, toBattlefield: true, anyGraveyard: false, filter: PermanentFilter(maxValue: 3))]])
    #expect(sorcery("Return target legendary creature card from your graveyard to the battlefield.").modes
        == [[.raise(.creature, toBattlefield: true, anyGraveyard: false, filter: PermanentFilter(legendary: true))]])
    #expect(sorcery("Return target creature card with power 2 or less from your graveyard to the battlefield.").modes
        == [[.raise(.creature, toBattlefield: true, anyGraveyard: false, filter: PermanentFilter(maxPower: 2))]])
    #expect(sorcery("Return target noncreature, nonland permanent card from your graveyard to your hand.").modes
        == [[.raise(.permanents, toBattlefield: false, anyGraveyard: false, filter: PermanentFilter(excludedTypes: [.creature, .land]))]])
    #expect(sorcery("Return target black creature card from your graveyard to your hand.").modes
        == [[.raise(.creature, toBattlefield: false, anyGraveyard: false, filter: PermanentFilter(colors: ManaBit.black))]])
    // „X or Y“ s výjimkou jen u části nebo „with x“: výběr by je neověřil, věta se nečte.
    #expect(sorcery("Return target artifact or non-aura enchantment card from your graveyard to your hand.").modes.isEmpty)
    #expect(sorcery("Return target creature card with mana value X or less from your graveyard to the battlefield.").modes.isEmpty)
    #expect(sorcery("Return target creature card from your graveyard to the battlefield tapped.").modes.isEmpty)

    let game = try themeTable()
    game.cards.append(EngineCard(CardPrinting(json: [
        "id": .string("Huge"), "name": .string("Huge"), "typeLine": .string("Creature — Giant"), "manaCost": .string("{5}{G}"),
        "power": .string("6"), "toughness": .string("6"),
    ])))
    let huge = game.cards.count - 1
    game.cards.append(bear("Small", power: 2))
    let small = game.cards.count - 1
    game.players[0].graveyard = [huge, small]
    game.apply([.raise(.creature, toBattlefield: true, anyGraveyard: false, filter: PermanentFilter(maxValue: 3))], controller: 0, source: nil, x: 0)
    #expect(game.battlefield.contains { $0.card == small })
    #expect(game.players[0].graveyard == [huge])

    // Podtyp: jen goblin, i když je ve hřbitově silnější bytost.
    game.cards.append(EngineCard(CardPrinting(json: [
        "id": .string("Gob"), "name": .string("Gob"), "typeLine": .string("Creature — Goblin"), "manaCost": .string("{R}"),
        "power": .string("1"), "toughness": .string("1"),
    ])))
    let goblin = game.cards.count - 1
    game.players[0].graveyard = [huge, goblin]
    game.apply([.raise([], toBattlefield: false, anyGraveyard: false, filter: PermanentFilter(subtypes: ["goblin"]))], controller: 0, source: nil, x: 0)
    #expect(game.players[0].hand.last == goblin)
}

private func sorcery(_ text: String) -> EngineCard {
    EngineCard(CardPrinting(json: [
        "id": .string("Test Sorcery"), "name": .string("Test Sorcery"), "typeLine": .string("Sorcery"), "manaCost": .string("{B}"),
        "oracleText": .string(text),
    ]))
}
