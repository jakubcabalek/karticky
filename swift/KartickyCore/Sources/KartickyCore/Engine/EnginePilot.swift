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
    /// Proč pilot tuhle možnost nevybral (u navržené nil).
    public var whyNot: String?

    public init(id: String, label: String, card: String? = nil, target: String? = nil, score: Double? = nil, factors: [String] = [], whyNot: String? = nil) {
        self.id = id
        self.label = label
        self.card = card
        self.target = target
        self.score = score
        self.factors = factors
        self.whyNot = whyNot
    }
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

/// Bytost v boji pro vlastní sestavu útoku nebo bloků (opravu „kecání do kombatu“).
public struct PilotCombatUnit: Codable, Sendable, Hashable {
    /// Id permanentu (stejné při každém přehrání partie).
    public var id: Int
    public var name: String
    public var power: Int
    public var toughness: Int
    /// Kam může jít: u útoku id hráčů, u bloků id útočníků, které smí blokovat.
    public var targets: [PilotCombatTarget]
}

public struct PilotCombatTarget: Codable, Sendable, Hashable {
    public var id: Int
    public var name: String
}

/// Vlastní sestava boje: uživatel přiřadí každé bytosti cíl, id volby je „attack:útočník>hráč,…“ nebo „block:blokař>útočník,…“.
public struct PilotCombat: Codable, Sendable, Hashable {
    /// attack / block
    public var kind: String
    public var units: [PilotCombatUnit]
    /// U bloků: útočníci s menace (potřebují aspoň dva blokaře).
    public var menace: [Int]
    /// U bloků: všichni útočníci (i ti, které nikdo blokovat nemůže).
    public var attackers: [PilotCombatTarget]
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
    /// U útoku a bloků: bytosti a jejich možné cíle pro vlastní sestavu.
    public var combat: PilotCombat?
}

/// Zamítnutá možnost v historii: co a proč ne.
public struct PilotAlternative: Codable, Sendable, Hashable {
    public var label: String
    public var whyNot: String?
}

/// Jedno rozhodnutí v historii partie (sledovaný pilot i soupeř).
public struct PilotStep: Codable, Sendable, Hashable {
    /// Pořadí rozhodnutí sledovaného hráče (u soupeře nil).
    public var index: Int?
    public var seat: Int
    public var player: String
    /// Rozhodnutí sledovaného pilota (zastavuje se a jde opravit).
    public var watched: Bool
    /// mulligan / land / cast / pass / target / counter / attack / block
    public var kind: String
    public var turn: Int
    public var round: Int
    public var phase: String
    /// Kolik událostí záznamu už v tom kole proběhlo (pro řazení s automatickými kroky).
    public var logEvent: Int
    public var suggestedId: String
    public var suggestedLabel: String
    public var suggestedTarget: String?
    /// Důvod návrhu, jak ho pilot sestavil při výběru akce.
    public var reason: String
    public var chosenId: String
    public var chosenLabel: String
    public var corrected: Bool
    /// Další legální možnosti a proč je pilot nevybral (nejvýš 5).
    public var alternatives: [PilotAlternative]
    /// Stůl ve chvíli rozhodnutí z pohledu sledovaného hráče (jeho ruka, veřejné zóny obou hráčů), bez událostí tahu.
    public var view: PilotView?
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
    /// Rozhodnutí sledovaného pilota (jejich `chosenId` jsou volby pro přehrání).
    public var steps: [PilotStep]
    /// Všechna rozhodnutí obou hráčů v pořadí, jak padla.
    public var history: [PilotStep]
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
    /// Obrázek karty (Scryfall, velikost normal), když ho data mají.
    public var image: String?
    public var power: String?
    public var toughness: String?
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

// MARK: - Rozhodnutí hráčů (volá AI v EngineAI*.swift, boj v EngineCombat*.swift a EngineGame.swift)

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

