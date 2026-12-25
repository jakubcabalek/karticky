import KartickyCore
import KartickyUI
import SwiftUI

/// „Spočítat boj“: zadáš, co leží na stole (tvoje a soupeřovy bytosti, aury, anthemy, žetony,
/// zranění, tapnutí), a engine dohraje boj. Když útočíš ty, ukáže nejlepší útoky i s tím, jak
/// nejspíš zablokuje soupeř; když útočí soupeř, ukáže nejlepší bloky. Počítá se bez kouzel z ruky.
/// Je to první krok k rozboru boje z fotky stolu: fotka později jen vyplní tenhle stůl.
struct CombatCalculatorScreen: View {
    @State private var board: CombatBoard
    @State private var mode: Mode = .attack
    /// Kdo útočí (u „Útočíš“ jen když chceš spočítat vlastní útok místo nejlepšího).
    @State private var attackers: Set<Int> = []
    @State private var adding: Int?
    @State private var editing: Int?
    @State private var results: [CombatOutcome] = []
    @State private var gaps: [CombatGap] = []
    @State private var computing = false
    @State private var nextId = 1
    /// Souhrn posledního čtení fotky stolu.
    @State private var photoNote: String?

    enum Mode: String, CaseIterable, Identifiable {
        case attack, defend
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .attack: "Útočíš ty"
            case .defend: "Útočí soupeř"
            }
        }
    }

    /// Z rozcestníku „Vyfotit boj“: hned otevřít fotoaparát.
    private let opensCamera: Bool

    /// Zadaný stůl drží rozcestník Hry, takže přežije návrat zpátky.
    @Binding private var saved: CombatBoard?

    private static let emptyBoard = CombatBoard(players: [.init(name: "Ty", life: 40), .init(name: "Soupeř", life: 40)], pieces: [])

    init(saved: Binding<CombatBoard?> = .constant(nil), opensCamera: Bool = false) {
        _saved = saved
        let start = saved.wrappedValue ?? Self.emptyBoard
        // Rozpracovaný stůl se jen ukáže; fotoaparát se sám otevírá, když ještě není co ukázat.
        self.opensCamera = opensCamera && start.pieces.isEmpty
        _board = State(initialValue: start)
        _nextId = State(initialValue: (start.pieces.map(\.id).max() ?? 0) + 1)
    }

    private var attackerSeat: Int { mode == .attack ? 0 : 1 }

    var body: some View {
        ScrollViewReader { scroller in
            list
                .onChange(of: results.isEmpty) { _, empty in
                    guard !empty else { return }
                    withAnimation { scroller.scrollTo("results", anchor: .top) }
                }
        }
    }

    private var list: some View {
        List {
            ScreenHeader("Spočítat boj", lore: "Kdo s kým a jak to dopadne", compact: true)
                .kartickyHeaderRow()
            Section {
                Picker("Kdo útočí", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .kartickyRow()
            }
            Section {
                TablePhotoButton(board: $board, firstId: { nextId }, done: { note in
                    nextId = (board.pieces.map(\.id).max() ?? 0) + 1
                    attackers = []
                    photoNote = note
                    // Z fotky rovnou výsledek: stůl jde pak opravit a přepočítat.
                    if canCompute { Task { await compute() } }
                }, opensCamera: opensCamera)
                .kartickyRow()
            } footer: {
                if let photoNote {
                    Text(verbatim: photoNote + ". " + String(localized: "Zkontroluj stůl: ťuknutím na kartu ji opravíš nebo přesuneš."))
                } else {
                    Text("Vyfoť stůl ze své strany: tvoje karty dole, soupeřovy naproti, tapnuté na šířku.")
                }
            }
            side(0, title: "Tvůj stůl")
            side(1, title: "Soupeřův stůl")
            Section {
                Button {
                    Task { await compute() }
                } label: {
                    Label(buttonTitle, systemImage: "bolt.shield")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.gold)
                .disabled(computing || !canCompute)
                .listRowBackground(Color.clear)
            } footer: {
                Text(hint)
            }
            if computing {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
            if !gaps.isEmpty {
                Section {
                    ForEach(gaps, id: \.self) { gap in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(gap.card).font(.footnote.weight(.semibold))
                            ForEach(gap.sentences, id: \.self) { sentence in
                                Text(sentence).font(.footnote).foregroundStyle(Color.kartickyMuted)
                            }
                        }
                    }
                } header: {
                    Text("S tímhle výpočet nepočítá")
                } footer: {
                    Text("Bojový text těchhle karet engine nečte, výsledek u nich nemusí sedět.")
                }
                .kartickyRow()
            }
            Color.clear.frame(height: 0).listRowBackground(Color.clear).id("results")
            ForEach(Array(results.enumerated()), id: \.offset) { index, outcome in
                Section {
                    CombatOutcomeView(outcome: outcome, board: board)
                } header: {
                    Ornament(verbatim: index == 0 ? String(localized: "Nejlepší") : String(localized: "Varianta \(index + 1)"))
                }
                .kartickyRow()
            }
            Text("Data o kartách: Scryfall. Počítá se bez kouzel a schopností z ruky a bez rozhodnutí během boje.")
                .font(.footnote)
                .foregroundStyle(Color.kartickyMuted)
                .listRowBackground(Color.clear)
        }
        .kartickyList()
        .kartickyNavigationTitle("Spočítat boj")
        .toolbar(.visible, for: .navigationBar)
        .onChange(of: mode) {
            attackers = []
            results = []
        }
        .onChange(of: board) {
            results = []
            saved = board
        }
        .clearTableButton(isEmpty: board == Self.emptyBoard) {
            board = Self.emptyBoard
            attackers = []
            gaps = []
            photoNote = nil
        }
        .sheet(item: Binding(get: { adding.map { IntItem(value: $0) } }, set: { adding = $0?.value })) { item in
            InteractionCardPicker(title: item.value == 0 ? "Tvoje karta" : "Soupeřova karta") { card in
                add(card, to: item.value)
            }
        }
        .sheet(item: Binding(get: { editing.map { IntItem(value: $0) } }, set: { editing = $0?.value })) { item in
            if let index = board.pieces.firstIndex(where: { $0.id == item.value }) {
                PieceEditor(piece: $board.pieces[index], hosts: board.pieces.filter { $0.id != item.value && $0.card.isCreatureCard }) {
                    board.pieces.removeAll { $0.id == item.value || $0.attachedTo == item.value }
                    attackers.remove(item.value)
                    editing = nil
                }
            }
        }
    }

    private var buttonTitle: LocalizedStringKey {
        switch mode {
        case .attack: attackers.isEmpty ? "Najít nejlepší útok" : "Jak soupeř zablokuje"
        case .defend: "Najít nejlepší bloky"
        }
    }

    private var hint: LocalizedStringKey {
        switch mode {
        case .attack: "Bez vybraných útočníků zkusí všechny útoky. Klepnutím na ⚔︎ vybereš vlastní útok."
        case .defend: "Klepnutím na ⚔︎ označ, kdo na tebe útočí."
        }
    }

    private var canCompute: Bool {
        mode == .attack ? board.pieces.contains { $0.controller == 0 } : !attackers.isEmpty
    }

    // MARK: - Stůl

    private func side(_ seat: Int, title: LocalizedStringKey) -> some View {
        Section {
            Stepper(value: $board.players[seat].life, in: -20...999) {
                HStack {
                    Text("Životy")
                    Spacer()
                    Text(verbatim: "\(board.players[seat].life)").monospacedDigit().foregroundStyle(Color.kartickyHeading)
                }
            }
            .kartickyRow()
            ForEach(board.pieces.filter { $0.controller == seat }) { piece in
                pieceRow(piece)
            }
            Button("Přidat kartu", systemImage: "plus") { adding = seat }
                .kartickyRow()
        } header: {
            Ornament(title)
        }
    }

    private func pieceRow(_ piece: CombatBoard.Piece) -> some View {
        let canAttack = piece.controller == attackerSeat && piece.card.isCreatureCard && !piece.tapped
        return HStack(spacing: 12) {
            Button { editing = piece.id } label: {
                CombatCardLabel(card: piece.card, detail: piece.summary(in: board), tapped: piece.tapped)
            }
            .buttonStyle(.plain)
            if canAttack {
                Button {
                    if attackers.contains(piece.id) { attackers.remove(piece.id) } else { attackers.insert(piece.id) }
                    results = []
                } label: {
                    Image(systemName: attackers.contains(piece.id) ? "figure.fencing" : "shield")
                        .font(.title3)
                        .foregroundStyle(attackers.contains(piece.id) ? Color.kartickyAccent : Color.kartickyMuted)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(attackers.contains(piece.id) ? Text("Útočí") : Text("Neútočí"))
            }
        }
        .kartickyRow()
    }

    private func add(_ card: CardPrinting, to seat: Int) {
        // Aura nebo vybavení: připnout k poslední bytosti toho hráče (jde změnit v úpravě).
        let attachable = card.typeLine.contains("Aura") || card.typeLine.contains("Equipment")
        let host = attachable ? board.pieces.last { $0.controller == seat && $0.card.isCreatureCard }?.id : nil
        board.pieces.append(.init(id: nextId, card: card, controller: seat, attachedTo: host))
        nextId += 1
    }

    // MARK: - Výpočet

    private func compute() async {
        computing = true
        defer { computing = false }
        var table = board
        table.attacker = attackerSeat
        let defender = 1 - attackerSeat
        let chosen = attackers.sorted().map { CombatAttack(piece: $0, defender: defender) }
        let mode = mode
        let found = await Task.detached(priority: .userInitiated) { () -> ([CombatOutcome], [CombatGap]) in
            let calculator = CombatCalculator(board: table)
            let outcomes = mode == .attack && chosen.isEmpty
                ? calculator.bestAttacks()
                : calculator.bestBlocks(against: chosen)
            return (outcomes, calculator.combatGaps)
        }.value
        results = found.0
        gaps = found.1
    }
}

/// Číslo (sedadlo nebo kus stolu) jako položka pro `.sheet(item:)`.
struct IntItem: Identifiable {
    let value: Int
    var id: Int { value }
}

/// Karta v řádku stolu nebo ruky: malý obrázek (tapnutá na šířku), jméno a jeden popisek.
struct CombatCardLabel: View {
    let card: CardPrinting
    let detail: String
    var tapped = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            CardImage(CardSummary(entry: CardEntry(key: card.id, card: card, quantity: 1, finish: .nonfoil, addedAt: nil)))
                .frame(width: 36)
                .rotationEffect(tapped ? .degrees(90) : .zero)
                .frame(width: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: card.displayName).font(.body.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Text(verbatim: detail).font(.caption).foregroundStyle(Color.kartickyMuted).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Výsledek

private struct CombatOutcomeView: View {
    let outcome: CombatOutcome
    let board: CombatBoard

    private func name(_ piece: Int) -> String {
        board.pieces.first { $0.id == piece }?.card.displayName ?? "?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if outcome.attacks.isEmpty {
                line("Neútočit", systemImage: "hand.raised")
            } else {
                line("Útočí: \(outcome.attacks.map { name($0.piece) }.joined(separator: ", "))", systemImage: "figure.fencing")
                let blocked = Dictionary(grouping: outcome.blocks, by: \.attacker)
                ForEach(outcome.attacks, id: \.piece) { attack in
                    if let blockers = blocked[attack.piece] {
                        let names = blockers.map { name($0.blocker) }.joined(separator: " + ")
                        line("\(names) blokuje \(name(attack.piece))", systemImage: "shield.fill")
                    } else {
                        line("\(name(attack.piece)) projde", systemImage: "arrow.right")
                    }
                }
            }
            if !outcome.died.isEmpty {
                line("Umře: \(outcome.died.map(name).joined(separator: ", "))", systemImage: "xmark.circle")
            }
            ForEach(board.players.indices, id: \.self) { seat in
                let before = board.players[seat].life
                let after = outcome.life[seat]
                if before != after || outcome.eliminated.contains(seat) {
                    let lost = outcome.eliminated.contains(seat) ? String(localized: " · prohrává") : ""
                    line("\(board.players[seat].name): \(before) → \(after)\(lost)", systemImage: seat == 0 ? "person.fill" : "person")
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func line(_ text: String, systemImage: String) -> some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: systemImage).foregroundStyle(Color.kartickyAccent) }
            .font(.subheadline)
    }
}

// MARK: - Úprava karty na stole

struct PieceEditor: View {
    @Binding var piece: CombatBoard.Piece
    let hosts: [CombatBoard.Piece]
    let remove: () -> Void
    @Environment(\.dismiss) private var dismiss

    private static let keywords: [(String, LocalizedStringKey)] = [
        ("flying", "Flying"), ("reach", "Reach"), ("first strike", "First strike"), ("double strike", "Double strike"),
        ("deathtouch", "Deathtouch"), ("lifelink", "Lifelink"), ("trample", "Trample"), ("vigilance", "Vigilance"),
        ("menace", "Menace"), ("indestructible", "Indestructible"), ("haste", "Haste")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Tapnutá", isOn: $piece.tapped)
                    Toggle("Patří soupeři", isOn: Binding(
                        get: { piece.controller == 1 },
                        set: { piece.controller = $0 ? 1 : 0 }
                    ))
                    if piece.card.isCreatureCard {
                        Toggle("Přišla tento tah (bez haste nemůže útočit)", isOn: $piece.summoningSick)
                        Toggle("Velitel", isOn: $piece.commander)
                    }
                }
                if piece.card.isCreatureCard {
                    Section("Žetony a zranění") {
                        let sign = piece.counters > 0 ? "+" : ""
                        Stepper("Žetony \(sign)\(piece.counters)/\(sign)\(piece.counters)",
                                value: $piece.counters, in: -20...50)
                        Stepper("Zranění \(piece.damage)", value: $piece.damage, in: 0...50)
                    }
                    Section("Do konce tahu") {
                        Stepper("Síla \(piece.powerBonus >= 0 ? "+" : "")\(piece.powerBonus)", value: $piece.powerBonus, in: -20...50)
                        Stepper("Odolnost \(piece.toughnessBonus >= 0 ? "+" : "")\(piece.toughnessBonus)",
                                value: $piece.toughnessBonus, in: -20...50)
                        ForEach(Self.keywords, id: \.0) { keyword in
                            Toggle(keyword.1, isOn: Binding(
                                get: { piece.keywords.contains(keyword.0) },
                                set: { if $0 { piece.keywords.insert(keyword.0) } else { piece.keywords.remove(keyword.0) } }
                            ))
                        }
                    }
                } else {
                    Section("Leží na") {
                        Picker("Leží na", selection: $piece.attachedTo) {
                            Text("Na ničem").tag(Int?.none)
                            ForEach(hosts) { host in Text(verbatim: host.card.displayName).tag(Int?.some(host.id)) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                Section {
                    Button("Odebrat ze stolu", systemImage: "trash", role: .destructive, action: remove)
                }
            }
            .navigationTitle(Text(verbatim: piece.card.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension CardPrinting {
    var displayName: String { printedName ?? name }
    var isCreatureCard: Bool { typeLine.contains("Creature") }
}

extension CombatBoard.Piece {
    /// „3/3 · tapnutá · +1/+1 ×2“, u aury „na Grizzly Bears“.
    func summary(in board: CombatBoard) -> String {
        var parts: [String] = []
        if card.typeLine.contains("Creature") {
            let power = (Int(card.power ?? "") ?? 0) + counters + powerBonus
            let toughness = (Int(card.toughness ?? "") ?? 0) + counters + toughnessBonus
            parts.append(card.power == nil ? card.typeLine : "\(power)/\(toughness)")
        } else if let host = attachedTo, let name = board.pieces.first(where: { $0.id == host })?.card.name {
            parts.append(String(localized: "na \(name)"))
        } else {
            parts.append(card.typeLine)
        }
        if tapped { parts.append(String(localized: "tapnutá")) }
        if damage > 0 { parts.append(String(localized: "zranění \(damage)")) }
        if commander { parts.append(String(localized: "velitel")) }
        if !keywords.isEmpty { parts.append(keywords.sorted().joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}

#if DEBUG
#Preview("Spočítat boj") {
    NavigationStack {
        CombatCalculatorScreen(saved: .constant(CombatBoard(
            players: [.init(name: "Ty", life: 40), .init(name: "Soupeř", life: 12)],
            pieces: [
                .init(id: 1, card: .interactionSample("Darksteel Colossus"), controller: 0),
                .init(id: 2, card: .interactionSample("Darksteel Colossus"), controller: 1, tapped: true)
            ]
        )))
    }
    .environment(AppModel.preview())
    .tint(.kartickyAccent)
}
#endif
