import Foundation

// Trénink pilota (AI hráče enginu) nad skutečnou partií. Jediné napojení na engine je `EngineGame.pilot`:
// u rozhodnutí sledovaného hráče (která země, které kouzlo nebo nic, útok, bloky) se AI nejdřív rozhodne
// jako vždycky a pak se zeptá pilota tréninku, jestli platí její návrh, nebo jiná legální možnost.
//
// Partie se nikde neukládá jako stav: je daná balíčky, semínkem a seznamem voleb u rozhodnutí sledovaného
// hráče. `PilotTrainer.run` ji pokaždé přehraje od začátku (engine je deterministický) a zastaví se
// u prvního rozhodnutí, které ještě volbu nemá. Návrat ke stavu před rozhodnutím = kratší seznam voleb.
// Ve zkušebních kopiích hry (plánování dopředu) je `pilot` nil, takže se tam nic nemění.
//
// Pilot sledovaného hráče vidí jen to, co jeho hráč: vlastní ruku, veřejné zóny a počty karet soupeře
// (plánování dopředu skryté zóny soupeřů zamíchá, `hideInformation`). Pohled `PilotView` ukazuje totéž.

/// Jedna legální možnost u rozhodnutí.
public struct PilotOption: Codable, Sendable, Hashable {
    /// Stálé id možnosti (stejné při každém přehrání partie), např. „cast:Sol Ring“, „pass“, „attack:12>1“.
    public var id: String
    public var label: String
    /// Karta, které se možnost týká (u útoku a bloků nil).
    public var card: String?
    /// Cíl nebo jiná související volba; engine cíle vybírá až při vyhodnocení, tady je jeho odhad.
    public var target: String?
    /// Skóre pilota (vyšší = lepší), když ho pilot pro možnost počítá.
    public var score: Double?
    /// Faktory, ze kterých pilot skóre skládá.
    public var factors: [String]
}

public struct PilotCardView: Codable, Sendable, Hashable {
    public var name: String
    /// „3/3“, „klepnutá“, „+2 žetony“ …
    public var detail: String?
    public var tapped: Bool
    /// full / partial / none (jak moc engine kartě rozumí).
    public var support: String
}

public struct PilotPlayerView: Codable, Sendable, Hashable {
    public var seat: Int
    public var name: String
    public var life: Int
    public var poison: Int
    public var handCount: Int
    public var libraryCount: Int
    /// Jen u sledovaného hráče; soupeřova ruka je skrytá.
    public var hand: [PilotCardView]?
    public var battlefield: [PilotCardView]
    public var lands: [PilotCardView]
    public var graveyard: [String]
    public var commandZone: [String]
    /// Kolik many hráč teď může vyrobit a jakých barev (WUBRGC).
    public var manaAvailable: Int
    public var manaColors: String
    public var alive: Bool
}

public struct PilotView: Codable, Sendable, Hashable {
    /// Kolikátý tah hráče na tahu to je.
    public var turn: Int
    /// Pořadové číslo tahu ve hře (od 1).
    public var round: Int
    public var activeSeat: Int
    public var phase: String
    public var players: [PilotPlayerView]
    public var stack: [String]
    public var monarch: Int?
    /// Události tohoto tahu do okamžiku rozhodnutí (skryté karty soupeře zamaskované).
    public var events: [String]
}

public struct PilotDecision: Codable, Sendable, Hashable {
    /// Pořadí rozhodnutí sledovaného hráče v partii (od 0).
    public var index: Int
    public var seat: Int
    /// land / cast / attack / block
    public var kind: String
    public var turn: Int
    public var round: Int
    public var phase: String
    public var options: [PilotOption]
    /// Index navržené možnosti v `options`.
    public var suggested: Int
    /// Stručné zdůvodnění z pohledu hráče, složené z faktorů pilota (pilot sám text nepíše).
    public var reason: String
    public var view: PilotView
}

public struct PilotStep: Codable, Sendable, Hashable {
    public var index: Int
    public var kind: String
    public var turn: Int
    public var round: Int
    public var phase: String
    public var suggestedId: String
    public var suggestedLabel: String
    public var chosenId: String
    public var chosenLabel: String
    public var corrected: Bool
}

