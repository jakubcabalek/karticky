import Foundation
import KartickyCore

/// Stahování doporučení z EDHREC: odpovědi v `Caches/edhrec/<slug>.json` na týden (EDHREC je přepočítává
/// zhruba jednou denně a velitel se nemění), mezi dotazy na síť aspoň sekunda.
actor EdhrecClient {
    static let shared = EdhrecClient()
    static let maxAge: TimeInterval = 7 * 24 * 3600

    private let session: URLSession
    private let directory: URL
    private let pace: Duration = .seconds(1)
    private var lastRequest: ContinuousClock.Instant?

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

    private func page(slug: String) async throws -> EdhrecPage? {
        let file = directory.appending(path: "\(slug).json")
        if let cached = cachedData(file), let page = Edhrec.parse(try JSONValue.parse(cached)) { return page }
        guard let url = Edhrec.url(slug: slug) else { return nil }
        await waitForTurn()
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Karticky/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")",
                         forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Neznámý velitel: EDHREC vrací 403 nebo 404.
        if status == 403 || status == 404 { return nil }
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        guard let page = Edhrec.parse(try JSONValue.parse(data)) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return page
    }

    private func cachedData(_ file: URL) -> Data? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        guard let modified = attributes?[.modificationDate] as? Date, Date().timeIntervalSince(modified) < Self.maxAge else { return nil }
        return try? Data(contentsOf: file)
    }

    private func waitForTurn() async {
        let clock = ContinuousClock()
        if let lastRequest {
            let next = lastRequest.advanced(by: pace)
            if next > clock.now { try? await Task.sleep(until: next, clock: clock) }
        }
        lastRequest = clock.now
    }
}
