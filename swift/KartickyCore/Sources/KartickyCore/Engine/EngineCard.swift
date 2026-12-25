import Foundation

// Karta, jak jí rozumí herní engine: typy, tělo, schopnosti ze slovníku a efekty vyčtené z textu.
// Spočítá se jednou na kartu (`EngineCard.init`), ve hře se už žádný text nečte.
//
// Engine nezná všech 30 000 karet Magicu. Rozumí běžným větám (lízání, ramp, odstraňování,
// protikouzla, žetony, posílení, návraty ze hřbitova, spouštěče při příchodu, útoku, smrti …)
// a u každé karty říká, jak moc jí rozumí (`EngineSupport`): bytost, které nerozumí, hraje aspoň
// jako tělo se silou a odolností.

/// Jak moc engine kartě rozumí.
public enum EngineSupport: String, Sendable, Comparable {
    /// Všechno, co karta dělá, engine hraje.
    case full
    /// Část textu engine nehraje (karta je slabší nebo jednodušší než ve skutečnosti).
    case partial
    /// Engine kartě nerozumí; ve hře nedělá nic (nebytostní karta zůstane v ruce).
    case none

    public static func < (lhs: EngineSupport, rhs: EngineSupport) -> Bool { lhs.order < rhs.order }
    private var order: Int { self == .full ? 0 : self == .partial ? 1 : 2 }
}

struct EngineCard: Sendable {
    var name: String
    var cost = EngineCost()
    var manaValue = 0
    var types: CardTypes = []
    var typesInGraveyard: CardTypes = []
    var legendary = false
    var basic = false
    var subtypes: [String] = []
    var power = 0
    var toughness = 0
    var loyalty = 0
    var keywords: Abilities = []
    var entersTapped = false
    /// Check land („enters tapped unless you control a Swamp“): klepnutá, když hráč neovládá zemi s jedním z těchto podtypů.
    var tappedUnless: [String] = []
    /// Co dá jedním klepnutím (prázdné = není zdroj many).
    var mana: [ManaMask] = []
    /// Mana za obětování karty samé („sacrifice ~: add …“): zdroj se po zaplacení obětuje.
    var sacrificeForMana = false
    /// Efekty instantu nebo sorcery; víc režimů u „Choose one“.
    var modes: [[Effect]] = []
    var counter: CounterSpec?
    /// Spouštěné schopnosti podle události.
    var triggers: [TriggerEvent: [Effect]] = [:]
    /// Na jaká kouzla spouštěč `.cast` reaguje (prázdné = všechna); `castExcept` = kromě těchhle.
    var castOnly: CardTypes = []
    var castExcept: CardTypes = []
    /// Další filtr spouštěče `.cast`: barvy (stačí jedna), vícebarevné, bezbarvé, podtypy („dog“, „eldrazi“)
    /// a „your first / second … spell each turn“ (`castNth`).
    var castColors: ManaMask = 0
    var castMulticolored = false
    var castColorless = false
    var castSubtypes: [String] = []
    var castNth: Int?

