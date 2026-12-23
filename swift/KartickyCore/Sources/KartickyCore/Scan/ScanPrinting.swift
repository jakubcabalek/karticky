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
    /// Kód edice a jazyk z řádku „MH3 • IT“, i když se číslo nad ním nepřečetlo.
    public var set: String?
    public var lang: String?
    /// Sběratelské číslo: „123/350“ starších karet, nebo číslo bez přečtené edice.
    public var number: String?
    /// Rok z copyrightu.
    public var year: Int?
    /// Text spodních řádků po `foldScanText` (hledá se v něm ilustrátor).
    public var footer = ""
    /// Hvězdička v řádku edice = foil.
    public var foil: Bool?
}

nonisolated(unsafe) private let slashNumber = /(?:^|[^0-9])0*([0-9]{1,3})\s*\/\s*[0-9]{2,3}(?:[^0-9]|$)/
/// Edice a jazyk s tečkou mezi nimi; `\s+` místo ní jen na začátku řádku a s přesně třemi znaky edice,
/// jinak by se edice vyčetla i z běžného textu.
nonisolated(unsafe) private let dottedSet = /(?:^|\s)([A-Z0-9]{3,5})\s*([•·∙*.\-+°★☆✩✪✭])\s*([A-Z]{2,3})(?:[^A-Z]|$)/
nonisolated(unsafe) private let spacedSet = /^([A-Z0-9]{3})()\s+([A-Z]{2,3})(?:[^A-Z]|$)/
nonisolated(unsafe) private let numberLine =
    /^(?:([CURMSLTP])(\s*))?([0-9OQDILZSGB]{1,4})([A-Z]?)(?:\s*\/\s*([0-9OQDILZSGB]{1,4}))?(?:\s+([CURMSLTP]))?(?:\s|$)/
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
    // Číslo bez edice („0088 C“ a pod ním nečitelný řádek) aspoň rozliší tisky nalezené podle jména.
    let upper = footerLines.map(collectorText)
    if number == nil { number = upper.lazy.compactMap { collectorNumber($0, strict: true) }.first }
    let dotted = upper.lazy.compactMap { $0.firstMatch(of: dottedSet) }.first { printedLanguages[String($0.3)] != nil }
    return ScanClues(
        collectorLine: edition?.line, set: edition?.line.set ?? dotted.map { $0.1.lowercased() },
        lang: edition?.line.lang ?? dotted.flatMap { printedLanguages[String($0.3)] }, number: number, year: year,
        footer: foldScanText(footerLines.joined(separator: " ")), foil: edition?.foil
    )
}

/// Řádek se sběratelským číslem i s chybami OCR. Číslo a vzácnost jsou v obojím pořadí: do roku 2023
/// „0123 R“, novější karty „R 0123“. Tečka mezi edicí a jazykem se čte různě nebo vůbec, u foilu je tam
/// hvězdička. Řádky čísla a edice nemusí jít přesně po sobě.
func scanCollectorLine(_ lines: [String]) -> (line: CollectorLine, foil: Bool)? {
    let upper = lines.map(collectorText)
    // Řádek s tečkou je jistější než dvě slova vedle sebe.
    for (pattern, strict) in [(dottedSet, false), (spacedSet, true)] {
        for index in upper.indices {
            for match in upper[index].matches(of: pattern) {
                guard let lang = printedLanguages[String(match.3)], match.1.contains(where: \.isLetter) else { continue }
                // Číslo bývá nad edicí, při nakloněné kartě i na řádku pod ní.
                for offset in [-1, 1, -2] where upper.indices.contains(index + offset) {
                    guard let number = collectorNumber(upper[index + offset], strict: strict) else { continue }
                    return (CollectorLine(set: match.1.lowercased(), number: number, lang: lang), "*★☆✩✪✭".contains(match.2) && !match.2.isEmpty)
                }
            }
        }
    }
    // Neznámá značka jazyka: aspoň edice a číslo.
    return parseCollectorLine(upper.joined(separator: "\n")).map { ($0, false) }
}

