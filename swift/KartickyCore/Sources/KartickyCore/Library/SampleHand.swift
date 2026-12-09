import Foundation

/// Zkušební ruka: zamíchaný balíček (bez velitele, ten je v zóně velitele), lízne se 7 karet,
/// mulligan zamíchá znovu, další karty se dobírají jako v tazích. Pravidlo London mulligan:
/// po N mulliganech se N karet z ruky vrací pod balíček (v Commanderu je první mulligan zdarma).
public struct SampleHand: Sendable {
    public struct Card: Identifiable, Hashable, Sendable {
        /// Pořadí v balíčku, jedinečné i u více kusů stejné karty.
        public let id: Int
        public let entry: CardEntry
    }

    public private(set) var library: [Card]
    public private(set) var hand: [Card] = []
    public private(set) var mulligans = 0
    /// Kolik karet už šlo po mulliganu pod balíček.
    public private(set) var returned = 0
    /// Tah hry: 0 = úvodní ruka (ještě se rozhoduješ o mulliganu), pak 1, 2, …
    public private(set) var turn = 0
    /// Začínáš ty (ve hře dvou hráčů pak v prvním tahu nelížeš).
    public var onThePlay = true
    /// V Commanderu (hra více hráčů) líže v prvním tahu každý.
    public let drawsOnFirstTurn: Bool
    private let deck: [Card]
    private let freeMulligan: Bool

    public init(_ deck: Deck) {
        var cards: [Card] = []
        for entry in deck.main {
            for _ in 0..<entry.quantity { cards.append(Card(id: cards.count, entry: entry)) }
        }
        self.deck = cards
        library = cards
        freeMulligan = deck.deckFormat == .commander
        drawsOnFirstTurn = KartickyCore.drawsOnFirstTurn(deck.deckFormat)
    }

    /// Kolik karet z ruky má jít pod balíček (London mulligan).
    public var toBottom: Int { max(0, mulligans - (freeMulligan ? 1 : 0)) }

    /// Nová hra: zamíchat a líznout 7.
    public mutating func newHand<G: RandomNumberGenerator>(using generator: inout G) {
        mulligans = 0
        deal(using: &generator)
    }

    public mutating func mulligan<G: RandomNumberGenerator>(using generator: inout G) {
        mulligans += 1
        deal(using: &generator)
    }

    /// Další tah: ponechá ruku a lízne kartu, kromě prvního tahu začínajícího hráče ve hře dvou hráčů.
    /// Dokud zbývá dát karty pod balíček, tah nezačne. Vrátí, jestli se lízalo.
    @discardableResult
    public mutating func nextTurn() -> Bool {
        guard stillToBottom == 0 else { return false }
        turn += 1
        if turn == 1 && onThePlay && !drawsOnFirstTurn { return false }
        guard !library.isEmpty else { return false }
        draw()
        return true
    }

    /// Lízne kartu navíc (efekt karty). Prázdný balíček nic.
    public mutating func draw() {
        guard !library.isEmpty else { return }
        hand.append(library.removeFirst())
    }

    /// Kolik karet ještě musí pod balíček.
    public var stillToBottom: Int { max(0, toBottom - returned) }

    /// Dá kartu z ruky pod balíček (po mulliganu, jen dokud nějaká zbývá).
    public mutating func putOnBottom(_ id: Int) {
        guard stillToBottom > 0, let index = hand.firstIndex(where: { $0.id == id }) else { return }
        library.append(hand.remove(at: index))
        returned += 1
    }

    private mutating func deal<G: RandomNumberGenerator>(using generator: inout G) {
        returned = 0
        turn = 0
        library = deck.shuffled(using: &generator)
        hand = Array(library.prefix(7))
        library.removeFirst(hand.count)
    }

    public mutating func newHand() {
        var generator = SystemRandomNumberGenerator()
        newHand(using: &generator)
    }

    public mutating func mulligan() {
        var generator = SystemRandomNumberGenerator()
        mulligan(using: &generator)
    }

    /// Země v ruce (pro rychlé „3 země“).
    public var landsInHand: Int { hand.filter { containsWord(frontType($0.entry), "Land") }.count }
}
