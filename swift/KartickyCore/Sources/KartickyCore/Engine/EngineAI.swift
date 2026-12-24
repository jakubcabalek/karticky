import Foundation

// AI hráčů: stejná pro všechny u stolu, takže se balíčky porovnávají férově. Je to solidní,
// ale ne profesionální hráč: hraje země a kouzla po křivce (ramp a lízání napřed), odstraňuje
// největší hrozby, ruší důležitá kouzla, útočí, když je útok bezpečný nebo smrtící, a blokuje
// výhodně nebo aby přežil. Před důležitými rozhodnutími si zkusmo dohraje možnosti dopředu
// (EngineLookahead.swift). Neblafuje.

extension EngineGame {
    /// Od jaké hodnoty hrozby stojí permanent za odstranění.
    static let removalThreshold = 3.5

    // MARK: - Odhady

    /// Jak nebezpečný je permanent (pro odstraňování, výměny v boji a oběti).
    func threat(_ permanent: Permanent) -> Double {
        let model = cards[permanent.card]
        var value = model.value
        if permanent.isCreature {
            let keywords = permanent.keywords
            value += Double(max(0, permanent.power)) + 0.3 * Double(max(0, permanent.toughness))
            if keywords.contains(.flying) { value += 0.5 }
            if keywords.contains(.deathtouch) { value += 0.5 }
            if keywords.contains(.lifelink) { value += 0.5 }
            if keywords.contains(.trample) { value += 0.3 }
            if keywords.contains(.doubleStrike) { value += Double(max(0, permanent.power)) }
            if keywords.contains(.infect) { value += 2 }
            if keywords.contains(.unblockable) { value += 1 }
        } else if permanent.types.contains(.land) {
            value = 0.5 + 0.2 * Double(permanent.mana.count)
        } else {
            value += 0.4 * Double(model.manaValue) + 0.5 * Double(permanent.mana.count)
        }
        if permanent.commanderSlot != nil { value += 2 }
        if isRingBearer(permanent) { value += Double(players[permanent.controller].ringLevel) }
        if players[permanent.controller].combos.contains(where: { $0.contains(permanent.card) }) { value += 6 }
        if permanent.pacified { value *= 0.2 }
        return value
    }

    /// Jak nebezpečný je hráč: síla na stole, karty v ruce a mana.
    func playerThreat(_ seat: Int) -> Double {
        var value = 0.5 * Double(players[seat].hand.count)
        for permanent in battlefield where permanent.controller == seat {
            if permanent.isCreature { value += Double(max(0, permanent.power)) }
            value += cards[permanent.card].value + 0.3 * Double(permanent.mana.count)
        }
        return value
    }

    /// Na koho mířit: kdo je na dostřel (10 životů a míň), jinak nejsilnější hráč.
    func preferredOpponent(_ seat: Int) -> Int? {
        let others = opponents(of: seat)
        if let weak = others.filter({ players[$0].life <= 10 }).min(by: { players[$0].life < players[$1].life }) { return weak }
        return others.max { lhs, rhs in
            let left = playerThreat(lhs), right = playerThreat(rhs)
            return left != right ? left < right : lhs > rhs
        }
    }

    /// Nositel prstenu hráče, který ho ovládá, s prstenem aspoň na dané úrovni.
    func isRingBearer(_ permanent: Permanent, level: Int = 1) -> Bool {
        players[permanent.controller].ringBearer == permanent.id && players[permanent.controller].ringLevel >= level
    }

    /// Jde na permanent zamířit soupeřovým efektem? Ward s manou jen když na něj soupeř má (a při vyhodnocení
    /// ji zaplatí), ward s jiným nákladem (obětování, životy) AI neplatí a míří jinam.
    func targetable(_ permanent: Permanent, by seat: Int) -> Bool {
        if permanent.emblem { return false }
        if permanent.has(.hexproof) || permanent.has(.shroud) { return false }
        if permanent.protection & resolvingColors != 0 { return false }
        switch wardOf(permanent) {
        case nil: return true
        case .other: return false
        case .mana(let cost): return availableMana(seat).count >= cost
        }
    }

    /// Ward permanentu: vlastní plus propůjčený (každá instance se platí zvlášť, CR 702.21).
    func wardOf(_ permanent: Permanent) -> Ward? {
        switch (cards[permanent.card].ward, permanent.bonusWard) {
        case (.other, _): return .other
        case (.mana(let own), let bonus): return .mana(own + bonus)
        case (nil, 0): return nil
        case (nil, let bonus): return .mana(bonus)
        }
    }

    /// Při vyhodnocení efektu: zaplatí ward vybraného cíle.
    func payWard(_ seat: Int, _ id: Int?) {
        guard resolvingEffects > 0, let id, let permanent = battlefield.first(where: { $0.id == id }),
              case .mana(let cost) = wardOf(permanent) else { return }
        pay(seat, EngineCost(generic: cost))
    }

