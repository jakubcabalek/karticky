import Foundation
import KartickyCore
import Observation

/// Otevírání boosteru: karty čte stejný sken jako jinde (`ScanController` s vlastní dávkou), model z nich
/// pozná, který booster to je, a na pozadí si připraví srovnání s ostatními boostery téhož druhu.
@MainActor @Observable
final class BoosterOpeningModel {
    /// Ceny nanečisto otevřených boosterů stejného druhu.
    struct Comparison: Sendable {
        var prices: BoosterPrices
        /// Seřazené od nejlevnějšího.
        var simulated: [PriceCurrency: [Double]]
        var average: [PriceCurrency: Double]
    }

    enum Phase: Equatable { case waiting, loading, ready, unavailable }

    /// Kolik boosterů se nanečisto otevře. Podíl je pak přesný asi na půl procenta.
    nonisolated static let simulatedPacks = 20000

    let scan: ScanController
    /// Boostery, ze kterých karty můžou být, nejpravděpodobnější první.
    private(set) var kinds: [BoosterKind] = []
    /// Kolik karet v boosteru má být.
    private(set) var size: Int?
    private(set) var comparison: Comparison?
    private(set) var phase = Phase.waiting

    @ObservationIgnored private let odds: BoosterOddsModel
    @ObservationIgnored private let source: BoosterDataSource
    /// Pro který booster je srovnání hotové.
    @ObservationIgnored private var prepared: BoosterKind?
    /// Booster vybraný ručně v nabídce.
    private var chosen: BoosterKind?
    /// Karty, u kterých foil nastavil booster sám (jejich tisk je v něm jen jako foil).
    @ObservationIgnored private var automaticFoils: Set<String> = []
    /// Karty, u kterých foil přepnul uživatel; ty se už samy nemění.
    @ObservationIgnored private var touched: Set<String> = []
    @ObservationIgnored private var chanceCache: [String: [BoosterChance]] = [:]

    init(scan: ScanController, odds: BoosterOddsModel, source: BoosterDataSource) {
        self.scan = scan
        self.odds = odds
        self.source = source
        update()
    }

    /// Rozdělaný booster se načte z disku, takže přežije zavření aplikace.
    convenience init() {
        let store = FileScanBatchStore(fileName: FileScanBatchStore.boosterFileName)
        let batch = store.load() ?? ScanBatch(target: .always(.collection), startedAt: isoString(Date()))
        self.init(scan: ScanController(store: store, batch: batch), odds: .shared, source: .live)
    }

    var kind: BoosterKind? { chosen ?? kinds.first }

    // MARK: - Karty

    func loadOdds() async {
        await odds.load()
        update()
    }

    /// Po každé změně karet: který booster to je a co z toho plyne pro foily.
    func update() {
        // Foil doplněný podle boosteru se do hádání nepočítá, jinak by booster potvrzoval sám sebe.
        let read = scan.batch.items.map { item in
            var item = item
            if automaticFoils.contains(item.id) { item.finish = .nonfoil }
            return item
        }
        let found = BoosterOpening.candidates(read) { chances($0) }
        if found != kinds { kinds = found }
        applyFinishes()
    }

    func choose(_ kind: BoosterKind) {
        chosen = kind
        applyFinishes()
    }

    func toggleFoil(_ id: String) {
        touched.insert(id)
        automaticFoils.remove(id)
        scan.toggleFoil(id)
    }

    private func applyFinishes() {
        for item in scan.batch.items where !touched.contains(item.id) {
            let only = kind.flatMap { BoosterOpening.onlyFinish(of: item.card, in: $0, chances: chances(item.card.oracleId)) }
            if only == .foil, item.finish == .nonfoil {
                automaticFoils.insert(item.id)
                scan.toggleFoil(item.id)
            } else if only != .foil, automaticFoils.remove(item.id) != nil, item.finish == .foil {
                scan.toggleFoil(item.id)
            }
        }
    }

    private func chances(_ oracleId: String?) -> [BoosterChance] {
        guard let oracleId, let index = odds.index else { return [] }
        if let cached = chanceCache[oracleId] { return cached }
        let found = index.chances(oracleId: oracleId)
        chanceCache[oracleId] = found
        return found
    }

    // MARK: - Čísla

    /// „1 z 212“, u častých karet „75 %“; nil, když karta v boosteru být nemá nebo šance nejsou.
    func chanceText(_ item: ScanItem) -> String? {
        guard let kind, let chance = BoosterOpening.chance(of: item, in: kind, chances: chances(item.card.oracleId)) else { return nil }
        return BoosterOdds.oneIn(chance) ?? BoosterOdds.percent(chance)
    }

    func price(_ item: ScanItem, _ currency: PriceCurrency) -> Double? {
        BoosterOpening.price(item, currency, prices: comparison?.prices)
    }

    func value(_ currency: PriceCurrency) -> Double {
        BoosterOpening.value(scan.batch.items, currency, prices: comparison?.prices)
    }

    func reveal(_ item: ScanItem, _ currency: PriceCurrency) -> BoosterReveal {
        BoosterOpening.reveal(price: price(item, currency), rarity: item.card.rarity, average: comparison?.average[currency])
    }

