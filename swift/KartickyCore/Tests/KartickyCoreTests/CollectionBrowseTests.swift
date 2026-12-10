import Foundation
import Testing
@testable import KartickyCore

private func entry(
    _ name: String, type: String = "Instant", colors: [String] = [], set: String = "dom", lang: String = "en",
    finish: Finish = .nonfoil, eur: Double? = nil, eurFoil: Double? = nil, added: String? = nil
) -> CardEntry {
    var card = CardPrinting(json: [
        "id": .string("\(name)-\(set)-\(lang)"), "name": .string(name), "typeLine": .string(type),
        "colors": .array(colors.map(JSONValue.string)), "set": .string(set), "setName": .string(set.uppercased()),
        "lang": .string(lang)
    ])
    card.prices = CardPrices(eur: eur, eurFoil: eurFoil)
    return CardEntry(key: entryKey(card.id, finish), card: card, quantity: 1, finish: finish, addedAt: added)
}

private func price(_ entry: CardEntry) -> Double? { entryPrice(entry, .eur) }

private let sample = [
    entry("Sol Ring", type: "Artifact", set: "c21", eur: 1.5, added: "2026-12-01"),
    entry("Llanowar Elves", type: "Creature — Elf Druid", colors: ["G"], eur: 0.2, added: "2026-12-03"),
    entry("Counterspell", colors: ["U"], set: "mh2", lang: "it", finish: .foil, eur: 0.5, eurFoil: 12, added: "2026-12-02"),
    entry("Bez ceny", type: "Sorcery", colors: ["R"], added: "2026-12-05"),
    entry("Forest", type: "Basic Land — Forest", eur: 0.1),
    entry("Dryad Arbor", type: "Land Creature — Forest Dryad", colors: ["G"], eur: 3, added: "2026-12-04")
]

@Test func priceSortUsesUnitPriceOfFinishAndKeepsUnpricedLast() {
    let high = browseCollection(sample, sort: .priceHigh, price: price).map(\.card.name)
    // Foil Counterspell stojí 12 € (ne 0,5 € za nonfoil).
    #expect(high == ["Counterspell", "Dryad Arbor", "Sol Ring", "Llanowar Elves", "Forest", "Bez ceny"])
    let low = browseCollection(sample, sort: .priceLow, price: price).map(\.card.name)
    #expect(low == ["Forest", "Llanowar Elves", "Sol Ring", "Dryad Arbor", "Counterspell", "Bez ceny"])
}

@Test func nameAndDateSorts() {
    #expect(browseCollection(sample, sort: .nameAscending, price: price).first?.card.name == "Bez ceny")
    #expect(browseCollection(sample, sort: .nameDescending, price: price).first?.card.name == "Sol Ring")
    #expect(browseCollection(sample, sort: .newest, price: price).map(\.card.name)
        == ["Bez ceny", "Dryad Arbor", "Llanowar Elves", "Counterspell", "Sol Ring", "Forest"])
    #expect(browseCollection(sample, sort: .oldest, price: price).map(\.card.name)
        == ["Sol Ring", "Counterspell", "Llanowar Elves", "Dryad Arbor", "Bez ceny", "Forest"])
}

@Test func typeFilterAcceptsAnyOfSelectedTypes() {
    let filters = CollectionFilters(types: [.creature, .artifact])
    let names = browseCollection(sample, filters: filters, sort: .nameAscending, price: price).map(\.card.name)
    #expect(names == ["Dryad Arbor", "Llanowar Elves", "Sol Ring"])
    // „Elf“ v podtypu není typ Land; Dryad Arbor je zároveň země.
    let lands = browseCollection(sample, filters: CollectionFilters(types: [.land]), sort: .nameAscending, price: price)
    #expect(lands.map(\.card.name) == ["Dryad Arbor", "Forest"])
}

@Test func filtersCombineWithSearchAndSort() {
    var filters = CollectionFilters(types: [.creature, .land], colors: [.green])
    #expect(browseCollection(sample, query: "dry", filters: filters, sort: .priceHigh, price: price).map(\.card.name) == ["Dryad Arbor"])
    filters.maxPrice = 1
    #expect(browseCollection(sample, filters: filters, sort: .priceHigh, price: price).map(\.card.name) == ["Llanowar Elves"])
    #expect(filters.activeCount == 4)
}

