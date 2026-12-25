import Foundation

// Schopnosti karty mimo samotné efekty: statické bonusy, aktivace a jejich náklady, spouštěče, nahrazení,
// vybavení, alternativní ceny a další pravidla, která z textu vyčte `EngineCard.init`.

/// Aktivovaná schopnost karty ve hřbitově: náklad many a co udělá.
struct GraveyardAbility: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// „Exile ~ from your graveyard: [efekty]“.
        case exileFor([Effect])
        /// Unearth (CR 702.84): zpět na bojiště s haste, na konci tahu do exilu, a kdyby odcházela jinam, jde do exilu.
        case unearth
        /// Embalm (CR 702.128) / eternalize (CR 702.129, 4/4): žeton jako kopie karty, karta do exilu.
        case embalm(eternalize: Bool)
        /// Encore (CR 702.141): za každého soupeře žeton kopie s haste, na konci tahu se obětuje.
        case encore
        /// Scavenge (CR 702.97): +1/+1 žetony podle síly karty na tvou bytost.
        case scavenge
        /// „Return ~ from your graveyard to your hand / the battlefield“.
        case returnSelf(toBattlefield: Bool)
    }
    var cost: EngineCost
    var kind: Kind
}

/// Hlasování o dvou možnostech (CR 701.38).
struct Vote: Hashable, Sendable {
    var labels: [String]
    var options: [[Effect]]
    /// Council's dilemma: efekt možnosti se provede za každý hlas pro ni.
    var dilemma = false
    /// Která možnost vyhraje při shodě („if … gets more votes or the vote is tied“).
    var tieWinner = 1
}

/// Jak dlouho jde zahrát kartu vyhoštěnou z vršku knihovny (impulse).
enum ImpulseWindow: Hashable, Sendable {
    /// „You may play that card this turn“, „until end of turn“.
    case thisTurn
    /// „Until the end of your next turn“, „until your next end step“.
    case nextTurn
    /// „For as long as it remains exiled“, „until you exile another card with ~“.
    case whileExiled
}

/// Která kouzla jde seslat z vršku knihovny (prázdné typy i podtypy = všechna).
struct TopCast: Hashable, Sendable {
    var types: CardTypes = []
    /// Podtypy malými písmeny („merfolk“, „aura“, „equipment“).
    var subtypes: [String] = []
    /// I bezbarvá kouzla (Mystic Forge).
    var colorless = false
    var minPower: Int?

    func allows(_ card: EngineCard) -> Bool {
        if card.isLand { return false }
        if let minimum = minPower, !card.isCreature || card.power < minimum { return false }
        if types.isEmpty && subtypes.isEmpty && !colorless { return true }
        if !types.isDisjoint(with: card.types) { return true }
        if subtypes.contains(where: card.isType) { return true }
        return colorless && card.cost.colored.isEmpty
    }
}