/// Velká písmena; písmena azbuky, která vypadají jako latinka, na latinku (Vision čte „MКC“).
private func collectorText(_ line: String) -> String {
    let lookalikes: [Character: Character] = [
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "У": "Y", "Х": "X",
        "І": "I", "Ѕ": "S", "Ј": "J", "З": "3", "|": "I",
    ]
    return String(line.trimmingCharacters(in: .whitespaces).uppercased().map { lookalikes[$0] ?? $0 })
}

/// „0123 R“, „R 0123“, „0123/280 R“, „0123“ → „123“, „U19“ → „u19“; jiný text (rok, síla 3/3) = `nil`.
/// `strict`: jen číslo doplněné nulami nebo s vzácností či počtem karet v edici.
private func collectorNumber(_ line: String, strict: Bool = false) -> String? {
    guard let match = line.firstMatch(of: numberLine) else { return nil }
    let raw = match.3
    let spacedRarity = match.6 != nil || match.2?.isEmpty == false
    // Samá písmena podobná číslicím („QOBB“ = 0088) jen vedle vzácnosti a s nulou na začátku.
    guard raw.contains(where: \.isNumber) || (raw.count == 4 && spacedRarity && "OQD".contains(raw.first ?? " ")) else { return nil }
    let lookalikes: [Character: Character] = ["O": "0", "Q": "0", "D": "0", "I": "1", "L": "1", "Z": "2", "S": "5", "G": "6", "B": "8"]
    let digits = String(raw.map { lookalikes[$0] ?? $0 })
    // „U19“: písmeno patří k číslu (Ultimate Masters), „M0001“ je vzácnost bez mezery.
    if let letter = match.1, match.2?.isEmpty == true, digits.count < 3 {
        return strict ? nil : (letter + digits).lowercased()
    }
    var suffix = String(match.4)
    // „0123R“ bez mezery: R je vzácnost, ne přípona čísla.
    var rarity = match.1 != nil || match.6 != nil
    if digits.count == 4, !suffix.isEmpty, "CURMSLTP".contains(suffix) {
        suffix = ""
        rarity = true
    }
    if digits.count == 4, match.5 == nil, let year = Int(digits), (1993...2035).contains(year) { return nil }
    let total = match.5?.count ?? 0
    let plain = match.5 == nil && digits.count >= 3 && match.0.count == line.count && (!strict || digits.first == "0")
    guard (rarity && (!strict || digits.count >= 3)) || plain || total >= 3 else { return nil }
    let number = digits.drop { $0 == "0" }
    return number.isEmpty ? nil : number + suffix.lowercased()
}

/// Kolik stop printing potvrzuje (ilustrace 4, číslo 3, edice 3, ilustrátor 2, rok 2). `illustration`: ilustrace
/// poznaná z obrázku (`ArtIndex`).
public func printingClueScore(_ card: CardPrinting, _ clues: ScanClues, illustration: String? = nil) -> Int {
    var score = 0
    if let illustration, card.illustrationId == illustration { score += 4 }
    let sameNumber = (clues.number ?? clues.collectorLine?.number).map { card.collectorNumber.lowercased() == $0.lowercased() } ?? false
    if sameNumber { score += 3 }
    if let set = clues.set {
        // Promo má na kartě kód své edice bez „p“ („UMA“ u puma/U19), rozliší ho až číslo.
        if card.set == set { score += 3 } else if sameNumber, card.set == "p" + set { score += 1 }
    }
    if let artist = card.artist {
        // Příjmení (poslední slovo jména), ať nevadí „Illus.“ nebo zkomolené křestní jméno.
        // Stejné křestní jméno („Christopher Rush“ a „Christopher Moeller“) tak nic nerozhodne.
        if let surname = foldScanText(artist).split(separator: " ").last.map(String.init), surname.count >= 3,
           clues.footer.split(separator: " ").contains(where: { word in
               word == surname || (surname.count >= 5 && word.first == surname.first && nameSimilarity(String(word), surname) >= 0.8)
           }) {
            score += 2
        }
    }
    if let year = clues.year, let released = card.releasedAt.flatMap({ Int($0.prefix(4)) }), abs(released - year) <= 1 {
        score += released == year ? 2 : 1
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
