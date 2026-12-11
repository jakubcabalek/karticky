import Foundation

// Herní část akcí pro karty z fronty „K dořešení“ (101–250): oběti, pokládání žetonů, slevy na kartu samu
// a efekty, které mají vlastní pravidla. Odděleně od `EngineGame.swift`, aby se dávky netloukly v diffu.

extension EngineGame {
    /// Obětování: spustí „whenever you sacrifice …“ a permanent jde do hřbitova (žeton tam na chvíli taky, pravidlo 111.7).
    func sacrifice(_ id: Int) {
        guard let permanent = battlefield.first(where: { $0.id == id }) else { return }
        watch(.sacrificed, permanent)
        remove(id, to: .graveyard)
    }

    /// Na bytost se položilo `count` žetonů +1/+1: „whenever a +1/+1 counter is put on ~“ (za každý žeton)
    /// a „whenever one or more +1/+1 counters are put on another creature you control“ (jednou).
    func countersPut(on permanent: Permanent, _ count: Int) {
        guard count > 0 else { return }
        if let effects = cards[permanent.card].triggers[.counterOnSelf] {
            for _ in 0..<min(count, 10) { push(effects, controller: permanent.controller, source: permanent.id) }
        }
        for other in battlefield where other.controller == permanent.controller && other.id != permanent.id {
            if let effects = cards[other.card].triggers[.countersOnOther] { push(effects, controller: other.controller, source: other.id) }
        }
    }

    /// Sleva na kartu samu (Octavia: {8} při osmi instantech a sorcery ve hřbitově; Metalwork Colossus: o hodnotu artefaktů).
    func selfReduction(_ seat: Int, _ card: EngineCard) -> Int {
        switch card.selfReduction {
        case .none: return 0
        case .fixed(let amount, let what, let atLeast)?: return count(what, for: seat) >= atLeast ? amount : 0
        case .counted(let what)?: return count(what, for: seat)
        }
    }

    /// Klepnuté permanenty, které jde odklepnout jako náklad (od nejslabšího).
    func tappedCandidates(_ filter: PermanentFilter, seat: Int, source: Permanent?) -> [Permanent] {
        battlefield.filter { permanent in
            permanent.controller == seat && permanent.tapped && permanent.id != source?.id && matches(filter, permanent)
        }.sorted { threat($0) < threat($1) }
    }

    func applyQueue(_ effect: Effect, controller: Int, source: Int?) {
        switch effect {
        case .untapCountered:
            for index in battlefield.indices where battlefield[index].controller == controller
                && battlefield[index].isCreature && battlefield[index].counters > 0 {
                battlefield[index].tapped = false
            }
        case .raiseTribe(let subtype):
            let graveyard = players[controller].graveyard
            let options = graveyard.indices.filter { cards[graveyard[$0]].isCreature && cards[graveyard[$0]].isType(subtype) }
            guard let best = options.max(by: { cards[graveyard[$0]].manaValue < cards[graveyard[$1]].manaValue }) else { return }
            let card = players[controller].graveyard.remove(at: best)
            enter(card, controller: controller)
        case .chargeSelf(let count):
            if let source, let index = index(of: source) { battlefield[index].counters += count }
        case .manaFromCounters:
            guard let source, let index = index(of: source) else { return }
            let count = max(0, battlefield[index].counters)
            battlefield[index].counters = 0
            players[controller].floating += Array(repeating: ManaBit.anyColor, count: min(count, 20))
        case .winGame:
            for seat in opponents(of: controller) { eliminate(seat, .combo) }
        case .opponentsDrawYouMatch:
            var drawn = 0
            for seat in opponents(of: controller) {
                let before = players[seat].hand.count
                draw(seat, 1)
                drawn += players[seat].hand.count - before
            }
            draw(controller, drawn)
        case .raiseMilled(let types):
            var best: (seat: Int, card: Int)?
            for seat in opponents(of: controller) {
                for card in players[seat].milledThisTurn where players[seat].graveyard.contains(card) && !types.isDisjoint(with: cards[card].types) {
                    if best == nil || cards[card].manaValue > cards[best!.card].manaValue { best = (seat, card) }
                }
            }
            guard let best, let position = players[best.seat].graveyard.lastIndex(of: best.card) else { return }
            players[best.seat].graveyard.remove(at: position)
            enter(best.card, controller: controller, owner: best.seat)
        case .revealUntilLand:
            var revealed: [Int] = []
            while let card = players[controller].library.popLast() {
                if cards[card].isLand {
                    enter(card, controller: controller, tapped: true)
                    break
                }
                revealed.append(card)
            }
            players[controller].library.insert(contentsOf: revealed.shuffled(using: &random), at: 0)
        case .setBase(let size):
            let mine = battlefield.indices.filter { battlefield[$0].controller == controller && battlefield[$0].isCreature && battlefield[$0].canAct }
            guard let index = mine.max(by: { size - battlefield[$0].basePower < size - battlefield[$1].basePower }) else { return }
            battlefield[index].tempPower += max(0, size - battlefield[index].basePower)
            battlefield[index].tempToughness += max(0, size - battlefield[index].baseToughness)
        default:
            break
        }
    }
}
