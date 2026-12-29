import Foundation
import Testing
@testable import KartickyCore

// Sledování ceny sbírky (PriceTracking.swift): nové funkce bez protějšku v TypeScriptu,
// proto vlastní testy místo fixture.

private func card(_ id: String, eur: Double?, foil: Double? = nil, usd: Double? = nil) -> CardPrinting {
    var prices: [String: JSONValue] = [:]
    if let eur { prices["eur"] = .number(eur) }
    if let usd { prices["usd"] = .number(usd) }
    if let foil { prices["eurFoil"] = .number(foil) }
    return CardPrinting(json: ["id": .string(id), "name": .string("Karta \(id)"), "prices": .object(prices)])
}

private func entry(_ id: String, eur: Double?, usd: Double? = nil, quantity: Int = 1, target: Double? = nil) -> CardEntry {
    CardEntry(
        key: entryKey(id, .nonfoil), card: card(id, eur: eur, usd: usd), quantity: quantity, finish: .nonfoil,
        addedAt: nil, targetPrice: target
    )
}

private let cnb = """
09.12.2026 #238
země|měna|množství|kód|kurz
Austrálie|dolar|1|AUD|13,812
EMU|euro|1|EUR|24,305
Japonsko|jen|100|JPY|13,950
USA|dolar|1|USD|20,876

"""

@Test func parsesCnbDailyRates() throws {
    let rates = try #require(parseCnbRates(cnb))
    #expect(rates.date == "2026-12-09")
    #expect(rates.eur == 24.305)
    #expect(rates.usd == 20.876)
    #expect(toCzk(10, .eur, rates) == 243.05)
    #expect(parseCnbRates("09.12.2026 #238\nzemě|měna|množství|kód|kurz\nEMU|euro|1|EUR|24,305") == nil)
    #expect(parseCnbRates("<html>chyba</html>") == nil)
    #expect(parseCnbRates("") == nil)
}

@Test func formatsCrowns() {
    let space = "\u{00A0}"
    #expect(formatCzk(48_210.4) == "48\(space)210\(space)Kč")
    #expect(formatCzk(1_234_567.5) == "1\(space)234\(space)568\(space)Kč")
    #expect(formatCzk(2.43) == "2\(space)Kč")
    #expect(formatCzk(0) == "0\(space)Kč")
    #expect(formatCzk(-0.2) == "0\(space)Kč")
    #expect(formatCzk(-85) == "-85\(space)Kč")
    #expect(formatCzkChange(1_240) == "+1\(space)240\(space)Kč")
    #expect(formatCzkChange(-85.2) == "\u{2212}85\(space)Kč")
    #expect(formatCzkChange(0.3) == "0\(space)Kč")
}

@Test func countsDaysWithoutTimeZones() {
    #expect(daysBetween("2026-12-02", "2026-12-09") == 7)
    #expect(daysBetween("2026-02-28", "2026-03-01") == 1)
    #expect(daysBetween("2028-02-28", "2028-03-01") == 2)
    #expect(daysBetween("2025-12-31", "2026-01-01") == 1)
    #expect(daysBetween("2026-12-09", "2026-12-02") == -7)
    #expect(daysBetween("nesmysl", "2026-12-09") == nil)
    // 23:30 UTC 8. 12. je v Praze už 9. 12.
    #expect(pragueDay(Date(timeIntervalSince1970: 1_796_772_600)) == "2026-12-09")
}

@Test func recordsOneSnapshotPerDayAndTrimsOldData() {
    var history = PriceHistory()
    history = recordSnapshot(history, [entry("a", eur: 2, quantity: 3), entry("b", eur: nil)], day: "2026-10-01")
    history = recordSnapshot(history, [entry("a", eur: 2.5, quantity: 3)], day: "2026-12-08")
    history = recordSnapshot(history, [entry("a", eur: 3, quantity: 3)], day: "2026-12-09")
    history = recordSnapshot(history, [entry("a", eur: 4, quantity: 3)], day: "2026-12-09")

    #expect(history.snapshots.map(\.day) == ["2026-10-01", "2026-12-08", "2026-12-09"])
    #expect(history.snapshots[0].total == 6)
    #expect(history.snapshots[0].unpriced == 1)
    #expect(history.snapshots[0].cards == 4)
    // Ceny jednotlivých karet starší než 40 dní se zahodí, součty zůstanou.
    #expect(history.snapshots[0].prices == nil)
    #expect(history.snapshots[2].prices == ["a:nonfoil": 4])
    #expect(history.snapshots[2].total == 12)

    // Součty se drží 400 dní; vše starší zmizí.
    let yearLater = recordSnapshot(history, [], day: "2028-02-01")
    #expect(yearLater.snapshots.map(\.day) == ["2028-02-01"])
}

