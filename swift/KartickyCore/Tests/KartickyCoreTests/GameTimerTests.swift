import Foundation
import Testing
@testable import KartickyCore

// Časovač hry: limit na tah a na celou hru, pauza, Zpět, uložení a sdílený stůl.

private let t0 = "2026-12-28T18:00:00.000Z"
private func at(_ seconds: Double) -> String { isoString(date(seconds)) }
private func date(_ seconds: Double) -> Date { (parseISODate(t0) ?? .distantPast).addingTimeInterval(seconds) }

private func timed(_ mode: GameTimer.Mode, seconds: Int) -> LifeGame {
    var game = LifeGame(players: 3, format: .commander, names: ["Kuba", "Eva", "Tomáš"], now: t0)
    game.setTimer(mode, seconds: seconds, at: t0)
    game.startTurns(with: "p1", at: t0)
    return game
}

@Test func turnTimerRestartsWithEveryTurn() {
    var game = timed(.turn, seconds: 120)
    #expect(game.timerRemaining(at: date(50)) == 70)
    #expect(game.timerDeadline == date(120))
    game.endTurn(at: at(100))
    #expect(game.timerRemaining(at: date(100)) == 120)
    #expect(game.timerRemaining(at: date(230)) == -10, "přes čas se počítá dál, tah se sám neukončí")
    #expect(game.activePlayer == "p2")
    game.makeActive("p1", at: at(240))
    #expect(game.timerRemaining(at: date(250)) == 110)
}

@Test func gameTimerRunsAcrossTurns() {
    var game = timed(.game, seconds: 600)
    game.endTurn(at: at(100))
    game.endTurn(at: at(200))
    #expect(game.timerRemaining(at: date(250)) == 350)
    game.undo()
    #expect(game.timerRemaining(at: date(250)) == 350)
}

@Test func timerWaitsForTheFirstPlayer() {
    var game = LifeGame(players: 2, format: .commander, now: t0)
    game.setTimer(.turn, seconds: 60, at: t0)
    #expect(game.timerRemaining(at: date(500)) == 60)
    #expect(game.timerDeadline == nil)
    game.makeActive("p2", at: at(500))
    #expect(game.timerRemaining(at: date(510)) == 50)
}

@Test func pauseStopsTheClock() {
    var game = timed(.turn, seconds: 120)
    game.toggleTimerPause(at: at(30))
    #expect(game.timerRemaining(at: date(1000)) == 90)
    #expect(game.timerDeadline == nil)
    game.toggleTimerPause(at: at(1000))
    #expect(game.timerRemaining(at: date(1010)) == 80)
    game.toggleTimerPause(at: at(1010))
    game.endTurn(at: at(1020))
    #expect(game.timerRemaining(at: date(2000)) == 120, "nový tah má celý limit a pořád stojí")
}

@Test func undoGivesBackTheUsedTime() {
    var game = timed(.turn, seconds: 120)
    game.endTurn(at: at(100))
    game.undo()
    #expect(game.activePlayer == "p1")
    #expect(game.timerRemaining(at: date(105)) == 15)
}

@Test func changingTheLimitKeepsTheClock() {
    var game = timed(.turn, seconds: 120)
    game.setTimer(.turn, seconds: 180, at: at(60))
    #expect(game.timerRemaining(at: date(60)) == 120)
    game.setTimer(.game, at: at(60))
    #expect(game.timerRemaining(at: date(60)) == Double(GameTimer.Mode.game.defaultSeconds))
    game.setTimer(nil, at: at(60))
    #expect(game.timerRemaining(at: date(60)) == nil)
    #expect(GameTimer(mode: .turn, seconds: 1).seconds == 30)
}

@Test func timerStopsWithTheWinnerAndSurvivesRestart() {
    var game = timed(.game, seconds: 600)
    game.setConceded("p2", true, at: at(100))
    game.setConceded("p3", true, at: at(200))
    #expect(game.timerRemaining(at: date(900)) == 400)
    #expect(game.timerDeadline == nil)
    let next = game.restarted(now: at(1000))
    #expect(next.timer == GameTimer(mode: .game, seconds: 600))
}

@Test func timerIsSavedAndOldGamesHaveNone() throws {
    var game = timed(.turn, seconds: 120)
    game.endTurn(at: at(40.5))
    game.toggleTimerPause(at: at(50))
    let loaded = try JSONDecoder().decode(LifeGame.self, from: JSONEncoder().encode(game))
    #expect(loaded == game)
    #expect(LifeGame(players: 2, format: .brawl, now: t0).json["timer"] == nil)
}

@Test func timerText() {
    #expect(KartickyCore.timerText(180) == "3:00")
    #expect(KartickyCore.timerText(59.2) == "1:00")
    #expect(KartickyCore.timerText(0) == "0:00")
    #expect(KartickyCore.timerText(-12.7) == "+0:12")
    #expect(KartickyCore.timerText(5400) == "1:30:00")
}

@Test func pauseFromAnotherPhoneDoesNotTouchTheNewTurn() {
    let base = timed(.turn, seconds: 120)
    var host = base
    host.endTurn(at: at(100))
    var guest = base
    guest.toggleTimerPause(at: at(99))
    let merged = host.merging(guest, from: base)
    #expect(merged.activePlayer == "p2")
    #expect(merged.timer?.isPaused == true)
    #expect(merged.timerRemaining(at: date(300)) == 120)
    // Telefon se starší verzí časovač nezná: jeho změna ho nevypne.
    var oldBase = base
    oldBase.timer = nil
    var oldEdit = oldBase
    oldEdit.changeLife("p1", by: -2, at: at(10))
    #expect(base.merging(oldEdit, from: oldBase).timer == base.timer)
}
