import Foundation
@testable import KartickyCore
import Testing

struct TableLayoutTests {
    private let size = CGSize(width: 390, height: 766)

    @Test(arguments: 1...LifeGame.maxPlayers)
    func everyOptionSeatsEveryoneWithoutOverlap(players: Int) {
        let options = TableLayout.options(players: players)
        #expect(Set(options).count == options.count)
        for layout in options {
            let spots = layout.spots(in: size, spacing: 6)
            #expect(layout.players == players)
            #expect(spots.map(\.seat) == Array(0..<players))
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
            for spot in spots {
                #expect(bounds.contains(spot.frame))
                #expect(spot.frame.width > 100 && spot.frame.height > 100)
                for other in spots where other.seat > spot.seat {
                    #expect(!spot.frame.insetBy(dx: 1, dy: 1).intersects(other.frame.insetBy(dx: 1, dy: 1)))
                }
            }
        }
    }

    /// Výchozí rozložení je stejné jako před výběrem: hráč 1 vlevo dole, dál po směru hodinových ručiček.
    @Test func standardFourKeepsOriginalOrder() {
        let spots = TableLayout.standard(players: 4).spots(in: size, spacing: 6)
        #expect(spots.map(\.side) == [.bottom, .top, .top, .bottom])
        #expect(spots.map { $0.frame.minX == 0 } == [true, true, false, false])
        #expect(spots.map { $0.frame.minY == 0 } == [false, true, true, false])
        #expect(TableLayout.standard(players: 6).sides == [.bottom, .left, .top, .top, .right, .bottom])
    }

    @Test func headOfTableHasOthersOnBothSides() throws {
        let layout = try #require(TableLayout.options(players: 3).first { $0.summary(mySeat: 0) == "Já dole, vlevo 1, vpravo 1" })
        let spots = layout.spots(in: size, spacing: 6)
        #expect(spots.map(\.side) == [.bottom, .left, .right])
        #expect(spots.map(\.side.angle) == [0, 90, -90])
        #expect(spots[0].frame.width == size.width)
        #expect(spots[1].frame.maxX < spots[2].frame.minX)
        #expect(layout.summary(mySeat: 1) == "Já vlevo, vpravo 1, dole 1")
    }

    /// Víc hráčů po jedné straně: tahy jdou zdola nahoru vlevo a shora dolů vpravo.
    @Test func sidesGoClockwise() {
        let spots = TableLayout(left: 2, right: 2, bottom: 1).spots(in: size, spacing: 6)
        #expect(spots[1].frame.minY > spots[2].frame.minY)
        #expect(spots[3].frame.minY < spots[4].frame.minY)
    }

    /// Střed na hraně panelu dole mají jen rozložení „já v čele, ostatní po stranách“; ověřeno na rámečcích.
    @Test(arguments: 1...6) func centerOnBottomPanelMatchesFrames(players: Int) {
        let size = CGSize(width: 390, height: 780)
        for layout in TableLayout.options(players: players) where layout.hasSides {
            let touches = layout.spots(in: size, spacing: 6).contains {
                $0.side == .bottom && abs($0.frame.minY - size.height / 2) < 10 && $0.frame.width == size.width
            }
            #expect(layout.centerTouchesBottomPanel == touches)
        }
    }

    @Test func seatingRotatesTableButKeepsTurnOrder() {
        var seatings = TableSeatings()
        #expect((0..<4).map { seatings[4].player(at: $0, me: 2) } == [0, 1, 2, 3])
        #expect(seatings[4].seat(me: 2) == 2)
        seatings.choose(.standard(players: 4), mySeat: 0)
        #expect((0..<4).map { seatings[4].player(at: $0, me: 2) } == [2, 3, 0, 1])
        seatings.choose(.standard(players: 4), mySeat: 3)
        #expect((0..<4).map { seatings[4].player(at: $0, me: 0) } == [1, 2, 3, 0])
    }

    @Test func seatingsAreStoredPerPlayerCount() {
        var seatings = TableSeatings()
        let sides = TableLayout(left: 2, right: 2)
        let head = TableLayout(left: 1, right: 1, bottom: 1)
        seatings.choose(sides, mySeat: 1)
        seatings.choose(head, mySeat: 0)
        #expect(seatings.rawValue == "3:1011:0;4:2020:1")
        let loaded = TableSeatings(rawValue: seatings.rawValue)
        #expect(loaded == seatings)
        #expect(loaded[4] == TableSeating(layout: sides, mySeat: 1))
        #expect(loaded[2].layout == .standard(players: 2))
    }

    @Test(arguments: ["", "x", "4:9999:0", "4:2020:7", "4:2020:-1", "3:2020:0", "4:2020"])
    func brokenStorageFallsBackToStandard(raw: String) {
        #expect(TableSeatings(rawValue: raw) == TableSeatings())
    }
}
