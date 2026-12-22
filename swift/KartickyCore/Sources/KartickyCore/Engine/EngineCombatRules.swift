import Foundation

// Omezení útoku a bloku ze statických schopností (CR 508.1c, 509.1b): kdo smí na koho útočit a kdo smí koho blokovat.

/// Statické omezení boje na kartě, platí, dokud je karta na bojišti a nemá ztracené schopnosti.
struct CombatRule: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// Vybrané bytosti nesmí blokovat vybrané útočníky.
        case cantBlock
        /// Vybraní útočníci nesmí útočit na hráče, který kartu ovládá (ani na jeho planeswalkery).
        case cantAttackController
        /// „No more than one creature can attack / block each combat“.
        case maxAttackers(Int)
        case maxBlockers(Int)
        /// „Creatures your opponents control attack each combat if able“ (Angler Turtle, Fumiko).
        case opponentsMustAttack
    }
    var kind: Kind
    /// Útočník musí patřit ovladateli karty („creatures you control“).
    var attackerYours = false
    var attackerMaxPower: Int?
    /// „With power or toughness 1 or less“.
    var attackerPowerOrToughnessMax: Int?
    var attackerKeywords: Abilities = []
    /// Blokař musí patřit soupeři ovladatele („creatures your opponents control“).
    var blockerOpponents = false
    /// „Creatures with power less than ~'s power“.
    var blockerPowerBelowSource = false
    var blockerMaxPower: Int?
    /// „Without flying or reach“: blokař nesmí mít žádnou z nich.
    var blockerWithout: Abilities = []
}

