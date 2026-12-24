import Foundation
import Testing
@testable import KartickyCore

// Skenování balíčku a jazyky karet (docs/swiftui-plan.md, fáze 3). Texty OCR jsou tak, jak je
// Vision čte ze skutečných karet: jméno nahoře, mana vpravo jako čísla nebo písmena.

private func card(
    _ id: String, _ name: String, lang: String = "en", printed: String? = nil, set: String = "m10",
    number: String = "1", oracle: String = "o1", type: String = "Instant", identity: [String] = [], eur: Double? = nil
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(id), "name": .string(name), "lang": .string(lang), "set": .string(set),
        "collectorNumber": .string(number), "oracleId": .string(oracle), "typeLine": .string(type),
        "colorIdentity": .array(identity.map(JSONValue.string)),
    ]
    if let printed { json["printedName"] = .string(printed) }
    if let eur { json["prices"] = .object(["eur": .number(eur)]) }
    return CardPrinting(json: json)
}

// MARK: - Text karty

@Test func typeLineTellsLanguage() {
    #expect(languagesFromTypeLine("Creatura — Elfo Druido").first == "it")
    #expect(languagesFromTypeLine("Istantaneo").first == "it")
    #expect(languagesFromTypeLine("Kreatur — Elf, Druide").first == "de")
    #expect(languagesFromTypeLine("Spontanzauber").first == "de")
    #expect(languagesFromTypeLine("Legendäre Kreatur — Mensch").first == "de")
    #expect(languagesFromTypeLine("Hexerei").first == "de")
    #expect(languagesFromTypeLine("Stregoneria").first == "it")
    #expect(languagesFromTypeLine("Éphémère").first == "fr")
    #expect(languagesFromTypeLine("Conjuro").first == "es")
    #expect(languagesFromTypeLine("Creature — Elf Druid").first == "en")
    #expect(languagesFromTypeLine("Gegenzauber ist toll").isEmpty)
    // „Land“ je anglicky i německy: samo nerozhodne, s „Standard“ ano.
    #expect(Set(languagesFromTypeLine("Land")) == ["en", "de"])
    #expect(languagesFromTypeLine("Standardland — Wald").first == "de")
}

@Test func scriptTellsLanguage() {
    #expect(languagesFromScript("稲妻") == ["zhs", "zht", "ja"])
    #expect(languagesFromScript("ショック") == ["ja"])
    #expect(languagesFromScript("Молния") == ["ru"])
    #expect(languagesFromScript("Fulmine").isEmpty)
}

@Test func nameFromTopLines() {
    #expect(cardNameCandidates(["Fulmine R", "Istantaneo", "Fulmine infligge 3 danni"]).first == "Fulmine")
    #expect(cardNameCandidates(["Llanowarelfen G", "Kreatur — Elf, Druide"]).first == "Llanowarelfen")
    #expect(cardNameCandidates(["2", "Gegenzauber 1UU"]).first == "Gegenzauber")
    #expect(cardNameCandidates(["Æther Vial {1}"]).first == "Æther Vial")
    #expect(cardNameCandidates(["12", "§§"]).isEmpty)
}

@Test func foldingAndSimilarity() {
    #expect(foldScanText("Ætherflux Reservoir") == "aetherflux reservoir")
    #expect(foldScanText("Ausrüstung — Straße") == "ausrustung strasse")
    #expect(foldScanText("Jace, l'Esprit") == "jace lesprit")
    #expect(nameSimilarity("Llanowarelfen", "Llanowarelfen") == 1)
    #expect(nameSimilarity("Llan0warelfen", "Llanowarelfen") > 0.9)
    #expect(nameSimilarity("Fulmine", "Shock") < 0.5)
}

// MARK: - Rozpoznání

