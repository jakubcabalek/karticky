import Foundation
import Testing
@testable import KartickyCore

// Text karty anglicky a v jejím jazyce ze Scryfallu (detail karty) a „Co karta umí“.

private func faces(_ json: String) throws -> CardFaces {
    try #require(CardFaces.parse(JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))))
}

@Test func italianCardHasEnglishAndPrintedText() throws {
    let card = try faces("""
    {"lang":"it","name":"Lightning Bolt","printed_name":"Fulmine","type_line":"Instant","printed_type_line":"Istantaneo",
     "oracle_text":"Lightning Bolt deals 3 damage to any target.","printed_text":"Fulmine infligge 3 danni a un qualsiasi bersaglio."}
    """)
    #expect(card.english == [CardFaceText(name: "Lightning Bolt", typeLine: "Instant", text: "Lightning Bolt deals 3 damage to any target.")])
    #expect(card.printed == [CardFaceText(name: "Fulmine", typeLine: "Istantaneo", text: "Fulmine infligge 3 danni a un qualsiasi bersaglio.")])
    #expect(CardLanguage.adverb(card.lang) == "Italsky")
}

@Test func twoFacedGermanCardFallsBackToEnglishWherePrintedIsMissing() throws {
    let card = try faces("""
    {"lang":"de","card_faces":[
      {"name":"Bonecrusher Giant","printed_name":"Knochenbrecher-Riese","type_line":"Creature — Giant","oracle_text":"Whenever …"},
      {"name":"Stomp","printed_name":"Stampfen","type_line":"Instant — Adventure","oracle_text":"Damage can't be prevented this turn."}]}
    """)
    #expect(card.english.map(\.name) == ["Bonecrusher Giant", "Stomp"])
    #expect(card.printed.map(\.name) == ["Knochenbrecher-Riese", "Stampfen"])
    #expect(card.printed[1].text == "Damage can't be prevented this turn.")
    #expect(CardLanguage.adverb("de") == "Německy")
    #expect(CardLanguage.adverb("xx") == "XX")
}

@Test func englishCardHasTheSameTextTwice() throws {
    let card = try faces(#"{"lang":"en","name":"Grizzly Bears","type_line":"Creature — Bear","oracle_text":""}"#)
    #expect(card.printed == card.english)
}

@Test func explanationsFollowTheOrderOnTheCard() {
    let terms = explainCard(keywords: ["Vigilance", "Flying"], oracleText: "Flying, vigilance\nSacrifice a creature: Create a Treasure token.")
    #expect(terms.map(\.term) == ["Flying", "Vigilance", "Sacrifice", "Treasure", "Token"])
    #expect(explainCard(keywords: ["First strike"], oracleText: "First strike").first?.term == "First Strike")
    #expect(explainCard(keywords: [], oracleText: nil).isEmpty)
}

@Test func rulingsAreOldestFirstWithCzechDates() throws {
    let json = """
    {"object":"list","data":[
      {"source":"wotc","published_at":"2024-11-08","comment":"Later ruling."},
      {"source":"wotc","published_at":"2019-10-04","comment":"Earlier ruling."},
      {"source":"scryfall","published_at":"2020-01-01","comment":""}]}
    """
    let rulings = CardRuling.parse(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
    #expect(rulings.map(\.text) == ["Earlier ruling.", "Later ruling."])
    #expect(rulings[1].czechDate == "8. 11. 2024")
    #expect(CardRuling(date: "?", text: "x").czechDate == "?")
}

@Test func keywordsInTextAreFoundForTapping() {
    let text = "Flying, haste\nWhen this creature enters, create a Treasure token. First strike creatures you control have trample."
    let matches = keywordMatches(in: text, keywords: ["Flying", "Haste"])
    let words = matches.map { (text as NSString).substring(with: NSRange(location: $0.location, length: $0.length)) }
    #expect(words == ["Flying", "haste", "Treasure", "token", "First strike", "trample"])
    #expect(matches[1].explanation.term == "Haste")
    #expect(matches[1].explanation.text.hasPrefix("Spěch"))
}

@Test func renamedKeywordsAndNothingFound() {
    let text = "Islandwalk"
    let matches = keywordMatches(in: text, keywords: ["Islandwalk"])
    #expect(matches.count == 1)
    #expect(matches.first?.explanation.term == "Landwalk")
    #expect(keywordMatches(in: "Draw two cards.").isEmpty)
}