@Test func colorlessSetLanguageFinishAndPriceRange() {
    let colorless = browseCollection(sample, filters: CollectionFilters(colors: [.colorless]), sort: .nameAscending, price: price)
    #expect(colorless.map(\.card.name) == ["Forest", "Sol Ring"])
    #expect(browseCollection(sample, filters: CollectionFilters(sets: ["mh2"]), price: price).map(\.card.name) == ["Counterspell"])
    #expect(browseCollection(sample, filters: CollectionFilters(languages: ["it"]), price: price).map(\.card.name) == ["Counterspell"])
    #expect(browseCollection(sample, filters: CollectionFilters(finish: .foil), price: price).map(\.card.name) == ["Counterspell"])
    // Rozpětí: karta bez ceny neprojde; hranice se počítají.
    let range = CollectionFilters(minPrice: 0.2, maxPrice: 3)
    #expect(browseCollection(sample, filters: range, sort: .priceLow, price: price).map(\.card.name)
        == ["Llanowar Elves", "Sol Ring", "Dryad Arbor"])
}

@Test func chipsRemoveOneFilterAtATime() {
    let filters = CollectionFilters(types: [.land, .creature], colors: [.green], sets: ["mh2"], finish: .foil, minPrice: 1)
    #expect(filters.chips == [.type(.creature), .type(.land), .color(.green), .set("mh2"), .finish(.foil), .price])
    let fewer = CollectionFilterChip.type(.land).removed(from: filters)
    #expect(fewer.types == [.creature])
    #expect(CollectionFilterChip.price.removed(from: filters).minPrice == nil)
    #expect(fewer.activeCount == 5)
}

@Test func searchMatchesPrintedNameTypeAndSet() {
    var italian = entry("Counterspell", colors: ["U"], set: "mh2", lang: "it")
    italian.card.json["printedName"] = .string("Contromagia")
    #expect(collectionMatchesQuery(italian, "contro"))
    #expect(collectionMatchesQuery(italian, "MH2"))
    #expect(collectionMatchesQuery(italian, "instant"))
    #expect(!collectionMatchesQuery(italian, "elf"))
}

@Test func setAndLanguageOptions() {
    #expect(collectionSets(sample).map(\.code) == ["c21", "dom", "mh2"])
    #expect(collectionLanguages(sample) == ["en", "it"])
}

@Test func changingPrintingKeepsQuantityAndDate() {
    var original = entry("Counterspell", colors: ["U"], set: "mh2", lang: "it", eur: 0.5, added: "2026-12-02")
    original.quantity = 2
    original.extra["binder"] = .string("Modrý")
    let other = entry("Counterspell", colors: ["U"], set: "tmp", eur: 4).card
    let list = [sample[0], original]
    let changed = changeEntryPrinting(list, key: original.key, to: other, finish: .foil)
    #expect(changed.count == 2)
    #expect(changed[1].key == entryKey(other.id, .foil))
    #expect(changed[1].card.set == "tmp")
    #expect(changed[1].finish == .foil)
    #expect(changed[1].quantity == 2)
    #expect(changed[1].addedAt == "2026-12-02")
    #expect(changed[1].extra["binder"] == .string("Modrý"))
    #expect(totalCards(changed) == totalCards(list))
}

@Test func changingPrintingMergesIntoExistingRow() {
    let foil = entry("Sol Ring", type: "Artifact", set: "c21", finish: .foil, eurFoil: 3)
    let list = [sample[0], foil]
    // Nonfoil Sol Ring přepnutý na foil: přičte se k foil řádku, nic se nezdvojí.
    let changed = changeEntryPrinting(list, key: sample[0].key, to: sample[0].card, finish: .foil)
    #expect(changed.map(\.key) == [foil.key])
    #expect(changed[0].quantity == 2)
    // Stejný tisk a provedení: jen aktualizovaná karta, jinak beze změny.
    #expect(changeEntryPrinting(list, key: foil.key, to: foil.card, finish: .foil) == list)
    // Neznámý klíč nic nemění.
    #expect(changeEntryPrinting(list, key: "nic", to: foil.card, finish: .foil) == list)
}
