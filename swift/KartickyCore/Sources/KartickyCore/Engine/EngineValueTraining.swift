import Foundation

// Učení sítě ohodnocení pozice (`EngineValueNet.swift`) ze hry sama se sebou:
// 1. `ValueSelfPlay.play` odehraje hry hotových balíčků; na začátku každého tahu zapíše popis pozice
//    každého živého hráče a po hře k němu doplní, jak to pro toho hráče dopadlo (výhra 1, prohra 0).
// 2. `ValueTrainer.train` na tom naučí síť předpovídat výsledek z pozice.
// 3. `ValueSelfPlay.arena` změří, jestli pilot se sítí vyhrává častěji než bez ní (párově na stejných hrách).
// Další generace hraje se sítí z předchozí a učí se z vlastních her. Vše deterministické podle semínka.

/// Jeden vzorek: pozice z pohledu hráče a výsledek jeho hry.
public struct ValueSample: Sendable, Hashable {
    /// Číslo hry (aby ověřovací vzorky byly z jiných her než trénovací).
    public var game: Int
    public var features: [Double]
    /// 1 = hráč hru vyhrál, 0 = prohrál; nerozhodnutá hra se dělí mezi přeživší.
    public var outcome: Double

    public init(game: Int, features: [Double], outcome: Double) {
        self.game = game
        self.features = features
        self.outcome = outcome
    }
}

// MARK: - Soubor se vzorky

/// Binární soubor vzorků: „KVAL“, verze popisu, počet čísel ve vzorku, pak vzorky (hra UInt32, výsledek Float32,
/// čísla Float32), vše little-endian. JSON by u statisíců vzorků byl zbytečně velký.
public enum ValueDataset {
    public enum Failure: Error { case notDataset, otherFeatureVersion(Int) }

    public static func encode(_ samples: [ValueSample]) -> Data {
        var data = Data("KVAL".utf8)
        func put32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func putFloat(_ value: Double) { put32(Float(value).bitPattern) }
        put32(UInt32(ValueNet.currentFeatureVersion))
        put32(UInt32(ValueNet.featureCount))
        for sample in samples {
            put32(UInt32(truncatingIfNeeded: sample.game))
            putFloat(sample.outcome)
            for value in sample.features { putFloat(value) }
        }
        return data
    }

    public static func decode(_ data: Data) throws -> [ValueSample] {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, Array(bytes[0..<4]) == Array("KVAL".utf8) else { throw Failure.notDataset }
        func read32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
        let version = Int(read32(4))
        let count = Int(read32(8))
        guard version == ValueNet.currentFeatureVersion, count == ValueNet.featureCount else {
            throw Failure.otherFeatureVersion(version)
        }
        let stride = 4 * (2 + count)
        var samples: [ValueSample] = []
        samples.reserveCapacity((bytes.count - 12) / stride)
        var offset = 12
        while offset + stride <= bytes.count {
            let game = Int(read32(offset))
            let outcome = Double(Float(bitPattern: read32(offset + 4)))
            var features = [Double](repeating: 0, count: count)
            for i in 0..<count { features[i] = Double(Float(bitPattern: read32(offset + 8 + 4 * i))) }
            samples.append(ValueSample(game: game, features: features, outcome: outcome))
            offset += stride
        }
        return samples
    }
}

// MARK: - Hry sama se sebou

public struct ValueArenaReport: Sendable, Hashable {
    public var games: Int
    /// Výhry sedadla se sítí a téhož sedadla ve stejné hře bez sítě.
    public var netWins: Int
    public var baselineWins: Int
    /// Hry, které síť otočila z prohry na výhru, a naopak.
    public var gained: Int
    public var lost: Int

    public var netWinRate: Double { games > 0 ? Double(netWins) / Double(games) : 0 }
    public var baselineWinRate: Double { games > 0 ? Double(baselineWins) / Double(games) : 0 }
    /// Rozdíl je větší než šum (stejné kritérium jako u výměn karet v Tune, zhruba 95 %).
    public var isClear: Bool {
        let flipped = gained + lost
        guard flipped >= 6 else { return false }
        return Double(abs(gained - lost)) > 1.96 * Double(flipped).squareRoot()
    }
}

public enum ValueSelfPlay {
    /// Stůl hry: `players` různých balíčků z `field` vylosovaných jen podle semínka hry.
    static func table(_ field: [EngineDeck], players: Int, gameSeed: UInt64) -> [EngineDeck] {
        var picker = SeededRandom(seed: gameSeed ^ 0x5EED_5A1F)
        var pool = Array(field.indices)
        var table: [EngineDeck] = []
        for _ in 0..<players {
            if pool.isEmpty { pool = Array(field.indices) }
            table.append(field[pool.remove(at: Int.random(in: 0..<pool.count, using: &picker))])
        }
        return table
    }

