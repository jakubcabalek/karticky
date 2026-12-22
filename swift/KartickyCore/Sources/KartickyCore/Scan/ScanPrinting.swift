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
    // Karta pod jiným jménem („Godzilla“ místo „Zilortha“): na kartě je vytištěné tohle.
    if let flavor = object["flavor_name"]?.stringValue ?? front["flavor_name"]?.stringValue { card.json["flavorName"] = .string(flavor) }
    if let finishes = object["finishes"]?.arrayValue { card.json["finishes"] = .array(finishes.filter { $0.stringValue != nil }) }
    return card
}

public extension CardPrinting {
    var artist: String? { json["artist"]?.stringValue }
    var flavorName: String? { json["flavorName"]?.stringValue }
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
    public var footer = ""
    /// Hvězdička v řádku edice = foil.
    public var foil: Bool?
}

nonisolated(unsafe) private let slashNumber = /(?:^|[^0-9])0*([0-9]{1,3})\s*\/\s*[0-9]{2,3}(?:[^0-9]|$)/
nonisolated(unsafe) private let setLine = /(?:^|\s)([A-Z0-9]{3,5})\s*([•·∙*.\-+°★☆✩✪✭]?)\s*([A-Z]{2,3})(?:[^A-Z]|$)/
nonisolated(unsafe) private let numberLine = /^(?:([CURMSLTP])\s*)?([0-9OIL]{1,4})([A-Z]?)(?:\s*\/\s*([0-9OIL]{1,4}))?(?:\s+([CURMSLTP]))?(?:\s|$)/
nonisolated(unsafe) private let yearPattern = /(?:19|20)[0-9]{2}/

public func scanClues(_ lines: [String]) -> ScanClues {
    let edition = scanCollectorLine(lines)

    var number: String?
    var year: Int?
    let footerLines = lines.suffix(6)
    for line in footerLines {
        if number == nil, let match = line.firstMatch(of: slashNumber) { number = String(match.1) }
        let lower = line.lowercased()
        if lower.contains("©") || lower.contains("wizards") || lower.contains("(c)") || lower.contains("™") {
            let years = line.matches(of: yearPattern).compactMap { Int($0.output) }.filter { (1993...2035).contains($0) }
            if let last = years.max() { year = last }
        }
    }
    return ScanClues(
        collectorLine: edition?.line, number: number, year: year,
        footer: foldScanText(footerLines.joined(separator: " ")), foil: edition?.foil
    )
}

/// Řádek se sběratelským číslem i s chybami OCR. Číslo a vzácnost jsou v obojím pořadí: do roku 2023
/// „0123 R“, novější karty „R 0123“. Tečka mezi edicí a jazykem se čte různě nebo vůbec, u foilu je tam
/// hvězdička. Řádky čísla a edice nemusí jít přesně po sobě.
func scanCollectorLine(_ lines: [String]) -> (line: CollectorLine, foil: Bool)? {
    let upper = lines.map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
    for index in upper.indices {
        for match in upper[index].matches(of: setLine) {
            guard let lang = printedLanguages[String(match.3)], match.1.contains(where: \.isLetter) else { continue }
            // Číslo bývá nad edicí, při nakloněné kartě i na řádku pod ní.
            for offset in [-1, 1, -2] where upper.indices.contains(index + offset) {
                guard let number = collectorNumber(upper[index + offset]) else { continue }
                return (CollectorLine(set: match.1.lowercased(), number: number, lang: lang), "*★☆✩✪✭".contains(match.2) && !match.2.isEmpty)
            }
        }
    }
    // Neznámá značka jazyka: aspoň edice a číslo.
    return parseCollectorLine(lines.joined(separator: "\n")).map { ($0, false) }
}

/// „0123 R“, „R 0123“, „0123/280 R“, „0123“ → „123“; jiný text (rok, síla 3/3) = `nil`.
private func collectorNumber(_ line: String) -> String? {
    guard let match = line.firstMatch(of: numberLine), match.2.contains(where: \.isNumber) else { return nil }
    let digits = match.2.replacing("O", with: "0").replacing("I", with: "1").replacing("L", with: "1")
    var suffix = String(match.3)
    // „0123R“ bez mezery: R je vzácnost, ne přípona čísla.
    var rarity = match.1 != nil || match.5 != nil
    if digits.count == 4, !suffix.isEmpty, "CURMSLTP".contains(suffix) {
        suffix = ""
        rarity = true
    }
    let plain = match.4 == nil && digits.count >= 3 && match.0.count == line.count
    guard rarity || plain || (match.4?.count ?? 0) >= 3 else { return nil }
    let number = digits.drop { $0 == "0" }
    return number.isEmpty ? nil : number + suffix.lowercased()
}

/// Kolik stop printing potvrzuje (ilustrace 4, číslo 3, ilustrátor 2, rok 1). `illustration`: ilustrace
/// poznaná z obrázku (`ArtIndex`).
public func printingClueScore(_ card: CardPrinting, _ clues: ScanClues, illustration: String? = nil) -> Int {
    var score = 0
    if let illustration, card.illustrationId == illustration { score += 4 }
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
/// `tied`: kolik prvních má stejnou shodu (víc než jeden = edice je jen odhad).
func rankPrintings(
    _ printings: [CardPrinting], _ clues: ScanClues, illustration: String? = nil
) -> (cards: [CardPrinting], tied: Int) {
    let ranked = printings.enumerated()
        .map { (index: $0.offset, card: $0.element, score: printingClueScore($0.element, clues, illustration: illustration)) }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
    return (ranked.map(\.card), ranked.prefix { $0.score == ranked[0].score }.count)
}

/// Je karta foil? Hvězdička v řádku edice, nebo printing existuje jen v jednom provedení.
/// `nil` = nejde poznat (rozhodne přepínač dávky).
public func scannedFoil(_ card: CardPrinting, _ clues: ScanClues) -> Bool? {
    let finishes = Set(card.finishes)
    if finishes == ["foil"] || finishes == ["foil", "etched"] || finishes == ["etched"] { return true }
    if finishes == ["nonfoil"] { return false }
    return clues.foil
}
