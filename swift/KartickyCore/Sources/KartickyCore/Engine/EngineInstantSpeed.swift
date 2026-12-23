import Foundation

// Hraní v reakci (CR 116.3, 506.4): instantní odstranění bytosti se drží na soupeřův tah. Zahraje se na útočníka
// před blokováním, jinak na konci soupeřova tahu. Dřív ho engine sesílal jako sorcery ve vlastním tahu.

extension EngineGame {
    /// Instant, který odstraní bytost (zničí, zraní, vrátí do ruky): vyplatí se ho držet na soupeřův tah.
    func heldForResponse(_ model: EngineCard) -> Bool {
        guard model.isInstant, model.counter == nil, !model.cost.hasX, model.modes.count == 1, let effects = model.modes.first else { return false }
        return effects.contains { effect in
            switch effect {
            case .destroy(let filter, _, _), .bounce(let filter): filter.types.contains(.creature)
            // Zranění, které smí i do hráče (Shock, Lightning Strike), se nedrží: burn ho potřebuje posílat do obličeje.
            case .damage(_, .creature): true
            default: false
            }
        }
    }

    /// Bytost s flash: drží se na soupeřův tah, kdy překvapí jako blokař, jinak přijde na konci tahu.
    func heldFlash(_ model: EngineCard) -> Bool {
        model.isCreature && model.keywords.contains(.flash) && !model.cost.hasX && model.mutate == nil
    }

    /// Mana, kterou si hráč nechá na držené odstranění (nejlevnější z ruky), když mu zbyde aspoň na dvě další many.
    func responseReserve(_ seat: Int, available: Int) -> Int {
        let costs = players[seat].hand.filter { heldForResponse(cards[$0]) || trickStats(cards[$0]) != nil || heldFlash(cards[$0]) }.map { spellCost(seat, $0, fromHand: true).total }
        guard let cheapest = costs.min(), available - cheapest >= 2 else { return 0 }
        return cheapest
    }

    /// Hráč `seat` zahraje držené odstranění, když se vyplatí. `attackersOn`: jen na bytosti útočící na tohohle hráče.
    @discardableResult
    func castHeldRemoval(_ seat: Int, attackersOn: Int? = nil) -> Bool {
        guard players[seat].alive, !finished else { return false }
        for (handIndex, card) in players[seat].hand.enumerated() where heldForResponse(cards[card]) {
            guard canPay(seat, spellCost(seat, card, fromHand: true)) else { continue }
            removalFocus = attackersOn
            let worth = score(cards[card].modes[0], seat: seat, x: 0, precombat: false) ?? 0
            removalFocus = nil
            guard worth >= 30 else { continue }
            removalFocus = attackersOn
            defer { removalFocus = nil }
            guard putOnStack(seat, card: card, handIndex: handIndex, commanderSlot: nil, x: 0, mode: 0) else { continue }
            note(seat, attackersOn != nil ? "hraje \(cards[card].name) na útočníka" : "hraje \(cards[card].name) na konci tahu")
            resolveStack()
            return true
        }
        return false
    }

    /// Sešle z ruky bytosti s flash, na které má mana (nejdražší napřed).
    func castHeldFlash(_ seat: Int, why: String) {
        var rounds = 0
        while rounds < 4, players[seat].alive, !finished {
            rounds += 1
            let options = players[seat].hand.enumerated().filter { heldFlash(cards[$0.element]) && canPay(seat, spellCost(seat, $0.element, fromHand: true)) }
            guard let pick = options.max(by: { cards[$0.element].manaValue < cards[$1.element].manaValue }),
                  putOnStack(seat, card: pick.element, handIndex: pick.offset, commanderSlot: nil, x: 0, mode: 0) else { return }
            note(seat, "hraje \(cards[pick.element].name) (flash) \(why)")
            resolveStack()
        }
    }

    /// Obránci před blokováním: odstranění na útočníky, pak bytosti s flash jako blokaři.
    func respondToAttack(_ attacker: Int) {
        for defender in opponents(of: attacker) where battlefield.contains(where: { $0.attacking == defender }) {
            castHeldRemoval(defender, attackersOn: defender)
            castHeldFlash(defender, why: "jako blokaře")
            crewVehicles(defender, forBlock: true)
        }
    }

    /// Na konci tahu soupeře ostatní hráči zahrají, co drželi.
    func respondAtEndOfTurn() {
        for seat in players.indices where seat != active && players[seat].alive {
            castHeldRemoval(seat)
            castHeldFlash(seat, why: "na konci tahu")
        }
    }

