import Foundation

/// Fyzický balíček (karty máš doma, typicky naskenovaný) nebo online návrh (naklikaný, karty
/// teprve sháníš). V datech pole `kind` balíčku; balíčky bez něj (starší data, Expo aplikace) jsou návrhy.
public enum DeckKind: String, CaseIterable, Sendable {
    case physical, online

    public var label: String {
        switch self {
        case .physical: "Mám doma"
        case .online: "Online návrh"
        }
    }
}

public extension Deck {
    var kind: DeckKind {
        get { extra["kind"]?.stringValue.flatMap(DeckKind.init(rawValue:)) ?? .online }
        set { extra["kind"] = .string(newValue.rawValue) }
    }
}

/// Zapíše do sbírky karty fyzického balíčku, které v ní chybí (balíček máš doma, takže je vlastníš).
/// Přidá jen chybějící kusy, nic nezdvojí; provedení (foil) vezme z balíčku.
public func addDeckToCollection(_ library: Library, _ deckId: String, now: String) -> Library {
    guard let deck = library.decks.first(where: { $0.id == deckId }) else { return library }
    var result = library
    let entries = deckEntries(deck)
    for item in missingForDeck(deck, library.collection) {
        let finish = entries.first { $0.card.identity == item.card.identity }?.finish ?? .nonfoil
        result.collection = addCard(result.collection, item.card, quantity: item.missing, finish: finish, now: now)
    }
    return result
}
