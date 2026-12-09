import Foundation
import Testing
@testable import KartickyCore

// Synchronizace s účtem: řádek `library_data` s verzí, jako `push`/`pull` v App.tsx.

/// Účet v paměti, chová se jako Supabase s podmínkou `revision = expected`.
private actor FakeRemote: CloudLibraryRemote {
    var stored: CloudLibrary?
    var writes = 0
    /// Před dalším zápisem zapíše „jiné zařízení“ tuhle knihovnu.
    var otherDeviceWrites: [Library] = []

    init(_ stored: CloudLibrary? = nil) {
        self.stored = stored
    }

    func otherDevice(_ libraries: [Library]) {
        otherDeviceWrites = libraries
    }

    func read() -> CloudLibrary? { stored }

    func write(_ library: Library, expectedRevision: Int?) -> CloudWriteResult {
        writes += 1
        if !otherDeviceWrites.isEmpty {
            let other = otherDeviceWrites.removeFirst()
            stored = CloudLibrary(library: other, revision: (stored?.revision ?? 0) + 1)
        }
        guard stored?.revision == expectedRevision else { return .conflict(stored) }
        let saved = CloudLibrary(library: library, revision: (expectedRevision ?? 0) + 1)
        stored = saved
        return .saved(saved)
    }
}

private let now = "2026-12-09T10:00:00.000Z"

private func card(_ id: String) -> CardPrinting {
    CardPrinting(json: ["id": .string(id), "name": .string("Karta \(id)"), "set": .string("dom")])
}

private func library(_ ids: [String]) -> Library {
    var library = emptyLibrary()
    for id in ids { library.collection = addCard(library.collection, card(id), now: now) }
    return library
}

@Test func firstPushCreatesTheRow() async throws {
    let remote = FakeRemote()
    let sync = LibrarySync(remote: remote)
    let result = try await sync.pull(library(["a"]))
    #expect(result == CloudSyncResult(merged: nil, state: .synced))
    #expect(await remote.stored?.revision == 1)
    #expect(await remote.stored?.library.collection.map(\.card.id) == ["a"])
}

@Test func pullMergesAccountIntoPhone() async throws {
    let remote = FakeRemote(CloudLibrary(library: library(["b"]), revision: 4))
    let sync = LibrarySync(remote: remote)
    let result = try await sync.pull(library(["a"]))
    let merged = try #require(result.merged)
    #expect(Set(merged.collection.map(\.card.id)) == ["a", "b"])
    #expect(result.state == .synced)
    // Spojená knihovna je v účtu s další verzí.
    #expect(await remote.stored == CloudLibrary(library: merged, revision: 5))
}

@Test func samePushIsNotSentAgain() async throws {
    let remote = FakeRemote()
    let sync = LibrarySync(remote: remote)
    _ = try await sync.push(library(["a"]))
    _ = try await sync.push(library(["a"]))
    #expect(await remote.writes == 1)
    _ = try await sync.push(library(["a", "b"]))
    #expect(await remote.writes == 2)
    #expect(await remote.stored?.revision == 2)
}

@Test func conflictMergesAndRetries() async throws {
    let remote = FakeRemote()
    let sync = LibrarySync(remote: remote)
    _ = try await sync.push(library(["a"]))
    // Jiné zařízení zapíše mezi naším čtením a zápisem.
    await remote.otherDevice([library(["a", "x"])])
    let result = try await sync.push(library(["a", "b"]))
    #expect(result.state == .synced)
    let merged = try #require(result.merged)
    #expect(Set(merged.collection.map(\.card.id)) == ["a", "b", "x"])
    #expect(await remote.stored?.library == merged)
}

@Test func givesUpAfterThreeConflicts() async throws {
    let remote = FakeRemote()
    let sync = LibrarySync(remote: remote)
    _ = try await sync.push(library(["a"]))
    await remote.otherDevice([library(["x"]), library(["y"]), library(["z"])])
    let result = try await sync.push(library(["b"]))
    #expect(result.state == .error)
    #expect(await remote.writes == 4)
    // Co přišlo z účtu, telefon převezme i tak (příště se zapíše).
    #expect(Set(result.merged.map { $0.collection.map(\.card.id) } ?? []).isSuperset(of: ["b", "y"]))
}

@Test func deletionOnPhoneWinsInAccount() async throws {
    let before = library(["a", "b"])
    let remote = FakeRemote(CloudLibrary(library: before, revision: 1))
    let sync = LibrarySync(remote: remote)
    // Na telefonu se smazala karta b.
    var after = before
    after.collection.removeAll { $0.card.id == "b" }
    after = recordDeletions(before, after, now: "2026-12-09T11:00:00.000Z")
    let result = try await sync.pull(after)
    #expect(result.merged == nil)
    #expect(await remote.stored?.library.collection.map(\.card.id) == ["a"])
}
