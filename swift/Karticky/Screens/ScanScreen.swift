import AudioToolbox
import KartickyCore
import KartickyUI
import SwiftUI

/// Skenování balíčku (docs/redesign/Skenovat.dc.html): živá kamera přes celou obrazovku,
/// karty se přikládají jedna po druhé a ukládají samy do zvoleného cíle. Cíl jde vybrat pro celou
/// dávku (Nový balíček, existující balíček, Sbírka, Chci) nebo „Vybrat u každé karty“.
/// Další karta jde položit rovnou na předchozí, vyndávat se nemusí nic.
/// Poslední karta jde hned upravit (počet kusů, foil, jiná edice nebo jazyk, jiná karta, vrátit), starší
/// po ťuknutí v pásu naskenovaných karet.
/// Rychlý režim („Rychle, bez zastavení“): každá karta se hned zapíše do knihovny, nic se neptá
/// a přes rámeček se na chvíli ukáže potvrzení, co se přečetlo a kam to šlo.
struct ScanScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLinks) private var links
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scan: ScanController
    @State private var torch = false
    @State private var reviewing = false
    @State private var confirmClose = false
    /// Karta, jejíž potvrzení je právě vidět přes rámeček.
    @State private var confirmedId: String?
    /// Nízký displej (iPhone SE, mini): bez lore řádku a pásu posledních karet, ať rámeček
    /// pro přiložení karty nesplaskne na pár bodů.
    @State private var shortScreen = false

    init(scan: ScanController = ScanController()) {
        _scan = State(initialValue: scan)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CardCamera(
                    isActive: !reviewing && !scan.cameraDenied, torch: torch,
                    onFrame: { scan.handle($0) }, onDenied: { scan.cameraWasDenied() },
                    onTorchUnavailable: {
                        torch = false
                        scan.showHint("Svítilna teď nejde zapnout")
                    }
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
                    // Velké písmo se na výšku nevejde: hlavička a panel se posouvají, kamera zůstává za nimi.
                    ScrollView {
                        VStack(spacing: 12) {
                            header
                            panel
                        }
                    }
                    .sharpTopEdge()
                    .defaultScrollAnchor(.bottom)
                } else {
                    VStack(spacing: 12) {
                        header
                        frame
                        Spacer(minLength: 0)
                        panel
                    }
                }
            }
            .background(Color(hex: 0x050608))
            .onGeometryChange(for: Bool.self) { $0.size.height < 720 } action: { shortScreen = $0 }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $reviewing) {
                DeckScannedScreen(scan: scan, onSaved: close)
            }
        }
        // Kamera je vždy tmavá; sdílené části (řádek karty, tlačítka) berou barvy z prostředí.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: scan.batch.items.count) { old, new in new > old }
        .onAppear { scan.model = model }
        .environment(\.cardZoomChanged, { isZoomed in scan.paused = isZoomed })
        .onChange(of: scan.batch.items.count) { old, new in if new > old { confirmLastCard() } }
        .task(id: confirmedId) { await hideConfirmation() }
        .confirmationDialog("Rozdělané skenování", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Nechat na později") { dismiss() }
            Button("Zahodit naskenované karty", role: .destructive) {
                scan.discard()
                dismiss()
            }
        } message: {
            Text("Naskenované karty zůstanou uložené, dokud je neuložíš nebo nezahodíš.")
        }
    }

    // MARK: - Hlavička a cíl

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                roundButton("Zavřít", systemImage: "xmark") {
                    if scan.batch.target.isQuick {
                        // Všechno už je uložené.
                        scan.finishQuick()
                        dismiss()
                    } else if scan.batch.items.isEmpty {
                        dismiss()
                    } else {
                        confirmClose = true
                    }
                }
                Spacer()
                Text(screenTitle)
                    .font(.cinzel(18, relativeTo: .headline))
                    .foregroundStyle(Color.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                roundButton(torch ? "Zhasnout" : "Posvítit", systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill") {
                    torch.toggle()
                }
            }
            if !shortScreen || typeSize.isAccessibilitySize {
                Text(loreText)
                    .font(.lore(16))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .multilineTextAlignment(.center)
            }
            // „Z fotek“ (PhotoScanButton) v řádku, když se vejde bez lámání (i jen jako ikona); jinak pod ním.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    targetMenu.fixedSize()
                    foilToggle.fixedSize()
                    PhotoScanButton(scan: scan).fixedSize()
                }
                HStack(spacing: 8) {
                    targetMenu.fixedSize()
                    foilToggle.fixedSize()
                    PhotoScanButton(scan: scan, iconOnly: true).fixedSize()
                }
                VStack(spacing: 8) {
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                        targetMenu
                        foilToggle
                    }
                    PhotoScanButton(scan: scan)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var targetMenu: some View {
        Menu {
            Section("Rychle, bez zastavení") { destinationButtons(ScanTarget.quick) }
            targetButton("Vybrat u každé karty", systemImage: "hand.tap", .ask)
            Section("S kontrolou na konci") { destinationButtons(ScanTarget.always) }
        } label: {
            HStack(spacing: 6) {
                if !typeSize.isAccessibilitySize {
                    // Při největším písmu se „Ukládat do“ lámalo uprostřed slova; cíl stačí sám.
                    Text("Ukládat do").foregroundStyle(Color.white.opacity(0.68))
                }
                Text(targetTitle).foregroundStyle(Color.white)
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Color.kartickyAccentFill)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(Color(hex: 0x101217, opacity: 0.9)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    /// „Skenuju foily“: zapnuté = karty, u kterých foil z karty poznat nejde, se uloží jako foil.
    private var foilToggle: some View {
        let on = scan.batch.scanningFoils == true
        return Button {
            scan.setScanningFoils(!on)
        } label: {
            Label("Foily", systemImage: on ? "sparkles" : "circle.dashed")
        }
        .buttonStyle(ScanChipStyle(selected: on))
        .accessibilityLabel(on ? "Skenuju foily, zapnuto" : "Skenuju foily, vypnuto")
    }

    @ViewBuilder private func destinationButtons(_ make: @escaping (ScanDestination) -> ScanTarget) -> some View {
        targetButton("Nový balíček", systemImage: "plus.rectangle.on.rectangle", make(.newDeck))
        ForEach(model.library.decks) { deck in
            targetButton(
                LocalizedStringKey(deck.name), systemImage: "rectangle.portrait.on.rectangle.portrait", make(.deck(deck.id))
            )
        }
        targetButton("Sbírka", systemImage: "square.grid.2x2", make(.collection))
        targetButton("Chci", systemImage: "star", make(.wishlist))
    }

    /// Do balíčku „Skenování balíčku“, do Sbírky nebo Chci „Skenování karet“.
    private var screenTitle: LocalizedStringKey {
        switch scan.batch.target.destination {
        case .collection?, .wishlist?: "Skenování karet"
        default: "Skenování balíčku"
        }
    }

    private var loreText: LocalizedStringKey {
        switch scan.batch.target {
        case .ask: "Přilož kartu a vyber, co s ní"
        case .quick: "Jeď kartu za kartou, každá se hned uloží"
        case .always: "Přikládej karty jednu po druhé, na konci je zkontroluješ"
        }
    }

    private func targetButton(_ title: LocalizedStringKey, systemImage: String, _ target: ScanTarget) -> some View {
        Button {
            scan.setTarget(target)
        } label: {
            Label(title, systemImage: scan.batch.target == target ? "checkmark" : systemImage)
        }
    }

    private var targetTitle: String {
        switch scan.batch.target {
        case .ask: String(localized: "vybrat u každé karty")
        case .always(let destination): destinationTitle(destination)
        case .quick(let destination): String(localized: "\(destinationTitle(destination)), rychle")
        }
    }

    private func destinationTitle(_ destination: ScanDestination) -> String {
        switch destination {
        case .newDeck: String(localized: "Nový balíček")
        case .deck(let id): model.library.decks.first { $0.id == id }?.name ?? String(localized: "Balíček")
        case .collection: String(localized: "Sbírka")
        case .wishlist: String(localized: "Chci")
        }
    }

    // MARK: - Rámeček

    private var frame: some View {
        ScanFrame()
            .frame(maxWidth: 230, maxHeight: 320)
            .overlay(alignment: .bottom) {
                if scan.isIdentifying {
                    ProgressView().tint(Color.kartickyAccentFill).padding(.bottom, 16)
                }
            }
            .overlay {
                if scan.cameraDenied {
                    Text("Povol Kartičkám fotoaparát v Nastavení → Soukromí → Fotoaparát.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.white)
                        .padding()
                }
            }
            .overlay {
                if let item = scan.batch.items.last, scan.waitingForChoice == nil,
                   item.id == confirmedId || (scan.waitingForRemoval && item.id == scan.lastItemId) {
                    ScanConfirmation(
                        item: item, destination: item.destination.map(destinationTitle),
                        saved: scan.batch.target.isQuick, removeCard: scan.waitingForRemoval
                    )
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .padding(.top, 8)
            .overlay(alignment: .bottom) {
                if let hint = scan.hint {
                    Text(hint)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black.opacity(0.7)))
                        .offset(y: 40)
                }
            }
    }

}

private extension View {
    /// Posouvaný obsah nad kamerou: končí ostře pod stavovým řádkem (od iOS 26 systém okraj rozmazává)
    /// a pruží, jen když se nevejde.
    @ViewBuilder func sharpTopEdge() -> some View {
        let content = scrollBounceBehavior(.basedOnSize)
        if #available(iOS 26.0, *) { content.scrollEdgeEffectHidden(true, for: .top).clipped() } else { content.clipped() }
    }
}

extension ScanScreen {
    /// Potvrzení právě přidané karty přes rámeček na 1,8 s, se zvukem. Další karta ho nahradí.
    /// Při návratu k rozdělané dávce se neukazuje.
    private func confirmLastCard() {
        guard let item = scan.batch.items.last, item.id != confirmedId, scan.waitingForChoice == nil else { return }
        AudioServicesPlaySystemSound(1057)
        withAnimation(.spring(duration: 0.25)) { confirmedId = item.id }
    }

    private func hideConfirmation() async {
        guard confirmedId != nil else { return }
        try? await Task.sleep(for: .milliseconds(1800))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { confirmedId = nil }
    }

    /// Uloženo: skener se zavře a nový balíček se rovnou otevře v Balíčcích.
    private func close(opening deckId: String?) {
        dismiss()
        if let deckId { links.openDeck(deckId) }
    }

    // MARK: - Panel dole

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let waiting = scan.waitingForChoice {
                ChoosePanel(item: waiting, decks: model.library.decks) { destination in
                    scan.choose(destination, for: waiting.id)
                } onReplace: {
                    scan.replace(waiting.id, with: $0)
                } onLoadAlternatives: {
                    try await scan.loadAlternatives(waiting.id)
                } onDiscard: {
                    scan.remove(waiting.id)
                }
            } else if let item = scan.lastItem {
                LastCardPanel(
                    item: item, destination: item.destination.map(destinationTitle),
                    onQuantity: { scan.setQuantity($0, for: item.id) },
                    onFoil: { scan.toggleFoil(item.id) }, onReplace: { scan.replace(item.id, with: $0) },
                    onLoadAlternatives: { try await scan.loadAlternatives(item.id) },
                    onUndo: { scan.remove(item.id) }
                )
            } else {
                Text("Zatím žádná karta. Přilož první kartu do rámečku, jménem nahoru.")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.68))
            }
            if !scan.batch.items.isEmpty {
                if !typeSize.isAccessibilitySize, !shortScreen, scan.waitingForChoice == nil { recentStrip }
                footer
            }
        }
        .padding(16)
        // Panel si vezme svou výšku (náhledy karet se jinak smrsknou); ustoupí rámeček kamery.
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x101217, opacity: 0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    /// Naskenované karty od poslední; ťuknutím se karta ukáže v panelu a jde opravit.
    private var recentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(scan.batch.items.reversed()) { item in
                    let selected = item.id == scan.lastItemId
                    Button { scan.select(item.id) } label: {
                        CardImage(url: item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                            .frame(width: 40)
                            .overlay(alignment: .bottomTrailing) { LanguageBadge(item.card.lang).offset(x: 4, y: 4) }
                            .overlay(alignment: .topTrailing) { stripBadge(item) }
                            .opacity(selected ? 1 : 0.6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.card.printedName ?? item.card.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHint("Ukáže kartu, ať jde opravit.")
                }
            }
            .padding(.vertical, 5)
            .padding(.trailing, 6)
        }
        .frame(height: 68)
        .scrollClipDisabled()
    }

    /// Víc kusů, nebo vykřičník u karty ke kontrole.
    @ViewBuilder private func stripBadge(_ item: ScanItem) -> some View {
        if item.checkReason != nil {
            Image(systemName: "exclamationmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.black, Color(hex: 0xF0B85A))
                .font(.footnote)
                .offset(x: 4, y: -4)
        } else if item.quantity > 1 {
            Text(verbatim: "\(item.quantity)×")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 4)
                .background(Capsule().fill(.black.opacity(0.8)))
                .offset(x: 4, y: -4)
        }
    }

    private var footer: some View {
        // Velké písmo: pod sebou, jinak se text i tlačítko zkrátí na „Hot…“.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Naskenováno: " + cardCount(scan.batch.cardCount))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.white)
                Text(footerDetail)
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.68))
            }
            Spacer(minLength: 0)
            Button(scan.batch.target.isQuick || scan.batch.items(for: .newDeck).isEmpty ? "Hotovo" : "Hotovo, uložit balíček") {
                if scan.batch.target.isQuick {
                    close(opening: scan.finishQuick())
                } else {
                    reviewing = true
                }
            }
            .buttonStyle(.gold)
            // Poslední přečtená karta se ještě dohledává: až pak je dávka celá.
            .disabled(scan.waitingForChoice != nil || scan.isIdentifying)
        }
    }

    private var footerDetail: String {
        let price = formatPrice(scan.batch.value(.eur), .eur)
        let check = scan.batch.toCheck.count
        return check > 0 ? String(localized: "\(check) ke kontrole · \(price)") : price
    }

    private func roundButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color(hex: 0x101217, opacity: 0.7)))
    }
}

