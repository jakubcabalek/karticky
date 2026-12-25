import Foundation

// Rychlé skenování bez zastavení (`ScanTarget.quick`): každá rozpoznaná karta se hned zapíše
// do knihovny, uživatel jen vidí potvrzení a přikládá další. „Vrátit“, foil nebo jiná edice
// zápis vezmou zpět a zapíšou znovu. Nový balíček vznikne s první kartou; na konci dostane
// navrženého velitele (jediná legendární bytost v barvách balíčku).

/// Výchozí jméno balíčku vzniklého rychlým skenem; na konci se přejmenuje podle velitele.
public let quickScanDeckName = "Naskenovaný balíček"

/// Zapíše jednu kartu do jejího cíle (sbírka, Chci, existující balíček a s ním případně i sbírka). Nový balíček musí
/// mít karta už převedený na `.deck(id)` (`createQuickScanDeck`); karta bez cíle nic nezmění.
public func applyScanItem(_ library: Library, _ item: ScanItem, now: String) -> Library {
    var result = library
    switch item.destination {
    case .collection?:
        result.collection = addCard(result.collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
    case .wishlist?:
        result.wishlist = addCard(result.wishlist, item.card, quantity: item.quantity, finish: item.finish, now: now)
    case .deck(let deckId)?:
        result = updateDeck(result, deckId, now: now) { deck in
            deck.main = addCard(deck.main, item.card, quantity: item.quantity, finish: item.finish, now: now)
        }
        if item.alsoToCollection == true {
            result.collection = addCard(result.collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
        }
    case .newDeck?, nil:
        break
    }
    return result
}

/// Vezme zápis karty zpět: ubere její kusy z cíle (v balíčku z hlavní části, jinak z velitele).
public func unapplyScanItem(_ library: Library, _ item: ScanItem, now: String) -> Library {
    let key = entryKey(item.card.id, item.finish)
    func without(_ list: [CardEntry]) -> [CardEntry] {
        guard let entry = list.first(where: { $0.key == key }) else { return list }
        return setQuantity(list, key, entry.quantity - item.quantity)
    }
    var result = library
    switch item.destination {
    case .collection?:
        result.collection = without(result.collection)
    case .wishlist?:
        result.wishlist = without(result.wishlist)
    case .deck(let deckId)?:
        result = updateDeck(result, deckId, now: now) { deck in
            if deck.main.contains(where: { $0.key == key }) {
                deck.main = without(deck.main)
            } else {
                deck.commander = without(deck.commander)
            }
        }
        if item.alsoToCollection == true { result.collection = without(result.collection) }
    case .newDeck?, nil:
        break
    }
    return result
}

/// Založí prázdný fyzický balíček pro rychlý sken („Mám doma“).
public func createQuickScanDeck(_ library: Library, id: String, now: String) -> Library {
    let result = createDeck(library, quickScanDeckName, id: id, now: now, format: .casual)
    return updateDeck(result, id, now: now) { $0.kind = .physical }
}

/// Konec rychlého skenu do nového balíčku: navržený velitel jde do zóny velitele, formát je
/// Commander a balíček s výchozím jménem dostane jméno velitele. Bez jasného velitele nic.
public func finishQuickScanDeck(_ library: Library, deckId: String, items: [ScanItem], now: String) -> Library {
    guard let deck = library.decks.first(where: { $0.id == deckId }), deck.commander.isEmpty,
          let commander = suggestedCommander(items.filter { $0.destination == .deck(deckId) })
    else { return library }
    let key = entryKey(commander.card.id, commander.finish)
    return updateDeck(library, deckId, now: now) { deck in
        guard let entry = deck.main.first(where: { $0.key == key }) else { return }
        deck.main = setQuantity(deck.main, key, entry.quantity - 1)
        deck.commander = addCard(deck.commander, commander.card, quantity: 1, finish: commander.finish, now: now)
        deck.format = DeckFormat.commander.rawValue
        if deck.name == quickScanDeckName { deck.name = commander.card.printedName ?? commander.card.name }
    }
}
