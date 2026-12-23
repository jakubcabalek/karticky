import KartickyCore
import KartickyUI
import SwiftUI

/// Tři sekce v detailu karty: „Všechny verze“ (tisky, jiná jména, stejná karta levněji),
/// „Z jakých boosterů padá“ (šance na jeden booster z MTGJSON) a „Levnější alternativy“
/// (podobné karty ze Scryfallu, na ťuknutí).
struct CardInsightsSections: View {
    let card: CardPrinting
    @State private var versions: [CardVersion]?
    @State private var versionsFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CardVersionsSection(card: card, versions: versions, failed: versionsFailed)
            BoosterOddsSection(card: card, versions: versions ?? [])
            CardAlternativesSection(card: card, versions: versions ?? [])
        }
        .task(id: card.oracleId ?? card.id) {
            do {
                versions = try await CardInsightsService.shared.versions(of: card)
                versionsFailed = false
            } catch {
                versionsFailed = true
            }
        }
    }
}

// MARK: - Ceny

extension EnvironmentValues {
    /// Měna, ve které se porovnávají ceny verzí a alternativ (podle Nastavení, výchozí euro).
    var insightCurrency: PriceCurrency { priceDisplay?.currency ?? .eur }
}

extension CardVersion {
    func lowest(_ currency: PriceCurrency) -> Double? {
        currency == .eur ? lowestEur : lowestUsd
    }

    /// Krátký popis tisku: „LTC #353 · showcase, bez okraje“.
    var caption: String {
        let code = "\(printing.set.uppercased()) #\(printing.collectorNumber)"
        return treatments.isEmpty ? code : "\(code) · \(treatments.prefix(2).joined(separator: ", "))"
    }
}

// MARK: - Všechny verze

struct CardVersionsSection: View {
    let card: CardPrinting
    let versions: [CardVersion]?
    let failed: Bool
    @Environment(\.insightCurrency) private var currency

