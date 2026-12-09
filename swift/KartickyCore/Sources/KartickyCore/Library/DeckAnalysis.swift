import Foundation

// Rozbor balíčku nad rámec statistik z TypeScriptu: kolik zemí, šance na země v první ruce
// a bilance barev (symboly many v kouzlech proti zemím, které tu barvu dávají).

/// Kolik zemí balíček obvykle potřebuje (Commander 36–38 ze 100, jinak 22–26 z 60).
public func recommendedLands(_ format: DeckFormat) -> ClosedRange<Int> {
    format == .commander ? 36...38 : 22...26
}

/// Počet zemí, se kterými se hraje (velitel a hlavní balíček).
public func landCount(_ deck: Deck) -> Int {
    (deck.commander + deck.main).filter { containsWord(frontType($0), "Land") }.reduce(0) { $0 + $1.quantity }
}

/// Kombinační číslo n nad k v Double (pro balíčky do stovek karet bez přetečení).
func choose(_ n: Int, _ k: Int) -> Double {
    guard k >= 0, k <= n else { return 0 }
    let k = min(k, n - k)
    var result = 1.0
    for index in 0..<k { result = result * Double(n - index) / Double(index + 1) }
    return result
}

/// Hypergeometrická pravděpodobnost: v ruce `hand` karet z balíčku `deckSize` s `successes` hledanými
/// (např. zeměmi) je jich přesně `exactly`.
public func drawProbability(deckSize: Int, successes: Int, hand: Int = 7, exactly: Int) -> Double {
    guard deckSize > 0, hand <= deckSize else { return 0 }
    return choose(successes, exactly) * choose(deckSize - successes, hand - exactly) / choose(deckSize, hand)
}

/// Pravděpodobnost, že je v ruce `range` hledaných karet (např. 2–4 země v sedmi kartách).
public func drawProbability(deckSize: Int, successes: Int, hand: Int = 7, in range: ClosedRange<Int>) -> Double {
    range.reduce(0) { $0 + drawProbability(deckSize: deckSize, successes: successes, hand: hand, exactly: $1) }
}

/// Barva v bilanci: kolik symbolů many té barvy mají kouzla a kolik zemí ji dává.
public struct ColorBalance: Hashable, Sendable {
    public var color: String
    public var pips: Int
    public var sources: Int
}

/// Symboly many v textu nákladu po barvách („{1}{W}{W/U}“ = W: 2, U: 1; phyrexian se počítá).
public func manaPips(_ cost: String) -> [String: Int] {
    var result: [String: Int] = [:]
    var rest = Substring(cost)
    while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
        let inner = rest[rest.index(after: open)..<close].uppercased()
        rest = rest[rest.index(after: close)...]
        for part in inner.split(separator: "/") where ["W", "U", "B", "R", "G"].contains(String(part)) {
            result[String(part), default: 0] += 1
        }
    }
    return result
}

/// Bilance barev: symboly v nákladech kouzel (ne zemí) proti zemím, jejichž barevná identita tu barvu
/// obsahuje (základní země, duální země …). Jen barvy, které se v balíčku vyskytují.
public func colorBalance(_ deck: Deck) -> [ColorBalance] {
    var pips: [String: Int] = [:]
    var sources: [String: Int] = [:]
    for entry in deck.commander + deck.main {
        if containsWord(frontType(entry), "Land") {
            for color in Set(entry.card.colorIdentity) { sources[color, default: 0] += entry.quantity }
        } else {
            let costs = entry.card.manaCost.components(separatedBy: " // ")
            for cost in costs {
                for (color, count) in manaPips(cost) { pips[color, default: 0] += count * entry.quantity }
            }
        }
    }
    return ["W", "U", "B", "R", "G"].compactMap { color in
        let pip = pips[color] ?? 0, source = sources[color] ?? 0
        return pip + source > 0 ? ColorBalance(color: color, pips: pip, sources: source) : nil
    }
}

/// Kopie balíčku s novým id a jménem „… (kopie)“, jako online návrh (na úpravy a zkoušení).
public func duplicateDeck(_ library: Library, _ deckId: String, id: String, now: String) -> Library {
    guard var copy = library.decks.first(where: { $0.id == deckId }) else { return library }
    var result = library
    copy.id = id
    copy.name += " (kopie)"
    copy.createdAt = now
    copy.updatedAt = now
    copy.kind = .online
    result.decks.append(copy)
    return result
}
