import KartickyCore
import KartickyUI
import SwiftUI

/// Nalezená výhra: použité karty, očíslované kroky, odpověď na soupeřův blok a co před zahráním zkontrolovat.
struct WinPlanScreen: View {
    let plan: WinPlan
    let board: WinBoard
    @State private var blocks: [Int: Int] = [:]
    @State private var walking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: title, compact: true) { EmptyView() }
                cards
                GildedPanel {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                            WinStepRow(number: index + 1, step: step)
                        }
                        afterBlocks
                    }
                }
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                doubts("Zkontroluj na kartě", plan.toCheck, note: "Tyhle věty čtu jen přibližně nebo vůbec.")
                doubts("Čím může soupeř odpovědět", plan.responses, note: "Schopnosti na jeho stole, výhra s nimi nepočítá.")
                Text("Data o kartách: Scryfall")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Najdi výhru")
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            Button { walking = true } label: {
                Text("Ukázat krok za krokem").multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.gold)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .sheet(isPresented: $walking) { WinWalkthrough(plan: plan) }
    }

    private var names: String {
        plan.defeated.map { board.table.players[$0].name }.formatted(.list(type: .and))
    }

    private var title: Text {
        plan.endsGame ? Text("Máš výhru v tomhle tahu") : Text("V tomhle tahu vyřadíš: \(names)")
    }

    private var summary: LocalizedStringKey {
        let life = plan.defeated.first.map { board.table.players[$0].life } ?? 0
        let lives = "\(life) " + czechPlural(life, "život", "životy", "životů")
        return plan.replies.isEmpty
            ? "Soupeř má \(lives). Nepočítá s tím, co má v ruce."
            : "Soupeř má \(lives). Vyjde to, ať zablokuje jakkoli. Nepočítá s tím, co má v ruce."
    }

    // MARK: - Použité karty

    /// Karty, o kterých plán mluví (jména v krocích jsou jména karet).
    private var texts: [String] { (plan.steps + plan.replies.flatMap(\.steps)).map(\.text) }

    private func used(_ card: CardPrinting) -> Bool {
        texts.contains { $0.contains(card.displayName) || $0.contains(card.name) }
    }

    @ViewBuilder private var cards: some View {
        let table = board.table.pieces.filter { $0.controller == 0 && used($0.card) }
        let hand = board.hand.filter { used($0.card) }
        if !table.isEmpty {
            tiles("Ze stolu", table.map { ($0.id, $0.card) })
        }
        if !hand.isEmpty {
            tiles("Z ruky", hand.map { ($0.id, $0.card) })
        }
    }

    private func tiles(_ title: LocalizedStringKey, _ cards: [(id: Int, card: CardPrinting)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Ornament(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(cards, id: \.id) { item in
                        CardImage(CardSummary(entry: CardEntry(
                            key: item.card.id, card: item.card, quantity: 1, finish: .nonfoil, addedAt: nil
                        )))
                        .frame(width: 84)
                        .accessibilityLabel(Text(verbatim: item.card.displayName))
                    }
                }
            }
        }
    }

    // MARK: - Po blocích

    @ViewBuilder private var afterBlocks: some View {
        if let common = plan.commonReply {
            ForEach(Array(common.enumerated()), id: \.offset) { index, step in
                WinStepRow(number: plan.steps.count + index + 1, step: step)
            }
        } else {
            Divider()
            WinBlockPicker(plan: plan, blocks: $blocks)
            WinReplySteps(plan: plan, blocks: blocks)
        }
    }

    @ViewBuilder
    private func doubts(_ title: LocalizedStringKey, _ items: [WinPlan.Doubt], note: LocalizedStringKey) -> some View {
        if !items.isEmpty {
            GildedPanel {
                VStack(alignment: .leading, spacing: 10) {
                    Ornament(title)
                    Text(note).font(.footnote).foregroundStyle(Color.kartickyLore)
                    ForEach(items, id: \.self) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.card).font(.subheadline.weight(.semibold)).foregroundStyle(Color.kartickyHeading)
                            Text(verbatim: item.text).font(.footnote).foregroundStyle(Color.kartickyMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// Krok s číslem v barevném kolečku.
private struct WinStepRow: View {
    let number: Int
    let step: WinStep
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 28

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.kartickyAccent)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.kartickyAccent.opacity(0.18)))
            Text(verbatim: step.text)
                .font(.body)
                .foregroundStyle(Color.kartickyHeading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// „Jak soupeř zablokoval?“: ke každému blokaři útočník, kterého blokuje.
private struct WinBlockPicker: View {
    let plan: WinPlan
    @Binding var blocks: [Int: Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Jak soupeř zablokoval?").font(.headline).foregroundStyle(Color.kartickyHeading)
            Text("Podle toho se liší, co zahrát potom.").font(.footnote).foregroundStyle(Color.kartickyLore)
            ForEach(plan.blockers.filter { !$0.canBlock.isEmpty }) { blocker in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: label(blocker, among: plan.blockers))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.kartickyHeading)
                    Picker(selection: Binding(get: { blocks[blocker.id] }, set: { blocks[blocker.id] = $0 })) {
                        Text("Neblokuje").tag(Int?.none)
                        ForEach(plan.attackers.filter { blocker.canBlock.contains($0.id) }) { attacker in
                            Text("Blokuje: \(label(attacker, among: plan.attackers))").tag(Int?.some(attacker.id))
                        }
                    } label: {
                        Text(verbatim: blocker.name)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(minHeight: 44)
                }
            }
        }
    }

    /// Dvě stejná jména se rozliší pořadím.
    private func label(_ fighter: WinPlan.Fighter, among all: [WinPlan.Fighter]) -> String {
        let same = all.filter { $0.name == fighter.name }
        guard same.count > 1, let index = same.firstIndex(where: { $0.id == fighter.id }) else { return fighter.name }
        return "\(fighter.name) (\(index + 1).)"
    }
}