/// Trvalé posílení ostatních („Other Elf creatures you control get +1/+1“).
struct Anthem: Hashable, Sendable {
    var power = 0
    var toughness = 0
    var keywords: Abilities = []
    var othersOnly = false
    /// Jen bytosti tohohle typu (malými písmeny), `nil` = všechny.
    var subtype: String?
    var tokensOnly = false
    /// Jen bytosti s +1/+1 žetonem (Tuskguard Captain: „each creature you control with a +1/+1 counter on it has trample“).
    var countersOnly = false
    /// Jen bytosti s létáním (Sephara: „other creatures you control with flying have indestructible“).
    var flyingOnly = false
    /// Jen karta sama („~ gets +2/+2 as long as …“).
    var selfOnly = false
    /// Jen klepnuté / odklepnuté bytosti (jen schopnosti, ne síla).
    var tappedOnly = false
    var untappedOnly = false
    /// „Attacking creatures you control have …“ (Ohran Frostfang) a „colorless creatures you control get …“.
    var attackingOnly = false
    var colorlessOnly = false
    /// Podmínky: aspoň tolik životů, aspoň o tolik víc než na začátku, velitel na bojišti (lieutenant).
    var minLife: Int?
    var lifeAboveStart: Int?
    var needsCommander = false
    /// Schopnost many, kterou bonus dává („Slivers you control have "{T}: Add one mana of any color."“).
    var mana: ManaMask?
    /// „Goblins and Orcs you control have ward {2}“: ward s manou pro zasažené bytosti.
    var ward: Int?
    /// „As long as you control four or more artifacts“: počet aspoň tolik.
    var minCount: Count?
    var minCountValue = 0
    /// „As long as you control another artifact“: zdroj sám se do počtu nepočítá.
    var minCountOthers = false
    /// „During your turn, ~ has first strike“: jen v tahu ovladatele.
    var yourTurnOnly = false
    /// „White creatures you control“, „legendary creatures you control“: bytosti musí odpovídat filtru.
    var kind: PermanentFilter?
    /// Podmínka na zdroj: „as long as ~ is equipped / enchanted / monstrous“.
    var sourceState: SourceState?
    /// „As long as you've cast two or more noncreature spells this turn“.
    var minNoncreatureCasts: Int?
    /// Ostatní podmínky „as long as …“ (obecná podmínka, viz `ActivationLimit`).
    var general: ActivationLimit?
    /// Čí bytosti bonus zasáhne: vlastní (výchozí), soupeřů („creatures your opponents control get -1/-1“), všech.
    enum Scope: Hashable, Sendable { case yours, opponents, all }
    var scope: Scope = .yours
    /// „Creatures your opponents control lose flying“ (vrstva 6): schopnosti, které bytosti ztratí.
    var removesKeywords: Abilities = []
}

/// Stav zdroje, na kterém závisí statický bonus.
enum SourceState: String, Hashable, Sendable {
    case equipped, enchanted, monstrous
}

/// Statická schopnost karty ve hřbitově, která dává tvým bytostem klíčová slova.
struct GraveyardGrant: Hashable, Sendable {
    var keywords: Abilities
    var needsLand: String?
}

/// Sleva na kouzla („artifact spells you cast cost {1} less to cast“).
struct CostReduction: Hashable, Sendable {
    var amount = 1
    /// Na jaké typy kouzel (prázdné = všechna); `except` = kromě těchhle.
    var types: CardTypes = []
    var except: CardTypes = []
    /// Jen kouzla s některým z těchhle podtypů (malými písmeny).
    var subtypes: [String] = []
    /// Jen kouzla seslaná odjinud než z ruky (velitel ze zóny velitele, cascade …).
    var notFromHand = false
    /// Jen bytosti se silou aspoň tolik (Goreclaw: „with power 4 or greater“).
    var minPower: Int?

    func applies(to card: EngineCard, fromHand: Bool) -> Bool {
        if notFromHand && fromHand { return false }
        if let minPower, !card.isCreature || card.power < minPower { return false }
        if !types.isEmpty && types.isDisjoint(with: card.types) { return false }
        if !except.isDisjoint(with: card.types) { return false }
        if !subtypes.isEmpty && !subtypes.contains(where: card.subtypes.contains) { return false }
        return true
    }
}

/// Klon: permanent přijde jako kopie něčeho na bojišti.
enum CloneSource: Hashable, Sendable {
    case creature
    case opponentCreature
    case ownCreature
    case artifactOrCreature
    case artifact
}

/// Aktivovaná schopnost: náklad, klepnutí, obětování a efekty (věrnostní schopnosti planeswalkerů přes `loyalty`).
struct Activated: Hashable, Sendable {
    var cost = EngineCost()
    var tap = false
    var sacrifice = false
    var loyalty: Int?
    var effects: [Effect]
    /// Další části nákladu kromě many a tapnutí („sacrifice a creature“, „discard a card“, „pay 2 life“ …).
    var extra: [ExtraCost] = []
    /// „Activate only if …“ (CR 602.5b): podmínka, bez které schopnost aktivovat nejde.
    var limit: ActivationLimit?
}

