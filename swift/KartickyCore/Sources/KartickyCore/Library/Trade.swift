import Foundation

// Výměna (jako trade tool v ManaBoxu): dvě strany, hodnota každé podle cen ze Scryfallu,
// rozdíl a kolik doplatit. Po potvrzení moje karty odejdou ze sbírky a ty druhé přibudou.

public enum TradeSide: String, Sendable, CaseIterable, Identifiable {
    /// Co dávám (karty ze sbírky).
    case mine
    /// Co dostávám.
    case theirs

    public var id: String { rawValue }
}

/// Jedna karta ve výměně.
public struct TradeItem: Hashable, Sendable, Identifiable {
    public var card: CardPrinting
    public var finish: Finish
    public var quantity: Int
    /// Řádek sbírky, ze kterého karta odchází (jen moje strana).
    public var entryKey: String?

    public var id: String { entryKey ?? KartickyCore.entryKey(card.id, finish) }

    public init(card: CardPrinting, finish: Finish = .nonfoil, quantity: Int = 1, entryKey: String? = nil) {
        self.card = card
        self.finish = finish
        self.quantity = max(1, quantity)
        self.entryKey = entryKey
    }

    func asEntry() -> CardEntry {
        CardEntry(key: id, card: card, quantity: quantity, finish: finish, addedAt: nil)
    }
}

/// Rozpracovaná výměna. Doplatek je v měně cen (EUR/USD) a jde na stranu, která ho platí.
public struct Trade: Hashable, Sendable {
    public var mine: [TradeItem]
    public var theirs: [TradeItem]
    /// Hotovost, kterou přidávám já (kladná) nebo druhá strana (záporná).
    public var cash: Double

    public init(mine: [TradeItem] = [], theirs: [TradeItem] = [], cash: Double = 0) {
        self.mine = mine
        self.theirs = theirs
        self.cash = cash
    }

    public subscript(side: TradeSide) -> [TradeItem] {
        get { side == .mine ? mine : theirs }
        set { if side == .mine { mine = newValue } else { theirs = newValue } }
    }
}

public struct TradeBalance: Hashable, Sendable {
    public var mine: ListValue
    public var theirs: ListValue
    /// Co dostávám minus co dávám, včetně doplatku: kladné = výměna je pro mě výhodná.
    public var difference: Double

    /// Kdo má doplatit, aby to bylo fér (`nil` = vyrovnané do 0,50).
    public var payer: TradeSide? {
        if abs(difference) < 0.5 { return nil }
        return difference > 0 ? .mine : .theirs
    }
}

public func tradeBalance(_ trade: Trade, _ currency: PriceCurrency) -> TradeBalance {
    let mine = listValue(trade.mine.map { $0.asEntry() }, currency)
    let theirs = listValue(trade.theirs.map { $0.asEntry() }, currency)
    return TradeBalance(mine: mine, theirs: theirs, difference: roundCents(theirs.total - mine.total - trade.cash))
}

/// Přidá kartu na stranu; stejná karta a provedení jen zvýší počet. Moje strana nejde nad počet ve sbírce.
public func addToTrade(_ trade: Trade, _ side: TradeSide, _ item: TradeItem, available: Int? = nil) -> Trade {
    var result = trade
    var items = trade[side]
    if let index = items.firstIndex(where: { $0.id == item.id }) {
        let wanted = items[index].quantity + item.quantity
        items[index].quantity = available.map { min(wanted, $0) } ?? wanted
    } else {
        var added = item
        if let available { added.quantity = min(added.quantity, max(1, available)) }
        items.append(added)
    }
    result[side] = items
    return result
}

/// Uloží výměnu do sbírky: moje karty se odečtou z řádků, odkud jsou, karty druhé strany se přidají.
/// Nové karty se volitelně dají do šanonu (např. „Z výměny“).
public func completeTrade(_ library: Library, _ trade: Trade, now: String, binder: String? = nil) -> Library {
    var collection = library.collection
    for item in trade.mine {
        let key = item.entryKey ?? entryKey(item.card.id, item.finish)
        guard let entry = collection.first(where: { $0.key == key }) else { continue }
        collection = setQuantity(collection, key, entry.quantity - item.quantity)
    }
    for item in trade.theirs {
        let key = entryKey(item.card.id, item.finish)
        let existed = collection.contains { $0.key == key }
        collection = addCard(collection, item.card, quantity: item.quantity, finish: item.finish, now: now)
        if !existed, let binder { collection = setBinder(collection, [key], binder) }
    }
    var result = library
    result.collection = collection
    return result
}
