import Foundation
import KartickyCore

// forge-bench decks                         – id a názvy přibalených balíčků na 60 karet (DuelDecks.json)
// forge-bench export --out DIR [--decks a,b] – balíčky jako .dck pro Forge (jen seznam karet, náš)
// forge-bench run --decks a,b,… --games N [--seed S] – každý pár balíčků N her naším enginem, JSON na stdout

func value(_ flag: String) -> String? {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

/// Id balíčku s předponou „precon:“ (na příkazové řádce jde psát bez ní).
func deckID(_ id: String) -> String { id.contains(":") ? id : "precon:" + id }

func selectedDecks() -> [OpponentDeck] {
    let all = OpponentDecks.duel
    guard let list = value("--decks") else { return all }
    let ids = list.split(separator: ",").map { deckID(String($0)) }
    return ids.map { id in
        guard let deck = all.first(where: { $0.deck.id == id }) else {
            FileHandle.standardError.write("Neznámý balíček \(id)\n".data(using: .utf8)!)
            exit(2)
        }
        return deck
    }
}

/// Jméno karty, jak ho čte Forge: dvoustranné karty přední stranou.
func forgeName(_ card: CardPrinting) -> String {
    card.name.components(separatedBy: " // ")[0]
}

/// Id bez předpony „precon:“ (název souboru .dck).
func fileId(_ id: String) -> String { id.replacingOccurrences(of: "precon:", with: "") }


let command = CommandLine.arguments.dropFirst().first ?? "decks"
switch command {
case "decks":
    for deck in OpponentDecks.duel {
        let engine = EngineDeck(deck.deck)
        print("\(deck.deck.id)\t\(deck.deck.format)\t\(deck.name)\tnečte celé: \(engine.unsupported.count)")
    }
case "export":
    guard let out = value("--out") else { print("--out DIR"); exit(2) }
    try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    for deck in selectedDecks() {
        let file = fileId(deck.deck.id)
        var text = "[metadata]\nName=\(file)\n[Main]\n"
        for entry in deck.deck.main { text += "\(entry.quantity) \(forgeName(entry.card))\n" }
        if !deck.deck.sideboard.isEmpty {
            text += "[Sideboard]\n"
            for entry in deck.deck.sideboard { text += "\(entry.quantity) \(forgeName(entry.card))\n" }
        }
        try text.write(toFile: "\(out)/\(file).dck", atomically: true, encoding: .utf8)
    }
case "run":
    let decks = selectedDecks()
    let games = Int(value("--games") ?? "100") ?? 100
    let seed = UInt64(value("--seed") ?? "20261220") ?? 20_261_220
    var pairs: [[String: Any]] = []
    var unread: [String: [String]] = [:]
    for deck in decks {
        unread[fileId(deck.deck.id)] = EngineDeck(deck.deck).unsupported.map { "\($0.name) (\($0.support))" }
    }
    for i in decks.indices {
        for j in decks.indices where j > i {
            // Každý balíček jednou jako hrdina (sedadlo 0), aby byly tahy výher u obou; začíná se náhodně.
            let a = EngineDeck(decks[i].deck), b = EngineDeck(decks[j].deck)
            let half = games / 2
            let pairSeed = seed &+ UInt64(i * 100 + j)
            let sa = simulatePod(hero: a, field: [b], games: games - half, seed: pairSeed, opponents: 1)
            let sb = simulatePod(hero: b, field: [a], games: half, seed: pairSeed &+ 0x5EED, opponents: 1)
            let summary = sa
            func perTurn(_ value: Int, _ turns: Int) -> Double { turns > 0 ? Double(value) / Double(turns) : 0 }
            pairs.append([
                "a": fileId(decks[i].deck.id), "b": fileId(decks[j].deck.id), "games": sa.games + sb.games,
                "winsA": sa.wins + (sb.games - sb.wins - sb.draws), "winsB": sb.wins + (sa.games - sa.wins - sa.draws),
                "draws": sa.draws + sb.draws, "winTurnsA": sa.winTurns, "winTurnsB": sb.winTurns,
                "lossReasonsA": sa.losses, "lossReasonsB": sb.losses,
                "manaPerTurnA": perTurn(sa.heroMana + sb.otherMana, sa.heroTurns + sb.otherTurns),
                "manaPerTurnB": perTurn(sb.heroMana + sa.otherMana, sb.heroTurns + sa.otherTurns),
                "spellsPerTurnA": perTurn(sa.heroSpells + sb.otherSpells, sa.heroTurns + sb.otherTurns),
                "spellsPerTurnB": perTurn(sb.heroSpells + sa.otherSpells, sb.heroTurns + sa.otherTurns),
            ])
            FileHandle.standardError.write("\(decks[i].deck.id) vs \(decks[j].deck.id): \(summary.wins)/\(summary.games)\n".data(using: .utf8)!)
        }
    }
    let data = try JSONSerialization.data(withJSONObject: ["engine": "karticky", "games": games, "seed": seed, "pairs": pairs, "unread": unread], options: [.prettyPrinted, .sortedKeys])
    FileHandle.standardOutput.write(data)
case "probe":
    // forge-bench probe --decks HRDINA,SOUPEŘ [--loss decked] – záznam první hry, kterou hrdina prohrál (daným způsobem)
    let decks = selectedDecks()
    let hero = decks[0].deck, rival = decks[1]
    let opponents = [(id: rival.deck.id, name: rival.name, own: true, deck: rival.deck)]
    let sim = simulateDuels(hero, own: [rival.deck], gamesEach: 40, seed: 7)
    guard let matchup = sim.matchups.first(where: { $0.id == rival.deck.id }) else { exit(1) }
    let wanted = value("--loss")
    guard let game = matchup.played.first(where: { !$0.won && (wanted == nil || $0.loss?.rawValue == wanted) }),
          let replay = replayDuelGame(hero, matchup: matchup, own: [rival.deck], game: game) else {
        print("Žádná taková hra"); exit(0)
    }
    _ = opponents
    for turn in replay.turns {
        print("— \(replay.players[turn.seat]) tah \(turn.number), životy \(turn.lives), ruka \(turn.hands[turn.seat].count), stůl \(turn.boards[turn.seat])")
        for event in turn.events { print("   [\(event.seat.map(String.init) ?? "-")] \(event.text)") }
    }
default:
    print("decks | export --out DIR | run --decks a,b --games N")
}
