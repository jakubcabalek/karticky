import Foundation

// Hodnocení draftu: známka balíčku jako ve škole (1 = výborně … 5 = nedostatečně), pořadí
// u stolu proti balíčkům botů, křivka many a rady, co balíčku chybí. Texty česky.

/// Rozbor balíčku z draftu.
public struct DraftGrade: Hashable, Sendable {
    /// Síla balíčku 0…100.
    public let power: Int
    /// Školní známka 1…5.
    public let grade: Int
    /// Kolikátý nejsilnější balíček u stolu (1…8), když jsou známé balíčky botů.
    public let rank: Int?
    /// Karty podle many: 0–1, 2, 3, 4, 5, 6+ (bez zemí).
    public let curve: [Int]
    public let creatures: Int
    public let removal: Int
    public let lands: Int
    public let cardCount: Int
    /// Co je dobře (krátké věty).
    public let strengths: [String]
    /// Co zlepšit (krátké věty).
    public let tips: [String]
    /// Nejsilnější karty balíčku (nejvýš 3).
    public let bestCards: [CardPrinting]

    /// „výborně“, „chvalitebně“ …
    public var gradeName: String {
        switch grade {
        case 1: "výborně"
        case 2: "chvalitebně"
        case 3: "dobře"
        case 4: "dostatečně"
        default: "nedostatečně"
        }
    }
}

/// Síla balíčku 0…100: průměrná síla hratelných karet, srážky za chybějící bytosti, špatnou
/// křivku, málo karet a víc než dvě barvy.
public func deckPower(_ cards: [CardPrinting], landCount: Int, pool: DraftPool) -> Int {
    let spells = cards.filter { !frontTypeLine($0).contains("Land") }
    guard !spells.isEmpty else { return 0 }
    let top = spells.map(pool.score).sorted(by: >).prefix(23)
    // Chybějící karty do 23 se počítají jako nula: poloprázdný balíček není silný.
    var average = top.reduce(0, +) / 23
    let creatures = spells.filter { frontTypeLine($0).contains("Creature") }.count
    if creatures < 13 { average -= 0.08 * Double(13 - creatures) }
    let twoDrops = spells.filter { ($0.cmc ?? 0) <= 2 }.count
    if twoDrops < 4 { average -= 0.1 * Double(4 - twoDrops) }
    let expensive = spells.filter { ($0.cmc ?? 0) >= 6 }.count
    if expensive > 3 { average -= 0.1 * Double(expensive - 3) }
    let colors = Set(spells.flatMap(\.colors)).count
    if colors > 2 { average -= 0.25 * Double(colors - 2) }
    let lands = landCount + cards.count - spells.count
    if lands < 15 || lands > 19 { average -= 0.2 }
    // Průměrná karta v edici má kolem 2,3, výborný balíček kolem 4.
    let scaled = (average - 1.6) / (4.2 - 1.6) * 100
    return Int(min(100, max(0, scaled)).rounded())
}

/// Známka podle síly: 1 od 75, 2 od 60, 3 od 45, 4 od 30.
public func schoolGrade(_ power: Int) -> Int {
    switch power {
    case 75...: 1
    case 60..<75: 2
    case 45..<60: 3
    case 30..<45: 4
    default: 5
    }
}

/// Rozbor balíčku. `rivals` = síla balíčků botů (pro pořadí u stolu).
public func gradeDeck(_ cards: [CardPrinting], landCount: Int, pool: DraftPool, rivals: [Int] = []) -> DraftGrade {
    let spells = cards.filter { !frontTypeLine($0).contains("Land") }
    var curve = Array(repeating: 0, count: 6)
    for card in spells {
        let cmc = Int((card.cmc ?? 0).rounded())
        curve[min(5, max(0, cmc - 1))] += 1
    }
    let creatures = spells.filter { frontTypeLine($0).contains("Creature") }.count
    let removal = spells.filter { isRemoval(($0.oracleText ?? "").lowercased()) }.count
    let lands = landCount + cards.count - spells.count
    let total = cards.count + landCount
    let colors = Set(spells.flatMap(\.colors)).count
    let twoDrops = curve[0] + curve[1]
    let expensive = curve[5]
    let power = deckPower(cards, landCount: landCount, pool: pool)

    var tips: [String] = []
    var strengths: [String] = []
    if total != 40 { tips.append("Balíček má \(total) karet, v draftu se hraje přesně 40.") }
    if lands < 16 { tips.append("Jen \(lands) zemí, obvykle se hraje 17.") }
    if lands > 18 { tips.append("\(lands) zemí je moc, obvykle se hraje 17.") }
    if creatures < 13 {
        tips.append("Jen \(creatures) bytostí, v draftu chceš aspoň 14.")
    } else if creatures >= 16 {
        strengths.append("Hodně bytostí (\(creatures)), máš čím útočit i bránit.")
    }
    if twoDrops < 4 {
        tips.append("Málo levných karet (\(twoDrops) za 1–2 many), do hry se dostaneš pozdě.")
    } else if twoDrops >= 6 {
        strengths.append("Dobrý začátek: \(twoDrops) karet za 1–2 many.")
    }
    if expensive > 3 { tips.append("Moc drahých karet (\(expensive) za 6+ many), část vyměň za levnější.") }
    if removal < 2 {
        tips.append("Skoro žádné odstranění soupeřových bytostí, hledej ho v sideboardu.")
    } else if removal >= 4 {
        strengths.append("Hodně odstranění (\(removal)), soupeřovy bomby nepřežijí.")
    }
    if colors > 2 { tips.append("\(colors) barvy: mana bude zlobit, zkus se držet dvou.") }
    if colors <= 2, tips.isEmpty { strengths.append("Čistě postavený balíček ve dvou barvách.") }

    let rank = rivals.isEmpty ? nil : 1 + rivals.filter { $0 > power }.count
    let best = spells.sorted { pool.score($0) > pool.score($1) }.prefix(3)
    return DraftGrade(
        power: power, grade: schoolGrade(power), rank: rank, curve: curve, creatures: creatures, removal: removal,
        lands: lands, cardCount: total, strengths: strengths, tips: tips, bestCards: Array(best)
    )
}

public extension Draft {
    /// Síla balíčků, které by si z draftu postavili boti (místa 1…7).
    var rivalPowers: [Int] {
        picks.dropFirst().map { cards in
            let deck = suggestDeck(cards, pool: pool)
            let main = cards.filter { deck.main.contains($0.id) }.map(\.card)
            return deckPower(main, landCount: deck.landCount, pool: pool)
        }
    }

    /// Výběry, kde by bot na tvém místě vzal něco jiného (pro rozbor), nejvýš `limit`,
    /// seřazené od největšího rozdílu v síle karty.
    func missedPicks(limit: Int = 5) -> [DraftPickRecord] {
        log.filter { !$0.followedAdvice }
            .sorted {
                pool.score($0.suggested.card) - pool.score($0.taken.card) > pool.score($1.suggested.card) - pool.score($1.taken.card)
            }
            .prefix(limit).map { $0 }
    }

    /// Kolikrát ses rozhodl stejně jako bot (0…1).
    var adviceAgreement: Double {
        log.isEmpty ? 0 : Double(log.filter(\.followedAdvice).count) / Double(log.count)
    }
}
