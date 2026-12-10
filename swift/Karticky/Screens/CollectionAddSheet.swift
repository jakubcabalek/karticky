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
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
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
            ContentUnavailableView("Hledání se nepovedlo", systemImage: "wifi.exclamationmark", description: Text(message))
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
/// Se `current` (detail karty ze Sbírky) „Vybrat“ zavolá `onPick` a uložený kus se jen změní.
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

    init(card: CardPrinting, current: CardEntry? = nil, onPick: ((CardPrinting, Finish) -> Void)? = nil) {
        self.card = card
        self.current = current
        self.onPick = onPick
        _language = State(initialValue: current?.card.lang ?? "en")
        _finish = State(initialValue: current?.finish ?? .nonfoil)
    }

    enum LoadState: Equatable {
        case loading, loaded, failed(String)
    }

    var body: some View {
        List {
            Section {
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
            .listRowBackground(Color.clear)
            content
        }
        .listStyle(.plain)
        .kartickyScreenBackground()
        .navigationTitle(card.printedName ?? card.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sensoryFeedback(.success, trigger: added)
        .cardZoom(zoomed, isPresented: Binding(get: { zoomed != nil }, set: { if !$0 { zoomed = nil } }))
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
                Text("Karta nemá jiný tisk. Změnit jde jen provedení (foil / bez foilu).")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .listRowBackground(Color.clear)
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

    private func row(_ printing: CardPrinting) -> some View {
        let key = entryKey(printing.id, finish)
        let owned = model.library.collection.first { $0.key == key }?.quantity ?? 0
        let currency = (priceDisplay ?? PriceDisplay()).currency
        let entry = CardEntry(key: key, card: printing, quantity: 1, finish: finish, addedAt: nil)
        let summary = CardSummary(entry: entry, currency: currency)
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
        if let current, let onPick {
            if printing.id == current.card.id && finish == current.finish {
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

    private func load() async {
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

/// „1 tisk“, „3 tisky“, „5 tisků“.
private func tiskyLabel(_ count: Int) -> String {
    "\(count) " + czechPlural(count, "tisk", "tisky", "tisků")
}

#if DEBUG
#Preview("Přidat kartu") { CollectionAddSheet().environment(AppModel.preview()) }
#endif