private func lookup(
    sets: [String: CardPrinting] = [:], names: [String: [CardPrinting]] = [:], fuzzy: [String: CardPrinting] = [:]
) -> ScanLookup {
    ScanLookup(
        bySetNumber: { set, number, lang in sets["\(set)/\(number)/\(lang ?? "")"] },
        byName: { name, exact, lang in
            let key = (exact ? "" : "~") + foldScanText(name) + (lang.map { "@" + $0 } ?? "")
            return names[key] ?? []
        },
        fuzzy: { name in fuzzy[foldScanText(name)] }
    )
}

@Test func collectorLineGivesExactPrinting() async {
    let bolt = card("x", "Lightning Bolt", lang: "it", printed: "Fulmine", set: "mh3", number: "123")
    let result = await identifyScan(lines: ["Fulmine R", "Istantaneo", "0123 C", "MH3 • IT"], lookup: lookup(sets: ["mh3/123/it": bolt]))
    #expect(result.status == .found)
    #expect(result.method == .collectorLine)
    #expect(result.printing?.id == "x")
}

@Test func oldItalianCardByPrintedName() async {
    // Karta bez řádku se sběratelským číslem: jméno je jen italsky.
    let printings = [
        card("en", "Lightning Bolt", set: "m10"),
        card("de", "Lightning Bolt", lang: "de", printed: "Blitzschlag", set: "m10"),
        card("it-new", "Lightning Bolt", lang: "it", printed: "Fulmine", set: "m10"),
        card("it-old", "Lightning Bolt", lang: "it", printed: "Fulmine", set: "4ed"),
    ]
    let result = await identifyScan(lines: ["Fulmine R", "Istantaneo"], lookup: lookup(names: ["fulmine": printings]))
    #expect(result.status == .found)
    #expect(result.printing?.id == "it-new")
    #expect(result.printing?.lang == "it")
    #expect(result.alternatives.first?.id == "it-old")
}

@Test func germanCardWithOcrTypo() async {
    let printings = [
        card("en", "Llanowar Elves", type: "Creature — Elf Druid"),
        card("de", "Llanowar Elves", lang: "de", printed: "Llanowarelfen", type: "Creature — Elf Druid"),
    ]
    // OCR spletl jedno písmeno: přesné hledání nic, volné najde.
    let result = await identifyScan(
        lines: ["Llanowarelfcn G", "Kreatur — Elf, Druide"], lookup: lookup(names: ["~llanowarelfcn": printings])
    )
    #expect(result.printing?.id == "de")
    #expect(result.status == .found)
}

@Test func sameNameInManyLanguagesUsesTypeLineThenBatch() {
    // Jméno planeswalkera je stejné ve všech jazycích.
    let printings = [
        card("en", "Liliana Vess", type: "Legendary Planeswalker — Liliana"),
        card("de", "Liliana Vess", lang: "de", printed: "Liliana Vess"),
        card("it", "Liliana Vess", lang: "it", printed: "Liliana Vess"),
    ]
    let byType = pickByName("Liliana Vess", printings, hinted: ["it"], preferred: [])
    #expect(byType?.printing?.lang == "it")
    #expect(byType?.status == .found)
    let byBatch = pickByName("Liliana Vess", printings, hinted: [], preferred: ["de", "en"])
    #expect(byBatch?.printing?.lang == "de")
    #expect(byBatch?.status == .uncertain)
    #expect(byBatch?.reason?.contains("němčina") == true)
}

@Test func unknownTextIsNotFound() async {
    let result = await identifyScan(lines: ["xx", "12"], lookup: lookup())
    #expect(result.status == .notFound)
    #expect(pickByName("Shock", [card("a", "Lightning Bolt")], hinted: [], preferred: []) == nil)
}

@Test func fuzzyEnglishIsUncertainForForeignTypeLine() async {
    let bolt = card("en", "Lightning Bolt")
    let result = await identifyScan(lines: ["Lightning Bolt R", "Istantaneo"], lookup: lookup(fuzzy: ["lightning bolt": bolt]))
    #expect(result.method == .fuzzyName)
    #expect(result.status == .uncertain)
}

