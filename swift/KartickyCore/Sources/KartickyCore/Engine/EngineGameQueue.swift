import Foundation

// Herní část akcí pro karty z fronty „K dořešení“ (101–250): oběti, pokládání žetonů, slevy na kartu samu
// a efekty, které mají vlastní pravidla. Odděleně od `EngineGame.swift`, aby se dávky netloukly v diffu.

extension EngineGame {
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
        case .blinkOwn(let except):
            // „You may“: AI bliká jen bytost, které návrat něco dá (spouštěč příchodu, zranění, −1/−1 žetony).
            let candidates = battlefield.filter { permanent in
                permanent.controller == controller && permanent.isCreature && !permanent.has(.shroud) && permanent.commanderSlot == nil
                    && except.map { !cards[permanent.card].isType($0) } ?? true
                    && (cards[permanent.card].triggers[.etb] != nil || permanent.damage > 0 || permanent.counters < 0)
            }
            guard let pick = candidates.max(by: { threat($0) < threat($1) }) else { return }
            remove(pick.id, to: .exile)
            // Žeton v exilu zaniká (CR 111.7); karta se vrací jako nový objekt (CR 400.7).
            if !pick.isToken { enter(pick.printed ?? pick.card, controller: controller, owner: pick.owner) }
        case .exileUntilEndStep:
            // Odstraní soupeřova nejlepšího blokujícího na tenhle boj; vrátí se majiteli na začátku dalšího end stepu.
            let candidates = battlefield.filter { permanent in
                permanent.controller != controller && permanent.isCreature && permanent.id != source && permanent.commanderSlot == nil
                    && targetable(permanent, by: controller)
            }
            guard let pick = candidates.max(by: { threat($0) < threat($1) }) else { return }
            payWard(controller, pick.id)
            remove(pick.id, to: .exile)
            if !pick.isToken { delayedReturns.append(DelayedReturn(card: pick.printed ?? pick.card, seat: pick.owner)) }
        case .ifActiveHasMore(let what, let effects):
            // Intervening if (CR 603.4): podmínka platí i při vyhodnocení.
            guard active != controller, count(what, for: active) > count(what, for: controller) else { return }
            apply(effects, controller: controller, source: source, x: 0)
        case .fetchBasic(let subtype, let tapped):
            if let position = players[controller].library.lastIndex(where: { cards[$0].basic && cards[$0].isType(subtype) }) {
                enter(players[controller].library.remove(at: position), controller: controller, tapped: tapped)
            }
            players[controller].library.shuffle(using: &random)
        case .bounceLandOrSacrifice(let subtype):
            // Vrátit odklepnutou zemi (i zdroj sám, když má ten podtyp) je vždy lepší než přijít o zdroj.
            let lands = battlefield.filter {
                $0.controller == controller && !$0.tapped && $0.types.contains(.land) && cards[$0.card].isType(subtype)
            }
            if let land = lands.min(by: { ($0.id == source ? 1 : 0, threat($0)) < ($1.id == source ? 1 : 0, threat($1)) }) {
                remove(land.id, to: .hand)
            } else if let source, index(of: source) != nil {
                sacrifice(source)
            }
        case .minusCounterNonColor(let color):
            for index in battlefield.indices where battlefield[index].isCreature && cards[battlefield[index].card].colors & color == 0 {
                battlefield[index].counters -= 1
            }
        case .doubleStrikeDistinctPowers:
            // Z každé síly jedna vlastní bytost: přednostně útočící, pak ta nejcennější.
            let mine = battlefield.filter { $0.controller == controller && $0.isCreature && $0.power > 0 }
            for power in Set(mine.map(\.power)) {
                let group = mine.filter { $0.power == power }
                guard let pick = group.max(by: { ($0.attacking != nil ? 1 : 0, threat($0)) < ($1.attacking != nil ? 1 : 0, threat($1)) }),
                      let index = index(of: pick.id) else { continue }
                battlefield[index].tempKeywords.insert(.doubleStrike)
            }
        case .menaceToAttackersOfOpponents:
            for index in battlefield.indices {
                guard let defender = battlefield[index].attacking, defender != controller else { continue }
                battlefield[index].tempKeywords.insert(.menace)
            }
        case .edictLostLifeGreatestPower:
            for seat in opponents(of: controller) where players[seat].lostLifeThisTurn {
                let creatures = battlefield.filter { $0.controller == seat && $0.isCreature }
                guard let top = creatures.map(\.power).max() else { continue }
                // Mezi stejně silnými vybírá obětovaného jeho ovladatel: tu nejméně cennou.
                if let pick = creatures.filter({ $0.power == top }).min(by: { threat($0) < threat($1) }) { sacrifice(pick.id) }
            }
        default:
            break
        }
    }

    /// Počty z fronty: permanenty podle filtru, největší a celková síla, oddanost.
    func queueCount(_ what: Count, for seat: Int) -> Int {
        let creatures = battlefield.filter { $0.controller == seat && $0.isCreature }
        switch what {
        case .permanents(let filter): return battlefield.filter { $0.controller == seat && matches(filter, $0) }.count
        case .opponentPermanents(let filter):
            return battlefield.filter { $0.controller != seat && players[$0.controller].alive && matches(filter, $0) }.count
        case .allPermanents(let filter): return battlefield.filter { matches(filter, $0) }.count
        case .greatestPower: return max(0, creatures.map(\.power).max() ?? 0)
        case .greatestToughness: return max(0, creatures.map(\.toughness).max() ?? 0)
        case .totalPower(let flyingOnly):
            return creatures.filter { !flyingOnly || $0.has(.flying) }.reduce(0) { $0 + max(0, $1.power) }
        case .totalToughness: return creatures.reduce(0) { $0 + max(0, $1.toughness) }
        case .devotion(let color):
            return battlefield.filter { $0.controller == seat }.reduce(0) { total, permanent in
                total + cards[permanent.card].cost.colored.filter { $0 & color != 0 }.count
            }
        default: return 0
        }
    }

    /// Platí podmínka („you control another artifact“, „you've cast a noncreature spell this turn“…) pro zdroj?
    func conditionHolds(_ condition: Anthem, source: Permanent) -> Bool {
        let seat = source.controller
        if condition.untappedOnly && source.tapped { return false }
        if let what = condition.minCount {
            var have = count(what, for: seat)
            if condition.minCountOthers, case .permanents(let filter) = what, matches(filter, source) { have -= 1 }
            if have < condition.minCountValue { return false }
        }
        if let casts = condition.minNoncreatureCasts, players[seat].noncreatureCastThisTurn < casts { return false }
        if condition.yourTurnOnly && active != seat { return false }
        return true
    }

    /// „~ can't attack unless …“ a „~ can't attack or block.“: přepočítá se s ostatními statiky.
    func refreshAttackLocks() {
        for index in battlefield.indices {
            let model = cards[battlefield[index].card]
            if model.cantAttackOrBlock { battlefield[index].pacified = true }
            if let condition = model.attackUnless, !conditionHolds(condition, source: battlefield[index]) {
                battlefield[index].attackLocked = true
            }
        }
    }

    /// Je zdroj vybavený / očarovaný / monstrózní?
    func sourceIs(_ state: SourceState, _ permanent: Permanent) -> Bool {
        switch state {
        case .equipped: battlefield.contains { $0.attachedTo == permanent.id && cards[$0.card].attach?.equip != nil }
        case .enchanted: battlefield.contains { $0.attachedTo == permanent.id && cards[$0.card].isAura }
        case .monstrous: permanent.monstrous
        }
    }

    /// Typ bytosti, který AI zvolí: nejčastější podtyp bytostí v jeho knihovně, ruce a na bojišti.
    func favoriteCreatureType(_ seat: Int) -> String? {
        var tally: [String: Int] = [:]
        let owned = players[seat].library + players[seat].hand + battlefield.filter { $0.controller == seat }.map(\.card)
        for card in owned where cards[card].isCreature {
            for subtype in cards[card].subtypes { tally[subtype, default: 0] += 1 }
        }
        return tally.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    /// „At the beginning of each opponent's end step“: spouštěče ostatních hráčů na konci tahu `seat`.
    /// Spouštěč s podmínkou „if that player controls more …“ se spustí jen, když platí (CR 603.4).
    func opponentEndStep(_ seat: Int) {
        for permanent in battlefield where permanent.controller != seat && players[permanent.controller].alive {
            guard let effects = cards[permanent.card].triggers[.opponentEndStep] else { continue }
            let live = effects.filter { effect in
                if case .ifActiveHasMore(let what, _) = effect { return count(what, for: seat) > count(what, for: permanent.controller) }
                return true
            }
            if !live.isEmpty { push(live, controller: permanent.controller, source: permanent.id) }
        }
    }
}
