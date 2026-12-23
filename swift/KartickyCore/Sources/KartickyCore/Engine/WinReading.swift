import Foundation

// „Najdi výhru“: kterým kartám jde při hledání věřit. Engine text karet zjednodušuje (u „damage equal to …“
// bere odhad, omezení cíle občas vynechá), což při simulaci her nevadí, ale u tvrzení „tady máš výhru“ ano.
// Kouzlo je proto jisté, jen když každá jeho věta odpovídá přesnému vzoru; ostatní se smí použít
// až v druhém pokusu a výsledek je u nich označí ke kontrole.

/// Co hledání potřebuje o kartě vědět nad rámec `EngineCard`.
struct WinReading {
    /// Jméno pro kroky (v jazyce karty).
    var title: String
    /// Všemu, co karta z ruky udělá, engine rozumí přesně.
    var certain: Bool
    /// Věta permanentu, kterou engine nehraje nebo jen odhaduje, a přitom může změnit boj nebo tenhle tah.
    var doubt: (mine: String?, theirs: String?)
    /// Schopnost, kterou může ovladatel použít v odpovědi (hledání soupeřovy odpovědi nezná).
    var response: String?
    /// Text karty (pro kontrolu).
    var text = ""
    /// Text možností kouzla „choose one“.
    var options: [String] = []
    /// Cíl musí útočit / smí být jen v boji („target attacking creature“).
    var attackingOnly = false
    /// Cíl je jen blokující bytost.
    var blockingOnly = false
    /// Některá aktivovaná schopnost jde použít jen v hlavní fázi.
    var sorceryAbilities = false
    /// Schopnost jde aktivovat jen jednou za tah.
    var oncePerTurn = false

