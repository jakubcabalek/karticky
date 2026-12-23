import KartickyCore
import KartickyUI
import SwiftUI

/// Přidat kartu do Sbírky: hledání v celém Scryfallu (stejné jako při přidávání do balíčku),
/// ťuknutí na kartu otevře její tisky. Vybraný tisk a provedení se uloží rovnou do Sbírky.
struct CollectionAddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var results: [CardPrinting] = []
    @State private var state = SearchState.idle
    @FocusState private var searchFocused: Bool

    enum SearchState: Equatable {
        case idle, searching, done, failed(String)
    }

    init(query: String = "") {
        _query = State(initialValue: query)
    }

    var body: some View {
        NavigationStack {
            List {
                content
            }
            .listStyle(.plain)
            .kartickyScreenBackground()
            .navigationTitle("Přidat kartu")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Jméno, typ nebo text karty"))
            .searchFocused($searchFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .scrollDismissesKeyboard(.interactively)
            .task {
                // Přidat kartu = psát jméno: klávesnice vyjede sama, až list dojede nahoru.
                guard query.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(400))
                searchFocused = true
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .navigationDestination(for: CardPrinting.self) { card in
                PrintingPickerScreen(card: card)
            }
            .task(id: query) { await search() }
        }
        // Sheet dědí ze záložky místo pro spodní lištu (appTabBarClearance), ale lištu nemá.
        .contentMargins(.bottom, 0, for: .scrollContent)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .idle:
            ContentUnavailableView(
                "Najdi kartu", systemImage: "sparkle.magnifyingglass",
                description: Text(
                    "Hledáme ve všech kartách na Scryfallu, i v těch, které ještě nemáš. Napiš jméno anglicky, nebo „t:dragon“, „o:draw“."
                )
            )
            .foregroundStyle(Color.kartickyLore)
            .listRowBackground(Color.clear)
        case .searching where results.isEmpty:
            ProgressView("Hledám…").frame(maxWidth: .infinity).listRowBackground(Color.clear)
        case .failed(let message):
            ContentUnavailableView {
                Label("Hledání se nepovedlo", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Zkusit znovu") { Task { await search() } }.buttonStyle(.gold)
            }
                .listRowBackground(Color.clear)
        case .done where results.isEmpty:
            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
        default:
            ForEach(results, id: \.id) { card in
                NavigationLink(value: card) { row(card) }
                    .listRowBackground(Color.clear)
            }
            Text("Data o kartách: Scryfall")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
        }
    }

    private func row(_ card: CardPrinting) -> some View {
        let summary = CardSummary(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil))
        let owned = copiesOf(model.library.collection, card)
        return HStack(spacing: 12) {
            CardImage(summary).frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.name).font(.body.weight(.semibold)).lineLimit(2)
                Text(verbatim: card.typeLine).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(1)
                if owned > 0 {
                    Text("máš \(owned)×").font(.caption2.weight(.bold)).foregroundStyle(Color.kartickyPositive)
                } else {
                    Text("Vyber tisk").font(.caption2).foregroundStyle(Color.kartickyMuted)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Otevře tisky karty")
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            state = .idle
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        state = .searching
        do {
            let found = try await ScryfallClient.shared.search(text, unique: .cards)
            guard !Task.isCancelled else { return }
            results = found
            state = .done
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}

/// Tisky jedné karty (všechny edice a jazyky ze Scryfallu). Nahoře jazyk a provedení.
/// Při přidávání „+“ u tisku uloží jeden kus do Sbírky (další ťuknutí přidá další kus).
/// Se `current` (detail karty ze Sbírky nebo z balíčku) „Vybrat“ zavolá `onPick` a uložený kus se jen změní.
/// Tisky jdou ukázat jako seznam, nebo jako mřížka velkých obrázků (edice se pozná podle obrázku).
struct PrintingPickerScreen: View {
    let card: CardPrinting
    /// Řádek Sbírky, kterému se mění tisk; `nil` = přidávání nových kusů.
    let current: CardEntry?
    let onPick: ((CardPrinting, Finish) -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var printings: [CardPrinting] = []
    @State private var state = LoadState.loading
    @State private var language: String
    @State private var finish: Finish
    @State private var added = 0
    @State private var zoomed: CardPrinting?
    @AppStorage("printingPickerLayout") private var layout = CardLayout.grid
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Tisky pro náhledy a testy (bez sítě).
    private let preloaded: [CardPrinting]?

    init(
        card: CardPrinting, current: CardEntry? = nil, preloaded: [CardPrinting]? = nil,
        onPick: ((CardPrinting, Finish) -> Void)? = nil
    ) {
        self.card = card
        self.current = current
        self.preloaded = preloaded
        self.onPick = onPick
        _language = State(initialValue: current?.card.lang ?? "en")
        _finish = State(initialValue: current?.finish ?? .nonfoil)
    }

    enum LoadState: Equatable {
        case loading, loaded, failed(String)
    }

    var body: some View {
        Group {
            if layout == .grid, state == .loaded {
                gridBody
            } else {
                List {
                    Section { controls }
                        .listRowBackground(Color.clear)
                    content
                }
                .listStyle(.plain)
            }
        }
        .kartickyScreenBackground()
        .navigationTitle(card.printedName ?? card.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { CardLayoutToolbarButton(layout: $layout) }
        }
        .task { await load() }
        .sensoryFeedback(.success, trigger: added)
        .cardZoom(zoomed, isPresented: Binding(get: { zoomed != nil }, set: { if !$0 { zoomed = nil } }))
    }

    @ViewBuilder private var controls: some View {
        Picker("Provedení", selection: $finish) {
            Text("Bez foilu").tag(Finish.nonfoil)
            Text("Foil").tag(Finish.foil)
        }
        .pickerStyle(.segmented)
        if languages.count > 1 {
            Picker("Jazyk", selection: $language) {
                ForEach(languages, id: \.self) { code in
                    Text(verbatim: czechLanguageName(code)).tag(code)
                }
            }
        }
    }

    // MARK: - Mřížka velkých obrázků

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    private var gridBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controls
                if current != nil, Set(printings.map(\.id)).count <= 1 { onlyPrintingNote }
                Text(verbatim: tiskyLabel(shown.count))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.kartickyMuted)
                LazyVGrid(columns: gridColumns, spacing: 20) {
                    ForEach(shown, id: \.id) { printing in tile(printing) }
                }
                Text("Data o kartách: Scryfall")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private func tile(_ printing: CardPrinting) -> some View {
        let info = info(printing)
        return VStack(alignment: .leading, spacing: 6) {
            Button { zoomed = printing } label: {
                CardImage(info.summary)
                    .foilShine(finish == .foil)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                    .overlay(alignment: .topTrailing) {
                        if isCurrent(printing) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white, Color.kartickyPositive)
                                .padding(6)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zvětšit kartu")
            Text(verbatim: printing.setName.isEmpty ? printing.set.uppercased() : printing.setName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
            HStack(spacing: 6) {
                Text(verbatim: "\(printing.set.uppercased()) · \(printing.collectorNumber)")
                    .foregroundStyle(Color.kartickyMuted)
                Spacer(minLength: 4)
                PriceText(info.summary.price, currency: info.currency, showsChange: false)
            }
            .font(.caption)
            if info.owned > 0 {
                Text("máš \(info.owned)×").font(.caption2.weight(.bold)).foregroundStyle(Color.kartickyPositive)
            }
            action(printing).frame(maxWidth: .infinity)
        }
    }

    private var languages: [String] {
        var seen = Set<String>()
        let codes = printings.map(\.lang).filter { seen.insert($0).inserted }
        return codes.sorted { lhs, rhs in
            lhs == "en" ? rhs != "en" : rhs == "en" ? false : czechLanguageName(lhs) < czechLanguageName(rhs)
        }
    }

    private var shown: [CardPrinting] {
        printings.filter { $0.lang == language }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            ProgressView("Načítám tisky…").frame(maxWidth: .infinity).listRowBackground(Color.clear)
        case .failed(let message):
            ContentUnavailableView {
                Label("Tisky se nepodařilo načíst", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Zkusit znovu") { Task { await load() } }.buttonStyle(.gold)
            }
            .listRowBackground(Color.clear)
        case .loaded:
            if current != nil, Set(printings.map(\.id)).count <= 1 {
                onlyPrintingNote.listRowBackground(Color.clear)
            }
            Section {
                ForEach(shown, id: \.id) { printing in
                    row(printing).listRowBackground(Color.clear)
                }
            } header: {
                Text(verbatim: tiskyLabel(shown.count))
            } footer: {
                Text("Data o kartách: Scryfall")
            }
        }
    }

    private var onlyPrintingNote: some View {
        Text("Karta nemá jiný tisk. Změnit jde jen provedení (foil / bez foilu).")
            .font(.footnote)
            .foregroundStyle(Color.kartickyMuted)
    }

    private func isCurrent(_ printing: CardPrinting) -> Bool {
        guard let current else { return false }
        return printing.id == current.card.id && finish == current.finish
    }

    /// Co se u tisku ukazuje: obrázek a cena v měně uživatele, kolik kusů je ve Sbírce.
    private func info(_ printing: CardPrinting) -> PrintingInfo {
        let key = entryKey(printing.id, finish)
        let owned = model.library.collection.first { $0.key == key }?.quantity ?? 0
        let currency = (priceDisplay ?? PriceDisplay()).currency
        let entry = CardEntry(key: key, card: printing, quantity: 1, finish: finish, addedAt: nil)
        return PrintingInfo(summary: CardSummary(entry: entry, currency: currency), currency: currency, owned: owned)
    }

    private func row(_ printing: CardPrinting) -> some View {
        let info = info(printing)
        let summary = info.summary, currency = info.currency, owned = info.owned
        return HStack(spacing: 12) {
            Button { zoomed = printing } label: {
                CardImage(summary).foilShine(finish == .foil).frame(width: 52)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zvětšit kartu")
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: printing.setName.isEmpty ? printing.set.uppercased() : printing.setName)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Text(verbatim: "\(printing.set.uppercased()) · \(printing.collectorNumber)")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
                HStack(spacing: 8) {
                    PriceText(summary.price, currency: currency, showsChange: false).font(.caption)
                    if owned > 0 {
                        Text("máš \(owned)×").font(.caption2.weight(.bold)).foregroundStyle(Color.kartickyPositive)
                    }
                }
            }
            Spacer(minLength: 8)
            action(printing)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func action(_ printing: CardPrinting) -> some View {
        if current != nil, let onPick {
            if isCurrent(printing) {
                Label("Uložený kus", systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .foregroundStyle(Color.kartickyPositive)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Tenhle tisk máš uložený")
            } else {
                Button("Vybrat") { onPick(printing, finish) }
                    .font(.subheadline.weight(.bold))
                    .buttonStyle(GoldButtonStyle(cornerRadius: 20, horizontalPadding: 12))
                    .accessibilityLabel(Text("Vybrat \(printing.setName) \(printing.collectorNumber)"))
            }
        } else {
            Button {
                model.add(printing, to: .collection, finish: finish)
                added += 1
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(GoldButtonStyle(cornerRadius: 20, horizontalPadding: 0))
            .accessibilityLabel(Text("Přidat do sbírky: \(printing.setName) \(printing.collectorNumber)"))
        }
    }
}

extension PrintingPickerScreen {
    func load() async {
        if let preloaded {
            printings = preloaded
            if !printings.contains(where: { $0.lang == language }) { language = printings.first?.lang ?? card.lang }
            state = .loaded
            return
        }
        state = .loading
        guard let oracleId = card.oracleId, !oracleId.isEmpty else {
            printings = [card]
            language = card.lang
            state = .loaded
            return
        }
        do {
            let found = try await ScryfallClient.shared.printings(oracleId: oracleId)
            printings = found.isEmpty ? [card] : found
            if !printings.contains(where: { $0.lang == language }) { language = printings.first?.lang ?? card.lang }
            state = .loaded
        } catch is CancellationError {
            return
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

/// Co se u tisku ukazuje: obrázek a cena v měně uživatele, kolik kusů je ve Sbírce.
struct PrintingInfo {
    let summary: CardSummary
    let currency: PriceCurrency
    let owned: Int
}

/// „1 tisk“, „3 tisky“, „5 tisků“.
private func tiskyLabel(_ count: Int) -> String {
    "\(count) " + czechPlural(count, "tisk", "tisky", "tisků")
}

#if DEBUG
#Preview("Přidat kartu") { CollectionAddSheet().environment(AppModel.preview()) }
#endif
