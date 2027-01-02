import KartickyCore
import KartickyUI
import SwiftUI

/// Film dohrané hry: přehraje se sám, jde pustit znovu a poslat jako video.
struct GameFilmScreen: View {
    let film: GameFilm
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()
    @State private var ended = false
    @State private var winnerCard: UIImage?
    @State private var export: Task<Void, Never>?
    @State private var progress = 0.0
    @State private var video: FilmVideo?
    @State private var failed = false

    private struct FilmVideo: Identifiable {
        let id = UUID()
        let url: URL
    }

    private var script: FilmScript { FilmScript(film) }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Zavřít film")
                Spacer()
                Button { replay() } label: {
                    Label("Znovu", systemImage: "arrow.counterclockwise").font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .disabled(export != nil)
            }
            .buttonStyle(.plain)
            player
            // Na iPadu by se tlačítko roztáhlo přes celý displej.
            shareButton.frame(maxWidth: 560)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task {
            if let url = film.winner.commanderImage.flatMap(URL.init(string:)) { winnerCard = await CardImageCache.shared.image(for: url) }
        }
        .task(id: startedAt) {
            try? await Task.sleep(for: .seconds(script.duration))
            if !Task.isCancelled { ended = true }
        }
        // S omezeným pohybem rovnou závěr, film jde pustit přes Znovu.
        .onAppear { if reduceMotion { ended = true } }
        .onDisappear { export?.cancel() }
        .sheet(item: $video) { ShareSheet(url: $0.url) }
        .alert("Video se nepodařilo vytvořit", isPresented: $failed) { Button("OK") {} } message: { Text("Zkus to prosím znovu.") }
    }

    private var player: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / GameFilmFrame.size.width, proxy.size.height / GameFilmFrame.size.height)
            // Při výrobě videa film stojí na závěru, ať se nekreslí dvakrát najednou.
            TimelineView(.animation(paused: ended || export != nil)) { context in
                let seconds = ended || export != nil ? script.duration : context.date.timeIntervalSince(startedAt)
                GameFilmFrame(film: film, script: script, seconds: seconds, winnerCard: winnerCard)
            }
            .scaleEffect(scale)
            .frame(width: GameFilmFrame.size.width * scale, height: GameFilmFrame.size.height * scale)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    /// Film slovy pro VoiceOver.
    private var spoken: String {
        ([film.headline, film.winner.name] + film.moments.map { "\(film.title($0)), \(film.detail($0))" }).joined(separator: ". ")
    }

    @ViewBuilder private var shareButton: some View {
        if export == nil {
            Button { makeVideo() } label: {
                Label("Poslat video", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.gold)
        } else {
            HStack(spacing: 14) {
                ProgressView(value: progress) { Text("Připravuji video…").font(.footnote) }
                Button("Zrušit") { export?.cancel() }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .frame(minHeight: 48)
        }
    }

    private func replay() {
        ended = false
        startedAt = Date()
    }

    private func makeVideo() {
        progress = 0
        export = Task {
            defer { export = nil }
            do {
                video = FilmVideo(url: try await GameFilmExporter.export(film, winnerCard: winnerCard) { progress = $0 })
            } catch is CancellationError {
                return
            } catch {
                failed = true
            }
        }
    }
}

/// Systémové sdílení (Zprávy, WhatsApp, Uložit video …).
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Film k otevření přes celou obrazovku.
struct OpenFilm: Identifiable {
    let id: String
    let film: GameFilm

    init?(_ log: GameLog?) {
        guard let log, let film = GameFilm(log) else { return nil }
        id = log.game.matchId
        self.film = film
    }
}

#if DEBUG
#Preview { if let film = GameFilm(.preview) { GameFilmScreen(film: film) } }
#endif
