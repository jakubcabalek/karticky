import Foundation

// Nemanové náklady: co obětovat, zahodit nebo klepnout a kdy se to vyplatí.

extension EngineGame {
    // MARK: - Nemanové náklady

    /// Kandidáti na obětování / tapnutí pro náklad: nejméně cenné nejdřív.
    private func costCandidates(_ filter: PermanentFilter, seat: Int, source: Permanent?, untapped: Bool) -> [Permanent] {
        battlefield.filter { permanent in
            permanent.controller == seat && (!filter.other || permanent.id != source?.id)
                && (!untapped || (!permanent.tapped && permanent.id != source?.id))
                && matches(filter, permanent)
        }.sorted { threat($0) < threat($1) }
    }

    /// Kolik bodů skóre náklad stojí; `nil` = teď ho nejde (nebo nemá smysl) zaplatit.
    /// `source` je permanent se schopností, u kouzla `nil` (`inHand` = kouzlo je ještě v ruce).
    func extraPenalty(_ extra: [ExtraCost], seat: Int, source: Permanent?, inHand: Bool = false) -> Double? {
        var penalty = 0.0
        for cost in extra {
            switch cost {
            case let .sacrifice(filter, count):
                let victims = costCandidates(filter, seat: seat, source: source, untapped: false).prefix(count)
                guard victims.count == count else { return nil }
                penalty += victims.reduce(0) { $0 + 8 + 4 * threat($1) }
            case .discard(let count):
                guard players[seat].hand.count - (inHand ? 1 : 0) >= count else { return nil }
                penalty += 20 * Double(count)
            case .discardKind(let types):
                guard players[seat].hand.contains(where: { !cards[$0].types.isDisjoint(with: types) }) else { return nil }
                penalty += types.contains(.land) ? 10 : 20
            case .payLife(let life):
                // Životy podle situace: kolik zbude proti tomu, kolik mi soupeři můžou dát příští kolo.
                let left = players[seat].life - life
                guard left > 0 else { return nil }
                let danger = opponents(of: seat).map { opponent in
                    battlefield.filter { $0.controller == opponent && $0.isCreature }.reduce(0) { $0 + max(0, $1.power) }
                }.max() ?? 0
                penalty += left <= danger ? 40 + 3 * Double(life) : Double(life) * (left <= 2 * danger ? 2 : 1)
            case .payLifeByCommanderColors:
                guard !players[seat].commanders.isEmpty else { return nil }
                let life = players[seat].commanderColorCount
                if life > 0 {
                    guard let value = extraPenalty([.payLife(life)], seat: seat, source: source) else { return nil }
                    penalty += value
                }
            case .removeCounters(let count):
                guard let source, source.counters >= count else { return nil }
                penalty += 8 * Double(count)
            case .exileSelf:
                guard source != nil else { return nil }
            case let .tapUntapped(filter, count):
                guard costCandidates(filter, seat: seat, source: source, untapped: true).count >= count else { return nil }
                penalty += 4 * Double(count)
            case let .untapTapped(filter, count):
                guard tappedCandidates(filter, seat: seat, source: source).count >= count else { return nil }
            case .payEnergy(let count):
                guard players[seat].energy >= count else { return nil }
                penalty += 3 * Double(count)
            case let .exileFromHand(colors, count):
                // Kouzlo samo je v ruce a má tutéž barvu: nepočítá se.
                let pool = players[seat].hand.filter { cards[$0].colors & colors != 0 }.count - (inHand ? 1 : 0)
                guard pool >= count else { return nil }
                penalty += 22 * Double(count)
            case let .removeNamed(name, count):
                guard let source, (source.named[name] ?? 0) >= count else { return nil }
                penalty += 2 * Double(count)
            }
        }
        return penalty
    }

    func payExtra(_ extra: [ExtraCost], seat: Int, source: Int?) {
        let permanent = source.flatMap { id in battlefield.first { $0.id == id } }
        for cost in extra {
            switch cost {
            case let .sacrifice(filter, count):
                let victims = costCandidates(filter, seat: seat, source: permanent, untapped: false).prefix(count).map(\.id)
                for id in victims { sacrifice(id) }
            case .discard(let count):
                discard(seat, count)
            case .discardKind(let types):
                // Nejlevnější karta daného typu.
                let hand = players[seat].hand
                if let pick = hand.indices.filter({ !cards[hand[$0]].types.isDisjoint(with: types) })
                    .min(by: { cards[hand[$0]].manaValue < cards[hand[$1]].manaValue }) {
                    players[seat].graveyard.append(players[seat].hand.remove(at: pick))
                    discarded(seat)
                }
            case .payLife(let life):
                loseLife(seat, life, cause: .lifeLoss)
            case .payLifeByCommanderColors:
                loseLife(seat, players[seat].commanderColorCount, cause: .lifeLoss)
            case .removeCounters(let count):
                if let source, let index = index(of: source) { battlefield[index].counters -= count }
                refreshStatics()
            case .exileSelf:
                break
            case let .tapUntapped(filter, count):
                for victim in costCandidates(filter, seat: seat, source: permanent, untapped: true).prefix(count) {
                    if let index = index(of: victim.id) { battlefield[index].tapped = true }
                    watch(.becomesTapped, victim)
                }
            case let .untapTapped(filter, count):
                for victim in tappedCandidates(filter, seat: seat, source: permanent).prefix(count) {
                    if let index = index(of: victim.id) { battlefield[index].tapped = false }
                }
            case .payEnergy(let count):
                players[seat].energy -= count
            case let .exileFromHand(colors, count):
                // Nejlevnější karty dané barvy (kouzlo samo už v ruce není).
                let victims = players[seat].hand.filter { cards[$0].colors & colors != 0 }.sorted { cards[$0].value < cards[$1].value }.prefix(count)
                for victim in victims {
                    if let position = players[seat].hand.firstIndex(of: victim) { players[seat].hand.remove(at: position) }
                }
            case let .removeNamed(name, count):
                if let source, let index = index(of: source) { battlefield[index].named[name, default: 0] -= count }
                refreshStatics()
            }
        }
    }

    /// Volitelná platba v efektu („you may pay {2}. if you do, …“): zaplatí, když se efekt vyplatí a je čím.
    func wantsToPay(_ cost: EngineCost, for effects: [Effect], seat: Int) -> Bool {
        guard canPay(seat, cost), let worth = score(effects, seat: seat, x: 0, precombat: true) else { return false }
        return worth - 3 * Double(cost.total) >= 20
    }
}
