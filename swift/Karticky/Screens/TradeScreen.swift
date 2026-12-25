import KartickyCore
import KartickyUI
import SwiftUI

/// Výměna (jako trade tool v ManaBoxu): co dávám (ze sbírky, nejdřív šanon „Na výměnu“),
/// co dostávám (hledání na Scryfallu), hodnota obou stran, rozdíl a doplatek.
/// „Vyměněno“ odečte moje karty ze sbírky a přidá ty nové do šanonu „Z výměny“.
struct TradeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLinks) private var links
    /// Rozdělaná výměna patří Sbírce, takže přežije návrat zpátky.
    @Binding var trade: Trade
    @State private var adding: TradeSide?
    @State private var cashText: String
    @State private var confirming = false
    @State private var confirmingClear = false
    @FocusState private var cashFocused: Bool

    private static let confirmRow = "confirm"

    init(trade: Binding<Trade>) {
        _trade = trade
        let cash = trade.wrappedValue.cash
        _cashText = State(initialValue: cash == 0 ? "" : formatNumber(cash))
    }

    var body: some View {
        let balance = tradeBalance(trade, .eur)
        ScrollViewReader { proxy in
            List {
                ScreenHeader("Výměna", lore: "Férový obchod u stolu", compact: true)
                    .kartickyHeaderRow()
                Section {
                    BalancePanel(balance: balance)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                side(.mine, title: "Dávám", total: balance.mine)
                side(.theirs, title: "Dostávám", total: balance.theirs)
                Section {
                    HStack {
                        Text("Doplácím já (€)")
                        Spacer()
                        TextField("0", text: $cashText)
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                            .focused($cashFocused)
                            .onChange(of: cashText) { _, text in trade.cash = parseCash(text) }
                    }
                    .kartickyRow()
                } footer: {
                    Text("Kladná částka doplácím já, záporná druhá strana. Ceny podle Cardmarketu přes Scryfall.")
                }
                Section {
                    Button("Vyměněno, ulož do sbírky") { confirming = true }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(trade.mine.isEmpty && trade.theirs.isEmpty)
                        .listRowBackground(Color.clear)
                        .id(Self.confirmRow)
                }
            }
            .onChange(of: cashFocused) { _, focused in
                // Celý řádek „Doplácím já“ i s vysvětlivkou nad klávesnici:
                // po vyjetí klávesnice odscrollovat k tlačítku pod ním.
                guard focused else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.confirmRow, anchor: .bottom) }
                }
            }
        }
        .kartickyList()
        // Bez „Hotovo“ nad klávesnicí: v iOS 27 plave vpravo a zakrylo by částku; klávesnice má vlastní ✓.
        .scrollDismissesKeyboard(.interactively)
        .kartickyNavigationTitle("Výměna")
        .toolbar {
            if !trade.mine.isEmpty || !trade.theirs.isEmpty {
                Button("Vyčistit") { confirmingClear = true }
            }
        }
        .confirmationDialog("Zahodit rozdělanou výměnu?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Zahodit výměnu", role: .destructive) {
                trade = Trade()
                cashText = ""
            }
        } message: {
            Text("Sbírka se nezmění.")
        }
        .sheet(item: $adding) { side in
            NavigationStack {
                if side == .mine {
                    PickFromCollection { entry in
                        trade = addToTrade(trade, .mine, TradeItem(card: entry.card, finish: entry.finish, entryKey: entry.key),
                                           available: entry.quantity)
                    }
                } else {
                    PickFromScryfall { card, finish in
                        trade = addToTrade(trade, .theirs, TradeItem(card: card, finish: finish))
                    }
                }
            }
            .environment(model)
        }
        .confirmationDialog("Uložit výměnu?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Uložit") {
                let binder = String(localized: "Z výměny")
                let received = !trade.theirs.isEmpty
                model.complete(trade, binder: binder)
                trade = Trade()
                cashText = ""
                dismiss()
                links.notify(AppNotice(
                    String(localized: "Výměna je zapsaná ve Sbírce"),
                    action: received ? .open { [links] in links.openCollection(.binder(binder)) } : nil
                ))
            }
        } message: {
            Text("Karty, které dáváš, se odečtou ze sbírky. Nové karty přibudou do šanonu „Z výměny“.")
        }
    }

    private func side(_ side: TradeSide, title: LocalizedStringKey, total: ListValue) -> some View {
        Section {
            ForEach(trade[side]) { item in
                TradeItemRow(item: item)
                    .swipeActions {
                        Button("Odebrat", systemImage: "trash", role: .destructive) {
                            trade[side].removeAll { $0.id == item.id }
                        }
                    }
            }
            .kartickyRow()
            Button {
                adding = side
            } label: {
                Label(side == .mine ? "Přidat ze sbírky" : "Přidat kartu", systemImage: "plus.circle")
            }
            .kartickyRow()
        } header: {
            HStack {
                Ornament(title)
                Spacer()
                Text(verbatim: formatPrice(total.total, .eur)).monospacedDigit().foregroundStyle(Color.kartickyPrice)
            }
        }
    }
}

