import Foundation

// Akce s vlastním klíčovým slovem (explore, connive, discover, hideaway, cascade, amass, Prsten …) a jejich pomůcky.

extension EngineGame {
    /// Suspend (CR 702.62a): na začátku údržby sundej časový žeton; po posledním kartu sešli zdarma, bytost má haste.
    func tickSuspended(_ seat: Int) {
        var index = 0
        while index < players[seat].suspended.count, players[seat].alive, !finished {
            players[seat].suspended[index].time -= 1
            guard players[seat].suspended[index].time <= 0 else { index += 1; continue }
            let card = players[seat].suspended.remove(at: index).card
            note(seat, "poslední časový žeton: sesílá \(cards[card].name) zdarma")
            players[seat].playable.append(PlayableExile(card: card, window: .thisTurn, since: players[seat].turns, spellsOnly: true, free: true))
            if cast(seat, card: card, handIndex: nil, commanderSlot: nil, exileIndex: players[seat].playable.count - 1) {
                if let permanent = battlefield.lastIndex(where: { $0.card == card && $0.controller == seat }) {
                    battlefield[permanent].baseKeywords.insert(.haste)
                }
            } else {
                players[seat].playable.removeLast()
                players[seat].graveyard.append(card)
            }
        }
    }

    /// Suspend z ruky (CR 702.62a: kdykoli můžeš seslat sorcery).
    @discardableResult
    func suspendCard(_ seat: Int, handIndex: Int) -> Bool {
        let card = players[seat].hand[handIndex]
        guard let suspend = cards[card].suspend, pay(seat, suspend.cost) else { return false }
        players[seat].hand.remove(at: handIndex)
        players[seat].suspended.append((card, suspend.count))
        note(seat, "suspenduje \(cards[card].name) (\(suspend.count) časových žetonů)")
        return true
    }

    func bestOwnCreature(_ seat: Int) -> Int? {
        battlefield.filter { $0.controller == seat && $0.isCreature }.max { threat($0) < threat($1) }?.id
    }

    /// Explore (CR 701.44a). Nezemi nechá nahoře, jen když se brzy dá seslat.
    func explore(_ seat: Int, creature: Int?) {
        guard let top = players[seat].library.last else { return }
        let model = cards[top]
        if model.isLand {
            players[seat].hand.append(players[seat].library.removeLast())
            note(seat, "prozkoumává (explore): \(model.name) do ruky")
        } else {
            if let creature, let index = index(of: creature) { addCounters(index, 1) }
            let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            let keep = model.manaValue <= lands + 2 && model.support != .none
            if !keep { players[seat].graveyard.append(players[seat].library.removeLast()) }
            note(seat, "prozkoumává (explore): \(model.name) \(keep ? "nechává nahoře" : "do hřbitova"), +1/+1")
        }
        refreshStatics()
    }

    /// Connive (CR 701.50a): žeton +1/+1 za každou odhozenou nezemi (i když bytost mezitím zmizela, žetony se nedají).
    func connive(_ seat: Int, count: Int, creature: Int?) {
        draw(seat, count)
        let before = players[seat].graveyard.count
        discard(seat, count)
        let nonlands = players[seat].graveyard.suffix(from: min(before, players[seat].graveyard.count)).filter { !cards[$0].isLand }.count
        if let creature, let index = index(of: creature), nonlands > 0 { addCounters(index, nonlands) }
        refreshStatics()
    }

    /// Discover N (CR 701.57a): AI sešle nalezenou kartu zdarma, pokud jde o něco, čemu engine rozumí; jinak do ruky.
    func discover(_ seat: Int, limit: Int) {
        var exiled: [Int] = []
        var found: Int?
        while let card = players[seat].library.popLast() {
            let model = cards[card]
            if !model.isLand && model.manaValue <= limit {
                found = card
                break
            }
            exiled.append(card)
        }
        if let found {
            note(seat, "objevuje (discover \(limit)): \(cards[found].name)")
            // CR 608.2g: kouzlo počká na zásobníku, dokud nedoběhne celý původní efekt.
            let model = cards[found]
            let playable = model.support != .none && (model.isPermanent || model.modes.first?.isEmpty == false)
                && extraPenalty(model.castExtra, seat: seat, source: nil) != nil
            if !playable || !putOnStack(seat, card: found, handIndex: nil, commanderSlot: nil, x: 0, mode: 0, free: true) {
                players[seat].hand.append(found)
            }
        }
        players[seat].library.insert(contentsOf: exiled.shuffled(using: &random), at: 0)
    }

