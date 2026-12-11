import Foundation
import KartickyCore

// Jeden požadavek JSON na řádek na stdin, jedna odpověď JSON na řádek na stdout.
// {"id":1,"cmd":"decks"}
// {"id":2,"cmd":"addCards","cards":[<karta ze Scryfallu>…]}
// {"id":3,"cmd":"prepare","deck":{"kind":"precon","id":"TheHostsOfMordor_LTC"}}
// {"id":4,"cmd":"run","decks":[ref, ref],"seed":42,"seat":0,"choices":["cast:Sol Ring"],"auto":0}

struct DeckRef: Codable {
    var kind: String
    var id: String?
    var name: String?
    var text: String?
}

struct Request: Codable {
    var id: Int?
    var cmd: String
    var deck: DeckRef?
    var decks: [DeckRef]?
    var cards: [JSONValue]?
    var seed: Double?
    var seat: Int?
    var choices: [String]?
    var auto: Int?
    var maxTurns: Int?
    /// Autoplay: nezastavovat se na nepodporovaných kartách.
    var pauseOnIssues: Bool?
    /// Bez stolu u kroků historie (menší odpověď pro autoplay).
    var light: Bool?
    var text: String?
    var site: String?
    var linkId: String?
    var json: JSONValue?
}

struct DeckSummary: Codable {
    var id: String
    var name: String
    var format: String
    var commanders: [String]
    var set: String
    var released: String
    var cardCount: Int
}

struct Prepared: Codable {
    var name: String
    var format: String
    var commanders: [String]
    var cardCount: Int
    var missing: [String]
    var cards: [PilotCardInfo]
}

struct LinkInfo: Codable {
    var site: String
    var label: String
    var id: String
    var apiURL: String?
    var pageURL: String?
}

struct LinkedText: Codable {
    var name: String
    var format: String?
    var text: String
    var cardCount: Int
}

/// Jeden řádek náhledu importu.
struct PreviewLine: Codable {
    /// Původní řádek decklistu (číslo řádku od 0).
    var row: Int
    var raw: String
    /// commander / main / sideboard / maybeboard / tokens / other
    var section: String
    var quantity: Int
    var name: String
    /// Karta se našla (přibalená data nebo Scryfall).
    var known: Bool
    var typeLine: String?
    var manaCost: String?
    var canBeCommander: Bool
    /// full / partial / none, u neznámé karty nil
    var support: String?
    var unread: [String]
}

struct Preview: Codable {
    var lines: [PreviewLine]
    /// Řádky, které parser nepřečetl (ani jako kartu, ani jako nadpis sekce).
    var unreadable: [PreviewLine]
    var counts: [String: Int]
    var commanders: [String]
    var commanderCandidates: [String]
    /// commander / duel (60 karet) / nil = nejde spolehlivě určit
    var format: String?
    var formatNote: String
}

enum Importer {
    // Stejné nadpisy sekcí jako `parseDecklist` (deckText.ts).
    static let section = try! NSRegularExpression(
        pattern: #"^(?:\/\/\s*)?(commander|commanders|companion|deck|main|mainboard|main deck|sideboard|side|maybeboard|maybe|considering|tokens?)\b[^a-z0-9]*(?:\([0-9]+\))?\s*:?\s*$"#,
        options: [.caseInsensitive]
    )

