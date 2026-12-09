import Foundation

// Edice a foil naskenované karty.
// Edice: karty od 2020 mají řádek „0123 R / MH3 • IT“ (přesně). Starší karty se poznají podle
// stopy na kartě: sběratelské číslo „123/350“ (2003–2019), jméno ilustrátora („Illus. John Avon“)
// a rok v copyrightu („© 1995 Wizards of the Coast“). Mezi printingy stejného jména a jazyka
// vyhraje ten, se kterým se shoduje nejvíc stop; bez stop nejnovější.
// Foil: v řádku edice je u foilu hvězdička místo tečky („MH3 ★ EN“); karta, která existuje jen
// ve foilu nebo jen bez něj, je jasná. Jinak foil z kamery spolehlivě poznat nejde, rozhodne
// přepínač „Skenuju foily“ v dávce.

/// Karta ze Scryfallu pro sken: `parseCard` plus ilustrátor, datum vydání a provedení
/// (`artist`, `releasedAt`, `finishes`), podle kterých se pozná edice a foil.
public func parseScanCard(_ raw: JSONValue) -> CardPrinting {
    var card = parseCard(raw)
    let object = raw.objectValue ?? [:]
    let front = object["card_faces"]?.arrayValue?.first?.objectValue ?? [:]
    if let artist = object["artist"]?.stringValue ?? front["artist"]?.stringValue { card.json["artist"] = .string(artist) }
    if let released = object["released_at"]?.stringValue { card.json["releasedAt"] = .string(released) }
    if let finishes = object["finishes"]?.arrayValue { card.json["finishes"] = .array(finishes.filter { $0.stringValue != nil }) }
    return card
}

public extension CardPrinting {
    var artist: String? { json["artist"]?.stringValue }
    var releasedAt: String? { json["releasedAt"]?.stringValue }
    /// Provedení, ve kterých printing existuje („nonfoil“, „foil“, „etched“); prázdné = neznámé.
    var finishes: [String] { json["finishes"]?.arrayValue?.compactMap(\.stringValue) ?? [] }
}

/// Stopy po edici a foilu vyčtené z textu karty.
public struct ScanClues: Hashable, Sendable {
    /// Řádek se sběratelským číslem (karty od 2020), i s hvězdičkou foilu.
    public var collectorLine: CollectorLine?
    /// Sběratelské číslo z „123/350“ (starší karty).
    public var number: String?
    /// Rok z copyrightu.
    public var year: Int?
    /// Text spodních řádků po `foldScanText` (hledá se v něm ilustrátor).
    public var footer: String
    /// Hvězdička v řádku edice = foil.
    public var foil: Bool?
}

nonisolated(unsafe) private let slashNumber = /(?:^|[^0-9])0*([0-9]{1,3})\s*\/\s*[0-9]{2,3}(?:[^0-9]|$)/
nonisolated(unsafe) private let starredSet = /^([A-Z0-9]{3,5})\s*[★☆✩✪✭*]\s*([A-Z]{2,3})\b/
nonisolated(unsafe) private let yearPattern = /(?:19|20)[0-9]{2}/

public func scanClues(_ lines: [String]) -> ScanClues {
    // Hvězdička u foilu: řádek edice se pro `parseCollectorLine` přepíše na tečku.
    var foil: Bool?
    let normalized = lines.map { line -> String in
        let upper = line.trimmingCharacters(in: .whitespaces).uppercased()
        guard upper.firstMatch(of: starredSet) != nil else { return line }
        foil = true
        return upper.replacing(/[★☆✩✪✭*]/, with: "•")
    }
    let collectorLine = parseCollectorLine(normalized.joined(separator: "\n"))
    if collectorLine != nil, foil == nil { foil = false }

    var number: String?
    var year: Int?
    let footerLines = lines.suffix(4)
    for line in footerLines {
        if number == nil, let match = line.firstMatch(of: slashNumber) { number = String(match.1) }
        let lower = line.lowercased()
        if lower.contains("©") || lower.contains("wizards") || lower.contains("(c)") || lower.contains("™") {
            let years = line.matches(of: yearPattern).compactMap { Int($0.output) }.filter { (1993...2035).contains($0) }
            if let last = years.max() { year = last }
        }
    }
    return ScanClues(
        collectorLine: collectorLine, number: number, year: year,
        footer: foldScanText(footerLines.joined(separator: " ")), foil: foil
    )
}

/// Kolik stop printing potvrzuje (číslo 3, ilustrátor 2, rok 1).
public func printingClueScore(_ card: CardPrinting, _ clues: ScanClues) -> Int {
    var score = 0
    if let number = clues.number, card.collectorNumber.lowercased() == number.lowercased() { score += 3 }
    if let artist = card.artist {
        // Příjmení (poslední slovo jména), ať nevadí „Illus.“ nebo zkomolené křestní jméno.
        // Stejné křestní jméno („Christopher Rush“ a „Christopher Moeller“) tak nic nerozhodne.
        if let surname = foldScanText(artist).split(separator: " ").last.map(String.init), surname.count >= 3,
           clues.footer.split(separator: " ").contains(Substring(surname)) {
            score += 2
        }
    }
    if let year = clues.year, let released = card.releasedAt.flatMap({ Int($0.prefix(4)) }), abs(released - year) <= 1 {
        score += 1
    }
    return score
}

/// Printingy seřazené podle shody se stopami, při shodě v původním pořadí (nejnovější první).
public func rankPrintings(_ printings: [CardPrinting], _ clues: ScanClues) -> [CardPrinting] {
    printings.enumerated()
        .map { (index: $0.offset, card: $0.element, score: printingClueScore($0.element, clues)) }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        .map(\.card)
}

/// Je karta foil? Hvězdička v řádku edice, nebo printing existuje jen v jednom provedení.
/// `nil` = nejde poznat (rozhodne přepínač dávky).
public func scannedFoil(_ card: CardPrinting, _ clues: ScanClues) -> Bool? {
    let finishes = Set(card.finishes)
    if finishes == ["foil"] || finishes == ["foil", "etched"] || finishes == ["etched"] { return true }
    if finishes == ["nonfoil"] { return false }
    return clues.foil
}