private extension WinPlan {
    func reply(to blocks: [Int: Int]) -> WinReply? {
        reply(to: blocks.map { WinReply.Block(blocker: $0.key, attacker: $0.value) })
    }
}

/// Kroky po vybraném bloku.
private struct WinReplySteps: View {
    let plan: WinPlan
    let blocks: [Int: Int]

    var body: some View {
        if let reply = plan.reply(to: blocks) {
            if reply.steps.isEmpty {
                Text("Nic dalšího není potřeba, útok stačí.").font(.body).foregroundStyle(Color.kartickyHeading)
            }
            ForEach(Array(reply.steps.enumerated()), id: \.offset) { index, step in
                WinStepRow(number: plan.steps.count + index + 1, step: step)
            }
        } else {
            Text("Takhle blokovat nejde.").font(.body).foregroundStyle(Color.kartickyWarning)
        }
    }
}

// MARK: - Krok za krokem

/// Jeden krok na obrazovku, ať se dá hrát s telefonem na stole. Po útoku se zeptá na bloky.
struct WinWalkthrough: View {
    private enum Page {
        case step(WinStep)
        case blocks
        case won
    }

    let plan: WinPlan
    @State private var index: Int
    @State private var blocks: [Int: Int] = [:]
    @Environment(\.dismiss) private var dismiss

    init(plan: WinPlan, index: Int = 0) {
        self.plan = plan
        _index = State(initialValue: index)
    }

    private var pages: [Page] {
        var pages = plan.steps.map(Page.step)
        if !plan.replies.isEmpty { pages.append(.blocks) }
        let after = plan.commonReply ?? plan.reply(to: blocks)?.steps ?? []
        return pages + after.map(Page.step) + [.won]
    }

    /// Nemožný blok: dál to nepustí, dokud se neopraví.
    private var impossible: Bool { plan.commonReply == nil && plan.reply(to: blocks) == nil }

    var body: some View {
        let pages = pages
        let current = min(index, pages.count - 1)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ProgressView(value: Double(current + 1), total: Double(pages.count))
                        .tint(Color.kartickyAccent)
                        .accessibilityLabel("Postup")
                        .accessibilityValue(Text("Krok \(current + 1) z \(pages.count)"))
                    content(pages[current])
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .kartickyScreenBackground()
            .safeAreaInset(edge: .bottom) { controls(last: current == pages.count - 1, current: current, page: pages[current]) }
            .navigationTitle("Krok za krokem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { dismiss() } }
            }
        }
    }

    @ViewBuilder private func content(_ page: Page) -> some View {
        switch page {
        case .step(let step):
            big(Text(verbatim: step.text))
        case .blocks where plan.commonReply == nil:
            WinBlockPicker(plan: plan, blocks: $blocks)
            if impossible { Text("Takhle blokovat nejde.").foregroundStyle(Color.kartickyWarning) }
        case .blocks:
            big(Text("Teď soupeř blokuje"))
            Text("Ať zablokuje jakkoli, pokračuješ stejně.").foregroundStyle(Color.kartickyLore)
        case .won:
            big(plan.endsGame ? Text("A je to, máš vyhráno") : Text("Soupeř je ze hry"))
            if !plan.attackers.isEmpty {
                Text("Jestli ještě neproběhlo zranění z boje, dohraj ho.").foregroundStyle(Color.kartickyLore)
            }
        }
    }

    private func big(_ text: Text) -> some View {
        text
            .font(.cinzel(28, relativeTo: .title))
            .foregroundStyle(Color.kartickyHeading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func controls(last: Bool, current: Int, page: Page) -> some View {
        HStack(spacing: 12) {
            if current > 0 {
                Button("Zpět") { index = current - 1 }
                    .foregroundStyle(Color.kartickyAccent)
                    .frame(minWidth: 72, minHeight: 48)
            }
            Button { if last { dismiss() } else { index = current + 1 } } label: {
                Text(last ? "Hotovo" : "Další").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.gold)
            .disabled(blocked(page))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func blocked(_ page: Page) -> Bool {
        if case .blocks = page { impossible } else { false }
    }
}

#if DEBUG
#Preview("Výhra") {
    if case .found(let plan) = WinFinder(board: .sample).search() {
        NavigationStack { WinPlanScreen(plan: plan, board: .sample) }.tint(.kartickyAccent)
    }
}
#endif