    static func header(_ line: String) -> String? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = section.firstMatch(in: line, range: range), let name = Range(match.range(at: 1), in: line) else { return nil }
        let value = line[name].lowercased()
        if value.hasPrefix("commander") || value == "companion" { return "commander" }
        if value.hasPrefix("side") { return "sideboard" }
        if value.hasPrefix("maybe") || value == "considering" { return "maybeboard" }
        if value.hasPrefix("token") { return "tokens" }
        return "main"
    }

    /// Náhled: každý řádek zvlášť přes `parseDecklist`, sekce podle nadpisů a značek Archidektu.
    static func preview(_ text: String, extra: [String: CardPrinting]) -> Preview {
        var lines: [PreviewLine] = []
        var unreadable: [PreviewLine] = []
        var current = "main"
        let rows = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        var printings: [String: CardPrinting] = [:]
        for (row, raw) in rows.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let section = header(line) {
                current = section
                continue
            }
            if line.hasPrefix("//") { continue }
            var parsed = parseDecklist(line, commander: true)
            var section = current
            if parsed.lines.isEmpty && parsed.unreadable.isEmpty {
                // „[Maybeboard]“ apod.: parser řádek vynechá; přečíst bez značky a nechat mimo balíček.
                let stripped = line.replacingOccurrences(of: #"\s*\[[^\]]*\]\s*$"#, with: "", options: .regularExpression)
                parsed = parseDecklist(stripped, commander: true)
                section = "maybeboard"
            }
            guard let first = parsed.lines.first else {
                unreadable.append(PreviewLine(
                    row: row, raw: raw, section: current, quantity: 0, name: "", known: false, typeLine: nil, manaCost: nil,
                    canBeCommander: false, support: nil, unread: []
                ))
                continue
            }
            if first.board == .commander { section = "commander" }
            if first.board == .sideboard { section = "sideboard" }
            let card = PilotTrainer.knownCard(first.name, extra: extra)
            if let card { printings[card.name] = card }
            lines.append(PreviewLine(
                row: row, raw: raw, section: section, quantity: first.quantity, name: card?.name ?? first.name, known: card != nil,
                typeLine: card?.typeLine, manaCost: card?.manaCost, canBeCommander: card.map(CollectionBuild.isCommander) ?? false,
                support: nil, unread: []
            ))
        }
        // Jak engine kartám rozumí (stejné čtení textu jako ve hře).
        let deck = Deck(
            id: "preview", name: "preview", format: "commander",
            main: printings.values.map { CardEntry(key: entryKey($0.id, .nonfoil), card: $0, quantity: 1, finish: .nonfoil, addedAt: nil) },
            createdAt: "", updatedAt: ""
        )
        let support = Dictionary(PilotTrainer.cardInfo(deck).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for index in lines.indices {
            guard let info = support[lines[index].name] else { continue }
            lines[index].support = info.support
            lines[index].unread = info.unread
        }
        var counts: [String: Int] = [:]
        for line in lines { counts[line.section, default: 0] += line.quantity }
        let commanders = lines.filter { $0.section == "commander" }.map(\.name)
        let main = counts["main", default: 0]
        let candidates = lines.filter { $0.section == "main" && $0.canBeCommander && $0.quantity == 1 }.map(\.name)
        let format: String?
        let note: String
        if !commanders.isEmpty {
            format = "commander"
            note = "Velitel je v decklistu označený."
        } else if main >= 98 && main <= 101 {
            format = nil
            note = "Balíček má \(main) karet, vypadá na Commander, ale velitel není označený. Vyber ho."
        } else if main >= 60 {
            format = "duel"
            note = "Balíček na \(main) karet bez velitele: souboj dvou hráčů (20 životů)."
        } else {
            format = nil
            note = "Balíček má jen \(main) karet v hlavní části; vyber formát."
        }
        return Preview(
            lines: lines, unreadable: unreadable, counts: counts, commanders: commanders, commanderCandidates: candidates,
            format: format, formatNote: note
        )
    }

    /// Karty z odpovědi API, které jsou mimo balíček a nejsou sideboard (Archidekt: kategorie mimo balíček, Moxfield: maybeboard).
    static func maybeboard(site: DeckSite, json: JSONValue) -> [String] {
        switch site {
        case .archidekt:
            var excluded = Set<String>()
            for category in json["categories"]?.arrayValue ?? [] {
                guard let name = category["name"]?.stringValue, category["includedInDeck"] == .bool(false),
                      !name.lowercased().contains("side") else { continue }
                excluded.insert(name)
            }
            return (json["cards"]?.arrayValue ?? []).compactMap { entry in
                guard let first = entry["categories"]?.arrayValue?.first?.stringValue, excluded.contains(first),
                      let name = entry["card"]?["oracleCard"]?["name"]?.stringValue else { return nil }
                return "\(Int(entry["quantity"]?.numberValue ?? 1)) \(name)"
            }
        case .moxfield:
            guard let cards = json["boards"]?["maybeboard"]?["cards"]?.objectValue else { return [] }
            return cards.values.compactMap { entry in
                guard let name = entry["card"]?["name"]?.stringValue else { return nil }
                return "\(Int(entry["quantity"]?.numberValue ?? 1)) \(name)"
            }.sorted()
        }
    }
}

struct Failure: Error {
    var message: String
}

final class Server {
    var extra: [String: CardPrinting] = [:]
    var cache: [String: (deck: Deck, missing: [String])] = [:]
    let encoder = JSONEncoder()

    func resolve(_ ref: DeckRef) throws -> (deck: Deck, missing: [String]) {
        let key = ref.kind + ":" + (ref.id ?? "") + ":" + (ref.name ?? "") + ":" + String((ref.text ?? "").hashValue) + ":\(extra.count)"
        if let known = cache[key] { return known }
        let resolved: (deck: Deck, missing: [String])
        switch ref.kind {
        case "precon":
            guard let id = ref.id, let precon = (OpponentDecks.all + OpponentDecks.duel).first(where: { $0.id == id }) else {
                throw Failure(message: "Neznámý balíček \(ref.id ?? "")")
            }
            resolved = (precon.deck, [])
        case "text":
            resolved = PilotTrainer.deck(name: ref.name ?? "Balíček", text: ref.text ?? "", extra: extra)
        default:
            throw Failure(message: "Neznámý druh balíčku \(ref.kind)")
        }
        cache[key] = resolved
        return resolved
    }