/// Problém, který engine nebo pilot zapsal během partie.
public struct PilotIssue: Codable, Sendable, Hashable {
    /// engine = engine neumí vyhodnotit efekt, pilot = pilot si není jistý, data = chybí data o kartě.
    public var kind: String
    public var card: String?
    public var situation: String
    /// Text karty, kterému engine nerozumí, nebo skóre možností.
    public var detail: [String]
    public var question: String
    /// Index rozhodnutí, před kterým se to stalo (stav partie se dá otevřít přehráním `choices.prefix(decision)`).
    public var decision: Int
    public var round: Int
    public var seat: Int?
}

public struct PilotLogTurn: Codable, Sendable, Hashable {
    public var round: Int
    public var number: Int
    public var seat: Int
    public var player: String
    public var events: [String]
}

public struct PilotRunResult: Codable, Sendable {
    public var steps: [PilotStep]
    public var pending: PilotDecision?
    public var issues: [PilotIssue]
    /// Proč se automatické hraní zastavilo dřív (nepodporovaná interakce).
    public var pauseReason: String?
    /// Volba z `choices`, která v přehrané partii neexistuje (jiná verze enginu nebo pilota).
    public var invalidChoice: Int?
    public var finished: Bool
    public var winner: Int?
    public var log: [PilotLogTurn]
}

/// Jak engine rozumí kartě (pro přehled karet v tréninku).
public struct PilotCardInfo: Codable, Sendable, Hashable {
    public var name: String
    public var typeLine: String
    public var manaCost: String
    public var oracleText: String
    public var support: String
    public var unread: [String]
}

public enum PilotTrainer {
    /// Všechny karty, které má KartickyCore přibalené (precony, duelové balíčky, karty pro vylepšené balíčky).
    public static let cardPool: [String: CardPrinting] = {
        var pool = UpgradedDecks.pool
        for deck in OpponentDecks.duel {
            for entry in deck.deck.commander + deck.deck.main where pool[entry.card.name] == nil { pool[entry.card.name] = entry.card }
        }
        return pool
    }()

    /// Karta podle jména (i jen přední strana dvoustranné karty).
    public static func knownCard(_ name: String, extra: [String: CardPrinting] = [:]) -> CardPrinting? {
        if let card = extra[name] ?? cardPool[name] { return card }
        let front = name.components(separatedBy: " // ")[0].lowercased()
        return (extra.values.first { $0.name.components(separatedBy: " // ")[0].lowercased() == front })
            ?? cardPool.values.first { $0.name.components(separatedBy: " // ")[0].lowercased() == front }
    }

    /// Balíček z textu (Moxfield, Archidekt, Arena …). Karty, které nejsou v přibalených datech ani v `extra`, vrátí jménem.
    public static func deck(name: String, text: String, extra: [String: CardPrinting] = [:]) -> (deck: Deck, missing: [String]) {
        let parsed = parseDecklist(text, commander: true)
        var commander: [CardEntry] = []
        var main: [CardEntry] = []
        var missing: [String] = []
        for line in parsed.lines where line.board != .sideboard {
            guard let card = knownCard(line.name, extra: extra) else {
                missing.append(line.name)
                continue
            }
            let entry = CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: line.quantity, finish: .nonfoil, addedAt: nil)
            if line.board == .commander { commander.append(entry) } else { main.append(entry) }
        }
        let format = commander.isEmpty ? "modern" : "commander"
        return (Deck(id: "text:" + name, name: name, format: format, commander: commander, main: main, createdAt: "", updatedAt: ""), missing)
    }

    /// Co engine z karet balíčku umí (podle jména, každá karta jednou).
    public static func cardInfo(_ deck: Deck) -> [PilotCardInfo] {
        let engine = EngineDeck(deck)
        var printings: [String: CardPrinting] = [:]
        for entry in deck.commander + deck.main { printings[entry.card.name] = entry.card }
        return engine.cards.map { card in
            let printing = printings[card.name]
            return PilotCardInfo(
                name: card.name, typeLine: printing?.typeLine ?? "", manaCost: printing?.manaCost ?? "",
                oracleText: printing?.oracleText ?? "", support: card.support.rawValue, unread: card.unread
            )
        }
    }

    /// Přehraje partii dvou balíčků od začátku: u rozhodnutí sledovaného hráče (`seat`) použije `choices`
    /// (id možností v pořadí), pak ještě `auto` rozhodnutí podle pilota a u dalšího se zastaví.
    /// Automatické hraní se zastaví dřív, když engine narazí na kartu, kterou neumí vyhodnotit.
    public static func run(
        decks: [Deck], seed: UInt64, seat: Int, choices: [String], auto: Int = 0, maxTurns: Int = 25, pauseOnIssues: Bool = true
    ) -> PilotRunResult {
        let session = PilotSession(seat: seat, choices: choices, auto: auto)
        session.pauseOnIssues = pauseOnIssues
        let game = EngineGame(decks: decks.map { EngineDeck($0) }, seed: seed, maxTurns: maxTurns, log: true)
        game.pilot = session
        let result = game.run()
        let finished = !session.stopped
        return PilotRunResult(
            steps: session.steps, pending: session.pending, issues: session.issues, pauseReason: session.pauseReason,
            invalidChoice: session.invalidChoice, finished: finished, winner: finished ? result.winner : nil,
            log: session.log ?? session.maskedLog(game)
        )
    }
}