@Test func otherPrintingReplacesSavedCopyWithoutAddingOne() {
    let unf = card("gm-unf", "Gray Merchant of Asphodel", set: "unf", number: "75", oracle: "gm")
    let ths = card("gm-ths", "Gray Merchant of Asphodel", set: "ths", number: "89", oracle: "gm")
    var batch = ScanBatch(target: .quick(.collection), startedAt: "t")
    let result = ScanIdentification(status: .found, method: .collectorLine, printing: unf, foil: true)
    guard let item = batch.add(result, id: "1", now: "t") else { Issue.record("karta se nepřidala"); return }
    #expect(item.finish == .foil)
    var library = applyScanItem(emptyLibrary(), item, now: "t")
    #expect(library.collection.map(\.key) == ["gm-unf:foil"])

    // „Jiná edice“ v rychlém režimu: zápis se vezme zpět a zapíše znovu s jiným tiskem.
    library = unapplyScanItem(library, batch.items[0], now: "t")
    batch.replace("1", with: ths)
    library = applyScanItem(library, batch.items[0], now: "t")
    #expect(library.collection.map(\.key) == ["gm-ths:foil"])
    #expect(library.collection.reduce(0) { $0 + $1.quantity } == 1)
    #expect(batch.items[0].alternatives.map(\.id) == ["gm-unf"])
}

@Test func alternativesAreSamePrintingsOtherThanCurrent() {
    let unf = card("gm-unf", "Gray Merchant of Asphodel", set: "unf", number: "75", oracle: "gm")
    let ths = card("gm-ths", "Gray Merchant of Asphodel", set: "ths", number: "89", oracle: "gm")
    let thsDE = card("gm-ths-de", "Gray Merchant of Asphodel", lang: "de", set: "ths", number: "89", oracle: "gm")
    let other = card("x", "Gray Ogre", oracle: "x")
    #expect(sortedAlternatives([thsDE, unf, other, ths, ths], like: unf).map(\.id) == ["gm-ths", "gm-ths-de"])
    #expect(sortedAlternatives([unf], like: unf).isEmpty)
}

// MARK: - Dávka

@Test func batchSummaryAndCommander() {
    var batch = ScanBatch(target: .always(.newDeck), startedAt: "2026-12-09T00:00:00.000Z")
    let commander = card("c", "Omnath", lang: "de", printed: "Omnath", type: "Legendary Creature — Elemental", identity: ["G", "R"], eur: 2)
    let other = card("e", "Llanowar Elves", lang: "de", type: "Creature — Elf Druid", identity: ["G"], eur: 0.5)
    let bolt = card("b", "Lightning Bolt", lang: "it", identity: ["R"], eur: 1)
    _ = batch.add(ScanIdentification(status: .found, method: .name, printing: commander), id: "1", now: "t")
    _ = batch.add(ScanIdentification(status: .found, method: .name, printing: other), id: "2", now: "t")
    _ = batch.add(ScanIdentification(status: .uncertain, method: .name, printing: bolt, reason: "Jméno přečteno jen zčásti"), id: "3", now: "t")
    batch.update("2") { $0.quantity = 2 }
    #expect(batch.cardCount == 4)
    #expect(batch.value(.eur) == 4)
    #expect(batch.languages.map(\.lang) == ["de", "it"])
    #expect(batch.toCheck.map(\.id) == ["3"])
    #expect(suggestedCommander(batch.items)?.id == "1")
    batch.replace("3", with: card("b2", "Lightning Bolt", lang: "en"))
    #expect(batch.toCheck.isEmpty)
    #expect(batch.items[2].alternatives.first?.id == "b")
}

