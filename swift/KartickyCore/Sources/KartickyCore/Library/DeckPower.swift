import Foundation

// Síla Commander balíčku 1–10 a styl hry, spočítané z karet (bez simulace, hned po otevření):
// křivka, rychlá mana, tutory, Game Changery, kombinace dvou karet, ramp, lízání a odstraňování.
// Plus rada, čeho má balíček málo (běžná šablona Commanderu: ~10 rampu, ~10 lízání, ~8–10 odstranění).

/// Rychlá mana: karty, které dají víc many, než stojí, nebo manu hned na začátku hry.
let fastManaNames: Set<String> = [
    "Sol Ring", "Mana Vault", "Grim Monolith", "Chrome Mox", "Mox Diamond", "Mox Opal", "Mox Amber",
    "Lotus Petal", "Lion's Eye Diamond", "Ancient Tomb", "Gaea's Cradle", "Mishra's Workshop", "Serra's Sanctum",
    "Dark Ritual", "Cabal Ritual", "Rite of Flame", "Simian Spirit Guide", "Elvish Spirit Guide", "Jeweled Amulet",
    "Mana Crypt", "Jeweled Lotus", "Basalt Monolith", "Springleaf Drum", "Culling the Weak", "Pyretic Ritual",
    "Seething Song", "Desperate Ritual", "Mox Tantalite", "Lotus Bloom",
]