/// Spojení tréninku s jednou přehrávanou partií.
final class PilotSession {
    let seat: Int
    let choices: [String]
    var auto: Int
    var steps: [PilotStep] = []
    var pending: PilotDecision?
    var issues: [PilotIssue] = []
    var pauseReason: String?
    var invalidChoice: Int?
    var stopped = false
    var pauseOnIssues = true
    /// Záznam ve chvíli zastavení (pozdější události už do partie nepatří).
    var log: [PilotLogTurn]?
    private var seenIssues = Set<String>()
    private var issuesBeforeDecision = 0

    init(seat: Int, choices: [String], auto: Int) {
        self.seat = seat
        self.choices = choices
        self.auto = auto
    }

    /// Volba u jednoho rozhodnutí: index do `options`.
    func decide(
        _ game: EngineGame, kind: String, phase: String, options: [PilotOption], suggested: Int, reason: String
    ) -> Int {
        guard !stopped, options.count > 1 else { return suggested }
        let index = steps.count
        let newIssues = issues[issuesBeforeDecision...]
        issuesBeforeDecision = issues.count
        func record(_ pick: Int) -> Int {
            steps.append(PilotStep(
                index: index, kind: kind, turn: game.players[game.active].turns, round: game.turnCount, phase: phase,
                suggestedId: options[suggested].id, suggestedLabel: options[suggested].label,
                chosenId: options[pick].id, chosenLabel: options[pick].label, corrected: pick != suggested
            ))
            return pick
        }
        if index < choices.count {
            if let pick = options.firstIndex(where: { $0.id == choices[index] }) { return record(pick) }
            invalidChoice = index
        } else if auto > 0 {
            // Rozhodnutí, na kterém partie stála (index == choices.count), už uživatel viděl i se zastavením:
            // znovu se kvůli stejnému problému nezastavuje, jinak by automatické hraní nikdy nepokročilo.
            if !pauseOnIssues || index == choices.count {
                auto -= 1
                return record(suggested)
            } else if let issue = newIssues.first(where: { $0.kind == "engine" }) {
                pauseReason = "Nepodporovaná interakce: \(issue.card ?? "?") – \(issue.situation)"
            } else if let card = options[suggested].card, let model = game.cards.first(where: { $0.name == card }), model.support != .full {
                pauseReason = "Pilot navrhuje kartu, kterou engine nehraje celou: \(card)"
            } else {
                auto -= 1
                return record(suggested)
            }
        }
        pending = PilotDecision(
            index: index, seat: seat, kind: kind, turn: game.players[game.active].turns, round: game.turnCount, phase: phase,
            options: options, suggested: suggested, reason: reason, view: view(game, phase: phase)
        )
        log = maskedLog(game)
        stopped = true
        game.finished = true
        return suggested
    }

    func addIssue(_ issue: PilotIssue, key: String) {
        guard !stopped, seenIssues.insert(key).inserted else { return }
        issues.append(issue)
    }