    /// Při `removalFocus` míří odstranění jen na bytosti útočící na toho hráče.
    func allowedByFocus(_ permanent: Permanent) -> Bool {
        guard let focus = removalFocus else { return true }
        return permanent.attacking == focus
    }
}

// Bojové triky (CR 509–510): po blocích útočník a pak obránci zahrají instant s pumpou, když tím vyhrají souboj
// (bytost přežije, nebo zabije protivníka), případně dorazí obránce nezablokovaným útočníkem.

/// Instant „target creature gets +N/+N (and gains …) until end of turn“ z ruky.
struct CombatTrick {
    var handIndex: Int
    var card: Int
    var power: Int
    var toughness: Int
    var keywords: Abilities
}

extension EngineGame {
    /// Pumpa s pevnými čísly jako jediný režim instantu.
    func trickStats(_ model: EngineCard) -> (power: Int, toughness: Int, keywords: Abilities)? {
        guard model.isInstant, model.counter == nil, !model.cost.hasX, model.modes.count == 1,
              case .pump(.fixed(let power), .fixed(let toughness), let keywords)? = model.modes.first?.first,
              power > 0 || toughness > 0 || !keywords.isEmpty else { return nil }
        return (power, toughness, keywords)
    }

    private func trickInHand(_ seat: Int) -> CombatTrick? {
        for (handIndex, card) in players[seat].hand.enumerated() {
            guard let stats = trickStats(cards[card]), canPay(seat, spellCost(seat, card, fromHand: true)) else { continue }
            return CombatTrick(handIndex: handIndex, card: card, power: stats.power, toughness: stats.toughness, keywords: stats.keywords)
        }
        return nil
    }

    /// Protivníci bytosti v boji: blokaři útočníka, nebo útočník, kterého bytost blokuje.
    private func combatPartners(_ permanent: Permanent) -> [Permanent] {
        if permanent.attacking != nil {
            return permanent.blockedBy.compactMap { id in battlefield.first { $0.id == id } }
        }
        return battlefield.filter { $0.attacking != nil && $0.blockedBy.contains(permanent.id) }
    }

    /// Co bytost v souboji získá pumpou: přežití a zabití protivníka, oceněné hrozbou.
    private func trickGain(_ mine: Permanent, _ trick: CombatTrick) -> Double {
        let partners = combatPartners(mine)
        guard !partners.isEmpty else { return 0 }
        var boosted = mine
        boosted.tempPower += trick.power
        boosted.tempToughness += trick.toughness
        boosted.tempKeywords.formUnion(trick.keywords)
        func survives(_ creature: Permanent) -> Bool {
            !partners.contains { kills($0, creature) && !strikesFirst(creature, $0) }
        }
        func victim(_ creature: Permanent) -> Permanent? {
            partners.filter { kills(creature, $0) && !strikesFirst($0, creature) }.max { threat($0) < threat($1) }
        }
        var gain = 0.0
        if !survives(mine) && survives(boosted) { gain += threat(mine) }
        if victim(mine) == nil, let killed = victim(boosted) { gain += threat(killed) }
        return gain
    }

    /// Po blocích: útočník, pak obránci zahrají nejvýš jeden trik, který vyhraje souboj nebo dorazí hráče.
    func castCombatTricks(_ attackerSeat: Int) {
        guard scriptedBlocks == nil else { return }
        for seat in [attackerSeat] + opponents(of: attackerSeat) where players[seat].alive && !finished {
            guard let trick = trickInHand(seat) else { continue }
            var best: (id: Int, gain: Double)?
            for mine in battlefield where mine.controller == seat && mine.isCreature {
                let gain = trickGain(mine, trick)
                if gain > 0, best == nil || gain > best!.gain { best = (mine.id, gain) }
            }
            // Nezablokovaný útočník dorazí obránce.
            if best == nil, seat == attackerSeat {
                for mine in battlefield where mine.controller == seat && mine.attacking != nil && mine.blockedBy.isEmpty {
                    guard let defender = mine.attacking, mine.attackingPermanent == nil else { continue }
                    let incoming = battlefield.filter { $0.attacking == defender && $0.blockedBy.isEmpty && $0.attackingPermanent == nil }
                        .reduce(0) { $0 + max(0, $1.power) }
                    if incoming < players[defender].life && incoming + trick.power >= players[defender].life {
                        best = (mine.id, 100)
                        break
                    }
                }
            }
            guard let best else { continue }
            pumpFocus = best.id
            defer { pumpFocus = nil }
            guard putOnStack(seat, card: trick.card, handIndex: trick.handIndex, commanderSlot: nil, x: 0, mode: 0) else { continue }
            note(seat, "hraje \(cards[trick.card].name) v boji")
            resolveStack()
        }
    }
}
