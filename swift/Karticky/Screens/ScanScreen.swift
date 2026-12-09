import AudioToolbox
import KartickyCore
import KartickyUI
import SwiftUI

/// Skenování balíčku (docs/redesign/Skenovat.dc.html): živá kamera přes celou obrazovku,
/// karty se přikládají jedna po druhé a ukládají samy do zvoleného cíle. Cíl jde vybrat pro celou
/// dávku (Nový balíček, existující balíček, Sbírka, Chci) nebo „Vybrat u každé karty“.
/// Poslední karta jde hned upravit (foil, jiná edice nebo jazyk, jiný cíl, vrátit).
/// Rychlý režim („Rychle, bez zastavení“): každá karta se hned zapíše do knihovny, nic se neptá
/// a přes rámeček se na chvíli ukáže potvrzení, co se přečetlo a kam to šlo.
struct ScanScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scan: ScanController
    @State private var torch = false
    @State private var reviewing = false
    @State private var confirmClose = false
    /// Karta, jejíž potvrzení je právě vidět přes rámeček.
    @State private var confirmedId: String?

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
                    .scrollBounceBehavior(.basedOnSize)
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
            .background(Color(hex: 0x0B0908))
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $reviewing) {
                DeckScannedScreen(scan: scan) { dismiss() }
            }
        }
        // Kamera je vždy tmavá; sdílené části (řádek karty, tlačítka) berou barvy z prostředí.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: scan.batch.items.count) { old, new in new > old }
        .onAppear { scan.model = model }
        .environment(\.cardZoomChanged, { isZoomed in scan.paused = isZoomed })
        .task(id: scan.batch.items.count) { await confirmLastCard() }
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
                    .foregroundStyle(Color(hex: 0xF3E6C8))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                roundButton(torch ? "Zhasnout" : "Posvítit", systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill") {
                    torch.toggle()
                }
            }
            Text(loreText)
                .font(.lore(16))
                .foregroundStyle(Color(hex: 0xD8C49C))
                .multilineTextAlignment(.center)
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                targetMenu
                foilToggle
                PhotoScanButton(scan: scan)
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
                    Text("Ukládat do").foregroundStyle(Color(hex: 0xBFA67A))
                }
                Text(targetTitle).foregroundStyle(Color(hex: 0xEDE2CC))
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Color(hex: 0xD9A653))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(Color(hex: 0x1C1610, opacity: 0.9)))
            .overlay(Capsule().strokeBorder(Color(hex: 0xD9A653, opacity: 0.3), lineWidth: 1))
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

    /// Potvrzení poslední karty přes rámeček na 1,8 s, se zvukem. Další karta ho nahradí.
    private func confirmLastCard() async {
        guard let item = scan.batch.items.last, item.id != confirmedId, scan.waitingForChoice == nil else { return }
        AudioServicesPlaySystemSound(1057)
        withAnimation(.spring(duration: 0.25)) { confirmedId = item.id }
        try? await Task.sleep(for: .milliseconds(1800))
        guard !Task.isCancelled, confirmedId == item.id else { return }
        withAnimation(.easeOut(duration: 0.3)) { confirmedId = nil }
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
                    ProgressView().tint(Color(hex: 0xD9A653)).padding(.bottom, 16)
                }
            }
            .overlay {
                if scan.cameraDenied {
                    Text("Povol Kartičkám fotoaparát v Nastavení → Soukromí → Fotoaparát.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color(hex: 0xF3E6C8))
                        .padding()
                }
            }
            .overlay {
                if let item = scan.batch.items.last, item.id == confirmedId {
                    ScanConfirmation(item: item, destination: item.destination.map(destinationTitle))
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .padding(.top, 8)
            .overlay(alignment: .bottom) {
                if let hint = scan.hint {
                    Text(hint)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: 0xF3E6C8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black.opacity(0.7)))
                        .offset(y: 40)
                }
            }
    }

}

