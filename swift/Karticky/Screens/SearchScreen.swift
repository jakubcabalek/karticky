import KartickyCore
import KartickyUI
import SwiftUI

/// Hledat (docs/redesign/Hledat.dc.html): titulek s lore, pole hledání, filtry jako kapsle,
/// výsledky „Ve sbírce“ a „Chci“. Zatím hledá jen v knihovně; celý Scryfall přijde s A3.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var query: String
    @State private var filter: CollectionFilter
    @FocusState private var focused: Bool

    init(query: String = "", filter: CollectionFilter = .all) {
        _query = State(initialValue: query)
        _filter = State(initialValue: filter)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Hledat", lore: "Celý multivesmír karet")
                    NavigationLink {
                        RulesScreen()
                    } label: {
                        Label("Pravidla a encyklopedie", systemImage: "book.closed")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    NavigationLink {
                        CardInteractionScreen()
                    } label: {
                        Label("Jak se potkají dvě karty", systemImage: "arrow.left.arrow.right")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    field
                    filters
                    results
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .kartickyScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: CardPrinting.self) { card in
                CardDetailScreen(card: card)
            }
        }
    }

    // MARK: - Pole a filtry

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.kartickyMuted)
                .accessibilityHidden(true)
            TextField("Název karty", text: $query)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button("Smazat hledání", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(light: 0xFBF4E3, dark: 0x221D19)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Hotovo") { focused = false }
            }
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CollectionFilter.allCases, id: \.self) { item in
                    Button {
                        filter = filter == item ? .all : item
                    } label: {
                        KartickyChip(Text(item.title), selected: filter == item, leading: {
                            if case .color(let color) = item {
                                ManaDots(colors: [color], size: 12)
                            }
                        })
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == item ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }

    // MARK: - Výsledky

    @ViewBuilder private var results: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty && filter == .all {
            ContentUnavailableView(
                "Hledej podle jména", systemImage: "sparkle.magnifyingglass",
                description: Text("Zatím hledáme ve tvé sbírce a v seznamu Chci. Všechny karty ze Scryfallu přibudou brzy.")
            )
            .foregroundStyle(Color.kartickyLore)
            .padding(.top, 24)
        } else {
            let owned = matches(model.library.collection)
            let wanted = matches(model.library.wishlist)
            if owned.isEmpty && wanted.isEmpty {
                ContentUnavailableView(
                    "Nic jsme nenašli", systemImage: "magnifyingglass",
                    description: Text("Ve sbírce ani v seznamu Chci taková karta není. Zkus jiné jméno nebo filtr.")
                )
                .foregroundStyle(Color.kartickyLore)
                .padding(.top, 24)
            } else {
                if !owned.isEmpty {
                    section(Ornament(verbatim: "Ve sbírce · \(owned.count)"), owned) { entry in
                        Text(verbatim: "máš \(entry.quantity)×")
                    }
                }
                if !wanted.isEmpty {
                    section(Ornament(verbatim: "Chci · \(wanted.count)"), wanted) { _ in
                        Text("v Chci")
                    }
                }
            }
            Text("Data o kartách: Scryfall")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
    }

    private func section(_ title: Ornament, _ entries: [CardEntry], badge: @escaping (CardEntry) -> Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title.padding(.vertical, 6)
            ForEach(entries) { entry in
                NavigationLink(value: entry.card) {
                    SearchRow(card: CardSummary(entry: entry, currency: priceDisplay?.currency ?? .eur), badge: badge(entry))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if entry.id != entries.last?.id {
                    Divider().overlay(Color.kartickyGoldLine.opacity(0.4))
                }
            }
        }
    }

    private func matches(_ list: [CardEntry]) -> [CardEntry] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return list.filter { entry in
            let card = entry.card
            let matchesQuery = text.isEmpty || card.name.localizedStandardContains(text)
                || (card.printedName?.localizedStandardContains(text) ?? false)
                || card.typeLine.localizedStandardContains(text)
            return matchesQuery && filter.matches(entry)
        }
    }
}

/// Filtr výsledků: vše, foil nebo barva many.
enum CollectionFilter: Hashable, CaseIterable {
    case all, foil, color(ManaColor)

    static let allCases: [CollectionFilter] = [.foil] + [ManaColor.white, .blue, .black, .red, .green].map { .color($0) }

    var title: LocalizedStringKey {
        switch self {
        case .all: "Vše"
        case .foil: "Foil"
        case .color(let color): LocalizedStringKey(color.czechName.capitalized)
        }
    }

    func matches(_ entry: CardEntry) -> Bool {
        switch self {
        case .all: true
        case .foil: entry.finish == .foil
        case .color(let color): entry.card.colors.contains(color.rawValue)
        }
    }
}

/// Řádek výsledku: malá karta, jméno, edice a typ, cena a zelený štítek („máš 2×“).
struct SearchRow: View {
    let card: CardSummary
    let badge: Text
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                CardImage(card).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    Text(verbatim: [card.setCode, card.typeLine].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Color.kartickyMuted)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                PriceText(card.price, currency: card.currency, showsChange: false)
                    .font(.subheadline)
                badge
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.kartickyPositive)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(hex: 0x6FCF8E, opacity: 0.14)))
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Hledat") { SearchScreen().environment(AppModel.preview()) }
#Preview("Výsledky") { SearchScreen(query: "a").environment(AppModel.preview()) }
#endif
