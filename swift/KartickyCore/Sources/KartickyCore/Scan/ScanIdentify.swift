import Foundation

// Z textu jedné naskenované karty přesný printing (edice, číslo, jazyk):
// 1. řádek se sběratelským číslem (karty od 2020, „0123 R“ nad „MH3 • IT“) → přesný printing;
// 2. jméno z horního řádku → Scryfall hledá i v přeložených jménech (printed_name), jazyk je ten,
//    jehož jméno sedí; když je jméno stejné ve víc jazycích, rozhodne typový řádek
//    („Creatura“ = it, „Kreatur“ = de), pak obvyklý jazyk dávky;
// 3. jméno přibližně v angličtině (`/cards/named?fuzzy=`).
// Síť předává aplikace jako async closures (ScryfallClient), tady je jen rozhodování.

/// Dotazy na Scryfall, které rozpoznání potřebuje.
public struct ScanLookup: Sendable {
    /// Printing podle edice, čísla a volitelně jazyka; nic = `nil`.
    public var bySetNumber: @Sendable (_ set: String, _ number: String, _ lang: String?) async throws -> CardPrinting?
    /// Printingy, jejichž jméno (i přeložené) odpovídá, nejnovější první. `exact`: celé jméno přesně,
    /// jinak slova jména kdekoli ve jméně. `lang`: jen v tom jazyce (`nil` = všechny jazyky).
    public var byName: @Sendable (_ name: String, _ exact: Bool, _ lang: String?) async throws -> [CardPrinting]
    /// Anglická karta podle přibližného jména.
    public var fuzzy: @Sendable (_ name: String) async throws -> CardPrinting?
    /// Všechny tisky stejné karty (edice i jazyky) pro „Jiná edice“, když je sken nenabídl.
    public var printings: @Sendable (_ card: CardPrinting) async throws -> [CardPrinting]

    public init(
        bySetNumber: @escaping @Sendable (String, String, String?) async throws -> CardPrinting?,
        byName: @escaping @Sendable (String, Bool, String?) async throws -> [CardPrinting],
        fuzzy: @escaping @Sendable (String) async throws -> CardPrinting?,
        printings: @escaping @Sendable (CardPrinting) async throws -> [CardPrinting] = { _ in [] }
    ) {
        self.bySetNumber = bySetNumber
        self.byName = byName
        self.fuzzy = fuzzy
        self.printings = printings
    }
}

public struct ScanIdentification: Sendable, Hashable {
    public enum Status: String, Sendable, Codable { case found, uncertain, notFound }
    public enum Method: String, Sendable, Codable { case collectorLine, name, fuzzyName, none }

    public var status: Status
    public var method: Method
    public var printing: CardPrinting?
    /// Stejná karta v jiných edicích a jazycích (na „Jiná edice“ a změnu jazyka).
    public var alternatives: [CardPrinting]
    /// Proč je karta nejistá, česky („Jméno přečteno jen zčásti“); u jistých `nil`.
    public var reason: String?
    /// Foil podle karty (hvězdička v řádku edice, jediné provedení); `nil` = nejde poznat.
    public var foil: Bool?

    public init(
        status: Status, method: Method, printing: CardPrinting? = nil, alternatives: [CardPrinting] = [], reason: String? = nil,
        foil: Bool? = nil
    ) {
        self.status = status
        self.method = method
        self.printing = printing
        self.alternatives = alternatives
        self.reason = reason
        self.foil = foil
    }

    public static let notFound = ScanIdentification(status: .notFound, method: .none)
}

/// Jiné tisky pro nabídku „Jiná edice“: jen stejná karta (oracle id), bez té současné,
/// nejdřív v jazyce karty, pak ostatní jazyky; pořadí ze Scryfallu (nejnovější první) zůstává.
public func sortedAlternatives(_ printings: [CardPrinting], like card: CardPrinting) -> [CardPrinting] {
    var seen: Set<String> = [card.id]
    let same = printings.filter { printing in
        guard card.oracleId == nil || printing.oracleId == nil || printing.oracleId == card.oracleId else { return false }
        return seen.insert(printing.id).inserted
    }
    return same.filter { $0.lang == card.lang } + same.filter { $0.lang != card.lang }
}

/// Shoda jména, od které je karta jistá (OCR spletl nejvýš asi každé sedmé písmeno).
public let confidentNameMatch = 0.85
/// Pod touhle shodou to není ta karta.
public let minimumNameMatch = 0.6

/// Rozpozná kartu z řádků OCR (shora dolů). `preferredLanguages`: obvyklé jazyky uživatele
/// (nejčastější v dávce), použijí se, když jméno ani typový řádek jazyk nerozhodnou.
public func identifyScan(lines: [String], preferredLanguages: [String] = [], lookup: ScanLookup) async -> ScanIdentification {
    let clues = scanClues(lines)
    return refineEdition(await identifyCard(lines: lines, clues: clues, preferredLanguages: preferredLanguages, lookup: lookup), clues)
}

/// Edice a foil podle stop na kartě: mezi printingy stejného jazyka vyhraje ten se nejvíc
/// shodami (číslo, ilustrátor, rok); foil z hvězdičky nebo jediného provedení.
func refineEdition(_ result: ScanIdentification, _ clues: ScanClues) -> ScanIdentification {
    guard let printing = result.printing else { return result }
    var refined = result
    if result.method == .name {
        let ranked = rankPrintings([printing] + result.alternatives.filter { $0.lang == printing.lang }, clues)
        refined.printing = ranked[0]
        refined.alternatives = Array(ranked.dropFirst()) + result.alternatives.filter { $0.lang != printing.lang }
    }
    refined.foil = refined.printing.flatMap { scannedFoil($0, clues) }
    return refined
}