extension ScanScreen {
    // MARK: - Panel dole

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let waiting = scan.waitingForChoice {
                ChoosePanel(item: waiting, decks: model.library.decks) { destination in
                    scan.choose(destination, for: waiting.id)
                } onDiscard: {
                    scan.remove(waiting.id)
                }
            } else if let item = scan.lastItem {
                LastCardPanel(
                    item: item, destination: item.destination.map(destinationTitle),
                    onFoil: { scan.toggleFoil(item.id) }, onReplace: { scan.replace(item.id, with: $0) },
                    onUndo: { scan.remove(item.id) }
                )
            } else {
                Text("Zatím žádná karta. Přilož první kartu do rámečku, jménem nahoru.")
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: 0xB9AE9F))
            }
            if !scan.batch.items.isEmpty {
                if !typeSize.isAccessibilitySize, scan.waitingForChoice == nil { recentStrip }
                footer
            }
        }
        .padding(16)
        // Panel si vezme svou výšku (náhledy karet se jinak smrsknou); ustoupí rámeček kamery.
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x16100B, opacity: 0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color(hex: 0xD9A653, opacity: 0.4), lineWidth: 1)
                )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var recentStrip: some View {
        let recent = Array(scan.batch.items.suffix(5).reversed())
        let more = scan.batch.items.count - recent.count
        return HStack(spacing: 8) {
            ForEach(recent) { item in
                CardImage(url: item.card.imageSmall, name: item.card.printedName ?? item.card.name)
                    .frame(width: 40)
                    .overlay(alignment: .bottomTrailing) { LanguageBadge(item.card.lang).offset(x: 4, y: 4) }
            }
            if more > 0 {
                Text("+ \(more) dalších")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(hex: 0xBFA67A))
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posledních \(recent.count) karet")
    }

    private var footer: some View {
        // Velké písmo: pod sebou, jinak se text i tlačítko zkrátí na „Hot…“.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Naskenováno: \(scan.batch.cardCount) karet")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color(hex: 0xF3E6C8))
                Text(footerDetail)
                    .font(.footnote)
                    .foregroundStyle(Color(hex: 0xBFA67A))
            }
            Spacer(minLength: 0)
            Button(scan.batch.target.isQuick || scan.batch.items(for: .newDeck).isEmpty ? "Hotovo" : "Hotovo, uložit balíček") {
                if scan.batch.target.isQuick {
                    scan.finishQuick()
                    dismiss()
                } else {
                    reviewing = true
                }
            }
            .buttonStyle(.gold)
            .disabled(scan.waitingForChoice != nil)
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
            .foregroundStyle(Color(hex: 0xF3EEE7))
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color(hex: 0x1E1A16, opacity: 0.7)))
    }
}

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

private struct LastCardPanel: View {
    let item: ScanItem
    let destination: String?
    let onFoil: () -> Void
    let onReplace: (CardPrinting) -> Void
    let onUndo: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScannedCardRow(item: item)
            HStack {
                if let destination {
                    Label("Přidáno: \(destination)", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.kartickyPositive)
                }
                Spacer()
                if let price = entryPrice(
                    CardEntry(key: item.id, card: item.card, quantity: 1, finish: item.finish, addedAt: nil), .eur
                ) {
                    Text(formatPrice(price, .eur))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color(hex: 0xF0CF8A))
                }
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(action: onFoil) {
                    Label("Foil", systemImage: item.finish == .foil ? "sparkles" : "circle.dashed")
                }
                .buttonStyle(ScanChipStyle(selected: item.finish == .foil))
                AlternativesMenu(item: item, onReplace: onReplace)
                Button("Vrátit", systemImage: "arrow.uturn.backward", action: onUndo)
                    .buttonStyle(ScanChipStyle())
            }
        }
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

/// Režim „Vybrat u každé karty“: kam s právě naskenovanou kartou.
private struct ChoosePanel: View {
    let item: ScanItem
    let decks: [Deck]
    let onChoose: (ScanDestination) -> Void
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
                .foregroundStyle(Color(hex: 0xF3E6C8))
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
            Button("Zahodit", systemImage: "xmark", role: .destructive, action: onDiscard)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(hex: 0xB9AE9F))
        }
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
