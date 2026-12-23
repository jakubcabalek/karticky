import Foundation

// „Jak se dvě karty potkají“: tvoje karta a soupeřova karta, česky co se stane, když se střetnou.
// Bez AI a bez sítě: z anglického Oracle textu, klíčových slov, barev a síly/odolnosti obou karet
// poznáme typické střety (odstranění × ochrana, protikouzlo × nezrušitelné, boj, zásobník,
// náhradní efekty …) a ke každému napíšeme výsledek s číslem pravidla. Co nepoznáme, neříkáme:
// v aplikaci jsou pod tím oficiální upřesnění (rulings) obou karet ze Scryfallu.

public struct InteractionNote: Hashable, Sendable {
    public enum Kind: Int, Sendable, Comparable {
        /// Co se stane, když jedna karta působí na druhou (odstranění, protikouzlo …).
        case outcome
        /// Souboj dvou tvorů.
        case combat
        /// Kdo může kdy hrát a odpovídat (zásobník).
        case timing
        /// Obecné pravidlo, které se u dvojice uplatní (vrstvy, náhradní efekty, APNAP).
        case rule

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var title: String
    public var text: String
    /// Číslo pravidla (Comprehensive Rules), jestli k poznámce nějaké patří.
    public var rule: String?
    /// Anglická slova, podle kterých se vyberou související upřesnění (rulings).
    public var topics: [String]

    public init(kind: Kind, title: String, text: String, rule: String? = nil, topics: [String] = []) {
        self.kind = kind
        self.title = title
        self.text = text
        self.rule = rule
        self.topics = topics
    }
}

public struct CardInteraction: Hashable, Sendable {
    public var notes: [InteractionNote]

    /// Žádná přímá interakce: jen obecné poznámky o načasování (nebo nic).
    public var isDirect: Bool { notes.contains { $0.kind == .outcome || $0.kind == .combat } }

    /// Slova pro výběr upřesnění (rulings), bez opakování.
    public var topics: [String] {
        notes.flatMap(\.topics).reduce(into: [String]()) { result, topic in
            if !result.contains(topic) { result.append(topic) }
        }
    }
}

/// Jak se vyhodnotí tvoje karta `mine` a soupeřova karta `theirs`, když se potkají.
public func explainInteraction(mine: CardPrinting, theirs: CardPrinting) -> CardInteraction {
    let me = InteractionCard(mine, owner: .mine)
    let them = InteractionCard(theirs, owner: .theirs)
    var notes: [InteractionNote] = []
    notes += effectNotes(from: me, on: them)
    notes += effectNotes(from: them, on: me)
    notes += pairNotes(me, them)
    notes += combatNotes(me, them)
    notes += timingNotes(me, them)
    var seen = Set<String>()
    let unique = notes.filter { seen.insert($0.title + $0.text).inserted }
    let ordered = unique.enumerated()
        .sorted { $0.element.kind != $1.element.kind ? $0.element.kind < $1.element.kind : $0.offset < $1.offset }
        .map(\.element)
    return CardInteraction(notes: ordered)
}

/// Upřesnění (rulings), která se týkají dané interakce: zmiňují některé z jejích témat
/// nebo jméno druhé karty. Nejstarší první, jako v detailu karty.
public func relevantRulings(_ rulings: [CardRuling], interaction: CardInteraction, otherName: String) -> [CardRuling] {
    let topics = interaction.topics.map { $0.lowercased() }
    let other = otherName.lowercased()
    return rulings.filter { ruling in
        let text = ruling.text.lowercased()
        if !other.isEmpty, text.contains(other) { return true }
        return topics.contains { containsWord($0, in: text) }
    }
}

// MARK: - Regulární výrazy

/// Skupiny prvního výskytu (0 = celý výskyt), nebo `nil`.
func firstGroups(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
    }
}

func replacingPattern(_ pattern: String, in text: String, with template: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
    return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
}

private func containsWord(_ word: String, in text: String) -> Bool {
    firstGroups("(^|[^a-z])\(NSRegularExpression.escapedPattern(for: word))([^a-z]|$)", in: text) != nil
}
