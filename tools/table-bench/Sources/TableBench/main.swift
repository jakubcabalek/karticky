import Foundation
import KartickyCore

// TableBench: projde scény z make_scenes.py, přečte každou stejně jako aplikace
// (`TablePhotoReader.read`) a porovná s pravdou: kolik karet našel, jestli sedí strana,
// tapnutí a jestli jde z textu přečíst jméno (offline, `cardNameCandidates` + `nameSimilarity`;
// hledání na Scryfallu se neměří). Výsledek po scénách, celkem a po štítcích (tapnuté, šikmo …).
//
//   swift run -c release TableBench ~/karticky-table-bench/scenes [--json report.json]
//       [--min-size 0.03] [--confidence 0.5] [--quadrature 30] [--art scan-index-v1.bin]
//
// S `--art` se karty určují i podle ilustrace jako v aplikaci; jméno k id ze Scryfallu se jednou stáhne
// a uloží do art-names.json ve složce se scénami. Karta se počítá jako určená textem nebo ilustrací.

struct Truth: Decodable {
    struct Card: Decodable {
        var name: String
        var printed: String?
        var lang: String?
        var seat: Int
        var tapped: Bool
        var vision: [Double]
        var land: Bool?
        var under: String?
    }

    var cards: [Card]
    var tags: [String]
    var cardShortSide: Double
}

struct Tally: Codable {
    var cards = 0
    var found = 0
    var seat = 0
    var tapped = 0
    var named = 0
    var extra = 0

    mutating func add(_ other: Tally) {
        cards += other.cards
        found += other.found
        seat += other.seat
        tapped += other.tapped
        named += other.named
        extra += other.extra
    }

    func line(_ title: String) -> String {
        func percent(_ value: Int, of total: Int) -> String {
            total == 0 ? "  –  " : String(format: "%3.0f %%", 100 * Double(value) / Double(total))
        }
        return title.padding(toLength: 16, withPad: " ", startingAt: 0)
            + " karet \(String(format: "%3d", cards))  nalezeno \(percent(found, of: cards))"
            + "  strana \(percent(seat, of: found))  tapnutí \(percent(tapped, of: found))"
            + "  jméno \(percent(named, of: cards))  navíc \(extra)"
    }
}

struct SceneReport: Codable {
    var scene: String
    var tags: [String]
    var tally: Tally
    var seconds: Double
    var missed: [String]
    var unread: [String]
    var wrongSeat: [String]
    var wrongTapped: [String]
    var boxes: [Box] = []
}
struct Box: Codable {
    var name: String?
    var truthTapped: Bool?
    var tapped: Bool
    var tuckedUnder: Int?
    var under: String?
    var named: Bool?
    var rect: [Double]
    var lines: [String]
    var flipped: [String]
    var art: String?
}
func box(_ c: TablePhotoReader.Card, _ r: PhotoRectangle) -> Box {
    Box(name: nil, truthTapped: nil, tapped: c.tapped, tuckedUnder: c.tuckedUnder, under: nil, named: nil, rect: [r.x, r.y, r.width, r.height], lines: c.lines, flipped: c.flipped, art: c.art?.id)
}

var arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
    return value
}
var settings = TablePhotoReader.Settings()
if let value = option("--min-size").flatMap(Float.init) { settings.minimumSize = value }
if let value = option("--confidence").flatMap(Float.init) { settings.minimumConfidence = value }
if let value = option("--quadrature").flatMap(Float.init) { settings.quadratureTolerance = value }
if let value = option("--refine") { settings.refineParts = value != "0" }
if let value = option("--tucked") { settings.tucked = value != "0" }
if let value = option("--tiles").flatMap(Int.init) {
    settings.tileColumns = value
    settings.tileRows = value == 0 ? 0 : max(1, value - 1)
}
let reportPath = option("--json")
let artIndex = option("--art").flatMap { path in
    (try? Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath), options: .mappedIfSafe)).flatMap(ArtIndex.init)
}
guard let folder = arguments.first else {
    print("Použití: TableBench <složka se scénami> [--json report.json] [--min-size 0.03] [--confidence 0.5] [--quadrature 30]")
    exit(2)
}

let directory = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
let scenes = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "jpg" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }

