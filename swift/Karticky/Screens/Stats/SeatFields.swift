import KartickyCore
import KartickyUI
import SwiftUI

/// Kdo může sedět u panelu: já, spárovaný kamarád, nebo někdo bez Kartiček.
struct SeatPerson: Identifiable, Hashable {
    /// nil = někdo bez Kartiček
    let profileId: String?
    /// Jméno na panel (nil = napíše se ručně).
    let name: String?
    let title: String
    let detail: String
    let systemImage: String
    var id: String { profileId ?? "" }
}

extension StatsModel {
    /// Nabídka hráčů. Každý řádek říká i to, kdo to je, ať se dvě stejná jména nepletou.
    var seatPeople: [SeatPerson] {
        [SeatPerson(
            profileId: profile.id, name: myName, title: String(localized: "Já"),
            detail: profile.name.isEmpty ? String(localized: "Majitel tohoto telefonu") : profile.name, systemImage: "person.fill"
        )]
            + friends.map {
                SeatPerson(
                    profileId: $0.id, name: $0.displayName, title: $0.displayName,
                    detail: String(localized: "Spárovaný telefon · balíčky: \($0.decks.count)"), systemImage: "person.2"
                )
            }
            + [SeatPerson(
                profileId: nil, name: nil, title: String(localized: "Někdo jiný"),
                detail: String(localized: "Nemá spárované Kartičky"), systemImage: "person"
            )]
    }

    /// Kdo sedí u panelu; odebraný kamarád se ukáže jako někdo jiný.
    func seatPerson(_ profileId: String?) -> SeatPerson {
        let people = seatPeople
        return people.first { $0.profileId == profileId } ?? people[people.count - 1]
    }
}

/// Kdo u panelu sedí a s jakým balíčkem hraje: já (moje balíčky z knihovny), spárovaný kamarád
/// (jeho balíčky ze synchronizace), nebo někdo bez aplikace (balíček jen jménem). Používá ruční zápis hry;
/// Nastavení hry má na totéž celou stránku (`PlayerSetupScreen`).
struct SeatFields: View {
    @Binding var profileId: String?
    @Binding var name: String
    @Binding var deck: MatchDeck?
    @Environment(StatsModel.self) private var stats

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                ForEach(stats.seatPeople) { person in
                    Button { choose(person) } label: {
                        Label {
                            Text(verbatim: person.title)
                            Text(verbatim: person.detail)
                        } icon: {
                            Image(systemName: profileId == person.profileId ? "checkmark" : person.systemImage)
                        }
                    }
                }
            } label: {
                SeatRow(title: "Kdo to je", value: stats.seatPerson(profileId).title, systemImage: "person")
            }

            SeatDeckFields(profileId: profileId, deck: $deck)
        }
    }

    private func choose(_ person: SeatPerson) {
        if person.profileId != profileId { deck = nil }
        profileId = person.profileId
        if let newName = person.name { name = newName }
    }
}

/// S jakým balíčkem hráč hraje: výběr z jeho balíčků, nebo jen jméno balíčku.
struct SeatDeckFields: View {
    let profileId: String?
    @Binding var deck: MatchDeck?
    @Environment(StatsModel.self) private var stats
    @Environment(AppModel.self) private var model
    @State private var deckName = ""

    var body: some View {
        Group {
            Menu {
                if !decks.isEmpty {
                    ForEach(decks, id: \.key) { option in
                        Button {
                            deck = option
                            deckName = ""
                        } label: {
                            Label(
                                option.name,
                                systemImage: deck?.key == option.key ? "checkmark" : "rectangle.portrait.on.rectangle.portrait"
                            )
                        }
                    }
                    Divider()
                }
                Button("Bez balíčku") {
                    deck = nil
                    deckName = ""
                }
            } label: {
                SeatRow(
                    title: "Balíček", value: deck?.name ?? String(localized: "nevybráno"),
                    systemImage: "rectangle.portrait.on.rectangle.portrait"
                )
            }

            if profileId == nil || decks.isEmpty {
                TextField("Jiný balíček (jméno)", text: $deckName)
                    .submitLabel(.done)
                    .onSubmit(applyDeckName)
                    .onChange(of: deckName) { _, _ in applyDeckName() }
            }
        }
        .onAppear { deckName = deck?.id == nil ? deck?.name ?? "" : "" }
        .onChange(of: profileId) { deckName = "" }
    }

    /// Balíčky na výběr: moje z knihovny (fyzické první), nebo kamarádovy ze synchronizace.
    private var decks: [MatchDeck] {
        if profileId == stats.profile.id {
            return model.library.decks
                .sorted { ($0.kind == .physical ? 0 : 1, $0.name) < ($1.kind == .physical ? 0 : 1, $1.name) }
                .map(MatchDeck.init(deck:))
        }
        return stats.friends.first { $0.id == profileId }?.decks ?? []
    }

    private func applyDeckName() {
        let trimmed = deckName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if deck?.id == nil { deck = nil }
        } else {
            deck = MatchDeck(name: trimmed)
        }
    }
}

/// Řádek s popiskem a vybranou hodnotou, který otevírá nabídku.
private struct SeatRow: View {
    let title: LocalizedStringKey
    let value: String
    let systemImage: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Při velkém písmu hodnota pod popiskem, ať se popisek nelámal po písmenech.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        return layout {
            Label(title, systemImage: systemImage).foregroundStyle(Color.kartickyHeading)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack {
                Text(verbatim: value).foregroundStyle(Color.kartickyAccent).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.kartickyMuted)
            }
        }
        .contentShape(Rectangle())
    }
}
