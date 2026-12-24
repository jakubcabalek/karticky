import Foundation

// Bojová klíčová slova se spouštěčem při útoku nebo bloku (CR 702.91 battle cry, 702.104 dethrone, 702.116 myriad,
// 702.121 melee, 702.130 afflict, 702.134 mentor, 702.149 training). Engine je hraje přímo, bez zásobníku.

/// Bojová klíčová slova karty.
struct CombatKeywords: Hashable, Sendable {
    var battleCry = false
    var melee = false
    var mentor = false
    var training = false
    var dethrone = false
    var myriad = false
    /// Afflict N: když útočníka zablokují, obránce ztratí N životů.
    var afflict = 0
    /// Cavalcade of Calamity: tvůj útočník se silou nejvýš `pingMaxPower` dá obránci `pingDamage` zranění.
    var pingMaxPower: Int?
    var pingDamage = 0
    /// Shared Animosity: útočník +1/+0 za každého dalšího útočníka se společným typem bytosti.
    var sharedAnimosity = false
    /// Duelist's Heritage: při tvém útoku dostane nejlepší útočník double strike.
    var heritage = false
    /// Unnatural Growth: na začátku každého boje se síla a odolnost tvých bytostí zdvojnásobí.
    var doublesAtCombat = false
    /// Martial Impetus: když útočí očarovaná bytost, ostatní útočníci +1/+1.
    var impetusBonus = 0

    var isEmpty: Bool { self == CombatKeywords() }
}

