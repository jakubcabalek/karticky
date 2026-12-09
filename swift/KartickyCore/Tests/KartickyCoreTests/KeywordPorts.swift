import Foundation
@testable import KartickyCore

/// Port keywords.ts pro test z fixture („Co karta umí“ v detailu karty).
enum KeywordPorts {
    static let all: [String: LibraryPorts.Port] = [
        "keywords.explainCard": { args in
            let card = args.first?.objectValue ?? [:]
            let keywords = card["keywords"]?.arrayValue?.compactMap(\.stringValue) ?? []
            return .array(explainCard(keywords: keywords, oracleText: card["oracleText"]?.stringValue).map {
                .object(["term": .string($0.term), "text": .string($0.text)])
            })
        },
    ]
}
