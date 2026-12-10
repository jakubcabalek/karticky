import KartickyCore
import KartickyUI
import SwiftUI
import UniformTypeIdentifiers

/// Import a export sbírky (docs/swiftui-plan.md, fáze 6). Import: CSV z ManaBoxu, Moxfieldu,
/// Dragon Shieldu, Delver Lens, Archidektu, Deckboxu, nebo záloha Kartiček (JSON). Před zápisem
/// náhled: kolik karet, odkud, co se nenašlo. Export: CSV pro ManaBox a Moxfield a celá záloha.
struct ImportExportScreen: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var phase: Phase = .idle
    @State private var target: LibraryList = .collection
    @State private var exports: [ExportFile] = []

    enum Phase {
        case idle
        case loading(String)
        case preview(ImportPreview)
        case backup(Library)
        case done(String)
        case failed(String)
    }

    var body: some View {
        List {
            ScreenHeader("Import a export", lore: "Přenes sbírku odjinud i jinam", compact: true)
                .kartickyHeaderRow()
            Section {
                Button {
                    picking = true
                } label: {
                    Label("Načíst soubor", systemImage: "square.and.arrow.down")
                }
                .kartickyRow()
                phaseView
                    .kartickyRow()
            } header: {
                Ornament("Import")
            } footer: {
                Text("CSV z ManaBoxu, Moxfieldu, Dragon Shieldu, Delver Lens, Archidektu nebo Deckboxu, nebo záloha Kartiček.")
            }

            Section {
                ForEach(exports) { file in
                    ShareLink(item: file.url) {
                        Label(file.title, systemImage: file.systemImage)
                    }
                }
                .kartickyRow()
            } header: {
                Ornament("Export")
            } footer: {
                Text("Záloha obsahuje sbírku, Chci i balíčky. Obnova ze zálohy nic nesmaže, jen doplní.")
            }
            Section {
                Text("Data o kartách: Scryfall").font(.footnote).foregroundStyle(Color.kartickyMuted)
                    .kartickyClearRow()
            }
        }
        .kartickyList()
        .kartickyNavigationTitle("Import a export")
        .fileImporter(
            isPresented: $picking,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .json, .data]
        ) { result in
            switch result {
            case .success(let url): Task { await read(url) }
            case .failure(let error): phase = .failed(error.localizedDescription)
            }
        }
        .task(id: model.library) { exports = makeExports(model.library) }
    }

    @ViewBuilder private var phaseView: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .loading(let text):
            HStack(spacing: 10) {
                ProgressView()
                Text(text).foregroundStyle(Color.kartickyMuted)
            }
        case .preview(let preview):
            previewRows(preview)
        case .backup(let backup):
            VStack(alignment: .leading, spacing: 6) {
                Text("Záloha Kartiček").font(.headline)
                Text(verbatim: "\(cardCount(totalCards(backup.collection))) ve sbírce · "
                    + "\(totalCards(backup.wishlist)) v Chci · \(backup.decks.count) balíčků")
                    .font(.subheadline).foregroundStyle(Color.kartickyMuted)
            }
            Button("Obnovit ze zálohy") {
                model.restore(backup)
                phase = .done(String(localized: "Záloha je obnovená."))
            }
            .buttonStyle(GoldButtonStyle())
        case .done(let text):
            Label(text, systemImage: "checkmark.seal.fill").foregroundStyle(Color.kartickyPositive)
        case .failed(let text):
            Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.kartickyWarning)
        }
    }

    @ViewBuilder private func previewRows(_ preview: ImportPreview) -> some View {
        let found = preview.matches.filter { $0.card != nil }
        let missing = preview.matches.filter { $0.card == nil }
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(preview.source.label) · \(cardCount(found.reduce(0) { $0 + $1.row.quantity }))")
                .font(.headline)
            if !missing.isEmpty {
                Text("Nenašlo se \(missing.count): \(missing.prefix(5).map(\.row.name).joined(separator: ", "))")
                    .font(.subheadline).foregroundStyle(Color.kartickyWarning)
            }
            if !preview.skipped.isEmpty {
                Text("Přeskočeno řádků: \(preview.skipped.count) (např. řádek \(preview.skipped[0].line): \(preview.skipped[0].reason))")
                    .font(.footnote).foregroundStyle(Color.kartickyMuted)
            }
        }
        Picker("Kam", selection: $target) {
            Text("Do sbírky").tag(LibraryList.collection)
            Text("Do Chci").tag(LibraryList.wishlist)
        }
        .pickerStyle(.segmented)
        ForEach(found.prefix(30), id: \.row.line) { match in
            if let card = match.card {
                HStack(spacing: 10) {
                    CardImage(CardSummary(entry: CardEntry(
                        key: card.id, card: card, quantity: match.row.quantity, finish: match.row.finish, addedAt: nil
                    ))).frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.printedName ?? card.name).lineLimit(1)
                        Text(verbatim: "\(match.row.quantity)× · \(card.set.uppercased()) \(card.collectorNumber)"
                             + (match.row.finish == .foil ? " · foil" : "") + (card.lang != "en" ? " · \(card.lang.uppercased())" : ""))
                            .font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        if found.count > 30 {
            Text("a dalších \(found.count - 30)").font(.footnote).foregroundStyle(Color.kartickyMuted)
        }
        Button("Přidat \(cardCount(found.reduce(0) { $0 + $1.row.quantity }))") {
            model.applyImport(found, to: target)
            phase = .done(String(localized: "Hotovo, karty jsou uložené."))
        }
        .buttonStyle(GoldButtonStyle())
        .disabled(found.isEmpty)
    }

    // MARK: - Import

    private func read(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            phase = .failed(String(localized: "Soubor nejde otevřít."))
            return
        }
        // Záloha Kartiček: JSON s „collection“.
        if let value = try? JSONDecoder().decode(JSONValue.self, from: data), value["collection"] != nil {
            phase = .backup(normalizeLibrary(value))
            return
        }
        // CSV z Excelu bývá ve Windows-1250, starší exporty v Latin-1; Latin-1 přečte jakékoli bajty.
        let text = String(bytes: data, encoding: .utf8)
            ?? String(bytes: data, encoding: .windowsCP1250)
            ?? String(bytes: data, encoding: .isoLatin1)
            ?? ""
        do {
            let parsed = try parseCollectionCSV(text)
            phase = .loading(String(localized: "Hledám \(parsed.rows.count) karet na Scryfallu…"))
            phase = .preview(try await lookUp(parsed))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Hromadně podle id / edice + čísla / jména, pak cizí jazyky po jednom (Scryfall podle čísla vrací angličtinu).
    private func lookUp(_ parsed: CSVImport) async throws -> ImportPreview {
        let client = ScryfallClient.shared
        var identifiers: [CardIdentifier] = []
        for row in parsed.rows where !identifiers.contains(row.identifier) { identifiers.append(row.identifier) }
        let (found, _) = try await client.collection(identifiers)
        var matches = matchImport(parsed.rows, found)
        // Co se podle edice a čísla nenašlo (překlep v čísle), zkusíme ještě podle jména.
        let retry = matches.filter { $0.card == nil && !$0.row.name.isEmpty && $0.row.scryfallId == nil }
        if !retry.isEmpty {
            var names: [CardIdentifier] = []
            for match in retry where !names.contains(.name(match.row.name)) { names.append(.name(match.row.name)) }
            let (more, _) = try await client.collection(names)
            let rematched = matchImport(retry.map(\.row), more)
            for match in rematched {
                if let index = matches.firstIndex(where: { $0.row.line == match.row.line }) { matches[index] = match }
            }
        }
        var cache: [String: CardPrinting] = [:]
        for index in matches.indices where needsLanguageLookup(matches[index]) {
            guard let card = matches[index].card, let lang = matches[index].row.lang else { continue }
            let key = "\(card.set)|\(card.collectorNumber)|\(lang)"
            if cache[key] == nil, let localized = try? await client.card(set: card.set, number: card.collectorNumber, lang: lang) {
                cache[key] = localized
            }
            if let localized = cache[key] { matches[index].card = localized }
        }
        return ImportPreview(source: parsed.source, matches: matches, skipped: parsed.skipped)
    }
}

struct ImportPreview {
    var source: CSVSource
    var matches: [ImportMatch]
    var skipped: [SkippedRow]
}

// MARK: - Export

struct ExportFile: Identifiable {
    var title: LocalizedStringKey
    var systemImage: String
    var url: URL
    var id: URL { url }
}

/// Soubory k exportu v dočasné složce (sdílí se přes ShareLink).
@MainActor func makeExports(_ library: Library) -> [ExportFile] {
    let folder = FileManager.default.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let day = String(Date.now.ISO8601Format().prefix(10))
    var files: [ExportFile] = []
    func write(_ data: Data, _ name: String, _ title: LocalizedStringKey, _ image: String) {
        let url = folder.appending(path: name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        files.append(ExportFile(title: title, systemImage: image, url: url))
    }
    write(Data(exportCollectionCSV(library.collection, format: .manabox).utf8),
          "karticky-sbirka-manabox-\(day).csv", "Sbírka pro ManaBox (CSV)", "tablecells")
    write(Data(exportCollectionCSV(library.collection, format: .moxfield).utf8),
          "karticky-sbirka-moxfield-\(day).csv", "Sbírka pro Moxfield (CSV)", "tablecells")
    if !library.wishlist.isEmpty {
        write(Data(exportCollectionCSV(library.wishlist, format: .moxfield).utf8),
              "karticky-chci-\(day).csv", "Chci (CSV)", "star")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    if let data = try? encoder.encode(library) {
        write(data, "karticky-zaloha-\(day).json", "Celá záloha (JSON)", "externaldrive")
    }
    return files
}

#if DEBUG
#Preview("Import a export") { NavigationStack { ImportExportScreen() }.environment(AppModel.preview()) }
#endif
