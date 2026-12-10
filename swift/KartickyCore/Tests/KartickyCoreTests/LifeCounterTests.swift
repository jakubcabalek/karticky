import Foundation
import Testing
@testable import KartickyCore

// Počítadlo životů: pravidla MTG, která fixture z TypeScriptu nepokrývají (partneři, daň,
// Brawl, monarcha, iniciativa, den a noc, nová pole v uložené hře) a náhoda s pevným generátorem.

private let t0 = "2026-12-09T12:00:00.000Z"

@Test func formatsStartWithOfficialLife() {
    #expect(LifeGame(players: 4, format: .commander, now: t0).startingLife == 40)
    #expect(LifeGame(players: 4, format: .commander, now: t0).commander)
    let brawl = LifeGame(players: 2, format: .brawl, now: t0)
    #expect(brawl.startingLife == 25)
    #expect(LifeGame(players: 4, format: .brawl, now: t0).startingLife == 30, "Brawl ve více hráčích: 30 (903.12)")
    #expect(!brawl.commander, "Brawl nemá pravidlo 21 zranění od velitele")
    #expect(brawl.showsCommanderTax)
    let constructed = LifeGame(players: 2, format: .constructed, now: t0)
    #expect(constructed.startingLife == 20)
    #expect(!constructed.showsCommanderTax)
}

@Test func partnersCountSeparately() throws {
    var game = LifeGame(players: 2, format: .commander, names: ["Kuba", "Eva"], now: t0)
    game.setPartner("p2", true)
    game.changeCommanderDamage("p1", from: commanderSource("p2"), by: 12, at: t0)
    game.changeCommanderDamage("p1", from: commanderSource("p2", partner: true), by: 12, at: t0)
    let kuba = try #require(game.player("p1"))
    #expect(kuba.life == 16)
    #expect(game.defeat(kuba) == nil, "24 od dvou partnerů dohromady neprohrává")
    game.changeCommanderDamage("p1", from: commanderSource("p2", partner: true), by: 9, at: t0)
    #expect(game.defeat(try #require(game.player("p1"))) == "21 commander damage od Eva (partner)")
}

@Test func brawlIgnoresCommanderDamageButNotLife() throws {
    var game = LifeGame(players: 2, format: .brawl, now: t0)
    game.changeCommanderDamage("p1", from: "p2", by: 21, at: t0)
    let player = try #require(game.player("p1"))
    #expect(player.life == 4)
    #expect(game.defeat(player) == nil)
}

@Test func commanderTaxIsTwoPerCast() throws {
    var game = LifeGame(players: 2, format: .commander, now: t0)
    game.changeCounter("p1", .commanderCasts, by: 1, at: t0)
    game.changeCounter("p1", .commanderCasts, by: 1, at: t0)
    game.changeCounter("p1", .partnerCasts, by: 1, at: t0)
    let player = try #require(game.player("p1"))
    #expect(player.commanderTax() == 4)
    #expect(player.commanderTax(partner: true) == 2)
    game.undo()
    #expect(game.player("p1")?.commanderTax(partner: true) == 0)
}

@Test func monarchAndInitiativeHaveOneHolder() {
    var game = LifeGame(players: 3, format: .commander, now: t0)
    game.toggleMonarch("p1")
    game.toggleMonarch("p2")
    #expect(game.monarch == "p2")
    game.toggleMonarch("p2")
    #expect(game.monarch == nil)
    game.toggleInitiative("p3")
    #expect(game.initiative == "p3")
    game.toggleDayNight()
    #expect(game.dayNight == .day)
    game.toggleDayNight()
    #expect(game.dayNight == .night)
    let restarted = game.restarted(now: t0)
    #expect(restarted.initiative == nil && restarted.dayNight == nil && restarted.monarch == nil)
}

@Test func concededPlayerIsOutAndLastStandingWins() throws {
    var game = LifeGame(players: 3, format: .commander, now: t0)
    game.setConceded("p1", true)
    game.changeCounter("p2", .poison, by: 10, at: t0)
    #expect(game.defeat(try #require(game.player("p1"))) == "Vzdal se")
    #expect(game.defeat(try #require(game.player("p2"))) == "10 jedů")
    #expect(game.winner?.id == "p3")
}