    /// Karta se sesílá nebo přichází na bojiště: když jí engine nerozumí celé, zapíše se problém.
    func played(_ game: EngineGame, card: Int, seat player: Int, how: String) {
        let model = game.cards[card]
        guard model.support != .full else { return }
        let question = model.unread.first.map { "Co má v téhle situaci udělat text „\($0)“? Popiš očekávaný výsledek." }
            ?? "Engine z textu karty nepřečetl žádný efekt. Co má karta v téhle situaci udělat?"
        // Sesílá-li kartu trénovaný pilot právě svým posledním rozhodnutím, odkaz vede na to rozhodnutí (stav před ním).
        let decision = player == seat && (steps.last?.chosenId == "cast:\(model.name)" || steps.last?.chosenId.hasPrefix("cast:\(model.name):") == true) ? steps.count - 1 : steps.count
        addIssue(PilotIssue(
            kind: "engine", card: model.name,
            situation: "\(game.names[player]) \(how) \(model.name) (\(model.support == .none ? "engine kartě nerozumí" : "engine hraje jen část textu"))",
            detail: model.unread, question: question, decision: decision, round: game.turnCount, seat: player
        ), key: "engine:\(model.name)")
    }

    // MARK: - Pohled hráče

    func view(_ game: EngineGame, phase: String) -> PilotView {
        func cardView(_ permanent: Permanent) -> PilotCardView {
            let model = game.cards[permanent.card]
            var parts: [String] = []
            if permanent.isCreature { parts.append("\(permanent.power)/\(permanent.toughness)") }
            if permanent.tapped { parts.append("klepnutá") }
            if permanent.isCreature && !permanent.canAct { parts.append("nemoc z vyvolání") }
            if permanent.counters != 0 && !permanent.isCreature { parts.append("\(permanent.counters) žetonů") }
            if permanent.loyalty > 0 { parts.append("věrnost \(permanent.loyalty)") }
            if permanent.isToken { parts.append("žeton") }
            if let host = permanent.attachedTo, let target = game.battlefield.first(where: { $0.id == host }) {
                parts.append("na \(game.cards[target.card].name)")
            }
            if permanent.commanderSlot != nil { parts.append("velitel") }
            if game.players[permanent.controller].ringBearer == permanent.id, game.players[permanent.controller].ringLevel > 0 {
                parts.append("nositel prstenu")
            }
            return PilotCardView(name: model.name, detail: parts.isEmpty ? nil : parts.joined(separator: ", "), tapped: permanent.tapped, support: model.support.rawValue)
        }
        let players = game.players.indices.map { index -> PilotPlayerView in
            let player = game.players[index]
            let mine = game.battlefield.filter { $0.controller == index }
            let mana = game.availableMana(index)
            let mask = mana.reduce(ManaMask(0)) { $0 | $1.mask }
            let colors = zip(["W", "U", "B", "R", "G", "C"], [ManaBit.white, ManaBit.blue, ManaBit.black, ManaBit.red, ManaBit.green, ManaBit.colorless])
                .filter { mask & $0.1 != 0 }.map(\.0).joined()
            return PilotPlayerView(
                seat: index, name: game.names[index], life: player.life, poison: player.poison,
                handCount: player.hand.count, libraryCount: player.library.count,
                hand: index == seat ? player.hand.map { card in
                    let model = game.cards[card]
                    return PilotCardView(name: model.name, detail: nil, tapped: false, support: model.support.rawValue)
                } : nil,
                battlefield: mine.filter { !$0.types.contains(.land) }.map(cardView),
                lands: mine.filter { $0.types.contains(.land) }.map(cardView),
                graveyard: player.graveyard.map { game.cards[$0].name },
                commandZone: player.commanders.indices.filter { player.inCommandZone[$0] }.map { slot in
                    let tax = 2 * player.commanderCasts[slot]
                    return game.cards[player.commanders[slot]].name + (tax > 0 ? " (daň {\(tax)})" : "")
                },
                manaAvailable: mana.count, manaColors: colors, alive: player.alive
            )
        }
        let events = maskedLog(game).last?.events ?? []
        return PilotView(
            turn: game.players[game.active].turns, round: game.turnCount, activeSeat: game.active, phase: phase,
            players: players, stack: game.stack.map { item in item.card.map { game.cards[$0].name } ?? "schopnost" },
            monarch: game.monarch, events: events
        )
    }