@Test func applyBatchCreatesDeckAndFillsLists() throws {
    var batch = ScanBatch(target: .ask, startedAt: "t")
    let cards = [
        card("c", "Omnath", type: "Legendary Creature — Elemental", identity: ["G"]),
        card("e", "Llanowar Elves", identity: ["G"]), card("s", "Sol Ring"), card("w", "Wish"), card("x", "Skipped"),
    ]
    for (index, printing) in cards.enumerated() {
        _ = batch.add(ScanIdentification(status: .found, method: .name, printing: printing), id: "\(index)", now: "t")
    }
    #expect(batch.waiting.count == 5)
    batch.update("0") { $0.destination = .newDeck }
    batch.update("1") { $0.destination = .newDeck }
    batch.update("2") { $0.destination = .collection }
    batch.update("3") { $0.destination = .wishlist }

    let library = applyScanBatch(
        emptyLibrary(), batch, newDeckId: "d1", deckName: "Les", commanderItemId: "0", alsoToCollection: true, now: "t"
    )
    let deck = try #require(library.decks.first)
    #expect(deck.name == "Les")
    #expect(deck.deckFormat == .commander)
    #expect(deck.kind == .physical)
    #expect(deck.commander.map(\.card.id) == ["c"])
    #expect(deck.main.map(\.card.id) == ["e"])
    #expect(Set(library.collection.map(\.card.id)) == ["c", "e", "s"])
    #expect(library.wishlist.map(\.card.id) == ["w"])
}

@Test func newBatchAsksForEachCard() {
    var batch = ScanBatch(startedAt: "t")
    #expect(batch.target == .ask)
    let item = batch.add(ScanIdentification(status: .found, method: .name, printing: card("a", "A")), id: "1", now: "t")
    #expect(item?.destination == nil)
    #expect(batch.waiting.map(\.id) == ["1"])
    batch.update("1") { $0.destination = .collection }
    #expect(batch.waiting.isEmpty)
}

@Test func batchSurvivesSaving() throws {
    var batch = ScanBatch(target: .always(.deck("d")), startedAt: "t")
    _ = batch.add(ScanIdentification(status: .found, method: .name, printing: card("a", "A")), id: "1", now: "t")
    let again = try JSONDecoder().decode(ScanBatch.self, from: JSONEncoder().encode(batch))
    #expect(again == batch)
    #expect(again.items[0].destination == .deck("d"))
}

@Test func ocrTypoInTranslatedNameFoundByFragment() async {
    // „Fulmlne“: přesné i volné hledání nic, kus jména „Fulm“ v italštině kartu najde.
    #expect(nameFragments("Fulmlne") == ["fulm", "mlne"])
    #expect(nameFragments("Shock").isEmpty)
    let printings = [
        card("it", "Lightning Bolt", lang: "it", printed: "Fulmine"),
        card("it2", "Fulminate", lang: "it", printed: "Fulminazione", oracle: "o2"),
    ]
    let result = await identifyScan(lines: ["Fulmlne R", "Istantaneo"], lookup: lookup(names: ["~fulm@it": printings]))
    #expect(result.printing?.id == "it")
    #expect(result.printing?.lang == "it")
    #expect(result.status == .found)
}

// MARK: - Rychlý sken bez zastavení

@Test func quickScanWritesEachCardAndUndoes() throws {
    var library = createQuickScanDeck(emptyLibrary(), id: "d", now: "t")
    let deck = try #require(library.decks.first)
    #expect(deck.kind == .physical)
    #expect(deck.name == quickScanDeckName)

    var batch = ScanBatch(target: .quick(.deck("d")), startedAt: "t")
    #expect(batch.target.isQuick)
    let commander = card("c", "Omnath", type: "Legendary Creature — Elemental", identity: ["G"])
    let elf = card("e", "Llanowar Elves", lang: "de", printed: "Llanowarelfen", identity: ["G"])
    for (index, printing) in [commander, elf, elf].enumerated() {
        let added = batch.add(ScanIdentification(status: .found, method: .name, printing: printing), id: "\(index)", now: "t")
        let item = try #require(added)
        #expect(item.destination == .deck("d"))
        library = applyScanItem(library, item, now: "t")
    }
    #expect(library.decks[0].main.map(\.quantity) == [1, 2])

    // Vrátit jeden kus elfa.
    library = unapplyScanItem(library, batch.items[2], now: "t")
    batch.remove("2")
    #expect(library.decks[0].main.map(\.quantity) == [1, 1])

    library = finishQuickScanDeck(library, deckId: "d", items: batch.items, now: "t")
    let finished = library.decks[0]
    #expect(finished.commander.map(\.card.id) == ["c"])
    #expect(finished.main.map(\.card.id) == ["e"])
    #expect(finished.deckFormat == .commander)
    #expect(finished.name == "Omnath")
}