// Jméno karty k id ilustrace (Scryfall), uložené vedle scén.
let artNamesURL = directory.appendingPathComponent("art-names.json")
var artNames = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: artNamesURL))) ?? [:]
func artName(_ id: String) -> String? {
    if let name = artNames[id] { return name }
    guard let url = URL(string: "https://api.scryfall.com/cards/\(id)") else { return nil }
    var request = URLRequest(url: url)
    request.setValue("KartickyTableBench/1.0", forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let done = DispatchSemaphore(value: 0)
    var name: String?
    URLSession.shared.dataTask(with: request) { data, _, _ in
        name = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["name"] as? String
        done.signal()
    }.resume()
    done.wait()
    Thread.sleep(forTimeInterval: 0.1)
    if let name { artNames[id] = name }
    return name
}
var artNamed = 0
var total = Tally()
var byTag: [String: Tally] = [:]
var reports: [SceneReport] = []

for scene in scenes {
    let truthURL = scene.deletingPathExtension().appendingPathExtension("json")
    guard let truth = try? JSONDecoder().decode(Truth.self, from: Data(contentsOf: truthURL)),
          let data = try? Data(contentsOf: scene) else { continue }
    let start = Date()
    let result = TablePhotoReader.read(data, index: artIndex, settings: settings)
    let seconds = Date().timeIntervalSince(start)

    // Párování: každá pravdivá karta dostane nejbližší nalezený obdélník (střed blíž než
    // polovina kratší strany karty), každý obdélník nejvýš jednu kartu.
    let aspect = result.aspect
    var used = Set<Int>()
    var tally = Tally()
    var report = SceneReport(
        scene: scene.lastPathComponent, tags: truth.tags, tally: Tally(), seconds: seconds,
        missed: [], unread: [], wrongSeat: [], wrongTapped: []
    )
    let order = truth.cards.indices.sorted { (truth.cards[$0].under == nil ? 0 : 1) < (truth.cards[$1].under == nil ? 0 : 1) }
    for index in order {
        let card = truth.cards[index]
        tally.cards += 1
        let candidates = result.cards.enumerated().filter { !used.contains($0.offset) }.map { entry -> (Int, Double) in
            let rectangle = result.rectangles[entry.element.index]
            let dx = (rectangle.x + rectangle.width / 2 - card.vision[0]) * aspect
            let dy = rectangle.y + rectangle.height / 2 - card.vision[1]
            return (entry.offset, (dx * dx + dy * dy).squareRoot())
        }
        let limit = truth.cardShortSide * aspect * 0.5
        guard let best = candidates.min(by: { $0.1 < $1.1 }), best.1 < limit else {
            report.missed.append(card.name)
            continue
        }
        used.insert(best.0)
        let found = result.cards[best.0]
        tally.found += 1
        if found.seat == card.seat { tally.seat += 1 } else { report.wrongSeat.append(card.name) }
        if found.tapped == card.tapped { tally.tapped += 1 } else { report.wrongTapped.append(card.name) }
        let names = cardNameCandidates(found.lines) + cardNameCandidates(found.flipped)
        let wanted = [card.name, card.printed ?? card.name]
        let textSimilarity = names.flatMap { name in wanted.map { nameSimilarity(name, $0) } }.max() ?? 0
        // Ilustrace: celé jméno (u dvoustranných „A // B“ stačí přední strana).
        let byArt = found.art.flatMap { artName($0.id) }.map { name in
            name == card.name || name.hasPrefix(card.name + " // ")
        } ?? false
        if byArt, textSimilarity < 0.75 { artNamed += 1 }
        let similarity = byArt ? 1 : textSimilarity
        var b = box(found, result.rectangles[found.index])
        b.name = card.name; b.truthTapped = card.tapped; b.under = card.under; b.named = similarity >= 0.75
        report.boxes.append(b)
        if similarity >= 0.75 {
            tally.named += 1
        } else {
            report.unread.append("\(card.name) ← \(names.first ?? "∅")")
        }
    }
    tally.extra = result.cards.count - used.count
    report.tally = tally
    for (o, c) in result.cards.enumerated() where !used.contains(o) { report.boxes.append(box(c, result.rectangles[c.index])) }
    reports.append(report)
    total.add(tally)
    for tag in truth.tags { byTag[tag, default: Tally()].add(tally) }
    print(tally.line(scene.deletingPathExtension().lastPathComponent) + String(format: "  %.1f s", seconds))
    if !report.missed.isEmpty { print("    chybí: \(report.missed.joined(separator: ", "))") }
    if !report.unread.isEmpty { print("    nepřečteno: \(report.unread.joined(separator: "; "))") }
    if !report.wrongSeat.isEmpty { print("    špatná strana: \(report.wrongSeat.joined(separator: ", "))") }
    if !report.wrongTapped.isEmpty { print("    špatné tapnutí: \(report.wrongTapped.joined(separator: ", "))") }
}

print("")
print(total.line("CELKEM"))
if artIndex != nil {
    print("z toho jen podle ilustrace: \(artNamed)")
    try? JSONEncoder().encode(artNames).write(to: artNamesURL)
}
for tag in byTag.keys.sorted() { print(byTag[tag]!.line(tag)) }
let seconds = reports.map(\.seconds)
if !seconds.isEmpty {
    print(String(format: "čas na fotku: průměr %.1f s, nejvíc %.1f s", seconds.reduce(0, +) / Double(seconds.count), seconds.max()!))
}
if let reportPath {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(reports).write(to: URL(fileURLWithPath: (reportPath as NSString).expandingTildeInPath))
}
