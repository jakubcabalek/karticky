import Foundation

// Otevírání boosteru: z naskenovaných karet pozná, který booster to je, jakou měla každá karta
// šanci, a na konci řekne, jaké jsi měl štěstí. Skenování samo je `ScanBatch`.

/// Který booster se otevírá (edice a druh podle MTGJSON).
public struct BoosterKind: Hashable, Sendable, Codable, Identifiable {
    public var set: String
    public var setName: String
    public var booster: String

    public var id: String { "\(set)/\(booster)" }
    public var label: String { BoosterOdds.label(booster) }

    public init(set: String, setName: String, booster: String) {
        self.set = set
        self.setName = setName
        self.booster = booster
    }
}

/// Jak velká událost karta je; podle toho ji obrazovka odhalí.
public enum BoosterReveal: Int, Comparable, Sendable {
    /// Běžná karta: jen jméno a cena.
    case plain
    /// Stojí za povšimnutí.
    case nice
    /// Trefa: karta sama zaplatí průměrný booster nejmíň dvakrát.
    case hit

    public static func < (lhs: BoosterReveal, rhs: BoosterReveal) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Srovnání s ostatními boostery stejného druhu.
public struct BoosterLuck: Hashable, Sendable {
    /// Jaký díl boosterů má nižší cenu (0–1).
    public var better: Double
    /// Průměrná cena karet v boosteru.
    public var average: Double

    public init(better: Double, average: Double) {
        self.better = better
        self.average = average
    }

    /// „96“; nikdy 100, vždycky jde mít větší štěstí.
    public var percent: Int { min(99, max(0, Int((better * 100).rounded(.down)))) }

    /// `simulated` seřazené od nejlevnějšího (`BoosterPack.simulate`).
    public init?(value: Double, simulated: [Double], average: Double) {
        guard !simulated.isEmpty else { return nil }
        // Půl haléře: součet stejných karet v jiném pořadí se liší jen zaokrouhlením.
        let below = simulated.firstIndex { $0 > value - 0.005 } ?? simulated.count
        self.init(better: Double(below) / Double(simulated.count), average: average)
    }
}

public enum BoosterOpening {
    /// Boostery, ze kterých můžou naskenované karty být, nejpravděpodobnější první. Druh, který některou
    /// kartu neobsahuje, nevypadne (sken může splést edici), jen klesne.
    public static func candidates(_ cards: [ScanItem], chances: (String) -> [BoosterChance]) -> [BoosterKind] {
        /// Šance u karty, která v boosteru být nemá.
        let missing = log(1e-7)
        var kinds: [String: (kind: BoosterKind, released: String, score: Double)] = [:]
        for item in cards {
            guard let oracleId = item.card.oracleId else { continue }
            for chance in chances(oracleId) {
                // Tisk musí sedět: stejná karta bývá v boosterech mnoha edic.
                let printings = chance.versions.filter { matches($0, item.card) }
                guard !printings.isEmpty else { continue }
                let probability = printings.filter { $0.foil == (item.finish == .foil) }.map(\.chance).max()
                    // Foil kamera nepozná: verze jen v opačném provedení je pořád dobrá stopa.
                    ?? (printings.map(\.chance).max() ?? 0) / 10
                let kind = BoosterKind(set: chance.set, setName: chance.setName, booster: chance.booster)
                kinds[kind.id, default: (kind, chance.released, 0)].score += log(max(probability, 1e-7)) - missing
            }
        }
        return kinds.values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.released != $1.released { return $0.released > $1.released }
            return $0.kind.id < $1.kind.id
        }.map(\.kind)
    }

    /// Šance, že v jednom boosteru bude právě tahle verze (tisk a provedení). nil = v boosteru být nemá.
    public static func chance(of item: ScanItem, in kind: BoosterKind, chances: [BoosterChance]) -> Double? {
        chances.first { $0.id == kind.id }?.versions
            .first { matches($0, item.card) && $0.foil == (item.finish == .foil) }?.chance
    }

    /// Provedení, které z boosteru vychází jednoznačně: tisk v něm je jen jako foil, nebo jen bez něj.
    public static func onlyFinish(of card: CardPrinting, in kind: BoosterKind, chances: [BoosterChance]) -> Finish? {
        let foils = Set((chances.first { $0.id == kind.id }?.versions ?? []).filter { matches($0, card) }.map(\.foil))
        guard foils.count == 1, let foil = foils.first else { return nil }
        return foil ? .foil : .nonfoil
    }

    private static func matches(_ version: BoosterVersionChance, _ card: CardPrinting) -> Bool {
        version.set.lowercased() == card.set.lowercased() && version.collectorNumber == card.collectorNumber
    }

    /// Cena jednoho kusu. Tisky v jiném jazyce Scryfall často necení, pak platí cena anglického.
    public static func price(_ item: ScanItem, _ currency: PriceCurrency, prices: BoosterPrices?) -> Double? {
        item.card.prices.price(foil: item.finish == .foil, currency)
            ?? prices?.price(
                BoosterVersion(set: item.card.set, collectorNumber: item.card.collectorNumber, foil: item.finish == .foil), currency
            )
    }

    /// Cena všech karet (bez těch, které cenu nemají).
    public static func value(_ items: [ScanItem], _ currency: PriceCurrency, prices: BoosterPrices?) -> Double {
        items.reduce(0) { $0 + (price($1, currency, prices: prices) ?? 0) * Double($1.quantity) }
    }

    /// Jak kartu odhalit. Bez známého průměru boosteru rozhodují pevné hranice.
    public static func reveal(price: Double?, rarity: String, average: Double?) -> BoosterReveal {
        let price = price ?? 0
        if price >= max(5, 2 * (average ?? 2.5)) { return .hit }
        if price >= 1 || rarity == "mythic" { return .nice }
        return .plain
    }

    /// Titulek na konci.
    public static func verdict(_ luck: BoosterLuck) -> String {
        switch luck.percent {
        case 95...: "Tohle je trefa"
        case 75...: "Nadprůměrný booster"
        case 40...: "Běžný booster"
        case 15...: "Mohlo to být lepší"
        default: "Tentokrát nic"
        }
    }
}
