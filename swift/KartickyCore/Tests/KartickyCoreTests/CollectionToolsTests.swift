import Foundation
import Testing
@testable import KartickyCore

// Import a export CSV, šanony, stav karty, doplňování edic a výměna.

private func card(
    _ id: String, _ name: String, set: String = "neo", number: String = "1", lang: String = "en",
    eur: Double? = nil, eurFoil: Double? = nil
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(id), "name": .string(name), "set": .string(set), "setName": .string("Set \(set)"),
        "collectorNumber": .string(number), "lang": .string(lang), "rarity": .string("rare")
    ]
    var prices: [String: JSONValue] = [:]
    if let eur { prices["eur"] = .number(eur) }
    if let eurFoil { prices["eurFoil"] = .number(eurFoil) }
    if !prices.isEmpty { json["prices"] = .object(prices) }
    return CardPrinting(json: json)
}

private let now = "2026-12-09T10:00:00.000Z"

// MARK: - CSV

@Test func csvQuotesNewlinesAndSemicolons() {
    let rows = parseCSV("\u{FEFF}a;b;c\r\n\"x;y\";\"he said \"\"hi\"\"\";\"two\nlines\"\r\n\r\n1;2;3")
    #expect(rows == [["a", "b", "c"], ["x;y", "he said \"hi\"", "two\nlines"], ["1", "2", "3"]])
}

@Test func csvExcelSeparatorLine() {
    let rows = parseCSV("\"sep=,\"\nName,Quantity\nBolt,2\n")
    #expect(rows == [["Name", "Quantity"], ["Bolt", "2"]])
}

@Test func importManaBox() throws {
    let text = """
    Binder Name,Binder Type,Name,Set code,Set name,Collector number,Foil,Rarity,Quantity,ManaBox ID,Scryfall ID,Purchase price,Misprint,Altered,Condition,Language,Purchase price currency
    Modré,binder,Jace's Defeat,DGM,Dragon's Maze,13,normal,common,3,1,5E4FC0F2-0BFD-4A7A-8E1C-0B9DB1C2F2E5,0.1,false,false,near_mint,Italian,EUR
    Modré,binder,"Delver of Secrets // Insectile Aberration",ISD,Innistrad,51,foil,common,1,2,,0.5,false,false,light_played,German,EUR
    """
    let parsed = try parseCollectionCSV(text)
    #expect(parsed.source == .manabox)
    #expect(parsed.rows.count == 2)
    let first = parsed.rows[0]
    #expect(first.quantity == 3)
    #expect(first.setCode == "dgm")
    #expect(first.scryfallId == "5e4fc0f2-0bfd-4a7a-8e1c-0b9db1c2f2e5")
    #expect(first.lang == "it")
    #expect(first.condition == .nm)
    #expect(first.binder == "Modré")
    #expect(first.identifier == .id("5e4fc0f2-0bfd-4a7a-8e1c-0b9db1c2f2e5"))
    let second = parsed.rows[1]
    #expect(second.finish == .foil)
    #expect(second.condition == .lp)
    #expect(second.lang == "de")
    #expect(second.identifier == .setNumber(set: "isd", number: "51"))
    #expect(parsed.totalCards == 4)
}

@Test func importMoxfield() throws {
    let text = """
    "Count","Tradelist Count","Name","Edition","Condition","Language","Foil","Tags","Last Modified","Collector Number","Alter","Proxy","Purchase Price"
    "4","0","Lightning Bolt","m10","Near Mint","English","","","2026-01-01","146","False","False",""
    "1","1","Sol Ring","cmr","Heavily Played","Italian","etched","Na výměnu, staré","2026-01-01","472","False","False",""
    "0","0","Nothing","m10","Near Mint","English","","","","1","False","False",""
    """
    let parsed = try parseCollectionCSV(text)
    #expect(parsed.source == .moxfield)
    #expect(parsed.rows.map(\.name) == ["Lightning Bolt", "Sol Ring"])
    #expect(parsed.rows[1].finish == .foil)
    #expect(parsed.rows[1].condition == .hp)
    #expect(parsed.rows[1].binder == "Na výměnu")
    #expect(parsed.skipped == [SkippedRow(line: 4, reason: "počet je 0")])
}

