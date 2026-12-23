import Foundation

// Čtení Oracle textu karty do efektů enginu. Text se rozdělí na odstavce (jedna schopnost na řádek),
// u každého se pozná spouštěč („When ~ enters“, „Whenever ~ attacks“ …) a ve zbytku se hledají
// známé věty. Čemu engine nerozumí, to přeskočí a kartě sníží `support`.

/// Regulární výraz se skupinami (NSRegularExpression je po vytvoření bezpečný mezi vlákny).
final class Rx: @unchecked Sendable {
    private let regex: NSRegularExpression

    init(_ pattern: String) {
        // Vzory jsou konstanty v tomhle souboru; chybný vzor je chyba programu.
        // swiftlint:disable:next force_try
        regex = try! NSRegularExpression(pattern: pattern)
    }

    /// Skupiny prvního výskytu (index 0 celý výskyt, chybějící skupina je „“).
    func first(_ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return groups(match, text)
    }

    func all(_ text: String) -> [[String]] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, text) }
    }

    func replace(_ text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private func groups(_ match: NSTextCheckingResult, _ text: String) -> [String] {
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

let numberWords: [String: Int] = [
    "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
    "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fifteen": 15, "twenty": 20,
]
private let numberPattern = #"an|a|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fifteen|twenty|x|\d+"#

func amount(_ word: String) -> Amount {
    let trimmed = word.trimmingCharacters(in: .whitespaces)
    if trimmed == "x" { return .x }
    return .fixed(numberWords[trimmed] ?? Int(trimmed) ?? 1)
}

func number(_ word: String) -> Int {
    let trimmed = word.trimmingCharacters(in: .whitespaces)
    return numberWords[trimmed] ?? Int(trimmed) ?? 1
}

private enum Patterns {
    static let reminder = Rx(#"\([^)]*\)"#)
    static let tappedUnlessLand = Rx(
        #"enters tapped unless you control an? (plains|island|swamp|mountain|forest)(?: or an? (plains|island|swamp|mountain|forest))?\."#
    )
    static let sharedDraw = Rx("you and (?:target opponent|target player|that player) each draw (\(numberPattern)|that many) cards?")
    static let counterSpell = Rx(#"counter target ([a-z, ]*?)spell"#)
    static let unlessPays = Rx(#"unless (?:its controller|that player|they) pays? \{(\d+|x)\}"#)
    static let destroyAll = Rx(#"(destroy|exile) (?:all|each) (?:other )?([^.]*?)(?:\.|$)"#)
    static let destroyTarget = Rx(
        "(destroy|exile) ((?:up to )?(?:\(numberPattern)) )?(?:another )?(?:other )?target ([^.,]*?)(?:\\.|,|$| and | unless | if | at | or )"
    )
    static let tuck = Rx(
        #"(?:put|shuffle) (?:up to one )?target ([^.]*?) (?:on top of|on the bottom of|into|on the top or bottom of) (?:its|their) owner's library"#
    )
    static let ownerTucks = Rx(#"the owner of target ([^.]*?) (?:shuffles|puts) it"#)
    static let bite = Rx(#"deals damage equal to (?:its|~'s|that creature's|their) power to (?:another |up to one )?(?:other )?target ([^.]*?)(?:\.|$)"#)
    static let damage = Rx(#"deals? (x|\d+) damage to ([^.]*?)(?:\.|$)"#)
    static let targetStat = Rx(
        #"target creature[^.]*? gets? ([+-])(\d+|x)/([+-])(\d+|x)(?: and gains? ([^.]*?))? until end of turn"#
    )
    static let teamStat = Rx(
        #"(creatures that aren't of the chosen type|creatures you control|each creature you control|other creatures you control|creatures your opponents control|creatures you don't control|all creatures|each creature|each other creature|all other creatures)[^.]*? gets? ([+-])(\d+|x)/([+-])(\d+|x)(?: and (?:gains?|have|has) ([^.]*?))? until end of turn"#
    )
    static let targetGains = Rx(#"target creature[^.]*? gains? ([^.]*?) until end of turn"#)
    static let teamGains = Rx(#"creatures you control gain ([^.]*?) until end of turn"#)
    static let anthem = Rx(
        #"^(other )?((?:[a-z]+ )?)creatures you control get \+(\d+)/\+(\d+)(?: and have ([^.]*))?\.?$"#
    )
    static let anthemKeywords = Rx(#"^(other )?((?:[a-z]+ )?)creatures you control have ([^.]*)\.?$"#)
    static let bounce = Rx("return ((?:up to )?(?:\(numberPattern)) )?(?:another )?target ([^.]*?) to (?:its|their) owner's hand")
    static let bounceAll = Rx(#"return (?:all|each) ([^.]*?) to (?:its|their) owner'?s'? hands?"#)
    static let edict = Rx(
        #"(each opponent|target opponent|target player|each player|each other player) sacrifices (a|an|one|two|three) ([^.]*?)(?:\.|$)"#
    )
    static let steal = Rx(#"gain control of (?:x |up to \w+ |\w+ )?target ([^.]*?)(?:\.|$| until| for as long)"#)
    static let draw = Rx(
        "(you |each player |target player |each opponent |that player |its controller |they |target opponent )?"
            + "draws? (\(numberPattern)|that many) (?:additional )?cards?"
    )
    static let opponentsDiscard = Rx(
        "(?:each opponent|target opponent|target player|each player|each other player) discards (\(numberPattern)|their hand)"
    )
    static let scalingEach = Rx(#"^~'s power and toughness are each equal to (twice )?the number of ([^.]+?)\.?$"#)
    static let scalingPower = Rx(#"^~'s power is equal to (?:1 plus )?the number of ([^.]+?)(?: and its toughness is equal to that number plus 1)?\.?$"#)
    static let scalingBonus = Rx(#"^~ gets \+(\d)/\+(\d) for each ([^.]+?)\.?$"#)
    static let tapTarget = Rx(
        #"\btap (?:up to (one|two|three|four) |(x) )?target (?:nonland permanent|creature|creatures|permanent|permanents)(?! you control)"#
    )
    static let copyToken = Rx(
        #"create (a|two|three|x) tokens? that(?:'s| are) (?:a )?cop(?:y|ies) of (?:another )?target (creature|nonland permanent|permanent|artifact or creature|creature or artifact)( you control)?"#
    )
    static let goad = Rx(#"goad (?:up to (one|two|three) )?(?:target|that|it\b|those)"#)
    static let wardMana = Rx(#"^ward \{(\d+)\}"#)
    static let amass = Rx("amass (?:([a-z]+) )?(\(numberPattern))")
    static let selfDiscard = Rx("(?:^|then |, |and )discard (\(numberPattern)) cards?")
    static let opponentsLose = Rx(#"each (?:opponent|other player) loses (x|\d+) life"#)
    static let targetLoses = Rx(#"target (?:player|opponent) loses (x|\d+) life"#)
    static let gain = Rx(#"(?:you gain|target player gains) (x|\d+) life(?! for each)"#)
    static let selfLoses = Rx(#"you lose (\d+) life"#)
    static let tokens = Rx(
        "creates? (\(numberPattern)) (?:tapped )?(?:and attacking )?(?:legendary )?(\\d+|x)/(\\d+|x) ([^.]*?)creature tokens?"
            + #"(?: with ([^.]*?))?(?:\.|$|, | and | for each| that| named| attached| equal to)"#
    )
    static let flicker = Rx(#"(?:^|, )exile (~|it|(?:(up to (?:one|two) |another |other )*target |up to (?:one|two) (?:other )?target )([^.]*?))(?:, then|\.) return (?:it|that card|them|those cards) to the battlefield( tapped)? under (its owner's|their owners?'?s?|your) control( with a \+1/\+1 counter on it)?( at the beginning of the next end step)?\.$"#)
    static let altCost = Rx(#"^(if it's not your turn, )?you may (.+?) rather than pay ~'s mana cost\.$"#)
    static let exileFromHand = Rx(#"^exile (a|an|one|two|three) (white|blue|black|red|green) cards? from your hand$"#)
    static let artifactToken = Rx("creates? (\(numberPattern)) (?:tapped )?(clue|food|blood) tokens?")
    static let investigate = Rx(#"(?:^|, |then |\. |and )investigates?(?: (twice|three times))?"#)
    static let treasure = Rx("creates? (\(numberPattern)) (?:tapped )?treasure tokens?")
    static let searchLand = Rx(
        "search your library for (?:(up to )?(\(numberPattern)) )?(?:basic |snow )?"
            + "(?:land|forest|plains|island|swamp|mountain|gate|desert|cave)"
    )
    static let search = Rx(#"search your library for (?:a|an|up to (?:one|two|three)|two|three) ([^.,]*?)cards?"#)
    static let landFromHand = Rx("put (?:(up to )?(\(numberPattern)) )?land cards? from your hand onto the battlefield")
    static let extraLand = Rx(#"(?:you may )?play (an|one|two|three) additional lands? on each of your turns"#)
    static let plusCounters = Rx(
        "put (\(numberPattern)) \\+1/\\+1 counters? on "
            + "(target creature|each (?:other )?(?:[a-z]+ )?creature you control|each (?:other )?[a-z]+ you control|~|it|that creature|"
            + "up to (?:one|two) target creatures?|another target creature|each of up to (?:one|two|three) target creatures)"
    )
    static let enterCounters = Rx("enters with (\(numberPattern)) \\+1/\\+1 counters? on it")
    static let raise = Rx(
        #"return (?:up to (?:one|two|three) )?(?:another )?target ((?:[^.]*? )?)cards?( with [^.]*?)? from (your|a|any) graveyard to (your hand|the battlefield|its owner's hand)( tapped)?"#
    )
    static let graveyardMaxValue = Rx(#"^with mana value (\d+) or less$"#)
    static let graveyardMaxPower = Rx(#"^with power (\d+) or less$"#)
    static let reanimate = Rx(#"put target ([^.]*?) card( with [^.]*?)? from (your|a|any) graveyard onto the battlefield( tapped)?"#)
    static let millSelf = Rx("(?:^|, |then |\\. )(?:you )?mill (\(numberPattern)) cards?")
    static let scry = Rx(#"(?:^|, |then |\. |and )(scry|surveil) (\d+)"#)
    static let harmless = Rx(#"^(?:partner(?: with [^.]+)?|partner—[^.]+|choose a background|friends forever|doctor's companion|companion — [^.]+|~ can be your commander|a deck can have any number of cards named ~|(?:you may )?look at the top card of your library any time|play with the top card of your library revealed|(?:then )?shuffle(?: your library)?|(?:then )?(?:that player|its owner|their owners?|each player) shuffles?(?: (?:their|its|your) library)?)$"#)
    static let mill = Rx("(target player|target opponent|each opponent|each player|that player) mills? (\(numberPattern)|\\w+) cards?")
    static let dig = Rx("put (\(numberPattern)) (?:of them|of those cards|cards from among them) into your hand")
    static let minusCounters = Rx("put (\(numberPattern)) -1/-1 counters? on (target creature|each creature[^.]*|each other creature[^.]*)")
    static let castFromTop = Rx(#"^cast ([a-z ,]+?) spells(?: with power (\d+) or greater)? from the top of your library\.?$"#)
    static let copySpell = Rx(
        #"copy (target (?:instant or sorcery |instant |sorcery )?spell( you control| an opponent controls)?(?: with mana value \d+ or less)?|that spell(?: or ability)?)( twice)?"#
    )
    static let godDevotion = Rx(#"^as long as your devotion to (white|blue|black|red|green)(?: and (white|blue|black|red|green))? is less than (\w+), ~ isn't a creature\.?$"#)
    static let suspend = Rx(#"^suspend (\d+)—((?:\{[^}]+\})+)"#)
    static let kicker = Rx(#"^kicker ((?:\{[^}]+\})+)$"#)
    static let mutate = Rx(#"^mutate ((?:\{[^}]+\})+)\.?$"#)
    static let morph = Rx(#"^(morph|megamorph|disguise) ((?:\{[^}]+\})+)\.?$"#)
    static let manifest = Rx("(manifest dread|manifests?|cloaks?) (?:the top (?:(\(numberPattern)) )?cards? of (?:your|their) library|(twice))?")
    static let voteWill = Rx(
        #"each player votes for ([a-z' ]+?) or ([a-z' ]+?)\. if \1 gets more votes, (.+?)\. if \2 gets more votes or the vote is tied, (.+?)(?:\.|$)"#
    )
    static let voteDilemma = Rx(#"each player votes for ([a-z' ]+?) or ([a-z' ]+?)\. for each \1 vote, (.+?)\. for each \2 vote, (.+?)(?:\.|$)"#)
    static let energyCost = Rx("^pay (?:((?:\\{e\\})+)|(\(numberPattern)) \\{e\\})$")
    static let classLevel = Rx(#"^((?:\{[^}]+\})+): level (\d+)$"#)
    static let levelBand = Rx(#"^level (\d+)(?:-\d+|\+)$"#)
    static let bandStats = Rx(#"^(\d+)/(\d+)$"#)
    static let levelUp = Rx(#"^level up ((?:\{[^}]+\})+)$"#)
    static let becomesLevel = Rx(#"^when ~ becomes level (\d+), (.*)$"#)
    static let transformSelf = Rx(#"^(?:transform ~|exile ~, then return (?:him|her|it) to the battlefield transformed under (?:his|her|its) owner's control)\.?$"#)
    static let emblem = Rx(#"(you get|target opponent gets|each opponent gets|target player gets) an emblem with ((?:"[^"]*"(?: and )?)+)\.?"#)
    static let diceRow = Rx(#"^(\d+)(?:—(\d+))? \| (.*)$"#)
    static let rollDie = Rx(#"roll a d(\d+)\.?$"#)
    static let limitControls = Rx("^you control (\(numberPattern)|a|an|no) (?:or more )?([a-z ,/-]+?)$")
    static let limitPower = Rx(#"^creatures you control have total power (\d+) or greater$"#)
    static let limitOpponentDamage = Rx(#"^an opponent was dealt (\w+) or more damage this turn$"#)
    static let limitAttackedWith = Rx(#"^you attacked with (\w+) or more creatures this turn$"#)
    static let hideaway = Rx(#"^hideaway (\d+)$"#)
    static let condOpponentControls = Rx(#"^an opponent controls (\w+) or more ([a-z ,/-]+?)$"#)
    static let condGraveyard = Rx(#"^there are (\w+) or more ([a-z/ ]*?) ?cards in your graveyard$"#)
    static let condOpponentGraveyard = Rx(#"^an opponent has (\w+) or more cards in their graveyard$"#)
    static let condGraveyardTypes = Rx(#"^there are (\w+) or more card types among cards in your graveyard$"#)
    static let condLife = Rx(#"^you have (\w+) or more life$"#)
    static let condLifeAbove = Rx(#"^you have at least (\w+) life more than your starting life total$"#)
    static let condOpponentLife = Rx(#"^an opponent has (\w+) or less life$"#)
    static let condSpellsCast = Rx(#"^you've cast (\w+) or more spells this turn$"#)
    static let condSameName = Rx(#"^you control (\w+) or more lands with the same name$"#)
    static let conditional = Rx(#"^(?:[a-z' ]{2,30} — )?if ([^,]+), (.+)$"#)
    static let playHidden = Rx(#"^(?:you may )?play the exiled card without paying its mana cost(?: if (.+?))?\.?$"#)
    static let explore = Rx(#"(~|it|target creature you control) explores"#)
    static let connive = Rx(#"(~|it|target creature you control) connives(?: (\d+|x))?"#)
    static let discover = Rx(#"discover (\d+)"#)
    static let monstrosity = Rx(#"^(monstrosity|adapt) (x|\d+)(, where x is)?"#)
    static let energyGain = Rx("you get (?:((?:\\{e\\})+)|(\(numberPattern)) \\{e\\})")
    // Pojmenované žetony (CR 122): jméno je jedno slovo („charge“, „quest“, „shield“), ne +1/+1.
    static let enterNamed = Rx("^~ enters with (\(numberPattern)) ([a-z]+) counters? on it\\.?$")
    static let namedScaling = Rx(#"^~ gets \+1/\+1 for each ([a-z]+) counter on it\.?$"#)
    static let namedCost = Rx("^remove (\(numberPattern)) ([a-z]+) counters? from ~( and sacrifice it)?$")
    static let namedPut = Rx("put (\(numberPattern)) ([a-z]+) counters? on (~|it|target creature you control|target creature)(?:\\.|$| )")
    static let graveyardKeyword = Rx(#"^(unearth|embalm|eternalize|encore|scavenge) ((?:\{[^}]+\})+)\.?$"#)
    static let graveyardExile = Rx(#"^((?:\{[^}]+\})+), exile ~ from your graveyard: (.+)$"#)
    static let graveyardReturn = Rx(#"^((?:\{[^}]+\})+): return ~ from your graveyard to (your hand|the battlefield)(?: tapped)?\.?(?: activate only as a sorcery\.)?$"#)
    static let impulse = Rx("exile the top (?:(\(numberPattern)) )?cards? of your library")
    static let power = Rx(#"power (\d+) or (greater|less)"#)
    static let manaValue = Rx(#"mana value (\d+) or less"#)
    static let costReduction = Rx(
        #"^([a-z ]*?)spells? you cast( from anywhere other than your hand)? cost \{(\d)\} less to cast\.?$"#
    )
    static let clone = Rx(
        #"^(?:have )?~ enter as a copy of (any creature|a creature an opponent controls|a creature you control|any artifact or creature|any artifact)\b"#
    )
    static let groupDamage = Rx(#"^whenever one or more ([a-z]+(?: creatures)?) you control deal combat damage to (?:a player|an opponent|one or more)"#)
    static let selfPump = Rx(#"(?:^|, )~ gets ([+-](?:\d+|x))/([+-](?:\d+|x))(?: and gains ([^.]*?))? until end of turn"#)
    static let selfGains = Rx(#"(?:^|, |\. )~ gains ([a-z, ]+?) until end of turn\.?$"#)
    static let selfUnblockable = Rx(#"(?:^|, |\. )~ can't be blocked this turn\.?$"#)
    static let regenerateSelf = Rx(#"^regenerate ~\.?$"#)
    static let aloneBonus = Rx(#"^that creature gets \+(\d+)/\+(\d+)(?: and gains ([^.]*?))? until end of turn\.?$"#)
    static let toxic = Rx(#"(?:^|, )toxic (\d+)"#)
    static let annihilator = Rx(#"(?:^|, )annihilator (\d+)"#)
    static let cycling = Rx(#"^([a-z ]*?)cycling ((?:\{[^}]+\})+)"#)
    static let flashback = Rx(#"^flashback ((?:\{[^}]+\})+)$"#)
    static let wardAnthem = Rx(#"^(other )?([a-z, ]*?)(?:creatures )?you control have ward \{(\d+)\}\.?$"#)
    static let sacrificeHead = Rx(#"^whenever (you|a player|an opponent) sacrifices? (another |an? |one or more )(other )?([a-z\- ]+?)$"#)
    static let graveyardGrant = Rx(#"^as long as ~ is in your graveyard(?: and you control an? ([a-z]+))?, creatures you control have ([a-z, ]+)\.$"#)
    static let graveyardEnterCounter = Rx(#"^as long as ~ is in your graveyard, each ([a-z]+) creature you control enters with an additional \+1/\+1 counter on it\.$"#)
    static let payThen = Rx(#"(?:^|, )you may pay ((?:\{[^}]+\})+)\. if you do, ([^.]+\.)$"#)
    static let tribalLord = Rx(#"^(other )?([a-z]+s) you control (?=get|have)"#)
    static let selfBonus = Rx(#"^~ gets \+(\d+)/\+(\d+)\.?$"#)
    static let lifeAboveStart = Rx(#"^as long as you have at least (\d+) life more than your starting life total, "#)
    static let minLifeSuffix = Rx(#" as long as you have (\d+) or more life\.?$"#)
    static let fabricate = Rx(#"^fabricate (\d+)$"#)
    static let tribeEnterBonus = Rx(#"^each other ([a-z]+) you control enters with an additional \+1/\+1 counter on it for each ([a-z]+) you already control\.?$"#)
    static let tribalDies = Rx(#"^whenever (?:another |an? )([a-z]+) you control dies$"#)
    static let tribalEnters = Rx(
        #"^whenever (?:~ or )?(?:another|an?|one or more(?: other)?) ([a-z]+?) (?:you control enters?|enters? under your control)$"#
    )
    static let wheelDraw = Rx("draws? (\(numberPattern)) cards")
    static let bareX = Rx(#"(?<![{/])\bx\b(?![}/])"#)
    static let firebreathing = Rx(#"^((?:\{[^}]+\})+): ~ gets \+(\d)/\+0 until end of turn\.?$"#)
    /// „Enchanted creature is a Treefolk with base power and toughness 0/4 and loses all abilities“ (Lignify),
    /// „… loses all abilities and is a green Elk creature with base power and toughness 3/3“ (Kenrith's Transformation),
    /// „Equipped creature has base power and toughness 10/10“ (Belt of Giant Strength).
    static let attachBase = Rx(
        #"^(enchanted|equipped) creature (loses all abilities and )?(?:is an? [a-z ]+? with base power and toughness|has base power and toughness) (\d+)/(\d+)(?:,? and has ([a-z ]+?))?(,? and (?:it )?loses all (?:other )?abilities)?\.?$"#
    )
    static let attachImprison = Rx(#"^enchanted (?:permanent|creature) is a colorless land with "\{t\}: add \{c\}" and loses all other card types and abilities\.?$"#)
    static let watchHead = Rx(
        #"^whenever (~ or )?(another|an?|one or more) (other )?([a-z\- ]+?) (?:(you control|an opponent controls|your opponents control|you don't control) )?(?:with (mana value (\d+) or greater|a \+1/\+1 counter on it) )?(enters|enter|dies|die|attacks|attack|becomes tapped|become tapped|leaves the battlefield|leave the battlefield|is put into a graveyard from the battlefield|are put into a graveyard from the battlefield)(?: under (your|an opponent's) control)?$"#
    )
    static let lifeCost = Rx(#"^pay (\d+) life$"#)
    static let counterCost = Rx(#"^remove (an?|one|two|three|\d+) \+1/\+1 counters? from ~$"#)
    static let additionalCost = Rx(#"^as an additional cost to cast ~, ([^.]+)\.$"#)
    static let anyCost = Rx(#"^([^:"]{1,90}): (.+)$"#)
    static let sacrificeCost = Rx(#"^sacrifice (?:(an?|one|two|three|four|five|\d+) )?(another |other )?([a-z\- ]+)$"#)
    static let tapCost = Rx(#"^tap (an?|one|two|three|four|five|\d+) (?:other )?untapped ([a-z\- ]+?)(?: you control)?$"#)
    static let activatedCost = Rx(#"^((?:\{[^}]+\}|, |sacrifice ~|pay \d+ life)+): (.+)$"#)
    static let loyaltyAbility = Rx(#"^\[?([+−-]?\d+)\]?: (.+)$"#)
    static let chapter = Rx(#"^((?:i|ii|iii|iv|v|vi)(?:, (?:i|ii|iii|iv|v|vi))*) — (.+)$"#)
    static let equip = Rx(#"^equip (\{[^—]*\})"#)
    static let attachStat = Rx(#"(?:equipped|enchanted) creature gets ([+-])(\d+)/([+-])(\d+)(?: and has ([^.]*))?"#)
    static let attachHas = Rx(#"(?:equipped|enchanted) creature has ([^.]*)"#)
    static let temporaryTokens = Rx(#"^(create [^.]+? tokens?(?: with [a-z ]+)?)\.( (?:they gain|it gains) haste\.)? sacrifice (?:them|it|that token|those tokens) at the beginning of the next end step\.$"#)
    static let attachUnblockable = Rx(#"^(?:enchanted|equipped) creature can't be blocked(?: and has ([a-z ]+?))?\.?$"#)
    static let condHand = Rx(#"^you have (\w+) or (more|fewer) cards in hand$"#)
    static let castCounterCap = Rx(#"^if ~ has fewer than (\w+) \+1/\+1 counters on it, "#)
    static let castTrigger = Rx(#"^whenever you cast (?:or copy )?(?:a |an |your (?:first|second) )?(.*?)spells?[^,]*, (.+)$"#)
    static let trigger = Rx(#"^(when|whenever|at) ([^,]+), (.+)$"#)
    static let addMana = Rx(#"\badd (one|two|three|four|five|x|\d+) mana (?:of any (?:one )?color|in any combination of colors)\.?$"#)
    static let grantMana = Rx(
        #"^(other )?(?:each |all )?([a-z]+ )?creatures? you control (with a counter on it )?(?:have|has) (?:([a-z, ]+) and )?"\{t\}: add (\{[wubrgc]\}|one mana of any color)\."\.?$"#
    )
}

private let colorWords: Set<String> = ["white", "blue", "black", "red", "green", "colorless", "and", "artifact", "enchantment", "legendary", "snow"]

/// Typy permanentů, na které věta míří („artifact or enchantment“, „nonland permanent“).
func permFilter(_ text: String) -> PermFilter? {
    var types: CardTypes = []
    if text.contains("permanent") {
        types = .permanents
        if text.contains("nonland") { types.remove(.land) }
        if text.contains("noncreature") { types.remove(.creature) }
        if text.contains("nonartifact") { types.remove(.artifact) }
    } else {
        if text.contains("creature") && !text.contains("noncreature") { types.insert(.creature) }
        if text.contains("artifact") || text.contains("equipment") || text.contains("vehicle") { types.insert(.artifact) }
        if text.contains("enchantment") || text.contains("aura") { types.insert(.enchantment) }
        if text.contains("planeswalker") { types.insert(.planeswalker) }
        if containsWord(text, "land") || containsWord(text, "lands") { types.insert(.land) }
        if text.contains("battle") && !text.contains("battlefield") { types.insert(.battle) }
    }
    guard !types.isEmpty else { return nil }
    var filter = PermFilter(types: types)
    if text.contains("with no counters on it") { filter.noCounters = true }
    // Každé slovo musí engine znát: neznámé omezení („non-Vampire“ bez podpory, „that was dealt damage“) se nesmí ztratit.
    let colorBits: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    var rest = text
    for phrase in ["an opponent controls", "your opponents control", "you don't control", "you control", "target player controls",
                   "target opponent controls", "with no counters on it", "with mana value", "or less", "or greater", "with power", "without flying", "with flying"] {
        rest = rest.replacingOccurrences(of: phrase, with: " ")
    }
    let known: Set<String> = [
        "target", "targets", "creature", "creatures", "permanent", "permanents", "artifact", "artifacts", "enchantment", "enchantments",
        "land", "lands", "planeswalker", "planeswalkers", "battle", "battles", "equipment", "aura", "auras", "vehicle", "vehicles",
        "a", "an", "one", "two", "three", "up", "to", "each", "all", "other", "another", "or", "and", "and/or", "tapped",
        "attacking", "blocking", "nonland", "noncreature", "nonartifact", "nonenchantment", "nonplaneswalker", "x", "of", "the",
        "nonlegendary", "legendary", "nontoken", "token", "tokens", "untapped", "nonbasic", "multicolored", "monocolored",
    ]
    for raw in rest.split(whereSeparator: { $0 == " " || $0 == "," }) {
        let word = String(raw)
        if known.contains(word) || Int(word) != nil { continue }
        if let bit = colorBits[word] { filter.colors |= bit; continue }
        if word.hasPrefix("non"), let bit = colorBits[String(word.dropFirst(3))] { filter.excludedColors |= bit; continue }
        if word.hasPrefix("non-") { filter.excludedSubtypes.append(String(word.dropFirst(4))); continue }
        return nil
    }
    if !text.contains("permanent") {
        if text.contains("nonartifact") { filter.excludedTypes.insert(.artifact) }
        if text.contains("nonenchantment") { filter.excludedTypes.insert(.enchantment) }
    }
    if text.contains("untapped") { return nil }
    filter.nonlegendary = text.contains("nonlegendary")
    filter.legendaryOnly = containsWord(text, "legendary")
    filter.nontoken = text.contains("nontoken")
    filter.nonbasic = text.contains("nonbasic")
    filter.multicolored = text.contains("multicolored")
    filter.monocolored = text.contains("monocolored")
    filter.tokenOnly = containsWord(text, "token") || containsWord(text, "tokens")
    filter.flyingOnly = text.contains("with flying")
    filter.noFlying = text.contains("without flying")
    filter.tappedOnly = containsWord(text, "tapped") || text.contains("attacking") || text.contains("blocking")
    if let match = Patterns.power.first(text), let value = Int(match[1]) {
        if match[2] == "greater" { filter.minPower = value } else { filter.maxPower = value }
    }
    if let match = Patterns.manaValue.first(text) { filter.maxValue = Int(match[1]) }
    return filter
}

/// Typy karet v knihovně nebo hřbitově („creature card“, „instant or sorcery card“; „card“ = jakákoli).
/// Karta ve hřbitově podle popisu („creature“, „goblin“, „noncreature, nonland permanent“, „basic land“) a omezení
/// za „with“ („mana value 3 or less“, „power 2 or less“, „flying“). `nil` = popis obsahuje něco, co výběr neověří.
/// Vrací typ karty (prázdný = jakákoli) a filtr na zbytek (`nil` = bez dalšího omezení).
func graveyardFilter(_ phrase: String, with clause: String) -> (CardTypes, PermanentFilter?)? {
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "planeswalker": .planeswalker,
        "instant": .instant, "sorcery": .sorcery, "land": .land, "permanent": .permanents,
    ]
    let excluded: [String: CardTypes] = [
        "noncreature": .creature, "nonland": .land, "nonartifact": .artifact, "nonenchantment": .enchantment,
    ]
    var types: CardTypes = []
    var filter = PermanentFilter()
    var restricted = false
    let words = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    let any = words.contains("or") || words.contains("and/or")
    for word in words where word != "or" && word != "and/or" {
        if let type = typeWords[word] {
            types.formUnion(type)
        } else if let type = excluded[word] {
            filter.excludedTypes.formUnion(type)
        } else if word == "legendary" {
            filter.legendary = true
        } else if word == "nonlegendary" {
            filter.nonlegendary = true
        } else if word == "basic" {
            filter.basic = true
        } else if let color = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][word] {
            filter.colors |= ManaBit.mask([color])
        } else if word.hasPrefix("non-"), word.count > 5, word.dropFirst(4).allSatisfy(\.isLetter) {
            filter.excludedSubtypes.append(String(word.dropFirst(4)))
        } else if word.count > 2, word.allSatisfy(\.isLetter), !word.hasPrefix("non"), !graveyardAdjectives.contains(word) {
            filter.subtypes.append(word)
        } else {
            return nil
        }
        if typeWords[word] == nil { restricted = true }
    }
    // „X or Y“ s dalším omezením („artifact or non-aura enchantment“) by platilo jen pro část: takový popis nečteme.
    if any && (filter.legendary || filter.nonlegendary || filter.basic || filter.colors != 0 || !filter.excludedTypes.isEmpty
        || !filter.excludedSubtypes.isEmpty) {
        return nil
    }
    // Podtyp spolu s typem bez „or“ („dragon creature“) musí platit obojí; víc podtypů bez „or“ nečteme.
    if !any && filter.subtypes.count > 1 { return nil }
    filter.any = any
    let with = clause.trimmingCharacters(in: .whitespaces)
    if !with.isEmpty {
        restricted = true
        if let match = Patterns.graveyardMaxValue.first(with) {
            filter.maxValue = Int(match[1])
        } else if let match = Patterns.graveyardMaxPower.first(with) {
            filter.maxPower = Int(match[1])
        } else {
            let keywords = Abilities.parse(String(with.dropFirst("with ".count)))
            guard with.hasPrefix("with "), !keywords.isEmpty, Abilities.names.contains(where: { with == "with " + $0.0 }) else { return nil }
            filter.keywords = keywords
        }
    }
    // S „or“ mezi typem a podtypem („creature or vehicle“) rozhoduje filtr; typ karty se pak nezužuje.
    if any && !filter.subtypes.isEmpty {
        filter.types = types
        return ([], filter)
    }
    return (types, restricted ? filter : nil)
}

/// Slova v popisu karty ve hřbitově, která nejsou podtyp a výběr je neověří.
private let graveyardAdjectives: Set<String> = [
    "card", "cards", "colorless", "multicolored", "monocolored", "snow", "historic",
    "token", "other", "another", "target", "your", "the", "and", "with", "that", "named", "chosen", "type",
]

func cardTypes(_ text: String) -> CardTypes {
    var types: CardTypes = []
    if text.contains("permanent") { types.formUnion(.permanents) }
    if text.contains("creature") { types.insert(.creature) }
    if text.contains("artifact") || text.contains("equipment") { types.insert(.artifact) }
    if text.contains("enchantment") || text.contains("aura") { types.insert(.enchantment) }
    if text.contains("planeswalker") { types.insert(.planeswalker) }
    if text.contains("instant") { types.insert(.instant) }
    if text.contains("sorcery") { types.insert(.sorcery) }
    if containsWord(text, "land") { types.insert(.land) }
    return types
}

private func mine(_ text: String) -> Bool {
    text.contains("you control") && !text.contains("you don't control")
}

private func oneSided(_ text: String) -> Bool {
    text.contains("you don't control") || text.contains("opponents control") || text.contains("opponent controls")
}

/// Efekty z jedné věty nebo odstavce (malými písmeny, jméno karty jako „~“).
func parseEffects(_ text: String) -> [Effect] {
    switch text {
    case "~ deals damage to target creature equal to the total number of instant and sorcery cards you own in exile and in your graveyard.":
        return [.damage(.count(.graveyard(creaturesOnly: false, spellsOnly: true, all: false)), .creature(PermFilter(types: .creature)))]
    case "you may tap or untap target permanent, then you may tap or untap another target permanent.", "tap or untap target permanent, then tap or untap another target permanent.":
        return [.tapDown(2, stun: false)]
    case "~ deals x damage divided as you choose among up to two target creatures and/or planeswalkers. if x is 6 or more, ~ deals twice x damage divided as you choose among them instead.":
        return [.damage(.x, .creature(PermFilter(types: [.creature, .planeswalker])))]
    default: break
    }
    if text == "choose odd or even. exile each creature with mana value of the chosen quality." { return [.exileByParity] }
    if ["copy it. you may choose new targets for the copy.", "copy it. choose new targets for the copy.", "copy it."].contains(text) { return [.copySpell(1, own: true)] }
    if let themed = themeEffects(text) { return themed }
    if let protection = protectionEffects(text) { return protection }
    // Emblém (CR 114): text v uvozovkách patří emblému, ne této schopnosti.
    if text.contains("an emblem with"), let match = Patterns.emblem.first(text), let range = text.range(of: match[0]) {
        let rest = text.replacingCharacters(in: range, with: "").trimmingCharacters(in: .whitespaces)
        let abilities = match[2].components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let body = abilities.joined(separator: "\n").replacingOccurrences(of: "this emblem", with: "~")
        var effects = rest.isEmpty ? [] : parseEffects(rest)
        if EngineCard.emblem(body) != nil { effects.append(.emblem(body, opponents: match[1].contains("opponent"))) }
        return effects
    }
    // „You may pay {2}. If you do, …“: platba je volitelná, efekty až po ní.
    // „Create two 1/1 … tokens. They gain haste. Sacrifice them at the beginning of the next end step.“
    if let match = Patterns.temporaryTokens.first(text) {
        let haste: Abilities = match[2].isEmpty ? [] : .haste
        let created = parseEffects(match[1] + ".").map { effect -> Effect in
            guard case .tokens(let amount, let power, let toughness, let keywords, let subtype) = effect else { return effect }
            return .tokens(amount, power: power, toughness: toughness, keywords: keywords.union(haste), subtype: subtype)
        }
        guard created.contains(where: { if case .tokens = $0 { true } else { false } }) else { return [] }
        return created + [.sacrificeNewTokensAtEnd]
    }
    if let match = Patterns.payThen.first(text) {
        let inner = parseEffects(match[2])
        return inner.isEmpty ? [] : [.payThen(EngineCost(match[1]), inner)]
    }
    if let match = Patterns.flicker.first(text) {
        var flicker = Flicker(delayed: !match[7].isEmpty, tapped: !match[4].isEmpty, counter: !match[6].isEmpty, yourControl: match[5] == "your")
        if match[1] != "~" && match[1] != "it" {
            let what = match[3].replacingOccurrences(of: "you control", with: "").trimmingCharacters(in: .whitespaces)
            guard let filter = permFilter(what) else { return [] }
            flicker.filter = filter
            flicker.own = match[3].contains("you control")
            flicker.count = match[1].contains("up to two") ? 2 : 1
        }
        return [.flicker(flicker)]
    }
    let selfOnly = text.components(separatedBy: ", ").last ?? text
    if selfOnly == "sacrifice ~." || text == "sacrifice ~." { return [.sacrificeSelf] }
    if selfOnly == "return ~ to its owner's hand." || text == "return ~ to its owner's hand." { return [.bounceSelf] }
    // Házení mincí a tajné volby engine nehraje (Fiery Gambit, Prisoner's Dilemma).
    if text.contains("flip a coin") || text.contains("secretly chooses") { return [] }
    // „Metalcraft — if you control three or more artifacts, draw two cards.“: efekty jen, když podmínka platí.
    if !text.contains("instead"), !text.dropLast().contains(". "), let match = Patterns.conditional.first(text),
       let condition = activationCondition(match[1]) {
        let inner = parseEffects(match[2])
        if !inner.isEmpty { return [.conditional(condition, inner)] }
    }
    // „If seven or more creatures died this turn, instead …“: silnější varianta téhož efektu, ne efekt navíc.
    let sentences = text.components(separatedBy: ". ")
    let kept = sentences.filter { !($0.hasPrefix("if ") && $0.contains("instead")) }
    if kept.count < sentences.count && !kept.isEmpty {
        return readEffects(kept.joined(separator: ". "))
    }
    return readEffects(text)
}

private func readEffects(_ text: String) -> [Effect] {
    var effects: [Effect] = []
    // Angel of Serenity: „creatures from the battlefield and/or creature cards from graveyards“ = bytosti na bojišti.
    let text = text.replacingOccurrences(of: "creatures from the battlefield and/or creature cards from graveyards", with: "creatures")
        // „Non-Angel, non-Demon creature“: výčet výjimek drží pohromadě (čárka by jinak ukončila cíl).
        .replacingOccurrences(of: ", non-", with: " non-")
    // Rozděleno na menší funkce kvůli velikosti rámce zásobníku v Debug buildu (viz `read`).
    if let result = readEffectsStage1(text, &effects) { return result }
    if let result = readEffectsStage2(text, &effects) { return result }
    if let result = readEffectsStage3(text, &effects) { return result }
    if let result = readEffectsStage4(text, &effects) { return result }
    if let result = readEffectsStage5(text, &effects) { return result }
    return readEffectsStage6(text, &effects)
}

@inline(never)
private func readEffectsStage1(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // Hlasování (CR 701.38): celá věta je jedna akce, části se nečtou zvlášť.
    if text.contains("votes for"), let vote = readVote(text) { return [vote] }

    if text.contains("destroy") || text.contains("exile") {
        if let match = Patterns.destroyAll.first(text) {
            // „Destroy all creatures, then …“: jen část před čárkou.
            let what = match[2].components(separatedBy: ", then")[0]
            // Volené, hlasované nebo podmíněné hromadné ničení (Council's Judgment, Steel Hellkite, Blast Zone) není wipe.
            let chosen = ["chosen", "votes", "unless", "dealt", "controlled by", "equal to", "mana value x"].contains { what.contains($0) }
            if !what.contains("card"), !what.contains("spell"), !mine(what), !chosen, let filter = permFilter(what),
               !(what.contains("mana value") && filter.maxValue == nil) {
                effects.append(.destroyAll(filter, exile: match[1] == "exile", oneSided: oneSided(what)))
            }
        }
        for match in Patterns.destroyTarget.all(text) {
            var what = match[3]
            // „Exile target … until ~ leaves the battlefield“ (Banishing Light, CR 610.3).
            let untilLeaves = match[1] == "exile" && what.hasSuffix(" until ~ leaves the battlefield")
            if untilLeaves { what = String(what.dropLast(" until ~ leaves the battlefield".count)) }
            guard !what.contains("card"), !what.contains("spell"), !mine(what), let filter = permFilter(what) else { continue }
            let count = match[2].isEmpty ? 1 : number(match[2].replacingOccurrences(of: "up to ", with: ""))
            if untilLeaves {
                if count == 1 { effects.append(.exileUntilLeaves(filter)) }
                continue
            }
            // „Exile target creature you control, then return it“ (flicker) není odstranění.
            if match[1] == "exile" && text.contains("return") && (text.contains("to the battlefield") || text.contains("under")) {
                continue
            }
            effects.append(.destroy(filter, exile: match[1] == "exile", count: count))
        }
    }
    if text.contains("owner's library") || text.contains("the owner of target") {
        if let match = Patterns.tuck.first(text) ?? Patterns.ownerTucks.first(text),
           !match[1].contains("card"), !mine(match[1]), let filter = permFilter(match[1]) {
            effects.append(.destroy(filter, exile: true, count: 1))
        }
    }
    if text.contains("damage") {
        if let match = Patterns.bite.first(text), match[1].contains("creature") || match[1].contains("permanent") {
            effects.append(.bite(fight: false))
        }
        for match in Patterns.damage.all(text) {
            let value = amount(match[1])
            // „…, where X is …“ je výpočet X (počítá se jinde), ne část cíle.
            let whom = match[2].components(separatedBy: ", where ")[0]
            if whom.hasPrefix("any target") || whom.contains("targets") || whom.contains("any number of") {
                effects.append(.damage(value, .any))
            } else if whom.hasPrefix("each opponent") || whom.hasPrefix("each player") || whom.hasPrefix("each other player") {
                effects.append(.damageOpponents(value))
            } else if whom.hasPrefix("each creature") || whom.hasPrefix("each other creature") || whom.hasPrefix("each attacking creature") {
                guard let filter = permFilter(whom.components(separatedBy: " and each ")[0]) else { continue }
                effects.append(.damageAllCreatures(value, filter, oneSided: oneSided(whom)))
                if whom.contains("each player") || whom.contains("each opponent") { effects.append(.damageOpponents(value)) }
            } else if whom.contains("target creature") || whom.contains("creature or planeswalker") || whom.contains("target attacking")
                        || whom.contains("target blocking") || (whom.contains("target") && whom.contains("creature")) {
                // „Target creature you control“ (na vlastní bytost) engine nehraje: věta se nečte.
                guard !mine(whom), let filter = permFilter(whom) else { continue }
                effects.append(.damage(value, .creature(filter)))
            } else if whom.hasPrefix("target player") || whom.hasPrefix("target opponent") || whom.hasPrefix("that player")
                        || whom.hasPrefix("target player or planeswalker") {
                effects.append(.damage(value, .player))
            }
        }
        effects.removeAll { $0 == .draw(.fixed(0)) }
    }
    if containsWord(text, "fights") || containsWord(text, "fight") {
        effects.append(.bite(fight: true))
    }
    return nil
}

@inline(never)
private func readEffectsStage2(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    if text.contains("until end of turn") {
        // Bile Blight: „target creature and all other creatures with the same name“ je cílené, ne plošné.
        var statText = text.replacingOccurrences(of: "target creature and all other creatures with the same name as that creature", with: "target creature")
        if text.hasPrefix("until end of turn, ") {
            // „Until end of turn, creatures you control get +1/+1 and creatures your opponents control get -1/-1“:
            // každá část zvlášť ve tvaru „… get +A/+B until end of turn“.
            let body = text.dropFirst("until end of turn, ".count).components(separatedBy: ".")[0]
            statText = body.components(separatedBy: " and creatures").enumerated().map { index, clause in
                (index == 0 ? "" : "creatures") + clause.components(separatedBy: ", where")[0] + " until end of turn"
            }.joined(separator: ". ")
        }
        let stats = Patterns.teamStat.all(statText)
        for match in stats {
            let whose = match[1]
            let grant = Abilities.parse(match[6])
            if match[2] == "-" || match[4] == "-" {
                let oneSided = whose.contains("opponents") || whose.contains("don't") || whose.contains("aren't")
                effects.append(.weakenAll(amount(match[5]), oneSided: oneSided))
            } else if whose.contains("you control") {
                effects.append(.pumpTeam(power: amount(match[3]), toughness: amount(match[5]), keywords: grant))
            }
        }
        if stats.isEmpty, let match = Patterns.targetStat.first(text) {
            if match[3] == "-" {
                effects.append(.weaken(amount(match[4])))
            } else if match[1] == "+" {
                // „Gets +X/+X …, where X is the number of creatures you control“ (Bast): X podle počtu bytostí.
                let perCreature = text.contains("where x is the number of creatures you control")
                func scaled(_ value: Amount) -> Amount { perCreature && value == .x ? .perCreature : value }
                effects.append(.pump(power: scaled(amount(match[2])), toughness: scaled(amount(match[4])), keywords: Abilities.parse(match[5])))
            }
        } else if let match = Patterns.teamGains.first(text), !Abilities.parse(match[1]).isEmpty {
            effects.append(.pumpTeam(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
        } else if let match = Patterns.targetGains.first(text), !Abilities.parse(match[1]).isEmpty {
            effects.append(.pump(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
        }
    }
    if let match = Patterns.selfPump.first(text) {
        func signed(_ text: String) -> Amount {
            let value = amount(String(text.dropFirst()))
            guard text.hasPrefix("-") else { return value }
            if case .fixed(let n) = value { return .fixed(-n) }
            return .fixed(0)
        }
        // „-X“ engine neumí: taková věta se nečte.
        if !(match[1] == "-x" || match[2] == "-x") {
            effects.append(.pumpSelf(power: signed(match[1]), toughness: signed(match[2]), keywords: Abilities.parse(match[3])))
        }
    } else if let match = Patterns.selfGains.first(text), !Abilities.parse(match[1]).isEmpty {
        effects.append(.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: Abilities.parse(match[1])))
    } else if Patterns.selfUnblockable.matches(text) {
        effects.append(.pumpSelf(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable))
    } else if Patterns.regenerateSelf.matches(text) {
        effects.append(.regenerateSelf)
    } else if text.hasPrefix("when ~ dies, put it on the bottom of its owner's library") {
        effects.append(.tuckSelf)
    }
    if text.contains("target creature can't be blocked this turn") || text.contains("target creature you control can't be blocked this turn") {
        effects.append(.pump(power: .fixed(0), toughness: .fixed(0), keywords: .unblockable))
    }
    if text.contains("of your library") && text.contains("into your hand") && !text.contains("search") && !text.contains("draw") {
        // „Look at the top N cards, put K of them into your hand“ jako líznutí K karet.
        if let match = Patterns.dig.first(text) {
            effects.append(.draw(.fixed(number(match[1]))))
        } else if text.contains("pile into your hand") {
            effects.append(.draw(.fixed(3)))
        } else if text.contains("top") {
            effects.append(.draw(.fixed(1)))
        }
    }
    if text.contains("owner's hand") || text.contains("owners' hand") {
        let text = text.replacingOccurrences(of: "owners' hand", with: "owner's hand")
        for match in Patterns.bounce.all(text) where !match[2].contains("card") && !mine(match[2]) {
            guard let filter = permFilter(match[2]) else { continue }
            let count = match[1].isEmpty ? 1 : number(match[1].replacingOccurrences(of: "up to ", with: ""))
            for _ in 0..<min(count, 6) { effects.append(.bounce(filter)) }
        }
        if let match = Patterns.bounceAll.first(text), !match[1].contains("card"), !mine(match[1]), let filter = permFilter(match[1]) {
            effects.append(.bounceAll(filter, oneSided: oneSided(match[1])))
        }
    }
    if text.contains("sacrifices"), let match = Patterns.edict.first(text), match[3].contains("creature") {
        effects.append(.edict(number(match[2])))
    }
    if text.contains("gain control of"), text.contains("target"), !text.contains("until end of turn"),
       let match = Patterns.steal.first(text), let filter = permFilter(match[1]) {
        effects.append(.steal(filter))
    }
    return nil
}

@inline(never)
private func readEffectsStage3(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // „Discard your hand. If you do, draw four cards“ (Sauron) a „discard your hand, then draw …“: nová ruka.
    let wheelWords = ["each player discards their hand", "each player may discard their hand", "each player shuffles their hand"]
    if wheelWords.contains(where: text.contains), let match = Patterns.wheelDraw.first(text) {
        effects.append(.wheel(number(match[1])))
        return effects
    }
    let newHand = text.contains("discard your hand") ? Patterns.draw.first(text) : nil
    if let newHand {
        effects.append(.newHand(amount(newHand[2]), optional: text.contains("if you do")))
    }
    if text.contains("draw"), newHand == nil, let match = Patterns.sharedDraw.first(text) {
        // „You and target opponent each draw three cards“: líznu já i jeden soupeř (karty pro soupeře AI bere jako cenu).
        let value: Amount = match[1] == "that many" ? .fixed(2) : amount(match[1])
        effects.append(.draw(value))
        effects.append(.opponentDraws(value))
    } else if text.contains("draw"), newHand == nil {
        for match in Patterns.draw.all(text) {
            var value: Amount = match[2] == "that many" ? .fixed(2) : amount(match[2])
            if text.contains("card for each creature you control") { value = .perCreature }
            switch match[1] {
            case "", "you ", "target player ": effects.append(.draw(value))
            case "each player ": effects.append(.eachPlayerDraws(value))
            default: break
            }
        }
        if text.contains("draw cards equal to") || text.contains("draws cards equal to") { effects.append(.draw(.fixed(2))) }
    }
    if text.contains("discard") {
        if let match = Patterns.opponentsDiscard.first(text) {
            effects.append(.opponentsDiscard(match[1] == "their hand" ? 7 : number(match[1])))
        } else if let match = Patterns.selfDiscard.first(text) {
            effects.append(.discardSelf(number(match[1])))
        }
    }
    if text.contains("life") {
        if let match = Patterns.opponentsLose.first(text) { effects.append(.loseLifeOpponents(amount(match[1]))) }
        if let match = Patterns.targetLoses.first(text) { effects.append(.loseLifeTarget(amount(match[1]))) }
        if let match = Patterns.gain.first(text) {
            effects.append(.gainLife(amount(match[1])))
        } else if text.contains("you gain life equal to") || text.contains("you gain that much life") {
            effects.append(.gainLife(.fixed(3)))
        }
        if let match = Patterns.selfLoses.first(text) { effects.append(.loseLifeSelf(number(match[1]))) }
    }
    return nil
}

@inline(never)
private func readEffectsStage4(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    if text.contains("token") {
        let perOpponent = text.contains("tokens equal to the number of opponents you have")
        let tokenText = perOpponent ? text.replacingOccurrences(of: "create a number of ", with: "create a ") : text
        for match in Patterns.tokens.all(tokenText) {
            let words = match[4].split(separator: " ").map(String.init).filter { !colorWords.contains($0) }
            var count = amount(match[1])
            if text.contains("for each creature you control") { count = .perCreature }
            if perOpponent { count = .opponents }
            effects.append(.tokens(
                count, power: Int(match[2]) ?? 1, toughness: Int(match[3]) ?? 1,
                keywords: Abilities.parse(match[5]), subtype: words.joined(separator: " ")
            ))
        }
        if let match = Patterns.treasure.first(text) { effects.append(.treasure(amount(match[1]))) }
        for match in Patterns.artifactToken.all(text) {
            effects.append(.artifactToken(amount(match[1]), ArtifactToken(rawValue: match[2])!))
        }
    }
    if text.contains("search your library for") {
        if let match = Patterns.searchLand.first(text) {
            let count = match[2].isEmpty ? 1 : number(match[2])
            if text.contains("onto the battlefield") {
                if text.contains("the other into your hand") || text.contains("the other in your hand") {
                    effects.append(.rampLand(count: 1, tapped: text.contains("tapped")))
                    effects.append(.landToHand(1))
                } else {
                    effects.append(.rampLand(count: min(count, 3), tapped: text.contains("tapped")))
                }
            } else if text.contains("your hand") {
                effects.append(.landToHand(min(count, 3)))
            }
        } else if let match = Patterns.search.first(text) {
            if text.contains("onto the battlefield") {
                effects.append(.tutor(cardTypes(match[1]), toBattlefield: true))
            } else if text.contains("into your hand") || text.contains("on top") {
                effects.append(.tutor(cardTypes(match[1]), toBattlefield: false))
            }
        }
    }
    if text.contains("from your hand onto the battlefield"), let match = Patterns.landFromHand.first(text) {
        effects.append(.landFromHand(match[2].isEmpty ? 1 : number(match[2])))
    }
    if text.contains("play an additional land this turn") || text.contains("play two additional lands this turn") {
        effects.append(.landFromHand(text.contains("two additional") ? 2 : 1))
    }
    if text.contains("-1/-1 counter"), let match = Patterns.minusCounters.first(text) {
        if match[2].hasPrefix("each") {
            effects.append(.weakenAll(amount(match[1]), oneSided: oneSided(match[2])))
        } else if !mine(match[2]) {
            effects.append(.weaken(amount(match[1])))
        }
    }
    if text.contains("deals damage equal to its power to any target") { effects.append(.damage(.fixed(3), .any)) }
    if text.contains("damage equal to the number of creatures you control to target creature") {
        effects.append(.damage(.perCreature, .creature(.creature)))
    }
    // Inquisition, Thoughtseize a spol.: soupeř přijde o jednu kartu.
    if text.contains("reveals their hand"), text.contains("discards that card") { effects.append(.opponentsDiscard(1)) }
    // Kopie kouzla (CR 707.10): „copy target instant or sorcery spell“, ve spouštěči při seslání „copy that spell“.
    if text.contains("copy"), let match = Patterns.copySpell.first(text) {
        effects.append(.copySpell(match[3].isEmpty ? 1 : 2, own: match[2] != " an opponent controls"))
    }
    // Pojmenované žetony: „put a quest counter on ~“, „put a shield counter on target creature“.
    if text.contains("counter"), let match = Patterns.namedPut.first(text), !["loyalty", "lore"].contains(match[2]),
       !text.contains("for each") {
        effects.append(.namedCounters(match[2], amount(match[1]), onTarget: match[3].hasPrefix("target")))
    }
    // Transform (CR 701.27): jen bezpodmínečná věta; „exile ~, then return … transformed“ zjednodušeně jako otočení.
    if text.contains("transform"), Patterns.transformSelf.matches(text) { effects.append(.transform) }
    // Prepare (CR 723.3a): jen bez podmínky „if …“, kterou engine u spouštěčů neověřuje.
    if text.contains("~ becomes prepared"), !text.contains(" if ") { effects.append(.prepare) }
    return nil
}

@inline(never)
private func readEffectsStage5(_ text: String, _ effects: inout [Effect]) -> [Effect]? {
    // Explore, connive, discover (CR 701.44, 701.50, 701.57).
    if text.contains("explores"), let match = Patterns.explore.first(text), !text.contains("whenever") {
        effects.append(.explore(onTarget: match[1].hasPrefix("target")))
    }
    if text.contains("connives"), let match = Patterns.connive.first(text), !text.contains("where x is") {
        effects.append(.connive(match[2].isEmpty ? .fixed(1) : amount(match[2]), onTarget: match[1].hasPrefix("target")))
    }
    if text.contains("discover"), let match = Patterns.discover.first(text) {
        effects.append(.discover(Int(match[1]) ?? 1))
    }
    // Monstrosity a adapt (CR 701.37, 701.46); „monstrosity X, where X is …“ bez {X} v nákladu: odhad 3.
    if let match = Patterns.monstrosity.first(text) {
        let count: Amount = match[3].isEmpty ? amount(match[2]) : .fixed(3)
        effects.append(match[1] == "adapt" ? .adapt(count) : .monstrosity(count))
    }
    // Energie (CR 107.14): „you get {e}{e}“, „you get six {e}“.
    if text.contains("{e}"), let match = Patterns.energyGain.first(text) {
        effects.append(.energy(match[1].isEmpty ? amount(match[2]) : .fixed(match[1].components(separatedBy: "{e}").count - 1)))
    }
    // Manifest, manifest dread, cloak (CR 701.40, 701.62, 701.58).
    if text.contains("manifest") || text.contains("cloak"), let match = Patterns.manifest.first(text),
       !text.contains("manifest a card from your hand"), !text.contains("number of") {
        let count: Amount = !match[3].isEmpty ? .fixed(2) : match[2].isEmpty ? .fixed(1) : amount(match[2])
        effects.append(.manifest(count, dread: match[1] == "manifest dread", cloak: match[1].hasPrefix("cloak")))
    }
    // Impulse (CR 601.3, 305.2): „exile the top N cards of your library. [until …,] you may play those cards [this turn]“.
    // „You may “ je z textu už pryč.
    if text.contains("of your library"), text.contains("play") || text.contains("cast"),
       let match = Patterns.impulse.first(text) {
        // „Where X is …“ (Dragonhawk, Worf) není X z nákladu: odhad 2.
        let count: Amount = match[1].isEmpty ? .fixed(1) : match[1] == "x" && text.contains("where x is") ? .fixed(2) : amount(match[1])
        if text.contains("cast a ") || text.contains("cast an ") || text.contains("put a land card") || text.contains("one of them")
            || text.contains("mana value") || text.contains("if it's") {
            // Z odkrytých karet jde zahrát jen jedna nebo jen některé (Herald of Amity, Epic Experiment zjednodušeně).
            effects.append(.draw(.fixed(1)))
        } else {
            let window: ImpulseWindow
            if text.contains("next turn") || text.contains("next end step") {
                window = .nextTurn
            } else if text.contains("remains exiled") || text.contains("until you exile another") {
                window = .whileExiled
            } else {
                window = .thisTurn
            }
            let spellsOnly = !text.contains("play")
            effects.append(.impulse(count, window, spellsOnly: spellsOnly, free: text.contains("without paying")))
        }
    }
    if text.contains("+1/+1 counter") {
        for match in Patterns.plusCounters.all(text) {
            let target: CounterTarget
            switch match[2] {
            case "~", "it", "that creature": target = .own
            case let whom where whom.hasPrefix("each ") && whom.hasSuffix("creature you control"): target = .team
            case let whom where whom.hasPrefix("each ") && whom.hasSuffix(" you control"):
                // „Each Wraith you control“: jen bytosti toho typu.
                let word = whom.replacingOccurrences(of: "each ", with: "").replacingOccurrences(of: "other ", with: "")
                    .replacingOccurrences(of: " you control", with: "")
                target = ["permanent", "artifact", "land"].contains(word) ? .team : .tribe(word)
            default: target = .target
            }
            effects.append(.counters(amount(match[1]), target))
        }
    }
    if text.contains("proliferate") { effects.append(.proliferate) }
    return nil
}

@inline(never)
private func readEffectsStage6(_ text: String, _ effects: inout [Effect]) -> [Effect] {
    if text.contains("graveyard") {
        if text.contains("sacrifices all creatures they control, then puts all cards they exiled this way onto the battlefield") {
            effects.append(.livingDeath)
        } else if text.contains("choose two target creature cards in your graveyard") && text.contains("return the chosen cards to the battlefield") {
            // Victimize: obětování jedné bytosti engine nepočítá.
            effects += [.raise(.creature, toBattlefield: true, anyGraveyard: false), .raise(.creature, toBattlefield: true, anyGraveyard: false)]
        } else if let match = Patterns.raise.first(text) {
            // Jen omezení, která výběr ověří (`graveyardFilter`); jinak se věta nečte.
            // Návrat „… tapped“ engine nerozliší (karta by přišla odklepnutá): taková věta se nečte.
            // „When ~ dies, return another target …“: karta sama už leží ve hřbitově a engine ji při výběru nerozliší.
            let another = text.contains("another target") && text.contains("dies")
            if let (types, filter) = graveyardFilter(match[1], with: match[2]), match[5].isEmpty, !another {
                effects.append(.raise(types, toBattlefield: match[4] == "the battlefield", anyGraveyard: match[3] != "your", filter: filter))
            }
        } else if let match = Patterns.reanimate.first(text) {
            if let (types, filter) = graveyardFilter(match[1], with: match[2]), match[4].isEmpty {
                effects.append(.raise(types, toBattlefield: true, anyGraveyard: match[3] != "your", filter: filter))
            }
        } else if text.contains("return all creature cards from your graveyard to the battlefield") {
            effects.append(.massReanimate)
        }
    }
    if text.contains("mill"), let match = Patterns.mill.first(text) {
        let amount: Amount = match[2] == "x" ? .x : .fixed(numberWords[match[2]] ?? Int(match[2]) ?? 3)
        effects.append(match[1] == "each player" ? .millEach(amount) : .mill(amount))
    } else if text.contains("mill"), let match = Patterns.millSelf.first(text) {
        effects.append(.millSelf(match[1] == "x" ? .x : .fixed(numberWords[match[1]] ?? Int(match[1]) ?? 1)))
    }
    if text.contains("investigate"), let match = Patterns.investigate.first(text) {
        effects.append(.artifactToken(.fixed(match[1] == "twice" ? 2 : match[1] == "three times" ? 3 : 1), .clue))
    }
    for match in Patterns.scry.all(text) {
        let count = Int(match[2]) ?? 1
        effects.append(match[1] == "scry" ? .scry(count) : .surveil(count))
    }
    if text.contains("exile all graveyards") { effects.append(.exileGraveyards(all: true)) }
    else if text.contains("exile target player's graveyard") || text.contains("exile target opponent's graveyard") {
        effects.append(.exileGraveyards(all: false))
    }
    if text.contains("extra turn after this one") { effects.append(.extraTurn) }
    if text.contains("you become the monarch") { effects.append(.monarch) }
    if text.contains("tap "), !text.contains("untap target"), let match = Patterns.tapTarget.first(text) {
        // „Tap target creature an opponent controls. It doesn't untap during its controller's next untap step.“
        let count = match[2] == "x" ? 2 : match[1].isEmpty ? (text.contains("target creatures") ? 2 : 1) : number(match[1])
        let stun = text.contains("doesn't untap") || text.contains("don't untap") || text.contains("stun counter")
        effects.append(.tapDown(count, stun: stun))
    } else if text.contains("tap all creatures your opponents control") || text.contains("tap all creatures target player controls") {
        effects.append(.tapDown(20, stun: text.contains("stun counter") || text.contains("don't untap")))
    }
    if text.contains("goad") {
        if text.contains("goad all creatures") || text.contains("goad each creature") || text.contains("creatures target player controls") && text.contains("goad") {
            effects.append(.goad(20))
        } else if let match = Patterns.goad.first(text) {
            effects.append(.goad(match[1].isEmpty ? 1 : number(match[1])))
        }
    }
    if text.contains("cop"), let match = Patterns.copyToken.first(text) {
        let count = match[1] == "x" ? 2 : number(match[1] == "a" ? "1" : match[1])
        effects.append(.copyToken(count, own: !match[3].isEmpty, nonland: match[2].contains("permanent")))
    }
    if text.contains("amass"), let match = Patterns.amass.first(text) {
        // „Amass Orcs 2“; starší karty „amass 2“ dělají armádu zombií.
        let kind = match[1].isEmpty || numberWords[match[1]] != nil ? "zombies" : match[1]
        effects.append(.amass(amount(match[2]), subtype: kind.hasSuffix("s") ? String(kind.dropLast()) : kind))
    }
    // „Add four mana in any combination of colors“ ve spouštěči: mana do zásoby (ne „for each counter removed“).
    if text.contains("mana"), let match = Patterns.addMana.first(text) { effects.append(.addMana(amount(match[1]))) }
    queueEffects(text, &effects)
    // Jen jako efekt, ne v hlavičce spouštěče „Whenever the Ring tempts you, …“ (jinak by se svádění zacyklilo).
    if text.replacingOccurrences(of: "whenever the ring tempts you", with: "").contains("the ring tempts you") {
        effects.append(.ringTempts)
    }
    return effects
}

/// Síla podle počtu: „~'s power and toughness are each equal to the number of lands you control“,
/// „~'s power is equal to the number of artifacts you control“, „~ gets +1/+1 for each creature card in your graveyard“.
func readScaling(_ text: String) -> Scaling? {
    if let match = Patterns.scalingEach.first(text), let count = countPhrase(match[2]) {
        return Scaling(count: count, multiplier: match[1].isEmpty ? 1 : 2)
    }
    if let match = Patterns.scalingPower.first(text), let count = countPhrase(match[1]) {
        return Scaling(count: count, toughness: text.contains("toughness is equal to that number"))
    }
    if let match = Patterns.scalingBonus.first(text), let count = countPhrase(match[3]) {
        let power = Int(match[1]) ?? 0
        let toughness = Int(match[2]) ?? 0
        guard power == toughness || power == 0 || toughness == 0, power + toughness > 0 else { return nil }
        return Scaling(count: count, multiplier: max(power, toughness), power: power > 0, toughness: toughness > 0)
    }
    return nil
}

/// Jednotné číslo podtypu („elves“ → „elf“, „faeries“ → „faerie“).
func singular(_ word: String) -> String {
    let irregular = ["elves": "elf", "dwarves": "dwarf", "wolves": "wolf", "faeries": "faerie", "zombies": "zombie", "mice": "mouse"]
    if let base = irregular[word] { return base }
    // „Plains“, „fungus“, „Octopus“, „Mongoose“…: tvar je stejný v jednotném čísle.
    if word == "plains" || word.hasSuffix("us") || word.hasSuffix("ss") { return word }
    if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
    return word.hasSuffix("s") ? String(word.dropLast()) : word
}

/// „lands you control“, „cards in your hand“, „creature card in your graveyard“, „elves you control“ …
func countPhrase(_ phrase: String) -> Count? {
    let text = phrase.trimmingCharacters(in: .whitespaces)
    switch text {
    case "lands you control", "land you control": return .lands
    case "cards in your hand", "card in your hand": return .hand
    case "creatures you control", "creature you control", "other creatures you control", "other creature you control": return .creatures
    case "creatures in your party", "creature in your party": return .party
    case "artifacts you control", "artifact you control": return .artifacts
    case "enchantments you control", "enchantment you control": return .enchantments
    case "your life total": return .life
    case "land cards in your graveyard", "land card in your graveyard": return .landCardsInGraveyard
    case "auras you control", "aura you control": return .auras
    case "cards in your opponents' graveyards", "card in your opponents' graveyards": return .opponentGraveyards
    case "card types among cards in your opponents' graveyards": return .graveyardTypes(opponentsOnly: true)
    case "card types among cards in all graveyards": return .graveyardTypes(opponentsOnly: false)
    case "creature cards in your graveyard", "creature card in your graveyard":
        return .graveyard(creaturesOnly: true, spellsOnly: false, all: false)
    case "creature cards in all graveyards", "creature card in all graveyards":
        return .graveyard(creaturesOnly: true, spellsOnly: false, all: true)
    case "cards in your graveyard", "card in your graveyard": return .graveyard(creaturesOnly: false, spellsOnly: false, all: false)
    case "cards in all graveyards", "card in all graveyards": return .graveyard(creaturesOnly: false, spellsOnly: false, all: true)
    case "instant and sorcery cards in your graveyard", "instant and/or sorcery card in your graveyard", "instant and/or sorcery cards in your graveyard":
        return .graveyard(creaturesOnly: false, spellsOnly: true, all: false)
    default: break
    }
    let words = text.split(separator: " ").map(String.init)
    if words.count == 3, words[1] == "you", words[2] == "control" {
        let kind = singular(words[0])
        if ["forest", "island", "swamp", "mountain", "plain"].contains(kind) { return .landType(kind == "plain" ? "plains" : kind) }
        if !["permanent", "token", "card", "spell", "counter"].contains(kind) { return .subtype(kind) }
    }
    return queueCountPhrase(text)
}

/// Hlasování: will of the council a council's dilemma se dvěma možnostmi, Council's Judgment.
private func readVote(_ text: String) -> Effect? {
    if text.contains("each player votes for a nonland permanent you don't control"), text.contains("exile each permanent with the most votes") {
        return .voteExile
    }
    if text.contains("secretly") { return nil }
    if let match = Patterns.voteWill.first(text) {
        let options = [parseEffects(match[3]), parseEffects(match[4])]
        guard options.allSatisfy({ !$0.isEmpty }) else { return nil }
        return .vote(Vote(labels: [match[1], match[2]], options: options))
    }
    if let match = Patterns.voteDilemma.first(text) {
        let options = [parseEffects(match[3]), parseEffects(match[4])]
        guard options.contains(where: { !$0.isEmpty }) else { return nil }
        return .vote(Vote(labels: [match[1], match[2]], options: options, dilemma: true))
    }
    return nil
}

/// „Instant and sorcery“, „artifact spells and colorless“, „cleric, rogue, warrior, and wizard“: typy a podtypy kouzel z vršku knihovny.
private func topCast(_ kinds: String, minPower: String) -> TopCast? {
    var top = TopCast()
    top.minPower = Int(minPower)
    let words = kinds.replacingOccurrences(of: " spells", with: "").replacingOccurrences(of: ",", with: " ")
        .split(separator: " ").map(String.init).filter { $0 != "and" && $0 != "or" }
    for word in words {
        if word.hasPrefix("non") { return nil }
        let types = ["aura", "equipment"].contains(word) ? [] : cardTypes(word)
        if !types.isEmpty {
            top.types.formUnion(types)
        } else if word == "colorless" {
            top.colorless = true
        } else if ["white", "blue", "black", "red", "green", "legendary", "chosen", "type", "of", "the", "historic"].contains(word) {
            return nil
        } else {
            top.subtypes.append(word)
        }
    }
    return top
}

/// Věty, které engine nehraje, ale na výsledek hry skoro nemají vliv (karta se kvůli nim nepočítá jako částečná).
private func isHarmless(_ text: String) -> Bool {
    if themeHarmless(text) { return true }
    // Jen celé věty bez vlivu na hru: pravidla stavby balíčku a samotné zamíchání knihovny (pořadí engine nezná dopředu).
    let clauses = text.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).components(separatedBy: ". ")
    return clauses.allSatisfy { clause in
        Patterns.harmless.first(clause.trimmingCharacters(in: .whitespaces)) != nil
    }
}

/// Schopnosti ze slovníku, které engine umí (zbytek je jen jméno na kartě).
private let playedKeywords: Set<String> = [
    "flying", "reach", "first strike", "double strike", "deathtouch", "lifelink", "trample", "vigilance", "haste",
    "menace", "defender", "indestructible", "hexproof", "shroud", "flash", "infect", "prowess", "persist", "undying", "exalted",
    "fear", "intimidate", "skulk", "shadow", "horsemanship", "wither",
]

/// Schopnosti, které hru mění málo nebo jen dávají možnost navíc (cycling, flashback …).
private let minorKeywords = Set<String>(arrayLiteralWithDuplicates: [
    "cycling", "flashback", "kicker", "multikicker", "buyback", "ward", "protection", "foretell", "escape",
    "embalm", "eternalize", "unearth", "encore", "disturb", "plot", "adventure", "landcycling", "basic landcycling",
    "typecycling", "morph", "megamorph", "disguise", "bestow", "evoke", "overload", "entwine",
    "replicate", "retrace", "jump-start", "aftermath", "madness", "miracle", "suspend", "rebound", "convoke",
    "delve", "improvise", "affinity", "emerge", "spectacle", "surge", "prowl", "dash", "blitz", "mutate",
    "reconfigure", "crew", "saddle", "station", "level up", "outlast", "monstrosity", "bloodthirst",
    "undying", "persist", "modular", "riot", "afterlife", "exalted", "battle cry", "melee", "myriad", "mentor",
    "training", "evolve", "renown", "partner", "partner with", "skulk", "fear", "intimidate",
    "shadow", "horsemanship", "flanking", "bushido", "rampage", "banding", "phasing", "cumulative upkeep",
    "echo", "fading", "vanishing", "storm", "cascade", "annihilator", "toxic", "wither", "prowess", "extort",
    "dredge", "transmute", "ninjutsu", "exploit", "devour", "changeling", "landwalk", "islandwalk", "swampwalk",
    "forestwalk", "mountainwalk", "plainswalk", "enlist", "ravenous", "backup", "bargain", "craft",
    "offspring", "impending", "gift", "freerunning", "squad", "casualty", "hideaway", "read ahead",
    "prototype", "unleash", "living weapon", "for mirrodin!", "totem armor", "umbra armor", "champion",
    "soulbond", "cipher", "fuse", "tribute", "inspired", "heroic", "constellation", "raid", "ferocious",
    "landfall", "magecraft", "alliance", "morbid", "threshold", "delirium", "metalcraft", "revolt", "domain",
    "start your engines!", "max speed", "exhaust", "harmonize", "mobilize", "flurry", "renew", "endure", "warp",
    "void", "double team", "demonstrate", "decayed", "cleave", "disturb", "daybound", "nightbound", "boast",
    "compleated", "more than meets the eye", "ascend", "assist", "jump-start", "mentor", "afflict", "eternalize",
    "aftermath", "improvise", "crew", "undaunted", "partner", "skulk", "ingest", "awaken", "devoid", "surge",
    "myriad", "menace", "prowess", "dethrone", "hidden agenda", "strive", "inspired", "tribute", "outlast",
    "spree", "saddle", "plot", "disguise",
    "celebration", "bargain", "backup", "corrupted", "toxic",
    "read ahead", "enlist", "unearth", "prototype", "kicker", "domain", "blitz",
    "casualty", "hideaway", "alliance", "compleated", "reconfigure", "ninjutsu",
    "channel", "training", "cleave", "exploit", "daybound", "disturb", "coven", "flashback", "ward", "magecraft", "foretell", "boast", "landfall", "kicker", "mutate",
    "companion", "cycling", "escape", "constellation", "adamant", "adventure", "afterlife", "riot", "spectacle", "addendum", "undergrowth",
    "convoke", "jump-start", "mentor", "kicker", "enrage", "raid",
    "eternalize", "afflict", "embalm", "aftermath", "cycling", "revolt", "improvise", "emerge", "escalate", "skulk", "madness", "delirium",
])

extension EngineCard {
    /// Karta z dat (`CardPrinting`): čte přední stranu.
    init(_ card: CardPrinting, commanderIdentity: Set<String> = [], scripts: Bool = true) {
        // Čtení textu je hluboké (emblém a zadní strana čtou další kartu rekurzivně) a v Debug buildu má velké rámce,
        // proto běží na vlákně s velkým zásobníkem (`onLargeStack`); vnořené čtení už na něm zůstává.
        self = onLargeStack { EngineCard(parsing: card, commanderIdentity: commanderIdentity, scripts: scripts) }
    }

    private init(parsing card: CardPrinting, commanderIdentity: Set<String>, scripts: Bool) {
        let front = card.typeLine.components(separatedBy: " // ")[0]
        let shortName = card.name.components(separatedBy: " // ")[0]
        self.init(name: card.name)
        cost = EngineCost(card.manaCost)
        manaValue = cost.total
        noManaCost = card.manaCost.isEmpty && !front.contains("Land")
        let halves = front.components(separatedBy: " — ")
        let typeWords = halves[0]
        typesInGraveyard = Self.printedCardTypes(in: typeWords)
        types = typesInGraveyard.subtracting(.kindred)
        // CR 709.4: split má ve hřbitově vlastnosti obou polovin. Ostatní karty používají přední stranu.
        layout = card.json["layout"]?.stringValue ?? ""
        if let back = card.typeLine.components(separatedBy: " // ").dropFirst().first,
           layout == "split" || (layout.isEmpty && card.manaCost.contains(" // ")) {
            typesInGraveyard.formUnion(Self.printedCardTypes(in: back.components(separatedBy: " — ")[0]))
        }
        legendary = containsWord(typeWords, "Legendary")
        basic = containsWord(typeWords, "Basic")
        subtypes = halves.count > 1 ? halves[1].lowercased().split(separator: " ").map(String.init) : []
        // „*“ (síla podle počtu něčeho) engine nepočítá: bere se jako 3.
        power = Int(card.power ?? "") ?? (card.power != nil ? 3 : 0)
        toughness = Int(card.toughness ?? "") ?? (card.toughness != nil ? 3 : 0)
        loyalty = Int(card.json["loyalty"]?.stringValue ?? "") ?? (types.contains(.planeswalker) ? 3 : 0)
        entersTapped = KartickyCore.entersTapped(card)
        // Check land (Castle Locthwain, Dragonskull Summit): klepnutá jen bez země daného typu (CR 614.1d).
        if !entersTapped, let match = Patterns.tappedUnlessLand.first((card.oracleText ?? "").lowercased()) {
            tappedUnless = [match[1], match[2]].filter { !$0.isEmpty }
        }
        mana = manaProduction(card, commanderIdentity: commanderIdentity).map { ManaBit.mask($0) }
        for keyword in card.keywords {
            keywords.formUnion(Abilities.parse(keyword.lowercased()))
        }
        colors = ManaBit.mask(card.colors)
        // Data bez barev (precony z MTGJSON): barva z manové ceny (CR 202.2), hybrid má obě.
        if colors == 0 { colors = cost.colored.reduce(0) { $0 | $1 } & ManaBit.anyColor }
        cascade = card.keywords.contains("Cascade")
        storm = card.keywords.contains("Storm")
        changeling = card.keywords.contains("Changeling")

        let raw = (card.oracleText ?? "").components(separatedBy: "\n//\n")[0]
        var text = Patterns.reminder.regex(raw).lowercased()
        for name in [shortName.lowercased(), shortName.components(separatedBy: ",")[0].lowercased()] where name.count > 2 {
            text = text.replacingOccurrences(of: name, with: "~")
        }
        // CR 201.5c: legenda se v textu jmenuje i zkráceně („Daxos“ za „Daxos of Meletis“, „Kefnet“ za „Kefnet the Mindful“).
        if legendary, let short = Self.legendShortName(shortName), let pattern = try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\-'])" + NSRegularExpression.escapedPattern(for: short) + "(?![\\p{L}\\-'])"
        ) {
            text = pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "~")
        }
        for alias in ["this creature", "this artifact", "this enchantment", "this land", "this permanent", "this vehicle",
                      "this equipment", "this aura", "this planeswalker", "this saga", "this spell", "this card",
                      "this siege", "this battle", "this spacecraft", "this class", "this case", "this room", "this kindred",
                      "this background", "this role", "this token", "this door", "this attraction", "this contraption"] {
            text = text.replacingOccurrences(of: alias, with: "~")
        }
        text = text.replacingOccurrences(of: "enters the battlefield", with: "enters")
        // Converge a „where X is the number of creatures on the battlefield“: X bez {X} v ceně jako odhad.
        if !cost.hasX {
            var estimate: Int?
            if text.contains("number of colors of mana spent") {
                let identity = commanderIdentity.isEmpty ? Set(card.colorIdentity) : commanderIdentity
                estimate = max(2, min(3, identity.count))
            } else if text.contains("where x is the number of creatures on the battlefield") {
                estimate = 4
            }
            if let estimate { text = Patterns.bareX.replace(text, with: String(estimate)) }
        }
        if text.contains("can't be blocked") && !text.contains("can't be blocked by") && !text.contains("can't be blocked except")
            && !text.contains("target") && isCreature {
            keywords.insert(.unblockable)
        }

        var known = 0
        var unknown = 0
        var paragraphs = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // „Choose one —“ a odrážky: režimy jako samostatné odstavce za hlavičkou.
        var index = 0
        // Class a level up: stav karty před první úrovní a rozpracovaná úroveň / pás.
        var levelBase: EngineCard?
        var levels: [ClassLevel] = []
        var bands: [LevelBand] = []
        var pendingLevel: (level: Int, cost: EngineCost)?
        var pendingBand: Int?
        func closeLevel(_ current: EngineCard) {
            var model = current
            model.finish(card, known: known, unknown: unknown)
            if let pending = pendingLevel { levels.append(ClassLevel(level: pending.level, cost: pending.cost, model: model)) }
            if let pending = pendingBand { bands.append(LevelBand(minimum: pending, model: model)) }
        }
        while index < paragraphs.count {
            let paragraph = paragraphs[index]
            if let match = Patterns.classLevel.first(paragraph) {
                if levelBase == nil { levelBase = self } else { closeLevel(self) }
                pendingLevel = (Int(match[2]) ?? 2, EngineCost(match[1]))
                known += 1
                index += 1
                continue
            }
            if let match = Patterns.levelBand.first(paragraph) {
                if levelBase == nil { levelBase = self } else { closeLevel(self) }
                // Pásy se nesčítají (CR 711.2a): každý začíná od karty bez pásu.
                self = levelBase!
                pendingBand = Int(match[1]) ?? 1
                known += 1
                index += 1
                continue
            }
            if pendingBand != nil, let match = Patterns.bandStats.first(paragraph) {
                power = Int(match[1]) ?? power
                toughness = Int(match[2]) ?? toughness
                index += 1
                continue
            }
            var bullets: [String] = []
            // Odrážky režimů a řádky tabulky hodu kostkou („1—9 | …“) patří k předchozímu odstavci.
            while index + 1 < paragraphs.count, paragraphs[index + 1].hasPrefix("•")
                    || Patterns.rollDie.matches(paragraph) && Patterns.diceRow.matches(paragraphs[index + 1])
                    && !paragraph.contains(": roll") {
                if !paragraphs[index + 1].hasPrefix("•") {
                    bullets.append(paragraphs[index + 1])
                    paragraphs.remove(at: index + 1)
                    continue
                }
                bullets.append(String(paragraphs[index + 1].dropFirst()).trimmingCharacters(in: .whitespaces))
                paragraphs.remove(at: index + 1)
            }
            if scripts, let script = CardScripts.lines[card.name]?[paragraph] {
                // Ručně přepsaná věta (viz `CardScripts`): každý řádek musí engine přečíst.
                if script.allSatisfy({ read($0, bullets: []) }) {
                    known += 1
                } else {
                    unknown += 1
                    unread.append(paragraph)
                }
            } else if read(paragraph, bullets: bullets) {
                known += 1
            } else {
                unknown += 1
                unread.append(paragraph)
            }
            index += 1
        }
        if let base = levelBase {
            closeLevel(self)
            self = base
            classLevels = levels
            levelBands = bands
        }
        finish(card, known: known, unknown: unknown)
        faces = Self.backFace(card, commanderIdentity: commanderIdentity, scripts: scripts).map { [$0] } ?? []
        // Kouzlo adventure (CR 715.3) je pořád „Adventure spell“: Lucky Clover a Edgewall Innkeeper ho poznají podle layoutu.
        if layout == "adventure" { faces = faces.map { face in var face = face; face.layout = layout; return face } }
    }

    /// Druhá strana z dat (`back` z MTGJSON nebo Scryfallu, text za „//“). Bez síly a odolnosti u bytosti ji nejde
    /// zahrát přesně, takže chybí.
    private static func backFace(_ card: CardPrinting, commanderIdentity: Set<String>, scripts: Bool) -> EngineCard? {
        guard let back = card.json["back"]?.objectValue, let name = back["name"]?.stringValue,
              let type = back["typeLine"]?.stringValue else { return nil }
        let parts = (card.oracleText ?? "").components(separatedBy: "\n//\n")
        if type.contains("Creature") && back["power"] == nil { return nil }
        var json: [String: JSONValue] = [
            "id": .string(card.id + ":back"), "name": .string(name), "typeLine": .string(type),
            "manaCost": back["manaCost"] ?? .string(""), "colorIdentity": card.json["colorIdentity"] ?? .array([]),
            "keywords": .array([]),
        ]
        if parts.count > 1 { json["oracleText"] = .string(parts[1]) }
        for key in ["power", "toughness", "loyalty"] { if let value = back[key] { json[key] = value } }
        return EngineCard(CardPrinting(json: json), commanderIdentity: commanderIdentity, scripts: scripts)
    }

    /// Dopočty po přečtení odstavců (podpora, statické schopnosti, hodnota).
    private mutating func finish(_ card: CardPrinting, known: Int, unknown: Int) {
        if scaling != nil {
            // Hvězdička v síle (*/*, */4, 1+*) se počítá jako 0 (nebo 1) a celý počet přidá `scaling`.
            if card.power?.contains("*") == true { power = card.power == "1+*" ? 1 : 0 }
            if card.toughness?.contains("*") == true { toughness = card.toughness == "1+*" ? 1 : 0 }
        }
        if types.contains(.instant) || types.contains(.sorcery) {
            modes.removeAll { $0.isEmpty }
            if modes.isEmpty && counter == nil {
                support = .none
            } else if unknown > 0 {
                support = .partial
            }
        } else if unknown > 0 {
            let plays = isCreature || isLand || !mana.isEmpty || known > 0
            support = plays ? .partial : .none
        }
        hasStatics = !anthems.isEmpty || scaling != nil || attach != nil || namedScaling != nil || !combatRules.isEmpty
        isEngine = !anthems.isEmpty || !watches.isEmpty || [TriggerEvent.creatureEnters, .artifactEnters, .enchantmentEnters, .cast].contains { triggers[$0] != nil }
        let abilities = triggers.count + watches.count + activated.count + (chapters.isEmpty ? 0 : 1)
        value = 0.8 * Double(abilities) + Double(mana.count) + (anthems.isEmpty ? 0 : 2) + Double(extraLands) + (combatKeywords.isEmpty ? 0 : 2)
    }

    /// Zkrácené jméno legendy (CR 201.5c): část před „ the “ nebo „ of “ („Daxos of Meletis“ → „daxos“). Část před čárkou
    /// řeší už čtení jména výš; jednoslovná nebo krátká jména (pod 4 znaky) se nezkracují.
    static func legendShortName(_ name: String) -> String? {
        let lower = name.lowercased()
        guard !lower.contains(","), !lower.hasPrefix("the ") else { return nil }
        let ranges = [" the ", " of "].compactMap { lower.range(of: $0) }
        guard let cut = ranges.min(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        let short = String(lower[..<cut.lowerBound])
        return short.count > 3 ? short : nil
    }

    private static func printedCardTypes(in words: String) -> CardTypes {
        let types: [(String, CardTypes)] = [
            ("Land", .land), ("Creature", .creature), ("Artifact", .artifact), ("Enchantment", .enchantment),
            ("Planeswalker", .planeswalker), ("Instant", .instant), ("Sorcery", .sorcery), ("Battle", .battle),
            ("Kindred", .kindred), ("Tribal", .kindred),
        ]
        return types.reduce(into: CardTypes()) { result, pair in
            if containsWord(words, pair.0) { result.insert(pair.1) }
        }
    }

    private init(name: String) {
        self.name = name
    }

    /// Model emblému (CR 114.3: jen schopnosti); `nil`, když engine některé jeho větě nerozumí.
    static func emblem(_ text: String) -> EngineCard? {
        let model = EngineCard(CardPrinting(json: [
            "id": .string("emblem"), "name": .string("Emblém"), "typeLine": .string("Emblem"), "manaCost": .string(""),
            "oracleText": .string(text), "colorIdentity": .array([]), "keywords": .array([]),
        ]), scripts: false)
        return model.unread.isEmpty && (!model.anthems.isEmpty || !model.triggers.isEmpty || !model.watches.isEmpty) ? model : nil
    }

    /// Karta lícem dolů (CR 708.2): bezbarvá bezejmenná bytost 2/2 bez schopností; disguise a cloak s ward {2}.
    static func faceDown(ward: Bool) -> EngineCard {
        var card = EngineCard(name: "Karta lícem dolů")
        card.types = .creature
        card.power = 2
        card.toughness = 2
        if ward { card.ward = .mana(2) }
        return card
    }

    /// Žeton bytosti.
    static func token(power: Int, toughness: Int, keywords: Abilities, subtype: String) -> EngineCard {
        var card = EngineCard(name: subtype.isEmpty ? "Token" : subtype)
        card.types = .creature
        card.power = power
        card.toughness = toughness
        card.keywords = keywords
        card.subtypes = subtype.split(separator: " ").map(String.init)
        return card
    }

    /// Přečte jeden odstavec. `false` = engine mu nerozumí.
    private mutating func read(_ paragraph: String, bullets: [String]) -> Bool {
        // Dlouhé čtení je rozdělené na menší funkce: v Debug buildu by jeden obří rámec zásobníku při rekurzi
        // (emblém, odrážky) přetekl zásobník vlákna na pozadí (512 kB).
        var text = paragraph
        if readCombatKeywords(paragraph) { return true }
        if readVehicle(paragraph) { return true }
        if readForgeCards(paragraph) { return true }
        if let result = readStage1(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage2(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage3(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage4(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage5(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage6(&text, paragraph: paragraph, bullets: bullets) { return result }
        if let result = readStage7(&text, paragraph: paragraph, bullets: bullets) { return result }
        return readStage8(&text, paragraph: paragraph, bullets: bullets)
    }

    @inline(never)
    private mutating func readStage1(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Hideaway N (CR 702.75a): spouštěč při příchodu.
        if let match = Patterns.hideaway.first(paragraph) {
            triggers[.etb, default: []].append(.hideaway(Int(match[1]) ?? 4))
            return true
        }
        if paragraph == "if an opponent would draw a card except the first one they draw in each of their draw steps, instead that player skips that draw and you draw a card." {
            stealsDraws = true
            return true
        }
        if readReplacement(paragraph) { return true }
        if readCombatRule(paragraph) { return true }
        if paragraph == "~ can't be countered." {
            uncounterable = true
            return true
        }
        if let match = Patterns.altCost.first(paragraph) {
            var text = match[2].replacingOccurrences(of: " and ", with: ", ")
            if text.hasPrefix("pay {") { text = String(text.dropFirst(4)) }
            var extra: [ExtraCost] = []
            var parts: [String] = []
            for part in text.components(separatedBy: ", ") {
                if let exile = Patterns.exileFromHand.first(part) {
                    let colors: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
                    extra.append(.exileFromHand(colors[exile[2]]!, count: number(exile[1])))
                } else {
                    parts.append(part)
                }
            }
            if !parts.isEmpty {
                guard let cost = activationCost(parts.joined(separator: ", ")), !cost.tap, !cost.sacrifice, !cost.extra.contains(.exileSelf) else { return false }
                extra = cost.extra + extra
                altCost = AltCost(cost: cost.cost, extra: extra, notYourTurn: !match[1].isEmpty)
            } else {
                altCost = AltCost(extra: extra, notYourTurn: !match[1].isEmpty)
            }
            return true
        }
        switch paragraph {
        case "if ~ is in your opening hand, you may begin the game with it on the battlefield.": leyline = true; return true
        case "~ doesn't untap during your untap step.": noUntap = true; return true
        case "~ can block only creatures with flying.": blocksOnlyFlyers = true; return true
        default: break
        }
        if paragraph == "~ attacks each combat if able." {
            mustAttack = true
            return true
        }
        if paragraph == "untap ~ during each other player's untap step." {
            untapsEachUntap = true
            return true
        }
        if paragraph == "you have no maximum hand size." {
            noMaxHandSize = true
            return true
        }
        if let match = Patterns.graveyardGrant.first(paragraph), !Abilities.parse(match[2]).isEmpty {
            graveyardGrant = GraveyardGrant(keywords: Abilities.parse(match[2]), needsLand: match[1].isEmpty ? nil : match[1])
            return true
        }
        if let match = Patterns.graveyardEnterCounter.first(paragraph) {
            graveyardEnterCounter = match[1]
            return true
        }
        if let match = Patterns.additionalCost.first(paragraph) {
            if match[1].hasPrefix("you may ") { return true }
            guard let cost = activationCost(match[1]), cost.cost.total == 0, !cost.tap, !cost.sacrifice, !cost.extra.contains(.exileSelf)
            else { return false }
            castExtra = cost.extra
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage2(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Tabulka hodu kostkou (CR 706.2): „When ~ enters, roll a d20.“ a řádky „1—9 | …“.
        if !bullets.isEmpty, let die = Patterns.rollDie.first(text), bullets.allSatisfy(Patterns.diceRow.matches) {
            var rows: [DiceRow] = []
            for bullet in bullets {
                guard let row = Patterns.diceRow.first(bullet) else { continue }
                let low = Int(row[1]) ?? 1
                rows.append(DiceRow(low: low, high: row[2].isEmpty ? low : Int(row[2]) ?? low,
                                    effects: parseEffects(row[3].replacingOccurrences(of: "you may ", with: ""))))
            }
            let effect = Effect.dice(sides: Int(die[1]) ?? 20, rows: rows)
            var head = text
            if let dash = head.range(of: " — "), head[..<dash.lowerBound].split(separator: " ").count <= 4 {
                head = String(head[dash.upperBound...])
            }
            let understood = rows.allSatisfy { !$0.effects.isEmpty }
            if types.contains(.instant) || types.contains(.sorcery) {
                modes = [[effect]]
                return understood
            }
            guard head.hasPrefix("when") || head.hasPrefix("at ") else { return false }
            return store(trigger: head, effects: [effect]) && understood
        }
        // Slovo schopnosti před modálním spouštěčem („Landfall — Whenever a land …, choose one —“).
        if !bullets.isEmpty, let dash = text.range(of: " — "), text[..<dash.lowerBound].split(separator: " ").count <= 3,
           text[dash.upperBound...].hasPrefix("when") || text[dash.upperBound...].hasPrefix("at ") {
            text = String(text[dash.upperBound...])
        }
        // „As ~ enters, choose Brotherhood or Enclave“ + odrážky: engine zvolí první možnost, které rozumí.
        if !bullets.isEmpty, text.hasPrefix("as ~ enters, choose") {
            for bullet in bullets {
                let body = bullet.range(of: " — ").map { String(bullet[$0.upperBound...]) } ?? bullet
                if read(body, bullets: []) { return true }
            }
            return false
        }
        if !bullets.isEmpty {
            // Hlavička režimů: u kouzla se režimy drží zvlášť, u spouštěče se vezme první, kterému engine rozumí.
            let parsed = bullets.map(parseEffects).filter { !$0.isEmpty }
            if types.contains(.instant) || types.contains(.sorcery) {
                modes += parsed
                if bullets.contains(where: { $0.contains("counter target") }) { readCounter(bullets.joined(separator: " ")) }
                return !parsed.isEmpty
            }
            // Aktivovaná modální schopnost („{1}{g}, {t}: choose one —“): každá aktivace volí jeden režim (CR 700.2),
            // takže jde o samostatné schopnosti se stejnou cenou. Režimy, kterým engine nerozumí, pilot nezvolí.
            if text.hasSuffix(": choose one —"), let colon = text.range(of: ": ", options: .backwards),
               !text.hasPrefix("when"), !text.hasPrefix("at "), let cost = activationCost(String(text[..<colon.lowerBound])) {
                guard !parsed.isEmpty else { return false }
                for effects in parsed {
                    var ability = cost
                    ability.effects = effects
                    activated.append(ability)
                }
                return true
            }
            guard let chosen = parsed.first else { return false }
            return store(trigger: text, effects: chosen)
        }
        if let match = Patterns.chapter.first(text) {
            let effects = parseEffects(match[2].replacingOccurrences(of: "you may ", with: ""))
            for _ in match[1].split(separator: ",") { chapters.append(effects) }
            return !effects.isEmpty || isHarmless(match[2])
        }
        // Channel (CR 207.2c): schopnost karty v ruce, náklad obsahuje „discard ~“; „it“ v efektu je ta karta.
        if text.hasPrefix("channel — "), let colon = text.range(of: ": ") {
            let costText = text[text.index(text.startIndex, offsetBy: "channel — ".count)..<colon.lowerBound]
                .replacingOccurrences(of: ", discard ~", with: "").replacingOccurrences(of: "discard ~", with: "")
            var body = String(text[colon.upperBound...]).replacingOccurrences(of: "you may ", with: "")
            if body.hasPrefix("it deals") { body = "~" + body.dropFirst(2) }
            let effects = parseEffects(body)
            guard !effects.isEmpty, var ability = costText.isEmpty ? Activated(effects: []) : activationCost(costText),
                  !ability.tap, !ability.sacrifice else { return false }
            ability.effects = effects
            channel.append(ability)
            return true
        }
        // Slova schopností („Landfall — …“, „Magecraft — …“) jsou jen nadpis.
        if let dash = text.range(of: " — "),
           text[..<dash.lowerBound].split(separator: " ").count <= 3 || text[..<dash.lowerBound].contains("council"),
           !text.hasPrefix("equip"), !text.hasPrefix("choose") {
            text = String(text[dash.upperBound...])
        }
        text = text.replacingOccurrences(of: "you may ", with: "")
        // Monstrosity: spouštěč při zmonstróznění, „enters or becomes monstrous“ i statická schopnost.
        for (prefix, enters) in [("when ~ becomes monstrous, ", false), ("when ~ enters or becomes monstrous, ", true)]
        where text.hasPrefix(prefix) {
            let effects = parseEffects(String(text.dropFirst(prefix.count)))
            guard !effects.isEmpty else { return false }
            triggers[.becomesMonstrous, default: []] += effects
            if enters { triggers[.etb, default: []] += effects }
            return true
        }
        if let match = Patterns.levelUp.first(text) {
            activated.append(Activated(cost: EngineCost(match[1]), effects: [.levelUp]))
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage3(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if let match = Patterns.becomesLevel.first(text) {
            let effects = parseEffects(match[2])
            guard !effects.isEmpty else { return false }
            levelTriggers[Int(match[1]) ?? 2, default: []] += effects
            return true
        }
        if text.hasPrefix("as long as ~ is monstrous, it has ") {
            monstrousKeywords = Abilities.parse(String(text.dropFirst("as long as ~ is monstrous, it has ".count)))
            return !monstrousKeywords.isEmpty
        }
        if let ability = readGraveyardAbility(text) {
            graveyardAbilities.append(ability)
            return true
        }
        if text.hasPrefix("while voting, vote an additional time") {
            extraVote = true
            return true
        }
        if text == "as ~ enters, choose a creature type." { choosesCreatureType = true }
        if text.hasPrefix("~ enters tapped") || text.hasPrefix("as ~ enters") || text.hasPrefix("~ can't be blocked")
            || text.hasPrefix("~ can't block") {
            return true
        }

        if let match = Patterns.equip.first(text) {
            if attach == nil { attach = Attach() }
            attach?.equip = EngineCost(match[1])
            return true
        }
        if text == "~ costs {1} less to cast for each attacking creature you control." {
            // Embercleave: sleva podle útočníků, mimo boj žádná (CR 601.2f).
            selfReduction = .counted(.attackingCreatures)
            return true
        }
        if text.contains("less to cast for each") {
            // Blasphemous Act a spol.: sleva podle stolu, zjednodušeně o čtyři.
            cost.generic = max(0, cost.generic - 4)
            return true
        }
        let reductionText = text.replacingOccurrences(of: " you cast of the chosen type cost ", with: " you cast cost ")
        if let match = Patterns.costReduction.first(reductionText), let reduction = costReduction(match[1], notFromHand: !match[2].isEmpty) {
            var reduction = reduction
            reduction.amount = Int(match[3]) ?? 1
            costReductions.append(reduction)
            return true
        }
        if text.hasPrefix("if you would gain life, you gain") {
            if text.contains("plus 1") { lifeBonus += 1 }
            if text.contains("twice that much") { lifeDoubler = true }
            return lifeBonus > 0 || lifeDoubler
        }
        if let match = Patterns.clone.first(text) {
            switch match[1] {
            case "a creature an opponent controls": clone = .opponentCreature
            case "a creature you control": clone = .ownCreature
            case "any artifact or creature": clone = .artifactOrCreature
            case "any artifact": clone = .artifact
            default: clone = .creature
            }
            return true
        }
        if let match = Patterns.firebreathing.first(text), match[2] == "1" {
            firebreathing = EngineCost(match[1])
            return true
        }
        if text.hasPrefix("creatures your opponents control enter tapped") {
            opponentsEnterTapped = true
            return true
        }
        if text.hasPrefix("each creature you control with a +1/+1 counter on it has ") {
            let keywords = Abilities.parse(String(text.dropFirst("each creature you control with a +1/+1 counter on it has ".count)))
            if !keywords.isEmpty {
                anthems.append(Anthem(keywords: keywords, countersOnly: true))
                return true
            }
        }
        if text == "whenever ~ or another nontoken creature you control dies, return that card to the battlefield under your control at the beginning of the next end step." {
            returnsDying = true
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage4(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if (text.contains("would create one or more tokens") || text.contains("tokens would be created under your control"))
            && text.contains("twice that many") && !text.contains("until end of turn") {
            // Anointed Procession, Parallel Lives: dvojnásobek žetonů.
            tokenDoubler = true
            return true
        }
        if text.contains("+1/+1 counters would be put on") || text.contains("+1/+1 counters would be put on a creature")
            || text.contains("counters would be put on a permanent you control")
            || text.contains("counters would be put on an artifact or creature you control") {
            // Hardened Scales („that many plus one“), Doubling Season / Branching Evolution („twice that many“).
            if text.contains("plus one") { counterBonus += 1 }
            if text.contains("twice that many") { counterDoubler = true }
            return counterBonus > 0 || counterDoubler
        }
        if let scaling = readScaling(text) {
            self.scaling = scaling
            return true
        }
        if text.hasPrefix("ward ") || text.hasPrefix("ward—") {
            // „Ward {2}“ = mana navíc za zamíření, „Ward—Sacrifice …“ nebo „Ward—Pay 3 life“ = jiný náklad.
            if let cost = Patterns.wardMana.first(text) {
                ward = .mana(Int(cost[1]) ?? 2)
            } else {
                ward = .other
            }
            return true
        }
        if text.hasPrefix("whenever a creature you control attacks alone, ") {
            let rest = String(text.dropFirst("whenever a creature you control attacks alone, ".count))
            if let match = Patterns.aloneBonus.first(rest) {
                alonePower += Int(match[1]) ?? 0
                aloneToughness += Int(match[2]) ?? 0
                aloneKeywords.formUnion(Abilities.parse(match[3]))
                return true
            }
            if rest.hasPrefix("that creature gains ") && rest.hasSuffix("until end of turn.") {
                let keywords = Abilities.parse(rest)
                aloneKeywords.formUnion(keywords)
                return !keywords.isEmpty
            }
        }
        // Schopnosti s číslem nebo nákladem, které engine hraje (zbytek řádku dořeší `isKeywordLine`).
        if let match = Patterns.toxic.first(text) { toxic = Int(match[1]) ?? 1 }
        if let match = Patterns.annihilator.first(text) { annihilator = Int(match[1]) ?? 1 }
        if text.split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("convoke") }) { convoke = true }
        if let match = Patterns.cycling.first(text) {
            cycling = EngineCost(match[2])
            let kind = match[1].trimmingCharacters(in: .whitespaces)
            landcycling = kind.hasSuffix("land") || ["plains", "island", "swamp", "mountain", "forest", "basic land"].contains(kind)
        }
        if let match = Patterns.flashback.first(text) { flashback = EngineCost(match[1]) }
        if let match = Patterns.morph.first(text) {
            morph = EngineCost(match[2])
            megamorph = match[1] == "megamorph"
            disguise = match[1] == "disguise"
            return true
        }
        if let match = Patterns.godDevotion.first(text) {
            let letters = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"]
            let colors = [match[1], match[2]].compactMap { letters[$0] }
            devotionCreature = (ManaBit.mask(colors), number(match[3]))
            return true
        }
        if let match = Patterns.suspend.first(text) {
            suspend = (Int(match[1]) ?? 1, EngineCost(match[2]))
            return true
        }
        if let match = Patterns.kicker.first(text) {
            kicker = EngineCost(match[1])
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage5(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Kicker: „when ~ enters, if it was kicked, …“ a „if ~ was kicked, …“ (bez „instead“, to je jiná verze efektu).
        if text.hasPrefix("when ~ enters, if it was kicked, ") {
            let effects = parseEffects(String(text.dropFirst("when ~ enters, if it was kicked, ".count)))
            kickedEnters += effects
            return !effects.isEmpty
        }
        if let range = text.range(of: "if ~ was kicked, "), !text.contains("instead"), !text.contains("for each time") {
            let kicked = parseEffects(String(text[range.upperBound...]))
            let base = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            guard !kicked.isEmpty else { return false }
            // U permanentu („it enters with three +1/+1 counters“) se efekt provede při příchodu.
            if types.contains(.instant) || types.contains(.sorcery) { kickedEffects += kicked } else { kickedEnters += kicked }
            if base.isEmpty { return true }
            return read(base, bullets: [])
        }
        if let match = Patterns.mutate.first(text) {
            mutate = EngineCost(match[1])
            return true
        }
        if text.hasPrefix("whenever ~ mutates, ") {
            let effects = parseEffects(String(text.dropFirst("whenever ~ mutates, ".count)))
            triggers[.mutates, default: []] += effects
            return !effects.isEmpty
        }
        if text.hasPrefix("when ~ is turned face up, ") {
            let effects = parseEffects(String(text.dropFirst("when ~ is turned face up, ".count)))
            triggers[.turnedFaceUp, default: []] += effects
            return !effects.isEmpty
        }
        if isKeywordLine(text) { return true }
        if text.hasPrefix("if you control a commander,") && text.contains("without paying its mana cost") {
            freeWithCommander = true
            return true
        }
        // Kouzlo, které se po vyhodnocení samo vyhostí (Reconstruct History, Finale of Revelation).
        if text == "exile ~." || text == "split second" { return true }
        // Kouzla z vršku knihovny (CR 601.3: seslat odjinud než z ruky jen s dovolením efektu).
        if text.hasPrefix("play lands and cast spells from the top of your library") {
            landsFromLibrary = true
            castFromTop = TopCast()
            return true
        }
        if let match = Patterns.castFromTop.first(text), let top = topCast(match[1], minPower: match[2]) {
            castFromTop = top
            return true
        }
        if text.hasPrefix("play lands from your graveyard") || text.hasPrefix("play lands from the top of your library") {
            if text.contains("graveyard") { landsFromGraveyard = true } else { landsFromLibrary = true }
            return true
        }
        if text.hasPrefix("creatures with power less than ~'s power can't block it") {
            keywords.insert(.smallCantBlock)
            return true
        }
        if types.contains(.instant) || types.contains(.sorcery) {
            // „When you cycle ~, …“ a podobné spouštěče na kouzlech engine nehraje (a nesmí je přičíst ke kouzlu).
            if Patterns.trigger.matches(text) { return text.hasPrefix("when you cycle") }
            // „… instead …“ (threshold, kicker): vylepšená verze téhož efektu, základ už engine má.
            if !modes.isEmpty && text.contains(" instead") { return true }
            if text.contains("counter target") { readCounter(text) }
            let effects = parseEffects(text)
            if !effects.isEmpty {
                if modes.isEmpty { modes = [effects] } else { modes[0] += effects }
                return true
            }
            return text.contains("counter target") && counter != nil || isHarmless(text)
        }

        // Animate Dead a spol.: aura na kartu ve hřbitově = oživení při příchodu (bez aury na bytosti).
        if text.hasPrefix("enchant creature card in a graveyard") { return true }
        if text.contains("return enchanted creature card to the battlefield under your control") {
            triggers[.etb, default: []] += [.raise(.creature, toBattlefield: true, anyGraveyard: true)]
            return true
        }
        if text.hasPrefix("enchant ") {
            isAura = true
            if attach == nil { attach = Attach() }
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage6(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        // Vrstvy 4, 6 a 7b u aur a vybavení (CR 613): nastavení základní síly, ztráta schopností, „je jen země“.
        if let match = Patterns.attachBase.first(text) {
            var bonus = attach ?? Attach()
            bonus.basePower = Int(match[3])
            bonus.baseToughness = Int(match[4])
            let granted = Abilities.parse(match[5])
            if !match[5].isEmpty && granted.isEmpty { return false }
            bonus.keywords.formUnion(granted)
            bonus.losesAbilities = !match[2].isEmpty || !match[6].isEmpty
            bonus.hostile = match[1] == "enchanted"
            attach = bonus
            return true
        }
        if Patterns.attachImprison.matches(text) {
            var bonus = attach ?? Attach()
            bonus.imprison = true
            bonus.hostile = true
            bonus.mana = [ManaBit.colorless]
            attach = bonus
            return true
        }
        if text.contains("equipped creature") || text.contains("enchanted creature") {
            var bonus = attach ?? Attach()
            var understood = false
            if let match = Patterns.attachStat.first(text) {
                let power = (Int(match[2]) ?? 0) * (match[1] == "-" ? -1 : 1)
                let toughness = (Int(match[4]) ?? 0) * (match[3] == "-" ? -1 : 1)
                bonus.power += power
                bonus.toughness += toughness
                bonus.keywords.formUnion(Abilities.parse(match[5]))
                if text.contains("enchanted") && (power < 0 || (toughness < 0 && power <= 0)) { bonus.hostile = true }
                understood = true
            } else if let match = Patterns.attachUnblockable.first(text), match[1].isEmpty || !Abilities.parse(match[1]).isEmpty {
                // Whispersilk Cloak: „equipped creature can't be blocked and has shroud“.
                bonus.keywords.formUnion(Abilities.parse(match[1]).union(.unblockable))
                understood = true
            } else if let match = Patterns.attachHas.first(text), !Abilities.parse(match[1]).isEmpty {
                bonus.keywords.formUnion(Abilities.parse(match[1]))
                understood = true
            }
            if text.contains("can't attack") || text.contains("can't block") || text.contains("doesn't untap") {
                bonus.hostile = true
                bonus.pacify = true
                understood = true
            }
            attach = bonus
            if understood { return true }
        }
        if text.contains("enchanted land") && text.contains("additional") {
            // Wild Growth a spol.: jako zdroj jedné many navíc.
            mana = [ManaBit.anyColor]
            return true
        }
        if let match = Patterns.fabricate.first(text), isCreature {
            // Fabricate: engine bere žetony na kartu (větší bytost místo Servo žetonů).
            enterCounters = .fixed(Int(match[1]) ?? 1)
            return true
        }
        if let match = Patterns.tribeEnterBonus.first(text), singular(match[1] + "s") == singular(match[2] + "s") || match[1] == match[2] {
            tribeEnterBonus = match[1]
            return true
        }
        if let match = Patterns.enterCounters.first(text) {
            enterCounters = amount(match[1])
            return true
        }
        if let match = Patterns.enterNamed.first(text), match[2] != "x" {
            enterNamed[match[2], default: 0] += number(match[1])
            return true
        }
        if let match = Patterns.namedScaling.first(text) {
            namedScaling = match[1]
            return true
        }
        if let match = Patterns.extraLand.first(text) {
            extraLands += number(match[1])
            return true
        }
        if text.hasPrefix("creatures can't attack you unless their controller pays")
            || (text.hasPrefix("creatures can't attack you or planeswalkers you control unless their controller pays {")
                && text.hasSuffix(" for each of those creatures.")) {
            // Phyrexian {w/p} jde zaplatit i životy: počítá se jako {1}.
            let symbol = manaSymbols(text).first ?? ""
            attackTax += Int(symbol) ?? (symbol.contains("/P") ? 1 : 2)
            return true
        }
        if readQueueStatic(text) { return true }
        if let match = Patterns.grantMana.first(text) {
            // „Other legendary creatures you control have vigilance and "{T}: Add one mana of any color."“
            var anthem = anthem(match[1], match[2], keywords: match[4]) ?? Anthem(othersOnly: !match[1].isEmpty)
            anthem.countersOnly = !match[3].isEmpty
            anthem.mana = match[5] == "one mana of any color" ? ManaBit.anyColor : ManaBit.mask([match[5].dropFirst().dropLast().uppercased()])
            anthems.append(anthem)
            return true
        }
        return nil
    }

    @inline(never)
    private mutating func readStage7(_ text: inout String, paragraph: String, bullets: [String]) -> Bool? {
        if !text.contains("until end of turn") {
            let chosenType = text.contains("creatures you control of the chosen type") || text.contains("creatures of the chosen type you control")
            var text = text.replacingOccurrences(of: "creature tokens you control", with: "token creatures you control")
                .replacingOccurrences(of: "creatures you control of the chosen type", with: "creatures you control")
                .replacingOccurrences(of: "creatures of the chosen type you control", with: "creatures you control")
                .replacingOccurrences(of: "creatures you control of the chosen color", with: "creatures you control")
            // Podmínky trvalých bonusů: lieutenant, životy.
            var condition = Anthem()
            for prefix in ["lieutenant — as long as you control your commander, ", "as long as you control your commander, "] where text.hasPrefix(prefix) {
                condition.needsCommander = true
                text = String(text.dropFirst(prefix.count))
            }
            if let match = Patterns.lifeAboveStart.first(text) {
                condition.lifeAboveStart = Int(match[1])
                text = Patterns.lifeAboveStart.replace(text, with: "")
            }
            if let match = Patterns.minLifeSuffix.first(text) {
                condition.minLife = Int(match[1])
                text = Patterns.minLifeSuffix.replace(text, with: ".")
            }
            readAsLongAs(&text, &condition)
            if text.hasPrefix("during your turn, ") {
                condition.yourTurnOnly = true
                text = String(text.dropFirst("during your turn, ".count))
            }
            // „Goblins and Orcs you control have ward {2}“ (Saruman): ward pro zasažené bytosti.
            if let match = Patterns.wardAnthem.first(text) {
                let kinds = match[2].replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
                    .filter { !["and", "or", "creatures", "creature"].contains($0) }
                let cost = Int(match[3]) ?? 2
                if kinds.isEmpty {
                    anthems.append(Anthem(othersOnly: !match[1].isEmpty, ward: cost))
                } else {
                    for kind in kinds { anthems.append(Anthem(othersOnly: !match[1].isEmpty, subtype: singular(kind), ward: cost)) }
                }
                return true
            }
            // „Other Angels you control get +1/+1“: kmenový lord psaný množným číslem typu.
            if let match = Patterns.tribalLord.first(text), !["creatures", "permanents", "lands", "artifacts", "enchantments", "tokens"].contains(match[2]) {
                text = match[1] + singular(match[2]) + " creatures you control " + String(text.dropFirst(match[0].count))
            }
            text = text.replacingOccurrences(of: "creatures you control with flying", with: "flying creatures you control")
            var found: [Anthem] = []
            // „~ gets +2/+2 and creatures you control have vigilance“: bonus pro kartu samu a pro ostatní zvlášť.
            var parts = [text]
            if text.hasPrefix("~ gets "), let range = text.range(of: " and creatures you control have ") {
                parts = [String(text[..<range.lowerBound]), "creatures you control have " + text[range.upperBound...]]
            }
            for part in parts {
                if let bonus = selfBonusKeywords(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.power = bonus.power
                    anthem.toughness = bonus.toughness
                    anthem.keywords = bonus.keywords
                    found.append(anthem)
                } else if let keywords = selfKeywords(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.keywords = keywords
                    found.append(anthem)
                } else if let match = Patterns.selfBonus.first(part) {
                    var anthem = condition
                    anthem.selfOnly = true
                    anthem.power = Int(match[1]) ?? 0
                    anthem.toughness = Int(match[2]) ?? 0
                    found.append(anthem)
                } else if let match = Patterns.anthem.first(part), let parsed = anthem(match[1], match[2], keywords: match[5]) {
                    var anthem = parsed
                    anthem.power = Int(match[3]) ?? 0
                    anthem.toughness = Int(match[4]) ?? 0
                    found.append(anthem)
                } else if let match = Patterns.anthemKeywords.first(part), let anthem = anthem(match[1], match[2], keywords: match[3]),
                          !anthem.keywords.isEmpty {
                    found.append(anthem)
                } else {
                    found = []
                    break
                }
            }
            if !found.isEmpty {
                for var anthem in found {
                    anthem.minLife = condition.minLife
                    anthem.lifeAboveStart = condition.lifeAboveStart
                    anthem.needsCommander = condition.needsCommander
                    anthem.minCount = condition.minCount
                    anthem.minCountValue = condition.minCountValue
                    anthem.minCountOthers = condition.minCountOthers
                    anthem.yourTurnOnly = condition.yourTurnOnly
                    anthem.sourceState = condition.sourceState
                    // Odklepnutí se mezi přepočty mění: podle něj jde jen schopnost, ne síla.
                    if condition.untappedOnly && (anthem.power != 0 || anthem.toughness != 0) { return false }
                    anthem.minNoncreatureCasts = condition.minNoncreatureCasts
                    if condition.untappedOnly { anthem.untappedOnly = true }
                    // „Creatures you control of the chosen type“: podtyp dosadí permanent podle své volby.
                    if chosenType {
                        guard anthem.subtype == nil, !anthem.selfOnly else { return false }
                        anthem.subtype = chosenTypeMarker
                        choosesCreatureType = true
                    }
                    anthems.append(anthem)
                }
                return true
            }
        }
        if let match = Patterns.loyaltyAbility.first(text), types.contains(.planeswalker) {
            let effects = parseEffects(match[2])
            let delta = Int(match[1].replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "+", with: "")) ?? 0
            activated.append(Activated(loyalty: delta, effects: effects))
            return !effects.isEmpty || isHarmless(match[2])
        }
        return nil
    }

    @inline(never)
    private mutating func readStage8(_ text: inout String, paragraph: String, bullets: [String]) -> Bool {
        if let match = Patterns.activatedCost.first(text), let hidden = Patterns.playHidden.first(match[2]) {
            // Hideaway (CR 702.75): podmínka je součást efektu, bez ní se nic nezahraje, AI tedy aktivuje, jen když platí.
            let costText = match[1]
            var ability = Activated(effects: [.playHidden])
            if !hidden[1].isEmpty {
                guard let condition = activationCondition(hidden[1]) else { return false }
                ability.limit = condition
            }
            ability.cost = EngineCost(costText.replacingOccurrences(of: "{t}", with: ""))
            ability.tap = costText.contains("{t}")
            activated.append(ability)
            return true
        }
        if let match = Patterns.anyCost.first(text), !match[2].hasPrefix("add "), let cost = activationCost(match[1]) {
            guard let (body, limit) = activationLimit(match[2]) else { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty else { return isHarmless(body) }
            var ability = cost
            ability.limit = limit
            ability.effects = effects
            activated.append(ability)
            return true
        }
        if let match = Patterns.activatedCost.first(text) {
            let costText = match[1]
            if match[2].hasPrefix("add ") {
                // Skript karty („{t}: a player of your choice adds {c}“ → „{t}: add {c}.“): mana z přepsané věty.
                if mana.isEmpty, costText == "{t}" { mana = scriptedMana(String(match[2].dropFirst(4))).map { ManaBit.mask($0) } }
                // „Sacrifice ~: add {r}{r}.“ (Catalyst Elemental): jednorázový zdroj jako Treasure, bez klepnutí.
                if mana.isEmpty, costText == "sacrifice ~", match[2].hasSuffix("."), !match[2].dropLast().contains(".") {
                    mana = scriptedMana(String(match[2].dropFirst(4).dropLast())).map { ManaBit.mask($0) }
                    sacrificeForMana = !mana.isEmpty
                    return sacrificeForMana
                }
                return !mana.isEmpty || costText.contains("{t}")
            }
            guard let (body, limit) = activationLimit(match[2]) else { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty, !costText.contains("pay") else { return isHarmless(body) }
            var ability = Activated(effects: effects)
            ability.limit = limit
            ability.cost = EngineCost(costText.replacingOccurrences(of: "{t}", with: ""))
            ability.tap = costText.contains("{t}")
            ability.sacrifice = costText.contains("sacrifice ~")
            activated.append(ability)
            return true
        }
        if let match = Patterns.castTrigger.first(text) {
            let what = match[1].trimmingCharacters(in: .whitespaces)
            var body = match[2]
            var counterCap: Int?
            if let cap = Patterns.castCounterCap.first(body), let limit = numberWords[cap[1]] {
                counterCap = limit
                body = String(body.dropFirst(cap[0].count))
            }
            let adventure = text.contains(" spell that has an adventure,")
            if !adventure, let comma = text.firstIndex(of: ","), text[..<comma].contains(" that ") { return false }
            let effects = parseEffects(body)
            guard !effects.isEmpty else { return false }
            var probe = self
            // Filtr kouzla na kartě je jen jeden: druhý spouštěč při seslání (Rin and Seri) jde do vlastního CastWatch.
            if triggers[.cast] == nil, probe.readCastFilter(what) {
                _ = readCastFilter(what)
            } else if let filter = spellFilter(what) {
                castWatches.append(CastWatch(filter: filter, effects: effects))
                return true
            } else {
                return false
            }
            if adventure { castAdventure = true }
            castCounterCap = counterCap
            if text.hasPrefix("whenever you cast your first") { castNth = 1 }
            if text.hasPrefix("whenever you cast your second") { castNth = 2 }
            triggers[.cast, default: []] += effects
            if match[2].contains("that spell's mana value") { castValueX = true }
            return true
        }
        let fullPartyCombat = "at the beginning of combat on your turn, if you have a full party, "
        if text.hasPrefix(fullPartyCombat) {
            switch text.dropFirst(fullPartyCombat.count) {
            case "target creature gets +1/+1 and gains flying until end of turn.":
                partyCombat = .targetCreature
            case "put a +1/+1 counter on each creature you control and those creatures gain deathtouch until end of turn.":
                partyCombat = .team
            default: return false
            }
            return true
        }
        if Patterns.trigger.matches(text) {
            var body = text
            var measure: Watch.Measure?
            for (phrase, kind) in [("life equal to that creature's toughness", Watch.Measure.toughness),
                                   ("life equal to that creature's power", .power)] where body.contains(phrase) {
                body = body.replacingOccurrences(of: phrase, with: "x life")
                measure = kind
            }
            // „…, where X is that creature's power“ (Kresh): X ze síly bytosti, která spouštěč spustila.
            if body.contains(", where x is that creature's power") {
                body = body.replacingOccurrences(of: ", where x is that creature's power", with: "")
                measure = .power
            }
            // „Whenever ~ attacks, it gets +1/+0“: „it“ je ~ samo.
            if ["whenever ~ attacks,", "whenever ~ blocks,", "whenever ~ becomes blocked,", "whenever ~ attacks or blocks,"].contains(where: body.hasPrefix) {
                body = body.replacingOccurrences(of: ", it gets ", with: ", ~ gets ").replacingOccurrences(of: ", it gains ", with: ", ~ gains ")
            }
            let once = body.hasSuffix(" this ability triggers only once each turn.")
            if once { body = String(body.dropLast(" this ability triggers only once each turn.".count)) }
            // Hlava „whenever you draw a card“ sama obsahuje „draw a card“: efekty se čtou až za ní, jinak by
            // spouštěč na líznutí znovu lízal (Dream Trawler: nekonečné lízání a došlá knihovna).
            var effectText = body
            if let comma = body.firstIndex(of: ","), body[..<comma].contains(" draw") {
                effectText = String(body[body.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            }
            let effects = parseEffects(effectText)
            guard !effects.isEmpty else { return isHarmless(text) }
            // X z permanentu nebo „jednou za tah“ umí jen obecný spouštěč: zkus ho dřív než pevné hlavy (Trostani).
            if measure != nil || once, let comma = body.firstIndex(of: ","), var watch = watchHead(String(body[..<comma])) {
                watch.effects = effects
                watch.x = measure
                watch.oncePerTurn = once
                watches.append(watch)
                return true
            }
            let before = watches.count
            guard store(trigger: body, effects: effects) else { return false }
            if watches.count > before {
                watches[watches.count - 1].x = measure
                watches[watches.count - 1].oncePerTurn = once
            } else if measure != nil || once {
                // Jen obecné spouštěče umí X z permanentu a „jednou za tah“; jinde by to bylo nepřesné.
                return false
            }
            return true
        }
        return isHarmless(text)
    }

    /// Schopnost ze hřbitova; `nil` = odstavec takovou schopností není (nebo jí engine nerozumí).
    private func readGraveyardAbility(_ text: String) -> GraveyardAbility? {
        if let match = Patterns.graveyardKeyword.first(text) {
            let cost = EngineCost(match[2])
            switch match[1] {
            case "unearth": return isCreature ? GraveyardAbility(cost: cost, kind: .unearth) : nil
            case "embalm": return GraveyardAbility(cost: cost, kind: .embalm(eternalize: false))
            case "eternalize": return GraveyardAbility(cost: cost, kind: .embalm(eternalize: true))
            case "encore": return GraveyardAbility(cost: cost, kind: .encore)
            case "scavenge": return GraveyardAbility(cost: cost, kind: .scavenge)
            default: return nil
            }
        }
        if let match = Patterns.graveyardExile.first(text) {
            let effects = parseEffects(match[2])
            return effects.isEmpty || text.contains("activate only if") ? nil : GraveyardAbility(cost: EngineCost(match[1]), kind: .exileFor(effects))
        }
        if let match = Patterns.graveyardReturn.first(text), !text.contains("activate only if") {
            return GraveyardAbility(cost: EngineCost(match[1]), kind: .returnSelf(toBattlefield: match[2] == "the battlefield"))
        }
        return nil
    }

    /// Druh kouzla ve „whenever you cast a/an [druh] spell“: typy, barvy, vícebarevné, bezbarvé, podtyp.
    private mutating func readCastFilter(_ what: String) -> Bool {
        switch what {
        case "": return true
        case "noncreature": castExcept = .creature; return true
        case "instant or sorcery": castOnly = [.instant, .sorcery]; return true
        case "historic": castHistoric = true; return true
        case "adventure instant or sorcery": castOnly = [.instant, .sorcery]; castAdventure = true; return true
        default: break
        }
        let colorNames: [String: ManaMask] = [
            "white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green,
        ]
        let words = what.split(separator: " ").map(String.init).filter { $0 != "or" && $0 != "and" }
        for word in words {
            if let color = colorNames[word] {
                castColors |= color
            } else if word == "multicolored" {
                castMulticolored = true
            } else if word == "colorless" {
                castColorless = true
            } else if ["creature", "artifact", "enchantment", "instant", "sorcery", "planeswalker"].contains(word) {
                castOnly.formUnion(cardTypes(word))
            } else if words.count == 1, !["legendary", "historic", "kicked", "modified", "outlaw", "party", "permanent", "nonland"].contains(word),
                      !word.hasPrefix("non") {
                castSubtypes.append(word)
            } else {
                return false
            }
        }
        return true
    }

    private func anthem(_ other: String, _ kind: String, keywords: String) -> Anthem? {
        let word = kind.trimmingCharacters(in: .whitespaces)
        var anthem = Anthem(keywords: Abilities.parse(keywords), othersOnly: !other.isEmpty)
        if word == "tapped" || word == "untapped" {
            // Saryth: jen schopnosti, bonus k síle by závisel na klepnutí i mezi přepočty.
            guard !anthem.keywords.isEmpty else { return nil }
            anthem.tappedOnly = word == "tapped"
            anthem.untappedOnly = word == "untapped"
            return anthem
        }
        if word == "attacking" || word == "colorless" {
            guard onlyKeywords(keywords) else { return nil }
            anthem.attackingOnly = word == "attacking"
            anthem.colorlessOnly = word == "colorless"
            return anthem
        }
        if ["attacking", "blocking", "enchanted", "equipped"].contains(word) { return nil }
        // Schopnosti musí být jen výčet známých schopností („first strike and equip abilities … cost less“ ne).
        if !onlyKeywords(keywords) { return nil }
        // Barva, legendární, historický, artefakt, netoken: přesný filtr; jiné přívlastky (snow, outlaw…) neumíme.
        if ["white", "blue", "black", "red", "green", "legendary", "historic", "artifact", "enchantment", "nontoken"].contains(word) {
            anthem.kind = permanentFilter(word)
            return anthem
        }
        if ["colorless", "snow", "multicolored", "monocolored", "outlaw", "modified", "nonland", "noncreature", "and"].contains(word) { return nil }
        if !word.isEmpty && !colorWords.contains(word) && !["token", "nontoken", "other"].contains(word) {
            anthem.subtype = word
        }
        if word == "other" { anthem.othersOnly = true }
        if word == "token" { anthem.tokensOnly = true }
        if word == "flying" {
            anthem.flyingOnly = true
            anthem.subtype = nil
        }
        return anthem
    }

    /// Na co platí sleva z „… spells you cast cost {N} less“; `nil` = druh, který engine nerozezná (barva, zvolený typ).
    private func costReduction(_ kind: String, notFromHand: Bool) -> CostReduction? {
        var reduction = CostReduction(notFromHand: notFromHand)
        let words = kind.replacingOccurrences(of: " spells and ", with: " and ").replacingOccurrences(of: " spells", with: "")
            .split(separator: " ").map(String.init).filter { $0 != "and" && $0 != "or" }
        let typeWords: [String: CardTypes] = [
            "instant": .instant, "sorcery": .sorcery, "artifact": .artifact, "enchantment": .enchantment,
            "creature": .creature, "planeswalker": .planeswalker,
        ]
        for word in words {
            if let type = typeWords[word] {
                reduction.types.insert(type)
            } else if word == "noncreature" {
                reduction.except.insert(.creature)
            } else if colorWords.contains(word) {
                // „White creature spells“: barvu engine nehlídá, balíček s takovou kartou je skoro celý v té barvě.
                continue
            } else if word == "colorless" || word == "multicolored" {
                return nil
            } else {
                reduction.subtypes.append(word)
            }
        }
        return reduction
    }

    /// Uloží efekty pod spouštěč podle začátku věty. `false` = spouštěč engine nezná.
    private mutating func store(trigger text: String, effects: [Effect]) -> Bool {
        guard let comma = text.firstIndex(of: ",") else { return false }
        let head = String(text[..<comma])
        if storeQueue(head: head, effects: effects) { return true }
        func add(_ event: TriggerEvent) { triggers[event, default: []] += effects }
        // Spouštěče na cizí krok nebo cizí akci: „that player“ / „they“ je hráč, který ho spustil. Engine ten údaj
        // do efektu nepředává, takže takovou větu raději nepřečte, než aby zranění nebo líznutí šlo jinému hráči.
        let body = text[text.index(after: comma)...]
        let mentionsTrigger = body.contains("that player") || body.contains(" they ") || body.contains(" their ") || body.contains("unless")
        let playerContext = ["at the beginning of each", "at the beginning of the end step", "whenever an opponent draws", "whenever an opponent discards",
                             "at the beginning of combat on each opponent's turn"].contains { head.hasPrefix($0) }
        if playerContext && mentionsTrigger { return false }
        func starts(_ prefixes: String...) -> Bool { prefixes.contains { head.hasPrefix($0) } }
        if starts("when you cast ~") {
            // Spouštěč při seslání (Sauron, Lord of the Rings): engine ho vyhodnotí při příchodu.
            add(.etb)
        } else if starts("when ~ enters", "whenever ~ enters") {
            add(.etb)
            if head.contains("or attacks") { add(.attack) }
            if head.contains("or dies") || head.contains("or leaves") { add(.dies) }
        } else if starts("whenever ~ attacks", "whenever ~ and at least") {
            add(.attack)
        } else if starts("when ~ dies", "whenever ~ dies", "when ~ leaves the battlefield", "when ~ is put into a graveyard from the battlefield") {
            add(.dies)
        } else if starts("at the beginning of your upkeep", "at the beginning of combat on your turn", "at the beginning of your precombat main phase",
                         "at the beginning of your draw step", "at the beginning of your first main phase") {
            add(.upkeep)
        } else if starts("at the beginning of each upkeep", "at the beginning of each player's upkeep", "at the beginning of each combat") {
            add(.eachUpkeep)
        } else if starts("at the beginning of each opponent's upkeep", "at the beginning of combat on each opponent's turn") {
            add(.opponentUpkeep)
        } else if starts("at the beginning of your end step", "at the beginning of your second main phase", "at the beginning of your postcombat main phase",
                         "at the beginning of each of your postcombat main phases") {
            add(.endStep)
        } else if starts("at the beginning of each end step", "at the beginning of the end step", "at the beginning of each player's end step") {
            add(.eachEndStep)
        } else if starts("at the beginning of each opponent's end step") {
            add(.opponentEndStep)
        } else if head == "whenever ~ is dealt damage" || head == "enrage — whenever ~ is dealt damage" {
            add(.dealtDamage)
        } else if head == "whenever ~ blocks" {
            add(.blocks)
        } else if head == "whenever ~ becomes blocked" {
            add(.becomesBlocked)
        } else if head == "whenever ~ blocks or becomes blocked" {
            add(.blocks)
            add(.becomesBlocked)
        } else if head == "whenever you discard a card" || head == "whenever you cycle or discard a card" {
            add(.discard)
        } else if head == "whenever an opponent discards a card" {
            add(.opponentDiscards)
        } else if head == "whenever an opponent draws a card" {
            add(.opponentDraws)
        } else if starts("whenever ~ deals combat damage to a player", "whenever ~ deals combat damage to an opponent",
                         "whenever ~ deals combat damage to one or more", "whenever ~ deals damage to a player", "whenever ~ deals damage to an opponent") {
            add(.combatDamage)
        } else if starts("whenever equipped creature deals combat damage to a player", "whenever enchanted creature deals combat damage to a player",
                         "whenever equipped creature deals combat damage to an opponent", "whenever enchanted creature deals damage to a player") {
            add(.hostCombatDamage)
        } else if starts("whenever equipped creature attacks", "whenever enchanted creature attacks") {
            add(.hostAttacks)
        } else if starts("whenever equipped creature dies", "when enchanted creature dies", "whenever enchanted creature dies") {
            add(.hostDies)
        } else if starts("whenever one or more creatures you control deal combat damage to a player",
                         "whenever one or more creatures you control deal combat damage to one or more") {
            add(.groupCombatDamage)
        } else if let match = Patterns.groupDamage.first(head) {
            let word = singular(match[1].replacingOccurrences(of: " creatures", with: "").replacingOccurrences(of: " creature", with: ""))
            guard !colorWords.contains(word) || word == "artifact" || word == "colorless" else { return false }
            groupDamageFilter = word
            add(.groupCombatDamage)
        } else if starts("whenever a creature you control with a +1/+1 counter on it deals combat damage to a player") {
            teamDamageCountersOnly = true
            add(.teamCombatDamage)
        } else if starts("whenever a creature you control deals combat damage to a player",
                         "whenever a creature you control deals combat damage to an opponent") {
            add(.teamCombatDamage)
        } else if starts("whenever a land enters under your control", "whenever a land you control enters") {
            add(.landfall)
        } else if starts("whenever another creature enters under your control", "whenever a creature enters under your control",
                         "whenever another creature you control enters", "whenever a creature you control enters", "whenever a nontoken creature enters under your control", "whenever another nontoken creature you control enters",
                         "whenever a nontoken creature you control enters", "whenever a creature you control with power", "whenever another creature you control with power",
                         "whenever ~ or another creature you control enters",
                         "whenever ~ or another creature enters under your control") {
            add(.creatureEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if let match = Patterns.tribalEnters.first(head),
                  !["artifact", "enchantment", "land", "permanent", "token", "nontoken", "white", "blue", "black", "red", "green", "colorless"].contains(match[1]) {
            entersFilter = singular(match[1])
            add(.creatureEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if starts("whenever an artifact you control enters", "whenever another artifact you control enters", "whenever an artifact enters under your control",
                         "whenever one or more artifacts you control enter", "whenever ~ or another artifact you control enters") {
            add(.artifactEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if starts("whenever an enchantment you control enters", "whenever another enchantment you control enters",
                         "whenever an enchantment enters under your control", "whenever ~ or another enchantment you control enters") {
            add(.enchantmentEnters)
            if head.hasPrefix("whenever ~ or another") { add(.etb) }
        } else if let match = Patterns.tribalDies.first(head), !["creature", "nontoken", "artifact", "permanent", "token"].contains(match[1]) {
            diesFilter = singular(match[1])
            add(.creatureDies)
        } else if starts("whenever another creature you control dies", "whenever a creature you control dies",
                         "whenever ~ or another creature you control dies",
                         "whenever a nontoken creature you control dies", "whenever another nontoken creature you control dies") {
            add(.creatureDies)
            if head.hasPrefix("whenever ~ or another") { add(.dies) }
        } else if starts("whenever a commander an opponent controls dies", "whenever a commander an opponent controls is put into") {
            add(.opponentCommanderDies)
        } else if starts("when ~ becomes monstrous") {
            add(.becomesMonstrous)
        } else if starts("whenever the ring tempts you", "whenever you choose a creature as your ring-bearer") {
            add(.ringTempts)
        } else if starts("whenever an army you control deals combat damage to a player", "whenever an army you control deals combat damage to an opponent") {
            add(.armyCombatDamage)
        } else if starts("whenever you attack") {
            add(.youAttack)
        } else if starts("whenever you gain life") {
            add(.gainLife)
        } else if starts("whenever you draw a card", "whenever you draw your second card") {
            add(.drawCard)
        } else if starts("whenever an opponent casts a spell", "whenever an opponent casts an instant or sorcery spell",
                         "whenever an opponent casts a noncreature spell", "whenever a player casts a spell") {
            add(.opponentCasts)
            if head.hasPrefix("whenever a player") { add(.cast) }
        } else if var watch = watchHead(head) {
            // Odchod z bojiště nese stav odcházejícího objektu („if it was attacking“, „otherwise“), který engine
            // efektu nepředává: takovou větu raději nepřečte, než aby provedl obě větve.
            if watch.event == .leaves, body.contains("if it was") || body.contains("otherwise") { return false }
            watch.effects = effects
            watches.append(watch)
            if head.hasPrefix("whenever ~ or ") {
                switch watch.event {
                case .enters: add(.etb)
                case .dies: add(.dies)
                case .attacks: add(.attack)
                case .leaves: leavesEffects += effects
                case .becomesTapped, .sacrificed: break
                }
            }
        } else {
            return false
        }
        return true
    }

    private mutating func readCounter(_ text: String) {
        guard let match = Patterns.counterSpell.first(text) else { return }
        var spec = CounterSpec()
        let what = match[1]
        if what.contains("noncreature") {
            spec.except = .creature
        } else if what.contains("creature") {
            spec.only = .creature
        } else if what.contains("instant") || what.contains("sorcery") {
            spec.only = [.instant, .sorcery]
        } else if what.contains("artifact") || what.contains("enchantment") {
            spec.only = cardTypes(what)
        }
        if let pays = Patterns.unlessPays.first(text) { spec.unlessPays = Int(pays[1]) ?? 3 }
        counter = spec
    }

    /// Řádek jen ze schopností ze slovníku („Flying, vigilance“, „Ward {2}“, „Cycling {2}“).
    private mutating func isKeywordLine(_ text: String) -> Bool {
        // Ochrana před barvami a landwalk na základní typ engine v boji hraje (CR 702.16, 702.14).
        for part in text.split(separator: ",").map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }) {
            if part.hasPrefix("protection from "), let colors = protectionColorList(String(part.dropFirst("protection from ".count))) {
                protectionColors |= colors
            } else if let land = ["islandwalk": "island", "swampwalk": "swamp", "forestwalk": "forest", "mountainwalk": "mountain",
                                  "plainswalk": "plains"][part] {
                landwalk.append(land)
            }
        }
        // Schopnost s nákladem nebo parametrem („cycling {2}“, „flashback—{1}{u}, pay 3 life“, „ward {2}“).
        let head = text.split(whereSeparator: { $0 == " " || $0 == "—" || $0 == "." }).prefix(2).map(String.init)
        if let first = head.first {
            let two = head.joined(separator: " ")
            let listed = minorKeywords.contains(first) || minorKeywords.contains(two) || first.hasSuffix("cycling") || first.hasSuffix("walk")
            if listed && (text.count <= 40 || text.contains("{") && text.count <= 90 || text.contains("—") && text.count <= 90) {
                if playedKeywords.contains(first) { keywords.formUnion(Abilities.parse(first)) }
                return true
            }
        }
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return false }
        var found: Abilities = []
        for part in parts {
            let cleaned = part.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let words = cleaned.split(separator: " ").map(String.init)
            guard let first = words.first, words.count <= 4 else { return false }
            let two = words.prefix(2).joined(separator: " ")
            if playedKeywords.contains(cleaned) || playedKeywords.contains(two) || playedKeywords.contains(first) {
                found.formUnion(Abilities.parse(cleaned))
            } else if !(minorKeywords.contains(cleaned) || minorKeywords.contains(two) || minorKeywords.contains(first)) {
                return false
            }
        }
        keywords.formUnion(found)
        return true
    }
}

/// „red“, „white and from blue“, „black and from red“ → barvy; `nil` = něco jiného než barvy (everything, creatures …).
private func protectionColorList(_ text: String) -> ManaMask? {
    let names = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    var mask: ManaMask = 0
    for part in text.components(separatedBy: " and from ") {
        guard let color = names[part] else { return nil }
        mask |= color
    }
    return mask
}

private extension Rx {
    /// Text bez výskytů vzoru (připomínky v závorkách).
    func regex(_ text: String) -> String {
        var result = text
        while let match = first(result), !match[0].isEmpty, let range = result.range(of: match[0]) {
            result.removeSubrange(range)
        }
        return result
    }
}

private extension Set where Element == String {
    /// Seznam se smí opakovat (literál množiny s duplicitou by spadl).
    init(arrayLiteralWithDuplicates items: [String]) {
        self.init(items)
    }
}

/// Obecná hlavička spouštěče: „whenever [~ or] [a / an / another / one or more] [other] [druh] [you control / an opponent controls] [udělá]“.
func watchHead(_ head: String) -> Watch? {
    if head == "whenever ~ becomes tapped" || head == "whenever ~ attacks or becomes tapped" {
        return Watch(event: .becomesTapped, selfOnly: true, effects: [])
    }
    if let match = Patterns.sacrificeHead.first(head), var filter = permanentFilter(match[4]) {
        filter.other = match[2] == "another " || !match[3].isEmpty
        let whose: Watch.Whose = match[1] == "you" ? .you : match[1] == "an opponent" ? .opponent : .any
        return Watch(event: .sacrificed, whose: whose, filter: filter, batch: match[2] == "one or more ", effects: [])
    }
    // „… with mana value 4 or greater enters“: podmínka na hodnotu, zbytek jako obvykle.
    var head = head
    var minValue: Int?
    if let range = head.range(of: #" with mana value (\d+) or greater"#, options: .regularExpression) {
        minValue = Int(head[range].filter(\.isNumber))
        head.removeSubrange(range)
    }
    var maxValue: Int?
    if let range = head.range(of: #" with mana value (\d+) or less"#, options: .regularExpression) {
        maxValue = Int(head[range].filter(\.isNumber))
        head.removeSubrange(range)
    }
    guard let match = Patterns.watchHead.first(head) else { return nil }
    let event: Watch.Event
    switch match[8] {
    case "enters", "enter": event = .enters
    case "dies", "die", "is put into a graveyard from the battlefield", "are put into a graveyard from the battlefield": event = .dies
    case "attacks", "attack": event = .attacks
    case "becomes tapped", "become tapped": event = .becomesTapped
    case "leaves the battlefield", "leave the battlefield": event = .leaves
    default: return nil
    }
    guard var filter = permanentFilter(match[4]) else { return nil }
    filter.minValue = minValue
    filter.maxValue = maxValue
    filter.other = match[2] == "another" || !match[3].isEmpty || !match[1].isEmpty
    if let minimum = Int(match[7]) { filter.minValue = minimum }
    if match[6].contains("counter") { filter.countersOnly = true }
    if (match[8] == "dies" || match[8] == "die") && filter.types.isEmpty && filter.subtypes.isEmpty { filter.types = .creature }
    let batch = match[2] == "one or more"
    var whose: Watch.Whose = .any
    switch match[5] + match[9] {
    case "you control", "your": whose = .you
    case "an opponent controls", "your opponents control", "you don't control", "an opponent's": whose = .opponent
    case "": whose = .any
    default: return nil
    }
    return Watch(event: event, whose: whose, filter: filter, batch: batch, effects: [])
}

/// „creature“, „nontoken creatures“, „artifact or creature“, „knight“, „creature token“ … → filtr; `nil` = neznámé slovo.
func permanentFilter(_ phrase: String) -> PermanentFilter? {
    var filter = PermanentFilter()
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "land": .land, "planeswalker": .planeswalker,
    ]
    var phrase = phrase
    // „1/1 creature“: přesná síla a odolnost (CR 208).
    if let range = phrase.range(of: #"^\d+/\d+ "#, options: .regularExpression) {
        let numbers = phrase[range].dropLast().split(separator: "/").compactMap { Int($0) }
        filter.exactPower = numbers.first
        filter.exactToughness = numbers.last
        phrase = String(phrase[range.upperBound...])
    }
    // „creature with flying“: schopnost permanentu (CR 702); jiné „with …“ (síla, žetony) tady nečteme.
    if let range = phrase.range(of: #" with ([a-z ]+)$"#, options: .regularExpression) {
        let keywords = Abilities.parse(String(phrase[range].dropFirst(" with ".count)))
        guard !keywords.isEmpty else { return nil }
        filter.keywords = keywords
        phrase.removeSubrange(range)
    }
    let words = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    // Slova, která nejsou podtyp: věta je složitější, než filtr umí.
    let notSubtypes: Set<String> = [
        "with", "without", "that", "you", "control", "controls", "of", "the", "card", "cards", "spell", "spells", "your", "other",
        "another", "each", "from", "this", "turn", "power", "toughness", "counter", "counters", "mana", "value", "greater", "less",
        "named", "chosen", "type", "among", "its", "their", "has", "have", "are", "is", "not", "one", "two", "three", "more",
        "transformed", "basic", "face-down", "double-faced", "unspent", "all", "any", "in", "on", "attached", "to", "it", "him", "her",
    ]
    if words.contains(where: { notSubtypes.contains($0) || ($0.hasPrefix("non") && !["nontoken", "nonland", "noncreature"].contains($0)) }) {
        return nil
    }
    filter.any = words.contains("or") || words.contains("and") || words.contains("and/or")
    for raw in words where !["or", "and", "and/or"].contains(raw) {
        let word = raw == "creatures" || raw == "artifacts" || raw == "enchantments" || raw == "lands" || raw == "planeswalkers"
            || raw == "permanents" || raw == "tokens" ? String(raw.dropLast()) : raw
        if let type = typeWords[word] {
            filter.types.insert(type)
        } else if word == "permanent" {
            continue
        } else if word == "nontoken" {
            filter.nontoken = true
        } else if word == "legendary" {
            filter.legendary = true
        } else if word == "historic" {
            filter.historic = true
        } else if word == "token" {
            filter.tokenOnly = true
        } else if let color = ["white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"][word] {
            filter.colors |= ManaBit.mask([color])
        } else if word.count > 2, word.allSatisfy({ $0.isLetter || $0 == "-" }),
                  !["white", "blue", "black", "red", "green", "colorless", "legendary", "nonland", "noncreature", "snow", "multicolored",
                    "monocolored", "attacking", "blocking", "tapped", "untapped", "historic", "modified", "outlaw", "equipped", "enchanted"].contains(word) {
            filter.subtypes.append(singular(raw))
        } else {
            return nil
        }
    }
    // Víc podtypů bez „or“ dává smysl jen u jedné bytosti („elf warrior“); víc než dva je spíš nepochopená věta.
    if filter.subtypes.count > 2 && !filter.any { return nil }
    return filter
}

/// Odtrhne větu „Activate only …“ (CR 602.5b) od efektu. `nil` = podmínka, kterou engine neumí ověřit (schopnost se pak
/// nečte, aby ji AI nepoužívala, kdy nesmí).
func activationLimit(_ body: String) -> (String, ActivationLimit?)? {
    guard let range = body.range(of: "activate only ") else { return (body, nil) }
    let effect = String(body[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
    let rest = String(body[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    var limit: ActivationLimit?
    for part in rest.components(separatedBy: " and ") where !part.isEmpty {
        let clause = part.hasPrefix("only ") ? String(part.dropFirst(5)) : part
        switch clause {
        case "as a sorcery", "once each turn", "during your turn", "once":
            continue
        default:
            guard clause.hasPrefix("if "), limit == nil, let condition = activationCondition(String(clause.dropFirst(3))) else { return nil }
            limit = condition
        }
    }
    return (effect, limit)
}

/// Podmínka za „if“ (CR 602.5b), kterou engine umí ověřit; `nil` = neumí.
func activationCondition(_ condition: String) -> ActivationLimit? {
    if let match = Patterns.limitPower.first(condition) {
        return .totalPower(Int(match[1]) ?? 1)
    }
    if let match = Patterns.limitOpponentDamage.first(condition) {
        return .opponentDealtDamage(number(match[1]))
    }
    if let match = Patterns.limitAttackedWith.first(condition) {
        return .attackedWith(number(match[1]))
    }
    if let match = Patterns.limitControls.first(condition), let filter = permanentFilter(match[2]) {
        let count = match[1]
        return count == "no" ? .controls(filter, minimum: 0, maximum: 0)
            : .controls(filter, minimum: ["a", "an"].contains(count) ? 1 : number(count), maximum: nil)
    }
    if let match = Patterns.condOpponentControls.first(condition), let filter = permanentFilter(match[2]) {
        return .opponentControls(filter, minimum: ["a", "an"].contains(match[1]) ? 1 : number(match[1]))
    }
    if let match = Patterns.condGraveyard.first(condition) {
        let kind = match[2].trimmingCharacters(in: .whitespaces)
        let types: CardTypes
        switch kind {
        case "": types = []
        case "instant and/or sorcery": types = [.instant, .sorcery]
        default:
            guard let parsed = Optional(cardTypes(kind)), !parsed.isEmpty else { return nil }
            types = parsed
        }
        return .graveyardCards(minimum: number(match[1]), types: types, opponent: false)
    }
    if let match = Patterns.condOpponentGraveyard.first(condition) {
        return .graveyardCards(minimum: number(match[1]), types: [], opponent: true)
    }
    if let match = Patterns.condGraveyardTypes.first(condition) { return .graveyardCardTypes(number(match[1])) }
    if let match = Patterns.condLife.first(condition) { return .lifeAtLeast(number(match[1])) }
    if let match = Patterns.condHand.first(condition), let count = numberWords[match[1]] {
        return match[2] == "more" ? .cardsInHand(minimum: count, maximum: nil) : .cardsInHand(minimum: nil, maximum: count)
    }
    if let match = Patterns.condLifeAbove.first(condition) { return .lifeAboveStart(number(match[1])) }
    if let match = Patterns.condOpponentLife.first(condition) { return .opponentLifeAtMost(number(match[1])) }
    if let match = Patterns.condSpellsCast.first(condition) { return .spellsCast(number(match[1])) }
    if let match = Patterns.condSameName.first(condition) { return .sameNameLands(number(match[1])) }
    switch condition {
    case "you attacked this turn", "you attacked with a creature this turn": return .attackedWith(1)
    case "an opponent controls more lands than you": return .opponentMoreLands
    case "you have no cards in hand": return .emptyHand
    case "you created a token this turn": return .createdToken
    case "you control your commander": return .controlsCommander
    case "you're the monarch", "you are the monarch": return .monarch
    case "you cast ~ during your main phase", "you cast this spell during your main phase": return .mainPhase
    default: return nil
    }
}

/// Náklad aktivované schopnosti po částech oddělených čárkou; `nil` = některé části engine nerozumí.
func activationCost(_ text: String) -> Activated? {
    var ability = Activated(effects: [])
    var mana = ""
    for raw in text.components(separatedBy: ", ") {
        let part = raw.trimmingCharacters(in: .whitespaces)
        if part.hasPrefix("{"), part.hasSuffix("}") {
            ability.tap = ability.tap || part.contains("{t}")
            mana += part.replacingOccurrences(of: "{t}", with: "")
            // Jiné symboly než mana ({q}, {e}) engine neumí zaplatit.
            if part.contains("{q}") || part.contains("{e}") { return nil }
        } else if let energy = Patterns.energyCost.first(part) {
            ability.extra.append(.payEnergy(energy[1].isEmpty ? number(energy[2]) : energy[1].components(separatedBy: "{e}").count - 1))
        } else if part == "sacrifice ~" {
            ability.sacrifice = true
        } else if part == "exile ~" {
            ability.extra.append(.exileSelf)
        } else if part == "pay life equal to the number of colors in your commanders' color identity" {
            ability.extra.append(.payLifeByCommanderColors)
        } else if let life = Patterns.lifeCost.first(part) {
            ability.extra.append(.payLife(Int(life[1]) ?? 1))
        } else if part == "discard a card" {
            ability.extra.append(.discard(1))
        } else if part == "discard a land card" || part == "discard a creature card" || part == "discard an artifact card" {
            ability.extra.append(.discardKind(part.contains("land") ? .land : part.contains("creature") ? .creature : .artifact))
        } else if part == "discard two cards" || part == "discard three cards" {
            ability.extra.append(.discard(part == "discard two cards" ? 2 : 3))
        } else if let named = Patterns.namedCost.first(part) {
            ability.extra.append(.removeNamed(named[2], number(named[1])))
            if !named[3].isEmpty { ability.sacrifice = true }
        } else if let counters = Patterns.counterCost.first(part) {
            ability.extra.append(.removeCounters(number(counters[1])))
        } else if let match = Patterns.sacrificeCost.first(part), var filter = permanentFilter(match[3]) {
            filter.other = !match[2].isEmpty
            ability.extra.append(.sacrifice(filter, count: number(match[1])))
        } else if let match = Patterns.tapCost.first(part), var filter = permanentFilter(match[2]) {
            filter.other = true
            ability.extra.append(.tapUntapped(filter, count: number(match[1])))
        } else if let extra = queueCost(part) {
            ability.extra += extra.costs
            if extra.sacrificeSelf { ability.sacrifice = true }
        } else {
            return nil
        }
    }
    ability.cost = EngineCost(mana)
    return ability
}

/// „white“, „aura, equipment, or vehicle“, „multicolored“, „historic“, „instant or sorcery“, „cat“ … → filtr kouzla.
func spellFilter(_ phrase: String) -> SpellFilter? {
    var filter = SpellFilter()
    let colorLetters: [String: ManaMask] = ["white": ManaBit.white, "blue": ManaBit.blue, "black": ManaBit.black, "red": ManaBit.red, "green": ManaBit.green]
    let typeWords: [String: CardTypes] = [
        "creature": .creature, "artifact": .artifact, "enchantment": .enchantment, "instant": .instant, "sorcery": .sorcery,
        "planeswalker": .planeswalker, "land": .land, "battle": .battle,
        "permanent": [.creature, .artifact, .enchantment, .planeswalker, .land, .battle],
    ]
    let all = phrase.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
    filter.any = all.contains("or") || all.contains("and/or") || phrase.contains(",")
    let words = all.filter { !["or", "and", "and/or", "a", "an"].contains($0) }
    guard !words.isEmpty else { return nil }
    for word in words {
        if let color = colorLetters[word] {
            filter.colors |= color
        } else if let type = typeWords[word] {
            filter.types.formUnion(type)
        } else if word.hasPrefix("non"), let type = typeWords[String(word.dropFirst(3))] {
            filter.except.formUnion(type)
        } else if word == "multicolored" {
            filter.multicolored = true
        } else if word == "colorless" {
            filter.colorless = true
        } else if word == "historic" {
            filter.historic = true
        } else if word.count > 2, word.allSatisfy({ $0.isLetter || $0 == "-" }),
                  !["spell", "spells", "first", "second", "each", "turn", "with", "that", "your", "from", "this", "mana", "value",
                    "kicked", "legendary", "modified", "target", "targets"].contains(word) {
            filter.subtypes.append(singular(word))
        } else {
            return nil
        }
    }
    return filter
}
