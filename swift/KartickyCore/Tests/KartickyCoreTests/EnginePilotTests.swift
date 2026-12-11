import Foundation
import Testing
@testable import KartickyCore

// Trénink pilota (`EnginePilot.swift`): přehrání partie ze semínka a voleb, oprava rozhodnutí, nepodporovaná karta.

private func pilotCard(_ name: String, _ type: String, _ cost: String = "", text: String? = nil, power: String? = nil, toughness: String? = nil) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array([]), "keywords": .array([]),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func pilotEntry(_ card: CardPrinting, _ quantity: Int) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let plains = pilotCard("Plains", "Basic Land — Plains", text: "({T}: Add {W}.)")
private let lion = pilotCard("Test Lion", "Creature — Cat", "{1}{W}", power: "2", toughness: "2")
/// Kouzlo, kterému engine nerozumí (žádná známá věta).
private let mystery = pilotCard("Moon Mystery", "Sorcery", "{1}{W}", text: "Exchange your hand with the far side of the moon.")

private let duelDeck = Deck(
    id: "pilot", name: "Lvi", format: "modern",
    main: [pilotEntry(plains, 24), pilotEntry(lion, 28), pilotEntry(mystery, 8)], createdAt: "", updatedAt: ""
)

private var precons: [Deck] {
    let all = OpponentDecks.all
    return [all[0].deck, all[min(5, all.count - 1)].deck]
}

@Test func pilotStopsAtFirstDecisionWithLegalOptions() throws {
    let run = PilotTrainer.run(decks: precons, seed: 3, seat: 0, choices: [])
    let pending = try #require(run.pending)
    #expect(pending.index == 0)
    #expect(pending.options.count >= 2)
    #expect(pending.options.indices.contains(pending.suggested))
    #expect(Set(pending.options.map(\.id)).count == pending.options.count)
    #expect(!pending.reason.isEmpty)
    // Pohled sledovaného hráče: vlastní ruka ano, soupeřova ne.
    #expect(pending.view.players[0].hand != nil)
    #expect(pending.view.players[1].hand == nil)
}

@Test func pilotReplayIsDeterministic() {
    let auto = PilotTrainer.run(decks: precons, seed: 11, seat: 1, choices: [], auto: 6)
    let replay = PilotTrainer.run(decks: precons, seed: 11, seat: 1, choices: auto.steps.map(\.chosenId))
    #expect(replay.steps.map(\.chosenId) == auto.steps.map(\.chosenId))
    #expect(replay.pending == auto.pending)
}

@Test func pilotCorrectionPlaysTheChosenAction() throws {
    let first = PilotTrainer.run(decks: precons, seed: 5, seat: 0, choices: [], auto: 3)
    let pending = try #require(first.pending)
    let other = try #require(pending.options.indices.first { $0 != pending.suggested })
    let corrected = PilotTrainer.run(decks: precons, seed: 5, seat: 0, choices: first.steps.map(\.chosenId) + [pending.options[other].id])
    let step = corrected.steps[pending.index]
    #expect(step.corrected)
    #expect(step.chosenId == pending.options[other].id)
    #expect(step.suggestedId == pending.options[pending.suggested].id)
    // Návrat před rozhodnutí: stejný stav a stejný návrh.
    let back = PilotTrainer.run(decks: precons, seed: 5, seat: 0, choices: Array(first.steps.map(\.chosenId)))
    #expect(back.pending == pending)
}

@Test func pilotFollowingTheAIPlaysTheSameGame() {
    let decks = precons
    let trained = PilotTrainer.run(decks: decks, seed: 21, seat: 0, choices: [], auto: 100_000, pauseOnIssues: false)
    let plain = EngineGame(decks: decks.map { EngineDeck($0) }, seed: 21).run()
    #expect(trained.finished)
    #expect(trained.winner == plain.winner)
}

@Test func unsupportedCardIsRecordedWithItsDecision() throws {
    var choices: [String] = []
    var issue: PilotIssue?
    for _ in 0..<60 {
        let run = PilotTrainer.run(decks: [duelDeck, duelDeck], seed: 2, seat: 0, choices: choices)
        if let found = run.issues.first(where: { $0.kind == "engine" && $0.card == "Moon Mystery" }) {
            issue = found
            break
        }
        guard let pending = run.pending else { break }
        // Pilot by Moon Mystery nehrál; oprava ji zahraje.
        let pick = pending.options.first { $0.id == "cast:Moon Mystery" } ?? pending.options[pending.suggested]
        choices.append(pick.id)
    }
    let found = try #require(issue)
    // Engine si text karty čte malými písmeny (EngineParse), tak ho tak i vrací.
    #expect(found.detail.contains("exchange your hand with the far side of the moon."))
    #expect(found.decision <= choices.count)
    #expect(!found.question.isEmpty)
}

@Test func pilotDeckFromTextReportsMissingCards() {
    let text = "1x Sol Ring (trc) 499 [Ramp]\n1x Nonexistent Card Of Testing (xyz) 1\n1x Giada, Font of Hope (fdc) 4 [Commander{top}]"
    let result = PilotTrainer.deck(name: "Test", text: text)
    #expect(result.missing == ["Nonexistent Card Of Testing"])
    #expect(result.deck.commander.map(\.card.name) == ["Giada, Font of Hope"] || result.missing.contains("Giada, Font of Hope"))
}

