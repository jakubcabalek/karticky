import KartickyCore
import KartickyUI
import SwiftUI

/// Druhá polovina Statistik: vývoj v čase (grafy), velitelé, barvy many, velikost stolu,
/// souboje balíčků a meta party. Každá sekce se ukáže, až má z čeho počítat.
struct StatsBreakdowns: View {
    let playerKey: String
    let matches: [MatchRecord]
    /// Kolik velitelů party ukázat (meta), když jsou ve hrách i kamarádi.
    var showsMeta = true

    var body: some View {
        let trend = winRateTrend(playerKey: playerKey, matches: matches)
        let months = monthlyResults(playerKey: playerKey, matches: matches)
        let commanders = commanderResults(playerKey: playerKey, matches: matches)
        let colors = colorResults(playerKey: playerKey, matches: matches)
        let sizes = tableSizeResults(playerKey: playerKey, matches: matches)
        let matchups = deckMatchups(playerKey: playerKey, matches: matches)
        let meta = metaCommanders(matches)
        VStack(alignment: .leading, spacing: 18) {
            if trend.count >= 3 {
                section("Vývoj") {
                    WinTrendChart(points: trend)
                        .padding(12)
                        .gildedPanel(cornerRadius: 14)
                    Text("Zlatě výhry z posledních 10 her, čárkovaně průměr u stolu.")
                        .font(.footnote).foregroundStyle(Color.kartickyMuted)
                }
            }
            if months.count >= 2 {
                section("Po měsících") {
                    MonthlyChart(months: Array(months.suffix(12)))
                        .padding(12)
                        .gildedPanel(cornerRadius: 14)
                }
            }
            if !commanders.isEmpty {
                section("Velitelé") {
                    ForEach(commanders.prefix(8)) { GroupResultRow(group: $0) }
                }
            }
            if !colors.isEmpty {
                section("Barvy many") {
                    ColorResultsStrip(groups: colors)
                }
            }
            if sizes.count >= 2 {
                section("Velikost stolu") {
                    ForEach(sizes) { GroupResultRow(group: $0, showsColors: false) }
                }
            }
            if !matchups.isEmpty {
                section("Proti balíčkům") {
                    ForEach(matchups.prefix(6)) { MatchupRow(matchup: $0) }
                }
            }
            if showsMeta, meta.count >= 2 {
                section("Meta party") {
                    ForEach(meta.prefix(6)) { GroupResultRow(group: $0) }
                    Text("Všichni velitelé ze všech her party: kolikrát se hráli a jak často vyhráli.")
                        .font(.footnote).foregroundStyle(Color.kartickyMuted)
                }
            }
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Ornament(title)
            content()
        }
    }
}

/// Výsledky balíčku v jeho detailu: vývoj a souboje proti balíčkům soupeřů.
struct DeckMatchHistory: View {
    let playerKey: String
    let deckKey: String
    let matches: [MatchRecord]

    var body: some View {
        let trend = winRateTrend(playerKey: playerKey, deckKey: deckKey, matches: matches)
        let matchups = deckMatchups(playerKey: playerKey, deckKey: deckKey, matches: matches)
        VStack(alignment: .leading, spacing: 8) {
            if trend.count >= 3 {
                WinTrendChart(points: trend)
                    .padding(12)
                    .gildedPanel(cornerRadius: 14)
            }
            if !matchups.isEmpty {
                Text("Proti balíčkům").font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyLore)
                ForEach(matchups.prefix(5)) { MatchupRow(matchup: $0) }
            }
        }
    }
}
