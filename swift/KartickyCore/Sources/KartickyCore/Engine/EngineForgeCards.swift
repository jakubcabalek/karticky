import Foundation

// Další věty karet ze srovnání s Forge (docs/forge-srovnani.md): Arclight Phoenix, Niv-Mizzet, Parun, Into the Story,
// Vantress Gargoyle, Beacon Bolt, Hidden Strings, Shatterskull Smashing.

enum ForgeCardPatterns {
    static let combatReturn = Rx(#"^at the beginning of combat on your turn, if you've cast (\w+) or more instant and sorcery spells this turn, return ~ from your graveyard to the battlefield\.?$"#)
    static let anyPlayerCasts = Rx(#"^whenever a player casts (?:an? )?(.+?) spell, (.+)$"#)
    static let reductionIfOpponent = Rx(#"^~ costs \{(\d+)\} less to cast if (an opponent has \w+ or more cards in their graveyard)\.?$"#)
}

extension EngineCard {
    /// `true` = odstavec přečtený.
    mutating func readForgeCards(_ text: String) -> Bool {
        if let match = ForgeCardPatterns.combatReturn.first(text), let count = numberWords[match[1]] {
            combatReturnSpells = count
            return true
        }
        if let match = ForgeCardPatterns.anyPlayerCasts.first(text), let filter = spellFilter(match[1]) {
            let effects = parseEffects(match[2])
            guard !effects.isEmpty else { return false }
            castWatches.append(CastWatch(filter: filter, effects: effects, anyPlayer: true))
            return true
        }
        if let match = ForgeCardPatterns.reductionIfOpponent.first(text), let condition = activationCondition(match[2]) {
            selfReduction = .conditional(Int(match[1]) ?? 0, condition)
            return true
        }
        return false
    }
}

extension EngineGame {
    /// Arclight Phoenix: na začátku boje se vrátí z hřbitova, když hráč v tahu seslal dost instantů a sorcery.
    func returnCombatPhoenixes(_ seat: Int) {
        let spells = players[seat].castThisTurn.filter { !cards[$0].types.isDisjoint(with: [.instant, .sorcery]) }.count
        let rising = players[seat].graveyard.filter { card in cards[card].combatReturnSpells.map { spells >= $0 } ?? false }
        for card in rising {
            guard let position = players[seat].graveyard.firstIndex(of: card) else { continue }
            players[seat].graveyard.remove(at: position)
            note(seat, "vrací z hřbitova \(cards[card].name)")
            enter(card, controller: seat)
        }
    }
}
