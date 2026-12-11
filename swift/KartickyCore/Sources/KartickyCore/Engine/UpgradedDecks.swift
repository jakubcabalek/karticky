import Foundation

// Vylepšené precony jako soupeři z Bracketu 3. Precon s jedním Game Changerem je podle pravidel Bracket 3, ale hraje
// pořád jako precon; skutečný „Upgraded“ balíček má lepší ramp, odstraňování a lízání a až tři Game Changery.
// Tady se to dělá stejně, jak precony vylepšují hráči: nejslabší karty (`cuts`) ven,
// osvědčené staply a silné bytosti v barvách velitele dovnitř, k tomu Game Changery do tří. Bez sítě a pořád stejně.
// Karty, které v žádném preconu nejsou, jsou v `Resources/UpgradeCards.json` (oracle texty ručně, stejný tvar jako precony).

enum UpgradedDecks {
    /// Game Changery od nejžádanějších (první, které sedí do barev, se přidají, dokud jich balíček nemá tři).
    static let gameChangerPicks = [
        "Rhystic Study", "Smothering Tithe", "Demonic Tutor", "Cyclonic Rift",
        "Consecrated Sphinx", "Vampiric Tutor", "Jeska's Will", "Enlightened Tutor", "Worldly Tutor",
        "Seedborn Muse", "Fierce Guardianship", "Natural Order",
    ]

    /// Staply podle role; z každé role se bere, dokud není splněný počet, a co zbude, doplní odstraňování a ramp.
    static let staples: [(role: String, count: Int, names: [String])] = [
        ("ramp", 4, [
            "Arcane Signet", "Nature's Lore", "Three Visits", "Farseek", "Rampant Growth", "Llanowar Elves",
            "Birds of Paradise", "Elvish Mystic", "Fyndhorn Elves", "Avacyn's Pilgrim", "Utopia Sprawl", "Wild Growth",
            "Fellwar Stone", "Mind Stone", "Talisman of Dominance", "Sakura-Tribe Elder", "Cultivate", "Kodama's Reach",
        ]),
        ("removal", 4, [
            "Swords to Plowshares", "Path to Exile", "Generous Gift", "Infernal Grasp", "Go for the Throat",
            "Anguished Unmaking", "Assassin's Trophy", "Beast Within", "Chaos Warp", "Lightning Bolt", "Deadly Rollick",
            "Counterspell", "Arcane Denial", "Swan Song", "Rapid Hybridization", "Pongify", "Mortify", "Vindicate",
            "Despark", "Utter End", "Abrade", "Krosan Grip", "Return to Nature", "Vandalblast",
        ]),
        ("draw", 3, [
            "Esper Sentinel", "Night's Whisper", "Sign in Blood", "Harmonize", "Fact or Fiction", "Mulldrifter",
            "Mystic Remora", "Rishkar's Expertise", "Eternal Witness", "Solemn Simulacrum", "Preordain", "Ponder", "Brainstorm",
        ]),
        ("wipe", 1, ["Toxic Deluge", "Damnation", "Wrath of God", "Blasphemous Act"]),
    ]

    /// Kolik karet se vymění (země-Game Changery jdou navíc za základní země). Proti preconům pak vylepšený
    /// balíček vyhrává kolem 39 % her místo 26 % (měřeno na 12 balíčcích, 720 her).
    static let swaps = 24

    /// Všechny karty z preconů a z `UpgradeCards.json` podle jména.
    static let pool: [String: CardPrinting] = {
        var pool: [String: CardPrinting] = [:]
        for deck in OpponentDecks.all {
            for entry in deck.deck.commander + deck.deck.main where pool[entry.card.name] == nil { pool[entry.card.name] = entry.card }
        }
        for card in OpponentDecks.upgradeCards { pool[card.name] = card }
        return pool
    }()