/// Obecná podmínka stavu hry: „activate only if …“ (CR 602.5b), „as long as …“ u statických schopností
/// a „if …, [efekt]“ u kouzel a spouštěčů (i se slovem schopnosti jako metalcraft nebo ferocious, CR 207.2c).
/// „As a sorcery“, „only once each turn“ a „during your turn“ engine u aktivace splní vždy (AI aktivuje jen
/// ve své hlavní fázi a každý permanent jednou za tah), takže se nezapisují.
indirect enum ActivationLimit: Hashable, Sendable {
    /// „You control N or more [filtr]“ (`maximum`: „you control no creatures“ = nejvýš 0).
    case controls(PermanentFilter, minimum: Int, maximum: Int?)
    /// „Creatures you control have total power N or greater“.
    case totalPower(Int)
    /// „An opponent was dealt N or more damage this turn“ (Spinerock Knoll).
    case opponentDealtDamage(Int)
    /// „You attacked with N or more creatures this turn“ (Windbrisk Heights), „you attacked this turn“ (raid).
    case attackedWith(Int)
    /// „An opponent controls N or more [filtr]“.
    case opponentControls(PermanentFilter, minimum: Int)
    /// „An opponent controls more lands than you“.
    case opponentMoreLands
    /// „There are N or more [typ] cards in your graveyard“ (prázdné typy = všechny karty; `instantOrSorcery`:
    /// „instant and/or sorcery“, spell mastery), „an opponent has N or more cards in their graveyard“.
    case graveyardCards(minimum: Int, types: CardTypes, opponent: Bool)
    /// „There are N or more card types among cards in your graveyard“ (delirium, CR 207.2c).
    case graveyardCardTypes(Int)
    /// „You have N or more life“, „you have at least N life more than your starting life total“.
    case lifeAtLeast(Int)
    case lifeAboveStart(Int)
    /// „An opponent has N or less life“.
    case opponentLifeAtMost(Int)
    /// „You have no cards in hand“ (hellbent).
    case emptyHand
    /// „You've cast N or more spells this turn“.
    case spellsCast(Int)
    /// „You created a token this turn“.
    case createdToken
    /// „You control your commander“.
    case controlsCommander
    /// „You have seven or more / one or fewer cards in hand“.
    case cardsInHand(minimum: Int?, maximum: Int?)
    /// „You're the monarch“.
    case monarch
    /// „You control N or more lands with the same name“.
    case sameNameLands(Int)
    /// „You cast ~ during your main phase“ (addendum): engine sesílá sorcery rychlostí, takže platí v hlavní fázi.
    case mainPhase
}

/// Řádek tabulky výsledků hodu („10—19 | …“).
struct DiceRow: Hashable, Sendable {
    var low: Int
    var high: Int
    var effects: [Effect]
}

/// Úroveň Class (CR 716.2a): „{cost}: Level N“ a co karta na té úrovni umí.
struct ClassLevel: Sendable {
    var level: Int
    var cost: EngineCost
    var model: EngineCard
}

/// Pás úrovní karty s level up (CR 711.2): platí od `minimum` žetonů úrovně.
struct LevelBand: Sendable {
    var minimum: Int
    var model: EngineCard
}

/// Nemanová část nákladu aktivované schopnosti.
enum ExtraCost: Hashable, Sendable {
    /// Obětuj N permanentů daného druhu (jiných než zdroj, pokud `other`).
    case sacrifice(PermanentFilter, count: Int)
    case discard(Int)
    /// Odhoď kartu daného typu („discard a land card“).
    case discardKind(CardTypes)
    case payLife(Int)
    case payLifeByCommanderColors
    /// Sundej N žetonů +1/+1 ze zdroje.
    case removeCounters(Int)
    /// Vyhoď zdroj do exilu.
    case exileSelf
    /// Tapni N netapnutých permanentů daného druhu, které ovládáš.
    case tapUntapped(PermanentFilter, count: Int)
    /// Odklepni N klepnutých permanentů daného druhu, které ovládáš (Halo Fountain).
    case untapTapped(PermanentFilter, count: Int)
    /// Zaplať N energie (CR 107.14: {E} je energetický žeton hráče).
    case payEnergy(Int)
    /// Vyhoď z ruky N karet dané barvy (Force of Will, Commandeer).
    case exileFromHand(ManaMask, count: Int)
    /// Sundej N pojmenovaných žetonů ze zdroje („remove a charge counter from ~“).
    case removeNamed(String, Int)
}

