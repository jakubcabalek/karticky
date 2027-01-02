import AudioToolbox
import KartickyCore
import KartickyUI
import SwiftUI

/// Skenování karet: živá kamera přes celou obrazovku, karty se přikládají jedna po druhé (další jde
/// položit rovnou na předchozí) a každá se hned uloží tam, co je napsané nahoře. Nic se nepotvrzuje:
/// křížek jen zavře, „Hotovo“ skenování uzavře a nový balíček otevře. Poslední kartu jde upravit
/// v panelu dole, všechny ostatní v seznamu naskenovaných (`ScanListScreen`).
struct ScanScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLinks) private var links
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scan: ScanController
    @State private var torch = false
    /// iPad kameru v děleném okně vypne, dokud aplikace není sama na displeji.
    @State private var cameraBlocked = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var list: ScanListScreen.Purpose?
    /// „Hotovo“ v seznamu ke kontrole: skener se zavře, až se zavře seznam.
    @State private var finishAfterList = false
    @State private var pickingPhotos = false
    @State private var photos: PhotoScanProgress?
    @State private var askingAboutUnsaved = false
    /// Karta, jejíž potvrzení je právě vidět přes rámeček.
    @State private var confirmedId: String?

    init(scan: ScanController = ScanController()) {
        _scan = State(initialValue: scan)
    }

    var body: some View {
        ZStack {
            camera
            VStack(spacing: 12) {
                header
                frame
                Spacer(minLength: 0)
                panel
            }
        }
        .background(Color(hex: 0x050608))
        .modifier(PhotoScan(scan: scan, isPresented: $pickingPhotos, progress: $photos))
        .sheet(item: $list, onDismiss: listClosed) { purpose in
            ScanListScreen(scan: scan, purpose: purpose) {
                finishAfterList = purpose == .beforeFinish
                list = nil
            }
        }
        .alert("Neuložené karty z minula", isPresented: $askingAboutUnsaved) {
            Button("Uložit") { saveUnsaved() }
            Button("Zahodit", role: .destructive) {
                scan.discard()
                start()
            }
        } message: {
            Text(verbatim: "Minule zůstalo naskenováno a neuloženo: \(cardCount(scan.batch.cardCount)).")
        }
        // Kamera je vždy tmavá; sdílené části (řádek karty, tlačítka) berou barvy z prostředí.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .environment(\.cardZoomChanged, { isZoomed in scan.paused = isZoomed })
        .sensoryFeedback(.success, trigger: scan.batch.items.count) { old, new in new > old }
        // Do nenačtené knihovny se nedá zapsat, skener na ni počká.
        .onChange(of: model.isLoaded, initial: true) { start() }
        .onChange(of: scan.batch.items.count) { old, new in if new > old { confirmLastCard() } }
        .task(id: confirmedId) { await hideConfirmation() }
    }

    private var camera: some View {
        ZStack {
            CardCamera(
                isActive: model.isLoaded && list == nil && !askingAboutUnsaved && !scan.cameraDenied, torch: torch,
                onFrame: { scan.handle($0) }, onDenied: { scan.cameraWasDenied() },
                onTorchUnavailable: {
                    torch = false
                    scan.showHint("Svítilna teď nejde zapnout")
                },
                onBlocked: { cameraBlocked = $0 }
            )
            .accessibilityHidden(true)
            LinearGradient(
                stops: [.init(color: .black.opacity(0.65), location: 0), .init(color: .clear, location: 0.2),
                        .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.8), location: 0.8)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    // MARK: - Hlavička

    private var header: some View {
        HStack(spacing: 10) {
            roundButton("Zavřít", systemImage: "xmark", action: leave)
            Spacer(minLength: 0)
            ScanTargetMenu(scan: scan, decks: model.library.decks)
            Spacer(minLength: 0)
            Menu {
                Toggle("Posvítit", systemImage: "flashlight.on.fill", isOn: $torch)
                Toggle("Skenuju foily", systemImage: "sparkles", isOn: Binding(
                    get: { scan.batch.scanningFoils == true }, set: { scan.setScanningFoils($0) }
                ))
                Button("Vybrat z fotek", systemImage: "photo.on.rectangle") { pickingPhotos = true }
                    .disabled(photos != nil || !model.isLoaded)
            } label: {
                roundIcon("ellipsis")
            }
            .accessibilityLabel("Další možnosti")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func roundButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { roundIcon(systemImage) }
            .accessibilityLabel(title)
    }

    private func roundIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color(hex: 0x101217, opacity: 0.7)))
    }

    // MARK: - Rámeček

    private var frame: some View {
        ScanFrame()
            .frame(maxWidth: sizeClass == .regular ? 400 : 270, maxHeight: sizeClass == .regular ? 557 : 376)
            .overlay(alignment: .bottom) {
                if scan.isIdentifying {
                    ProgressView().tint(Color.kartickyAccentFill).padding(.bottom, 16)
                }
            }
            .overlay {
                if let item = scan.batch.items.last,
                   item.id == confirmedId || (scan.waitingForRemoval && item.id == scan.lastItemId) {
                    ScanConfirmation(
                        item: item, destination: item.destination.map { scanDestinationTitle($0, decks: model.library.decks) },
                        removeCard: scan.waitingForRemoval
                    )
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) { messages.padding(.top, 14) }
            .padding(.top, 4)
    }

    /// Co se právě děje: zakázaný fotoaparát, čtení fotek, rada, zapnuté foily.
    @ViewBuilder private var messages: some View {
        VStack(spacing: 8) {
            if scan.cameraDenied {
                message("Povol Kartičkám fotoaparát v Nastavení → Soukromí → Fotoaparát.")
            }
            if cameraBlocked {
                message(String(
                    localized: "Kamera teď nejde. Otevři Kartičky přes celý displej a zavři ostatní aplikace, které ji používají."
                ))
            }
            if let photos {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    message(String(localized: "Čtu fotku \(photos.current) z \(photos.total)"))
                }
            } else if let hint = scan.hint {
                message(hint)
            }
            if scan.batch.scanningFoils == true {
                message(String(localized: "Ukládám jako foil"))
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.7)))
    }

    // MARK: - Panel dole

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let item = scan.lastItem {
                if typeSize.isAccessibilitySize {
                    // Velké písmo se na výšku nevejde: karta se posouvá, rámeček i Hotovo zůstávají vidět.
                    ScrollView { LastScannedCard(item: item, scan: scan, decks: model.library.decks) }
                        .frame(height: 170)
                } else {
                    LastScannedCard(item: item, scan: scan, decks: model.library.decks)
                }
                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                ScanFooter(batch: scan.batch, isBusy: scan.isIdentifying || photos != nil) {
                    list = .all
                } onDone: {
                    if scan.batch.toCheck.isEmpty { finish() } else { list = .beforeFinish }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Přilož kartu do rámečku")
                        .font(.headline)
                        .foregroundStyle(Color.white)
                    Text("Každá se hned uloží, další polož klidně na ni.")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.68))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        // Panel si vezme svou výšku (náhledy karet se jinak smrsknou); ustoupí rámeček kamery.
        .fixedSize(horizontal: false, vertical: true)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x101217, opacity: 0.92))
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - Začátek a konec