    /// Hideaway N (CR 702.75a): z N vrchních karet vyhostí lícem dolů tu, kterou nejvíc chce zahrát později
    /// (nejdražší čtené kouzlo, jinak první), zbytek jde dospod knihovny v náhodném pořadí.
    func hideaway(_ seat: Int, count: Int, source: Int?) {
        var looked: [Int] = []
        for _ in 0..<max(0, count) {
            guard let card = players[seat].library.popLast() else { break }
            looked.append(card)
        }
        guard !looked.isEmpty else { return }
        let spells = looked.filter { !cards[$0].isLand && cards[$0].support != .none }
        let pick = spells.max { cards[$0].manaValue < cards[$1].manaValue } ?? looked[0]
        looked.removeAll { $0 == pick }
        players[seat].library.insert(contentsOf: looked.shuffled(using: &random), at: 0)
        // Zdroj už odešel: karta zůstane v exilu bez možnosti ji zahrát (CR 607.2a).
        if let source, let index = index(of: source) { battlefield[index].hidden = pick }
        note(seat, "hideaway: vyhošťuje kartu lícem dolů")
    }

    /// Zahraje kartu ukrytou přes hideaway: kouzlo zdarma, zemi jen s volným zahráním země (CR 305.2).
    func playHidden(_ seat: Int, source: Int?) {
        guard let source, let index = index(of: source), let card = battlefield[index].hidden else { return }
        let model = cards[card]
        if model.isLand {
            let allowed = 1 + battlefield.filter { $0.controller == seat }.reduce(0) { $0 + cards[$1.card].extraLands }
            guard players[seat].landsPlayed < allowed else { return }
            battlefield[index].hidden = nil
            players[seat].landsPlayed += 1
            note(seat, "hraje ukrytou zemi \(model.name)")
            enter(card, controller: seat)
            return
        }
        battlefield[index].hidden = nil
        note(seat, "hraje ukrytou kartu \(model.name) zdarma")
        players[seat].hand.append(card)
        if !putOnStack(seat, card: card, handIndex: players[seat].hand.count - 1, commanderSlot: nil, x: 0, mode: 0, free: true) {
            // Nejde seslat (např. bez cíle): CR 702.75 ji nechá v exilu.
            players[seat].hand.removeLast()
        }
    }

    /// Index modelu druhé strany karty v `cards` (přidá se jednou).
    func side(_ card: Int) -> Int? {
        if let known = sides[card] { return known }
        guard let back = cards[card].back else { return nil }
        cards.append(back)
        sides[card] = cards.count - 1
        return cards.count - 1
    }

    /// Transform (CR 701.27, 712.8): přední strana ↔ druhá. Nové věrnosti dostane planeswalker z druhé strany
    /// (zjednodušení „exile, then return transformed“, CR 712.14a).
    func transform(_ index: Int) {
        let real = battlefield[index].printed ?? battlefield[index].card
        let front = cards[real]
        guard let back = front.back, front.layout != "modal_dfc" else { return }
        if battlefield[index].transformed {
            become(index, model: front)
        } else {
            become(index, model: back)
            if back.types.contains(.planeswalker) && !front.types.contains(.planeswalker) { battlefield[index].loyalty = back.loyalty }
        }
        battlefield[index].transformed.toggle()
        note(battlefield[index].controller, "otáčí \(front.name) na \(cards[battlefield[index].card].name)")
        refreshStatics()
    }

    /// Level up (CR 711.2): podle počtu žetonů úrovně platí nejvyšší dosažený pás.
    func refreshBand(_ index: Int) {
        let base = cards[battlefield[index].printed ?? battlefield[index].card]
        guard !base.levelBands.isEmpty else { return }
        let level = battlefield[index].named["level"] ?? 0
        let band = base.levelBands.last { $0.minimum <= level }
        guard (band?.minimum ?? 0) != battlefield[index].band else { return }
        become(index, model: band?.model ?? base)
        battlefield[index].band = band?.minimum ?? 0
        note(battlefield[index].controller, "\(base.name) má úroveň \(level)")
    }

