import Foundation

// Vozidla (CR 301.7, 702.122): crew N klepne bytosti se součtem síly aspoň N a vozidlo je do konce tahu bytost.
// Bytost s nemocí z vyvolání crew smí (není to {T} schopnost), vozidlo samo ale útočit nesmí, dokud je nové.

enum VehiclePatterns {
    static let crew = Rx(#"(?:^|, )crew (\d+)"#)
    static let crewBonus = Rx(#"^whenever ~ crews a vehicle, that vehicle gets \+(\d+)/\+(\d+) until end of turn\.?$"#)
}

extension EngineCard {
    /// Crew N z řádku klíčových slov; „whenever ~ crews a vehicle“ (Veteran Motorist). `true` = odstavec přečtený celý.
    @discardableResult
    mutating func readVehicle(_ text: String) -> Bool {
        if let match = VehiclePatterns.crewBonus.first(text) {
            crewBonus = (Int(match[1]) ?? 0, Int(match[2]) ?? 0)
            return true
        }
        if text == "each vehicle you control gets +1/+1 as long as it's a creature." {
            var anthem = Anthem(power: 1, toughness: 1)
            anthem.subtype = "vehicle"
            anthems.append(anthem)
            return true
        }
        if text == "you may remove a loyalty counter from a planeswalker you control rather than pay ~'s crew cost." {
            crewByLoyalty = true
            return true
        }
        if let match = VehiclePatterns.crew.first(text) { crew = Int(match[1]) }
        return false
    }
}

extension EngineGame {
    /// Před útokem: osadí vozidla, která útočit smí, bytostmi, které by stejně neútočily (nové, nejslabší).
    /// `forBlock`: obránce před blokováním osadí vozidlo, které je lepší blokař než bytosti, které ho osadí.
    func crewVehicles(_ seat: Int, forBlock: Bool = false) {
        let vehicles = battlefield.filter {
            $0.controller == seat && !$0.isCreature && !$0.tapped && (forBlock || !$0.sick) && cards[$0.card].crew != nil && !$0.abilitiesLost
        }.sorted { $0.basePower > $1.basePower }
        for vehicle in vehicles {
            guard let need = cards[vehicle.card].crew else { continue }
            // Heart of Kiran: místo crew stačí sundat věrnost z vlastního planeswalkera (nechá ho naživu).
            if cards[vehicle.card].crewByLoyalty,
               let walker = battlefield.first(where: { $0.controller == seat && $0.types.contains(.planeswalker) && $0.loyalty >= 2 }),
               let index = index(of: walker.id) {
                battlefield[index].loyalty -= 1
                animate(vehicle.id, power: vehicle.basePower, toughness: vehicle.baseToughness, keywords: [])
                note(seat, "osadí \(cards[vehicle.card].name) věrností \(cards[walker.card].name)")
                continue
            }
            let crewable = battlefield.filter { $0.controller == seat && $0.isCreature && !$0.tapped && !$0.pacified }
                .sorted { lhs, rhs in
                    if forBlock { return threat(lhs) < threat(rhs) }
                    // Nové bytosti napřed (útočit stejně nesmí), pak nejslabší.
                    return lhs.canAct != rhs.canAct ? !lhs.canAct : lhs.power < rhs.power
                }
            var team: [Permanent] = []
            var total = 0
            for creature in crewable where total < need && creature.power > 0 {
                team.append(creature)
                total += creature.power
            }
            guard total >= need else { continue }
            if forBlock {
                // Blokař: vozidlo musí být větší než všichni, kdo ho osadí dohromady.
                let given = team.reduce(0) { $0 + $1.power + $1.toughness }
                guard vehicle.basePower + vehicle.baseToughness > given else { continue }
            } else {
                let lostPower = team.filter(\.canAct).reduce(0) { $0 + $1.power }
                guard vehicle.basePower > lostPower else { continue }
            }
            for member in team {
                guard let index = index(of: member.id) else { continue }
                battlefield[index].tapped = true
                watch(.becomesTapped, battlefield[index])
            }
            animate(vehicle.id, power: vehicle.basePower, toughness: vehicle.baseToughness, keywords: [])
            note(seat, "osadí \(cards[vehicle.card].name) (crew \(need))")
            for member in team {
                guard let bonus = cards[member.card].crewBonus, let index = index(of: vehicle.id) else { continue }
                battlefield[index].tempPower += bonus.power
                battlefield[index].tempToughness += bonus.toughness
            }
        }
    }
}
