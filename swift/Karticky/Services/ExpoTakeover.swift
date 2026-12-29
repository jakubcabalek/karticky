import Foundation
import KartickyCore
#if canImport(UIKit)
import UIKit
#endif

/// Převzetí dat z Expo aplikace (docs/swiftui-plan.md, bod 4.6). Swift aplikace ji v TestFlightu
/// nahradila pod stejným bundle id, takže její AsyncStorage na telefonu zůstala. Jednou po instalaci
/// se z ní knihovna spojí se Swift knihovnou (nikdy nepřepíše) a rozehraná hra se převezme, když
/// ve Swift aplikaci žádná není. Expo data zůstanou na místě beze změny.
///
/// Proběhne před prvním načtením knihovny a hry (`KartickyApp`), proto `AppModel` a `GameModel`
/// nic nevědí.
enum ExpoTakeover {
    static let doneKey = "expoTakeoverDone-v1"
    static let summaryKey = "expoTakeoverSummary"

    /// Co se převzalo (pro Nastavení).
    struct Summary: Codable, Equatable {
        var date: String
        var cards: Int
        var wishes: Int
        var decks: Int
        var game: Bool
    }

    /// Převzetí rozběhnuté při startu; načtení knihovny a hry na ně počká.
    @MainActor private static var running: Task<Void, Never>?

    @MainActor static func finished() async {
        if running == nil {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-KartickySampleLibrary") { return }
            #endif
            // Testy aplikace běží v ní: převzetí se tam zkouší přímo přes `run`.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
            #if canImport(UIKit)
            // Před prvním odemčením telefonu (obnova na pozadí) se Expo data přečíst nedají:
            // převzetí počká na další spuštění, jinak by se zapsalo, že je hotové, a nic by se nepřevzalo.
            guard UIApplication.shared.isProtectedDataAvailable else { return }
            #endif
            running = Task.detached(priority: .userInitiated) { await run() }
        }
        await running?.value
    }

    static var summary: Summary? {
        UserDefaults.standard.data(forKey: summaryKey).flatMap { try? JSONDecoder().decode(Summary.self, from: $0) }
    }

    static func expoDirectories() -> [URL] {
        let fileManager = FileManager.default
        return ExpoStorage.directories(
            applicationSupport: fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
            documents: fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0],
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "com.jakubcabalek.karticky"
        )
    }

    /// Jedno převzetí. Když něco nejde přečíst nebo uložit, nic se neoznačí a zkusí se to při dalším spuštění.
    static func run(
        defaults: UserDefaults = .standard,
        directories: [URL] = expoDirectories(),
        libraryStore: LibraryStore = FileLibraryStore(),
        gameStore: GameStore = FileGameStore(),
        now: Date = Date()
    ) async {
        guard !defaults.bool(forKey: doneKey) else { return }
        let expo = readExpoData(directories: directories)
        var summary = Summary(date: now.formatted(.iso8601.year().month().day()), cards: 0, wishes: 0, decks: 0, game: false)

        if let expoLibrary = expo.library {
            guard let current = try? await libraryStore.load() else { return }
            let merged = takeOverExpoLibrary(current, expoLibrary)
            if merged != current {
                do { try await libraryStore.save(merged) } catch { return }
            }
            summary.cards = expoLibrary.collection.reduce(0) { $0 + $1.quantity }
            summary.wishes = expoLibrary.wishlist.count
            summary.decks = expoLibrary.decks.count
        }
        if let expoGame = expo.game {
            do {
                if try await gameStore.load() == nil {
                    try await gameStore.save(expoGame)
                    summary.game = true
                }
            } catch { return }
        }

        defaults.set(true, forKey: doneKey)
        if !expo.isEmpty, let data = try? JSONEncoder().encode(summary) {
            defaults.set(data, forKey: summaryKey)
        }
    }
}
