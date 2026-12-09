import Foundation

// Šanony a stav karty (docs/swiftui-plan.md, fáze 6 a 9). Obojí jsou nová volitelná pole řádku
// sbírky, která TypeScript nezná: `binder` (jméno šanonu) a `condition` („NM“, „LP“ …). V `CardEntry`
// žijí v `extra`, takže je Expo aplikace i synchronizace přenesou beze změny.

/// Šanon pro karty na výměnu: Výměna z něj bere „moje strana“ a Moxfield export ho píše do Tradelist Count.
public let tradeBinder = "Na výměnu"

extension CardEntry {
    /// Šanon, ve kterém karta leží; `nil` = bez šanonu.
    public var binder: String? {
        get { extra["binder"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            extra["binder"] = trimmed.isEmpty ? nil : .string(trimmed)
        }
    }

    /// Stav kusů v řádku; `nil` = neuvedeno (bere se jako NM).
    public var condition: CardCondition? {
        get { extra["condition"]?.stringValue.flatMap(CardCondition.init(rawValue:)) }
        set { extra["condition"] = newValue.map { .string($0.rawValue) } }
    }
}

/// Přehled jednoho šanonu: jméno, počet kusů a hodnota.
public struct BinderSummary: Hashable, Sendable, Identifiable {
    /// `nil` = karty bez šanonu.
    public var name: String?
    public var cards: Int
    public var value: ListValue

    public var id: String { name ?? "" }
}

/// Šanony ve sbírce podle abecedy (česky, bez ohledu na velikost písmen), na konci karty bez šanonu.
public func binderSummaries(_ collection: [CardEntry], _ currency: PriceCurrency) -> [BinderSummary] {
    var groups: [String?: [CardEntry]] = [:]
    for entry in collection { groups[entry.binder, default: []].append(entry) }
    let named = czechSorted(groups.keys.compactMap { $0 })
    var result = named.map { name in
        BinderSummary(name: name, cards: totalCards(groups[name] ?? []), value: listValue(groups[name] ?? [], currency))
    }
    if let loose = groups[nil] {
        result.append(BinderSummary(name: nil, cards: totalCards(loose), value: listValue(loose, currency)))
    }
    return result
}

/// Jména šanonů ve sbírce (pro nabídku „Přesunout do šanonu“), vždy i „Na výměnu“.
public func binderNames(_ collection: [CardEntry]) -> [String] {
    czechSorted(Array(Set(collection.compactMap(\.binder)).union([tradeBinder])))
}

/// Abecedně česky, bez ohledu na velikost písmen.
func czechSorted(_ names: [String]) -> [String] {
    names.sorted {
        $0.compare($1, options: [.caseInsensitive], locale: Locale(identifier: "cs_CZ")) == .orderedAscending
    }
}

/// Karty v šanonu (`nil` = bez šanonu).
public func entries(_ collection: [CardEntry], inBinder binder: String?) -> [CardEntry] {
    collection.filter { $0.binder == binder }
}

/// Přesune řádky do šanonu (`nil` nebo prázdný text = vyndat ze šanonu).
public func setBinder(_ list: [CardEntry], _ keys: Set<String>, _ binder: String?) -> [CardEntry] {
    list.map { entry in
        guard keys.contains(entry.key) else { return entry }
        var updated = entry
        updated.binder = binder
        return updated
    }
}

/// Přejmenuje šanon u všech jeho karet (prázdné jméno = zrušit šanon, karty zůstanou ve sbírce).
public func renameBinder(_ list: [CardEntry], from old: String, to new: String?) -> [CardEntry] {
    list.map { entry in
        guard entry.binder == old else { return entry }
        var updated = entry
        updated.binder = new
        return updated
    }
}

/// Nastaví stav karty u jednoho řádku.
public func setCondition(_ list: [CardEntry], _ key: String, _ condition: CardCondition?) -> [CardEntry] {
    list.map { entry in
        guard entry.key == key else { return entry }
        var updated = entry
        updated.condition = condition
        return updated
    }
}
