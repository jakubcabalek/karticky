import Foundation

// Regulární výrazy, podle kterých engine čte text karet (EngineParse.swift).

enum Patterns {
    static let reminder = Rx(#"\([^)]*\)"#)
    static let tappedUnlessLand = Rx(
        #"enters tapped unless you control an? (plains|island|swamp|mountain|forest)(?: or an? (plains|island|swamp|mountain|forest))?\."#
    )
    static let sharedDraw = Rx("you and (?:target opponent|target player|that player) each draw (\(amountPattern)|that many) cards?")
    static let counterSpell = Rx(#"counter target ([a-z, ]*?)spell"#)
    static let unlessPays = Rx(#"unless (?:its controller|that player|they) pays? \{(\d+|x)\}"#)
    static let destroyAll = Rx(#"(destroy|exile) (?:all|each) (?:other )?([^.]*?)(?:\.|$)"#)
    static let destroyTarget = Rx(
        "(destroy|exile) ((?:up to )?(?:\(amountPattern)) )?(?:another )?(?:other )?target ([^.,]*?)(?:\\.|,|$| and | unless | if | at | or )"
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
    static let bounce = Rx("return ((?:up to )?(?:\(amountPattern)) )?(?:another )?target ([^.]*?) to (?:its|their) owner's hand")
    static let bounceAll = Rx(#"return (?:all|each) ([^.]*?) to (?:its|their) owner'?s'? hands?"#)
    static let edict = Rx(
        #"(each opponent|target opponent|target player|each player|each other player) sacrifices (a|an|one|two|three) ([^.]*?)(?:\.|$)"#
    )
    static let steal = Rx(#"gain control of (?:x |up to \w+ |\w+ )?target ([^.]*?)(?:\.|$| until| for as long)"#)
    static let draw = Rx(
        "(you |each player |target player |each opponent |that player |its controller |they |target opponent )?"
            + "draws? (\(amountPattern)|that many) (?:additional )?cards?"
    )
    static let opponentsDiscard = Rx(
        "(?:each opponent|target opponent|target player|each player|each other player) discards (\(amountPattern)|their hand)"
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
    static let amass = Rx("amass (?:([a-z]+) )?(\(amountPattern))")
    static let selfDiscard = Rx("(?:^|then |, |and )discard (\(amountPattern)) cards?")
    static let opponentsLose = Rx(#"each (?:opponent|other player) loses (x|\d+) life"#)
    static let targetLoses = Rx(#"target (?:player|opponent) loses (x|\d+) life"#)
    static let gain = Rx(#"(?:you gain|target player gains) (x|\d+) life(?! for each)"#)
    static let selfLoses = Rx(#"you lose (\d+) life"#)
    static let tokens = Rx(
        "creates? (\(amountPattern)) (?:tapped )?(?:and attacking )?(?:legendary )?(\\d+|x)/(\\d+|x) ([^.]*?)creature tokens?"
            + #"(?: with ([^.]*?))?(?:\.|$|, | and | for each| that| named| attached| equal to)"#
    )
    static let flicker = Rx(#"(?:^|, )exile (~|it|(?:(up to (?:one|two) |another |other )*target |up to (?:one|two) (?:other )?target )([^.]*?))(?:, then|\.) return (?:it|that card|them|those cards) to the battlefield( tapped)? under (its owner's|their owners?'?s?|your) control( with a \+1/\+1 counter on it)?( at the beginning of the next end step)?\.$"#)
    static let altCost = Rx(#"^(if it's not your turn, )?you may (.+?) rather than pay ~'s mana cost\.$"#)
    static let exileFromHand = Rx(#"^exile (a|an|one|two|three) (white|blue|black|red|green) cards? from your hand$"#)
    static let artifactToken = Rx("creates? (\(amountPattern)) (?:tapped )?(clue|food|blood) tokens?")
    static let investigate = Rx(#"(?:^|, |then |\. |and )investigates?(?: (twice|three times))?"#)
    static let treasure = Rx("creates? (\(amountPattern)) (?:tapped )?treasure tokens?")
    static let searchLand = Rx(
        "search your library for (?:(up to )?(\(amountPattern)) )?(?:basic |snow )?"
            + "(?:land|forest|plains|island|swamp|mountain|gate|desert|cave)"
    )
    static let search = Rx(#"search your library for (?:a|an|up to (?:one|two|three)|two|three) ([^.,]*?)cards?"#)
    static let landFromHand = Rx("put (?:(up to )?(\(amountPattern)) )?land cards? from your hand onto the battlefield")
    static let extraLand = Rx(#"(?:you may )?play (an|one|two|three) additional lands? on each of your turns"#)
    static let plusCounters = Rx(
        "put (\(amountPattern)) \\+1/\\+1 counters? on "
            + "(target creature|each (?:other )?(?:[a-z]+ )?creature you control|each (?:other )?[a-z]+ you control|~|it|that creature|"
            + "up to (?:one|two) target creatures?|another target creature|each of up to (?:one|two|three) target creatures)"
    )
    static let enterCounters = Rx("enters with (\(amountPattern)) \\+1/\\+1 counters? on it")
    static let raise = Rx(
        #"return (?:up to (?:one|two|three) )?(?:another )?target ((?:[^.]*? )?)cards?( with [^.]*?)? from (your|a|any) graveyard to (your hand|the battlefield|its owner's hand)( tapped)?"#
    )
    static let graveyardMaxValue = Rx(#"^with mana value (\d+) or less$"#)
    static let graveyardMaxPower = Rx(#"^with power (\d+) or less$"#)
    static let reanimate = Rx(#"put target ([^.]*?) card( with [^.]*?)? from (your|a|any) graveyard onto the battlefield( tapped)?"#)
    static let millSelf = Rx("(?:^|, |then |\\. )(?:you )?mill (\(amountPattern)) cards?")
    static let scry = Rx(#"(?:^|, |then |\. |and )(scry|surveil) (\d+)"#)
    static let harmless = Rx(#"^(?:partner(?: with [^.]+)?|partner—[^.]+|choose a background|friends forever|doctor's companion|companion — [^.]+|~ can be your commander|a deck can have any number of cards named ~|(?:you may )?look at the top card of your library any time|play with the top card of your library revealed|(?:then )?shuffle(?: your library)?|(?:then )?(?:that player|its owner|their owners?|each player) shuffles?(?: (?:their|its|your) library)?)$"#)
    static let mill = Rx("(target player|target opponent|each opponent|each player|that player) mills? (\(amountPattern)|\\w+) cards?")
    static let dig = Rx("put (\(amountPattern)) (?:of them|of those cards|cards from among them) into your hand")
    static let minusCounters = Rx("put (\(amountPattern)) -1/-1 counters? on (target creature|each creature[^.]*|each other creature[^.]*)")
    static let castFromTop = Rx(#"^cast ([a-z ,]+?) spells(?: with power (\d+) or greater)? from the top of your library\.?$"#)
    static let copySpell = Rx(
        #"copy (target (?:instant or sorcery |instant |sorcery )?spell( you control| an opponent controls)?(?: with mana value \d+ or less)?|that spell(?: or ability)?)( twice)?"#
    )
    static let godDevotion = Rx(#"^as long as your devotion to (white|blue|black|red|green)(?: and (white|blue|black|red|green))? is less than (\w+), ~ isn't a creature\.?$"#)
    static let suspend = Rx(#"^suspend (\d+)—((?:\{[^}]+\})+)"#)
    static let kicker = Rx(#"^kicker ((?:\{[^}]+\})+)$"#)
    static let mutate = Rx(#"^mutate ((?:\{[^}]+\})+)\.?$"#)
    static let morph = Rx(#"^(morph|megamorph|disguise) ((?:\{[^}]+\})+)\.?$"#)
    static let manifest = Rx("(manifest dread|manifests?|cloaks?) (?:the top (?:(\(amountPattern)) )?cards? of (?:your|their) library|(twice))?")
    static let voteWill = Rx(
        #"each player votes for ([a-z' ]+?) or ([a-z' ]+?)\. if \1 gets more votes, (.+?)\. if \2 gets more votes or the vote is tied, (.+?)(?:\.|$)"#
    )
    static let voteDilemma = Rx(#"each player votes for ([a-z' ]+?) or ([a-z' ]+?)\. for each \1 vote, (.+?)\. for each \2 vote, (.+?)(?:\.|$)"#)
    static let energyCost = Rx("^pay (?:((?:\\{e\\})+)|(\(amountPattern)) \\{e\\})$")
    static let classLevel = Rx(#"^((?:\{[^}]+\})+): level (\d+)$"#)
    static let levelBand = Rx(#"^level (\d+)(?:-\d+|\+)$"#)
    static let bandStats = Rx(#"^(\d+)/(\d+)$"#)
    static let levelUp = Rx(#"^level up ((?:\{[^}]+\})+)$"#)
    static let becomesLevel = Rx(#"^when ~ becomes level (\d+), (.*)$"#)
    static let transformSelf = Rx(#"^(?:transform ~|exile ~, then return (?:him|her|it) to the battlefield transformed under (?:his|her|its) owner's control)\.?$"#)
    static let emblem = Rx(#"(you get|target opponent gets|each opponent gets|target player gets) an emblem with ((?:"[^"]*"(?: and )?)+)\.?"#)
    static let diceRow = Rx(#"^(\d+)(?:—(\d+))? \| (.*)$"#)
    static let rollDie = Rx(#"roll a d(\d+)\.?$"#)
    static let limitControls = Rx("^you control (\(amountPattern)|a|an|no) (?:or more )?([a-z ,/-]+?)$")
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
    static let energyGain = Rx("you get (?:((?:\\{e\\})+)|(\(amountPattern)) \\{e\\})")
    // Pojmenované žetony (CR 122): jméno je jedno slovo („charge“, „quest“, „shield“), ne +1/+1.
    static let enterNamed = Rx("^~ enters with (\(amountPattern)) ([a-z]+) counters? on it\\.?$")
    static let namedScaling = Rx(#"^~ gets \+1/\+1 for each ([a-z]+) counter on it\.?$"#)
    static let namedCost = Rx("^remove (\(amountPattern)) ([a-z]+) counters? from ~( and sacrifice it)?$")
    static let namedPut = Rx("put (\(amountPattern)) ([a-z]+) counters? on (~|it|target creature you control|target creature)(?:\\.|$| )")
    static let graveyardKeyword = Rx(#"^(unearth|embalm|eternalize|encore|scavenge) ((?:\{[^}]+\})+)\.?$"#)
    static let graveyardExile = Rx(#"^((?:\{[^}]+\})+), exile ~ from your graveyard: (.+)$"#)
    static let graveyardReturn = Rx(#"^((?:\{[^}]+\})+): return ~ from your graveyard to (your hand|the battlefield)(?: tapped)?\.?(?: activate only as a sorcery\.)?$"#)
    static let impulse = Rx("exile the top (?:(\(amountPattern)) )?cards? of your library")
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
    static let wheelDraw = Rx("draws? (\(amountPattern)) cards")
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
