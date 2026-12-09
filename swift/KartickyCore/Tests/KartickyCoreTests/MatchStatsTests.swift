import Foundation
import Testing
@testable import KartickyCore

// Statistiky her: zápis z počítadla, sčítání podle balíčku a soupeře, rozbor a synchronizace s kamarádem.

private let kuba = PlayerProfile(id: "kuba", name: "Kuba")
private let eva = PlayerProfile(id: "eva", name: "Eva")
private let atraxa = MatchDeck(id: "d1", name: "Atraxa", colors: ["W", "U", "B", "G"], commander: "Atraxa")
private let krenko = MatchDeck(id: "d2", name: "Krenko", colors: ["R"], commander: "Krenko")
private let evaDeck = MatchDeck(id: "e1", name: "Edgar", colors: ["W", "B", "R"])

private func match(_ id: Int, kubaDeck: MatchDeck, kubaWins: Bool, players: Int = 4, kubaFirst: Bool = false,
                   evaDefeat: DefeatKind = .life, kubaDefeat: DefeatKind = .commander) -> MatchRecord {
    let day = String(format: "%02d", id)
    var seats = [
        MatchSeat(name: "Kuba", profileId: "kuba", deck: kubaDeck, won: kubaWins, defeat: kubaWins ? nil : kubaDefeat, wentFirst: kubaFirst),
        MatchSeat(name: "Eva", profileId: "eva", deck: evaDeck, won: !kubaWins, defeat: kubaWins ? evaDefeat : nil, wentFirst: !kubaFirst),
    ]
    for index in 2..<players { seats.append(MatchSeat(name: "Host \(index)", defeat: .life)) }
    return MatchRecord(
        id: "m\(id)", playedAt: "2026-12-\(day)T19:00:00.000Z", endedAt: "2026-12-\(day)T20:30:00.000Z",
        format: "commander", seats: seats, recordedBy: "kuba", updatedAt: "2026-12-\(day)T20:30:00.000Z"
    )
}

@Test func lifeGameBecomesMatchWithDecksAndDefeats() throws {
    let start = "2026-12-09T19:00:00.000Z"
    var game = LifeGame(players: 3, format: .commander, names: ["Kuba", "Eva", "Tom"], now: start)
    game.assign("p1", profileId: "kuba", deck: atraxa)
    game.assign("p2", profileId: "eva", deck: evaDeck)
    game.firstPlayer = "p2"
    #expect(game.matchRecord(endedAt: start, recordedBy: "kuba") == nil, "Bez vítěze se nezapisuje")

    game.changeCounter("p2", .poison, by: 10, at: start)
    game.changeCommanderDamage("p3", from: "p1", by: 21, at: start)
    let record = try #require(game.matchRecord(endedAt: "2026-12-09T20:00:00.000Z", recordedBy: "kuba"))
    #expect(record.id == "game-\(start)")
    #expect(record.format == "commander")
    #expect(record.durationMinutes == 60)
    #expect(record.seats.map(\.won) == [true, false, false])
    #expect(record.seats.map(\.defeat) == [nil, .poison, .commander])
    #expect(record.seats[0].deck == atraxa)
    #expect(record.seats[1].wentFirst)
    #expect(record.seats[2].profileId == nil)
}

@Test func assignKeepsOneSeatPerProfileAndSurvivesSave() throws {
    var game = LifeGame(players: 2, format: .commander, now: "2026-12-09T19:00:00.000Z")
    game.assign("p1", profileId: "kuba", deck: atraxa)
    game.assign("p2", profileId: "kuba", deck: krenko)
    #expect(game.player("p1")?.profileId == nil)
    #expect(game.player("p2")?.profileId == "kuba")
    let data = try JSONEncoder().encode(game)
    let loaded = try JSONDecoder().decode(LifeGame.self, from: data)
    #expect(loaded.player("p2")?.deck == krenko)
    #expect(loaded.player("p2")?.profileId == "kuba")
    #expect(loaded.restarted(now: "2026-12-10T19:00:00.000Z").player("p2")?.deck == krenko, "Nová hra nechá balíčky")
}

@Test func defeatKindFromCounterReason() {
    #expect(DefeatKind(reason: "Vzdal se") == .conceded)
    #expect(DefeatKind(reason: "Došly životy") == .life)
    #expect(DefeatKind(reason: "10 jedů") == .poison)
    #expect(DefeatKind(reason: "21 commander damage od Eva") == .commander)
}