    /// Nejnebezpečnější cizí permanent, na který efekt může mířit.
    /// Koho bliknout: soupeřův žeton (zmizí), jinak vlastní permanent s užitečným příchodem (ETB znovu).
    func flickerTargets(_ seat: Int, _ flicker: Flicker, source: Int?) -> [(id: Int, value: Double)] {
        guard let filter = flicker.filter else {
            guard let source, let permanent = battlefield.first(where: { $0.id == source }) else { return [] }
            return [(source, max(1, etbValue(permanent, seat: seat)))]
        }
        var options: [(id: Int, value: Double)] = []
        for permanent in battlefield where permanent.id != source && matches(filter, permanent) {
            if permanent.controller == seat {
                guard permanent.commanderSlot == nil, !permanent.isToken else { continue }
                // Návrat něco dá: spouštěč příchodu, nebo zbavení zranění a −1/−1 žetonů (nový objekt, CR 400.7).
                var value = etbValue(permanent, seat: seat)
                if permanent.isCreature && (permanent.damage > 0 || permanent.counters < 0) { value += 10 + Double(permanent.damage) }
                if value > 0 { options.append((permanent.id, value)) }
            } else if !flicker.own, permanent.commanderSlot == nil, targetable(permanent, by: seat) {
                // Soupeřův žeton zmizí; jeho karta zmizí do konce tahu (blokující v tomhle boji).
                if permanent.isToken {
                    options.append((permanent.id, 40 + threat(permanent)))
                } else if flicker.delayed && permanent.isCreature {
                    options.append((permanent.id, 20 + threat(permanent)))
                }
            }
        }
        return Array(options.sorted { $0.value > $1.value }.prefix(flicker.count))
    }

    /// Kolik stojí za to, když permanent přijde na bojiště znovu (jeho spouštěče příchodu).
    private func etbValue(_ permanent: Permanent, seat: Int) -> Double {
        guard let effects = cards[permanent.printed ?? permanent.card].triggers[.etb], !effects.isEmpty else { return 0 }
        // Dvě bytosti, které při příchodu blikají jedna druhou, by se oceňovaly navzájem donekonečna.
        guard flickerDepth < 2 else { return 0 }
        flickerDepth += 1
        defer { flickerDepth -= 1 }
        return score(effects, seat: seat, x: 0, precombat: true) ?? 0
    }

    func bestTarget(_ seat: Int, filter: PermFilter, destroy: Bool) -> Int? {
        var best: (id: Int, value: Double)?
        for permanent in battlefield where permanent.controller != seat && matches(filter, permanent) && targetable(permanent, by: seat) {
            if destroy && permanent.has(.indestructible) { continue }
            if !allowedByFocus(permanent) { continue }
            let value = threat(permanent) + 0.02 * playerThreat(permanent.controller)
            if best == nil || value > best!.value { best = (permanent.id, value) }
        }
        var chosen = best?.id
        if pilot != nil, resolvingEffects > 0 {
            let candidates = battlefield.filter { permanent in
                permanent.controller != seat && matches(filter, permanent) && targetable(permanent, by: seat)
                    && !(destroy && permanent.has(.indestructible))
            }
            chosen = pilotChooseTarget(seat, candidates: candidates, ai: chosen, damage: nil)
        }
        payWard(seat, chosen)
        return chosen
    }

    /// Jen odhad (nic neplatí, ani ward).
    func bestTargetThreat(_ seat: Int, filter: PermFilter, destroy: Bool) -> Double {
        let resolving = resolvingEffects
        resolvingEffects = 0
        defer { resolvingEffects = resolving }
        return bestTarget(seat, filter: filter, destroy: destroy).flatMap { id in battlefield.first { $0.id == id } }.map(threat) ?? 0
    }

    /// Nejnebezpečnější cizí bytost, kterou dané zranění (nebo −X/−X) zabije.
    func bestKill(
        _ seat: Int, filter: PermFilter, damage: Int, minimumThreat: Double = 0, toughnessOnly: Bool = false,
        deathtouch: Bool = false
    ) -> Int? {
        var best: (id: Int, value: Double)?
        for permanent in battlefield
        where permanent.controller != seat && permanent.isCreature && matches(filter, permanent) && targetable(permanent, by: seat) {
            if !toughnessOnly && permanent.has(.indestructible) { continue }
            if !allowedByFocus(permanent) { continue }
            let left = permanent.toughness - (toughnessOnly ? 0 : permanent.damage)
            guard damage >= left || (deathtouch && damage > 0) else { continue }
            let value = threat(permanent)
            if value >= minimumThreat, best == nil || value > best!.value { best = (permanent.id, value) }
        }
        var chosen = best?.id
        if pilot != nil, resolvingEffects > 0 {
            let candidates = battlefield.filter { permanent in
                permanent.controller != seat && permanent.isCreature && matches(filter, permanent) && targetable(permanent, by: seat)
            }
            chosen = pilotChooseTarget(seat, candidates: candidates, ai: chosen, damage: deathtouch ? nil : damage)
        }
        payWard(seat, chosen)
        return chosen
    }

