import Foundation
import Testing
@testable import KartickyCore

// Sdílené počítadlo: slučování změn z víc telefonů a hostitel / host.

private let t0 = "2026-12-12T12:00:00.000Z"
private let t1 = "2026-12-12T12:01:00.000Z"

private func newGame() -> LifeGame {
    LifeGame(players: 4, format: .commander, names: ["Kuba", "Eva", "Tomáš", "Bára"], now: t0)
}

private func edited(_ game: LifeGame, _ change: (inout LifeGame) -> Void) -> LifeGame {
    var copy = game
    change(&copy)
    return copy
}

@Test func simultaneousLifeChangesAddUp() throws {
    let base = newGame()
    let onHost = edited(base) { $0.changeLife("p1", by: -3, at: t1) }
    let onGuest = edited(base) { $0.changeLife("p1", by: -2, at: t1) }
    let merged = onHost.merging(onGuest, from: base)
    #expect(try #require(merged.player("p1")).life == 35, "obě ťuknutí se započítají")
    #expect(merged.history.count == 2)
}

@Test func countersAndCommanderDamageAddUp() throws {
    let base = newGame()
    let onHost = edited(base) {
        $0.changeCounter("p2", .poison, by: 2, at: t1)
        $0.changeCommanderDamage("p3", from: "p1", by: 5, at: t1)
    }
    let onGuest = edited(base) {
        $0.changeCounter("p2", .poison, by: 1, at: t1)
        $0.changeCommanderDamage("p3", from: "p1", by: 4, at: t1)
    }
    let merged = onHost.merging(onGuest, from: base)
    #expect(try #require(merged.player("p2")).counter(.poison) == 3)
    let tomas = try #require(merged.player("p3"))
    #expect(tomas.damage(from: "p1") == 9)
    #expect(tomas.life == 31)
}

@Test func unchangedFieldsKeepCurrentValues() throws {
    let base = newGame()
    let onHost = edited(base) {
        $0.rename("p1", to: "Jakub")
        $0.toggleMonarch("p2")
    }
    let onGuest = edited(base) { $0.changeLife("p4", by: -1, at: t1) }
    let merged = onHost.merging(onGuest, from: base)
    #expect(try #require(merged.player("p1")).name == "Jakub", "host jméno neměnil, nepřepíše ho")
    #expect(merged.monarch == "p2")
    #expect(try #require(merged.player("p4")).life == 39)
}

@Test func changedFieldsOverwrite() throws {
    let base = newGame()
    let current = edited(base) { $0.changeLife("p1", by: -5, at: t1) }
    let onGuest = edited(base) {
        $0.setCommander("p2", name: "Atraxa", image: "https://cards.scryfall.io/normal/a.jpg", color: .green)
        $0.toggleDayNight()
    }
    let merged = current.merging(onGuest, from: base)
    let eva = try #require(merged.player("p2"))
    #expect(eva.commanderName == "Atraxa")
    #expect(eva.color == .green)
    #expect(merged.dayNight == .day)
    #expect(try #require(merged.player("p1")).life == 35)
}

@Test func endTurnTwiceAtOnceIsOneTurn() {
    var base = newGame()
    base.startTurns(with: "p1", at: t0)
    let onHost = edited(base) { $0.endTurn(at: t1) }
    let onGuest = edited(base) { $0.endTurn(at: t1) }
    let merged = onHost.merging(onGuest, from: base)
    #expect(merged.activePlayer == "p2")
    #expect(merged.turn == 2)
}

@Test func undoOnGuestRemovesHistoryEntry() throws {
    let start = newGame()
    let base = edited(start) { $0.changeLife("p1", by: -4, at: t1) }
    let current = edited(base) { $0.changeLife("p2", by: -1, at: t1) }
    let onGuest = edited(base) { $0.undo() }
    let merged = current.merging(onGuest, from: base)
    #expect(try #require(merged.player("p1")).life == 40)
    #expect(try #require(merged.player("p2")).life == 39)
    #expect(merged.history.map(\.playerId) == ["p2"])
}

@Test func newGameOnGuestWins() {
    let base = newGame()
    let current = edited(base) { $0.changeLife("p1", by: -5, at: t1) }
    let onGuest = LifeGame(players: 2, format: .constructed, now: t1)
    #expect(current.merging(onGuest, from: base) == onGuest)
    let restarted = base.restarted(now: t1)
    #expect(current.merging(restarted, from: base) == restarted, "Znovu od začátku má jiný startedAt")
}

@Test func editFromOldGameIsDropped() {
    let old = newGame()
    let current = LifeGame(players: 3, format: .commander, now: t1)
    let onGuest = edited(old) { $0.changeLife("p1", by: -5, at: t1) }
    #expect(current.merging(onGuest, from: old) == current)
}

@Test func poisonDoesNotGoBelowZero() throws {
    let base = edited(newGame()) { $0.changeCounter("p1", .poison, by: 1, at: t0) }
    let current = edited(base) { $0.changeCounter("p1", .poison, by: -1, at: t1) }
    let onGuest = edited(base) { $0.changeCounter("p1", .poison, by: -1, at: t1) }
    #expect(try #require(current.merging(onGuest, from: base).player("p1")).counter(.poison) == 0)
}

