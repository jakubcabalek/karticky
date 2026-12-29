import Foundation

/// Soubor na disku je, ale teď nejde přečíst (telefon ještě nebyl odemčen, chyba disku).
/// Nic se pak nesmí uložit, jinak by prázdná data přepsala skutečná.
struct FileUnreadable: Error {
    var underlying: Error
}

/// Přečte uložený soubor. `nil` = soubor není, nebo je poškozený: ten se odloží vedle jako
/// `….broken-<čas>.json`, ať ho další zápis nepřepíše. Existující, ale nečitelný soubor je `FileUnreadable`.
func readSavedFile<Value>(_ url: URL, fileManager: FileManager = .default, decode: (Data) throws -> Value) throws -> Value? {
    guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
    let data: Data
    do {
        data = try Data(contentsOf: url)
    } catch {
        throw FileUnreadable(underlying: error)
    }
    do {
        return try decode(data)
    } catch {
        let stamp = Int(Date().timeIntervalSince1970)
        let broken = url.deletingPathExtension().appendingPathExtension("broken-\(stamp).json")
        try? fileManager.moveItem(at: url, to: broken)
        return nil
    }
}

/// Jeden JSON soubor v `Application Support` (statistiky, rozehraná hra, ceny). Zápis vytvoří složku
/// a zapíše soubor atomicky, ať po pádu nezůstane rozepsaný. Knihovna má navíc zálohy (`LocalStore`).
struct JSONFileStore<Value: Codable>: Sendable {
    let url: URL
    /// Klíče seřazené (stabilní soubor). Ceny se zapisují bez řazení, jak vždycky.
    let sortedKeys: Bool

    init(fileName: String, directory: URL? = nil, sortedKeys: Bool = true) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: fileName)
        self.sortedKeys = sortedKeys
    }

    /// Data, která nejde získat znovu (statistiky, hra, historie cen): poškozený soubor se odloží,
    /// nečitelný je chyba (`readSavedFile`).
    func load() throws -> Value? {
        try readSavedFile(url) { try JSONDecoder().decode(Value.self, from: $0) }
    }

    /// Data, o která tolik nejde (stažené ceny, průběh jedné hry): co nejde přečíst, je `nil`.
    func read() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func write(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        if sortedKeys { encoder.outputFormatting = [.sortedKeys] }
        try encoder.encode(value).write(to: url, options: [.atomic])
    }
}

/// Uložení se odloží (např. o 400 ms), ať se při rychlém klikání nezapisuje po každé změně;
/// každá další změna odklad prodlouží. Používají ho knihovna, ceny, Statistiky, Hra a Draft.
@MainActor
final class SaveDebouncer {
    private var pending: Task<Void, Never>?

    /// Něco čeká na zápis.
    var isPending: Bool { pending != nil }

    /// Zapíše za `delay`, pokud mezitím nepřijde další `schedule` nebo `cancel`.
    func schedule(after delay: Duration, _ save: @escaping @MainActor () async -> Void) {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}