    /// Záznam hry bez skrytých informací soupeře (co si lízl).
    func maskedLog(_ game: EngineGame) -> [PilotLogTurn] {
        (game.log ?? []).enumerated().map { offset, turn in
            PilotLogTurn(
                round: offset + 1, number: turn.number, seat: turn.seat, player: game.names[turn.seat],
                events: turn.events.map { event in
                    let who = event.seat.map { game.names[$0] + ": " } ?? ""
                    if let owner = event.seat, owner != seat, event.text.hasPrefix("lízne ") { return who + "lízne kartu" }
                    return who + event.text
                }
            )
        }
    }
}

// MARK: - Rozhodnutí sledovaného hráče (volá AI v EngineAI.swift)

extension EngineGame {
    private func scoreText(_ value: Double) -> String { String(format: "%.1f", value) }

    /// Odhad cíle: na co by efekt teď mířil (engine cíl vybírá až při vyhodnocení).
    func pilotTarget(_ seat: Int, card: Int, mode: Int, x: Int) -> String? {
        let model = cards[card]
        guard model.modes.indices.contains(mode) else { return nil }
        let resolving = resolvingEffects
        resolvingEffects = 0
        defer { resolvingEffects = resolving }
        func name(_ id: Int?) -> String? {
            guard let id, let permanent = battlefield.first(where: { $0.id == id }) else { return nil }
            return "\(cards[permanent.card].name) (\(names[permanent.controller]))"
        }
        for effect in model.modes[mode] {
            switch effect {
            case .destroy(let filter, let exile, _):
                if let target = name(bestTarget(seat, filter: filter, destroy: !exile)) { return target }
            case .bounce(let filter), .steal(let filter):
                if let target = name(bestTarget(seat, filter: filter, destroy: false)) { return target }
            case .weaken(let count):
                if let target = name(bestKill(seat, filter: .creature, damage: amountValue(count, x: x, controller: seat), toughnessOnly: true)) {
                    return target
                }
            case .damage(let count, let target):
                let damage = amountValue(count, x: x, controller: seat)
                switch target {
                case .player:
                    return opponents(of: seat).min { players[$0].life < players[$1].life }.map { names[$0] }
                case .creature(let filter):
                    if let victim = name(bestKill(seat, filter: filter, damage: damage)) { return victim }
                case .any:
                    if let lethal = opponents(of: seat).first(where: { players[$0].life <= damage }) { return names[lethal] }
                    if let victim = name(bestKill(seat, filter: .creature, damage: damage)) { return victim }
                }
            default:
                continue
            }
        }
        if let attach = model.attach, model.mana.isEmpty {
            if attach.hostile { return name(bestTarget(seat, filter: .creature, destroy: false)) }
            return battlefield.filter { $0.controller == seat && $0.isCreature }.max { threat($0) < threat($1) }
                .map { "\(cards[$0.card].name) (vlastní)" }
        }
        return nil
    }

    private func castOption(_ seat: Int, _ play: Play, planned: Bool) -> PilotOption {
        let model = cards[play.card]
        var id = "cast:\(model.name)"
        var label = "Seslat \(model.name)"
        var factors: [String] = []
        if let slot = play.commanderSlot {
            id += ":velitel"
            label += " ze zóny velitele"
            factors.append("velitel +25 (daň {\(2 * players[seat].commanderCasts[slot])})")
        }
        if play.graveyardIndex != nil {
            id += ":flashback"
            label += " (flashback)"
        }
        if play.mode > 0 { id += ":rezim\(play.mode)" }
        if model.modes.count > 1 { label += " – režim \(play.mode + 1)" }
        if play.x > 0 { label += " (X = \(play.x))" }
        if planned {
            factors.insert("odhad pilota \(scoreText(play.score))", at: 0)
            if play.score >= 500 { factors.append("kombinace") }
            let synergy = synergy(seat, card: play.card)
            if synergy > 0 { factors.append("synergie +\(scoreText(synergy))") }
        } else {
            factors.append("pilot by kartu teď nehrál (bez skóre)")
        }
        if model.isRamp { factors.append("ramp") }
        if model.isDraw { factors.append("lízání") }
        if model.isRemoval { factors.append("odstranění") }
        if model.isCreature { factors.append("bytost \(model.power)/\(model.toughness)") }
        if model.support != .full { factors.append(model.support == .none ? "engine kartě nerozumí" : "engine hraje jen část textu") }
        return PilotOption(
            id: id, label: label, card: model.name, target: pilotTarget(seat, card: play.card, mode: play.mode, x: play.x),
            score: planned ? play.score : nil, factors: factors
        )
    }

