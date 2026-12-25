import Foundation

// Trénink pilota (AI hráče enginu) nad skutečnou partií. Jediné napojení na engine je `EngineGame.pilot`:
// u každého rozhodnutí (mulligan, země, kouzlo nebo předání priority, cíl při vyhodnocení, protikouzlo,
// útok, bloky) se AI nejdřív rozhodne jako vždycky a pak předá tréninku legální možnosti, svůj návrh
// a důvod složený z pravidel a skóre, která rozhodla. U sledovaného hráče se partie před rozhodnutím
// zastaví (nebo použije uloženou volbu), rozhodnutí soupeře se jen zapíšou do historie.
//
// Partie se nikde neukládá jako stav: je daná balíčky, semínkem a seznamem voleb u rozhodnutí sledovaného
// hráče. `PilotTrainer.run` ji pokaždé přehraje od začátku (engine je deterministický) a zastaví se
// u prvního rozhodnutí, které ještě volbu nemá. Návrat ke stavu před rozhodnutím = kratší seznam voleb.
// Ve zkušebních kopiích hry (plánování dopředu) je `pilot` nil, takže se tam nic nemění.
//
// Pilot sledovaného hráče vidí jen to, co jeho hráč: vlastní ruku, veřejné zóny a počty karet soupeře
// (plánování dopředu skryté zóny soupeřů zamíchá, `hideInformation`). Pohled `PilotView` ukazuje totéž.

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
                oracleText: printing?.oracleText ?? "", support: card.support.rawValue, unread: card.unread,
                image: printing?.imageNormal?.absoluteString, power: printing?.power, toughness: printing?.toughness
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
        let game = EngineGame(decks: decks.map { EngineDeck($0) }, seed: seed, maxTurns: maxTurns, log: true, pilot: session)
        // Zastavení už u mulliganu: partie se nespouští.
        let result = session.stopped ? nil : game.run()
        let finished = !session.stopped
        return PilotRunResult(
            steps: session.steps, history: session.history, pending: session.pending, issues: session.issues,
            pauseReason: session.pauseReason, invalidChoice: session.invalidChoice, finished: finished,
            winner: finished ? result?.winner : nil, log: session.log ?? session.maskedLog(game)
        )
    }
}

/// Spojení tréninku s jednou přehrávanou partií.
final class PilotSession {
    let seat: Int
    let choices: [String]
    var auto: Int
    var steps: [PilotStep] = []
    var history: [PilotStep] = []
    var pending: PilotDecision?
    var issues: [PilotIssue] = []
    var pauseReason: String?
    var invalidChoice: Int?
    var stopped = false
    var pauseOnIssues = true
    /// Co se právě vyhodnocuje (kouzlo nebo schopnost), pro rozhodnutí o cíli.
    var resolving: String?
    /// Záznam ve chvíli zastavení (pozdější události už do partie nepatří).
    var log: [PilotLogTurn]?
    private var seenIssues = Set<String>()
    private var issuesBeforeDecision = 0

    init(seat: Int, choices: [String], auto: Int) {
        self.seat = seat
        self.choices = choices
        self.auto = auto
    }

    /// Kde v partii rozhodnutí padlo.
    struct Moment {
        var turn: Int
        var round: Int
        var logEvent: Int
        var names: [String]
        var cards: [EngineCard]
    }

    /// Volba u jednoho rozhodnutí: index do `options`. Rozhodnutí soupeře se jen zapíše do historie.
    /// `view` a `stop` se zavolají, jen když se partie u rozhodnutí zastaví.
    func decide(
        decider: Int, kind: String, phase: String, moment: Moment, options: [PilotOption], suggested: Int, reason: String,
        view: () -> PilotView, stop: () -> Void, combat: PilotCombat? = nil, custom: ((String) -> PilotOption?)? = nil
    ) -> Int {
        guard !stopped, options.count > 1 || combat != nil else { return suggested }
        var options = options
        let watched = decider == seat
        let index = steps.count
        // Stůl před rozhodnutím (pohled sledovaného hráče; ruka soupeře zůstává skrytá).
        var snapshot = view()
        snapshot.events = []
        func record(_ pick: Int) -> Int {
            let alternatives = options.indices.filter { $0 != pick }.prefix(5).map {
                PilotAlternative(label: options[$0].label + (options[$0].target.map { " → \($0)" } ?? ""), whyNot: options[$0].whyNot)
            }
            let step = PilotStep(
                index: watched ? index : nil, seat: decider, player: moment.names[decider], watched: watched, kind: kind,
                turn: moment.turn, round: moment.round, phase: phase, logEvent: moment.logEvent,
                suggestedId: options[suggested].id, suggestedLabel: options[suggested].label, suggestedTarget: options[suggested].target,
                reason: reason, chosenId: options[pick].id, chosenLabel: options[pick].label, corrected: pick != suggested,
                alternatives: Array(alternatives), view: snapshot
            )
            history.append(step)
            if watched { steps.append(step) }
            return pick
        }
        guard watched else { return record(suggested) }
        let newIssues = issues[issuesBeforeDecision...]
        issuesBeforeDecision = issues.count
        if index < choices.count {
            if let pick = options.firstIndex(where: { $0.id == choices[index] }) { return record(pick) }
            // Vlastní sestava boje (není mezi navrženými možnostmi): engine ji ověří a zahraje, když je legální.
            if let option = custom?(choices[index]) {
                options.append(option)
                return record(options.count - 1)
            }
            invalidChoice = index
        } else if auto > 0 {
            // Rozhodnutí, na kterém partie stála (index == choices.count), už uživatel viděl i se zastavením:
            // znovu se kvůli stejnému problému nezastavuje, jinak by automatické hraní nikdy nepokročilo.
            if !pauseOnIssues || index == choices.count {
                auto -= 1
                return record(suggested)
            } else if let issue = newIssues.first(where: { $0.kind == "engine" }) {
                pauseReason = "Nepodporovaná interakce: \(issue.card ?? "?") – \(issue.situation)"
            } else if let card = options[suggested].card, let model = moment.cards.first(where: { $0.name == card }), model.support != .full {
                pauseReason = "Pilot navrhuje kartu, kterou engine nehraje celou: \(card)"
            } else {
                auto -= 1
                return record(suggested)
            }
        }
        pending = PilotDecision(
            index: index, seat: seat, kind: kind, turn: moment.turn, round: moment.round, phase: phase,
            options: options, suggested: suggested, reason: reason, view: view(), combat: combat
        )
        stopped = true
        stop()
        return suggested
    }