    /// Jestli spouštěč „whenever you cast …“ téhle karty reaguje na kouzlo `spell` (bez pořadí v tahu).
    func castTriggers(on spell: EngineCard) -> Bool {
        if !castOnly.isEmpty && castOnly.isDisjoint(with: spell.types) { return false }
        if !castExcept.isDisjoint(with: spell.types) { return false }
        if castHistoric && !spell.isHistoric { return false }
        if castColors != 0 && spell.colors & castColors == 0 { return false }
        if castMulticolored && spell.colors.nonzeroBitCount < 2 { return false }
        if castColorless && spell.colors != 0 { return false }
        if !castSubtypes.isEmpty && !castSubtypes.contains(where: spell.isType) { return false }
        if castAdventure && spell.layout != "adventure" { return false }
        return true
    }
    /// Kapitoly ságy (I, II, III …): první při příchodu, další v dalších tazích, po poslední se obětuje.
    var chapters: [[Effect]] = []
    var anthems: [Anthem] = []
    var extraLands = 0
    /// Propaganda: kolik many stojí každý útočník na tohohle hráče.
    var attackTax = 0
    var activated: [Activated] = []
    var attach: Attach?
    var ward: Ward?
    var scaling: Scaling?
    /// Hardened Scales a spol.: o kolik víc +1/+1 žetonů dostanou tvoje bytosti; `counterDoubler`: dvojnásobek.
    var counterBonus = 0
    var counterDoubler = false
    /// Anointed Procession a spol.: tvoje efekty vytvoří dvakrát tolik žetonů.
    var tokenDoubler = false
    /// Barvy karty (bity `ManaBit`), pro spouštěče typu „another black creature“.
    var colors: ManaMask = 0
    /// Spouštěč seslání jen na historické kouzlo (artefakt, legendární, sága).
    var castHistoric = false
    /// „Whenever you cast a creature spell that has an Adventure“ (Edgewall Innkeeper).
    var castAdventure = false
    /// „…, if ~ has fewer than three +1/+1 counters on it, …“ (CR 603.4): spouštěč jen pod tímhle počtem žetonů.
    var castCounterCap: Int?
    /// „Whenever a creature you control with a +1/+1 counter on it deals combat damage to a player“.
    var teamDamageCountersOnly = false
    /// Avacyn, Angel of Horror: tvoje umřelé netokenové bytosti se vrátí na začátku dalšího end stepu.
    var returnsDying = false
    /// Cascade: při seslání se odkrývá knihovna do prvního levnějšího kouzla a to se sešle zdarma.
    var cascade = false
    /// Morph / megamorph / disguise (CR 702.37, 702.168): náklad otočení lícem nahoru; sesílá se lícem dolů za {3}.
    var morph: EngineCost?
    /// „While voting, you may vote an additional time“ (Tivit, The Valeyard).
    var extraVote = false
    /// Pojmenované žetony při příchodu („~ enters with a page counter on it“).
    var enterNamed: [String: Int] = [:]
    /// „~ gets +1/+1 for each time counter on it“: +1/+1 za každý žeton tohoto jména.
    var namedScaling: String?
    /// Schopnosti, které fungují ze hřbitova (CR 113.6k: „exile ~ from your graveyard: …“, unearth, embalm, eternalize,
    /// encore, scavenge, „return ~ from your graveyard to …“).
    var graveyardAbilities: [GraveyardAbility] = []
    /// Class (CR 716): úrovně 2, 3 … s nákladem; model úrovně obsahuje schopnosti všech úrovní do ní.
    var classLevels: [ClassLevel] = []
    /// Level up (CR 711): pásy úrovní („LEVEL 2-5“), model pásu má vlastní sílu, odolnost a schopnosti.
    var levelBands: [LevelBand] = []
    /// „When this Class becomes level N, …“ (CR 716.4).
    var levelTriggers: [Int: [Effect]] = [:]
    /// Megamorph: při otočení +1/+1 žeton. Disguise: lícem dolů má ward {2}.
    var megamorph = false
    var disguise = false
    /// Storm (CR 702.40): při seslání kopie za každé kouzlo seslané v tomto tahu před ním.
    var storm = false
    var costReductions: [CostReduction] = []
    /// Honor Troll („that much life plus 1“), Rhox Faithmender („twice that much life“).
    var lifeBonus = 0
    var lifeDoubler = false
    var clone: CloneSource?
    /// Firebreathing („{R}: ~ gets +1/+0 until end of turn“): náklad za +1 síly, použije se po blokování.
    var firebreathing: EngineCost?
    /// Statická ochrana před barvami (CR 702.16: „protection from red“).
    var protectionColors: ManaMask = 0
    /// Landwalk (CR 702.14): neblokovatelná, když obránce ovládá zemi tohoto podtypu („island“, „swamp“ …).
    var landwalk: [String] = []
    /// Urabrask, Authority of the Consuls: bytosti soupeřů přicházejí klepnuté.
    var opponentsEnterTapped = false
    /// Nahrazení a předcházení zranění (CR 614.1a, 615).
    var damageReplacements: [DamageReplacement] = []
    /// Bonusové žetony pro jiné permanenty při příchodu (CR 614.1c).
    var enterBonuses: [EnterBonus] = []
    /// Místo umření exil (CR 614.6).
    var deathReplacements: [DeathReplacement] = []
    /// „Creatures enter tapped“ (False Floor): které permanenty čí hráčů přicházejí klepnuté.
    var enterTapped: [(filter: PermanentFilter, whose: Watch.Whose)] = []
    /// Fierce Guardianship, Deflecting Swat …: zdarma, když má hráč na stole svého velitele.
    var freeWithCommander = false
    /// Filtr pro `.groupCombatDamage`: podtyp („faerie“), „artifact“ nebo „colorless“; `nil` = všechny bytosti.
    var groupDamageFilter: String?
    /// Kmenový spouštěč příchodu („whenever another Elf you control enters“): podtyp, na který `.creatureEnters` reaguje.
    var entersFilter: String?
    /// „Whenever an Angel you control dies“: spouštěč umírání jen pro tenhle typ.
    var diesFilter: String?
    /// Giada: další bytosti tohohle typu přicházejí s +1/+1 žetonem za každou, která už je na bojišti.
    var tribeEnterBonus: String?
    /// Changeling: má všechny typy bytostí.
    var changeling = false
    /// Klon přijde s tolika +1/+1 žetony navíc (Spark Double).
    var cloneCounters = 0
    /// Filtr pro `.teamCombatDamage` (Research Thief: „artifact“), jako `groupDamageFilter`.
    var teamDamageFilter: String?
    /// Sleva na tuhle kartu samu: o kolik a za jakých podmínek (Octavia, Metalwork Colossus).
    var selfReduction: SelfReduction?