    /// Kouzla, na která je mana, ale pilot je mezi kandidáty nemá (legální, jen by je teď nehrál).
    private func unplannedPlays(_ seat: Int, except plays: [Play]) -> [Play] {
        let units = availableMana(seat)
        var result: [Play] = []
        var seen = Set(plays.map(\.card))
        func consider(_ card: Int, handIndex: Int?, commanderSlot: Int?, graveyardIndex: Int?) {
            let model = cards[card]
            guard model.counter == nil, seen.insert(card).inserted else { return }
            let tax = commanderSlot.map { 2 * players[seat].commanderCasts[$0] } ?? 0
            let cost = graveyardIndex != nil ? (model.flashback ?? model.cost) : spellCost(seat, card, fromHand: handIndex != nil)
            var x = 0
            if model.cost.hasX {
                x = units.count - cost.total - tax
                guard x >= 1 else { return }
            }
            guard enginePayment(cost, extra: tax + x, units: units) != nil else { return }
            result.append(Play(card: card, handIndex: handIndex, commanderSlot: commanderSlot, graveyardIndex: graveyardIndex, x: x, score: 0))
        }
        for (index, card) in players[seat].hand.enumerated() where !cards[card].isLand {
            consider(card, handIndex: index, commanderSlot: nil, graveyardIndex: nil)
        }
        for (slot, card) in players[seat].commanders.enumerated() where players[seat].inCommandZone[slot] {
            consider(card, handIndex: nil, commanderSlot: slot, graveyardIndex: nil)
        }
        for (index, card) in players[seat].graveyard.enumerated() where cards[card].flashback != nil {
            consider(card, handIndex: nil, commanderSlot: nil, graveyardIndex: index)
        }
        return result
    }

    /// Které kouzlo seslat (nebo žádné). `nil` = sledovaný hráč už nic nesesílá.
    func pilotCast(_ seat: Int, precombat: Bool, plays: [Play], ai: Play, planned: [Play]) -> Play? {
        guard let pilot, pilot.seat == seat else { return ai }
        var all = plays
        all += unplannedPlays(seat, except: plays)
        var options: [PilotOption] = []
        var choices: [Play?] = []
        for play in all {
            let option = castOption(seat, play, planned: plays.contains { $0.card == play.card && $0.mode == play.mode })
            guard !options.contains(where: { $0.id == option.id }) else { continue }
            options.append(option)
            choices.append(play)
        }
        options.append(PilotOption(id: "pass", label: "Nic dalšího nesesílat", card: nil, target: nil, score: nil, factors: []))
        choices.append(nil)
        let suggested = choices.firstIndex { $0?.card == ai.card && $0?.mode == ai.mode && $0?.commanderSlot == ai.commanderSlot } ?? 0
        let phase = precombat ? "1. hlavní fáze" : "2. hlavní fáze"

        // Zdůvodnění z pohledu hráče, složené z faktorů pilota.
        let model = cards[ai.card]
        var reason: [String] = []
        if ai.score >= 500 {
            reason.append("Mám po ruce kombinaci, hraju ji hned.")
        } else if ai.commanderSlot != nil {
            reason.append("Sesílám velitele ze zóny velitele (pilot za velitele přidává +25).")
        } else if model.isRamp {
            let sources = battlefield.filter { $0.controller == seat && !$0.mana.isEmpty }.count
            reason.append("Ramp: víc many v dalších tazích (zdrojů many mám \(sources)).")
        } else if model.isRemoval, let target = options[suggested].target {
            reason.append("Odstraním největší hrozbu: \(target).")
        } else if model.isDraw {
            reason.append("Doberu si karty.")
        } else if model.isCreature {
            reason.append("Rozvíjím stůl: \(model.name) \(model.power)/\(model.toughness).")
        } else {
            reason.append("Nejvyšší odhad pilota ze sesílatelných kouzel.")
        }
        reason.append("Odhad \(scoreText(ai.score))" + (plays.count > 1 ? ", další nejlepší \(cards[plays[1].card].name) \(scoreText(plays[1].score))." : "."))
        if planned.count > 1, lastPlanningScores.count == planned.count {
            let parts = zip(planned, lastPlanningScores).map { "\(cards[$0.card].name) \(scoreText($1))" }
            reason.append("Mezi nejlepšími rozhodlo zkušební dohrání do mého dalšího tahu: \(parts.joined(separator: " vs. ")).")
            // Pilot sám hlásí nejasnou volbu: dohrání obě možnosti skoro nerozlišilo.
            if abs(lastPlanningScores[0] - lastPlanningScores[1]) < Self.planningMargin {
                let names = planned.prefix(2).map { cards[$0.card].name }
                pilot.addIssue(PilotIssue(
                    kind: "pilot", card: names.first, situation: "\(phase): \(names.joined(separator: " nebo "))",
                    detail: ["Dohrání: " + parts.joined(separator: " vs. ")],
                    question: "Co je tady lepší zahrát: \(names.joined(separator: " nebo ")), a proč?",
                    decision: pilot.steps.count, round: turnCount, seat: seat
                ), key: "pilot:\(turnCount):\(names.joined(separator: "|"))")
            }
        }
        let pick = pilot.decide(self, kind: "cast", phase: phase, options: options, suggested: suggested, reason: reason.joined(separator: " "))
        return choices[pick]
    }

