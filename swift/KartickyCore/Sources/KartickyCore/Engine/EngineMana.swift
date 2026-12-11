import Foundation

// Mana v herním enginu. Barvy jsou bity (W U B R G C), jedna jednotka many je maska barev,
// ze kterých si hráč vybere. Je to rychlejší obdoba `ManaUnit`/`payment` ze zkušební hry:
// engine platí tisíckrát za hru.

/// Maska barev jedné jednotky many: bit 0 W, 1 U, 2 B, 3 R, 4 G, 5 C.
typealias ManaMask = UInt8

enum ManaBit {
    static let white: ManaMask = 1
    static let blue: ManaMask = 2
    static let black: ManaMask = 4
    static let red: ManaMask = 8
    static let green: ManaMask = 16
    static let colorless: ManaMask = 32
    static let anyColor: ManaMask = 31

    static func mask(_ colors: some Sequence<String>) -> ManaMask {
        var result: ManaMask = 0
        for color in colors {
            switch color {
            case "W": result |= white
            case "U": result |= blue
            case "B": result |= black
            case "R": result |= red
            case "G": result |= green
            case "C": result |= colorless
            default: break
            }
        }
        return result
    }
}

/// Náklad kouzla: obecná mana, barevné značky (maska = kterou barvou jde značka zaplatit) a X.
struct EngineCost: Hashable, Sendable {
    var generic = 0
    var colored: [ManaMask] = []
    var hasX = false

    var total: Int { generic + colored.count }

    /// Součet dvou cen (cena kouzla a kicker).
    static func + (lhs: EngineCost, rhs: EngineCost) -> EngineCost {
        EngineCost(generic: lhs.generic + rhs.generic, colored: lhs.colored + rhs.colored, hasX: lhs.hasX || rhs.hasX)
    }

    init(generic: Int = 0, colored: [ManaMask] = [], hasX: Bool = false) {
        self.generic = generic
        self.colored = colored
        self.hasX = hasX
    }

    /// Z textu nákladu („{2}{W}{U/B}{X}“). Hybrid je jedna z barev, {2/W} a phyrexian jako barva.
    init(_ text: String) {
        for symbol in manaSymbols(text.components(separatedBy: " // ")[0]) {
            if let number = Int(symbol) {
                generic += number
            } else if symbol == "X" {
                hasX = true
            } else if symbol == "S" {
                generic += 1
            } else {
                let mask = ManaBit.mask(symbol.split(separator: "/").map(String.init))
                if mask != 0 { colored.append(mask) }
            }
        }
    }

    func adding(_ extra: Int) -> EngineCost {
        EngineCost(generic: generic + extra, colored: colored, hasX: hasX)
    }
}

/// Jednotka many k dispozici: maska barev a zdroj (index permanentu, −1 = mana v zásobě).
struct ManaAvailable {
    var mask: ManaMask
    var source: Int
}

/// Které jednotky (indexy do `units`) zaplatí náklad, nebo `nil`. Barevné značky napřed
/// (od nejméně pružných jednotek, s návratem), obecná mana z toho, co se hodí nejmíň jinam.
func enginePayment(_ cost: EngineCost, extra: Int = 0, units: [ManaAvailable]) -> [Int]? {
    let generic = cost.generic + extra
    guard units.count >= generic + cost.colored.count else { return nil }
    var used = [Bool](repeating: false, count: units.count)
    // Méně pružné jednotky dřív; mana v zásobě (source −1) úplně první, jinak by propadla.
    let order = units.indices.sorted { lhs, rhs in
        let left = units[lhs], right = units[rhs]
        if (left.source < 0) != (right.source < 0) { return left.source < 0 }
        let leftBits = left.mask.nonzeroBitCount, rightBits = right.mask.nonzeroBitCount
        return leftBits != rightBits ? leftBits < rightBits : lhs < rhs
    }
    let requirements = cost.colored.sorted { $0.nonzeroBitCount < $1.nonzeroBitCount }

    // Nutná podmínka napřed (rychlé „ne“): na každý druh barevného požadavku dost jednotek, které ho umí.
    var needs: [ManaMask: Int] = [:]
    for requirement in requirements { needs[requirement, default: 0] += 1 }
    for (requirement, count) in needs where units.lazy.filter({ $0.mask & requirement != 0 }).count < count { return nil }

    func assign(_ index: Int) -> Bool {
        guard index < requirements.count else { return true }
        // Jednotky se stejnou maskou jsou zaměnitelné: z každé masky se zkouší jen první volná
        // (jinak backtracking při nesplnitelné ceně zkouší všechna pořadí stejných zemí).
        var tried: [ManaMask] = []
        for unit in order where !used[unit] && units[unit].mask & requirements[index] != 0 {
            if tried.contains(units[unit].mask) { continue }
            tried.append(units[unit].mask)
            used[unit] = true
            if assign(index + 1) { return true }
            used[unit] = false
        }
        return false
    }
    guard assign(0) else { return nil }
    var result = units.indices.filter { used[$0] }
    var left = generic
    if left > 0 {
        // Na obecnou manu: zásoba, bezbarvá, pak od nejméně pružných.
        let rest = order.filter { !used[$0] }.sorted { lhs, rhs in
            func rank(_ unit: ManaAvailable) -> Int {
                if unit.source < 0 { return -1 }
                return unit.mask == ManaBit.colorless ? 0 : unit.mask.nonzeroBitCount
            }
            let left = rank(units[lhs]), right = rank(units[rhs])
            return left != right ? left < right : lhs < rhs
        }
        guard rest.count >= left else { return nil }
        for unit in rest where left > 0 {
            result.append(unit)
            left -= 1
        }
    }
    return result
}
