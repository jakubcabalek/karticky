import Foundation

// Dávka skenování: karty přikládané jedna po druhé. Každá karta má svůj cíl (balíček, sbírka,
// Chci), výchozí je cíl dávky. Skener karet zapisuje každou kartu do knihovny hned (`quick`),
// otevírání boosteru až na konci (`always`).
// Dávka se ukládá na disk, takže přežije zavření aplikace.

/// Kam naskenovaná karta půjde.
public enum ScanDestination: Codable, Hashable, Sendable {
    /// Nový balíček, který vznikne z dávky.
    case newDeck
    /// Existující balíček (id).
    case deck(String)
    case collection
    case wishlist

    public var isDeck: Bool {
        switch self {
        case .newDeck, .deck: true
        case .collection, .wishlist: false
        }
    }
}

/// Výchozí cíl dávky: `quick` každou kartu hned zapíše do knihovny (ScanQuick.swift), `always` až na
/// konci. `ask` (ptát se u každé karty) už skener nenabízí, zůstává kvůli dávkám ze starší verze.
public enum ScanTarget: Codable, Hashable, Sendable {
    case always(ScanDestination)
    case quick(ScanDestination)
    case ask

    public var destination: ScanDestination? {
        switch self {
        case .always(let destination), .quick(let destination): destination
        case .ask: nil
        }
    }

    public var isQuick: Bool {
        if case .quick = self { return true }
        return false
    }
}

public struct ScanItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var card: CardPrinting
    public var finish: Finish
    public var quantity: Int
    /// `nil` = čeká, až uživatel vybere (režim „Zeptat se“).
    public var destination: ScanDestination?
    /// Proč je karta nejistá („Zkontroluj N karet“); `nil` = jistá nebo už zkontrolovaná.
    public var checkReason: String?
    /// Stejná karta v jiných edicích a jazycích.
    public var alternatives: [CardPrinting]
    public var scannedAt: String
    /// Edice je jen odhad: karta sedí na víc tisků stejně. `nil` = ne (volitelné kvůli starším dávkám).
    public var editionGuessed: Bool?
    /// Karta z balíčku se zapsala i do sbírky (rychlý režim). `nil` = ne.
    public var alsoToCollection: Bool?

    public init(
        id: String, card: CardPrinting, finish: Finish = .nonfoil, quantity: Int = 1, destination: ScanDestination?,
        checkReason: String? = nil, alternatives: [CardPrinting] = [], scannedAt: String, editionGuessed: Bool? = nil,
        alsoToCollection: Bool? = nil
    ) {
        self.editionGuessed = editionGuessed
        self.alsoToCollection = alsoToCollection
        self.id = id
        self.card = card
        self.finish = finish
        self.quantity = quantity
        self.destination = destination
        self.checkReason = checkReason
        self.alternatives = alternatives
        self.scannedAt = scannedAt
    }
}

public struct ScanBatch: Codable, Hashable, Sendable {
    public var target: ScanTarget
    public var items: [ScanItem]
    public var startedAt: String
    /// „Skenuju foily“: karta, u které foil nejde poznat, se uloží jako foil. `nil` = vypnuto
    /// (volitelné, ať jdou načíst dávky uložené starší verzí).
    public var scanningFoils: Bool?
    /// Karty do balíčku zapisovat i do sbírky. `nil` = ne.
    public var alsoToCollection: Bool?
    /// Balíček, který založil rychlý sken; dokud skenování neskončí, patří k téhle dávce.
    public var newDeckId: String?

    public init(target: ScanTarget = .ask, items: [ScanItem] = [], startedAt: String) {
        self.target = target
        self.items = items
        self.startedAt = startedAt
        // Nový balíček je z karet, které máš doma, takže patří i do sbírky.
        alsoToCollection = target.destination == .newDeck ? true : nil
    }

    /// Přidá rozpoznanou kartu s cílem dávky.
    public mutating func add(_ result: ScanIdentification, id: String, now: String) -> ScanItem? {
        guard let card = result.printing else { return nil }
        let foil = result.foil ?? (scanningFoils == true)
        let item = ScanItem(
            id: id, card: card, finish: foil ? .foil : .nonfoil, destination: target.destination,
            checkReason: result.status == .found ? nil : (result.reason ?? "Nejistý sken"),
            alternatives: result.alternatives, scannedAt: now,
            editionGuessed: result.editionGuessed ? true : nil,
            alsoToCollection: target.isQuick && target.destination?.isDeck == true ? alsoToCollection : nil
        )
        items.append(item)
        return item
    }

