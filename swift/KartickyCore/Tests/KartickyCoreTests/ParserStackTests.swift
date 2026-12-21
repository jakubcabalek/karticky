import Foundation
import Testing
@testable import KartickyCore

// Čtení karet nesmí záviset na velikosti zásobníku volajícího vlákna (na Macu má vlákno na pozadí 512 kB
// a Debug build parseru se do něj nevešel).
@Test func parsingWorksOnSmallStackThread() {
    let done = DispatchSemaphore(value: 0)
    final class Box: @unchecked Sendable { var cards = 0 }
    let box = Box()
    let thread = Thread {
        for deck in OpponentDecks.all.prefix(4) {
            for entry in deck.deck.commander + deck.deck.main {
                _ = EngineCard(entry.card)
                box.cards += 1
            }
        }
        done.signal()
    }
    thread.stackSize = 128 << 10
    thread.start()
    done.wait()
    #expect(box.cards > 100)
}
