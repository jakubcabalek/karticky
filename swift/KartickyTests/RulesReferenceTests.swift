import XCTest
@testable import Karticky

final class RulesReferenceTests: XCTestCase {
    func testBundledReferenceCoversEveryKeywordInThisRulesEdition() throws {
        let reference = try XCTUnwrap(RulesReference.bundled)
        let abilities = reference.entries(in: .ability)
        let actions = reference.entries(in: .action)

        XCTAssertEqual(Set(abilities.map(\.rule)), Set((2...196).map { "702.\($0)" }))
        XCTAssertEqual(Set(actions.map(\.rule)), Set((2...72).map { "701.\($0)" }))
        XCTAssertTrue((abilities + actions).allSatisfy { $0.explanation?.isEmpty == false && $0.page != nil })
        XCTAssertEqual(reference.entries(in: .index).count, 148)
        XCTAssertEqual(reference.rulePages.count, 3_183)
        XCTAssertEqual(Set(reference.entries.map(\.id)).count, reference.entries.count)
    }

    func testSearchAcceptsCzechWithoutAccentsEnglishNamesAndRuleNumbers() throws {
        let reference = try XCTUnwrap(RulesReference.bundled)

        XCTAssertEqual(reference.search("vyvolavaci unava").first?.rule, "302.6")
        XCTAssertEqual(reference.search("web slinging").first?.rule, "702.188")
        XCTAssertEqual(reference.search("islandwalk").first?.title, "Landwalk")
        XCTAssertEqual(reference.search("očarovat").first?.title, "Enchant")

        let subrule = try XCTUnwrap(reference.search("702.196A").first)
        XCTAssertEqual(subrule.rule, "702.196a")
        XCTAssertEqual(subrule.title, "Beam me up")
        let page = try XCTUnwrap(subrule.page)
        XCTAssertEqual(subrule.officialURL?.fragment, "page=\(page)")
    }

    func testLinksToRuleHeadingsAndSubrulesWithMultipleLetters() throws {
        let reference = try XCTUnwrap(RulesReference.bundled)

        XCTAssertEqual(reference.search("704", in: .index).first?.officialURL?.fragment, "page=197")
        XCTAssertEqual(reference.search("810", in: .index).first?.officialURL?.fragment, "page=244")
        XCTAssertEqual(reference.search("704.5AA").first?.officialURL?.fragment, "page=199")
    }
}
