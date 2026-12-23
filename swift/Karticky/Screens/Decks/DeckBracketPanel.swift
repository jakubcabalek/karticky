import KartickyCore
import KartickyUI
import SwiftUI

/// Hodnocení Commander balíčku podle bracketů: co říkají pravidla (Game Changery, ničení zemí,
/// extra tahy, kombinace dvou karet) a simulace 400 her herním enginem proti skutečným preconům.
struct DeckBracketPanel: View {
    let deck: Deck
    /// Simulace pro testy a náhledy; jinak se spočítá na pozadí.
    var precomputed: BracketSimulation?
    @Environment(AppModel.self) private var model
    @State private var simulation: BracketSimulation?
    @State private var showsDetails = false
    @State private var showsGames = false
    /// Stůl čtyř hráčů (4), nebo duel 1 na 1 (2). Volba se pamatuje.
    @AppStorage("bracketSimulationPlayers") private var players = 4

    var body: some View {
        let assessment = assessBracket(deck)
        let simulated = precomputed ?? simulation
        let verdict = max(assessment.minimum, simulated?.playsLike ?? assessment.minimum)
        VStack(alignment: .leading, spacing: 14) {
            Text("Bracket")
                .font(.cinzel(17, relativeTo: .headline))
                .foregroundStyle(Color.kartickyHeading)
            header(verdict)
            summary(assessment, simulated: simulated, verdict: verdict)
            powerSection(deckPower(deck, assessment: assessment))
            rules(assessment)
            simulationSection(simulated)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gildedPanel()
        .task(id: SimulationKey(deck: deck, players: players)) {
            guard precomputed == nil else { return }
            simulation = nil
            let deck = deck
            let players = players
            let own = ownCommanderOpponents(for: deck, in: model.library.decks)
            simulation = await Task.detached(priority: .utility) { simulateBrackets(deck, players: players, own: own) }.value
        }
    }

    private func header(_ bracket: Int) -> some View {
        let name = bracketName(bracket)
        return HStack(alignment: .center, spacing: 14) {
            Text(verbatim: "\(bracket)")
                .font(.cinzel(34, relativeTo: .largeTitle))
                .foregroundStyle(Color.kartickyPrice)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.kartickyChip))
                .overlay(Circle().strokeBorder(Color.kartickyGoldLine, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Bracket \(bracket) · \(name.czech)")
                    .font(.headline)
                    .foregroundStyle(Color.kartickyHeading)
                Text(verbatim: name.english)
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func summary(_ assessment: BracketAssessment, simulated: BracketSimulation?, verdict: Int) -> some View {
        Text(verbatim: bracketDescription(verdict))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        if let simulated, simulated.playsLike > assessment.minimum {
            note(
                "Podle karet by stačil Bracket \(assessment.minimum), ale v simulaci hraje jako Bracket \(simulated.playsLike). "
                    + "Hlas u stolu raději \(verdict).",
                warning: true
            )
        } else if let simulated, simulated.playsLike < assessment.minimum {
            note(
                "Hraje spíš jako Bracket \(simulated.playsLike), ale karty ho podle pravidel řadí aspoň do \(assessment.minimum).",
                warning: false
            )
        }
        if verdict == 2 {
            note(
                "Bracket 1 z karet poznat nejde: je pro balíčky postavené hlavně kolem tématu. Když je to tvůj případ, hlas 1.",
                warning: false
            )
        } else if verdict == 4 {
            note("Jestli je balíček stavěný na soutěžní cEDH metu, patří do Bracketu 5.", warning: false)
        }
    }

    private func note(_ text: String, warning: Bool) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(warning ? Color.kartickyWarning : Color.kartickyMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Síla a co chybí

    private func powerSection(_ power: DeckPower) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Síla balíčku")
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(power.rating)/10")
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyPrice)
                Text(verbatim: power.playstyle.czech)
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyHeading)
                Spacer()
                Text(verbatim: String(format: "průměr many %.1f", power.averageManaValue))
                    .font(.caption)
                    .foregroundStyle(Color.kartickyMuted)
            }
            .accessibilityElement(children: .combine)
            roleRow("Ramp", power.ramp)
            roleRow("Lízání karet", power.draw)
            roleRow("Odstraňování a interakce", power.removal)
            if !power.fastMana.isEmpty {
                Text(verbatim: "Rychlá mana: \(power.fastMana.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(power.advice, id: \.self) { advice in
                Label {
                    Text(verbatim: advice).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb.fill").foregroundStyle(Color.kartickyWarning)
                }
                .font(.footnote)
            }
            Text("Síla se počítá z karet: křivka, rychlá mana, tutory, Game Changery, kombinace, ramp, lízání a odstraňování.")
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func roleRow(_ title: LocalizedStringKey, _ role: DeckRoleCount) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: role.isShort ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(role.isShort ? Color.kartickyWarning : Color.kartickyPositive)
            }
            Spacer()
            Text(verbatim: "\(role.count) z ~\(role.recommended)")
                .monospacedDigit()
                .foregroundStyle(role.isShort ? Color.kartickyWarning : Color.kartickyMuted)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

}

extension DeckBracketPanel {
    // MARK: - Pravidla