@Test func hostAndTwoGuestsAgree() throws {
    var host = TableHost(game: newGame())
    var eva = TableGuest(me: "eva")
    var tomas = TableGuest(me: "tomas")
    let first = host.state
    eva.receive(first)
    tomas.receive(first)

    // Eva i Tomáš ťuknou ve stejnou chvíli, hostitel taky.
    let evaBase = try #require(eva.display)
    let evaChange = eva.change(from: evaBase, to: edited(evaBase) { $0.changeLife("p1", by: -1, at: t1) })
    let evaEdit = try #require(evaChange)
    let tomasBase = try #require(tomas.display)
    let tomasChange = tomas.change(from: tomasBase, to: edited(tomasBase) { $0.changeLife("p1", by: -2, at: t1) })
    let tomasEdit = try #require(tomasChange)
    _ = host.change(to: edited(host.game) { $0.changeLife("p1", by: -3, at: t1) })
    #expect(try #require(eva.display?.player("p1")).life == 39, "Eva vidí svoji změnu hned")

    let afterEva = host.receive(evaEdit, from: "eva")
    tomas.receive(afterEva)
    #expect(try #require(tomas.display?.player("p1")).life == 34, "Tomášova nepotvrzená změna zůstane navrch")
    let afterTomas = host.receive(tomasEdit, from: "tomas")
    eva.receive(afterTomas)
    tomas.receive(afterTomas)
    #expect(eva.pending.isEmpty)
    #expect(tomas.pending.isEmpty)
    #expect(try #require(host.game.player("p1")).life == 34)
    #expect(eva.display == host.game)
    #expect(tomas.display == host.game)
}

@Test func resentEditCountsOnce() throws {
    var host = TableHost(game: newGame())
    var guest = TableGuest(me: "eva")
    guest.receive(host.state)
    let base = try #require(guest.display)
    let change = guest.change(from: base, to: edited(base) { $0.changeLife("p2", by: -5, at: t1) })
    let edit = try #require(change)
    _ = host.receive(edit, from: "eva")
    // Potvrzení se ztratilo s výpadkem spojení; po novém připojení host pošle změnu znovu.
    guest.reconnected()
    for unsent in guest.unsent { _ = host.receive(unsent, from: "eva") }
    guest.receive(host.state)
    #expect(try #require(host.game.player("p2")).life == 35)
    #expect(guest.display == host.game)
}

@Test func lateStateIsIgnored() {
    var host = TableHost(game: newGame())
    var guest = TableGuest(me: "eva")
    let old = host.state
    _ = host.change(to: edited(host.game) { $0.changeLife("p1", by: -1, at: t1) })
    guest.receive(host.state)
    let accepted = guest.receive(old)
    #expect(!accepted)
    #expect(guest.display == host.game)
}

@Test func messagesRoundTrip() throws {
    let game = edited(newGame()) {
        $0.changeLife("p1", by: -3, at: t1)
        $0.toggleMonarch("p2")
    }
    let state = TableMessage.state(TableState(revision: 7, game: game, applied: ["eva": 3]))
    #expect(TableMessage.decode(try state.encoded()) == state)
    let edit = TableMessage.edit(TableEdit(seq: 2, base: newGame(), game: game))
    #expect(TableMessage.decode(try edit.encoded()) == edit)
}

@Test func keepAliveMessagesAreTiny() throws {
    let ping = TableMessage.ping(revision: 1234)
    let data = try ping.encoded()
    #expect(TableMessage.decode(data) == ping)
    #expect(data.count < 64, "ping jde každých 20 s, musí být malý")
    #expect(TableMessage.decode(try TableMessage.resync.encoded()) == .resync)
}

@Test func guestAsksForMissedState() {
    var host = TableHost(game: newGame())
    var guest = TableGuest(me: "eva")
    #expect(guest.needsResync(hostRevision: 0), "zatím nic nepřišlo")
    guest.receive(host.state)
    #expect(!guest.needsResync(hostRevision: host.state.revision))
    // Stav se po cestě ztratil (spojení napůl mrtvé), ping ale dorazí.
    _ = host.change(to: edited(host.game) { $0.changeLife("p1", by: -1, at: t1) })
    #expect(guest.needsResync(hostRevision: host.state.revision))
}

@Test func reconnectBacksOff() {
    #expect(TableTiming.reconnectDelay(attempt: 0) == .seconds(1))
    #expect(TableTiming.reconnectDelay(attempt: 1) == .seconds(2))
    #expect(TableTiming.reconnectDelay(attempt: 3) == .seconds(8))
    #expect(TableTiming.reconnectDelay(attempt: 4) == .seconds(15))
    #expect(TableTiming.reconnectDelay(attempt: 50) == .seconds(15))
    #expect(TableTiming.silenceLimit > 3 * 20, "aspoň tři pingy se musí ztratit, než se spojení zahodí")
}
