import Foundation
import KartickyCore

// pilot-learn: neuronka pro pilota ze hry sama se sebou. Podrobně v README.md.
//
//   pilot-learn loop     --out ~/karticky-pilot-learn --generations 4 --games 2000
//   pilot-learn selfplay --out data.kval --games 2000 [--net net.json] [--seed 1] [--players 4]
//   pilot-learn train    --data a.kval,b.kval --out net.json [--epochs 20] [--hidden 64,32] [--start net.json]
//   pilot-learn arena    --net net.json [--baseline jiná.json] [--games 400] [--seed 7]

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func say(_ text: String) {
    print(text)
    fflush(stdout)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    fail("Použití: pilot-learn loop|selfplay|train|arena … (viz tools/pilot-learn/README.md)")
}
arguments.removeFirst()
var options: [String: String] = [:]
var index = 0
while index < arguments.count {
    let key = arguments[index]
    guard key.hasPrefix("--"), index + 1 < arguments.count else { fail("Argument \(key) potřebuje hodnotu (--klíč hodnota).") }
    options[String(key.dropFirst(2))] = arguments[index + 1]
    index += 2
}

func option(_ name: String) -> String? { options[name] }
func number(_ name: String, _ fallback: Int) -> Int { option(name).flatMap(Int.init) ?? fallback }
func path(_ value: String) -> URL { URL(fileURLWithPath: (value as NSString).expandingTildeInPath) }

func percent(_ value: Double) -> String { String(format: "%.1f %%", 100 * value) }

/// Soupeři: všechny přibalené Commander precony (nebo jen vybrané podle id přes --decks).
func field() -> [EngineDeck] {
    var precons = OpponentDecks.all
    if let ids = option("decks") {
        let wanted = Set(ids.split(separator: ",").map(String.init))
        precons = precons.filter { wanted.contains($0.id) }
    }
    if precons.isEmpty { fail("Žádné balíčky.") }
    return precons.map { EngineDeck($0.deck) }
}

func loadNet(_ value: String) -> ValueNet {
    guard let data = try? Data(contentsOf: path(value)), let net = try? ValueNet.decoded(data) else { fail("Nejde načíst síť \(value)") }
    guard net.isUsable else { fail("Síť \(value) je pro jiný popis pozice (verze \(net.featureVersion)).") }
    return net
}

func save(_ data: Data, _ url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    do { try data.write(to: url) } catch { fail("Nejde zapsat \(url.path): \(error)") }
}

func loadSamples(_ urls: [URL]) -> [ValueSample] {
    var all: [ValueSample] = []
    for url in urls {
        guard let data = try? Data(contentsOf: url) else { fail("Nejde načíst \(url.path)") }
        do { all += try ValueDataset.decode(data) } catch { fail("\(url.path): \(error)") }
    }
    return all
}

func settings() -> ValueTrainer.Settings {
    var settings = ValueTrainer.Settings()
    settings.epochs = number("epochs", settings.epochs)
    settings.batch = number("batch", settings.batch)
    settings.patience = number("patience", settings.patience)
    if let rate = option("rate").flatMap(Double.init) { settings.rate = rate }
    if let hidden = option("hidden") { settings.hidden = hidden.split(separator: ",").compactMap { Int($0) } }
    return settings
}

func selfPlay(net: ValueNet?, games: Int, seed: UInt64, players: Int, offset: Int) -> [ValueSample] {
    let started = Date()
    let decks = field()
    let samples = ValueSelfPlay.play(field: decks, games: games, seed: seed, players: players, net: net, gameOffset: offset)
    say("  \(games) her (\(players) hráči, \(decks.count) balíčků, \(net == nil ? "ruční odhad" : "se sítí")): \(samples.count) pozic za \(Int(Date().timeIntervalSince(started))) s")
    return samples
}