    /// Má spouštěče nebo lordí bonus, se kterými počítá `synergy` (aby se ostatní permanenty přeskočily).
    var isEngine = false
    /// Dává trvalé bonusy (lord, síla podle počtu, vybavení nebo aura): jen tyhle projde `refreshStatics`.
    var hasStatics = false
    /// Omezení útoku a bloku (`EngineCombatRules`).
    var combatRules: [CombatRule] = []

    func isType(_ subtype: String) -> Bool { changeling || subtypes.contains(subtype) }
    /// Crucible of Worlds / Ramunap Excavator (hřbitov) a Courser of Kruphix (vršek knihovny): odkud ještě jde hrát země.
    var landsFromGraveyard = false
    var landsFromLibrary = false
    /// „You may cast [druh] spells from the top of your library“ (Mystic Forge, Melek, Future Sight).
    var castFromTop: TopCast?
    /// Mutate (CR 702.140): alternativní cena za seslání na tvou ne-lidskou bytost.
    var mutate: EngineCost?
    /// Kicker (CR 702.33): dodatečná cena; `kickedEffects` se přidají ke kouzlu, `kickedEnters` při příchodu permanentu.
    var kicker: EngineCost?
    /// Suspend N—{cost} (CR 702.62): z ruky do exilu s N časovými žetony, po posledním seslání zdarma.
    var suspend: (count: Int, cost: EngineCost)?
    /// Karta bez manové ceny (CR 202.1b) jde seslat jen jinak než za manu (suspend, efekt „without paying“).
    var noManaCost = false
    /// Bohové z Therosu (CR 700.5): „as long as your devotion to [barvy] is less than N, ~ isn't a creature“.
    var devotionCreature: (colors: ManaMask, minimum: Int)?
    var kickedEffects: [Effect] = []
    var kickedEnters: [Effect] = []
    /// Druh vícestranné karty (CR 712: transform, modal_dfc; 715 adventure …), u obyčejné prázdný.
    var layout = ""
    /// Druhá strana (nejvýš jedna), když ji data mají.
    var faces: [EngineCard] = []
    var back: EngineCard? { faces.first }
    var isAura = false
    var enterCounters: Amount?
    /// „Whenever a creature you control attacks alone, that creature gains double strike / gets +1/+1“ (Rafiq).
    var aloneKeywords: Abilities = []
    /// Obecné spouštěče, které sledují jiné permanenty (viz `Watch`).
    var watches: [Watch] = []
    /// „When ~ leaves the battlefield, …“ (CR 603.10a: spouštěč se dívá zpět, karta už na bojišti není).
    var leavesEffects: [Effect] = []
    /// „When you cycle ~, …“ (CR 702.29d): spustí se z karty, kterou hráč právě cyklil.
    var cycleEffects: [Effect] = []
    /// Dodatečný náklad kouzla („as an additional cost to cast ~, sacrifice a creature“).
    var castExtra: [ExtraCost] = []
    var altCost: AltCost?
    /// Spouštěče „whenever you cast a [barva / podtyp / typy] spell“ s vlastním filtrem (jich může být víc).
    var castWatches: [CastWatch] = []
    /// „As ~ enters, choose a creature type“ (Kindred Discovery).
    var choosesCreatureType = false
    /// „~ enters with a shield counter / two -1/-1 counters on it“.
    var enterMinusCounters = 0
    /// „~ can't attack unless you control …“: podmínka, bez které karta nesmí útočit; „~ can't attack or block.“
    var attackUnless: Anthem?
    var cantAttackOrBlock = false
    /// „~ can't attack or block unless …“ (Kefnet, Hazoret): podmínka `attackUnless` platí i pro blok.
    var blockUnlessToo = false
    /// Notion Thief: soupeřova líznutí mimo první v kroku lízání lízne místo nich ovladatel.
    var stealsDraws = false
    /// „This spell can't be countered“ (CR 101.2).
    var uncounterable = false
    /// „You have no maximum hand size“.
    var noMaxHandSize = false
    /// „If ~ is in your opening hand, you may begin the game with it on the battlefield“ (CR 103.6).
    var leyline = false
    /// „~ doesn't untap during your untap step“.
    var noUntap = false
    /// „~ can block only creatures with flying“.
    var blocksOnlyFlyers = false
    /// „~ attacks each combat if able“.
    var mustAttack = false
    /// „Untap ~ during each other player's untap step“ (Victory Chimes, Seedborn Muse pro sebe).
    var untapsEachUntap = false
    /// Ze hřbitova: Human bytosti vstupují s +1/+1 žetonem navíc (Dearly Departed).
    var graveyardEnterCounter: String?
    /// Ze hřbitova: tvoje bytosti mají klíčová slova, případně když ovládáš zemi daného typu (Anger).
    var graveyardGrant: GraveyardGrant?
    /// Spouštěč při seslání počítá X z hodnoty sesílaného kouzla („where X is that spell's mana value“).
    var castValueX = false
    var alonePower = 0
    var partyCombat: PartyCombatBonus?
    var aloneToughness = 0
    /// Toxic N (jed navíc při bojovém zranění hráči) a annihilator N (obránce obětuje N permanentů).
    var toxic = 0
    var annihilator = 0
    /// Battle cry, melee, mentor, training, dethrone, myriad, afflict (`EngineCombatKeywords`).
    var combatKeywords = CombatKeywords()
    /// Crew N (vozidla) a bonus vozidlu, které bytost osadí (Veteran Motorist).
    var crew: Int?
    var crewBonus: (power: Int, toughness: Int)?
    /// Heart of Kiran: crew jde zaplatit věrností planeswalkera.
    var crewByLoyalty = false
    /// Arclight Phoenix: vrátí se na začátku boje po tolika instantech a sorcery v tahu.
    var combatReturnSpells: Int?
    /// Cycling: náklad, za který jde kartu z ruky odhodit a líznout si (landcycling: místo líznutí země z knihovny).
    var cycling: EngineCost?
    /// Channel (CR 207.2c, slovo schopnosti): aktivované schopnosti karty v ruce s nákladem „discard ~“.
    var channel: [Activated] = []
    /// „As long as ~ is monstrous, it has …“.
    var monstrousKeywords: Abilities = []
    var landcycling = false
    /// Flashback: náklad seslání ze hřbitova (pak jde do exilu).
    var flashback: EngineCost?
    /// Convoke: bytosti můžou platit za kouzlo.
    var convoke = false
    var support: EngineSupport = .full
    /// Odstavce textu, kterým engine nerozumí (pro ladění a pro přehled v aplikaci).
    var unread: [String] = []
    /// Hodnota schopností nad rámec těla (pro odhad hrozby).
    var value = 0.0

