import KartickyCore
import KartickyUI
import SwiftUI

// Hledání karet: pole na obrazovkách bez navigační lišty a společné kousky listů, které hledají
// ve Scryfallu (Přidat kartu do Sbírky a do balíčku).

/// Pole hledání ve stylu Kartiček (pergamen se zlatým okrajem), s křížkem na smazání.
struct KartickySearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringKey
    var focused: FocusState<Bool>.Binding
    /// Hledat na klávesnici.
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.kartickyMuted)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .focused(focused)
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button("Smazat hledání", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Color.kartickyMuted)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.kartickySurfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
        .searchFieldDone(focused: focused)
    }
}

/// Výsledky hledání ve Scryfallu. Dotaz počká, až se dopíše, a zrušené hledání stav nemění.
@MainActor @Observable
final class ScryfallSearch {
    enum State: Equatable {
        case idle, searching, done, failed(String)
    }

    private(set) var results: [CardPrinting] = []
    private(set) var state = State.idle

    /// `text` je to, co je napsané; `query` celý dotaz (třeba s omezením na barvy velitele).
    func run(_ text: String, query: String? = nil) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            state = .idle
            return
        }
        // Počkat, až se dopíše (Scryfall nechce dotaz na každé písmeno).
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        state = .searching
        do {
            let found = try await ScryfallClient.shared.search(query ?? text, unique: .cards)
            guard !Task.isCancelled else { return }
            results = found
            state = .done
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}

/// Řádky seznamu s výsledky hledání. `idle` je vidět, dokud není nic napsané.
struct ScryfallSearchRows<Row: View, Idle: View>: View {
    let search: ScryfallSearch
    let query: String
    var progressTitle: LocalizedStringKey?
    let retry: @MainActor () async -> Void
    @ViewBuilder let row: @MainActor (CardPrinting) -> Row
    @ViewBuilder let idle: @MainActor () -> Idle

    var body: some View {
        switch search.state {
        case .idle:
            idle()
        case .searching where search.results.isEmpty:
            Group {
                if let progressTitle { ProgressView(progressTitle) } else { ProgressView() }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        case .failed(let message):
            ContentUnavailableView {
                Label("Hledání se nepovedlo", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Zkusit znovu") { Task { await retry() } }.buttonStyle(.gold)
            }
            .listRowBackground(Color.clear)
        case .done where search.results.isEmpty:
            ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
        default:
            ForEach(search.results, id: \.id) { card in
                row(card).listRowBackground(Color.clear)
            }
            ScryfallCredit().listRowBackground(Color.clear)
        }
    }
}

/// Zdroj dat o kartách na konci obrazovky.
struct ScryfallCredit: View {
    var body: some View {
        Text("Data o kartách: Scryfall")
            .font(.footnote)
            .foregroundStyle(Color.kartickyMuted)
            .frame(maxWidth: .infinity)
    }
}

/// Máš kartu ve sbírce, nebo ji aspoň chceš (řádky doporučených karet).
struct OwnershipLabel: View {
    let owned: Bool
    let wished: Bool

    var body: some View {
        if owned {
            Label("Máš", systemImage: "checkmark.circle.fill").foregroundStyle(Color.kartickyPositive)
        } else if wished {
            Label("V Chci", systemImage: "star.fill").foregroundStyle(Color.kartickyAccent)
        }
    }
}
