import Foundation
import KartickyCore

/// Odkud Otevírání boosteru bere složení boosteru a ceny jeho karet (v testech a náhledech bez sítě).
struct BoosterDataSource: Sendable {
    var pack: @Sendable (BoosterKind) async -> BoosterPack?
    var prices: @Sendable (BoosterKind, BoosterPack) async throws -> BoosterPrices

    static let live = BoosterDataSource(
        pack: { await BoosterData.shared.pack($0) },
        prices: { try await BoosterData.shared.prices($0, $1) }
    )
    static let none = BoosterDataSource(pack: { _ in nil }, prices: { _, _ in BoosterPrices([]) })
}

/// Složení boosterů (soubor z releasu `booster-odds`, znovu nejdřív po týdnu) a ceny karet jednoho
/// druhu boosteru ze Scryfallu (platí do konce dne). Obojí v `Caches`.
actor BoosterData {
    static let shared = BoosterData()

    private struct SavedPrices: Codable {
        var day: String
        var prices: BoosterPrices
    }

    private var index: BoosterPackIndex?
    private var loading: Task<BoosterPackIndex?, Never>?
    private let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]

    func pack(_ kind: BoosterKind) async -> BoosterPack? {
        await loadIndex()?.pack(set: kind.set, booster: kind.booster)
    }

    private func loadIndex() async -> BoosterPackIndex? {
        if let index { return index }
        let file = caches.appending(path: "booster-odds").appending(path: BoosterOdds.packsFileName)
        let task = loading ?? Task.detached(priority: .userInitiated) { await Self.loadFile(file) }
        loading = task
        index = await task.value
        loading = nil
        return index
    }

    private static func loadFile(_ file: URL) async -> BoosterPackIndex? {
        let cache = FreshFile(file, maxAge: BoosterOddsModel.maxAge)
        if !cache.isFresh(), let url = BoosterOdds.packsURL,
           let (data, response) = try? await URLSession.shared.data(for: .karticky(url, accept: nil)),
           (200..<300).contains(response.httpStatus), !data.isEmpty {
            cache.store(data)
        }
        // Když se stažení nepovede, použije se starší soubor.
        guard let packed = try? Data(contentsOf: file),
              let raw = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        return BoosterPackIndex(data: raw)
    }

    func prices(_ kind: BoosterKind, _ pack: BoosterPack) async throws -> BoosterPrices {
        let day = String(isoString(Date()).prefix(10))
        let store = JSONFileStore<SavedPrices>(
            fileName: "\(kind.set)-\(kind.booster).json", directory: caches.appending(path: "booster-prices"), sortedKeys: false
        )
        if let saved = store.read(), saved.day == day { return saved.prices }
        let found = try await ScryfallClient.shared.collection(pack.printings).found
        let prices = BoosterPrices(found)
        try? store.write(SavedPrices(day: day, prices: prices))
        return prices
    }
}
