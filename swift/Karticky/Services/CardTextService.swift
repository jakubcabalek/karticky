import Foundation
import KartickyCore

/// Český překlad a „Co dělá“ ze serveru (`functions/api/card-text`) a vytištěný text karty
/// ze Scryfallu. Překlad se drží na disku v `Caches/card-text/`, takže se každá karta stahuje jednou.
actor CardTextService {
    static let shared = CardTextService()

    /// Cloudflare Pages, kde běží funkce `functions/api/` (i ceny z obchodů).
    static let apiBase = URL(string: "https://karticky-9w4.pages.dev") ?? URL(filePath: "/")
    private static let scryfall = URL(string: "https://api.scryfall.com") ?? URL(filePath: "/")
    private static let userAgent = "Karticky/0.2 (MTG collection app; +https://karticky-9w4.pages.dev)"

    enum Failure: LocalizedError {
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let message): message
            }
        }
    }

    private let session: URLSession
    private let directory: URL?
    private var memory: [String: CardText] = [:]
    private var printed: [String: PrintedText] = [:]

    init(session: URLSession = .shared, directory: URL? = nil) {
        self.session = session
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "card-text", directoryHint: .isDirectory)
    }

    /// Překlad, který už je v paměti nebo na disku (bez sítě), aby detail neblikal.
    func cached(oracleId: String) -> CardText? {
        let key = oracleId.lowercased()
        if let text = memory[key] { return text }
        guard let file = file(for: key), let data = try? Data(contentsOf: file),
              let text = try? JSONDecoder().decode(CardText.self, from: data),
              text.promptVersion == CardText.promptVersion else { return nil }
        memory[key] = text
        return text
    }

    func text(oracleId: String) async throws -> CardText {
        if let text = cached(oracleId: oracleId) { return text }
        guard let url = CardText.url(base: Self.apiBase, oracleId: oracleId) else {
            throw Failure.unavailable(String(localized: "Tahle karta nemá Oracle id, překlad nejde najít."))
        }
        let (data, response) = try await session.data(for: request(url))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw Failure.unavailable(message ?? String(localized: "Překlad se nepovedl, zkus to za chvíli."))
        }
        let text = try JSONDecoder().decode(CardText.self, from: data)
        let key = oracleId.lowercased()
        memory[key] = text
        if let directory, let file = file(for: key) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return text
    }

    /// Text v jazyce karty (`printed_text`) pro přepínač „Česky / Italsky“.
    func printedText(cardId: String) async throws -> PrintedText? {
        if let text = printed[cardId] { return text }
        guard !cardId.isEmpty else { return nil }
        let url = Self.scryfall.appending(path: "cards").appending(path: cardId)
        let (data, response) = try await session.data(for: request(url))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let text = PrintedText.parse(try JSONDecoder().decode(JSONValue.self, from: data))
        printed[cardId] = text
        return text
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func file(for key: String) -> URL? {
        guard UUID(uuidString: key) != nil else { return nil }
        return directory?.appending(path: "\(key).json")
    }
}