    static func gameSeeds(_ count: Int, seed: UInt64) -> [UInt64] {
        var random = SeededRandom(seed: seed)
        return (0..<count).map { _ in random.next() }
    }

    /// Odehraje `games` her a vrátí vzorky ze všech. S `net` plánují všichni hráči se sítí (další generace),
    /// bez ní s ručním odhadem. `gameOffset` posune čísla her (při spojování dávek).
    public static func play(
        field: [EngineDeck], games: Int, seed: UInt64, players: Int = 4, net: ValueNet? = nil, maxTurns: Int = 25,
        gameOffset: Int = 0
    ) -> [ValueSample] {
        guard !field.isEmpty, games > 0 else { return [] }
        let seeds = gameSeeds(games, seed: seed)
        let results = Slots<[ValueSample]>(count: games)
        DispatchQueue.concurrentPerform(iterations: games) { index in
            let decks = table(field, players: players, gameSeed: seeds[index])
            let game = EngineGame(decks: decks, seed: seeds[index], maxTurns: maxTurns)
            if let net, net.isUsable {
                for seat in decks.indices { game.valueNets[seat] = net }
            }
            game.valueSamples = []
            _ = game.run()
            results.set(index, game.labeledSamples(game: gameOffset + index))
        }
        return results.all.flatMap(\.self)
    }

    /// Párové měření: v každé hře má síť jedno sedadlo (po hrách se střídá) a stejná hra se odehraje znovu
    /// bez sítě (nebo se sítí `baseline`). Ostatní hráči hrají v obou stejně.
    public static func arena(
        field: [EngineDeck], games: Int, seed: UInt64, players: Int = 4, net: ValueNet, baseline: ValueNet? = nil,
        maxTurns: Int = 25
    ) -> ValueArenaReport {
        var report = ValueArenaReport(games: 0, netWins: 0, baselineWins: 0, gained: 0, lost: 0)
        guard !field.isEmpty, games > 0 else { return report }
        let seeds = gameSeeds(games, seed: seed)
        let results = Slots<(Bool, Bool)>(count: games)
        DispatchQueue.concurrentPerform(iterations: games) { index in
            let decks = table(field, players: players, gameSeed: seeds[index])
            let seat = index % decks.count
            func won(with candidate: ValueNet?) -> Bool {
                let game = EngineGame(decks: decks, seed: seeds[index], maxTurns: maxTurns)
                if let candidate, candidate.isUsable { game.valueNets[seat] = candidate }
                return game.run().winner == seat
            }
            results.set(index, (won(with: net), won(with: baseline)))
        }
        for (withNet, without) in results.all {
            report.games += 1
            if withNet { report.netWins += 1 }
            if without { report.baselineWins += 1 }
            if withNet && !without { report.gained += 1 }
            if without && !withNet { report.lost += 1 }
        }
        return report
    }
}

extension EngineGame {
    /// Na začátku tahu: popis pozice každého živého hráče (jen když se vzorky sbírají).
    func recordValueSamples() {
        guard valueSamples != nil else { return }
        for seat in players.indices where players[seat].alive {
            valueSamples?.append((seat: seat, features: valueFeatures(seat)))
        }
    }

    /// Vzorky hry s výsledkem: vítěz 1, ostatní 0; nerozhodnutá hra 1/počet přeživších pro každého přeživšího.
    func labeledSamples(game: Int) -> [ValueSample] {
        let alive = players.indices.filter { players[$0].alive }
        func outcome(_ seat: Int) -> Double {
            if finished, let winner { return winner == seat ? 1 : 0 }
            return players[seat].alive && !alive.isEmpty ? 1 / Double(alive.count) : 0
        }
        return (valueSamples ?? []).map { ValueSample(game: game, features: $0.features, outcome: outcome($0.seat)) }
    }
}

/// Výsledky z více vláken najednou (každé vlákno píše jen do svého políčka).
private final class Slots<Value>: @unchecked Sendable {
    private var slots: [Value?]
    private let lock = NSLock()

    init(count: Int) { slots = Array(repeating: nil, count: count) }

    func set(_ index: Int, _ value: Value) {
        lock.lock()
        slots[index] = value
        lock.unlock()
    }

    var all: [Value] { slots.compactMap(\.self) }
}

// MARK: - Trénink

public struct ValueTrainingReport: Sendable, Hashable {
    public var trainSamples: Int
    public var validationSamples: Int
    /// Průměrná logaritmická ztráta (binary cross-entropy) po poslední epoše.
    public var trainLoss: Double
    public var validationLoss: Double
    /// Ztráta, kdyby síť pro každého hlásila jen průměrnou šanci (síť musí být lepší).
    public var baselineLoss: Double
    /// Brierovo skóre na ověřovacích hrách (průměr čtverců chyb pravděpodobnosti).
    public var validationBrier: Double
}

