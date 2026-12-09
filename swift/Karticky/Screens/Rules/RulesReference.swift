import Foundation
import KartickyCore

enum RulesCategory: String, CaseIterable, Decodable, Hashable {
    case guide, ability, action, term, index
}

struct RulesEntry: Decodable, Identifiable {
    let category: RulesCategory
    let section: String
    let rule: String
    let title: String
    let summary: String?
    let aliases: String?
    let page: Int?

    var id: String { "\(category.rawValue):\(rule):\(title)" }
    var explanation: String? { summary ?? keywordDefinition(for: title) }

    var officialURL: URL? {
        guard let page else { return RulesReference.officialRulesURL }
        var components = URLComponents(string: "https://media.wizards.com/2026/downloads/MagicCompRules%2020261106.pdf")
        components?.fragment = "page=\(page)"
        return components?.url
    }
}

struct RulesReference: Decodable {
    let entries: [RulesEntry]
    let rulePages: [String: Int]

    static let officialRulesURL = URL(string: "https://magic.wizards.com/en/rules")
    static let formatsURL = URL(string: "https://magic.wizards.com/en/formats")
    static let bansURL = URL(string: "https://magic.wizards.com/en/banned-restricted-list")

    static let bundled: RulesReference? = {
        guard let url = Bundle.main.url(forResource: "RulesReference", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let reference = try? JSONDecoder().decode(Self.self, from: data), !reference.entries.isEmpty else { return nil }
        return reference
    }()

    func entries(in category: RulesCategory) -> [RulesEntry] {
        let matches = entries.filter { $0.category == category }
        switch category {
        case .guide, .index: return matches
        case .ability, .action, .term: return matches.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    func search(_ query: String, in category: RulesCategory? = nil) -> [RulesEntry] {
        let words = searchText(query).split(whereSeparator: \.isWhitespace)
        var candidates = category.map(entries(in:)) ?? RulesCategory.allCases.flatMap(entries(in:))
        guard !words.isEmpty else { return candidates }
        let phrase = words.joined(separator: " ")
        let includesIndex = category == nil || category == .index
        if includesIndex, !candidates.contains(where: { $0.rule == phrase }),
           let directRule = numberedEntry(for: phrase) {
            candidates.append(directRule)
        }
        return candidates.compactMap { entry -> (entry: RulesEntry, score: Int)? in
            let title = searchText(entry.title)
            let heading = searchText([entry.title, entry.rule, entry.aliases ?? ""].joined(separator: " "))
            let content = heading + " " + searchText(entry.explanation ?? "")
            guard words.allSatisfy({ content.contains($0) }) else { return nil }
            let score: Int
            if title == phrase || entry.rule == phrase {
                score = 0
            } else if title.hasPrefix(phrase) {
                score = 1
            } else if words.allSatisfy({ heading.contains($0) }) {
                score = 2
            } else {
                score = 3
            }
            return (entry, score)
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score < rhs.score }
            return lhs.entry.title.localizedStandardCompare(rhs.entry.title) == .orderedAscending
        }
        .map(\.entry)
    }

    private func numberedEntry(for number: String) -> RulesEntry? {
        guard let page = rulePages[number],
              let sectionNumber = number.split(separator: ".").first,
              let section = entries.first(where: { $0.category == .index && $0.rule == sectionNumber }) else { return nil }
        let parentNumber = number.last?.isLetter == true ? String(number.dropLast()) : number
        let topic = entries.first { entry in
            (entry.category == .ability || entry.category == .action) && entry.rule == parentNumber
        }
        return RulesEntry(category: .index, section: section.section, rule: number, title: topic?.title ?? section.title,
                          summary: nil, aliases: nil, page: page)
    }

    private func searchText(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs"))
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "’", with: "'")
    }
}
