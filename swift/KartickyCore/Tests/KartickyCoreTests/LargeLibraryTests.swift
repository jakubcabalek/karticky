import Foundation
import Testing
@testable import KartickyCore

// Velká sbírka (20 000 řádků, jako u sběratele s mnoha šanony): načtení, uložení, úpravy
// a výpočty nad celou sbírkou musí zůstat rychlé. Limity jsou volné (CI stroje jsou pomalé),
// chytí ale zpomalení o řád, třeba návrat k JSONDecoder nebo kvadratický algoritmus.

private func card(_ index: Int) -> CardPrinting {
    CardPrinting(json: [
        "id": .string("id-\(index)"), "oracleId": .string("oracle-\(index % 5_000)"),
        "name": .string("Karta \(index % 5_000)"), "set": .string("s\(index % 40)"), "setName": .string("Edice"),
        "collectorNumber": .string("\(index % 300)"), "lang": .string("en"), "rarity": .string("common"),
        "typeLine": .string("Creature — Elf Druid"), "manaCost": .string("{1}{G}"), "cmc": .number(2),
        "oracleText": .string("{T}: Add {G}. Whenever another Elf enters, untap this."),
        "colors": .array([.string("G")]), "colorIdentity": .array([.string("G")]),
        "keywords": .array([]), "power": .string("1"), "toughness": .string("1"),
        "legalities": .object(["commander": .string("legal"), "modern": .string("legal"), "standard": .string("not_legal")]),
        "imageSmall": .string("https://cards.scryfall.io/small/front/a/b/\(index).jpg"),
        "imageNormal": .string("https://cards.scryfall.io/normal/front/a/b/\(index).jpg"),
        "prices": .object(["eur": .number(Double(index % 700) / 10), "usd": .number(0.25)]),
    ])
}

private func largeLibrary(_ count: Int) -> Library {
    var library = Library(deleted: [:])
    library.collection = (0..<count).map { index in
        CardEntry(
            key: entryKey("id-\(index)", index.isMultiple(of: 7) ? .foil : .nonfoil), card: card(index),
            quantity: 1 + index % 4, finish: index.isMultiple(of: 7) ? .foil : .nonfoil,
            addedAt: "2026-11-\(String(format: "%02d", 1 + index % 28))T10:00:00.000Z"
        )
    }
    library.wishlist = (0..<500).map { CardEntry(key: "w\($0):nonfoil", card: card($0 + count), quantity: 1, finish: .nonfoil, addedAt: nil) }
    library.decks = (0..<20).map { deck in
        Deck(
            id: "d\(deck)", name: "Balíček \(deck)", format: "commander",
            main: (0..<99).map { CardEntry(key: "m\($0):nonfoil", card: card(deck * 99 + $0 * 3), quantity: 1, finish: .nonfoil, addedAt: nil) },
            createdAt: "2026-11-01T00:00:00.000Z", updatedAt: "2026-11-01T00:00:00.000Z"
        )
    }
    for index in 0..<3_000 { library.deleted?["c:gone-\(index):nonfoil"] = "2026-11-20T10:00:00.000Z" }
    return library
}

/// Ladicí sestavení (bez optimalizací) je mnohem pomalejší; limity se mu úměrně povolí.
#if DEBUG
private let slack = 10.0
#else
private let slack = 1.0
#endif

private func seconds(_ work: () throws -> Void) rethrows -> Double {
    let clock = ContinuousClock()
    let duration = try clock.measure(work)
    return Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
}

@Test func largeLibraryLoadsAndSavesQuickly() throws {
    let library = largeLibrary(20_000)
    var data = Data()
    let save = seconds { data = library.encoded() }
    var loaded = Library()
    let load = try seconds { loaded = try Library.decode(data) }
    #expect(loaded == library)
    #expect(loaded.entryCount == library.entryCount)
    #expect(save < 3 * slack, "uložení trvalo \(save) s")
    #expect(load < 3 * slack, "načtení trvalo \(load) s")
}

@Test func largeLibraryEditsStayFast() {
    let library = largeLibrary(20_000)
    let now = "2026-12-01T10:00:00.000Z"
    let elapsed = seconds {
        var current = library
        for step in 0..<20 {
            let before = current
            current.collection = addCard(current.collection, card(step), finish: .nonfoil, now: now)
            current.collection = setQuantity(current.collection, entryKey("id-\(step + 100)", .nonfoil), 0)
            current = recordDeletions(before, current, now: now)
        }
        #expect(current.deleted?["c:id-100:nonfoil"] == now)
    }
    #expect(elapsed < 5 * slack, "20 úprav trvalo \(elapsed) s")
}

@Test func largeLibraryAggregatesStayFast() {
    let library = largeLibrary(20_000)
    let elapsed = seconds {
        _ = listValue(library.collection, .eur)
        _ = totalCards(library.collection)
        _ = priceAlerts(library.wishlist)
        _ = libraryCardIds(library)
        for deck in library.decks { _ = missingForDeck(deck, library.collection) }
        _ = mergeLibraries(library, library)
    }
    #expect(elapsed < 5 * slack, "výpočty trvaly \(elapsed) s")
}

@Test func copiesByIdentityMatchesCopiesOf() {
    let library = largeLibrary(2_000)
    let counts = copiesByIdentity(library.collection)
    for index in stride(from: 0, to: 2_000, by: 97) {
        let printing = card(index)
        #expect(counts[printing.identity, default: 0] == copiesOf(library.collection, printing))
    }
}

@Test func canonicalDatesCompareAsText() {
    #expect(isCanonicalISO("2026-11-17T12:00:00.000Z"))
    #expect(!isCanonicalISO("2026-11-17T12:00:00Z"))
    #expect(!isCanonicalISO("2026-11-17T12:00:00.000+01:00"))
    #expect(!isCanonicalISO("2026-11-17 12:00:00.000Z"))
    #expect(!isCanonicalISO(""))
}

@Test func tombstonesExpireTheSameForEveryDateShape() {
    let now = "2026-12-01T00:00:00.000Z"
    let before = Library(deleted: [
        "c:fresh:nonfoil": "2026-11-30T23:59:59.999Z",
        "c:edge:nonfoil": "2026-08-03T00:00:00.000Z", // přesně 120 dní: zůstane
        "c:old:nonfoil": "2026-08-02T23:59:59.999Z",
        "c:oldShort:nonfoil": "2026-08-01T10:00:00Z",
        "c:freshOffset:nonfoil": "2026-11-30T10:00:00+01:00",
        "c:garbage:nonfoil": "není datum",
    ])
    let after = recordDeletions(before, before, now: now)
    #expect(Set((after.deleted ?? [:]).keys) == [
        "c:fresh:nonfoil", "c:edge:nonfoil", "c:freshOffset:nonfoil", "c:garbage:nonfoil",
    ])
}