    /// Class (CR 716.2a): zaplať náklad další úrovně, karta dostane její schopnosti a spustí „becomes level N“.
    @discardableResult
    func gainClassLevel(_ id: Int) -> Bool {
        guard let start = index(of: id) else { return false }
        let seat = battlefield[start].controller
        let base = cards[battlefield[start].printed ?? battlefield[start].card]
        let next = battlefield[start].classLevel + 1
        guard let level = base.classLevels.first(where: { $0.level == next }), pay(seat, level.cost),
              let index = index(of: id) else { return false }
        become(index, model: level.model)
        battlefield[index].classLevel = next
        note(seat, "\(base.name): úroveň \(next)")
        push(level.model.levelTriggers[next] ?? [], controller: seat, source: id)
        refreshStatics()
        resolveStack()
        return true
    }

    /// Kouzlo, které jde zkopírovat: nejvyšší instant nebo sorcery na zásobníku (u `own` jen hráče `seat`).
    func copyableSpell(_ seat: Int, own: Bool) -> Int? {
        stack.lastIndex { item in
            guard let card = item.card, !cards[card].types.isDisjoint(with: [.instant, .sorcery]) else { return false }
            return !own || item.controller == seat
        }
    }

    /// Kopie kouzla (CR 707.10): stejné efekty i X, ovládá ji ten, kdo kopíruje; neseslala se (žádné spouštěče
    /// seslání ani storm) a po vyhodnocení nikam nejde (CR 707.10a).
    func copySpell(_ seat: Int, count: Int, own: Bool) {
        guard let position = copyableSpell(seat, own: own) else { return }
        let original = stack[position]
        for _ in 0..<min(max(0, count), 20) {
            stack.append(StackItem(
                uid: nextId, controller: seat, card: nil, effects: original.effects, source: nil, x: original.x,
                counterTarget: original.counterTarget
            ))
            nextId += 1
        }
        note(seat, "kopíruje \(original.card.map { cards[$0].name } ?? "kouzlo")\(count > 1 ? " \(count)×" : "")")
    }

    /// Impulse: vrchní karty knihovny jdou do exilu a hráč je smí zahrát, dokud platí `window`.
    func impulse(_ seat: Int, count: Int, window: ImpulseWindow, spellsOnly: Bool, free: Bool) {
        var exiled: [String] = []
        for _ in 0..<max(0, count) {
            guard let card = players[seat].library.popLast() else { break }
            players[seat].playable.append(
                PlayableExile(card: card, window: window, since: players[seat].turns, spellsOnly: spellsOnly, free: free)
            )
            exiled.append(cards[card].name)
        }
        if !exiled.isEmpty { note(seat, "vyhošťuje z vršku knihovny a může zahrát: " + exiled.joined(separator: ", ")) }
    }

    /// Kouzlo z vršku knihovny: dovoluje to některý permanent hráče (Mystic Forge, Future Sight …).
    func canCastFromTop(_ seat: Int) -> Int? {
        guard let top = players[seat].library.last else { return nil }
        let model = cards[top]
        let allowed = battlefield.contains { permanent in
            permanent.controller == seat && cards[permanent.card].castFromTop?.allows(model) == true
        }
        return allowed ? top : nil
    }

    /// Klepne nejnebezpečnější nezklepnuté bytosti soupeřů (blokaře, kteří by zastavili útok).
    func tapDown(_ seat: Int, count: Int, stun: Bool, lock: Int? = nil) {
        let targets = battlefield.filter { $0.controller != seat && $0.isCreature && !$0.tapped && !$0.has(.hexproof) && !$0.has(.shroud) }
            .sorted { threat($0) > threat($1) }.prefix(count)
        for target in targets {
            guard let index = index(of: target.id) else { continue }
            battlefield[index].tapped = true
            if stun { battlefield[index].stunned = true }
            if let lock { battlefield[index].lockedBy = lock }
        }
        if !targets.isEmpty {
            note(seat, "klepne " + targets.map { cards[$0.card].name }.joined(separator: ", ") + (stun ? " (neodklepne se)" : ""))
        }
    }

