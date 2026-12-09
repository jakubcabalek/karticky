import Foundation

// Import a export sbírky v CSV (docs/swiftui-plan.md, fáze 6). Umí exporty z ManaBoxu, Moxfieldu,
// Dragon Shieldu, Delver Lens, Archidektu, Deckboxu a TCGplayeru; sloupce se poznají podle hlavičky,
// takže projde i jiná aplikace se stejně pojmenovanými sloupci. Síť (dohledání karet na Scryfallu)
// je v aplikaci; tady je jen čtení textu, párování s nalezenými kartami a zápis do knihovny.

/// Odkud CSV nejspíš je (podle hlavičky). Jen pro popisek v náhledu, čte se vždy podle sloupců.
public enum CSVSource: String, Sendable, CaseIterable {
    case karticky, manabox, moxfield, dragonShield, delver, archidekt, deckbox, tcgplayer, other

    public var label: String {
        switch self {
        case .karticky: "Kartičky"
        case .manabox: "ManaBox"
        case .moxfield: "Moxfield"
        case .dragonShield: "Dragon Shield"
        case .delver: "Delver Lens"
        case .archidekt: "Archidekt"
        case .deckbox: "Deckbox"
        case .tcgplayer: "TCGplayer"
        case .other: "CSV"
        }
    }
}

/// Stav karty jako na Cardmarketu (bez „Mint“ a „Excellent“ zvlášť: ty spadnou do NM a LP).
public enum CardCondition: String, Sendable, CaseIterable, Codable {
    case nm = "NM", lp = "LP", mp = "MP", hp = "HP", dmg = "DMG"

    public var label: String {
        switch self {
        case .nm: "Téměř nová"
        case .lp: "Lehce hraná"
        case .mp: "Hraná"
        case .hp: "Hodně hraná"
        case .dmg: "Poškozená"
        }
    }

    /// Stav z textu jiné aplikace („Near Mint“, „near_mint“, „NM“, „Excellent“ …); neznámý = `nil`.
    public init?(parsing text: String) {
        let key = text.lowercased().filter { $0.isLetter }
        switch key {
        case "m", "mint", "nm", "nearmint", "nm/m", "nmm": self = .nm
        case "ex", "excellent", "lp", "lightlyplayed", "lightplayed", "slightlyplayed", "sp", "good", "gd", "vg", "verygood":
            self = .lp
        case "mp", "moderatelyplayed", "played", "pl": self = .mp
        case "hp", "heavilyplayed", "heavyplayed", "poor", "po": self = .hp
        case "d", "dmg", "damaged": self = .dmg
        default: return nil
        }
    }
}

/// Jeden řádek importu, jak ho přečteme z CSV, ještě bez karty ze Scryfallu.
public struct ImportRow: Hashable, Sendable {
    /// Číslo řádku v souboru (od 1, s hlavičkou), pro hlášky „řádek 12“.
    public var line: Int
    public var quantity: Int
    public var name: String
    public var setCode: String?
    public var collectorNumber: String?
    public var scryfallId: String?
    public var finish: Finish
    /// Kód jazyka jako na Scryfallu („en“, „it“, „de“ …), `nil` = neuvedeno.
    public var lang: String?
    public var condition: CardCondition?
    /// Šanon nebo seznam z jiné aplikace (ManaBox „Binder Name“, Moxfield „Tags“ …).
    public var binder: String?

    public init(
        line: Int, quantity: Int, name: String, setCode: String? = nil, collectorNumber: String? = nil,
        scryfallId: String? = nil, finish: Finish = .nonfoil, lang: String? = nil, condition: CardCondition? = nil,
        binder: String? = nil
    ) {
        self.line = line
        self.quantity = quantity
        self.name = name
        self.setCode = setCode
        self.collectorNumber = collectorNumber
        self.scryfallId = scryfallId
        self.finish = finish
        self.lang = lang
        self.condition = condition
        self.binder = binder
    }

    /// Jak se zeptat Scryfallu: id je přesné (i jazyk), pak edice + číslo, pak jméno (v edici).
    public var identifier: CardIdentifier {
        if let scryfallId { return .id(scryfallId) }
        if let setCode, let collectorNumber { return .setNumber(set: setCode, number: collectorNumber) }
        return .name(name, set: setCode)
    }
}

