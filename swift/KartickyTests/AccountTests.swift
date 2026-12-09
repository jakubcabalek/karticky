import Foundation
import KartickyCore
import Testing
@testable import Karticky

@MainActor
struct AccountTests {
    @Test func configNeedsUrlAndKey() {
        #expect(CloudConfig.from(url: "https://abc.supabase.co", key: "sb_publishable_x")?.url.host() == "abc.supabase.co")
        // Bez Secrets.xcconfig zůstane v Info.plist prázdná hodnota nebo nenahrazená proměnná.
        #expect(CloudConfig.from(url: "", key: "") == nil)
        #expect(CloudConfig.from(url: "$(SUPABASE_URL)", key: "$(SUPABASE_PUBLISHABLE_KEY)") == nil)
        #expect(CloudConfig.from(url: "http://abc.supabase.co", key: "x") == nil)
        #expect(CloudConfig.from(url: nil, key: "x") == nil)
        #expect(!AccountModel(config: nil).isAvailable)
    }

    @Test func syncedLibraryIsSavedWithoutNewDeletions() async {
        let store = MemoryLibraryStore()
        let model = AppModel(store: store, library: Library(), clock: { Date(timeIntervalSince1970: 1_794_916_800) })
        model.saveDelay = .zero
        let card = CardPrinting(json: ["id": .string("a"), "name": .string("A")])
        model.add(card, to: .collection)
        var synced = model.library
        synced.collection = []
        synced.deleted = ["c:a:nonfoil": "2026-11-17T13:00:00.000Z"]
        model.applySynced(synced)
        #expect(model.library == synced)
        await model.saveNow()
        #expect(await store.library == synced)
    }

    @Test func authErrorsInCzech() {
        #expect(AccountModel.message(for: URLError(.notConnectedToInternet)) == "Nejde se připojit. Zkontroluj internet.")
    }
}
