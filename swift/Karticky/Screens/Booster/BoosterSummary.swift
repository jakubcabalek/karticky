import KartickyCore
import KartickyUI
import SwiftUI

/// Konec boosteru: kolik karty stojí, kolik boosterů stejného druhu je na tom hůř, nejlepší karta
/// a seznam karet od nejdražší (ťuknutím jde kartu opravit). Uloží se do Sbírky.
struct BoosterSummary: View {
    let booster: BoosterOpeningModel
    let onBack: () -> Void
    let onSave: () -> Void
    let onDiscard: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var expanded: String?
    @State private var confirmingDiscard = false

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }
    private var items: [ScanItem] {
        booster.scan.batch.items.sorted { price($0) > price($1) }
    }
    private var count: Int { booster.scan.batch.cardCount }

    var body: some View {
        let luck = booster.luck(display.currency)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button("Skenovat dál", systemImage: "chevron.backward", action: onBack)
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(minHeight: 44)
                ScreenHeader(verbatim: luck.map(BoosterOpening.verdict) ?? String(localized: "Booster je otevřený"))
                BoosterKindMenu(booster: booster)
                total(luck)
                Ornament("Karty od nejdražší").padding(.top, 4)
                ForEach(items) { row($0) }
                Button("Uložit \(count) \(czechPlural(count, "kartu", "karty", "karet")) do sbírky") { onSave() }
                    .buttonStyle(.gold)
                    .frame(maxWidth: .infinity)
                    .disabled(items.isEmpty || booster.scan.isIdentifying)
                Button("Zahodit karty", role: .destructive) { confirmingDiscard = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .confirmationDialog("Zahodit karty z boosteru?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                        Button("Zahodit karty", role: .destructive, action: onDiscard)
                    } message: {
                        Text("Do Sbírky se neuloží a nejde to vrátit.")
                    }
                Text(sources)
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .kartickyScreenBackground()
        // Srovnání se napoprvé nemuselo povést (bez sítě); tady je poslední šance ho dostat.
        .task { if booster.phase == .unavailable { await booster.prepareComparison() } }
    }

    // MARK: - Štěstí

    private func total(_ luck: BoosterLuck?) -> some View {
        GildedPanel(double: true) {
            VStack(alignment: .leading, spacing: 10) {
                Ornament("Booster celkem")
                TreasureAmount(display.format(booster.value(display.currency)), size: 40)
                if let luck {
                    LuckBar(share: luck.better)
                    Text("Lepší než \(luck.percent) % boosterů téhle edice")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyHeading)
                    Text("Průměrný má karty za \(display.format(luck.average)).")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyLore)
                } else {
                    comparisonState
                }
                if let size = booster.size, count < size {
                    Text("Do plného boosteru chybí \(size - count) \(czechPlural(size - count, "karta", "karty", "karet")).")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyWarning)
                }
            }
        }
    }

    @ViewBuilder private var comparisonState: some View {
        switch booster.phase {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Porovnávám s ostatními boostery…").font(.footnote).foregroundStyle(Color.kartickyLore)
            }
        case .waiting where booster.kind == nil:
            Text("Podle karet nejde poznat, který booster to je, takže není s čím srovnávat.")
                .font(.footnote).foregroundStyle(Color.kartickyLore)
        case .waiting, .ready:
            EmptyView()
        case .unavailable:
            Text("Srovnání s ostatními boostery se nepodařilo připravit.")
                .font(.footnote).foregroundStyle(Color.kartickyLore)
        }
    }

    private var sources: String {
        let base = String(localized: "Data o kartách a ceny: Scryfall (\(display.source)).")
        guard booster.comparison != nil else { return base }
        let packs = BoosterOdds.czechNumber(Double(BoosterOpeningModel.simulatedPacks))
        return base + " " + String(
            localized: "Srovnání je s \(packs) boostery otevřenými nanečisto podle složení z MTGJSON a dnešních cen."
        )
    }

    // MARK: - Karty

    private func price(_ item: ScanItem) -> Double { booster.price(item, display.currency) ?? 0 }

    private func row(_ item: ScanItem) -> some View {
        let open = expanded == item.id
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(duration: 0.3)) { expanded = open ? nil : item.id }
            } label: {
                HStack(spacing: 12) {
                    CardImage(url: item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                        .foilShine(item.finish == .foil)
                        .frame(width: 44)
                    BoosterCardFacts(item: item, booster: booster, wanted: isWanted(item), priceSize: 18)
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.kartickyMuted)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opravit kartu")
            if open { BoosterCardFixes(item: item, booster: booster) }
        }
        .padding(12)
        .kartickyPanel(cornerRadius: 16)
    }

    private func isWanted(_ item: ScanItem) -> Bool {
        model.library.wishlist.contains { $0.card.identity == item.card.identity }
    }
}

/// Pruh, který ukazuje, kolik boosterů je horších.
private struct LuckBar: View {
    let share: Double

    var body: some View {
        Capsule()
            .fill(Color.kartickySurfaceRaised)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(LinearGradient(
                            colors: [.kartickyAccentBright, .kartickyAccentFill], startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: max(10, proxy.size.width * min(1, max(0, share))))
                }
            }
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Souhrn") {
    BoosterSummary(booster: .preview(cards: 4)) {} onSave: {} onDiscard: {}.environment(AppModel.preview())
}
#endif
