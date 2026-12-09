import Foundation

// Kostky, mince a los ke stolu. Náhoda je vždy parametr (`random` vrací číslo v [0, 1)), ať jdou testovat.

/// Kostka s `sides` stěnami (1…sides). `random` vrací číslo v [0, 1).
public func rollDie(_ sides: Int, random: () -> Double) -> Int {
    min(sides, 1 + Int(random() * Double(max(1, sides))))
}

public enum CoinSide: String, Sendable {
    case heads = "Panna", tails = "Orel"
}

public func flipCoin(random: () -> Double) -> CoinSide {
    random() < 0.5 ? .heads : .tails
}

/// Planární kostka (Planechase, pravidlo 901.9): 1 stěna planeswalk, 1 chaos, 4 prázdné.
public enum PlanarDieFace: String, Sendable {
    case planeswalk, chaos, blank

    public var label: String {
        switch self {
        case .planeswalk: "Planeswalk"
        case .chaos: "Chaos"
        case .blank: "Nic"
        }
    }
}

public func rollPlanarDie(random: () -> Double) -> PlanarDieFace {
    switch rollDie(6, random: random) {
    case 1: .planeswalk
    case 6: .chaos
    default: .blank
    }
}

/// Náhodně vybraný hráč, který ještě hraje (pravidlo 103.1: o začínajícím rozhoduje náhoda).
public func pickStartingPlayer(_ game: LifeGame, random: () -> Double) -> LifePlayer? {
    let candidates = game.players.filter { !$0.conceded }
    guard !candidates.isEmpty else { return nil }
    return candidates[min(candidates.count - 1, Int(random() * Double(candidates.count)))]
}

/// Barva panelu podle barev velitele (color identity ze Scryfallu): jedna barva = ta, víc = zlatá,
/// bezbarvý velitel = nic se nemění.
public func playerColor(forIdentity letters: [String]) -> PlayerColor? {
    let map: [String: PlayerColor] = ["W": .white, "U": .blue, "B": .black, "R": .red, "G": .green]
    let colors = Set(letters.compactMap { map[$0] })
    if colors.count > 1 { return .gold }
    return colors.first
}
