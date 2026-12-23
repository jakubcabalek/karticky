import Foundation

public extension ScanLookup {
    /// Stejný dotaz podruhé už nejde na síť: další kus téže karty se dohledá hned. Chyby se nepamatují.
    func cached() -> ScanLookup {
        let cache = LookupCache()
        return ScanLookup(
            bySetNumber: { set, number, lang in
                try await cache.card("n:\(set)/\(number)/\(lang ?? "")") { try await bySetNumber(set, number, lang) }
            },
            byName: { name, exact, lang in
                try await cache.cards("\(exact ? "e" : "w"):\(lang ?? ""):\(name)") { try await byName(name, exact, lang) }
            },
            fuzzy: { name in try await cache.card("f:\(name)") { try await fuzzy(name) } },
            printings: { card in try await cache.cards("p:\(card.oracleId ?? card.name)") { try await printings(card) } },
            byId: { id in try await cache.card("i:\(id)") { try await byId(id) } }
        )
    }
}

private actor LookupCache {
    private var lists: [String: [CardPrinting]] = [:]
    /// Pořadí uložení: nejstarší odpovědi se zahodí, ať dlouhé skenování nezabere moc paměti.
    private var order: [String] = []

    func cards(_ key: String, _ load: @Sendable () async throws -> [CardPrinting]) async throws -> [CardPrinting] {
        if let known = lists[key] { return known }
        let loaded = try await load()
        if lists.updateValue(loaded, forKey: key) == nil { order.append(key) }
        if order.count > 200 { lists[order.removeFirst()] = nil }
        return loaded
    }

    func card(_ key: String, _ load: @Sendable () async throws -> CardPrinting?) async throws -> CardPrinting? {
        try await cards(key) { try await load().map { [$0] } ?? [] }.first
    }
}
