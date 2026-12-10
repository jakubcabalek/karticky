import Foundation

// Balíček z odkazu na Archidekt nebo Moxfield: místo exportu stačí vložit adresu balíčku.
// Tady je jen poznání odkazu, adresa API a čtení odpovědi do seznamu karet (stejný text, jaký
// umí `parseDecklist`, takže zbytek importu je společný); stahování dělá aplikace.

/// Odkud balíček je.
public enum DeckSite: String, Sendable {
    case archidekt, moxfield

    public var label: String {
        switch self {
        case .archidekt: "Archidekt"
        case .moxfield: "Moxfield"
        }
    }
}

/// Rozpoznaný odkaz na veřejný balíček.
public struct DeckLink: Hashable, Sendable {
    public var site: DeckSite
    /// Archidekt: číslo balíčku; Moxfield: veřejné id z adresy.
    public var id: String

    public init(site: DeckSite, id: String) {
        self.site = site
        self.id = id
    }

    /// Najde odkaz v textu („https://archidekt.com/decks/123456/jmeno“, „moxfield.com/decks/AbC-12“,
    /// i bez https a s textem okolo, jak ho pošle sdílení z aplikace). nil = žádný odkaz na balíček.
    public static func find(in text: String) -> DeckLink? {
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" || $0 == "\"" }) {
            if let link = parse(String(word)) { return link }
        }
        return nil
    }

    /// Je celý text jen odkaz na balíček (případně s mezerami okolo)? Pak se má rovnou načíst.
    public static func isOnlyLink(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.count == 1 && parse(String(words[0])) != nil
    }

    static func parse(_ word: String) -> DeckLink? {
        var address = word.trimmingCharacters(in: CharacterSet(charactersIn: "()[],.;"))
        if !address.lowercased().hasPrefix("http") { address = "https://" + address }
        guard let components = URLComponents(string: address), let rawHost = components.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let path = components.path.split(separator: "/").map(String.init)
        switch host {
        case "archidekt.com":
            // /decks/123456/jmeno, /decks/123456, /api/decks/123456/
            guard let index = path.firstIndex(of: "decks"), index + 1 < path.count else { return nil }
            let id = path[index + 1]
            guard !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return DeckLink(site: .archidekt, id: id)
        case "moxfield.com":
            // /decks/<publicId>, /decks/<publicId>/primer …
            guard path.count >= 2, path[0] == "decks" else { return nil }
            let id = path[1]
            guard id.count >= 4, id.count <= 64, id != "public", id != "personal",
                  id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
            return DeckLink(site: .moxfield, id: id)
        default:
            return nil
        }
    }

    /// Adresa JSON s balíčkem.
    public var apiURL: URL? {
        switch site {
        case .archidekt: URL(string: "https://archidekt.com/api/decks/\(id)/")
        case .moxfield: URL(string: "https://api2.moxfield.com/v3/decks/all/\(id)")
        }
    }

    /// Stránka balíčku pro člověka (do zprávy „otevři a stáhni export“).
    public var pageURL: URL? {
        switch site {
        case .archidekt: URL(string: "https://archidekt.com/decks/\(id)")
        case .moxfield: URL(string: "https://moxfield.com/decks/\(id)")
        }
    }

    /// Přečte odpověď API. nil = odpověď není balíček.
    public func read(_ json: JSONValue) -> LinkedDeck? {
        switch site {
        case .archidekt: LinkedDeck.archidekt(json)
        case .moxfield: LinkedDeck.moxfield(json)
        }
    }
}

/// Balíček stažený z odkazu: jméno, formát (když ho známe) a karty.
public struct LinkedDeck: Hashable, Sendable {
    public var name: String
    public var format: DeckFormat?
    public var lines: [DeckLine]

    public init(name: String, format: DeckFormat?, lines: [DeckLine]) {
        self.name = name
        self.format = format
        self.lines = lines
    }

    public var cardCount: Int { lines.reduce(0) { $0 + $1.quantity } }

    /// Seznam jako text pro pole importu (sekce Commander / Deck / Sideboard, „1 Sol Ring (C21) 263 *F*“).
    public var text: String {
        var parts: [String] = []
        for (board, title) in [(DeckBoard.commander, "Commander"), (.main, "Deck"), (.sideboard, "Sideboard")] {
            let rows = lines.filter { $0.board == board }.map(Self.row)
            if !rows.isEmpty { parts.append(([title] + rows).joined(separator: "\n")) }
        }
        return parts.joined(separator: "\n\n")
    }

