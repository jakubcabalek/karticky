import Foundation

// „Z jakých boosterů padá“: šance, že v jednom boosteru bude aspoň jeden kus karty. Data počítá
// jednou týdně workflow „Booster odds“ z MTGJSON (`scripts/booster-odds/build.py`) do souboru
// `booster-odds-v1.deflate` (release `booster-odds`). Soubor: řádek hlavičky s edicemi a pak
// „oracle id<TAB>JSON“ na kartu; JSON je pole `[edice, druh boosteru, šance, [[edice, číslo, foil, šance]]]`.

/// Jedna verze karty v boosteru (tisk a foil) a šance na ni v jednom boosteru.
public struct BoosterVersionChance: Hashable, Sendable {
    public var set: String
    public var collectorNumber: String
    public var foil: Bool
    public var chance: Double

    public init(set: String, collectorNumber: String, foil: Bool, chance: Double) {
        self.set = set
        self.collectorNumber = collectorNumber
        self.foil = foil
        self.chance = chance
    }
}

/// Jeden druh boosteru jedné edice: šance na kartu v jakékoli verzi a po verzích.
public struct BoosterChance: Hashable, Sendable, Identifiable {
    public var set: String
    public var setName: String
    public var released: String
    public var booster: String
    public var chance: Double
    public var versions: [BoosterVersionChance]

    public var id: String { "\(set)/\(booster)" }

    public init(set: String, setName: String, released: String, booster: String, chance: Double, versions: [BoosterVersionChance]) {
        self.set = set
        self.setName = setName
        self.released = released
        self.booster = booster
        self.chance = chance
        self.versions = versions
    }

    /// „Play booster“, „Collector booster“ … (MTGJSON: play, draft, set, collector, jumpstart, default …).
    public var boosterLabel: String { BoosterOdds.label(booster) }
}

/// Index šancí: drží rozbalený soubor (namapovaný z disku) a začátky řádků, karta se čte až při dotazu.
public struct BoosterOddsIndex: Sendable {
    private let file: KeyedLinesFile

    public var sets: [String: (name: String, released: String)] { file.sets }

    /// Rozbalený soubor (po `NSData.decompressed(.zlib)`). nil = neznámý formát.
    public init?(data: Data) {
        guard let file = KeyedLinesFile(data: data) else { return nil }
        self.file = file
    }

    public var cardCount: Int { file.count }

    /// Všechny boostery, ze kterých karta padá: nejnovější edice první, v edici od nejvyšší šance.
    public func chances(oracleId: String) -> [BoosterChance] {
        guard let value = file.value(oracleId) else { return [] }
        let chances = (value.arrayValue ?? []).compactMap { item -> BoosterChance? in
            guard let parts = item.arrayValue, parts.count >= 3,
                  let set = parts[0].stringValue, let booster = parts[1].stringValue,
                  let chance = parts[2].numberValue else { return nil }
            let versions = (parts.count > 3 ? parts[3].arrayValue ?? [] : []).compactMap { version -> BoosterVersionChance? in
                guard let fields = version.arrayValue, fields.count >= 4,
                      let vset = fields[0].stringValue, let number = fields[1].stringValue,
                      let vchance = fields[3].numberValue else { return nil }
                return BoosterVersionChance(set: vset, collectorNumber: number, foil: fields[2].numberValue == 1, chance: vchance)
            }
            let info = sets[set]
            return BoosterChance(
                set: set, setName: info?.name ?? set, released: info?.released ?? "", booster: booster,
                chance: chance, versions: versions
            )
        }
        return BoosterOdds.sorted(chances)
    }
}

/// Soubor z workflow „Booster odds“: řádek hlavičky s edicemi a pak „klíč<TAB>JSON“. Řádky se
/// rozeberou až při dotazu. Klíče zůstávají v souboru, v paměti je jen začátek každého řádku
/// (4 bajty) seřazený podle klíče, takže se hledá půlením.
struct KeyedLinesFile: Sendable {
    let sets: [String: (name: String, released: String)]
    private let text: Data
    /// Začátky řádků podle klíče; stejný klíč víckrát: v pořadí ze souboru, platí poslední.
    private let starts: [UInt32]

