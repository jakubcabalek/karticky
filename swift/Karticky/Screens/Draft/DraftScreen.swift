import KartickyCore
import KartickyUI
import SwiftUI

/// Draft simulátor (z Balíčků): vybereš edici, draftuješ se sedmi boty a postavíš balíček na 40 karet.
/// Hotový balíček se uloží do Balíčků; `onSaved` dostane jeho id.
struct DraftScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var model: DraftModel
    @Environment(\.scenePhase) private var scenePhase
    var onSaved: (String) -> Void = { _ in }

    init(model: DraftModel = DraftModel(store: .draft), onSaved: @escaping (String) -> Void = { _ in }) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            content
                .kartickyScreenBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        // Rozehraný draft se uloží, příště půjde pokračovat.
                        Button("Zavřít", systemImage: "xmark") {
                            model.saveNow()
                            dismiss()
                        }
                    }
                }
        }
        .interactiveDismissDisabled(model.draft != nil)
        .task { await model.loadSets() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveNow() }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .sets:
            DraftSetList(model: model)
        case .loading(let name):
            ProgressView {
                Text("Otevírám boostery \(name)…")
            }
            .tint(.kartickyAccent)
            .foregroundStyle(Color.kartickyLore)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .picking:
            DraftPickView(model: model)
        case .building:
            DraftBuildView(model: model) {
                if let id = model.save(to: app) {
                    dismiss()
                    onSaved(id)
                }
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Draft se nepovedl", systemImage: "exclamationmark.triangle")
            } description: {
                Text(verbatim: message)
            } actions: {
                Button("Vybrat jinou edici") { model.restart() }
                    .buttonStyle(.gold)
            }
            .foregroundStyle(Color.kartickyLore)
        }
    }
}

/// Výběr edice: nejnovější edice s boostery nahoře, hledání podle jména nebo kódu.
struct DraftSetList: View {
    let model: DraftModel
    @State private var query = ""

    private var filtered: [DraftableSet] {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return model.sets }
        return model.sets.filter { $0.name.lowercased().contains(text) || $0.code.lowercased() == text }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    ScreenHeader("Draft", lore: "Osm hráčů u stolu, tři boostery")
                    Text("Ty a sedm botů. Z každého boosteru si vezmeš kartu a zbytek pošleš dál. Na konci postavíš balíček na 40 karet.")
                        .font(.subheadline)
                        .foregroundStyle(Color.kartickyMuted)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            if let saved = model.saved {
                Section {
                    DraftResumeRow(saved: saved, resume: { model.resume() }, discard: { model.discardSaved() })
                        .kartickyRow()
                } header: {
                    Ornament("Rozehraný draft")
                }
            }
            Section {
                if model.sets.isEmpty {
                    if model.setsFailed {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Edice se nepodařilo načíst ze Scryfallu.")
                            Button("Zkusit znovu") { Task { await model.loadSets() } }
                                .buttonStyle(.gold)
                        }
                        .kartickyRow()
                    } else {
                        ProgressView().frame(maxWidth: .infinity).tint(.kartickyAccent)
                            .kartickyRow()
                    }
                }
                ForEach(filtered) { set in
                    Button {
                        Task { await model.start(set) }
                    } label: {
                        DraftSetRow(set: set)
                    }
                    .buttonStyle(.plain)
                }
                .kartickyRow()
            } header: {
                Ornament("Vyber edici")
            } footer: {
                Text("Data o kartách: Scryfall")
            }
        }
        .searchable(text: $query, prompt: Text("Edice nebo kód"))
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Uložený rozehraný draft: edice, kde jsi skončil, Pokračovat a Zahodit.
struct DraftResumeRow: View {
    let saved: DraftModel.Saved
    let resume: () -> Void
    let discard: () -> Void
    @State private var confirming = false

    private var progress: Text {
        let draft = saved.draft
        return draft.isFinished
            ? Text("Draft hotový, balíček čeká na uložení")
            : Text("Booster \(draft.round + 1) ze 3 · výběr \(draft.pick + 1) · \(draft.myPicks.count) karet")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: saved.draft.pool.name)
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                progress
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.kartickyMuted)
                    .monospacedDigit()
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var buttons: some View {
        Button("Pokračovat", systemImage: "play.fill", action: resume)
            .buttonStyle(.gold)
        Button("Zahodit", systemImage: "trash", role: .destructive) { confirming = true }
            .buttonStyle(.borderless)
            .confirmationDialog("Zahodit rozehraný draft?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Zahodit draft", role: .destructive, action: discard)
            } message: {
                Text("Vybrané karty zmizí a nejde to vrátit.")
            }
    }
}

struct DraftSetRow: View {
    let set: DraftableSet

    /// „2024-11-15“ → „15. 11. 2024“.
    private var released: String {
        let parts = set.releasedAt.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return set.releasedAt }
        return "\(parts[2]). \(parts[1]). \(parts[0])"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: set.name)
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                Text(verbatim: "\(set.code.uppercased()) · \(released)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.kartickyMuted)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.kartickyAccent)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Začne draft")
    }
}

extension CardImage {
    init(_ card: CardPrinting) {
        self.init(
            url: card.imageNormal ?? card.imageSmall, name: card.printedName ?? card.name,
            colors: ManaColor.from(card.colors.isEmpty ? card.colorIdentity : card.colors)
        )
    }
}

#if DEBUG
#Preview("Edice") { DraftScreen(model: DraftModel(source: .preview)).environment(AppModel.preview()) }
#Preview("Výběr") { DraftScreen(model: .preview()).environment(AppModel.preview()) }
#Preview("Balíček") { DraftScreen(model: .preview(finished: true)).environment(AppModel.preview()) }
#endif