@Test func quickScanToCollectionAndWishlist() {
    let bolt = card("b", "Lightning Bolt", lang: "it", printed: "Fulmine")
    let toCollection = ScanItem(id: "1", card: bolt, finish: .foil, destination: .collection, scannedAt: "t")
    let toWishlist = ScanItem(id: "2", card: bolt, destination: .wishlist, scannedAt: "t")
    var library = applyScanItem(emptyLibrary(), toCollection, now: "t")
    library = applyScanItem(library, toWishlist, now: "t")
    #expect(library.collection.map(\.key) == ["b:foil"])
    #expect(library.wishlist.map(\.key) == ["b:nonfoil"])
    library = unapplyScanItem(library, toCollection, now: "t")
    #expect(library.collection.isEmpty)
    #expect(library.wishlist.count == 1)
}

@Test func quickDeckCardGoesToCollectionTooAndBack() throws {
    #expect(ScanBatch(target: .quick(.newDeck), startedAt: "t").alsoToCollection == true)
    #expect(ScanBatch(target: .quick(.deck("d")), startedAt: "t").alsoToCollection == nil)

    var library = createQuickScanDeck(emptyLibrary(), id: "d", now: "t")
    var batch = ScanBatch(target: .quick(.deck("d")), startedAt: "t")
    batch.alsoToCollection = true
    let elf = ScanIdentification(status: .found, method: .name, printing: card("e", "Llanowar Elves"))
    let added = batch.add(elf, id: "1", now: "t")
    let item = try #require(added)
    #expect(item.alsoToCollection == true)
    library = applyScanItem(library, item, now: "t")
    #expect(library.collection.map(\.quantity) == [1])
    #expect(library.decks[0].main.map(\.quantity) == [1])
    library = unapplyScanItem(library, item, now: "t")
    #expect(library.collection.isEmpty)
    #expect(library.decks[0].main.isEmpty)

    // Do Sbírky samotné se karta nezapíše dvakrát.
    batch.target = .quick(.collection)
    let toCollection = batch.add(elf, id: "2", now: "t")
    #expect(toCollection?.destination == .collection)
    #expect(toCollection?.alsoToCollection == nil)
}

// MARK: - Edice a foil

private func printing(
    _ id: String, set: String, number: String, artist: String, released: String, finishes: [String] = ["nonfoil", "foil"]
) -> CardPrinting {
    var result = card(id, "Lightning Bolt", lang: "de", printed: "Blitzschlag", set: set, number: number)
    result.json["artist"] = .string(artist)
    result.json["releasedAt"] = .string(released)
    result.json["finishes"] = .array(finishes.map(JSONValue.string))
    return result
}

@Test func scanCardKeepsArtistReleaseAndFinishes() {
    let raw: JSONValue = .object([
        "id": .string("x"), "name": .string("Bolt"), "artist": .string("Christopher Rush"),
        "released_at": .string("1994-04-01"), "finishes": .array([.string("nonfoil")]),
    ])
    let card = parseScanCard(raw)
    #expect(card.artist == "Christopher Rush")
    #expect(card.releasedAt == "1994-04-01")
    #expect(card.finishes == ["nonfoil"])
}

@Test func cluesFromOldAndNewCards() {
    let old = scanClues(["Blitzschlag", "Spontanzauber", "Illus. Christopher Rush", "™ & © 1994 Wizards of the Coast, Inc."])
    #expect(old.year == 1994)
    #expect(old.footer.contains("rush"))
    #expect(old.number == nil)
    #expect(old.foil == nil)

    let mid = scanClues(["Blitzschlag", "Spontanzauber", "Illus. Christopher Moeller", "146/249", "© 2009 Wizards"])
    #expect(mid.number == "146")
    #expect(mid.year == 2009)

    let foil = scanClues(["Blitzschlag", "0123 R", "MH3 ★ DE"])
    #expect(foil.collectorLine == CollectorLine(set: "mh3", number: "123", lang: "de"))
    #expect(foil.foil == true)
    let plain = scanClues(["Blitzschlag", "0123 R", "MH3 • DE"])
    #expect(plain.foil == false)
}