public enum ValueTrainer {
    public struct Settings: Sendable {
        public var hidden: [Int] = [64, 32]
        public var epochs = 20
        public var batch = 256
        public var rate = 0.001
        public var weightDecay = 0.0001
        /// Early stopping: po kolika epochách bez zlepšení na ověřovacích hrách trénink skončí. Vrací se síť
        /// z epochy s nejnižší ztrátou na ověření (pozice z jedné hry jsou si podobné a síť se rychle přeučí).
        public var patience = 3
        /// Kolik her (ne vzorků) jde stranou na ověření.
        public var validationShare = 0.1
        public var seed: UInt64 = 1

        public init() {}
    }

    /// Naučí síť předpovídat `outcome` z `features` (Adam, binary cross-entropy). `start` = pokračovat z dřívější sítě
    /// stejného tvaru (normalizace se pak nemění).
    public static func train(
        _ samples: [ValueSample], settings: Settings = Settings(), start: ValueNet? = nil, note: String = "",
        progress: ((Int, Double, Double) -> Void)? = nil
    ) -> (net: ValueNet, report: ValueTrainingReport) {
        let inputs = ValueNet.featureCount
        var random = SeededRandom(seed: settings.seed)
        // Ověřovací hry: podle čísla hry, deterministicky.
        let validationGames = Set(Set(samples.map(\.game)).filter { game in
            var mix = SeededRandom(seed: UInt64(truncatingIfNeeded: game) ^ settings.seed)
            return Double(mix.next() % 10_000) / 10_000 < settings.validationShare
        })
        let train = samples.filter { !validationGames.contains($0.game) && $0.features.count == inputs }
        let validation = samples.filter { validationGames.contains($0.game) && $0.features.count == inputs }

        var net: ValueNet
        if let start, start.isUsable, start.layers.map(\.outputs).dropLast() == settings.hidden[...] {
            net = start
        } else {
            let (mean, scale) = normalization(train.isEmpty ? samples : train, inputs: inputs)
            var layers: [ValueNet.Layer] = []
            var width = inputs
            for outputs in settings.hidden + [1] {
                // He: rozptyl 2 / počet vstupů, Gaussovo rozdělení přes Box–Muller.
                let deviation = (2 / Double(width)).squareRoot()
                let weights = (0..<(outputs * width)).map { _ in gaussian(&random) * deviation }
                layers.append(ValueNet.Layer(inputs: width, outputs: outputs, weights: weights, biases: Array(repeating: 0, count: outputs)))
                width = outputs
            }
            net = ValueNet(layers: layers, mean: mean, scale: scale)
        }
        net.note = note

        var optimizer = Adam(net)
        var order = Array(train.indices)
        var trainLoss = 0.0
        var best: ValueNet?
        var bestLoss = Double.infinity
        var stale = 0
        for epoch in 0..<settings.epochs {
            order.shuffle(using: &random)
            var total = 0.0
            var offset = 0
            while offset < order.count {
                let batch = order[offset..<min(order.count, offset + settings.batch)]
                var gradient = Gradient(net)
                for index in batch {
                    total += gradient.accumulate(net, train[index])
                }
                optimizer.step(&net, gradient, count: batch.count, rate: settings.rate, decay: settings.weightDecay)
                offset += settings.batch
            }
            trainLoss = order.isEmpty ? 0 : total / Double(order.count)
            let checked = loss(net, validation).loss
            progress?(epoch + 1, trainLoss, checked)
            if validation.isEmpty { continue }
            if checked < bestLoss {
                bestLoss = checked
                best = net
                stale = 0
            } else {
                stale += 1
                if stale >= settings.patience { break }
            }
        }
        if let best { net = best }

        let checked = loss(net, validation)
        let average = train.isEmpty ? 0.5 : train.reduce(0) { $0 + $1.outcome } / Double(train.count)
        let baseline = validation.isEmpty ? 0 : validation.reduce(0) { $0 + crossEntropy(average, $1.outcome) } / Double(validation.count)
        let report = ValueTrainingReport(
            trainSamples: train.count, validationSamples: validation.count, trainLoss: trainLoss,
            validationLoss: checked.loss, baselineLoss: baseline, validationBrier: checked.brier
        )
        return (net, report)
    }

    static func loss(_ net: ValueNet, _ samples: [ValueSample]) -> (loss: Double, brier: Double) {
        guard !samples.isEmpty else { return (0, 0) }
        var loss = 0.0, brier = 0.0
        for sample in samples {
            let p = net.evaluate(sample.features)
            loss += crossEntropy(p, sample.outcome)
            brier += (p - sample.outcome) * (p - sample.outcome)
        }
        return (loss / Double(samples.count), brier / Double(samples.count))
    }