    func effects(_ event: TriggerEvent) -> [Effect] { triggers[event] ?? [] }

    var isLand: Bool { types.contains(.land) }
    /// Historická karta: artefakt, legendární nebo sága.
    var isHistoric: Bool { types.contains(.artifact) || legendary || subtypes.contains("saga") }
    var isCreature: Bool { types.contains(.creature) }
    var isPermanent: Bool { !types.isDisjoint(with: .permanents) }
    var isInstant: Bool { types.contains(.instant) }
    /// Jde seslat kdykoli (instant nebo flash).
    var instantSpeed: Bool { isInstant || keywords.contains(.flash) }
    var allEffects: [Effect] {
        modes.flatMap { $0 } + triggers.values.flatMap { $0 } + chapters.flatMap { $0 } + activated.flatMap(\.effects)
    }

    var isRamp: Bool {
        if isLand { return false }
        if !mana.isEmpty || extraLands > 0 { return true }
        return allEffects.contains { effect in
            switch effect {
            case .rampLand, .landFromHand, .treasure: true
            default: false
            }
        }
    }

    var isDraw: Bool {
        allEffects.contains { effect in
            switch effect {
            case .draw, .eachPlayerDraws, .impulse: true
            default: false
            }
        }
    }

    var isRemoval: Bool { counter != nil || allEffects.contains { $0.isRemoval || $0.isWipe } }
}

extension EngineCard {
    /// Sloučený permanent (CR 725.1, 702.140c): vlastnosti horní karty a schopnosti všech kart.
    func merged(with under: EngineCard) -> EngineCard {
        var result = self
        result.keywords.formUnion(under.keywords)
        for (event, effects) in under.triggers { result.triggers[event, default: []] += effects }
        result.activated += under.activated
        result.anthems += under.anthems
        result.watches += under.watches
        result.mana += under.mana
        result.hasStatics = result.hasStatics || under.hasStatics
        return result
    }
}
