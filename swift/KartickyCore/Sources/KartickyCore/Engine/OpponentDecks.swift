import Foundation

// Soupeři v simulaci (decklisty a texty karet z MTGJSON): oficiální Commander precony v `Resources/OpponentDecks.json`
// a turnajové balíčky na 60 karet (Challenger Decky, Modern Event Deck) v `Resources/DuelDecks.json`.
// Soubory píše `scripts/opponent-decks.mjs`.

/// Jeden hotový balíček jako soupeř.
public struct OpponentDeck: Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    /// Kód edice („OTC“).
    public var set: String
    /// Datum vydání `RRRR-MM-DD`.
    public var released: String
    public var deck: Deck

    public var commanderNames: [String] { deck.commander.map(\.card.name) }
}

public enum OpponentDecks {
    /// Všechny přibalené precony od nejstaršího. Čte se jednou, pak z paměti.
    public static let all: [OpponentDeck] = load("OpponentDecks")

    /// Turnajové balíčky na 60 karet (formát je v `deck.format`: standard, pioneer, modern), od nejstaršího.
    public static let duel: [OpponentDeck] = load("DuelDecks")

    /// Karty pro vylepšené balíčky, které v žádném preconu nejsou (Game Changery a pár staplů), ve stejném tvaru.
    static let upgradeCards: [CardPrinting] = {
        guard let url = Bundle.module.url(forResource: "UpgradeCards", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return printings(file.cards)
    }()

    /// Odkud data jsou (ukazuje se u výsledků simulace).
    public static let source = "MTGJSON"

    private struct File: Decodable {
        struct Card: Decodable {
            var n: String
            var t: String
            var m: String?
            var o: String?
            var p: String?
            var h: String?
            var l: String?
            var k: [String]?
            var i: String?
            var v: Double?
            /// Druh karty z MTGJSON (transform, modal_dfc, adventure, split …), u obyčejné chybí.
            var y: String?
            /// Druhá strana vícestranné karty.
            var b: Face?
        }

        struct Face: Decodable {
            var n: String
            var t: String
            var m: String?
            var o: String?
            var p: String?
            var h: String?
            var l: String?
        }

        struct Deck: Decodable {
            var id: String
            var name: String
            var set: String
            var released: String
            var commander: [Int]
            var main: [[Int]]
            var format: String?
        }

        var cards: [Card]
        var decks: [Deck] = []
    }

    private static func load(_ resource: String) -> [OpponentDeck] {
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return decks(from: file)
    }

    /// Z dat ve tvaru souboru (pro testy s menším vzorkem).
    static func parse(_ data: Data) -> [OpponentDeck] {
        (try? JSONDecoder().decode(File.self, from: data)).map(decks) ?? []
    }

    private static func printings(_ records: [File.Card]) -> [CardPrinting] {
        records.map { card -> CardPrinting in
            var json: [String: JSONValue] = [
                "id": .string("precon:" + card.n), "name": .string(card.n), "typeLine": .string(card.t),
                "manaCost": .string(card.m ?? ""), "lang": .string("en"),
                "colorIdentity": .array((card.i ?? "").map { .string(String($0)) }),
                "keywords": .array((card.k ?? []).map(JSONValue.string)),
            ]
            if let text = card.o { json["oracleText"] = .string(text) }
            if let power = card.p { json["power"] = .string(power) }
            if let toughness = card.h { json["toughness"] = .string(toughness) }
            if let loyalty = card.l { json["loyalty"] = .string(loyalty) }
            if let value = card.v { json["cmc"] = .number(value) }
            if let layout = card.y { json["layout"] = .string(layout) }
            if let back = card.b {
                // Stejný tvar jako u Scryfallu: texty stran spojené „//“, druhá strana navíc v `back`.
                json["typeLine"] = .string(card.t + " // " + back.t)
                json["oracleText"] = .string((card.o ?? "") + "\n//\n" + (back.o ?? ""))
                var face: [String: JSONValue] = ["name": .string(back.n), "typeLine": .string(back.t), "manaCost": .string(back.m ?? "")]
                if let power = back.p { face["power"] = .string(power) }
                if let toughness = back.h { face["toughness"] = .string(toughness) }
                if let loyalty = back.l { face["loyalty"] = .string(loyalty) }
                json["back"] = .object(face)
            }
            return CardPrinting(json: json)
        }
    }

    private static func decks(from file: File) -> [OpponentDeck] {
        let cards = printings(file.cards)
        func entry(_ index: Int, _ quantity: Int) -> CardEntry? {
            guard cards.indices.contains(index), quantity > 0 else { return nil }
            return CardEntry(key: entryKey(cards[index].id, .nonfoil), card: cards[index], quantity: quantity, finish: .nonfoil, addedAt: nil)
        }
        return file.decks.map { deck in
            OpponentDeck(
                id: deck.id, name: deck.name, set: deck.set, released: deck.released,
                deck: Deck(
                    id: "precon:" + deck.id, name: deck.name, format: deck.format ?? "commander",
                    commander: deck.commander.compactMap { entry($0, 1) },
                    main: deck.main.compactMap { $0.count == 2 ? entry($0[0], $0[1]) : nil },
                    createdAt: deck.released, updatedAt: deck.released
                )
            )
        }
    }
}
