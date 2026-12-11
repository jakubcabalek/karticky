import Foundation

// Ochrana před barvou do konce tahu (CR 702.16): Brave the Elements a spol.
// „Choose a color. White creatures you control gain protection from the chosen color until end of turn.“
// Bytost s ochranou před barvou nejde zablokovat bytostí té barvy, zamířit na ni kouzlem nebo schopností
// té barvy a zranění od zdroje té barvy se jí předejde.
//
// AI kouzlo hraje dvakrát: v odpovědi na soupeřovo odstranění, které míří na její bytost (zvolí barvu
// toho kouzla), a ve svém útoku před blokováním (zvolí barvu, které má soupeř nejvíc možných blokérů).

private let protectionPattern = Rx(
    #"^choose a color\. (?:(white|blue|black|red|green) )?creatures you control gain protection from the chosen color until end of turn\.?$"#
)

private let protectionColorBits: [String: ManaMask] = [
    "white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green,
]

/// Věta „choose a color. [white] creatures you control gain protection from the chosen color until end of turn.“
func protectionEffects(_ text: String) -> [Effect]? {
    guard let match = protectionPattern.first(text) else { return nil }
    return [.protectionFromColor(protectionColorBits[match[1]] ?? 0)]
}

extension EngineGame {
    /// Barvy permanentu (lícem dolů je bezbarvý, CR 708.2).
    func colorsOf(_ permanent: Permanent) -> ManaMask {
        permanent.faceDown ? 0 : cards[permanent.card].colors
    }

    /// Barvy kouzla nebo zdroje schopnosti na zásobníku.
    func colorsOf(_ item: StackItem) -> ManaMask {
        if let card = item.card { return item.faceDown ? 0 : cards[card].colors }
        guard let source = item.source, let permanent = battlefield.first(where: { $0.id == source }) else { return 0 }
        return colorsOf(permanent)
    }

    /// Tvoje bytosti, které ochranu dostanou (`creatures` = barva, 0 = všechny).
    private func protectable(_ permanent: Permanent, seat: Int, creatures: ManaMask) -> Bool {
        permanent.controller == seat && permanent.isCreature && (creatures == 0 || colorsOf(permanent) & creatures != 0)
    }

    /// Vyhodnocení: zvolí barvu a dá ochranu.
    func grantProtection(_ seat: Int, creatures: ManaMask) {
        let color = protectionColor(seat, creatures: creatures)
        guard color != 0 else { return }
        for index in battlefield.indices where protectable(battlefield[index], seat: seat, creatures: creatures) {
            battlefield[index].protection |= color
        }
        let name = protectionColorBits.first { $0.value == color }?.key ?? "?"
        note(seat, "bytosti mají do konce tahu ochranu před barvou \(name)")
    }

    /// Kterou barvu zvolit: barvu soupeřova kouzla nebo schopnosti na zásobníku, v útoku barvu,
    /// která by blokovala nejvíc, jinak nejčastější barvu soupeřových bytostí.
    func protectionColor(_ seat: Int, creatures: ManaMask) -> ManaMask {
        for item in stack.reversed() where item.controller != seat {
            let colors = colorsOf(item)
            if colors != 0, item.effects.contains(where: { $0.isRemoval || $0.isWipe }) { return lowestColor(colors) }
        }
        if let color = bestBlockerColor(seat, creatures: creatures) { return color.color }
        var counts: [ManaMask: Int] = [:]
        for permanent in battlefield where permanent.controller != seat && permanent.isCreature {
            for bit in protectionBits where colorsOf(permanent) & bit != 0 { counts[bit, default: 0] += 1 }
        }
        return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? 0
    }

    private var protectionBits: [ManaMask] { [ManaBit.white, ManaBit.blue, ManaBit.black, ManaBit.red, ManaBit.green] }

    private func lowestColor(_ colors: ManaMask) -> ManaMask {
        protectionBits.first { colors & $0 != 0 } ?? 0
    }

