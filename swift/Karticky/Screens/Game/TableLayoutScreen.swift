import KartickyCore
import KartickyUI
import SwiftUI

extension TableSeatings {
    /// Rozložení je uložené jen v tomhle telefonu, zvlášť pro každý počet hráčů.
    static let storageKey = "tableSeatings"
}

/// Poměr stran displeje s počítadlem. Telefon leží na výšku, iPad může i na šířku a obrázek
/// stolu musí vypadat stejně jako stůl.
struct TableShape: Equatable {
    /// Šířka ku výšce; `nil` = telefon.
    private let ratio: CGFloat?

    static let phone = TableShape(ratio: nil)

    private init(ratio: CGFloat?) { self.ratio = ratio }

    init(_ size: CGSize) {
        self.init(ratio: size.height > 0 ? (size.width / size.height * 100).rounded() / 100 : nil)
    }

    /// Velikost obrázku: telefon přesně `phone`, jinak co největší do `box`.
    func size(phone: CGSize, box: CGSize) -> CGSize {
        guard let ratio else { return phone }
        let width = min(box.width, box.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }
}

extension EnvironmentValues {
    @Entry var tableShape = TableShape.phone
}

/// Rozložení stolu v Nastavení hry: malý obrázek stolu a kdo kde sedí.
struct TableLayoutRow: View {
    let seating: TableSeating
    let me: Int
    @Environment(\.tableShape) private var shape