/// Popis „jakého permanentu“ se týká spouštěč nebo náklad: typy (stačí jeden), podtyp, token / netoken, „another“.
struct PermanentFilter: Hashable, Sendable {
    var types: CardTypes = []
    var subtypes: [String] = []
    var nontoken = false
    var tokenOnly = false
    var other = false
    /// Jen legendární permanenty; jen s manovou hodnotou aspoň tolik.
    var legendary = false
    var minValue: Int?
    /// „With mana value 3 or less“ (Tocasia's Welcome); žeton bez kopírované karty má hodnotu 0.
    var maxValue: Int?
    /// „Creature with flying“: permanent musí mít všechny tyhle schopnosti.
    var keywords: Abilities = []
    /// Historický permanent (artefakt, legenda nebo sága); velitel.
    var historic = false
    var commander = false
    /// „artifact or creature“, „angel or cleric“, „goblins and orcs“: stačí jedno z typů a podtypů.
    /// Bez „or“ („artifact creature“, „elf warrior“) musí platit všechno.
    var any = false
    /// Barvy („black creature“): stačí jedna z nich; 0 = jakákoli.
    var colors: ManaMask = 0
    /// „With a +1/+1 counter on it“.
    var countersOnly = false
    /// Jen pro karty ve hřbitově (`graveyardFilter`): „noncreature“, „non-aura“, „nonlegendary“, „basic“, „with power N or less“.
    var excludedTypes: CardTypes = []
    var excludedSubtypes: [String] = []
    var nonlegendary = false
    var basic = false
    var maxPower: Int?
    /// „a 1/1 creature“ (Lovestruck Beast): přesná síla a odolnost.
    var exactPower: Int?
    var exactToughness: Int?
}

/// Nahrazovací nebo předcházecí efekt na zranění (CR 614.1a, 615): od koho, komu a co se se zraněním stane.
/// Víc efektů na totéž zranění: předejde se, pak zdvojí, pak přičte (CR 616.1, zraněný volí pro sebe nejlepší pořadí).
struct DamageReplacement: Hashable, Sendable {
    enum Source: Hashable, Sendable { case any, yours, yourCreatures, opponents, this }
    /// `opponents`: soupeř nebo permanent soupeře; `opponentPlayers`: jen soupeř; `youAndYours`: ty nebo tvůj permanent.
    enum Target: Hashable, Sendable { case any, opponents, opponentPlayers, you, youAndYours, this, yourPermanents(PermanentFilter) }
    enum Change: Hashable, Sendable { case double, plus(Int), prevent, reduce(Int), halve }
    var source: Source = .any
    /// Jen zdroj těchto barev („a red source“); 0 = jakýkoli.
    var sourceColors: ManaMask = 0
    var target: Target = .any
    /// `true` jen bojové, `false` jen nebojové zranění, `nil` obojí.
    var combat: Bool?
    var change: Change
}

/// „Each other Rogue creature you control enters with an additional +1/+1 counter on it“ (CR 614.1c).
struct EnterBonus: Hashable, Sendable {
    var filter: PermanentFilter
    var count = 1
    /// Loyalty žeton místo +1/+1 (Oath of Gideon).
    var loyalty = false
    /// Jen bytosti zvoleného typu (Metallic Mimic: „of the chosen type“).
    var chosenType = false
}

/// „If a nontoken creature an opponent controls would die, exile it instead“ (CR 614.6): místo hřbitova exil a případně další efekt.
struct DeathReplacement: Hashable, Sendable {
    var filter: PermanentFilter
    var whose: Watch.Whose
    var effects: [Effect] = []
}

/// Které kouzlo spustí „whenever you cast a … spell“: typy, podtypy a barvy (v rámci skupiny stačí jedno).
struct SpellFilter: Hashable, Sendable {
    var types: CardTypes = []
    var except: CardTypes = []
    var subtypes: [String] = []
    var colors: ManaMask = 0
    var multicolored = false
    var colorless = false
    var historic = false
    /// „creature or vehicle spell“: stačí splnit jednu skupinu (typ, podtyp, barvu). Bez „or“ („red instant“) musí platit všechny.
    var any = false

