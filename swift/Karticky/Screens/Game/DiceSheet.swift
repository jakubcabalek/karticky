import KartickyCore
import KartickyUI
import SwiftUI

/// Kostky ke stolu: k4 až k100 (víc kostek naráz se součtem), mince a planární kostka.
/// Hod se chvíli „kutálí“ (čísla probliknou), pak se ustálí; poslední hody zůstanou v seznamu.
struct DiceSheet: View {
    let random: @Sendable () -> Double

    @State private var sides = 20
    @State private var count = 1
    @State private var results: [Int] = []
    @State private var rolling = false
    @State private var coin: CoinSide?
    @State private var coinTurns = 0.0
    @State private var planar: PlanarDieFace?
    @State private var log: [String] = []
    @Environment(\.dismiss) private var dismiss

    static let dice = [4, 6, 8, 10, 12, 20, 100]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ScreenHeader("Kostky", lore: "Ať rozhodne osud", compact: true)
                    diceSection
                    HStack(alignment: .top, spacing: 12) {
                        coinSection
                        planarSection
                    }
                    if !log.isEmpty { logSection }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .kartickyScreenBackground()
            .kartickyNavigationTitle("Kostky")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.impact(weight: .medium), trigger: results)
        .sensoryFeedback(.impact(weight: .light), trigger: coinTurns)
    }

    // MARK: - Kostky

    private var diceSection: some View {
        GildedPanel(double: true) {
            VStack(spacing: 14) {
                // Mřížka místo vodorovného posunu: všech sedm kostek je vidět najednou
                // (v řadě se k20 ořízla o okraj panelu a k100 nebyla vidět vůbec).
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 8) {
                    ForEach(Self.dice, id: \.self) { die in
                        KartickyChip(
                            Text(verbatim: "k\(die)"), selected: die == sides,
                            leading: { EmptyView() }, badge: { EmptyView() }
                        )
                            .onTapGesture { sides = die }
                            .accessibilityAddTraits(.isButton)
                    }
                }
                Stepper(value: $count, in: 1...6) {
                    Text("Počet kostek: \(count)").font(.subheadline.weight(.semibold))
                }
                resultView
                Button { Task { await roll() } } label: {
                    Label(count == 1 ? "Hodit k\(sides)" : "Hodit \(count)k\(sides)", systemImage: "dice.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(rolling)
            }
        }
    }

    private var resultView: some View {
        VStack(spacing: 4) {
            if results.isEmpty {
                Text("Ťukni na Hodit")
                    .font(.lore(20))
                    .foregroundStyle(Color.kartickyLore)
                    .frame(minHeight: 72)
            } else {
                HStack(spacing: 14) {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, value in
                        Text(verbatim: "\(value)")
                            .font(.cinzel(results.count > 3 ? 34 : 56, relativeTo: .largeTitle))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(value)))
                            .foregroundStyle(highlight(value))
                    }
                }
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .frame(minHeight: 72)
                if results.count > 1 && !rolling {
                    Text("Součet \(results.reduce(0, +))").font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyPrice)
                }
            }
        }
        .animation(.snappy(duration: 0.12), value: results)
        .accessibilityElement(children: .combine)
    }

    /// Nejvyšší hodnota zlatě, jednička červeně.
    private func highlight(_ value: Int) -> Color {
        guard !rolling else { return .kartickyHeading }
        if value == sides { return .kartickyPrice }
        if value == 1 { return Color(light: 0xA0301C, dark: 0xF08060) }
        return .kartickyHeading
    }

    private func roll() async {
        rolling = true
        for frame in 0..<9 {
            results = (0..<count).map { _ in rollDie(sides, random: random) }
            try? await Task.sleep(for: .milliseconds(40 + frame * 15))
        }
        results = (0..<count).map { _ in rollDie(sides, random: random) }
        rolling = false
        let text = results.map(String.init).joined(separator: " + ")
        record(count == 1 ? "k\(sides): \(text)" : "\(count)k\(sides): \(text) = \(results.reduce(0, +))")
    }

    // MARK: - Mince a planární kostka

    private var coinSection: some View {
        GildedPanel {
            VStack(spacing: 10) {
                Ornament("Mince")
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0xF6DDA0), Color(hex: 0xC9923F), Color(hex: 0x7A5320)],
                        center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 60
                    ))
                    .overlay(Circle().strokeBorder(Color(hex: 0x7A5320), lineWidth: 3).padding(4))
                    .overlay {
                        Text(verbatim: coin?.rawValue ?? "?")
                            .font(.cinzelFixed(16))
                            .foregroundStyle(Color(hex: 0x241708))
                    }
                    .frame(width: 84, height: 84)
                    .rotation3DEffect(.degrees(coinTurns * 180), axis: (x: 1, y: 0, z: 0))
                Button("Hodit mincí") { flip() }
                    .buttonStyle(GoldButtonStyle(cornerRadius: 14, horizontalPadding: 12))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func flip() {
        let side = flipCoin(random: random)
        // Šest půlotáček: mince se roztočí a dopadne zase lícem nahoru s novým nápisem.
        withAnimation(.easeOut(duration: 0.9)) { coinTurns += 6 }
        coin = side
        record("Mince: \(side.rawValue)")
    }

    private var planarSection: some View {
        GildedPanel {
            VStack(spacing: 10) {
                Ornament("Planechase")
                Image(systemName: planarSymbol)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(height: 84)
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: planar?.label ?? "Planární kostka")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Button("Hodit") { rollPlanar() }
                    .buttonStyle(GoldButtonStyle(cornerRadius: 14, horizontalPadding: 12))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var planarSymbol: String {
        switch planar {
        case .planeswalk: "circle.hexagongrid.fill"
        case .chaos: "tornado"
        case .blank: "circle.dashed"
        case nil: "die.face.6"
        }
    }

    private func rollPlanar() {
        let face = rollPlanarDie(random: random)
        withAnimation(.snappy) { planar = face }
        record("Planární kostka: \(face.label)")
    }

    // MARK: - Historie hodů

    private func record(_ text: String) {
        log.insert(text, at: 0)
        if log.count > 8 { log.removeLast() }
    }

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Ornament("Poslední hody")
            ForEach(Array(log.enumerated()), id: \.offset) { index, line in
                Text(verbatim: line)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(index == 0 ? Color.kartickyHeading : Color.kartickyMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview { Color.black.sheet(isPresented: .constant(true)) { DiceSheet(random: { 0.42 }) } }
#endif
