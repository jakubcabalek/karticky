import Testing
@testable import KartickyCore

@Test func recentSearchesKeepNewestFirstWithoutDuplicates() {
    #expect(rememberSearch([], " Sol Ring ") == ["Sol Ring"])
    #expect(rememberSearch(["Atraxa", "sol ring"], "Sol Ring") == ["Sol Ring", "Atraxa"])
    #expect(rememberSearch(["Atraxa"], "a") == ["Atraxa"])
    #expect(rememberSearch(["b1", "b2", "b3"], "b4", limit: 3) == ["b4", "b1", "b2"])
}
