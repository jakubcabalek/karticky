import Foundation
import KartickyCore

/// Stahování doporučení z EDHREC: odpovědi v `Caches/edhrec/<slug>.json` (karty v `cards/`) na týden (EDHREC je přepočítává
/// zhruba jednou denně a velitel se nemění), mezi dotazy na síť aspoň sekunda.
actor EdhrecClient {
    static let shared = EdhrecClient()
    static let maxAge: TimeInterval = 7 * 24 * 3600

    private let session: URLSession
    private let directory: URL
    private var pacer = RequestPacer(pace: .seconds(1))

    init(session: URLSession = .shared, directory: URL? = nil) {
        self.session = session
        self.directory = directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "edhrec")
    }

    /// Stránka pro velitele balíčku (u partnerů nejdřív dvojice). nil = EDHREC velitele nezná.
    func page(commanders: [String]) async throws -> EdhrecPage? {
        var lastError: Error?
        for slug in Edhrec.pageSlugs(commanders: commanders) {
            do {
                if let page = try await page(slug: slug) { return page }
            } catch {
                lastError = error
            }
        }
        if let lastError { throw lastError }
        return nil
    }

    /// Stránka karty (s čím se hraje) pro „Hodí se k balíčku“. nil = EDHREC kartu nezná.
    func cardPage(name: String) async throws -> EdhrecCardPage? {
        let slug = Edhrec.slug(name)
        guard !slug.isEmpty, let url = Edhrec.cardURL(slug: slug) else { return nil }
        return try await fetch(url, file: directory.appending(path: "cards/\(slug).json"), parse: Edhrec.parseCardPage)
    }

    private func page(slug: String) async throws -> EdhrecPage? {
        guard let url = Edhrec.url(slug: slug) else { return nil }
        return try await fetch(url, file: directory.appending(path: "\(slug).json"), parse: Edhrec.parse)
    }

    private func fetch<Page>(_ url: URL, file: URL, parse: (JSONValue) -> Page?) async throws -> Page? {
        let cache = FreshFile(file, maxAge: Self.maxAge)
        if let cached = cache.freshData(), let page = parse(try JSONValue.parse(cached)) { return page }
        try? await ContinuousClock().sleep(until: pacer.reserve())
        let (data, response) = try await session.data(for: .karticky(url))
        let status = response.httpStatus
        // Neznámý velitel nebo karta: EDHREC vrací 403 nebo 404.
        if status == 403 || status == 404 { return nil }
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        guard let page = parse(try JSONValue.parse(data)) else { return nil }
        cache.store(data)
        return page
    }
}
