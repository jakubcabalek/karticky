#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// Rozložení stolu: na které straně telefonu kdo sedí. Je to věc jednoho telefonu (jak leží na stole),
// proto není ve hře a u sdíleného stolu se neposílá.

/// Strana telefonu, u které hráč sedí.
public enum TableSide: String, CaseIterable, Sendable {
    case bottom, left, top, right

    /// Natočení panelu, aby ho hráč četl zpříma (0 = dole, 180 = naproti, ±90 = po stranách).
    public var angle: Double {
        switch self {
        case .bottom: 0
        case .left: 90
        case .top: 180
        case .right: -90
        }
    }

    var label: String {
        switch self {
        case .bottom: "dole"
        case .left: "vlevo"
        case .top: "nahoře"
        case .right: "vpravo"
        }
    }
}

/// Místo v rozložení: pořadí po směru hodinových ručiček (tak jdou i tahy) a kde na displeji leží.
public struct TableSeat: Equatable, Sendable, Identifiable {
    public let seat: Int
    public let side: TableSide
    public let frame: CGRect
    public var id: Int { seat }
}

/// Kolik hráčů sedí na které straně telefonu. Nahoře a dole jsou vedle sebe, po stranách pod sebou.
public struct TableLayout: Hashable, Sendable {
    public let left: Int
    public let top: Int
    public let right: Int
    public let bottom: Int

    init(left: Int = 0, top: Int = 0, right: Int = 0, bottom: Int = 0) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var players: Int { left + top + right + bottom }
    /// Někdo sedí po straně: ovládání uprostřed by zakrývalo jeho panel.
    public var hasSides: Bool { left + right > 0 }
    /// Střed displeje leží na horní hraně panelu přes celou šířku (já v čele, ostatní po stranách):
    /// ovládání uprostřed by zakrývalo jméno v tom panelu.
    public var centerTouchesBottomPanel: Bool { bottom == 1 && top == 0 && max(left, right) == 1 }

    /// Nabídka pro počet hráčů, první je výchozí.
    public static func options(players: Int) -> [TableLayout] {
        switch players {
        case ...1: [TableLayout(bottom: 1)]
        case 2: [
            TableLayout(top: 1, bottom: 1), TableLayout(left: 1, right: 1),
            TableLayout(left: 1, bottom: 1), TableLayout(right: 1, bottom: 1),
        ]
        case 3: [
            TableLayout(top: 1, bottom: 2), TableLayout(left: 1, right: 1, bottom: 1), TableLayout(top: 2, bottom: 1),
            TableLayout(left: 2, right: 1), TableLayout(left: 1, right: 2),
        ]
        case 4: [
            TableLayout(top: 2, bottom: 2), TableLayout(left: 1, top: 1, right: 1, bottom: 1), TableLayout(left: 2, right: 2),
            TableLayout(left: 2, right: 1, bottom: 1), TableLayout(left: 1, right: 2, bottom: 1),
        ]
        case 5: [
            TableLayout(left: 1, top: 2, right: 1, bottom: 1), TableLayout(left: 2, right: 2, bottom: 1),
            TableLayout(left: 1, top: 1, right: 1, bottom: 2), TableLayout(left: 2, right: 3), TableLayout(left: 3, right: 2),
        ]
        default: [
            TableLayout(left: 1, top: 2, right: 1, bottom: 2), TableLayout(left: 2, top: 1, right: 2, bottom: 1),
            TableLayout(left: 3, right: 3), TableLayout(left: 3, right: 2, bottom: 1), TableLayout(left: 2, right: 3, bottom: 1),
        ]
        }
    }

    public static func standard(players: Int) -> TableLayout {
        options(players: players).first ?? TableLayout(bottom: 1)
    }

    /// Strany podle pořadí míst: od levého dolního rohu po směru hodinových ručiček.
    public var sides: [TableSide] {
        Array(repeating: .bottom, count: min(1, bottom)) + Array(repeating: .left, count: left)
            + Array(repeating: .top, count: top) + Array(repeating: .right, count: right)
            + Array(repeating: .bottom, count: max(0, bottom - 1))
    }

