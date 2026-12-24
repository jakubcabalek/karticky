import Foundation

// Knihovna ↔ bajty souboru. Rychlý parser (`JSONValue.parse`) místo `JSONDecoder`,
// ať se i sbírka s desítkami tisíc karet načte při startu hned.

extension Library {
    /// Uložená data → knihovna. Neplatný JSON vyhodí chybu (soubor je poškozený);
    /// platný JSON s nečekaným obsahem opraví `normalizeLibrary`, jako v TypeScriptu.
    public static func decode(_ data: Data) throws -> Library {
        normalizeLibrary(try JSONValue.parse(data)).sharingRepeatedData()
    }

    /// Knihovna → bajty souboru (kompaktní JSON se seřazenými klíči).
    public func encoded() -> Data {
        json.serialized(sortedKeys: true)
    }

    /// Řádků celkem (sbírka, wishlist, balíčky): kontrola, že se nic neztratilo.
    public var entryCount: Int {
        collection.count + wishlist.count + decks.reduce(0) { $0 + deckEntries($1).count }
    }
}