@Test func weeklyChangeCountsOnlyPriceMoves() throws {
    var history = PriceHistory()
    history = recordSnapshot(history, [entry("a", eur: 10, quantity: 2), entry("b", eur: 5)], day: "2026-12-01")
    history = recordSnapshot(history, [entry("a", eur: 11, quantity: 2), entry("b", eur: 5)], day: "2026-12-02")
    history = recordSnapshot(history, [entry("a", eur: 12, quantity: 2), entry("b", eur: 4)], day: "2026-12-08")

    // Dnes: „a“ zdražila, „b“ zlevnila, „c“ je nová (do změny se nepočítá).
    let today = [entry("a", eur: 13, quantity: 2), entry("b", eur: 4.5), entry("c", eur: 100)]
    let change = try #require(valueChange(history, today, today: "2026-12-09"))
    #expect(change.since == "2026-12-02")
    #expect(change.days == 7)
    #expect(change.change == 3.5)
    #expect(change.moves.map(\.entry.key) == ["a:nonfoil", "b:nonfoil"])
    #expect(change.moves[0].change == 4)

    // Historie kratší než týden: srovná se s nejstarším dnem, který je.
    let short = recordSnapshot(PriceHistory(), [entry("a", eur: 10)], day: "2026-12-07")
    let partial = try #require(valueChange(short, [entry("a", eur: 9)], today: "2026-12-09"))
    #expect(partial.days == 2)
    #expect(partial.change == -1)

    // Jen dnešek: není s čím srovnávat.
    let onlyToday = recordSnapshot(PriceHistory(), [entry("a", eur: 10)], day: "2026-12-09")
    #expect(valueChange(onlyToday, [entry("a", eur: 10)], today: "2026-12-09") == nil)
}

@Test func chartPointsCoverThirtyDays() {
    var history = PriceHistory()
    for day in ["2026-11-01", "2026-11-09", "2026-11-10", "2026-12-09"] {
        history = recordSnapshot(history, [entry("a", eur: 1)], day: day)
    }
    #expect(valuePoints(history, today: "2026-12-09").map(\.day) == ["2026-11-10", "2026-12-09"])
}

@Test func historyKeepsDollarsNextToEuros() throws {
    // Starší uložený den bez dolarů se načte dál.
    let old = """
    {"snapshots": [{"day": "2026-12-01", "total": 10, "cards": 1, "unpriced": 0, "prices": {"a:nonfoil": 10}}]}
    """
    var history = try JSONDecoder().decode(PriceHistory.self, from: Data(old.utf8))
    #expect(history.snapshots[0].total(.usd) == nil)

    history = recordSnapshot(history, [entry("a", eur: 10, usd: 12, quantity: 2), entry("b", eur: 1)], day: "2026-12-02")
    let today = history.snapshots[1]
    #expect(today.total(.usd) == 24)
    #expect(today.unpriced(.usd) == 1)
    #expect(today.prices(.usd) == ["a:nonfoil": 12])
    #expect(today.total(.eur) == 21)

    // Graf v dolarech vynechá den bez dolarů, v eurech ne.
    #expect(valuePoints(history, today: "2026-12-09", currency: .usd).map(\.day) == ["2026-12-02"])
    #expect(valuePoints(history, today: "2026-12-09").map(\.total) == [10, 21])

    // Změna v dolarech srovnává s posledním dnem, který dolary má.
    let change = try #require(valueChange(history, [entry("a", eur: 11, usd: 15, quantity: 2)], today: "2026-12-09", currency: .usd))
    #expect(change.since == "2026-12-02")
    #expect(change.change == 6)
    let euro = try #require(valueChange(history, [entry("a", eur: 11, usd: 15, quantity: 2)], today: "2026-12-09"))
    #expect(euro.change == 2)

    // Po 40 dnech zmizí ceny karet v obou měnách, součty zůstanou.
    let later = recordSnapshot(history, [], day: "2027-01-20")
    #expect(later.snapshots[1].pricesUsd == nil)
    #expect(later.snapshots[1].totalUsd == 24)
}

@Test func targetPriceInputIsNeverSilentlyDropped() {
    #expect(parseTargetPrice("") == .empty)
    #expect(parseTargetPrice("   ") == .empty)
    #expect(parseTargetPrice("12,5") == .value(12.5))
    #expect(parseTargetPrice("12.50 €") == .value(12.5))
    #expect(parseTargetPrice("1 200 Kč") == .value(1200))
    #expect(parseTargetPrice("1\u{00A0}200") == .value(1200))
    #expect(parseTargetPrice(",5") == .value(0.5))
    #expect(parseTargetPrice("12,") == .value(12))
    #expect(parseTargetPrice("abc") == .invalid)
    #expect(parseTargetPrice("1,2,3") == .invalid)
    #expect(parseTargetPrice("12,345") == .invalid)
    #expect(parseTargetPrice("0") == .invalid)
    #expect(parseTargetPrice("-5") == .invalid)
    #expect(parseTargetPrice("€") == .empty)
}

