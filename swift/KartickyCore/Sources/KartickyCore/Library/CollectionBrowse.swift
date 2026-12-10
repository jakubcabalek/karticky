import Foundation

// Procházení Sbírky: hledání, filtry a řazení najednou. Data se nemění, jen pohled na ně.

/// Řazení karet ve Sbírce.
public enum CollectionSort: String, CaseIterable, Sendable {
    case priceHigh, priceLow, newest, oldest, nameAscending, nameDescending

    /// Krátký popis do tlačítka a nabídky.
    public var title: String {
        switch self {
        case .newest: "Nejnovější"
        case .oldest: "Nejstarší"
        case .priceHigh: "Nejdražší"
        case .priceLow: "Nejlevnější"
        case .nameAscending: "Název A–Z"
        case .nameDescending: "Název Z–A"
        }
    }
}

/// Typ karty pro filtr (hlavní typy z typové řádky, obě strany oboustranné karty).
public enum CardTypeFilter: String, CaseIterable, Sendable {
    case creature = "Creature", instant = "Instant", sorcery = "Sorcery", artifact = "Artifact"
    case enchantment = "Enchantment", planeswalker = "Planeswalker", land = "Land", battle = "Battle"

    public var title: String {
        switch self {
        case .creature: "Tvorové"
        case .instant: "Instanty"
        case .sorcery: "Sorcery"
        case .artifact: "Artefakty"
        case .enchantment: "Očarování"
        case .planeswalker: "Planeswalkeři"
        case .land: "Země"
        case .battle: "Bitvy"
        }
    }

    public func matches(_ card: CardPrinting) -> Bool {
        let words = card.typeLine.split { !$0.isLetter }
        return words.contains { $0 == Substring(rawValue) }
    }
}

/// Barva pro filtr: pět barev many a bezbarvé karty.
public enum CardColorFilter: String, CaseIterable, Sendable {
    case white = "W", blue = "U", black = "B", red = "R", green = "G", colorless = "C"

    public var title: String {
        switch self {
        case .white: "Bílá"
        case .blue: "Modrá"
        case .black: "Černá"
        case .red: "Červená"
        case .green: "Zelená"
        case .colorless: "Bezbarvá"
        }
    }

    /// Barvy karty; země a jiné karty bez barvy se berou podle barevné identity (jako v mřížce).
    public func matches(_ card: CardPrinting) -> Bool {
        let colors = card.colors.isEmpty ? card.colorIdentity : card.colors
        return self == .colorless ? colors.isEmpty : colors.contains(rawValue)
    }
}

/// Filtry Sbírky. V každé skupině stačí, když karta splní jednu vybranou možnost
/// (Tvorové nebo Artefakty); skupiny platí současně (a k tomu modrá a foil).
public struct CollectionFilters: Hashable, Sendable {
    public var types: Set<CardTypeFilter> = []
    public var colors: Set<CardColorFilter> = []
    /// Kódy edic malými písmeny („mh3“).
    public var sets: Set<String> = []
    /// Kódy jazyků („en“, „it“).
    public var languages: Set<String> = []
    /// `nil` = obojí.
    public var finish: Finish?
    /// Cena jednoho kusu od–do (v měně, kterou dodá `price`); karta bez ceny rozpětím neprojde.
    public var minPrice: Double?
    public var maxPrice: Double?

    public init(
        types: Set<CardTypeFilter> = [], colors: Set<CardColorFilter> = [], sets: Set<String> = [],
        languages: Set<String> = [], finish: Finish? = nil, minPrice: Double? = nil, maxPrice: Double? = nil
    ) {
        self.types = types
        self.colors = colors
        self.sets = sets
        self.languages = languages
        self.finish = finish
        self.minPrice = minPrice
        self.maxPrice = maxPrice
    }

    public var isEmpty: Bool { activeCount == 0 }

    /// Kolik je zapnutých filtrů (rozpětí ceny je jeden).
    public var activeCount: Int {
        types.count + colors.count + sets.count + languages.count + (finish == nil ? 0 : 1)
            + (minPrice == nil && maxPrice == nil ? 0 : 1)
    }

    public func matches(_ entry: CardEntry, price: Double?) -> Bool {
        let card = entry.card
        if !types.isEmpty, !types.contains(where: { $0.matches(card) }) { return false }
        if !colors.isEmpty, !colors.contains(where: { $0.matches(card) }) { return false }
        if !sets.isEmpty, !sets.contains(card.set.lowercased()) { return false }
        if !languages.isEmpty, !languages.contains(card.lang.lowercased()) { return false }
        if let finish, entry.finish != finish { return false }
        if minPrice != nil || maxPrice != nil {
            guard let price else { return false }
            if let minPrice, price < minPrice { return false }
            if let maxPrice, price > maxPrice { return false }
        }
        return true
    }
}

/// Jedna zapnutá volba filtru, jak se ukazuje nad výsledky (jde odebrat samostatně).
public enum CollectionFilterChip: Hashable, Sendable {
    case type(CardTypeFilter)
    case color(CardColorFilter)
    case set(String)
    case language(String)
    case finish(Finish)
    case price

    /// Filtry bez téhle volby.
    public func removed(from filters: CollectionFilters) -> CollectionFilters {
        var result = filters
        switch self {
        case .type(let type): result.types.remove(type)
        case .color(let color): result.colors.remove(color)
        case .set(let code): result.sets.remove(code)
        case .language(let code): result.languages.remove(code)
        case .finish: result.finish = nil
        case .price:
            result.minPrice = nil
            result.maxPrice = nil
        }
        return result
    }
}

