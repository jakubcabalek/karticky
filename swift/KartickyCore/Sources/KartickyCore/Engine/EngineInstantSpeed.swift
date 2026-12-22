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
            case .damage(_, .creature), .damage(_, .any): true
            default: false
            }
        }
    }

    /// Mana, kterou si hráč nechá na držené odstranění (nejlevnější z ruky), když mu zbyde aspoň na dvě další many.
    func responseReserve(_ seat: Int, available: Int) -> Int {
        let costs = players[seat].hand.filter { heldForResponse(cards[$0]) }.map { spellCost(seat, $0, fromHand: true).total }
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

    /// Obránci před blokováním: odstranění na útočníky.
    func respondToAttack(_ attacker: Int) {
        for defender in opponents(of: attacker) where battlefield.contains(where: { $0.attacking == defender }) {
            castHeldRemoval(defender, attackersOn: defender)
        }
    }

    /// Na konci tahu soupeře ostatní hráči zahrají, co drželi.
    func respondAtEndOfTurn() {
        for seat in players.indices where seat != active && players[seat].alive {
            castHeldRemoval(seat)
        }
    }

    /// Při `removalFocus` míří odstranění jen na bytosti útočící na toho hráče.
    func allowedByFocus(_ permanent: Permanent) -> Bool {
        guard let focus = removalFocus else { return true }
        return permanent.attacking == focus
    }
}
