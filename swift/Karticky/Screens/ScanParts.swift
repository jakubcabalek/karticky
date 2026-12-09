import KartickyCore
import KartickyUI
import SwiftUI

// Části obrazovky Skenovat: potvrzení, řádek karty, výběr edice a kapsle.

// MARK: - Potvrzení

/// Velké potvrzení přes rámeček: obrázek karty, zelená fajfka, jméno v jazyce karty, jazyk a kam šla.
/// U nejisté karty oranžový vykřičník (zkontroluje se pak v seznamu).
struct ScanConfirmation: View {
    let item: ScanItem
    let destination: String?

    var body: some View {
        VStack(spacing: 8) {
            CardImage(url: item.card.imageNormal ?? item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                .frame(width: 150)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: item.checkReason == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 34, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, item.checkReason == nil ? Color(hex: 0x2E9D57) : Color(hex: 0xD08A12))
                        .offset(x: 12, y: -12)
                }
            HStack(spacing: 6) {
                LanguageBadge(item.card.lang)
                Text(item.card.printedName ?? item.card.name)
                    .font(.headline)
                    .lineLimit(1)
            }
            Text(edition)
                .font(.footnote)
                .foregroundStyle(Color(hex: 0xD8C49C))
                .lineLimit(1)
            if let destination {
                Text("→ \(destination)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x6FCF8E))
            }
        }
        .foregroundStyle(Color(hex: 0xF3E6C8))
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.72)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Naskenováno: \(item.card.printedName ?? item.card.name), \(edition)")
    }

    /// „Magic 2010 · 146 · foil“: edice a provedení, které se uložily.
    private var edition: String {
        var parts = [item.card.setName.isEmpty ? item.card.set.uppercased() : item.card.setName, item.card.collectorNumber]
        if item.finish == .foil { parts.append(String(localized: "foil")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Poslední karta

/// Řádek karty: obrázek, jméno v jazyce karty, anglické jméno, edice, jazyk.
struct ScannedCardRow: View {
    let item: ScanItem
    @State private var zoomed = false
    @Environment(\.cardZoomChanged) private var zoomChanged

    var body: some View {
        HStack(spacing: 12) {
            // Ťuknutím na obrázek se karta zvětší přes celou obrazovku (CardZoom.swift).
            Button { zoomed = true } label: {
                CardImage(url: item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                    .frame(width: 52)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zvětšit kartu")
            VStack(alignment: .leading, spacing: 3) {
                Text(item.card.printedName ?? item.card.name)
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    LanguageBadge(item.card.lang)
                    Text(meta)
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .lineLimit(1)
                }
                if let reason = item.checkReason {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.kartickyWarning)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .cardZoom(item.card, isPresented: $zoomed)
        .onChange(of: zoomed) { _, isZoomed in zoomChanged(isZoomed) }
    }

    private var meta: String {
        var parts: [String] = []
        if item.card.printedName != nil, item.card.printedName != item.card.name { parts.append(item.card.name) }
        parts.append("\(item.card.set.uppercased()) \(item.card.collectorNumber)")
        if item.finish == .foil { parts.append(String(localized: "foil")) }
        return parts.joined(separator: " · ")
    }
}

/// „Jiná edice“: stejná karta v jiných edicích a jazycích.
struct AlternativesMenu: View {
    let item: ScanItem
    let onReplace: (CardPrinting) -> Void

    var body: some View {
        Menu {
            ForEach(item.alternatives.prefix(30), id: \.id) { card in
                Button("\(card.setName) · \(card.collectorNumber) · \(czechLanguageName(card.lang))") { onReplace(card) }
            }
        } label: {
            Label("Jiná edice", systemImage: "rectangle.stack")
        }
        .buttonStyle(ScanChipStyle())
        .disabled(item.alternatives.isEmpty)
    }
}

/// Tmavá kapsle se zlatým okrajem (Foil, Jiná edice, Vrátit, volba cíle).
struct ScanChipStyle: ButtonStyle {
    var selected = false
    var wide = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? Color(hex: 0x241708) : Color.kartickyHeading)
            .padding(.horizontal, 12)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .background {
                Capsule().fill(selected ? AnyShapeStyle(LinearGradient(
                    colors: [Color(hex: 0xEBC57E), Color(hex: 0xB9873C)], startPoint: .top, endPoint: .bottom
                )) : AnyShapeStyle(Color.kartickyChip))
            }
            .overlay(Capsule().strokeBorder(Color(hex: 0xD9A653, opacity: 0.3), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
