import KartickyCore
import KartickyUI
import SwiftUI

/// Poslední (nebo vybraná) karta boosteru: obrázek, cena, šance a opravy (foil, jiná edice, vrátit).
struct BoosterCardPanel: View {
    let item: ScanItem
    let booster: BoosterOpeningModel
    let wanted: Bool
    @Environment(\.priceDisplay) private var priceDisplay
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                CardImage(url: item.card.imageNormal ?? item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                    .foilShine(item.finish == .foil)
                    .frame(width: 72)
                BoosterCardFacts(item: item, booster: booster, wanted: wanted, priceSize: 26)
                Spacer(minLength: 0)
            }
            BoosterCardFixes(item: item, booster: booster)
        }
    }
}

/// Jméno, cena a šance karty.
struct BoosterCardFacts: View {
    let item: ScanItem
    let booster: BoosterOpeningModel
    let wanted: Bool
    let priceSize: CGFloat
    @Environment(\.priceDisplay) private var priceDisplay

    var body: some View {
        let display = priceDisplay ?? PriceDisplay()
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: item.card.printedName ?? item.card.name)
                .font(.headline)
                .foregroundStyle(Color.kartickyHeading)
                .lineLimit(2)
            Text(verbatim: booster.price(item, display.currency).map(display.format) ?? String(localized: "bez ceny"))
                .font(.display(priceSize, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(
                    booster.reveal(item, display.currency) == .plain ? Color.kartickyHeading : Color.kartickyAccentBright
                )
            if let chance = booster.chanceText(item) {
                Text("šance \(chance)").font(.footnote).foregroundStyle(Color.kartickyMuted)
            }
            if wanted {
                Label("Máš ji v Chci", systemImage: "star.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.kartickyPositive)
            }
            if let reason = item.checkReason {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.kartickyWarning)
            }
        }
    }
}

/// Opravy karty. Foil kamera nepozná, proto je první.
struct BoosterCardFixes: View {
    let item: ScanItem
    let booster: BoosterOpeningModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button { booster.toggleFoil(item.id) } label: {
                Label("Foil", systemImage: item.finish == .foil ? "sparkles" : "circle.dashed")
            }
            .buttonStyle(ScanChipStyle(selected: item.finish == .foil))
            .accessibilityAddTraits(item.finish == .foil ? .isSelected : [])
            AlternativesMenu(
                item: item, onReplace: { booster.scan.replace(item.id, with: $0) },
                onLoad: { try await booster.scan.loadAlternatives(item.id) }
            )
            Button("Vrátit", systemImage: "arrow.uturn.backward") { booster.scan.remove(item.id) }
                .buttonStyle(ScanChipStyle())
        }
    }
}

// MARK: - Trefa

/// Trefa přes celou obrazovku: karta leží rubem, zatočí se, zasvítí a naskočí cena. Ťuknutím dál,
/// samo po pár vteřinách. Při „Omezit pohyb“ se jen objeví.
struct BoosterHitReveal: View {
    let item: ScanItem
    let booster: BoosterOpeningModel
    let wanted: Bool
    /// Snímky obrazovky: rovnou odhalená karta.
    var animated = true
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.priceDisplay) private var priceDisplay
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var stage = Stage.hidden

    private enum Stage: Int { case hidden, face, price }

    private var shown: Stage { animated ? stage : .price }
    private var rainbow: [Color] {
        [0xFFB23E, 0xFF7A33, 0xF0553A, 0xB05CF0, 0x4A9DF0, 0x3FD6A0, 0xFFB23E].map { Color(hex: $0) }
    }

    var body: some View {
        VStack(spacing: 18) {
            Text("Tohle je trefa")
                .font(.display(34, relativeTo: .largeTitle))
                .foregroundStyle(Color.white)
                .opacity(shown == .price ? 1 : 0)
            card
            VStack(spacing: 4) {
                Text(verbatim: item.card.printedName ?? item.card.name)
                    .font(.headline)
                    .foregroundStyle(Color.white)
                    // Na malém displeji se radši zmenší obrázek, než aby se jméno uřízlo.
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: price)
                    .font(.display(46, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if let chance = booster.chanceText(item) {
                    Text("šance \(chance)").font(.subheadline).foregroundStyle(Color.white.opacity(0.68))
                }
                if wanted {
                    Label("Máš ji v Chci", systemImage: "star.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyPositive)
                }
            }
            .multilineTextAlignment(.center)
            .opacity(shown == .price ? 1 : 0)
            .scaleEffect(shown == .price ? 1 : 0.7)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { glow }
        // Pozadí je vždy tmavé, barvy textu taky.
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        .onTapGesture { onDone() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Ťuknutím pokračuješ v otevírání.")
        .sensoryFeedback(.success, trigger: stage) { _, new in new == .price }
        .sensoryFeedback(.impact(weight: .heavy), trigger: stage) { _, new in new == .face }
        .task { await play() }
    }

    private var price: String {
        let display = priceDisplay ?? PriceDisplay()
        return booster.price(item, display.currency).map { "+ " + display.format($0) } ?? ""
    }

    private var card: some View {
        let faceUp = shown != .hidden
        return ZStack {
            CardImage(url: item.card.imageNormal ?? item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                .foilShine(item.finish == .foil)
                .opacity(faceUp ? 1 : 0)
            CardShape()
                .fill(LinearGradient(
                    colors: [Color(hex: 0x1F222B), Color(hex: 0x0B0C10)], startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .overlay(Image(systemName: "sparkles").font(.system(size: 54)).foregroundStyle(Color.kartickyAccentBright))
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                .opacity(faceUp ? 0 : 1)
                .accessibilityHidden(true)
        }
        // Lem je kolem karty, ne přes ni: obrázek karty zůstává celý.
        .padding(7)
        .background(CardShape().fill(AngularGradient(colors: rainbow, center: .center)))
        .frame(maxWidth: typeSize.isAccessibilitySize ? 150 : 230)
        .rotation3DEffect(.degrees(faceUp || reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .scaleEffect(shown == .price ? 1 : 0.88)
        .shadow(color: Color.kartickyAccentFill.opacity(shown == .hidden ? 0.25 : 0.7), radius: shown == .price ? 46 : 18)
    }

    private var glow: some View {
        ZStack {
            Color(hex: 0x050608, opacity: 0.94)
            RadialGradient(
                colors: [Color.kartickyAccentFill.opacity(shown == .hidden ? 0.1 : 0.4), .clear],
                center: .center, startRadius: 0, endRadius: 360
            )
        }
        .ignoresSafeArea()
    }

    private func play() async {
        guard animated else { return }
        if reduceMotion {
            stage = .price
        } else {
            // Napětí: chvíli je vidět jen svítící rub.
            guard await pause(.milliseconds(900)) else { return }
            withAnimation(.spring(duration: 0.7, bounce: 0.25)) { stage = .face }
            guard await pause(.milliseconds(800)) else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.4)) { stage = .price }
        }
        guard await pause(.seconds(5)) else { return }
        onDone()
    }

    /// false = odhalení mezitím skončilo.
    private func pause(_ duration: Duration) async -> Bool {
        try? await Task.sleep(for: duration)
        return !Task.isCancelled
    }
}