/// Přečtené CSV: zdroj, řádky a co se přečíst nedalo.
public struct CSVImport: Hashable, Sendable {
    public var source: CSVSource
    public var rows: [ImportRow]
    /// Řádky, které nejdou použít: číslo řádku a proč.
    public var skipped: [SkippedRow]

    public var totalCards: Int { rows.reduce(0) { $0 + $1.quantity } }
}

public struct SkippedRow: Hashable, Sendable {
    public var line: Int
    public var reason: String
}

public enum CSVImportError: Error, Equatable, Sendable, LocalizedError {
    case empty
    /// V hlavičce není sloupec se jménem karty ani s id Scryfallu.
    case noNameColumn

    public var errorDescription: String? {
        switch self {
        case .empty: "Soubor je prázdný."
        case .noNameColumn: "V souboru chybí sloupec se jménem karty (Name)."
        }
    }
}

// MARK: - Čtení CSV

/// CSV podle RFC 4180: uvozovky, zdvojené uvozovky, nové řádky uvnitř uvozovek, CRLF.
/// Oddělovač se pozná z první řádky (čárka, středník nebo tabulátor). Řádek „sep=;“ z Excelu
/// (Dragon Shield) nastaví oddělovač a přeskočí se. BOM na začátku se zahodí.
public func parseCSV(_ text: String) -> [[String]] {
    var body = Substring(text)
    if body.hasPrefix("\u{FEFF}") { body = body.dropFirst() }
    var separator: Character = ","
    let firstLine = body.prefix { $0 != "\n" && $0 != "\r" }
    let trimmedFirst = firstLine.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
    if trimmedFirst.lowercased().hasPrefix("sep="), let sep = trimmedFirst.dropFirst(4).first {
        separator = sep
        body = body.dropFirst(firstLine.count).drop { $0 == "\r" || $0 == "\n" }
    } else {
        let candidates: [Character] = [",", ";", "\t"]
        let counts = candidates.map { candidate in firstLine.filter { $0 == candidate }.count }
        if let best = counts.indices.max(by: { counts[$0] < counts[$1] }), counts[best] > 0 {
            separator = candidates[best]
        }
    }

    var rows: [[String]] = []
    var row: [String] = []
    var field = ""
    var quoted = false
    var index = body.startIndex
    while index < body.endIndex {
        let char = body[index]
        if quoted {
            if char == "\"" {
                let next = body.index(after: index)
                if next < body.endIndex, body[next] == "\"" {
                    field.append("\"")
                    index = next
                } else {
                    quoted = false
                }
            } else {
                field.append(char)
            }
        } else if char == "\"" && field.isEmpty {
            quoted = true
        } else if char == separator {
            row.append(field)
            field = ""
        } else if char == "\n" || char == "\r" || char == "\r\n" {
            row.append(field)
            rows.append(row)
            row = []
            field = ""
        } else {
            field.append(char)
        }
        index = body.index(after: index)
    }
    if !field.isEmpty || !row.isEmpty {
        row.append(field)
        rows.append(row)
    }
    return rows.filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
}

/// Jazyk z textu jiné aplikace („Italian“, „IT“, „Deutsch“, „it“) → kód Scryfallu.
public func parseLanguage(_ text: String) -> String? {
    let key = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !key.isEmpty else { return nil }
    let names: [String: String] = [
        "english": "en", "italian": "it", "italiano": "it", "german": "de", "deutsch": "de", "french": "fr",
        "français": "fr", "francais": "fr", "spanish": "es", "español": "es", "espanol": "es", "portuguese": "pt",
        "português": "pt", "portugues": "pt", "japanese": "ja", "korean": "ko", "russian": "ru",
        "chinese simplified": "zhs", "simplified chinese": "zhs", "chinese traditional": "zht",
        "traditional chinese": "zht", "chinese": "zhs", "phyrexian": "ph", "latin": "la", "hebrew": "he",
        "arabic": "ar", "sanskrit": "sa", "ancient greek": "grc", "quenya": "qya",
        "jp": "ja", "kr": "ko", "cs": "zhs", "ct": "zht", "zh-cn": "zhs", "zh-tw": "zht", "zh_cn": "zhs", "zh_tw": "zht",
        "sp": "es", "ge": "de", "fra": "fr", "ita": "it", "deu": "de", "ger": "de", "eng": "en"
    ]
    if let code = names[key] { return code }
    let codes: Set = ["en", "it", "de", "fr", "es", "pt", "ja", "ko", "ru", "zhs", "zht", "ph", "la", "he", "ar", "sa", "grc", "qya"]
    return codes.contains(key) ? key : nil
}