@Test func importDragonShieldAndDeckbox() throws {
    let dragon = """
    "sep=,"
    Folder Name,Quantity,Trade Quantity,Card Name,Set Code,Set Name,Card Number,Condition,Printing,Language,Price Bought,Date Bought
    Main,2,0,Counterspell,MH2,Modern Horizons 2,267,Excellent,Foil,French,0.5,2026-01-01
    """
    let parsedDragon = try parseCollectionCSV(dragon)
    #expect(parsedDragon.source == .dragonShield)
    #expect(parsedDragon.rows == [ImportRow(
        line: 2, quantity: 2, name: "Counterspell", setCode: "mh2", collectorNumber: "267", finish: .foil,
        lang: "fr", condition: .lp, binder: "Main"
    )])

    // Deckbox má v „Edition“ celé jméno edice: to se jako kód nepoužije.
    let deckbox = "Count,Tradelist Count,Name,Edition,Card Number,Condition,Language,Foil\n1,0,Opt,Ixalan,65,Near Mint,English,\n"
    let row = try #require(try parseCollectionCSV(deckbox).rows.first)
    #expect(row.setCode == nil)
    #expect(row.identifier == .name("Opt", set: nil))
}

@Test func importErrors() {
    #expect(throws: CSVImportError.empty) { try parseCollectionCSV("") }
    #expect(throws: CSVImportError.noNameColumn) { try parseCollectionCSV("a,b\n1,2") }
    let parsed = try? parseCollectionCSV("Name,Quantity\n,2\nBolt,abc\nOpt,1.0")
    #expect(parsed?.rows.map(\.name) == ["Opt"])
    #expect(parsed?.skipped.map(\.line) == [2, 3])
}

@Test func conditionAndLanguageNames() {
    #expect(CardCondition(parsing: "near_mint") == .nm)
    #expect(CardCondition(parsing: "Mint") == .nm)
    #expect(CardCondition(parsing: "Slightly Played") == .lp)
    #expect(CardCondition(parsing: "Played") == .mp)
    #expect(CardCondition(parsing: "Poor") == .hp)
    #expect(CardCondition(parsing: "DMG") == .dmg)
    #expect(CardCondition(parsing: "???") == nil)
    #expect(parseLanguage("Deutsch") == "de")
    #expect(parseLanguage("IT") == "it")
    #expect(parseLanguage("Chinese Simplified") == "zhs")
    #expect(parseLanguage("Klingon") == nil)
}

@Test func matchAndApplyImport() {
    let rows = [
        ImportRow(line: 2, quantity: 2, name: "Bolt", setCode: "m10", collectorNumber: "146", condition: .lp, binder: "Rudé"),
        ImportRow(line: 3, quantity: 1, name: "Delver of Secrets"),
        ImportRow(line: 4, quantity: 1, name: "Bolt", setCode: "m10", collectorNumber: "146"),
        ImportRow(line: 5, quantity: 1, name: "Neznámá"),
        ImportRow(line: 6, quantity: 1, name: "Opt", setCode: "xln", collectorNumber: "65", lang: "it")
    ]
    let found = [
        card("bolt", "Lightning Bolt", set: "m10", number: "146"),
        card("delver", "Delver of Secrets // Insectile Aberration", set: "isd", number: "51"),
        card("opt", "Opt", set: "xln", number: "65")
    ]
    let matches = matchImport(rows, found)
    #expect(matches.map { $0.card?.id } == ["bolt", "delver", "bolt", nil, "opt"])
    #expect(matches.map(needsLanguageLookup) == [false, false, false, false, true])

    let list = applyImport([], matches, now: now)
    #expect(list.map(\.key) == ["bolt:nonfoil", "delver:nonfoil", "opt:nonfoil"])
    #expect(list[0].quantity == 3)
    #expect(list[0].condition == .lp)
    #expect(list[0].binder == "Rudé")
    #expect(list[1].binder == nil)
}

@Test func exportRoundTrip() throws {
    var bolt = CardEntry(key: "bolt:foil", card: card("bolt", "Lightning, Bolt", set: "m10", number: "146", lang: "it"),
                         quantity: 2, finish: .foil, addedAt: now)
    bolt.condition = .mp
    bolt.binder = tradeBinder
    for format in CSVExportFormat.allCases {
        let text = exportCollectionCSV([bolt], format: format)
        let parsed = try parseCollectionCSV(text)
        #expect(parsed.source == (format == .manabox ? .other : .moxfield) || parsed.source == .manabox)
        let row = try #require(parsed.rows.first)
        #expect(row.name == "Lightning, Bolt")
        #expect(row.quantity == 2)
        #expect(row.finish == .foil)
        #expect(row.setCode == "m10")
        #expect(row.collectorNumber == "146")
        #expect(row.lang == "it")
        #expect(row.condition == .mp)
        #expect(row.binder == tradeBinder)
    }
}

// MARK: - Šanony

