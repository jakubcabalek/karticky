import KartickyCore
import KartickyUI
import PhotosUI
import SwiftUI

/// „Vybrat z fotek“ ve skeneru: vybrané fotky (i víc karet na jedné) projdou stejným rozpoznáním jako
/// kamera a karty se uloží na stejné místo.
/// Výběr fotek běží mimo aplikaci (PhotosPicker), přístup k celé knihovně Fotek není potřeba.
struct PhotoScan: ViewModifier {
    let scan: ScanController
    @Binding var isPresented: Bool
    /// Kolikátá fotka se čte; `nil` = nečte se nic.
    @Binding var progress: PhotoScanProgress?
    @State private var selection: [PhotosPickerItem] = []
    @State private var finished = 0

    func body(content: Content) -> some View {
        content
            .photosPicker(
                isPresented: $isPresented, selection: $selection, maxSelectionCount: 20, matching: .images,
                preferredItemEncoding: .current
            )
            .sensoryFeedback(.success, trigger: finished)
            // Kamera mezitím nic nečte.
            .onChange(of: isPresented) { _, open in scan.paused = open || progress != nil }
            .onChange(of: selection) { _, items in
                guard !items.isEmpty else { return }
                Task { await read(items) }
            }
    }

    private func read(_ items: [PhotosPickerItem]) async {
        scan.paused = true
        progress = PhotoScanProgress(current: 1, total: items.count)
        var added = 0, missed = 0
        let artwork = await ArtIndexStore.shared.load()
        for (index, item) in items.enumerated() {
            progress = PhotoScanProgress(current: index + 1, total: items.count)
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

struct PhotoScanProgress: Equatable {
    var current: Int
    var total: Int
}
