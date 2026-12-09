import Foundation

private let glossaryTexts: [String: String] = Dictionary(Keywords.glossary.map { ($0.key, $0.text) }, uniquingKeysWith: { first, _ in first })

private let termPatterns: [(term: String, regex: NSRegularExpression)] = Keywords.glossary.compactMap { entry in
    let pattern = "(^|[^a-z])\(NSRegularExpression.escapedPattern(for: entry.key))(s|ed|d)?([^a-z]|$)"
    return (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])).map { (entry.key, $0) }
}

private func glossaryKey(_ keyword: String) -> String? {
    let lower = keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    if glossaryTexts[lower] != nil { return lower }
    if let key = Keywords.aliases.first(where: { $0.alias == lower })?.key { return key }
    return Keywords.aliases.first(where: { lower.hasPrefix($0.alias) })?.key
}

/// „first strike“ → „First Strike“ (velké písmeno na začátku každého slova, jako `titleCase` v TS).
private func titleCase(_ term: String) -> String {
    var result = ""
    var startOfWord = true
    for character in term {
        result += startOfWord && !character.isWhitespace ? character.uppercased() : String(character)
        startOfWord = character.isWhitespace
    }
    return result
}

/// Vysvětlení všeho, co karta má mezi klíčovými slovy nebo zmiňuje v textu pravidel,
/// v pořadí, v jakém se to na kartě objeví (`explainCard` v keywords.ts).
public func explainCard(keywords: [String], oracleText: String?) -> [KeywordExplanation] {
    let text = oracleText ?? ""
    let lowerText = text.lowercased() as NSString
    var found: [(key: String, at: Int)] = []
    func has(_ key: String) -> Bool { found.contains { $0.key == key } }

    for keyword in keywords {
        guard let key = glossaryKey(keyword), !has(key) else { continue }
        let range = lowerText.range(of: keyword.lowercased())
        found.append((key, range.location == NSNotFound ? 0 : range.location))
    }
    let fullRange = NSRange(location: 0, length: (text as NSString).length)
    for (term, regex) in termPatterns where !has(term) {
        if let match = regex.firstMatch(in: text, range: fullRange) {
            found.append((term, match.range.location))
        }
    }
    return found.enumerated()
        .sorted { $0.element.at != $1.element.at ? $0.element.at < $1.element.at : $0.offset < $1.offset }
        .map { KeywordExplanation(term: titleCase($0.element.key), text: glossaryTexts[$0.element.key] ?? "") }
}

public extension CardPrinting {
    /// „Co karta umí“ pro tuto kartu.
    var explanations: [KeywordExplanation] { explainCard(keywords: keywords, oracleText: oracleText) }
}