    public mutating func update(_ id: String, _ change: (inout ScanItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    public mutating func remove(_ id: String) {
        items.removeAll { $0.id == id }
    }

    /// Vymění kartu za jinou edici, jazyk nebo úplně jinou kartu; tím je zkontrolovaná.
    public mutating func replace(_ id: String, with card: CardPrinting) {
        update(id) { item in
            let old = item.card
            // Tisky té špatně přečtené karty u jiné karty nemají co dělat.
            let same = old.oracleId == nil || card.oracleId == nil || old.oracleId == card.oracleId
            item.alternatives = same ? [old] + item.alternatives.filter { $0.id != card.id && $0.id != old.id } : []
            item.card = card
            item.checkReason = nil
            item.editionGuessed = nil
        }
    }

    public func items(for destination: ScanDestination) -> [ScanItem] {
        items.filter { $0.destination == destination }
    }

    public var cardCount: Int { items.reduce(0) { $0 + $1.quantity } }
    public var waiting: [ScanItem] { items.filter { $0.destination == nil } }
    public var toCheck: [ScanItem] { items.filter { $0.checkReason != nil } }

    /// Hodnota dávky (bez karet, které nemají cenu).
    public func value(_ currency: PriceCurrency) -> Double {
        items.reduce(0) { sum, item in
            sum + (entryPrice(CardEntry(key: item.id, card: item.card, quantity: item.quantity, finish: item.finish, addedAt: nil), currency) ?? 0) * Double(item.quantity)
        }
    }

    /// Kolik karet je v kterém jazyce, nejčastější první.
    public var languages: [(lang: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in items { counts[item.card.lang, default: 0] += item.quantity }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// Obvyklé jazyky dávky (pro karty, u kterých jazyk nejde poznat), nejčastější první.
    public var preferredLanguages: [String] { languages.map(\.lang) }
}

/// Navržený velitel: jediná legendární bytost, jejíž barvy pokryjí barvy celého balíčku.
public func suggestedCommander(_ items: [ScanItem]) -> ScanItem? {
    let identity = Set(items.flatMap(\.card.colorIdentity))
    let candidates = items.filter { item in
        let type = item.card.typeLine
        let legendaryCreature = type.contains("Legendary") && type.contains("Creature")
        return legendaryCreature && identity.isSubset(of: Set(item.card.colorIdentity))
    }
    let distinct = Dictionary(grouping: candidates, by: { $0.card.oracleId ?? $0.card.name })
    return distinct.count == 1 ? candidates.first : nil
}

/// Zapíše dávku do knihovny: nový balíček (s velitelem), karty do existujících balíčků,
/// sbírky a Chci. `alsoToCollection`: karty z balíčků přidá i do sbírky. Karty bez cíle
/// (nevybrané) se nezapíšou.
public func applyScanBatch(
    _ library: Library, _ batch: ScanBatch, newDeckId: String, deckName: String, commanderItemId: String?,
    alsoToCollection: Bool, now: String
) -> Library {
    var result = library
    let newDeckItems = batch.items(for: .newDeck)
    if !newDeckItems.isEmpty {
        let format: DeckFormat = commanderItemId == nil ? .casual : .commander
        result = createDeck(result, deckName, id: newDeckId, now: now, format: format)
        result = updateDeck(result, newDeckId, now: now) { deck in
            // Naskenovaný balíček máš doma (na rozdíl od online návrhu).
            deck.kind = .physical
            for item in newDeckItems {
                if item.id == commanderItemId {
                    deck.commander = addCard(deck.commander, item.card, quantity: item.quantity, finish: item.finish, now: now)
                } else {
                    deck.main = addCard(deck.main, item.card, quantity: item.quantity, finish: item.finish, now: now)
                }
            }
        }
    }
    for item in batch.items {
        switch item.destination {
        case .deck(let deckId)?:
            result = updateDeck(result, deckId, now: now) { deck in
                deck.main = addCard(deck.main, item.card, quantity: item.quantity, finish: item.finish, now: now)
            }
        case .collection?:
            result.collection = addCard(result.collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
        case .wishlist?:
            result.wishlist = addCard(result.wishlist, item.card, quantity: item.quantity, finish: item.finish, now: now)
        case .newDeck?, nil:
            break
        }
        if alsoToCollection, case .newDeck? = item.destination {
            result.collection = addCard(result.collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
        } else if alsoToCollection, case .deck? = item.destination {
            result.collection = addCard(result.collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
        }
    }
    return result
}
