import KartickyCore
import XCTest
@testable import Karticky

/// Kurzy stolu: rozdělaný stůl nemění rozehranou hru, „Začít hru“ založí novou i s kurzy a tipy.
@MainActor
final class TableOddsModelTests: XCTestCase {
    func testStartCreatesGameWithOddsAndTips() {
        let odds = TableOddsModel.preview()
        let game = GameModel.preview()
        let before = game.game
        odds.setTip(2, 1)
        XCTAssertEqual(game.game, before)
        odds.start(in: game)
        XCTAssertEqual(game.game.players.map(\.name), ["Eva", "Tomáš", "Kuba", "Bára"])
        XCTAssertTrue(game.game.history.isEmpty)
        XCTAssertEqual(game.game.startedAt, game.now)
        XCTAssertEqual(game.game.odds?.tips, [0, 3, 1, nil])
        XCTAssertEqual(game.game.odds?.engineWins, [94, 52, 36, 18])
    }

    func testAdoptKeepsDraftUntilTableChanges() {
        let odds = TableOddsModel()
        let game = GameModel.previewFresh()
        odds.adopt(game.game)
        odds.edit { $0.rename("p1", to: "Jana") }
        odds.adopt(game.game)
        XCTAssertEqual(odds.draft.players[0].name, "Jana")
        game.change { $0.assign("p2", profileId: nil, deck: MatchDeck(name: "Draci")) }
        odds.adopt(game.game)
        XCTAssertEqual(odds.draft.players[0].name, "Kuba")
        XCTAssertEqual(odds.draft.players[1].deck?.name, "Draci")
    }

    func testPlayerCountKeepsSeatedPlayers() {
        let odds = TableOddsModel()
        odds.adopt(GameModel.previewFresh().game)
        odds.setPlayers(5)
        XCTAssertEqual(odds.draft.players.map(\.id), ["p1", "p2", "p3", "p4", "p5"])
        XCTAssertEqual(odds.draft.players[3].name, "Bára")
        XCTAssertEqual(odds.chances.count, 5)
        XCTAssertEqual(odds.tips.count, 5)
        odds.setPlayers(2)
        XCTAssertEqual(odds.draft.players.map(\.name), ["Kuba", "Eva"])
    }

    func testSimulationFinishesForUnknownDecks() async {
        let odds = TableOddsModel()
        odds.adopt(LifeGame(players: 2, format: .constructed, now: "2026-12-09T20:00:00.000Z"))
        await odds.run(library: [], friends: [], matches: [])
        XCTAssertTrue(odds.isDone)
        XCTAssertFalse(odds.isRunning)
        XCTAssertEqual(odds.known, [false, false])
        XCTAssertEqual(odds.percents.reduce(0, +), 100)
    }
}