@Test func editionFromNumberArtistAndYear() async {
    let printings = [
        printing("new", set: "2x2", number: "117", artist: "Christopher Moeller", released: "2022-07-08"),
        printing("m10", set: "m10", number: "146", artist: "Christopher Moeller", released: "2009-07-17"),
        printing("4ed", set: "4ed", number: "208", artist: "Christopher Rush", released: "1995-04-01", finishes: ["nonfoil"]),
    ]
    let byName = lookup(names: ["blitzschlag": printings])
    // Bez stop nejnovější.
    let newest = await identifyScan(lines: ["Blitzschlag R", "Spontanzauber"], lookup: byName)
    #expect(newest.printing?.id == "new")
    // Číslo 146/249 a rok 2009 → Magic 2010.
    let m10 = await identifyScan(lines: ["Blitzschlag R", "Spontanzauber", "146/249", "© 2009 Wizards"], lookup: byName)
    #expect(m10.printing?.id == "m10")
    #expect(m10.foil == nil)
    // Ilustrátor Rush a rok 1995 → Fourth Edition; ta foil nemá.
    let old = await identifyScan(lines: ["Blitzschlag R", "Spontanzauber", "Illus. Christopher Rush", "© 1995 Wizards"], lookup: byName)
    #expect(old.printing?.id == "4ed")
    #expect(old.foil == false)
    #expect(old.alternatives.map(\.id).contains("new"))
}

/// Promo z Ultimate Masters má na kartě „UMA“, na Scryfallu je to edice „puma“.
@Test func promoWithoutPrefixIsFoundByNumber() async {
    let printings = [
        printing("uma", set: "uma", number: "188", artist: "A", released: "2018-12-07"),
        printing("puma", set: "puma", number: "U19", artist: "A", released: "2018-12-07"),
    ]
    let byName = lookup(names: ["blitzschlag": printings])
    let promo = await identifyScan(lines: ["Blitzschlag", "Spontanzauber", "U19 M", "UMA • EN"], lookup: byName)
    #expect(promo.printing?.id == "puma")
    let regular = await identifyScan(lines: ["Blitzschlag", "Spontanzauber", "188/254 M", "UMA • EN"], lookup: byName)
    #expect(regular.printing?.id == "uma")
}

@Test func foilFromStarAndFromBatchSwitch() async {
    let foilOnly = printing("f", set: "sld", number: "1", artist: "A", released: "2023-01-01", finishes: ["foil"])
    #expect(scannedFoil(foilOnly, ScanClues(footer: "")) == true)

    let modern = printing("m", set: "mh3", number: "123", artist: "A", released: "2024-06-14")
    let byLine = lookup(sets: ["mh3/123/de": modern])
    let starred = await identifyScan(lines: ["Blitzschlag", "0123 R", "MH3 ★ DE"], lookup: byLine)
    #expect(starred.printing?.id == "m")
    #expect(starred.foil == true)

    var batch = ScanBatch(target: .quick(.collection), startedAt: "t")
    let first = batch.add(starred, id: "1", now: "t")
    #expect(first?.finish == .foil)
    let unknown = ScanIdentification(status: .found, method: .name, printing: modern)
    let second = batch.add(unknown, id: "2", now: "t")
    #expect(second?.finish == .nonfoil)
    batch.scanningFoils = true
    let third = batch.add(unknown, id: "3", now: "t")
    #expect(third?.finish == .foil)
    var known = unknown
    known.foil = false
    let fourth = batch.add(known, id: "4", now: "t")
    #expect(fourth?.finish == .nonfoil)
}