/// Foil z textu („foil“, „etched“, „Yes“, „true“, „1“; Dragon Shield „Printing: Foil“).
func parseFoil(_ text: String) -> Bool {
    let key = text.trimmingCharacters(in: .whitespaces).lowercased()
    return ["foil", "etched", "yes", "y", "true", "1", "x", "foiled", "premium"].contains(key)
}

/// Sloupce, které z hlavičky umíme použít. Názvy se porovnávají malými písmeny bez mezer a podtržítek.
private struct CSVColumns {
    var quantity: Int?
    var name: Int?
    var setCode: Int?
    /// „Edition“/„Set“: někde kód (Moxfield „neo“), jinde celé jméno (Deckbox). Kód je krátký.
    var setAmbiguous: Int?
    var collectorNumber: Int?
    var scryfallId: Int?
    var foil: Int?
    var finish: Int?
    var language: Int?
    var condition: Int?
    var binder: Int?

    init(header: [String]) {
        let keys = header.map { $0.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "#" } }
        func find(_ names: [String]) -> Int? {
            for name in names { if let index = keys.firstIndex(of: name) { return index } }
            return nil
        }
        quantity = find(["quantity", "count", "qty", "amount", "copies", "totalqty", "have", "number of cards"])
        name = find(["name", "cardname", "card", "englishname", "title"])
        setCode = find(["setcode", "editioncode", "expansioncode", "setid", "edcode"])
        setAmbiguous = find(["edition", "set", "expansion"])
        collectorNumber = find(["collectornumber", "cardnumber", "collector#", "cn", "number", "collectornum", "no"])
        scryfallId = find(["scryfallid", "scryfalluuid", "scryfallcardid"])
        foil = find(["foil", "isfoil"])
        finish = find(["finish", "printing", "variant", "foiling"])
        language = find(["language", "lang", "cardlanguage"])
        condition = find(["condition", "cond", "cardcondition"])
        binder = find(["bindername", "binder", "list", "folder", "foldername", "tags", "location"])
    }
}

/// Zdroj podle charakteristických sloupců.
func detectSource(_ header: [String]) -> CSVSource {
    let keys = Set(header.map { $0.lowercased().filter { $0.isLetter } })
    if keys.contains("kartickyklic") || keys.contains("karticky") { return .karticky }
    if keys.contains("manaboxid") { return .manabox }
    if keys.contains("tradelistcount") { return .moxfield }
    if keys.contains("foldername") && keys.contains("printing") { return .dragonShield }
    if keys.contains("editioncode") && keys.contains("finish") { return .archidekt }
    if keys.contains("tradelistcount") || keys.contains("myprice") { return .deckbox }
    if keys.contains("tcgplayerid") || keys.contains("productid") { return .tcgplayer }
    if keys.contains("delverid") || keys.contains("delverlens") || keys.contains("listname") { return .delver }
    return .other
}

