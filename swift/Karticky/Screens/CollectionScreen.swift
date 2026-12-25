import KartickyCore
import KartickyUI
import SwiftUI

/// Sbírka (docs/redesign/Main.dc.html): titulek s „+“, karta „Hodnota pokladu“, řádek zkratek
/// (Chci se slevami, Šanony, Edice, Výměna; všechny vidět najednou; import a export jsou v Nastavení) a hned pod ním
/// karty. Seznam „Chci“ je dřívější Wishlist.
/// Nad kartami hledání ve sbírce s Řazením a Filtry (CollectionBrowseBar.swift); „+“
/// hledá online v celém Scryfallu (CollectionAddSheet.swift). Ťuknutí na kartu otevře její detail.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.priceDisplay) private var priceDisplay
    @Environment(\.appLinks) private var links
    @Environment(\.tabReselected) private var tabReselected
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var path: [CollectionRoute]
    @State private var newBinderFor: CardEntry?
    @State private var showsAdd = false
    @State private var query: String
    @State private var filters: CollectionFilters
    @AppStorage("collectionSort") private var sort = CollectionSort.newest
    /// Rozdělaná výměna: drží se tady, ať ji návrat zpátky nezahodí.
    @State private var trade = Trade()
    /// Místo, které se má otevřít zvenku („Otevřít“ v hlášení); po otevření se vynuluje.
    @Binding private var openPath: [CollectionRoute]?

    init(
        path: [CollectionRoute] = [], query: String = "", filters: CollectionFilters = CollectionFilters(),
        openPath: Binding<[CollectionRoute]?> = .constant(nil)
    ) {
        _openPath = openPath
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
                    ScreenHeader("Sbírka") {
                        if !model.library.collection.isEmpty { addButton }
                        ProfileButton()
                    }
                    if !model.isLoaded {
                        LibraryStatusView(failed: model.loadFailed) { await model.load() }
                    } else if model.library.collection.isEmpty {
                        // Prázdná sbírka: jen to, co ji naplní (a Chci, když v něm něco je).
                        if !model.library.wishlist.isEmpty { shortcuts }
                        empty
                    } else {
                        NavigationLink(value: CollectionRoute.value) {
                            TreasureCard(collection: model.library.collection)
                        }
                        .buttonStyle(.plain)
                        shortcuts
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
            .scrollPosition($scroll)
            .onChange(of: tabReselected) {
                if path.isEmpty { withAnimation { scroll.scrollTo(edge: .top) } }
                path = []
            }
            .scrollDismissesKeyboard(.interactively)
            .kartickyScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsAdd) { CollectionAddSheet() }
            .navigationDestination(for: CollectionRoute.self) { route in
                switch route {
                case .wishlist: WishlistScreen()
                case .binders: BindersScreen()
                case .binder(let name): BinderDetailScreen(binder: name)
                case .sets: SetsScreen()
                case .set(let code): SetDetailScreen(code: code)
                case .trade: TradeScreen(trade: $trade)
                case .importExport: ImportExportScreen()
                case .value: CollectionValueScreen()
                case .card(let card): CardDetailScreen(card: card)
                case .entry(let key): CollectionCardScreen(key: key)
                }
            }
            .newBinderAlert($newBinderFor)
            // `task(id:)` běží i při prvním zobrazení záložky (onChange by první hodnotu minul).
            .task(id: openPath) {
                guard let target = openPath else { return }
                path = target
                openPath = nil
            }
        }
    }

    private var addButton: some View {
        Button { showsAdd = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .bold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(GoldButtonStyle(cornerRadius: 22, horizontalPadding: 0))
        .accessibilityLabel("Přidat kartu")
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Zatím žádné karty", systemImage: "square.grid.3x3")
        } description: {
            Text("Nejrychlejší je kartu naskenovat. Nebo ji vyhledej podle jména, či přenes sbírku z jiné aplikace.")
        } actions: {
            Button("Skenovat karty", systemImage: "viewfinder") { links.scan() }.buttonStyle(.gold)
            Button("Vyhledat kartu", systemImage: "magnifyingglass") { showsAdd = true }
                .frame(minHeight: 44)
            NavigationLink(value: CollectionRoute.importExport) {
                Label("Importovat sbírku", systemImage: "square.and.arrow.down")
            }
            .frame(minHeight: 44)
        }
        .foregroundStyle(Color.kartickyLore)
        .padding(.top, 24)
    }

    // MARK: - Zkratky (Chci, šanony, edice, výměna)

    /// „Chci“ je první a nese odznak se slevami.
    private var shortcuts: some View {
        let wishlist = model.library.wishlist
        let dropped = priceAlerts(wishlist).count
        return ShortcutBar {
            NavigationLink(value: CollectionRoute.wishlist) {
                ShortcutLabel(
                    title: "Chci", systemImage: "star", count: totalCards(wishlist), badge: dropped > 0 ? "↓ \(dropped)" : nil
                )
            }
            .accessibilityLabel(Text(verbatim: "Chci, \(cardsWord(totalCards(wishlist)))"
                + (dropped > 0 ? ", \(droppedLabel(dropped))" : "")))
            shortcut(.binders, "Šanony", "books.vertical")
            shortcut(.sets, "Edice", "square.stack.3d.up")
            shortcut(.trade, "Výměna", "arrow.left.arrow.right")
        }
        .buttonStyle(.plain)
    }

    private func shortcut(_ route: CollectionRoute, _ title: LocalizedStringKey, _ image: String) -> some View {
        NavigationLink(value: route) { ShortcutLabel(title: title, systemImage: image) }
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
        Menu("Do balíčku", systemImage: "rectangle.portrait.on.rectangle.portrait") {
            AddToDeckItems(card: entry.card, finish: entry.finish)
        }
        EntryOrganizeMenu(entry: entry) { newBinderFor = $0 }
        Button("Přidat kus", systemImage: "plus") {
            model.setQuantity(entry.key, in: .collection, to: entry.quantity + 1)
        }
        Button("Odebrat kus", systemImage: "minus") {
            model.setQuantity(entry.key, in: .collection, to: entry.quantity - 1)
        }
        .disabled(entry.quantity <= 1)
        Button("Smazat ze sbírky", systemImage: "trash", role: .destructive) {
            model.removeWithUndo(entry, from: .collection, links: links)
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
