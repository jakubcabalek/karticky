import Foundation

// Uložená hra počítadla: stejný JSON jako v Expo aplikaci (`karticky-life-game-v1`).
// Nová pole jsou volitelná a zapisují se, jen když mají hodnotu.

// MARK: - Načtení a uložení

public extension LifeGame {
    /// Hra uložená starší verzí nebo poškozená: nil, začne se nová hra místo pádu.
    init?(json value: JSONValue) {
        guard let object = value.objectValue, object["version"]?.numberValue == 1,
              let life = object["startingLife"]?.numberValue.flatMap(intValue),
              let rawPlayers = object["players"]?.arrayValue, !rawPlayers.isEmpty else { return nil }
        var players: [LifePlayer] = []
        for (index, raw) in rawPlayers.enumerated() {
            guard let player = LifePlayer(json: raw, index: index) else { return nil }
            players.append(player)
        }
        let ids = Set(players.map(\.id))
        func playerId(_ key: String) -> String? { object[key]?.stringValue.flatMap { ids.contains($0) ? $0 : nil } }
        self.init(
            startingLife: life, commander: object["commander"] == .bool(true),
            format: object["format"]?.stringValue.flatMap(GameFormat.init(rawValue:)),
            players: players, startedAt: object["startedAt"]?.stringValue ?? "",
            history: (object["history"]?.arrayValue ?? []).prefix(Self.historyLength).compactMap(LifeChange.init(json:)),
            monarch: playerId("monarch"), initiative: playerId("initiative"),
            dayNight: object["dayNight"]?.stringValue.flatMap(DayNight.init(rawValue:)),
            firstPlayer: playerId("firstPlayer"), activePlayer: playerId("activePlayer"),
            turn: object["turn"]?.numberValue.flatMap(intValue), turnStartedAt: object["turnStartedAt"]?.stringValue,
            odds: object["odds"].flatMap { GameOdds(json: $0, players: players.count) },
            timer: object["timer"].flatMap(GameTimer.init(json:))
        )
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "version": .number(1), "startingLife": .number(Double(startingLife)), "commander": .bool(commander),
            "startedAt": .string(startedAt), "players": .array(players.map(\.json)),
            "history": .array(history.map(\.json)),
        ]
        if let format { object["format"] = .string(format.rawValue) }
        if let monarch { object["monarch"] = .string(monarch) }
        if let initiative { object["initiative"] = .string(initiative) }
        if let dayNight { object["dayNight"] = .string(dayNight.rawValue) }
        if let firstPlayer { object["firstPlayer"] = .string(firstPlayer) }
        if let activePlayer { object["activePlayer"] = .string(activePlayer) }
        if let turn { object["turn"] = .number(Double(turn)) }
        if let turnStartedAt { object["turnStartedAt"] = .string(turnStartedAt) }
        if let odds { object["odds"] = odds.json }
        if let timer { object["timer"] = timer.json }
        return .object(object)
    }
}

extension LifeGame: Codable {
    public init(from decoder: Decoder) throws {
        let value = try JSONValue(from: decoder)
        guard let game = LifeGame(json: value) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Neplatná uložená hra"))
        }
        self = game
    }

    public func encode(to encoder: Encoder) throws {
        try json.encode(to: encoder)
    }
}

private func intValue(_ number: Double) -> Int? {
    number.isFinite && abs(number) < 1e9 ? Int(number.rounded()) : nil
}

private func intMap(_ value: JSONValue?) -> [String: Int] {
    (value?.objectValue ?? [:]).compactMapValues { $0.numberValue.flatMap(intValue) }
}

extension LifePlayer {
    init?(json value: JSONValue, index: Int) {
        guard let id = value["id"]?.stringValue, let life = value["life"]?.numberValue.flatMap(intValue),
              value["counters"]?.objectValue != nil else { return nil }
        let name = value["name"]?.stringValue ?? ""
        self.init(
            id: id, name: name.isEmpty ? "Hráč \(index + 1)" : name,
            color: value["color"]?.stringValue.flatMap(PlayerColor.init(rawValue:)) ?? playerColorOrder[index % playerColorOrder.count],
            life: life, counters: emptyCounters().merging(intMap(value["counters"])) { $1 },
            commanderDamage: intMap(value["commanderDamage"]),
            conceded: value["conceded"] == .bool(true), partner: value["partner"] == .bool(true),
            profileId: value["profileId"]?.stringValue, deck: value["deck"].flatMap(MatchDeck.init(json:)),
            commanderName: value["commanderName"]?.stringValue, commanderImage: value["commanderImage"]?.stringValue,
            infect: value["infect"] == .bool(true)
        )
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "id": .string(id), "name": .string(name), "color": .string(color.rawValue), "life": .number(Double(life)),
            "counters": .object(counters.mapValues { .number(Double($0)) }),
            "commanderDamage": .object(commanderDamage.mapValues { .number(Double($0)) }),
            "conceded": .bool(conceded),
        ]
        if partner { object["partner"] = .bool(true) }
        if infect { object["infect"] = .bool(true) }
        if let profileId { object["profileId"] = .string(profileId) }
        if let deck { object["deck"] = deck.json }
        if let commanderName { object["commanderName"] = .string(commanderName) }
        if let commanderImage { object["commanderImage"] = .string(commanderImage) }
        return .object(object)
    }
}

extension LifeChange {
    init?(json value: JSONValue) {
        guard let playerId = value["playerId"]?.stringValue, let what = value["what"]?.stringValue,
              let delta = value["delta"]?.numberValue.flatMap(intValue) else { return nil }
        self.init(playerId: playerId, what: what, from: value["from"]?.stringValue, delta: delta, at: value["at"]?.stringValue ?? "")
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "playerId": .string(playerId), "what": .string(what), "delta": .number(Double(delta)), "at": .string(at),
        ]
        if let from { object["from"] = .string(from) }
        return .object(object)
    }
}
