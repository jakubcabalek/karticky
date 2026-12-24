import KartickyCore
import KartickyUI
import SwiftUI

// Části obrazovky Skenovat: potvrzení, řádek karty, výběr edice a kapsle.

// MARK: - Potvrzení

/// Velké potvrzení uprostřed rámečku: zelená fajfka, „Uloženo · přilož další“, obrázek karty,
/// jméno v jazyce karty, edice a kam šla. U nejisté karty oranžový vykřičník (zkontroluje se pak
/// v seznamu). `removeCard`: karta pořád leží v rámečku; další jde položit rovnou na ni.
struct ScanConfirmation: View {
    let item: ScanItem
    let destination: String?
    /// Rychlý režim: karta je už zapsaná v knihovně („Uloženo“), jinak jen v dávce („Přidáno“).
    var saved = true
    var removeCard = true

    private var sure: Bool { item.checkReason == nil }
    private var green: Color { Color(hex: 0x2E9D57) }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: sure ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 56, weight: .bold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, sure ? green : Color(hex: 0xD08A12))
            Text(status)
                .font(.title3.weight(.bold))
                .foregroundStyle(sure ? Color(hex: 0x4ED68A) : Color(hex: 0xF0B85A))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
            CardImage(url: item.card.imageNormal ?? item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                .frame(width: 96)
            HStack(spacing: 6) {
                LanguageBadge(item.card.lang)
                Text(item.card.printedName ?? item.card.name)
                    .font(.headline)
                    .lineLimit(1)
            }
            Text(edition)
                .font(.footnote)
                .foregroundStyle(Color.white.opacity(0.68))
                .lineLimit(1)
            if let destination {
                Text("→ \(destination)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x4ED68A))
            }
        }
        .foregroundStyle(Color.white)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.72)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(status): \(item.card.printedName ?? item.card.name), \(edition)")
    }

    /// „Uloženo · přilož další“; po vyndání karty jen „Uloženo“.
    private var status: String {
        let done = saved ? String(localized: "Uloženo") : String(localized: "Přidáno")
        return removeCard ? done + " · " + String(localized: "přilož další") : done
    }

    /// „Magic 2010 · 146 · foil“: edice a provedení, které se uložily.
    private var edition: String {
        var parts = [item.card.setName.isEmpty ? item.card.set.uppercased() : item.card.setName, item.card.collectorNumber]
        if item.finish == .foil { parts.append(String(localized: "foil")) }
        if item.editionGuessed == true { parts.append(String(localized: "edice odhadem")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Poslední karta

/// Řádek karty: obrázek, jméno v jazyce karty, anglické jméno, edice, jazyk.
struct ScannedCardRow: View {
    let item: ScanItem
    @State private var zoomed = false
    @Environment(\.cardZoomChanged) private var zoomChanged

    var body: some View {
        HStack(spacing: 12) {
            // Ťuknutím na obrázek se karta zvětší přes celou obrazovku (CardZoom.swift).
            Button { zoomed = true } label: {
                CardImage(url: item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                    .frame(width: 52)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zvětšit kartu")
            VStack(alignment: .leading, spacing: 3) {
                Text(item.card.printedName ?? item.card.name)
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    LanguageBadge(item.card.lang)
                    Text(meta)
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .lineLimit(1)
                }
                if let reason = item.checkReason {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .cardZoom(item.card, isPresented: $zoomed)
        .onChange(of: zoomed) { _, isZoomed in zoomChanged(isZoomed) }
    }

    private var meta: String {
        var parts: [String] = []
        if item.card.printedName != nil, item.card.printedName != item.card.name { parts.append(item.card.name) }
        parts.append("\(item.card.set.uppercased()) \(item.card.collectorNumber)")
        if item.finish == .foil { parts.append(String(localized: "foil")) }
        if item.editionGuessed == true, item.checkReason == nil { parts.append(String(localized: "edice odhadem")) }
        return parts.joined(separator: " · ")
    }
}

/// Počet kusů: čtyři stejné karty stačí naskenovat jednou.
struct ScanQuantity: View {
    let quantity: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button("Ubrat kus", "minus") { onChange(quantity - 1) }
                .disabled(quantity <= 1)
            Text(verbatim: "\(quantity)×")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.kartickyHeading)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 28)
                .accessibilityLabel("Počet kusů: \(quantity)")
            button("Přidat kus", "plus") { onChange(quantity + 1) }
        }
        .background(Capsule().fill(Color.kartickyChip))
        .sensoryFeedback(.selection, trigger: quantity)
    }

    private func button(_ title: LocalizedStringKey, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.kartickyHeading)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// „Jiná edice“: výběr jiného tisku stejné karty (edice, číslo, jazyk). Když sken žádné tisky
/// nenabídl (karta přečtená přesně podle sběratelského čísla), načtou se po otevření ze Scryfallu.
struct AlternativesMenu: View {
    let item: ScanItem
    let onReplace: (CardPrinting) -> Void
    /// Načte jiné tisky; vrátí jejich počet, chyba sítě se vyhodí.
    let onLoad: @MainActor () async throws -> Int
    @State private var isPresented = false
    @Environment(\.cardZoomChanged) private var pauseCamera

    var body: some View {
        Button { isPresented = true } label: {
            Label("Jiná edice", systemImage: "rectangle.stack")
        }
        .buttonStyle(ScanChipStyle())
        .sheet(isPresented: $isPresented) {
            PrintingPicker(item: item, onLoad: onLoad) { card in
                onReplace(card)
                isPresented = false
            }
            .presentationDetents([.medium, .large])
        }
        // Kamera mezitím nic nečte (jako u zvětšené karty).
        .onChange(of: isPresented) { _, open in pauseCamera(open) }
    }
}

/// Seznam tisků karty s průběhem načítání a zprávou, když jiný tisk není nebo se nenačetl.
struct PrintingPicker: View {
    let item: ScanItem
    let onLoad: @MainActor () async throws -> Int
    let onPick: (CardPrinting) -> Void
    @State private var phase = Phase.loading
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable { case loading, ready, empty, failed }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Jiná edice")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink("Jiná karta") { ScanCardSearch(onPick: onPick) }
                    }
                }
        }
        .task { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            VStack(spacing: 12) {
                ProgressView()
                Text("Načítám tisky karty \(item.card.name)…")
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyMuted)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            message(
                "Karta nemá jiný tisk", systemImage: "rectangle.stack.badge.minus",
                "\(item.card.name) vyšla jen v edici \(item.card.setName.isEmpty ? item.card.set.uppercased() : item.card.setName)."
            )
        case .failed:
            VStack(spacing: 12) {
                message(
                    "Tisky se nepodařilo načíst", systemImage: "wifi.exclamationmark",
                    "Zkontroluj připojení k internetu a zkus to znovu."
                )
                Button("Zkusit znovu") { Task { await load() } }
                    .buttonStyle(.borderedProminent)
            }
        case .ready:
            List(item.alternatives, id: \.id) { card in
                Button { onPick(card) } label: { PrintingRow(card: card) }
            }
        }
    }

    private func message(_ title: LocalizedStringKey, systemImage: String, _ detail: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(detail)
        }
    }

    private func load() async {
        if !item.alternatives.isEmpty {
            phase = .ready
            return
        }
        phase = .loading
        do {
            let count = try await onLoad()
            phase = count > 0 ? .ready : .empty
        } catch {
            phase = .failed
        }
    }
}

