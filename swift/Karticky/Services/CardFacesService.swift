import Foundation
import KartickyCore

/// Text karty anglicky a v jejím jazyce a upřesnění pravidel ze Scryfallu, pro detail karty.
/// Drží se v paměti, dokud aplikace běží; bez sítě detail ukáže text z uložené karty.
actor CardFacesService {
    static let shared = CardFacesService()

    private static let scryfall = URL(string: "https://api.scryfall.com/cards") ?? URL(filePath: "/")
    private static let userAgent = "Karticky/0.2 (MTG collection app; +https://karticky-9w4.pages.dev)"

    private let session: URLSession
    private var cache: [String: CardFaces] = [:]
    private var rulingsCache: [String: [CardRuling]] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    func faces(cardId: String) async -> CardFaces? {
        if let faces = cache[cardId] { return faces }
        guard !cardId.isEmpty else { return nil }
        guard let json = await fetch(Self.scryfall.appending(path: cardId)),
              let faces = CardFaces.parse(json) else { return nil }
        cache[cardId] = faces
        return faces
    }

    /// Upřesnění pravidel (rulings); prázdné, když žádná nejsou nebo není síť.
    func rulings(cardId: String) async -> [CardRuling] {
        if let rulings = rulingsCache[cardId] { return rulings }
        let url = Self.scryfall.appending(path: cardId).appending(path: "rulings")
        guard !cardId.isEmpty, let json = await fetch(url) else { return [] }
        let rulings = CardRuling.parse(json)
        rulingsCache[cardId] = rulings
        return rulings
    }

    private func fetch(_ url: URL) async -> JSONValue? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}
