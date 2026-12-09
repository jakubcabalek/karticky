import Foundation

/// Zkušební hra (goldfish): pokračování zkušební ruky, hraješ sám tah po tahu. Lízání podle pravidel
/// (`SampleHand`), jedna země za tah, mana ze zemí a zdrojů na bojišti, seslání kouzla zaplatí jeho
/// náklad (kouzlo s trvalým typem jde na bojiště, ostatní na hřbitov), velitel v zóně velitele
/// s daní {2} za každé další seslání. Nová hra začíná novou zkušební rukou.
public struct Goldfish: Sendable {
    public typealias Card = SampleHand.Card

    public struct Permanent: Identifiable, Hashable, Sendable {
        public let card: Card
        public var tapped: Bool
        /// Tah, ve kterém přišel na bojiště (bytost s ním ještě neklepe, pokud nemá haste).
        public let enteredTurn: Int
        public var id: Int { card.id }
    }

    /// Co se stalo s kartou při pokusu o zahrání.
    public enum PlayResult: Equatable, Sendable {
        case played
        case landAlreadyPlayed
        case notEnoughMana
        case notFound
    }

    public private(set) var library: [Card]
    public private(set) var hand: [Card]
    public private(set) var battlefield: [Permanent] = []
    public private(set) var graveyard: [Card] = []
    public private(set) var commandZone: [Card]
    /// Kolikrát se velitel (podle id karty) už seslal ze zóny velitele.
    public private(set) var commanderCasts: [Int: Int] = [:]
    public private(set) var turn: Int
    public private(set) var landPlayed = false
    /// Mana, která zbyla z klepnutého zdroje (Sol Ring na jedno kouzlo za {1}); do konce tahu.
    public private(set) var floating: [ManaUnit] = []
    public let onThePlay: Bool
    public let drawsOnFirstTurn: Bool
    public let commanderIdentity: Set<String>
    private let commanderIds: Set<Int>

    /// Pokračuje ze zkušební ruky: stejná ruka a knihovna. Když ještě nezačal první tah, začne.
    public init(keeping start: SampleHand, commander: [CardEntry]) {
        self.init(
            library: start.library, hand: start.hand, commander: commander, turn: start.turn,
            onThePlay: start.onThePlay, drawsOnFirstTurn: start.drawsOnFirstTurn
        )
    }

    /// Přímo z karet (testy: knihovna v daném pořadí).
    init(library: [Card], hand: [Card], commander: [CardEntry], turn: Int, onThePlay: Bool, drawsOnFirstTurn: Bool) {
        self.library = library
        self.hand = hand
        self.onThePlay = onThePlay
        self.drawsOnFirstTurn = drawsOnFirstTurn
        let firstId = library.count + hand.count + 10_000
        commandZone = commander.enumerated().map { Card(id: firstId + $0.offset, entry: $0.element) }
        commanderIds = Set(commandZone.map(\.id))
        commanderIdentity = Set(commander.flatMap(\.card.colorIdentity))
        self.turn = turn
        if turn == 0 { beginTurn() }
    }

    // MARK: - Tahy

    /// Další tah: odklepne vše, zahodí plovoucí manu, lízne (kromě prvního tahu začínajícího ve hře dvou).
    public mutating func nextTurn() {
        beginTurn()
    }

    private mutating func beginTurn() {
        turn += 1
        landPlayed = false
        floating = []
        for index in battlefield.indices { battlefield[index].tapped = false }
        if turn == 1 && onThePlay && !drawsOnFirstTurn { return }
        draw()
    }

    public mutating func draw() {
        guard !library.isEmpty else { return }
        hand.append(library.removeFirst())
    }

    // MARK: - Mana

    /// Jednotky many k dispozici: plovoucí mana a neklepnuté zdroje (bytosti až tah po příchodu).
    public var availableUnits: [ManaUnit] {
        floating + sources.flatMap(\.units)
    }

    public var availableMana: ManaSummary { ManaSummary(availableUnits) }

    private var sources: [(index: Int, units: [ManaUnit])] {
        battlefield.indices.compactMap { index in
            let permanent = battlefield[index]
            guard !permanent.tapped, canTap(permanent) else { return nil }
            let units = manaProduction(permanent.card.entry.card, commanderIdentity: commanderIdentity)
            return units.isEmpty ? nil : (index, units)
        }
    }

    private func canTap(_ permanent: Permanent) -> Bool {
        let card = permanent.card.entry.card
        let front = card.typeLine.components(separatedBy: " // ")[0]
        guard containsWord(front, "Creature"), !containsWord(front, "Land") else { return true }
        return permanent.enteredTurn < turn || card.keywords.contains("Haste")
    }