    func matches(_ card: EngineCard) -> Bool {
        let hues = card.colors & ManaBit.anyColor
        if any {
            if !except.isDisjoint(with: card.types) { return false }
            return (!types.isDisjoint(with: card.types)) || subtypes.contains(where: card.isType)
                || colors & hues != 0 || (multicolored && hues.nonzeroBitCount >= 2)
                || (colorless && hues == 0)
                || (historic && (card.legendary || card.types.contains(.artifact) || card.subtypes.contains("saga")))
        }
        if !types.isEmpty && types.isDisjoint(with: card.types) { return false }
        if !except.isDisjoint(with: card.types) { return false }
        if !subtypes.isEmpty && !subtypes.contains(where: card.isType) { return false }
        if colors != 0 && colors & hues == 0 { return false }
        if multicolored && hues.nonzeroBitCount < 2 { return false }
        if colorless && hues != 0 { return false }
        if historic && !(card.legendary || card.types.contains(.artifact) || card.subtypes.contains("saga")) { return false }
        return true
    }
}

struct CastWatch: Hashable, Sendable {
    var filter: SpellFilter
    var effects: [Effect]
    /// „Whenever a player casts …“ (Niv-Mizzet, Parun): spustí i kouzlo soupeře.
    var anyPlayer = false
}

/// Obecný spouštěč „whenever [a / another / one or more] [druh] [you control / an opponent controls] [enters / dies / attacks / becomes tapped]“.
struct Watch: Hashable, Sendable {
    /// `leaves`: opustí bojiště do jakékoli zóny (CR 603.6c, 603.10a).
    enum Event: Hashable, Sendable { case enters, dies, attacks, becomesTapped, sacrificed, leaves }
    /// X efektu z permanentu, který spouštěč spustil („life equal to that creature's toughness“).
    enum Measure: Hashable, Sendable { case power, toughness }
    enum Whose: Hashable, Sendable { case you, opponent, any }
    var event: Event
    var whose: Whose = .any
    var filter = PermanentFilter()
    /// „Whenever ~ becomes tapped“: jen zdroj sám.
    var selfOnly = false
    /// Zdrojem efektů je permanent, kterého se událost týká („put a +1/+1 counter on it“).
    var eventSource = false
    /// „Whenever one or more …“: jednou za událost, ne za každý permanent (CR 603.2c).
    var batch = false
    /// „This ability triggers only once each turn.“
    var oncePerTurn = false
    var x: Measure?
    var effects: [Effect]
}

/// „~ costs {8} less if …“, „~ costs {X} less, where X is …“.
enum SelfReduction: Hashable, Sendable {
    /// Pevná sleva, když je počet aspoň `atLeast`.
    case fixed(Int, Count, atLeast: Int)
    /// Sleva o počet.
    case counted(Count)
    /// Pevná sleva za obecné podmínky (Into the Story).
    case conditional(Int, ActivationLimit)
}

/// Vybavení nebo aura: co dává tomu, k čemu je připojená.
struct Attach: Hashable, Sendable {
    /// Náklad na equip; `nil` u aury (připojí se při příchodu).
    var equip: EngineCost?
    var power = 0
    var toughness = 0
    var keywords: Abilities = []
    /// Aura na cizí bytost, která ji vyřadí (Pacifism) nebo oslabí.
    var hostile = false
    var pacify = false
    /// Schopnost many pro bytost, ke které je připojená (Careful Cultivation: „{T}: Add {G}{G}“).
    var mana: [ManaMask] = []
    /// Vrstva 7b (CR 613.4b): „has base power and toughness 0/4“ (Lignify, Belt of Giant Strength).
    var basePower: Int?
    var baseToughness: Int?
    /// Vrstva 6 (CR 613.1f): „loses all [other] abilities“.
    var losesAbilities = false
    /// Imprisoned in the Moon: hostitel je jen bezbarvá země s „{T}: Add {C}“ (vrstvy 4 a 6).
    var imprison = false
}

/// Protikouzlo: na jaká kouzla a jestli jde zaplatit („unless its controller pays {N}“).
struct CounterSpec: Hashable, Sendable {
    /// Typy kouzel, která jde zrušit (prázdné = jakékoli).
    var only: CardTypes = []
    var except: CardTypes = []
    var unlessPays: Int?
}