private func identifyCard(
    lines: [String], clues: ScanClues, preferredLanguages: [String], lookup: ScanLookup
) async -> ScanIdentification {
    let text = lines.joined(separator: "\n")
    let line = clues.collectorLine
    let hinted = unique([line?.lang].compactMap { $0 } + languagesFromScript(text) + languagesFromTypeLine(text))

    if let line {
        var exact: CardPrinting?
        if let lang = line.lang { exact = try? await lookup.bySetNumber(line.set, line.number, lang) }
        if exact == nil { exact = try? await lookup.bySetNumber(line.set, line.number, nil) }
        if let exact {
            return ScanIdentification(status: .found, method: .collectorLine, printing: exact)
        }
    }

    for name in cardNameCandidates(lines) {
        var printings = (try? await lookup.byName(name, true, nil)) ?? []
        if printings.isEmpty { printings = (try? await lookup.byName(name, false, nil)) ?? [] }
        if let result = pickByName(name, printings, hinted: hinted, preferred: preferredLanguages, setHint: line?.set) {
            return result
        }
        // OCR spletl písmeno („Fulmlne“): Scryfall hledá slova jako podřetězce, takže kus jména
        // bez chyby kartu najde. V jazyce z typového řádku, ať je výsledků málo.
        let lang = hinted.first { $0 != "en" }
        for fragment in nameFragments(name) {
            let found = (try? await lookup.byName(fragment, false, lang)) ?? []
            if let result = pickByName(name, found, hinted: hinted, preferred: preferredLanguages, setHint: line?.set) {
                return result
            }
        }
    }

    for name in cardNameCandidates(lines) {
        if let card = try? await lookup.fuzzy(name) {
            // Anglické jméno se našlo jen přibližně; jazyk z typového řádku, printing si aplikace dohledá.
            let score = nameMatch(name, card)
            return ScanIdentification(
                status: score >= confidentNameMatch && hinted.allSatisfy({ $0 == "en" }) ? .found : .uncertain,
                method: .fuzzyName, printing: card,
                reason: score >= confidentNameMatch ? hinted.first.map { "Jazyk asi \(czechLanguageName($0).lowercased())" } : "Jméno přečteno jen zčásti"
            )
        }
    }
    return .notFound
}

/// Kusy jména pro hledání, když OCR spletl písmeno: první a druhá polovina (nejvýš jedna z nich
/// chybu obsahuje, když je jedna), aspoň 4 písmena. „Fulmlne“ → „Fulm“, „mlne“.
public func nameFragments(_ name: String) -> [String] {
    let letters = Array(foldScanText(name).replacingOccurrences(of: " ", with: ""))
    guard letters.count >= 7 else { return [] }
    let half = letters.count / 2
    let first = String(letters[..<max(4, half)])
    let second = String(letters[min(letters.count - 4, half)...])
    return first == second ? [first] : [first, second]
}

/// Z výsledků hledání podle jména vybere printing. Veřejné kvůli testům.
public func pickByName(
    _ ocrName: String, _ printings: [CardPrinting], hinted: [String], preferred: [String], setHint: String? = nil
) -> ScanIdentification? {
    let scored = printings.map { (card: $0, score: printedNameMatch(ocrName, $0)) }
    guard let best = scored.map(\.score).max(), best >= minimumNameMatch else { return nil }
    // Jazyky, jejichž vytištěné jméno sedí nejlíp (stejné jméno může být ve víc jazycích).
    let top = scored.filter { $0.score >= best - 0.02 }
    let topLangs = unique(top.map(\.card.lang))
    let lang = hinted.first(where: topLangs.contains)
        ?? (topLangs.count == 1 ? topLangs[0] : nil)
        ?? preferred.first(where: topLangs.contains)
        ?? (topLangs.contains("en") ? "en" : topLangs[0])
    let inLang = top.map(\.card).filter { $0.lang == lang }
    let chosen = inLang.first(where: { $0.set == setHint }) ?? inLang[0]
    // Stejná karta (oracle) v ostatních edicích a jazycích, nejdřív ve zvoleném jazyce.
    let same = printings.filter { $0.id != chosen.id && ($0.oracleId == nil || $0.oracleId == chosen.oracleId) }
    let alternatives = same.filter { $0.lang == lang } + same.filter { $0.lang != lang }

    let languageSure = topLangs.count == 1 || hinted.first(where: topLangs.contains) != nil
    var reason: String?
    if best < confidentNameMatch {
        reason = "Jméno přečteno jen zčásti"
    } else if !languageSure {
        reason = "Jméno je stejné v jazycích: " + topLangs.map { czechLanguageName($0).lowercased() }.joined(separator: ", ")
    }
    return ScanIdentification(
        status: reason == nil ? .found : .uncertain, method: .name, printing: chosen, alternatives: alternatives, reason: reason
    )
}

/// Shoda s vytištěným jménem: u neanglického printingu jen přeložené jméno (anglické jméno
/// na německé kartě není), u anglického anglické.
private func printedNameMatch(_ ocrName: String, _ card: CardPrinting) -> Double {
    guard card.lang != "en", let printed = card.printedName, !printed.isEmpty else {
        return ([card.name] + card.name.components(separatedBy: " // ")).map { nameSimilarity(ocrName, $0) }.max() ?? 0
    }
    return ([printed] + printed.components(separatedBy: " // ")).map { nameSimilarity(ocrName, $0) }.max() ?? 0
}

private func unique(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.filter { seen.insert($0).inserted }
}