    private static let newline = UInt8(ascii: "\n"), tab = UInt8(ascii: "\t")

    init?(data: Data) {
        guard data.count <= Int(UInt32.max), let headerEnd = data.firstIndex(of: Self.newline),
              let header = try? JSONValue.parse(data[data.startIndex..<headerEnd]),
              header["version"]?.numberValue == 1 else { return nil }
        var sets: [String: (name: String, released: String)] = [:]
        for (code, value) in header["sets"]?.objectValue ?? [:] {
            let parts = value.arrayValue ?? []
            sets[code] = (parts.first?.stringValue ?? code, parts.dropFirst().first?.stringValue ?? "")
        }
        self.sets = sets
        text = data
        starts = data.withUnsafeBytes { bytes in
            var starts: [UInt32] = []
            var sorted = true
            var start = headerEnd + 1 - data.startIndex
            while start < bytes.count {
                var end = start
                var hasKey = false
                while end < bytes.count, bytes[end] != Self.newline {
                    if bytes[end] == Self.tab { hasKey = true }
                    end += 1
                }
                if hasKey {
                    if let last = starts.last, Self.key(bytes, start).lexicographicallyPrecedes(Self.key(bytes, Int(last))) { sorted = false }
                    starts.append(UInt32(start))
                }
                start = end + 1
            }
            // Workflow soubor řadí; pro jistotu se neseřazený seřadí tady.
            guard !sorted else { return starts }
            return starts.sorted { lhs, rhs in
                let left = Self.key(bytes, Int(lhs)), right = Self.key(bytes, Int(rhs))
                return left.elementsEqual(right) ? lhs < rhs : left.lexicographicallyPrecedes(right)
            }
        }
    }

    var count: Int { starts.count }

    /// Klíč řádku, který začíná na `start` (řádek tabulátor má).
    private static func key(_ bytes: UnsafeRawBufferPointer, _ start: Int) -> Slice<UnsafeRawBufferPointer> {
        var end = start
        while bytes[end] != tab { end += 1 }
        return bytes[start..<end]
    }

    func value(_ key: String) -> JSONValue? {
        let wanted = Array(key.utf8)
        let range = text.withUnsafeBytes { bytes -> Range<Int>? in
            // První řádek s větším klíčem; hledaný je těsně před ním.
            var low = 0, high = starts.count
            while low < high {
                let middle = (low + high) / 2
                if wanted.lexicographicallyPrecedes(Self.key(bytes, Int(starts[middle]))) { high = middle } else { low = middle + 1 }
            }
            guard low > 0 else { return nil }
            let found = Self.key(bytes, Int(starts[low - 1]))
            guard found.elementsEqual(wanted) else { return nil }
            var end = found.endIndex + 1
            while end < bytes.count, bytes[end] != Self.newline { end += 1 }
            return (found.endIndex + 1)..<end
        }
        guard let range else { return nil }
        return try? JSONValue.parse(text[(text.startIndex + range.lowerBound)..<(text.startIndex + range.upperBound)])
    }
}

public enum BoosterOdds {
    /// Adresa souboru v releasu (repozitář je veřejný, GitHub ho pošle bez přihlášení).
    public static let fileName = "booster-odds-v1.deflate"
    public static let url = URL(string: "https://github.com/jakubcabalek/karticky/releases/download/booster-odds/\(fileName)")
    /// Složení boosterů (`BoosterPackIndex`), ve stejném releasu.
    public static let packsFileName = "booster-packs-v1.deflate"
    public static let packsURL = URL(string: "https://github.com/jakubcabalek/karticky/releases/download/booster-odds/\(packsFileName)")

