import Foundation
import KartickyCore

/// Stažení veřejného balíčku z odkazu na Archidekt nebo Moxfield (`DeckLink`). Bez cache:
/// balíček se stahuje jednou při importu a autor ho mezitím mohl změnit.
actor DeckLinkClient {
    static let shared = DeckLinkClient()

    enum Failure: LocalizedError {
        case notFound(DeckSite)
        case refused(DeckSite)
        case busy(DeckSite)
        case unreadable(DeckSite)
        case empty(DeckSite)

        var errorDescription: String? {
            switch self {
            case .notFound(let site):
                String(localized: "Balíček na \(site.label) jsme nenašli. Je veřejný?")
            case .refused(let site):
                String(localized: "\(site.label) nás k balíčku nepustil. Vlož místo odkazu export seznamu.")
            case .busy(let site):
                String(localized: "\(site.label) je teď přetížený. Zkus to za chvíli znovu.")
            case .unreadable(let site):
                String(localized: "Odpověď z \(site.label) neumíme přečíst. Vlož místo odkazu export seznamu.")
            case .empty(let site):
                String(localized: "Balíček na \(site.label) je prázdný.")
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func deck(_ link: DeckLink) async throws -> LinkedDeck {
        guard let url = link.apiURL else { throw Failure.notFound(link.site) }
        let (data, response) = try await session.data(for: .karticky(url, timeout: 30))
        switch response.httpStatus {
        case 200..<300: break
        case 404, 410: throw Failure.notFound(link.site)
        case 401, 403: throw Failure.refused(link.site)
        case 429, 500...: throw Failure.busy(link.site)
        default: throw URLError(.badServerResponse)
        }
        guard let json = try? JSONValue.parse(data), let deck = link.read(json) else { throw Failure.unreadable(link.site) }
        guard !deck.lines.isEmpty else { throw Failure.empty(link.site) }
        return deck
    }
}