/// „Jiná karta“: sken přečetl úplně jinou kartu, správná se najde podle jména (v jakémkoli jazyce).
private struct ScanCardSearch: View {
    let onPick: (CardPrinting) -> Void
    @State private var query = ""
    @State private var results: [CardPrinting] = []
    @State private var phase = PrintingPicker.Phase.empty

    var body: some View {
        List(results, id: \.id) { card in
            Button { onPick(card) } label: { PrintingRow(card: card, showsName: true) }
        }
        .overlay {
            switch phase {
            case .loading where results.isEmpty: ProgressView()
            case .failed:
                ContentUnavailableView(
                    "Hledání se nepovedlo", systemImage: "wifi.exclamationmark", description: Text("Zkontroluj připojení k internetu.")
                )
            case .ready where results.isEmpty: ContentUnavailableView.search(text: query)
            default: EmptyView()
            }
        }
        .navigationTitle("Jiná karta")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Jméno karty"))
        .autocorrectionDisabled()
        .task(id: query) { await search() }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else {
            results = []
            phase = .empty
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        phase = .loading
        do {
            let found = try await ScryfallClient.shared.search("\(text) lang:any", unique: .cards, multilingual: true)
            guard !Task.isCancelled else { return }
            results = found
            phase = .ready
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            phase = .failed
        }
    }
}

/// Řádek tisku: obrázek, edice, číslo, jazyk a rok.
private struct PrintingRow: View {
    let card: CardPrinting
    /// Ve výsledcích hledání jsou různé karty, ne jen tisky jedné.
    var showsName = false

    var body: some View {
        HStack(spacing: 12) {
            CardImage(url: card.imageSmall, name: card.printedName ?? card.name)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                if showsName {
                    Text(card.printedName ?? card.name)
                        .font(.headline)
                        .foregroundStyle(Color.kartickyHeading)
                }
                Text(card.setName.isEmpty ? card.set.uppercased() : card.setName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    LanguageBadge(card.lang)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts = ["\(card.set.uppercased()) \(card.collectorNumber)", czechLanguageName(card.lang)]
        if let year = card.json["releasedAt"]?.stringValue?.prefix(4) { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }
}

/// Tmavá kapsle (Upravit, Vrátit, Sedí).
struct ScanChipStyle: ButtonStyle {
    var selected = false
    var wide = false
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? Color.kartickyOnAccent : Color.kartickyHeading)
            .padding(.horizontal, 12)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .background {
                Capsule().fill(selected ? AnyShapeStyle(LinearGradient(
                    colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .top, endPoint: .bottom
                )) : AnyShapeStyle(Color.kartickyChip))
            }
            .overlay(Capsule().strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.15), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
