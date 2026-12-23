import Foundation
import KartickyCore

/// Edice a celé seznamy karet ze Scryfallu (Doplňování edic). Stejné tempo jako ostatní dotazy,
/// protože jde přes `ScryfallClient.shared`.
extension ScryfallClient {
    /// Všechny edice (`/sets`, jeden dotaz). Seznam se mění jen s novou edicí, aplikace si ho drží na den.
    func sets() async throws -> [CardSet] {
        (try await setsJSON()["data"]?.arrayValue ?? []).compactMap(parseSet)
    }

    /// Všechny printingy edice v pořadí čísel (víc stránek po 175, nejvýš 10 stránek).
    func cards(inSet code: String) async throws -> [CardPrinting] {
        let url = api.appending(path: "cards/search").appending(queryItems: [
            URLQueryItem(name: "q", value: "e:\(code) game:paper"), URLQueryItem(name: "unique", value: "prints"),
            URLQueryItem(name: "order", value: "set"), URLQueryItem(name: "include_extras", value: "true")
        ])
        return try await pages(from: url, max: 10, parseCard)
    }
}