    func addIssue(_ issue: PilotIssue, key: String) {
        guard !stopped, seenIssues.insert(key).inserted else { return }
        issues.append(issue)
    }

    // MARK: - Mulligan (ještě v init hry, bez hry)

    /// Nechat ruku (`true`), nebo mulligan. `aiKeep` je pravidlo pilota (`EngineGame.keepable`).
    func mulligan(
        seat decider: Int, names: [String], life: Int, hand: [EngineCard], library: Int, mulligans: Int, duel: Bool, aiKeep: Bool
    ) -> Bool {
        let lands = hand.filter(\.isLand).count
        let spells = hand.filter { !$0.isLand }
        let cheap = spells.filter { $0.manaValue <= 2 && ($0.isRamp || $0.manaValue <= 1) }.map(\.name)
        let early = spells.filter { $0.manaValue <= lands + 1 }.map(\.name)
        let limit = hand.count >= 7 ? 5 : 4
        let reason: String
        if aiKeep {
            if lands == 2 {
                reason = "Nechám si ji: dvě země a levné kouzlo (\((cheap.isEmpty ? early : cheap).prefix(2).joined(separator: ", "))) mě rozjedou."
            } else {
                reason = "Nechám si ji: \(lands) zemí a brzy hratelné \(early.prefix(2).joined(separator: ", "))."
            }
        } else if lands < 2 {
            reason = "Mulligan: jen \(lands) \(lands == 1 ? "země" : "zemí"), s tím nic nezahraju včas."
        } else if lands > limit {
            reason = "Mulligan: \(lands) zemí z \(hand.count) karet, chybí kouzla."
        } else if lands == 2 {
            reason = "Mulligan: dvě země a žádné levné kouzlo ani ramp, ruka se nerozjede."
        } else {
            reason = "Mulligan: žádné kouzlo, které půjde zahrát v prvních tazích."
        }
        let next = duel || mulligans > 0 ? " (stojí kartu pod knihovnu)" : " (v Commanderu je první zdarma)"
        let options = [
            PilotOption(id: "keep", label: "Nechat ruku (\(hand.count) karet)", factors: ["\(lands) zemí", "kouzel do \(lands + 1) many: \(early.count)"],
                        whyNot: aiKeep ? nil : reason),
            PilotOption(id: "mulligan", label: "Mulligan" + next, factors: [], whyNot: aiKeep ? "Ruka je hratelná, mulligan by stál kartu nebo tempo." : nil),
        ]
        let moment = Moment(turn: 0, round: 0, logEvent: 0, names: names, cards: hand)
        let pick = decide(
            decider: decider, kind: "mulligan", phase: "mulligan", moment: moment, options: options, suggested: aiKeep ? 0 : 1,
            reason: reason,
            view: {
                PilotView(
                    turn: 0, round: 0, activeSeat: decider, phase: "mulligan",
                    players: names.indices.map { index in
                        PilotPlayerView(
                            seat: index, name: names[index], life: life, poison: 0, handCount: index == decider ? hand.count : 7,
                            libraryCount: index == decider ? library : 0,
                            hand: index == decider && index == seat
                                ? hand.map { PilotCardView(name: $0.name, detail: nil, tapped: false, support: $0.support.rawValue) } : nil,
                            battlefield: [], lands: [], graveyard: [], commandZone: [], manaAvailable: 0, manaColors: "", alive: true
                        )
                    },
                    stack: [], monarch: nil, events: []
                )
            },
            stop: {}
        )
        return pick == 0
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
