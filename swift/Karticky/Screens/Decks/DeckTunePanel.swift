import KartickyCore
import KartickyUI
import SwiftUI

/// Tune: vezme nejhranější doporučení k veliteli z EDHREC, která v balíčku nejsou, a každé zkusí místo karty, která chybí nejmíň,
/// na stejných hrách jako původní balíček. Ukáže, které výměny přidají výhry.
struct DeckTunePanel: View {
    let deck: Deck
    /// Výsledek pro testy a náhledy; jinak se spočítá po ťuknutí.
    var precomputed: TuneReport?
    @Environment(AppModel.self) private var model
    @State private var report: TuneReport?
    @State private var state = TuneState.idle

    static let candidateCount = 10
    nonisolated static let games = 200

    private enum TuneState: Equatable {
        case idle, loading, simulating(Int), unknown, failed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tune")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            Text("""
                Najde kartu, která balíčku chybí nejmíň, zkusí místo ní nejhranější doporučení k veliteli a každou výměnu odehraje \
                na stejných hrách proti preconům.
                """)
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
            if let shown = precomputed ?? report {
                results(shown)
            }
            status
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel()
        .onChange(of: deck) {
            report = nil
            state = .idle
        }
    }

    @ViewBuilder
    private var status: some View {
        switch state {
        case .idle:
            if precomputed == nil {
                Button(report == nil ? "Vyzkoušet výměny" : "Zkusit znovu") { Task { await run() } }
                    .buttonStyle(.kartickyQuiet)
            }
        case .loading:
            progress(Text("Načítám doporučení z EDHREC…"))
        case .simulating(let count):
            progress(Text(verbatim: "Simuluji \(count) výměn po \(Self.games) hrách, chvíli to trvá…"))
        case .unknown:
            message("EDHREC pro tohohle velitele nemá doporučení, takže není co zkoušet.")
            retry
        case .failed:
            message("Doporučení se nepodařilo stáhnout. Zkontroluj internet.")
            retry
        }
    }

    private var retry: some View {
        Button("Zkusit znovu") { Task { await run() } }.buttonStyle(.kartickyQuiet)
    }

    private func progress(_ text: Text) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            text.font(.footnote).foregroundStyle(Color.kartickyMuted)
        }
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).fixedSize(horizontal: false, vertical: true)
    }

    private func results(_ report: TuneReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Původní balíček vyhrál \(percent(report.baselineWinRate)) z \(report.games) her.")
                .font(.footnote)
            ForEach(report.swaps) { swap in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: swap.add).font(.subheadline.weight(.semibold))
                        Text(verbatim: "místo \(swap.cut)").font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(verbatim: signed(swap.delta))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(color(swap))
                        Text(swap.isClear ? "jasný rozdíl" : "v rámci šumu")
                            .font(.caption).foregroundStyle(Color.kartickyMuted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text("Číslo je změna podílu výher v procentních bodech. Malé rozdíly jsou náhoda, věř jen těm označeným jako jasný rozdíl.")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func color(_ swap: TuneSwap) -> Color {
        guard swap.isClear else { return Color.kartickyMuted }
        return swap.delta > 0 ? Color.kartickyPositive : Color.kartickyAccent
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    private func signed(_ value: Double) -> String {
        let points = (value * 100).rounded()
        return (points > 0 ? "+" : "") + points.formatted(.number.precision(.fractionLength(0))) + " %"
    }

    private func run() async {
        state = .loading
        let deck = deck
        do {
            guard let page = try await EdhrecClient.shared.page(commanders: deck.commander.map(\.card.name)) else {
                state = .unknown
                return
            }
            let collection = model.library.collection
            let recommended = edhrecRecommendations(page, deck: deck, collection: collection).flatMap(\.cards)
            var seen = Set<String>()
            let ranked = recommended.filter { seen.insert($0.name).inserted }
                .sorted { ($0.inclusion ?? 0) > ($1.inclusion ?? 0) }
            var candidates: [CardPrinting] = []
            for pick in ranked where candidates.count < Self.candidateCount {
                let mine = collection.first { ownsCard(named: pick.name, in: [$0]) }?.card
                var card = mine
                if card == nil { card = try await ScryfallClient.shared.card(id: pick.id) }
                guard let card else { continue }
                // Země se zkouší jinak (místo základní země) a doporučení jich je hodně; Tune zkouší kouzla.
                if !card.typeLine.contains("Land") { candidates.append(card) }
            }
            guard !candidates.isEmpty else {
                state = .unknown
                return
            }
            state = .simulating(candidates.count)
            let picked = candidates
            report = await Task.detached(priority: .utility) { tuneDeck(deck, candidates: picked, games: Self.games) }.value
            state = .idle
        } catch {
            state = .failed
        }
    }
}

#if DEBUG
extension TuneReport {
    /// Ukázkový výsledek pro náhledy a snapshoty.
    static var preview: TuneReport {
        TuneReport(games: 200, baselineWins: 56, swaps: [
            TuneSwap(cut: "Hedron Archive", add: "Smothering Tithe", games: 200, wins: 71, gained: 22, lost: 7),
            TuneSwap(cut: "Hedron Archive", add: "Rhystic Study", games: 200, wins: 64, gained: 17, lost: 9),
            TuneSwap(cut: "Hedron Archive", add: "Swords to Plowshares", games: 200, wins: 57, gained: 9, lost: 8),
            TuneSwap(cut: "Hedron Archive", add: "Farseek", games: 200, wins: 49, gained: 5, lost: 12)
        ])
    }
}

#Preview {
    ScrollView { DeckTunePanel(deck: Library.sample.decks[0], precomputed: .preview).padding() }
        .environment(AppModel.preview())
}
#endif