    var body: some View {
        let size = shape.size(phone: CGSize(width: 24, height: 40), box: CGSize(width: 34, height: 40))
        HStack(spacing: 12) {
            TableDiagram(layout: seating.layout, mySeat: seating.seat(me: me), spacing: 2)
                .frame(width: size.width, height: size.height)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Rozložení stolu").font(.headline).foregroundStyle(Color.kartickyHeading)
                Text(verbatim: seating.layout.summary(mySeat: seating.seat(me: me)))
                    .font(.subheadline)
                    .foregroundStyle(Color.kartickyMuted)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Výběr, jak hráči sedí kolem telefonu a kde sedím já. Platí hned a zůstává i pro další hry.
struct TableLayoutScreen: View {
    @Environment(GameModel.self) private var model
    @Environment(StatsModel.self) private var stats
    @Environment(SharedTable.self) private var sharedTable: SharedTable?
    @AppStorage(TableSeatings.storageKey) private var seatings = TableSeatings()
    @Environment(\.tableShape) private var shape

    var body: some View {
        let count = model.game.players.count
        let seating = tableSeating(seatings, players: count, shared: isShared)
        let mySeat = seating.seat(me: me)
        Form {
            ScreenHeader("Rozložení stolu", compact: true).kartickyHeaderRow()
            Section {
                VStack(spacing: 12) {
                    table(seating)
                    Text(verbatim: seating.layout.summary(mySeat: mySeat))
                        .font(.headline)
                        .foregroundStyle(Color.kartickyHeading)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } footer: {
                if isShared {
                    Text("U sdíleného stolu má každý telefon svoje rozložení, vlastní panel má dole a nic není vzhůru nohama.")
                } else {
                    Text("Ťukni na místo, kde sedíš. Ostatní se posunou s tebou, tahy jdou pořád po směru hodinových ručiček.")
                }
            }
            .kartickyRow()
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 12) {
                    ForEach(TableLayout.options(players: count), id: \.self) { layout in
                        option(layout, isSelected: layout == seating.layout, mySeat: layout == seating.layout ? mySeat : 0)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Ornament("Jak sedíte")
            } footer: {
                Text("Zvýrazněné místo jsi ty, čárka ukazuje, kde kdo sedí. Telefon si pamatuje rozložení pro každý počet hráčů.")
            }
            .kartickyRow()
        }
        .kartickyScreenBackground()
        .kartickyNavigationTitle("Rozložení stolu")
        .sensoryFeedback(.selection, trigger: seatings)
    }

    private var isShared: Bool { sharedTable?.isActive == true }
    private var me: Int { model.game.myIndex(profileId: stats.profile.id) }

    /// Telefon na stole se jmény hráčů, jak je uvidí v počítadle.
    private func table(_ seating: TableSeating) -> some View {
        let size = shape.size(phone: CGSize(width: 176, height: 340), box: CGSize(width: 340, height: 340))
        return GeometryReader { proxy in
            ZStack {
                ForEach(seating.layout.spots(in: proxy.size, spacing: 4)) { spot in
                    let index = seating.player(at: spot.seat, me: me)
                    if model.game.players.indices.contains(index) {
                        let player = model.game.players[index]
                        Button {
                            withAnimation(.snappy) { seatings.choose(seating.layout, mySeat: spot.seat) }
                        } label: {
                            SeatView(angle: isShared ? 0 : spot.side.angle) { seatLabel(player, isMe: index == me) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isShared)
                        .accessibilityLabel(Text(verbatim: player.name))
                        .accessibilityAddTraits(index == me ? .isSelected : [])
                        .frame(width: spot.frame.width, height: spot.frame.height)
                        .position(x: spot.frame.midX, y: spot.frame.midY)
                    }
                }
            }
        }
        .padding(6)
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0x050608)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
    }

    private func seatLabel(_ player: LifePlayer, isMe: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 4) {
            if isMe { Image(systemName: "person.fill").font(.system(size: 16, weight: .bold)) }
            Text(verbatim: player.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(LinearGradient(colors: player.color.lifeGradient, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay { if isMe { shape.strokeBorder(Color.white, lineWidth: 3) } }
    }

    private func option(_ layout: TableLayout, isSelected: Bool, mySeat: Int) -> some View {
        let size = shape.size(phone: CGSize(width: 48, height: 84), box: CGSize(width: 64, height: 84))
        return Button {
            guard !isSelected else { return }
            // Nové rozložení mě posadí dolů, do čela; jiné místo se vybere ťuknutím nahoře.
            withAnimation(.snappy) { seatings.choose(layout, mySeat: 0) }
        } label: {
            TableDiagram(layout: layout, mySeat: mySeat, spacing: 3)
                .frame(width: size.width, height: size.height)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isSelected ? Color.kartickyAccent : Color.kartickyMuted.opacity(0.3), lineWidth: isSelected ? 3 : 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: layout.summary(mySeat: mySeat)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Obrázek rozložení: plochy hráčů, moje je zvýrazněná. Čárka je u kraje, kde hráč sedí
/// (bez ní vypadají dva nahoře a dva dole stejně jako dva vlevo a dva vpravo).
struct TableDiagram: View {
    let layout: TableLayout
    let mySeat: Int
    let spacing: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ForEach(layout.spots(in: proxy.size, spacing: spacing)) { spot in
                RoundedRectangle(cornerRadius: spacing * 1.5, style: .continuous)
                    .fill(spot.seat == mySeat ? Color.kartickyAccent : Color.kartickyMuted.opacity(0.35))
                    .overlay(alignment: spot.side.edge) { edgeMark(spot) }
                    .frame(width: spot.frame.width, height: spot.frame.height)
                    .position(x: spot.frame.midX, y: spot.frame.midY)
            }
        }
    }
}

private extension TableDiagram {
    func edgeMark(_ spot: TableSeat) -> some View {
        let sideways = spot.side == .left || spot.side == .right
        let length = (sideways ? spot.frame.height : spot.frame.width) * 0.45
        let thickness = max(2, spacing)
        return Capsule()
            .fill(spot.seat == mySeat ? Color.kartickyOnAccent : Color.kartickyMuted)
            .frame(width: sideways ? thickness : length, height: sideways ? length : thickness)
            .padding(spacing)
    }
}

private extension TableSide {
    var edge: Alignment {
        switch self {
        case .bottom: .bottom
        case .left: .leading
        case .top: .top
        case .right: .trailing
        }
    }
}

extension LifeGame {
    /// Moje pořadí mezi hráči; když u stolu nejsem zapsaný, bere se první hráč.
    func myIndex(profileId: String) -> Int { players.firstIndex { $0.profileId == profileId } ?? 0 }
}

/// Rozložení pro počítadlo. U sdíleného stolu má každý svůj telefon, takže vlastní panel je vždy
/// na prvním místě (dole), ať si pro telefon uprostřed stolu vybral jakékoli.
func tableSeating(_ seatings: TableSeatings, players: Int, shared: Bool) -> TableSeating {
    var seating = seatings[players]
    if shared { seating.mySeat = 0 }
    return seating
}

#if DEBUG
#Preview {
    NavigationStack { TableLayoutScreen() }.environment(GameModel.preview()).environment(StatsModel.preview())
}
#endif