    private func rules(_ assessment: BracketAssessment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Podle pravidel")
            ruleRow(
                "Game Changery", value: "\(assessment.gameChangers.count)",
                ok: assessment.gameChangers.isEmpty, cards: assessment.gameChangers,
                hint: "V Bracketu 1–2 žádný, ve 3 nejvýš 3, od 4 bez omezení."
            )
            ruleRow(
                "Ničení zemí ve velkém", value: "\(assessment.massLandDenial.count)",
                ok: assessment.massLandDenial.isEmpty, cards: assessment.massLandDenial,
                hint: "Karty, které ničí, vracejí, klepou nebo mění mnoho zemí všem hráčům. Až od Bracketu 4."
            )
            ruleRow(
                "Extra tahy", value: "\(assessment.extraTurns.count)",
                ok: assessment.extraTurns.count <= 2, cards: assessment.extraTurns,
                hint: "V Bracketu 2–3 jen málo a ne opakovaně za sebou. Appka bere 3 karty jako Bracket 3, 5 jako 4."
            )
            ruleRow(
                "Kombinace dvou karet", value: "\(assessment.combos.count)",
                ok: assessment.combos.isEmpty,
                cards: assessment.combos.map { "\($0.cards.joined(separator: " + ")): \($0.result)" },
                hint: """
                    V Bracketu 1–2 žádné záměrné, ve 3 ne v brzké fázi hry, od 4 bez omezení. \
                    Za brzkou appka bere kombinaci, jejíž karty stojí dohromady nejvýš 5 many.
                    """
            )
            rulesFooter(assessment)
        }
    }