    /// Jedno rozhodnutí hráče `seat` přes trénink. Vrací index zvolené možnosti.
    func pilotDecide(
        _ seat: Int, kind: String, phase: String, options: [PilotOption], suggested: Int, reason: String,
        combat: PilotCombat? = nil, custom: ((String) -> PilotOption?)? = nil
    ) -> Int {
        guard let pilot else { return suggested }
        let moment = PilotSession.Moment(
            turn: players[active].turns, round: turnCount, logEvent: log?.last?.events.count ?? 0, names: names, cards: cards
        )
        return pilot.decide(
            decider: seat, kind: kind, phase: phase, moment: moment, options: options, suggested: suggested, reason: reason,
            view: { pilot.view(self, phase: phase) },
            stop: {
                pilot.log = pilot.maskedLog(self)
                self.finished = true
            },
            combat: combat, custom: custom
        )
    }

    private func permanentName(_ id: Int?) -> String? {
        guard let id, let permanent = battlefield.first(where: { $0.id == id }) else { return nil }
        let stats = permanent.isCreature ? " \(permanent.power)/\(permanent.toughness)" : ""
        return "\(cards[permanent.card].name)\(stats) (\(names[permanent.controller]))"
    }

    private func manaSources(_ seat: Int) -> Int {
        battlefield.filter { $0.controller == seat && !$0.mana.isEmpty }.count
    }

    /// Proč pilot kouzlo, na které má manu, teď nehraje (pravidla z `plan` v EngineAIMainPhase.swift).
    private func whyNotPlanned(_ seat: Int, card: Int, available: Int) -> String {
        let model = cards[card]
        if model.support == .none { return "Engine kartě nerozumí, pilot ji nehraje." }
        if model.counter != nil { return "Protikouzlo si drží na kouzlo soupeře." }
        if let source = model.clone, cloneTarget(seat, source) == nil { return "Není co kopírovat." }
        if let attach = model.attach, model.mana.isEmpty {
            if attach.hostile { return "Na stole soupeře není bytost, na kterou by stálo za to ji dát." }
            if !battlefield.contains(where: { $0.controller == seat && $0.isCreature }) { return "Nemá bytost, na kterou ji připojit." }
        }
        if model.isRemoval {
            let threat = bestTargetThreat(seat, filter: .creature, destroy: true)
            return "Šetří removal: na stole soupeře není dost velká hrozba (největší \(scoreText(threat)), práh \(scoreText(Self.removalThreshold)))."
        }
        let reserve = reserve(seat, available: available)
        if reserve > 0 { return "Nechává si \(reserve) many na protikouzlo." }
        return "Pilot u karty teď nenašel přínos (skóre nevzniklo)."
    }

