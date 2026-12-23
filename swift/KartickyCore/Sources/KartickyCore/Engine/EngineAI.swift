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

    private func boardValue(_ seat: Int, filter: PermFilter) -> Double {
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

    // MARK: - Protikouzla

    /// Kdo a čím odpoví na kouzlo navrchu zásobníku (`nil` = nikdo).
    /// Kopie vlastního kouzla z ruky (Reverberate, Twincast): když se kouzlo vyplatí zdvojit a na kopii je mana.
    func copyResponse(to item: StackItem) -> (handIndex: Int, mode: Int)? {
        guard let card = item.card, !cards[card].types.isDisjoint(with: [.instant, .sorcery]) else { return nil }
        let seat = item.controller
        // Kopírovací kouzlo samo se nekopíruje (jinak by se AI zacyklila).
        if item.effects.contains(where: { if case .copySpell = $0 { true } else { false } }) { return nil }
        guard let worth = score(item.effects, seat: seat, x: item.x, precombat: true), worth >= 40 else { return nil }
        for (handIndex, candidate) in players[seat].hand.enumerated() {
            let model = cards[candidate]
            guard model.instantSpeed,
                  let mode = model.modes.firstIndex(where: { $0.contains(.copySpell(1, own: true)) || $0.contains(.copySpell(2, own: true)) }),
                  canPay(seat, spellCost(seat, candidate, fromHand: true))
            else { continue }
            return (handIndex, mode)
        }
        return nil
    }

    func counterResponse(to item: StackItem) -> (seat: Int, handIndex: Int, alternative: Bool)? {
        guard let card = item.card else { return nil }
        let spell = cards[card]
        if spell.uncounterable { return nil }
        var seat = item.controller
        for _ in 1..<players.count {
            seat = (seat + 1) % players.count
            guard players[seat].alive, seat != item.controller else { continue }
            guard let (handIndex, alternative) = counterInHand(seat, against: spell, controller: item.controller) else { continue }
            var respond = worthCountering(item, spell: spell, by: seat)
            if pilot != nil { respond = pilotCounter(seat, item: item, handIndex: handIndex, ai: respond) }
            if respond { return (seat, handIndex, alternative) }
            if item.counterTarget == nil {
                note(seat, "má \(cards[players[seat].hand[handIndex]].name), ale na \(spell.name) ho šetří")
            }
        }
        return nil
    }

    private func counterInHand(_ seat: Int, against spell: EngineCard, controller: Int) -> (Int, Bool)? {
        for (index, card) in players[seat].hand.enumerated() {
            guard let spec = cards[card].counter else { continue }
            if !spec.only.isEmpty && spec.only.isDisjoint(with: spell.types) { continue }
            if !spec.except.isDisjoint(with: spell.types) { continue }
            if let price = spec.unlessPays, availableMana(controller).count >= price { continue }
            if canPay(seat, spellCost(seat, card, fromHand: true)) { return (index, false) }
            // Force of Will: alternativní cena, když na manu nestačí (ve svém tahu jen bez podmínky „not your turn“).
            if let alt = cards[card].altCost, !(alt.notYourTurn && seat == active), canPay(seat, alt.cost),
               extraPenalty(alt.extra, seat: seat, source: nil, inHand: true) != nil {
                return (index, true)
            }
        }
        return nil
    }

    private func worthCountering(_ item: StackItem, spell: EngineCard, by seat: Int) -> Bool {
        // Protikouzlo na moje kouzlo: bránit ho.
        if let target = item.counterTarget, let mine = stack.first(where: { $0.uid == target }) {
            return mine.controller == seat
        }
        if item.counterTarget != nil { return false }
        return counterValue(item, spell: spell, by: seat) >= counterThreshold(seat, caster: item.controller)
    }

    /// Jak moc kouzlo stojí za zrušení (porovnává se s `counterThreshold`).
    func counterValue(_ item: StackItem, spell: EngineCard, by seat: Int) -> Double {
        var value = spell.value + 0.8 * Double(spell.manaValue + item.x)
        if spell.isCreature { value += 0.2 * Double(spell.power) }
        if players[item.controller].combos.contains(where: { $0.contains(item.card ?? -1) }) { value += 10 }
        if item.commanderSlot != nil { value += 1.5 }
        for effect in item.effects {
            switch effect {
            case .destroyAll(let filter, _, _), .bounceAll(let filter, _):
                // Plošné ničení vadí tomu, kdo má nejvíc na stole.
                let mine = boardValue(seat, filter: filter)
                if mine >= 8 && opponents(of: seat).allSatisfy({ boardValue($0, filter: filter) <= mine }) { value += 8 }
            case .damageAllCreatures, .weakenAll:
                if boardValue(seat, filter: .creature) >= 10 { value += 5 }
            case .extraTurn, .massReanimate, .livingDeath: value += 6
            case .tutor: value += 2
            default: break
            }
        }
        return value
    }

    /// Jak silné kouzlo musí být, aby si na něj hráč protikouzlo nešetřil. Protikouzlo je vzácné:
    /// drží se na bomby, kombinace, plošné ničení a velitele, ne na první kouzlo, na které je mana.
    func counterThreshold(_ seat: Int, caster: Int) -> Double {
        var threshold = 6.5
        // Víc protikouzel v ruce: jedno si může dovolit utratit dřív.
        let counters = players[seat].hand.filter { cards[$0].counter != nil }.count
        threshold -= 1.0 * Double(min(2, max(0, counters - 1)))
        // U stolu víc hráčů: kouzlo hráče, který není největší hrozbou, nechá řešit ostatní.
        let rivals = opponents(of: seat)
        if rivals.count > 1, let leader = rivals.max(by: { playerThreat($0) < playerThreat($1) }), leader != caster,
           playerThreat(leader) > playerThreat(caster) + 4 {
            threshold += 1.5
        }
        // Málo životů: každá hrozba je vážnější.
        if players[seat].life <= 10 { threshold -= 1.5 }
        return threshold
    }

    // MARK: - Hlavní fáze

    func mainPhase(_ seat: Int, precombat: Bool) {
        playLand(seat)
        if precombat { turnUpFaceDown(seat) }
        var plays = 0
        while !finished && players[seat].alive && plays < 40 {
            plays += 1
            if !castBest(seat, precombat: precombat) { break }
        }
        guard !finished, players[seat].alive else { return }
        suspendCards(seat)
        useGraveyard(seat, precombat: precombat)
        levelClasses(seat)
        useAbilities(seat)
        channelCards(seat)
        if !precombat { cycleCards(seat) }
    }

    /// Schopnosti karet ve hřbitově: co se vyplatí a na co zbývá mana (unearth a encore jen před bojem).
    private func useGraveyard(_ seat: Int, precombat: Bool) {
        var rounds = 0
        while rounds < 6, !finished, players[seat].alive {
            rounds += 1
            var best: (index: Int, ability: GraveyardAbility, score: Double)?
            for (index, card) in players[seat].graveyard.enumerated() {
                for ability in cards[card].graveyardAbilities where canPay(seat, ability.cost) {
                    guard let value = graveyardScore(seat, card: card, ability: ability, precombat: precombat), value >= 25 else { continue }
                    if best == nil || value > best!.score { best = (index, ability, value) }
                }
            }
            guard let best else { return }
            activateFromGraveyard(seat, index: best.index, ability: best.ability)
        }
    }

    func graveyardScore(_ seat: Int, card: Int, ability: GraveyardAbility, precombat: Bool) -> Double? {
        let model = cards[card]
        let body = Double(model.power + model.toughness)
        switch ability.kind {
        case .exileFor(let effects):
            return score(effects, seat: seat, x: 0, precombat: precombat)
        case .unearth:
            return precombat && model.isCreature ? 20 + 3 * Double(model.power) : nil
        case .embalm(let eternalize):
            return model.isPermanent ? 30 + 2 * (eternalize ? 8 : body) : nil
        case .encore:
            return precombat ? 20 + 3 * Double(model.power * opponents(of: seat).count) : nil
        case .scavenge:
            return battlefield.contains { $0.controller == seat && $0.isCreature } ? 20 + 4 * Double(model.power) : nil
        case .returnSelf(let toBattlefield):
            return toBattlefield ? 30 + 2 * body : 25 + Double(model.manaValue)
        }
    }

    // MARK: - Hlasování

    /// Kolik hlasů má hráč: 1 a 1 navíc za každý jeho permanent „while voting, you may vote an additional time“.
    func votes(of seat: Int) -> Int {
        1 + battlefield.filter { $0.controller == seat && cards[$0.card].extraVote }.count
    }

    /// Jak hlasování dopadne: hodnota možností pro toho, kdo hlasuje vyhlásil, hlasy a co se provede kolikrát.
    /// Vyhlašující hlasuje pro to, co je pro něj lepší, soupeři pro to, co je pro něj horší.
    func voteOutcome(_ seat: Int, _ vote: Vote) -> (values: [Double], counts: [Int], applied: [(option: Int, times: Int)]) {
        let values = vote.options.map { score($0, seat: seat, x: 0, precombat: false) ?? 0 }
        let best = values[1] > values[0] ? 1 : 0
        var counts = [0, 0]
        for voter in players.indices where players[voter].alive {
            counts[voter == seat ? best : 1 - best] += votes(of: voter)
        }
        if vote.dilemma { return (values, counts, [(0, counts[0]), (1, counts[1])]) }
        let winner = counts[0] == counts[1] ? vote.tieWinner : counts[0] > counts[1] ? 0 : 1
        return (values, counts, [(winner, 1)])
    }

    func resolveVote(_ seat: Int, _ vote: Vote) {
        let outcome = voteOutcome(seat, vote)
        note(seat, "hlasování: \(vote.labels[0]) \(outcome.counts[0]), \(vote.labels[1]) \(outcome.counts[1])")
        for pick in outcome.applied {
            for _ in 0..<min(pick.times, 12) where !finished { apply(vote.options[pick.option], controller: seat, source: nil, x: 0) }
        }
    }

    /// Council's Judgment: každý hlasuje pro nejnebezpečnější nezemní permanent, který vyhlašující neovládá
    /// (soupeř raději pro cizí než svůj); vyhostí se všechny s nejvíc hlasy (CR 701.38: shoda = všechny).
    /// Hlasování necílí, takže hexproof ani ward nepomůžou.
    func voteExile(_ seat: Int) {
        var tally: [Int: Int] = [:]
        for voter in players.indices where players[voter].alive {
            let pool = battlefield.filter { !$0.types.contains(.land) && $0.controller != seat }
            let others = pool.filter { $0.controller != voter }
            guard let pick = (others.isEmpty ? pool : others).max(by: { threat($0) < threat($1) }) else { continue }
            tally[pick.id, default: 0] += votes(of: voter)
        }
        guard let most = tally.values.max() else { return }
        let chosen = tally.filter { $0.value == most }.map(\.key).sorted()
        note(seat, "hlasování vyhošťuje " + chosen.compactMap { id in battlefield.first { $0.id == id }.map { cards[$0.card].name } }.joined(separator: ", "))
        for id in chosen { remove(id, to: .exile) }
    }

    /// Před bojem otočí lícem nahoru bytosti, na které je mana (nejdražší napřed): větší tělo a spouštěče otočení.
    private func turnUpFaceDown(_ seat: Int) {
        let candidates = battlefield.filter { $0.controller == seat && $0.faceDown && $0.upCost != nil }
            .sorted { ($0.upCost?.total ?? 0) > ($1.upCost?.total ?? 0) }
        for permanent in candidates where !finished && players[seat].alive {
            guard let cost = permanent.upCost, canPay(seat, cost) else { continue }
            turnFaceUp(permanent.id)
        }
    }

    /// Cycling po hlavní fázi: karty, které se teď nehodí (přebytečná země, kouzlo daleko nad manou), a landcycling,
    /// když chybí země.
    private func cycleCards(_ seat: Int) {
        var index = 0
        while index < players[seat].hand.count, !finished, players[seat].alive {
            let card = players[seat].hand[index]
            let model = cards[card]
            guard let cost = model.cycling else { index += 1; continue }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            let landsInHand = players[seat].hand.filter { cards[$0].isLand }.count
            let wanted: Bool
            if model.landcycling {
                wanted = lands + landsInHand < 5 || model.manaValue > lands + 2
            } else if model.isLand {
                wanted = lands >= 6
            } else {
                wanted = model.manaValue > lands + landsInHand + 2 || model.support == .none
            }
            guard wanted, canPay(seat, cost), pay(seat, cost) else { index += 1; continue }
            players[seat].hand.remove(at: index)
            players[seat].graveyard.append(card)
            note(seat, "cyklí \(model.name)")
            discarded(seat)
            apply([model.landcycling ? .landToHand(1) : .draw(.fixed(1))], controller: seat, source: nil, x: 0)
            // CR 702.29d: „when you cycle ~“ a „whenever you cycle a card“.
            if !model.cycleEffects.isEmpty { push(model.cycleEffects, controller: seat, source: nil) }
            trigger(.cycle, of: seat)
            resolveStack()
        }
    }

    private func playLand(_ seat: Int) {
        let allowed = 1 + battlefield.filter { $0.controller == seat }.reduce(0) { $0 + cards[$1.card].extraLands }
        while players[seat].landsPlayed < allowed, players[seat].alive {
            // Země vyhoštěná impulsem (CR 305.2: stojí normální zahrání země) jde napřed, jinak by propadla.
            if let position = players[seat].playable.firstIndex(where: { !$0.spellsOnly && cards[$0.card].isLand }) {
                let card = players[seat].playable.remove(at: position).card
                note(seat, "hraje zemi z exilu")
                players[seat].landsPlayed += 1
                enter(card, controller: seat)
                resolveStack()
                continue
            }
            let hand = players[seat].hand
            let lands = hand.indices.filter { cards[hand[$0]].isLand }
            guard !lands.isEmpty else {
                guard playLandElsewhere(seat) else { return }
                continue
            }
            // Odklepnutá země, když je za ni hned co seslat; jinak napřed ta, co přijde klepnutá.
            let untapped = lands.filter { !landEntersTapped(seat, hand[$0]) }
            let tapped = lands.filter { landEntersTapped(seat, hand[$0]) }
            let mana = availableMana(seat).count
            let useful = hand.contains { !cards[$0].isLand && minimumCastMana($0) == mana + 1 }
            var pick = (useful ? untapped.first : tapped.first) ?? untapped.first ?? lands[0]
            if pilot != nil {
                guard let chosen = pilotLand(seat, lands: lands, ai: pick) else { return }
                pick = chosen
            }
            let card = players[seat].hand.remove(at: pick)
            players[seat].landsPlayed += 1
            enter(card, controller: seat)
            resolveStack()
        }
    }

    /// Nejmenší mana, za kterou AI kartu sešle: kouzlo s X jen s X aspoň 1 (viz `castBest`),
    /// takže Mikaeus, the Lunarch za {W} (0/0, hned umře) do první many nepočítá.
    func minimumCastMana(_ card: Int) -> Int {
        cards[card].manaValue + (cards[card].cost.hasX ? 1 : 0)
    }

    /// Země z vršku knihovny (Courser of Kruphix) nebo ze hřbitova (Crucible of Worlds), když v ruce žádná není.
    /// Karta z ruky, jejíž zadní strana je země (modal_dfc): jen když přední strana nejde brzy seslat nebo chybí země.
    private func modalLand(_ seat: Int) -> Int? {
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
        return players[seat].hand.firstIndex { card in
            let model = cards[card]
            guard model.layout == "modal_dfc", !model.isLand, let back = model.back, back.isLand else { return false }
            return lands < 4 || model.manaValue > lands + 2
        }
    }

    private func playLandElsewhere(_ seat: Int) -> Bool {
        let sources = battlefield.filter { $0.controller == seat }.map { cards[$0.card] }
        let card: Int
        if sources.contains(where: \.landsFromLibrary), let top = players[seat].library.last, cards[top].isLand {
            card = players[seat].library.removeLast()
            note(seat, "hraje zemi z vršku knihovny")
        } else if sources.contains(where: \.landsFromGraveyard),
                  let position = players[seat].graveyard.lastIndex(where: { cards[$0].isLand }) {
            card = players[seat].graveyard.remove(at: position)
            note(seat, "hraje zemi ze hřbitova")
        } else if let position = modalLand(seat) {
            // Modální oboustranná karta (CR 712.12): zadní stranu lze zahrát jako zemi.
            let real = players[seat].hand.remove(at: position)
            cards.append(cards[real].back!)
            note(seat, "hraje zemi \(cards[real].back!.name) (zadní strana)")
            players[seat].landsPlayed += 1
            let id = enter(cards.count - 1, controller: seat)
            if let index = index(of: id) { battlefield[index].printed = real }
            resolveStack()
            return true
        } else {
            return false
        }
        players[seat].landsPlayed += 1
        enter(card, controller: seat)
        resolveStack()
        return true
    }

    struct Play {
        var card: Int
        var handIndex: Int?
        var commanderSlot: Int?
        var graveyardIndex: Int?
        var exileIndex: Int?
        var fromTop = false
        var faceDown = false
        /// Adventure (CR 715): seslat druhou polovinu karty.
        var adventure = false
        /// Kopie prepare kouzla připraveného permanentu (CR 723.3c): id permanentu.
        var prepared: Int?
        /// Mutate (CR 702.140): id bytosti, na kterou se karta sloučí.
        var mutateOnto: Int?
        /// S kickerem (CR 702.33).
        var kicked = false
        /// Sesláno za alternativní cenu (CR 118.9).
        var alternative = false
        var x = 0
        var mode = 0
        var score: Double
    }

    /// Sešle nejlepší kouzlo, na které je mana. `false` = není co hrát.
    private func castBest(_ seat: Int, precombat: Bool) -> Bool {
        let units = availableMana(seat)
        let available = units.count
        guard available > 0 || players[seat].hand.contains(where: { !cards[$0].isLand && spellCost(seat, $0, fromHand: true).total == 0 })
            || players[seat].playable.contains(where: { $0.free && !cards[$0.card].isLand })
        else { return false }
        let reserve = reserve(seat, available: available)
        var plays: [Play] = []
        var seen = Set<Int>()
        func consider(
            _ card: Int, handIndex: Int?, commanderSlot: Int?, graveyardIndex: Int? = nil, exileIndex: Int? = nil, fromTop: Bool = false,
            adventure: Int? = nil, prepared: Int? = nil, mutateOnto: Int? = nil, kicked: Bool = false, alternative: Bool = false
        ) {
            let real = card
            let card = adventure ?? card
            let model = cards[card]
            let tax = commanderSlot.map { 2 * players[seat].commanderCasts[$0] } ?? 0
            let free = exileIndex.map { players[seat].playable[$0].free } ?? false
            let cost = free ? EngineCost()
                : alternative ? (model.altCost?.cost ?? model.cost)
                : mutateOnto != nil ? (model.mutate ?? model.cost)
                : graveyardIndex != nil ? (model.flashback ?? model.cost) : spellCost(seat, card, fromHand: handIndex != nil)
            let kicker = kicked ? model.kicker : nil
            if kicked && kicker == nil { return }
            let base = cost.total + tax + (kicker?.total ?? 0)
            guard base <= available else { return }
            var x = 0
            if model.cost.hasX && !free {
                x = available - reserve - base
                guard x >= 1 else { return }
            }
            guard var play = plan(seat, card: card, x: x, precombat: precombat) else { return }
            if kicked {
                // Kicker se vyplatí, jen když přidá něco, co má cenu.
                guard let extra = score(model.kickedEffects + model.kickedEnters, seat: seat, x: x, precombat: precombat), extra > 0
                else { return }
                play.kicked = true
                play.score += extra
            }
            if let mutateOnto {
                // Sloučená bytost může hned útočit a spustí „whenever this creature mutates“ (ETB ne).
                play.mutateOnto = mutateOnto
                play.score += 10 + 0.5 * (score(model.effects(.mutates), seat: seat, x: 0, precombat: precombat) ?? 0)
            } else if let prepared {
                // Kopie prepare kouzla nic z ruky nestojí.
                play.card = real
                play.prepared = prepared
                play.score += 8
            } else if adventure != nil {
                // Adventure dává kartu navíc: bytost zůstane k seslání z exilu.
                play.card = real
                play.adventure = true
                play.score += 6
            }
            if !model.castExtra.isEmpty {
                guard let penalty = extraPenalty(model.castExtra, seat: seat, source: nil, inHand: handIndex != nil) else { return }
                play.score -= penalty
            }
            if alternative, let alt = model.altCost {
                guard let penalty = extraPenalty(alt.extra, seat: seat, source: nil, inHand: true) else { return }
                play.score -= penalty
                play.alternative = true
            }
            play.handIndex = handIndex
            play.commanderSlot = commanderSlot
            play.graveyardIndex = graveyardIndex
            play.exileIndex = exileIndex
            play.fromTop = fromTop
            if commanderSlot != nil { play.score += 25 }
            // Karta z exilu, která na konci tahu propadne, a karta z vršku knihovny (karta navíc) mají přednost před rukou.
            if let exileIndex { play.score += players[seat].playable[exileIndex].window == .thisTurn ? 12 : 4 }
            if fromTop { play.score += 3 }
            // Rezerva na protikouzlo: kromě kombinace se nesesílá nic, co by ji sebralo.
            if play.score < 500 && base + x > available - reserve { return }
            guard enginePayment(kicker.map { cost + $0 } ?? cost, extra: tax + x, units: units) != nil else { return }
            plays.append(play)
        }
        // Karta bez manové ceny se z ruky normálně seslat nedá (CR 202.1b).
        for (index, card) in players[seat].hand.enumerated() where !cards[card].isLand && !cards[card].noManaCost && !seen.contains(card) {
            seen.insert(card)
            consider(card, handIndex: index, commanderSlot: nil)
            if cards[card].kicker != nil { consider(card, handIndex: index, commanderSlot: nil, kicked: true) }
            // Alternativní cena ve vlastním tahu (podmínka „not your turn“ tu neplatí).
            if let alt = cards[card].altCost, !alt.notYourTurn { consider(card, handIndex: index, commanderSlot: nil, alternative: true) }
        }
        for (slot, card) in players[seat].commanders.enumerated() where players[seat].inCommandZone[slot] {
            consider(card, handIndex: nil, commanderSlot: slot)
        }
        var flashbacks = Set<Int>()
        for (index, card) in players[seat].graveyard.enumerated() where cards[card].flashback != nil && flashbacks.insert(card).inserted {
            consider(card, handIndex: nil, commanderSlot: nil, graveyardIndex: index)
        }
        // Morph, megamorph, disguise: lícem dolů za {3} (hlavně když na kartu samotnou ještě není mana).
        var faceDowns = Set<Int>()
        for (index, card) in players[seat].hand.enumerated()
        where cards[card].morph != nil && !cards[card].isLand && faceDowns.insert(card).inserted {
            let cost = EngineCost(generic: 3)
            guard cost.total <= available - reserve, enginePayment(cost, extra: 0, units: units) != nil else { continue }
            var play = Play(card: card, score: 38)
            play.handIndex = index
            play.faceDown = true
            plays.append(play)
        }
        for (index, card) in players[seat].hand.enumerated() where cards[card].layout == "adventure" {
            if let side = side(card), !cards[side].isPermanent {
                consider(card, handIndex: index, commanderSlot: nil, adventure: side)
            }
        }
        // Mutate na nejlepší vlastní ne-lidskou bytost, která už může útočit.
        if let host = battlefield.filter({ canMutate(onto: $0, seat: seat) }).max(by: { (threat($0) + ($0.canAct ? 5 : 0)) < (threat($1) + ($1.canAct ? 5 : 0)) }) {
            for (index, card) in players[seat].hand.enumerated() where cards[card].mutate != nil {
                consider(card, handIndex: index, commanderSlot: nil, mutateOnto: host.id)
            }
        }
        for permanent in battlefield where permanent.controller == seat && permanent.prepared {
            let real = permanent.printed ?? permanent.card
            if let side = side(real) { consider(real, handIndex: nil, commanderSlot: nil, adventure: side, prepared: permanent.id) }
        }
        for (index, entry) in players[seat].playable.enumerated() where !cards[entry.card].isLand {
            consider(entry.card, handIndex: nil, commanderSlot: nil, exileIndex: index)
        }
        if let top = canCastFromTop(seat) { consider(top, handIndex: nil, commanderSlot: nil, fromTop: true) }
        // Stabilní pořadí: při stejném skóre vyhrává karta, která přišla dřív (jako dřív).
        plays = plays.enumerated().sorted { lhs, rhs in
            lhs.element.score != rhs.element.score ? lhs.element.score > rhs.element.score : lhs.offset < rhs.offset
        }.map(\.element)
        guard var play = plays.first else {
            // Trénink pilota: pilot nic nehraje, i když má na co manu = předává prioritu (s důvodem).
            guard pilot != nil, let forced = pilotPass(seat, precombat: precombat) else { return false }
            return cast(
                seat, card: forced.card, handIndex: forced.handIndex, commanderSlot: forced.commanderSlot, x: forced.x,
                mode: forced.mode, graveyardIndex: forced.graveyardIndex
            )
        }
        var planned: [Play] = []
        // Plánování: mezi nejlepšími kandidáty rozhodne zkušební dohrání (kombinace se hraje vždy).
        // Kvůli rychlosti jen u prvního kouzla v tahu před bojem, kde je volba nejdůležitější.
        if plans(seat), precombat, players[seat].plannedTurn != players[seat].turns, plays.count > 1, play.score < 500,
           play.score - plays[1].score < Self.planningGap {
            players[seat].plannedTurn = players[seat].turns
            let candidates = Array(plays.prefix(Self.planningCandidates))
            planned = candidates
            let pick = bestOption(seat, count: candidates.count) { game, index in
                let option = candidates[index]
                game.cast(
                    seat, card: option.card, handIndex: option.handIndex, commanderSlot: option.commanderSlot,
                    x: option.x, mode: option.mode, graveyardIndex: option.graveyardIndex,
                    exileIndex: option.exileIndex, fromTop: option.fromTop, faceDown: option.faceDown,
                    adventure: option.adventure, prepared: option.prepared, mutateOnto: option.mutateOnto,
                    kicked: option.kicked, alternative: option.alternative
                )
                game.finishTurn(seat, from: precombat ? .precombatMain : .postcombatMain)
            }
            play = candidates[pick]
        }
        if pilot != nil {
            guard let chosen = pilotCast(seat, precombat: precombat, plays: plays, ai: play, planned: planned) else { return false }
            play = chosen
        }
        return cast(
            seat, card: play.card, handIndex: play.handIndex, commanderSlot: play.commanderSlot, x: play.x, mode: play.mode,
            graveyardIndex: play.graveyardIndex, exileIndex: play.exileIndex, fromTop: play.fromTop, faceDown: play.faceDown,
            adventure: play.adventure, prepared: play.prepared, mutateOnto: play.mutateOnto,
            kicked: play.kicked, alternative: play.alternative
        )
    }

    /// Mana, kterou si hráč nechá na protikouzlo v ruce (jen když mu i tak zbude na rozvoj).
    func reserve(_ seat: Int, available: Int) -> Int {
        let held = responseReserve(seat, available: available)
        let counters = players[seat].hand.filter { cards[$0].counter != nil }.map { cards[$0].cost.total }
        guard let cheapest = counters.min(), available - cheapest >= 3 else { return held }
        return max(cheapest, held)
    }

    /// Jestli a jak kartu teď seslat: skóre (vyšší dřív), režim a X.
    private func plan(_ seat: Int, card: Int, x: Int, precombat: Bool) -> Play? {
        let model = cards[card]
        if model.counter != nil { return nil }
        // Instantní odstranění se drží na soupeřův tah (útok nebo konec tahu).
        if seat == active && (heldForResponse(model) || heldFlash(model)) { return nil }
        // Bojový trik (pumpa jako instant) se drží do boje (`castCombatTricks`).
        if trickStats(model) != nil { return nil }
        // Kombinace: když je druhý kus po ruce nebo na stole, má přednost před vším.
        for combo in players[seat].combos where combo.contains(card) {
            let others = combo.filter { $0 != card }
            let ready = others.allSatisfy { piece in
                battlefield.contains { $0.controller == seat && $0.card == piece } || players[seat].hand.contains(piece)
                    || players[seat].commanders.contains(piece)
            }
            if ready {
                let onBoard = others.allSatisfy { piece in battlefield.contains { $0.controller == seat && $0.card == piece } }
                // Instant nebo sorcery se drží, dokud zbytek kombinace neleží na stole.
                if model.isPermanent || onBoard { return Play(card: card, score: 1000) }
                return nil
            }
        }
        if model.isPermanent {
            if let source = model.clone {
                // Klon jen když je co kopírovat, a podle toho, jak silné to je.
                guard let copy = cloneTarget(seat, source) else { return nil }
                return Play(card: card, score: 30 + 3 * threat(copy))
            }
            let cost = Double(model.manaValue)
            if let attach = model.attach, model.mana.isEmpty {
                if attach.hostile {
                    let threat = bestTargetThreat(seat, filter: .creature, destroy: false)
                    return threat >= Self.removalThreshold ? Play(card: card, score: 50 + threat) : nil
                }
                let hasCreature = battlefield.contains { $0.controller == seat && $0.isCreature }
                return hasCreature ? Play(card: card, score: 30 + cost) : nil
            }
            if model.support == .none && !model.isCreature { return Play(card: card, score: 5) }
            var score = 40 + 2 * cost
            if model.isRamp {
                let sources = battlefield.filter { $0.controller == seat && !$0.mana.isEmpty }.count
                score = sources < 10 ? 100 - cost : 35
            } else if model.isDraw {
                score += 15
            }
            if model.cost.hasX { score += Double(x) }
            score += synergy(seat, card: card)
            return Play(card: card, x: x, score: score)
        }
        var best: Play?
        for (index, mode) in model.modes.enumerated() {
            guard let score = score(mode, seat: seat, x: x, precombat: precombat) else { continue }
            if best == nil || score > best!.score { best = Play(card: card, x: x, mode: index, score: score) }
        }
        if best != nil { best!.score += synergy(seat, card: card) }
        return best
    }

    /// Jak karta zapadá do toho, co hráč má: spouštěče, které na stole spustí, lordi, kteří ji posílí,
    /// a naopak bytosti na stole a v ruce, které posílí nebo spustí ona. Díky tomu AI hraje napřed motor, pak kmen.
    func synergy(_ seat: Int, card: Int) -> Double {
        guard !withoutSynergy.contains(seat) else { return 0 }
        let model = cards[card]
        var value = 0.0
        func worth(_ effects: [Effect]) -> Double {
            0.25 * (score(effects, seat: seat, x: 0, precombat: false) ?? 8)
        }
        func benefits(_ anthem: Anthem, _ creature: EngineCard) -> Bool {
            guard creature.isCreature, !anthem.tokensOnly, !anthem.countersOnly else { return false }
            return anthem.subtype.map(creature.isType) ?? true
        }
        func anthemValue(_ anthem: Anthem) -> Double {
            Double(anthem.power + anthem.toughness) + 1.5 * Double(anthem.keywords.rawValue.nonzeroBitCount)
        }
        for permanent in battlefield where permanent.controller == seat && cards[permanent.card].isEngine {
            let other = cards[permanent.card]
            if model.isCreature, let effects = other.triggers[.creatureEnters], other.entersFilter.map(model.isType) ?? true {
                value += worth(effects)
            }
            if model.types.contains(.artifact), let effects = other.triggers[.artifactEnters] { value += worth(effects) }
            if model.types.contains(.enchantment), let effects = other.triggers[.enchantmentEnters] { value += worth(effects) }
            if let effects = other.triggers[.cast], other.castTriggers(on: model) {
                value += worth(effects)
            }
            for anthem in other.anthems where benefits(anthem, model) { value += anthemValue(anthem) }
        }
        guard model.isEngine else { return min(value, 40) }
        // Karta jako motor: kolik bytostí na stole posílí a kolik bytostí z ruky ji pak spustí.
        for anthem in model.anthems {
            let helped = battlefield.filter { $0.controller == seat && $0.isCreature && benefits(anthem, cards[$0.card]) }.count
            value += min(12, Double(helped) * anthemValue(anthem))
        }
        if let effects = model.triggers[.creatureEnters] {
            let coming = players[seat].hand.filter { $0 != card && cards[$0].isCreature && (model.entersFilter.map(cards[$0].isType) ?? true) }.count
            value += 0.5 * Double(min(coming, 3)) * worth(effects)
        }
        if let effects = model.triggers[.cast] {
            let coming = players[seat].hand.filter { $0 != card && !cards[$0].isLand }.count
            value += 0.5 * Double(min(coming, 3)) * worth(effects)
        }
        return min(value, 40)
    }

    /// Skóre jednoho režimu kouzla; `nil` = teď nemá smysl (není cíl, není důvod).
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func score(_ effects: [Effect], seat: Int, x: Int, precombat: Bool) -> Double? {
        var total = 0.0
        var useful = false
        func amount(_ value: Amount) -> Int { amountValue(value, x: x, controller: seat) }
        let myCreatures = battlefield.filter { $0.controller == seat && $0.isCreature }
        for effect in effects {
            var value: Double?
            switch effect {
            case .draw(let count):
                value = amount(count) >= 1 ? 55 + 3 * Double(amount(count)) : nil
            case .eachPlayerDraws: value = 40
            case .opponentDraws(let count):
                // Karty pro soupeře jsou cena: Secret Rendezvous je slabší než stejné líznutí jen pro mě.
                total -= 6 * Double(amount(count))
            case .rampLand: value = 95
            case .landToHand:
                value = players[seat].hand.contains { cards[$0].isLand } ? 60 : 90
            case .landFromHand:
                value = players[seat].hand.contains { cards[$0].isLand } ? 50 : nil
            case .treasure: value = 50
            case .tutor: value = 70
            case .destroy(let filter, let exile, _):
                let threat = bestTargetThreat(seat, filter: filter, destroy: !exile)
                if threat < Self.removalThreshold { return nil }
                value = 50 + threat
            case .flicker(let flicker):
                let picks = flickerTargets(seat, flicker, source: nil)
                guard !picks.isEmpty else { return nil }
                value = picks.map(\.value).reduce(0, +)
            case .exileUntilLeaves(let filter):
                // Jako vyhoštění, jen o něco slabší: zdroj jde zničit a karta se vrátí.
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 45 + threat
            case .bounce(let filter):
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold + 1.5 { return nil }
                value = 45 + threat
            case .steal(let filter):
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 60 + threat
            case .weaken(let count):
                guard let id = bestKill(seat, filter: .creature, damage: amount(count), minimumThreat: Self.removalThreshold, toughnessOnly: true),
                      let target = battlefield.first(where: { $0.id == id })
                else { return nil }
                value = 50 + threat(target)
            case .damage(let count, let target):
                let damage = amount(count)
                let lethal = opponents(of: seat).contains { players[$0].life <= damage }
                switch target {
                case .player:
                    value = lethal ? 200 : 15
                case .creature(let filter):
                    guard let id = bestKill(seat, filter: filter, damage: damage, minimumThreat: Self.removalThreshold),
                          let victim = battlefield.first(where: { $0.id == id })
                    else { return nil }
                    value = 50 + threat(victim)
                case .any:
                    if lethal {
                        value = 200
                    } else if let id = bestKill(seat, filter: .creature, damage: damage, minimumThreat: Self.removalThreshold),
                              let victim = battlefield.first(where: { $0.id == id }) {
                        value = 50 + threat(victim)
                    } else {
                        value = 15
                    }
                }
            case .bite(let fight):
                guard let mine = myCreatures.max(by: { $0.power < $1.power }), mine.power > 0,
                      let id = bestKill(seat, filter: .creature, damage: mine.power, minimumThreat: Self.removalThreshold, deathtouch: mine.has(.deathtouch)),
                      let victim = battlefield.first(where: { $0.id == id })
                else { return nil }
                if fight && victim.power >= mine.toughness && threat(victim) < threat(mine) { return nil }
                value = 50 + threat(victim)
            case .edict:
                let worth = opponents(of: seat).contains { other in
                    battlefield.contains { $0.controller == other && $0.isCreature && threat($0) >= 3 }
                }
                if !worth { return nil }
                value = 45
            case .destroyAll(let filter, _, let oneSided), .bounceAll(let filter, let oneSided):
                if filter.types == .land { return nil }
                let theirs = opponents(of: seat).map { boardValue($0, filter: filter) }.max() ?? 0
                let mine = oneSided ? 0 : boardValue(seat, filter: filter)
                if theirs - mine < 6 { return nil }
                value = 90
            case .exileByParity:
                if bestParity(seat).gain < 6 { return nil }
                value = 90
            case .damageAllCreatures(let count, let filter, let oneSided):
                let damage = amount(count)
                func loss(_ player: Int) -> Double {
                    battlefield.filter { $0.controller == player && $0.isCreature && matches(filter, $0) && $0.toughness - $0.damage <= damage && !$0.has(.indestructible) }
                        .reduce(0) { $0 + threat($1) }
                }
                let theirs = opponents(of: seat).map(loss).max() ?? 0
                let mine = oneSided ? 0 : loss(seat)
                if theirs - mine < 5 { return nil }
                value = 85
            case .weakenAll(let count, let oneSided):
                let drop = amount(count)
                func loss(_ player: Int) -> Double {
                    battlefield.filter { $0.controller == player && $0.isCreature && $0.toughness <= drop }.reduce(0) { $0 + threat($1) }
                }
                let theirs = opponents(of: seat).map(loss).max() ?? 0
                let mine = oneSided ? 0 : loss(seat)
                if theirs - mine < 5 { return nil }
                value = 85
            case .damageOpponents(let count), .loseLifeOpponents(let count):
                let damage = amount(count)
                value = opponents(of: seat).contains { players[$0].life <= damage } ? 200 : 30 + Double(damage)
            case .loseLifeTarget(let count):
                let damage = amount(count)
                value = opponents(of: seat).contains { players[$0].life <= damage } ? 200 : 20
            case .tokens(let count, let power, _, _, _):
                value = amount(count) >= 1 ? 40 + 3 * Double(amount(count) * max(1, power)) : nil
            case .pump, .pumpSelf:
                let ready = myCreatures.contains { $0.canAct && !$0.tapped }
                if !precombat || !ready { return nil }
                value = 30
            case .tuckSelf, .bounceSelf:
                value = 0
            case .sacrificeSelf:
                value = -10
            case .payThen(let cost, let inner):
                guard canPay(seat, cost), let worth = score(inner, seat: seat, x: x, precombat: precombat) else { return nil }
                value = worth - 3 * Double(cost.total)
            case .regenerateSelf:
                // Štít před bojem: jen jeden a jen když má hráč bytosti, o které může přijít.
                if !precombat || myCreatures.isEmpty || myCreatures.contains(where: { $0.regenShields > 0 }) { return nil }
                value = 22
            case .pumpTeam:
                let ready = myCreatures.filter { $0.canAct && !$0.tapped }.count
                if !precombat || ready < 2 { return nil }
                value = 40 + 3 * Double(ready)
            case .counters:
                if myCreatures.isEmpty { return nil }
                value = 30
            case .raise(let types, let toBattlefield, let anyGraveyard, let filter):
                let seats = anyGraveyard && toBattlefield ? players.indices.filter { players[$0].alive } : [seat]
                guard let pick = graveyardChoice(seats, types: types, permanentOnly: toBattlefield, filter: filter) else { return nil }
                let found = cards[players[pick.seat].graveyard[pick.index]]
                if found.manaValue < 3 && toBattlefield { return nil }
                value = (toBattlefield ? 55 : 35) + Double(found.manaValue)
            case .proliferate:
                let mine = battlefield.filter { $0.controller == seat && ($0.counters > 0 || $0.types.contains(.planeswalker)) }.count
                let poisoned = opponents(of: seat).filter { players[$0].poison > 0 }.count
                if mine + poisoned == 0 { return nil }
                value = 15 + 5 * Double(mine + 2 * poisoned)
            case .livingDeath:
                // Vyplatí se, když mám ve hřbitově o hodně víc bytostí než na stole a soupeři naopak.
                func swing(_ player: Int) -> Int {
                    players[player].graveyard.filter { cards[$0].isCreature }.count
                        - battlefield.filter { $0.controller == player && $0.isCreature }.count
                }
                let mine = swing(seat)
                let theirs = opponents(of: seat).map(swing).max() ?? 0
                if mine < 3 || mine <= theirs + 1 { return nil }
                value = 60 + 6 * Double(mine - max(0, theirs))
            case .massReanimate:
                let creatures = players[seat].graveyard.filter { cards[$0].isCreature }.count
                if creatures < 2 { return nil }
                value = 70 + 5 * Double(creatures)
            case .mill, .opponentsDiscard: value = 20
            case .artifactToken(let count, let kind):
                value = Double(amount(count)) * (kind == .food ? 8 : 12)
            case .scry(let count), .surveil(let count): value = 8 + 3 * Double(count)
            case .millSelf: value = 6
            case .millEach: value = 12
            case .exileGraveyards(let all):
                // Hřbitov soupeře je cenný, když na něm jsou bytosti (reanimace, flashback …); vlastní hřbitov je ztráta.
                let theirs = opponents(of: seat).map { o in players[o].graveyard.filter { cards[$0].isCreature }.count }
                let mine = players[seat].graveyard.filter { cards[$0].isCreature }.count
                value = 5 + 4 * Double(all ? theirs.reduce(0, +) - mine : theirs.max() ?? 0)
            case .extraTurn: value = 75
            case .amass(let count, _): value = 40 + 3 * Double(amount(count))
            case .ringTempts: value = 50
            case .goad(let count):
                let theirs = battlefield.filter { $0.controller != seat && $0.isCreature }.map(\.power).sorted(by: >).prefix(count)
                guard !theirs.isEmpty, aliveCount > 2 else { break }
                value = 30 + Double(theirs.reduce(0, +))
            case .copyToken(let count, let own, _):
                let pool = battlefield.filter { $0.isCreature && !cards[$0.card].legendary && (!own || $0.controller == seat) }
                guard let best = pool.map(threat).max(), best >= 3 else { break }
                value = 45 + best * Double(count)
            case .addMana(let count):
                value = 10 + 5 * Double(amount(count))
            case .loseThirdOfLife:
                // Vyplatí se, když mají soupeři dohromady víc životů než já.
                let theirs = opponents(of: seat).map { players[$0].life }.reduce(0, +)
                value = theirs > players[seat].life * 2 ? 40 : nil
            case .pumpTribe(let subtype, let power, let toughness):
                let tribe = myCreatures.filter { cards[$0.card].isType(subtype) && $0.canAct }.count
                value = precombat && tribe > 0 ? 5 + Double(tribe * (power + toughness)) * 3 : nil
            case .populate:
                value = myCreatures.contains { $0.isToken } ? 35 : nil
            case .graveToTop:
                value = players[seat].graveyard.contains { cards[$0].isCreature } ? 20 : nil
            case .revealUntilLand:
                value = 60
            case .fetchBasic:
                value = 25
            case .ifActiveHasMore:
                value = 20
            case .bounceLandOrSacrifice:
                value = 0
            case .minusCounterNonColor:
                value = 20
            case .doubleStrikeDistinctPowers:
                value = 15
            case .menaceToAttackersOfOpponents:
                value = 10
            case .edictLostLifeGreatestPower:
                let hit = opponents(of: seat).filter { other in players[other].lostLifeThisTurn && battlefield.contains { $0.controller == other && $0.isCreature } }
                value = hit.isEmpty ? nil : 25 + 20 * Double(hit.count)
            case .sacrificeNewTokensAtEnd:
                // Žetony jen na jeden útok: méně než trvalé, a po boji nemají cenu.
                total -= precombat ? 15 : 35
            case .untapCountered:
                value = myCreatures.contains { $0.tapped && $0.counters > 0 } ? 15 : nil
            case .raiseTribe(let subtype):
                value = players[seat].graveyard.contains { cards[$0].isCreature && cards[$0].isType(subtype) } ? 70 : nil
            case .manaFromCounters:
                value = 10
            case .winGame:
                value = 10_000
            case .opponentsDrawYouMatch:
                value = 30 + 10 * Double(opponents(of: seat).count)
            case .raiseMilled:
                value = 60
            case .setBase(let size):
                value = precombat ? 10 + 2 * Double(size) : nil
            case .tapLock(let count):
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped }.count
                value = blockers > 0 ? 30 + Double(min(count, blockers)) * 6 : nil
            case .animate:
                // Hodnotí se v `chooseAbility` (záleží na zdroji).
                break
            case .threaten(let filter, let power, _, _):
                // Ukrást se vyplatí jen před útokem a jen něco, co stojí za to.
                guard precombat else { return nil }
                let threat = bestTargetThreat(seat, filter: filter, destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 35 + threat + 2 * Double(power)
            case .fog:
                // Hraje se jen v boji soupeře (`castFogs`).
                return nil
            case .shieldYou:
                // Spouštěč při příchodu (Selfless Squire): malá hodnota, ochrana na zbytek tahu.
                value = 3
            case .protectionFromColor:
                // Hraje se jen v odpovědi na odstranění nebo před blokováním (`EngineProtection`).
                return nil
            case .tapHost, .attachSelf:
                // Jen spouštěné schopnosti aur a výbavy (aktivované „{1}: tap enchanted creature“ pilot nepoužívá).
                return nil
            case .copySelf:
                value = 50
            case .addColoredMana:
                // Rituály pilot zatím nesesílá (vyplatí se jen jako most k dalšímu kouzlu); spouštěče manu přidají samy.
                return nil
            case .digOnto(let dig):
                value = dig.types == .land ? 30 + 3 * Double(dig.count) : 45 + 3 * Double(dig.count)
            case .bolster(let count), .support(let count):
                guard !myCreatures.isEmpty else { break }
                value = 8 * Double(count)
            case .returnLand:
                // Jen spouštěč karoo země, nikdy z vlastní vůle.
                return nil
            case .untapSelf, .untapTarget, .dayNight:
                // Odklepnutí samo nic nedá: pilot ho neaktivuje, spouštěče odklepnou samy.
                return nil
            case .graveyardHate:
                // Má smysl jen proti bytostem na hřbitově (oživení, flashback bytostí, escape).
                guard opponents(of: seat).contains(where: { players[$0].graveyard.contains { cards[$0].isCreature } }) else { break }
                value = 8
            case .holdUntilNextTurn(let hold):
                let theirs = battlefield.filter { $0.controller != seat && $0.isCreature }
                guard !theirs.isEmpty else { break }
                if hold.toughness > 0, let id = bestKill(seat, filter: .creature, damage: hold.toughness, minimumThreat: Self.removalThreshold, toughnessOnly: true),
                   let target = battlefield.first(where: { $0.id == id }) {
                    value = 50 + threat(target)
                } else if hold.all {
                    value = 15 + Double(theirs.count * hold.power) * 3
                } else {
                    value = 20 + Double(hold.pacify ? 10 : hold.power * 2)
                }
            case .cantBlock:
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.cantBlock }.count
                let attackers = myCreatures.filter { $0.canAct && !$0.tapped }.count
                guard blockers > 0, precombat, attackers > 0 else { break }
                value = 30
            case .tapDown(let count, let stun):
                // Klepnutí blokařů má smysl před útokem, se zamčením (stun) i jindy.
                let blockers = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped }.count
                let attackers = myCreatures.filter { $0.canAct && !$0.tapped }.count
                guard blockers > 0 else { break }
                value = (precombat && attackers > 0 ? 40 : 15) + Double(min(count, blockers)) * 3 + (stun ? 12 : 0)
            case .copySpell(let count, let own):
                // Jen když je co kopírovat (jinak třeba Reverberate v hlavní fázi nemá smysl).
                guard let position = copyableSpell(seat, own: own) else { return nil }
                let original = stack[position]
                let nested = original.effects.contains { if case .copySpell = $0 { true } else { false } }
                value = Double(count) * (nested ? 10 : score(original.effects, seat: seat, x: original.x, precombat: precombat) ?? 10)
            case .energy(let count):
                value = 6 * Double(max(0, amount(count)))
            case .namedCounters(let name, let count, let onTarget):
                if onTarget && myCreatures.isEmpty { return nil }
                value = (name == "shield" || Abilities.names.contains { $0.0 == name } ? 20 : 8) + 2 * Double(max(0, amount(count)))
            case .vote(let vote):
                let outcome = voteOutcome(seat, vote)
                let total = outcome.applied.reduce(0.0) { sum, pick in sum + Double(pick.times) * outcome.values[pick.option] }
                value = total > 0 ? total : nil
            case .emblem(_, let opponents):
                // Emblém nikdo neodstraní: trvalé zesílení (nebo trvalá škoda soupeřům).
                value = opponents ? 30 : 50
            case .dice(let sides, let rows):
                // Očekávaná hodnota: skóre řádků vážené podle toho, kolik čísel pokrývají.
                let total = rows.reduce(0.0) { sum, row in
                    let weight = Double(row.high - row.low + 1) / Double(max(1, sides))
                    return sum + weight * (score(row.effects, seat: seat, x: x, precombat: precombat) ?? 0)
                }
                value = total > 0 ? total : nil
            case .explore:
                value = 30
            case .connive(let count, _):
                value = 25 + 5 * Double(amount(count))
            case .conditional(let condition, let inner):
                // Podmínka se ověří až při vyhodnocení; AI počítá se stavem teď.
                value = allows(condition, seat: seat) ? score(inner, seat: seat, x: x, precombat: precombat) : nil
            case .hideaway:
                // Karta navíc na později (jako lízání jedné horší).
                value = 25
            case .playHidden:
                // Ohodnotí se v `useAbilities` podle ukryté karty.
                value = nil
            case .discover(let limit):
                // Kouzlo zdarma: zhruba hodnota karty dané manové hodnoty.
                value = 30 + 10 * Double(limit)
            case .prepare:
                // Kopie kouzla navíc (CR 723.3c).
                value = 25
            case .transform:
                // Otočení se vyplatí, když je druhá strana silnější (odhad podle síly a hodnoty karty).
                value = 30
            case .levelUp:
                // Cena úrovně se počítá v `growthBonus` podle toho, jak daleko je další pás.
                value = 0
            case .monstrosity(let count), .adapt(let count):
                // Bonus za „becomes monstrous“ a podmínky (už monstrózní, už má žetony) dořeší `chooseAbility`.
                let added = Double(max(0, amount(count)))
                guard added > 0 else { return nil }
                value = 14 + 6 * added
            case .voteExile:
                let threat = bestTargetThreat(seat, filter: PermFilter(types: .nonland), destroy: false)
                if threat < Self.removalThreshold { return nil }
                value = 50 + threat
            case .manifest(let count, _, _):
                value = 35 + 8 * Double(amount(count))
            case .impulse(let count, let window, _, let free):
                // Jako líznutí, jen slabší: co se nestihne zahrát, propadne.
                let exiled = Double(amount(count))
                guard exiled >= 1 else { break }
                value = free ? 60 + 6 * exiled : window == .thisTurn ? 35 + 2 * exiled : 45 + 3 * exiled
            case .newHand(let count, let optional):
                value = !optional || wantsNewHand(seat, draw: amount(count)) ? 50 + 2 * Double(amount(count)) : nil
            case .wheel(let count):
                // Wheel se vyplatí, když mám málo karet a soupeři hodně (nebo jen dost karet celkově).
                let mine = players[seat].hand.count - 1
                let theirs = opponents(of: seat).map { players[$0].hand.count }.max() ?? 0
                value = count - mine >= 3 ? 40 + 4 * Double(count - mine) - 2 * Double(max(0, count - theirs)) : nil
            case .partyCombat: break // Jde jen o spouštěnou schopnost a pilot ji nesesílá.
            case .gainLife: value = 8
            case .monarch: value = monarch == seat ? nil : 45
            case .loseLifeSelf(let count):
                if players[seat].life <= count + 5 { return nil }
                total -= 3
            case .discardSelf:
                total -= 3
            }
            if let value {
                total += value
                useful = true
            }
        }
        return useful ? total : nil
    }

    /// Vybavení, aktivované schopnosti a planeswalkery po seslání kouzel.
    func useAbilities(_ seat: Int) {
        var rounds = 0
        var acted = true
        while acted && rounds < 12 && !finished && players[seat].alive {
            acted = false
            rounds += 1
            // Bez schopností (vrstva 6) nic neaktivuje.
            for permanent in battlefield where permanent.controller == seat && !permanent.abilitiesLost {
                let model = cards[permanent.card]
                // Vybavení bez nositele na nejlepší bytost.
                if let equip = model.attach?.equip, permanent.attachedTo == nil, !permanent.usedAbility, canPay(seat, equip),
                   let host = battlefield.filter({ $0.controller == seat && $0.isCreature }).max(by: { threat($0) < threat($1) }) {
                    pay(seat, equip)
                    if let index = index(of: permanent.id) {
                        battlefield[index].attachedTo = host.id
                        battlefield[index].usedAbility = true
                    }
                    refreshStatics()
                    acted = true
                    break
                }
                guard !permanent.usedAbility, !model.activated.isEmpty else { continue }
                if let ability = chooseAbility(permanent, model: model, seat: seat) {
                    activate(permanent, ability, seat: seat)
                    acted = true
                    break
                }
            }
        }
    }

    private func chooseAbility(_ permanent: Permanent, model: EngineCard, seat: Int) -> Activated? {
        var best: (ability: Activated, score: Double)?
        for ability in model.activated {
            if let loyalty = ability.loyalty {
                guard permanent.loyalty + loyalty >= 0 else { continue }
                // Planeswalker: schopnost, která něco udělá; při shodě ta, co přidá věrnost.
                let value = (score(ability.effects, seat: seat, x: 0, precombat: true) ?? (ability.effects.isEmpty ? 1 : -1)) + Double(loyalty)
                if value >= 0, best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            if ability.tap && (permanent.tapped || (permanent.isCreature && !permanent.canAct)) { continue }
            // „+1/-1“: nezabít se vlastní schopností.
            if ability.effects.contains(where: { effect in
                if case .pumpSelf(_, .fixed(let toughness), _) = effect { return toughness < 0 && permanent.toughness + toughness - permanent.damage <= 0 }
                return false
            }) { continue }
            if let limit = ability.limit, !allows(limit, seat: seat) { continue }
            if ability.effects == [.playHidden] {
                // Hideaway: hodnota je ukrytá karta (jen tenhle permanent ví, která to je).
                guard let hidden = permanent.hidden, canPay(seat, ability.cost, excluding: ability.tap ? permanent.id : nil) else { continue }
                let value = cards[hidden].isLand ? 15 : 30 + 10 * Double(cards[hidden].manaValue)
                if best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            if (ability.sacrifice || ability.extra.contains(.exileSelf)) && threat(permanent) > 3 { continue }
            guard let penalty = extraPenalty(ability.extra, seat: seat, source: permanent) else { continue }
            if case .animate(let power, _, _)? = ability.effects.first {
                // Manland: oživit jen před útokem a zaplatit z jiných zdrojů než ze sebe.
                guard ability.effects.count == 1, let value = animateValue(permanent, power: power),
                      canPay(seat, ability.cost, excluding: permanent.id) else { continue }
                if best == nil || value > best!.score { best = (ability, value) }
                continue
            }
            // Zdroj s {T} v nákladu nemůže zároveň tapnout pro manu na tutéž schopnost.
            let excludedSource = ability.tap ? permanent.id : nil
            let x = ability.cost.hasX ? availableMana(seat, excluding: excludedSource).count - ability.cost.total : 0
            if ability.cost.hasX && x < 1 { continue }
            guard canPay(seat, ability.cost, extra: x, excluding: excludedSource),
                  var raw = score(ability.effects, seat: seat, x: x, precombat: true)
            else { continue }
            if let bonus = growthBonus(ability.effects, permanent: permanent, model: model, seat: seat, x: x) {
                raw += bonus
            } else {
                continue
            }
            guard raw - penalty >= 20 else { continue }
            let value = raw - penalty
            if best == nil || value > best!.score { best = (ability, value) }
        }
        return best?.ability
    }

    /// Podmínka „activate only if …“ (CR 602.5b) teď platí.
    func allows(_ limit: ActivationLimit, seat: Int) -> Bool {
        switch limit {
        case .controls(let filter, let minimum, let maximum):
            let count = battlefield.filter { $0.controller == seat && matches(filter, $0) }.count
            return count >= minimum && count <= (maximum ?? .max)
        case .totalPower(let minimum):
            return battlefield.filter { $0.controller == seat && $0.isCreature }.reduce(0) { $0 + max(0, $1.power) } >= minimum
        case .opponentDealtDamage(let minimum):
            return opponents(of: seat).contains { players[$0].damagedThisTurn >= minimum }
        case .attackedWith(let minimum):
            return players[seat].attackedWithThisTurn >= minimum
        case .opponentControls(let filter, let minimum):
            return opponents(of: seat).contains { other in battlefield.filter { $0.controller == other && matches(filter, $0) }.count >= minimum }
        case .opponentMoreLands:
            let lands = { (player: Int) in self.battlefield.filter { $0.controller == player && $0.types.contains(.land) }.count }
            return opponents(of: seat).contains { lands($0) > lands(seat) }
        case .graveyardCards(let minimum, let types, let opponent):
            let fits = { (card: Int) in types.isEmpty || !self.cards[card].typesInGraveyard.intersection(types).isEmpty }
            let seats = opponent ? opponents(of: seat) : [seat]
            return seats.contains { players[$0].graveyard.filter(fits).count >= minimum }
        case .graveyardCardTypes(let minimum):
            let types = players[seat].graveyard.reduce(CardTypes()) { $0.union(cards[$1].typesInGraveyard) }
            return types.rawValue.nonzeroBitCount >= minimum
        case .lifeAtLeast(let minimum):
            return players[seat].life >= minimum
        case .lifeAboveStart(let above):
            return players[seat].life >= startingLife + above
        case .opponentLifeAtMost(let maximum):
            return opponents(of: seat).contains { players[$0].life <= maximum }
        case .emptyHand:
            return players[seat].hand.isEmpty
        case .cardsInHand(let minimum, let maximum):
            let count = players[seat].hand.count
            return count >= (minimum ?? 0) && count <= (maximum ?? Int.max)
        case .spellsCast(let minimum):
            return players[seat].castThisTurn.count >= minimum
        case .createdToken:
            return players[seat].createdTokenThisTurn
        case .controlsCommander:
            return battlefield.contains { $0.controller == seat && $0.commanderSlot != nil }
        case .monarch:
            return monarch == seat
        case .sameNameLands(let minimum):
            let names = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.map { cards[$0.card].name }
            return Dictionary(grouping: names, by: { $0 }).values.contains { $0.count >= minimum }
        case .mainPhase:
            return true
        }
    }

    /// Monstrosity a adapt: `nil`, když by nic neudělaly (už monstrózní / už má žetony +1/+1), jinak hodnota
    /// spouštěče „when ~ becomes monstrous“ (s X = N).
    private func growthBonus(_ effects: [Effect], permanent: Permanent, model: EngineCard, seat: Int, x: Int) -> Double? {
        var bonus = 0.0
        for effect in effects {
            switch effect {
            case .monstrosity(let count):
                if permanent.monstrous { return nil }
                let added = count.isX ? x : amountValue(count, x: x, controller: seat)
                bonus += score(model.effects(.becomesMonstrous), seat: seat, x: added, precombat: true) ?? 0
            case .adapt:
                if permanent.counters > 0 { return nil }
            case .transform:
                // Zpátky na přední stranu ani na slabší druhou stranu ne.
                let front = cards[permanent.printed ?? permanent.card]
                guard !permanent.transformed, let back = front.back else { return nil }
                let gain = Double(back.power + back.toughness - front.power - front.toughness) + 3 * (back.value - front.value)
                if gain < 0 { return nil }
            case .levelUp:
                // Vyplatí se, jen když další pás (nová síla a schopnosti) je nejvýš tři úrovně daleko.
                let base = cards[permanent.printed ?? permanent.card]
                let level = permanent.named["level"] ?? 0
                guard let next = base.levelBands.first(where: { $0.minimum > level }) else { return nil }
                let distance = next.minimum - level
                if distance > 3 { return nil }
                bonus += 35 - 5 * Double(distance - 1)
            default:
                break
            }
        }
        return bonus
    }

    /// Class (CR 716.2a): další úroveň jako sorcery, když na ni po kouzlech zbývá mana.
    private func levelClasses(_ seat: Int) {
        for permanent in battlefield where permanent.controller == seat {
            let base = cards[permanent.printed ?? permanent.card]
            guard let next = base.classLevels.first(where: { $0.level == permanent.classLevel + 1 }),
                  canPay(seat, next.cost) else { continue }
            gainClassLevel(permanent.id)
        }
    }

    /// Suspend (CR 702.62): karty, které jinak seslat nejde nebo jsou daleko nad manou, když je na suspend mana.
    private func suspendCards(_ seat: Int) {
        var index = 0
        while index < players[seat].hand.count, !finished, players[seat].alive {
            let model = cards[players[seat].hand[index]]
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            guard let suspend = model.suspend, model.noManaCost || model.manaValue > lands + 2, canPay(seat, suspend.cost),
                  suspendCard(seat, handIndex: index) else { index += 1; continue }
        }
    }

    /// Channel (CR 207.2c): odhoď kartu z ruky za její schopnost, když se vyplatí. Země jen při dostatku zemí,
    /// ostatní karty, které AI v této fázi neseslala, když efekt teď za něco stojí.
    private func channelCards(_ seat: Int) {
        var index = 0
        while index < players[seat].hand.count, !finished, players[seat].alive {
            let card = players[seat].hand[index]
            let model = cards[card]
            guard let ability = model.channel.first else { index += 1; continue }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            let landsInHand = players[seat].hand.filter { cards[$0].isLand }.count
            let x = ability.cost.hasX ? availableMana(seat).count - ability.cost.total : 0
            guard !ability.cost.hasX || x >= 1, canPay(seat, ability.cost, extra: x),
                  let penalty = extraPenalty(ability.extra, seat: seat, source: nil),
                  let raw = score(ability.effects, seat: seat, x: x, precombat: true)
            else { index += 1; continue }
            // Země je cennější na bojišti, dokud jich hráč nemá dost (nebo jich nemá víc v ruce).
            let wanted = model.isLand ? lands >= 6 || (lands >= 4 && landsInHand >= 2) : raw - penalty >= 40
            guard wanted, raw - penalty >= 20, pay(seat, ability.cost, extra: x) else { index += 1; continue }
            players[seat].hand.remove(at: index)
            players[seat].graveyard.append(card)
            note(seat, "channel: odhazuje \(model.name)")
            payExtra(ability.extra, seat: seat, source: nil)
            push(ability.effects, controller: seat, source: nil, x: x)
            resolveStack()
        }
    }

    private func activate(_ permanent: Permanent, _ ability: Activated, seat: Int) {
        guard let index = index(of: permanent.id) else { return }
        var x = 0
        if let loyalty = ability.loyalty {
            battlefield[index].loyalty += loyalty
        } else {
            let animates = ability.effects.contains { if case .animate = $0 { true } else { false } }
            let excludedSource = ability.tap || animates ? permanent.id : nil
            x = ability.cost.hasX ? availableMana(seat, excluding: excludedSource).count - ability.cost.total : 0
            guard pay(seat, ability.cost, extra: x, excluding: excludedSource) else { return }
        }
        if let index = self.index(of: permanent.id) {
            battlefield[index].usedAbility = true
            if ability.tap { battlefield[index].tapped = true }
        }
        note(seat, "aktivuje \(cards[permanent.card].name)")
        payExtra(ability.extra, seat: seat, source: permanent.id)
        if ability.tap { watch(.becomesTapped, permanent) }
        let leaves = ability.sacrifice || ability.extra.contains(.exileSelf)
        let source: Int? = leaves ? nil : permanent.id
        if ability.sacrifice { sacrifice(permanent.id) } else if ability.extra.contains(.exileSelf) { remove(permanent.id, to: .exile) }
        push(ability.effects, controller: seat, source: source, x: x)
        resolveStack()
    }

    // MARK: - Boj

    func canBlock(_ blocker: Permanent, _ attacker: Permanent) -> Bool {
        guard blocker.isCreature, !blocker.tapped, !blocker.pacified, !blocker.cantBlock, !blocker.blockLocked else { return false }
        if cards[blocker.card].blocksOnlyFlyers && !attacker.has(.flying) { return false }
        if attacker.has(.unblockable) { return false }
        if attacker.protection & colorsOf(blocker) != 0 { return false }
        if attacker.has(.flying) && !blocker.has(.flying) && !blocker.has(.reach) { return false }
        // Nositele prstenu nemůžou blokovat bytosti s větší silou.
        if isRingBearer(attacker), blocker.power > attacker.power { return false }
        if attacker.has(.smallCantBlock), blocker.power < attacker.power { return false }
        // Únikové schopnosti (CR 702.36, 702.13, 702.118, 702.28, 702.31, 702.14).
        if attacker.has(.fear) && !blocker.types.contains(.artifact) && colorsOf(blocker) & ManaBit.black == 0 { return false }
        if attacker.has(.intimidate) && !blocker.types.contains(.artifact) && colorsOf(blocker) & colorsOf(attacker) == 0 { return false }
        if attacker.has(.skulk) && blocker.power > attacker.power { return false }
        if attacker.has(.shadow) != blocker.has(.shadow) { return false }
        if attacker.has(.horsemanship) && !blocker.has(.horsemanship) { return false }
        if combatRuleHosts && combatRulesForbid(blocker: blocker, attacker: attacker) { return false }
        let walks = cards[attacker.card].landwalk
        if !walks.isEmpty, battlefield.contains(where: { land in
            land.controller == blocker.controller && land.types.contains(.land) && walks.contains(where: cards[land.card].isType)
        }) { return false }
        return true
    }

    /// Zabije `source` v boji `target`? (zranění, deathtouch, indestructible)
    func kills(_ source: Permanent, _ target: Permanent) -> Bool {
        guard source.power > 0, !target.has(.indestructible) else { return false }
        return source.has(.deathtouch) || source.power >= target.toughness - target.damage
    }

    /// Udeří `first` dřív než `second` a zabije ho, takže zranění zpět nedostane?
    func strikesFirst(_ first: Permanent, _ second: Permanent) -> Bool {
        let fast = first.has(.firstStrike) || first.has(.doubleStrike)
        let slow = !second.has(.firstStrike) && !second.has(.doubleStrike)
        return fast && slow && kills(first, second)
    }

    private func blockers(of seat: Int, for attacker: Permanent) -> [Permanent] {
        battlefield.filter { $0.controller == seat && canBlock($0, attacker) }
    }

    /// Útok je bezpečný: žádný blok soupeře útočníka nezabije, leda výměnou výhodnou pro útočníka.
    func safeAttack(_ attacker: Permanent, on seat: Int) -> Bool {
        let blockers = blockers(of: seat, for: attacker)
        if attacker.has(.menace) && blockers.count < 2 { return true }
        for blocker in blockers {
            if strikesFirst(attacker, blocker) { continue }
            guard kills(blocker, attacker) else { continue }
            let trade = kills(attacker, blocker) && !strikesFirst(blocker, attacker)
            if !(trade && threat(blocker) >= threat(attacker)) { return false }
        }
        return true
    }

    /// Co dostane bytost, která útočí sama: +1/+1 za každý exalted a bonusy „attacks alone“.
    func aloneBonus(_ seat: Int) -> (power: Int, toughness: Int, keywords: Abilities) {
        var bonus = (power: 0, toughness: 0, keywords: Abilities())
        for permanent in battlefield where permanent.controller == seat {
            let model = cards[permanent.card]
            if permanent.has(.exalted) {
                bonus.power += 1
                bonus.toughness += 1
            }
            bonus.power += model.alonePower
            bonus.toughness += model.aloneToughness
            bonus.keywords.formUnion(model.aloneKeywords)
        }
        return bonus
    }

    /// Zranění, které bytost dá hráči, když útočí sama a projde.
    private func aloneDamage(_ attacker: Permanent, bonus: (power: Int, toughness: Int, keywords: Abilities)) -> Int {
        let power = max(0, attacker.power + bonus.power)
        return power * (attacker.has(.doubleStrike) || bonus.keywords.contains(.doubleStrike) ? 2 : 1)
    }

    private func attackPower(_ permanent: Permanent) -> Int {
        max(0, permanent.power) * (permanent.has(.doubleStrike) ? 2 : 1)
    }

    /// CR 700.8: jedna bytost může zastat právě jednu roli. Zkoušíme všechna dosažitelná obsazení čtyř rolí.
    func partySize(_ seat: Int) -> Int {
        let roles = ["cleric", "rogue", "warrior", "wizard"]
        var assignments: Set<Int> = [0]
        for creature in battlefield where creature.controller == seat && creature.isCreature {
            let model = cards[creature.card]
            var next = assignments
            for (role, subtype) in roles.enumerated() where model.isType(subtype) {
                let bit = 1 << role
                for used in assignments where used & bit == 0 {
                    let expanded = used | bit
                    if expanded == 0b1111 { return 4 }
                    next.insert(expanded)
                }
            }
            assignments = next
        }
        return assignments.map(\.nonzeroBitCount).max() ?? 0
    }

    /// Podmínka plné party platí při spuštění i při vyhodnocení (CR 603.4).
    func queuePartyCombat(_ seat: Int) {
        let sources = battlefield.filter { $0.controller == seat && cards[$0.card].partyCombat != nil }
        guard !sources.isEmpty, partySize(seat) == 4 else { return }
        for source in sources {
            switch cards[source.card].partyCombat {
            case .targetCreature:
                let colors = colorsOf(source)
                let eligible = battlefield.filter { partyCombatTarget($0, by: seat, colors: colors) }
                let friendly = eligible.filter { $0.controller == seat }
                let ready = friendly.filter { !$0.tapped && $0.canAct && !$0.has(.defender) && !$0.pacified }
                let best = (ready.isEmpty ? friendly : ready).max(by: { threat($0) < threat($1) })
                if let target = best ?? eligible.min(by: { threat($0) < threat($1) }) {
                    push([.partyCombat(target: target.id, sourceColors: colors)], controller: seat, source: source.id)
                }
            case .team:
                push([.partyCombat(target: nil, sourceColors: colorsOf(source))], controller: seat, source: source.id)
            case nil: break
            }
        }
    }

    private func partyCombatTarget(_ target: Permanent, by seat: Int, colors: ManaMask) -> Bool {
        // CR 702.16b: ochrana platí i vůči vlastním zdrojům, hexproof jen vůči soupeřům.
        guard target.isCreature, !target.has(.shroud), target.protection & colors == 0 else { return false }
        return target.controller == seat || targetable(target, by: seat)
    }

    func resolvePartyCombat(_ seat: Int, target: Int?, colors: ManaMask) {
        guard partySize(seat) == 4 else { return }
        if let target {
            guard let index = index(of: target), partyCombatTarget(battlefield[index], by: seat, colors: colors) else { return }
            if battlefield[index].controller != seat { payWard(seat, target) }
            guard let updated = self.index(of: target) else { return }
            battlefield[updated].tempPower += 1
            battlefield[updated].tempToughness += 1
            battlefield[updated].tempKeywords.insert(.flying)
        } else {
            for index in battlefield.indices where battlefield[index].controller == seat && battlefield[index].isCreature {
                addCounters(index, 1)
                battlefield[index].tempKeywords.insert(.deathtouch)
            }
        }
    }

    func combat(_ seat: Int) {
        queuePartyCombat(seat)
        applyCombatDoubling()
        crewVehicles(seat)
        resolveStack()
        guard !finished, players[seat].alive else { return }
        let ready = battlefield.filter {
            $0.controller == seat && $0.isCreature && !$0.tapped && $0.canAct && !$0.has(.defender) && !$0.pacified && !$0.attackLocked && $0.power > 0
        }
        let others = opponents(of: seat)
        guard !ready.isEmpty, !others.isEmpty else { return }
        var assignment: [(id: Int, defender: Int)] = []

        // 1. Smrtící útok: i když soupeř zablokuje největší útočníky, zbytek ho dorazí.
        var lethal: Int?
        for other in others {
            let blockerCount = battlefield.filter { $0.controller == other && $0.isCreature && !$0.tapped && !$0.pacified }.count
            let powers = ready.map(attackPower).sorted(by: >)
            let through = powers.dropFirst(blockerCount).reduce(0, +)
            let evasive = ready.filter { blockers(of: other, for: $0).isEmpty }.map(attackPower).reduce(0, +)
            if max(through, evasive) >= players[other].life,
               lethal == nil || playerThreat(other) > playerThreat(lethal!) {
                lethal = other
            }
        }
        // 1b. Smrtící útok jedinou bytostí (exalted, Rafiq): bez blokařů, na životy nebo 21 zranění od velitele.
        let bonus = aloneBonus(seat)
        let hasAloneBonus = bonus.power > 0 || !bonus.keywords.isEmpty
        var alone: (id: Int, defender: Int)?
        if lethal == nil && hasAloneBonus {
            for other in others {
                for attacker in ready where blockers(of: other, for: attacker).isEmpty {
                    let damage = aloneDamage(attacker, bonus: bonus)
                    let commander = attacker.commanderSlot.map { players[other].commanderDamage[attacker.owner * 2 + $0] + damage >= 21 } ?? false
                    if damage >= players[other].life || commander { alone = (attacker.id, other) }
                }
            }
        }
        if let lethal {
            assignment = ready.map { ($0.id, lethal) }
        } else if let alone {
            assignment = [alone]
        } else {
            // 2. Jinak každý útočník tam, kde je útok bezpečný: napřed na nejsilnějšího hráče.
            let order = others.sorted { lhs, rhs in
                let left = playerThreat(lhs), right = playerThreat(rhs)
                return left != right ? left > right : players[lhs].life < players[rhs].life
            }
            let myPower = ready.map(attackPower).reduce(0, +)
            for attacker in ready.sorted(by: { $0.power > $1.power }) {
                for other in order {
                    let defense = battlefield.filter { $0.controller == other && $0.isCreature && !$0.tapped }
                        .reduce(0) { $0 + max(0, $1.power) + max(0, $1.toughness) }
                    // Převaha: s víc než dvojnásobkem síly se útočí i přes bloky.
                    if safeAttack(attacker, on: other) || myPower >= 2 * max(1, defense) {
                        assignment.append((attacker.id, other))
                        break
                    }
                }
            }
            // 3. Obrana: když by protiútok nejsilnějšího soupeře byl smrtící, nechat doma blokaře.
            var incoming: [Int] = []
            for other in others {
                let powers = battlefield.filter { $0.controller == other && $0.isCreature && !$0.has(.defender) && !$0.pacified }
                    .map(attackPower).sorted(by: >)
                if powers.reduce(0, +) > incoming.reduce(0, +) { incoming = powers }
            }
            if incoming.reduce(0, +) >= players[seat].life {
                var needed = 0
                var left = incoming.reduce(0, +)
                for power in incoming where left >= players[seat].life {
                    left -= power
                    needed += 1
                }
                func home() -> Int {
                    battlefield.filter { permanent in
                        permanent.controller == seat && permanent.isCreature && !permanent.tapped && !permanent.pacified
                            && (permanent.has(.vigilance) || !assignment.contains { $0.id == permanent.id })
                    }.count
                }
                // Doma zůstanou ti s nejvyšší odolností.
                let byToughness = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }
                    .filter { !$0.has(.vigilance) }.sorted { $0.toughness > $1.toughness }
                for keeper in byToughness where home() < needed {
                    assignment.removeAll { $0.id == keeper.id }
                }
            }
        }
        // Útok jedinou bytostí s exalted/Rafiqem, když sama projde víc zranění než celý odhadovaný útok.
        var soloOption: [(id: Int, defender: Int)]?
        if alone == nil, lethal == nil, hasAloneBonus {
            let candidates = ready.flatMap { attacker in others.map { (attacker, $0) } }
                .filter { blockers(of: $0.1, for: $0.0).isEmpty || safeAttack($0.0, on: $0.1) }
            if let best = candidates.max(by: { aloneDamage($0.0, bonus: bonus) < aloneDamage($1.0, bonus: bonus) }) {
                soloOption = [(best.0.id, best.1)]
                let together = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }.map(attackPower).reduce(0, +)
                if aloneDamage(best.0, bonus: bonus) >= together { assignment = soloOption! }
            }
        }
        // Plánování: zkusmo dohrát útok podle odhadu, žádný útok, jen bezpečné útoky a všechno na jednoho.
        lastPlanningScores = []
        if plans(seat) && lethal == nil && alone == nil {
            assignment = chooseAttack(seat, heuristic: assignment, ready: ready, extra: soloOption)
        }
        if pilot != nil { assignment = pilotAttack(seat, ai: assignment, ready: ready, lethal: lethal != nil) }
        attack(seat, assignment)
    }

    /// Kandidáti na útok mimo odhad: žádný útok, jen bezpečné útoky a všichni na hlavního soupeře.
    private func chooseAttack(
        _ seat: Int, heuristic: [(id: Int, defender: Int)], ready: [Permanent], extra: [(id: Int, defender: Int)]? = nil
    ) -> [(id: Int, defender: Int)] {
        // Soupeři bez bytostí nemůžou blokovat ani vracet úder: útok všemi je jasná volba.
        let rivalsCreatures = battlefield.contains { $0.isCreature && $0.controller != seat && players[$0.controller].alive }
        if !rivalsCreatures && heuristic.count == ready.count { return heuristic }
        var options = [heuristic]
        func add(_ option: [(id: Int, defender: Int)]) {
            let key = Set(option.map { "\($0.id)>\($0.defender)" })
            if !options.contains(where: { Set($0.map { "\($0.id)>\($0.defender)" }) == key }) { options.append(option) }
        }
        add([])
        add(heuristic.filter { entry in
            ready.first { $0.id == entry.id }.map { safeAttack($0, on: entry.defender) } ?? false
        })
        if let target = preferredOpponent(seat) { add(ready.map { ($0.id, target) }) }
        if let extra { add(extra) }
        guard options.count > 1 else { return heuristic }
        let pick = bestOption(seat, count: options.count) { game, index in
            game.attack(seat, options[index])
            game.finishTurn(seat, from: .postcombatMain)
        }
        return options[pick]
    }

    /// Vyhlásí útok, nechá zablokovat a rozdá zranění.
    /// `planeswalkers`: útočník → id planeswalkera obránce, na kterého útočí (jinak útočí na hráče).
    func attack(_ seat: Int, _ chosen: [(id: Int, defender: Int)], planeswalkers: [Int: Int] = [:]) {
        guard declareAttack(seat, chosen, planeswalkers: planeswalkers) else { return }
        resolveStack()
        guard !finished, players[seat].alive else { return endCombat() }
        blockStep(seat)
        resolveStack()
        castCombatTricks(seat)
        castFogs(attacker: seat)
        breatheFire(seat)
        damageStep(seat)
    }

    /// Vyhlášení útoku; spouštěče zůstanou na zásobníku. `false` = nikdo neútočí.
    func declareAttack(_ seat: Int, _ chosen: [(id: Int, defender: Int)], planeswalkers: [Int: Int] = [:]) -> Bool {
        var assignment = chosen
        let others = opponents(of: seat)
        // Goad: vyprovokované bytosti útočí povinně, a když to jde, ne na toho, kdo je vyprovokoval.
        for creature in battlefield where creature.controller == seat && creature.isCreature {
            guard let goader = creature.goadedBy, !creature.tapped, creature.canAct, !creature.has(.defender), !creature.pacified,
                  !creature.attackLocked else { continue }
            let allowed = others.filter { $0 != goader }
            let current = assignment.first { $0.id == creature.id }?.defender
            if let current, allowed.isEmpty || current != goader { continue }
            let target = allowed.min { players[$0].life < players[$1].life } ?? goader
            assignment.removeAll { $0.id == creature.id }
            assignment.append((creature.id, target))
        }
        // „~ attacks each combat if able“ (CR 508.1d): útočí vždy, když může.
        let forced = combatRuleHosts && forcedToAttack(seat)
        for creature in battlefield where creature.controller == seat && creature.isCreature && (forced || cards[creature.card].mustAttack) {
            guard creature.goadedBy == nil, !creature.tapped, creature.canAct, !creature.has(.defender), !creature.pacified,
                  !creature.attackLocked,
                  !assignment.contains(where: { $0.id == creature.id }),
                  let target = preferredOpponent(seat) ?? others.first else { continue }
            assignment.append((creature.id, target))
        }
        // Propaganda a spol.: za každého útočníka na chráněného hráče se platí; na koho nezbyde mana, neútočí.
        for other in others {
            let tax = battlefield.filter { $0.controller == other }.reduce(0) { $0 + cards[$1.card].attackTax }
            guard tax > 0 else { continue }
            var mine = assignment.filter { $0.defender == other }.compactMap { entry in battlefield.first { $0.id == entry.id } }
                .sorted { $0.power > $1.power }
            let affordable = availableMana(seat).count / tax
            while mine.count > affordable, let dropped = mine.popLast() {
                assignment.removeAll { $0.id == dropped.id }
            }
            if !mine.isEmpty { pay(seat, EngineCost(generic: tax * mine.count)) }
        }
        assignment = applyAttackRules(seat, assignment)
        guard !assignment.isEmpty else { return false }
        players[seat].attackedWithThisTurn += assignment.count

        for entry in assignment {
            guard let index = index(of: entry.id) else { continue }
            battlefield[index].attacking = entry.defender
            battlefield[index].attackingPermanent = planeswalkers[entry.id].flatMap { id in
                battlefield.first { $0.id == id && $0.controller == entry.defender && $0.types.contains(.planeswalker) }?.id
            }
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
            if !battlefield[index].has(.vigilance) { battlefield[index].tapped = true }
        }
        refreshStatics()
        note(seat, "útočí: " + assignment.map { entry in
            "\(battlefield.first { $0.id == entry.id }.map { cards[$0.card].name } ?? "?") na \(names[entry.defender])"
        }.joined(separator: ", "))
        // Exalted a „attacks alone“ (Rafiq): útočí-li jediná bytost, dostane bonusy.
        if assignment.count == 1, let index = index(of: assignment[0].id) {
            let bonus = aloneBonus(seat)
            battlefield[index].tempPower += bonus.power
            battlefield[index].tempToughness += bonus.toughness
            battlefield[index].tempKeywords.formUnion(bonus.keywords)
        }
        applyAttackKeywords(seat, assignment)
        // Annihilator N: obránce obětuje N permanentů (ty nejméně cenné).
        for entry in assignment {
            guard let attacker = battlefield.first(where: { $0.id == entry.id }) else { continue }
            let count = cards[attacker.card].annihilator
            guard count > 0, players[entry.defender].alive else { continue }
            let victims = battlefield.filter { $0.controller == entry.defender && $0.attachedTo == nil }
                .sorted { threat($0) < threat($1) }.prefix(count).map(\.id)
            for id in victims { sacrifice(id) }
            note(entry.defender, "obětuje \(victims.count) permanentů (annihilator)")
        }
        trigger(.youAttack, of: seat)
        for permanent in battlefield where players[permanent.controller].alive {
            guard let effects = cards[permanent.card].triggers[.attackersVsOpponents],
                  assignment.contains(where: { $0.defender != permanent.controller }) else { continue }
            push(effects, controller: permanent.controller, source: permanent.id)
        }
        for entry in assignment where players[entry.defender].alive {
            trigger(.attackedYou, of: entry.defender)
        }
        batchFired = []
        for entry in assignment {
            guard let attacker = battlefield.first(where: { $0.id == entry.id }) else { continue }
            push(cards[attacker.card].effects(.attack), controller: seat, source: attacker.id)
            // Prsten úrovně 2: když nositel útočí, lízni a odhoď.
            if isRingBearer(attacker, level: 2) { push([.draw(.fixed(1)), .discardSelf(1)], controller: seat, source: attacker.id) }
            for attached in battlefield where attached.attachedTo == attacker.id && attached.controller == seat {
                push(cards[attached.card].effects(.hostAttacks), controller: seat, source: attacker.id)
            }
            watch(.attacks, attacker)
            if !attacker.has(.vigilance) { watch(.becomesTapped, attacker) }
        }
        return true
    }

    /// Bloky a spouštěče na blokování (po vyhodnocení spouštěčů útoku); spouštěče bloků zůstanou na zásobníku.
    func blockStep(_ seat: Int) {
        if aims == nil { castProtectionBeforeBlocks(seat) }
        if scriptedBlocks == nil { respondToAttack(seat) }
        if let scripted = scriptedBlocks {
            for pair in scripted {
                guard let index = index(of: pair.attacker), battlefield[index].attacking != nil,
                      battlefield.contains(where: { $0.id == pair.blocker }) else { continue }
                battlefield[index].blockedBy.append(pair.blocker)
                battlefield[index].blocked = true
            }
        } else {
            for defender in opponents(of: seat) {
                declareBlocks(defender)
            }
        }
        lastBlocks = battlefield.filter { $0.attacking != nil }.flatMap { attacker in attacker.blockedBy.map { (attacker.id, $0) } }
        // „Whenever ~ blocks“ / „whenever ~ becomes blocked“ (jednou za útok, CR 509.3c/d).
        for attacker in battlefield where attacker.attacking != nil && !attacker.blockedBy.isEmpty {
            if let effects = cards[attacker.card].triggers[.becomesBlocked] { push(effects, controller: attacker.controller, source: attacker.id) }
            for id in attacker.blockedBy {
                guard let blocker = battlefield.first(where: { $0.id == id }), let effects = cards[blocker.card].triggers[.blocks] else { continue }
                push(effects, controller: blocker.controller, source: blocker.id)
            }
        }
        applyAfflict()
    }

    /// Bojové zranění (first strike a běžné) a konec boje.
    func damageStep(_ seat: Int) {
        let blockerIds = Set(battlefield.flatMap(\.blockedBy))
        let strikers = battlefield.filter { $0.attacking != nil || blockerIds.contains($0.id) }
        if strikers.contains(where: { $0.has(.firstStrike) || $0.has(.doubleStrike) }) {
            combatDamage(first: true)
        }
        if !finished { combatDamage(first: false) }
        endCombat()
    }

    /// Firebreathing po blokování: zbylá mana do síly neblokovaných útočníků (a do zabití jediného blokaře).
    private func breatheFire(_ seat: Int) {
        for attacker in battlefield where attacker.controller == seat && attacker.attacking != nil {
            guard let cost = cards[attacker.card].firebreathing else { continue }
            var target = Int.max
            if !attacker.blockedBy.isEmpty && !attacker.has(.trample) {
                guard attacker.blockedBy.count == 1, let blocker = battlefield.first(where: { $0.id == attacker.blockedBy[0] }),
                      !attacker.has(.deathtouch) else { continue }
                target = max(0, blocker.toughness - blocker.damage)
                // Jen když na zabití blokaře mana opravdu stačí.
                guard availableMana(seat).count >= (target - attacker.power) * max(1, cost.total) else { continue }
            }
            var pumps = 0
            while pumps < 20, let before = index(of: attacker.id), battlefield[before].power < target, pay(seat, cost) {
                // Placení může obětovat poklad, a tím posunout pořadí permanentů: index se hledá znovu.
                guard let index = index(of: attacker.id) else { break }
                battlefield[index].tempPower += 1
                pumps += 1
            }
            if pumps > 0 { note(seat, "\(cards[attacker.card].name) +\(pumps)/+0 (firebreathing)") }
        }
    }

    /// Pořadí blokařů pro zranění: napřed ti nejcennější, které útočník opravdu zabije, pak ostatní.
    private func damageOrder(_ attacker: Permanent, _ blockers: [Permanent]) -> [Permanent] {
        guard blockers.count > 1 else { return blockers }
        var budget = attacker.power
        var killed: [Permanent] = []
        var rest: [Permanent] = []
        for blocker in blockers.sorted(by: { threat($0) > threat($1) }) {
            let need = attacker.has(.deathtouch) ? 1 : max(1, blocker.toughness - blocker.damage)
            if need <= budget && !blocker.has(.indestructible) {
                killed.append(blocker)
                budget -= need
            } else {
                rest.append(blocker)
            }
        }
        return killed + rest
    }

    private func groupMatches(_ filter: String?, _ creature: Permanent) -> Bool {
        guard let filter else { return true }
        let model = cards[creature.card]
        switch filter {
        case "artifact": return creature.types.contains(.artifact)
        case "colorless": return model.cost.colored.isEmpty
        default: return model.subtypes.contains(filter)
        }
    }

    func endCombat() {
        exileCombatTokens()
        // Prsten úrovně 3: kdo zablokoval nositele, na konci boje tu bytost obětuje.
        var sacrificed: [Int] = []
        for attacker in battlefield where attacker.attacking != nil && isRingBearer(attacker, level: 3) {
            sacrificed += attacker.blockedBy
        }
        for id in sacrificed where index(of: id) != nil {
            if let blocker = battlefield.first(where: { $0.id == id }) { note(blocker.controller, "obětuje \(cards[blocker.card].name) (Prsten)") }
            sacrifice(id)
        }
        for index in battlefield.indices {
            battlefield[index].attacking = nil
            battlefield[index].blockedBy = []
            battlefield[index].blocked = false
        }
        refreshStatics()
    }

    /// CR 702.2c, 702.19b: započítá se označené zranění; zbývající smrtelné zranění může deathtouch snížit na 1.
    private func remainingLethalDamage(on blocker: Permanent, from attacker: Permanent) -> Int {
        let remaining = max(0, blocker.toughness - blocker.damage)
        return attacker.has(.deathtouch) ? min(1, remaining) : remaining
    }

    /// Zranění, které hráči projde při současných blocích.
    private func unblockedDamage(to seat: Int) -> Int {
        var total = 0
        for attacker in battlefield where attacker.attacking == seat {
            if !attacker.blocked {
                total += attackPower(attacker)
            } else if attacker.has(.trample) {
                let absorbed = attacker.blockedBy.compactMap { id in battlefield.first { $0.id == id } }
                    .reduce(0) { $0 + remainingLethalDamage(on: $1, from: attacker) }
                total += max(0, attackPower(attacker) - absorbed)
            }
        }
        return total
    }

    private func commanderLethal(to seat: Int) -> Int? {
        for attacker in battlefield where attacker.attacking == seat && attacker.blockedBy.isEmpty {
            guard let slot = attacker.commanderSlot else { continue }
            if players[seat].commanderDamage[attacker.owner * 2 + slot] + attackPower(attacker) >= 21 { return attacker.id }
        }
        return nil
    }

    private func declareBlocks(_ seat: Int) {
        let attackers = battlefield.filter { $0.attacking == seat }.sorted { threat($0) > threat($1) }
        guard !attackers.isEmpty else { return }
        var used = Set<Int>()
        var pairs: [(attacker: Int, blocker: Int)] = []
        let blockLimit = combatLimit(attack: false)
        func free(for attacker: Permanent) -> [Permanent] {
            if let blockLimit, used.count >= blockLimit { return [] }
            return blockers(of: seat, for: attacker).filter { !used.contains($0.id) }
        }
        func block(_ attacker: Permanent, with blocker: Permanent) {
            if let blockLimit, used.count >= blockLimit { return }
            used.insert(blocker.id)
            pairs.append((attacker.id, blocker.id))
            if pilot == nil { note(seat, "blokuje \(cards[attacker.card].name) bytostí \(cards[blocker.card].name)") }
            if let index = index(of: attacker.id) {
                battlefield[index].blockedBy.append(blocker.id)
                battlefield[index].blocked = true
            }
        }
        // 1. Výhodné bloky: zabít a přežít, ustát, nebo výměna za cennějšího útočníka.
        for attacker in attackers where !attacker.has(.menace) {
            let candidates = free(for: attacker)
            let winners = candidates.filter { blocker in
                (kills(blocker, attacker) && !strikesFirst(attacker, blocker)) && (!kills(attacker, blocker) || strikesFirst(blocker, attacker))
            }
            if let pick = winners.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
                continue
            }
            let walls = candidates.filter { !kills(attacker, $0) }
            if attacker.power >= 2, let pick = walls.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
                continue
            }
            let trades = candidates.filter { kills($0, attacker) && !strikesFirst(attacker, $0) && threat($0) <= threat(attacker) }
            if let pick = trades.min(by: { threat($0) < threat($1) }) {
                block(attacker, with: pick)
            }
        }
        // 1b. Dvojblok: dvě bytosti společně zabijí silného útočníka a ztratí méně, než on stojí (i proti menace).
        for attacker in attackers where battlefield.first(where: { $0.id == attacker.id })?.blockedBy.isEmpty ?? false {
            guard !attacker.has(.indestructible), !attacker.has(.firstStrike), !attacker.has(.doubleStrike) else { continue }
            let candidates = free(for: attacker)
            guard candidates.count >= 2 else { continue }
            var best: (Permanent, Permanent, Double)?
            for (index, first) in candidates.enumerated() {
                for second in candidates[(index + 1)...] {
                    let pair = [first, second]
                    let deadly = pair.contains { $0.has(.deathtouch) } || pair.reduce(0) { $0 + max(0, $1.power) } >= attacker.toughness - attacker.damage
                    guard deadly else { continue }
                    // Útočník rozdělí zranění tak, aby zabil co nejcennější blokaře (jako v `combatDamage`).
                    var left = attacker.has(.deathtouch) ? Int.max / 4 : attacker.power
                    var loss = 0.0
                    for blocker in pair.sorted(by: { threat($0) > threat($1) }) {
                        let need = attacker.has(.deathtouch) ? 1 : max(1, blocker.toughness - blocker.damage)
                        guard left >= need, !blocker.has(.indestructible) else { continue }
                        left -= need
                        loss += threat(blocker)
                    }
                    if threat(attacker) > loss + 0.5, best == nil || loss < best!.2 { best = (first, second, loss) }
                }
            }
            if let best {
                block(attacker, with: best.0)
                block(attacker, with: best.1)
            }
        }
        // 2. Přežít: dokud je útok smrtící (životy, jed nebo 21 od velitele), házet do cesty nejlevnější bytosti.
        var rounds = 0
        while rounds < 30 {
            rounds += 1
            let damage = unblockedDamage(to: seat)
            let infect = battlefield.filter { $0.attacking == seat && $0.blockedBy.isEmpty && $0.has(.infect) }.map(attackPower).reduce(0, +)
            let commander = commanderLethal(to: seat)
            guard damage >= players[seat].life || players[seat].poison + infect >= 10 || commander != nil else { break }
            let open = battlefield.filter { $0.attacking == seat && $0.blockedBy.isEmpty }
            let target = commander.flatMap { id in open.first { $0.id == id } } ?? open.max { attackPower($0) < attackPower($1) }
            guard let target else { break }
            let candidates = free(for: target).sorted { threat($0) < threat($1) }
            let needed = target.has(.menace) ? 2 : 1
            guard candidates.count >= needed else {
                // Tohohle zablokovat nejde; zkusit dalšího, jinak konec.
                let rest = open.filter { $0.id != target.id && free(for: $0).count >= ($0.has(.menace) ? 2 : 1) }
                guard let other = rest.max(by: { attackPower($0) < attackPower($1) }) else { break }
                for blocker in free(for: other).sorted(by: { threat($0) < threat($1) }).prefix(other.has(.menace) ? 2 : 1) {
                    block(other, with: blocker)
                }
                continue
            }
            for blocker in candidates.prefix(needed) { block(target, with: blocker) }
        }
        // Trénink pilota: bloky se zapíšou až po volbě (návrh AI, nebo oprava).
        guard pilot != nil else { return }
        let chosen = pilotBlocks(seat, attackers: attackers, ai: pairs)
        for index in battlefield.indices where battlefield[index].attacking == seat {
            battlefield[index].blockedBy = chosen.filter { $0.attacker == battlefield[index].id }.map(\.blocker)
            battlefield[index].blocked = !battlefield[index].blockedBy.isEmpty
        }
        for pair in chosen {
            guard let attacker = battlefield.first(where: { $0.id == pair.attacker }),
                  let blocker = battlefield.first(where: { $0.id == pair.blocker }) else { continue }
            note(seat, "blokuje \(cards[attacker.card].name) bytostí \(cards[blocker.card].name)")
        }
    }

    /// Pro testy: oba kroky bojového zranění nad ručně postaveným bojem.
    func testCombatDamage() {
        combatDamage(first: true)
        combatDamage(first: false)
    }

    private func combatDamage(first: Bool) {
        if fogged { return }
        struct Hit {
            var source: Int
            var creature: Int?
            var player: Int?
            var amount: Int
            /// Zranění planeswalkerovi, na kterého bytost útočí (CR 120.3c: ubírá věrnost).
            var planeswalker: Int?
        }
        /// Kam jde zranění nezablokovaného (nebo tramplujícího) útočníka: planeswalker, přebytek s trample jeho ovladateli (CR 702.19c).
        func unblockedHits(_ attacker: Permanent, _ defender: Int, _ amount: Int) -> [Hit] {
            guard let target = attacker.attackingPermanent else { return [Hit(source: attacker.id, player: defender, amount: amount)] }
            guard let walker = battlefield.first(where: { $0.id == target }) else { return [] }
            guard attacker.has(.trample) else { return [Hit(source: attacker.id, amount: amount, planeswalker: target)] }
            let absorbed = min(amount, max(0, walker.loyalty))
            var hits = absorbed > 0 ? [Hit(source: attacker.id, amount: absorbed, planeswalker: target)] : []
            if amount > absorbed { hits.append(Hit(source: attacker.id, player: defender, amount: amount - absorbed)) }
            return hits
        }
        func strikes(_ permanent: Permanent) -> Bool {
            let fast = permanent.has(.firstStrike) || permanent.has(.doubleStrike)
            return first ? fast : (!permanent.has(.firstStrike) || permanent.has(.doubleStrike))
        }
        var hits: [Hit] = []
        for attacker in battlefield {
            guard let defender = attacker.attacking else { continue }
            // Útočník řadí blokaře tak, aby zabil ty nejcennější.
            let blockers = damageOrder(attacker, attacker.blockedBy.compactMap { id in battlefield.first { $0.id == id } })
            if strikes(attacker) && attacker.power > 0 {
                if !attacker.blocked {
                    hits += unblockedHits(attacker, defender, attacker.power)
                } else {
                    var left = attacker.power
                    for (position, blocker) in blockers.enumerated() {
                        let lethal = remainingLethalDamage(on: blocker, from: attacker)
                        let last = position == blockers.count - 1 && !attacker.has(.trample)
                        let dealt = last ? left : min(left, lethal)
                        if dealt > 0 { hits.append(Hit(source: attacker.id, creature: blocker.id, amount: dealt)) }
                        left -= dealt
                    }
                    if attacker.has(.trample) && left > 0 {
                        hits += unblockedHits(attacker, defender, left)
                    }
                }
            }
            for blocker in blockers where strikes(blocker) && blocker.power > 0 {
                hits.append(Hit(source: blocker.id, creature: attacker.id, amount: blocker.power))
            }
        }
        var damagedPlayers: [(source: Permanent, player: Int)] = []
        for var hit in hits {
            guard let source = battlefield.first(where: { $0.id == hit.source }) else { continue }
            let from = DamageFrom(controller: source.controller, permanent: source, colors: colorsOf(source), combat: true)
            if let creature = hit.creature {
                // Ochrana před barvou zdroje: bojové zranění se předejde, lifelink nic nedá.
                if let target = battlefield.first(where: { $0.id == creature }), target.protection & colorsOf(source) != 0 { continue }
                hit.amount = dealDamage(creature, hit.amount, deathtouch: source.has(.deathtouch), from: from)
                if hit.amount == 0 { continue }
            } else if let target = hit.planeswalker, let index = index(of: target) {
                hit.amount = replacedDamage(hit.amount, from: from, to: .permanent(battlefield[index]))
                if hit.amount == 0 { continue }
                battlefield[index].loyalty -= hit.amount
                note(battlefield[index].controller, "\(cards[battlefield[index].card].name) dostává \(hit.amount) zranění od \(cards[source.card].name)")
            } else if let player = hit.player, players[player].alive {
                hit.amount = replacedDamage(hit.amount, from: from, to: .player(player))
                if hit.amount == 0 { continue }
                note(player, "dostává \(hit.amount) zranění od \(cards[source.card].name)\(source.has(.infect) ? " (jed)" : "")")
                players[player].damagedThisTurn += hit.amount
                if source.has(.infect) {
                    players[player].poison += hit.amount
                } else {
                    loseLife(player, hit.amount, cause: .combat)
                }
                players[player].poison += cards[source.card].toxic
                if let slot = source.commanderSlot {
                    players[player].commanderDamage[source.owner * 2 + slot] += hit.amount
                }
                if monarch == player { monarch = source.controller }
                damagedPlayers.append((source, player))
            }
            if source.has(.lifelink) { gainLife(source.controller, hit.amount) }
        }
        // „One or more … deal combat damage to a player“: jednou za každého zraněného hráče.
        var groupHits = Set<[Int]>()
        for entry in damagedPlayers where players[entry.source.controller].alive {
            let owner = entry.source.controller
            for permanent in battlefield where permanent.controller == owner {
                let model = cards[permanent.card]
                guard let effects = model.triggers[.groupCombatDamage], groupMatches(model.groupDamageFilter, entry.source),
                      groupHits.insert([permanent.id, entry.player]).inserted else { continue }
                push(effects, controller: owner, source: permanent.id)
            }
        }
        for entry in damagedPlayers where players[entry.source.controller].alive {
            let owner = entry.source.controller
            push(cards[entry.source.card].effects(.combatDamage), controller: owner, source: entry.source.id)
            for attached in battlefield where attached.attachedTo == entry.source.id && attached.controller == owner {
                push(cards[attached.card].effects(.hostCombatDamage), controller: owner, source: entry.source.id)
            }
            for permanent in battlefield where permanent.controller == owner {
                let model = cards[permanent.card]
                guard let effects = model.triggers[.teamCombatDamage], groupMatches(model.teamDamageFilter, entry.source),
                      !model.teamDamageCountersOnly || entry.source.counters > 0 else { continue }
                push(effects, controller: owner, source: permanent.id)
            }
            if isArmy(entry.source) { trigger(.armyCombatDamage, of: owner) }
            // Prsten úrovně 4: když nositel zraní hráče, každý soupeř ztratí 3 životy.
            if isRingBearer(entry.source, level: 4) { push([.loseLifeOpponents(.fixed(3))], controller: owner, source: entry.source.id) }
        }
        checkState()
        resolveStack()
    }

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
