import Foundation
import Testing
@testable import KartickyCore

@Test func pacerSpacesRequestsAskedAtOnce() {
    var pacer = RequestPacer(pace: .milliseconds(100))
    let start = ContinuousClock.now
    #expect(pacer.reserve(now: start) == start)
    #expect(pacer.reserve(now: start) == start.advanced(by: .milliseconds(100)))
    #expect(pacer.reserve(now: start) == start.advanced(by: .milliseconds(200)))
}

@Test func pacerDoesNotDelayAfterAPause() {
    var pacer = RequestPacer(pace: .seconds(1))
    let start = ContinuousClock.now
    _ = pacer.reserve(now: start)
    let later = start.advanced(by: .seconds(5))
    #expect(pacer.reserve(now: later) == later)
}

@Test func freshFileExpires() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "fresh-file-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = FreshFile(folder.appending(path: "cards/bolt.json"), maxAge: 60)
    #expect(!file.isFresh())
    #expect(file.freshData() == nil)
    file.store(Data("[1]".utf8))
    #expect(file.freshData() == Data("[1]".utf8))
    let later = Date().addingTimeInterval(120)
    #expect(!file.isFresh(now: later))
    #expect(file.freshData(now: later) == nil)
}
