import KartickyCore
import KartickyUI
import SwiftUI

/// Hledat (docs/redesign/Hledat.dc.html): titulek s lore, pole hledání hned pod ním, filtry (Foil a barvy)
/// v jednom řádku, výsledky „Ve sbírce“, „Chci“ a „Všechny karty“ (Scryfall, jména ve všech jazycích).
/// „+“ u výsledku kartu rovnou přidá do Sbírky, Chci nebo balíčku. Karta ze Sbírky se otevře i s úpravami
/// (počet, edice, foil). Bez dotazu jsou vidět poslední hledání.
/// Pravidla a „Jak se potkají dvě karty“ jsou v záložce Hra; Hledat hledá jen karty.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appLinks) private var links
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var query: String
    @State private var filter: CollectionFilter
    @FocusState private var focused: Bool
    @State private var online: [CardPrinting] = []
    @State private var onlineState = OnlineState.idle
    @State private var path: [SearchRoute] = []
    /// Zvýší se tlačítkem Zkusit znovu.
    @State private var attempt = 0
    @State private var added = 0
    /// Poslední hledání, po jednom na řádek.
    @AppStorage("recentSearches") private var recentStorage = ""
    @Environment(\.tabReselected) private var tabReselected

    enum OnlineState: Equatable {
        case idle, searching, done, failed
    }

    private struct SearchKey: Equatable {
        let query: String
        let attempt: Int
    }

    init(query: String = "", filter: CollectionFilter = .all) {
        _query = State(initialValue: query)
        _filter = State(initialValue: filter)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader("Hledat") { ProfileButton() }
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
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case .card(let card): CardDetailScreen(card: card)
                case .entry(let key): CollectionCardScreen(key: key)
                }
            }
            .task(id: SearchKey(query: query, attempt: attempt)) { await searchOnline() }
            .onChange(of: path.count) { old, new in
                // Otevřený výsledek = hledání stálo za zapamatování.
                if old == 0, new > 0 { remember() }
            }
            .onChange(of: tabReselected) {
                if path.isEmpty { focused = true }
                path = []
            }
            .sensoryFeedback(.success, trigger: added)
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
                .onSubmit { remember() }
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
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.kartickySurfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
        .searchFieldDone(focused: $focused)
    }

    /// Foil a pět barev vedle sebe; barvy jen jako symboly, ať je vidět celá řada bez posouvání.
    private var filters: some View {
        HStack(spacing: 8) {
            ForEach(CollectionFilter.allCases, id: \.self) { item in
                Button {
                    filter = filter == item ? .all : item
                } label: {
                    if case .color(let color) = item {
                        ManaDots(colors: [color], size: 20)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.kartickyChip))
                            .overlay(Circle().strokeBorder(
                                filter == item ? Color.kartickyAccent : Color.kartickyGoldLine, lineWidth: filter == item ? 3 : 1
                            ))
                            .contentShape(Circle())
                    } else {
                        KartickyChip(Text(item.title), selected: filter == item)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.title))
                .accessibilityAddTraits(filter == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: - Poslední hledání

    private var recent: [String] {
        recentStorage.split(separator: "\n").map(String.init)
    }

    private func remember() {
        recentStorage = rememberSearch(recent, query).joined(separator: "\n")
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 0) {
            Ornament("Poslední hledání").padding(.vertical, 6)
            ForEach(recent, id: \.self) { text in
                Button { query = text } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(Color.kartickyMuted)
                            .accessibilityHidden(true)
                        Text(verbatim: text).foregroundStyle(Color.kartickyHeading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button("Vymazat historii") { recentStorage = "" }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.kartickyAccent)
                .frame(minHeight: 44)
        }
    }

    // MARK: - Výsledky

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var results: some View {
        if trimmed.isEmpty && filter == .all {
            if recent.isEmpty {
                ContentUnavailableView(
                    "Hledej podle jména", systemImage: "sparkle.magnifyingglass",
                    description: Text("Ve tvé sbírce, v Chci i ve všech kartách na Scryfallu, česky, anglicky i v dalších jazycích.")
                )
                .foregroundStyle(Color.kartickyLore)
                .padding(.top, 12)
            } else {
                recentSearches
            }
        } else {
            let owned = matches(model.library.collection)
            let wanted = matches(model.library.wishlist)
            let others = onlineResults(excluding: owned + wanted)
            if !owned.isEmpty {
                section(Ornament(verbatim: "Ve sbírce · \(owned.count)"), owned, route: { .entry($0.key) }, badge: { entry in
                    Text(verbatim: "máš \(entry.quantity)×")
                })
            }
            if !wanted.isEmpty {
                section(Ornament(verbatim: "Chci · \(wanted.count)"), wanted, route: { .card($0.card) }, badge: { _ in
                    Text("v Chci")
                })
            }
            onlineSection(others)
            if owned.isEmpty && wanted.isEmpty && others.isEmpty { nothingFound }
            Text("Data o kartách: Scryfall")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
    }

    /// Nic v telefonu ani online. Říká jen to, co se opravdu prohledalo.
    @ViewBuilder private var nothingFound: some View {
        switch onlineState {
        case .searching, .failed:
            EmptyView()
        case .idle:
            ContentUnavailableView(
                "Ve sbírce ani v Chci nic není", systemImage: "magnifyingglass",
                description: Text("Napiš aspoň dvě písmena jména a prohledáme všechny karty.")
            )
            .foregroundStyle(Color.kartickyLore)
        case .done:
            ContentUnavailableView {
                Label("Nic jsme nenašli", systemImage: "magnifyingglass")
            } description: {
                Text(filter == .all
                    ? "Taková karta není ve sbírce, v Chci ani na Scryfallu. Zkus jiné jméno."
                    : "Se zapnutým filtrem nic neodpovídá.")
            } actions: {
                if filter != .all {
                    Button("Zrušit filtr") { filter = .all }.buttonStyle(.gold)
                }
            }
            .foregroundStyle(Color.kartickyLore)
        }
    }

    /// Výsledek: řádek otevře kartu, „+“ ji rovnou přidá.
    private func resultRow(_ entry: CardEntry, route: SearchRoute, badge: Text?) -> some View {
        HStack(spacing: 4) {
            NavigationLink(value: route) {
                SearchRow(card: CardSummary(entry: entry, currency: priceDisplay?.currency ?? .eur), badge: badge)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                addItems(entry)
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Přidat \(entry.card.printedName ?? entry.card.name)"))
        }
    }

    @ViewBuilder private func addItems(_ entry: CardEntry) -> some View {
        let wished = model.library.wishlist.contains { $0.card.id == entry.card.id }
        Button("Do sbírky", systemImage: "square.grid.2x2") {
            model.add(entry.card, to: .collection, finish: entry.finish)
            added += 1
            links.added(entry.card, to: .collection, finish: entry.finish)
        }
        Button(wished ? "Už je v Chci" : "Do Chci", systemImage: wished ? "star.fill" : "star") {
            model.add(entry.card, to: .wishlist)
            added += 1
            links.added(entry.card, to: .wishlist)
        }
        .disabled(wished)
        Menu("Do balíčku", systemImage: "rectangle.portrait.on.rectangle.portrait") {
            AddToDeckItems(card: entry.card, finish: entry.finish) { added += 1 }
        }
    }

    private func section(
        _ title: Ornament, _ entries: [CardEntry], route: @escaping (CardEntry) -> SearchRoute,
        badge: @escaping (CardEntry) -> Text
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title.padding(.vertical, 6)
            ForEach(entries) { entry in
                resultRow(entry, route: route(entry), badge: badge(entry))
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
        } else if onlineState == .failed {
            VStack(spacing: 8) {
                Label("Všechny karty se nepodařilo prohledat", systemImage: "wifi.exclamationmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyWarning)
                Text("Scryfall teď neodpovídá nebo nejsi připojený k internetu.")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                Button("Zkusit znovu") { attempt += 1 }
                    .buttonStyle(.gold)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Ornament(verbatim: "Všechny karty · \(cards.count)").padding(.vertical, 6)
                ForEach(cards, id: \.id) { card in
                    let entry = CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)
                    resultRow(entry, route: .card(card), badge: nil)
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
        // Hned při psaní, ať mezi písmeny neproblikne „Nic jsme nenašli“.
        onlineState = .searching
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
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

enum SearchRoute: Hashable {
    case card(CardPrinting)
    /// Klíč řádku Sbírky.
    case entry(String)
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
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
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
                        .background(Capsule().fill(Color(hex: 0x4ED68A, opacity: 0.14)))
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