extension CollectionFilters {
    /// Zapnuté volby ve stálém pořadí: typy, barvy, edice, jazyky, provedení, cena.
    public var chips: [CollectionFilterChip] {
        var result: [CollectionFilterChip] = CardTypeFilter.allCases.filter(types.contains).map { CollectionFilterChip.type($0) }
        result += CardColorFilter.allCases.filter(colors.contains).map { CollectionFilterChip.color($0) }
        result += sets.sorted().map { CollectionFilterChip.set($0) }
        result += languages.sorted().map { CollectionFilterChip.language($0) }
        if let finish { result.append(.finish(finish)) }
        if minPrice != nil || maxPrice != nil { result.append(.price) }
        return result
    }
}

/// Text hledání odpovídá jménu (i v jazyce karty), typu nebo edici.
public func collectionMatchesQuery(_ entry: CardEntry, _ query: String) -> Bool {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return true }
    let card = entry.card
    return card.name.localizedStandardContains(text)
        || (card.printedName?.localizedStandardContains(text) ?? false)
        || card.typeLine.localizedStandardContains(text)
        || card.setName.localizedStandardContains(text)
        || card.set.caseInsensitiveCompare(text) == .orderedSame
}

/// Karty Sbírky po hledání, filtrech a řazení.
///
/// `price` je cena jednoho kusu konkrétního tisku a provedení (foil/nonfoil) v měně, ve které
/// se zadává cenové rozpětí. Karty bez ceny jsou při řazení podle ceny vždy na konci (od nejdražší
/// i od nejlevnější). Stejné hodnoty se řadí podle jména, pak podle pořadí ve Sbírce.
public func browseCollection(
    _ entries: [CardEntry], query: String = "", filters: CollectionFilters = CollectionFilters(),
    sort: CollectionSort = .newest, price: (CardEntry) -> Double?
) -> [CardEntry] {
    let rows = entries.enumerated().compactMap { offset, entry -> Row? in
        let value = price(entry)
        guard collectionMatchesQuery(entry, query), filters.matches(entry, price: value) else { return nil }
        return Row(entry: entry, offset: offset, price: value, name: entry.card.printedName ?? entry.card.name)
    }
    return rows.sorted { lhs, rhs in
        if let order = primaryOrder(lhs, rhs, sort) { return order }
        let names = lhs.name.localizedStandardCompare(rhs.name)
        if names != .orderedSame { return names == .orderedAscending }
        return lhs.offset < rhs.offset
    }
    .map(\.entry)
}

private struct Row {
    let entry: CardEntry
    let offset: Int
    let price: Double?
    let name: String
}

/// `true`/`false` když hlavní klíč rozhodne, `nil` při shodě.
private func primaryOrder(_ lhs: Row, _ rhs: Row, _ sort: CollectionSort) -> Bool? {
    switch sort {
    case .priceHigh, .priceLow:
        switch (lhs.price, rhs.price) {
        case let (left?, right?) where left != right: return sort == .priceHigh ? left > right : left < right
        case (.some, nil): return true
        case (nil, .some): return false
        default: return nil
        }
    case .nameAscending, .nameDescending:
        let order = lhs.name.localizedStandardCompare(rhs.name)
        guard order != .orderedSame else { return nil }
        return (order == .orderedAscending) == (sort == .nameAscending)
    case .newest, .oldest:
        // Bez data na konci, v pořadí ve Sbírce (jako dřív „Naposledy přidané“).
        switch (lhs.entry.addedAt, rhs.entry.addedAt) {
        case let (left?, right?) where left != right: return sort == .newest ? left > right : left < right
        case (.some, nil): return true
        case (nil, .some): return false
        default: return lhs.offset == rhs.offset ? nil : lhs.offset < rhs.offset
        }
    }
}

/// Edice ve Sbírce pro nabídku filtru: kód a název, podle názvu.
public func collectionSets(_ entries: [CardEntry]) -> [(code: String, name: String)] {
    var names: [String: String] = [:]
    for entry in entries {
        let code = entry.card.set.lowercased()
        guard !code.isEmpty else { continue }
        if names[code]?.isEmpty ?? true { names[code] = entry.card.setName }
    }
    return names.map { (code: $0.key, name: $0.value.isEmpty ? $0.key.uppercased() : $0.value) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// Jazyky ve Sbírce pro nabídku filtru (kódy), angličtina první.
public func collectionLanguages(_ entries: [CardEntry]) -> [String] {
    Set(entries.map { $0.card.lang.lowercased() }).sorted { lhs, rhs in
        lhs == "en" ? rhs != "en" : rhs == "en" ? false : lhs < rhs
    }
}

/// Změní tisk (edici, číslo, jazyk) nebo provedení jednoho řádku Sbírky. Počet, datum přidání,
/// šanon a ostatní pole řádku zůstanou. Když už řádek s novým tiskem a provedením je, kusy se
/// k němu přičtou (jeden fyzický kus se nezapíše dvakrát). Starý klíč pak zmizí a `recordDeletions`
/// ho zapíše jako smazaný, takže ho synchronizace nevrátí.
public func changeEntryPrinting(_ list: [CardEntry], key: String, to card: CardPrinting, finish: Finish) -> [CardEntry] {
    guard let index = list.firstIndex(where: { $0.key == key }) else { return list }
    let newKey = entryKey(card.id, finish)
    var result = list
    if newKey == key {
        result[index].card = card
        return result
    }
    if let target = result.firstIndex(where: { $0.key == newKey }) {
        result[target].quantity += result[index].quantity
        result[target].card = card
        result.remove(at: index)
        return result
    }
    result[index].key = newKey
    result[index].card = card
    result[index].finish = finish
    return result
}
