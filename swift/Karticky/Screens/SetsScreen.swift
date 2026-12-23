import KartickyCore
import KartickyUI
import SwiftUI

/// Doplňování edic (jako EchoMTG a Dragon Shield): edice, ze kterých něco mám, s ukazatelem,
/// kolik různých karet z nich mám. Ťuknutí ukáže, co chybí, a chybějící jdou poslat do Chci.
struct SetsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sets: [CardSet] = []
    @State private var failed = false

    var body: some View {
        let progress = setProgress(model.library.collection, sets: sets)
            .filter { sets.isEmpty || collectibleSetTypes.contains($0.cardSet.setType) || $0.cardSet.cardCount == 0 }
        List {
            ScreenHeader("Edice", lore: "Kolik máš z každé edice", compact: true)
                .kartickyHeaderRow()
            if failed {
                Label("Seznam edic se nepodařilo načíst, počty karet v edicích chybí.", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(Color.kartickyWarning)
                    .kartickyRow()
                Button("Zkusit znovu") { Task { await load() } }
                    .kartickyRow()
            }
            ForEach(progress) { item in
                NavigationLink(value: CollectionRoute.set(item.cardSet.code)) {
                    SetProgressRow(progress: item)
                }
                .kartickyRow()
            }
            Text("Data o kartách: Scryfall").font(.footnote).foregroundStyle(Color.kartickyMuted)
                .listRowBackground(Color.clear)
        }
        .kartickyList()
        .overlay {
            if progress.isEmpty {
                ContentUnavailableView("Zatím žádné edice", systemImage: "square.stack.3d.up",
                                       description: Text("Až budeš mít karty ve sbírce, uvidíš tady, kolik ti z každé edice chybí."))
                    .foregroundStyle(Color.kartickyLore)
            }
        }
        .kartickyNavigationTitle("Edice")
        .task { await load() }
    }

    private func load() async {
        guard sets.isEmpty else { return }
        failed = false
        do {
            sets = try await SetCatalog.shared.sets()
        } catch {
            failed = !Task.isCancelled
        }
    }
}

struct SetProgressRow: View {
    let progress: SetProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(progress.cardSet.name).font(.body.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 8)
                Text(verbatim: progress.cardSet.code.uppercased()).font(.caption).foregroundStyle(Color.kartickyMuted)
            }
            if progress.cardSet.cardCount > 0 {
                ProgressView(value: progress.fraction).tint(progress.isComplete ? Color.kartickyPositive : Color.kartickyAccent)
                Text(verbatim: "\(progress.owned) z \(progress.cardSet.cardCount) · \(Int((progress.fraction * 100).rounded())) %")
                    .font(.caption).monospacedDigit().foregroundStyle(Color.kartickyMuted)
            } else {
                Text(verbatim: "\(progress.owned) různých karet").font(.caption).foregroundStyle(Color.kartickyMuted)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Co z edice chybí. Karty se načtou ze Scryfallu; „Do Chci“ přidá chybějící do seznamu Chci.
struct SetDetailScreen: View {
    let code: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var cards: [CardPrinting]?
    @State private var failed = false

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(verbatim: cards?.first?.setName ?? code.uppercased(), compact: true)
                if let cards {
                    let missing = missingFromSet(cards, model.library.collection)
                    let wished = Set(model.library.wishlist.map(\.card.id))
                    let toWish = missing.filter { !wished.contains($0.id) }
                    GildedPanel(padding: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Ornament(verbatim: "Chybí \(cardCount(missing.count))")
                            Text(verbatim: formatPrice(
                                listValue(
                                    missing.map { CardEntry(key: $0.id, card: $0, quantity: 1, finish: .nonfoil, addedAt: nil) }, .eur
                                ).total,
                                .eur
                            ))
                            .font(.cinzel(26, relativeTo: .title))
                            .monospacedDigit()
                            .foregroundStyle(Color.kartickyHeading)
                            Text("Kolik by stálo doplnit edici (nejlevnější verze bez foilu).")
                                .font(.footnote).foregroundStyle(Color.kartickyMuted)
                            if !toWish.isEmpty {
                                Button("Přidat \(toWish.count) do Chci") {
                                    for card in toWish { model.add(card, to: .wishlist) }
                                }
                                .buttonStyle(GoldButtonStyle())
                            }
                        }
                    }
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(missing, id: \.id) { card in
                            NavigationLink(value: CollectionRoute.card(card)) {
                                CardTile(card: CardSummary(entry: CardEntry(
                                    key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil
                                )))
                                .opacity(0.85)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Přidat do sbírky", systemImage: "plus") { model.add(card, to: .collection) }
                                Button("Přidat do Chci", systemImage: "star") { model.add(card, to: .wishlist) }
                            }
                        }
                    }
                } else if failed {
                    ContentUnavailableView {
                        Label("Karty edice se nepodařilo načíst", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Zkontroluj připojení k internetu.")
                    } actions: {
                        Button("Zkusit znovu") { Task { await load() } }.buttonStyle(.gold)
                    }
                    .foregroundStyle(Color.kartickyLore)
                } else {
                    ProgressView("Načítám karty edice…").frame(maxWidth: .infinity).padding(.top, 40)
                }
                Text("Data o kartách: Scryfall").font(.footnote).foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle(verbatim: code.uppercased())
        .task { await load() }
    }

    private func load() async {
        guard cards == nil else { return }
        failed = false
        do {
            cards = try await ScryfallClient.shared.cards(inSet: code)
        } catch {
            failed = !Task.isCancelled
        }
    }
}

/// Seznam edic ze Scryfallu jednou za spuštění (mění se jen s novou edicí).
actor SetCatalog {
    static let shared = SetCatalog()
    private var cached: [CardSet]?

    func sets() async throws -> [CardSet] {
        if let cached { return cached }
        let loaded = try await ScryfallClient.shared.sets()
        cached = loaded
        return loaded
    }
}

#if DEBUG
#Preview("Edice") { NavigationStack { SetsScreen() }.environment(AppModel.preview()) }
#endif