    /// Kterou zemi zahrát (index do ruky), `nil` = žádnou.
    func pilotLand(_ seat: Int, lands: [Int], ai: Int) -> Int? {
        guard let pilot, pilot.seat == seat else { return ai }
        let hand = players[seat].hand
        var options: [PilotOption] = []
        var picks: [Int?] = []
        for index in [ai] + lands where !options.contains(where: { $0.id == "land:\(cards[hand[index]].name)" }) {
            let model = cards[hand[index]]
            var factors: [String] = []
            if model.entersTapped { factors.append("přichází klepnutá") }
            if !model.mana.isEmpty {
                let colors = zip(["W", "U", "B", "R", "G", "C"], [ManaBit.white, ManaBit.blue, ManaBit.black, ManaBit.red, ManaBit.green, ManaBit.colorless])
                    .filter { flag in model.mana.contains { $0 & flag.1 != 0 } }.map(\.0).joined()
                factors.append("mana \(colors)")
            }
            options.append(PilotOption(id: "land:\(model.name)", label: "Zahrát zemi \(model.name)", card: model.name, target: nil, score: nil, factors: factors))
            picks.append(index)
        }
        guard options.count > 1 else { return ai }
        options.append(PilotOption(id: "noland", label: "Nehrát zemi", card: nil, target: nil, score: nil, factors: []))
        picks.append(nil)
        let mana = availableMana(seat).count
        let useful = hand.contains { !cards[$0].isLand && cards[$0].manaValue == mana + 1 }
        let reason = useful
            ? "Mám v ruce kouzlo za \(mana + 1), tak hraju odklepnutou zemi, ať ho můžu seslat hned."
            : "Za novou manu teď nic dalšího nesešlu, tak napřed zemi, která přichází klepnutá."
        let pick = pilot.decide(self, kind: "land", phase: "hlavní fáze (země)", options: options, suggested: 0, reason: reason)
        return picks[pick]
    }

    private func attackLabel(_ assignment: [(id: Int, defender: Int)]) -> String {
        guard !assignment.isEmpty else { return "Neútočit" }
        return "Útok: " + assignment.map { entry in
            let name = battlefield.first { $0.id == entry.id }.map { "\(cards[$0.card].name) \($0.power)/\($0.toughness)" } ?? "?"
            return "\(name) → \(names[entry.defender])"
        }.joined(separator: ", ")
    }

    private func attackId(_ assignment: [(id: Int, defender: Int)]) -> String {
        "attack:" + assignment.map { "\($0.id)>\($0.defender)" }.sorted().joined(separator: ",")
    }