func train(_ samples: [ValueSample], start: ValueNet?, note: String) -> ValueNet {
    let started = Date()
    let (net, report) = ValueTrainer.train(samples, settings: settings(), start: start, note: note) { epoch, train, validation in
        say(String(format: "  epocha %2d: ztráta %.4f, ověření %.4f", epoch, train, validation))
    }
    say(String(
        format: "  trénink %d pozic, ověření %d: ztráta %.4f (jen průměr %.4f), Brier %.4f, %d s",
        report.trainSamples, report.validationSamples, report.validationLoss, report.baselineLoss, report.validationBrier,
        Int(Date().timeIntervalSince(started))
    ))
    return net
}

func arena(_ net: ValueNet, baseline: ValueNet?, games: Int, seed: UInt64, players: Int) -> ValueArenaReport {
    let started = Date()
    let report = ValueSelfPlay.arena(field: field(), games: games, seed: seed, players: players, net: net, baseline: baseline)
    say(
        "  arena \(report.games) her: se sítí \(percent(report.netWinRate)), \(baseline == nil ? "bez sítě" : "předchozí síť") \(percent(report.baselineWinRate)); "
            + "otočeno +\(report.gained) / −\(report.lost)\(report.isClear ? " (jasný rozdíl)" : " (v rámci šumu)"), \(Int(Date().timeIntervalSince(started))) s"
    )
    return report
}

let players = number("players", 4)
let games = number("games", 2000)
let seed = UInt64(number("seed", 1))

switch command {
case "selfplay":
    guard let out = option("out") else { fail("Chybí --out") }
    let samples = selfPlay(net: option("net").map(loadNet), games: games, seed: seed, players: players, offset: number("offset", 0))
    save(ValueDataset.encode(samples), path(out))

case "train":
    guard let data = option("data"), let out = option("out") else { fail("Chybí --data nebo --out") }
    let samples = loadSamples(data.split(separator: ",").map { path(String($0)) })
    let net = train(samples, start: option("start").map(loadNet), note: "ručně: \(data)")
    save(try! net.encoded(), path(out))

case "arena":
    guard let net = option("net").map(loadNet) else { fail("Chybí --net") }
    _ = arena(net, baseline: option("baseline").map(loadNet), games: number("games", 400), seed: UInt64(number("seed", 7)), players: players)

case "loop":
    // Generace 0 hraje s ručním odhadem; každá další se sítí z předchozí. Učí se z posledních dvou generací her.
    let directory = path(option("out") ?? "~/karticky-pilot-learn")
    let generations = number("generations", 4)
    let arenaGames = number("arena", 2000)
    var net: ValueNet?
    var best: (net: ValueNet, gain: Int)?
    var history: [[ValueSample]] = []
    for generation in 0..<generations {
        say("Generace \(generation + 1)/\(generations)")
        let samples = selfPlay(
            net: net, games: games, seed: seed &+ UInt64(generation) &* 1_000_003, players: players, offset: generation * games
        )
        save(ValueDataset.encode(samples), directory.appendingPathComponent("gen-\(generation + 1).kval"))
        history.append(samples)
        let previous = net
        let trained = train(
            history.suffix(2).flatMap(\.self), start: previous,
            note: "generace \(generation + 1), \(history.suffix(2).count * games) her sama se sebou, \(players) hráči"
        )
        save(try! trained.encoded(), directory.appendingPathComponent("gen-\(generation + 1).json"))
        let report = arena(trained, baseline: nil, games: arenaGames, seed: 7 &+ UInt64(generation), players: players)
        if let previous { _ = arena(trained, baseline: previous, games: arenaGames, seed: 7 &+ UInt64(generation), players: players) }
        let gain = report.gained - report.lost
        if report.isClear, gain > 0, gain > (best?.gain ?? 0) {
            best = (trained, gain)
            save(try! trained.encoded(), directory.appendingPathComponent("best.json"))
            say("  → nejlepší zatím: best.json")
        }
        net = trained
    }
    if best == nil { say("Žádná generace zatím jasně nepřekonala ruční odhad (best.json nevznikl).") }

default:
    fail("Neznámý příkaz \(command)")
}
