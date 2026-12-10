import KartickyCore
import KartickyUI
import SwiftUI

/// Sbírka (docs/redesign/Main.dc.html): titulek s lore, karta „Hodnota pokladu“, seznamy
/// jako kapsle (Vše, Chci se slevami) a mřížka karet. Seznam „Chci“ je dřívější Wishlist.
/// Nad kartami hledání ve sbírce s Řazením a Filtry (CollectionBrowseBar.swift); „Přidat kartu“
/// hledá online v celém Scryfallu (CollectionAddSheet.swift). Ťuknutí na kartu otevře její detail.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var path: [CollectionRoute]
    @State private var newBinderFor: CardEntry?
    @State private var showsSettings = false
    @State private var showsAdd = false
    @State private var query: String
    @State private var filters: CollectionFilters
    @AppStorage("collectionSort") private var sort = CollectionSort.newest

    init(path: [CollectionRoute] = [], query: String = "", filters: CollectionFilters = CollectionFilters()) {
        _path = State(initialValue: path)
        _query = State(initialValue: query)
        _filters = State(initialValue: filters)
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
                        ContentUnavailableView {
                            Label("Zatím žádné karty", systemImage: "square.grid.3x3")
                        } description: {
                            Text("Naskenuj nebo vyhledej první kartu.")
                        } actions: {
                            Button("Přidat kartu", systemImage: "plus") { showsAdd = true }.buttonStyle(.gold)
                        }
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
            .scrollDismissesKeyboard(.interactively)
            .kartickyScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsSettings) { SettingsScreen() }
            .sheet(isPresented: $showsAdd) { CollectionAddSheet() }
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
                case .entry(let key): CollectionCardScreen(key: key)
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
            // Dva stejně široké sloupce (při velkém písmu jeden), dlaždice jako řádky přehledu v Balíčcích.
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2)
            LazyVGrid(columns: columns, spacing: 10) {
                toolLink(.binders, "Šanony", "books.vertical")
                toolLink(.sets, "Edice", "square.stack.3d.up")
                toolLink(.trade, "Výměna", "arrow.left.arrow.right")
                toolLink(.importExport, "Import/export", "square.and.arrow.up.on.square")
            }
        }
    }

    private func toolLink(_ route: CollectionRoute, _ title: LocalizedStringKey, _ image: String) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 10) {
                Image(systemName: image)
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.kartickyMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Karty

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    /// Jednotka cenového rozpětí: ceny se porovnávají v měně, ve které se ukazují (i v Kč).
    private var priceUnit: String {
        display.czkRates != nil ? "Kč" : display.currency == .eur ? "€" : "$"
    }

    private var cards: some View {
        let collection = model.library.collection
        let prices = display
        let shown = browseCollection(collection, query: query, filters: filters, sort: sort) { entry in
            entryPrice(entry, prices.currency).map(prices.amount)
        }
        let narrowed = !filters.isEmpty || !query.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Karty")
                Spacer()
                Button("Přidat kartu", systemImage: "plus") { showsAdd = true }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 14))
            }
            CollectionBrowseBar(query: $query, filters: $filters, sort: $sort, collection: collection, priceUnit: priceUnit)
            if narrowed {
                Text(verbatim: "\(shown.count) z \(collection.count)")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .accessibilityLabel(Text("Zobrazeno \(shown.count) z \(collection.count)"))
            }
            if shown.isEmpty {
                ContentUnavailableView {
                    Label("Nic neodpovídá", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Ve sbírce žádná karta neodpovídá hledání a filtrům.")
                } actions: {
                    Button("Zrušit hledání a filtry") {
                        query = ""
                        filters = CollectionFilters()
                    }
                }
                .foregroundStyle(Color.kartickyLore)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(shown) { entry in
                        NavigationLink(value: CollectionRoute.entry(entry.key)) {
                            CardTile(card: CardSummary(entry: entry, currency: display.currency))
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: entry) }
                    }
                }
            }
        }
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
    /// Uložený řádek Sbírky (klíč): detail karty, ve kterém jde změnit tisk a foil.
    case entry(String)
}

#if DEBUG
#Preview("Sbírka") { CollectionScreen().environment(AppModel.preview()) }
#Preview("Filtry") {
    CollectionScreen(filters: CollectionFilters(types: [.creature, .artifact])).environment(AppModel.preview())
}
#Preview("Prázdná") { CollectionScreen().environment(AppModel.preview(.init())) }
#endif
