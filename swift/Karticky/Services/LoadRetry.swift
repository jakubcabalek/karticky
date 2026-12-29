import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Uložená data teď nejdou přečíst: načtení se zopakuje, až iOS zpřístupní chráněná data (první
/// odemčení telefonu) nebo se aplikace vrátí do popředí. Používají ho knihovna, Hra, Statistiky a ceny.
@MainActor
final class LoadRetry {
    private var observers: [NSObjectProtocol] = []

    /// `load` se po další příležitosti zavolá znovu; po úspěchu se pokusy zruší přes `stop`.
    func start(_ load: @escaping @MainActor () async -> Void) {
        #if canImport(UIKit)
        guard observers.isEmpty else { return }
        let names = [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in await load() }
            }
        }
        #endif
    }

    func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }
}
