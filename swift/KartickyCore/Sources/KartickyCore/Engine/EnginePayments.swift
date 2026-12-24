import Foundation

// Kolik many hráč má, co kouzlo stojí a čím se zaplatí.

extension EngineGame {
    // MARK: - Mana

    func availableMana(_ seat: Int, excluding sourceID: Int? = nil) -> [ManaAvailable] {
        var units: [ManaAvailable] = []
        for (index, mask) in players[seat].floating.enumerated() {
            units.append(ManaAvailable(mask: mask, source: -1 - index))
        }
        for (index, permanent) in battlefield.enumerated()
        where permanent.controller == seat && permanent.id != sourceID && !permanent.tapped {
            if permanent.isCreature && !permanent.canAct { continue }
            // Bez vlastních schopností (Imprisoned in the Moon) jen mana, kterou dává aura.
            for mask in permanent.mana.isEmpty || permanent.abilitiesLost ? permanent.bonusMana : permanent.mana {
                units.append(ManaAvailable(mask: mask, source: index))
            }
        }
        return units
    }

    /// Náklad kouzla po slevách z permanentů hráče (snižuje se jen obecná mana).
    func spellCost(_ seat: Int, _ card: Int, fromHand: Bool, convoke: Bool = true) -> EngineCost {
        var cost = cards[card].cost
        if cards[card].freeWithCommander, battlefield.contains(where: { $0.controller == seat && $0.commanderSlot != nil }) {
            return EngineCost()
        }
        guard cost.generic > 0 else { return cost }
        cost.generic = max(0, cost.generic - selfReduction(seat, cards[card]))
        for permanent in battlefield where permanent.controller == seat {
            for reduction in cards[permanent.card].costReductions where reduction.applies(to: cards[card], fromHand: fromHand) {
                cost.generic = max(0, cost.generic - reduction.amount)
            }
        }
        if convoke && cards[card].convoke { cost.generic -= min(cost.generic, convokers(seat).count) }
        return cost
    }

    /// Bytosti, které můžou zaplatit za kouzlo s convoke: odklepnuté, které nedávají manu, od nejslabší.
    func convokers(_ seat: Int) -> [Int] {
        battlefield.filter { $0.controller == seat && $0.isCreature && !$0.tapped && $0.mana.isEmpty }
            .sorted { threat($0) < threat($1) }.map(\.id)
    }

    /// Co klon zkopíruje: nejsilnější vhodný permanent (bez legend vlastního hráče, aby neumřely pravidlem legend).
    func cloneTarget(_ seat: Int, _ source: CloneSource) -> Permanent? {
        battlefield.filter { permanent in
            if cards[permanent.card].legendary && permanent.controller == seat { return false }
            switch source {
            case .creature: return permanent.isCreature
            case .opponentCreature: return permanent.isCreature && permanent.controller != seat
            case .ownCreature: return permanent.isCreature && permanent.controller == seat
            case .artifactOrCreature: return permanent.isCreature || permanent.types.contains(.artifact)
            case .artifact: return permanent.types.contains(.artifact)
            }
        }.max { threat($0) < threat($1) }
    }

    func canPay(_ seat: Int, _ cost: EngineCost, extra: Int = 0, excluding sourceID: Int? = nil) -> Bool {
        enginePayment(cost, extra: extra, units: availableMana(seat, excluding: sourceID)) != nil
    }

    @discardableResult
    func pay(_ seat: Int, _ cost: EngineCost, extra: Int = 0, excluding sourceID: Int? = nil) -> Bool {
        let units = availableMana(seat, excluding: sourceID)
        guard let used = enginePayment(cost, extra: extra, units: units) else { return false }
        var usedUnits = [Bool](repeating: false, count: units.count)
        var tappedSources = Set<Int>()
        for unit in used {
            usedUnits[unit] = true
            if units[unit].source >= 0 { tappedSources.insert(units[unit].source) }
        }
        var floating: [ManaMask] = []
        for (index, unit) in units.enumerated() where !usedUnits[index] {
            // Zbytek ze zásoby zůstává; z klepnutého zdroje s víc jednotkami (Sol Ring) přebytek do zásoby.
            if unit.source < 0 || tappedSources.contains(unit.source) { floating.append(unit.mask) }
        }
        players[seat].floating = floating
        var sacrificed: [Int] = []
        for source in tappedSources {
            battlefield[source].tapped = true
            if battlefield[source].sacForMana { sacrificed.append(battlefield[source].id) }
        }
        for id in sacrificed { sacrifice(id) }
        players[seat].manaSpent += used.count
        return true
    }

    /// Karta, kterou engine nehraje celou, právě ovlivňuje hru: zapíše se k hráči a do záznamu i s důvodem.
    func touch(_ seat: Int, _ card: Int) {
        let model = cards[card]
        guard model.support != .full, players[seat].unsupported.insert(card).inserted else { return }
        let reason = model.unread.first.map { "nehraje: „\($0.prefix(120))“" } ?? "karta nemá efekt, kterému by engine rozuměl"
        note(seat, "⚠︎ \(model.name) \(model.support == .none ? "v simulaci nic nedělá" : "hraje jen zčásti"), \(reason)")
    }
}