/// Přečte export sbírky. Řádek bez jména i id, nebo s nulovým počtem, se přeskočí s důvodem.
public func parseCollectionCSV(_ text: String) throws -> CSVImport {
    let table = parseCSV(text)
    guard let header = table.first else { throw CSVImportError.empty }
    let columns = CSVColumns(header: header)
    guard columns.name != nil || columns.scryfallId != nil else { throw CSVImportError.noNameColumn }
    var rows: [ImportRow] = []
    var skipped: [SkippedRow] = []
    for (offset, cells) in table.dropFirst().enumerated() {
        let line = offset + 2
        func cell(_ index: Int?) -> String? {
            guard let index, index < cells.count else { return nil }
            let value = cells[index].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        let name = cell(columns.name) ?? ""
        let scryfallId = cell(columns.scryfallId).flatMap { isScryfallId($0) ? $0.lowercased() : nil }
        guard !name.isEmpty || scryfallId != nil else {
            skipped.append(SkippedRow(line: line, reason: "chybí jméno karty"))
            continue
        }
        var quantity = 1
        if let raw = cell(columns.quantity) {
            guard let number = Double(raw.replacingOccurrences(of: ",", with: ".")), number.isFinite else {
                skipped.append(SkippedRow(line: line, reason: "počet „\(raw)“ není číslo"))
                continue
            }
            guard number >= 1 else {
                skipped.append(SkippedRow(line: line, reason: "počet je 0"))
                continue
            }
            quantity = Int(min(number, 100_000))
        }
        var setCode = cell(columns.setCode)
        if setCode == nil, let edition = cell(columns.setAmbiguous), isSetCode(edition) { setCode = edition }
        let foil = cell(columns.foil).map(parseFoil) ?? false
        let finishFoil = cell(columns.finish).map(parseFoil) ?? false
        let binder = cell(columns.binder).map { raw in
            // Moxfield „Tags“ může mít víc štítků oddělených čárkou; šanon je první.
            raw.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? raw
        }
        rows.append(ImportRow(
            line: line, quantity: quantity, name: name,
            setCode: setCode?.lowercased(),
            collectorNumber: cell(columns.collectorNumber),
            scryfallId: scryfallId,
            finish: foil || finishFoil ? .foil : .nonfoil,
            lang: cell(columns.language).flatMap(parseLanguage),
            condition: cell(columns.condition).flatMap(CardCondition.init(parsing:)),
            binder: binder.flatMap { $0.isEmpty ? nil : $0 }
        ))
    }
    return CSVImport(source: detectSource(header), rows: rows, skipped: skipped)
}

/// Kód edice: 2–6 znaků bez mezer, celý malými nebo celý velkými písmeny („neo“, „PLST“, „30A“).
/// „Ixalan“ nebo „Mirage“ (Deckbox píše do Edition jméno) kód není.
func isSetCode(_ text: String) -> Bool {
    guard (2...6).contains(text.count), text.allSatisfy({ $0.isLetter || $0.isNumber }) else { return false }
    return text == text.lowercased() || text == text.uppercased()
}

/// Id Scryfallu je UUID.
func isScryfallId(_ text: String) -> Bool {
    UUID(uuidString: text) != nil
}

// MARK: - Párování s kartami ze Scryfallu

/// Řádek importu a karta, která k němu patří (`nil` = Scryfall ji nenašel).
public struct ImportMatch: Hashable, Sendable {
    public var row: ImportRow
    public var card: CardPrinting?
}

/// Spáruje řádky s kartami z `/cards/collection` (Scryfall vrací nalezené bez vazby na dotaz).
/// Pořadí: id, edice + číslo, jméno v edici, jméno. U oboustranných karet stačí přední strana
/// („Delver of Secrets“ najde „Delver of Secrets // Insectile Aberration“).
public func matchImport(_ rows: [ImportRow], _ found: [CardPrinting]) -> [ImportMatch] {
    var byId: [String: CardPrinting] = [:]
    var bySetNumber: [String: CardPrinting] = [:]
    var byNameSet: [String: CardPrinting] = [:]
    var byName: [String: CardPrinting] = [:]
    for card in found {
        byId[card.id.lowercased()] = card
        bySetNumber["\(card.set.lowercased())|\(card.collectorNumber.lowercased())"] = card
        for name in nameKeys(card.name) + (card.printedName.map(nameKeys) ?? []) {
            byNameSet["\(name)|\(card.set.lowercased())"] = byNameSet["\(name)|\(card.set.lowercased())"] ?? card
            byName[name] = byName[name] ?? card
        }
    }
    return rows.map { row in
        let name = normalizedName(row.name)
        var card: CardPrinting?
        if let id = row.scryfallId { card = byId[id] }
        if card == nil, let set = row.setCode, let number = row.collectorNumber {
            card = bySetNumber["\(set)|\(number.lowercased())"]
        }
        if card == nil, let set = row.setCode { card = byNameSet["\(name)|\(set)"] }
        if card == nil, !name.isEmpty { card = byName[name] }
        return ImportMatch(row: row, card: card)
    }
}

/// Celé jméno i přední strana oboustranné karty.
private func nameKeys(_ name: String) -> [String] {
    let full = normalizedName(name)
    let parts = name.components(separatedBy: " // ")
    return parts.count > 1 ? [full, normalizedName(parts[0])] : [full]
}

private func normalizedName(_ name: String) -> String {
    name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        .trimmingCharacters(in: .whitespaces)
}

/// Řádky, které po hromadném dotazu potřebují ještě jeden dotaz na printing v jazyce řádku
/// (Scryfall podle edice a čísla vrací anglickou verzi). Řádky s id Scryfallu jazyk už mají.
public func needsLanguageLookup(_ match: ImportMatch) -> Bool {
    guard let card = match.card, let lang = match.row.lang, match.row.scryfallId == nil else { return false }
    return lang != card.lang
}

/// Zapíše spárované řádky do seznamu: stejný printing a provedení sečte, stav a šanon z CSV
/// dostane řádek, který je ještě nemá. Vrací nový seznam.
public func applyImport(_ list: [CardEntry], _ matches: [ImportMatch], now: String) -> [CardEntry] {
    var result = list
    for match in matches {
        guard let card = match.card else { continue }
        result = addCard(result, card, quantity: match.row.quantity, finish: match.row.finish, now: now)
        let key = entryKey(card.id, match.row.finish)
        if let condition = match.row.condition {
            result = result.map { entry in
                guard entry.key == key, entry.condition == nil else { return entry }
                var updated = entry
                updated.condition = condition
                return updated
            }
        }
        if let binder = match.row.binder {
            result = result.map { entry in
                guard entry.key == key, entry.binder == nil else { return entry }
                var updated = entry
                updated.binder = binder
                return updated
            }
        }
    }
    return result
}

// MARK: - Export

/// Formát exportu. ManaBox umí načíst Moxfield, Archidekt, Dragon Shield i Delver; Moxfield je
/// nejrozšířenější pro balíčky. Oba formáty Kartičky umí zase načíst.
public enum CSVExportFormat: String, Sendable, CaseIterable {
    case manabox, moxfield

    public var label: String {
        switch self {
        case .manabox: "ManaBox"
        case .moxfield: "Moxfield"
        }
    }
}

/// Celý seznam jako CSV (UTF-8, čárky, uvozovky kde je třeba, řádky CRLF jako Excel).
public func exportCollectionCSV(_ list: [CardEntry], format: CSVExportFormat) -> String {
    var lines: [[String]] = []
    switch format {
    case .manabox:
        lines.append([
            "Binder Name", "Name", "Set code", "Set name", "Collector number", "Foil", "Rarity", "Quantity",
            "Scryfall ID", "Condition", "Language"
        ])
        for entry in list {
            let card = entry.card
            lines.append([
                entry.binder ?? "", card.name, card.set.uppercased(), card.setName, card.collectorNumber,
                entry.finish == .foil ? "foil" : "normal", card.rarity, String(entry.quantity), card.id,
                manaboxCondition(entry.condition), languageName(card.lang)
            ])
        }
    case .moxfield:
        lines.append([
            "Count", "Tradelist Count", "Name", "Edition", "Condition", "Language", "Foil", "Tags",
            "Last Modified", "Collector Number", "Alter", "Proxy", "Purchase Price"
        ])
        for entry in list {
            let card = entry.card
            lines.append([
                String(entry.quantity), entry.binder == tradeBinder ? String(entry.quantity) : "0", card.name,
                card.set.lowercased(), moxfieldCondition(entry.condition), languageName(card.lang),
                entry.finish == .foil ? "foil" : "", entry.binder ?? "", entry.addedAt ?? "", card.collectorNumber,
                "False", "False", ""
            ])
        }
    }
    return lines.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
}

private func csvField(_ value: String) -> String {
    guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == ";" }) else { return value }
    return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

private func manaboxCondition(_ condition: CardCondition?) -> String {
    switch condition ?? .nm {
    case .nm: "near_mint"
    case .lp: "light_played"
    case .mp: "played"
    case .hp: "heavily_played"
    case .dmg: "damaged"
    }
}

private func moxfieldCondition(_ condition: CardCondition?) -> String {
    switch condition ?? .nm {
    case .nm: "Near Mint"
    case .lp: "Lightly Played"
    case .mp: "Moderately Played"
    case .hp: "Heavily Played"
    case .dmg: "Damaged"
    }
}

private func languageName(_ code: String) -> String {
    let names = [
        "en": "English", "it": "Italian", "de": "German", "fr": "French", "es": "Spanish", "pt": "Portuguese",
        "ja": "Japanese", "ko": "Korean", "ru": "Russian", "zhs": "Chinese Simplified", "zht": "Chinese Traditional",
        "ph": "Phyrexian"
    ]
    return names[code] ?? "English"
}