@Test func newAlertsAreOnlyCardsThatJustDropped() {
    let before = [entry("a", eur: 12, target: 10), entry("b", eur: 8, target: 10), entry("c", eur: 20)]
    let after = [entry("a", eur: 9.5, target: 10), entry("b", eur: 7, target: 10), entry("c", eur: 1)]
    #expect(newPriceAlerts(before: before, after: after).map(\.entry.key) == ["a:nonfoil"])
}

@Test func decodesShopPricesAndPicksCheapestInStock() throws {
    let json = """
    {"name": "Sol Ring", "shops": [
      {"id": "najada", "name": "Najada", "searchUrl": "https://www.najada.games/mtg/singles/search?q=Sol%20Ring",
       "status": "ok", "offers": [
         {"title": "Sol Ring (C21)", "price": 79, "currency": "CZK", "inStock": true, "url": "https://www.najada.games/a"},
         {"title": "Sol Ring (LTC)", "price": 49, "currency": "CZK", "inStock": false, "url": "https://www.najada.games/b"}]},
      {"id": "cernyrytir", "name": "Černý rytíř", "searchUrl": "https://www.cernyrytir.cz/", "status": "empty", "offers": []},
      {"id": "blacklotus", "name": "Blacklotus", "status": "error", "offers": [
         {"title": "Sol Ring", "price": 2, "currency": "EUR", "inStock": true}]},
      {"id": "novy", "status": "budouci-stav"},
      {"id": "odkaz", "name": "Odkaz", "searchUrl": "https://cernyrytir.cz/search?q=Sol%20Ring", "status": "link", "offers": []}
    ]}
    """
    let prices = try JSONDecoder().decode(ShopPrices.self, from: Data(json.utf8))
    #expect(prices.shops.count == 5)
    #expect(prices.shops[4].status == .link)
    #expect(prices.shops[4].searchUrl?.absoluteString == "https://cernyrytir.cz/search?q=Sol%20Ring")
    #expect(prices.shops[3].status == .error)
    #expect(prices.shops[3].name == "novy")
    let best = try #require(cheapestOffer(prices.shops))
    #expect(best.shop.id == "najada")
    #expect(best.offer.price == 79)
    #expect(cheapestOffer([]) == nil)
}

@Test func wishlistPricesAreKeptForThePriceWatch() {
    let wish = [entry("w", eur: 30, target: 20)]
    var history = recordSnapshot(PriceHistory(), [], wishlist: wish, day: "2026-08-01")
    history = recordSnapshot(history, [], wishlist: [entry("w", eur: 25, target: 20)], day: "2026-11-20")
    history = recordSnapshot(history, [], wishlist: [entry("w", eur: 22, target: 20)], day: "2026-12-09")
    let points = wishPriceHistory(history, key: "w:nonfoil", today: "2026-12-09")
    #expect(points.map(\.day) == ["2026-11-20", "2026-12-09"])
    #expect(points.map(\.total) == [25, 22])
    // Ceny z Chci starší než 120 dní se zahodí.
    #expect(history.snapshots.first?.wishPrices == nil)
    #expect(wishPriceHistory(history, key: "jina:nonfoil", today: "2026-12-09").isEmpty)
}

/// Omylem napsaná obří cena v hlídání nesmí aplikaci shodit (`Int(_:)` mimo rozsah padá).
@Test func hugePricesDoNotCrash() {
    #expect(formatCzk(1e21) == "1" + String(repeating: "\u{00A0}000", count: 7) + "\u{00A0}Kč")
    #expect(formatPrice(1e18, .eur) == "1" + String(repeating: "\u{00A0}000", count: 6) + ",00\u{00A0}€")
    #expect(formatPrice(1e21, .eur) == "1" + String(repeating: "\u{00A0}000", count: 7) + ",00\u{00A0}€")
    #expect(formatPrice(999.995000001, .eur) == "1\u{00A0}000,00\u{00A0}€")
    #expect(BoosterOdds.czechNumber(1e21).hasPrefix("1\u{00A0}000"))
    #expect(BoosterOdds.czechNumber(999) == "999")
    #expect(BoosterOdds.czechNumber(10_000) == "10\u{00A0}000")
}

@Test func jsonIntegersOutOfRangeAreNil() {
    #expect(JSONValue.number(12.9).intValue == 12)
    #expect(JSONValue.number(1e300).intValue == nil)
    #expect(JSONValue.number(-.infinity).intValue == nil)
    #expect(JSONValue.string("5").intValue == nil)
}
