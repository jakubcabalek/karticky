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
        if !isFresh(file), let url = BoosterOdds.packsURL {
            var request = URLRequest(url: url)
            request.setValue("Karticky/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status), !data.isEmpty {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
        // Když se stažení nepovede, použije se starší soubor.
        guard let packed = try? Data(contentsOf: file),
              let raw = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        return BoosterPackIndex(data: raw)
    }

    private static func isFresh(_ file: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        guard let modified = attributes?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(modified) < BoosterOddsModel.maxAge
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
