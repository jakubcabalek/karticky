import Foundation

// Naučené ohodnocení pozice: malá neuronová síť odhadne, s jakou pravděpodobností hráč z dané pozice
// vyhraje. Učí se z her, které engine odehraje sám se sebou (`EngineValueTraining.swift`), ne z ručně
// psaných vah. Pilot ji používá místo ručního `position` při zkušebním dohrání tahů (`standing`),
// ale jen u sedadel, kterým ji někdo dá (`valueNets`); bez sítě hraje engine stejně jako dřív. Simulace v aplikaci
// (stůl, Tune, bracket, trénink pilota) dávají všem hráčům přibalenou síť (`ValueNet.bundled`, `learnedValue`).
// Síť vidí jen to, co hráč vidí: svůj stůl a ruku, a u soupeřů veřejné zóny a počty karet.

/// Plně propojená síť: skryté vrstvy s ReLU, na konci jeden výstup přes sigmoidu (pravděpodobnost výhry).
public struct ValueNet: Codable, Sendable, Hashable {
    public struct Layer: Codable, Sendable, Hashable {
        public var inputs: Int
        public var outputs: Int
        /// Váhy po řádcích: `weights[o * inputs + i]`.
        public var weights: [Double]
        public var biases: [Double]

        public init(inputs: Int, outputs: Int, weights: [Double], biases: [Double]) {
            self.inputs = inputs
            self.outputs = outputs
            self.weights = weights
            self.biases = biases
        }
    }

    /// Verze popisu pozice (`EngineGame.valueFeatures`). Síť pro jiný popis se nepoužije.
    public var featureVersion: Int
    public var layers: [Layer]
    /// Normalizace vstupů z trénovacích dat: (x − mean) / scale.
    public var mean: [Double]
    public var scale: [Double]
    /// Odkud síť je (generace, počet her a vzorků, chyba na ověřovacích hrách).
    public var note: String

    public init(featureVersion: Int = ValueNet.currentFeatureVersion, layers: [Layer], mean: [Double], scale: [Double], note: String = "") {
        self.featureVersion = featureVersion
        self.layers = layers
        self.mean = mean
        self.scale = scale
        self.note = note
    }

    public static let currentFeatureVersion = 1

    /// Síť přibalená k aplikaci (`Resources/ValueNet.json`, natrénovaná nástrojem `tools/pilot-learn`).
    /// Plánují s ní všichni hráči v simulacích stolu (3 a víc hráčů); souboje 1 na 1 zůstávají u ručního odhadu,
    /// protože síť se učila jen na hrách ve čtyřech.
    public static let bundled: ValueNet? = {
        guard let url = Bundle.module.url(forResource: "ValueNet", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let net = try? ValueNet.decoded(data),
              net.isUsable
        else { return nil }
        return net
    }()
    /// Délka popisu pozice (vstup sítě).
    public static var featureCount: Int { EngineGame.valueFeatureCount }

    public var inputCount: Int { layers.first?.inputs ?? 0 }
    public var isUsable: Bool { featureVersion == Self.currentFeatureVersion && inputCount == Self.featureCount }

    /// Pravděpodobnost výhry (0–1) pro popis pozice `features`.
    public func evaluate(_ features: [Double]) -> Double {
        var x = normalized(features)
        for (number, layer) in layers.enumerated() {
            x = layer.forward(x, relu: number < layers.count - 1)
        }
        return sigmoid(x.first ?? 0)
    }

    func normalized(_ features: [Double]) -> [Double] {
        var x = features
        for i in x.indices where i < mean.count {
            x[i] = (x[i] - mean[i]) / scale[i]
        }
        return x
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) throws -> ValueNet {
        try JSONDecoder().decode(ValueNet.self, from: data)
    }
}

extension ValueNet.Layer {
    func forward(_ x: [Double], relu: Bool) -> [Double] {
        var out = biases
        weights.withUnsafeBufferPointer { w in
            x.withUnsafeBufferPointer { input in
                for o in 0..<outputs {
                    var sum = out[o]
                    let row = o * inputs
                    for i in 0..<inputs { sum += w[row + i] * input[i] }
                    out[o] = relu ? max(0, sum) : sum
                }
            }
        }
        return out
    }
}

func sigmoid(_ x: Double) -> Double { 1 / (1 + exp(-max(-40, min(40, x)))) }

// MARK: - Popis pozice

extension EngineGame {
    /// Čísla za jednoho hráče (`playerFeatures`).
    static let playerFeatureCount = 22
    /// Hráč, nejnebezpečnější živý soupeř, průměr živých soupeřů a společné údaje o hře.
    static let valueFeatureCount = 3 * playerFeatureCount + 6

