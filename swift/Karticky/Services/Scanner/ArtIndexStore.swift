import Foundation
import KartickyCore

/// Index ilustrací pro sken (`ArtIndex`, ~5 MB). Je přibalený v aplikaci (`scripts/testflight.sh`);
/// kvůli novým edicím se jednou týdně stáhne čerstvý z releasu `scan-index` do Caches. Bez indexu
/// skener čte jen text.
actor ArtIndexStore {
    static let shared = ArtIndexStore()
    private static let maxAge: TimeInterval = 7 * 24 * 3600

    private var index: ArtIndex?
    private var refreshing: Task<ArtIndex?, Never>?
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: ArtIndex.fileName)

    /// Index, který je po ruce, hned; stažení nového běží na pozadí a použije se příště. Čeká se na něj,
    /// jen když v aplikaci žádný není.
    func load() async -> ArtIndex? {
        // Testy nic nestahují.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return nil }
        if index == nil {
            let bundled = Bundle.main.url(forResource: "scan-index-v1", withExtension: "bin")
            index = Self.read(file) ?? bundled.flatMap(Self.read)
        }
        if !isFresh, refreshing == nil {
            refreshing = Task { await self.download() }
        }
        if let index { return index }
        return await refreshing?.value
    }

    private var isFresh: Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        guard let modified = attributes?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(modified) < Self.maxAge
    }

    private func download() async -> ArtIndex? {
        defer { refreshing = nil }
        guard let url = URL(string: "https://github.com/jakubcabalek/karticky/releases/download/scan-index/\(ArtIndex.fileName)")
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Karticky/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let fresh = ArtIndex(data)
        else { return nil }
        try? data.write(to: file, options: .atomic)
        index = fresh
        return fresh
    }

    private static func read(_ url: URL) -> ArtIndex? {
        (try? Data(contentsOf: url, options: .mappedIfSafe)).flatMap(ArtIndex.init)
    }
}
