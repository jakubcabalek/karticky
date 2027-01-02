import AudioToolbox
import KartickyCore
import KartickyUI
import SwiftUI

/// Otevírání boosteru: karty z boosteru se jedna po druhé ukazují kameře, u každé se objeví cena a šance,
/// trefa se odhalí přes celou obrazovku. Který booster to je, se pozná z karet. Na konci souhrn
/// (`BoosterSummary`): kolik karty stojí a kolik boosterů stejného druhu je na tom hůř.
struct BoosterOpeningScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.priceDisplay) private var priceDisplay
    @State private var booster: BoosterOpeningModel
    @State private var showsSummary: Bool
    @State private var torch = false
    /// iPad kameru v děleném okně vypne, dokud aplikace není sama na displeji.
    @State private var cameraBlocked = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Trefa, která se právě odhaluje přes celou obrazovku.
    @State private var hit: ScanItem?
    /// Karty, které už se jednou odhalily (oprava karty je znovu neodhaluje).
    @State private var revealed: Set<String>
    /// Souhrn se u jednoho boosteru sám otevře jen jednou; pak už jen tlačítkem.
    @State private var openedSummary: Bool

    /// Snímky obrazovky kameru nezapínají: jestli ji simulátor povolí, se stroj od stroje liší.
    private let usesCamera: Bool

    init(booster: BoosterOpeningModel = BoosterOpeningModel(), showsSummary: Bool = false, usesCamera: Bool = true) {
        self.usesCamera = usesCamera
        _booster = State(initialValue: booster)
        _showsSummary = State(initialValue: showsSummary)
        _revealed = State(initialValue: Set(booster.scan.batch.items.map(\.id)))
        _openedSummary = State(initialValue: showsSummary)
    }

    private var scan: ScanController { booster.scan }
    private var display: PriceDisplay { priceDisplay ?? PriceDisplay() }

    var body: some View {
        ZStack {
            if showsSummary {
                BoosterSummary(booster: booster) { showsSummary = false } onSave: { save() } onDiscard: { discard() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                camera
            }
            if let hit {
                BoosterHitReveal(item: hit, booster: booster, wanted: isWanted(hit)) { closeHit() }
                    .id(hit.id)
                    .transition(.opacity)
            }
        }
        .background(Color(hex: 0x050608))
        // Kamera je vždy tmavá a trefa svítí jen na tmavém.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .environment(\.cardZoomChanged) { scan.paused = $0 }
        .task { await booster.loadOdds() }
        .task(id: booster.kind) {
            // Po první kartě se odhad boosteru může ještě změnit; ceny se stahují, až se ustálí.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await booster.prepareComparison()
        }
        .onChange(of: scan.batch.items) { cardsChanged() }
        .task(id: booster.isComplete && !scan.isIdentifying && hit == nil) { await openSummaryWhenComplete() }
    }

    // MARK: - Průběh

    private func cardsChanged() {
        booster.update()
        let fresh = scan.batch.items.filter { !revealed.contains($0.id) }
        guard let last = fresh.last else { return }
        revealed.formUnion(fresh.map(\.id))
        guard let item = scan.batch.items.first(where: { $0.id == last.id }) else { return }
        if booster.reveal(item, display.currency) == .hit {
            // Než se trefa odhalí, kamera nic dalšího nebere.
            scan.paused = true
            withAnimation(.easeIn(duration: 0.2)) { hit = item }
        } else {
            AudioServicesPlaySystemSound(1057)
        }
    }

    private func closeHit() {
        scan.paused = false
        withAnimation(.easeOut(duration: 0.25)) { hit = nil }
    }

    private func openSummaryWhenComplete() async {
        guard booster.isComplete, !scan.isIdentifying, hit == nil, !openedSummary else { return }
        // Chvíle na poslední kartu.
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        openSummary()
    }

    private func openSummary() {
        openedSummary = true
        withAnimation(.spring(duration: 0.45)) { showsSummary = true }
    }

    private func save() {
        let count = booster.save(into: model)
        startOver()
        scan.showHint("Uloženo do Sbírky: \(count) \(czechPlural(count, "karta", "karty", "karet")). Můžeš otevřít další booster.")
    }

    private func discard() {
        booster.discard()
        startOver()
        scan.showHint("Karty jsou zahozené. Můžeš otevřít další booster.")
    }

    private func startOver() {
        revealed = []
        openedSummary = false
        withAnimation(.spring(duration: 0.45)) { showsSummary = false }
    }

    /// Karta (v jakékoli edici) je v seznamu Chci.
    private func isWanted(_ item: ScanItem) -> Bool {
        model.library.wishlist.contains { $0.card.identity == item.card.identity }
    }

    // MARK: - Kamera

    private var camera: some View {
        ZStack {
            CardCamera(
                isActive: usesCamera && !scan.cameraDenied, torch: torch,
                onFrame: { scan.handle($0) }, onDenied: { scan.cameraWasDenied() },
                onTorchUnavailable: {
                    torch = false
                    scan.showHint("Svítilna teď nejde zapnout")
                },
                onBlocked: { cameraBlocked = $0 }
            )
            .ignoresSafeArea()
            .accessibilityHidden(true)
            LinearGradient(
                stops: [.init(color: .black.opacity(0.65), location: 0), .init(color: .clear, location: 0.25),
                        .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.8), location: 0.75)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            if typeSize.isAccessibilitySize {
                // Velké písmo se na výšku nevejde: posouvá se, kamera zůstává za ním.
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        if scan.cameraDenied { deniedText }
                        hint
                        panel
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.bottom)
            } else {
                VStack(spacing: 12) {
                    header
                    frame
                    hint
                    Spacer(minLength: 0)
                    panel
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                // Karty zůstanou uložené, Hra pak nabídne „Pokračovat v boosteru“.
                BoosterRoundButton("Zavřít", systemImage: "xmark") { dismiss() }
                Spacer()
                VStack(spacing: 2) {
                    Text("Otevírání boosteru")
                        .font(.display(18, relativeTo: .headline))
                        .foregroundStyle(Color.white)
                        .accessibilityAddTraits(.isHeader)
                    if !scan.batch.items.isEmpty {
                        Text(progress)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.68))
                    }
                }
                Spacer()
                BoosterRoundButton(torch ? "Zhasnout" : "Posvítit", systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill") {
                    torch.toggle()
                }
            }
            if booster.kind != nil { BoosterKindMenu(booster: booster) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// „Karta 5 / 14“; dokud není jasné, který booster to je, jen „Karta 5“.
    private var progress: String {
        let count = scan.batch.cardCount
        guard let size = booster.size, size >= count else { return String(localized: "Karta \(count)") }
        return String(localized: "Karta \(count) / \(size)")
    }

    private var frame: some View {
        ScanFrame()
            .frame(maxWidth: sizeClass == .regular ? 400 : 230, maxHeight: sizeClass == .regular ? 557 : 320)
            .overlay {
                if scan.cameraDenied { deniedText } else if cameraBlocked { blockedText }
            }
            .overlay(alignment: .bottom) {
                if scan.isIdentifying { ProgressView().tint(Color.kartickyAccentFill).padding(.bottom, 16) }
            }
            .padding(.top, 8)
    }

    private var deniedText: some View {
        Text("Povol Kartičkám fotoaparát v Nastavení → Soukromí → Fotoaparát.")
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.white)
            .padding()
    }

    private var blockedText: some View {
        Text("Kamera teď nejde. Otevři Kartičky přes celý displej a zavři ostatní aplikace, které ji používají.")
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.white)
            .padding()
    }

    @ViewBuilder private var hint: some View {
        if let text = scan.hint {
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(.black.opacity(0.7)))
        }
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = scan.lastItem {
                BoosterCardPanel(item: item, booster: booster, wanted: isWanted(item))
                    .id(item.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .identity))
                footer
            } else {
                Text("Roztrhni booster a ukazuj karty kameře jednu po druhé. Další můžeš položit rovnou na předchozí.")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.68))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x101217, opacity: 0.92))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.spring(duration: 0.3), value: scan.lastItem?.id)
    }

    private var footer: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Zatím celkem").font(.footnote).foregroundStyle(Color.white.opacity(0.68))
                Text(verbatim: display.format(booster.value(display.currency)))
                    .font(.display(22, relativeTo: .title3))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            Button("Jaké mám štěstí") { openSummary() }
                .buttonStyle(.gold)
                .disabled(scan.isIdentifying)
        }
    }
}

/// Který booster se otevírá: poznaný z karet, jde vybrat jiný.
struct BoosterKindMenu: View {
    let booster: BoosterOpeningModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // U jednoho řádku je to kapsle; ve více řádcích by oblouk kapsle zasahoval do textu.
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if let kind = booster.kind {
            Menu {
                Section("Který booster to je?") {
                    ForEach(booster.kinds.prefix(12)) { option in
                        Button { booster.choose(option) } label: {
                            if option == kind {
                                Label(title(option), systemImage: "checkmark")
                            } else {
                                Text(verbatim: title(option))
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: title(kind))
                        .foregroundStyle(Color.white)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Color.kartickyAccentFill)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(shape.fill(Color(hex: 0x101217, opacity: 0.9)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            }
        }
    }

    private func title(_ kind: BoosterKind) -> String { "\(kind.setName) · \(kind.label)" }
}

struct BoosterRoundButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            // Kolečko se s písmem nezvětšuje, větší ikona by z něj přetekla.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(Color.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color(hex: 0x101217, opacity: 0.7)))
    }
}

#if DEBUG
#Preview("Otevírání") {
    BoosterOpeningScreen(booster: .preview(cards: 3)).environment(AppModel.preview())
}
#endif
