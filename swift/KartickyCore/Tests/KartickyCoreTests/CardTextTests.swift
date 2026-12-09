import Foundation
import Testing
@testable import KartickyCore

// Odpověď funkce functions/api/card-text.js (tests/cardText.test.cjs) a vytištěný text ze Scryfallu.

private let serverAnswer = """
{"oracleId":"4457ed35-7c10-48c8-9776-456485fdf070","name":"Lightning Bolt","nameCs":"Blesk",
 "faces":[{"name":"Lightning Bolt","typeLine":"Instant","oracleText":"Lightning Bolt deals 3 damage to any target.",
           "nameCs":"Blesk","typeLineCs":"Instant","textCs":"Blesk způsobí 3 poškození libovolnému cíli."}],
 "explanation":"Levné a rychlé poškození.","machineTranslated":true,"model":"claude-opus-5-5","promptVersion":1,
 "createdAt":"2026-12-09T10:00:00.000Z"}
"""

@Test func serverAnswerDecodes() throws {
    let text = try JSONDecoder().decode(CardText.self, from: Data(serverAnswer.utf8))
    #expect(text.nameCs == "Blesk")
    #expect(text.czechNameIfDifferent == "Blesk")
    #expect(text.faces.first?.textCs == "Blesk způsobí 3 poškození libovolnému cíli.")
    #expect(text.machineTranslated)
    #expect(text.promptVersion == CardText.promptVersion)
    let again = try JSONDecoder().decode(CardText.self, from: JSONEncoder().encode(text))
    #expect(again == text)
}

@Test func sameNameIsNotRepeated() {
    let text = CardText(oracleId: "x", name: "Jace Beleren", nameCs: "jace beleren", faces: [], explanation: "…")
    #expect(text.czechNameIfDifferent == nil)
}

@Test func requestURLNeedsAnOracleId() {
    let base = URL(string: "https://karticky-9w4.pages.dev")!
    #expect(CardText.url(base: base, oracleId: "4457ED35-7C10-48C8-9776-456485FDF070")?.absoluteString
        == "https://karticky-9w4.pages.dev/api/card-text?oracleId=4457ed35-7c10-48c8-9776-456485fdf070")
    #expect(CardText.url(base: base, oracleId: "bolt") == nil)
}

@Test func italianCardShowsItsPrintedText() throws {
    let json = """
    {"lang":"it","name":"Lightning Bolt","printed_name":"Fulmine","type_line":"Instant","printed_type_line":"Istantaneo",
     "oracle_text":"Lightning Bolt deals 3 damage to any target.","printed_text":"Fulmine infligge 3 danni a un qualsiasi bersaglio."}
    """
    let printed = try #require(PrintedText.parse(JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))))
    #expect(printed.lang == "it")
    #expect(printed.faces == [.init(name: "Fulmine", typeLine: "Istantaneo", text: "Fulmine infligge 3 danni a un qualsiasi bersaglio.")])
    #expect(CardLanguage.adverb(printed.lang) == "Italsky")
}

@Test func twoFacedGermanCardWithoutPrintedTextFallsBackToOracle() throws {
    let json = """
    {"lang":"de","card_faces":[
      {"name":"Bonecrusher Giant","printed_name":"Knochenbrecher-Riese","type_line":"Creature — Giant","oracle_text":"Whenever …"},
      {"name":"Stomp","printed_name":"Stampfen","type_line":"Instant — Adventure","oracle_text":"Damage can't be prevented this turn."}]}
    """
    let printed = try #require(PrintedText.parse(JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))))
    #expect(printed.faces.map(\.name) == ["Knochenbrecher-Riese", "Stampfen"])
    #expect(printed.faces[1].text == "Damage can't be prevented this turn.")
    #expect(CardLanguage.adverb("de") == "Německy")
    #expect(CardLanguage.adverb("xx") == "XX")
}
