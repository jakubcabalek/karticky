import Foundation

// Rozhodnutí tréninku v boji: útok a bloky, i vlastní sestava uživatele.

extension EngineGame {
    private func attackLabel(_ assignment: [(id: Int, defender: Int)]) -> String {
        guard !assignment.isEmpty else { return "Neútočit" }
        return "Útok: " + assignment.map { entry in
            let name = battlefield.first { $0.id == entry.id }.map { "\(cards[$0.card].name) \($0.power)/\($0.toughness)" } ?? "?"
            return "\(name) → \(names[entry.defender])"
        }.joined(separator: ", ")
    }

    private func attackId(_ assignment: [(id: Int, defender: Int)]) -> String {
        "attack:" + assignment.map { "\($0.id)>\($0.defender)" }.sorted().joined(separator: ",")
    }

    private func attackPowerOf(_ assignment: [(id: Int, defender: Int)]) -> Int {
        assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }.reduce(0) { $0 + max(0, $1.power) }
    }

    /// Útok: návrh AI, nebo jiná sestava útočníků.
    func pilotAttack(_ seat: Int, ai: [(id: Int, defender: Int)], ready: [Permanent], lethal: Bool) -> [(id: Int, defender: Int)] {
        guard pilot != nil else { return ai }
        var sets: [[(id: Int, defender: Int)]] = []
        func add(_ option: [(id: Int, defender: Int)]) {
            let key = attackId(option)
            if !sets.contains(where: { attackId($0) == key }) { sets.append(option) }
        }
        add(ai)
        add([])
        let others = opponents(of: seat)
        for other in others { add(ready.map { ($0.id, other) }) }
        let main = ai.first?.defender ?? preferredOpponent(seat) ?? others.first
        if let main, ready.count > 1 {
            for creature in ready { add([(creature.id, main)]) }
        }
        let aiPower = attackPowerOf(ai)
        let aiIds = Set(ai.map(\.id))
        let options = sets.enumerated().map { offset, option -> PilotOption in
            let power = attackPowerOf(option)
            var whyNot: String?
            if offset > 0 {
                let risky = option.compactMap { entry -> String? in
                    guard !aiIds.contains(entry.id), let attacker = battlefield.first(where: { $0.id == entry.id }),
                          !safeAttack(attacker, on: entry.defender) else { return nil }
                    return cards[attacker.card].name
                }
                if option.isEmpty {
                    whyNot = "Zbytečně by se vzdal \(aiPower) zranění, útok podle návrhu je bezpečný."
                } else if let first = risky.first {
                    whyNot = "\(first) by narazil na výhodný blok soupeře."
                } else if power < aiPower {
                    whyNot = "Méně zranění než návrh (síla \(power) proti \(aiPower))."
                } else {
                    whyNot = "Doma by nezůstal nikdo na obranu proti protiútoku."
                }
            }
            return PilotOption(
                id: attackId(option), label: attackLabel(option), target: option.first.map { names[$0.defender] },
                factors: option.isEmpty ? [] : ["\(option.count) útočníků, síla \(power)"], whyNot: whyNot
            )
        }
        var reason: String
        let defender = ai.first.map { names[$0.defender] } ?? ""
        if lethal {
            reason = "Útočím vším na \(defender), protože i když zablokuje největší bytosti, zbytek mu sebere zbývajících \(ai.first.map { players[$0.defender].life } ?? 0) životů."
        } else if ai.isEmpty {
            reason = "Neútočím, protože každý útok by narazil na výhodný blok nebo by mě protiútok soupeře mohl zabít."
        } else {
            reason = "Útočím na \(defender) bytostmi, které soupeř nemůže výhodně zablokovat (síla \(aiPower), soupeř má \(ai.first.map { players[$0.defender].life } ?? 0) životů)."
        }
        if !lastPlanningScores.isEmpty, plans(seat), !lethal {
            reason += " Potvrdilo to zkušební dohrání do mého dalšího tahu."
        }
        let combat = PilotCombat(
            kind: "attack",
            units: ready.map { creature in
                PilotCombatUnit(
                    id: creature.id, name: cards[creature.card].name, power: creature.power, toughness: creature.toughness,
                    targets: others.filter { players[$0].alive }.map { PilotCombatTarget(id: $0, name: names[$0]) }
                )
            },
            menace: [], attackers: []
        )
        var customSet: [(id: Int, defender: Int)]?
        let pick = pilotDecide(
            seat, kind: "attack", phase: "boj: útok", options: options, suggested: 0, reason: reason, combat: ready.isEmpty ? nil : combat,
            custom: { id in
                guard let set = self.parseAttack(id, ready: ready, defenders: others) else { return nil }
                customSet = set
                return PilotOption(
                    id: self.attackId(set), label: self.attackLabel(set) + " (vlastní sestava)", target: set.first.map { self.names[$0.defender] },
                    factors: set.isEmpty ? [] : ["\(set.count) útočníků, síla \(self.attackPowerOf(set))"]
                )
            }
        )
        return pick < sets.count ? sets[pick] : (customSet ?? ai)
    }

    /// „attack:12>1,15>1“ → útočníci a napadení hráči; nil, když sestava není legální.
    private func parseAttack(_ id: String, ready: [Permanent], defenders: [Int]) -> [(id: Int, defender: Int)]? {
        guard id.hasPrefix("attack:") else { return nil }
        let body = id.dropFirst("attack:".count)
        var set: [(id: Int, defender: Int)] = []
        for part in body.split(separator: ",") {
            let pieces = part.split(separator: ">")
            guard pieces.count == 2, let attacker = Int(pieces[0]), let defender = Int(pieces[1]),
                  ready.contains(where: { $0.id == attacker }), defenders.contains(defender), players[defender].alive,
                  !set.contains(where: { $0.id == attacker }) else { return nil }
            set.append((attacker, defender))
        }
        return set
    }

    /// Bloky: návrh AI (už je zapsaný na bojišti), nebo jiná sestava. Vrací páry útočník–blokař.
    func pilotBlocks(_ seat: Int, attackers: [Permanent], ai: [(attacker: Int, blocker: Int)]) -> [(attacker: Int, blocker: Int)] {
        guard pilot != nil else { return ai }
        let canBlockAny = attackers.contains { attacker in
            battlefield.contains { $0.controller == seat && canBlock($0, attacker) }
        }
        guard canBlockAny else { return ai }
        func name(_ id: Int) -> String { battlefield.first { $0.id == id }.map { cards[$0.card].name } ?? "?" }
        func label(_ pairs: [(attacker: Int, blocker: Int)]) -> String {
            guard !pairs.isEmpty else { return "Neblokovat" }
            return "Bloky: " + pairs.map { "\(name($0.blocker)) blokuje \(name($0.attacker))" }.joined(separator: ", ")
        }
        func id(_ pairs: [(attacker: Int, blocker: Int)]) -> String {
            "block:" + pairs.map { "\($0.blocker)>\($0.attacker)" }.sorted().joined(separator: ",")
        }
        // Alternativa: každý útočník (od nejsilnějšího) dostane blokaře s nejvyšší odolností, který ještě nic neblokuje.
        var used = Set<Int>()
        var everything: [(attacker: Int, blocker: Int)] = []
        for attacker in attackers.sorted(by: { $0.power > $1.power }) where !attacker.has(.menace) {
            let free = battlefield.filter { $0.controller == seat && !used.contains($0.id) && canBlock($0, attacker) }
            guard let pick = free.max(by: { $0.toughness < $1.toughness }) else { continue }
            used.insert(pick.id)
            everything.append((attacker.id, pick.id))
        }
        var sets = [ai]
        for option in [[], everything] where !sets.contains(where: { id($0) == id(option) }) { sets.append(option) }
        // I s jedinou navrženou sestavou se partie zastaví: uživatel může bloky sestavit sám (`combat`).
        let incoming = attackers.reduce(0) { $0 + max(0, $1.power) }
        let life = players[seat].life
        let options = sets.enumerated().map { offset, pairs -> PilotOption in
            var whyNot: String?
            if offset > 0 {
                let dying = pairs.filter { pair in
                    guard let attacker = battlefield.first(where: { $0.id == pair.attacker }),
                          let blocker = battlefield.first(where: { $0.id == pair.blocker }) else { return false }
                    return kills(attacker, blocker) && !ai.contains { $0.blocker == pair.blocker }
                }
                if pairs.isEmpty {
                    whyNot = "Prošlo by \(incoming) zranění (mám \(life) životů) a bloky podle návrhu jsou výhodné."
                } else if let first = dying.first {
                    whyNot = "\(name(first.blocker)) by v bloku umřel(a) proti \(name(first.attacker)) bez výhodné výměny."
                } else {
                    whyNot = "Bloky navíc nic nezachrání a riskují bytosti."
                }
            }
            return PilotOption(id: id(pairs), label: label(pairs), factors: ["útočí celkem síla \(incoming)"], whyNot: whyNot)
        }
        let reason: String
        if ai.isEmpty {
            reason = "Neblokuju: \(incoming) zranění při \(life) životech přežiju a žádný blok by nebyl výhodný."
        } else if incoming >= life {
            reason = "Blokuju, protože \(incoming) zranění by mě při \(life) životech zabilo; do cesty dávám nejlevnější bytosti."
        } else {
            reason = "Blokuju tam, kde útočníka zabiju nebo ustojím: \(label(ai).replacingOccurrences(of: "Bloky: ", with: ""))."
        }
        let mine = battlefield.filter { $0.controller == seat && $0.isCreature }
        let combat = PilotCombat(
            kind: "block",
            units: mine.compactMap { blocker in
                let targets = attackers.filter { canBlock(blocker, $0) }
                guard !targets.isEmpty else { return nil }
                return PilotCombatUnit(
                    id: blocker.id, name: cards[blocker.card].name, power: blocker.power, toughness: blocker.toughness,
                    targets: targets.map { PilotCombatTarget(id: $0.id, name: "\(cards[$0.card].name) \($0.power)/\($0.toughness)") }
                )
            },
            menace: attackers.filter { $0.has(.menace) }.map(\.id),
            attackers: attackers.map { PilotCombatTarget(id: $0.id, name: "\(cards[$0.card].name) \($0.power)/\($0.toughness) → \(names[$0.attacking ?? seat])") }
        )
        var customPairs: [(attacker: Int, blocker: Int)]?
        let pick = pilotDecide(
            seat, kind: "block", phase: "boj: blokování", options: options, suggested: 0, reason: reason, combat: combat,
            custom: { choice in
                guard choice.hasPrefix("block:") else { return nil }
                var pairs: [(attacker: Int, blocker: Int)] = []
                for part in choice.dropFirst("block:".count).split(separator: ",") {
                    let pieces = part.split(separator: ">")
                    guard pieces.count == 2, let blockerId = Int(pieces[0]), let attackerId = Int(pieces[1]),
                          let blocker = self.battlefield.first(where: { $0.id == blockerId && $0.controller == seat }),
                          let attacker = attackers.first(where: { $0.id == attackerId }), self.canBlock(blocker, attacker),
                          !pairs.contains(where: { $0.blocker == blockerId }) else { return nil }
                    pairs.append((attackerId, blockerId))
                }
                // Menace: buď nikdo, nebo aspoň dva blokaři.
                for attacker in attackers where attacker.has(.menace) && pairs.filter({ $0.attacker == attacker.id }).count == 1 { return nil }
                customPairs = pairs
                return PilotOption(id: id(pairs), label: label(pairs) + " (vlastní sestava)", factors: ["útočí celkem síla \(incoming)"])
            }
        )
        return pick < sets.count ? sets[pick] : (customPairs ?? ai)
    }
}
