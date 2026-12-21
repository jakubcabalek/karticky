import Foundation

/// Zásobník vlákna, na kterém běží čtení karet a hry enginu.
let engineStackSize = 64 << 20

/// Značka vlákna s velkým zásobníkem. `Thread.current.stackSize` na Linuxu velikost neukazuje, takže by vnořené
/// čtení karty spouštělo další vlákna a čekání na líně vytvářené globální hodnoty mezi nimi zablokovalo testy.
private let largeStackKey = "cz.karticky.largeStack"

/// Běží kód na vlákně z `onLargeStack`?
var isOnLargeStack: Bool { Thread.current.threadDictionary[largeStackKey] != nil }

/// Spustí `body` na vlákně s velkým zásobníkem a počká na výsledek.
///
/// Čtení textu karet a plánování dopředu se zanořují hluboko a v ladicím buildu mají obří rámce. Vedlejší
/// vlákna mají na iOS a macOS jen 512 KB (DispatchQueue, Swift Concurrency), hry a čtení karet na nich
/// padaly signálem 10 (SIGBUS, „Thread stack size exceeded“). Na vlákně, které už velký zásobník má,
/// běží `body` rovnou.
func onLargeStack<T>(_ body: () -> T) -> T {
    if isOnLargeStack { return body() }
    return withoutActuallyEscaping(body) { body in
        let box = LargeStackBox(body)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            Thread.current.threadDictionary[largeStackKey] = true
            box.result = box.body?()
            // Vlákno ještě chvíli žije: práci pustí dřív, než `withoutActuallyEscaping` skončí.
            box.body = nil
            done.signal()
        }
        thread.stackSize = engineStackSize
        thread.start()
        done.wait()
        return box.result!
    }
}

/// Práce a její výsledek předávané mezi vlákny: v jednu chvíli je drží jen jedno vlákno.
private final class LargeStackBox<T>: @unchecked Sendable {
    var body: (() -> T)?
    var result: T?
    init(_ body: @escaping () -> T) { self.body = body }
}