private struct LastCardPanel: View {
    let item: ScanItem
    let destination: String?
    let onQuantity: (Int) -> Void
    let onFoil: () -> Void
    let onReplace: (CardPrinting) -> Void
    let onLoadAlternatives: @MainActor () async throws -> Int
    let onUndo: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScannedCardRow(item: item)
            // Velké písmo: cíl nad počtem kusů, vedle sebe by se lámal po písmenech.
            let row = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            row {
                if let destination {
                    Label("Přidáno: \(destination)", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.kartickyPositive)
                }
                HStack {
                    Spacer(minLength: 0)
                    ScanQuantity(quantity: item.quantity, onChange: onQuantity)
                    if let price = entryPrice(
                        CardEntry(key: item.id, card: item.card, quantity: 1, finish: item.finish, addedAt: nil), .eur
                    ) {
                        Text(formatPrice(price, .eur))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(action: onFoil) {
                    Label("Foil", systemImage: item.finish == .foil ? "sparkles" : "circle.dashed")
                }
                .buttonStyle(ScanChipStyle(selected: item.finish == .foil))
                AlternativesMenu(item: item, onReplace: onReplace, onLoad: onLoadAlternatives)
                Button("Vrátit", systemImage: "arrow.uturn.backward", action: onUndo)
                    .buttonStyle(ScanChipStyle())
            }
        }
    }
}

