import Foundation
import Testing
@testable import KartickyCore

// Film hry: celý průběh, momenty a časování.

private func at(_ seconds: Int) -> String {
    isoString(Date(timeIntervalSince1970: 1_796_850_000 + Double(seconds)))
}

private func newGame() -> LifeGame {
    LifeGame(players: 4, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára"], now: at(0))
}

/// Bára spadne na 4, pak vyhraje; Eva dostane 17 od Bářina velitele.
private func comeback() -> LifeGame {
    var game = newGame()
    game.startTurns(with: "p1", at: at(0))
    game.changeLife("p4", by: -20, at: at(60))
    game.endTurn(at: at(100))
    game.changeLife("p4", by: -16, at: at(160))
    game.changeLife("p1", by: -40, at: at(200))
    game.endTurn(at: at(220))
    game.changeLife("p4", by: 30, at: at(260))
    game.changeCommanderDamage("p2", from: "p4", by: 10, at: at(300))
    game.changeCommanderDamage("p2", from: "p4", by: 7, at: at(301))
    game.setConceded("p3", true, at: at(330))
    game.changeCommanderDamage("p2", from: "p4", by: 4, at: at(400))
    return game
}

@Test func filmFindsComebackHitAndEliminations() throws {
    let film = try #require(GameFilm(GameLog(game: comeback())))
    #expect(film.winner.name == "Bára")
    #expect(film.headline == "Obrat ze 4 životů")
    #expect(film.points.first?.life == [40, 40, 40, 40])
    #expect(film.points.last?.life == [0, 19, 40, 34])
    let hit = try #require(film.moments.first { $0.kind == .hit })
    #expect(hit.playerId == "p1" && hit.amount == 40)
    #expect(film.moments.filter { $0.kind == .out }.map(\.playerId) == ["p1", "p3", "p2"])
    let eva = try #require(film.moments.last)
    #expect(eva.reason == "21 commander damage od Bára")
    #expect(eva.time == 1)
    #expect(film.detail(eva) == "21 commander damage · Bára · tah 3")
    let low = try #require(film.moments.first { $0.kind == .low })
    #expect(film.title(low) == "Bára: zbývají 4 životy")
    #expect(film.turns == 3)
    #expect(film.minutes == 6)
    #expect(film.moments.map(\.time) == film.moments.map(\.time).sorted())
}

@Test func quickTapsAreOneHitWithDealer() throws {
    var game = LifeGame(players: 2, format: .commander, names: ["Kuba", "Eva"], now: at(0))
    for second in 0..<12 { game.changeCommanderDamage("p2", from: "p1", by: 1, at: at(10 + second)) }
    game.changeLife("p2", by: -8, at: at(60))
    game.setConceded("p2", true, at: at(90))
    let film = try #require(GameFilm(GameLog(game: game)))
    let hit = try #require(film.moments.first { $0.kind == .hit })
    #expect(hit.amount == 12 && hit.from == "p1")
    #expect(film.detail(hit) == "Kuba → Eva")
    #expect(film.headline == "Vedení od začátku do konce")
}

@Test func correctedTypoIsNotAnElimination() throws {
    var game = LifeGame(players: 2, format: .constructed, names: ["Kuba", "Eva"], now: at(0))
    game.changeLife("p2", by: -20, at: at(10))
    game.changeLife("p2", by: 20, at: at(20))
    game.changeLife("p2", by: -20, at: at(100))
    let film = try #require(GameFilm(GameLog(game: game)))
    #expect(film.moments.filter { $0.kind == .out }.map(\.time) == [1])
}

@Test func filmNeedsWinnerAndSomethingToShow() {
    #expect(GameFilm(GameLog(game: newGame())) == nil)
    var conceded = LifeGame(players: 2, format: .commander, now: at(0))
    conceded.setConceded("p1", true)
    #expect(GameFilm(GameLog(game: conceded)) == nil, "bez záznamu v historii není co ukázat")
}

@Test func logKeepsWholeGame() throws {
    var log = GameLog(game: newGame())
    func play(_ change: (inout LifeGame) -> Void) {
        var next = log.game
        change(&next)
        log.update(to: next)
    }
    for step in 0..<250 {
        play { $0.changeLife("p\(step % 4 + 1)", by: step.isMultiple(of: 3) ? 1 : -1, at: at(step * 5)) }
        // Překlep vrácený přes Zpět se do průběhu nedostane, ani když je historie plná.
        if step.isMultiple(of: 40) {
            play { $0.changeLife("p1", by: -10, at: at(step * 5 + 1)) }
            play { $0.undo() }
        }
    }
    #expect(log.game.history.count <= LifeGame.historyLength)
    #expect(log.changes.count == 250)
    #expect(log.changes.map(\.at) == (0..<250).map { at($0 * 5) })
    let decoded = try JSONDecoder().decode(GameLog.self, from: JSONEncoder().encode(log))
    #expect(decoded == log)
    play { $0 = $0.restarted(now: at(5000)) }
    #expect(log.changes.isEmpty)
}

@Test func concedeCanBeUndone() {
    var game = newGame()
    game.setConceded("p2", true, at: at(5))
    #expect(game.history.count == 1)
    #expect(game.describe(game.history[0]) == "Eva: vzdal se")
    game.undo()
    #expect(game.player("p2")?.conceded == false)
    #expect(game.history.isEmpty)
}

@Test func scriptStopsAtEveryMomentAndEnds() throws {
    let film = try #require(GameFilm(GameLog(game: comeback())))
    let script = FilmScript(film)
    var stops: [Int] = []
    var last = 0.0
    for step in 0...Int(script.duration * 30) {
        guard case let .race(time, moment, _) = script.scene(at: Double(step) / 30) else { continue }
        #expect(time >= last - 1e-9)
        last = time
        if let moment, stops.last != moment { stops.append(moment) }
    }
    #expect(stops == Array(film.moments.indices))
    #expect(script.duration < 21)
    #expect(script.scene(at: 0) == .intro(progress: 0))
    #expect(script.scene(at: script.duration + 1) == .finale(progress: 1))
}

@Test func settledFilmIsDrawnOnce() throws {
    let script = FilmScript(try #require(GameFilm(GameLog(game: comeback()))))
    let scenes = (0..<Int(script.duration * 30)).map { script.settledScene(at: Double($0) / 30) }
    let drawn = zip(scenes, scenes.dropFirst()).filter { $0 != $1 }.count + 1
    print("FRAMES", drawn, "of", scenes.count)
    #expect(Double(drawn) < Double(scenes.count) * 0.65)
}
