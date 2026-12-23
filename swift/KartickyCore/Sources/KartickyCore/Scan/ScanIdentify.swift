import Foundation

// Z textu jedné naskenované karty přesný printing (edice, číslo, jazyk):
// 1. řádek se sběratelským číslem (karty od 2020, „0123 R“ nad „MH3 • IT“) → přesný printing, pokud
//    na něm sedí i jméno nebo ilustrace (jedna špatně přečtená číslice je jiná karta);
// 2. jméno z horního řádku → Scryfall hledá i v přeložených jménech (printed_name), jazyk je ten,
//    jehož jméno sedí; když je jméno stejné ve víc jazycích, rozhodne typový řádek
//    („Creatura“ = it, „Kreatur“ = de), pak obvyklý jazyk dávky;
// 3. ilustrace (`ArtIndex`): karta s nečitelným nebo neznámým jménem;
// 4. jméno přibližně v angličtině (`/cards/named?fuzzy=`).
// Mezi edicemi stejné karty rozhodují stopy (ScanPrinting.swift) a ilustrace.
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
    /// Printing podle id Scryfallu (to drží index ilustrací).
    public var byId: @Sendable (_ id: String) async throws -> CardPrinting?

    public init(
        bySetNumber: @escaping @Sendable (String, String, String?) async throws -> CardPrinting?,
        byName: @escaping @Sendable (String, Bool, String?) async throws -> [CardPrinting],
        fuzzy: @escaping @Sendable (String) async throws -> CardPrinting?,
        printings: @escaping @Sendable (CardPrinting) async throws -> [CardPrinting] = { _ in [] },
        byId: @escaping @Sendable (String) async throws -> CardPrinting? = { _ in nil }
    ) {
        self.bySetNumber = bySetNumber
        self.byName = byName
        self.fuzzy = fuzzy
        self.printings = printings
        self.byId = byId
    }
}

public struct ScanIdentification: Sendable, Hashable {
    public enum Status: String, Sendable, Codable { case found, uncertain, notFound }
    public enum Method: String, Sendable, Codable { case collectorLine, name, artwork, fuzzyName, none }

    public var status: Status
    public var method: Method
    public var printing: CardPrinting?
    /// Stejná karta v jiných edicích a jazycích (na „Jiná edice“ a změnu jazyka).
    public var alternatives: [CardPrinting]
    /// Proč je karta nejistá, česky („Jméno přečteno jen zčásti“); u jistých `nil`.
    public var reason: String?
    /// Foil podle karty (hvězdička v řádku edice, jediné provedení); `nil` = nejde poznat.
    public var foil: Bool?
    /// Karta sedí, ale stejně dobře i na jiné edice (na kartě nebylo nic, co by je rozlišilo).
    public var editionGuessed: Bool
    /// Nenašlo se kvůli síti, ne proto, že by karta byla špatně přečtená.
    public var offline: Bool

