import Foundation
import KartickyCore

/// Edice a celé seznamy karet ze Scryfallu (Doplňování edic). Stejné tempo jako ostatní dotazy,
/// protože jde přes `ScryfallClient.shared`.
extension ScryfallClient {
    /// Všechny edice (`/sets`, jeden dotaz). Seznam se mění jen s novou edicí, aplikace si ho drží na den.
    func sets() async throws -> [CardSet] {
        guard let url = URL(string: "https://api.scryfall.com/sets"), let body = try await get(url) else { return [] }
        return (body["data"]?.arrayValue ?? []).compactMap(parseSet)
    }

    /// Všechny printingy edice v pořadí čísel (víc stránek po 175, nejvýš 10 stránek).
    func cards(inSet code: String) async throws -> [CardPrinting] {
        var result: [CardPrinting] = []
        var next: URL? = URL(string: "https://api.scryfall.com/cards/search")?.appending(queryItems: [
            URLQueryItem(name: "q", value: "e:\(code) game:paper"), URLQueryItem(name: "unique", value: "prints"),
            URLQueryItem(name: "order", value: "set"), URLQueryItem(name: "include_extras", value: "true")
        ])
        var page = 0
        while let url = next, page < 10 {
            guard let body = try await get(url) else { break }
            result += (body["data"]?.arrayValue ?? []).map(parseCard)
            next = body["has_more"] == .bool(true) ? body["next_page"]?.stringValue.flatMap(URL.init(string:)) : nil
            page += 1
        }
        return result
    }
}
