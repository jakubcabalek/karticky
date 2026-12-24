import Foundation

// Menší sbírka v paměti. Z JSONu má každá karta vlastní kopii textů i tabulky legalit, i když se
// opakují: stejná karta je ve sbírce i v balíčcích, tisky jedné karty mají stejná pravidla a legality
// má většina karet stejné. Swift stejný text, pole i slovník umí sdílet, stačí je vyměnit za první
// výskyt. Obsah se nezmění a změna jedné karty se ostatních nedotkne (kopie vznikne až při zápisu).

/// První výskyty opakovaných hodnot karet.
struct CardDataPool {
    private var strings = Set<String>()
    private var values = Set<JSONValue>()
    private var cards: [String: CardPrinting] = [:]

    /// Pole, která se mezi kartami opakují. Ostatní (id, adresy obrázků, ceny) má každý tisk vlastní.
    private static let repeated = [
        "oracleId", "name", "printedName", "setName", "typeLine", "manaCost", "oracleText",
        "legalities", "keywords", "colors", "colorIdentity",
    ]

    mutating func share(_ card: CardPrinting) -> CardPrinting {
        let id = card.id
        if let known = cards[id], known == card { return known }
        var json = card.json
        for key in Self.repeated {
            guard let value = json[key] else { continue }
            if let shared = share(value) { json[key] = shared }
        }
        let shared = CardPrinting(json: json)
        cards[id] = shared
        return shared
    }

    /// `nil` = hodnota se vejde přímo do slovníku, sdílet není co.
    private mutating func share(_ value: JSONValue) -> JSONValue? {
        switch value {
        case .string(let text):
            // Text do 15 bajtů Swift ukládá bez další paměti.
            text.utf8.count > 15 ? .string(strings.insert(text).memberAfterInsert) : nil
        case .array, .object: values.insert(value).memberAfterInsert
        case .null, .bool, .number: nil
        }
    }
}

/// Stejné karty, jen opakovaná data drží v paměti jednou.
public func sharingRepeatedData(_ cards: [CardPrinting]) -> [CardPrinting] {
    var pool = CardDataPool()
    return cards.map { pool.share($0) }
}

extension Library {
    /// Stejná knihovna, jen opakovaná data karet drží v paměti jednou.
    func sharingRepeatedData() -> Library {
        var pool = CardDataPool()
        func share(_ list: inout [CardEntry]) {
            for index in list.indices { list[index].card = pool.share(list[index].card) }
        }
        var library = self
        share(&library.collection)
        share(&library.wishlist)
        for index in library.decks.indices {
            for board in DeckBoard.allCases { share(&library.decks[index][board]) }
        }
        return library
    }
}