    private func castOption(_ seat: Int, _ play: Play, planned: Bool, available: Int) -> PilotOption {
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
        if let exile = play.exileIndex {
            id += ":exil"
            label += " z exilu"
            let entry = players[seat].playable[exile]
            factors.append(entry.window == .thisTurn ? "z exilu, po tahu propadne" : "z exilu")
            if entry.free { factors.append("zdarma") }
        }
        if play.fromTop {
            id += ":vrsek"
            label += " z vršku knihovny"
        }
        if play.faceDown {
            id += ":licem-dolu"
            label = "Seslat \(model.name) lícem dolů za {3}"
            factors.append("lícem dolů 2/2, otočení za \(model.morph.map { "\($0.total)" } ?? "?") many")
        }
        if let host = play.mutateOnto, let target = battlefield.first(where: { $0.id == host }) {
            id += ":mutate"
            label = "Seslat \(model.name) za mutate na \(cards[target.card].name)"
            factors.append("sloučí se s bytostí, která už může útočit")
        } else if play.prepared != nil, let side = side(play.card) {
            id += ":pripraveno"
            label = "Seslat kopii \(cards[side].name) (připravený \(model.name))"
            factors.append("kopie prepare kouzla, karta navíc")
        } else if play.adventure, let side = side(play.card) {
            id += ":adventure"
            label = "Seslat \(cards[side].name) (adventure \(model.name))"
            factors.append("bytost pak půjde seslat z exilu")
        }
        if play.kicked {
            id += ":kicker"
            label += " s kickerem"
            factors.append("kicker \(model.kicker.map { "\($0.total)" } ?? "?") many navíc")
        }
        if play.alternative {
            id += ":alternativni"
            label += " za alternativní cenu"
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
        if model.isCreature && !play.faceDown { factors.append("bytost \(model.power)/\(model.toughness)") }
        if model.support != .full { factors.append(model.support == .none ? "engine kartě nerozumí" : "engine hraje jen část textu") }
        return PilotOption(
            id: id, label: label, card: model.name, target: pilotTarget(seat, card: play.card, mode: play.mode, x: play.x),
            score: planned ? play.score : nil, factors: factors,
            whyNot: planned ? nil : whyNotPlanned(seat, card: play.card, available: available)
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

    /// Které kouzlo seslat (nebo žádné = předat prioritu). `nil` = hráč už nic nesesílá.
    func pilotCast(_ seat: Int, precombat: Bool, plays: [Play], ai: Play, planned: [Play]) -> Play? {
        guard let pilot else { return ai }
        let available = availableMana(seat).count
        var options: [PilotOption] = []
        var choices: [Play?] = []
        let planningScores = planned.count > 1 && lastPlanningScores.count == planned.count ? lastPlanningScores : []
        for play in plays + unplannedPlays(seat, except: plays) {
            let isPlanned = plays.contains { $0.card == play.card && $0.mode == play.mode && $0.faceDown == play.faceDown && $0.adventure == play.adventure && $0.prepared == play.prepared && $0.mutateOnto == play.mutateOnto && $0.kicked == play.kicked && $0.alternative == play.alternative }
            var option = castOption(seat, play, planned: isPlanned, available: available)
            guard !options.contains(where: { $0.id == option.id }) else { continue }
            if isPlanned, play.card != ai.card || play.mode != ai.mode {
                if let position = planned.firstIndex(where: { $0.card == play.card && $0.mode == play.mode }),
                   let mine = planned.firstIndex(where: { $0.card == ai.card && $0.mode == ai.mode }), !planningScores.isEmpty {
                    option.whyNot = "Při zkušebním dohrání do dalšího tahu vyšla hůř (\(scoreText(planningScores[position])) proti \(scoreText(planningScores[mine])))."
                } else {
                    option.whyNot = "Nižší odhad pilota (\(scoreText(play.score)) proti \(scoreText(ai.score)))."
                }
            }
            options.append(option)
            choices.append(play)
        }
        options.append(PilotOption(
            id: "pass", label: "Nic dalšího nesesílat (předat prioritu)",
            whyNot: "Má na co manu: \(cards[ai.card].name) (odhad \(scoreText(ai.score)))."
        ))
        choices.append(nil)
        let suggested = choices.firstIndex {
            $0?.card == ai.card && $0?.mode == ai.mode && $0?.commanderSlot == ai.commanderSlot && $0?.faceDown == ai.faceDown && $0?.adventure == ai.adventure && $0?.prepared == ai.prepared && $0?.mutateOnto == ai.mutateOnto && $0?.kicked == ai.kicked && $0?.alternative == ai.alternative
                && $0?.exileIndex == ai.exileIndex && $0?.fromTop == ai.fromTop
        } ?? 0
        let phase = precombat ? "1. hlavní fáze" : "2. hlavní fáze"
        let reason = castReason(seat, play: ai, plays: plays, target: options[suggested].target, available: available, planned: planned, scores: planningScores)

        // Pilot sám hlásí nejasnou volbu: zkušební dohrání dvě nejlepší kouzla skoro nerozlišilo.
        if seat == pilot.seat, planningScores.count >= 2, abs(planningScores[0] - planningScores[1]) < Self.planningMargin {
            let names = planned.prefix(2).map { cards[$0.card].name }
            let parts = zip(planned, planningScores).map { "\(cards[$0.card].name) \(scoreText($1))" }
            pilot.addIssue(PilotIssue(
                kind: "pilot", card: names.first, situation: "\(phase): \(names.joined(separator: " nebo "))",
                detail: ["Dohrání: " + parts.joined(separator: " vs. ")],
                question: "Co je tady lepší zahrát: \(names.joined(separator: " nebo ")), a proč?",
                decision: pilot.steps.count, round: turnCount, seat: seat
            ), key: "pilot:\(turnCount):\(names.joined(separator: "|"))")
        }
        let pick = pilotDecide(seat, kind: "cast", phase: phase, options: options, suggested: suggested, reason: reason)
        return choices[pick]
    }

    /// Důvod seslání z pohledu hráče, ke konkrétní situaci (jen jeho ruka a veřejné zóny).
    private func castReason(
        _ seat: Int, play: Play, plays: [Play], target: String?, available: Int, planned: [Play], scores: [Double]
    ) -> String {
        let model = cards[play.card]
        let rival = opponents(of: seat).max { playerThreat($0) < playerThreat($1) }
        var first: String
        if play.faceDown {
            first = "Seslat \(model.name) lícem dolů za {3}, protože na celou cenu (\(model.manaValue)) ještě nemám a 2/2 teď je lepší než nic; otočím ji, až na to bude mana."
        } else if let exile = play.exileIndex {
            first = players[seat].playable[exile].window == .thisTurn
                ? "Seslat \(model.name) z exilu, protože na konci tahu propadne."
                : "Seslat \(model.name) z exilu: je to karta navíc a ruka mi zůstane."
        } else if play.score >= 500 {
            first = "Seslat \(model.name), protože tím dokončím kombinaci a vyhraju."
        } else if play.commanderSlot != nil {
            first = "Seslat velitele \(model.name), protože mám \(available) many a velitel je jádro balíčku (pilot za něj přidává +25)."
        } else if model.isRamp {
            let expensive = players[seat].hand.filter { !cards[$0].isLand && cards[$0].manaValue > available }.map { cards[$0].name }
            first = "Seslat \(model.name), protože mám jen \(manaSources(seat)) zdrojů many"
                + (expensive.isEmpty ? " a víc many zrychlí další tahy." : " a v ruce čekají dražší kouzla (\(expensive.prefix(2).joined(separator: ", "))).")
        } else if model.isRemoval, let target {
            first = "Seslat \(model.name) na \(target), protože je to teď největší hrozba na stole."
        } else if model.isDraw {
            first = "Seslat \(model.name), protože mám v ruce \(players[seat].hand.count - 1) dalších karet a potřebuju další možnosti."
        } else if model.isCreature {
            let mine = battlefield.filter { $0.controller == seat && $0.isCreature }.count
            let theirs = rival.map { other in battlefield.filter { $0.controller == other && $0.isCreature }.count } ?? 0
            first = "Seslat \(model.name) \(model.power)/\(model.toughness), protože mám na stole \(mine) bytostí proti \(theirs) soupeře a mana by jinak propadla."
        } else {
            first = "Seslat \(model.name), protože má ze sesílatelných kouzel nejvyšší odhad pilota (\(scoreText(play.score)))."
        }
        if scores.count > 1 {
            let parts = zip(planned, scores).map { "\(cards[$0.card].name) \(scoreText($1))" }
            return first + " Zkušební dohrání do mého dalšího tahu: \(parts.joined(separator: " vs. "))."
        }
        if plays.count > 1, let second = plays.first(where: { $0.card != play.card }) {
            return first + " Druhá nejlepší by byla \(cards[second.card].name) (\(scoreText(second.score)) proti \(scoreText(play.score)))."
        }
        return first
    }

    /// Pilot nic nehraje, i když má na nějaké kouzlo manu: předání priority jako rozhodnutí. Vrací vynucené kouzlo.
    func pilotPass(_ seat: Int, precombat: Bool) -> Play? {
        let extra = unplannedPlays(seat, except: [])
        guard pilot != nil, !extra.isEmpty else { return nil }
        let available = availableMana(seat).count
        var options = [PilotOption(id: "pass", label: "Nic dalšího nesesílat (předat prioritu)")]
        var choices: [Play?] = [nil]
        for play in extra {
            let option = castOption(seat, play, planned: false, available: available)
            guard !options.contains(where: { $0.id == option.id }) else { continue }
            options.append(option)
            choices.append(play)
        }
        let names = extra.prefix(2).map { cards[$0.card].name }
        let first = options.count > 1 ? (options[1].whyNot ?? "") : ""
        let reason = "Předám prioritu se \(available) many: \(names.joined(separator: " ani ")) se teď nevyplatí. \(first)"
        let pick = pilotDecide(
            seat, kind: "pass", phase: precombat ? "1. hlavní fáze" : "2. hlavní fáze", options: options, suggested: 0, reason: reason
        )
        return choices[pick]
    }

    /// Kterou zemi zahrát (index do ruky), `nil` = žádnou.
    func pilotLand(_ seat: Int, lands: [Int], ai: Int) -> Int? {
        guard pilot != nil else { return ai }
        let hand = players[seat].hand
        let mana = availableMana(seat).count
        let castable = hand.filter { !cards[$0].isLand && minimumCastMana($0) == mana + 1 }.map { cards[$0].name }
        var options: [PilotOption] = []
        var picks: [Int?] = []
        for index in [ai] + lands where !options.contains(where: { $0.id == "land:\(cards[hand[index]].name)" }) {
            let model = cards[hand[index]]
            var factors: [String] = []
            let entersTapped = landEntersTapped(seat, hand[index])
            if entersTapped { factors.append("přichází klepnutá") }
            if !model.mana.isEmpty {
                let colors = zip(["W", "U", "B", "R", "G", "C"], [ManaBit.white, ManaBit.blue, ManaBit.black, ManaBit.red, ManaBit.green, ManaBit.colorless])
                    .filter { flag in model.mana.contains { $0 & flag.1 != 0 } }.map(\.0).joined()
                factors.append("mana \(colors)")
            }
            var whyNot: String?
            if index != ai {
                whyNot = entersTapped && !castable.isEmpty
                    ? "Přichází klepnutá a pak by nešlo seslat \(castable[0])."
                    : "Odklepnutou zemi si nechává na tah, kdy ji bude potřebovat hned."
            }
            options.append(PilotOption(id: "land:\(model.name)", label: "Zahrát zemi \(model.name)", card: model.name, factors: factors, whyNot: whyNot))
            picks.append(index)
        }
        guard options.count > 1 else { return ai }
        options.append(PilotOption(id: "noland", label: "Nehrát zemi", whyNot: "Zemi za tah je škoda vynechat, nic za ni neplatím."))
        picks.append(nil)
        let chosen = cards[hand[ai]]
        let reason = !castable.isEmpty
            ? "Zahrát \(chosen.name), protože s \(mana + 1) manou můžu ještě tento tah seslat \(castable[0])."
            : "Zahrát \(chosen.name)\(landEntersTapped(seat, hand[ai]) ? ", která přichází klepnutá," : "") – za novou manu teď nic dalšího nesešlu, tak hraju nejdřív tu horší zemi."
        let pick = pilotDecide(seat, kind: "land", phase: "hlavní fáze (země)", options: options, suggested: 0, reason: reason)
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

    private func attackPowerOf(_ assignment: [(id: Int, defender: Int)]) -> Int {
        assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }.reduce(0) { $0 + max(0, $1.power) }
    }

    /// Útok: návrh AI, nebo jiná sestava útočníků.
    func pilotAttack(_ seat: Int, ai: [(id: Int, defender: Int)], ready: [Permanent], lethal: Bool) -> [(id: Int, defender: Int)] {
        guard pilot != nil else { return ai }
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
        let aiPower = attackPowerOf(ai)
        let aiIds = Set(ai.map(\.id))
        let options = sets.enumerated().map { offset, option -> PilotOption in
            let power = attackPowerOf(option)
            var whyNot: String?
            if offset > 0 {
                let risky = option.compactMap { entry -> String? in
                    guard !aiIds.contains(entry.id), let attacker = battlefield.first(where: { $0.id == entry.id }),
                          !safeAttack(attacker, on: entry.defender) else { return nil }
                    return cards[attacker.card].name
                }
                if option.isEmpty {
                    whyNot = "Zbytečně by se vzdal \(aiPower) zranění, útok podle návrhu je bezpečný."
                } else if let first = risky.first {
                    whyNot = "\(first) by narazil na výhodný blok soupeře."
                } else if power < aiPower {
                    whyNot = "Méně zranění než návrh (síla \(power) proti \(aiPower))."
                } else {
                    whyNot = "Doma by nezůstal nikdo na obranu proti protiútoku."
                }
            }
            return PilotOption(
                id: attackId(option), label: attackLabel(option), target: option.first.map { names[$0.defender] },
                factors: option.isEmpty ? [] : ["\(option.count) útočníků, síla \(power)"], whyNot: whyNot
            )
        }
        var reason: String
        let defender = ai.first.map { names[$0.defender] } ?? ""
        if lethal {
            reason = "Útočím vším na \(defender), protože i když zablokuje největší bytosti, zbytek mu sebere zbývajících \(ai.first.map { players[$0.defender].life } ?? 0) životů."
        } else if ai.isEmpty {
            reason = "Neútočím, protože každý útok by narazil na výhodný blok nebo by mě protiútok soupeře mohl zabít."
        } else {
            reason = "Útočím na \(defender) bytostmi, které soupeř nemůže výhodně zablokovat (síla \(aiPower), soupeř má \(ai.first.map { players[$0.defender].life } ?? 0) životů)."
        }
        if !lastPlanningScores.isEmpty, plans(seat), !lethal {
            reason += " Potvrdilo to zkušební dohrání do mého dalšího tahu."
        }
        let combat = PilotCombat(
            kind: "attack",
            units: ready.map { creature in
                PilotCombatUnit(
                    id: creature.id, name: cards[creature.card].name, power: creature.power, toughness: creature.toughness,
                    targets: others.filter { players[$0].alive }.map { PilotCombatTarget(id: $0, name: names[$0]) }
                )
            },
            menace: [], attackers: []
        )
        var customSet: [(id: Int, defender: Int)]?
        let pick = pilotDecide(
            seat, kind: "attack", phase: "boj: útok", options: options, suggested: 0, reason: reason, combat: ready.isEmpty ? nil : combat,
            custom: { id in
                guard let set = self.parseAttack(id, ready: ready, defenders: others) else { return nil }
                customSet = set
                return PilotOption(
                    id: self.attackId(set), label: self.attackLabel(set) + " (vlastní sestava)", target: set.first.map { self.names[$0.defender] },
                    factors: set.isEmpty ? [] : ["\(set.count) útočníků, síla \(self.attackPowerOf(set))"]
                )
            }
        )
        return pick < sets.count ? sets[pick] : (customSet ?? ai)
    }

    /// „attack:12>1,15>1“ → útočníci a napadení hráči; nil, když sestava není legální.
    private func parseAttack(_ id: String, ready: [Permanent], defenders: [Int]) -> [(id: Int, defender: Int)]? {
        guard id.hasPrefix("attack:") else { return nil }
        let body = id.dropFirst("attack:".count)
        var set: [(id: Int, defender: Int)] = []
        for part in body.split(separator: ",") {
            let pieces = part.split(separator: ">")
            guard pieces.count == 2, let attacker = Int(pieces[0]), let defender = Int(pieces[1]),
                  ready.contains(where: { $0.id == attacker }), defenders.contains(defender), players[defender].alive,
                  !set.contains(where: { $0.id == attacker }) else { return nil }
            set.append((attacker, defender))
        }
        return set
    }

    /// Bloky: návrh AI (už je zapsaný na bojišti), nebo jiná sestava. Vrací páry útočník–blokař.
    func pilotBlocks(_ seat: Int, attackers: [Permanent], ai: [(attacker: Int, blocker: Int)]) -> [(attacker: Int, blocker: Int)] {
        guard pilot != nil else { return ai }
        let canBlockAny = attackers.contains { attacker in
            battlefield.contains { $0.controller == seat && canBlock($0, attacker) }
        }
        guard canBlockAny else { return ai }
        func name(_ id: Int) -> String { battlefield.first { $0.id == id }.map { cards[$0.card].name } ?? "?" }
        func label(_ pairs: [(attacker: Int, blocker: Int)]) -> String {
            guard !pairs.isEmpty else { return "Neblokovat" }
            return "Bloky: " + pairs.map { "\(name($0.blocker)) blokuje \(name($0.attacker))" }.joined(separator: ", ")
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
        // I s jedinou navrženou sestavou se partie zastaví: uživatel může bloky sestavit sám (`combat`).
        let incoming = attackers.reduce(0) { $0 + max(0, $1.power) }
        let life = players[seat].life
        let options = sets.enumerated().map { offset, pairs -> PilotOption in
            var whyNot: String?
            if offset > 0 {
                let dying = pairs.filter { pair in
                    guard let attacker = battlefield.first(where: { $0.id == pair.attacker }),
                          let blocker = battlefield.first(where: { $0.id == pair.blocker }) else { return false }
                    return kills(attacker, blocker) && !ai.contains { $0.blocker == pair.blocker }
                }
                if pairs.isEmpty {
                    whyNot = "Prošlo by \(incoming) zranění (mám \(life) životů) a bloky podle návrhu jsou výhodné."
                } else if let first = dying.first {
                    whyNot = "\(name(first.blocker)) by v bloku umřel(a) proti \(name(first.attacker)) bez výhodné výměny."
                } else {
                    whyNot = "Bloky navíc nic nezachrání a riskují bytosti."
                }
            }
            return PilotOption(id: id(pairs), label: label(pairs), factors: ["útočí celkem síla \(incoming)"], whyNot: whyNot)
        }
        let reason: String
        if ai.isEmpty {
            reason = "Neblokuju: \(incoming) zranění při \(life) životech přežiju a žádný blok by nebyl výhodný."
        } else if incoming >= life {
            reason = "Blokuju, protože \(incoming) zranění by mě při \(life) životech zabilo; do cesty dávám nejlevnější bytosti."
        } else {
            reason = "Blokuju tam, kde útočníka zabiju nebo ustojím: \(label(ai).replacingOccurrences(of: "Bloky: ", with: ""))."
        }
        let mine = battlefield.filter { $0.controller == seat && $0.isCreature }
        let combat = PilotCombat(
            kind: "block",
            units: mine.compactMap { blocker in
                let targets = attackers.filter { canBlock(blocker, $0) }
                guard !targets.isEmpty else { return nil }
                return PilotCombatUnit(
                    id: blocker.id, name: cards[blocker.card].name, power: blocker.power, toughness: blocker.toughness,
                    targets: targets.map { PilotCombatTarget(id: $0.id, name: "\(cards[$0.card].name) \($0.power)/\($0.toughness)") }
                )
            },
            menace: attackers.filter { $0.has(.menace) }.map(\.id),
            attackers: attackers.map { PilotCombatTarget(id: $0.id, name: "\(cards[$0.card].name) \($0.power)/\($0.toughness) → \(names[$0.attacking ?? seat])") }
        )
        var customPairs: [(attacker: Int, blocker: Int)]?
        let pick = pilotDecide(
            seat, kind: "block", phase: "boj: blokování", options: options, suggested: 0, reason: reason, combat: combat,
            custom: { choice in
                guard choice.hasPrefix("block:") else { return nil }
                var pairs: [(attacker: Int, blocker: Int)] = []
                for part in choice.dropFirst("block:".count).split(separator: ",") {
                    let pieces = part.split(separator: ">")
                    guard pieces.count == 2, let blockerId = Int(pieces[0]), let attackerId = Int(pieces[1]),
                          let blocker = self.battlefield.first(where: { $0.id == blockerId && $0.controller == seat }),
                          let attacker = attackers.first(where: { $0.id == attackerId }), self.canBlock(blocker, attacker),
                          !pairs.contains(where: { $0.blocker == blockerId }) else { return nil }
                    pairs.append((attackerId, blockerId))
                }
                // Menace: buď nikdo, nebo aspoň dva blokaři.
                for attacker in attackers where attacker.has(.menace) && pairs.filter({ $0.attacker == attacker.id }).count == 1 { return nil }
                customPairs = pairs
                return PilotOption(id: id(pairs), label: label(pairs) + " (vlastní sestava)", factors: ["útočí celkem síla \(incoming)"])
            }
        )
        return pick < sets.count ? sets[pick] : (customPairs ?? ai)
    }

    /// Cíl efektu při vyhodnocení (`bestTarget` / `bestKill`): návrh AI, jiný legální cíl, nebo žádný.
    /// `damage`: kolik zranění efekt dává (u zabíjení), pro zdůvodnění.
    func pilotChooseTarget(_ seat: Int, candidates: [Permanent], ai: Int?, damage: Int?) -> Int? {
        guard pilot != nil, !candidates.isEmpty else { return ai }
        let source = pilot?.resolving ?? "efekt"
        var ids: [Int?] = []
        if let ai { ids.append(ai) }
        for permanent in candidates.sorted(by: { threat($0) > threat($1) }) where permanent.id != ai { ids.append(permanent.id) }
        if ai == nil { ids.insert(nil, at: 0) }
        let aiThreat = ai.flatMap { id in battlefield.first { $0.id == id } }.map(threat)
        let options = ids.map { id -> PilotOption in
            guard let id, let permanent = battlefield.first(where: { $0.id == id }) else {
                return PilotOption(id: "target:none", label: "Bez cíle", whyNot: ai == nil ? nil : "Efekt by propadl.")
            }
            var whyNot: String?
            if id != ai {
                if let damage, permanent.toughness - permanent.damage > damage {
                    whyNot = "\(damage) zranění ji nezabije (odolnost \(permanent.toughness))."
                } else if let aiThreat {
                    whyNot = "Menší hrozba (\(scoreText(threat(permanent))) proti \(scoreText(aiThreat)))."
                } else {
                    whyNot = "Pilot ji nepovažuje za hrozbu, která stojí za tenhle efekt."
                }
            }
            return PilotOption(
                id: "target:\(id)", label: "Cíl: \(permanentName(id) ?? "?")", card: cards[permanent.card].name,
                target: permanentName(id), score: threat(permanent), factors: ["hrozba \(scoreText(threat(permanent)))"], whyNot: whyNot
            )
        }
        guard options.count > 1 else { return ai }
        let reason: String
        if let ai, let name = permanentName(ai) {
            reason = damage != nil
                ? "\(source) míří na \(name), protože je to nejnebezpečnější bytost, kterou \(damage!) zranění zabije."
                : "\(source) míří na \(name), protože je to teď největší hrozba na stole (\(scoreText(aiThreat ?? 0)))."
        } else {
            reason = "\(source): žádný cíl za to nestojí, efekt nechám propadnout."
        }
        let pick = pilotDecide(seat, kind: "target", phase: "vyhodnocení: \(source)", options: options, suggested: 0, reason: reason)
        return ids[pick]
    }

    /// Odpověď protikouzlem, nebo nechat kouzlo projít (předat prioritu).
    func pilotCounter(_ seat: Int, item: StackItem, handIndex: Int, ai: Bool) -> Bool {
        guard pilot != nil, let card = item.card else { return ai }
        let spell = cards[card]
        let counter = cards[players[seat].hand[handIndex]].name
        let protecting = item.counterTarget != nil
        let value = protecting ? nil : counterValue(item, spell: spell, by: seat)
        let threshold = counterThreshold(seat, caster: item.controller)
        let respond = PilotOption(
            id: "counter:\(counter)", label: "Zrušit \(spell.name) kartou \(counter)", card: counter, target: spell.name,
            score: value, factors: value.map { ["hodnota kouzla \(scoreText($0))", "práh \(scoreText(threshold))"] } ?? [],
            whyNot: ai ? nil : "\(spell.name) za protikouzlo nestojí (\(scoreText(value ?? 0)) pod prahem \(scoreText(threshold))), šetří ho na bombu."
        )
        let pass = PilotOption(
            id: "pass", label: "Nechat \(spell.name) projít (předat prioritu)",
            whyNot: ai ? "\(spell.name) je velká hrozba (\(scoreText(value ?? 0)) nad prahem \(scoreText(threshold)))." : nil
        )
        let options = ai ? [respond, pass] : [pass, respond]
        let reason = ai
            ? (protecting ? "Ruším protikouzlo soupeře, abych ochránil své kouzlo." : "Ruším \(spell.name), protože je to velká hrozba a mám na \(counter) manu.")
            : "Nechám \(spell.name) projít a \(counter) si šetřím na kouzlo, které rozhodne hru."
        let pick = pilotDecide(seat, kind: "counter", phase: "zásobník: \(names[item.controller]) sesílá \(spell.name)", options: options, suggested: 0, reason: reason)
        return options[pick].id != "pass"
    }
}