    /// Tutory (bez omezení), poznámka k bracketům a zdroje u Wizards.
    @ViewBuilder
    private func rulesFooter(_ assessment: BracketAssessment) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Tutory")
            Spacer()
            Text(verbatim: "\(assessment.tutors.count)")
                .monospacedDigit()
                .foregroundStyle(Color.kartickyMuted)
        }
        .font(.subheadline)
        Text("Tutory brackety od 21. 10. 2025 neomezují; ty nejsilnější jsou mezi Game Changery.")
            .font(.caption)
            .foregroundStyle(Color.kartickyMuted)
        Text("""
            Brackety jsou vodítko pro domluvu před hrou, ne přísná pravidla: rozhoduje, jak balíček opravdu hraje. \
            Precon nemá bracket automaticky (od 21. 10. 2025 už Bracket 2 není „úroveň preconů“), \
            hodnotí se stejně jako každý jiný balíček.
            """)
            .font(.caption)
            .foregroundStyle(Color.kartickyMuted)
            .fixedSize(horizontal: false, vertical: true)
        Text(verbatim: "Seznam Game Changerů (53 karet) podle Wizards of the Coast, stav \(gameChangersUpdated).")
            .font(.caption)
            .foregroundStyle(Color.kartickyMuted)
        Link("Pravidla bracketů (Wizards, 21. 10. 2025)", destination: bracketRulesSource)
            .font(.caption.weight(.semibold))
            .tint(Color.kartickyAccent)
        Link("Poslední změna Game Changerů (Wizards, 9. 2. 2026)", destination: gameChangersSource)
            .font(.caption.weight(.semibold))
            .tint(Color.kartickyAccent)
    }

    private func ruleRow(_ title: LocalizedStringKey, value: String, ok: Bool, cards: [String], hint: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? Color.kartickyPositive : Color.kartickyWarning)
                }
                Spacer()
                Text(verbatim: value)
                    .monospacedDigit()
                    .foregroundStyle(ok ? Color.kartickyMuted : Color.kartickyWarning)
            }
            .font(.subheadline.weight(.semibold))
            if !cards.isEmpty {
                Text(verbatim: cards.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyLore)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(hint)
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Simulace

    private var modePicker: some View {
        Picker("Jak hrát", selection: $players) {
            Text("Stůl čtyř").tag(4)
            Text("Duel 1 na 1").tag(2)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private func simulationSection(_ simulated: BracketSimulation?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ornament("Simulace her")
            if precomputed == nil { modePicker }
            if let simulated {
                Text(verbatim: simulationIntro(simulated))
                    .font(.footnote)
                    .foregroundStyle(Color.kartickyMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(simulated.matchups, id: \.bracket) { matchup in
                    matchupRow(matchup, fair: simulated.fairWinRate)
                }
                if let note = simulated.matchupNote {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = simulated.unsupportedNote {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Hraje jako")
                    Spacer()
                    Text(verbatim: "Bracket \(simulated.playsLike)")
                        .foregroundStyle(Color.kartickyPrice)
                }
                .font(.subheadline.weight(.semibold))
                simulationStats(simulated)
                if !simulated.games.isEmpty {
                    Button("Projít odehrané hry") { showsGames = true }
                        .buttonStyle(.kartickyQuiet)
                        .sheet(isPresented: $showsGames) { SimulatedGamesSheet(entries: gameEntries(simulated)) }
                }
                unreadCards(simulated.unreadCards)
                howItWorks
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Simuluji 400 her…")
                        .font(.footnote)
                        .foregroundStyle(Color.kartickyMuted)
                }
            }
        }
    }

    private func simulationIntro(_ simulated: BracketSimulation) -> String {
        "\(simulated.totalGames) her \(simulated.players == 2 ? "v duelu 1 na 1" : "u stolu čtyř hráčů") proti "
            + "\(simulated.opponentDecks - simulated.ownDecks) soupeřům"
            + (simulated.ownDecks > 0 ? " a \(simulated.ownDecks) tvým commander balíčkům" : "")
            + ". Bracket 2 jsou oficiální precony, Bracket 3 precony vylepšené o lepší ramp, odstraňování, lízání, "
            + "silné bytosti a tři Game Changery. Výsledky jsou podle nejsilnějšího soupeře u stolu. "
            + "Všechny hráče hraje stejná AI podle pravidel. "
            + "Vyrovnaný balíček vyhraje kolem \(simulated.players == 2 ? "50" : "25") % her."
    }

    @ViewBuilder
    private func simulationStats(_ simulated: BracketSimulation) -> some View {
        if simulated.players > 2 {
            Text(verbatim: "Průměrné umístění \(decimal(simulated.averagePlace)) ze \(simulated.players).")
                .font(.footnote)
        }
        if let turn = simulated.typicalFinishTurn {
            Text(verbatim: "Když vyhraje, obvykle v \(turn). tahu.")
                .font(.footnote)
        } else {
            Text("V simulaci nevyhrál ani jednou.")
                .font(.footnote)
        }
        if simulated.manaPerTurn > 0 {
            Text(verbatim: "Za tah utratí \(decimal(simulated.manaPerTurn)) many (soupeři "
                + "\(decimal(simulated.opponentManaPerTurn))) a lízne \(decimal(simulated.cardsPerTurn)) karty "
                + "(soupeři \(decimal(simulated.opponentCardsPerTurn))).")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        if simulated.comboWins > 0 {
            Text(verbatim: "Kombinací dvou karet vyhrál \(simulated.comboWins)× z \(simulated.totalGames) her.")
                .font(.footnote)
        }
    }

    private var howItWorks: some View {
        DisclosureGroup("Jak simulace počítá", isExpanded: $showsDetails) {
            Text("""
                Herní engine odehraje celé hry čtyř nebo dvou hráčů: tahy, země a mana v barvách, velitel s daní, zásobník s protikouzly, \
                spouštěné schopnosti, boj s blokováním (flying, first strike, trample, deathtouch, lifelink …), 21 zranění \
                od velitele, žetony, vybavení a kombinace dvou karet. Karty čte z jejich anglického textu. Všechny hráče \
                hraje stejná AI: hraje po křivce, odstraňuje největší hrozby, šetří protikouzla na silná kouzla, útočí, když je to \
                bezpečné nebo smrtící, a blokuje, aby přežila. Před důležitými rozhodnutími (které kouzlo zahrát, kým a na koho \
                útočit) si každou možnost zkusmo dohraje až do svého dalšího tahu, včetně odpovědí a protiútoků soupeřů, a vybere \
                tu, po které je na tom nejlíp. Cizí ruce a pořadí knihoven přitom nezná, jen odhaduje. Není to profesionální hráč \
                a neblafuje. \
                Soupeři z Bracketu 2 jsou skutečné precony (decklisty z MTGJSON). Soupeři z Bracketu 3 jsou precony \
                vylepšené tak, jak to dělají hráči: 24 nejslabších karet nahradí osvědčené staply, silné bytosti a tři \
                Game Changery. K tomu tvoje další commander balíčky, každý s bracketem podle svého obsahu. \
                „Hraje jako“ se měří proti stolům čistě z Bracketu 2. Silnější soupeře \
                (třeba cEDH) přidáš tak, že si je uložíš jako balíček. Číslo ± je 95% interval. Kartám ze seznamu níž \
                engine nerozumí celým, takže balíček na nich postavený vyjde slabší, než je.
                """)
                .font(.caption)
                .foregroundStyle(Color.kartickyMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .font(.footnote.weight(.semibold))
        .tint(Color.kartickyAccent)
    }

    private func gameEntries(_ simulated: BracketSimulation) -> [SimulatedGameEntry] {
        let deck = deck
        let players = simulated.players
        let own = ownCommanderOpponents(for: deck, in: model.library.decks)
        return simulated.games.map { game in
            SimulatedGameEntry(id: "\(game.id)", game: game) { replayBracketGame(deck, game: game, players: players, own: own) }
        }
    }

    private struct SimulationKey: Hashable {
        let deck: Deck
        let players: Int
    }

    private func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    /// Karty, které engine nehraje celé: bez nich by výsledek vypadal jistější, než je.
    @ViewBuilder
    private func unreadCards(_ cards: [SimulationCardNote]) -> some View {
        let missing = cards.filter { $0.support == .none }.map(\.name)
        let partial = cards.filter { $0.support == .partial }.map(\.name)
        if !missing.isEmpty {
            note(
                "Těmhle kartám simulace nerozumí a nehraje je: \(missing.prefix(12).joined(separator: ", "))"
                    + (missing.count > 12 ? " a dalších \(missing.count - 12)." : "."),
                warning: true
            )
        }
        if !partial.isEmpty {
            note(
                "Zjednodušeně hraje \(cardsWord(partial.count)): \(partial.prefix(8).joined(separator: ", "))"
                    + (partial.count > 8 ? " a další." : "."),
                warning: false
            )
        }
    }

    private func matchupRow(_ matchup: BracketMatchup, fair: Double) -> some View {
        let rate = matchup.winRate
        let title = matchup.bracket <= 2 ? "Stoly jen s Bracketem 2" : "Stoly s Bracketem \(matchup.bracket)"
        // Barva podle vyrovnaného podílu: 25 % ve čtyřech, 50 % v duelu.
        let tint: Color = rate > fair * 1.6 ? .kartickyWarning : rate < fair * 0.5 ? .kartickyMuted : .kartickyPositive
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title)
                Spacer()
                Text(rate, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                Text(verbatim: "±\(Int(((matchup.confidence.upperBound - matchup.confidence.lowerBound) * 50).rounded())) %")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.kartickyMuted)
            }
            .font(.subheadline)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.kartickyChip)
                    Capsule().fill(tint).frame(width: max(2, proxy.size.width * rate))
                    // Značka vyrovnaného podílu výher.
                    Rectangle()
                        .fill(Color.kartickyHeading.opacity(0.6))
                        .frame(width: 1.5)
                        .offset(x: proxy.size.width * fair)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(title): \(Int((rate * 100).rounded())) % výher"))
    }
}

#if DEBUG
extension BracketSimulation {
    /// Pevný výsledek pro náhledy a snímky (simulace sama běží na pozadí).
    static let preview = BracketSimulation(
        matchups: [BracketMatchup(bracket: 2, games: 210, wins: 61), BracketMatchup(bracket: 3, games: 150, wins: 38),
                   BracketMatchup(bracket: 4, games: 40, wins: 6)],
        typicalFinishTurn: 12, unfinished: 2, comboWins: 0, playsLike: 2, averagePlace: 2.4, opponentDecks: 24,
        unreadCards: [
            SimulationCardNote(name: "Mirage Mirror", support: .none),
            SimulationCardNote(name: "Rogue's Passage", support: .partial),
            SimulationCardNote(name: "Etali, Primal Storm", support: .partial)
        ],
        manaPerTurn: 5.2, opponentManaPerTurn: 4.9, cardsPerTurn: 1.8, opponentCardsPerTurn: 1.7
    )
}

#Preview("Bracket") {
    ScrollView {
        DeckBracketPanel(deck: Library.sample.decks[0], precomputed: .preview)
            .padding()
    }
    .kartickyScreenBackground()
    .environment(AppModel.preview())
}
#endif