/// Kdy se spouštěná schopnost spustí.
enum TriggerEvent: Hashable, Sendable {
    case etb, attack, dies, upkeep, endStep, combatDamage, teamCombatDamage, landfall, creatureEnters, creatureDies
    case youAttack, cast, gainLife, drawCard, opponentCasts, artifactEnters, enchantmentEnters
    /// Bytost, ke které je karta připojená, útočí / udělí bojové zranění hráči.
    case hostAttacks, hostCombatDamage, hostDies
    /// Prsten tě svádí; tvoje armáda udělí bojové zranění hráči.
    case ringTempts, armyCombatDamage
    /// „Whenever one or more [Faeries / artifact creatures] you control deal combat damage to a player“: jednou za zraněného hráče.
    case groupCombatDamage
    /// „Whenever a commander an opponent controls dies“.
    case opponentCommanderDies
    /// Na začátku každého / soupeřova upkeepu a end stepu (ne jen tvého).
    case eachUpkeep, opponentUpkeep, eachEndStep, opponentEndStep
    /// „Whenever ~ is dealt damage“ (X = zranění), „whenever ~ blocks“, „whenever ~ becomes blocked“.
    case dealtDamage, blocks, becomesBlocked
    /// „Whenever you discard a card“, „whenever an opponent discards a card“, „whenever an opponent draws a card“.
    case discard, opponentDiscards, opponentDraws
    /// „When ~ is turned face up“ (CR 708.8).
    case turnedFaceUp
    /// „When ~ becomes monstrous“ (CR 701.37b).
    case becomesMonstrous
    /// „Whenever this creature mutates“ (CR 702.140d).
    case mutates
    /// „Whenever one or more creatures attack one of your opponents or a planeswalker they control“ (útočí kdokoli).
    case attackersVsOpponents
    /// „Whenever you draw your second card each turn“.
    case secondDraw
    /// „Whenever a +1/+1 counter is put on ~“: jednou za každý žeton.
    case counterOnSelf
    /// „Whenever one or more +1/+1 counters are put on another creature you control“.
    case countersOnOther
    /// „Whenever you create one or more creature tokens“.
    case tokensCreated
    /// „Whenever a creature attacks you or a planeswalker you control“: jednou za útočníka.
    case attackedYou
    /// Začátek kroků a fází tvého tahu (CR 507.1, 504.1, 505.1): „at the beginning of combat on your turn“,
    /// „… of your draw step“, „… of your precombat / postcombat main phase“.
    case beginCombat, drawStep, precombatMain, postcombatMain
    /// „Whenever you cycle a card“ (CR 702.29).
    case cycle
}

/// Flicker: „exile …, then return it to the battlefield“ (hned, nebo „at the beginning of the next end step“).
struct Flicker: Hashable, Sendable {
    /// nil = zdroj sám („exile ~“).
    var filter: PermFilter?
    /// Jen vlastní permanenty („target creature you control“).
    var own = false
    var count = 1
    var delayed = false
    var tapped = false
    /// „With a +1/+1 counter on it“.
    var counter = false
    /// „Under your control“ místo „under its owner's control“.
    var yourControl = false
}

/// Alternativní cena (CR 118.9): „you may pay … rather than pay ~'s mana cost“.
struct AltCost: Hashable, Sendable {
    var cost = EngineCost()
    var extra: [ExtraCost] = []
    /// „If it's not your turn“.
    var notYourTurn = false
}

/// Předdefinované artefaktové žetony (CR 111.10).
enum ArtifactToken: String, Hashable, Sendable {
    case clue, food, blood

    /// „{2}, Sacrifice: Draw a card“, „{2}, {T}, Sacrifice: You gain 3 life“, „{1}, {T}, Discard a card, Sacrifice: Draw a card“.
    var ability: Activated {
        switch self {
        case .clue: Activated(cost: EngineCost(generic: 2), sacrifice: true, effects: [.draw(.fixed(1))])
        case .food: Activated(cost: EngineCost(generic: 2), tap: true, sacrifice: true, effects: [.gainLife(.fixed(3))])
        case .blood: Activated(cost: EngineCost(generic: 1), tap: true, sacrifice: true, effects: [.draw(.fixed(1))], extra: [.discard(1)])
        }
    }
}

/// Ward: kolik stojí zamířit na permanent (mana, nebo jiný náklad jako obětování či životy).
enum Ward: Hashable, Sendable {
    case mana(Int)
    case other
}