/// Ramp: zdroj many, který není země, nebo kouzlo, které dá zemi na bojiště.
public func isRamp(_ card: CardPrinting) -> Bool {
    let front = card.typeLine.components(separatedBy: " // ")[0]
    guard !containsWord(front, "Land") else { return false }
    if !manaProduction(card, commanderIdentity: []).isEmpty { return true }
    let text = (card.oracleText ?? "").lowercased()
    return text.range(of: #"search your library for [^.]*lands?\b[^.]*onto the battlefield"#, options: .regularExpression) != nil
        || text.contains("put a land card from your hand onto the battlefield")
        || text.range(of: #"add \{[wubrgc]\}\{[wubrgc]\}"#, options: .regularExpression) != nil
}

/// Lízání: v textu „draw … card(s)“ nebo „draws … cards“ (zjednodušeně, počítá i cantripy).
public func isCardDraw(_ card: CardPrinting) -> Bool {
    let text = (card.oracleText ?? "").lowercased()
    guard !text.isEmpty else { return false }
    return text.range(
        of: #"\b(you )?draws? (a|an|one|two|three|four|five|six|seven|x|that many|\d+) (additional )?cards?\b"#,
        options: .regularExpression
    ) != nil || text.contains("draw cards equal") || text.contains("draws cards equal")
}

/// Odstraňování a interakce: zničit, vyhnat, protikouzlo, zranění cíli, vrátit do ruky.
public func isRemoval(_ card: CardPrinting) -> Bool {
    let text = (card.oracleText ?? "").lowercased()
    guard !text.isEmpty else { return false }
    let patterns = [
        #"\b(destroy|exile) (target|all|each|up to \w+ target)"#,
        #"counter target (spell|activated|noncreature|creature|instant|artifact)"#,
        #"deals? (\d+|x) damage to (any target|target creature|target planeswalker|each creature)"#,
        #"return (target|all|each) [^.]*(creature|permanent|nonland)[^.]* to (its|their) owner'?s'? hands?"#,
        #"target (player|opponent) sacrifices"#,
        #"each opponent sacrifices"#,
    ]
    return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
}

/// Protikouzlo (pro styl control).
func isCounterspell(_ card: CardPrinting) -> Bool {
    (card.oracleText ?? "").lowercased().contains("counter target")
}

/// Rychlá mana: jméno ze seznamu, nebo artefakt či kouzlo, které dá víc many, než stojí.
public func isFastMana(_ card: CardPrinting) -> Bool {
    if fastManaNames.contains(card.name.components(separatedBy: " // ")[0]) { return true }
    let front = card.typeLine.components(separatedBy: " // ")[0]
    guard !containsWord(front, "Land"), !containsWord(front, "Creature") else { return false }
    let cost = ManaCost(card.manaCost).total
    return cost <= 2 && manaProduction(card, commanderIdentity: []).count > cost
}

public enum DeckPlaystyle: String, Sendable, CaseIterable {
    case aggro, midrange, control, ramp, combo

    public var czech: String {
        switch self {
        case .aggro: "Útočný (aggro)"
        case .midrange: "Střední (midrange)"
        case .control: "Kontrola (control)"
        case .ramp: "Rozjezd many (ramp)"
        case .combo: "Kombinace (combo)"
        }
    }
}

/// Jedna kategorie karet (ramp, lízání, odstranění): kolik jich je, kolik se doporučuje, které to jsou.
public struct DeckRoleCount: Hashable, Sendable {
    public var count: Int
    public var recommended: Int
    public var cards: [String]
    public var isShort: Bool { count < recommended }
}

public struct DeckPower: Hashable, Sendable {
    /// Síla 1–10 (desetiny pro řazení, ukazuje se zaokrouhlená).
    public var score: Double
    public var rating: Int { Int(score.rounded()) }
    public var playstyle: DeckPlaystyle
    public var averageManaValue: Double
    public var fastMana: [String]
    public var ramp: DeckRoleCount
    public var draw: DeckRoleCount
    public var removal: DeckRoleCount
    /// Rady, čeho přidat (česky, nejdůležitější první).
    public var advice: [String]
}

/// Síla balíčku 1–10, styl hry a co mu chybí. Počítá velitele i hlavní balíček (bez sideboardu),
/// každou kartu podle počtu kusů.
public func deckPower(_ deck: Deck, assessment: BracketAssessment? = nil) -> DeckPower {
    let assessment = assessment ?? assessBracket(deck)
    let entries = deck.commander + deck.main
    func matching(_ test: (CardPrinting) -> Bool) -> (count: Int, names: [String]) {
        let hits = entries.filter { test($0.card) }
        return (hits.reduce(0) { $0 + $1.quantity }, hits.map(\.card.name))
    }
    let spells = entries.filter { !isLand($0) }
    let spellCount = max(1, spells.reduce(0) { $0 + $1.quantity })
    let averageMV = spells.reduce(0.0) { $0 + Double(ManaCost($1.card.manaCost).total * $1.quantity) } / Double(spellCount)
    let fast = matching(isFastMana)
    let ramp = matching(isRamp)
    let draw = matching(isCardDraw)
    let removal = matching(isRemoval)
    let counters = matching(isCounterspell).count
    let creatures = entries.filter { containsWord(frontType($0), "Creature") }.reduce(0) { $0 + $1.quantity }
    let allTutors = matching(isTutor).count

    let rampRole = DeckRoleCount(count: ramp.count, recommended: 10, cards: ramp.names)
    let drawRole = DeckRoleCount(count: draw.count, recommended: 10, cards: draw.names)
    let removalRole = DeckRoleCount(count: removal.count, recommended: 8, cards: removal.names)

    var score = 3.0
    score += min(2.0, Double(assessment.gameChangers.count) * 0.5)
    score += min(1.5, Double(fast.count) * 0.3)
    score += min(1.5, Double(allTutors) * 0.3)
    score += !assessment.earlyCombos.isEmpty ? 1.5 : !assessment.combos.isEmpty ? 0.75 : 0
    score += min(1.0, max(-1.0, (3.5 - averageMV) * 0.8))
    for role in [rampRole, drawRole, removalRole] where !role.isShort { score += 0.3 }
    score = min(10, max(1, score))

    let playstyle: DeckPlaystyle
    if !assessment.earlyCombos.isEmpty || assessment.combos.count >= 2 {
        playstyle = .combo
    } else if ramp.count >= 15 {
        playstyle = .ramp
    } else if creatures >= 30 && averageMV <= 3.2 {
        playstyle = .aggro
    } else if removal.count + counters >= 15 && creatures < 20 {
        playstyle = .control
    } else {
        playstyle = .midrange
    }

    var advice: [String] = []
    if rampRole.isShort {
        advice.append("Přidej rampu: máš \(ramp.count), obvykle se hraje kolem \(rampRole.recommended) (signety, mana kameny, kouzla na země).")
    }
    if drawRole.isShort {
        advice.append("Přidej lízání: máš \(draw.count), obvykle kolem \(drawRole.recommended), ať ti nedojdou karty.")
    }
    if removalRole.isShort {
        advice.append("Přidej odstraňování: máš \(removal.count), obvykle aspoň \(removalRole.recommended) na hrozby soupeřů.")
    }
    if averageMV > 3.8 {
        advice.append(String(format: "Křivka je vysoko (průměr %.1f): pár drahých karet vyměň za levnější.", averageMV))
    }
    let lands = landCount(deck)
    let landRange = recommendedLands(deck.deckFormat)
    if lands < landRange.lowerBound - 2 {
        advice.append("Málo zemí: \(lands), obvykle \(landRange.lowerBound)–\(landRange.upperBound).")
    } else if lands > landRange.upperBound + 2 {
        advice.append("Hodně zemí: \(lands), obvykle \(landRange.lowerBound)–\(landRange.upperBound).")
    }
    return DeckPower(
        score: score, playstyle: playstyle, averageManaValue: averageMV, fastMana: fast.names,
        ramp: rampRole, draw: drawRole, removal: removalRole, advice: advice
    )
}
