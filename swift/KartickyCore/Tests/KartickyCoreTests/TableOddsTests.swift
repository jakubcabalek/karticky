import Foundation
import Testing
@testable import KartickyCore

// Kurzy stolu: simulace balíčků u stolu, dolaďení podle skutečných her, tipy a kronika.

private let start = "2026-12-23T18:00:00.000Z"

private func record(_ id: Int, winner: Int, odds: GameOdds? = nil, names: [String] = ["Kuba", "Eva", "Tom", "Bara"]) -> MatchRecord {
    MatchRecord(
        id: "m\(id)", playedAt: "2026-11-\(String(format: "%02d", id % 28 + 1))T19:00:00.000Z",
        seats: names.enumerated().map { MatchSeat(name: $1, deck: MatchDeck(name: "D\($1)"), won: $0 == winner) },
        updatedAt: start, odds: odds
    )
}

private let table = ["Kuba", "Eva", "Tom", "Bara"].map { name in
    let seat = MatchSeat(name: name, deck: MatchDeck(name: "D\(name)"))
    return OddsSeat(playerKey: seat.playerKey, deckKey: seat.deck?.key)
}

@Test func percentsAlwaysAddUpToHundred() {
    #expect(wholePercents([0.25, 0.25, 0.25, 0.25]) == [25, 25, 25, 25])
    #expect(wholePercents([1, 1, 1]) == [34, 33, 33])
    #expect(wholePercents([0.991, 0.003, 0.003, 0.003]) == [97, 1, 1, 1])
    #expect(wholePercents([0.346, 0.274, 0.226, 0.154]).reduce(0, +) == 100)
    #expect(wholePercents([]) == [])
}

@Test func engineDifferencesAreSqueezed() {
    let tally = TableTally(wins: [276, 8, 8, 8], games: 300)
    let chances = OddsModel().chances(table: table, tally: tally)
    #expect(abs(chances.reduce(0, +) - 1) < 1e-9)
    #expect(chances[0] > 0.5 && chances[0] < 0.7, "92 % z enginu se neukáže jako 92 %: \(chances)")
    let even = OddsModel().chances(table: table, tally: TableTally(wins: [0, 0, 0, 0], games: 0))
    #expect(even.allSatisfy { abs($0 - 0.25) < 1e-9 })
}

@Test func realResultsMoveTheOdds() {
    let tally = TableTally(wins: [75, 75, 75, 75], games: 300)
    func evaChance(_ matches: [MatchRecord]) -> Double {
        OddsModel(matches: matches, table: table, tally: tally).chances(table: table, tally: tally)[1]
    }
    let one = evaChance([record(1, winner: 1)])
    let ten = evaChance((1...10).map { record($0, winner: 1) })
    #expect(one > 0.25 && one < 0.35, "Jedna hra kurzy jen pootočí: \(one)")
    #expect(ten > one + 0.1 && ten < 0.9, "Deset výher v řadě je znát: \(ten)")
    let balanced = evaChance((0..<20).map { record($0, winner: $0 % 4) })
    #expect(abs(balanced - 0.25) < 0.01)
    var deleted = record(1, winner: 1)
    deleted.deletedAt = start
    #expect(abs(evaChance([deleted]) - 0.25) < 1e-9)
}

@Test func strongDeckIsNotCountedTwice() {
    // Engine čeká, že Kuba vyhraje většinu her, a taky je vyhrává: kurzy se skoro nehnou.
    let tally = TableTally(wins: [180, 40, 40, 40], games: 300)
    let expected = OddsModel().chances(table: table, tally: tally)
    let wins = [0, 1, 0, 2, 0, 3, 0, 1, 2, 0]
    let model = OddsModel(matches: wins.enumerated().map { record($0, winner: $1) }, table: table, tally: tally)
    #expect(model.games == 10)
    #expect(abs(model.chances(table: table, tally: tally)[0] - expected[0]) < 0.08)
}

@Test func scaleLearnsWhenFavouritesKeepWinning() {
    let odds = GameOdds(chances: [0.55, 0.15, 0.15, 0.15], engineWins: [240, 20, 20, 20])
    let tally = TableTally(wins: [240, 20, 20, 20], games: 300)
    // Pokaždé jiní hráči, takže výhry nejde připsat nikomu konkrétnímu.
    func scale(favouriteWins: Bool) -> Double {
        OddsModel(matches: (0..<30).map { index in
            record(index, winner: favouriteWins ? 0 : index % 4, odds: odds, names: (0..<4).map { "h\(index)-\($0)" })
        }, table: table, tally: tally).scale
    }
    #expect(scale(favouriteWins: true) > OddsModel.defaultScale + 0.03)
    #expect(scale(favouriteWins: false) < OddsModel.defaultScale - 0.03)
}

@Test func oddsTravelWithTheGameAndItsRecord() throws {
    var game = LifeGame(players: 3, format: .commander, names: ["Kuba", "Eva", "Tom"], now: start)
    game.odds = GameOdds(chances: [0.5, 0.3, 0.2], engineWins: [200, 60, 40], tips: [0, 2, nil])
    let restored = try JSONDecoder().decode(LifeGame.self, from: JSONEncoder().encode(game))
    #expect(restored.odds == game.odds)

    game.setConceded("p1", true)
    game.setConceded("p2", true)
    let match = try #require(game.matchRecord(endedAt: start, recordedBy: nil))
    #expect(match.odds == game.odds)
    #expect(match.oddsSummary == "Šance vítěze před hrou: 20 %. Správný tip: Eva.")
    #expect(try JSONDecoder().decode(MatchRecord.self, from: JSONEncoder().encode(match)) == match)

    #expect(game.restarted(now: start).odds == nil)
    var other = game
    other.assign("p2", profileId: nil, deck: MatchDeck(name: "Jiný"))
    #expect(other.odds == nil, "Jiný balíček, staré kurzy neplatí")
    var same = game
    same.assign("p2", profileId: nil, deck: nil)
    #expect(same.odds == game.odds)
}