/// Režim „Vybrat u každé karty“: kam s právě naskenovanou kartou.
private struct ChoosePanel: View {
    let item: ScanItem
    let decks: [Deck]
    let onChoose: (ScanDestination) -> Void
    let onReplace: (CardPrinting) -> Void
    let onLoadAlternatives: @MainActor () async throws -> Int
    let onDiscard: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Velké písmo: volby pod sebou, ať se jejich názvy nezkracují.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScannedCardRow(item: item)
            Text("Kam s ní?")
                .font(.cinzel(15, relativeTo: .headline))
                .foregroundStyle(Color.white)
            LazyVGrid(columns: columns, spacing: 8) {
                Button("Do sbírky", systemImage: "square.grid.2x2") { onChoose(.collection) }
                Button("Chci", systemImage: "star") { onChoose(.wishlist) }
                Button("Nový balíček", systemImage: "plus.rectangle.on.rectangle") { onChoose(.newDeck) }
                Menu {
                    ForEach(decks) { deck in
                        Button(deck.name) { onChoose(.deck(deck.id)) }
                    }
                } label: {
                    Label("Do balíčku", systemImage: "rectangle.portrait.on.rectangle.portrait")
                }
                .disabled(decks.isEmpty)
            }
            .buttonStyle(ScanChipStyle(wide: true))
            let actions = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            actions {
                AlternativesMenu(item: item, onReplace: onReplace, onLoad: onLoadAlternatives)
                Spacer(minLength: 0)
                Button("Zahodit", systemImage: "xmark", role: .destructive, action: onDiscard)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.68))
            }
        }
    }
}

