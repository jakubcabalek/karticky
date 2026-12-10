import Foundation
import KartickyCore
import KartickyUI
import Testing
@testable import Karticky

/// Draft v aplikaci: rozehraný draft přežije zavření, uložení do Balíčků ho smaže.
@MainActor
struct DraftModelTests {
    private func store() -> JSONFileStore<DraftModel.Saved> {
        JSONFileStore(fileName: "draft-\(UUID().uuidString).json", directory: FileManager.default.temporaryDirectory)
    }

    @Test func unfinishedDraftCanBeResumed() async throws {
        let file = store()
        let model = DraftModel(source: .preview, store: file)
        #expect(model.saved == nil)
        await model.start(DraftModel.previewSets[0])
        for _ in 0..<5 {
            let card = try #require(model.draft?.currentPack.first)
            model.take(card.id)
        }
        model.saveNow()

        let reopened = DraftModel(source: .preview, store: file)
        let saved = try #require(reopened.saved)
        #expect(saved.draft.myPicks.count == 5)
        reopened.resume()
        #expect(reopened.phase == .picking)
        #expect(reopened.draft?.currentPack.map(\.id) == model.draft?.currentPack.map(\.id))
        #expect(reopened.saved == nil)
    }

    @Test func savingTheDeckForgetsTheDraft() async throws {
        let file = store()
        let model = DraftModel(source: .preview, draft: DraftModel.preview(finished: true).draft, store: file)
        model.saveNow()
        #expect(file.read() != nil)
        let app = AppModel(store: MemoryLibraryStore(), library: Library(), clock: { Date(timeIntervalSince1970: 1_794_916_800) })
        let spells = model.mainCards.count
        let id = try #require(model.save(to: app))
        let deck = try #require(app.library.decks.first { $0.id == id })
        // Ukázková edice nemá základní země: v balíčku jsou jen karty z draftu.
        #expect(deck.main.reduce(0) { $0 + $1.quantity } == spells)
        #expect(!deck.sideboard.isEmpty)
        #expect(model.draft == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(file.read() == nil)
    }

    @Test func discardRemovesTheSavedDraft() async throws {
        let file = store()
        try file.write(DraftModel.Saved(draft: try #require(DraftModel.preview().draft), deck: DraftDeck(), rivals: []))
        let model = DraftModel(source: .preview, store: file)
        #expect(model.saved != nil)
        model.discardSaved()
        #expect(model.saved == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(file.read() == nil)
    }
}