@Test func brokenOddsAreDropped() {
    let game = LifeGame(players: 2, format: .commander, now: start)
    guard case .object(var object) = game.json else { return }
    for odds in [GameOdds(chances: [1], engineWins: [1]), GameOdds(chances: [0.5, 0.5], engineWins: [1, 1], tips: [5, nil])] {
        object["odds"] = odds.json
        let loaded = LifeGame(json: .object(object))
        #expect(loaded != nil && loaded?.odds == nil)
    }
}

@Test func sharedTableShowsOdds() {
    let base = LifeGame(players: 2, format: .commander, now: start)
    var edited = base
    edited.odds = GameOdds(chances: [0.6, 0.4], engineWins: [60, 40])
    var current = base
    current.changeLife("p1", by: -3, at: start)
    let merged = current.merging(edited, from: base)
    #expect(merged.odds == edited.odds)
    #expect(merged.players[0].life == 37)
}

@Test func chronicleFindsUpsetTipstersAndFavourites() {
    let odds = GameOdds(chances: [0.6, 0.2, 0.11, 0.09], engineWins: [180, 60, 33, 27], tips: [0, 3, nil, 3])
    let chronicle = OddsChronicle([
        record(1, winner: 0, odds: odds), record(2, winner: 3, odds: odds), record(3, winner: 2, odds: odds), record(4, winner: 1),
    ])
    #expect(chronicle.upset?.name == "Bara")
    #expect(chronicle.upset?.chance == 0.09)
    #expect(chronicle.record.games == 3)
    #expect(chronicle.record.favouriteWins == 1)
    #expect(abs(chronicle.record.expectedFavouriteWins - 1.8) < 1e-9)
    #expect(chronicle.tipsters.map(\.name) == ["Bara", "Eva", "Kuba"])
    #expect(chronicle.tipsters.map(\.hits) == [1, 1, 1])
    #expect(chronicle.tipsters.allSatisfy { $0.tips == 3 })
    #expect(chronicle.bestTipsters.map(\.name) == ["Bara", "Eva", "Kuba"], "Při shodě patří první místo všem")
    let one = OddsChronicle([record(1, winner: 0, odds: odds)])
    #expect(one.bestTipsters.map(\.name) == ["Kuba"])
    #expect(OddsChronicle([record(3, winner: 2, odds: odds)]).bestTipsters.isEmpty)
}

@Test func simulationDoesNotDependOnBatchSize() throws {
    let duel = OpponentDecks.duel
    let simulator = TableSimulator(decks: [duel[0].deck, duel[9].deck], commander: false, seed: 7)
    let whole = simulator.play(6, adding: TableTally(players: 2))
    let halves = simulator.play(4, adding: simulator.play(2, adding: TableTally(players: 2)))
    #expect(whole == halves)
    #expect(whole.games == 6)
    #expect(whole.wins.reduce(0, +) <= 6 && whole.wins.reduce(0, +) > 0)
}

@Test func sixPlayersFitAtTheEngineTable() {
    // Zranění od velitele se počítá i od pátého a šestého hráče (dřív mimo pole a pád).
    let deck = EngineDeck(OpponentDecks.all[0].deck)
    let game = EngineGame(decks: Array(repeating: deck, count: 6), seed: 1)
    #expect(game.players.allSatisfy { $0.commanderDamage.count == 12 })
}

@Test func friendDeckKeepsCardsForTheEngine() throws {
    let precon = OpponentDecks.all[2].deck
    let packet = SyncPacket(
        from: PlayerProfile(id: "eva", name: "Eva"), decks: [MatchDeck(deck: precon)], matches: [], to: "id:kuba", lists: [DeckList(precon)]
    )
    let received = try JSONDecoder().decode(SyncPacket.self, from: JSONEncoder().encode(packet))
    let friends = receive(received, me: PlayerProfile(id: "kuba", name: "Kuba"), matches: [], friends: [], now: start).friends
    var stripped = friends
    stripped[0].lists?[0].id = "eva-1"
    let deck = try #require(deckCards(for: MatchDeck(id: "eva-1", name: "x"), library: [], friends: stripped))
    #expect(EngineDeck(deck).cardCount == EngineDeck(precon).cardCount)
    #expect(EngineDeck(deck).unsupported.map(\.name) == EngineDeck(precon).unsupported.map(\.name))

    #expect(deckCards(for: MatchDeck(deck: precon), library: [], friends: []) == precon, "Hotový balíček se najde podle id")
    #expect(deckCards(for: MatchDeck(name: "Jen jméno"), library: [precon], friends: friends) == nil)

    // Starší verze aplikace karty neposílá.
    var old = packet
    old.lists = nil
    let json = try #require(String(data: JSONEncoder().encode(old), encoding: .utf8))
    #expect(!json.contains("lists"))
    #expect(try JSONDecoder().decode(SyncPacket.self, from: Data(json.utf8)).lists == nil)
}
