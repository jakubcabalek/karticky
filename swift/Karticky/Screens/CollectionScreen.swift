import KartickyCore
import KartickyUI
import SwiftUI

/// Sbírka (docs/redesign/Main.dc.html): titulek s lore, karta „Hodnota pokladu“, seznamy
/// jako kapsle (Vše, Chci se slevami) a mřížka karet. Seznam „Chci“ je dřívější Wishlist.
/// Hledání má vlastní záložku Hledat; detail karty přijde s A4.
struct CollectionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var path: [CollectionRoute]
    @State private var newBinderFor: CardEntry?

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
                        Button {} label: { Crest() }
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
                        TreasureCard(collection: model.library.collection)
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
            .navigationDestination(for: CollectionRoute.self) { route in
                switch route {
                case .wishlist: WishlistScreen()
                case .binders: BindersScreen()
                case .binder(let name): BinderDetailScreen(binder: name)
                case .sets: SetsScreen()
                case .set(let code): SetDetailScreen(code: code)
                case .trade: TradeScreen()
                case .importExport: ImportExportScreen()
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
                toolLink(.importExport, "Import a export", "square.and.arrow.up.on.square")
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
                    CardTile(card: CardSummary(entry: entry))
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
    case wishlist
    case binders
    /// `nil` = karty bez šanonu.
    case binder(String?)
    case sets
    /// Kód edice.
    case set(String)
    case trade
    case importExport
}

/// Nadpis sekce (Seznamy, Naposledy přidané).
struct SectionTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.cinzel(18, relativeTo: .title3))
            .foregroundStyle(Color.kartickyHeading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Karta „Hodnota pokladu“: počet karet a hodnota v EUR podle `listValue`.
/// Týdenní změna a graf přijdou, až budou data o historii cen.
struct TreasureCard: View {
    let collection: [CardEntry]

    var body: some View {
        let value = listValue(collection, .eur)
        GildedPanel(double: true, padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Ornament(verbatim: "Hodnota pokladu · \(cardCount(totalCards(collection)))")
                Text(verbatim: formatPrice(value.total, .eur))
                    .font(.cinzel(32, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyHeading)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if value.unpriced > 0 {
                    Text("\(value.unpriced) bez ceny")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Karta v mřížce: obrázek (fólie se leskne, cizí jazyk má štítek), název, počet a foil, cena.
struct CardTile: View {
    let card: CardSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CardImage(card)
                .foilShine(card.foil)
                .shadow(color: .black.opacity(0.45), radius: 8, y: 5)
                .overlay(alignment: .bottom) {
                    if card.language != "en" {
                        LanguageBadge(card.language).offset(y: 6)
                    }
                }
            Text(card.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.top, card.language != "en" ? 4 : 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    meta
                    Spacer(minLength: 0)
                    price
                }
                VStack(alignment: .leading, spacing: 2) {
                    meta
                    price
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var meta: some View {
        Text(verbatim: "\(card.quantity)×\(card.foil ? " · foil" : "")")
            .font(.caption2)
            .foregroundStyle(Color.kartickyMuted)
            .lineLimit(1)
    }

    private var price: some View {
        PriceText(card.price, currency: card.currency, showsChange: false)
            .font(.caption2)
    }
}

/// „1 karta“, „3 karty“, „5 karet“.
func cardCount(_ count: Int) -> String {
    switch count {
    case 1: "1 karta"
    case 2...4: "\(count) karty"
    default: "\(count) karet"
    }
}

/// „1 zlevnila“, „3 zlevnily“, „5 zlevnilo“.
func droppedLabel(_ count: Int) -> String {
    switch count {
    case 1: "1 zlevnila"
    case 2...4: "\(count) zlevnily"
    default: "\(count) zlevnilo"
    }
}

#if DEBUG
#Preview("Sbírka") { CollectionScreen().environment(AppModel.preview()) }
#Preview("Prázdná") { CollectionScreen().environment(AppModel.preview(.init())) }
#endif
