import Foundation
@testable import Karticky
import KartickyCore
import Testing

@MainActor
struct PlayerSetupTests {
    private func stats(name: String, friends: [Friend] = []) -> StatsModel {
        let data = StatsData(profile: PlayerProfile(id: "me", name: name), matches: [], friends: friends)
        return StatsModel(store: MemoryStatsStore(data), data: data)
    }

    /// V nabídce hráčů stálo „Já (Já)“ a pod tím „Já“ (spárovaný telefon bez vyplněného jména).
    @Test func onlyOwnerIsCalledMe() {
        let model = stats(name: "", friends: [Friend(profile: PlayerProfile(id: "other", name: "Já"))])
        let titles = model.seatPeople.map(\.title)
        #expect(titles.filter { $0 == "Já" }.count == 1)
        #expect(Set(titles).count == 3)
        #expect(model.seatPerson("me").title == "Já")
        #expect(model.seatPerson("other").name != "Já")
    }

    @Test func removedFriendCountsAsSomeoneElse() {
        #expect(stats(name: "Kuba").seatPerson("gone").profileId == nil)
    }

    @Test func otherPhonesNeverGetMe() {
        #expect(stats(name: "").packet(for: "id:other", decks: []).profile.name != "Já")
        #expect(stats(name: "Kuba").packet(for: "id:other", decks: []).profile.name == "Kuba")
    }

    @Test func newGameKeepsPlayersSetup() throws {
        let model = GameModel.preview()
        model.change {
            $0.assign("p1", profileId: "kuba", deck: MatchDeck(name: "Elfové"))
            $0.setCommander("p1", name: "Marwyn", image: "https://example.com/normal/a.jpg", color: .green)
        }
        model.newGame(players: 3, startingLife: 40, commander: true, format: .commander)
        let player = try #require(model.game.player("p1"))
        #expect(player.profileId == "kuba")
        #expect(player.deck?.name == "Elfové")
        #expect(player.commanderName == "Marwyn")
        #expect(player.commanderImage != nil)
        #expect(player.life == 40)
    }
}
