import Foundation

// Port deckStats.ts: křivka many, typy karet, barvy a co balíček dělá nelegálním ve formátu.
// Texty česky stejně jako v TypeScriptu.

/// Typy karet v pořadí, v jakém je ukazuje statistika.
public let deckCardTypes = ["Creature", "Instant", "Sorcery", "Artifact", "Enchantment", "Planeswalker", "Battle", "Land"]

/// Česká jména typů (`TYPE_NAMES`).
public let deckTypeNames: [String: String] = [
    "Creature": "Tvorové", "Instant": "Instanty", "Sorcery": "Sorcery", "Artifact": "Artefakty",
    "Enchantment": "Očarování", "Planeswalker": "Planeswalkeři", "Battle": "Bitvy", "Land": "Země"
]

/// České názvy barev (`COLOR_NAMES`).
public let manaColorNames: [String: String] = [
    "W": "Bílá", "U": "Modrá", "B": "Černá", "R": "Červená", "G": "Zelená", "C": "Bezbarvá"
]

public struct DeckStats: Hashable, Sendable {
    public struct TypeCount: Hashable, Sendable {
        public var type: String
        public var count: Int
    }

    public struct ColorCount: Hashable, Sendable {
        public var color: String
        public var count: Int
    }

    public var total: Int
    /// Karty kromě zemí podle hodnoty many 0–7 (7 = sedm a víc).
    public var curve: [Int]
    public var averageManaValue: Double?
    public var types: [TypeCount]
    public var colors: [ColorCount]
    /// Karty uložené dřív, než Kartičky držely hodnotu many; spočítají se po obnovení dat.
    public var unknown: Int
}

/// České tvary slova karta (`cardsWord`): 1 karta, 2–4 karty, 0 a 5+ karet.
public func cardsWord(_ count: Int) -> String {
    "\(count) " + (count == 1 ? "karta" : (2...4).contains(count) ? "karty" : "karet")
}

private func count(_ entries: [CardEntry]) -> Int { entries.reduce(0) { $0 + $1.quantity } }

/// Přední strana typu („Creature — Elf“ u „Creature — Elf // Sorcery“).
func frontType(_ entry: CardEntry) -> String {
    entry.card.typeLine.components(separatedBy: " // ")[0]
}

/// `\bslovo\b` z JavaScriptu: slovo ohraničené ne-ASCII-slovními znaky.
func containsWord(_ text: String, _ word: String) -> Bool {
    var searchRange = text.startIndex..<text.endIndex
    while let found = text.range(of: word, range: searchRange) {
        let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
        let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
        if !isWordCharacter(before) && !isWordCharacter(after) { return true }
        searchRange = text.index(after: found.lowerBound)..<text.endIndex
    }
    return false
}

private func isWordCharacter(_ character: Character?) -> Bool {
    guard let character, character.isASCII else { return false }
    return character.isLetter || character.isNumber || character == "_"
}

private func isLand(_ entry: CardEntry) -> Bool { containsWord(frontType(entry), "Land") }

/// Statistika hlavního balíčku s velitelem (karty, se kterými se hraje, ne sideboard).
public func deckStats(_ deck: Deck) -> DeckStats {
    let played = deck.commander + deck.main
    var curve = Array(repeating: 0, count: 8)
    var manaSum = 0.0
    var spells = 0
    var unknown = 0
    for entry in played where !isLand(entry) {
        guard let cmc = entry.card.cmc else {
            unknown += entry.quantity
            continue
        }
        curve[max(0, min(7, Int(cmc.rounded(.down))))] += entry.quantity
        manaSum += cmc * Double(entry.quantity)
        spells += entry.quantity
    }
    let types = deckCardTypes
        .map { type in DeckStats.TypeCount(type: type, count: count(played.filter { containsWord(frontType($0), type) })) }
        .filter { $0.count > 0 }
    var colorCounts: [String: Int] = [:]
    for entry in played where !isLand(entry) {
        // Bez pole `colors` (starší záznam) se karta nepočítá; prázdné pole = bezbarvá.
        guard let raw = entry.card.json["colors"]?.arrayValue else { continue }
        let colors = raw.compactMap(\.stringValue)
        for color in colors.isEmpty ? ["C"] : colors { colorCounts[color, default: 0] += entry.quantity }
    }
    return DeckStats(
        total: count(played),
        curve: curve,
        averageManaValue: spells > 0 ? ((manaSum / Double(spells)) * 100 + 0.5).rounded(.down) / 100 : nil,
        types: types,
        colors: ["W", "U", "B", "R", "G", "C"].compactMap { color in colorCounts[color].map { DeckStats.ColorCount(color: color, count: $0) } },
        unknown: unknown
    )
}