enum CombatKeywordPatterns {
    static let word = Rx(#"(?:^|, )(battle cry|melee|mentor|training|dethrone|myriad)(?=$|,| \()"#)
    static let ping = Rx(#"^whenever a creature you control with power (\d+) or less attacks, ~ deals (\d+) damage to the player or planeswalker that creature is attacking\.$"#)
    static let lieutenant = Rx(#"^lieutenant — as long as you control your commander, ~ gets \+(\d+)/\+(\d+) and other creatures you control get \+(\d+)/\+(\d+)(?: and have ([a-z ]+))?\.$"#)
    static let afflict = Rx(#"(?:^|, )afflict (\d+)"#)
}

extension EngineCard {
    /// Přečte bojová klíčová slova z řádku („Battle cry“, „Melee, trample“, „Afflict 2“).
    /// `true` = celý odstavec je přečtený (Cavalcade of Calamity); klíčová slova řádku dočte zbytek parseru.
    @discardableResult
    mutating func readCombatKeywords(_ text: String) -> Bool {
        switch text {
        case "whenever a creature you control attacks, it gets +1/+0 until end of turn for each other attacking creature that shares a creature type with it.":
            combatKeywords.sharedAnimosity = true
            return true
        case "whenever one or more creatures attack, you may have target attacking creature gain double strike until end of turn.",
             "whenever one or more creatures attack, have target attacking creature gain double strike until end of turn.":
            combatKeywords.heritage = true
            return true
        case "at the beginning of each combat, double the power and toughness of each creature you control until end of turn.":
            combatKeywords.doublesAtCombat = true
            return true
        case "whenever enchanted creature attacks, each other creature that's attacking one of your opponents gets +1/+1 until end of turn.":
            combatKeywords.impetusBonus = 1
            return true
        case "you, planeswalkers you control, and other creatures you control have hexproof.":
            // Shalai: pro boj a cílené odstranění je podstatný hexproof ostatních bytostí; hráč a planeswalkeři se
            // v enginu cílí jen spálením, to tahle aproximace pomíjí.
            anthems.append(Anthem(keywords: .hexproof, othersOnly: true))
            return true
        default: break
        }
        if let match = CombatKeywordPatterns.lieutenant.first(text) {
            var own = Anthem(power: Int(match[1]) ?? 0, toughness: Int(match[2]) ?? 0)
            own.selfOnly = true
            own.needsCommander = true
            var team = Anthem(power: Int(match[3]) ?? 0, toughness: Int(match[4]) ?? 0, keywords: Abilities.parse(match[5]), othersOnly: true)
            team.needsCommander = true
            anthems += [own, team]
            return true
        }
        if let match = CombatKeywordPatterns.ping.first(text) {
            combatKeywords.pingMaxPower = Int(match[1])
            combatKeywords.pingDamage = Int(match[2]) ?? 1
            return true
        }
        for part in text.components(separatedBy: ", ") {
            if let match = CombatKeywordPatterns.word.first(part) {
                switch match[1] {
                case "battle cry": combatKeywords.battleCry = true
                case "melee": combatKeywords.melee = true
                case "mentor": combatKeywords.mentor = true
                case "training": combatKeywords.training = true
                case "dethrone": combatKeywords.dethrone = true
                case "myriad": combatKeywords.myriad = true
                default: break
                }
            }
            if let match = CombatKeywordPatterns.afflict.first(part) { combatKeywords.afflict = Int(match[1]) ?? 1 }
        }
        return false
    }
}

extension EngineGame {
    /// Spouštěče klíčových slov po vyhlášení útoku (myriad vytvoří útočící kopie).
    func applyAttackKeywords(_ seat: Int, _ assignment: [(id: Int, defender: Int)]) {
        applyTeamAttackBonuses(seat, assignment)
        // Cavalcade of Calamity: každý slabý útočník dá obránci zranění (planeswalkera zjednodušeně taky hráči).
        for pinger in battlefield where pinger.controller == seat && !pinger.abilitiesLost {
            let keywords = cards[pinger.card].combatKeywords
            guard let limit = keywords.pingMaxPower, keywords.pingDamage > 0 else { continue }
            for entry in assignment {
                guard let attacker = battlefield.first(where: { $0.id == entry.id }), attacker.power <= limit,
                      players[entry.defender].alive else { continue }
                damagePlayer(entry.defender, keywords.pingDamage, from: DamageFrom(controller: seat, permanent: pinger, colors: colorsOf(pinger)))
            }
        }
        guard assignment.contains(where: { entry in battlefield.first { $0.id == entry.id }.map { !cards[$0.card].combatKeywords.isEmpty } ?? false })
        else { return }
        let attackedPlayers = Set(assignment.map(\.defender)).count
        let mostLife = players.indices.filter { players[$0].alive }.map { players[$0].life }.max() ?? 0
        for entry in assignment {
            guard let position = index(of: entry.id) else { continue }
            let attacker = battlefield[position]
            let keywords = cards[attacker.card].combatKeywords
            guard !keywords.isEmpty else { continue }
            // Myriad: kopie útočí na každého dalšího soupeře a na konci boje zmizí.
            if keywords.myriad {
                for other in opponents(of: seat) where other != entry.defender && players[other].alive {
                    var copy = cards[attacker.card]
                    copy.combatKeywords.myriad = false
                    cards.append(copy)
                    let id = enter(cards.count - 1, controller: seat, token: true)
                    guard let index = index(of: id) else { continue }
                    battlefield[index].tapped = true
                    battlefield[index].sick = false
                    battlefield[index].attacking = other
                    battlefield[index].exileAtEndOfCombat = true
                }
            }
            // Battle cry: ostatní útočníci +1/+0.
            if keywords.battleCry {
                for index in battlefield.indices where battlefield[index].attacking != nil && battlefield[index].controller == seat
                    && battlefield[index].id != entry.id {
                    battlefield[index].tempPower += 1
                }
            }
            // Melee: +1/+1 za každého soupeře, na kterého se útočí.
            if keywords.melee, let index = index(of: entry.id) {
                battlefield[index].tempPower += attackedPlayers
                battlefield[index].tempToughness += attackedPlayers
            }
            // Dethrone: útok na hráče s nejvíc životy (i shodně).
            if keywords.dethrone, players[entry.defender].life >= mostLife, let index = index(of: entry.id) {
                addCounters(index, 1)
            }
            // Training: s útočníkem větší síly dostane +1/+1 žeton.
            if keywords.training, let index = index(of: entry.id),
               battlefield.contains(where: { $0.attacking != nil && $0.controller == seat && $0.id != entry.id && $0.power > battlefield[index].power }) {
                addCounters(index, 1)
            }
            // Mentor: +1/+1 žeton útočníkovi s menší silou (nejcennějšímu).
            if keywords.mentor, let mentor = battlefield.first(where: { $0.id == entry.id }) {
                let pupils = battlefield.filter { $0.attacking != nil && $0.controller == seat && $0.id != mentor.id && $0.power < mentor.power }
                if let pupil = pupils.max(by: { threat($0) < threat($1) }), let index = index(of: pupil.id) { addCounters(index, 1) }
            }
        }
    }

    /// Shared Animosity, Duelist's Heritage a Martial Impetus: bonusy útočníkům podle stolu.
    private func applyTeamAttackBonuses(_ seat: Int, _ assignment: [(id: Int, defender: Int)]) {
        let attackers = assignment.compactMap { entry in battlefield.first { $0.id == entry.id } }
        for source in battlefield where !source.abilitiesLost {
            let keywords = cards[source.card].combatKeywords
            if keywords.sharedAnimosity && source.controller == seat {
                for attacker in attackers {
                    let types = cards[attacker.card].subtypes
                    let kin = attackers.filter { $0.id != attacker.id && cards[$0.card].subtypes.contains(where: types.contains) }.count
                    if kin > 0, let index = index(of: attacker.id) { battlefield[index].tempPower += kin }
                }
            }
            if keywords.heritage && source.controller == seat,
               let best = attackers.filter({ !$0.has(.doubleStrike) }).max(by: { $0.power < $1.power }), let index = index(of: best.id) {
                battlefield[index].tempKeywords.insert(.doubleStrike)
            }
            if keywords.impetusBonus > 0, let host = source.attachedTo, attackers.contains(where: { $0.id == host }) {
                for attacker in attackers where attacker.id != host && attacker.attacking != source.controller {
                    guard let index = index(of: attacker.id) else { continue }
                    battlefield[index].tempPower += keywords.impetusBonus
                    battlefield[index].tempToughness += keywords.impetusBonus
                }
            }
        }
    }

    /// Unnatural Growth: na začátku boje (i soupeřova) zdvojnásobí sílu a odolnost bytostí svého hráče.
    func applyCombatDoubling() {
        for source in battlefield where cards[source.card].combatKeywords.doublesAtCombat && !source.abilitiesLost {
            for index in battlefield.indices where battlefield[index].controller == source.controller && battlefield[index].isCreature {
                battlefield[index].tempPower += max(0, battlefield[index].power)
                battlefield[index].tempToughness += max(0, battlefield[index].toughness)
            }
        }
    }

    /// Afflict: zablokovaný útočník vezme obránci životy.
    func applyAfflict() {
        for attacker in battlefield where attacker.attacking != nil && !attacker.blockedBy.isEmpty {
            let amount = cards[attacker.card].combatKeywords.afflict
            guard amount > 0, let defender = attacker.attacking, players[defender].alive else { continue }
            loseLife(defender, amount, cause: .lifeLoss)
        }
    }

    /// Žetony z myriad zmizí na konci boje.
    func exileCombatTokens() {
        let leaving = battlefield.filter(\.exileAtEndOfCombat).map(\.id)
        for id in leaving { remove(id, to: .nowhere) }
    }
}

// MARK: - Co z boje engine nepřečetl

/// Karta na stole s větami, které engine nečte a které můžou změnit výsledek boje.
public struct CombatGap: Sendable, Hashable {
    public let card: String
    public let sentences: [String]
}

private let combatWords = Rx(
    #"(gets? [+-]\d|get [+-]x|power|toughness|first strike|double strike|deathtouch|trample|lifelink|indestructible|menace|flying|vigilance|reach|hexproof|protection|can't attack|can't block|can't be blocked|attacks|blocks|blocked|blocking|attacking|combat|damage|prevent|regenerate|-1/-1|\+1/\+1 counter)"#
)

/// Mění věta výsledek boje (síla a odolnost, schopnosti, omezení, bojové spouštěče, zranění)?
func isCombatSentence(_ sentence: String) -> Bool {
    combatWords.matches(sentence)
}

extension EngineCard {
    /// Nepřečtené věty, které můžou změnit výsledek boje.
    var combatUnread: [String] { unread.filter(isCombatSentence) }
}
