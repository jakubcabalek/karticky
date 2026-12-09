#if DEBUG
import Foundation
import KartickyCore

/// Ukázková knihovna pro náhledy, snapshoty a ladicí spuštění s `-KartickySampleLibrary`.
public extension Library {
    static var sample: Library {
        let added = "2026-11-10T12:00:00.000Z"
        func entry(_ card: CardSummary, target: Double? = nil) -> CardEntry {
            var prices: [String: JSONValue] = [:]
            if let price = card.price {
                prices[card.foil ? "eurFoil" : "eur"] = .number(price)
                // Dolar z TCGplayeru o něco dražší, ať jde vyzkoušet volba měny.
                prices[card.foil ? "usdFoil" : "usd"] = .number((price * 112).rounded() / 100)
            }
            let printing = CardPrinting(json: [
                "id": .string(card.id), "oracleId": .string("oracle-\(card.id)"), "name": .string(card.name),
                "set": .string(card.setCode.lowercased()), "setName": .string(card.setCode),
                "collectorNumber": .string(card.collectorNumber), "lang": .string("en"), "rarity": .string("rare"),
                "typeLine": .string(card.typeLine), "manaCost": .string(card.manaCost),
                "colors": .array(card.colors.map { .string($0.rawValue) }), "prices": .object(prices),
                "colorIdentity": .array(card.colors.map { .string($0.rawValue) }),
                "cmc": .number(Double(manaValue(card.manaCost))),
                "legalities": .object(["commander": .string("legal"), "modern": .string("legal")]),
                "cardmarketUrl": .string("https://www.cardmarket.com/cs/Magic/Products/Singles/\(card.id)")
            ])
            let finish: Finish = card.foil ? .foil : .nonfoil
            return CardEntry(
                key: entryKey(card.id, finish), card: printing, quantity: card.quantity, finish: finish,
                addedAt: added, targetPrice: target
            )
        }
        return Library(
            collection: CardSummary.samples.map { entry($0) },
            // Cílová cena je v mock datech `previousPrice`.
            wishlist: CardSummary.wishlistSamples.map { entry($0, target: $0.previousPrice) },
            decks: sampleDecks(entry),
            deleted: [:], pricesUpdatedAt: "2026-11-17T08:00:00.000Z"
        )
    }

    /// Dva ukázkové balíčky: Atraxa (Commander, online návrh, chybí jí karty z Chci) a Izzet (Modern, fyzický).
    private static func sampleDecks(_ entry: (CardSummary, Double?) -> CardEntry) -> [Deck] {
        let added = "2026-11-10T12:00:00.000Z"
        let all = CardSummary.samples + CardSummary.wishlistSamples
        func card(_ id: String, _ quantity: Int = 1) -> CardEntry {
            guard var summary = all.first(where: { $0.id == id }) else { preconditionFailure("Chybí ukázková karta \(id)") }
            summary.quantity = quantity
            summary.foil = false
            return entry(summary, nil)
        }
        func land(_ name: String, _ quantity: Int, _ color: ManaColor) -> CardEntry {
            let summary = CardSummary(
                id: name.lowercased(), name: name, colors: [], typeLine: "Basic Land — \(name)", setCode: "CMM",
                collectorNumber: "1", quantity: quantity, price: 0.1
            )
            var result = entry(summary, nil)
            result.card.json["colorIdentity"] = .array([.string(color.rawValue)])
            return result
        }
        return [
            Deck(
                id: "atraxa", name: "Atraxa superfriends", format: "commander",
                commander: [card("atraxa")],
                main: [
                    card("sol-ring"), card("counterspell"), card("swords"), card("cultivate"), card("demonic-tutor"),
                    card("fact-or-fiction"), card("rhystic"), card("smothering"), card("fierce"),
                    land("Forest", 9, .green), land("Island", 9, .blue), land("Plains", 8, .white), land("Swamp", 8, .black)
                ],
                createdAt: added, updatedAt: added
            ),
            Deck(
                id: "izzet", name: "Izzet tempo", format: "modern",
                main: [
                    card("lightning-bolt", 4), card("counterspell", 4), card("cyclonic", 2),
                    land("Island", 10, .blue), land("Mountain", 10, .red)
                ],
                createdAt: added, updatedAt: added, extra: ["kind": .string("physical")]
            )
        ]
    }

    /// Hodnota many z textu nákladu („{2}{U}{U}“ = 4) pro mock data.
    private static func manaValue(_ cost: String) -> Int {
        ManaSymbol.parse(cost).reduce(0) { sum, symbol in
            if case .generic(let value) = symbol { return sum + (Int(value) ?? (value == "X" ? 0 : 1)) }
            return sum + 1
        }
    }
}
#endif