extension ScanScreen {
    private func start() {
        guard model.isLoaded else { return }
        scan.startQuick(into: model)
        askingAboutUnsaved = scan.hasUnsavedCards
    }

    private func saveUnsaved() {
        let items = scan.batch.items
        let deckId = scan.saveUnsavedCards(into: model)
        scan.showHint(deckId == nil ? scanSavedText(items, decks: model.library.decks) : String(localized: "Balíček je uložený"))
        start()
    }

    /// Křížek: všechno už je uložené. Rozdělaný nový balíček nebo karty ke kontrole počkají na příště.
    private func leave() {
        let batch = scan.batch
        if scan.hasUnsavedCards || batch.items.isEmpty && batch.newDeckId == nil {
            dismiss()
        } else if !batch.items.isEmpty, batch.newDeckId != nil || !batch.toCheck.isEmpty {
            let text = scanSavedText(batch.items, decks: model.library.decks)
            links.notify(AppNotice(text, action: .init(title: String(localized: "Pokračovat")) { [links] in links.scan() }))
            dismiss()
        } else {
            finish()
        }
    }

    /// Konec skenování: hlášení, kam karty šly, a nový balíček se rovnou otevře.
    private func finish() {
        let items = scan.batch.items
        let created = scan.finishQuick()
        if !items.isEmpty {
            let text = scanSavedText(items, decks: model.library.decks)
            if let created {
                links.openDeck(created)
                links.notify(AppNotice(text))
            } else {
                links.notify(AppNotice(text, action: openAction(items)))
            }
        }
        dismiss()
    }

    /// „Otevřít“ v hlášení: místo, kam šly všechny karty. Když šly na víc míst, není co otevřít.
    private func openAction(_ items: [ScanItem]) -> AppNotice.Action? {
        let destinations = Set(items.compactMap(\.destination))
        guard destinations.count == 1, let destination = destinations.first else { return nil }
        return .open { [links] in
            switch destination {
            case .collection: links.openCollection(nil)
            case .wishlist: links.openCollection(.wishlist)
            case .deck(let id): links.openDeck(id)
            case .newDeck: break
            }
        }
    }

    private func listClosed() {
        guard finishAfterList else { return }
        finishAfterList = false
        finish()
    }

    /// Potvrzení právě přidané karty přes rámeček na 1,8 s, se zvukem. Další karta ho nahradí.
    /// Při návratu k rozdělané dávce se neukazuje.
    private func confirmLastCard() {
        guard let item = scan.batch.items.last, item.id != confirmedId else { return }
        AudioServicesPlaySystemSound(1057)
        withAnimation(.spring(duration: 0.25)) { confirmedId = item.id }
    }

    private func hideConfirmation() async {
        guard confirmedId != nil else { return }
        try? await Task.sleep(for: .milliseconds(1800))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { confirmedId = nil }
    }
}

#if DEBUG
#Preview {
    ScanScreen(scan: ScanController(store: MemoryScanBatchStore(), batch: .sample()))
        .environment(AppModel.preview())
}

extension ScanBatch {
    /// Dávka pro náhled a snapshoty: tři karty, jedna nejistá.
    static func sample(target: ScanTarget = .quick(.collection)) -> ScanBatch {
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
