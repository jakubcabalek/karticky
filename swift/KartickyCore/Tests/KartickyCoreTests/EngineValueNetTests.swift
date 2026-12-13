import Foundation
import Testing
@testable import KartickyCore

private func card(_ name: String, _ type: String, _ cost: String = "", text: String? = nil, power: String? = nil, toughness: String? = nil, identity: [String] = []) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string(name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "colorIdentity": .array(identity.map(JSONValue.string)), "keywords": .array([]),
    ]
    if let text { json["oracleText"] = .string(text) }
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private func entry(_ card: CardPrinting, _ quantity: Int = 1) -> CardEntry {
    CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: quantity, finish: .nonfoil, addedAt: nil)
}

private let forest = card("Forest", "Basic Land — Forest", text: "({T}: Add {G}.)", identity: ["G"])
private let bear = card("Grizzly Bears", "Creature — Bear", "{1}{G}", power: "2", toughness: "2")
private let giant = card("Hill Giant", "Creature — Giant", "{3}{G}", power: "3", toughness: "3")
private let general = card("Big Boss", "Legendary Creature — Giant", "{3}{G}", power: "7", toughness: "7", identity: ["G"])

private func deck(_ name: String, _ main: [(CardPrinting, Int)]) -> Deck {
    Deck(
        id: name, name: name, format: "commander", commander: [entry(general)],
        main: main.map { entry($0.0, $0.1) }, createdAt: "", updatedAt: ""
    )
}

private let field = [
    EngineDeck(deck("Medvědi", [(forest, 40), (bear, 59)])),
    EngineDeck(deck("Obři", [(forest, 40), (giant, 59)])),
    EngineDeck(deck("Půl na půl", [(forest, 38), (bear, 30), (giant, 31)])),
]

/// Malá síť se stálými vahami (bez tréninku).
private func fixedNet(hidden: Int = 4) -> ValueNet {
    let inputs = ValueNet.featureCount
    let first = ValueNet.Layer(
        inputs: inputs, outputs: hidden,
        weights: (0..<(inputs * hidden)).map { Double(($0 * 7) % 11) / 50 - 0.1 }, biases: Array(repeating: 0.01, count: hidden)
    )
    let last = ValueNet.Layer(inputs: hidden, outputs: 1, weights: Array(repeating: 0.3, count: hidden), biases: [0])
    return ValueNet(layers: [first, last], mean: Array(repeating: 0, count: inputs), scale: Array(repeating: 1, count: inputs))
}

@Test func valueFeaturesDescribeEverySeat() {
    let game = EngineGame(decks: field + [field[0]], seed: 3)
    for seat in 0..<4 {
        let features = game.valueFeatures(seat)
        #expect(features.count == ValueNet.featureCount)
        let finite = features.allSatisfy { $0.isFinite }
        #expect(finite)
        // Na začátku: 40 životů z 40.
        #expect(features[0] == 1)
    }
    _ = game.run()
    #expect(game.valueFeatures(0).count == ValueNet.featureCount)
}

@Test func valueNetEvaluatesAndRoundTrips() throws {
    let net = fixedNet()
    let features = EngineGame(decks: field, seed: 1).valueFeatures(0)
    let p = net.evaluate(features)
    #expect(p > 0 && p < 1)
    let copy = try ValueNet.decoded(net.encoded())
    #expect(copy == net)
    #expect(copy.evaluate(features) == p)
    var other = net
    other.featureVersion = 0
    #expect(!other.isUsable)
}

@Test func valueDatasetRoundTrips() throws {
    let count = ValueNet.featureCount
    let samples = (0..<5).map { index in
        ValueSample(game: index / 2, features: (0..<count).map { Double($0 + index) / 4 }, outcome: index % 2 == 0 ? 1 : 0)
    }
    let decoded = try ValueDataset.decode(ValueDataset.encode(samples))
    #expect(decoded == samples)
    #expect(throws: ValueDataset.Failure.self) { try ValueDataset.decode(Data("nope".utf8)) }
}

