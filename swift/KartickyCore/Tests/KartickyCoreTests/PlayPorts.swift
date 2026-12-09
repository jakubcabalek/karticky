import Foundation
@testable import KartickyCore

/// Porty linky „hra“ (lifeCounter.ts) pro test z fixture. Náhoda (kostky, mince, kdo začne)
/// se nenahrává; testuje ji LifeCounterTests s pevným generátorem.
enum PlayPorts {
    typealias Port = LibraryPorts.Port

    static let all: [String: Port] = [
        "lifeCounter.newGame": { args in
            let options = LibraryPorts.arg(args, 2).objectValue ?? [:]
            var commander: Bool?
            if case .bool(let value) = options["commander"] { commander = value }
            return LifeGame(
                players: Int(try LibraryPorts.number(args, 0).rounded(.down)),
                startingLife: Int(try LibraryPorts.number(args, 1).rounded(.down)),
                commander: commander,
                names: options["names"]?.arrayValue?.map { $0.stringValue ?? "" } ?? [],
                now: options["now"]?.stringValue ?? LibraryPorts.now
            ).json
        },
        "lifeCounter.restartGame": { args in try game(args, 0).restarted(now: at(args, 1)).json },
        "lifeCounter.changeLife": { args in
            var game = try game(args, 0)
            game.changeLife(try LibraryPorts.string(args, 1), by: try int(args, 2), at: at(args, 3))
            return game.json
        },
        "lifeCounter.changeCounter": { args in
            var game = try game(args, 0)
            let kind = try CounterKind(rawValue: LibraryPorts.string(args, 2)).orThrow(args)
            game.changeCounter(try LibraryPorts.string(args, 1), kind, by: try int(args, 3), at: at(args, 4))
            return game.json
        },
        "lifeCounter.changeCommanderDamage": { args in
            var game = try game(args, 0)
            game.changeCommanderDamage(
                try LibraryPorts.string(args, 1), from: try LibraryPorts.string(args, 2), by: try int(args, 3), at: at(args, 4)
            )
            return game.json
        },
        "lifeCounter.renamePlayer": { args in
            var game = try game(args, 0)
            game.rename(
                try LibraryPorts.string(args, 1), to: try LibraryPorts.string(args, 2),
                color: LibraryPorts.arg(args, 3).stringValue.flatMap(PlayerColor.init(rawValue:))
            )
            return game.json
        },
        "lifeCounter.undo": { args in
            var game = try game(args, 0)
            game.undo()
            return game.json
        },
        "lifeCounter.defeat": { args in
            let game = try game(args, 0)
            let id: String? = LibraryPorts.arg(args, 1)["id"]?.stringValue
            let player = try id.flatMap(game.player).orThrow(args)
            let reason = game.defeat(player)
            return reason.map { .object(["out": .bool(true), "reason": .string($0)]) } ?? .object(["out": .bool(false)])
        },
        "lifeCounter.winner": { args in try game(args, 0).winner?.json ?? .null },
        "lifeCounter.recentDelta": { args in
            let now = Date(timeIntervalSince1970: try LibraryPorts.number(args, 2) / 1000)
            let window = LibraryPorts.arg(args, 3).numberValue.map { $0 / 1000 } ?? 1.5
            return .number(Double(try game(args, 0).recentDelta(try LibraryPorts.string(args, 1), now: now, window: window)))
        },
        "lifeCounter.normalizeGame": { args in
            guard let game = LifeGame(json: LibraryPorts.arg(args, 0)) else { return .null }
            return withoutFilledColors(game.json, input: LibraryPorts.arg(args, 0))
        },
    ]

    static func game(_ args: [JSONValue], _ index: Int) throws -> LifeGame {
        try LifeGame(json: LibraryPorts.arg(args, index)).orThrow(args)
    }

    static func int(_ args: [JSONValue], _ index: Int) throws -> Int {
        Int(try LibraryPorts.number(args, index).rounded(.down))
    }

    static func at(_ args: [JSONValue], _ index: Int) -> String {
        LibraryPorts.arg(args, index).stringValue ?? LibraryPorts.now
    }

    /// Swift doplní chybějící barvu hráče (panel ji potřebuje), TypeScript ji nechá prázdnou.
    static func withoutFilledColors(_ output: JSONValue, input: JSONValue) -> JSONValue {
        guard case .object(var object) = output, var players = object["players"]?.arrayValue,
              let raw = input["players"]?.arrayValue else { return output }
        for index in players.indices where index < raw.count && raw[index]["color"] == nil {
            if case .object(var player) = players[index] {
                player["color"] = nil
                players[index] = .object(player)
            }
        }
        object["players"] = .array(players)
        return .object(object)
    }
}

extension Optional {
    func orThrow(_ args: [JSONValue]) throws -> Wrapped {
        guard let self else { throw FixtureError.badArguments(args) }
        return self
    }
}
