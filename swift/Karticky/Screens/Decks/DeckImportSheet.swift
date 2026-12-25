import KartickyCore
import KartickyUI
import SwiftUI
import UniformTypeIdentifiers

/// Nový balíček (jméno, formát, volitelně vložený seznam karet), nebo vložení seznamu do
/// existujícího balíčku. Seznam umí export z Moxfieldu, Archidektu, MTG Areny a MTGO; ze souboru
/// i CSV (Moxfield, Archidekt, ManaBox …), MTGO .dek a Forge .dck (`readDeckFile`). Místo exportu
/// stačí odkaz na veřejný balíček na Archidektu nebo Moxfieldu (`DeckLink`, `DeckLinkClient`).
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
    @State private var pickingFile = false
    @State private var loadedFile: String?
    @State private var link = ""
    @State private var loadingLink = false
    @State private var loadedLink: DeckLink?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                ScreenHeader(
                    mode == .new ? "Nový balíček" : "Vložit seznam",
                    lore: mode == .new ? "Založ novou armádu" : nil, compact: true
                )
                    .kartickyHeaderRow()
                if mode == .new {
                    Section {
                        TextField("Název balíčku", text: $name)
                            .submitLabel(.done)
                            .font(.cinzel(18, relativeTo: .headline))
                        Picker("Formát", selection: $format) {
                            ForEach(DeckFormat.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                        }
                    }
                    .kartickyRow()
                    .disabled(done)
                    Section {
                        KartickySegmented(selection: $kind, options: [(.online, "Online návrh"), (.physical, "Mám doma")])
                            .accessibilityLabel("Druh")
                        .kartickyClearRow()
                        .disabled(done)
                    } footer: {
                        Text(kind == .online
                             ? "Naklikaný balíček: ukážeme, co ti chybí ve sbírce a za kolik, a pošleme to do Chci."
                             : "Balíček, který máš fyzicky doma. Nejrychleji ho založíš skenováním.")
                    }
                }
                linkSection
                Section {
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .frame(minHeight: mode == .new ? 160 : 260)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(done)
                        .kartickyRow()
                        .onChange(of: text) { old, new in
                            // Do seznamu vložený jen odkaz: přesunout do pole odkazu a načíst.
                            if new.count - old.count > 1, DeckLink.isOnlyLink(new) {
                                link = new.trimmingCharacters(in: .whitespacesAndNewlines)
                                text = ""
                            }
                        }
                    // Systémové tlačítko Vložit: iOS se pak neptá „Povolit vložení?“
                    // a funguje, i když schránku obsah teprve dostane.
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { text = pasted }
                    }
                    .tint(Color.kartickyAccent)
                    .disabled(done)
                    .kartickyRow()
                    Button("Načíst ze souboru", systemImage: "doc.badge.plus") { pickingFile = true }
                        .disabled(done)
                        .kartickyRow()
                    if let loadedFile {
                        Label(loadedFile, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.kartickyPositive)
                            .kartickyRow()
                    }
                } header: {
                    Ornament(mode == .new ? "Seznam karet (nepovinné)" : "Seznam karet")
                } footer: {
                    Text("""
                    Např. „1 Sol Ring (C21) 263“ po řádcích, sekce Commander / Deck / Sideboard. \
                    Export z Moxfieldu, Archidektu i MTG Areny funguje. Ze souboru načteme \
                    text (.txt), CSV z Moxfieldu, Archidektu či ManaBoxu, MTGO .dek i Forge .dck.
                    """)
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "wifi.exclamationmark").foregroundStyle(Color.kartickyWarning)
                            .kartickyRow()
                    }
                }
                if !notFound.isEmpty {
                    Section {
                        ForEach(notFound, id: \.self) { Text(verbatim: $0).font(.footnote) }
                            .kartickyRow()
                    } header: {
                        Ornament(notFoundHeader(notFound.count))
                    } footer: {
                        Text(createdId == nil
                             ? "Zkontroluj anglické jméno karty. Ostatní karty jsou v balíčku."
                             : "Zkontroluj anglické jméno karty. Balíček je založený, Zavřít ho otevře.")
                    }
                }
            }
            .kartickyScreenBackground()
            .kartickyDismissesKeyboard()
            .kartickyNavigationTitle(mode == .new ? "Nový balíček" : "Vložit seznam")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(createdId == nil && notFound.isEmpty ? "Zrušit" : "Zavřít") { finish() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else if notFound.isEmpty && !loadingLink {
                        Button(mode == .new ? "Založit" : "Vložit") { Task { await save() } }
                            .disabled(mode != .new && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      && DeckLink.find(in: link) == nil)
                    }
                }
            }
            // Rozepsaný balíček nezmizí omylem stažením listu, jen přes Zrušit.
            .interactiveDismissDisabled(working || (!done && !(name + text).isEmpty))
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: Self.fileTypes) { result in
                switch result {
                case .success(let url): load(url)
                case .failure(let error): failure = error.localizedDescription
                }
            }
        }
        // Sheet dědí ze záložky místo pro spodní lištu (appTabBarClearance), ale lištu nemá.
        .contentMargins(.bottom, 0, for: .scrollContent)
    }

    /// Textové soubory všeho druhu (.txt, .csv, .dek, .dck …); neznámé přípony jako data.
    static let fileTypes: [UTType] = [.plainText, .commaSeparatedText, .tabSeparatedText, .xml, .text, .data]

    /// Načte soubor do pole seznamu (a jméno balíčku, když ještě žádné není). Uloží se až Založit/Vložit.
    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 5_000_000 else {
            failure = String(localized: "Soubor nejde otevřít.")
            return
        }
        // Export z Windows bývá ve Windows-1250; Latin-1 přečte jakékoli bajty.
        let content = String(bytes: data, encoding: .utf8)
            ?? String(bytes: data, encoding: .windowsCP1250)
            ?? String(bytes: data, encoding: .isoLatin1) ?? ""
        let file = readDeckFile(content, fileName: url.lastPathComponent)
        let lines = parseDecklist(file.text, commander: format == .commander).lines
        guard !lines.isEmpty else {
            failure = String(localized: "V souboru jsme nenašli žádné karty.")
            return
        }
        failure = nil
        text = file.text
        if name.trimmingCharacters(in: .whitespaces).isEmpty, let suggested = file.name { name = suggested }
        if mode == .new, lines.contains(where: { $0.board == .commander }) { format = .commander }
        let count = lines.reduce(0) { $0 + $1.quantity }
        loadedFile = String(localized: "\(url.lastPathComponent): \(cardsWord(count))")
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
        guard await loadPendingLink() else { return }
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

