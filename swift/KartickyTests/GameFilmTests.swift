import AVFoundation
import KartickyCore
import os
import XCTest
@testable import Karticky

/// Film hry v aplikaci: ukládání průběhu her a výroba videa.
@MainActor
final class GameFilmTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func model(clock: @escaping @Sendable () -> Date = Date.init) -> GameModel {
        GameModel(store: FileGameStore(directory: directory), logs: FileGameLogStore(directory: directory), clock: clock)
    }

    func testWholeGameSurvivesRestart() async throws {
        // Každá změna má vlastní čas jako u stolu; ve smyčce by jich víc padlo do jedné milisekundy a splynuly by.
        let ticks = OSAllocatedUnfairLock(initialState: 0.0)
        let first = model {
            Date(timeIntervalSince1970: 1_796_850_000 + ticks.withLock { $0 += 1; return $0 })
        }
        await first.load()
        for step in 0..<150 { first.changeLife("p1", by: step.isMultiple(of: 2) ? 1 : -1) }
        await first.saveNow()

        let second = model()
        await second.load()
        XCTAssertEqual(second.log.changes.count, 150)
        XCTAssertEqual(second.game, first.game)
    }

    func testFinishedGameKeepsItsFilmAfterNewGame() async throws {
        let model = model()
        await model.load()
        for player in ["p1", "p2", "p3"] { model.changeLife(player, by: -40) }
        let id = model.game.matchId
        XCTAssertTrue(model.filmIds.contains(id))
        await model.saveNow()
        try await Task.sleep(for: .milliseconds(5))
        model.restart()

        let log = await model.gameLog(id)
        XCTAssertNotNil(log.flatMap(GameFilm.init))
        let reopened = self.model()
        await reopened.load()
        XCTAssertTrue(reopened.filmIds.contains(id))
        XCTAssertFalse(model.filmIds.contains(model.game.matchId))
    }

    func testOldLogsAreDeleted() async throws {
        let store = FileGameLogStore(directory: directory, limit: 2)
        for day in 1...3 {
            var game = LifeGame(players: 2, format: .commander, now: "2026-12-0\(day)T20:00:00.000Z")
            game.changeLife("p1", by: -40, at: "2026-12-0\(day)T21:00:00.000Z")
            try await store.save(GameLog(game: game))
        }
        let ids = await store.finished()
        XCTAssertEqual(ids, ["game-2026-12-02T20:00:00.000Z", "game-2026-12-03T20:00:00.000Z"])
    }

    func testVideoHasFullLengthAndSize() async throws {
        let film = try XCTUnwrap(GameFilm(.preview))
        var last = 0.0
        let url = try await GameFilmExporter.export(film, winnerCard: nil, framesPerSecond: 4) { last = $0 }
        XCTAssertEqual(last, 1)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, FilmScript(film).duration, accuracy: 0.5)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
    }
}
