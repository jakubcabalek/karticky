import Foundation

// Mana ve zkušební hře (goldfish): co karta na bojišti dává za manu (z textu „{T}: Add …“)
// a jestli jde zaplatit náklad kouzla. Je to zjednodušení na zkoušení balíčku, ne celá pravidla:
// jedno klepnutí dá jednu z nabízených možností, aktivované schopnosti s dalším nákladem se nepočítají.

/// Barvy many v pořadí WUBRG a bezbarvá.
public let manaColors = ["W", "U", "B", "R", "G", "C"]
private let anyColor: Set<String> = ["W", "U", "B", "R", "G"]

/// Jedna mana, kterou zdroj dá: kterou z barev si můžeš vybrat.
public typealias ManaUnit = Set<String>

/// Co zdroj dá jedním klepnutím. Prázdné = karta manu nedává.
public func manaProduction(_ card: CardPrinting, commanderIdentity: Set<String>) -> [ManaUnit] {
    let front = card.typeLine.components(separatedBy: " // ")[0]
    var best: [ManaUnit] = []
    for ability in tapAbilities(card.oracleText ?? "") {
        let units = parseAdd(ability, commanderIdentity: commanderIdentity)
        // Víc schopností „{T}: Add“ (např. bolestná země): vybere se jedna, takže se možnosti sjednotí.
        if units.count > best.count {
            let extra = best
            best = units
            for index in extra.indices { best[index].formUnion(extra[index]) }
        } else {
            for index in units.indices { best[index].formUnion(units[index]) }
        }
    }
    if best.isEmpty && containsWord(front, "Land") {
        // Země bez textu (data bez oracleText): barvy z barevné identity, jinak bezbarvá.
        let identity = Set(card.colorIdentity).intersection(anyColor)
        best = [identity.isEmpty ? ["C"] : identity]
    }
    return best
}

/// Části textu za „{T}: Add“ do tečky (i v připomínce u základních zemí „({T}: Add {G}.)“).
private func tapAbilities(_ text: String) -> [String] {
    var result: [String] = []
    var rest = Substring(text)
    while let range = rest.range(of: "{T}: Add ") {
        let tail = rest[range.upperBound...]
        let end = tail.firstIndex(where: { $0 == "." || $0 == "\n" }) ?? tail.endIndex
        result.append(String(tail[..<end]))
        rest = tail[end...]
    }
    return result
}

/// Mana z ručně přepsané věty („{t}: add {c}.“, viz `CardScripts`): text za „add “.
func scriptedMana(_ text: String) -> [ManaUnit] {
    parseAdd(text, commanderIdentity: [])
}

private func parseAdd(_ text: String, commanderIdentity: Set<String>) -> [ManaUnit] {
    let lower = text.lowercased()
    if lower.contains("of any color") || lower.contains("of any one color") || lower.contains("any type") {
        let count = lower.hasPrefix("two") ? 2 : lower.hasPrefix("three") ? 3 : 1
        let colors: ManaUnit
        if lower.contains("commander's color identity") {
            colors = commanderIdentity.intersection(anyColor).isEmpty ? ["C"] : commanderIdentity.intersection(anyColor)
        } else {
            colors = anyColor
        }
        return Array(repeating: colors, count: count)
    }
    if lower.contains("of the chosen color") {
        // „As this artifact enters, choose a color. … {T}: Add one mana of the chosen color.“ (Heraldic Banner,
        // Coldsteel Heart): hráč si zvolí barvu ze své barevné identity velitele; bez velitele jakoukoli.
        let identity = commanderIdentity.intersection(anyColor)
        return Array(repeating: identity.isEmpty ? anyColor : identity, count: lower.hasPrefix("two") ? 2 : 1)
    }
    let symbols = manaSymbols(text).filter { manaColors.contains($0) }
    guard !symbols.isEmpty else { return [] }
    // „{R} or {G}“, „{W}, {U}, or {B}“: jedna mana z vybraných barev; jinak každá značka jedna mana.
    if lower.contains(" or ") {
        return [Set(symbols)]
    }
    return symbols.map { [$0] }
}

/// Obsah složených závorek: „{2}{W/U}“ → ["2", "W/U"].
func manaSymbols(_ text: String) -> [String] {
    var result: [String] = []
    var rest = Substring(text)
    while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
        result.append(rest[rest.index(after: open)..<close].uppercased())
        rest = rest[rest.index(after: close)...]
    }
    return result
}

/// Náklad kouzla: obecná mana a barevné značky (každá jedna mana z dané sady barev).
public struct ManaCost: Hashable, Sendable {
    public var generic: Int
    public var colored: [ManaUnit]

    public init(generic: Int = 0, colored: [ManaUnit] = []) {
        self.generic = generic
        self.colored = colored
    }

    /// Z textu nákladu přední strany. X je 0, hybrid {W/U} je jedna z barev, {2/W} a phyrexian {W/P} jako {W}.
    public init(_ cost: String) {
        self.init()
        for symbol in manaSymbols(cost.components(separatedBy: " // ")[0]) {
            if let number = Int(symbol) {
                generic += number
                continue
            }
            let parts = Set(symbol.split(separator: "/").map(String.init)).intersection(Set(manaColors))
            if !parts.isEmpty {
                colored.append(parts)
            } else if symbol == "S" {
                generic += 1
            }
        }
    }

    public var total: Int { generic + colored.count }

    public func adding(generic extra: Int) -> ManaCost {
        ManaCost(generic: generic + extra, colored: colored)
    }
}

/// Které jednotky many (indexy v `units`) zaplatí náklad, nebo `nil`, když to nejde.
/// Barevné značky se přiřazují nejdřív (s návratem), na obecnou manu zbydou nejméně pružné jednotky.
public func payment(for cost: ManaCost, from units: [ManaUnit]) -> [Int]? {
    guard units.count >= cost.total else { return nil }
    let requirements = cost.colored.sorted { $0.count < $1.count }
    // Méně pružné jednotky dřív, ať „cokoli“ zůstane na později.
    let order = units.indices.sorted { units[$0].count != units[$1].count ? units[$0].count < units[$1].count : $0 < $1 }
    var used = Set<Int>()

    func assign(_ index: Int) -> Bool {
        guard index < requirements.count else { return true }
        for unit in order where !used.contains(unit) && !units[unit].isDisjoint(with: requirements[index]) {
            used.insert(unit)
            if assign(index + 1) { return true }
            used.remove(unit)
        }
        return false
    }
    guard assign(0) else { return nil }
    // Na obecnou manu nejdřív bezbarvá (Sol Ring), barevná zůstane na barevné značky dalších kouzel.
    let rest = order.filter { !used.contains($0) }.sorted { lhs, rhs in
        let left = units[lhs] == ["C"] ? 0 : units[lhs].count
        let right = units[rhs] == ["C"] ? 0 : units[rhs].count
        return left != right ? left < right : lhs < rhs
    }
    guard rest.count >= cost.generic else { return nil }
    return Array(used) + rest.prefix(cost.generic)
}

/// Kolik many je k dispozici celkem a kolik jednotek umí kterou barvu (jedna jednotka se může počítat
/// u víc barev).
public struct ManaSummary: Hashable, Sendable {
    public var total: Int
    public var byColor: [String: Int]

    public init(_ units: [ManaUnit]) {
        total = units.count
        var counts: [String: Int] = [:]
        for unit in units {
            for color in unit { counts[color, default: 0] += 1 }
        }
        byColor = counts
    }
}
