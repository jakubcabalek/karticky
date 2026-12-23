import Foundation
import KartickyCore

/// Text karty anglicky a v jejím jazyce a upřesnění pravidel ze Scryfallu, pro detail karty.
/// Jde přes sdílený `ScryfallClient`, ať i tyhle dotazy drží odstup. Výsledky
/// jsou v paměti, dokud aplikace běží; bez sítě detail ukáže text z uložené karty.
actor CardFacesService {
    static let shared = CardFacesService()

    private let scryfall: ScryfallClient
    private var cache: [String: CardFaces] = [:]
    private var rulingsCache: [String: [CardRuling]] = [:]

    init(scryfall: ScryfallClient = .shared) {
        self.scryfall = scryfall
    }

    func faces(cardId: String) async -> CardFaces? {
        if let faces = cache[cardId] { return faces }
        guard !cardId.isEmpty else { return nil }
        guard let json = await fetch("cards/\(cardId)"),
              let faces = CardFaces.parse(json) else { return nil }
        cache[cardId] = faces
        return faces
    }

    /// Upřesnění pravidel (rulings); prázdné, když žádná nejsou nebo není síť.
    func rulings(cardId: String) async -> [CardRuling] {
        if let rulings = rulingsCache[cardId] { return rulings }
        guard !cardId.isEmpty, let json = await fetch("cards/\(cardId)/rulings") else { return [] }
        let rulings = CardRuling.parse(json)
        rulingsCache[cardId] = rulings
        return rulings
    }

    private func fetch(_ path: String) async -> JSONValue? {
        try? await scryfall.get(scryfall.api.appending(path: path))
    }
}
