import Foundation
import Testing
@testable import KartickyCore

// Přesnost rozpoznání: řádek edice s chybami OCR, spletené číslo, ilustrace a výběr edice.

private func card(
    _ id: String, _ name: String, set: String, number: String, oracle: String, lang: String = "en", printed: String? = nil,
    illustration: String? = nil, eur: Double? = nil
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(id), "name": .string(name), "lang": .string(lang), "set": .string(set), "collectorNumber": .string(number),
        "oracleId": .string(oracle), "typeLine": .string("Instant"),
    ]
    if let printed { json["printedName"] = .string(printed) }
    if let illustration { json["illustrationId"] = .string(illustration) }
    if let eur { json["prices"] = .object(["eur": .number(eur)]) }
    return CardPrinting(json: json)
}

private func lookup(_ cards: [CardPrinting]) -> ScanLookup {
    ScanLookup(
        bySetNumber: { set, number, lang in
            cards.first { $0.set == set && $0.collectorNumber == number && (lang == nil ? $0.lang == "en" : $0.lang == lang) }
        },
        byName: { name, exact, _ in
            guard exact else { return [] }
            let oracles = Set(cards.filter { nameMatch(name, $0) == 1 }.map(\.oracleId))
            return cards.filter { oracles.contains($0.oracleId) }
        },
        fuzzy: { _ in nil },
        printings: { card in cards.filter { $0.oracleId == card.oracleId } },
        byId: { id in cards.first { $0.id == id } }
    )
}

private let high = ArtMatch.Confidence.high

@Test(arguments: [
    (["0123 R", "MH3 • IT"], "mh3/123/it", false),
    (["R 0123", "MKM • EN", "Artist Name"], "mkm/123/en", false), // karty od roku 2023
    (["C 0154", "LTR ★ DE Artist"], "ltr/154/de", true),
    (["M0001", "WOE EN"], "woe/1/en", false),
    (["O123/280 R", "MH3 - EN"], "mh3/123/en", false),
    (["0123R", "MH3 • EN"], "mh3/123/en", false),
    (["MKM • EN", "U 0081"], "mkm/81/en", false), // nakloněná karta: řádky prohozené
    (["0263", "FDN • EN"], "fdn/263/en", false),
    (["R 0123", "M\u{041A}C • EN"], "mkc/123/en", false), // K z azbuky
    (["C QOBB", "MKM • EN"], "mkm/88/en", false), // písmena místo číslic
    (["U19", "UMA • EN"], "uma/u19/en", false),
])
func collectorLineSurvivesOcr(lines: [String], expected: String, foil: Bool) throws {
    let found = try #require(scanCollectorLine(["Jméno"] + lines))
    #expect("\(found.line.set)/\(found.line.number)/\(found.line.lang ?? "")" == expected)
    #expect(found.foil == foil)
}

@Test(arguments: [["3/3", "THE EN"], ["2024", "MKM"], ["Draw a card", "MH3 • EN"], ["10/10", "ABC • IT"], ["123/350", "© 2009 Wizards"],
    ["0259 C", "Wizards of the Coast"], ["R 2018", "UMA • EN"], ["20", "FRIED EN"], ["C 0154", "WIZARDEN"]])
func otherTextIsNotCollectorLine(lines: [String]) {
    #expect(scanCollectorLine(lines) == nil)
}

@Test func misreadNumberDoesNotGiveOtherCard() async {
    // Na kartě je 123, OCR přečetlo 128 (jiná karta téže edice).
    let bolt = card("bolt", "Lightning Bolt", set: "mh3", number: "123", oracle: "b")
    let other = card("other", "Giant Growth", set: "mh3", number: "128", oracle: "g")
    let result = await identifyScan(lines: ["Lightning Bolt", "Instant", "0128 C", "MH3 • EN"], lookup: lookup([other, bolt]))
    #expect(result.printing?.id == "bolt")
    #expect(result.status == .found)
}

@Test func artworkConfirmsNumberWhenNameIsUnreadable() async {
    let bolt = card("bolt", "Lightning Bolt", set: "mh3", number: "123", oracle: "b")
    let older = card("older", "Lightning Bolt", set: "m10", number: "146", oracle: "b")
    let result = await identifyScan(
        lines: ["Xghtrqq Bzzz", "0123 C", "MH3 • EN"], art: ArtMatch(id: "older", confidence: high), lookup: lookup([bolt, older])
    )
    #expect(result.printing?.id == "bolt")
    #expect(result.method == .collectorLine)
}

@Test func cardWithoutTranslatedNameIsTrusted() async {
    let japanese = card("ja", "Lightning Bolt", set: "sta", number: "42", oracle: "b", lang: "ja")
    let result = await identifyScan(lines: ["Inazuma Rai", "0042 R", "STA • JP"], lookup: lookup([japanese]))
    #expect(result.printing?.id == "ja")
    #expect(result.status == .found)
}

