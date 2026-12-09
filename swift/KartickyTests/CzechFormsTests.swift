import Testing
@testable import Karticky

/// České tvary počtů ve Sbírce: stejný text jako dřív, i pro nulu a záporná čísla.
struct CzechFormsTests {
    @Test func cardCountForms() {
        #expect(cardCount(0) == "0 karet")
        #expect(cardCount(1) == "1 karta")
        #expect(cardCount(2) == "2 karty")
        #expect(cardCount(4) == "4 karty")
        #expect(cardCount(5) == "5 karet")
        #expect(cardCount(21) == "21 karet")
        #expect(cardCount(-1) == "-1 karet")
    }

    @Test func droppedLabelForms() {
        #expect(droppedLabel(0) == "0 zlevnilo")
        #expect(droppedLabel(1) == "1 zlevnila")
        #expect(droppedLabel(3) == "3 zlevnily")
        #expect(droppedLabel(5) == "5 zlevnilo")
        #expect(droppedLabel(22) == "22 zlevnilo")
    }
}
