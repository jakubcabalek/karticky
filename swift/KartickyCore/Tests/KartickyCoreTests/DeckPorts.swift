import Foundation
@testable import KartickyCore

/// Porty linky „balíčky“ (deckStats.ts, deckText.ts) pro test z fixture.
enum DeckPorts {
    static let all: [String: LibraryPorts.Port] = [
        "deckStats.deckStats": { args in
            let stats = deckStats(try LibraryPorts.deck(args, 0))
            return .object([
                "total": .number(Double(stats.total)),
                "curve": .array(stats.curve.map { .number(Double($0)) }),
                "averageManaValue": stats.averageManaValue.map(JSONValue.number) ?? .null,
                "types": .array(stats.types.map { .object(["type": .string($0.type), "count": .number(Double($0.count))]) }),
                "colors": .array(stats.colors.map { .object(["color": .string($0.color), "count": .number(Double($0.count))]) }),
                "unknown": .number(Double(stats.unknown))
            ])
        },
        "deckStats.cardsWord": { args in .string(cardsWord(Int(try LibraryPorts.number(args, 0)))) },
        "deckStats.deckProblems": { args in .array(deckProblems(try LibraryPorts.deck(args, 0)).map(JSONValue.string)) },
        "deckText.parseDecklist": { args in
            let options = LibraryPorts.arg(args, 1).objectValue ?? [:]
            let result = parseDecklist(try LibraryPorts.string(args, 0), commander: options["commander"] == .bool(true))
            return .object([
                "lines": .array(result.lines.map(lineJSON)),
                "unreadable": .array(result.unreadable.map(JSONValue.string))
            ])
        },
        "deckText.identifierFor": { args in identifierFor(try line(LibraryPorts.arg(args, 0))).json },
        "deckText.deckToText": { args in .string(deckToText(try LibraryPorts.deck(args, 0))) }
    ]

    static func lineJSON(_ line: DeckLine) -> JSONValue {
        var object: [String: JSONValue] = [
            "quantity": .number(Double(line.quantity)), "name": .string(line.name),
            "finish": .string(line.finish.rawValue), "board": .string(line.board.rawValue)
        ]
        if let set = line.set { object["set"] = .string(set) }
        if let number = line.number { object["number"] = .string(number) }
        return .object(object)
    }

    static func line(_ value: JSONValue) throws -> DeckLine {
        guard let object = value.objectValue, let name = object["name"]?.stringValue else { throw FixtureError.badArguments([value]) }
        return DeckLine(
            quantity: Int(object["quantity"]?.numberValue ?? 1), name: name,
            set: object["set"]?.stringValue, number: object["number"]?.stringValue,
            finish: object["finish"]?.stringValue.flatMap(Finish.init(rawValue:)) ?? .nonfoil,
            board: object["board"]?.stringValue.flatMap(DeckBoard.init(rawValue:)) ?? .main
        )
    }
}