    /// Druh boosteru česky čitelně. Neznámé druhy: pomlčky na mezery, první písmeno velké.
    public static func label(_ booster: String) -> String {
        let known: [String: String] = [
            "play": "Play booster", "draft": "Draft booster", "set": "Set booster", "collector": "Collector booster",
            "jumpstart": "Jumpstart booster", "default": "Booster", "tournament": "Turnajový balíček",
            "prerelease": "Prerelease balíček", "box-topper": "Box topper", "beyond": "Beyond booster",
            "collector-special": "Speciální collector booster", "theme": "Tematický booster",
            "vip": "VIP edice", "mythic": "Mythic edice", "omega": "Omega booster", "premium": "Premium booster",
        ]
        if let label = known[booster] { return label }
        for (prefix, label) in known where booster.hasPrefix(prefix + "-") {
            let rest = booster.dropFirst(prefix.count + 1).replacingOccurrences(of: "-", with: " ")
            return "\(label) (\(rest))"
        }
        let spaced = booster.replacingOccurrences(of: "-", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// Nejnovější edice první; ve stejné edici napřed vyšší šance.
    public static func sorted(_ chances: [BoosterChance]) -> [BoosterChance] {
        chances.sorted {
            if $0.released != $1.released { return $0.released > $1.released }
            if $0.set != $1.set { return $0.set < $1.set }
            if $0.chance != $1.chance { return $0.chance > $1.chance }
            return $0.booster < $1.booster
        }
    }

    /// „1 z 85“: v kolika boosterech průměrně jeden kus. Nad 50 % jen procenta (nil).
    public static func oneIn(_ chance: Double) -> String? {
        guard chance > 0, chance < 0.5 else { return nil }
        let packs = 1 / chance
        let rounded = packs < 10 ? (packs * 10).rounded() / 10 : packs.rounded()
        return "1 z \(czechNumber(rounded))"
    }

    /// „1,2 %“, „0,04 %“, „100 %“.
    public static func percent(_ chance: Double) -> String {
        let value = max(0, min(1, chance)) * 100
        let digits = value >= 10 ? 0 : value >= 1 ? 1 : value >= 0.1 ? 2 : 3
        var text = String(format: "%.\(digits)f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        if text == "0" { text = value > 0 ? "<0,001" : "0" }
        return text.replacingOccurrences(of: ".", with: ",") + " %"
    }

    /// „1 z 85 boosterů (1,2 %)“ nebo „75 %“.
    public static func describe(_ chance: Double) -> String {
        guard let oneIn = oneIn(chance) else { return percent(chance) }
        return "\(oneIn) (\(percent(chance)))"
    }

    /// Kolik boosterů otevřít, aby karta padla aspoň jednou s pravděpodobností `confidence` (výchozí 90 %).
    public static func packsNeeded(_ chance: Double, confidence: Double = 0.9) -> Int? {
        guard chance > 0 else { return nil }
        if chance >= 1 { return 1 }
        return Int((log(1 - confidence) / log(1 - chance)).rounded(.up))
    }

    /// Co ukázat v seznamu Chci: nejvyšší šance z edic vydaných za poslední tři roky (ty se ještě prodávají),
    /// jinak z nejnovější edice. Vydané až po `today` (předprodej) se počítají taky.
    public static func highlight(_ chances: [BoosterChance], today: String) -> BoosterChance? {
        guard !chances.isEmpty else { return nil }
        let cutoff = threeYearsBefore(today)
        let recent = chances.filter { $0.released >= cutoff }
        let pool = recent.isEmpty ? chances.filter { $0.released == chances.map(\.released).max() } : recent
        return pool.max {
            if $0.chance != $1.chance { return $0.chance < $1.chance }
            return $0.released < $1.released
        }
    }

    static func threeYearsBefore(_ day: String) -> String {
        let parts = day.prefix(10).split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]) else { return "" }
        return "\(year - 3)-\(parts[1])-\(parts[2])"
    }

    public static func czechNumber(_ value: Double) -> String {
        if value == value.rounded() {
            let whole = Int(value)
            guard whole >= 1000 else { return String(whole) }
            var digits = String(whole)
            var groups: [String] = []
            while digits.count > 3 {
                groups.insert(String(digits.suffix(3)), at: 0)
                digits.removeLast(3)
            }
            groups.insert(digits, at: 0)
            return groups.joined(separator: "\u{00A0}")
        }
        return String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}