    /// Popis pozice z pohledu hráče `seat` (vstup sítě). Jen veřejné informace a hráčova vlastní ruka;
    /// z ruky ale bere jen počet karet, takže stejný popis platí i pro soupeře.
    func valueFeatures(_ seat: Int) -> [Double] {
        var features = playerFeatures(seat)
        let rivals = players.indices.filter { $0 != seat && players[$0].alive }
        let empty = [Double](repeating: 0, count: Self.playerFeatureCount)
        if let strongest = rivals.max(by: { playerThreat($0) < playerThreat($1) }) {
            features += playerFeatures(strongest)
            var sum = empty
            for rival in rivals {
                for (i, value) in playerFeatures(rival).enumerated() { sum[i] += value }
            }
            features += sum.map { $0 / Double(rivals.count) }
        } else {
            features += empty + empty
        }
        // Za kolik tahů je hráč znovu na řadě (0 = právě je).
        var until = 0
        var next = active
        while next != seat && until < players.count {
            next = nextAlive(after: next)
            until += 1
        }
        features += [
            Double(players[seat].turns) / 15,
            Double(rivals.count) / 3,
            twoPlayer ? 1 : 0,
            duel ? 1 : 0,
            Double(until) / 3,
            Double(startingLife) / 40,
        ]
        return features
    }

    private func playerFeatures(_ seat: Int) -> [Double] {
        let player = players[seat]
        let life = Double(max(0, player.life))
        let start = Double(max(1, startingLife))
        var lands = 0.0, manaSources = 0.0, creatures = 0.0, power = 0.0, toughness = 0.0
        var evasive = 0.0, lifelink = 0.0, infect = 0.0, threats = 0.0, others = 0.0, commanders = 0.0
        for permanent in battlefield where permanent.controller == seat && !permanent.emblem {
            manaSources += Double(permanent.mana.count + permanent.bonusMana.count)
            threats += threat(permanent)
            if permanent.commanderSlot != nil { commanders += 1 }
            if permanent.types.contains(.land) && !permanent.isCreature {
                lands += 1
            } else if permanent.isCreature {
                let attack = Double(max(0, permanent.power))
                creatures += 1
                power += attack
                toughness += Double(max(0, permanent.toughness))
                let keywords = permanent.keywords
                if !keywords.intersection([.flying, .unblockable, .menace, .trample]).isEmpty { evasive += attack }
                if keywords.contains(.lifelink) { lifelink += attack }
                if keywords.contains(.infect) { infect += attack }
            } else {
                others += 1
            }
        }
        let commanderDamage = player.commanderDamage.max() ?? 0
        return [
            life / start,
            life.squareRoot() / start.squareRoot(),
            Double(player.poison) / 10,
            Double(player.hand.count) / 7,
            Double(player.library.count) / 100,
            lands / 10,
            manaSources / 10,
            creatures / 10,
            power / 20,
            toughness / 20,
            evasive / 20,
            lifelink / 10,
            infect / 10,
            threats / 30,
            others / 10,
            commanders,
            Double(commanderDamage) / 21,
            Double(player.commanderCasts.reduce(0, +)) / 3,
            Double(player.graveyard.count) / 30,
            player.alive ? 1 : 0,
            Double(player.ringLevel) / 4 + Double(player.energy) / 10,
            monarch == seat ? 1 : 0,
        ]
    }
}
