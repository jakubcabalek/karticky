import CoreImage
import Foundation
import KartickyCore

// ScanBench: pustí snímky každé karty skenerem jako živá kamera a změří, za jak dlouho je karta
// přečtená a jestli je to správná karta a správný tisk (edice, číslo, jazyk). Místo Scryfallu
// hledá v cards.json, takže výsledek nezávisí na síti.
//
//   swift run -c release ScanBench ~/karticky-scan-bench [--index scan-index-v1.bin] [--verbose] [--lines]

/// Všechny tisky zkoušených karet (syrová data ze Scryfallu).
struct Cards: Sendable {
    let all: [CardPrinting]
    let byId: [String: CardPrinting]

    init(_ file: URL) throws {
        let raw = try JSONDecoder().decode([JSONValue].self, from: Data(contentsOf: file))
        all = raw.map(parseScanCard)
        byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func bySetNumber(_ set: String, _ number: String, _ lang: String?) -> CardPrinting? {
        all.first { $0.set == set && $0.collectorNumber == number && $0.lang == (lang ?? "en") }
    }

    func byName(_ name: String, _ exact: Bool, _ lang: String?) -> [CardPrinting] {
        let wanted = foldScanText(name)
        guard !wanted.isEmpty else { return [] }
        return all.filter { card in
            guard lang == nil || card.lang == lang else { return false }
            let names = [card.name, card.printedName ?? card.name].flatMap { [$0] + $0.components(separatedBy: " // ") }.map(foldScanText)
            return names.contains { exact ? $0 == wanted : wanted.split(separator: " ").allSatisfy($0.contains) }
        }
    }

    func printings(_ card: CardPrinting) -> [CardPrinting] { all.filter { $0.oracleId == card.oracleId } }
}

struct Truth: Decodable {
    var id: String
    var frames: [String]
    var tags: [String]
}

struct Tally {
    var cards = 0, read = 0, card = 0, printing = 0, sure = 0, sureWrong = 0
    var seconds = 0.0
    mutating func add(_ other: Tally) {
        cards += other.cards; read += other.read; card += other.card; printing += other.printing
        sure += other.sure; sureWrong += other.sureWrong; seconds += other.seconds
    }

    func line(_ title: String) -> String {
        let percent = { (value: Int) in String(format: "%3.0f %%", 100 * Double(value) / Double(max(1, cards))) }
        return title.padding(toLength: 14, withPad: " ", startingAt: 0) + String(format: "%4d karet", cards)
            + "  přečteno \(percent(read))  správná karta \(percent(card))  správný tisk \(percent(printing))"
            + "  jistá a špatný tisk \(percent(sureWrong))  čas \(String(format: "%.2f s", seconds / Double(max(1, read))))"
    }
}

var arguments = Array(CommandLine.arguments.dropFirst())
let verbose = arguments.contains("--verbose")
/// U chyb i přečtené řádky každého snímku.
let showLines = arguments.contains("--lines")
arguments.removeAll { $0 == "--verbose" || $0 == "--lines" }
var indexFile: String?
if let at = arguments.firstIndex(of: "--index"), at + 1 < arguments.count {
    indexFile = arguments[at + 1]
    arguments.removeSubrange(at...(at + 1))
}
guard let folder = arguments.first else {
    print("Použití: ScanBench <složka z make_frames.py> [--index scan-index-v1.bin] [--verbose] [--lines]")
    exit(2)
}
let directory = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
let cards = try Cards(directory.appending(path: "cards.json"))
let truths = try JSONDecoder().decode([Truth].self, from: Data(contentsOf: directory.appending(path: "truth.json")))
var pipeline = Pipeline(index: indexFile.flatMap { try? Data(contentsOf: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) })
let warm = CIContext()

var total = Tally()
var byTag: [String: Tally] = [:]
var frameTimes: [Double] = []
var located = 0

for truth in truths {
    guard let wanted = cards.byId[truth.id] else { continue }
    var tally = Tally(cards: 1)
    pipeline.start()
    var clock = 0.0
    for file in truth.frames {
        // Rozbalení JPEGu se do času nepočítá: z kamery jde snímek hotový.
        guard let packed = CIImage(contentsOf: directory.appending(path: file)),
              let bitmap = warm.createCGImage(packed, from: packed.extent) else { continue }
        let image = CIImage(cgImage: bitmap)
        let start = Date()
        let done = pipeline.see(image, now: clock)
        let spent = Date().timeIntervalSince(start)
        frameTimes.append(spent)
        located += pipeline.foundCard ? 1 : 0
        // Do příštího snímku uplyne čtení, nejmíň odstup snímků.
        clock += done ? spent : max(Pipeline.interval, spent)
        guard done else { continue }
        tally.read = 1
        tally.seconds = clock
        let result = await pipeline.identify(cards)
        let right = result.printing?.id == wanted.id
        tally.card = result.printing != nil && result.printing?.oracleId == wanted.oracleId ? 1 : 0
        tally.printing = right ? 1 : 0
        // „Edice odhadem“ aplikace u karty ukazuje, takže jistá není.
        let sure = result.status == .found && !Pipeline.isGuess(result)
        tally.sure = sure ? 1 : 0
        tally.sureWrong = sure && !right ? 1 : 0
        if verbose, !right {
            let got = result.printing.map { "\($0.name) \($0.set)/\($0.collectorNumber) \($0.lang)" } ?? "nic"
            print("✗ \(wanted.name) \(wanted.set)/\(wanted.collectorNumber) \(wanted.lang) → \(got) [\(result.method) \(result.status)] \(truth.tags)")
            if showLines { pipeline.trace.forEach { print("    \($0)") } }
        }
        break
    }
    if verbose, tally.read == 0 {
        print("– nepřečteno: \(wanted.name) \(wanted.set) \(wanted.lang) \(truth.tags)")
        if showLines { pipeline.trace.forEach { print("    \($0)") } }
    }
    total.add(tally)
    for tag in truth.tags { byTag[tag, default: Tally()].add(tally) }
}

let sorted = frameTimes.sorted()
print("Skener: \(Pipeline.title)")
print(total.line("celkem"))
for (tag, tally) in byTag.sorted(by: { $0.key < $1.key }) { print(tally.line(tag)) }
print(String(format: "snímek: medián %.0f ms, 90. percentil %.0f ms, karta nalezena v %d z %d snímků",
             1000 * sorted[sorted.count / 2], 1000 * sorted[sorted.count * 9 / 10], located, sorted.count))
