import Foundation

// Ztráta životů, stavové akce a konec hry pro hráče.

extension EngineGame {
    // MARK: - Stavové akce a konec hry

    func loseLife(_ seat: Int, _ amount: Int, cause: LossReason) {
        guard amount > 0, players[seat].alive else { return }
        players[seat].life -= amount
        players[seat].lostLifeThisTurn = true
        if lifeStatics { refreshStatics() }
        players[seat].lastHit = cause
        if cause != .combat { note(seat, "ztrácí \(amount) \(amount == 1 ? "život" : amount < 5 ? "životy" : "životů")") }
    }

    /// Zranění hráči mimo boj: ztráta životů a záznam pro „was dealt N or more damage this turn“.
    func damagePlayer(_ seat: Int, _ amount: Int, from source: DamageFrom? = nil) {
        let amount = source.map { replacedDamage(amount, from: $0, to: .player(seat)) } ?? amount
        guard amount > 0, players[seat].alive else { return }
        players[seat].damagedThisTurn += amount
        loseLife(seat, amount, cause: .lifeLoss)
    }

    func eliminate(_ seat: Int, _ reason: LossReason) {
        guard players[seat].alive, !finished else { return }
        eliminate([(seat, reason)])
    }

    /// CR 104.4a, 704.3: ztráty v jedné kontrole se projeví současně.
    func eliminate(_ losses: [(seat: Int, reason: LossReason)]) {
        let place = aliveCount - losses.count + 1
        let seats = Set(losses.map(\.seat))
        for (seat, reason) in losses {
            players[seat].place = place
            players[seat].alive = false
            players[seat].lossReason = reason
            note(seat, "vypadává ze hry (\(reason.label))")
        }
        battlefield.removeAll { seats.contains($0.controller) || seats.contains($0.owner) }
        for index in battlefield.indices {
            if let host = battlefield[index].attachedTo, self.index(of: host) == nil { battlefield[index].attachedTo = nil }
            if let defender = battlefield[index].attacking, seats.contains(defender) { battlefield[index].attacking = nil }
        }
        stack.removeAll { seats.contains($0.controller) }
        if let monarch, seats.contains(monarch) { self.monarch = nil }
        refreshStatics()
        let left = players.indices.filter { players[$0].alive }
        if left.count <= 1 {
            finished = true
            winner = left.first
            if let winner { players[winner].place = 1 }
        }
    }

    func checkState() {
        refreshGraveyardTypeScaling()
        var changed = true
        var rounds = 0
        while changed && !finished && rounds < 50 {
            changed = false
            rounds += 1
            let losses: [(seat: Int, reason: LossReason)] = players.indices.compactMap { seat in
                let player = players[seat]
                guard player.alive else { return nil }
                if player.life <= 0 { return (seat, player.lastHit) }
                if player.poison >= 10 { return (seat, .poison) }
                if player.commanderDamage.contains(where: { $0 >= 21 }) { return (seat, .commanderDamage) }
                return nil
            }
            if !losses.isEmpty {
                eliminate(losses)
                changed = true
            }
            if finished { return }
            var dead: [Int] = []
            var destroyed: [Int] = []
            for permanent in battlefield {
                if permanent.isCreature {
                    if permanent.toughness <= 0 {
                        dead.append(permanent.id)
                    } else if !permanent.has(.indestructible),
                              permanent.damage >= permanent.toughness || (permanent.deathtouched && permanent.damage > 0) {
                        // Smrtelné zranění je zničení (CR 704.5g), takže ho může nahradit regenerace.
                        destroyed.append(permanent.id)
                    }
                } else if permanent.types.contains(.planeswalker) && permanent.loyalty <= 0 {
                    dead.append(permanent.id)
                } else if cards[permanent.card].isAura && permanent.attachedTo == nil && permanent.mana.isEmpty {
                    dead.append(permanent.id)
                }
            }
            batchFired = []
            for id in destroyed where destroy(id) { changed = true }
            // CR 704.5h: deathtouch platí jen od předchozí kontroly, i když nezničitelnost zničení zabránila.
            for index in battlefield.indices where battlefield[index].deathtouched {
                battlefield[index].deathtouched = false
            }
            for id in dead {
                remove(id, to: .graveyard)
                changed = true
            }
        }
    }
}
