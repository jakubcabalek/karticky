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

/// Karta „Hodnota pokladu“ (docs/redesign/Main.dc.html): počet karet, hodnota ve zvolené měně
/// (s přepočtem v Kč podle kurzu ČNB), změna za týden (jen pohyb cen, ne nově přidané karty)
/// a graf za 30 dní. Bez trackeru (náhledy komponent) jen hodnota.
struct TreasureCard: View {
    let collection: [CardEntry]
    /// Změna za týden a graf jsou za celou sbírku; v šanonu se neukazují.
    var showsHistory = true
    @Environment(PriceTracker.self) private var tracker: PriceTracker?
    @Environment(\.priceDisplay) private var priceDisplay

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    var body: some View {
        let value = listValue(collection, display.currency)
        let change = showsHistory ? tracker?.weeklyChange(collection, currency: display.currency) : nil
        let points = showsHistory ? tracker?.points(days: 30, currency: display.currency) ?? [] : []
        GildedPanel(double: true, padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Ornament(verbatim: "Hodnota pokladu · \(cardCount(totalCards(collection)))")
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        total(value.total)
                        if let change { ChangeLabel(change: change) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        total(value.total)
                        if let change { ChangeLabel(change: change) }
                    }
                }
                if points.count >= 2 {
                    ValueSparkline(points: points)
                        .frame(height: 46)
                        .accessibilityLabel(Text(trendLabel(points)))
                }
                if value.unpriced > 0 {
                    Text("\(value.unpriced) bez ceny")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(tracker == nil ? Text(verbatim: "") : Text("Otevře vývoj hodnoty a pohyby cen"))
    }

    private func total(_ amount: Double) -> some View {
        Text(verbatim: display.format(amount))
            .font(.cinzel(32, relativeTo: .largeTitle))
            .monospacedDigit()
            .foregroundStyle(Color.kartickyHeading)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }
}

/// „+1 240 Kč za týden“ (zeleně, když hodnota roste).
struct ChangeLabel: View {
    let change: ValueChange
    @Environment(\.priceDisplay) private var display

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: amount)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(period)
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
        }
        .lineLimit(1)
    }

    private var color: Color {
        if change.change >= 0.005 { return .kartickyPositive }
        if change.change <= -0.005 { return .kartickyWarning }
        return .kartickyMuted
    }

    private var amount: String {
        (display ?? PriceDisplay()).formatChange(change.change)
    }

    private var period: LocalizedStringKey {
        switch change.days {
        case 7: "za týden"
        case 1: "za den"
        case 2...4: "za \(change.days) dny"
        default: "za \(change.days) dní"
        }
    }
}

/// „Vývoj hodnoty za 30 dní, roste“ pro VoiceOver.
func trendLabel(_ points: [ValuePoint]) -> String {
    guard let first = points.first?.total, let last = points.last?.total else { return "" }
    let direction = last > first * 1.01 ? "roste" : last < first * 0.99 ? "klesá" : "drží se"
    return String(localized: "Vývoj hodnoty za 30 dní, \(direction)")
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
