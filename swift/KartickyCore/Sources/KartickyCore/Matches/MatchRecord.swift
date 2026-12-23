import Foundation

// Odehrané hry pro statistiky: kdo s jakým balíčkem hrál, kdo vyhrál a jak kdo prohrál.
// Zapisují se z počítadla životů (konec hry) nebo ručně, a synchronizují se s kamarády
// (každý telefon má hry, ve kterých hrál). Proto má každý záznam id, čas změny a mazání
// jako značku (`deletedAt`), ať se smazaná hra po synchronizaci nevrátí.

/// Balíček, se kterým hráč ve hře hrál. Kopie v době hry: přejmenování nebo smazání balíčku
/// staré hry nemění. `id` je id balíčku v knihovně majitele (nil = balíček zadaný jen jménem).
public struct MatchDeck: Hashable, Sendable, Codable {
    public var id: String?
    public var name: String
    /// Barvy jako písmena W U B R G.
    public var colors: [String]
    public var commander: String?

    public init(id: String? = nil, name: String, colors: [String] = [], commander: String? = nil) {
        self.id = id
        self.name = name
        self.colors = colors
        self.commander = commander
    }

    /// Klíč pro sčítání: id, jinak jméno bez ohledu na velikost písmen a mezery.
    public var key: String {
        if let id, !id.isEmpty { return "id:\(id)" }
        return "name:\(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }
}

/// Jak hráč prohrál (pro rozbor „na co prohráváš“).
public enum DefeatKind: String, CaseIterable, Sendable, Codable {
    case life, poison, commander, conceded, other

    public var label: String {
        switch self {
        case .life: "Došly životy"
        case .poison: "Jed"
        case .commander: "Commander damage"
        case .conceded: "Vzdal se"
        case .other: "Jinak"
        }
    }

    /// Z popisu prohry v počítadle (`LifeGame.defeat`).
    public init(reason: String) {
        if reason.hasPrefix("Vzdal") {
            self = .conceded
        } else if reason.contains("commander damage") {
            self = .commander
        } else if reason.hasSuffix("jedů") {
            self = .poison
        } else if reason.hasPrefix("Došly") {
            self = .life
        } else {
            self = .other
        }
    }
}

/// Jeden hráč ve hře.
public struct MatchSeat: Hashable, Sendable, Codable {
    public var name: String
    /// Id hráče s aplikací (`PlayerProfile.id`). Nil = host bez aplikace, pozná se jen jménem.
    public var profileId: String?
    public var deck: MatchDeck?
    public var won: Bool
    public var defeat: DefeatKind?
    /// Hráč začínal (vylosovaný „Kdo začne?“).
    public var wentFirst: Bool

    public init(name: String, profileId: String? = nil, deck: MatchDeck? = nil, won: Bool = false,
                defeat: DefeatKind? = nil, wentFirst: Bool = false) {
        self.name = name
        self.profileId = profileId
        self.deck = deck
        self.won = won
        self.defeat = defeat
        self.wentFirst = wentFirst
    }

    /// Klíč hráče: id z aplikace, jinak jméno.
    public var playerKey: String {
        if let profileId, !profileId.isEmpty { return "id:\(profileId)" }
        return "name:\(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }
}

/// Odehraná hra.
public struct MatchRecord: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    /// Kdy hra začala (ISO 8601 jako v JavaScriptu).
    public var playedAt: String
    /// Kdy skončila; nil u ručně zapsané hry.
    public var endedAt: String?
    /// `GameFormat.rawValue` nebo text formátu (nil = neznámý).
    public var format: String?
    public var seats: [MatchSeat]
    /// Kdo hru zapsal (`PlayerProfile.id`).
    public var recordedBy: String?
    public var note: String?
    /// Poslední změna: při synchronizaci vyhrává novější.
    public var updatedAt: String
    /// Smazaná hra zůstává jako značka, ať ji synchronizace nevrátí.
    public var deletedAt: String?
    /// Kurzy a tipy před hrou (nil = hrálo se bez nich).
    public var odds: GameOdds?

    public init(id: String, playedAt: String, endedAt: String? = nil, format: String? = nil, seats: [MatchSeat],
                recordedBy: String? = nil, note: String? = nil, updatedAt: String, deletedAt: String? = nil, odds: GameOdds? = nil) {
        self.id = id
        self.playedAt = playedAt
        self.endedAt = endedAt
        self.format = format
        self.seats = seats
        self.recordedBy = recordedBy
        self.note = note
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.odds = odds
    }

    public var isDeleted: Bool { deletedAt != nil }
    public var winners: [MatchSeat] { seats.filter(\.won) }

