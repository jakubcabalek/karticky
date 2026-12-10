import Foundation
import Testing
@testable import KartickyCore

// „Všechny verze“ a „Levnější alternativy“. Karty podle Scryfallu (10. 12. 2026): Morgul-Knife je
// Shadowspear (stejné oracle id, `flavor_name`), Universes Within dvojčata mají `printed_name`.

private func card(
    _ name: String, text: String, type: String = "Legendary Artifact — Equipment", cost: String = "{1}", cmc: Double = 1,
    oracle: String? = nil, identity: [String] = [], keywords: [String] = [], power: String? = nil, toughness: String? = nil,
    eur: Double? = nil
) -> CardPrinting {
    var json: [String: JSONValue] = [
        "id": .string("id-" + name), "name": .string(name), "typeLine": .string(type), "manaCost": .string(cost),
        "cmc": .number(cmc), "oracleText": .string(text), "colorIdentity": .array(identity.map(JSONValue.string)),
        "keywords": .array(keywords.map(JSONValue.string)), "set": .string("tst"), "collectorNumber": .string("1"),
        "prices": .object(["eur": eur.map(JSONValue.number) ?? .null]),
    ]
    json["oracleId"] = .string(oracle ?? "oracle-" + name)
    if let power { json["power"] = .string(power) }
    if let toughness { json["toughness"] = .string(toughness) }
    return CardPrinting(json: json)
}

private let shadowspear = card(
    "Shadowspear",
    text: "Equipped creature gets +1/+1 and has trample and lifelink.\n{1}: Permanents your opponents control lose hexproof and indestructible until end of turn.\nEquip {2}",
    keywords: ["Equip"]
)

@Test func parsesScryfallVersionWithFlavorName() throws {
    let raw = try JSONValue.parse("""
    {"id":"x","name":"Shadowspear","set":"ltc","set_name":"Tales of Middle-earth Commander","collector_number":"353",
     "oracle_id":"8b27326f","released_at":"2023-06-23","set_type":"commander","flavor_name":"Morgul-Knife",
     "border_color":"borderless","frame":"2015","frame_effects":["legendary","inverted"],
     "promo_types":["universesbeyond","boosterfun"],"finishes":["nonfoil","foil"],"full_art":false,"digital":false,
     "prices":{"eur":"41.50","eur_foil":"55.00","usd":null,"usd_foil":null}}
    """)
    let version = CardVersion(scryfall: raw)
    #expect(version.flavorName == "Morgul-Knife")
    #expect(version.treatments == ["obrácený rám", "bez okraje"])
    #expect(version.finishes == ["nonfoil", "foil"])
    #expect(version.released == "2023-06-23")
    #expect(version.lowestEur == 41.5)
    #expect(version.lowestUsd == nil)
    #expect(version.printing.oracleId == "8b27326f")
}

@Test func treatmentsInCzech() {
    #expect(Alternatives.treatments(
        border: "black", frame: "2015", frameEffects: ["showcase", "extendedart"], promoTypes: ["serialized", "surgefoil"],
        fullArt: false, textless: false, promo: false
    ) == ["showcase", "rozšířená ilustrace", "číslovaná", "surge foil"])
    #expect(Alternatives.treatments(
        border: "black", frame: "1997", frameEffects: [], promoTypes: [], fullArt: false, textless: false, promo: true
    ) == ["retro rám"])
    #expect(Alternatives.treatments(
        border: "black", frame: "2015", frameEffects: [], promoTypes: ["unknownthing"], fullArt: false, textless: false, promo: true
    ) == ["promo"])
}

@Test func cheapestPaperVersion() {
    let expensive = CardVersion(printing: card("Shadowspear", text: "", eur: 41.5), released: "2023-06-23")
    let cheap = CardVersion(printing: card("Shadowspear", text: "", eur: 2.8), released: "2020-01-24")
    let online = CardVersion(printing: card("Shadowspear", text: "", eur: 0.1), released: "2024-01-01", digital: true)
    #expect(Alternatives.cheapest([expensive, cheap, online]) == cheap)
    #expect(Alternatives.paperVersions([cheap, online, expensive]) == [expensive, cheap])
}

@Test func rulesTextWithoutOwnName() {
    #expect(Alternatives.rulesText("When Rick, Steadfast Leader enters, Rick gets +1/+1.", name: "Rick, Steadfast Leader")
        == "When ~ enters, ~ gets +1/+1.")
    #expect(Alternatives.rulesText("Gandalf the Grey can't be countered.\nGandalf attacks.", name: "Gandalf the Grey")
        == "~ can't be countered. ~ attacks.")
}