@Test func valueTrainerLearnsSimpleRule() {
    // Výsledek závisí jen na prvním čísle: síť to musí najít líp než pouhý průměr.
    var random = SeededRandom(seed: 11)
    let count = ValueNet.featureCount
    let samples = (0..<3000).map { index -> ValueSample in
        let features = (0..<count).map { _ in Double(random.next() % 1000) / 1000 }
        return ValueSample(game: index, features: features, outcome: features[0] > 0.5 ? 1 : 0)
    }
    var settings = ValueTrainer.Settings()
    settings.hidden = [16]
    settings.epochs = 15
    settings.batch = 64
    settings.rate = 0.01
    settings.validationShare = 0.2
    let (net, report) = ValueTrainer.train(samples, settings: settings)
    #expect(report.validationSamples > 300)
    #expect(report.validationLoss < 0.5 * report.baselineLoss)
    var high = samples[0].features
    high[0] = 0.95
    var low = high
    low[0] = 0.05
    #expect(net.evaluate(high) > 0.8)
    #expect(net.evaluate(low) < 0.2)
}

@Test func selfPlayCollectsLabeledSamples() {
    let samples = ValueSelfPlay.play(field: field, games: 3, seed: 5, players: 2, maxTurns: 12)
    #expect(!samples.isEmpty)
    #expect(Set(samples.map(\.game)) == [0, 1, 2])
    let wellFormed = samples.allSatisfy { $0.features.count == ValueNet.featureCount && (0...1).contains($0.outcome) }
    #expect(wellFormed)
    // Ve hře s vítězem má každá pozice výsledek 0 nebo 1 a obě strany nemůžou vyhrát.
    for game in 0..<3 {
        let outcomes = Set(samples.filter { $0.game == game }.map(\.outcome))
        #expect(!outcomes.isEmpty)
    }
    // Deterministické: stejné semínko, stejné vzorky.
    #expect(samples == ValueSelfPlay.play(field: field, games: 3, seed: 5, players: 2, maxTurns: 12))
}

@Test func standingUsesTheNetForItsSeat() {
    let game = EngineGame(decks: field, seed: 2)
    let net = fixedNet()
    let handmade = game.standing(1)
    game.valueNets[0] = net
    #expect(game.standing(0) == 100 * net.evaluate(game.valueFeatures(0)))
    #expect(game.standing(1) == handmade)
    // Zkušební kopie síť přebírá.
    #expect(EngineGame(copying: game).valueNets[0] == net)
}

@Test func arenaComparesTheSameGames() {
    let net = fixedNet()
    let report = ValueSelfPlay.arena(field: field, games: 4, seed: 9, players: 2, net: net, maxTurns: 12)
    #expect(report.games == 4)
    #expect(report.gained <= report.netWins && report.lost <= report.baselineWins)
    // Síť proti sobě samé: nic se nemění.
    let same = ValueSelfPlay.arena(field: field, games: 4, seed: 9, players: 2, net: net, baseline: net, maxTurns: 12)
    #expect(same.gained == 0 && same.lost == 0)
}

@Test func bundledNetPlansOnlyAtTablesOfThreeOrMore() throws {
    let net = try #require(ValueNet.bundled)
    #expect(net.isUsable)
    let table = EngineGame(decks: field + [field[0]], seed: 4, learnedValue: true)
    #expect(table.valueNets.count == 4)
    // Souboj 1 na 1 a hry bez `learnedValue` (testy) zůstávají u ručního odhadu.
    #expect(EngineGame(decks: [field[0], field[1]], seed: 4, learnedValue: true).valueNets.isEmpty)
    #expect(EngineGame(decks: field + [field[0]], seed: 4).valueNets.isEmpty)
    let p = net.evaluate(table.valueFeatures(0))
    #expect(p > 0.05 && p < 0.6)
}