    /// Délka hry v minutách (jen hry z počítadla, nejvýš 12 hodin, jinak je to zapomenutá hra).
    public var durationMinutes: Int? {
        guard let endedAt, let start = parseISODate(playedAt), let end = parseISODate(endedAt) else { return nil }
        let minutes = Int(end.timeIntervalSince(start) / 60)
        return (1...720).contains(minutes) ? minutes : nil
    }

    public func seat(for playerKey: String) -> MatchSeat? {
        seats.first { $0.playerKey == playerKey }
    }

    /// Hráli v ní všichni tito hráči.
    public func includes(_ playerKeys: [String]) -> Bool {
        let keys = Set(seats.map(\.playerKey))
        return playerKeys.allSatisfy(keys.contains)
    }
}

// MARK: - Ze hry v počítadle

/// Hráč s aplikací: id se vytvoří jednou při prvním spuštění, jméno jde změnit.
public struct PlayerProfile: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public var playerKey: String { "id:\(id)" }
}

public extension LifeGame {
    /// Id záznamu hry: z času začátku, takže opakovaný zápis téže hry ji jen přepíše.
    var matchId: String { "game-\(startedAt)" }

    /// Hra jako záznam pro statistiky. Nil, dokud nemá vítěze (nebo v ní hraje jen jeden hráč).
    func matchRecord(endedAt: String, recordedBy: String?) -> MatchRecord? {
        guard let winner else { return nil }
        return MatchRecord(
            id: matchId, playedAt: startedAt, endedAt: endedAt,
            format: format?.rawValue ?? (commander ? GameFormat.commander.rawValue : nil),
            seats: players.map { player in
                MatchSeat(
                    name: player.name, profileId: player.profileId, deck: player.deck,
                    won: player.id == winner.id,
                    defeat: player.id == winner.id ? nil : defeat(player).map(DefeatKind.init(reason:)) ?? .other,
                    wentFirst: firstPlayer == player.id
                )
            },
            recordedBy: recordedBy, updatedAt: endedAt, odds: odds
        )
    }
}

// MARK: - Seznam her

/// Přidá nebo přepíše hru (podle id).
public func upsertMatch(_ matches: [MatchRecord], _ match: MatchRecord) -> [MatchRecord] {
    var result = matches.filter { $0.id != match.id }
    result.append(match)
    return sortMatches(result)
}

/// Smaže hru: zůstane jako značka pro synchronizaci.
public func deleteMatch(_ matches: [MatchRecord], _ id: String, now: String) -> [MatchRecord] {
    matches.map { match in
        guard match.id == id, !match.isDeleted else { return match }
        var deleted = match
        deleted.deletedAt = now
        deleted.updatedAt = now
        return deleted
    }
}

/// Spojí hry z dvou telefonů: u stejného id vyhrává novější změna (smazání je změna).
public func mergeMatches(_ local: [MatchRecord], _ remote: [MatchRecord]) -> [MatchRecord] {
    var byId: [String: MatchRecord] = [:]
    for match in local + remote {
        if let existing = byId[match.id], !isNewer(match.updatedAt, than: existing.updatedAt) { continue }
        byId[match.id] = match
    }
    return sortMatches(Array(byId.values))
}

/// Hry, které patří i hráči `playerKey` (ty se mu při synchronizaci pošlou).
public func matchesShared(with playerKey: String, in matches: [MatchRecord]) -> [MatchRecord] {
    matches.filter { $0.seats.contains { $0.playerKey == playerKey } }
}

/// Nejnovější první.
func sortMatches(_ matches: [MatchRecord]) -> [MatchRecord] {
    matches.sorted { lhs, rhs in
        lhs.playedAt == rhs.playedAt ? lhs.id > rhs.id : isNewer(lhs.playedAt, than: rhs.playedAt)
    }
}

private func isNewer(_ lhs: String, than rhs: String) -> Bool {
    if let left = parseISODate(lhs), let right = parseISODate(rhs) { return left > right }
    return lhs > rhs
}

// MARK: - JSON v uložené hře počítadla

extension MatchDeck {
    init?(json value: JSONValue) {
        guard let name = value["name"]?.stringValue, !name.isEmpty else { return nil }
        self.init(
            id: value["id"]?.stringValue, name: name,
            colors: (value["colors"]?.arrayValue ?? []).compactMap(\.stringValue),
            commander: value["commander"]?.stringValue
        )
    }

    var json: JSONValue {
        var object: [String: JSONValue] = ["name": .string(name), "colors": .array(colors.map { .string($0) })]
        if let id { object["id"] = .string(id) }
        if let commander { object["commander"] = .string(commander) }
        return .object(object)
    }
}
