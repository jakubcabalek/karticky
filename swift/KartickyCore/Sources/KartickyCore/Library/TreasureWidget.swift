import Foundation

// Widget „Hodnota pokladu“ na ploše: aplikace po každé obnově cen a změně sbírky zapíše malý
// JSON do sdíleného kontejneru (App Group), widget ho jen čte a vykreslí. Texty jsou už
// naformátované v měně, kterou si uživatel zvolil v Nastavení.

/// Co widget ukazuje.
public struct TreasureSnapshot: Hashable, Sendable, Codable {
    /// „1 234,50 €“ nebo „30 012 Kč“.
    public var value: String
    /// „+12,30 €“, nil když ještě není s čím srovnávat.
    public var change: String?
    /// 1 zdražilo, −1 zlevnilo, 0 beze změny.
    public var direction: Int
    /// „za týden“, „za 3 dny“…
    public var period: String?
    /// Hodnota sbírky za 30 dní, nejstarší první (jen pro tvar grafu).
    public var points: [Double]
    public var cards: Int
    public var updatedAt: Date

    public init(
        value: String, change: String?, direction: Int, period: String?, points: [Double], cards: Int, updatedAt: Date
    ) {
        self.value = value
        self.change = change
        self.direction = direction
        self.period = period
        self.points = points
        self.cards = cards
        self.updatedAt = updatedAt
    }

    public static let appGroup = "group.com.jakubcabalek.karticky"
    public static let fileName = "treasure.json"

    /// Soubor ve sdíleném kontejneru, nil když aplikace App Group nemá.
    /// Sdílené kontejnery jsou jen na platformách Apple; `swift test` na Linuxu (CI) je nemá.
    public static var fileURL: URL? {
        #if canImport(Darwin)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
        #else
        return nil
        #endif
    }

    public static func load() -> TreasureSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TreasureSnapshot.self, from: data)
    }

    /// Zapíše soubor; vrací true, když se změnil (jen tehdy má smysl překreslit widget).
    @discardableResult
    public func save() -> Bool {
        guard let url = Self.fileURL else { return false }
        if let old = Self.load(), old.withoutDate == withoutDate { return false }
        guard let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    private var withoutDate: TreasureSnapshot {
        var copy = self
        copy.updatedAt = .distantPast
        return copy
    }

    /// Ukázka pro galerii widgetů a náhledy.
    public static let placeholder = TreasureSnapshot(
        value: "1 284,60\u{00A0}€", change: "+23,40\u{00A0}€", direction: 1, period: "za týden",
        points: [1180, 1192, 1175, 1201, 1214, 1208, 1230, 1226, 1245, 1251, 1262, 1259, 1284.6],
        cards: 214, updatedAt: Date(timeIntervalSince1970: 1_796_810_400)
    )
}