// MARK: - Odkaz na Archidekt / Moxfield

extension DeckImportSheet {
    private var linkSection: some View {
        Section {
            HStack {
                TextField("archidekt.com/decks/…", text: $link)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.go)
                    .onSubmit { Task { await loadLink() } }
                if loadingLink {
                    ProgressView()
                } else if link.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { link = pasted.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                    .labelStyle(.iconOnly)
                    .tint(Color.kartickyAccent)
                } else if DeckLink.find(in: link) != nil && DeckLink.find(in: link) != loadedLink {
                    Button("Načíst") { Task { await loadLink() } }
                }
            }
            .disabled(done || working)
            .kartickyRow()
            .onChange(of: link) { old, new in
                // Vložený odkaz se načte hned, ručně psaný až po Načíst / Enter (ať se nenačítá půlka čísla).
                if let found = DeckLink.find(in: new), found != loadedLink, new.count - old.count > 1 {
                    Task { await loadLink() }
                }
            }
        } header: {
            Ornament("Odkaz na balíček")
        } footer: {
            Text("Veřejný balíček z Archidektu nebo Moxfieldu: vlož odkaz a seznam se načte sám.")
        }
    }

    /// Stáhne balíček z odkazu do pole seznamu (a jméno a formát, když ještě nejsou). Uloží se až Založit/Vložit.
    private func loadLink() async {
        guard !loadingLink, let found = DeckLink.find(in: link) else { return }
        loadingLink = true
        defer { loadingLink = false }
        failure = nil
        do {
            let deck = try await DeckLinkClient.shared.deck(found)
            loadedLink = found
            text = deck.text
            if name.trimmingCharacters(in: .whitespaces).isEmpty, !deck.name.isEmpty { name = deck.name }
            if mode == .new, let deckFormat = deck.format { format = deckFormat }
            loadedFile = String(localized: "\(found.site.label): \(cardsWord(deck.cardCount))")
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Odkaz vyplněný, ale nenačtený (Založit hned po napsání): nejdřív načíst. False, když načtení selhalo.
    private func loadPendingLink() async -> Bool {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let found = DeckLink.find(in: link), found != loadedLink else { return true }
        await loadLink()
        return failure == nil
    }
}

#if DEBUG
#Preview("Nový") { DeckImportSheet(mode: .new).environment(AppModel.preview()) }
#endif
