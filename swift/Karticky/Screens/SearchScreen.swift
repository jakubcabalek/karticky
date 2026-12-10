import KartickyCore
import KartickyUI
import SwiftUI

/// Hledat (docs/redesign/Hledat.dc.html): titulek s lore, pole hledání hned pod ním, filtry jako kapsle,
/// výsledky „Ve sbírce“, „Chci“ a „Všechny karty“ (Scryfall, jména ve všech jazycích).
/// Než se začne psát, jsou pod polem odkazy na Pravidla a „Jak se potkají dvě karty“.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var query: String
    @State private var filter: CollectionFilter
    @FocusState private var focused: Bool
    @State private var online: [CardPrinting] = []
    @State private var onlineState = OnlineState.idle

    enum OnlineState: Equatable {
        case idle, searching, done, failed
    }

    init(query: String = "", filter: CollectionFilter = .all) {
        _query = State(initialValue: query)
        _filter = State(initialValue: filter)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Hledat", lore: "Celý multivesmír karet")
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
            .task(id: query) { await searchOnline() }
        }
    }

    // MARK: - Odkazy

    private var links: some View {
        VStack(spacing: 8) {
            linkRow("Pravidla a encyklopedie", detail: "Schopnosti, pojmy a pravidla česky", systemImage: "book.closed") {
                RulesScreen()
            }
            linkRow("Jak se potkají dvě karty", detail: "Tvoje karta proti soupeřově", systemImage: "arrow.left.arrow.right") {
                CardInteractionScreen()
            }
        }
    }

    private func linkRow(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String,
        @ViewBuilder destination: @escaping () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                    Text(detail).font(.caption).foregroundStyle(Color.kartickyLore)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Color.kartickyMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.kartickyChip))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.kartickyGoldLine))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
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
        .searchFieldDone(focused: $focused)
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
            links
            ContentUnavailableView(
                "Hledej podle jména", systemImage: "sparkle.magnifyingglass",
                description: Text("Ve tvé sbírce, v seznamu Chci i ve všech kartách na Scryfallu, česky, anglicky i v dalších jazycích.")
            )
            .foregroundStyle(Color.kartickyLore)
            .padding(.top, 12)
        } else {
            let owned = matches(model.library.collection)
            let wanted = matches(model.library.wishlist)
            let others = onlineResults(excluding: owned + wanted)
            if owned.isEmpty && wanted.isEmpty && others.isEmpty && onlineState != .searching {
                ContentUnavailableView(
                    "Nic jsme nenašli", systemImage: "magnifyingglass",
                    description: Text(onlineState == .failed
                        ? "Ve sbírce ani v Chci taková karta není a Scryfall teď neodpovídá. Zkus to za chvíli."
                        : "Taková karta není ve sbírce, v Chci ani na Scryfallu. Zkus jiné jméno nebo filtr.")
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
                onlineSection(others)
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
}

extension SearchScreen {
    // MARK: - Všechny karty (Scryfall)

    @ViewBuilder private func onlineSection(_ cards: [CardPrinting]) -> some View {
        if onlineState == .searching && cards.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                Text("Hledám ve všech kartách…").font(.subheadline).foregroundStyle(Color.kartickyLore)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else if !cards.isEmpty {
            let currency = priceDisplay?.currency ?? .eur
            VStack(alignment: .leading, spacing: 0) {
                Ornament(verbatim: "Všechny karty · \(cards.count)").padding(.vertical, 6)
                ForEach(cards, id: \.id) { card in
                    let entry = CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)
                    NavigationLink(value: card) {
                        SearchRow(card: CardSummary(entry: entry, currency: currency), badge: nil)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if card.id != cards.last?.id {
                        Divider().overlay(Color.kartickyGoldLine.opacity(0.4))
                    }
                }
            }
        }
    }

    /// Karty ze Scryfallu, které už nejsou ve výsledcích ze sbírky a z Chci (podle jména), s filtrem barvy.
    private func onlineResults(excluding local: [CardEntry]) -> [CardPrinting] {
        let names = Set(local.map(\.card.name))
        return online.filter { card in
            guard !names.contains(card.name) else { return false }
            switch filter {
            case .all, .foil: return true
            case .color(let color): return card.colors.contains(color.rawValue)
            }
        }
    }

    private func searchOnline() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            online = []
            onlineState = .idle
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        onlineState = .searching
        do {
            // Nejdřív anglická jména (s cenou), cizojazyčné tisky jen když anglicky nic není
            // (jinak by nahoře byly italské a španělské tisky bez ceny místo hledané karty).
            var found = try await ScryfallClient.shared.search(text, unique: .cards)
            if found.isEmpty {
                guard !Task.isCancelled else { return }
                found = try await ScryfallClient.shared.search(text, unique: .cards, multilingual: true)
            }
            guard !Task.isCancelled else { return }
            online = Array(found.prefix(40))
            onlineState = .done
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            online = []
            onlineState = .failed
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
    let badge: Text?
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
                if let badge {
                    badge
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.kartickyPositive)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(hex: 0x6FCF8E, opacity: 0.14)))
                }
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
