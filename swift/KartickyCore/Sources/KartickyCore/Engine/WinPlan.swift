import Foundation

// „Najdi výhru“: zadání (stůl, ruka, mana) a nalezená výhra. Hledá `WinFinder`.

/// Stůl, ruka a mana hráče na tahu (`table.attacker`).
public struct WinBoard: Sendable, Hashable {
    public struct HandCard: Sendable, Hashable, Identifiable {
        public var id: Int
        public var card: CardPrinting

        public init(id: Int, card: CardPrinting) {
            self.id = id
            self.card = card
        }
    }

    public var table: CombatBoard
    public var hand: [HandCard]
    /// Volná mana z odklepnutých zemí: symbol („W“, „U“, „B“, „R“, „G“, „C“, „*“ = libovolná barva) → počet.
    /// Země se na stůl nezadávají; tapnutelné permanenty na stole dají manu samy.
    public var mana: [String: Int]
    /// Zemi už tenhle tah zahrál.
    public var landPlayed: Bool

    public static let manaSymbols = ["W", "U", "B", "R", "G", "C", "*"]

    public init(table: CombatBoard, hand: [HandCard] = [], mana: [String: Int] = [:], landPlayed: Bool = false) {
        self.table = table
        self.hand = hand
        self.mana = mana
        self.landPlayed = landPlayed
    }
}

/// Jeden krok výhry.
public struct WinStep: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case land, cast, ability, attack, choice }
    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

/// Co udělat, když soupeř zablokuje takhle.
public struct WinReply: Sendable, Hashable {
    public struct Block: Sendable, Hashable {
        /// `WinPlan.Fighter.id`.
        public var blocker: Int
        public var attacker: Int

        public init(blocker: Int, attacker: Int) {
            self.blocker = blocker
            self.attacker = attacker
        }
    }

    public var blocks: [Block]
    public var steps: [WinStep]
}

/// Nalezená výhra. Platí proti každému bloku, který soupeř může udělat.
public struct WinPlan: Sendable, Hashable {
    public struct Fighter: Sendable, Hashable, Identifiable {
        public var id: Int
        public var name: String
        /// Stejné bytosti (dva stejné žetony) mají stejný druh: na tom, která z nich blokuje, nezáleží.
        public var kind: Int
        /// U blokaře útočníci, které smí blokovat.
        public var canBlock: [Int] = []
    }

    /// Hráči, které plán vyřadí.
    public var defeated: [Int]
    /// Vyřazením hra končí (jinak jen vypadne jeden ze soupeřů).
    public var endsGame: Bool
    /// Kroky do útoku včetně něj; bez útoku celý plán.
    public var steps: [WinStep]
    public var attackers: [Fighter]
    public var blockers: [Fighter]
    /// Odpověď na každý možný blok, první je „neblokuje“. Prázdné, když plán neútočí.
    public var replies: [WinReply]
    /// Karty, které engine nečte celé nebo jen odhadem: před hraním zkontrolovat.
    public var toCheck: [Doubt]
    /// Schopnosti na stole, kterými může soupeř odpovědět.
    public var responses: [Doubt]

    public struct Doubt: Sendable, Hashable {
        public var card: String
        /// Věta z karty, o kterou jde.
        public var text: String
    }

    /// Kroky po blocích, když jsou při každém bloku stejné; jinak `nil`.
    public var commonReply: [WinStep]? {
        guard let first = replies.first?.steps else { return [] }
        return replies.allSatisfy { $0.steps == first } ? first : nil
    }

    /// Co udělat při konkrétních blocích; `nil`, když takový blok nejde.
    public func reply(to blocks: [WinReply.Block]) -> WinReply? {
        let wanted = signature(blocks)
        return replies.first { signature($0.blocks) == wanted }
    }

    private func signature(_ blocks: [WinReply.Block]) -> [[Int]] {
        blocks.map { block in [blockers.first { $0.id == block.blocker }?.kind ?? block.blocker, block.attacker] }
            .sorted { $0.lexicographicallyPrecedes($1) }
    }
}

public enum WinSearchResult: Sendable, Hashable {
    case found(WinPlan)
    /// Výhra se nenašla; `complete` = prošly se všechny tahy, které engine umí (jinak došel limit).
    case notFound(complete: Bool)
}
