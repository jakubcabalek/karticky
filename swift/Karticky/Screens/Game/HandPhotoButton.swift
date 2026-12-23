import KartickyCore
import KartickyUI
import PhotosUI
import SwiftUI
import UIKit

/// „Ruka z fotky“ v Najdi výhru: karty rozložené vedle sebe se přečtou stejně jako fotky ve skeneru
/// (`CardImageReader.cards`) a přidají se do ruky. Nepřečtené jdou doplnit ručně.
struct HandPhotoButton: View {
    /// Přečtené karty a kolik se jich přečíst nepovedlo.
    let done: ([CardPrinting], Int) -> Void

    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var choosing = false
    @State private var reading = false

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Vyfotit ruku", systemImage: "camera") { camera = true }
            }
            Button("Vybrat z Fotek", systemImage: "photo") { choosing = true }
        } label: {
            if reading {
                HStack(spacing: 8) {
                    ProgressView().tint(Color.kartickyAccent)
                    Text("Čtu karty z ruky…")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Label("Ruka z fotky", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .disabled(reading)
        .photosPicker(isPresented: $choosing, selection: $item, matching: .images, preferredItemEncoding: .current)
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self) else {
                    done([], 1)
                    return
                }
                await read(data)
            }
        }
        .fullScreenCover(isPresented: $camera) {
            CameraCapture { data in
                camera = false
                if let data { Task { await read(data) } }
            }
            .ignoresSafeArea()
        }
    }

    private func read(_ data: Data) async {
        reading = true
        defer { reading = false }
        let artwork = await ArtIndexStore.shared.load()
        let frames = await Task.detached(priority: .userInitiated) { CardImageReader.cards(inPhoto: data, index: artwork) }.value
        var cards: [CardPrinting] = []
        for frame in frames {
            let result = await identifyScan(lines: frame.lines, art: frame.art, lookup: .scryfall)
            if result.status != .notFound, let printing = result.printing { cards.append(printing) }
        }
        done(cards, max(frames.count, 1) - cards.count)
    }
}