private func oracle(_ entry: CardEntry) -> String { entry.card.oracleText ?? "" }

private func matches(_ text: String, _ pattern: String) -> Bool {
    text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

/// Základní země a karty, které to o sobě říkají, smí být v balíčku v libovolném počtu.
func anyNumberAllowed(_ entry: CardEntry) -> Bool {
    let type = frontType(entry)
    return (type.hasPrefix("Basic") && !isWordCharacter(type.dropFirst(5).first))
        || matches(oracle(entry), "A deck can have any number of cards named")
        || matches(oracle(entry), "A deck can have up to (?:seven|nine)")
}

private func byName(_ entries: [CardEntry]) -> [(entry: CardEntry, quantity: Int)] {
    var order: [String] = []
    var names: [String: (entry: CardEntry, quantity: Int)] = [:]
    for entry in entries {
        if let current = names[entry.card.name] {
            names[entry.card.name] = (current.entry, current.quantity + entry.quantity)
        } else {
            order.append(entry.card.name)
            names[entry.card.name] = (entry, entry.quantity)
        }
    }
    return order.compactMap { names[$0] }
}

/// Proč balíček není legální ve svém formátu, česky; prázdné = vše v pořádku.
public func deckProblems(_ deck: Deck) -> [String] {
    if deck.format == DeckFormat.casual.rawValue { return [] }
    var problems: [String] = []
    let mainCount = count(deck.main)
    let sideCount = count(deck.sideboard)

    if deck.format == DeckFormat.commander.rawValue {
        let commanders = deck.commander
        let total = count(commanders) + mainCount
        if commanders.isEmpty { problems.append("Chybí velitel. Přidej ho do části Commander.") }
        if count(commanders) > 2 { problems.append("Velitelé můžou být nejvýš dva (partner, background).") }
        for entry in commanders {
            let type = frontType(entry)
            if !type.contains("Legendary") || !type.contains("Creature"), !matches(oracle(entry), "can be your commander") {
                problems.append("\(entry.card.name) nemůže být velitel (musí to být legendární tvor).")
            }
        }
        if total != 100 { problems.append("Balíček má \(cardsWord(total)) i s velitelem, Commander jich potřebuje přesně 100.") }
        for (entry, quantity) in byName(commanders + deck.main) where quantity > 1 && !anyNumberAllowed(entry) {
            problems.append("\(entry.card.name): \(quantity)×, v Commanderu smí být každá karta jen jednou.")
        }
        let identity = Set(commanders.flatMap(\.card.colorIdentity))
        if !commanders.isEmpty, commanders.allSatisfy({ $0.card.json["colorIdentity"]?.arrayValue != nil }) {
            for entry in deck.main {
                let outside = entry.card.colorIdentity.filter { !identity.contains($0) }
                if !outside.isEmpty {
                    let names = outside.map { manaColorNames[$0] ?? $0 }.joined(separator: ", ")
                    problems.append("\(entry.card.name) má barvu mimo velitele (\(names)).")
                }
            }
        }
    } else {
        if mainCount < 60 { problems.append("Hlavní balíček má \(cardsWord(mainCount)), potřebuje aspoň 60.") }
        if sideCount > 15 { problems.append("Sideboard má \(cardsWord(sideCount)), smí mít nejvýš 15.") }
        for (entry, quantity) in byName(deck.main + deck.sideboard) {
            if quantity > 4 && !anyNumberAllowed(entry) { problems.append("\(entry.card.name): \(quantity)×, smí být nejvýš 4 kusy.") }
            if deck.format == DeckFormat.vintage.rawValue, entry.card.legalities["vintage"] == "restricted", quantity > 1 {
                problems.append("\(entry.card.name) je ve Vintage restricted, smí být jen 1 kus.")
            }
        }
    }

    for entry in deckEntries(deck) {
        let status = entry.card.legalities[deck.format]
        if status == "banned" {
            problems.append("\(entry.card.name) je v tomto formátu zakázaná.")
        } else if status == "not_legal" {
            problems.append("\(entry.card.name) v tomto formátu není povolená.")
        }
    }
    var seen = Set<String>()
    return problems.filter { seen.insert($0).inserted }
}
