import Foundation

/// Jeden JSON soubor v `Application Support` (statistiky, rozehraná hra, ceny). Čtení nikdy
/// nespadne: chybějící nebo poškozený soubor je `nil`. Zápis vytvoří složku a zapíše soubor
/// atomicky, ať po pádu nezůstane rozepsaný. Knihovna má vlastní `LocalStore` (zálohy, ochrana dat).
struct JSONFileStore<Value: Codable>: Sendable {
    let url: URL
    /// Klíče seřazené (stabilní soubor). Ceny se zapisují bez řazení, jak vždycky.
    let sortedKeys: Bool

    init(fileName: String, directory: URL? = nil, sortedKeys: Bool = true) {
        let support = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appending(path: fileName)
        self.sortedKeys = sortedKeys
    }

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
