import KartickyCore
import KartickyUI
import SwiftUI

// Hledání, Řazení a Filtry nad kartami Sbírky (logika v KartickyCore/Library/CollectionBrowse.swift).

/// Pole hledání, pod ním tlačítka Řazení a Filtry a zapnuté filtry jako kapsle
/// (každá jde odebrat křížkem, „Vymazat vše“ zruší všechny).
struct CollectionBrowseBar: View {
    @Binding var query: String
    @Binding var filters: CollectionFilters
    @Binding var sort: CollectionSort
    let collection: [CardEntry]
    let priceUnit: String
    @State private var showsFilters = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Při velkém písmu pod sebou, vedle sebe by se „Řazení“ useklo.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 10) {
            KartickySearchField(text: $query, prompt: "Hledat ve sbírce")
            layout {
                sortMenu
                filterButton
            }
            if !filters.isEmpty { activeFilters }
        }
        .sheet(isPresented: $showsFilters) {
            CollectionFiltersSheet(filters: $filters, collection: collection, priceUnit: priceUnit)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Řazení", selection: $sort) {
                ForEach(CollectionSort.allCases, id: \.self) { option in
                    Label { Text(verbatim: option.title) } icon: { Image(systemName: option.symbol) }
                        .tag(option)
                }
            }
        } label: {
            // Při velkém písmu jen zvolené řazení (šipky říkají zbytek), celé by se nevešlo.
            KartickyChip(typeSize.isAccessibilitySize ? Text(verbatim: sort.title) : Text("Řazení: \(sort.title)")) {
                Image(systemName: "arrow.up.arrow.down")
            } badge: {
                EmptyView()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Řazení, \(sort.title)"))
    }

    private var filterButton: some View {
        Button { showsFilters = true } label: {
            KartickyChip(Text("Filtry"), selected: !filters.isEmpty) {
                Image(systemName: "line.3.horizontal.decrease")
            } badge: {
                if !filters.isEmpty {
                    Text(verbatim: "\(filters.activeCount)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filters.isEmpty ? Text("Filtry") : Text("Filtry, zapnuto \(filters.activeCount)"))
    }

    private var activeFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filters.chips, id: \.self) { chip in
                    Button {
                        withAnimation(.snappy) { filters = chip.removed(from: filters) }
                    } label: {
                        KartickyChip(Text(verbatim: label(chip))) { EmptyView() } badge: {
                            Image(systemName: "xmark").font(.caption.weight(.bold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Odebrat filtr \(label(chip))"))
                }
                Button("Vymazat vše") {
                    withAnimation(.snappy) { filters = CollectionFilters() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.kartickyAccent)
                .frame(minHeight: 44)
                .padding(.horizontal, 6)
            }
        }
        .scrollClipDisabled()
    }

    private func label(_ chip: CollectionFilterChip) -> String {
        filterChipLabel(chip, filters: filters, collection: collection, priceUnit: priceUnit)
    }
}

/// Text zapnutého filtru: „Tvorové“, „Modern Horizons 3“, „Italština“, „Foil“, „Cena 1–5 €“.
func filterChipLabel(_ chip: CollectionFilterChip, filters: CollectionFilters, collection: [CardEntry], priceUnit: String) -> String {
    switch chip {
    case .type(let type): return type.title
    case .color(let color): return color.title
    case .set(let code): return collectionSets(collection).first { $0.code == code }?.name ?? code.uppercased()
    case .language(let code): return czechLanguageName(code)
    case .finish(let finish): return finish == .foil ? String(localized: "Foil") : String(localized: "Bez foilu")
    case .price:
        let low = filters.minPrice.map(priceFieldText), high = filters.maxPrice.map(priceFieldText)
        switch (low, high) {
        case let (low?, high?): return String(localized: "Cena \(low)–\(high) \(priceUnit)")
        case let (low?, nil): return String(localized: "Cena od \(low) \(priceUnit)")
        case let (nil, high?): return String(localized: "Cena do \(high) \(priceUnit)")
        default: return String(localized: "Cena")
        }
    }
}

/// „2,5“ pro pole a kapsle (bez zbytečných nul).
func priceFieldText(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "cs_CZ")))
}

/// „2,5“ i „2.5“ → 2.5; prázdné nebo nečíslo → `nil`.
func parsePriceField(_ text: String) -> Double? {
    let cleaned = text.replacingOccurrences(of: ",", with: ".")
        .filter { !$0.isWhitespace }
    guard let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
    return value
}

extension CollectionSort {
    var symbol: String {
        switch self {
        case .priceHigh: "arrow.down.circle"
        case .priceLow: "arrow.up.circle"
        case .newest: "clock"
        case .oldest: "clock.arrow.circlepath"
        case .nameAscending: "textformat"
        case .nameDescending: "textformat"
        }
    }
}

/// Pole hledání ve stylu Kartiček (pergamen se zlatým okrajem), s křížkem na smazání.
struct KartickySearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringKey
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.kartickyMuted)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button("Smazat hledání", systemImage: "xmark.circle.fill") { text = "" }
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
}

