import Foundation
import KartickyCore

// MARK: - Uložení dávky

protocol ScanBatchStore: Sendable {
    func load() -> ScanBatch?
    func save(_ batch: ScanBatch)
    func clear()
    /// Naposledy zvolený režim skenu (přežije dokončení dávky).
    var lastTarget: ScanTarget? { get nonmutating set }
}

/// Rozdělaná dávka v `Application Support/karticky-scan-batch-v1.json` (otevíraný booster má vlastní soubor).
struct FileScanBatchStore: ScanBatchStore {
    static let fileName = "karticky-scan-batch-v1.json"
    static let boosterFileName = "karticky-booster-v1.json"
    private let file: JSONFileStore<ScanBatch>
    var url: URL { file.url }

    init(fileName: String = FileScanBatchStore.fileName, directory: URL? = nil) {
        // Bez řazení klíčů, jak se dávka zapisovala vždycky.
        file = JSONFileStore(fileName: fileName, directory: directory, sortedKeys: false)
    }

    func load() -> ScanBatch? { (try? file.load()) ?? nil }
    func save(_ batch: ScanBatch) { try? file.write(batch) }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    var lastTarget: ScanTarget? {
        get {
            UserDefaults.standard.data(forKey: "karticky-scan-target").flatMap { try? JSONDecoder().decode(ScanTarget.self, from: $0) }
        }
        nonmutating set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "karticky-scan-target")
        }
    }
}

/// Dávka jen v paměti: náhledy a testy.
final class MemoryScanBatchStore: ScanBatchStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ScanBatch?
    private var target: ScanTarget?

    init(_ batch: ScanBatch? = nil) { stored = batch }

    func load() -> ScanBatch? { lock.withLock { stored } }
    func save(_ batch: ScanBatch) { lock.withLock { stored = batch } }
    func clear() { lock.withLock { stored = nil } }
    var lastTarget: ScanTarget? {
        get { lock.withLock { target } }
        set { lock.withLock { target = newValue } }
    }
}