    /// Náklad karty v ruce nebo v zóně velitele (velitel včetně daně {2} za každé předchozí seslání).
    public func cost(of card: Card) -> ManaCost {
        let base = ManaCost(card.entry.card.manaCost)
        return base.adding(generic: 2 * commanderCasts[card.id, default: 0])
    }

    public func canAfford(_ card: Card) -> Bool {
        payment(for: cost(of: card), from: availableUnits) != nil
    }

    /// Zaplatí náklad: použije plovoucí manu a klepne zdroje; co ze zdroje zbude, zůstane plovoucí.
    private mutating func pay(_ cost: ManaCost) -> Bool {
        let floatingCount = floating.count
        let sourceList = sources
        let units = availableUnits
        guard let used = payment(for: cost, from: units) else { return false }
        let usedSet = Set(used)
        var remainingFloating: [ManaUnit] = []
        for index in 0..<floatingCount where !usedSet.contains(index) { remainingFloating.append(floating[index]) }
        var offset = floatingCount
        for source in sourceList {
            let range = offset..<(offset + source.units.count)
            offset += source.units.count
            guard range.contains(where: usedSet.contains) else { continue }
            battlefield[source.index].tapped = true
            remainingFloating += range.filter { !usedSet.contains($0) }.map { units[$0] }
        }
        floating = remainingFloating
        return true
    }

    // MARK: - Zahrání

    /// Země z ruky na bojiště (jedna za tah). Kouzlo z ruky nebo velitel ze zóny velitele: zaplatit
    /// a přesunout. `free` = bez placení (efekt karty) a země bez limitu.
    @discardableResult
    public mutating func play(_ id: Int, free: Bool = false) -> PlayResult {
        if let index = commandZone.firstIndex(where: { $0.id == id }) {
            let card = commandZone[index]
            if !free {
                guard pay(cost(of: card)) else { return .notEnoughMana }
                commanderCasts[id, default: 0] += 1
            }
            commandZone.remove(at: index)
            battlefield.append(Permanent(card: card, tapped: false, enteredTurn: turn))
            return .played
        }
        guard let index = hand.firstIndex(where: { $0.id == id }) else { return .notFound }
        let card = hand[index]
        if isLand(card.entry) {
            if !free {
                guard !landPlayed else { return .landAlreadyPlayed }
                landPlayed = true
            }
            hand.remove(at: index)
            battlefield.append(Permanent(card: card, tapped: entersTapped(card.entry.card), enteredTurn: turn))
            return .played
        }
        if !free {
            guard pay(cost(of: card)) else { return .notEnoughMana }
        }
        hand.remove(at: index)
        if isPermanent(card.entry) {
            battlefield.append(Permanent(card: card, tapped: entersTapped(card.entry.card), enteredTurn: turn))
        } else {
            graveyard.append(card)
        }
        return .played
    }

    /// Klepne nebo odklepne kartu na bojišti (útok, schopnost). Mana z ní se tím nepočítá.
    public mutating func toggleTapped(_ id: Int) {
        guard let index = battlefield.firstIndex(where: { $0.id == id }) else { return }
        battlefield[index].tapped.toggle()
    }

    /// Karta z bojiště na hřbitov; velitel se vrací do zóny velitele (pravidlo 903.9a).
    public mutating func remove(_ id: Int) {
        guard let index = battlefield.firstIndex(where: { $0.id == id }) else { return }
        let card = battlefield.remove(at: index).card
        if commanderIds.contains(id) {
            commandZone.append(card)
        } else {
            graveyard.append(card)
        }
    }

    /// Karta z bojiště nebo hřbitova zpět do ruky.
    public mutating func returnToHand(_ id: Int) {
        if let index = battlefield.firstIndex(where: { $0.id == id }) {
            let card = battlefield.remove(at: index).card
            if commanderIds.contains(id) { commandZone.append(card) } else { hand.append(card) }
        } else if let index = graveyard.firstIndex(where: { $0.id == id }) {
            hand.append(graveyard.remove(at: index))
        }
    }

    public func isCommander(_ id: Int) -> Bool { commanderIds.contains(id) }
}

/// Kouzlo, které zůstane na bojišti (bytost, artefakt, očarování, planeswalker, bitva, země).
func isPermanent(_ entry: CardEntry) -> Bool {
    let front = frontType(entry)
    return ["Creature", "Artifact", "Enchantment", "Planeswalker", "Battle", "Land"].contains { containsWord(front, $0) }
}

/// Přichází na bojiště klepnutá („enters tapped“ bez „unless“: s podmínkou se počítá s lepším případem).
func entersTapped(_ card: CardPrinting) -> Bool {
    let text = (card.oracleText ?? "").lowercased()
    let tapped = text.contains("enters tapped") || text.contains("enters the battlefield tapped")
    return tapped && !text.contains("unless") && !text.contains("you may pay")
}
