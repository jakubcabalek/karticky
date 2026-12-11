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
            let result = PilotTrainer.run(
                decks: decks, seed: UInt64(max(0, request.seed ?? 1)), seat: request.seat ?? 0,
                choices: request.choices ?? [], auto: request.auto ?? 0, maxTurns: request.maxTurns ?? 25
            )
            return try encoder.encode(result)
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
