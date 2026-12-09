import Foundation

/// Oddíl seznamu na obrázku balíčku ke sdílení: velitel, typy karet (pořadí jako ve statistice), sideboard.
public struct DeckShareSection: Hashable, Sendable {
    public struct Line: Hashable, Sendable {
        public var quantity: Int
        public var name: String
    }

    public var title: String
    public var lines: [Line]

    /// Počet karet v oddílu (součet kusů).
    public var count: Int { lines.reduce(0) { $0 + $1.quantity } }
}

/// Typ, pod kterým karta na obrázku je: první z `deckCardTypes`, který má v typové řádce
/// (u oboustranných karet jen přední strana). Artefaktový tvor je tvor, Dryad Arbor taky.
public func deckShareType(_ typeLine: String) -> String? {
    let front = typeLine.components(separatedBy: " // ").first ?? typeLine
    let words = Set(front.split(whereSeparator: { !$0.isLetter }).map(String.init))
    return deckCardTypes.first { words.contains($0) }
}

/// Oddíly obrázku balíčku. Stejná karta ve víc řádcích (různé edice) se sečte; uvnitř oddílu podle jména.
public func deckShareSections(_ deck: Deck) -> [DeckShareSection] {
    var sections: [DeckShareSection] = []
    if !deck.commander.isEmpty {
        sections.append(DeckShareSection(title: deck.commander.count > 1 ? "Velitelé" : "Velitel", lines: lines(deck.commander)))
    }
    var byType: [String: [CardEntry]] = [:]
    for entry in deck.main {
        byType[deckShareType(entry.card.typeLine) ?? "", default: []].append(entry)
    }
    for type in deckCardTypes + [""] {
        guard let entries = byType[type] else { continue }
        sections.append(DeckShareSection(title: deckTypeNames[type] ?? "Ostatní", lines: lines(entries)))
    }
    if !deck.sideboard.isEmpty {
        sections.append(DeckShareSection(title: "Sideboard", lines: lines(deck.sideboard)))
    }
    return sections
}

private func lines(_ entries: [CardEntry]) -> [DeckShareSection.Line] {
    var order: [String] = []
    var byName: [String: DeckShareSection.Line] = [:]
    for entry in entries {
        let name = entry.card.name
        if byName[name] == nil { order.append(name) }
        byName[name, default: DeckShareSection.Line(quantity: 0, name: name)].quantity += entry.quantity
    }
    return order.compactMap { byName[$0] }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}
