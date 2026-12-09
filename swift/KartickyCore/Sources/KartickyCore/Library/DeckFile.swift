import Foundation

// Soubor s balíčkem → text seznamu, který umí `parseDecklist`. Umí:
// - textový seznam (Moxfield, Archidekt, MTG Arena, MTGO .txt) – beze změny,
// - CSV z Moxfieldu, Archidektu, ManaBoxu, Deckboxu … (sloupec jména, počtu, edice, čísla, foil,
//   volitelně sekce: Board / Section / Categories / Binder),
// - MTGO .dek (XML s `<Cards Quantity="4" Sideboard="false" Name="…"/>`),
// - Forge / XMage .dck (`[metadata] Name=…`, `[Commander]`, `[Main]`, `[Sideboard]`, „1 Sol Ring|C21“).

/// Přečtený soubor: text seznamu a navržené jméno balíčku (z obsahu nebo z názvu souboru).
public struct DeckFile: Hashable, Sendable {
    public var text: String
    public var name: String?

    public init(text: String, name: String? = nil) {
        self.text = text
        self.name = name
    }
}

/// Převede obsah souboru na seznam karet. `fileName` dává jméno balíčku, když ho soubor nemá.
public func readDeckFile(_ content: String, fileName: String? = nil) -> DeckFile {
    var text = content
    if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
    text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    let fallbackName = fileName.map { ($0 as NSString).deletingPathExtension }.flatMap { $0.isEmpty ? nil : $0 }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

    if trimmed.hasPrefix("<"), let dek = readDek(trimmed) {
        return DeckFile(text: dek, name: fallbackName)
    }
    if trimmed.contains("[metadata]") || trimmed.range(of: #"(?m)^\[(main|commander|sideboard)\]"#, options: [.regularExpression, .caseInsensitive]) != nil {
        return readForge(trimmed, fallbackName: fallbackName)
    }
    if let csv = readDeckCSV(trimmed) {
        return DeckFile(text: csv, name: fallbackName)
    }
    return DeckFile(text: trimmed, name: fallbackName)
}

// MARK: - MTGO .dek

private func readDek(_ xml: String) -> String? {
    guard xml.contains("<Cards") else { return nil }
    var main: [String] = []
    var side: [String] = []
    let pattern = try! NSRegularExpression(pattern: #"<Cards\b([^>]*)/?>"#)
    let attribute = try! NSRegularExpression(pattern: #"(\w+)\s*=\s*"([^"]*)""#)
    for match in pattern.matches(in: xml, range: NSRange(xml.startIndex..., in: xml)) {
        guard let range = Range(match.range(at: 1), in: xml) else { continue }
        let attrs = String(xml[range])
        var values: [String: String] = [:]
        for item in attribute.matches(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)) {
            guard let key = Range(item.range(at: 1), in: attrs), let value = Range(item.range(at: 2), in: attrs) else { continue }
            values[attrs[key].lowercased()] = xmlUnescape(String(attrs[value]))
        }
        guard let name = values["name"], !name.isEmpty else { continue }
        let line = "\(Int(values["quantity"] ?? "1") ?? 1) \(name)"
        if values["sideboard"]?.lowercased() == "true" { side.append(line) } else { main.append(line) }
    }
    guard !main.isEmpty || !side.isEmpty else { return nil }
    var parts = [(["Deck"] + main).joined(separator: "\n")]
    if !side.isEmpty { parts.append((["Sideboard"] + side).joined(separator: "\n")) }
    return parts.joined(separator: "\n\n")
}

private func xmlUnescape(_ text: String) -> String {
    text.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
        .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
}

// MARK: - Forge / XMage .dck

private func readForge(_ text: String, fallbackName: String?) -> DeckFile {
    var name: String?
    var output: [String] = []
    var inMetadata = false
    for raw in text.components(separatedBy: "\n") {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("["), line.hasSuffix("]") {
            let section = line.dropFirst().dropLast().lowercased()
            inMetadata = section == "metadata"
            if !inMetadata {
                if !output.isEmpty { output.append("") }
                switch section {
                case "commander": output.append("Commander")
                case "sideboard": output.append("Sideboard")
                case "main": output.append("Deck")
                default: output.append("Maybeboard")
                }
            }
            continue
        }
        if inMetadata {
            if line.lowercased().hasPrefix("name=") { name = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            continue
        }
        guard !line.isEmpty else { continue }
        // „1 Sol Ring|C21|1“: za svislicí je edice (a obrázek), seznam chce „(C21)“.
        let parts = line.components(separatedBy: "|")
        if parts.count > 1, !parts[1].isEmpty {
            output.append("\(parts[0]) (\(parts[1]))")
        } else {
            output.append(parts[0])
        }
    }
    return DeckFile(text: output.joined(separator: "\n"), name: name.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName)
}

// MARK: - CSV

/// CSV s hlavičkou → seznam po sekcích. Jen když je to opravdu tabulka (oddělovač a sloupec jména).
private func readDeckCSV(_ text: String) -> String? {
    guard let firstLine = text.components(separatedBy: "\n").first,
          firstLine.contains(",") || firstLine.contains(";") || firstLine.contains("\t"),
          let parsed = try? parseCollectionCSV(text), !parsed.rows.isEmpty
    else { return nil }
    let table = parseCSV(text)
    let header = (table.first ?? []).map { $0.lowercased().filter { $0.isLetter } }
    let boardColumn = ["board", "section", "categories", "category", "zone", "deck"].lazy.compactMap { header.firstIndex(of: $0) }.first
    var sections: [String: [String]] = [:]
    for row in parsed.rows {
        let cells = row.line - 1 < table.count ? table[row.line - 1] : []
        let label = (boardColumn.flatMap { $0 < cells.count ? cells[$0] : nil } ?? row.binder ?? "").lowercased()
        let section: String
        if label.contains("commander") {
            section = "Commander"
        } else if label.contains("side") {
            section = "Sideboard"
        } else if label.contains("maybe") || label.contains("consider") || label.contains("token") {
            section = "Maybeboard"
        } else {
            section = "Deck"
        }
        var line = "\(row.quantity) \(row.name)"
        if let set = row.setCode {
            line += " (\(set.uppercased()))"
            if let number = row.collectorNumber { line += " \(number)" }
        }
        if row.finish == .foil { line += " *F*" }
        sections[section, default: []].append(line)
    }
    return ["Commander", "Deck", "Sideboard", "Maybeboard"].compactMap { section in
        sections[section].map { ([section] + $0).joined(separator: "\n") }
    }.joined(separator: "\n\n")
}