// MARK: - Filtry

/// List s filtry. Mění filtry rovnou (výsledky pod listem se hned přepočítají).
struct CollectionFiltersSheet: View {
    @Binding var filters: CollectionFilters
    let collection: [CardEntry]
    let priceUnit: String
    @Environment(\.dismiss) private var dismiss
    @State private var minText = ""
    @State private var maxText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Typ karty") {
                    ForEach(CardTypeFilter.allCases, id: \.self) { type in
                        checkRow(type.title, isOn: filters.types.contains(type)) { filters.types.formSymmetricDifference([type]) }
                    }
                }
                Section("Barva") {
                    ForEach(CardColorFilter.allCases, id: \.self) { color in
                        checkRow(color.title, isOn: filters.colors.contains(color), leading: ManaColor(rawValue: color.rawValue)) {
                            filters.colors.formSymmetricDifference([color])
                        }
                    }
                }
                Section {
                    Picker("Provedení", selection: $filters.finish) {
                        Text("Vše").tag(Finish?.none)
                        Text("Bez foilu").tag(Finish?.some(.nonfoil))
                        Text("Foil").tag(Finish?.some(.foil))
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Provedení")
                }
                Section {
                    HStack {
                        priceField("Od", text: $minText)
                        Text(verbatim: "–").foregroundStyle(Color.kartickyMuted)
                        priceField("Do", text: $maxText)
                        Text(verbatim: priceUnit).foregroundStyle(Color.kartickyMuted)
                    }
                } header: {
                    Text("Cena za kus")
                } footer: {
                    Text("Cena jednoho kusu v daném tisku a provedení. Karty bez ceny rozpětí schová.")
                }
                Section("Edice a jazyk") {
                    NavigationLink {
                        SetFilterList(selection: $filters.sets, sets: collectionSets(collection))
                    } label: {
                        LabeledContent("Edice", value: selectionSummary(filters.sets.count))
                    }
                    NavigationLink {
                        LanguageFilterList(selection: $filters.languages, languages: collectionLanguages(collection))
                    } label: {
                        LabeledContent("Jazyk", value: selectionSummary(filters.languages.count))
                    }
                }
            }
            .kartickyDismissesKeyboard()
            .navigationTitle("Filtry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vymazat vše") {
                        filters = CollectionFilters()
                        minText = ""
                        maxText = ""
                    }
                    .disabled(filters.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .onAppear {
                minText = filters.minPrice.map(priceFieldText) ?? ""
                maxText = filters.maxPrice.map(priceFieldText) ?? ""
            }
            .onChange(of: minText) { _, text in filters.minPrice = parsePriceField(text) }
            .onChange(of: maxText) { _, text in filters.maxPrice = parsePriceField(text) }
        }
        .presentationDetents([.large])
    }

    private func checkRow(_ title: String, isOn: Bool, leading: ManaColor? = nil, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                if let leading { ManaDots(colors: [leading], size: 16) }
                Text(verbatim: title).foregroundStyle(Color.primary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.kartickyAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func priceField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func selectionSummary(_ count: Int) -> String {
        count == 0 ? String(localized: "Vše") : String(localized: "Vybráno \(count)")
    }
}

/// Výběr edic ze Sbírky (víc najednou), s hledáním podle názvu nebo kódu.
private struct SetFilterList: View {
    @Binding var selection: Set<String>
    let sets: [(code: String, name: String)]
    @State private var query = ""

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespaces)
        let shown = sets.filter { text.isEmpty || $0.name.localizedStandardContains(text) || $0.code.localizedStandardContains(text) }
        List(shown, id: \.code) { set in
            Button {
                selection.formSymmetricDifference([set.code])
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: set.name).foregroundStyle(Color.primary)
                        Text(verbatim: set.code.uppercased()).font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                    Spacer()
                    if selection.contains(set.code) {
                        Image(systemName: "checkmark").foregroundStyle(Color.kartickyAccent)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selection.contains(set.code) ? .isSelected : [])
        }
        .searchable(text: $query, prompt: Text("Název nebo kód edice"))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Edice")
        .toolbar {
            Button("Zrušit výběr") { selection = [] }.disabled(selection.isEmpty)
        }
    }
}

/// Výběr jazyků, které ve Sbírce jsou.
private struct LanguageFilterList: View {
    @Binding var selection: Set<String>
    let languages: [String]

    var body: some View {
        List(languages, id: \.self) { code in
            Button {
                selection.formSymmetricDifference([code])
            } label: {
                HStack {
                    LanguageBadge(code)
                    Text(verbatim: czechLanguageName(code)).foregroundStyle(Color.primary)
                    Spacer()
                    if selection.contains(code) {
                        Image(systemName: "checkmark").foregroundStyle(Color.kartickyAccent)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selection.contains(code) ? .isSelected : [])
        }
        .navigationTitle("Jazyk")
        .toolbar {
            Button("Zrušit výběr") { selection = [] }.disabled(selection.isEmpty)
        }
    }
}