/// „-3,5“ i „3.50 €“ → číslo; nesmysl = 0.
func parseCash(_ text: String) -> Double {
    let negative = text.contains("-") || text.contains("−")
    let value = Double(text.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }) ?? 0
    return negative ? -value : value
}

struct BalancePanel: View {
    let balance: TradeBalance

    var body: some View {
        GildedPanel(double: true, padding: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Ornament("Rozdíl")
                Text(verbatim: (balance.difference > 0 ? "+" : "") + formatPrice(balance.difference, .eur))
                    .font(.cinzel(30, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(balance.payer == nil ? Color.kartickyHeading
                                     : balance.difference > 0 ? Color.kartickyPositive : Color.kartickyWarning)
                Group {
                    switch balance.payer {
                    case nil: Text("Výměna je vyrovnaná.")
                    case .mine?: Text("Dostáváš víc. Fér by bylo doplatit \(formatPrice(abs(balance.difference), .eur)).")
                    case .theirs?: Text("Dáváš víc. Druhá strana by měla doplatit \(formatPrice(abs(balance.difference), .eur)).")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Color.kartickyLore)
                let unpriced = balance.mine.unpriced + balance.theirs.unpriced
                if unpriced > 0 {
                    Text("\(unpriced) bez ceny").font(.footnote).foregroundStyle(Color.kartickyMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct TradeItemRow: View {
    let item: TradeItem

    var body: some View {
        let entry = CardEntry(key: item.id, card: item.card, quantity: item.quantity, finish: item.finish, addedAt: nil)
        HStack(spacing: 10) {
            ZoomableCardImage(card: item.card, finish: item.finish, width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.card.printedName ?? item.card.name).lineLimit(1)
                Text(verbatim: "\(item.quantity)× · \(item.card.set.uppercased())" + (item.finish == .foil ? " · foil" : ""))
                    .font(.caption).foregroundStyle(Color.kartickyMuted)
            }
            Spacer(minLength: 8)
            PriceText(entryPrice(entry, .eur).map { $0 * Double(item.quantity) }, currency: .eur, showsChange: false)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Výběr karty ze sbírky; šanon „Na výměnu“ nahoře.
struct PickFromCollection: View {
    let pick: (CardEntry) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let all = model.library.collection.filter {
            query.isEmpty || ($0.card.printedName ?? $0.card.name).localizedCaseInsensitiveContains(query)
                || $0.card.name.localizedCaseInsensitiveContains(query)
        }
        let forTrade = all.filter { $0.binder == tradeBinder }
        let rest = all.filter { $0.binder != tradeBinder }
        List {
            ScreenHeader("Dávám", compact: true)
                .kartickyHeaderRow()
            if !forTrade.isEmpty {
                Section { rows(forTrade) } header: { Ornament(verbatim: tradeBinder) }
            }
            Section { rows(rest) } header: { if !forTrade.isEmpty { Ornament("Ostatní") } }
        }
        .kartickyList()
        .searchable(text: $query, prompt: "Hledat ve sbírce")
        .scrollDismissesKeyboard(.interactively)
        .kartickyNavigationTitle("Dávám")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } } }
    }

    private func rows(_ entries: [CardEntry]) -> some View {
        ForEach(entries) { entry in
            Button {
                pick(entry)
                dismiss()
            } label: {
                WishlistRow(entry: entry)
            }
            .buttonStyle(.plain)
            .kartickyRow()
        }
    }
}

/// Hledání karty druhé strany na Scryfallu (jména i česky/italsky přes `multilingual`).
struct PickFromScryfall: View {
    let pick: (CardPrinting, Finish) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [CardPrinting] = []
    @State private var foil = false
    @State private var searching = false

    var body: some View {
        List {
            ScreenHeader("Dostávám", compact: true)
                .kartickyHeaderRow()
            Toggle("Foil", isOn: $foil)
                .kartickyRow()
            ForEach(results, id: \.id) { card in
                Button {
                    pick(card, foil ? .foil : .nonfoil)
                    dismiss()
                } label: {
                    WishlistRow(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: foil ? .foil : .nonfoil, addedAt: nil))
                }
                .buttonStyle(.plain)
                .kartickyRow()
            }
            if searching { ProgressView().frame(maxWidth: .infinity).kartickyClearRow() }
            Text("Data o kartách: Scryfall").font(.footnote).foregroundStyle(Color.kartickyMuted)
                .kartickyClearRow()
        }
        .kartickyList()
        .searchable(text: $query, prompt: "Jméno karty")
        .scrollDismissesKeyboard(.interactively)
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, query.count >= 2 else { return }
            searching = true
            defer { searching = false }
            results = (try? await ScryfallClient.shared.search(query, unique: .cards, multilingual: true)) ?? []
        }
        .kartickyNavigationTitle("Dostávám")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } } }
    }
}

#if DEBUG
#Preview("Výměna") { NavigationStack { TradeScreen(trade: .constant(Trade())) }.environment(AppModel.preview()) }
#endif
