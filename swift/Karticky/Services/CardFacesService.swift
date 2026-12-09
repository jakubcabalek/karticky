import Foundation
import KartickyCore

/// Text karty anglicky a v jejím jazyce ze Scryfallu (`/cards/{id}`), pro detail karty.
/// Drží se v paměti, dokud aplikace běží; bez sítě detail ukáže text z uložené karty.
actor CardFacesService {
    static let shared = CardFacesService()

    private static let scryfall = URL(string: "https://api.scryfall.com/cards") ?? URL(filePath: "/")
    private static let userAgent = "Karticky/0.2 (MTG collection app; +https://karticky-9w4.pages.dev)"

    private let session: URLSession
    private var cache: [String: CardFaces] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    func faces(cardId: String) async -> CardFaces? {
        if let faces = cache[cardId] { return faces }
        guard !cardId.isEmpty else { return nil }
        var request = URLRequest(url: Self.scryfall.appending(path: cardId), timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let faces = CardFaces.parse(json) else { return nil }
        cache[cardId] = faces
        return faces
    }
}
