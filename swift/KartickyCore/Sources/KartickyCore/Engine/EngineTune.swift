import Foundation

// Tune: zkouší výměny karet. Každá výměna odehraje stejné hry jako původní balíček (stejná semínka,
// stejní soupeři, stejné pořadí ostatních karet v knihovně), takže rozdíl je dán vyměněnou kartou a ne náhodou.

/// Jedna vyzkoušená výměna: `cut` ven, `add` dovnitř.
public struct TuneSwap: Sendable, Hashable, Identifiable {
    public var cut: String
    public var add: String
    public var games: Int
    public var wins: Int
    /// Hry, které výměna otočila z prohry na výhru a naopak.
    public var gained: Int
    public var lost: Int

    public var id: String { "\(cut)→\(add)" }
    public var winRate: Double { games > 0 ? Double(wins) / Double(games) : 0 }
    /// Změna podílu výher proti původnímu balíčku (0.03 = o 3 procentní body víc).
    public var delta: Double { games > 0 ? Double(gained - lost) / Double(games) : 0 }
    /// Rozdíl je větší než běžný šum: otočené hry jdou výrazně jedním směrem (zhruba 95 %).
    public var isClear: Bool {
        let flipped = gained + lost
        guard flipped >= 6 else { return false }
        return Double(abs(gained - lost)) > 1.96 * Double(flipped).squareRoot()
    }
}

public struct TuneReport: Sendable, Hashable {
    public var games: Int
    public var baselineWins: Int
    /// Výměny od nejlepší po nejhorší.
    public var swaps: [TuneSwap]

    public var baselineWinRate: Double { games > 0 ? Double(baselineWins) / Double(games) : 0 }
}

public extension EngineDeck {
    /// Balíček s kartou `card` na místě prvního kusu karty `cut`; pořadí ostatních slotů se nemění.
    func replacing(_ cut: String, with card: CardPrinting) -> EngineDeck? {
        guard let slot = library.firstIndex(where: { cards[$0].name == cut }) else { return nil }
        var copy = self
        if let known = cards.firstIndex(where: { $0.name == card.name }) {
            copy.library[slot] = known
        } else {
            copy.cards.append(EngineCard(card, commanderIdentity: identity))
            copy.library[slot] = copy.cards.count - 1
        }
        return copy
    }

    /// Nejslabší nezemě balíčku podle odhadu enginu (kandidáti na vyřazení), bez dílů kombinací.
    func weakestCards(_ count: Int) -> [String] {
        let protected = Set(combos.flatMap { $0 })
        var seen = Set<Int>()
        let slots = library.filter { !cards[$0].isLand && !protected.contains($0) && seen.insert($0).inserted }
        return slots.sorted { cards[$0].value != cards[$1].value ? cards[$0].value < cards[$1].value : cards[$0].name < cards[$1].name }
            .prefix(count).map { cards[$0].name }
    }
}

/// Vyzkouší výměny `swaps` (jméno karty ven, karta dovnitř), každou na `games` hrách proti `field`.
func tuneDeck(
    _ deck: Deck, swaps: [(cut: String, add: CardPrinting)], games: Int, seed: UInt64, field: [EngineDeck], opponents: Int = 3
) -> TuneReport {
    let hero = EngineDeck(deck)
    var baseline: [Bool] = []
    playPod(hero: hero, field: field, games: games, seed: seed, opponents: opponents) { baseline.append($0.winner == 0) }
    var results: [TuneSwap] = []
    for swap in swaps {
        guard let changed = hero.replacing(swap.cut, with: swap.add) else { continue }
        var result = TuneSwap(cut: swap.cut, add: swap.add.name, games: baseline.count, wins: 0, gained: 0, lost: 0)
        var game = 0
        playPod(hero: changed, field: field, games: games, seed: seed, opponents: opponents) { outcome in
            let won = outcome.winner == 0
            if won { result.wins += 1 }
            if won && !baseline[game] { result.gained += 1 }
            if !won && baseline[game] { result.lost += 1 }
            game += 1
        }
        results.append(result)
    }
    results.sort { $0.delta != $1.delta ? $0.delta > $1.delta : $0.id < $1.id }
    return TuneReport(games: baseline.count, baselineWins: baseline.filter { $0 }.count, swaps: results)
}

/// Tune pro commander balíček: každého kandidáta zkusí místo nejslabší nezemě (kandidát-země místo základní země).
public func tuneDeck(_ deck: Deck, candidates: [CardPrinting], games: Int = 200, seed: UInt64 = 0x54_756E_65) -> TuneReport {
    let hero = EngineDeck(deck)
    let weakest = hero.weakestCards(1).first
    let basicLand = deck.main.first { $0.card.typeLine.contains("Basic") && $0.card.typeLine.contains("Land") }?.card.name
    let owned = Set((deck.commander + deck.main).map(\.card.name))
    let swaps = candidates.filter { !owned.contains($0.name) }.compactMap { card -> (cut: String, add: CardPrinting)? in
        let cut = card.typeLine.contains("Land") ? basicLand : weakest
        return cut.map { ($0, card) }
    }
    return tuneDeck(deck, swaps: swaps, games: games, seed: seed, field: OpponentField.standard)
}
