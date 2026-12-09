import Foundation
import Testing
@testable import KartickyCore

@Test func plainListStaysAndNameFromFile() {
    let file = readDeckFile("\u{FEFF}4 Lightning Bolt\r\n20 Mountain\r\n", fileName: "Burn.txt")
    #expect(file.text == "4 Lightning Bolt\n20 Mountain")
    #expect(file.name == "Burn")
    #expect(parseDecklist(file.text).lines.map(\.quantity) == [4, 20])
}

@Test func mtgoDek() {
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <Deck xmlns:xsd="http://www.w3.org/2001/XMLSchema">
      <Cards CatID="1" Quantity="4" Sideboard="false" Name="Lightning Bolt" />
      <Cards CatID="2" Quantity="2" Sideboard="true" Name="Smash to Smithereens" Annotation="0" />
      <Cards CatID="3" Quantity="1" Sideboard="false" Name="Fire &amp; Ice" />
    </Deck>
    """
    let file = readDeckFile(xml, fileName: "burn.dek")
    #expect(file.text == "Deck\n4 Lightning Bolt\n1 Fire & Ice\n\nSideboard\n2 Smash to Smithereens")
    let lines = parseDecklist(file.text).lines
    #expect(lines.map(\.board) == [.main, .main, .sideboard])
}

@Test func forgeDck() {
    let dck = """
    [metadata]
    Name=Atraxa superfriends
    [Commander]
    1 Atraxa, Praetors' Voice|C16
    [Main]
    1 Sol Ring|C21|1
    10 Forest
    [Sideboard]
    """
    let file = readDeckFile(dck, fileName: "x.dck")
    #expect(file.name == "Atraxa superfriends")
    let lines = parseDecklist(file.text, commander: true).lines
    #expect(lines.map(\.board) == [.commander, .main, .main])
    #expect(lines[0].set == "c16")
    #expect(lines[1].name == "Sol Ring")
}

@Test func moxfieldStyleCSVWithBoards() {
    let csv = """
    "Count","Name","Edition","Collector Number","Foil","Board"
    "1","Atraxa, Praetors' Voice","c16","28","","commander"
    "1","Sol Ring","c21","263","foil","mainboard"
    "2","Duress","","","","sideboard"
    """
    let file = readDeckFile(csv, fileName: "atraxa.csv")
    #expect(file.text == "Commander\n1 Atraxa, Praetors' Voice (C16) 28\n\nDeck\n1 Sol Ring (C21) 263 *F*\n\nSideboard\n2 Duress")
    let lines = parseDecklist(file.text, commander: true).lines
    #expect(lines.map(\.board) == [.commander, .main, .sideboard])
    #expect(lines[1].finish == .foil)
}

@Test func listWithCommaInNameIsNotCSV() {
    let text = "1 Atraxa, Praetors' Voice\n1 Sol Ring"
    #expect(readDeckFile(text).text == text)
}
