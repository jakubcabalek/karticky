import KartickyCore
import KartickyUI
import SwiftUI

/// Detail karty otevřený ze Sbírky: drží klíč uloženého řádku, takže po změně tisku nebo foilu
/// ukazuje dál tentýž kus (pod novým klíčem).
struct CollectionCardScreen: View {
    @State private var key: String
    @Environment(AppModel.self) private var model

    init(key: String) {
        _key = State(initialValue: key)
    }

    var body: some View {
        if let entry = model.library.collection.first(where: { $0.key == key }) {
            CardDetailScreen(card: entry.card, ownedKey: $key)
        } else {
            ContentUnavailableView("Karta už ve sbírce není", systemImage: "square.grid.2x2")
                .foregroundStyle(Color.kartickyLore)
                .kartickyScreenBackground()
        }
    }
}

/// „Ve sbírce“ v detailu karty: uložený tisk (edice, číslo, jazyk), provedení foil / bez foilu,
/// počet kusů a „Změnit edici“ (výběr tisku ze Scryfallu). Změna nahradí uložený kus,
/// počet se nezvýší.
struct CollectionEntrySection: View {
    @Binding var key: String
    @Environment(AppModel.self) private var model
    @State private var showsPrintings = false
    @State private var changed = 0
    @State private var newBinderFor: CardEntry?
    @State private var confirmingRemove = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let entry = model.library.collection.first(where: { $0.key == key }) {
            GildedPanel {
                VStack(alignment: .leading, spacing: 12) {
                    Ornament("Ve sbírce")
                    HStack(spacing: 8) {
                        LanguageBadge(entry.card.lang)
                        Text(verbatim: edition(entry.card))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.kartickyHeading)
                            .lineLimit(2)
                    }
                    Picker("Provedení", selection: finishBinding(entry)) {
                        Text("Bez foilu").tag(Finish.nonfoil)
                        Text("Foil").tag(Finish.foil)
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: quantityBinding(entry), in: 1...999) {
                        Text("Počet: \(entry.quantity)×")
                    }
                    HStack(spacing: 10) {
                        Button { showsPrintings = true } label: {
                            Label("Změnit edici", systemImage: "rectangle.stack").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.gold)
                        // Totéž co podržení karty ve Sbírce, tady na očích.
                        Menu {
                            EntryOrganizeMenu(entry: entry) { newBinderFor = $0 }
                            Divider()
                            Button("Smazat ze sbírky", systemImage: "trash", role: .destructive) { confirmingRemove = true }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.bold))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Color.kartickyChip))
                                .overlay(Circle().strokeBorder(Color.kartickyGoldLine))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.kartickyAccent)
                        .accessibilityLabel("Šanon, stav a smazání")
                    }
                }
            }
            .sensoryFeedback(.success, trigger: changed)
            .newBinderAlert($newBinderFor)
            .confirmationDialog("Smazat kartu ze sbírky?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Smazat \(entry.quantity)×", role: .destructive) {
                    let removed = key
                    dismiss()
                    model.remove(removed, from: .collection)
                }
            } message: {
                Text("V balíčcích karta zůstane.")
            }
            .sheet(isPresented: $showsPrintings) {
                NavigationStack {
                    PrintingPickerScreen(card: entry.card, current: entry) { card, finish in
                        change(to: card, finish: finish)
                        showsPrintings = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Zavřít") { showsPrintings = false }
                        }
                    }
                }
            }
        }
    }

    /// „Modern Horizons 2 · MH2 267 · italsky“.
    private func edition(_ card: CardPrinting) -> String {
        let set = card.setName.isEmpty ? card.set.uppercased() : card.setName
        return [set, "\(card.set.uppercased()) \(card.collectorNumber)", czechLanguageName(card.lang)]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: " · ")
    }

    private func finishBinding(_ entry: CardEntry) -> Binding<Finish> {
        Binding(get: { entry.finish }, set: { finish in change(to: entry.card, finish: finish) })
    }

    private func quantityBinding(_ entry: CardEntry) -> Binding<Int> {
        Binding(get: { entry.quantity }, set: { model.setQuantity(key, in: .collection, to: $0) })
    }

    private func change(to card: CardPrinting, finish: Finish) {
        key = model.changePrinting(key, to: card, finish: finish)
        changed += 1
    }
}
