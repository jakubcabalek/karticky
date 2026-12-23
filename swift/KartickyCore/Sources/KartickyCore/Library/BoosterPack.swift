import Foundation

// Složení boosterů (`booster-packs-v1.deflate`, `scripts/booster-odds/build.py --packs`): z kterých
// listů a kolik karet se do boosteru dává. Otevírání boosteru z něj nanečisto otevře tisíce
// boosterů a porovná s nimi ten skutečný.

/// Jedna verze karty v boosteru: tisk (edice a číslo) a foil.
public struct BoosterVersion: Hashable, Sendable {
    /// Kód edice malými písmeny, jako ho píše Scryfall.
    public var set: String
    public var collectorNumber: String
    public var foil: Bool

    public init(set: String, collectorNumber: String, foil: Bool) {
        self.set = set.lowercased()
        self.collectorNumber = collectorNumber
        self.foil = foil
    }
}

/// Jeden druh boosteru: varianty obsahu s vahou a listy, ze kterých se karty tahají.
public struct BoosterPack: Hashable, Sendable {
    public struct Sheet: Hashable, Sendable {
        public var versions: [BoosterVersion]
        public var weights: [Double]
        /// Součet vah; když je vyšší než váhy známých karet, zbytek jsou karty, které neznáme.
        public var total: Double
    }

    public struct Variant: Hashable, Sendable {
        public var weight: Double
        /// Pořadí listu a kolik karet se z něj bere.
        public var picks: [Pick]
    }

    public struct Pick: Hashable, Sendable {
        public var sheet: Int
        public var count: Int
    }

    public var variants: [Variant]
    public var sheets: [Sheet]

    init?(json: JSONValue) {
        var sheets: [Sheet] = []
        for item in json["s"]?.arrayValue ?? [] {
            guard let parts = item.arrayValue, parts.count == 3, let total = parts[1].numberValue else { return nil }
            var sheet = Sheet(versions: [], weights: [], total: total)
            for group in parts[2].arrayValue ?? [] {
                guard let fields = group.arrayValue, fields.count == 3, let weight = fields[0].numberValue, weight > 0,
                      let set = fields[1].stringValue, let numbers = fields[2].stringValue else { return nil }
                for number in numbers.split(separator: " ") {
                    sheet.versions.append(BoosterVersion(set: set, collectorNumber: String(number), foil: parts[0].numberValue == 1))
                    sheet.weights.append(weight)
                }
            }
            sheet.total = max(total, sheet.weights.reduce(0, +))
            sheets.append(sheet)
        }
        var variants: [Variant] = []
        for item in json["v"]?.arrayValue ?? [] {
            guard let parts = item.arrayValue, parts.count == 2, let weight = parts[0].numberValue, weight > 0 else { return nil }
            let picks = (parts[1].arrayValue ?? []).compactMap { pick -> Pick? in
                guard let fields = pick.arrayValue, fields.count == 2, let sheet = fields[0].numberValue.map({ Int($0) }),
                      let count = fields[1].numberValue.map({ Int($0) }), sheets.indices.contains(sheet), count > 0 else { return nil }
                return Pick(sheet: sheet, count: count)
            }
            variants.append(Variant(weight: weight, picks: picks))
        }
        guard !variants.isEmpty else { return nil }
        self.variants = variants
        self.sheets = sheets
    }

    /// Kolik karet v boosteru je (u nejčastější varianty; bez tokenů a reklam).
    public var cardCount: Int {
        let best = variants.max { $0.weight < $1.weight }
        return best?.picks.reduce(0) { $0 + $1.count } ?? 0
    }

    /// Všechny tisky, které v boosteru můžou být (foil a nefoil jednou): na ně se ptá na ceny.
    public var printings: [CardIdentifier] {
        var seen = Set<BoosterVersion>()
        return sheets.flatMap(\.versions).compactMap { version in
            let key = BoosterVersion(set: version.set, collectorNumber: version.collectorNumber, foil: false)
            return seen.insert(key).inserted ? .setNumber(set: version.set, number: version.collectorNumber) : nil
        }
    }

    /// Průměr přes všechny karty boosteru: součet `value` jedné karty × kolik jich v boosteru průměrně je.
    private func expected(_ value: (BoosterVersion) -> Double) -> Double {
        let sheetValues = sheets.map { sheet in
            sheet.total > 0 ? zip(sheet.versions, sheet.weights).reduce(0) { $0 + value($1.0) * $1.1 } / sheet.total : 0
        }
        let weight = variants.reduce(0) { $0 + $1.weight }
        return variants.reduce(0) { sum, variant in
            sum + variant.weight / weight * variant.picks.reduce(0) { $0 + Double($1.count) * sheetValues[$1.sheet] }
        }
    }