    /// Vylepšená verze preconu, nebo `nil`, když není co vylepšit (chybí velitel).
    static func upgrade(_ precon: OpponentDeck, swaps: Int = swaps) -> OpponentDeck? {
        let deck = precon.deck
        guard !deck.commander.isEmpty else { return nil }
        let identity = Set(deck.commander.flatMap(\.card.colorIdentity))
        let owned = Set((deck.commander + deck.main).map(\.card.name))
        func fits(_ name: String) -> CardPrinting? {
            guard !owned.contains(name), let card = pool[name], Set(card.colorIdentity).isSubset(of: identity),
                  EngineCard(card, commanderIdentity: identity).support != .none
            else { return nil }
            return card
        }

        var adds: [CardPrinting] = []
        var landAdds: [CardPrinting] = []
        let changers = assessBracket(deck).gameChangers.count
        for name in gameChangerPicks where changers + adds.count + landAdds.count < 3 {
            guard let card = fits(name) else { continue }
            if card.typeLine.contains("Land") { landAdds.append(card) } else { adds.append(card) }
        }
        let budget = swaps - landAdds.count
        var threatsAdded = 0
        var taken = Set(adds.map(\.name))
        for role in staples {
            var added = 0
            for name in role.names where added < role.count && adds.count < budget && !taken.contains(name) {
                guard let card = fits(name) else { continue }
                adds.append(card)
                taken.insert(name)
                added += 1
            }
        }
        for card in threats(identity) where adds.count < budget && threatsAdded < threatCount
            && !taken.contains(card.name) && !owned.contains(card.name) {
            adds.append(card)
            taken.insert(card.name)
            threatsAdded += 1
        }
        for name in staples[1].names + staples[0].names where adds.count < budget && !taken.contains(name) {
            guard let card = fits(name) else { continue }
            adds.append(card)
            taken.insert(name)
        }

        var main = deck.main
        for (cut, card) in zip(cuts(deck, count: adds.count), adds) {
            guard let slot = main.firstIndex(where: { $0.card.name == cut }) else { continue }
            remove(&main, at: slot)
            main.append(CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: 1, finish: .nonfoil, addedAt: nil))
        }
        for card in landAdds {
            guard let slot = main.lastIndex(where: { $0.card.typeLine.contains("Basic") && $0.card.typeLine.contains("Land") }) else { continue }
            remove(&main, at: slot)
            main.append(CardEntry(key: entryKey(card.id, .nonfoil), card: card, quantity: 1, finish: .nonfoil, addedAt: nil))
        }
        var upgraded = precon
        upgraded.id = "upgraded:" + precon.id
        upgraded.name = precon.name + " (vylepšený)"
        upgraded.deck = Deck(
            id: "upgraded:" + deck.id, name: upgraded.name, format: deck.format, commander: deck.commander, main: main,
            createdAt: deck.createdAt, updatedAt: deck.updatedAt
        )
        return upgraded
    }

    /// Kolik silných bytostí z poolu přidat.
    static let threatCount = 10

    /// Nejsilnější bytosti v barvách z poolu preconů (síla a schopnosti za manu), stejně jako je hodnotí AI.
    static func threats(_ identity: Set<String>) -> [CardPrinting] {
        pool.values.compactMap { card -> (CardPrinting, Double)? in
            guard card.typeLine.contains("Creature"), Set(card.colorIdentity).isSubset(of: identity) else { return nil }
            let model = EngineCard(card, commanderIdentity: identity)
            guard model.support == .full, (2...6).contains(model.manaValue) else { return nil }
            var score = model.value + Double(model.power) + 0.3 * Double(model.toughness)
            if model.keywords.contains(.flying) { score += 1.5 }
            if model.keywords.contains(.doubleStrike) { score += Double(model.power) }
            if model.keywords.contains(.trample) { score += 0.5 }
            if model.keywords.contains(.lifelink) { score += 0.5 }
            return (card, score - 1.1 * Double(model.manaValue))
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }
        .prefix(40).map(\.0)
    }

    /// Co jde ven: nejdřív karty, kterým engine nerozumí (v simulaci nic nedělají), pak nejslabší bytosti a kouzla,
    /// která nejsou ramp, odstraňování ani lízání (ty hráči při vylepšování neškrtají, jen je mění za lepší).
    static func cuts(_ deck: Deck, count: Int) -> [String] {
        let engine = EngineDeck(deck)
        let protected = Set(engine.combos.flatMap { $0 })
        var seen = Set<Int>()
        let slots = engine.library.filter { slot in
            let card = engine.cards[slot]
            guard !card.isLand, card.mana.isEmpty, !protected.contains(slot), seen.insert(slot).inserted else { return false }
            if card.support == .none { return true }
            let draws = card.allEffects.contains { if case .draw = $0 { return true } else { return false } }
            return !card.isRamp && !card.isRemoval && !draws && !gameChangers.contains(card.name)
        }
        func strength(_ card: EngineCard) -> Double {
            if card.support == .none { return -100 }
            let body = card.isCreature ? Double(card.power + card.toughness) / 2 : 0
            return card.value + body + 1.5 * Double(card.modes.map(\.count).max() ?? 0) - (card.support == .partial ? 2 : 0)
        }
        return slots.sorted {
            let (a, b) = (strength(engine.cards[$0]), strength(engine.cards[$1]))
            return a != b ? a < b : engine.cards[$0].name < engine.cards[$1].name
        }
        .prefix(count).map { engine.cards[$0].name }
    }

    private static func remove(_ main: inout [CardEntry], at slot: Int) {
        if main[slot].quantity > 1 { main[slot].quantity -= 1 } else { main.remove(at: slot) }
    }
}
