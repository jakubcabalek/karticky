import Foundation

private let glossaryTexts: [String: String] = Dictionary(Keywords.glossary.map { ($0.key, $0.text) }, uniquingKeysWith: { first, _ in first })

/// Přesná definice hesla pro offline encyklopedii.
public func keywordDefinition(for term: String) -> String? {
    glossaryTexts[term.lowercased()]
}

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

/// Místo v textu, kde je klíčové slovo nebo pojem ze slovníku (pro ťuknutí na „haste“ v textu karty).
public struct KeywordMatch: Hashable, Sendable {
    /// Rozsah v UTF-16 jednotkách textu (jako `NSRange`).
    public var location: Int
    public var length: Int
    public var explanation: KeywordExplanation
}

/// Všechna místa v textu, kde stojí něco, co vysvětluje `explainCard`. Bez překryvů;
/// při stejném začátku vyhraje delší pojem („first strike“ před „strike“).
public func keywordMatches(in text: String, keywords: [String] = []) -> [KeywordMatch] {
    let explained = Dictionary(
        explainCard(keywords: keywords, oracleText: text).map { ($0.term.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
    )
    guard !explained.isEmpty else { return [] }
    let fullRange = NSRange(location: 0, length: (text as NSString).length)
    var candidates: [KeywordMatch] = []

    func collect(_ regex: NSRegularExpression, group: Int, explanation: KeywordExplanation) {
        for match in regex.matches(in: text, range: fullRange) {
            let range = match.range(at: group)
            guard range.location != NSNotFound, range.length > 0 else { continue }
            candidates.append(KeywordMatch(location: range.location, length: range.length, explanation: explanation))
        }
    }
    for (term, _) in termPatterns {
        guard let explanation = explained[term] else { continue }
        let pattern = "(?:^|[^a-z])(\(NSRegularExpression.escapedPattern(for: term))(?:s|ed|d)?)(?=[^a-z]|$)"
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            collect(regex, group: 1, explanation: explanation)
        }
    }
    // Klíčová slova karty, která se ve slovníku jmenují jinak („Islandwalk“ → Landwalk).
    for keyword in keywords {
        guard let key = glossaryKey(keyword), key != keyword.lowercased(), let explanation = explained[key] else { continue }
        let pattern = "(?:^|[^a-z])(\(NSRegularExpression.escapedPattern(for: keyword)))(?=[^a-z]|$)"
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            collect(regex, group: 1, explanation: explanation)
        }
    }

    var result: [KeywordMatch] = []
    var end = 0
    for match in candidates.sorted(by: { $0.location != $1.location ? $0.location < $1.location : $0.length > $1.length })
    where match.location >= end {
        result.append(match)
        end = match.location + match.length
    }
    return result
}