    var body: some View {
        if let versions {
            let paper = Alternatives.paperVersions(versions)
            let names = otherNames(versions)
            if paper.count > 1 || !names.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Ornament(verbatim: "Všechny verze · \(paper.count)")
                    if !names.isEmpty {
                        Text(verbatim: "Také jako: " + names.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(Color.kartickyLore)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    cheaperVersion(paper)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(paper) { version in
                                NavigationLink {
                                    CardDetailScreen(card: version.printing)
                                } label: {
                                    VersionTile(version: version, current: version.id == card.id, currency: currency)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        } else if failed {
            Text("Verze karty se nepodařilo načíst.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
        }
    }

    /// Jména vytištěná na kartě, která se liší od jména v pravidlech: „Morgul-Knife (LTC)“,
    /// „Rhilex the Accursed (OM1, jen online)“.
    private func otherNames(_ versions: [CardVersion]) -> [String] {
        var seen: [String: [String]] = [:]
        var order: [String] = []
        for version in versions {
            let printed = version.printing.lang == "en" ? version.printing.printedName : nil
            for name in [version.flavorName, printed].compactMap({ $0 }) where name != card.name && !card.name.contains(name) {
                if seen[name] == nil { order.append(name) }
                let code = version.printing.set.uppercased() + (version.digital ? ", jen online" : "")
                if !(seen[name] ?? []).contains(code) { seen[name, default: []].append(code) }
            }
        }
        return order.map { "\($0) (\((seen[$0] ?? []).joined(separator: ", ")))" }
    }

    /// Stejná karta výrazně levněji (aspoň o pětinu) v jiném tisku než ten otevřený.
    @ViewBuilder private func cheaperVersion(_ paper: [CardVersion]) -> some View {
        let current = paper.first { $0.id == card.id }?.lowest(currency)
        let cheapest = paper.filter { $0.lowest(currency) != nil }.min { ($0.lowest(currency) ?? 0) < ($1.lowest(currency) ?? 0) }
        if let current, let cheapest, cheapest.id != card.id, let price = cheapest.lowest(currency), price <= current * 0.8 {
            NavigationLink {
                CardDetailScreen(card: cheapest.printing)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "tag.fill")
                        .foregroundStyle(Color.kartickyPositive)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Stejná karta levněji").font(.subheadline.weight(.semibold))
                        Text(verbatim: "\(cheapest.printing.setName) · \(cheapest.caption)")
                            .font(.caption)
                            .foregroundStyle(Color.kartickyMuted)
                    }
                    Spacer(minLength: 8)
                    PriceText(price, currency: currency, showsChange: false)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.kartickyMuted)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.kartickyPositive.opacity(0.12)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct VersionTile: View {
    let version: CardVersion
    let current: Bool
    let currency: PriceCurrency

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardImage(url: version.printing.imageSmall ?? version.printing.imageNormal, name: version.printing.name)
                .frame(width: 96)
                .overlay {
                    if current {
                        CardShape().stroke(Color.kartickyAccent, lineWidth: 3)
                    }
                }
            Text(verbatim: "\(version.printing.set.uppercased()) #\(version.printing.collectorNumber)")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if !version.treatments.isEmpty {
                Text(verbatim: version.treatments.prefix(2).joined(separator: ", "))
                    .font(.caption2)
                    .foregroundStyle(Color.kartickyMuted)
                    .lineLimit(2)
            }
            PriceText(version.lowest(currency), currency: currency, showsChange: false)
                .font(.caption)
        }
        .frame(width: 96, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint(current ? Text("Tahle verze je otevřená.") : Text("Otevře tuhle verzi."))
    }
}

// MARK: - Z jakých boosterů padá

struct BoosterOddsSection: View {
    let card: CardPrinting
    var versions: [CardVersion] = []
    /// Ve formuláři (hlídání ceny) bez ornamentu a s menším počtem řádků.
    var compact = false
    @State private var odds = BoosterOddsModel.shared
    @State private var showsAll = false

    var body: some View {
        let chances = odds.chances(for: card)
        VStack(alignment: .leading, spacing: 10) {
            if !compact { Ornament("Z jakých boosterů padá") }
            switch odds.phase {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity)
            case .failed:
                Text("Šance v boosterech se nepodařilo načíst.")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
            default:
                if chances.isEmpty {
                    Text("Tahle karta z žádného běžného boosteru nepadá (jen z balíčků, promo nebo Secret Lair).")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let limit = compact ? 3 : 5
                    ForEach(showsAll ? chances : Array(chances.prefix(limit))) { chance in
                        BoosterChanceRow(chance: chance, versions: versions)
                    }
                    if chances.count > limit {
                        Button(showsAll ? "Méně" : "Všechny boostery (\(chances.count))") {
                            withAnimation { showsAll.toggle() }
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    Text("Šance, že v jednom boosteru bude aspoň jeden kus. Podle obsahu boosterů z MTGJSON.")
                        .font(.caption)
                        .foregroundStyle(Color.kartickyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task { await odds.load() }
    }
}

private struct BoosterChanceRow: View {
    let chance: BoosterChance
    let versions: [CardVersion]
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                if let packs = BoosterOdds.packsNeeded(chance.chance), packs > 1 {
                    let word = packs < 5 ? "boostery" : "boosterů"
                    Text(verbatim: "Na 90 % jistotu otevřít asi \(BoosterOdds.czechNumber(Double(packs))) \(word).")
                        .font(.caption)
                        .foregroundStyle(Color.kartickyLore)
                }
                ForEach(Array(chance.versions.enumerated()), id: \.offset) { _, version in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: label(version))
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(verbatim: BoosterOdds.oneIn(version.chance) ?? BoosterOdds.percent(version.chance))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.kartickyMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 4)
        } label: {
            // Šance pod názvem (ne vpravo): dlouhé názvy edic a velké písmo se pak vejdou.
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: chance.setName).font(.subheadline.weight(.semibold))
                Text(verbatim: "\(chance.boosterLabel) · \(chance.set)\(year)")
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
                Text(verbatim: BoosterOdds.describe(chance.chance))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.kartickyLore)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .tint(Color.kartickyHeading)
    }

    private var year: String {
        chance.released.count >= 4 ? " · \(chance.released.prefix(4))" : ""
    }

    /// „LTC #353 · showcase, bez okraje · foil“ (úpravy z načtených verzí, když jsou).
    private func label(_ version: BoosterVersionChance) -> String {
        let match = versions.first {
            $0.printing.set.lowercased() == version.set.lowercased() && $0.printing.collectorNumber == version.collectorNumber
        }
        var parts = ["\(version.set) #\(version.collectorNumber)"]
        if let match, !match.treatments.isEmpty { parts.append(match.treatments.prefix(2).joined(separator: ", ")) }
        if version.foil { parts.append("foil") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Levnější alternativy

struct CardAlternativesSection: View {
    let card: CardPrinting
    let versions: [CardVersion]
    @Environment(\.insightCurrency) private var currency
    @State private var candidates: [CardVersion]?
    @State private var loading = false
    @State private var failed = false
    @State private var onlyCheaper = true
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Levnější alternativy")
            if let candidates {
                results(candidates)
            } else if loading {
                ProgressView("Hledám podobné karty…").frame(maxWidth: .infinity)
            } else {
                Text("Karty, které dělají to samé nebo skoro to samé a stojí míň.")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                if failed {
                    Text("Hledání se nepovedlo. Zkus to znovu.").font(.footnote).foregroundStyle(Color.kartickyMuted)
                }
                Button {
                    Task { await search() }
                } label: {
                    Label("Najít levnější alternativy", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.kartickyQuiet)
            }
        }
        .onChange(of: card.id) {
            candidates = nil
            failed = false
        }
    }

    /// Nejlevnější cena téhle karty (v jakékoli verzi): alternativa musí být levnější.
    private var referencePrice: Double? {
        let paper = Alternatives.paperVersions(versions)
        return paper.compactMap { $0.lowest(currency) }.min() ?? (currency == .eur ? card.prices.eur : card.prices.usd)
    }

    @ViewBuilder private func results(_ candidates: [CardVersion]) -> some View {
        let reference = referencePrice
        let shown = self.currency
        let ranked = Alternatives.rank(
            card, candidates: candidates, cheaperThan: onlyCheaper ? reference : nil, price: { $0.lowest(shown) }
        )
        if reference != nil {
            Toggle("Jen levnější než tahle karta", isOn: $onlyCheaper)
                .font(.subheadline)
                .tint(Color.kartickyAccent)
        }
        if ranked.isEmpty {
            Text(onlyCheaper && reference != nil
                 ? "Levnější podobnou kartu jsem nenašel."
                 : "Podobnou kartu jsem nenašel.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
        } else {
            ForEach(showsAll ? ranked : Array(ranked.prefix(6))) { alternative in
                NavigationLink {
                    CardDetailScreen(card: alternative.version.printing)
                } label: {
                    AlternativeRow(alternative: alternative, currency: currency)
                }
                .buttonStyle(.plain)
            }
            if ranked.count > 6 {
                Button(showsAll ? "Méně" : "Další (\(ranked.count - 6))") { withAnimation { showsAll.toggle() } }
                    .font(.subheadline.weight(.semibold))
            }
            Text("Seřazeno podle podobnosti textu, typu a many, při stejné podobnosti od nejlevnější.")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func search() async {
        loading = true
        failed = false
        do {
            candidates = try await CardInsightsService.shared.candidates(for: card)
        } catch {
            failed = true
        }
        loading = false
    }
}

private struct AlternativeRow: View {
    let alternative: CardAlternative
    let currency: PriceCurrency

    var body: some View {
        let printing = alternative.version.printing
        HStack(spacing: 12) {
            CardImage(url: printing.imageSmall, name: printing.name, colors: ManaColor.from(printing.colors))
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: printing.name).font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    ManaDots(cost: printing.manaCost, size: 12)
                    Text(verbatim: printing.set.uppercased()).font(.caption).foregroundStyle(Color.kartickyMuted)
                }
                if alternative.sameRules {
                    PositiveBadge(Text("Stejná pravidla"))
                } else {
                    Text(verbatim: "Podobnost \(Int((alternative.similarity * 100).rounded())) %")
                        .font(.caption)
                        .foregroundStyle(Color.kartickyLore)
                }
            }
            Spacer(minLength: 8)
            PriceText(alternative.version.lowest(currency), currency: currency, showsChange: false)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.kartickyMuted)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
