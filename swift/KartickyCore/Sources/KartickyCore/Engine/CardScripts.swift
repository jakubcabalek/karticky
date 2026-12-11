import Foundation

/// Ručně psané definice karet pro věty, které obecná gramatika nepřečte.
///
/// Soubory `Resources/CardScripts/*.json` (každé vlákno / dávka má svůj, aby se nepřepisovaly):
/// jméno karty → věta z Oracle textu → řádky v jazyce, kterému `EngineParse` rozumí.
/// Věta je přesně v té podobě, v jaké ji engine vypíše mezi nepřečtenými (`EngineCard.unread`): malá písmena,
/// jméno karty jako „~“, bez připomínek v závorce. Prázdný seznam řádků = věta na simulaci nemá vliv
/// (používat výjimečně). `CardScriptTests` hlídá, že se každá věta po přepsání přečte.
enum CardScripts {
    static let lines: [String: [String: [String]]] = {
        var all: [String: [String: [String]]] = [:]
        guard let folder = Bundle.module.url(forResource: "CardScripts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return all }
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let scripts = try? JSONDecoder().decode([String: [String: [String]]].self, from: data)
            else { continue }
            for (card, sentences) in scripts { all[card, default: [:]].merge(sentences) { _, new in new } }
        }
        return all
    }()
}