@Test func sameRulesUnderAnotherName() {
    let original = card("Rick, Steadfast Leader", text: "Rick, Steadfast Leader gets +1/+1. Rick has vigilance.",
                        type: "Legendary Creature — Human Soldier", cost: "{2}{W}", cmc: 3, power: "3", toughness: "3")
    let twin = card("Greymond, Avacyn's Stalwart", text: "Greymond, Avacyn's Stalwart gets +1/+1. Greymond has vigilance.",
                    type: "Legendary Creature — Human Soldier", cost: "{2}{W}", cmc: 3, power: "3", toughness: "3")
    let other = card("Someone Else", text: "Someone Else gets +1/+1. Someone has vigilance.",
                     type: "Legendary Creature — Human Soldier", cost: "{2}{W}", cmc: 3, power: "2", toughness: "3")
    #expect(Alternatives.sameRules(original, twin))
    #expect(!Alternatives.sameRules(original, other))
    #expect(!Alternatives.sameRules(original, original))
    #expect(Alternatives.similarity(original, twin) == 1)
}

@Test func scryfallQueries() throws {
    let same = try #require(Alternatives.sameRulesQuery(shadowspear))
    #expect(same.contains("Permanents your opponents control lose hexproof and indestructible until end of turn.\""))
    #expect(same.contains("t:artifact"))
    #expect(same.contains("mv=1"))
    #expect(same.contains("-oracleid:oracle-Shadowspear"))
    #expect(!same.contains("Shadowspear\""))

    let similar = try #require(Alternatives.similarQuery(shadowspear))
    #expect(similar.hasPrefix("t:artifact t:equipment id<=c mv>=0 mv<=2 ("))
    #expect(similar.contains("keyword:\"equip\""))
    #expect(similar.hasSuffix("-oracleid:oracle-Shadowspear game:paper prefer:eur-low"))
    #expect(!similar.contains("1/+1"))

    #expect(Alternatives.sameRulesQuery(card("Grizzly Bears", text: "", type: "Creature — Bear")) == nil)
}

@Test func ranksAlternativesBySimilarityThenPrice() {
    let swiftfoot = card("Swiftfoot Boots", text: "Equipped creature has hexproof and haste.\nEquip {1}",
                         type: "Artifact — Equipment", cost: "{2}", cmc: 2, keywords: ["Equip"], eur: 1.2)
    let lifelinkSword = card("Lifelink Blade", text: "Equipped creature gets +1/+1 and has trample and lifelink.\nEquip {3}",
                             type: "Artifact — Equipment", cost: "{2}", cmc: 2, keywords: ["Equip"], eur: 0.3)
    let pricey = card("Pricey Blade", text: "Equipped creature gets +1/+1 and has trample and lifelink.\nEquip {2}",
                      type: "Artifact — Equipment", cost: "{1}", cmc: 1, keywords: ["Equip"], eur: 90)
    let unrelated = card("Shock", text: "Shock deals 2 damage to any target.", type: "Instant", cost: "{R}", cmc: 1, eur: 0.1)
    let candidates = [swiftfoot, lifelinkSword, pricey, unrelated, shadowspear].map { CardVersion(printing: $0) }

    let ranked = Alternatives.rank(shadowspear, candidates: candidates, cheaperThan: 3)
    #expect(ranked.map(\.version.printing.name) == ["Lifelink Blade", "Swiftfoot Boots"])
    #expect(ranked[0].similarity > ranked[1].similarity)
    #expect(!ranked[0].sameRules)

    let all = Alternatives.rank(shadowspear, candidates: candidates)
    #expect(all.first?.version.printing.name == "Pricey Blade")
    #expect(!all.contains { $0.version.printing.name == "Shock" })
}

@Test func grantedAbilitiesCountTowardsSimilarity() {
    #expect(Alternatives.abilities(shadowspear) == ["equip", "trample", "lifelink", "hexproof", "indestructible"])
    let collar = card("Basilisk Collar", text: "Equipped creature has deathtouch and lifelink.\nEquip {2}",
                      type: "Artifact — Equipment", cost: "{1}", cmc: 1, keywords: ["Equip"])
    let scimitar = card("Leonin Scimitar", text: "Equipped creature gets +1/+1.\nEquip {1}",
                        type: "Artifact — Equipment", cost: "{1}", cmc: 1, keywords: ["Equip"])
    #expect(Alternatives.similarity(shadowspear, collar) > Alternatives.similarity(shadowspear, scimitar))

    let elves = card("Llanowar Elves", text: "{T}: Add {G}.", type: "Creature — Elf Druid", cost: "{G}", cmc: 1,
                     identity: ["G"], power: "1", toughness: "1")
    let query = Alternatives.similarQuery(elves)
    #expect(query?.contains("o:\"{t}: add\"") == true)
    #expect(query?.hasPrefix("t:creature id<=g mv>=0 mv<=2") == true)
}