    func handle(_ request: Request) throws -> Data {
        switch request.cmd {
        case "decks":
            let decks = (OpponentDecks.all + OpponentDecks.duel).map { precon in
                DeckSummary(
                    id: precon.id, name: precon.name, format: precon.deck.format, commanders: precon.commanderNames,
                    set: precon.set, released: precon.released,
                    cardCount: (precon.deck.commander + precon.deck.main).reduce(0) { $0 + $1.quantity }
                )
            }
            return try encoder.encode(decks)
        case "addCards":
            for raw in request.cards ?? [] {
                let card = parseCard(raw)
                if !card.name.isEmpty { extra[card.name] = card }
            }
            cache = [:]
            return try encoder.encode(["known": extra.count])
        case "prepare":
            guard let ref = request.deck else { throw Failure(message: "Chybí deck") }
            let (deck, missing) = try resolve(ref)
            return try encoder.encode(Prepared(
                name: deck.name, format: deck.format, commanders: deck.commander.map(\.card.name),
                cardCount: (deck.commander + deck.main).reduce(0) { $0 + $1.quantity }, missing: missing,
                cards: PilotTrainer.cardInfo(deck)
            ))
        case "run":
            guard let refs = request.decks, refs.count == 2 else { throw Failure(message: "Partie potřebuje dva balíčky") }
            let decks = try refs.map { try resolve($0).deck }
            var result = PilotTrainer.run(
                decks: decks, seed: UInt64(max(0, request.seed ?? 1)), seat: request.seat ?? 0,
                choices: request.choices ?? [], auto: request.auto ?? 0, maxTurns: request.maxTurns ?? 25,
                pauseOnIssues: request.pauseOnIssues ?? true
            )
            if request.light == true {
                result.history = result.history.map { step in
                    var light = step
                    light.view = nil
                    return light
                }
                result.steps = result.steps.map { step in
                    var light = step
                    light.view = nil
                    return light
                }
            }
            return try encoder.encode(result)
        case "link":
            // Odkaz na veřejný balíček (Archidekt / Moxfield) podle `DeckLink` z KartickyCore.
            guard let link = DeckLink.find(in: request.text ?? "") else { return try encoder.encode(LinkInfo?.none) }
            return try encoder.encode(LinkInfo(
                site: link.site.rawValue, label: link.site.label, id: link.id,
                apiURL: link.apiURL?.absoluteString, pageURL: link.pageURL?.absoluteString
            ))
        case "linkText":
            // Odpověď API → text decklistu (sekce Commander / Deck / Sideboard, k tomu Maybeboard mimo balíček).
            guard let siteName = request.site, let site = DeckSite(rawValue: siteName), let id = request.linkId, let json = request.json,
                  let deck = DeckLink(site: site, id: id).read(json)
            else { throw Failure(message: "Odpověď nejde přečíst jako balíček") }
            var text = deck.text
            let maybe = Importer.maybeboard(site: site, json: json)
            if !maybe.isEmpty { text += "\n\nMaybeboard\n" + maybe.joined(separator: "\n") }
            return try encoder.encode(LinkedText(name: deck.name, format: deck.format?.rawValue, text: text, cardCount: deck.cardCount))
        case "preview":
            return try encoder.encode(Importer.preview(request.text ?? "", extra: extra))
        default:
            throw Failure(message: "Neznámý příkaz \(request.cmd)")
        }
    }

    func reply(_ id: Int?, ok: Bool, body: Data) {
        var line = Data("{\"id\":\(id.map(String.init) ?? "null"),\"ok\":\(ok),\"result\":".utf8)
        line.append(body)
        line.append(Data("}\n".utf8))
        FileHandle.standardOutput.write(line)
    }

    func loop() {
        let decoder = JSONDecoder()
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty else { continue }
            var id: Int?
            do {
                let request = try decoder.decode(Request.self, from: Data(line.utf8))
                id = request.id
                reply(id, ok: true, body: try handle(request))
            } catch let failure as Failure {
                reply(id, ok: false, body: (try? encoder.encode(failure.message)) ?? Data("\"chyba\"".utf8))
            } catch {
                reply(id, ok: false, body: (try? encoder.encode("\(error)")) ?? Data("\"chyba\"".utf8))
            }
        }
    }
}

Server().loop()
