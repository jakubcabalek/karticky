import Foundation

// Pilot v hlavní fázi: země, hlasování, výběr a seslání kouzla.

extension EngineGame {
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
}
