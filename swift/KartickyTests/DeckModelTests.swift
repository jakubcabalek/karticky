import Foundation
import KartickyCore
import KartickyUI
import Testing
@testable import Karticky

/// Balíčky v AppModelu: založení, velitel, přesuny, co chybí → Chci, zkušební ruka.
@MainActor
struct DeckModelTests {
    private func card(_ id: String, type: String = "Instant", oracle: String = "", cmc: Double = 1) -> CardPrinting {
        CardPrinting(json: [
            "id": .string(id), "oracleId": .string("o-\(id)"), "name": .string(id.capitalized), "typeLine": .string(type),
            "oracleText": .string(oracle), "cmc": .number(cmc), "colorIdentity": .array([]), "colors": .array([]),
            "prices": .object(["eur": .number(2)])
        ])
    }

    private func model() -> AppModel {
        AppModel(store: MemoryLibraryStore(), library: Library(), clock: { Date(timeIntervalSince1970: 1_794_916_800) })
    }

    /// Změna edice karty v balíčku: počet zůstane, do sbírky se nic nepřidá (ani u fyzického balíčku).
    @Test func changeDeckPrinting() throws {
        let model = model()
        let id = model.createDeck(named: "Doma", kind: .physical)
        model.addToDeck(card("bolt"), deckId: id, quantity: 3)
        let collectionBefore = model.library.collection
        let marvel = CardPrinting(json: card("bolt").json.merging(["id": .string("bolt-marvel"), "set": .string("spm")]) { $1 })
        model.changeDeckPrinting("bolt:nonfoil", in: .main, of: id, to: marvel, finish: .foil)
        let entry = try #require(model.deck(id)?.main.first)
        #expect(model.deck(id)?.main.count == 1)
        #expect(entry.card.id == "bolt-marvel")
        #expect(entry.finish == .foil)
        #expect(entry.quantity == 3)
        #expect(entry.key == entryKey("bolt-marvel", .foil))
        #expect(model.library.collection == collectionBefore)
    }

    @Test func createAddAndCommander() throws {
        let model = model()
        let id = model.createDeck(named: "  Atraxa  ")
        let deck = try #require(model.deck(id))
        #expect(deck.name == "Atraxa")
        #expect(deck.deckFormat == .commander)

        let atraxa = card("atraxa", type: "Legendary Creature — Angel", cmc: 4)
        model.addToDeck(atraxa, deckId: id)
        model.addToDeck(card("bolt"), deckId: id)
        model.moveDeckEntry("atraxa:nonfoil", from: .main, to: .commander, of: id)
        #expect(model.deck(id)?.commander.map(\.card.id) == ["atraxa"])
        #expect(model.deck(id)?.main.map(\.card.id) == ["bolt"])

        // Nový velitel bez partnera nahradí starého.
        model.addToDeck(card("kenrith", type: "Legendary Creature — Human"), deckId: id, board: .commander)
        #expect(model.deck(id)?.commander.map(\.card.id) == ["kenrith"])
        // S partnerem jsou dva.
        model.addToDeck(card("thrasios", type: "Legendary Creature — Merfolk", oracle: "Partner"), deckId: id, board: .commander)
        #expect(model.deck(id)?.commander.count == 2)
    }

    @Test func moveAndQuantity() throws {
        let model = model()
        let id = model.createDeck(named: "Burn", format: .modern)
        model.addToDeck(card("bolt"), deckId: id, quantity: 4)
        model.moveDeckEntry("bolt:nonfoil", from: .main, to: .sideboard, of: id)
        #expect(model.deck(id)?.main.isEmpty == true)
        #expect(model.deck(id)?.sideboard.first?.quantity == 4)
        model.setDeckQuantity("bolt:nonfoil", in: .sideboard, of: id, to: 0)
        #expect(model.deck(id)?.sideboard.isEmpty == true)
    }

    @Test func missingGoesToWishlist() {
        let model = model()
        let id = model.createDeck(named: "D")
        model.addToDeck(card("bolt"), deckId: id, quantity: 2)
        model.add(card("bolt"), to: .collection)
        #expect(model.missingCards(id).map(\.missing) == [1])
        model.wishMissing(id)
        model.wishMissing(id)
        #expect(model.library.wishlist.map(\.quantity) == [1])
    }

