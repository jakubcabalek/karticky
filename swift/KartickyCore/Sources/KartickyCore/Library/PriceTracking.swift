import Foundation

// Sledování ceny sbírky: koruny podle kurzu ČNB, historie hodnoty (graf za 30 dní, změna za týden),
// pohyby cen jednotlivých karet, cílová cena na seznamu Chci a ceny z českých e-shopů.
// Ceny v knihovně zůstávají v eurech/dolarech jako ze Scryfallu (kompatibilita s Expo aplikací),
// koruny se počítají až při zobrazení.

// MARK: - Koruny

/// Denní kurz ČNB: kolik korun stojí 1 EUR a 1 USD.
public struct ExchangeRates: Hashable, Sendable, Codable {
    /// Den, pro který kurz platí („2026-12-09“).
    public var date: String
    public var eur: Double
    public var usd: Double

    public init(date: String, eur: Double, usd: Double) {
        self.date = date
        self.eur = eur
        self.usd = usd
    }

    /// Kurz pro případ, že ČNB ještě nikdy neodpověděla (první spuštění offline).
    public static let fallback = ExchangeRates(date: "", eur: 24.5, usd: 22.6)

    public func perUnit(_ currency: PriceCurrency) -> Double {
        switch currency {
        case .eur: eur
        case .usd: usd
        }
    }
}

/// Text `denni_kurz.txt` z ČNB:
/// ```
/// 09.12.2026 #238
/// země|měna|množství|kód|kurz
/// EMU|euro|1|EUR|24,305
/// USA|dolar|1|USD|20,876
/// ```
/// Kurz se dělí množstvím (u některých měn je za 100 jednotek). Bez EUR nebo USD → nil.
public func parseCnbRates(_ text: String) -> ExchangeRates? {
    let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let header = lines.first else { return nil }
    let dateParts = header.split(separator: " ").first?.split(separator: ".") ?? []
    guard dateParts.count == 3, let day = Int(dateParts[0]), let month = Int(dateParts[1]), let year = Int(dateParts[2])
    else { return nil }
    var perUnit: [String: Double] = [:]
    for line in lines.dropFirst() {
        let fields = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 5,
              let amount = Double(fields[2]), amount > 0,
              let rate = Double(fields[4].replacingOccurrences(of: ",", with: ".")), rate > 0
        else { continue }
        perUnit[fields[3].uppercased()] = rate / amount
    }
    guard let eur = perUnit["EUR"], let usd = perUnit["USD"] else { return nil }
    return ExchangeRates(date: String(format: "%04d-%02d-%02d", year, month, day), eur: eur, usd: usd)
}

public func toCzk(_ value: Double, _ currency: PriceCurrency, _ rates: ExchangeRates) -> Double {
    value * rates.perUnit(currency)
}

/// Koruny bez haléřů jako `Intl.NumberFormat('cs-CZ', { currency: 'CZK', maximumFractionDigits: 0 })`:
/// „48 210 Kč“ s pevnými mezerami, polovina od nuly. Ceny pod 10 Kč s jedním desetinným místem
/// by v aplikaci rušily, karta za 0,10 € je prostě „2 Kč“ (pod 0,50 Kč „méně než 1 Kč“ nemá smysl řešit).
public func formatCzk(_ value: Double) -> String {
    let space = "\u{00A0}"
    guard value.isFinite else { return "–" + space + "Kč" }
    let crowns = Int((abs(value) + 0.5).rounded(.down))
    let whole = String(crowns)
    var grouped = ""
    for (index, digit) in whole.enumerated() {
        if index > 0, (whole.count - index) % 3 == 0 { grouped += space }
        grouped.append(digit)
    }
    return (value < 0 && crowns > 0 ? "-" : "") + grouped + space + "Kč"
}

/// Změna se znaménkem: „+1 240 Kč“, „−85 Kč“ (typografické minus), „0 Kč“.
public func formatCzkChange(_ value: Double) -> String {
    let text = formatCzk(abs(value))
    guard text != formatCzk(0) else { return text }
    return (value < 0 ? "\u{2212}" : "+") + text
}

// MARK: - Historie hodnoty sbírky

