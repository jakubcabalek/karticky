import KartickyCore
import KartickyUI
import SwiftUI

/// Naskenované karty: nahoře ty nejisté, pod nimi ostatní od poslední. Všechny už jsou uložené,
/// každá změna (počet, foil, edice, přesun, vrácení) platí hned.
struct ScanListScreen: View {
    enum Purpose: String, Identifiable {
        /// Seznam otevřený během skenování; „Hotovo“ vrátí ke kameře.
        case all
        /// Po „Hotovo“, když něco zbývá zkontrolovat; „Hotovo“ skener zavře.
        case beforeFinish
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let scan: ScanController
    let purpose: Purpose
    let onDone: () -> Void

    private var checked: [ScanItem] { scan.batch.items.filter { $0.checkReason == nil }.reversed() }

    var body: some View {
        NavigationStack {
            List {
                ScreenHeader(title, lore: subtitle, compact: true)
                    .kartickyHeaderRow()
                if !scan.batch.toCheck.isEmpty {
                    Section {
                        ForEach(scan.batch.toCheck) { row($0) }
                    } header: {
                        Ornament("Zkontroluj")
                    }
                }
                if !checked.isEmpty {
                    Section {
                        ForEach(checked) { row($0) }
                    } header: {
                        Ornament("Uložené")
                    } footer: {
                        Text("Data o kartách: Scryfall")
                    }
                }
            }
            .kartickyList()
            .kartickyNavigationTitle("Naskenované karty")
            .toolbar {
                if purpose == .beforeFinish {
                    ToolbarItem(placement: .cancellationAction) { Button("Skenovat dál") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo", action: onDone) }
            }
        }
    }

    private var title: LocalizedStringKey { purpose == .beforeFinish ? "Ještě zkontroluj" : "Naskenované karty" }

    private var subtitle: LocalizedStringKey {
        let count = cardCount(scan.batch.cardCount)
        let price = formatPrice(scan.batch.value(.eur), .eur)
        return "\(count), hodnota \(price), vše uložené"
    }

    private func row(_ item: ScanItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ScannedCardRow(item: item)
                ScanItemMenu(item: item, scan: scan, decks: model.library.decks) {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.kartickyMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Upravit")
            }
            // Na úzkém displeji nebo s velkým písmem pod sebou.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    actions(item)
                    Spacer(minLength: 0)
                    destination(item)
                }
                VStack(alignment: .leading, spacing: 8) {
                    destination(item)
                    HStack(spacing: 8) { actions(item) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    destination(item)
                    actions(item)
                }
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(TightLabelStyle())
        .padding(.vertical, 6)
        .kartickyRow()
        .swipeActions { undo(item) }
    }

    @ViewBuilder private func actions(_ item: ScanItem) -> some View {
        ScanQuantity(quantity: item.quantity) { scan.setQuantity($0, for: item.id) }
        if item.checkReason != nil {
            Button("Sedí", systemImage: "checkmark") { withAnimation { scan.confirm(item.id) } }
                .buttonStyle(ScanChipStyle())
                .fixedSize()
        }
        undo(item)
            .labelStyle(.iconOnly)
            .buttonStyle(ScanChipStyle())
    }

    private func undo(_ item: ScanItem) -> some View {
        Button("Vrátit", systemImage: "arrow.uturn.backward") { withAnimation { scan.remove(item.id) } }
    }

    @ViewBuilder private func destination(_ item: ScanItem) -> some View {
        if let destination = item.destination {
            Text(verbatim: scanDestinationTitle(destination, decks: model.library.decks))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyPositive)
                .lineLimit(1)
        }
    }
}

/// Seznam dává popiskům s ikonou široký sloupec pro ikonu; v tlačítkách a poznámkách řádku se pak text ořízne.
private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

#if DEBUG
#Preview {
    ScanListScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample()), purpose: .all) {}
        .environment(AppModel.preview())
}
#endif