    static func crossEntropy(_ p: Double, _ y: Double) -> Double {
        let q = min(max(p, 1e-7), 1 - 1e-7)
        return -(y * log(q) + (1 - y) * log(1 - q))
    }

    static func normalization(_ samples: [ValueSample], inputs: Int) -> (mean: [Double], scale: [Double]) {
        var mean = [Double](repeating: 0, count: inputs)
        var square = [Double](repeating: 0, count: inputs)
        for sample in samples {
            for i in 0..<inputs {
                mean[i] += sample.features[i]
                square[i] += sample.features[i] * sample.features[i]
            }
        }
        let count = Double(max(1, samples.count))
        var scale = [Double](repeating: 1, count: inputs)
        for i in 0..<inputs {
            mean[i] /= count
            let variance = square[i] / count - mean[i] * mean[i]
            scale[i] = variance > 1e-8 ? variance.squareRoot() : 1
        }
        return (mean, scale)
    }

    static func gaussian(_ random: inout SeededRandom) -> Double {
        let u = max(1e-12, Double(random.next() >> 11) / Double(1 << 53))
        let v = Double(random.next() >> 11) / Double(1 << 53)
        return (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)
    }
}

/// Součet gradientů přes dávku (zpětné šíření pro síť s ReLU a sigmoidou na výstupu).
private struct Gradient {
    var weights: [[Double]]
    var biases: [[Double]]

    init(_ net: ValueNet) {
        weights = net.layers.map { [Double](repeating: 0, count: $0.weights.count) }
        biases = net.layers.map { [Double](repeating: 0, count: $0.biases.count) }
    }

    /// Přičte gradient jednoho vzorku, vrátí jeho ztrátu.
    mutating func accumulate(_ net: ValueNet, _ sample: ValueSample) -> Double {
        var activations = [net.normalized(sample.features)]
        for (number, layer) in net.layers.enumerated() {
            activations.append(layer.forward(activations[number], relu: number < net.layers.count - 1))
        }
        let p = sigmoid(activations.last?.first ?? 0)
        // d ztráta / d logit pro sigmoidu s cross-entropy.
        var delta = [p - sample.outcome]
        for number in stride(from: net.layers.count - 1, through: 0, by: -1) {
            let layer = net.layers[number]
            let input = activations[number]
            var previous = [Double](repeating: 0, count: layer.inputs)
            for o in 0..<layer.outputs {
                let d = delta[o]
                if d == 0 { continue }
                biases[number][o] += d
                let row = o * layer.inputs
                for i in 0..<layer.inputs {
                    weights[number][row + i] += d * input[i]
                    previous[i] += d * layer.weights[row + i]
                }
            }
            if number > 0 {
                // ReLU skryté vrstvy: gradient jen tam, kde byl výstup kladný.
                for i in previous.indices where input[i] <= 0 { previous[i] = 0 }
            }
            delta = previous
        }
        return ValueTrainer.crossEntropy(p, sample.outcome)
    }
}

private struct Adam {
    var mWeights: [[Double]]
    var vWeights: [[Double]]
    var mBiases: [[Double]]
    var vBiases: [[Double]]
    var steps = 0

    init(_ net: ValueNet) {
        mWeights = net.layers.map { [Double](repeating: 0, count: $0.weights.count) }
        vWeights = mWeights
        mBiases = net.layers.map { [Double](repeating: 0, count: $0.biases.count) }
        vBiases = mBiases
    }

    mutating func step(_ net: inout ValueNet, _ gradient: Gradient, count: Int, rate: Double, decay: Double) {
        guard count > 0 else { return }
        steps += 1
        let beta1 = 0.9, beta2 = 0.999, epsilon = 1e-8
        let correction1 = 1 - pow(beta1, Double(steps))
        let correction2 = 1 - pow(beta2, Double(steps))
        let scale = 1 / Double(count)
        for number in net.layers.indices {
            for i in net.layers[number].weights.indices {
                let g = gradient.weights[number][i] * scale + decay * net.layers[number].weights[i]
                mWeights[number][i] = beta1 * mWeights[number][i] + (1 - beta1) * g
                vWeights[number][i] = beta2 * vWeights[number][i] + (1 - beta2) * g * g
                net.layers[number].weights[i] -= rate * (mWeights[number][i] / correction1) / ((vWeights[number][i] / correction2).squareRoot() + epsilon)
            }
            for i in net.layers[number].biases.indices {
                let g = gradient.biases[number][i] * scale
                mBiases[number][i] = beta1 * mBiases[number][i] + (1 - beta1) * g
                vBiases[number][i] = beta2 * vBiases[number][i] + (1 - beta2) * g * g
                net.layers[number].biases[i] -= rate * (mBiases[number][i] / correction1) / ((vBiases[number][i] / correction2).squareRoot() + epsilon)
            }
        }
    }
}