enum CombatRulePatterns {
    static let cantBlock = Rx(#"^(creatures(?: your opponents control)?)(?: with power less than ~'s power| with power (\d+) or less)?( without flying or reach| without flying)? can't block(?: (creatures you control|creatures with power (\d+) or less|creatures with flying))?$"#)
    static let unblockable = Rx(#"^creatures you control with power or toughness (\d+) or less can't be blocked$"#)
    static let cantAttackYou = Rx(#"^creatures with (flying) can't attack you(?: or planeswalkers you control)?$"#)
    static let limit = Rx(#"^no more than one creature can (attack|block) each combat$"#)
}

extension EngineCard {
    /// Přečte omezení boje; `false` = věta není omezení ve tvaru, který engine zná.
    mutating func readCombatRule(_ paragraph: String) -> Bool {
        let text = paragraph.hasSuffix(".") ? String(paragraph.dropLast()) : paragraph
        if text == "creatures your opponents control attack each combat if able" {
            combatRules.append(CombatRule(kind: .opponentsMustAttack))
            return true
        }
        if let match = CombatRulePatterns.limit.first(text) {
            combatRules.append(CombatRule(kind: match[1] == "attack" ? .maxAttackers(1) : .maxBlockers(1)))
            return true
        }
        if let match = CombatRulePatterns.unblockable.first(text), let limit = Int(match[1]) {
            combatRules.append(CombatRule(kind: .cantBlock, attackerYours: true, attackerPowerOrToughnessMax: limit))
            return true
        }
        if let match = CombatRulePatterns.cantAttackYou.first(text) {
            combatRules.append(CombatRule(kind: .cantAttackController, attackerKeywords: Abilities.parse(match[1])))
            return true
        }
        if let match = CombatRulePatterns.cantBlock.first(text) {
            var rule = CombatRule(kind: .cantBlock)
            rule.blockerOpponents = match[1].contains("opponents")
            rule.blockerPowerBelowSource = text.contains("less than ~'s power")
            rule.blockerMaxPower = Int(match[2])
            rule.blockerWithout = match[3].isEmpty ? [] : match[3].contains("reach") ? [.flying, .reach] : [.flying]
            switch match[4] {
            case "creatures you control": rule.attackerYours = true
            case "creatures with flying": rule.attackerKeywords = .flying
            case "": break
            default: rule.attackerMaxPower = Int(match[5])
            }
            // Bez jakéhokoli omezení by věta zakázala všechny bloky; takovou kartu raději nečíst.
            guard rule.blockerOpponents || rule.blockerPowerBelowSource || rule.blockerMaxPower != nil || !rule.blockerWithout.isEmpty
                    || rule.attackerYours || rule.attackerMaxPower != nil || !rule.attackerKeywords.isEmpty else { return false }
            combatRules.append(rule)
            return true
        }
        return false
    }
}

extension EngineGame {
    /// Aktivní omezení boje a jejich zdroje; prázdné = rychlá cesta (`refreshStatics` drží `combatRuleHosts`).
    func activeCombatRules() -> [(rule: CombatRule, source: Permanent)] {
        guard combatRuleHosts else { return [] }
        var rules: [(CombatRule, Permanent)] = []
        for permanent in battlefield where !permanent.abilitiesLost {
            for rule in cards[permanent.card].combatRules { rules.append((rule, permanent)) }
        }
        return rules
    }

    /// Zakazuje některé omezení tenhle blok?
    func combatRulesForbid(blocker: Permanent, attacker: Permanent) -> Bool {
        for (rule, source) in activeCombatRules() where rule.kind == .cantBlock {
            if rule.attackerYours && attacker.controller != source.controller { continue }
            if let limit = rule.attackerMaxPower, attacker.power > limit { continue }
            if let limit = rule.attackerPowerOrToughnessMax, attacker.power > limit && attacker.toughness > limit { continue }
            if !rule.attackerKeywords.isEmpty && !attacker.keywords.isSuperset(of: rule.attackerKeywords) { continue }
            if rule.blockerOpponents && blocker.controller == source.controller { continue }
            if rule.blockerPowerBelowSource && blocker.power >= source.power { continue }
            if let limit = rule.blockerMaxPower, blocker.power > limit { continue }
            if !rule.blockerWithout.isEmpty && !blocker.keywords.isDisjoint(with: rule.blockerWithout) { continue }
            return true
        }
        return false
    }

    /// Kolik bytostí smí v jednom boji útočit / blokovat (`nil` = bez omezení).
    func combatLimit(attack: Bool) -> Int? {
        activeCombatRules().compactMap { entry -> Int? in
            switch entry.rule.kind {
            case .maxAttackers(let limit): attack ? limit : nil
            case .maxBlockers(let limit): attack ? nil : limit
            default: nil
            }
        }.min()
    }

    /// Musí bytosti hráče `seat` útočit, když můžou (statická schopnost soupeře)?
    func forcedToAttack(_ seat: Int) -> Bool {
        activeCombatRules().contains { $0.rule.kind == .opponentsMustAttack && $0.source.controller != seat }
    }

    /// Smí útočník útočit na hráče `defender`?
    func combatRulesAllow(_ attacker: Permanent, against defender: Int) -> Bool {
        for (rule, source) in activeCombatRules() where rule.kind == .cantAttackController && source.controller == defender {
            if !rule.attackerKeywords.isEmpty && !attacker.keywords.isSuperset(of: rule.attackerKeywords) { continue }
            return false
        }
        return true
    }

    /// Útok podle omezení: útočníci, kteří na zvoleného hráče nesmí, zkusí jiného soupeře; nad limit útočníků zůstanou doma ti nejslabší.
    func applyAttackRules(_ seat: Int, _ assignment: [(id: Int, defender: Int)]) -> [(id: Int, defender: Int)] {
        guard combatRuleHosts else { return assignment }
        var result: [(id: Int, defender: Int)] = []
        for entry in assignment {
            guard let attacker = battlefield.first(where: { $0.id == entry.id }) else { continue }
            if combatRulesAllow(attacker, against: entry.defender) {
                result.append(entry)
            } else if let other = opponents(of: seat).first(where: { combatRulesAllow(attacker, against: $0) }) {
                result.append((entry.id, other))
            }
        }
        if let limit = combatLimit(attack: true), result.count > limit {
            let power = { (id: Int) in self.battlefield.first { $0.id == id }?.power ?? 0 }
            result = Array(result.sorted { power($0.id) > power($1.id) }.prefix(limit))
        }
        return result
    }
}