    /// +1/+1 žetony na bytost i s Hardened Scales (+1) a zdvojením (Doubling Season, Branching Evolution).
    func addCounters(_ index: Int, _ count: Int) {
        guard count > 0 else { return }
        let added = boostedCounters(count, controller: battlefield[index].controller, creature: battlefield[index].isCreature)
        battlefield[index].counters += added
        if battlefield[index].isCreature { countersPut(on: battlefield[index], added) }
    }

    func boostedCounters(_ count: Int, controller: Int, creature: Bool) -> Int {
        guard count > 0, creature else { return count }
        var total = count
        for permanent in battlefield where permanent.controller == controller {
            total += cards[permanent.card].counterBonus
        }
        for permanent in battlefield where permanent.controller == controller && cards[permanent.card].counterDoubler {
            total *= 2
        }
        return min(total, 200)
    }

    /// Vrátí karty čekající na „beginning of the next end step“ (jen hráčům, kteří ještě hrají).
    func returnDelayed() {
        let waiting = delayedReturns
        delayedReturns = []
        for entry in waiting where players[entry.seat].alive { enter(entry.card, controller: entry.seat) }
        if !waiting.isEmpty { refreshStatics() }
    }

    /// Počet žetonů po zdvojovačích (Anointed Procession, Parallel Lives).
    func tokenCount(_ count: Int, controller: Int) -> Int {
        var total = count
        for permanent in battlefield where permanent.controller == controller && cards[permanent.card].tokenDoubler {
            total *= 2
        }
        return min(total, 64)
    }

    /// Mill (CR 701.17): vrchní karty knihovny na hřbitov.
    func mill(_ seat: Int, _ count: Int) {
        for _ in 0..<min(count, players[seat].library.count) {
            if let card = players[seat].library.popLast() { players[seat].graveyard.append(card) }
        }
    }

    /// Scry / surveil N (CR 701.22, 701.25): co hráč chce brát, zůstane navrchu, zbytek dospod (scry) nebo na hřbitov (surveil).
    func scry(_ seat: Int, _ count: Int, surveil: Bool) {
        let top = Array(players[seat].library.suffix(count))
        players[seat].library.removeLast(top.count)
        var keep: [Int] = [], away: [Int] = []
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
            + players[seat].hand.filter { cards[$0].isLand }.count
        var expected = lands
        // Odshora dolů: každá ponechaná země zvyšuje počet zemí pro další karty.
        for card in top.reversed() {
            let model = cards[card]
            let wanted = model.isLand ? expected < 5 || players[seat].hand.contains { cards[$0].manaValue > expected }
                : model.support != .none && model.manaValue <= expected + 2
            if wanted { keep.append(card); if model.isLand { expected += 1 } } else { away.append(card) }
        }
        players[seat].library += keep.reversed()
        if surveil { players[seat].graveyard += away } else { players[seat].library.insert(contentsOf: away, at: 0) }
        if !away.isEmpty { note(seat, "\(surveil ? "surveil" : "scry") \(count): \(away.count) \(surveil ? "na hřbitov" : "dospod")") }
    }

    /// Žeton jako kopie nejlepšího permanentu (u soupeře jen bytosti).
    /// Populate: kopie nejlepšího vlastního žetonu bytosti.
    func populate(_ seat: Int) {
        guard let best = battlefield.filter({ $0.controller == seat && $0.isToken && $0.isCreature }).max(by: { threat($0) < threat($1) })
        else { return }
        enter(best.card, controller: seat, token: true)
        trigger(.tokensCreated, of: seat)
        note(seat, "populate: \(cards[best.card].name)")
    }

    func copyToken(_ seat: Int, count: Int, own: Bool, nonland: Bool) {
        let pool = battlefield.filter { permanent in
            guard !permanent.types.contains(.land), !cards[permanent.card].legendary else { return false }
            if own && permanent.controller != seat { return false }
            return permanent.isCreature || (nonland && permanent.controller == seat)
        }
        guard let best = pool.max(by: { threat($0) < threat($1) }) else { return }
        var copy = cards[best.card]
        copy.cascade = false
        cards.append(copy)
        let model = cards.count - 1
        for _ in 0..<min(count, 6) { enter(model, controller: seat, token: true) }
        if copy.isCreature { trigger(.tokensCreated, of: seat) }
        note(seat, "kopíruje \(copy.name)" + (count > 1 ? " \(count)×" : ""))
    }

