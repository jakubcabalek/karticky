import KartickyCore
import KartickyUI
import SwiftUI

/// Sbírka (docs/redesign/Main.dc.html): titulek s lore, karta „Hodnota pokladu“, seznamy
/// jako kapsle (Vše, Chci se slevami) a mřížka karet. Seznam „Chci“ je dřívější Wishlist.
/// Hledání má vlastní záložku Hledat; ťuknutí na kartu otevře její detail.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var path: [CollectionRoute]
    @State private var newBinderFor: CardEntry?
    @State private var showsSettings = false

    init(path: [CollectionRoute] = []) {
        _path = State(initialValue: path)
    }

    /// Tři sloupce, při velkém písmu dva (ať jde přečíst název a cena).
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader("Sbírka", lore: "Tvoje pokladnice karet") {
                        Button { showsSettings = true } label: { Crest() }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Profil")
                    }
                    if model.library.collection.isEmpty {
                        lists
                        ContentUnavailableView(
                            "Zatím žádné karty", systemImage: "square.grid.3x3",
                            description: Text("Naskenuj nebo vyhledej první kartu.")
                        )
                        .foregroundStyle(Color.kartickyLore)
                        .padding(.top, 24)
                        tools
                    } else {
                        NavigationLink(value: CollectionRoute.value) {
                            TreasureCard(collection: model.library.collection)
                        }
                        .buttonStyle(.plain)
                        lists
                        tools
                        cards
                    }
                    Text("Data o kartách: Scryfall")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .kartickyScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsSettings) { SettingsScreen() }
            .navigationDestination(for: CollectionRoute.self) { route in
                switch route {
                case .wishlist: WishlistScreen()
                case .binders: BindersScreen()
                case .binder(let name): BinderDetailScreen(binder: name)
                case .sets: SetsScreen()
                case .set(let code): SetDetailScreen(code: code)
                case .trade: TradeScreen()
                case .importExport: ImportExportScreen()
                case .value: CollectionValueScreen()
                case .card(let card): CardDetailScreen(card: card)
                }
            }
            .newBinderAlert($newBinderFor)
        }
    }

    // MARK: - Seznamy

    private var lists: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Seznamy")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { listChips }
                VStack(alignment: .leading, spacing: 8) { listChips }
            }
        }
    }

    @ViewBuilder private var listChips: some View {
        let wishlist = model.library.wishlist
        let dropped = priceAlerts(wishlist).count
        KartickyChip(Text(verbatim: "Vše \(totalCards(model.library.collection))"), selected: true)
            .accessibilityAddTraits(.isSelected)
        NavigationLink(value: CollectionRoute.wishlist) {
            KartickyChip(Text(verbatim: "Chci \(totalCards(wishlist))"), badge: {
                if dropped > 0 { PositiveBadge(Text(verbatim: droppedLabel(dropped))) }
            })
        }
        .buttonStyle(.plain)
    }

    // MARK: - Nástroje (šanony, edice, výměna, import a export)

    private var tools: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Nástroje")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 150), spacing: 10)], spacing: 10) {
                toolLink(.binders, "Šanony", "books.vertical")
                toolLink(.sets, "Edice", "square.stack.3d.up")
                toolLink(.trade, "Výměna", "arrow.left.arrow.right")
                toolLink(.importExport, "Import/export", "square.and.arrow.up.on.square")
            }
        }
    }

    private func toolLink(_ route: CollectionRoute, _ title: LocalizedStringKey, _ image: String) -> some View {
        NavigationLink(value: route) {
            KartickyChip(Text(title), leading: { Image(systemName: image) }, badge: { EmptyView() })
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Karty

    private var cards: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Naposledy přidané")
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(recent) { entry in
                    NavigationLink(value: CollectionRoute.card(entry.card)) {
                        CardTile(card: CardSummary(entry: entry, currency: (priceDisplay ?? PriceDisplay()).currency))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { menu(for: entry) }
                }
            }
        }
    }

    /// Nejnovější nahoře; řádky bez data na konci v původním pořadí.
    private var recent: [CardEntry] {
        model.library.collection.enumerated().sorted { lhs, rhs in
            switch (lhs.element.addedAt, rhs.element.addedAt) {
            case let (left?, right?) where left != right: left > right
            case (.some, nil): true
            case (nil, .some): false
            default: lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    }

    @ViewBuilder private func menu(for entry: CardEntry) -> some View {
        EntryOrganizeMenu(entry: entry) { newBinderFor = $0 }
        Button("Přidat kus", systemImage: "plus") {
            model.setQuantity(entry.key, in: .collection, to: entry.quantity + 1)
        }
        Button("Odebrat kus", systemImage: "minus") {
            model.setQuantity(entry.key, in: .collection, to: entry.quantity - 1)
        }
        .disabled(entry.quantity <= 1)
        Button("Smazat ze sbírky", systemImage: "trash", role: .destructive) {
            model.remove(entry.key, from: .collection)
        }
    }
}

enum CollectionRoute: Hashable {
    case wishlist, value
    case binders
    /// `nil` = karty bez šanonu.
    case binder(String?)
    case sets
    /// Kód edice.
    case set(String)
    case trade
    case importExport
    case card(CardPrinting)
}

#if DEBUG
#Preview("Sbírka") { CollectionScreen().environment(AppModel.preview()) }
#Preview("Prázdná") { CollectionScreen().environment(AppModel.preview(.init())) }
#endif
