import Charts
import KartickyCore
import KartickyUI
import SwiftUI

/// Vývoj hodnoty sbírky (z karty „Hodnota pokladu“): graf za 30 dní / 3 měsíce / rok,
/// změna za týden, karty, které nejvíc zdražily a zlevnily, kurz ČNB a stav obnovy cen.
/// Stažením dolů se ceny obnoví hned (jinak jednou denně).
struct CollectionValueScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PriceTracker.self) private var tracker
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var period = Period.month

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    enum Period: Int, CaseIterable, Identifiable {
        case month = 30, quarter = 90, year = 365

        var id: Int { rawValue }

        var label: LocalizedStringKey {
            switch self {
            case .month: "30 dní"
            case .quarter: "3 měsíce"
            case .year: "Rok"
            }
        }
    }

    var body: some View {
        let collection = model.library.collection
        let value = listValue(collection, display.currency)
        let change = tracker.weeklyChange(collection, currency: display.currency)
        let points = tracker.points(days: period.rawValue, currency: display.currency)
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: display.format(value.total))
                        .font(.cinzel(34, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .foregroundStyle(Color.kartickyHeading)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let change { ChangeLabel(change: change) }
                    Picker("Období", selection: $period) {
                        ForEach(Period.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if points.count >= 2 {
                        ValueChart(points: points, display: display)
                            .frame(height: 180)
                            .accessibilityLabel(Text(trendLabel(points)))
                    } else {
                        Text("Graf se začne kreslit zítra: každý den si zapíšu hodnotu sbírky.")
                            .font(.footnote)
                            .foregroundStyle(Color.kartickyMuted)
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.kartickyChip)

            if let change, !change.moves.isEmpty {
                let up = change.moves.filter { $0.change > 0 }.prefix(5)
                let down = change.moves.filter { $0.change < 0 }.prefix(5)
                if !up.isEmpty {
                    Section {
                        ForEach(Array(up), id: \.entry.key) { MoveRow(move: $0) }
                    } header: { Ornament("Zdražilo") }
                    .listRowBackground(Color.kartickyChip)
                }
                if !down.isEmpty {
                    Section {
                        ForEach(Array(down), id: \.entry.key) { MoveRow(move: $0) }
                    } header: { Ornament("Zlevnilo") }
                    .listRowBackground(Color.kartickyChip)
                }
            }

            Section {
                if display.czkRates != nil {
                    LabeledContent("Kurz ČNB") {
                        Text(verbatim: rateText)
                    }
                }
                LabeledContent("Ceny") {
                    if tracker.isRefreshing {
                        ProgressView()
                    } else {
                        Text(verbatim: updatedText)
                    }
                }
                if let problem = tracker.problem {
                    Text(problem).font(.footnote).foregroundStyle(Color.kartickyWarning)
                }
                if value.unpriced > 0 {
                    Text("\(value.unpriced) karet nemá cenu na \(display.source), v součtu chybí.")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            } footer: {
                Text(
                    "Ceny z \(display.source) přes Scryfall, obnovují se jednou denně. "
                        + "Změna za týden počítá jen pohyb cen, ne nově přidané karty. Data o kartách: Scryfall"
                )
            }
            .listRowBackground(Color.kartickyChip)
        }
        .listStyle(.insetGrouped)
        .kartickyScreenBackground()
        .refreshable { await tracker.refresh(model, force: true) }
        .navigationTitle("Hodnota pokladu")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Hodnota pokladu")
                    .font(.cinzel(20, relativeTo: .headline))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var rateText: String {
        let symbol = display.currency == .eur ? "€" : "$"
        guard let rates = tracker.rates else {
            let rough = display.currency == .eur ? "24,50" : "22,60"
            return String(localized: "zatím přibližně \(rough) Kč/\(symbol)")
        }
        let perUnit = display.currency == .eur ? rates.eur : rates.usd
        let rate = String(format: "%.3f", perUnit).replacingOccurrences(of: ".", with: ",")
        return String(localized: "\(rate) Kč/\(symbol) (\(czechDate(rates.date)))")
    }

    private var updatedText: String {
        guard let updated = model.library.pricesUpdatedAt,
              let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(updated)
        else { return String(localized: "zatím neobnovené") }
        return date.formatted(.relative(presentation: .named).locale(Locale(identifier: "cs_CZ")))
    }
}

/// „2026-12-09“ → „9. 12.“
func czechDate(_ day: String) -> String {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return day }
    return "\(parts[2]). \(parts[1])."
}

/// Řádek s kartou, která se pohnula: obrázek, jméno, cena předtím → teď, rozdíl za všechny kusy.
private struct MoveRow: View {
    let move: CardMove
    @Environment(\.priceDisplay) private var priceDisplay

    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    var body: some View {
        let card = CardSummary(entry: move.entry, currency: display.currency)
        HStack(spacing: 12) {
            CardImage(card).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.name).font(.body.weight(.semibold)).lineLimit(2)
                HStack(spacing: 4) {
                    PriceText(move.before, currency: display.currency, showsChange: false).foregroundStyle(Color.kartickyMuted)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(Color.kartickyMuted)
                    PriceText(move.now, currency: display.currency, showsChange: false)
                    if move.entry.quantity > 1 {
                        Text(verbatim: "· \(move.entry.quantity)×").foregroundStyle(Color.kartickyMuted)
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: 8)
            Text(verbatim: amount)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(move.change > 0 ? Color.kartickyPositive : Color.kartickyWarning)
        }
        .accessibilityElement(children: .combine)
    }

    private var amount: String {
        display.formatChange(move.change)
    }
}

/// Malý zlatý graf v kartě Hodnota pokladu: čára a jemná plocha pod ní, bez os.
struct ValueSparkline: View {
    let points: [ValuePoint]

    var body: some View {
        let values = points.map(\.total)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.15, 0.01)
        Chart(points, id: \.day) { point in
            AreaMark(x: .value("Den", point.day), yStart: .value("Min", low - padding), yEnd: .value("Hodnota", point.total))
                .foregroundStyle(Color.kartickyAccent.opacity(0.12))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Den", point.day), y: .value("Hodnota", point.total))
                .foregroundStyle(Color.kartickyAccent)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (low - padding)...(high + padding))
        .chartLegend(.hidden)
    }
}

/// Velký graf na obrazovce Hodnota pokladu: osa s daty a hodnoty ve zvolené měně (nebo v Kč).
private struct ValueChart: View {
    let points: [ValuePoint]
    let display: PriceDisplay

    var body: some View {
        let values = points.map { czk($0.total) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.1, 1)
        Chart(points, id: \.day) { point in
            AreaMark(
                x: .value("Den", date(point.day)), yStart: .value("Min", low - padding), yEnd: .value("Hodnota", czk(point.total))
            )
            .foregroundStyle(Color.kartickyAccent.opacity(0.14))
            .interpolationMethod(.monotone)
            LineMark(x: .value("Den", date(point.day)), y: .value("Hodnota", czk(point.total)))
                .foregroundStyle(Color.kartickyAccent)
                .lineStyle(StrokeStyle(lineWidth: 2.4, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: (low - padding)...(high + padding))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.kartickyGoldLine)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(verbatim: display.formatAxis(amount))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
            }
        }
        // Popisky os nerostou donekonečna, jinak se při největším písmu data překrývají;
        // hodnotu a vývoj čte VoiceOver z popisu grafu.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func czk(_ amount: Double) -> Double { display.amount(amount) }

    private func date(_ day: String) -> Date {
        (try? Date.ISO8601FormatStyle().year().month().day().parse(day)) ?? .distantPast
    }
}

#if DEBUG
#Preview("Hodnota pokladu") {
    let tracker = PriceTracker.preview()
    return NavigationStack { CollectionValueScreen() }
        .environment(AppModel.preview())
        .environment(tracker)
        .environment(\.priceDisplay, PriceDisplay(czkRates: tracker.effectiveRates))
        .task { await tracker.load() }
}
#endif