    private static func row(_ line: DeckLine) -> String {
        var row = "\(line.quantity) \(line.name)"
        if let set = line.set {
            row += " (\(set.uppercased()))"
            if let number = line.number { row += " \(number)" }
        }
        if line.finish != .nonfoil { row += " *F*" }
        return row
    }

    /// Edice a číslo jen v podobě, kterou `parseDecklist` přečte; jinak se karta hledá jménem.
    private static func printing(set: String?, number: String?) -> (set: String?, number: String?) {
        guard let set = set?.lowercased(), (2...6).contains(set.count),
              set.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return (nil, nil)
        }
        guard let number, !number.isEmpty,
              number.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "★" || $0 == "-" }) else {
            return (set, nil)
        }
        return (set, number)
    }

    private static func cleanName(_ name: String) -> String {
        name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Archidekt (`/api/decks/<id>/`)

    /// Formáty Archidektu (`deckFormat` je číslo).
    static let archidektFormats: [Int: DeckFormat] = [
        1: .standard, 2: .modern, 3: .commander, 4: .legacy, 5: .vintage, 6: .pauper, 15: .pioneer,
    ]

    static func archidekt(_ json: JSONValue) -> LinkedDeck? {
        guard let cards = json["cards"]?.arrayValue else { return nil }
        // Kategorie mimo balíček (Maybeboard, Sideboard …) a kategorie velitele (isPremier).
        var excluded = Set<String>()
        var premier = Set<String>()
        for category in json["categories"]?.arrayValue ?? [] {
            guard let name = category["name"]?.stringValue else { continue }
            if category["includedInDeck"] == .bool(false) { excluded.insert(name) }
            if category["isPremier"] == .bool(true) { premier.insert(name) }
        }
        var lines: [DeckLine] = []
        for entry in cards {
            let card = entry["card"]
            guard let name = card?["oracleCard"]?["name"]?.stringValue ?? card?["displayName"]?.stringValue,
                  !cleanName(name).isEmpty else { continue }
            let quantity = Int(entry["quantity"]?.numberValue ?? 1)
            guard quantity > 0 else { continue }
            let categories = entry["categories"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let board: DeckBoard
            if categories.contains(where: { premier.contains($0) || $0.lowercased() == "commander" }) {
                board = .commander
            } else if let first = categories.first, excluded.contains(first) {
                // Sideboard zůstane sideboardem, ostatní mimo balíček (Maybeboard …) se vynechá.
                guard first.lowercased().contains("side") else { continue }
                board = .sideboard
            } else {
                board = .main
            }
            let modifier = entry["modifier"]?.stringValue?.lowercased() ?? "normal"
            let (set, number) = printing(set: card?["edition"]?["editioncode"]?.stringValue,
                                         number: card?["collectorNumber"]?.stringValue)
            lines.append(DeckLine(quantity: quantity, name: cleanName(name), set: set, number: number,
                                  finish: modifier == "normal" ? .nonfoil : .foil, board: board))
        }
        let format = json["deckFormat"]?.numberValue.flatMap { archidektFormats[Int($0)] }
        return LinkedDeck(name: cleanName(json["name"]?.stringValue ?? ""), format: format, lines: lines)
    }

    // MARK: Moxfield (`api2.moxfield.com/v3/decks/all/<id>`)

    static func moxfield(_ json: JSONValue) -> LinkedDeck? {
        guard let boards = json["boards"]?.objectValue else { return nil }
        var lines: [DeckLine] = []
        for (key, board) in [("commanders", DeckBoard.commander), ("companions", .commander),
                             ("mainboard", .main), ("sideboard", .sideboard)] {
            guard let cards = boards[key]?["cards"]?.objectValue else { continue }
            var rows: [DeckLine] = []
            for entry in cards.values {
                let card = entry["card"]
                guard let name = card?["name"]?.stringValue, !cleanName(name).isEmpty else { continue }
                let quantity = Int(entry["quantity"]?.numberValue ?? 1)
                guard quantity > 0 else { continue }
                let finish = entry["finish"]?.stringValue?.lowercased() ?? "nonfoil"
                let (set, number) = printing(set: card?["set"]?.stringValue, number: card?["cn"]?.stringValue)
                rows.append(DeckLine(quantity: quantity, name: cleanName(name), set: set, number: number,
                                     finish: finish == "nonfoil" ? .nonfoil : .foil, board: board))
            }
            // Moxfield posílá karty jako slovník bez pořadí: seřadit podle jména.
            lines += rows.sorted { $0.name.lowercased() < $1.name.lowercased() }
        }
        let format = json["format"]?.stringValue.flatMap { DeckFormat(rawValue: $0.lowercased()) }
        return LinkedDeck(name: cleanName(json["name"]?.stringValue ?? ""), format: format, lines: lines)
    }
}
