import Foundation
import Testing
@testable import KartickyCore

// Rychlý parser musí číst stejně jako JSONDecoder (a JSON.parse v JavaScriptu).

private func decoded(_ text: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

@Test(arguments: [
    #"null"#, #"true"#, #"false"#, #"0"#, #"-0.5"#, #"12.75"#, #"1e3"#, #"-2E-2"#, #"123456789012"#,
    #""""#, #""Žluťoučký kůň""#, #""a\"b\\c\/d\n\t\r\b\f""#, #""\u00e9\u010d""#, #""\ud83d\ude00 emoji""#,
    #"[]"#, #"{}"#, #"[1, [2, [3, {}]], {"a": null}]"#,
    #"{"key": "a:foil", "quantity": 2, "card": {"id": "a", "prices": {"eurFoil": 4.5}}}"#,
    "  \n\t{ \"a\" : [ 1 , 2 ] }  \n",
])
func parsesLikeJSONDecoder(_ text: String) throws {
    #expect(try JSONValue.parse(text) == decoded(text))
}

@Test(arguments: [
    "", "nul", "tru", "[1,]", "{\"a\":1,}", "{\"a\" 1}", "{a:1}", "[1 2]", "01", "1.", "-", ".5", "1e",
    "\"neukončený", "\"\\x\"", "\"\\u12\"", "\"tab\tuvnitř\"", "[1] 2", "{\"a\":1}}", "NaN", "Infinity",
])
func rejectsInvalidJSON(_ text: String) {
    #expect(throws: JSONParseError.self) { try JSONValue.parse(text) }
}

@Test func duplicateKeyKeepsLastValue() throws {
    #expect(try JSONValue.parse(#"{"a": 1, "a": 2}"#) == .object(["a": .number(2)]))
}

@Test func byteOrderMarkIsSkipped() throws {
    let data = Data([0xEF, 0xBB, 0xBF]) + Data("[1]".utf8)
    #expect(try JSONValue.parse(data) == .array([.number(1)]))
}

@Test func loneSurrogateBecomesReplacementCharacter() throws {
    #expect(try JSONValue.parse(#""a\ud800b""#) == .string("a\u{FFFD}b"))
    #expect(try JSONValue.parse(#""\udc00""#) == .string("\u{FFFD}"))
}

@Test func deepNestingIsRefusedInsteadOfCrashing() {
    let text = String(repeating: "[", count: 10_000) + String(repeating: "]", count: 10_000)
    #expect(throws: JSONParseError.self) { try JSONValue.parse(text) }
    let allowed = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
    #expect(throws: Never.self) { try JSONValue.parse(allowed) }
}

@Test func invalidUTF8IsRefused() {
    #expect(throws: JSONParseError.self) { try JSONValue.parse(Data([0x22, 0xFF, 0xFE, 0x22])) }
}

@Test func serializedRoundTrips() throws {
    let value: JSONValue = .object([
        "text": .string("Řádek\n\"uvozovky\" \\ \u{01} 😀"),
        "numbers": .array([.number(0), .number(-3), .number(1.5), .number(0.1), .number(1e21), .number(-0.000001)]),
        "flags": .array([.bool(true), .bool(false), .null]),
        "nested": .object(["b": .object([:]), "a": .array([])]),
    ])
    let data = value.serialized()
    #expect(try JSONValue.parse(data) == value)
    #expect(try decoded(String(decoding: data, as: UTF8.self)) == value)
}

@Test func serializedNumbersLookLikeJavaScript() {
    #expect(JSONValue.numberText(3) == "3")
    #expect(JSONValue.numberText(-0.0) == "0")
    #expect(JSONValue.numberText(1.25) == "1.25")
    #expect(JSONValue.numberText(.nan) == "null")
    #expect(JSONValue.numberText(.infinity) == "null")
    #expect(String(decoding: JSONValue.object(["b": .number(1), "a": .number(2)]).serialized(), as: UTF8.self) == #"{"a":2,"b":1}"#)
}

@Test func libraryFileRoundTrip() throws {
    let text = #"""
    {"version": 1, "binderNames": ["Šanon"], "collection": [
      {"key": "a:foil", "quantity": 2, "finish": "foil", "addedAt": "2026-11-01T00:00:00.000Z",
       "card": {"id": "a", "name": "Bolt", "prices": {"eurFoil": 4.5}}}, {"key": "broken"}],
     "wishlist": [], "decks": [], "deleted": {"c:x:nonfoil": "2026-11-02T00:00:00.000Z"}}
    """#
    let library = try Library.decode(Data(text.utf8))
    #expect(try library == JSONDecoder().decode(Library.self, from: Data(text.utf8)))
    #expect(library.collection.count == 1)
    #expect(library.extra["binderNames"] == .array([.string("Šanon")]))
    #expect(try Library.decode(library.encoded()) == library)
    #expect(try JSONDecoder().decode(Library.self, from: library.encoded()) == library)
    #expect(throws: JSONParseError.self) { try Library.decode(Data("{\"collection\": [".utf8)) }
}