    /// Barva, které má soupeř nejvíc bytostí, jež by mohly blokovat tvoje útočníky (dostanou ochranu),
    /// a kolik takových blokérů je celkem.
    func bestBlockerColor(_ seat: Int, creatures: ManaMask) -> (color: ManaMask, count: Int, total: Int)? {
        let attackers = battlefield.filter { $0.attacking != nil && protectable($0, seat: seat, creatures: creatures) }
        guard !attackers.isEmpty else { return nil }
        let blockers = battlefield.filter { blocker in
            blocker.controller != seat && attackers.contains { $0.attacking == blocker.controller && canBlock(blocker, $0) }
        }
        guard !blockers.isEmpty else { return nil }
        var best: (color: ManaMask, count: Int)?
        for bit in protectionBits {
            let count = blockers.filter { colorsOf($0) & bit != 0 }.count
            if count > 0, best == nil || count > best!.count { best = (bit, count) }
        }
        return best.map { ($0.color, $0.count, blockers.count) }
    }

    /// Kouzlo s ochranou v ruce, které jde teď zaplatit: (index v ruce, mód, které bytosti chrání).
    private func protectionInHand(_ seat: Int) -> (handIndex: Int, mode: Int, creatures: ManaMask)? {
        for (handIndex, card) in players[seat].hand.enumerated() {
            let model = cards[card]
            guard model.instantSpeed, canPay(seat, spellCost(seat, card, fromHand: true)) else { continue }
            for (mode, effects) in model.modes.enumerated() {
                for case .protectionFromColor(let creatures) in effects { return (handIndex, mode, creatures) }
            }
        }
        return nil
    }

    /// Na kterou bytost cílené odstranění na zásobníku nejspíš zamíří (odhad bez placení wardu).
    private func likelyTarget(_ item: StackItem) -> Int? {
        let seat = item.controller
        let resolving = resolvingEffects, colors = resolvingColors
        resolvingEffects = 0
        resolvingColors = colorsOf(item)
        defer {
            resolvingEffects = resolving
            resolvingColors = colors
        }
        for effect in item.effects {
            switch effect {
            case .destroy(let filter, let exile, _):
                if let id = bestTarget(seat, filter: filter, destroy: !exile) { return id }
            case .bounce(let filter), .steal(let filter), .exileUntilLeaves(let filter):
                if let id = bestTarget(seat, filter: filter, destroy: false) { return id }
            case .weaken(let count):
                if let id = bestKill(seat, filter: .creature, damage: amountValue(count, x: item.x, controller: seat), toughnessOnly: true) {
                    return id
                }
            case .damage(let count, let target):
                let damage = amountValue(count, x: item.x, controller: seat)
                switch target {
                case .player: continue
                case .creature(let filter):
                    if let id = bestKill(seat, filter: filter, damage: damage) { return id }
                case .any:
                    if opponents(of: seat).contains(where: { players[$0].life <= damage }) { return nil }
                    if let id = bestKill(seat, filter: .creature, damage: damage, minimumThreat: 2.5) { return id }
                }
            default:
                continue
            }
        }
        return nil
    }

    /// Odpověď na soupeřovo cílené odstranění: kouzlo s ochranou, když míří na bytost, kterou ochrání.
    func protectionResponse(to item: StackItem) -> (seat: Int, handIndex: Int, mode: Int)? {
        let colors = colorsOf(item)
        guard colors != 0, item.counterTarget == nil, item.effects.contains(where: \.isRemoval),
              let id = likelyTarget(item), let target = battlefield.first(where: { $0.id == id }),
              target.controller != item.controller, players[target.controller].alive,
              target.protection & colors == 0,
              let shield = protectionInHand(target.controller),
              protectable(target, seat: target.controller, creatures: shield.creatures)
        else { return nil }
        note(target.controller, "chrání \(cards[target.card].name) před \(item.card.map { cards[$0].name } ?? "schopností")")
        return (target.controller, shield.handIndex, shield.mode)
    }

    /// Ve vlastním útoku před blokováním: ochrana před barvou, která by blokovala nejvíc
    /// (aspoň dva blokéři té barvy, nebo všichni možní blokéři).
    func castProtectionBeforeBlocks(_ seat: Int) {
        guard let shield = protectionInHand(seat),
              let best = bestBlockerColor(seat, creatures: shield.creatures),
              best.count >= 2 || best.count == best.total
        else { return }
        let card = players[seat].hand[shield.handIndex]
        guard putOnStack(seat, card: card, handIndex: shield.handIndex, commanderSlot: nil, x: 0, mode: shield.mode) else { return }
        note(seat, "hraje \(cards[card].name) před blokováním")
        resolveStack()
    }
}