@Test func newFieldsSurviveSaveAndLoad() throws {
    var game = LifeGame(players: 2, format: .brawl, now: t0)
    game.setPartner("p1", true)
    game.toggleMonarch("p2")
    game.toggleDayNight()
    game.firstPlayer = "p1"
    game.changeLife("p1", by: -3, at: t0)
    let data = try JSONEncoder().encode(game)
    let loaded = try JSONDecoder().decode(LifeGame.self, from: data)
    #expect(loaded == game)
}

@Test func expoGameLoads() throws {
    let saved = """
    {"version":1,"startingLife":40,"commander":true,"startedAt":"2026-11-13T12:00:00.000Z",
     "history":[{"playerId":"p1","what":"commander","from":"p2","delta":5,"at":"2026-11-13T12:01:00.000Z"}],
     "players":[{"id":"p1","name":"Kuba","color":"gold","life":35,"counters":{"poison":1},"commanderDamage":{"p2":5},"conceded":false},
                {"id":"p2","name":"Eva","color":"green","life":40,"counters":{},"commanderDamage":{},"conceded":false}]}
    """
    let game = try JSONDecoder().decode(LifeGame.self, from: Data(saved.utf8))
    #expect(game.players[0].color == .gold)
    #expect(game.players[0].counter(.poison) == 1)
    #expect(game.players[0].damage(from: "p2") == 5)
    #expect(game.format == nil)
    #expect(game.describe(game.history[0]) == "Kuba +5 commander damage od Eva")
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(LifeGame.self, from: Data(#"{"version":2}"#.utf8)) }
}

@Test func historyIsReadable() {
    var game = LifeGame(players: 2, startingLife: 20, names: ["Kuba", "Eva"], now: t0)
    game.changeLife("p1", by: -3, at: t0)
    game.changeLife("p2", by: 1, at: t0)
    game.changeCounter("p2", .poison, by: 2, at: t0)
    #expect(game.history.map(game.describe) == ["Eva +2 Jed", "Eva +1 život", "Kuba −3 životy"])
    #expect(lifeWord(5) == "životů")
}

@Test func tableToolsUseTheRandomSource() {
    #expect(rollDie(20, random: { 0.999 }) == 20)
    #expect(rollDie(100, random: { 0 }) == 1)
    #expect(flipCoin(random: { 0.7 }) == .tails)
    #expect(rollPlanarDie(random: { 0 }) == .planeswalk)
    #expect(rollPlanarDie(random: { 0.99 }) == .chaos)
    #expect(rollPlanarDie(random: { 0.4 }) == .blank)
    var game = LifeGame(players: 3, startingLife: 30, names: ["A", "B", "C"], now: t0)
    #expect(pickStartingPlayer(game, random: { 0.5 })?.name == "B")
    game.setConceded("p2", true)
    #expect(pickStartingPlayer(game, random: { 0.5 })?.name == "C")
}

@Test func turnsGoClockwiseSkipThePlayersOutAndResetStorm() throws {
    var game = LifeGame(players: 4, format: .commander, now: t0)
    game.startTurns(with: "p3", at: t0)
    game.changeCounter("p3", .storm, by: 4, at: t0)
    game.endTurn(at: "2026-12-09T12:05:00.000Z")
    #expect(game.activePlayer == "p4")
    #expect(game.turn == 2)
    #expect(game.player("p3")?.counter(.storm) == 0)
    game.setConceded("p1", true)
    game.endTurn(at: t0)
    #expect(game.activePlayer == "p2", "kdo vypadl, ten se přeskočí")
    #expect(game.describe(game.history[0]) == "Hráč 4 ukončil tah")
    game.undo()
    #expect(game.activePlayer == "p4")
    #expect(game.turn == 2)
    let restarted = game.restarted(now: t0)
    #expect(restarted.activePlayer == nil && restarted.turn == nil)
}

@Test func commanderSetsArtAndColor() throws {
    var game = LifeGame(players: 2, format: .commander, now: t0)
    game.setCommander(
        "p1", name: "Atraxa", image: "https://cards.scryfall.io/normal/front/d/0/d0d33d52.jpg",
        color: playerColor(forIdentity: ["W", "U", "B", "G"])
    )
    let player = try #require(game.player("p1"))
    #expect(player.color == .gold)
    #expect(player.commanderArtURL?.absoluteString == "https://cards.scryfall.io/art_crop/front/d/0/d0d33d52.jpg")
    #expect(playerColor(forIdentity: ["R"]) == .red)
    #expect(playerColor(forIdentity: []) == nil)
    let loaded = try JSONDecoder().decode(LifeGame.self, from: JSONEncoder().encode(game))
    #expect(loaded == game)
}

@Test func infectCommanderGivesPoisonNotLifeLoss() throws {
    var game = LifeGame(players: 2, format: .commander, now: "2026-12-09T10:00:00.000Z")
    game.setInfect("p2", true)
    game.changeCommanderDamage("p1", from: "p2", by: 4, at: "2026-12-09T10:01:00.000Z")
    var kuba = try #require(game.player("p1"))
    #expect(kuba.life == 40)
    #expect(kuba.counter(.poison) == 4)
    #expect(kuba.damage(from: "p2") == 4)
    #expect(game.describe(game.history[0]).contains("infect"))

    // 10 jedů = prohra, i když commander damage je jen 10.
    game.changeCommanderDamage("p1", from: "p2", by: 6, at: "2026-12-09T10:02:00.000Z")
    kuba = try #require(game.player("p1"))
    #expect(game.defeat(kuba) == "10 jedů")

    // Zpět vrátí jed i commander damage, i když se infect mezitím vypnul.
    game.setInfect("p2", false)
    game.undo()
    kuba = try #require(game.player("p1"))
    #expect(kuba.counter(.poison) == 4)
    #expect(kuba.damage(from: "p2") == 4)
    #expect(kuba.life == 40)

    // Uložení a načtení zachová infect.
    let loaded = try #require(LifeGame(json: try JSONValue.parse(game.json.serialized())))
    #expect(loaded.player("p2")?.infect == false)
    game.setInfect("p2", true)
    #expect(LifeGame(json: try JSONValue.parse(game.json.serialized()))?.player("p2")?.infect == true)
}

@Test func ownCommanderControlledByOpponentCounts() throws {
    var game = LifeGame(players: 2, format: .commander, now: "2026-12-09T10:00:00.000Z")
    // Soupeř ukradl Kubova velitele a útočí s ním na Kubu.
    game.changeCommanderDamage("p1", from: "p1", by: 21, at: "2026-12-09T10:01:00.000Z")
    let kuba = try #require(game.player("p1"))
    #expect(kuba.damage(from: "p1") == 21)
    #expect(kuba.life == 19)
    #expect(game.defeat(kuba) == "21 commander damage od \(kuba.name)")
}

@Test func commanderDamagePagesFollowTheTable() {
    var game = LifeGame(players: 4, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára"], now: t0)
    game.setPartner("p2", true)
    #expect(game.commanderDamageSources(for: "p3").map(\.key) == ["p4", "p1", "p2", "p2:2"],
            "po směru od hráče, partner hned za svým velitelem")
    #expect(game.commanderDamageSources(for: "p1").map(\.key) == ["p2", "p2:2", "p3", "p4"])
    game.changeCommanderDamage("p1", from: "p1", by: 2, at: t0)
    #expect(game.commanderDamageSources(for: "p1").last?.key == "p1", "vlastní velitel jen se zraněním")
    #expect(game.commanderDamageSources(for: "nikdo").isEmpty)
}

@Test func commanderDamageReceivedAndDealt() {
    var game = LifeGame(players: 3, format: .commander, names: ["Kuba", "Eva", "Tomáš"], now: t0)
    game.setPartner("p2", true)
    game.changeCommanderDamage("p1", from: "p3", by: 4, at: t0)
    game.changeCommanderDamage("p1", from: "p2:2", by: 6, at: t0)
    game.changeCommanderDamage("p3", from: "p2:2", by: 3, at: t0)
    game.changeCommanderDamage("p3", from: "p2", by: 5, at: t0)
    let kuba = game.commanderDamageReceived(by: "p1")
    #expect(kuba.map(\.source.key) == ["p2:2", "p3"])
    #expect(kuba.map(\.damage) == [6, 4])
    #expect(game.commanderDamageDealt(by: CommanderDamageSource(playerId: "p2", partner: true)) == 9)
    #expect(game.commanderDamageDealt(by: CommanderDamageSource(playerId: "p2")) == 5)
    // Partner vypnutý po zranění: zranění se pořád ukáže, jen na konci.
    game.setPartner("p2", false)
    #expect(game.commanderDamageReceived(by: "p1").map(\.source.key) == ["p3", "p2:2"])
}
