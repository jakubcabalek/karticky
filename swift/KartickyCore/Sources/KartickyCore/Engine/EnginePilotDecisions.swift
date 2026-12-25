import Foundation

// MARK: - Rozhodnutí hráčů (volá AI v EngineAI*.swift, boj v EngineCombat*.swift a EngineGame.swift)

extension EngineGame {
    private func scoreText(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Odhad cíle: na co by efekt teď mířil (engine cíl vybírá až při vyhodnocení).
    func pilotTarget(_ seat: Int, card: Int, mode: Int, x: Int) -> String? {
        let model = cards[card]
        guard model.modes.indices.contains(mode) else { return nil }
        let resolving = resolvingEffects
        resolvingEffects = 0
        defer { resolvingEffects = resolving }
        func name(_ id: Int?) -> String? {
            guard let id, let permanent = battlefield.first(where: { $0.id == id }) else { return nil }
            return "\(cards[permanent.card].name) (\(names[permanent.controller]))"
        }
        for effect in model.modes[mode] {
            switch effect {
            case .destroy(let filter, let exile, _):
                if let target = name(bestTarget(seat, filter: filter, destroy: !exile)) { return target }
            case .bounce(let filter), .steal(let filter):
                if let target = name(bestTarget(seat, filter: filter, destroy: false)) { return target }
            case .weaken(let count):
                if let target = name(bestKill(seat, filter: .creature, damage: amountValue(count, x: x, controller: seat), toughnessOnly: true)) {
                    return target
                }
            case .damage(let count, let target):
                let damage = amountValue(count, x: x, controller: seat)
                switch target {
                case .player:
                    return opponents(of: seat).min { players[$0].life < players[$1].life }.map { names[$0] }
                case .creature(let filter):
                    if let victim = name(bestKill(seat, filter: filter, damage: damage)) { return victim }
                case .any:
                    if let lethal = opponents(of: seat).first(where: { players[$0].life <= damage }) { return names[lethal] }
                    if let victim = name(bestKill(seat, filter: .creature, damage: damage)) { return victim }
                }
            default:
                continue
            }
        }
        if let attach = model.attach, model.mana.isEmpty {
            if attach.hostile { return name(bestTarget(seat, filter: .creature, destroy: false)) }
            return battlefield.filter { $0.controller == seat && $0.isCreature }.max { threat($0) < threat($1) }
                .map { "\(cards[$0.card].name) (vlastní)" }
        }
        return nil
    }

    /// Jedno rozhodnutí hráče `seat` přes trénink. Vrací index zvolené možnosti.
    func pilotDecide(
        _ seat: Int, kind: String, phase: String, options: [PilotOption], suggested: Int, reason: String,
        combat: PilotCombat? = nil, custom: ((String) -> PilotOption?)? = nil
    ) -> Int {
        guard let pilot else { return suggested }
        let moment = PilotSession.Moment(
            turn: players[active].turns, round: turnCount, logEvent: log?.last?.events.count ?? 0, names: names, cards: cards
        )
        return pilot.decide(
            decider: seat, kind: kind, phase: phase, moment: moment, options: options, suggested: suggested, reason: reason,
            view: { pilot.view(self, phase: phase) },
            stop: {
                pilot.log = pilot.maskedLog(self)
                self.finished = true
            },
            combat: combat, custom: custom
        )
    }

    private func permanentName(_ id: Int?) -> String? {
        guard let id, let permanent = battlefield.first(where: { $0.id == id }) else { return nil }
        let stats = permanent.isCreature ? " \(permanent.power)/\(permanent.toughness)" : ""
        return "\(cards[permanent.card].name)\(stats) (\(names[permanent.controller]))"
    }

    private func manaSources(_ seat: Int) -> Int {
        battlefield.filter { $0.controller == seat && !$0.mana.isEmpty }.count
    }

    /// Proč pilot kouzlo, na které má manu, teď nehraje (pravidla z `plan` v EngineAIMainPhase.swift).
    private func whyNotPlanned(_ seat: Int, card: Int, available: Int) -> String {
        let model = cards[card]
        if model.support == .none { return "Engine kartě nerozumí, pilot ji nehraje." }
        if model.counter != nil { return "Protikouzlo si drží na kouzlo soupeře." }
        if let source = model.clone, cloneTarget(seat, source) == nil { return "Není co kopírovat." }
        if let attach = model.attach, model.mana.isEmpty {
            if attach.hostile { return "Na stole soupeře není bytost, na kterou by stálo za to ji dát." }
            if !battlefield.contains(where: { $0.controller == seat && $0.isCreature }) { return "Nemá bytost, na kterou ji připojit." }
        }
        if model.isRemoval {
            let threat = bestTargetThreat(seat, filter: .creature, destroy: true)
            return "Šetří removal: na stole soupeře není dost velká hrozba (největší \(scoreText(threat)), práh \(scoreText(Self.removalThreshold)))."
        }
        let reserve = reserve(seat, available: available)
        if reserve > 0 { return "Nechává si \(reserve) many na protikouzlo." }
        return "Pilot u karty teď nenašel přínos (skóre nevzniklo)."
    }

    private func castOption(_ seat: Int, _ play: Play, planned: Bool, available: Int) -> PilotOption {
        let model = cards[play.card]
        var id = "cast:\(model.name)"
        var label = "Seslat \(model.name)"
        var factors: [String] = []
        if let slot = play.commanderSlot {
            id += ":velitel"
            label += " ze zóny velitele"
            factors.append("velitel +25 (daň {\(2 * players[seat].commanderCasts[slot])})")
        }
        if play.graveyardIndex != nil {
            id += ":flashback"
            label += " (flashback)"
        }
        if let exile = play.exileIndex {
            id += ":exil"
            label += " z exilu"
            let entry = players[seat].playable[exile]
            factors.append(entry.window == .thisTurn ? "z exilu, po tahu propadne" : "z exilu")
            if entry.free { factors.append("zdarma") }
        }
        if play.fromTop {
            id += ":vrsek"
            label += " z vršku knihovny"
        }
        if play.faceDown {
            id += ":licem-dolu"
            label = "Seslat \(model.name) lícem dolů za {3}"
            factors.append("lícem dolů 2/2, otočení za \(model.morph.map { "\($0.total)" } ?? "?") many")
        }
        if let host = play.mutateOnto, let target = battlefield.first(where: { $0.id == host }) {
            id += ":mutate"
            label = "Seslat \(model.name) za mutate na \(cards[target.card].name)"
            factors.append("sloučí se s bytostí, která už může útočit")
        } else if play.prepared != nil, let side = side(play.card) {
            id += ":pripraveno"
            label = "Seslat kopii \(cards[side].name) (připravený \(model.name))"
            factors.append("kopie prepare kouzla, karta navíc")
        } else if play.adventure, let side = side(play.card) {
            id += ":adventure"
            label = "Seslat \(cards[side].name) (adventure \(model.name))"
            factors.append("bytost pak půjde seslat z exilu")
        }
        if play.kicked {
            id += ":kicker"
            label += " s kickerem"
            factors.append("kicker \(model.kicker.map { "\($0.total)" } ?? "?") many navíc")
        }
        if play.alternative {
            id += ":alternativni"
            label += " za alternativní cenu"
        }
        if play.mode > 0 { id += ":rezim\(play.mode)" }
        if model.modes.count > 1 { label += " – režim \(play.mode + 1)" }
        if play.x > 0 { label += " (X = \(play.x))" }
        if planned {
            factors.insert("odhad pilota \(scoreText(play.score))", at: 0)
            if play.score >= 500 { factors.append("kombinace") }
            let synergy = synergy(seat, card: play.card)
            if synergy > 0 { factors.append("synergie +\(scoreText(synergy))") }
        } else {
            factors.append("pilot by kartu teď nehrál (bez skóre)")
        }
        if model.isRamp { factors.append("ramp") }
        if model.isDraw { factors.append("lízání") }
        if model.isRemoval { factors.append("odstranění") }
        if model.isCreature && !play.faceDown { factors.append("bytost \(model.power)/\(model.toughness)") }
        if model.support != .full { factors.append(model.support == .none ? "engine kartě nerozumí" : "engine hraje jen část textu") }
        return PilotOption(
            id: id, label: label, card: model.name, target: pilotTarget(seat, card: play.card, mode: play.mode, x: play.x),
            score: planned ? play.score : nil, factors: factors,
            whyNot: planned ? nil : whyNotPlanned(seat, card: play.card, available: available)
        )
    }

    /// Kouzla, na která je mana, ale pilot je mezi kandidáty nemá (legální, jen by je teď nehrál).
    private func unplannedPlays(_ seat: Int, except plays: [Play]) -> [Play] {
        let units = availableMana(seat)
        var result: [Play] = []
        var seen = Set(plays.map(\.card))
        func consider(_ card: Int, handIndex: Int?, commanderSlot: Int?, graveyardIndex: Int?) {
            let model = cards[card]
            guard model.counter == nil, seen.insert(card).inserted else { return }
            let tax = commanderSlot.map { 2 * players[seat].commanderCasts[$0] } ?? 0
            let cost = graveyardIndex != nil ? (model.flashback ?? model.cost) : spellCost(seat, card, fromHand: handIndex != nil)
            var x = 0
            if model.cost.hasX {
                x = units.count - cost.total - tax
                guard x >= 1 else { return }
            }
            guard enginePayment(cost, extra: tax + x, units: units) != nil else { return }
            result.append(Play(card: card, handIndex: handIndex, commanderSlot: commanderSlot, graveyardIndex: graveyardIndex, x: x, score: 0))
        }
        for (index, card) in players[seat].hand.enumerated() where !cards[card].isLand {
            consider(card, handIndex: index, commanderSlot: nil, graveyardIndex: nil)
        }
        for (slot, card) in players[seat].commanders.enumerated() where players[seat].inCommandZone[slot] {
            consider(card, handIndex: nil, commanderSlot: slot, graveyardIndex: nil)
        }
        for (index, card) in players[seat].graveyard.enumerated() where cards[card].flashback != nil {
            consider(card, handIndex: nil, commanderSlot: nil, graveyardIndex: index)
        }
        return result
    }

    /// Které kouzlo seslat (nebo žádné = předat prioritu). `nil` = hráč už nic nesesílá.
    func pilotCast(_ seat: Int, precombat: Bool, plays: [Play], ai: Play, planned: [Play]) -> Play? {
        guard let pilot else { return ai }
        let available = availableMana(seat).count
        var options: [PilotOption] = []
        var choices: [Play?] = []
        let planningScores = planned.count > 1 && lastPlanningScores.count == planned.count ? lastPlanningScores : []
        for play in plays + unplannedPlays(seat, except: plays) {
            let isPlanned = plays.contains { $0.card == play.card && $0.mode == play.mode && $0.faceDown == play.faceDown && $0.adventure == play.adventure && $0.prepared == play.prepared && $0.mutateOnto == play.mutateOnto && $0.kicked == play.kicked && $0.alternative == play.alternative }
            var option = castOption(seat, play, planned: isPlanned, available: available)
            guard !options.contains(where: { $0.id == option.id }) else { continue }
            if isPlanned, play.card != ai.card || play.mode != ai.mode {
                if let position = planned.firstIndex(where: { $0.card == play.card && $0.mode == play.mode }),
                   let mine = planned.firstIndex(where: { $0.card == ai.card && $0.mode == ai.mode }), !planningScores.isEmpty {
                    option.whyNot = "Při zkušebním dohrání do dalšího tahu vyšla hůř (\(scoreText(planningScores[position])) proti \(scoreText(planningScores[mine])))."
                } else {
                    option.whyNot = "Nižší odhad pilota (\(scoreText(play.score)) proti \(scoreText(ai.score)))."
                }
            }
            options.append(option)
            choices.append(play)
        }
        options.append(PilotOption(
            id: "pass", label: "Nic dalšího nesesílat (předat prioritu)",
            whyNot: "Má na co manu: \(cards[ai.card].name) (odhad \(scoreText(ai.score)))."
        ))
        choices.append(nil)
        let suggested = choices.firstIndex {
            $0?.card == ai.card && $0?.mode == ai.mode && $0?.commanderSlot == ai.commanderSlot && $0?.faceDown == ai.faceDown && $0?.adventure == ai.adventure && $0?.prepared == ai.prepared && $0?.mutateOnto == ai.mutateOnto && $0?.kicked == ai.kicked && $0?.alternative == ai.alternative
                && $0?.exileIndex == ai.exileIndex && $0?.fromTop == ai.fromTop
        } ?? 0
        let phase = precombat ? "1. hlavní fáze" : "2. hlavní fáze"
        let reason = castReason(seat, play: ai, plays: plays, target: options[suggested].target, available: available, planned: planned, scores: planningScores)

        // Pilot sám hlásí nejasnou volbu: zkušební dohrání dvě nejlepší kouzla skoro nerozlišilo.
        if seat == pilot.seat, planningScores.count >= 2, abs(planningScores[0] - planningScores[1]) < Self.planningMargin {
            let names = planned.prefix(2).map { cards[$0.card].name }
            let parts = zip(planned, planningScores).map { "\(cards[$0.card].name) \(scoreText($1))" }
            pilot.addIssue(PilotIssue(
                kind: "pilot", card: names.first, situation: "\(phase): \(names.joined(separator: " nebo "))",
                detail: ["Dohrání: " + parts.joined(separator: " vs. ")],
                question: "Co je tady lepší zahrát: \(names.joined(separator: " nebo ")), a proč?",
                decision: pilot.steps.count, round: turnCount, seat: seat
            ), key: "pilot:\(turnCount):\(names.joined(separator: "|"))")
        }
        let pick = pilotDecide(seat, kind: "cast", phase: phase, options: options, suggested: suggested, reason: reason)
        return choices[pick]
    }

    /// Důvod seslání z pohledu hráče, ke konkrétní situaci (jen jeho ruka a veřejné zóny).
    private func castReason(
        _ seat: Int, play: Play, plays: [Play], target: String?, available: Int, planned: [Play], scores: [Double]
    ) -> String {
        let model = cards[play.card]
        let rival = opponents(of: seat).max { playerThreat($0) < playerThreat($1) }
        var first: String
        if play.faceDown {
            first = "Seslat \(model.name) lícem dolů za {3}, protože na celou cenu (\(model.manaValue)) ještě nemám a 2/2 teď je lepší než nic; otočím ji, až na to bude mana."
        } else if let exile = play.exileIndex {
            first = players[seat].playable[exile].window == .thisTurn
                ? "Seslat \(model.name) z exilu, protože na konci tahu propadne."
                : "Seslat \(model.name) z exilu: je to karta navíc a ruka mi zůstane."
        } else if play.score >= 500 {
            first = "Seslat \(model.name), protože tím dokončím kombinaci a vyhraju."
        } else if play.commanderSlot != nil {
            first = "Seslat velitele \(model.name), protože mám \(available) many a velitel je jádro balíčku (pilot za něj přidává +25)."
        } else if model.isRamp {
            let expensive = players[seat].hand.filter { !cards[$0].isLand && cards[$0].manaValue > available }.map { cards[$0].name }
            first = "Seslat \(model.name), protože mám jen \(manaSources(seat)) zdrojů many"
                + (expensive.isEmpty ? " a víc many zrychlí další tahy." : " a v ruce čekají dražší kouzla (\(expensive.prefix(2).joined(separator: ", "))).")
        } else if model.isRemoval, let target {
            first = "Seslat \(model.name) na \(target), protože je to teď největší hrozba na stole."
        } else if model.isDraw {
            first = "Seslat \(model.name), protože mám v ruce \(players[seat].hand.count - 1) dalších karet a potřebuju další možnosti."
        } else if model.isCreature {
            let mine = battlefield.filter { $0.controller == seat && $0.isCreature }.count
            let theirs = rival.map { other in battlefield.filter { $0.controller == other && $0.isCreature }.count } ?? 0
            first = "Seslat \(model.name) \(model.power)/\(model.toughness), protože mám na stole \(mine) bytostí proti \(theirs) soupeře a mana by jinak propadla."
        } else {
            first = "Seslat \(model.name), protože má ze sesílatelných kouzel nejvyšší odhad pilota (\(scoreText(play.score)))."
        }
        if scores.count > 1 {
            let parts = zip(planned, scores).map { "\(cards[$0.card].name) \(scoreText($1))" }
            return first + " Zkušební dohrání do mého dalšího tahu: \(parts.joined(separator: " vs. "))."
        }
        if plays.count > 1, let second = plays.first(where: { $0.card != play.card }) {
            return first + " Druhá nejlepší by byla \(cards[second.card].name) (\(scoreText(second.score)) proti \(scoreText(play.score)))."
        }
        return first
    }

    /// Pilot nic nehraje, i když má na nějaké kouzlo manu: předání priority jako rozhodnutí. Vrací vynucené kouzlo.
    func pilotPass(_ seat: Int, precombat: Bool) -> Play? {
        let extra = unplannedPlays(seat, except: [])
        guard pilot != nil, !extra.isEmpty else { return nil }
        let available = availableMana(seat).count
        var options = [PilotOption(id: "pass", label: "Nic dalšího nesesílat (předat prioritu)")]
        var choices: [Play?] = [nil]
        for play in extra {
            let option = castOption(seat, play, planned: false, available: available)
            guard !options.contains(where: { $0.id == option.id }) else { continue }
            options.append(option)
            choices.append(play)
        }
        let names = extra.prefix(2).map { cards[$0.card].name }
        let first = options.count > 1 ? (options[1].whyNot ?? "") : ""
        let reason = "Předám prioritu se \(available) many: \(names.joined(separator: " ani ")) se teď nevyplatí. \(first)"
        let pick = pilotDecide(
            seat, kind: "pass", phase: precombat ? "1. hlavní fáze" : "2. hlavní fáze", options: options, suggested: 0, reason: reason
        )
        return choices[pick]
    }

    /// Kterou zemi zahrát (index do ruky), `nil` = žádnou.
    func pilotLand(_ seat: Int, lands: [Int], ai: Int) -> Int? {
        guard pilot != nil else { return ai }
        let hand = players[seat].hand
        let mana = availableMana(seat).count
        let castable = hand.filter { !cards[$0].isLand && minimumCastMana($0) == mana + 1 }.map { cards[$0].name }
        var options: [PilotOption] = []
        var picks: [Int?] = []
        for index in [ai] + lands where !options.contains(where: { $0.id == "land:\(cards[hand[index]].name)" }) {
            let model = cards[hand[index]]
            var factors: [String] = []
            let entersTapped = landEntersTapped(seat, hand[index])
            if entersTapped { factors.append("přichází klepnutá") }
            if !model.mana.isEmpty {
                let colors = zip(["W", "U", "B", "R", "G", "C"], [ManaBit.white, ManaBit.blue, ManaBit.black, ManaBit.red, ManaBit.green, ManaBit.colorless])
                    .filter { flag in model.mana.contains { $0 & flag.1 != 0 } }.map(\.0).joined()
                factors.append("mana \(colors)")
            }
            var whyNot: String?
            if index != ai {
                whyNot = entersTapped && !castable.isEmpty
                    ? "Přichází klepnutá a pak by nešlo seslat \(castable[0])."
                    : "Odklepnutou zemi si nechává na tah, kdy ji bude potřebovat hned."
            }
            options.append(PilotOption(id: "land:\(model.name)", label: "Zahrát zemi \(model.name)", card: model.name, factors: factors, whyNot: whyNot))
            picks.append(index)
        }
        guard options.count > 1 else { return ai }
        options.append(PilotOption(id: "noland", label: "Nehrát zemi", whyNot: "Zemi za tah je škoda vynechat, nic za ni neplatím."))
        picks.append(nil)
        let chosen = cards[hand[ai]]
        let reason = !castable.isEmpty
            ? "Zahrát \(chosen.name), protože s \(mana + 1) manou můžu ještě tento tah seslat \(castable[0])."
            : "Zahrát \(chosen.name)\(landEntersTapped(seat, hand[ai]) ? ", která přichází klepnutá," : "") – za novou manu teď nic dalšího nesešlu, tak hraju nejdřív tu horší zemi."
        let pick = pilotDecide(seat, kind: "land", phase: "hlavní fáze (země)", options: options, suggested: 0, reason: reason)
        return picks[pick]
    }

    /// Cíl efektu při vyhodnocení (`bestTarget` / `bestKill`): návrh AI, jiný legální cíl, nebo žádný.
    /// `damage`: kolik zranění efekt dává (u zabíjení), pro zdůvodnění.
    func pilotChooseTarget(_ seat: Int, candidates: [Permanent], ai: Int?, damage: Int?) -> Int? {
        guard pilot != nil, !candidates.isEmpty else { return ai }
        let source = pilot?.resolving ?? "efekt"
        var ids: [Int?] = []
        if let ai { ids.append(ai) }
        for permanent in candidates.sorted(by: { threat($0) > threat($1) }) where permanent.id != ai { ids.append(permanent.id) }
        if ai == nil { ids.insert(nil, at: 0) }
        let aiThreat = ai.flatMap { id in battlefield.first { $0.id == id } }.map(threat)
        let options = ids.map { id -> PilotOption in
            guard let id, let permanent = battlefield.first(where: { $0.id == id }) else {
                return PilotOption(id: "target:none", label: "Bez cíle", whyNot: ai == nil ? nil : "Efekt by propadl.")
            }
            var whyNot: String?
            if id != ai {
                if let damage, permanent.toughness - permanent.damage > damage {
                    whyNot = "\(damage) zranění ji nezabije (odolnost \(permanent.toughness))."
                } else if let aiThreat {
                    whyNot = "Menší hrozba (\(scoreText(threat(permanent))) proti \(scoreText(aiThreat)))."
                } else {
                    whyNot = "Pilot ji nepovažuje za hrozbu, která stojí za tenhle efekt."
                }
            }
            return PilotOption(
                id: "target:\(id)", label: "Cíl: \(permanentName(id) ?? "?")", card: cards[permanent.card].name,
                target: permanentName(id), score: threat(permanent), factors: ["hrozba \(scoreText(threat(permanent)))"], whyNot: whyNot
            )
        }
        guard options.count > 1 else { return ai }
        let reason: String
        if let ai, let name = permanentName(ai) {
            reason = damage != nil
                ? "\(source) míří na \(name), protože je to nejnebezpečnější bytost, kterou \(damage!) zranění zabije."
                : "\(source) míří na \(name), protože je to teď největší hrozba na stole (\(scoreText(aiThreat ?? 0)))."
        } else {
            reason = "\(source): žádný cíl za to nestojí, efekt nechám propadnout."
        }
        let pick = pilotDecide(seat, kind: "target", phase: "vyhodnocení: \(source)", options: options, suggested: 0, reason: reason)
        return ids[pick]
    }

    /// Odpověď protikouzlem, nebo nechat kouzlo projít (předat prioritu).
    func pilotCounter(_ seat: Int, item: StackItem, handIndex: Int, ai: Bool) -> Bool {
        guard pilot != nil, let card = item.card else { return ai }
        let spell = cards[card]
        let counter = cards[players[seat].hand[handIndex]].name
        let protecting = item.counterTarget != nil
        let value = protecting ? nil : counterValue(item, spell: spell, by: seat)
        let threshold = counterThreshold(seat, caster: item.controller)
        let respond = PilotOption(
            id: "counter:\(counter)", label: "Zrušit \(spell.name) kartou \(counter)", card: counter, target: spell.name,
            score: value, factors: value.map { ["hodnota kouzla \(scoreText($0))", "práh \(scoreText(threshold))"] } ?? [],
            whyNot: ai ? nil : "\(spell.name) za protikouzlo nestojí (\(scoreText(value ?? 0)) pod prahem \(scoreText(threshold))), šetří ho na bombu."
        )
        let pass = PilotOption(
            id: "pass", label: "Nechat \(spell.name) projít (předat prioritu)",
            whyNot: ai ? "\(spell.name) je velká hrozba (\(scoreText(value ?? 0)) nad prahem \(scoreText(threshold)))." : nil
        )
        let options = ai ? [respond, pass] : [pass, respond]
        let reason = ai
            ? (protecting ? "Ruším protikouzlo soupeře, abych ochránil své kouzlo." : "Ruším \(spell.name), protože je to velká hrozba a mám na \(counter) manu.")
            : "Nechám \(spell.name) projít a \(counter) si šetřím na kouzlo, které rozhodne hru."
        let pick = pilotDecide(seat, kind: "counter", phase: "zásobník: \(names[item.controller]) sesílá \(spell.name)", options: options, suggested: 0, reason: reason)
        return options[pick].id != "pass"
    }
}
