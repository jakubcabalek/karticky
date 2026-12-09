import Foundation

// Doplňování edic (jako EchoMTG a Dragon Shield): kolik různých karet z edice mám a které chybí.
// Edice bere aplikace ze Scryfallu (`/sets`), karty jedné edice z `/cards/search?q=e:<kód>`.

/// Edice ze Scryfallu (`/sets`), jen to, co potřebujeme.
public struct CardSet: Hashable, Sendable, Identifiable {
    public var code: String
    public var name: String
    /// Počet karet v edici podle Scryfallu (včetně bonusových čísel nad základní sadou).
    public var cardCount: Int
    /// „2024-02-09“; řadí se jako text.
    public var releasedAt: String?
    /// expansion, core, masters, commander, promo, token, memorabilia …
    public var setType: String
    public var iconURL: URL?
    /// Nadřazená edice (např. tokeny a promo patří k hlavní).
    public var parentCode: String?

    public var id: String { code }

    public init(
        code: String, name: String, cardCount: Int, releasedAt: String? = nil, setType: String = "expansion",
        iconURL: URL? = nil, parentCode: String? = nil
    ) {
        self.code = code
        self.name = name
        self.cardCount = cardCount
        self.releasedAt = releasedAt
        self.setType = setType
        self.iconURL = iconURL
        self.parentCode = parentCode
    }
}

/// Edice z JSONu Scryfallu; bez kódu nic.
public func parseSet(_ raw: JSONValue) -> CardSet? {
    guard let object = raw.objectValue, let code = object["code"]?.stringValue, !code.isEmpty else { return nil }
    return CardSet(
        code: code.lowercased(), name: object["name"]?.stringValue ?? code.uppercased(),
        cardCount: Int(object["card_count"]?.numberValue ?? 0),
        releasedAt: object["released_at"]?.stringValue,
        setType: object["set_type"]?.stringValue ?? "",
        iconURL: object["icon_svg_uri"]?.stringValue.flatMap(URL.init(string:)),
        parentCode: object["parent_set_code"]?.stringValue?.lowercased()
    )
}

/// Druhy edic, které má smysl sbírat (bez tokenů, digitálních a memorabilií).
public let collectibleSetTypes: Set<String> = [
    "core", "expansion", "masters", "draft_innovation", "commander", "funny", "starter", "duel_deck",
    "from_the_vault", "spellbook", "premium_deck", "box", "masterpiece", "arsenal", "planechase", "archenemy"
]

/// Postup v jedné edici.
public struct SetProgress: Hashable, Sendable, Identifiable {
    public var cardSet: CardSet
    /// Různá sběratelská čísla z edice, která mám (jakýkoli jazyk a provedení).
    public var owned: Int
    /// Kusů z edice celkem (i duplikáty).
    public var copies: Int

    public var id: String { cardSet.code }

    /// 0…1; edice bez počtu karet = 0.
    public var fraction: Double {
        guard cardSet.cardCount > 0 else { return 0 }
        return min(1, Double(owned) / Double(cardSet.cardCount))
    }

    public var isComplete: Bool { cardSet.cardCount > 0 && owned >= cardSet.cardCount }
}

/// Edice, ze kterých něco mám, od nejvíc doplněné. Při stejném podílu novější dřív.
/// Edice, kterou Scryfall nezná (nebo ještě není načtená), se ukáže s počtem 0.
public func setProgress(_ collection: [CardEntry], sets: [CardSet]) -> [SetProgress] {
    var numbers: [String: Set<String>] = [:]
    var copies: [String: Int] = [:]
    var names: [String: String] = [:]
    for entry in collection {
        let code = entry.card.set.lowercased()
        guard !code.isEmpty else { continue }
        numbers[code, default: []].insert(entry.card.collectorNumber.lowercased())
        copies[code, default: 0] += entry.quantity
        names[code] = names[code] ?? entry.card.setName
    }
    let known = Dictionary(sets.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    return numbers.keys.map { code in
        let set = known[code] ?? CardSet(code: code, name: names[code].flatMap { $0.isEmpty ? nil : $0 } ?? code.uppercased(), cardCount: 0)
        return SetProgress(cardSet: set, owned: numbers[code]?.count ?? 0, copies: copies[code] ?? 0)
    }
    .sorted { lhs, rhs in
        if lhs.fraction != rhs.fraction { return lhs.fraction > rhs.fraction }
        if lhs.cardSet.releasedAt != rhs.cardSet.releasedAt { return (lhs.cardSet.releasedAt ?? "") > (rhs.cardSet.releasedAt ?? "") }
        return lhs.cardSet.code < rhs.cardSet.code
    }
}

/// Karty edice, které nemám (podle sběratelského čísla), v pořadí čísel jako v edici („2“ před „10“, „10a“ za „10“).
public func missingFromSet(_ setCards: [CardPrinting], _ collection: [CardEntry]) -> [CardPrinting] {
    guard let code = setCards.first?.set.lowercased() else { return [] }
    let owned = Set(collection.filter { $0.card.set.lowercased() == code }.map { $0.card.collectorNumber.lowercased() })
    var seen: Set<String> = []
    return setCards
        .filter { card in
            let number = card.collectorNumber.lowercased()
            return !owned.contains(number) && seen.insert(number).inserted
        }
        .sorted { compareCollectorNumbers($0.collectorNumber, $1.collectorNumber) }
}

/// „2“ < „10“ < „10a“ < „★1“: nejdřív číslo na začátku, pak zbytek textu; bez čísla na začátku na konec.
public func compareCollectorNumbers(_ lhs: String, _ rhs: String) -> Bool {
    func split(_ text: String) -> (Int, String) {
        let digits = text.prefix { $0.isNumber }
        return (Int(digits) ?? Int.max, text)
    }
    let left = split(lhs)
    let right = split(rhs)
    return left.0 != right.0 ? left.0 < right.0 : left.1 < right.1
}
