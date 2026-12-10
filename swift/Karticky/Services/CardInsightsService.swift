import Foundation
import KartickyCore
import Observation

/// Verze karty a levnější alternativy ze Scryfallu (přes sdílený `ScryfallClient`, odstup 100 ms).
/// Výsledky drží v paměti po dobu běhu aplikace: ceny se mění jednou denně.
actor CardInsightsService {
    static let shared = CardInsightsService()

    private var versionsCache: [String: [CardVersion]] = [:]
    private var candidatesCache: [String: [CardVersion]] = [:]

    /// Všechny tisky karty (i promo a digitální, kvůli jménům z Universes Within), nejnovější první.
    func versions(of card: CardPrinting) async throws -> [CardVersion] {
        let key = card.oracleId ?? card.name
        if let cached = versionsCache[key] { return cached }
        let query = card.oracleId.map { "oracleid:\($0)" } ?? "!\"\(card.name)\""
        let raw = try await ScryfallClient.shared.searchRaw(query, unique: .prints, includeExtras: true, maxPages: 4)
        let versions = raw.map(CardVersion.init(scryfall:))
        versionsCache[key] = versions
        return versions
    }

    /// Kandidáti na alternativu: karty se stejným textem pod jiným jménem a podobné karty
    /// (od každé nejlevnější tisk). Neplatný dotaz (400) se přeskočí, síťová chyba se ohlásí.
    func candidates(for card: CardPrinting) async throws -> [CardVersion] {
        let key = card.oracleId ?? card.name
        if let cached = candidatesCache[key] { return cached }
        var result: [CardVersion] = []
        var failure: Error?
        var succeeded = false
        let queries = [
            Alternatives.sameRulesQuery(card).map { "\($0) prefer:eur-low" },
            Alternatives.similarQuery(card)
        ].compactMap { $0 }
        for query in queries {
            do {
                let raw = try await ScryfallClient.shared.searchRaw(query, unique: .cards, order: "edhrec", maxPages: 2)
                result += raw.map(CardVersion.init(scryfall:))
                succeeded = true
            } catch ScryfallClient.Failure.status(400) {
                succeeded = true
            } catch {
                failure = error
            }
        }
        if !succeeded, let failure { throw failure }
        candidatesCache[key] = result
        return result
    }
}

/// Šance na karty v boosterech: soubor z releasu `booster-odds` (počítá ho týdně workflow z MTGJSON),
/// uložený v `Caches/booster-odds/`, stažený znovu nejdřív po týdnu. Když se stažení nepovede,
/// použije se starší soubor.
@MainActor @Observable
final class BoosterOddsModel {
    static let shared = BoosterOddsModel()
    nonisolated static let maxAge: TimeInterval = 7 * 24 * 3600

    enum Phase: Equatable {
        case idle, loading, loaded, failed
    }

    private(set) var phase = Phase.idle
    private(set) var index: BoosterOddsIndex?
    private var loading: Task<Void, Never>?
    private let file: URL

    init(index: BoosterOddsIndex? = nil) {
        file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "booster-odds").appending(path: BoosterOdds.fileName)
        if let index {
            self.index = index
            phase = .loaded
        }
    }

    func chances(for card: CardPrinting) -> [BoosterChance] {
        guard let oracleId = card.oracleId else { return [] }
        return index?.chances(oracleId: oracleId) ?? []
    }

    /// Načte index (jednou za běh aplikace; souběžná volání počkají na stejné načítání).
    func load() async {
        if index != nil { return }
        // Testy (snímky obrazovek) nestahují ani nerozbalují 3 MB index: zpomaloval by další snímky.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        if let loading {
            await loading.value
            return
        }
        phase = .loading
        let task = Task { await self.performLoad() }
        loading = task
        await task.value
        loading = nil
    }

    private func performLoad() async {
        let file = self.file
        if !Self.isFresh(file), let url = BoosterOdds.url {
            var request = URLRequest(url: url)
            request.setValue("Karticky/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status), !data.isEmpty {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
        let index = await Task.detached(priority: .userInitiated) { Self.decode(file) }.value
        self.index = index
        phase = index == nil ? .failed : .loaded
    }

    private nonisolated static func isFresh(_ file: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        guard let modified = attributes?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(modified) < maxAge
    }

    private nonisolated static func decode(_ file: URL) -> BoosterOddsIndex? {
        guard let packed = try? Data(contentsOf: file),
              let raw = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        return BoosterOddsIndex(data: raw)
    }
}
