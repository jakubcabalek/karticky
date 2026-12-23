import Foundation
import KartickyCore

/// Síťová část scryfall.ts: hledání, víc karet najednou, jedna karta. Scryfall chce 50–100 ms
/// mezi dotazy, proto jsou dotazy za sebou s odstupem 100 ms (jeden klient pro celou aplikaci).
/// Ceny se mění jednou denně, nic se neopakuje dokola.
actor ScryfallClient {
    static let shared = ScryfallClient()

    enum Failure: LocalizedError {
        case status(Int)

        var errorDescription: String? {
            switch self {
            case .status(let code): String(localized: "Scryfall odpověděl \(code).")
            }
        }
    }

    /// Jedna karta ve výsledcích hledání (`cards`), nebo každý printing zvlášť (`prints`).
    enum Unique: String, Sendable {
        case cards, prints
    }

    private let session: URLSession
    let api: URL = {
        guard let url = URL(string: "https://api.scryfall.com") else { preconditionFailure("Neplatná adresa Scryfallu") }
        return url
    }()
    private var pacer = RequestPacer(pace: .milliseconds(100))

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Fulltextové hledání; 404 ze Scryfallu znamená „nic“, ne chybu. `multilingual` hledá i v přeložených
    /// jménech (`include_multilingual`), `order`/`direction` mění řazení (výchozí: podle EDHREC u `cards`,
    /// od nejnovějšího u `prints`).
    func search(
        _ query: String, unique: Unique = .prints, multilingual: Bool = false, order: String? = nil, direction: String? = nil
    ) async throws -> [CardPrinting] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var items = [
            URLQueryItem(name: "q", value: text), URLQueryItem(name: "unique", value: unique.rawValue),
            URLQueryItem(name: "order", value: order ?? (unique == .cards ? "edhrec" : "released"))
        ]
        if let direction { items.append(URLQueryItem(name: "dir", value: direction)) }
        if multilingual { items.append(URLQueryItem(name: "include_multilingual", value: "true")) }
        guard let body = try await get(api.appending(path: "cards/search").appending(queryItems: items)) else { return [] }
        return (body["data"]?.arrayValue ?? []).map(parseCard)
    }

    /// Karta podle přibližného jména (`/cards/named?fuzzy=`); nic = `nil`.
    func named(fuzzy name: String) async throws -> CardPrinting? {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return try await get(api.appending(path: "cards/named").appending(queryItems: [URLQueryItem(name: "fuzzy", value: text)]))
            .map(parseCard)
    }

    /// Víc karet co nejméně dotazy (75 na dotaz): import seznamu, denní obnova cen.
    func collection(_ identifiers: [CardIdentifier]) async throws -> (found: [CardPrinting], notFound: [CardIdentifier]) {
        var found: [CardPrinting] = []
        var notFound: [CardIdentifier] = []
        for start in stride(from: 0, to: identifiers.count, by: 75) {
            let batch = identifiers[start..<min(start + 75, identifiers.count)]
            let payload = JSONValue.object(["identifiers": .array(batch.map(\.json))])
            let body = try await send(api.appending(path: "cards/collection"), body: payload)
            found += (body?["data"]?.arrayValue ?? []).map(parseCard)
            notFound += (body?["not_found"]?.arrayValue ?? []).compactMap(CardIdentifier.init(json:))
        }
        return (found, notFound)
    }

    /// Jeden printing podle id Scryfallu (to drží index skenování).
    func card(id: String) async throws -> CardPrinting? {
        try await get(api.appending(path: "cards/\(id)")).map(parseCard)
    }

    /// Přesný printing podle edice a čísla (to, co přečte sken), volitelně v jazyce.
    func card(set: String, number: String, lang: String? = nil) async throws -> CardPrinting? {
        var url = api.appending(path: "cards").appending(path: set.lowercased()).appending(path: number)
        if let lang, !lang.isEmpty { url = url.appending(path: lang.lowercased()) }
        return try await get(url).map(parseCard)
    }

    /// Všechny printingy karty ve všech jazycích, nejnovější první (nejvýš 5 stránek).
    func printings(oracleId: String) async throws -> [CardPrinting] {
        let url = api.appending(path: "cards/search").appending(queryItems: [
            URLQueryItem(name: "q", value: "oracleid:\(oracleId) lang:any"), URLQueryItem(name: "unique", value: "prints"),
            URLQueryItem(name: "order", value: "released"), URLQueryItem(name: "include_extras", value: "true")
        ])
        return try await pages(from: url, max: 5, parseCard)
    }

    /// Hledání se syrovými kartami (verze karty potřebují pole, která `parseCard` neukládá: úpravy tisku,
    /// `flavor_name`, datum vydání). Nejvýš `maxPages` stránek po 175 kartách.
    func searchRaw(
        _ query: String, unique: Unique = .prints, order: String = "released", includeExtras: Bool = false, maxPages: Int = 3
    ) async throws -> [JSONValue] {
        var items = [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "unique", value: unique.rawValue),
            URLQueryItem(name: "order", value: order)
        ]
        if includeExtras { items.append(URLQueryItem(name: "include_extras", value: "true")) }
        return try await pages(from: api.appending(path: "cards/search").appending(queryItems: items), max: maxPages) { $0 }
    }

    /// Všechny edice (`/sets`), syrová odpověď pro `draftableSets`.
    func setsJSON() async throws -> JSONValue {
        try await get(api.appending(path: "sets")) ?? .object([:])
    }

    /// Hledání přes víc stránek (175 karet na stránku, nejvýš `maxPages`): karty celé edice pro draft.
    func searchAll(
        _ query: String, unique: Unique = .cards, order: String = "edhrec", maxPages: Int = 6
    ) async throws -> [CardPrinting] {
        let url = api.appending(path: "cards/search").appending(queryItems: [
            URLQueryItem(name: "q", value: query), URLQueryItem(name: "unique", value: unique.rawValue),
            URLQueryItem(name: "order", value: order)
        ])
        return try await pages(from: url, max: maxPages, parseCard)
    }

    // MARK: - Síť

    /// Karty ze všech stránek seznamu od `url`, nejvýš `max` stránek (Scryfall dává 175 karet na stránku).
    /// Převádí se po stránkách, ať v paměti nezůstávají celé odpovědi.
    func pages<Item: Sendable>(from url: URL, max: Int, _ convert: @Sendable (JSONValue) -> Item) async throws -> [Item] {
        var result: [Item] = []
        var next: URL? = url
        var page = 0
        while let url = next, page < max {
            guard let body = try await get(url) else { break }
            result += (body["data"]?.arrayValue ?? []).map(convert)
            next = body["has_more"] == .bool(true) ? body["next_page"]?.stringValue.flatMap(URL.init(string:)) : nil
            page += 1
        }
        return result
    }

    /// GET; 404 = `nil`.
    func get(_ url: URL) async throws -> JSONValue? {
        try await send(url, body: nil)
    }

    private func send(_ url: URL, body: JSONValue?) async throws -> JSONValue? {
        try? await ContinuousClock().sleep(until: pacer.reserve())
        var request = URLRequest.karticky(url)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body.serialized()
        }
        let (data, response) = try await session.data(for: request)
        let status = response.httpStatus
        if status == 404 { return nil }
        guard (200..<300).contains(status) else { throw Failure.status(status) }
        return try JSONValue.parse(data)
    }
}