    /// Místa s rámečky na ploše `size`, řady jsou stejně vysoké.
    public func spots(in size: CGSize, spacing: CGFloat) -> [TableSeat] {
        let middle = max(left, right)
        let rows = CGFloat((top > 0 ? 1 : 0) + middle + (bottom > 0 ? 1 : 0))
        let row = max(0, (size.height - spacing * (rows - 1)) / max(1, rows))
        let middleTop = top > 0 ? row + spacing : 0
        let middleHeight = max(0, row * CGFloat(middle) + spacing * CGFloat(middle - 1))

        func across(_ index: Int, of count: Int, y: CGFloat) -> CGRect {
            let width = max(0, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            return CGRect(x: CGFloat(index) * (width + spacing), y: y, width: width, height: row)
        }
        func column(_ index: Int, of count: Int, isLeft: Bool) -> CGRect {
            let width = left > 0 && right > 0 ? max(0, (size.width - spacing) / 2) : size.width
            let height = max(0, (middleHeight - spacing * CGFloat(count - 1)) / CGFloat(count))
            return CGRect(
                x: isLeft ? 0 : size.width - width, y: middleTop + CGFloat(index) * (height + spacing),
                width: width, height: height
            )
        }

        let bottomY = size.height - row
        var frames: [CGRect] = []
        if bottom > 0 { frames.append(across(0, of: bottom, y: bottomY)) }
        frames += (0..<left).reversed().map { column($0, of: left, isLeft: true) }
        frames += (0..<top).map { across($0, of: top, y: 0) }
        frames += (0..<right).map { column($0, of: right, isLeft: false) }
        if bottom > 1 { frames += (1..<bottom).reversed().map { across($0, of: bottom, y: bottomY) } }
        return zip(sides, frames).enumerated().map { TableSeat(seat: $0.offset, side: $0.element.0, frame: $0.element.1) }
    }

    /// „Já dole, vlevo 1, vpravo 1“: kde sedím já a kolik ostatních je na které straně.
    public func summary(mySeat: Int) -> String {
        var others = sides
        guard others.indices.contains(mySeat) else { return "" }
        let mine = others.remove(at: mySeat)
        let counts = [TableSide.left, .top, .right, .bottom].compactMap { side -> String? in
            let count = others.filter { $0 == side }.count
            return count > 0 ? "\(side.label) \(count)" : nil
        }
        return (["Já \(mine.label)"] + counts).joined(separator: ", ")
    }
}

/// Zvolené rozložení a moje místo v něm (nil = hráči zůstanou v pořadí, jak jsou zapsaní).
public struct TableSeating: Hashable, Sendable {
    public var layout: TableLayout
    public var mySeat: Int?

    public init(layout: TableLayout, mySeat: Int? = nil) {
        self.layout = layout
        self.mySeat = mySeat
    }

    /// Moje skutečné místo; `me` je moje pořadí mezi hráči.
    public func seat(me: Int) -> Int { mySeat ?? me }

    /// Kdo sedí na místě `seat`. Pořadí hráčů (a tahů) se nemění, stůl se jen pootočí.
    public func player(at seat: Int, me: Int) -> Int {
        let count = max(1, layout.players)
        return ((seat + me - self.seat(me: me)) % count + count) % count
    }
}

/// Uložené rozložení zvlášť pro každý počet hráčů: „3:1011:0;4:2020:1“ (vlevo, nahoře, vpravo, dole : moje místo).
/// Neplatný zápis se ignoruje a platí výchozí rozložení.
public struct TableSeatings: RawRepresentable, Hashable, Sendable {
    private var byPlayers: [Int: TableSeating] = [:]

    public init() {}

    public init(rawValue: String) {
        for entry in rawValue.split(separator: ";") {
            let parts = entry.split(separator: ":")
            guard parts.count == 3, let players = Int(parts[0]), let seat = Int(parts[2]),
                  let layout = TableLayout.options(players: players).first(where: { $0.code == parts[1] }),
                  layout.players == players, (0..<players).contains(seat) else { continue }
            byPlayers[players] = TableSeating(layout: layout, mySeat: seat)
        }
    }

    public var rawValue: String {
        byPlayers.sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value.layout.code):\($0.value.mySeat ?? 0)" }
            .joined(separator: ";")
    }

    public subscript(players: Int) -> TableSeating {
        byPlayers[players] ?? TableSeating(layout: .standard(players: players))
    }

    public mutating func choose(_ layout: TableLayout, mySeat: Int) {
        byPlayers[layout.players] = TableSeating(layout: layout, mySeat: mySeat)
    }
}

private extension TableLayout {
    var code: String { "\(left)\(top)\(right)\(bottom)" }
}