/// Hodnota sbírky v jeden den v eurech (Cardmarket) a od 9. 12. 2026 i v dolarech (TCGplayer).
/// U posledních dní i ceny jednotlivých řádků, aby šlo spočítat pohyb cen bez vlivu nově přidaných karet.
/// Dolarová pole jsou volitelná: starší uložená historie je nemá a načte se dál.
public struct ValueSnapshot: Hashable, Sendable, Codable {
    /// Den v Praze, „2026-12-09“.
    public var day: String
    public var total: Double
    public var cards: Int
    public var unpriced: Int
    /// Klíč řádku sbírky (`entryKey`) → cena jednoho kusu v EUR. Starší dny ho nemají.
    public var prices: [String: Double]?
    public var totalUsd: Double?
    public var unpricedUsd: Int?
    /// Jako `prices`, v USD.
    public var pricesUsd: [String: Double]?
    /// Klíč řádku seznamu Chci → cena v EUR (Cardmarket, podle ní se hlídá cílová cena). Od 9. 12. 2026.
    public var wishPrices: [String: Double]?

    public init(
        day: String, total: Double, cards: Int, unpriced: Int, prices: [String: Double]? = nil,
        totalUsd: Double? = nil, unpricedUsd: Int? = nil, pricesUsd: [String: Double]? = nil,
        wishPrices: [String: Double]? = nil
    ) {
        self.day = day
        self.total = total
        self.cards = cards
        self.unpriced = unpriced
        self.prices = prices
        self.totalUsd = totalUsd
        self.unpricedUsd = unpricedUsd
        self.pricesUsd = pricesUsd
        self.wishPrices = wishPrices
    }

    /// Součet v dané měně, nil když ho den nemá (dolary před 9. 12. 2026).
    public func total(_ currency: PriceCurrency) -> Double? {
        currency == .eur ? total : totalUsd
    }

    public func unpriced(_ currency: PriceCurrency) -> Int? {
        currency == .eur ? unpriced : unpricedUsd
    }

    public func prices(_ currency: PriceCurrency) -> [String: Double]? {
        currency == .eur ? prices : pricesUsd
    }
}

/// Bod grafu hodnoty sbírky v jedné měně.
public struct ValuePoint: Hashable, Sendable {
    public var day: String
    public var total: Double
    public var unpriced: Int

    public init(day: String, total: Double, unpriced: Int) {
        self.day = day
        self.total = total
        self.unpriced = unpriced
    }
}

/// Historie hodnoty sbírky, nejstarší den první. Ukládá se jen na zařízení (ne do účtu).
public struct PriceHistory: Hashable, Sendable, Codable {
    public var snapshots: [ValueSnapshot]

    public init(snapshots: [ValueSnapshot] = []) {
        self.snapshots = snapshots
    }

    /// Ceny jednotlivých karet se drží 40 dní, ceny karet z Chci 120 dní, součty rok a kousek.
    static let pricesDays = 40
    static let wishDays = 120
    static let totalsDays = 400
}