@Test func artworkFindsCardWithoutReadableName() async {
    let cards = [
        card("new", "Lightning Bolt", set: "2x2", number: "117", oracle: "b", illustration: "moeller"),
        card("rush", "Lightning Bolt", set: "4ed", number: "208", oracle: "b", illustration: "rush"),
        card("rush-de", "Lightning Bolt", set: "4ed", number: "208", oracle: "b", lang: "de", printed: "Blitzschlag", illustration: "rush"),
    ]
    let german = await identifyScan(lines: ["Spontanzauber"], art: ArtMatch(id: "rush", confidence: high), lookup: lookup(cards))
    #expect(german.printing?.id == "rush-de")
    #expect(german.method == .artwork)
    #expect(german.status == .found)
    // Jedno písmeno azbuky z rozmazaného textu nepřebije německý typový řádek.
    let russian = card("rush-ru", "Lightning Bolt", set: "4ed", number: "208", oracle: "b", lang: "ru", illustration: "rush")
    let blurry = await identifyScan(
        lines: ["Spontanzauber", "VICтOR ADAME"], art: ArtMatch(id: "rush", confidence: high), lookup: lookup(cards + [russian])
    )
    #expect(blurry.printing?.lang == "de")

    // Jazyk na kartě nejde poznat: karta ke kontrole.
    let unknown = await identifyScan(lines: [], art: ArtMatch(id: "rush", confidence: high), lookup: lookup(cards))
    #expect(unknown.printing?.id == "rush")
    #expect(unknown.status == .uncertain)
}

@Test func artworkPicksEdition() async {
    // Bez čísla a roku by vyhrál nejnovější tisk; obrázek ukazuje na starou ilustraci.
    let cards = [
        card("new", "Lightning Bolt", set: "2x2", number: "117", oracle: "b", illustration: "moeller", eur: 1),
        card("rush", "Lightning Bolt", set: "4ed", number: "208", oracle: "b", illustration: "rush", eur: 3),
        card("beta", "Lightning Bolt", set: "leb", number: "161", oracle: "b", illustration: "rush", eur: 900),
    ]
    let result = await identifyScan(lines: ["Lightning Bolt", "Instant"], art: ArtMatch(id: "rush", confidence: high), lookup: lookup(cards))
    #expect(result.printing?.id == "rush")
    #expect(result.editionGuessed)
    // Beta má stejný obrázek a stojí mnohem víc: zkontrolovat.
    #expect(result.status == .uncertain)
    #expect(result.reason == "Edice odhadem, sedí i LEB")

    let sure = await identifyScan(
        lines: ["Lightning Bolt", "Instant"], art: ArtMatch(id: "new", confidence: high), lookup: lookup(cards)
    )
    #expect(sure.printing?.id == "new")
    #expect(sure.status == .found)
    #expect(!sure.editionGuessed)
}

@Test func partsOfCollectorLinePickEdition() async {
    let cards = [
        card("new", "Lightning Bolt", set: "2x2", number: "117", oracle: "b"),
        card("clb", "Lightning Bolt", set: "clb", number: "187", oracle: "b"),
        card("m10", "Lightning Bolt", set: "m10", number: "146", oracle: "b"),
    ]
    // Číslo se nepřečetlo, edice ano.
    let bySet = await identifyScan(lines: ["Lightning Bolt", "Instant", "CLB • EN"], lookup: lookup(cards))
    #expect(bySet.printing?.id == "clb")
    #expect(!bySet.editionGuessed)
    // Číslo ano, edice ne.
    let byNumber = await identifyScan(lines: ["Lightning Bolt", "Instant", "0187 C", "C8 EM"], lookup: lookup(cards))
    #expect(byNumber.printing?.id == "clb")
    #expect(!byNumber.editionGuessed)
}

@Test func wrongLineFromOneFrameFallsBackToOther() async {
    let bolt = card("bolt", "Lightning Bolt", set: "mh3", number: "123", oracle: "b")
    let frames = [["Lightning Bolt", "0123 C", "MH8 • EN"], ["Lightning Bolt", "0123 C", "MH3 • EN"]]
    let result = await identifyScan(ScanReading(frames.map { ScanSighting(lines: $0) }), lookup: lookup([bolt]))
    #expect(result.printing?.id == "bolt")
    #expect(result.method == .collectorLine)
}

@Test func networkFailureIsNotMissingCard() async {
    struct Offline: Error {}
    let offline = ScanLookup(
        bySetNumber: { _, _, _ in throw Offline() }, byName: { _, _, _ in throw Offline() }, fuzzy: { _ in throw Offline() }
    )
    let failed = await identifyScan(lines: ["Lightning Bolt"], lookup: offline)
    #expect(failed.status == .notFound)
    #expect(failed.offline)
    let missing = await identifyScan(lines: ["Lightning Bolt"], lookup: lookup([]))
    #expect(missing.status == .notFound)
    #expect(!missing.offline)
}

@Test func repeatedLookupStaysLocal() async throws {
    actor Counter { var calls = 0; func add() { calls += 1 } }
    let counter = Counter()
    let bolt = card("bolt", "Lightning Bolt", set: "mh3", number: "123", oracle: "b")
    let cached = ScanLookup(
        bySetNumber: { _, _, _ in await counter.add(); return bolt }, byName: { _, _, _ in [] }, fuzzy: { _ in nil }
    ).cached()
    for _ in 0..<3 { #expect(try await cached.bySetNumber("mh3", "123", "en")?.id == "bolt") }
    #expect(await counter.calls == 1)
}
