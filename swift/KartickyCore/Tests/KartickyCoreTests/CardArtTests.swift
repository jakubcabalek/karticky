import Foundation
import Testing
@testable import KartickyCore

// Rozpoznání podle ilustrace. „Malby“ jsou hladké barevné skvrny jako v tests/cardHash.test.cjs.

private struct Random {
    var seed: UInt32
    mutating func next() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / 4_294_967_296
    }
}

private func painting(_ seed: UInt32, width: Int = 160, height: Int = 120) -> ScanPixels {
    var random = Random(seed: seed)
    let blobs = (0..<9).map { _ in
        (x: random.next() * Double(width), y: random.next() * Double(height), r: 11 + random.next() * 37,
         c: [random.next() * 255, random.next() * 255, random.next() * 255])
    }
    var data: [UInt8] = []
    data.reserveCapacity(width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            var rgb = [40.0, 40, 40]
            for blob in blobs {
                let dx = Double(x) - blob.x, dy = Double(y) - blob.y
                let weight = exp(-(dx * dx + dy * dy) / (2 * blob.r * blob.r))
                for i in 0..<3 { rgb[i] = rgb[i] * (1 - weight) + blob.c[i] * weight }
            }
            data += rgb.map { UInt8($0.rounded()) } + [255]
        }
    }
    return ScanPixels(width: width, height: height, data: data)
}

/// Vyfocená karta: ilustrace v okně rámečku, trochu mimo střed, tmavší a se šumem.
private func photograph(_ art: ScanPixels, offsetX: Double = 0, offsetY: Double = 0, light: Double = 0.8) -> ScanPixels {
    let width = 244, height = 340, window = ArtRect.windows[0]
    var random = Random(seed: 1)
    var data: [UInt8] = []
    data.reserveCapacity(width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let fx = Double(x) / Double(width) - offsetX, fy = Double(y) / Double(height) - offsetY
            var rgb = [180.0, 175, 160]
            if fx >= window.x, fx < window.x + window.w, fy >= window.y, fy < window.y + window.h {
                let ax = min(art.width - 1, Int((fx - window.x) / window.w * Double(art.width)))
                let ay = min(art.height - 1, Int((fy - window.y) / window.h * Double(art.height)))
                let i = (ay * art.width + ax) * 4
                rgb = (0..<3).map { Double(art.data[i + $0]) }
            }
            data += rgb.map { UInt8(max(0, min(255, $0 * light + (random.next() - 0.5) * 30))) } + [255]
        }
    }
    return ScanPixels(width: width, height: height, data: data)
}

private func cardId(_ n: Int) -> String { "00000000-0000-4000-8000-" + String(repeating: "0", count: 12 - "\(n)".count) + "\(n)" }

private let index = ArtIndex((0..<60).map { (id: cardId($0), hash: artHash(painting(UInt32($0) + 10), ArtRect.whole.inner)) })

@Test func photoOfCardFindsItsArtwork() {
    for (n, photo) in [
        (7, photograph(painting(17))),
        (42, photograph(painting(52), offsetX: 0.012, offsetY: -0.01, light: 0.6)),
    ] {
        let match = index.match(photo)
        #expect(match?.id == cardId(n))
        #expect(match?.confidence == .high)
        #expect(match?.upsideDown == false)
    }
}

@Test func upsideDownCardIsFoundToo() {
    let match = index.match(photograph(painting(17)).upsideDown)
    #expect(match?.id == cardId(7))
    #expect(match?.upsideDown == true)
}

@Test func unknownArtworkIsNotSure() {
    #expect(index.match(photograph(painting(9999)))?.confidence != .high)
}

private let typeScriptHash: [UInt64] = [
    0x9e6d_3ed9_f5d3_cfc7, 0x6666_0cee_39ce_678c, 0x26cb_6d93_99b3_3777, 0x96b4_2da5_2b65_b765,
    0xcf3d_9e5b_38f3_e3e7, 0x6666_ccce_399c_739c, 0x36db_4dab_d9b7_b334, 0x95a5_2daf_4b65_926b,
]

/// Otisk musí vyjít stejně jako v cardHash.ts (tím se staví index); hodnoty jsou z Node.
@Test func hashMatchesTypeScript() {
    var data: [UInt8] = []
    for y in 0..<61 { for x in 0..<83 { data += [UInt8((x * 7 + y * 3) % 256), UInt8((x * y) % 256), UInt8((x * 2 + y * 11) % 256), 255] } }
    let hash = artHash(ScanPixels(width: 83, height: 61, data: data), ArtRect.windows[0].inner)
    #expect(hash == typeScriptHash)
}

@Test func indexFileFormat() {
    // Jedna karta: hlavička, otisk (64 B), id (16 B), strana (1 B).
    var file = Data("KSI1".utf8) + Data([1, 0, 0, 0, 16, 0, 0, 0])
    file += Data((0..<64).map { UInt8($0) }) + Data((0..<16).map { UInt8($0) }) + Data([0])
    let index = ArtIndex(file)
    #expect(index?.count == 1)
    #expect(index?.id(0) == "00010203-0405-0607-0809-0a0b0c0d0e0f")
    #expect(ArtIndex(file.dropLast()) == nil)
    #expect(ArtIndex(Data("nic".utf8)) == nil)
}
