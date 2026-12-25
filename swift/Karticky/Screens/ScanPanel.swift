import KartickyCore
import KartickyUI
import SwiftUI

// Ovládání skeneru: volba, kam karty jdou, poslední karta, úpravy karty a patička.

/// Jméno místa, kam karta jde: „Sbírka“, „Chci“ nebo jméno balíčku.
func scanDestinationTitle(_ destination: ScanDestination, decks: [Deck]) -> String {
    switch destination {
    case .newDeck: String(localized: "Nový balíček")
    case .deck(let id): decks.first { $0.id == id }?.name ?? String(localized: "Balíček")
    case .collection: String(localized: "Sbírka")
    case .wishlist: String(localized: "Chci")
    }
}

/// „12 karet uloženo do Sbírky“; když šly na víc míst, jen „12 karet uloženo“.
func scanSavedText(_ items: [ScanItem], decks: [Deck]) -> String {
    let count = items.reduce(0) { $0 + $1.quantity }
    let saved = "\(count) " + czechPlural(count, "karta uložena", "karty uloženy", "karet uloženo")
    let destinations = Set(items.compactMap(\.destination))
    guard destinations.count == 1, let destination = destinations.first else { return saved }
    switch destination {
    case .collection: return saved + " do Sbírky"
    case .wishlist: return saved + " do Chci"
    case .deck, .newDeck: return saved + " do balíčku \(scanDestinationTitle(destination, decks: decks))"
    }
}

/// „Ukládat do / Sbírka ▾“ uprostřed hlavičky: jediné nastavení, které skener potřebuje.
struct ScanTargetMenu: View {
    let scan: ScanController
    let decks: [Deck]

    private var destination: ScanDestination { scan.batch.target.destination ?? .collection }

    var body: some View {
        Menu {
            Section("Kam ukládat karty") {
                button("Sbírka", systemImage: "square.grid.2x2", .collection)
                button("Chci", systemImage: "star", .wishlist)
                button("Nový balíček", systemImage: "plus.rectangle.on.rectangle", .newDeck)
            }
            if destination.isDeck {
                Toggle("Karty z balíčku i do Sbírky", isOn: Binding(
                    get: { scan.batch.alsoToCollection == true }, set: { scan.setAlsoToCollection($0) }
                ))
            }
            if !decks.isEmpty {
                Section("Balíčky") {
                    ForEach(decks) { deck in
                        button(LocalizedStringKey(deck.name), systemImage: "rectangle.portrait.on.rectangle.portrait", .deck(deck.id))
                    }
                }
            }
        } label: {
            VStack(spacing: 1) {
                Text("Ukládat do")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.68))
                HStack(spacing: 6) {
                    Text(verbatim: scanDestinationTitle(destination, decks: decks))
                        .font(.headline)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.kartickyAccentFill)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .background(Capsule().fill(Color(hex: 0x101217, opacity: 0.9)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ukládat do: \(scanDestinationTitle(destination, decks: decks))")
        .accessibilityAddTraits(.isButton)
    }

    private func button(_ title: LocalizedStringKey, systemImage: String, _ target: ScanDestination) -> some View {
        Button {
            if target != destination { scan.setTarget(.quick(target)) }
        } label: {
            Label(title, systemImage: target == destination ? "checkmark" : systemImage)
        }
    }
}

/// Poslední karta: co se přečetlo, kam se uložila, počet kusů, Upravit a Vrátit.
struct LastScannedCard: View {
    let item: ScanItem
    let scan: ScanController
    let decks: [Deck]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScannedCardRow(item: item)
            if let destination = item.destination {
                Label {
                    Text("Uloženo: \(scanDestinationTitle(destination, decks: decks))").lineLimit(2)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyPositive)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { actions }
            } else {
                // Úzký displej: tlačítka bez ikon, ať se nezkrátí jejich text.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { actions }
                    HStack(spacing: 8) { actions }.labelStyle(.titleOnly)
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        ScanQuantity(quantity: item.quantity) { scan.setQuantity($0, for: item.id) }
        ScanItemMenu(item: item, scan: scan, decks: decks) {
            Label("Upravit", systemImage: "slider.horizontal.3")
        }
        .buttonStyle(ScanChipStyle())
        Button("Vrátit", systemImage: "arrow.uturn.backward") {
            let name = item.card.printedName ?? item.card.name
            scan.remove(item.id)
            scan.showHint(String(localized: "Vráceno: \(name)"))
        }
        .buttonStyle(ScanChipStyle())
    }
}

/// Úpravy uložené karty: foil, jiná edice nebo karta, přesun jinam. Stejné v panelu i v seznamu.
struct ScanItemMenu<MenuLabel: View>: View {
    let item: ScanItem
    let scan: ScanController
    let decks: [Deck]
    @ViewBuilder let label: MenuLabel
    @State private var pickingPrinting = false
    @Environment(\.cardZoomChanged) private var pauseCamera

    var body: some View {
        Menu {
            Toggle("Foil", systemImage: "sparkles", isOn: Binding(
                get: { item.finish == .foil }, set: { _ in scan.toggleFoil(item.id) }
            ))
            Button("Jiná edice nebo karta", systemImage: "rectangle.stack") { pickingPrinting = true }
            Menu("Přesunout do", systemImage: "arrow.right.square") {
                move("Sbírka", systemImage: "square.grid.2x2", .collection)
                move("Chci", systemImage: "star", .wishlist)
                ForEach(decks) { deck in
                    move(LocalizedStringKey(deck.name), systemImage: "rectangle.portrait.on.rectangle.portrait", .deck(deck.id))
                }
            }
        } label: {
            label
        }
        .sheet(isPresented: $pickingPrinting) {
            PrintingPicker(item: item, onLoad: { try await scan.loadAlternatives(item.id) }, onPick: { card in
                scan.replace(item.id, with: card)
                pickingPrinting = false
            })
            .presentationDetents([.medium, .large])
        }
        // Kamera mezitím nic nečte (jako u zvětšené karty).
        .onChange(of: pickingPrinting) { _, open in pauseCamera(open) }
    }

    @ViewBuilder private func move(_ title: LocalizedStringKey, systemImage: String, _ destination: ScanDestination) -> some View {
        if item.destination != destination {
            Button(title, systemImage: systemImage) { scan.move(item.id, to: destination) }
        }
    }
}

/// Patička panelu: kolik je naskenováno (ťuknutím celý seznam) a Hotovo.
struct ScanFooter: View {
    let batch: ScanBatch
    /// Poslední přečtená karta se ještě dohledává nebo se čtou fotky.
    let isBusy: Bool
    let onList: () -> Void
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Velké písmo: jen počet (co zkontrolovat ukáže Hotovo), ať zbyde místo na rámeček.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                listButton
                Spacer(minLength: 0)
                doneButton
            }
            VStack(alignment: .leading, spacing: 10) {
                listButton
                doneButton
            }
        }
    }

    private var doneButton: some View {
        Button("Hotovo", action: onDone)
            .buttonStyle(.gold)
            .fixedSize()
            .disabled(isBusy)
    }

    private var listButton: some View {
        Button(action: onList) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: cardCount(batch.cardCount))
                        .font(.headline)
                        .foregroundStyle(Color.white)
                    if !typeSize.isAccessibilitySize { detail.font(.footnote) }
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ukáže všechny naskenované karty.")
    }

    private var detail: some View {
        let check = batch.toCheck.count
        return check > 0
            ? Text("\(check) ke kontrole").foregroundStyle(Color.kartickyWarning)
            : Text(verbatim: formatPrice(batch.value(.eur), .eur)).foregroundStyle(Color.white.opacity(0.68))
    }
}
