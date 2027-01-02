import KartickyCore
import KartickyUI
import SwiftUI

/// Šanony (jako složky v ManaBoxu a Dragon Shieldu): přehled s počtem a hodnotou,
/// ťuknutí otevře karty šanonu. Šanon vznikne tím, že do něj přesuneš první kartu.
struct BindersScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let summaries = binderSummaries(model.library.collection, .eur)
        List {
            ScreenHeader("Šanony", lore: "Tvé šanony a krabice", compact: true)
                .kartickyHeaderRow()
            Section {
                ForEach(summaries) { summary in
                    NavigationLink(value: CollectionRoute.binder(summary.name)) {
                        BinderRow(summary: summary)
                    }
                    .kartickyRow()
                }
            } footer: {
                Text(
                    "Kartu dáš do šanonu podržením prstu na kartě ve Sbírce nebo v šanonu. "
                        + "Šanon „\(tradeBinder)“ nabízí Výměna jako tvoji stranu."
                )
            }
        }
        .kartickyList()
        .kartickyNavigationTitle("Šanony")
    }
}

struct BinderRow: View {
    let summary: BinderSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: summary.name == nil ? "tray" : summary.name == tradeBinder ? "arrow.left.arrow.right" : "books.vertical")
                .font(.title3)
                .foregroundStyle(Color.kartickyAccent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.name ?? String(localized: "Bez šanonu")).font(.body.weight(.semibold))
                Text(verbatim: cardCount(summary.cards)).font(.caption).foregroundStyle(Color.kartickyMuted)
            }
            Spacer(minLength: 8)
            Text(verbatim: formatPrice(summary.value.total, .eur))
                .monospacedDigit()
                .foregroundStyle(Color.kartickyPrice)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Karty jednoho šanonu (`nil` = bez šanonu) s přejmenováním šanonu.
struct BinderDetailScreen: View {
    let binder: String?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var renaming = false
    @State private var newName = ""
    @State private var binding: CardEntry?

    private var columns: [GridItem] {
        cardGridColumns(largeText: typeSize.isAccessibilitySize, sizeClass: sizeClass)
    }

    var body: some View {
        let cards = entries(model.library.collection, inBinder: binder)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(verbatim: binder ?? String(localized: "Bez šanonu"), compact: true)
                TreasureCard(collection: cards, showsHistory: false)
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(cards) { entry in
                        NavigationLink(value: CollectionRoute.entry(entry.key)) { CardTile(card: CardSummary(entry: entry)) }
                            .buttonStyle(.plain)
                            .contextMenu { EntryOrganizeMenu(entry: entry) { binding = $0 } }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground(width: .wide)
        .overlay {
            if cards.isEmpty {
                ContentUnavailableView("Šanon je prázdný", systemImage: "books.vertical")
                    .foregroundStyle(Color.kartickyLore)
            }
        }
        .kartickyNavigationTitle(verbatim: binder ?? String(localized: "Bez šanonu"))
        .toolbar {
            if let binder {
                Menu {
                    Button("Přejmenovat", systemImage: "pencil") {
                        newName = binder
                        renaming = true
                    }
                    Button("Zrušit šanon (karty zůstanou)", systemImage: "folder.badge.minus", role: .destructive) {
                        model.update(.collection) { renameBinder($0, from: binder, to: nil) }
                        dismiss()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Možnosti šanonu")
            }
        }
        .newBinderAlert($binding)
        .alert("Přejmenovat šanon", isPresented: $renaming) {
            TextField("Jméno šanonu", text: $newName)
            Button("Uložit") {
                if let binder { model.update(.collection) { renameBinder($0, from: binder, to: newName) } }
                dismiss()
            }
            Button("Zrušit", role: .cancel) {}
        }
    }
}

/// Podržení karty ve sbírce: přesun do šanonu a stav karty. „Nový šanon…“ otevře alert
/// na obrazovce (`newBinderAlert`), protože kontextová nabídka se po ťuknutí zavře.
struct EntryOrganizeMenu: View {
    let entry: CardEntry
    let newBinder: (CardEntry) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ForEach(binderNames(model.library.collection), id: \.self) { name in
                Button {
                    model.update(.collection) { setBinder($0, [entry.key], name) }
                } label: {
                    if entry.binder == name { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
            Divider()
            Button("Nový šanon…", systemImage: "plus") { newBinder(entry) }
            if entry.binder != nil {
                Button("Vyndat ze šanonu", systemImage: "tray") {
                    model.update(.collection) { setBinder($0, [entry.key], nil) }
                }
            }
        } label: {
            Label("Do šanonu", systemImage: "books.vertical")
        }
        Menu {
            ForEach(CardCondition.allCases, id: \.self) { condition in
                Button {
                    model.update(.collection) { setCondition($0, entry.key, condition) }
                } label: {
                    let title = "\(condition.rawValue) · \(condition.label)"
                    if entry.condition == condition { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            Label("Stav: \(entry.condition?.rawValue ?? "NM")", systemImage: "sparkles")
        }
    }
}

/// Alert „Nový šanon“: karta `entry` se do nového šanonu rovnou přesune.
struct NewBinderAlert: ViewModifier {
    @Binding var entry: CardEntry?
    @Environment(AppModel.self) private var model
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("Nový šanon", isPresented: Binding { entry != nil } set: { if !$0 { entry = nil } }) {
            TextField("Jméno šanonu", text: $name)
            Button("Vytvořit") {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if let key = entry?.key, !trimmed.isEmpty { model.update(.collection) { setBinder($0, [key], trimmed) } }
                name = ""
            }
            Button("Zrušit", role: .cancel) { name = "" }
        }
    }
}

extension View {
    func newBinderAlert(_ entry: Binding<CardEntry?>) -> some View { modifier(NewBinderAlert(entry: entry)) }
}

#if DEBUG
#Preview("Šanony") { NavigationStack { BindersScreen() }.environment(AppModel.preview()) }
#endif