    public init(
        status: Status, method: Method, printing: CardPrinting? = nil, alternatives: [CardPrinting] = [], reason: String? = nil,
        foil: Bool? = nil, editionGuessed: Bool = false, offline: Bool = false
    ) {
        self.editionGuessed = editionGuessed
        self.offline = offline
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
public func identifyScan(
    lines: [String], art: ArtMatch? = nil, preferredLanguages: [String] = [], lookup: ScanLookup
) async -> ScanIdentification {
    await identifyScan(ScanReading(lines: lines, art: art), preferredLanguages: preferredLanguages, lookup: lookup)
}

/// Rozpozná kartu ze všeho, co se z ní přečetlo.
public func identifyScan(_ reading: ScanReading, preferredLanguages: [String] = [], lookup: ScanLookup) async -> ScanIdentification {
    let failures = LookupFailures()
    let scan = ScanMatcher(reading: reading, preferred: preferredLanguages, lookup: lookup.reporting(to: failures))
    var result = await scan.identify()
    if result.status == .notFound { result.offline = failures.any }
    return result
}

/// Zapamatuje si, že některý dotaz skončil chybou (ScanLookup vyhazuje jen chyby sítě).
private final class LookupFailures: @unchecked Sendable {
    private let lock = NSLock()
    private var failed = false
    var any: Bool { lock.withLock { failed } }

    func watch<Value: Sendable>(_ work: () async throws -> Value) async throws -> Value {
        do { return try await work() } catch {
            lock.withLock { failed = true }
            throw error
        }
    }
}

private extension ScanLookup {
    func reporting(to failures: LookupFailures) -> ScanLookup {
        ScanLookup(
            bySetNumber: { set, number, lang in try await failures.watch { try await bySetNumber(set, number, lang) } },
            byName: { name, exact, lang in try await failures.watch { try await byName(name, exact, lang) } },
            fuzzy: { name in try await failures.watch { try await fuzzy(name) } },
            printings: { card in try await failures.watch { try await printings(card) } },
            byId: { id in try await failures.watch { try await byId(id) } }
        )
    }
}

private struct ScanMatcher {
    let reading: ScanReading
    let preferred: [String]
    let lookup: ScanLookup

    /// Jazyky podle karty: značka v řádku edice, slova typového řádku, písmo. Písmo až poslední: OCR
    /// u rozmazaného latinského textu občas vloží písmeno azbuky („VICтOR“).
    private var hinted: [String] {
        unique([reading.clues.lang].compactMap { $0 } + languagesFromTypeLine(reading.text) + languagesFromScript(reading.text))
    }

    func identify() async -> ScanIdentification {
        var byLine: CardPrinting?
        for line in reading.collectorLines {
            var found: CardPrinting?
            if let lang = line.lang { found = try? await lookup.bySetNumber(line.set, line.number, lang) }
            if found == nil { found = try? await lookup.bySetNumber(line.set, line.number, nil) }
            guard let found else { continue }
            if await agrees(found, line) {
                return ScanIdentification(
                    status: .found, method: .collectorLine, printing: found, foil: scannedFoil(found, reading.clues)
                )
            }
            byLine = byLine ?? found
        }

        let named = await identifyByName()
        // Celé jméno sedí: ilustrace už jen vybírá edici.
        if let named, named.status == .found || (reading.art?.confidence ?? .low) < .high {
            return await refineEdition(named)
        }
        if let byArt = await identifyByArt() {
            // Jméno přečtené zčásti a ilustrace říkají totéž: karta je jistá, jazyk zná jméno.
            if var named, let printing = named.printing, sameCard(printing, byArt.printing) {
                if named.reason == partialNameReason {
                    named.status = .found
                    named.reason = nil
                }
                return await refineEdition(named)
            }
            return await refineEdition(byArt)
        }
        if let named { return await refineEdition(named) }
        if let fuzzy = await identifyFuzzy() { return await refineEdition(fuzzy) }
        if let byLine {
            return ScanIdentification(
                status: .uncertain, method: .collectorLine, printing: byLine, reason: "Jméno nesedí na číslo karty",
                foil: scannedFoil(byLine, reading.clues)
            )
        }
        return .notFound
    }

    // MARK: - Číslo

    /// Karta podle čísla musí sedět na jméno, nebo na ilustraci; když se nepřečetlo ani jedno, věří se číslu.
    private func agrees(_ card: CardPrinting, _ line: CollectorLine) async -> Bool {
        let score = reading.names.flatMap { name in scanNames(card).map { nameSimilarity(name, $0) } }.max()
        if (score ?? 0) >= minimumNameMatch { return true }
        if (reading.art?.confidence ?? .low) == .high, let art = await artCard() {
            return sameCard(card, art)
        }
        // Překlad na Scryfallu chybí: vytištěné jméno nejde porovnat.
        let untranslated = (line.lang ?? card.lang) != "en" && card.printedName == nil
        return score == nil || untranslated
    }

    // MARK: - Jméno

    private func identifyByName() async -> ScanIdentification? {
        for name in reading.names {
            var printings = (try? await lookup.byName(name, true, nil)) ?? []
            if printings.isEmpty { printings = (try? await lookup.byName(name, false, nil)) ?? [] }
            if let result = pickByName(name, printings, hinted: hinted, preferred: preferred, setHint: reading.clues.set) { return result }
            // Ilustrace je rychlejší a jistější než hledání kusů jména.
            if reading.art?.confidence == .high { continue }
            // OCR spletl písmeno („Fulmlne“): Scryfall hledá slova jako podřetězce, takže kus jména
            // bez chyby kartu najde. V jazyce z typového řádku, ať je výsledků málo.
            let lang = hinted.first { $0 != "en" }
            for fragment in nameFragments(name) {
                let found = (try? await lookup.byName(fragment, false, lang)) ?? []
                if let result = pickByName(name, found, hinted: hinted, preferred: preferred, setHint: reading.clues.set) { return result }
            }
        }
        return nil
    }

    private func identifyFuzzy() async -> ScanIdentification? {
        for name in reading.names {
            guard let card = try? await lookup.fuzzy(name) else { continue }
            // Anglické jméno se našlo jen přibližně; jazyk z typového řádku, printing si aplikace dohledá.
            let score = nameMatch(name, card)
            return ScanIdentification(
                status: score >= confidentNameMatch && hinted.allSatisfy({ $0 == "en" }) ? .found : .uncertain,
                method: .fuzzyName, printing: card,
                reason: score >= confidentNameMatch ? hinted.first.map { "Jazyk asi \(czechLanguageName($0).lowercased())" } : partialNameReason
            )
        }
        return nil
    }

    // MARK: - Ilustrace

    private func artCard() async -> CardPrinting? {
        guard let art = reading.art, art.confidence > .low else { return nil }
        return try? await lookup.byId(art.id)
    }

    private func identifyByArt() async -> ScanIdentification? {
        guard let art = reading.art, let card = await artCard() else { return nil }
        // Jen pravděpodobná ilustrace a jméno, které na ni vůbec nesedí: radši nic.
        if art.confidence < .high, !reading.names.isEmpty, (reading.names.map { nameMatch($0, card) }.max() ?? 0) < 0.4 { return nil }
        let printings = (try? await lookup.printings(card)) ?? []
        let all = printings.isEmpty ? [card] : printings
        let sameArt = all.filter { $0.illustrationId != nil && $0.illustrationId == card.illustrationId }
        let candidates = sameArt.isEmpty ? [card] : sameArt
        let available = Set(candidates.map(\.lang))
        let known = hinted.first(where: available.contains)
        let lang = known ?? preferred.first(where: available.contains) ?? (available.contains("en") ? "en" : candidates[0].lang)
        guard let chosen = candidates.first(where: { $0.lang == lang }) else { return nil }
        let reason: String? = art.confidence < .high ? "Poznáno jen podle obrázku"
            : known == nil && available.count > 1 ? "Jazyk jen odhadem" : nil
        return ScanIdentification(
            status: reason == nil ? .found : .uncertain, method: .artwork, printing: chosen,
            alternatives: sortedAlternatives(all, like: chosen), reason: reason
        )
    }

    // MARK: - Edice

    /// Edice a foil podle stop na kartě: mezi printingy stejného jazyka vyhraje ten s nejvíc shodami
    /// (ilustrace, číslo, ilustrátor, rok); foil z hvězdičky nebo jediného provedení.
    private func refineEdition(_ result: ScanIdentification) async -> ScanIdentification {
        guard let printing = result.printing else { return result }
        var refined = result
        let inLanguage = [printing] + result.alternatives.filter { $0.lang == printing.lang }
        if inLanguage.count > 1 {
            let ranked = rankPrintings(inLanguage, reading.clues, illustration: await illustration(among: [printing] + result.alternatives))
            refined.printing = ranked.cards[0]
            refined.alternatives = Array(ranked.cards.dropFirst()) + result.alternatives.filter { $0.lang != printing.lang }
            refined.editionGuessed = ranked.tied > 1
            if ranked.tied > 1, refined.status == .found, let reason = priceSpread(Array(ranked.cards.prefix(ranked.tied))) {
                refined.status = .uncertain
                refined.reason = reason
            }
        }
        refined.foil = refined.printing.flatMap { scannedFoil($0, reading.clues) }
        return refined
    }

    /// Ilustrace z obrázku, pokud patří téže kartě. Tisk z indexu bývá mezi nalezenými, jinak se dohledá.
    private func illustration(among printings: [CardPrinting]) async -> String? {
        guard let art = reading.art, art.confidence > .low, Set(printings.map(\.illustrationId)).count > 1 else { return nil }
        if let known = printings.first(where: { $0.id == art.id }) { return known.illustrationId }
        guard let card = await artCard(), sameCard(card, printings[0]) else { return nil }
        return card.illustrationId
    }

    /// Edici nejde rozlišit a na ceně to záleží: ať ji uživatel zkontroluje.
    private func priceSpread(_ tied: [CardPrinting]) -> String? {
        let prices = tied.compactMap { $0.prices.eur ?? $0.prices.eurFoil }
        guard let low = prices.min(), let high = prices.max(), high - low >= 2, high >= 2 * low else { return nil }
        let others = unique(tied.dropFirst().map { $0.set.uppercased() })
        return "Edice odhadem, sedí i " + others.prefix(3).joined(separator: ", ") + (others.count > 3 ? "…" : "")
    }

    private func sameCard(_ lhs: CardPrinting, _ rhs: CardPrinting?) -> Bool {
        guard let rhs else { return false }
        if let left = lhs.oracleId, let right = rhs.oracleId { return left == right }
        return lhs.name == rhs.name
    }
}

private let partialNameReason = "Jméno přečteno jen zčásti"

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
        reason = partialNameReason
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
        return ([card.name, card.flavorName].compactMap { $0 } + card.name.components(separatedBy: " // ")).map { nameSimilarity(ocrName, $0) }.max() ?? 0
    }
    return ([printed] + printed.components(separatedBy: " // ")).map { nameSimilarity(ocrName, $0) }.max() ?? 0
}

private func unique(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.filter { seen.insert($0).inserted }
}
