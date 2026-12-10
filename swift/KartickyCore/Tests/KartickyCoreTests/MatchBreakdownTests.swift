import Foundation
import Testing
@testable import KartickyCore

// Velitelé, barvy, velikost stolu, souboje balíčků, meta party a vývoj v čase.

private let atraxa = MatchDeck(id: "d1", name: "Atraxa", colors: ["W", "U", "B", "G"], commander: "Atraxa")
private let krenko = MatchDeck(id: "d2", name: "Krenko", colors: ["R"], commander: "Krenko")
private let edgar = MatchDeck(id: "e1", name: "Edgar", colors: ["W", "B", "R"], commander: "Edgar Markov")

private func game(_ day: Int, _ mine: MatchDeck, won: Bool, players: Int = 2, evaWon: Bool? = nil) -> MatchRecord {
    let date = String(format: "2026-%02d-%02dT19:00:00.000Z", 10 + day / 28, 1 + day % 28)
    var seats = [
        MatchSeat(name: "Kuba", profileId: "kuba", deck: mine, won: won),
        MatchSeat(name: "Eva", profileId: "eva", deck: edgar, won: evaWon ?? !won),
    ]
    for index in 2..<players { seats.append(MatchSeat(name: "Host \(index)")) }
    return MatchRecord(id: "g\(day)", playedAt: date, seats: seats, updatedAt: date)
}

@Test func commandersColorsAndTableSize() throws {
    let matches = [
        game(1, atraxa, won: true), game(2, atraxa, won: false), game(3, krenko, won: true, players: 4),
        game(4, krenko, won: false, players: 4, evaWon: false),
    ]
    let commanders = commanderResults(playerKey: "id:kuba", matches: matches)
    #expect(commanders.map(\.label) == ["Atraxa", "Krenko"])
    #expect(commanders.first?.record.wins == 1)

    let colors = colorResults(playerKey: "id:kuba", matches: matches)
    #expect(colors.map(\.key) == ["W", "U", "B", "R", "G"])
    #expect(colors.first { $0.key == "R" }?.record.games == 2)

    let sizes = tableSizeResults(playerKey: "id:kuba", matches: matches)
    #expect(sizes.map(\.label) == ["2 hráči", "4 hráči"])
    let four = try #require(sizes.last)
    #expect(abs(four.record.expectedWins - 0.5) < 0.001)
}

@Test func matchupsPerDeckAndMeta() throws {
    let matches = [game(1, atraxa, won: true), game(2, atraxa, won: false), game(3, krenko, won: false)]
    let all = deckMatchups(playerKey: "id:kuba", matches: matches)
    let vsEdgar = try #require(all.first)
    #expect(vsEdgar.deck == edgar)
    #expect(vsEdgar.owner == "Eva")
    #expect((vsEdgar.games, vsEdgar.myWins, vsEdgar.theirWins) == (3, 1, 2))
    let atraxaOnly = deckMatchups(playerKey: "id:kuba", deckKey: atraxa.key, matches: matches)
    #expect(atraxaOnly.first?.games == 2)

    let meta = metaCommanders(matches)
    #expect(meta.first?.label == "Edgar Markov")
    #expect(meta.first?.record.wins == 2)
    #expect(meta.count == 3)
}

@Test func trendIsChronologicalAndRolling() {
    var matches: [MatchRecord] = []
    for day in 0..<12 { matches.append(game(day, atraxa, won: day >= 6)) }
    let trend = winRateTrend(playerKey: "id:kuba", matches: matches, window: 4)
    #expect(trend.count == 12)
    #expect(trend.first?.won == false)
    #expect(trend.last?.rollingRate == 1)
    #expect(trend[7].rollingRate == 0.5)
    #expect(abs((trend.last?.cumulativeRate ?? 0) - 0.5) < 0.001)
    #expect(trend.allSatisfy { abs($0.rollingExpected - 0.5) < 0.001 })

    let months = monthlyResults(playerKey: "id:kuba", matches: matches)
    #expect(months.map(\.month) == ["2026-10"])
    #expect(months.first?.record.games == 12)
}

@Test func breakdownInsightsSpotImprovement() {
    var matches: [MatchRecord] = []
    for day in 0..<20 { matches.append(game(day, day < 10 ? krenko : atraxa, won: day >= 10)) }
    let stats = PlayerStats(playerKey: "id:kuba", name: "Kuba", matches: matches)
    let texts = stats.breakdownInsights(matches: matches).map(\.text)
    #expect(texts.contains { $0.hasPrefix("Zlepšuješ se: posledních 10 her 100 %, předtím 0 %") })
    #expect(texts.contains { $0.hasPrefix("Nejlíp ti jdou bílé balíčky") || $0.hasPrefix("Nejlíp ti jdou modré balíčky") })
}
