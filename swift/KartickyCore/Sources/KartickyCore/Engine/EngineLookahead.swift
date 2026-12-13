import Foundation

// Plánování dopředu: před důležitým rozhodnutím (co seslat, kým a na koho útočit) si hráč každou
// možnost zkusmo dohraje v kopii hry až do začátku svého dalšího tahu, včetně odpovědí a protiútoků
// soupeřů, a vybere tu, po které stojí nejlíp. Soupeřovy karty v ruce ani pořadí knihoven nezná:
// v každé zkušební kopii se jim ruka vrátí do knihovny, zamíchá a lízne znovu, a míchají se i
// knihovny (včetně jeho vlastní). Všechny možnosti se zkouší na stejných zamíchaných kopiích, aby
// se porovnávaly férově. Běží jen deterministický kód v telefonu, bez sítě a bez AI služeb.

extension EngineGame {
    /// Kolik nejlépe ohodnocených kouzel se zkouší dohrát.
    static let planningCandidates = 2
    /// Kolik různě zamíchaných kopií hry dostane každá možnost (víc kopií hru v testech nezlepšilo).
    static let planningSamples = 1
    /// O kolik musí jiná možnost vyjít líp než výchozí odhad, aby ji hráč zvolil (šum ze zkoušek).
    static let planningMargin = 0.75
    /// Když je nejlepší kouzlo podle odhadu o tolik napřed, zkušební dohrání se vynechá (volba je jasná).
    static let planningGap = 25.0

    /// Index nejlepší možnosti; možnost 0 je výchozí odhad. `apply` provede možnost v kopii a dohraje tah.
    func bestOption(_ seat: Int, count: Int, apply: (EngineGame, Int) -> Void) -> Int {
        guard count > 1 else { return 0 }
        var best = 0
        var bestScore = -Double.infinity
        lastPlanningScores = []
        for option in 0..<count {
            var total = 0.0
            for sample in 0..<Self.planningSamples {
                let copy = EngineGame(copying: self)
                copy.hideInformation(from: seat, sample: sample)
                apply(copy, option)
                copy.playOn(until: seat)
                total += copy.standing(seat)
            }
            let score = total / Double(Self.planningSamples) - (option == 0 ? 0 : Self.planningMargin)
            lastPlanningScores.append(score)
            if score > bestScore {
                best = option
                bestScore = score
            }
        }
        return best
    }

    /// Zkušební kopie neví, co je v cizích rukou ani v jakém pořadí leží knihovny, a nezná ani budoucí náhodu hry.
    /// Skryté zóny se před zamícháním seřadí, takže výsledek závisí jen na tom, co hráč vidí (kolik karet má kdo
    /// v ruce a v knihovně, a které to dohromady jsou), ne na tom, které konkrétní karty soupeř drží.
    func hideInformation(from seat: Int, sample: Int) {
        var shuffle = SeededRandom(
            seed: UInt64(nextId) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(turnCount) &* 0xBF58_476D_1CE4_E5B9
                &+ UInt64(seat * 31 + sample + 1)
        )
        for other in players.indices where players[other].alive {
            if other == seat {
                players[other].library = players[other].library.sorted().shuffled(using: &shuffle)
                continue
            }
            let count = players[other].hand.count
            let pool = (players[other].library + players[other].hand).sorted().shuffled(using: &shuffle)
            players[other].hand = Array(pool.suffix(count))
            players[other].library = Array(pool.dropLast(count))
        }
        // Náhoda zkušebního dohrání je odvozená z toho, co hráč vidí, ne z proudu náhody skutečné hry.
        random = SeededRandom(seed: shuffle.next())
    }

    /// Jak dobře na tom hráč je proti průměrnému soupeři (vyřazený soupeř = 0).
    func standing(_ seat: Int) -> Double {
        if finished, let winner { return winner == seat ? 1000 : -1000 }
        guard players[seat].alive else { return -1000 }
        // Naučená síť: odhad šance na výhru v procentech (výhra a prohra výše zůstávají ±1000).
        if let net = valueNets[seat] { return 100 * net.evaluate(valueFeatures(seat)) }
        let rivals = players.indices.filter { $0 != seat }
        guard !rivals.isEmpty else { return 0 }
        let others = rivals.reduce(0.0) { $0 + (players[$1].alive ? position($1) : 0) } / Double(rivals.count)
        return position(seat) - others
    }

    /// Životy (každý další má menší cenu), karty v ruce a síla na stole.
    private func position(_ seat: Int) -> Double {
        let player = players[seat]
        var value = 8 * Double(max(0, player.life)).squareRoot() - 2.5 * Double(player.poison)
        value += 1.2 * Double(player.hand.count)
        for permanent in battlefield where permanent.controller == seat {
            value += threat(permanent)
        }
        return value
    }
}
