import Foundation
import KartickyCore

/// Akce nad balíčky (fáze 5). Každá jde přes `change`, takže se uloží a zapíše smazané.
extension AppModel {
    func deck(_ id: String) -> Deck? {
        library.decks.first { $0.id == id }
    }

    /// Založí balíček a vrátí jeho id.
    @discardableResult
    func createDeck(named name: String, format: DeckFormat = .commander, kind: DeckKind = .online) -> String {
        let id = Self.newDeckId()
        let now = now
        change { library in
            library = KartickyCore.createDeck(library, name, id: id, now: now, format: format)
            library = KartickyCore.updateDeck(library, id, now: now) { $0.kind = kind }
        }
        return id
    }

    /// Založí balíček rovnou s kartami (import seznamu, skenování).
    @discardableResult
    func createDeck(named name: String, format: DeckFormat, kind: DeckKind = .online, boards: [DeckBoard: [CardEntry]]) -> String {
        let id = createDeck(named: name, format: format, kind: kind)
        updateDeck(id) { deck in
            for (board, entries) in boards { deck[board] = entries }
        }
        return id
    }

    /// Úprava balíčku. Fyzický balíček („Mám doma“) máš doma, takže co do něj přibude a ve sbírce
    /// chybí, se do sbírky rovnou zapíše (ve stejné změně). Odebrání ze sbírky nic nemaže.
    func updateDeck(_ id: String, _ update: (inout Deck) -> Void) {
        let now = now
        change { library in
            library = KartickyCore.updateDeck(library, id, now: now, update)
            if library.decks.first(where: { $0.id == id })?.kind == .physical {
                library = KartickyCore.addDeckToCollection(library, id, now: now)
            }
        }
    }

    /// Zapíše do sbírky, co z fyzického balíčku ve sbírce chybí (starší balíčky, naskenované bez sbírky).
    func addDeckToCollection(_ id: String) {
        let now = now
        change { $0 = KartickyCore.addDeckToCollection($0, id, now: now) }
    }

    func renameDeck(_ id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updateDeck(id) { $0.name = trimmed }
    }

    func setDeckFormat(_ id: String, to format: DeckFormat) {
        updateDeck(id) { $0.format = format.rawValue }
    }

    /// Přepne fyzický balíček / online návrh. „Postavil jsem ho“ (návrh → fyzický) může zároveň
    /// dát do sbírky, co v ní chybělo: karty teď máš doma.
    func setDeckKind(_ id: String, to kind: DeckKind, addMissingToCollection: Bool = false) {
        let now = now
        change { library in
            if addMissingToCollection, kind == .physical {
                library = KartickyCore.addDeckToCollection(library, id, now: now)
            }
            library = KartickyCore.updateDeck(library, id, now: now) { $0.kind = kind }
        }
    }

    /// Kopie balíčku jako online návrh; vrátí id kopie.
    @discardableResult
    func duplicateDeck(_ id: String) -> String {
        let copy = Self.newDeckId()
        let now = now
        change { $0 = KartickyCore.duplicateDeck($0, id, id: copy, now: now) }
        return copy
    }

    func deleteDeck(_ id: String) {
        change { $0 = KartickyCore.deleteDeck($0, id) }
    }

    /// Přidá kartu do části balíčku. Velitel nahradí dosavadního (kromě dvojice partnerů:
    /// druhý velitel se přidá, když už je jeden a karta umí „Partner“ nebo „Background“).
    func addToDeck(_ card: CardPrinting, deckId: String, board: DeckBoard = .main, finish: Finish = .nonfoil, quantity: Int = 1) {
        let now = now
        updateDeck(deckId) { deck in
            if board == .commander {
                let pairs = deck.commander.count == 1 && (Self.canPair(card) || deck.commander.contains { Self.canPair($0.card) })
                if !pairs { deck.commander = [] }
                deck.commander = addCard(deck.commander, card, quantity: 1, finish: finish, now: now)
                // Velitel už není v hlavním balíčku.
                deck.main = deck.main.filter { $0.card.id != card.id }
            } else {
                deck[board] = addCard(deck[board], card, quantity: quantity, finish: finish, now: now)
            }
        }
    }

    func setDeckQuantity(_ key: String, in board: DeckBoard, of deckId: String, to quantity: Int) {
        updateDeck(deckId) { $0[board] = KartickyCore.setQuantity($0[board], key, quantity) }
    }

    /// Jiný tisk nebo provedení karty v balíčku (počet zůstane). Sbírky se netýká:
    /// i u fyzického balíčku jde jen o to, který tisk v něm opravdu je.
    func changeDeckPrinting(_ key: String, in board: DeckBoard, of deckId: String, to card: CardPrinting, finish: Finish) {
        let now = now
        change { library in
            library = KartickyCore.updateDeck(library, deckId, now: now) {
                $0[board] = changeEntryPrinting($0[board], key: key, to: card, finish: finish)
            }
        }
    }

    /// Přesune řádek do jiné části (např. z balíčku do sideboardu, nebo kartu udělá velitelem).
    func moveDeckEntry(_ key: String, from source: DeckBoard, to target: DeckBoard, of deckId: String) {
        guard source != target, let entry = deck(deckId)?[source].first(where: { $0.key == key }) else { return }
        if target == .commander {
            updateDeck(deckId) { $0[source] = KartickyCore.setQuantity($0[source], key, entry.quantity - 1) }
            addToDeck(entry.card, deckId: deckId, board: .commander, finish: entry.finish)
            return
        }
        let now = now
        updateDeck(deckId) { deck in
            deck[source] = deck[source].filter { $0.key != key }
            deck[target] = addCard(deck[target], entry.card, quantity: entry.quantity, finish: entry.finish, now: now)
        }
    }

    /// Co balíčku chybí ve sbírce.
    func missingCards(_ deckId: String) -> [MissingCard] {
        guard let deck = deck(deckId) else { return [] }
        return missingForDeck(deck, library.collection)
    }

    /// Dá chybějící karty do Chci (bez zdvojení toho, co tam už je).
    func wishMissing(_ deckId: String) {
        let now = now
        change { $0 = wishMissingCards($0, deckId, now: now) }
    }

    /// Karta smí být druhým velitelem (Partner, Friends forever, Choose a Background, Background).
    nonisolated static func canPair(_ card: CardPrinting) -> Bool {
        let text = card.oracleText ?? ""
        return card.keywords.contains { ["Partner", "Friends forever", "Choose a background", "Doctor's companion"].contains($0) }
            || text.localizedCaseInsensitiveContains("Partner")
            || text.localizedCaseInsensitiveContains("Choose a Background")
            || card.typeLine.contains("Background")
    }

    nonisolated static func newDeckId() -> String {
        "deck-" + UUID().uuidString.lowercased().prefix(8)
    }
}
