import Foundation

// Převzetí dat z Expo aplikace (docs/swiftui-plan.md, bod 4.6). Swift aplikace nahradila Expo
// aplikaci pod stejným bundle id, takže data AsyncStorage (`@react-native-async-storage` 2.x)
// na telefonu zůstala. Formát na iOS:
//
// - složka `Application Support/<bundle id>/RCTAsyncLocalStorage_V1` (starší verze měly
//   `Documents/RCTAsyncLocalStorage_V1`, `Documents/RNCAsyncLocalStorage_V1` nebo
//   `Documents/RCTAsyncLocalStorage` a při startu je přesouvaly),
// - `manifest.json`: objekt klíč → hodnota. Text do 1024 znaků je přímo v manifestu,
//   `null` znamená, že hodnota je v souboru vedle, pojmenovaném MD5 klíče (malá hexa písmena).
//
// Expo data se jen čtou, nikdy nemažou ani nepřepisují: kdyby převzetí něco minulo, jde zkusit znovu.

public enum ExpoStorage {
    /// Knihovna veřejné verze a testovací verze (`libraryStorage.ts`). Spojí se obě, ať se nic neztratí.
    public static let libraryKeys = ["karticky-library-v1", "karticky-dev-library-v1"]
    /// Rozehraná hra počítadla (`LifeScreen.tsx`).
    public static let gameKey = "karticky-life-game-v1"
    public static let manifestFileName = "manifest.json"

    /// Složky, kde AsyncStorage mohla data nechat, od nejnovější.
    public static func directories(applicationSupport: URL, documents: URL, bundleIdentifier: String) -> [URL] {
        [
            applicationSupport.appending(path: bundleIdentifier).appending(path: "RCTAsyncLocalStorage_V1"),
            documents.appending(path: "RCTAsyncLocalStorage_V1"),
            documents.appending(path: "RNCAsyncLocalStorage_V1"),
            documents.appending(path: "RCTAsyncLocalStorage"),
        ]
    }

    /// Název souboru s hodnotou klíče (`RCTMD5Hash`).
    public static func fileName(forKey key: String) -> String {
        md5Hex(Array(key.utf8))
    }

    /// Hodnoty klíčů z jedné složky AsyncStorage. Chybějící manifest nebo klíč = žádná hodnota;
    /// poškozený manifest nebo nečitelný soubor se přeskočí (nic nespadne).
    public static func values(for keys: [String], in directory: URL) -> [String: String] {
        let manifestURL = directory.appending(path: manifestFileName)
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = (try? JSONValue.parse(data))?.objectValue else { return [:] }
        var result: [String: String] = [:]
        for key in keys {
            switch manifest[key] {
            case .string(let inline)?:
                result[key] = inline
            case .null?:
                let file = directory.appending(path: fileName(forKey: key))
                if let bytes = try? Data(contentsOf: file), let text = String(data: bytes, encoding: .utf8) {
                    result[key] = text
                }
            default:
                continue
            }
        }
        return result
    }
}

/// Co se z Expo aplikace dá převzít.
public struct ExpoData: Equatable, Sendable {
    /// Spojené knihovny ze všech nalezených klíčů a složek; nil = žádná.
    public var library: Library?
    /// Rozehraná hra; nil = žádná nebo nečitelná.
    public var game: LifeGame?

    public init(library: Library? = nil, game: LifeGame? = nil) {
        self.library = library
        self.game = game
    }

    public var isEmpty: Bool { library == nil && game == nil }
}

/// Přečte Expo data ze všech složek. Knihovny se spojí (`mergeLibraries`), hra se vezme první nalezená.
public func readExpoData(directories: [URL]) -> ExpoData {
    var result = ExpoData()
    for directory in directories {
        let values = ExpoStorage.values(for: ExpoStorage.libraryKeys + [ExpoStorage.gameKey], in: directory)
        for key in ExpoStorage.libraryKeys {
            guard let text = values[key], let json = try? JSONValue.parse(text) else { continue }
            let library = normalizeLibrary(json)
            result.library = result.library.map { mergeLibraries($0, library) } ?? library
        }
        if result.game == nil, let text = values[ExpoStorage.gameKey], let json = try? JSONValue.parse(text) {
            result.game = LifeGame(json: json)
        }
    }
    return result
}

/// Knihovna Swift aplikace po převzetí: spojení, nikdy přepsání. U stejné karty platí Swift aplikace
/// (co v ní uživatel změnil, je novější než Expo data).
public func takeOverExpoLibrary(_ swift: Library, _ expo: Library) -> Library {
    mergeLibraries(swift, expo)
}

// MARK: - MD5 (jen kvůli názvům souborů AsyncStorage; KartickyCore je jen Foundation)

func md5Hex(_ message: [UInt8]) -> String {
    let shifts: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ]
    let table: [UInt32] = (0..<64).map { UInt32(truncatingIfNeeded: Int64(abs(sin(Double($0 + 1))) * 4_294_967_296)) }
    var a0: UInt32 = 0x6745_2301, b0: UInt32 = 0xEFCD_AB89, c0: UInt32 = 0x98BA_DCFE, d0: UInt32 = 0x1032_5476

    var bytes = message
    let bitLength = UInt64(message.count) * 8
    bytes.append(0x80)
    while bytes.count % 64 != 56 { bytes.append(0) }
    for index in 0..<8 { bytes.append(UInt8(truncatingIfNeeded: bitLength >> (8 * UInt64(index)))) }

    for chunk in stride(from: 0, to: bytes.count, by: 64) {
        var words = [UInt32](repeating: 0, count: 16)
        for index in 0..<16 {
            let base = chunk + index * 4
            words[index] = UInt32(bytes[base]) | UInt32(bytes[base + 1]) << 8
                | UInt32(bytes[base + 2]) << 16 | UInt32(bytes[base + 3]) << 24
        }
        var a = a0, b = b0, c = c0, d = d0
        for step in 0..<64 {
            var f: UInt32
            let g: Int
            switch step {
            case 0..<16: f = (b & c) | (~b & d); g = step
            case 16..<32: f = (d & b) | (~d & c); g = (5 * step + 1) % 16
            case 32..<48: f = b ^ c ^ d; g = (3 * step + 5) % 16
            default: f = c ^ (b | ~d); g = (7 * step) % 16
            }
            f = f &+ a &+ table[step] &+ words[g]
            a = d
            d = c
            c = b
            b = b &+ (f << shifts[step] | f >> (32 - shifts[step]))
        }
        a0 = a0 &+ a
        b0 = b0 &+ b
        c0 = c0 &+ c
        d0 = d0 &+ d
    }
    return [a0, b0, c0, d0].flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (8 * UInt32($0))) } }
        .map { byte in String(byte, radix: 16).count == 1 ? "0" + String(byte, radix: 16) : String(byte, radix: 16) }
        .joined()
}