/// Den v Praze pro okamžik (historie se počítá po českých dnech).
public func pragueDay(_ date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .gmt
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// Počet dní mezi dvěma dny „rrrr-mm-dd“ (`to` − `from`), nil u nesmyslu.
public func daysBetween(_ from: String, _ to: String) -> Int? {
    guard let start = dayNumber(from), let end = dayNumber(to) else { return nil }
    return end - start
}

/// Den → pořadové číslo dne (proleptický gregoriánský kalendář), bez časových pásem.
func dayNumber(_ day: String) -> Int? {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
    // Algoritmus „days from civil“ (H. Hinnant).
    let year = parts[1] <= 2 ? parts[0] - 1 : parts[0]
    let era = (year >= 0 ? year : year - 399) / 400
    let yearOfEra = year - era * 400
    let month = parts[1]
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + parts[2] - 1
    let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    return era * 146_097 + dayOfEra - 719_468
}

/// Zapíše dnešní hodnotu sbírky a ceny karet ze seznamu Chci (stejný den se přepíše) a odřízne stará data.
public func recordSnapshot(
    _ history: PriceHistory, _ collection: [CardEntry], wishlist: [CardEntry] = [], day: String
) -> PriceHistory {
    let eur = listValue(collection, .eur)
    let usd = listValue(collection, .usd)
    let today = ValueSnapshot(
        day: day, total: eur.total, cards: totalCards(collection), unpriced: eur.unpriced, prices: entryPrices(collection, .eur),
        totalUsd: usd.total, unpricedUsd: usd.unpriced, pricesUsd: entryPrices(collection, .usd),
        wishPrices: wishlist.isEmpty ? nil : entryPrices(wishlist, .eur)
    )
    var snapshots = history.snapshots.filter { $0.day != day && (daysBetween($0.day, day) ?? -1) >= 0 }
    snapshots.append(today)
    snapshots.sort { $0.day < $1.day }
    snapshots = snapshots.compactMap { snapshot in
        guard let age = daysBetween(snapshot.day, day), age <= PriceHistory.totalsDays else { return nil }
        var kept = snapshot
        if age > PriceHistory.pricesDays {
            kept.prices = nil
            kept.pricesUsd = nil
        }
        if age > PriceHistory.wishDays { kept.wishPrices = nil }
        return kept
    }
    return PriceHistory(snapshots: snapshots)
}

/// Klíč řádku → cena jednoho kusu (řádky bez ceny chybí).
private func entryPrices(_ collection: [CardEntry], _ currency: PriceCurrency) -> [String: Double] {
    var prices: [String: Double] = [:]
    for entry in collection {
        if let price = entryPrice(entry, currency) { prices[entry.key] = price }
    }
    return prices
}

/// Pohyb ceny jedné karty ve sbírce za období (všechny kusy dohromady, v měně výpočtu).
public struct CardMove: Hashable, Sendable {
    public var entry: CardEntry
    public var before: Double
    public var now: Double
    /// (now − before) × počet kusů.
    public var change: Double
}

/// Změna hodnoty sbírky jen kvůli cenám (nové a smazané karty se nepočítají).
public struct ValueChange: Hashable, Sendable {
    /// Součet změn v měně výpočtu.
    public var change: Double
    /// Od kterého dne se počítá a kolik dní to je (7, nebo méně, když historie ještě není týden stará).
    public var since: String
    public var days: Int
    /// Karty, které se pohnuly, největší pohyb (oběma směry) první.
    public var moves: [CardMove]
}

/// Změna za posledních `days` dní: srovnání se snímkem z doby před `days` dny (nebo nejstarším
/// mladším, když historie tak daleko nesahá). Nil, když není žádný starší den s cenami karet.
public func valueChange(
    _ history: PriceHistory, _ collection: [CardEntry], today: String, days: Int = 7, currency: PriceCurrency = .eur
) -> ValueChange? {
    let older = history.snapshots.filter { snapshot in
        guard snapshot.prices(currency) != nil, let age = daysBetween(snapshot.day, today) else { return false }
        return age >= 1
    }
    let base = older.last { (daysBetween($0.day, today) ?? 0) >= days } ?? older.first
    guard let base, let before = base.prices(currency), let age = daysBetween(base.day, today) else { return nil }
    var total = 0.0
    var moves: [CardMove] = []
    for entry in collection {
        guard let then = before[entry.key], let now = entryPrice(entry, currency) else { continue }
        let change = (now - then) * Double(entry.quantity)
        total += change
        if abs(change) >= 0.005 { moves.append(CardMove(entry: entry, before: then, now: now, change: change)) }
    }
    moves.sort { abs($0.change) > abs($1.change) }
    return ValueChange(change: roundCents(total), since: base.day, days: age, moves: moves)
}

/// Body grafu: hodnota sbírky v měně za posledních `days` dní (včetně dneška), nejstarší první.
/// Dny bez součtu v té měně (dolary před 9. 12. 2026) se vynechají.
public func valuePoints(_ history: PriceHistory, today: String, days: Int = 30, currency: PriceCurrency = .eur) -> [ValuePoint] {
    history.snapshots.compactMap { snapshot in
        guard let age = daysBetween(snapshot.day, today), age >= 0, age < days,
              let total = snapshot.total(currency)
        else { return nil }
        return ValuePoint(day: snapshot.day, total: total, unpriced: snapshot.unpriced(currency) ?? 0)
    }
}

// MARK: - Hlídání ceny na seznamu Chci

/// Vývoj ceny karty ze seznamu Chci (EUR, Cardmarket) za posledních `days` dní, nejstarší první.
public func wishPriceHistory(_ history: PriceHistory, key: String, today: String, days: Int = 30) -> [ValuePoint] {
    history.snapshots.compactMap { snapshot in
        guard let age = daysBetween(snapshot.day, today), age >= 0, age < days,
              let price = snapshot.wishPrices?[key] else { return nil }
        return ValuePoint(day: snapshot.day, total: price, unpriced: 0)
    }
}

/// Karty, které po obnově cen nově stojí cílovou cenu nebo méně (předtím ne): o těch dáme vědět.
public func newPriceAlerts(before: [CardEntry], after: [CardEntry]) -> [PriceAlert] {
    let alerting = Set(priceAlerts(before).map(\.entry.key))
    return priceAlerts(after).filter { !alerting.contains($0.entry.key) }
}

/// Co uživatel napsal do pole cílové ceny.
public enum TargetPriceInput: Hashable, Sendable {
    /// Prázdné pole: cena se nehlídá.
    case empty
    case value(Double)
    /// Nedá se přečíst jako kladná cena („abc“, „1,2,3“, „0“): neukládat, ukázat chybu.
    case invalid
}

/// „12,5“, „12.50 €“, „300 Kč“, „1 200“ → číslo. Měna v textu se ignoruje, rozhoduje,
/// v čem je pole (Kč nebo EUR). Nejvýš dvě desetinná místa.
public func parseTargetPrice(_ text: String) -> TargetPriceInput {
    var cleaned = text.lowercased()
    for unit in ["kč", "kc", "czk", "eur", "€"] { cleaned = cleaned.replacingOccurrences(of: unit, with: "") }
    cleaned = cleaned.filter { !$0.isWhitespace }
    guard !cleaned.isEmpty else { return .empty }
    cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
    guard cleaned.wholeMatch(of: /[0-9]+(\.[0-9]{0,2})?|\.[0-9]{1,2}/) != nil,
          let value = Double(cleaned), value.isFinite, value > 0
    else { return .invalid }
    return .value(value)
}

// MARK: - Ceny v českých e-shopech

/// Odpověď `GET /api/shop-prices?name=…` (functions/api/shop-prices.js).
public struct ShopPrices: Hashable, Sendable, Decodable {
    public var name: String
    public var shops: [ShopResult]

    public init(name: String, shops: [ShopResult]) {
        self.name = name
        self.shops = shops
    }
}

public struct ShopResult: Hashable, Sendable, Decodable, Identifiable {
    public enum Status: String, Sendable, Decodable {
        /// `link`: obchod se nestahuje, aplikace ukáže jen odkaz na jeho hledání.
        case ok, empty, error, link
    }

    public var id: String
    public var name: String
    public var searchUrl: URL?
    public var status: Status
    public var offers: [ShopOffer]

    public init(id: String, name: String, searchUrl: URL?, status: Status, offers: [ShopOffer]) {
        self.id = id
        self.name = name
        self.searchUrl = searchUrl
        self.status = status
        self.offers = offers
    }

    enum CodingKeys: String, CodingKey { case id, name, searchUrl, status, offers }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        searchUrl = (try? container.decodeIfPresent(String.self, forKey: .searchUrl)).flatMap { $0.flatMap(URL.init(string:)) }
        status = (try? container.decodeIfPresent(Status.self, forKey: .status)) ?? .error
        offers = (try? container.decodeIfPresent([ShopOffer].self, forKey: .offers)) ?? []
    }
}