@Test func autoPlayMovesPastThePauseItAlreadyShowed() throws {
    // Automatické hraní se zastaví u nepodporované karty; další „Pokračovat automaticky“ musí partii posunout.
    var choices: [String] = []
    var paused: PilotRunResult?
    for _ in 0..<40 {
        let run = PilotTrainer.run(decks: precons, seed: 7, seat: 0, choices: choices, auto: 3)
        if run.pauseReason != nil { paused = run; break }
        guard run.pending != nil else { break }
        choices = run.steps.map(\.chosenId)
    }
    let stopped = try #require(paused)
    let pending = try #require(stopped.pending)
    let next = PilotTrainer.run(decks: precons, seed: 7, seat: 0, choices: stopped.steps.map(\.chosenId), auto: 3)
    #expect(next.steps.count > pending.index)
    #expect(next.pending?.index ?? Int.max > pending.index)
}

@Test func historyHasReasonsForBothPlayersIncludingMulliganAndPass() throws {
    let run = PilotTrainer.run(decks: [duelDeck, duelDeck], seed: 9, seat: 0, choices: [], auto: 100_000, pauseOnIssues: false)
    #expect(run.history.first?.kind == "mulligan")
    #expect(run.history.contains { $0.seat == 1 && !$0.watched })
    #expect(run.steps.contains { $0.kind == "cast" })
    #expect(run.steps.contains { $0.kind == "pass" && $0.chosenId == "pass" })
    for step in run.history {
        #expect(!step.reason.isEmpty)
        // Každá zamítnutá možnost má důvod, proč ji pilot nevybral.
        if !step.corrected { #expect(step.alternatives.allSatisfy { $0.whyNot != nil }) }
    }
    // Rozhodnutí soupeře se nepřehrávají volbami: steps jsou jen sledovaného hráče.
    #expect(run.steps.allSatisfy { $0.watched })
    #expect(run.steps.map(\.index) == run.steps.indices.map { Optional($0) })
}

@Test func correctedMulliganIsReplayed() throws {
    let first = PilotTrainer.run(decks: precons, seed: 13, seat: 0, choices: [])
    let pending = try #require(first.pending)
    #expect(pending.kind == "mulligan")
    let other = pending.options[1 - pending.suggested].id
    let next = PilotTrainer.run(decks: precons, seed: 13, seat: 0, choices: [other])
    #expect(next.steps.first?.chosenId == other)
    #expect(next.steps.first?.corrected == true)
}

/// Partie s lvy (nic jiného než bytosti) do prvního útoku sledovaného hráče.
private func firstAttack(seed: UInt64) -> (choices: [String], pending: PilotDecision)? {
    var choices: [String] = []
    for _ in 0..<60 {
        let run = PilotTrainer.run(decks: [duelDeck, duelDeck], seed: seed, seat: 0, choices: choices, pauseOnIssues: false)
        guard let pending = run.pending else { return nil }
        if pending.kind == "attack", pending.combat?.units.isEmpty == false { return (choices, pending) }
        choices.append(pending.options[pending.suggested].id)
    }
    return nil
}

@Test func customAttackIsPlayedAndIllegalOneRejected() throws {
    let (choices, pending) = try #require(firstAttack(seed: 4))
    let combat = try #require(pending.combat)
    #expect(combat.kind == "attack")
    let unit = try #require(combat.units.first)
    let target = try #require(unit.targets.first)
    let custom = "attack:\(unit.id)>\(target.id)"
    let run = PilotTrainer.run(decks: [duelDeck, duelDeck], seed: 4, seat: 0, choices: choices + [custom], pauseOnIssues: false)
    #expect(run.invalidChoice == nil)
    #expect(run.steps[pending.index].chosenId == custom)
    let illegal = PilotTrainer.run(decks: [duelDeck, duelDeck], seed: 4, seat: 0, choices: choices + ["attack:99999>\(target.id)"], pauseOnIssues: false)
    #expect(illegal.invalidChoice == pending.index)
}

private func precon(_ id: String) throws -> Deck {
    try #require(OpponentDecks.all.first { $0.id == id }).deck
}

@Test func pilotPlaysCheckLandFirstWhenNothingIsCastable() throws {
    // Oprava f93db673 z tréninku (Party Time proti Death Toll, semínko 692701241): v prvním tahu s Mikaeus, the Lunarch
    // (za {W} by byl 0/0) navrhne Castle Locthwain, která bez Swampu přijde klepnutá, ne Plains.
    let decks = [try precon("PartyTime_CLB"), try precon("DeathToll_DSC")]
    let run = PilotTrainer.run(decks: decks, seed: 692_701_241, seat: 0, choices: ["keep"])
    let pending = try #require(run.pending)
    try #require(pending.kind == "land")
    try #require(pending.options.contains { $0.id == "land:Castle Locthwain" })
    #expect(pending.options[pending.suggested].id == "land:Castle Locthwain")
}
