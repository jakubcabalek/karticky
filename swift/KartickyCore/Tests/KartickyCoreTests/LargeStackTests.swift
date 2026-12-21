import Foundation
import Testing
@testable import KartickyCore

/// Hry a čtení karet běží na vlákně s velkým zásobníkem (na vedlejších vláknech padaly signálem 10).
@Test func engineWorkRunsOnLargeStack() {
    let (size, nestedSame) = onLargeStack {
        let outer = Thread.current
        let nested = onLargeStack { Thread.current }
        return (Thread.current.stackSize, nested === outer && isOnLargeStack)
    }
    #expect(size >= engineStackSize)
    #expect(nestedSame)
}
