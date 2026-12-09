import KartickyCore
import KartickyUI
import SwiftUI

/// Detail karty (docs/redesign/Karta.dc.html): velká karta, jméno v originále a česky,
/// „Text karty“ s přepínačem Česky / jazyk karty a „Co dělá“. Překlad dělá server
/// (`functions/api/card-text`), vždy s upozorněním, že je strojový.
/// „Kde ji koupit“, rulings a tlačítka Do sbírky / Chci / Do balíčku přibudou zvlášť.
struct CardDetailScreen: View {
    let card: CardPrinting
    @Environment(AppModel.self) private var model
    @State private var translation: TranslationState = .loading
    @State private var printed: PrintedText?
    @State private var showsOriginal = false

    enum TranslationState: Equatable {
        case loading, loaded(CardText), failed(String)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                CardImage(url: card.imageNormal ?? card.imageSmall, name: card.name, colors: ManaColor.from(card.colors))
                    .frame(maxWidth: 260)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                    .frame(maxWidth: .infinity)
                header
                rulesPanel
                explanation
                Text("Data o kartách: Scryfall · překlad strojový, může být nepřesný")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .navigationTitle(card.printedName ?? card.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: card.id) { await load() }
    }

    // MARK: - Titulek

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: card.printedName ?? card.name)
                .font(.cinzel(26, relativeTo: .title))
                .foregroundStyle(Color.kartickyHeading)
                .accessibilityAddTraits(.isHeader)
            if case .loaded(let text) = translation, let czech = text.czechNameIfDifferent {
                Text(verbatim: "česky „\(czech)“")
                    .font(.lore(18))
                    .foregroundStyle(Color.kartickyLore)
            }
            Text(verbatim: [
                card.typeLine, card.setName, card.collectorNumber,
                card.lang == "en" ? "" : CardLanguage.adverb(card.lang).lowercased()
            ]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Color.kartickyMuted)
            if owned > 0 {
                PositiveBadge(Text(verbatim: "Máš \(owned)×"))
                    .padding(.top, 4)
            }
        }
    }

    private var owned: Int {
        model.library.collection.filter { $0.card.id == card.id }.reduce(0) { $0 + $1.quantity }
    }

    // MARK: - Text karty

    private var rulesPanel: some View {
        GildedPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Ornament("Text karty")
                    Spacer(minLength: 8)
                }
                Picker("Jazyk textu", selection: $showsOriginal) {
                    Text("Česky").tag(false)
                    Text(verbatim: CardLanguage.adverb(card.lang)).tag(true)
                }
                .pickerStyle(.segmented)
                if showsOriginal {
                    originalText
                } else {
                    czechText
                }
            }
        }
    }

    @ViewBuilder private var czechText: some View {
        switch translation {
        case .loading:
            HStack(spacing: 10) {
                ProgressView()
                Text("Překládám kartu…").foregroundStyle(Color.kartickyMuted)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: message).foregroundStyle(Color.kartickyMuted)
                Button("Zkusit znovu") { Task { await loadTranslation() } }
                    .buttonStyle(GoldButtonStyle())
            }
        case .loaded(let text):
            faces(text.faces.map { FaceText(name: $0.nameCs, type: $0.typeLineCs, text: $0.textCs) })
        }
    }

    @ViewBuilder private var originalText: some View {
        if let printed {
            faces(printed.faces.map { FaceText(name: $0.name, type: $0.typeLine, text: $0.text) })
        } else if let oracle = card.oracleText {
            Text(verbatim: oracle).font(.body)
        } else {
            Text("Karta nemá žádný text pravidel.").foregroundStyle(Color.kartickyMuted)
        }
    }

    /// U jednostranné karty jen text, u víc stran i jméno a typ každé strany.
    private struct FaceText {
        let name: String
        let type: String
        let text: String
    }

    private func faces(_ faces: [FaceText]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(faces.enumerated()), id: \.offset) { _, face in
                VStack(alignment: .leading, spacing: 4) {
                    if faces.count > 1 {
                        Text(verbatim: face.name).font(.headline)
                    }
                    Text(verbatim: face.type)
                        .font(.subheadline.italic())
                        .foregroundStyle(Color.kartickyLore)
                    if face.text.isEmpty {
                        Text("Bez textu pravidel.").foregroundStyle(Color.kartickyMuted)
                    } else {
                        Text(verbatim: face.text).font(.body)
                    }
                }
            }
        }
        .textSelection(.enabled)
    }

    // MARK: - Co dělá

    @ViewBuilder private var explanation: some View {
        if case .loaded(let text) = translation {
            VStack(alignment: .leading, spacing: 8) {
                Ornament("Co dělá")
                Text(verbatim: text.explanation)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Načtení

    private func load() async {
        async let original: Void = loadPrinted()
        await loadTranslation()
        await original
    }

    private func loadTranslation() async {
        guard let oracleId = card.oracleId else {
            translation = .failed(String(localized: "Tahle karta nemá Oracle id, překlad nejde najít."))
            return
        }
        if let cached = await CardTextService.shared.cached(oracleId: oracleId) {
            translation = .loaded(cached)
            return
        }
        translation = .loading
        do {
            translation = .loaded(try await CardTextService.shared.text(oracleId: oracleId))
        } catch is CancellationError {
            return
        } catch {
            translation = .failed(error.localizedDescription)
        }
    }

    private func loadPrinted() async {
        printed = try? await CardTextService.shared.printedText(cardId: card.id)
    }
}

#if DEBUG
#Preview("Detail karty") {
    NavigationStack {
        CardDetailScreen(
            card: AppModel.preview().library.collection.first?.card
                ?? CardPrinting(json: ["id": .string("x"), "name": .string("Lightning Bolt")])
        )
    }
    .environment(AppModel.preview())
}
#endif