public struct ShopOffer: Hashable, Sendable, Decodable {
    public var title: String
    public var price: Double
    public var currency: String
    public var inStock: Bool
    public var url: URL?

    public init(title: String, price: Double, currency: String = "CZK", inStock: Bool, url: URL?) {
        self.title = title
        self.price = price
        self.currency = currency
        self.inStock = inStock
        self.url = url
    }

    enum CodingKeys: String, CodingKey { case title, price, currency, inStock, url }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        price = try container.decode(Double.self, forKey: .price)
        currency = try container.decodeIfPresent(String.self, forKey: .currency) ?? "CZK"
        inStock = try container.decodeIfPresent(Bool.self, forKey: .inStock) ?? true
        url = (try? container.decodeIfPresent(String.self, forKey: .url)).flatMap { $0.flatMap(URL.init(string:)) }
    }
}

/// Nejlevnější nabídka skladem v korunách napříč obchody (ta se zvýrazní zlatě).
public func cheapestOffer(_ shops: [ShopResult]) -> (shop: ShopResult, offer: ShopOffer)? {
    shops.flatMap { shop in shop.offers.map { (shop: shop, offer: $0) } }
        .filter { $0.offer.inStock && $0.offer.currency.uppercased() == "CZK" }
        .min { $0.offer.price < $1.offer.price }
}