#if DEBUG
#Preview {
    ScanScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample))
        .environment(AppModel.preview())
}

extension ScanBatch {
    /// Dávka pro náhled a snapshoty: tři karty, jedna nejistá.
    static var sample: ScanBatch { sample(target: .always(.newDeck)) }

    /// Režim „Vybrat u každé karty“: poslední karta čeká na výběr.
    static var sampleAsking: ScanBatch {
        var batch = sample(target: .always(.newDeck))
        batch.target = .ask
        if let last = batch.items.last?.id { batch.update(last) { $0.destination = nil } }
        return batch
    }

    static func sample(target: ScanTarget) -> ScanBatch {
        func card(_ name: String, printed: String?, lang: String, set: String, eur: Double) -> CardPrinting {
            var json: [String: JSONValue] = [
                "id": .string("sample-\(set)"), "name": .string(name), "lang": .string(lang), "set": .string(set),
                "setName": .string(set.uppercased()), "collectorNumber": .string("112"), "prices": .object(["eur": .number(eur)]),
                "typeLine": .string("Creature — Elf")
            ]
            if let printed { json["printedName"] = .string(printed) }
            return CardPrinting(json: json)
        }
        var batch = ScanBatch(target: target, startedAt: "2026-12-09T10:00:00.000Z")
        let cards = [
            card("Llanowar Elves", printed: "Llanowarelfen", lang: "de", set: "m19", eur: 0.4),
            card("Lightning Bolt", printed: "Fulmine", lang: "it", set: "m10", eur: 2.1),
            card("Sol Ring", printed: nil, lang: "en", set: "cmm", eur: 1.5)
        ]
        for (index, printing) in cards.enumerated() {
            _ = batch.add(
                ScanIdentification(
                    status: index == 1 ? .uncertain : .found, method: .name, printing: printing,
                    reason: index == 1 ? "Jméno přečteno jen zčásti" : nil
                ),
                id: "\(index)", now: "2026-12-09T10:00:0\(index).000Z"
            )
        }
        return batch
    }
}
#endif
