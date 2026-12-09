import Foundation
import KartickyCore

/// Kam se knihovna ukládá. V aplikaci soubor, v náhledech a testech paměť.
protocol LibraryStore: Sendable {
    /// Uložená knihovna. Chyba znamená, že data teď přečíst nejdou (zamčený telefon, chyba disku):
    /// pak se nesmí nic uložit, jinak by prázdná knihovna přepsala skutečnou.
    func load() async throws -> Library
    func save(_ library: Library) async throws
}

/// Knihovnu teď nejde přečíst, i když na disku je.
struct LibraryUnreadable: Error {
    var underlying: Error
}

/// Knihovna v `Application Support/karticky-library-v1.json` (stejný název jako klíč v AsyncStorage
/// Expo aplikace). Zápis je atomický: rozepsaný soubor nikdy nenahradí dobrý.
/// Jednou denně se před zápisem odloží záloha (`….backup.json`); když je hlavní soubor poškozený,
/// načte se záloha.
actor FileLibraryStore: LibraryStore {
    static let fileName = "karticky-library-v1.json"
    static let backupInterval: TimeInterval = 24 * 3600
    nonisolated let url: URL
    nonisolated let backupURL: URL
    private let fileManager = FileManager()

    init(directory: URL? = nil) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: Self.fileName)
        backupURL = url.deletingPathExtension().appendingPathExtension("backup.json")
    }

    /// Chybějící soubor = prázdná knihovna (první spuštění). Poškozený soubor se odloží vedle
    /// (ať se neztratí) a načte se záloha. Soubor, který existuje, ale přečíst nejde, je chyba.
    func load() throws -> Library {
        if let library = try read(url) { return library }
        // Hlavní soubor chybí nebo je poškozený: záloha, jinak prázdná knihovna.
        return try read(backupURL) ?? emptyLibrary()
    }

    /// `nil` = soubor není nebo je poškozený (a byl odložen).
    private func read(_ file: URL) throws -> Library? {
        guard fileManager.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            // Soubor tu je, ale přečíst nejde (ochrana dat před prvním odemčením, chyba disku).
            throw LibraryUnreadable(underlying: error)
        }
        do {
            return try Library.decode(data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let broken = file.deletingPathExtension().appendingPathExtension("broken-\(stamp).json")
            try? fileManager.moveItem(at: file, to: broken)
            return nil
        }
    }

    func save(_ library: Library) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        backUpIfDue()
        try library.encoded().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Záloha předchozí verze nejvýš jednou za den. Selhání zálohy zápis nezastaví.
    private func backUpIfDue() {
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        let attributes = try? fileManager.attributesOfItem(atPath: backupURL.path(percentEncoded: false))
        if let modified = attributes?[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < Self.backupInterval { return }
        let temporary = backupURL.appendingPathExtension("tmp")
        try? fileManager.removeItem(at: temporary)
        guard (try? fileManager.copyItem(at: url, to: temporary)) != nil else { return }
        if fileManager.fileExists(atPath: backupURL.path(percentEncoded: false)) {
            _ = try? fileManager.replaceItemAt(backupURL, withItemAt: temporary)
        } else {
            try? fileManager.moveItem(at: temporary, to: backupURL)
        }
        // Kopie má datum originálu; datum zálohy je teď.
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: backupURL.path(percentEncoded: false))
    }
}

/// Knihovna jen v paměti: náhledy, snapshoty, testy.
actor MemoryLibraryStore: LibraryStore {
    private(set) var library: Library
    private(set) var saves = 0
    /// Test: kolikrát ještě má načtení selhat.
    private var failingLoads = 0

    init(_ library: Library = emptyLibrary(), failingLoads: Int = 0) {
        self.library = library
        self.failingLoads = failingLoads
    }

    func load() throws -> Library {
        if failingLoads > 0 {
            failingLoads -= 1
            throw LibraryUnreadable(underlying: CocoaError(.fileReadNoPermission))
        }
        return library
    }

    func save(_ library: Library) {
        self.library = library
        saves += 1
    }
}
