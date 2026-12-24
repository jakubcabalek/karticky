import KartickyCore
import KartickyUI
import PhotosUI
import SwiftUI
import UIKit

/// „Vyfotit stůl“ ve výpočtu boje: fotka celého stolu (nebo fotka z Fotek) se rozpozná na karty,
/// každá se svou stranou (moje dole, soupeřovy nahoře) a tapnutím, a vyplní stůl. Opravit jde
/// ťuknutím na kartu (přesunout k soupeři, tapnout, žetony, odebrat). Země se vynechají.
struct TablePhotoButton: View {
    @Binding var board: CombatBoard
    let firstId: () -> Int
    let done: (String) -> Void
    /// Otevřít fotoaparát hned po zobrazení (z rozcestníku „Vyfotit boj“), jen jednou.
    var opensCamera = false

    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var choosing = false
    @State private var reading = false
    @State private var openedCamera = false

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Vyfotit stůl", systemImage: "camera") { camera = true }
            }
            Button("Vybrat z Fotek", systemImage: "photo") { choosing = true }
        } label: {
            if reading {
                HStack(spacing: 8) {
                    ProgressView().tint(Color.kartickyAccent)
                    Text("Čtu karty na stole…")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Label("Stůl z fotky", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .disabled(reading)
        .onAppear {
            guard opensCamera, !openedCamera else { return }
            openedCamera = true
            if UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true } else { choosing = true }
        }
        .photosPicker(isPresented: $choosing, selection: $item, matching: .images, preferredItemEncoding: .current)
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self) else { return }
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
        let photo = await Task.detached(priority: .userInitiated) { TablePhotoReader.read(data, index: artwork) }.value
        var found: [(card: TablePhotoCardMatch, printing: CardPrinting)] = []
        var missed = 0
        for card in photo.cards {
            guard let printing = await identify(card) else {
                // Proužek za kartou je jen pokus o zastrčenou auru: nepřečtený se nepočítá.
                if card.tuckedUnder == nil { missed += 1 }
                continue
            }
            guard matters(inCombat: printing) else { continue }
            let attachable = printing.typeLine.contains("Aura") || printing.typeLine.contains("Equipment")
            if card.tuckedUnder != nil, !attachable { continue }
            found.append((TablePhotoCardMatch(card: card), printing))
        }
        var nextId = firstId()
        var pieceOfRectangle: [Int: Int] = [:]
        var pieces: [CombatBoard.Piece] = []
        for entry in found {
            pieceOfRectangle[entry.card.index] = nextId
            pieces.append(.init(id: nextId, card: entry.printing, controller: entry.card.seat, tapped: entry.card.tapped))
            nextId += 1
        }
        // Aury a vybavení: na nejbližší bytost téže strany.
        let creatures = found.filter { $0.printing.typeLine.contains("Creature") }.map { (index: $0.card.index, seat: $0.card.seat) }
        for (position, entry) in found.enumerated() {
            let type = entry.printing.typeLine
            guard !type.contains("Creature"), type.contains("Aura") || type.contains("Equipment") else { continue }
            // Zastrčená pod bytostí: leží na ní; jinak na nejbližší bytosti téže strany.
            if let under = entry.card.tuckedUnder, let host = pieceOfRectangle[under],
               found.contains(where: { $0.card.index == under && $0.printing.typeLine.contains("Creature") }) {
                pieces[position].attachedTo = host
                pieces[position].tapped = false
                continue
            }
            guard let host = nearestHost(
                    of: entry.card.index, seat: entry.card.seat, creatures: creatures,
                    rectangles: photo.rectangles, imageAspect: photo.aspect
                  ) else { continue }
            pieces[position].attachedTo = pieceOfRectangle[host]
            pieces[position].tapped = false
        }
        board.pieces = pieces
        let mine = pieces.filter { $0.controller == 0 }.count
        done(tablePhotoSummary(mine: mine, theirs: pieces.count - mine, missed: missed))
    }

    /// Karta podle ilustrace a textu; když se nenajde, zkusí text karty otočené vzhůru nohama.
    private func identify(_ card: TablePhotoReader.Card) async -> CardPrinting? {
        let first = await identifyScan(lines: card.lines, art: card.art, lookup: .scryfall)
        if first.status != .notFound, let printing = first.printing { return printing }
        guard !card.flipped.isEmpty else { return nil }
        let turned = await identifyScan(lines: card.flipped, lookup: .scryfall)
        return turned.status != .notFound ? turned.printing : nil
    }
}

/// Strana, tapnutí a obdélník rozpoznané karty.
private struct TablePhotoCardMatch {
    let index: Int
    let seat: Int
    let tapped: Bool
    let tuckedUnder: Int?

    init(card: TablePhotoReader.Card) {
        index = card.index
        seat = card.seat
        tapped = card.tapped
        tuckedUnder = card.tuckedUnder
    }
}

/// Fotoaparát systému (jedna fotka), výsledek jako JPEG.
struct CameraCapture: UIViewControllerRepresentable {
    let finish: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (Data?) -> Void

        init(finish: @escaping (Data?) -> Void) { self.finish = finish }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            finish(image?.jpegData(compressionQuality: 0.9))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
    }
}