@Test func statsPerDeckOpponentAndExpectation() throws {
    let matches = [
        match(1, kubaDeck: atraxa, kubaWins: true, kubaFirst: true),
        match(2, kubaDeck: atraxa, kubaWins: true),
        match(3, kubaDeck: atraxa, kubaWins: false, kubaFirst: true),
        match(4, kubaDeck: krenko, kubaWins: false),
        match(5, kubaDeck: krenko, kubaWins: false),
        match(6, kubaDeck: krenko, kubaWins: false, kubaFirst: true),
    ]
    let stats = PlayerStats(playerKey: kuba.playerKey, name: "Kuba", matches: matches)
    #expect(stats.overall.games == 6)
    #expect(stats.overall.wins == 2)
    #expect(abs(stats.overall.expectedWins - 1.5) < 0.001, "Ve čtyřech je náhoda 25 %")
    #expect(stats.decks.map(\.deck.name) == ["Krenko", "Atraxa"] || stats.decks.map(\.deck.name) == ["Atraxa", "Krenko"])
    let atraxaResult = try #require(stats.deck(atraxa.key))
    #expect(atraxaResult.record.wins == 2)
    #expect(atraxaResult.form == [false, true, true], "Nejnovější první")
    #expect(stats.form.first == false)
    #expect(stats.streak == -4)
    #expect(stats.wentFirst.games == 3)
    #expect(stats.defeats[.commander] == 4)
    #expect(stats.averageMinutes == 90)
    let evaResult = try #require(stats.opponents.first { $0.playerKey == eva.playerKey })
    #expect(evaResult.games == 6)
    #expect(evaResult.myWins == 2)
    #expect(evaResult.theirWins == 4)
    #expect(evaResult.decks == ["Edgar"])

    let texts = stats.insights.map(\.text)
    #expect(texts.contains { $0.contains("Nejlíp ti jde Atraxa: 2 z 3 her") })
    #expect(texts.contains { $0.contains("Krenko zaostává") })
    #expect(texts.contains { $0.hasPrefix("Eva tě poráží: ve společných hrách je to 2 : 4 (6 her), nejčastěji s Edgar") })
    #expect(texts.contains { $0.contains("commander damage (4 z 4)") })
    #expect(texts.contains { $0.hasPrefix("Poslední 4 hry bez výhry") })
}

@Test func deletedMatchesDoNotCountAndInsightsNeedSample() {
    let matches = deleteMatch([match(1, kubaDeck: atraxa, kubaWins: true), match(2, kubaDeck: atraxa, kubaWins: true)], "m2",
                              now: "2026-12-20T10:00:00.000Z")
    let stats = PlayerStats(playerKey: kuba.playerKey, name: "Kuba", matches: matches)
    #expect(stats.overall.games == 1)
    #expect(stats.insights.map(\.text) == ["Na rozbor jsou potřeba aspoň 3 hry, zatím 1 hra."])
}

@Test func mergeKeepsNewestAndDeletions() {
    let original = match(1, kubaDeck: atraxa, kubaWins: true)
    var edited = original
    edited.note = "opraveno"
    edited.updatedAt = "2026-12-21T10:00:00.000Z"
    let deleted = deleteMatch([original], "m1", now: "2026-12-22T10:00:00.000Z")
    #expect(mergeMatches([original], [edited]).first?.note == "opraveno")
    #expect(mergeMatches([edited], [original]).first?.note == "opraveno")
    #expect(mergeMatches(deleted, [edited]).first?.isDeleted == true, "Smazání je novější než úprava")
    #expect(mergeMatches([match(1, kubaDeck: atraxa, kubaWins: true)], [match(2, kubaDeck: krenko, kubaWins: true)]).map(\.id) == ["m2", "m1"])
}

@Test func syncSharesOnlyGamesTogether() {
    var solo = match(3, kubaDeck: atraxa, kubaWins: true)
    solo.seats.remove(at: 1)
    let together = match(4, kubaDeck: krenko, kubaWins: false)
    let packet = SyncPacket(from: kuba, decks: [atraxa, krenko], matches: [solo, together], to: eva.playerKey)
    #expect(packet.matches.map(\.id) == ["m4"])

    let result = receive(packet, me: eva, matches: [], friends: [], now: "2026-12-09T22:00:00.000Z")
    #expect(result.changed == 1)
    #expect(result.friends.map(\.profile) == [kuba])
    #expect(result.friends.first?.decks == [atraxa, krenko])
    // Cizí hra podstrčená v balíčku se nepřijme.
    let forged = SyncPacket(profile: kuba, decks: [], matches: [solo])
    #expect(receive(forged, me: eva, matches: [], friends: [], now: "2026-12-09T22:00:00.000Z").matches.isEmpty)
    // Podruhé už nic nového.
    #expect(receive(packet, me: eva, matches: result.matches, friends: result.friends, now: "2026-12-09T23:00:00.000Z").changed == 0)
}

@Test func leaderboardRanksByPerformance() {
    let matches = [
        match(1, kubaDeck: atraxa, kubaWins: true, players: 2),
        match(2, kubaDeck: atraxa, kubaWins: true, players: 2),
        match(3, kubaDeck: atraxa, kubaWins: false, players: 2),
    ]
    let board = leaderboard(matches)
    #expect(board.map(\.name) == ["Kuba", "Eva"])
    #expect(board.first?.bestDeck == "Atraxa")
    #expect(board.first?.record.wins == 2)
}

@Test func deckFromLibraryKeepsCommanderColors() {
    let deck = Deck(id: "x", name: "Test", format: "commander", createdAt: "", updatedAt: "")
    let summary = MatchDeck(deck: deck)
    #expect(summary.id == "x")
    #expect(summary.colors.isEmpty)
    #expect(summary.commander == nil)
    #expect(gamesCount(1) == "1 hra" && gamesCount(3) == "3 hry" && gamesCount(7) == "7 her")
    #expect(percent(2.0 / 3.0) == "67 %")
}
