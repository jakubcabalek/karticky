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
