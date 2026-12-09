import KartickyCore
import KartickyUI
import SwiftUI

/// Nový balíček (jméno, formát, volitelně vložený seznam karet), nebo vložení seznamu do
/// existujícího balíčku. Seznam umí export z Moxfieldu, Archidektu, MTG Areny a MTGO.
struct DeckImportSheet: View {
    enum Mode: Equatable {
        case new
        case into(String)
    }

    let mode: Mode
    var onCreated: (String) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var format = DeckFormat.commander
    @State private var kind = DeckKind.online
    @State private var text = ""
    @State private var working = false
    @State private var failure: String?
    @State private var notFound: [String] = []
    @State private var createdId: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if mode == .new {
                    Section {
                        TextField("Název balíčku", text: $name)
                            .font(.cinzel(18, relativeTo: .headline))
                        Picker("Formát", selection: $format) {
                            ForEach(DeckFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                        }
                    }
                    .disabled(done)
                    Section {
                        Picker("Druh", selection: $kind) {
                            Text("Online návrh").tag(DeckKind.online)
                            Text("Mám doma").tag(DeckKind.physical)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .disabled(done)
                    } footer: {
                        Text(kind == .online
                             ? "Naklikaný balíček: ukážeme, co ti chybí ve sbírce a za kolik, a pošleme to do Chci."
                             : "Balíček, který máš fyzicky doma. Nejrychleji ho založíš skenováním.")
                    }
                }
                Section {
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .frame(minHeight: mode == .new ? 160 : 260)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(done)
                    // Systémové tlačítko Vložit: iOS se pak neptá „Povolit vložení?“
                    // a funguje, i když schránku obsah teprve dostane.
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { text = pasted }
                    }
                    .tint(Color.kartickyAccent)
                    .disabled(done)
                } header: {
                    Text(mode == .new ? "Seznam karet (nepovinné)" : "Seznam karet")
                } footer: {
                    Text("""
                    Např. „1 Sol Ring (C21) 263“ po řádcích, sekce Commander / Deck / Sideboard. \
                    Export z Moxfieldu, Archidektu i MTG Areny funguje.
                    """)
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "wifi.exclamationmark").foregroundStyle(Color.kartickyWarning)
                    }
                }
                if !notFound.isEmpty {
                    Section {
                        ForEach(notFound, id: \.self) { Text(verbatim: $0).font(.footnote) }
                    } header: {
                        Text(notFoundHeader(notFound.count))
                    } footer: {
                        Text(createdId == nil
                             ? "Zkontroluj anglické jméno karty. Ostatní karty jsou v balíčku."
                             : "Zkontroluj anglické jméno karty. Balíček je založený, Zavřít ho otevře.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .kartickyScreenBackground()
            .navigationTitle(mode == .new ? "Nový balíček" : "Vložit seznam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(createdId == nil && notFound.isEmpty ? "Zrušit" : "Zavřít") { finish() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else if notFound.isEmpty {
                        Button(mode == .new ? "Založit" : "Vložit") { Task { await save() } }
                            .disabled(mode != .new && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    /// Po založení nebo vložení se už needituje: výsledek je hotový, zbývá Zavřít.
    private var done: Bool { createdId != nil || !notFound.isEmpty }

    private func notFoundHeader(_ count: Int) -> LocalizedStringKey {
        switch count {
        case 1: "Nenašli jsme 1 řádek"
        case 2...4: "Nenašli jsme \(count) řádky"
        default: "Nenašli jsme \(count) řádků"
        }
    }

    private func finish() {
        let id = createdId
        dismiss()
        if let id { onCreated(id) }
    }

    private func save() async {
        let list = text.trimmingCharacters(in: .whitespacesAndNewlines)
        failure = nil
        var boards: [DeckBoard: [CardEntry]] = [:]
        var missing: [String] = []
        if !list.isEmpty {
            working = true
            defer { working = false }
            let commander: Bool
            switch mode {
            case .new: commander = format == .commander
            case .into(let id): commander = model.deck(id)?.deckFormat == .commander
            }
            do {
                (boards, missing) = try await importDecklist(list, commander: commander, now: model.now) { identifiers in
                    try await ScryfallClient.shared.collection(identifiers).found
                }
            } catch {
                failure = error.localizedDescription
                return
            }
        }
        switch mode {
        case .new:
            createdId = model.createDeck(named: name, format: format, kind: kind, boards: boards)
        case .into(let id):
            let now = model.now
            model.updateDeck(id) { deck in
                for (board, entries) in boards {
                    for entry in entries {
                        deck[board] = addCard(deck[board], entry.card, quantity: entry.quantity, finish: entry.finish, now: now)
                    }
                }
            }
            createdId = id
        }
        notFound = missing
        if missing.isEmpty { finish() }
    }
}

#if DEBUG
#Preview("Nový") { DeckImportSheet(mode: .new).environment(AppModel.preview()) }
#endif