    /// Cascade: odkrývá knihovnu do prvního kouzla (ne země) s menší manovou hodnotou, sešle ho zdarma,
    /// zbytek jde pod knihovnu.
    func cascade(_ seat: Int, below value: Int) {
        var revealed: [Int] = []
        while let card = players[seat].library.popLast() {
            let model = cards[card]
            if !model.isLand && model.manaValue < value && (!model.modes.isEmpty || model.isPermanent) {
                note(seat, "cascade: \(model.name)")
                players[seat].library.insert(contentsOf: revealed.shuffled(using: &random), at: 0)
                players[seat].hand.append(card)
                _ = putOnStack(seat, card: card, handIndex: players[seat].hand.count - 1, commanderSlot: nil, x: 0, mode: 0, free: true)
                return
            }
            revealed.append(card)
        }
        players[seat].library.insert(contentsOf: revealed, at: 0)
    }

    func isArmy(_ permanent: Permanent) -> Bool {
        permanent.isCreature && cards[permanent.card].subtypes.contains("army")
    }

    /// Amass N: +1/+1 žetony na armádu; když žádnou nemá, napřed žeton 0/0 armády.
    func amass(_ seat: Int, _ count: Int, subtype: String) {
        guard count > 0 else { return }
        var army = battlefield.filter { $0.controller == seat && isArmy($0) }.max { $0.power < $1.power }?.id
        if army == nil {
            cards.append(.token(power: 0, toughness: 0, keywords: [], subtype: "\(subtype) army"))
            army = enter(cards.count - 1, controller: seat, token: true)
        }
        guard let army, let index = index(of: army) else { return }
        addCounters(index, count)
        note(seat, "amass: \(cards[battlefield[index].card].name) má \(battlefield[index].power)/\(battlefield[index].toughness)")
    }

    /// Prsten svádí hráče: úroveň +1 (nejvýš 4), vybere nositele a spustí „whenever the Ring tempts you“.
    func temptRing(_ seat: Int) {
        players[seat].ringLevel = min(4, players[seat].ringLevel + 1)
        players[seat].ringBearer = ringBearerChoice(seat)
        let bearer = players[seat].ringBearer.flatMap { id in battlefield.first { $0.id == id } }.map { cards[$0.card].name }
        note(seat, "Prsten ho svádí (úroveň \(players[seat].ringLevel))" + (bearer.map { ", nositel \($0)" } ?? ""))
        trigger(.ringTempts, of: seat)
    }

    /// Nositel prstenu: bytost, která z prstenu vytěží nejvíc. Nositele nemůžou blokovat silnější bytosti,
    /// takže se hodí silná bytost, kterou soupeři nemají čím zablokovat, a hlavně ta, co může útočit.
    func ringBearerChoice(_ seat: Int) -> Int? {
        let mine = battlefield.filter { $0.controller == seat && $0.isCreature && !$0.has(.defender) && !$0.pacified }
        let blockers = battlefield.filter { $0.isCreature && $0.controller != seat && players[$0.controller].alive }
        return mine.max { lhs, rhs in ringScore(lhs, blockers: blockers) < ringScore(rhs, blockers: blockers) }?.id
    }

    private func ringScore(_ creature: Permanent, blockers: [Permanent]) -> Double {
        let able = blockers.filter { $0.power <= creature.power }.count
        var score = 2 * Double(max(0, creature.power)) - 1.5 * Double(able) + 0.3 * Double(creature.toughness)
        if creature.has(.flying) || creature.has(.unblockable) || creature.has(.menace) { score += 2 }
        if creature.has(.indestructible) { score += 2 }
        if isArmy(creature) { score += 1 }
        return score
    }

    /// Vyplatí se odhodit ruku a líznout `count`? Ano, když je ruka menší, nebo plná karet, které teď nic neudělají
    /// (země navíc, když jich je dost, a kouzla daleko nad dostupnou manou).
    func wantsNewHand(_ seat: Int, draw count: Int) -> Bool {
        let hand = players[seat].hand
        let lands = battlefield.filter { $0.controller == seat && $0.types.contains(.land) }.count
        let mana = availableMana(seat).count
        var landsNeeded = max(0, 7 - lands)
        var useful = 0.0
        for card in hand {
            let model = cards[card]
            if model.isLand {
                if landsNeeded > 0 { useful += 1 }
                landsNeeded -= 1
            } else if model.manaValue <= max(mana, lands) + 2 {
                useful += 1
            } else {
                useful += 0.3
            }
        }
        return Double(count) > useful + 0.5
    }