    func luck(_ currency: PriceCurrency) -> BoosterLuck? {
        guard let simulated = comparison?.simulated[currency], let average = comparison?.average[currency] else { return nil }
        return BoosterLuck(value: value(currency), simulated: simulated, average: average)
    }

    /// Všechny karty boosteru jsou naskenované.
    var isComplete: Bool { size.map { $0 > 0 && scan.batch.cardCount >= $0 } ?? false }

    // MARK: - Srovnání

    /// Připraví srovnání pro současný booster. Obrazovka ji volá při každé změně boosteru (předchozí běh
    /// se tím zruší) a znovu na konci, když se srovnání napoprvé nepovedlo.
    func prepareComparison() async {
        if let prepared, prepared == kind { return }
        prepared = nil
        size = nil
        comparison = nil
        guard let kind else {
            phase = .waiting
            return
        }
        phase = .loading
        let pack = await source.pack(kind)
        guard !Task.isCancelled else { return }
        guard let pack else {
            phase = .unavailable
            return
        }
        size = pack.cardCount
        guard let prices = try? await source.prices(kind, pack), pack.coverage(prices) >= 0.9 else {
            if !Task.isCancelled { phase = .unavailable }
            return
        }
        let result = await Task.detached(priority: .userInitiated) { Self.compare(pack, prices) }.value
        guard !Task.isCancelled else { return }
        comparison = result
        prepared = kind
        phase = .ready
    }

    nonisolated static func compare(_ pack: BoosterPack, _ prices: BoosterPrices) -> Comparison {
        var result = Comparison(prices: prices, simulated: [:], average: [:])
        for currency in PriceCurrency.allCases {
            // Pevné semínko: stejný booster má při každém otevření obrazovky stejné procento.
            var random = SeededRandom(seed: 2026)
            result.simulated[currency] = pack.simulate(simulatedPacks, prices: prices, currency: currency, using: &random)
            result.average[currency] = pack.averageValue(prices, currency)
        }
        return result
    }

    // MARK: - Konec

    /// Zapíše karty do Sbírky a připraví se na další booster. Vrátí, kolik karet uložil.
    func save(into model: AppModel) -> Int {
        let count = scan.batch.cardCount
        _ = scan.finish(into: model, deckName: "", commanderItemId: nil, alsoToCollection: false)
        reset()
        return count
    }

    func discard() {
        scan.discard()
        reset()
    }

    private func reset() {
        chosen = nil
        kinds = []
        automaticFoils = []
        touched = []
    }
}

#if DEBUG
extension BoosterOpeningModel {
    /// Booster pro náhledy a snímky: až čtyři karty vymyšlené edice, poslední je trefa.
    static func preview(cards count: Int, compared: Bool = true) -> BoosterOpeningModel {
        func card(_ number: String, _ name: String, rarity: String, eur: Double, foil: Double) -> CardPrinting {
            CardPrinting(json: [
                "id": .string("booster-\(number)"), "oracleId": .string("o\(number)"), "name": .string(name), "lang": .string("en"),
                "set": .string("aaa"), "setName": .string("Ukázková edice"), "collectorNumber": .string(number),
                "rarity": .string(rarity), "typeLine": .string("Creature"),
                "prices": .object(["eur": .number(eur), "eurFoil": .number(foil)])
            ])
        }
        let all = [
            card("1", "Llanowar Elves", rarity: "common", eur: 0.2, foil: 0.6),
            card("2", "Counterspell", rarity: "uncommon", eur: 1.4, foil: 3),
            card("3", "Shock", rarity: "common", eur: 0.1, foil: 0.3),
            card("4", "Sheoldred, the Apocalypse", rarity: "mythic", eur: 62, foil: 71)
        ]
        var batch = ScanBatch(target: .always(.collection), startedAt: "2026-12-23T10:00:00.000Z")
        for (index, printing) in all.prefix(count).enumerated() {
            batch.items.append(ScanItem(
                id: "\(index)", card: printing, finish: index == 3 ? .foil : .nonfoil, destination: .collection,
                scannedAt: "2026-12-23T10:00:0\(index).000Z"
            ))
        }
        let odds = """
        {"version":1,"sets":{"AAA":["Ukázková edice","2026-11-13"]}}
        o1\t[["AAA","play",0.1,[["AAA","1",0,0.1]]]]
        o2\t[["AAA","play",0.04,[["AAA","2",0,0.04]]]]
        o3\t[["AAA","play",0.1,[["AAA","3",0,0.1]]]]
        o4\t[["AAA","play",0.0077,[["AAA","4",0,0.003],["AAA","4",1,0.0047]]]]

        """
        let model = BoosterOpeningModel(
            scan: ScanController(store: MemoryScanBatchStore(), batch: batch),
            odds: BoosterOddsModel(index: BoosterOddsIndex(data: Data(odds.utf8))), source: .none
        )
        model.phase = compared ? .ready : .unavailable
        model.size = compared ? 14 : nil
        model.prepared = model.kind
        if compared {
            // Sto boosterů od 1 do 100 €.
            let values = (1...100).map(Double.init)
            model.comparison = Comparison(
                prices: BoosterPrices(all), simulated: [.eur: values, .usd: values], average: [.eur: 6.4, .usd: 7]
            )
        }
        return model
    }
}
#endif
