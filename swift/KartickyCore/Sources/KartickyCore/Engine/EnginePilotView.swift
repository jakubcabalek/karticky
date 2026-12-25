import Foundation

// Data tréninku pilota pro okno trenéra: možnosti, pohled hráče, rozhodnutí, historie a výsledek partie.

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