@Test func bindersAndConditionLiveInExtra() throws {
    var entry = CardEntry(key: "a:nonfoil", card: card("a", "A", eur: 2), quantity: 2, finish: .nonfoil, addedAt: now)
    entry.binder = "  Modré  "
    entry.condition = .lp
    #expect(entry.binder == "Modré")
    #expect(entry.json["binder"] == .string("Modré"))
    #expect(entry.json["condition"] == .string("LP"))
    let back = try #require(CardEntry(json: entry.json))
    #expect(back.binder == "Modré")
    #expect(back.condition == .lp)
    entry.binder = ""
    #expect(entry.json["binder"] == nil)

    let b = CardEntry(key: "b:nonfoil", card: card("b", "B", eur: 1), quantity: 1, finish: .nonfoil, addedAt: now)
    var list = setBinder([entry, b], ["a:nonfoil"], "Červené")
    list = setBinder(list, ["b:nonfoil"], "áčko")
    let summaries = binderSummaries(list, .eur)
    #expect(summaries.map(\.name) == ["áčko", "Červené"])
    #expect(summaries[1].value.total == 4)
    #expect(binderNames(list).contains(tradeBinder))
    list = renameBinder(list, from: "Červené", to: nil)
    #expect(binderSummaries(list, .eur).map(\.name) == ["áčko", nil])
    list = setCondition(list, "b:nonfoil", .dmg)
    #expect(list[1].condition == .dmg)
    #expect(entries(list, inBinder: nil).map(\.key) == ["a:nonfoil"])
}

// MARK: - Edice

@Test func setCompletion() {
    let sets = [
        parseSet(.object([
            "code": .string("NEO"), "name": .string("Kamigawa"), "card_count": .number(4),
            "released_at": .string("2022-02-18"), "set_type": .string("expansion")
        ]))!,
        CardSet(code: "m10", name: "Magic 2010", cardCount: 2, releasedAt: "2009-07-17")
    ]
    let collection = [
        CardEntry(key: "1", card: card("1", "A", set: "neo", number: "1"), quantity: 3, finish: .nonfoil, addedAt: nil),
        CardEntry(key: "2", card: card("2", "A", set: "neo", number: "1", lang: "it"), quantity: 1, finish: .foil, addedAt: nil),
        CardEntry(key: "3", card: card("3", "B", set: "neo", number: "2"), quantity: 1, finish: .nonfoil, addedAt: nil),
        CardEntry(key: "4", card: card("4", "C", set: "m10", number: "10"), quantity: 1, finish: .nonfoil, addedAt: nil),
        CardEntry(key: "5", card: card("5", "D", set: "zzz", number: "1"), quantity: 1, finish: .nonfoil, addedAt: nil)
    ]
    let progress = setProgress(collection, sets: sets)
    #expect(progress.map(\.cardSet.code) == ["neo", "m10", "zzz"])
    #expect(progress[0].owned == 2)
    #expect(progress[0].copies == 5)
    #expect(progress[0].fraction == 0.5)
    #expect(progress[2].cardSet.name == "Set zzz")

    let setCards = ["10", "2", "1", "10a", "★3", "2"].enumerated().map { card("s\($0.offset)", "X", set: "neo", number: $0.element) }
    #expect(missingFromSet(setCards, collection).map(\.collectorNumber) == ["10", "10a", "★3"])
}

// MARK: - Výměna

@Test func tradeBalanceAndCompletion() {
    let bolt = card("bolt", "Bolt", eur: 2, eurFoil: 5)
    let ring = card("ring", "Sol Ring", eur: 3)
    var library = Library(collection: [
        CardEntry(key: "bolt:foil", card: bolt, quantity: 2, finish: .foil, addedAt: now)
    ])
    var trade = Trade()
    trade = addToTrade(trade, .mine, TradeItem(card: bolt, finish: .foil, entryKey: "bolt:foil"), available: 2)
    trade = addToTrade(trade, .mine, TradeItem(card: bolt, finish: .foil, quantity: 5, entryKey: "bolt:foil"), available: 2)
    #expect(trade.mine.first?.quantity == 2)
    trade = addToTrade(trade, .theirs, TradeItem(card: ring, quantity: 2))
    var balance = tradeBalance(trade, .eur)
    #expect(balance.mine.total == 10)
    #expect(balance.theirs.total == 6)
    #expect(balance.difference == -4)
    #expect(balance.payer == .theirs)
    trade.cash = -4
    balance = tradeBalance(trade, .eur)
    #expect(balance.payer == nil)

    library = completeTrade(library, trade, now: now, binder: "Z výměny")
    #expect(library.collection.map(\.key) == ["ring:nonfoil"])
    #expect(library.collection[0].quantity == 2)
    #expect(library.collection[0].binder == "Z výměny")
}