    /// Útok sledovaného hráče: návrh AI, nebo jiná sestava útočníků.
    func pilotAttack(_ seat: Int, ai: [(id: Int, defender: Int)], ready: [Permanent], lethal: Bool) -> [(id: Int, defender: Int)] {
        guard let pilot, pilot.seat == seat else { return ai }
        var sets: [[(id: Int, defender: Int)]] = []
        func add(_ option: [(id: Int, defender: Int)]) {
            let key = attackId(option)
            if !sets.contains(where: { attackId($0) == key }) { sets.append(option) }
        }
        add(ai)
        add([])
        let others = opponents(of: seat)
        for other in others { add(ready.map { ($0.id, other) }) }
        let main = ai.first?.defender ?? preferredOpponent(seat) ?? others.first
        if let main, ready.count > 1 {
            for creature in ready { add([(creature.id, main)]) }
        }
        let options = sets.map { option -> PilotOption in
            let power = option.compactMap { entry in battlefield.first { $0.id == entry.id } }.reduce(0) { $0 + max(0, $1.power) }
            return PilotOption(
                id: attackId(option), label: attackLabel(option), card: nil,
                target: option.first.map { names[$0.defender] }, score: nil,
                factors: option.isEmpty ? [] : ["\(option.count) útočníků, síla \(power)"]
            )
        }
        var reason: String
        if lethal {
            reason = "Smrtící útok: i přes bloky soupeře projde dost zranění."
        } else if ai.isEmpty {
            reason = "Žádný útok není bezpečný, nebo by protiútok soupeře byl smrtící."
        } else {
            reason = "Útočím tam, kde útok nikoho neztratí zbytečně, nebo mám výraznou převahu síly."
        }
        if !lastPlanningScores.isEmpty, plans(seat), !lethal {
            reason += " Variantu potvrdilo zkušební dohrání do mého dalšího tahu (skóre \(lastPlanningScores.map(scoreText).joined(separator: " / ")))."
        }
        let pick = pilot.decide(self, kind: "attack", phase: "boj: útok", options: options, suggested: 0, reason: reason)
        return sets[pick]
    }

    /// Bloky sledovaného hráče: návrh AI (už je zapsaný na bojišti), nebo jiná sestava. Vrací páry útočník–blokař.
    func pilotBlocks(_ seat: Int, attackers: [Permanent], ai: [(attacker: Int, blocker: Int)]) -> [(attacker: Int, blocker: Int)] {
        guard let pilot, pilot.seat == seat else { return ai }
        let canBlockAny = attackers.contains { attacker in
            battlefield.contains { $0.controller == seat && canBlock($0, attacker) }
        }
        guard canBlockAny else { return ai }
        func label(_ pairs: [(attacker: Int, blocker: Int)]) -> String {
            guard !pairs.isEmpty else { return "Neblokovat" }
            return "Bloky: " + pairs.map { pair in
                let attacker = battlefield.first { $0.id == pair.attacker }.map { cards[$0.card].name } ?? "?"
                let blocker = battlefield.first { $0.id == pair.blocker }.map { cards[$0.card].name } ?? "?"
                return "\(blocker) blokuje \(attacker)"
            }.joined(separator: ", ")
        }
        func id(_ pairs: [(attacker: Int, blocker: Int)]) -> String {
            "block:" + pairs.map { "\($0.blocker)>\($0.attacker)" }.sorted().joined(separator: ",")
        }
        // Alternativa: každý útočník (od nejsilnějšího) dostane blokaře s nejvyšší odolností, který ještě nic neblokuje.
        var used = Set<Int>()
        var everything: [(attacker: Int, blocker: Int)] = []
        for attacker in attackers.sorted(by: { $0.power > $1.power }) where !attacker.has(.menace) {
            let free = battlefield.filter { $0.controller == seat && !used.contains($0.id) && canBlock($0, attacker) }
            guard let pick = free.max(by: { $0.toughness < $1.toughness }) else { continue }
            used.insert(pick.id)
            everything.append((attacker.id, pick.id))
        }
        var sets = [ai]
        for option in [[], everything] where !sets.contains(where: { id($0) == id(option) }) { sets.append(option) }
        guard sets.count > 1 else { return ai }
        let incoming = attackers.reduce(0) { $0 + max(0, $1.power) }
        let options = sets.map { PilotOption(id: id($0), label: label($0), card: nil, target: nil, score: nil, factors: ["útočí celkem síla \(incoming)"]) }
        let reason = ai.isEmpty
            ? "Žádný blok nevyjde výhodně a útok mě nezabije, tak bytosti šetřím."
            : "Blokuju tam, kde útočníka zabiju nebo ustojím, a když je útok smrtící, hodím do cesty nejlevnější bytosti."
        let pick = pilot.decide(self, kind: "block", phase: "boj: blokování", options: options, suggested: 0, reason: reason)
        return sets[pick]
    }
}
