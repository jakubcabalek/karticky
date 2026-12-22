import KartickyCore
import KartickyUI
import PhotosUI
import SwiftUI

/// „Z fotek“ ve skeneru: vybrané fotky (i víc karet na jedné) projdou stejným rozpoznáním jako
/// kamera a karty jdou do téže dávky, takže pak následuje stejné „Hotovo, uložit balíček“.
/// Výběr fotek běží mimo aplikaci (PhotosPicker), přístup k celé knihovně Fotek není potřeba.
struct PhotoScanButton: View {
    let scan: ScanController
    /// Jen ikona (úzký displej, ať se vejde do řádku s cílem a foily).
    var iconOnly = false
    @State private var selection: [PhotosPickerItem] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var finished = 0

    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: 20, matching: .images, preferredItemEncoding: .current) {
            if let progress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(Color.kartickyAccent)
                    Text(verbatim: "Fotka \(min(progress.done + 1, progress.total))/\(progress.total)")
                }
            } else {
                Label("Z fotek", systemImage: "photo.on.rectangle")
                    .labelStyle(iconOnly ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
        }
        .buttonStyle(ScanChipStyle())
        .disabled(progress != nil)
        .accessibilityLabel(progressLabel)
        .accessibilityHint("Vybere fotky karet z Fotek a přečte z nich karty.")
        .sensoryFeedback(.success, trigger: finished)
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            Task { await read(items) }
        }
    }

    private var progressLabel: String {
        guard let progress else { return "Z fotek" }
        return "Čtu fotku \(min(progress.done + 1, progress.total)) z \(progress.total)"
    }

    private func read(_ items: [PhotosPickerItem]) async {
        scan.paused = true
        progress = (0, items.count)
        var added = 0, missed = 0
        let artwork = await ArtIndexStore.shared.load()
        for (index, item) in items.enumerated() {
            progress = (index, items.count)
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                missed += 1
                continue
            }
            let frames = await Task.detached(priority: .userInitiated) { CardImageReader.cards(inPhoto: data, index: artwork) }.value
            if frames.isEmpty {
                missed += 1
                continue
            }
            let result = await scan.addFromPhoto(frames)
            added += result.added
            missed += result.missed
        }
        progress = nil
        selection = []
        scan.paused = false
        scan.showHint(photoScanSummary(photos: items.count, added: added, missed: missed))
        finished += 1
    }
}

/// Styl popisku vybraný za běhu (jen ikona, nebo ikona s textem).
private struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView

    init<Style: LabelStyle>(_ style: Style) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