    /// Soupeřův planeswalker, kterého zranění sundá („any target“ míří i na planeswalkery, CR 115.4).
    /// Planeswalker přidává hodnotu každý tah, proto má k hrozbě příplatek.
    func bestPlaneswalkerKill(_ seat: Int, damage: Int) -> (id: Int, value: Double)? {
        var best: (id: Int, value: Double)?
        for permanent in battlefield
        where permanent.controller != seat && permanent.types.contains(.planeswalker) && !permanent.isCreature
            && permanent.loyalty <= damage && targetable(permanent, by: seat) {
            let value = threat(permanent) + 2
            if best == nil || value > best!.value { best = (permanent.id, value) }
        }
        return best
    }

    /// Hodnota bytostí hráče na stole (pro rozhodnutí o plošném ničení).
    /// Extinction Event: parita, která soupeři vezme o nejvíc víc než mně.
    func bestParity(_ seat: Int) -> (parity: Int, gain: Double) {
        let options = [0, 1].map { parity -> (Int, Double) in
            var filter = PermFilter(types: .creature)
            filter.manaValueParity = parity
            let theirs = opponents(of: seat).map { boardValue($0, filter: filter) }.max() ?? 0
            return (parity, theirs - boardValue(seat, filter: filter))
        }
        let best = options.max { $0.1 < $1.1 }!
        return (best.0, best.1)
    }

    func boardValue(_ seat: Int, filter: PermFilter) -> Double {
        battlefield.filter { $0.controller == seat && matches(filter, $0) && !$0.types.contains(.land) }
            .reduce(0) { $0 + threat($1) }
    }

    /// Kterou kartu z knihovny najít: chybějící kus kombinace, jinak nejsilnější kartu, na kterou brzy bude mana.
    func tutorChoice(_ seat: Int, types: CardTypes, permanentOnly: Bool) -> Int? {
        let lands = battlefield.filter { $0.controller == seat && !$0.mana.isEmpty }.count
        var best: (index: Int, value: Double)?
        for (index, card) in players[seat].library.enumerated() {
            let model = cards[card]
            if !types.isEmpty && types.isDisjoint(with: model.types) { continue }
            if types.isEmpty && model.isLand { continue }
            if permanentOnly && !model.isPermanent { continue }
            var value = model.value + Double(min(model.manaValue, lands + 2))
            if model.manaValue > lands + 2 { value -= Double(model.manaValue - lands - 2) }
            if players[seat].combos.contains(where: { $0.contains(card) }) { value += 100 }
            if model.support == .none { value -= 5 }
            if best == nil || value > best!.value { best = (index, value) }
        }
        return best?.index
    }

    func graveyardChoice(_ seats: [Int], types: CardTypes, permanentOnly: Bool, filter: PermanentFilter? = nil) -> (seat: Int, index: Int)? {
        var best: (seat: Int, index: Int, value: Double)?
        for seat in seats {
            for (index, card) in players[seat].graveyard.enumerated() {
                let model = cards[card]
                if !types.isEmpty && types.isDisjoint(with: model.types) { continue }
                if permanentOnly && !model.isPermanent { continue }
                if let filter, !cardMatches(filter, model) { continue }
                if model.isLand && !types.contains(.land) { continue }
                let value = model.value + Double(model.manaValue) + Double(model.power)
                if best == nil || value > best!.value { best = (seat, index, value) }
            }
        }
        return best.map { ($0.seat, $0.index) }
    }

    /// Karta mimo bojiště (ve hřbitově) odpovídá filtru z `graveyardFilter`?
    func cardMatches(_ filter: PermanentFilter, _ model: EngineCard) -> Bool {
        if filter.any {
            let typeHit = !filter.types.isDisjoint(with: model.types)
            let subtypeHit = filter.subtypes.contains(where: model.isType)
            if !(filter.types.isEmpty && filter.subtypes.isEmpty) && !typeHit && !subtypeHit { return false }
        } else if !filter.subtypes.allSatisfy(model.isType) {
            return false
        }
        if !filter.excludedTypes.isDisjoint(with: model.types) { return false }
        if filter.excludedSubtypes.contains(where: model.isType) { return false }
        if filter.legendary && !model.legendary { return false }
        if filter.nonlegendary && model.legendary { return false }
        if filter.basic && !model.basic { return false }
        if filter.colors != 0 && model.colors & filter.colors == 0 { return false }
        if let maximum = filter.maxValue, model.manaValue > maximum { return false }
        if let maximum = filter.maxPower, !model.isCreature || model.power > maximum { return false }
        if !filter.keywords.isEmpty && !model.keywords.isSuperset(of: filter.keywords) { return false }
        return true
    }

    /// Ke komu připojit auru: nepřátelskou na největší hrozbu, vlastní na nejlepší bytost.
    func auraHost(for model: EngineCard, controller: Int) -> Int? {
        guard let attach = model.attach else { return nil }
        if let aimed = aimedHost() { return aimed }
        if attach.hostile { return bestTarget(controller, filter: .creature, destroy: false) }
        return battlefield.filter { $0.controller == controller && $0.isCreature }.max { threat($0) < threat($1) }?.id
    }
}
