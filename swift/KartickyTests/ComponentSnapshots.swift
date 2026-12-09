import KartickyCore
import KartickyUI
import SnapshotTesting
import SwiftUI
import WidgetKit
import XCTest

/// Komponenty z KartickyUI na mock datech, světlý/tmavý režim a accessibility3.
@MainActor
final class ComponentSnapshots: XCTestCase {
    func testCardImage() {
        verify(width: 360) {
            HStack(alignment: .top, spacing: 12) {
                CardImage(CardSummary.samples[1])
                CardImage(CardSummary.samples[3])
                CardImage(url: nil, name: "Bezbarvá karta")
            }
        }
    }

    func testFoilShine() {
        verify(width: 260) {
            HStack(spacing: 12) {
                CardImage(CardSummary.samples[2]).foilShine(false)
                CardImage(CardSummary.samples[2]).foilShine()
            }
        }
    }

    func testManaDots() {
        verify(width: 320) {
            VStack(alignment: .leading, spacing: 10) {
                ManaDots(cost: "{2}{U}{U}")
                ManaDots(cost: "{X}{R}{G}{W/U}{B/P}{C}")
                ManaDots(colors: [.white, .blue, .black, .red, .green])
                ManaDots(colors: [])
            }
        }
    }

    func testPriceText() {
        verify(width: 320) {
            VStack(alignment: .leading, spacing: 8) {
                PriceText(1234.5)
                PriceText(8.4, previous: 10)
                PriceText(12, currency: .usd, previous: 9.99)
                PriceText(nil)
            }
        }
    }

    func testColorIdentityGradient() {
        verify(width: 320) {
            VStack(spacing: 0) {
                ColorIdentityGradient([.blue, .black, .green]).frame(height: 90)
                ColorIdentityGradient([.red], fadesOut: false).frame(height: 40)
                ColorIdentityGradient([]).frame(height: 70)
            }
        }
    }

    func testFantasy() {
        verify(width: 360) {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader("Sbírka", lore: "Tvoje pokladnice karet") { Crest() }
                GildedPanel(double: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Ornament(verbatim: "Hodnota pokladu · 12 karet")
                        Text(verbatim: "1 234,50 €").font(.cinzel(32))
                    }
                }
                HStack(spacing: 8) {
                    KartickyChip(Text(verbatim: "Vše 12"), selected: true)
                    KartickyChip(Text(verbatim: "Chci 3"), badge: { PositiveBadge(Text(verbatim: "1 zlevnila")) })
                }
                HStack(spacing: 8) {
                    LanguageBadge("de")
                    LanguageBadge("ja")
                    Button("Uložit balíček") {}.buttonStyle(.gold)
                }
                ScanFrame().frame(width: 80)
            }
            .background { KartickyBackground() }
        }
    }

    /// Widget Hodnota pokladu: malý, střední a prázdný (aplikace ještě nic nezapsala),
    /// s okraji a pozadím, jaké dává WidgetKit na ploše iPhonu.
    func testTreasureWidget() {
        verify(width: 380) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    widgetFace(.placeholder, .systemSmall)
                    widgetFace(nil, .systemSmall)
                }
                widgetFace(.placeholder, .systemMedium)
            }
        }
    }

    private func widgetFace(_ snapshot: TreasureSnapshot?, _ family: WidgetFamily) -> some View {
        TreasureWidgetView(snapshot: snapshot, family: family)
            .padding(16)
            .frame(width: family == .systemSmall ? 170 : 364, height: 170)
            .background { KartickyBackground() }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func verify<Content: View>(
        width: CGFloat, file: StaticString = #filePath, testName: String = #function, line: UInt = #line,
        @ViewBuilder content: () -> Content
    ) {
        for variant in [SnapshotVariant.lightStandard, .darkStandard, .lightLarge] {
            let traits = variant.traits(scale: 2)
            let view = styled(
                content().padding(16).frame(width: width).background(Color(.systemBackground)),
                variant
            )
            assertSnapshot(
                of: view,
                as: .image(precision: 0.9999, layout: .sizeThatFits, traits: traits),
                named: variant.name, record: snapshotRecord, file: file, testName: testName, line: line
            )
        }
    }
}