    @Test func physicalAndOnline() throws {
        let model = model()
        let id = model.createDeck(named: "D")
        #expect(model.deck(id)?.kind == .online)
        model.addToDeck(card("bolt"), deckId: id, quantity: 2)
        model.setDeckKind(id, to: .physical, addMissingToCollection: true)
        #expect(model.deck(id)?.kind == .physical)
        #expect(model.library.collection.map(\.quantity) == [2])
        // Pole přežije uložení a načtení.
        let reloaded = normalizeLibrary(model.library.json)
        #expect(reloaded.decks.first?.kind == .physical)
        let scanned = model.createDeck(named: "Sken", format: .commander, kind: .physical, boards: [:])
        #expect(model.deck(scanned)?.kind == .physical)
    }

    @Test func physicalDeckCardsGoToCollection() throws {
        let model = model()
        let online = model.createDeck(named: "Návrh")
        model.addToDeck(card("bolt"), deckId: online, quantity: 2)
        #expect(model.library.collection.isEmpty)

        let home = model.createDeck(named: "Doma", format: .modern, kind: .physical)
        model.add(card("bolt"), to: .collection)
        model.addToDeck(card("bolt"), deckId: home, quantity: 2)
        model.addToDeck(card("ring", type: "Artifact"), deckId: home)
        // Bolt: 1 už ve sbírce byl, přidá se jen chybějící kus; Ring nový.
        #expect(model.library.collection.map(\.quantity) == [2, 1])
        model.addToDeck(card("ring", type: "Artifact"), deckId: home)
        #expect(model.library.collection.first { $0.card.id == "ring" }?.quantity == 2)
        // Odebrání z balíčku sbírku nemění.
        model.setDeckQuantity("ring:nonfoil", in: .main, of: home, to: 0)
        #expect(model.library.collection.first { $0.card.id == "ring" }?.quantity == 2)
    }

    @Test func deleteIsRecorded() {
        let model = model()
        let id = model.createDeck(named: "D")
        model.deleteDeck(id)
        #expect(model.library.decks.isEmpty)
        #expect(model.library.deleted?["d:\(id)"] != nil)
    }

    @Test func summaryOfSampleDeck() throws {
        let library = Library.sample
        let deck = try #require(library.decks.first)
        let summary = DeckSummary(deck: deck, collection: library.collection)
        #expect(summary.targetCount == 100)
        #expect(summary.cardCount == 44)
        #expect(Set(summary.colors) == [.white, .blue, .black, .green])
        #expect(summary.missing > 0)
    }

    @Test func sampleHandLondonMulligan() {
        var generator = SeededGenerator(seed: 7)
        var hand = SampleHand(Library.sample.decks[0])
        hand.newHand(using: &generator)
        #expect(hand.hand.count == 7)
        #expect(hand.library.count == 43 - 7)
        hand.mulligan(using: &generator)
        // V Commanderu je první mulligan zdarma.
        #expect(hand.stillToBottom == 0)
        hand.mulligan(using: &generator)
        #expect(hand.stillToBottom == 1)
        hand.putOnBottom(hand.hand[0].id)
        #expect(hand.hand.count == 6)
        #expect(hand.stillToBottom == 0)
        hand.draw()
        #expect(hand.hand.count == 7)
    }

    @Test func sampleHandTurnsFollowDrawRules() throws {
        var generator = SeededGenerator(seed: 3)
        // Modern (hra dvou hráčů): kdo začíná, v prvním tahu nelíže.
        let izzet = try #require(Library.sample.decks.first { $0.deckFormat == .modern })
        var play = SampleHand(izzet)
        play.newHand(using: &generator)
        let drew1 = play.nextTurn()
        #expect(!drew1)
        #expect(play.turn == 1 && play.hand.count == 7)
        let drew2 = play.nextTurn()
        #expect(drew2)
        #expect(play.turn == 2 && play.hand.count == 8)
        var draw = SampleHand(izzet)
        draw.onThePlay = false
        draw.newHand(using: &generator)
        let drew3 = draw.nextTurn()
        #expect(drew3)
        #expect(draw.hand.count == 8)
        // Commander: líže i začínající hráč; tah nezačne, dokud nejsou karty pod balíčkem.
        var atraxa = SampleHand(Library.sample.decks[0])
        atraxa.newHand(using: &generator)
        atraxa.mulligan(using: &generator)
        atraxa.mulligan(using: &generator)
        let drew4 = atraxa.nextTurn()
        #expect(!drew4)
        #expect(atraxa.turn == 0)
        atraxa.putOnBottom(atraxa.hand[0].id)
        let drew5 = atraxa.nextTurn()
        #expect(drew5)
        #expect(atraxa.turn == 1 && atraxa.hand.count == 7)
        // Nová ruka začíná znovu od úvodní ruky.
        atraxa.newHand(using: &generator)
        #expect(atraxa.turn == 0 && atraxa.mulligans == 0)
    }
}

/// Opakovatelné míchání pro testy (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