    init(_ card: CardPrinting, model: EngineCard) {
        title = card.printedName ?? card.name
        self.text = card.oracleText ?? ""
        let text = Self.normalized(card)
        attackingOnly = text.contains("target attacking creature")
        blockingOnly = text.contains("target blocking creature")
        sorceryAbilities = text.contains("activate only as a sorcery") || text.contains("activate only during your")
            || text.contains("any time you could cast a sorcery")
        oncePerTurn = text.contains("only once each turn")
        certain = Self.reads(card, text: text, model: model)
        let original = (card.oracleText ?? "").components(separatedBy: "\n")
        options = original.filter { $0.hasPrefix("•") }.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }
        let lines = text.components(separatedBy: "\n")
        func printed(_ index: Int) -> String { original.indices.contains(index) ? original[index] : lines[index] }
        let unread = model.unread.map { $0.lowercased() }
        func doubtful(mine: Bool) -> String? {
            lines.indices.first { index in
                let line = lines[index]
                guard Self.combatWords.contains(where: line.contains), !Self.elsewhere.contains(where: line.contains) else { return false }
                // Soupeřova bytost v mém tahu neútočí.
                if !mine && (line.contains("~ attacks") || line.contains("you attack")) { return false }
                if unread.contains(where: { $0.contains(line) || line.contains($0) }) {
                    // Co moje karta umí navíc a engine to nehraje, výhru jen nenajde; vadí omezení a cena.
                    return !mine || ["can't", "unless", "sacrifice", "prevent"].contains(where: line.contains)
                }
                return Self.vague.contains(where: line.contains)
            }.map(printed)
        }
        doubt = (mine: doubtful(mine: true), theirs: doubtful(mine: false))
        response = lines.indices.first { index in
            let line = lines[index]
            guard let colon = line.range(of: ": "), line.hasPrefix("{") || line.hasPrefix("sacrifice") || line.hasPrefix("tap ") else { return false }
            if line.contains("graveyard") || line.contains("~ from your hand") { return false }
            return !line[colon.upperBound...].hasPrefix("add ") && !line.contains("as a sorcery") && !line.contains("only during your")
        }.map(printed)
    }

    /// Malá písmena, jméno karty jako „~“, bez vysvětlivek v závorkách.
    static func normalized(_ card: CardPrinting) -> String {
        var text = card.oracleText ?? ""
        let name = card.name.components(separatedBy: " // ")[0]
        text = text.replacingOccurrences(of: name, with: "~")
        if let short = name.components(separatedBy: ", ").first, short != name, !short.isEmpty {
            text = text.replacingOccurrences(of: short, with: "~")
        }
        text = text.lowercased().replacingOccurrences(of: "’", with: "'")
        text = text.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        return text.replacingOccurrences(
            of: #"\bthis (creature|spell|artifact|enchantment|aura|equipment|vehicle|land|permanent)\b"#, with: "~", options: .regularExpression
        )
    }

    /// Věty, které se v tomhle tahu před koncem boje neprojeví.
    private static let elsewhere = ["end step", "upkeep", "~ enters", "mutates", "end of combat", "draw step"]

    private static let combatWords = [
        "attack", "block", "combat", "damage", "can't", "prevent", "protection", "lose", "life", "gets ", "get +", "get -", "dies", "tap ", "power",
    ]

    private static func reads(_ card: CardPrinting, text: String, model: EngineCard) -> Bool {
        guard model.support == .full, !card.name.contains(" // ") else { return false }
        // „*“ bez známého počtu engine nahrazuje trojkou; počty navíc závisí na věcech, které na stole nejsou zadané.
        if card.power?.contains("*") == true || card.toughness?.contains("*") == true { return false }
        if vague.contains(where: text.contains) { return false }
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let isSpell = !model.types.isDisjoint(with: [.instant, .sorcery])
        return lines.allSatisfy { line in
            if isSpell { return keywordLine.matches(line) || line.hasPrefix("choose one") || sentences(line).allSatisfy(exact) }
            // Aktivovaná schopnost: přesný musí být efekt; ostatním řádkům permanentu stačí, že je engine zná.
            guard let colon = line.range(of: ": "), line.hasPrefix("{") || line.hasPrefix("sacrifice") || line.hasPrefix("tap ") else { return true }
            let effect = String(line[colon.upperBound...])
            return effect.hasPrefix("add ") || sentences(effect).allSatisfy { exact($0) || $0.hasPrefix("activate only") }
        }
    }

    private static func sentences(_ line: String) -> [String] {
        let body = line.hasPrefix("• ") ? String(line.dropFirst(2)) : line
        return body.components(separatedBy: ". ").map { sentence in
            var sentence = sentence.trimmingCharacters(in: .whitespaces)
            if sentence.hasSuffix(".") { sentence.removeLast() }
            return sentence
        }.filter { !$0.isEmpty }
    }

    private static func exact(_ sentence: String) -> Bool { patterns.contains { $0.matches(sentence) } }

    /// Slova, u kterých engine počítá odhadem nebo větu zjednodušuje.
    private static let vague = [
        "equal to", "that many", "that much", "where x is", "instead", "unless", "flip a coin", "roll a", "at random", "for each",
        "divided as you choose", "secretly", "each player", "can't be prevented and", "as though", "copy ", "copies ",
    ]

    private static let keyword =
        "(?:flying|first strike|double strike|deathtouch|haste|hexproof|indestructible|lifelink|menace|reach|trample|vigilance)"
    private static let keywords = "\(keyword)(?:(?:, and |, | and )\(keyword))*"
    private static let creatureTarget =
        "target (?:attacking or blocking |attacking |blocking |tapped |nonblack |nonartifact )?creature"
        + "(?: with flying| with power \\d+ or (?:less|greater)| an opponent controls| you don't control)?"

    private static let keywordLine = Rx(
        #"^(?:flash|prowess|storm|cascade|convoke|haste|flying|split second|~ can't be countered\.?)(?:, (?:flash|haste|flying))*$"#
    )

    private static let patterns: [Rx] = [
        Rx("^~ deals (?:\\d+|x) damage to (?:any target|\(creatureTarget)|target creature or planeswalker|target player"
            + "|target player or planeswalker|target opponent|target opponent or planeswalker|each opponent|each creature)$"),
        Rx("^(?:each opponent|target opponent|target player) loses (?:\\d+|x) life(?: and you gain (?:\\d+|x) life)?$"),
        Rx("^you (?:gain|lose) (?:\\d+|x) life$"),
        Rx("^target creature(?: you control)? gets \\+(?:\\d+|x)/\\+(?:\\d+|x)(?: and gains \(keywords))? until end of turn$"),
        Rx("^target attacking creature gets \\+(?:\\d+|x)/\\+(?:\\d+|x)(?: and gains \(keywords))? until end of turn$"),
        Rx("^target creature gets -(?:\\d+|x)/-(?:\\d+|x) until end of turn$"),
        Rx("^target creature(?: you control)? gains \(keywords) until end of turn$"),
        Rx("^creatures you control get \\+(?:\\d+|x)/\\+(?:\\d+|x)(?: and gain \(keywords))? until end of turn$"),
        Rx("^creatures you control gain \(keywords) until end of turn$"),
        Rx("^~ gets \\+(?:\\d+|x)/\\+(?:\\d+|x)(?: and gains \(keywords))? until end of turn$"),
        Rx("^~ gains \(keywords) until end of turn$"),
        Rx("^target creature(?: you control)? can't be blocked this turn$"),
        Rx("^target creature can't block this turn$"),
        Rx("^(?:destroy|exile) (?:\(creatureTarget)|target (?:artifact|enchantment|permanent|nonland permanent|artifact or enchantment"
            + "|creature or planeswalker))$"),
        Rx("^destroy all creatures$"),
        Rx("^return target (?:creature|nonland permanent|permanent)(?: an opponent controls| you don't control)? to its owner's hand$"),
        Rx("^tap (?:up to )?(?:two )?target creatures?$"),
        Rx("^gain control of target creature until end of turn$"),
        Rx("^untap that creature$"),
        Rx("^it gains haste until end of turn$"),
        Rx("^put (?:a|two|three|four|\\d+) \\+1/\\+1 counters? on (?:target creature(?: you control)?|~|each creature you control)$"),
        Rx("^draw (?:a|two|three) cards?$"),
        Rx("^(?:scry|surveil) \\d+$"),
        Rx("^add (?:\\{[wubrgc]\\})+$"),
        Rx("^create (?:a|two|three) treasure tokens?$"),
    ]
}