    /// Průměrná cena karet v jednom boosteru.
    public func averageValue(_ prices: BoosterPrices, _ currency: PriceCurrency) -> Double {
        expected { prices.price($0, currency) ?? 0 }
    }

    /// Jaký díl karet průměrného boosteru v cenách známe (0–1). Když moc chybí, srovnání by lhalo.
    public func coverage(_ prices: BoosterPrices) -> Double {
        let size = variants.reduce(0) { $0 + $1.weight * Double($1.picks.reduce(0) { $0 + $1.count }) }
            / variants.reduce(0) { $0 + $1.weight }
        return size > 0 ? expected { prices.knows($0) ? 1 : 0 } / size : 0
    }

    /// Ceny `count` nanečisto otevřených boosterů, seřazené od nejlevnějšího. Stejná karta se z jednoho
    /// listu v boosteru neopakuje (jako ve skutečném), dokud je z čeho brát.
    public func simulate<G: RandomNumberGenerator>(
        _ count: Int, prices: BoosterPrices, currency: PriceCurrency, using generator: inout G
    ) -> [Double] {
        let tables = sheets.map { sheet in
            var sum = 0.0
            return (
                cumulative: sheet.weights.map { weight -> Double in
                    sum += weight
                    return sum
                },
                values: sheet.versions.map { prices.price($0, currency) ?? 0 }
            )
        }
        let variantWeight = variants.reduce(0) { $0 + $1.weight }
        var result: [Double] = []
        result.reserveCapacity(count)
        var drawn: [Int] = []
        for _ in 0..<count {
            var roll = Double.random(in: 0..<variantWeight, using: &generator)
            let variant = variants.first {
                roll -= $0.weight
                return roll < 0
            } ?? variants[variants.count - 1]
            var value = 0.0
            for pick in variant.picks {
                let table = tables[pick.sheet]
                drawn.removeAll(keepingCapacity: true)
                for _ in 0..<pick.count {
                    var index = 0
                    for _ in 0..<20 {
                        index = Self.search(table.cumulative, Double.random(in: 0..<sheets[pick.sheet].total, using: &generator))
                        if drawn.count >= table.values.count || !drawn.contains(index) { break }
                    }
                    drawn.append(index)
                    if index < table.values.count { value += table.values[index] }
                }
            }
            result.append(value)
        }
        return result.sorted()
    }

    /// První pozice, kde je součet vah větší než `value` (počet prvků = karta, kterou neznáme).
    private static func search(_ cumulative: [Double], _ value: Double) -> Int {
        var low = 0, high = cumulative.count
        while low < high {
            let middle = (low + high) / 2
            if cumulative[middle] > value { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

/// Index složení všech boosterů; jednotlivý booster se rozebere až při dotazu.
public struct BoosterPackIndex: Sendable {
    private let file: KeyedLinesFile

    /// Rozbalený soubor. nil = neznámý formát.
    public init?(data: Data) {
        guard let file = KeyedLinesFile(data: data) else { return nil }
        self.file = file
    }

    public func pack(set: String, booster: String) -> BoosterPack? {
        file.value("\(set.uppercased())/\(booster)").flatMap(BoosterPack.init(json:))
    }
}

/// Ceny tisků jednoho boosteru ze Scryfallu (`edice/číslo` → ceny). Ukládá se na den do mezipaměti.
public struct BoosterPrices: Codable, Hashable, Sendable {
    private var cards: [String: JSONValue]

    public init(_ found: [CardPrinting]) {
        cards = [:]
        for card in found { cards[Self.key(card.set, card.collectorNumber)] = card.prices.json }
    }

    private static func key(_ set: String, _ number: String) -> String { "\(set.lowercased())/\(number)" }

    /// Scryfall tisk zná (cenu mít nemusí, třeba nejlevnější foily ji nemají).
    public func knows(_ version: BoosterVersion) -> Bool { cards[Self.key(version.set, version.collectorNumber)] != nil }

    public func price(_ version: BoosterVersion, _ currency: PriceCurrency) -> Double? {
        cards[Self.key(version.set, version.collectorNumber)].flatMap { CardPrices(json: $0).price(foil: version.foil, currency) }
    }
}

extension CardPrices {
    func price(foil: Bool, _ currency: PriceCurrency) -> Double? {
        switch currency {
        case .eur: foil ? eurFoil : eur
        case .usd: foil ? usdFoil : usd
        }
    }
}
