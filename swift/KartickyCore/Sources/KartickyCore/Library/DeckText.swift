import Foundation

// Port deckText.ts: seznam karet jako text, jak ho exportuje Moxfield, Archidekt, MTG Arena, MTGO
// („4 Lightning Bolt“, „1x Sol Ring (CMM) 400 *F*“, sekce „Commander“ / „Sideboard“).

/// Jeden přečtený řádek seznamu.
public struct DeckLine: Hashable, Sendable {
    public var quantity: Int
    public var name: String
    public var set: String?
    public var number: String?
    public var finish: Finish
    public var board: DeckBoard

    public init(quantity: Int, name: String, set: String? = nil, number: String? = nil, finish: Finish = .nonfoil, board: DeckBoard = .main) {
        self.quantity = quantity
        self.name = name
        self.set = set
        self.number = number
        self.finish = finish
        self.board = board
    }
}

// Stejné výrazy jako v deckText.ts (`\d` jen ASCII číslice jako v JavaScriptu).
nonisolated(unsafe) private let sectionPattern = try! NSRegularExpression(
    pattern: #"^(?:\/\/\s*)?(commander|commanders|companion|deck|main|mainboard|main deck|sideboard|side|maybeboard|maybe|considering|tokens?)\b[^a-z0-9]*(?:\([0-9]+\))?\s*:?\s*$"#,
    options: [.caseInsensitive]
)
nonisolated(unsafe) private let linePattern = try! NSRegularExpression(
    pattern: #"^(?:(SB:)\s*)?([0-9]+)?\s*x?\s+(.+?)(?:\s+\(([A-Za-z0-9]{2,6})\)(?:\s+([A-Za-z0-9★-]+))?)?(?:\s+(\*[A-Z]\*))?\s*$"#,
    options: [.caseInsensitive]
)
nonisolated(unsafe) private let tagsPattern = try! NSRegularExpression(pattern: #"\[([^\]]*)\]\s*$"#)
nonisolated(unsafe) private let tagsStrip = try! NSRegularExpression(pattern: #"\s*\[[^\]]*\]\s*$"#)
nonisolated(unsafe) private let caretStrip = try! NSRegularExpression(pattern: #"\s*\^[^^]*\^\s*$"#)

/// Skupiny shody (`nil` = skupina se nezúčastnila), nebo `nil`, když řádek nesedí.
private func groups(_ regex: NSRegularExpression, _ text: String) -> [String?]? {
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }
}

private func replacingFirst(_ regex: NSRegularExpression, in text: String) -> String {
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range), let found = Range(match.range, in: text) else { return text }
    return text.replacingCharacters(in: found, with: "")
}

private enum SectionBoard { case board(DeckBoard), skip }

private func boardForSection(_ section: String) -> SectionBoard {
    let name = section.lowercased()
    if name.hasPrefix("commander") || name == "companion" { return .board(.commander) }
    if name.hasPrefix("side") { return .board(.sideboard) }
    if name.hasPrefix("maybe") || name == "considering" || name.hasPrefix("token") { return .skip }
    return .board(.main)
}

/// Mezery na koncích jako `String.prototype.trim` v JavaScriptu.
private func trimmed(_ text: some StringProtocol) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Přečte vložený seznam. Bez nadpisů sekcí začíná prázdným řádkem po hlavním balíčku
/// sideboard (zvyk MTG Areny), kromě Commanderu.
public func parseDecklist(_ text: String, commander: Bool = false) -> (lines: [DeckLine], unreadable: [String]) {
    var lines: [DeckLine] = []
    var unreadable: [String] = []
    let rawLines = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    let hasSections = rawLines.contains { groups(sectionPattern, trimmed($0)) != nil }
    var board = SectionBoard.board(.main)
    var seenCards = false
    for raw in rawLines {
        let line = trimmed(raw)
        if line.isEmpty {
            if !hasSections && !commander && seenCards { board = .board(.sideboard) }
            continue
        }
        let section = groups(sectionPattern, line)
        if line.hasPrefix("#") || (line.hasPrefix("//") && section == nil) { continue }
        if let section, let name = section[1] {
            board = boardForSection(name)
            continue
        }

        // Archidekt a další přidávají kategorie v hranatých závorkách: „[Commander{top}]“, „[Ramp]“.
        let tags = groups(tagsPattern, line)?[1] ?? ""
        let withoutTags = replacingFirst(caretStrip, in: replacingFirst(tagsStrip, in: line))
        let startsWithLetter = withoutTags.first.map { $0.isASCII && $0.isLetter } ?? false
        guard let match = groups(linePattern, withoutTags), match[2] != nil || startsWithLetter, let name = match[3] else {
            unreadable.append(line)
            continue
        }
        var lineBoard = match[1] != nil ? SectionBoard.board(.sideboard) : board
        let lowerTags = tags.lowercased()
        if lowerTags.contains("commander") {
            lineBoard = .board(.commander)
        } else if lowerTags.contains("sideboard") {
            lineBoard = .board(.sideboard)
        } else if lowerTags.contains("maybeboard") {
            lineBoard = .skip
        }
        guard case .board(let target) = lineBoard else { continue }
        let quantity = match[2].flatMap { Double($0) }.map { Int(min($0, 1_000_000)) } ?? 1
        lines.append(DeckLine(
            quantity: max(1, quantity), name: trimmed(name), set: match[4]?.lowercased(), number: match[5],
            finish: match[6] != nil ? .foil : .nonfoil, board: target
        ))
        seenCards = true
    }
    return (lines, unreadable)
}

/// Jak se na řádek zeptat Scryfallu: edice + číslo, jméno v edici, nebo jen jméno.
public func identifierFor(_ line: DeckLine) -> CardIdentifier {
    if let set = line.set, let number = line.number { return .setNumber(set: set, number: number) }
    if let set = line.set { return .name(line.name, set: set) }
    return .name(line.name)
}

private func sameName(_ card: CardPrinting, _ name: String) -> Bool {
    let wanted = name.lowercased()
    let full = card.name.lowercased()
    return full == wanted || full.components(separatedBy: " // ")[0] == wanted.components(separatedBy: " // ")[0]
}

/// Spáruje dohledané karty s řádky; řádky, jejichž karta se nenašla, vrátí jménem („2 Sol Ring“).
public func linesToEntries(_ lines: [DeckLine], _ cards: [CardPrinting], now: String) -> (boards: [DeckBoard: [CardEntry]], missing: [String]) {
    var boards: [DeckBoard: [CardEntry]] = [.commander: [], .main: [], .sideboard: []]
    var missing: [String] = []
    for line in lines {
        var card: CardPrinting?
        if let set = line.set, let number = line.number {
            card = cards.first { $0.set == set && $0.collectorNumber.lowercased() == number.lowercased() }
        }
        card = card
            ?? cards.first { sameName($0, line.name) && (line.set == nil || $0.set == line.set) }
            ?? cards.first { sameName($0, line.name) }
        guard let card else {
            missing.append("\(line.quantity) \(line.name)")
            continue
        }
        boards[line.board] = addCard(boards[line.board] ?? [], card, quantity: line.quantity, finish: line.finish, now: now)
    }
    return (boards, missing)
}

/// Přečte seznam a dohledá karty (`lookup` = Scryfall `/cards/collection`).
public func importDecklist(
    _ text: String, commander: Bool = false, now: String,
    lookup: @Sendable ([CardIdentifier]) async throws -> [CardPrinting]
) async rethrows -> (boards: [DeckBoard: [CardEntry]], missing: [String]) {
    let (lines, unreadable) = parseDecklist(text, commander: commander)
    var unique: [CardIdentifier] = []
    for identifier in lines.map(identifierFor) where !unique.contains(identifier) { unique.append(identifier) }
    let found = lines.isEmpty ? [] : try await lookup(unique)
    let (boards, missing) = linesToEntries(lines, found, now: now)
    return (boards, missing + unreadable)
}

private func lineFor(_ entry: CardEntry) -> String {
    "\(entry.quantity) \(entry.card.name) (\(entry.card.set.uppercased())) \(entry.card.collectorNumber)\(entry.finish == .foil ? " *F*" : "")"
}

/// Text, který umí načíst Moxfield, Archidekt a MTG Arena.
public func deckToText(_ deck: Deck) -> String {
    var parts: [String] = []
    if !deck.commander.isEmpty { parts.append((["Commander"] + deck.commander.map(lineFor)).joined(separator: "\n")) }
    parts.append((["Deck"] + deck.main.map(lineFor)).joined(separator: "\n"))
    if !deck.sideboard.isEmpty { parts.append((["Sideboard"] + deck.sideboard.map(lineFor)).joined(separator: "\n")) }
    return parts.joined(separator: "\n\n")
}
