import Foundation

/// Typ, pod kterým se karta v seznamech ukazuje: první z `deckCardTypes`, který má v typové řádce
/// (u oboustranných karet jen přední strana). Artefaktový tvor je tvor, Dryad Arbor taky.
public func primaryCardType(_ typeLine: String) -> String? {
    let front = typeLine.components(separatedBy: " // ").first ?? typeLine
    let words = Set(front.split(whereSeparator: { !$0.isLetter }).map(String.init))
    return deckCardTypes.first { words.contains($0) }
}

/// Karty rozdělené po typech: pořadí jako ve statistice balíčku, neznámý typ na konci jako „Ostatní“.
/// Uvnitř skupiny zůstává pořadí ze vstupu, prázdné skupiny chybí.
public func groupedByCardType<Item>(_ items: [Item], typeLine: (Item) -> String) -> [(title: String, items: [Item])] {
    let groups = Dictionary(grouping: items) { primaryCardType(typeLine($0)) }
    let types: [String?] = deckCardTypes + [nil]
    return types.compactMap { type in
        guard let items = groups[type] else { return nil }
        return (type.flatMap { deckTypeNames[$0] } ?? "Ostatní", items)
    }
}
