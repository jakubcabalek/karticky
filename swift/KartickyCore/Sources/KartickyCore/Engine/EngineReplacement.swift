import Foundation

// Nahrazovací a předcházecí efekty (CR 614–616): zranění, příchod na bojiště a umření.
// Každá událost projde všemi efekty permanentů na bojišti; engine je řadí pevně (předejít, zdvojit, přičíst),
// což je pořadí, které by zvolil zraněný hráč (CR 616.1).

/// Kdo zranění dává: ovladatel, permanent (u kouzla `nil`), barvy zdroje a jestli jde o bojové zranění.
struct DamageFrom {
    var controller: Int
    var permanent: Permanent?
    var colors: ManaMask
    var combat = false
}

/// Komu zranění jde.
enum DamageTo {
    case player(Int)
    case permanent(Permanent)
}

extension EngineGame {
    /// Zdroj zranění u efektu, který právě běží (kouzlo nebo schopnost permanentu `source`).
    func damageSource(controller: Int, source: Int?) -> DamageFrom {
        let permanent = source.flatMap { id in battlefield.first { $0.id == id } }
        return DamageFrom(controller: controller, permanent: permanent, colors: permanent.map(colorsOf) ?? resolvingColors)
    }

    /// Kolik zranění opravdu projde po všech nahrazeních a předejitích.
    func replacedDamage(_ amount: Int, from source: DamageFrom, to target: DamageTo) -> Int {
        guard amount > 0 else { return 0 }
        if case .player(let seat) = target, players[seat].damageShield { return 0 }
        var prevent = false, reduce = 0, halve = false, doubles = 0, plus = 0
        for holder in battlefield where !cards[holder.card].damageReplacements.isEmpty && players[holder.controller].alive {
            for replacement in cards[holder.card].damageReplacements
            where applies(replacement, holder: holder, source: source, target: target) {
                switch replacement.change {
                case .prevent: prevent = true
                case .reduce(let count): reduce += count
                case .halve: halve = true
                case .double: doubles += 1
                case .plus(let count): plus += count
                }
            }
        }
        if prevent { return 0 }
        var damage = max(0, amount - reduce)
        if halve { damage /= 2 }
        guard damage > 0 else { return 0 }
        for _ in 0..<min(doubles, 6) { damage *= 2 }
        return min(damage + plus, 10_000)
    }

    private func applies(_ replacement: DamageReplacement, holder: Permanent, source: DamageFrom, target: DamageTo) -> Bool {
        if let combat = replacement.combat, combat != source.combat { return false }
        let owner = holder.controller
        switch replacement.source {
        case .any: break
        case .yours: if source.controller != owner { return false }
        case .yourCreatures: if source.controller != owner || source.permanent?.isCreature != true { return false }
        case .opponents: if source.controller == owner { return false }
        case .this: if source.permanent?.id != holder.id { return false }
        }
        if replacement.sourceColors != 0 && source.colors & replacement.sourceColors == 0 { return false }
        switch (replacement.target, target) {
        case (.any, _): return true
        case (.opponents, .player(let seat)), (.opponentPlayers, .player(let seat)): return seat != owner
        case (.opponents, .permanent(let permanent)): return permanent.controller != owner
        case (.opponentPlayers, .permanent): return false
        case (.you, .player(let seat)), (.youAndYours, .player(let seat)): return seat == owner
        case (.you, .permanent): return false
        case (.youAndYours, .permanent(let permanent)): return permanent.controller == owner
        case (.this, .permanent(let permanent)): return permanent.id == holder.id
        case (.this, .player): return false
        case (.yourPermanents(let filter), .permanent(let permanent)): return permanent.controller == owner && matches(filter, permanent)
        case (.yourPermanents, .player): return false
        }
    }

    /// Bonusové žetony z jiných permanentů a z karty samé při příchodu (CR 614.1c, 614.12).
    func applyEnterBonuses(_ permanent: inout Permanent, controller: Int) {
        for holder in battlefield where holder.controller == controller && !cards[holder.card].enterBonuses.isEmpty {
            for bonus in cards[holder.card].enterBonuses { applyEnterBonus(bonus, from: holder, to: &permanent, controller: controller) }
        }
        for bonus in cards[permanent.card].enterBonuses where !bonus.filter.other {
            applyEnterBonus(bonus, from: permanent, to: &permanent, controller: controller)
        }
    }

    private func applyEnterBonus(_ bonus: EnterBonus, from holder: Permanent, to permanent: inout Permanent, controller: Int) {
        var filter = bonus.filter
        filter.other = false
        if bonus.chosenType {
            guard let chosen = holder.chosenType else { return }
            filter.subtypes = [chosen]
        }
        guard matches(filter, permanent) else { return }
        if bonus.loyalty {
            if permanent.types.contains(.planeswalker) { permanent.loyalty += bonus.count }
        } else {
            permanent.counters += boostedCounters(bonus.count, controller: controller, creature: permanent.isCreature)
        }
    }

    /// „Creatures enter tapped“ (False Floor): přijde permanent klepnutý kvůli cizímu nebo svému efektu?
    func entersTappedByEffect(_ permanent: Permanent, controller: Int) -> Bool {
        battlefield.contains { holder in
            !cards[holder.card].enterTapped.isEmpty && cards[holder.card].enterTapped.contains { rule in
                whoseMatches(rule.whose, holder: holder.controller, controller: controller) && matches(rule.filter, permanent)
            }
        }
    }

    /// Nahrazení umření (CR 614.6): pokud ho některý permanent mění na exil, vrátí jeho ovladatele a efekty navíc.
    func deathReplacement(for permanent: Permanent) -> (controller: Int, effects: [Effect])? {
        guard permanent.isCreature else { return nil }
        for holder in battlefield where !cards[holder.card].deathReplacements.isEmpty && players[holder.controller].alive {
            for replacement in cards[holder.card].deathReplacements
            where whoseMatches(replacement.whose, holder: holder.controller, controller: permanent.controller) && matches(replacement.filter, permanent) {
                if replacement.filter.other && holder.id == permanent.id { continue }
                return (holder.controller, replacement.effects)
            }
        }
        return nil
    }

    private func whoseMatches(_ whose: Watch.Whose, holder: Int, controller: Int) -> Bool {
        switch whose {
        case .you: holder == controller
        case .opponent: holder != controller
        case .any: true
        }
    }
}
