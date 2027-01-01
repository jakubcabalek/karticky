import KartickyCore
import KartickyUI
import SwiftUI

// Zvětšená karta (po skenování i z detailu) a ťuknutí na klíčové slovo v textu karty,
// které ukáže jeho české vysvětlení (offline slovník keywords.ts → Keywords.swift).

// MARK: - Text s ťukacími klíčovými slovy

/// Text pravidel, ve kterém jsou klíčová slova a pojmy ze slovníku podtržené a jdou ťuknout.
struct KeywordText: View {
    let text: String
    var keywords: [String] = []
    let onSelect: (KeywordExplanation) -> Void

    private static let scheme = "karticky-keyword"

    var body: some View {
        let matches = keywordMatches(in: text, keywords: keywords)
        Text(attributed(matches))
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == Self.scheme, let index = Int(url.host() ?? ""), matches.indices.contains(index) else {
                    return .systemAction
                }
                onSelect(matches[index].explanation)
                return .handled
            })
    }

    private func attributed(_ matches: [KeywordMatch]) -> AttributedString {
        let source = text as NSString
        var result = AttributedString()
        var position = 0
        for (index, match) in matches.enumerated() {
            if match.location > position {
                result += AttributedString(source.substring(with: NSRange(location: position, length: match.location - position)))
            }
            var word = AttributedString(source.substring(with: NSRange(location: match.location, length: match.length)))
            word.link = URL(string: "\(Self.scheme)://\(index)")
            word.foregroundColor = .kartickyAccent
            word.underlineStyle = Text.LineStyle(pattern: .dot)
            result += word
            position = match.location + match.length
        }
        if position < source.length {
            result += AttributedString(source.substring(from: position))
        }
        return result
    }
}

/// Vysvětlení jednoho klíčového slova ve spodním panelu.
struct KeywordSheet: View {
    let explanation: KeywordExplanation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: explanation.term)
                    .font(.cinzel(24, relativeTo: .title2))
                    .foregroundStyle(Color.kartickyHeading)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Zavřít", systemImage: "xmark.circle.fill") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .foregroundStyle(Color.kartickyMuted)
            }
            Text(verbatim: explanation.text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.fraction(0.3), .medium])
        .presentationDragIndicator(.visible)
        .kartickyScreenBackground()
    }
}

extension KeywordExplanation: @retroactive Identifiable {
    public var id: String { term }
}

// MARK: - Zvětšená karta

/// Karta přes celou obrazovku: celá vidět, roztažením prstů nebo dvojitým ťuknutím se přiblíží.
/// Pod ní klíčová slova jako tlačítka a anglický text karty, kde jde ťuknout na „haste“ apod.
struct CardZoomView: View {
    let card: CardPrinting
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var selected: KeywordExplanation?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(verbatim: card.printedName ?? card.name, compact: true)
                    image
                    keywordsRow
                    if let text = card.oracleText, !text.isEmpty {
                        GildedPanel {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: card.typeLine)
                                    .font(.subheadline.italic())
                                    .foregroundStyle(Color.kartickyLore)
                                KeywordText(text: text, keywords: card.keywords) { selected = $0 }
                                    .font(.body)
                                    .textSelection(.enabled)
                            }
                        }
                        Text("Ťukni na podtržené slovo a uvidíš, co dělá.")
                            .font(.footnote)
                            .foregroundStyle(Color.kartickyMuted)
                    }
                }
                .padding(16)
            }
            .scrollDisabled(scale > 1)
            .kartickyScreenBackground()
            .kartickyNavigationTitle(verbatim: card.printedName ?? card.name)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo") { dismiss() }
                }
            }
            .sheet(item: $selected) { KeywordSheet(explanation: $0) }
        }
    }

    private var image: some View {
        CardImage(url: card.imageNormal ?? card.imageSmall, name: card.name, colors: ManaColor.from(card.colors))
            // Na iPadu by karta přes celou šířku byla vyšší než displej.
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .scaleEffect(scale)
            .zIndex(1)
            .gesture(
                MagnifyGesture()
                    .onChanged { scale = min(max(baseScale * $0.magnification, 1), 4) }
                    .onEnded { _ in baseScale = scale }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(duration: 0.3)) { scale = scale > 1 ? 1 : 2.2 }
                baseScale = scale
            }
            .accessibilityLabel(card.printedName ?? card.name)
            .accessibilityHint("Dvojitým ťuknutím přiblížíš nebo oddálíš.")
    }

    @ViewBuilder private var keywordsRow: some View {
        let items = card.explanations
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        Button { selected = item } label: {
                            KartickyChip(Text(verbatim: item.term))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Ukáže, co dělá.")
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

/// Zvětšená karta, kterou ještě nemáme celou (doporučení z EDHREC): obrázek je vidět hned,
/// text a klíčová slova se mezitím dotáhnou ze Scryfallu. Když to nejde, zůstane aspoň obrázek.
struct LoadingCardZoomView: View {
    let id: String
    let name: String
    let imageURL: URL?
    /// Vlastní výtisk ze sbírky: ukáže se hned bez sítě.
    var known: CardPrinting?
    @Environment(\.dismiss) private var dismiss
    @State private var card: CardPrinting?
    @State private var failed = false

    var body: some View {
        if let card = card ?? known {
            CardZoomView(card: card)
        } else {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(verbatim: name, compact: true)
                        CardImage(url: imageURL, name: name)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(name)
                        if failed {
                            Label("Text karty se nepodařilo načíst. Zkontroluj internet.", systemImage: "wifi.slash")
                                .font(.footnote)
                                .foregroundStyle(Color.kartickyMuted)
                            Button("Zkusit znovu") { Task { await load() } }.buttonStyle(.gold)
                        } else {
                            ProgressView("Načítám text karty…")
                        }
                    }
                    .padding(16)
                }
                .kartickyScreenBackground()
                .kartickyNavigationTitle(verbatim: name)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Hotovo") { dismiss() }
                    }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard known == nil, card == nil else { return }
        failed = false
        do {
            card = try await ScryfallClient.shared.card(id: id)
            failed = card == nil
        } catch {
            failed = true
        }
    }
}

extension View {
    /// Ťuknutím otevře kartu zvětšenou přes celou obrazovku.
    func cardZoom(_ card: CardPrinting?, isPresented: Binding<Bool>) -> some View {
        fullScreenCover(isPresented: isPresented) {
            if let card { CardZoomView(card: card) }
        }
    }
}

extension EnvironmentValues {
    /// Dá vědět, když se karta zvětší nebo zavře (skenování mezitím nebere další karty).
    @Entry var cardZoomChanged: @MainActor @Sendable (Bool) -> Void = { _ in }
}
