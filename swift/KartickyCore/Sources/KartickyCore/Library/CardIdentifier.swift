import Foundation

/// Jak se ptát Scryfallu na kartu v `/cards/collection` (`CardIdentifier` v scryfall.ts):
/// podle id, podle jména (volitelně v edici), nebo podle edice a sběratelského čísla.
public enum CardIdentifier: Hashable, Sendable {
    case id(String)
    case name(String, set: String? = nil)
    case setNumber(set: String, number: String)

    /// Tvar, který čeká Scryfall (a stejný jako objekt v TypeScriptu).
    public var json: JSONValue {
        switch self {
        case .id(let id): .object(["id": .string(id)])
        case .name(let name, let set):
            set.map { .object(["name": .string(name), "set": .string($0)]) } ?? .object(["name": .string(name)])
        case .setNumber(let set, let number): .object(["set": .string(set), "collector_number": .string(number)])
        }
    }

    /// Identifikátor z JSONu (`not_found` ve Scryfallu); co nedává smysl, je `nil`.
    public init?(json: JSONValue) {
        guard let object = json.objectValue else { return nil }
        if let id = object["id"]?.stringValue {
            self = .id(id)
        } else if let set = object["set"]?.stringValue, let number = object["collector_number"]?.stringValue {
            self = .setNumber(set: set, number: number)
        } else if let name = object["name"]?.stringValue {
            self = .name(name, set: object["set"]?.stringValue)
        } else {
            return nil
        }
    }
}