    /// Zranění permanentu; vrací, kolik ho po nahrazeních opravdu dostal (pro lifelink).
    @discardableResult
    func dealDamage(_ id: Int, _ amount: Int, deathtouch: Bool = false, from source: DamageFrom? = nil) -> Int {
        guard amount > 0, let index = index(of: id) else { return 0 }
        // Ochrana před barvou: zranění od zdroje té barvy se předejde (CR 702.16e).
        if battlefield[index].protection & (source?.colors ?? resolvingColors) != 0 { return 0 }
        let amount = source.map { replacedDamage(amount, from: $0, to: .permanent(battlefield[index])) } ?? amount
        guard amount > 0 else { return 0 }
        guard !useShield(id) else { return 0 }
        // Wither a infect (CR 702.80, 702.90): bytosti dostanou místo zranění -1/-1 žetony.
        if let source = source?.permanent, source.has(.wither) || source.has(.infect), battlefield[index].isCreature {
            battlefield[index].counters -= amount
        } else if battlefield[index].types.contains(.planeswalker) && !battlefield[index].isCreature {
            // Zranění planeswalkerovi ubírá věrnost (CR 120.3c).
            battlefield[index].loyalty -= amount
        } else {
            battlefield[index].damage += amount
        }
        if deathtouch { battlefield[index].deathtouched = true }
        if let effects = cards[battlefield[index].card].triggers[.dealtDamage] {
            push(effects, controller: battlefield[index].controller, source: id, x: amount)
        }
        return amount
    }

    /// Aktivuje schopnost karty ve hřbitově (karta je `graveyard[index]`). `false` = nejde zaplatit.
    @discardableResult
    func activateFromGraveyard(_ seat: Int, index: Int, ability: GraveyardAbility) -> Bool {
        guard players[seat].graveyard.indices.contains(index), pay(seat, ability.cost) else { return false }
        let card = players[seat].graveyard.remove(at: index)
        let model = cards[card]
        note(seat, "aktivuje ze hřbitova \(model.name)")
        switch ability.kind {
        case .exileFor(let effects):
            apply(effects, controller: seat, source: nil, x: 0)
        case .unearth:
            let id = enter(card, controller: seat)
            if let position = self.index(of: id) {
                battlefield[position].exileAtEnd = true
                battlefield[position].sick = false
            }
        case .embalm(let eternalize):
            var copy = model
            if eternalize {
                copy.power = 4
                copy.toughness = 4
            }
            cards.append(copy)
            enter(cards.count - 1, controller: seat, token: true)
        case .encore:
            cards.append(model)
            for _ in opponents(of: seat) {
                let id = enter(cards.count - 1, controller: seat, token: true)
                if let position = self.index(of: id) {
                    battlefield[position].exileAtEnd = true
                    battlefield[position].sick = false
                }
            }
        case .scavenge:
            if let best = battlefield.filter({ $0.controller == seat && $0.isCreature }).max(by: { threat($0) < threat($1) }),
               let position = self.index(of: best.id) {
                addCounters(position, model.power)
            }
        case .returnSelf(let toBattlefield):
            if toBattlefield {
                enter(card, controller: seat)
            } else {
                players[seat].hand.append(card)
            }
            resolveStack()
            return true
        }
        resolveStack()
        return true
    }

    /// Shield counter (CR 122.1c): místo zranění nebo zničení se sundá jeden shield žeton. `true` = permanent je chráněný.
    func useShield(_ id: Int) -> Bool {
        guard let index = index(of: id), let shields = battlefield[index].named["shield"], shields > 0 else { return false }
        battlefield[index].named["shield"] = shields - 1
        note(battlefield[index].controller, "\(cards[battlefield[index].card].name) přichází o shield žeton místo zranění nebo zničení")
        return true
    }

    func landInLibrary(_ seat: Int) -> Int? {
        let library = players[seat].library
        return library.lastIndex { cards[$0].isLand && cards[$0].basic } ?? library.lastIndex { cards[$0].isLand }
    }
}
